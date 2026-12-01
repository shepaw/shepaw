import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'services/instruction_set_service.dart';
import 'services/local_agent_tools_migration.dart';
import 'services/local_database_service.dart';
import 'services/she_service.dart';
import 'services/permission_service.dart';
import 'services/notification_service.dart';
import 'services/chat_message_notification.dart';
import 'services/update_notification_service.dart';
import 'services/app_lifecycle_service.dart';
import 'services/network_monitor_service.dart';
import 'services/channel_tunnel_service.dart';
import 'services/cli_host.dart';
import 'services/cli_tool_registry.dart';
import 'services/contacts_directory.dart';
import 'clis/shepaw/shepaw_cli.dart';
import 'services/chat_service.dart';
import 'services/logger_service.dart';
import 'services/model_registry.dart';
import 'services/frame_timing_monitor.dart';
import 'services/foreground_task_service.dart';
import 'peer/services/peer_connection_manager.dart';
import 'peer/services/peer_pairing_service.dart';
import 'peer/services/hub_event_client.dart';
import 'peer/services/hub_group_registry.dart';
import 'peer/services/peer_agent_client_service.dart';
import 'peer/pouch_duties.dart';
import 'storage/pouch_sqlite.dart';
import 'storage/pouch_isolation_migration.dart';
import 'storage/pouch_context_switcher.dart';
import 'storage/pouch_login.dart';
import 'storage/pouch_login_keeper.dart';
import 'storage/pouch_role.dart';
import 'storage/pouch_session.dart';
import 'storage/store_service.dart';
import 'services/approval/pending_approval_hub.dart';
import 'services/approval/pending_approval_item.dart';
import 'services/approval/approval_reachability_notifier.dart';
import 'services/chat_navigation_service.dart';
import 'screens/storage_directory_opener.dart';
import 'services/composer_draft_service.dart';
import 'services/task/plan_approval_service.dart';
import 'service_locator.dart';
import 'services/peer_turn_settlement.dart';
import 'peer/services/session_runtime_mirror.dart';
import 'services/event/setup_event_bus.dart';

/// [AppBootstrap.initialize] 的结果，承载需要被提升为全局引用的服务实例。
///
/// 字段可空：当对应初始化步骤失败时为 `null`，由调用方决定是否赋值给全局变量。
class BootstrapResult {
  /// 权限服务实例。
  final PermissionService? permissionService;

  const BootstrapResult({this.permissionService});
}

/// 应用启动编排器。
///
/// 把原先散落在 `main()` 里的初始化链集中到此处，使入口文件保持精简，
/// 并让各初始化步骤有清晰的归属与独立的失败兜底。每个步骤都各自捕获异常
/// 并记录日志，单步失败不会中断整体启动（与重构前行为一致）。
class AppBootstrap {
  AppBootstrap._();

  static final LoggerService _log = LoggerService();

  static bool _recoverySettlementSubscribed = false;

  /// 把主机权威终态与恢复票据的收口信号接到 [ChatService]。
  ///
  /// 必须在任何 `session.state` / 恢复票据事件到达之前绑好：断线丢了 live
  /// 终态帧后，等发送 Future 返回的 ActiveTask 永远不 complete，抽屉一直
  /// 显示「对方正在输入...」、Android 前台服务图标也不消失，只有杀进程才
  /// 清得掉。两条 durable 信号都在服务层，聊天页没打开时照样生效。
  ///
  /// mirror 回调每次都重绑（赋值幂等）：getIt 被 reset 后重新注册 mirror、
  /// 或这一次进入时 mirror 还没注册，都不能让这个单槽字段永久停在 null。
  /// 只有 broadcast 流的订阅需要防重。
  static void _bindPeerTurnSettlement() {
    if (getIt.isRegistered<SessionRuntimeMirror>()) {
      getIt<SessionRuntimeMirror>().onHostIdle =
          (signal) => ChatService().settleHostIdleTurn(signal);
    }
    if (_recoverySettlementSubscribed) return;
    _recoverySettlementSubscribed = true;
    PeerAgentClientService.instance.recoveryEvents.listen((event) {
      if (!shouldSettleRecoveryPhase(event.phase)) return;
      ChatService().settleRecoveryTurn(
        channelId: event.channelId,
        userMessageId: event.userMessageId,
      );
    });
  }

  /// 测试 seam：组合根接线，供端到端用例验证 mirror → ChatService 收口链。
  /// getIt 在测试里被 reset 并重注册 mirror 后也要能重新绑定。
  @visibleForTesting
  static void debugBindPeerTurnSettlement() {
    _bindPeerTurnSettlement();
  }

  /// 执行主窗口的完整初始化序列，返回需要提升为全局引用的服务实例。
  ///
  /// 调用方需保证 [LoggerService] 已先行初始化（日志在初始化早期即被使用）。
  static Future<BootstrapResult> initialize({
    required GlobalKey<NavigatorState> navigatorKey,
  }) async {
    // 内置沉淀指令的首播语言必须早于第一次 list()：迁移 / 预热会调
    // InstructionSetService.list()，而 MaterialApp.builder 里的 configureLocale
    // 要等首帧才跑，英文设备会永久种下中文内置指令。
    await _configureInstructionSetLocale();
    _initDatabaseFactory();

    // 慢帧埋点：只写超预算的帧，日志页可导出（真机性能问题只能靠现场数据）
    FrameTimingMonitor().start();

    // App 不是储物袋主机。身份在登录的那只袋子里。
    // 登录态还在时先装上通道密钥，后面的重连才会用 token 密封业务帧。
    PouchDutyState.bind(const PouchRole.absent());
    await PouchIsolationMigration.copyDevicePeers();
    await _restorePouchLogin();
    final hasActivePouch = PouchSqlite.activePouchId != null;
    if (hasActivePouch) {
      await _initializeLocalStorage();
    }
    // 进程被杀后恢复在途回合时，[AgentMessagingService] 会 acquireTask 拉起
    // 前台保活；插件必须先 init。
    ForegroundTaskService().init();
    await _initializePeerConnection(hasActivePouch: hasActivePouch);
    if (hasActivePouch) {
      // 本机旧的 tools/agents 和 SQLite 指令集，连上袋子后搬一次。
      unawaited(LocalAgentToolsMigration.ensure());

      // 通讯录首次打开要冷刷一遍会话 / 配对库 / agent 列表 / 主机名单。
      // 启动时先热起来，用户点开通讯录时直接用已有快照，不必等这一轮。
      _warmContactsDirectory();
    }

    // 自动建立 Channel 隧道（若已配置 autoConnect）。
    // 隧道是 P2P 跨网中转的前提：PC 需主动维护到 channel server 的隧道，
    // 外网 peer 才能经 channel server 连入本机。此前隧道仅在用户打开「设置页」
    // 或「配对二维码页」时才启动，导致 App 启动后若未进入这些页面，隧道一直
    // 离线、外网 peer 连不上。这里在启动时统一拉起。
    await _initializeChannelTunnel();

    // 初始化通知与生命周期相关服务
    AppLifecycleService().init();
    AppLifecycleService().onLock.listen((_) {
      PouchChannel.clear();
    });
    AppLifecycleService().onResume.listen((_) {
      unawaited(_syncChannelOnResume());
    });
    // 监听网络变化：切网后主动重连隧道与 P2P 连接，避免半开连接拖到活性超时
    NetworkMonitorService().init();
    await NotificationService().init();
    // 更新通知不再持有 navigatorKey：只注册通知点击回调并恢复冷启动 payload，
    // 真正的应用内弹窗由 UI 层订阅 UpdateNotificationService.requests 决定。
    getIt<UpdateNotificationService>().init();
    await getIt<UpdateNotificationService>().restoreFromLaunchDetails();
    ChatNavigationService.instance.init(navigatorKey: navigatorKey);
    // 聊天消息通知的点击：payload 里带频道 id，点了要能回到那个会话。
    ChatMessageNotification.ensureInitialized();
    registerStorageDirectoryOpener();
    _wirePlanApprovalReachability();
    if (hasActivePouch && getIt.isRegistered<ComposerDraftService>()) {
      await getIt<ComposerDraftService>().restoreFromDisk();
    }
    ApprovalReachabilityNotifier.instance.init(navigatorKey: navigatorKey);

    // 本机只留 os / help。惜宝、模型和技能在登录的那台主机上。
    await CliToolRegistry.instance.initialize();
    ShepawCLI.instance.reloadExternalTools();

    // 输入框和惜宝主模型都直接读本机模型列表，不能等到导入导出时才加载。
    await ModelRegistry.instance.initialize();

    return const BootstrapResult();
  }

  /// 启动最早期就把 Locale 交给指令集服务：优先用户保存的语言，否则用系统
  /// `Platform.localeName`。之后 `MaterialApp.builder` 仍会在运行时刷新它。
  static Future<void> _configureInstructionSetLocale() async {
    var code = Platform.localeName;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('app_locale');
      if (saved != null && saved.isNotEmpty) code = saved;
    } catch (_) {
      // 插件没起来时退回系统语言，不阻塞启动。
    }
    InstructionSetService.configureLocale(code);
  }

  /// Wire [PlanApprovalService] Completer registry into [PendingApprovalHub].
  static void _wirePlanApprovalReachability() {
    final plans = PlanApprovalService.instance;
    plans.onPending = (handle) {
      final workflowId = handle.planData['_workflowId'] as String?;
      PendingApprovalHub.instance.upsert(
        PendingApprovalItem(
          id: workflowId != null
              ? PendingApprovalItem.planId(workflowId)
              : PendingApprovalItem.fallbackId(
                  kind: PendingApprovalKind.plan,
                  channelId: handle.channelId,
                  messageId: handle.messageId,
                  agentId: handle.agentId,
                ),
          channelId: handle.channelId,
          messageId: handle.messageId,
          agentId: handle.agentId,
          agentName: handle.agentName,
          kind: PendingApprovalKind.plan,
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    };
    plans.onResolved = (handle) {
      PendingApprovalHub.instance.resolve(
        PendingApprovalItem.fallbackId(
          kind: PendingApprovalKind.plan,
          channelId: handle.channelId,
          messageId: handle.messageId,
          agentId: handle.agentId,
        ),
      );
    };
  }

  /// Windows/Linux 平台初始化 FFI 数据库工厂。
  static void _initDatabaseFactory() {
    if (Platform.isWindows || Platform.isLinux) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
  }

  /// 冷启动恢复登录态。没有有效登录态时清空当前袋子作用域，等用户选定主机后再开库。
  static Future<void> _restorePouchLogin() async {
    try {
      final session = await PouchSessionStore.readActive();
      if (session != null &&
          session.isLoggedIn(DateTime.now().millisecondsSinceEpoch)) {
        await PouchContextSwitcher.install(session);
        _log.info('Pouch login restored for ${session.pouchId}', tag: 'App');
      } else {
        await PouchContextSwitcher.release();
        PouchChannel.clear();
      }
    } catch (e) {
      PouchChannel.clear();
      _log.error('Pouch login restore failed', tag: 'App', error: e);
    }
  }

  /// 回前台时同步通道密钥：仍有效就装回，过期只清通道、不拆当前袋子库和连接。
  /// 主机已经要求重新输入密码时，不能再把被拒绝的旧会话装回通道。
  static Future<void> _syncChannelOnResume() async {
    try {
      if (PouchLoginKeeper.instance.passwordRequired.value) {
        PouchChannel.clear();
        return;
      }
      final session = await PouchSessionStore.readActive();
      if (session != null &&
          session.isLoggedIn(DateTime.now().millisecondsSinceEpoch)) {
        PouchChannel.install(session);
        unawaited(_syncPouchMirrorInBackground());
      } else {
        PouchChannel.clear();
      }
    } catch (e) {
      PouchChannel.clear();
      _log.error('Pouch channel reinstall failed', tag: 'App', error: e);
    }
  }

  /// 初始化本地界面库。不种示例 Agent，也不把这台 App 当成袋子。
  static Future<void> _initializeLocalStorage() async {
    try {
      _log.info('Initializing local storage...', tag: 'App');

      final db = LocalDatabaseService();
      await db.database;
      await SheService.instance.ensureSheExists();

      await setupEventBusAfterDb();

      _log.info('Local storage initialized', tag: 'App');
    } catch (e) {
      _log.error('Local storage initialization failed', tag: 'App', error: e);
    }
  }

  /// 只作为主机的客户端：连上去、收名单、应答存储帧。
  static Future<void> _initializePeerConnection({
    required bool hasActivePouch,
  }) async {
    try {
      _bindPeerTurnSettlement();
      await PeerPairingService.instance.ensureDeviceInfo();
      CliHost.installLookup();
      await PeerConnectionManager.instance.start();
      PouchLoginKeeper.instance.start();
      if (hasActivePouch) {
        await PeerAgentClientService.instance.start();
        // 进程被杀后把磁盘上的在途 peer 回合接回来：重建 ActiveTask（聊天页
        // reattach 就能继续显示流式气泡），并触发 `agent_turn_resume_req`
        // 从 receivedLength 断点续传。不做这一步，回合只存在于 _pending 里：
        // 界面不再出字，新消息还会被当成「上一轮没结束」压进发送队列。
        // 必须在 start() 之后 —— 持久化记录在那时才 hydrate 进内存。
        try {
          await ChatService().restorePeerInflightTurns();
        } catch (e) {
          _log.warning(
            'restore peer inflight turns failed: $e',
            tag: 'App',
            error: e,
          );
        }
        if (getIt.isRegistered<HubEventClient>()) {
          getIt<HubEventClient>().start();
        }
        if (getIt.isRegistered<HubGroupRegistry>()) {
          getIt<HubGroupRegistry>().start();
        }
      }
      await StoreService.instance.start();
      PouchContextSwitcher.markRuntimeReady();
      if (hasActivePouch) {
        unawaited(_syncPouchMirrorInBackground());
      }
      _log.info('P2P client started', tag: 'App');
    } catch (e) {
      _log.error('P2P connection manager start failed', tag: 'App', error: e);
    }
  }

  /// 后台消费 Hub 的 `changes.pull` 追平本地只读元数据镜像（`mirror.sqlite`）。
  static Future<void>? _pouchMirrorSyncInFlight;

  static Future<void> _syncPouchMirrorInBackground() async {
    final running = _pouchMirrorSyncInFlight;
    if (running != null) return running;
    late final Future<void> task;
    task = () async {
      try {
        final store = await StoreService.instance.scopeStoreOrNull();
        if (store != null) {
          await store.syncMirror();
        }
      } catch (_) {
      } finally {
        if (identical(_pouchMirrorSyncInFlight, task)) {
          _pouchMirrorSyncInFlight = null;
        }
      }
    }();
    _pouchMirrorSyncInFlight = task;
    return task;
  }

  /// 通讯录目录预热。
  ///
  /// 移动端的通讯录 tab 是首次点击才创建的，桌面端也只在首页挂载后才有数据。
  /// 这里先把订阅挂上并刷一轮，让首次打开时 [ContactsDirectory.latest] 已有值。
  /// 刷新失败由目录自己兜底，不影响启动。
  static void _warmContactsDirectory() {
    if (!getIt.isRegistered<ContactsDirectory>()) return;
    try {
      final directory = getIt<ContactsDirectory>()..start();
      unawaited(directory.refresh());
    } catch (e) {
      _log.warning('Contacts directory warm-up failed: $e', tag: 'App');
    }
  }

  /// 自动建立 Channel 隧道。
  ///
  /// 仅当用户已保存配置且开启 [ChannelTunnelConfig.autoConnect] 时启动。
  /// [ChannelTunnelService.startWithConfig] 自带 `isRunning` 防重入，故即便设置页
  /// 之后再次触发启动也不会重复连接。
  static Future<void> _initializeChannelTunnel() async {
    try {
      final config = await ChannelTunnelService.instance.loadConfig();
      if (config != null &&
          config.autoConnect &&
          !ChannelTunnelService.instance.isRunning) {
        await ChannelTunnelService.instance.startWithConfig(config);
        _log.info('Channel tunnel auto-started', tag: 'App');
      } else {
        _log.info('Channel tunnel auto-start skipped (no config / disabled)',
            tag: 'App');
      }
    } catch (e) {
      _log.error('Channel tunnel auto-start failed', tag: 'App', error: e);
    }
  }
}

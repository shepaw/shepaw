import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';

import 'services/app_lock_service.dart';
import 'services/local_database_service.dart';
import 'services/chat_service.dart';
import 'services/permission_service.dart';
import 'services/token_service.dart';
import 'services/remote_agent_service.dart';
import 'services/contacts_directory.dart';
import 'services/message_collapse_preference.dart';
import 'services/miniapp/miniapp_effect_service.dart';
import 'services/miniapp/miniapp_install_service.dart';
import 'services/miniapp/miniapp_session_factory.dart';
import 'services/composer_draft_service.dart';
import 'services/instruction_command_client.dart';
import 'services/instruction_set_service.dart';
import 'services/session/last_activated_session_store.dart';
import 'services/update_notification_service.dart';
import 'services/update_secure_download.dart';
import 'services/update_service.dart';
import 'services/vision/reference_album_service.dart';
import 'peer/services/hub_event_client.dart';
import 'peer/services/hub_group_registry.dart';
import 'peer/services/hub_uplink_service.dart';
import 'peer/services/hub_she_mind.dart';
import 'peer/services/session_runtime_mirror.dart';
import 'peer/services/peer_agent_client_service.dart';
import 'services/event/event_bus.dart';
import 'services/event/setup_event_bus.dart';

/// 全局服务定位器（依赖注入容器）。
///
/// 作为应用的「组合根」（composition root），统一收口原先散落的全局可变变量
/// （`globalACPServer` / `globalPermissionService` / `navigatorKey`）以及核心
/// 单例服务的获取入口。新增需要全局共享的服务时，应在此注册，而不是再引入
/// 新的顶层全局变量或到处 `XxxService()`。
final GetIt getIt = GetIt.instance;

/// 注册应用启动期就能确定的核心对象与单例服务。
///
/// 必须在 [AppBootstrap.initialize] 之前调用（且仅需调用一次）；重复调用是安全的。
void setupServiceLocator() {
  if (getIt.isRegistered<GlobalKey<NavigatorState>>()) return;

  // 全局 Navigator Key（用于在任意位置弹出对话框 / 导航）
  getIt.registerSingleton<GlobalKey<NavigatorState>>(
    GlobalKey<NavigatorState>(),
  );

  // 更新链路：检查决策 / 通知与 UI 跳转 / 唯一下载实现。
  // 这些类本身也是构造单例，这里统一成 DI 入口供新增代码用 getIt<T>()。
  getIt.registerLazySingleton<UpdateService>(() => UpdateService());
  getIt.registerLazySingleton<UpdateNotificationService>(
    () => UpdateNotificationService(),
  );
  getIt.registerLazySingleton<UpdateSecureDownload>(
    () => UpdateSecureDownload(),
  );

  // 核心单例服务：这些类本身即为构造单例，这里统一为 DI 获取入口，
  // 使后续代码可用 `getIt<T>()` 取用，而非直接构造。
  getIt.registerLazySingleton<LocalDatabaseService>(() => LocalDatabaseService());
  getIt.registerLazySingleton<ChatService>(() => ChatService());

  // Agent / Token 服务为无状态服务（仅持有 db 依赖），注册为共享单例，
  // 替代各处 `TokenService(db)` + `RemoteAgentService(db, tokenService)` 的重复构造。
  getIt.registerLazySingleton<TokenService>(
    () => TokenService(getIt<LocalDatabaseService>()),
  );
  getIt.registerLazySingleton<RemoteAgentService>(
    () => RemoteAgentService(getIt<LocalDatabaseService>(), getIt<TokenService>()),
  );
  getIt.registerLazySingleton<MessageCollapsePreference>(
    () => MessageCollapsePreference(),
  );
  getIt.registerLazySingleton<ComposerDraftService>(
    () => ComposerDraftService(),
  );
  getIt.registerLazySingleton<InstructionCommandClient>(
    () => InstructionCommandClient.instance,
  );
  getIt.registerLazySingleton<InstructionSetService>(
    () => InstructionSetService.instance,
  );
  // 「对话入口」回到最近一次人工点开的会话。与 channels.updated_at 分开存，
  // 不参与会话列表排序，也不被主机同步覆写。
  getIt.registerLazySingleton<LastActivatedSessionStore>(
    () => LastActivatedSessionStore(),
  );

  // 人脸参考相册：CLI / UI 共用同一实例（embedding 向量库懒加载）。
  getIt.registerLazySingleton<ReferenceAlbumService>(
    () => ReferenceAlbumService(),
  );

  // 远端 Agent Hub 取码（无状态，仅持有 http.Client）。
  getIt.registerLazySingleton<ContactsDirectory>(() => ContactsDirectory());
  getIt.registerLazySingleton<AppLockService>(() => AppLockService());
  // 会话运行时的唯一镜像：主机写、App 只读。UI 直接订阅对应会话的
  // ValueNotifier，不经过整页 setState 门控。
  // onHostIdle 在这里直接绑好，getIt.reset 后重新注册也不会丢回调；
  // AppBootstrap 的同名绑定是幂等重绑，覆盖启动期更早拿到 mirror 的场景。
  getIt.registerLazySingleton<SessionRuntimeMirror>(
    () => SessionRuntimeMirror()
      ..onHostIdle = (signal) => ChatService().settleHostIdleTurn(signal),
  );
  getIt.registerLazySingleton<HubEventClient>(() => HubEventClient(
        onCaughtUp: (peerId) {
          // 追平 = 主机这一代的状态已经全部对账完。孤儿兜底只在这里跑一次，
          // 静默期 5 分钟，刚发出的回合不会被误收。
          try {
            ChatService().settleOrphanedDmTasks();
          } catch (_) {
            // 兜底失败不能影响 group 名单刷新与已读状态同步。
          }
          if (getIt.isRegistered<HubGroupRegistry>()) {
            unawaited(getIt<HubGroupRegistry>().refresh(peerId));
          }
          unawaited(
            PeerAgentClientService.instance.syncAllPeerAgentsReadState(peerId),
          );
        },
      ));
  getIt.registerLazySingleton<HubGroupRegistry>(() => HubGroupRegistry());
  getIt.registerLazySingleton<HubSheMind>(() => HubSheMind());
  // 提供方 A 的 uplink 管理帧客户端：懒加载后自己订阅 control 流里的
  // uplink_status_changed，页面只读写这一份状态。
  getIt.registerLazySingleton<HubUplinkService>(() => HubUplinkService());

  // AI 应用预览会话工厂：有 preview_session_token 时走真实 app 帧，仅
  // 本地组件测试/无令牌入口使用 mock 执行器。
  getIt.registerLazySingleton<MiniAppSessionFactory>(
    () => MiniAppSessionFactory(),
  );
  // P1-2：本机自装 / 我的应用共用的主机帧服务。
  getIt.registerLazySingleton<MiniAppInstallService>(
    () => MiniAppInstallService(),
  );
  // P2-E1-8：需回值 effect 的全局分发（control 流 + 重连 effect.sync）。
  // 宿主屏拿到会话令牌后 attach，执行器按 request_id 去重 10 分钟。
  getIt.registerLazySingleton<MiniAppEffectService>(
    () => MiniAppEffectService(),
  );

  if (!getIt.isRegistered<EventBus>()) {
    final bus = EventBus();
    setupEventBus(bus: bus);
    EventBus.configure(bus);
    getIt.registerSingleton<EventBus>(bus);
  }
}

/// 在权限服务初始化完成后登记其实例。
///
/// 入参可能为 `null`（对应初始化失败），此时不注册，[permissionServiceOrNull]
/// 将返回 `null`，调用方据此优雅降级。
void registerBootstrapServices({
  PermissionService? permissionService,
}) {
  if (permissionService != null && !getIt.isRegistered<PermissionService>()) {
    getIt.registerSingleton<PermissionService>(permissionService);
  }
}

// ── 便捷访问器 ──────────────────────────────────────────────────────────

/// 全局 Navigator Key。
GlobalKey<NavigatorState> get navigatorKey =>
    getIt<GlobalKey<NavigatorState>>();

/// 权限服务实例；初始化失败（未注册）时为 `null`。
PermissionService? get permissionServiceOrNull =>
    getIt.isRegistered<PermissionService>() ? getIt<PermissionService>() : null;

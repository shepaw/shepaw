/// P2P 连接管理器
///
/// 管理与所有已配对设备的连接生命周期：
/// - 自动重连已配对设备
/// - 处理入站连接（来自 PeerChannelBridge）
/// - 消息路由和广播
/// - 离线消息队列
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../storage/store_service.dart';
import '../../services/noise_identity.dart';
import '../../services/noise/noise_session.dart';
import '../../services/noise/noise_envelope.dart';
import '../../services/channel_tunnel_service.dart';
import '../../services/logger_service.dart';
import '../hub_endpoint_order.dart';
import '../models/paired_peer.dart';
import '../models/pairing_payload.dart';
import '../models/peer_message.dart';
import 'peer_connection.dart';
import 'peer_channel_bridge.dart';
import 'closed_socket.dart';
import 'peer_advertise.dart';
import 'local_cli_dial.dart';
import 'peer_endpoint_utils.dart';
import 'peer_local_server.dart';
import 'peer_pairing_service.dart';
import '../pouch_roster.dart';
import 'peer_storage_service.dart';
import 'peer_delivery_trace_service.dart';

/// 钳制入站 peer 消息的时间戳，保证持久化顺序 == 到达（因果）顺序。
///
/// 线路消息携带的是**发送方设备时钟**（见 PeerMessage.fromWireJson），
/// 两台设备时钟哪怕只差几秒，快速来回对话时 timestamp 排序就会与到达
/// 顺序不一致：会话中消息按到达顺序追加（正常），但存储按 timestamp
/// 排序，重新打开/搜索跳转重载后自己发出的消息会跳到对方回复的另一侧
/// ——表现为消息"上下浮动"。
///
/// 钳制规则：远端时间戳若不晚于本地最新消息，则压到 最新+1ms；
/// 否则保留远端时间戳（时钟向前漂移不影响因果顺序）。
int clampPeerMessageTimestamp(int remoteTimestamp, int? latestLocalTimestamp) {
  if (latestLocalTimestamp == null) return remoteTimestamp;
  if (remoteTimestamp > latestLocalTimestamp) return remoteTimestamp;
  return latestLocalTimestamp + 1;
}

/// P2P 连接管理器（单例）
class PeerConnectionManager {
  PeerConnectionManager._();
  static final PeerConnectionManager instance = PeerConnectionManager._();

  static const _tag = 'PeerConnMgr';
  final _log = LoggerService();
  final _storage = PeerStorageService();

  /// 活跃连接（peerId → PeerConnection）
  final Map<String, PeerConnection> _connections = {};

  /// 正在进行的主动连接尝试（peerId 集合）
  /// 防止重入：避免新的 _doConnect 把仍在握手/建连中的连接掐掉后重头再来，
  /// 否则配对后多个触发点（UI / 重连定时器 / 生命周期）会互相打断，导致一直连不上。
  final Set<String> _connecting = {};

  /// 活跃连接的事件订阅（peerId → subscriptions）
  /// 连接被替换或断开时取消，防止旧连接的回调泄漏
  final Map<String, List<StreamSubscription>> _connectionSubs = {};

  /// 重连定时器（peerId → Timer）
  final Map<String, Timer> _reconnectTimers = {};

  /// Tie-break 回退定时器（peerId → Timer）
  final Map<String, Timer> _fallbackTimers = {};

  /// 重连尝试次数（peerId → count）
  final Map<String, int> _reconnectAttempts = {};

  /// 被显式暂停自动重连的 peer（调试页要独占一条连接，避免第二条连接
  /// 与 manager 互踢）。默认行为完全不变，只有显式调用暂停才生效。
  final Set<String> _pausedAutoReconnect = {};

  /// 登录过之后只自动重连当前这台主机。未启用时保持「全部已配对设备」的旧行为，
  /// 单测不调用 [setActiveHostPeerId] 就不受影响。
  bool _hostScopeEnabled = false;
  String? _activeHostPeerId;

  bool get hostScopeEnabled => _hostScopeEnabled;
  String? get activeHostPeerId => _activeHostPeerId;

  @visibleForTesting
  void debugResetHostScope() {
    _hostScopeEnabled = false;
    _activeHostPeerId = null;
  }

  /// 业务帧只收当前主机的。还没启用范围（单测、登录前）时照单全收。
  bool acceptsBusinessFrom(String peerId) {
    if (!_hostScopeEnabled) return true;
    final active = _activeHostPeerId;
    if (active == null || active.isEmpty) return false;
    return peerId == active;
  }

  bool _autoReconnectAllowed(String peerId) {
    if (!_hostScopeEnabled) return true;
    final active = _activeHostPeerId;
    return active != null && active.isNotEmpty && peerId == active;
  }

  /// 当前登录的主机。传 null 表示已退出：不再自动重连任何主机，并断开现有连接。
  Future<void> setActiveHostPeerId(String? peerId) async {
    _hostScopeEnabled = true;
    final next = peerId?.trim() ?? '';
    _activeHostPeerId = next.isEmpty ? null : next;
    final keep = _activeHostPeerId;
    final drop = <String>{
      ..._connections.keys,
      ..._connecting,
      ..._reconnectTimers.keys,
      ..._fallbackTimers.keys,
    };
    for (final id in drop) {
      if (keep != null && id == keep) continue;
      _reconnectTimers.remove(id)?.cancel();
      _fallbackTimers.remove(id)?.cancel();
      if (_connections.containsKey(id)) {
        await disconnectPeer(id);
      } else {
        _invalidateAttempt(id);
      }
    }
    if (keep == null || !_running) return;
    final injected = debugSupervisorPeers;
    final peer = injected != null
        ? injected.where((p) => p.id == keep).firstOrNull
        : (_supervisorPeers[keep] ?? await _storage.getPeerById(keep));
    if (peer == null || peer.isBlocked) return;
    _supervisorPeers[keep] = peer;
    final conn = _connections[keep];
    if (conn != null && conn.state == PeerConnectionState.connected) return;
    _scheduleReconnect(peer, delay: Duration.zero);
  }

  /// 被主机以 4403 明确拒绝过的设备。
  ///
  /// 两边存的静态公钥对不上，重连多少次都不会成功；继续每 8 秒重试一次
  /// 只会刷日志、耗电，还会让用户以为「网络不好」。记下来后只接受用户
  /// 主动重试（可能刚重新配对过），不做后台自动重连。
  final Set<String> _keyMismatchPeers = {};

  /// 主动拨号开始时间（墙钟）。跨息屏累计是刻意的：主机侧确实断了几分钟，
  /// 单调的 Stopwatch 在 Dart 定时器被冻住时反而漏算。回拨由 [_elapsedSince] 兜住。
  final Map<String, DateTime> _connectingSince = {};

  /// 拨号代次计数器：**全局单调进程级**，[stop] 不清空。
  /// 以前是 per-peer 递增且 stop 会.clear()，重启后旧尝试和新尝试会拿到同一个
  /// gen，旧 finally 就能误清新尝试的 `_connecting`。
  int _nextConnectGen = 0;

  /// 当前在途拨号的 token（peerId → gen）。wrapper 入口分配，强制复位 / 断开 /
  /// 删除配对时移除；Dart 取消不了已挂起的 future，靠它让旧 future 一恢复就退出。
  final Map<String, int> _attemptToken = {};

  /// 最近一次拨号进展。看门狗按「无进展」而非「总时长」判死：准备阶段的
  /// 平台通道 await 也在监控内，而正常的多端口扫描每个端点都会刷新，不会误杀。
  final Map<String, DateTime> _connectProgress = {};

  /// 看门狗的内存 peer 缓存。巡检绝不 await 数据库——平台通道挂起正是要兜的故障。
  final Map<String, PairedPeer> _supervisorPeers = {};
  bool _peerCacheLoaded = false;
  bool _refreshingPeerCache = false;

  /// 重连看门狗：周期性检查所有已配对设备，保证「未连接就必有一条重连链」，
  /// 并强制复位卡死的拨号尝试。
  ///
  /// 回前台 / 切网时 [resumeAll] 会清掉全部重连定时器，只押在一次
  /// fire-and-forget 的拨号上；Android 息屏恢复时那次拨号可能卡在平台通道
  /// 或 socket.close()，[_connecting] 就永远不复位，之后所有重连守卫都被
  /// 短路，主机侧表现为「十分钟零 TCP 尝试」，只有杀进程能恢复。
  Timer? _reconnectSupervisor;

  /// 看门狗巡检周期。巡检是纯同步的 O(peers) 操作，10s 足够轻。
  static const Duration _supervisorInterval = Duration(seconds: 10);

  /// 拨号「无进展」超过这个时长即视为卡死。单个端点最坏耗时（Channel
  /// 的 10s 建连 + 20s 握手兜底）约 30s，所以旧的总时长上限会误杀正常
  /// 多端口扫描；改成按进展计时后，端口扫描每个端点都会刷新时间戳。
  static const Duration _noProgressTimeout = Duration(seconds: 30);

  /// 准备阶段单个 await 的上限（读库 / 平台通道 / 隧道配置）。
  static const Duration _prepareStepTimeout = Duration(seconds: 8);

  /// 用户主动点「重试」时，超过这个时长就允许打断在途尝试。
  static const Duration _manualRetryStuckAfter = Duration(seconds: 12);

  /// 长时间后台回前台：进展早于这个时间就认为息屏前那次拨号已经死了。
  static const Duration _resumedStuckAfter = Duration(seconds: 5);

  /// 墙钟回拨（NTP 校正 / 时区切换）会让 `now.difference(since)` 变负，
  /// 卡死检测因此永远不触发。回拨时直接按「已超时」处理：最坏只是多重拨一次。
  Duration _elapsedSince(DateTime since, DateTime now) =>
      now.isBefore(since) ? _noProgressTimeout : now.difference(since);

  /// Test seam: 替代看门狗巡检时读取的已配对设备列表，避免单测依赖 SQLite。
  @visibleForTesting
  List<PairedPeer>? debugSupervisorPeers;

  /// Test seam: 替代 [resumeAll] 读库的 peer 列表。
  @visibleForTesting
  List<PairedPeer>? debugResumePeers;

  /// Test seam: 拦截所有路径上的真实拨号（看门狗 / 定时器 / resumeAll / 手动重试）。
  @visibleForTesting
  Future<void> Function(PairedPeer peer)? debugDoConnectOverride;

  /// Test seam: 直接驱动一次看门狗巡检（不依赖真实 Timer / SQLite）。
  /// 巡检已改为纯同步，读库挂起也不可能被它卡住。
  @visibleForTesting
  void debugRunReconnectSupervisor() => _superviseReconnects();

  /// Test seam: 模拟一次卡住的拨号尝试（不要求该 peer 在缓存里）。
  @visibleForTesting
  void debugMarkStuckAttempt(String peerId, DateTime since) {
    _connecting.add(peerId);
    _connectingSince[peerId] = since;
    _connectProgress[peerId] = since;
    final gen = ++_nextConnectGen;
    _attemptToken[peerId] = gen;
  }

  @visibleForTesting
  bool debugIsConnecting(String peerId) => _connecting.contains(peerId);

  @visibleForTesting
  bool debugIsAutoReconnectPaused(String peerId) =>
      _pausedAutoReconnect.contains(peerId);

  @visibleForTesting
  bool debugHasReconnectTimer(String peerId) =>
      _reconnectTimers.containsKey(peerId);

  @visibleForTesting
  bool debugHasPendingAttempt(String peerId) =>
      _attemptToken.containsKey(peerId);

  /// 全局代次计数；用于验证 stop() 之后不会回退复用。
  @visibleForTesting
  int get debugConnectGen => _nextConnectGen;

  @visibleForTesting
  int debugConnectingGen(String peerId) => _attemptToken[peerId] ?? -1;

  /// 驱动真实的 finally 判定，验证旧代次不会误清新尝试。
  @visibleForTesting
  void debugFinishConnectAttempt(String peerId, int gen) =>
      _finishConnectAttempt(peerId, gen);

  @visibleForTesting
  void debugMarkKeyMismatch(String peerId) => _keyMismatchPeers.add(peerId);

  @visibleForTesting
  bool debugIsKeyMismatch(String peerId) => _keyMismatchPeers.contains(peerId);

  /// 测试里模拟「完整启动完成」，避免 resumeAll 再去跑真实 DB 初始化。
  @visibleForTesting
  void debugSetRunning(bool value) {
    _running = value;
    _startCompleted = value;
  }

  @visibleForTesting
  void debugScheduleReconnect(PairedPeer peer, {Duration? delay}) =>
      _scheduleReconnect(peer, delay: delay);

  /// 入站连接监听（Channel 隧道）
  StreamSubscription? _bridgeSub;

  /// 入站连接监听（本地网络）
  StreamSubscription? _localSub;

  /// 是否已启动
  bool _running = false;

  /// start() 的初始化是否完整跑完。失败时保留 [_running]=true 让看门狗能
  /// 继续补链，但下次 start() 仍会把入站监听 / 本地服务器重新初始化一遍。
  bool _startCompleted = false;

  /// 上次因「读已关闭的 socket」丢掉废连接的时间。短时间内的重复抛错只处理一次。
  DateTime? _lastClosedSocketRecovery;

  /// 恢复前台刷新连接前的征询钩子：返回 true 表示该 peer 有在途的 agent
  /// 交互（审批待决 / 流式输出中），连接绝不能被掐断重建。
  /// 由 PeerAgentClientService 启动时注册，避免 manager 反向依赖上层服务。
  bool Function(String peerId)? hasInFlightTurnForPeer;

  /// Test seam: 替代真实连接上的发送尝试（不依赖握手 / socket）。
  @visibleForTesting
  Future<bool> Function(String peerId, Map<String, dynamic> json)?
      debugTrySendControlOverride;

  /// Test seam: 替代发送前的连接可用性检查（探活）。
  @visibleForTesting
  Future<bool> Function(String peerId)? debugCanSendNowOverride;

  /// 发送前探活的超时，与 [PeerConnection.defaultProbeTimeout] 对齐。
  /// 事件驱动探活（收到任意原始帧即完成）已经修掉大帧阻塞 `_recvLock` 造成
  /// 的误杀；[sendControl] 把探活时间计入同一条绝对截止线，不再放宽到 6s。
  static const Duration _preSendProbeTimeout = PeerConnection.defaultProbeTimeout;

  /// 最近这段时间收到过对端帧 → 连接已被证明是活的，不再额外探活。
  /// 对齐心跳周期（15s）：空闲连接唯一入站帧就是每 15s 一次的 pong，
  /// 窗口小于心跳会让每次空闲期发送都白付一次 ping。半开连接的兜底是
  /// [PeerConnection.lastReceivedAt] 的解码停滞判定 + 60s 活性超时。
  static const Duration _preSendFreshWindow = Duration(seconds: 15);

  // ── 事件流 ──────────────────────────────────────────────────────────

  /// 所有 peer 的消息流
  final _messageController = StreamController<PeerMessage>.broadcast();
  Stream<PeerMessage> get messages => _messageController.stream;

  /// 回执事件流（消息状态更新：delivered / read）
  final _ackController = StreamController<PeerAckEvent>.broadcast();
  Stream<PeerAckEvent> get ackEvents => _ackController.stream;

  /// 控制消息事件流（agent-over-peer）。供 host/client 服务订阅。
  final _controlController = StreamController<PeerControlEvent>.broadcast();
  Stream<PeerControlEvent> get controlEvents => _controlController.stream;

  /// store 二进制读块（Noise 明文 `SPB1`）。
  final _binaryController = StreamController<PeerBinaryEvent>.broadcast();
  Stream<PeerBinaryEvent> get binaryEvents => _binaryController.stream;

  /// 连接状态变化事件
  final _eventController = StreamController<PeerConnectionEvent>.broadcast();
  Stream<PeerConnectionEvent> get events => _eventController.stream;

  /// peer 列表变化事件（新增配对 / 删除配对 / 连接建立）——供会话列表、设备列表刷新。
  /// 与 [events] 区分：events 关注单个连接状态，这里关注「集合发生增删」。
  final _peerListChangedController = StreamController<void>.broadcast();
  Stream<void> get peerListChanged => _peerListChangedController.stream;

  /// 主动通知 peer 列表发生变化（如配对成功保存后）。
  void notifyPeerListChanged() {
    if (!_peerListChangedController.isClosed) {
      _peerListChangedController.add(null);
    }
  }

  /// 测试里模拟一条连接事件，让依赖 [events] 的页面走刷新路径。
  @visibleForTesting
  void debugEmitEvent(PeerConnectionEvent event) {
    if (!_eventController.isClosed) {
      _eventController.add(event);
    }
  }

  // ── 公开 API ─────────────────────────────────────────────────────────

  /// 启动管理器：加载所有已配对设备，尝试重连，监听入站连接
  Future<void> start() async {
    if (_running && _startCompleted) return;
    _running = true;

    // 先起看门狗：下面任何 await 抛错（Android 启动期读库异常很常见，
    // bootstrap 会吞掉）都不能留下「_running=true 但没有任何兜底」的半启动态。
    _startReconnectSupervisor();
    try {
      await _storage.ensureDeviceTables();

      // 确保本地 P2P 服务器运行（接收入站连接）
      if (!PeerLocalServer.instance.isRunning) {
        try {
          await PeerLocalServer.instance.start();
        } catch (e) {
          _log.warning('Failed to start local P2P server: $e', tag: _tag);
        }
      }

      // 监听入站连接（仅注册一次）
      _bridgeSub ??= PeerChannelBridge.instance.incomingConnections.listen(
        _handleIncomingConnection,
      );
      _localSub ??= PeerLocalServer.instance.incomingConnections.listen(
        _handleIncomingConnection,
      );

      // 加载所有已配对设备，尝试连接
      final peers = await _storage.loadAllPeers();
      for (final peer in peers) {
        _supervisorPeers[peer.id] = peer;
        if (!peer.isBlocked && _autoReconnectAllowed(peer.id)) {
          _scheduleReconnect(peer, delay: Duration.zero);
        }
      }
      _peerCacheLoaded = true;
      _startCompleted = true;

      _log.info('PeerConnectionManager started, ${peers.length} peers loaded',
          tag: _tag);
    } catch (e) {
      // 不回滚 _running：看门狗稍后自己按超时重拉一次 peer 列表并补链，
      // 而不是留下「谁都不管」的死状态。下次 start() 会重跑完整初始化。
      _log.warning('PeerConnectionManager start failed: $e', tag: _tag);
      rethrow;
    }
  }

  /// 停止管理器：断开所有连接
  Future<void> stop() async {
    _running = false;
    _startCompleted = false;
    _bridgeSub?.cancel();
    _bridgeSub = null;
    _localSub?.cancel();
    _localSub = null;

    _reconnectSupervisor?.cancel();
    _reconnectSupervisor = null;
    for (final timer in _reconnectTimers.values) {
      timer.cancel();
    }
    _reconnectTimers.clear();
    for (final timer in _fallbackTimers.values) {
      timer.cancel();
    }
    _fallbackTimers.clear();
    _reconnectAttempts.clear();
    _pausedAutoReconnect.clear();
    _connecting.clear();
    _connectingSince.clear();
    _connectProgress.clear();
    _attemptToken.clear();
    _supervisorPeers.clear();
    _peerCacheLoaded = false;
    _refreshingPeerCache = false;
    // 注意：_nextConnectGen 是进程级单调计数，故意不清——否则 stop→start
    // 后旧拨号与新拨号会拿到同一个 gen，旧 finally 会误清新状态。

    for (final subs in _connectionSubs.values) {
      for (final sub in subs) {
        sub.cancel();
      }
    }
    _connectionSubs.clear();

    for (final conn in _connections.values) {
      await conn.close();
    }
    _connections.clear();

    _log.info('PeerConnectionManager stopped', tag: _tag);
  }

  /// 暂停某个 peer 的自动重连。
  ///
  /// 调试页（app 帧 echo 延迟 spike）会自己开一条到同一主机的连接；manager
  /// 若继续定时重连 / 接收入站替换，就会和它互踢，测出来的延迟全是重连抖动。
  /// 只有显式调用才生效，默认行为不变。
  void pauseAutoReconnect(String peerId) {
    _pausedAutoReconnect.add(peerId);
    _reconnectTimers.remove(peerId)?.cancel();
    _fallbackTimers.remove(peerId)?.cancel();
    // 只拦「新发起」不够：测量开始时可能已有一轮 _doConnect 在途。
    // 作废旧代次，_doConnectInner 每个 await 后的 _isCurrentAttempt 会立刻
    // 退出，避免它在测量期间建好连接、把主机上的调试连接顶掉。
    if (_connecting.contains(peerId)) {
      _invalidateAttempt(peerId);
    }
  }

  /// 解除暂停并恢复主连接。已经 connected 就不动；否则补一条后台重连链并
  /// 用内部 _doConnect 拨一次。不用 public connectToPeer（会 start() 重启
  /// 已停的 manager、清 4403 粘滞、覆盖 peer 缓存、广播 error、阻塞 UI），
  /// 也不用 _triggerImmediateReconnect（会读 SQLite，需要 binding）。
  Future<void> resumeAutoReconnect(String peerId, PairedPeer peer) async {
    _pausedAutoReconnect.remove(peerId);
    final conn = _connections[peerId];
    if (conn != null && conn.state == PeerConnectionState.connected) return;
    _supervisorPeers[peerId] = peer;
    _ensureReconnectChain(peer);
    try {
      await _doConnect(peer, ignoreTieBreak: true);
    } catch (e) {
      // 后台重连链仍会兜底；调试页的 finally 不该因为恢复失败而抛错。
      _log.debug('resumeAutoReconnect failed for $peerId: $e', tag: _tag);
    }
  }

  /// App 恢复前台时调用 — 主动重连所有 peer。
  ///
  /// [backgroundedFor] 为本次后台停留时长。移动系统在较长时间后台会挂起 / 关闭
  /// 套接字，使现有连接变成「半开」陈旧连接（状态仍是 connected 但实际已失效）。
  /// 因此后台较久时刷新连接。
  ///
  /// 但桌面端（macOS/Windows）切后台 / 锁屏**不会**挂起 socket——连接上的流式
  /// 数据往往仍在正常流动。此时无脑掐断重建会打断在途流。所以 forceRefresh
  /// 不再直接关闭连接，而是逐层确认：
  /// 1. worker 有在途 CLI 流 → 原样保留（断连时 hub 会给流补错误终态）；
  /// 2. 探活（ping→pong）成功 → 连接确实还活着，保留；
  /// 3. 探活失败 → 真正的半开连接，关闭并重建。
  ///
  /// 用户对话的 agent turn 不随连接断开取消，重连后由 attach / resume 按
  /// 「当前连接」续上，所以即使有在途 turn 也要探活——手机息屏后最常见的就是
  /// 这种状态仍是 connected 的半开连接。
  ///
  /// 刚恢复的一方此前很可能不可达（息屏 / 后台），对端无法连入，所以这里一律由
  /// 本机「主动发起」连接（ignoreTieBreak），重复连接交给 glare 收敛器处理。
  /// [fromForeground] 为 true 时才是用户真的亮屏 / 回前台；切网触发的
  /// resumeAll 不传。只有前者允许清 4403 粘滞标记，避免每次 Wi-Fi 抖动
  /// 都向密钥失配的主机拨一次并弹一次「请重新配对」。
  Future<void> resumeAll({
    Duration? backgroundedFor,
    bool fromForeground = false,
  }) async {
    if (!_running || !_startCompleted) {
      try {
        await start();
      } catch (e) {
        // 生命周期 / 切网都是 fire-and-forget 调用，不能让初始化异常冒成
        // 未捕获的 zone 错误；看门狗仍在跑，会继续补链。
        _log.warning('Retry start during resume failed: $e', tag: _tag);
      }
      return;
    }
    final forceRefresh = backgroundedFor == null ||
        backgroundedFor > const Duration(seconds: 20);
    _log.info(
      'Resuming peer connections (forceRefresh=$forceRefresh, '
      'bg=${backgroundedFor?.inSeconds ?? '?'}s, fg=$fromForeground)',
      tag: _tag,
    );
    final peers = debugResumePeers ?? await _storage.loadAllPeers();
    for (final peer in peers) {
      _supervisorPeers[peer.id] = peer;
    }
    if (peers.isNotEmpty) _peerCacheLoaded = true;

    // 探活先并发跑完：旧实现在下面的循环里逐台 await，N 台半开连接会
    // 串行吃掉 N × 3s，最后一台的重连要等十几秒才启动。
    final probeResults = <String, bool>{};
    final probeTargets = <String, PeerConnection>{};
    if (forceRefresh) {
      final probes = <Future<void>>[];
      for (final peer in peers) {
        if (peer.isBlocked || !_autoReconnectAllowed(peer.id)) continue;
        final conn = _connections[peer.id];
        if (conn == null || conn.state != PeerConnectionState.connected) {
          continue;
        }
        if (peer.effectiveRole == NodeRole.worker &&
            hasInFlightTurnForPeer?.call(peer.id) == true) {
          continue;
        }
        probeTargets[peer.id] = conn;
        probes.add(() async {
          probeResults[peer.id] = await conn.probeLiveness(
            timeout: PeerConnection.defaultProbeTimeout,
          );
        }());
      }
      await Future.wait(probes);
    }

    // 长时间后台回来：息屏前挂起的那次拨号必然已经死了（socket 被系统回收、
    // 平台通道冻结）。不等看门狗下一轮巡检，立刻复位并重拨，才能做到
    // 「亮屏后几十秒内自动恢复」；看门狗仍作为前台期间的兜底。
    // 只有真正回前台才做这个快速复位。network_monitor_service 每次切网都
    // 传一个合成的 1 分钟 backgroundedFor，若也走这里，正处于 8s 平台通道
    // 读取中的合法拨号会被反复掐断；切网场景交给看门狗按无进展裁决即可。
    if (fromForeground &&
        backgroundedFor != null &&
        backgroundedFor > const Duration(seconds: 20)) {
      final now = DateTime.now();
      for (final peer in peers) {
        final progress = _connectProgress[peer.id];
        if (progress != null &&
            _elapsedSince(progress, now) > _resumedStuckAfter) {
          _forceResetConnectAttempt(peer.id, peer);
        }
      }
    }

    for (final peer in peers) {
      if (peer.isBlocked || !_autoReconnectAllowed(peer.id)) continue;
      final conn = _connections[peer.id];
      final isConnected =
          conn != null && conn.state == PeerConnectionState.connected;
      // 短暂后台且仍连接 → 大概率有效，保留，不打断
      if (isConnected && !forceRefresh) continue;

      if (isConnected) {
        // worker 的 CLI 流在断线时会被 hub 的 fail_streams_for 补错误终态，
        // 保留旧行为；用户对话的 agent turn 不随连接断开取消，重连后由
        // attach / resume 按「当前连接」续上，所以不能因为有在途 turn
        // 就跳过探活 —— 手机息屏后最常见的正是这种半开连接。
        if (peer.effectiveRole == NodeRole.worker &&
            hasInFlightTurnForPeer?.call(peer.id) == true) {
          _log.info(
            'Resume: keep worker ${peer.deviceName} connection '
            '(in-flight stream)',
            tag: _tag,
          );
          continue;
        }
        // 结果已在循环前并发取回。若探活期间入站连接把这条 conn 顶替了，
        // 旧结果不再适用：新连接刚建立，按存活处理，不能拿旧的 false 掐断它。
        final alive = identical(probeTargets[peer.id], conn)
            ? (probeResults[peer.id] ?? false)
            : true;
        if (alive) {
          _log.debug(
            'Resume: ${peer.deviceName} connection alive after probe, keep',
            tag: _tag,
          );
          continue;
        }
        _log.info(
          'Resume: ${peer.deviceName} connection failed liveness probe '
          '(inFlight=${hasInFlightTurnForPeer?.call(peer.id) == true}), '
          'rebuilding',
          tag: _tag,
        );
      }

      // 取消遗留定时器、重置退避，准备立即主动发起。
      // 只有真正回前台才给 4403 一次机会（可能刚在主机上重新配过对）；
      // 切网触发的 resumeAll 不清，保持「停下来等用户重新配对」的语义。
      _reconnectTimers[peer.id]?.cancel();
      _reconnectTimers.remove(peer.id);
      _fallbackTimers[peer.id]?.cancel();
      _fallbackTimers.remove(peer.id);
      _reconnectAttempts.remove(peer.id);
      if (fromForeground) _keyMismatchPeers.remove(peer.id);

      // 关闭可能已半开失效的旧连接，强制重建（否则 _doConnect 会因「已连接」跳过）。
      // 探活期间连接可能已被入站替换 —— _dropStaleConnection 内部会核对身份。
      if (isConnected) {
        await _dropStaleConnection(peer.id, conn);
      }

      // 旧写法只 fire-and-forget 发一次拨号，把恢复全押在它身上：一旦这次
      // 拨号卡在无超时的 await（Android 息屏恢复时常见），定时器已全被
      // cancel，App 就永久停在「主机离线」。先排一条保底重连链再拨号。
      _ensureReconnectChain(peer);
      // 主动发起（忽略 tie-break）。不 await，让各 peer 并发连接。
      _doConnect(peer, ignoreTieBreak: true);
    }
  }

  /// 获取所有已配对设备（含实时连接状态）
  Future<List<PairedPeer>> getAllPeers() async {
    // 确保表已创建
    await _storage.ensureTables();
    final peers = await _storage.loadAllPeers();
    return peers.map((p) {
      final conn = _connections[p.id];
      if (conn != null) {
        return p.copyWith(state: conn.state);
      }
      return p;
    }).toList();
  }

  /// 主动连接指定 peer（自动确保管理器已启动）。
  ///
  /// 若最终未连上，抛出 [StateError] 供 UI 提示；后台重连仍由
  /// [_scheduleReconnect] 静默继续，避免刷屏。
  Future<void> connectToPeer(
    PairedPeer peer, {
    bool ignoreTieBreak = false,
  }) async {
    // 确保管理器已启动（监听入站连接 + 本地服务器运行）
    await start();

    if (_connections.containsKey(peer.id) &&
        _connections[peer.id]!.state == PeerConnectionState.connected) {
      return; // 已连接
    }

    // 用户主动点「重试」时，若上一次拨号已经卡住，必须能立刻打断。
    // 否则 connectToPeer 只会在 _connecting 上干等 25s 再抛「请重试」，
    // 这正是「显示主机离线、点重试也没用」的直接原因。
    _keyMismatchPeers.remove(peer.id);
    // 用户显式拿这个 peer 来连，说明它有效：解除可能的「已删除」缓存判断。
    _supervisorPeers[peer.id] = peer;
    final since = _connectingSince[peer.id];
    if (_connecting.contains(peer.id) &&
        since != null &&
        _elapsedSince(since, DateTime.now()) > _manualRetryStuckAfter) {
      _forceResetConnectAttempt(peer.id, peer);
    }

    // 配对刚结束时，后台已经在连。外网比局域网慢，这里直接返回的话登录页会
    // 在连上之前就报「无法连接」，储物袋名字也就取不到。
    if (!_connecting.contains(peer.id)) {
      await _doConnect(
        peer,
        ignoreTieBreak: ignoreTieBreak,
        connectionTraceTrigger: 'user',
      );
    }
    // 准备阶段还没有写 _connecting，但 _attemptToken 已经在途；这个窗口
    // 也必须等，否则「后台刚起飞、用户立刻点连接」会误报无法连接。
    if (_connecting.contains(peer.id) || _attemptToken.containsKey(peer.id)) {
      await _waitForConnectAttempt(peer.id);
    }

    final conn = _connections[peer.id];
    if (conn == null || conn.state != PeerConnectionState.connected) {
      final message = _keyMismatchPeers.contains(peer.id)
          ? _keyMismatchMessage(peer)
          : '无法连接到 ${peer.deviceName}，请确认对方在线后重试';
      _eventController.add(PeerConnectionEvent(
        peerId: peer.id,
        type: PeerConnectionEventType.error,
        data: message,
      ));
      throw StateError(message);
    }
  }

  Future<void> _waitForConnectAttempt(String peerId) async {
    final deadline = DateTime.now().add(const Duration(seconds: 25));
    while (
        (_connecting.contains(peerId) || _attemptToken.containsKey(peerId)) &&
            DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// 作废某个 peer 的所有在途拨号状态。
  ///
  /// disconnectPeer / removePeer 关掉了 conn 却留下 `_connecting` 时，旧的
  /// fire-and-forget 拨号会在已关闭的 conn 上继续跑，并把新一代的状态清掉。
  /// 这里统一放开守卫并推进代次，让旧 future 一恢复就被判为过期。
  void _invalidateAttempt(String peerId) {
    _connecting.remove(peerId);
    _connectingSince.remove(peerId);
    _connectProgress.remove(peerId);
    _attemptToken.remove(peerId);
    ++_nextConnectGen;
  }

  /// 断开与指定 peer 的连接
  Future<void> disconnectPeer(String peerId) async {
    _reconnectTimers[peerId]?.cancel();
    _reconnectTimers.remove(peerId);
    _fallbackTimers[peerId]?.cancel();
    _fallbackTimers.remove(peerId);
    _reconnectAttempts.remove(peerId);
    _invalidateAttempt(peerId);
    _cancelConnectionSubs(peerId);

    final conn = _connections.remove(peerId);
    if (conn != null) {
      await conn.close();
      _eventController.add(PeerConnectionEvent(
        peerId: peerId,
        type: PeerConnectionEventType.disconnected,
      ));
    }
  }

  /// 发送消息给指定 peer。
  ///
  /// - 在线且发送成功 → 标记 sent 并广播 sent 事件（UI 单勾）。
  /// - 在线但发送失败（半开连接 / 会话未就绪）→ 标记 pending 并触发立即重连。
  /// - 离线 → 入待发队列并触发立即重连。
  ///
  /// 待发队列中的消息会在连接恢复后由 [_flushPendingMessages] 自动补发。
  Future<void> sendMessage(String peerId, PeerMessage message) async {
    PeerDeliveryTraceService.instance.beginOutboundMessage(
      peerId: peerId,
      message: message,
    );

    final conn = _connections[peerId];
    if (conn != null && conn.state == PeerConnectionState.connected) {
      try {
        await conn.sendMessage(message);
        await _storage.updateMessageDelivery(
            message.id, PeerMessageDelivery.sent);
        _emitLocalDelivery(message.id, 'sent');
      } catch (e) {
        // 发送失败（如 WiFi 刚断、连接半开）：保留为待发队列，主动重连后补发
        _log.warning('sendMessage failed, queuing: $e', tag: _tag);
        await _storage.updateMessageDelivery(
            message.id, PeerMessageDelivery.pending);
        PeerDeliveryTraceService.instance.recordOutboundSend(
          message.id,
          status: 'queued_offline',
          error: e.toString(),
        );
        _triggerImmediateReconnect(peerId);
      }
    } else {
      // 离线，保存到待发队列，并主动尝试重连以尽快补发
      await _storage.saveMessage(message.copyWith(
        delivery: PeerMessageDelivery.pending,
      ));
      PeerDeliveryTraceService.instance.recordOutboundSend(
        message.id,
        status: 'queued_offline',
      );
      _triggerImmediateReconnect(peerId);
    }
  }

  /// 广播本地投递状态变化（如发送成功 / 补发成功），供打开的聊天页更新气泡状态。
  /// 复用 ack 事件流，status 取值与回执一致（'sent' / 'delivered' / 'read'）。
  void _emitLocalDelivery(String messageId, String status) {
    PeerDeliveryTraceService.instance.recordDeliveryAck(messageId, status);
    if (!_ackController.isClosed) {
      _ackController.add(PeerAckEvent(messageId: messageId, status: status));
    }
  }

  /// 主动触发一次立即重连（重置退避），用于「无法发送时尽快恢复连接」。
  /// 若已连接或正在连接中则跳过，避免打断正在进行的握手。
  Future<void> _triggerImmediateReconnect(String peerId) async {
    if (!_running || _pausedAutoReconnect.contains(peerId)) return;
    final conn = _connections[peerId];
    if (conn != null && conn.state == PeerConnectionState.connected) return;
    if (_connecting.contains(peerId)) return;
    final peer = await _storage.getPeerById(peerId);
    if (peer == null || peer.isBlocked) return;
    // 这条路径本身也是缓存自愈的一条：从库里读到了就登记，后续巡检不再依赖读库。
    _supervisorPeers[peerId] = peer;
    _reconnectAttempts.remove(peerId);
    _scheduleReconnect(peer, delay: Duration.zero);
  }

  /// 发送控制消息给指定 peer（agent-over-peer）。
  ///
  /// 返回是否成功发出。控制消息是请求/响应式的，默认离线不入队。
  ///
  /// [waitForReconnect] 非空时（用户主动发消息的场景），发送前会先做一次
  /// 连接可用性检查（最近没有入站帧时 ping 一次），失败会主动触发一次立即
  /// 重连，并在这段时间内等待连接恢复后重发。切网后旧连接常先变成半开或直接
  /// 断开，而 connectivity 监听的重连还没跑完；不等待的话用户刚发的一条消息
  /// 会立刻看到「配对设备未连接」，而半开连接上则会静默丢帧。
  ///
  /// [abortWhen] 在等待期间轮询，返回 true 时放弃发送（用户已取消）。
  ///
  /// [deadline] 是调用方给的绝对截止时间。无论传的是 [waitForReconnect]
  /// 还是 [deadline]，都在发帧之前先算好一条截止线，发送前的探活也算在
  /// 同一份预算里，而不是探活完再从头等一次完整窗口。
  Future<bool> sendControl(
    String peerId,
    Map<String, dynamic> json, {
    Duration? waitForReconnect,
    DateTime? deadline,
    void Function()? onWaitingForReconnect,
    bool Function()? abortWhen,
  }) async {
    if (abortWhen?.call() ?? false) return false;
    final canWait = waitForReconnect != null || deadline != null;
    // 一条绝对截止线，探活也计入预算：不能再「探活完再从头等 waitForReconnect」，
    // 否则登录 / 凭据续期的外层 timeout 会被 ping 吃掉，5s 的等待窗口被撑成 9s。
    final waitDeadline = canWait
        ? (deadline ??
            DateTime.now().add(waitForReconnect ?? Duration.zero))
        : null;
    // 调用方给的绝对截止线在进入 sendControl 前就已过期时，连首次发送都不要
    // 尝试：上层已经放弃这一帧，补发只会造成重复控制帧。
    if (waitDeadline != null && !waitDeadline.isAfter(DateTime.now())) {
      return false;
    }
    // 用户主动发消息时先确认连接真的通：半开连接上 sink.add 会静默成功，
    // 帧其实到不了对端（切网 / NAT 超时后最常见）。不探活的话消息看起来
    // 发出去了，实际要等 120s 活性超时才会发现。
    var canSendNow = true;
    if (canWait) {
      canSendNow = await _canSendNow(peerId);
      // 探活期间用户可能已经点了停止。
      if (abortWhen?.call() ?? false) return false;
      // 只有「探活期间才耗尽预算」仍保留首次 _trySendControl：
      // waitForReconnect 比探活还短时，登录 / 凭据续期帧不能直接丢掉；
      // 后续重试循环再按截止线统一裁决。
    }
    if (canSendNow &&
        await _trySendControl(
          peerId,
          json,
          dropStaleOnError: canWait,
        )) {
      return true;
    }
    if (!canWait) return false;

    onWaitingForReconnect?.call();
    _ensureReconnectScheduled(peerId);
    while (DateTime.now().isBefore(waitDeadline!)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (abortWhen?.call() ?? false) return false;
      if (await _trySendControl(
        peerId,
        json,
        dropStaleOnError: true,
      )) {
        return true;
      }
      _ensureReconnectScheduled(peerId);
    }
    return false;
  }

  /// 发送前的连接可用性检查。
  ///
  /// 半开连接（切网 / NAT 超时 / 对端被冻结）不会触发 onDone，`state` 仍是
  /// connected，`sink.add` 也照样成功 —— 但帧到不了对端。最近
  /// [_preSendFreshWindow] 内收到过对端帧时直接放行；否则 ping 一次，
  /// 等对端任意入站帧。探活失败就丢掉这条连接，让 [sendControl] 走既有的
  /// 「立即重连 + 等待补发」路径。
  Future<bool> _canSendNow(String peerId) async {
    final override = debugCanSendNowOverride;
    if (override != null) return override(peerId);
    // 单测用 debugTrySendControlOverride 直接模拟发送，不触发真实探活。
    if (debugTrySendControlOverride != null) return true;

    final conn = _connections[peerId];
    if (conn == null || conn.state != PeerConnectionState.connected) {
      return false;
    }
    final received = conn.lastReceivedAt;
    if (received != null &&
        DateTime.now().difference(received) < _preSendFreshWindow) {
      return true;
    }

    final alive = await conn.probeLiveness(timeout: _preSendProbeTimeout);
    if (alive) return true;

    _log.warning(
      'pre-send liveness probe failed for $peerId — dropping stale connection',
      tag: _tag,
    );
    await _dropStaleConnection(peerId, conn);
    return false;
  }

  /// 等待重连期间保证有一条重连链在跑。
  ///
  /// 连接刚建立又立刻在发送时失败（半开 / Noise 未就绪）会被
  /// [_dropStaleConnection] 丢掉，此时没有 _onDisconnected 来调度重连，
  /// 需要在这里补一次；但已有退避中的重试时不要重置退避。
  void _ensureReconnectScheduled(String peerId) {
    if (!_running || _pausedAutoReconnect.contains(peerId)) return;
    if (_keyMismatchPeers.contains(peerId)) return;
    if (_connecting.contains(peerId)) return;
    final attempts = _reconnectAttempts[peerId] ?? 0;
    if (attempts > 0 && _reconnectTimers.containsKey(peerId)) return;
    unawaited(_triggerImmediateReconnect(peerId));
  }

  // ── 重连看门狗 ───────────────────────────────────────────────────────

  void _startReconnectSupervisor() {
    _reconnectSupervisor?.cancel();
    _reconnectSupervisor = Timer.periodic(
      _supervisorInterval,
      (_) => _superviseReconnects(),
    );
  }

  /// 只在缓存尚未就绪时补一次读库，且绝不阻塞巡检本身。
  /// 启动期读库抛错被 bootstrap 吞掉后，靠这条路径自愈。
  void _maybeRefreshPeerCache() {
    if (_peerCacheLoaded || _refreshingPeerCache || !_running) return;
    if (debugSupervisorPeers != null) return;
    _refreshingPeerCache = true;
    unawaited(
      _storage
          .loadAllPeers()
          .timeout(const Duration(seconds: 3))
          .then((peers) {
            for (final peer in peers) {
              _supervisorPeers[peer.id] = peer;
            }
            _peerCacheLoaded = true;
          })
          .catchError((Object _) {})
          .whenComplete(() {
            _refreshingPeerCache = false;
          }),
    );
  }

  /// 巡检一次：**纯同步**，不 await 数据库 / 平台通道 / 任何单次拨号。
  ///
  /// 评审指出旧实现第一步 `await _storage.getPeerById` 挂起时，整个巡检
  /// 停在那里，连「给所有离线设备补链」都走不到；而平台通道挂起正是要兜
  /// 的故障。现在复位只看内存记账，补链只读内存缓存，读库失败/挂起都
  /// 影响不到这两步。
  void _superviseReconnects() {
    if (!_running) return;
    _maybeRefreshPeerCache();
    final now = DateTime.now();

    // 1) 复位「无进展」的拨号尝试。没有 peer 对象也能复位——删除配对
    // 后残留的记账同样要清掉，不能依赖读库是否查得到。
    for (final entry in _connectProgress.entries.toList()) {
      if (_pausedAutoReconnect.contains(entry.key)) continue;
      if (_elapsedSince(entry.value, now) < _noProgressTimeout) continue;
      _forceResetConnectAttempt(entry.key);
    }

    // 2) 补链。
    final peers = debugSupervisorPeers ?? _supervisorPeers.values.toList();
    for (final peer in peers) {
      if (peer.isBlocked || _pausedAutoReconnect.contains(peer.id)) continue;
      if (!_autoReconnectAllowed(peer.id)) continue;
      _ensureReconnectChain(peer);
    }
  }

  bool _isKnownPeer(String peerId) {
    final injected = debugSupervisorPeers;
    if (injected != null) {
      for (final peer in injected) {
        if (peer.id == peerId) return true;
      }
      return false;
    }
    return _supervisorPeers.containsKey(peerId);
  }

  /// 保证这个 peer 只要没连上，就一定存在一条「未来会触发」的重连链。
  void _ensureReconnectChain(PairedPeer peer) {
    if (!_running || _pausedAutoReconnect.contains(peer.id)) return;
    // 已删除配对：stale 定时器 / 旧拨号的 finally 都不能再把链拉起来。
    if (!_isKnownPeer(peer.id)) return;
    final conn = _connections[peer.id];
    if (conn != null && conn.state == PeerConnectionState.connected) return;
    if (_keyMismatchPeers.contains(peer.id)) return;
    if (_reconnectTimers.containsKey(peer.id) ||
        _fallbackTimers.containsKey(peer.id)) {
      return;
    }
    if (_connecting.contains(peer.id)) {
      // 有在途尝试：卡死检测会复位它，但仍排一条保底定时器，避免连
      // 「未来的触发点」都没有。
      _scheduleReconnect(peer, delay: _supervisorInterval);
      return;
    }
    _log.info('Reconnect chain missing for ${peer.deviceName}; re-arming',
        tag: _tag);
    // 不传 delay，走既有的 2s→30s 指数退避。用 Duration.zero 会在存储/平台
    // 通道持续抛错的异常路径上形成零延迟重试循环。
    _scheduleReconnect(peer);
  }

  /// 强制复位卡死的拨号尝试：放开 [_connecting] 守卫、丢掉半成品连接，
  /// 并立刻排一次重连。[peer] 可以不传，此时从内存缓存里取。
  void _forceResetConnectAttempt(String peerId, [PairedPeer? peer]) {
    peer ??= _supervisorPeers[peerId];
    _log.warning(
      'Connect attempt to ${peer?.deviceName ?? peerId} made no progress for '
      '${_noProgressTimeout.inSeconds}s; forcing reconnect',
      tag: _tag,
    );
    _invalidateAttempt(peerId);
    final conn = _connections[peerId];
    if (conn != null && conn.state != PeerConnectionState.connected) {
      _connections.remove(peerId);
      _cancelConnectionSubs(peerId);
      unawaited(conn.close().then((_) {}, onError: (Object _) {}));
    }
    _reconnectTimers[peerId]?.cancel();
    _reconnectTimers.remove(peerId);
    _reconnectAttempts.remove(peerId);
    if (peer != null) _ensureReconnectChain(peer);
  }

  /// dart:io 在 TLS 读事件已经排队后关掉 socket，异常不会进 WebSocket 的
  /// onDone。这里把已经不在 OPEN 的连接丢掉并立刻重连，工作流页才能重新拉到运行。
  ///
  /// 2 秒内的重复抛错只处理一次，避免关 socket 时的连锁错误把退避打乱。
  Future<void> dropClosedTransports() async {
    if (!_running) return;
    final now = DateTime.now();
    final last = _lastClosedSocketRecovery;
    if (last != null && now.difference(last) < const Duration(seconds: 2)) {
      return;
    }
    final closed = <String, PeerConnection>{};
    for (final entry in _connections.entries) {
      if (entry.value.socketIsClosed) closed[entry.key] = entry.value;
    }
    if (closed.isEmpty) return;
    _lastClosedSocketRecovery = now;
    for (final entry in closed.entries) {
      _log.warning(
        'Dropping closed socket for ${entry.key}',
        tag: _tag,
      );
      await _dropStaleConnection(entry.key, entry.value);
      await _triggerImmediateReconnect(entry.key);
    }
  }

  /// 单次发送尝试：未连接返回 false；连接上发送抛错则顺手丢掉这条半开连接，
  /// 让后续 [_triggerImmediateReconnect] 能真正重建（否则 state 仍是 connected
  /// 会被 _triggerImmediateReconnect 直接跳过）。
  ///
  /// [dropStaleOnError] 只对「会等待重连」的调用方开启：普通控制帧调用保持
  /// 原有语义，避免离线广播时反复重置重连退避。传输层已经死掉（socket 已关、
  /// 会话未就绪）时仍然丢掉，否则工作流请求会一直写进废连接。
  Future<bool> _trySendControl(
    String peerId,
    Map<String, dynamic> json, {
    bool dropStaleOnError = false,
  }) async {
    final override = debugTrySendControlOverride;
    if (override != null) return override(peerId, json);

    final conn = _connections[peerId];
    if (conn == null || conn.state != PeerConnectionState.connected) {
      return false;
    }
    try {
      await conn.sendControl(json);
      return true;
    } catch (e) {
      _log.warning('sendControl failed: $e', tag: _tag);
      final dead = sendFailureIsDeadTransport(
        e,
        socketClosed: conn.socketIsClosed,
      );
      if (dropStaleOnError || dead) {
        await _dropStaleConnection(peerId, conn);
        if (dead && !dropStaleOnError) {
          unawaited(_triggerImmediateReconnect(peerId));
        }
      }
      return false;
    }
  }

  Future<void> _dropStaleConnection(
    String peerId,
    PeerConnection conn,
  ) async {
    if (!identical(_connections[peerId], conn)) return;
    _connections.remove(peerId);
    // 取消订阅避免 close() 再触发一次 _onDisconnected 的 2s 退避重连；
    // 调用方紧接着会用零延迟的 _triggerImmediateReconnect 重建。
    _cancelConnectionSubs(peerId);
    // 主动丢弃不会走 _onDisconnected。补一次 disconnected 让上层把在途
    // turn 标成 suspended，重连后才会发 resume_req 补齐断线期间的正文。
    // 不调 _onDisconnected：它会再排一次 2s 退避重连，和调用方的立即
    // 重连打架。stale 标记让上层只 suspend，不把 agent 闪成离线。
    //
    // 必须在 close() 之前发：关连接期间可能有新入站连接装上并广播
    // connected，若 stale 事件晚于它，上层会先 resume 再 suspend，之后没有
    // 新的 connected 来救，在途 turn 就卡在挂起态了。
    if (!_eventController.isClosed) {
      _eventController.add(PeerConnectionEvent(
        peerId: peerId,
        type: PeerConnectionEventType.disconnected,
        data: const {'stale': true},
      ));
    }
    await conn.close();
  }

  /// 发送 Noise 明文二进制（store 读块）。未连接时返回 false。
  Future<bool> sendPlain(String peerId, Uint8List plaintext) async {
    final conn = _connections[peerId];
    if (conn != null && conn.state == PeerConnectionState.connected) {
      try {
        await conn.sendPlain(plaintext);
        return true;
      } catch (e) {
        _log.warning('sendPlain failed: $e', tag: _tag);
        return false;
      }
    }
    return false;
  }

  /// 当前已连接的 peerId 列表。
  List<String> get connectedPeerIds => _connections.entries
      .where((e) => e.value.state == PeerConnectionState.connected)
      .map((e) => e.key)
      .toList();

  /// 标记消息已读并发送已读回执给对方
  Future<void> markMessagesAsRead(
      String peerId, List<String> messageIds) async {
    if (messageIds.isEmpty) return;
    final conn = _connections[peerId];
    if (conn != null && conn.state == PeerConnectionState.connected) {
      await conn.sendReadReceipts(messageIds);
    }
    // 不管是否在线，本地都标记已读
    for (final id in messageIds) {
      await _storage.updateMessageDelivery(id, PeerMessageDelivery.read);
    }
  }

  /// 删除配对并断开连接。主机上这台 Hub 的名册卡留下，只清拨号。
  Future<void> removePeer(String peerId) async {
    String? fingerprint;
    try {
      fingerprint = (await _storage.getPeerById(peerId))?.fingerprint;
    } catch (e) {
      _log.warning('卸掉设备前读不到指纹: $e', tag: _tag);
    }
    await disconnectPeer(peerId);
    await _storage.removePeer(peerId);
    // 清理重连/回退状态，避免删除后又被定时器拉起。
    // disconnectPeer 已作废在途拨号；这里再把 peer 从看门狗缓存里摘掉，
    // 否则旧拨号恢复后 wrapper 的 finally 会用 stale peer 无限重拨已删主机。
    _supervisorPeers.remove(peerId);
    _reconnectTimers.remove(peerId)?.cancel();
    _fallbackTimers.remove(peerId)?.cancel();
    _reconnectAttempts.remove(peerId);
    _keyMismatchPeers.remove(peerId);
    _invalidateAttempt(peerId);
    _log.info('Peer removed: $peerId', tag: _tag);
    notifyPeerListChanged();
    final hub = fingerprint?.trim() ?? '';
    if (hub.isEmpty) return;
    try {
      await PouchRosterSync.detachHub(
        root: await StoreService.instance.storeRoot(),
        hubFingerprint: hub,
      );
    } catch (e) {
      _log.warning('名册拨号没有清掉: $e', tag: _tag);
    }
  }

  /// 获取指定 peer 的连接状态
  PeerConnectionState getPeerState(String peerId) {
    return _connections[peerId]?.state ?? PeerConnectionState.disconnected;
  }

  // ── 内部方法 ────────────────────────────────────────────────────────

  /// 处理来自 PeerChannelBridge 或 PeerLocalServer 的入站连接
  void _handleIncomingConnection(PeerTunnelStream stream) async {
    _log.info('Incoming peer connection, stream=${stream.streamId}', tag: _tag);

    // 如果 PeerPairingService 正在配对中，由它处理。
    // 这个分支直接 return（不 close）依赖一个不变量：waitingForScanner 只会在
    // PairingService 的本地/隧道两条入站监听都装好之后才置位（见 startPairing），
    // 所以这里放弃的流一定已经有接收方。
    if (PeerPairingService.instance.state ==
        PairingSessionState.waitingForScanner) {
      _log.debug('Pairing in progress, delegating to PairingService',
          tag: _tag);
      return;
    }

    // 已配对设备的重连：执行 Responder 握手，根据公钥匹配 peer
    try {
      await _acceptIncomingConnection(stream);
    } catch (e) {
      _log.error('Failed to accept incoming connection', tag: _tag, error: e);
      PeerDeliveryTraceService.instance.recordConnectionFailure(
        peerId: 'unknown',
        stage: 'accept_incoming',
        error: e.toString(),
      );
      stream.close();
    }
  }

  /// 接受入站连接：执行 Responder 握手，匹配已知 peer
  Future<void> _acceptIncomingConnection(PeerTunnelStream stream) async {
    final allPeers = await _storage.loadAllPeers();
    if (allPeers.isEmpty) {
      _log.debug('No paired peers, rejecting incoming connection', tag: _tag);
      stream.close();
      return;
    }

    // 执行 Noise Responder 握手以获取对方公钥
    final identity = await NoiseIdentity.loadOrCreate();
    final noiseSession = await NoiseSession.responder(
      staticPublicKey: identity.publicKey,
      staticPrivateKey: identity.privateKey,
    );

    // 单一 subscription + relay controller 方案：
    // listen 回调通过闭包变量 `onData` 动态切换行为。
    // 使用普通（非 broadcast）controller：在 PeerConnection 订阅前到达的帧会被
    // 缓冲而非丢弃，避免握手完成瞬间对端立即发数据时丢首帧。
    final relayCtrl = StreamController<Uint8List>();
    final firstMsgCompleter = Completer<Uint8List>();
    var handshakeDone = false;

    final sub = stream.incoming.listen(
      (data) {
        if (!handshakeDone) {
          // 握手阶段：第一条消息交给 completer
          if (!firstMsgCompleter.isCompleted) {
            firstMsgCompleter.complete(data);
          }
          // 握手期间如果有多余消息（不太可能），暂存到 relay
          else {
            relayCtrl.add(data);
          }
        } else {
          // 握手完成后：所有数据转发到 relay
          relayCtrl.add(data);
        }
      },
      onError: (e) {
        if (!firstMsgCompleter.isCompleted) {
          firstMsgCompleter.completeError(e);
        }
        relayCtrl.addError(e);
      },
      onDone: () {
        if (!firstMsgCompleter.isCompleted) {
          firstMsgCompleter
              .completeError(StateError('Stream closed before msg1'));
        }
        relayCtrl.close();
      },
    );

    // 等待 msg1
    Uint8List msg1Raw;
    try {
      msg1Raw =
          await firstMsgCompleter.future.timeout(const Duration(seconds: 15));
    } catch (e) {
      noiseSession.close();
      await sub.cancel();
      stream.close();
      rethrow;
    }

    final msg1Frame = decodeFrame(utf8.decode(msg1Raw));
    if (msg1Frame.t != FrameType.hs) {
      noiseSession.close();
      await sub.cancel();
      stream.close();
      return;
    }

    final result = await noiseSession.readHandshake1(msg1Frame.payload);
    final peerPublicKey = result.peerStaticPublicKey;

    // 通过公钥匹配已配对设备
    PairedPeer? matchedPeer;
    for (final p in allPeers) {
      if (_keysEqual(p.publicKey, peerPublicKey)) {
        matchedPeer = p;
        break;
      }
    }

    if (matchedPeer == null ||
        matchedPeer.isBlocked ||
        !_autoReconnectAllowed(matchedPeer.id)) {
      _log.warning('Incoming connection from unknown/blocked peer, rejecting',
          tag: _tag);
      noiseSession.close();
      await sub.cancel();
      stream.close();
      return;
    }
    // 调试页（app 帧 echo spike）独占一条到同一主机的连接时，入站替换同样
    // 会在主机 LiveHub::attach_live 上把调试连接顶掉。暂停期间直接拒绝这个
    // 已配对 peer 的入站重连；测量结束 resume 后主连接会自己重连回来。
    if (_pausedAutoReconnect.contains(matchedPeer.id)) {
      _log.debug(
          'Incoming connection from ${matchedPeer.deviceName} ignored '
          'while auto-reconnect is paused',
          tag: _tag);
      noiseSession.close();
      await sub.cancel();
      stream.close();
      return;
    }
    var peer = matchedPeer;
    // 入站连接也是「这个 peer 确实存在」的证据：启动期读库失败时靠它把
    // 看门狗缓存补上，之后断线才有重连链。
    _supervisorPeers[peer.id] = peer;
    final cliLoopback = await localCliDialEndpoint(peer.fingerprint);
    if (cliLoopback != null && peer.localEndpoint != cliLoopback) {
      await _storage.updateLocalEndpoint(peer.id, cliLoopback);
      peer = peer.copyWith(localEndpoint: cliLoopback);
    }

    // 从 reconnect msg1 学习对端广告的 channel / local 端点。
    try {
      final map =
          jsonDecode(utf8.decode(result.msg1Payload)) as Map<String, dynamic>;
      final channel = map['channel_endpoint'] as String?;
      final local = map['local_endpoint'] as String?;
      if (channel != null &&
          channel.isNotEmpty &&
          channel != peer.channelEndpoint) {
        await _storage.updateChannelEndpoint(peer.id, channel);
        peer = peer.copyWith(channelEndpoint: channel);
        _log.debug(
          'Learned channel endpoint for ${peer.deviceName}: $channel',
          tag: _tag,
        );
      }
      if (cliLoopback == null &&
          shouldReplaceLocalEndpoint(peer.localEndpoint, local) &&
          !_isOwnLocalEndpoint(local)) {
        await _storage.updateLocalEndpoint(peer.id, local!);
        peer = peer.copyWith(localEndpoint: local);
      }
    } catch (_) {}

    // 学习并持久化对端当前内网地址：换网 / 重连 WiFi 后对端 IP 常会变化。
    // 只刷新 host，保留已有 port/path——本机 Nexuspouch 等节点端口 ≠ 18792，
    // 若强行写成 defaultPort 会把端点学成 App 自己的 PeerLocalServer。
    final learnedAddr = stream.remoteAddress;
    if (cliLoopback == null && learnedAddr != null && learnedAddr.isNotEmpty) {
      final localServer = PeerLocalServer.instance;
      final learnedEndpoint = learnLocalEndpointFromRemoteAddress(
        remoteAddress: learnedAddr,
        existingLocalEndpoint: peer.localEndpoint,
        defaultPort: PeerLocalServer.defaultPort,
        ownHost: localServer.address,
        ownPort: localServer.port,
      );
      if (learnedEndpoint != null &&
          shouldReplaceLocalEndpoint(peer.localEndpoint, learnedEndpoint)) {
        await _storage.updateLocalEndpoint(peer.id, learnedEndpoint);
        peer = peer.copyWith(localEndpoint: learnedEndpoint);
        _log.debug(
          'Learned local endpoint for ${peer.deviceName}: $learnedEndpoint',
          tag: _tag,
        );
      }
    }

    // 重复连接（glare）的确定性收敛 vs. 陈旧半开连接的替换：
    //
    // - 真正的「双向同时建连(glare)」：两端几乎同时互相主动发起，此时本机的
    //   _connecting 集合里一定有该 peer（自己正在发起 outbound）。这种情况下由
    //   「指定发起方」(指纹较小者) 坚持自己的 outbound、拒绝对端 inbound；两端用
    //   同一把尺、计算结果互补，必然收敛到同一条连接。
    //
    // - 「陈旧半开连接」：本机并未在发起连接（_connecting 不含该 peer），只是握着
    //   一条状态仍是 connected、实则已失效的旧连接（切网 / 对端息屏后常见）。对端
    //   此刻主动连入，说明对端已认定旧连接死亡。若仍以「我是指定发起方」为由拒绝
    //   入站、死守旧连接，就会陷入「标题显示已连接、却一直拒绝对端、收不到消息」的
    //   死循环（旧连接要等 120s 活性超时才会被清掉）。因此这种情况必须接受入站、
    //   替换旧连接。
    //
    // 用 _connecting 区分二者：仅当「我此刻正在主动发起对该 peer 的连接」时才视为
    // 真 glare、由指定发起方拒绝入站；否则一律接受入站并替换可能已失效的旧连接。
    final iAmInitiator = _isDesignatedInitiator(
      identity.fingerprintHex,
      peer.fingerprint,
    );
    final iAmActivelyConnecting = _connecting.contains(peer.id);
    if (iAmInitiator && iAmActivelyConnecting) {
      _log.debug(
        'Glare with ${peer.deviceName}: keep my outbound, reject inbound '
        '(designated initiator & actively connecting)',
        tag: _tag,
      );
      PeerDeliveryTraceService.instance.beginConnectionAttempt(
        peerId: peer.id,
        deviceName: peer.deviceName,
        role: 'responder',
        trigger: 'inbound_glare_rejected',
      );
      PeerDeliveryTraceService.instance.recordConnectionFailure(
        peerId: peer.id,
        stage: 'glare_rejected',
        error: 'designated initiator kept outbound',
      );
      noiseSession.close();
      await sub.cancel();
      stream.close();
      return;
    }
    // 其余情况一律接受入站：旧连接（可能已半开失效）会在注册新连接前被关闭。

    PeerDeliveryTraceService.instance.beginConnectionAttempt(
      peerId: peer.id,
      deviceName: peer.deviceName,
      role: 'responder',
      trigger: 'inbound',
    );

    // 发送 msg2 完成握手（附带本机广告端点，供 initiator 学习）
    final advertise = await advertisePeerEndpoints();
    final ackBody = <String, dynamic>{
      'type': 'reconnect_ack',
      'device_id': identity.fingerprintHex,
    };
    if (advertise.local != null) {
      ackBody['local_endpoint'] = advertise.local;
    }
    if (advertise.channel != null) {
      ackBody['channel_endpoint'] = advertise.channel;
    }
    final msg2Payload = Uint8List.fromList(utf8.encode(jsonEncode(ackBody)));
    final msg2 = await noiseSession.writeHandshake2(msg2Payload);
    final frame2 = encodeFrame(Frame(t: FrameType.hs, payload: msg2));
    stream.send(Uint8List.fromList(utf8.encode(frame2)));

    // 标记握手完成 — 后续数据通过 relay 转发给 PeerConnection
    handshakeDone = true;

    // 关闭旧连接，注册新连接
    final oldConn = _connections.remove(peer.id);
    if (oldConn != null) await oldConn.close();
    _reconnectTimers[peer.id]?.cancel();
    _fallbackTimers[peer.id]?.cancel();
    _fallbackTimers.remove(peer.id);

    final conn = PeerConnection.fromEstablishedSession(
      peer: peer,
      noiseSession: noiseSession,
      tunnelStream: stream,
      incomingStream: relayCtrl.stream,
    );
    _connections[peer.id] = conn;
    _wireConnection(conn, peer);

    // 连接创建时已是 connected 状态，stateChanges 不会再发出 connected 事件，
    // 因此在此手动触发连接建立后的副作用（发事件、更新 lastSeen、补发离线消息）。
    _onConnected(peer);

    PeerDeliveryTraceService.instance.recordHandshakeSuccess(
      peerId: peer.id,
      role: 'responder',
      transport: stream.remoteAddress != null ? 'local' : 'channel',
      endpoints: {
        if (peer.channelEndpoint != null)
          'channel_endpoint': peer.channelEndpoint!,
        if (peer.localEndpoint != null) 'local_endpoint': peer.localEndpoint!,
      },
    );

    _log.info('Accepted reconnection from ${peer.deviceName}', tag: _tag);
  }

  /// 钳制入站消息的时间戳（见 [clampPeerMessageTimestamp] 的规则说明）。
  /// 本地尚无消息时直接保留远端时间戳。
  Future<PeerMessage> _clampIncomingTimestamp(PeerMessage msg) async {
    try {
      final latest = await _storage.getMessages(msg.peerId, limit: 1);
      if (latest.isEmpty) return msg;
      final clamped =
          clampPeerMessageTimestamp(msg.timestamp, latest.first.timestamp);
      if (clamped == msg.timestamp) return msg;
      return msg.copyWith(timestamp: clamped);
    } catch (e) {
      // 读取失败时保持原时间戳（退化到旧行为），不阻断消息收发
      _log.debug('clamp incoming timestamp skipped: $e', tag: _tag);
      return msg;
    }
  }

  /// 统一连线：订阅连接的消息 / 回执 / 状态流，并跟踪 subscription 以便取消。
  /// 入站接受与主动连接两条路径共用，避免重复代码。
  void _wireConnection(PeerConnection conn, PairedPeer peer) {
    // 取消该 peer 旧连接遗留的订阅，防止泄漏
    _cancelConnectionSubs(peer.id);

    final subs = <StreamSubscription>[
      conn.messages.listen((msg) async {
        // 入站消息时间戳来自对端设备时钟，直接入库会让存储排序（timestamp）
        // 与到达顺序脱节（时钟偏差 → 重载后消息跳动）。先钳制到本地最新
        // 之后，UI 与存储拿到的都是因果顺序。
        final clamped = await _clampIncomingTimestamp(msg);
        _messageController.add(clamped);
        _storage.saveMessage(clamped);
        _eventController.add(PeerConnectionEvent(
          peerId: peer.id,
          type: PeerConnectionEventType.messageReceived,
          data: clamped,
        ));
      }),
      conn.acks.listen((ack) {
        final delivery = ack.status == 'read'
            ? PeerMessageDelivery.read
            : PeerMessageDelivery.delivered;
        _storage.updateMessageDelivery(ack.messageId, delivery);
        PeerDeliveryTraceService.instance.recordDeliveryAck(
          ack.messageId,
          ack.status,
        );
        _ackController.add(ack);
      }),
      conn.control.listen((json) {
        if (!_controlController.isClosed) {
          _controlController.add(PeerControlEvent(peerId: peer.id, data: json));
        }
      }),
      conn.binary.listen((bytes) {
        if (!_binaryController.isClosed) {
          _binaryController
              .add(PeerBinaryEvent(peerId: peer.id, plaintext: bytes));
        }
      }),
      conn.stateChanges.listen((state) {
        if (state == PeerConnectionState.connected) {
          _onConnected(peer);
        } else if (state == PeerConnectionState.disconnected) {
          _onDisconnected(peer);
        }
      }),
    ];

    _connectionSubs[peer.id] = subs;
  }

  /// 连接建立后的副作用：重置重连状态、广播 connected 事件、更新 lastSeen、补发离线消息。
  void _onConnected(PairedPeer peer) {
    final retries = _reconnectAttempts.remove(peer.id) ?? 0;
    _keyMismatchPeers.remove(peer.id);
    // 连接已建立，取消遗留的重连/回退定时器，避免再触发多余的 _doConnect
    // 而产生重复连接（glare）。
    _reconnectTimers[peer.id]?.cancel();
    _reconnectTimers.remove(peer.id);
    _fallbackTimers[peer.id]?.cancel();
    _fallbackTimers.remove(peer.id);
    if (retries > 0) {
      _log.info(
        'Reconnected to ${peer.deviceName} after $retries retries',
        tag: _tag,
      );
    }
    _eventController.add(PeerConnectionEvent(
      peerId: peer.id,
      type: PeerConnectionEventType.connected,
    ));
    _storage.updateLastSeen(peer.id, DateTime.now().millisecondsSinceEpoch);
    _flushPendingMessages(peer.id);
    // 连接建立后通知列表刷新（新配对设备首次上线时即时出现在会话列表）
    notifyPeerListChanged();
  }

  /// 连接断开后的副作用：广播 disconnected 事件并在运行中时调度重连。
  void _onDisconnected(PairedPeer peer) {
    _eventController.add(PeerConnectionEvent(
      peerId: peer.id,
      type: PeerConnectionEventType.disconnected,
    ));
    if (_connections[peer.id]?.lastCloseCode == WsClose.fingerprintMismatch) {
      _onKeyMismatch(peer);
      return;
    }
    if (_running) {
      _scheduleReconnect(peer);
    }
  }

  /// 主机回 4403：两边存的密钥对不上，自动重连没有意义。
  ///
  /// 之前这种情况会无限重连（每 8 秒一次，能刷几千条 decrypt error 日志），
  /// 用户只看到「一直连不上」。现在停下来，并把「重新配对」这个真正的
  /// 解决办法明确告诉用户。
  void _onKeyMismatch(PairedPeer peer) {
    _reconnectAttempts.remove(peer.id);
    _reconnectTimers.remove(peer.id)?.cancel();
    _fallbackTimers.remove(peer.id)?.cancel();
    if (!_keyMismatchPeers.add(peer.id)) return;
    _log.warning(
      'Peer ${peer.deviceName} rejected the handshake (key mismatch); '
      'stopping auto reconnect until re-paired or retried manually',
      tag: _tag,
    );
    _eventController.add(PeerConnectionEvent(
      peerId: peer.id,
      type: PeerConnectionEventType.error,
      data: _keyMismatchMessage(peer),
    ));
  }

  String _keyMismatchMessage(PairedPeer peer) =>
      '无法连接 ${peer.deviceName}：设备密钥已失效，请重新配对';

  /// 取消并移除指定 peer 的连接订阅
  void _cancelConnectionSubs(String peerId) {
    final subs = _connectionSubs.remove(peerId);
    if (subs == null) return;
    for (final sub in subs) {
      sub.cancel();
    }
  }

  bool _keysEqual(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var result = 0;
    for (var i = 0; i < a.length; i++) {
      result |= a[i] ^ b[i];
    }
    return result == 0;
  }

  /// 从 localEndpoint URL 中提取局域网 IP（排除 loopback）。
  /// 例如 "ws://192.168.31.79:44315/peer/ws" → "192.168.31.79"
  /// loopback 不用于推导固定端口（127.0.0.1:18792 即本机监听）。
  String? _extractLanAddress(String? localEndpoint) {
    if (localEndpoint == null) return null;
    try {
      final uri = Uri.parse(localEndpoint);
      final host = uri.host;
      if (host.isEmpty ||
          host == '127.0.0.1' ||
          host == 'localhost' ||
          host == '::1') {
        return null;
      }
      return host;
    } catch (_) {
      return null;
    }
  }

  /// 目标是否指向本进程 PeerLocalServer（同机 Nexuspouch 不同端口不算）。
  bool _isOwnLocalEndpoint(String? endpoint) {
    final server = PeerLocalServer.instance;
    return isOwnLocalEndpoint(
      endpoint,
      ownHost: server.address,
      ownPort: server.port,
    );
  }

  /// 内网端点建连超时 — 不可达时快速失败以便回退到 Channel
  static const _localConnectTimeout = Duration(seconds: 2);

  /// 尝试一条内网 WS。占用口但公钥不对（桌面 App / 残留 daemon）也会在
  /// [_localConnectTimeout] 内失败，不会每个口卡 15s。
  Future<bool> _tryLocalWs(
    PeerConnection conn,
    PairedPeer peer, {
    required String url,
    required String transport,
    required int token,
    bool persistOnSuccess = false,
    Duration? connectTimeout,
  }) async {
    if (conn.isClosed) return false;
    // 必须核对「调用方那次拨号」的代次，不能只看当前有没有 token：
    // 旧拨号被作废、新拨号已开始时，读 _attemptToken 会拿到新 token，
    // 旧拨号就会拿着旧 conn 继续试端口并污染新连接。
    if (!_isCurrentAttempt(peer.id, token)) return false;
    // 每个端点都刷新一次进展：正常的多端口扫描不会被「无进展」看门狗误杀。
    _touchConnectProgress(peer.id, token);
    if (_isOwnLocalEndpoint(url)) {
      _log.debug(
        'Skip $transport for ${peer.deviceName}: own PeerLocalServer',
        tag: _tag,
      );
      return false;
    }
    try {
      final budget = connectTimeout ?? _localConnectTimeout;
      await conn.connectViaWebSocket(
        url,
        timeout: budget,
        handshakeTimeout: budget,
      );
      if (persistOnSuccess && url != peer.localEndpoint) {
        await _storage.updateLocalEndpoint(peer.id, url);
      }
      PeerDeliveryTraceService.instance.recordTransportAttempt(
        peerId: peer.id,
        transport: transport,
        success: true,
        endpoint: url,
      );
      _log.debug(
        'Connected to ${peer.deviceName} via local network ($transport)',
        tag: _tag,
      );
      return true;
    } catch (e) {
      PeerDeliveryTraceService.instance.recordTransportAttempt(
        peerId: peer.id,
        transport: transport,
        success: false,
        endpoint: url,
        error: e.toString(),
      );
      _log.debug('$transport connection failed: $e', tag: _tag);
      return false;
    }
  }

  /// Tie-break responder 兜底发起延迟（可达性判断已处理主路径，这里只作安全网）
  static const _fallbackDelay = Duration(seconds: 6);

  /// 判断本机是否「公网可达」——即拥有一个对端可连入的 Channel 端点且隧道在线。
  /// 用于可达性感知的 tie-break：不可达的一方应主动发起连接。
  Future<bool> _isSelfReachable() async {
    try {
      final cfg = await ChannelTunnelService.instance.loadConfig();
      if (cfg == null) return false;
      if (ChannelTunnelService.instance.currentStatus !=
          TunnelStatus.connected) {
        return false;
      }
      return ChannelTunnelService.instance.getPublicEndpoint(cfg) != null;
    } catch (_) {
      return false;
    }
  }

  /// 指纹收敛规则：指纹较小的一方为该 peer 的「指定发起方」。
  ///
  /// 发起 tie-break 与 glare 去重（[_acceptIncomingConnection]）共用此规则，
  /// 保证两端用同一把尺、收敛到同一条连接：指定发起方坚持自己的 outbound，
  /// 另一方接受 inbound。两端计算结果互补，必然一致。
  bool _isDesignatedInitiator(String myFingerprint, String peerFingerprint) {
    return myFingerprint.compareTo(peerFingerprint) < 0;
  }

  bool _isCurrentAttempt(String peerId, int token) =>
      _attemptToken[peerId] == token;

  /// 刷新「本次拨号仍在推进」的时间戳。只有代次匹配才刷新，避免被作废的
  /// 旧 future 恢复后一直把进展时间续着、卡死检测永不触发。
  void _touchConnectProgress(String peerId, int token) {
    if (_isCurrentAttempt(peerId, token)) {
      _connectProgress[peerId] = DateTime.now();
    }
  }

  /// 执行连接（优先内网直连，失败后回退 Channel）。
  ///
  /// [connectionTraceTrigger] 非空时才写入 traces。后台 scheduled / fallback
  /// 重连失败是设备离线常态，不记；否则会刷满推理错误日志。
  Future<void> _doConnect(
    PairedPeer peer, {
    bool ignoreTieBreak = false,
    String? connectionTraceTrigger,
  }) async {
    // 调试页独占连接期间不要开第二条，也不要让在途拨号重建主连接。
    if (_pausedAutoReconnect.contains(peer.id)) return;
    final override = debugDoConnectOverride;
    if (override != null) {
      await override(peer);
      return;
    }

    // 已删除配对：stale 定时器 / 旧拨号的 finally 都不能再把它拉起来。
    if (!_isKnownPeer(peer.id)) return;

    // 防重入提前到准备阶段之前。以前 _connecting 只在准备阶段末尾才写，
    // 多个触发点会在准备阶段并发跑；只查 _connecting 还不够——正在准备
    // 阶段的尝试只有 _attemptToken，重连定时器若新开一次就会覆盖 token、
    // 把那次「慢但有效」的准备直接作废。让看门狗按无进展规则去裁决它。
    if (_connecting.contains(peer.id) || _attemptToken.containsKey(peer.id)) {
      _ensureReconnectChain(peer);
      return;
    }

    final now = DateTime.now();
    final token = ++_nextConnectGen;
    _attemptToken[peer.id] = token;
    _connectProgress[peer.id] = now;
    try {
      await _doConnectInner(
        peer,
        token: token,
        ignoreTieBreak: ignoreTieBreak,
        connectionTraceTrigger: connectionTraceTrigger,
      );
    } catch (e) {
      // 准备阶段的读库 / 平台通道超时会一路冒到这里。resumeAll 和 Timer
      // 回调都是 fire-and-forget，不接住就变成未捕获的 zone 异常；
      // connectToPeer 也不该把 TimeoutException 直接抛给 UI。
      // finally 会负责补链。
      _logConnectFailure(peer, e);
    } finally {
      if (_isCurrentAttempt(peer.id, token)) {
        _attemptToken.remove(peer.id);
        _connectProgress.remove(peer.id);
        _connectingSince.remove(peer.id);
      }
      // 无论成功、失败，还是在 _connecting.add 之前就抛异常，都保证
      // 「只要没连上，就必有一条重连链」。旧的 early return 有 4 处，
      // 其中 3 处不排任何定时器，是重连链断绝的入口。
      _ensureReconnectChain(peer);
    }
  }

  Future<void> _doConnectInner(
    PairedPeer peer, {
    required int token,
    bool ignoreTieBreak = false,
    String? connectionTraceTrigger,
  }) async {
    // 准备阶段的每个 await 都加上限。以前它们（读库 / 平台通道 / 隧道配置）
    // 既没有超时也没有代次记账，卡住时看门狗看不见、每次定时器还会再堆一个
    // 永不返回的 future。代次检查让被作废的旧 future 一恢复就退出。
    final fresh =
        await _storage.getPeerById(peer.id).timeout(_prepareStepTimeout);
    if (!_isCurrentAttempt(peer.id, token)) return;
    _touchConnectProgress(peer.id, token);
    // 配对已从库里删掉：别再拿内存里的旧端点无限拨号。
    if (fresh == null && !_isKnownPeer(peer.id)) return;
    if (fresh != null) peer = fresh;
    final rawChannel = peer.channelEndpoint;
    if (rawChannel != null && rawChannel.isNotEmpty) {
      final dial = dialableChannelUrl(rawChannel);
      if (dial != rawChannel) {
        // 写操作不加 .timeout()：超时只让 await 抛错，取消不了底层 sqflite
        // 写入，迟到的写会把新学到的端点覆盖回旧值。真挂住时由看门狗
        // 按「无进展 30s」复位，不会永久卡死。
        await _storage.updateChannelEndpoint(peer.id, dial);
        peer = peer.copyWith(channelEndpoint: dial);
      }
    }
    if (!_isCurrentAttempt(peer.id, token)) return;
    final cliLoopback = await localCliDialEndpoint(peer.fingerprint)
        .timeout(_prepareStepTimeout);
    if (!_isCurrentAttempt(peer.id, token)) return;
    _touchConnectProgress(peer.id, token);
    if (cliLoopback != null) {
      ignoreTieBreak = true;
      if (peer.localEndpoint != cliLoopback) {
        // 同上：写操作不加 .timeout()，避免被弃跑的迟到写覆盖新端点。
        await _storage.updateLocalEndpoint(peer.id, cliLoopback);
        peer = peer.copyWith(localEndpoint: cliLoopback);
      }
    }
    if (!_isCurrentAttempt(peer.id, token)) return;

    // 如果已有活跃连接，跳过
    final existing = _connections[peer.id];
    if (existing != null && existing.state == PeerConnectionState.connected) {
      return;
    }

    // 防重入：已有正在进行的连接尝试时直接返回，避免把在连的连接掐掉重来。
    // 该尝试结束后若失败会自行调度重连，无需在此处重复发起。
    if (_connecting.contains(peer.id)) {
      _log.debug('Connect already in progress for ${peer.deviceName}, skip',
          tag: _tag);
      return;
    }

    // 已被 4403 拒过的设备不再后台自动重连（见 [_onKeyMismatch]）；
    // 用户主动点重试时给一次机会——可能刚在主机上重新配过对。
    if (_keyMismatchPeers.contains(peer.id)) {
      if (connectionTraceTrigger != 'user') {
        _log.debug(
          'Skip auto reconnect to ${peer.deviceName}: last attempt was rejected (key mismatch)',
          tag: _tag,
        );
        return;
      }
      _keyMismatchPeers.remove(peer.id);
    }

    // 可达性感知的 tie-break：
    // - 对端可达而我方不可达 → 对端连不到我，必须由我主动发起（忽略指纹顺序）
    // - 我方可达而对端不可达 → 让对端主动连我，我仅作 fallback 兜底
    // - 两者可达性相同（都可达 / 都不可达）→ 退回指纹比较，指纹较小者发起
    if (!ignoreTieBreak) {
      final myFingerprint =
          (await NoiseIdentity.loadOrCreate().timeout(_prepareStepTimeout))
              .fingerprintHex;
      if (!_isCurrentAttempt(peer.id, token)) return;
      final iAmReachable =
          await _isSelfReachable().timeout(_prepareStepTimeout);
      if (!_isCurrentAttempt(peer.id, token)) return;
      _touchConnectProgress(peer.id, token);
      final peerReachable = peer.channelEndpoint != null;

      final bool shouldInitiate;
      if (iAmReachable != peerReachable) {
        shouldInitiate = !iAmReachable; // 我不可达 → 我发起
      } else {
        // 可达性相同 → 用指纹收敛规则（与 glare 去重同一把尺）
        shouldInitiate =
            _isDesignatedInitiator(myFingerprint, peer.fingerprint);
      }

      if (!shouldInitiate) {
        _log.debug(
          'Tie-break: I am responder for ${peer.deviceName} '
          '(selfReachable=$iAmReachable, peerReachable=$peerReachable), scheduling fallback',
          tag: _tag,
        );
        _scheduleFallbackConnect(peer);
        return;
      }
    }

    // 二次检查：tie-break 期间可能有别的尝试已进入连接中
    if (_connecting.contains(peer.id) || !_isCurrentAttempt(peer.id, token)) {
      return;
    }
    final gen = token;
    _connecting.add(peer.id);
    _connectingSince[peer.id] = DateTime.now();
    _connectProgress[peer.id] = DateTime.now();

    if (connectionTraceTrigger != null) {
      PeerDeliveryTraceService.instance.beginConnectionAttempt(
        peerId: peer.id,
        deviceName: peer.deviceName,
        role: 'initiator',
        trigger: connectionTraceTrigger,
      );
    }

    PeerConnection? conn;
    String? connectedTransport;
    try {
      conn = PeerConnection(peer: peer);
      // 关闭旧的非活跃连接
      final old = _connections.remove(peer.id);
      if (old != null) await old.close();
      _connections[peer.id] = conn;

      _wireConnection(conn, peer);

      // 优先内网直连，失败回退 Channel。
      // 跳过本机 PeerLocalServer 监听端点，避免同机自连触发 NoiseAeadFailure；
      // 同 IP、不同端口（本机 Nexuspouch）仍可走 stored/mDNS endpoint。
      // Hub 默认 18793，被占后迁到 18794…；18792 常是桌面 App，TCP 通但 Noise
      // 对不上。扫一小段口才能在 Channel 挂掉时找到新端口。
      // 外网（本机不在对端 /24）跳过私网地址，避免每个 192.168 空等再走隧道。
      // 公网地址不看网段，云主机直接拨。
      bool connected = false;
      final storedLocal = peer.localEndpoint;
      final lanAddr = _extractLanAddress(storedLocal);
      final onPeerLan = canReachLanPeer(
        peerLanHost: lanAddr,
        localIpv4s:
            await PeerLocalServer.listLocalIpv4s().timeout(_prepareStepTimeout),
      );
      if (!_isCurrentAttempt(peer.id, token)) return;
      _touchConnectProgress(peer.id, token);
      String? fixedUrl;
      if (onPeerLan && lanAddr != null) {
        fixedUrl =
            'ws://${formatLanWsHost(lanAddr)}:${PeerLocalServer.defaultPort}/peer/ws';
      } else if (lanAddr != null && isLanOnlyHost(lanAddr)) {
        _log.debug(
          'Skip LAN for ${peer.deviceName}: not on same subnet as $lanAddr',
          tag: _tag,
        );
      }

      for (final url in hubEndpointOrder(
        custom: HubEndpoints.custom,
        channelEnabled: false,
      )) {
        if (await _tryLocalWs(
          conn,
          peer,
          url: url,
          token: token,
          transport: 'custom',
        )) {
          connected = true;
          connectedTransport = 'custom';
          break;
        }
      }

      // 优先拨已记录的 local_stored（例如 Hub 监听在 18794），再回退默认端口 18792：
      // 同机桌面 App 常占 18792，先拨 18792 会每次都触发 NoiseAeadFailure 拖慢重连。
      if (!connected &&
          storedLocal != null &&
          shouldDialStoredDirect(storedLocal, onPeerLan: onPeerLan)) {
        final budget = onPeerLan || _isLoopbackEndpoint(storedLocal)
            ? _localConnectTimeout
            : const Duration(seconds: 8);
        if (await _tryLocalWs(
          conn,
          peer,
          url: storedLocal,
          token: token,
          transport: 'local_stored',
          connectTimeout: budget,
        )) {
          connected = true;
          connectedTransport = 'local_stored';
        }
      }

      if (!connected &&
          fixedUrl != null &&
          fixedUrl != storedLocal &&
          await _tryLocalWs(
            conn,
            peer,
            url: fixedUrl,
            token: token,
            transport: 'local_fixed',
          )) {
        connected = true;
        connectedTransport = 'local_fixed';
      }

      if (!connected && onPeerLan && lanAddr != null) {
        final skip = <int>{
          PeerLocalServer.defaultPort,
          if (peerEndpointPort(storedLocal) case final storedPort?) storedPort,
          if (PeerLocalServer.instance.port case final ownPort?) ownPort,
        };
        for (final url in lanPeerScanEndpoints(
          lanHost: lanAddr,
          skipPorts: skip,
        )) {
          if (await _tryLocalWs(
            conn,
            peer,
            url: url,
            token: token,
            transport: 'local_scan',
            persistOnSuccess: true,
          )) {
            connected = true;
            connectedTransport = 'local_scan';
            if (url != peer.localEndpoint) {
              peer = peer.copyWith(localEndpoint: url);
            }
            break;
          }
        }
      }

      if (!connected && !conn.isClosed && peer.channelEndpoint != null) {
        if (!_isCurrentAttempt(peer.id, token)) {
          throw StateError('Connect attempt superseded');
        }
        _touchConnectProgress(peer.id, token);
        try {
          await conn.connectViaWebSocket(peer.channelEndpoint!);
          connected = true;
          connectedTransport = 'channel';
          PeerDeliveryTraceService.instance.recordTransportAttempt(
            peerId: peer.id,
            transport: 'channel',
            success: true,
            endpoint: peer.channelEndpoint,
          );
          _log.debug('Connected to ${peer.deviceName} via channel relay',
              tag: _tag);
        } catch (e) {
          PeerDeliveryTraceService.instance.recordTransportAttempt(
            peerId: peer.id,
            transport: 'channel',
            success: false,
            endpoint: peer.channelEndpoint,
            error: e.toString(),
          );
          _log.debug('Channel connection to ${peer.deviceName} failed: $e',
              tag: _tag);
        }
      }

      if (!connected) {
        throw StateError('No available endpoint for ${peer.deviceName}');
      }

      PeerDeliveryTraceService.instance.recordHandshakeSuccess(
        peerId: peer.id,
        role: 'initiator',
        transport: connectedTransport ?? 'unknown',
        endpoints: {
          if (peer.channelEndpoint != null)
            'channel_endpoint': peer.channelEndpoint!,
          if (peer.localEndpoint != null) 'local_endpoint': peer.localEndpoint!,
        },
      );
    } catch (e) {
      _logConnectFailure(peer, e);
      PeerDeliveryTraceService.instance.recordConnectionFailure(
        peerId: peer.id,
        stage: 'connect',
        error: e.toString(),
      );
      // 只移除属于本次 _doConnect 创建的连接（避免误删 _acceptIncoming 创建的）
      if (_connections[peer.id] == conn) {
        _connections.remove(peer.id);
        _cancelConnectionSubs(peer.id);
      }
      // 重连（但如果已有活跃连接则不重连）
      final current = _connections[peer.id];
      if (conn?.lastCloseCode == WsClose.fingerprintMismatch) {
        // 密钥对不上：重试不可能成功，停下来等用户重新配对。
        _onKeyMismatch(peer);
      } else if (_running &&
          (current == null || current.state != PeerConnectionState.connected)) {
        _scheduleReconnect(peer);
      }
    } finally {
      _finishConnectAttempt(peer.id, gen);
    }
  }

  /// 代次不符说明这次尝试已被看门狗判死、新一代已经开始，不能误清
  /// 新一代的 _connecting 标志。抽成方法让回归用例能直接驱动这条判定。
  void _finishConnectAttempt(String peerId, int gen) {
    if (_attemptToken[peerId] == gen) {
      _connecting.remove(peerId);
      _connectingSince.remove(peerId);
    }
  }

  bool _isLoopbackEndpoint(String? endpoint) {
    if (endpoint == null || endpoint.isEmpty) return false;
    try {
      final host = Uri.parse(endpoint).host;
      return host == '127.0.0.1' || host == 'localhost' || host == '::1';
    } catch (_) {
      return false;
    }
  }

  /// Tie-break 回退：等待一段时间后，如果仍未连接，则忽略 tie-break 主动发起连接。
  /// 解决场景：tie-break 赢家无法连到我方（例如我方无 channel endpoint 或不在同一网络），
  /// 但我方可以连到对方的 channel。
  void _scheduleFallbackConnect(PairedPeer peer) {
    if (_pausedAutoReconnect.contains(peer.id)) return;
    _fallbackTimers[peer.id]?.cancel();
    late final Timer timer;
    timer = Timer(_fallbackDelay, () async {
      // Timer 一旦触发就不再是「待触发」；不移除的话看门狗会把它当成
      // 仍在排队的重连链，永远不再补一次。
      if (identical(_fallbackTimers[peer.id], timer)) {
        _fallbackTimers.remove(peer.id);
      }
      if (!_running || _pausedAutoReconnect.contains(peer.id)) return;
      // 已连接 / 正在握手（含正在接受入站）则无需回退，避免与对端发起方
      // 同时建连产生重复连接（glare）。
      final current = _connections[peer.id];
      if (current != null &&
          current.state != PeerConnectionState.disconnected) {
        return;
      }
      if (_connecting.contains(peer.id)) return;
      _log.debug(
          'Fallback connect: initiating connection to ${peer.deviceName}',
          tag: _tag);
      await _doConnect(peer, ignoreTieBreak: true);
    });
    _fallbackTimers[peer.id] = timer;
  }

  /// 调度重连
  void _scheduleReconnect(PairedPeer peer, {Duration? delay}) {
    if (!_autoReconnectAllowed(peer.id)) return;
    if (_pausedAutoReconnect.contains(peer.id)) return;
    _reconnectTimers[peer.id]?.cancel();
    _reconnectTimers.remove(peer.id);
    // 已删除配对 / 4403 之后自动重连不会有结果，只等用户重新配对或手动重试。
    if (!_isKnownPeer(peer.id)) return;
    if (_keyMismatchPeers.contains(peer.id)) return;

    final attempts = _reconnectAttempts[peer.id] ?? 0;

    // 指数退避: 2s, 4s, 8s, 16s, 30s max（不设上限次数，持续重试）
    final backoffSeconds =
        delay?.inSeconds ?? (2 * (1 << attempts)).clamp(2, 30);
    final actualDelay = delay ?? Duration(seconds: backoffSeconds);

    late final Timer timer;
    timer = Timer(actualDelay, () async {
      // 触发即从表里移除：以前死 Timer 一直留在 map 里，
      // _ensureReconnectScheduled 会误判「重连仍在排队」而不再补链。
      if (identical(_reconnectTimers[peer.id], timer)) {
        _reconnectTimers.remove(peer.id);
      }
      if (!_running || _pausedAutoReconnect.contains(peer.id)) return;
      _reconnectAttempts[peer.id] = attempts + 1;
      // debugDoConnectOverride 统一在 _doConnect 入口拦截，覆盖定时器 /
      // 看门狗 / resumeAll / 手动重试所有路径。
      await _doConnect(peer);
    });
    _reconnectTimers[peer.id] = timer;
  }

  /// 对端离线会无限重试：只在首次和每 10 次记 debug，避免刷屏。
  /// 在线状态已有 UI；release 不落 debug，不必再升 warning。
  void _logConnectFailure(PairedPeer peer, Object e) {
    final attempts = _reconnectAttempts[peer.id] ?? 0;
    if (attempts == 0 || attempts % 10 == 0) {
      _log.debug(
        attempts == 0
            ? 'Failed to connect to ${peer.deviceName}: $e'
            : 'Still unreachable: ${peer.deviceName} (retry $attempts): $e',
        tag: _tag,
      );
    }
  }

  /// 发送离线消息队列
  Future<void> _flushPendingMessages(String peerId) async {
    final pending = await _storage.getPendingMessages(peerId);
    if (pending.isEmpty) return;

    _log.info('Flushing ${pending.length} pending messages to $peerId',
        tag: _tag);
    final conn = _connections[peerId];
    if (conn == null || conn.state != PeerConnectionState.connected) return;

    for (final msg in pending) {
      try {
        await conn.sendMessage(msg);
        await _storage.updateMessageDelivery(msg.id, PeerMessageDelivery.sent);
        // 通知打开的聊天页将该消息从「待发送」更新为「已发送」
        _emitLocalDelivery(msg.id, 'sent');
      } catch (e) {
        _log.warning('Failed to flush message ${msg.id}: $e', tag: _tag);
        break; // 停止发送，等下次连接
      }
    }
  }

  void dispose() {
    stop();
    _messageController.close();
    _ackController.close();
    _controlController.close();
    _binaryController.close();
    _eventController.close();
    _peerListChangedController.close();
  }
}

/// store 二进制读块事件（带来源 peerId）。
class PeerBinaryEvent {
  final String peerId;
  final Uint8List plaintext;
  PeerBinaryEvent({required this.peerId, required this.plaintext});
}

/// agent-over-peer 控制消息事件（带来源 peerId）。
class PeerControlEvent {
  final String peerId;
  final Map<String, dynamic> data;
  PeerControlEvent({required this.peerId, required this.data});

  /// 控制消息类型（agent_* 之一）。
  String get type => data['type'] as String? ?? '';
}

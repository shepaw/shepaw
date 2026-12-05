/// 单个 P2P 连接的状态机
///
/// 封装了 WebSocket 传输层 + Noise 加密会话，
/// 提供加密的消息收发能力。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'dart:io' as io;

import '../../services/noise_identity.dart';
import '../../services/noise/noise_session.dart';
import '../../services/noise/noise_envelope.dart';
import '../../services/logger_service.dart';
import '../../storage/pouch_login.dart';
import '../../storage/store_binary_frame.dart';
import '../models/paired_peer.dart';
import '../models/peer_message.dart';
import 'closed_socket.dart';
import 'peer_advertise.dart';
import 'peer_channel_bridge.dart';
import 'peer_delivery_trace_service.dart';
import 'local_cli_dial.dart';
import 'peer_endpoint_utils.dart';
import 'peer_local_server.dart';
import 'peer_storage_service.dart';

/// 连接事件类型
enum PeerConnectionEventType {
  connected,
  disconnected,
  messageReceived,
  error,
}

/// 连接事件
class PeerConnectionEvent {
  final String peerId;
  final PeerConnectionEventType type;
  final dynamic data; // PeerMessage for messageReceived, String for error

  PeerConnectionEvent({
    required this.peerId,
    required this.type,
    this.data,
  });
}

/// 单个 P2P 加密连接
class PeerConnection {
  final PairedPeer peer;
  final _log = LoggerService();
  static const _tag = 'PeerConn';

  NoiseSession? _noiseSession;
  WebSocketChannel? _wsChannel;
  io.WebSocket? _ioSocket;
  int _socketGen = 0;

  /// 握手代次。同一个 [PeerConnection] 会被依次拿去试多个端点；外层
  /// `.timeout()` 只让 await 抛错、取消不了底层 future，被弃跑的握手恢复后
  /// 必须能自己认出「我已经过期」，否则会覆盖新握手的 `_noiseSession` 并把
  /// 旧 msg1 发到新 socket 上（评审发现的 decrypt failed 死循环入口）。
  int _handshakeGen = 0;
  PeerTunnelStream? _tunnelStream;
  StreamSubscription? _incomingSub;
  Timer? _heartbeatTimer;
  DateTime? _lastActivity;
  DateTime? _lastReceivedAt;
  /// 底层 WebSocket/tunnel 收到任意原始帧的时刻（早于 `_recvLock` 解密与 JSON 解析）。
  /// 后台同步 700KB 历史页阻塞 `_recvLock` 时，仍能准确证明底层连接存活，避免
  /// 发前 3s 探活把健康连接误杀成断连重连死循环。
  DateTime? _lastRawInboundAt;
  DateTime? _connectedAt;
  final List<Completer<bool>> _livenessWaiters = [];

  /// 单测注入：不建真实 socket 就把连接置成 connected，用来验证探活预算。
  @visibleForTesting
  void debugSetConnectedForProbe() {
    _closed = false;
    _state = PeerConnectionState.connected;
  }

  /// 单测注入：替换心跳发送，避免碰真实传输层。
  @visibleForTesting
  Future<void> Function()? debugHeartbeatOverride;

  /// 单测注入：模拟对端任意入站帧唤醒探活等待者。
  @visibleForTesting
  void debugNoteInbound() => _noteRawInbound();

  bool _closed = false;
  int? _lastCloseCode;

  /// 连接是否已被关闭（被新的入站连接替换或主动断开）
  bool get isClosed => _closed;

  /// 最近一次被对端关闭时的 WebSocket 关闭码。
  ///
  /// 主机明确判定「密钥对不上」时会回 4403；这类失败重试多少次都不会成功，
  /// 上层据此停止自动重连并提示重新配对。
  int? get lastCloseCode => _lastCloseCode;

  /// 最近一次收到对端任意帧（含 pong）的时间；新建连接为 null。
  /// 用于发送前判断「连接是否刚被证明是活的」。
  DateTime? get lastReceivedAt {
    final decoded = _lastReceivedAt;
    final raw = _lastRawInboundAt;
    if (decoded == null) return raw;
    if (raw == null) return decoded;
    // 原始帧一直来、但解码长期没进展，说明 Noise 会话已坏（或全是无法
    // 解析的废帧）。超过一个活性周期就只认解码时间，让 60s 心跳超时把
    // 僵尸连接踢掉；大帧阻塞 `_recvLock` 的几秒内仍用 raw 避免误杀。
    if (raw.difference(decoded) > _livenessTimeout) return decoded;
    return raw.isAfter(decoded) ? raw : decoded;
  }

  void _noteRawInbound() {
    final now = DateTime.now();
    final previousRaw = _lastRawInboundAt;
    final decoded = _lastReceivedAt;
    _lastRawInboundAt = now;
    // 只有「原始帧持续在来、解码却长期没进展」才算会话坏掉。长时间后台
    // 回来时 raw 和 decoded 一起变旧，第一帧有效 pong 必须放行 —— 否则
    // resumeAll 会把刚恢复的健康连接误判成死连接重连。
    final decodeStalled = decoded != null &&
        previousRaw != null &&
        previousRaw.difference(decoded) > _livenessTimeout;
    if (decodeStalled) {
      return;
    }
    if (_livenessWaiters.isNotEmpty) {
      final waiters = List<Completer<bool>>.from(_livenessWaiters);
      _livenessWaiters.clear();
      for (final w in waiters) {
        if (!w.isCompleted) w.complete(true);
      }
    }
  }

  void _failLivenessWaiters() {
    if (_livenessWaiters.isEmpty) return;
    final waiters = List<Completer<bool>>.from(_livenessWaiters);
    _livenessWaiters.clear();
    for (final w in waiters) {
      if (!w.isCompleted) w.complete(false);
    }
  }

  /// 底层 WebSocket 已经不在 OPEN。
  ///
  /// dart:io 关掉 TLS socket 时，「Reading from a closed socket」会从 Timer
  /// 里抛出来，流的 onDone 不一定跟着来。调用方靠这个判断废连接。
  bool get socketIsClosed {
    final socket = _ioSocket;
    if (socket == null) return false;
    return socket.readyState != io.WebSocket.open;
  }

  /// 发送队列锁 — 保证 encrypt + send 的原子性（防止 nonce 乱序）
  Future<void> _sendLock = Future.value();

  /// 接收队列锁 — 保证 decrypt 的顺序性
  Future<void> _recvLock = Future.value();

  /// 连接状态
  PeerConnectionState _state = PeerConnectionState.disconnected;
  PeerConnectionState get state => _state;

  /// 收到的解密消息
  final _messageController = StreamController<PeerMessage>.broadcast();
  Stream<PeerMessage> get messages => _messageController.stream;

  /// 收到的回执事件
  final _ackController = StreamController<PeerAckEvent>.broadcast();
  Stream<PeerAckEvent> get acks => _ackController.stream;

  /// 收到的控制消息（agent-over-peer 等非聊天控制帧）。
  /// 发出的是解密后的原始 JSON（含 `type` 字段）。
  final _controlController = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get control => _controlController.stream;

  /// Noise 明文二进制（store 读块 `SPB1`），不经 JSON。
  final _binaryController = StreamController<Uint8List>.broadcast();
  Stream<Uint8List> get binary => _binaryController.stream;

  /// agent-over-peer 控制消息的 type 集合。这些帧不走聊天持久化，
  /// 而是通过 [control] 流交给上层服务处理。
  @visibleForTesting
  static bool isControlFrameType(String? type) =>
      type != null && _controlTypes.contains(type);

  static const Set<String> _controlTypes = {
    'agent_list_req',
    'agent_list_resp',
    // Uplink 管理面：提供方「加入其他主机」与宿主方储物袋策略都要走 control 流，
    // 不在名单里会被静默丢弃，请求方只能等到超时。
    'uplink_list_req',
    'uplink_list_resp',
    'uplink_join_req',
    'uplink_join_resp',
    'uplink_update_req',
    'uplink_update_resp',
    'uplink_remove_req',
    'uplink_remove_resp',
    'uplink_status_changed',
    'worker_policy_set_req',
    'worker_policy_set_resp',
    'agent_manage_req',
    'agent_manage_resp',
    'fs_browse_req',
    'fs_browse_resp',
    'engine_status_req',
    'engine_status_resp',
    'engine_control_req',
    'engine_control_resp',
    'agent_chat',
    // 会话状态裁决回执与启动全量对账。主机是唯一真相源，App 只镜像。
    // `session.state` 也是裸控制帧：工作流节点回合由主机直接 publish，
    // 不是 hub_event（重连不回放），不在名单里会连 control 流都到不了。
    'session_ack',
    'session.state',
    'session_snapshot_req',
    'session_snapshot_resp',
    'agent_chunk',
    'agent_metadata',
    'agent_done',
    'agent_error',
    // 主机上行队列满时对收下的帧回这一条。不在名单里的话，请求方只会等到
    // 8 秒超时——「主机忙」和「对端不回」就分不开了。
    'peer_busy',
    'agent_cancel',
    'agent_turn_resume_req',
    'agent_turn_resume_resp',
    'agent_approval_req',
    'agent_approval_resp',
    'agent_form_req',
    'agent_form_deferred',
    'agent_form_resp',
    'agent_interaction_closed',
    // 卡片有效性查询与作答回执：都要走 control 流，不能落进聊天消息持久化。
    'agent_card_status_resp',
    'agent_card_resp_ack',
    // 诊断：手机端向配对主机索取一份脱敏的现场快照（只读、有大小上限）。
    'diag_snapshot_req',
    'diag_snapshot_resp',
    'agent_commands_req',
    'agent_commands_resp',
    'agent_sessions_req',
    'agent_sessions_resp',
    'agent_sessions_digest_req',
    'agent_sessions_digest_resp',
    'agent_sessions_search_req',
    'agent_sessions_search_resp',
    'agent_session_history_req',
    'agent_session_history_resp',
    'agent_models_req',
    'agent_models_resp',
    'agent_models_set_req',
    'agent_models_set_resp',
    'agent_meta_changed',
    'agent_model_option_set_req',
    'agent_model_option_set_resp',
    'agent_modes_req',
    'agent_modes_resp',
    'agent_modes_set_req',
    'agent_modes_set_resp',
    'agent_client_sessions_sync_set_req',
    'agent_client_sessions_sync_set_resp',
    'agent_session_warm',
    'agent_session_open_req',
    'agent_session_open_resp',
    'agent_session_drop_req',
    'agent_session_drop_resp',
    'agent_session_delete_req',
    'agent_session_delete_resp',
    'agent_group_view_req',
    'agent_group_view_resp',
    'agent_session_fork_req',
    'agent_session_fork_resp',
    'agent_soul_req',
    'agent_soul_resp',
    'agent_soul_set_req',
    'agent_soul_set_resp',
    'agent_resume_get_req',
    'agent_resume_get_resp',
    'agent_resume_set_req',
    'agent_resume_set_resp',
    'agent_resume_rebuild_req',
    'agent_resume_rebuild_resp',
    'agent_memory_req',
    'agent_memory_resp',
    'agent_file_begin',
    'agent_file_chunk',
    'agent_file_end',
    'agent_file_ack',
    'agent_file_error',
    // 储物袋主机回合。未列入此名单的帧会被丢掉，到不了 host/client。
    'pouch_group_turn',
    'pouch_dm_turn',
    'pouch_chat_read',
    'pouch_turn_event',
    'pouch_interaction_resp',
    'pouch_session_queue',
    'pouch_file_begin',
    'pouch_file_chunk',
    'pouch_file_end',
    'pouch_file_ack',
    'hub_event',
    'events_sync_req',
    'events_sync_resp',
    'group_list_req',
    'group_list_resp',
    'group_mutate_req',
    'group_mutate_resp',
    'group_session_list_req',
    'group_session_list_resp',
    'group_session_create_req',
    'group_session_create_resp',
    'group_session_rename_req',
    'group_session_rename_resp',
    'group_session_archive_req',
    'group_session_archive_resp',
    'she_profile_get_req',
    'she_profile_get_resp',
    'she_profile_set_req',
    'she_profile_set_resp',
    'she_memory_get_req',
    'she_memory_get_resp',
    'she_memory_set_req',
    'she_memory_set_resp',
    'she_model_set_req',
    'she_model_set_resp',
    'she_backend_get_req',
    'she_backend_get_resp',
    'she_backend_set_req',
    'she_backend_set_resp',
    'she_catalog_put_req',
    'she_catalog_put_resp',
    'she_catalog_delete_req',
    'she_catalog_delete_resp',
    // 「交出去的活」看板（v5 §9）：`HubTasks` 只听 control 流，回帧不在名单里
    // 会被静默丢掉，页面等到超时后报「主机没有回应」。请求也一并列入，与
    // `flow_*` 的写法保持一致。
    'task_list_req',
    'task_list_resp',
    'task_get_req',
    'task_get_resp',
    'task_cancel_req',
    'task_cancel_resp',
    'turn_attach_req',
    'pouch_login',
    'pouch_login_resp',
    'pouch_login_required',
    'pouch_password_status',
    'pouch_password_status_resp',
    'pouch_password_set',
    'pouch_password_set_resp',
    'pouch_list',
    'pouch_list_resp',
    'pouch_create',
    'pouch_create_resp',
    'pouch_rename_req',
    'pouch_rename_resp',
    'pouch_sealed',
    'pouch_pair_req',
    'pouch_pair_resp',
    'pouch_peer_list_req',
    'pouch_peer_list_resp',
    'pouch_peer_remove_req',
    'pouch_peer_remove_resp',
    // 加入码：签发、查状态、撤销。不在名单里的话响应到不了发起方。
    'pouch_invite_req',
    'pouch_invite_resp',
    'pouch_invite_status_req',
    'pouch_invite_status_resp',
    'pouch_invite_cancel_req',
    'pouch_invite_cancel_resp',
    // M4 工作流产物：命令目录里的点号 id 与 snake_case 响应都可能成为帧 type。
    'pouch_artifact_list_req',
    'pouch_artifact_list_resp',
    'pouch_artifact_get_req',
    'pouch_artifact_get_resp',
    'pouch.artifact_list',
    'pouch.artifact_get',
    'session_create_req',
    'session_create_resp',
    'cli_execute_req',
    'cli_execute_resp',
    'cmd.invoke',
    'cmd.call',
    'cmd.result',
    'cmd.cancel',
    'approval.req',
    'approval.resp',
    'approval.ack',
    'approval.closed',
    // 工作流（方案 B.8 / C.7）：流程库、运行、关卡与 `flow.*` 事件。
    'flow_list_req',
    'flow_list_resp',
    'flow_get_req',
    'flow_get_resp',
    'flow_save_req',
    'flow_save_resp',
    'flow_delete_req',
    'flow_delete_resp',
    'flow_validate_req',
    'flow_validate_resp',
    'flow_run_start_req',
    'flow_run_start_resp',
    'flow_compose_req',
    'flow_compose_resp',
    'flow_run_patch_req',
    'flow_run_patch_resp',
    'flow_diff_req',
    'flow_diff_resp',
    'flow_edit_req',
    'flow_edit_resp',
    'flow_schema_req',
    'flow_schema_resp',
    'flow_rehearse_req',
    'flow_rehearse_resp',
    'flow_rehearse_answer_req',
    'flow_rehearse_drop_req',
    'flow_gate_resp',
    'flow_run_cancel_req',
    'flow_run_delete_req',
    'flow_run_delete_resp',
    'flow_run_cancel_resp',
    'flow_run_get_req',
    'flow_run_get_resp',
    'flow_node_progress_req',
    'flow_node_progress_resp',
    'flow_run_list_req',
    'flow_run_list_resp',
    'flow.run.changed',
    'flow.node.changed',
    // 工作流运行结束时主机回写了玉简，通知 App 重读那一条（不做载荷传输）。
    'slip.changed',
    // 白话起草的请求/响应对：响应不列入会被当成未知控制帧静默丢掉，
    // SlipDraftClient 只能等 12 秒超时后降级（Phase 4.1）。
    'slip_draft_req',
    'slip_draft_resp',
    'device.hello',
    'device.welcome',
    // 袋子协议帧（docs/storage_protocol_spec.md，载荷内含 ns/op 子路由）。
    'pouch',
    // 多 she 网络（docs/storage_space_plan.md §8，M8）。
    'memory',
    'she',
    // AI 应用平台 Phase 0 帧族（RFC §6.3、docs/schemas/app-frame.schema.json）。
    // 四个 type 都不走聊天持久化，必须进 control 流：不列入会被静默丢掉，
    // 请求方只能等到超时。响应/事件方向跟随请求（D24 第 15 条）。
    'app',
    'app_result',
    'app_error',
    'app_event',
  };

  /// 连接状态变化
  final _stateController = StreamController<PeerConnectionState>.broadcast();
  Stream<PeerConnectionState> get stateChanges => _stateController.stream;

  PeerConnection({required this.peer});

  /// 从已完成握手的 session 创建（用于接受入站连接）
  PeerConnection.fromEstablishedSession({
    required this.peer,
    required NoiseSession noiseSession,
    PeerTunnelStream? tunnelStream,
    WebSocketChannel? wsChannel,
    Stream<Uint8List>? incomingStream,
  }) {
    _noiseSession = noiseSession;
    _tunnelStream = tunnelStream;
    _wsChannel = wsChannel;
    _state = PeerConnectionState.connected;
    _startHeartbeat();
    // 使用提供的 incomingStream（已被预处理过的 relay stream）
    if (incomingStream != null) {
      _incomingSub = incomingStream.listen(
        (data) {
          _noteRawInbound();
          _handleIncomingFrame(utf8.decode(data));
        },
        onDone: () {
          _log.info('Incoming stream closed for ${peer.deviceName}', tag: _tag);
          _setState(PeerConnectionState.disconnected);
        },
      );
    } else if (tunnelStream != null) {
      _listenTunnelStream(tunnelStream);
    } else if (wsChannel != null) {
      _listenWebSocket();
    }
  }

  /// 通过直接 WebSocket 连接对方（Initiator 侧）
  /// 用于主动连接已配对设备的 Channel 端点
  ///
  /// [timeout] 控制底层 TCP/WS 建连超时。内网端点不可达时应使用较短超时
  /// （如 2s）以便快速回退到 Channel，避免长时间阻塞。
  /// [handshakeTimeout] 控制 Noise msg2 等待；扫端口时应对占用口（桌面
  /// ShePaw / 残留 daemon）尽快放弃，避免每个口卡 15s。
  Future<void> connectViaWebSocket(
    String endpoint, {
    Duration timeout = const Duration(seconds: 10),
    Duration handshakeTimeout = const Duration(seconds: 15),
  }) async {
    // 已关闭的 conn 不能「静默成功」：disconnectPeer / 强制复位会 close()，
    // 旧拨号若继续在这个 conn 上试下一个端点，之前 return 会让
    // _tryLocalWs 误判为连上了，UI 拿到一个根本不存在的连接。
    if (_closed) throw StateError('Connection closed');
    final attemptGen = ++_handshakeGen;
    _lastCloseCode = null;
    // 同一对象上重试时，上一轮的入站时间不能算到这次连接头上。
    _lastReceivedAt = null;
    _lastRawInboundAt = null;
    _setState(PeerConnectionState.connecting);

    // 清理上一次尝试遗留的订阅 / socket / 会话。connectViaWebSocket 会在同一个
    // PeerConnection 上按「固定端口 → 存储端口 → 端口扫描 → channel」顺序重试；若不清理，
    // 上一次尝试的 socket 监听器仍然活跃，而 _handleIncomingFrame 用的是实例当前
    // 的 _noiseSession（本次新建的会话）。旧 socket 上迟到的帧会被用新会话解密 →
    // NoiseTransportError: decrypt failed，并造成 socket / 订阅泄漏。
    await _incomingSub?.cancel();
    _incomingSub = null;
    await _releaseSocket();
    _noiseSession?.close();
    _noiseSession = null;

    try {
      // .timeout() 只让 await 抛异常，并不会取消底层连接。迟到完成的
      // WebSocket 会变成「有连接、无监听、永不发 msg1」的孤儿：主机 30s 后
      // 记 peer handshake timeout，持续重试还会续满主机按 IP 的失败计数。
      // 保留 future 引用，迟到完成就立刻关掉。
      final pendingConnect = io.WebSocket.connect(endpoint);
      late final io.WebSocket ioSocket;
      try {
        ioSocket = await pendingConnect.timeout(timeout);
      } catch (_) {
        unawaited(pendingConnect.then(
          (socket) => unawaited(
            socket.close().then((_) {}, onError: (Object _) {}),
          ),
          onError: (Object _) {},
        ));
        rethrow;
      }
      _bindSocket(ioSocket);
      _wsChannel = IOWebSocketChannel(ioSocket);

      // 单一 subscription：第一帧用 Completer 取 msg2 完成握手，之后继续用同一个 sub。
      //
      // 关键：握手完成（_noiseSession.ready 为 true）之前到达的数据帧必须**缓冲**而非
      // 直接交给 _handleIncomingFrame。因为对端握手后会立即补发离线消息 / 回执，这些
      // 帧会在「会话尚未就绪」的微小窗口里被 _handleIncomingFrame 因 !ready 丢弃，导致
      // 本机接收 nonce 与对端发送 nonce 错位 → 之后每一帧都 NoiseTransportError:
      // decrypt failed（确定性死循环，且恰好在「有待发消息」时触发）。
      final handshakeCompleter = Completer<String>();
      final earlyFrames = <String>[];
      _incomingSub = _wsChannel!.stream.listen(
        (data) {
          final frame = data is String ? data : utf8.decode(data as List<int>);
          if (!handshakeCompleter.isCompleted) {
            handshakeCompleter.complete(frame);
          } else if (_noiseSession?.ready != true) {
            earlyFrames.add(frame);
          } else {
            _noteRawInbound();
            _handleIncomingFrame(frame);
          }
        },
        onError: (e) {
          if (!handshakeCompleter.isCompleted) {
            handshakeCompleter.completeError(e);
          }
          // 对端离线时每次重连都会走到这里，不能打 warning/error。
          _log.debug('WebSocket error during connect: $e', tag: _tag);
          _setState(PeerConnectionState.disconnected);
        },
        onDone: () {
          _lastCloseCode = ioSocket.closeCode;
          if (!handshakeCompleter.isCompleted) {
            handshakeCompleter
                .completeError(StateError('WebSocket closed during handshake'));
          }
          _log.debug(
            'WebSocket closed for ${peer.deviceName} '
            'code=${ioSocket.closeCode} reason=${ioSocket.closeReason}',
            tag: _tag,
          );
          _setState(PeerConnectionState.disconnected);
        },
      );

      // Noise IK 握手（使用 completer 等待 msg2）。
      // msg2Completer 自带 timeout，但 msg1 之前的 NoiseIdentity.loadOrCreate /
      // advertisePeerEndpoints（SharedPreferences 平台通道）没有超时：Android
      // 息屏恢复时平台通道卡住会让整次拨号永久挂起。整段再加一层兜底。
      // 超时只覆盖到握手完成；端点学习是 best-effort，放在超时之外。
      final msg2Payload = await _performInitiatorHandshake(
        handshakeCompleter,
        handshakeTimeout: handshakeTimeout,
        attemptGen: attemptGen,
      ).timeout(
        handshakeTimeout + const Duration(seconds: 5),
        onTimeout: () =>
            throw TimeoutException('handshake preparation timed out'),
      );
      _assertHandshakeGen(attemptGen);

      // 连接已建立：清掉上一次（或端口扫描时某个端点）留下的 4403。
      // 否则这条活连接上的陈旧 closeCode 会在之后一次普通断线时被
      // 误判成密钥失配，永久停掉后台自动重连。
      _lastCloseCode = null;
      _setState(PeerConnectionState.connected);
      _startHeartbeat();

      // 学习对端端点是纯记账（内部吞掉所有错误、只写库），不能让它拖累
      // 一条已经握成功的加密连接：一次慢 DB 写不该触发上面的超时把连接关掉。
      unawaited(
          _learnEndpointsFromPayload(msg2Payload, attemptGen: attemptGen));

      // 握手已完成、会话就绪。把握手窗口内缓冲的帧按到达顺序补放。
      // 同步逐个 invoke（不 await）：_handleIncomingFrame 内部用 _recvLock 串行化，按
      // invoke 顺序占位，保证缓冲的早到帧先于之后新到帧处理，nonce 不乱序。此处为同步
      // 循环、无 await，期间不会有新 socket 事件插入，故顺序安全。
      for (final f in earlyFrames) {
        _handleIncomingFrame(f);
      }
      earlyFrames.clear();
    } catch (e) {
      // 作废本次握手代次：被 .timeout() 弃跑的握手 future 仍在跑，等平台
      // 通道恢复后会继续执行；代次不符时它会在每个 await 后立刻退出，
      // 不会再覆盖 _noiseSession / 往新 socket 发旧 msg1。
      ++_handshakeGen;
      // 对端离线是常态，由 PeerConnectionManager 节流汇总；这里只留 debug。
      _log.debug('Connection failed to ${peer.deviceName}: $e', tag: _tag);
      await _incomingSub?.cancel();
      _incomingSub = null;
      await _releaseSocket();
      _setState(PeerConnectionState.disconnected);
      rethrow;
    }
  }

  /// 记下当前 socket，并在它结束时把连接标成断开。
  ///
  /// 换 socket 之前先作废旧的代次：旧 socket 的 `done` 晚到时不能把
  /// 正在握手的新连接打成 disconnected。
  void _bindSocket(io.WebSocket socket) {
    final gen = ++_socketGen;
    _ioSocket = socket;
    socket.done.then((_) {
      if (gen != _socketGen) return;
      _onSocketFinished();
    }, onError: (Object _) {
      if (gen != _socketGen) return;
      _onSocketFinished();
    });
  }

  void _onSocketFinished() {
    if (_closed || _state == PeerConnectionState.disconnected) return;
    _log.info('Peer socket closed for ${peer.deviceName}', tag: _tag);
    _heartbeatTimer?.cancel();
    _setState(PeerConnectionState.disconnected);
  }

  Future<void> _releaseSocket() async {
    _socketGen++;
    final socket = _ioSocket;
    _ioSocket = null;
    _wsChannel = null;
    if (socket == null) return;
    // 半开连接上 close() 的 Future 可能永远不完成（对端不回 close frame），
    // 以前 await 它会把整次 _doConnect 钉死。订阅已 cancel、代次已作废，
    // 旧 socket 的迟到帧不会再影响新握手，这里不必等它收尾。
    // close() 本身也可能同步抛错，不能让它盖掉原来的失败原因。
    try {
      unawaited(socket.close().then((_) {}, onError: (Object _) {}));
    } catch (_) {}
  }

  /// 发送加密消息
  Future<void> sendMessage(PeerMessage message) async {
    await _serializedSend(Uint8List.fromList(utf8.encode(jsonEncode({
      'type': 'message',
      'payload': message.toWireJson(),
    }))));
    _lastActivity = DateTime.now();
  }

  /// 发送控制消息（agent-over-peer）。[json] 必须含 `type` 字段（agent_* 之一）。
  Future<void> sendControl(Map<String, dynamic> json) async {
    final outgoing = await PouchChannel.sealIfNeeded(json);
    await _serializedSend(
        Uint8List.fromList(utf8.encode(jsonEncode(outgoing))));
    _lastActivity = DateTime.now();
  }

  /// 发送已加密会话上的 Noise 明文（store 二进制读块等）。
  Future<void> sendPlain(Uint8List plaintext) async {
    await _serializedSend(plaintext);
    _lastActivity = DateTime.now();
  }

  /// 发送心跳
  Future<void> _sendHeartbeat() async {
    await _serializedSend(Uint8List.fromList(utf8.encode(jsonEncode({
      'type': 'ping',
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    }))));
  }

  /// 回复心跳（失败静默忽略，避免中断接收处理）
  Future<void> _sendPong() async {
    try {
      await _serializedSend(Uint8List.fromList(utf8.encode(jsonEncode({
        'type': 'pong',
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      }))));
    } catch (e) {
      _log.debug('Failed to send pong: $e', tag: _tag);
    }
  }

  /// 序列化发送 — 确保 encrypt + send 原子执行，防止 nonce 并发冲突。
  ///
  /// 发送失败（会话未就绪 / 加密失败 / 传输层已断）会向上抛出异常，
  /// 由调用方决定如何处理（业务消息会被重新入队，心跳会触发断开重连）。
  /// 这点至关重要：若在此吞掉异常，半开连接期间发出的消息会被误判为
  /// 已发送，重连后不会补发，从而永远停留在「未送达」状态。
  Future<void> _serializedSend(Uint8List plaintext) async {
    final prev = _sendLock;
    final completer = Completer<void>();
    _sendLock = completer.future;

    await prev; // 等待上一次发送完成
    try {
      if (_noiseSession == null || !_noiseSession!.ready) {
        throw StateError('Noise session not ready');
      }
      final ciphertext = await _noiseSession!.encrypt(plaintext);
      final frame = encodeFrame(Frame(t: FrameType.data, payload: ciphertext));
      try {
        _send(frame);
      } catch (_) {
        // encrypt 已推进发送 nonce，此时底层传输已断，立刻标断开并释放旧 socket，
        // 避免滞留到下一次心跳才触发重连。
        _heartbeatTimer?.cancel();
        _setState(PeerConnectionState.disconnected);
        unawaited(_releaseSocket());
        rethrow;
      }
    } finally {
      completer.complete();
    }
  }

  /// 关闭连接
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    // 让仍在跑的握手 / 端点学习 future 立刻过期，别再碰这个已关闭对象。
    ++_handshakeGen;
    _heartbeatTimer?.cancel();
    _incomingSub?.cancel();
    _noiseSession?.close();
    final socket = _ioSocket;
    final channel = _wsChannel;
    _socketGen++;
    _ioSocket = null;
    _wsChannel = null;
    if (socket != null) {
      unawaited(socket.close().then((_) {}, onError: (Object _) {}));
    } else if (channel != null) {
      unawaited(channel.sink.close().then((_) {}, onError: (Object _) {}));
    }
    _tunnelStream?.close();
    _setState(PeerConnectionState.disconnected);
    _messageController.close();
    _ackController.close();
    _controlController.close();
    _binaryController.close();
    _stateController.close();
  }

  // ── 内部方法 ────────────────────────────────────────────────────────────

  /// 握手前把实际用来加密 msg1 的那把公钥指纹打出来。
  ///
  /// 主机侧只会看到「decrypt error → 4403」，看不出 App 到底拿了哪把 key。
  /// 指纹和配对记录对不上（或 key 为空）就说明拿错了 peer 对象，不是网络问题。
  void _logPinnedKey() {
    if (peer.publicKey.isEmpty) {
      _log.warning(
        'Handshake to ${peer.deviceName} has no pinned key '
        '(peer id=${peer.id}, paired fp=${peer.fingerprint})',
        tag: _tag,
      );
      return;
    }
    final pinned = _shortFingerprint(peer.publicKey);
    if (peer.fingerprint.isNotEmpty && pinned != peer.fingerprint) {
      _log.warning(
        'Pinned key mismatch for ${peer.deviceName}: '
        'key fp=$pinned, paired fp=${peer.fingerprint} (peer id=${peer.id})',
        tag: _tag,
      );
      return;
    }
    _log.debug(
      'Handshake to ${peer.deviceName} pinning fp=$pinned '
      '(peer id=${peer.id})',
      tag: _tag,
    );
  }

  /// 被弃跑的握手 future 恢复后，靠它认出自己已经过期。抛出的错误由
  /// `Future.timeout` 的监听吞掉，不会再回到 connectViaWebSocket 的 catch。
  void _assertHandshakeGen(int attemptGen) {
    if (attemptGen != _handshakeGen) {
      throw StateError('superseded handshake');
    }
  }

  /// 返回 msg2 的明文负载；端点学习由调用方在超时范围之外进行。
  Future<Uint8List> _performInitiatorHandshake(
    Completer<String> msg2Completer, {
    required int attemptGen,
    Duration handshakeTimeout = const Duration(seconds: 15),
  }) async {
    final identity = await NoiseIdentity.loadOrCreate();
    _assertHandshakeGen(attemptGen);
    // msg1 用 peer.publicKey 加密。它和配对记录里的指纹对不上时，主机解不开
    // msg1，只会回 4403 / 「handshake key mismatch」，看着像网络问题；把实际
    // 用的 key 指纹打出来，才分得清是密钥漂了还是端点在乱试。
    _logPinnedKey();
    final session = await NoiseSession.initiator(
      staticPublicKey: identity.publicKey,
      staticPrivateKey: identity.privateKey,
      pinnedPeerStaticPublicKey: peer.publicKey,
    );
    _assertHandshakeGen(attemptGen);
    _noiseSession = session;

    final advertise = await advertisePeerEndpoints();
    _assertHandshakeGen(attemptGen);
    final msg1Body = <String, dynamic>{
      'type': 'reconnect',
      'device_id': identity.fingerprintHex,
    };
    if (advertise.local != null) {
      msg1Body['local_endpoint'] = advertise.local;
    }
    if (advertise.channel != null) {
      msg1Body['channel_endpoint'] = advertise.channel;
    }

    // 发送 msg1
    final msg1Payload = Uint8List.fromList(utf8.encode(jsonEncode(msg1Body)));
    final msg1 = await _noiseSession!.writeHandshake1(msg1Payload);
    _assertHandshakeGen(attemptGen);
    final frame1 = encodeFrame(Frame(t: FrameType.hs, payload: msg1));
    _send(frame1);

    // 等待 msg2（通过 Completer，复用同一个 subscription）
    final msg2Raw = await msg2Completer.future.timeout(handshakeTimeout);
    _assertHandshakeGen(attemptGen);
    final msg2Frame = decodeFrame(msg2Raw);
    if (msg2Frame.t != FrameType.hs) {
      throw StateError('Expected handshake frame, got ${msg2Frame.t}');
    }
    final result = await _noiseSession!.readHandshake2(msg2Frame.payload);
    _assertHandshakeGen(attemptGen);
    return result.msg2Payload;
  }

  /// 从 reconnect_ack（或对端 msg1）学习并持久化端点。
  Future<void> _learnEndpointsFromPayload(
    Uint8List raw, {
    required int attemptGen,
  }) async {
    // 连接已被替换 / 关闭：旧握手的端点不能覆盖新连接学到的值。
    if (attemptGen != _handshakeGen) return;
    try {
      final map = jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
      final channel = map['channel_endpoint'] as String?;
      final local = map['local_endpoint'] as String?;
      if (channel == null && local == null) return;
      final storage = PeerStorageService();
      if (channel != null &&
          channel.isNotEmpty &&
          channel != peer.channelEndpoint) {
        await storage.updateChannelEndpoint(peer.id, channel);
        // 写库期间连接可能已被入站替换 / close()：后面每一步都要重新核对，
        // 否则会把旧握手的端点写到新连接头上。
        if (attemptGen != _handshakeGen) return;
        _log.debug('Learned channel endpoint for ${peer.deviceName}: $channel',
            tag: _tag);
      }
      final cliLoopback = await localCliDialEndpoint(peer.fingerprint);
      if (attemptGen != _handshakeGen) return;
      if (cliLoopback != null) {
        if (peer.localEndpoint != cliLoopback) {
          await storage.updateLocalEndpoint(peer.id, cliLoopback);
        }
        return;
      }
      final learnedLocal = local;
      if (learnedLocal != null &&
          shouldReplaceLocalEndpoint(peer.localEndpoint, learnedLocal)) {
        final server = PeerLocalServer.instance;
        if (isOwnLocalEndpoint(
          learnedLocal,
          ownHost: server.address,
          ownPort: server.port,
        )) {
          _log.debug(
            'Skip learning own PeerLocalServer as peer endpoint',
            tag: _tag,
          );
        } else {
          await storage.updateLocalEndpoint(peer.id, learnedLocal);
          _log.debug(
            'Learned local endpoint for ${peer.deviceName}: $learnedLocal',
            tag: _tag,
          );
        }
      }
    } catch (e) {
      _log.debug('Skip endpoint learning: $e', tag: _tag);
    }
  }

  void _listenWebSocket() {
    _incomingSub = _wsChannel!.stream.listen(
      (data) {
        _noteRawInbound();
        final frame = data is String ? data : utf8.decode(data as List<int>);
        _handleIncomingFrame(frame);
      },
      onError: (e) {
        _log.warning('WebSocket error: $e', tag: _tag);
        _setState(PeerConnectionState.disconnected);
      },
      onDone: () {
        _log.info('WebSocket closed for ${peer.deviceName}', tag: _tag);
        _setState(PeerConnectionState.disconnected);
      },
    );
  }

  void _listenTunnelStream(PeerTunnelStream stream) {
    _incomingSub = stream.incoming.listen(
      (data) {
        _noteRawInbound();
        final frame = utf8.decode(data);
        _handleIncomingFrame(frame);
      },
      onDone: () {
        _log.info('Tunnel stream closed for ${peer.deviceName}', tag: _tag);
        _setState(PeerConnectionState.disconnected);
      },
    );
  }

  Future<void> _handleIncomingFrame(String raw) async {
    // 序列化接收处理 — 防止并发 decrypt 导致 nonce 乱序
    final prev = _recvLock;
    final completer = Completer<void>();
    _recvLock = completer.future;

    await prev;
    try {
      final frame = decodeFrame(raw);
      if (frame.t != FrameType.data) return;

      if (_noiseSession == null || !_noiseSession!.ready) return;
      final plaintext = await _noiseSession!.decrypt(frame.payload);
      if (StoreBinaryChunk.looksLike(plaintext)) {
        if (!_binaryController.isClosed) {
          _binaryController.add(plaintext);
        }
        _lastActivity = DateTime.now();
        _lastReceivedAt = _lastActivity;
        return;
      }
      var json = jsonDecode(utf8.decode(plaintext)) as Map<String, dynamic>;
      if (json['type'] == 'pouch_sealed') {
        json = await PouchChannel.openIfSealed(json);
      }

      _lastActivity = DateTime.now();
      _lastReceivedAt = _lastActivity;

      final type = json['type'];
      if (type is String && _controlTypes.contains(type)) {
        if (!_controlController.isClosed) {
          _controlController.add(json);
        }
        return;
      }

      switch (type) {
        case 'message':
          final msg = PeerMessage.fromWireJson(
            json['payload'] as Map<String, dynamic>,
            peer.id,
          );
          _messageController.add(msg);
          // 自动回复已送达回执（不 await，避免阻塞接收）
          unawaited(_sendDeliveredAckWithTrace(msg));
          break;

        case 'ack':
          final messageId = json['message_id'] as String;
          final status = json['status'] as String;
          _ackController
              .add(PeerAckEvent(messageId: messageId, status: status));
          break;

        case 'ping':
          // 主机把事件日志的 head_seq 搭在 ping 上，转给控制流让 HubEventClient
          // 跟本地游标对账。丢帧若发生在最后一帧，seq 连续性自检察觉不到。
          if (json['head_seq'] is int && !_controlController.isClosed) {
            _controlController.add(json);
          }
          // fire-and-forget；发送失败不应中断接收流程
          unawaited(_sendPong());
          break;

        case 'pong':
          break;
      }
    } catch (e) {
      _log.error('Error handling incoming frame', tag: _tag, error: e);
      // decrypt 失败意味着 Noise 会话已损坏（phase=closed），无法再收发任何帧。
      // 必须主动断开以触发上层重连、重建会话；否则连接会停留在「state=connected
      // 但会话已死」的僵尸态：发送时静默失败，而 _triggerImmediateReconnect 又因
      // 「看起来仍已连接」而跳过重连，导致消息一直发不出去。
      if (e is NoiseTransportError) {
        _heartbeatTimer?.cancel();
        _setState(PeerConnectionState.disconnected);
        unawaited(_releaseSocket());
      }
    } finally {
      completer.complete();
    }
  }

  /// 发送投递回执（失败不致命：对端重连后会重新触发已读/送达逻辑）
  Future<void> _sendAck(String messageId, String status) async {
    try {
      await _serializedSend(Uint8List.fromList(utf8.encode(jsonEncode({
        'type': 'ack',
        'message_id': messageId,
        'status': status,
      }))));
    } catch (e) {
      _log.debug('Failed to send ack ($status) for $messageId: $e', tag: _tag);
    }
  }

  Future<void> _sendDeliveredAckWithTrace(PeerMessage msg) async {
    var ackSent = false;
    String? ackError;
    try {
      await _serializedSend(Uint8List.fromList(utf8.encode(jsonEncode({
        'type': 'ack',
        'message_id': msg.id,
        'status': 'delivered',
      }))));
      ackSent = true;
    } catch (e) {
      ackError = e.toString();
      _log.debug('Failed to send ack (delivered) for ${msg.id}: $e', tag: _tag);
    }
    PeerDeliveryTraceService.instance.traceInboundMessage(
      peerId: peer.id,
      message: msg,
      ackSent: ackSent,
      ackError: ackError,
    );
  }

  /// 发送已读回执（批量）
  Future<void> sendReadReceipts(List<String> messageIds) async {
    for (final id in messageIds) {
      await _sendAck(id, 'read');
    }
  }

  void _send(String frameStr) {
    if (_closed) {
      throw StateError('Connection closed');
    }
    final socket = _ioSocket;
    if (socket != null && socket.readyState != io.WebSocket.open) {
      throw StateError('WebSocket closed');
    }
    if (_wsChannel != null) {
      _wsChannel!.sink.add(frameStr);
    } else if (_tunnelStream != null && !_tunnelStream!.isClosed) {
      _tunnelStream!.send(Uint8List.fromList(utf8.encode(frameStr)));
    } else {
      throw StateError('No active transport for ${peer.deviceName}');
    }
  }

  /// 心跳发送间隔（15s 一次，搭配 60s 活性超时更快发现静默半开链路）。
  static const _heartbeatInterval = Duration(seconds: 15);

  /// 探活默认预算。`resumeAll` 与发前探活共用同一个值，避免两个调用方
  /// 各自写死不同的秒数（旧实现 2s / 6s 并存，是重连风暴的来源之一）。
  /// 每次调用各自持有自己的 waiter 与截止时间，不做单飞共享：共享一个
  /// 绝对 deadline 会让晚加入的调用方拿到被截断的探测窗口。
  /// [PeerConnectionManager.sendControl] 把这段探活时间计入同一条绝对
  /// 截止线，所以不能超过登录 / 凭据续期的外层预算。
  static const Duration defaultProbeTimeout = Duration(seconds: 3);

  /// 主动探活：发送 ping，等待对端任意入站帧（pong / 业务帧）刷新接收时间。
  ///
  /// resumeAll 用它区分「桌面端后台后仍存活的连接」与「移动端被系统冻结的
  /// 半开连接」：探活成功 → 保留连接；失败 → 重建。只看入站帧 —— 本端自己的
  /// 发送不能证明对端可达。
  Future<bool> probeLiveness({
    Duration timeout = defaultProbeTimeout,
  }) {
    if (_closed || _state != PeerConnectionState.connected) {
      return Future<bool>.value(false);
    }
    // 不共享 future：每个调用方从自己被调用的时刻起算 timeout。
    // 旧实现把同一个单飞 future 原样返回给所有调用方，晚加入者只能拿到
    // 剩余的探测窗口，甚至被先加入者的短超时连坐判死。
    // 并发探测只会多发一个 ping，主机对每个 ping 立即回 pong，代价可忽略；
    // 任意入站帧都会唤醒本连接上所有 waiter。
    return _runProbeLiveness(timeout);
  }

  Future<bool> _runProbeLiveness(Duration timeout) async {
    if (_closed || _state != PeerConnectionState.connected) return false;
    final startedAt = DateTime.now();
    final waiter = Completer<bool>();
    _livenessWaiters.add(waiter);
    try {
      final heartbeat = debugHeartbeatOverride;
      if (heartbeat != null) {
        await heartbeat();
      } else {
        await _sendHeartbeat();
      }
    } catch (_) {
      _livenessWaiters.remove(waiter);
      return false;
    }
    final received = lastReceivedAt;
    if (received != null && received.isAfter(startedAt)) {
      _livenessWaiters.remove(waiter);
      return true;
    }
    try {
      return await waiter.future.timeout(timeout, onTimeout: () => false);
    } finally {
      _livenessWaiters.remove(waiter);
    }
  }

  /// 活性超时阈值：超过该时长未收到任何帧（含对端 pong）即判定连接已死。
  /// 取 4 个心跳周期，容忍手机短暂切后台/网络抖动，又能较快发现半开连接。
  static const _livenessTimeout = Duration(seconds: 60);

  void _startHeartbeat() {
    _connectedAt = DateTime.now();
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(_heartbeatInterval, (_) async {
      // 半开连接（对端消失但 TCP FIN 未到达，relay/移动网络常见）不会触发
      // onDone，必须靠入站帧判断。本端自己的发送（含这次心跳）不能把计时
      // 拨回去，否则废连接会一直停在 connected，工作流页刷新也发不出去。
      final connectedAt = _connectedAt;
      if (connectedAt != null &&
          peerInboundExpired(
            lastReceivedAt,
            connectedAt,
            DateTime.now(),
            _livenessTimeout,
          )) {
        _log.warning(
          'Heartbeat timeout (no inbound frame for ${_livenessTimeout.inSeconds}s) '
          'for ${peer.deviceName}, dropping connection',
          tag: _tag,
        );
        // 标记断开会触发上层 _onDisconnected → 调度重连，重建可用路径。
        _heartbeatTimer?.cancel();
        _setState(PeerConnectionState.disconnected);
        unawaited(_releaseSocket());
        return;
      }
      try {
        await _sendHeartbeat();
      } catch (e) {
        // 心跳发送失败说明传输层已断（如 WiFi 关闭）。立即判定断开并触发
        // 重连，无需等待 120s 活性超时，从而更快地恢复可用连接。
        _log.warning(
          'Heartbeat send failed for ${peer.deviceName}, dropping connection: $e',
          tag: _tag,
        );
        _heartbeatTimer?.cancel();
        _setState(PeerConnectionState.disconnected);
        unawaited(_releaseSocket());
      }
    });
    _lastActivity = DateTime.now();
  }

  void _setState(PeerConnectionState newState) {
    if (_state == newState) return;
    _state = newState;
    if (newState == PeerConnectionState.disconnected) {
      _failLivenessWaiters();
    }
    if (!_stateController.isClosed) {
      _stateController.add(newState);
    }
  }
}

/// 回执事件
class PeerAckEvent {
  final String messageId;
  final String status; // 'delivered' or 'read'
  PeerAckEvent({required this.messageId, required this.status});
}

/// 公钥的 16 位十六进制指纹：`sha256(publicKey)` 前 8 字节。
/// 与配对记录、主机侧的 `fingerprint` 是同一套算法。
String _shortFingerprint(Uint8List publicKey) {
  final digest = crypto.sha256.convert(publicKey).bytes;
  final sb = StringBuffer();
  for (var i = 0; i < 8; i++) {
    sb.write(digest[i].toRadixString(16).padLeft(2, '0'));
  }
  return sb.toString();
}

/// 诊断用：暴露给测试，确认算法和主机侧一致。
@visibleForTesting
String peerKeyFingerprint(Uint8List publicKey) => _shortFingerprint(publicKey);

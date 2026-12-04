import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart'
    show ChangeNotifier, ValueNotifier, VoidCallback, visibleForTesting;
import 'package:flutter/widgets.dart';
import 'package:uuid/uuid.dart';
import '../models/mention_entry.dart';
import '../models/message.dart';
import '../utils/message_utils.dart';
import '../models/channel.dart';
import '../models/remote_agent.dart';
import '../models/attachment_data.dart';
import '../models/instruction_message.dart';
import '../models/pending_attachment.dart';
import '../models/queued_message.dart';
import '../services/chat_service.dart';
import '../services/messaging/agent_messaging_service.dart';
import '../services/local_database_service.dart';
import '../services/attachment_service.dart';
import '../storage/store_protocol.dart';
import '../services/message_search_service.dart';
import '../services/task/acp_task_contract.dart';
import '../services/app_lifecycle_service.dart';
import '../services/notification_service.dart';
import '../services/interactive_response_handler.dart';
import '../services/logger_service.dart';
import '../services/she_service.dart';
import '../services/approval/cli_approval_card.dart';
import '../services/approval/cli_audit_fold.dart';
import '../services/approval/pending_approval_hub.dart';
import '../services/approval/pending_approval_item.dart';
import '../services/cli_approval_coordinator.dart';
import '../services/cli_approval_service.dart';
import '../widgets/form_field_shape.dart';
import '../clis/shepaw/os/os_executor.dart' as os_exec;
import '../peer/host_she_turn.dart';
import '../peer/services/hub_group_sessions.dart';
import '../services/messaging/session_pouch_images.dart';
import '../storage/chat_storage_open.dart';
import '../storage/store_service.dart';
import '../peer/pouch_turn_relay.dart';
import '../peer/services/hub_event_client.dart';
import '../peer/services/peer_agent_client_service.dart';
import '../peer/services/peer_turn_recovery.dart';
import '../peer/services/peer_connection_manager.dart';
import '../peer/services/session_runtime_mirror.dart';
import '../storage/store_uri_reader.dart';
import '../peer/services/peer_connection.dart'
    show PeerConnectionEvent, PeerConnectionEventType;
import '../peer/services/peer_inflight_turn.dart' show bareMessageId;
import '../peer/peer_approval_selection.dart';
import '../peer/peer_approval_payload.dart';
import '../peer/models/card_status.dart';
import '../peer/interaction_card_close.dart' show metadataMarkingFormDeferred;
import '../peer/models/paired_peer.dart' show PeerConnectionState;
import '../services/group/group_member_session_service.dart';
import '../services/group/group_orchestration_continuation.dart';
import '../services/dispatch/she_relay_session_service.dart';
import '../services/composer_draft_service.dart';
import '../services/session/last_activated_session_store.dart';
import '../peer/services/hub_group_registry.dart';
import '../service_locator.dart' show getIt;
import '../utils/session_utils.dart';
import 'chat_attachment_coordinator.dart';
import 'chat_attachment_validator.dart';
import 'chat_streaming_text.dart';
import 'chat_lifecycle_coordinator.dart';
import 'chat_group_streaming_tracker.dart';
import 'chat_group_turn_gate.dart';
import 'group_mention_resolver.dart';
import 'chat_message_reconciler.dart';
import 'chat_send_planner.dart';
import 'dm_send_turn_planner.dart';
import 'group_interaction_planner.dart';
import 'chat_load_channel_planner.dart';
import 'streaming_action_confirmation.dart';
import 'inbound_file_message_parser.dart';
import 'peer_approval_completer_resolver.dart';
import 'chat_events.dart';
import 'chat_message_window.dart';
import '../storage/agent_workspace_uris.dart';
import '../services/event/event_bus.dart';
import '../services/event/event_scope.dart';

// ChatEvent 及其全部子类已拆分到 chat_events.dart，这里重新导出，
// 使现有 `import '../controllers/chat_controller.dart'` 的调用方无需改动。
export 'chat_events.dart';
export 'chat_message_window.dart';

// 部分低耦合的方法簇（会话管理、群成员管理）以 part + mixin 形式拆到独立文件，
// 与本文件同属一个库，因此可直接访问 _ChatControllerBase 的私有字段与辅助方法。
part 'chat_controller_sessions.dart';
part 'chat_controller_group_members.dart';
part 'chat_controller_interactions.dart';
part 'chat_controller_messaging.dart';
part 'chat_controller_load.dart';

int _messageWindowSignature(Message message) {
  final metadata = message.metadata;
  final metadataHash = metadata == null
      ? 0
      : Object.hashAll(<Object>[
          metadata.length,
          for (final entry in metadata.entries)
            Object.hash(
              entry.key,
              entry.value.runtimeType,
              _metadataValueHash(entry.value, 0),
            ),
        ]);
  return Object.hash(
    message.id,
    message.type.index,
    message.timestampMs,
    message.replyTo,
    message.from.id,
    message.from.type,
    message.from.name,
    message.content.length,
    message.content.hashCode,
    identityHashCode(metadata),
    metadataHash,
  );
}

int _metadataValueHash(Object? value, int depth) {
  if (value == null || depth > 2) return 0;
  if (value is String) return Object.hash(value.length, value.hashCode);
  if (value is num || value is bool) {
    return Object.hash(value.runtimeType, value);
  }
  if (value is Map) {
    final parts = <Object>[value.length];
    var count = 0;
    for (final entry in value.entries) {
      if (count++ >= 16) break;
      parts.add(Object.hash(
        entry.key.toString(),
        _metadataValueHash(entry.value, depth + 1),
      ));
    }
    return Object.hashAll(parts);
  }
  if (value is Iterable) {
    final parts = <Object>[value.runtimeType];
    var count = 0;
    for (final item in value) {
      if (count++ >= 16) break;
      parts.add(_metadataValueHash(item, depth + 1));
    }
    return Object.hashAll(parts);
  }
  return Object.hash(value.runtimeType, identityHashCode(value));
}

/// `pouch_session_queue` 回执的细分结果。
///
/// `accepted` 沿用 [QueueMutationAck.accepted]：主机收到并回了权威快照，
/// 护盾可以收敛；但它**不代表**这次改动真的落地。`changed` 只认 `status=ok`
/// （编辑 / 重排关弹窗用），`removed` 还要求 `affected_ids` 非空（撤回回填
/// 草稿用）。把三者混成一个 bool 会让 `already_started` 也把正文塞回输入框。
class _QueueAckOutcome {
  const _QueueAckOutcome({
    required this.accepted,
    required this.changed,
    required this.removed,
    this.removedAttachments = const <Map<String, dynamic>>[],
    this.gone = false,
  });

  const _QueueAckOutcome.rejected()
      : accepted = false,
        changed = false,
        removed = false,
        removedAttachments = const <Map<String, dynamic>>[],
        gone = false;

  final bool accepted;
  final bool changed;
  final bool removed;

  /// 定向 `queue_ack` 带回、这次真的删掉的排队条附件（name + pouch_uri）。
  /// 主机 `previews()` 不再发 `attachment_uris`，撤回回填只能信这份定向回执。
  final List<Map<String, dynamic>> removedAttachments;

  /// `already_started` / `not_found`：条目已经不在可编辑队列里。
  final bool gone;
}

/// revision 0、没有 running / turn，且队列为空或只有本机乐观条。
/// 这种占位不能挡住后来到达的主机权威快照。
bool _isUnconfirmedLocalQueue(SessionState value) {
  if (value.revision != 0 || value.isRunning || value.turnId.isNotEmpty) {
    return false;
  }
  if (value.queue.isEmpty) return true;
  return value.queue.every(
    (item) => item.optimistic || item.requestId.startsWith('opt_'),
  );
}

// ---------------------------------------------------------------------------
// ChatController
// ---------------------------------------------------------------------------

/// ChatController 的状态与核心逻辑基类。
///
/// 持有全部字段、构造与核心方法；低耦合的方法簇通过 part 文件中的 mixin
/// （[_MessagingOps]、[_SessionOps]、[_GroupMemberOps]、[_InteractionOps]）挂载到具体的 [ChatController] 子类上。
abstract class _ChatControllerBase extends ChangeNotifier
    with InteractiveStreamingContext {
  // ---- Constructor parameters ----
  final String? agentId;
  final String? initialAgentName;
  final String? initialAgentAvatar;
  final String? initialChannelId;
  final bool embedded;
  final VoidCallback? onClose;
  final void Function(
    String channelId, {
    String? highlightMessageId,
    bool inPlace,
  })? onSwitchChannel;
  final String Function() getUserId;
  final String Function() getUserName;

  // ---- Services ----
  late final ChatService chatService;
  late final AttachmentService attachmentService;
  late final ChatAttachmentCoordinator attachmentCoordinator;
  late final MessageSearchService searchService;
  late final LocalDatabaseService localDatabaseService;
  late final InteractiveResponseHandler interactiveResponseHandler;

  // ---- Event stream ----
  final _eventController = StreamController<ChatEvent>.broadcast();
  Stream<ChatEvent> get events => _eventController.stream;

  /// 非逐字的内容通知：交互卡、reconcile、终态刷新。结构快照没变时，
  /// 外层不会 setState，列表靠这个补一次重建。
  ///
  /// 逐字 chunk 不走这里，走 [streamingListenable]，只刷新正在输出的气泡。
  final ChangeNotifier contentListenable = ChangeNotifier();

  /// 流式 chunk / 进度帧。只让正在输出的气泡重建。
  final ChangeNotifier streamingListenable = ChangeNotifier();

  // ---- Core message state ----
  List<Message> messages = [];
  Map<String, Message> messageIdMap = {};
  bool isLoading = false;

  /// 本机视图是空的、还在等主机那一页回来判定「是不是真没有消息」。
  ///
  /// 和 [isLoading] 分开：进页的主机往返（外网代理下可达数秒）只压住空状态，
  /// 不再锁输入框和发送按钮。
  bool awaitingHostHistory = false;

  bool isSearching = false;
  String searchQuery = '';

  /// True when older history may still exist beyond the in-memory window.
  /// The minimap listens directly so async refreshes cannot be swallowed by
  /// the outer structural snapshot gate.
  final ValueNotifier<bool> hasMoreOlderMessagesNotifier =
      ValueNotifier<bool>(false);
  bool _disposed = false;
  bool get hasMoreOlderMessages => hasMoreOlderMessagesNotifier.value;
  set hasMoreOlderMessages(bool value) {
    // Async paging/count refreshes can outlive the screen. Ignore their final
    // writes instead of notifying a disposed ChangeNotifier in debug builds.
    if (_disposed) return;
    hasMoreOlderMessagesNotifier.value = value;
  }

  /// True while [loadOlderMessages] is in flight.
  bool isLoadingOlderMessages = false;

  /// 只驱动顶部加载圈。翻页开始时不要走 [_notify]，否则整列会在数据到达前重建一次。
  final ValueNotifier<bool> olderMessagesLoading = ValueNotifier(false);

  // ---- Streaming state ----
  final ChatStreamingSession streaming = ChatStreamingSession();

  /// DM 流式回合期间收到 DB 写入通知时置位：全量 reload 会顶掉流式占位
  /// 气泡（applyContentTo 找不到目标后流式静默中断），推迟到回合结束
  /// （streaming.clear 触发 onClear）后补一次 reconcile。
  bool _dmReconcileAfterStreaming = false;

  /// 僵尸 streaming 会话的兜底定时器：回合终态事件丢失（onTaskCompleted /
  /// onTaskError 未达、peer 挂起等）时 streaming.clear() 永不执行，被 defer
  /// 的 DB reconcile 会永久挂起。定时器强制自愈：无存活任务时清掉僵尸占位
  /// 并补做 reload；任务仍存活时不动（终态事件会负责清理，避免顶掉流式占位）。
  Timer? _dmReconcileFallbackTimer;

  @override
  String? get streamingMessageId => streaming.messageId;
  @override
  set streamingMessageId(String? v) {
    if (v == null) {
      streaming.messageId = null;
    } else {
      streaming.messageId = v;
    }
  }

  @override
  String get streamingContent => streaming.content;
  @override
  set streamingContent(String v) => streaming.content = v;

  // ---- Processing / queue ----
  bool isProcessing = false;

  /// DM 回合接管共用 UI 状态（streaming / isProcessing / token）的代际。
  /// 排队回合在主机真正开跑那一轮才 `++`；上一轮的 finally 若晚到，
  /// 凭代际就能认出自己已经不是当前回合，不去清掉新回合的状态。
  int _dmTurnEpoch = 0;

  /// 正在看别的设备发起的主机回合。气泡跟着流式占位长，标题显示正在输入，
  /// 但停止按钮不能停掉那一轮（停的是本机任务）。
  bool mirrorsRemoteTurn = false;
  ACPCancellationToken? acpCancellationToken;

  /// 待发送队列的**只读投影**：主机会话队列是唯一真相源。
  /// 编辑/删除/重排一律通过 _syncHostQueue 发给主机，改完由
  /// `session.state` 收敛；本机不再维护第二份待发列表，也不再自行出队重发。
  List<QueuedMessage> get messageQueue {
    final state = sessionState?.value;
    if (state == null || state.queue.isEmpty) return const <QueuedMessage>[];
    return <QueuedMessage>[
      for (final item in state.queue)
        QueuedMessage(
          id: item.requestId,
          content: item.content,
          hostOwned: true,
        ),
    ];
  }

  /// 0ms 乐观排队项的本地 id（`opt_<user_message_id>`）。主机的真实
  /// `request_id` 由 relay 另行生成，这类 id 发给主机只会得到 `not_found`；
  /// 面板据此隐藏全部改动入口，控制器也兜底拒绝。
  Set<String> get optimisticQueueIds => <String>{
        for (final item in sessionState?.value.queue ?? const <QueuedItem>[])
          if (item.optimistic || item.requestId.startsWith('opt_'))
            item.requestId,
      };

  /// 当前会话在主机 SessionRuntime 里的 key。
  ///
  /// 群聊、惜宝 DM、非 Peer 储物袋回合用**原始 channel_id**。
  /// Peer ACP（`agent_chat`）一律是 `agent:<远端 agentId>:<session>`，
  /// 本地 channel 即使以 `psess_` / `dm_` 开头也不能按前缀提前返回——
  /// 否则 0ms 乐观条会写进错误的 key，挡住主机权威快照。
  String? get sessionRuntimeKey {
    final cid = currentChannelId;
    if (cid == null || cid.isEmpty) return null;
    if (_hostQueueUsesRawChannelId(cid)) return cid;
    final aid = agentId;
    if (aid == null || aid.isEmpty) return cid;
    return SessionRuntimeMirror.sessionKey(
      agentId: hubAgentIdFromRaw(aid, peerId: _agentSourcePeerId ?? ''),
      channelId: cid,
    );
  }

  /// 群 / 惜宝 / 非 Peer 储物袋：主机 key 就是 channel_id。
  /// Peer ACP 即使 channel 带 `psess_` / `dm_` 也走 `agent:` 键。
  bool _hostQueueUsesRawChannelId(String cid) {
    if (isGroupMode || cid.startsWith('group_')) return true;
    if (_isHostSheDm) return true;
    if (isPeerAgent) return false;
    const pouchPrefixes = <String>['psess_', 'group_', 'dm_'];
    return pouchPrefixes.any(cid.startsWith);
  }

  /// 惜宝走 `pouch_dm_turn`，主机用原始 channel_id，不走 `agent:` 键。
  bool get _isHostSheDm {
    if (_relaysHostSheTurn) return true;
    final aid = agentId;
    if (aid == null || aid.isEmpty) return false;
    if (SheService.isSheIdentity(aid)) return true;
    final hub = hubAgentIdFromRaw(aid, peerId: _agentSourcePeerId ?? '');
    return hub != aid && SheService.isSheIdentity(hub);
  }

  /// UI 直接订阅这份状态，不经过外层结构快照门控：
  /// `session_ack` / `session.state` 一到达，排队条同帧刷新，不需要手势。
  ValueNotifier<SessionState>? get sessionState {
    // widget 测试常直接 new ChatController 而不跑 setupServiceLocator。
    if (!getIt.isRegistered<SessionRuntimeMirror>()) return null;
    final mirror = getIt<SessionRuntimeMirror>();
    final cid = currentChannelId;
    if (cid == null || cid.isEmpty) return null;
    final key = sessionRuntimeKey;
    final bare = cid.startsWith('psess_') ? cid.substring(6) : cid;
    final remoteAgentId = agentId == null || agentId!.isEmpty
        ? null
        : hubAgentIdFromRaw(agentId!, peerId: _agentSourcePeerId ?? '');
    // 1) 精确 key；2) 主机保存的裸 `psess_` / `group_` / `dm_` 形态；
    // 3) 老版本拼的 `psess_<bare>`；4) 按会话后缀 + remoteAgentId 消歧。
    // 冷启动时自己建的占位 notifier 不能挡住后来到达的主机权威快照：
    // agent_chat 的主机 key 是 `agent:<id>:<session>`，而本地兜底 key 是裸
    // channel_id，两者形状不同。空占位先记着，找不到权威状态再退回它。
    ValueNotifier<SessionState>? coldStart;
    for (final candidate in <String?>[
      key,
      cid,
      'psess_$bare',
    ]) {
      if (candidate == null || candidate.isEmpty) continue;
      final exact = mirror.peek(candidate);
      if (exact == null) continue;
      final value = exact.value;
      if (_isUnconfirmedLocalQueue(value)) {
        coldStart ??= exact;
        continue;
      }
      return exact;
    }
    final byChannel = mirror.notifierForChannel(
      cid,
      remoteAgentId: remoteAgentId,
    );
    // 只有乐观条的 revision 0 占位不能优先于主机权威快照。
    if (byChannel != null && !_isUnconfirmedLocalQueue(byChannel.value)) {
      return byChannel;
    }
    if (coldStart != null) return coldStart;
    if (byChannel != null) return byChannel;
    // 冷启动也要绑定：镜像里还没有这一份状态时不返回 null，否则首次排队
    // 到达时面板永远挂不上。notifierFor 创建的空状态随后由 session.state 覆盖。
    if (key == null || key.isEmpty) return null;
    return mirror.notifierFor(key);
  }

  VoidCallback? _sessionRuntimeListener;

  /// 主机最近一次宣告「正在跑」的 turn id。只有从 running 翻到 idle
  /// 才允许收起占位，启动对账看到 idle 不会误清用户正在看的回复。
  /// 它是**当前频道**的会话状态，切频道必须清掉（A6-2）。
  String? _runtimeActiveTurnId;

  /// 停止按钮允许带上的 turn id 只能来自当前频道的 mirror 状态，绝不能用
  /// 上面那份可能在切频道后残留的缓存。快照刚翻成 idle 时 turn_id 仍在，
  /// 同一回合的停止仍能兜底；跨频道的旧 id 一律不出门。
  String? get currentChannelRuntimeTurnId {
    final state = sessionState?.value;
    if (state == null || state.sessionKey.isEmpty) return null;
    final turnId = state.turnId.trim();
    return turnId.isEmpty ? null : turnId;
  }

  /// 测试里核对切频道后缓存确实被清空。
  @visibleForTesting
  String? get debugRuntimeActiveTurnId => _runtimeActiveTurnId;

  /// 测试 seam：直接核对队列改动四级路由解析，不用真的发控制帧。
  @visibleForTesting
  Future<String?> debugQueueHostPeerId(String channelId) =>
      _queueHostPeerId(channelId);

  /// 测试 seam：设置当前 Agent 的配对主机 peerId（第三级路由）。
  @visibleForTesting
  set debugAgentSourcePeerId(String? value) => _agentSourcePeerId = value;

  /// 测试 seam：替换群回合的网络发送，纯逻辑用例不用起本地库 / 主机连接就能
  /// 验证「排队回合不推进 groupTurnGate、首帧才激活」。
  @visibleForTesting
  Future<void> Function(
    void Function() onHostQueued,
    void Function(String agentId, String agentName) onAgentStart,
  )? debugGroupSendOverride;

  /// 测试 seam：替换 DM 发送的网络往返（其余控制器逻辑 / 回调照常跑）。
  /// 用来验证排队期零气泡、队列满拒收、编辑正文缓存，不依赖真实主机连接。
  @visibleForTesting
  Future<Message?> Function({
    required void Function() onHostQueued,
    required void Function(String chunk) onStreamChunk,
  })? debugDmSendOverride;

  /// 测试 seam：在 [debugGroupSendOverride] 里触发 `onAllDone`（done 独占回合）。
  @visibleForTesting
  void Function()? debugGroupAllDoneForTest;

  /// 测试 seam：跳过发送后的整页 DB 重载（只跑控制器发送路径）。
  @visibleForTesting
  bool debugSkipReloadsForTest = false;

  /// 每次非流式内容通知自增：列表整表替换、交互卡/metadata 原地更新都算。
  /// 流程横幅与聊天导航共享快照用它做显式失效；逐字 chunk 不动它。
  int messageMetadataRevision = 0;
  Object? _lastNotifiedMessagesList;
  List<int> _lastNotifiedMessageSignatures = const <int>[];

  /// 主机的 running→idle 跃迁是气泡输出态的主导清理路径。
  /// 断线期间 `agent_done` 丢帧时，重连补拉的 `session.state` 也能收口；
  /// App 自己的计时器/静默猜测一律不参与。
  void _onSessionRuntimeChanged() {
    if (_eventController.isClosed ||
        !getIt.isRegistered<SessionRuntimeMirror>()) {
      return;
    }
    final mirror = getIt<SessionRuntimeMirror>();
    final changedKey = mirror.lastChangedKey;
    // 用与 sessionState 相同的解析逻辑（含裸 channel_id / session_id 后缀
    // 兜底），避免「面板能收敛、running→idle 清理却因 key 拼法不同永不执行」。
    final state = sessionState?.value;
    if (state == null) return;
    if (changedKey != null &&
        changedKey != state.sessionKey &&
        changedKey != sessionRuntimeKey) {
      return;
    }
    // ChatQueuePanel 仍读 c.messageQueue（现在是 mirror 的投影）：状态一变
    // 就让外层重算结构快照，否则面板不会重建。快照门控会挡掉没变化的刷新。
    _notify();
    if (state.isRunning) {
      if (state.turnId.isNotEmpty) _runtimeActiveTurnId = state.turnId;
      return;
    }
    if (_runtimeActiveTurnId == null) return;
    _runtimeActiveTurnId = null;
    if (!streaming.isActive && !isProcessing) return;
    acpCancellationToken = null;
    streaming.clear();
    isProcessing = false;
    _notify();
    // 落库内容仍由主机 `agent_done` 的 onTaskFinished 刷新；这里只收状态，
    // 不并发发起第二次 reload，避免两次整表刷新互相顶掉。
  }

  /// 群编排代际守卫：stop 后旧编排的 abort-summarize 会跑完（设计上不带
  /// 取消令牌），其 finally/流式回调不得再触碰新轮共享状态。
  final GroupTurnGate groupTurnGate = GroupTurnGate();

  // ---- Agent health state ----
  bool isAgentOnline = false;
  bool isCheckingHealth = true;
  Timer? _healthCheckTimer;

  /// 健康检查实际查询的 agent。构造时已知 [agentId] 就用它；只带 channelId
  /// 进来时，等频道解析出成员后再填上。
  String? _statusAgentId;

  /// 当前 agent 若来自配对设备（peer agent），记录其来源 peerId。其在线状态跟随
  /// 该设备的 P2P 连接状态，而非普通的健康轮询；为 null 表示非 peer agent。
  String? _agentSourcePeerId;

  /// Whether the current DM agent is a peer-shared agent (protocol=peer).
  /// Used to hide features that only apply to local/ACP agents (e.g. session
  /// system-prompt overrides, which peer relay does not forward).
  bool get isPeerAgent => _agentSourcePeerId != null;

  /// 当前 DM 是主机惜宝（`pouch_dm_turn`），不是 Peer ACP。
  /// 行 id 本身就是惜宝时不必等 agent 行加载；metadata 里的 `is_she`
  /// 在 [refreshAgentStatus] / 加载频道时写入。
  bool _relaysHostSheTurn = false;

  /// peer 连接状态变化订阅，用于让 peer agent 的在线状态实时跟随设备上/下线。
  StreamSubscription<PeerConnectionEvent>? _peerConnSub;

  /// 孤儿审批（无活动 sendChat turn 的 agent_approval_req，如 hub 重启后
  /// 重放的待决审批）订阅，让卡片仍能渲染在当前会话里。
  StreamSubscription<Map<String, dynamic>>? _orphanApprovalSub;

  /// 孤儿表单（无活动 turn 可挂 onForm 的 agent_form_req，如手机重连后 hub
  /// 补发的 AskUserQuestion）订阅，同上。
  StreamSubscription<Map<String, dynamic>>? _orphanFormSub;

  /// 主机放弃等待的卡片（超时按默认继续 / 回合被停止）订阅：把还画成「等你点」
  /// 的那张卡收起可点态。
  StreamSubscription<({String approvalId, String reason})>?
      _interactionClosedSub;

  /// 提问转入回合外等待（`agent_form_deferred`）订阅：卡片留着，仍可作答。
  StreamSubscription<({String approvalId, String requestId, bool reopened})>?
      _formDeferredSub;

  /// H9-4 / H9-9：主机没接住 deferred 卡片答案，卡片保留。把主机给的
  /// 文案直接提示出来，别让用户以为已经答成功了。
  StreamSubscription<({String requestId, String code, String message})>?
      _deferredCardErrorSub;

  /// 主机明确拒收卡片答案（`agent_card_resp_ack(ok=false)`）订阅：把乐观
  /// 写入的选择撤回，卡片恢复可答。
  StreamSubscription<({String approvalId, String reason})>? _cardRejectedSub;

  // ---- Reply state ----
  Message? replyingToMessage;

  /// 引用回复时选中的部分文字（可选）；为空表示引用整条消息。
  String? replyQuoteText;
  String? highlightedMessageId;

  // ---- Channel / lifecycle ----
  String? currentChannelId;
  final ChatLifecycleCoordinator lifecycle = ChatLifecycleCoordinator();

  /// Subscription to service-side DB writes for the current channel (system
  /// messages, member failure notices) so they surface in the chat
  /// immediately instead of waiting for the next full reconcile.
  StreamSubscription<List<Message>>? _channelUpdateSub;
  StreamSubscription<AgentTaskCompletion>? _agentTaskCompletionSub;
  VoidCallback? _typingListener;

  bool get isAppActive => lifecycle.isAppActive;

  // ---- History request tracking ----
  int historySentCount = 40;
  String? lastUserQuestion;
  Map<String, dynamic>? pendingHistoryRequest;

  // ---- Mutable agent info ----
  String? agentName;
  String? agentAvatar;

  // ---- Group mode state ----
  bool isGroupMode = false;
  Channel? groupChannel;
  List<RemoteAgent> groupAgents = [];

  /// agentId → 储物袋工作区 URI，供消息内相对路径链接打开。
  Map<String, List<String>> workspaceUrisByAgentId = const {};

  List<String> get defaultWorkspaceUris {
    final id = agentId;
    if (id == null) return const [];
    return workspaceUrisByAgentId[id] ?? const [];
  }

  Future<void> _refreshWorkspaceUris() async {
    final agents = <RemoteAgent>[...groupAgents];
    if (agentId != null && !agents.any((a) => a.id == agentId)) {
      final agent = await localDatabaseService.getRemoteAgentById(agentId!);
      if (agent != null) agents.add(agent);
    }
    // 各 agent 之间互不依赖，串行会把每个 agent 的往返时间累加（5 人群
    // 就是 5 倍的 store 读）。
    final ids = <String>[for (final agent in agents) agent.id];
    final collected = await Future.wait(
      agents.map(collectAgentWorkspaceUris),
      eagerError: false,
    );
    workspaceUrisByAgentId = <String, List<String>>{
      for (var i = 0; i < ids.length; i++) ids[i]: collected[i],
    };
  }

  Set<String> respondingAgentNames = {};
  bool mentionOnlyMode = false;
  String? groupAdminAgentId;
  Set<String> groupStreamingMessageIds = {};

  /// Shared across send / reattach / reconcile so mid-turn DB folds keep
  /// applying chunks (and CLI approval can find the live host).
  final groupTurn = ChatGroupStreamingTracker();
  Map<String, GroupInteractionRequestEvent> pendingGroupInteractions = {};

  /// When viewing a DM that was auto-created for a group member, these point
  /// at the linked group session. Input is disabled; UI offers a jump to group.
  String? sourceGroupChannelId;
  String? sourceGroupName;

  bool get isViewingGroupBoundMemberSession =>
      sourceGroupChannelId != null && sourceGroupChannelId!.isNotEmpty;

  /// When viewing a DM that was auto-created for She's chat/dispatch relay,
  /// this points at the linked She↔user session. Input is disabled; UI offers
  /// a jump to the She conversation.
  String? sourceSheChannelId;

  bool get isViewingSheBoundSession =>
      sourceSheChannelId != null && sourceSheChannelId!.isNotEmpty;

  // ---- DM channel system prompt override ----
  /// Custom system prompt set by the user for the current DM channel.
  /// When non-null, overrides the agent's default system prompt.
  String? dmSystemPrompt;

  // ---- Frame coalescing ----
  bool _pendingStreamingRebuild = false;

  /// 同一帧里如果既有 chunk 又有 [_notify]，列表也要重建一次。
  bool _pendingListRefresh = false;

  /// dispose 后置位：已排队的 postFrame 内容通知不能再触碰已 dispose 的
  /// contentListenable（scheduleStreamingRebuild 在帧回调里检查）。
  bool _contentListenableDisposed = false;

  /// Group / headless CLI approvals reuse the last-active chat's card handler.
  late final CliApprovalHandler _cliApprovalHandler;

  Future<void> loadMessages();

  /// Prefetch older history when the user scrolls up. Returns how many
  /// messages were prepended (0 if none / busy / exhausted).
  Future<int> loadOlderMessages();
  Future<void> _refreshHasMoreOlderMessages();

  _ChatControllerBase({
    required this.agentId,
    this.initialAgentName,
    this.initialAgentAvatar,
    this.initialChannelId,
    this.embedded = false,
    this.onClose,
    this.onSwitchChannel,
    required this.getUserId,
    required this.getUserName,
  }) {
    agentName = initialAgentName;
    agentAvatar = initialAgentAvatar;

    final databaseService = LocalDatabaseService();
    localDatabaseService = databaseService;
    chatService = ChatService();
    attachmentService = AttachmentService(databaseService);
    attachmentCoordinator = ChatAttachmentCoordinator(attachmentService);
    searchService = MessageSearchService(databaseService);
    interactiveResponseHandler = InteractiveResponseHandler(this);
    streaming.onClear = _onStreamingSessionCleared;
    _cliApprovalHandler = requestCliApproval;
    // 归属频道此时还没解析出来（loadMessages 才定），那里会重新登记。
    CliApprovalCoordinator.instance.register(
      _cliApprovalHandler,
      channelId: currentChannelId,
    );
    // 气泡输出态跟随主机会话状态：running→idle 才收起，App 不再自己判终态。
    if (getIt.isRegistered<SessionRuntimeMirror>()) {
      _sessionRuntimeListener = _onSessionRuntimeChanged;
      getIt<SessionRuntimeMirror>()
          .changes
          .addListener(_sessionRuntimeListener!);
    }
  }

  /// 流式回合结束：若期间有 DB 写入通知被推迟，补一次 reconcile（把
  /// dispatch 状态卡、服务侧注入的消息等同步进 UI）。
  void _onStreamingSessionCleared() {
    if (!_dmReconcileAfterStreaming) return;
    _dmReconcileAfterStreaming = false;
    _dmReconcileFallbackTimer?.cancel();
    unawaited(reloadMessagesFromDB());
  }

  /// 为 [_dmReconcileAfterStreaming] 安排兜底：回合终态事件丢失导致
  /// streaming.clear() 永不执行时，被 defer 的 reload 会永久挂起（UI 一直
  /// 停在「等待回复中」，重进才恢复）。30s 后：任务已不在（僵尸会话）→
  /// 清掉占位补做 reload；任务仍存活 → 轮询 DB，本回合回复已落库则强制
  /// reconcile 渲染，未落库则保留占位等下一轮（回合结束仍由终态事件清理）。
  /// 当前 DM 会话是否仍有正在进行中的活回合（涵盖 ActiveTask、PouchTurnRelay
  /// 主机惜宝回合，以及当前控制器正在执行的 processMessage）。
  ///
  /// 这个谓词还用于僵尸占位清理 / 全量刷新推迟：必须是「本机确实在等回复」
  /// 的强判定。断线挂起或终态丢失的 agent_chat 请求不能算进来，否则
  /// _scheduleDmReconcileFallback 会永远认为有活任务、UI 一直卡「正在输入」。
  bool _hasLiveDmTurn(String channelId) =>
      isProcessing ||
      chatService.getActiveTask(channelId) != null ||
      PouchTurnRelay.instance.isWatchingChannel(channelId);

  /// 仅用于「流式占位能否保留」的宽松判定：主机自发回合之外，还要认
  /// PeerAgentClientService 的 agent_chat 在途回合。与 [_hasLiveDmTurn]
  /// 分开，避免把后者的僵尸清理语义一起放宽。
  bool _hasStreamingTurnInFlight(String channelId) =>
      _hasLiveDmTurn(channelId) ||
      PeerAgentClientService.instance.hasInFlightTurnForChannel(channelId);

  void _scheduleDmReconcileFallback() {
    if (_dmReconcileFallbackTimer?.isActive ?? false) return;
    _dmReconcileFallbackTimer = Timer(const Duration(seconds: 30), () {
      _dmReconcileFallbackTimer = null;
      if (!_dmReconcileAfterStreaming) return;
      final cid = currentChannelId;
      if (cid != null && _hasLiveDmTurn(cid)) {
        unawaited(_forceDmReconcileWithLiveTask(cid));
        return;
      }
      if (streaming.isActive) {
        // 僵尸占位：clear 触发 onClear → 补做被 defer 的 reload。
        streaming.clear();
      } else {
        _dmReconcileAfterStreaming = false;
        unawaited(reloadMessagesFromDB());
      }
    });
  }

  /// 活回合兜底：DB 已出现本回合的回复行（flush 旁路落库、终态事件丢失）
  /// → 强制 reconcile，回复立即渲染（占位折叠进 flush 行，chunk 继续应用）。
  /// 回复未落库 → 回合仍在进行，保留占位，恢复 defer 标志等下一轮兜底。
  Future<void> _forceDmReconcileWithLiveTask(String cid) async {
    final dbMessages = await chatService.loadChannelMessages(
      cid,
      limit: ChatMessageWindow.initialLimit,
    );
    if (streaming.isActive &&
        !ChatMessageReconciler.dbHasTurnReply(
          dbMessages: dbMessages,
          turnBeganAtMs: streaming.beganAtMs,
        )) {
      _dmReconcileAfterStreaming = true;
      _scheduleDmReconcileFallback();
      if (currentChannelId == cid) {
        final fresh = ChatMessageReconciler.rowsToSurfaceDuringLiveTurn(
          current: messages,
          dbMessages: dbMessages,
          turnBeganAtMs: streaming.beganAtMs,
        );
        if (fresh.isNotEmpty) {
          messages.addAll(fresh);
          for (final row in fresh) {
            messageIdMap[row.id] = row;
          }
          sortMessagesByTime(messages);
          _notify();
        }
      }
      return;
    }
    _dmReconcileAfterStreaming = false;
    await reloadMessagesFromDB();
  }

  /// Initialize the controller. Call this after constructing.
  Future<void> init() async {
    // 在线状态是本地库里已有的字段（会话列表据此显示「在线」）。
    // 不能等 loadMessages：那里会先拉信箱，标题会空转「连接中...」。
    if (agentId != null) {
      _statusAgentId = agentId;
      unawaited(refreshAgentStatus());
    }
    await loadMessages();
    _healthCheckTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      refreshAgentStatus();
    });
    // peer agent 的在线状态需实时跟随来源设备上/下线，不能只靠 10s 轮询。
    // 主动丢弃半开连接后的瞬态重建（stale: true）不把标题栏闪成离线再闪回在线。
    _peerConnSub = PeerConnectionManager.instance.events.listen((event) {
      if (_agentSourcePeerId != null && event.peerId == _agentSourcePeerId) {
        if (event.type == PeerConnectionEventType.disconnected &&
            event.data is Map &&
            event.data['stale'] == true) {
          return;
        }
        refreshAgentStatus();
      }
    });
    _installOrphanCardListeners();
  }

  /// 只装孤儿卡监听，不跑 [init] 的加载链路。
  ///
  /// 纯逻辑测试（没有本地库）要验证「卡属于哪个会话」的路由时用这个；
  /// 生产路径始终经 [init] 调用同一个 [_installOrphanCardListeners]。
  @visibleForTesting
  void installOrphanCardListenersForTest() => _installOrphanCardListeners();

  void _installOrphanCardListeners() {
    // 孤儿审批（hub 重启后重放、或 agent_done 抢先完成 turn 的审批）没有
    // 活动 turn 的回调可挂，经这里渲染成普通卡片；点击走 submitApproval
    // 只需 approval_id，bridge 侧有 deferred relay 兜底。
    //
    // 群聊必须按 groupAgents 匹配 peer 成员——Controller.agentId 不是 peer
    // 成员 id，若仍按 DM 过滤，审核卡会静默丢失，peer 一直卡在待审。
    _orphanApprovalSub =
        PeerAgentClientService.instance.orphanApprovalEvents.listen((event) {
      final peerId = event['peer_id'] as String?;
      final remoteId = event['remote_agent_id'] as String?;
      if (peerId == null || remoteId == null) return;

      // 卡的归属由发起回合的会话决定：不是本频道的卡不碰 messages
      // （全局提醒已由 PeerAgentClientService 登记）。
      if (!_claimsOrphanCard(event)) return;

      if (isGroupMode) {
        final member = matchGroupPeerAgent(
          groupAgents: groupAgents,
          peerId: peerId,
          remoteAgentId: remoteId,
        );
        if (member == null) return;
        _handleGroupOrphanPeerApproval(
          agentId: member.id,
          agentName: member.name,
          actionData: event,
        );
        return;
      }

      if (!isPeerAgentRowId(agentId, peerId, remoteId)) return;
      _handleStreamingActionConfirmation(
        _orphanApprovalCardData(event),
      );
    });
    // 孤儿表单：hub 在手机重连后补发的 AskUserQuestion，但本地已经没有活动
    // turn 能挂 onForm 了。和上面的孤儿审批同一条路由（群聊按 groupAgents
    // 匹配成员，DM 按行 id 过滤——两种行 id 形态都要认，否则存量
    // `peeragent_<peer>_<remote>` 行上的卡片会静默丢失，主机的
    // elicitation 一直等下去。
    _orphanFormSub =
        PeerAgentClientService.instance.orphanFormEvents.listen((event) {
      final peerId = event['peer_id'] as String?;
      final remoteId = event['remote_agent_id'] as String?;
      if (peerId == null || remoteId == null) return;

      if (!_claimsOrphanCard(event)) return;

      if (isGroupMode) {
        final member = matchGroupPeerAgent(
          groupAgents: groupAgents,
          peerId: peerId,
          remoteAgentId: remoteId,
        );
        if (member == null) return;
        _handleGroupOrphanPeerForm(
          agentId: member.id,
          agentName: member.name,
          formData: event,
        );
        return;
      }

      if (!isPeerAgentRowId(agentId, peerId, remoteId)) return;
      _handleStreamingForm(event);
    });
    // 卡片的等待有上限（主机侧 SHEPAW_ACP_APPROVAL_SECS，默认 30 分钟）。到点
    // 主机不再等人、自己按默认往下跑，并告诉你这张卡作废了。收到就要收起可点
    // 态，否则屏幕上一直留着一张点下去只会报「已失效」的卡。
    _interactionClosedSub = PeerAgentClientService
        .instance.interactionClosedEvents
        .listen(_handleInteractionClosed);
    // 提问在回合内等超时：这一轮结束，卡片留着等用户以后回答。
    // 把内存里的卡标成 deferred，别让随后的 turn_ended 收掉它。
    _formDeferredSub =
        PeerAgentClientService.instance.formDeferredEvents.listen(
      _handleFormDeferred,
    );
    // 主机保留卡片、答案没接住：把原因提示出来（卡片由 formDeferred 事件
    // 退回可答态），不能让 UI 停留在「已提交」。
    _deferredCardErrorSub =
        PeerAgentClientService.instance.deferredCardErrors.listen((event) {
      final message = event.message.trim().isEmpty
          ? '卡片回答未被主机接住（${event.code}），请稍后重试'
          : event.message;
      _emit(ShowErrorSnackBarEvent(message));
    });
    // 主机拒收（跨会话 / 已失效）：撤回刚才乐观写进去的选择，别让错误
    // 会话一直显示「已提交」。hub 卡走的是发送即落库，没有 ack waiter。
    _cardRejectedSub =
        PeerAgentClientService.instance.cardRejectedEvents.listen((event) {
      _rollbackRejectedCardAnswer(event.approvalId, event.reason);
    });
    // 广播流只发一次：卡片在聊天页没打开时到达就丢了。这里把缓存里的补上。
    unawaited(_drainPendingOrphanCards());
  }

  /// 主机拒收了这份答案：撤回乐观写入的选择，让卡片恢复可答。
  ///
  /// 提交路径（`_answerHubInteraction` 之后）会立刻写 `selected_action_id`
  /// / `selected` / `submitted_values` 并落库，主机却可能因为「卡属于另一个
  /// 会话」而拒收。只认带 `hub_interaction` 的行（表单 / 审批 / 单选 / 多选
  /// 四类 hub 卡），按 id 反查，patch 回写而不是整份覆盖。
  void _rollbackRejectedCardAnswer(String cardId, String reason) {
    if (_cardValidityDisposed || cardId.isEmpty) return;
    var rolledBack = false;
    for (var i = 0; i < messages.length; i++) {
      final meta = messages[i].metadata;
      if (meta == null) continue;
      final hub = meta['hub_interaction'];
      if (hub is! Map || hub['interaction_id']?.toString() != cardId) continue;
      // 只撤「刚被乐观写成已答」的卡：认 selected_* / submitted_values，
      // 不认 closed（那是作废态，本来就不该恢复成可答）。
      var optimisticallyAnswered = false;
      for (final key in const [
        'action_confirmation',
        'single_select',
        'multi_select',
        'form',
      ]) {
        final card = meta[key];
        if (card is! Map) continue;
        if (card['selected_action_id'] != null ||
            card['selected'] != null ||
            card['submitted_values'] != null) {
          optimisticallyAnswered = true;
          break;
        }
      }
      if (!optimisticallyAnswered) continue;
      final patch = <String, dynamic>{};
      for (final key in const [
        'action_confirmation',
        'single_select',
        'multi_select',
        'form',
      ]) {
        final card = meta[key];
        if (card is! Map) continue;
        final restored = Map<String, dynamic>.from(card)
          ..remove('selected_action_id')
          ..remove('selected_action_label')
          ..remove('selected')
          ..remove('selected_option_id')
          ..remove('selected_option_ids')
          ..remove('selected_option_label')
          ..remove('submitted_values')
          ..remove('selected_at');
        patch[key] = restored;
      }
      if (patch.isEmpty) continue;
      final next = Map<String, dynamic>.from(meta)..addAll(patch);
      final updated = ChatStreamingText.withMergedMetadata(messages[i], next);
      messages[i] = updated;
      messageIdMap[updated.id] = updated;
      localDatabaseService.mergeMessageMetadata(updated.id, patch).ignore();
      rolledBack = true;
      _notify();
    }
    // 没有卡片被回滚时（例如回执属于表单 / 审批卡的 submitForm 路径，那边
    // 已经自己抛异常了）不要重复弹提示。
    if (!rolledBack) return;
    final text = reason == 'session_mismatch'
        ? '这张卡片属于另一个会话，请回到发起它的会话再回答'
        : reason == 'expired' || reason == 'answered_elsewhere'
            ? '这张卡片已失效'
            : '卡片回答未被主机接住（$reason）';
    _emit(ShowErrorSnackBarEvent(text));
  }

  /// 孤儿 / 补投审批事件转成卡片数据：路由字段不写进卡片本体，但归属
  /// （会话 + 主机）要留在消息顶层，否则 submitApproval 和有效性轮询都
  /// 拿不到 channel_id，主机那边只能跳过会话校验。
  Map<String, dynamic> _orphanApprovalCardData(Map<String, dynamic> event) {
    final data = Map<String, dynamic>.from(event)
      ..remove('peer_id')
      ..remove('remote_agent_id')
      ..remove('channel_id');
    final channel = event['channel_id']?.toString().trim() ?? '';
    final peer = event['peer_id']?.toString().trim() ?? '';
    if (channel.isNotEmpty) data['card_channel_id'] = channel;
    if (peer.isNotEmpty) data['card_peer_id'] = peer;
    return data;
  }

  /// 这张孤儿卡是否属于当前打开的会话。
  ///
  /// 帧里的 `channel_id` 是主机收到的 `session_id`，与
  /// [hostSessionIdForChannel] 是同一口径。归属别的会话的卡一律不认领 ——
  /// 它已经由 `PeerAgentClientService` 登记到全局提醒，不能塞进当前会话。
  /// 没有归属的卡同样不认领：服务层已经把它落到该 agent 的一条固定单聊并
  /// 登记了横幅，由用户从横幅跳过去作答。
  bool _claimsOrphanCard(Map<String, dynamic> event) {
    final channel = currentChannelId;
    if (channel == null || channel.isEmpty) return false;
    final frameChannel = (event['channel_id'] as String?)?.trim() ?? '';
    if (frameChannel.isEmpty) {
      // 旧实现在这里让「任何打开的单聊」认领无归属卡。单会话时碰巧对，
      // 多会话并发时同一张 B 会话的卡会被灌进所有打开的 DM（A 会话里也能
      // 点提交），这正是串 session 的来源。宁可少一张实时卡，也不能挂错会话。
      return false;
    }
    return orphanCardBelongsToHostSession(
      frameChannel,
      hostSessionIdForChannel(channel),
    );
  }

  /// 补投聊天页打开前就到达的孤儿审批 / 表单。
  Future<void> _drainPendingOrphanCards() async {
    final service = PeerAgentClientService.instance;
    final channel = currentChannelId;
    if (channel == null || channel.isEmpty) return;
    final hostChannelId = hostSessionIdForChannel(channel);

    if (isGroupMode) {
      for (final member in groupAgents) {
        final peerId = member.sourcePeerId;
        final remoteId = member.remoteAgentId;
        if (peerId == null || remoteId == null) continue;
        for (final event in service.pendingOrphanApprovalsFor(
          peerId: peerId,
          remoteAgentId: remoteId,
          hostChannelId: hostChannelId,
        )) {
          _handleGroupOrphanPeerApproval(
            agentId: member.id,
            agentName: member.name,
            actionData: event,
          );
        }
        for (final event in service.pendingOrphanFormsFor(
          peerId: peerId,
          remoteAgentId: remoteId,
          hostChannelId: hostChannelId,
        )) {
          _handleGroupOrphanPeerForm(
            agentId: member.id,
            agentName: member.name,
            formData: event,
          );
        }
      }
      return;
    }

    final id = agentId;
    if (id == null) return;
    final agent = await localDatabaseService.getRemoteAgentById(id);
    final peerId = agent?.sourcePeerId;
    final remoteId = agent?.remoteAgentId;
    if (peerId == null || remoteId == null) return;
    for (final event in service.pendingOrphanApprovalsFor(
      peerId: peerId,
      remoteAgentId: remoteId,
      hostChannelId: hostChannelId,
    )) {
      _handleStreamingActionConfirmation(
        _orphanApprovalCardData(event),
      );
    }
    for (final event in service.pendingOrphanFormsFor(
      peerId: peerId,
      remoteAgentId: remoteId,
      hostChannelId: hostChannelId,
    )) {
      _handleStreamingForm(event);
    }
    _replayOpenInteractions(
      service,
      peerId: peerId,
      remoteAgentId: remoteId,
      hostChannelId: hostChannelId,
    );
  }

  /// 回合内收到、还没收场的提问 / 审批：聊天页离开再回来、切会话再切回时，
  /// 它们的回调属于已销毁的控制器，消息行又可能还没落库或被重新加载盖掉。
  /// 载入完历史后（[replayOpenInteractionsAfterLoad]）把屏幕上缺的补回来。
  ///
  /// 已经在屏幕上的不动：表单按 id 去重，审批按 confirmation_id 去重。
  void _replayOpenInteractions(
    PeerAgentClientService service, {
    required String peerId,
    required String remoteAgentId,
    required String hostChannelId,
  }) {
    final openForms = service.pendingOpenFormsFor(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      hostChannelId: hostChannelId,
    );
    final openApprovals = service.pendingOpenApprovalsFor(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      hostChannelId: hostChannelId,
    );
    if (openForms.isEmpty && openApprovals.isEmpty) return;
    for (final event in openForms) {
      final formId = event['form_id']?.toString() ?? '';
      if (formId.isEmpty) continue;
      final shown = messageIdMap[PeerApprovalPayload.formCardMessageId(formId)];
      if (shown != null) continue;
      LoggerService().warning(
        'replay open form missing from list: formId=$formId '
        'channel=$currentChannelId',
        tag: 'PeerApproval',
      );
      _handleStreamingForm(event);
    }
    for (final event in openApprovals) {
      final id = event['confirmation_id']?.toString() ?? '';
      if (id.isEmpty) continue;
      final shown = messages.any((m) {
        final card = m.metadata?['action_confirmation'];
        return card is Map && card['confirmation_id'] == id;
      });
      if (shown) continue;
      LoggerService().warning(
        'replay open approval missing from list: confirmationId=$id '
        'channel=$currentChannelId',
        tag: 'PeerApproval',
      );
      _handleStreamingActionConfirmation(
        _orphanApprovalCardData(event),
      );
    }
  }

  /// 历史载入完之后再补一次。构造时那次发生在载入之前，补回的卡会被随后的
  /// 整表安装盖掉。
  Future<void> replayOpenInteractionsAfterLoad() => _drainPendingOrphanCards();

  // ---- 卡片有效性轮询 ----------------------------------------------------
  //
  // 打开会话时对还没收场的交互卡立刻查一次主机；还有效的每 15 秒复查一次。
  // 离开会话（切频道 / dispose）就 cancel，绝不在后台替别的会话轮询。

  Timer? _cardValidityTimer;
  bool _cardValidityInFlight = false;
  bool _cardValidityDisposed = false;

  /// 切频道 / dispose 会让在途的状态回包作废。频道 id 切走又切回时字符串
  /// 相等，不能只靠 currentChannelId 判断。
  int _cardValidityGeneration = 0;
  DateTime? _lastCardValidityCheck;
  String? _lastCardValidityChannel;

  void startCardValidityWatch() {
    if (_cardValidityDisposed) return;
    // 定时器跟着「打开的会话」走。loadMessages 在一轮对话里会被反复调用，
    // 每次重建就会把 15 秒倒计时清零：活跃回合里轮询永远不触发，跨端作答的
    // 卡要一直等到会话安静才收场。
    if (_cardValidityTimer?.isActive != true) {
      _cardValidityTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        unawaited(checkCardValidity());
      });
    }
    // loadMessages 在一轮对话里会被多次调用（发消息、回合终态…），别每次
    // 都立刻重查一遍；但切到新会话必须马上查。
    final channel = currentChannelId ?? '';
    final now = DateTime.now();
    final last = _lastCardValidityCheck;
    if (_lastCardValidityChannel != channel ||
        last == null ||
        now.difference(last) >= const Duration(seconds: 2)) {
      unawaited(checkCardValidity());
    }
  }

  void stopCardValidityWatch() {
    _cardValidityTimer?.cancel();
    _cardValidityTimer = null;
    // 旧会话在途的查询不能挡住新会话立刻查一次，也不能在回来后改写新
    // 会话的 messages。代际 + 清在途标志一起做。
    _cardValidityGeneration++;
    _cardValidityInFlight = false;
    _lastCardValidityCheck = null;
    _lastCardValidityChannel = null;
  }

  /// 单测用：当前是否还在为这个会话轮询卡片。
  @visibleForTesting
  bool get cardValidityPolling => _cardValidityTimer?.isActive ?? false;

  /// 单测用：定时器实例本身，用来断言重复 start 不会重建。
  @visibleForTesting
  Timer? get cardValidityTimerForTest => _cardValidityTimer;

  /// hub 卡的载荷同时挂在 `metadata[kind]` 上（form / 单选 / 多选 /
  /// action_confirmation）。用户点过之后 `selected_action_id` /
  /// `submitted_values` / `closed` 会写在这里，不能只看 `closed`。
  bool _hubCardAlreadyAnswered(Map<dynamic, dynamic> meta, Map hub) {
    final kind = hub['interaction_type']?.toString() ?? '';
    for (final key in <String>[
      kind,
      'form',
      'action_confirmation',
      'single_select',
      'multi_select',
    ]) {
      if (key.isEmpty) continue;
      final card = meta[key];
      if (card is! Map) continue;
      if (card['submitted_values'] != null ||
          card['selected_action_id'] != null ||
          card['selected'] != null ||
          card['closed'] != null) {
        return true;
      }
    }
    return false;
  }

  /// 收集本会话里「主机那边确实有等待位」的卡，按所属主机分组问一次状态。
  ///
  /// 本地工具卡（She / 群编排用 `form`、`action_confirmation` 画的卡）也带
  /// `form_id` / `confirmation_id`，但主机压根没有它们的等待位，一律会回
  /// `gone`。把它们送进对账等于打开页面几秒就把本地卡删掉，所以只认明确
  /// 带主机标识的卡：`hub_interaction`、带 `peer_form` 的表单卡、以及带
  /// `card_channel_id` 的 peer 审批卡。
  @visibleForTesting
  Future<void> checkCardValidity() async {
    if (_cardValidityInFlight || _cardValidityDisposed) return;
    final channel = currentChannelId;
    if (channel == null || channel.isEmpty) return;
    final generation = _cardValidityGeneration;
    final hostChannel = hostSessionIdForChannel(channel);
    final cardIdsByPeer = <String, Set<String>>{};
    final interactionIdsByPeer = <String, Set<String>>{};
    final byId = <String, List<String>>{};

    void add(
      String owner,
      String id,
      String messageId, {
      required bool interaction,
    }) {
      if (id.isEmpty) return;
      final target = interaction
          ? interactionIdsByPeer.putIfAbsent(owner, () => <String>{})
          : cardIdsByPeer.putIfAbsent(owner, () => <String>{});
      target.add(id);
      byId.putIfAbsent(id, () => <String>[]).add(messageId);
    }

    for (final message in messages) {
      final meta = message.metadata;
      if (meta == null) continue;
      // 别的会话残留的卡不参与本次对账：主机按 channel 排除后只会回 gone，
      // 删掉的可能是 B 会话里唯一一份落库副本。
      final cardChannel = meta['card_channel_id']?.toString().trim() ?? '';
      if (cardChannel.isNotEmpty && cardChannel != hostChannel) continue;
      // `card_peer_id` / `card_channel_id` 是主机审批卡的专属标记：本地
      // She / 群编排 / CLI 卡不会写。无归属（flow: / default）的主机卡
      // 只有 card_peer_id，同样要参与对账，否则被跨端答掉后屏幕上会
      // 留一张点下去只报失效的死卡。
      final cardPeer = meta['card_peer_id']?.toString().trim() ?? '';
      // hub 卡同时带 `hub_interaction` 和 `metadata[kind]`（form / 单选等）。
      // 它只在 PhoneState 的 interaction_id 等待位里，当成 approval_id 查会
      // 被主机回「gone」而误删，所以命中后不再收其它卡。
      final hub = meta['hub_interaction'];
      if (hub is Map) {
        final id = hub['interaction_id']?.toString() ?? '';
        // 本机已经答过的 hub 卡不能再进对账：主机回 answered_here，
        // _markCardAnswered 会把用户的选择覆写成 expired，账本过期后还会
        // 把整行删掉。已答/已收场的卡一律跳过。
        if (id.isNotEmpty && !_hubCardAlreadyAnswered(meta, hub)) {
          add(hub['host_peer_id']?.toString().trim() ?? '', id, message.id,
              interaction: true);
        }
        continue;
      }
      final form = meta['form'];
      if (form is Map &&
          form['submitted_values'] == null &&
          form['closed'] == null) {
        final peer = form['peer_form'];
        // `peer_form` 是主机表单卡的标识（`isStandaloneFormCard` 同款）。
        // 本地表单卡只有 form_id，绝不能拿去问主机。
        if (peer is Map) {
          final id = peer['approval_id']?.toString() ?? '';
          add(peer['peer_id']?.toString().trim() ?? '', id, message.id,
              interaction: false);
        }
      }
      final approval = meta['action_confirmation'];
      if (approval is Map &&
          approval['confirmation_context'] == 'peer' &&
          approval['selected_action_id'] == null &&
          approval['closed'] == null &&
          (cardChannel.isNotEmpty || cardPeer.isNotEmpty)) {
        final id = approval['confirmation_id']?.toString() ?? '';
        add(cardPeer, id, message.id, interaction: false);
      }
    }
    final allPeers = <String>{
      ...cardIdsByPeer.keys,
      ...interactionIdsByPeer.keys,
    }..remove('');
    if (allPeers.isEmpty &&
        cardIdsByPeer[''] == null &&
        interactionIdsByPeer[''] == null) {
      // 这一刻没有卡：保持定时器（会话期间还会有新卡到达），但不发请求。
      return;
    }

    // 没带归属的卡（旧行 / 无归属孤儿卡）走本会话 agent 的主机。只有一台
    // 已连接主机时才敢用 connectedPeerIds 兜底：多台时乱挑一台会把别的主机
    // 的活卡全部回成 gone 删掉。
    var defaultPeer = '';
    if (cardIdsByPeer[''] != null || interactionIdsByPeer[''] != null) {
      try {
        final agent =
            await localDatabaseService.getRemoteAgentById(agentId ?? '');
        defaultPeer = agent?.sourcePeerId?.trim() ?? '';
      } catch (_) {}
      if (defaultPeer.isEmpty) {
        try {
          final ids = PeerConnectionManager.instance.connectedPeerIds;
          if (ids.length == 1) defaultPeer = ids.first;
        } catch (_) {}
      }
    }
    if (_cardValidityDisposed ||
        generation != _cardValidityGeneration ||
        currentChannelId != channel) {
      return;
    }

    final peers = allPeers.toList();
    if ((cardIdsByPeer[''] != null || interactionIdsByPeer[''] != null) &&
        defaultPeer.isNotEmpty &&
        !peers.contains(defaultPeer)) {
      peers.add(defaultPeer);
    }
    if (peers.isEmpty) return;

    _lastCardValidityChannel = channel;
    _lastCardValidityCheck = DateTime.now();
    _cardValidityInFlight = true;
    try {
      final entries = <CardStatusEntry>[];
      for (final peerId in peers) {
        final cardIds = <String>{
          ...?cardIdsByPeer[peerId],
          if (peerId == defaultPeer) ...?cardIdsByPeer[''],
        }.toList();
        final interactionIds = <String>{
          ...?interactionIdsByPeer[peerId],
          if (peerId == defaultPeer) ...?interactionIdsByPeer[''],
        }.toList();
        if (cardIds.isEmpty && interactionIds.isEmpty) continue;
        final batch = await PeerAgentClientService.instance.checkCardStatus(
          peerId: peerId,
          channelId: hostChannel,
          cardIds: cardIds,
          interactionIds: interactionIds,
        );
        if (_cardValidityDisposed ||
            generation != _cardValidityGeneration ||
            currentChannelId != channel) {
          return;
        }
        entries.addAll(batch);
      }
      if (entries.isEmpty) return;
      await _applyCardStatus(
        entries,
        byId,
        stillCurrent: () =>
            !_cardValidityDisposed &&
            generation == _cardValidityGeneration &&
            currentChannelId == channel,
      );
    } catch (_) {
      // 查询失败一律不动卡片，等下一轮。
    } finally {
      if (generation == _cardValidityGeneration) {
        _cardValidityInFlight = false;
      }
    }
  }

  Future<void> _applyCardStatus(
    List<CardStatusEntry> entries,
    Map<String, List<String>> byId, {
    required bool Function() stillCurrent,
  }) async {
    final removed = <String>{};
    var answeredElsewhere = 0;
    for (final entry in entries) {
      if (!stillCurrent()) return;
      if (entry.isAlive) continue;
      final messageIds = byId[entry.id];
      if (messageIds == null || messageIds.isEmpty) continue;
      PendingApprovalHub.instance.resolveByConfirmationId(entry.id);
      if (entry.isGone) {
        removed.addAll(messageIds);
      } else {
        final reason =
            entry.isAnsweredElsewhere ? 'answered_elsewhere' : 'answered_here';
        for (final id in messageIds) {
          await _markCardAnswered(id, reason, stillCurrent: stillCurrent);
          if (!stillCurrent()) return;
        }
        if (entry.isAnsweredElsewhere) answeredElsewhere++;
      }
    }
    if (!stillCurrent()) return;
    if (removed.isNotEmpty) {
      final ids = removed.toList();
      messages.removeWhere((m) => ids.contains(m.id));
      for (final id in ids) {
        messageIdMap.remove(id);
        try {
          await chatService.deleteMessage(id);
        } catch (_) {
          // 删库失败不影响本轮内存收敛，下轮 loadMessages 再对账。
        }
        // 每个 await 之后都可能已切频道 / dispose，不能继续动新会话的列表。
        if (!stillCurrent()) return;
      }
      _notify();
    }
    if (answeredElsewhere > 0) {
      _emit(ShowSnackBarEvent('这张问题卡片已在其他设备回答'));
    }
    // 定时器跟着会话走：卡片收完后仍保持 15 秒节奏，这样期间新到达的卡
    // 下一轮就会被检测；真正停止只在 switchChannel / dispose。
  }

  /// 保留卡片但收起可点态：写 closed 让 FormBubble / ActionConfirmationButtons
  /// 渲染「已作废：这个问题已在别处作答」。
  Future<void> _markCardAnswered(
    String messageId,
    String reason, {
    required bool Function() stillCurrent,
  }) async {
    if (!stillCurrent()) return;
    final idx = messages.indexWhere((m) => m.id == messageId);
    if (idx == -1) return;
    final meta = Map<String, dynamic>.from(messages[idx].metadata ?? {});
    final patch = <String, dynamic>{};
    for (final key in const [
      'form',
      'action_confirmation',
      'single_select',
      'multi_select',
    ]) {
      final card = meta[key];
      if (card is! Map) continue;
      final merged = Map<String, dynamic>.from(card);
      // 已答 / 已收场的卡不能改写：用户点过的裁决比轮询回来的
      // answered_here / answered_elsewhere 更可信。
      if (merged['submitted_values'] != null ||
          merged['closed'] != null ||
          merged['selected_action_id'] != null ||
          merged['selected'] != null) {
        continue;
      }
      if (key == 'action_confirmation') {
        merged['selected_action_id'] = 'expired';
        merged['selected_action_label'] = 'expired';
      }
      merged['closed'] = reason;
      meta[key] = merged;
      patch[key] = merged;
    }
    if (patch.isEmpty) return;
    final updated = ChatStreamingText.withMergedMetadata(messages[idx], meta);
    messages[idx] = updated;
    messageIdMap[messageId] = updated;
    _notify();
    try {
      // 只改这几张卡：整份回写会盖掉后台任务刚写进去的 card_channel_id /
      // 附件 / 撤回等字段，下一次 reload 卡片就没了归属。
      await localDatabaseService.mergeMessageMetadata(messageId, patch);
    } catch (_) {
      // 落库失败也要让当前页面先收起可点态。
    }
  }

  @override
  void dispose() {
    _cardValidityDisposed = true;
    stopCardValidityWatch();
    AppLifecycleService().setActiveChannel(null);
    if (currentChannelId != null) {
      final leaving = currentChannelId!;
      unawaited(chatService.flushInFlightDmPartial(channelId: leaving));
      unawaited(chatService.flushInFlightGroupPartials(channelId: leaving));
      chatService.detachTaskUI(leaving);
      chatService.detachGroupTaskUI(leaving);
    }
    // 注意：不要在这里清空 messageQueue —— 队列按频道存放在 ChatService 侧，
    // 必须跨页面存活，重进后由 loadMessages 恢复发送。
    _healthCheckTimer?.cancel();
    stopCardValidityWatch();
    _dmReconcileFallbackTimer?.cancel();
    _peerConnSub?.cancel();
    _orphanApprovalSub?.cancel();
    _orphanFormSub?.cancel();
    _interactionClosedSub?.cancel();
    _formDeferredSub?.cancel();
    _deferredCardErrorSub?.cancel();
    _cardRejectedSub?.cancel();
    if (_sessionRuntimeListener != null &&
        getIt.isRegistered<SessionRuntimeMirror>()) {
      getIt<SessionRuntimeMirror>()
          .changes
          .removeListener(_sessionRuntimeListener!);
    }
    _sessionRuntimeListener = null;
    _channelUpdateSub?.cancel();
    _agentTaskCompletionSub?.cancel();
    if (_typingListener != null) {
      chatService.typingChannelIds.removeListener(_typingListener!);
      _typingListener = null;
    }
    // 注意：不要在这里 close 频道的消息流控制器。_messageControllers 是按
    // 频道共享的 broadcast 流，可能还有其他页面（压栈的同频道 ChatScreen、
    // 桌面双栏替换中的新页面）正在监听；close 会让存活页面的订阅静默失效，
    // 服务侧写入的消息从此只能等下次全量加载才显示。
    CliApprovalCoordinator.instance.unregister(_cliApprovalHandler);
    _disposed = true;
    _eventController.close();
    _contentListenableDisposed = true;
    contentListenable.dispose();
    streamingListenable.dispose();
    olderMessagesLoading.dispose();
    // Keep hasMoreOlderMessagesNotifier alive: late async paging writes are
    // ignored by the _disposed guard, and disposing it would make those writes
    // throw in debug builds.
    super.dispose();
  }

  void _emit(ChatEvent event) {
    if (!_eventController.isClosed) {
      _eventController.add(event);
    }
  }

  /// Insert a CLI approval card and wait until the user taps it.
  ///
  /// [channelId] 是发起回合的会话。不是本频道时**不**插进当前列表 —— 卡片
  /// 落进归属频道 + 顶部提醒，用户跳回去再审。
  Future<bool> requestCliApproval(
    String toolName,
    Map<String, dynamic> flags,
    os_exec.RiskLevel risk, {
    required String? channelId,
    required String? agentId,
  });

  void _cancelCliApprovalsForCurrentChannel();

  void _expireStaleCliApprovalCards();

  /// Implemented by [_MessagingOps]: attach/replace an action-confirmation
  /// card on a host bubble. Called from the base's orphan-approval listener.
  void _handleStreamingActionConfirmation(Map<String, dynamic> actionData);

  /// Implemented by [_MessagingOps]: surface a peer orphan AskUserQuestion form
  /// onto a host bubble. Same shape as the `onForm` payload, so FormBubble and
  /// the submit path work unchanged.
  void _handleStreamingForm(Map<String, dynamic> formData);

  /// Implemented by [_InteractionOps]: 主机不再等这张卡了（超时按默认继续 /
  /// 回合被停止 / app 自己的回合结束兜底）—— 按 id 找到那张卡，收起可点态。
  void _handleInteractionClosed(({String approvalId, String reason}) event);

  /// Implemented by [_InteractionOps]: 回合内没等到回答，卡片转入 deferred。
  void _handleFormDeferred(
      ({String approvalId, String requestId, bool reopened}) event);

  /// Implemented by [_MessagingOps]: group-chat variant of
  /// [_handleStreamingForm] — the card belongs to a peer member of the group,
  /// not to `agentId`.
  void _handleGroupOrphanPeerForm({
    required String agentId,
    required String agentName,
    required Map<String, dynamic> formData,
  });

  /// Implemented by [_MessagingOps]: surface a peer orphan approval onto a
  /// group-chat host bubble (and PendingApprovalHub) when sendChat already
  /// finished before `agent_approval_req` arrived.
  void _handleGroupOrphanPeerApproval({
    required String agentId,
    required String agentName,
    required Map<String, dynamic> actionData,
  });

  bool _messageWindowChanged() {
    if (!identical(messages, _lastNotifiedMessagesList) ||
        messages.length != _lastNotifiedMessageSignatures.length) {
      return true;
    }
    final streamingIds = <String>{
      if (streamingMessageId != null) streamingMessageId!,
      ...groupStreamingMessageIds,
    };
    for (var i = 0; i < messages.length; i++) {
      // Streaming chunks replace Message objects without a content notification;
      // the minimap patches those ticks directly from streamingListenable.
      if (streamingIds.contains(messages[i].id)) continue;
      if (_messageWindowSignature(messages[i]) !=
          _lastNotifiedMessageSignatures[i]) {
        return true;
      }
    }
    return false;
  }

  void _captureMessageWindow() {
    _lastNotifiedMessagesList = messages;
    _lastNotifiedMessageSignatures = <int>[
      for (final message in messages) _messageWindowSignature(message),
    ];
  }

  void _notify() {
    if (_eventController.isClosed) return;
    // Only list/message/metadata changes invalidate the shared index; reply
    // state, typing status and other UI notifications must not force O(n)
    // ordering/grouping/preview rebuilds.
    if (_messageWindowChanged()) {
      _captureMessageWindow();
      messageMetadataRevision++;
    }
    notifyListeners();
    // 0d83ec7 之后消息列表子树只订阅 contentListenable，外层 setState 又被
    // OuterStructuralSnapshot 门控（结构字段不含消息内容/metadata）。
    // 任何走 _notify 的内容/metadata 变更（交互卡、reconcile、终态刷新等）
    // 在结构字段恰好不变时会导致列表不重绘——这里统一兜底投一次内容通知，
    // 让列表子树同步刷新。真流式 chunk 仍走 scheduleStreamingRebuild 单独
    // 合批，且不带 refreshList，只更新正在输出的气泡。
    scheduleStreamingRebuild(refreshList: true);
  }

  // ---- InteractiveStreamingContext implementation ----
  @override
  void notifyUI() => _notify();

  @override
  void emitScrollToBottom({bool force = false}) =>
      _emit(RequestScrollToBottomEvent(force: force));

  @override
  void emitError(String message) => _emit(ShowErrorSnackBarEvent(message));

  @override
  bool get isMounted => !_eventController.isClosed;

  /// Add a message to the local list and notify listeners. Used by the UI shell
  /// for voice messages and other locally-generated messages.
  void addLocalMessage(Message message) {
    messages.add(message);
    messageIdMap[message.id] = message;
    _notify();
  }

  /// Update the group channel and notify listeners.
  void updateGroupChannelInfo(Channel updated) {
    groupChannel = updated;
    _notify();
  }

  // ---------------------------------------------------------------------------
  // App lifecycle
  // ---------------------------------------------------------------------------

  void onAppLifecycleChanged(bool resumed) {
    if (!resumed) {
      lifecycle.onLifecycleChanged(false);
      unawaited(chatService.flushInFlightGroupPartials());
      return;
    }
    final shouldHandleResume = lifecycle.onLifecycleChanged(resumed);
    if (!shouldHandleResume) return;

    // Delay DB writes slightly — on iOS the SQLite file handle may still be
    // readonly for a brief moment after the app returns from background.
    Future.delayed(const Duration(milliseconds: 500), () {
      markMessagesAsReadIfAtBottom();
      handleResumeFromBackground();
    });
  }

  Future<void> handleResumeFromBackground() async {
    final bgMs = lifecycle.takeBackgroundedAtMs();
    if (bgMs == null || currentChannelId == null) return;

    final duration = ChatLifecycleCoordinator.backgroundDuration(bgMs);
    if (duration == null) return;

    try {
      await chatService.handleAppResumed(duration);
    } catch (e) {
      // Database may still be recovering from background on iOS.
      LoggerService()
          .error('handleAppResumed failed', tag: 'ChatController', error: e);
      return;
    }
    await Future.delayed(const Duration(milliseconds: 200));

    final interruptedInfo =
        chatService.getInterruptedTaskInfo(currentChannelId!);
    if (interruptedInfo != null) {
      chatService.clearInterruptedTaskInfo(currentChannelId!);

      streaming.clear();
      isProcessing = false;
      _notify();

      await reloadMessagesFromDB();

      _emit(ShowRetrySnackBarEvent(
        'chat_connectionInterrupted',
        'chat_connectionInterruptedRetry',
        interruptedInfo,
      ));
    }
  }

  Future<void> retryLastUserMessage(Map<String, String> interruptedInfo) async {
    if (currentChannelId == null) return;

    String? messageContent = interruptedInfo['content'];
    if (messageContent == null || messageContent.isEmpty) {
      final userMsgId = interruptedInfo['userMessageId'];
      if (userMsgId != null && userMsgId.isNotEmpty) {
        for (final msg in messages.reversed) {
          if (msg.id == userMsgId) {
            messageContent = msg.content;
            break;
          }
        }
        if (messageContent == null || messageContent.isEmpty) {
          final dbMessages = await chatService.loadChannelMessages(
            currentChannelId!,
            limit: ChatMessageWindow.maxCached,
          );
          for (final msg in dbMessages.reversed) {
            if (msg.id == userMsgId) {
              messageContent = msg.content;
              break;
            }
          }
        }
      }
    }

    if (messageContent != null && messageContent.isNotEmpty) {
      if (isGroupMode) {
        await processGroupMessage(messageContent);
      } else {
        await processMessage(messageContent);
      }
    }
  }

  // ---- Messaging hooks (implemented by [_MessagingOps]) ----
  void reattachToActiveTask();
  void reattachToGroupActiveTasks();
  void _syncGroupStreamingHostsFromActiveTasks();
  void _reattachPendingPlanApproval();
  void scheduleStreamingRebuild({bool refreshList = false});
  void _updateStreamingMetadata(Map<String, dynamic> metadata);
  Future<void> processMessage(String content,
      {String? replyToId,
      String? replyQuoteText,
      List<AttachmentData>? attachments,
      List<Message>? attachmentMessages,
      Object? instructionName,

      /// null = 按当前会话是否已有在途回合自动判断（见 ChatSendPlanner.deferTurnUi）。
      bool? deferredTurn});
  Future<void> processGroupMessage(String content,
      {String? replyToId,
      String? replyQuoteText,
      List<AttachmentData>? attachments,
      List<Message>? attachmentMessages,
      List<MentionEntry> mentions = const [],
      Object? instructionName,
      String? continueOrchestrationId,

      /// null = 按当前会话是否已有在途回合自动判断（见 ChatSendPlanner.deferTurnUi）。
      /// sendMessage 在上传附件前先算一次并透传，保证附件与正文的队列判定一致。
      bool? deferredTurn});
  String? _resolveGroupInteractionMessageId({
    required String agentId,
    required String agentName,
    required String interactionType,
    required Map<String, dynamic> data,
    String? preferredSid,
  });
  void _updateGroupStreamingMetadata(
      String streamingId, String key, Map<String, dynamic> data);

  /// 回合外回答了一张 deferred 提问：按普通发消息开新回合。
  ///
  /// [instructionName] 是气泡上展示的标题（正文是内部指令，不直接给用户看）。
  Future<void> sendDeferredFormFollowUp(
    String content, {
    Object? instructionName,
  });

  /// 整表换成数据库结果后，把会话储物袋里补上的图片放回去。
  /// [_LoadOps] 覆盖；基类没有那份缓存。返回 true 表示列表变了。
  bool _reapplyCachedSessionPouchImages() => false;

  int _dbWindowLimit() {
    final persisted = _withoutPouchSupplements(messages).length;
    if (persisted == 0) return ChatMessageWindow.initialLimit;
    return persisted.clamp(
      ChatMessageWindow.initialLimit,
      ChatMessageWindow.maxCached,
    );
  }

  List<Message> _withoutPouchSupplements(List<Message> source) {
    if (!source.any((m) => m.id.startsWith(pouchAttachmentMessagePrefix))) {
      return source;
    }
    return [
      for (final message in source)
        if (!message.id.startsWith(pouchAttachmentMessagePrefix)) message,
    ];
  }

  Future<void> reloadMessagesFromDB() async {
    if (currentChannelId == null) return;
    // 捕获入口频道：本调用可能来自延迟路径（onClear / 兜底 timer / 终态
    // 事件），原位切换频道后才完成时，旧频道结果不得写入。
    final channelIdAtStart = currentChannelId;
    final windowLimit = _dbWindowLimit();
    // 别的端发起的回合结束了：先摘掉镜像，否则下面的 defer 会把
    // 已经落盘的正式回复一直压住。
    if (mirrorsRemoteTurn && !_hubChannelStillLive(channelIdAtStart!)) {
      mirrorsRemoteTurn = false;
      isProcessing = false;
      if (streaming.messageId?.startsWith('hub-live-') == true) {
        streaming.clear();
      }
    }
    final mirrorLive = _hubChannelStillLive(channelIdAtStart!);
    // 流式占位只在本机库里。每次刷新都向主机要一页会把打字效果拖到回合结束。
    final dbMessages = mirrorLive
        ? await chatService.loadLocalChannelMessages(
            channelIdAtStart!,
            limit: windowLimit,
          )
        : await chatService.loadChannelMessages(
            channelIdAtStart!,
            limit: windowLimit,
          );
    // 频道代际守卫：本调用可能在原位切换频道（switchChannel）后才完成，
    // 旧频道查回的行不能再覆盖新频道的 messages。
    if (currentChannelId != channelIdAtStart) return;
    if (isGroupMode) {
      if (MessageUtils.sameDisplayWindow(
        _withoutPouchSupplements(messages),
        dbMessages,
      )) {
        await _refreshHasMoreOlderMessages();
        if (currentChannelId != channelIdAtStart) return;
        if (_reapplyCachedSessionPouchImages()) _notify();
        return;
      }
      messages.clear();
      messageIdMap.clear();
      for (final m in dbMessages) {
        messages.add(m);
        messageIdMap[m.id] = m;
      }
    } else {
      // 流式回合进行中：onStreamChunk 正直接驱动 UI，全量替换会顶掉
      // streaming 占位气泡（以及贴在上面的审批卡）。默认标记待办、回合
      // 结束补 reconcile；但 DB 已出现本回合的回复行（flush 旁路落库而
      // 终态事件丢失）时直接 merge——占位折叠进 flush 行、锚点改指，
      // 回复立即渲染，chunk 继续应用，不再干等终态事件。
      final hasLiveTask = _hasLiveDmTurn(currentChannelId!);
      // 回合一开始任务可能尚未登记（登记在发送流程内）——会话「新鲜」
      // 时按活跃处理，不能凭「没有 ActiveTask」把刚开始的回合当僵尸清掉。
      // 新鲜度以最后一次 chunk/进度帧为准：回合还在出字就永远算活跃，
      // 不会因为「距发送已超过 10s」（长上下文首 token 慢、慢查询拖长
      // reload）被误判僵尸并清掉流式会话。
      final turnFresh = streaming.activeWithin(const Duration(seconds: 10));
      final wasStreaming = streaming.isActive;
      // 镜像回合的正文就在本机 hub-live 行上，推迟整表替换会把打字卡住。
      final deferReload = !mirrorLive &&
          ChatStreamingSession.shouldDeferReload(
            streamingActive: streaming.isActive,
            hasLiveTask: hasLiveTask || turnFresh,
          );
      if (deferReload &&
          !ChatMessageReconciler.dbHasTurnReply(
            dbMessages: dbMessages,
            turnBeganAtMs: streaming.beganAtMs,
          )) {
        _dmReconcileAfterStreaming = true;
        // 兜底：回合终态事件丢失时 streaming.clear() 永不执行，被 defer 的
        // reload 会永久挂起（UI 卡「等待回复」，重进才恢复）。定时器轮询
        // DB：回复落库即强制 reconcile；回合正常结束仍由终态事件清理。
        _scheduleDmReconcileFallback();
        // 整表先不动，但主机刚接走的用户消息已经落库，要马上出现在气泡里。
        final fresh = ChatMessageReconciler.rowsToSurfaceDuringLiveTurn(
          current: messages,
          dbMessages: dbMessages,
          turnBeganAtMs: streaming.beganAtMs,
        );
        if (fresh.isNotEmpty) {
          messages.addAll(fresh);
          for (final row in fresh) {
            messageIdMap[row.id] = row;
          }
          sortMessagesByTime(messages);
          _reapplyCachedSessionPouchImages();
          _notify();
        }
        return;
      }
      if (streaming.isActive) {
        // 提前复位标志：onClear 不再重入 reload（本函数随后自行 merge）。
        _dmReconcileAfterStreaming = false;
        if (!hasLiveTask) {
          // 僵尸会话：无任务、占位已无宿主，直接清掉。
          streaming.clear();
        }
      }
      if (!wasStreaming &&
          MessageUtils.sameDisplayWindow(
            _withoutPouchSupplements(messages),
            dbMessages,
          )) {
        await _refreshHasMoreOlderMessages();
        if (currentChannelId != channelIdAtStart) return;
        if (_reapplyCachedSessionPouchImages()) _notify();
        return;
      }
      _mergeDmStreamingPlaceholders(dbMessages);
      rebuildMessageIdMap();
      // 活回合占位被 merge 折叠进 flush 行（id 改名）→ 改指锚点，后续
      // chunk 继续应用。
      if (streaming.isActive) {
        streaming.repointAnchor(messages);
      }
      _adoptHubLiveMirror();
      if (!_hasLiveDmTurn(currentChannelId!) && !mirrorsRemoteTurn) {
        isProcessing = false;
        acpCancellationToken = null;
      }
    }
    // 数据库里的新消息先上屏。更早记录是否到头只影响窗口外的图片，
    // 不该挡住这一帧。
    _reapplyCachedSessionPouchImages();
    _notify();
    // 消息已展示在当前打开的页面（如 She 频道里的 [Agent Reply] 注入、
    // 服务侧回合的最终回复）→ 同步标记已读，避免对话列表出现"看得见
    // 却消不掉"的未读角标。
    unawaited(markMessagesAsReadIfAtBottom());
    final hadMore = hasMoreOlderMessages;
    await _refreshHasMoreOlderMessages();
    if (currentChannelId != channelIdAtStart) return;
    if (hadMore != hasMoreOlderMessages && _reapplyCachedSessionPouchImages()) {
      _notify();
    }
  }

  bool _hubChannelStillLive(String channelId) {
    if (!getIt.isRegistered<HubEventClient>()) return false;
    return getIt<HubEventClient>().channelHasLiveTurn(channelId);
  }

  /// 把别的设备 / 主机发起的回合挂到本机流式气泡上：标题显示正在输入，正文随
  /// 占位行增长。本机自己发起的回合已经占着 streaming，这里不抢。
  ///
  /// 从抽屉重建 ChatScreen 时，HubEventClient 的内存 live 表可能还没有这个回合
  /// （进程刚起、或 chunk 帧是在别的页面期间到的），但 DB 里已经有带
  /// `status: streaming` 的 `hub-live-*` 行。仅凭 `channelHasLiveTurn` 就直接
  /// 返回会让这条会话整页空白，所以这里也认 DB 上的活占位。
  void _adoptHubLiveMirror() {
    if (isGroupMode) return;
    final channelId = currentChannelId;
    if (channelId == null) return;
    final mirrorLive = _hubChannelStillLive(channelId);
    Message? live;
    for (final message in messages) {
      if (!message.id.startsWith('hub-live-')) continue;
      if (message.metadata?['finalized'] == true) continue;
      live = message;
    }
    if (live == null) return;
    if (!ChatMessageReconciler.shouldAdoptHubLivePlaceholder(
      mirrorLive: mirrorLive,
      metadata: live.metadata,
    )) {
      return;
    }
    if (streaming.isActive &&
        !(streaming.messageId?.startsWith('hub-live-') ?? false)) {
      return;
    }
    if (streaming.messageId != live.id) {
      streaming.begin(live.id, fromId: live.from.id);
    }
    streaming.content = live.content;
    mirrorsRemoteTurn = true;
    isProcessing = true;
  }

  /// Hook implemented by the loading mixin to invalidate older-history paging
  /// state whenever the in-memory message window is replaced.
  void onMessageWindowReplaced() {}

  void rebuildMessageIdMap() {
    messageIdMap = {for (final m in messages) m.id: m};
    onMessageWindowReplaced();
  }

  /// Ensure [messageId] is present in the in-memory list, loading older history if needed.
  Future<bool> ensureMessageLoaded(String messageId) async {
    if (messages.any((m) => m.id == messageId)) return true;
    if (currentChannelId == null) return false;

    try {
      final loadedMessages = await chatService.loadChannelMessagesIncluding(
        currentChannelId!,
        messageId,
      );
      if (!loadedMessages.any((m) => m.id == messageId)) return false;
      if (isGroupMode) {
        messages = loadedMessages;
      } else {
        // 与 loadMessages 一致：保留在途流式占位，避免点击引用跳转后
        // 顶掉正在流式的气泡（applyContentTo 找不到目标会静默中断）。
        _mergeDmStreamingPlaceholders(loadedMessages);
      }
      rebuildMessageIdMap();
      streaming.repointAnchor(messages);
      unawaited(_refreshHasMoreOlderMessages());
      _notify();
      return true;
    } catch (e) {
      LoggerService().warning(
        'Failed to load message for scroll: $messageId',
        tag: 'ChatController',
        error: e,
      );
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Agent health
  // ---------------------------------------------------------------------------

  Future<void> refreshAgentStatus() async {
    final id = _statusAgentId ?? agentId;
    if (id == null) return;
    try {
      final agent = await localDatabaseService.getAgentById(id);
      if (agent == null) {
        _relaysHostSheTurn = false;
        _applyAgentOnline(false);
        return;
      }
      final bool nextOnline;
      final meta = agent.metadata;
      _relaysHostSheTurn = agent.isPeerAgent &&
          (SheService.isSheIdentity(agent.id, meta) ||
              SheService.isSheIdentity(meta?['remote_agent_id'] as String?));
      if (agent.isPeerAgent) {
        // peer agent 通过 P2P 隧道访问对端本地 agent，其可用性完全取决于来源
        // 配对设备是否在线，因此在线状态直接跟随该设备的连接状态。
        _agentSourcePeerId = agent.sourcePeerId;
        final peerId = agent.sourcePeerId;
        nextOnline = peerId != null &&
            PeerConnectionManager.instance.getPeerState(peerId) ==
                PeerConnectionState.connected;
      } else {
        _agentSourcePeerId = null;
        nextOnline = agent.status.isOnline;
      }
      _applyAgentOnline(nextOnline);
    } catch (_) {
      if (isCheckingHealth) {
        isCheckingHealth = false;
        _notify();
      }
    }
  }

  void _applyAgentOnline(bool nextOnline) {
    final changed = isAgentOnline != nextOnline || isCheckingHealth;
    isAgentOnline = nextOnline;
    isCheckingHealth = false;
    // 10s 轮询即使状态没变也会 _notify，整页 Markdown 重布局，滑动会突然变钝。
    if (changed) _notify();
  }

  // ---------------------------------------------------------------------------
  // DM system prompt
  // ---------------------------------------------------------------------------

  /// Save a custom system prompt for the current DM channel.
  /// Persists to the database and updates the in-memory value.
  Future<void> updateDmSystemPrompt(String? prompt) async {
    if (currentChannelId == null) return;
    final channel =
        await localDatabaseService.getChannelById(currentChannelId!);
    if (channel == null) return;
    final updated = channel.copyWith(
        systemPrompt: prompt?.isNotEmpty == true ? prompt : null);
    await localDatabaseService.updateChannel(updated);
    dmSystemPrompt = updated.systemPrompt;
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Read status
  // ---------------------------------------------------------------------------

  bool isUserScrolledUp = false;
  int unreadMessageCount = 0;

  Future<void> markMessagesAsReadIfAtBottom() async {
    if (currentChannelId == null) return;
    if (!isAppActive) return;
    if (isUserScrolledUp) return;
    try {
      await localDatabaseService.markChannelMessagesAsRead(currentChannelId!);
    } catch (e) {
      // On iOS, SQLite can be temporarily readonly after returning from
      // background. Swallow the error — messages will be marked read on the
      // next successful attempt.
      LoggerService().error('markMessagesAsRead failed (db may be recovering)',
          tag: 'ChatController', error: e);
    }
  }

  // ---------------------------------------------------------------------------
  // Reply
  // ---------------------------------------------------------------------------

  void startReply(Message message, {String? selectedText}) {
    // 储物袋补出来的气泡没有主机消息 id，引用出去会指到一条不存在的记录。
    if (message.id.startsWith(pouchAttachmentMessagePrefix)) return;
    replyingToMessage = message;
    replyQuoteText = selectedText;
    _notify();
  }

  void cancelReply() {
    replyingToMessage = null;
    replyQuoteText = null;
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------------

  Future<void> searchMessages(String query) async {
    if (query.trim().isEmpty) {
      searchQuery = '';
      isSearching = false;
      _notify();
      await loadMessages();
      return;
    }

    isSearching = true;
    searchQuery = query;
    _notify();

    try {
      final results = await searchService.searchMessages(
        query: query,
        channelId: currentChannelId,
      );

      messages = results.map((r) => r.message).toList();
      rebuildMessageIdMap();
      // Search results are a non-contiguous window; older pagination must not
      // prepend unrelated transcript rows into it.
      hasMoreOlderMessages = false;
      isSearching = false;
      _notify();
    } catch (e) {
      isSearching = false;
      _notify();
      _emit(ShowErrorSnackBarEvent('chat_searchError:$e'));
    }
  }

  // ---- 待发送队列逐条管理（主机是唯一 writer） ----

  bool _queueHas(String id) => messageQueue.any((item) => item.id == id);

  /// 0ms 乐观条是本机合成的 `opt_` id，主机没有这个 request_id。任何
  /// 删除 / 编辑 / 撤回 / 重排名义上都还没落地，必须等主机权威快照自动收口。
  bool _isOptimisticQueueId(String id) =>
      id.startsWith('opt_') || optimisticQueueIds.contains(id);

  bool _rejectOptimisticQueueOp(String id) {
    if (!_isOptimisticQueueId(id)) return false;
    _emit(ShowSnackBarEvent('chat_queueStillSubmitting'));
    return true;
  }

  SessionRuntimeMirror? get _queueMirror =>
      getIt.isRegistered<SessionRuntimeMirror>()
          ? getIt<SessionRuntimeMirror>()
          : null;

  /// 队列操作一律挂在主机权威 session_key 上；冷启动没有快照时退回本地解析。
  String? get _queueSessionKey {
    final authoritative = sessionState?.value.sessionKey;
    if (authoritative != null && authoritative.isNotEmpty) {
      return authoritative;
    }
    return sessionRuntimeKey;
  }

  /// 发帧前挂上「在途变更护盾」：ACK 到达前的旧 session.state 不会把刚删掉
  /// / 刚编辑的条目顶回界面。失败或超时由 [_sendQueueChange] 精准回滚。
  String? _registerQueueMutation({
    required QueueMutationKind kind,
    List<String> targetIds = const <String>[],
    Map<String, dynamic>? payload,
  }) {
    final mirror = _queueMirror;
    final key = _queueSessionKey;
    if (mirror == null || key == null || key.isEmpty) return null;
    return mirror.registerQueueMutation(
      sessionKey: key,
      kind: kind,
      targetIds: targetIds,
      payload: payload,
    );
  }

  void _settleQueueMutation(
    String? opId, {
    required bool success,
    Map<String, dynamic>? snapshot,
  }) {
    if (opId == null || opId.isEmpty) return;
    _queueMirror?.settleQueueMutation(
      opId,
      success: success,
      snapshot: snapshot,
    );
  }

  /// 从镜像（含挂起变更护盾的投影）里取本回合**仍在队列中时**的最新正文。
  ///
  /// 主机出队会先把 item 弹出再广播 `session.state(running, queue=[])`，
  /// 激活那一刻才查必然查不到；这份查询只供发送期的监听缓存使用。
  String? latestQueuedContentFor(
    String userMessageId, {
    String? sessionKey,
    String? channelId,
  }) {
    final bare = bareMessageId(userMessageId);
    String? fromState(SessionState? state) => state == null
        ? null
        : DmSendTurnPlanner.latestQueuedContent(
            queue: state.queue,
            userMessageId: userMessageId,
            bareId: bare,
          );
    // 精确 session_key 与当前打开哪个频道无关：切页 / 别的设备编辑都不漏。
    if (sessionKey != null && sessionKey.isNotEmpty) {
      final exact = fromState(_queueMirror?.peek(sessionKey)?.value);
      if (exact != null) return exact;
    }
    if (channelId != null && currentChannelId != channelId) return null;
    return fromState(sessionState?.value);
  }

  /// 发送期订阅镜像变化，把编辑后的正文缓存下来；返回取消订阅的闭包。
  /// 监听严格属于这一回合，调用方必须在 finally 里执行它。
  VoidCallback? watchQueuedTurnContent({
    required String userMessageId,
    required String sessionKey,
    required String channelId,
    required void Function(String content) onContent,
  }) {
    final mirror = _queueMirror;
    if (mirror == null) return null;
    void capture() {
      final latest = latestQueuedContentFor(
        userMessageId,
        sessionKey: sessionKey,
        channelId: channelId,
      );
      if (latest != null && latest.isNotEmpty) onContent(latest);
    }

    mirror.changes.addListener(capture);
    capture();
    return () => mirror.changes.removeListener(capture);
  }

  /// 排队回合被主机提升为 running 时立刻接管 UI。
  ///
  /// `session_ack{started}` 只在「提交即开跑」时发；真正排过队的回合出队时
  /// 主机只广播 `session.state(state=running, turn_id=<request_id>)`，再发
  /// `message.created` / chunk。若这一轮恰好没有任何 chunk（缓存命中、
  /// 立即失败、空回复），只靠 `onStreamChunk` 激活就永远建不出用户气泡、
  /// 流式占位与 ActiveTask，停止按钮也整轮缺失。按 turn_id 认领 running
  /// 快照补上这条兜底路径，和首帧激活共用同一个幂等 `activateTurnUi()`。
  ///
  /// relay 的 `request_id` 是内部生成的 uuid，**不等于** `user_message_id`：
  /// 先在带排队项的快照里按 `user_message_id` 找到权威 `request_id` 缓存
  /// 下来，再用它认领 `turn_id`。必须等一份比发送时更新的 running 快照，
  /// 否则「上一轮 P 正在跑 + 本条刚入队」会被误认成自己开跑，提前建出气泡。
  /// 排队快照整个丢了时这里不激活，由发送成功路径的兜底 `activateTurnUi()`
  /// 与 durable `message.created` 补齐。
  VoidCallback? watchHostTurnStart({
    required String userMessageId,
    required String sessionKey,
    required void Function() onStarted,
  }) {
    final mirror = _queueMirror;
    if (mirror == null || sessionKey.isEmpty) return null;
    final bare = bareMessageId(userMessageId);
    if (bare.isEmpty) return null;
    final initialRevision = mirror.peek(sessionKey)?.value.revision ?? 0;
    var fired = false;
    String? hostRequestId;
    void capture() {
      if (fired) return;
      final state = mirror.peek(sessionKey)?.value;
      if (state == null) return;
      for (final item in state.queue) {
        if (item.optimistic || !queueIdentityKeys(item).contains(bare)) continue;
        hostRequestId = item.requestId;
      }
      if (!state.isRunning || state.revision <= initialRevision) return;
      if (hostRequestId == null) return;
      final turnId = bareMessageId(state.turnId);
      final wanted = bareMessageId(hostRequestId!);
      if (turnId.isEmpty || wanted.isEmpty || turnId != wanted) return;
      fired = true;
      onStarted();
    }

    mirror.changes.addListener(capture);
    capture();
    return () => mirror.changes.removeListener(capture);
  }

  static String _queueFailureKey(String op) {
    if (op == 'edit') return 'chat_queueEditFailed';
    if (op == 'move' || op == 'reorder') return 'chat_queueReorderFailed';
    return 'chat_queueDeleteFailed';
  }

  /// 编辑：乐观护盾 + 单通道 ACK，列表由随帧快照收敛。
  /// 同步版本给旧调用方 / 旧测试；面板用 [editQueuedMessageAsync] 等 ACK
  /// 决定 spinner 与内联失败提示。
  bool editQueuedMessage(String id, String newContent) {
    final content = newContent.trim();
    if (content.isEmpty || _rejectOptimisticQueueOp(id) || !_queueHas(id)) {
      return false;
    }
    unawaited(editQueuedMessageAsync(id, content));
    return true;
  }

  /// 等主机 `queue_ack`。编辑层用返回值决定关闭还是内联报错：
  /// 网络失败不另弹全局 Toast；`already_started` / `not_found` 关闭弹层，
  /// 由全局 Toast 说明这条已经不在队列里。
  Future<QueueEditResult> editQueuedMessageAsync(
    String id,
    String content,
  ) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty || _rejectOptimisticQueueOp(id) || !_queueHas(id)) {
      return QueueEditResult.failed;
    }
    final opId = _registerQueueMutation(
      kind: QueueMutationKind.edit,
      targetIds: <String>[id],
      payload: <String, dynamic>{'item_id': id, 'content': trimmed},
    );
    final outcome = await _sendQueueChange(
      op: 'edit',
      ids: <String>[id],
      itemId: id,
      content: trimmed,
      opId: opId,
      emitFailureToast: false,
    );
    if (outcome.changed) return QueueEditResult.applied;
    if (outcome.gone) return QueueEditResult.gone;
    // 主机对「正文没变」的编辑回 status=noop：内容已经是用户输入的那份，
    // 弹层应当按成功关闭，不能显示内联错误，也不能弹 Toast。
    if (outcome.accepted) return QueueEditResult.applied;
    return QueueEditResult.failed;
  }

  bool removeQueuedMessage(String id) {
    if (_rejectOptimisticQueueOp(id) || !_queueHas(id)) return false;
    unawaited(_commitQueueChange(
      op: 'remove',
      ids: <String>[id],
      itemId: id,
      kind: QueueMutationKind.remove,
    ));
    return true;
  }

  bool moveQueuedMessage(String id, int delta) {
    if (delta == 0 || _rejectOptimisticQueueOp(id) || !_queueHas(id)) {
      return false;
    }
    final currentIds = [for (final item in messageQueue) item.id];
    final from = currentIds.indexOf(id);
    final targetIndex = (from + delta).clamp(0, currentIds.length - 1).toInt();
    final opId = _registerQueueMutation(
      kind: QueueMutationKind.reorder,
      targetIds: <String>[id],
      // 护盾投影按 target_index 立即重排；上行帧仍用老主机的 move+delta。
      payload: <String, dynamic>{
        'item_id': id,
        'delta': delta,
        'target_index': targetIndex,
      },
    );
    _syncHostQueue(op: 'move', itemId: id, delta: delta, opId: opId);
    return true;
  }

  /// 面板拖拽 / 一键置顶：一次 `reorder(target_index)` 取代多次 ±1 往返。
  bool reorderQueuedMessage(String id, int targetIndex) {
    if (_rejectOptimisticQueueOp(id) || !_queueHas(id)) return false;
    final length = messageQueue.length;
    if (targetIndex < 0 || targetIndex >= length) return false;
    final opId = _registerQueueMutation(
      kind: QueueMutationKind.reorder,
      targetIds: <String>[id],
      payload: <String, dynamic>{
        'item_id': id,
        'target_index': targetIndex,
      },
    );
    _syncHostQueue(
      op: 'reorder',
      itemId: id,
      targetIndex: targetIndex,
      opId: opId,
    );
    return true;
  }

  /// 撤回至输入框：删掉这条排队消息，ACK 成功后把**完整正文**交回输入区。
  /// 同步版本保留给旧调用方；面板用 [withdrawQueuedMessageAsync] 做 ACK 门控。
  void withdrawQueuedMessage(String id) {
    if (_rejectOptimisticQueueOp(id)) return;
    unawaited(withdrawQueuedMessageAsync(id));
  }

  /// 只有 `status=ok && affectedIds.isNotEmpty` 才回填草稿：`already_started`
  /// / `not_found` / `noop` / 老主机 `queue_ok` 都带权威快照或表示主机收到了，
  /// 但条目根本没被这次操作删掉，把正文塞回输入框会诱导用户在回合已经开跑
  /// 后再发一遍。
  /// 附件也要一并回填：只用定向 `queue_ack.removed_attachments` 里 name +
  /// `pouch_uri` 成对的数据。主机 `previews()` 已不再发 `attachment_uris`，
  /// 而 `attachment_names` 与 URI 的下标本来就不保证对齐。
  Future<bool> withdrawQueuedMessageAsync(String id) async {
    if (_rejectOptimisticQueueOp(id) || !_queueHas(id)) return false;
    String? content;
    String? replyToId;
    String? replyQuote;
    for (final item in sessionState?.value.queue ?? const <QueuedItem>[]) {
      if (item.requestId != id) continue;
      // preview 只有前 80 字，回填必须用 content。
      content = item.content.isNotEmpty ? item.content : item.preview;
      replyToId = item.replyToId;
      replyQuote = item.replyQuote;
      break;
    }
    final opId = _registerQueueMutation(
      kind: QueueMutationKind.remove,
      targetIds: <String>[id],
    );
    final outcome = await _sendQueueChange(
      op: 'remove',
      ids: <String>[id],
      itemId: id,
      opId: opId,
    );
    final restoredAttachments = <AttachmentData>[];
    for (var i = 0; i < outcome.removedAttachments.length; i++) {
      final entry = outcome.removedAttachments[i];
      final uri = entry['pouch_uri'];
      if (uri is! String || !uri.startsWith('pouch://')) continue;
      final name = entry['file_name'];
      restoredAttachments.add(AttachmentData.fromJson(<String, dynamic>{
        'file_name': name is String && name.trim().isNotEmpty
            ? name
            : '附件 ${i + 1}',
        'mime_type': 'application/octet-stream',
        'size': 0,
        'type': 'file',
        // `_restorePendingAttachments` 优先用 pouch:// 引用重建，
        // 不需要把文件字节重新搬一遍。
        'extra': <String, dynamic>{'pouch_uri': uri},
      }));
    }
    // 纯附件排队条正文为空，也要靠附件把它放回输入框。
    final hasText = content != null && content.isNotEmpty;
    if (outcome.removed && (hasText || restoredAttachments.isNotEmpty)) {
      _restoreQueueToComposer(
        failedContent: content,
        failedAttachments: restoredAttachments,
        replyToId: replyToId,
        replyQuoteText: replyQuote,
      );
    }
    return outcome.removed;
  }

  void clearQueuedMessages() {
    final ids = [for (final item in messageQueue) item.id];
    if (ids.isEmpty) return;
    // 0ms 乐观条没有主机 request_id：只清主机真正认得的条目；全是乐观条
    // 时直接提示等提交完成，避免发一帧什么都删不掉的 clear。
    final actionable = <String>[
      for (final id in ids)
        if (!_isOptimisticQueueId(id)) id,
    ];
    if (actionable.isEmpty) {
      _emit(ShowSnackBarEvent('chat_queueStillSubmitting'));
      return;
    }
    unawaited(_commitQueueChange(
      op: 'clear',
      ids: actionable,
      kind: QueueMutationKind.clear,
    ));
  }

  /// 删掉或清空排队条：界面由护盾立刻收敛，主机回执后按快照定稿。
  Future<void> _commitQueueChange({
    required String op,
    required List<String> ids,
    String? itemId,
    QueueMutationKind? kind,
    Map<String, dynamic>? payload,
  }) async {
    final opId = _registerQueueMutation(
      kind: kind ??
          (op == 'clear' ? QueueMutationKind.clear : QueueMutationKind.remove),
      targetIds: ids,
      payload: payload,
    );
    final outcome = await _sendQueueChange(
      op: op,
      ids: ids,
      itemId: itemId,
      opId: opId,
    );
    if (!outcome.accepted) {
      LoggerService()
          .warning('host queue $op was not accepted', tag: 'HostQueue');
    }
  }

  /// 编辑 / 重排等不改变队列长度的操作：同样等 ACK，失败精准回滚 + Toast。
  void _syncHostQueue({
    required String op,
    String? itemId,
    String? content,
    int? delta,
    int? targetIndex,
    String? opId,
  }) {
    final channelId = currentChannelId;
    if (channelId == null || channelId.isEmpty) {
      _settleQueueMutation(opId, success: false);
      _emit(ShowErrorSnackBarEvent(_queueFailureKey(op)));
      return;
    }
    unawaited(() async {
      final outcome = await _sendQueueChange(
        op: op,
        ids: itemId == null ? const <String>[] : <String>[itemId],
        itemId: itemId,
        content: content,
        delta: delta,
        targetIndex: targetIndex,
        opId: opId,
      );
      if (!outcome.accepted) {
        LoggerService().warning('host queue $op failed', tag: 'HostQueue');
      }
    }());
  }

  /// 恢复票据最终没补回结果时，把原文交回输入框让用户决定要不要重发。
  /// 必须校验频道：toast 挂在全局 Overlay 上，用户切到别的会话后点「回填
  /// 原文」不能把 A 的提问塞进 B 的输入框，也不能提前消费 A 的失败态。
  void restoreRecoveryDraft(
    String content,
    String requestId,
    String channelId,
  ) {
    if (content.trim().isEmpty) return;
    final current = currentChannelId;
    if (channelId.isEmpty || current == null) return;
    // psess_<sid> 与 legacy <sid> 可能指向同一个主机会话，按主机会话口径
    // 比较，别因为 syncSessions 收敛过 channel id 就拒掉正确的回填。
    final remote = remoteSessionIdFromChannelId(channelId) ?? channelId;
    if (!localChannelBindsRemoteSession(current, remote)) return;
    _restoreQueueToComposer(failedContent: content);
    unawaited(
      PeerAgentClientService.instance.dismissRecoveryFailure(requestId),
    );
  }

  /// 把队列改动交到主机。**单通道**：删除 / 清空不再并发 `agent_cancel`
  /// （那是中断正在跑的回合用的），只发 `pouch_session_queue` 并真等 ACK。
  /// 精确 `session_key` 优先；随帧快照负责最终收敛，失败/超时按 opId 回滚护盾。
  /// 返回值区分「主机收到了」与「主机真的改动 / 删掉了」，调用方按需取用。
  Future<_QueueAckOutcome> _sendQueueChange({
    required String op,
    required List<String> ids,
    String? itemId,
    String? content,
    int? delta,
    int? targetIndex,
    String? opId,

    /// 编辑层自己有内联错误。网络失败时不要再弹一条一样的全局 Toast。
    bool emitFailureToast = true,
  }) async {
    const rejected = _QueueAckOutcome.rejected();
    final failureKey = _queueFailureKey(op);
    // 路由解析 / 发帧期间用户可能切频道：channel_id 与 session_key 都必须在
    // 同一个「操作发起时刻」快照，护盾 op 也是按这份 key 登记的。等到 await
    // 之后再读 getter 会把改动打到另一个会话上。
    final channelId = currentChannelId;
    final sessionKey = _queueSessionKey;
    void fail(String key) {
      _settleQueueMutation(opId, success: false);
      if (emitFailureToast) _emit(ShowErrorSnackBarEvent(key));
    }

    if (channelId == null || channelId.isEmpty) {
      fail(failureKey);
      return rejected;
    }
    // 兜底：0ms 乐观条的 id 是本机合成的，主机只会回 not_found。任何入口
    // 漏了面板的禁用也必须在这里截住，绝不发一帧「成功的空操作」。
    if ((itemId != null && _isOptimisticQueueId(itemId)) ||
        ids.any(_isOptimisticQueueId)) {
      _settleQueueMutation(opId, success: false);
      _emit(ShowSnackBarEvent('chat_queueStillSubmitting'));
      return rejected;
    }
    final peerId = await _queueHostPeerId(channelId);
    if (peerId == null) {
      // 路由解析不出来必须让用户看见失败，不能静默吞掉这次操作。
      LoggerService()
          .warning('host queue $op: no host route', tag: 'HostQueue');
      fail(failureKey);
      return rejected;
    }
    try {
      final ack = await PouchTurnRelay.instance.mutateQueue(
        hostPeerId: peerId,
        channelId: channelId,
        op: op,
        sessionKey: sessionKey,
        itemId: itemId,
        // reorder 的 item_ids 表示完整顺序，别把单条目标塞进去。
        itemIds: ids.isNotEmpty && op != 'reorder' ? ids : null,
        content: content,
        delta: delta,
        targetIndex: targetIndex,
      );
      if (!ack.accepted) {
        throw StateError(ack.message ?? 'queue $op rejected: ${ack.status}');
      }
      // 成功：先应用随帧权威快照再移除护盾，条目不会闪回复活。
      // 写盘失败但内存与广播已生效时主机回 status=ok + persist_warning，
      // 这里同样按成功收敛，只额外提示可能不会保留。
      _settleQueueMutation(opId, success: true, snapshot: ack.snapshot);
      // 只有主机明确说「删掉了这些 id」才解开本机等待。not_found /
      // already_started / noop 都表示条目不是被这次操作删掉的：护盾按快照
      // 收敛即可，绝不能把仍在跑 / 已开跑的回合当排队条释放掉。
      // 老主机 `queue_ok` 对任何已知 op 都回（包括空队列上的过期 remove），
      // 它不能算 removed（否则会凭空回填草稿），但必须停止本地等待，否则
      // 发送 Future 与恢复票据会挂到 25h watchdog；主机用 releaseLocalWaits
      // 把这两件事分开。
      if ((op == 'remove' || op == 'clear') && ack.releaseLocalWaits) {
        PeerAgentClientService.instance.releaseQueuedLocalWaits(
          <String>{...ids, ...ack.affectedIds}.toList(),
        );
      }
      if (ack.alreadyStarted || (op == 'edit' && ack.status == 'not_found')) {
        _emit(ShowSnackBarEvent('chat_queueAlreadyStarted'));
      } else if (ack.persistWarning != null) {
        _emit(ShowSnackBarEvent('chat_queuePersistWarning'));
      }
      return _QueueAckOutcome(
        accepted: true,
        changed: ack.changed,
        removed: ack.removed,
        removedAttachments: ack.removedAttachments,
        gone: ack.alreadyStarted || ack.status == 'not_found',
      );
    } catch (e) {
      LoggerService().warning('host queue $op failed: $e', tag: 'HostQueue');
      fail(failureKey);
      return rejected;
    }
  }

  /// 排队改动要打回持有这条会话的主机。
  ///
  /// 四级路由：状态里的来源 peer（最权威，覆盖多主机 / 跨设备 / 重启恢复）
  /// → 本机在途回合连接 → 当前 Agent 的配对主机 → 储物袋 Hub 兜底。
  Future<String?> _queueHostPeerId(String channelId) async {
    final fromState = sessionState?.value.hostPeerId;
    if (fromState != null && fromState.isNotEmpty) return fromState;
    final fromTurn =
        PeerAgentClientService.instance.peerIdForChannel(channelId);
    if (fromTurn != null && fromTurn.isNotEmpty) return fromTurn;
    final source = _agentSourcePeerId;
    if (source != null && source.isNotEmpty) return source;
    try {
      final route = await PouchTurnRelay.currentRoute();
      final id = route.hostPeerId;
      if (!route.runLocal && id != null && id.isNotEmpty) return id;
    } catch (e) {
      LoggerService().warning('queue route unavailable: $e', tag: 'HostQueue');
    }
    return null;
  }

  /// 撤回带回的引用：能在当前列表里找到原消息就挂回引用条。
  void _restoreReplyChip(String? replyToId, String? replyQuoteText) {
    final id = replyToId?.trim() ?? '';
    if (id.isEmpty) return;
    final bare = bareMessageId(id);
    for (final message in messages) {
      if (message.id == id || bareMessageId(message.id) == bare) {
        startReply(
          message,
          selectedText:
              replyQuoteText != null && replyQuoteText.isNotEmpty
                  ? replyQuoteText
                  : null,
        );
        return;
      }
    }
    final quote = replyQuoteText?.trim() ?? '';
    if (quote.isEmpty) return;
    startReply(
      Message(
        id: id,
        content: quote,
        timestampMs: 0,
        from: MessageFrom(id: '', type: 'user', name: ''),
        type: MessageType.text,
      ),
      selectedText: quote,
    );
  }

  /// 发送失败后把当前失败消息 + 待发送队列中的消息合并倒回输入框。
  ///
  /// 队列清空（消息不再留在面板），由 [RestoreQueueToComposerEvent] 通知 UI
  /// 填输入框并聚焦。多条以 `\n\n` 分隔保持发送顺序；附件按同样顺序收集，
  /// UI 侧依据 `pouch_uri` 重建待发送附件（storeRef 引用，不复制文件）。
  ///
  /// 页面已离开（controller 已销毁）时事件流已关闭、事件无法送达，队列却已
  /// 清空——改为把倒回文本写入频道草稿，重进时由 [ComposerDraftService] /
  /// 聊天页 `_restoreComposerDraft` 回填输入框，避免消息随超时丢失。
  void _restoreQueueToComposer({
    String? failedContent,
    List<AttachmentData>? failedAttachments,
    String? replyToId,
    String? replyQuoteText,
  }) {
    // 主机队列已受理的消息不能倒回，也不该因为一次发送失败就清空整个
    // 主机队列：只把本次失败的输入还原给用户。排队由 SessionRuntime
    // 自己出队，App 不再参与。
    final text = failedContent?.trim() ?? '';
    final attachments = failedAttachments ?? <AttachmentData>[];
    if (text.isEmpty && attachments.isEmpty) return;
    _restoreReplyChip(replyToId, replyQuoteText);
    if (!isMounted) {
      // 离开页面时只持久化文本；附件无法重建。
      _persistRestoreAsDraft(text);
      return;
    }
    _emit(RestoreQueueToComposerEvent(text, attachments: attachments));
    _notify();
  }

  /// 页面已离开时把倒回内容写入该频道草稿，供重进聊天后回填输入框。
  void _persistRestoreAsDraft(String content) {
    final key = ComposerDraftService.keyFor(
      channelId: currentChannelId,
      agentId: agentId,
    );
    if (key == null || key.isEmpty) return;
    getIt<ComposerDraftService>().setDraft(
      key,
      content,
      agentId: agentId,
      notify: true,
    );
  }

  List<String> parseMentionedAgentIds(String content) {
    return GroupMentionResolver.parseFromContent(
      content,
      [for (final a in groupAgents) (id: a.id, name: a.name)],
    );
  }

  // ---------------------------------------------------------------------------
  // Group message reconciliation
  // ---------------------------------------------------------------------------

  /// Merge in-memory DM `streaming_*` placeholders with DB messages.
  ///
  /// Unlike group chats (which use [reconcileGroupMessages]), DM historically
  /// did a hard replace in [loadMessages], which dropped the live streaming
  /// bubble whenever the final DB row was missing or still empty (e.g. peer
  /// cancel before answer text). Keep the placeholder when it still has
  /// visible content and no usable DB agent message exists yet.
  void _mergeDmStreamingPlaceholders(
    List<Message> dbMessages, {
    bool preserveInMemoryHistory = false,
  }) {
    final cid = currentChannelId;
    final shouldPreserve = preserveInMemoryHistory ||
        streaming.isActive ||
        (cid != null && _hasLiveDmTurn(cid));
    final existingPersisted = shouldPreserve
        ? [
            for (final m in messages)
              if (!m.id.startsWith(pouchAttachmentMessagePrefix) &&
                  !ChatMessageReconciler.isDmStreamingId(m.id) &&
                  !ChatMessageReconciler.isGroupTempId(m.id) &&
                  !m.id.startsWith('hub-live-') &&
                  !m.id.startsWith('hint_'))
                m,
          ]
        : const <Message>[];
    final combinedDb = existingPersisted.isEmpty
        ? dbMessages
        : mergeHostAndLocalMessages(dbMessages, existingPersisted);
    // 首 token 慢的回合不能只靠 15s 新鲜度：thinking / 工具阶段可能几十秒
    // 没有正文 chunk。cid 临时为空（切频道）时也不能立刻把空占位判死。
    final liveTurnActive = streaming.isActive &&
        (_hasStreamingTurnInFlight(cid ?? '') ||
            streaming.activeWithin(const Duration(seconds: 60)));
    final activeId = liveTurnActive ? streaming.messageId : null;
    messages = ChatMessageReconciler.mergeDmStreamingPlaceholders(
      current: messages,
      dbMessages: combinedDb,
      activeStreamingId: activeId,
      liveTurnActive: liveTurnActive,
    );
    onMessageWindowReplaced();
  }

  Future<void> reconcileGroupMessages() async {
    if (currentChannelId == null) return;
    // 捕获入口频道：原位切换频道后才完成的 reconcile 不得写入新频道
    // （与 reloadMessagesFromDB 的代际守卫同理）。
    final channelIdAtStart = currentChannelId;

    final windowLimit = _dbWindowLimit();
    final dbMessages = await chatService.loadChannelMessages(
      currentChannelId!,
      limit: windowLimit,
    );
    if (currentChannelId != channelIdAtStart) return;
    final result = ChatMessageReconciler.reconcileGroupMessages(
      current: messages,
      dbMessages: dbMessages,
      liveStreamingIds: {
        ...groupStreamingMessageIds,
      },
    );

    LoggerService().debug(
      'reconcileGroupMessages: temps=${messages.where((m) => ChatMessageReconciler.isGroupTempId(m.id)).length}, '
      'db=${dbMessages.length}, migrations=${result.pendingKeyMigrations.length}',
      tag: 'ChatController',
    );

    for (final entry in result.pendingKeyMigrations.entries) {
      if (pendingGroupInteractions.containsKey(entry.key)) {
        pendingGroupInteractions[entry.value] =
            pendingGroupInteractions.remove(entry.key)!;
      }
      // 流式占位被折叠进 DB 行后 id 已改名：同步改指停止按钮集合，
      // 否则该回合后续 chunk/停止操作都找不到目标气泡。
      if (groupStreamingMessageIds.contains(entry.key)) {
        groupStreamingMessageIds.remove(entry.key);
        groupStreamingMessageIds.add(entry.value);
      }
      groupTurn.repointId(entry.key, entry.value);
      // Persist interaction cards folded from temp hosts onto DB rows
      // (orphan peer approvals that raced past agent_done).
      Message? migrated;
      for (final m in result.messages) {
        if (m.id == entry.value) {
          migrated = m;
          break;
        }
      }
      final meta = migrated?.metadata;
      if (meta != null &&
          (meta['action_confirmation'] != null ||
              meta['plan_approval'] != null)) {
        localDatabaseService.updateMessageMetadata(entry.value, meta).ignore();
      }
    }

    messages = result.messages;
    rebuildMessageIdMap();
    _syncGroupStreamingHostsFromActiveTasks();
    unawaited(_refreshHasMoreOlderMessages());
    LoggerService().debug(
      'reconcileGroupMessages done: ${messages.length} messages',
      tag: 'ChatController',
    );
    _notify();
    unawaited(markMessagesAsReadIfAtBottom());
  }

  /// Subscribe to service-side DB writes for the current channel. Services
  /// (group executor, orchestration, workflow, dispatch/She relay) write
  /// user-visible messages directly to the DB and then call
  /// notifyChannelUpdate; without this listener those messages only appear
  /// after the next full reload (i.e. re-entering the chat). Reconcile is
  /// idempotent and preserves streaming placeholders, so it is safe to run
  /// mid-turn — for DM, [reloadMessagesFromDB] defers while a streaming
  /// session is active and re-runs when it ends.

  /// 群聊 reconcile 单飞守卫：一回合内每个成员消息写库都会触发一次通知，
  /// 全量 reconcile（300 行 decode）不能并发叠跑。执行中再来通知只置
  /// queued 标记，当前一轮结束后补跑一轮收敛最终状态。
  bool _groupReconcileRunning = false;
  bool _groupReconcileQueued = false;

  void _scheduleGroupReconcile() {
    if (_groupReconcileRunning) {
      _groupReconcileQueued = true;
      return;
    }
    _groupReconcileRunning = true;
    unawaited(() async {
      try {
        await reconcileGroupMessages();
      } finally {
        _groupReconcileRunning = false;
        if (_groupReconcileQueued) {
          _groupReconcileQueued = false;
          _scheduleGroupReconcile();
        }
      }
    }());
  }

  /// DM 全量重拉单飞守卫（与 [_scheduleGroupReconcile] 同理）：
  /// 一回合内 flush / 落库会多次通知，每次 reloadMessagesFromDB 都要重拉
  /// 最多 300 行并逐行 jsonDecode，不能并发叠跑；执行中只置 queued，
  /// 当前一轮结束后补跑一轮收敛最终状态。
  bool _dmReloadRunning = false;
  bool _dmReloadQueued = false;

  void _scheduleDmReload() {
    if (_dmReloadRunning) {
      _dmReloadQueued = true;
      return;
    }
    _dmReloadRunning = true;
    unawaited(() async {
      try {
        await reloadMessagesFromDB();
      } finally {
        _dmReloadRunning = false;
        if (_dmReloadQueued) {
          _dmReloadQueued = false;
          _scheduleDmReload();
        }
      }
    }());
  }

  void _subscribeChannelUpdates() {
    final cid = currentChannelId;
    if (cid == null) return;
    _channelUpdateSub?.cancel();
    _agentTaskCompletionSub?.cancel();
    _channelUpdateSub = chatService.getMessageStream(cid).listen((_) {
      if (isGroupMode) {
        _scheduleGroupReconcile();
      } else {
        _scheduleDmReload();
      }
    });
    _agentTaskCompletionSub =
        chatService.agentTaskCompletionStream.listen((event) {
      if (isGroupMode) return;
      if (event.channelId != cid) return;
      unawaited(_handleAgentTaskCompleted(event));
    });
    _subscribeTypingForReattach();
  }

  /// 1:1 回合终态（消息已落库）后的 UI 自愈：补做可能因竞态/detach 漏掉的刷新。
  Future<void> _handleAgentTaskCompleted(AgentTaskCompletion event) async {
    if (_eventController.isClosed) return;
    if (currentChannelId != event.channelId) return;

    _dmReconcileAfterStreaming = false;
    _dmReconcileFallbackTimer?.cancel();

    if (streaming.isActive && !_hasLiveDmTurn(event.channelId)) {
      streaming.clear();
    }

    await reloadMessagesFromDB();

    if (!_hasLiveDmTurn(event.channelId)) {
      isProcessing = false;
      acpCancellationToken = null;
      _notify();
    }
  }

  /// 服务侧发起的回合（DispatchService 唤起 She、peer 入站等）开始时，
  /// 打开的聊天页借此挂接流式输出；否则只能在回合结束后一次性看到
  /// 整段回复。用户自己发起的回合不经过这里（isProcessing / streaming
  /// 已占位，守卫会跳过）。
  void _subscribeTypingForReattach() {
    if (_typingListener != null) {
      chatService.typingChannelIds.removeListener(_typingListener!);
      _typingListener = null;
    }
    _typingListener = () {
      if (isGroupMode) return;
      final cid = currentChannelId;
      if (cid == null) return;
      if (!chatService.typingChannelIds.value.contains(cid)) return;
      // 已有 UI 回合在进行（自己发送或已挂接）→ 不重复挂接
      if (streaming.isActive || isProcessing) return;
      if (chatService.getActiveTask(cid) == null) return;
      reattachToActiveTask();
    };
    chatService.typingChannelIds.addListener(_typingListener!);
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  void addSystemHint(String text) {
    final hint = Message(
      id: 'hint_${DateTime.now().millisecondsSinceEpoch}',
      content: text,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
      from: MessageFrom(id: 'system', type: 'system', name: 'System'),
      type: MessageType.system,
    );
    messages.add(hint);
    messageIdMap[hint.id] = hint;
    _notify();
    _emit(RequestScrollToBottomEvent());
  }

  /// Update agent info (e.g. after editing in detail screen)
  void updateAgentInfo(String? name, String? avatar) {
    agentName = name;
    agentAvatar = avatar;
    _notify();
  }
}

/// 聊天页面控制器。
///
/// 在 [_ChatControllerBase] 的状态与核心逻辑之上，通过 mixin 组合会话管理
/// （[_SessionOps]）与群成员管理（[_GroupMemberOps]）两个职责模块。
class ChatController extends _ChatControllerBase
    with
        _LoadOps,
        _MessagingOps,
        _SessionOps,
        _GroupMemberOps,
        _InteractionOps {
  ChatController({
    required super.agentId,
    super.initialAgentName,
    super.initialAgentAvatar,
    super.initialChannelId,
    super.embedded,
    super.onClose,
    super.onSwitchChannel,
    required super.getUserId,
    required super.getUserName,
  });
}

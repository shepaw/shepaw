import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'package:uuid/uuid.dart';
import 'package:get_it/get_it.dart' show GetIt;
import '../models/message.dart';
import '../models/channel.dart';
import '../models/remote_agent.dart';
import '../models/acp_protocol.dart';
import '../models/attachment_data.dart';
import 'acp_interactive_connection.dart';
import 'local_database_service.dart';
import 'database/message_row_limits.dart';
import 'tool_result_database_service.dart';
import 'chat_message_notification.dart';
import 'chat_navigation_service.dart';
import 'notification_service.dart';
// Sub-service imports (refactored)
import 'task/task_models.dart';
import 'task/plan_approval_service.dart';
import 'group/group_dispatch_parser.dart';
import 'group/group_interaction_handler.dart';
import 'group/group_agent_executor.dart';
import 'remote_agent_service.dart';
import 'group/group_membership_perception.dart';
import 'group/group_event.dart';
import 'group/group_event_store.dart';
import 'group/group_event_perception.dart';
import 'group/group_background_interrupt.dart';
import '../storage/group_workspace_service.dart';
import 'messaging/agent_messaging_service.dart';
import 'peer_turn_settlement.dart';
import '../peer/hub_event_apply.dart' show liveTurnPlaceholderId;
import '../peer/services/session_runtime_mirror.dart'
    show HostIdleSignal, SessionRuntimeMirror;
import 'messaging/host_attachment_sync.dart';
import 'messaging/chat_history_content.dart';
import '../peer/services/peer_agent_client_service.dart';
import '../peer/pouch_turn_relay.dart';
import 'group/group_session_service.dart';
import 'group/group_member_session_service.dart';
import 'group/peer_approval_policy.dart';
import 'session/session_history_service.dart';
import 'session/fresh_local_channel_registry.dart';
import '../storage/artifact_service.dart';
import '../storage/context_bundle.dart';
import '../storage/scope_card.dart';
import 'hub_cli_execute.dart';
import '../storage/store_uri_reader.dart';
import 'app_lifecycle_service.dart';
import '../providers/notification_provider.dart';
import 'foreground_task_service.dart';
import 'logger_service.dart';
import 'task/acp_task_contract.dart';
import 'event/event_bus.dart';
import 'event/event_envelope.dart';
import 'event/event_perception_service.dart';
import 'event/event_type_definition.dart';
import '../clis/shepaw/chat/chat_agent_scope.dart';
import 'local_user_identity.dart';
import 'she_service.dart';
import 'noise_identity.dart';
import 'dispatch/she_relay_session_service.dart';
import 'cli_approval_coordinator.dart';
import '../storage/store_protocol.dart';

/// Result of a history supplement request, carrying both the agent's
/// re-answer message and how many history entries were actually sent.
class HistorySupplementResult {
  final Message message;
  final int actualSentCount;

  /// Non-null when the agent asked for even more history during this supplement.
  final Map<String, dynamic>? pendingHistoryRequest;
  const HistorySupplementResult({
    required this.message,
    required this.actualSentCount,
    this.pendingHistoryRequest,
  });
}

// ActiveTask, GroupActiveTask → see lib/services/task/task_models.dart
// PlanApprovalHandle → see lib/services/task/plan_approval_service.dart

/// 主机聊天日志和本机库按消息 id 合成一页。主机这一页是空的时，留下本机记录。
///
/// 同一回合会在两边各写一行、id 不同。内容、发送人相同且时间接近时只留本机那行。
List<Message> mergeHostAndLocalMessages(
  List<Message> local,
  List<Message> host,
) {
  if (host.isEmpty) return local;
  if (local.isEmpty) return host;
  final localById = {for (final message in local) message.id: message};
  final hostIds = host.map((message) => message.id).toSet();
  final echoedHostIds = <String>{
    for (final hostMessage in host)
      if (local.any(
        (item) =>
            item.id != hostMessage.id && _samePouchTurn(item, hostMessage),
      ))
        hostMessage.id,
  };
  final merged = <Message>[
    for (final message in local)
      if (!hostIds.contains(message.id)) message,
    for (final message in host)
      if (!echoedHostIds.contains(message.id))
        _keepLocalAttachmentRefs(message, localById[message.id]),
  ];
  sortMessagesByTime(merged);
  return merged;
}

/// 同一条 id 以主机为准，但主机回放如果丢掉了附件引用，留下本机已经记下的。
Message _keepLocalAttachmentRefs(Message host, Message? local) {
  if (local == null) return host;
  if (hostAttachmentRefs(host.metadata?['attachments']).isNotEmpty) {
    return host;
  }
  final localRefs = hostAttachmentRefs(local.metadata?['attachments']);
  if (localRefs.isEmpty) return host;
  final meta = Map<String, dynamic>.from(host.metadata ?? const {});
  meta['attachments'] = localRefs;
  return Message(
    id: host.id,
    from: host.from,
    to: host.to,
    channelId: host.channelId ?? local.channelId,
    type: host.type,
    content: host.content,
    timestampMs: host.timestampMs,
    replyTo: host.replyTo ?? local.replyTo,
    metadata: meta,
  );
}

String _bareMsgId(String id) =>
    id.startsWith('peerhist_') ? id.substring(9) : id;

/// 主机行和本机行是同一次发送。回复落在主机上的时间是回合开始，本机是回合结束。
bool _samePouchTurn(Message local, Message host) {
  if (_bareMsgId(local.id) == _bareMsgId(host.id)) return true;
  if (local.from.id != host.from.id) return false;
  if (local.from.type != host.from.type) return false;
  if (local.content != host.content) return false;
  return (local.timestampMs - host.timestampMs).abs() <= 120000;
}

/// Chat Service
/// Handles message sending and receiving with agents
class ChatService {
  static final ChatService _instance = ChatService._internal(
      LocalDatabaseService(), ToolResultDatabaseService());
  factory ChatService([LocalDatabaseService? db]) => _instance;

  final LocalDatabaseService _databaseService;
  final ToolResultDatabaseService _toolResultService;
  final Uuid _uuid = const Uuid();

  /// 本机刚建、还没往主机发过东西的会话（见 [FreshLocalChannelRegistry]）。
  /// 进页时这些会话直接跳过主机历史回读——主机侧一定还没有记录。
  final FreshLocalChannelRegistry _freshLocalChannels =
      FreshLocalChannelRegistry();

  // Stream controllers for real-time updates
  final Map<String, StreamController<List<Message>>> _messageControllers = {};

  /// 每频道一条挂起的 notify 去抖 timer（见 _notifyChannelUpdate）。
  Map<String, Timer>? _channelUpdateDebounceTimers;

  // Cached slash-command snapshots, keyed by agent ID. Populated by any
  // connection that sees `agent.commands.changed` (including the one-shot
  // health-check connection that otherwise disposes before the user ever
  // uses it). The `/` palette reads from here before the persistent
  // connection is established on the first send.
  final Map<String, List<SlashCommandInfo>> _slashCommandsSnapshot = {};

  // Active tasks (keyed by channelId) — survives UI detach/reattach
  final Map<String, ActiveTask> _activeTasks = {};

  /// 事件感知 busy 降级：排队重试，超 60s 仍 busy 则 passive（仅 inbox）。
  final Map<String, _DeferredEventPerception> _deferredEventPerception = {};

  // H1: per-channel in-flight guard for group orchestration loops. A channel
  // with an entry is currently running `sendMessageToGroup`; a duplicate send
  // is rejected with a visible notice instead of starting a second loop.
  final Set<String> _groupOrchestratingChannels = {};

  /// Per-channel cancel token for the in-flight group orchestration loop.
  /// Survives controller dispose so [handleAppResumed] can unblock ACP waits.
  final Map<String, ACPCancellationToken> _groupOrchestrationTokens = {};

  /// Original user message for an in-flight group orchestration (content /
  /// userId / userName). Used to populate retry info when ACP dies in background.
  final Map<String, Map<String, String>> _groupOrchestrationOrigins = {};

  // Pending plan_approvals: managed by PlanApprovalService
  final PlanApprovalService _planApprovalService = PlanApprovalService.instance;

  // Active group tasks: channelId -> { agentId -> GroupActiveTask }
  final Map<String, Map<String, GroupActiveTask>> _activeGroupTasks = {};

  /// Sub-service: group session management (create/list/clear sessions)
  late final GroupSessionService _groupSessionService = GroupSessionService(
    db: _databaseService,
    notifyChannelUpdate: _notifyChannelUpdate,
  );

  /// Sub-service: group dispatch parsing (structured JSON dispatch blocks)
  late final GroupDispatchParser _groupDispatchParser =
      GroupDispatchParser(_databaseService);

  /// Sub-service: session management (create/list DM sessions)
  late final SessionService _sessionService = SessionService(_databaseService);

  /// Sub-service: message history (load/delete)
  late final HistoryService _historyService =
      HistoryService(_databaseService, _toolResultService);

  /// Sub-service: admin interaction decisions and group system messages
  late final GroupInteractionHandler _groupInteractionHandler =
      GroupInteractionHandler(
    db: _databaseService,
    uuid: _uuid,
    notifyChannelUpdate: _notifyChannelUpdate,
    loadChannelMessages: (channelId, {int limit = 100}) =>
        loadChannelMessages(channelId, limit: limit),
  );

  /// Sub-service: 群文件消息落库与「编排已搬到 Hub」回执。
  late final GroupAgentExecutor _groupAgentExecutor = GroupAgentExecutor(
    db: _databaseService,
    uuid: _uuid,
    notifyChannelUpdate: _notifyChannelUpdate,
  );

  /// Sub-service: 1:1 agent messaging (sendMessageToAgent + ACP + local LLM)
  late final AgentMessagingService _agentMessagingService =
      AgentMessagingService(
    db: _databaseService,
    uuid: _uuid,
    activeTasks: _activeTasks,
    saveMessageToChannel: (message, agentId, {String? channelId}) =>
        _saveMessageToChannel(message, agentId, channelId: channelId),
    updateTypingAgentIds: _updateTypingAgentIds,
    releaseForegroundTask: (agentName) {
      // 与 _settleDmTasks 共用同一个测试 seam，让 deferred 收口也能被断言。
      final override = debugReleaseForegroundTask;
      if (override != null) {
        override(agentName);
      } else {
        _releaseForegroundTask(agentName);
      }
    },
    loadChannelMessages: (channelId, {int limit = 100}) =>
        loadChannelMessages(channelId, limit: limit),
    getMessageById: (id) => getMessageById(id),
  );

  /// Sub-service: membership join/leave event log + optional admin perception
  /// when a departing member still has in-flight work.
  late final GroupMembershipPerceptionScheduler
      _groupMembershipPerceptionScheduler = GroupMembershipPerceptionScheduler(
    db: _databaseService,
    executor: _groupAgentExecutor,
    loadChannelMessages: (channelId, {int limit = 100}) =>
        loadChannelMessages(channelId, limit: limit),
    dispatchParser: _groupDispatchParser,
    // L14: 成员进出也写入共享事件日志（被动感知 + workspace 持久化）。
    eventStore: _groupEventStore,
    // M2: 编排 loop 进行中，感知回合让位（drop）。
    isChannelOrchestrating: (channelId) =>
        _groupOrchestratingChannels.contains(channelId),
    // 成员离开且仍有进行中群回合时才叫醒管理员；加人/空闲踢人只记事件。
    hasInFlightWork: (channelId, memberId) {
      final task = _activeGroupTasks[channelId]?[memberId];
      return task != null && !task.isComplete;
    },
  );

  /// Sub-service: group event log (passive awareness + workspace persistence).
  late final GroupEventStore _groupEventStore = GroupEventStore(
    onPersist: _persistGroupEvent,
  );

  /// Sub-service: coalesced admin perception turns for active-notify group
  /// events (workflow step failures, …).
  late final GroupEventPerceptionScheduler _groupEventPerceptionScheduler =
      GroupEventPerceptionScheduler(
    db: _databaseService,
    executor: _groupAgentExecutor,
    loadChannelMessages: (channelId, {int limit = 100}) =>
        loadChannelMessages(channelId, limit: limit),
    dispatchParser: _groupDispatchParser,
    eventStore: _groupEventStore,
    // M2: 编排 loop 进行中，感知回合让位（drop）。
    isChannelOrchestrating: (channelId) =>
        _groupOrchestratingChannels.contains(channelId),
  );

  /// Best-effort workspace persistence of one group event (mutual-perception
  /// event log). Failures are logged and swallowed.
  Future<void> _persistGroupEvent(GroupEvent event, int seq) async {
    try {
      final channel = await _databaseService.getChannelById(event.channelId);
      if (channel == null || !channel.isGroup) return;
      final ws = GroupWorkspaceService.instance;
      await ws.ensureGroupWorkspace(
        groupId: channel.groupFamilyId,
        members: [
          for (final m in channel.members)
            if (m.isAgent) (agentId: m.id, role: m.role),
        ],
      );
      await ws.writeEventLog(
        groupId: channel.groupFamilyId,
        sessionId: event.channelId,
        seq: seq,
        payload: {
          'kind': 'group_event',
          'id': event.id,
          'type': event.type.name,
          'stage': event.stageIndex,
          'step': event.stepIndex,
          'round': event.round,
          'agent_id': event.agentId,
          'agent': event.agentName,
          'summary': event.summary,
          'payload': event.payload,
          'ts': event.createdAt.toUtc().toIso8601String(),
        },
      );
    } catch (e) {
      LoggerService().error(
        'persist group event failed',
        tag: 'ChatService',
        error: e,
      );
    }
  }

  /// 崩溃重启后回放该频道工作空间里的持久化事件日志，重建事件 store 内存态
  /// （上下文注入 / 感知回合因此能感知重启前的节点成败）。best-effort。
  Future<void> _restoreGroupEvents(String channelId) async {
    try {
      final channel = await _databaseService.getChannelById(channelId);
      if (channel == null || !channel.isGroup) return;
      final ws = GroupWorkspaceService.instance;
      final logs = await ws.readEventLogs(
        groupId: channel.groupFamilyId,
        sessionId: channelId,
      );
      if (logs.isEmpty) return;
      final entries = <({int seq, GroupEvent event})>[];
      for (final log in logs) {
        final event =
            GroupEvent.fromPersisted(log.payload, channelId: channelId);
        if (event != null) {
          entries.add((seq: log.seq, event: event));
        }
      }
      if (entries.isEmpty) return;
      _groupEventStore.restore(channelId, entries);
      LoggerService().info(
        'restored ${entries.length} group events for $channelId',
        tag: 'ChatService',
      );
    } catch (e) {
      LoggerService().debug(
        'group event restore failed for $channelId: $e',
        tag: 'ChatService',
      );
    }
  }

  /// Notifier that emits the set of agent IDs currently typing in 1:1 chats.
  final ValueNotifier<Set<String>> typingAgentIds =
      ValueNotifier<Set<String>>({});

  /// Notifier that emits the set of channel IDs that have typing activity
  /// (either 1:1 or group). Used by the conversation list to show typing
  /// indicators on the correct conversation tile.
  final ValueNotifier<Set<String>> typingChannelIds =
      ValueNotifier<Set<String>>({});

  ChatService._internal(this._databaseService, this._toolResultService) {
    // Wire slash-command updates (peer prefetch) into our process-wide
    // snapshot map, so the "/" palette can populate before a chat screen opens.
    ChatService.slashCommandsSnapshotHook = cacheSlashCommandsSnapshot;
    HubCliExecute.activeSessionLookup = findActiveSessionId;
    EventPerceptionService.instance.runNotifyTurn = _runEventPerceptionTurn;
  }

  /// Notify-only turn for global EventBus active subscriptions (e.g. peer inbound).
  Future<void> _runEventPerceptionTurn(
    String agentId,
    String channelId,
    List<EventEnvelope> events,
  ) async {
    if (events.isEmpty) return;
    final agent = await _databaseService.getRemoteAgentById(agentId);
    if (agent == null || !agent.isLocal) return;

    // 事件未带频道（如 peer 入站）→ 解析 owner↔agent 的 1:1 频道；
    // 解析不到就只留 inbox，不伪造频道写消息。
    final targetChannelId = channelId.isNotEmpty
        ? channelId
        : await EventPerceptionService.resolveDirectChannelId(agentId);
    if (targetChannelId == null || targetChannelId.isEmpty) {
      LoggerService().debug(
        'Event perception inbox-only: no DM channel for $agentId',
        tag: 'ChatService',
      );
      return;
    }

    if (_activeTasks.containsKey(targetChannelId)) {
      _deferEventPerception(
        channelId: targetChannelId,
        agentId: agentId,
        events: events,
      );
      return;
    }

    await _executeEventPerceptionTurn(
      agent: agent,
      targetChannelId: targetChannelId,
      events: events,
    );
  }

  void _deferEventPerception({
    required String channelId,
    required String agentId,
    required List<EventEnvelope> events,
  }) {
    final existing = _deferredEventPerception[channelId];
    if (existing != null) {
      existing.events.addAll(events);
    } else {
      _deferredEventPerception[channelId] = _DeferredEventPerception(
        agentId: agentId,
        events: List<EventEnvelope>.from(events),
        firstDeferredAt: DateTime.now(),
      );
    }
    LoggerService().debug(
      'Event perception deferred: $channelId has active task',
      tag: 'ChatService',
    );
    _scheduleDeferredEventPerceptionRetry(channelId);
  }

  /// 丢弃所有排队的延迟感知回合（取消定时器）。
  ///
  /// 「清空数据」必须调用：队列持有 `EventEnvelope`（payload 内含设备名 /
  /// fingerprint 等），否则 wipe 之后仍可能用已删除的数据触发一次感知回合。
  /// 内存态，无需等待异步收尾。
  void clearDeferredEventPerception() {
    for (final entry in _deferredEventPerception.values) {
      entry.retryTimer?.cancel();
    }
    _deferredEventPerception.clear();
  }

  /// 换了一只袋子：内存里的在途回合、输入中状态都属于上一只。
  void resetForPouchSwitch() {
    _activeTasks.clear();
    _activeGroupTasks.clear();
    _freshLocalChannels.clearAll();
    clearDeferredEventPerception();
    typingAgentIds.value = {};
    typingChannelIds.value = {};
  }

  void _scheduleDeferredEventPerceptionRetry(String channelId) {
    final entry = _deferredEventPerception[channelId];
    if (entry == null) return;
    entry.retryTimer?.cancel();
    entry.retryTimer = Timer(const Duration(seconds: 3), () {
      unawaited(_tryDrainDeferredEventPerception(channelId));
    });
  }

  Future<void> _tryDrainDeferredEventPerception(String channelId) async {
    final entry = _deferredEventPerception[channelId];
    if (entry == null) return;

    final elapsed = DateTime.now().difference(entry.firstDeferredAt);
    if (elapsed > const Duration(seconds: 60)) {
      entry.retryTimer?.cancel();
      EventBus.instance.downgradeActiveInboxToPassive(
        entry.agentId,
        entry.events.map((e) => e.id),
      );
      _deferredEventPerception.remove(channelId);
      LoggerService().debug(
        'Event perception passive downgrade after 60s: $channelId',
        tag: 'ChatService',
      );
      return;
    }

    if (_activeTasks.containsKey(channelId)) {
      _scheduleDeferredEventPerceptionRetry(channelId);
      return;
    }

    final agent = await _databaseService.getRemoteAgentById(entry.agentId);
    if (agent == null || !agent.isLocal) {
      entry.retryTimer?.cancel();
      _deferredEventPerception.remove(channelId);
      return;
    }

    final events = List<EventEnvelope>.from(entry.events);
    entry.retryTimer?.cancel();
    _deferredEventPerception.remove(channelId);

    await _executeEventPerceptionTurn(
      agent: agent,
      targetChannelId: channelId,
      events: events,
    );
  }

  Future<void> _executeEventPerceptionTurn({
    required RemoteAgent agent,
    required String targetChannelId,
    required List<EventEnvelope> events,
  }) async {
    final lines = events.map((e) {
      final summary = e.payload['summary'];
      if (summary is String && summary.isNotEmpty) {
        return '- $summary (${e.type})';
      }
      return '- ${e.type}';
    }).join('\n');

    final cliAllowlist = perceptionCliAllowlistForEvents(
      events,
      EventBus.instance.registry,
    );

    await ChatAgentScope.runScoped(
      agentId: agent.id,
      channelId: targetChannelId,
      cliAllowlist: cliAllowlist,
      body: () => _agentMessagingService.sendMessageToAgent(
        content: '以下系统事件刚发生：\n$lines',
        agent: agent,
        userId: LocalUserIdentity.id,
        userName: LocalUserIdentity.displayName,
        channelId: targetChannelId,
        executionMode: 'event_perception',
        dmSystemPrompt: '【系统事件通知回合】这不是用户主动发的消息。请用简短中文说明发生了什么，'
            '并在设备配对场景建议用户确认后调用 peer accept 或 peer reject。'
            '不要展开无关话题。',
      ),
    );
  }

  /// Notification provider, injected from the widget layer.
  NotificationProvider? _notificationProvider;

  void setNotificationProvider(NotificationProvider provider) {
    _notificationProvider = provider;
  }

  /// Recompute and notify [typingAgentIds] and [typingChannelIds] based on current active tasks.
  ///
  /// ValueNotifier 比较 Set 用恒等；这里手动 setEquals 去噪，内容没变
  /// 不通知（否则 HomeScreen 会为不变的圆点整页 rebuild）。
  void _updateTypingAgentIds() {
    // typingAgentIds: only 1:1 chat agents (not group tasks)
    final ids = _activeTasks.values
        .where((t) => !t.isComplete)
        .map((t) => t.agentId)
        .toSet();
    if (!setEquals(typingAgentIds.value, ids)) {
      typingAgentIds.value = ids;
    }

    // typingChannelIds: all channels with active typing (1:1 + group)
    final channelIds = _activeTasks.entries
        .where((e) => !e.value.isComplete)
        .map((e) => e.key)
        .toSet();
    for (final channelId in _activeGroupTasks.keys) {
      final agentMap = _activeGroupTasks[channelId]!;
      if (agentMap.values.any((t) => !t.isComplete)) {
        channelIds.add(channelId);
      }
    }
    if (!setEquals(typingChannelIds.value, channelIds)) {
      typingChannelIds.value = channelIds;
    }
  }

  /// Release the foreground task lock for [agentName].
  void _releaseForegroundTask(String agentName) {
    ForegroundTaskService().releaseTask(agentName);
  }

  /// 测试 seam：把一条在途任务放进活跃表并刷新 typing 集合。
  @visibleForTesting
  void debugRegisterActiveTask(String channelId, ActiveTask task) {
    _activeTasks[channelId] = task;
    _updateTypingAgentIds();
  }

  /// 测试 seam：清空活跃表与排队表（ChatService 是进程单例，用例要隔离）。
  @visibleForTesting
  void debugClearActiveTasks() {
    _activeTasks.clear();
    _agentMessagingService.debugClearDeferredTasks();
    _updateTypingAgentIds();
  }

  /// 测试 seam：把一条任务放进排队表，验证 deferred 前台计数收口。
  @visibleForTesting
  void debugHoldDeferredTask(String channelId, ActiveTask task) =>
      _agentMessagingService.debugHoldDeferredTask(channelId, task);

  /// 测试 seam：替换前台服务的释放动作，让单测不碰平台通道也能断言。
  @visibleForTesting
  void Function(String agentName)? debugReleaseForegroundTask;

  /// 测试 seam：替换本机时钟，便于断言复位兜底的静默期。
  @visibleForTesting
  int Function()? debugNowMs;

  int _nowMs() => debugNowMs?.call() ?? DateTime.now().millisecondsSinceEpoch;

  /// 主机权威 idle 信号收口该会话残留的 1:1 在途任务。
  ///
  /// 断线丢了 live 终态帧（`agent_done` / `pouch_turn_event kind=done`）时，
  /// 等 `sendChat` / `forwardDm` Future 返回的那条 ActiveTask 永远不 complete，
  /// [typingChannelIds] 与前台服务的引用计数就一直挂着，表现为「回合结束了
  /// 还显示对方正在输入 + 状态栏图标不消失」。
  ///
  /// [signal] 由 mirror 在回放 / 快照收敛点复核最终态后发出。收口判据只认
  /// 主机宣告的终态 turn_id（见 [hostIdleSettlesDmTask]），不猜时间。
  /// 同时把该会话里已宣告终态的 request 从 `_pending` / 磁盘 inflight 行解挂，
  /// 让发送路径自己完成最终落库与 completion（详见
  /// `PeerAgentClientService.settleInflightTurnsForHostIdle`）。
  int settleHostIdleTurn(HostIdleSignal signal) {
    final nowMs = _nowMs();
    final settled = _settleDmTasks((channelId, task) => hostIdleSettlesDmTask(
          channelId: channelId,
          task: task,
          signal: signal,
          nowMs: nowMs,
        ));
    // 只对「主机明确宣告终态」的 request 解挂，并把各自的 reason 交给
    // PeerAgentClientService 分派（deferred / error / cancelled 不能一律当
    // 成功）。复位兜底命中的任务没有终态凭据，不在这里解挂。
    if (signal.terminalReasons.isNotEmpty) {
      // 解挂要先读 durable 终稿（异步），fire-and-forget 并自己吞异常：
      // 收口是 events_sync 回放回调链上的旁支，绝不能把一次 DB 抖动
      // 放大成整页 durable 事件应用失败。
      unawaited(
        PeerAgentClientService.instance
            .settleInflightTurnsForHostIdle(signal.terminalReasons)
            .catchError((Object e) {
          LoggerService().warning(
            'settle inflight turns for host idle failed: $e',
            tag: 'ChatService',
          );
          return 0;
        }),
      );
      // 惜宝 relay / forwardDm 的 Future 挂在 PouchTurnRelay 自己的
      // `_pending` 上，不走 PeerAgentClientService；两套都要解挂，
      // 否则 relay 主链丢 live done 后 typing / FGS 仍挂到 30 分看门狗。
      try {
        PouchTurnRelay.instance
            .settlePendingForHostIdle(signal.terminalReasons);
      } catch (e) {
        LoggerService().warning(
          'settle relay pending for host idle failed: $e',
          tag: 'ChatService',
        );
      }
      // 主机已宣告终态的回合若还留着 `hub-live-<turnId>` 的
      // `status:streaming` 占位行，重进聊天页时 ChatController 的
      // _adoptHubLiveMirror 会重新把 isProcessing / streamingMessageId 打开
      // （shouldAdoptHubLivePlaceholder 只认 finalized 标记）。按 turnId
      // 精确标 finalized + done，不碰别的回合的占位。
      unawaited(_finalizeHostIdlePlaceholders(signal.terminalTurnIds));
    }
    return settled;
  }

  /// 只处理「主机明确宣告终态」的 turnId 对应的占位行：不存在 / 已 finalized
  /// 就跳过，绝不整频道扫描误伤正在跑的下一轮。
  Future<void> _finalizeHostIdlePlaceholders(
      Iterable<String> terminalTurnIds) async {
    for (final id in terminalTurnIds) {
      if (id.isEmpty) continue;
      final placeholderId = liveTurnPlaceholderId(id);
      try {
        final row = await _databaseService.getMessageById(placeholderId);
        if (row == null) continue;
        final raw = row['metadata'];
        Map<String, dynamic> meta = const <String, dynamic>{};
        if (raw is String && raw.isNotEmpty) {
          try {
            final decoded = jsonDecode(raw);
            if (decoded is Map) meta = Map<String, dynamic>.from(decoded);
          } catch (_) {}
        }
        if (meta['finalized'] == true) continue;
        if (meta['status'] != 'streaming') continue;
        await _databaseService.mergeMessageMetadata(
          placeholderId,
          const {'finalized': true, 'status': 'done'},
        );
      } catch (e) {
        LoggerService().warning(
          'finalize host idle placeholder $placeholderId failed: $e',
          tag: 'ChatService',
        );
      }
    }
  }

  /// 追平边界的有界孤儿兜底：主机 `session_snapshot_resp` 里完全没有这个
  /// 会话、事件日志裁掉了旧 idle、mirror 连 notifier 都没有时，上面的
  /// [settleHostIdleTurn] 不会收到任何信号。此时只清掉 UI / 前台 / partial，
  /// 收「主机受理过、且已经 [kOrphanDmTaskQuietMs] 没有任何入站帧」的残留
  /// 任务。
  ///
  /// **故意不解挂 send Future**：mirror 无 key 只说明主机这一代没登记该会话，
  /// 不等于远端没有在跑（主机重启后 sessions 为空、旧连接还开着都可能出现）。
  /// 用空 content 把 Future 判死会截掉还在流的答案。pending 与磁盘 inflight
  /// 行留给既有的看门狗 / 恢复票据路径收尾，这里只保证抽屉 typing 和状态栏
  /// 图标不会永久挂着。
  ///
  /// 由 `HubEventClient.onCaughtUp` 调用，不是逐帧判断；静默期远大于附件
  /// 上传 / 重连等待，所以刚发出的回合不会被误收。
  int settleOrphanedDmTasks() {
    final di = GetIt.instance;
    if (!di.isRegistered<SessionRuntimeMirror>()) return 0;
    final keys = di<SessionRuntimeMirror>().sessionKeys.toList();
    final nowMs = _nowMs();
    return _settleDmTasks((channelId, task) {
      // mirror 里还有该会话的任何状态 → 交给权威信号链，不在这里猜。
      if (keys.any((key) => hostSessionMatchesChannel(key, channelId))) {
        return false;
      }
      final requestId = hostRequestIdOf(task);
      if (requestId.isEmpty) return false;
      if (nowMs - task.startedAtMs < kOrphanDmTaskQuietMs) return false;
      if (nowMs - task.lastActivityAtMs < kOrphanDmTaskQuietMs) return false;
      return true;
    });
  }

  /// 恢复票据收口（recovered / failed / cancelled）时把同一轮的任务摘掉。
  /// 用 [userMessageId] 精确认领，避免误伤同频道里用户刚发的下一轮。
  int settleRecoveryTurn({
    required String channelId,
    required String userMessageId,
  }) {
    // 唯一 allowRecovery 的发送路径总带非空 userMessageId（票据构造器
    // 直接复制 _PendingRequest 的值）；旧库降级行的空串残余由
    // settleHostIdleTurn 按会话收口，这里不做「按频道 + 年龄」的退化匹配，
    // 否则会把同频道刚发的下一轮一起收掉。
    if (channelId.isEmpty || userMessageId.isEmpty) return 0;
    return _settleDmTasks((key, task) =>
        hostSessionMatchesChannel(channelId, key) &&
        task.userMessageId == userMessageId);
  }

  int _settleDmTasks(
    bool Function(String channelId, ActiveTask task) shouldSettle,
  ) {
    final releaseForeground =
        debugReleaseForegroundTask ?? _releaseForegroundTask;
    final settled = settleTrackedDmTasks(
      activeTasks: _activeTasks,
      shouldSettle: shouldSettle,
      release: (channelId, task) {
        // 异常绝不能冒泡回 events_sync 回放：那会打断整页 durable 事件的
        // 应用，把一次 UI 回调失败放大成「消息永远补不回来」。
        // releaseTrackedDmTask 内部已逐步隔离，这里再包一层兜底。
        try {
          releaseTrackedDmTask(
            activeTasks: _activeTasks,
            channelId: channelId,
            task: task,
            updateTypingAgentIds: _updateTypingAgentIds,
            releaseForegroundTask: releaseForeground,
          );
        } catch (e) {
          LoggerService().warning(
            'settle stale DM task failed channel=$channelId: $e',
            tag: 'ChatService',
          );
        }
        // 半成品 streaming 行必须删：durable message.created 落地完整回复后，
        // 留着它会变成「半成品 + 完整回复」两条气泡。deletePartial 同时 cancel
        // 掉还在排队的 flush timer 并清空 partialMessageId，只删 DB 行会被写回。
        final deletePartial = task.deletePartial;
        task.deletePartial = null;
        if (deletePartial != null) {
          unawaited(deletePartial().catchError((Object e) {
            LoggerService().warning(
              'delete settled DM partial failed: $e',
              tag: 'ChatService',
            );
          }));
        }
      },
    );
    // 排队回合也占着前台引用计数，但故意不在 _activeTasks 里；只收活跃表
    // 会让状态栏图标继续挂着（见 AgentMessagingService 的注释）。
    try {
      return settled +
          _agentMessagingService.settleDeferredForegroundTasks(
            shouldSettle: shouldSettle,
          );
    } catch (e) {
      LoggerService().warning(
        'settle deferred DM tasks failed: $e',
        tag: 'ChatService',
      );
      return settled;
    }
  }

  /// Called when the app resumes from background after [backgroundDuration].
  /// Checks all active tasks and marks any that lost their connection as
  /// interrupted, saving partial content to the database.
  ///
  /// Local LLM tasks (no ACP connection) are left alone — the Dart isolate
  /// keeps running HTTP streams in the background on Android, so they should
  /// finish naturally. Only WebSocket-based ACP tasks are checked/interrupted.
  Future<void> handleAppResumed(Duration backgroundDuration) async {
    // Short background — connections likely survived.
    if (backgroundDuration.inSeconds < 3) return;

    final tasksToCleanup = <String>[];

    for (final entry in _activeTasks.entries) {
      final channelId = entry.key;
      final task = entry.value;
      if (task.isComplete) continue;

      // 直连 ACP 退役后没有需要探活的连接：本地 LLM 走 HTTP SSE，手机切后台
      // 能活下来；peer 回合由主机常驻 + 挂起 + 断点续传兜住（见
      // PeerAgentClientService）。两种都不需要在这里中断。
    }

    for (final channelId in tasksToCleanup) {
      await _markTaskInterrupted(channelId);
    }

    await _interruptDeadGroupAcpChannels();
  }

  /// Mark an active task as interrupted by background, save partial content
  /// to the database, and clean up.
  Future<void> _markTaskInterrupted(String channelId) async {
    final task = _activeTasks[channelId];
    if (task == null || task.isComplete) return;

    task.isComplete = true;
    task.wasInterruptedByBackground = true;

    // Save partial content to DB
    final partialContent = task.accumulatedContent.isNotEmpty
        ? '${task.accumulatedContent}\n\n[Connection interrupted]'
        : '[Connection interrupted]';

    final partialMessage = Message(
      id: _uuid.v4(),
      content: partialContent,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
      from: MessageFrom(
        id: task.agentId,
        type: 'agent',
        name: task.agentName,
      ),
      to: MessageFrom(
        id: task.userId,
        type: 'user',
        name: task.userName,
      ),
      type: MessageType.text,
      replyTo: task.userMessageId,
    );

    await _saveMessageToChannel(partialMessage, task.agentId,
        channelId: channelId);

    // Complete the DB save completer so any awaiting code resolves
    if (!task.dbSaveCompleter.isCompleted) {
      task.dbSaveCompleter.complete();
    }

    task.onTaskFinished?.call();

    // Store interrupted task info so the UI can read it for retry.
    _lastInterruptedTasks[channelId] = {
      'agentId': task.agentId,
      'partialContent': task.accumulatedContent,
      'userMessageId': task.userMessageId,
    };

    _activeTasks.remove(channelId);
    _updateTypingAgentIds();
    _releaseForegroundTask(task.agentName);
  }

  /// After background resume: interrupt group channels whose in-flight ACP
  /// members lost the connection (mirrors [_markTaskInterrupted] for 1:1).
  Future<void> _interruptDeadGroupAcpChannels() async {
    final candidates = GroupBackgroundInterrupt.deadAcpChannelIds(
      activeGroupTasks: _activeGroupTasks,
      // 同上：不再有直连 ACP 通道需要中断。
      hasAcpConnection: (agentId) => false,
      isConnected: (agentId) => false,
    );
    for (final channelId in candidates) {
      // Same as 1:1: try reconnect, then interrupt anyway — the remote task
      // is almost certainly gone after a transport drop.
      final agentMap = _activeGroupTasks[channelId];
      if (agentMap != null) {
        for (final task in agentMap.values) {
          if (task.isComplete) continue;
        }
      }
      await _markGroupChannelInterrupted(channelId);
    }
  }

  /// Cancel in-flight group orchestration on [channelId], persist a visible
  /// interrupt notice, and stash retry info (original user content).
  Future<void> _markGroupChannelInterrupted(String channelId) async {
    final origin = _groupOrchestrationOrigins[channelId];
    _groupOrchestrationTokens[channelId]?.cancel();

    final agentMap = _activeGroupTasks[channelId];
    final interruptedNames = <String>[];
    if (agentMap != null) {
      for (final task in List.of(agentMap.values)) {
        if (task.isComplete) continue;
        interruptedNames.add(task.agentName);
      }
    }

    cancelActiveGroupTasks(channelId);

    try {
      final names = interruptedNames.isEmpty
          ? '远端成员'
          : interruptedNames.map((n) => '「$n」').join('、');
      final msgId = _uuid.v4();
      await _databaseService.createMessage(
        id: msgId,
        channelId: channelId,
        senderId: 'system',
        senderType: 'system',
        senderName: 'System',
        content: '⚠️ 群聊$names在后台运行期间连接中断，本轮任务已停止。可点击重试。',
        messageType: 'system',
        metadata: {'group_connection_interrupt': true},
      );
      await _databaseService.markMessageAsRead(msgId);
      _notifyChannelUpdate(channelId);
    } catch (e) {
      LoggerService().error(
        'Failed to save group interrupt notice',
        tag: 'ChatService',
        error: e,
      );
    }

    _lastInterruptedTasks[channelId] = {
      'agentId': '',
      'partialContent': '',
      'userMessageId': '',
      if (origin != null) ...origin,
    };
  }

  /// Returns info about an interrupted task for the given channel, or null.
  /// The returned map contains: agentId, partialContent, userMessageId.
  Map<String, String>? getInterruptedTaskInfo(String channelId) {
    // Look through tasks that were recently removed but flagged interrupted.
    // Since the task is already removed from _activeTasks after cleanup,
    // we store the last interrupted task info per channel.
    return _lastInterruptedTasks[channelId];
  }

  /// Storage for last interrupted task info per channel (set by _markTaskInterrupted).
  final Map<String, Map<String, String>> _lastInterruptedTasks = {};

  /// Clear interrupted task info after the UI has consumed it.
  void clearInterruptedTaskInfo(String channelId) {
    _lastInterruptedTasks.remove(channelId);
  }

  /// Query whether there is an in-progress task for [channelId].
  ActiveTask? getActiveTask(String channelId) {
    final task = _activeTasks[channelId];
    if (task != null && !task.isComplete) return task;
    return null;
  }

  /// Re-attach UI callbacks to a running background task.
  /// Returns the content accumulated so far, or null if no active task.
  String? attachTaskUI(
    String channelId, {
    void Function(String chunk)? onStreamChunk,
    void Function(Map<String, dynamic>)? onActionConfirmation,
    void Function(Map<String, dynamic>)? onSingleSelect,
    void Function(Map<String, dynamic>)? onMultiSelect,
    void Function(Map<String, dynamic>)? onFileUpload,
    void Function(Map<String, dynamic>)? onForm,
    Future<void> Function(Map<String, dynamic>)? onFileMessage,
    void Function(Map<String, dynamic>)? onMessageMetadata,
    void Function(Map<String, dynamic>)? onRequestHistory,
    void Function()? onTaskFinished,
  }) {
    final task = _activeTasks[channelId];
    if (task == null || task.isComplete) return null;

    task.onStreamChunk = onStreamChunk;
    task.onActionConfirmation = onActionConfirmation;
    task.onSingleSelect = onSingleSelect;
    task.onMultiSelect = onMultiSelect;
    task.onFileUpload = onFileUpload;
    task.onForm = onForm;
    task.onFileMessage = onFileMessage;
    task.onMessageMetadata = onMessageMetadata;
    task.onRequestHistory = onRequestHistory;
    task.onTaskFinished = onTaskFinished;

    // Replay an unanswered approval card that arrived while the channel was
    // closed. Otherwise opening the channel shows no card to tap while the
    // agent sits [pending] until its own timeout — the turn looks stuck.
    final ac = task.metadata?['action_confirmation'];
    if (onActionConfirmation != null &&
        ac is Map &&
        ac['selected_action_id'] == null) {
      final data = Map<String, dynamic>.from(ac);
      scheduleMicrotask(() => onActionConfirmation(data));
    }

    return task.accumulatedContent;
  }

  /// Detach UI callbacks from the task on [channelId] without cancelling it.
  void detachTaskUI(String channelId) {
    _activeTasks[channelId]?.detachUI();
  }

  /// In-flight session for [agentId]: group channel first, then DM.
  /// Used by [HubCliExecute] when the remote omits `session_id`.
  String? findActiveSessionId(String agentId) {
    for (final agents in _activeGroupTasks.values) {
      final task = agents[agentId];
      if (task != null && !task.isComplete) return task.channelId;
    }
    for (final task in _activeTasks.values) {
      if (task.agentId == agentId && !task.isComplete) return task.channelId;
    }
    return null;
  }

  /// Get all active (non-complete) group tasks for a channel.
  Map<String, GroupActiveTask> getActiveGroupTasks(String channelId) {
    final agentMap = _activeGroupTasks[channelId];
    if (agentMap == null) return const {};
    // Return only tasks that are still in-progress
    final active = <String, GroupActiveTask>{};
    for (final entry in agentMap.entries) {
      if (!entry.value.isComplete) {
        active[entry.key] = entry.value;
      }
    }
    return active;
  }

  /// Attach UI callbacks to active group tasks for [channelId].
  /// Returns a map of agentId -> accumulated content so far.
  Map<String, String> attachGroupTaskUI(
    String channelId, {
    void Function(String agentId, String agentName, String chunk)?
        onStreamChunk,
    void Function(String agentId, String agentName, Map<String, dynamic>)?
        onMessageMetadata,
    void Function(String agentId, String agentName)? onTaskFinished,
  }) {
    final agentMap = _activeGroupTasks[channelId];
    if (agentMap == null) return const {};
    final accumulated = <String, String>{};
    for (final entry in agentMap.entries) {
      final task = entry.value;
      if (task.isComplete) continue;
      accumulated[entry.key] = task.accumulatedContent;
      task.onStreamChunk = (chunk) {
        onStreamChunk?.call(task.agentId, task.agentName, chunk);
      };
      task.onMessageMetadata = (metadata) {
        final merged = Map<String, dynamic>.from(task.metadata ?? {});
        merged.addAll(metadata);
        task.metadata = merged;
        onMessageMetadata?.call(task.agentId, task.agentName, metadata);
      };
      task.onTaskFinished = () {
        onTaskFinished?.call(task.agentId, task.agentName);
      };
    }
    return accumulated;
  }

  /// Persist in-flight group member text so switch-away / app kill can
  /// recover bubbles (`status: streaming`). Reuses [GroupActiveTask.partialMessageId]
  /// so the final save can fold onto the same row.
  Future<void> flushInFlightGroupPartials({String? channelId}) async {
    final maps = channelId == null
        ? _activeGroupTasks.entries.toList()
        : [
            if (_activeGroupTasks[channelId] != null)
              MapEntry(channelId, _activeGroupTasks[channelId]!),
          ];
    for (final channelEntry in maps) {
      var flushed = false;
      for (final task in channelEntry.value.values) {
        if (task.isComplete) continue;
        if (task.accumulatedContent.trim().isEmpty) continue;
        try {
          final id = await _databaseService.upsertPartialStreamingMessage(
            existingMessageId: task.partialMessageId,
            channelId: channelEntry.key,
            senderId: task.agentId,
            senderName: task.agentName,
            content: task.accumulatedContent,
            replyToId: null,
            metadata: {
              'agent_id': task.agentId,
              'agent_name': task.agentName,
              'is_partial': true,
            },
          );
          task.partialMessageId = id;
          flushed = true;
        } catch (e) {
          LoggerService().warning(
            'Failed to flush group partial for ${task.agentName}: $e',
            tag: 'ChatService',
          );
        }
      }
      if (flushed) {
        _notifyChannelUpdate(channelEntry.key);
      }
    }
  }

  /// 把单聊里还在输出的正文写入本机库。桌面一切会话就会拆掉聊天页，
  /// 内存里的流式气泡跟着走；先落库，切回来才能从本机缓存接着看。
  Future<void> flushInFlightDmPartial({String? channelId}) async {
    final tasks = channelId == null
        ? _activeTasks.values.toList()
        : [
            if (_activeTasks[channelId] != null) _activeTasks[channelId]!,
          ];
    for (final task in tasks) {
      if (task.isComplete) continue;
      if (task.channelId.isEmpty) continue;
      if (task.accumulatedContent.trim().isEmpty &&
          task.progressContent.trim().isEmpty) {
        continue;
      }
      try {
        final id = await _databaseService.upsertPartialStreamingMessage(
          existingMessageId: task.partialMessageId,
          channelId: task.channelId,
          senderId: task.agentId,
          senderName: task.agentName,
          content: task.accumulatedContent,
          replyToId: task.userMessageId.isEmpty ? null : task.userMessageId,
          metadata: {
            'agent_id': task.agentId,
            'agent_name': task.agentName,
            'is_partial': true,
            if (task.progressContent.isNotEmpty)
              'progress_content': task.progressContent,
          },
        );
        task.partialMessageId = id;
        final requestId = task.metadata?['request_id'];
        if (requestId is String && requestId.isNotEmpty) {
          PeerAgentClientService.instance
              .noteInflightPartialMessageId(requestId, id);
        }
        _notifyChannelUpdate(task.channelId);
      } catch (e) {
        LoggerService().warning(
          'Failed to flush DM partial for ${task.agentName}: $e',
          tag: 'ChatService',
        );
      }
    }
  }

  /// Detach UI callbacks from all group tasks for [channelId].
  void detachGroupTaskUI(String channelId) {
    final agentMap = _activeGroupTasks[channelId];
    if (agentMap == null) return;
    for (final task in agentMap.values) {
      task.detachUI();
    }
  }

  /// Force-complete and remove all active group tasks for [channelId].
  /// Called when the user stops group streaming to clean up typing indicators
  /// and prevent reattach from resuming cancelled tasks.
  void cancelActiveGroupTasks(String channelId) {
    // 中断组内 peer agent 仍在运行的 turn 并解除 inflight 拦截（群组 peer
    // 发送以群 channelId 绑定 inflight；restored/失联 token 场景下同 DM）。
    unawaited(
      PeerAgentClientService.instance.cancelInflightTurnsForChannel(channelId),
    );
    final agentMap = _activeGroupTasks[channelId];
    if (agentMap == null) return;
    for (final task in agentMap.values) {
      task.isComplete = true;
      task.detachUI();
      _releaseForegroundTask(task.agentName);
    }
    _activeGroupTasks.remove(channelId);
    _updateTypingAgentIds();
  }

  /// Cancel only [agentId]'s in-flight group task for [channelId] — the
  /// per-agent counterpart of [cancelActiveGroupTasks]. Invokes the task's
  /// [GroupActiveTask.onCancel] hook to abort its underlying transport, then
  /// marks it complete and removes it from the map so reattach won't revive
  /// it. Unlike [cancelActiveGroupTasks] it does **not** detach UI callbacks:
  /// the executor's `_releaseGroupTurn` still needs to fire `onTaskFinished`
  /// so a reattached turn tracker drains the queue once the last agent ends.
  void cancelGroupAgentTask(String channelId, String agentId) {
    final agentMap = _activeGroupTasks[channelId];
    final task = agentMap?[agentId];
    if (task == null || task.isComplete) return;
    task.onCancel?.call();
    task.isComplete = true;
    agentMap!.remove(agentId);
    if (agentMap.isEmpty) _activeGroupTasks.remove(channelId);
    _updateTypingAgentIds();
  }

  /// Force-stop the in-flight 1:1 DM task for [channelId]: persist
  /// `[Stopped]` and prevent [reattachToActiveTask] from resuming it.
  Future<void> cancelActiveDmTask(
    String channelId, {
    String? contentOverride,
    String? sessionKey,
    String? runtimeTurnId,
  }) =>
      _agentMessagingService.finalizeActiveDmTaskAsStopped(
        channelId: channelId,
        contentOverride: contentOverride,
        sessionKey: sessionKey,
        runtimeTurnId: runtimeTurnId,
      );

  // ---------------------------------------------------------------------------
  // Plan-approval persistence (survives channel navigation)
  // ---------------------------------------------------------------------------

  /// Called by sendMessageToGroup to create and await a plan_approval.
  /// Returns a Future that resolves when the user submits or the handle is cancelled.
  Future<Map<String, dynamic>?> awaitPlanApproval({
    required String channelId,
    required String agentId,
    required String agentName,
    required Map<String, dynamic> planData,
    required String messageId,
  }) =>
      _planApprovalService.awaitPlanApproval(
        channelId: channelId,
        agentId: agentId,
        agentName: agentName,
        planData: planData,
        messageId: messageId,
      );

  /// Returns the pending plan_approval handle for [channelId], or null.
  PlanApprovalHandle? getPendingPlanApproval(String channelId) =>
      _planApprovalService.getPendingPlanApproval(channelId);

  /// Submit user's plan approval result (approve/reject/feedback).
  void completePlanApproval(String channelId, Map<String, dynamic> result) =>
      _planApprovalService.completePlanApproval(channelId, result);

  /// Cancel pending plan_approval for [channelId] (e.g. user explicitly stops).
  void cancelPlanApproval(String channelId) =>
      _planApprovalService.cancelPlanApproval(channelId);

  /// Get message stream for a channel
  Stream<List<Message>> getMessageStream(String channelId) {
    if (!_messageControllers.containsKey(channelId)) {
      _messageControllers[channelId] =
          StreamController<List<Message>>.broadcast();
    }
    return _messageControllers[channelId]!.stream;
  }

  /// Recreate ActiveTasks for peer turns that survived a process kill.
  Future<void> restorePeerInflightTurns() =>
      _agentMessagingService.restorePeerInflightTurns();

  /// Send message to agent and get response
  Future<Message?> sendMessageToAgent({
    required String content,
    required RemoteAgent agent,
    required String userId,
    required String userName,
    String? channelId,
    String? replyToId,

    /// 引用回复时选中的部分文字（可选）；为空表示引用整条消息。
    String? replyQuoteText,
    String? dmSystemPrompt,
    void Function(String chunk)? onStreamChunk,
    void Function(Map<String, dynamic> actionData)? onActionConfirmation,
    void Function(Map<String, dynamic> selectData)? onSingleSelect,
    void Function(Map<String, dynamic> selectData)? onMultiSelect,
    void Function(Map<String, dynamic> uploadData)? onFileUpload,
    void Function(Map<String, dynamic> formData)? onForm,
    Future<void> Function(Map<String, dynamic> fileData)? onFileMessage,
    void Function(Map<String, dynamic> metadata)? onMessageMetadata,
    void Function(Map<String, dynamic> historyRequestData)? onRequestHistory,
    CliApprovalHandler? onOsToolConfirmation,
    ACPCancellationToken? acpCancellationToken,
    List<AttachmentData>? attachments,
    Message? existingUserMessage,
    String? userMessageId,

    /// 指令集标题：写入用户消息 metadata，气泡只展示标题、内容隐式投递。
    Object? instructionName,

    /// 主动重连进度回调：`(attempt, total)`。`attempt>0` 正在重连第几次；
    /// `attempt==0` 重连流程结束（成功或失败）。仅 ACP 协议触发。
    void Function(int attempt, int total)? onReconnecting,

    /// 排队回合：不在发送当下登记 ActiveTask，等主机真正开跑再接管。
    bool deferredTurn = false,

    /// 主机把这条收进会话队列（`session_ack` queued）时回调一次。
    void Function()? onHostQueued,

    /// 只有用户手动发的纯文本 DM 才启用恢复票据；其余调用方保持原失败闭环。
    bool allowTurnRecovery = false,

    /// See [AgentMessagingService.sendMessageToAgent].
    bool foldProgressContent = true,
    List<Map<String, dynamic>>? extraTools,
  }) =>
      _agentMessagingService.sendMessageToAgent(
        content: content,
        agent: agent,
        userId: userId,
        userName: userName,
        channelId: channelId,
        replyToId: replyToId,
        replyQuoteText: replyQuoteText,
        dmSystemPrompt: dmSystemPrompt,
        onStreamChunk: onStreamChunk,
        onActionConfirmation: onActionConfirmation,
        onSingleSelect: onSingleSelect,
        onMultiSelect: onMultiSelect,
        onFileUpload: onFileUpload,
        onForm: onForm,
        onFileMessage: onFileMessage,
        onMessageMetadata: onMessageMetadata,
        onRequestHistory: onRequestHistory,
        onOsToolConfirmation: onOsToolConfirmation,
        acpCancellationToken: acpCancellationToken,
        attachments: attachments,
        existingUserMessage: existingUserMessage,
        userMessageId: userMessageId,
        instructionName: instructionName,
        onReconnecting: onReconnecting,
        foldProgressContent: foldProgressContent,
        extraTools: extraTools,
        deferredTurn: deferredTurn,
        onHostQueued: onHostQueued,
        allowTurnRecovery: allowTurnRecovery,
      );

  /// 主机会话队列里的一条开始出字：把先前挂起的 ActiveTask 提成当前任务，
  /// 停止按钮 / 「输入中」/ reattach 才有对象可指。由 ChatController 在
  /// 收到该回合第一个帧时调用。
  void activateDeferredDmTask(String channelId, {String? userMessageId}) =>
      _agentMessagingService.activateDeferredDmTask(
        channelId,
        userMessageId: userMessageId,
      );

  /// 误判空闲的乐观 DM 发送前，暂存上一轮占用的 ActiveTask（见
  /// [AgentMessagingService.stashActiveDmTask]）。
  void stashActiveDmTask(String channelId, {required String userMessageId}) =>
      _agentMessagingService.stashActiveDmTask(
        channelId,
        userMessageId: userMessageId,
      );

  /// 主机回 `session_ack{queued}`：把这一条挪进挂起表并还原上一轮任务。
  void deferQueuedAndRestoreActiveDmTask(
    String channelId, {
    required String userMessageId,
  }) =>
      _agentMessagingService.deferQueuedAndRestoreActiveDmTask(
        channelId,
        userMessageId: userMessageId,
      );

  /// 队列拒收 / 发送失败：只还原上一轮的 ActiveTask，不挂起被拒的这一条。
  void restoreStashedActiveDmTask(
    String channelId, {
    required String userMessageId,
  }) =>
      _agentMessagingService.restoreStashedActiveDmTask(
        channelId,
        userMessageId: userMessageId,
      );

  /// 本回合没有走 queued 分支：丢掉发送前的暂存引用。
  void discardStashedActiveDmTask(
    String channelId, {
    required String userMessageId,
  }) =>
      _agentMessagingService.discardStashedActiveDmTask(
        channelId,
        userMessageId: userMessageId,
      );

  /// Returns an interactive-connection handle for [agent] — a
  /// [PeerAcpConnection] shim for peer agents. Callers that only need
  /// `submitResponse` / `isConnected` (the interactive-response path) use this
  /// so they don't branch on protocol. 直连 ACP 退役后只剩 peer 这条来源。
  final Map<String, PeerAcpConnection> _peerInteractiveConns = {};
  AcpInteractiveConnection? getInteractiveConnection(RemoteAgent agent) {
    if (agent.protocol != ProtocolType.peer) return null;
    final peerId = agent.sourcePeerId;
    if (peerId == null) return null;
    return _peerInteractiveConns.putIfAbsent(
      agent.id,
      () => PeerAcpConnection(agentId: agent.id, peerId: peerId),
    );
  }

  /// 任何来源拿到新鲜斜杠指令表时调它，灌进进程内快照供 "/" 面板读取。
  ///
  /// 以前挂在 `ACPAgentConnection` 上（直连 ACP 退役前的中转），现在由
  /// [ChatService] 自持——peer 侧的预取直接调这里。
  static void Function(String agentId, List<SlashCommandInfo> commands)?
      slashCommandsSnapshotHook;

  /// Update the cached slash-command snapshot for [agentId].
  ///
  /// Called by any transport that receives `agent.commands.changed`
  /// or a fresh `agent.commands.list` response — including short-lived
  /// health-check connections that dispose before the user sees the chat
  /// screen. The `/` palette can read from here via
  /// [getSlashCommandsSnapshot] to populate before the persistent
  /// connection is established.
  void cacheSlashCommandsSnapshot(
      String agentId, List<SlashCommandInfo> commands) {
    _slashCommandsSnapshot[agentId] = List.unmodifiable(commands);
  }

  /// Read the cached slash-command snapshot for [agentId], or an empty list.
  List<SlashCommandInfo> getSlashCommandsSnapshot(String agentId) =>
      _slashCommandsSnapshot[agentId] ?? const [];

  /// Send additional history to agent as a supplement after REQUEST_HISTORY.
  /// Returns the agent's re-answer message, or null if no more history is
  /// available.  The caller receives `actualSentCount` via the returned
  /// [HistorySupplementResult] so it can update its offset correctly.
  Future<HistorySupplementResult?> sendHistorySupplement({
    required RemoteAgent agent,
    required String sessionId,
    required String requestId,
    required String originalQuestion,
    required int offset,
    required int batchSize,
    void Function(String chunk)? onStreamChunk,
    void Function(Map<String, dynamic>)? onRequestHistory,
    ACPCancellationToken? acpCancellationToken,
  }) async {
    // 1. Load ALL messages from DB so we can slice correctly.
    //    `offset` = number of most-recent messages already sent to agent.
    //    We want the `batchSize` messages right before those.
    final allMessages =
        await loadChannelMessages(sessionId, limit: offset + batchSize);
    // allMessages is sorted by time ascending
    final total = allMessages.length;

    // Already-sent region: the last `offset` messages (may be fewer if total < offset)
    final sentStart = (total - offset).clamp(0, total);
    // New region: up to `batchSize` messages before the already-sent ones
    final newStart = (sentStart - batchSize).clamp(0, total);
    final newEnd = sentStart;

    if (newStart >= newEnd) return null; // no more history

    final additionalMessages = allMessages.sublist(newStart, newEnd);
    final chatHistory = additionalMessages
        .where((m) =>
            m.type == MessageType.text && ChatHistoryContent.shouldReplay(m))
        .map((m) {
      return {
        'role': m.from.isAgent ? 'assistant' : 'user',
        'content': ChatHistoryContent.replayContent(m),
      };
    }).toList();

    if (chatHistory.isEmpty) return null;

    if (agent.isLocal) {
      return await _sendHistorySupplementViaLocal(
        agent: agent,
        sessionId: sessionId,
        chatHistory: chatHistory,
        originalQuestion: originalQuestion,
        onStreamChunk: onStreamChunk,
        onRequestHistory: onRequestHistory,
        acpCancellationToken: acpCancellationToken,
      );
    }

    // 历史补充是「主机向 App 要更早的聊天记录」的应答，只有本地 LLM 路径会
    // 触发（local_llm_handler.dart:501）。peer agent 的 transcript 在主机上，
    // 主机不会向 App 要 —— 直连 ACP 退役后这条路径没有对端，直接返回。
    return null;
  }

  /// Local-LLM re-answer after the user approved a history supplement.
  Future<HistorySupplementResult?> _sendHistorySupplementViaLocal({
    required RemoteAgent agent,
    required String sessionId,
    required List<Map<String, String>> chatHistory,
    required String originalQuestion,
    void Function(String chunk)? onStreamChunk,
    void Function(Map<String, dynamic>)? onRequestHistory,
    ACPCancellationToken? acpCancellationToken,
  }) async {
    return null;
  }

  /// Submit action confirmation response
  /// Updates the original message's metadata and sends a new request to the agent.
  /// When confirmationContext is "mac_tool", the response is sent via
  /// connection.submitResponse() (in-band) rather than creating a new chat message.
  Future<Message?> submitActionConfirmationResponse({
    required Message originalMessage,
    required String confirmationId,
    required String selectedActionId,
    required String selectedActionLabel,
    required RemoteAgent agent,
    required String userId,
    required String userName,
    String? channelId,
    String? confirmationContext,
    void Function(String chunk)? onStreamChunk,
    ACPCancellationToken? acpCancellationToken,
  }) async {
    LoggerService().debug(
        'Submitting action confirmation: id=$confirmationId, action=$selectedActionId ($selectedActionLabel), context=$confirmationContext',
        tag: 'ChatService');
    if (confirmationContext == 'peer') {
      LoggerService().info(
        'submitActionConfirmationResponse (peer): confirmationId=$confirmationId '
        'actionId=$selectedActionId channelId=$channelId '
        'msgId=${originalMessage.id}',
        tag: 'PeerApproval',
      );
    }

    // Update original message's metadata in DB
    final updatedMetadata =
        Map<String, dynamic>.from(originalMessage.metadata ?? {});
    final actionConfirmation = Map<String, dynamic>.from(
      updatedMetadata['action_confirmation'] as Map<String, dynamic>? ?? {},
    );
    actionConfirmation['selected_action_id'] = selectedActionId;
    actionConfirmation['selected_at'] = DateTime.now().millisecondsSinceEpoch;
    updatedMetadata['action_confirmation'] = actionConfirmation;

    await _databaseService.updateMessage(
      messageId: originalMessage.id,
      content: originalMessage.content,
      metadata: updatedMetadata,
    );

    // Async-confirmation agents (Phase 1) don't keep the SDK turn alive
    // waiting for the user's tap — `canUseTool` already returned `deny` and
    // `task.completed` fired seconds after the confirmation was emitted. So
    // `submitResponse` is a dead end (the agent's `pendingResponses` map is
    // empty for this confirmation_id). Route these agents through a fresh
    // `agent.chat` whose body contains an "allow" / "deny" keyword — the
    // agent's `onChat` will match the persisted `PendingMarker`, populate
    // `ApprovalCache`, and `--resume` the SDK session to actually execute
    // the tool (or acknowledge denial).
    //
    // Same path is taken when there's no live connection: we fall back to
    // sending a chat message, which also auto-reconnects through the
    // regular retry/backoff in `_getOrCreateACPConnectionWithRetry`.
    // Unified interactive-connection handle: the real ACP connection if live,
    // or a PeerAcpConnection shim for peer agents. submitResponse routes to
    // the right transport either way — no per-protocol branch here.
    final connection = getInteractiveConnection(agent);
    final isAsyncAgent = connection?.supportsAsyncConfirmation ?? false;

    if (connection != null &&
        !isAsyncAgent &&
        (connection.isConnected || agent.isPeerAgent)) {
      // Legacy blocking agents (and peer-relayed approvals, which are also
      // in-band): keep the in-band submitResponse path so the single
      // outstanding `canUseTool` / `waitForResponse` unblocks without
      // spinning up a second task.
      final activeTask = getActiveTask(channelId ?? '');
      final taskId = activeTask?.taskId ?? '';
      await connection.submitResponse(
        taskId: taskId,
        responseType: 'action_confirmation',
        responseData: {
          'confirmation_id': confirmationId,
          'selected_action_id': selectedActionId,
          'selected_action_label': selectedActionLabel,
          // 作答时所在会话：PeerAcpConnection 把它放进 agent_approval_resp，
          // 主机用它拒绝「在 A 会话点 B 会话的卡」。
          if (channelId != null && channelId.isNotEmpty)
            'host_channel_id': hostSessionIdForChannel(channelId),
        },
      );
      // Peer in-band: also record the verdict on the live task's metadata.
      // The DB write above targets the (possibly already-gone) streaming
      // bubble id, while the final persisted message is built from this
      // task's metadata — without this, reloading the channel revives the
      // card as an unanswered one and tapping it again is a no-op.
      if (confirmationContext == 'peer' && activeTask != null) {
        final acRaw = activeTask.metadata?['action_confirmation'];
        if (acRaw is Map && acRaw['confirmation_id'] == confirmationId) {
          final ac = Map<String, dynamic>.from(acRaw);
          ac['selected_action_id'] = selectedActionId;
          ac['selected_action_label'] = selectedActionLabel;
          ac['selected_at'] = DateTime.now().millisecondsSinceEpoch;
          final merged = Map<String, dynamic>.from(activeTask.metadata ?? {});
          merged['action_confirmation'] = ac;
          activeTask.metadata = merged;
        }
      }
      LoggerService().debug(
        'Sent action confirmation via submitResponse '
        '(context=$confirmationContext, taskId=$taskId)',
        tag: 'ChatService',
      );
      return null; // No new message created for in-band confirmations
    }

    // Async-confirmation path (or no-connection fallback): issue a new chat
    // message that mirrors the user's tap. The message content is a short
    // verdict sentence that both (a) the keyword classifier picks up as
    // allow/deny and (b) makes sense as a visible user message in the
    // channel — just like a form submission's summary line.
    final verdictContent = 'Selected action: $selectedActionLabel';
    LoggerService().debug(
      'Sending action confirmation as chat message '
      '(isAsyncAgent=$isAsyncAgent, confirmationId=$confirmationId): $verdictContent',
      tag: 'ChatService',
    );
    return await sendMessageToAgent(
      content: verdictContent,
      agent: agent,
      userId: userId,
      userName: userName,
      channelId: channelId,
      onStreamChunk: onStreamChunk,
      acpCancellationToken: acpCancellationToken,
    );
  }

  /// Submit single-select or multi-select response
  /// Updates the original message's metadata in DB and sends a new request to the agent
  Future<Message?> submitSelectResponse({
    required Message originalMessage,
    required String metadataKey,
    required Map<String, dynamic> selectedData,
    required String responseText,
    required RemoteAgent agent,
    required String userId,
    required String userName,
    String? channelId,
    void Function(String chunk)? onStreamChunk,
    ACPCancellationToken? acpCancellationToken,
  }) async {
    LoggerService().debug(
        'Submitting select response ($metadataKey): $responseText',
        tag: 'ChatService');

    // Update original message's metadata in DB
    final updatedMetadata =
        Map<String, dynamic>.from(originalMessage.metadata ?? {});
    final selectMeta = Map<String, dynamic>.from(
      updatedMetadata[metadataKey] as Map<String, dynamic>? ?? {},
    );
    selectMeta.addAll(selectedData);
    selectMeta['selected_at'] = DateTime.now().millisecondsSinceEpoch;
    updatedMetadata[metadataKey] = selectMeta;

    await _databaseService.updateMessage(
      messageId: originalMessage.id,
      content: originalMessage.content,
      metadata: updatedMetadata,
    );

    // Send the selection as a new message to the agent
    return await sendMessageToAgent(
      content: responseText,
      agent: agent,
      userId: userId,
      userName: userName,
      channelId: channelId,
      onStreamChunk: onStreamChunk,
      acpCancellationToken: acpCancellationToken,
    );
  }

  /// Save message to agent channel.
  ///
  /// [channelId] should always be provided to ensure messages are saved to the
  /// correct session. The deterministic fallback is only used as a last resort
  /// for backward compatibility.
  Future<void> _saveMessageToChannel(Message message, String agentId,
      {String? channelId}) async {
    // Use provided channelId; fall back to the active session for this
    // user-agent pair so we don't accidentally save into the wrong session.
    final effectiveChannelId = channelId ??
        await (() async {
          final otherPartyId = message.from.id == agentId
              ? (message.to?.id ?? message.from.id)
              : message.from.id;
          // Prefer the most recently active session over the deterministic channel
          final activeChannel =
              await getLatestActiveChannelId(otherPartyId, agentId);
          if (activeChannel != null) return activeChannel;
          return generateChannelId(otherPartyId, agentId);
        })();

    // Check if channel exists
    final existingChannel =
        await _databaseService.getChannelById(effectiveChannelId);

    if (existingChannel == null) {
      // Create channel if it doesn't exist
      final channel = Channel.withMemberIds(
        id: effectiveChannelId,
        name:
            'Chat with ${message.from.type == 'user' ? agentId : message.from.name}',
        type: 'dm',
        memberIds: [message.from.id, agentId],
        isPrivate: true,
      );
      await _databaseService.createChannel(channel, message.from.id);
    }

    // 会话有内容了就不再是「本机刚建的空会话」，主机那边接下来就会有记录。
    // 这里是所有写库路径的收口，放这儿比放在发送入口覆盖得全。
    _freshLocalChannels.clear(effectiveChannelId);

    // Save message to database
    await _databaseService.createMessage(
      id: message.id,
      channelId: effectiveChannelId,
      senderId: message.from.id,
      senderType: message.from.type,
      senderName: message.from.name,
      content: message.content,
      messageType: message.type.toString().split('.').last,
      replyToId: message.replyTo,
      metadata: message.metadata,
    );

    // Update channel's updated_at so HomeScreen shows the correct active session
    await _databaseService.touchChannelUpdatedAt(effectiveChannelId);

    // 用户自己发送的消息直接标记为已读
    if (message.from.type == 'user') {
      await _databaseService.markMessageAsRead(message.id);
    }

    // Notify listeners
    _notifyChannelUpdate(effectiveChannelId);

    // Fire a local notification for non-user messages
    if (message.from.type != 'user') {
      _maybeShowNotification(
        channelId: effectiveChannelId,
        senderId: message.from.id,
        senderName: message.from.name,
        content: message.content,
      );
    }
  }

  /// Load message history for an agent.
  /// Uses the most recently active session instead of a deterministic channel
  /// to ensure messages from different sessions stay isolated.
  Future<List<Message>> loadMessageHistory({
    required String agentId,
    required String userId,
    int limit = 100,
  }) async {
    final activeChannelId =
        await _databaseService.getLatestActiveChannelForUserAndAgent(
      userId,
      agentId,
    );
    final channelId =
        activeChannelId ?? _historyService.generateChannelId(userId, agentId);
    return loadChannelMessages(channelId, limit: limit);
  }

  /// 只读本机库。主机回答 `pouch_chat_read` 时用这条，避免再按客户端转一跳。
  Future<List<Message>> loadLocalChannelMessages(String channelId,
          {int limit = 100}) =>
      _historyService.loadChannelMessages(channelId, limit: limit);

  Future<List<Message>> loadLocalOlderChannelMessages(
    String channelId, {
    required String beforeCreatedAt,
    int limit = 50,
  }) =>
      _historyService.loadOlderChannelMessages(
        channelId,
        beforeCreatedAt: beforeCreatedAt,
        limit: limit,
      );

  Future<List<Message>> loadLocalChannelMessagesIncluding(
    String channelId,
    String messageId, {
    int paddingAfter = 30,
  }) =>
      _historyService.loadChannelMessagesIncluding(
        channelId,
        messageId,
        paddingAfter: paddingAfter,
      );

  Future<Message?> loadLocalMessageById(String messageId) =>
      _historyService.getMessageById(messageId);

  Future<int> countLocalChannelMessages(String channelId) =>
      _historyService.countChannelMessages(channelId);

  /// Load messages from a channel。本机读本地库，客户端向储物袋主机要同一页。
  Future<List<Message>> loadChannelMessages(String channelId,
          {int limit = 100}) =>
      _readMessages(channelId, op: 'messages', limit: limit);

  /// Load messages older than [beforeCreatedAt] for upward pagination.
  Future<List<Message>> loadOlderChannelMessages(
    String channelId, {
    required String beforeCreatedAt,
    int limit = 50,
  }) =>
      _readMessages(
        channelId,
        op: 'older',
        limit: limit,
        beforeCreatedAt: beforeCreatedAt,
      );

  /// Total message rows in a channel.
  Future<int> countChannelMessages(String channelId) async {
    final local = await _historyService.countChannelMessages(channelId);
    try {
      final route = await PouchTurnRelay.currentRoute();
      if (route.runLocal) return local;
      final body = await PouchTurnRelay.instance
          .readChat(
            hostPeerId: route.hostPeerId!,
            op: 'count',
            channelId: channelId,
          )
          .timeout(const Duration(seconds: 8));
      final remote = body.count ?? 0;
      return remote > local ? remote : local;
    } catch (_) {
      return local;
    }
  }

  /// 主机上的同一页。本机就是主机、没登录、或请求失败时返回 null，调用方留本机记录。
  Future<List<Message>?> readHostChannelMessages({
    required String channelId,
    String op = 'messages',
    int limit = 100,
    String? beforeCreatedAt,
    String? messageId,
    bool compact = false,
  }) async {
    try {
      final route = await PouchTurnRelay.currentRoute();
      if (route.runLocal) return null;
      final body = await PouchTurnRelay.instance
          .readChat(
            hostPeerId: route.hostPeerId!,
            op: op,
            channelId: channelId,
            limit: limit,
            beforeCreatedAt: beforeCreatedAt,
            messageId: messageId,
            compact: compact,
          )
          .timeout(const Duration(seconds: 8));
      return body.messages;
    } catch (_) {
      return null;
    }
  }

  Future<List<Message>> _readMessages(
    String channelId, {
    required String op,
    int limit = 100,
    String? beforeCreatedAt,
  }) async {
    final local = op == 'older'
        ? await loadLocalOlderChannelMessages(
            channelId,
            beforeCreatedAt: beforeCreatedAt ?? '',
            limit: limit,
          )
        : await loadLocalChannelMessages(channelId, limit: limit);
    final host = await readHostChannelMessages(
      channelId: channelId,
      op: op,
      limit: limit,
      beforeCreatedAt: beforeCreatedAt,
    );
    if (host == null || host.isEmpty) return local;
    // 会话列表仍读本机库。主机上的聊天日志是后加的，旧记录只在本机。
    // 主机没有这一页时用本机的，两边都有时按 id 合并。
    return mergeHostAndLocalMessages(local, host);
  }

  /// Load recent messages sufficient to include [messageId] for scroll-to-search.
  Future<List<Message>> loadChannelMessagesIncluding(
    String channelId,
    String messageId, {
    int paddingAfter = 30,
  }) async {
    final local = await _historyService.loadChannelMessagesIncluding(
      channelId,
      messageId,
      paddingAfter: paddingAfter,
    );
    try {
      final route = await PouchTurnRelay.currentRoute();
      if (route.runLocal) return local;
      final body = await PouchTurnRelay.instance
          .readChat(
            hostPeerId: route.hostPeerId!,
            op: 'including',
            channelId: channelId,
            limit: paddingAfter,
            messageId: messageId,
          )
          .timeout(const Duration(seconds: 8));
      return mergeHostAndLocalMessages(local, body.messages);
    } catch (_) {
      return local;
    }
  }

  /// Get channel ID for user-agent conversation
  String generateChannelId(String userId, String agentId) =>
      _sessionService.generateChannelId(userId, agentId);

  /// Notify channel update
  ///
  /// 群聊一回合内每个成员消息写库都会调用一次；消费端（reconcile）是
  /// 全量重拉，没必要每条跑一遍。这里对同一 channel 做 150ms 尾除去抖，
  /// 爆发写库合并为一次刷新。终态路径（回合完成、审批落库）需要立即刷
  /// 的用 [notifyChannelUpdateNow]。
  void _notifyChannelUpdate(String channelId) {
    _channelUpdateDebounceTimers?[channelId]?.cancel();
    (_channelUpdateDebounceTimers ??= {})[channelId] =
        Timer(const Duration(milliseconds: 150), () {
      _channelUpdateDebounceTimers?.remove(channelId);
      _emitChannelUpdate(channelId);
    });
  }

  /// 立即刷新，绕过去抖（清掉该频道挂起的 timer，避免重复发射）。
  void notifyChannelUpdateNow(String channelId) {
    _channelUpdateDebounceTimers?[channelId]?.cancel();
    _channelUpdateDebounceTimers?.remove(channelId);
    _emitChannelUpdate(channelId);
  }

  void _emitChannelUpdate(String channelId) {
    if (!_messageControllers.containsKey(channelId)) {
      _messageControllers[channelId] =
          StreamController<List<Message>>.broadcast();
    }
    final controller = _messageControllers[channelId];
    if (controller != null && !controller.isClosed) {
      controller.add([]);
    }
  }

  /// Public alias for external callers (e.g. ACPServerService) that need to
  /// trigger a UI refresh after writing messages directly to the database.
  void notifyChannelUpdate(String channelId) => _notifyChannelUpdate(channelId);

  /// 1:1 agent 回合终态广播（最终消息已落库）。
  /// 供 DispatchService 闭环派发任务；UI 不应消费此流。
  Stream<AgentTaskCompletion> get agentTaskCompletionStream =>
      _agentMessagingService.completionStream;

  /// 保存本地生成的消息（如派发状态/结果消息）并通知频道监听者。
  Future<void> saveLocalMessage(Message message, String agentId,
          {String? channelId}) =>
      _saveMessageToChannel(message, agentId, channelId: channelId);

  /// 该频道当前是否有未完成的 1:1 任务（用于编排方避让并发冲突）。
  bool isChannelBusy(String channelId) {
    final task = _activeTasks[channelId];
    return task != null && !task.isComplete;
  }

  /// Handle an inbound `ui.fileMessage` notification from a remote Agent
  /// (delivered via [ACPServerService.onFileMessage]).
  ///
  /// Persists the file/image message and fires a local notification through
  /// the unified [_saveMessageToChannel] write path, so inbound file messages
  /// share the same channel-creation / ordering / notification behaviour as
  /// every other agent message instead of writing to the DB directly.
  Future<void> handleInboundFileMessage(
    String agentId,
    String agentName,
    Map<String, dynamic> params,
  ) async {
    try {
      final url = params['url'] as String?;
      final filename = params['filename'] as String?;
      final mimeType = params['mime_type'] as String?;
      final size = params['size'] as int?;
      final thumbnailBase64 = params['thumbnail_base64'] as String?;
      final fileId = params['file_id'] as String?;

      // 需要至少有 url 或 file_id 之一
      if ((url == null || url.isEmpty) && (fileId == null || fileId.isEmpty)) {
        LoggerService().warning(
          'ui.fileMessage missing url and file_id from $agentName',
          tag: 'ChatService',
        );
        return;
      }

      // 从 HTTP url 路径中提取 file_id（兼容 http://host/files/{id} 格式）
      String? resolvedFileId = fileId;
      if (resolvedFileId == null && url != null && url.isNotEmpty) {
        try {
          final uri = Uri.parse(url);
          if (uri.pathSegments.length >= 2 &&
              uri.pathSegments[uri.pathSegments.length - 2] == 'files') {
            resolvedFileId = uri.pathSegments.last;
          }
        } catch (_) {}
      }

      final isImage = mimeType != null && mimeType.startsWith('image/');
      final msgType = isImage ? MessageType.image : MessageType.file;

      // pouch:// 引用已在本机储物袋中，无需下载；http / file_id 才需要 pending。
      final isStoreUri = url != null && isPouchUri(url);
      final metadata = <String, dynamic>{
        'name': filename ?? 'file',
        'type': mimeType ?? 'application/octet-stream',
        'size': size ?? 0,
        'download_status': isStoreUri ? 'completed' : 'pending',
      };
      if (url != null && url.isNotEmpty) {
        metadata['source_url'] = url;
        if (isStoreUri) metadata['pouch_uri'] = url;
      }
      if (resolvedFileId != null) metadata['file_id'] = resolvedFileId;
      if (thumbnailBase64 != null && thumbnailBase64.isNotEmpty) {
        metadata['thumbnail_base64'] = thumbnailBase64;
      }

      // Agent 产物只给 pouch:// 引用时，向储物袋取真实大小用于展示。
      if (isStoreUri && (size == null || size == 0)) {
        try {
          final realSize = await StoreUriReader.instance.sizeOf(url);
          metadata['size'] = realSize;
        } catch (_) {
          // 大小拿不到就保持 0，气泡会再尝试懒解析。
        }
      }

      final channelId = params['channel_id'] as String? ?? '';
      final content = isImage
          ? '[Image: ${filename ?? "image"}]'
          : '[File: ${filename ?? "file"}]';

      final message = Message(
        id: 'file_${DateTime.now().millisecondsSinceEpoch}',
        channelId: channelId,
        from: MessageFrom(id: agentId, type: 'agent', name: agentName),
        type: msgType,
        content: content,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        metadata: metadata,
      );

      await _saveMessageToChannel(message, agentId, channelId: channelId);
      LoggerService().info(
        'Inbound file message saved (pending) from $agentName: ${filename ?? "file"}',
        tag: 'ChatService',
      );
    } catch (e) {
      LoggerService().error('Failed to handle inbound file message',
          tag: 'ChatService', error: e);
    }
  }

  /// Show a local notification if conditions are met.
  void _maybeShowNotification({
    required String channelId,
    required String senderId,
    required String senderName,
    required String content,
  }) {
    final provider = _notificationProvider;
    if (provider == null) return;
    if (!provider.shouldNotify(senderId)) return;
    if (AppLifecycleService().shouldSuppressNotification(channelId)) return;

    final body = provider.showPreview
        ? content
        : (ChatNavigationService
                .instance.l10nOrNull?.chat_notificationPreviewOff ??
            'New message');
    NotificationService().showNotification(
      id: channelId.hashCode,
      title: senderName,
      body: body,
      playSound: provider.soundEnabled,
      // 点击要能回到这条消息所在的会话，否则通知点了没反应。
      payload: ChatMessageNotification.payloadFor(channelId),
    );
  }

  /// Delete chat history for an agent.
  /// Deletes the most recently active session, not just the deterministic channel.
  Future<void> deleteChatHistory({
    required String agentId,
    required String userId,
  }) =>
      _historyService.deleteChatHistory(agentId: agentId, userId: userId);

  /// Delete a single message
  Future<void> deleteMessage(String messageId) =>
      _historyService.deleteMessage(messageId);

  /// Create a new session (channel) for user-agent conversation
  Future<String> createNewSession({
    required String userId,
    required String userName,
    required String agentId,
    required String agentName,
  }) async {
    final channelId = await _sessionService.createNewSession(
      userId: userId,
      userName: userName,
      agentId: agentId,
      agentName: agentName,
    );
    // 先标成本机新会话。主机登记成功后会清掉，登记上之前进页不必白跑历史回读。
    _freshLocalChannels.mark(channelId);
    return channelId;
  }

  /// 这条空会话已经在主机上了，之后按普通会话回读。
  void forgetFreshLocalChannel(String channelId) {
    _freshLocalChannels.clear(channelId);
  }

  /// 刚在主机上创建出新 Agent 实例时，它的默认确定性单聊会话在主机上一定还没有记录。
  void markFreshLocalChannel(String channelId) {
    _freshLocalChannels.mark(channelId);
  }

  /// 这条会话是不是「本机刚建、还没往主机发过东西」。
  ///
  /// 只认 [createNewSession] 显式标过的 id：本机没有 channel 行**不**等于主机
  /// 没有记录（确定性 id 的老会话可能带着主机历史）。见
  /// [FreshLocalChannelRegistry]。
  bool isFreshLocalChannel(String channelId) =>
      _freshLocalChannels.isFresh(channelId);

  /// 分叉会话：复制 [sourceChannelId] 的全部消息与工具执行历史到新会话，
  /// 返回新会话 channelId。
  ///
  /// - DM：生成一个独立的新会话（解除 group/She 绑定，避免继承只读语义）。
  /// - 群组：复用 [GroupSessionService.createNewGroupSession] 生成新子会话
  ///   （自动创建成员 DM 与群工作空间），再复制群 channel 自身消息。
  Future<String> forkSession({
    required String sourceChannelId,
    required String userId,
    required String userName,
    String? agentId,
    String? agentName,
    bool isGroup = false,
  }) async {
    final source = await _databaseService.getChannelById(sourceChannelId);
    if (source == null) throw Exception('Channel not found: $sourceChannelId');

    final newChannelId = isGroup
        ? await _groupSessionService.createNewGroupSession(
            channelId: sourceChannelId,
            userId: userId,
          )
        : await _forkDmChannel(source, userId, agentId);

    await _copyChannelData(
      sourceChannelId: sourceChannelId,
      newChannelId: newChannelId,
    );
    return newChannelId;
  }

  /// 复制会话到另一个 agent：在 [targetAgentId] 下新建一条 DM 会话，把源会话
  /// 的消息与工具执行历史搬过去，返回新会话 channelId。源会话保持不变。
  ///
  /// 与 [forkSession] 唯一的区别是归属 agent：分叉留在同一 agent 下，复制到
  /// 则换 agent（新会话成员 = 用户 + 目标 agent）。同样不带 group/She 绑定
  /// 标记，副本不继承「群绑定 / She 中转」的只读语义。
  Future<String> copySessionToAgent({
    required String sourceChannelId,
    required String userId,
    required String targetAgentId,
  }) async {
    final source = await _databaseService.getChannelById(sourceChannelId);
    if (source == null) throw Exception('Channel not found: $sourceChannelId');

    final ids = [userId, targetAgentId]..sort();
    final newChannelId =
        'dm_${ids.join('_')}_${DateTime.now().millisecondsSinceEpoch}';
    final now = DateTime.now().millisecondsSinceEpoch;

    final channel = Channel(
      id: newChannelId,
      name: source.name,
      type: 'dm',
      members: [
        ChannelMember(
          id: userId,
          type: 'user',
          role: 'member',
          joinedAt: now,
        ),
        ChannelMember(
          id: targetAgentId,
          type: 'agent',
          role: 'member',
          joinedAt: now,
        ),
      ],
      isPrivate: true,
    );
    await _databaseService.createChannel(channel, userId);

    await _copyChannelData(
      sourceChannelId: sourceChannelId,
      newChannelId: newChannelId,
    );
    return newChannelId;
  }

  /// DM 分叉：按 createNewSession 的时间戳 id 规则生成新 channel。
  Future<String> _forkDmChannel(
    Channel source,
    String userId,
    String? agentId,
  ) async {
    final agentIdForId =
        (source.agentIds.isNotEmpty ? source.agentIds.first : null) ??
            agentId ??
            '';
    final ids = [userId, agentIdForId]..sort();
    final newChannelId =
        'dm_${ids.join('_')}_${DateTime.now().millisecondsSinceEpoch}';

    final channel = Channel(
      id: newChannelId,
      name: source.name,
      type: 'dm',
      members: source.members,
      description: source.description,
      isPrivate: true,
      // 分叉后独立成普通 DM：解除 group/She 绑定，避免继承只读绑定语义。
    );
    await _databaseService.createChannel(channel, userId);
    return newChannelId;
  }

  /// 复制 channel 的消息与工具执行历史（重写 message_id / tool_call_id）。
  ///
  /// 注意：`messages` 在主库（shepaw.db），`tool_executions` 在独立库
  /// （tool_results.db），需分别用各自的 Database 批量写入。
  Future<void> _copyChannelData({
    required String sourceChannelId,
    required String newChannelId,
  }) async {
    final db = await _databaseService.database;

    final messageRows = await hydrateMessageRows(
      db,
      await db.query(
        'messages',
        columns: [messageSafeColumnsSql],
        where: 'channel_id = ?',
        whereArgs: [sourceChannelId],
        orderBy: 'created_at ASC',
      ),
    );
    if (messageRows.isEmpty) return;

    // 旧消息 id → 新消息 id：messages.id 是全局主键，复制必须换新；
    // reply_to_id 用映射重写到新会话内的对应消息。
    final messageIdMap = <String, String>{
      for (final row in messageRows) row['id'] as String: _uuid.v4(),
    };

    final batch = db.batch();
    for (final row in messageRows) {
      final oldReplyTo = row['reply_to_id'] as String?;
      batch.insert(
        'messages',
        capMessageRowForStorage(<String, dynamic>{
          'id': messageIdMap[row['id'] as String]!,
          'channel_id': newChannelId,
          'sender_id': row['sender_id'],
          'sender_type': row['sender_type'],
          'sender_name': row['sender_name'],
          'content': row['content'],
          'message_type': row['message_type'] ?? 'text',
          'metadata': row['metadata'],
          'reply_to_id': oldReplyTo != null ? messageIdMap[oldReplyTo] : null,
          'created_at': row['created_at'],
          'is_read': 1,
        }),
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
    }
    await batch.commit(noResult: true);

    // 工具执行历史：独立库单独批量复制。
    final toolDb = await _toolResultService.database;
    final toolRows = await toolDb.query(
      'tool_executions',
      where: 'channel_id = ?',
      whereArgs: [sourceChannelId],
    );
    if (toolRows.isEmpty) return;

    // tool_call_id 全局唯一（幂等写入用），复制后也要换新。
    final toolCallIdMap = <String, String>{
      for (final row in toolRows) row['tool_call_id'] as String: _uuid.v4(),
    };
    final toolBatch = toolDb.batch();
    for (final row in toolRows) {
      final oldMessageId = row['message_id'] as String;
      toolBatch.insert(
        'tool_executions',
        {
          'id': _uuid.v4(),
          'message_id': messageIdMap[oldMessageId] ?? newChannelId,
          'channel_id': newChannelId,
          'tool_call_id': toolCallIdMap[row['tool_call_id'] as String]!,
          'tool_name': row['tool_name'],
          'arguments': row['arguments'],
          'result_type': row['result_type'],
          'summary': row['summary'],
          'full_result': row['full_result'],
          'status': row['status'],
          'executed_at': row['executed_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    await toolBatch.commit(noResult: true);
  }

  /// Get the most recently active channel ID for a user-agent pair
  Future<String?> getLatestActiveChannelId(String userId, String agentId) =>
      _sessionService.getLatestActiveChannelId(userId, agentId);

  /// Get all sessions (channels) for a specific agent
  Future<List<Channel>> getAgentSessions({required String agentId}) =>
      _sessionService.getAgentSessions(agentId: agentId);

  /// Get a single message by ID, converted to Message object
  Future<Message?> getMessageById(String messageId) async {
    final route = await PouchTurnRelay.currentRoute();
    if (route.runLocal) return _historyService.getMessageById(messageId);
    final body = await PouchTurnRelay.instance.readChat(
      hostPeerId: route.hostPeerId!,
      op: 'one',
      channelId: '',
      messageId: messageId,
    );
    return body.messages.isEmpty ? null : body.messages.first;
  }

  /// Notify group members about a membership change (join/leave).
  ///
  /// Persists a system message, refreshes the UI stream, and sends an ACP
  /// push notification to every connected remote agent still in the group.
  /// Returns the system [Message] so the caller can insert it into the UI.
  ///
  /// After the notification is persisted, the membership change is recorded
  /// for passive context. An admin perception turn is scheduled only when a
  /// departing member still has in-flight work. This never blocks or breaks
  /// the membership operation itself.
  Future<Message> notifyGroupMembershipChange(
    String channelId,
    String memberId,
    String memberName, {
    required bool isJoin,
  }) async {
    final systemMessage =
        await _groupInteractionHandler.notifyGroupMembershipChange(
      channelId,
      memberId,
      memberName,
      isJoin: isJoin,
    );
    _groupMembershipPerceptionScheduler.schedule(
      channelId: channelId,
      memberId: memberId,
      memberName: memberName,
      isJoin: isJoin,
    );
    return systemMessage;
  }

  /// Send a message to a group channel, orchestrating agent responses.
  ///
  /// When [adminAgentId] is set and the user hasn't @mentioned specific agents,
  /// only the admin responds first.  If the admin @mentions other members in its
  /// reply, those members are launched in a second round.  When no admin is set,
  /// all agents respond concurrently (backward-compatible behavior).
  Future<void> sendMessageToGroup({
    required String channelId,
    required String content,
    required String userId,
    required String userName,
    required List<String> agentIds,
    List<String> mentionedAgentIds = const [],
    bool mentionOnlyMode = false,
    String? adminAgentId,
    String? userMessageId,
    String? replyToId,

    /// 引用回复时选中的部分文字（可选）；为空表示引用整条消息。
    String? replyQuoteText,
    Object? instructionName,
    bool flowMode = false,
    Map<String, dynamic>? userMessageMetadata,
    String? continueOrchestrationId,
    List<AttachmentData>? attachments,
    ACPCancellationToken? acpCancellationToken,
    void Function(String agentId, String agentName, String chunk)?
        onStreamChunk,
    void Function(String agentId, String agentName, Map<String, dynamic>)?
        onMessageMetadata,
    void Function(String agentId, String agentName)? onAgentStart,
    void Function(String agentId, String agentName, bool skipped)? onAgentDone,
    void Function()? onAllDone,
    Future<Map<String, dynamic>?> Function(
      String agentId,
      String agentName,
      String interactionType,
      Map<String, dynamic> data,
    )? onInteractionRequest,

    /// 主机 `session_ack{queued}`：误判空闲时让控制器撤回本轮用户气泡。
    /// 可选参数保持 group_task_executor / group_management_service 等旧调用方不变。
    void Function()? onHostQueued,
    bool throwIfBusy = false,
  }) async {
    final route = await PouchTurnRelay.currentRoute();
    if (!route.runLocal) {
      await PouchTurnRelay.instance.forwardGroup(
        hostPeerId: route.hostPeerId!,
        channelId: channelId,
        content: content,
        userId: userId,
        userName: userName,
        userMessageId: userMessageId,
        mentionedAgentIds: mentionedAgentIds,
        replyToId: replyToId,
        replyQuoteText: replyQuoteText,
        instructionName: instructionName,
        attachments: attachments,
        onStreamChunk: onStreamChunk,
        onAgentStart: onAgentStart,
        onAgentDone: onAgentDone,
        onAllDone: onAllDone,
        onMessageMetadata: onMessageMetadata,
        onInteractionRequest: onInteractionRequest,
        onQueued: onHostQueued,
      );
      return;
    }

    // 群编排在 Hub 上。本机只留一条说明，不再跑管理员循环。
    final noticeId = _uuid.v4();
    await _databaseService.createMessage(
      id: noticeId,
      channelId: channelId,
      senderId: 'system',
      senderType: 'system',
      senderName: 'System',
      content: '群编排已经搬到 Hub，这台设备不再编排。',
      messageType: 'system',
    );
    await _databaseService.markMessageAsRead(noticeId);
    notifyChannelUpdate(channelId);
    onAllDone?.call();
    return;
  }

  bool isGroupChannelOrchestrating(String channelId) =>
      _groupOrchestratingChannels.contains(channelId);

  /// 检查群会话的编排恢复状态（`latest.json` 非终态 → 提示中断）。
  ///
  /// 进程被杀重启后，内存编排循环已消亡，但 `shared/orchestration/
  /// <sessionId>/latest.json` 停在非终态。此时发一条系统消息告知用户
  /// 「发消息即可从当前进度继续」——编排上下文都在消息日志里，新一轮
  /// sendMessageToGroup 天然从断点延续。幂等：同一轮次只提示一次
  /// （metadata `orchestration_interrupt` 标记）。
  ///
  /// 切到别的群再回来时循环仍在 [_groupOrchestratingChannels] 里，不算中断。
  Future<bool> maybeNotifyInterruptedOrchestration(String channelId) async {
    try {
      if (isGroupChannelOrchestrating(channelId)) return false;
      final channel = await _databaseService.getChannelById(channelId);
      if (channel == null || !channel.isGroup) return false;
      final ws = GroupWorkspaceService.instance;
      final latest = await ws.readLatestOrchestration(
        groupId: channel.groupFamilyId,
        sessionId: channelId,
      );
      if (latest == null) return false;
      final status = latest['status'] as String? ?? '';
      if (!GroupBackgroundInterrupt.shouldNotifyCrashedOrchestration(
        latestStatus: status,
        liveInMemory: false,
      )) {
        return false;
      }
      final round = latest['round'] as int? ?? 0;

      // 幂等：最近消息已有同轮次提示则跳过（重启重进不重复打扰）。
      final recent = await loadChannelMessages(channelId, limit: 60);
      final alreadyNotified = recent.any((m) =>
          m.from.isSystem &&
          (m.metadata?['orchestration_interrupt'] == round ||
              m.metadata?['group_connection_interrupt'] == true));
      if (alreadyNotified) return false;

      final statusLabel = switch (status) {
        'members_done' => '成员回复已完成、等待管理员汇总',
        'round_complete' => '第 $round 轮已完成',
        _ => '编排进行中',
      };
      // 历史清空守卫：上下文都在消息日志里，「发消息继续」依赖 admin 的
      // 既有回复仍在。历史被清空时提示改为无法恢复，避免误导。
      final hasAgentContext = recent.any((m) => m.from.isAgent);
      final msgId = _uuid.v4();
      await _databaseService.createMessage(
        id: msgId,
        channelId: channelId,
        senderId: 'system',
        senderType: 'system',
        senderName: 'System',
        content: hasAgentContext
            ? '⚠️ 上次任务编排在「$statusLabel」时被中断（应用退出）。'
                '直接发消息即可让管理员从当前进度继续。'
            : '⚠️ 上次任务编排在「$statusLabel」时被中断（应用退出），'
                '且聊天历史已清空，之前的任务上下文可能无法恢复。',
        messageType: 'system',
        metadata: {'orchestration_interrupt': round},
      );
      await _databaseService.markMessageAsRead(msgId);
      _notifyChannelUpdate(channelId);

      // Align with 1:1 retry snackbar: stash the last user message so the
      // controller can offer 「重试」instead of only a static system notice.
      if (hasAgentContext) {
        Message? lastUser;
        for (final m in recent.reversed) {
          if (m.from.isUser) {
            lastUser = m;
            break;
          }
        }
        if (lastUser != null && lastUser.content.trim().isNotEmpty) {
          _lastInterruptedTasks[channelId] = {
            'agentId': '',
            'partialContent': '',
            'userMessageId': lastUser.id,
            'content': lastUser.content,
          };
        }
      }

      return true;
    } catch (e) {
      LoggerService().error(
        'Failed to check interrupted orchestration',
        tag: 'ChatService',
        error: e,
      );
      return false;
    }
  }

  /// Create a new group session with the same members and name as the original group.
  Future<String> createNewGroupSession({
    required String channelId,
    required String userId,
    String? sourceSheChannelId,
  }) async {
    final newChannelId = await _groupSessionService.createNewGroupSession(
      channelId: channelId,
      userId: userId,
      sourceSheChannelId: sourceSheChannelId,
    );
    // 刚建的群会话主机上一定还没有消息，进页时不必白跑一趟历史回读。
    // 第一条消息落库会用 clear 收口（见 _persistMessage 与 registry TTL）。
    _freshLocalChannels.mark(newChannelId);
    return newChannelId;
  }

  /// Ensure a She-bound group session for external She triggers.
  Future<String> ensureSheBoundGroupSession({
    required String channelId,
    required String sheChannelId,
    required String userId,
  }) =>
      _groupSessionService.ensureSheBoundGroupSession(
        channelId: channelId,
        sheChannelId: sheChannelId,
        userId: userId,
      );

  /// Cascade new She-bound group sessions when She opens a new DM.
  Future<List<String>> cascadeSheBoundGroupSessions({
    required String oldSheChannelId,
    required String newSheChannelId,
    required String userId,
  }) =>
      _groupSessionService.cascadeSheBoundGroupSessions(
        oldSheChannelId: oldSheChannelId,
        newSheChannelId: newSheChannelId,
        userId: userId,
      );

  /// Get all sessions for a group (by parentGroupId).
  Future<List<Channel>> getGroupSessions({required String parentGroupId}) =>
      _groupSessionService.getGroupSessions(parentGroupId: parentGroupId);

  /// Clear current group session history: send /reset to all connected agents, delete messages.
  Future<void> clearGroupSessionHistory({
    required String channelId,
    required List<String> agentIds,
  }) =>
      _groupSessionService.clearGroupSessionHistory(
          channelId: channelId, agentIds: agentIds);

  /// Clear all group sessions: send /reset to all connected agents, delete all session messages.
  Future<void> clearAllGroupSessions({
    required String parentGroupId,
    required String currentChannelId,
    required List<String> agentIds,
  }) =>
      _groupSessionService.clearAllGroupSessions(
        parentGroupId: parentGroupId,
        currentChannelId: currentChannelId,
        agentIds: agentIds,
      );

  /// 页面退出时调用，仅关闭 UI 流，ACP 连接保持存活
  void detachUI() {
    for (final timer
        in (_channelUpdateDebounceTimers?.values ?? const <Timer>[])) {
      timer.cancel();
    }
    _channelUpdateDebounceTimers?.clear();
    for (final controller in _messageControllers.values) {
      controller.close();
    }
    _messageControllers.clear();

    // Detach UI callbacks from active tasks but keep them running
    for (final task in _activeTasks.values) {
      task.detachUI();
    }

    // Detach UI callbacks from active group tasks
    for (final agentMap in _activeGroupTasks.values) {
      for (final task in agentMap.values) {
        task.detachUI();
      }
    }
  }

  /// 完整清理（App 退出时调用）
  void dispose() {
    detachUI();

    // L15: 释放感知 scheduler 的 debounce timer，避免一次性实例泄漏。
    _groupMembershipPerceptionScheduler.dispose();
    _groupEventPerceptionScheduler.dispose();
  }
}

class _DeferredEventPerception {
  _DeferredEventPerception({
    required this.agentId,
    required this.events,
    required this.firstDeferredAt,
  });

  final String agentId;
  final List<EventEnvelope> events;
  final DateTime firstDeferredAt;
  Timer? retryTimer;
}

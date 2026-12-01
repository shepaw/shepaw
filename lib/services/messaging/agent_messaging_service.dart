import '../task/acp_task_contract.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:uuid/uuid.dart';
import '../../models/client_device_info.dart';
import '../../models/message.dart';
import '../../models/remote_agent.dart';
import '../../models/attachment_data.dart';
import '../../models/inference_log_entry.dart';
import '../../models/instruction_message.dart';
import '../local_database_service.dart';
import '../task/task_models.dart';
import '../cli_approval_coordinator.dart';
import '../../clis/shepaw/os/os_executor.dart' as os_exec;
import '../inference_log_service.dart';
import '../trace_service.dart';
import '../foreground_task_service.dart';
import '../logger_service.dart';
import '../diagnostic_log_service.dart';
import '../diagnostic_event.dart';
import '../../peer/host_she_turn.dart';
import '../../peer/pouch_roster.dart';
import '../../peer/pouch_turn_relay.dart';
import '../session/session_slash_commands.dart';
import '../../peer/services/peer_agent_client_service.dart';
import '../../peer/services/peer_inflight_turn.dart';
import '../../peer/services/peer_turn_recovery.dart';
import 'message_implicit_prompt.dart';
import 'stream_content_splitter.dart';
import 'streaming_flush_helper.dart';

export 'streaming_flush_helper.dart'
    show kDefaultFlushIntervalMs, kDefaultContentThreshold;

/// Internal sentinel returned by [AgentMessagingService._sendViaACPProtocol]
/// when the agent advertised the `async_confirmation` capability.
///
/// In async mode, `_sendViaACPProtocol` does NOT await `task.completed` — it
/// returns as soon as `sendChatMessage` completes, and relies on callback-
/// driven persistence (the `onTaskCompleted` / `onTaskError` callbacks
/// registered with the connection handle DB save + cleanup themselves).
///
/// `sendMessageToAgent` checks this sentinel and skips the outer DB save +
/// `_activeTasks` cleanup (both already owned by the callbacks).
const _asyncPendingSentinelMetadataKey = '__shepaw_async_pending__';

bool _isAsyncPendingSentinel(Message? m) =>
    m != null && m.metadata?[_asyncPendingSentinelMetadataKey] == true;

final Expando<bool> _dmForegroundReleased = Expando<bool>();

/// 主机 `session_ack{disposition:'rejected', code:'queue_full'}` 的拒收。
///
/// 新链路抛 `QueueFullException`（relay / peer 服务都保留了 `code`）；旧链路
/// 可能直接把带 `code` 字段的主机帧/对象交上来。**只认显式 code**：用户正文、
/// 普通异常 message 里出现「队列已满 / queue_full」时绝不能误判成队列满，
/// 否则失败提示、草稿回填、系统错误气泡都会被错误地吞掉。
bool isQueueFullRejection(Object error) {
  if (error is QueueFullException) return true;
  Object? code;
  if (error is Map) {
    code = error['code'];
  } else {
    try {
      code = (error as dynamic).code as Object?;
    } catch (_) {
      code = null;
    }
  }
  if (code != null && code.toString() == 'queue_full') return true;
  // 老主机把 agent_error 帧拍成字符串时，必须能看到 code 字段本身。
  final text = error.toString();
  return text.contains("'code': 'queue_full'") ||
      text.contains('"code":"queue_full"') ||
      text.contains('"code": "queue_full"') ||
      text.contains('code=queue_full');
}

/// 同一条任务只释放一次前台占用。停止和正常收尾可能叠在一起。
void releaseDmForegroundOnce(
  ActiveTask task,
  void Function(String agentName) releaseForegroundTask,
) {
  if (_dmForegroundReleased[task] == true) return;
  // 先释放、成功后才置位。原来「先置位再调 release」在 release 同步抛错时
  // 会留下「标记已置、计数没减」的死状态：任何补偿路径都过不了幂等检查，
  // Android 前台服务永远停不掉。ForegroundTaskService.releaseTask 的减计数
  // 在首个 await 之前，同步抛错只可能来自测试注入；置位成功即代表已减。
  releaseForegroundTask(task.agentName);
  _dmForegroundReleased[task] = true;
}

/// 收口本次发送自己创建的 ActiveTask。
///
/// 排队模型下后来开跑的回合可能已经把先结束那条从 `_activeTasks` 里挤掉，
/// 所以「谁 acquire 谁 release」必须按**任务对象**记账，不能只看当前表里
/// 挂着谁。漏一次 release，ForegroundTaskService 的引用计数就永远归不了零
/// （Android 前台服务通知 / wakelock 一直不灭）。`releaseDmForegroundOnce`
/// 按任务幂等，两条路径都调也不会重复减。
void finishOwnedDmTask({
  required ActiveTask? owned,
  required ActiveTask? fromMap,
  required void Function(String agentName) releaseForegroundTask,
}) {
  final seen = <ActiveTask>{};
  for (final task in <ActiveTask?>[owned, fromMap]) {
    if (task == null || !seen.add(task)) continue;
    releaseDmForegroundOnce(task, releaseForegroundTask);
    if (!task.dbSaveCompleter.isCompleted) {
      task.dbSaveCompleter.complete();
    }
  }
}

/// 从挂起队列里取走属于 [userMessageId] 的那条。
///
/// 主机会话队列可以在面板里重排，出队顺序未必等于发送顺序；按 FIFO
/// `removeAt(0)` 会把别的回合的 ActiveTask 提成当前任务。
ActiveTask? takeDeferredDmTask(List<ActiveTask> held, String? userMessageId) {
  if (held.isEmpty) return null;
  final index = userMessageId == null
      ? 0
      : held.indexWhere((task) => task.userMessageId == userMessageId);
  if (index < 0) return null;
  return held.removeAt(index);
}

/// 只从活跃表摘掉属于本次发送的任务；恢复出来的 inflight 任务
/// `userMessageId` 可能是空串，不能把它当成「任何回合都匹配」。
ActiveTask? takeOwnedDmTask(
  Map<String, ActiveTask> activeTasks,
  String channelId,
  String? userMessageId,
) {
  final current = activeTasks[channelId];
  if (current == null) return null;
  if (userMessageId != null && current.userMessageId != userMessageId) {
    return null;
  }
  return activeTasks.remove(channelId);
}

/// 卸下一条已经结束的 1:1 回合，并通知列表刷新「输入中 / 思考中」。
///
/// 储物袋把惜宝回合转发到主机时，任务会登记进 [activeTasks]，列表据此显示
/// 输入中。回合返回后如果只把 [ActiveTask.isComplete] 标上、不从这张表拿掉、
/// 也不调用 [updateTypingAgentIds]，列表会一直停在输入中。
///
/// 频道上如果已经换了更新的任务，只收掉 [task] 自己，不动后来的那条。
/// 任务若已被标成结束（例如用户停止），不再重复触发 [ActiveTask.onTaskFinished]。
void releaseTrackedDmTask({
  required Map<String, ActiveTask> activeTasks,
  required String channelId,
  required ActiveTask task,
  required void Function() updateTypingAgentIds,
  required void Function(String agentName) releaseForegroundTask,
}) {
  final alreadyComplete = task.isComplete;
  task.isComplete = true;
  if (identical(activeTasks[channelId], task)) {
    activeTasks.remove(channelId);
  }
  // 每一步单独隔离：ValueNotifier 的 listener 或平台通道偶发抛错时，绝不能
  // 跳过后面的前台释放 / completer / UI 收尾，留下「任务已摘表但计数没归零」
  // 的半释放态——那正是本需求要消灭的状态。
  try {
    updateTypingAgentIds();
  } catch (e) {
    LoggerService().warning('update typing on DM settle failed: $e',
        tag: 'AgentMessagingService');
  }
  try {
    releaseDmForegroundOnce(task, releaseForegroundTask);
  } catch (e) {
    LoggerService().warning('release foreground on DM settle failed: $e',
        tag: 'AgentMessagingService');
  }
  if (!task.dbSaveCompleter.isCompleted) {
    try {
      task.dbSaveCompleter.complete();
    } catch (e) {
      LoggerService().warning('complete dbSave on DM settle failed: $e',
          tag: 'AgentMessagingService');
    }
  }
  if (alreadyComplete) return;
  final finished = task.onTaskFinished;
  task.onTaskFinished = null;
  try {
    finished?.call();
  } catch (e) {
    LoggerService().warning('onTaskFinished on DM settle failed: $e',
        tag: 'AgentMessagingService');
  }
}

/// 单个 1:1 agent 回合的终态。
enum AgentTaskOutcome { completed, error, stopped }

/// 1:1 agent 回合到达终态（最终消息已持久化）后的广播载荷。
///
/// 供 [DispatchService] 之类的编排方闭环使用；UI 仍走
/// ActiveTask / dbSaveCompleter，不应消费此流。
class AgentTaskCompletion {
  final String channelId;
  final String agentId;
  final String agentName;

  /// 最终消息；纯发送失败（未产生回复）时为 null。
  /// 其 `replyTo` 指向触发本回合的用户消息 id，可用于精确归因。
  final Message? finalMessage;
  final AgentTaskOutcome outcome;
  final String? errorMessage;

  const AgentTaskCompletion({
    required this.channelId,
    required this.agentId,
    required this.agentName,
    required this.outcome,
    this.finalMessage,
    this.errorMessage,
  });
}

/// Handles sending messages to individual (non-group) agents.
///
/// Extracted from [ChatService] to isolate the 1:1 agent messaging paths:
/// ACP WebSocket, generic HTTP, and local LLM (single-round and multi-round).
class AgentMessagingService {
  final LocalDatabaseService _db;
  final Uuid _uuid;
  final Map<String, ActiveTask> _activeTasks;
  final Future<void> Function(Message message, String agentId,
      {String? channelId}) saveMessageToChannel;
  final void Function() updateTypingAgentIds;
  final void Function(String agentName) releaseForegroundTask;
  final Future<List<Message>> Function(String channelId, {int limit})
      loadChannelMessages;
  final Future<Message?> Function(String id) getMessageById;

  AgentMessagingService({
    required LocalDatabaseService db,
    required Uuid uuid,
    required Map<String, ActiveTask> activeTasks,
    required this.saveMessageToChannel,
    required this.updateTypingAgentIds,
    required this.releaseForegroundTask,
    required this.loadChannelMessages,
    required this.getMessageById,
  })  : _db = db,
        _uuid = uuid,
        _activeTasks = activeTasks;

  final Map<
      String,
      ({
        PeerInflightTurnRecord rec,
        RemoteAgent agent,
        StreamContentSplitter splitter,
        StreamingFlushHelper flushHelper,
        ActiveTask activeTask,
      })> _restoredPeerCtx = {};

  /// Channels whose DM task was finalized early by an explicit user stop.
  /// Guards background send / async-finalize paths against duplicate DB saves.
  final Set<String> _userStoppedChannels = {};

  // ---------------------------------------------------------------------------
  // Task-completion broadcast
  // ---------------------------------------------------------------------------

  final StreamController<AgentTaskCompletion> _completionController =
      StreamController<AgentTaskCompletion>.broadcast();

  /// 每个 1:1 agent 回合到达终态（成功/失败/停止，最终消息已落库）后广播。
  /// 编排方（DispatchService）订阅此流闭环；无监听时零开销。
  Stream<AgentTaskCompletion> get completionStream =>
      _completionController.stream;

  void _emitCompletion({
    required String channelId,
    required RemoteAgent agent,
    required AgentTaskOutcome outcome,
    Message? finalMessage,
    String? errorMessage,
  }) {
    if (channelId.isEmpty || !_completionController.hasListener) return;
    _completionController.add(AgentTaskCompletion(
      channelId: channelId,
      agentId: agent.id,
      agentName: agent.name,
      outcome: outcome,
      finalMessage: finalMessage,
      errorMessage: errorMessage,
    ));
  }

  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  /// Recreate [ActiveTask]s for peer turns hydrated after a process kill so
  /// the chat UI can reattach and the resume path can persist the final
  /// message. Safe to call more than once.
  Future<void> restorePeerInflightTurns() async {
    final client = PeerAgentClientService.instance;
    final turns = client.snapshotInflightTurns();
    try {
      for (final rec in turns) {
        if (rec.channelId.isEmpty || rec.localAgentId.isEmpty) continue;
        if (_activeTasks.containsKey(rec.channelId)) continue;
        await _prepareRestoredPeerTurn(rec);
      }
    } finally {
      // Handlers must be attached before resume: a finished turn answers `done`
      // immediately and would otherwise complete with nobody listening.
      client.resumeHydratedTurns();
    }
    for (final rec in turns) {
      // 只认 ctx 是否在：_activeTasks 的槽位可能已被主机 idle 收口腾空、
      // 或被用户下一轮占用，不能用它判断「这条恢复回合还在不在」。
      if (!_restoredPeerCtx.containsKey(rec.requestId)) continue;
      unawaited(_awaitRestoredPeerTurn(rec));
    }
  }

  Future<void> _prepareRestoredPeerTurn(PeerInflightTurnRecord rec) async {
    final agent = await _db.getRemoteAgentById(rec.localAgentId);
    if (agent == null || !agent.isPeerAgent) {
      LoggerService().warning(
        'Cannot restore peer turn ${rec.requestId}: agent ${rec.localAgentId} missing',
        tag: 'AgentMessagingService',
      );
      return;
    }
    final channel = await _db.getChannelById(rec.channelId);
    if (channel != null && channel.isGroup) {
      return;
    }

    final activeTask = buildRestoredDmTask(
      rec: rec,
      agentId: agent.id,
      agentName: rec.agentName.isNotEmpty ? rec.agentName : agent.name,
    );
    activeTask.accumulatedContent = rec.accumulatedContent;
    var partialMessageId = rec.partialMessageId;
    if (partialMessageId == null || partialMessageId.isEmpty) {
      // 记录里没带 partial id（老版本写入的 inflight 行、或 flush 恰好还没
      // 跑过）：收养同会话同 agent 最近的 streaming 半成品行，完成时
      // deletePartial 才能删掉杀进程前那行，避免「半成品 + 完整消息」两条
      // 并存。注意主机排队后同一 channel 可能有多条 inflight（一条在跑 +
      // 若干排队），这里只给 restorePeerInflightTurns 挑中的那一条挂 UI；
      // 排队回合的落库由主机 message.created 镜像负责。
      partialMessageId = await _db.findLatestStreamingPartialMessageId(
        channelId: rec.channelId,
        senderId: agent.id,
      );
    }
    activeTask.partialMessageId = partialMessageId;
    activeTask.metadata = {
      'request_id': rec.requestId,
      'peer_id': rec.peerId,
      'remote_agent_id': rec.remoteAgentId,
      'peer_session_id': rec.sessionId,
      'user_message_id': rec.userMessageId,
      'restored_inflight': true,
    };
    _activeTasks[rec.channelId] = activeTask;
    updateTypingAgentIds();
    ForegroundTaskService().acquireTask(activeTask.agentName);

    final splitter = StreamContentSplitter();
    splitter.answerContent = rec.accumulatedContent;
    // 接着收的回合拼不出完整的步骤列表，进度区回退到老渲染。
    splitter.stepsBroken = true;
    final flushHelper = StreamingFlushHelper.fromAgent(
      db: _db,
      activeTask: activeTask,
      agent: agent,
      channelId: rec.channelId,
      replyToId: rec.userMessageId,
      traceId: rec.requestId,
      onFlushed: (messageId) {
        PeerAgentClientService.instance
            .noteInflightPartialMessageId(rec.requestId, messageId);
      },
    );
    _restoredPeerCtx[rec.requestId] = (
      rec: rec,
      agent: agent,
      splitter: splitter,
      flushHelper: flushHelper,
      // 直接持有 task，不要再从 `_activeTasks[rec.channelId]` 重取：主机
      // idle 收口可能已经把它摘表（随后用户又发了下一轮占同一槽位），重取
      // 会拿到 null 或别人的任务，导致最终落库 / completion 整条丢掉。
      activeTask: activeTask,
    );

    PeerAgentClientService.instance.attachPendingHandlers(
      rec.requestId,
      onChunk: (chunk) {
        activeTask.markActivity();
        final answerDelta = splitter.onChunk(chunk);
        if (answerDelta.isNotEmpty) {
          activeTask.accumulatedContent += answerDelta;
          PeerAgentClientService.instance.noteInflightAnswer(
            rec.requestId,
            activeTask.accumulatedContent,
          );
          activeTask.onStreamChunk?.call(answerDelta);
          flushHelper.schedule();
        } else {
          final progressMeta = splitter.progressMetadataDelta();
          if (progressMeta != null) {
            final merged = Map<String, dynamic>.from(activeTask.metadata ?? {});
            merged.addAll(progressMeta);
            activeTask.metadata = merged;
            final progress = progressMeta['progress_content'];
            if (progress is String) {
              // 同步进任务级进度缓冲，纯 thinking 阶段 flush 才能落库。
              activeTask.progressContent = progress;
            }
            activeTask.onMessageMetadata?.call(progressMeta);
            // thinking 帧也要启动 flush（理由同 ACP 路径）。
            flushHelper.schedule();
          }
        }
      },
      onMetadata: (data) {
        final processed = splitter.onMetadata(data);
        final merged = Map<String, dynamic>.from(activeTask.metadata ?? {});
        merged.addAll(processed);
        activeTask.metadata = merged;
        final progress = processed['progress_content'];
        if (progress is String && progress.isNotEmpty) {
          activeTask.progressContent = progress;
          flushHelper.schedule();
        }
        activeTask.onMessageMetadata?.call(processed);
      },
      onActionConfirmation: (data) {
        final meta = Map<String, dynamic>.from(activeTask.metadata ?? {});
        meta['action_confirmation'] = Map<String, dynamic>.from(data);
        activeTask.metadata = meta;
        activeTask.onActionConfirmation?.call(data);
      },
      onForm: (data) {
        // 表单卡有自己的确定性消息行，恢复回合时按孤儿卡补投给聊天页，
        // 不再写进流式气泡 metadata（那会在重开后多出第二张卡）。
        PeerAgentClientService.instance.surfaceRestoredForm(data);
      },
    );
  }

  Future<void> _awaitRestoredPeerTurn(PeerInflightTurnRecord rec) async {
    final ctx = _restoredPeerCtx.remove(rec.requestId);
    if (ctx == null) return;
    // 即使主机 idle 已经摘表、收口并 complete 了 dbSaveCompleter，也要把
    // 最终落库与 completion 跑完：durable `message.created` 可能已被游标
    // 跳过，error / stopped / deferred 回合本来就没有终态消息。UNIQUE
    // 去重 + `_dedupeAgainstSyncedTranscript` 保证不会写第二条。
    final activeTask = ctx.activeTask;
    final splitter = ctx.splitter;
    final flushHelper = ctx.flushHelper;
    final agent = ctx.agent;

    try {
      final result =
          await PeerAgentClientService.instance.awaitPendingTurn(rec.requestId);
      // 即使已被「主机 idle」提前收口（isComplete=true），也必须把最终消息
      // 落库与 completion 跑完：settle 只负责摘表 / typing / 前台计数 / 删
      // partial，`result.content` 里的终稿和 `_emitCompletion` 才是编排闭环。
      // 早退会让 error / stopped / deferred 这些没有 durable message.created
      // 的回合整条回复消失（旧实现在这里 deletePartial 后直接 return）。
      // UNIQUE 去重 + `_dedupeAgainstSyncedTranscript` 保证不会写第二条。
      activeTask.isComplete = true;
      activeTask.onTaskFinished?.call();

      final content = buildPeerFinalContent(
        answerContent: splitter.answerContent,
        progressContent: splitter.progressContent,
        accumulatedContent: activeTask.accumulatedContent,
        resultContent: result.content,
        wasCancelled: result.content.contains('[Stopped]'),
      );
      // 主机 idle 收口（live done 丢了）且 durable 终稿还没落地：与
      // _sendViaPeerProtocol 一样不能把空 content 兜底成「Task completed」
      // 空气泡。删除 streaming 占位后返回，正文交给 durable
      // message.created / 恢复票据。
      if (result.metadata?['host_idle'] == true &&
          content.isEmpty &&
          activeTask.accumulatedContent.isEmpty) {
        await flushHelper.deletePartial();
        return;
      }
      // 主机 deferred 终态不带助手行：空正文时不能写「Task completed」，
      // 与 _sendViaPeerProtocol 的 deferred 早退保持一致。
      if (result.metadata?['deferred'] == true &&
          content.isEmpty &&
          activeTask.accumulatedContent.isEmpty) {
        await flushHelper.deletePartial();
        return;
      }
      final meta = Map<String, dynamic>.from(activeTask.metadata ?? {});
      meta['request_id'] = rec.requestId;
      if (result.metadata != null) meta.addAll(result.metadata!);
      meta.addAll(splitter.finalProgressMetadata());
      meta.remove('restored_inflight');

      await flushHelper.deletePartial();
      final msg = Message(
        id: _peerFinalMessageId(rec.requestId),
        content: content,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        from: MessageFrom(id: agent.id, type: 'agent', name: agent.name),
        to: MessageFrom(id: rec.userId, type: 'user', name: rec.userName),
        type: MessageType.text,
        replyTo: rec.userMessageId.isEmpty ? null : rec.userMessageId,
        metadata: meta,
      );
      final toSave = await _dedupeAgainstSyncedTranscript(msg, rec.channelId);
      if (toSave != null) {
        await _saveAgentResponse(toSave, agent.id, rec.channelId);
      }
      _emitCompletion(
        channelId: rec.channelId,
        agent: agent,
        outcome: AgentTaskOutcome.completed,
        finalMessage: toSave,
      );
    } catch (e, st) {
      LoggerService().error(
        'Restored peer turn ${rec.requestId} failed: $e',
        tag: 'AgentMessagingService',
        error: e,
        stackTrace: st,
      );
      await flushHelper.deletePartial();
      activeTask.isComplete = true;
      activeTask.onTaskFinished?.call();
    } finally {
      flushHelper.cancel();
      // 恢复出来的回合可能已被「主机 idle」收口腾空槽位，随后用户又发了
      // 下一轮占用同一个 channelId。ctx 持有的是本回合自己的 activeTask，
      // finishRestoredDmTurn 用 identical 判断，不会摘掉新任务、也不会
      // 绕过 Expando 重复释放前台。
      finishRestoredDmTurn(rec.channelId, activeTask);
    }
  }

  /// 登记在途 DM 回合。
  ///
  /// 新回合天然属于新的一代：登记时顺手丢掉该频道可能残留的「用户停止」标记
  /// （[_userStoppedChannels]）。上一回合被停止后若以异常收尾（例如
  /// cursor-agent 被取消后回 `task.error`），它走不到 [sendMessageToAgent]
  /// 里的消费点，标记就会残留；若不清理，下一回合会把新回复误判成「已被
  /// 停止」而丢弃——表现为「停止 → 重新编辑 → 重发」后回复不出来。
  void _registerActiveTask(String channelId, ActiveTask task) {
    if (channelId.isEmpty) return;
    _userStoppedChannels.remove(channelId);
    _activeTasks[channelId] = task;
    updateTypingAgentIds();
  }

  /// 主机会话队列里等着的回合：先按发送顺序挂起，别登记进
  /// `_activeTasks[channelId]`（那张表是「当前正在跑的那一轮」）。
  final Map<String, List<ActiveTask>> _deferredActiveTasks = {};

  void _holdDeferredActiveTask(String channelId, ActiveTask task) {
    if (channelId.isEmpty) return;
    _deferredActiveTasks.putIfAbsent(channelId, () => <ActiveTask>[]).add(task);
  }

  /// 误判空闲的乐观发送在登记自己的 ActiveTask **之前**暂存上一轮的任务。
  /// 按 (channelId, userMessageId) 记账：同频道并发发送互不覆盖，且
  /// `onHostQueued` 只认领自己那一回合的暂存。
  final Map<String, ActiveTask?> _stashedActiveDmTasks = {};

  String _dmStashKey(String channelId, String userMessageId) =>
      '$channelId\u0000$userMessageId';

  /// 发送前调用：记下 `_activeTasks[channelId]` 里原本属于上一轮的任务。
  /// 没有上一轮时也登记（值为 null），这样 [deferQueuedAndRestoreActiveDmTask]
  /// 才敢把槽位清空。
  void stashActiveDmTask(String channelId, {required String userMessageId}) {
    if (channelId.isEmpty || userMessageId.isEmpty) return;
    _stashedActiveDmTasks[_dmStashKey(channelId, userMessageId)] =
        _activeTasks[channelId];
  }

  /// 本回合没有走 queued 分支（或已经收口）：丢掉暂存，避免长期持有任务引用。
  void discardStashedActiveDmTask(
    String channelId, {
    required String userMessageId,
  }) {
    _stashedActiveDmTasks.remove(_dmStashKey(channelId, userMessageId));
  }

  /// 回合被队列拒收 / 发送失败：这一条不会开跑，只还原上一轮任务。
  /// 与 [deferQueuedAndRestoreActiveDmTask] 的差别是不把本回合挂进排队表。
  void restoreStashedActiveDmTask(
    String channelId, {
    required String userMessageId,
  }) {
    if (channelId.isEmpty || userMessageId.isEmpty) return;
    final previous = _stashedActiveDmTasks.remove(
      _dmStashKey(channelId, userMessageId),
    );
    if (previous == null) return;
    final current = _activeTasks[channelId];
    // 槽位已经被更新的回合接管时绝不顶掉它。
    if (current != null && current.userMessageId != userMessageId) return;
    _activeTasks[channelId] = previous;
    updateTypingAgentIds();
  }

  /// 主机把 App 以为「马上开跑」的回合收进队列：把这一回合的 ActiveTask
  /// 从当前槽位移到挂起表，并还原上一轮的任务。
  ///
  /// 前台服务引用计数两边都不动：Q 还等着开跑，P 还在跑；只换归属表。
  /// 之后 `activateDeferredDmTask` 按 userMessageId 精确把 Q 提回槽位，
  /// 停止按钮 / 输入中 / reattach 就不会误停在仍排队的那一条上。
  void deferQueuedAndRestoreActiveDmTask(
    String channelId, {
    required String userMessageId,
  }) {
    if (channelId.isEmpty || userMessageId.isEmpty) return;
    final previous = _stashedActiveDmTasks.remove(
      _dmStashKey(channelId, userMessageId),
    );
    final current = _activeTasks[channelId];
    final queued = (current != null && current.userMessageId == userMessageId)
        ? current
        : _ownedTasksByUserMessageId[userMessageId];
    if (queued != null) {
      if (identical(current, queued)) {
        _activeTasks.remove(channelId);
      }
      final held = _deferredActiveTasks[channelId] ?? const <ActiveTask>[];
      if (!held.any((task) => identical(task, queued))) {
        _holdDeferredActiveTask(channelId, queued);
      }
    }
    if (previous != null) {
      _activeTasks[channelId] = previous;
    } else if (identical(current, queued) && queued != null) {
      _activeTasks.remove(channelId);
    }
    updateTypingAgentIds();
  }

  /// 主机明确 idle / 恢复票据收口时，把排队（deferred）回合的前台占用也放掉。
  ///
  /// 这些任务在发送时已经 `acquireTask`，但故意没进 `_activeTasks`（那张表只
  /// 放「当前正在跑的那一轮」），所以只收活跃表时 Android 前台服务的引用
  /// 计数仍归不了零、状态栏图标继续挂着。原本只有发送 Future 返回时的
  /// `_dropHeldTask` 会释放；live 终态帧丢失时那条路径永远不来。
  int settleDeferredForegroundTasks({
    required bool Function(String channelId, ActiveTask task) shouldSettle,
  }) {
    var settled = 0;
    for (final entry in _deferredActiveTasks.entries.toList()) {
      final channelId = entry.key;
      final kept = <ActiveTask>[];
      for (final task in entry.value) {
        if (task.isComplete || !shouldSettle(channelId, task)) {
          kept.add(task);
          continue;
        }
        task.isComplete = true;
        task.detachUI();
        // 逐任务隔离：一条收口失败不能让同队列后面的任务永远留在挂起表。
        // 不补偿二次 release：releaseDmForegroundOnce 是「成功后才置位」，
        // 抛错时标记未置；这里再直调一次会让前台计数多减一次。
        var released = true;
        try {
          releaseDmForegroundOnce(task, releaseForegroundTask);
        } catch (e) {
          released = false;
          LoggerService().warning(
            'settle deferred foreground failed channel=$channelId: $e',
            tag: 'AgentMessagingService',
          );
        }
        if (!task.dbSaveCompleter.isCompleted) {
          task.dbSaveCompleter.complete();
        }
        // 排队回合也可能已经收过 chunk、flush 出过 `status:streaming` 半成品
        // 行；不删会和后续 durable message.created 变成两条气泡。
        // deletePartial 同时 cancel 掉还在排队的 flush timer 并置空 id。
        final deletePartial = task.deletePartial;
        task.deletePartial = null;
        if (deletePartial != null) {
          unawaited(deletePartial().catchError((Object e) {
            LoggerService().warning(
              'delete settled deferred partial failed: $e',
              tag: 'AgentMessagingService',
            );
          }));
        }
        // release 失败时**保留**归属表引用：后续正常终态路径
        // （finishOwnedDmTask）还要靠它重试一次前台释放。成功时才清，
        // 避免 send Future 永不返回留下残闭包。
        if (released) {
          _ownedTasksByUserMessageId.remove(task.userMessageId);
        }
        settled++;
      }
      if (kept.isEmpty) {
        _deferredActiveTasks.remove(channelId);
      } else {
        _deferredActiveTasks[channelId] = kept;
      }
    }
    return settled;
  }

  /// 测试 seam：把一条任务放进排队表，供收口链路的集成测试使用。
  /// 不标 `@visibleForTesting`：组合根 `ChatService` 的测试 seam 会转调它，
  /// 从生产库调用标了注解的成员会触发 analyzer 的 invalid_use 告警。
  void debugHoldDeferredTask(String channelId, ActiveTask task) =>
      _holdDeferredActiveTask(channelId, task);

  /// 测试 seam：恢复回合的 ctx 是否仍持有自己的 ActiveTask。用来验证
  /// 「主机 idle 收口摘掉 `_activeTasks` 槽位后，最终落库 / completion 不会
  /// 因为重取表拿到 null 而整条丢掉」。
  @visibleForTesting
  ActiveTask? debugRestoredCtxTaskFor(String requestId) =>
      _restoredPeerCtx[requestId]?.activeTask;

  /// 测试 seam：清空排队表与归属表，用例之间隔离。
  void debugClearDeferredTasks() {
    _deferredActiveTasks.clear();
    _ownedTasksByUserMessageId.clear();
    _stashedActiveDmTasks.clear();
  }

  /// 构造一条从磁盘 inflight 行恢复出来的任务。
  ///
  /// 保留记录里的原发送时刻：否则恢复出的回合会被「任务创建于 idle 信号
  /// 之前」判据当成重启瞬间刚发的消息，主机 idle 时也收不掉，typing 与前台
  /// 服务图标在冷启动后被重新点亮。
  /// 这是 [restorePeerInflightTurns] 的生产路径，不标 `@visibleForTesting`。
  static ActiveTask buildRestoredDmTask({
    required PeerInflightTurnRecord rec,
    required String agentId,
    required String agentName,
  }) =>
      ActiveTask(
        taskId: rec.requestId,
        agentId: agentId,
        agentName: agentName,
        channelId: rec.channelId,
        userMessageId: rec.userMessageId,
        userId: rec.userId,
        userName: rec.userName,
        startedAtMs: rec.startedAtMs > 0 ? rec.startedAtMs : null,
      );

  /// 收口一条恢复出来的回合：只动自己持有的 [task]，绝不摘掉槽位上已被
  /// 用户下一轮占用的任务，也不绕过 Expando 幂等标记重复释放前台。
  void finishRestoredDmTurn(String channelId, ActiveTask task) {
    final current = _activeTasks[channelId];
    if (identical(current, task)) {
      _activeTasks.remove(channelId);
      updateTypingAgentIds();
    }
    task.isComplete = true;
    releaseDmForegroundOnce(task, releaseForegroundTask);
    if (!task.dbSaveCompleter.isCompleted) {
      task.dbSaveCompleter.complete();
    }
  }

  /// 排队回合真正开跑（App 收到它的第一个帧）时，把属于该回合的那条提成
  /// 当前 ActiveTask：停止按钮 / 输入中 / reattach 才有对象可指。
  ///
  /// [userMessageId] 必须精确匹配：主机队列可以在面板里重排，出队顺序未必
  /// 等于发送顺序，按 FIFO `removeAt(0)` 会把别的回合的任务提成当前任务。
  void activateDeferredDmTask(String channelId, {String? userMessageId}) {
    if (channelId.isEmpty) return;
    final held = _deferredActiveTasks[channelId];
    if (held == null || held.isEmpty) return;
    final task = takeDeferredDmTask(held, userMessageId);
    if (task == null) return;
    if (held.isEmpty) _deferredActiveTasks.remove(channelId);
    _registerActiveTask(channelId, task);
  }

  /// 排队回合没开跑就收尾（发送失败 / 队列被拒）：从挂起表里摘掉，
  /// 免得下一条开跑时错把这条提成当前任务。
  List<ActiveTask> _dropHeldTask(String channelId, String? userMessageId) {
    if (channelId.isEmpty) return const <ActiveTask>[];
    final held = _deferredActiveTasks[channelId];
    if (held == null) return const <ActiveTask>[];
    final removed = <ActiveTask>[
      for (final task in held)
        if (userMessageId != null && task.userMessageId == userMessageId) task,
    ];
    if (removed.isEmpty) return const <ActiveTask>[];
    held.removeWhere((task) => removed.contains(task));
    if (held.isEmpty) _deferredActiveTasks.remove(channelId);
    return removed;
  }

  /// 只收掉属于本次发送的 ActiveTask。
  ///
  /// 排队模型下同一频道会叠加多个 sendMessageToAgent 调用；先结束的那条
  /// 不能无条件 `_activeTasks.remove(channelId)`，否则会把后来开跑那一轮的
  /// 任务一起摘掉（输入中卡住、停止按钮找不到对象）。
  ActiveTask? _takeOwnedTask(String channelId, String? userMessageId) =>
      takeOwnedDmTask(_activeTasks, channelId, userMessageId);

  /// 本次发送自己创建的 ActiveTask，按 user_message_id 记账。
  ///
  /// 它可能被后来开跑的排队回合从 `_activeTasks[channelId]` 里顶掉；留一份
  /// 引用，收尾时才能无条件释放前台占用（见 [finishOwnedDmTask]）。
  final Map<String, ActiveTask> _ownedTasksByUserMessageId = {};

  void _trackOwnedTask(ActiveTask task) {
    if (task.userMessageId.isEmpty) return;
    _ownedTasksByUserMessageId[task.userMessageId] = task;
  }

  ActiveTask? _takeTrackedTask(String? userMessageId) => userMessageId == null
      ? null
      : _ownedTasksByUserMessageId.remove(userMessageId);

  // 为「App 本地排队回合」挂接 ActiveTask / 流式 flush 的一整套逻辑已删除
  // （attachQueuedPeerTurn / _bindQueuedPeerTurn / _armQueuedFlush /
  // completeQueuedPeerTurn + 两个 _queued* map）。现在消息一律直接发出，
  // 排队与出队都由主机 SessionRuntime 负责，App 不再为排队回合另起挂接。

  /// Force-stop the in-flight 1:1 task for [channelId]: mark complete
  /// synchronously (prevents reattach), persist `[Stopped]` to DB, and
  /// release foreground/typing state.
  Future<void> finalizeActiveDmTaskAsStopped({
    required String channelId,
    String? contentOverride,
    String? sessionKey,
    String? runtimeTurnId,
  }) async {
    // 中断 peer 侧仍在运行的 turn 并解除 inflight 发送拦截。必须放在
    // ActiveTask 检查之前：controller 的 cancel token 在页面 reattach /
    // 进程重启后与该 turn 失联（reattachToActiveTask 会新建空 token），
    // 且 restored turn 可能没有对应 ActiveTask —— 仅取消 token 不足以
    // 触达 PeerAgentClientService._pending。
    unawaited(
      PeerAgentClientService.instance.cancelInflightTurnsForChannel(
        channelId,
        sessionKey: sessionKey,
        runtimeTurnId: runtimeTurnId,
      ),
    );

    final task = _activeTasks[channelId];
    if (task == null || task.isComplete) return;

    // Sync — must run before the first await so `unawaited(...)` from the UI
    // blocks reattach/typing immediately.
    task.isComplete = true;
    task.recordInterruption('user_cancelled');
    task.detachUI();
    _userStoppedChannels.add(channelId);
    updateTypingAgentIds();

    final content = buildPeerFinalContent(
      answerContent: contentOverride ?? '',
      progressContent: '',
      accumulatedContent: task.accumulatedContent,
      resultContent: '[Stopped]',
      wasCancelled: true,
    );

    final partialId = task.partialMessageId;
    if (partialId != null) {
      try {
        await _db.deleteMessage(partialId);
      } catch (e) {
        LoggerService().warning(
          'Failed to delete partial message on user stop ($partialId)',
          tag: 'AgentMessagingService',
          error: e,
        );
      }
      task.partialMessageId = null;
    }

    final meta = Map<String, dynamic>.from(task.metadata ?? {});
    meta['status'] = 'stopped';
    meta['interruption_reason'] = 'user_cancelled';
    if (meta['trace_id'] == null) meta['trace_id'] = task.taskId;

    final msg = Message(
      id: _uuid.v4(),
      content: content,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
      from: MessageFrom(id: task.agentId, type: 'agent', name: task.agentName),
      to: MessageFrom(id: task.userId, type: 'user', name: task.userName),
      type: MessageType.text,
      replyTo: task.userMessageId,
      metadata: meta,
    );

    try {
      await saveMessageToChannel(msg, task.agentId, channelId: channelId);
      final agent = await _db.getRemoteAgentById(task.agentId);
      if (agent != null) {
        _emitCompletion(
          channelId: channelId,
          agent: agent,
          outcome: AgentTaskOutcome.stopped,
          finalMessage: msg,
        );
      }
    } catch (e, st) {
      LoggerService().error(
        'Failed to persist user-stopped DM task for $channelId',
        tag: 'AgentMessagingService',
        error: e,
        stackTrace: st,
      );
    } finally {
      if (identical(_activeTasks[channelId], task)) {
        _activeTasks.remove(channelId);
      }
      releaseDmForegroundOnce(task, releaseForegroundTask);
      updateTypingAgentIds();
      if (!task.dbSaveCompleter.isCompleted) {
        task.dbSaveCompleter.complete();
      }
    }
  }

  /// Build user-message metadata: implicit-prompt (pouch://) hints merged
  /// with the instruction-set title marker (bubble shows only the title).
  static Map<String, dynamic>? _userMessageMetadata({
    required String content,
    List<AttachmentData>? attachments,
    Object? instructionName,
    String? replyQuoteText,
  }) {
    Map<String, dynamic>? meta = MessageImplicitPrompt.metadataForTurn(
        text: content, attachments: attachments);
    meta = instructionMessageMetadata(instructionName, meta);
    // 引用回复：选中部分文字随落库 metadata 持久化，气泡引用块优先展示。
    if (replyQuoteText != null && replyQuoteText.isNotEmpty) {
      meta ??= <String, dynamic>{};
      meta['reply_quote'] = replyQuoteText;
    }
    return ClientDeviceInfo.stampMetadata(meta);
  }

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

    /// 推理日志的 `executionMode` 标记（如事件感知回合 `event_perception`）；
    /// 为空时维持默认的 `local_multi_round`。
    String? executionMode,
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

    /// 只有用户手动发的纯文本 DM 才启用「断连不写历史、恢复票据补回」。
    /// 服务侧派发（She / 定时任务 / 玉简唤醒）和带附件的消息一律保持原有
    /// 失败闭环：它们有各自的编排状态机，补回结果无法可靠回灌。
    bool allowTurnRecovery = false,
    ACPCancellationToken? acpCancellationToken,
    List<AttachmentData>? attachments,
    Message? existingUserMessage,

    /// Optional pre-generated id for the persisted user message (so optimistic
    /// UI bubble, local DB row, and host `user_message_id` share one UUID).
    String? userMessageId,

    /// 指令集标题：写入用户消息 metadata，气泡只展示标题、内容隐式投递。
    Object? instructionName,

    /// 排队回合：不在发送当下登记 ActiveTask，等主机真正开跑再接管。
    bool deferredTurn = false,

    /// 主机 `session_ack` 判定 queued 时回调一次。
    void Function()? onHostQueued,

    /// 主动重连进度回调：`(attempt, total)`。
    /// - `attempt > 0`：正在进行第 `attempt` 次（共 `total` 次）重连尝试。
    /// - `attempt == 0`：重连流程结束（连上或彻底失败），UI 可隐藏进度提示。
    /// 仅在 ACP 协议下、首次建连/复用失败进入重试循环时触发。
    void Function(int attempt, int total)? onReconnecting,

    /// When true (default), thinking/tool text is folded into
    /// `metadata.progress_content` and only the answer is streamed as content.
    /// Peer host relay must set false so the phone client can split once.
    bool foldProgressContent = true,

    /// Extra OpenAI/Claude tool defs (e.g. group_dispatch for peer-hosted admin).
    List<Map<String, dynamic>>? extraTools,
  }) async {
    LoggerService().debug(
        'sendMessageToAgent: agentId=${agent.id}, name=${agent.name}, protocol=${agent.protocol}, status=${agent.status}, endpoint=${agent.endpoint}',
        tag: 'AgentMessagingService');

    try {
      // 主机上的惜宝不走 agent_chat：CLI 只在储物袋回合里认她。
      // 本机 LLM 已下线；旧数据里还带 llm_provider 的 agent 也走储物袋回合，
      // 由主机给出明确回应，而不是在本机空转。
      if (agent.isLocal || relaysHostSheTurn(agent)) {
        LoggerService().debug(
          'Relaying host turn for agent=${agent.id}',
          tag: 'AgentMessagingService',
        );
        return await _relayHostTurn(
          content: content,
          agent: agent,
          userId: userId,
          userName: userName,
          channelId: channelId,
          replyToId: replyToId,
          replyQuoteText: replyQuoteText,
          onStreamChunk: onStreamChunk,
          onMessageMetadata: onMessageMetadata,
          onOsToolConfirmation: onOsToolConfirmation,
          attachments: attachments,
          existingUserMessage: existingUserMessage,
          userMessageId: userMessageId,
          instructionName: instructionName,
          deferredTurn: deferredTurn,
          // 惜宝 DM / 储物袋回合也要接竞态 queued 回执：误判空闲时撤回
          // 乐观用户气泡和空流式占位，避免卡住界面（A2）。
          onHostQueued: onHostQueued,
        );
      }

      // Check if agent is online (soft gate).
      // 本地缓存状态可能过期（Agent 刚上线但本地未更新），因此这里只记日志、
      // 不抛异常；真正的可达性由 _getOrCreateACPConnectionWithRetry 在建连时
      // 决定（并带 3 次指数退避 + checkAgentHealth 兜底）。
      if (agent.status != AgentStatus.online) {
        LoggerService().warning(
          'Agent ${agent.name} cached status=${agent.status}; will attempt reconnect on send',
          tag: 'AgentMessagingService',
        );
      } else {
        LoggerService().info('Agent is online', tag: 'AgentMessagingService');
      }

      // Check if agent has valid endpoint
      if (agent.endpoint.isEmpty) {
        LoggerService().error('Agent ${agent.name} has no valid endpoint',
            tag: 'AgentMessagingService');
        throw Exception('Agent ${agent.name} has no valid endpoint');
      }
      LoggerService().info('Endpoint is valid', tag: 'AgentMessagingService');

      // Create user message (skip if pre-existing attachment message provided)
      Message userMessage;
      if (existingUserMessage != null) {
        userMessage = existingUserMessage;
        LoggerService().debug('Using existing user message: ${userMessage.id}',
            tag: 'AgentMessagingService');
      } else {
        userMessage = Message(
          id: (userMessageId != null && userMessageId.isNotEmpty)
              ? userMessageId
              : _uuid.v4(),
          content: content,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
          from: MessageFrom(
            id: userId,
            type: 'user',
            name: userName,
          ),
          to: MessageFrom(
            id: agent.id,
            type: 'agent',
            name: agent.name,
          ),
          type: MessageType.text,
          replyTo: replyToId,
          metadata: _userMessageMetadata(
            content: content,
            attachments: attachments,
            instructionName: instructionName,
            replyQuoteText: replyQuoteText,
          ),
        );

        LoggerService().debug('Created user message: ${userMessage.id}',
            tag: 'AgentMessagingService');

        // 排队回合（deferUi）不提前落库：主机只在真正出队开跑时写用户行。
        // 提前写会在排队期间留下孤儿气泡，编辑后的正文也对不上。
        if (!deferredTurn) {
          await saveMessageToChannel(userMessage, agent.id,
              channelId: channelId);
          LoggerService().debug('User message saved to database',
              tag: 'AgentMessagingService');
        }
      }

      // Resolve quoted message content so agent understands reply context
      Message messageToSend = userMessage;
      if (replyToId != null) {
        final quotedMsg = await getMessageById(replyToId);
        if (quotedMsg != null) {
          // 引用回复：优先用选中的部分文字，未选中时退回整条消息。
          final quoteText = userMessage.replyQuoteText ?? quotedMsg.content;
          messageToSend = Message(
            id: userMessage.id,
            content:
                '[引用 ${quotedMsg.from.name} 的消息: "$quoteText"]\n\n${userMessage.content}',
            timestampMs: userMessage.timestampMs,
            from: userMessage.from,
            to: userMessage.to,
            type: userMessage.type,
            replyTo: userMessage.replyTo,
            metadata: userMessage.metadata,
          );
        }
      }

      // Send message to agent based on protocol
      Message? agentResponse;
      LoggerService().debug(
          'Preparing to send message via ${agent.protocol} protocol',
          tag: 'AgentMessagingService');

      if (agent.protocol == ProtocolType.peer) {
        LoggerService()
            .debug('Using peer protocol', tag: 'AgentMessagingService');
        agentResponse = await _sendViaPeerProtocol(
          messageToSend,
          agent,
          onStreamChunk: onStreamChunk,
          onActionConfirmation: onActionConfirmation,
          onForm: onForm,
          onMessageMetadata: onMessageMetadata,
          sessionId: channelId,
          acpCancellationToken: acpCancellationToken,
          attachments: attachments,
          onReconnecting: onReconnecting,
          deferredTurn: deferredTurn,
          onHostQueued: onHostQueued,
          allowTurnRecovery: allowTurnRecovery,
          instructionName: instructionName,
        );
      } else if (agent.protocol == ProtocolType.acp) {
        // ACP 是已废弃的直连协议：它唯一的服务方（agent-bridge）已下线，主机
        // 只认 /peer/ws —— 直连白名单和 Channel 隧道都不放行 /acp/ws。这类行
        // 的 endpoint 必然连不上，与其让它转圈到超时，不如直接告诉用户重新配对。
        LoggerService().warning(
          'ACP agent is unreachable (protocol retired): ${agent.id}',
          tag: 'AgentMessagingService',
        );
        agentResponse = _systemNotice('这个 Agent 已不可用，请改用 Hub 配对后添加');
      } else {
        // For other protocols, use generic HTTP POST
        LoggerService()
            .debug('Using generic protocol', tag: 'AgentMessagingService');
        agentResponse = await _sendViaGenericProtocol(messageToSend, agent);
      }

      // Save agent response if received
      if (_isAsyncPendingSentinel(agentResponse)) {
        // Async-confirmation path: _sendViaACPProtocol handed off DB save +
        // cleanup to the TaskCallbacks registered on the connection. The
        // outer flow returns immediately — the UI continues receiving
        // ui.* notifications until task.completed fires, at which point the
        // callback saves the final message and completes dbSaveCompleter.
        LoggerService().debug(
          'Async-confirmation path: returning without awaiting task.completed '
          '(DB save + cleanup deferred to TaskCallbacks)',
          tag: 'AgentMessagingService',
        );
        return null;
      }

      if (channelId != null && _userStoppedChannels.remove(channelId)) {
        LoggerService().debug(
          'Skipping agent response save — channel finalized by user stop',
          tag: 'AgentMessagingService',
        );
        final task = _activeTasks.remove(channelId);
        updateTypingAgentIds();
        if (task != null) {
          releaseDmForegroundOnce(task, releaseForegroundTask);
          if (!task.dbSaveCompleter.isCompleted) {
            task.dbSaveCompleter.complete();
          }
        }
        return agentResponse;
      }

      final alreadyMirrored = _isAlreadyMirroredReply(agentResponse);
      if (agentResponse != null && !alreadyMirrored) {
        LoggerService().info('Received agent response: ${agentResponse.id}',
            tag: 'AgentMessagingService');
        LoggerService().debug('Response content: ${agentResponse.content}',
            tag: 'AgentMessagingService');
        await _saveAgentResponse(agentResponse, agent.id, channelId);
        LoggerService().debug('Agent response saved to database',
            tag: 'AgentMessagingService');
      } else if (alreadyMirrored) {
        LoggerService().info(
          'Peer reply already stored by host mirror — skipping a second insert',
          tag: 'AgentMessagingService',
        );
      } else {
        LoggerService().warning('No agent response received',
            tag: 'AgentMessagingService');
      }

      // Signal the active task that DB save is done, then clean up
      if (channelId != null) {
        final ownedId = userMessageId ?? existingUserMessage?.id;
        final task = _takeOwnedTask(channelId, ownedId);
        // 排队回合若压根没开跑（失败 / 队列被拒），把挂起的任务一并收掉。
        for (final held in _dropHeldTask(channelId, ownedId)) {
          releaseDmForegroundOnce(held, releaseForegroundTask);
          if (!held.dbSaveCompleter.isCompleted) {
            held.dbSaveCompleter.complete();
          }
        }
        finishOwnedDmTask(
          owned: _takeTrackedTask(ownedId),
          fromMap: task,
          releaseForegroundTask: releaseForegroundTask,
        );
        updateTypingAgentIds();
        _emitCompletion(
          channelId: channelId,
          agent: agent,
          outcome: AgentTaskOutcome.completed,
          finalMessage: agentResponse,
        );
      }

      return agentResponse;
    } on QueuedMessageDiscarded {
      final ownedId = userMessageId ?? existingUserMessage?.id;
      if (channelId != null && ownedId != null && ownedId.isNotEmpty) {
        final task = _takeOwnedTask(channelId, ownedId);
        for (final held in _dropHeldTask(channelId, ownedId)) {
          releaseDmForegroundOnce(held, releaseForegroundTask);
          if (!held.dbSaveCompleter.isCompleted) {
            held.dbSaveCompleter.complete();
          }
        }
        finishOwnedDmTask(
          owned: _takeTrackedTask(ownedId),
          fromMap: task,
          releaseForegroundTask: releaseForegroundTask,
        );
        updateTypingAgentIds();
        try {
          await _db.deleteMessage(ownedId);
        } catch (_) {}
      }
      rethrow;
    } catch (e, stackTrace) {
      LoggerService().error('Failed to send message',
          tag: 'AgentMessagingService', error: e, stackTrace: stackTrace);

      // 本回合以失败收尾，走不到上面的「用户停止」消费点，必须自己把标记带走；
      // 否则它会残留到该频道下一回合，新回复被误判成「已被停止」而丢弃。
      if (channelId != null) {
        _userStoppedChannels.remove(channelId);
      }

      // 传输层可恢复失败（断连续传看门狗 / 主机受理过但记录被清）：
      // 结果通常还在主机上，恢复票据会按退避周期从远端 transcript 补回。
      // 这类抖动是过程状态，不是对话内容 —— 不写系统消息，否则回复补回后
      // 聊天里会永久挂着一条「失败，请重新发送」，还诱导重复执行。
      final recoverable = isRecoverableSendError(e);
      final queueFull = isQueueFullRejection(e);
      // 队列满只给 Toast + 草稿回填（发送路径负责），绝不写系统错误气泡：
      // 这条消息根本没进主机队列，聊天记录里不该留下失败行。
      if (!recoverable && !queueFull) {
        final errorMessage = Message(
          id: _uuid.v4(),
          content:
              'Error: Failed to send message to ${agent.name}. Details: $e',
          timestampMs: DateTime.now().millisecondsSinceEpoch,
          from: MessageFrom(
            id: 'system',
            type: 'system',
            name: 'System',
          ),
          type: MessageType.system,
        );
        await saveMessageToChannel(errorMessage, agent.id,
            channelId: channelId);
      } else {
        LoggerService().info(
          'recoverable send failure — no system message persisted',
          tag: 'AgentMessagingService',
        );
      }

      // Signal the active task that DB save is done (even on error), then clean up
      if (channelId != null) {
        final ownedId = userMessageId ?? existingUserMessage?.id;
        final task = _takeOwnedTask(channelId, ownedId);
        for (final held in _dropHeldTask(channelId, ownedId)) {
          releaseDmForegroundOnce(held, releaseForegroundTask);
          if (!held.dbSaveCompleter.isCompleted) {
            held.dbSaveCompleter.complete();
          }
        }
        finishOwnedDmTask(
          owned: _takeTrackedTask(ownedId),
          fromMap: task,
          releaseForegroundTask: releaseForegroundTask,
        );
        updateTypingAgentIds();
        // 可恢复失败不发终态完成事件：这条流是给派发/编排方闭环用的，
        // 发一条 error 会把同一频道里无关的 running 派发任务误判成失败。
        // 队列满同理：被拒收的回合没有任务可失败。
        // 用户手动 DM 的 UI 收尾由 send 路径的 catch/finally 完成。
        if (!recoverable && !queueFull) {
          _emitCompletion(
            channelId: channelId,
            agent: agent,
            outcome: AgentTaskOutcome.error,
            errorMessage: e.toString(),
          );
        }
      }
      // Rethrow so ChatController can decide the UI reaction; recoverable
      // failures show a transient recovery hint instead of an error toast.
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  static const _alreadyMirroredKey = 'already_mirrored';

  /// 回复已在库里。返回给调用方，避免再插一条，也不要让界面当成发送失败。
  Message _alreadyMirroredReply(Message msg) {
    final meta = Map<String, dynamic>.from(msg.metadata ?? {});
    meta[_alreadyMirroredKey] = true;
    return Message(
      id: msg.id,
      content: msg.content,
      timestampMs: msg.timestampMs,
      from: msg.from,
      to: msg.to,
      type: msg.type,
      channelId: msg.channelId,
      replyTo: msg.replyTo,
      metadata: meta,
    );
  }

  bool _isAlreadyMirroredReply(Message? msg) =>
      msg?.metadata?[_alreadyMirroredKey] == true;

  /// Race guard for peer DM turns finalizing concurrently with a history sync.
  ///
  /// The sync's per-channel inflight guard lapses the moment the turn leaves
  /// `PeerAgentClientService._pending`, which is before this side persists the
  /// final message. A sync landing in that window upserts remote-owned
  /// `peerhist_*` rows and deletes the local user message (content match) —
  /// then saving [msg] would duplicate the reply and leave its replyTo
  /// dangling ("原消息不可用" quote header).
  ///
  /// Resolution: when the anchor user message no longer exists, the turn was
  /// superseded by a sync. If an equivalent remote-owned agent row already
  /// exists in the channel, suppress the save (return null). Otherwise keep
  /// the local message but strip the dangling replyTo.
  ///
  /// 助手回复的 id 固定为 `peerhist_{requestId}`。本机库里已经有这一行时
  /// （Hub 的 message.created 先到）不再插第二条，只把本机记下的 thinking
  /// 补上去。查的是本机库，不走主机读，避免远端已有、本地还没落时把回复吞掉。
  Future<Message?> _dedupeAgainstSyncedTranscript(
    Message msg,
    String channelId,
  ) async {
    if (msg.id.startsWith('peerhist_')) {
      final existing = await _db.getMessageById(msg.id);
      if (existing != null) {
        await _keepLiveProgressOnRow(existing, msg);
        LoggerService().info(
          'Suppressed local final save in $channelId — row ${msg.id} '
          'already stored',
          tag: 'AgentMessagingService',
        );
        return null;
      }
    }
    final anchorId = msg.replyTo;
    if (channelId.isEmpty || anchorId == null || anchorId.isEmpty) return msg;
    try {
      final anchor = await getMessageById(anchorId);
      if (anchor != null) return msg; // no sync interference
      final recent = await loadChannelMessages(channelId, limit: 50);
      for (final m in recent) {
        if (!m.from.isAgent || !m.id.startsWith('peerhist_')) continue;
        if (peerSyncedRowCoversFinalContent(m.content, msg.content)) {
          LoggerService().info(
            'Suppressed local final save in $channelId — turn already mirrored '
            'by synced row ${m.id}',
            tag: 'AgentMessagingService',
          );
          return null;
        }
      }
      // Keep the local reply (remote transcript lacks it) but drop the
      // dangling quote reference.
      return Message(
        id: msg.id,
        content: msg.content,
        timestampMs: msg.timestampMs,
        from: msg.from,
        to: msg.to,
        type: msg.type,
        channelId: msg.channelId,
        metadata: msg.metadata,
      );
    } catch (e) {
      LoggerService().warning(
        'Synced-transcript dedupe failed for $channelId: $e',
        tag: 'AgentMessagingService',
        error: e,
      );
      return msg;
    }
  }

  /// 本机终态和主机回放抢同一主键时，后写的一方会撞上 UNIQUE。行已经在，
  /// 把 thinking 补上即可，不要再当成发送失败。
  Future<void> _saveAgentResponse(
    Message message,
    String agentId,
    String? channelId,
  ) async {
    try {
      await saveMessageToChannel(message, agentId, channelId: channelId);
    } catch (e) {
      if (!message.id.startsWith('peerhist_') || !_isDuplicateMessageId(e)) {
        rethrow;
      }
      final existing = await _db.getMessageById(message.id);
      if (existing != null) {
        await _keepLiveProgressOnRow(existing, message);
      }
      LoggerService().info(
        'Peer final ${message.id} already stored by history mirror',
        tag: 'AgentMessagingService',
      );
    }
  }

  Future<void> _keepLiveProgressOnRow(
    Map<String, dynamic> row,
    Message incoming,
  ) async {
    Map<String, dynamic>? existing;
    final raw = row['metadata'];
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) existing = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    final merged = peerProgressMetadataToMerge(
      existing: existing,
      incoming: incoming.metadata,
    );
    final messageId = row['id'] as String?;
    if (merged == null || messageId == null || messageId.isEmpty) return;
    await _db.updateMessageMetadata(messageId, merged);
  }

  bool _isDuplicateMessageId(Object error) {
    final text = error.toString();
    return text.contains('UNIQUE constraint failed') ||
        text.contains('code 1555');
  }

  String _peerFinalMessageId(String? requestId) {
    final stable = peerhistAgentMessageId(requestId);
    return stable.isEmpty ? _uuid.v4() : stable;
  }

  /// Send message via the P2P peer channel to a paired device's local agent.
  ///
  /// 消费方路径：把用户消息通过 [PeerAgentClientService] 经已配对设备的加密
  /// 通道转发给对端，对端用自己的本地 agent 执行并流式回传文本。多轮上下文由
  /// 对端按「来源设备 + 来源会话」隔离维护（本端会话 id 通过 sessionId 透传），
  /// 因此这里只发送当前这条消息；本端新开会话会在对端得到对应的干净新会话。
  Future<Message?> _sendViaPeerProtocol(
    Message userMessage,
    RemoteAgent agent, {
    void Function(String chunk)? onStreamChunk,
    void Function(Map<String, dynamic> actionData)? onActionConfirmation,
    void Function(Map<String, dynamic> formData)? onForm,
    void Function(Map<String, dynamic> metadata)? onMessageMetadata,
    String? sessionId,
    ACPCancellationToken? acpCancellationToken,
    List<AttachmentData>? attachments,
    void Function(int attempt, int total)? onReconnecting,
    bool deferredTurn = false,
    void Function()? onHostQueued,
    bool allowTurnRecovery = false,
    Object? instructionName,
  }) async {
    final sourcePeerId = agent.sourcePeerId;
    final sourceRemoteAgentId = agent.remoteAgentId;
    if (sourcePeerId == null || sourceRemoteAgentId == null) {
      throw Exception('Peer agent missing source_peer_id/remote_agent_id');
    }
    final dial = await PouchRosterDial.decideLive(
      fallbackPeerId: sourcePeerId,
      remoteAgentId: sourceRemoteAgentId,
      hubFingerprint: agent.metadata['roster_hub_fingerprint'] as String?,
    );
    if (dial.blocked) {
      throw Exception(PouchRosterDial.blockedMessage);
    }
    final peerId = dial.peerId ?? sourcePeerId;
    final remoteAgentId = dial.remoteAgentId ?? sourceRemoteAgentId;

    final effectiveChannelId = sessionId ?? '';
    final activeTask = ActiveTask(
      taskId: _uuid.v4(),
      agentId: agent.id,
      agentName: agent.name,
      channelId: effectiveChannelId,
      userMessageId: userMessage.id,
      userId: userMessage.from.id,
      userName: userMessage.from.name,
    );
    activeTask.onStreamChunk = onStreamChunk;
    activeTask.onMessageMetadata = onMessageMetadata;
    // Surface tool-call approvals (agent_approval_req relayed by the hub) to
    // the chat UI via the same card mechanism as the direct ACP flow.
    activeTask.onActionConfirmation = onActionConfirmation;
    // 排队回合会被后来开跑的回合顶出 _activeTasks；留一份自己的引用，
    // 收尾时才能确定性地释放前台占用。
    _trackOwnedTask(activeTask);
    if (deferredTurn) {
      _holdDeferredActiveTask(effectiveChannelId, activeTask);
    } else {
      _registerActiveTask(effectiveChannelId, activeTask);
    }
    ForegroundTaskService().acquireTask(agent.name);

    // Declared before the flush helper so its onFlushed closure can bridge the
    // partial row id into the persisted inflight record. Flush only fires after
    // the first chunk, which always follows onRequestStarted — peerRequestId is
    // non-null by then.
    String? peerRequestId;
    final flushHelper = StreamingFlushHelper.fromAgent(
      db: _db,
      activeTask: activeTask,
      agent: agent,
      channelId: effectiveChannelId,
      replyToId: userMessage.id,
      traceId: activeTask.taskId,
      onFlushed: (messageId) {
        final rid = peerRequestId;
        if (rid == null) return;
        PeerAgentClientService.instance
            .noteInflightPartialMessageId(rid, messageId);
      },
    );

    // For a synced remote session the local channelId is `psess_<remoteSessionId>`.
    // Strip the prefix so the bare remote sessionId is what reaches the peer,
    // hitting acp-proxy's pre-seeded mapping and resuming the exact upstream
    // session (no crossing). Regular channels pass their channelId as-is.
    final boundRemoteSessionId =
        remoteSessionIdFromChannelId(effectiveChannelId);
    final peerSessionId = boundRemoteSessionId ??
        (effectiveChannelId.isNotEmpty ? effectiveChannelId : null);

    // 不再每轮打包历史：主机侧的 agent_chat 帧没有 history 字段
    // （crates/protocol/src/frames.rs 的 AgentChat），会话由主机记录，
    // 主机按 session_key + seed 回放（见 crates/api/src/node_runtime.rs）。
    // 以前这里每轮回读 40 条消息发出去，主机一直是无视的。

    // Capture the latest approval so the final persisted message still carries
    // the card after sendChat completes and ChatController reloads from DB.
    Map<String, dynamic>? actionConfirmationData;
    final splitter = StreamContentSplitter();
    final infLogPeer = InferenceLogService.instance;
    final traceId = activeTask.taskId;
    infLogPeer.beginSession(
      sessionId: traceId,
      agentId: agent.id,
      agentName: agent.name,
      channelId: effectiveChannelId.isNotEmpty ? effectiveChannelId : null,
      executionMode: 'peer_dm',
      userMessage: userMessage.content,
      systemPrompt: json.encode({
        'peer_id': peerId,
        'remote_agent_id': remoteAgentId,
        'peer_session_id': peerSessionId,
        'user_message_id': userMessage.id,
      }),
    );
    infLogPeer.beginRound(traceId, requestSummary: 'Peer DM request');

    void publishMetadata(Map<String, dynamic> meta) {
      final merged = Map<String, dynamic>.from(activeTask.metadata ?? {});
      merged.addAll(meta);
      activeTask.metadata = merged;
      final progress = meta['progress_content'];
      if (progress is String) {
        // 同步进任务级进度缓冲，纯 thinking 阶段 flush 才能落库。
        activeTask.progressContent = progress;
      }
      activeTask.onMessageMetadata?.call(meta);
    }

    try {
      if (attachments != null) {
        for (final a in attachments) {
          if (a.exceedsSizeLimit) {
            throw Exception(
              '附件过大（上限 ${AttachmentData.maxSizeBytes ~/ (1024 * 1024)}MB）: '
              '${a.fileName}',
            );
          }
        }
      }

      final result = await PeerAgentClientService.instance.sendChat(
        peerId: peerId,
        remoteAgentId: remoteAgentId,
        // Host owns the pouch read hint now: send clean text so it can strip
        // stale hints, resolve the uploaded file ids itself, and persist a
        // clean bubble.
        message: ShepawSessionSlashCommands.expandForModel(userMessage.content),
        originalMessage: userMessage.content,
        allowRecovery: allowTurnRecovery,
        sessionId: peerSessionId,
        attachments: attachments,
        cancelToken: acpCancellationToken,
        localAgentId: agent.id,
        channelId: effectiveChannelId,
        userMessageId: userMessage.id,
        userId: userMessage.from.id,
        userName: userMessage.from.name,
        agentName: agent.name,
        replyToId: userMessage.replyTo,
        replyQuoteText: userMessage.replyQuoteText,
        instructionName: instructionName,
        onReconnecting: onReconnecting,
        onQueued: onHostQueued,
        onRequestStarted: (requestId) {
          peerRequestId = requestId;
          // 把「用户可见消息 → 主机 turn_id」这一环写进结构化诊断流。
          // 用户消息本身不带 request_id（只有回复行带），出包后 Agent 靠
          // 这条 turn.started 就能由 user_message_id 直接 join 到 turn。
          DiagnosticLogService.instance.record(
            level: DiagLevel.info,
            event: 'turn.started',
            message: 'peer request sent',
            requestId: requestId,
            channelId: effectiveChannelId,
            sessionId: peerSessionId,
            messageId: userMessage.id,
            traceId: traceId,
          );
          final spanId = TraceService.instance.addSpan(
            traceId: traceId,
            spanType: 'peer_request',
            name: 'agent_chat',
            metadata: {
              'request_id': requestId,
              'peer_id': peerId,
              'remote_agent_id': remoteAgentId,
              'peer_session_id': peerSessionId,
              'user_message_id': userMessage.id,
            },
          );
          TraceService.instance.endSpan(
            spanId,
            outputData: {'status': 'sent'},
          );
          publishMetadata({
            'request_id': requestId,
            'peer_id': peerId,
            'remote_agent_id': remoteAgentId,
          });
        },
        onChunk: (chunk) {
          // 任何入站帧都要刷新活动时刻：主机复位兜底靠它区分「正在收 chunk」
          // 和「终态帧丢了、任务永久挂着」。
          activeTask.markActivity();
          final answerDelta = splitter.onChunk(chunk);
          if (answerDelta.isNotEmpty) {
            activeTask.accumulatedContent += answerDelta;
            if (peerRequestId != null) {
              PeerAgentClientService.instance.noteInflightAnswer(
                peerRequestId!,
                activeTask.accumulatedContent,
              );
            }
            activeTask.onStreamChunk?.call(answerDelta);
            flushHelper.schedule();
            infLogPeer.onTextChunk(traceId, answerDelta);
          } else {
            final progressMeta = splitter.progressMetadataDelta();
            if (progressMeta != null) {
              publishMetadata(progressMeta);
              // thinking 帧也要启动 flush（理由同 ACP 路径）。
              flushHelper.schedule();
            }
            infLogPeer.onTextChunk(traceId, chunk);
          }
        },
        onMetadata: (data) {
          final processed = splitter.onMetadata(data);
          publishMetadata(processed);
          if (processed['progress_content'] is String &&
              (processed['progress_content'] as String).isNotEmpty) {
            flushHelper.schedule();
          }
        },
        onActionConfirmation: (data) {
          actionConfirmationData = Map<String, dynamic>.from(data);
          final meta = Map<String, dynamic>.from(activeTask.metadata ?? {});
          meta['action_confirmation'] = actionConfirmationData;
          activeTask.metadata = meta;
          // Prefer the live UI callback; if it was detached mid-turn, the
          // metadata above still lets loadMessages / reattach show the card.
          final cb = activeTask.onActionConfirmation;
          if (cb != null) {
            cb(data);
          } else {
            LoggerService().warning(
              'Peer approval arrived but UI callback was detached '
              '(confirmationId=${data['confirmation_id']}) — kept on ActiveTask.metadata',
              tag: 'PeerApproval',
            );
          }
        },
        onForm: (data) {
          final form = Map<String, dynamic>.from(data);
          // 卡片由 PeerAgentClientService 在收到 agent_form_req 时就落成独立
          // 消息行；这里只负责通知当前 UI 把它画出来。写进流式气泡 metadata
          // 会让同一轮出现第二张卡，重开页面还会再对账出一张。
          if (onForm != null) {
            onForm(form);
          } else {
            LoggerService().warning(
              'Peer form arrived but UI callback was detached '
              '(approvalId=${form['form_id']}) — card persisted as its own row',
              tag: 'PeerApproval',
            );
          }
        },
      );

      if (result.metadata?['queue_dropped'] == true) {
        // 用户在排队面板删掉了这条还没开跑的消息。不要落一条空回复或
        // 「已停止」，外层会把刚发出的用户气泡一并收掉。
        await flushHelper.deletePartial();
        infLogPeer.endRound(traceId, stopReason: 'cancelled');
        infLogPeer.endSession(traceId, InferenceStatus.cancelled);
        DiagnosticLogService.instance.record(
          level: DiagLevel.info,
          event: 'turn.finished',
          message: 'queued message removed before start',
          requestId: peerRequestId ?? result.requestId,
          channelId: effectiveChannelId.isNotEmpty ? effectiveChannelId : null,
          sessionId: peerSessionId,
          messageId: userMessage.id,
          traceId: traceId,
        );
        throw const QueuedMessageDiscarded();
      }

      activeTask.isComplete = true;
      activeTask.onTaskFinished?.call();

      final wasCancelled = acpCancellationToken?.isCancelled == true;
      if (wasCancelled) {
        activeTask.recordInterruption('user_cancelled');
      }

      infLogPeer.endRound(traceId,
          stopReason: wasCancelled ? 'cancelled' : 'stop');
      infLogPeer.endSession(
        traceId,
        wasCancelled ? InferenceStatus.cancelled : InferenceStatus.completed,
      );

      // Prefer splitter answer (progress stripped). On cancel, always leave a
      // visible "[Stopped]" marker — including progress-only turns — so a
      // subsequent loadMessages cannot look like "no reply".
      final content = buildPeerFinalContent(
        answerContent: splitter.answerContent,
        progressContent: splitter.progressContent,
        accumulatedContent: activeTask.accumulatedContent,
        resultContent: result.content,
        wasCancelled: wasCancelled,
      );

      // 主机 idle 收口（live done 丢了）且 durable 终稿还没落地：绝不能
      // 把空 content 兜底成 "Task completed" 空气泡——之后到达的更短
      // durable 正文会被长度规则盖不回来。删掉 streaming 占位后直接返回，
      // 正文交给 durable message.created / 恢复票据。
      if (result.metadata?['host_idle'] == true &&
          content.isEmpty &&
          activeTask.accumulatedContent.isEmpty) {
        await flushHelper.deletePartial();
        DiagnosticLogService.instance.record(
          level: DiagLevel.info,
          event: 'turn.finished',
          message: 'host idle settled turn without local final text',
          requestId: peerRequestId,
          channelId: effectiveChannelId.isNotEmpty ? effectiveChannelId : null,
          sessionId: peerSessionId,
          messageId: userMessage.id,
          traceId: traceId,
        );
        return null;
      }

      // 提问转入回合外等待：这一轮没有任何正文，不能把「用户还没回答」
      // 写成一条 "Task completed"。已经流出去的正文照旧保留。
      if (result.metadata?['deferred'] == true &&
          content.isEmpty &&
          activeTask.accumulatedContent.isEmpty) {
        // 正常路径在下面删流式占位行；这里提前返回也得删，否则库里留下一条
        // status=streaming 的空回复，气泡一直转圈。
        await flushHelper.deletePartial();
        DiagnosticLogService.instance.record(
          level: DiagLevel.info,
          event: 'turn.deferred',
          message: 'peer request waiting for user input',
          requestId: peerRequestId,
          channelId: effectiveChannelId,
          sessionId: peerSessionId,
          messageId: userMessage.id,
          traceId: traceId,
        );
        return null;
      }

      // 回合终态写进结构化流：turn.no_terminal 检查器要有配对的另一端，
      // 否则每个正常回合都会被误报成卡死。
      final terminalFailed = wasCancelled ||
          result.metadata?['status'] == 'error' ||
          result.metadata?['error'] != null;
      DiagnosticLogService.instance.record(
        level: terminalFailed ? DiagLevel.warn : DiagLevel.info,
        event: terminalFailed ? 'turn.error' : 'turn.finished',
        message: terminalFailed
            ? 'peer request ended without a normal answer'
            : 'peer request completed',
        requestId: peerRequestId ?? result.requestId,
        channelId: effectiveChannelId,
        sessionId: peerSessionId,
        messageId: userMessage.id,
        traceId: traceId,
      );

      final meta = <String, dynamic>{
        'trace_id': traceId,
        'peer_id': peerId,
        'remote_agent_id': remoteAgentId,
        if (peerRequestId != null || result.requestId != null)
          'request_id': peerRequestId ?? result.requestId,
        if (peerSessionId != null) 'peer_session_id': peerSessionId,
        'user_message_id': userMessage.id,
      };
      if (result.metadata != null) meta.addAll(result.metadata!);
      meta.addAll(splitter.finalProgressMetadata());
      meta['trace_id'] = traceId;
      if (peerRequestId != null || result.requestId != null) {
        meta['request_id'] = peerRequestId ?? result.requestId;
      }
      if (wasCancelled) {
        meta['status'] = 'stopped';
        meta['interruption_reason'] = 'user_cancelled';
      }
      // Prefer the live task metadata — the approval tap merged the user's
      // verdict into it — over the snapshot captured when the card arrived,
      // so the persisted message keeps the selected state across reloads.
      final liveAc =
          activeTask.metadata?['action_confirmation'] as Map<String, dynamic>?;
      final relayedAc = meta['action_confirmation'] as Map<String, dynamic>?;
      if (liveAc != null) {
        meta['action_confirmation'] = liveAc;
      } else if (actionConfirmationData != null) {
        meta['action_confirmation'] = actionConfirmationData;
      } else if (relayedAc != null) {
        relayedAc['confirmation_context'] ??= 'peer';
        meta['action_confirmation'] = relayedAc;
      }
      // 表单卡不随回复正文落库：它有自己的确定性消息行。
      activeTask.metadata = meta;

      await flushHelper.deletePartial();

      final finalMsg = Message(
        id: _peerFinalMessageId(peerRequestId ?? result.requestId),
        content: content,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        from: MessageFrom(id: agent.id, type: 'agent', name: agent.name),
        to: MessageFrom(
          id: userMessage.from.id,
          type: 'user',
          name: userMessage.from.name,
        ),
        type: MessageType.text,
        replyTo: userMessage.id,
        metadata: meta.isEmpty ? null : meta,
      );
      // 主机 message.created / 历史同步可能已经把这一行写进库。
      // 去重返回 null 表示不用再插，但回合是成功的，调用方不能把它当成没收到回复。
      final toSave =
          await _dedupeAgainstSyncedTranscript(finalMsg, effectiveChannelId);
      if (toSave != null) return toSave;
      return _alreadyMirroredReply(finalMsg);
    } catch (e) {
      await flushHelper.deletePartial();
      infLogPeer.endRound(traceId, stopReason: 'error');
      infLogPeer.endSession(traceId, InferenceStatus.error, error: '$e');
      // onRequestStarted 在控制帧发出之前就写了 turn.started：离线发送、
      // 超时、落库异常都必须补一条终态，否则巡检会把「立刻失败」误判成卡死。
      DiagnosticLogService.instance.record(
        level: DiagLevel.warn,
        event: 'turn.error',
        message: 'peer request failed before or during response',
        requestId: peerRequestId,
        channelId: effectiveChannelId,
        sessionId: peerSessionId,
        messageId: userMessage.id,
        traceId: traceId,
        error: e,
      );
      rethrow;
    }
  }

  /// Send message via generic HTTP protocol
  Future<Message?> _sendViaGenericProtocol(
      Message userMessage, RemoteAgent agent) async {
    try {
      // This is a placeholder for custom protocol implementations
      // For now, return a simple response
      return Message(
        id: _uuid.v4(),
        content: 'Received your message: ${userMessage.content}',
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        from: MessageFrom(
          id: agent.id,
          type: 'agent',
          name: agent.name,
        ),
        to: MessageFrom(
          id: userMessage.from.id,
          type: 'user',
          name: userMessage.from.name,
        ),
        type: MessageType.text,
        replyTo: userMessage.id,
      );
    } catch (e) {
      throw Exception('Generic protocol error: $e');
    }
  }

  /// 把一回合交给主机（储物袋 relay），并等待主机回包。
  ///
  /// 本机不再跑模型：主机惜宝和遗留的 `llm_provider` agent 都走这里。
  Future<Message?> _relayHostTurn({
    required String content,
    required RemoteAgent agent,
    required String userId,
    required String userName,
    String? channelId,
    String? replyToId,
    String? replyQuoteText,
    void Function(String chunk)? onStreamChunk,
    void Function(Map<String, dynamic> metadata)? onMessageMetadata,
    CliApprovalHandler? onOsToolConfirmation,
    List<AttachmentData>? attachments,
    Message? existingUserMessage,
    String? userMessageId,
    Object? instructionName,
    bool deferredTurn = false,

    /// 主机 `session_ack{queued}`：透传给 `forwardDm(onQueued:)`，让控制器
    /// 在误判空闲时原子撤回乐观气泡 / 空占位 / 共用状态。
    void Function()? onHostQueued,
  }) async {
    LoggerService().info('Relaying turn to host', tag: 'AgentMessagingService');

    // Create user message (skip if pre-existing attachment message provided).
    // 排队回合不提前落库：主机只在出队开跑时写这一行。
    Message userMessage;
    if (existingUserMessage != null) {
      userMessage = existingUserMessage;
      LoggerService().debug('Using existing user message: ${userMessage.id}',
          tag: 'AgentMessagingService');
    } else {
      userMessage = Message(
        id: (userMessageId != null && userMessageId.isNotEmpty)
            ? userMessageId
            : _uuid.v4(),
        content: content,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        from: MessageFrom(id: userId, type: 'user', name: userName),
        to: MessageFrom(id: agent.id, type: 'agent', name: agent.name),
        type: MessageType.text,
        replyTo: replyToId,
        metadata: _userMessageMetadata(
          content: content,
          attachments: attachments,
          instructionName: instructionName,
          replyQuoteText: replyQuoteText,
        ),
      );
      if (!deferredTurn) {
        await saveMessageToChannel(userMessage, agent.id, channelId: channelId);
        LoggerService()
            .debug('User message saved', tag: 'AgentMessagingService');
      }
    }

    final route = await PouchTurnRelay.currentRoute();
    if (!route.runLocal) {
      // 惜宝的字原来只进当前页面。离开页面后回调没了，本机库要等她说完
      // 才有回复。登记成进行中的任务后，离开时能写入缓存，回来能接上。
      final turnChannelId = channelId ?? '';
      ActiveTask? task;
      StreamingFlushHelper? flush;
      if (turnChannelId.isNotEmpty) {
        task = ActiveTask(
          taskId: _uuid.v4(),
          agentId: agent.id,
          agentName: agent.name,
          channelId: turnChannelId,
          userMessageId: userMessage.id,
          userId: userId,
          userName: userName,
        );
        task.onStreamChunk = onStreamChunk;
        task.onMessageMetadata = onMessageMetadata;
        if (deferredTurn) {
          _holdDeferredActiveTask(turnChannelId, task);
        } else {
          _registerActiveTask(turnChannelId, task);
        }
        ForegroundTaskService().acquireTask(agent.name);
        flush = StreamingFlushHelper.fromAgent(
          db: _db,
          activeTask: task,
          agent: agent,
          channelId: turnChannelId,
          replyToId: userMessage.id,
          traceId: task.taskId,
        );
      }
      // 主机下发的思考和工具步骤：结构同单聊外部 Agent 的 agent_metadata，
      // 用同一个拆分器合并，正文照旧走 onStreamChunk。
      final splitter = StreamContentSplitter();
      void publishMetadata(Map<String, dynamic> meta) {
        if (task == null) {
          onMessageMetadata?.call(meta);
          return;
        }
        final merged = Map<String, dynamic>.from(task.metadata ?? {});
        merged.addAll(meta);
        task.metadata = merged;
        final progress = meta['progress_content'];
        if (progress is String) task.progressContent = progress;
        task.markActivity();
        task.onMessageMetadata?.call(meta);
        flush?.schedule();
      }

      final ({String text, String? agentMessageId, bool hostIdle}) result;
      try {
        result = await PouchTurnRelay.instance.forwardDm(
          onRequestStarted: (requestId) {
            if (task == null) return;
            // 主机 idle 精确认领就靠这个 id；relay 内部生成，必须在发帧前
            // 回填，否则惜宝主链丢 live done 后永远收不掉 typing / FGS。
            final merged = Map<String, dynamic>.from(task.metadata ?? {});
            merged['request_id'] = requestId;
            task.metadata = merged;
          },
          hostPeerId: route.hostPeerId!,
          agentId:
              relaysHostSheTurn(agent) ? hostSheTurnAgentId(agent) : agent.id,
          content: content,
          userId: userId,
          userName: userName,
          channelId: channelId,
          userMessageId: userMessage.id,
          replyToId: userMessage.replyTo,
          replyQuoteText: userMessage.replyQuoteText,
          instructionName: instructionName,
          attachments: attachments,
          onMetadata: (data) => publishMetadata(splitter.onMetadata(data)),
          onThinking: (chunk) {
            splitter.onThinkingChunk(chunk);
            final delta = splitter.progressMetadataDelta();
            if (delta != null) publishMetadata(delta);
          },
          // 主机把这条收进队列时撤回本机误判空闲时抢先建的 UI。
          onQueued: onHostQueued,
          onStreamChunk: (chunk) {
            if (task == null) {
              onStreamChunk?.call(chunk);
              return;
            }
            task.accumulatedContent += chunk;
            task.markActivity();
            task.onStreamChunk?.call(chunk);
            flush?.schedule();
          },
          onInteractionRequest:
              (agentId, agentName, interactionType, data) async {
            if (interactionType != 'os_tool' || onOsToolConfirmation == null) {
              return null;
            }
            final riskName = data['risk'] as String? ?? '';
            final risk = os_exec.RiskLevel.values.asNameMap()[riskName] ??
                os_exec.RiskLevel.highRisk;
            final args = data['args'];
            final approved = await onOsToolConfirmation(
              data['tool_name'] as String? ?? '',
              args is Map ? args.cast<String, dynamic>() : <String, dynamic>{},
              risk,
              channelId: channelId,
              agentId: agent.id,
            );
            return {'approved': approved};
          },
        );
        await flush?.deletePartial();
        // 主机 idle 收口（live done 丢了）没有终稿：durable message.created
        // 会落完整回复，恢复票据兜底。这里绝不能拿空 content 存一条随机
        // UUID 的空气泡，否则和 durable 正文变成两条。
        if (result.hostIdle) {
          return null;
        }
        final progressMeta = splitter.finalProgressMetadata();
        final agentResponse = Message(
          id: result.agentMessageId ?? _uuid.v4(),
          content: result.text,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
          from: MessageFrom(id: agent.id, type: 'agent', name: agent.name),
          to: MessageFrom(id: userId, type: 'user', name: userName),
          type: MessageType.text,
          metadata: progressMeta.isEmpty ? null : progressMeta,
        );
        try {
          await saveMessageToChannel(
            agentResponse,
            agent.id,
            channelId: channelId,
          );
        } catch (error) {
          final duplicate = result.agentMessageId != null &&
              error.toString().contains('UNIQUE');
          if (!duplicate) rethrow;
        }
        return agentResponse;
      } catch (e) {
        await flush?.deletePartial();
        rethrow;
      } finally {
        flush?.cancel();
        // 没开跑就收尾的排队回合：从挂起表里摘掉，别让下一条回合误接管。
        // 前台计数 / dbSaveCompleter 由下面的 releaseTrackedDmTask 收口。
        _dropHeldTask(turnChannelId, userMessage.id);
        if (task != null) {
          releaseTrackedDmTask(
            activeTasks: _activeTasks,
            channelId: turnChannelId,
            task: task,
            updateTypingAgentIds: updateTypingAgentIds,
            releaseForegroundTask: releaseForegroundTask,
          );
        }
      }
    }

    final notice = Message(
      id: _uuid.v4(),
      content: '模型已经搬到 Hub，这台设备不再调用。',
      timestampMs: DateTime.now().millisecondsSinceEpoch,
      from: MessageFrom(id: 'system', type: 'system', name: 'System'),
      type: MessageType.system,
    );
    await saveMessageToChannel(notice, agent.id, channelId: channelId);
    return notice;
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  /// 主机不可达 / 正忙时落在会话里的系统消息。
  ///
  /// 以前这种情况会把消息加密投进 Channel 信箱，等主机上线来取。主机常开之后
  /// 不需要暂存了 —— 发不出去就直接告诉用户，别让他以为发出去了。
  Message _systemNotice(String content) => Message(
        id: _uuid.v4(),
        content: content,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        from: MessageFrom(id: 'system', type: 'system', name: 'System'),
        type: MessageType.system,
      );
}

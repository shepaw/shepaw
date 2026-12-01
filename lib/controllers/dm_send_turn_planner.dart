import '../models/client_device_info.dart';
import '../models/instruction_message.dart';
import '../models/message.dart';
import '../peer/services/session_runtime_mirror.dart' show QueuedItem;
import 'chat_streaming_text.dart';

/// Parsed `onRequestHistory` / pending-history payload.
class HistoryRequestInfo {
  final String reason;
  final String requestId;
  final int requestedCount;

  const HistoryRequestInfo({
    required this.reason,
    required this.requestId,
    required this.requestedCount,
  });

  factory HistoryRequestInfo.fromMap(Map<String, dynamic> data) {
    return HistoryRequestInfo(
      reason: data['reason'] as String? ?? 'Agent needs more context',
      requestId: data['request_id'] as String? ?? '',
      requestedCount: data['requested_count'] as int? ?? 40,
    );
  }
}

/// Outcome of one history-supplement round.
enum HistorySupplementRoundAction {
  /// Service returned null — no more history.
  noMoreHistory,

  /// Agent asked for still more history.
  needMoreHistory,

  /// Supplement delivered; agent can re-answer.
  reanswerReady,
}

class HistorySupplementRoundDecision {
  final HistorySupplementRoundAction action;
  final int actualSentCount;
  final String? nextReason;
  final int? nextRequestedCount;
  final bool deleteEmptySupplementMessage;

  const HistorySupplementRoundDecision({
    required this.action,
    this.actualSentCount = 0,
    this.nextReason,
    this.nextRequestedCount,
    this.deleteEmptySupplementMessage = false,
  });
}

/// Post-send decisions for DM async-confirmation vs sync turns.
class DmAsyncTurnDecision {
  /// Hook ActiveTask.onTaskFinished and skip finally cleanup.
  final bool awaitingAsyncTask;

  /// Show `chat_responseError` when agentResponse is null.
  final bool showNullResponseError;

  /// Call loadMessages() before leaving processMessage.
  final bool loadMessagesNow;

  const DmAsyncTurnDecision({
    required this.awaitingAsyncTask,
    required this.showNullResponseError,
    required this.loadMessagesNow,
  });
}

/// 流式占位在列表里的三种状态。
///
/// `absent`（外部刷新把占位顶掉）和 `hasContent`（这一轮其实开跑了）以前
/// 都返回 false，撤回逻辑会把「占位被顶掉」误判成「不能撤」，留下孤儿用户
/// 气泡和 SQLite 行。
enum StreamingPlaceholderState { absent, empty, hasContent }

/// 快照一条乐观回合占位前的流式锚点，撤回时原样交还给上一轮。
class DmStreamingAnchor {
  final String messageId;
  final String? fromId;
  final int? beganAtMs;
  final int? lastActivityAtMs;
  final String content;

  const DmStreamingAnchor({
    required this.messageId,
    required this.fromId,
    required this.beganAtMs,
    required this.lastActivityAtMs,
    required this.content,
  });
}

/// Pure planners for DM [ChatController.processMessage] turn bookkeeping.
class DmSendTurnPlanner {
  DmSendTurnPlanner._();

  static const maxHistorySupplementRounds = 3;

  /// 一条仍在主机队列里的回合，按 `user_message_id` 取最新编辑正文。
  ///
  /// 主机出队时先把 item 弹出再广播 `session.state(running, queue=[])`，所以
  /// 只能在**条目还在队列里时**把正文缓存下来；等到激活那一刻再查必然是空的。
  /// 主机 previews 的 id 是裸 id，本机乐观 id 可能带 `peerhist_` 壳，两边都比。
  static String? latestQueuedContent({
    required Iterable<QueuedItem> queue,
    required String userMessageId,
    required String bareId,
  }) {
    for (final item in queue) {
      final candidate = item.userMessageId;
      if (candidate == null || candidate.isEmpty) continue;
      if (candidate == userMessageId ||
          DmSendTurnPlanner.bareMessageIdOf(candidate) == bareId) {
        return item.content.isNotEmpty ? item.content : null;
      }
    }
    return null;
  }

  /// 与 `peer_inflight_turn.dart` 的 `bareMessageId` 同口径，避免给纯 planner
  /// 引入服务层依赖（peerhist_ 壳）。
  static String bareMessageIdOf(String id) =>
      id.startsWith('peerhist_') ? id.substring('peerhist_'.length) : id;

  /// 快照一条乐观回合占位前的流式锚点，撤回时原样交还给上一轮。
  static DmStreamingAnchor? snapshotStreamingAnchor(
    ChatStreamingSession streaming,
  ) {
    final id = streaming.messageId;
    if (id == null || id.isEmpty) return null;
    return DmStreamingAnchor(
      messageId: id,
      fromId: streaming.fromId,
      beganAtMs: streaming.beganAtMs,
      lastActivityAtMs: streaming.lastActivityAtMs,
      content: streaming.content,
    );
  }

  /// 把流式锚点交还给上一轮。
  ///
  /// [replacedId] 是本回合抢先 `begin()` 的占位 id：锚点已经回到上一轮、
  /// 或者被更新的回合接管时一律不动，避免把上一轮已累积的正文截断。
  /// 没有上一轮锚点时才 `clear()`，保证撤回的回合不留下「幽灵 ...」。
  static void restoreStreamingAnchor(
    ChatStreamingSession streaming, {
    required DmStreamingAnchor? previous,
    required String replacedId,
  }) {
    final current = streaming.messageId;
    if (current == previous?.messageId) return;
    if (current != null && current != replacedId) return;
    if (previous == null) {
      streaming.clear();
      return;
    }
    streaming.messageId = previous.messageId;
    streaming.fromId = previous.fromId;
    streaming.beganAtMs = previous.beganAtMs;
    streaming.lastActivityAtMs = previous.lastActivityAtMs;
    streaming.content = previous.content;
  }

  /// 占位状态三态判定：`absent` 与 `hasContent` 必须能区分开。
  static StreamingPlaceholderState inspectStreamingPlaceholder({
    required List<Message> messages,
    required String streamingId,
  }) {
    final at = messages.indexWhere((message) => message.id == streamingId);
    if (at < 0) return StreamingPlaceholderState.absent;
    return messages[at].content.trim().isEmpty
        ? StreamingPlaceholderState.empty
        : StreamingPlaceholderState.hasContent;
  }

  /// Optimistic user + streaming agent bubbles shown before the network round-trip.
  ///
  /// [userMessageId] defaults to `temp_user_$now` when omitted; callers that
  /// persist the user row under a known UUID should pass that id so the
  /// in-memory bubble, local SQLite row, and host `user_message_id` all share
  /// the exact same id.
  static ({Message user, Message streaming}) buildOptimisticPair({
    required String content,
    required String userId,
    required String userName,
    required String agentId,
    required String agentName,
    String? userMessageId,
    String? replyToId,

    /// 引用回复时选中的部分文字（可选）；为空表示引用整条消息。
    String? replyQuoteText,

    /// 指令集标题：写入乐观消息 metadata，气泡只展示标题（内容隐式投递）。
    Object? instructionName,
    int? nowMs,
  }) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    Map<String, dynamic>? metadata;
    metadata = instructionMessageMetadata(instructionName, metadata);
    if (replyQuoteText != null && replyQuoteText.isNotEmpty) {
      metadata ??= <String, dynamic>{};
      metadata['reply_quote'] = replyQuoteText;
    }
    metadata = ClientDeviceInfo.stampMetadata(metadata);
    final user = Message(
      id: (userMessageId != null && userMessageId.isNotEmpty)
          ? userMessageId
          : 'temp_user_$now',
      content: content,
      timestampMs: now,
      from: MessageFrom(id: userId, type: 'user', name: userName),
      to: MessageFrom(id: agentId, type: 'agent', name: agentName),
      type: MessageType.text,
      replyTo: replyToId,
      metadata: metadata,
    );
    final streaming = ChatStreamingText.placeholder(
      id: 'streaming_$now',
      from: MessageFrom(id: agentId, type: 'agent', name: agentName),
      to: MessageFrom(id: userId, type: 'user', name: userName),
      timestampMs: now + 1,
    );
    return (user: user, streaming: streaming);
  }

  /// 流式占位必须紧挨在它要回答的那条用户消息后面。
  ///
  /// 直接 `add` 到列表末尾时，排队期间又发出去的消息会被这条回复盖住；
  /// 先加占位再加用户消息时，空的「...」会冒到提问上面。
  static void placeStreamingAfterUser({
    required List<Message> messages,
    required Message user,
    required Message streaming,
  }) {
    messages.removeWhere((message) => message.id == streaming.id);
    final at = messages.indexWhere((message) => message.id == user.id);
    if (at < 0) {
      messages.add(streaming);
      return;
    }
    messages.insert(at + 1, streaming);
  }

  /// 主机把这条收进队列时，还没内容的流式占位不该留在对话里。
  ///
  /// 它和排队条是同一条消息的两份展示；空占位还会带着停止按钮，
  /// 把上一轮的输出态抢走。已经写出正文的不删。
  static bool dropEmptyStreamingPlaceholder({
    required List<Message> messages,
    required String streamingId,
  }) {
    if (inspectStreamingPlaceholder(
          messages: messages,
          streamingId: streamingId,
        ) !=
        StreamingPlaceholderState.empty) {
      return false;
    }
    messages.removeWhere((message) => message.id == streamingId);
    return true;
  }

  /// 主机判定 queued（App 误判空闲）时的原子撤回契约。
  ///
  /// 只在流式占位还是空 / 已被外部刷新顶掉的时候撤：占位已经写出正文说明
  /// 这一轮其实开跑了，迟到的 queued 不能把正在输出的回合清掉。返回需要删
  /// 的本地 SQLite 行 id；null 表示本次不撤，调用方一个共用状态都不能碰。
  static List<String>? withdrawQueuedOnHostAck({
    required List<Message> messages,
    required Map<String, Message> messageIdMap,
    required String userMessageId,
    required String streamingId,
    List<String> attachmentMessageIds = const <String>[],
  }) {
    final placeholder = inspectStreamingPlaceholder(
      messages: messages,
      streamingId: streamingId,
    );
    // 占位写出正文 = 本回合真的开跑了，迟到的 queued 不能截断输出。
    if (placeholder == StreamingPlaceholderState.hasContent) return null;
    if (placeholder == StreamingPlaceholderState.empty) {
      messages.removeWhere((message) => message.id == streamingId);
    }
    messageIdMap.remove(streamingId);
    // absent 也要继续撤：外部 reload 顶掉占位不代表用户气泡 / 本地行可以留着。
    final withdrawn = <String>[];
    for (final id in <String>[userMessageId, ...attachmentMessageIds]) {
      if (id.isEmpty || withdrawn.contains(id)) continue;
      final inList = messages.any((message) => message.id == id);
      messages.removeWhere((message) => message.id == id);
      messageIdMap.remove(id);
      // 用户气泡即使没上屏也要删一次：非 defer 路径服务层已提前落 SQLite。
      if (inList || id == userMessageId) withdrawn.add(id);
    }
    return withdrawn;
  }

  static HistorySupplementRoundDecision evaluateSupplementRound({
    required bool supplementIsNull,
    required int actualSentCount,
    required String messageContent,
    Map<String, dynamic>? pendingHistoryRequest,
  }) {
    if (supplementIsNull) {
      return const HistorySupplementRoundDecision(
        action: HistorySupplementRoundAction.noMoreHistory,
      );
    }
    if (pendingHistoryRequest != null) {
      final next = HistoryRequestInfo.fromMap(pendingHistoryRequest);
      return HistorySupplementRoundDecision(
        action: HistorySupplementRoundAction.needMoreHistory,
        actualSentCount: actualSentCount,
        nextReason: next.reason,
        nextRequestedCount: next.requestedCount,
        deleteEmptySupplementMessage: messageContent.isEmpty,
      );
    }
    return HistorySupplementRoundDecision(
      action: HistorySupplementRoundAction.reanswerReady,
      actualSentCount: actualSentCount,
    );
  }

  /// Decide async hook / null-response snackbar / immediate reload after send.
  static DmAsyncTurnDecision afterAgentSend({
    required bool supportsAsyncConfirmation,
    required bool hasChannel,
    required bool hasActiveTask,
    required bool handledHistorySupplement,
    required bool agentResponseIsNull,
  }) {
    final awaiting = supportsAsyncConfirmation && hasChannel && hasActiveTask;
    final showNullError = !handledHistorySupplement &&
        agentResponseIsNull &&
        !supportsAsyncConfirmation;
    return DmAsyncTurnDecision(
      awaitingAsyncTask: awaiting,
      showNullResponseError: showNullError,
      loadMessagesNow: !awaiting,
    );
  }
}

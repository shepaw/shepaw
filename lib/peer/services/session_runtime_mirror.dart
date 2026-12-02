import 'dart:async';

import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:uuid/uuid.dart';

import 'peer_inflight_turn.dart' show bareMessageId;

/// 主机「本会话已经没有在途回合」的权威信号，交给组合根收口本机 DM 任务。
///
/// [terminalTurnIds] 是这一批 `session.state` 帧里主机通过
/// `last_terminal.turn_id` 明确宣告已终态的 request id 集合（可能跨多帧累积）。
/// 组合根只认领 `ActiveTask.metadata['request_id']` 命中这个集合的任务；
/// **不**按「信号到达时刻 − 任务创建时刻」猜陈旧，否则 `events_sync` 回放
/// 6 小时前的旧 idle 会把用户刚发的下一轮误收掉。
///
/// [terminalReasons] 是 turnId → 主机 `last_terminal.reason` 的映射
/// （`end_turn` / `deferred` / `cancelled` / `error` / `timeout_*`）。解挂
/// send Future 时必须按它分派：deferred 要带 `deferred:true` 才不会写出
/// 「Task completed」，error/cancelled 要走错误终态而不是假装成功。
///
/// [seenTurnIds] 是主机曾在 running / queue 里登记过的 request id，用作
/// 「主机受理过这一轮」的凭据。复位兜底只认这些 id，把「本地已建任务、
/// 控制帧还没发出去」的任务排除在外。
///
/// [atMs] 取主机 `snapshot()["at"]`（标准 epoch ms，与本机同尺度），只用于
/// 诊断与「主机时钟快到未来」的整批作废判定，不参与收口判据。
/// [fromReset] 表示来自换 hub / 全量快照缺会话的直接复位，而不是某条
/// `session.state` 帧；这种路径没有逐帧终态凭据，才允许按静默期兜底。
/// 主机 `last_terminal.reason` 是任意透传字符串（`end_reason` 原样透传）。
/// 只有这一组是**明确失败**；其余（含 `end_turn` / `deferred` /
/// `reply_settle` / `timeout_explained` / `cursor_notice` / 未来新增的
/// 带正文 `agent_done`）都必须当成正常终态，不能写成错误系统消息、
/// 也不能删掉已经流出的正文。
///
/// 依据：shepaw-cli/crates/session/src/resume.rs 的 end_reason 全集与
/// crates/engines/src/stdio.rs 里 `timeout_explained` / `cursor_notice`
/// 实际是 `TurnEnd::Finished`（带正文）而非失败。
const Set<String> kHostFailureReasons = <String>{
  'cancelled',
  'error',
  'lost',
  'node_offline',
  'hub_restart',
  'timeout',
  'timeout_turn',
  'timeout_hard',
  'superseded',
  // 注意：`timeout_idle` **不在**失败集合。同一个字符串在主机有两种含义：
  // crates/engines/src/stdio.rs:1946-1953 可以是带部分正文的
  // TurnEnd::Finished，crates/api/src/lib.rs:4572-4602 才是强制错误。
  // 按正常终态处理可保留已流出的正文并交给 durable message.created 裁决；
  // 误判成失败会删 partial、写错误系统气泡、让 DispatchService 误判。
};

/// 主机的终态是不是明确失败（要走错误闭环而非合成成功 done）。
bool isHostTerminalFailure(String reason) =>
    kHostFailureReasons.contains(reason.trim());

class HostIdleSignal {
  final String sessionKey;
  final Set<String> terminalTurnIds;
  final Map<String, String> terminalReasons;
  final Set<String> seenTurnIds;
  final int atMs;
  final int revision;
  final String hubId;
  final bool fromReset;

  const HostIdleSignal({
    required this.sessionKey,
    required this.terminalTurnIds,
    required this.terminalReasons,
    required this.seenTurnIds,
    required this.atMs,
    required this.revision,
    required this.hubId,
    required this.fromReset,
  });
}

/// 回放/快照收敛后统一发出的主机 idle 通知。
///
/// **不在 `apply()` 里逐帧同步触发**：`events_sync` 按序回放历史
/// `session.state`，中间那条 idle(revN) 后面可能紧跟 running(revN+1)。逐帧
/// 发信号会让「旧 idle + 新回合」的窗口误收正在跑的任务。收敛点
/// （[SessionRuntimeMirror.flushHostIdle]）复核最终态后再发一次。
typedef HostIdleCallback = void Function(HostIdleSignal signal);

/// 主机 `session.state` 快照在 App 侧的镜像。
///
/// **App 不再自己判断回合是否结束**：气泡的「正在输出」、发送闸门、排队条
/// 全部是这份状态的函数。主机是唯一 writer，App 只按 `revision` 应用快照。
/// 帧丢了也没关系：live `hub_event` 与 `events_sync_resp` / `session_snapshot_resp`
/// 都是全量快照，重放天然幂等。

class QueuedItem {
  final String requestId;
  final int position;
  final String preview;

  /// 完整正文。队列编辑面板要用它，`preview` 是截断的，拿来编辑会丢字。
  final String content;

  /// 主机 previews() 的增量元数据；老主机没有这些字段时一律用默认值。
  final String? userMessageId;
  final String? replyToId;
  final String? replyQuote;
  final int attachmentCount;
  final List<String> attachmentNames;

  /// DEPRECATED（只保留老主机兼容解析，撤回路径已不读本字段）。
  ///
  /// 旧主机 `previews()` 曾随排队条下发 `attachment_uris`；新主机已停止
  /// 下发，撤回时一律改用 `queue_ack.removed_attachments` 的
  /// 「file_name + pouch_uri」配对（`QueueMutationAck.removedAttachments`）重建
  /// 待发送附件。字段与解析留着只是让旧快照仍能被无损投影 / copy，别再拿它
  /// 判断某个排队条有没有附件。老主机没有该字段时恒为空列表。
  final List<String> attachmentUris;
  final String? instructionName;
  final int? queuedAtMs;

  /// 只由本机乐观入队产生，主机快照里不会出现。
  final bool optimistic;

  const QueuedItem({
    required this.requestId,
    required this.position,
    required this.preview,
    this.content = '',
    this.userMessageId,
    this.replyToId,
    this.replyQuote,
    this.attachmentCount = 0,
    this.attachmentNames = const <String>[],
    this.attachmentUris = const <String>[],
    this.instructionName,
    this.queuedAtMs,
    this.optimistic = false,
  });

  factory QueuedItem.fromJson(Map<dynamic, dynamic> json) {
    final preview = (json['preview'] as String?) ?? '';
    final names = json['attachment_names'] is List
        ? (json['attachment_names'] as List)
            .whereType<String>()
            .toList(growable: false)
        : const <String>[];
    // 老主机兼容解析：只收非空字符串 uri；非字符串 / 空串一律跳过。
    // 该字段已不再供撤回使用，这里也不再按 pouch:// 前缀过滤（老主机可能
    // 给别的引用形式），投影只是原样保留，别丢字段。
    final uris = json['attachment_uris'] is List
        ? (json['attachment_uris'] as List)
            .whereType<String>()
            .where((uri) => uri.trim().isNotEmpty)
            .toList(growable: false)
        : const <String>[];
    return QueuedItem(
      requestId: (json['request_id'] as String?) ?? '',
      position: (json['position'] as num?)?.toInt() ?? 0,
      preview: preview,
      content: (json['content'] as String?) ?? preview,
      userMessageId: json['user_message_id'] as String?,
      replyToId: json['reply_to_id'] as String?,
      replyQuote: json['reply_quote'] as String?,
      attachmentCount:
          (json['attachment_count'] as num?)?.toInt() ?? names.length,
      attachmentNames: names,
      attachmentUris: uris,
      instructionName: json['instruction_name'] as String?,
      queuedAtMs: (json['queued_at_ms'] as num?)?.toInt(),
    );
  }

  /// 投影用的 copy helper：不传的字段一律保留，绝不伪造主机元数据。
  QueuedItem copyWith({
    String? requestId,
    int? position,
    String? preview,
    String? content,
    String? userMessageId,
    String? replyToId,
    String? replyQuote,
    int? attachmentCount,
    List<String>? attachmentNames,
    List<String>? attachmentUris,
    String? instructionName,
    int? queuedAtMs,
    bool? optimistic,
  }) =>
      QueuedItem(
        requestId: requestId ?? this.requestId,
        position: position ?? this.position,
        preview: preview ?? this.preview,
        content: content ?? this.content,
        userMessageId: userMessageId ?? this.userMessageId,
        replyToId: replyToId ?? this.replyToId,
        replyQuote: replyQuote ?? this.replyQuote,
        attachmentCount: attachmentCount ?? this.attachmentCount,
        attachmentNames: attachmentNames ?? this.attachmentNames,
        attachmentUris: attachmentUris ?? this.attachmentUris,
        instructionName: instructionName ?? this.instructionName,
        queuedAtMs: queuedAtMs ?? this.queuedAtMs,
        optimistic: optimistic ?? this.optimistic,
      );

  QueuedItem withContent(String nextContent) => copyWith(
        content: nextContent,
        preview: _previewOf(nextContent),
      );

  QueuedItem withPosition(int nextPosition) => copyWith(position: nextPosition);
}

String _previewOf(String content) =>
    content.length <= 80 ? content : content.substring(0, 80);

/// 乐观排队项与主机排队条的统一身份口径。
///
/// 本机 `addOptimisticQueuedItem` 用 `opt_<userMessageId>` 当 requestId，
/// 老主机 / `peerhist_` 壳的 `previews()` 却只有 turn `request_id`（没有
/// `user_message_id`）。两边都按 `bareMessageId` 归一、乐观项再剥掉本地
/// `opt_` 前缀后比较，才不会在 8s TTL 里把同一条消息显示两遍。
Set<String> queueIdentityKeys(QueuedItem item) {
  String normalized(String? raw) {
    var id = raw?.trim() ?? '';
    if (item.optimistic && id.startsWith('opt_')) {
      id = id.substring('opt_'.length);
    }
    return bareMessageId(id);
  }

  return <String>{
    normalized(item.requestId),
    normalized(item.userMessageId),
  }..remove('');
}

bool queueItemsOverlap(QueuedItem a, QueuedItem b) {
  final other = queueIdentityKeys(b);
  return queueIdentityKeys(a).any(other.contains);
}

class SessionTerminal {
  final String turnId;
  final String reason;
  final int atMs;
  final int revision;

  const SessionTerminal({
    required this.turnId,
    required this.reason,
    required this.atMs,
    required this.revision,
  });

  factory SessionTerminal.fromJson(Map<dynamic, dynamic> json) =>
      SessionTerminal(
        turnId: (json['turn_id'] as String?) ?? '',
        reason: (json['reason'] as String?) ?? '',
        atMs: (json['at_ms'] as num?)?.toInt() ?? 0,
        revision: (json['revision'] as num?)?.toInt() ?? 0,
      );
}

class SessionState {
  final String sessionKey;
  final int revision;
  final int generation;
  final bool isRunning;
  final String turnId;
  final String peerId;
  final String phase;

  /// 「正文看起来写完了」只是 UI hint。它为真时回合**仍然在跑**。
  final bool answerSettled;
  final int startedAtMs;
  final int lastProgressAtMs;

  /// 主机生成这份快照的墙钟时间。换 hub 后 revision 会从 1 重新计数，
  /// 用时间水位挡住 events_sync 回放里的旧 session.state 复活已结束回合。
  final int atMs;

  /// 产生这份快照的主机实例 id。换 hub 后 revision 从 1 重新计数、墙钟也
  /// 可能回拨，只有身份能可靠区分两代 revision 空间。
  final String hubId;

  /// 主机进程代次（每次重启换号）。`hub_id` / 配对 peer 在主机重启时不变，
  /// 但 flow 的 per-key revision 会回到 1；epoch 把同一个身份下的两代
  /// revision 空间分开，水位不能跨代比较（A9-1）。老主机没有这个字段时为空。
  final String epoch;

  /// 送出这份状态的配对主机 peerId。`apply(sourcePeerId:)` 记录，供队列控制帧
  /// 精确路由；多主机配对时不靠「当前连着哪台」猜。
  final String hostPeerId;
  final SessionTerminal? lastTerminal;
  final List<QueuedItem> queue;

  /// 主机标的 `flow: true`。节点会话的 `revision` 是**按 key 独立**的计数器
  /// （主机重启后从 1 重新开始），不能和 hub 运行时会话共用一套「只认更大
  /// revision」的比较，否则重连 / 重启后低 revision 的 flow 帧会被永久拒绝。
  final bool isFlow;

  const SessionState({
    required this.sessionKey,
    this.revision = 0,
    this.generation = 0,
    this.isRunning = false,
    this.turnId = '',
    this.peerId = '',
    this.phase = '',
    this.answerSettled = false,
    this.startedAtMs = 0,
    this.lastProgressAtMs = 0,
    this.atMs = 0,
    this.hubId = '',
    this.epoch = '',
    this.hostPeerId = '',
    this.lastTerminal,
    this.queue = const <QueuedItem>[],
    this.isFlow = false,
  });

  factory SessionState.empty(String sessionKey) =>
      SessionState(sessionKey: sessionKey);

  factory SessionState.fromSnapshot(Map<dynamic, dynamic> json) {
    final rawTerminal = json['last_terminal'];
    final rawQueue = json['queue'];
    return SessionState(
      sessionKey: (json['session_key'] as String?) ?? '',
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      generation: (json['generation'] as num?)?.toInt() ?? 0,
      isRunning: json['state'] == 'running',
      turnId: (json['turn_id'] as String?) ?? '',
      peerId: (json['peer_id'] as String?) ?? '',
      phase: (json['phase'] as String?) ?? '',
      answerSettled: json['answer_settled'] == true,
      startedAtMs: (json['started_at_ms'] as num?)?.toInt() ?? 0,
      lastProgressAtMs: (json['last_progress_at_ms'] as num?)?.toInt() ?? 0,
      atMs: (json['at'] as num?)?.toInt() ?? 0,
      hubId: (json['hub_id'] as String?) ?? '',
      epoch: _parseEpoch(json['epoch']),
      hostPeerId: (json['host_peer_id'] as String?) ?? '',
      lastTerminal:
          rawTerminal is Map ? SessionTerminal.fromJson(rawTerminal) : null,
      queue: rawQueue is List
          ? rawQueue
              .whereType<Map>()
              .map((item) => QueuedItem.fromJson(item))
              .toList(growable: false)
          : const <QueuedItem>[],
      isFlow: json['flow'] == true,
    );
  }

  /// 保留全部身份 / 时间 / 终态字段的 copy helper；乐观投影只换 queue。
  SessionState copyWith({
    String? sessionKey,
    int? revision,
    int? generation,
    bool? isRunning,
    String? turnId,
    String? peerId,
    String? phase,
    bool? answerSettled,
    int? startedAtMs,
    int? lastProgressAtMs,
    int? atMs,
    String? hubId,
    String? epoch,
    String? hostPeerId,
    SessionTerminal? lastTerminal,
    bool clearLastTerminal = false,
    List<QueuedItem>? queue,
    bool? isFlow,
  }) =>
      SessionState(
        sessionKey: sessionKey ?? this.sessionKey,
        revision: revision ?? this.revision,
        generation: generation ?? this.generation,
        isRunning: isRunning ?? this.isRunning,
        turnId: turnId ?? this.turnId,
        peerId: peerId ?? this.peerId,
        phase: phase ?? this.phase,
        answerSettled: answerSettled ?? this.answerSettled,
        startedAtMs: startedAtMs ?? this.startedAtMs,
        lastProgressAtMs: lastProgressAtMs ?? this.lastProgressAtMs,
        atMs: atMs ?? this.atMs,
        hubId: hubId ?? this.hubId,
        epoch: epoch ?? this.epoch,
        hostPeerId: hostPeerId ?? this.hostPeerId,
        lastTerminal:
            clearLastTerminal ? null : (lastTerminal ?? this.lastTerminal),
        queue: queue ?? this.queue,
        isFlow: isFlow ?? this.isFlow,
      );

  /// 只换队列内容，revision 保持不变。
  ///
  /// 本机删掉排队条时用：不伪造主机 revision，后续更高 revision 的
  /// `session.state` 仍能覆盖这次乐观更新。
  SessionState withQueue(List<QueuedItem> queue) => copyWith(queue: queue);

  /// 保留 key / revision 等身份信息，只把回合收成 idle。
  /// 重连保留的 running 条目超时收尾用；不伪造 revision。
  SessionState asIdle() => SessionState(
        sessionKey: sessionKey,
        revision: revision,
        generation: generation,
        peerId: peerId,
        atMs: atMs,
        hubId: hubId,
        epoch: epoch,
        hostPeerId: hostPeerId,
      );

  /// 气泡的「正在输出」态。只有主机说 idle 才会变成 null。
  String? get streamingMessageId =>
      isRunning && turnId.isNotEmpty ? turnId : null;

  /// 发送闸门。旧代码用本地静默秒数猜，这里只镜像主机。
  bool get isProcessing => isRunning;

  int get hostQueuedCount => queue.length;

  int? queuedPosition(String requestId) {
    for (final item in queue) {
      if (item.requestId == requestId) return item.position;
    }
    return null;
  }

  /// 一条刚发出的消息落在哪：`running` / `queued` / `unknown`。
  /// 供乐观气泡在 `session_ack` 到达前显示，绝不用来判回合终态。
  String dispositionFor(String requestId) {
    if (isRunning && turnId == requestId) return 'running';
    if (queuedPosition(requestId) != null) return 'queued';
    return 'unknown';
  }
}

/// 主机给 epoch 的形态不固定（数字 / 字符串都可能），统一成字符串比较。
String _parseEpoch(Object? raw) {
  if (raw == null) return '';
  final text = raw.toString().trim();
  return text.isEmpty ? '' : text;
}

/// 两边都是数字时才能判「旧进程」；随机 id / 启动串一律不猜大小。
bool _isOlderEpoch(String incoming, String current) {
  final a = int.tryParse(incoming);
  final b = int.tryParse(current);
  return a != null && b != null && a < b;
}

// 流帧的归属由 PeerAgentClientService 的 _pending[request_id] 判定，不在
// mirror 里判「迟到」：状态事件是异步的、主机 epoch 又不持久化（重启从 1
// 重新发号），任何基于 generation / isRunning 的绝对比较都会误丢本轮 chunk。

/// 纯 reducer：只接受更大 revision 的快照，乱序 / 重放天然幂等。
/// 返回同一个对象表示「没变化」，调用方据此决定要不要通知 UI。
SessionState reduceSessionState(SessionState current, SessionState incoming) {
  if (incoming.sessionKey != current.sessionKey) return current;
  // flow 帧的 revision 是 per-key 计数器，重连 / 主机重启后可能比本地小；
  // 直接落地（见 [SessionRuntimeMirror.apply]）。
  if (incoming.isFlow) return incoming;
  if (incoming.revision <= current.revision) return current;
  return incoming;
}

/// 本地乐观队列操作类型。护盾只在 ACK / 超时之前投影它，不改主机 revision。
enum QueueMutationKind { enqueue, remove, clear, edit, reorder }

/// 每个会话一个 [ValueNotifier]，UI 直接订阅自己那段会话。
/// 这样排队条等外层控件不必依赖整页 `setState`，
/// `OuterStructuralSnapshot` 门控挡不住它。
/// 乐观改队列之前的一份会话状态，发送失败时按 revision 还原。
class QueueSnapshot {
  final String key;
  final SessionState state;

  /// 这次乐观操作登记出的护盾 id；回滚时只解除本批操作。
  final List<String> opIds;

  const QueueSnapshot(
    this.key,
    this.state, {
    this.opIds = const <String>[],
  });
}

class _PendingQueueOp {
  _PendingQueueOp({
    required this.opId,
    required this.sessionKey,
    required this.kind,
    required this.targetIds,
    required this.payload,
    required this.optimisticItem,
    required this.seq,
  });

  final String opId;
  final String sessionKey;
  final QueueMutationKind kind;
  final List<String> targetIds;
  final Map<String, dynamic>? payload;
  final QueuedItem? optimisticItem;
  final int seq;
  Timer? timer;
}

class SessionRuntimeMirror {
  SessionRuntimeMirror({
    this.flowRetention = const Duration(seconds: 30),
  });

  /// 重连保留 / 最近一次 flow 活动之后，running flow 条目最多再撑多久。
  ///
  /// 节点会话不在 `session_snapshot_resp` 里，断线期间丢掉的 idle 帧没有
  /// 别的路径补回来。保留 running（停止按钮要靠 turnId）必须有边界：
  /// 最后一次活动之后 [flowRetention] 内没有新的 flow 活动（chunk / running
  /// 帧）就按 idle 收尾，否则会永远显示正在输出、停止按钮发无效取消。
  /// 活动只把窗口刷新回完整时长，绝不取消这个上限（A7-4）。
  final Duration flowRetention;

  /// 回放 / 快照收敛后才发出的主机 idle 信号；逐帧 `apply` 只累积，不回调。
  /// key 是主机会话键，value 表示是否来自全量对账的直接复位。
  HostIdleCallback? onHostIdle;

  final Map<String, ValueNotifier<SessionState>> _notifiers = {};

  /// 主机权威状态（未被乐观护盾投影）。revision / hub 身份只认这一份。
  final Map<String, SessionState> _rawStates = {};

  /// opId → 在途乐观队列操作。ACK 成功 / 失败 / 15 秒兜底都从这里摘除。
  final Map<String, _PendingQueueOp> _pendingOps = {};
  final Uuid _queueOpUuid = const Uuid();
  int _queueOpSeq = 0;

  /// 本批 `session.state` 帧里主机通过 `last_terminal.turn_id` 宣告终态的
  /// request id，按会话累积。[flushHostIdle] 用它精确认领，不猜时间。
  /// 有上限，且在 hub / epoch 换代时清空，避免旧代的 id 认领新代任务。
  final Map<String, Set<String>> _terminalTurnIds = {};

  /// sessionKey → (turnId → 主机宣告的终态 reason)。与 _terminalTurnIds 同步
  /// 累积，换代时一并保留（request id 是 App 生成的 UUID，不跨 hub 复用）。
  final Map<String, Map<String, String>> _terminalReasons = {};

  /// 主机曾经登记过的 request id（running 的 turn_id + queue 里的
  /// request_id）。复位兜底用它证明「主机受理过这一轮」，把「主机根本没
  /// 收到、本地还在上传附件」的任务排除在收口之外。
  final Map<String, Set<String>> _seenTurnIds = {};

  /// 待收敛的 idle 会话：[apply] / [reconcileTo] 只记 key，等
  /// [flushHostIdle] 复核最终态后统一发信号。
  final Map<String, bool> _pendingHostIdle = {};

  /// running flow key → 最后一次真实活动的墙钟（ms）。
  ///
  /// 以前每片 chunk / metadata 都 `_armFlowRetention` 重建一个 Timer，一个
  /// 长回合几百片就是几百个 Timer 分配。现在只记时间戳，由**一个**周期
  /// Timer 统一检查（A9-10）。
  final Map<String, int> _flowLastActivity = {};

  /// 所有 running flow key 共用的检查 Timer；没有 running 条目时不装。
  Timer? _flowSweepTimer;

  /// Test seam：实际分配过几个 retention Timer。大量 chunk 不该让它增长。
  @visibleForTesting
  int debugRetentionTimerAllocations = 0;

  /// Test seam：是否还有护盾的过期 Timer 处于 active。
  /// [dispose] / [reconcileTo] / [resetForPouchSwitch] 之后必须为 false。
  @visibleForTesting
  bool get debugHasActiveQueueTimer =>
      _pendingOps.values.any((op) => op.timer?.isActive ?? false);

  /// 任何会话状态跃迁都会通知。订阅方用 [lastChangedKey] + [peek] 判断
  /// 这次变化是不是自己那段会话，不必为每个会话单独管理订阅生命周期。
  /// 用 ValueNotifier 而不是 ChangeNotifier：notifyListeners 是 protected，
  /// 不能从本类外部调用。
  final ValueNotifier<int> changes = ValueNotifier<int>(0);

  /// 最近一次被接受的状态跃迁属于哪个会话。
  String? lastChangedKey;

  /// 当前认定的主机实例。换 hub（id 变化）时重置本地 revision 空间并强制
  /// 接受新 hub 的任何 revision；旧 hub 的历史回放按 id 不匹配拒绝。
  /// 墙钟不可靠（换 hub / NTP 回拨），不再用它做水位。
  String? _hubId;

  /// 当前主机是哪个配对设备（全量对账回执的 peerId）。主机 `session.state`
  /// 裸帧根本不带 `hub_id`，换主机后只有连接身份能挡住旧主机的迟到回放。
  String? _hubPeerId;

  /// 当前主机进程代次（A9-1）。换代后 per-key revision 从 1 重来，旧水位
  /// 与旧回合 id 一律失效。空表示主机还没报过 epoch（老版本主机）。
  String? _epoch;

  /// 每个 flow key 的权威状态水位：该身份下见过的最高 revision、最近是否收尾、
  /// 以及收尾的是哪个回合。
  ///
  /// flow 帧的 revision 是 per-key 计数器，不能拿它和别的 key / hub 全局空间
  /// 做严格比较；但同一个 key 上「先 running(rev2)、再 idle(rev3)、又来迟到
  /// running(rev2)」必须拒绝，否则停止按钮会对已经死掉的回合发取消（A8-2）。
  /// 换 hub / 换 epoch（revision 从 1 重来）时整张表清空，身份不同的帧互不挡路；
  /// 同一身份下新 turnId 的 running-after-idle 也不算旧回合的重放（A9-1）。
  final Map<String,
          ({int revision, bool terminal, String identity, String turnId})>
      _flowWatermarks = {};

  /// 换 hub 前还在 running 的 flow turn id。旧主机重放的 running 帧既没有
  /// `hub_id`、又没有可核对的连接身份时，靠它把「已经死掉的回合」认出来。
  /// 有界，避免长会话无限增长。
  final Set<String> _retiredFlowTurns = <String>{};
  static const _retiredFlowTurnCap = 512;

  void _rememberRetiredFlowTurn(String turnId) {
    if (turnId.isEmpty) return;
    _retiredFlowTurns.remove(turnId);
    _retiredFlowTurns.add(turnId);
    while (_retiredFlowTurns.length > _retiredFlowTurnCap) {
      _retiredFlowTurns.remove(_retiredFlowTurns.first);
    }
  }

  // 主机自发回合（推送 / 后台汇报 / pouch）的「哪些回合在跑」由
  // HubEventClient 的 _attached/_liveChannels/_liveBuffers 承担——它们是
  // 本机接流视图与落库路由，不是会话状态。会话状态的唯一真相源是这里
  // 的 per-session notifier；不再另立一份只写不读的 live-turn 索引。

  /// App 本地 channel id → 主机 `agent:<agentId>:<session_id>`。
  /// `psess_` 壳剥掉，本机新建的 `dm_` 原样带上（与
  /// `hostSessionIdForChannel` 一致），否则永远查不到主机那份状态。
  static String sessionKey({
    required String agentId,
    required String channelId,
  }) {
    const prefix = 'psess_';
    final bare = channelId.startsWith(prefix)
        ? channelId.substring(prefix.length)
        : channelId;
    return 'agent:$agentId:$bare';
  }

  ValueNotifier<SessionState> notifierFor(String sessionKey) =>
      _notifiers.putIfAbsent(
        sessionKey,
        () => ValueNotifier<SessionState>(SessionState.empty(sessionKey)),
      );

  /// 已存在的 notifier，不创建新条目。用于「精确 key 查不到就换兜底」。
  ValueNotifier<SessionState>? peek(String sessionKey) =>
      _notifiers[sessionKey];

  /// 只知道本地 channel id、不确定 agentId 时，按 session_id 后缀找。
  /// 主机 key 是 `agent:<agentId>:<sessionId>`，pouch / 群回合则常用裸
  /// `channel_id`（含原样 `psess_` 壳）；三种形态都要命中。
  /// 多个 `agent:<id>:<bare>` 撞后缀时，优先用 [remoteAgentId] 消歧；
  /// 仍无法唯一确定就不猜，返回 null。
  ValueNotifier<SessionState>? notifierForChannel(
    String channelId, {
    String? remoteAgentId,
  }) {
    const prefix = 'psess_';
    final bare = channelId.startsWith(prefix)
        ? channelId.substring(prefix.length)
        : channelId;
    if (bare.isEmpty) return null;
    final candidates = <MapEntry<String, ValueNotifier<SessionState>>>[];
    for (final entry in _notifiers.entries) {
      if (entry.key == channelId ||
          entry.key == bare ||
          entry.key.endsWith(':$bare')) {
        candidates.add(entry);
      }
    }
    if (candidates.isEmpty) return null;
    if (candidates.length == 1) return candidates.single.value;
    final agentId = remoteAgentId?.trim() ?? '';
    if (agentId.isNotEmpty) {
      final wanted = <String>{
        'agent:$agentId:$bare',
        'agent:$agentId:$channelId',
        sessionKey(agentId: agentId, channelId: channelId),
      };
      for (final entry in candidates) {
        if (wanted.contains(entry.key)) return entry.value;
      }
    }
    // 原样 key（尤其 `psess_xxx`）是这台主机自己的会话，不算后缀歧义。
    final exact = _notifiers[channelId];
    if (exact != null) return exact;
    return null;
  }

  SessionState stateFor(String sessionKey) => notifierFor(sessionKey).value;

  /// 登记一条乐观队列操作。返回 opId 给控制面 ACK / 超时精确收敛。
  ///
  /// `_rawStates` 只存主机权威快照；[notifierFor] 暴露的是
  /// `applyPendingOps(raw)` 的投影。投影绝不伪造 revision。
  ///
  /// [ttl] 必须盖住 `PouchTurnRelay.mutateQueue` 的最坏投递预算：
  /// `_sendControlFrame(waitForReconnect: 6s)` + `completer.future.timeout(6s)`
  /// = 12s，再加 3s 余量。TTL 比真实 ACK 短时护盾先过期，刚删的条目闪回、
  /// 编辑过的正文回滚，而真 ACK 的 `settleQueueMutation` 又因 opId 已被
  /// 摘掉而空转。过期行为本身（失败回滚 + 从最新 raw 重投影）保持不变。
  String registerQueueMutation({
    required String sessionKey,
    required QueueMutationKind kind,
    List<String> targetIds = const <String>[],
    Map<String, dynamic>? payload,
    Duration ttl = const Duration(seconds: 15),
  }) {
    final notifier = notifierFor(sessionKey);
    _rawStates.putIfAbsent(sessionKey, () => notifier.value);
    final rawItem = payload?['item'];
    final opId = _queueOpUuid.v4();
    final op = _PendingQueueOp(
      opId: opId,
      sessionKey: sessionKey,
      kind: kind,
      targetIds: List<String>.unmodifiable(
        <String>[
          for (final id in targetIds)
            if (id.isNotEmpty) id
        ],
      ),
      payload: payload == null ? null : Map<String, dynamic>.from(payload),
      optimisticItem: rawItem is QueuedItem ? rawItem : null,
      seq: ++_queueOpSeq,
    );
    _pendingOps[opId] = op;
    op.timer = Timer(ttl, () => settleQueueMutation(opId, success: false));
    if (kind == QueueMutationKind.enqueue) {
      _autoSettleEnqueueDuplicates(sessionKey);
    }
    _reproject(sessionKey);
    return opId;
  }

  /// ACK 成功且带 [snapshot] 时先落地主机权威快照再摘护盾；失败 / 超时只
  /// 摘护盾并从最新 raw 重新投影，条目精准回滚，不影响其它在途操作。
  /// [sourcePeerId] 是 ACK 来自哪台配对主机：即便快照因 revision 相同被
  /// `apply` 幂等拒掉，也要把 `hostPeerId` 补上，否则下一次队列控制帧会
  /// 退回按「当前连着哪台」猜路由。
  void settleQueueMutation(
    String opId, {
    required bool success,
    Map<dynamic, dynamic>? snapshot,
    String? sourcePeerId,
  }) {
    final op = _pendingOps[opId];
    if (op == null) return;
    op.timer?.cancel();
    op.timer = null;
    if (success && snapshot != null) {
      // 权威快照可能在投影里自动去重掉 enqueue op；下面照常 reproject。
      // 顺序很重要：护盾还挂着的时候应用快照，条目不会闪回。
      final applied = apply(snapshot, sourcePeerId: sourcePeerId);
      final peer = sourcePeerId?.trim() ?? '';
      final rawHubId = snapshot['hub_id'];
      // 别用补丁绕过 apply 的 hub 身份闸门：旧主机 / 别只袋子的迟到 ACK
      // 即使 revision 相同被幂等拒掉，也不能改掉本机的路由归属。
      final sameHub = rawHubId is! String ||
          rawHubId.isEmpty ||
          _hubId == null ||
          rawHubId == _hubId;
      if (peer.isNotEmpty &&
          sameHub &&
          (applied || _hubPeerId == null || _hubPeerId == peer)) {
        final raw = _rawStates[op.sessionKey];
        if (raw != null && raw.hostPeerId != peer) {
          _rawStates[op.sessionKey] = raw.copyWith(hostPeerId: peer);
        }
      }
    }
    _pendingOps.remove(opId);
    _reproject(op.sessionKey);
  }

  /// 排队发送时 0ms 显示一条本地乐观队列项，等主机快照按
  /// `user_message_id` 认领后自动去重。
  String addOptimisticQueuedItem({
    required String sessionKey,
    required String requestId,
    required String content,
    String? userMessageId,
  }) {
    final notifier = notifierFor(sessionKey);
    final raw = _rawStates.putIfAbsent(sessionKey, () => notifier.value);
    final item = QueuedItem(
      requestId: requestId,
      position: _project(sessionKey, raw).queue.length + 1,
      preview: _previewOf(content),
      content: content,
      userMessageId: userMessageId,
      optimistic: true,
    );
    return registerQueueMutation(
      sessionKey: sessionKey,
      kind: QueueMutationKind.enqueue,
      targetIds: <String>[requestId],
      payload: <String, dynamic>{'item': item},
    );
  }

  void _reproject(String sessionKey) {
    final notifier = _notifiers[sessionKey];
    final raw = _rawStates[sessionKey];
    if (notifier == null || raw == null) return;
    final projected = _project(sessionKey, raw);
    if (identical(notifier.value, projected)) return;
    notifier.value = projected;
    lastChangedKey = sessionKey;
    changes.value++;
  }

  /// 全量对账 / 换 hub 的直接复位：同步 raw 和投影，但不额外通知
  /// [changes]（调用方已经按自己的跃迁计数）。
  void _writeState(
    String sessionKey,
    ValueNotifier<SessionState> notifier,
    SessionState state,
  ) {
    _rawStates[sessionKey] = state;
    notifier.value = _project(sessionKey, state);
  }

  SessionState _project(String sessionKey, SessionState raw) {
    final ops = _pendingOps.values
        .where((op) => op.sessionKey == sessionKey)
        .toList(growable: true)
      ..sort((a, b) => a.seq.compareTo(b.seq));
    if (ops.isEmpty) return raw;
    var queue = List<QueuedItem>.from(raw.queue);
    for (final op in ops) {
      final targetIds = op.targetIds.toSet();
      switch (op.kind) {
        case QueueMutationKind.remove:
          if (targetIds.isEmpty) break;
          queue = <QueuedItem>[
            for (final item in queue)
              if (!targetIds.contains(item.requestId)) item,
          ];
        case QueueMutationKind.clear:
          queue = targetIds.isEmpty
              ? <QueuedItem>[]
              : <QueuedItem>[
                  for (final item in queue)
                    if (!targetIds.contains(item.requestId)) item,
                ];
        case QueueMutationKind.edit:
          final content = op.payload?['content'] as String?;
          if (content == null) break;
          final ids = <String>{
            ...targetIds,
            if (op.payload?['item_id'] is String)
              op.payload?['item_id'] as String,
          };
          if (ids.isEmpty) break;
          queue = <QueuedItem>[
            for (final item in queue)
              if (ids.contains(item.requestId))
                item.withContent(content)
              else
                item,
          ];
        case QueueMutationKind.reorder:
          final order = op.payload?['item_ids'] is List
              ? (op.payload?['item_ids'] as List)
                  .whereType<String>()
                  .toList(growable: false)
              : const <String>[];
          if (order.isNotEmpty) {
            final byId = <String, QueuedItem>{
              for (final item in queue) item.requestId: item,
            };
            final ordered = <QueuedItem>[
              for (final id in order)
                if (byId.containsKey(id)) byId.remove(id)!,
            ];
            ordered.addAll(byId.values);
            queue = <QueuedItem>[
              for (var i = 0; i < ordered.length; i++)
                ordered[i].withPosition(i + 1),
            ];
          } else {
            final targetIndex = (op.payload?['target_index'] as num?)?.toInt();
            final itemId = op.payload?['item_id'] as String? ??
                (op.targetIds.isNotEmpty ? op.targetIds.first : '');
            if (targetIndex == null || itemId.isEmpty) break;
            final from = queue.indexWhere((item) => item.requestId == itemId);
            if (from < 0) break;
            final moved = queue.removeAt(from);
            queue.insert(targetIndex.clamp(0, queue.length).toInt(), moved);
            queue = <QueuedItem>[
              for (var i = 0; i < queue.length; i++)
                queue[i].withPosition(i + 1),
            ];
          }
        case QueueMutationKind.enqueue:
          final item = op.optimisticItem;
          if (item == null) break;
          // 老主机快照可能只有 turn `request_id`，没有 `user_message_id`；
          // `peerhist_` 壳也要按同一口径剥掉，否则护盾窗口里会出现两条。
          final duplicate =
              queue.any((queued) => queueItemsOverlap(item, queued));
          if (!duplicate) queue.add(item.withPosition(queue.length + 1));
      }
    }
    if (_sameQueue(queue, raw.queue)) return raw;
    return raw.withQueue(List<QueuedItem>.unmodifiable(queue));
  }

  bool _sameQueue(List<QueuedItem> a, List<QueuedItem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  void _autoSettleEnqueueDuplicates(String sessionKey) {
    final raw = _rawStates[sessionKey];
    if (raw == null) return;
    // 主机权威条目的身份集合：request_id 与 user_message_id 都归一后参与
    // 匹配（老主机只有前者，`peerhist_` 壳也在这里剥掉）。
    final hostIds = <String>{
      for (final item in raw.queue) ...queueIdentityKeys(item),
    }..remove('');
    final toRemove = <String>[];
    for (final entry in _pendingOps.entries) {
      final op = entry.value;
      if (op.sessionKey != sessionKey || op.kind != QueueMutationKind.enqueue) {
        continue;
      }
      final item = op.optimisticItem;
      if (item == null) continue;
      if (queueIdentityKeys(item).any(hostIds.contains)) {
        toRemove.add(entry.key);
      }
    }
    for (final opId in toRemove) {
      _pendingOps.remove(opId)?.timer?.cancel();
    }
  }

  /// 全量对账 / 换袋子 / dispose 会一次性作废所有护盾。
  ///
  /// 只 cancel Timer + clear 是不够的：`notifier.value` 还停在带乐观项的
  /// 投影副本上。快照里缺席的会话常因 raw 是 idle+空队列而走 `continue`，
  /// 于是幽灵排队条永远留在 notifier 里，`flushHostIdle` 也永远不发信号。
  /// 这里对每个曾有护盾的 key 从主机权威 raw 重新投影（必要时补齐 notifier）。
  /// [reproject] 为 false 只给 dispose / 换袋子的整体复位用：那两条路径会
  /// 直接覆盖或销毁 notifier，没必要在拆卸过程中再通知一次监听者。
  void _clearQueueOps({bool reproject = true}) {
    if (_pendingOps.isEmpty) return;
    final affected = <String>{
      for (final op in _pendingOps.values) op.sessionKey,
    };
    for (final op in _pendingOps.values) {
      op.timer?.cancel();
    }
    _pendingOps.clear();
    if (!reproject) return;
    for (final sessionKey in affected) {
      _reproject(sessionKey);
    }
  }

  /// 从镜像里拿掉这些还没开跑的排队条，并返回改之前的状态。
  ///
  /// 面板不等主机回执：点删除 / 清空后马上消失。这里委托护盾登记 remove op，
  /// 主机的在途旧快照仍会更新 raw，但投影会继续挡住刚删掉的条目。
  /// [restoreQueueSnapshots] 解除本批护盾时只精准回滚这一批。
  List<QueueSnapshot> dropQueuedRequests(Iterable<String> requestIds) {
    final drop = <String>{
      for (final id in requestIds)
        if (id.isNotEmpty) id,
    };
    if (drop.isEmpty) return const [];
    final saved = <QueueSnapshot>[];
    for (final entry in _notifiers.entries.toList()) {
      final visible = entry.value.value;
      final idsHere = <String>{
        for (final item in visible.queue)
          if (drop.contains(item.requestId)) item.requestId,
      }.toList(growable: false);
      if (idsHere.isEmpty) continue;
      final raw = _rawStates.putIfAbsent(entry.key, () => visible);
      final opId = registerQueueMutation(
        sessionKey: entry.key,
        kind: QueueMutationKind.remove,
        targetIds: idsHere,
      );
      saved.add(QueueSnapshot(entry.key, raw, opIds: <String>[opId]));
    }
    return saved;
  }

  /// 主机没收下这次删除时，只解除这次登记的护盾并从最新 raw 重新投影。
  ///
  /// 两次删除叠在一起时，失败的那次不能把后一次已经删掉的条目复活；
  /// 更高 revision 的主机快照到达后以主机为准。
  void restoreQueueSnapshots(
    List<QueueSnapshot> saved,
    Iterable<String> requestIds,
  ) {
    final want = <String>{
      for (final id in requestIds)
        if (id.isNotEmpty) id,
    };
    if (want.isEmpty) return;
    for (final item in saved) {
      final notifier = _notifiers[item.key];
      if (notifier == null) continue;
      final raw = _rawStates[item.key] ?? notifier.value;
      if (item.opIds.isEmpty) {
        if (raw.revision == item.state.revision) {
          _restoreLegacySnapshot(item, want, raw);
        }
        continue;
      }
      final live = item.opIds.where(_pendingOps.containsKey).toList();
      final toSettle = <String>{...live};
      // 旧 saved / 主机已推进 revision：不能让同 id 的新护盾再挂一个 TTL。
      // 投影仍从当前 raw 出发，因此不会凭空复活已被主机删掉的条目。
      if (raw.revision != item.state.revision || live.isEmpty) {
        for (final entry in _pendingOps.entries) {
          if (entry.value.sessionKey == item.key &&
              _opTouches(entry.value, want)) {
            toSettle.add(entry.key);
          }
        }
      }
      for (final opId in toSettle) {
        settleQueueMutation(opId, success: false);
      }
    }
  }

  bool _opTouches(_PendingQueueOp op, Set<String> want) {
    switch (op.kind) {
      case QueueMutationKind.remove:
        return op.targetIds.any(want.contains);
      case QueueMutationKind.clear:
        return op.targetIds.isEmpty || op.targetIds.any(want.contains);
      case QueueMutationKind.enqueue:
        final item = op.optimisticItem;
        return item != null && want.contains(item.requestId);
      case QueueMutationKind.edit:
      case QueueMutationKind.reorder:
        return false;
    }
  }

  /// 兼容外部手工构造、没带 opIds 的旧 QueueSnapshot。
  void _restoreLegacySnapshot(
    QueueSnapshot item,
    Set<String> want,
    SessionState raw,
  ) {
    final notifier = _notifiers[item.key];
    if (notifier == null) return;
    final current = notifier.value;
    final have = <String, QueuedItem>{
      for (final queued in current.queue) queued.requestId: queued,
    };
    final merged = <QueuedItem>[];
    final seen = <String>{};
    for (final queued in item.state.queue) {
      final id = queued.requestId;
      if (want.contains(id) && !have.containsKey(id)) {
        merged.add(queued);
        seen.add(id);
      } else if (have.containsKey(id)) {
        merged.add(have[id]!);
        seen.add(id);
      }
    }
    for (final queued in current.queue) {
      if (seen.add(queued.requestId)) merged.add(queued);
    }
    if (merged.length == current.queue.length &&
        merged.every((queued) => have.containsKey(queued.requestId))) {
      return;
    }
    final restored = raw.withQueue(merged);
    _rawStates[item.key] = restored;
    notifier.value = _project(item.key, restored);
    lastChangedKey = item.key;
    changes.value++;
  }

  /// 主机队列里是否排着这条 request。session_ack 是单播直发、可能丢帧；
  /// 看门狗用 durable 的 session.state 自愈排队豁免。
  bool isRequestQueued(String requestId) {
    if (requestId.isEmpty) return false;
    for (final notifier in _notifiers.values) {
      for (final item in notifier.value.queue) {
        if (item.requestId == requestId) return true;
      }
    }
    return false;
  }

  /// 主机已把这条 request 出队并提成当前回合。
  ///
  /// 出队时主机只广播 `session.state`（不会再发一次 session_ack started），
  /// 客户端的 `queuedOnHost` 要等首个 chunk 才清。中间这段窗口里按停止，
  /// 必须认出它已经是 running，否则会把该停的回合当成「还在排队」跳过。
  bool isRequestRunning(String requestId) {
    if (requestId.isEmpty) return false;
    for (final notifier in _notifiers.values) {
      // 与「发送闸门」用的是同一条判定，别在这里另写一份
      // `isRunning && turnId == requestId`，否则两处语义会漂移。
      if (notifier.value.dispositionFor(requestId) == 'running') return true;
    }
    return false;
  }

  /// 应用一份主机快照。返回是否真的前移了状态。
  /// [force] 只给全量对账用：换 hub 后主机 revision 会从 1 重新计数，
  /// 低 revision 的权威快照也必须直接落地。
  /// [sourcePeerId] 是送来这帧的连接对端。裸 `session.state` 不带 `hub_id`
  /// （A7-2），换主机后只有连接身份能区分新旧两代 revision 空间。
  bool apply(
    Map<dynamic, dynamic> snapshot, {
    bool force = false,
    String? sourcePeerId,
  }) {
    final incoming = SessionState.fromSnapshot(snapshot);
    if (incoming.sessionKey.isEmpty) return false;
    final isFlow = incoming.isFlow;
    final fromPeer = sourcePeerId?.trim() ?? '';
    // A6-3/A7-2：flow 帧可以跳过 revision 比较（per-key 计数器重启会回退），
    // 但**不能**跳过 hub 身份检查。身份有三种：帧里的 hub_id、连接对端的
    // peerId（裸帧）、以及换 hub 时记下的旧 turn id。
    // 身份只由全量对账（reconcileTo）确立；还没有身份时两类帧都先接受。
    if (!force) {
      final hub = incoming.hubId;
      if (hub.isNotEmpty && _hubId != null && hub != _hubId) {
        return false;
      }
      if (fromPeer.isNotEmpty && _hubPeerId != null && fromPeer != _hubPeerId) {
        return false;
      }
      // A9-1：epoch 是单调计数时，旧进程的迟到帧一律丢；字符串形态（无法
      // 排序）就交给下面的水位身份比较，只保证新进程不被旧水位挡住。
      if (incoming.epoch.isNotEmpty &&
          _epoch != null &&
          _isOlderEpoch(incoming.epoch, _epoch!)) {
        return false;
      }
      if (_isStaleFlowReplay(incoming, fromPeer)) return false;
      if (_isStaleRunningFlowFrame(incoming, fromPeer)) return false;
    }
    final notifier = notifierFor(incoming.sessionKey);
    // 乐观护盾只改投影；revision / hub 身份一律以主机权威 raw 为准。
    final current = _rawStates[incoming.sessionKey] ?? notifier.value;
    final reduced =
        (force || isFlow) ? incoming : reduceSessionState(current, incoming);
    if (identical(reduced, current)) return false;
    var next = reduced;
    final recordedPeerId = fromPeer.isNotEmpty
        ? fromPeer
        : (next.hostPeerId.isNotEmpty ? next.hostPeerId : current.hostPeerId);
    if (recordedPeerId != next.hostPeerId) {
      next = next.copyWith(hostPeerId: recordedPeerId);
    }
    _rawStates[incoming.sessionKey] = next;
    _autoSettleEnqueueDuplicates(incoming.sessionKey);
    notifier.value = _project(incoming.sessionKey, next);
    if (isFlow) _rememberFlowFrame(next, fromPeer);
    lastChangedKey = incoming.sessionKey;
    changes.value++;
    // 主机每帧 `session.state` 都带 `last_terminal.turn_id`：那是主机明确
    // 宣告「这一轮已经结束」的 request id。逐帧累积，等收敛后交给组合根
    // 精确认领；比按「信号到达时刻 − 任务创建时刻」猜陈旧可靠得多：
    // events_sync 回放 6 小时前的 idle 时，用户刚发的下一轮 request id
    // 根本不在这个集合里，不会被误收。
    if (!next.isFlow) {
      final ids = _terminalTurnIds.putIfAbsent(
        incoming.sessionKey,
        () => <String>{},
      );
      final terminal = next.lastTerminal;
      final terminalId = terminal?.turnId.trim() ?? '';
      if (terminalId.isNotEmpty) {
        final reasons = _terminalReasons.putIfAbsent(
          incoming.sessionKey,
          () => <String, String>{},
        );
        if (!ids.contains(terminalId) && ids.length >= 64) {
          // 集合有上限（回放长历史不会无限涨）：淘汰最早那一对，保证
          // terminalTurnIds 与 terminalReasons 始终一一对应。
          final dropped = ids.first;
          ids.remove(dropped);
          reasons.remove(dropped);
        }
        ids.add(terminalId);
        reasons[terminalId] = terminal!.reason;
      }
      final seen = _seenTurnIds.putIfAbsent(
        incoming.sessionKey,
        () => <String>{},
      );
      final runningId = next.turnId.trim();
      if (runningId.isNotEmpty) seen.add(runningId);
      for (final item in next.queue) {
        if (item.requestId.isNotEmpty) seen.add(item.requestId);
      }
      if (seen.length > 64) seen.remove(seen.first);
      if (!next.isRunning && next.queue.isEmpty) {
        // 只登记，不回调。回放里 idle(revN) 后面可能紧跟 running(revN+1)；
        // 收敛点（flushHostIdle）会复核最终态再发信号。
        _pendingHostIdle[incoming.sessionKey] = false;
      } else {
        // 主机又开始跑这一会话：撤销待发的 idle 信号。
        _pendingHostIdle.remove(incoming.sessionKey);
      }
    }
    // A7-2：任何被接受的 running flow 帧都必须带 retention 计时器，否则丢了
    // idle 就永远 running。A7-4：只有权威的 idle/终态帧才真正取消计时器。
    if (isFlow && next.isRunning) {
      _armFlowRetention(incoming.sessionKey);
    } else {
      _cancelFlowRetention(incoming.sessionKey);
    }
    return true;
  }

  /// 当前镜像里登记过的所有主机会话键（只读）。组合根的孤儿兜底用它判断
  /// 「主机有没有这个会话的任何状态」，游标跳过全部旧帧 / 主机重启清空
  /// sessions 时不会出现零信号却永久挂着 ActiveTask 的情况。
  Iterable<String> get sessionKeys => _notifiers.keys;

  /// 回放 / 全量对账收敛点：复核最终态后，把这一批 idle 信号统一发给组合根。
  ///
  /// 由 `HubEventClient` 在 `events_sync` 页结束、`onCaughtUp`、
  /// `session_snapshot_resp` 对账完成、以及单条 live `session.state` 落地后
  /// 调用。逐帧调用是错的：回放里 idle(revN) 后面可能紧跟 running(revN+1)，
  /// 中间那帧不代表主机的最终状态。
  ///
  /// 复核条件：`_pendingHostIdle` 里记下的会话，当前镜像必须仍是
  /// 非 flow + 非 running + 队列空。这样「旧 idle → 新 running」的窗口会被
  /// 自然撤销，正在跑的回合不会被收口。
  void flushHostIdle({bool allowResetFallback = true}) {
    if (_pendingHostIdle.isEmpty) return;
    final callback = onHostIdle;
    // 组合根还没绑定（启动早期 / 测试里 getIt reset 后重注册）时**不能**清
    // pending：这些会话的 idle 是唯一的权威信号，丢了就永远收不回来。留在
    // 表里等下一次收敛点，绑定后自然会发。
    if (callback == null) return;
    // 逐个「先成功后清除」：回调抛异常时该会话的信号必须留在表里等下一次
    // 收敛点，不能整批先 clear 再吞异常，否则权威终态永久丢失。
    final pending = Map<String, bool>.from(_pendingHostIdle);
    for (final entry in pending.entries) {
      final key = entry.key;
      final state = _notifiers[key]?.value;
      if (entry.value && !allowResetFallback) {
        // 未收敛的早退路径：复位兜底没有权威凭据，留到下一次真正追平再发。
        continue;
      }
      if (entry.value) {
        // 复位路径：主机换代 / 全量快照里没有该会话，镜像里可能连
        // notifier 都还没有。用空状态补一条权威信号，别让「游标越过旧
        // idle」这种场景零信号、ActiveTask 永久挂着。
        final effective = state ?? SessionState.empty(key);
        if (effective.isFlow || effective.isRunning) continue;
        if (effective.queue.isNotEmpty) continue;
        if (_emitHostIdle(callback, key, effective, entry.value)) {
          _pendingHostIdle.remove(key);
        }
      } else if (state != null &&
          !state.isFlow &&
          !state.isRunning &&
          state.queue.isEmpty) {
        if (_emitHostIdle(callback, key, state, false)) {
          _pendingHostIdle.remove(key);
        }
      } else if (state != null &&
          (state.isRunning || state.queue.isNotEmpty || state.isFlow)) {
        // 主机又跑起来了：这条 pending idle 已被撤销，不用再留。
        _pendingHostIdle.remove(key);
      }
    }
  }

  /// 返回回调是否成功。失败时信号留在 _pendingHostIdle 里等下一次收敛点，
  /// 不能打断整批信号的投递，也不能回灌 events_sync 回放。
  bool _emitHostIdle(
    HostIdleCallback callback,
    String key,
    SessionState state,
    bool fromReset,
  ) {
    try {
      callback(HostIdleSignal(
        sessionKey: key,
        terminalTurnIds: Set<String>.unmodifiable(
          _terminalTurnIds[key] ?? const <String>{},
        ),
        terminalReasons: Map<String, String>.unmodifiable(
          _terminalReasons[key] ?? const <String, String>{},
        ),
        seenTurnIds: Set<String>.unmodifiable(
          _seenTurnIds[key] ?? const <String>{},
        ),
        atMs: state.atMs,
        revision: state.revision,
        hubId: state.hubId,
        fromReset: fromReset,
      ));
      return true;
    } catch (e) {
      return false;
    }
  }

  /// 「没有身份、revision 明显落后」的 running flow 帧只在当前 key 没有更权威
  /// 状态时才接受。主机裸帧不带 hub_id，旧主机回放的 running 会把已经收尾的
  /// 回合复活成 running；带 hub_id / 连接身份的帧在上面已经校验过。
  bool _isStaleFlowReplay(SessionState incoming, String fromPeer) {
    if (!incoming.isFlow || !incoming.isRunning) return false;
    // A9-1：换代后的新进程不能被上一代留下的黑名单误拒。
    if (incoming.epoch.isNotEmpty &&
        _epoch != null &&
        incoming.epoch != _epoch) {
      return false;
    }
    // A10-6：已退休的 turnId 无条件拒绝，peer / hub 身份只能用来判断
    // 「新 turnId」的帧。raw 帧一律带 sourcePeerId，身份检查放在这里之前会
    // 让整张黑名单永远不可达：同一主机重启（peerId 不变）时旧进程的 running
    // 重放会把死回合复活。
    final turnId = incoming.turnId;
    if (turnId.isNotEmpty && _retiredFlowTurns.contains(turnId)) return true;
    if (incoming.hubId.isNotEmpty) return false;
    if (fromPeer.isNotEmpty && _hubPeerId != null) return false;
    final current = _notifiers[incoming.sessionKey]?.value;
    if (current == null || current.sessionKey.isEmpty) return false;
    // 当前 key 已有同 hub、revision 更大的收尾状态：这一帧只可能是重放。
    // 严格大于，别把「同 hub 但低 revision」的真实 flow 帧误拒。
    if (current.hubId.isNotEmpty &&
        current.hubId == _hubId &&
        !current.isRunning &&
        current.revision > incoming.revision) {
      return true;
    }
    return false;
  }

  /// flow 帧的身份：优先帧里的 hub_id，其次连接对端，都没有就是「无身份」；
  /// 再带上主机进程代次 epoch。只有同一身份 + 同一代次下的水位才有可比性
  /// （换 hub / 换 peer / 主机重启后 revision 都从 1 重来，A9-1）。
  String _flowFrameIdentity(SessionState state, String fromPeer) {
    final base = state.hubId.isNotEmpty
        ? 'hub:${state.hubId}'
        : (fromPeer.isNotEmpty ? 'peer:$fromPeer' : '');
    if (state.epoch.isEmpty) return base;
    return '$base|epoch:${state.epoch}';
  }

  /// 记下一份已接受的 flow 快照作为该 key 的权威水位。
  /// 只对同身份取最大 revision；idle / 终态把水位标成「已收尾」。
  /// 终态帧常常不带 turn_id，要沿用上一个 running 帧的 turnId，否则「旧回合
  /// 的迟到 running」会被误认成新回合（A8-2 / A9-1）。
  void _rememberFlowFrame(SessionState accepted, String fromPeer) {
    final key = accepted.sessionKey;
    final identity = _flowFrameIdentity(accepted, fromPeer);
    final previous = _flowWatermarks[key];
    final sameIdentity = previous != null && previous.identity == identity;
    final revision = sameIdentity && previous.revision > accepted.revision
        ? previous.revision
        : accepted.revision;
    final turnId = accepted.turnId.isNotEmpty
        ? accepted.turnId
        : (sameIdentity ? previous.turnId : '');
    _flowWatermarks[key] = (
      revision: revision,
      terminal: !accepted.isRunning,
      identity: identity,
      turnId: turnId,
    );
  }

  /// A8-2：flow 帧跳过 hub 全局 revision / 严格比较，但同一 key、同一身份下，
  /// 比权威水位更旧的 running 帧不能被接受 —— 主机临时重试先发 running 再发
  /// idle，迟到的 running 会把已收尾的回合复活成「正在输出」。
  /// A9-1：身份里带 epoch，主机重启后 rev1 属于全新的一代，不能被旧 rev10
  /// 的水位拒绝；老主机没有 epoch 时，收尾之后**换了 turnId** 的 running 帧
  /// 是另一个回合，同样不是同回合的陈旧重放。未收尾时的低 revision 重放仍拒。
  bool _isStaleRunningFlowFrame(SessionState incoming, String fromPeer) {
    if (!incoming.isFlow || !incoming.isRunning) return false;
    final mark = _flowWatermarks[incoming.sessionKey];
    if (mark == null) return false;
    if (_flowFrameIdentity(incoming, fromPeer) != mark.identity) return false;
    // 收尾之后来了新回合：只有同 turnId 的低 revision running 才是重放。
    if (mark.terminal &&
        incoming.turnId.isNotEmpty &&
        mark.turnId.isNotEmpty &&
        incoming.turnId != mark.turnId) {
      return false;
    }
    if (incoming.revision > mark.revision) return false;
    // 终态之后（含同 revision）的 running 都只可能是重放；未收尾时只挡更旧的。
    return mark.terminal || incoming.revision < mark.revision;
  }

  /// 该 flow 会话还有真实活动（流式 chunk / metadata）：把保留窗口**刷新**回
  /// 完整的 [flowRetention]，不是取消。
  ///
  /// [notifierKey] 是调用方已经算好的权威 key（`agent:<id>:flow_...`）。带它
  /// 进来就不必每片 chunk 全表扫一遍 notifier 后缀（A9-10）。
  void noteFlowActivity(String sessionKey, {String? notifierKey}) {
    var matched = false;
    for (final key in <String>{
      if (notifierKey != null && notifierKey.isNotEmpty) notifierKey,
      if (sessionKey.isNotEmpty) sessionKey,
    }) {
      final notifier = _notifiers[key];
      if (notifier != null && notifier.value.isRunning) {
        _armFlowRetention(key);
        matched = true;
      }
    }
    if (matched) return;
    // 裸 `flow_<tag>_<node>` 帧（metadata 常常不带 agent 前缀）也要能刷新
    // `agent:<id>:flow_<tag>_<node>` 那份权威状态（A8-5）。命中不唯一时不猜。
    if (sessionKey.isEmpty) return;
    final matchedBySuffix = notifierForChannel(sessionKey);
    if (matchedBySuffix == null || !matchedBySuffix.value.isRunning) return;
    _armFlowRetention(matchedBySuffix.value.sessionKey);
  }

  /// 真实活动 / 新 running 帧都走这里重置窗口；只有权威的 idle/终态帧才走
  /// [_cancelFlowRetention] 真正取消。这里只写时间戳，不分配 Timer。
  void _armFlowRetention(String sessionKey) {
    _flowLastActivity[sessionKey] = DateTime.now().millisecondsSinceEpoch;
    _ensureFlowSweep();
  }

  void _cancelFlowRetention(String sessionKey) {
    _flowLastActivity.remove(sessionKey);
    if (_flowLastActivity.isEmpty) _cancelFlowSweep();
  }

  void _cancelFlowSweep() {
    _flowSweepTimer?.cancel();
    _flowSweepTimer = null;
  }

  /// 所有 running flow 条目共用一个周期 Timer：chunk 再密也只是多写一次
  /// 时间戳，不再反复分配 Timer（A9-10）。
  void _ensureFlowSweep() {
    if (_flowSweepTimer != null) return;
    final tickMs = flowRetention.inMilliseconds ~/ 4;
    final interval = Duration(
      milliseconds: tickMs < 5 ? 5 : (tickMs > 1000 ? 1000 : tickMs),
    );
    debugRetentionTimerAllocations++;
    _flowSweepTimer = Timer.periodic(interval, (_) => _onFlowSweep());
  }

  void _onFlowSweep() {
    if (_flowLastActivity.isEmpty) {
      _cancelFlowSweep();
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final retentionMs = flowRetention.inMilliseconds;
    for (final entry in _flowLastActivity.entries.toList()) {
      if (now - entry.value < retentionMs) continue;
      final sessionKey = entry.key;
      _flowLastActivity.remove(sessionKey);
      final notifier = _notifiers[sessionKey];
      if (notifier == null || !notifier.value.isRunning) continue;
      // 到期仍没有任何 flow 活动：按 idle 收尾，回落到 revision 基线重来。
      final idle = (_rawStates[sessionKey] ?? notifier.value).asIdle();
      _rawStates[sessionKey] = idle;
      notifier.value = _project(sessionKey, idle);
      // 这是 App 自己的兜底收尾，不是主机宣告的权威终态：清掉水位，别拿它
      // 挡住主机重启后从 1 重新计数的新回合（A4-1 / A8-2）。
      _flowWatermarks.remove(sessionKey);
      lastChangedKey = sessionKey;
      changes.value++;
    }
    if (_flowLastActivity.isEmpty) _cancelFlowSweep();
  }

  /// 重连保留：先留着 running（停止按钮要靠 turnId），但设一个上限。
  void _retainRunningFlow(String sessionKey) {
    if (_flowLastActivity.containsKey(sessionKey)) return;
    _armFlowRetention(sessionKey);
  }

  /// `session_snapshot_resp` / `events_sync_resp` 的批量对账。
  /// 顺序无所谓：reducer 只认 revision。
  int applyAll(Iterable<dynamic> snapshots, {String? sourcePeerId}) {
    var applied = 0;
    for (final snapshot in snapshots) {
      if (snapshot is Map && apply(snapshot, sourcePeerId: sourcePeerId)) {
        applied++;
      }
    }
    return applied;
  }

  /// 这个 key 是不是节点会话（裸 `flow_...` 或 `agent:<id>:flow_...`）。
  ///
  /// `session_snapshot_resp` 只含 hub 运行时自己的会话，节点会话的裸
  /// `flow_` key 不在里面 —— 不能因为「快照没提」就把正在跑的回合清掉。
  static bool _isFlowSessionKey(String sessionKey) {
    // 与主机 session_queue.rs::split_agent_key 一致：按 agentId 之后的
    // **第一个**冒号切，sessionId 本身允许带冒号（flow:run:node 之类）。
    // 用 lastIndexOf 会把 'flow:run:node' 截成 'node' 而误判成非 flow。
    var bare = sessionKey;
    if (bare.startsWith('agent:')) {
      final sep = bare.indexOf(':', 'agent:'.length);
      bare = sep < 0 ? '' : bare.substring(sep + 1);
    }
    return bare.startsWith('flow_') || bare.startsWith('flow:');
  }

  /// 启动 / 重连全量对账：快照里的会话强制落地（新 hub 的 revision 可能比
  /// 本地低），没提到的会话重置为空。[hubId] 是响应顶层的主机身份，空快照
  /// 时也要靠它识别换 hub；[epoch] 是主机进程代次，重启后它变化但 hub_id
  /// 不变，必须据此清掉 per-key 水位（A9-1）；[sourcePeerId] 是回执来自哪个
  /// 连接，裸 `session.state` 帧不带 hub_id，之后的身份校验要靠它。
  void reconcileTo(
    Iterable<dynamic> snapshots, {
    String? hubId,
    String? sourcePeerId,
    String? epoch,
  }) {
    // 全量对账是权威收敛点：旧主机 / 旧袋子的乐观护盾一并失效。
    _clearQueueOps();
    final seen = <String>{};
    final parsed = <Map<dynamic, dynamic>>[];
    String? effectiveHub = (hubId == null || hubId.isEmpty) ? null : hubId;
    String? effectiveEpoch =
        _parseEpoch(epoch).isEmpty ? null : _parseEpoch(epoch);
    for (final snapshot in snapshots) {
      if (snapshot is! Map) continue;
      final state = SessionState.fromSnapshot(snapshot);
      if (state.sessionKey.isEmpty) continue;
      if (effectiveHub == null && state.hubId.isNotEmpty) {
        effectiveHub = state.hubId;
      }
      if (effectiveEpoch == null && state.epoch.isNotEmpty) {
        effectiveEpoch = state.epoch;
      }
      seen.add(state.sessionKey);
      parsed.add(snapshot);
    }
    // A9-1：主机进程重启，hub_id / peer 都没变，但 per-key revision 回到 1。
    // 换代时旧水位、旧回合黑名单、保留窗口全部失效，否则新回合的低 revision
    // running 帧会被旧 rev10 的终态水位永久拒掉。
    if (effectiveEpoch != null &&
        effectiveEpoch.isNotEmpty &&
        effectiveEpoch != _epoch) {
      _flowWatermarks.clear();
      _retiredFlowTurns.clear();
      _flowLastActivity.clear();
      _cancelFlowSweep();
      // 换代循环里 listener 可能插表，先快照再遍历，避免 CME。
      // 注意：_terminalTurnIds / _terminalReasons / _seenTurnIds **不清空**。request id 是 App
      // 生成的 UUID，新代次不会复用；复位信号正是靠这些 id 才能认领旧 hub
      // 残留的任务。清空会让换代后的唯一一条权威信号变成空集，原 bug 复现。
      // 旧进程还在跑的 flow 回合已经死了：把 notifier 复位，否则停止按钮会
      // 一直指向一个永远不会有 idle 帧的 turnId。快照里提到的 key 随后会被
      // force 落地，不在这里丢新状态。
      for (final entry in _notifiers.entries.toList()) {
        if (!_isFlowSessionKey(entry.key)) continue;
        final before = entry.value.value;
        if (!before.isRunning && before.queue.isEmpty) continue;
        _writeState(entry.key, entry.value, SessionState.empty(entry.key));
        lastChangedKey = entry.key;
        changes.value++;
      }
      _epoch = effectiveEpoch;
    }
    if (effectiveHub != null &&
        effectiveHub.isNotEmpty &&
        effectiveHub != _hubId) {
      // 换 hub：清空本地 revision 空间，让新 hub 的任何 revision 都能落地。
      // 之后旧 hub 的历史回放按 hub_id 不匹配被 apply 拒绝。
      _flowLastActivity.clear();
      _cancelFlowSweep();
      // 新 hub 的 per-key revision 从 1 重来，旧水位一律失效。
      _flowWatermarks.clear();
      // 保留终态 / 受理过的 request id（UUID 不跨 hub 复用），供复位信号认领。
      // 先快照再遍历：复位路径会登记 pending 信号，虽然不直接回调组合根，
      // 也不该在 _notifiers.entries 上叠加任何可能的重入修改。
      for (final entry in _notifiers.entries.toList()) {
        // 旧 hub 这些回合已经死了：记下 turn id，之后无身份的旧 running 回放
        // 一律拒绝，不能让它们复活成 running（A7-2）。
        final before = entry.value.value;
        if (before.isRunning &&
            _isFlowSessionKey(entry.key) &&
            before.turnId.isNotEmpty) {
          _rememberRetiredFlowTurn(before.turnId);
        }
        _writeState(entry.key, entry.value, SessionState.empty(entry.key));
        // 复位本身也是一次状态跃迁：必须通知监听者，否则 ChatController 的
        // running→idle 清理与整页 _notify() 不会执行，气泡会一直挂着。
        lastChangedKey = entry.key;
        changes.value++;
        // 换 hub 后旧 hub 的回合全部作废，但这条路径不经过 apply()。同样登记
        // 一条复位信号，等 [flushHostIdle] 在收敛点复核最终态再交给组合根。
        // 快照里仍带着这个 key 时不能登记：下面 apply(force) 会按新 hub 的
        // 最终状态决定（running 不发、idle 发），提前收掉会把新 hub 正在跑
        // 的回合连同排队任务一起误清。
        if (!seen.contains(entry.key) && !_isFlowSessionKey(entry.key)) {
          _pendingHostIdle[entry.key] = true;
        }
      }
      _hubId = effectiveHub;
    } else if (effectiveHub != null && effectiveHub.isNotEmpty) {
      _hubId = effectiveHub;
    }
    final peer = sourcePeerId?.trim() ?? '';
    if (peer.isNotEmpty) _hubPeerId = peer;
    for (final snapshot in parsed) {
      apply(snapshot, force: true, sourcePeerId: sourcePeerId);
    }
    for (final entry in _notifiers.entries.toList()) {
      if (seen.contains(entry.key)) continue;
      final current = _rawStates[entry.key] ?? entry.value.value;
      // 节点会话不归 hub 运行时会话表管，重连快照里天然缺席。正在跑的
      // flow_ 条目先保留原状态（尤其是 turnId，停止按钮要靠它），但保留
      // 必须有边界：断线期间丢掉的 idle 帧不会再有别的路径补回来。给一个
      // flowRetention 的窗口；期间有 chunk 活动就取消，否则到期按 idle 收尾。
      if (current.isRunning && _isFlowSessionKey(entry.key)) {
        _retainRunningFlow(entry.key);
        continue;
      }
      // 全量快照里没有这个会话 = 主机明确不再有它的在途回合。登记一条复位
      // 信号，收敛点复核后再收口；flow 会话与 apply() 的 !isFlow 判据保持
      // 一致，不交给 DM 收口链。
      if (!_isFlowSessionKey(entry.key)) {
        _pendingHostIdle[entry.key] = true;
      }
      // 已经是 idle + 队列空时不必再改 notifier（也不该伪造一次状态跃迁，
      // 否则 ChatController 收到无意义通知会重刷整页），但复位信号必须发：
      // 主机可能刚重启把 sessions 清空了，这条是唯一的权威终态。
      if (!current.isRunning && current.queue.isEmpty) continue;
      // 重置到 revision 0：既不伪造递增，也让新 hub 的任何真实快照收敛。
      _cancelFlowRetention(entry.key);
      _writeState(entry.key, entry.value, SessionState.empty(entry.key));
      lastChangedKey = entry.key;
      changes.value++;
    }
  }

  /// 换袋子时清掉上一只主机的会话快照，但不拆掉 [changes]（界面还拿着它）。
  void resetForPouchSwitch() {
    _clearQueueOps(reproject: false);
    _flowLastActivity.clear();
    _cancelFlowSweep();
    _flowWatermarks.clear();
    _retiredFlowTurns.clear();
    _terminalTurnIds.clear();
    _terminalReasons.clear();
    _seenTurnIds.clear();
    _pendingHostIdle.clear();
    _epoch = null;
    for (final entry in _notifiers.entries) {
      entry.value.value = SessionState.empty(entry.key);
    }
    _rawStates.clear();
    _notifiers.clear();
    changes.value++;
  }

  void dispose() {
    _clearQueueOps(reproject: false);
    _flowLastActivity.clear();
    _cancelFlowSweep();
    _flowWatermarks.clear();
    _retiredFlowTurns.clear();
    _terminalTurnIds.clear();
    _terminalReasons.clear();
    _seenTurnIds.clear();
    _pendingHostIdle.clear();
    _epoch = null;
    for (final notifier in _notifiers.values) {
      notifier.dispose();
    }
    _rawStates.clear();
    _notifiers.clear();
    changes.dispose();
  }
}

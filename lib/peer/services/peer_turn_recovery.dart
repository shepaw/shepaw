/// 「恢复票据」：断连续传失败后不写聊天历史，本地只留一张可持久化的小记录，
/// 由 [PeerAgentClientService] 按退避周期从远端 transcript 把回复补回来。
///
/// 与 [PeerInflightTurnRecord] 的区别：在途记录代表「本地还在等这一轮」，
/// 恢复票据代表「本地已放弃这一轮，但远端可能仍有结果」。后者必须跨进程
/// 重启存活，否则 App 被杀后就再没人去补这段回复。
library;

/// 可恢复失败对用户的唯一文案。
///
/// 旧文案「对端不支持断点续传或任务已丢失，请重新发送」与实际行为相反：
/// 主机上的回合往往仍在跑，结果会被历史对账补回；诱导重发会用一个新
/// request_id 再开一轮，造成重复执行。
const String kPeerTurnRecoveringMessage =
    '连接中断，回复正在从历史记录补回，请稍候，不要重复发送';

/// 与 `suspendWaitHardCap` 对齐：超过这个时长就不再轮询。
const Duration kPeerRecoveryTtl = Duration(hours: 25);

/// 主机回过业务帧 / 已流式出过字时的宽限期：覆盖 30min chatTimeout + 余量，
/// 长任务正常跑完不该被提前判死。
const Duration kPeerRecoveryGiveUpWhenHostActive = Duration(minutes: 45);

/// 一条主机帧都没收到过、也没出过字：消息大概率丢在半开连接上。
const Duration kPeerRecoveryGiveUpWhenIdle = Duration(minutes: 5);

const String kPeerRecoveryStateRecovering = 'recovering';
const String kPeerRecoveryStateFailed = 'failed';

/// 是否该结束票据。
///
/// 起点是「第一次同步成功、确认远端 transcript 里还没有这条回复」，不是
/// 票据创建时刻：手机可能离线很久才重连，把离线时间算进宽限期会把仍在
/// 跑的长任务提前判死。宽限期本身按主机是否活跃区分。
bool peerRecoveryShouldGiveUp({
  required bool syncSucceeded,
  required bool hostActive,
  required DateTime now,
  required int firstMissAtMs,
}) {
  if (!syncSucceeded || firstMissAtMs <= 0) return false;
  final grace = hostActive
      ? kPeerRecoveryGiveUpWhenHostActive
      : kPeerRecoveryGiveUpWhenIdle;
  return now.millisecondsSinceEpoch - firstMissAtMs > grace.inMilliseconds;
}

/// 传输层可恢复失败。发送链路据此跳过「写系统错误消息 / 回填输入框」，
/// 改由恢复票据自愈；其余异常沿用原有失败表现。
class PeerTurnRecoverableException implements Exception {
  final String requestId;
  final String reason;

  const PeerTurnRecoverableException({
    required this.requestId,
    this.reason = '',
  });

  @override
  String toString() => kPeerTurnRecoveringMessage;
}

bool isRecoverableSendError(Object error) =>
    error is PeerTurnRecoverableException;

enum PeerTurnRecoveryPhase {
  recovering,
  recovered,
  failed,

  /// 用户主动停止/取消，票据作废；UI 只收起提示。
  cancelled,
}

class PeerRecoveryTicket {
  final String requestId;
  final String peerId;
  final String remoteAgentId;
  final String localAgentId;
  final String channelId;
  final String sessionId;
  final String userMessageId;
  final String userId;
  final String userName;
  final String agentName;

  /// 判死前已收到的 UTF-16 长度，用作 resume 探针的 known_content_length。
  final int receivedLength;

  /// 用户原始提问，仅在最终恢复失败时用于把文本交回输入框。
  final String promptContent;

  /// 主机是否回过帧 / 已出过字。决定收口宽限期，见
  /// [peerRecoveryShouldGiveUp]。跨进程时可由 receivedLength /
  /// accumulatedContent 推定，不依赖内存里的 heardFromHost。
  final bool hostActive;

  /// `recovering` / `failed`。失败也必须落盘：用户没点「回填原文」就杀进程，
  /// 下次冷启动仍要给一次恢复入口。
  final String state;

  final int createdAtMs;

  /// 第一次「同步成功但 transcript 里没有回复」的时刻。宽限期从这里起算，
  /// 不把手机离线的时间算进去。
  final int firstMissAtMs;

  /// 已经发出的恢复尝试次数（含本次）。
  final int attempts;

  /// 下次允许尝试的 epoch ms；退避见 [peerRecoveryRetryDelay]。
  final int nextAttemptAtMs;

  const PeerRecoveryTicket({
    required this.requestId,
    required this.peerId,
    required this.remoteAgentId,
    required this.localAgentId,
    required this.channelId,
    required this.sessionId,
    required this.userMessageId,
    required this.userId,
    required this.userName,
    required this.agentName,
    required this.receivedLength,
    required this.promptContent,
    required this.createdAtMs,
    this.hostActive = false,
    this.state = kPeerRecoveryStateRecovering,
    this.attempts = 0,
    this.nextAttemptAtMs = 0,
    this.firstMissAtMs = 0,
  });

  bool get isFailed => state == kPeerRecoveryStateFailed;

  PeerRecoveryTicket copyWith({
    int? attempts,
    int? nextAttemptAtMs,
    int? firstMissAtMs,
    String? state,
    String? promptContent,
    String? channelId,
    bool? hostActive,
  }) =>
      PeerRecoveryTicket(
        requestId: requestId,
        peerId: peerId,
        remoteAgentId: remoteAgentId,
        localAgentId: localAgentId,
        channelId: channelId ?? this.channelId,
        sessionId: sessionId,
        userMessageId: userMessageId,
        userId: userId,
        userName: userName,
        agentName: agentName,
        receivedLength: receivedLength,
        promptContent: promptContent ?? this.promptContent,
        hostActive: hostActive ?? this.hostActive,
        state: state ?? this.state,
        createdAtMs: createdAtMs,
        attempts: attempts ?? this.attempts,
        nextAttemptAtMs: nextAttemptAtMs ?? this.nextAttemptAtMs,
        firstMissAtMs: firstMissAtMs ?? this.firstMissAtMs,
      );

  /// 没有会话/agent 锚点的票据无法做定向历史同步，写出来也补不回任何东西。
  /// `sessionId` 可由 channelId 推导（[syncHistory] 内部就是这么做的），
  /// 不作为可恢复的必要条件。
  bool get isActionable =>
      requestId.isNotEmpty &&
      peerId.isNotEmpty &&
      remoteAgentId.isNotEmpty &&
      localAgentId.isNotEmpty &&
      channelId.isNotEmpty;

  Map<String, Object?> toMap() => {
        'request_id': requestId,
        'peer_id': peerId,
        'remote_agent_id': remoteAgentId,
        'local_agent_id': localAgentId,
        'channel_id': channelId,
        'session_id': sessionId,
        'user_message_id': userMessageId,
        'user_id': userId,
        'user_name': userName,
        'agent_name': agentName,
        'received_length': receivedLength,
        'prompt_content': promptContent,
        'host_active': hostActive ? 1 : 0,
        'state': state,
        'created_at': createdAtMs,
        'first_miss_at': firstMissAtMs,
        'attempts': attempts,
        'next_attempt_at': nextAttemptAtMs,
      };

  factory PeerRecoveryTicket.fromMap(Map<String, Object?> row) =>
      PeerRecoveryTicket(
        requestId: row['request_id'] as String? ?? '',
        peerId: row['peer_id'] as String? ?? '',
        remoteAgentId: row['remote_agent_id'] as String? ?? '',
        localAgentId: row['local_agent_id'] as String? ?? '',
        channelId: row['channel_id'] as String? ?? '',
        sessionId: row['session_id'] as String? ?? '',
        userMessageId: row['user_message_id'] as String? ?? '',
        userId: row['user_id'] as String? ?? '',
        userName: row['user_name'] as String? ?? '',
        agentName: row['agent_name'] as String? ?? '',
        receivedLength: (row['received_length'] as num?)?.toInt() ?? 0,
        promptContent: row['prompt_content'] as String? ?? '',
        hostActive: (row['host_active'] as num?)?.toInt() == 1 ||
            // 兼容第一版票据的 host_heard 列
            (row['host_heard'] as num?)?.toInt() == 1,
        state: row['state'] as String? ?? kPeerRecoveryStateRecovering,
        createdAtMs: (row['created_at'] as num?)?.toInt() ?? 0,
        firstMissAtMs: (row['first_miss_at'] as num?)?.toInt() ?? 0,
        attempts: (row['attempts'] as num?)?.toInt() ?? 0,
        nextAttemptAtMs: (row['next_attempt_at'] as num?)?.toInt() ?? 0,
      );
}

bool isPeerRecoveryTicketExpired(
  PeerRecoveryTicket ticket, {
  required DateTime now,
  Duration ttl = kPeerRecoveryTtl,
}) {
  if (ticket.createdAtMs <= 0) return true;
  return now.millisecondsSinceEpoch - ticket.createdAtMs > ttl.inMilliseconds;
}

/// 恢复尝试的退避：前几次贴近重连窗口，之后拉长到 1 分钟，避免长期轮询
/// 把主机和手机都拖住。[attempts] 是本次尝试前的历史次数。
Duration peerRecoveryRetryDelay(int attempts) {
  if (attempts <= 0) return const Duration(seconds: 2);
  if (attempts == 1) return const Duration(seconds: 5);
  if (attempts == 2) return const Duration(seconds: 10);
  if (attempts == 3) return const Duration(seconds: 30);
  return const Duration(minutes: 1);
}

/// UI 侧的瞬时状态事件：不落库，聊天页据此显示/收起顶部提示。
class PeerTurnRecoveryEvent {
  final PeerTurnRecoveryPhase phase;
  final PeerRecoveryTicket ticket;

  /// 失败原因（如主机回合以 error 结束时的错误文案）。只随事件走，不落库；
  /// 冷启动 hydrate 出来的失败态没有它。
  final String reason;

  const PeerTurnRecoveryEvent(this.phase, this.ticket, {this.reason = ''});

  String get channelId => ticket.channelId;
  String get requestId => ticket.requestId;
  String get promptContent => ticket.promptContent;
  String get userMessageId => ticket.userMessageId;
}

/// 聊天页进页 / 回前台时是否回放该状态。只排除已经收口的相位；
/// `recovering` 也要回放（冷启动 hydrate 出来的票据没有 creation 事件），
/// 由 `PeerAgentClientService.claimRecoveryToast` 保证每张票据每进程只
/// 真正弹一次提示，不会每次开关页面都重弹。
bool peerRecoveryReplayOnEnter(PeerTurnRecoveryPhase phase) =>
    phase == PeerTurnRecoveryPhase.failed ||
    phase == PeerTurnRecoveryPhase.recovering;

/// 补回失败提示文案；主机回合以 error 结束时带上主机给的原因。
String peerRecoveryFailedMessage(String reason) {
  final r = reason.trim();
  if (r.isEmpty) return '这条回复没能补回，可手动重发';
  final short = r.length > 80 ? '${r.substring(0, 80)}…' : r;
  return '这条回复没能完成（$short），可手动重发';
}

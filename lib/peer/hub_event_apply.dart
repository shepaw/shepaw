/// 主机事件日志在客户端上的纯规则：游标、缺口、重置、消息去重。
library;

/// 主机重复写同一条消息正文时记在 `metadata` 里的版本（事件 seq）。
/// 用它可以区分「同一 id 的哪一代快照」，不必只靠正文长短猜。
const String hubContentSeqMetaKey = 'hub_content_seq';

/// 要不要用这次事件的正文覆盖已有正文。
///
/// `message.created` 是终态行（[finalSnapshot] = true）：更新的一代直接取胜，
/// 哪怕正文更短——主机订正 / 脱敏、或重试换了新答案都该显示新的一份。
/// `message.updated` 是 durable 进度快照，节流后可能落后于在线设备已经出字的
/// 正文，仍按「只升不降」比较长度，只是旧一代（seq 更小）一律不收。
///
/// 两边缺任一版本（老行、旧主机、流式 chunk 写过的行）时一律退回长度口径，
/// 保持旧行为，不把已经出字的正文往回覆盖。
bool shouldReplaceHubContent({
  required int existingLength,
  required int incomingLength,
  required int? existingSeq,
  required int? incomingSeq,
  required bool finalSnapshot,
}) {
  if (existingSeq != null && incomingSeq != null) {
    // 重置 / events_sync 回放拿到的旧一代快照，即便更长也不能盖回新答案。
    if (incomingSeq < existingSeq) return false;
    if (finalSnapshot && incomingSeq > existingSeq) return true;
  }
  return incomingLength > existingLength;
}

class HubEvent {
  const HubEvent({
    required this.seq,
    required this.kind,
    required this.channelId,
    required this.agentId,
    required this.origin,
    required this.data,
  });

  final int seq;
  final String kind;
  final String channelId;
  final String agentId;
  final String origin;
  final Map<String, dynamic> data;

  static HubEvent? parse(Object? raw) {
    if (raw is! Map) return null;
    final seq = raw['seq'];
    final kind = raw['kind'];
    if (seq is! int || kind is! String || kind.isEmpty) return null;
    final data = raw['data'];
    return HubEvent(
      seq: seq,
      kind: kind,
      channelId: raw['channel_id'] as String? ?? '',
      agentId: raw['agent_id'] as String? ?? '',
      origin: raw['origin'] as String? ?? '',
      data: data is Map ? Map<String, dynamic>.from(data) : const {},
    );
  }
}

class HubSyncPage {
  const HubSyncPage({
    required this.events,
    required this.headSeq,
    required this.reset,
  });

  final List<HubEvent> events;
  final int headSeq;
  final bool reset;

  static HubSyncPage? parse(Map<String, dynamic> raw) {
    final head = raw['head_seq'];
    if (head is! int) return null;
    final events = <HubEvent>[];
    final listed = raw['events'];
    if (listed is List) {
      for (final item in listed) {
        final event = HubEvent.parse(item);
        if (event != null) events.add(event);
      }
    }
    return HubSyncPage(
      events: events,
      headSeq: head,
      reset: raw['reset'] == true,
    );
  }
}

/// 实时事件相对本地游标怎么处理。
enum HubCursorStep { apply, duplicate, gap }

HubCursorStep cursorStep(int lastSeq, int eventSeq) {
  if (eventSeq <= lastSeq) return HubCursorStep.duplicate;
  if (lastSeq != 0 && eventSeq != lastSeq + 1) return HubCursorStep.gap;
  return HubCursorStep.apply;
}

/// 一页同步之后的游标。重置时以这页最后一条为准，中间缺号不再补。
int cursorAfterPage(int lastSeq, HubSyncPage page) {
  if (page.events.isEmpty) return page.reset ? 0 : lastSeq;
  if (page.reset) return page.events.last.seq;
  var cursor = lastSeq;
  for (final event in page.events) {
    if (cursorStep(cursor, event.seq) == HubCursorStep.apply) {
      cursor = event.seq;
    }
  }
  return cursor;
}

bool syncCaughtUp(int cursor, int headSeq) => cursor >= headSeq;

/// 同一条消息 id 已经在本地时，不再插第二次。
bool shouldInsertMessage(bool exists) => !exists;

/// 本机流式占位行的 id 前缀。落库 / 收尾 / 重启后按前缀清理都用它。
const liveTurnPlaceholderPrefix = 'hub-live-';

String liveTurnPlaceholderId(String turnId) =>
    '$liveTurnPlaceholderPrefix$turnId';

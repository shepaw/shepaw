import 'pouch_scope.dart';

/// 从一次聊天打开储物袋时的起始位置。
///
/// 和主机 `pouch_file_end` 的落点对齐：浏览器不用另写，入口只带上这个
/// 分区和路径。私聊会话 id 用 channel id；群聊用这一端选过的会话 id
/// （没选过就是空）。owner / session 的清洗规则跟主机的
/// `sanitize_segment` / `scope_compatible_id` 一致，拼不出合法 scope
/// 时同样退回 `files/uploads/<owner>/attachments`。
class ChatStorageOpenTarget {
  const ChatStorageOpenTarget({
    required this.scope,
    required this.path,
    required this.relatedPrefix,
  });

  final PouchScope scope;

  /// 该分区里这次聊天的附件目录。空字符串表示分区根。
  final String path;

  /// 左栏要补上的 scope 前缀（`agent:<id>` / `group:<id>`）。
  ///
  /// 顶层名单不列会话分区，同一只助手或同一个群的会话要靠这个前缀补回去。
  /// owner 本身不是合法 scope id 时为空。
  final String relatedPrefix;
}

/// 私聊附件用的助手 id 和会话 id，跟实际上传帧一致。
///
/// 本机回合和主机惜宝走 `pouch_file_*`：助手 id 是本机 id，惜宝用主机上的 id，
/// 会话 id 就是频道 id。其它 peer 引擎走 `agent_file_*`：助手 id 是
/// `remote_agent_id`，已同步会话要剥掉 `psess_`（和
/// `hostSessionIdForChannel` 同一条规则）。
({String agentId, String channelId}) resolveChatStorageIdentity({
  required String agentId,
  required String channelId,
  required bool hostTurn,
  required bool hostShe,
  String? remoteAgentId,
  String? hostSheAgentId,
}) {
  if (hostTurn) {
    final she = hostShe ? (hostSheAgentId ?? '').trim() : '';
    return (
      agentId: she.isNotEmpty ? she : agentId,
      channelId: channelId,
    );
  }
  final remote = (remoteAgentId ?? '').trim();
  return (
    agentId: remote.isNotEmpty ? remote : agentId,
    channelId: _peerSessionId(channelId),
  );
}

/// `agent_file_*` 带上的会话 id。`psess_` 是本机给已同步远端会话加的壳。
String _peerSessionId(String channelId) {
  const prefix = 'psess_';
  if (channelId.startsWith(prefix)) {
    return channelId.substring(prefix.length);
  }
  return channelId;
}

/// [group] 为真时 [channelId] 是群频道 id（主机把它当作 group owner），
/// [sessionId] 是这一端选过的群会话；为假时 [agentId] 是助手 id，
/// [channelId] 就是私聊会话 id。
ChatStorageOpenTarget resolveChatStorageOpen({
  required bool group,
  String agentId = '',
  required String channelId,
  String sessionId = '',
}) {
  final ownerRaw =
      group ? channelId : (agentId.trim().isNotEmpty ? agentId : channelId);
  final owner = _hostOwnerId(ownerRaw);
  final sid = _hostSessionId(group ? sessionId : channelId);
  final prefix = isValidPouchScopeId(owner)
      ? (group ? 'group:$owner' : 'agent:$owner')
      : '';
  final scopeId = group
      ? (sid.isEmpty ? 'group:$owner' : 'group:$owner:session:$sid')
      : (sid.isEmpty ? 'agent:$owner' : 'agent:$owner:session:$sid');
  final parsed = PouchScope.tryParse(scopeId);
  if (parsed == null) {
    return ChatStorageOpenTarget(
      scope: PouchScope.files,
      path: 'uploads/$owner/attachments',
      relatedPrefix: prefix,
    );
  }
  return ChatStorageOpenTarget(
    scope: parsed,
    path: _attachmentPath(group: group, hasSession: sid.isNotEmpty),
    relatedPrefix: prefix,
  );
}

/// 私聊附件直接在会话的 `attachments/` 下。
/// 群会话放在 `attachments/uploads/`。
/// 没有会话时，群在 `group:<gid>` 的 `shared/files/attachments`，私聊在 `agent:<aid>` 的 `files/attachments`。
String _attachmentPath({required bool group, required bool hasSession}) {
  if (!hasSession) return group ? 'shared/files/attachments' : 'files/attachments';
  if (group) return 'attachments/uploads';
  return 'attachments';
}

/// 主机 `sanitize_segment`：空串变成 `_default`，`@` `+` 保留。
String _hostOwnerId(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '_default';
  final normalized =
      trimmed.replaceAll('/', '_').replaceAll('\\', '_').replaceAll('..', '_');
  final out = StringBuffer();
  for (final rune in normalized.runes) {
    final ch = String.fromCharCodes([rune]);
    final keep = (ch.codeUnitAt(0) < 128 && _isAsciiAlphaNum(ch)) ||
        ch == '_' ||
        ch == '.' ||
        ch == '-' ||
        ch == '@' ||
        ch == '+';
    out.write(keep ? ch : '_');
  }
  return out.toString();
}

/// 主机 `scope_compatible_id`：只留 scope id 认的字符，最长 120。
/// 调用方已经把空白会话当成「没有会话」，这里不再 trim。
String _hostSessionId(String raw) {
  if (raw.trim().isEmpty) return '';
  final out = StringBuffer();
  var count = 0;
  for (final rune in raw.runes) {
    if (count >= 120) break;
    final ch = String.fromCharCodes([rune]);
    final keep = ch.codeUnitAt(0) < 128 &&
        (_isAsciiAlphaNum(ch) || ch == '.' || ch == '_' || ch == '-');
    out.write(keep ? ch : '_');
    count++;
  }
  return out.toString();
}

bool _isAsciiAlphaNum(String ch) {
  final code = ch.codeUnitAt(0);
  return (code >= 0x30 && code <= 0x39) ||
      (code >= 0x41 && code <= 0x5a) ||
      (code >= 0x61 && code <= 0x7a);
}

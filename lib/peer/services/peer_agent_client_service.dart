/// Agent-over-Peer 消费方（client）服务。
///
/// 运行在「访问别人 agent」的一侧（如手机）。职责：
/// - 配对设备连上后，自动向其请求「可外部访问的本地 agent 列表」，并把结果
///   落库为 `protocol == ProtocolType.peer` 的 [RemoteAgent]，使其像普通 agent
///   一样出现在会话列表。
/// - 设备断开时把这些 agent 标记为离线；删除配对时清理对应 agent。
/// - 提供 [sendChat]：把用户消息通过 P2P 通道发给对端，流式接收回复。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../models/attachment_data.dart';
import '../../models/instruction_message.dart';
import '../../models/client_device_info.dart';
import '../../models/channel.dart';
import '../../models/agent_node.dart';
import '../../models/remote_agent.dart';
import '../../models/agent_memory_entry.dart';
import '../../models/acp_protocol.dart';
import '../../services/task/acp_task_contract.dart';
import '../../utils/progress_content_utils.dart';
import '../../services/diagnostic_config.dart';
import '../../services/chat_service.dart';
import '../../services/app_lifecycle_service.dart';
import '../../services/local_database_service.dart';
import '../../services/local_file_storage_service.dart';
import '../../services/instruction_command_client.dart';
import '../../services/logger_service.dart';
import '../../services/messaging/host_attachment_sync.dart';
import '../../services/messaging/message_implicit_prompt.dart';
import '../../services/serial_task_queue.dart';
import '../../services/device_node/command_approval_inbox.dart';
import '../../services/device_node/device_command_runner.dart';
import '../../services/device_node/device_hello.dart';
import '../../services/approval/pending_approval_hub.dart';
import '../../services/approval/pending_approval_item.dart';
import '../../services/session/client_session_sync.dart';
import '../../services/session/cli_execute_peer_handler.dart';
import '../../services/she_agent_impression_service.dart';
import '../../services/she_service.dart';
import '../../services/local_user_identity.dart';
import '../../service_locator.dart' show getIt;
import '../interaction_card_close.dart';
import '../models/card_status.dart';
import '../../utils/engine_avatars.dart';
import '../../utils/session_utils.dart';
import '../../services/messaging/chat_history_content.dart';
import '../../storage/agent_roster.dart';
import '../../storage/pouch_login.dart';
import '../../storage/pouch_sqlite.dart';
import '../../storage/pouch_login_keeper.dart';
import '../../storage/pouch_role.dart';
import '../../storage/store_service.dart';
import '../pouch_duties.dart';
import '../pouch_pair.dart';
import '../pouch_roster.dart';
import '../pouch_turn_relay.dart';
import 'peer_connection.dart' show PeerConnectionEvent, PeerConnectionEventType;
import '../peer_approval_payload.dart';
import '../host_she_turn.dart';
import 'peer_agent_ids.dart';
import 'flow_session_open.dart'
    show ensureFlowSessionShell, ensureLocalSessionShell;
import 'peer_connection_manager.dart';
import 'peer_inflight_turn.dart';
import 'peer_storage_service.dart';
import 'peer_turn_recovery.dart';
import 'peer_turn_resume.dart';
import 'session_runtime_mirror.dart';
import 'warm_ready_registry.dart';
import '../../storage/agent_workspace_uris.dart';
import '../../storage/store_protocol.dart';

export 'peer_agent_ids.dart';

/// 「已同步的远端 peer 会话」在本地 channel id 上的前缀。
///
/// 本地 channel id = `psess_<远端 sessionId>`。发消息时会剥离前缀，把裸的远端
/// sessionId 作为 `session_id` 发回对端，从而命中 acp-proxy 预置的映射并 resume
/// 到真实的上游会话——保证本地会话与远端一一对应、不串 session。
const String kSyncedPeerSessionPrefix = 'psess_';

/// Overlap subtracted from the last history-sync watermark so borderline
/// updates are not missed across consecutive syncs.
const Duration kPeerHistorySyncOverlap = Duration(minutes: 2);

/// Prefix of [peerHistoryLastSyncPrefsKey]. 按前缀作废时用它扫 key，
/// 不必先枚举本机有哪些 Agent。
const String peerHistoryLastSyncPrefsPrefix = 'peer_history_last_sync_';

/// Prefix of [peerHistoryUnstampedPrefsKey].
const String peerHistoryUnstampedPrefsPrefix = 'peer_history_unstamped_';

/// SharedPreferences key for the agent-level history sync watermark.
String peerHistoryScopeSegment() {
  final pouch = PouchSqlite.activePouchId;
  if (pouch == null || pouch.isEmpty) return '';
  return '${pouch}_';
}

String peerHistoryLastSyncPrefsKey(String localAgentId) =>
    '$peerHistoryLastSyncPrefsPrefix${peerHistoryScopeSegment()}$localAgentId';

/// SharedPreferences key for remote session ids already mirrored with no
/// `updatedAt`. See [selectDirtySessions].
String peerHistoryUnstampedPrefsKey(String localAgentId) =>
    '$peerHistoryUnstampedPrefsPrefix${peerHistoryScopeSegment()}$localAgentId';

/// 由远端 sessionId 生成本地已同步会话的 channel id。
String syncedPeerChannelId(String remoteSessionId) =>
    '$kSyncedPeerSessionPrefix$remoteSessionId';

/// 若 [channelId] 是已同步的远端会话，返回其绑定的远端 sessionId，否则返回 null。
String? remoteSessionIdFromChannelId(String channelId) =>
    channelId.startsWith(kSyncedPeerSessionPrefix)
        ? channelId.substring(kSyncedPeerSessionPrefix.length)
        : null;

/// 票据记录的是发送时的本地 channel 字符串；syncSessions 会把
/// `psess_<sid>` 壳收敛成 legacy `<sid>`。所有入口都按主机会话口径比较，
/// 否则「停止」与「进页回放」会找不到同一条票据。
bool samePeerRecoveryChannel(String a, String b) {
  if (a == b) return true;
  return (remoteSessionIdFromChannelId(a) ?? a) ==
      (remoteSessionIdFromChannelId(b) ?? b);
}

/// 空会话在主机上的登记结果。
enum HostEmptySessionResult { absent, removed, notEmpty, failed }

/// 用户删除会话时主机的处理结果。
///
/// [archived] 表示主机上已有消息，只做了归档；数据仍保留，同一会话再有新消息
/// 会重新出现在名单里。
enum HostSessionDeleteResult { absent, removed, archived, failed }

/// 发给主机的会话 id。`psess_` 壳剥掉，本机新建的 `dm_` 原样带上。
String hostSessionIdForChannel(String channelId) =>
    remoteSessionIdFromChannelId(channelId) ?? channelId;

/// P6：这张表单卡是不是工作流发起的（群外 gate / 节点 ask_user）。
///
/// 主机收到 `agent_form_resp` 后自己推进运行（`Event::UserAnswered` 重派节点、
/// `answer_gate_at` 收口关卡），App 不能再像普通 DM 的 deferred 卡那样补一轮
/// `agent_chat` —— 那一轮会和主机重派的回合在同一条会话里并发跑。
/// 认裸主机会话 id（`flow_…`）、流程回合 request id
/// （`flow-` / `flowgate-` / `flowhuman-`）；老帧只剩 approval_id 时也认。
/// `flowhuman-` 是 judge / plan 代判失败后的裁决卡：已落库的 deferred 卡
/// 会把 `channel_id` 从 metadata 里剥掉，只剩 request_id / approval_id，
/// 不认这个前缀的话 App 会误当普通 DM 延期卡补一轮 `agent_chat`，与主机
/// 重派的回合并发。
bool isFlowFormCard({
  String? channelId,
  String? requestId,
  String? approvalId,
}) {
  bool hasPrefix(String? raw, List<String> prefixes) {
    if (raw == null) return false;
    final value = raw.trim();
    if (value.isEmpty) return false;
    return prefixes.any(value.startsWith);
  }

  return hasPrefix(channelId, const ['flow_']) ||
      hasPrefix(requestId, const ['flow-', 'flowgate-', 'flowhuman-']) ||
      hasPrefix(approvalId, const ['flow-', 'flowgate-', 'flowhuman-']);
}

/// 本机频道里，主机这次名单没有的那些。
///
/// 群绑定和 She 中转留下；刚在本机建、还没发出去的空会话留下。其余以主机
/// 名单为准删掉，两台客户端的会话列表才对得上。
///
/// [protectedChannelIds] 是当前绝不能删的会话（正在看、有回合在跑、刚登记
/// 到主机）：名单快照可能在操作之前就取好了，不能拿旧快照判它们「主机没有」。
/// [preserveClientSessions] 打开时跳过官方终端 / IDE 会话：主机关掉同步开关
/// 后名单里本来就不含它们，这不代表被删了。
Set<String> peerChannelIdsAbsentFromHost({
  required Iterable<Channel> local,
  required Set<String> hostSessionIds,
  Set<String> freshChannelIds = const {},
  Set<String> protectedChannelIds = const {},
  bool preserveClientSessions = false,
}) {
  final drop = <String>{};
  for (final channel in local) {
    if (channel.type != 'dm') continue;
    final group = channel.sourceGroupChannelId?.trim() ?? '';
    final she = channel.sourceSheChannelId?.trim() ?? '';
    if (group.isNotEmpty || she.isNotEmpty) continue;
    if (freshChannelIds.contains(channel.id)) continue;
    if (protectedChannelIds.contains(channel.id)) continue;
    if (preserveClientSessions && channel.sessionOrigin != null) continue;
    final bare = remoteSessionIdFromChannelId(channel.id);
    if (hostSessionIds.contains(channel.id)) continue;
    if (bare != null && hostSessionIds.contains(bare)) continue;
    drop.add(channel.id);
  }
  return drop;
}

/// Remote session ids already represented by local peer-agent channels.
///
/// Includes both `psess_<remoteSessionId>` shells and legacy live channels whose
/// id was sent to the peer as `session_id` (typically `dm_*` / timestamped ids).
Set<String> collectLocalBoundRemoteSessionIds(
  Iterable<String> localChannelIds,
  Set<String> remoteSessionIds,
) {
  final bound = <String>{};
  for (final id in localChannelIds) {
    final fromPsess = remoteSessionIdFromChannelId(id);
    if (fromPsess != null) {
      bound.add(fromPsess);
    } else if (remoteSessionIds.contains(id)) {
      bound.add(id);
    }
  }
  return bound;
}

/// Map a local chat channel to the peer-visible session id, when known.
String? peerRemoteSessionIdForLocalChannel(
  String? localChannelId, {
  Set<String>? knownRemoteSessionIds,
}) {
  if (localChannelId == null || localChannelId.isEmpty) return null;
  final fromPsess = remoteSessionIdFromChannelId(localChannelId);
  if (fromPsess != null) return fromPsess;
  if (knownRemoteSessionIds != null &&
      knownRemoteSessionIds.contains(localChannelId)) {
    return localChannelId;
  }
  return null;
}

/// Choose the local channel id to mirror [remoteSessionId].
///
/// Prefer an existing live channel whose id equals the remote session id so
/// incremental sync does not fork a duplicate `psess_` shell. Otherwise reuse
/// an existing `psess_` channel or default to creating one.
String resolveLocalPeerChannelId(
  String remoteSessionId, {
  required bool psessExists,
  required bool legacyExists,
}) {
  if (legacyExists) return remoteSessionId;
  if (psessExists) return syncedPeerChannelId(remoteSessionId);
  return syncedPeerChannelId(remoteSessionId);
}

/// Whether [localChannelId] and [remoteSessionId] refer to the same peer session.
bool localChannelBindsRemoteSession(
  String localChannelId,
  String remoteSessionId,
) {
  final fromPsess = remoteSessionIdFromChannelId(localChannelId);
  if (fromPsess != null) return fromPsess == remoteSessionId;
  return localChannelId == remoteSessionId;
}

/// Sessions whose transcripts should be re-fetched for an incremental sync.
///
/// When [lastSyncAt] is null (first sync), every session is dirty. Otherwise a
/// session is dirty if `updatedAt >= lastSyncAt - overlap`.
///
/// A session with no `updatedAt` is dirty only until it has been mirrored once.
/// Treating "no stamp" as forever-dirty re-pulls the same Cursor IDE transcripts
/// on every app open; the replay then re-anchors unstamped turns to "now" and
/// those historical sessions sort above conversations just created on device.
/// [syncedUnstampedIds] is that already-mirrored set.
///
/// When [prioritizeSessionId] is set, that session is moved to the front.
List<PeerRemoteSession> selectDirtySessions(
  List<PeerRemoteSession> sessions, {
  DateTime? lastSyncAt,
  Duration overlap = kPeerHistorySyncOverlap,
  String? prioritizeSessionId,
  Set<String> syncedUnstampedIds = const {},
}) {
  final List<PeerRemoteSession> dirty;
  if (lastSyncAt == null) {
    dirty = List<PeerRemoteSession>.of(sessions);
  } else {
    final since = lastSyncAt.subtract(overlap);
    dirty = sessions.where((s) {
      if (s.updatedAt == null) {
        return !syncedUnstampedIds.contains(s.sessionId);
      }
      return !s.updatedAt!.isBefore(since);
    }).toList();
  }
  final prioritize = prioritizeSessionId;
  if (prioritize != null && prioritize.isNotEmpty) {
    dirty.sort((a, b) {
      if (a.sessionId == prioritize) return -1;
      if (b.sessionId == prioritize) return 1;
      return 0;
    });
  }
  return dirty;
}

/// 首屏历史该走主机会话库（`agent_session_history_req`）还是惜宝 ChatLog
/// （`pouch_chat_read`）。
///
/// 判定只看频道形态，不看 agent 是不是 peer agent：`psess_` 本身就是「主机同步
/// 下来的会话壳」，正文一律在 `AgentSessionStore`。惜宝 flow 节点会话
/// （`psess_flow_<tag>_she`）也是这种壳，但内置惜宝不是 peer agent —— 用
/// `isPeerAgent` 当条件会把它漏回 ChatLog，而 ChatLog 里根本没有节点会话，
/// 从抽屉进去依旧一片空白。
///
/// 只认「工作流节点」和「DM」两类：群 / IDE / 委派 / `part-flow-` 占位行仍走
/// 原来的 `readHostChannelMessages` 或 `agent_group_view_req`。主机会话库对
/// 那些会话返回的是只读页（甚至空正文），让 store-backed 的整表重装盖掉
/// ChatLog 已有的合并视图反而会变差。
bool usesSyncedPeerHistoryChannel(String channelId) {
  if (!channelId.startsWith(kSyncedPeerSessionPrefix)) return false;
  final bare = channelId.substring(kSyncedPeerSessionPrefix.length);
  return bare.startsWith('flow_') || bare.startsWith('dm_');
}

/// 在途回合会不会挡住这轮 store-backed 历史同步。
///
/// 当前打开的会话即便本机有在途回合也要拉：从抽屉进一条没结束的工作流会话
/// 时，提问和流式占位都还在主机会话库里，跳过就整页空白。`syncHistory` 自己
/// 会保留本机在途回合的行（`_inflightPreserveIds`），不会把流式气泡冲掉。
bool shouldSkipHistoryForInflight({
  required bool hasInflight,
  required bool isPrioritized,
}) =>
    hasInflight && !isPrioritized;

/// 历史正文要拉哪些会话。关掉开关时，这个 agent 自己的官方终端 / IDE 会话不进这一轮。
List<PeerRemoteSession> sessionsMirroredForHistory(
  List<PeerRemoteSession> sessions, {
  required bool includeClientSessions,
}) {
  if (includeClientSessions) return sessions;
  return [
    for (final session in sessions)
      if (!session.isClientSession) session,
  ];
}

/// 本地还没有正文的会话。水位只看远端 `updatedAt`，刚建出来的空壳
/// 往往比水位旧，会被整段跳过，标题在、内容永远空着。
List<PeerRemoteSession> sessionsMissingLocalTranscript(
  List<PeerRemoteSession> sessions, {
  required Set<String> alreadyDirty,
  required Set<String> syncedUnstampedIds,
  required Set<String> emptyLocalSessionIds,
}) {
  return [
    for (final session in sessions)
      if (!alreadyDirty.contains(session.sessionId) &&
          !syncedUnstampedIds.contains(session.sessionId) &&
          emptyLocalSessionIds.contains(session.sessionId))
        session,
  ];
}

/// [PeerAgentClientService.sendChat] 的结果。
class PeerChatResult {
  final String content;
  final Map<String, dynamic>? metadata;

  /// P2P `agent_chat` request id — correlates frames, approvals, and traces.
  final String? requestId;
  PeerChatResult({
    required this.content,
    this.metadata,
    this.requestId,
  });
}

/// 对端某个 agent 已知的一条会话（由 `agent_sessions_resp` 返回）。
///
/// [sessionId] 是「回发给对端 `agent_chat` 的 session_id」——本端据此建立/绑定
/// 一条本地 channel，从此该会话的每条消息都用同一 session_id 打过去，保证与远端
/// 会话一一对应、不串。
class PeerRemoteSession {
  final String sessionId;
  final String? title;
  final DateTime? updatedAt;

  /// 远端完整记录的条数。缺省表示这一来源没给出可靠条数，判脏时退回 `updatedAt`。
  final int? messageCount;

  /// 主机侧是否已将该会话标记为全部已读（或该会话为外部只读 IDE 会话）。
  final bool isRead;
  final bool readOnly;
  final int? readCount;
  final DateTime? readAt;

  /// 主机给的来源。`shepaw` 是权威会话；`ide` / `terminal` / `external` 是
  /// agent 自己的客户端会话。
  final String? source;

  PeerRemoteSession({
    required this.sessionId,
    this.title,
    this.updatedAt,
    this.messageCount,
    this.isRead = false,
    this.readOnly = false,
    this.readCount,
    this.readAt,
    this.source,
  });

  /// 这个 agent 自己的官方终端或 IDE 会话，不是 ShePaw 会话。
  bool get isClientSession => isAgentClientSessionSource(source);

  /// 要写进本地频道的来源标签。ShePaw 会话不打标签。
  String? get clientSessionOrigin => isClientSession ? source!.trim() : null;

  static PeerRemoteSession? fromJson(Map<String, dynamic> json) {
    final rawId = json['session_id'];
    final id = rawId is String ? rawId : rawId?.toString();
    if (id == null || id.isEmpty) return null;
    DateTime? updated;
    final rawUpdated = json['updated_at'];
    if (rawUpdated is String && rawUpdated.isNotEmpty) {
      updated = DateTime.tryParse(rawUpdated);
    } else if (rawUpdated is num) {
      final ms = rawUpdated.toInt();
      if (ms > 0) {
        updated = DateTime.fromMillisecondsSinceEpoch(
          ms < 1000000000000 ? ms * 1000 : ms,
          isUtc: true,
        );
      }
    }
    final title = (json['title'] as String?)?.trim();
    int? messageCount;
    final rawCount = json['message_count'];
    if (rawCount is num) messageCount = rawCount.toInt();
    int? readCount;
    final rawReadCount = json['read_count'];
    if (rawReadCount is num) readCount = rawReadCount.toInt();
    DateTime? readAt;
    final rawReadAt = json['read_at'];
    if (rawReadAt is String && rawReadAt.isNotEmpty) {
      readAt = DateTime.tryParse(rawReadAt);
    } else if (rawReadAt is num) {
      final ms = rawReadAt.toInt();
      if (ms > 0) {
        readAt = DateTime.fromMillisecondsSinceEpoch(
          ms < 1000000000000 ? ms * 1000 : ms,
          isUtc: true,
        );
      }
    }
    final readOnly = json['read_only'] == true || json['archived'] == true;
    final isRead = json['is_read'] == true || json['is_read'] == 1 || readOnly;
    final rawSource = (json['source'] as String?)?.trim();
    return PeerRemoteSession(
      sessionId: id,
      title: (title != null && title.isNotEmpty) ? title : null,
      updatedAt: updated,
      messageCount: messageCount,
      isRead: isRead,
      readOnly: readOnly,
      readCount: readCount,
      readAt: readAt,
      source: (rawSource != null && rawSource.isNotEmpty) ? rawSource : null,
    );
  }
}

/// 解析 `agent_sessions_resp` / digest 里的会话数组。
///
/// 返回 `null` 表示这份名单不可信（缺字段、有条目解析不了）：调用方必须
/// 当成「没问到」，绝不能当成「主机确认没有会话」去剪枝。只有每个条目都
/// 读懂了才返回列表（可以是空列表）。
List<PeerRemoteSession>? parsePeerSessionList(Object? raw) {
  if (raw is! List) return null;
  final out = <PeerRemoteSession>[];
  for (final item in raw) {
    if (item is! Map) return null;
    final parsed = PeerRemoteSession.fromJson(Map<String, dynamic>.from(item));
    if (parsed == null) return null;
    out.add(parsed);
  }
  return out;
}

/// 一页 `agent_session_history_resp`。
///
/// [supportsCursor] 只看响应里有没有 `cursor` 字段。旧 Hub 没有这个字段。
class PeerHistoryPage {
  final List<PeerHistoryMessage> messages;
  final int from;
  final int total;
  final String? cursor;
  final bool hasMore;
  final bool reset;
  final bool completed;
  final bool supportsCursor;
  final bool readOnly;
  final bool archived;
  final int? readCount;
  final DateTime? readAt;

  const PeerHistoryPage({
    this.messages = const [],
    this.from = 0,
    this.total = 0,
    this.cursor,
    this.hasMore = false,
    this.reset = false,
    this.completed = false,
    this.supportsCursor = false,
    this.readOnly = false,
    this.archived = false,
    this.readCount,
    this.readAt,
  });

  static const incomplete = PeerHistoryPage();
  static const empty = PeerHistoryPage(completed: true);
}

/// One replayed conversation turn from a peer session's transcript
/// (via `agent_session_history_resp`).
class PeerHistoryMessage {
  /// `user` or `agent`.
  final String role;
  final String content;
  final String? messageId;

  /// Original send time from the standard history protocol (`created_at`).
  /// Engine-specific extraction happens in agent-bridge; the app only consumes
  /// this field.
  final DateTime? createdAt;

  /// Pre-split progress section (thinking/tools/plan) reconstructed by
  /// agent-bridge from the engine transcript. Rendered via the same
  /// `metadata.progress_content` collapsible the live stream uses, so a
  /// synced bubble looks like the live one.
  final String? progressContent;
  final String? progressTitle;
  final bool? progressAutoCollapse;

  /// Structured steps (`progress_steps`) sent alongside [progressContent] by
  /// newer hubs. Null when the hub predates them.
  final List<dynamic>? progressSteps;

  /// Hub history protocol annotations (`ui_hidden`, `history_exclude`, `kind`).
  final Map<String, dynamic>? metadata;

  /// `file` / `image` when the hub delivered a file card. Null stays text.
  final String? messageType;

  final String? replyTo;

  /// Host-recorded read state for this message (`true` when already read on host).
  final bool? isRead;

  PeerHistoryMessage({
    required this.role,
    required this.content,
    this.messageId,
    this.createdAt,
    this.progressContent,
    this.progressTitle,
    this.progressAutoCollapse,
    this.progressSteps,
    this.metadata,
    this.messageType,
    this.replyTo,
    this.isRead,
  });

  static PeerHistoryMessage? fromJson(Map<String, dynamic> json) {
    final role = json['role'] as String?;
    final content = json['content'] as String?;
    if (role == null || content == null) return null;
    DateTime? createdAt;
    final rawCreated = json['created_at'];
    if (rawCreated is String && rawCreated.isNotEmpty) {
      createdAt = DateTime.tryParse(rawCreated);
    }
    final rawProgress = json['progress_content'] as String?;
    final rawSteps = json['progress_steps'];
    Map<String, dynamic>? metadata;
    final rawMeta = json['metadata'];
    if (rawMeta is Map) {
      metadata = Map<String, dynamic>.from(rawMeta);
    }
    final rawIsRead = json['is_read'];
    final bool? isRead = (rawIsRead == true || rawIsRead == 1)
        ? true
        : (rawIsRead == false || rawIsRead == 0)
            ? false
            : null;
    return PeerHistoryMessage(
      role: role,
      // Older hub builds replayed the raw hint; ingest clean so it cannot
      // reach a bubble or the local database.
      content: MessageImplicitPrompt.stripImplicitBlocks(content),
      messageId: json['message_id'] as String?,
      createdAt: createdAt,
      progressContent: (rawProgress?.isNotEmpty ?? false) ? rawProgress : null,
      progressTitle: json['progress_title'] as String?,
      progressAutoCollapse: json['progress_auto_collapse'] as bool?,
      progressSteps:
          (rawSteps is List && rawSteps.isNotEmpty) ? rawSteps : null,
      metadata: metadata,
      messageType: _historyFileType(json['type']),
      replyTo: json['reply_to'] as String?,
      isRead: isRead,
    );
  }
}

/// 历史回放里的文件卡片。其它类型仍按文本消息落库。
String? _historyFileType(Object? raw) {
  final type = raw is String ? raw.toLowerCase() : '';
  if (type == 'file' || type == 'image') return type;
  return null;
}

/// 共用 `syncHistory` flight 时合并各调用方带来的会话时间锚点：只允许升级到
/// 更晚的时间，不能把已经拿到的锚点降级，也不能用 null 抹掉它。首屏 prefetch
/// 通常不带锚点，后到的 incremental 那趟带，取较晚的一份才不会让镜像行的
/// 合成时间落到本机较新消息之后。
DateTime? mergeSyncHistoryAnchor(DateTime? current, DateTime? incoming) {
  if (incoming == null) return current;
  if (current == null || incoming.isAfter(current)) return incoming;
  return current;
}

/// Assign display timestamps for a synced peer transcript.
///
/// Preference order per message:
/// 1. Protocol [PeerHistoryMessage.createdAt] (filled by agent-bridge)
/// 2. Existing local `created_at` for the same stable id — a resynced row keeps
///    the time it already has, so repeated syncs are idempotent
/// 3. [sessionUpdatedAt] / [fallbackEnd]-anchored synthetic times, one minute
///    apart, for rows the channel does not have yet
///
/// [latestMirroredLocalAt] is a lower bound for the batch, applied only when no
/// message carries a remote stamp: the session-level anchor
/// ([sessionUpdatedAt]) can lag by minutes, and storing it verbatim would sort
/// the whole synthesized batch above messages the channel already shows.
///
/// It must only account for local rows the remote transcript actually contains.
/// Counting a just-sent message that the remote has not committed yet would
/// shift the batch past it, pushing the previous turn's reply *below* the new
/// question — the reply then reads as an answer to it.
List<DateTime> assignPeerHistoryTimestamps(
  List<PeerHistoryMessage> history, {
  Map<String, DateTime> existingById = const {},
  DateTime? sessionUpdatedAt,
  DateTime? fallbackEnd,
  DateTime? latestMirroredLocalAt,
  String Function(PeerHistoryMessage message, int index)? idFor,
}) {
  if (history.isEmpty) return const [];
  final anyRemote = history.any((m) => m.createdAt != null);
  final end = sessionUpdatedAt ?? fallbackEnd ?? DateTime.now();
  final out = <DateTime>[];
  for (var i = 0; i < history.length; i++) {
    final m = history[i];
    final id = idFor?.call(m, i);
    final existing = id != null ? existingById[id] : null;
    if (m.createdAt != null) {
      out.add(m.createdAt!);
    } else if (existing != null) {
      out.add(existing);
    } else {
      final offsetFromEnd = history.length - 1 - i;
      out.add(end.subtract(Duration(minutes: offsetFromEnd)));
    }
  }
  // Ensure strictly non-decreasing order so chat sorting stays stable when
  // remote stamps and anchors mix.
  for (var i = 1; i < out.length; i++) {
    if (out[i].isBefore(out[i - 1])) {
      out[i] = out[i - 1].add(const Duration(seconds: 1));
    }
  }
  // Only synthesized batches get floored. Remote stamps are authoritative and
  // must land verbatim, otherwise every sync pushes the transcript later than
  // the last one and it drifts past newer local messages.
  final floor = latestMirroredLocalAt;
  if (!anyRemote && floor != null && out.last.isBefore(floor)) {
    final shift = floor.difference(out.last) + const Duration(seconds: 1);
    for (var i = 0; i < out.length; i++) {
      out[i] = out[i].add(shift);
    }
  }
  return out;
}

/// Whether one mirrored row should be written again.
///
/// Role, text, or progress changes always rewrite. A timestamp-only change
/// rewrites only when a remote stamp moves earlier — that corrects a previous
/// import that anchored an unstamped IDE transcript to "now". A later stamp on
/// unchanged text is repeated-sync drift and must be ignored.
bool peerHistoryRowNeedsWrite({
  required PeerHistoryMessage message,
  required Map<String, dynamic>? existingRow,
  required DateTime createdAt,

  /// 本地还有 mark_read 没补发出去时为 true，见下面已读那条的说明。
  bool keepLocalRead = false,
}) {
  if (existingRow == null) return true;
  final role =
      (existingRow['sender_type'] as String?) == 'user' ? 'user' : 'agent';
  if (role != message.role ||
      (existingRow['content'] as String? ?? '') != message.content) {
    return true;
  }
  if (_rowProgressContent(existingRow) != (message.progressContent ?? '')) {
    return true;
  }
  if (_rowClientDeviceKey(existingRow) != _messageClientDeviceKey(message)) {
    return true;
  }
  if (message.isRead == true && (existingRow['is_read'] as int? ?? 0) == 0) {
    return true;
  }
  // 主机权威：主机说没读，本地已读也要跟过去（已读口径已定为主机权威）。
  // 例外是本地还有 mark_read 没补发出去 —— 那时远端未读只是上行迟到，不是
  // 主机否定了已读，跟过去会让红点莫名复活，补发成功后再说。
  if (message.isRead != true &&
      (existingRow['is_read'] as int? ?? 0) == 1 &&
      !keepLocalRead) {
    return true;
  }
  final localAt = DateTime.tryParse(existingRow['created_at'] as String? ?? '');
  if (localAt == null) return true;
  if (localAt.toUtc().millisecondsSinceEpoch ==
      createdAt.toUtc().millisecondsSinceEpoch) {
    return false;
  }
  return createdAt.toUtc().isBefore(localAt.toUtc());
}

/// Whether [syncHistory] must rewrite local rows for a full transcript.
///
/// A length mismatch rewrites. Otherwise each row uses [peerHistoryRowNeedsWrite].
bool peerHistoryNeedsRewrite({
  required List<PeerHistoryMessage> history,
  required List<Map<String, dynamic>> existingAsc,
  required List<DateTime> createdAts,
  bool keepLocalRead = false,
}) {
  if (existingAsc.length != history.length ||
      createdAts.length != history.length) {
    return true;
  }
  for (var i = 0; i < history.length; i++) {
    if (peerHistoryRowNeedsWrite(
      message: history[i],
      existingRow: existingAsc[i],
      createdAt: createdAts[i],
      keepLocalRead: keepLocalRead,
    )) {
      return true;
    }
  }
  return false;
}

/// 冷启动和重建每页条数。新版 App 每次请求都带它。Hub 上限是 500。
const int kPeerHistoryPageLimit = 200;

enum PeerHistoryFetchMode { incremental, rebuild }

enum PeerHistoryApplyKind { full, slice, emptyReset }

enum PeerHistoryCursorAction { store, skip, storeEmpty }

/// 游标非空才增量。空字符串、没有记录，都从 0 开始重建。
PeerHistoryFetchMode peerHistoryFetchMode({required String? storedCursor}) {
  if (storedCursor != null && storedCursor.isNotEmpty) {
    return PeerHistoryFetchMode.incremental;
  }
  return PeerHistoryFetchMode.rebuild;
}

/// 本地还没有正文、也没有同步过时，进页先拉当前会话，不必等会话列表。
///
/// 已经有游标（包括远端确实为空）就交给增量同步，避免每次进页都打一次历史请求。
bool peerHistoryShouldPrefetchOpenChannel({
  required int localMessageCount,
  required bool hasCursorRow,
}) {
  return localMessageCount == 0 && !hasCursorRow;
}

/// 新版请求永远带 [limit]。重建的第一页不带 cursor。
({String? cursor, int limit}) peerHistoryHistoryRequest({
  required PeerHistoryFetchMode mode,
  String? cursor,
}) {
  return (
    cursor: mode == PeerHistoryFetchMode.incremental ? cursor : null,
    limit: kPeerHistoryPageLimit,
  );
}

PeerHistoryApplyKind peerHistoryApplyKind({
  required bool supportsCursor,
  required bool reset,
  required bool messagesEmpty,
}) {
  if (!supportsCursor) return PeerHistoryApplyKind.full;
  if (reset && messagesEmpty) return PeerHistoryApplyKind.emptyReset;
  return PeerHistoryApplyKind.slice;
}

/// 需要收尾的重建，中间页不存游标。空的 reset 存一条空游标。
PeerHistoryCursorAction peerHistoryCursorAction({
  required bool supportsCursor,
  required bool reset,
  required bool messagesEmpty,
  required bool needsCleanup,
  required bool hasMore,
  required String? cursor,
}) {
  if (!supportsCursor) return PeerHistoryCursorAction.skip;
  if (reset && messagesEmpty) return PeerHistoryCursorAction.storeEmpty;
  if (needsCleanup && hasMore) return PeerHistoryCursorAction.skip;
  if (cursor == null || cursor.isEmpty) return PeerHistoryCursorAction.skip;
  return PeerHistoryCursorAction.store;
}

/// 一页响应要怎么落库。带消息的 reset 会把这次同步转成需要收尾的重建。
class PeerHistoryStep {
  final PeerHistoryApplyKind kind;
  final bool restartCleanup;
  final PeerHistoryCursorAction cursorAction;
  final bool finishCleanup;

  const PeerHistoryStep({
    required this.kind,
    required this.restartCleanup,
    required this.cursorAction,
    required this.finishCleanup,
  });
}

PeerHistoryStep peerHistoryStep({
  required bool supportsCursor,
  required bool reset,
  required bool messagesEmpty,
  required bool hasMore,
  required String? pageCursor,
  required bool needsCleanup,
}) {
  final kind = peerHistoryApplyKind(
    supportsCursor: supportsCursor,
    reset: reset,
    messagesEmpty: messagesEmpty,
  );
  final restartCleanup = supportsCursor && reset && !messagesEmpty;
  final cleanup = needsCleanup || restartCleanup;
  return PeerHistoryStep(
    kind: kind,
    restartCleanup: restartCleanup,
    cursorAction: peerHistoryCursorAction(
      supportsCursor: supportsCursor,
      reset: reset,
      messagesEmpty: messagesEmpty,
      needsCleanup: kind == PeerHistoryApplyKind.slice && cleanup,
      hasMore: hasMore,
      cursor: pageCursor,
    ),
    finishCleanup: kind == PeerHistoryApplyKind.slice && cleanup && !hasMore,
  );
}

/// 重建收尾：删掉这次重建没再见到、也不在在途回合里的 `peerhist_*` 行。
Set<String> peerHistoryRebuildDeletes({
  required Iterable<String> localPeerhistIds,
  required Set<String> seenIds,
  required Set<String> preserveIds,
}) {
  return {
    for (final id in localPeerhistIds)
      if (!seenIds.contains(id) && !preserveIds.contains(id)) id,
  };
}

/// 切片里需要 upsert 的下标。id 用绝对位置 [from] + i。
List<int> peerHistorySliceWriteIndexes({
  required List<PeerHistoryMessage> history,
  required int from,
  required String channelId,
  required Map<String, Map<String, dynamic>> existingById,
  required List<DateTime> createdAts,
  bool keepLocalRead = false,
}) {
  final indexes = <int>[];
  for (var i = 0; i < history.length && i < createdAts.length; i++) {
    final id = peerHistoryMessageId(history[i], channelId, from + i);
    if (peerHistoryRowNeedsWrite(
      message: history[i],
      existingRow: existingById[id],
      createdAt: createdAts[i],
      keepLocalRead: keepLocalRead,
    )) {
      indexes.add(i);
    }
  }
  return indexes;
}

/// 增量删除时，`remoteIds` 要带上切片 id 和本地全部 `peerhist_*` id，这样更早的历史不会被删掉。
Set<String> peerHistorySliceDeleteRemoteIds({
  required Iterable<String> sliceIds,
  required Iterable<String> localPeerhistIds,
}) {
  return {...sliceIds, ...localPeerhistIds};
}

/// 远端给了 `message_count`，且和本地游标的 `total` 不一致（或本地还没有游标）。
bool sessionNeedsSyncForMessageCount(
  PeerRemoteSession session,
  Map<String, int> cursorTotals,
) {
  final count = session.messageCount;
  if (count == null) return false;
  final known = cursorTotals[session.sessionId];
  return known == null || known != count;
}

/// 水位、缺正文、`message_count` 三条里满足任意一条就同步。
List<PeerRemoteSession> assembleSessionsToSync({
  required List<PeerRemoteSession> sessions,
  required DateTime? lastSyncAt,
  Duration overlap = kPeerHistorySyncOverlap,
  required Set<String> syncedUnstampedIds,
  required Set<String> emptyLocalSessionIds,
  required Map<String, int> cursorTotals,
  String? prioritizeSessionId,
  String? openEmptySessionId,
}) {
  final dirty = selectDirtySessions(
    sessions,
    lastSyncAt: lastSyncAt,
    overlap: overlap,
    prioritizeSessionId: prioritizeSessionId,
    syncedUnstampedIds: syncedUnstampedIds,
  );
  final openEmpty = openEmptySessionId;
  if (openEmpty != null &&
      openEmpty.isNotEmpty &&
      !dirty.any((item) => item.sessionId == openEmpty)) {
    dirty.insert(0, PeerRemoteSession(sessionId: openEmpty));
  }
  dirty.addAll(sessionsMissingLocalTranscript(
    sessions,
    alreadyDirty: dirty.map((item) => item.sessionId).toSet(),
    syncedUnstampedIds: syncedUnstampedIds,
    emptyLocalSessionIds: emptyLocalSessionIds,
  ));
  for (final session in sessions) {
    if (!sessionNeedsSyncForMessageCount(session, cursorTotals)) continue;
    if (dirty.any((item) => item.sessionId == session.sessionId)) continue;
    dirty.add(session);
  }
  final prioritize = prioritizeSessionId;
  if (prioritize != null && prioritize.isNotEmpty) {
    final index = dirty.indexWhere((item) => item.sessionId == prioritize);
    if (index > 0) {
      dirty.insert(0, dirty.removeAt(index));
    }
  }
  return dirty;
}

String peerHistoryMessageId(PeerHistoryMessage m, String channelId, int index) {
  if (m.messageId != null && m.messageId!.isNotEmpty) {
    return 'peerhist_${m.messageId}';
  }
  return 'peerhist_${channelId}_$index';
}

/// Hub `reply_to` is the remote message id. Synced rows are stored as
/// `peerhist_<id>`, so the local reply link has to use that same id.
String? peerHistoryReplyToId(String? replyTo) {
  final raw = replyTo?.trim() ?? '';
  if (raw.isEmpty) return null;
  if (raw.startsWith('peerhist_')) return raw;
  return 'peerhist_$raw';
}

/// 主机回放的引用是裸 id，本机存哪一形态要看这条通道自己用哪一形态：agent
/// 会话（`psess_*`）的行是 `peerhist_*`，惜宝单聊与群聊的行是裸 id。一律套前缀
/// 会让惜宝那边的引用指向一条本机根本不存在的行。
///
/// [hostWrapsIds] 直接取这条 `message.created` 自己的 id 形态 —— 同一个通道里
/// 两者必然一致，不用再查一次库。
String? replyToIdInLocalForm(String? replyTo, {required bool hostWrapsIds}) {
  final raw = replyTo?.trim() ?? '';
  if (raw.isEmpty) return null;
  return hostWrapsIds ? peerHistoryReplyToId(raw) : bareMessageId(raw);
}

/// `progress_content` stored in a local message row's metadata JSON ('' if none).
String _rowProgressContent(Map<String, dynamic> row) {
  final raw = row['metadata'] as String?;
  if (raw == null || raw.isEmpty) return '';
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map && decoded['progress_content'] is String) {
      return decoded['progress_content'] as String;
    }
  } catch (_) {
    // Treat undecodable metadata as "no progress".
  }
  return '';
}

String _rowClientDeviceKey(Map<String, dynamic> row) {
  final raw = row['metadata'];
  Map? decoded;
  if (raw is Map) {
    decoded = raw;
  } else if (raw is String && raw.isNotEmpty) {
    try {
      final parsed = jsonDecode(raw);
      if (parsed is Map) decoded = parsed;
    } catch (_) {}
  }
  if (decoded == null) return '';
  final name =
      (decoded[ClientDeviceInfo.deviceNameMetaKey] as String?)?.trim() ?? '';
  final form =
      (decoded[ClientDeviceInfo.deviceFormMetaKey] as String?)?.trim() ?? '';
  return '$form|$name';
}

String _messageClientDeviceKey(PeerHistoryMessage m) {
  final meta = m.metadata;
  if (meta == null) return '';
  final name =
      (meta[ClientDeviceInfo.deviceNameMetaKey] as String?)?.trim() ?? '';
  final form =
      (meta[ClientDeviceInfo.deviceFormMetaKey] as String?)?.trim() ?? '';
  return '$form|$name';
}

/// Metadata to persist for a synced history message: the reconstructed
/// progress section (thinking/tools/plan) in the same shape the live stream
/// produces, so the bubble renders the identical collapsible block.
/// Returns null when the message carries no progress.
Map<String, dynamic>? peerHistoryMessageMetadata(PeerHistoryMessage m) {
  final meta = <String, dynamic>{};
  final protocol = m.metadata;
  if (protocol != null) {
    if (protocol['ui_hidden'] == true) {
      meta[ChatHistoryContent.uiHiddenMetaKey] = true;
    }
    if (protocol['history_exclude'] == true) {
      meta[ChatHistoryContent.historyExcludeMetaKey] = true;
    }
    final kind = protocol['kind'];
    if (kind is String && kind.isNotEmpty) {
      meta['kind'] = kind;
    }
    final quote = protocol['reply_quote'];
    if (quote is String && quote.isNotEmpty) {
      meta['reply_quote'] = quote;
    }
    // 主机签发的附件引用必须跟着历史回放落库，否则换台设备翻历史时
    // 只剩一行文字，图片永远不显示。
    final attachments = hostAttachmentRefs(protocol['attachments']);
    if (attachments.isNotEmpty) {
      meta['attachments'] = attachments;
    }
    for (final key in const [
      ClientDeviceInfo.deviceIdMetaKey,
      ClientDeviceInfo.deviceNameMetaKey,
      ClientDeviceInfo.deviceFormMetaKey,
    ]) {
      final val = protocol[key];
      if (val is String && val.trim().isNotEmpty) {
        meta[key] = val.trim();
      }
    }
  }
  final progress = m.progressContent;
  if (progress != null && progress.isNotEmpty) {
    meta['progress_content'] = capProgressContent(progress);
    meta['collapsible'] = true;
    meta['collapsible_title'] = m.progressTitle ?? 'Details';
    meta['auto_collapse'] = m.progressAutoCollapse ?? true;
    if (m.progressSteps != null) meta['progress_steps'] = m.progressSteps;
  }
  return meta.isEmpty ? null : meta;
}

/// 回放或更新没有进度时，留下本机已经记下的折叠区。
///
/// 有新的非空进度则以新的为准。传入的 metadata 没有进度、库里有，就把库里的
/// `progress_content`（以及折叠标题）抄回来，避免后一次写入把工具步骤盖掉。
Map<String, dynamic>? metadataPreservingProgress({
  required Map<String, dynamic>? incoming,
  required String? existingMetadataJson,
}) {
  Map<String, dynamic>? existing;
  final raw = existingMetadataJson;
  if (raw != null && raw.isNotEmpty) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) existing = Map<String, dynamic>.from(decoded);
    } catch (_) {}
  }
  final existingProgress = existing?['progress_content'];
  final hasExisting =
      existingProgress is String && existingProgress.trim().isNotEmpty;
  if (!hasExisting) return incoming;
  final incomingProgress = incoming?['progress_content'];
  if (incomingProgress is String && incomingProgress.trim().isNotEmpty) {
    return incoming;
  }
  final merged = Map<String, dynamic>.from(incoming ?? {});
  // 老数据可能存了几百 KB，重写时顺手裁掉。
  merged['progress_content'] = capProgressContent(existingProgress);
  for (final key in const [
    'collapsible',
    'collapsible_title',
    'auto_collapse',
    'progress_steps',
  ]) {
    if (!merged.containsKey(key) && existing!.containsKey(key)) {
      merged[key] = existing[key];
    }
  }
  return merged;
}

/// Hub transcript 落库：隐藏纯 Scope Card 行；可剥离前缀时写入展示正文。
({String content, Map<String, dynamic>? metadata}) peerHistoryDisplayFields(
  PeerHistoryMessage m, {
  Map<String, dynamic>? baseMetadata,
}) {
  final meta = baseMetadata != null
      ? Map<String, dynamic>.from(baseMetadata)
      : <String, dynamic>{};
  final wire = m.content;
  if (meta[ChatHistoryContent.uiHiddenMetaKey] == true) {
    return (content: wire, metadata: meta);
  }
  if (SessionUtils.isHubInternalPromptArtifact(wire)) {
    meta[ChatHistoryContent.uiHiddenMetaKey] = true;
    meta[ChatHistoryContent.historyExcludeMetaKey] = true;
    return (content: wire, metadata: meta);
  }
  final stripped = SessionUtils.stripHubInternalPromptForBody(wire);
  if (stripped.isNotEmpty && stripped != wire) {
    meta['wire_content'] = wire;
    return (content: stripped, metadata: meta.isEmpty ? null : meta);
  }
  return (content: wire, metadata: meta.isEmpty ? null : meta);
}

/// When re-upserting a synced history row, keep the prior read bit if the
/// turn content is unchanged, or honor `remote.isRead == true` recorded on the
/// host. [ConflictAlgorithm.replace] would otherwise reset `is_read` to 0 and
/// resurrect unread badges for locally-created or cross-device read sessions.
int preservedReadStateForHistorySync({
  required PeerHistoryMessage remote,
  Map<String, dynamic>? existingRow,
}) {
  if (remote.isRead == true) return 1;
  if (existingRow == null) return 0;
  final prevRole =
      (existingRow['sender_type'] as String?) == 'user' ? 'user' : 'agent';
  if (prevRole != remote.role) return 0;
  final stored = existingRow['content'] as String? ?? '';
  if (stored != remote.content &&
      _rowWireContent(existingRow) != remote.content) {
    return 0;
  }
  return existingRow['is_read'] as int? ?? 0;
}

/// `wire_content` kept beside a synced row, or null when absent.
String? _rowWireContent(Map<String, dynamic> row) {
  final raw = row['metadata'];
  Map<String, dynamic>? meta;
  if (raw is Map) {
    meta = Map<String, dynamic>.from(raw);
  } else if (raw is String && raw.isNotEmpty) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) meta = Map<String, dynamic>.from(decoded);
    } catch (_) {}
  }
  final wire = meta?['wire_content'];
  return wire is String && wire.isNotEmpty ? wire : null;
}

/// 模型参数，例如 Cursor 的 Fast。字段名对应 Hub 的 `options[]`。
class PeerModelOption {
  final String id;
  final String displayName;
  final String description;
  final List<String> values;
  final List<String> labels;
  final String defaultValue;

  const PeerModelOption({
    required this.id,
    required this.displayName,
    this.description = '',
    this.values = const [],
    this.labels = const [],
    this.defaultValue = '',
  });

  /// Fast 用胶囊开关，其余参数进二级菜单。
  bool get isSwitch => id == 'fast';

  String labelFor(String value) {
    final index = values.indexOf(value);
    if (index >= 0 && index < labels.length && labels[index].isNotEmpty) {
      return labels[index];
    }
    return formatCursorOptionValue(id, value);
  }

  static PeerModelOption? fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String?)?.trim() ?? '';
    if (id.isEmpty) return null;
    final display = (json['display_name'] as String?)?.trim();
    final values = _stringList(json['values']);
    final labels = _stringList(json['labels']);
    final fallback = json['default'];
    return PeerModelOption(
      id: id,
      displayName: (display != null && display.isNotEmpty) ? display : id,
      description: (json['description'] as String?) ?? '',
      values: values,
      labels: labels,
      defaultValue: fallback is String ? fallback : '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'display_name': displayName,
        'description': description,
        'values': values,
        if (labels.isNotEmpty) 'labels': labels,
        'default': defaultValue,
      };
}

List<String> _stringList(Object? raw) {
  if (raw is! List) return const [];
  final values = <String>[];
  for (final item in raw) {
    if (item is String && item.isNotEmpty) values.add(item);
  }
  return values;
}

/// Hub 没给展示文案时，把 `500k` / `high` 显示成 Cursor 菜单里的样子。
String formatCursorOptionValue(String id, String value) {
  switch (id) {
    case 'context':
      if (value.endsWith('k') || value.endsWith('m')) {
        return '${value.substring(0, value.length - 1)}${value[value.length - 1].toUpperCase()}';
      }
      return value;
    case 'reasoning_effort':
      switch (value) {
        case 'low':
          return 'Low';
        case 'medium':
        case 'med':
          return 'Medium';
        case 'high':
          return 'High';
        case 'xhigh':
        case 'extra-high':
        case 'extra_high':
          return 'Extra High';
        case 'max':
          return 'Max';
        default:
          if (value.isEmpty) return value;
          return '${value[0].toUpperCase()}${value.substring(1)}';
      }
    default:
      return value;
  }
}

/// One upstream model option from `agent_models_resp`.
class PeerAgentModel {
  final String value;
  final String displayName;
  final String description;
  final String baseUrl;

  /// 主机是否已保存密钥。旧 Hub 不带这个字段时为 null，明文永远不在这里。
  final bool? hasApiKey;
  final List<PeerModelOption> options;

  PeerAgentModel({
    required this.value,
    required this.displayName,
    this.description = '',
    this.baseUrl = '',
    this.hasApiKey,
    this.options = const [],
  });

  PeerModelOption? optionById(String id) {
    for (final option in options) {
      if (option.id == id) return option;
    }
    return null;
  }

  static PeerAgentModel? fromJson(Map<String, dynamic> json) {
    final value = json['value'] as String?;
    if (value == null || value.isEmpty) return null;
    final display = (json['display_name'] as String?)?.trim();
    final rawOptions = json['options'];
    final options = <PeerModelOption>[];
    if (rawOptions is List) {
      for (final item in rawOptions) {
        if (item is! Map) continue;
        final parsed =
            PeerModelOption.fromJson(Map<String, dynamic>.from(item));
        if (parsed != null) options.add(parsed);
      }
    }
    return PeerAgentModel(
      value: value,
      displayName: (display != null && display.isNotEmpty) ? display : value,
      description: (json['description'] as String?) ?? '',
      baseUrl: (json['base_url'] as String?) ?? '',
      hasApiKey:
          json.containsKey('has_api_key') ? json['has_api_key'] == true : null,
      options: options,
    );
  }

  Map<String, dynamic> toJson() => {
        'value': value,
        'display_name': displayName,
        'description': description,
        if (baseUrl.isNotEmpty) 'base_url': baseUrl,
        if (hasApiKey != null) 'has_api_key': hasApiKey,
        if (options.isNotEmpty)
          'options': [for (final option in options) option.toJson()],
      };
}

/// Upstream model list + current selection (`agent_models_resp`).
///
/// [switchable] 缺省为 true，兼容不发这个字段的旧 Hub。false 表示模型在
/// 对端电脑上配置，App 只能展示当前值。
///
/// [optionValues] 是 Agent 级覆盖（如 `fast: false`）。缺省为空，兼容旧缓存。
class PeerModelsList {
  final List<PeerAgentModel> models;
  final String? current;
  final bool switchable;
  final Map<String, String> optionValues;

  /// 惜宝模型列表来源：`'engine'`（本机 ACP 引擎模型）或 `'api'`（直连 API 储物袋目录）；
  /// 普通第三方 Agent 或旧主机不带此字段，为 null。
  final String? backendKind;

  /// 当 [backendKind] 为 `'engine'` 时的本机引擎 id。
  final String? engineId;

  const PeerModelsList({
    required this.models,
    this.current,
    this.switchable = true,
    this.optionValues = const {},
    this.backendKind,
    this.engineId,
  });

  bool get isEngineBackend => backendKind == 'engine';

  /// 当前模型该参数的生效值：覆盖值优先，否则用模型默认值。
  /// 当前模型不支持这个参数时返回 null。
  String? effectiveOption(String optionId) {
    final currentId = current;
    if (currentId == null || currentId.isEmpty) return null;
    PeerAgentModel? model;
    for (final item in models) {
      if (item.value == currentId) {
        model = item;
        break;
      }
    }
    final option = model?.optionById(optionId);
    if (option == null) return null;
    final override = optionValues[optionId];
    if (override != null &&
        override.isNotEmpty &&
        (option.values.isEmpty || option.values.contains(override))) {
      return override;
    }
    if (option.defaultValue.isEmpty) return null;
    return option.defaultValue;
  }

  /// 生效值的展示文案。当前模型没有这个参数时返回 null。
  String? effectiveOptionLabel(String optionId) {
    final value = effectiveOption(optionId);
    if (value == null) return null;
    final currentId = current;
    if (currentId == null) return value;
    for (final item in models) {
      if (item.value != currentId) continue;
      return item.optionById(optionId)?.labelFor(value) ?? value;
    }
    return value;
  }

  factory PeerModelsList.fromJson(Map<String, dynamic> data) {
    final raw = (data['models'] as List?) ?? const [];
    final models = raw
        .whereType<Map>()
        .map((item) => PeerAgentModel.fromJson(Map<String, dynamic>.from(item)))
        .whereType<PeerAgentModel>()
        .toList();
    final current = data['current'];
    final rawBackendKind = data['backend_kind'];
    final backendKind = rawBackendKind is String && rawBackendKind.trim().isNotEmpty
        ? rawBackendKind.trim()
        : null;
    final rawEngineId = data['engine_id'];
    final engineId = rawEngineId is String && rawEngineId.trim().isNotEmpty
        ? rawEngineId.trim()
        : null;
    return PeerModelsList(
      models: models,
      current: current is String ? current : null,
      switchable: data['switchable'] != false,
      optionValues: _optionValuesOf(data['option_values']),
      backendKind: backendKind,
      engineId: engineId,
    );
  }

  Map<String, dynamic> toJson() => {
        'models': [for (final model in models) model.toJson()],
        'current': current,
        'switchable': switchable,
        'option_values': optionValues,
        if (backendKind != null) 'backend_kind': backendKind,
        if (engineId != null) 'engine_id': engineId,
      };
}

Map<String, String> _optionValuesOf(Object? raw) {
  if (raw is! Map) return const {};
  final values = <String, String>{};
  for (final entry in raw.entries) {
    final key = entry.key;
    final value = entry.value;
    if (key is! String || key.isEmpty || value is! String || value.isEmpty) {
      continue;
    }
    values[key] = value;
  }
  return values;
}

/// One upstream session-mode option from `agent_modes_resp`.
class PeerAgentMode {
  final String value;
  final String displayName;
  final String description;

  PeerAgentMode({
    required this.value,
    required this.displayName,
    this.description = '',
  });

  static PeerAgentMode? fromJson(Map<String, dynamic> json) {
    final rawValue = json['value'] ?? json['id'];
    final value = rawValue is String ? rawValue.trim() : '';
    if (value.isEmpty) return null;
    final display = (json['display_name'] as String?)?.trim();
    final name = (json['name'] as String?)?.trim();
    return PeerAgentMode(
      value: value,
      displayName: (display != null && display.isNotEmpty)
          ? display
          : (name != null && name.isNotEmpty)
              ? name
              : value,
      description: (json['description'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'value': value,
        'display_name': displayName,
        'description': description,
      };
}

/// Upstream session-mode list + current selection (`agent_modes_resp`).
class PeerModesList {
  final List<PeerAgentMode> modes;
  final String? current;

  const PeerModesList({required this.modes, this.current});
}

/// Soul text + edit permission from `agent_soul_resp`.
class PeerSoulInfo {
  final String soul;
  final bool editable;

  /// 非空表示宿主明确拒绝 / 出错（与超时、未发出区分）。
  final String? error;

  const PeerSoulInfo({
    required this.soul,
    required this.editable,
    this.error,
  });

  bool get isOk => error == null;

  factory PeerSoulInfo.ok({required String soul, required bool editable}) =>
      PeerSoulInfo(soul: soul, editable: editable);

  factory PeerSoulInfo.fail(String error) =>
      PeerSoulInfo(soul: '', editable: false, error: error);
}

/// Resume (bio) text + edit permission from `agent_resume_get_resp`.
class PeerResumeInfo {
  final String resume;
  final bool editable;

  /// 非空表示宿主明确拒绝 / 出错（与超时、未发出区分）。
  final String? error;

  const PeerResumeInfo({
    required this.resume,
    required this.editable,
    this.error,
  });

  bool get isOk => error == null;

  factory PeerResumeInfo.ok({required String resume, required bool editable}) =>
      PeerResumeInfo(resume: resume, editable: editable);

  factory PeerResumeInfo.fail(String error) =>
      PeerResumeInfo(resume: '', editable: false, error: error);
}

/// Result of `agent_resume_set_resp` / `agent_resume_rebuild_resp`.
class PeerResumeResult {
  final bool ok;

  /// rebuild 成功时宿主返回的新简历文本。
  final String? resume;
  final String? error;

  const PeerResumeResult({required this.ok, this.resume, this.error});
}

/// Structured memory relay result from `agent_memory_resp`.
class PeerMemoryResult {
  final bool ok;
  final bool editable;
  final List<AgentMemoryEntry> memories;
  final int? memoryId;
  final String? error;

  const PeerMemoryResult({
    required this.ok,
    this.editable = false,
    this.memories = const [],
    this.memoryId,
    this.error,
  });
}

/// One hub instance as returned by `agent_manage_resp`.
class PeerAgentManageEntry {
  final String id;
  final String name;
  final String engine;
  final String cwd;
  final bool running;
  final bool enabled;
  final bool manageable;

  const PeerAgentManageEntry({
    required this.id,
    required this.name,
    this.engine = '',
    this.cwd = '',
    required this.running,
    required this.enabled,
    required this.manageable,
  });

  factory PeerAgentManageEntry.fromJson(Map<String, dynamic> json) {
    return PeerAgentManageEntry(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      engine: json['engine'] as String? ?? '',
      cwd: json['cwd'] as String? ?? '',
      running: json['running'] == true,
      enabled: json['enabled'] != false,
      manageable: json['manageable'] == true,
    );
  }
}

/// 引擎自己的一种会话模式。
class PeerSessionMode {
  final String value;
  final String displayName;
  final String description;

  const PeerSessionMode({
    required this.value,
    required this.displayName,
    this.description = '',
  });

  factory PeerSessionMode.fromJson(Map<String, dynamic> json) {
    final value = (json['value'] as String?)?.trim() ?? '';
    final name = (json['display_name'] as String?)?.trim() ?? '';
    return PeerSessionMode(
      value: value,
      displayName: name.isEmpty ? value : name,
      description: (json['description'] as String?)?.trim() ?? '',
    );
  }
}

/// 某个实例上的一段会话。运行中、空闲、排队可以同时存在。
class PeerEngineSession {
  final String sessionKey;

  /// 有回合正在引擎里跑。
  final bool running;

  /// 子进程还留着，下一轮可以直接复用。
  final bool idle;

  /// 这段会话排了多少条还没开始的消息。
  final int queued;

  const PeerEngineSession({
    required this.sessionKey,
    this.running = false,
    this.idle = false,
    this.queued = 0,
  });

  factory PeerEngineSession.fromJson(Map<String, dynamic> json) {
    return PeerEngineSession(
      sessionKey: (json['session_key'] as String?)?.trim() ?? '',
      running: json['running'] == true,
      idle: json['idle'] == true,
      queued: (json['queued'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 一个 Agent 实例的运行时占用，来自 `engine_status_resp.engines[].instances`。
class PeerEngineInstance {
  final String id;
  final String name;
  final String cwd;
  final bool enabled;
  final int connections;
  final int activeConversations;
  final int queued;
  final int queuedSessions;
  final List<PeerEngineSession> sessions;

  const PeerEngineInstance({
    required this.id,
    required this.name,
    this.cwd = '',
    this.enabled = true,
    this.connections = 0,
    this.activeConversations = 0,
    this.queued = 0,
    this.queuedSessions = 0,
    this.sessions = const [],
  });

  factory PeerEngineInstance.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String?)?.trim() ?? '';
    final name = (json['name'] as String?)?.trim() ?? '';
    return PeerEngineInstance(
      id: id,
      name: name.isEmpty ? id : name,
      cwd: (json['cwd'] as String?)?.trim() ?? '',
      enabled: json['enabled'] != false,
      connections: (json['connections'] as num?)?.toInt() ?? 0,
      activeConversations: (json['active_conversations'] as num?)?.toInt() ?? 0,
      queued: (json['queued'] as num?)?.toInt() ?? 0,
      queuedSessions: (json['queued_sessions'] as num?)?.toInt() ?? 0,
      sessions: [
        for (final item in (json['sessions'] as List?) ?? const [])
          if (item is Map)
            PeerEngineSession.fromJson(Map<String, dynamic>.from(item)),
      ].where((session) => session.sessionKey.isNotEmpty).toList(),
    );
  }
}

/// An engine the host could launch, from `agent_manage_resp.engines`.
class PeerEngineEntry {
  final String id;
  final String name;
  final String command;

  /// Whether the engine's command is on the host's PATH.
  final bool available;

  /// 命令不在主机上时，主机给出的原因。可用时为空。
  final String unavailableReason;

  /// 分级就绪态：`ready` | `installed` | `on_demand` | `needs_login` | `needs_runtime` | `not_installed`。
  /// `installed` 表示命令在但主机没有该引擎的凭证探测，登录态未验证（不是「需登录」）；
  /// `on_demand` 表示包还没落地、首次使用时由 npx 拉取（通用目录可选，不进惜宝大脑候选）。
  final String readiness;

  /// 未就绪（含待登录）时的可读原因。
  final String readinessReason;

  /// 是否支持作为惜宝（She）的本机推理大脑。
  final bool sheCapable;

  /// 惜宝自动挑选本机大脑时的优先级（数字越小越优先）。
  final int? shePriority;

  final List<PeerSessionMode> sessionModes;
  final String? defaultSessionMode;

  /// 主机下发的 SVG，标准 base64。
  final String avatarData;
  final String avatarExt;

  /// 安装和登录说明。没有文档时为空。
  final String docsUrl;

  /// 主机上实际拉起的命令。
  final String acpCommand;

  /// 这台主机上登记了多少个使用该引擎的实例。
  final int instanceCount;

  /// 活跃的引擎子进程连接数。
  final int connections;

  /// 正在引擎里跑的对话数。
  final int activeConversations;

  /// 这个引擎所有实例上排队等待的消息条数。
  final int queued;

  /// 有排队的会话数。
  final int queuedSessions;

  /// 使用该引擎的实例，带每段会话的运行与排队情况。
  final List<PeerEngineInstance> instances;

  const PeerEngineEntry({
    required this.id,
    required this.name,
    this.command = '',
    required this.available,
    this.unavailableReason = '',
    this.readiness = '',
    this.readinessReason = '',
    this.sheCapable = false,
    this.shePriority,
    this.sessionModes = const [],
    this.defaultSessionMode,
    this.avatarData = '',
    this.avatarExt = '',
    this.docsUrl = '',
    this.acpCommand = '',
    this.instanceCount = 0,
    this.connections = 0,
    this.activeConversations = 0,
    this.queued = 0,
    this.queuedSessions = 0,
    this.instances = const [],
  });

  factory PeerEngineEntry.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String? ?? '';
    final name = json['name'] as String?;
    final modes = <PeerSessionMode>[
      for (final item in (json['session_modes'] as List?) ?? const [])
        if (item is Map)
          PeerSessionMode.fromJson(Map<String, dynamic>.from(item)),
    ].where((mode) => mode.value.isNotEmpty).toList();
    final fallback = json['default_session_mode'] as String?;
    final available = json['available'] == true;
    final rawReadiness = (json['readiness'] as String?)?.trim() ?? '';
    final readiness = rawReadiness.isNotEmpty
        ? rawReadiness
        : (available ? 'ready' : 'not_installed');
    return PeerEngineEntry(
      id: id,
      name: name == null || name.isEmpty ? id : name,
      command: json['command'] as String? ?? '',
      available: available,
      unavailableReason: (json['unavailable_reason'] as String?)?.trim() ?? '',
      readiness: readiness,
      readinessReason: (json['readiness_reason'] as String?)?.trim() ?? '',
      sheCapable: json['she_capable'] == true,
      shePriority: (json['she_priority'] as num?)?.toInt(),
      sessionModes: modes,
      defaultSessionMode:
          fallback == null || fallback.trim().isEmpty ? null : fallback.trim(),
      avatarData: (json['avatar_data'] as String?)?.trim() ?? '',
      avatarExt: (json['avatar_ext'] as String?)?.trim() ?? '',
      docsUrl: (json['docs_url'] as String?)?.trim() ?? '',
      acpCommand: (json['acp_command'] as String?)?.trim() ?? '',
      instanceCount: (json['instance_count'] as num?)?.toInt() ?? 0,
      connections: (json['connections'] as num?)?.toInt() ?? 0,
      activeConversations: (json['active_conversations'] as num?)?.toInt() ?? 0,
      queued: (json['queued'] as num?)?.toInt() ?? 0,
      queuedSessions: (json['queued_sessions'] as num?)?.toInt() ?? 0,
      instances: [
        for (final item in (json['instances'] as List?) ?? const [])
          if (item is Map)
            PeerEngineInstance.fromJson(Map<String, dynamic>.from(item)),
      ].where((instance) => instance.id.isNotEmpty).toList(),
    );
  }
}

/// 可充当惜宝推理大脑的本机引擎候选条目（来自 `she_backend_*_resp.candidates`）。
class SheBackendCandidate {
  final String id;
  final String name;
  final bool available;
  final String readiness;
  final String readinessReason;
  final int priority;

  const SheBackendCandidate({
    required this.id,
    required this.name,
    required this.available,
    required this.readiness,
    this.readinessReason = '',
    this.priority = 99,
  });

  bool get isReady => readiness == 'ready';
  /// 已安装但没有本地凭证探测，可手动选用，不进 Auto 自动挑选。
  bool get isInstalled => readiness == 'installed';
  bool get needsLogin => readiness == 'needs_login';
  bool get needsRuntime => readiness == 'needs_runtime';

  factory SheBackendCandidate.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String?)?.trim() ?? '';
    final name = (json['name'] as String?)?.trim() ?? '';
    final available = json['available'] == true;
    final rawReadiness = (json['readiness'] as String?)?.trim() ?? '';
    return SheBackendCandidate(
      id: id,
      name: name.isEmpty ? id : name,
      available: available,
      readiness: rawReadiness.isNotEmpty
          ? rawReadiness
          : (available ? 'ready' : 'not_installed'),
      readinessReason: (json['readiness_reason'] as String?)?.trim() ?? '',
      priority: (json['she_priority'] as num?)?.toInt() ?? 99,
    );
  }
}

/// 主机惜宝大脑配置与生效状态（`she_backend_get_resp` / `she_backend_set_resp`）。
class SheBackendState {
  /// `'auto' | 'api' | 'engine'`
  final String mode;
  final String? engineId;
  final String? engineModel;

  /// 主机当前生效后端：`kind: 'api' | 'engine' | 'unconfigured'`。
  final Map<String, dynamic> effective;
  final List<SheBackendCandidate> candidates;

  const SheBackendState({
    required this.mode,
    this.engineId,
    this.engineModel,
    this.effective = const {},
    this.candidates = const [],
  });

  String get effectiveKind => (effective['kind'] as String?) ?? 'unconfigured';
  bool get isEffectiveReady =>
      effectiveKind == 'api' || effectiveKind == 'engine';
  bool get isEffectiveEngine => effectiveKind == 'engine';
  String? get effectiveEngineId =>
      (effective['engine_id'] as String?)?.trim().isNotEmpty == true
          ? (effective['engine_id'] as String).trim()
          : null;
  bool get isAutoSelectedEngine =>
      isEffectiveEngine && effective['auto_selected'] == true;

  /// 是否有本机引擎已装但待登录（可用于给首日用户温和提示）。
  SheBackendCandidate? get firstNeedsLoginCandidate {
    for (final c in candidates) {
      if (c.needsLogin) return c;
    }
    return null;
  }

  factory SheBackendState.fromJson(Map<String, dynamic> json) {
    final rawEff = json['effective'];
    final effective =
        rawEff is Map ? Map<String, dynamic>.from(rawEff) : <String, dynamic>{};
    final candidates = <SheBackendCandidate>[
      for (final item in (json['candidates'] as List?) ?? const [])
        if (item is Map)
          SheBackendCandidate.fromJson(Map<String, dynamic>.from(item)),
    ].where((c) => c.id.isNotEmpty).toList();
    final engineId = (json['engine_id'] as String?)?.trim();
    final engineModel = (json['engine_model'] as String?)?.trim();
    return SheBackendState(
      mode: (json['mode'] as String?)?.trim().isNotEmpty == true
          ? (json['mode'] as String).trim()
          : 'auto',
      engineId: engineId != null && engineId.isNotEmpty ? engineId : null,
      engineModel:
          engineModel != null && engineModel.isNotEmpty ? engineModel : null,
      effective: effective,
      candidates: candidates,
    );
  }
}

class PeerAgentManageResult {
  final bool ok;
  final String? error;
  final List<PeerAgentManageEntry> agents;
  final List<PeerEngineEntry> engines;
  final bool unsupported;

  /// Host-side id of the agent made by `create`.
  final String? createdAgentId;

  /// Live probe of hub-local `GET /api/v1/health` (agent_manage list).
  final bool? hubStoreOk;

  /// Device id from hub store health when [hubStoreOk] is true.
  final String? hubStoreDevice;

  /// 机器可读的错误码，比如工作节点离线时的 `node_offline`。
  final String? code;

  const PeerAgentManageResult({
    required this.ok,
    this.error,
    this.agents = const [],
    this.engines = const [],
    this.unsupported = false,
    this.createdAgentId,
    this.hubStoreOk,
    this.hubStoreDevice,
    this.code,
  });

  bool get nodeOffline => code == 'node_offline';
}

/// Hub host directory listing from `fs_browse_resp`.
class PeerFsBrowseResult {
  final bool ok;
  final String? error;
  final String path;
  final String? parent;
  final List<({String name, String path})> entries;
  final bool unsupported;
  final String? code;

  const PeerFsBrowseResult({
    required this.ok,
    this.error,
    this.path = '',
    this.parent,
    this.entries = const [],
    this.unsupported = false,
    this.code,
  });

  bool get nodeOffline => code == 'node_offline';
}

/// `engine_status_resp.summary` 的汇总额。旧主机不带这个字段时由引擎列表兜底。
class PeerEngineStatusSummary {
  final int engines;
  final int availableEngines;
  final int instances;
  final int enabledInstances;
  final int connections;
  final int activeConversations;
  final int queued;
  final int queuedSessions;

  const PeerEngineStatusSummary({
    this.engines = 0,
    this.availableEngines = 0,
    this.instances = 0,
    this.enabledInstances = 0,
    this.connections = 0,
    this.activeConversations = 0,
    this.queued = 0,
    this.queuedSessions = 0,
  });

  factory PeerEngineStatusSummary.fromJson(
    Map<String, dynamic> data,
    List<PeerEngineEntry> engines,
  ) {
    final raw = data['summary'];
    final map =
        raw is Map ? Map<String, dynamic>.from(raw) : const <String, dynamic>{};
    int fallback(String key, int value) => (map[key] as num?)?.toInt() ?? value;
    final instanceCount =
        engines.fold<int>(0, (total, engine) => total + engine.instanceCount);
    return PeerEngineStatusSummary(
      engines: fallback('engines', engines.length),
      availableEngines: fallback(
        'available_engines',
        engines.where((engine) => engine.available).length,
      ),
      instances: fallback('instances', instanceCount),
      enabledInstances: fallback('enabled_instances', instanceCount),
      connections: fallback(
        'connections',
        engines.fold<int>(0, (total, engine) => total + engine.connections),
      ),
      activeConversations: fallback(
        'active_conversations',
        engines.fold<int>(
          0,
          (total, engine) => total + engine.activeConversations,
        ),
      ),
      queued: fallback(
        'queued',
        engines.fold<int>(0, (total, engine) => total + engine.queued),
      ),
      queuedSessions: fallback(
        'queued_sessions',
        engines.fold<int>(0, (total, engine) => total + engine.queuedSessions),
      ),
    );
  }
}

/// `engine_status_resp` 的解析结果。
class PeerEngineStatusResult {
  final bool ok;
  final String? error;
  final bool unsupported;
  final String? code;
  final List<PeerEngineEntry> engines;
  final PeerEngineStatusSummary summary;

  /// 主机扫描 PATH 的时间（毫秒），0 表示没有。
  final int scannedAt;

  const PeerEngineStatusResult({
    required this.ok,
    this.error,
    this.unsupported = false,
    this.code,
    this.engines = const [],
    this.summary = const PeerEngineStatusSummary(),
    this.scannedAt = 0,
  });

  bool get nodeOffline => code == 'node_offline';
}

/// `engine_control_resp` 的解析结果。
class PeerEngineControlResult {
  final bool ok;
  final String? error;
  final String? code;
  final bool unsupported;

  /// 杀掉的引擎子进程数。
  final int killed;

  /// 一并清掉的排队消息条数。
  final int dropped;

  const PeerEngineControlResult({
    required this.ok,
    this.error,
    this.code,
    this.unsupported = false,
    this.killed = 0,
    this.dropped = 0,
  });
}

/// Result of [PeerAgentClientService.syncAgentIncremental].
class PeerAgentIncrementalSyncResult {
  /// Channels linked/repaired by [PeerAgentClientService.syncSessions].
  final int sessionsLinked;

  /// Remote sessions whose history was attempted this round.
  final int dirtySessionCount;

  /// Sessions where [PeerAgentClientService.syncHistory] wrote at least one row.
  final int historySessionsWritten;

  /// Total messages upserted across all dirty sessions.
  final int totalMessagesWritten;

  /// Messages written into the prioritized (currently open) channel.
  final int currentChannelMessagesWritten;

  /// Whether the agent-level watermark was advanced.
  final bool watermarkAdvanced;

  const PeerAgentIncrementalSyncResult({
    this.sessionsLinked = 0,
    this.dirtySessionCount = 0,
    this.historySessionsWritten = 0,
    this.totalMessagesWritten = 0,
    this.currentChannelMessagesWritten = 0,
    this.watermarkAdvanced = false,
  });
}

/// Why a turn resume request is in flight — stall probes must not fail the
/// turn when the hub is slow to answer.
enum _ResumePurpose { none, suspend, stallProbe, deliveryProbe }

class _PendingRequest {
  final String peerId;
  final String remoteAgentId;
  final String localAgentId;
  final String channelId;
  final String sessionId;
  final String userMessageId;
  final String userId;
  final String userName;
  final String agentName;
  final int startedAtMs;

  /// 用户原始提问（未经 slash 指令展开）。本地判死后开恢复票据时要留一份，
  /// 万一最终补不回来，能把原文交回输入框而不是凭空丢掉。
  /// 是否允许把断连续传失败转成恢复票据。仅用户手动的纯文本 DM 为 true；
  /// 服务侧派发与带附件的消息保留原有失败闭环。
  final bool allowRecovery;

  /// hydrate 出来的在途回合会按 DB 记录回填，所以不是 final。
  String promptContent;
  void Function(String chunk)? onChunk;
  void Function(Map<String, dynamic>)? onMetadata;
  void Function(Map<String, dynamic>)? onActionConfirmation;
  void Function(Map<String, dynamic>)? onForm;
  final Completer<PeerChatResult> completer = Completer<PeerChatResult>();

  /// In-flight tool approvals not yet submitted by the user.
  int openApprovals = 0;

  /// Last moment this turn had agent output or entered a non-idle state (turn
  /// start, each chunk/metadata, when the last open approval was submitted, or
  /// after a successful turn resume). The chat watchdog measures idle from
  /// here so streaming output and time spent reading an approval card never
  /// count against the 300s turn budget.
  DateTime idleSince = DateTime.now();

  /// agent_done payload held until [openApprovals] reaches zero.
  Map<String, dynamic>? bufferedDone;

  /// 主机 idle 收口时合成的 bufferedDone：若终态 reason 是明确失败，答卡
  /// 归零后必须走 `_onError` 而不是把合成 done 当成成功。
  String? bufferedDoneFailureReason;

  /// 已接收 chunk 内容的累计长度（UTF-16 码元，与 hub 的 accumulated 对齐）。
  /// resume_req 的 known_content_length 即取此值。
  int receivedLength = 0;

  /// Answer text (progress stripped) for UI seed after a process restart.
  String answerContent = '';

  /// SQLite id of the streaming-flush partial row backing this turn. Bridged
  /// in via [PeerAgentClientService.noteInflightPartialMessageId] so the
  /// persisted record lets a post-process-kill restore delete/reuse that exact
  /// row instead of leaving a stale half-reply next to the final message.
  String? partialMessageId;

  /// 非 null 表示该 turn 因 peer 断连而挂起，等待重连续传。
  DateTime? suspendedSince;

  /// 是否已发出 resume_req 且尚未收到应答（防止重复发送）。
  bool resumeInFlight = false;

  /// resume_req 的用途：断连续传 vs 停滞探测（后者失败不判死 turn）。
  _ResumePurpose resumePurpose = _ResumePurpose.none;

  /// 上次向 Hub 发 stall-probe resume_req 的时刻（节流重复探测）。
  DateTime? lastStallProbeAt;

  /// 重连续传成功后的短周期补拉定时器：主机不会往重连后的新连接续推，
  /// 靠它把后续分片和终态拉回来。
  Timer? catchUpTimer;

  /// 断连续传三帧都没应答后的低频续传定时器。回合不判死，按退避间隔继续
  /// 发 resume_req，直到任一应答到达或 [resumePollDeadline] 到点。
  Timer? resumeSlowPollTimer;

  /// 低频续传的截止时刻：连续这么久既没有 resume 应答、也没有任何主机业务
  /// 帧，才交给恢复票据从 transcript 兜底。收到主机帧会顺延（活回合不能因为
  /// 续传帧恰好全丢就被判死）；任一 resume 应答到达后清空，新一轮断连重新
  /// 计时，避免复用上一轮的过期截止。
  DateTime? resumePollDeadline;

  /// 已发过几次低频续传，用于退避。
  int resumeSlowPollAttempts = 0;

  /// 每发一帧 resume_req 自增一次。应答看门狗只认自己发帧时的序号，
  /// 防止「上一帧的看门狗」在新探针在途时误判续传失败、把已接回的回合
  /// 重新拖进慢轮询（resumeInFlight 会在守候期间被别的探针重新置位）。
  int resumeProbeSeq = 0;

  /// 最近一张审批卡到达的时刻。闸门过期后允许 stall probe。
  DateTime? lastApprovalOpenedAt;

  /// Hub 通知上游 ACP 正在重连 —— idle 计时冻结，避免 P2P 仍连着但
  /// Hub↔Agent 恢复期间误触 30min 超时。
  DateTime? upstreamReconnectingSince;

  /// 最近一次 Hub keepalive（上游仍在 working）。只推迟 idle 超时判失败，
  /// 不参与 settle / stall probe。
  DateTime? lastKeepaliveAt;

  /// 最近一帧工具调用的状态（`pending` / `in_progress` / `completed` /
  /// `failed`）。只用于观测与连接诊断，不再参与任何终态判定。
  String lastToolStatus = '';

  /// 发出 resume_req 时的 receivedLength 基准，用于 delta 去重（drop-prefix）。
  int? resumeBaseLength;

  /// 是否已收到主机针对该 turn 的任何业务帧（chunk / metadata / queued /
  /// 审批卡 / done / error …）。`agent_chat` 可能被半开连接静默吞掉；
  /// 发出后一段时间仍为 false 时要主动向主机确认。
  bool heardFromHost = false;

  /// 主机已把这条消息收进会话队列、还没轮到它。排队期间不会有任何帧，
  /// 看门狗不能按「30 分钟无输出」判失败；回合真正开始出字时清除。
  bool queuedOnHost = false;

  /// 第一次被标成排队时通知 UI，只调用一次。
  void Function()? onQueued;

  /// 发出 `agent_chat` 后等待首个主机帧的确认定时器。
  Timer? deliveryProbeTimer;

  /// 首次发出 `agent_chat` 的原始帧。投递确认失败时原样补发（同一个
  /// request_id，主机侧 `accept_once` 保证不会执行两遍）。
  Map<String, dynamic>? agentChatFrame;

  /// 已经自动补发过几次。只补一次，避免在坏链路上无限重发。
  int agentChatResendCount = 0;

  _PendingRequest({
    required this.peerId,
    required this.remoteAgentId,
    this.localAgentId = '',
    this.channelId = '',
    this.sessionId = '',
    this.userMessageId = '',
    this.userId = '',
    this.userName = '',
    this.agentName = '',
    this.promptContent = '',
    this.allowRecovery = false,
    int? startedAtMs,
    this.onChunk,
    this.onActionConfirmation,
    this.onForm,
    this.onMetadata,
  }) : startedAtMs = startedAtMs ?? DateTime.now().millisecondsSinceEpoch;

  PeerInflightTurnRecord toRecord(String requestId) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return PeerInflightTurnRecord(
      requestId: requestId,
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      localAgentId: localAgentId,
      channelId: channelId,
      sessionId: sessionId,
      userMessageId: userMessageId,
      userId: userId,
      userName: userName,
      agentName: agentName,
      receivedLength: receivedLength,
      accumulatedContent: answerContent,
      promptContent: promptContent,
      allowRecovery: allowRecovery,
      partialMessageId: partialMessageId,
      lastToolStatus: lastToolStatus,
      startedAtMs: startedAtMs,
      updatedAtMs: now,
    );
  }
}

class _PendingFilePush {
  final Completer<void> begin = Completer<void>();

  /// Completes with host `pouch_uri` (may be null on legacy hosts).
  final Completer<String?> end = Completer<String?>();
}

class PeerAgentClientService {
  PeerAgentClientService._() {
    // 登录回包比通道更早到。这时候拉名单，帧还没密封，主机会丢掉，
    // 会话列表和惜宝的模型就一直是空的。等通道真正装上再拉。
    PouchChannel.installed.listen((session) {
      if (!_running && !debugTreatAsRunning) return;
      _greetHostIfConnected(session.hostPeerId);
    });
  }

  static final PeerAgentClientService instance = PeerAgentClientService._();

  final CommandApprovalInbox commandApprovals = CommandApprovalInbox();

  static const _tag = 'PeerAgentClient';

  /// Upper bound for a single peer agent chat request when the agent produces
  /// no output. A peer that stays connected but never answers must not hang a
  /// group orchestration forever. Each streaming chunk/metadata resets the
  /// idle clock; approval waits are uncapped — see [_awaitTurnCompletion].
  static const Duration chatTimeout = Duration(minutes: 30);

  /// 连接仍存活但距上次 agent 输出超过该时长 → 向 Hub 发
  /// `agent_turn_resume_req` 补拉（对齐直连 ACP 的 180s stall watchdog）。
  static const Duration stallProbeInterval = Duration(seconds: 180);

  /// 重连续传成功后的补拉周期。
  ///
  /// 主机那条回合的转发通道还挂在断开前的连接上，重连不会自动续推；
  /// 只靠 180s 停滞探测的话，用户要等到下一轮探测才看见后续正文和终态。
  /// 这里按短周期主动 resume，直到 done / error 或再次断线。
  static const Duration reconnectCatchUpInterval = Duration(seconds: 3);

  /// 断连挂起（等待重连续传）的最长时长。挂起期间 idle 计时冻结（对端本来
  /// 就不可能有帧到达），超过该时长说明重连无望，判 turn 失败。
  /// 比 hub 的审批期限（`SHEPAW_ACP_APPROVAL_SECS`，默认 30 分钟）宽得多：
  /// 手机回来得晚也不要紧，turn 还在跑就不该先放弃、丢掉本可续传的回复。
  static const Duration suspendWaitHardCap = Duration(hours: 25);

  /// resume_req 发出后对端无应答的容忍时长（旧版本 hub 不支持续传时
  /// 不会回复），超时只把断连续传交给恢复票据，避免无限悬挂。
  static const Duration resumeResponseTimeout = Duration(seconds: 10);

  /// 用户发消息时连接不可用（典型：刚切网）主动重连并等待的上限。
  /// connectivity 监听侧有 800ms 去抖 + 最多 3s 探活，再留出握手时间。
  static const Duration _controlReconnectWait = Duration(seconds: 6);

  /// `agent_chat` 发出后，若这段时间内没有收到主机任何帧，就主动发一次
  /// `agent_turn_resume_req` 确认投递。
  ///
  /// 主机收到 `agent_chat` 时同步 claim turn；对刚发出的 turn，resume 返回
  /// `lost` 基本等价于「这一帧没到主机」。比等 120s 连接活性超时后才报
  /// 「任务已丢失」快得多，也能把消息及时交回输入框重试。
  static const Duration deliveryProbeDelay = Duration(milliseconds: 2500);

  /// 单帧丢失/握手竞态导致 resume_req 石沉大海时，在转入低频续传前重发
  /// resume_req 的次数。hub 侧应答是幂等的（drop-prefix 去重 + known 超界
  /// 收敛），重发只会补回丢失的后缀，不会重复投递。旧 hub（不支持续传）会在
  /// 重试耗尽后进入有界低频续传，只有 [resumeSlowPollCap] 到点仍无任何应答
  /// 才开恢复票据。
  ///
  /// 背景：长任务（Claude Code 回合）跨多次重连时，重连瞬间的噪声/半开竞态会
  /// 偶发吞掉恰好那一帧 resume_req；hub 端从未收到 → 永不回复 → 原实现 10s 后
  /// 直接判死整个回合并提示「请重新发送」，即使 hub 与任务都还活着；
  /// 现在保留在途回合继续探测，不写失败消息、不诱导重复发送。
  static const int resumeRetryCount = 2;

  /// 断连续传重试耗尽后，继续低频探测的「无主机帧」时长上限。与恢复票据
  /// 「主机仍在跑」的宽限期 [kPeerRecoveryGiveUpWhenHostActive] 对齐：旧 hub
  /// 不认 resume_req、或主机长期离线时，到点才交给恢复票据。期间只要收到
  /// 任何主机业务帧（流式分片 / 排队回执 / 审批卡）就重新计时，正常出字的
  /// 活回合不会因为续传帧恰好丢了被判死。
  static const Duration resumeSlowPollCap = Duration(minutes: 45);

  /// 恢复票据收到 `streaming`（主机回合还活着）后，下一轮尝试最迟在这之后。
  static const Duration recoveryHostActiveRetry = Duration(seconds: 5);

  /// 低频续传的退避序列：5s → 10s → 20s → 30s（之后保持 30s）。
  static Duration resumeSlowPollDelay(int attempt) {
    const steps = <int>[5, 10, 20, 30];
    return Duration(seconds: steps[attempt.clamp(0, steps.length - 1)]);
  }

  final _log = LoggerService();
  final _uuid = const Uuid();
  final _storage = PeerStorageService();
  final Map<String, Timer> _persistTimers = {};

  StreamSubscription<PeerControlEvent>? _controlSub;
  StreamSubscription<PeerConnectionEvent>? _eventSub;
  StreamSubscription<void>? _peerListSub;
  final Map<String, List<Completer<void>>> _agentListWaiters = {};
  bool _running = false;

  /// False until [resumeHydratedTurns] so a `connected` event during
  /// bootstrap cannot complete a restored turn before ActiveTask handlers
  /// are attached.
  bool _handlersReadyForResume = false;

  /// 进行中的请求（requestId → pending）。
  final Map<String, _PendingRequest> _pending = {};

  /// In-flight peer file pushes (fileId → begin/end completers).
  final Map<String, _PendingFilePush> _pendingFilePushes = {};

  /// Slash-command cache (localAgentId → commands), populated by
  /// agent_commands_resp after agent_list_resp prefetches them.
  final Map<String, List<SlashCommandInfo>> _commandsCache = {};

  /// Outstanding agent_commands_req per remote agent id.
  final Map<String, Completer<List<SlashCommandInfo>>> _pendingCommands = {};

  /// Broadcast streams so the "/" palette can refresh when a prefetch completes
  /// after the chat screen is already open (peer agents have no ACP connection).
  final Map<String, StreamController<List<SlashCommandInfo>>>
      _slashCommandsStreams = {};

  /// Outstanding agent_sessions_req per remote agent id.
  ///
  /// `null` 表示这次没问到（解析失败 / 帧不完整 / 超时），和「主机确认没有
  /// 会话」的空列表必须分开，否则一次坏帧就会把本地会话删光。
  final Map<String, Completer<List<PeerRemoteSession>?>> _pendingSessions = {};

  /// Outstanding agent_client_sessions_sync_set_req per request id.
  final Map<String, Completer<bool>> _pendingClientSyncSet = {};

  /// 空会话登记 / 删除，按 request id 等回包。
  final Map<String, Completer<Map<String, dynamic>>> _pendingHostSessionOpen =
      {};
  final Map<String, Completer<Map<String, dynamic>>> _pendingHostSessionDrop =
      {};
  final Map<String, Completer<Map<String, dynamic>>> _pendingHostSessionDelete =
      {};

  /// 正在登记的空会话。离开这条会话时要等它结束，避免主机上留下没人删的空记录。
  final Map<String, Future<bool>> _hostEmptyOpens = {};

  /// 卡片有效性查询（request_id → 回包）与卡片提交回执（approval_id → ack）。
  /// 回执让 submitForm / submitApproval 不再把「帧写进 socket」当成功。
  final Map<String, Completer<List<CardStatusEntry>>> _cardStatusWaiters = {};
  final Map<String, Completer<Map<String, dynamic>?>> _diagSnapshotWaiters = {};
  // 同一张卡可能被双击 / 快速重试重复提交；按 approval_id 挂一组等待位，
  // 回执到达时一起完成，finally 只摘自己那一个。
  final Map<String, Set<Completer<CardRespAck>>> _cardAckWaiters = {};
  // 双击 / 快速重试时，第二次提交可能在第一个 ack 之后才登记等待位，白等
  // 3 秒后按「老主机」把已失效的卡标成已答。记一笔短期终态回执兜住。
  final Map<String, ({String reason, int atMs})> _terminalCardRejections = {};
  static const int _terminalCardRejectionTtlMs = 30 * 1000;

  /// 这张卡最近被主机判过终态吗（expired / answered_elsewhere / …）。
  String? _recentTerminalRejection(String approvalId) {
    _pruneTerminalRejections();
    final hit = _terminalCardRejections[approvalId];
    if (hit == null) return null;
    return DateTime.now().millisecondsSinceEpoch - hit.atMs <
            _terminalCardRejectionTtlMs
        ? hit.reason
        : null;
  }

  void _pruneTerminalRejections() {
    if (_terminalCardRejections.length <= 64) return;
    final cutoff = DateTime.now().millisecondsSinceEpoch -
        _terminalCardRejectionTtlMs;
    _terminalCardRejections.removeWhere((_, hit) => hit.atMs < cutoff);
  }

  void _noteTerminalRejection(String approvalId, String reason) {
    if (approvalId.isEmpty) return;
    _terminalCardRejections[approvalId] = (
      reason: reason,
      atMs: DateTime.now().millisecondsSinceEpoch,
    );
    _pruneTerminalRejections();
  }

  /// 刚成功登记到主机的会话（channelId → 登记时刻）。
  ///
  /// 登记成功会清掉 fresh 标记，但别的会话名单快照可能是在登记之前取的；
  /// 用旧快照剪枝会把它当「主机没有」删掉。短时间保护一下。
  final Map<String, DateTime> _recentlyOpenedHostSessions = {};
  static const _recentOpenProtection = Duration(minutes: 2);

  Set<String> _recentlyOpenedChannelIds() {
    final now = DateTime.now();
    _recentlyOpenedHostSessions.removeWhere(
      (_, at) => now.difference(at) >= _recentOpenProtection,
    );
    return _recentlyOpenedHostSessions.keys.toSet();
  }

  /// 主机在 agent_sessions_resp 里带回的它自己的时刻（peer id → epoch ms）。
  ///
  /// 历史同步的水位要记在主机的时间轴上：会话要不要重拉是拿主机的
  /// `updatedAt` 比出来的，若水位记的是本机时钟，手机快于主机超过 overlap
  /// 就会把会话判成不脏而整段跳过。
  final Map<String, int> _hostNowMs = {};

  /// Outstanding agent_sessions_digest_req per peer id.
  final Map<String, Completer<Map<String, List<PeerRemoteSession>>?>>
      _pendingSessionsDigest = {};

  /// Outstanding agent_session_history_req per "agentId::sessionId" key.
  /// 同一会话的分页是串行发的，所以按会话去重不会把两页混在一起。
  final Map<String, Completer<PeerHistoryPage>> _pendingHistory = {};

  /// Outstanding agent_models_req per remote agent id.
  final Map<String, Completer<PeerModelsList>> _pendingModels = {};

  /// 本次连接内已经用 agent_commands_resp 刷新过的 agent。预热进内存的旧
  /// 命令不算，否则 ensureCommandsForLocalAgent 会永远跳过网络刷新。
  final Set<String> _commandsFreshThisConnection = {};

  /// remoteAgentId → 刷新这条命令时所属的 peer，断线时按 peer 清新鲜标记。
  final Map<String, String> _commandsFreshPeer = {};

  /// agent_soul_set_req 的待写正文。响应里没有 soul 时用它更新缓存。
  final Map<String, ({String agentId, String soul})> _pendingSoulText = {};

  /// Outstanding agent_models_set_req per "agentId::model" key.
  final Map<String, Completer<({bool ok, String? error})>> _pendingModelSet =
      {};

  /// Outstanding she_model_set_req keyed by request_id.
  final Map<String, Completer<bool>> _pendingSheModel = {};

  /// Outstanding she_backend_get_req / she_backend_set_req keyed by request_id.
  final Map<String, Completer<SheBackendState?>> _pendingSheBackendGet = {};
  final Map<String, Completer<({bool ok, String error, SheBackendState? state})>>
      _pendingSheBackendSet = {};

  /// Outstanding she_catalog_put_req keyed by request_id.
  final Map<String, Completer<bool>> _pendingSheCatalog = {};

  /// Outstanding she_catalog_delete_req keyed by request_id.
  ///
  /// 主机可能拒绝（例如删的是当前主模型），错误文案要带回页面。
  final Map<String, Completer<({bool ok, String error})>>
      _pendingSheCatalogDelete = {};

  /// Outstanding agent_model_option_set_req per "agentId::option" key.
  final Map<String, Completer<({bool ok, String? error})>>
      _pendingModelOptionSet = {};

  /// Outstanding agent_modes_req per remote agent id.
  final Map<String, Completer<PeerModesList>> _pendingModes = {};

  /// Outstanding agent_modes_set_req per "agentId::mode" key.
  final Map<String, Completer<({bool ok, String? error})>> _pendingModeSet = {};

  /// Outstanding agent_soul_req keyed by request_id.
  final Map<String, Completer<PeerSoulInfo?>> _pendingSoulGet = {};

  /// request_id 索引：agent_id → 最新 request_id（兼容旧宿主只回 agent_id）。
  final Map<String, String> _soulGetRequestByAgent = {};

  /// Outstanding agent_soul_set_req keyed by request_id.
  final Map<String, Completer<bool>> _pendingSoulSet = {};

  /// Outstanding agent_resume_get_req keyed by request_id.
  final Map<String, Completer<PeerResumeInfo?>> _pendingResumeGet = {};

  /// Outstanding agent_resume_set_req / agent_resume_rebuild_req keyed by
  /// request_id.
  final Map<String, Completer<PeerResumeResult>> _pendingResumeSet = {};

  /// Outstanding agent_memory_req keyed by request_id.
  final Map<String, Completer<PeerMemoryResult>> _pendingMemory = {};

  /// Outstanding agent_manage_req keyed by request_id.
  final Map<String, Completer<PeerAgentManageResult>> _pendingManage = {};

  /// Outstanding fs_browse_req keyed by request_id.
  final Map<String, Completer<PeerFsBrowseResult>> _pendingFsBrowse = {};

  /// Outstanding engine_status_req keyed by request_id.
  final Map<String, Completer<PeerEngineStatusResult>> _pendingEngineStatus =
      {};

  /// Outstanding engine_control_req keyed by request_id.
  final Map<String, Completer<PeerEngineControlResult>> _pendingEngineControl =
      {};

  /// 刚在主机或工作节点创建出的远端实例（`$peerId::$remoteId` → 创建时间）。
  ///
  /// 工作节点创建实例时，`agent_manage_resp` 经主机流通道先回到本机，而工作节点
  /// 随后发出的 `worker.agents` 名册帧还在主机队列里处理；中间若夹着一轮旧的
  /// `agent_list_resp`，[_removeStalePeerAgents] 不能把刚先行落库的新实例当成
  /// 「已被删除」清掉。
  final Map<String, DateTime> _recentlyCreatedAgents = {};
  static const Duration _recentlyCreatedAgentTtl = Duration(seconds: 15);

  /// Maps hub approval_id → agent_chat request_id for deferred completion.
  final Map<String, String> _approvalToRequest = {};

  /// Approvals that arrived after agent_done already cleared `_pending`.
  /// Kept briefly so a late UI path can still surface / submit them.
  final Map<String, Map<String, dynamic>> _orphanedApprovals = {};

  /// 挂不上活动 turn 的 AskUserQuestion 表单（approvalId → 原始帧）。
  /// 和 [_orphanedApprovals] 同一个成因：hub 现在会在手机重连后补发卡片，
  /// 但那时的 `_pending` 可能已被 resume 重试耗尽清掉、或 turn 刚从磁盘
  /// 恢复还没重新挂上 onForm —— 两种情况都没有回调可投递。丢掉就等于主机
  /// 一直卡在 elicitation 上等回答，所以先存下来交给打开的聊天页渲染。
  /// 有界：超过 50 条时淘汰最旧。
  final Map<String, Map<String, dynamic>> _orphanedForms = {};

  /// 已成功提交的裁决（approvalId → 裁决内容）。hub 断连重连后会重发卡片；
  /// 若裁决其实已提交成功（只是 resp 没到达 hub），重发的卡片用这里存储的
  /// 裁决自动应答，不再计数、不再弹卡（E24）。
  /// 有界：超过 50 条时淘汰最旧。
  final Map<String, ({String actionId, String? label})> _submittedApprovals =
      {};

  /// 已提交的 AskUserQuestion 表单。重连重发 `agent_form_req` 时用它自动回填。
  final Map<String, Map<String, dynamic>> _submittedForms = {};

  /// H9-4 / H9-9：最近提交过的表单按 `request_id` 反查 approvalId。错误帧
  /// 只带 request_id，提交时 `_approvalToRequest` 已经被摘掉，得留一条短期
  /// 映射才能把「主机没接住」的那张卡退回可答态。有界。
  final Map<String, String> _recentFormAnswersByRequest = {};
  static const _recentFormAnswerCap = 50;

  /// 回合内收到、还没收场的提问 / 审批帧（按 approvalId，附 `_peer_id` /
  /// `_remote_agent_id`）。
  ///
  /// 这些卡只有本回合的 `onForm` / `onActionConfirmation` 回调和消息行两处落脚：
  /// 聊天页离开再回来、切会话再切回，回调属于已销毁的控制器，消息行又可能还没
  /// 落库或被重新加载盖掉 —— 卡没了，主机还在等。留一份帧在这里，聊天页载入完
  /// 历史后按会话补回（见 [pendingOpenFormsFor] / [pendingOpenApprovalsFor]）。
  final Map<String, Map<String, dynamic>> _openFormFrames = {};
  final Map<String, Map<String, dynamic>> _openApprovalFrames = {};

  /// 还没写完的「已提交」落库，按 approvalId。退回可答之前要先等它。
  final Map<String, Future<void>> _formSubmitWrites = {};

  /// 已经交到卡片上的提问（approvalId → 原来那一轮的 requestId）。
  ///
  /// 这一轮已经收束，卡片却还该留着等用户以后点。它不能继续占用
  /// [_approvalToRequest] / [_orphanedApprovals] / [_orphanedForms] 的额度：
  /// 那三张表会被 `agent_done` / `turn_ended` 收掉。作答后由 App 另开一轮，
  /// 不再往旧通道回。有界：超过 50 条时淘汰最旧。
  final Map<String, String> _deferredForms = {};

  /// 断连挂起期间用户本地取消的 turn（requestId → peerId）。
  /// 重连后对这些 requestId 补发 agent_cancel 而非 resume_req。
  /// 有界：超过 100 条时淘汰最旧。
  final Map<String, String> _cancelledWhileSuspended = {};

  /// 因断连而不可恢复地失败的 turn 所属的「peerId::remoteAgentId」。
  /// 这些 turn 的完整结果可能仍留在远端 transcript（hub 的 turn registry
  /// 或上游 agent 的会话历史）—— 重连后通过增量历史同步补回对话。
  /// 有界：超过 50 条时淘汰最旧。
  final Set<String> _reconcileNeeded = <String>{};

  /// 主机补发的终态帧只处理一次：每次重连都会重发同一批，
  /// 不去重会让聊天页反复拉历史。
  final Set<String> _orphanTerminalSeen = <String>{};

  /// 重连后需要做一次历史 reconcile 的「peerId::remoteAgentId」事件。
  /// 聊天页订阅后在 consent 允许时触发增量同步。
  final _reconcileController = StreamController<String>.broadcast();
  Stream<String> get reconcileRequests => _reconcileController.stream;

  // ── 恢复票据：本地判死但远端可能仍有结果的回合 ──────────────────────────

  /// requestId → 恢复票据。落盘在 `peer_turn_recovery`，跨进程重启存活。
  final Map<String, PeerRecoveryTicket> _recoveryTickets = {};

  /// 正在跑一次恢复尝试的 requestId，防止 5s 定时器叠加同一个票据。
  final Set<String> _recoveryInFlight = <String>{};

  /// `_finishRecovery` 期间票据已从 `_recoveryTickets` 摘出，但还没落完盘。
  /// 记下 requestId → channelId，让「停止」能精确找到它，而不是靠一个
  /// 全局代际把无关频道正在收口的票据一起误伤。
  final Map<String, String> _recoveryFinishing = <String, String>{};

  /// 被停止精确命中的 requestId。只有它自己的收口流程要按取消处理。
  final Set<String> _recoveryCancelled = <String>{};

  /// 已因主机 `done` 应答触发过即时对账的票据（每张只触发一次）。
  final Set<String> _recoveryDoneKicked = <String>{};

  /// 已从 failed 复活过的票据（每进程一次）。冷启动只靠 greet 补发的那一批
  /// 终态帧，不会反复复活。
  final Set<String> _recoveryRevived = <String>{};

  /// 本进程已经向用户展示过「正在补回」的票据。进页回放 / 驱动低频重放 /
  /// 票据创建都走 [claimRecoveryToast]：每张票据只提示一次，既不会每次
  /// 开关页面都重弹，也不会让冷启动 hydrate 出来的票据全程没有任何提示。
  final Set<String> _recoveryToastAnnounced = <String>{};

  /// 返回 true 表示这是本进程第一次为该票据展示恢复提示。
  bool claimRecoveryToast(String requestId) =>
      requestId.isNotEmpty && _recoveryToastAnnounced.add(requestId);

  /// 最终没补回来的票据：聊天页重新打开时据此给一次「可手动重发」提示。
  /// 不写聊天历史；上限 50 条，用户点重发后由 [dismissRecoveryFailure] 撤掉。
  final Map<String, PeerRecoveryTicket> _recoveryFailures = {};

  /// 交接中 requestId → channelId，供 cancelInflightTurnsForChannel 精确拦截。
  final Map<String, String> _handoffChannels = <String, String>{};

  /// 判死交接期间（await 落盘中）用户点了停止：记下 requestId，交接完成后
  /// 不再开票据，直接按普通失败收尾。
  final Set<String> _handoffCancelled = <String>{};

  Timer? _recoveryTimer;
  bool _recoveryDriverStarted = false;

  /// 瞬时 UI 状态：recovering / recovered / failed。都不写聊天历史。
  final _recoveryController =
      StreamController<PeerTurnRecoveryEvent>.broadcast();
  Stream<PeerTurnRecoveryEvent> get recoveryEvents =>
      _recoveryController.stream;

  /// 聊天页打开时用它补当前状态（broadcast 流不回放历史事件）。
  /// 一个频道可能同时有多张票据（主机允许「一条在跑 + 若干排队」），失败态
  /// 不能被后一张票据挤掉。
  List<PeerTurnRecoveryEvent> recoveryStatesFor(String channelId) => [
        for (final ticket in _recoveryFailures.values)
          if (samePeerRecoveryChannel(ticket.channelId, channelId))
            PeerTurnRecoveryEvent(PeerTurnRecoveryPhase.failed, ticket),
        for (final ticket in _recoveryTickets.values)
          if (samePeerRecoveryChannel(ticket.channelId, channelId))
            PeerTurnRecoveryEvent(PeerTurnRecoveryPhase.recovering, ticket),
      ];

  PeerTurnRecoveryEvent? recoveryStateFor(String channelId) {
    final states = recoveryStatesFor(channelId);
    return states.isEmpty ? null : states.first;
  }

  /// 缓存真正写入之后发出。`kind` 用 [PeerAgentMetaKind] 的常量。
  /// 删除 agent 时按 kind 各发一条，打开着的页面就能清掉对应入口。
  /// 这是单例上的长期流，[stop] 不关闭它。
  final _metaChanged =
      StreamController<({String agentId, String kind})>.broadcast();
  Stream<({String agentId, String kind})> get metaChanged =>
      _metaChanged.stream;

  /// requestId → owning agent, retained briefly after a turn finishes so an
  /// approval that outlives its sendChat request (e.g. the hub restarted
  /// mid-approval and re-sent it after reconnect) can still be routed to the
  /// right chat screen. Bounded — oldest entries are evicted.
  final Map<String, ({String peerId, String remoteAgentId})> _requestAgents =
      {};

  /// Orphan approvals republished for open chat screens. Carries the
  /// actionConfirmation payload plus `peer_id` / `remote_agent_id`.
  final _orphanApprovalController =
      StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get orphanApprovalEvents =>
      _orphanApprovalController.stream;

  /// 孤儿表单（重连后补发、但没有活动 turn 可挂）交给打开的聊天页渲染。
  /// 载荷形状与 [PeerChatRequest.onForm] 一致，另外带 `peer_id` /
  /// `remote_agent_id` 用于路由，前端只需照常喂给 FormBubble。
  final _orphanFormController =
      StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get orphanFormEvents =>
      _orphanFormController.stream;

  /// 主机不再等这张卡片了：等不到回答（`timeout`，按默认继续往下跑）或者回合
  /// 被停止（`cancelled`）。卡片本身不会从屏幕上消失 —— 它是「问过但没答」的
  /// 记录，留着才诚实 —— 但要收起可点态，不然用户点一下只会撞上「已失效」。
  ///
  /// 只带 `approval_id`：卡片落在哪条消息上由 UI 按 id 反查（和 cli 审批卡
  /// 一样），DM / 群聊 / 孤儿卡三条路径就都不用再传路由信息。
  /// 单例上的长期流，[stop] 不关闭它。
  final _interactionClosedController =
      StreamController<({String approvalId, String reason})>.broadcast();
  Stream<({String approvalId, String reason})> get interactionClosedEvents =>
      _interactionClosedController.stream;

  /// 主机明确拒收了这张卡的答案（`ok=false`）。hub 交互卡的提交是
  /// 「发送即乐观落库」，没有 ack waiter，聊天页靠这条流把刚写进去的
  /// selected_* / submitted_values 撤回来，否则错误会话会一直显示已提交，
  /// 而 `hub-ix-<id>` 是全局确定性行，正确会话重载后也会点不动。
  /// 单例上的长期流，[stop] 不关闭它。
  final _cardRejectedController =
      StreamController<({String approvalId, String reason})>.broadcast();
  Stream<({String approvalId, String reason})> get cardRejectedEvents =>
      _cardRejectedController.stream;

  /// 一张已经在回合内等超时的卡片：回合结束，卡片留着。
  /// 聊天页据此把内存里的卡标成 deferred（仍可点），不要收成作废态。
  /// `reopened` 表示本机在回合内提交过、但答案没送到主机：卡片要从「已提交」
  /// 退回可答（预填刚才的答案）。单例上的长期流，[stop] 不关闭它。
  final _formDeferredController = StreamController<
      ({String approvalId, String requestId, bool reopened})>.broadcast();
  Stream<({String approvalId, String requestId, bool reopened})>
      get formDeferredEvents => _formDeferredController.stream;

  /// H9-4 / H9-9：主机没接住 deferred 节点卡的回答，会把卡片保留下来并回
  /// `agent_error`（code = `orphan_card` / `answer_pending`）。这条帧不能被
  /// 当成普通 turn 错误吞掉，也不能让本机继续显示「已提交」。
  /// 单例上的长期流，[stop] 不关闭它。
  final _deferredCardErrorController = StreamController<
      ({String requestId, String code, String message})>.broadcast();
  Stream<({String requestId, String code, String message})>
      get deferredCardErrors => _deferredCardErrorController.stream;

  LocalDatabaseService get _db => getIt<LocalDatabaseService>();
  final _fileStorage = LocalFileStorageService();

  Future<void> start() async {
    if (_running) return;
    _running = true;

    try {
      _db.onRemoteAgentDeleted = forgetPeerAgentMeta;
    } catch (e) {
      _log.warning('peer meta forget hook skipped: $e', tag: _tag);
    }
    unawaited(_warmCommandsCache());

    _controlSub =
        PeerConnectionManager.instance.controlEvents.listen(_onControl);
    _eventSub =
        PeerConnectionManager.instance.events.listen(_onConnectionEvent);
    _peerListSub = PeerConnectionManager.instance.peerListChanged
        .listen((_) => _reconcileDeletions());

    // resumeAll 刷新连接前会征询此钩子：有在途 turn / 待决审批的连接必须保留，
    // 否则恢复前台（尤其桌面端，连接其实仍存活）会杀死整轮交互。
    PeerConnectionManager.instance.hasInFlightTurnForPeer =
        _hasInFlightTurnForPeer;

    // 对已连接的 peer 立即拉取一次列表，并清理已删除配对的残留 agent。
    await _reconcileDeletions();
    // 先装票据再装在途回合：hydrate 时会跳过「已有票据」的残留 in-flight 行。
    await _hydrateRecoveryTickets();
    await _hydratePersistedTurns();
    _startRecoveryDriver();
    if (_pending.isEmpty) {
      _handlersReadyForResume = true;
    }
    for (final peerId in PeerConnectionManager.instance.connectedPeerIds) {
      if (_pouchLoginReady(peerId)) _greetHost(peerId);
    }
    _log.info('PeerAgentClientService started', tag: _tag);
  }

  void stop() {
    _running = false;
    _handlersReadyForResume = false;
    _recoveryTimer?.cancel();
    _recoveryTimer = null;
    _recoveryDriverStarted = false;
    _recoveryTickets.clear();
    _recoveryFinishing.clear();
    _recoveryCancelled.clear();
    _recoveryDoneKicked.clear();
    _recoveryRevived.clear();
    _recoveryToastAnnounced.clear();
    _recoveryInFlight.clear();
    _recoveryFailures.clear();
    _handoffCancelled.clear();
    // 失败态也清内存：state=failed 已落盘，下次 start() 会重新 hydrate，
    // 不清理会跨账号/重建库把上一个账号的提示带过来。
    _commandsFreshThisConnection.clear();
    _commandsFreshPeer.clear();
    _pendingSoulText.clear();
    try {
      if (_db.onRemoteAgentDeleted == forgetPeerAgentMeta) {
        _db.onRemoteAgentDeleted = null;
      }
    } catch (_) {}
    PeerConnectionManager.instance.hasInFlightTurnForPeer = null;
    _controlSub?.cancel();
    _controlSub = null;
    _eventSub?.cancel();
    _eventSub = null;
    _peerListSub?.cancel();
    _peerListSub = null;
    for (final waiters in _agentListWaiters.values) {
      for (final c in waiters) {
        if (!c.isCompleted) c.complete();
      }
    }
    _agentListWaiters.clear();
    for (final timer in _persistTimers.values) {
      timer.cancel();
    }
    _persistTimers.clear();
    for (final p in _pending.values) {
      if (!p.completer.isCompleted) {
        p.completer.completeError(StateError('PeerAgentClientService stopped'));
      }
    }
    _pending.clear();
    _approvalToRequest.clear();
    _orphanedApprovals.clear();
    _orphanedForms.clear();
    _openFormFrames.clear();
    _openApprovalFrames.clear();
    _submittedApprovals.clear();
    _submittedForms.clear();
    _recentFormAnswersByRequest.clear();
    _terminalCardRejections.clear();
    for (final waiters in _cardAckWaiters.values) {
      for (final c in waiters) {
        if (!c.isCompleted) c.complete(const CardRespAck(
          approvalId: '',
          ok: true,
          reason: 'stopped',
        ));
      }
    }
    _cardAckWaiters.clear();
    _cardStatusWaiters.clear();
    for (final waiter in _diagSnapshotWaiters.values) {
      if (!waiter.isCompleted) waiter.complete(null);
    }
    _diagSnapshotWaiters.clear();
    _deferredForms.clear();
    _cancelledWhileSuspended.clear();
    _reconcileNeeded.clear();
    _requestAgents.clear();
    for (final c in _pendingSessions.values) {
      if (!c.isCompleted) c.complete(const []);
    }
    _pendingSessions.clear();
    for (final c in _pendingHistory.values) {
      if (!c.isCompleted) c.complete(PeerHistoryPage.empty);
    }
    _pendingHistory.clear();
    for (final c in _pendingCommands.values) {
      if (!c.isCompleted) c.complete(const []);
    }
    _pendingCommands.clear();
    for (final c in _pendingModels.values) {
      if (!c.isCompleted) c.complete(const PeerModelsList(models: []));
    }
    _pendingModels.clear();
    for (final c in _pendingModelSet.values) {
      if (!c.isCompleted) c.complete((ok: false, error: null));
    }
    _pendingModelSet.clear();
    for (final c in _pendingModelOptionSet.values) {
      if (!c.isCompleted) c.complete((ok: false, error: null));
    }
    _pendingModelOptionSet.clear();
    for (final c in _pendingModeSet.values) {
      if (!c.isCompleted) c.complete((ok: false, error: null));
    }
    _pendingModeSet.clear();
    for (final c in _pendingManage.values) {
      if (!c.isCompleted) {
        c.complete(const PeerAgentManageResult(ok: false, error: 'stopped'));
      }
    }
    _pendingManage.clear();
    for (final c in _pendingFsBrowse.values) {
      if (!c.isCompleted) {
        c.complete(const PeerFsBrowseResult(ok: false, error: 'stopped'));
      }
    }
    _pendingFsBrowse.clear();
    for (final c in _pendingEngineStatus.values) {
      if (!c.isCompleted) {
        c.complete(const PeerEngineStatusResult(ok: false, error: 'stopped'));
      }
    }
    _pendingEngineStatus.clear();
    for (final c in _pendingEngineControl.values) {
      if (!c.isCompleted) {
        c.complete(const PeerEngineControlResult(ok: false, error: 'stopped'));
      }
    }
    _pendingEngineControl.clear();
    _recentlyCreatedAgents.clear();
    _approvalToRequest.clear();
  }

  /// In-flight turns restored from disk (and live ones). Used by ChatService
  /// to recreate [ActiveTask] so the UI can reattach after a process kill.
  List<PeerInflightTurnRecord> snapshotInflightTurns() {
    final out = <PeerInflightTurnRecord>[];
    for (final entry in _pending.entries) {
      final p = entry.value;
      if (p.completer.isCompleted) continue;
      out.add(p.toRecord(entry.key));
    }
    return out;
  }

  bool hasInflightForChannel(String channelId) {
    if (channelId.isEmpty) return false;
    for (final p in _pending.values) {
      if (!p.completer.isCompleted && p.channelId == channelId) return true;
    }
    return false;
  }

  // 本地 settle 闸门（followUpBlockedByChannel / completeSettledTurns）已删除：
  // 终态只由主机宣布，App 不再凭「静默几秒 + 有正文」放行下一条或自行收口。

  /// Cancel every in-flight turn bound to [channelId], regardless of which
  /// [ACPCancellationToken] (if any) the turn was started with.
  ///
  /// User stop must not depend on the controller's token identity: after a
  /// chat-page reattach or a process restart (hydrated turns), the token that
  /// started the turn is gone, and cancelling the controller's fresh token
  /// would leave both the peer's turn and our inflight guard running —
  /// blocking the next send with "上一轮回复仍在继续" until the idle watchdog
  /// fires. Called from the DM/group stop funnels.
  Future<void> cancelInflightTurnsForChannel(
    String channelId, {
    String? sessionKey,
    String? runtimeTurnId,
  }) async {
    if (channelId.isEmpty) return;
    // 精确标记「正在收口且属于本频道」的票据。不能用全局代际：停止频道 A
    // 不该让频道 B 正在 await 落盘的 failed/recovered 被静默丢弃。
    for (final entry in _recoveryFinishing.entries.toList()) {
      if (samePeerRecoveryChannel(entry.value, channelId)) {
        _recoveryCancelled.add(entry.key);
      }
    }
    // 交接中的回合已从 _pending 摘出，但仍属于这一频道；点停止时也要拦住，
    // 否则 DB await 结束后协程会无视取消继续开票据。
    for (final entry in _handoffChannels.entries.toList()) {
      if (samePeerRecoveryChannel(entry.value, channelId)) {
        _handoffCancelled.add(entry.key);
      }
    }
    // 用户主动停了这一会话：已经判死、还在补回的票据也一并作废。
    // 主机那条回合可能仍在跑，必须补发 agent_cancel，否则普通 syncHistory
    // 仍会把它写进 transcript 的回复镜像回来。
    Future<void> sendCancel(String peerId, String requestId) async {
      final frame = <String, dynamic>{
        'type': 'agent_cancel',
        'request_id': requestId,
      };
      final override = debugSendControlOverride;
      if (override != null) {
        await override(peerId, frame);
        return;
      }
      await PeerConnectionManager.instance.sendControl(peerId, frame);
    }
    for (final ticket in _recoveryTickets.values.toList()) {
      if (!samePeerRecoveryChannel(ticket.channelId, channelId)) continue;
      _recoveryTickets.remove(ticket.requestId);
      _recoveryInFlight.remove(ticket.requestId);
      _recoveryToastAnnounced.remove(ticket.requestId);
      _handoffCancelled.remove(ticket.requestId);
      unawaited(sendCancel(ticket.peerId, ticket.requestId));
      unawaited(_deleteRecoveryTicket(ticket.requestId));
      _recoveryController.add(PeerTurnRecoveryEvent(
        PeerTurnRecoveryPhase.cancelled,
        ticket,
      ));
    }
    for (final entry in _recoveryFailures.entries.toList()) {
      if (!samePeerRecoveryChannel(entry.value.channelId, channelId)) continue;
      _recoveryFailures.remove(entry.key);
      _recoveryToastAnnounced.remove(entry.key);
      unawaited(_deleteRecoveryTicket(entry.key));
      _recoveryController.add(PeerTurnRecoveryEvent(
        PeerTurnRecoveryPhase.cancelled,
        entry.value,
      ));
    }
    final mirror = getIt.isRegistered<SessionRuntimeMirror>()
        ? getIt<SessionRuntimeMirror>()
        : null;
    final requestIds = <String>[
      for (final entry in _pending.entries)
        if (!entry.value.completer.isCompleted &&
            samePeerRecoveryChannel(entry.value.channelId, channelId) &&
            // 主机队列里的消息还没开跑：停的是当前这一轮，不能把排队回合的
            // pending 也删掉——主机随后仍会按原 request_id 推 chunk，
            // 删了就没人接，回复直接丢。要清队列请用排队面板。
            !_isHostQueued(entry.key, entry.value, mirror))
          entry.key,
    ];
    for (final requestId in requestIds) {
      _abortPendingTurn(requestId);
    }
    // 主机发起的流程回合没有本地 _pending 项，上面一条也找不到：另按
    // session.state 快照里的 turn_id 补发 agent_cancel（见下）。
    await _cancelHostOwnedFlowTurn(
      channelId: channelId,
      sessionKey: sessionKey,
      runtimeTurnId: runtimeTurnId,
      alreadyCancelled: requestIds,
    );
  }

  /// 工作流节点那轮是主机自己发起的：App 从未发过 `agent_chat`，request id
  /// 只出现在 `session.state` 快照的 [SessionState.turnId] 上。停止按钮得按它
  /// 再发一条 `agent_cancel`，主机用 `flow-` 前缀路由到 FlowHost 的停节点逻辑。
  /// 普通 DM 的 request id 已被 [_abortPendingTurn] 取消过，不重复发。
  Future<void> _cancelHostOwnedFlowTurn({
    required String channelId,
    required List<String> alreadyCancelled,
    String? sessionKey,
    String? runtimeTurnId,
  }) async {
    if (!getIt.isRegistered<SessionRuntimeMirror>()) return;
    final mirror = getIt<SessionRuntimeMirror>();
    SessionState? state;
    if (sessionKey != null && sessionKey.isNotEmpty) {
      // 有精确 key 就用 stateFor；没有精确条目时别凭空造一个空 notifier，
      // 否则 notifierForChannel 的后缀兜底会因为「多个命中」而失效。
      if (mirror.peek(sessionKey) != null) {
        state = mirror.stateFor(sessionKey);
      }
    }
    state ??= mirror.notifierForChannel(channelId)?.value;
    var turnId = state?.isRunning == true ? state!.turnId : '';
    // 快照刚翻成 idle 但同一回合还在主机侧收尾时，允许用 turn id 兜底。
    // A6-2：只接受「当前频道 mirror 状态里」那一个 id。切到别的会话后
    // 残留的旧 turn id 与这里的 state 不符，绝不拿它发 agent_cancel。
    if (turnId.isEmpty) {
      final cached = runtimeTurnId?.trim() ?? '';
      if (cached.isNotEmpty && cached == (state?.turnId ?? '')) {
        turnId = cached;
      }
    }
    if (!turnId.startsWith('flow-') || alreadyCancelled.contains(turnId)) {
      return;
    }
    var peerId = (state?.peerId ?? '').trim();
    if (peerId.isEmpty) {
      peerId = await _hostPeerForFlowChannel(
        channelId,
        sessionKey: sessionKey,
      );
    }
    // 多台主机同时连着时不能挑「第一个已连接 peer」：那很可能是另一台，
    // cancel 发错主机等于没停。解析不到归属主机就不发，让用户重试。
    if (peerId.isEmpty) {
      _log.warning(
        'cannot resolve host peer for flow turn $turnId (channel=$channelId)',
        tag: _tag,
      );
      return;
    }
    final sendControl =
        debugSendControlOverride ?? PeerConnectionManager.instance.sendControl;
    _log.info('cancel host-owned flow turn $turnId on $peerId', tag: _tag);
    unawaited(sendControl(peerId, {
      'type': 'agent_cancel',
      'request_id': turnId,
    }));
  }

  bool _isHostQueued(
    String requestId,
    _PendingRequest p,
    SessionRuntimeMirror? mirror,
  ) {
    if (requestId.isEmpty) return p.queuedOnHost;
    // 已出队开跑的优先：session.state 比单播 session_ack 更权威。
    if (mirror?.isRequestRunning(requestId) == true) return false;
    return p.queuedOnHost || mirror?.isRequestQueued(requestId) == true;
  }

  /// 从频道 / 会话归属解析这条回合属于哪台主机。
  ///
  /// 只有一台主机能回答这个 turn。候选来源：
  /// - `session.key` 里的 agent id（`agent:<agentId>:<session>`）→ 该 agent
  ///   行的 `source_peer_id`；
  /// - 本地频道的成员 agent → `source_peer_id`。
  ///
  /// 候选必须唯一；多台主机都对得上（例如群流程）时宁可返回空，也不乱发。
  Future<String> _hostPeerForFlowChannel(
    String channelId, {
    String? sessionKey,
  }) async {
    if (channelId.isEmpty && (sessionKey ?? '').isEmpty) return '';
    final key = (sessionKey ?? '').trim();
    final agentId = RegExp(r'^agent:([^:]+):').firstMatch(key)?.group(1) ?? '';
    final owners = <String>{};
    try {
      final agents = await _db.getAllRemoteAgents();
      for (final a in agents) {
        if (!a.isPeerAgent) continue;
        final owner = a.sourcePeerId ?? '';
        if (owner.isEmpty) continue;
        if (agentId.isNotEmpty &&
            (a.remoteAgentId == agentId || a.id == agentId)) {
          owners.add(owner);
        }
      }
      if (owners.isEmpty && channelId.isNotEmpty) {
        final members = await _db.getChannelMemberIds(channelId);
        for (final a in agents) {
          if (!a.isPeerAgent) continue;
          final owner = a.sourcePeerId ?? '';
          if (owner.isNotEmpty && members.contains(a.id)) {
            owners.add(owner);
          }
        }
      }
    } catch (_) {}
    return owners.length == 1 ? owners.single : '';
  }

  /// Cancel the in-flight turn of a single group agent (identified by its
  /// [localAgentId] on this device) for [channelId]. The host already aborts
  /// per `request_id` (see `_handleCancel`), so this is purely a client-side
  /// filter on top of [_abortPendingTurn] — other agents in the same group
  /// turn keep streaming.
  Future<void> cancelInflightTurnForAgent(
    String channelId,
    String localAgentId,
  ) async {
    if (channelId.isEmpty || localAgentId.isEmpty) return;
    final requestIds = <String>[
      for (final entry in _pending.entries)
        if (!entry.value.completer.isCompleted &&
            samePeerRecoveryChannel(entry.value.channelId, channelId) &&
            entry.value.localAgentId == localAgentId)
          entry.key,
    ];
    for (final requestId in requestIds) {
      _abortPendingTurn(requestId);
    }
  }

  /// 这条频道上还在等主机的回合是从哪台设备发出去的。
  ///
  /// 排队面板的删除要打回同一条连接。储物袋路由解析失败时用它兜底，
  /// 不能改用快照里的 `peer_id`——那是发起回合的手机，不是主机。
  String? peerIdForChannel(String channelId) {
    if (channelId.isEmpty) return null;
    for (final pending in _pending.values) {
      if (pending.completer.isCompleted) continue;
      if (pending.peerId.isEmpty) continue;
      if (!samePeerRecoveryChannel(pending.channelId, channelId)) continue;
      return pending.peerId;
    }
    return null;
  }

  /// 主机已答应不再跑这些排队消息：结束本机还在等的那次发送。
  ///
  /// 已经开跑的不碰。本地没有对应等待时只解开 relay 侧的挂起。
  void releaseQueuedLocalWaits(Iterable<String> requestIds) {
    for (final id in _queuedIdsToDrop(requestIds)) {
      final pending = _pending.remove(id);
      if (pending != null && !pending.completer.isCompleted) {
        _stopCatchUp(pending);
        pending.deliveryProbeTimer?.cancel();
        pending.deliveryProbeTimer = null;
        _clearPersistedTurn(id);
        pending.completer.complete(PeerChatResult(
          content: '',
          requestId: id,
          metadata: const {'queue_dropped': true},
        ));
      }
      _dropRecoveryForRequest(id);
      PouchTurnRelay.instance.discardPending(id);
    }
  }

  /// 用户从排队面板拿掉这条消息后，恢复票据不能再把它补回来。
  void _dropRecoveryForRequest(String requestId) {
    final ticket = _recoveryTickets.remove(requestId);
    _recoveryInFlight.remove(requestId);
    _handoffCancelled.remove(requestId);
    final failed = _recoveryFailures.remove(requestId);
    final shown = ticket ?? failed;
    if (shown == null) return;
    unawaited(_deleteRecoveryTicket(requestId));
    _recoveryController.add(PeerTurnRecoveryEvent(
      PeerTurnRecoveryPhase.cancelled,
      shown,
    ));
  }

  /// 两个条件都满足才敢丢弃：mirror 没把这轮报成 running，**且** relay
  /// 也认为可以收口。`queue_dropped` 本身就是主机已把条目移出队列的权威
  /// 证据，不再要求 `session_ack{queued}` 到位（单播丢帧会让两端 Future
  /// 挂到 watchdog）；relay 只在「没有排队确认且已经流出正文」时否决，
  /// 避免同一个 request_id 复用时把正在输出的回合孤儿化。
  List<String> _queuedIdsToDrop(Iterable<String> requestIds) {
    final mirror = getIt.isRegistered<SessionRuntimeMirror>()
        ? getIt<SessionRuntimeMirror>()
        : null;
    return <String>[
      for (final id in requestIds)
        if (id.isNotEmpty &&
            mirror?.isRequestRunning(id) != true &&
            PouchTurnRelay.instance.canDiscardQueuedTurn(id))
          id,
    ];
  }

  /// Abort a pending turn locally and notify the peer: remove it from
  /// [_pending], complete its completer with `[Stopped]`, clear persisted
  /// state, and best-effort send `agent_cancel` so the host interrupts its
  /// side. Suspended turns are registered in [_cancelledWhileSuspended] so a
  /// reconnect re-sends cancel instead of resuming (see [_resumeSuspendedTurns]).
  void _abortPendingTurn(String requestId) {
    final p = _pending.remove(requestId);
    if (p == null || p.completer.isCompleted) return;
    _stopCatchUp(p);
    // 断连挂起期间的取消：下面的 sendControl 大概率发不出去（连接已断），
    // 登记下来，重连后补发 cancel 而不是 resume（见 _resumeSuspendedTurns）。
    if (p.suspendedSince != null) {
      _cancelledWhileSuspended[requestId] = p.peerId;
      if (_cancelledWhileSuspended.length > 100) {
        _cancelledWhileSuspended.remove(_cancelledWhileSuspended.keys.first);
      }
    }
    for (final entry in _approvalToRequest.entries.toList()) {
      if (entry.value == requestId) {
        _approvalToRequest.remove(entry.key);
      }
    }
    _clearPersistedTurn(requestId);
    p.completer.complete(
      PeerChatResult(content: '[Stopped]', requestId: requestId),
    );
    final sendControl =
        debugSendControlOverride ?? PeerConnectionManager.instance.sendControl;
    unawaited(sendControl(p.peerId, {
      'type': 'agent_cancel',
      'request_id': requestId,
    }));
  }

  // ── Test seams ─────────────────────────────────────────────────────────

  /// Test seam: when set, control frames that tests need to capture or ack
  /// ([_abortPendingTurn]'s `agent_cancel`, [submitForm]'s `agent_form_resp`)
  /// route here instead of [PeerConnectionManager], letting unit tests run
  /// without a live peer connection.
  @visibleForTesting
  Future<bool> Function(String peerId, Map<String, dynamic> json)?
      debugSendControlOverride;

  /// 单测里截帧后默认不会有主机回执 / 状态回包；要测这两条路径时打开对应
  /// 开关，并在 override 里用 debugInjectControlForTest 注入回帧。
  /// 这样既有既不产生回包的用例不必白等超时。
  @visibleForTesting
  bool debugExpectCardAck = false;

  @visibleForTesting
  bool debugExpectCardStatus = false;

  /// 单测里缩短状态查询超时，别为了验证「超时不删卡」白等 5 秒。
  @visibleForTesting
  Duration debugCardStatusTimeout = const Duration(seconds: 5);

  /// Test seam: shrink the resume-response watchdog so unit tests can observe
  /// resend/retry behavior without waiting [resumeResponseTimeout] for real.
  @visibleForTesting
  Duration? debugResumeResponseTimeoutOverride;

  /// Test seam: 低频续传的「无主机帧」时长上限（默认 [resumeSlowPollCap]）。
  @visibleForTesting
  Duration? debugResumeSlowPollCapOverride;

  /// Test seam: 低频续传每轮的固定间隔（默认按 [resumeSlowPollDelay] 退避）。
  @visibleForTesting
  Duration? debugResumeSlowPollDelayOverride;

  /// Test seam: 该在途回合是否仍处于低频续传（截止时刻已置位）。
  @visibleForTesting
  bool debugResumeSlowPollActive(String requestId) =>
      _pending[requestId]?.resumePollDeadline != null;

  /// Test seam: 低频续传当前截止时刻，用来验证「收到主机帧会顺延」。
  @visibleForTesting
  int? debugResumePollDeadlineMs(String requestId) =>
      _pending[requestId]?.resumePollDeadline?.millisecondsSinceEpoch;

  @visibleForTesting
  Duration? debugRecoveryHostActiveRetryOverride;

  /// Test seam: shrink the post-send delivery probe delay.
  @visibleForTesting
  Duration? debugDeliveryProbeDelayOverride;

  /// Test seam: shrink the post-reconnect catch-up probe interval.
  @visibleForTesting
  Duration? debugReconnectCatchUpIntervalOverride;

  /// Test seam: schedule the post-send delivery probe for a seeded turn.
  @visibleForTesting
  void debugScheduleDeliveryProbe(
    String requestId, {
    required String peerId,
  }) {
    final p = _pending[requestId];
    if (p == null) return;
    _scheduleDeliveryProbe(requestId, p, peerId);
  }

  /// Test seam: run the reconnect-resume sequence for [peerId] directly,
  /// without a live connection event.
  @visibleForTesting
  Future<void> debugResumeSuspendedTurns(String peerId) =>
      _resumeSuspendedTurns(peerId);

  /// Test seam: 模拟断连时在途回合被挂起（复位 resumeInFlight），用来构造
  /// 「上一帧 sendControl 还没返回、重连已发出新探针」的竞态。
  @visibleForTesting
  void debugSuspendPendingForPeer(String peerId) =>
      _suspendPendingForPeer(peerId);

  /// Test seam: deliver a control frame as if it came from the peer
  /// connection, so unit tests can answer relay requests they captured via
  /// [debugSendControlOverride] without a live connection.
  @visibleForTesting
  void debugInjectControlForTest(
    String type,
    Map<String, dynamic> data, {
    String peerId = 'peer-test',
  }) {
    _onControl(PeerControlEvent(
      peerId: peerId,
      data: {'type': type, ...data},
    ));
  }

  /// Test seam: treat these peers as connected inside [ensureCommandsForLocalAgent].
  @visibleForTesting
  Set<String>? debugConnectedPeerIdsOverride;

  /// Test seam: shrink model/mode list timeouts.
  @visibleForTesting
  Duration? debugMetaFetchTimeoutOverride;

  /// 单测里没有走 [start]，但要观察「通道装上之后拉名单」。
  @visibleForTesting
  bool debugTreatAsRunning = false;

  /// Test seam: load persisted slash commands without the rest of [start].
  @visibleForTesting
  Future<void> debugWarmSlashCommandsForTest() => _warmCommandsCache();

  /// Test seam: deliver a connection event without a live peer.
  @visibleForTesting
  void debugInjectConnectionEvent(PeerConnectionEvent event) {
    _onConnectionEvent(event);
  }

  /// Test seam: drop in-memory meta bookkeeping so singleton tests don't leak.
  @visibleForTesting
  void debugResetPeerMetaForTest() {
    debugSendControlOverride = null;
    debugConnectedPeerIdsOverride = null;
    debugMetaFetchTimeoutOverride = null;
    debugTreatAsRunning = false;
    _commandsCache.clear();
    _commandsFreshThisConnection.clear();
    _commandsFreshPeer.clear();
    _pendingSoulText.clear();
    for (final c in _pendingModels.values) {
      if (!c.isCompleted) c.complete(const PeerModelsList(models: []));
    }
    _pendingModels.clear();
    for (final c in _pendingModes.values) {
      if (!c.isCompleted) c.complete(const PeerModesList(modes: []));
    }
    _pendingModes.clear();
    for (final c in _pendingCommands.values) {
      if (!c.isCompleted) c.complete(const []);
    }
    _pendingCommands.clear();
    for (final c in _pendingHistory.values) {
      if (!c.isCompleted) c.complete(PeerHistoryPage.incomplete);
    }
    _pendingHistory.clear();
    for (final c in _pendingModelSet.values) {
      if (!c.isCompleted) c.complete((ok: false, error: null));
    }
    _pendingModelSet.clear();
    for (final c in _pendingModelOptionSet.values) {
      if (!c.isCompleted) c.complete((ok: false, error: null));
    }
    _pendingModelOptionSet.clear();
    for (final c in _pendingModeSet.values) {
      if (!c.isCompleted) c.complete((ok: false, error: null));
    }
    _pendingModeSet.clear();
    for (final c in _pendingManage.values) {
      if (!c.isCompleted) {
        c.complete(const PeerAgentManageResult(ok: false, error: 'stopped'));
      }
    }
    _pendingManage.clear();
    for (final c in _pendingFsBrowse.values) {
      if (!c.isCompleted) {
        c.complete(const PeerFsBrowseResult(ok: false, error: 'stopped'));
      }
    }
    _pendingFsBrowse.clear();
    for (final c in _pendingEngineStatus.values) {
      if (!c.isCompleted) {
        c.complete(const PeerEngineStatusResult(ok: false, error: 'stopped'));
      }
    }
    _pendingEngineStatus.clear();
    for (final c in _pendingEngineControl.values) {
      if (!c.isCompleted) {
        c.complete(const PeerEngineControlResult(ok: false, error: 'stopped'));
      }
    }
    _pendingEngineControl.clear();
    for (final waiters in _agentListWaiters.values) {
      for (final c in waiters) {
        if (!c.isCompleted) c.complete();
      }
    }
    _agentListWaiters.clear();
    _recentlyCreatedAgents.clear();
  }

  /// Test seam: register a synthetic in-flight turn (as [sendChat] would)
  /// and return its completion future, so cancel logic can be exercised
  /// without a peer connection.
  @visibleForTesting
  Future<PeerChatResult> debugSeedPendingTurn({
    required String requestId,
    required String peerId,
    String remoteAgentId = 'remote-agent',
    String channelId = '',
    String sessionId = '',
    String localAgentId = '',
    bool suspended = false,
    bool allowRecovery = false,
    Map<String, dynamic>? agentChatFrame,
  }) {
    final p = _PendingRequest(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      channelId: channelId,
      sessionId: sessionId,
      localAgentId: localAgentId,
      allowRecovery: allowRecovery,
    );
    p.agentChatFrame = agentChatFrame;
    if (suspended) {
      p.suspendedSince = DateTime.now();
    }
    _pending[requestId] = p;
    return p.completer.future;
  }

  /// Test seam: read-only view of [_cancelledWhileSuspended].
  @visibleForTesting
  Map<String, String> get debugCancelledWhileSuspended =>
      Map.unmodifiable(_cancelledWhileSuspended);

  /// Test seam: 这张表单是否已经存成了待渲染的孤儿卡。
  @visibleForTesting
  bool debugIsOrphanFormBuffered(String approvalId) =>
      _orphanedForms.containsKey(approvalId);

  /// 测试用：这张卡片还在本地账簿里（未答、未作废）。
  bool debugIsCardActive(String approvalId) =>
      _approvalToRequest.containsKey(approvalId) ||
      _orphanedApprovals.containsKey(approvalId) ||
      _orphanedForms.containsKey(approvalId);

  /// Rebind UI/persistence callbacks on a hydrated turn after process restart.
  void attachPendingHandlers(
    String requestId, {
    void Function(String chunk)? onChunk,
    void Function(Map<String, dynamic>)? onMetadata,
    void Function(Map<String, dynamic>)? onActionConfirmation,
    void Function(Map<String, dynamic>)? onForm,
  }) {
    final p = _pending[requestId];
    if (p == null) return;
    p.onChunk = onChunk;
    p.onMetadata = onMetadata;
    p.onActionConfirmation = onActionConfirmation;
    p.onForm = onForm;
  }

  void noteInflightAnswer(String requestId, String answer) {
    final p = _pending[requestId];
    if (p == null) return;
    p.answerContent = answer;
    _schedulePersist(requestId);
  }

  /// Bridge from [StreamingFlushHelper.onFlushed]: record the SQLite id of the
  /// streaming partial row so it survives process kill via the persisted
  /// inflight record (without this the field is always null after restore and
  /// the stale half-reply row can never be deleted on completion).
  void noteInflightPartialMessageId(String requestId, String messageId) {
    final p = _pending[requestId];
    if (p == null || p.completer.isCompleted) return;
    if (p.partialMessageId == messageId) return;
    p.partialMessageId = messageId;
    _schedulePersist(requestId);
  }

  Future<PeerChatResult> awaitPendingTurn(String requestId) {
    final p = _pending[requestId];
    if (p == null) {
      return Future.error(StateError('no pending turn $requestId'));
    }
    return _awaitTurnCompletion(requestId, p, p.peerId);
  }

  /// Resume hydrated turns on already-connected peers. Call AFTER ChatService
  /// has attached ActiveTask handlers so a fast `done` resume is not dropped.
  void resumeHydratedTurns() {
    _handlersReadyForResume = true;
    for (final peerId in PeerConnectionManager.instance.connectedPeerIds) {
      unawaited(_resumeSuspendedTurns(peerId));
    }
    if (_recoveryTickets.isNotEmpty) unawaited(_runRecoveryCycle());
  }

  // ── Test seams for recovery tickets ────────────────────────────────────

  @visibleForTesting
  int get debugRecoveryTicketCount => _recoveryTickets.length;

  @visibleForTesting
  PeerRecoveryTicket? debugRecoveryTicket(String requestId) =>
      _recoveryTickets[requestId];

  @visibleForTesting
  Future<void> debugFinishRecovery(
    String requestId, {
    required bool recovered,
  }) async {
    final ticket = _recoveryTickets[requestId];
    if (ticket == null) return;
    await _finishRecovery(ticket, recovered: recovered);
  }

  /// 测试 seam：直接向广播流投一个恢复票据事件，验证组合根订阅 →
  /// `ChatService.settleRecoveryTurn` 的完整链路（不必落票据到 DB）。
  @visibleForTesting
  void debugEmitRecoveryEvent(PeerTurnRecoveryEvent event) {
    if (!_recoveryController.isClosed) _recoveryController.add(event);
  }

  /// 测试 seam：截获 inflight 行的删除调用，让单测能断言磁盘清理路径，
  /// 而不必起 SharedPreferences / sqflite 平台通道。
  @visibleForTesting
  List<String>? debugDeletedInflightIds;

  /// 测试 seam：直接放一张票据进内存（recovering 或 failed），不走 DB。
  @visibleForTesting
  void debugSeedRecoveryTicket(PeerRecoveryTicket ticket) {
    if (ticket.isFailed) {
      _recoveryFailures[ticket.requestId] = ticket;
    } else {
      _recoveryTickets[ticket.requestId] = ticket;
    }
  }

  /// 测试 seam：替代即时对账（真实路径要 sqflite + syncHistory）。
  @visibleForTesting
  Future<void> Function(String requestId)? debugRecoveryAttemptOverride;

  @visibleForTesting
  bool debugHasRecoveryFailure(String requestId) =>
      _recoveryFailures.containsKey(requestId);

  @visibleForTesting
  void debugClearRecoveryForTest() {
    _recoveryTickets.clear();
    _recoveryInFlight.clear();
    _recoveryFailures.clear();
    _recoveryFinishing.clear();
    _recoveryCancelled.clear();
    _recoveryDoneKicked.clear();
    _recoveryRevived.clear();
    _recoveryToastAnnounced.clear();
    _handoffCancelled.clear();
  }

  /// 测试 seam：给已 seed 的在途回合挂一张「未答审批卡」，并可选缓冲一条
  /// live done，用来验证主机 idle 收口不会绕过 openApprovals 门。
  @visibleForTesting
  void debugSeedApprovalGate(
    String requestId, {
    int openApprovals = 1,
    bool bufferedDone = false,
  }) {
    final p = _pending[requestId];
    if (p == null) return;
    p.openApprovals = openApprovals;
    if (bufferedDone) {
      p.bufferedDone = <String, dynamic>{
        'request_id': requestId,
        'content': 'buffered answer',
      };
    }
  }

  @visibleForTesting
  bool debugPendingExists(String requestId) => _pending.containsKey(requestId);

  /// 测试 seam：模拟最后一张审批卡答完（openApprovals 归零），走真实的
  /// `_tryCompleteBufferedDone`。用来验证主机 idle 合成的 bufferedDone 在答卡
  /// 后确实带 host_idle 标记、且失败 reason 走错误终态。
  @visibleForTesting
  void debugResolveApprovals(String requestId) {
    final p = _pending[requestId];
    if (p == null) return;
    p.openApprovals = 0;
    _tryCompleteBufferedDone(requestId);
  }

  /// 测试 seam：清掉 debugSeedPendingTurn 造的在途回合，避免单例在用例
  /// 之间串状态。不 complete completer（那条 Future 本来就没人 await 了）。
  @visibleForTesting
  void debugClearPendingForTest() {
    _pending.clear();
    _requestAgents.clear();
    debugDeletedInflightIds = null;
  }

  /// 单测里替代 sqflite：返回 false 可以验证「落盘失败必须退回普通失败」。
  @visibleForTesting
  Future<bool> Function(PeerRecoveryTicket)? debugPersistRecoveryTicketOverride;

  @visibleForTesting
  Future<bool> Function(String)? debugDeleteRecoveryTicketOverride;

  Future<void> _hydratePersistedTurns() async {
    List<PeerInflightTurnRecord> rows;
    try {
      rows = await _storage.loadAllInflightTurns();
    } catch (e) {
      _log.warning('load inflight turns failed: $e', tag: _tag, error: e);
      return;
    }
    final now = DateTime.now();
    for (final rec in rows) {
      if (rec.requestId.isEmpty) {
        await _storage.deleteInflightTurn(rec.requestId);
        continue;
      }
      if (isPeerInflightTurnExpired(rec, now: now)) {
        _log.info(
          'dropping expired inflight turn ${rec.requestId}',
          tag: _tag,
        );
        _requestAgents[rec.requestId] = (
          peerId: rec.peerId,
          remoteAgentId: rec.remoteAgentId,
        );
        _markReconcileNeeded(rec.requestId);
        await _storage.deleteInflightTurn(rec.requestId);
        continue;
      }
      // 同一回合不应该既在 _pending 里等、又有恢复票据在补回。进程可能在
      // 「删 in-flight 行」和「插票据行」之间被杀而留下两条；以票据为准，
      // 否则下次挂起超时会用一张新票据覆盖掉已有退避进度与原文。
      if (_recoveryTickets.containsKey(rec.requestId) ||
          _recoveryFailures.containsKey(rec.requestId)) {
        await _storage.deleteInflightTurn(rec.requestId);
        continue;
      }
      if (_pending.containsKey(rec.requestId)) continue;
      final pending = _PendingRequest(
        peerId: rec.peerId,
        remoteAgentId: rec.remoteAgentId,
        localAgentId: rec.localAgentId,
        channelId: rec.channelId,
        sessionId: rec.sessionId,
        userMessageId: rec.userMessageId,
        userId: rec.userId,
        userName: rec.userName,
        agentName: rec.agentName,
        startedAtMs: rec.startedAtMs,
        allowRecovery: rec.allowRecovery,
      );
      pending.receivedLength = rec.receivedLength;
      pending.answerContent = rec.accumulatedContent;
      pending.promptContent = rec.promptContent;
      pending.partialMessageId = rec.partialMessageId;
      pending.lastToolStatus = rec.lastToolStatus;
      pending.suspendedSince =
          DateTime.fromMillisecondsSinceEpoch(rec.updatedAtMs);
      _pending[rec.requestId] = pending;
      _requestAgents[rec.requestId] = (
        peerId: rec.peerId,
        remoteAgentId: rec.remoteAgentId,
      );
      _log.info(
        'hydrated inflight turn ${rec.requestId} channel=${rec.channelId} '
        'known=${rec.receivedLength}',
        tag: _tag,
      );
    }
  }

  void _schedulePersist(String requestId) {
    _persistTimers[requestId]?.cancel();
    _persistTimers[requestId] = Timer(const Duration(seconds: 1), () {
      _persistTimers.remove(requestId);
      unawaited(_persistTurnNow(requestId));
    });
  }

  Future<void> _persistTurnNow(String requestId) async {
    final p = _pending[requestId];
    if (p == null || p.completer.isCompleted) return;
    if (p.channelId.isEmpty && p.localAgentId.isEmpty) return;
    try {
      await _storage.upsertInflightTurn(p.toRecord(requestId));
    } catch (e) {
      _log.warning('persist inflight $requestId failed: $e',
          tag: _tag, error: e);
    }
  }

  void _clearPersistedTurn(String requestId) {
    _persistTimers.remove(requestId)?.cancel();
    final recorded = debugDeletedInflightIds;
    if (recorded != null) {
      // 单测注入：只需证明「这一轮调用了删除」，不必碰平台通道。
      recorded.add(requestId);
      return;
    }
    unawaited(_storage.deleteInflightTurn(requestId).catchError((Object e) {
      // 与 _persistTurnNow 对齐：持久化清理失败不影响内存态已完成的取消。
      _log.debug('clear persisted inflight $requestId failed: $e', tag: _tag);
    }));
  }

  // ── 发送（消费方 → 提供方） ────────────────────────────────────────────

  /// Push [attachment] bytes to the peer host under [remoteAgentId]'s runtime.
  ///
  /// Returns `(fileId, hostStoreUri)` acknowledged by the host.
  /// [sessionId] scopes the host channel (`peer__…__s_…`).
  Future<({String fileId, String? storeUri})> pushFile({
    required String peerId,
    required String remoteAgentId,
    required AttachmentData attachment,
    String? sessionId,
  }) async {
    if (attachment.exceedsSizeLimit) {
      throw Exception(
        '附件过大（上限 ${AttachmentData.maxSizeBytes ~/ (1024 * 1024)}MB）: '
        '${attachment.fileName}',
      );
    }
    final fileId = _uuid.v4().replaceAll('-', '').substring(0, 12);
    final pending = _PendingFilePush();
    _pendingFilePushes[fileId] = pending;

    void clearPending() => _pendingFilePushes.remove(fileId);

    final beginSent = await PeerConnectionManager.instance.sendControl(
      peerId,
      {
        'type': 'agent_file_begin',
        'agent_id': remoteAgentId,
        'file_id': fileId,
        'file_name': attachment.fileName,
        'mime_type': attachment.mimeType,
        'file_type': attachment.semanticType,
        'size': attachment.sizeBytes,
        if (sessionId != null && sessionId.isNotEmpty) 'session_id': sessionId,
      },
      // 切网后第一条帧最容易撞上半开的旧连接：等重连再发，避免整个附件
      // 推送直接失败。后续分片已在同一条新连接上，保持 fail-fast。
      waitForReconnect: _controlReconnectWait,
    );
    if (!beginSent) {
      clearPending();
      throw Exception('配对设备未连接，无法推送附件');
    }

    try {
      await pending.begin.future.timeout(const Duration(seconds: 15));
    } on TimeoutException {
      clearPending();
      throw Exception(
        '对端未响应附件推送（${attachment.fileName}）。'
        '请确认对端已更新并重启 agent-bridge / App',
      );
    } catch (e) {
      clearPending();
      rethrow;
    }

    final bytes = attachment.bytes;
    const chunkSize = AttachmentData.peerChunkBytes;
    var index = 0;
    for (var offset = 0; offset < bytes.length; offset += chunkSize) {
      final end = (offset + chunkSize < bytes.length)
          ? offset + chunkSize
          : bytes.length;
      final slice = bytes.sublist(offset, end);
      final chunkSent =
          await PeerConnectionManager.instance.sendControl(peerId, {
        'type': 'agent_file_chunk',
        'file_id': fileId,
        'index': index,
        'data': base64Encode(slice),
      });
      if (!chunkSent) {
        clearPending();
        throw Exception('推送附件分片失败（连接中断）');
      }
      index++;
    }

    final endSent = await PeerConnectionManager.instance.sendControl(peerId, {
      'type': 'agent_file_end',
      'file_id': fileId,
      'chunk_count': index,
    });
    if (!endSent) {
      clearPending();
      throw Exception('推送附件结束帧失败（连接中断）');
    }

    late final String? hostStoreUri;
    try {
      hostStoreUri =
          await pending.end.future.timeout(const Duration(seconds: 60));
    } on TimeoutException {
      clearPending();
      throw Exception('推送附件超时: ${attachment.fileName}');
    } catch (e) {
      clearPending();
      rethrow;
    }
    clearPending();
    return (fileId: fileId, storeUri: hostStoreUri);
  }

  /// 通过 P2P 通道把消息发给对端的本地 agent，流式接收回复。
  ///
  /// 连接不可用时（典型：刚切网）会主动触发重连并等待 [_controlReconnectWait]，
  /// 连上后补发；超时才抛错。等待期间通过 [onReconnecting] 通知 UI。
  /// Attachments are pushed via [pushFile] first; `agent_chat` only carries
  /// `file_id` refs (no base64 payload).
  Future<PeerChatResult> sendChat({
    required String peerId,
    required String remoteAgentId,
    required String message,

    /// 未经 slash 指令展开的用户原文。只在恢复最终失败时用来回填输入框。
    String? originalMessage,

    /// 仅用户手动的纯文本 DM 允许「不写历史 + 恢复票据」。
    bool allowRecovery = false,
    String? sessionId,
    List<AttachmentData>? attachments,
    List<Map<String, dynamic>>? history,
    List<Map<String, dynamic>>? extraTools,
    void Function(String chunk)? onChunk,
    void Function(Map<String, dynamic>)? onMetadata,
    void Function(Map<String, dynamic>)? onActionConfirmation,
    void Function(Map<String, dynamic>)? onForm,

    /// Fired once [requestId] is allocated, before the control frame is sent.
    void Function(String requestId)? onRequestStarted,

    /// 发送时连接不可用 → 等待重连的进度回调：`(1, 1)` 进入等待，
    /// `(0, 0)` 等待结束（连上并发出，或最终失败）。复用 ACP 的重连提示。
    void Function(int attempt, int total)? onReconnecting,
    ACPCancellationToken? cancelToken,
    String? localAgentId,
    String? channelId,
    String? userMessageId,
    String? userId,
    String? userName,
    String? agentName,

    /// 这条引用回复的是哪一条（本机落库 id）。主机存裸 id 并在事件与历史里
    /// 回放，换台设备也能指回同一条。
    String? replyToId,

    /// 引用时选中的那段文字，被引用的那条不在本地时靠它兜底。
    String? replyQuoteText,

    /// 指令展示标题。结构化 Map 只取标题字符串写进帧。
    Object? instructionName,

    /// 主机 `session_ack` 判定 queued 时回调一次。
    void Function()? onQueued,
  }) async {
    List<Map<String, dynamic>>? attachmentRefs;
    if (attachments != null && attachments.isNotEmpty) {
      attachmentRefs = <Map<String, dynamic>>[];
      for (final att in attachments) {
        if (att.exceedsSizeLimit) {
          throw Exception(
            '附件过大（上限 ${AttachmentData.maxSizeBytes ~/ (1024 * 1024)}MB）: '
            '${att.fileName}',
          );
        }
        final pushed = await pushFile(
          peerId: peerId,
          remoteAgentId: remoteAgentId,
          attachment: att,
          sessionId: sessionId,
        );
        attachmentRefs.add(att.toPeerRefJson(
          pushed.fileId,
          stripClientStoreUri: true,
        ));
      }
    }

    final requestId = _uuid.v4();
    final effectiveSessionId = sessionId ?? '';
    // 同一会话允许「一个在跑 + 多个排队」的 pending：主机 SessionRuntime
    // 是唯一裁决者，忙时按 request_id 入队并回 session_ack{queued}，出队后
    // 仍用原 request_id 推 agent_chunk / agent_done。旧守卫在这里抛
    // PeerTurnInFlightException，把第二条消息堵在 App 里、只弹「上一轮回复
    // 仍在继续」，与主机排队模型直接冲突。
    final pending = _PendingRequest(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      localAgentId: localAgentId ?? '',
      channelId: channelId ?? '',
      sessionId: effectiveSessionId,
      userMessageId: userMessageId ?? '',
      userId: userId ?? '',
      userName: userName ?? '',
      agentName: agentName ?? '',
      promptContent: originalMessage ?? message,
      allowRecovery: allowRecovery,
      onChunk: onChunk,
      onActionConfirmation: onActionConfirmation,
      onForm: onForm,
      onMetadata: onMetadata,
    )..onQueued = onQueued;
    _pending[requestId] = pending;
    _requestAgents[requestId] = (peerId: peerId, remoteAgentId: remoteAgentId);
    if (_requestAgents.length > 200) {
      _requestAgents.remove(_requestAgents.keys.first);
    }
    onRequestStarted?.call(requestId);
    unawaited(_persistTurnNow(requestId));

    cancelToken?.addOnCancelled(() => _abortPendingTurn(requestId));

    final deviceInfo = await ClientDeviceInfo.current();
    // 留一份原始帧：投递确认失败时原样补发，request_id 不变。
    pending.agentChatFrame = {
      'type': 'agent_chat',
      'request_id': requestId,
      'agent_id': remoteAgentId,
      'message': message,
      // 本端落库用户消息用的 id。主机拿它当这条记录的 id，回传事件与
      // 本机 SQLite 行就是同一条，不会在屏幕上叠成两条一样的用户消息。
      // 本机行是主机形态（`peerhist_*`），上行要还原成裸 id —— 前缀归主机加。
      if (userMessageId != null && userMessageId.isNotEmpty)
        'user_message_id': bareMessageId(userMessageId),
      // 引用回复：同样只发裸 id，前缀归本机自己加回来。
      if (replyToId != null && replyToId.isNotEmpty)
        'reply_to_id': bareMessageId(replyToId),
      if (replyQuoteText != null && replyQuoteText.isNotEmpty)
        'reply_quote_text': replyQuoteText,
      if (instructionWireTitle(instructionName) case final title?)
        'instruction_name': title,
      // 把本端会话 id 透传给对端，使对端按会话隔离历史：本端「新开会话」
      // 在对端也得到一条干净、无历史的新会话。
      if (sessionId != null && sessionId.isNotEmpty) 'session_id': sessionId,
      if (history != null && history.isNotEmpty) 'history': history,
      if (attachmentRefs != null) 'attachments': attachmentRefs,
      if (extraTools != null && extraTools.isNotEmpty)
        'extra_tools': extraTools,
      ...deviceInfo.toWireFields(),
    };
    var waitingForReconnect = false;
    // 与文件里其他帧路径一致：单测可替换发送通道，验证「同一会话多个
    // request_id 并存」而不需要真的连上配对设备。
    final sendOverride = debugSendControlOverride;
    final sent = sendOverride != null
        ? await sendOverride(peerId, pending.agentChatFrame!)
        : await PeerConnectionManager.instance.sendControl(
            peerId,
            pending.agentChatFrame!,
            // 切网后 connectivity 监听的重连有 800ms 去抖 + 探活，用户往往等不到。
            // 这里主动拉起重连并最多等 [_controlReconnectWait]，连上就补发。
            waitForReconnect: _controlReconnectWait,
            onWaitingForReconnect: () {
              waitingForReconnect = true;
              onReconnecting?.call(1, 1);
            },
            abortWhen: () => cancelToken?.isCancelled == true,
          );
    if (waitingForReconnect) onReconnecting?.call(0, 0);

    if (!sent) {
      final cancelled = cancelToken?.isCancelled == true;
      _pending.remove(requestId);
      _clearPersistedTurn(requestId);
      if (cancelled) {
        // 用户在等待重连期间点了停止：不是发送失败，按已取消收尾，别弹错误。
        if (!pending.completer.isCompleted) {
          pending.completer.complete(
            PeerChatResult(content: '[Stopped]', requestId: requestId),
          );
        }
        return PeerChatResult(content: '[Stopped]', requestId: requestId);
      }
      throw Exception('配对设备未连接，无法发送');
    }

    _log.info(
      'agent_chat sent requestId=$requestId peerId=$peerId '
      'remoteAgentId=$remoteAgentId sessionId=${sessionId ?? '-'} '
      'attachments=${attachmentRefs?.length ?? 0}',
      tag: 'PeerAgentClient',
    );
    _scheduleDeliveryProbe(requestId, pending, peerId);

    final result = await _awaitTurnCompletion(requestId, pending, peerId);
    return PeerChatResult(
      content: result.content,
      metadata: result.metadata,
      requestId: requestId,
    );
  }

  // 本机待发队列 / enqueueChat 补偿路径已删除：消息一律由 sendChat 发出，
  // 主机 SessionRuntime 裁决 started / queued，ChatQueuePanel 只镜像
  // mirror.queue。因此 _pending 允许同一会话同时挂多条 turn（一条在跑 +
  // 若干排队），直到各自收到 agent_done / agent_error 才收口。

  /// Await the turn with an approval-aware watchdog.
  ///
  /// [chatTimeout] only runs while no approval card is open and the agent has
  /// produced no output for that duration: streaming chunks/metadata reset the
  /// idle clock, and the time the user spends reading a tool approval must not
  /// count against the turn. Approval waits are uncapped — the turn stays
  /// open until the user decides (or the remote side closes it).
  ///
  /// Suspended turns (peer disconnected, waiting for resume) freeze the idle
  /// clock too — the remote can't possibly send frames while the link is
  /// down — but are bounded by [suspendWaitHardCap].
  Future<PeerChatResult> _awaitTurnCompletion(
    String requestId,
    _PendingRequest pending,
    String peerId,
  ) async {
    final startedAt = DateTime.now();
    final watchdog = Timer.periodic(const Duration(seconds: 5), (timer) {
      if (pending.completer.isCompleted) {
        timer.cancel();
        return;
      }
      final now = DateTime.now();
      // session_ack 是单播直发、可能丢帧：用 durable 的 session.state 里的
      // 队列信息自愈排队豁免。
      if (!pending.queuedOnHost &&
          getIt.isRegistered<SessionRuntimeMirror>() &&
          getIt<SessionRuntimeMirror>().isRequestQueued(requestId)) {
        _noteQueued(pending);
      }
      // 排队期间本来就不会有帧：刷新 idle 时钟避免 30 分钟误判；但仍继续
      // 走看门狗，让断连 suspend 上限与排队硬上限兜底生效。首个
      // chunk/metadata 会清除标记。
      if (pending.queuedOnHost) {
        pending.idleSince = now;
        if (now.difference(startedAt) > suspendWaitHardCap) {
          timer.cancel();
          _timeoutRequest(
            requestId,
            peerId,
            duringApproval: false,
            duringSuspend: true,
          );
          return;
        }
      }
      final verdict = evaluateTurnWatchdog(
        now: now,
        startedAt: startedAt,
        idleSince: pending.idleSince,
        suspendedSince: pending.suspendedSince,
        upstreamReconnectingSince: pending.upstreamReconnectingSince,
        openApprovals: pending.openApprovals,
        chatTimeout: chatTimeout,
        suspendWaitHardCap: suspendWaitHardCap,
        lastKeepaliveAt: pending.lastKeepaliveAt,
      );
      if (verdict != TurnWatchdogVerdict.none) {
        timer.cancel();
        _timeoutRequest(
          requestId,
          peerId,
          duringApproval: pending.openApprovals > 0,
          duringSuspend: verdict == TurnWatchdogVerdict.suspendCap,
        );
        return;
      }
      // 不再凭「静默 N 秒 + 有正文」自行收口。旧逻辑让气泡在主机还在回复时
      // 提前停下，下一条又被主机判成排队。终态只认主机帧 / session.state；
      // 这里的看门狗只负责连接故障（超时、停滞探测），不判「回复写完」。
      if (shouldProbeStalledTurn(
        now: now,
        idleSince: pending.idleSince,
        suspendedSince: pending.suspendedSince,
        upstreamReconnectingSince: pending.upstreamReconnectingSince,
        openApprovals: pending.openApprovals,
        resumeInFlight: pending.resumeInFlight,
        lastStallProbeAt: pending.lastStallProbeAt,
        stallProbeInterval: stallProbeInterval,
        lastApprovalOpenedAt: pending.lastApprovalOpenedAt,
      )) {
        unawaited(_probeStalledTurn(requestId, peerId, pending));
      }
    });
    try {
      return await pending.completer.future;
    } finally {
      watchdog.cancel();
    }
  }

  /// 登记一个「本地判死、但远端可能已完成」的 turn —— 重连后应对其所属
  /// agent 做一次历史 reconcile（结果可能仍留在远端 transcript）。
  void _markReconcileNeeded(String requestId) {
    final owner = _requestAgents[requestId];
    if (owner == null) return;
    final key = '${owner.peerId}::${owner.remoteAgentId}';
    _reconcileNeeded.add(key);
    if (_reconcileNeeded.length > 50) {
      _reconcileNeeded.remove(_reconcileNeeded.first);
    }
    _log.info(
      'marked history reconcile for $key (turn $requestId failed remotely-recoverable)',
      tag: _tag,
    );
    // 提示原本只在下一个 connected 事件投递；但判死恰恰常发生在连接已恢复
    // 之后（resumeAll 对在途 turn 保留连接不重建 → 之后可能再无 connected
    // 事件；或 resume 应答 lost 时连接早已在位），提示会一直压在队列里，
    // 结果永久留在远端 transcript。连接已在位就立刻补发一次。
    if (PeerConnectionManager.instance.connectedPeerIds
        .contains(owner.peerId)) {
      scheduleMicrotask(() => _flushReconcileHints(owner.peerId));
    }
  }

  /// 主机的补发帧到达时，本机已经找不到这条 turn 的在途记录。
  ///
  /// 不能把 `content` 直接当新消息插入：同一条回复在远端历史里已经有了，
  /// 直接插会重复；而且没有 channelId 也落不到正确的会话。这里只发一次
  /// 历史对账信号，由聊天页从远端 transcript 补齐。
  void _reconcileOrphanTerminal(
    String requestId,
    Map<String, dynamic> data,
    String? fromPeerId,
  ) {
    final status = data['status'] as String? ?? '';
    if (status != 'done' && status != 'error') return;
    final remoteAgentId = (data['agent_id'] as String? ?? '').trim();
    final peerId = fromPeerId ?? _requestAgents[requestId]?.peerId;
    if (peerId == null || remoteAgentId.isEmpty) return;
    if (!_orphanTerminalSeen.add(requestId)) return;
    if (_orphanTerminalSeen.length > 200) {
      _orphanTerminalSeen.remove(_orphanTerminalSeen.first);
    }
    final key = '$peerId::$remoteAgentId';
    _log.info(
      'orphan terminal frame requestId=$requestId status=$status '
      '→ request history reconcile for $key',
      tag: _tag,
    );
    _reconcileController.add(key);
  }

  /// 重连成功后把该 peer 的 reconcile 提示发出去（聊天页据此触发增量同步）。
  void _flushReconcileHints(String peerId) {
    if (_reconcileNeeded.isEmpty) return;
    for (final key in _reconcileNeeded.toList()) {
      if (!key.startsWith('$peerId::')) continue;
      _reconcileNeeded.remove(key);
      _log.info('reconnected → request history reconcile for $key', tag: _tag);
      _reconcileController.add(key);
    }
  }

  // ── 恢复票据：判死 → 落票据 → 按退避补回 ────────────────────────────────

  /// 落盘结果必须参与「是否可恢复」的判定：写不进去却按可恢复收尾，
  /// 用户既看不到错误消息、原文也没回输入框，进程一退就全丢。
  Future<bool> _persistRecoveryTicket(PeerRecoveryTicket ticket) async {
    final override = debugPersistRecoveryTicketOverride;
    if (override != null) return await override(ticket);
    try {
      await _storage.upsertRecoveryTicket(ticket);
      return true;
    } catch (e) {
      _log.warning(
        'persist recovery ticket ${ticket.requestId} failed: $e',
        tag: _tag,
      );
      return false;
    }
  }

  Future<void> _deleteRecoveryTicket(String requestId) async {
    final override = debugDeleteRecoveryTicketOverride;
    if (override != null) {
      await override(requestId);
      return;
    }
    try {
      await _storage.deleteRecoveryTicket(requestId);
    } catch (e) {
      _log.warning('delete recovery ticket $requestId failed: $e', tag: _tag);
    }
  }

  Future<void> _hydrateRecoveryTickets() async {
    List<PeerRecoveryTicket> rows;
    try {
      rows = await _storage.loadAllRecoveryTickets();
    } catch (e) {
      _log.warning('hydrate recovery tickets failed: $e', tag: _tag);
      return;
    }
    final now = DateTime.now();
    for (final ticket in rows) {
      // 进程重启后内存里没有这条归属，主机补发的交互卡会找不到目标 peer。
      _requestAgents[ticket.requestId] = (
        peerId: ticket.peerId,
        remoteAgentId: ticket.remoteAgentId,
      );
      if (!ticket.isActionable ||
          (ticket.state != kPeerRecoveryStateRecovering &&
              ticket.state != kPeerRecoveryStateFailed)) {
        await _deleteRecoveryTicket(ticket.requestId);
        continue;
      }
      // 降级/旧备份残留，或回复在票据判失败之后才落库：先查本地是否已有
      // 这条助手行。无论 state 是 recovering 还是 failed，命中即按补回成功
      // 收口，否则会一直弹「没能补回」并诱导重复提问。
      var alreadyRecovered = false;
      try {
        alreadyRecovered = await _db
                .getMessageById(peerhistAgentMessageId(ticket.requestId)) !=
            null;
      } catch (_) {}
      if (alreadyRecovered) {
        await _deleteRecoveryTicket(ticket.requestId);
        _recoveryFailures.remove(ticket.requestId);
        _reconcileController
            .add('${ticket.peerId}::${ticket.remoteAgentId}');
        _recoveryController.add(PeerTurnRecoveryEvent(
          PeerTurnRecoveryPhase.recovered,
          ticket,
        ));
        continue;
      }
      if (ticket.isFailed) {
        _recoveryFailures[ticket.requestId] = ticket;
        continue;
      }
      if (isPeerRecoveryTicketExpired(ticket, now: now)) {
        await _markRecoveryFailed(ticket);
        continue;
      }
      // 冷启动后宽限期从本进程第一次「同步成功但 transcript 还没回复」重新
      // 起算：落盘里可能残留上一进程最后一轮同步写下的旧 firstMissAtMs，
      // 直接沿用会在首帧 resume 应答到达前把仍在跑的回合判死。
      _recoveryTickets[ticket.requestId] = ticket.firstMissAtMs > 0
          ? ticket.copyWith(firstMissAtMs: 0)
          : ticket;
    }
    await _trimRecoveryFailures();
    if (_recoveryTickets.isNotEmpty || _recoveryFailures.isNotEmpty) {
      _log.info(
        'hydrated ${_recoveryTickets.length} recovery ticket(s), '
        '${_recoveryFailures.length} failed',
        tag: _tag,
      );
    }
  }

  /// 失败态上限 50 条：裁剪内存的同时删落盘行，否则下次冷启动又 hydrate
  /// 回来重复弹提示。
  Future<void> _trimRecoveryFailures() async {
    if (_recoveryFailures.length <= 50) return;
    final overflow = _recoveryFailures.length - 50;
    for (final key in _recoveryFailures.keys.take(overflow).toList()) {
      _recoveryFailures.remove(key);
      await _deleteRecoveryTicket(key);
    }
  }

  /// 失败态必须落盘：用户没点「回填原文」就杀进程，下次冷启动仍要给入口。
  /// 返回 false 表示写入失败，调用方必须把票据留在待恢复集合里重试。
  Future<bool> _markRecoveryFailed(PeerRecoveryTicket ticket) async {
    final failed = ticket.copyWith(state: kPeerRecoveryStateFailed);
    if (!await _persistRecoveryTicket(failed)) return false;
    _recoveryFailures[ticket.requestId] = failed;
    await _trimRecoveryFailures();
    return true;
  }

  void _startRecoveryDriver() {
    if (_recoveryDriverStarted) return;
    _recoveryDriverStarted = true;
    // 票据自己带 nextAttemptAtMs 退避，定时器只负责按固定节拍扫一遍。
    // 判死/重连/主机补发终态帧都会额外触发一次即时尝试。
    _recoveryTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(_runRecoveryCycle());
    });
    unawaited(_runRecoveryCycle());
  }

  Future<void> _runRecoveryCycle() async {
    if (_recoveryTickets.isEmpty) return;
    for (final requestId in _recoveryTickets.keys.toList()) {
      unawaited(_runRecoveryFor(requestId));
    }
  }

  /// 即时对账：主机终态应答 / 票据复活时立刻跑一轮，不等 5 秒节拍。
  void _kickRecovery(String requestId) {
    final override = debugRecoveryAttemptOverride;
    if (override != null) {
      unawaited(override(requestId));
      return;
    }
    if (_recoveryDriverStarted) unawaited(_runRecoveryFor(requestId));
  }

  Future<void> _runRecoveryFor(String requestId) async {
    final ticket = _recoveryTickets[requestId];
    if (ticket == null ||
        ticket.isFailed ||
        _recoveryInFlight.contains(requestId)) return;
    final now = DateTime.now();
    // TTL 是硬顶，必须无条件生效：主机长期离线时不能让票据永远停在
    // recovering，否则「回填原文」入口永远不出现。
    if (isPeerRecoveryTicketExpired(ticket, now: now)) {
      await _finishRecovery(ticket, recovered: false);
      return;
    }
    if (now.millisecondsSinceEpoch < ticket.nextAttemptAtMs) return;
    if (!_peerIsConnected(ticket.peerId)) return;

    final advanced = ticket.copyWith(
      attempts: ticket.attempts + 1,
      nextAttemptAtMs: now.millisecondsSinceEpoch +
          peerRecoveryRetryDelay(ticket.attempts).inMilliseconds,
    );
    _recoveryTickets[requestId] = advanced;
    unawaited(_persistRecoveryTicket(advanced));
    // 低频重放一次 recovering：期间若有别的 toast 顶掉持久提示，聊天页
    // 会按 owner 重新显示。只放队列里的第一张，避免多张票据互相抢 toast。
    if (advanced.attempts % 10 == 0 &&
        _recoveryTickets.keys.first == requestId) {
      _recoveryController.add(PeerTurnRecoveryEvent(
        PeerTurnRecoveryPhase.recovering,
        advanced,
      ));
    }
    _recoveryInFlight.add(requestId);
    // 用户在这趟尝试的任何一个 await 期间点了本频道的停止：票据会被从
    // 集合移除，或被精确标进 _recoveryCancelled。此处不能把它按
    // advanced/current 重新写回内存或 DB。别用全局代际，会误伤其它频道。
    bool stillValid() =>
        _recoveryTickets.containsKey(requestId) &&
        !_recoveryCancelled.contains(requestId);
    var syncSucceeded = false;
    try {
      _log.info(
        'recovery attempt ${advanced.attempts} requestId=$requestId',
        tag: _tag,
      );
      // 主机侧 turn_resume_frame 是幂等的状态探针；它的应答只用于补交互卡
      // 与诊断，不参与「是否补回」的判定 —— 判死前发出的旧探针可能带回一帧
      // 迟到的 lost，靠它收口会砍掉仍在跑的回合。
      unawaited(_sendRecoveryProbe(advanced));
      // syncSessions 会把重复的 psess_ 壳收敛成 legacy <sid>；票据里的
      // channelId 是发送时的字符串，恢复前按当前 DB 重新解析目标频道，
      // 避免把回复写进一个已被删除/孤儿的 channel。
      final remoteId =
          remoteSessionIdFromChannelId(advanced.channelId) ?? advanced.channelId;
      var targetChannel = advanced.channelId;
      try {
        targetChannel = resolveLocalPeerChannelId(
          remoteId,
          psessExists:
              await _db.getChannelById(syncedPeerChannelId(remoteId)) != null,
          legacyExists: await _db.getChannelById(remoteId) != null,
        );
      } catch (e) {
        _log.warning(
          'resolve recovery channel failed requestId=$requestId: $e',
          tag: _tag,
        );
      }
      if (!stillValid()) return;
      // 会话壳收敛后把票据里的 channelId 也更新成当前有效频道并落盘，
      // 后续回放/停止即使按精确串比较也能命中。
      if (targetChannel != advanced.channelId) {
        // 从内存里的最新票据改写：探针应答可能已在 await 期间更新了
        // hostActive / firstMissAtMs，别用 advanced 把它们覆盖回去。
        final rebased = (_recoveryTickets[requestId] ?? advanced)
            .copyWith(channelId: targetChannel);
        _recoveryTickets[requestId] = rebased;
        unawaited(_persistRecoveryTicket(rebased));
      }
      if (!stillValid()) return;
      try {
        final written = await syncHistory(
          peerId: advanced.peerId,
          remoteAgentId: advanced.remoteAgentId,
          localAgentId: advanced.localAgentId,
          agentName: advanced.agentName,
          channelId: targetChannel,
          userId: advanced.userId,
          userName: advanced.userName,
        );
        syncSucceeded = written >= 0;
      } catch (e) {
        _log.warning(
          'recovery sync failed requestId=$requestId: $e',
          tag: _tag,
        );
      }
      if (!stillValid()) return;
      // 主机把助手消息 id 铸成 peerhist_<requestId>；增量同步落库后这条行
      // 在不在，就是「回复已补回」的判据。幂等，不会插第二条气泡。
      bool recovered = false;
      try {
        recovered = await _db
                .getMessageById(peerhistAgentMessageId(requestId)) !=
            null;
      } catch (e) {
        // 本地库不可用不能当作「远端没有回复」。
        syncSucceeded = false;
        _log.warning('recovery DB lookup failed requestId=$requestId: $e',
            tag: _tag);
      }
      if (!stillValid()) return;
      if (recovered) {
        // 用内存里的最新票据收口：探针应答可能已在 syncHistory 的 await
        // 期间更新过 hostActive / firstMissAtMs / nextAttemptAtMs。
        await _finishRecovery(_recoveryTickets[requestId] ?? advanced,
            recovered: true);
        return;
      }
      // 第一次「同步成功但远端还没有回复」才是宽限期起点；落盘保存，
      // 这样手机离线再久、进程重启也不会把等待时间算错。
      var current = _recoveryTickets[requestId] ?? advanced;
      if (syncSucceeded && current.firstMissAtMs <= 0) {
        current = current.copyWith(firstMissAtMs: now.millisecondsSinceEpoch);
        _recoveryTickets[requestId] = current;
        unawaited(_persistRecoveryTicket(current));
      }
      if (peerRecoveryShouldGiveUp(
        syncSucceeded: syncSucceeded,
        hostActive: current.hostActive,
        now: DateTime.now(),
        firstMissAtMs: current.firstMissAtMs,
      )) {
        await _finishRecovery(current, recovered: false);
      }
    } catch (e) {
      _log.warning(
        'recovery attempt failed requestId=$requestId: $e',
        tag: _tag,
      );
    } finally {
      _recoveryInFlight.remove(requestId);
    }
  }

  Future<void> _sendRecoveryProbe(PeerRecoveryTicket ticket) async {
    final frame = <String, dynamic>{
      'type': 'agent_turn_resume_req',
      'request_id': ticket.requestId,
      'known_content_length': ticket.receivedLength,
    };
    final override = debugSendControlOverride;
    if (override != null) {
      await override(ticket.peerId, frame);
      return;
    }
    await PeerConnectionManager.instance.sendControl(
      ticket.peerId,
      frame,
      waitForReconnect: _controlReconnectWait,
    );
  }

  Future<void> _finishRecovery(
    PeerRecoveryTicket ticket, {
    required bool recovered,
    String reason = '',
  }) async {
    final requestId = ticket.requestId;
    if (!_recoveryTickets.containsKey(requestId)) return;
    // 收口期间登记归属：停止本频道时能精确标记这条票据；停止别的频道
    // 不会命中，也就不会把这条 failed/recovered 静默吞掉。
    _recoveryFinishing[requestId] = ticket.channelId;
    _recoveryTickets.remove(requestId);
    _recoveryInFlight.remove(requestId);
    _handoffCancelled.remove(requestId);
    try {
      bool wasCancelled() => _recoveryCancelled.contains(requestId);
      if (recovered) {
        await _deleteRecoveryTicket(requestId);
        if (wasCancelled()) {
          await _closeCancelledRecovery(requestId, ticket);
          return;
        }
        _recoveryFailures.remove(requestId);
        _log.info('recovery succeeded requestId=$requestId', tag: _tag);
        // 聊天页可能没订阅恢复流，但一定订阅了 reconcileRequests。
        _reconcileController
            .add('${ticket.peerId}::${ticket.remoteAgentId}');
      } else {
        // 失败态落盘，别只放内存：进程被杀后仍要能给用户一次「回填原文」。
        final persisted = await _markRecoveryFailed(ticket);
        if (wasCancelled()) {
          // 停止发生在「票据已从内存移除、failed 行正在落盘」之间：
          // cancel 的两个循环都查不到它，这里补删行、撤提示、发 cancelled。
          await _closeCancelledRecovery(requestId, ticket);
          return;
        }
        if (!persisted) {
          // 写不进去就把票据放回待恢复集合，下一节拍重试；此刻不能发
          // failed 事件，否则用户点了「回填原文」后失败态会随进程消失。
          _recoveryTickets[requestId] = ticket;
          _log.warning(
            'recovery failed-state persist failed requestId=$requestId — '
            'keeping ticket for retry',
            tag: _tag,
          );
          return;
        }
        _log.warning('recovery gave up requestId=$requestId', tag: _tag);
      }
      _recoveryController.add(PeerTurnRecoveryEvent(
        recovered
            ? PeerTurnRecoveryPhase.recovered
            : PeerTurnRecoveryPhase.failed,
        ticket,
        reason: recovered ? '' : reason,
      ));
    } finally {
      _recoveryFinishing.remove(requestId);
      _recoveryCancelled.remove(requestId);
      // 票据已经收口：这张票据的「done 即时对账」名额随之作废，避免
      // 200 条上限淘汰后同名 request_id 的旧帧又触发一次多余对账。
      _recoveryDoneKicked.remove(requestId);
      _recoveryToastAnnounced.remove(requestId);
    }
  }

  Future<void> _closeCancelledRecovery(
    String requestId,
    PeerRecoveryTicket ticket,
  ) async {
    await _deleteRecoveryTicket(requestId);
    _recoveryFailures.remove(requestId);
    _recoveryToastAnnounced.remove(requestId);
    _recoveryController.add(PeerTurnRecoveryEvent(
      PeerTurnRecoveryPhase.cancelled,
      ticket,
    ));
  }

  /// 用户点了「回填原文」并成功回填后才撤掉失败态与落盘记录。
  Future<void> dismissRecoveryFailure(String requestId) async {
    if (!_recoveryFailures.containsKey(requestId)) return;
    _recoveryFailures.remove(requestId);
    await _deleteRecoveryTicket(requestId);
  }

  /// 本地判死但远端可能仍有结果：不写聊天历史，改开一张可持久化的票据。
  /// 先插票据、再删在途行：进程若在两次 DB 操作之间被杀，宁可两行都在
  /// （hydrate 会跳过 in-flight 行），也不能两行都不在。
  Future<void> _failTurnAsRecoverable(
    String requestId,
    _PendingRequest p, {
    required String reason,
    bool closeCards = false,
  }) async {
    _stopCatchUp(p);
    // 服务侧派发 / 带附件 / 无锚点的回合不走恢复票据，沿用普通失败
    // （系统消息 + 原文与附件一起回填输入框）。
    if (!p.allowRecovery) {
      _pending.remove(requestId);
      _clearPersistedTurn(requestId);
      _markReconcileNeeded(requestId);
      // 只有 expired / lost（主机已无活回合）才作废审批卡。看门狗/挂起
      // 超时时主机可能仍在跑、还在等用户答卡，不能提前关掉。
      if (closeCards) _closeCardsOfRequest(requestId, 'turn_ended');
      for (final e in _approvalToRequest.entries.toList()) {
        if (e.value == requestId) _approvalToRequest.remove(e.key);
      }
      if (!p.completer.isCompleted) {
        p.completer
            .completeError(Exception('消息未能送达主机，请重新发送'));
      }
      return;
    }
    _handoffChannels[requestId] = p.channelId;
    bool opened = false;
    // 停止可能发生在进入本函数之前（例如看门狗刚触发、用户已点停止）。
    if (!_handoffCancelled.contains(requestId)) {
      try {
        opened = await _openRecoveryTicket(
          requestId,
          p,
          reason: reason,
          autoStart: false,
        );
      } finally {
        _handoffChannels.remove(requestId);
      }
    } else {
      _handoffChannels.remove(requestId);
    }
    final cancelled = _handoffCancelled.remove(requestId);
    if (cancelled && opened) {
      final ticket = _recoveryTickets.remove(requestId);
      if (ticket != null) {
        await _deleteRecoveryTicket(requestId);
        _recoveryController.add(PeerTurnRecoveryEvent(
          PeerTurnRecoveryPhase.cancelled,
          ticket,
        ));
      }
      opened = false;
    }
    _pending.remove(requestId);
    _persistTimers.remove(requestId)?.cancel();
    if (opened) {
      try {
        await _storage.deleteInflightTurn(requestId);
      } catch (e) {
        _log.warning('clear inflight turn $requestId failed: $e', tag: _tag);
      }
      if (_recoveryDriverStarted) unawaited(_runRecoveryFor(requestId));
    } else {
      _clearPersistedTurn(requestId);
    }
    if (closeCards) {
      _closeCardsOfRequest(requestId, 'turn_ended');
      unawaited(_persistTurnCardsClosed(p, requestId, 'turn_ended'));
    }
    for (final e in _approvalToRequest.entries.toList()) {
      if (e.value == requestId) _approvalToRequest.remove(e.key);
    }
    _markReconcileNeeded(requestId);
    _log.warning(
      'turn judged recoverable requestId=$requestId reason=$reason '
      'opened=$opened',
      tag: 'PeerApproval',
    );
    if (!p.completer.isCompleted) {
      p.completer.completeError(opened
          ? PeerTurnRecoverableException(
              requestId: requestId,
              reason: reason,
            )
          : Exception('消息未能送达主机，请重新发送'));
    }
  }

  /// 返回 false 表示「自愈不成立」，调用方必须退回普通失败
  /// （系统消息 + 回填输入框），否则用户既没有回复也没有任何失败痕迹。
  Future<bool> _openRecoveryTicket(
    String requestId,
    _PendingRequest p, {
    required String reason,
    bool autoStart = true,
  }) async {
    if (requestId.isEmpty) return false;
    if (_recoveryTickets.containsKey(requestId)) return true;
    var prompt = p.promptContent;
    if (prompt.isEmpty && p.userMessageId.isNotEmpty) {
      // 老版本落下的 in-flight 行没有 prompt_content：按用户消息 id 兜底，
      // 别让「回填原文」交回一段空文本。
      try {
        final row = await _db.getMessageById(p.userMessageId);
        prompt = row?['content'] as String? ?? '';
      } catch (_) {}
    }
    final ticket = PeerRecoveryTicket(
      requestId: requestId,
      peerId: p.peerId,
      remoteAgentId: p.remoteAgentId,
      localAgentId: p.localAgentId,
      channelId: p.channelId,
      sessionId: p.sessionId,
      userMessageId: p.userMessageId,
      userId: p.userId,
      userName: p.userName,
      agentName: p.agentName,
      receivedLength: p.receivedLength,
      promptContent: prompt,
      // 跨进程重启后 heardFromHost 是内存态，用已收正文长度 / 累积内容
      // 兜底推定主机曾经活跃，避免长任务被短宽限期提前判死。
      hostActive: p.heardFromHost ||
          p.receivedLength > 0 ||
          p.answerContent.isNotEmpty,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    if (!ticket.isActionable) {
      _log.warning(
        'skip recovery ticket requestId=$requestId: no channel/agent anchor',
        tag: _tag,
      );
      return false;
    }
    if (!await _persistRecoveryTicket(ticket)) return false;
    _recoveryTickets[requestId] = ticket;
    _recoveryFailures.remove(requestId);
    _requestAgents[requestId] = (
      peerId: p.peerId,
      remoteAgentId: p.remoteAgentId,
    );
    _log.info(
      'opened recovery ticket requestId=$requestId reason=$reason',
      tag: _tag,
    );
    _recoveryController.add(PeerTurnRecoveryEvent(
      PeerTurnRecoveryPhase.recovering,
      ticket,
    ));
    if (autoStart && _recoveryDriverStarted) {
      unawaited(_runRecoveryFor(requestId));
    }
    return true;
  }

  /// Shared timeout path: drop the pending entry so late frames are ignored,
  /// tell the remote to abort so its side does not keep running, and fail
  /// the future.
  void _timeoutRequest(
    String requestId,
    String peerId, {
    required bool duringApproval,
    bool duringSuspend = false,
  }) {
    final p = _pending[requestId];
    if (p == null || p.completer.isCompleted) return;
    if (duringSuspend) {
      // 挂起 25h 后本地不再等，但主机侧的 turn 可能已经跑完并保留结果。
      // 不发 cancel（断连期间也到不了）、不写失败消息，交给恢复票据补回。
      _log.warning(
        'chat timeout requestId=$requestId duringSuspend=true — '
        'handing over to recovery ticket',
        tag: 'PeerApproval',
      );
      unawaited(_failTurnAsRecoverable(requestId, p,
          reason: 'suspend_timeout'));
      return;
    }
    _pending.remove(requestId);
    _stopCatchUp(p);
    _clearPersistedTurn(requestId);
    unawaited(PeerConnectionManager.instance.sendControl(peerId, {
      'type': 'agent_cancel',
      'request_id': requestId,
    }));
    for (final entry in _approvalToRequest.entries.toList()) {
      if (entry.value == requestId) {
        _approvalToRequest.remove(entry.key);
      }
    }
    _log.warning(
      'chat timeout requestId=$requestId duringApproval=$duringApproval '
      'duringSuspend=$duringSuspend openApprovals=${p.openApprovals}',
      tag: 'PeerApproval',
    );
    p.completer.completeError(
      TimeoutException(
        duringApproval
            ? '审批等待超时，请重新发送消息'
            : '对端 agent 响应超时（${chatTimeout.inSeconds}s）',
        chatTimeout,
      ),
    );
  }

  // ── 控制消息处理 ───────────────────────────────────────────────────────

  /// 第一次确认这条请求在主机队列里。重复的 ack / 快照不再回调。
  void _noteQueued(_PendingRequest pending) {
    if (pending.queuedOnHost) return;
    pending.queuedOnHost = true;
    final notify = pending.onQueued;
    pending.onQueued = null;
    if (notify == null) return;
    try {
      notify();
    } catch (e) {
      _log.warning('onQueued callback failed: $e', tag: 'PeerAgentClient');
    }
  }

  /// 收到主机帧 → 标记该 turn 已被主机接收，并取消待发的投递探活。
  void _noteHostTurnSignal(Map<String, dynamic> data) {
    final requestId = data['request_id'];
    if (requestId is! String) return;
    final p = _pending[requestId];
    if (p == null) return;
    // 慢轮询期间任何主机业务帧都证明这一轮还活着：顺延截止时刻，别让
    // 「续传应答恰好全丢、但 live chunk 一直在到」的健康回合被交给票据。
    if (p.resumePollDeadline != null) {
      p.resumePollDeadline = DateTime.now().add(_effectiveResumeSlowPollCap);
    }
    if (p.heardFromHost) return;
    p.heardFromHost = true;
    p.deliveryProbeTimer?.cancel();
    p.deliveryProbeTimer = null;
  }

  void _onControl(PeerControlEvent event) {
    if (!_loginFrame(event.type) &&
        !PeerConnectionManager.instance.acceptsBusinessFrom(event.peerId)) {
      return;
    }
    // 主机对某个在途 turn 发出的任何业务帧，都说明它收到了 agent_chat。
    // resume 应答本身就是投递确认的答案，交给 _onTurnResumeResp 处理。
    if (event.type != 'agent_turn_resume_resp') {
      _noteHostTurnSignal(event.data);
    }
    // 帧归属只由 _pending[request_id] 判定（`_onChunk` / `_onMetadata` 里
    // p == null 就记日志并收口）。不再用 mirror 的 generation 判迟到：
    // 状态事件走异步队列可能落后，且主机 epoch 不持久化、重启后从 1
    // 重新发号，任何绝对比较都会误丢本轮开头的 chunk。
    switch (event.type) {
      case 'agent_list_resp':
        unawaited(_onAgentList(event.peerId, event.data));
        break;
      case 'pouch_login_required':
        // 主机重启后不认旧登录。挂着的模型、实例管理、目录浏览请求不会再有回包，
        // 立刻放开，等重新登录后重发。
        _abandonModelFetches();
        _abandonManageAndBrowseOnLoginRequired();
        break;
      case 'agent_chunk':
        _onChunk(event.data);
        break;
      case 'session_ack':
        // 主机裁决回执：queued 的消息排队期间不会有任何帧，标记后让看门狗
        // 跳过 idle 超时；started / 首个 chunk 清除标记；rejected 收口为错误。
        final disposition = event.data['disposition'] as String? ?? '';
        final ackRequestId = event.data['request_id'] as String? ?? '';
        final ackPending = ackRequestId.isEmpty ? null : _pending[ackRequestId];
        if (disposition == 'queued') {
          if (ackPending != null) _noteQueued(ackPending);
        } else if (disposition == 'started') {
          if (ackPending != null) ackPending.queuedOnHost = false;
        } else if (disposition == 'rejected') {
          _onError(<String, dynamic>{
            'request_id': ackRequestId,
            'code': event.data['code'],
            'message': event.data['message'] as String? ?? '主机会话队列已满',
          });
        }
        PouchTurnRelay.instance.onSessionAck(event.data);
        break;
      case 'pouch_turn_event':
        if (event.data['kind'] == 'queue_dropped') {
          final droppedId = event.data['request_id'] as String? ?? '';
          if (droppedId.isNotEmpty) {
            releaseQueuedLocalWaits([droppedId]);
          }
        }
        // 队列 ACK 的随帧快照要记住回执来自哪台配对主机；多主机配对时
        // `hostPeerId` 不能退回「当前连着哪台」猜路由。
        PouchTurnRelay.instance.onEvent(
          event.data,
          sourcePeerId: event.peerId,
        );
        break;
      case 'pouch_file_ack':
        PouchTurnRelay.instance.onFileAck(event.data);
        break;
      case 'pouch_pair_resp':
      case 'pouch_peer_list_resp':
      case 'pouch_peer_remove_resp':
        PouchPairRelay.instance.onResponse(event.data);
        break;
      case 'agent_turn_resume_resp':
        _onTurnResumeResp(event.data, fromPeerId: event.peerId);
        break;
      case 'agent_turn_upstream_reconnecting':
        _onUpstreamReconnecting(event.data);
        break;
      case 'agent_turn_upstream_reconnected':
        _onUpstreamReconnected(event.data);
        break;
      case 'agent_metadata':
        _onMetadata(event.data);
        break;
      case 'agent_done':
        _onDone(event.data);
        break;
      case 'agent_error':
        // H9-4 / H9-9：主机保留卡片、答案没接住。这不是 turn 失败，不能走
        // [_onError]（那会关卡、把在途回合判成错误完成）。
        if (_isDeferredCardError(event.data)) {
          unawaited(_onDeferredCardError(event.data, peerId: event.peerId));
        } else {
          _onError(event.data);
          if (event.data['end_reason'] == 'lost') {
            PouchTurnRelay.instance.onAttachError(event.data);
          }
        }
        break;
      case 'peer_busy':
        // 主机上行队列满或触发限流：按 request_id 通知对应在途回合做退避重发
        // 或立刻报错收口，不再静默挂死到 30 分钟超时。
        _log.warning(
          '主机正忙，已拒收一帧：${event.data['message'] ?? ''} '
          '(requestId=${event.data['request_id'] ?? ''})',
          tag: _tag,
        );
        _onPeerBusy(event.data);
        PouchTurnRelay.instance.onPeerBusy(event.data);
        break;
      case 'agent_approval_req':
        _onApprovalReq(event.peerId, event.data);
        break;
      case 'agent_form_req':
        _onFormReq(event.peerId, event.data);
        break;
      case 'agent_form_deferred':
        unawaited(_onFormDeferred(event.peerId, event.data));
        break;
      case 'agent_interaction_closed':
        _onInteractionClosed(event.data);
        break;
      case 'agent_card_status_resp':
        _onCardStatusResp(event.data);
        break;
      case 'diag_snapshot_resp':
        _onDiagSnapshotResp(event.data);
        break;
      case 'agent_card_resp_ack':
        _onCardRespAck(event.data);
        break;
      case 'cli_execute_req':
        unawaited(_onCliExecuteReq(event.peerId, event.data));
        break;
      case 'cmd.invoke':
        unawaited(_onCmdInvoke(event.peerId, event.data));
        break;
      case 'cmd.result':
        InstructionCommandClient.instance.handleResult(event.data);
        break;
      case 'approval.req':
      case 'approval.closed':
      case 'approval.ack':
        commandApprovals.apply(event.data);
        break;
      case 'agent_commands_resp':
        _onCommandsResp(event.peerId, event.data);
        break;
      case 'agent_meta_changed':
        _onAgentMetaChanged(event);
        break;
      case 'agent_sessions_resp':
        _onSessionsResp(event.peerId, event.data);
        break;
      case 'agent_sessions_digest_resp':
        _onSessionsDigestResp(event.peerId, event.data);
        break;
      case 'agent_session_history_resp':
        _onSessionHistoryResp(event.data);
        break;
      case 'agent_models_resp':
        _onModelsResp(event.data);
        break;
      case 'agent_models_set_resp':
        _onModelsSetResp(event.data);
        break;
      case 'she_model_set_resp':
        _onSheModelSetResp(event.peerId, event.data);
        break;
      case 'she_backend_get_resp':
        _onSheBackendGetResp(event.data);
        break;
      case 'she_backend_set_resp':
        _onSheBackendSetResp(event.peerId, event.data);
        break;
      case 'she_catalog_put_resp':
        _onSheCatalogPutResp(event.data);
        break;
      case 'she_catalog_delete_resp':
        _onSheCatalogDeleteResp(event.data);
        break;
      case 'agent_model_option_set_resp':
        _onModelOptionSetResp(event.data);
        break;
      case 'agent_modes_resp':
        _onModesResp(event.data);
        break;
      case 'agent_modes_set_resp':
        _onModesSetResp(event.data);
        break;
      case 'agent_client_sessions_sync_set_resp':
        _onClientSessionsSyncSetResp(event.data);
        break;
      case 'agent_session_open_resp':
        _completeHostEmpty(_pendingHostSessionOpen, event.data);
        break;
      case 'agent_session_drop_resp':
        _completeHostEmpty(_pendingHostSessionDrop, event.data);
        break;
      case 'agent_session_delete_resp':
        _completeHostEmpty(_pendingHostSessionDelete, event.data);
        break;
      case 'agent_soul_resp':
        _onSoulResp(event.data);
        break;
      case 'agent_soul_set_resp':
        _onSoulSetResp(event.data);
        break;
      case 'agent_resume_get_resp':
        _onResumeResp(event.data);
        break;
      case 'agent_resume_set_resp':
      case 'agent_resume_rebuild_resp':
        _onResumeSetResp(event.data);
        break;
      case 'agent_memory_resp':
        _onMemoryResp(event.data);
        break;
      case 'agent_manage_resp':
        _onManageResp(event.data);
        break;
      case 'fs_browse_resp':
        _onFsBrowseResp(event.data);
        break;
      case 'engine_status_resp':
        _onEngineStatusResp(event.data);
        break;
      case 'engine_control_resp':
        _onEngineControlResp(event.data);
        break;
      case 'agent_file_ack':
        _onFileAck(event.data);
        break;
      case 'agent_file_error':
        _onFileError(event.data);
        break;
    }
  }

  void _onFileAck(Map<String, dynamic> data) {
    final fileId = data['file_id'] as String?;
    if (fileId == null) return;
    final pending = _pendingFilePushes[fileId];
    if (pending == null) return;
    final ok = data['ok'] != false;
    final stage = data['stage'] as String? ?? 'end';
    final error = data['error'] as String? ?? '附件推送被对端拒绝';
    final storeUri = data['pouch_uri'] as String?;

    void failBegin() {
      if (!pending.begin.isCompleted) {
        pending.begin.completeError(Exception(error));
      }
    }

    void failEnd() {
      if (!pending.end.isCompleted) {
        pending.end.completeError(Exception(error));
      }
    }

    void succeedBegin() {
      if (!pending.begin.isCompleted) pending.begin.complete();
    }

    void succeedEnd([String? uri]) {
      if (!pending.end.isCompleted) pending.end.complete(uri);
    }

    if (stage == 'begin') {
      if (ok) {
        succeedBegin();
      } else {
        failBegin();
        failEnd();
        _pendingFilePushes.remove(fileId);
      }
      return;
    }

    // stage == end (or legacy ack without stage)
    if (ok) {
      // If begin was skipped somehow, still unblock it.
      succeedBegin();
      succeedEnd(storeUri);
    } else {
      failBegin();
      failEnd();
      _pendingFilePushes.remove(fileId);
    }
  }

  void _onFileError(Map<String, dynamic> data) {
    final fileId = data['file_id'] as String?;
    if (fileId == null) return;
    final pending = _pendingFilePushes.remove(fileId);
    if (pending == null) return;
    final err = Exception(data['message'] as String? ?? '附件推送失败');
    if (!pending.begin.isCompleted) pending.begin.completeError(err);
    if (!pending.end.isCompleted) pending.end.completeError(err);
  }

  Duration get _metaListTimeout =>
      debugMetaFetchTimeoutOverride ?? const Duration(seconds: 15);

  Future<bool> _sendMetaControl(String peerId, Map<String, dynamic> json) {
    final send =
        debugSendControlOverride ?? PeerConnectionManager.instance.sendControl;
    return send(peerId, json);
  }

  /// 从没缓存过返回 null；空列表表示对端明确不支持。
  Future<PeerModelsList?> cachedModels(String localAgentId) =>
      _readCachedModels(localAgentId);

  Future<PeerModesList?> cachedModes(String localAgentId) =>
      _readCachedModes(localAgentId);

  Future<PeerSoulInfo?> cachedSoul(String localAgentId) =>
      _readCachedSoul(localAgentId);

  /// 新建或打开空会话时提前通知主机后台拉起 ACP 引擎子进程并预热 `session/new`，
  /// 用户输入完首条消息点击发送时即可直接命中热会话。
  Future<void> warmSession({
    required RemoteAgent agent,
    required String channelId,
  }) async {
    if (!agent.isPeerAgent || relaysHostSheTurn(agent)) return;
    final peerId = agent.sourcePeerId;
    final remoteAgentId = agent.remoteAgentId;
    if (peerId == null ||
        peerId.isEmpty ||
        remoteAgentId == null ||
        remoteAgentId.isEmpty) {
      return;
    }
    if (!_peerIsConnected(peerId)) return;
    final sessionId = hostSessionIdForChannel(channelId);
    if (sessionId.isEmpty) return;
    // 重新发起预热：清掉上一次的 ready，等主机回 agent.warm_ready。
    WarmReadyRegistry.instance.clear(remoteAgentId, sessionId);
    try {
      await _sendMetaControl(peerId, {
        'type': 'agent_session_warm',
        'agent_id': remoteAgentId,
        'session_id': sessionId,
      });
    } catch (_) {}
  }

  /// 把刚建的空会话登记到主机。成功后其他已登录客户端会收到名单变化。
  Future<bool> openHostSession({
    required RemoteAgent agent,
    required String channelId,
  }) {
    final peerId = agent.sourcePeerId;
    final remoteAgentId = agent.remoteAgentId;
    if (!agent.isPeerAgent ||
        peerId == null ||
        peerId.isEmpty ||
        remoteAgentId == null ||
        remoteAgentId.isEmpty) {
      return Future<bool>.value(false);
    }
    final sessionId = hostSessionIdForChannel(channelId);
    if (!_plainHostSessionId(sessionId)) return Future<bool>.value(false);
    final key = '$peerId::$remoteAgentId::$sessionId';
    final existing = _hostEmptyOpens[key];
    if (existing != null) return existing;
    final future = _openHostSession(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      channelId: channelId,
      sessionId: sessionId,
    );
    _hostEmptyOpens[key] = future;
    return future.whenComplete(() => _hostEmptyOpens.remove(key));
  }

  Future<bool> _openHostSession({
    required String peerId,
    required String remoteAgentId,
    required String channelId,
    required String sessionId,
  }) async {
    if (!_peerIsConnected(peerId)) return false;
    final requestId = _uuid.v4();
    final completer = Completer<Map<String, dynamic>>();
    _pendingHostSessionOpen[requestId] = completer;
    final sent = await _sendMetaControl(peerId, {
      'type': 'agent_session_open_req',
      'request_id': requestId,
      'agent_id': remoteAgentId,
      'session_id': sessionId,
    });
    if (!sent) {
      _pendingHostSessionOpen.remove(requestId);
      return false;
    }
    final data =
        await _hostEmptyAck(_pendingHostSessionOpen, requestId, completer);
    if (data['ok'] != true) return false;
    ChatService().forgetFreshLocalChannel(channelId);
    _recentlyOpenedHostSessions[channelId] = DateTime.now();
    return true;
  }

  /// 本机要丢掉一条空会话时，先请主机删。主机上已经有消息就留下。
  Future<HostEmptySessionResult> dropHostSession({
    required RemoteAgent agent,
    required String channelId,
  }) async {
    final peerId = agent.sourcePeerId;
    final remoteAgentId = agent.remoteAgentId;
    if (!agent.isPeerAgent ||
        peerId == null ||
        peerId.isEmpty ||
        remoteAgentId == null ||
        remoteAgentId.isEmpty) {
      return HostEmptySessionResult.absent;
    }
    final sessionId = hostSessionIdForChannel(channelId);
    if (!_plainHostSessionId(sessionId)) return HostEmptySessionResult.absent;
    final key = '$peerId::$remoteAgentId::$sessionId';
    final opening = _hostEmptyOpens[key];
    if (opening != null) {
      final opened = await opening;
      if (!opened) return HostEmptySessionResult.absent;
    } else if (ChatService().isFreshLocalChannel(channelId)) {
      return HostEmptySessionResult.absent;
    }
    if (!_peerIsConnected(peerId)) return HostEmptySessionResult.failed;
    final requestId = _uuid.v4();
    final completer = Completer<Map<String, dynamic>>();
    _pendingHostSessionDrop[requestId] = completer;
    final sent = await _sendMetaControl(peerId, {
      'type': 'agent_session_drop_req',
      'request_id': requestId,
      'agent_id': remoteAgentId,
      'session_id': sessionId,
    });
    if (!sent) {
      _pendingHostSessionDrop.remove(requestId);
      return HostEmptySessionResult.failed;
    }
    final data =
        await _hostEmptyAck(_pendingHostSessionDrop, requestId, completer);
    if (data['ok'] == true) {
      return data['removed'] == true
          ? HostEmptySessionResult.removed
          : HostEmptySessionResult.absent;
    }
    if (data['error'] == 'not_empty') return HostEmptySessionResult.notEmpty;
    return HostEmptySessionResult.failed;
  }

  /// 用户删除会话：请主机按权威数据删／归档。
  ///
  /// 主机连不上时返回 [HostSessionDeleteResult.failed]，调用方不要动本地数据，
  /// 否则下一轮名单同步又会把它建回来。
  Future<HostSessionDeleteResult> deleteHostSession({
    required RemoteAgent agent,
    required String channelId,
  }) async {
    final peerId = agent.sourcePeerId;
    final remoteAgentId = agent.remoteAgentId;
    if (!agent.isPeerAgent ||
        peerId == null ||
        peerId.isEmpty ||
        remoteAgentId == null ||
        remoteAgentId.isEmpty) {
      return HostSessionDeleteResult.absent;
    }
    final sessionId = hostSessionIdForChannel(channelId);
    if (!_plainHostSessionId(sessionId)) {
      return HostSessionDeleteResult.absent;
    }
    final key = '$peerId::$remoteAgentId::$sessionId';
    final opening = _hostEmptyOpens[key];
    if (opening != null) {
      final opened = await opening;
      if (!opened) return HostSessionDeleteResult.absent;
    } else if (ChatService().isFreshLocalChannel(channelId)) {
      // 本机刚建、还没登记到主机，离线也能删。
      return HostSessionDeleteResult.absent;
    }
    if (!_peerIsConnected(peerId)) return HostSessionDeleteResult.failed;
    final requestId = _uuid.v4();
    final completer = Completer<Map<String, dynamic>>();
    _pendingHostSessionDelete[requestId] = completer;
    final sent = await _sendMetaControl(peerId, {
      'type': 'agent_session_delete_req',
      'request_id': requestId,
      'agent_id': remoteAgentId,
      'session_id': sessionId,
    });
    if (!sent) {
      _pendingHostSessionDelete.remove(requestId);
      return HostSessionDeleteResult.failed;
    }
    final data = await _hostEmptyAck(
      _pendingHostSessionDelete,
      requestId,
      completer,
    );
    if (data['ok'] != true) return HostSessionDeleteResult.failed;
    _recentlyOpenedHostSessions.remove(channelId);
    if (data['removed'] == true) return HostSessionDeleteResult.removed;
    if (data['archived'] == true) return HostSessionDeleteResult.archived;
    return HostSessionDeleteResult.absent;
  }

  bool _plainHostSessionId(String id) {
    if (id.isEmpty || id.length > 120) return false;
    return RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(id);
  }

  void _completeHostEmpty(
    Map<String, Completer<Map<String, dynamic>>> pending,
    Map<String, dynamic> data,
  ) {
    final requestId = data['request_id']?.toString();
    if (requestId == null || requestId.isEmpty) return;
    final completer = pending.remove(requestId);
    if (completer != null && !completer.isCompleted) {
      completer.complete(data);
    }
  }

  Future<Map<String, dynamic>> _hostEmptyAck(
    Map<String, Completer<Map<String, dynamic>>> pending,
    String requestId,
    Completer<Map<String, dynamic>> completer,
  ) async {
    try {
      return await completer.future.timeout(const Duration(seconds: 5));
    } catch (_) {
      pending.remove(requestId);
      return const {};
    }
  }

  /// Fetch upstream model options (`agent.models.list` relay). Returns empty
  /// list on failure/timeout. [sessionId] is the bare remote session id when
  /// scoping to a synced session; omit for the agent default.
  ///
  /// 缓存只记 agent 级。Hub 目前忽略请求里的 session_id。
  Future<PeerModelsList> fetchModels({
    required String peerId,
    required String remoteAgentId,
    String? sessionId,
  }) async {
    final outcome = await fetchModelsResult(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      sessionId: sessionId,
    );
    return outcome.list;
  }

  /// 与 [fetchModels] 相同，但用 [completed] 区分「对端回答了」和超时 / 没发出。
  Future<({PeerModelsList list, bool completed})> fetchModelsResult({
    required String peerId,
    required String remoteAgentId,
    String? sessionId,
  }) async {
    final existing = _pendingModels[remoteAgentId];
    if (existing != null) {
      try {
        final list = await existing.future.timeout(_metaListTimeout);
        return (list: list, completed: true);
      } on TimeoutException {
        return (list: const PeerModelsList(models: []), completed: false);
      } catch (_) {
        return (list: const PeerModelsList(models: []), completed: false);
      }
    }
    final completer = Completer<PeerModelsList>();
    _pendingModels[remoteAgentId] = completer;
    final payload = <String, dynamic>{
      'type': 'agent_models_req',
      'agent_id': remoteAgentId,
    };
    if (sessionId != null && sessionId.isNotEmpty) {
      payload['session_id'] = sessionId;
    }
    final sent = await _sendMetaControl(peerId, payload);
    if (!sent) {
      if (identical(_pendingModels[remoteAgentId], completer)) {
        _pendingModels.remove(remoteAgentId);
      }
      return (list: const PeerModelsList(models: []), completed: false);
    }
    try {
      final list = await completer.future.timeout(_metaListTimeout);
      return (list: list, completed: true);
    } on TimeoutException {
      if (identical(_pendingModels[remoteAgentId], completer)) {
        _pendingModels.remove(remoteAgentId);
      }
      return (list: const PeerModelsList(models: []), completed: false);
    } catch (_) {
      if (identical(_pendingModels[remoteAgentId], completer)) {
        _pendingModels.remove(remoteAgentId);
      }
      return (list: const PeerModelsList(models: []), completed: false);
    }
  }

  /// 登录失效时，进行中的模型请求不会再收到回包。
  void _abandonModelFetches() {
    final pending = _pendingModels.values.toList();
    _pendingModels.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('pouch_login_required'));
      }
    }
  }

  /// 登录失效时，进行中的实例管理与目录浏览请求已被主机拦下，立刻以
  /// `login_required` 结束单次等待，交由外层等待重登后自动补发一次。
  void _abandonManageAndBrowseOnLoginRequired() {
    final manage = _pendingManage.values.toList();
    _pendingManage.clear();
    for (final completer in manage) {
      if (!completer.isCompleted) {
        completer.complete(const PeerAgentManageResult(
          ok: false,
          error: 'login_required',
          code: 'login_required',
        ));
      }
    }
    final browse = _pendingFsBrowse.values.toList();
    _pendingFsBrowse.clear();
    for (final completer in browse) {
      if (!completer.isCompleted) {
        completer.complete(const PeerFsBrowseResult(
          ok: false,
          error: 'login_required',
          code: 'login_required',
        ));
      }
    }
    final statuses = _pendingEngineStatus.values.toList();
    _pendingEngineStatus.clear();
    for (final completer in statuses) {
      if (!completer.isCompleted) {
        completer.complete(const PeerEngineStatusResult(
          ok: false,
          error: 'login_required',
          code: 'login_required',
        ));
      }
    }
    final controls = _pendingEngineControl.values.toList();
    _pendingEngineControl.clear();
    for (final completer in controls) {
      if (!completer.isCompleted) {
        completer.complete(const PeerEngineControlResult(
          ok: false,
          error: 'login_required',
          code: 'login_required',
        ));
      }
    }
  }

  void _onModelsResp(Map<String, dynamic> data) {
    final remoteId = data['agent_id'] as String?;
    if (remoteId == null) return;
    final list = _parseModelsData(data);
    if (_isAgentLevelMeta(data)) {
      _rememberModels(remoteId, list, rev: _nonEmpty(data['rev']));
    }
    final completer = _pendingModels.remove(remoteId);
    if (completer != null && !completer.isCompleted) completer.complete(list);
  }

  /// 把惜宝的主模型写到 Hub。密钥只在这一帧里走，不进本机 metadata。
  Future<bool> setSheModel({
    required String peerId,
    String model = '',
    String baseUrl = '',
    String apiKey = '',
    String catalogId = '',
  }) async {
    final requestId = _uuid.v4();
    final completer = Completer<bool>();
    _pendingSheModel[requestId] = completer;
    final sent = await _sendMetaControl(peerId, {
      'type': 'she_model_set_req',
      'request_id': requestId,
      if (catalogId.isNotEmpty) 'catalog_id': catalogId,
      'model': model,
      'base_url': baseUrl,
      'api_key': apiKey,
    });
    if (!sent) {
      _pendingSheModel.remove(requestId);
      return false;
    }
    return completer.future.timeout(const Duration(seconds: 15), onTimeout: () {
      _pendingSheModel.remove(requestId);
      return false;
    });
  }

  /// 查询主机惜宝的大脑配置（auto / api / engine）、当前生效后端与候选本机引擎列表。
  Future<SheBackendState?> getSheBackend({required String peerId}) async {
    final requestId = _uuid.v4();
    final completer = Completer<SheBackendState?>();
    _pendingSheBackendGet[requestId] = completer;
    final sent = await _sendMetaControl(peerId, {
      'type': 'she_backend_get_req',
      'request_id': requestId,
    });
    if (!sent) {
      _pendingSheBackendGet.remove(requestId);
      return null;
    }
    return completer.future.timeout(const Duration(seconds: 10), onTimeout: () {
      _pendingSheBackendGet.remove(requestId);
      return null;
    });
  }

  /// 切换主机惜宝的大脑模式（auto / api / engine）或指定本机引擎。
  Future<({bool ok, String error, SheBackendState? state})> setSheBackend({
    required String peerId,
    required String mode,
    String? engineId,
    String? engineModel,
  }) async {
    final requestId = _uuid.v4();
    final completer =
        Completer<({bool ok, String error, SheBackendState? state})>();
    _pendingSheBackendSet[requestId] = completer;
    final sent = await _sendMetaControl(peerId, {
      'type': 'she_backend_set_req',
      'request_id': requestId,
      'mode': mode,
      if (engineId != null && engineId.trim().isNotEmpty)
        'engine_id': engineId.trim(),
      if (engineModel != null && engineModel.trim().isNotEmpty)
        'engine_model': engineModel.trim(),
    });
    if (!sent) {
      _pendingSheBackendSet.remove(requestId);
      return (ok: false, error: '主机未连接', state: null);
    }
    return completer.future.timeout(const Duration(seconds: 15), onTimeout: () {
      _pendingSheBackendSet.remove(requestId);
      return (ok: false, error: '请求超时', state: null);
    });
  }

  /// 把一条模型写进储物袋名单。密钥留在主机上，响应里不带回。
  ///
  /// [apiKey] 空着时，主机保留同一条模型已有的密钥；同一地址上别的模型
  /// 已有密钥时，新条目也沿用那一把。
  Future<bool> putSheCatalog({
    required String peerId,
    required String displayName,
    required String model,
    required String baseUrl,
    required String apiKey,
    bool select = false,
    String id = '',
  }) async {
    final requestId = _uuid.v4();
    final completer = Completer<bool>();
    _pendingSheCatalog[requestId] = completer;
    final sent = await _sendMetaControl(peerId, {
      'type': 'she_catalog_put_req',
      'request_id': requestId,
      if (id.isNotEmpty) 'id': id,
      'display_name': displayName,
      'model': model,
      'base_url': baseUrl,
      'api_key': apiKey,
      if (select) 'select': true,
    });
    if (!sent) {
      _pendingSheCatalog.remove(requestId);
      return false;
    }
    return completer.future.timeout(const Duration(seconds: 15), onTimeout: () {
      _pendingSheCatalog.remove(requestId);
      return false;
    });
  }

  /// 从储物袋名单里删掉一条。
  ///
  /// 主机拒绝时（例如它是惜宝当前在用的模型）返回 `ok: false` 和原因；
  /// 超时 / 没发出只说明这一端没等到回包。
  Future<({bool ok, String error})> deleteSheCatalog({
    required String peerId,
    required String id,
  }) async {
    final requestId = _uuid.v4();
    final completer = Completer<({bool ok, String error})>();
    _pendingSheCatalogDelete[requestId] = completer;
    final sent = await _sendMetaControl(peerId, {
      'type': 'she_catalog_delete_req',
      'request_id': requestId,
      'id': id,
    });
    if (!sent) {
      _pendingSheCatalogDelete.remove(requestId);
      return (ok: false, error: '');
    }
    return completer.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () {
        _pendingSheCatalogDelete.remove(requestId);
        return (ok: false, error: '');
      },
    );
  }

  void _onSheCatalogPutResp(Map<String, dynamic> data) {
    final requestId = data['request_id']?.toString() ?? '';
    final completer = _pendingSheCatalog.remove(requestId);
    if (completer != null && !completer.isCompleted) {
      completer.complete(data['ok'] == true);
    }
  }

  void _onSheCatalogDeleteResp(Map<String, dynamic> data) {
    final requestId = data['request_id']?.toString() ?? '';
    final completer = _pendingSheCatalogDelete.remove(requestId);
    if (completer == null || completer.isCompleted) return;
    completer.complete((
      ok: data['ok'] == true,
      error: (data['error'] as String?)?.trim() ?? '',
    ));
  }

  void _onSheModelSetResp(String peerId, Map<String, dynamic> data) {
    final requestId = data['request_id']?.toString() ?? '';
    final completer = _pendingSheModel.remove(requestId);
    final ok = data['ok'] == true;
    unawaited(() async {
      if (ok) await _rememberHostSheModel(peerId, data);
      if (completer != null && !completer.isCompleted) {
        completer.complete(ok);
      }
    }());
  }

  void _onSheBackendGetResp(Map<String, dynamic> data) {
    final requestId = data['request_id']?.toString() ?? '';
    final completer = _pendingSheBackendGet.remove(requestId);
    if (completer == null || completer.isCompleted) return;
    if (data['ok'] != true) {
      completer.complete(null);
      return;
    }
    completer.complete(SheBackendState.fromJson(data));
  }

  void _onSheBackendSetResp(String peerId, Map<String, dynamic> data) {
    final requestId = data['request_id']?.toString() ?? '';
    final completer = _pendingSheBackendSet.remove(requestId);
    final ok = data['ok'] == true;
    final error = (data['error'] as String?)?.trim() ?? '';
    final state = ok ? SheBackendState.fromJson(data) : null;
    unawaited(() async {
      if (ok && state != null) {
        await _rememberHostSheBackend(peerId, state);
      }
      if (completer != null && !completer.isCompleted) {
        completer.complete((ok: ok, error: error, state: state));
      }
    }());
  }

  Future<void> _rememberHostSheBackend(
    String peerId,
    SheBackendState state,
  ) async {
    final existing = await _db.getRemoteAgentByEndpoint(
      'peer://$peerId/${SheService.sheId}',
    );
    if (existing == null) return;
    final metadata = Map<String, dynamic>.from(existing.metadata);
    final effective = state.effective;
    final kind = effective['kind'] as String? ?? 'unconfigured';
    final ready = kind == 'api' || kind == 'engine';
    applyHostSheModelMetadata(metadata, {
      'has_main_model': ready,
      'model': kind == 'api'
          ? effective['model']
          : (effective['engine_model'] ?? effective['engine_id']),
      'base_url': kind == 'api' ? effective['base_url'] : null,
      'backend': effective,
    });
    await _db.updateRemoteAgent(
      existing.copyWith(
        metadata: metadata,
        status: ready ? AgentStatus.online : AgentStatus.offline,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    PeerConnectionManager.instance.notifyPeerListChanged();
    // 切换大脑或换引擎后立即刷新惜宝模型列表，让聊天页模型选择器同步展示新后端的可用模型。
    unawaited(fetchModels(peerId: peerId, remoteAgentId: SheService.sheId));
  }

  Future<void> _rememberHostSheModel(
    String peerId,
    Map<String, dynamic> data,
  ) async {
    final existing = await _db.getRemoteAgentByEndpoint(
      'peer://$peerId/${SheService.sheId}',
    );
    if (existing == null) return;
    final prevBackend = existing.metadata['she_backend'];
    final prevKind = prevBackend is Map ? prevBackend['kind'] : null;
    final prevEngine = prevBackend is Map ? prevBackend['engine_id'] : null;
    final metadata = Map<String, dynamic>.from(existing.metadata);
    applyHostSheModelMetadata(metadata, data);
    await _db.updateRemoteAgent(
      existing.copyWith(
        metadata: metadata,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    PeerConnectionManager.instance.notifyPeerListChanged();
    final nextBackend = metadata['she_backend'];
    final nextKind = nextBackend is Map ? nextBackend['kind'] : null;
    final nextEngine = nextBackend is Map ? nextBackend['engine_id'] : null;
    if (prevKind != nextKind || prevEngine != nextEngine) {
      unawaited(fetchModels(peerId: peerId, remoteAgentId: SheService.sheId));
    }
  }

  /// Switch the upstream model (`agent.models.setCurrent` relay).
  Future<bool> setModel({
    required String peerId,
    required String remoteAgentId,
    required String model,
    String? sessionId,
  }) async {
    final result = await setModelResult(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      model: model,
      sessionId: sessionId,
    );
    return result.ok;
  }

  /// 与 [setModel] 相同，但带回 Hub 的 `error`（例如 `not_switchable`）。
  Future<({bool ok, String? error})> setModelResult({
    required String peerId,
    required String remoteAgentId,
    required String model,
    String? sessionId,
  }) async {
    final key = '$remoteAgentId::$model';
    final existing = _pendingModelSet[key];
    if (existing != null) return existing.future;
    final completer = Completer<({bool ok, String? error})>();
    _pendingModelSet[key] = completer;
    final payload = <String, dynamic>{
      'type': 'agent_models_set_req',
      'agent_id': remoteAgentId,
      'model': model,
    };
    if (sessionId != null && sessionId.isNotEmpty) {
      payload['session_id'] = sessionId;
    }
    final sent = await _sendMetaControl(peerId, payload);
    if (!sent) {
      _pendingModelSet.remove(key);
      return (ok: false, error: null);
    }
    return completer.future.timeout(const Duration(seconds: 15), onTimeout: () {
      _pendingModelSet.remove(key);
      return (ok: false, error: null);
    });
  }

  void _onModelsSetResp(Map<String, dynamic> data) {
    final remoteId = data['agent_id'] as String?;
    final model = data['model'] as String?;
    if (remoteId == null || model == null) return;
    final ok = data['ok'] == true;
    final error = _nonEmpty(data['error']);
    final completer = _pendingModelSet.remove('$remoteId::$model');
    if (completer != null && !completer.isCompleted) {
      completer.complete((ok: ok, error: error));
    }
    if (ok) {
      _patchCachedCurrent(remoteId, PeerAgentMetaKind.models, model);
    } else if (error == 'not_switchable') {
      _patchCachedSwitchable(remoteId, PeerAgentMetaKind.models, false);
    }
  }

  /// 设置 Agent 级模型参数（目前只有 Cursor 的 `fast`）。
  /// [value] 为 `true` / `false`，空字符串表示清掉覆盖、回到模型默认值。
  Future<({bool ok, String? error})> setModelOptionResult({
    required String peerId,
    required String remoteAgentId,
    required String option,
    required String value,
    String? sessionId,
  }) async {
    final key = '$remoteAgentId::$option';
    final existing = _pendingModelOptionSet[key];
    if (existing != null) return existing.future;
    final completer = Completer<({bool ok, String? error})>();
    _pendingModelOptionSet[key] = completer;
    final payload = <String, dynamic>{
      'type': 'agent_model_option_set_req',
      'agent_id': remoteAgentId,
      'option': option,
      'value': value,
    };
    if (sessionId != null && sessionId.isNotEmpty) {
      payload['session_id'] = sessionId;
    }
    final sent = await _sendMetaControl(peerId, payload);
    if (!sent) {
      _pendingModelOptionSet.remove(key);
      return (ok: false, error: null);
    }
    return completer.future.timeout(const Duration(seconds: 15), onTimeout: () {
      _pendingModelOptionSet.remove(key);
      return (ok: false, error: null);
    });
  }

  void _onModelOptionSetResp(Map<String, dynamic> data) {
    final remoteId = data['agent_id'] as String?;
    final option = data['option'] as String?;
    if (remoteId == null || option == null || option.isEmpty) return;
    final rawValue = data['value'];
    final value = rawValue is String ? rawValue : '';
    final ok = data['ok'] == true;
    final error = _nonEmpty(data['error']);
    final completer = _pendingModelOptionSet.remove('$remoteId::$option');
    if (completer != null && !completer.isCompleted) {
      completer.complete((ok: ok, error: error));
    }
    if (ok) _patchCachedOptionValue(remoteId, option, value);
  }

  /// Fetch upstream session modes (`agent.modes.list` relay). Returns empty
  /// list on failure/timeout. [sessionId] scopes to a synced session.
  Future<PeerModesList> fetchModes({
    required String peerId,
    required String remoteAgentId,
    String? sessionId,
  }) async {
    final outcome = await fetchModesResult(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      sessionId: sessionId,
    );
    return outcome.list;
  }

  /// 与 [fetchModes] 相同，但用 [completed] 区分「对端回答了」和超时 / 没发出。
  Future<({PeerModesList list, bool completed})> fetchModesResult({
    required String peerId,
    required String remoteAgentId,
    String? sessionId,
  }) async {
    final existing = _pendingModes[remoteAgentId];
    if (existing != null) {
      try {
        final list = await existing.future.timeout(_metaListTimeout);
        return (list: list, completed: true);
      } on TimeoutException {
        return (list: const PeerModesList(modes: []), completed: false);
      }
    }
    final completer = Completer<PeerModesList>();
    _pendingModes[remoteAgentId] = completer;
    final payload = <String, dynamic>{
      'type': 'agent_modes_req',
      'agent_id': remoteAgentId,
    };
    if (sessionId != null && sessionId.isNotEmpty) {
      payload['session_id'] = sessionId;
    }
    final sent = await _sendMetaControl(peerId, payload);
    if (!sent) {
      if (identical(_pendingModes[remoteAgentId], completer)) {
        _pendingModes.remove(remoteAgentId);
      }
      return (list: const PeerModesList(modes: []), completed: false);
    }
    try {
      final list = await completer.future.timeout(_metaListTimeout);
      return (list: list, completed: true);
    } on TimeoutException {
      if (identical(_pendingModes[remoteAgentId], completer)) {
        _pendingModes.remove(remoteAgentId);
      }
      return (list: const PeerModesList(modes: []), completed: false);
    }
  }

  void _onModesResp(Map<String, dynamic> data) {
    final remoteId = data['agent_id'] as String?;
    if (remoteId == null) return;
    final list = _parseModesData(data);
    if (_isAgentLevelMeta(data)) {
      _rememberModes(remoteId, list, rev: _nonEmpty(data['rev']));
    }
    final completer = _pendingModes.remove(remoteId);
    if (completer != null && !completer.isCompleted) completer.complete(list);
  }

  /// Switch the upstream session mode (`agent.modes.setCurrent` relay).
  Future<bool> setMode({
    required String peerId,
    required String remoteAgentId,
    required String mode,
    String? sessionId,
  }) async {
    final result = await setModeResult(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      mode: mode,
      sessionId: sessionId,
    );
    return result.ok;
  }

  /// 与 [setMode] 相同，但带回 Hub 的 `error`（例如 `unknown_mode`）。
  Future<({bool ok, String? error})> setModeResult({
    required String peerId,
    required String remoteAgentId,
    required String mode,
    String? sessionId,
  }) async {
    final key = '$remoteAgentId::$mode';
    final existing = _pendingModeSet[key];
    if (existing != null) return existing.future;
    final completer = Completer<({bool ok, String? error})>();
    _pendingModeSet[key] = completer;
    final payload = <String, dynamic>{
      'type': 'agent_modes_set_req',
      'agent_id': remoteAgentId,
      'mode': mode,
    };
    if (sessionId != null && sessionId.isNotEmpty) {
      payload['session_id'] = sessionId;
    }
    final sent = await _sendMetaControl(peerId, payload);
    if (!sent) {
      _pendingModeSet.remove(key);
      return (ok: false, error: null);
    }
    return completer.future.timeout(const Duration(seconds: 15), onTimeout: () {
      _pendingModeSet.remove(key);
      return (ok: false, error: null);
    });
  }

  void _onModesSetResp(Map<String, dynamic> data) {
    final remoteId = data['agent_id'] as String?;
    final mode = data['mode'] as String?;
    if (remoteId == null || mode == null) return;
    final ok = data['ok'] == true;
    final error = _nonEmpty(data['error']);
    final completer = _pendingModeSet.remove('$remoteId::$mode');
    if (completer != null && !completer.isCompleted) {
      completer.complete((ok: ok, error: error));
    }
    if (ok) _patchCachedCurrent(remoteId, PeerAgentMetaKind.modes, mode);
  }

  /// 把「同步官方终端 / IDE 会话」写到主机。成功后主机广播给其他已登录客户端。
  Future<bool> setClientSessionsSync({
    required String peerId,
    required String remoteAgentId,
    required String localAgentId,
    required bool enabled,
  }) async {
    final requestId = _uuid.v4();
    final completer = Completer<bool>();
    _pendingClientSyncSet[requestId] = completer;
    final sent = await _sendMetaControl(peerId, {
      'type': 'agent_client_sessions_sync_set_req',
      'request_id': requestId,
      'agent_id': remoteAgentId,
      'enabled': enabled,
    });
    if (!sent) {
      _pendingClientSyncSet.remove(requestId);
      return false;
    }
    final ok = await completer.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () {
        _pendingClientSyncSet.remove(requestId);
        return false;
      },
    );
    if (!ok) return false;
    await _applyClientSessionsSync(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      localAgentId: localAgentId,
      enabled: enabled,
    );
    return true;
  }

  void _onClientSessionsSyncSetResp(Map<String, dynamic> data) {
    final requestId = data['request_id']?.toString();
    if (requestId == null || requestId.isEmpty) return;
    final completer = _pendingClientSyncSet.remove(requestId);
    if (completer != null && !completer.isCompleted) {
      completer.complete(data['ok'] == true);
    }
  }

  Future<void> _applyClientSessionsSync({
    required String peerId,
    required String remoteAgentId,
    required String? localAgentId,
    required bool enabled,
  }) async {
    final local = localAgentId ??
        await _localAgentIdForRemote(peerId, remoteAgentId) ??
        remoteAgentId;
    await rememberClientSessionSync(
      localAgentId: local,
      remoteAgentId: remoteAgentId,
      enabled: enabled,
    );
    _writeMeta(
      agentId: remoteAgentId,
      kind: PeerAgentMetaKind.clientSessions,
      payload: {'enabled': enabled},
    );
    if (local != remoteAgentId) {
      _writeMeta(
        agentId: local,
        kind: PeerAgentMetaKind.clientSessions,
        payload: {'enabled': enabled},
      );
    }
    if (!_peerIsConnected(peerId)) return;
    final sessions = await fetchSessions(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
    );
    if (sessions == null) return;
    await syncSessions(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      localAgentId: local,
      userId: 'user',
      sessions: sessions,
      pruneToHost: true,
      preserveClientSessions: !enabled,
    );
  }

  /// 主机会话名单变化（`agent_meta_changed kind=sessions`）。
  ///
  /// 帧里只有 `changed_session_id`，名单本身要从主机拉；拉回来按主机视角
  /// 对齐本地频道，主机上没有的本地壳会被清掉（新会话由 [ChatService] 的
  /// fresh 标记保护）。
  /// 分叉成功之后立刻对齐一次（折叠方案 §2.3）：分叉出来的会话是新的私聊，
  /// 主机那边已经建好了，但本地要等下一次同步才会有它——用户会觉得"没反应"。
  ///
  /// 和 [_mirrorHostSessionList] 同一条路，只是对外：折叠组页面拿它补一次。
  Future<void> refreshAgentSessions({
    required String peerId,
    required String remoteAgentId,
  }) =>
      _mirrorHostSessionList(
        peerId: peerId,
        remoteAgentId: remoteAgentId,
      );

  Future<void> _mirrorHostSessionList({
    required String peerId,
    required String remoteAgentId,
  }) async {
    if (!_peerIsConnected(peerId)) return;
    final local =
        await _localAgentIdForRemote(peerId, remoteAgentId) ?? remoteAgentId;
    final sessions = await fetchSessions(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
    );
    if (sessions == null) return;
    final clientSyncEnabled = await isClientSessionSyncEnabled(
      local,
      remoteAgentId: remoteAgentId,
    );
    await syncSessions(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      localAgentId: local,
      userId: 'user',
      sessions: sessions,
      pruneToHost: true,
      preserveClientSessions: !clientSyncEnabled,
    );
  }

  Future<String?> _localAgentIdForRemote(
    String peerId,
    String remoteAgentId,
  ) async {
    final agents = await _db.getAllRemoteAgents();
    for (final agent in agents) {
      if (agent.metadata['remote_agent_id'] == remoteAgentId &&
          agent.metadata['source_peer_id'] == peerId) {
        return agent.id;
      }
    }
    return null;
  }

  static const _soulRelayTimeout = Duration(seconds: 12);

  void _completeSoulGet(String requestId, PeerSoulInfo? info) {
    final pending = _pendingSoulGet.remove(requestId);
    if (pending != null && !pending.isCompleted) {
      pending.complete(info);
    }
    _soulGetRequestByAgent.removeWhere((_, id) => id == requestId);
  }

  /// Fetch soul from a shared peer agent (`agent_soul_req` relay).
  ///
  /// 成功：`isOk == true`；宿主拒绝：`error` 有值；超时/未发出：返回 `null`。
  Future<PeerSoulInfo?> fetchSoulInfo({
    required String peerId,
    required String remoteAgentId,
  }) async {
    final existingReqId = _soulGetRequestByAgent[remoteAgentId];
    if (existingReqId != null) {
      final existingCompleter = _pendingSoulGet[existingReqId];
      if (existingCompleter != null && !existingCompleter.isCompleted) {
        try {
          return await existingCompleter.future.timeout(_soulRelayTimeout);
        } on TimeoutException {
          return null;
        }
      }
    }
    final requestId = _uuid.v4();
    final completer = Completer<PeerSoulInfo?>();
    _pendingSoulGet[requestId] = completer;
    _soulGetRequestByAgent[remoteAgentId] = requestId;
    _log.info(
      'agent_soul_req peer=$peerId agent=$remoteAgentId req=$requestId',
      tag: _tag,
    );
    try {
      final sent = await _sendMetaControl(peerId, {
        'type': 'agent_soul_req',
        'agent_id': remoteAgentId,
        'request_id': requestId,
      }).timeout(const Duration(seconds: 5));
      if (!sent) {
        _completeSoulGet(requestId, null);
        return null;
      }
      return await completer.future.timeout(_soulRelayTimeout);
    } on TimeoutException {
      _log.warning(
        'agent_soul_req timeout peer=$peerId agent=$remoteAgentId req=$requestId',
        tag: _tag,
      );
      _completeSoulGet(requestId, null);
      return null;
    } catch (e) {
      _log.warning('agent_soul_req failed: $e', tag: _tag);
      _completeSoulGet(requestId, null);
      return null;
    }
  }

  /// Convenience: soul text only (empty string when missing).
  Future<String?> fetchSoul({
    required String peerId,
    required String remoteAgentId,
  }) async {
    final info = await fetchSoulInfo(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
    );
    if (info == null || !info.isOk) return null;
    return info.soul;
  }

  void _onSoulResp(Map<String, dynamic> data) {
    try {
      final requestId = data['request_id']?.toString();
      final remoteId = data['agent_id']?.toString();
      final info = _parseSoulData(data);
      if (!info.isOk) {
        _log.warning(
          'agent_soul_resp ok=false agent=$remoteId error=${info.error} req=$requestId',
          tag: _tag,
        );
      }

      if (info.isOk) {
        final agentId = (remoteId != null && remoteId.isNotEmpty)
            ? remoteId
            : _agentIdForSoulRequest(requestId);
        if (agentId != null) {
          _rememberSoul(
            agentId,
            info.soul,
            info.editable,
            rev: _nonEmpty(data['rev']),
          );
        }
      }

      if (requestId != null && requestId.isNotEmpty) {
        _completeSoulGet(requestId, info);
        return;
      }
      // 旧宿主无 request_id：按 agent_id 找回对应请求。
      if (remoteId != null && remoteId.isNotEmpty) {
        final mapped = _soulGetRequestByAgent.remove(remoteId);
        if (mapped != null) {
          _completeSoulGet(mapped, info);
          return;
        }
      }
      final match = _pendingSoulGet.entries.toList();
      if (match.isNotEmpty) {
        _completeSoulGet(match.first.key, info);
      }
    } catch (e) {
      _log.warning('agent_soul_resp parse failed: $e', tag: _tag);
    }
  }

  void _completeSoulSet(String requestId, bool ok) {
    final pending = _pendingSoulSet.remove(requestId);
    if (pending != null && !pending.isCompleted) {
      pending.complete(ok);
    }
  }

  /// Update soul on a shared peer agent when host allows it.
  Future<bool> setSoul({
    required String peerId,
    required String remoteAgentId,
    required String soul,
  }) async {
    final requestId = _uuid.v4();
    final completer = Completer<bool>();
    _pendingSoulSet[requestId] = completer;
    _pendingSoulText[requestId] = (agentId: remoteAgentId, soul: soul);
    try {
      final sent = await _sendMetaControl(peerId, {
        'type': 'agent_soul_set_req',
        'agent_id': remoteAgentId,
        'soul': soul,
        'request_id': requestId,
      }).timeout(const Duration(seconds: 5));
      if (!sent) {
        _pendingSoulText.remove(requestId);
        _completeSoulSet(requestId, false);
        return false;
      }
      return await completer.future.timeout(_soulRelayTimeout);
    } on TimeoutException {
      _pendingSoulText.remove(requestId);
      _completeSoulSet(requestId, false);
      return false;
    } catch (e) {
      _log.warning('agent_soul_set_req failed: $e', tag: _tag);
      _pendingSoulText.remove(requestId);
      _completeSoulSet(requestId, false);
      return false;
    }
  }

  void _onSoulSetResp(Map<String, dynamic> data) {
    final requestId = data['request_id']?.toString();
    final ok = data['ok'] == true;
    final pending = _takePendingSoulText(
      requestId != null && requestId.isNotEmpty ? requestId : null,
      agentId: _nonEmpty(data['agent_id']),
    );
    if (ok) {
      final agentId = _nonEmpty(data['agent_id']) ?? pending?.agentId;
      final soul =
          data['soul'] is String ? data['soul'] as String : pending?.soul;
      if (agentId != null && soul != null) {
        _rememberSoul(agentId, soul, true, rev: _nonEmpty(data['rev']));
      }
    }
    if (requestId != null && requestId.isNotEmpty) {
      _completeSoulSet(requestId, ok);
      return;
    }
    final match = _pendingSoulSet.entries.toList();
    for (final e in match) {
      _completeSoulSet(e.key, ok);
      break;
    }
  }

  String? _nonEmpty(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return value;
  }

  String? _agentIdForSoulRequest(String? requestId) {
    if (requestId == null || requestId.isEmpty) return null;
    for (final entry in _soulGetRequestByAgent.entries) {
      if (entry.value == requestId) return entry.key;
    }
    return null;
  }

  ({String agentId, String soul})? _takePendingSoulText(
    String? requestId, {
    String? agentId,
  }) {
    if (requestId != null && requestId.isNotEmpty) {
      return _pendingSoulText.remove(requestId);
    }
    if (agentId != null && agentId.isNotEmpty) {
      String? match;
      for (final entry in _pendingSoulText.entries) {
        if (entry.value.agentId == agentId) {
          match = entry.key;
          break;
        }
      }
      if (match != null) return _pendingSoulText.remove(match);
    }
    if (_pendingSoulText.isEmpty) return null;
    final key = _pendingSoulText.keys.first;
    return _pendingSoulText.remove(key);
  }

  /// `scope` 缺省或 `"agent"` 才写 agent 级缓存。`"session"` 留给以后的按会话模式。
  bool _isAgentLevelMeta(Map<String, dynamic> data) {
    final scope = data['scope'];
    if (scope == null) return true;
    if (scope is! String || scope.isEmpty) return true;
    return scope == 'agent';
  }

  PeerModelsList _parseModelsData(Map<String, dynamic> data) =>
      PeerModelsList.fromJson(data);

  PeerModesList _parseModesData(Map<String, dynamic> data) {
    final raw = (data['modes'] as List?) ?? const [];
    final modes = <PeerAgentMode>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final parsed = PeerAgentMode.fromJson(Map<String, dynamic>.from(item));
      if (parsed != null) modes.add(parsed);
    }
    final current = data['current'];
    return PeerModesList(
      modes: modes,
      current: current is String ? current : null,
    );
  }

  /// `exists: false` 是合法的空灵魂。`ok: false` 不写缓存。
  PeerSoulInfo _parseSoulData(Map<String, dynamic> data) {
    if (data['exists'] == false && data['ok'] != false) {
      return PeerSoulInfo.ok(
        soul: '',
        editable: data['editable'] == true,
      );
    }
    if (data['ok'] == true) {
      final soul = data['soul'];
      return PeerSoulInfo.ok(
        soul: soul is String ? soul : '',
        editable: data['editable'] == true,
      );
    }
    return PeerSoulInfo.fail(data['error']?.toString() ?? 'unknown');
  }

  List<SlashCommandInfo> _parseCommandList(Object? raw) {
    final commands = <SlashCommandInfo>[];
    if (raw is! List) return commands;
    for (final item in raw) {
      if (item is! Map) continue;
      try {
        commands.add(
          SlashCommandInfo.fromJson(Map<String, dynamic>.from(item)),
        );
      } catch (_) {}
    }
    return commands;
  }

  void applyHubAgentMeta({
    required String peerId,
    required String agentId,
    required String kind,
    required Map<String, dynamic> data,
  }) {
    _onAgentMetaChanged(PeerControlEvent(
      peerId: peerId,
      data: {
        'type': 'agent_meta_changed',
        'agent_id': agentId,
        'kind': kind,
        'data': data,
      },
    ));
  }

  void _onAgentMetaChanged(PeerControlEvent event) {
    final frame = event.data;
    final agentId = frame['agent_id']?.toString();
    final kind = frame['kind']?.toString();
    if (agentId == null || agentId.isEmpty || kind == null || kind.isEmpty) {
      return;
    }
    final body = frame['data'];
    if (body is! Map) {
      _log.debug('agent_meta_changed missing data kind=$kind', tag: _tag);
      return;
    }
    final data = Map<String, dynamic>.from(body);
    final rev = _nonEmpty(frame['rev']);
    switch (kind) {
      case PeerAgentMetaKind.models:
        if (!_isAgentLevelMeta(data)) return;
        _rememberModels(agentId, _parseModelsData(data), rev: rev);
      case PeerAgentMetaKind.modes:
        if (!_isAgentLevelMeta(data)) return;
        _rememberModes(agentId, _parseModesData(data), rev: rev);
      case PeerAgentMetaKind.soul:
        final info = _parseSoulData(data);
        if (!info.isOk) return;
        _rememberSoul(agentId, info.soul, info.editable, rev: rev);
      case 'she_model':
        unawaited(_rememberHostSheModel(event.peerId, data));
      case PeerAgentMetaKind.commands:
        _applyCommandsResp(
          agentId,
          _parseCommandList(data['commands']),
          peerId: event.peerId,
          completePending: false,
          rev: rev,
        );
      case PeerAgentMetaKind.clientSessions:
        final enabled = data['enabled'] == true;
        unawaited(_applyClientSessionsSync(
          peerId: event.peerId,
          remoteAgentId: agentId,
          localAgentId: null,
          enabled: enabled,
        ));
      case PeerAgentMetaKind.sessions:
        // 名单同步只管名单。切换卡片走单独的 session.switch 事件，避免
        // 全量回放这条 meta 时把用户删掉的卡片又插回来。
        unawaited(_mirrorHostSessionList(
          peerId: event.peerId,
          remoteAgentId: agentId,
        ));
      default:
        _log.debug('ignore agent_meta_changed kind=$kind', tag: _tag);
    }
  }

  void _rememberModels(String agentId, PeerModelsList list, {String? rev}) {
    _writeMeta(
      agentId: agentId,
      kind: PeerAgentMetaKind.models,
      payload: {
        ...list.toJson(),
        if (rev != null && rev.isNotEmpty) 'rev': rev,
      },
    );
  }

  void _rememberModes(String agentId, PeerModesList list, {String? rev}) {
    _writeMeta(
      agentId: agentId,
      kind: PeerAgentMetaKind.modes,
      payload: {
        'modes': [for (final mode in list.modes) mode.toJson()],
        'current': list.current,
        if (rev != null && rev.isNotEmpty) 'rev': rev,
      },
    );
  }

  void _rememberSoul(
    String agentId,
    String soul,
    bool editable, {
    String? rev,
  }) {
    _writeMeta(
      agentId: agentId,
      kind: PeerAgentMetaKind.soul,
      payload: {
        'soul': soul,
        'editable': editable,
        if (rev != null && rev.isNotEmpty) 'rev': rev,
      },
    );
  }

  void _rememberCommands(
    String agentId,
    List<SlashCommandInfo> commands, {
    String? rev,
  }) {
    _writeMeta(
      agentId: agentId,
      kind: PeerAgentMetaKind.commands,
      payload: {
        'commands': [for (final command in commands) command.toJson()],
        if (rev != null && rev.isNotEmpty) 'rev': rev,
      },
    );
  }

  void _patchCachedCurrent(String agentId, String kind, String current) {
    unawaited(() async {
      try {
        final row = await _db.getPeerAgentMeta(agentId, kind);
        if (row == null) return;
        final payload = Map<String, dynamic>.from(row.payload);
        payload['current'] = current;
        await _db.upsertPeerAgentMeta(PeerAgentMetaCacheEntry(
          agentId: agentId,
          kind: kind,
          payload: payload,
          fetchedAt: DateTime.now().millisecondsSinceEpoch,
        ));
        _emitMetaChanged(agentId, kind);
      } catch (e) {
        _log.warning('peer meta current update failed: $e', tag: _tag);
      }
    }());
  }

  void _patchCachedOptionValue(String agentId, String option, String value) {
    unawaited(() async {
      try {
        final row =
            await _db.getPeerAgentMeta(agentId, PeerAgentMetaKind.models);
        if (row == null) return;
        final payload = Map<String, dynamic>.from(row.payload);
        final raw = payload['option_values'];
        final values =
            raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
        if (value.isEmpty) {
          values.remove(option);
        } else {
          values[option] = value;
        }
        payload['option_values'] = values;
        await _db.upsertPeerAgentMeta(PeerAgentMetaCacheEntry(
          agentId: agentId,
          kind: PeerAgentMetaKind.models,
          payload: payload,
          fetchedAt: DateTime.now().millisecondsSinceEpoch,
        ));
        _emitMetaChanged(agentId, PeerAgentMetaKind.models);
      } catch (e) {
        _log.warning('peer meta option update failed: $e', tag: _tag);
      }
    }());
  }

  void _patchCachedSwitchable(String agentId, String kind, bool switchable) {
    unawaited(() async {
      try {
        final row = await _db.getPeerAgentMeta(agentId, kind);
        if (row == null) return;
        final payload = Map<String, dynamic>.from(row.payload);
        payload['switchable'] = switchable;
        await _db.upsertPeerAgentMeta(PeerAgentMetaCacheEntry(
          agentId: agentId,
          kind: kind,
          payload: payload,
          fetchedAt: DateTime.now().millisecondsSinceEpoch,
        ));
        _emitMetaChanged(agentId, kind);
      } catch (e) {
        _log.warning('peer meta switchable update failed: $e', tag: _tag);
      }
    }());
  }

  void _emitMetaChanged(String agentId, String kind) {
    if (_metaChanged.isClosed) return;
    _metaChanged.add((agentId: agentId, kind: kind));
  }

  void _writeMeta({
    required String agentId,
    required String kind,
    required Map<String, dynamic> payload,
  }) {
    unawaited(() async {
      try {
        final existing = await _db.getPeerAgentMeta(agentId, kind);
        final nextRev = payload['rev'];
        final prevRev = existing?.payload['rev'];
        if (nextRev is String &&
            nextRev.isNotEmpty &&
            prevRev is String &&
            prevRev.isNotEmpty &&
            nextRev == prevRev) {
          return;
        }
        await _db.upsertPeerAgentMeta(PeerAgentMetaCacheEntry(
          agentId: agentId,
          kind: kind,
          payload: payload,
          fetchedAt: DateTime.now().millisecondsSinceEpoch,
        ));
        _emitMetaChanged(agentId, kind);
      } catch (e) {
        _log.warning('peer meta cache write failed: $e', tag: _tag);
      }
    }());
  }

  Future<PeerAgentMetaCacheEntry?> _getPeerAgentMetaRow(
    String agentId,
    String kind,
  ) async {
    final direct = await _db.getPeerAgentMeta(agentId, kind);
    if (direct != null) return direct;
    final agent = await _db.getRemoteAgentById(agentId);
    final remoteId = agent == null
        ? null
        : (relaysHostSheTurn(agent)
            ? hostSheTurnAgentId(agent)
            : agent.remoteAgentId);
    if (remoteId != null && remoteId.isNotEmpty && remoteId != agentId) {
      return _db.getPeerAgentMeta(remoteId, kind);
    }
    return null;
  }

  Future<PeerModelsList?> _readCachedModels(String agentId) async {
    try {
      final row = await _getPeerAgentMetaRow(agentId, PeerAgentMetaKind.models);
      if (row == null) return null;
      if (row.payload['models'] is! List) return null;
      return PeerModelsList.fromJson(row.payload);
    } catch (e) {
      _log.warning('read models cache failed: $e', tag: _tag);
      return null;
    }
  }

  Future<PeerModesList?> _readCachedModes(String agentId) async {
    try {
      final row = await _getPeerAgentMetaRow(agentId, PeerAgentMetaKind.modes);
      if (row == null) return null;
      final raw = row.payload['modes'];
      if (raw is! List) return null;
      final modes = <PeerAgentMode>[];
      for (final item in raw) {
        if (item is! Map) continue;
        final parsed = PeerAgentMode.fromJson(Map<String, dynamic>.from(item));
        if (parsed != null) modes.add(parsed);
      }
      final current = row.payload['current'];
      return PeerModesList(
        modes: modes,
        current: current is String ? current : null,
      );
    } catch (e) {
      _log.warning('read modes cache failed: $e', tag: _tag);
      return null;
    }
  }

  Future<PeerSoulInfo?> _readCachedSoul(String agentId) async {
    try {
      final row = await _getPeerAgentMetaRow(agentId, PeerAgentMetaKind.soul);
      if (row == null) return null;
      final soul = row.payload['soul'];
      if (soul is! String) return null;
      return PeerSoulInfo.ok(
        soul: soul,
        editable: row.payload['editable'] == true,
      );
    } catch (e) {
      _log.warning('read soul cache failed: $e', tag: _tag);
      return null;
    }
  }

  Future<void> _warmCommandsCache() async {
    try {
      final rows = await _db.getAllPeerAgentMeta(PeerAgentMetaKind.commands);
      for (final row in rows) {
        final commands = _parseCachedCommands(row.payload);
        if (commands == null) continue;
        _commandsCache[row.agentId] = commands;
        final stream = _slashCommandsStreams[row.agentId];
        if (stream != null && !stream.isClosed) {
          stream.add(List.unmodifiable(commands));
        }
      }
    } catch (e) {
      _log.warning('warm slash commands failed: $e', tag: _tag);
    }
  }

  List<SlashCommandInfo>? _parseCachedCommands(Map<String, dynamic> payload) {
    final raw = payload['commands'];
    if (raw is! List) return null;
    final commands = <SlashCommandInfo>[];
    for (final item in raw) {
      if (item is! Map) continue;
      try {
        commands.add(
          SlashCommandInfo.fromJson(Map<String, dynamic>.from(item)),
        );
      } catch (_) {}
    }
    return commands;
  }

  /// 删掉 agent 时清内存里的斜杠命令，并通知已打开的 `/` 面板。
  /// 同时按 kind 各发一条 [metaChanged]，让还停在页面上的入口一起清掉。
  @visibleForTesting
  void forgetPeerAgentMeta(String agentId) {
    _commandsCache.remove(agentId);
    _commandsFreshThisConnection.remove(agentId);
    _commandsFreshPeer.remove(agentId);
    final stream = _slashCommandsStreams[agentId];
    if (stream != null && !stream.isClosed) {
      stream.add(const []);
    }
    _emitMetaChanged(agentId, PeerAgentMetaKind.models);
    _emitMetaChanged(agentId, PeerAgentMetaKind.modes);
    _emitMetaChanged(agentId, PeerAgentMetaKind.soul);
    _emitMetaChanged(agentId, PeerAgentMetaKind.commands);
  }

  void _dropFreshCommands(String peerId) {
    final stale = [
      for (final entry in _commandsFreshPeer.entries)
        if (entry.value == peerId) entry.key,
    ];
    for (final id in stale) {
      _commandsFreshThisConnection.remove(id);
      _commandsFreshPeer.remove(id);
    }
  }

  // ==================== Peer 简历中继 ====================

  /// 简历中继超时：带提示词时会走宿主的一次完整 AI 改写（写 Summary 前先重扫工作区，
  /// 单次 LLM 回合最长 180s），远长于 soul 的 12s。留出余量给往返。
  static const _resumeRebuildRelayTimeout = Duration(seconds: 240);

  /// 经测试 seam（若有）或连接管理器发出控制帧。
  Future<bool> _sendResumeControl(
    String peerId,
    Map<String, dynamic> json,
  ) {
    final sendControl =
        debugSendControlOverride ?? PeerConnectionManager.instance.sendControl;
    return sendControl(peerId, json);
  }

  void _completeResumeGet(String requestId, PeerResumeInfo? info) {
    final pending = _pendingResumeGet.remove(requestId);
    if (pending != null && !pending.isCompleted) {
      pending.complete(info);
    }
  }

  void _completeResumeSet(String requestId, PeerResumeResult result) {
    final pending = _pendingResumeSet.remove(requestId);
    if (pending != null && !pending.isCompleted) {
      pending.complete(result);
    }
  }

  /// Fetch resume (bio) + edit permission from a shared peer agent
  /// (`agent_resume_get_req` relay).
  ///
  /// 成功：`isOk == true`；宿主拒绝：`error` 有值；超时/未发出：返回 `null`。
  Future<PeerResumeInfo?> getResumeInfo({
    required String peerId,
    required String remoteAgentId,
  }) async {
    final requestId = _uuid.v4();
    final completer = Completer<PeerResumeInfo?>();
    _pendingResumeGet[requestId] = completer;
    _log.info(
      'agent_resume_get_req peer=$peerId agent=$remoteAgentId req=$requestId',
      tag: _tag,
    );
    try {
      final sent = await _sendResumeControl(peerId, {
        'type': 'agent_resume_get_req',
        'agent_id': remoteAgentId,
        'request_id': requestId,
      }).timeout(const Duration(seconds: 5));
      if (!sent) {
        _completeResumeGet(requestId, null);
        return null;
      }
      return await completer.future.timeout(_soulRelayTimeout);
    } on TimeoutException {
      _log.warning(
        'agent_resume_get_req timeout peer=$peerId agent=$remoteAgentId req=$requestId',
        tag: _tag,
      );
      _completeResumeGet(requestId, null);
      return null;
    } catch (e) {
      _log.warning('agent_resume_get_req failed: $e', tag: _tag);
      _completeResumeGet(requestId, null);
      return null;
    }
  }

  /// Update resume on a shared peer agent when host allows it.
  /// 失败（拒绝 / 中继超时 / 未发出）返回 false，与 [setSoul] 一致。
  Future<bool> setResume({
    required String peerId,
    required String remoteAgentId,
    required String resume,
  }) async {
    try {
      final result = await _sendResumeMutation(
        type: 'agent_resume_set_req',
        peerId: peerId,
        remoteAgentId: remoteAgentId,
        extra: {'resume': resume},
        timeout: _soulRelayTimeout,
      );
      return result.ok;
    } catch (_) {
      return false;
    }
  }

  /// Ask the host to regenerate the resume with [prompt] on its own LLM.
  ///
  /// 成功返回宿主已落库的新简历文本；失败抛 [StateError]（含宿主错误码），
  /// 超时抛 [TimeoutException]。
  Future<String> rebuildResumeViaPeer({
    required String peerId,
    required String remoteAgentId,
    required String prompt,
  }) async {
    final result = await _sendResumeMutation(
      type: 'agent_resume_rebuild_req',
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      extra: {'prompt': prompt},
      timeout: _resumeRebuildRelayTimeout,
    );
    if (!result.ok) {
      throw StateError(result.error ?? 'resume rebuild failed');
    }
    return result.resume ?? '';
  }

  Future<PeerResumeResult> _sendResumeMutation({
    required String type,
    required String peerId,
    required String remoteAgentId,
    required Map<String, String> extra,
    required Duration timeout,
  }) async {
    final requestId = _uuid.v4();
    final completer = Completer<PeerResumeResult>();
    _pendingResumeSet[requestId] = completer;
    try {
      final sent = await _sendResumeControl(peerId, {
        'type': type,
        'agent_id': remoteAgentId,
        ...extra,
        'request_id': requestId,
      }).timeout(const Duration(seconds: 5));
      if (!sent) {
        return const PeerResumeResult(ok: false, error: 'send_failed');
      }
      return await completer.future.timeout(timeout);
    } on TimeoutException {
      _completeResumeSet(
        requestId,
        const PeerResumeResult(ok: false, error: 'timeout'),
      );
      rethrow;
    } catch (e) {
      _log.warning('$type failed: $e', tag: _tag);
      _completeResumeSet(
        requestId,
        PeerResumeResult(ok: false, error: e.toString()),
      );
      rethrow;
    }
  }

  void _onResumeResp(Map<String, dynamic> data) {
    try {
      final requestId = data['request_id']?.toString();
      final PeerResumeInfo info;
      if (data['ok'] == true) {
        info = PeerResumeInfo.ok(
          resume: data['resume'] as String? ?? '',
          editable: data['editable'] == true,
        );
      } else {
        final err = data['error']?.toString() ?? 'unknown';
        _log.warning(
          'agent_resume_get_resp ok=false agent=${data['agent_id']} error=$err',
          tag: _tag,
        );
        info = PeerResumeInfo.fail(err);
      }
      if (requestId != null && requestId.isNotEmpty) {
        _completeResumeGet(requestId, info);
        return;
      }
      final match = _pendingResumeGet.entries.toList();
      if (match.isNotEmpty) {
        _completeResumeGet(match.first.key, info);
      }
    } catch (e) {
      _log.warning('agent_resume_get_resp parse failed: $e', tag: _tag);
    }
  }

  void _onResumeSetResp(Map<String, dynamic> data) {
    final requestId = data['request_id']?.toString();
    if (requestId == null || requestId.isEmpty) return;
    final ok = data['ok'] == true;
    _completeResumeSet(
      requestId,
      PeerResumeResult(
        ok: ok,
        resume: data['resume'] as String?,
        error: ok ? null : (data['error']?.toString() ?? 'unknown'),
      ),
    );
  }

  /// Relay structured memory CRUD to the host agent's store directory.
  Future<PeerMemoryResult> memoryOp({
    required String peerId,
    required String remoteAgentId,
    required String op,
    MemoryType? type,
    String? keyword,
    int? limit,
    AgentMemoryEntry? entry,
    int? memoryId,
  }) async {
    final requestId = _uuid.v4();
    final completer = Completer<PeerMemoryResult>();
    _pendingMemory[requestId] = completer;
    final payload = <String, dynamic>{
      'type': 'agent_memory_req',
      'request_id': requestId,
      'agent_id': remoteAgentId,
      'op': op,
      if (type != null) 'type': type.name,
      if (keyword != null) 'keyword': keyword,
      if (limit != null) 'limit': limit,
      if (entry != null) 'entry': entry.toJson(),
      if (memoryId != null) 'memory_id': memoryId,
    };
    final sent =
        await PeerConnectionManager.instance.sendControl(peerId, payload);
    if (!sent) {
      _pendingMemory.remove(requestId);
      return const PeerMemoryResult(ok: false, error: 'offline');
    }
    return completer.future.timeout(const Duration(seconds: 20), onTimeout: () {
      final pending = _pendingMemory.remove(requestId);
      if (pending != null && !pending.isCompleted) {
        pending.complete(const PeerMemoryResult(ok: false, error: 'timeout'));
      }
      return const PeerMemoryResult(ok: false, error: 'timeout');
    });
  }

  void _onMemoryResp(Map<String, dynamic> data) {
    final requestId = data['request_id'] as String?;
    if (requestId == null) return;
    final completer = _pendingMemory.remove(requestId);
    if (completer == null || completer.isCompleted) return;
    final rawList = data['memories'];
    final memories = <AgentMemoryEntry>[];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is Map) {
          memories.add(
            AgentMemoryEntry.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    completer.complete(PeerMemoryResult(
      ok: data['ok'] == true,
      editable: data['editable'] == true,
      memories: memories,
      memoryId: (data['memory_id'] as num?)?.toInt(),
      error: data['error'] as String?,
    ));
  }

  /// Query remote agent roster / status, or mutate hub-owned fields.
  ///
  /// Allowed ops from the app:
  /// - `list`
  /// - `engines` (engines the host knows, with whether each is installed)
  /// - `create` ([engine] + [cwd] + optional [name], [sessionMode], [additionalDirectories])
  /// - `remove` ([agentId])
  /// - `set_name` ([agentId] + [name])
  /// - `set_cwd` (primary workspace absolute path on the hub host)
  /// - `set_additional_directories` (full-replace absolute paths on the hub host)
  ///
  /// Start / stop / set_enabled stay hub-owned; this client refuses them.
  ///
  /// [nodeId] 是工作节点指纹：请求仍发给主机连接，由主机转给这个节点。
  Future<bool> _sendInteractiveControl(
    String peerId,
    Map<String, dynamic> json, {
    required bool waitForReconnect,
  }) {
    final override = debugSendControlOverride;
    if (override != null) return override(peerId, json);
    return PeerConnectionManager.instance.sendControl(
      peerId,
      json,
      waitForReconnect: waitForReconnect ? _controlReconnectWait : null,
    );
  }

  Future<PeerAgentManageResult> manageAgents({
    required String peerId,
    required String op,
    String? nodeId,
    String? agentId,
    bool? enabled,
    String? cwd,
    List<String>? additionalDirectories,
    String? engine,
    String? name,
    String? sessionMode,
    Duration timeout = const Duration(seconds: 15),
    bool waitForReconnect = true,
  }) async {
    const allowed = {
      'list',
      'engines',
      'create',
      'remove',
      'set_name',
      'set_cwd',
      'set_additional_directories',
    };
    if (!allowed.contains(op)) {
      _log.warning(
        'Rejected remote agent lifecycle op "$op"; hub owns start/stop/enable',
        tag: _tag,
      );
      return const PeerAgentManageResult(ok: false, error: 'unsupported');
    }
    try {
      return await sendWithReloginRetry(
        retryOnRelogin: true,
        reloginGeneration: () => PouchLoginKeeper.instance.reloginGeneration,
        waitForRelogin: (seen) =>
            PouchLoginKeeper.instance.waitForRelogin(seenGeneration: seen),
        send: () => _manageAgentsOnce(
          peerId: peerId,
          op: op,
          nodeId: nodeId,
          agentId: agentId,
          enabled: enabled,
          cwd: cwd,
          additionalDirectories: additionalDirectories,
          engine: engine,
          name: name,
          sessionMode: sessionMode,
          timeout: timeout,
          waitForReconnect: waitForReconnect,
        ),
      );
    } on PouchLoginRequired {
      return const PeerAgentManageResult(
        ok: false,
        error: 'login_required',
        code: 'login_required',
      );
    } on Exception {
      return const PeerAgentManageResult(
        ok: false,
        unsupported: true,
        error: 'timeout',
      );
    }
  }

  Future<PeerAgentManageResult> _manageAgentsOnce({
    required String peerId,
    required String op,
    String? nodeId,
    String? agentId,
    bool? enabled,
    String? cwd,
    List<String>? additionalDirectories,
    String? engine,
    String? name,
    String? sessionMode,
    required Duration timeout,
    required bool waitForReconnect,
  }) async {
    final requestId = _uuid.v4();
    final completer = Completer<PeerAgentManageResult>();
    _pendingManage[requestId] = completer;
    final payload = <String, dynamic>{
      'type': 'agent_manage_req',
      'request_id': requestId,
      'op': op,
      if (nodeId != null) 'node_id': nodeId,
      if (agentId != null) 'agent_id': agentId,
      if (enabled != null) 'enabled': enabled,
      if (cwd != null) 'cwd': cwd,
      if (additionalDirectories != null)
        'additional_directories': additionalDirectories,
      if (engine != null) 'engine': engine,
      if (name != null) 'name': name,
      if (sessionMode != null && sessionMode.isNotEmpty)
        'session_mode': sessionMode,
    };
    final sent = await _sendInteractiveControl(
      peerId,
      payload,
      waitForReconnect: waitForReconnect,
    );
    if (!sent) {
      _pendingManage.remove(requestId);
      return const PeerAgentManageResult(ok: false, error: 'offline');
    }
    final result = await completer.future.timeout(timeout, onTimeout: () {
      _pendingManage.remove(requestId);
      return const PeerAgentManageResult(
        ok: false,
        unsupported: true,
        error: 'timeout',
      );
    });
    if (result.code == 'login_required') {
      throw const PouchLoginRequired();
    }
    return result;
  }

  /// 读主机缓存的引擎目录和运行时占用。
  ///
  /// [nodeId] 不为空时由主机转给工作节点；回包里的实例 id 已经带上节点后缀。
  /// [refresh] 要求主机重扫 PATH，页面手动刷新时才用。
  Future<PeerEngineStatusResult> engineStatus({
    required String peerId,
    String? nodeId,
    bool refresh = false,
    Duration timeout = const Duration(seconds: 8),
    bool waitForReconnect = false,
  }) async {
    try {
      return await sendWithReloginRetry(
        retryOnRelogin: true,
        reloginGeneration: () => PouchLoginKeeper.instance.reloginGeneration,
        waitForRelogin: (seen) =>
            PouchLoginKeeper.instance.waitForRelogin(seenGeneration: seen),
        send: () => _engineStatusOnce(
          peerId: peerId,
          nodeId: nodeId,
          refresh: refresh,
          timeout: timeout,
          waitForReconnect: waitForReconnect,
        ),
      );
    } on PouchLoginRequired {
      return const PeerEngineStatusResult(
        ok: false,
        error: 'login_required',
        code: 'login_required',
      );
    } on Exception {
      return const PeerEngineStatusResult(
        ok: false,
        unsupported: true,
        error: 'timeout',
      );
    }
  }

  Future<PeerEngineStatusResult> _engineStatusOnce({
    required String peerId,
    String? nodeId,
    required bool refresh,
    required Duration timeout,
    required bool waitForReconnect,
  }) async {
    final requestId = _uuid.v4();
    final completer = Completer<PeerEngineStatusResult>();
    _pendingEngineStatus[requestId] = completer;
    final payload = <String, dynamic>{
      'type': 'engine_status_req',
      'request_id': requestId,
      if (nodeId != null) 'node_id': nodeId,
      if (refresh) 'refresh': true,
    };
    final sent = await _sendInteractiveControl(
      peerId,
      payload,
      waitForReconnect: waitForReconnect,
    );
    if (!sent) {
      _pendingEngineStatus.remove(requestId);
      return const PeerEngineStatusResult(ok: false, error: 'offline');
    }
    final result = await completer.future.timeout(timeout, onTimeout: () {
      _pendingEngineStatus.remove(requestId);
      return const PeerEngineStatusResult(
        ok: false,
        unsupported: true,
        error: 'timeout',
      );
    });
    if (result.code == 'login_required') {
      throw const PouchLoginRequired();
    }
    return result;
  }

  /// 管理页的手动操作：`kill_instance` 杀掉实例全部子进程，
  /// `kill_session` 只结束一段会话（运行中的回合和排队的消息）。
  Future<PeerEngineControlResult> engineControl({
    required String peerId,
    required String op,
    required String instanceId,
    String? nodeId,
    String? sessionKey,
    Duration timeout = const Duration(seconds: 10),
    bool waitForReconnect = false,
  }) async {
    try {
      return await sendWithReloginRetry(
        retryOnRelogin: true,
        reloginGeneration: () => PouchLoginKeeper.instance.reloginGeneration,
        waitForRelogin: (seen) =>
            PouchLoginKeeper.instance.waitForRelogin(seenGeneration: seen),
        send: () => _engineControlOnce(
          peerId: peerId,
          op: op,
          instanceId: instanceId,
          nodeId: nodeId,
          sessionKey: sessionKey,
          timeout: timeout,
          waitForReconnect: waitForReconnect,
        ),
      );
    } on PouchLoginRequired {
      return const PeerEngineControlResult(
        ok: false,
        error: 'login_required',
        code: 'login_required',
      );
    } on Exception {
      return const PeerEngineControlResult(
        ok: false,
        unsupported: true,
        error: 'timeout',
      );
    }
  }

  Future<PeerEngineControlResult> _engineControlOnce({
    required String peerId,
    required String op,
    required String instanceId,
    String? nodeId,
    String? sessionKey,
    required Duration timeout,
    required bool waitForReconnect,
  }) async {
    final requestId = _uuid.v4();
    final completer = Completer<PeerEngineControlResult>();
    _pendingEngineControl[requestId] = completer;
    final payload = <String, dynamic>{
      'type': 'engine_control_req',
      'request_id': requestId,
      'op': op,
      'instance_id': instanceId,
      if (nodeId != null) 'node_id': nodeId,
      if (sessionKey != null) 'session_key': sessionKey,
    };
    final sent = await _sendInteractiveControl(
      peerId,
      payload,
      waitForReconnect: waitForReconnect,
    );
    if (!sent) {
      _pendingEngineControl.remove(requestId);
      return const PeerEngineControlResult(ok: false, error: 'offline');
    }
    final result = await completer.future.timeout(timeout, onTimeout: () {
      _pendingEngineControl.remove(requestId);
      return const PeerEngineControlResult(
        ok: false,
        unsupported: true,
        error: 'timeout',
      );
    });
    if (result.code == 'login_required') {
      throw const PouchLoginRequired();
    }
    return result;
  }

  /// Register a new agent on the host. Refresh the agent list afterwards so
  /// the new agent shows up in this app.
  Future<PeerAgentManageResult> createAgent({
    required String peerId,
    required String engine,
    required String cwd,
    String? nodeId,
    String? name,
    String? sessionMode,
    List<String>? additionalDirectories,
    Duration timeout = const Duration(seconds: 20),
  }) {
    return manageAgents(
      peerId: peerId,
      op: 'create',
      nodeId: nodeId,
      engine: engine,
      cwd: cwd,
      name: name,
      sessionMode: sessionMode,
      additionalDirectories: additionalDirectories,
      timeout: timeout,
    );
  }

  void _rememberRecentlyCreatedAgent(String peerId, String remoteAgentId) {
    final key = '${peerId.trim()}::${remoteAgentId.trim()}';
    _recentlyCreatedAgents[key] = DateTime.now();
  }

  void _forgetRecentlyCreatedAgent(String peerId, String? remoteAgentId) {
    final remote = remoteAgentId?.trim() ?? '';
    if (remote.isEmpty) return;
    _recentlyCreatedAgents.remove('${peerId.trim()}::$remote');
  }

  bool _isRecentlyCreatedAgent(String peerId, String? remoteAgentId) {
    final remote = remoteAgentId?.trim() ?? '';
    if (remote.isEmpty) return false;
    final key = '${peerId.trim()}::$remote';
    final createdAt = _recentlyCreatedAgents[key];
    if (createdAt == null) return false;
    if (DateTime.now().difference(createdAt) <= _recentlyCreatedAgentTtl) {
      return true;
    }
    _recentlyCreatedAgents.remove(key);
    return false;
  }

  /// 在主机或工作节点创建实例成功后，先把本机 [RemoteAgent] 行落库，
  /// 让调用方不必阻塞等待下一轮 `agent_list_resp` 才能打开聊天页。
  ///
  /// 同时把 `(peerId, remoteAgentId)` 记入短期保护表：工作节点创建实例时，
  /// `agent_manage_resp` 比 `worker.agents` 名册帧更快回到本机，中间若夹着
  /// 一轮旧的 `agent_list_resp`，[_removeStalePeerAgents] 不会把刚建好的行删掉。
  Future<RemoteAgent> seedCreatedLocalAgent({
    required String peerId,
    required String remoteAgentId,
    required String engine,
    required String cwd,
    String? peerName,
    String? engineDisplayName,
    String? name,
    String? nodeId,
    String? nodeName,
    List<String> additionalDirectories = const [],
    List<PeerAgentManageEntry> manageEntries = const [],
  }) async {
    final remoteId = remoteAgentId.trim();
    _rememberRecentlyCreatedAgent(peerId, remoteId);
    final localId = peerAgentLocalId(peerId, remoteId);
    final hasDb = getIt.isRegistered<LocalDatabaseService>();
    if (hasDb) {
      final existing = await _db.getRemoteAgentById(localId);
      if (existing != null) {
        ChatService().markFreshLocalChannel(
          ChatService().generateChannelId(LocalUserIdentity.id, localId),
        );
        return existing;
      }
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final resolvedPeerName = (peerName != null && peerName.trim().isNotEmpty)
        ? peerName.trim()
        : (hasDb ? await _peerDisplayName(peerId) : '配对设备');
    final entry = manageEntries.where((e) => e.id == remoteId).firstOrNull;
    final trimmedName = name?.trim() ?? '';
    final entryName = entry?.name.trim() ?? '';
    final resolvedName = trimmedName.isNotEmpty
        ? trimmedName
        : (entryName.isNotEmpty
            ? entryName
            : (engineDisplayName?.trim().isNotEmpty == true
                ? engineDisplayName!.trim()
                : engine));
    final trimmedEngine =
        engine.trim().isNotEmpty ? engine.trim() : (entry?.engine.trim() ?? '');
    final trimmedCwd =
        cwd.trim().isNotEmpty ? cwd.trim() : (entry?.cwd.trim() ?? '');
    final trimmedNodeId = nodeId?.trim().toLowerCase();

    final metadata = <String, dynamic>{
      'source_peer_id': peerId,
      'source_peer_name': resolvedPeerName,
      'remote_agent_id': remoteId,
      if (trimmedNodeId != null && trimmedNodeId.isNotEmpty) ...{
        'node_id': trimmedNodeId,
        'node_role': 'worker',
        if (nodeName != null && nodeName.trim().isNotEmpty)
          'node_name': nodeName.trim(),
        'node_online': true,
      } else ...{
        'node_role': 'host',
        'node_online': true,
      },
      if (trimmedEngine.isNotEmpty) 'engine': trimmedEngine,
      'manageable': true,
      'enabled': true,
      'running': true,
      if (trimmedCwd.isNotEmpty) 'cwd': trimmedCwd,
      'additional_directories': additionalDirectories,
    };

    final agent = RemoteAgent(
      id: localId,
      name: resolvedName,
      avatar: defaultAvatarForEngine(trimmedEngine),
      bio: (engineDisplayName != null && engineDisplayName.trim().isNotEmpty)
          ? engineDisplayName.trim()
          : (trimmedEngine.isNotEmpty ? trimmedEngine : null),
      token: '',
      endpoint: 'peer://$peerId/$remoteId',
      protocol: ProtocolType.peer,
      connectionType: ConnectionType.websocket,
      status: AgentStatus.online,
      connectedAt: now,
      capabilities: const ['chat'],
      metadata: metadata,
      createdAt: now,
      updatedAt: now,
    );

    if (hasDb) {
      await _db.createRemoteAgent(agent);
      ChatService().markFreshLocalChannel(
        ChatService().generateChannelId(LocalUserIdentity.id, localId),
      );
      PeerConnectionManager.instance.notifyPeerListChanged();
    }
    return agent;
  }

  /// [nodeId] 为 null 表示删主机自己名下的实例，否则删指定工作节点上的。
  Future<PeerAgentManageResult> removeAgent({
    required String peerId,
    required String remoteAgentId,
    String? nodeId,
  }) async {
    final result = await manageAgents(
      peerId: peerId,
      op: 'remove',
      agentId: remoteAgentId,
      nodeId: nodeId,
    );
    if (!result.ok) return result;
    // 主机已经删掉实例。先清本机行，会话列表不必等下一轮 agent_list 或重启。
    await _deleteLocalPeerAgent(peerId: peerId, remoteAgentId: remoteAgentId);
    PeerConnectionManager.instance.notifyPeerListChanged();
    return result;
  }

  Future<void> _deleteLocalPeerAgent({
    required String peerId,
    required String remoteAgentId,
  }) async {
    final remote = remoteAgentId.trim();
    if (remote.isEmpty) return;
    final agents = await _db.getAllRemoteAgents();
    for (final agent in agents) {
      if (agent.protocol != ProtocolType.peer || agent.sourcePeerId != peerId) {
        continue;
      }
      if (agent.remoteAgentId != remote) continue;
      await _db.deleteRemoteAgent(agent.id);
      unawaited(SheAgentImpressionService.instance.removeImpression(agent.id));
    }
  }

  /// Rename the hub instance. `agent_list_resp` 的 `name` 读主机上的 label，
  /// 所以只改本机库会在下一次名单同步时被还原。
  Future<PeerAgentManageResult> renameAgent({
    required String peerId,
    required String remoteAgentId,
    required String name,
    String? nodeId,
  }) {
    return manageAgents(
      peerId: peerId,
      op: 'set_name',
      nodeId: nodeId,
      agentId: remoteAgentId,
      name: name,
    );
  }

  /// Set the hub instance's primary workspace root (absolute path).
  Future<PeerAgentManageResult> setCwd({
    required String peerId,
    required String remoteAgentId,
    required String cwd,
  }) {
    return manageAgents(
      peerId: peerId,
      op: 'set_cwd',
      agentId: remoteAgentId,
      cwd: cwd,
    );
  }

  /// Replace the hub instance's additional workspace roots (absolute paths).
  Future<PeerAgentManageResult> setAdditionalDirectories({
    required String peerId,
    required String remoteAgentId,
    required List<String> directories,
  }) {
    return manageAgents(
      peerId: peerId,
      op: 'set_additional_directories',
      agentId: remoteAgentId,
      additionalDirectories: directories,
    );
  }

  /// List directories on the Hub host (empty [path] → user home).
  Future<PeerFsBrowseResult> browseRemoteFs({
    required String peerId,
    String? path,
    String? nodeId,
    Duration timeout = const Duration(seconds: 8),
    bool waitForReconnect = true,
  }) async {
    try {
      return await sendWithReloginRetry(
        retryOnRelogin: true,
        reloginGeneration: () => PouchLoginKeeper.instance.reloginGeneration,
        waitForRelogin: (seen) =>
            PouchLoginKeeper.instance.waitForRelogin(seenGeneration: seen),
        send: () => _browseRemoteFsOnce(
          peerId: peerId,
          path: path,
          nodeId: nodeId,
          timeout: timeout,
          waitForReconnect: waitForReconnect,
        ),
      );
    } on PouchLoginRequired {
      return const PeerFsBrowseResult(
        ok: false,
        error: 'login_required',
        code: 'login_required',
      );
    } on Exception {
      return const PeerFsBrowseResult(
        ok: false,
        error: 'timeout',
        unsupported: true,
      );
    }
  }

  Future<PeerFsBrowseResult> _browseRemoteFsOnce({
    required String peerId,
    String? path,
    String? nodeId,
    required Duration timeout,
    required bool waitForReconnect,
  }) async {
    if (!waitForReconnect && !_peerIsConnected(peerId)) {
      return const PeerFsBrowseResult(ok: false, error: 'offline');
    }
    final requestId = _uuid.v4();
    final completer = Completer<PeerFsBrowseResult>();
    _pendingFsBrowse[requestId] = completer;
    final payload = <String, dynamic>{
      'type': 'fs_browse_req',
      'request_id': requestId,
      if (path != null) 'path': path,
      if (nodeId != null) 'node_id': nodeId,
    };
    final sent = await _sendInteractiveControl(
      peerId,
      payload,
      waitForReconnect: waitForReconnect,
    );
    if (!sent) {
      _pendingFsBrowse.remove(requestId);
      return const PeerFsBrowseResult(ok: false, error: 'offline');
    }
    final result = await completer.future.timeout(timeout, onTimeout: () {
      _pendingFsBrowse.remove(requestId);
      return const PeerFsBrowseResult(
        ok: false,
        error: 'timeout',
        unsupported: true,
      );
    });
    if (result.code == 'login_required') {
      throw const PouchLoginRequired();
    }
    return result;
  }

  void _onFsBrowseResp(Map<String, dynamic> data) {
    final requestId = data['request_id'] as String?;
    if (requestId == null) return;
    final completer = _pendingFsBrowse.remove(requestId);
    if (completer == null || completer.isCompleted) return;
    if (data['ok'] != true) {
      completer.complete(PeerFsBrowseResult(
        ok: false,
        error: data['error'] as String? ?? 'browse failed',
        code: data['code'] as String?,
      ));
      return;
    }
    final rawEntries = (data['entries'] as List?) ?? const [];
    final entries = <({String name, String path})>[];
    for (final item in rawEntries) {
      if (item is! Map) continue;
      final name = item['name'] as String?;
      final path = item['path'] as String?;
      if (name == null || path == null) continue;
      entries.add((name: name, path: path));
    }
    completer.complete(PeerFsBrowseResult(
      ok: true,
      path: data['path'] as String? ?? '',
      parent: data['parent'] as String?,
      entries: entries,
    ));
  }

  void _onManageResp(Map<String, dynamic> data) {
    final requestId = data['request_id'] as String?;
    if (requestId == null) return;
    final completer = _pendingManage.remove(requestId);
    if (completer == null || completer.isCompleted) return;
    final raw = (data['agents'] as List?) ?? const [];
    final agents = <PeerAgentManageEntry>[];
    for (final item in raw) {
      if (item is! Map) continue;
      agents
          .add(PeerAgentManageEntry.fromJson(Map<String, dynamic>.from(item)));
    }
    final engines = <PeerEngineEntry>[
      for (final item in (data['engines'] as List?) ?? const [])
        if (item is Map)
          PeerEngineEntry.fromJson(Map<String, dynamic>.from(item)),
    ];
    final error = data['error'] as String?;
    bool? hubStoreOk;
    String? hubStoreDevice;
    final hubStore = data['hub_store'];
    if (hubStore is Map) {
      hubStoreOk = hubStore['ok'] == true;
      final device = hubStore['device'];
      if (device is String && device.trim().isNotEmpty) {
        hubStoreDevice = device.trim();
      }
    }
    completer.complete(PeerAgentManageResult(
      ok: data['ok'] == true,
      error: error,
      agents: agents,
      engines: engines,
      unsupported: error == 'unsupported',
      createdAgentId: data['agent_id'] as String?,
      hubStoreOk: hubStoreOk,
      hubStoreDevice: hubStoreDevice,
      code: data['code'] as String?,
    ));
  }

  void _onEngineStatusResp(Map<String, dynamic> data) {
    final requestId = data['request_id'] as String?;
    if (requestId == null) return;
    final completer = _pendingEngineStatus.remove(requestId);
    if (completer == null || completer.isCompleted) return;
    final engines = <PeerEngineEntry>[
      for (final item in (data['engines'] as List?) ?? const [])
        if (item is Map)
          PeerEngineEntry.fromJson(Map<String, dynamic>.from(item)),
    ];
    final error = data['error'] as String?;
    completer.complete(PeerEngineStatusResult(
      ok: data['ok'] == true,
      error: error,
      unsupported: error == 'unsupported',
      code: data['code'] as String?,
      engines: engines,
      summary: PeerEngineStatusSummary.fromJson(data, engines),
      scannedAt: (data['scanned_at'] as num?)?.toInt() ?? 0,
    ));
  }

  void _onEngineControlResp(Map<String, dynamic> data) {
    final requestId = data['request_id'] as String?;
    if (requestId == null) return;
    final completer = _pendingEngineControl.remove(requestId);
    if (completer == null || completer.isCompleted) return;
    final error = data['error'] as String?;
    completer.complete(PeerEngineControlResult(
      ok: data['ok'] == true,
      error: error,
      code: data['code'] as String?,
      unsupported: data['code'] == 'unsupported' || error == 'unsupported',
      killed: (data['killed'] as num?)?.toInt() ?? 0,
      dropped: (data['dropped'] as num?)?.toInt() ?? 0,
    ));
  }

  /// Fetch a remote session's transcript (oldest → newest) so the app can
  /// backfill local chat history when opening a synced session. Returns `[]`
  /// on failure/timeout or when the agent can't replay.
  Future<List<PeerHistoryMessage>> fetchHistory({
    required String peerId,
    required String remoteAgentId,
    required String sessionId,
  }) async {
    final page = await _fetchHistory(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      sessionId: sessionId,
    );
    return page.messages;
  }

  /// 回包只带 `agent_id + session_id`，不带 cursor / peerId。同一会话在任意
  /// 时刻只能有一个 history 请求在飞，否则两个不同 cursor 的响应会互相错投，
  /// 后一页按前一页的 `from` 生成 `peerhist_*` id、写错游标。
  /// 用「链尾 Future」而不是「等前一个 completer」：三路并发时，后者会让
  /// 多个等待方同时醒来并互相覆盖 `_pendingHistory`。
  final Map<String, Future<void>> _historyRequestTails = {};

  /// [PeerHistoryPage.completed] 为 false 表示请求没发出或超时，和「远端确实没有正文」分开。
  Future<PeerHistoryPage> _fetchHistory({
    required String peerId,
    required String remoteAgentId,
    required String sessionId,
    String? cursor,
    int? limit,
  }) {
    final key = '$remoteAgentId::$sessionId';
    final previous = _historyRequestTails[key] ?? Future<void>.value();
    final page = previous.catchError((Object _) {}).then(
          (_) => _fetchHistoryNow(
            peerId: peerId,
            remoteAgentId: remoteAgentId,
            sessionId: sessionId,
            cursor: cursor,
            limit: limit,
          ),
        );
    // 链尾只记「这一趟什么时候结束」，不携带结果；下一趟排在它之后。
    _historyRequestTails[key] =
        page.then<void>((_) {}).catchError((Object _) {});
    return page;
  }

  Future<PeerHistoryPage> _fetchHistoryNow({
    required String peerId,
    required String remoteAgentId,
    required String sessionId,
    String? cursor,
    int? limit,
  }) async {
    final key = '$remoteAgentId::$sessionId';
    final completer = Completer<PeerHistoryPage>();
    _pendingHistory[key] = completer;
    final payload = <String, dynamic>{
      'type': 'agent_session_history_req',
      'agent_id': remoteAgentId,
      'session_id': sessionId,
    };
    if (cursor != null && cursor.isNotEmpty) payload['cursor'] = cursor;
    if (limit != null) payload['limit'] = limit;
    final send =
        debugSendControlOverride ?? PeerConnectionManager.instance.sendControl;
    final sent = await send(peerId, payload);
    if (!sent) {
      _pendingHistory.remove(key);
      if (!completer.isCompleted) {
        completer.complete(PeerHistoryPage.incomplete);
      }
      return PeerHistoryPage.incomplete;
    }
    try {
      return await completer.future.timeout(const Duration(seconds: 45));
    } catch (_) {
      _pendingHistory.remove(key);
      if (!completer.isCompleted) {
        completer.complete(PeerHistoryPage.incomplete);
      }
      return PeerHistoryPage.incomplete;
    }
  }

  int _historyJsonInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return 0;
  }

  void _onSessionHistoryResp(Map<String, dynamic> data) {
    final remoteId = data['agent_id'] as String?;
    final sessionId = data['session_id'] as String?;
    if (remoteId == null || sessionId == null) return;
    final raw = (data['messages'] as List?) ?? const [];
    final messages = raw
        .whereType<Map<String, dynamic>>()
        .map(PeerHistoryMessage.fromJson)
        .whereType<PeerHistoryMessage>()
        .toList();
    final rawCursor = data['cursor'];
    int? readCount;
    final rawReadCount = data['read_count'];
    if (rawReadCount is num) readCount = rawReadCount.toInt();
    DateTime? readAt;
    final rawReadAt = data['read_at'];
    if (rawReadAt is String && rawReadAt.isNotEmpty) {
      readAt = DateTime.tryParse(rawReadAt);
    } else if (rawReadAt is num) {
      final ms = rawReadAt.toInt();
      if (ms > 0) {
        readAt = DateTime.fromMillisecondsSinceEpoch(
          ms < 1000000000000 ? ms * 1000 : ms,
          isUtc: true,
        );
      }
    }
    final page = PeerHistoryPage(
      messages: messages,
      from: _historyJsonInt(data['from']),
      total: data.containsKey('total')
          ? _historyJsonInt(data['total'])
          : messages.length,
      cursor: rawCursor is String && rawCursor.isNotEmpty ? rawCursor : null,
      hasMore: data['has_more'] == true,
      reset: data['reset'] == true,
      completed: true,
      supportsCursor: data.containsKey('cursor'),
      readOnly: data['read_only'] == true,
      archived: data['archived'] == true,
      readCount: readCount,
      readAt: readAt,
    );
    final completer = _pendingHistory.remove('$remoteId::$sessionId');
    if (completer != null && !completer.isCompleted) completer.complete(page);
  }

  /// Fetch an agent's known sessions from the hub (agent.sessions.list relay).
  ///
  /// `null` 是没问到（发送失败、超时、帧里缺 `sessions` 或有条目解析不了）。
  /// 空列表是主机确认这名下没有会话，可以拿来把本机多出来的行清掉。两者不能
  /// 混，否则一次坏帧会把列表删光。
  Future<List<PeerRemoteSession>?> fetchSessions({
    required String peerId,
    required String remoteAgentId,
  }) {
    // 并发调用共用同一次请求；每个调用方各自守着超时，谁先放弃都不会让
    // 后来的人无限等待一个已经被移除的 completer。
    final pending = _pendingSessions[remoteAgentId];
    if (pending != null) {
      return pending.future.timeout(
        _sessionFetchTimeout,
        onTimeout: () => null,
      );
    }
    final completer = Completer<List<PeerRemoteSession>?>();
    _pendingSessions[remoteAgentId] = completer;
    return _requestSessions(peerId, remoteAgentId, completer);
  }

  static const _sessionFetchTimeout = Duration(seconds: 10);

  /// 主机认折叠视图的 Agent（`peerId|remoteAgentId`）。名单里只有私聊，外部
  /// 会话在折叠组里，所以同步时本机不再镜像它们，已有的副本一并清掉。
  final Set<String> _foldedHostAgents = <String>{};

  static String _foldedKey(String peerId, String remoteAgentId) =>
      '$peerId|$remoteAgentId';

  void _markFolded(String peerId, String remoteAgentId, bool folded) {
    final key = _foldedKey(peerId, remoteAgentId);
    if (folded) {
      _foldedHostAgents.add(key);
    } else {
      _foldedHostAgents.remove(key);
    }
  }

  @visibleForTesting
  bool isHostFolded(String peerId, String remoteAgentId) =>
      _foldedHostAgents.contains(_foldedKey(peerId, remoteAgentId));

  @visibleForTesting
  void debugHandleControl(PeerControlEvent event) => _onControl(event);

  @visibleForTesting
  void debugMarkFolded(String peerId, String remoteAgentId, bool folded) =>
      _markFolded(peerId, remoteAgentId, folded);

  /// 折叠组里某个会话的一页历史（只读记录页用）。`completed` 为假表示没问到。
  Future<PeerHistoryPage> fetchFolderSessionHistory({
    required String peerId,
    required String remoteAgentId,
    required String sessionId,
    String? cursor,
    int? limit,
  }) =>
      _fetchHistory(
        peerId: peerId,
        remoteAgentId: remoteAgentId,
        sessionId: sessionId,
        cursor: cursor,
        limit: limit,
      );

  Future<List<PeerRemoteSession>?> _requestSessions(
    String peerId,
    String remoteAgentId,
    Completer<List<PeerRemoteSession>?> completer,
  ) async {
    final sent = await PeerConnectionManager.instance.sendControl(peerId, {
      'type': 'agent_sessions_req',
      'agent_id': remoteAgentId,
      // 折叠视图：平铺名单只剩私聊，群聊 / 工作流 / 引擎客户端 / 终端收进折叠组
      // （折叠方案 §3.1）。旧主机不认 view，回的还是平铺名单，下面按回包里有没有
      // `folders` 判断。
      'view': 'folded',
    });
    if (!sent) {
      if (identical(_pendingSessions[remoteAgentId], completer)) {
        _pendingSessions.remove(remoteAgentId);
      }
      return null;
    }
    return completer.future.timeout(_sessionFetchTimeout, onTimeout: () {
      if (identical(_pendingSessions[remoteAgentId], completer)) {
        _pendingSessions.remove(remoteAgentId);
      }
      return null;
    });
  }

  void _onSessionsResp(String peerId, Map<String, dynamic> data) {
    final remoteId = data['agent_id'] as String?;
    if (remoteId == null) return;
    // 折叠组摘要 / 明细的回包带 request_id，由 HubFoldedSessions 认领；这里只收
    // 同步用的名单，否则明细页会被当成「主机确认这名下只有这些会话」去剪枝。
    if (data['request_id'] != null) return;
    _markFolded(peerId, remoteId, data.containsKey('folders'));
    final hostNow = data['now_ms'];
    if (hostNow is int && hostNow > 0) {
      _hostNowMs[peerId] = hostNow;
    }
    final completer = _pendingSessions.remove(remoteId);
    if (completer == null || completer.isCompleted) return;
    // 缺字段 / 协议漂移：没问到，不是「主机确认没有」。
    completer.complete(parsePeerSessionList(data['sessions']));
  }

  /// 单帧向主机拉取所有 Agent 的会话摘要与已读水位快照。
  Future<Map<String, List<PeerRemoteSession>>?> fetchSessionsDigest({
    required String peerId,
  }) async {
    final pending = _pendingSessionsDigest[peerId];
    if (pending != null) {
      return pending.future.timeout(
        _sessionsDigestTimeout,
        onTimeout: () => null,
      );
    }
    final completer = Completer<Map<String, List<PeerRemoteSession>>?>();
    _pendingSessionsDigest[peerId] = completer;
    final sent = await PeerConnectionManager.instance.sendControl(peerId, {
      'type': 'agent_sessions_digest_req',
      'request_id': _uuid.v4(),
      'view': 'folded',
    });
    if (!sent) {
      _pendingSessionsDigest.remove(peerId);
      return null;
    }
    return completer.future.timeout(_sessionsDigestTimeout, onTimeout: () {
      _pendingSessionsDigest.remove(peerId);
      return null;
    });
  }

  static const _sessionsDigestTimeout = Duration(seconds: 6);

  void _onSessionsDigestResp(String peerId, Map<String, dynamic> data) {
    final completer = _pendingSessionsDigest.remove(peerId);
    if (completer == null || completer.isCompleted) return;
    final rawDigests = data['digests'];
    if (rawDigests is! Map) {
      completer.complete(null);
      return;
    }
    final out = <String, List<PeerRemoteSession>>{};
    for (final entry in rawDigests.entries) {
      // 任一条目读不懂就整份快照判为「没问到」，交给逐 Agent 的 fetchSessions
      // 兜底。半份名单拿去剪枝会误删本地会话。
      final key = entry.key;
      // 折叠视图下每个 Agent 的摘要是 `{sessions, folders}`；旧主机和惜宝仍是数组。
      final value = entry.value;
      final folded = value is Map && value.containsKey('folders');
      final parsed = key is String
          ? parsePeerSessionList(value is Map ? value['sessions'] : value)
          : null;
      if (key is! String || parsed == null) {
        completer.complete(null);
        return;
      }
      _markFolded(peerId, key, folded);
      out[key] = parsed;
    }
    completer.complete(out);
  }

  /// Drop a redundant `psess_` shell when the live legacy channel already
  /// binds the same remote session id.
  Future<void> _removeDuplicatePeerSessionShell({
    required String preferredChannelId,
    required String duplicateChannelId,
  }) async {
    try {
      await _db.deleteChannelMessages(duplicateChannelId);
      await _db.deleteChannel(duplicateChannelId);
      _log.info(
        'Removed duplicate peer session channel $duplicateChannelId '
        '(kept $preferredChannelId)',
        tag: _tag,
      );
    } catch (e, st) {
      _log.warning(
        'Failed to dedupe peer session channels '
        '$duplicateChannelId → $preferredChannelId: $e\n$st',
        tag: _tag,
        error: e,
      );
    }
  }

  /// Mirror a peer agent's remote sessions into local channels (shell only).
  ///
  /// For each remote session we create/update one local channel whose id binds
  /// the remote sessionId (see [syncedPeerChannelId]). No history is pulled
  /// here — opening the channel later resumes the real upstream session on the
  /// agent-bridge side, so context stays intact without duplicating storage.
  ///
  /// Returns the number of remote sessions synced (0 if none / not enumerable).
  ///
  /// [includeClientSessions] 为 false 时不新建这个 agent 自己的官方终端 / IDE 会话。
  /// 已经在本地的那些只补上来源标签，不再当成本轮新链入。
  ///
  /// [pruneToHost] 为 true 时，本机多出来的私聊（主机名单里没有的）删掉。
  /// 只在主机确认过这份名单之后打开，超时得到的空列表不能用来删。
  ///
  /// [preserveClientSessions] 为 true 时不剪官方终端 / IDE 会话：主机关掉
  /// 「同步客户端会话」后名单本来就不含它们，不代表主机上删了。
  Future<int> syncSessions({
    required String peerId,
    required String remoteAgentId,
    required String localAgentId,
    required String userId,
    required List<PeerRemoteSession> sessions,
    bool includeClientSessions = true,
    bool pruneToHost = false,
    bool preserveClientSessions = false,
  }) async {
    if (isHostFolded(peerId, remoteAgentId)) {
      // 折叠主机：引擎客户端 / 终端会话在折叠组里，不镜像成本地频道。
      // 名单里没有它们，剪枝时本地已有的副本随之清掉，不再因为「同步开关」保留。
      includeClientSessions = false;
      preserveClientSessions = false;
    }
    if (sessions.isEmpty) {
      if (pruneToHost) {
        await _dropPeerChannelsMissingFromHost(
          localAgentId: localAgentId,
          hostSessionIds: const {},
          preserveClientSessions: preserveClientSessions,
        );
      }
      return 0;
    }
    final engine = await _localAgentEngine(localAgentId);
    String? storedOrigin(PeerRemoteSession session) => clientSessionStoreOrigin(
          engine: engine,
          source: session.source,
        );
    var linked = 0;
    for (final s in sessions) {
      if (s.isClientSession && !includeClientSessions) {
        await _stampClientOriginIfPresent(s, storedOrigin(s));
        continue;
      }
      final psessId = syncedPeerChannelId(s.sessionId);
      final legacyId = s.sessionId;
      final psessExisting = await _db.getChannelById(psessId);
      final legacyExisting = await _db.getChannelById(legacyId);
      if (legacyExisting != null && psessExisting != null) {
        await _removeDuplicatePeerSessionShell(
          preferredChannelId: legacyId,
          duplicateChannelId: psessId,
        );
      }
      final channelId = resolveLocalPeerChannelId(
        s.sessionId,
        psessExists: psessExisting != null,
        legacyExists: legacyExisting != null,
      );
      final name = SessionUtils.cleanClaudeSessionTitle(s.title) ?? 'Session';
      final existing = await _db.getChannelById(channelId);
      if (existing == null) {
        final channel = Channel.withMemberIds(
          id: channelId,
          name: name,
          type: 'dm',
          memberIds: [userId, localAgentId],
          isPrivate: true,
          sessionOrigin: storedOrigin(s),
        );
        await _db.createChannel(channel, userId);
        linked++;
      } else {
        // Channel shell may already exist from a prior sync under a previous
        // peer-agent local id (peer re-pair / agent re-inject deletes the old
        // agent row and CASCADE-removes its channel_members, but the psess_
        // channel row survives). Re-attach the current agent + user so
        // getChannelsForAgent(localAgentId) can see it again.
        final members = await _db.getChannelMemberIds(channelId);
        var repaired = false;
        if (!members.contains(userId)) {
          await _db.addChannelMember(channelId, userId);
          repaired = true;
        }
        if (!members.contains(localAgentId)) {
          await _db.addChannelMember(channelId, localAgentId);
          repaired = true;
        }
        if (repaired) linked++;
        if (existing.name != name && name.isNotEmpty) {
          // Title only. [updateChannel] also stamps updated_at = now, which
          // would make this historical session the one re-entry opens.
          await _db.updateChannelName(channelId, name);
        }
        final origin = storedOrigin(s);
        if (origin != null && existing.sessionOrigin != origin) {
          await _db.setChannelSessionOrigin(channelId, origin);
        }
      }
      // 列表顺序跟主机的活跃时间走。本机「刚打开过」不再改这个时间，
      // 否则两台客户端会按各自的浏览记录排成两份列表。
      if (s.updatedAt != null) {
        await _db.setChannelUpdatedAt(channelId, s.updatedAt!);
      }
      if (s.readAt != null) {
        await _db.upsertChannelReadWatermark(
          channelId,
          agentId: localAgentId,
          remoteSessionId: s.sessionId,
          readAtMs: s.readAt!.millisecondsSinceEpoch,
          readCount: s.readCount,
          messageCount: s.messageCount,
        );
      }
      if (s.isRead || s.readOnly) {
        await _db.markChannelMessagesAsRead(channelId, syncToHost: false);
      } else if (s.readAt != null) {
        await _db.markChannelMessagesAsReadBefore(
          channelId,
          s.readAt!,
          readCount: s.readCount,
          messageCount: s.messageCount,
          syncToHost: false,
        );
      }
    }
    final considered = sessionsMirroredForHistory(
      sessions,
      includeClientSessions: includeClientSessions,
    );
    if (considered.isNotEmpty &&
        considered.every((s) => s.isRead || s.readOnly)) {
      DateTime? maxReadAt;
      for (final s in considered) {
        final at = s.readAt ?? s.updatedAt;
        if (at != null && (maxReadAt == null || at.isAfter(maxReadAt))) {
          maxReadAt = at;
        }
      }
      await _db.markAllAgentChannelsAsRead(
        localAgentId,
        beforeOrAt: maxReadAt,
        syncToHost: false,
      );
    }
    if (pruneToHost) {
      await _dropPeerChannelsMissingFromHost(
        localAgentId: localAgentId,
        hostSessionIds: sessions.map((s) => s.sessionId).toSet(),
        preserveClientSessions: preserveClientSessions,
      );
    }
    _log.info(
      'Synced $linked/${sessions.length} remote session(s) for peer agent $localAgentId',
      tag: _tag,
    );
    _db.notifyChannelActivity();
    return linked;
  }

  /// 删掉这个 agent 下主机名单里没有的私聊，留下群绑定、She 中转、未发送的
  /// 新会话，以及正在使用 / 有回合在跑 / 刚登记到主机的会话。
  ///
  /// 名单快照可能在用户新建、打开会话之前就取好了，旧快照不能判这些会话
  /// 「主机没有」。
  Future<void> _dropPeerChannelsMissingFromHost({
    required String localAgentId,
    required Set<String> hostSessionIds,
    bool preserveClientSessions = false,
  }) async {
    final local = await _db.getChannelsForAgent(localAgentId);
    final chat = ChatService();
    final fresh = <String>{};
    final protected = <String>{..._recentlyOpenedChannelIds()};
    final activeChannelId = AppLifecycleService().activeChannelId;
    if (activeChannelId != null && activeChannelId.isNotEmpty) {
      protected.add(activeChannelId);
    }
    for (final channel in local) {
      if (chat.isFreshLocalChannel(channel.id)) fresh.add(channel.id);
      if (chat.getActiveTask(channel.id) != null) protected.add(channel.id);
    }
    final drop = peerChannelIdsAbsentFromHost(
      local: local,
      hostSessionIds: hostSessionIds,
      freshChannelIds: fresh,
      protectedChannelIds: protected,
      preserveClientSessions: preserveClientSessions,
    );
    if (drop.isEmpty) return;
    for (final id in drop) {
      await _db.deleteChannelMessages(id);
      await _db.deleteChannel(id);
    }
    _log.info(
      'Dropped ${drop.length} local session(s) not on the host for $localAgentId',
      tag: _tag,
    );
    _db.notifyChannelActivity();
  }

  /// 这个 agent 的引擎 id。官方终端 / IDE 会话的标签用它，不拿别家的名字。
  Future<String?> _localAgentEngine(String localAgentId) async {
    final agent = await _db.getRemoteAgentById(localAgentId);
    final engine = agent?.metadata['engine'];
    if (engine is! String) return null;
    final id = engine.trim();
    return id.isEmpty ? null : id;
  }

  /// 本地已有的官方终端 / IDE 会话补上来源，不新建频道。
  Future<void> _stampClientOriginIfPresent(
    PeerRemoteSession session,
    String? origin,
  ) async {
    if (origin == null) return;
    final channelId = await _localChannelIdForRemoteSession(session.sessionId);
    final existing = await _db.getChannelById(channelId);
    if (existing == null || existing.sessionOrigin == origin) return;
    await _db.setChannelSessionOrigin(channelId, origin);
  }

  final _syncingReadStatePeers = <String>{};

  /// 后台轻量同步该主机下所有远端 Agent 的会话摘要与已读水位（不拉聊天正文），
  /// 优先走单帧 `agent_sessions_digest_req` 快照，一次往返对齐全部 Agent。
  bool isWatchingTurn(String turnId) =>
      turnId.isNotEmpty && _pending.containsKey(turnId);

  /// 该频道下是否还有本机 `agent_chat` 在途回合。ChatController 用它判断
  /// 「空流式占位」是否仍属于活回合（主机自发回合不进 PouchTurnRelay）。
  /// 复用 send 路径的同一个谓词，避免两处对「活回合」的定义慢慢分叉。
  bool hasInFlightTurnForChannel(String channelId) =>
      hasInflightForChannel(channelId);

  final Map<String, DateTime> _lastReadStateSyncAt = {};
  /// 失败退避单独记，避免和随在途回合变化（25s / 60s）的成功冷却绑在一起。
  final Map<String, DateTime> _readStateFailureAt = {};
  /// 每次连接重建自增：断线前那一趟同步收尾时不能把冷却写回来。
  final Map<String, int> _readStateSyncGeneration = {};
  /// 重连时正有一趟同步在跑，等它收尾后立刻用新连接重跑。
  final Set<String> _readStateSyncRetry = {};
  /// 同步失败也要留一点退避，避免 events_sync 每批都全量重扫 SQLite。
  static const Duration _readStateFailureBackoff = Duration(seconds: 5);

  /// 连接重建后上一次同步的结果已经过期，清掉冷却让 [syncAllPeerAgentsReadState]
  /// 立刻重跑；否则重连后未读数/会话摘要会一直停在断线前的状态。
  void invalidateReadStateSync(String peerId) {
    final id = peerId.trim();
    _lastReadStateSyncAt.remove(id);
    _readStateFailureAt.remove(id);
    _readStateSyncGeneration[id] = (_readStateSyncGeneration[id] ?? 0) + 1;
    // 旧一趟还占着 _syncingReadStatePeers，新连接上的补跑会被守卫挡掉；
    // 标记一下，等旧的 finally 里接手重跑。
    if (_syncingReadStatePeers.contains(id)) {
      _readStateSyncRetry.add(id);
    }
  }

  Future<void> syncAllPeerAgentsReadState(String peerId) async {
    final id = peerId.trim();
    if (id.isEmpty || !_peerIsConnected(id)) return;
    final now = DateTime.now();
    final last = _lastReadStateSyncAt[id];
    // 活跃对话期间小批量 events_sync 很频繁，每次都扫全量 13 个 Agent 会话会
    // 争抢 SQLite 与主线程造成明显卡顿：空闲期 25s 冷却、该主机有在途回合
    // 时 60s 冷却。只按本主机的在途回合判断，别让 A 的长回合压住 B 的刷新。
    final cooldown = _hasInFlightTurnForPeer(id)
        ? const Duration(seconds: 60)
        : const Duration(seconds: 25);
    if (last != null && now.difference(last) < cooldown) return;
    final failedAt = _readStateFailureAt[id];
    if (failedAt != null &&
        now.difference(failedAt) < _readStateFailureBackoff) return;
    if (!_syncingReadStatePeers.add(id)) return;
    final generation = _readStateSyncGeneration[id] ?? 0;
    // 只有主机真的回了数据才算同步成功：全 timeout 返回 null 时不能记冷却，
    // 否则接下来 25/60s 的 events_sync 全被挡掉，未读数一直停在旧值。
    // `failed` 与「还没数据」分开：名单未注入 / 主机回空快照都不该被当成
    // 失败而进入 5s 退避，Agent 一到位就该能立刻重跑。
    var gotData = false;
    var failed = false;
    try {
      final agents = await _db.getAllRemoteAgents();
      final peerAgents = [
        for (final agent in agents)
          if (agent.metadata['source_peer_id'] == id) agent,
      ];
      if (peerAgents.isEmpty) {
        // 名单还没注入：不算成功，别把冷却记上，等 Agent 到位后立刻重跑。
        return;
      }

      final digestMap = await fetchSessionsDigest(peerId: id);
      if (digestMap != null) {
        // 空快照（主机还没注册 Agent）不算拿到数据，别把冷却记上。
        gotData = digestMap.isNotEmpty;
        for (final agent in peerAgents) {
          final remoteId =
              (agent.metadata['remote_agent_id'] as String?)?.trim() ?? '';
          if (remoteId.isEmpty) continue;
          final sessions = digestMap[remoteId];
          // 键不在快照里就别清：那是「没问到」，不是「主机确认没有」。
          if (sessions != null) {
            final clientSyncEnabled = await isClientSessionSyncEnabled(
              agent.id,
              remoteAgentId: remoteId,
            );
            await syncSessions(
              peerId: id,
              remoteAgentId: remoteId,
              localAgentId: agent.id,
              userId: 'user',
              sessions: sessions,
              pruneToHost: true,
              preserveClientSessions: !clientSyncEnabled,
            );
          }
        }
        return;
      }

      for (final agent in peerAgents) {
        final remoteId =
            (agent.metadata['remote_agent_id'] as String?)?.trim() ?? '';
        if (remoteId.isEmpty) continue;
        final sessions = await fetchSessions(
          peerId: id,
          remoteAgentId: remoteId,
        );
        if (sessions != null) {
          gotData = true;
          final clientSyncEnabled = await isClientSessionSyncEnabled(
            agent.id,
            remoteAgentId: remoteId,
          );
          await syncSessions(
            peerId: id,
            remoteAgentId: remoteId,
            localAgentId: agent.id,
            userId: 'user',
            sessions: sessions,
            pruneToHost: true,
            preserveClientSessions: !clientSyncEnabled,
          );
        }
      }
      // 逐个 fetchSessions 全部返回 null = 主机没应答，算失败要退避；
      // 但只要有一个回了数据就算成功。
      if (!gotData) failed = true;
    } catch (e) {
      // 中途某个 Agent 抛错时，前面已拿到的部分结果不能算完整成功：
      // 否则 finally 会记上 25/60s 成功冷却，那个 Agent 的未读数一直不刷新。
      gotData = false;
      failed = true;
      _log.debug('syncAllPeerAgentsReadState skipped: $e', tag: _tag);
    } finally {
      _syncingReadStatePeers.remove(id);
      // 重连后旧一趟同步收尾不能把冷却写回来（generation 已变）。
      final stillCurrent =
          (_readStateSyncGeneration[id] ?? 0) == generation;
      if (stillCurrent) {
        if (gotData) {
          _readStateFailureAt.remove(id);
          _lastReadStateSyncAt[id] = DateTime.now();
        } else if (failed) {
          // 真失败（超时 / 抛错）：只留 5s 退避，避免每次 events_sync
          // 都全量重扫 DB + 逐个 10s 超时。
          _readStateFailureAt[id] = DateTime.now();
          _lastReadStateSyncAt.remove(id);
        } else {
          // 名单未注入 / 主机回空快照：既不算成功也不算失败，
          // 不留任何冷却，Agent 一到位或下次 events_sync 立刻重跑。
          _readStateFailureAt.remove(id);
          _lastReadStateSyncAt.remove(id);
        }
      } else {
        _readStateFailureAt.remove(id);
        _lastReadStateSyncAt.remove(id);
      }
      final needsRetry = _readStateSyncRetry.remove(id);
      if (!stillCurrent || needsRetry) {
        unawaited(syncAllPeerAgentsReadState(id));
      }
    }
  }

  /// 为 `HubEventClient` 收到普通 Agent 会话（`AgentSessionStore`）实时广播的
  /// `message.created` 准备本地会话壳与发送方本地 ID，使对话列表实时更新。
  Future<({String channelId, String senderId, String senderName})>
      prepareLocalTargetForHubMessage({
    required String peerId,
    required String remoteAgentId,
    required String sessionId,
    required String rawChannelId,
    required String senderType,
    required String fallbackSenderId,
    required String fallbackSenderName,
    String? sessionTitle,
  }) async {
    final rAgent = remoteAgentId.trim();
    final rSession = sessionId.trim();
    if (rAgent.isEmpty || rSession.isEmpty) {
      return (
        channelId: rawChannelId,
        senderId: fallbackSenderId,
        senderName: fallbackSenderName,
      );
    }
    try {
      final agents = await _db.getAllRemoteAgents();
      RemoteAgent? matched;
      for (final a in agents) {
        if (a.metadata['remote_agent_id'] == rAgent &&
            a.metadata['source_peer_id'] == peerId) {
          matched = a;
          break;
        }
      }
      matched ??= agents.cast<RemoteAgent?>().firstWhere(
            (a) =>
                a != null &&
                (a.id == rAgent || a.metadata['remote_agent_id'] == rAgent),
            orElse: () => null,
          );
      final localAgentId = matched?.id ?? rAgent;
      final agentName = matched?.name ?? fallbackSenderName;
      final channelId = await _localChannelIdForRemoteSession(rSession);
      // A9-8：和 P4 卡片 / 折叠项共用同一份建壳逻辑 —— 干净的会话标题、
      // 补成员，以及后续 message.created 带 session_title 时改掉错名字。
      await ensureLocalSessionShell(
        db: _db,
        channelId: channelId,
        agentId: localAgentId,
        sessionTitle: sessionTitle,
      );
      return (
        channelId: channelId,
        senderId: senderType == 'user' ? 'user' : localAgentId,
        senderName: senderType == 'user' ? '' : agentName,
      );
    } catch (_) {
      return (
        channelId: rawChannelId,
        senderId: fallbackSenderId,
        senderName: fallbackSenderName,
      );
    }
  }

  /// 诊断：这一轮每个脏会话是因为哪一条被选中的。
  void _logDirtyReasons({
    required String localAgentId,
    required List<PeerRemoteSession> sessions,
    required List<PeerRemoteSession> dirty,
    required List<PeerRemoteSession> preliminary,
    required Set<String> emptyLocal,
    required Map<String, int> cursorTotals,
    required DateTime? lastSyncAt,
  }) {
    final byWatermark = preliminary.map((s) => s.sessionId).toSet();
    final unstamped = preliminary.where((s) => s.updatedAt == null).length;
    var noCursor = 0;
    var countDiffers = 0;
    var other = 0;
    final samples = <String>[];
    for (final session in dirty) {
      final id = session.sessionId;
      if (byWatermark.contains(id) || emptyLocal.contains(id)) continue;
      if (sessionNeedsSyncForMessageCount(session, cursorTotals)) {
        final known = cursorTotals[id];
        if (known == null) {
          noCursor++;
        } else {
          countDiffers++;
        }
        if (samples.length < 3) {
          samples.add('$id remote=${session.messageCount} cursor=$known');
        }
      } else {
        other++;
      }
    }
    _log.info(
      'Dirty reasons for $localAgentId: ${dirty.length}/${sessions.length} '
      'lastSyncAt=${lastSyncAt?.toIso8601String() ?? 'null'} '
      'watermark=${byWatermark.length} (unstamped=$unstamped) '
      'emptyLocal=${emptyLocal.length} countNoCursor=$noCursor '
      'countDiffers=$countDiffers other=$other'
      '${samples.isEmpty ? '' : ' samples=[${samples.join('; ')}]'}',
      tag: _tag,
    );
  }

  Future<String> _localChannelIdForRemoteSession(String sessionId) async {
    final psessId = syncedPeerChannelId(sessionId);
    return resolveLocalPeerChannelId(
      sessionId,
      psessExists: await _db.getChannelById(psessId) != null,
      legacyExists: await _db.getChannelById(sessionId) != null,
    );
  }

  /// Agent-level watermark for peer history incremental sync.
  Future<DateTime?> getLastHistorySyncAt(String localAgentId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(peerHistoryLastSyncPrefsKey(localAgentId));
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  /// Persist the agent-level history sync watermark (UTC ISO-8601).
  Future<void> setLastHistorySyncAt(String localAgentId, DateTime at) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      peerHistoryLastSyncPrefsKey(localAgentId),
      at.toUtc().toIso8601String(),
    );
  }

  /// 主机事件日志被裁掉一截之后调用。
  ///
  /// 事件补不回来的那些消息还在主机的会话记录里，但本地记着「已经同步到
  /// 某时刻」，增量同步不会再去看它们。所以把水位和会话游标一并作废，下次
  /// 打开会话时从头重建，把缺的那段补回来。
  Future<void> invalidateHistorySync() async {
    await _db.clearAllPeerHistoryCursors();
    final prefs = await SharedPreferences.getInstance();
    final segment = peerHistoryScopeSegment();
    final stale = prefs.getKeys().where((key) {
      final last = key.startsWith(peerHistoryLastSyncPrefsPrefix);
      final unstamped = key.startsWith(peerHistoryUnstampedPrefsPrefix);
      if (!last && !unstamped) return false;
      if (segment.isEmpty) return true;
      final prefix = last
          ? peerHistoryLastSyncPrefsPrefix
          : peerHistoryUnstampedPrefsPrefix;
      return key.startsWith('$prefix$segment');
    });
    for (final key in stale.toList()) {
      await prefs.remove(key);
    }
  }

  /// Remote session ids already mirrored while they had no `updatedAt`.
  Future<Set<String>> getSyncedUnstampedSessionIds(String localAgentId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(peerHistoryUnstampedPrefsKey(localAgentId));
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return {};
      return decoded.whereType<String>().where((id) => id.isNotEmpty).toSet();
    } catch (_) {
      return {};
    }
  }

  Future<void> setSyncedUnstampedSessionIds(
    String localAgentId,
    Set<String> ids,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final sorted = ids.toList()..sort();
    await prefs.setString(
      peerHistoryUnstampedPrefsKey(localAgentId),
      jsonEncode(sorted),
    );
  }

  /// Incrementally sync all dirty remote sessions for a peer agent.
  ///
  /// 1. Open the current channel before any other session. Local messages are
  ///    already on screen; if the channel is empty, its history is pulled to
  ///    completion and [onPrioritizedChannelDone] runs before the session list.
  ///    Entering an agent shows this session without waiting for the others.
  /// 2. Enumerate remote sessions and ensure local channel shells exist.
  /// 3. Select dirty sessions via [selectDirtySessions] (watermark + overlap).
  /// 4. Pull history for each remaining dirty session.
  /// 5. Advance the watermark to [syncStartedAt] only if every attempt finishes
  ///    without throwing.
  ///
  /// [onPrioritizedChannelDone] may run more than once: after the first page
  /// (so the chat opens) and again when that channel's history is fully
  /// mirrored (so the latest window replaces the oldest page). `written == 0`
  /// means the channel was already readable and the UI should drop its wait.
  Future<PeerAgentIncrementalSyncResult> syncAgentIncremental({
    required String peerId,
    required String remoteAgentId,
    required String localAgentId,
    required String agentName,
    required String userId,
    required String userName,
    String? prioritizeChannelId,
    Future<void> Function(int written)? onPrioritizedChannelDone,
  }) async {
    final syncStartedAt = DateTime.now().toUtc();
    final openChannelId = prioritizeChannelId;
    var prioritizedDone = false;
    String? earlyRemoteId;
    // 当前会话已在枚举其他会话之前拉完。null 表示没有提前拉。
    int? prefetchedWritten;
    if (openChannelId != null &&
        openChannelId.isNotEmpty &&
        !hasInflightForChannel(openChannelId)) {
      final remoteId =
          remoteSessionIdFromChannelId(openChannelId) ?? openChannelId;
      final resolved = resolveLocalPeerChannelId(
        remoteId,
        psessExists:
            await _db.getChannelById(syncedPeerChannelId(remoteId)) != null,
        legacyExists: await _db.getChannelById(remoteId) != null,
      );
      final stored = await _db.getPeerHistoryCursor(openChannelId);
      final count = await _db.countChannelMessages(openChannelId);
      if ((count > 0 || ChatService().isFreshLocalChannel(openChannelId)) &&
          onPrioritizedChannelDone != null) {
        // 本地已有这份聊天记录，或这是本机刚建、主机一定还没有正文的空会话。
        // 先撤掉进页等待，再去同步其他会话。
        prioritizedDone = true;
        await onPrioritizedChannelDone(0);
        await Future<void>.delayed(Duration.zero);
      } else if (resolved == openChannelId &&
          peerHistoryShouldPrefetchOpenChannel(
            localMessageCount: count,
            hasCursorRow: stored != null,
          )) {
        earlyRemoteId = remoteId;
        try {
          prefetchedWritten = await syncHistory(
            peerId: peerId,
            remoteAgentId: remoteAgentId,
            localAgentId: localAgentId,
            agentName: agentName,
            channelId: openChannelId,
            userId: userId,
            userName: userName,
            onFirstPageDone: (written) async {
              prioritizedDone = true;
              if (onPrioritizedChannelDone != null) {
                await onPrioritizedChannelDone(written);
              }
            },
          );
        } catch (e, st) {
          _log.warning(
            'Open-channel history prefetch failed for $localAgentId: $e\n$st',
            tag: _tag,
            error: e,
          );
          prefetchedWritten = -1;
        }
        final shown = prefetchedWritten;
        if (shown > 0 && onPrioritizedChannelDone != null) {
          // 第一页是最旧的一页。整段拉完再刷新一次，打开的才是最近的记录。
          prioritizedDone = true;
          await onPrioritizedChannelDone(shown);
        } else if (!prioritizedDone && onPrioritizedChannelDone != null) {
          prioritizedDone = true;
          await onPrioritizedChannelDone(0);
        }
        await Future<void>.delayed(Duration.zero);
      }
    }
    final remoteSessions = await fetchSessions(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
    );
    if (remoteSessions == null) {
      final prefetched = prefetchedWritten ?? 0;
      if (prefetched > 0) {
        return PeerAgentIncrementalSyncResult(
          currentChannelMessagesWritten: prefetched,
        );
      }
      return const PeerAgentIncrementalSyncResult();
    }
    final clientSyncEnabled = await isClientSessionSyncEnabled(
      localAgentId,
      remoteAgentId: remoteAgentId,
    );
    if (remoteSessions.isEmpty) {
      await syncSessions(
        peerId: peerId,
        remoteAgentId: remoteAgentId,
        localAgentId: localAgentId,
        userId: userId,
        sessions: remoteSessions,
        pruneToHost: true,
        preserveClientSessions: !clientSyncEnabled,
      );
      final prefetched = prefetchedWritten ?? 0;
      if (prefetched > 0) {
        return PeerAgentIncrementalSyncResult(
          currentChannelMessagesWritten: prefetched,
        );
      }
      return const PeerAgentIncrementalSyncResult();
    }

    const includeClientSessions = true;
    final linked = await syncSessions(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      localAgentId: localAgentId,
      userId: userId,
      sessions: remoteSessions,
      includeClientSessions: includeClientSessions,
      pruneToHost: true,
      preserveClientSessions: !clientSyncEnabled,
    );
    // 开关本身不在这一层判断：主机关掉时名单里根本不会带官方终端 / IDE
    // 会话。名单里带上来就是本轮该补历史的；开关重新打开后名单恢复，
    // 这些会话照常进入脏会话选择（本地还是空壳的会被优先选中）。
    final sessions = sessionsMirroredForHistory(
      remoteSessions,
      includeClientSessions: includeClientSessions,
    );
    if (sessions.isEmpty) {
      final prefetched = prefetchedWritten ?? 0;
      return PeerAgentIncrementalSyncResult(
        sessionsLinked: linked,
        currentChannelMessagesWritten: prefetched > 0 ? prefetched : 0,
      );
    }

    final lastSyncAt = await getLastHistorySyncAt(localAgentId);
    final syncedUnstamped = await getSyncedUnstampedSessionIds(localAgentId);
    final remoteSessionIds = sessions.map((s) => s.sessionId).toSet();
    final prioritizeSessionId = peerRemoteSessionIdForLocalChannel(
      prioritizeChannelId,
      knownRemoteSessionIds: remoteSessionIds,
    );
    if (!prioritizedDone &&
        prioritizeSessionId == null &&
        onPrioritizedChannelDone != null) {
      // 当前打开的会话不在远端会话名单里（例如本机新建的空单聊），
      // 先释放当前会话的进页同步等待，其余历史会话在后台继续拉取。
      prioritizedDone = true;
      await onPrioritizedChannelDone(0);
      await Future<void>.delayed(Duration.zero);
    }
    final cursorTotals = await _db.peerHistoryCursorTotalsByRemoteSession();
    final preliminary = selectDirtySessions(
      sessions,
      lastSyncAt: lastSyncAt,
      prioritizeSessionId: prioritizeSessionId,
      syncedUnstampedIds: syncedUnstamped,
    );
    final emptyLocal = <String>{};
    for (final session in sessions) {
      if (preliminary.any((item) => item.sessionId == session.sessionId)) {
        continue;
      }
      if (syncedUnstamped.contains(session.sessionId)) continue;
      final channelId =
          await _localChannelIdForRemoteSession(session.sessionId);
      if (await _db.countChannelMessages(channelId) == 0) {
        emptyLocal.add(session.sessionId);
      }
    }
    String? openEmptySessionId;
    if (openChannelId != null &&
        openChannelId.isNotEmpty &&
        await _db.countChannelMessages(openChannelId) == 0) {
      openEmptySessionId =
          remoteSessionIdFromChannelId(openChannelId) ?? openChannelId;
    }
    final dirty = assembleSessionsToSync(
      sessions: sessions,
      lastSyncAt: lastSyncAt,
      syncedUnstampedIds: syncedUnstamped,
      emptyLocalSessionIds: emptyLocal,
      cursorTotals: cursorTotals,
      prioritizeSessionId: prioritizeSessionId,
      openEmptySessionId: openEmptySessionId,
    );
    _logDirtyReasons(
      localAgentId: localAgentId,
      sessions: sessions,
      dirty: dirty,
      preliminary: preliminary,
      emptyLocal: emptyLocal,
      cursorTotals: cursorTotals,
      lastSyncAt: lastSyncAt,
    );

    var historySessionsWritten = 0;
    var totalMessagesWritten = 0;
    var currentChannelMessagesWritten = 0;
    final mirroredUnstamped = <String>{};

    // 一次增量会往几十个会话各写一条消息。通知攒到循环结束再发，
    // 会话列表和聊天页只刷新一次；打开中的会话仍由
    // onPrioritizedChannelDone 在第一页到达时直接刷新。
    _db.beginActivityBatch();
    try {
      for (final session in dirty) {
        final psessId = syncedPeerChannelId(session.sessionId);
        final legacyId = session.sessionId;
        final channelId = resolveLocalPeerChannelId(
          session.sessionId,
          psessExists: await _db.getChannelById(psessId) != null,
          legacyExists: await _db.getChannelById(legacyId) != null,
        );
        if (earlyRemoteId != null && session.sessionId == earlyRemoteId) {
          final written = prefetchedWritten;
          earlyRemoteId = null;
          prefetchedWritten = null;
          if (written != null && written >= 0) {
            if (written > 0) {
              historySessionsWritten++;
              totalMessagesWritten += written;
            }
            if (written == 0 &&
                await _db.countChannelMessages(channelId) == 0) {
              mirroredUnstamped.add(session.sessionId);
            } else if (session.updatedAt == null &&
                (written > 0 ||
                    await _db.countChannelMessages(channelId) > 0)) {
              mirroredUnstamped.add(session.sessionId);
            }
            currentChannelMessagesWritten = written;
            prioritizedDone = true;
            continue;
          }
        }
        // 只跳过后台会话：当前打开的会话即便有本机在途回合，也要把主机会话库
        // 里的提问 / 流式占位拉回来（见 [shouldSkipHistoryForInflight]）。
        final isPrioritized = prioritizeSessionId != null &&
            session.sessionId == prioritizeSessionId;
        if (shouldSkipHistoryForInflight(
          hasInflight: hasInflightForChannel(channelId),
          isPrioritized: isPrioritized,
        )) {
          _log.info(
            'skip history sync for $channelId — inflight turn in progress',
            tag: _tag,
          );
          continue;
        }
        var notifiedFirstPage = false;
        final written = await syncHistory(
          peerId: peerId,
          remoteAgentId: remoteAgentId,
          localAgentId: localAgentId,
          agentName: agentName,
          channelId: channelId,
          userId: userId,
          userName: userName,
          sessionUpdatedAt: session.updatedAt,
          onFirstPageDone: isPrioritized
              ? (pageWritten) async {
                  notifiedFirstPage = true;
                  currentChannelMessagesWritten = pageWritten;
                  prioritizedDone = true;
                  if (onPrioritizedChannelDone != null) {
                    await onPrioritizedChannelDone(pageWritten);
                  }
                }
              : null,
        );
        final fetchFailed = written < 0;
        final stored = fetchFailed ? 0 : written;
        if (stored > 0) {
          historySessionsWritten++;
          totalMessagesWritten += stored;
        }
        if (!fetchFailed &&
            stored == 0 &&
            await _db.countChannelMessages(channelId) == 0) {
          mirroredUnstamped.add(session.sessionId);
        } else if (session.updatedAt == null &&
            (stored > 0 || await _db.countChannelMessages(channelId) > 0)) {
          mirroredUnstamped.add(session.sessionId);
        }
        if (isPrioritized) {
          currentChannelMessagesWritten = stored;
          if (!notifiedFirstPage) {
            prioritizedDone = true;
            if (onPrioritizedChannelDone != null) {
              await onPrioritizedChannelDone(stored);
            }
          } else if (stored > 0 && onPrioritizedChannelDone != null) {
            // 第一页只覆盖最旧的记录。这一会话全部落库后再刷新最近一窗。
            await onPrioritizedChannelDone(stored);
          }
        }
      }
    } catch (e, st) {
      _log.warning(
        'Incremental sync aborted for $localAgentId: $e\n$st',
        tag: _tag,
        error: e,
      );
      if (!prioritizedDone &&
          prioritizeSessionId != null &&
          onPrioritizedChannelDone != null) {
        await onPrioritizedChannelDone(currentChannelMessagesWritten);
      }
      return PeerAgentIncrementalSyncResult(
        sessionsLinked: linked,
        dirtySessionCount: dirty.length,
        historySessionsWritten: historySessionsWritten,
        totalMessagesWritten: totalMessagesWritten,
        currentChannelMessagesWritten: currentChannelMessagesWritten,
        watermarkAdvanced: false,
      );
    } finally {
      _db.endActivityBatch();
    }

    // Prioritized session was not dirty — still notify so UI can clear spinner.
    if (!prioritizedDone &&
        prioritizeSessionId != null &&
        onPrioritizedChannelDone != null) {
      await onPrioritizedChannelDone(0);
    }

    final nextUnstamped = Set<String>.of(syncedUnstamped);
    for (final session in sessions) {
      if (session.updatedAt != null) nextUnstamped.remove(session.sessionId);
    }
    nextUnstamped.addAll(mirroredUnstamped);
    await setSyncedUnstampedSessionIds(localAgentId, nextUnstamped);
    // 水位记在主机的时间轴上：下次判脏是拿它比主机的 `updatedAt`，用本机
    // 时钟记就会受两端偏差影响。主机没给（旧版本）才退回本地时刻。
    final hostNow = _hostNowMs[peerId];
    await setLastHistorySyncAt(
      localAgentId,
      hostNow == null
          ? syncStartedAt
          : DateTime.fromMillisecondsSinceEpoch(hostNow, isUtc: true),
    );
    _log.info(
      'Incremental sync for $localAgentId: '
      '${dirty.length} dirty / ${sessions.length} sessions, '
      '$totalMessagesWritten message(s) written',
      tag: _tag,
    );
    return PeerAgentIncrementalSyncResult(
      sessionsLinked: linked,
      dirtySessionCount: dirty.length,
      historySessionsWritten: historySessionsWritten,
      totalMessagesWritten: totalMessagesWritten,
      currentChannelMessagesWritten: currentChannelMessagesWritten,
      watermarkAdvanced: true,
    );
  }

  /// 这个会话有没有还没补发出去的 mark_read。
  ///
  /// 有的话远端未读只是上行迟到，不是主机否定了已读，重同步时不能拿它撤销
  /// 本地已读 —— 否则红点会莫名复活，补发成功后再标回去。
  Future<bool> _hasPendingReadFor(String channelId) async {
    final ops = await _db.listPendingOps(kind: 'mark_read');
    if (ops.isEmpty) return false;
    final bare = remoteSessionIdFromChannelId(channelId) ?? channelId;
    final wanted = <String>{channelId, bare, syncedPeerChannelId(bare)};
    for (final op in ops) {
      final target = (op['target_id'] as String? ?? '').trim();
      if (target.isEmpty) continue;
      if (wanted.contains(target)) return true;
      if (wanted.contains(remoteSessionIdFromChannelId(target) ?? target)) {
        return true;
      }
    }
    return false;
  }

  /// 同一会话正在跑的 `syncHistory`。首屏（`ChatController._pullHostHistory`）
  /// 和 `syncAgentIncremental` 会几乎同时拉同一条会话；两趟各自按自己那一页的
  /// `remoteIds` 删行，后完成的会把先完成的 `peerhist_*` 行整批删掉。共用一个
  /// Future 后只有一趟真正发请求 / 写库，另一趟拿同一个结果。
  final Map<String, Future<int>> _syncHistoryFlights = {};

  /// 共用 flight 的会话时间锚点。首屏 prefetch 常常不带 `sessionUpdatedAt`，
  /// 而 incremental 那趟带；若 prefetch 先抢到 flight，正在跑的那趟会退化成
  /// `DateTime.now()`，镜像行可能排到本机较新的消息后面。后到的调用方把锚点
  /// 写进这里，写库前再读一次即可拿到较准的时间。
  final Map<String, DateTime> _syncHistoryAnchors = {};

  void _removeSyncHistoryFlight(String key, Future<int> future) {
    if (identical(_syncHistoryFlights[key], future)) {
      _syncHistoryFlights.remove(key);
      _syncHistoryAnchors.remove(key);
    }
  }

  /// Pull a synced session's transcript from the remote and mirror it locally.
  ///
  /// A stored cursor pulls only the previous tail plus new messages. No cursor
  /// pages from the start. If local `peerhist_*` rows already exist, the last
  /// page drops mirrored rows the remote no longer has. An old Hub omits
  /// `cursor`; that response is applied with the full compare and no cursor is
  /// stored. Returns the number of messages written, 0 when nothing changed,
  /// or -1 when the request failed and should be retried.
  ///
  /// [onFirstPageDone] runs after the first page is applied, before later pages.
  /// 共用 flight 的「后到一趟」只补 `sessionUpdatedAt`：它拿到的 written 是整趟
  /// 累计，不是第一页的写入数；再补一次 onFirstPageDone 会让
  /// syncAgentIncremental 的回调被调两次、且语义错乱。首屏刷新由调用方自己的
  /// `notifiedFirstPage == false` 兜底分支负责。
  Future<int> syncHistory({
    required String peerId,
    required String remoteAgentId,
    required String localAgentId,
    required String agentName,
    required String channelId,
    required String userId,
    required String userName,
    DateTime? sessionUpdatedAt,
    Future<void> Function(int written)? onFirstPageDone,
  }) async {
    final remoteSessionId =
        remoteSessionIdFromChannelId(channelId) ?? channelId;
    final key = '$peerId::$remoteAgentId::$remoteSessionId';
    if (sessionUpdatedAt != null) {
      final anchor = mergeSyncHistoryAnchor(
        _syncHistoryAnchors[key],
        sessionUpdatedAt,
      );
      if (anchor != null) _syncHistoryAnchors[key] = anchor;
    }
    final running = _syncHistoryFlights[key];
    if (running != null) {
      final written = await running;
      if (sessionUpdatedAt != null) {
        await _db.setChannelUpdatedAt(channelId, sessionUpdatedAt);
      }
      return written;
    }
    final future = _syncHistoryRun(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      localAgentId: localAgentId,
      agentName: agentName,
      channelId: channelId,
      userId: userId,
      userName: userName,
      sessionUpdatedAtOf: () => _syncHistoryAnchors[key],
      onFirstPageDone: onFirstPageDone,
      remoteSessionId: remoteSessionId,
    );
    _syncHistoryFlights[key] = future;
    unawaited(future.then<void>(
      (_) => _removeSyncHistoryFlight(key, future),
      onError: (Object _, StackTrace __) =>
          _removeSyncHistoryFlight(key, future),
    ));
    return future;
  }

  Future<int> _syncHistoryRun({
    required String peerId,
    required String remoteAgentId,
    required String localAgentId,
    required String agentName,
    required String channelId,
    required String userId,
    required String userName,
    required DateTime? Function() sessionUpdatedAtOf,
    required Future<void> Function(int written)? onFirstPageDone,
    required String remoteSessionId,
  }) async {
    final keepLocalRead = await _hasPendingReadFor(channelId);
    final stored = await _db.getPeerHistoryCursor(channelId);
    final hasMirrored = await _db.channelHasPeerhistMessages(channelId);
    var mode = peerHistoryFetchMode(storedCursor: stored?.cursor);
    var needsCleanup = mode == PeerHistoryFetchMode.rebuild && hasMirrored;
    final seenIds = <String>{};
    final request = peerHistoryHistoryRequest(
      mode: mode,
      cursor: stored?.cursor,
    );
    String? cursor = request.cursor;
    // 上面几次 DB await 给了「共用 flight 的后到调用方」补锚点的机会；整趟只
    // 在这里取一次，避免多页回放前后页用不同的合成时间基准。
    final sessionAnchor = sessionUpdatedAtOf();

    var written = 0;
    var pageIndex = 0;
    while (true) {
      final page = await _fetchHistory(
        peerId: peerId,
        remoteAgentId: remoteAgentId,
        sessionId: remoteSessionId,
        cursor: cursor,
        limit: kPeerHistoryPageLimit,
      );
      if (!page.completed) return -1;

      final step = peerHistoryStep(
        supportsCursor: page.supportsCursor,
        reset: page.reset,
        messagesEmpty: page.messages.isEmpty,
        hasMore: page.hasMore,
        pageCursor: page.cursor,
        needsCleanup: needsCleanup,
      );
      if (step.kind == PeerHistoryApplyKind.full) {
        final pageWritten = page.messages.isEmpty
            ? 0
            : await _mirrorFullHistory(
                history: page.messages,
                remoteSessionId: remoteSessionId,
                channelId: channelId,
                localAgentId: localAgentId,
                agentName: agentName,
                userId: userId,
                userName: userName,
                keepLocalRead: keepLocalRead,
                sessionUpdatedAt: sessionAnchor,
                pageReadOnly: page.readOnly || page.archived,
                pageReadCount: page.readCount,
                pageReadAt: page.readAt,
              );
        written += pageWritten;
        if (pageIndex == 0 && onFirstPageDone != null) {
          await onFirstPageDone(pageWritten);
        }
        return written;
      }
      if (step.kind == PeerHistoryApplyKind.emptyReset) {
        await _storeHistoryCursor(
          channelId: channelId,
          remoteSessionId: remoteSessionId,
          cursor: '',
          total: 0,
        );
        if (pageIndex == 0 && onFirstPageDone != null) {
          await onFirstPageDone(0);
        }
        return written;
      }

      if (step.restartCleanup) {
        mode = PeerHistoryFetchMode.rebuild;
        needsCleanup = true;
        seenIds.clear();
        await _db.deletePeerHistoryCursor(channelId);
      }

      final pageIds = <String>[
        for (var i = 0; i < page.messages.length; i++)
          peerHistoryMessageId(page.messages[i], channelId, page.from + i),
      ];
      final pageWritten = page.messages.isEmpty
          ? 0
          : await _mirrorSliceHistory(
              history: page.messages,
              from: page.from,
              remoteSessionId: remoteSessionId,
              channelId: channelId,
              localAgentId: localAgentId,
              agentName: agentName,
              userId: userId,
              userName: userName,
              keepLocalRead: keepLocalRead,
              sessionUpdatedAt: sessionAnchor,
              floorIds: needsCleanup ? seenIds : null,
              pageReadOnly: page.readOnly || page.archived,
              pageReadCount: page.readCount,
              pageReadAt: page.readAt,
            );
      written += pageWritten;
      if (page.readOnly ||
          page.archived ||
          (page.readCount != null &&
              page.total > 0 &&
              page.readCount! >= page.total)) {
        await _db.markChannelMessagesAsRead(channelId, syncToHost: false);
      }
      if (mode == PeerHistoryFetchMode.rebuild) {
        seenIds.addAll(pageIds);
      }
      if (step.finishCleanup) {
        await _dropUnseenPeerhist(channelId, seenIds);
      }
      if (step.cursorAction == PeerHistoryCursorAction.store &&
          page.cursor != null) {
        final syncedThrough = page.from + page.messages.length;
        await _storeHistoryCursor(
          channelId: channelId,
          remoteSessionId: remoteSessionId,
          cursor: page.cursor!,
          total: page.hasMore ? syncedThrough : page.total,
        );
      }

      if (pageIndex == 0 && onFirstPageDone != null) {
        await onFirstPageDone(pageWritten);
      }
      pageIndex++;
      final nextCursor = page.cursor;
      if (!page.hasMore || nextCursor == null || nextCursor.isEmpty) {
        if (written > 0) {
          _log.info(
            'Synced $written history message(s) into $channelId',
            tag: _tag,
          );
        }
        return written;
      }
      cursor = nextCursor;
    }
  }

  Future<void> _storeHistoryCursor({
    required String channelId,
    required String remoteSessionId,
    required String cursor,
    required int total,
  }) {
    return _db.upsertPeerHistoryCursor(PeerHistoryCursorEntry(
      channelId: channelId,
      remoteSessionId: remoteSessionId,
      cursor: cursor,
      total: total,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  Future<void> _dropUnseenPeerhist(
    String channelId,
    Set<String> seenIds,
  ) async {
    final stamps = await _db.listPeerhistStamps(channelId);
    final doomed = peerHistoryRebuildDeletes(
      localPeerhistIds: [for (final stamp in stamps) stamp.id],
      seenIds: seenIds,
      preserveIds: _inflightPreserveIds(channelId),
    );
    await _db.deleteMessagesByIds(doomed.toList());
  }

  Future<int> _mirrorSliceHistory({
    required List<PeerHistoryMessage> history,
    required int from,
    required String remoteSessionId,
    required String channelId,
    required String localAgentId,
    required String agentName,
    required String userId,
    required String userName,
    required bool keepLocalRead,
    DateTime? sessionUpdatedAt,
    Set<String>? floorIds,
    bool pageReadOnly = false,
    int? pageReadCount,
    DateTime? pageReadAt,
  }) async {
    if (history.isEmpty) return 0;
    _completeInflightTurnsFromRemoteHistory(
      remoteSessionId: remoteSessionId,
      history: history,
    );

    final ids = <String>[
      for (var i = 0; i < history.length; i++)
        peerHistoryMessageId(history[i], channelId, from + i),
    ];
    final existingRows = await _db.getChannelMessagesByIds(channelId, ids);
    final existingRowsById = <String, Map<String, dynamic>>{
      for (final row in existingRows)
        if (row['id'] is String) row['id'] as String: row,
    };
    final existingById = <String, DateTime>{};
    for (final row in existingRows) {
      final id = row['id'] as String?;
      final at = DateTime.tryParse(row['created_at'] as String? ?? '');
      if (id != null && at != null) existingById[id] = at;
    }

    final sliceIds = ids.toSet();
    final peerhist = await _db.listPeerhistStamps(channelId);
    DateTime? latestMirroredLocalAt;
    for (final stamp in peerhist) {
      if (sliceIds.contains(stamp.id)) continue;
      if (floorIds != null && !floorIds.contains(stamp.id)) continue;
      final at = DateTime.tryParse(stamp.createdAt);
      if (at == null) continue;
      if (latestMirroredLocalAt == null || at.isAfter(latestMirroredLocalAt)) {
        latestMirroredLocalAt = at;
      }
    }
    final createdAts = assignPeerHistoryTimestamps(
      history,
      existingById: existingById,
      sessionUpdatedAt: sessionUpdatedAt,
      latestMirroredLocalAt: latestMirroredLocalAt,
      idFor: (m, i) => peerHistoryMessageId(m, channelId, from + i),
    );

    final preserveIds = _inflightPreserveIds(channelId);
    final missingPreserve = [
      for (final id in preserveIds)
        if (!existingRowsById.containsKey(id)) id,
    ];
    if (missingPreserve.isNotEmpty) {
      final extra =
          await _db.getChannelMessagesByIds(channelId, missingPreserve);
      for (final row in extra) {
        final id = row['id'] as String?;
        if (id != null) existingRowsById[id] = row;
      }
    }
    final preservedRoleContentKeys = <String>{};
    for (final id in preserveIds) {
      final row = existingRowsById[id];
      if (row == null) continue;
      final role = (row['sender_type'] as String?) == 'user' ? 'user' : 'agent';
      preservedRoleContentKeys.add(
        peerHistoryRoleContentKey(role, row['content'] as String? ?? ''),
      );
    }

    final localRows = await _db.listNonPeerhistMessages(channelId);
    final localReadRoleContentKeys = <String>{};
    final localReadRequestIds = <String>{};
    for (final row in localRows) {
      if ((row['is_read'] as int? ?? 0) == 0) continue;
      final rowId = row['id'] as String?;
      if (rowId != null && rowId.isNotEmpty) {
        localReadRequestIds.add(rowId);
      }
      final role = (row['sender_type'] as String?) == 'user' ? 'user' : 'agent';
      localReadRoleContentKeys.add(
        peerHistoryRoleContentKey(role, row['content'] as String? ?? ''),
      );
      final rawMeta = row['metadata'];
      if (rawMeta is String && rawMeta.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawMeta);
          if (decoded is Map && decoded['request_id'] is String) {
            localReadRequestIds.add(decoded['request_id'] as String);
          }
        } catch (_) {}
      }
    }

    final indexes = peerHistorySliceWriteIndexes(
      history: history,
      from: from,
      channelId: channelId,
      existingById: existingRowsById,
      createdAts: createdAts,
      keepLocalRead: keepLocalRead,
    );
    final inserts = <StoredMessageInsert>[];
    for (final i in indexes) {
      final message = history[i];
      final msgId = ids[i];
      if (!existingRowsById.containsKey(msgId) &&
          preservedRoleContentKeys.contains(
            peerHistoryRoleContentKey(message.role, message.content),
          )) {
        continue;
      }
      final globalIndex = from + i;
      final createdAt = createdAts[i];
      final forceRead = pageReadOnly ||
          message.role == 'user' ||
          (pageReadCount != null && globalIndex < pageReadCount) ||
          (pageReadAt != null && !createdAt.isAfter(pageReadAt)) ||
          localReadRoleContentKeys.contains(
            peerHistoryRoleContentKey(message.role, message.content),
          ) ||
          (message.messageId != null &&
              localReadRequestIds.contains(message.messageId));
      inserts.add(_historyStoredRow(
        message: message,
        id: msgId,
        channelId: channelId,
        userId: userId,
        userName: userName,
        localAgentId: localAgentId,
        agentName: agentName,
        createdAt: createdAt,
        existingRow: existingRowsById[msgId],
        forceRead: forceRead,
      ));
    }
    await _db.createMessages(inserts);

    final toDelete = localMessageIdsToDeleteOnPeerHistorySync(
      localRows: [
        for (final row in localRows)
          PeerHistorySyncLocalRow(
            id: row['id'] as String? ?? '',
            senderType: row['sender_type'] as String? ?? '',
            content: row['content'] as String? ?? '',
            metadataJson: row['metadata'] as String?,
            replyToId: row['reply_to_id'] as String?,
          ),
      ],
      remoteIds: peerHistorySliceDeleteRemoteIds(
        sliceIds: sliceIds,
        localPeerhistIds: [for (final stamp in peerhist) stamp.id],
      ),
      remoteRoleContentKeys: {
        for (final message in history)
          peerHistoryRoleContentKey(message.role, message.content),
      },
      preserveIds: preserveIds,
      remoteAgentContents: [
        for (final message in history)
          if (message.role != 'user') message.content,
      ],
      remoteTranscript: [
        for (final message in history)
          PeerHistoryRemoteEntry(role: message.role, content: message.content),
      ],
    );
    await _db.deleteMessagesByIds(toDelete.toList());
    if (AppLifecycleService().shouldSuppressNotification(channelId)) {
      await _db.markChannelMessagesAsRead(channelId);
    }
    return inserts.length;
  }

  Future<int> _mirrorFullHistory({
    required List<PeerHistoryMessage> history,
    required String remoteSessionId,
    required String channelId,
    required String localAgentId,
    required String agentName,
    required String userId,
    required String userName,
    required bool keepLocalRead,
    DateTime? sessionUpdatedAt,
    bool pageReadOnly = false,
    int? pageReadCount,
    DateTime? pageReadAt,
  }) async {
    if (history.isEmpty) return 0;

    // Group/workflow turns stream on the group channel but persist on this
    // session. If the remote already wrote the assistant reply, finish the
    // local wait — a missed agent_done must not block the whole stage.
    _completeInflightTurnsFromRemoteHistory(
      remoteSessionId: remoteSessionId,
      history: history,
    );

    final existing = await _db.getChannelMessages(channelId, limit: 2000);
    final existingAsc = existing.reversed.toList();
    final existingById = <String, DateTime>{};
    final existingRowsById = <String, Map<String, dynamic>>{};
    final localReadRoleContentKeys = <String>{};
    final localReadRequestIds = <String>{};
    for (final row in existingAsc) {
      final id = row['id'] as String?;
      final rawAt = row['created_at'] as String?;
      if (id == null || rawAt == null) continue;
      existingRowsById[id] = row;
      final at = DateTime.tryParse(rawAt);
      if (at != null) existingById[id] = at;
      if (!id.startsWith('peerhist_') && (row['is_read'] as int? ?? 0) != 0) {
        localReadRequestIds.add(id);
        final role =
            (row['sender_type'] as String?) == 'user' ? 'user' : 'agent';
        localReadRoleContentKeys.add(
          peerHistoryRoleContentKey(role, row['content'] as String? ?? ''),
        );
        final rawMeta = row['metadata'];
        if (rawMeta is String && rawMeta.isNotEmpty) {
          try {
            final decoded = jsonDecode(rawMeta);
            if (decoded is Map && decoded['request_id'] is String) {
              localReadRequestIds.add(decoded['request_id'] as String);
            }
          } catch (_) {}
        }
      }
    }

    final remoteIds = <String>{
      for (var i = 0; i < history.length; i++)
        peerHistoryMessageId(history[i], channelId, i),
    };
    // Lower bound for a synthesized batch, restricted to rows this transcript
    // owns. A live local row the remote does not have yet is genuinely newer
    // than the batch and must stay below it.
    DateTime? latestMirroredLocalAt;
    for (final entry in existingById.entries) {
      if (!remoteIds.contains(entry.key)) continue;
      final at = entry.value;
      if (latestMirroredLocalAt == null || at.isAfter(latestMirroredLocalAt)) {
        latestMirroredLocalAt = at;
      }
    }
    final createdAts = assignPeerHistoryTimestamps(
      history,
      existingById: existingById,
      sessionUpdatedAt: sessionUpdatedAt,
      latestMirroredLocalAt: latestMirroredLocalAt,
      idFor: (m, i) => peerHistoryMessageId(m, channelId, i),
    );

    // Skip the rewrite when text already matches. A later stamp on the same
    // text is repeated-sync drift (unstamped IDE turns re-anchored to now)
    // and must not move this session above a newer local conversation.
    if (!peerHistoryNeedsRewrite(
      history: history,
      existingAsc: existingAsc,
      createdAts: createdAts,
      keepLocalRead: keepLocalRead,
    )) {
      return 0;
    }

    // Live rows of a turn still in flight (the user's prompt, the streaming
    // partial). They stay put below, so the remote copy of the same text must
    // not be written as a second row.
    final preserveIds = <String>{};
    for (final rec in snapshotInflightTurns()) {
      if (rec.channelId != channelId) continue;
      if (rec.userMessageId.isNotEmpty) preserveIds.add(rec.userMessageId);
      if (rec.partialMessageId != null && rec.partialMessageId!.isNotEmpty) {
        preserveIds.add(rec.partialMessageId!);
      }
    }
    final preservedRoleContentKeys = <String>{};
    for (final id in preserveIds) {
      final row = existingRowsById[id];
      if (row == null) continue;
      final role = (row['sender_type'] as String?) == 'user' ? 'user' : 'agent';
      preservedRoleContentKeys.add(
        peerHistoryRoleContentKey(role, row['content'] as String? ?? ''),
      );
    }

    final remoteRoleContentKeys = <String>{};
    final remoteAgentContents = <String>[];
    final inserts = <StoredMessageInsert>[];
    for (var i = 0; i < history.length; i++) {
      final m = history[i];
      final isUser = m.role == 'user';
      final msgId = peerHistoryMessageId(m, channelId, i);
      remoteRoleContentKeys.add(peerHistoryRoleContentKey(m.role, m.content));
      if (!isUser) remoteAgentContents.add(m.content);
      // An in-flight local row already shows this text, and the UI is still
      // writing to it. Adding the `peerhist_*` twin now would double the bubble
      // and orphan the partial's reply link. The next sync — after the turn
      // settles and the row loses its reprieve — mirrors it and drops the local
      // copy, so the channel still converges on the remote transcript.
      if (!existingRowsById.containsKey(msgId) &&
          preservedRoleContentKeys
              .contains(peerHistoryRoleContentKey(m.role, m.content))) {
        continue;
      }
      // Fold the reconstructed progress section (thinking/tools/plan) into the
      // same metadata shape the live stream produces — the bubble renders it
      // as one collapsible block above the answer.
      final display = peerHistoryDisplayFields(
        m,
        baseMetadata: peerHistoryMessageMetadata(m),
      );
      final existingRow = existingRowsById[msgId];
      final metadata = metadataPreservingProgress(
        incoming: display.metadata,
        existingMetadataJson: existingRow?['metadata'] as String?,
      );
      final createdAt = createdAts[i];
      final forceRead = pageReadOnly ||
          isUser ||
          (pageReadCount != null && i < pageReadCount) ||
          (pageReadAt != null && !createdAt.isAfter(pageReadAt)) ||
          localReadRoleContentKeys.contains(
            peerHistoryRoleContentKey(m.role, m.content),
          ) ||
          localReadRoleContentKeys.contains(
            peerHistoryRoleContentKey(m.role, display.content),
          ) ||
          (m.messageId != null && localReadRequestIds.contains(m.messageId));
      final isRead = forceRead
          ? 1
          : preservedReadStateForHistorySync(
              remote: m,
              existingRow: existingRow,
            );
      inserts.add(
        StoredMessageInsert(
          id: msgId,
          channelId: channelId,
          senderId: isUser ? userId : localAgentId,
          senderType: isUser ? 'user' : 'agent',
          senderName: isUser ? userName : agentName,
          content: display.content,
          messageType: m.messageType ?? 'text',
          metadata: metadata,
          // ConflictAlgorithm.replace rewrites the whole row, so the reply link
          // has to be carried over explicitly — it is the only causal edge
          // MessageUtils.orderForDisplay can fall back on when stamps are coarse.
          replyToId: peerHistoryReplyToId(m.replyTo) ??
              existingRow?['reply_to_id'] as String?,
          createdAt: createdAt,
          isRead: isRead,
          conflictAlgorithm: ConflictAlgorithm.replace,
        ),
      );
    }
    await _db.createMessages(inserts);

    // Drop stale remote-mirrored rows, but keep the live rows collected above:
    // deleting a mid-turn bubble would make the previous assistant reply look
    // like the answer to the new message.
    final localRows = existingAsc.map((row) {
      return PeerHistorySyncLocalRow(
        id: row['id'] as String? ?? '',
        senderType: row['sender_type'] as String? ?? '',
        content: row['content'] as String? ?? '',
        metadataJson: row['metadata'] as String?,
        replyToId: row['reply_to_id'] as String?,
      );
    });
    final toDelete = localMessageIdsToDeleteOnPeerHistorySync(
      localRows: localRows,
      remoteIds: remoteIds,
      remoteRoleContentKeys: remoteRoleContentKeys,
      preserveIds: preserveIds,
      remoteAgentContents: remoteAgentContents,
      remoteTranscript: [
        for (final m in history)
          PeerHistoryRemoteEntry(role: m.role, content: m.content),
      ],
    );
    await _db.deleteMessagesByIds(toDelete.toList());

    // User is actively viewing this channel — synced rows must not resurrect
    // unread (covers the loadMessages ↔ syncHistory race on chat entry).
    if (AppLifecycleService().shouldSuppressNotification(channelId)) {
      await _db.markChannelMessagesAsRead(channelId);
    }
    return history.length;
  }

  Set<String> _inflightPreserveIds(String channelId) {
    final preserveIds = <String>{};
    for (final rec in snapshotInflightTurns()) {
      if (rec.channelId != channelId) continue;
      if (rec.userMessageId.isNotEmpty) preserveIds.add(rec.userMessageId);
      final partial = rec.partialMessageId;
      if (partial != null && partial.isNotEmpty) preserveIds.add(partial);
    }
    return preserveIds;
  }

  StoredMessageInsert _historyStoredRow({
    required PeerHistoryMessage message,
    required String id,
    required String channelId,
    required String userId,
    required String userName,
    required String localAgentId,
    required String agentName,
    required DateTime createdAt,
    required Map<String, dynamic>? existingRow,
    bool forceRead = false,
  }) {
    final isUser = message.role == 'user';
    final display = peerHistoryDisplayFields(
      message,
      baseMetadata: peerHistoryMessageMetadata(message),
    );
    return StoredMessageInsert(
      id: id,
      channelId: channelId,
      senderId: isUser ? userId : localAgentId,
      senderType: isUser ? 'user' : 'agent',
      senderName: isUser ? userName : agentName,
      content: display.content,
      messageType: message.messageType ?? 'text',
      metadata: display.metadata,
      replyToId: peerHistoryReplyToId(message.replyTo) ??
          existingRow?['reply_to_id'] as String?,
      createdAt: createdAt,
      isRead: forceRead
          ? 1
          : preservedReadStateForHistorySync(
              remote: message,
              existingRow: existingRow,
            ),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  void _completeInflightTurnsFromRemoteHistory({
    required String remoteSessionId,
    required List<PeerHistoryMessage> history,
  }) {
    final lines = [
      for (final m in history)
        if (m.metadata?['kind'] != 'file_delivery')
          RemoteHistoryLine(role: m.role, content: m.content),
    ];
    for (final entry in _pending.entries.toList()) {
      final requestId = entry.key;
      final p = entry.value;
      if (p.completer.isCompleted) continue;
      final reply = settlingReplyFromRemoteTranscript(
        inflightSessionId: p.sessionId,
        syncedRemoteSessionId: remoteSessionId,
        history: lines,
        receivedContent: p.answerContent,
      );
      if (reply == null) continue;
      _log.info(
        'completing inflight turn $requestId from remote transcript '
        'session=$remoteSessionId (${reply.length} chars)',
        tag: _tag,
      );
      _finishPending(requestId, {'content': reply});
    }
  }

  /// Cached slash commands for an agent (by local agent id). Empty until the
  /// prefetch (triggered on agent_list_resp) completes.
  List<SlashCommandInfo> getSlashCommands(String localAgentId) =>
      _commandsCache[localAgentId] ?? const [];

  /// Stream of slash-command list updates for a peer agent (by local agent id).
  Stream<List<SlashCommandInfo>> slashCommandsStream(String localAgentId) {
    return _slashCommandsStreams
        .putIfAbsent(
          localAgentId,
          () => StreamController<List<SlashCommandInfo>>.broadcast(),
        )
        .stream;
  }

  /// Ensure slash commands are cached for [localAgentId]. Skips the request
  /// only after a refresh on the current connection; a warmed disk cache is
  /// shown immediately but still refreshed once the peer is up.
  Future<void> ensureCommandsForLocalAgent(String localAgentId) async {
    if (_commandsFreshThisConnection.contains(localAgentId)) return;
    final agent = await _db.getRemoteAgentById(localAgentId);
    if (agent == null || !agent.isPeerAgent) return;
    final peerId = agent.sourcePeerId;
    final remoteId = agent.remoteAgentId;
    if (peerId == null || remoteId == null) return;
    if (_commandsFreshThisConnection.contains(remoteId)) return;
    final connected = debugConnectedPeerIdsOverride?.contains(peerId) ??
        PeerConnectionManager.instance.connectedPeerIds.contains(peerId);
    if (!connected) return;
    await fetchCommands(peerId: peerId, remoteAgentId: remoteId);
  }

  /// Fetch an agent's slash commands from the hub (agent.commands.list relay).
  Future<List<SlashCommandInfo>> fetchCommands({
    required String peerId,
    required String remoteAgentId,
  }) async {
    if (_pendingCommands.containsKey(remoteAgentId)) {
      return _pendingCommands[remoteAgentId]!.future;
    }
    final completer = Completer<List<SlashCommandInfo>>();
    _pendingCommands[remoteAgentId] = completer;
    final sent = await _sendMetaControl(peerId, {
      'type': 'agent_commands_req',
      'agent_id': remoteAgentId,
    });
    if (!sent) {
      _pendingCommands.remove(remoteAgentId);
      return const [];
    }
    // Generous timeout: on a cold agent-bridge subprocess the hub now warms
    // the command cache via a throwaway session, which can take longer than
    // a simple RPC round trip (see PeerAcpClient.commands()).
    return completer.future.timeout(const Duration(seconds: 15), onTimeout: () {
      _pendingCommands.remove(remoteAgentId);
      return const [];
    });
  }

  void _onCommandsResp(String peerId, Map<String, dynamic> data) {
    final remoteId = data['agent_id'] as String?;
    if (remoteId == null) return;
    _applyCommandsResp(
      remoteId,
      _parseCommandList(data['commands']),
      peerId: peerId,
      rev: _nonEmpty(data['rev']),
    );
  }

  void _applyCommandsResp(
    String remoteId,
    List<SlashCommandInfo> commands, {
    String? peerId,
    bool completePending = true,
    String? rev,
  }) {
    _commandsCache[remoteId] = commands;
    _commandsFreshThisConnection.add(remoteId);
    if (peerId != null && peerId.isNotEmpty) {
      _commandsFreshPeer[remoteId] = peerId;
    }
    _rememberCommands(remoteId, commands, rev: rev);
    // Mirror ACP's snapshot hook so the "/" resolver can read from either path.
    ChatService.slashCommandsSnapshotHook?.call(remoteId, commands);
    final stream = _slashCommandsStreams[remoteId];
    if (stream != null && !stream.isClosed) {
      stream.add(List.unmodifiable(commands));
    }
    if (!completePending) return;
    final completer = _pendingCommands.remove(remoteId);
    if (completer != null && !completer.isCompleted) {
      completer.complete(commands);
    }
  }

  /// AskUserQuestion（ACP `elicitation/create`）被 hub 收成一张表单。
  /// 占用和工具审批同一道闸门，用户填表期间回合不会被空闲超时关掉。
  void _onFormReq(String peerId, Map<String, dynamic> data) {
    final requestId = data['request_id'] as String?;
    final approvalId = data['approval_id'] as String? ?? '';
    if (requestId == null || approvalId.isEmpty) {
      _log.warning('agent_form_req: missing request_id or approval_id',
          tag: 'PeerApproval');
      return;
    }
    final stored = _submittedForms[approvalId];
    if (stored != null) {
      unawaited(PeerConnectionManager.instance.sendControl(peerId, {
        'type': 'agent_form_resp',
        'approval_id': approvalId,
        'action': stored['action'] ?? 'accept',
        if (stored['content'] != null) 'content': stored['content'],
        // 补发的卡帧带归属；自动重答也要带上，否则老帧在别的会话里重放时
        // 主机跳过会话校验，把 B 会话的等待位解掉。
        if (_frameChannelId(data).isNotEmpty)
          'channel_id': _frameChannelId(data),
      }));
      return;
    }
    final pending = _pending[requestId];
    if (_approvalToRequest.containsKey(approvalId)) {
      return;
    }
    // hub 会在手机重连后把没答过的卡片补发回来，但那时未必还有能投递的地方：
    // `_pending` 可能已被 resume 重试耗尽清掉，或者 turn 刚从磁盘恢复、UI 还
    // 没重新挂上 onForm。这两种都不能静默丢弃 —— 主机只会按
    // `SHEPAW_ACP_APPROVAL_SECS`（默认 30 分钟）等，过了就自己降级往下跑，
    // 卡片丢了等于用户连「回答的机会」都没有，只能眼看整轮替他做决定。
    if (pending == null || pending.onForm == null) {
      _republishOrphanForm(
        peerId: peerId,
        requestId: requestId,
        approvalId: approvalId,
        data: data,
        hasPendingTurn: pending != null,
        // 卡片是广播过来的、本机没发起过这一轮时，`_requestAgents` 和 `_pending`
        // 都没有记录；帧里的 `agent_id` 就是远端 agent id，靠它把卡路由到会话。
        remoteAgentId: _requestAgents[requestId]?.remoteAgentId ??
            pending?.remoteAgentId ??
            data['agent_id'] as String?,
      );
    }
    if (pending == null) {
      return;
    }
    pending.openApprovals++;
    pending.lastApprovalOpenedAt = DateTime.now();
    _approvalToRequest[approvalId] = requestId;
    _openFormFrames[approvalId] = Map<String, dynamic>.from(data)
      ..['_peer_id'] = peerId
      ..['_remote_agent_id'] = pending.remoteAgentId;
    _capFrames(_openFormFrames);
    // 先落库再交给 UI：卡片只活在流式气泡的内存 metadata 里的话，
    // 聊天页重开/控制器重建/DB reconcile 都会让它消失，而主机还在等。
    // 帧里的归属是主机按发起回合写的，权威；pending.channelId 只是本机发起
    // 回合时的频道快照。两者不一致时以帧为准，否则多会话并发会把 B 的卡
    // 按 A 的频道落库。
    final frameChannel = _frameChannelId(data);
    // pending.channelId 是本机频道 id（可能带 `psess_`），统一换算成主机会话口径。
    final cardChannel = frameChannel.isNotEmpty
        ? frameChannel
        : hostSessionIdForChannel(pending.channelId);
    if (frameChannel.isNotEmpty &&
        frameChannel != hostSessionIdForChannel(pending.channelId)) {
      _log.warning(
        'agent_form_req: frame channel != pending channel '
        'approvalId=$approvalId frame=$frameChannel '
        'pending=${pending.channelId}',
        tag: 'PeerApproval',
      );
    }
    if (pending.channelId.isNotEmpty) {
      // 帧归属和发起回合不一致时不能再按 A 的频道写行：确定性 id 只有一条，
      // 写错频道后 B 永远加载不到，A 的轮询又会拿 A 的 channel 把这张活卡
      // 判成 gone 删掉。改成按帧里的会话解析本机频道再落库。
      unawaited(_persistFormCardForFrame(
        pendingChannelId: pending.channelId,
        frameChannel: frameChannel,
        peerId: peerId,
        remoteAgentId: pending.remoteAgentId,
        senderId: pending.localAgentId,
        senderName: pending.agentName,
        data: {
          'form_id': approvalId,
          'request_id': requestId,
          'title': data['title'] ?? '',
          if (data['description'] != null) 'description': data['description'],
          'fields': data['fields'] is List ? data['fields'] : const <dynamic>[],
          'peer_form': {'peer_id': peerId, 'approval_id': approvalId},
          'channel_id': cardChannel,
        },
      ));
    }
    final fields = data['fields'];
    pending.onForm?.call({
      'form_id': approvalId,
      'request_id': requestId,
      'title': data['title'] ?? '',
      if (data['description'] != null) 'description': data['description'],
      'fields': fields is List ? fields : const <dynamic>[],
      'peer_form': {
        'peer_id': peerId,
        'approval_id': approvalId,
      },
      // 卡片归属的会话；聊天页据此决定要不要画在当前列表里。
      'channel_id': cardChannel,
    });
  }

  /// 帧归属与发起回合不一致时，把确定性卡片行落到帧指向的本机会话。
  Future<void> _persistFormCardForFrame({
    required String pendingChannelId,
    required String frameChannel,
    required String peerId,
    required String remoteAgentId,
    required String senderId,
    required String senderName,
    required Map<String, dynamic> data,
  }) async {
    var channelId = pendingChannelId;
    if (frameChannel.isNotEmpty &&
        frameChannel != hostSessionIdForChannel(pendingChannelId) &&
        getIt.isRegistered<LocalDatabaseService>()) {
      final resolved = await _localChannelIdForCard(
        peerId: peerId,
        remoteAgentId: remoteAgentId,
        hostChannelId: frameChannel,
      );
      if (resolved != null && resolved.isNotEmpty) channelId = resolved;
      // `_localChannelIdForCard` 在频道还没镜像时会返回 `psess_` 壳。孤儿
      // 路径会先建壳再落卡，这里 pending != null 不走那儿，得自己补上，
      // 否则消息行指向一个会话列表里不存在的频道，横幅也点不开。
      if (frameChannel.startsWith('flow_') &&
          await _db.getChannelById(channelId) == null) {
        await ensureFlowSessionShell(
          channelId: channelId,
          agentId: senderId,
          title: (data['title'] as String?) ?? '',
          db: _db,
        );
      }
    }
    await persistFormCard(
      channelId: channelId,
      senderId: senderId,
      senderName: senderName,
      formData: data,
    );
  }

  /// 回合内没等到回答：主机把卡片交到 deferred 表，这一轮随后收束。
  ///
  /// 只做记账：卡片不能继续占着旧回合的审批额度（否则随后的 `agent_done`
  /// 会被 [_onDone] 无限缓冲），也不能被旧回合的收尾路径收掉。作答时由
  /// [submitForm] 走 App 自己的新回合。
  Future<void> _onFormDeferred(String peerId, Map<String, dynamic> data) async {
    final requestId = data['request_id'] as String? ?? '';
    final approvalId = data['approval_id'] as String? ?? '';
    if (approvalId.isEmpty) {
      _log.warning('agent_form_deferred: missing approval_id',
          tag: 'PeerApproval');
      return;
    }
    final submitted = _submittedForms[approvalId];
    // 补发的帧可能晚于本机回合外提交的答案：别再把它放回可答状态，
    // 否则会重复开一轮。
    if (submitted != null && submitted['deferred'] == true) {
      _log.info(
        'agent_form_deferred: approvalId=$approvalId already submitted — ignore',
        tag: 'PeerApproval',
      );
      return;
    }
    // 回合内提交过，主机却还是等到超时转了 deferred：引擎没拿到这份答案 ——
    // 要么帧丢了（半开连接上发送也会「成功」），要么它和超时擦肩而过、被主机
    // 当成回合外作答收掉了卡。两种情况都得另开一轮把答案带过去。卡片在库里
    // 退回可答（预填刚才的答案）；聊天页开着时由它直接用这份答案续上（见
    // `ChatController._handleFormDeferred`），没开着就等用户回来再点一次。
    final reopened = submitted != null;
    if (reopened) {
      _submittedForms.remove(approvalId);
      _log.warning(
        'agent_form_deferred: approvalId=$approvalId was submitted in-turn '
        'but never reached the host — reopening card',
        tag: 'PeerApproval',
      );
    }
    final pending = _pending[requestId];
    if (pending != null && pending.openApprovals > 0) {
      pending.openApprovals--;
      if (pending.openApprovals == 0) pending.idleSince = DateTime.now();
    }
    final knownInline = _approvalToRequest.remove(approvalId) != null;
    _orphanedApprovals.remove(approvalId);
    final orphan = _orphanedForms.remove(approvalId);
    _deferredForms[approvalId] = requestId;
    _openFormFrames[approvalId]?['deferred'] = true;
    if (_deferredForms.length > 50) {
      _deferredForms.remove(_deferredForms.keys.first);
    }
    _log.info(
      'agent_form_deferred: approvalId=$approvalId requestId=$requestId',
      tag: 'PeerApproval',
    );
    if (orphan != null) {
      // 卡片本地有留底但还没投出去：把 deferred 一起记下，聊天页后开时
      // 仍按「回合外等待」渲染。
      _orphanedForms[approvalId] = Map<String, dynamic>.from(orphan)
        ..['deferred'] = true;
    } else if (!knownInline && !reopened) {
      // 重连补发 / 另一台设备第一次看到这张卡：本地没有卡，走孤儿表单
      // 投出去。只记账不渲染的话，这张卡在这些设备上等于不存在。
      _republishOrphanForm(
        peerId: peerId,
        requestId: requestId,
        approvalId: approvalId,
        data: {...data, 'deferred': true},
        hasPendingTurn: pending != null,
        remoteAgentId: _requestAgents[requestId]?.remoteAgentId ??
            pending?.remoteAgentId ??
            data['agent_id'] as String?,
      );
    }
    // 先把 deferred 写进卡片行，再结束回合并通知 UI：回合结束可能触发
    // loadMessages，晚到的写入会被数据库里的旧快照盖掉。
    // 提交时的落库是异步的：先等它写完，否则它晚到一步又把 submitted_values
    // 写回去，卡片在库里就成了「已提交」、再也答不了。
    if (reopened) await _formSubmitWrites.remove(approvalId);
    await _persistFormDeferred(
      approvalId,
      requestId,
      peerId,
      reopen: reopened,
    );
    _tryCompleteBufferedDone(requestId);
    if (!_formDeferredController.isClosed) {
      _formDeferredController.add(
        (approvalId: approvalId, requestId: requestId, reopened: reopened),
      );
    }
    // 独立卡片一出现就表示旧回合已经结束：不能继续挂着等用户回答。主机还要
    // 等引擎吃完 session/cancel（最多 cancel_grace），真正的 agent_done 会晚
    // 几秒才到；这里立刻按 deferred 收掉本轮。那一帧随后到达时 `_pending`
    // 已经摘掉，会被 [_onDone] 忽略。
    _onDone({
      'request_id': requestId,
      'content': '',
      'deferred': true,
      'end_reason': 'deferred',
    });
  }

  /// 把 `deferred: true` 写进卡片行。乱序时旧回合的 `turn_ended` 可能已经
  /// 写了 `closed`，这里把它清掉 —— 这张卡并没有作废，它在等用户以后点。
  Future<void> _persistFormDeferred(
    String approvalId,
    String requestId,
    String peerId, {
    bool reopen = false,
  }) async {
    if (!getIt.isRegistered<LocalDatabaseService>()) return;
    try {
      final row = await _db.getMessageById(
        PeerApprovalPayload.formCardMessageId(approvalId),
      );
      if (row == null) {
        // 这张卡不在本机发起过的那条流里（别的设备问的、或本地还没落行）：
        // 没有可更新的行，等下次补发时按 deferred 帧正常渲染。
        return;
      }
      await _writeClosedMetadata(
        row,
        (metadata) => metadataMarkingFormDeferred(
          metadata,
          interactionId: approvalId,
          reopen: reopen,
        ),
      );
    } catch (e) {
      _log.warning(
        'persist form deferred failed: approvalId=$approvalId '
        'requestId=$requestId peerId=$peerId $e',
        tag: 'PeerApproval',
        error: e,
      );
    }
  }

  /// 恢复在途回合时收到的表单。
  ///
  /// 恢复路径没有 `sendChat` 的 `onForm` 回调，卡片也不能再贴回流式气泡
  /// （重开页面会从 SQLite 再载出一条确定性卡片行）。按孤儿卡投给聊天页，
  /// 最终落到同一条 `peer_form_<approval_id>` 消息上。
  void surfaceRestoredForm(Map<String, dynamic> data) {
    final form = Map<String, dynamic>.from(data);
    final peerForm = form['peer_form'];
    final rawFormId = form['form_id']?.toString() ?? '';
    final approvalId = rawFormId.isNotEmpty
        ? rawFormId
        : (peerForm is Map ? peerForm['approval_id']?.toString() ?? '' : '');
    final requestId = form['request_id']?.toString() ?? '';
    final peerId = peerForm is Map ? peerForm['peer_id']?.toString() ?? '' : '';
    final remoteAgentId =
        _pending[requestId]?.remoteAgentId ?? form['agent_id']?.toString();
    if (approvalId.isEmpty || requestId.isEmpty || peerId.isEmpty) {
      _log.warning(
        'restored form cannot be surfaced: approvalId=$approvalId '
        'requestId=$requestId peerId=$peerId',
        tag: 'PeerApproval',
      );
      return;
    }
    if (remoteAgentId == null) {
      _log.warning(
        'restored form has no owning agent: approvalId=$approvalId '
        'requestId=$requestId',
        tag: 'PeerApproval',
      );
      return;
    }
    _republishOrphanForm(
      peerId: peerId,
      requestId: requestId,
      approvalId: approvalId,
      data: form,
      hasPendingTurn: _pending.containsKey(requestId),
      remoteAgentId: remoteAgentId,
    );
  }

  /// 把一张投递不出去的表单存下来，并交给打开的聊天页渲染。
  /// 幂等：hub 重复补发同一张卡时不再灌一次流，免得清掉用户已填的内容。
  /// 提交走 [submitForm]，它只需要 peer_id + approval_id。
  void _republishOrphanForm({
    required String peerId,
    required String requestId,
    required String approvalId,
    required Map<String, dynamic> data,
    required bool hasPendingTurn,
    required String? remoteAgentId,
  }) {
    if (_orphanedForms.containsKey(approvalId)) {
      _log.info(
        'agent_form_req: duplicate orphan form approvalId=$approvalId — '
        'skip UI refresh',
        tag: 'PeerApproval',
      );
      return;
    }
    _log.warning(
      'agent_form_req: no deliverable onForm for requestId=$requestId '
      '(hasPendingTurn=$hasPendingTurn) — buffering as orphan form '
      'approvalId=$approvalId',
      tag: 'PeerApproval',
    );
    // 路由字段一起留底：聊天页后开时靠它把卡补投给正确的会话。
    _orphanedForms[approvalId] = Map<String, dynamic>.from(data)
      ..['_peer_id'] = peerId
      ..['_remote_agent_id'] = remoteAgentId;
    if (_orphanedForms.length > 50) {
      _orphanedForms.remove(_orphanedForms.keys.first);
    }
    if (remoteAgentId == null) {
      _log.warning(
        'agent_form_req: no owning agent for requestId=$requestId — orphan '
        'form approvalId=$approvalId has nowhere to render',
        tag: 'PeerApproval',
      );
      return;
    }
    unawaited(_publishOrphanCardToHub(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      cardId: approvalId,
      hostChannelId: _frameChannelId(data),
      interactionType: 'form',
      data: data,
    ));
    if (_orphanFormController.isClosed) return;
    _orphanFormController.add(
      _orphanFormEvent(
        peerId: peerId,
        requestId: requestId,
        approvalId: approvalId,
        data: data,
        remoteAgentId: remoteAgentId,
      ),
    );
  }

  /// 缓存里属于某个 peer agent 的孤儿表单。
  ///
  /// [orphanFormEvents] 是广播流：卡片到达时聊天页没开着，事件就丢了。
  /// 聊天页打开后调用这里把当时没投出去的卡补上。给了 [hostChannelId] 时
  /// 只补这个会话的卡 —— 同一 agent 可能有多个会话，不能把别的会话的卡
  /// 贴进当前页面。
  ///
  /// [includeUnattributed] 为 true 时也补旧帧里没有 `channel_id` 的卡：
  /// 它们的提醒只能落到这名 agent 的普通单聊，单聊页面才会认领。
  List<Map<String, dynamic>> pendingOrphanFormsFor({
    required String peerId,
    required String remoteAgentId,
    String? hostChannelId,
    bool includeUnattributed = false,
  }) {
    final events = <Map<String, dynamic>>[];
    for (final entry in _orphanedForms.entries) {
      final data = entry.value;
      if (data['_peer_id'] != peerId) continue;
      if (data['_remote_agent_id'] != remoteAgentId) continue;
      final frameChannel = _frameChannelId(data);
      if (hostChannelId != null &&
          !(includeUnattributed && frameChannel.isEmpty) &&
          frameChannel != hostChannelId) {
        continue;
      }
      events.add(
        _orphanFormEvent(
          peerId: peerId,
          requestId: data['request_id'] as String? ?? '',
          approvalId: entry.key,
          data: data,
          remoteAgentId: remoteAgentId,
        ),
      );
    }
    return events;
  }

  /// 回合内收到、还没收场的表单（见 [_openFormFrames]）。
  ///
  /// 聊天页载入完历史后调用：卡片的回调属于离开前的控制器，消息行也可能没了。
  /// 过滤规则同 [pendingOrphanFormsFor]。事件形状相同，但不带 `orphan`
  /// （回合还活着，界面可以显示提交中的状态）。
  List<Map<String, dynamic>> pendingOpenFormsFor({
    required String peerId,
    required String remoteAgentId,
    String? hostChannelId,
    bool includeUnattributed = false,
  }) {
    final events = <Map<String, dynamic>>[];
    for (final entry in _openFormFrames.entries) {
      final data = entry.value;
      if (data['_peer_id'] != peerId) continue;
      if (data['_remote_agent_id'] != remoteAgentId) continue;
      final frameChannel = _frameChannelId(data);
      if (hostChannelId != null &&
          !(includeUnattributed && frameChannel.isEmpty) &&
          frameChannel != hostChannelId) {
        continue;
      }
      events.add(
        _orphanFormEvent(
          peerId: peerId,
          requestId: data['request_id'] as String? ?? '',
          approvalId: entry.key,
          data: data,
          remoteAgentId: remoteAgentId,
        )..remove('orphan'),
      );
    }
    return events;
  }

  /// 回合内收到、还没收场的工具审批（见 [_openApprovalFrames]）。
  /// 过滤规则同 [pendingOrphanApprovalsFor]；带 `orphan: true` 是为了让聊天页
  /// 用确定性 id 落卡，重复补回不会叠出几张一样的。
  List<Map<String, dynamic>> pendingOpenApprovalsFor({
    required String peerId,
    required String remoteAgentId,
    String? hostChannelId,
    bool includeUnattributed = false,
  }) {
    final events = <Map<String, dynamic>>[];
    for (final entry in _openApprovalFrames.entries) {
      final data = entry.value;
      if (data['_peer_id'] != peerId) continue;
      if (data['_remote_agent_id'] != remoteAgentId) continue;
      final frameChannel = _frameChannelId(data);
      if (hostChannelId != null &&
          !(includeUnattributed && frameChannel.isEmpty) &&
          frameChannel != hostChannelId) {
        continue;
      }
      final rawActions = data['actions'];
      final actionData = PeerApprovalPayload.buildActionConfirmationData(
        data: data,
        approvalId: entry.key,
        actions: PeerApprovalPayload.effectiveActions(
          rawActions is List ? rawActions : null,
        ),
      );
      actionData['request_id'] = data['request_id'] as String? ?? '';
      events.add({
        ...actionData,
        'peer_id': peerId,
        'remote_agent_id': remoteAgentId,
        'channel_id': frameChannel,
        'orphan': true,
      });
    }
    return events;
  }

  static void _capFrames(Map<String, Map<String, dynamic>> frames) {
    while (frames.length > 50) {
      frames.remove(frames.keys.first);
    }
  }

  /// 缓存里属于某个 peer agent 的孤儿审批。
  ///
  /// 与 [pendingOrphanFormsFor] 同一个成因：卡片到达时聊天页没开着，
  /// [orphanApprovalEvents] 的广播就丢了。聊天页打开后按会话补投。
  /// [includeUnattributed] 的含义同 [pendingOrphanFormsFor]。
  List<Map<String, dynamic>> pendingOrphanApprovalsFor({
    required String peerId,
    required String remoteAgentId,
    String? hostChannelId,
    bool includeUnattributed = false,
  }) {
    final events = <Map<String, dynamic>>[];
    for (final entry in _orphanedApprovals.entries) {
      final data = entry.value;
      final frameAgent = data['agent_id'] as String?;
      if (frameAgent != null &&
          frameAgent.isNotEmpty &&
          frameAgent != remoteAgentId) {
        continue;
      }
      final frameChannel = _frameChannelId(data);
      if (hostChannelId != null &&
          !(includeUnattributed && frameChannel.isEmpty) &&
          frameChannel != hostChannelId) {
        continue;
      }
      final rawActions = data['actions'];
      final actionData = PeerApprovalPayload.buildActionConfirmationData(
        data: data,
        approvalId: entry.key,
        actions: PeerApprovalPayload.effectiveActions(
          rawActions is List ? rawActions : null,
        ),
      );
      actionData['request_id'] = data['request_id'] as String? ?? '';
      events.add({
        ...actionData,
        'peer_id': peerId,
        'remote_agent_id': remoteAgentId,
        'channel_id': _frameChannelId(data),
        'orphan': true,
      });
    }
    return events;
  }

  String _frameChannelId(Map<String, dynamic> data) =>
      (data['channel_id'] as String?)?.trim() ?? '';

  /// 把一张暂时投不进打开会话的卡登记到全局提醒（顶部横幅 / 列表角标）。
  ///
  /// 卡片归属由帧里的 `channel_id` 决定；这里只负责「横幅能点回那张卡」。
  /// 会话页随后渲染时用同一个 id upsert，会把 `messageId` 合并进去。
  Future<void> _publishOrphanCardToHub({
    required String peerId,
    required String remoteAgentId,
    required String cardId,
    required String hostChannelId,
    required String interactionType,
    required Map<String, dynamic> data,
  }) async {
    if (cardId.isEmpty || remoteAgentId.isEmpty) return;
    // 纯逻辑单测没有注册本地库；提醒只是 UI 兜底，缺了不影响收卡。
    if (!getIt.isRegistered<LocalDatabaseService>()) return;
    final channelId = await _localChannelIdForCard(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      hostChannelId: hostChannelId,
    );
    if (channelId == null || channelId.isEmpty) {
      _log.warning(
        'peer card $cardId ($interactionType) has no local channel — '
        'no reminder registered',
        tag: 'PeerApproval',
      );
      return;
    }
    final localAgentId =
        await _localAgentIdForRemote(peerId, remoteAgentId) ?? remoteAgentId;
    // P6：工作流会话（裸 channel_id `flow_…`）的卡片可能在频道还没被
    // `message.created` 同步下来时就到 —— 离线补发只重放 deferred 帧，那条
    // 惜宝消息不会重放。先按 P4 的 ensureFlowSessionShell 建好 `psess_` 壳：
    // 否则消息行没有对应的会话行，列表看不到、横幅/通知点开会落到空频道。
    // 普通 DM / 群卡片不走这里（它们的频道本来就存在），行为不变。
    if (hostChannelId.startsWith('flow_')) {
      await ensureFlowSessionShell(
        channelId: channelId,
        agentId: localAgentId,
        title: (data['title'] as String?) ?? '',
        db: _db,
      );
    }
    final agentName =
        (await _db.getRemoteAgentById(localAgentId))?.name ?? remoteAgentId;
    final item = PendingApprovalItem.fromInteraction(
      channelId: channelId,
      agentId: localAgentId,
      agentName: agentName,
      interactionType: interactionType,
      data: {
        ...data,
        if (interactionType == 'form') 'form_id': data['form_id'] ?? cardId,
        if (interactionType == 'action_confirmation')
          'confirmation_id': data['confirmation_id'] ?? cardId,
      },
    );
    if (item != null) PendingApprovalHub.instance.upsert(item);
    // 孤儿卡同样要落那条确定性消息行。此前只有活动回合那条路落（见 `_onForm`），
    // 于是这类卡只活在内存里——App 一重启就再也答不上，而主机那一侧还在按
    // 它的超时等。落库之后聊天页照常从消息行渲染，重启后 `submitForm` 也认得
    // 这张卡（`_isPersistedOpenForm`）。
    if (item != null && interactionType == 'form') {
      await persistFormCard(
        channelId: channelId,
        senderId: localAgentId,
        senderName: agentName,
        formData: {
          ...data,
          'form_id': data['form_id'] ?? cardId,
          'peer_form': {'peer_id': peerId, 'approval_id': cardId},
        },
      );
    }
    // 无归属（老主机）/ flow: 会话的孤儿审批卡同样要落一条确定性行，否则
    // 横幅点开是空会话：本轮收紧「无归属卡不由任意 DM 认领」之后，这类卡
    // 没有任何渲染入口，主机只能等超时自己降级。
    if (interactionType == 'action_confirmation') {
      final actions = data['actions'];
      await _db.createMessage(
        id: PeerApprovalPayload.approvalCardMessageId(cardId),
        channelId: channelId,
        senderId: localAgentId,
        senderType: 'agent',
        senderName: agentName,
        content: (data['prompt'] as String?) ?? '',
        metadata: {
          'action_confirmation': {
            'confirmation_id': cardId,
            'confirmation_context': 'peer',
            'prompt': data['prompt'] ?? '',
            'actions': actions is List ? actions : const <dynamic>[],
            if (data['tool_kind'] != null) 'tool_kind': data['tool_kind'],
            if (data['tool_call_id'] != null)
              'tool_call_id': data['tool_call_id'],
            'orphan': true,
          },
          'card_peer_id': peerId,
          if (hostChannelId.isNotEmpty) 'card_channel_id': hostChannelId,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
  }

  /// 主机会话 id → 本机频道 id。
  ///
  /// 帧里的 `channel_id` 是当初发给主机的 `session_id`：普通单聊就是频道
  /// id，主机自建会话则是去掉 `psess_` 的原值。两个都查一遍；都没镜像时
  /// 指向 `psess_` 壳（同步后就会出现），横幅点开才不会是一条空会话。
  /// 帧里没有归属时退回该 agent 的普通单聊，绝不落到「当前打开的会话」。
  Future<String?> _localChannelIdForCard({
    required String peerId,
    required String remoteAgentId,
    required String hostChannelId,
  }) async {
    if (hostChannelId.isNotEmpty) {
      if (await _db.getChannelById(hostChannelId) != null) {
        return hostChannelId;
      }
      final synced = syncedPeerChannelId(hostChannelId);
      if (await _db.getChannelById(synced) != null) return synced;
      // 还没镜像：同步会为这个会话建 `psess_` 壳，指向那个 id，别用主机
      // 原始 id 占位——那个 id 在本机永远不会有对应的会话行。
      return synced;
    }
    _log.warning(
      'peer card without channel_id (peer=$peerId agent=$remoteAgentId) — '
      'falling back to the agent DM',
      tag: 'PeerApproval',
    );
    final local =
        await _localAgentIdForRemote(peerId, remoteAgentId) ?? remoteAgentId;
    final channels = await _db.getChannelsForAgent(local);
    if (channels.isEmpty) return null;
    for (final channel in channels) {
      if (channel.sourceGroupChannelId == null &&
          channel.sourceSheChannelId == null) {
        return channel.id;
      }
    }
    return channels.first.id;
  }

  Map<String, dynamic> _orphanFormEvent({
    required String peerId,
    required String requestId,
    required String approvalId,
    required Map<String, dynamic> data,
    required String remoteAgentId,
  }) {
    final fields = data['fields'];
    return {
      'form_id': approvalId,
      'request_id': requestId,
      'title': data['title'] ?? '',
      if (data['description'] != null) 'description': data['description'],
      'fields': fields is List ? fields : const <dynamic>[],
      'peer_form': {
        'peer_id': peerId,
        'approval_id': approvalId,
      },
      'peer_id': peerId,
      'remote_agent_id': remoteAgentId,
      // 发起回合的会话；聊天页只认领属于自己频道的卡。
      'channel_id': _frameChannelId(data),
      // 没有活动 turn 撑着这张卡，UI 不该显示提交中的转圈。
      'orphan': true,
      // 回合外等待的卡：留在屏幕上，可作答或明确拒绝。
      if (data['deferred'] == true) 'deferred': true,
    };
  }

  /// 把一张表单卡落成一条确定性 id 的消息行。
  ///
  /// id 由 `approval_id` 派生（[PeerApprovalPayload.formCardMessageId]）：
  /// 重连补发、跨设备广播重投同一张卡时落到同一行，不会在聊天记录里堆出
  /// 好几张一样的表；`ignore` 也保证已经提交/作废的状态不被旧卡盖掉。
  Future<void> persistFormCard({
    required Map<String, dynamic> formData,
    required String channelId,
    required String senderId,
    String senderName = '',
  }) async {
    final approvalId = formData['form_id']?.toString() ?? '';
    if (approvalId.isEmpty || channelId.isEmpty || senderId.isEmpty) return;
    if (!getIt.isRegistered<LocalDatabaseService>()) return;
    final peerForm = formData['peer_form'];
    final peerId = peerForm is Map ? peerForm['peer_id']?.toString() ?? '' : '';
    // 路由字段只用来定位会话，别混进卡片数据里（孤儿卡事件会带上）。
    // 但归属本身要单独留一份：卡片与会话之前唯一的联系只有 messages.channel_id
    // 这一列，App 重启后从 DB 渲染卡片时就没法校验「这是不是本会话的卡」。
    final cardChannelId = _frameChannelId(formData);
    final form = Map<String, dynamic>.from(formData)
      ..remove('peer_id')
      ..remove('remote_agent_id')
      ..remove('channel_id')
      ..remove('orphan');
    form['form_id'] = approvalId;
    if (peerId.isNotEmpty) {
      form['peer_form'] = {'peer_id': peerId, 'approval_id': approvalId};
    }
    try {
      await _db.createMessage(
        id: PeerApprovalPayload.formCardMessageId(approvalId),
        channelId: channelId,
        senderId: senderId,
        senderType: 'agent',
        senderName: senderName.isEmpty ? 'Agent' : senderName,
        content: (form['title'] as String?) ?? '',
        metadata: {
          'form': form,
          'agent_id': senderId,
          if (cardChannelId.isNotEmpty) 'card_channel_id': cardChannelId,
          if (senderName.isNotEmpty) 'agent_name': senderName,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    } catch (e) {
      _log.warning('persist form card failed: $e',
          tag: 'PeerApproval', error: e);
    }
  }

  /// 打开会话 / 轮询时批量问主机：这些卡片还有效吗。
  ///
  /// 超时或旧主机不回包时返回空列表 —— 调用方据此「什么都不做」，
  /// 绝不能因为一次网络抖动就把卡片删掉。
  Future<List<CardStatusEntry>> checkCardStatus({
    required String peerId,
    required String channelId,
    required List<String> cardIds,
    List<String> interactionIds = const [],
  }) async {
    if (cardIds.isEmpty && interactionIds.isEmpty) return const [];
    if (debugSendControlOverride != null && !debugExpectCardStatus) {
      return const [];
    }
    final requestId = const Uuid().v4();
    final waiter = Completer<List<CardStatusEntry>>();
    _cardStatusWaiters[requestId] = waiter;
    final send =
        debugSendControlOverride ?? PeerConnectionManager.instance.sendControl;
    final sent = await send(peerId, {
      'type': 'agent_card_status_req',
      'request_id': requestId,
      'channel_id': channelId,
      'card_ids': cardIds,
      'interaction_ids': interactionIds,
    });
    if (!sent) {
      _cardStatusWaiters.remove(requestId);
      return const [];
    }
    try {
      return await waiter.future.timeout(
        debugCardStatusTimeout,
        onTimeout: () => const <CardStatusEntry>[],
      );
    } finally {
      _cardStatusWaiters.remove(requestId);
    }
  }

  /// 手机端向配对主机索取一份脱敏的诊断现场快照。
  ///
  /// 老主机没有这条帧时会静默超时返回 null —— 出包流程据此标
  /// `host_part: unavailable`，绝不能因为一次网络抖动拖住用户。
  Future<Map<String, dynamic>?> requestDiagnosticSnapshot({
    required String peerId,
    String channelId = '',
    int sinceMins = 1440,
    Duration? timeout,
  }) async {
    final requestId = const Uuid().v4();
    final waiter = Completer<Map<String, dynamic>?>();
    _diagSnapshotWaiters[requestId] = waiter;
    final budget = timeout ?? DiagnosticConfig.scanSnapshotTimeout;
    try {
      final send =
          debugSendControlOverride ?? PeerConnectionManager.instance.sendControl;
      // sendControl 内部可能等重连（默认 5 秒），所以整体仍有 4 秒预算：
      // 超时由外层 createBundle 的 15 秒兜底，这里优先保证异常不漏出去。
      final sent = await send(peerId, {
        'type': 'diag_snapshot_req',
        'request_id': requestId,
        if (channelId.isNotEmpty) 'channel_id': channelId,
        'since_mins': sinceMins,
        'max_bytes': DiagnosticConfig.scanSnapshotMaxBytes,
      });
      if (!sent) return null;
      return await waiter.future.timeout(
        budget,
        onTimeout: () => null,
      );
    } catch (_) {
      // send 抛异常时也要让调用方立刻拿到 null，而不是抛出打断出包。
      return null;
    } finally {
      // 无论 send 抛异常、超时还是正常返回，都不能把等待位留在表里。
      _diagSnapshotWaiters.remove(requestId);
    }
  }

  /// Test seam: number of in-flight `diag_snapshot_req` waiters.
  @visibleForTesting
  int get diagSnapshotWaiterCountForTest => _diagSnapshotWaiters.length;

  void _onDiagSnapshotResp(Map<String, dynamic> data) {
    final waiter =
        _diagSnapshotWaiters.remove(data['request_id']?.toString() ?? '');
    if (waiter == null || waiter.isCompleted) return;
    if (data['ok'] != true) {
      waiter.complete(null);
      return;
    }
    final parts = data['parts'];
    waiter.complete(parts is Map ? Map<String, dynamic>.from(parts) : null);
  }

  void _onCardStatusResp(Map<String, dynamic> data) {
    final waiter = _cardStatusWaiters.remove(data['request_id']?.toString() ?? '');
    if (waiter == null || waiter.isCompleted) return;
    final raw = data['cards'];
    final entries = raw is List
        ? raw
            .whereType<Map>()
            .map((item) => CardStatusEntry.fromJson(item))
            .where((entry) => entry.id.isNotEmpty)
            .toList()
        : <CardStatusEntry>[];
    waiter.complete(entries);
  }

  void _onCardRespAck(Map<String, dynamic> data) {
    final approvalId = data['approval_id']?.toString() ?? '';
    final waiters = _cardAckWaiters.remove(approvalId);
    final ack = CardRespAck.fromJson(data);
    // 迟到的 ack（等待位已超时摘掉）也要记终态：否则紧接着的重试仍会
    // 把已死卡标成已答。有没有等待位都一样记账。
    if (!ack.ok && PeerCardRejectedException(ack.reason).isTerminal) {
      _noteTerminalRejection(approvalId, ack.reason);
    }
    if (!ack.ok) {
      _cardRejectedController.add((approvalId: approvalId, reason: ack.reason));
    }
    if (waiters == null) return;
    for (final waiter in waiters) {
      if (!waiter.isCompleted) waiter.complete(ack);
    }
  }

  /// 从落库的卡片行里取回会话归属。工具审批卡的提交链路很深（ChatService →
  /// connection → submitApproval），逐层透传当前频道容易传错；卡片自己带着
  /// 归属更可靠，也覆盖「进程重启后只剩 DB 行」的情况。
  Future<String> hostChannelIdForCard(String approvalId) async {
    if (approvalId.isEmpty || !getIt.isRegistered<LocalDatabaseService>()) {
      return '';
    }
    try {
      String? found;
      void consider(String? channel) {
        final value = channel?.trim() ?? '';
        if (value.isEmpty || found == value) return;
        if (found != null) found = ''; // 歧义：后面统一跳过校验
        else found = value;
      }

      // 优先按确定性 id 精确取行，避免全表 LIKE 扫描与 `_` 通配符误命中。
      for (final rowId in <String>[
        PeerApprovalPayload.formCardMessageId(approvalId),
        PeerApprovalPayload.approvalCardMessageId(approvalId),
      ]) {
        final row = await _db.getMessageById(rowId);
        if (row == null) continue;
        consider(_cardChannelFromRow(row));
      }
      // 老行 / 其它形态的行才退回子串扫描；转义通配符并按 id 精确复核。
      final rows = await _db.findMessagesByMetadataMatch(
        approvalId,
        escapeWildcards: true,
        limit: 50,
      );
      for (final row in rows) {
        if (!_rowBelongsToCard(row, approvalId)) continue;
        consider(_cardChannelFromRow(row));
      }
      return found ?? '';
    } catch (e) {
      _log.warning('read card channel failed: $e', tag: _tag);
    }
    return '';
  }

  Map<String, dynamic> _decodedMetadata(Map<String, dynamic> row) {
    final raw = row['metadata'];
    if (raw is! String || raw.isEmpty) return const <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return const <String, dynamic>{};
  }

  String? _cardChannelFromRow(Map<String, dynamic> row) =>
      _decodedMetadata(row)['card_channel_id']?.toString();

  /// 子串扫描命中不等于这张卡：确认卡里的 id 与 approvalId 完全相同。
  bool _rowBelongsToCard(Map<String, dynamic> row, String approvalId) {
    final meta = _decodedMetadata(row);
    for (final key in const ['form', 'action_confirmation', 'hub_interaction']) {
      final card = meta[key];
      if (card is! Map) continue;
      for (final idKey in const [
        'form_id',
        'confirmation_id',
        'approval_id',
        'interaction_id',
      ]) {
        if (card[idKey]?.toString() == approvalId) return true;
      }
      final peerForm = card['peer_form'];
      if (peerForm is Map && peerForm['approval_id']?.toString() == approvalId) {
        return true;
      }
    }
    return false;
  }

  /// 登记一个回执等待位。必须在发帧之前挂好：主机可能在第一帧写出后立即
  /// 回 ack。超时等回执的动作放到 [awaitCardRespAck]，从「帧确实发出去」
  /// 之后才开始计时，免得 6 秒重连等待把 3 秒窗口耗光。
  Completer<CardRespAck>? _registerCardRespAck(String approvalId) {
    if (debugSendControlOverride != null && !debugExpectCardAck) return null;
    final waiter = Completer<CardRespAck>();
    _cardAckWaiters
        .putIfAbsent(approvalId, () => <Completer<CardRespAck>>{})
        .add(waiter);
    return waiter;
  }

  void _discardCardRespAck(String approvalId, Completer<CardRespAck>? waiter) {
    if (waiter == null) return;
    final waiters = _cardAckWaiters[approvalId];
    if (waiters == null) return;
    waiters.remove(waiter);
    if (waiters.isEmpty) _cardAckWaiters.remove(approvalId);
  }

  /// 等一份提交回执。老主机没有 ack，超时就退回原行为（只按 socket 成功计）。
  Future<CardRespAck?> awaitCardRespAck(
    String approvalId,
    Completer<CardRespAck>? waiter,
  ) async {
    if (waiter == null) return null;
    // 后发的那次提交可能没赶上 ack：账本里有终态就立刻拒，别白等 3 秒
    // 再按「老主机」把死卡标成已答。
    final terminal = _recentTerminalRejection(approvalId);
    if (terminal != null) {
      _discardCardRespAck(approvalId, waiter);
      throw PeerCardRejectedException(terminal);
    }
    try {
      final ack = await waiter.future
          .then<CardRespAck?>((value) => value)
          .timeout(
            const Duration(seconds: 3),
            onTimeout: () => null,
          );
      if (ack == null) {
        // 超时也可能是「ack 到了但等待位被前一次提交摘掉」。
        final late = _recentTerminalRejection(approvalId);
        if (late != null) throw PeerCardRejectedException(late);
      }
      return ack;
    } finally {
      _discardCardRespAck(approvalId, waiter);
    }
  }

  /// 把表单答案送回 hub，解开正在等的 `elicitation/create`。
  ///
  /// 返回 `true` 表示这张卡已经是 deferred：主机不会把答案送回旧回合，
  /// 调用方要用卡片内容另发一条消息开新回合。
  Future<bool> submitForm({
    required String peerId,
    required String approvalId,
    required Map<String, dynamic> values,
    /// 作答时所在会话的主机会话 id（`hostSessionIdForChannel` 口径）。
    /// 主机用它拒绝「在 A 会话提交 B 会话的卡」；老主机忽略这个字段。
    String? hostChannelId,
  }) async {
    final inMemoryDeferred = _deferredForms.containsKey(approvalId);
    var tracked = _approvalToRequest.containsKey(approvalId) ||
        _orphanedApprovals.containsKey(approvalId) ||
        _orphanedForms.containsKey(approvalId) ||
        inMemoryDeferred;
    // 进程重启后卡片是从 SQLite 的确定性行渲染出来的，内存账簿是空的。
    // 主机重连补发这张卡之前用户就点了提交，不该被判成「不认识这张卡」，
    // 但也不能认别个频道里残留的同 id 卡片。卡片行里的 form.deferred
    // 同时是「主机已经不在旧回合等答案」的第二份凭据。
    final persistedForm =
        await _persistedOpenFormMeta(approvalId, channelId: hostChannelId);
    tracked = tracked || persistedForm != null;
    if (!tracked) {
      throw const PeerApprovalExpiredException();
    }
    // 主机收下 deferred 卡的答案时先广播 agent_interaction_closed
    // (reason=answered_elsewhere)，再回 agent_card_resp_ack；前者会摘掉
    // _deferredForms 的等待位，而这里要等 ack 才能继续。所以是否「回合外
    // 作答」必须在发帧之前定下来，否则 wasDeferred 会被收场帧抹成 false，
    // 聊天页不会另开一轮 —— 用户答完卡片后对话就此停住。
    final wasDeferred = inMemoryDeferred || persistedForm?['deferred'] == true;
    // 调用方没给频道时（例如重发丢失的答案），从卡片落库归属里补。
    var channel = hostChannelId?.trim() ?? '';
    if (channel.isEmpty) channel = await hostChannelIdForCard(approvalId);
    final payload = <String, dynamic>{
      'type': 'agent_form_resp',
      'approval_id': approvalId,
      'action': 'accept',
      'content': values,
      if (channel.isNotEmpty) 'channel_id': channel,
    };
    // 先挂上回执等待位再发：主机可能在第一帧写出后立即回 ack。
    final ackWaiter = _registerCardRespAck(approvalId);
    var sent = false;
    Object? lastErr;
    try {
      for (var attempt = 0; attempt < 3; attempt++) {
        try {
          sent = await _sendInteractionAnswer(peerId, payload)
              .timeout(const Duration(seconds: 12), onTimeout: () => false);
          if (sent) break;
          lastErr = 'peer not connected';
        } catch (e) {
          lastErr = e;
        }
        if (attempt < 2) {
          await Future<void>.delayed(Duration(milliseconds: 200 * (attempt + 1)));
        }
      }
      if (!sent) {
        _log.warning(
          'submitForm FAILED approvalId=$approvalId err=$lastErr',
          tag: 'PeerApproval',
        );
        throw Exception('表单发送失败，请确认配对设备在线后重试');
      }
      // 主机回执：ok=false 说明答案没被收下，绝不能往下把卡片标成已答。
      // 老主机没有 ack，3 秒超时后 ack == null，保持原来的行为。
      final ack = await awaitCardRespAck(approvalId, ackWaiter);
      if (ack != null && !ack.ok) {
        _log.warning(
          'submitForm rejected approvalId=$approvalId reason=${ack.reason}',
          tag: 'PeerApproval',
        );
        if (ack.reason == 'answered_elsewhere' || ack.reason == 'expired') {
          _applyInteractionClosed(approvalId, ack.reason);
        }
        throw PeerCardRejectedException(ack.reason);
      }
    } finally {
      // 发送失败 / 抛异常时别把等待位留在表里（超时会自己清）。
      if (!sent) _discardCardRespAck(approvalId, ackWaiter);
    }
    final requestId = _approvalToRequest.remove(approvalId);
    // H9-4 / H9-9：错误帧只带 request_id，留一条短期反查，便于主机说
    // 「卡片保留 / 答案没接住」时把这张卡退回可答。
    if (requestId != null && requestId.isNotEmpty) {
      _recentFormAnswersByRequest[requestId] = approvalId;
      while (_recentFormAnswersByRequest.length > _recentFormAnswerCap) {
        _recentFormAnswersByRequest
            .remove(_recentFormAnswersByRequest.keys.first);
      }
    }
    // 这张卡是回合外作答：主机已经不在旧通道等它了。判定在发帧前就定好，
    // 这里只清账簿（收场帧可能已经先摘过一次）。
    _deferredForms.remove(approvalId);
    // 孤儿表单提交成功后清掉占位，避免重复点击落到 NO MATCH。
    _orphanedForms.remove(approvalId);
    _openFormFrames.remove(approvalId);
    _submittedForms[approvalId] = {
      'action': 'accept',
      'content': values,
      // 回合外作答已经另开一轮；之后再补发的 deferred 帧要忽略。
      'deferred': wasDeferred,
    };
    final write = _persistFormSubmitted(approvalId, values);
    _formSubmitWrites[approvalId] = write;
    unawaited(write.whenComplete(() {
      if (identical(_formSubmitWrites[approvalId], write)) {
        _formSubmitWrites.remove(approvalId);
      }
    }));
    if (_submittedForms.length > 50) {
      _submittedForms.remove(_submittedForms.keys.first);
    }
    if (requestId != null) {
      final pending = _pending[requestId];
      if (pending != null && pending.openApprovals > 0) {
        pending.openApprovals--;
        if (pending.openApprovals == 0) {
          pending.idleSince = DateTime.now();
        }
      }
      _tryCompleteBufferedDone(requestId);
    }
    return wasDeferred;
  }

  /// 发送用户对卡片的回答。
  ///
  /// 必须先探活：半开连接（切网、App 刚从后台回来）上 `sink.add` 照样成功，
  /// 帧却到不了主机。卡片已经显示「已提交」，主机还在等，直到回合内等待
  /// 超时才转 deferred —— 用户看到的就是「提交了却一直卡着」。
  Future<bool> _sendInteractionAnswer(
    String peerId,
    Map<String, dynamic> payload,
  ) {
    final override = debugSendControlOverride;
    if (override != null) return override(peerId, payload);
    return PeerConnectionManager.instance.sendControl(
      peerId,
      payload,
      waitForReconnect: _controlReconnectWait,
    );
  }

  /// 用户明确不回答这张 deferred 卡。只关卡，不开新回合。
  Future<void> declineForm({
    required String peerId,
    required String approvalId,
    String? hostChannelId,
  }) async {
    var tracked = _deferredForms.containsKey(approvalId) ||
        _approvalToRequest.containsKey(approvalId) ||
        _orphanedForms.containsKey(approvalId);
    tracked = tracked || await _isPersistedOpenForm(approvalId);
    if (!tracked) {
      throw const PeerApprovalExpiredException();
    }
    var channel = hostChannelId?.trim() ?? '';
    if (channel.isEmpty) channel = await hostChannelIdForCard(approvalId);
    final payload = <String, dynamic>{
      'type': 'agent_form_resp',
      'approval_id': approvalId,
      'action': 'decline',
      if (channel.isNotEmpty) 'channel_id': channel,
    };
    final ackWaiter = _registerCardRespAck(approvalId);
    final sent = await _sendInteractionAnswer(peerId, payload);
    if (!sent) {
      _discardCardRespAck(approvalId, ackWaiter);
      throw Exception('表单发送失败，请确认配对设备在线后重试');
    }
    // 主机可能说「答案没被收下，卡片保留」（deferred 节点已终态）。这时不能
    // 清本机账簿、也不能收卡，否则用户看到一张不能点的死卡而主机还在等。
    final ack = await awaitCardRespAck(approvalId, ackWaiter);
    if (ack != null && !ack.ok) {
      throw PeerCardRejectedException(ack.reason);
    }
    _deferredForms.remove(approvalId);
    _approvalToRequest.remove(approvalId);
    _orphanedForms.remove(approvalId);
    _openFormFrames.remove(approvalId);
    // 主机也会广播 `agent_interaction_closed(declined)`；这里先收一次，
    // 界面不用等回包。重复到达时卡片已有 `closed`，是幂等的。
    _applyInteractionClosed(approvalId, 'declined');
  }

  /// Tool-call approval request forwarded by the hub. Surface it to the chat
  /// UI via the active request's `onActionConfirmation` callback (same card
  /// mechanism as the direct ACP flow). The user's tap later calls
  /// [submitApproval], which replies `agent_approval_resp` over the peer
  /// channel; the hub relays it as `agent.submitResponse` to its local agent.
  void _onApprovalReq(String peerId, Map<String, dynamic> data) {
    final requestId = data['request_id'] as String?;
    if (requestId == null) {
      _log.warning('agent_approval_req: missing request_id',
          tag: 'PeerApproval');
      return;
    }
    final rawApprovalId = data['approval_id'] as String?;
    var approvalId = PeerApprovalPayload.normalizeApprovalId(
      rawApprovalId,
      requestId,
    );
    final actions = data['actions'] ?? const [];
    final pending = _pending[requestId];
    final hasCallback = pending?.onActionConfirmation != null;
    _log.info(
      'agent_approval_req: approvalId=$approvalId requestId=$requestId '
      'pendingRequest=${pending != null} hasCallback=$hasCallback '
      'actions=${actions is List ? actions.length : 0} '
      'toolKind=${data['tool_kind']} toolCallId=${data['tool_call_id']}',
      tag: 'PeerApproval',
    );

    if (rawApprovalId == null || rawApprovalId.isEmpty) {
      _log.warning(
        'agent_approval_req: empty approval_id — using synthetic id=$approvalId',
        tag: 'PeerApproval',
      );
    }

    // E24：裁决已提交成功（但 hub 没收到 resp）的卡片被重发 —— 用存储的
    // 裁决自动应答，不重复计数、不重复弹卡。保留记录以便多次重连仍能自动应答。
    final submitted = _submittedApprovals[approvalId];
    if (submitted != null) {
      _log.info(
        'agent_approval_req: approvalId=$approvalId already submitted — '
        'auto-replying stored verdict action=${submitted.actionId}',
        tag: 'PeerApproval',
      );
      unawaited(PeerConnectionManager.instance.sendControl(peerId, {
        'type': 'agent_approval_resp',
        'approval_id': approvalId,
        'selected_action_id': submitted.actionId,
        if (submitted.label != null && submitted.label!.isNotEmpty)
          'selected_action_label': submitted.label,
        if (_frameChannelId(data).isNotEmpty)
          'channel_id': _frameChannelId(data),
      }));
      return;
    }

    if (pending == null) {
      // 幂等：同一 orphan 卡被 hub 重发时不重复灌 orphan 流（避免 UI 重置已选状态）。
      if (_orphanedApprovals.containsKey(approvalId)) {
        _log.info(
          'agent_approval_req: duplicate orphan approvalId=$approvalId — '
          'skip UI refresh',
          tag: 'PeerApproval',
        );
        return;
      }
      // agent_done may have already completed the request (hub/client race).
      // Keep a deferred slot so a late UI path can still submit the verdict.
      _log.warning(
        'agent_approval_req: no pending request for requestId=$requestId — '
        'buffering as orphan approvalId=$approvalId',
        tag: 'PeerApproval',
      );
      _orphanedApprovals[approvalId] = Map<String, dynamic>.from(data);
    } else {
      // 幂等：hub 重连后会重发同一张卡片。已在计数的 approvalId 不重复
      // openApprovals++（否则一次点击永远还不清，bufferedDone 卡死），也不再
      // 转发 UI（否则会清掉已选状态 / 在 submit 途中重绘未选中卡）。
      if (_approvalToRequest.containsKey(approvalId)) {
        _log.info(
          'agent_approval_req: duplicate card approvalId=$approvalId — '
          'not double-counting, skip UI refresh',
          tag: 'PeerApproval',
        );
        return;
      }
      pending.openApprovals++;
      pending.lastApprovalOpenedAt = DateTime.now();
      _approvalToRequest[approvalId] = requestId;
      _openApprovalFrames[approvalId] = Map<String, dynamic>.from(data)
        ..['_peer_id'] = peerId
        ..['_remote_agent_id'] = pending.remoteAgentId;
      _capFrames(_openApprovalFrames);
      if (!hasCallback) {
        _log.warning(
          'agent_approval_req: pending request has null onActionConfirmation '
          'for requestId=$requestId — will still forward if callback appears',
          tag: 'PeerApproval',
        );
      }
    }

    final rawActions =
        actions is List ? List<dynamic>.from(actions) : <dynamic>[];
    final effectiveActions = PeerApprovalPayload.effectiveActions(rawActions);
    final actionData = PeerApprovalPayload.buildActionConfirmationData(
      data: data,
      approvalId: approvalId,
      actions: effectiveActions,
    );
    // 回合结束时按它把卡片找回来。进程重启后内存账簿是空的，只剩消息上的这个字段。
    actionData['request_id'] = requestId;
    // 卡片归属要跟到落库的消息行上，提交审批时才能带上会话、被别端答掉时
    // 也才知道这张卡属于哪个会话。
    final cardChannel = _frameChannelId(data);
    if (cardChannel.isNotEmpty) actionData['channel_id'] = cardChannel;
    if (pending == null) {
      // Orphan: no live sendChat turn owns this approval (hub restarted
      // mid-approval and re-sent after reconnect, or agent_done raced ahead).
      // Republish so an open chat screen can still render the card — the tap
      // reaches submitApproval, which only needs the approval_id.
      // 本机没发起过这一轮时 `_requestAgents` 是空的（重启 / 别的设备发起的
      // 回合），帧里的 `agent_id` 就是远端 agent id，靠它仍能找到归属。
      final owner = _requestAgents[requestId];
      final remoteAgentId = owner?.remoteAgentId ?? data['agent_id'] as String?;
      final hostChannelId = _frameChannelId(data);
      if (remoteAgentId == null || remoteAgentId.isEmpty) {
        _log.warning(
          'agent_approval_req: no owning agent for requestId=$requestId — '
          'orphan approvalId=$approvalId has nowhere to render',
          tag: 'PeerApproval',
        );
        return;
      }
      unawaited(_publishOrphanCardToHub(
        peerId: peerId,
        remoteAgentId: remoteAgentId,
        cardId: approvalId,
        hostChannelId: hostChannelId,
        interactionType: 'action_confirmation',
        data: actionData,
      ));
      if (!_orphanApprovalController.isClosed) {
        _orphanApprovalController.add({
          ...actionData,
          'peer_id': peerId,
          'remote_agent_id': remoteAgentId,
          'channel_id': hostChannelId,
          // No live turn owns this approval — the UI must not show a spinner.
          'orphan': true,
        });
      }
    }
    pending?.onActionConfirmation?.call(actionData);
    _log.debug(
      'agent_approval_req: forwarded to UI confirmationId=$approvalId '
      'delivered=${pending?.onActionConfirmation != null}',
      tag: 'PeerApproval',
    );
  }

  /// True when [approvalId] was already submitted (channel switch / timeout
  /// must not auto-deny a verdict the user already sent).
  bool hasSubmittedApproval(String approvalId) {
    if (approvalId.isEmpty) return false;
    return _submittedApprovals.containsKey(approvalId);
  }

  /// Submit the user's tool-call decision back to the hub.
  ///
  /// Send `agent_approval_resp` **before** decrementing [openApprovals] /
  /// completing a buffered `agent_done`. Completing first can finish
  /// [sendChat] (and clear streaming UI) while the verdict is still in
  /// flight; subsequent chunks then have nowhere to land.
  ///
  /// If the peer is offline the verdict is not dropped from the local gate —
  /// [openApprovals] stays elevated so a later reconnect / retry can still
  /// unblock, and we throw so the UI can surface the failure.
  Future<void> submitApproval({
    required String peerId,
    required String approvalId,
    required String selectedActionId,
    String? selectedActionLabel,
    /// 作答时所在会话的主机会话 id。不能只从卡片 DB 归属里取：那等于让
    /// 卡片自己证明自己属于这个会话，A 会话里残留的 B 卡照样能过校验。
    String? hostChannelId,
  }) async {
    _log.info(
      'submitApproval: approvalId=$approvalId actionId=$selectedActionId '
      'label=${selectedActionLabel ?? ""} peerId=$peerId',
      tag: 'PeerApproval',
    );
    // 过期卡片守卫：approvalId 既不属于活动 turn（_approvalToRequest），也不是
    // hub 重放的孤儿审批（_orphanedApprovals），说明结果已提交或 turn 已失败
    // 且 hub 尚未重发 —— 此时发出去的裁决只会被对端丢弃（NO MATCH），用户却
    // 看到「点击成功」的假象。直接报错让 UI 提示。
    // 过期卡片守卫：内存账簿里没有这张卡时，还要认「App 重启后从 DB 确定性
    // 行渲染出来的孤儿审批卡」——第 7 轮给这类卡落了 peer_approval_<id> 行，
    // 主机重连补投之前用户就能点，若这里只查内存会把还活着的卡判成失效。
    final tracked = _approvalToRequest.containsKey(approvalId) ||
        _orphanedApprovals.containsKey(approvalId) ||
        await _isPersistedOpenApproval(approvalId, channelId: hostChannelId);
    if (!tracked) {
      _log.warning(
        'submitApproval: unknown/expired approvalId=$approvalId — refusing to '
        'send a verdict that would be dropped remotely',
        tag: 'PeerApproval',
      );
      throw const PeerApprovalExpiredException();
    }
    // 优先用「作答时所在会话」，拿不到（工作流面板 / 连接层）才退回卡片
    // 落库归属。主机拿它和卡帧的归属比对，不一致就静默拒收。
    var channel = hostChannelId?.trim() ?? '';
    if (channel.isEmpty) channel = await hostChannelIdForCard(approvalId);
    final payload = <String, dynamic>{
      'type': 'agent_approval_resp',
      'approval_id': approvalId,
      'selected_action_id': selectedActionId,
      if (selectedActionLabel != null && selectedActionLabel.isNotEmpty)
        'selected_action_label': selectedActionLabel,
      // 主机据此拒绝「在 A 会话审批 B 会话的卡」；旧卡没有归属时不带。
      if (channel.isNotEmpty) 'channel_id': channel,
    };

    final ackWaiter = _registerCardRespAck(approvalId);
    // Retry briefly — a single dropped frame after Allow leaves Cursor hung
    // on [pending] for the rest of the turn.
    var sent = false;
    Object? lastErr;
    try {
      for (var attempt = 0; attempt < 3; attempt++) {
        try {
          sent = await _sendInteractionAnswer(peerId, payload)
              .timeout(const Duration(seconds: 12), onTimeout: () => false);
          if (sent) break;
          lastErr = 'peer not connected';
        } catch (e) {
          lastErr = e;
        }
        if (attempt < 2) {
          await Future<void>.delayed(Duration(milliseconds: 200 * (attempt + 1)));
        }
      }
      if (!sent) {
        _log.warning(
          'submitApproval FAILED approvalId=$approvalId err=$lastErr — '
          'keeping openApprovals gate so the turn does not finish without a verdict',
          tag: 'PeerApproval',
        );
        throw Exception('审核结果发送失败，请确认配对设备在线后重试');
      }

      // 同表单卡：主机明确拒收时不能记成已裁决。老主机没有 ack 就照旧。
      final ack = await awaitCardRespAck(approvalId, ackWaiter);
      if (ack != null && !ack.ok) {
        _log.warning(
          'submitApproval rejected approvalId=$approvalId reason=${ack.reason}',
          tag: 'PeerApproval',
        );
        if (ack.reason == 'answered_elsewhere' || ack.reason == 'expired') {
          _applyInteractionClosed(approvalId, ack.reason);
        }
        throw PeerCardRejectedException(ack.reason);
      }
    } finally {
      if (!sent) _discardCardRespAck(approvalId, ackWaiter);
    }

    final requestId = _approvalToRequest.remove(approvalId);
    // 孤儿审批提交成功后清掉占位，避免重复点击落到 NO MATCH。
    _orphanedApprovals.remove(approvalId);
    _openApprovalFrames.remove(approvalId);
    // 记录已提交的裁决：若 hub 其实没收到 resp（断连恰好发生在发送后），
    // 重连后 hub 会重发该卡片 —— _onApprovalReq 用此记录自动应答（E24）。
    _submittedApprovals[approvalId] = (
      actionId: selectedActionId,
      label: selectedActionLabel,
    );
    if (_submittedApprovals.length > 50) {
      _submittedApprovals.remove(_submittedApprovals.keys.first);
    }
    if (requestId != null) {
      final pending = _pending[requestId];
      if (pending != null && pending.openApprovals > 0) {
        pending.openApprovals--;
        if (pending.openApprovals == 0) {
          // Verdict is on the wire — idle clock runs from here.
          pending.idleSince = DateTime.now();
        }
      }
      // Async-confirmation agents may have buffered agent_done while the
      // approval was open — complete now that the verdict is on the wire.
      _tryCompleteBufferedDone(requestId);
    }
  }

  void _onChunk(Map<String, dynamic> data) {
    final requestId = data['request_id'] as String?;
    var content = data['content'] as String? ?? '';
    if (requestId == null) return;
    final p = _pending[requestId];
    if (p == null) {
      // 工作流节点回合是主机自发开的（request_id = flow-<run>-<node>-a<n>），
      // App 的 _pending 里本来就没有它的条目；分片由 HubEventClient 按
      // channel_id 渲染。每片都记日志会把 debug 版也刷成几百行（logger
      // 在 debug 构建同样写内存/控制台/文件），所以这里整类跳过，
      // 只保留真正晚到的普通回合日志。
      if (!requestId.startsWith('flow-')) {
        _log.info(
          'late output without inflight turn requestId=$requestId '
          'gen=${data['generation']}',
          tag: _tag,
        );
      }
      return;
    }
    // 排队消息开始出字：解除看门狗豁免，并把 idle 时钟挪到此刻，否则
    // 排队期间累积的静默会立刻触发 30 分钟失败判定。
    if (p.queuedOnHost) {
      p.queuedOnHost = false;
      p.idleSince = DateTime.now();
    }
    // 新主机的 live 分片带 UTF-16 起始偏移。断线重连后主机把流改推到
    // 当前连接，live 分片可能和 resume 增量交错：重叠的裁掉，跳在前面的
    // 说明还有缺口，先交给 resume 补齐。
    final offset = data['offset'];
    if (offset is int) {
      final aligned = alignLiveChunk(
        content: content,
        offset: offset,
        receivedLength: p.receivedLength,
      );
      if (aligned.gap) {
        _scheduleReconnectCatchUp(p.peerId, requestId, p);
        return;
      }
      final rest = aligned.content;
      if (rest == null || rest.isEmpty) return;
      content = rest;
    }
    // 先计数再分发：与 hub 的 accumulated 同序列（同为 UTF-16 码元长度），
    // resume 的断点偏移才精确。
    p.receivedLength += content.length;
    if (content.isNotEmpty) {
      p.idleSince = DateTime.now();
      p.upstreamReconnectingSince = null;
    }
    p.onChunk?.call(content);
    _schedulePersist(requestId);
  }

  void _onMetadata(Map<String, dynamic> data) {
    final requestId = data['request_id'] as String?;
    if (requestId == null) return;
    final raw = data['metadata'];
    final metadata =
        raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    if (metadata.isEmpty) return;
    final p = _pending[requestId];
    if (p == null) return;
    if (p.queuedOnHost) {
      p.queuedOnHost = false;
      p.idleSince = DateTime.now();
    }
    final currentMode = (metadata['current_mode'] as String?)?.trim();
    if (currentMode != null && currentMode.isNotEmpty) {
      _patchCachedCurrent(
        p.remoteAgentId,
        PeerAgentMetaKind.modes,
        currentMode,
      );
    }
    final toolStatus = metadata['tool_status'];
    if (toolStatus is String && toolStatus.isNotEmpty) {
      p.lastToolStatus = toolStatus;
    }
    if (isHubKeepalive(metadata)) p.lastKeepaliveAt = DateTime.now();
    if (metadataResetsIdleClock(metadata)) {
      p.idleSince = DateTime.now();
      p.upstreamReconnectingSince = null;
    }
    p.onMetadata?.call(metadata);
  }

  /// Push metadata onto the in-flight turn for [channelId], if any.
  bool publishMetadataToChannel(
    String channelId,
    Map<String, dynamic> metadata,
  ) {
    if (channelId.isEmpty || metadata.isEmpty) return false;
    for (final p in _pending.values) {
      if (p.completer.isCompleted || p.channelId != channelId) continue;
      final toolStatus = metadata['tool_status'];
      if (toolStatus is String && toolStatus.isNotEmpty) {
        p.lastToolStatus = toolStatus;
      }
      p.idleSince = DateTime.now();
      p.upstreamReconnectingSince = null;
      p.onMetadata?.call(metadata);
      return true;
    }
    return false;
  }

  Future<void> _onCliExecuteReq(
    String peerId,
    Map<String, dynamic> data,
  ) async {
    Map<String, dynamic> result;
    try {
      result = await PeerCliExecuteHandler().handle(data);
    } catch (e) {
      result = {'ok': false, 'error': e.toString()};
    }
    final reqId = data['req_id'];
    await PeerConnectionManager.instance.sendControl(peerId, {
      'type': PeerCliExecuteHandler.respType,
      if (reqId != null) 'req_id': reqId,
      ...result,
    });
  }

  Future<bool> submitCommandApproval({
    required String peerId,
    required String approvalId,
    required String decision,
    required String argsDigest,
    String remember = 'once',
    String deviceId = '',
    String deviceName = '',
  }) async {
    final frame = <String, dynamic>{
      'type': 'approval.resp',
      'approval_id': approvalId,
      'decision': decision,
      'remember': remember,
      'args_digest': argsDigest,
      if (deviceId.isNotEmpty) 'device_id': deviceId,
      if (deviceName.isNotEmpty) 'device_name': deviceName,
    };
    var sent = await PeerConnectionManager.instance.sendControl(
      peerId,
      frame,
      waitForReconnect: const Duration(seconds: 8),
    );
    if (!sent) {
      await Future<void>.delayed(const Duration(seconds: 1));
      sent = await PeerConnectionManager.instance.sendControl(
        peerId,
        frame,
        waitForReconnect: const Duration(seconds: 8),
      );
    }
    if (!sent) {
      _log.warning(
        '命令审批响应未能送达主机 approvalId=$approvalId decision=$decision',
        tag: _tag,
      );
    }
    return sent;
  }

  Future<void> _onCmdInvoke(String peerId, Map<String, dynamic> data) async {
    Map<String, dynamic> result;
    try {
      result = await DeviceCommandRunner().handle(data);
    } catch (e) {
      result = {
        'type': 'cmd.result',
        'call_id': data['call_id'],
        'ok': false,
        'error': {
          'code': 'internal',
          'message': e.toString(),
          'retryable': false,
        },
      };
    }
    final reqId = data['req_id'];
    await PeerConnectionManager.instance.sendControl(peerId, {
      ...result,
      if (reqId != null) 'req_id': reqId,
    });
  }

  // 会话创建已迁到主机：App 不再处理主机发来的 session_create_req，也不再
  // 在本地建会话。切换卡片由 agent_meta_changed kind=sessions 带下来。
  // 见 services/session/host_session_switch_card.dart。

  /// 主机放弃这张卡片了。reason 见帧里的 `reason` 字段（`timeout` / `cancelled`）。
  ///
  /// 收到就得把本地账簿一起收掉：卡片还留在 [_approvalToRequest] 里的话，它
  /// 继续撑着 `openApprovals`，`agent_done` 会被无限缓冲、这个回合永远不结束；
  /// 用户再点一下也只会发一条对端必然丢弃的裁决。
  void _onInteractionClosed(Map<String, dynamic> data) {
    final approvalId = data['approval_id'] as String?;
    if (approvalId == null || approvalId.isEmpty) {
      _log.warning('agent_interaction_closed: missing approval_id',
          tag: 'PeerApproval');
      return;
    }
    final reason = data['reason'] as String? ?? 'timeout';
    _log.info(
      'agent_interaction_closed: approvalId=$approvalId reason=$reason',
      tag: 'PeerApproval',
    );
    // 主机收下 deferred 卡的答案时会把 reason=answered_elsewhere 的收场帧
    // 广播给所有设备，包括刚提交答案的这一台。此刻 submitForm 还在等 ack：
    // 让这帧按「已在别处作答」收卡，会摘掉 _deferredForms 的等待位、并在
    // 随后写入的 submitted_values 上盖一层 closed。本机这张卡由提交路径自己
    // 收尾，这帧只该给别的设备用；主机真拒收时 ack 会自己调
    // _applyInteractionClosed。
    if (reason == 'answered_elsewhere' &&
        _cardAckWaiters.containsKey(approvalId)) {
      return;
    }
    _applyInteractionClosed(approvalId, reason);
  }

  /// 把一张作废的卡片从本地账簿里摘掉，并通知 UI 收起可点态。
  ///
  /// 已提交过裁决的卡片只摘账簿、不改界面：那说明主机其实收到了答案，卡上的
  /// 勾是对的，不能因为一条迟到的 closed 帧把用户的真实操作抹掉（最坏情况是
  /// 提交与超时撞在一起，主机没采纳 —— 那就由对话里模型的下一句来说明）。
  void _applyInteractionClosed(String approvalId, String reason) {
    final answered = _submittedApprovals.containsKey(approvalId) ||
        _submittedForms.containsKey(approvalId);
    // deferred 卡收到关闭帧（拒绝、或已在别处作答）时正常收掉：等待位在主机
    // 那边已经摘了，再留着只会让用户点出「已失效」。
    _deferredForms.remove(approvalId);
    final requestId = _approvalToRequest.remove(approvalId);
    _orphanedApprovals.remove(approvalId);
    _orphanedForms.remove(approvalId);
    _openFormFrames.remove(approvalId);
    _openApprovalFrames.remove(approvalId);
    if (requestId != null) {
      final pending = _pending[requestId];
      if (pending != null && pending.openApprovals > 0) {
        pending.openApprovals--;
        if (pending.openApprovals == 0) pending.idleSince = DateTime.now();
      }
      _tryCompleteBufferedDone(requestId);
    }
    // 聊天页不在时没有人听上面的流，卡片会一直可点。写进消息本身，下次打开就是作废态。
    if (!answered) {
      unawaited(_persistInteractionClosed(approvalId, reason));
    }
    if (answered || _interactionClosedController.isClosed) return;
    _interactionClosedController.add((approvalId: approvalId, reason: reason));
  }

  /// 回合结束时，把还挂在这个回合上的卡片一并判为作废。
  ///
  /// `agent_interaction_closed` 只发一次（主机超时后自己往下跑），手机当时不
  /// 在线就收不到。回合结束是同一件事的第二个信号，用它兜底，免得屏幕上永远
  /// 留一张点不动的卡。只扫「没答过」的：答过的在 submit 时就已从这些表里摘掉。
  void _closeCardsOfRequest(String requestId, String reason) {
    // 已经 deferred 的卡还等着用户以后作答，不能被这一轮的结束收掉。
    final ids = <String>{
      for (final e in _approvalToRequest.entries)
        if (e.value == requestId && !_deferredForms.containsKey(e.key)) e.key,
      for (final e in _orphanedApprovals.entries)
        if (e.value['request_id'] == requestId &&
            !_deferredForms.containsKey(e.key))
          e.key,
      for (final e in _orphanedForms.entries)
        if (e.value['request_id'] == requestId &&
            !_deferredForms.containsKey(e.key))
          e.key,
    };
    for (final id in ids) {
      _applyInteractionClosed(id, reason);
    }
  }

  /// 作废帧到了，但聊天页可能不在。按交互 id 把库里的卡片收起来。
  Future<void> _persistInteractionClosed(
    String interactionId,
    String reason,
  ) async {
    if (interactionId.isEmpty) return;
    if (!getIt.isRegistered<LocalDatabaseService>()) return;
    try {
      final rows = await _db.findMessagesByMetadataMatch(interactionId);
      for (final row in rows) {
        await _writeClosedMetadata(
          row,
          (metadata) => metadataClosingInteraction(
            metadata,
            interactionId: interactionId,
            reason: reason,
          ),
        );
      }
    } catch (e) {
      _log.warning('persist interaction closed failed: $e',
          tag: 'PeerApproval', error: e);
    }
  }

  /// 回合结束时的兜底。进程重启后内存里没有卡片 id，作废帧也早就丢了，
  /// 只能按流式消息和 `request_id` 把还开着的卡收起来。
  Future<void> _persistTurnCardsClosed(
    _PendingRequest pending,
    String requestId,
    String reason,
  ) async {
    if (!getIt.isRegistered<LocalDatabaseService>()) return;
    try {
      final partialId = pending.partialMessageId;
      if (partialId != null && partialId.isNotEmpty) {
        final row = await _db.getMessageById(partialId);
        if (row != null) {
          await _writeClosedMetadata(
            row,
            (metadata) => metadataClosingOpenCards(metadata, reason: reason),
          );
        }
      }
      final channelId = pending.channelId;
      if (channelId.isEmpty || requestId.isEmpty) return;
      final rows = await _db.getChannelMessagesByMetadataMatch(
        channelId,
        requestId,
      );
      for (final row in rows) {
        await _writeClosedMetadata(
          row,
          (metadata) => metadataClosingOpenCards(metadata, reason: reason),
        );
      }
    } catch (e) {
      _log.warning('persist turn cards closed failed: $e',
          tag: 'PeerApproval', error: e);
    }
  }

  /// 库里是否还有一张没提交、没作废的表单卡。
  ///
  /// 这是 [submitForm] 的 known-guard 在进程重启后的凭据：卡是从
  /// [persistFormCard] 写的确定性行渲染出来的，内存账簿里当然找不到。
  /// 这张工具审批卡此刻还挂在某个回合上（或是主机补发的孤儿审批）。
  /// 停靠卡只接这些：历史里没收场的旧卡点下去只会报「已失效」。
  bool isApprovalTracked(String approvalId) =>
      _approvalToRequest.containsKey(approvalId) ||
      _orphanedApprovals.containsKey(approvalId);

  Future<bool> _isPersistedOpenForm(String approvalId, {String? channelId}) async =>
      (await _persistedOpenFormMeta(approvalId, channelId: channelId)) != null;

  /// 卡片行里那张还能点的主机表单；连同 `form.deferred` 一起带回，供回合外
  /// 作答判定用。读不到、别的会话、已提交或已作废都返回 null。
  Future<Map<dynamic, dynamic>?> _persistedOpenFormMeta(
    String approvalId, {
    String? channelId,
  }) async {
    if (!getIt.isRegistered<LocalDatabaseService>()) return null;
    try {
      final row = await _db.getMessageById(
        PeerApprovalPayload.formCardMessageId(approvalId),
      );
      if (row == null) return null;
      final current = channelId?.trim() ?? '';
      if (current.isNotEmpty) {
        // 别的会话里残留的同 id 卡不算「本会话认识的卡」。
        final rowChannel = row['channel_id']?.toString() ?? '';
        if (rowChannel.isNotEmpty &&
            rowChannel != current &&
            hostSessionIdForChannel(rowChannel) != current) {
          return null;
        }
      }
      final raw = row['metadata'];
      if (raw is! String || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      if (current.isNotEmpty) {
        final cardChannel = decoded['card_channel_id']?.toString().trim() ?? '';
        if (cardChannel.isNotEmpty && cardChannel != current) {
          return null;
        }
      }
      final form = decoded['form'];
      if (form is! Map) return null;
      if (form['submitted_values'] != null || form['closed'] != null) {
        return null;
      }
      if (form['peer_form'] is! Map) return null;
      return Map<dynamic, dynamic>.from(form);
    } catch (e) {
      _log.warning('read persisted form failed: $e',
          tag: 'PeerApproval', error: e);
      return null;
    }
  }

  /// 孤儿审批卡（第 7 轮 `_publishOrphanCardToHub` 落的 `peer_approval_<id>`
  /// 行）在 App 重启后也可能先于主机补投被渲染出来。和表单同款：认行、认
  /// 归属、认未收场，避免把主机还在等的卡判成「已失效」。
  Future<bool> _isPersistedOpenApproval(
    String approvalId, {
    String? channelId,
  }) async {
    if (!getIt.isRegistered<LocalDatabaseService>()) return false;
    try {
      final row = await _db.getMessageById(
        PeerApprovalPayload.approvalCardMessageId(approvalId),
      );
      if (row == null) return false;
      final current = channelId?.trim() ?? '';
      final decoded = _decodedMetadata(row);
      if (current.isNotEmpty) {
        final rowChannel = row['channel_id']?.toString() ?? '';
        if (rowChannel.isNotEmpty &&
            rowChannel != current &&
            hostSessionIdForChannel(rowChannel) != current) {
          return false;
        }
        final cardChannel =
            decoded['card_channel_id']?.toString().trim() ?? '';
        if (cardChannel.isNotEmpty && cardChannel != current) return false;
      }
      final card = decoded['action_confirmation'];
      if (card is! Map) return false;
      if (card['confirmation_id']?.toString() != approvalId) return false;
      if (card['selected_action_id'] != null || card['closed'] != null) {
        return false;
      }
      // 必须是主机侧的 peer 审批卡；本地 She / CLI 工具卡没有这个上下文。
      return card['confirmation_context'] == 'peer';
    } catch (e) {
      _log.warning('read persisted approval failed: $e',
          tag: 'PeerApproval', error: e);
      return false;
    }
  }

  /// 提交成功后把答案写回卡片行。
  ///
  /// 不写的话重启后又变回一张可以再答一次的表单，而主机早已收下这一份。
  Future<void> _persistFormSubmitted(
    String approvalId,
    Map<String, dynamic> values,
  ) async {
    if (!getIt.isRegistered<LocalDatabaseService>()) return;
    try {
      final row = await _db.getMessageById(
        PeerApprovalPayload.formCardMessageId(approvalId),
      );
      if (row == null) return;
      await _writeClosedMetadata(row, (metadata) {
        final raw = metadata['form'];
        if (raw is! Map) return null;
        final form = Map<String, dynamic>.from(raw);
        if (form['submitted_values'] != null) return null;
        form['submitted_values'] = values;
        metadata['form'] = form;
        return metadata;
      });
    } catch (e) {
      _log.warning('persist form submitted failed: $e',
          tag: 'PeerApproval', error: e);
    }
  }

  /// 同一行 metadata 的读改写串行链，避免 deferred / turn_ended 互相覆盖。
  ///
  /// 两张写都可能先读到同一份旧快照、再各写各的：`turn_ended` 会盖上
  /// `closed`，把刚写进去的 `deferred` 冲掉，卡片重启后变成不可答。
  /// 这里按消息 id 排队，并且每次都在锁内重读最新行再改。
  final SerialTaskQueue<String> _metadataWrites = SerialTaskQueue<String>();

  Future<void> _writeClosedMetadata(
    Map<String, dynamic> row,
    Map<String, dynamic>? Function(Map<String, dynamic> metadata) close,
  ) {
    final id = row['id'] as String? ?? '';
    if (id.isEmpty) return Future<void>.value();
    return _metadataWrites.run(id, () async {
      final fresh = await _db.getMessageById(id);
      if (fresh == null) return;
      final raw = fresh['metadata'];
      if (raw is! String || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final value = close(Map<String, dynamic>.from(decoded));
      if (value == null) return;
      await _db.updateMessageMetadata(id, value);
    });
  }

  void _finishPending(String requestId, Map<String, dynamic> data) {
    final p = _pending.remove(requestId);
    if (p == null || p.completer.isCompleted) return;
    _stopCatchUp(p);
    _clearPersistedTurn(requestId);
    _closeCardsOfRequest(requestId, 'turn_ended');
    unawaited(_persistTurnCardsClosed(p, requestId, 'turn_ended'));
    final metadata = (data['metadata'] as Map?)?.cast<String, dynamic>();
    p.completer.complete(PeerChatResult(
      content: data['content'] as String? ?? '',
      metadata: data['deferred'] == true
          ? {...?metadata, 'deferred': true}
          : metadata,
      requestId: requestId,
    ));
  }

  /// 主机 `session.state` 明确宣告这些 request 已终态（live 的 `agent_done`
  /// 断线丢了）：把还挂着的 `sendChat` / `awaitPendingTurn` Future 收口。
  ///
  /// 这是「会话结束了还显示正在输入」的根因闭环，而不是另造一条落库路径：
  /// Future 返回后 `_sendViaPeerProtocol` / `_awaitRestoredPeerTurn` 会照常
  /// 跑 `deletePartial` → `buildPeerFinalContent` → 去重落库 →
  /// `_emitCompletion`，`DispatchService` 的编排闭环也跟着恢复。
  ///
  /// [terminalReasons] 是 turnId → 主机 `last_terminal.reason`。主机 reason
  /// 是任意透传字符串（实测全集：`end_turn` / `deferred` / `cancelled` /
  /// `error` / `lost` / `node_offline` / `timeout` / `timeout_hard` /
  /// `timeout_idle`），只有 `end_turn` 与 `deferred` 是「正常收束」，其余一律
  /// 按失败终态处理，绝不能合成成功 done 写出「Task completed」：
  /// - `end_turn`（以及空串 / 老主机缺省）：正常 done；
  /// - `deferred`：带 `deferred:true`，让发送路径跳过空回复；
  /// - 其余：走 `_onError` 错误终态，语义与 live `agent_error` 一致。
  ///
  /// **审批门**：`p.openApprovals > 0` 时不能碰 pending。`_onDone` 会把 live
  /// done 缓冲在 `p.bufferedDone` 等用户答卡；这里若直接 `_finishPending` /
  /// `_onError` 会删 pending、清磁盘行并 `_closeCardsOfRequest` 关掉还没答的
  /// 卡，用户作答再也回不来。UI 侧（typing / 前台 / partial）已由
  /// `ChatService._settleDmTasks` 清掉，这一轮的 Future 交给审批卡自己收尾。
  Future<int> settleInflightTurnsForHostIdle(
      Map<String, String> terminalReasons) async {
    var settled = 0;
    for (final entry in terminalReasons.entries) {
      final rid = entry.key;
      if (rid.isEmpty) continue;
      final p = _pending[rid];
      if (p == null || p.completer.isCompleted) {
        // pending 已被 live 终态路径收掉、或根本没在本机登记（冷启动前
        // 的孤儿行）：磁盘行仍可能残留，幂等清一次。
        _clearPersistedTurn(rid);
        continue;
      }
      // durable `message.created` 用 request id 当助手消息 id。主机终稿若已
      // 落地，直接读它作为 content；绝不拿空的 `p.answerContent` 让发送路径
      // 兜底成「Task completed」空气泡（后续更短的 durable 正文会因长度
      // 规则盖不回来）。读不到时带 host_idle 标记让发送路径跳过落库，正文
      // 交给稍后到达的 durable 行 / 恢复票据。
      var durableContent = '';
      if (getIt.isRegistered<LocalDatabaseService>()) {
        try {
          final row = await _db.getMessageById(peerhistAgentMessageId(rid));
          final text = row?['content'];
          if (text is String) durableContent = text;
        } catch (e) {
          _log.debug('read durable reply for $rid failed: $e', tag: _tag);
        }
      }
      final content = durableContent.isNotEmpty
          ? durableContent
          : p.answerContent;
      final hasFinalText = content.isNotEmpty;
      if (p.openApprovals > 0) {
        // 卡还在等人答，不动 pending / 磁盘行 / 卡。但 live done 丢失时
        // p.bufferedDone 是空的：答卡归零后 `_tryCompleteBufferedDone` 会直接
        // 返回，send Future 与派发编排要等 30 分看门狗。这里按主机终态合成
        // bufferedDone，让审批归零时照常收口（同样不许凭空造正文）。
        if (p.bufferedDone == null) {
          final reason = entry.value;
          // `_finishPending` 只把 `data['metadata']` 透给 PeerChatResult，
          // 顶层字段会丢；host_idle 必须进 metadata 才能让发送路径跳过
          // 「Task completed」空气泡。
          p.bufferedDone = <String, dynamic>{
            'request_id': rid,
            'content': content,
            if (reason == 'deferred') 'deferred': true,
            'metadata': <String, dynamic>{
              if (!hasFinalText) 'host_idle': true,
            },
          };
          if (isHostTerminalFailure(reason)) {
            p.bufferedDoneFailureReason = reason;
          }
        }
        _log.info(
          'host idle: keep pending turn $rid (openApprovals='
          '${p.openApprovals}, bufferedDone synthesized)',
          tag: _tag,
        );
        continue;
      }
      final reason = entry.value;
      _log.info('host idle: finishing inflight turn $rid reason=$reason '
          'hasFinalText=$hasFinalText', tag: _tag);
      if (isHostTerminalFailure(reason)) {
        // 明确失败集合：cancelled / error / lost / node_offline /
        // hub_restart / superseded / timeout*。与 live `agent_error` 走同一错误闭环。
        _onError({
          'request_id': rid,
          'message': reason == 'cancelled' ? '回合已取消' : '主机回合结束：$reason',
        });
      } else {
        // 其余一律正常终态：end_turn / deferred / reply_settle /
        // timeout_explained / cursor_notice / timeout_idle / 未来新增带正文的
        // agent_done。不能因为「不在白名单」就把成功回合写成错误系统消息。
        // 没有终稿时 host_idle:true 让发送路径跳过落库，不写空气泡。
        _finishPending(rid, {
          'content': content,
          if (reason == 'deferred') 'deferred': true,
          if (!hasFinalText) 'metadata': <String, dynamic>{'host_idle': true},
        });
      }
      settled++;
    }
    return settled;
  }

  void _tryCompleteBufferedDone(String requestId) {
    final p = _pending[requestId];
    if (p == null || p.openApprovals > 0 || p.bufferedDone == null) return;
    final failure = p.bufferedDoneFailureReason;
    p.bufferedDoneFailureReason = null;
    if (failure != null) {
      // 主机 idle 宣告的失败终态：答卡归零后仍走错误闭环，不能因为
      // bufferedDone 是合成 done 就把 error / cancelled 当成功。
      _onError({
        'request_id': requestId,
        'message': failure == 'cancelled' ? '回合已取消' : '主机回合结束：$failure',
      });
      return;
    }
    _finishPending(requestId, p.bufferedDone!);
  }

  void _onDone(Map<String, dynamic> data) {
    final requestId = data['request_id'] as String?;
    if (requestId == null) return;
    final p = _pending[requestId];
    if (p == null || p.completer.isCompleted) return;
    if (p.openApprovals > 0) {
      p.bufferedDone = Map<String, dynamic>.from(data);
      _log.info(
        'agent_done buffered for requestId=$requestId '
        'openApprovals=${p.openApprovals}',
        tag: 'PeerApproval',
      );
      return;
    }
    _finishPending(requestId, data);
  }

  void _onError(Map<String, dynamic> data, {bool recoverable = false}) {
    final requestId = data['request_id'] as String?;
    if (requestId == null) return;
    final p = _pending[requestId];
    if (p == null || p.completer.isCompleted) return;
    if (recoverable) {
      // 主机受理过这条 turn（lost/expired），结果可能仍在远端 transcript。
      // 不写失败消息、不诱导重发，交给恢复票据自愈。
      unawaited(_failTurnAsRecoverable(
        requestId,
        p,
        reason: data['message'] as String? ?? 'resume_miss',
        closeCards: true,
      ));
      return;
    }
    _pending.remove(requestId);
    _stopCatchUp(p);
    _clearPersistedTurn(requestId);
    _closeCardsOfRequest(requestId, 'turn_ended');
    unawaited(_persistTurnCardsClosed(p, requestId, 'turn_ended'));
    final message = data['message'] as String? ?? 'Peer agent error';
    final Object failure = data['code'] == 'queue_full'
        ? QueueFullException(message)
        : Exception(message);
    p.completer.completeError(failure);
  }

  /// 主机队列满 / 限流回 `peer_busy`（尤其密封帧 `pouch_sealed` 场景）：
  /// 尚未被主机受理的回合做有限次退避补发（同 request_id 幂等），超限则立刻报错收口。
  void _onPeerBusy(Map<String, dynamic> data) {
    final requestId = data['request_id'] as String? ?? '';
    if (requestId.isEmpty) return;
    final p = _pending[requestId];
    if (p == null || p.completer.isCompleted || p.heardFromHost) return;
    final retryAfterMs = (data['retry_after_ms'] as num?)?.toInt() ?? 1000;
    final delayMs = retryAfterMs.clamp(300, 5000);
    if (p.agentChatFrame != null && p.agentChatResendCount < 2) {
      p.agentChatResendCount++;
      Timer(Duration(milliseconds: delayMs), () {
        if (!p.completer.isCompleted &&
            identical(_pending[requestId], p) &&
            !p.heardFromHost) {
          unawaited(_resendAgentChat(p.peerId, requestId, p));
        }
      });
      return;
    }
    _onError({
      'request_id': requestId,
      'message': data['message'] as String? ?? '主机正忙，请稍后重试',
    });
  }

  /// H9-4 / H9-9：主机对「找不到归属 / 驱动已结束」的 deferred 节点卡回答
  /// 不再静默写消息，而是回这条错误帧并**保留卡片**。
  static bool _isDeferredCardError(Map<String, dynamic> data) {
    final code = data['code']?.toString() ?? '';
    return code == 'orphan_card' || code == 'answer_pending';
  }

  /// 把错误交给 UI、把已经乐观标成「已提交」的卡退回可答态。
  /// 绝不能走 [_onError]：那会关掉卡片、把在途回合当成失败完成。
  Future<void> _onDeferredCardError(
    Map<String, dynamic> data, {
    String peerId = '',
  }) async {
    final code = data['code']?.toString() ?? '';
    final requestId = data['request_id']?.toString() ?? '';
    final message = (data['error'] ?? data['message'])?.toString() ?? '';
    _log.warning(
      'deferred card answer rejected: code=$code requestId=$requestId '
      'message=$message',
      tag: _tag,
    );
    // 错误帧只带 request_id：从近期提交记录和各张卡账簿反查 approvalId。
    final approvalIds = <String>{};
    final recent = requestId.isEmpty
        ? null
        : _recentFormAnswersByRequest.remove(requestId);
    if (recent != null) approvalIds.add(recent);
    for (final entry in _approvalToRequest.entries) {
      if (requestId.isNotEmpty && entry.value == requestId) {
        approvalIds.add(entry.key);
      }
    }
    for (final entry in _deferredForms.entries) {
      if (requestId.isNotEmpty && entry.value == requestId) {
        approvalIds.add(entry.key);
      }
    }
    for (final entry in _orphanedForms.entries) {
      if (requestId.isNotEmpty &&
          entry.value['request_id']?.toString() == requestId) {
        approvalIds.add(entry.key);
      }
    }
    for (final entry in _openFormFrames.entries) {
      if (requestId.isNotEmpty &&
          entry.value['request_id']?.toString() == requestId) {
        approvalIds.add(entry.key);
      }
    }
    for (final approvalId in approvalIds) {
      // 别假装回答成功：清掉自动回填记录，把卡重新挂成回合外可答。
      _submittedForms.remove(approvalId);
      _deferredForms[approvalId] = requestId;
      if (_deferredForms.length > 50) {
        _deferredForms.remove(_deferredForms.keys.first);
      }
      final write = _formSubmitWrites.remove(approvalId);
      if (write != null) await write;
      await _persistFormDeferred(approvalId, requestId, peerId, reopen: true);
      if (!_formDeferredController.isClosed) {
        _formDeferredController.add(
          (approvalId: approvalId, requestId: requestId, reopened: true),
        );
      }
    }
    if (!_deferredCardErrorController.isClosed) {
      _deferredCardErrorController.add(
        (requestId: requestId, code: code, message: message),
      );
    }
  }

  /// Test seam：模拟一张刚刚提交、但主机还没确认的 deferred 表单。
  @visibleForTesting
  void debugSeedSubmittedFormAnswer({
    required String approvalId,
    required String requestId,
  }) {
    _submittedForms[approvalId] = const {
      'action': 'accept',
      'content': <String, dynamic>{},
      'deferred': true,
    };
    _recentFormAnswersByRequest[requestId] = approvalId;
  }

  @visibleForTesting
  bool debugIsFormSubmitted(String approvalId) =>
      _submittedForms.containsKey(approvalId);

  // ── agent 列表注入 / 清理 ──────────────────────────────────────────────

  void _onConnectionEvent(PeerConnectionEvent event) {
    if (event.type == PeerConnectionEventType.connected) {
      // 断线前的会话摘要/已读水位可能已经过期，重连后必须允许立刻重同步。
      invalidateReadStateSync(event.peerId);
      unawaited(syncAllPeerAgentsReadState(event.peerId));
      // 还没登录就要名单，主机会回 pouch_login_required，登录页会被反复推掉。
      if (_pouchLoginReady(event.peerId)) _greetHost(event.peerId);
      if (_handlersReadyForResume) {
        unawaited(_resumeSuspendedTurns(event.peerId));
      }
      _flushReconcileHints(event.peerId);
      // 重连是最有可能补回结果的时刻，别等下一个 5s 节拍。
      if (_recoveryTickets.isNotEmpty) unawaited(_runRecoveryCycle());
    } else if (event.type == PeerConnectionEventType.disconnected) {
      _dropFreshCommands(event.peerId);
      _suspendPendingForPeer(event.peerId);
      // 主动丢弃半开连接后马上就会重连。仍然要 suspend 在途 turn（重连后
      // 才会发 resume），但不必把 agent 闪成离线再闪回来。
      final data = event.data;
      final stale = data is Map && data['stale'] == true;
      if (!stale) {
        unawaited(_markPeerAgentsOffline(event.peerId));
      }
    }
  }

  /// PeerConnectionManager.resumeAll 的征询钩子：该 peer 是否存在尚未完成的
  /// sendChat turn（含审批待决）。
  ///
  /// 目前只对 worker 生效（CLI 流断连会被 hub 补错误终态）。普通 agent turn
  /// 可以安全跨连接，重连后由 resume_req 断点续传，因此不阻止探活重建。
  bool _hasInFlightTurnForPeer(String peerId) {
    for (final p in _pending.values) {
      if (p.peerId == peerId && !p.completer.isCompleted) return true;
    }
    return false;
  }

  /// Peer 断连时把在途 turn 挂起（suspended）而不是判死：hub 侧的 turn 在
  /// peer 级注册表里存活（输出路由到「当前活连接」），重连后经
  /// `agent_turn_resume_req` 按 receivedLength 断点续传。只有重连超过
  /// [suspendWaitHardCap] 仍无望时才由看门狗交给恢复票据补回。
  void _suspendPendingForPeer(String peerId) {
    var count = 0;
    for (final p in _pending.values) {
      if (p.peerId != peerId || p.completer.isCompleted) continue;
      p.suspendedSince ??= DateTime.now();
      // 允许重连后重新发起 resume
      p.resumeInFlight = false;
      p.resumeBaseLength = null;
      count++;
    }
    if (count > 0) {
      _log.warning(
        'peer disconnected — suspending $count in-flight turn(s) for resume',
        tag: 'PeerApproval',
      );
    }
  }

  /// 重连成功后的恢复序列：
  /// 1. 挂起期间本地取消的 turn → 补发 agent_cancel；
  /// 2. 其余挂起的 turn → 发 agent_turn_resume_req（断点 = receivedLength），
  ///    并启动应答看门狗：无应答时重发（重连竞态会偶发吞帧），重试耗尽仍无
  ///    应答（旧 hub 不支持续传）才明确失败。
  Future<void> _resumeSuspendedTurns(String peerId) async {
    // 1. flush 挂起期间本地取消的 turn
    for (final entry in _cancelledWhileSuspended.entries.toList()) {
      if (entry.value != peerId) continue;
      _cancelledWhileSuspended.remove(entry.key);
      _log.info(
        'flush queued cancel requestId=${entry.key}',
        tag: 'PeerApproval',
      );
      unawaited(PeerConnectionManager.instance.sendControl(peerId, {
        'type': 'agent_cancel',
        'request_id': entry.key,
      }));
    }

    // 2. 逐 turn 发 resume_req
    //
    // 先拍快照：`await _sendResumeReq` 会让出事件循环，期间到达的应答可能
    // 完成并移除 `_pending` 里的条目（lost/error 直接收尾）。直接遍历 map
    // 会在这里抛 concurrent modification。
    for (final entry in _pending.entries.toList()) {
      final requestId = entry.key;
      final p = entry.value;
      if (p.peerId != peerId || p.completer.isCompleted) continue;
      if (p.suspendedSince == null) continue;
      // 内容已完整在手（done 已到，只差审批裁决）—— 不需要续传，
      // 走卡片重发路径即可（E38：hub 若重启过，resume 会把成功 turn 误判 lost）。
      if (p.bufferedDone != null) {
        p.suspendedSince = null;
        continue;
      }
      if (p.resumeInFlight) continue;
      p.resumeInFlight = true;
      p.resumePurpose = _ResumePurpose.suspend;
      p.resumeBaseLength = p.receivedLength;
      _log.info(
        'resume turn requestId=$requestId known=${p.receivedLength}',
        tag: 'PeerApproval',
      );
      final sent = await _sendResumeReq(peerId, requestId, p);
      if (!sent.sent) {
        // 仍未连通 —— 回滚标志，等下一次 connected 事件重试。
        p.resumeInFlight = false;
        p.resumePurpose = _ResumePurpose.none;
        p.resumeBaseLength = null;
        continue;
      }
      _watchResumeResponse(peerId, requestId, resumeRetryCount,
          failOnExhausted: true, probeSeq: sent.seq);
    }
  }

  /// 发送成功后确认 `agent_chat` 真的到了主机。
  ///
  /// WebSocket / tunnel 的 send 只保证写进本地 socket，半开连接上会静默
  /// 成功。主机在收到 `agent_chat` 时同步 claim turn，因此发出后一直没收到
  /// 任何主机帧时，发一次 resume_req：streaming / done / error 说明主机有这
  /// 轮对话，`lost` 说明这一帧没到。命中 `lost` 立刻失败，让控制器把消息交
  /// 回输入框，而不是等连接活性超时（120s）后报一个含糊的「任务已丢失」。
  void _scheduleDeliveryProbe(
    String requestId,
    _PendingRequest p,
    String peerId,
  ) {
    p.deliveryProbeTimer?.cancel();
    p.deliveryProbeTimer = Timer(_effectiveDeliveryProbeDelay, () {
      p.deliveryProbeTimer = null;
      if (p.completer.isCompleted || p.heardFromHost) return;
      // 连接已断 / 已有续传探测在跑 → 交给断连恢复路径。
      if (p.suspendedSince != null || p.resumeInFlight) return;

      p.resumeInFlight = true;
      p.resumePurpose = _ResumePurpose.deliveryProbe;
      p.resumeBaseLength = p.receivedLength;
      _log.info(
        'delivery probe requestId=$requestId '
        '(no host frame in ${_effectiveDeliveryProbeDelay.inMilliseconds}ms)',
        tag: 'PeerApproval',
      );
      unawaited(_sendDeliveryProbe(peerId, requestId, p));
    });
  }

  Future<void> _sendDeliveryProbe(
    String peerId,
    String requestId,
    _PendingRequest p,
  ) async {
    final sent = await _sendResumeReq(peerId, requestId, p);
    if (!sent.sent) {
      p.resumeInFlight = false;
      p.resumePurpose = _ResumePurpose.none;
      p.resumeBaseLength = null;
      return;
    }
    // 只探测一次：旧 hub 不认识 resume_req，反复发只会制造噪声。
    // 应答丢失时退回到原有的慢路径（活性超时 / 断连续传）。
    _watchResumeResponse(peerId, requestId, 0,
        failOnExhausted: false, probeSeq: sent.seq);
  }

  /// 投递确认判定「主机没收到」后，用同一个 request_id 原样补发一次。
  ///
  /// 主机在入口按 request_id 去重（`TurnLog::accept_once`），所以即便第一帧
  /// 其实到了、只是确认帧丢了，补发也不会让同一回合跑两遍。补发成功后重新
  /// 挂投递确认：第二次仍 `lost` 才真正判失败。
  Future<void> _resendAgentChat(
    String peerId,
    String requestId,
    _PendingRequest p,
  ) async {
    final original = p.agentChatFrame;
    if (original == null || p.completer.isCompleted) return;
    // 带上已收到的长度：主机若其实已经受理，就只回缺的那一段，
    // 不会把客户端已经显示的正文再回放一遍。
    final frame = <String, dynamic>{
      ...original,
      'known_content_length': p.receivedLength,
    };
    final override = debugSendControlOverride;
    final bool sent;
    if (override != null) {
      sent = await override(peerId, frame);
    } else {
      sent = await PeerConnectionManager.instance.sendControl(
        peerId,
        frame,
        // 连接不可用时也等待重连补发；用户已经等了一会儿，不要立刻报错。
        waitForReconnect: _controlReconnectWait,
        abortWhen: () =>
            p.completer.isCompleted || !identical(_pending[requestId], p),
      );
    }
    if (p.completer.isCompleted || !identical(_pending[requestId], p)) return;
    if (!sent) {
      _log.warning('agent_chat resend failed requestId=$requestId');
      _markReconcileNeeded(requestId);
      _onError({
        'request_id': requestId,
        'message': '消息未能送达主机，请重新发送',
      });
      return;
    }
    if (p.heardFromHost) return;
    _log.info(
      'agent_chat resent requestId=$requestId — re-arming delivery probe',
      tag: 'PeerApproval',
    );
    _scheduleDeliveryProbe(requestId, p, peerId);
  }

  Duration get _effectiveDeliveryProbeDelay =>
      debugDeliveryProbeDelayOverride ?? deliveryProbeDelay;

  /// 连接仍存活但长时间无输出 —— 向 Hub 拉取 replay buffer 中可能遗漏的
  /// chunk/done（Hub↔ACP 瞬断、隧道丢帧等）。失败只记日志，下轮看门狗重试。
  Future<void> _probeStalledTurn(
    String requestId,
    String peerId,
    _PendingRequest p,
  ) async {
    if (p.completer.isCompleted || p.resumeInFlight) return;
    p.lastStallProbeAt = DateTime.now();
    p.resumeInFlight = true;
    p.resumePurpose = _ResumePurpose.stallProbe;
    p.resumeBaseLength = p.receivedLength;
    _log.info(
      'stall probe requestId=$requestId known=${p.receivedLength}',
      tag: 'PeerApproval',
    );
    final sent = await _sendResumeReq(peerId, requestId, p);
    if (!sent.sent) {
      p.resumeInFlight = false;
      p.resumePurpose = _ResumePurpose.none;
      p.resumeBaseLength = null;
      unawaited(_reconcileInflightFromRemoteHistory(p, requestId));
      return;
    }
    _watchResumeResponse(
      peerId,
      requestId,
      resumeRetryCount,
      failOnExhausted: false,
      probeSeq: sent.seq,
    );
    // 不依赖 resume 带回 done：远端 transcript 有助手回复即收口。
    unawaited(_reconcileInflightFromRemoteHistory(p, requestId));
  }

  /// 重连续传成功后，主机这条回合的转发通道仍挂在旧连接上，不会自动
  /// 往新连接续推。按 [reconnectCatchUpInterval] 短周期补拉，直到 done /
  /// error；再次断线时暂停，重连后由 [_resumeSuspendedTurns] 重新接上。
  void _scheduleReconnectCatchUp(
    String peerId,
    String requestId,
    _PendingRequest p,
  ) {
    // 每个有缺口的 live 分片都会进到这里；分片间隔远小于补拉周期，
    // 若每次重建计时器，周期定时器永远等不到触发，界面就一直不出流式
    // 内容，直到 done 才整段出现。已在补拉就保持原计时器。
    if (p.catchUpTimer?.isActive ?? false) return;
    p.catchUpTimer = Timer.periodic(_effectiveCatchUpInterval, (timer) {
      if (p.completer.isCompleted || !identical(_pending[requestId], p)) {
        timer.cancel();
        p.catchUpTimer = null;
        return;
      }
      if (p.suspendedSince != null ||
          p.upstreamReconnectingSince != null ||
          p.resumeInFlight ||
          p.openApprovals > 0) {
        return;
      }
      p.lastStallProbeAt = DateTime.now();
      p.resumeInFlight = true;
      p.resumePurpose = _ResumePurpose.stallProbe;
      p.resumeBaseLength = p.receivedLength;
      unawaited(() async {
        final sent = await _sendResumeReq(peerId, requestId, p);
        if (!sent.sent) {
          p.resumeInFlight = false;
          p.resumePurpose = _ResumePurpose.none;
          p.resumeBaseLength = null;
          return;
        }
        _watchResumeResponse(peerId, requestId, 0,
            failOnExhausted: false, probeSeq: sent.seq);
      }());
    });
  }

  void _stopCatchUp(_PendingRequest p) {
    p.catchUpTimer?.cancel();
    p.catchUpTimer = null;
    _clearResumeSlowPoll(p);
  }

  /// 清掉低频续传的全部状态：定时器、截止时刻、退避计数。任一 resume 应答
  /// 到达（续传已接上）或回合收尾时调用，下一轮断连会重新起算截止时刻，
  /// 不会复用上一轮已经过期的 deadline 把健康回合立刻判死。
  void _clearResumeSlowPoll(_PendingRequest p) {
    p.resumeSlowPollTimer?.cancel();
    p.resumeSlowPollTimer = null;
    p.resumePollDeadline = null;
    p.resumeSlowPollAttempts = 0;
  }

  /// 断连续传三帧无应答后的低频续传：保留在途回合（发送 Future、流式占位、
  /// 停止按钮都还在），按退避间隔再发一帧 resume_req。应答到达时走既有
  /// [_onTurnResumeResp] 的 suspend 分支（streaming → 3s 补拉，终态 → 收口）。
  void _scheduleResumeSlowPoll(
    String peerId,
    String requestId,
    _PendingRequest p,
  ) {
    p.resumeSlowPollTimer?.cancel();
    final delay = debugResumeSlowPollDelayOverride ??
        resumeSlowPollDelay(p.resumeSlowPollAttempts);
    p.resumeSlowPollTimer = Timer(delay, () async {
      p.resumeSlowPollTimer = null;
      if (p.completer.isCompleted || !identical(_pending[requestId], p)) {
        return;
      }
      // 已经续上（应答到达清掉了 suspendedSince）→ 慢轮询自然停止。
      if (p.suspendedSince == null) return;
      final deadline = p.resumePollDeadline;
      if (deadline != null && !DateTime.now().isBefore(deadline)) {
        _log.warning(
          'resume requestId=$requestId slow poll deadline reached '
          '— handing over to recovery ticket',
          tag: 'PeerApproval',
        );
        await _failTurnAsRecoverable(requestId, p,
            reason: 'resume_no_answer');
        return;
      }
      // 重连路径已经在发 resume_req：本轮让路，过一个周期再看。
      if (p.resumeInFlight) {
        _scheduleResumeSlowPoll(peerId, requestId, p);
        return;
      }
      p.resumeSlowPollAttempts++;
      p.resumeInFlight = true;
      p.resumePurpose = _ResumePurpose.suspend;
      p.resumeBaseLength = p.receivedLength;
      _log.info(
        'resume slow poll requestId=$requestId '
        'attempt=${p.resumeSlowPollAttempts} known=${p.receivedLength}',
        tag: 'PeerApproval',
      );
      final sent = await _sendResumeReq(peerId, requestId, p);
      if (p.completer.isCompleted || !identical(_pending[requestId], p)) {
        return;
      }
      // 发帧的 await 期间应答到了：_onTurnResumeResp 已把回合接回并清掉
      // 慢轮询状态，这里不能再补一个会误判「续传失败」的看门狗。
      if (p.suspendedSince == null || p.resumePollDeadline == null) return;
      if (!sent.sent) {
        p.resumeInFlight = false;
        p.resumePurpose = _ResumePurpose.none;
        p.resumeBaseLength = null;
        _scheduleResumeSlowPoll(peerId, requestId, p);
        return;
      }
      // 应答到达前若连接又断，suspend 会复位 resumeInFlight，看门狗随之
      // 退役；重连后 _resumeSuspendedTurns 重新接手，耗尽后回到这里。
      _watchResumeResponse(peerId, requestId, 0,
          failOnExhausted: true, probeSeq: sent.seq);
    });
  }

  Future<void> _reconcileInflightFromRemoteHistory(
    _PendingRequest p,
    String requestId,
  ) async {
    if (p.completer.isCompleted || p.sessionId.isEmpty) return;
    try {
      final history = await fetchHistory(
        peerId: p.peerId,
        remoteAgentId: p.remoteAgentId,
        sessionId: p.sessionId,
      );
      if (p.completer.isCompleted || history.isEmpty) return;
      _completeInflightTurnsFromRemoteHistory(
        remoteSessionId: p.sessionId,
        history: history,
      );
    } catch (e) {
      _log.warning(
        'stall-probe history reconcile failed requestId=$requestId: $e',
        tag: _tag,
        error: e,
      );
    }
  }

  /// 发一帧 resume_req（断点取 p.receivedLength 当前值），返回「是否发出」
  /// 与这一帧的序号：看门狗必须凭这个序号认领自己守候的帧，不能等
  /// `sendControl` 返回后再读 [resumeProbeSeq] —— 那段 await 里断连重连
  /// 可能已经发出了下一帧。
  ///
  /// 走 [PeerConnectionManager.sendControl] 的探活 + 等重连路径：半开连接
  /// 上 `sink.add` 会静默成功，帧到不了主机。因此续传应答一直不来时不能
  /// 立刻判死：断连续传会转入低频续传，只有长时间连主机业务帧都没有才
  /// 交给恢复票据（见 [_scheduleResumeSlowPoll]）。
  Future<({bool sent, int seq})> _sendResumeReq(
    String peerId,
    String requestId,
    _PendingRequest p,
  ) async {
    // 每帧一个序号：迟到的看门狗只对「自己这一帧」负责。
    final seq = ++p.resumeProbeSeq;
    final frame = <String, dynamic>{
      'type': 'agent_turn_resume_req',
      'request_id': requestId,
      'known_content_length': p.receivedLength,
    };
    final override = debugSendControlOverride;
    if (override != null) {
      return (sent: await override(peerId, frame), seq: seq);
    }
    final sent = await PeerConnectionManager.instance.sendControl(
      peerId,
      frame,
      waitForReconnect: _controlReconnectWait,
    );
    return (sent: sent, seq: seq);
  }

  /// 单次 resume 应答看门狗。只会处理自己守候的那一帧（[resumeProbeSeq]
  /// 不匹配就直接退役）；应答到达（[_onTurnResumeResp] 复位 resumeInFlight）
  /// 或连接再次断开（[suspend] 复位 resumeInFlight）后同样退役；无应答则
  /// 重发 resume_req（帧可能被重连竞态吞掉，hub 端幂等）。断连续传的重试
  /// 耗尽后不判死，转入 [_scheduleResumeSlowPoll]，只有上限到点才开票据。
  void _watchResumeResponse(
    String peerId,
    String requestId,
    int retriesLeft, {
    required bool failOnExhausted,
    required int probeSeq,
  }) {
    final p = _pending[requestId];
    if (p == null || p.completer.isCompleted || !p.resumeInFlight) return;
    Timer(_effectiveResumeResponseTimeout, () async {
      final cur = _pending[requestId];
      if (cur == null || cur.completer.isCompleted) return;
      // 只认自己守候的那一帧：补拉 / 重连发出的新探针会推进序号，旧的
      // 看门狗即便在 `resumeInFlight` 被重新置位时醒来也必须直接退役。
      if (cur.resumeProbeSeq != probeSeq) return;
      if (!cur.resumeInFlight) return;
      if (retriesLeft > 0) {
        _log.warning(
          'resume requestId=$requestId no answer in '
          '${_effectiveResumeResponseTimeout.inSeconds}s — resending '
          '(retries left: $retriesLeft, purpose=${cur.resumePurpose.name})',
          tag: 'PeerApproval',
        );
        // 刷新 drop-prefix 基准：重连后 live chunk 可能已补到，重发的
        // known_content_length 需反映最新 receivedLength。
        cur.resumeBaseLength = cur.receivedLength;
        final resent = await _sendResumeReq(peerId, requestId, cur);
        if (!resent.sent) {
          // 连接又不可用 —— 回滚标志，等下一次 connected 事件重新走 resume。
          cur.resumeInFlight = false;
          cur.resumePurpose = _ResumePurpose.none;
          cur.resumeBaseLength = null;
          return;
        }
        _watchResumeResponse(
          peerId,
          requestId,
          retriesLeft - 1,
          failOnExhausted: failOnExhausted,
          probeSeq: resent.seq,
        );
        return;
      }
      if (!failOnExhausted) {
        // 探测类请求（停滞补拉 / 投递确认）失败只复位，不判死 turn。
        _log.warning(
          '${cur.resumePurpose.name} requestId=$requestId timed out — '
          'not failing the turn',
          tag: 'PeerApproval',
        );
        cur.resumeInFlight = false;
        cur.resumePurpose = _ResumePurpose.none;
        cur.resumeBaseLength = null;
        return;
      }
      // 重试耗尽（旧 hub 不响应 resume_req，或重连竞态把三帧都吞了）。
      // 主机那条 turn 很可能还在跑：不判死、不开票据，保留在途回合
      // （发送 Future / 流式占位 / 停止按钮），转入有界低频续传。只有
      // [resumeSlowPollCap] 到点仍一帧应答都没有，才交给恢复票据。
      cur.resumeInFlight = false;
      cur.resumePurpose = _ResumePurpose.none;
      cur.resumeBaseLength = null;
      // 应答丢了但连接其实活着时 suspendedSince 可能已被清；慢轮询以它为
      // 「还没续上」的标记，这里补回（看门狗因此继续冻结 idle）。
      cur.suspendedSince ??= DateTime.now();
      final now = DateTime.now();
      final deadline = cur.resumePollDeadline ??=
          now.add(_effectiveResumeSlowPollCap);
      if (!now.isBefore(deadline)) {
        _log.warning(
          'resume requestId=$requestId no answer until slow poll deadline '
          '— handing over to recovery ticket',
          tag: 'PeerApproval',
        );
        await _failTurnAsRecoverable(requestId, cur,
            reason: 'resume_no_answer');
        return;
      }
      _log.warning(
        'resume requestId=$requestId no answer after retries — '
        'keeping turn alive, slow polling until $deadline',
        tag: 'PeerApproval',
      );
      _scheduleResumeSlowPoll(peerId, requestId, cur);
    });
  }

  Duration get _effectiveResumeResponseTimeout =>
      debugResumeResponseTimeoutOverride ?? resumeResponseTimeout;

  Duration get _effectiveResumeSlowPollCap =>
      debugResumeSlowPollCapOverride ?? resumeSlowPollCap;

  Duration get _effectiveCatchUpInterval =>
      debugReconnectCatchUpIntervalOverride ?? reconnectCatchUpInterval;

  /// Hub 侧 Hub↔ACP 传输断开：P2P 仍连着，冻结 idle 计时并等待恢复。
  void _onUpstreamReconnecting(Map<String, dynamic> data) {
    final requestId = data['request_id'] as String?;
    if (requestId == null) return;
    final p = _pending[requestId];
    if (p == null || p.completer.isCompleted) return;
    p.upstreamReconnectingSince ??= DateTime.now();
    _log.info(
      'upstream reconnecting requestId=$requestId — idle clock frozen',
      tag: 'PeerApproval',
    );
  }

  /// Hub 侧 Hub↔ACP 已恢复；若仍无 live 输出，stall probe 会在下一 tick 补拉。
  void _onUpstreamReconnected(Map<String, dynamic> data) {
    final requestId = data['request_id'] as String?;
    if (requestId == null) return;
    final p = _pending[requestId];
    if (p == null || p.completer.isCompleted) return;
    p.upstreamReconnectingSince = null;
    p.idleSince = DateTime.now();
    _log.info(
      'upstream reconnected requestId=$requestId',
      tag: 'PeerApproval',
    );
  }

  /// 处理 agent_turn_resume_resp：先经 drop-prefix 去重（重连后 live chunk
  /// 可能先于 resp 到达，与 delta 前缀重叠），再按 status 走既有完成路径。
  void _onTurnResumeResp(Map<String, dynamic> data, {String? fromPeerId}) {
    final requestId = data['request_id'] as String?;
    if (requestId == null) return;
    // 先补交互卡。帧在生成时只发过一次，断线那一下就丢了，续传带回的这张
    // 可能是唯一的机会。放在 `_pending` 判空之前 —— turn 恰好刚被清掉时，
    // 卡片更需要走孤儿路径而不是被一起丢掉。
    final recoveryTicket = _recoveryTickets[requestId];
    // 先补交互卡。帧在生成时只发过一次，断线那一下就丢了，续传带回的这张
    // 可能是唯一的机会。放在 `_pending` 判空之前 —— turn 恰好刚被清掉时，
    // 卡片更需要走孤儿路径而不是被一起丢掉。
    final peerForInteraction = _pending[requestId]?.peerId ??
        _requestAgents[requestId]?.peerId ??
        recoveryTicket?.peerId ??
        fromPeerId;
    if (peerForInteraction != null) {
      _redispatchPendingInteraction(
        peerForInteraction,
        data['pending_interaction'],
      );
    }
    if (recoveryTicket != null) {
      // 主机补发的终态帧到达时，给这一轮一次历史对账机会（聊天页订阅了
      // reconcileRequests）。
      final status = data['status'] as String? ?? '';
      if (status == 'done' || status == 'error') {
        _reconcileController.add(
            '${recoveryTicket.peerId}::${recoveryTicket.remoteAgentId}');
      }
    }
    if (!_pending.containsKey(requestId)) {
      _onRecoveryResumeResp(requestId, data);
    }
    final p = _pending[requestId];
    if (p == null) {
      // 主机重连后主动补发的终态帧。App 这边的在途记录可能已经清掉
      // （进程重启 / 超时清理 / 聊天页关掉），不能再走 _finishPending，
      // 否则没有会话可落。只标记一次历史对账，让聊天页从远端把这条
      // 回复拉回来，避免把同一段内容重复插进本地库。
      _reconcileOrphanTerminal(requestId, data, fromPeerId);
      return;
    }
    final purpose = p.resumePurpose;
    p.resumeInFlight = false;
    p.resumePurpose = _ResumePurpose.none;

    final rawDelta = data['delta'] as String? ?? '';
    final rawDeltas = data['deltas'];
    final base = p.resumeBaseLength ?? p.receivedLength;
    final streamMeta = data['stream_metadata'];
    var appliedDeltaLen = 0;
    if (rawDeltas is List && rawDeltas.isNotEmpty) {
      // 新主机带分阶段增量 `deltas`：先按每段的 progress/answer 归类准确分发，
      // 避免「思考阶段断线、正文阶段重连」把思考文本泄漏进回答气泡；
      // 最后再应用 `stream_metadata` 恢复权威 `progress_steps` 和当前分流态。
      final typed = applyTypedResumeDeltas(
        rawDeltas: rawDeltas,
        receivedLength: p.receivedLength,
        baseLength: base,
      );
      p.resumeBaseLength = null;
      for (final seg in typed) {
        p.onMetadata?.call(<String, dynamic>{
          'collapsible': seg.kind == 'progress',
        });
        p.receivedLength += seg.text.length;
        appliedDeltaLen += seg.text.length;
        p.idleSince = DateTime.now();
        p.onChunk?.call(seg.text);
      }
      if (streamMeta is Map) {
        p.onMetadata?.call(Map<String, dynamic>.from(streamMeta));
      }
    } else {
      final delta = applyResumeDelta(
        delta: rawDelta,
        receivedLength: p.receivedLength,
        baseLength: base,
      );
      p.resumeBaseLength = null;
      // 先恢复分流状态（R6：metadata 决定 splitter 对后续 chunk 的分流），
      // 再应用 delta。
      if (streamMeta is Map) {
        p.onMetadata?.call(Map<String, dynamic>.from(streamMeta));
      }
      if (delta.isNotEmpty) {
        p.receivedLength += delta.length;
        appliedDeltaLen = delta.length;
        p.idleSince = DateTime.now();
        p.onChunk?.call(delta);
      }
    }
    final delta = appliedDeltaLen;
    p.suspendedSince = null;
    p.upstreamReconnectingSince = null;
    // 续传应答到手 = 这一轮已经接上。清掉慢轮询状态，否则下一次断连会
    // 复用上一轮可能已过期的 deadline，把刚接回的健康回合立刻判死。
    _clearResumeSlowPoll(p);

    final status = data['status'] as String? ?? 'lost';
    _log.info(
      'turn resume resp requestId=$requestId status=$status '
      'delta=$delta (raw=${rawDelta.length})',
      tag: 'PeerApproval',
    );
    switch (status) {
      case 'streaming':
        // 续传成功 —— idle 看门狗从此刻重新计时。
        p.idleSince = DateTime.now();
        // 断连续传成功：旧连接已经不在转发流里，主机不会主动续推。
        // 按短周期补拉后续分片和终态，别让用户干等 180s 的停滞探测。
        if (purpose == _ResumePurpose.suspend) {
          _scheduleReconnectCatchUp(p.peerId, requestId, p);
        }
        break;
      case 'done':
        // Remote turn is finished. Bypass the openApprovals gate — a stale
        // count (hung submit / missed decrement) must not deadlock group
        // workflow on a member that already answered.
        _finishPending(requestId, {
          'content': data['content'] as String? ?? '',
          if (data['metadata'] != null) 'metadata': data['metadata'],
        });
        break;
      case 'error':
        _onError({
          'request_id': requestId,
          'message': data['message'] as String? ?? 'agent error',
        });
        break;
      case 'expired':
        // 主机确实跑过这条，只是正文按预算清理了。补发会被 request_id
        // 去重挡回去，没有意义；结果可能已落进远端 transcript，交给
        // 历史对账补回。
        _log.info(
          'turn expired at hub requestId=$requestId '
          'turnStatus=${data['turn_status']}',
          tag: 'PeerApproval',
        );
        _markReconcileNeeded(requestId);
        _onError(
          {
            'request_id': requestId,
            'message': '任务已结束，结果正在从历史记录补回',
          },
          recoverable: true,
        );
        break;
      case 'lost':
      default:
        // `lost` 有两种含义，主机用 `retryable` 区分（旧主机不带这个字段）：
        // - 从没受理过：agent_chat 大概率丢在半开连接上。用同一个
        //   request_id 原样补发一次，主机按 `accept_once` 去重，重复执行
        //   是安全的。
        // - 受理过但记录没了（by 重启/清理）：补发只会被去重挡回，
        //   直接失败并交给历史对账。
        //
        // 以前只有「投递探活」路径会补发；重连续传（suspend）命中 lost
        // 直接判死，于是网络一抖 / 一息屏就报「任务已结束或丢失」。
        final retryable = data['retryable'] is bool
            ? data['retryable'] as bool
            : !p.heardFromHost;
        if (retryable &&
            !p.heardFromHost &&
            p.agentChatFrame != null &&
            p.agentChatResendCount == 0) {
          p.agentChatResendCount++;
          _log.warning(
            'agent_chat missing at hub requestId=$requestId '
            '(purpose=${purpose.name}) — resending once',
            tag: 'PeerApproval',
          );
          unawaited(_resendAgentChat(p.peerId, requestId, p));
          break;
        }
        _log.warning(
          'turn gone at hub requestId=$requestId '
          'purpose=${purpose.name} heardFromHost=${p.heardFromHost} '
          'retryable=$retryable',
          tag: 'PeerApproval',
        );
        // 结果可能已落进远端 transcript，登记 reconcile 由历史同步补回。
        _markReconcileNeeded(requestId);
        // 主机用 retryable 区分两种 lost：true = 从没受理过，这条消息根本
        // 没送到，必须走普通失败 + 回填输入框；false = 受理过但记录被重启/
        // 清理，结果仍可能留在远端 transcript，才交给恢复票据自愈。
        // 不用 heardFromHost 推断：session_ack 之类的帧只能证明收到过一帧，
        // 不能证明主机还有这条回合。
        final hostHadTurn = retryable == false;
        _onError(
          {
            'request_id': requestId,
            'message': p.heardFromHost
                ? '与主机断开太久，任务状态已丢失；如无回复请重新发送'
                : '消息未能送达主机，请重新发送',
          },
          recoverable: hostHadTurn,
        );
        break;
    }
  }

  /// 恢复票据（或已失败的票据）收到 resume 应答。只调整票据节奏与收口，
  /// 不写任何消息行；「是否补回」仍只以 `peerhist_<requestId>` 落库为准。
  ///
  /// - `streaming`：主机回合还活着 → 宽限期起点归零、标记 hostActive、
  ///   5 秒内再试一轮，长任务不会因宽限期耗尽被判死（25h TTL 仍是硬顶）。
  /// - `done`：transcript 通常已写好 → 每张票据只触发一次即时对账；扑空就
  ///   退回原有退避，不会形成自激循环。
  /// - `error`：主机回合失败不会写 transcript → 立即收口为 failed 并带上
  ///   主机错误文案，不让用户干等宽限期。
  /// - `lost` / `expired`：保持原状。判死前发出的旧探针可能带回迟到的
  ///   lost，靠它收口会砍掉仍在跑的回合。
  /// - 已失败的票据收到 `done`：每进程复活一次并立即对账（不刷新创建时间，
  ///   TTL 照旧）。主机比宽限期晚结束时，结果到了也要有人去拉。
  void _onRecoveryResumeResp(String requestId, Map<String, dynamic> data) {
    final status = data['status'] as String? ?? '';
    final ticket = _recoveryTickets[requestId];
    if (ticket != null) {
      if (_recoveryCancelled.contains(requestId) ||
          _recoveryFinishing.containsKey(requestId)) {
        return;
      }
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      switch (status) {
        case 'streaming':
          final soon = nowMs + _effectiveRecoveryHostActiveRetry.inMilliseconds;
          final next = ticket.copyWith(
            firstMissAtMs: 0,
            hostActive: true,
            nextAttemptAtMs:
                ticket.nextAttemptAtMs > soon ? soon : ticket.nextAttemptAtMs,
          );
          _recoveryTickets[requestId] = next;
          unawaited(_persistRecoveryTicket(next));
          break;
        case 'done':
          if (!_recoveryDoneKicked.add(requestId)) return;
          if (_recoveryDoneKicked.length > 200) {
            _recoveryDoneKicked.remove(_recoveryDoneKicked.first);
          }
          // nextAttemptAtMs 归零：若上一轮还在跑（_runRecoveryFor 会直接
          // 返回），5 秒节拍也会立刻接手，这次唤醒不会丢。
          final next = ticket.copyWith(nextAttemptAtMs: 0);
          _recoveryTickets[requestId] = next;
          unawaited(_persistRecoveryTicket(next));
          _log.info(
            'recovery ticket got host done requestId=$requestId '
            '— reconciling now',
            tag: _tag,
          );
          _kickRecovery(requestId);
          break;
        case 'error':
          final message = (data['message'] as String? ?? '').trim();
          _log.info(
            'recovery ticket got host error requestId=$requestId '
            '— closing as failed',
            tag: _tag,
          );
          unawaited(_finishRecovery(
            ticket,
            recovered: false,
            reason: message.isEmpty ? '主机回合出错' : message,
          ));
          break;
        default:
          break;
      }
      return;
    }
    final failed = _recoveryFailures[requestId];
    if (failed != null && status == 'done') {
      unawaited(_reviveFailedRecovery(failed));
    }
  }

  Future<void> _reviveFailedRecovery(PeerRecoveryTicket failed) async {
    final requestId = failed.requestId;
    if (isPeerRecoveryTicketExpired(failed, now: DateTime.now())) return;
    // 先做完所有否决检查，再消耗「每进程只复活一次」的名额：被停止 /
    // 正在收口的票据不该白占掉这次机会，否则真正的迟到 done 再也补不回来。
    if (_recoveryCancelled.contains(requestId) ||
        _recoveryFinishing.containsKey(requestId) ||
        _recoveryTickets.containsKey(requestId)) {
      return;
    }
    if (_recoveryRevived.contains(requestId)) return;
    // 内存态先于任何 await 切换：此刻的停止能在 _recoveryTickets 里找到它。
    final revived = failed.copyWith(
      state: kPeerRecoveryStateRecovering,
      nextAttemptAtMs: 0,
      firstMissAtMs: 0,
    );
    _recoveryFailures.remove(requestId);
    _recoveryTickets[requestId] = revived;
    _log.info(
      'failed recovery ticket got host done requestId=$requestId — reviving',
      tag: _tag,
    );
    final persisted = await _persistRecoveryTicket(revived);
    if (!_recoveryTickets.containsKey(requestId) ||
        _recoveryCancelled.contains(requestId)) {
      return;
    }
    if (!persisted) {
      // 写不进去就退回失败态，别让内存和磁盘各说各话；一次性名额不消耗，
      // 下次重连补发的同一终态帧还能再试（否则用户永远停在「手动重发」）。
      _recoveryTickets.remove(requestId);
      _recoveryFailures[requestId] = failed;
      return;
    }
    // 落盘成功才算真正复活过。
    _recoveryRevived.add(requestId);
    _recoveryDoneKicked.add(requestId);
    _recoveryController.add(PeerTurnRecoveryEvent(
      PeerTurnRecoveryPhase.recovering,
      revived,
    ));
    _kickRecovery(requestId);
  }

  Duration get _effectiveRecoveryHostActiveRetry =>
      debugRecoveryHostActiveRetryOverride ?? recoveryHostActiveRetry;

  /// 把 hub 补交回来的交互帧走一遍实时帧的分发。
  /// 只可能是这两类：它们的本地簿记（孤儿缓存、已答回填、openApprovals
  /// 计数、`_approvalToRequest`）全在 [_onFormReq] / [_onApprovalReq] 里，
  /// 若当成 metadata 直接并进消息，这些簿记会被绕过 —— 用户点下去会被
  /// 判成过期卡（`PeerApprovalExpiredException`），卡片看着能点其实发不出去。
  void _redispatchPendingInteraction(String peerId, Object? frame) {
    if (frame is! Map) return;
    final data = Map<String, dynamic>.from(frame);
    switch (data['type']) {
      case 'agent_form_req':
        _log.info(
          'pending_interaction: re-dispatching form approvalId='
          '${data['approval_id']}',
          tag: 'PeerApproval',
        );
        _onFormReq(peerId, data);
        break;
      case 'agent_approval_req':
        _log.info(
          'pending_interaction: re-dispatching approval approvalId='
          '${data['approval_id']}',
          tag: 'PeerApproval',
        );
        _onApprovalReq(peerId, data);
        break;
      default:
        _log.warning(
          'pending_interaction: unsupported frame type=${data['type']}',
          tag: 'PeerApproval',
        );
    }
  }

  bool _pouchLoginReady(String peerId) {
    final session = PouchChannel.active?.session;
    if (session == null || session.hostPeerId != peerId) return false;
    return session.isLoggedIn(DateTime.now().millisecondsSinceEpoch);
  }

  /// 登录好主机后报上本机能力，要 Agent 名单，再补问一次没答的卡片。
  ///
  /// 主机建连时会自己补发一次，但那一刻 App 可能还没登录、没订阅控制流，
  /// 帧会被 `pouch_login_required` 挡掉或落到没人听的地方；登录完成后主动
  /// 问一次，时机才在 App 这边。
  void _greetHost(String peerId) {
    unawaited(DeviceHello.send(peerId).catchError((Object e) {
      _log.warning('device.hello failed: $e', tag: _tag);
    }));
    _requestAgentList(peerId);
    _requestPendingInteractions(peerId);
  }

  /// 通道刚装上时，只有已经连着的主机才拉名单。还没连上的等下一次 connected。
  void _greetHostIfConnected(String peerId) {
    final id = peerId.trim();
    if (id.isEmpty || !_peerIsConnected(id)) return;
    _greetHost(id);
  }

  bool _loginFrame(String type) {
    switch (type) {
      case 'pouch_login_resp':
      case 'pouch_list_resp':
      case 'pouch_create_resp':
      case 'pouch_password_status_resp':
      case 'pouch_password_set_resp':
      case 'pouch_login_required':
      case 'pouch_rename_resp':
        return true;
      default:
        return false;
    }
  }

  bool _peerIsConnected(String peerId) {
    final override = debugConnectedPeerIdsOverride;
    if (override != null) return override.contains(peerId);
    return PeerConnectionManager.instance.connectedPeerIds.contains(peerId);
  }

  /// [peerId] 当前是否已连接（单测中会走 [debugConnectedPeerIdsOverride]）。
  bool isPeerConnected(String peerId) => _peerIsConnected(peerId);

  /// 通知对端下发最新 `agent_list_resp`（后台异步落库，不挂等待定时器）。
  void requestAgentListRefresh(String peerId) {
    if (!_peerIsConnected(peerId)) return;
    _requestAgentList(peerId);
  }

  void _requestAgentList(String peerId) {
    final send =
        debugSendControlOverride ?? PeerConnectionManager.instance.sendControl;
    unawaited(send(peerId, {
      'type': 'agent_list_req',
    }));
  }

  /// 问主机还有哪些卡片没人答。主机把还悬空的帧原样回来，App 走
  /// `_onFormReq` 的同一条路渲染并落库；重复投递由确定性卡片行去重。
  void _requestPendingInteractions(String peerId) {
    final send =
        debugSendControlOverride ?? PeerConnectionManager.instance.sendControl;
    unawaited(send(peerId, {
      'type': 'agent_pending_interactions_req',
    }));
  }

  /// Re-fetch the peer's agent catalog and wait until it is written to SQLite.
  ///
  /// Used by agent detail "view workspace" so a stale in-memory [RemoteAgent]
  /// (opened from chat before the latest `agent_list_resp`) still picks up
  /// `workspace_uri`. Times out quietly if the peer never replies.
  Future<void> refreshAgentList(
    String peerId, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (!_peerIsConnected(peerId)) {
      return;
    }
    final completer = Completer<void>();
    _agentListWaiters.putIfAbsent(peerId, () => []).add(completer);
    _requestAgentList(peerId);
    try {
      await completer.future.timeout(timeout);
    } on TimeoutException {
      _agentListWaiters[peerId]?.remove(completer);
    }
  }

  void _completeAgentListWaiters(String peerId) {
    final waiters = _agentListWaiters.remove(peerId);
    if (waiters == null) return;
    for (final c in waiters) {
      if (!c.isCompleted) c.complete();
    }
  }

  String? _workspaceUriFromAgentListEntry(Map raw) {
    final a = raw['workspace_uri'];
    final b = raw['workspaceUri'];
    final s = a is String ? a : (b is String ? b : null);
    if (s == null || !isPouchUri(s)) return null;
    return canonicalizeStoreWorkspaceUri(s) ?? s;
  }

  Future<void> _onAgentList(String peerId, Map<String, dynamic> data) async {
    final list = (data['agents'] as List?) ?? const [];
    final now = DateTime.now().millisecondsSinceEpoch;
    final seenRemoteIds = <String>{};
    final syncedLocalIds = <String>[];
    final peerName = await _peerDisplayName(peerId);
    final hostRoster = await _syncPouchRoster(peerId, list);

    try {
      for (final raw in list) {
        if (raw is! Map) continue;
        final remoteId = raw['id'] as String?;
        if (remoteId == null) continue;
        seenRemoteIds.add(remoteId);
        _forgetRecentlyCreatedAgent(peerId, remoteId);

        final localId = _localIdForPeerAgent(
          peerId: peerId,
          remoteId: remoteId,
          hostRoster: hostRoster,
        );
        final existing = await _db.getRemoteAgentById(localId);
        final capabilities =
            (raw['capabilities'] as List?)?.cast<String>() ?? const [];
        final supportedModalities = (raw['supported_modalities'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            const <String>[];
        final engine = (raw['engine'] as String?)?.trim();
        final avatar = await _resolvePeerAvatar(raw, existing);
        final manageable = raw['manageable'] == true;
        final enabled = raw['enabled'] != false;
        final running = raw['running'] == true;
        final node = AgentNodeInfo.fromAgentListEntry(raw);
        final online = node.online && (!manageable || (enabled && running));
        final workspaceUri = _workspaceUriFromAgentListEntry(raw);
        final workspaceUris = raw['workspace_uris'] is List
            ? raw['workspace_uris']
            : (raw['workspaceUris'] is List ? raw['workspaceUris'] : null);
        final cwd = raw['cwd'] as String?;
        final additionalDirectories = raw['additional_directories'] is List
            ? raw['additional_directories']
            : (raw['additionalDirectories'] is List
                ? raw['additionalDirectories']
                : null);

        final metadata = <String, dynamic>{
          'source_peer_id': peerId,
          'source_peer_name': peerName,
          'remote_agent_id': remoteId,
          if (hostRoster != null)
            'roster_hub_fingerprint': hostRoster.fingerprint,
          ...node.toMetadata(),
          if (!PouchDutyState.isHost && remoteId == SheService.sheId)
            'is_she': true,
          // 宿主边界开关的最近一次广播，详情页据此默认只读/可编辑；
          // 打开编辑页时仍会用 agent_resume_get 权威刷新。
          if (raw['resume_editable'] is bool)
            'resume_editable': raw['resume_editable'],
          if (engine != null && engine.isNotEmpty) 'engine': engine,
          if (supportedModalities.isNotEmpty)
            'supported_modalities': supportedModalities,
          if (manageable) 'manageable': true,
          'enabled': enabled,
          'running': running,
          // 保留本地头像自定义标记，使其在每次同步后依然生效。
          if (existing?.metadata['avatar_overridden'] == true)
            'avatar_overridden': true,
          // 本机「是否在此 App 显示」由用户在设备详情里控制，同步时不得覆盖。
          if (existing?.metadata['hidden_on_this_app'] == true)
            'hidden_on_this_app': true,
          if (workspaceUri != null)
            'workspace_uri': workspaceUri
          else if (existing?.metadata['workspace_uri'] is String)
            'workspace_uri': existing!.metadata['workspace_uri'],
          if (workspaceUris is List)
            'workspace_uris': workspaceUris
          else if (manageable && workspaceUri != null)
            // Hub sent only primary — clear any stale multi-root list.
            'workspace_uris': [workspaceUri]
          else if (existing?.metadata['workspace_uris'] is List)
            'workspace_uris': existing!.metadata['workspace_uris'],
          if (cwd != null && cwd.isNotEmpty) 'cwd': cwd,
          if (additionalDirectories is List)
            'additional_directories': additionalDirectories
          else if (manageable)
            // Hub omitted the field → extras cleared.
            'additional_directories': const <String>[]
          else if (existing?.metadata['additional_directories'] is List)
            'additional_directories':
                existing!.metadata['additional_directories'],
        };
        if (remoteId == SheService.sheId) {
          applyHostSheModelMetadata(metadata, {
            'has_main_model': raw['has_main_model'] == true,
            'model': raw['model'],
            'base_url': raw['base_url'],
            'backend': raw['backend'],
          });
        }
        final agent = RemoteAgent(
          id: localId,
          name: raw['name'] as String? ?? 'Agent',
          avatar: avatar,
          bio: raw['bio'] as String?,
          token: '',
          endpoint: 'peer://$peerId/$remoteId',
          protocol: ProtocolType.peer,
          connectionType: ConnectionType.websocket,
          status: online ? AgentStatus.online : AgentStatus.offline,
          connectedAt: now,
          capabilities: capabilities,
          metadata: metadata,
          createdAt: existing?.createdAt ?? now,
          updatedAt: now,
        );

        if (existing == null) {
          await _db.createRemoteAgent(agent);
        } else {
          await _db.updateRemoteAgent(agent);
        }
        final syncClients = raw['sync_client_sessions'];
        if (syncClients is bool) {
          await rememberClientSessionSync(
            localAgentId: localId,
            remoteAgentId: remoteId,
            enabled: syncClients,
          );
        }
        syncedLocalIds.add(localId);
      }

      // 对端不再暴露的 agent → 删除。
      await _removeStalePeerAgents(peerId, keep: seenRemoteIds);

      SheAgentImpressionService.instance.scheduleRefreshAll(
        syncedLocalIds,
        announce: false,
      );

      _log.debug('Injected ${seenRemoteIds.length} peer agents from $peerId',
          tag: _tag);
      PeerConnectionManager.instance.notifyPeerListChanged();
      _completeAgentListWaiters(peerId);

      // Prefetch each agent's slash commands so the '/' palette works for
      // peer agents (which have no ACP connection to read them from).
      for (final remoteId in seenRemoteIds) {
        unawaited(fetchCommands(peerId: peerId, remoteAgentId: remoteId));
        // 惜宝的模型不在本机注册表里。名单一到就向主机要，聊天框不用再等一轮。
        if (remoteId == SheService.sheId) {
          unawaited(fetchModels(peerId: peerId, remoteAgentId: remoteId));
        }
      }
      unawaited(syncAllPeerAgentsReadState(peerId));
    } catch (e) {
      _log.warning('Failed to inject peer agents: $e', tag: _tag);
      _completeAgentListWaiters(peerId);
    }
  }

  /// 主机先把名单写进名册，本机行再用卡的 id。客户端返回 null。
  Future<({String fingerprint, List<AgentRosterCard> cards})?> _syncPouchRoster(
    String peerId,
    List<Object?> agents,
  ) async {
    try {
      final peer = await _storage.getPeerById(peerId);
      final fingerprint = peer?.fingerprint.trim() ?? '';
      if (fingerprint.isEmpty) return null;
      final cards = await PouchRosterSync.applyIfHost(
        root: await StoreService.instance.storeRoot(),
        hubFingerprint: fingerprint,
        agents: agents,
      );
      if (cards == null) return null;
      return (fingerprint: fingerprint, cards: cards);
    } catch (e) {
      _log.warning('名册没有写上: $e', tag: _tag);
      return null;
    }
  }

  String _localIdForPeerAgent({
    required String peerId,
    required String remoteId,
    required ({String fingerprint, List<AgentRosterCard> cards})? hostRoster,
  }) {
    if (hostRoster != null) {
      final cardId = PouchRosterSync.cardIdFor(
        hostRoster.cards,
        hostRoster.fingerprint,
        remoteId,
      );
      if (cardId != null && cardId.isNotEmpty) return cardId;
    }
    return peerAgentLocalId(peerId, remoteId);
  }

  /// 解析对端 agent 的头像值，落地为本地可展示的形式。
  ///
  /// - 本地已手动改头像（`avatar_overridden`）：始终以本地为准。
  /// - 对端附带了图片字节（`avatar_data`）：解码后写入本地存储，返回其绝对路径；
  ///   若该 peer agent 此前已有本地头像文件，则原地覆盖以保持路径稳定、避免堆积。
  /// - 无字节：直接用 `avatar` 字符串（emoji / asset / 网络 URL 可在本端解析）；
  ///   若是对端本机绝对路径、空值或通用占位 🤖，则按 `engine` 回退到引擎默认头像。
  Future<String> _resolvePeerAvatar(Map raw, RemoteAgent? existing) async {
    // 惜宝固定用本机灵宠图。对端若还在发旧爪印文件，不落盘、也不覆盖。
    if (SheService.isSheIdentity(raw['id'] as String?) ||
        SheService.isSheIdentity(existing?.id, existing?.metadata)) {
      return SheService.sheAvatar;
    }

    // 本地已自定义该 peer agent 头像 → 以本地为准，忽略对端分享的头像。
    final existingAvatar = existing?.avatar;
    if (existing?.metadata['avatar_overridden'] == true &&
        existingAvatar != null &&
        existingAvatar.isNotEmpty) {
      return existingAvatar;
    }

    final engine = (raw['engine'] as String?)?.trim();
    final engineDefault = defaultAvatarForEngine(engine);
    // 内置引擎直接用打包的 SVG，不再把 Hub 下发的同一份字节另存一份。
    if (engineDefault != kGenericDefaultAvatar) return engineDefault;

    final data = raw['avatar_data'] as String?;
    if (data != null && data.isNotEmpty) {
      try {
        final bytes = base64Decode(data);
        final ext = (raw['avatar_ext'] as String?)?.trim();
        // 复用已有本地文件（须真实存在，避免误用早期存下的对端绝对路径），原地
        // 覆盖以保持路径稳定、避免每次重连都堆积新文件。
        if (existingAvatar != null &&
            existingAvatar.startsWith('/') &&
            !existingAvatar.startsWith('http')) {
          final f = File(existingAvatar);
          if (await f.exists()) {
            await f.writeAsBytes(bytes, flush: true);
            return existingAvatar;
          }
        }
        final rel = await _fileStorage.saveImageBytes(
          bytes,
          (ext != null && ext.isNotEmpty) ? ext : 'png',
        );
        return await _fileStorage.getFullPath(rel);
      } catch (e) {
        _log.warning('Failed to persist peer avatar: $e', tag: _tag);
        // 落地失败则继续走下面的字符串回退。
      }
    }

    final avatar = raw['avatar'] as String? ?? '';
    // 对端的本机绝对路径在本端不存在 → 引擎默认头像。
    if (avatar.startsWith('/') && !avatar.startsWith('http')) {
      return engineDefault;
    }
    // 空值 / 通用占位 → 升级为引擎默认（兼容旧 Hub 仍发 🤖 的情况）。
    if (isGenericDefaultAvatar(avatar)) return engineDefault;
    return avatar;
  }

  Future<void> _markPeerAgentsOffline(String peerId) async {
    try {
      final agents = await _db.getAllRemoteAgents();
      for (final a in agents) {
        if (a.protocol == ProtocolType.peer && a.sourcePeerId == peerId) {
          await _db.updateRemoteAgentStatus(a.id, 'offline');
        }
      }
      PeerConnectionManager.instance.notifyPeerListChanged();
    } catch (e) {
      _log.warning('Failed to mark peer agents offline: $e', tag: _tag);
    }
  }

  Future<void> _removeStalePeerAgents(String peerId,
      {required Set<String> keep}) async {
    final agents = await _db.getAllRemoteAgents();
    final retain = await _rosterCardIds();
    for (final a in agents) {
      if (a.protocol != ProtocolType.peer || a.sourcePeerId != peerId) continue;
      if (keep.contains(a.remoteAgentId)) continue;
      if (_isRecentlyCreatedAgent(peerId, a.remoteAgentId)) continue;
      if (retain.contains(a.id)) {
        await _db.updateRemoteAgentStatus(a.id, 'offline');
        continue;
      }
      await _db.deleteRemoteAgent(a.id);
      unawaited(SheAgentImpressionService.instance.removeImpression(a.id));
    }
  }

  Future<Set<String>> _rosterCardIds() async {
    try {
      final root = await StoreService.instance.storeRoot();
      final role = await PouchRoleStore(root).load();
      if (!role.isHost) return const {};
      final cards = await AgentRosterStore(root).load();
      return {
        for (final card in cards)
          if (!card.boundToPouch) card.id,
      };
    } catch (_) {
      return const {};
    }
  }

  Future<String> _peerDisplayName(String peerId) async {
    try {
      final peers = await PeerConnectionManager.instance.getAllPeers();
      for (final p in peers) {
        if (p.id == peerId) return p.deviceName;
      }
    } catch (_) {}
    return '配对设备';
  }

  /// 删除已不再配对的设备遗留的 peer agent。
  Future<void> _reconcileDeletions() async {
    try {
      final pairedIds = (await PeerConnectionManager.instance.getAllPeers())
          .map((p) => p.id)
          .toSet();
      final agents = await _db.getAllRemoteAgents();
      final retain = await _rosterCardIds();
      var changed = false;
      for (final a in agents) {
        if (a.protocol != ProtocolType.peer) continue;
        if (a.sourcePeerId != null && pairedIds.contains(a.sourcePeerId)) {
          continue;
        }
        if (retain.contains(a.id)) {
          await _db.updateRemoteAgentStatus(a.id, 'offline');
          changed = true;
          continue;
        }
        await _db.deleteRemoteAgent(a.id);
        unawaited(SheAgentImpressionService.instance.removeImpression(a.id));
        changed = true;
      }
      if (changed) PeerConnectionManager.instance.notifyPeerListChanged();
    } catch (e) {
      _log.warning('reconcileDeletions failed: $e', tag: _tag);
    }
  }
}

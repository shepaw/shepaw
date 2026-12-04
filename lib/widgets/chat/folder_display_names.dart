import '../../l10n/app_localizations.dart';
import '../../models/channel.dart';
import '../../models/remote_agent.dart';
import '../../peer/models/folded_sessions.dart';
import '../../services/local_database_service.dart';
import '../../services/she_service.dart';

/// 名称兜底解析要查的本机数据。抽成接口是为了让 widget 测试不必真的开 sqflite。
abstract class FolderNameLookup {
  Future<List<RemoteAgent>> loadAgents();

  /// 与 [groupId] 相关的本机 Channel（群根 / 子会话）。
  Future<List<Channel>> loadChannels(String groupId);
}

class LocalFolderNameLookup implements FolderNameLookup {
  LocalFolderNameLookup({LocalDatabaseService? database})
      : _database = database ?? LocalDatabaseService();

  final LocalDatabaseService _database;

  @override
  Future<List<RemoteAgent>> loadAgents() => _database.getAllRemoteAgents();

  @override
  Future<List<Channel>> loadChannels(String groupId) async {
    final direct = await _database.getChannelById(groupId);
    final sessions = await _database.getGroupSessions(groupId);
    return [if (direct != null) direct, ...sessions];
  }
}

/// 来源会话行上的「发起方 Agent / 群」展示名解析。
///
/// 优先级严格按设计稿走，保证**旧主机或离线时也绝不把机器 ID 裸露给用户**：
/// - delegated：内置惜宝 → 本地化名；主机下发的 `from_agent_name` → 直接用；
///   本机 Agent 表（id / remote_agent_id）→ resolveDisplayName；短且不像 id 的
///   原始值 → 直接显示；其余 → 「其他 Agent」。
/// - group：主机下发的 `group_name` → 直接用；本机 Channel 表 → channel.name；
///   其余 → 「群聊」。
///
/// 查库结果按 id 缓存，整个列表只查一次 Agent 表；每个未知群只查一次 Channel。
class FolderDisplayNames {
  FolderDisplayNames({FolderNameLookup? lookup})
      : _lookup = lookup ?? LocalFolderNameLookup();

  final FolderNameLookup _lookup;
  final Map<String, String> _agents = {};
  final Map<String, String> _groups = {};
  bool _agentsLoaded = false;

  /// 在一页明细装载完成后调用：只补齐这一页仍需要兜底的那些 id。
  ///
  /// [resolveAgents] / [resolveGroups] 由调用方按来源组开关：IDE / 终端 /
  /// 工作流的 Pill 根本不读群名，别为它们白跑一遍 Channel 查询。
  /// 查询全部并行，且调用方不必等它完成才渲染首屏。
  Future<void> prepare(
    List<FoldedSession> sessions, {
    bool resolveAgents = true,
    bool resolveGroups = true,
  }) async {
    final needsAgents = resolveAgents &&
        !_agentsLoaded &&
        sessions.any((s) => s.fromAgent.isNotEmpty && s.fromAgentName.isEmpty);
    final groupIds = <String>{};
    if (resolveGroups) {
      for (final session in sessions) {
        if (session.groupId.isNotEmpty && session.groupName.isEmpty) {
          groupIds.add(session.groupId);
        }
      }
    }
    final pending = <Future<void>>[];
    if (needsAgents) pending.add(_loadAgents());
    for (final groupId in groupIds) {
      if (!_groups.containsKey(groupId)) pending.add(_loadGroup(groupId));
    }
    await Future.wait(pending);
  }

  Future<void> _loadAgents() async {
    try {
      final agents = await _lookup.loadAgents();
      // 首次启动 / 切账号时 Agent 表可能还没同步完：空名单不算「解析成功」，
      // 否则这个组件的整个生命周期都不会再重试名字解析。
      if (agents.isEmpty) return;
      _agentsLoaded = true;
      for (final agent in agents) {
        _agents[agent.id] = agent.name;
        final remoteId = agent.remoteAgentId;
        if (remoteId != null && remoteId.isNotEmpty) {
          _agents[remoteId] = agent.name;
        }
      }
    } catch (_) {
      // 数据库不可用时不阻塞列表：行上先走通用兜底文案，下页再试。
    }
  }

  Future<void> _loadGroup(String groupId) async {
    var name = '';
    try {
      final channels = await _lookup.loadChannels(groupId);
      for (final channel in channels) {
        final candidate = channel.name.trim();
        if (candidate.isNotEmpty && candidate != groupId) {
          name = candidate;
          break;
        }
      }
    } catch (_) {
      // 瞬时 DB 失败不当成「查过且没名字」：不写缓存，下一页再试。
      return;
    }
    // 只有真的走完查询才落缓存；空结果表示本机确实没有这个群，不用反复查。
    _groups[groupId] = name;
  }

  String agentLabel(FoldedSession session, AppLocalizations l10n) {
    final fromAgent = session.fromAgent.trim();
    final fromName = session.fromAgentName.trim();
    // ① 内置惜宝：主机不下发中文名，交由 App 按当前语言本地化。
    if (fromAgent == SheService.sheId &&
        (fromName.isEmpty || fromName == SheService.sheName)) {
      return l10n.she_name;
    }
    // ② 新版主机解析好的名字。
    if (fromName.isNotEmpty) return fromName;
    if (fromAgent.isNotEmpty) {
      // ③ 本机 Agent 表缓存。
      final cached = _agents[fromAgent];
      if (cached != null && cached.isNotEmpty) {
        return SheService.resolveDisplayName(cached, l10n.she_name);
      }
      // ④ 短且不像机器 id 的原始值才允许直接显示。
      if (!_looksLikeMachineId(fromAgent)) return fromAgent;
    }
    return l10n.folder_unknownAgent;
  }

  String groupLabel(FoldedSession session, AppLocalizations l10n) {
    final groupName = session.groupName.trim();
    if (groupName.isNotEmpty) return groupName;
    final groupId = session.groupId.trim();
    if (groupId.isNotEmpty) {
      final cached = _groups[groupId];
      if (cached != null && cached.isNotEmpty && cached != groupId) {
        return cached;
      }
    }
    return l10n.folder_group;
  }

  /// 机器 ID 的判据：宁可多兜底，也不要把 `a1` / `ra-remote-2` /
  /// `claude-main` 这类 slug 原样摆到列表上。只有看起来像人类写的名字
  /// （含空格、中文、大写字母等）才允许在没有解析结果时直接显示。
  static bool _looksLikeMachineId(String value) {
    if (value.length > 24) return true;
    if (value.startsWith('agent-') ||
        value.startsWith('she-') ||
        value.startsWith('worker-') ||
        value.startsWith('host-') ||
        value.startsWith('ra-')) {
      return true;
    }
    if (RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-').hasMatch(value)) {
      return true;
    }
    if (RegExp(r'^[0-9a-fA-F]{16,}$').hasMatch(value)) return true;
    if (value.contains(':') || value.contains('/')) return true;
    // 全小写字母/数字/下划线/连字符 = 主机侧生成 id 的典型形状。
    return RegExp(r'^[a-z0-9_-]+$').hasMatch(value);
  }
}

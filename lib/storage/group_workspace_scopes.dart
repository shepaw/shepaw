import 'pouch_scope.dart';

/// 群工作区内容在 Pouch v4 袋子里的落点（ADR-3 拍平至 `group:<gid>`）。
///
/// - `workspaces/<gid>/shared/<rel>` → `(group:<gid>, 'shared/<rel>')`
/// - `workspaces/<gid>/members/<aid>/<rel>` → `(group:<gid>, 'members/<aid>/<rel>')`
class GroupWorkspaceScopes {
  GroupWorkspaceScopes._();

  /// `workspaces/<gid>/<tail>` → 袋子里的 scope + 路径；不在映射内返回 null。
  static ({PouchScope scope, String path})? map(String workspacePath) {
    final parts = workspacePath
        .split('/')
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
    if (parts.length < 3) return null;
    final groupId = parts[0];
    if (!isValidPouchScopeId(groupId)) return null;
    if (parts[1] == 'shared') {
      final rel = parts.sublist(2).join('/');
      if (rel.isEmpty) return null;
      return (scope: PouchScope.group(groupId), path: 'shared/$rel');
    }
    if (parts[1] == 'members' && parts.length >= 4) {
      final agentId = parts[2];
      if (!isValidPouchScopeId(agentId)) return null;
      final rel = parts.sublist(3).join('/');
      if (rel.isEmpty) return null;
      return (scope: PouchScope.group(groupId), path: 'members/$agentId/$rel');
    }
    return null;
  }

  /// 群共享面所在的 scope（`group:<gid>`）；群 id 不合法时返回 null。
  static PouchScope? sharedScope(String groupId) {
    if (!isValidPouchScopeId(groupId)) return null;
    return PouchScope.group(groupId);
  }
}

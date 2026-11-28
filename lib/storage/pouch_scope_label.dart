// scope id → 用户可读的标题（群名、群会话标题、助手名）。

import 'pouch_scope.dart';
import 'storage_folder_label.dart';

/// 一个 scope 在列表/标题栏里展示的文字。
class PouchScopeLabel {
  const PouchScopeLabel({required this.title, this.subtitle});

  /// 主标题；已解析时为群名 / 会话标题 / 助手名。
  final String title;

  /// 副标题，说明 scope 类型或父级（如「群」「项目群」）。
  final String? subtitle;
}

/// 解析 scope 的可读名称；本地没有对应记录时返回 null，由 UI 回落到种类名。
Future<PouchScopeLabel?> resolvePouchScopeLabel(PouchScope scope) async {
  Future<String?> nameOf(PouchScope? target) async {
    if (target == null || target.ownerId.isEmpty) return null;
    final label = await resolveStorageNameLabel(target.ownerId);
    if (!label.resolved) return null;
    final title = label.label.trim();
    return title.isEmpty ? null : title;
  }

  if (scope.isSession) {
    final session = await nameOf(scope);
    final parent = await nameOf(scope.parent);
    if (session == null && parent == null) return null;
    return PouchScopeLabel(
      title: session ?? '会话',
      subtitle: parent ?? (scope.isAgent ? '助手' : '群'),
    );
  }

  if (scope.isGroup && !scope.isSubScope) {
    final name = await nameOf(scope);
    if (name == null) return null;
    return PouchScopeLabel(title: name, subtitle: '群');
  }

  if (scope.isAgent && !scope.isSubScope) {
    final agent = await nameOf(scope);
    if (agent == null) return null;
    return PouchScopeLabel(title: agent, subtitle: '助手');
  }

  if (scope.isSubScope) {
    final parent = await nameOf(scope.parent);
    if (parent == null) return null;
    return PouchScopeLabel(title: scope.domain, subtitle: parent);
  }

  return null;
}

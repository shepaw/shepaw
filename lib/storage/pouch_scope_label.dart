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

  switch (scope.kind) {
    case PouchScopeKind.group:
    case PouchScopeKind.shared:
      final name = await nameOf(scope);
      if (name == null) return null;
      return PouchScopeLabel(title: name, subtitle: scope.kind.label);

    case PouchScopeKind.member:
      final member = await nameOf(scope);
      final group = await nameOf(scope.parent);
      if (member == null && group == null) return null;
      return PouchScopeLabel(
        title: member ?? scope.kind.label,
        subtitle: group ?? scope.kind.label,
      );

    case PouchScopeKind.session:
      final session = await nameOf(scope);
      final parent = await nameOf(scope.parent);
      if (session == null && parent == null) return null;
      return PouchScopeLabel(
        title: session ?? scope.kind.label,
        subtitle: parent ?? scope.kind.label,
      );

    case PouchScopeKind.task:
      // 任务标题没有统一入口；至少用父会话名当副标题，别只摆 id。
      final parent = await nameOf(scope.parent);
      if (parent == null) return null;
      return PouchScopeLabel(title: scope.kind.label, subtitle: parent);

    case PouchScopeKind.agent:
      final agent = await nameOf(scope);
      if (agent == null) return null;
      return PouchScopeLabel(title: agent, subtitle: scope.kind.label);

    default:
      // 固定分区、技能、玉简、工作流等暂不在这里解析。
      return null;
  }
}

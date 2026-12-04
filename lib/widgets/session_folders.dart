import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../peer/models/folded_sessions.dart';
import '../theme/app_theme.dart';

/// 折叠组的完整标签：搜索结果、历史页等仍用这个长名字。
String sessionFolderLabel(AppLocalizations l10n, SessionFolderKind kind) =>
    switch (kind) {
      SessionFolderKind.group => l10n.folder_group,
      SessionFolderKind.delegated => l10n.folder_delegated,
      SessionFolderKind.flow => l10n.folder_flow,
      SessionFolderKind.ide => l10n.folder_ide,
      SessionFolderKind.terminal => l10n.folder_terminal,
    };

/// 横向来源胶囊栏用的精炼标签：一行放得下 5 个分类。
String sessionFolderChipLabel(AppLocalizations l10n, SessionFolderKind kind) =>
    switch (kind) {
      SessionFolderKind.group => l10n.folder_chipGroup,
      SessionFolderKind.delegated => l10n.folder_chipDelegated,
      SessionFolderKind.flow => l10n.folder_chipFlow,
      SessionFolderKind.ide => l10n.folder_chipIde,
      SessionFolderKind.terminal => l10n.folder_chipTerminal,
    };

IconData sessionFolderIcon(SessionFolderKind kind) => switch (kind) {
      SessionFolderKind.group => Icons.groups_outlined,
      SessionFolderKind.delegated => Icons.call_made,
      SessionFolderKind.flow => Icons.account_tree_outlined,
      SessionFolderKind.ide => Icons.laptop_mac,
      SessionFolderKind.terminal => Icons.terminal,
    };

/// 胶囊栏的固定顺序：群聊 / Agent 发起 / 工作流 / IDE / 终端。
/// 主机摘要本身按 `FolderKind::ALL` 排，但缓存 / 旧主机不保证顺序，这里统一。
int sessionFolderChipOrder(SessionFolderKind kind) => switch (kind) {
      SessionFolderKind.group => 0,
      SessionFolderKind.delegated => 1,
      SessionFolderKind.flow => 2,
      SessionFolderKind.ide => 3,
      SessionFolderKind.terminal => 4,
    };

/// 来源会话行的最新消息时间，规则和私聊行一致：
/// 当天 `HH:mm`、当年非当天 `M/d`、跨年 `yy/M/d`；时间戳为 0 时返回空串。
///
/// [now] 只用于测试注入，生产代码不传。
String sessionFolderShortTime(int timestampMs, {DateTime? now}) {
  if (timestampMs <= 0) return '';
  final at = DateTime.fromMillisecondsSinceEpoch(timestampMs);
  final today = now ?? DateTime.now();
  String two(int value) => value.toString().padLeft(2, '0');
  if (at.year == today.year && at.month == today.month && at.day == today.day) {
    return '${two(at.hour)}:${two(at.minute)}';
  }
  if (at.year == today.year) return '${at.month}/${at.day}';
  return '${two(at.year % 100)}/${at.month}/${at.day}';
}

/// 单行横向来源筛选栏，替代原来的 5 行垂直折叠手风琴。
///
/// 「私聊」恒在首位（`selected == null`），其余胶囊按 [sessionFolderChipOrder]
/// 固定顺序排，只有 [folders] 非空时调用方才渲染本组件。选中非私聊来源后，
/// 列表主体直接换成该来源的独立滚动列表，不再把会话行铺在私聊列表里。
class SessionFolderChipBar extends StatelessWidget {
  const SessionFolderChipBar({
    super.key,
    required this.folders,
    required this.selected,
    required this.onSelected,
    this.hasUnreadPrivate = false,
  });

  final List<SessionFolderSummary> folders;
  final SessionFolderKind? selected;
  final ValueChanged<SessionFolderKind?> onSelected;

  /// 除当前会话外存在未读私聊时，「私聊」胶囊旁点一个橙色小点。
  final bool hasUnreadPrivate;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    const primary = AppColors.primary;
    final ordered = [...folders]..sort((left, right) =>
        sessionFolderChipOrder(left.kind)
            .compareTo(sessionFolderChipOrder(right.kind)));
    return SizedBox(
      height: 38,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            _FolderChip(
              label: l10n.folder_chipPrivate,
              count: null,
              selected: selected == null,
              unreadDot: hasUnreadPrivate,
              selectedBackground:
                  primary.withValues(alpha: isDark ? 0.22 : 0.14),
              selectedForeground: primary,
              selectedBorder: primary.withValues(alpha: 0.35),
              idleBackground: theme.colorScheme.surfaceContainerHighest,
              idleForeground: theme.colorScheme.onSurfaceVariant,
              onTap: () => onSelected(null),
            ),
            for (final folder in ordered) ...[
              const SizedBox(width: 8),
              _FolderChip(
                label: sessionFolderChipLabel(l10n, folder.kind),
                count: folder.count,
                selected: selected == folder.kind,
                selectedBackground:
                    primary.withValues(alpha: isDark ? 0.22 : 0.14),
                selectedForeground: primary,
                selectedBorder: primary.withValues(alpha: 0.35),
                idleBackground: theme.colorScheme.surfaceContainerHighest,
                idleForeground: theme.colorScheme.onSurfaceVariant,
                onTap: () => onSelected(folder.kind),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FolderChip extends StatelessWidget {
  const _FolderChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    required this.selectedBackground,
    required this.selectedForeground,
    required this.selectedBorder,
    required this.idleBackground,
    required this.idleForeground,
    this.unreadDot = false,
  });

  final String label;
  final int? count;
  final bool selected;
  final bool unreadDot;
  final VoidCallback onTap;
  final Color selectedBackground;
  final Color selectedForeground;
  final Color selectedBorder;
  final Color idleBackground;
  final Color idleForeground;

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? selectedForeground : idleForeground;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? selectedBackground : idleBackground,
          border: selected ? Border.all(color: selectedBorder) : null,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: foreground,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 5),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: foreground.withValues(alpha: 0.72),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
            if (unreadDot) ...[
              const SizedBox(width: 5),
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  color: Colors.orange,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../peer/models/flow_models.dart';
import '../../utils/layout_utils.dart';

/// 流程库的一行（工作台列表）。
///
/// 改版前每行都挂一个常驻的「开始运行」按钮，误触就真的调 agent。现在：
/// - 点行进这个流程的执行历史；编辑从菜单或历史页的图标进；
/// - 第一行名称 + 状态点，第二行说明 / 版本 + 草稿标记；
/// - 「开始运行 / 执行历史 / 编辑 / 复制 / 历史版本 / 归档 / 删除」收进 `⋯`。
///   桌面默认不显示这三个点，悬停这一行才出现；手机没有这三个点，长按出行菜单。
///
/// 状态来自 `flow_list_resp` 的可选字段：旧主机不返回时 [FlowSummary.status]
/// 是 [FlowSummaryStatus.none]，这一行就退化成「名称 + 版本」，功能不变。
class FlowSummaryTile extends StatefulWidget {
  const FlowSummaryTile({
    super.key,
    required this.flow,
    required this.selected,
    required this.hasDraft,
    required this.onTap,
    required this.onStart,
    required this.onExecutions,
    required this.onEdit,
    required this.onDuplicate,
    required this.onDelete,
    required this.onHistory,
    required this.onArchive,
    this.needsApproval = false,
    this.onApproval,
  });

  final FlowSummary flow;
  final bool selected;
  final bool hasDraft;

  /// 主机明确说「最近一次运行里有人在等你审批」。比状态串更可靠，也兼容
  /// 老主机（永远 false）。
  final bool needsApproval;

  /// 手机只读，橙色徽标直接带去那次运行里等回答的节点。
  final VoidCallback? onApproval;

  final VoidCallback onTap;
  final VoidCallback onStart;
  final VoidCallback onExecutions;
  final VoidCallback onEdit;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;
  final VoidCallback onHistory;
  final VoidCallback onArchive;

  /// 作者角标：内置 / 我建的 / 某个 Agent 建的。旧主机没有 author 时不显示。
  String? _authorLabel(AppLocalizations l10n) {
    return switch (flow.authorKind) {
      'builtin' => l10n.flow_authorBuiltin,
      'user' => l10n.flow_authorMe,
      'agent' => l10n.flow_authorAgent(
          (flow.authorName ?? '').trim().isEmpty ? 'Agent' : flow.authorName!,
        ),
      _ => null,
    };
  }

  @override
  State<FlowSummaryTile> createState() => _FlowSummaryTileState();
}

class _FlowSummaryTileState extends State<FlowSummaryTile> {
  bool _hovering = false;
  bool _menuOpen = false;

  bool get _desktop => LayoutUtils.isDesktopLayout(context);

  /// 菜单打开时鼠标会离开这一行，三个点要留着，否则按钮被拆掉，菜单跟着关。
  bool get _showMore => _desktop && (_hovering || _menuOpen);

  void _handle(_RowAction action) {
    switch (action) {
      case _RowAction.start:
        widget.onStart();
      case _RowAction.executions:
        widget.onExecutions();
      case _RowAction.edit:
        widget.onEdit();
      case _RowAction.duplicate:
        widget.onDuplicate();
      case _RowAction.delete:
        widget.onDelete();
      case _RowAction.history:
        widget.onHistory();
      case _RowAction.archive:
        widget.onArchive();
    }
  }

  List<PopupMenuEntry<_RowAction>> _items(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final name = widget.flow.name;
    return [
      PopupMenuItem<_RowAction>(
        key: ValueKey('flow-start-$name'),
        value: _RowAction.start,
        child: Text(l10n.flow_listStart),
      ),
      PopupMenuItem<_RowAction>(
        key: ValueKey('flow-executions-$name'),
        value: _RowAction.executions,
        child: Text(l10n.flow_listExecutions),
      ),
      PopupMenuItem<_RowAction>(
        key: ValueKey('flow-edit-$name'),
        value: _RowAction.edit,
        child: Text(l10n.common_edit),
      ),
      PopupMenuItem<_RowAction>(
        key: ValueKey('flow-copy-$name'),
        value: _RowAction.duplicate,
        child: Text(l10n.flow_listCopy),
      ),
      PopupMenuItem<_RowAction>(
        key: ValueKey('flow-history-$name'),
        value: _RowAction.history,
        child: Text(l10n.flow_listHistory),
      ),
      PopupMenuItem<_RowAction>(
        key: ValueKey('flow-archive-$name'),
        value: _RowAction.archive,
        child: Text(
          widget.flow.archived ? l10n.flow_unarchive : l10n.flow_archive,
        ),
      ),
      PopupMenuItem<_RowAction>(
        key: ValueKey('flow-delete-$name'),
        value: _RowAction.delete,
        child: Text(
          l10n.flow_listDelete,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
    ];
  }

  Future<void> _showMenuAtRow() async {
    final overlayBox =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final box = context.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(
      Offset(box.size.width - 12, box.size.height / 2),
      ancestor: overlayBox,
    );
    final action = await showMenu<_RowAction>(
      context: context,
      position: RelativeRect.fromLTRB(
        origin.dx,
        origin.dy,
        overlayBox.size.width - origin.dx,
        overlayBox.size.height - origin.dy,
      ),
      items: _items(context),
    );
    if (!mounted || action == null) return;
    _handle(action);
  }

  @override
  Widget build(BuildContext context) {
    final flow = widget.flow;
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final status = widget.needsApproval
        ? FlowSummaryStatus.needsApproval
        : flow.status;
    final (color, label) = switch (status) {
      FlowSummaryStatus.running => (
          scheme.primary,
          l10n.flow_listStatusRunning
        ),
      FlowSummaryStatus.failed => (
          scheme.error,
          l10n.flow_listStatusFailed
        ),
      FlowSummaryStatus.needsApproval => (
          Colors.orange,
          l10n.flow_listStatusNeedsApproval
        ),
      FlowSummaryStatus.none => (Colors.transparent, ''),
    };
    final description = flow.description?.trim() ?? '';
    final author = widget._authorLabel(l10n);
    final tile = ListTile(
      key: ValueKey('flow-row-${flow.name}'),
      selected: widget.selected,
      leading: Icon(
        Icons.account_tree_outlined,
        color: widget.selected ? scheme.primary : null,
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(flow.name, overflow: TextOverflow.ellipsis),
          ),
          if (status != FlowSummaryStatus.none) ...[
            Tooltip(
              message: label,
              child: Container(
                key: ValueKey('flow-status-${flow.name}'),
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: 6),
          ],
          if (flow.archived)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Tooltip(
                message: l10n.flow_archived,
                child: Icon(
                  Icons.archive_outlined,
                  key: ValueKey('flow-archived-${flow.name}'),
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
      subtitle: Row(
        children: [
          Expanded(
            child: Text(
              description.isNotEmpty
                  ? description
                  : l10n.flow_revisionLabel(flow.latest),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (status == FlowSummaryStatus.needsApproval)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: widget.onApproval == null
                  ? Text(
                      label,
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: Colors.orange),
                    )
                  : InkWell(
                      key: ValueKey('flow-approval-${flow.name}'),
                      onTap: widget.onApproval,
                      child: Text(
                        label,
                        style: theme.textTheme.labelSmall?.copyWith(
                            color: Colors.orange,
                            decoration: TextDecoration.underline),
                      ),
                    ),
            ),
          if (widget.hasDraft)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Text(
                l10n.flow_listDraft,
                key: ValueKey('flow-draft-${flow.name}'),
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          if (author != null)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Text(
                author,
                key: ValueKey('flow-author-${flow.name}'),
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
      trailing: _showMore
          ? PopupMenuButton<_RowAction>(
              key: ValueKey('flow-more-${flow.name}'),
              tooltip: l10n.flow_toolbarMore,
              icon: const Icon(Icons.more_horiz),
              onOpened: () => setState(() => _menuOpen = true),
              onCanceled: () {
                if (mounted) setState(() => _menuOpen = false);
              },
              onSelected: (action) {
                if (mounted) setState(() => _menuOpen = false);
                _handle(action);
              },
              itemBuilder: _items,
            )
          : null,
      onTap: widget.onTap,
      onLongPress: _desktop ? null : () => unawaited(_showMenuAtRow()),
    );
    if (!_desktop) return tile;
    return MouseRegion(
      onEnter: (_) {
        if (!_hovering) setState(() => _hovering = true);
      },
      onExit: (_) {
        if (_hovering) setState(() => _hovering = false);
      },
      child: tile,
    );
  }
}

enum _RowAction { start, executions, edit, duplicate, history, archive, delete }

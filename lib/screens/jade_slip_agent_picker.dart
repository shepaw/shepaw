import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/remote_agent.dart';
import '../services/she_service.dart';
import '../widgets/agent_list_avatar.dart';

/// 玉简指派 / 执行 Agent 的选择结果。
class JadeSlipAgentPick {
  const JadeSlipAgentPick({
    required this.id,
    required this.name,
    required this.avatar,
  });

  final String id;
  final String name;
  final String avatar;
}

/// 选择 Agent 的下拉菜单：从头像旁展开，只显示名字。
///
/// 玉简里三处选人（指派 pill、点「交给 Agent」、派发兜底）共用这一个入口，
/// 避免各写一遍弹层、样式与顺序还不一致。调用方的 [context] 尽量传按钮
/// 自己的，菜单会贴在那个控件下面；传了整页 context 时贴在区域右上角。
Future<JadeSlipAgentPick?> showJadeSlipAgentPicker(
  BuildContext context, {
  required List<RemoteAgent> agents,
  String? currentAgentId,
  String? title,
  bool includePublic = false,
}) {
  final l10n = AppLocalizations.of(context);
  final header = title?.trim() ?? '';
  return showMenu<JadeSlipAgentPick>(
    context: context,
    position: _dropdownPosition(context),
    constraints: const BoxConstraints(
      minWidth: 220,
      maxWidth: 280,
      maxHeight: 320,
    ),
    items: [
      if (header.isNotEmpty)
        PopupMenuItem<JadeSlipAgentPick>(
          enabled: false,
          height: 32,
          child: Text(
            header,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ),
      if (includePublic)
        PopupMenuItem(
          value: const JadeSlipAgentPick(id: '', name: '', avatar: ''),
          child: _DropdownAgentLabel(
            name: l10n.instructionSet_public,
            icon: Icons.public,
            selected: (currentAgentId ?? '').trim().isEmpty,
          ),
        ),
      PopupMenuItem(
        value: JadeSlipAgentPick(
          id: SheService.sheId,
          name: l10n.she_name,
          avatar: SheService.sheAvatar,
        ),
        child: _DropdownAgentLabel(
          avatar: SheService.sheAvatar,
          name: l10n.she_name,
          selected: currentAgentId == SheService.sheId,
        ),
      ),
      for (final agent in agents)
        if (agent.id != SheService.sheId)
          PopupMenuItem(
            value: JadeSlipAgentPick(
              id: agent.id,
              name: agent.name,
              avatar: agent.avatar,
            ),
            child: _DropdownAgentLabel(
              avatar: agent.avatar,
              name: agent.name,
              selected: currentAgentId == agent.id,
            ),
          ),
    ],
  );
}

/// 小控件贴在它下面；整页 context 则贴在区域右上角，避免菜单铺满屏幕。
RelativeRect _dropdownPosition(BuildContext context) {
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) {
    return RelativeRect.fromLTRB(16, 48, overlay.size.width - 280, 0);
  }
  final origin = box.localToGlobal(Offset.zero, ancestor: overlay);
  final size = box.size;
  final compact = size.width <= 360 && size.height <= 72;
  const menuWidth = 260.0;
  final rect = compact
      ? origin & size
      : Rect.fromLTWH(
          (origin.dx + size.width - menuWidth)
              .clamp(8.0, overlay.size.width - menuWidth),
          origin.dy + 8,
          menuWidth.clamp(0, size.width),
          36,
        );
  return RelativeRect.fromRect(rect, Offset.zero & overlay.size);
}

class _DropdownAgentLabel extends StatelessWidget {
  const _DropdownAgentLabel({
    required this.name,
    required this.selected,
    this.avatar,
    this.icon,
  });

  final String name;
  final bool selected;
  final String? avatar;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        if (icon != null)
          Icon(icon, size: 18, color: scheme.onSurfaceVariant)
        else
          AgentListAvatar(avatar: avatar ?? '', name: name, size: 22),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
        if (selected)
          Icon(Icons.check, size: 16, color: scheme.primary),
      ],
    );
  }
}

/// 选 Agent 的名单。流程右侧栏还在用这份可搜索列表。
class JadeSlipAgentList extends StatefulWidget {
  const JadeSlipAgentList({
    super.key,
    required this.agents,
    required this.onPick,
    this.currentAgentId,
    this.includePublic = false,
  });

  final List<RemoteAgent> agents;
  final String? currentAgentId;
  final bool includePublic;
  final ValueChanged<JadeSlipAgentPick> onPick;

  @override
  State<JadeSlipAgentList> createState() => _JadeSlipAgentListState();
}

class _JadeSlipAgentListState extends State<JadeSlipAgentList> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final q = _query.text.trim().toLowerCase();
    final agents = widget.agents.where((a) {
      if (q.isEmpty) return true;
      return a.name.toLowerCase().contains(q);
    }).toList();
    final sheMatches = q.isEmpty || l10n.she_name.toLowerCase().contains(q);
    final publicMatches = widget.includePublic &&
        (q.isEmpty ||
            l10n.instructionSet_public.toLowerCase().contains(q) ||
            l10n.instructionSet_publicShort.toLowerCase().contains(q));
    return Column(
      children: [
        TextField(
          controller: _query,
          autofocus: true,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: l10n.jadeSlip_searchAgent,
            prefixIcon:
                Icon(Icons.search, size: 18, color: scheme.onSurfaceVariant),
            isDense: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: agents.isEmpty && !sheMatches && !publicMatches
              ? Center(child: Text(l10n.jadeSlip_noAgentMatch(_query.text)))
              : ListView(
                  children: [
                    if (publicMatches)
                      _AgentOptionRow(
                        avatar: '',
                        name: l10n.instructionSet_public,
                        icon: Icons.public,
                        selected: (widget.currentAgentId ?? '').trim().isEmpty,
                        onTap: () => widget.onPick(const JadeSlipAgentPick(
                          id: '',
                          name: '',
                          avatar: '',
                        )),
                      ),
                    if (sheMatches)
                      _AgentOptionRow(
                        avatar: SheService.sheAvatar,
                        name: l10n.she_name,
                        selected: widget.currentAgentId == SheService.sheId,
                        onTap: () => widget.onPick(JadeSlipAgentPick(
                          id: SheService.sheId,
                          name: l10n.she_name,
                          avatar: SheService.sheAvatar,
                        )),
                      ),
                    for (final agent in agents)
                      if (agent.id != SheService.sheId)
                        _AgentOptionRow(
                          avatar: agent.avatar,
                          name: agent.name,
                          selected: widget.currentAgentId == agent.id,
                          onTap: () => widget.onPick(JadeSlipAgentPick(
                            id: agent.id,
                            name: agent.name,
                            avatar: agent.avatar,
                          )),
                        ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _AgentOptionRow extends StatelessWidget {
  const _AgentOptionRow({
    required this.avatar,
    required this.name,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String avatar;
  final String name;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: 0.08)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              if (icon != null)
                SizedBox(
                  width: 36,
                  height: 36,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 20, color: scheme.onSurfaceVariant),
                  ),
                )
              else
                AgentListAvatar(avatar: avatar, name: name, size: 36),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

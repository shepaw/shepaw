import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/remote_agent.dart';
import '../peer/widgets/peer_source_badge.dart';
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

/// 选择 Agent 的弹层：头像 + 设备标签 + 搜索过滤。
///
/// 玉简里三处选人（指派 pill、点「交给 Agent」、派发兜底）共用这一个入口，
/// 避免各写一遍弹层、样式与顺序还不一致。
Future<JadeSlipAgentPick?> showJadeSlipAgentPicker(
  BuildContext context, {
  required List<RemoteAgent> agents,
  String? currentAgentId,
  String? title,
  bool includePublic = false,
}) {
  return showDialog<JadeSlipAgentPick>(
    context: context,
    builder: (ctx) => _JadeSlipAgentPickerDialog(
      agents: agents,
      currentAgentId: currentAgentId,
      title: title,
      includePublic: includePublic,
    ),
  );
}

class _JadeSlipAgentPickerDialog extends StatefulWidget {
  const _JadeSlipAgentPickerDialog({
    required this.agents,
    this.currentAgentId,
    this.title,
    this.includePublic = false,
  });

  final List<RemoteAgent> agents;
  final String? currentAgentId;
  final String? title;
  final bool includePublic;

  @override
  State<_JadeSlipAgentPickerDialog> createState() =>
      _JadeSlipAgentPickerDialogState();
}

class _JadeSlipAgentPickerDialogState
    extends State<_JadeSlipAgentPickerDialog> {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.title ?? l10n.jadeSlip_pickAgent),
      content: SizedBox(
        width: 420,
        height: 380,
        child: JadeSlipAgentList(
          agents: widget.agents,
          currentAgentId: widget.currentAgentId,
          includePublic: widget.includePublic,
          onPick: (pick) => Navigator.pop(context, pick),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.common_cancel),
        ),
      ],
    );
  }
}

/// 选 Agent 的名单。对话框和流程右侧栏共用。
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
      if (a.name.toLowerCase().contains(q)) return true;
      final device = a.sourcePeerName ?? '';
      return device.toLowerCase().contains(q);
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
                          deviceLabel: agent.isPeerAgent
                              ? null
                              : l10n.jadeSlip_deviceLocal,
                          badge: agent.isPeerAgent
                              ? PeerSourceBadge.fromAgent(agent)
                              : null,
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
    this.deviceLabel,
    this.badge,
    this.icon,
  });

  final String avatar;
  final String name;
  final bool selected;
  final VoidCallback onTap;
  final String? deviceLabel;
  final Widget? badge;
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
                    child: Icon(icon,
                        size: 20, color: scheme.onSurfaceVariant),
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
              if (badge != null) badge!,
              if (badge == null && deviceLabel != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    deviceLabel!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 10,
                      color: scheme.onSurfaceVariant,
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

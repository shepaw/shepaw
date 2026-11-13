import 'dart:async';

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../peer/services/hub_agent_profile.dart';

/// 成员详情里的画像卡（v5 §10）。
///
/// 三个来源：用户写的（可锁定，优先级最高）、Agent 自报的简历（只读映射）、
/// 惜宝观察（带证据，只读）。用户能增删改和锁定。
class AgentProfileSection extends StatefulWidget {
  const AgentProfileSection({
    super.key,
    required this.peerId,
    required this.agentId,
  });

  final String peerId;
  final String agentId;

  @override
  State<AgentProfileSection> createState() => _AgentProfileSectionState();
}

class _AgentProfileSectionState extends State<AgentProfileSection> {
  final HubAgentProfile _client = HubAgentProfile.instance;
  List<AgentProfileEntry>? _entries;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    final entries = await _client.load(widget.peerId, widget.agentId);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = entries == null;
      _entries = entries;
    });
  }

  Future<void> _write({
    required String op,
    String entryId = '',
    String tag = '',
    String text = '',
    bool? locked,
  }) async {
    final entries = await _client.set(
      widget.peerId,
      agentId: widget.agentId,
      op: op,
      entryId: entryId,
      tag: tag,
      text: text,
      locked: locked,
    );
    if (!mounted) return;
    if (entries == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).agentProfile_failed)),
      );
      return;
    }
    setState(() => _entries = entries);
  }

  Future<void> _edit({AgentProfileEntry? entry}) async {
    final l10n = AppLocalizations.of(context);
    final tagController = TextEditingController(text: entry?.tag ?? '');
    final textController = TextEditingController(text: entry?.text ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(entry == null ? l10n.agentProfile_add : l10n.agentProfile_edit),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: tagController,
              decoration: InputDecoration(labelText: l10n.agentProfile_tag),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: textController,
              maxLines: 3,
              decoration: InputDecoration(labelText: l10n.agentProfile_text),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.agentProfile_save),
          ),
        ],
      ),
    );
    if (saved != true) return;
    final tag = tagController.text.trim();
    final text = textController.text.trim();
    if (tag.isEmpty || text.isEmpty) return;
    await _write(
      op: entry == null ? 'add' : 'update',
      entryId: entry?.id ?? '',
      tag: tag,
      text: text,
    );
  }

  Future<void> _delete(AgentProfileEntry entry) async {
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l10n.agentProfile_deleteConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.agentProfile_delete),
          ),
        ],
      ),
    );
    if (ok == true) await _write(op: 'remove', entryId: entry.id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 4, 4),
            child: Row(
              children: [
                Icon(Icons.badge_outlined, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.agentProfile_title,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  key: const ValueKey('profile-add'),
                  tooltip: l10n.agentProfile_add,
                  icon: const Icon(Icons.add),
                  onPressed: () => _edit(),
                ),
              ],
            ),
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_failed)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: TextButton(
                onPressed: _load,
                child: Text(l10n.tasks_retry),
              ),
            )
          else if ((_entries ?? const []).isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Text(
                l10n.agentProfile_empty,
                style: TextStyle(color: Theme.of(context).hintColor),
              ),
            )
          else
            for (final entry in _entries!)
              _entryTile(l10n, scheme, entry),
        ],
      ),
    );
  }

  Widget _entryTile(
    AppLocalizations l10n,
    ColorScheme scheme,
    AgentProfileEntry entry,
  ) {
    // 简历是只读映射，没有可管理的条目；其余来源用户都能改 / 锁 / 删。
    final isSelf = entry.source == 'self';
    final source = switch (entry.source) {
      'user' => l10n.agentProfile_sourceUser,
      'self' => l10n.agentProfile_sourceSelf,
      _ => l10n.agentProfile_sourceShe,
    };
    return ListTile(
      key: ValueKey('profile-entry-${entry.id}'),
      dense: true,
      leading: CircleAvatar(
        radius: 14,
        backgroundColor: scheme.primary.withValues(alpha: 0.1),
        child: Icon(
          entry.locked ? Icons.lock_outline : Icons.person_outline,
          size: 15,
          color: scheme.primary,
        ),
      ),
      title: Text('${entry.tag} · $source'),
      subtitle: Text(entry.text, maxLines: 3, overflow: TextOverflow.ellipsis),
      trailing: isSelf
          ? null
          : PopupMenuButton<String>(
              key: ValueKey('profile-more-${entry.id}'),
              onSelected: (value) => switch (value) {
                'edit' => _edit(entry: entry),
                'lock' => _write(
                    op: 'lock',
                    entryId: entry.id,
                    locked: !entry.locked,
                  ),
                'delete' => _delete(entry),
                _ => null,
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'edit',
                  child: Text(l10n.agentProfile_edit),
                ),
                PopupMenuItem(
                  value: 'lock',
                  child: Text(
                    entry.locked
                        ? l10n.agentProfile_unlock
                        : l10n.agentProfile_lock,
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(l10n.agentProfile_delete),
                ),
              ],
            ),
    );
  }
}

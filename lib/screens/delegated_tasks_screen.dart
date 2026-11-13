import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../peer/services/hub_tasks.dart';

/// 「交出去的活」看板：惜宝派给 Agent / 群 / 流程的活。
///
/// 主机按账号返回全部记录，两台设备看到同一批（v5 D12）。按状态分组，
/// 进行中的可以直接取消；点开看交代的事和结果，串联的活带上一环链接。
class DelegatedTasksScreen extends StatefulWidget {
  const DelegatedTasksScreen({super.key, this.peerId = ''});

  final String peerId;

  @override
  State<DelegatedTasksScreen> createState() => _DelegatedTasksScreenState();
}

class _DelegatedTasksScreenState extends State<DelegatedTasksScreen> {
  final HubTasks _client = HubTasks.instance;
  String _host = '';
  bool _loading = true;
  String? _error;
  List<HubTask> _tasks = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    var host = widget.peerId;
    if (host.isEmpty) host = await _client.activeHost();
    if (!mounted) return;
    if (host.isEmpty) {
      setState(() {
        _loading = false;
        _error = AppLocalizations.of(context).tasks_noHost;
      });
      return;
    }
    final page = await _client.list(host, limit: 100);
    if (!mounted) return;
    setState(() {
      _host = host;
      _loading = false;
      _tasks = page?.tasks ?? const [];
      _error = page == null
          ? AppLocalizations.of(context).tasks_loadFailed
          : null;
    });
  }

  List<HubTask> _group(String status) =>
      _tasks.where((task) => task.status == status).toList();

  Future<void> _cancel(HubTask task) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l10n.tasks_cancelConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.tasks_cancel),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final ok = await _client.cancel(_host, task.id);
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.tasks_cancelFailed)),
      );
      return;
    }
    await _load();
  }

  Future<void> _open(HubTask task) async {
    final detail = await _client.get(_host, task.id);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _TaskDetailSheet(task: detail ?? task),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.tasks_title)),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _body(l10n),
      ),
    );
  }

  Widget _body(AppLocalizations l10n) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return ListView(
        children: [
          const SizedBox(height: 120),
          Center(child: Text(_error!)),
          const SizedBox(height: 12),
          Center(
            child: OutlinedButton(
              onPressed: _load,
              child: Text(l10n.tasks_retry),
            ),
          ),
        ],
      );
    }
    if (_tasks.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 140),
          Center(
            child: Text(
              l10n.tasks_empty,
              style: TextStyle(color: Theme.of(context).hintColor),
            ),
          ),
        ],
      );
    }
    final sections = <(String, List<HubTask>)>[
      (l10n.tasks_statusRunning, _group('running')),
      (l10n.tasks_statusWaiting, _group('waiting_user')),
      (l10n.tasks_statusFailed, _group('failed')),
      (l10n.tasks_statusDone, _group('done')),
      (l10n.tasks_statusCancelled, _group('cancelled')),
    ];
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        for (final (title, items) in sections)
          if (items.isNotEmpty) ...[
            _SectionHeader(title),
            for (final task in items) _TaskTile(task: task, onTap: _open, onCancel: _cancel),
          ],
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: Colors.grey[600],
              fontWeight: FontWeight.bold,
            ),
      ),
    );
  }
}

class _TaskTile extends StatelessWidget {
  const _TaskTile({
    required this.task,
    required this.onTap,
    required this.onCancel,
  });

  final HubTask task;
  final Future<void> Function(HubTask) onTap;
  final Future<void> Function(HubTask) onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final icon = switch (task.executorKind) {
      'group' => Icons.groups_outlined,
      'flow' => Icons.account_tree_outlined,
      _ => Icons.smart_toy_outlined,
    };
    final executor = task.executorName ?? task.executorId ?? '';
    final when = _when(task.doneMs ?? task.createdMs ?? 0, l10n);
    return ListTile(
      key: ValueKey('task-row-${task.id}'),
      leading: CircleAvatar(
        backgroundColor: scheme.primary.withValues(alpha: 0.1),
        child: Icon(icon, color: scheme.primary, size: 20),
      ),
      title: Text(task.brief, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [if (executor.isNotEmpty) executor, when]
            .where((part) => part.isNotEmpty)
            .join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: task.status == 'running' || task.status == 'waiting_user'
          ? IconButton(
              key: ValueKey('task-cancel-${task.id}'),
              tooltip: l10n.tasks_cancel,
              icon: const Icon(Icons.cancel_outlined),
              onPressed: () => onCancel(task),
            )
          : const Icon(Icons.chevron_right),
      onTap: () => onTap(task),
    );
  }

  String _when(int ms, AppLocalizations l10n) {
    if (ms <= 0) return '';
    final diff = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(ms),
    );
    if (diff.inMinutes < 1) return l10n.flow_runsJustNow;
    if (diff.inHours < 1) return l10n.flow_runsMinutesAgo(diff.inMinutes);
    if (diff.inDays < 1) return l10n.flow_runsHoursAgo(diff.inHours);
    return l10n.flow_runsDaysAgo(diff.inDays);
  }
}

class _TaskDetailSheet extends StatelessWidget {
  const _TaskDetailSheet({required this.task});

  final HubTask task;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final summary = task.summary?.trim() ?? '';
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.tasks_detailTitle,
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            _label(context, l10n.tasks_detailBrief, scheme),
            Text(task.brief),
            const SizedBox(height: 12),
            _label(context, l10n.tasks_detailResult, scheme),
            Text(
              summary.isEmpty ? l10n.tasks_detailNoResult : summary,
              style: TextStyle(
                color: summary.isEmpty ? Theme.of(context).hintColor : null,
              ),
            ),
            if (task.parentTask != null && task.parentTask!.isNotEmpty) ...[
              const SizedBox(height: 12),
              _label(context, l10n.tasks_parent, scheme),
              Text(task.parentTask!),
            ],
            if (task.channelId != null && task.channelId!.isNotEmpty) ...[
              const SizedBox(height: 12),
              _label(context, l10n.tasks_from, scheme),
              Text(task.channelId!),
            ],
          ],
        ),
      ),
    );
  }

  Widget _label(BuildContext context, String text, ColorScheme scheme) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(
          text,
          style: Theme.of(context)
              .textTheme
              .labelMedium
              ?.copyWith(color: scheme.primary),
        ),
      );
}

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../peer/services/hub_group_sessions.dart';
import '../../screens/flow_workspace_screen.dart';
import '../../screens/pouch_scope_browser_screen.dart';
import '../../storage/pouch_scope.dart';

/// 群会话列表（主机权威）：列出、切换、新建、改名、归档。
///
/// 切换只影响这一端之后的群回合（[PouchTurnRelay] 会带上 session_id）；
/// 主机自己的 current_session 只有新建第一条会话时才会动。
Future<void> showHubGroupSessionsSheet(
  BuildContext context, {
  required String groupId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => HubGroupSessionsSheet(groupId: groupId),
  );
}

class HubGroupSessionsSheet extends StatefulWidget {
  const HubGroupSessionsSheet({super.key, required this.groupId});

  final String groupId;

  @override
  State<HubGroupSessionsSheet> createState() => _HubGroupSessionsSheetState();
}

class _HubGroupSessionsSheetState extends State<HubGroupSessionsSheet> {
  final HubGroupSessions _sessions = HubGroupSessions();
  GroupSessionListResult? _listed;
  String _host = '';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final host = await _sessions.activeHost();
    if (!mounted) return;
    if (host.isEmpty) {
      setState(() {
        _loading = false;
        _error = AppLocalizations.of(context).groupSession_hostDown;
      });
      return;
    }
    final listed = await _sessions.list(host, widget.groupId);
    if (!mounted) return;
    setState(() {
      _host = host;
      _listed = listed;
      _loading = false;
      _error = listed == null
          ? AppLocalizations.of(context).groupSession_hostSilent
          : null;
    });
  }

  String get _selected {
    final remembered = GroupSessionSelection.of(widget.groupId) ?? '';
    if (remembered.isNotEmpty) return remembered;
    return _listed?.currentSession ?? '';
  }

  Future<void> _create() async {
    final l10n = AppLocalizations.of(context);
    final title = await _askTitle(l10n.chat_newSession);
    if (title == null) return;
    final created = await _sessions.create(_host, widget.groupId, title: title);
    if (!mounted) return;
    if (created == null) {
      _toast(l10n.groupSession_createFailed);
      return;
    }
    GroupSessionSelection.select(widget.groupId, created.id);
    await _load();
  }

  Future<void> _rename(GroupSessionInfo session) async {
    final l10n = AppLocalizations.of(context);
    final title =
        await _askTitle(l10n.groupSession_renameTitle, initial: session.title);
    if (title == null || title.isEmpty) return;
    final ok = await _sessions.rename(
      _host,
      widget.groupId,
      session.id,
      title,
    );
    if (!mounted) return;
    if (!ok) {
      _toast(AppLocalizations.of(context).groupSession_renameFailed);
      return;
    }
    await _load();
  }

  Future<void> _archive(GroupSessionInfo session) async {
    final ok = await _sessions.archive(_host, widget.groupId, session.id);
    if (!mounted) return;
    if (!ok) {
      _toast(AppLocalizations.of(context).groupSession_archiveFailed);
      return;
    }
    if (_selected == session.id) {
      GroupSessionSelection.select(widget.groupId, '');
    }
    await _load();
  }

  Future<String?> _askTitle(String title, {String initial = ''}) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (context) {
        final l10n = AppLocalizations.of(context);
        return AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(hintText: l10n.groupSession_nameHint),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.common_cancel),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.of(context).pop(controller.text.trim()),
              child: Text(l10n.common_save),
            ),
          ],
        );
      },
    );
    controller.dispose();
    return result;
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.6,
        child: Column(
          children: [
            ListTile(
              title: Text(l10n.groupSession_title),
              subtitle: Text(l10n.groupSession_subtitle),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 本群的流程库（C.3）：进去可以改流程，也能点选节点后
                  // 说一句话让群主改。`group:` scope 就是群主对话的目标。
                  IconButton(
                    key: const ValueKey('group-flow-design'),
                    tooltip: l10n.groupSession_designFlow,
                    onPressed: _host.isEmpty ? null : _openFlowDesign,
                    icon: const Icon(Icons.account_tree_outlined),
                  ),
                  IconButton(
                    tooltip: l10n.chat_newSession,
                    onPressed: _loading || _host.isEmpty ? null : _create,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  void _openFlowDesign() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => FlowWorkspaceScreen(
        peerId: _host,
        scope: 'group:${widget.groupId}',
      ),
    ));
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _error;
    if (error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error),
            TextButton(
              onPressed: _load,
              child: Text(AppLocalizations.of(context).common_retry),
            ),
          ],
        ),
      );
    }
    final sessions = _listed?.sessions ?? const <GroupSessionInfo>[];
    if (sessions.isEmpty) {
      return Center(
          child: Text(AppLocalizations.of(context).groupSession_empty));
    }
    final selected = _selected;
    return ListView.builder(
      itemCount: sessions.length,
      itemBuilder: (context, index) {
        final session = sessions[index];
        final active = session.id == selected;
        return ListTile(
          leading: Icon(
            active ? Icons.radio_button_checked : Icons.radio_button_off,
          ),
          title: Text(session.title.isEmpty ? session.id : session.title),
          subtitle: Text(
            session.isArchived
                ? AppLocalizations.of(context).groupSession_archivedReadonly
                : '${session.id} · ${_day(session.createdAt)}',
          ),
          onTap: session.isArchived
              ? null
              : () {
                  GroupSessionSelection.select(widget.groupId, session.id);
                  Navigator.of(context).pop();
                },
          trailing: PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'rename') _rename(session);
              if (value == 'archive') _archive(session);
              if (value == 'files') _openSessionFiles(session);
            },
            itemBuilder: (context) {
              final menuL10n = AppLocalizations.of(context);
              return [
                PopupMenuItem(
                    value: 'rename', child: Text(menuL10n.flow_renameAction)),
                PopupMenuItem(
                    value: 'archive', child: Text(menuL10n.flow_archive)),
                if (!session.isArchived)
                  PopupMenuItem(
                    value: 'files',
                    child: Text(menuL10n.groupSession_files),
                  ),
              ];
            },
          ),
        );
      },
    );
  }

  /// 这条会话的附件/文件落在 group:<gid>:session:<sid> 下（G4）。
  void _openSessionFiles(GroupSessionInfo session) {
    final scope = PouchScope.groupSession(widget.groupId, session.id);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PouchScopeBrowserScreen(initialScope: scope),
      ),
    );
  }

  static String _day(int ms) {
    if (ms <= 0) return '';
    final time = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)}';
  }
}

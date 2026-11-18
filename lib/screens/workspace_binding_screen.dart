import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../storage/workspace_binding_service.dart';

/// 绑定 / 解绑 workspaces/<id> 到 runtime/<owner>/workspace.md。
class WorkspaceBindingScreen extends StatefulWidget {
  const WorkspaceBindingScreen({
    super.key,
    required this.ownerId,
    required this.displayName,
  });

  final String ownerId;
  final String displayName;

  @override
  State<WorkspaceBindingScreen> createState() => _WorkspaceBindingScreenState();
}

class _WorkspaceBindingScreenState extends State<WorkspaceBindingScreen> {
  bool _loading = true;
  bool _saving = false;
  List<String> _available = const [];
  final Set<String> _selected = {};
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
    try {
      final available =
          await WorkspaceBindingService.instance.listAvailableWorkspaceIds();
      final bound =
          await WorkspaceBindingService.instance.loadBoundIds(widget.ownerId);
      if (!mounted) return;
      setState(() {
        _available = available;
        _selected
          ..clear()
          ..addAll(bound);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await WorkspaceBindingService.instance
          .saveBoundIds(widget.ownerId, _selected.toList());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).workspace_saved),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(AppLocalizations.of(context).workspace_saveFailed)),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.workspace_title(widget.displayName)),
        actions: [
          TextButton(
            onPressed: _saving || _loading ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.common_save),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(
                      l10n.workspace_hint,
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(l10n.workspace_advanced),
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            l10n.workspace_advancedBody,
                            style: TextStyle(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_available.isEmpty)
                      Text(
                        l10n.workspace_empty,
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      )
                    else
                      ..._available.map((id) {
                        final checked = _selected.contains(id);
                        return CheckboxListTile(
                          value: checked,
                          title: Text(id),
                          subtitle: Text(l10n.workspace_path(id)),
                          onChanged: (v) {
                            setState(() {
                              if (v == true) {
                                _selected.add(id);
                              } else {
                                _selected.remove(id);
                              }
                            });
                          },
                        );
                      }),
                  ],
                ),
    );
  }
}

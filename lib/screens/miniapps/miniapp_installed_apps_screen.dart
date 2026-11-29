/// 最小的「我的应用」列表（P1-2）。
///
/// 安装态来自主机的 `op: "list"`；打开应用先走 `op: "open"` 换取
/// `install_session_token`，再由 `MiniAppInstalledSessions.open` 用
/// `render` 结果装配镜像会话。这里不缓存授权结论，也不做分享 / 提交。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../../services/miniapp/miniapp_install_models.dart';
import '../../services/miniapp/miniapp_install_service.dart';
import '../../services/miniapp/miniapp_installed_executor.dart';
import '../../services/miniapp/miniapp_session.dart';
import 'miniapp_host_screen.dart';

class MiniAppInstalledAppsScreen extends StatefulWidget {
  const MiniAppInstalledAppsScreen({
    super.key,
    required this.service,
    this.initialApps,
    this.sessionOpener,
  });

  final MiniAppInstallService service;

  /// 测试注入：给了初始名单就不在 initState 里发 list 帧。
  final List<MiniAppInstalledApp>? initialApps;

  /// 测试注入：替换「open + render → 会话」这一段。
  final Future<MiniAppSession> Function(String appId)? sessionOpener;

  @override
  State<MiniAppInstalledAppsScreen> createState() =>
      _MiniAppInstalledAppsScreenState();
}

class _MiniAppInstalledAppsScreenState
    extends State<MiniAppInstalledAppsScreen> {
  late List<MiniAppInstalledApp> _apps;
  late bool _loading;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialApps;
    _apps = initial ?? const <MiniAppInstalledApp>[];
    _loading = initial == null;
    if (initial == null) {
      // 第一帧之后再发帧，避免 initState 里的异步请求卡住首帧构建。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_refresh());
      });
    }
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final apps = await widget.service.list();
      if (!mounted) return;
      setState(() {
        _apps = apps;
        _loading = false;
      });
    } on MiniAppInstallException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '${error.code}: ${error.message}';
        _loading = false;
      });
    }
  }

  Future<void> _open(MiniAppInstalledApp app) async {
    final l10n = AppLocalizations.of(context);
    try {
      final opener = widget.sessionOpener;
      final session = opener != null
          ? await opener(app.appId)
          : await MiniAppInstalledSessions.open(
              service: widget.service,
              appId: app.appId,
              onEffect: (effect) {
                if (effect.call == 'clipboard.write') {
                  final text = effect.args['text'];
                  if (text is String) {
                    Clipboard.setData(ClipboardData(text: text));
                  }
                }
              },
            );
      if (!mounted) {
        session.dispose();
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => MiniAppHostScreen(
            launch: session.launch,
            session: session,
          ),
        ),
      );
      session.dispose();
    } on MiniAppInstallException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${l10n.miniapp_installFailed}: ${error.code} ${error.message}')),
      );
    }
  }

  Future<void> _editPermissions(MiniAppInstalledApp app) async {
    final l10n = AppLocalizations.of(context);
    try {
      final detail = await widget.service.detail(app.appId);
      if (!mounted) return;
      final decisions = Map<String, bool>.from(
        detail.grants.map((key, value) => MapEntry(key, value == 'allow')),
      );
      final saved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(l10n.miniapp_installPermissions),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in decisions.entries)
                    SwitchListTile(
                      key: Key('miniapp-grant-${entry.key}'),
                      title: Text(entry.key),
                      value: entry.value,
                      onChanged: (value) => setDialogState(
                        () => decisions[entry.key] = value,
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(l10n.miniapp_cancel),
              ),
              FilledButton(
                key: const Key('miniapp-grant-save'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.miniapp_installConfirm),
              ),
            ],
          ),
        ),
      );
      if (saved != true || !mounted) return;
      await widget.service.setPermissions(
        appId: app.appId,
        approvalToken: detail.approvalToken,
        grants: decisions,
      );
      await _refresh();
    } on MiniAppInstallException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${error.code}: ${error.message}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      key: const Key('miniapp-installed-apps'),
      appBar: AppBar(
        title: Text(l10n.miniapp_myApps),
        actions: [
          IconButton(
            key: const Key('miniapp-installed-refresh'),
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _refresh,
          ),
        ],
      ),
      body: _buildBody(l10n),
    );
  }

  Widget _buildBody(AppLocalizations l10n) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(child: Text(_error!));
    }
    if (_apps.isEmpty) {
      return Center(
        key: const Key('miniapp-installed-empty'),
        child: Text(l10n.miniapp_empty),
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        itemCount: _apps.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final app = _apps[index];
          return ListTile(
            key: Key('miniapp-installed-${app.appId}'),
            leading: const Icon(Icons.apps_outlined),
            title: Text(app.name.isEmpty ? app.appId : app.name),
            subtitle: Text(
              '${l10n.miniapp_version} ${app.installedVersion}'
              ' · ${app.source} / ${app.trustTier}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: Key('miniapp-grants-${app.appId}'),
                  icon: const Icon(Icons.security_outlined),
                  tooltip: l10n.miniapp_installPermissions,
                  onPressed: () => _editPermissions(app),
                ),
                TextButton(
                  key: Key('miniapp-open-${app.appId}'),
                  onPressed: () => _open(app),
                  child: Text(l10n.miniapp_open),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

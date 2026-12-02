/// 作者侧「已发布版本」列表与分享入口。
///
/// 列表来自 `share.versions`，只会列出 E1-1 `app.publish` 冻结签名版本；
/// self 本机自装列表不在这里生成载荷。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/miniapp/miniapp_install_service.dart';
import '../../services/miniapp/miniapp_share_models.dart';
import '../../services/miniapp/miniapp_share_service.dart';
import 'miniapp_share_invite_screen.dart';

class MiniAppPublishedVersionsScreen extends StatefulWidget {
  const MiniAppPublishedVersionsScreen({
    super.key,
    required this.service,
    this.appId,
    this.initialVersions,
  });

  final MiniAppShareService service;
  final String? appId;
  final List<MiniAppShareVersion>? initialVersions;

  @override
  State<MiniAppPublishedVersionsScreen> createState() =>
      _MiniAppPublishedVersionsScreenState();
}

class _MiniAppPublishedVersionsScreenState
    extends State<MiniAppPublishedVersionsScreen> {
  late final TextEditingController _appIdController;
  String? _localError;

  @override
  void initState() {
    super.initState();
    _appIdController = TextEditingController(text: widget.appId ?? '');
    if (widget.appId != null && widget.initialVersions == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_load());
      });
    }
  }

  @override
  void dispose() {
    _appIdController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final appId = _appIdController.text.trim();
    if (appId.isEmpty) {
      setState(() => _localError = '先填 app_id');
      return;
    }
    setState(() => _localError = null);
    try {
      await widget.service.loadVersions(appId);
    } on MiniAppInstallException catch (error) {
      if (mounted) {
        setState(() => _localError = '${error.code}: ${error.message}');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('miniapp-published-versions'),
      appBar: AppBar(title: const Text('已发布版本 / 分享')),
      body: ListenableBuilder(
        listenable: widget.service,
        builder: (context, _) {
          final versions = widget.initialVersions ?? widget.service.versions;
          final loading = widget.initialVersions == null &&
              widget.service.status == MiniAppShareStatus.loading;
          final serviceError = widget.service.status == MiniAppShareStatus.error
              ? '${widget.service.errorCode}: ${widget.service.errorMessage}'
              : null;
          final error = _localError ?? serviceError;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('miniapp-published-app-id'),
                        controller: _appIdController,
                        decoration: const InputDecoration(
                          labelText: 'app_id（已发布应用）',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      key: const Key('miniapp-published-load'),
                      onPressed: loading ? null : _load,
                      child: const Text('载入版本'),
                    ),
                  ],
                ),
              ),
              if (loading)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Text('正在载入已发布版本…'),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(error, key: const Key('miniapp-published-error')),
                ),
              Expanded(
                child: versions.isEmpty
                    ? const Center(
                        key: Key('miniapp-published-empty'),
                        child: Text('没有可分享的已发布版本；草稿 / self 自装版本不可分享。'),
                      )
                    : ListView.separated(
                        itemCount: versions.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final version = versions[index];
                          return ListTile(
                            key: Key('miniapp-published-${version.version}'),
                            leading: const Icon(Icons.inventory_2_outlined),
                            title: Text('版本 ${version.version}'),
                            subtitle: Text(
                              'keyId ${version.keyId}\npackage_hash ${version.packageHash}',
                            ),
                            trailing: TextButton(
                              key: Key('miniapp-share-version-${version.version}'),
                              onPressed: version.shareable
                                  ? () => _chooseSource(version)
                                  : null,
                              child: const Text('分享'),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _chooseSource(MiniAppShareVersion version) async {
    final source = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('miniapp-share-source-group'),
              leading: const Icon(Icons.group_outlined),
              title: const Text('group：群内成员可见'),
              subtitle: const Text('不进公开目录；首次解析写 TOFU pin'),
              onTap: () => Navigator.of(sheetContext).pop('group'),
            ),
            ListTile(
              key: const Key('miniapp-share-source-link'),
              leading: const Icon(Icons.link),
              title: const Text('link：持链接者可见'),
              subtitle: const Text('不进公开目录；首次解析写 TOFU pin'),
              onTap: () => Navigator.of(sheetContext).pop('link'),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    try {
      final invite = await widget.service.createInvite(
        appId: version.appId,
        version: version.version,
        source: source,
      );
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => MiniAppShareInviteScreen(invite: invite),
        ),
      );
    } on MiniAppInstallException catch (error) {
      if (!mounted) return;
      final message = error.code == 'E_PAYLOAD_TOO_LARGE'
          ? '包过大，需带外传递 / 本批不支持：${error.code}: ${error.message}'
          : '${error.code}: ${error.message}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    }
  }
}

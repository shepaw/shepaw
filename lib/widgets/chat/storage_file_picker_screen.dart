import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../screens/pouch_scope_browser_screen.dart';
import '../../screens/storage_browser_screen.dart';
import '../../storage/host_pouch_target.dart';
import '../../storage/pouch_scope.dart';
import '../../storage/pouch_scope_store.dart';
import '../../storage/store_service.dart';

/// 从当前登录的储物袋（v3 分区）里选文件，供聊天附件、玉简附件使用。
///
/// 有可用的 v3 袋子时按 scope 浏览，选中的文件以
/// `pouch://<pouch_id>/<scope>/<path>` 三段式地址返回；没登录袋子（或只有
/// 本机 v2 文件）时退回原来的 `space/device` 浏览，不能让选附件变成空页。
class StorageFilePickerScreen extends StatefulWidget {
  const StorageFilePickerScreen({super.key, this.maxSelection = 9});

  /// 最多可选文件数（通常为聊天待发送队列剩余容量）。
  final int maxSelection;

  @override
  State<StorageFilePickerScreen> createState() =>
      _StorageFilePickerScreenState();
}

class _StorageFilePickerScreenState extends State<StorageFilePickerScreen> {
  bool? _hasScope;
  PouchScopeStore? _store;
  HostPouchTarget? _pouch;

  @override
  void initState() {
    super.initState();
    unawaited(_resolve());
  }

  Future<void> _resolve() async {
    final scoped = await StoreService.instance.scopeStoreOrNull();
    final target = await HostPouchTarget.resolve();
    if (!mounted) return;
    setState(() {
      _store = scoped;
      _pouch = target;
      _hasScope = scoped != null;
    });
  }

  /// 聊天附件都在会话 scope 里，而 scope 浏览器顶层会滤掉 session 家族。
  /// 选附件是跨会话的，所以把袋子里所有会话 scope 都补进左栏。
  Future<List<PouchScope>> _sessionScopes(PouchScopeStore store) async {
    try {
      final ids = await store.scopes('');
      final out = <PouchScope>[];
      for (final id in ids) {
        if (!id.contains(':session:')) continue;
        final scope = PouchScope.tryParse(id);
        if (scope != null) out.add(scope);
      }
      return out;
    } catch (_) {
      return const <PouchScope>[];
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final hasScope = _hasScope;
    final store = _store;
    final pouch = _pouch;
    if (hasScope == null || pouch == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (hasScope && store != null) {
      return PouchScopeBrowserScreen(
        store: store,
        pickForAttachment: true,
        maxPickCount: widget.maxSelection,
        title: l10n.chat_storageFilePickerTitle,
        scopeLoader: () => _sessionScopes(store),
        // v3 里找不到旧附件时，直接切回 v2 的本机/主机 space 浏览。
        onOpenLegacy: () => setState(() => _hasScope = false),
      );
    }
    return StorageBrowserScreen(
      pickForAttachment: true,
      maxPickCount: widget.maxSelection,
      title: l10n.chat_storageFilePickerTitle,
      readOnly: true,
      deviceId: pouch.isRemote ? pouch.deviceId : null,
      peerId: pouch.peerId,
      ownHostPouch: pouch.isRemote,
    );
  }
}

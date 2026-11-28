import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../screens/pouch_scope_browser_screen.dart';
import '../../storage/pouch_scope.dart';
import '../../storage/pouch_scope_store.dart';
import '../../storage/store_service.dart';

/// 从当前登录的 Pouch v4 储物袋里选文件，供聊天附件、玉简附件使用。
class StorageFilePickerScreen extends StatefulWidget {
  const StorageFilePickerScreen({super.key, this.maxSelection = 9});

  /// 最多可选文件数（通常为聊天待发送队列剩余容量）。
  final int maxSelection;

  @override
  State<StorageFilePickerScreen> createState() =>
      _StorageFilePickerScreenState();
}

class _StorageFilePickerScreenState extends State<StorageFilePickerScreen> {
  bool _resolved = false;
  PouchScopeStore? _store;

  @override
  void initState() {
    super.initState();
    unawaited(_resolve());
  }

  Future<void> _resolve() async {
    final scoped = await StoreService.instance.scopeStoreOrNull();
    if (!mounted) return;
    setState(() {
      _store = scoped;
      _resolved = true;
    });
  }

  /// 选附件需要能跨会话挑选，把所有二级会话 scope 补进左栏。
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
    if (!_resolved) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final store = _store;
    if (store == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.chat_storageFilePickerTitle)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              l10n.storage_notPaired,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    return PouchScopeBrowserScreen(
      store: store,
      pickForAttachment: true,
      maxPickCount: widget.maxSelection,
      title: l10n.chat_storageFilePickerTitle,
      scopeLoader: () => _sessionScopes(store),
    );
  }
}

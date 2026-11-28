import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../storage/pouch_scope.dart';
import '../storage/store_protocol.dart';
import '../storage/store_service.dart';
import 'pouch_scope_browser_screen.dart';
import 'storage_shared.dart';

/// 储物袋本机浏览页「更多」菜单动作。
enum StorageMoreAction {
  hideInternal,
}

/// 各空间「更多」只保留视图开关。用量、回收站、备份与恢复在储物袋顶级菜单。
List<PopupMenuEntry<StorageMoreAction>> storageMoreMenuItems(
  BuildContext context,
  AppLocalizations l10n, {
  bool hideInternalSelected = false,
}) {
  final muted = Theme.of(context).colorScheme.onSurfaceVariant;
  return [
    PopupMenuItem(
      value: StorageMoreAction.hideInternal,
      child: Row(
        mainAxisSize: MainAxisSize.max,
        children: [
          Expanded(child: Text(l10n.storage_recentHideInternal)),
          if (hideInternalSelected)
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Icon(Icons.check, size: 18, color: muted),
            ),
        ],
      ),
    ),
  ];
}

/// 储物袋入口（Pouch v4 统一视图）：直接挂载 [PouchScopeBrowserScreen]。
///
/// 未指定 [initialSpace] 时展示全袋 Scope 浏览；传入 [StoreSpace.files] 时锁定在
/// `files` 公共文件区。未登录袋子时给出提示，不再退回已废弃的旧双轨 space 目录页。
class StorageSpaceManageScreen extends StatefulWidget {
  const StorageSpaceManageScreen({
    super.key,
    this.initialSpace,
  });

  final String? initialSpace;

  @override
  State<StorageSpaceManageScreen> createState() =>
      _StorageSpaceManageScreenState();
}

class _StorageSpaceManageScreenState extends State<StorageSpaceManageScreen> {
  bool _resolved = false;
  bool _hasScopeStore = false;

  @override
  void initState() {
    super.initState();
    unawaited(_resolvePouch());
  }

  Future<void> _resolvePouch() async {
    final scoped = await StoreService.instance.scopeStoreOrNull();
    if (!mounted) return;
    setState(() {
      _hasScopeStore = scoped != null;
      _resolved = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final space = widget.initialSpace;
    final title =
        space == null ? l10n.storage_title : storageSpaceLabel(l10n, space);
    if (!_resolved) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (!_hasScopeStore) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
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
      title: title,
      initialScope: space == StoreSpace.files ? PouchScope.files : null,
      lockToInitialScope: space == StoreSpace.files,
    );
  }
}

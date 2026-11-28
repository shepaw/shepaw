import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../peer/services/hub_group_sessions.dart';
import '../services/store_open_service.dart';
import '../storage/chat_storage_open.dart';
import '../storage/group_shared_files.dart';
import '../storage/group_workspace_scopes.dart';
import '../storage/pouch_scope.dart';
import '../storage/pouch_scope_store.dart';
import '../storage/store_protocol.dart';
import '../storage/store_service.dart';
import 'pouch_scope_browser_screen.dart';

/// Register the pouch-browser jump used by chat `pouch://` folder links.
///
/// Kept out of [StoreOpenService] to avoid an import cycle with this screen.
void registerStorageDirectoryOpener() {
  StoreOpenService.instance.openDirectory ??=
      (context, {required space, required deviceId, required path}) {
    return openStorageDirectoryInBrowser(
      context,
      space: space,
      deviceId: deviceId,
      path: path,
    );
  };
  StoreOpenService.instance.openScopeDirectory ??=
      (context, {required scope, required path}) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PouchScopeBrowserScreen(
          initialScope: scope,
          initialPath: path,
        ),
      ),
    );
  };
}

/// 会话面板里的「储物袋」：同一套分区浏览器，打开这次聊天对应的目录。
///
/// 私聊落在 `agent:<aid>:session:<channel>/attachments`，群聊落在当前
/// 频道的会话目录（没选过群会话则是该频道的共享附件目录）。助手资料页
/// 和群详情仍各自打开助手分区、群共享，不从这里进。
Future<void> openChatStorageSpace(
  BuildContext context, {
  required bool group,
  String agentId = '',
  required String channelId,
  String? title,
}) async {
  final target = resolveChatStorageOpen(
    group: group,
    agentId: agentId,
    channelId: channelId,
    sessionId: group ? (GroupSessionSelection.of(channelId) ?? '') : '',
  );
  registerStorageDirectoryOpener();
  final PouchScopeStore scoped;
  try {
    scoped = await StoreService.instance.scopeStore();
  } on StoreException catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(e.code == StoreError.notPaired
            ? AppLocalizations.of(context).storage_notPaired
            : '$e'),
      ),
    );
    return;
  }
  if (!context.mounted) return;
  final prefix = target.relatedPrefix;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => PouchScopeBrowserScreen(
        store: scoped,
        initialScope: target.scope,
        initialPath: target.path,
        title: title,
        scopeLoader: prefix.isEmpty ? null : () => _scopesUnder(scoped, prefix),
      ),
    ),
  );
}

/// [prefix] 本身和它下面的分区（含顶层名单会藏起的会话）。
Future<List<PouchScope>> _scopesUnder(
  PouchScopeStore store,
  String prefix,
) async {
  try {
    final ids = await store.scopes(prefix);
    final out = <PouchScope>[];
    for (final id in ids) {
      if (id != prefix && !id.startsWith('$prefix:')) continue;
      final scope = PouchScope.tryParse(id);
      if (scope != null) out.add(scope);
    }
    return out;
  } catch (_) {
    return const <PouchScope>[];
  }
}

/// Open the group workspace bag.
///
/// 直接进 `group:<gid>:shared`（共享记忆、交接、任务卷宗、共享文件都在这里）。
/// `members/<agentId>/` 的新写入也走 v3（`group:<gid>:member:<aid>`），但它不
/// 出现在顶层 scope 列表里——成员私有区由 Agent 的 `pouch write` 落点与地址
/// 引用；旧目录仍可从「旧数据（space 目录）」入口看。
Future<void> openGroupWorkspaceBag(
  BuildContext context, {
  required String groupId,
  String? channelId,
  String? title,
}) async {
  registerStorageDirectoryOpener();
  final PouchScopeStore scoped;
  try {
    scoped = await StoreService.instance.scopeStore();
  } on StoreException catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(e.code == StoreError.notPaired
            ? AppLocalizations.of(context).storage_notPaired
            : '$e'),
      ),
    );
    return;
  }
  if (!context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => PouchScopeBrowserScreen(
        store: scoped,
        initialScope: PouchScope.group(groupId),
        initialPath: GroupSharedFiles.filesDir,
        title: title,
        scopeLoader: () => _groupChatScopes(scoped, groupId, channelId),
      ),
    ),
  );
}

/// 群族和（可能不同的）当前 channel 下所有聊天相关 scope。
///
/// 会话 scope 不在顶层名单里（浏览器会滤掉 session 家族），这里显式补上；
/// 读不到就返回空表，共享面照常显示。
Future<List<PouchScope>> _groupChatScopes(
  PouchScopeStore store,
  String groupId,
  String? channelId,
) async {
  bool belongs(String id) {
    bool under(String owner) =>
        id == 'group:$owner' || id.startsWith('group:$owner:');
    if (under(groupId)) return true;
    final channel = channelId?.trim() ?? '';
    return channel.isNotEmpty && channel != groupId && under(channel);
  }

  try {
    final ids = await store.scopes('');
    final out = <PouchScope>[];
    for (final id in ids) {
      if (!belongs(id)) continue;
      final scope = PouchScope.tryParse(id);
      if (scope != null) out.add(scope);
    }
    return out;
  } catch (_) {
    return const <PouchScope>[];
  }
}

/// 群的 v2 目录视图（`workspaces/group_<gid>/`）：元数据与 `members/`。
/// 打开群工作区（统一路由到 Pouch v4 `group:<gid>`）。
Future<void> openGroupWorkspaceLegacyBag(
  BuildContext context, {
  required String groupId,
  String? title,
}) =>
    openGroupWorkspaceBag(context, groupId: groupId, title: title);

/// 将旧式 `(space, path)` 目录跳转收敛到 Pouch v4 [PouchScopeBrowserScreen]。
Future<void> openStorageDirectoryInBrowser(
  BuildContext context, {
  required String space,
  required String deviceId,
  required String path,
  String? peerIdHint,
  String? title,
}) async {
  final scoped = await StoreService.instance.scopeStoreOrNull();
  if (!context.mounted) return;
  if (scoped == null) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).storage_notPaired)),
    );
    return;
  }
  PouchScope targetScope = PouchScope.files;
  var targetPath = path.trim().replaceAll(RegExp(r'^/+|/+$'), '');
  if (space == StoreSpace.workspaces && targetPath.isNotEmpty) {
    final mapped = GroupWorkspaceScopes.map(targetPath);
    if (mapped != null) {
      targetScope = mapped.scope;
      targetPath = mapped.path;
    } else {
      final first = targetPath.split('/').first;
      if (isValidPouchScopeId(first)) {
        targetScope = PouchScope.group(first);
        targetPath = targetPath.length > first.length + 1
            ? targetPath.substring(first.length + 1)
            : '';
      }
    }
  } else if (space == StoreSpace.slips) {
    targetScope = PouchScope.slipApp;
  } else if ((space == StoreSpace.runtime || space == StoreSpace.cognition) &&
      targetPath.isNotEmpty) {
    final first = targetPath.split('/').first;
    if (isValidPouchScopeId(first)) {
      targetScope = PouchScope.agent(first);
      targetPath = targetPath.length > first.length + 1
          ? targetPath.substring(first.length + 1)
          : '';
    }
  }
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => PouchScopeBrowserScreen(
        store: scoped,
        initialScope: targetScope,
        initialPath: targetPath,
        title: title,
      ),
    ),
  );
}

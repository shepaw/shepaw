/// P2-E1-5 授权 UI：按 capability 聚合、按 scope 展开（D17 cl.6）。
///
/// 决策边界在主机：`detail()`（op `get`）带回主机签发的 `approval_token`，
/// 本页只把 `grants` 原始键的布尔值交回 `setPermissions`（op `permission`）；
/// App 不生成令牌、不重算 scope 白名单、不把 `E_SCOPE_NOT_GRANTABLE`
/// 降级成「先装后问」。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/local_api_service.dart';
import '../../services/miniapp/miniapp_install_models.dart';
import '../../services/miniapp/miniapp_install_service.dart';
import '../../service_locator.dart';

/// 群 id → 群名；返回 null / 空串时 UI 显示 gid 兜底。
typedef MiniAppGroupNameResolver = Future<String?> Function(String groupId);

/// 默认走 `LocalApiService.getChannelById` → `ChannelDao.getChannelById`。
/// 群 id 常见 `group_` / `psess_` 前缀差异照 `storage_folder_label.dart`
/// 的宽松查法各试一遍；查库失败（含 flutter_test 无插件）也必须退回 gid，
/// 不能把授权页卡死或抛错。测试可注册 `LocalApiService` 替身到 getIt，
/// 或直接给编辑器注入 `groupNameResolver`。
Future<String?> resolveMiniAppGroupName(String groupId) async {
  if (groupId.isEmpty) return null;
  final keys = <String>{groupId};
  for (final prefix in const <String>['group_', 'psess_']) {
    if (groupId.startsWith(prefix)) {
      keys.add(groupId.substring(prefix.length));
    }
    keys.add('$prefix$groupId');
  }
  try {
    final api = getIt.isRegistered<LocalApiService>()
        ? getIt<LocalApiService>()
        : LocalApiService();
    for (final key in keys) {
      if (key.isEmpty) continue;
      try {
        final channel = await api.getChannelById(key);
        final name = channel?.name.trim() ?? '';
        if (name.isNotEmpty) return name;
      } catch (_) {
        // 单个 key 查不到 / DAO 不可用，继续试下一个 key。
      }
    }
  } catch (_) {
    // getIt 未初始化等异常也走 gid 兜底。
  }
  return null;
}

/// `E_SCOPE_NOT_GRANTABLE` 必须点名具体 capability / scope。
/// 主机消息若带 `capability=... scope=...` 就原样提出来；否则把本次提交里
/// 带 scope 的键列出来，绝不只是显示一个错误码。
String formatMiniAppPermissionError(
  Object error,
  Map<String, bool> grants,
) {
  if (error is! MiniAppInstallException) return '保存授权失败：$error';
  final message = error.message;
  if (error.code != 'E_SCOPE_NOT_GRANTABLE') {
    return '${error.code}: $message';
  }
  final capability =
      RegExp(r'capability[=:]\s*([^\s,，;；]+)').firstMatch(message)?.group(1);
  final scope =
      RegExp(r'scope[=:]\s*([^\s,，;；]+)').firstMatch(message)?.group(1);
  final mentioned = grants.keys.where((key) => message.contains(key)).toList();
  final scoped = grants.keys.where((key) => key.contains(':')).toList();
  final named = capability != null && scope != null
      ? <String>['$capability:$scope']
      : (mentioned.isNotEmpty
          ? mentioned
          : (capability != null
              ? <String>[capability]
              : (scope != null ? <String>[scope] : scoped)));
  final detail = named.isEmpty ? '（主机消息未附具体权限）' : named.join('、');
  return '${error.code}：scope 不可授权\n'
      'capability / scope：$detail\n'
      '该 scope 不在 D17 白名单内，主机已拒绝本次授权变更。\n'
      '$message';
}

/// 授权对话框本体。保存由 [onSave] 执行：返回 null 表示成功，返回字符串
/// 表示主机报错，错误留在对话框里展示而不是被 SnackBar 一闪而过。
class MiniAppPermissionEditor extends StatefulWidget {
  const MiniAppPermissionEditor({
    super.key,
    required this.detail,
    required this.onSave,
    this.groupNameResolver,
  });

  final MiniAppInstalledApp detail;
  final Future<String?> Function(Map<String, bool> grants) onSave;
  final MiniAppGroupNameResolver? groupNameResolver;

  @override
  State<MiniAppPermissionEditor> createState() =>
      _MiniAppPermissionEditorState();
}

class _MiniAppPermissionEditorState extends State<MiniAppPermissionEditor> {
  late final Map<String, bool> _decisions;
  late final List<MiniAppGrantGroup> _groups;
  final Map<String, String> _groupNames = <String, String>{};
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _decisions = miniAppGrantDecisions(widget.detail);
    _groups = groupMiniAppGrants(
      widget.detail.grants,
      widget.detail.permissionsView,
      appId: widget.detail.appId,
    );
    final resolver = widget.groupNameResolver ?? resolveMiniAppGroupName;
    final groupIds = <String>{};
    for (final group in _groups) {
      for (final item in group.items) {
        final gid = miniAppGroupIdFromScope(item.scope);
        if (gid != null) groupIds.add(gid);
      }
    }
    for (final gid in groupIds) {
      unawaited(_resolveGroupName(gid, resolver));
    }
  }

  Future<void> _resolveGroupName(
    String gid,
    MiniAppGroupNameResolver resolver,
  ) async {
    final name = await resolver(gid);
    if (!mounted || name == null || name.trim().isEmpty) return;
    setState(() => _groupNames[gid] = name.trim());
  }

  void _setAll(MiniAppGrantGroup group, bool value) {
    setState(() {
      for (final item in group.items) {
        _decisions[item.key] = value;
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onSave(Map<String, bool>.from(_decisions));
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _saving = false;
        _error = error;
      });
      return;
    }
    // 保存成功后由「我的应用」页自己刷新列表。
    Navigator.of(context).pop<bool>(true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      key: const Key('miniapp-permission-editor'),
      title: Text(
        widget.detail.name.isEmpty ? '权限授权' : '权限授权 · ${widget.detail.name}',
      ),
      // 只给上限，不给固定宽度：窄屏手机上 AlertDialog 内容区比 460 小，
      // 固定 SizedBox 会横向溢出。
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '主机是授权边界；逐项开关只改 decision，不改 scope 白名单。',
                style: TextStyle(fontSize: 11, color: scheme.outline),
              ),
              if (_error != null)
                Container(
                  key: const Key('miniapp-grant-error'),
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(8),
                  color: scheme.errorContainer,
                  child: Text(
                    _error!,
                    style:
                        TextStyle(fontSize: 12, color: scheme.onErrorContainer),
                  ),
                ),
              if (_groups.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text('主机没有返回可授权项'),
                ),
              for (final group in _groups)
                ExpansionTile(
                  key: Key('miniapp-grant-group-${group.capability}'),
                  initiallyExpanded: true,
                  title: Text(group.label),
                  subtitle: Text(
                    '${group.capability} · ${group.items.length} 项'
                    '${group.persistent ? ' · 常驻能力' : ''}',
                    style: TextStyle(fontSize: 11, color: scheme.outline),
                  ),
                  children: <Widget>[
                    if (group.persistent)
                      Padding(
                        key: Key(
                          'miniapp-grant-persistent-${group.capability}',
                        ),
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                        child: Text(
                          '默认关闭 / 需显式开启（常驻能力）',
                          style: TextStyle(fontSize: 11, color: scheme.error),
                        ),
                      ),
                    if (group.items.length > 1)
                      SwitchListTile(
                        key: Key('miniapp-grant-all-${group.capability}'),
                        title: const Text('整组开启 / 关闭'),
                        value: group.items.every(
                          (item) => _decisions[item.key] == true,
                        ),
                        onChanged: (value) => _setAll(group, value),
                      ),
                    for (final item in group.items)
                      SwitchListTile(
                        key: Key('miniapp-grant-${item.key}'),
                        title: Text(
                          miniAppScopeLabel(item.scope, _groupNames),
                        ),
                        subtitle: Text(
                          item.key,
                          style: TextStyle(
                            fontSize: 10,
                            color: scheme.outline,
                          ),
                        ),
                        value: _decisions[item.key] ?? false,
                        onChanged: (value) => setState(
                          () => _decisions[item.key] = value,
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('miniapp-grant-cancel'),
          onPressed:
              _saving ? null : () => Navigator.of(context).pop<bool>(false),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('miniapp-grant-save'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? '保存中…' : '保存授权'),
        ),
      ],
    );
  }
}

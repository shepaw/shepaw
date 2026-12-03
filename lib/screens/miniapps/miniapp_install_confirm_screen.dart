/// 本机自装确认页 + 权限授权页（P1-2）。
///
/// 主机 `install.prepare` 已经把草稿冻结成不可变包；这里只展示包摘要、
/// 逐项权限与常驻能力开关，用户确认后把决策交给主机 `install.commit`
/// 写进 `app_installs` / `app_grants` / 审计。页面不产生分享链接，也没有
/// 提交 channel 的入口（D24 第 9 条）。
library;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../services/miniapp/miniapp_install_models.dart';
import '../../services/miniapp/miniapp_install_service.dart';

class MiniAppInstallConfirmScreen extends StatefulWidget {
  const MiniAppInstallConfirmScreen({
    super.key,
    required this.service,
    required this.prepare,
  });

  final MiniAppInstallService service;
  final MiniAppInstallPrepare prepare;

  @override
  State<MiniAppInstallConfirmScreen> createState() =>
      _MiniAppInstallConfirmScreenState();
}

class _MiniAppInstallConfirmScreenState
    extends State<MiniAppInstallConfirmScreen> {
  late MiniAppInstallPrepare _prepare;
  late Map<String, bool> _grants;
  bool _busy = false;
  /// 重新 prepare 失败时旧的确认令牌已经作废，必须阻止再次提交。
  bool _needsPrepare = false;
  /// D15「结果未知」：主机可能已经写完安装态，绝不补签令牌再提交一次。
  bool _unknownOutcome = false;
  String? _prepareError;

  @override
  void initState() {
    super.initState();
    _prepare = widget.prepare;
    _grants = widget.prepare.defaultGrants();
  }

  Future<void> _submit() async {
    if (_busy || _needsPrepare || _unknownOutcome) return;
    setState(() => _busy = true);
    // 主机确认门的 token 一次即焚：提交前先把它换掉，避免失败路径里
    // 页面还拿着一个已被消费的 token。
    setState(() {
      _needsPrepare = true;
    });
    try {
      final result = await widget.service.commit(
        approvalToken: _prepare.approvalToken,
        grants: _grants,
      );
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      final code = error is MiniAppInstallException ? error.code : 'E_INPUT_INVALID';
      final message =
          error is MiniAppInstallException ? error.message : '$error';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${l10n.miniapp_installFailed}: $code $message')),
      );
      if (error is MiniAppInstallException && error.isUnknownOutcome) {
        // 回包丢失时 commit 可能已经在主机切了版本 / 跑完迁移：自动补签
        // 再提交会装出多余版本或重复迁移。只留下不可再提交的页面，让用户
        // 返回并刷新已安装列表，不复用任何令牌。
        setState(() {
          _unknownOutcome = true;
          _needsPrepare = true;
          _prepareError = '结果未知（$code，request_id='
              '${error.requestId ?? '无'}）：主机可能已完成安装或升级，'
              '已停止自动重试；请返回并刷新已安装列表后再决定。';
        });
        return;
      }
      // 确认门 token 是一次性的，失败后要重新 prepare 才能再提交。
      try {
        final fresh = await widget.service.prepare(
          appId: _prepare.appId,
          draftId: _prepare.draftId,
        );
        if (!mounted) return;
        // 重新 prepare 不能把用户已经关掉的权限悄悄恢复成默认值：
        // 按 permission 键保留旧决策，只补新增项、删已消失项。
        final previous = Map<String, bool>.from(_grants);
        final keys = <String>{
          for (final item in fresh.permissions) item.permission,
        };
        final next = <String, bool>{
          for (final entry in previous.entries)
            if (keys.contains(entry.key)) entry.key: entry.value,
        };
        for (final item in fresh.permissions) {
          next.putIfAbsent(item.permission, () => item.initiallyAllowed);
        }
        setState(() {
          _prepare = fresh;
          _grants = next;
          _needsPrepare = false;
          _prepareError = null;
        });
      } catch (error) {
        // 重新准备也失败时保留 _needsPrepare=true 并展示原因，页面提供
        // 「重新准备」按钮，不会静默失效或拿已消费的 token 反复撞墙。
        final code = error is MiniAppInstallException ? error.code : 'E_OFFLINE';
        final message =
            error is MiniAppInstallException ? error.message : '$error';
        setState(() => _prepareError = '$code: $message');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _retryPrepare() async {
    if (_busy || _unknownOutcome) return;
    setState(() => _busy = true);
    try {
      final fresh = await widget.service.prepare(
        appId: widget.prepare.appId,
        draftId: widget.prepare.draftId,
      );
      if (!mounted) return;
      final previous = Map<String, bool>.from(_grants);
      final keys = <String>{for (final item in fresh.permissions) item.permission};
      final next = <String, bool>{
        for (final entry in previous.entries)
          if (keys.contains(entry.key)) entry.key: entry.value,
      };
      for (final item in fresh.permissions) {
        next.putIfAbsent(item.permission, () => item.initiallyAllowed);
      }
      setState(() {
        _prepare = fresh;
        _grants = next;
        _needsPrepare = false;
        _prepareError = null;
      });
    } catch (error) {
      if (!mounted) return;
      final code = error is MiniAppInstallException ? error.code : 'E_OFFLINE';
      final message =
          error is MiniAppInstallException ? error.message : '$error';
      setState(() => _prepareError = '$code: $message');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      key: const Key('miniapp-install-confirm'),
      appBar: AppBar(title: Text(l10n.miniapp_installConfirm)),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    _prepare.name.isEmpty ? _prepare.appId : _prepare.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  Text('${l10n.miniapp_version} ${_prepare.version}'
                      '${_prepare.upgrade ? ' · ${l10n.miniapp_installUpgrade}' : ''}'),
                  const SizedBox(height: 6),
                  Text(l10n.miniapp_installTrust),
                  const SizedBox(height: 6),
                  Text(
                    l10n.miniapp_installNoShare,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (_prepare.warnings.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    for (final warning in _prepare.warnings)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text('${warning['message'] ?? ''}',
                            style: Theme.of(context).textTheme.bodySmall),
                      ),
                  ],
                  const Divider(height: 24),
                  Text(l10n.miniapp_installPermissions,
                      style: Theme.of(context).textTheme.titleMedium),
                  for (final item in _prepare.permissions)
                    SwitchListTile(
                      key: Key('miniapp-permission-${item.permission}'),
                      value: _grants[item.permission] ?? false,
                      title: Text(item.permission),
                      subtitle: Text(
                        item.persistent
                            ? l10n.miniapp_resident
                            : (item.scope.isEmpty
                                ? item.capability
                                : item.scope),
                      ),
                      onChanged: _busy
                          ? null
                          : (value) => setState(
                              () => _grants[item.permission] = value),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_prepareError != null)
                    Padding(
                      key: const Key('miniapp-install-prepare-error'),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _prepareError!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  FilledButton(
                    key: const Key('miniapp-install-submit'),
                    onPressed: _busy || _unknownOutcome
                        ? null
                        : (_needsPrepare ? _retryPrepare : _submit),
                    child: Text(_busy
                        ? l10n.miniapp_installing
                        : (_needsPrepare
                            ? l10n.miniapp_installConfirm
                            : (_prepare.upgrade
                                ? l10n.miniapp_installUpgrade
                                : l10n.miniapp_installToDevice))),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

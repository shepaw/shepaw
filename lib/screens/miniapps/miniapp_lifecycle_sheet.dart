/// P2-E1-7 应用生命周期面板（独立可复用 widget）。
///
/// 仍走 `install` op 的 `rollback.prepare` / `rollback` phase 与既有
/// `uninstall` / `install.prepare` / `install.commit`，不新增管理 op。
/// 主机是唯一确认门：卸载 / 回滚 / 升级提交前都由 `detail()` /
/// `rollbackPrepare()` / `prepareUpgrade()` 现取主机签发的一次性
/// `approval_token`，UI 不生成、不缓存结论、不复用已消费的令牌。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../peer/models/app_frames.dart';
import '../../services/miniapp/miniapp_install_models.dart';
import '../../services/miniapp/miniapp_install_service.dart';

/// 主机错误码的可读文案。错误码本身也保留在文案里，便于排障时对照日志。
String miniAppLifecycleErrorMessage(Object? error) {
  if (error is! MiniAppInstallException) return '$error';
  final hint = switch (error.code) {
    kAppErrorDataMigrationMissing =>
      'dataVersion 增大但包里没有 actions.migrate；升级已取消，旧版本与旧数据保持不变。',
    'E_DATA_SNAPSHOT_MISSING' => '找不到目标版本对应的数据快照，回滚已取消；主机不会切换版本。',
    kAppErrorAppNotInstalled => '应用已卸载或停用，请刷新列表后再试。',
    kAppErrorApprovalRequired => '主机确认令牌无效或已被消费；已重新申请新令牌，请再次确认。',
    _ => '操作未完成，请按主机提示处理后重试。',
  };
  final detail = error.message.trim();
  return '${error.code}：$hint${detail.isEmpty ? '' : '（$detail）'}';
}

/// 「我的应用」页的接入助手：先用 `get` 的原始回包补 previous_version /
/// 快照状态（主机没给也不阻断），再弹面板。入口接线由主会话完成。
Future<void> showMiniAppLifecycleSheet({
  required BuildContext context,
  required MiniAppInstallService service,
  required MiniAppInstalledApp app,
  String? draftId,
  Map<String, bool>? grants,
  VoidCallback? onChanged,
}) async {
  var info = MiniAppLifecycleInfo.fromInstalledApp(app);
  try {
    final fresh = await service.lifecycleInfo(app.appId);
    info = fresh.installedVersion.isEmpty ? fresh.withDetail(app) : fresh;
  } catch (_) {
    // get 失败不阻断面板：列表里已有的版本 / dataVersion 仍可展示。
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => MiniAppLifecycleSheet(
      service: service,
      appId: app.appId,
      info: info,
      draftId: draftId,
      grants: grants,
      onChanged: onChanged,
    ),
  );
}

/// 底部面板 / 独立页面都可直接使用；成功时调 [onChanged] 让宿主刷新列表。
class MiniAppLifecycleSheet extends StatefulWidget {
  const MiniAppLifecycleSheet({
    super.key,
    required this.service,
    required this.appId,
    required this.info,
    this.draftId,
    this.grants,
    this.onChanged,
  });

  final MiniAppInstallService service;
  final String appId;
  final MiniAppLifecycleInfo info;

  /// 自装升级要用草稿 ID 冻结新包；真实入口从开发态传入。
  final String? draftId;

  /// 升级 commit 的逐项授权；不传时用 prepare 回包的默认决策。
  final Map<String, bool>? grants;
  final VoidCallback? onChanged;

  @override
  State<MiniAppLifecycleSheet> createState() => _MiniAppLifecycleSheetState();
}

enum _LifecycleAction { none, upgrade, uninstall, rollback }

class _MiniAppLifecycleSheetState extends State<MiniAppLifecycleSheet> {
  late MiniAppLifecycleInfo _info;
  _LifecycleAction _action = _LifecycleAction.none;

  /// 只保存主机签发、尚未被消费的令牌；确认时马上清空，失败绝不复用。
  String _approvalToken = '';
  MiniAppInstallPrepare? _upgradePreview;
  bool _busy = false;
  bool _minting = false;
  bool _needsToken = false;
  String? _error;
  String? _status;

  bool get _locked => _busy || _minting;

  String get _draftId =>
      (widget.draftId ?? '').isNotEmpty ? widget.draftId! : _info.draftId;

  @override
  void initState() {
    super.initState();
    _info = widget.info;
  }

  @override
  void didUpdateWidget(MiniAppLifecycleSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.info != widget.info && _action == _LifecycleAction.none) {
      _info = widget.info;
    }
  }

  Future<void> _select(_LifecycleAction action) async {
    if (_locked) return;
    // list 行没有本机草稿 id：没有草稿就不能跑自装升级的 install.prepare，
    // 与其发出一个必被主机拒的帧，不如在这里明确禁用并提示。
    if (action == _LifecycleAction.upgrade && _draftId.isEmpty) {
      setState(() => _status = '本机没有该应用的草稿，无法检查更新；请先在开发工具里打开草稿。');
      return;
    }
    if (action == _LifecycleAction.rollback && !_info.hasPreviousVersion) {
      return;
    }
    setState(() {
      _action = action;
      _approvalToken = '';
      _upgradePreview = null;
      _needsToken = false;
      _error = null;
      _status = null;
    });
    await _refreshToken(action);
  }

  /// 按动作向主机现取一枚令牌。失败时清空令牌并禁用确认，直到补签成功；
  /// [preserveError] 用于「提交失败后自动补签」——要保留原始失败原因。
  Future<void> _refreshToken(
    _LifecycleAction action, {
    bool preserveError = false,
  }) async {
    if (action == _LifecycleAction.none || !mounted) return;
    setState(() {
      _minting = true;
      if (!preserveError) _error = null;
    });
    try {
      var token = '';
      switch (action) {
        case _LifecycleAction.upgrade:
          final prepared = await widget.service.prepareUpgrade(
            appId: widget.appId,
            draftId: _draftId,
          );
          token = prepared.approvalToken;
          if (mounted) setState(() => _upgradePreview = prepared);
          break;
        case _LifecycleAction.uninstall:
          final detail = await widget.service.detail(widget.appId);
          token = detail.approvalToken;
          if (mounted) setState(() => _info = _info.withDetail(detail));
          break;
        case _LifecycleAction.rollback:
          final prepared = await widget.service.rollbackPrepare(
            appId: widget.appId,
          );
          token = prepared.approvalToken;
          if (mounted && prepared.targetVersion.isNotEmpty) {
            setState(
              () => _info = _info.withPreviousVersion(prepared.targetVersion),
            );
          }
          break;
        case _LifecycleAction.none:
          return;
      }
      if (token.trim().isEmpty) {
        throw const MiniAppInstallException(
          kAppErrorApprovalRequired,
          '主机没有签发确认令牌',
        );
      }
      if (!mounted) return;
      setState(() {
        _approvalToken = token;
        _needsToken = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _approvalToken = '';
        _needsToken = true;
        // preserveError：提交失败后的自动补签不能把主机原来的错误码
        // （例如 E_DATA_MIGRATION_MISSING）覆盖成补签失败的原因。
        if (!preserveError) {
          _error = miniAppLifecycleErrorMessage(error);
        } else {
          _error ??= miniAppLifecycleErrorMessage(error);
          _status = '补签确认令牌失败，请重试';
        }
      });
    } finally {
      if (mounted) setState(() => _minting = false);
    }
  }

  Future<void> _onConfirmPressed() async {
    if (_locked || _action == _LifecycleAction.none) return;
    if (_needsToken || _approvalToken.isEmpty) {
      // 没有未消费的主机令牌时只补签，绝不拿自造/已消费的令牌去提交。
      await _refreshToken(_action);
      return;
    }
    await _confirm();
  }

  Future<void> _confirm() async {
    final token = _approvalToken;
    // 一次即焚：提交前就把本地令牌作废，失败路径不会复用。
    setState(() {
      _busy = true;
      _approvalToken = '';
      _error = null;
      _status = null;
    });
    try {
      switch (_action) {
        case _LifecycleAction.upgrade:
          await widget.service.commit(
            approvalToken: token,
            grants: widget.grants ??
                _upgradePreview?.defaultGrants() ??
                const <String, bool>{},
          );
          break;
        case _LifecycleAction.uninstall:
          await widget.service.uninstall(
            appId: widget.appId,
            approvalToken: token,
          );
          break;
        case _LifecycleAction.rollback:
          await widget.service.rollback(
            appId: widget.appId,
            approvalToken: token,
          );
          break;
        case _LifecycleAction.none:
          return;
      }
      if (!mounted) return;
      setState(() {
        _action = _LifecycleAction.none;
        _upgradePreview = null;
        _status = '操作已完成，列表将刷新';
      });
      widget.onChanged?.call();
    } catch (error) {
      if (!mounted) return;
      MiniAppInstallException? unknownError;
      if (error is MiniAppInstallException && error.isUnknownOutcome) {
        unknownError = error;
      }
      setState(() {
        _approvalToken = '';
        _upgradePreview = null;
        if (unknownError != null) {
          // D15：回包丢失时主机可能已经切换版本 / 跑完迁移。此时绝不自动
          // 补签再提交（会重复迁移或装出多余版本）；只提示刷新列表。
          _action = _LifecycleAction.none;
          _needsToken = false;
          _error = '结果未知（${unknownError.code}，request_id='
              '${unknownError.requestId ?? '无'}）：主机可能已完成操作，'
              '未自动重签令牌；请刷新列表后重新打开面板。';
          _status = '请刷新列表后再操作';
        } else {
          _needsToken = true;
          _error = miniAppLifecycleErrorMessage(error);
        }
      });
      if (unknownError != null) {
        widget.onChanged?.call();
        return;
      }
      // 主机确认令牌一次即焚：失败后重新取一枚才允许再次确认。
      await _refreshToken(_action, preserveError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _confirmLabel() {
    if (_needsToken) return '重新获取确认令牌';
    return switch (_action) {
      _LifecycleAction.none => '请先选择操作',
      _LifecycleAction.upgrade => '确认升级',
      _LifecycleAction.uninstall => '确认卸载',
      _LifecycleAction.rollback => '确认回滚',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text('应用生命周期', style: theme.textTheme.titleLarge),
                ),
                if (_locked)
                  const Text(
                    '处理中…',
                    key: Key('miniapp-lifecycle-busy'),
                    style: TextStyle(fontSize: 12),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '应用：${_info.appId.isEmpty ? widget.appId : _info.appId}',
              key: const Key('miniapp-lifecycle-app-id'),
            ),
            Text(
              '当前版本：${_info.installedVersion.isEmpty ? '未知' : _info.installedVersion}',
              key: const Key('miniapp-lifecycle-version'),
            ),
            if (_info.hasPreviousVersion)
              Text(
                '上一版本：${_info.previousVersion}',
                key: const Key('miniapp-lifecycle-previous-version'),
              ),
            Text(
              'dataVersion：${_info.dataVersion}',
              key: const Key('miniapp-lifecycle-data-version'),
            ),
            Text(
              _info.snapshotLabel,
              key: const Key('miniapp-lifecycle-snapshot'),
            ),
            const SizedBox(height: 10),
            const Text(
              '升级会做 dataVersion 迁移 / 快照：主机先落数据快照，再执行 '
              'actions.migrate，成功后原子切换 active_snapshot_id 与版本；'
              '失败会恢复旧数据、不删旧会话。',
              key: Key('miniapp-lifecycle-migration-hint'),
            ),
            const SizedBox(height: 6),
            const Text(
              '卸载 / 回滚 / 升级提交都使用主机签发的一次性确认令牌；'
              '失败会自动重新取令牌，UI 不生成令牌。',
              style: TextStyle(fontSize: 12),
            ),
            if (_upgradePreview != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                '检查更新：${_upgradePreview!.version}'
                '${_upgradePreview!.isUpgrade ? ' · 升级' : ''}'
                ' · previous_version ${_upgradePreview!.previousVersion ?? '无'}'
                ' · dataVersion ${_upgradePreview!.installedDataVersion} → '
                '${_upgradePreview!.dataVersion}',
                key: const Key('miniapp-lifecycle-upgrade-preview'),
              ),
              for (final warning in _upgradePreview!.migrationWarnings)
                Text(
                  '${warning['message'] ?? ''}',
                  style: theme.textTheme.bodySmall,
                ),
            ],
            if (_error != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                _error!,
                key: const Key('miniapp-lifecycle-error'),
                style: TextStyle(color: theme.colorScheme.error, fontSize: 12),
              ),
            ],
            if (_status != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                _status!,
                key: const Key('miniapp-lifecycle-status'),
                style: const TextStyle(fontSize: 12),
              ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton(
                  key: const Key('miniapp-lifecycle-upgrade'),
                  onPressed: _locked || _draftId.isEmpty
                      ? null
                      : () => unawaited(_select(_LifecycleAction.upgrade)),
                  child: const Text('检查更新'),
                ),
                OutlinedButton(
                  key: const Key('miniapp-lifecycle-uninstall'),
                  onPressed: _locked
                      ? null
                      : () => unawaited(_select(_LifecycleAction.uninstall)),
                  child: const Text('卸载'),
                ),
                OutlinedButton(
                  key: const Key('miniapp-lifecycle-rollback'),
                  onPressed: _locked || !_info.hasPreviousVersion
                      ? null
                      : () => unawaited(_select(_LifecycleAction.rollback)),
                  child: const Text('回滚到上一版本'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            FilledButton(
              key: const Key('miniapp-lifecycle-confirm'),
              onPressed: _locked || _action == _LifecycleAction.none
                  ? null
                  : () => unawaited(_onConfirmPressed()),
              child: Text(_confirmLabel()),
            ),
          ],
        ),
      ),
    );
  }
}

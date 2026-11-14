import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/update_model.dart';
import '../service_locator.dart';
import '../services/logger_service.dart';
import '../services/notification_service.dart';
import '../services/update_notification_service.dart';
import '../services/update_secure_download.dart';
import '../services/update_service.dart';
import '../services/update_signature.dart';
import '../widgets/update_settings_badge.dart';
import 'update_download_dialog.dart';

/// 「已下载待安装」对话框的用户意图。
/// [dismiss] 仅由强制态在「pending 已失效 / 护栏拒绝 / 重下载已完成」时返回，
/// 表示可以安全关闭这个过时的强制框（此时没有可被绕过的强制更新）。
enum UpdatePendingAction { later, open, installed, clear, dismiss }

/// 已下载待安装 / 待引导的对话框。抽成独立 Widget 便于对强制态的
/// [PopScope] / 屏障行为写回归用例（N2）。
class UpdatePendingDialog extends StatelessWidget {
  const UpdatePendingDialog({
    super.key,
    required this.pending,
    required this.verified,
    required this.mandatory,
    this.onOpen,
  });

  final UpdatePending pending;
  final bool verified;
  final bool mandatory;

  /// 强制态下动作按钮不直接 pop（PopScope 拦不住显式 Navigator.pop）。
  /// 回调返回 `true` 表示 pending 已失效或已重新下载完成，允许显式关闭这个
  /// 过时对话框；返回 `false` 则保持强制框。
  final Future<bool> Function()? onOpen;

  static Future<UpdatePendingAction?> show(
    BuildContext context, {
    required UpdatePending pending,
    required bool verified,
    required bool mandatory,
    Future<bool> Function()? onOpen,
  }) =>
      showDialog<UpdatePendingAction>(
        context: context,
        barrierDismissible: !mandatory,
        builder: (ctx) => UpdatePendingDialog(
          pending: pending,
          verified: verified,
          mandatory: mandatory,
          onOpen: onOpen,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final zh = l10n.localeName.toLowerCase().startsWith('zh');
    final theme = Theme.of(context);
    final guidance = UpdateGuidance.forCapability(
      pending.capability,
      l10n.localeName,
      filePath: pending.path,
      downloadUrl: pending.downloadUrl,
    );
    return PopScope(
      canPop: !mandatory,
      child: AlertDialog(
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(verified ? Icons.system_update : Icons.error_outline, size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                verified
                    ? l10n.update_pendingInstallTitle
                    : l10n.update_downloadFailed,
                style: theme.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.update_pendingInstallBody(pending.fullVersion)),
              const SizedBox(height: 12),
              SelectableText(
                verified
                    ? guidance
                    : (zh
                        ? '安装前重校验失败，文件可能已损坏。pending 记录保留，可重新下载后再试。'
                        : 'Re-validation failed; the file may be corrupted. The pending record is kept so you can retry the download.'),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
        // 高1：强制态只保留一个动作按钮，默认绝不 pop（PopScope 拦不住显式
        // Navigator.pop）。低4：非强制 + 校验失败时主按钮直接返回 clear。
        actions: [
          if (!mandatory) ...[
            TextButton(
              onPressed: () =>
                  Navigator.of(context).pop(UpdatePendingAction.later),
              child: Text(l10n.update_action_installLater),
            ),
            if (verified)
              TextButton(
                onPressed: () =>
                    Navigator.of(context).pop(UpdatePendingAction.installed),
                child: Text(zh ? '已完成安装' : "I've installed it"),
              ),
          ],
          FilledButton.icon(
            onPressed: mandatory
                ? () async {
                    final mayClose = await onOpen?.call() ?? false;
                    if (mayClose && context.mounted) {
                      Navigator.of(context).pop(UpdatePendingAction.dismiss);
                    }
                  }
                : () => Navigator.of(context).pop(
                      verified
                          ? UpdatePendingAction.open
                          : UpdatePendingAction.clear,
                    ),
            icon: Icon(verified ? Icons.open_in_new : Icons.download, size: 18),
            label: Text(
              !verified
                  ? (zh ? '重新下载' : 'Re-download')
                  : pending.capability == UpdateCapability.install
                      ? l10n.update_action_installNow
                      : (zh ? '打开/查看' : 'Open / View'),
            ),
          ),
        ],
      ),
    );
  }
}

/// [UpdateDialog.show] 的返回值。
///
/// 只有下载校验完成并登记 pending（或商店地址成功打开）才算「真正进入安装流程」；
/// 调用方据此决定后续动作，强制更新对话框也只在这时才允许关闭。
class UpdateDialogResult {
  const UpdateDialogResult({
    required this.info,
    required this.enteredInstallFlow,
    this.filePath,
    this.storeUrl,
  });

  final UpdateInfo info;
  final bool enteredInstallFlow;
  final String? filePath;
  final String? storeUrl;
}

/// 更新对话框（应用内提示）。
///
/// 所有平台共用**一条**下载路径：[UpdateDownloadDialog] →
/// [UpdateSecureDownload]；iOS 走商店。跳过 / 拒绝 / 稍后统一写入
/// `update_decision`。强制更新用 [PopScope] 拦截系统返回。
class UpdateDialog extends StatelessWidget {
  final UpdateInfo updateInfo;
  final String currentVersion;

  /// 统一用 `UpdateCheckResult.isMandatory` / 恢复结果里的 mandatory，
  /// 不再由 `info.isMandatory` 单独推导（会丢 forceUpgrade）。
  final bool mandatory;

  /// 仅供测试注入下载实现；生产缺省走 [UpdateSecureDownload]。
  final UpdateSecureDownload? downloads;

  const UpdateDialog({
    super.key,
    required this.updateInfo,
    required this.currentVersion,
    this.mandatory = false,
    this.downloads,
  });

  bool get _mandatory => mandatory;

  static Future<UpdateDialogResult?> show(
    BuildContext context, {
    required UpdateInfo updateInfo,
    required String currentVersion,
    bool mandatory = false,
    UpdateSecureDownload? downloads,
  }) async {
    return showDialog<UpdateDialogResult?>(
      context: context,
      barrierDismissible: !mandatory,
      builder: (_) => UpdateDialog(
        updateInfo: updateInfo,
        currentVersion: currentVersion,
        mandatory: mandatory,
        downloads: downloads,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final zh = l10n.localeName.toLowerCase().startsWith('zh');
    final minCli = updateInfo.minCliVersion;

    return PopScope(
      canPop: !_mandatory,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(
              _mandatory ? Icons.system_update : Icons.system_update_alt,
              color: _mandatory ? colorScheme.error : colorScheme.primary,
              size: 24,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _mandatory
                    ? l10n.update_mandatoryTitle
                    : l10n.update_available,
                style: theme.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.update_availableVersion(
                  '${updateInfo.version}+${updateInfo.buildNumber}',
                ),
                style: theme.textTheme.bodyLarge
                    ?.copyWith(fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.update_currentVersion(currentVersion),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: Colors.grey[600]),
              ),
              if (_mandatory) ...[
                const SizedBox(height: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer.withAlpha(77),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    l10n.update_mandatoryMessage(updateInfo.version),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: colorScheme.error),
                  ),
                ),
              ],
              if (minCli != null && minCli.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  zh
                      ? '需要 CLI 版本 ≥ $minCli，请确保内置 CLI 已同步。'
                      : 'Requires CLI >= $minCli; make sure the bundled CLI is in sync.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ],
              if (updateInfo.description.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  l10n.update_releaseNotes,
                  style: theme.textTheme.labelLarge
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Container(
                  constraints: const BoxConstraints(maxHeight: 140),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest
                        .withAlpha(102),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      updateInfo.description,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        actions: [
          if (!_mandatory) ...[
            TextButton(
              onPressed: () => _recordDecision(
                context,
                UpdateUserDecision.decline,
                cancelNotification: true,
              ),
              child: Text(
                l10n.update_action_decline,
                style: TextStyle(color: colorScheme.error),
              ),
            ),
            TextButton(
              onPressed: () =>
                  _recordDecision(context, UpdateUserDecision.snooze),
              child: Text(l10n.update_remindLater),
            ),
            TextButton(
              onPressed: () =>
                  _recordDecision(context, UpdateUserDecision.skip),
              child: Text(l10n.update_skipVersion),
            ),
          ],
          FilledButton.icon(
            onPressed: () => _handleDownload(context),
            icon: const Icon(Icons.download, size: 18),
            label: Text(
              updateInfo.capability == UpdateCapability.store
                  ? (zh ? '前往商店' : 'Open Store')
                  : l10n.update_downloadNow,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _recordDecision(
    BuildContext context,
    UpdateUserDecision decision, {
    bool cancelNotification = false,
  }) async {
    final service = getIt<UpdateService>();
    switch (decision) {
      case UpdateUserDecision.skip:
        await service.skipVersion(updateInfo.fullVersion);
        break;
      case UpdateUserDecision.decline:
        await service.declineVersion(updateInfo.fullVersion);
        break;
      case UpdateUserDecision.snooze:
        await service.snoozeVersion(updateInfo.fullVersion);
        break;
    }
    if (cancelNotification) {
      await NotificationService()
          .cancelNotification(UpdateNotificationService.notifIdAvailable);
    }
    if (context.mounted) Navigator.of(context).pop();
  }

  /// 唯一的下载入口；iOS 短路到商店。
  ///
  /// 下载结果以返回值交给调用方；**只有**真正进入安装流程（pending 已落盘 /
  /// 商店已打开）才 pop 外层对话框。下载失败、取消、URL 不安全时强制框必须留着。
  Future<UpdateDialogResult?> _handleDownload(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final logger = LoggerService();

    if (updateInfo.capability == UpdateCapability.store) {
      // 商店地址不走下载 URL 白名单；由 openStore 走独立商店白名单。
      final opened =
          await getIt<UpdateNotificationService>().routeIosStore(updateInfo);
      if (!opened) {
        logger.warning('Rejected/failed iOS store URL', tag: 'UpdateDialog');
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.update_cannotOpenUrl('(unsafe store)'))),
          );
        }
        return null;
      }
      // N11：强制更新不能因为「打开了商店」就关掉对话框——用户可能立刻返回，
      // 版本并没有变化。保留强制框直到版本变化（下次启动由 clearPendingIfInstalled
      // 处理）或用户明确完成安装。
      if (_mandatory) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context).localeName
                        .toLowerCase()
                        .startsWith('zh')
                    ? '请在 App Store 完成更新后再继续使用。'
                    : 'Finish the update in the App Store before continuing.',
              ),
              duration: const Duration(seconds: 8),
            ),
          );
        }
        return null;
      }
      final result = UpdateDialogResult(
        info: updateInfo,
        enteredInstallFlow: true,
        storeUrl: updateInfo.downloadUrl,
      );
      if (context.mounted) Navigator.of(context).pop(result);
      return result;
    }

    if (!isAllowedUpdateUrl(updateInfo.downloadUrl)) {
      logger.warning('Rejected non-allowlisted update download URL',
          tag: 'UpdateDialog');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.update_cannotOpenUrl('(unsafe URL)'))),
        );
      }
      return null;
    }

    final readyTitle = l10n.update_notification_readyTitle;
    final readyBody = l10n.update_notification_readyBody(updateInfo.version);
    if (!context.mounted) return null;
    final outcome = await showDialog<UpdateDownloadOutcome>(
      context: context,
      barrierDismissible: false,
      builder: (_) => UpdateDownloadDialog(
        updateInfo: updateInfo,
        readyTitle: readyTitle,
        readyBody: readyBody,
        downloads: downloads,
      ),
    );
    if (outcome == null || !outcome.verified) {
      // 这里绝不能无条件 pop：早期实现会把外层强制框一起关掉，一次返回键即可绕过。
      return null;
    }
    final result = UpdateDialogResult(
      info: updateInfo,
      enteredInstallFlow: true,
      filePath: outcome.filePath,
    );
    if (context.mounted) Navigator.of(context).pop(result);
    return result;
  }
}

/// 检查更新状态枚举
enum _CheckState {
  idle,
  checking,
  upToDate,
  updateAvailable,
  downloaded,
  failed,
}

/// "检查更新" ListTile 组件（设置页 / 检查行共用）
class CheckForUpdatesListTile extends StatefulWidget {
  const CheckForUpdatesListTile({super.key});

  @override
  State<CheckForUpdatesListTile> createState() =>
      _CheckForUpdatesListTileState();
}

class _CheckForUpdatesListTileState extends State<CheckForUpdatesListTile> {
  _CheckState _state = _CheckState.idle;
  String? _latestVersion;
  String? _checkUrl;

  @override
  void initState() {
    super.initState();
    _loadCheckUrl();
    getIt<UpdateService>().addListener(_loadCheckUrl);
  }

  @override
  void dispose() {
    getIt<UpdateService>().removeListener(_loadCheckUrl);
    super.dispose();
  }

  Future<void> _loadCheckUrl() async {
    // 展示的就是实际请求地址（resolveCheckUri 的结果）。
    final url = await getIt<UpdateService>().getCheckUpdateUrl();
    if (mounted) setState(() => _checkUrl = url);
  }

  Future<void> _editCheckUrl() async {
    if (_state == _CheckState.checking) return;
    final l10n = AppLocalizations.of(context);
    final service = getIt<UpdateService>();
    final baseUrl = await service.getCheckUpdateBaseUrl();
    final controller = TextEditingController(text: baseUrl);
    final hasCustom = await service.hasCustomCheckUpdateBaseUrl();
    if (!mounted) return;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        String? errorText;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final zh = l10n.localeName.toLowerCase().startsWith('zh');
            return AlertDialog(
              title: Text(l10n.update_checkDomainTitle),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: controller,
                      decoration: InputDecoration(
                        hintText: l10n.update_checkDomainHint,
                        errorText: errorText,
                        border: const OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      autofocus: true,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      zh
                          ? '只允许 HTTPS + 白名单域名（release.shepaw.com / github.com / GitHub 资产域名）'
                          : 'HTTPS only, allowlisted hosts (release.shepaw.com / github.com / GitHub asset hosts)',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      l10n.update_checkUrlFixedPath(UpdateService.checkEndpoint),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                    ),
                    if (hasCustom) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () {
                            controller.text = UpdateService.defaultBaseUrl;
                            setDialogState(() => errorText = null);
                          },
                          child: Text(l10n.update_checkUrlReset),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: Text(l10n.common_cancel),
                ),
                FilledButton(
                  onPressed: () {
                    final validated =
                        service.validateCheckUpdateBaseUrl(controller.text);
                    if (validated == null) {
                      setDialogState(
                        () => errorText = l10n.update_checkDomainInvalid,
                      );
                      return;
                    }
                    Navigator.of(ctx).pop(true);
                  },
                  child: Text(l10n.common_save),
                ),
              ],
            );
          },
        );
      },
    );

    if (saved == true) {
      final validated = service.validateCheckUpdateBaseUrl(controller.text);
      if (validated != null) {
        final isDefault = validated == UpdateService.defaultBaseUrl;
        await service.setCustomCheckUpdateBaseUrl(isDefault ? null : validated);
        await _loadCheckUrl();
      }
    }
    controller.dispose();
  }

  Future<void> _check() async {
    if (_state == _CheckState.checking) return;

    final service = getIt<UpdateService>();
    await service.dismissCheckUpdateNewBadge();

    setState(() {
      _state = _CheckState.checking;
      _latestVersion = null;
    });

    // force=true 自己绕过节流与决策抑制，不再 clearSkippedVersion()。
    final result = await service.checkForUpdate(force: true);

    if (!mounted) return;

    if (result.error != null && !result.hasUpdate) {
      setState(() => _state = _CheckState.failed);
      return;
    }

    if (result.pending != null) {
      // 已下载并校验通过：交给 pending 流程，不再展示第二个下载入口。
      setState(() {
        _state = _CheckState.downloaded;
        _latestVersion = result.pending!.fullVersion;
      });
      await getIt<UpdateNotificationService>().checkPending();
      return;
    }

    if (result.hasUpdate && result.updateInfo != null) {
      setState(() {
        _state = _CheckState.updateAvailable;
        _latestVersion = result.updateInfo!.fullVersion;
      });
      final currentVersion = await service.getCurrentVersion();
      if (mounted) {
        final dialogResult = await UpdateDialog.show(
          context,
          updateInfo: result.updateInfo!,
          currentVersion: currentVersion.fullVersionString,
          mandatory: result.isMandatory,
        );
        if (dialogResult?.enteredInstallFlow == true) {
          await getIt<UpdateNotificationService>().checkPending();
        }
        if (mounted) setState(() => _state = _CheckState.idle);
      }
    } else {
      setState(() => _state = _CheckState.upToDate);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    Widget trailing;
    String? subtitle;

    switch (_state) {
      case _CheckState.checking:
        trailing = SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: colorScheme.primary,
          ),
        );
        subtitle = _checkUrl != null
            ? l10n.update_checkingFromUrl(_checkUrl!)
            : l10n.update_checking;
        break;
      case _CheckState.upToDate:
        trailing = Icon(Icons.check_circle, color: Colors.green[600], size: 22);
        subtitle = l10n.settings_checkForUpdatesSub;
        break;
      case _CheckState.updateAvailable:
        trailing = Icon(Icons.new_releases, color: colorScheme.primary, size: 22);
        subtitle = _latestVersion != null
            ? l10n.update_availableVersion(_latestVersion!)
            : l10n.update_available;
        break;
      case _CheckState.downloaded:
        trailing = Icon(Icons.check_circle, color: Colors.green[600], size: 22);
        subtitle = _latestVersion != null
            ? l10n.update_pendingInstallBody(_latestVersion!)
            : l10n.update_downloadCompleted;
        break;
      case _CheckState.failed:
        trailing = Icon(Icons.error_outline, color: colorScheme.error, size: 22);
        subtitle = l10n.update_checkFailed;
        break;
      case _CheckState.idle:
        trailing = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.edit_outlined, size: 20),
              tooltip: l10n.update_editCheckDomain,
              visualDensity: VisualDensity.compact,
              onPressed: _editCheckUrl,
            ),
            const Icon(Icons.chevron_right),
          ],
        );
        subtitle = _checkUrl != null
            ? l10n.update_checkUrlSub(_checkUrl!)
            : l10n.settings_checkForUpdatesSub;
        break;
    }

    return ListenableBuilder(
      listenable: getIt<UpdateService>(),
      builder: (context, _) {
        final showNewBadge = getIt<UpdateService>().showCheckUpdateNewBadge;

        return ListTile(
          leading: const Icon(Icons.system_update_alt),
          title: Row(
            children: [
              Text(l10n.settings_checkForUpdates),
              if (showNewBadge) ...[
                const SizedBox(width: 8),
                UpdateNewBadge(label: l10n.settings_checkForUpdatesNew),
              ],
            ],
          ),
          subtitle: Text(
            subtitle ?? '',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: trailing,
          onTap: _state == _CheckState.checking ? null : _check,
        );
      },
    );
  }
}

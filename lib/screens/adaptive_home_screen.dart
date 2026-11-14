import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/update_model.dart';
import '../service_locator.dart';
import '../services/logger_service.dart';
import '../services/notification_service.dart';
import '../services/update_notification_service.dart';
import '../services/update_secure_download.dart';
import '../services/update_service.dart';
import '../utils/layout_utils.dart';
import '../widgets/update_dialog.dart';
import 'desktop_home_screen.dart';
import 'mobile_home_shell.dart';

/// Routes to either [DesktopHomeScreen] (split-panel) or [MobileHomeShell]
/// (bottom-bar tabs) based on platform and window width. Rebuilds automatically
/// on window resize via [MediaQuery].
///
/// 启动后台任务顺序：加载徽章 → 显式申请通知权限 → **检查更新** → 处理 pending。
class AdaptiveHomeScreen extends StatefulWidget {
  const AdaptiveHomeScreen({super.key});

  @override
  State<AdaptiveHomeScreen> createState() => _AdaptiveHomeScreenState();
}

/// 高2：store 恢复请求是否需要先展示带 PopScope 的强制框。
/// 抽成纯函数便于单测「通知恢复路径不丢 mandatory」。
bool requiresMandatoryStoreDialog(UpdateNavRequest request) =>
    request.target == UpdateNavTarget.store &&
    request.mandatory &&
    request.info != null;

/// 高1：下载/商店流程真正落地后，是否需要把 pending 交给 UI 请求。
/// 抽成纯函数让「通知恢复路径」与「在线检查路径」共用同一交接口径。
bool shouldRouteToPending(UpdateDialogResult? result) =>
    result?.enteredInstallFlow == true;

class _AdaptiveHomeScreenState extends State<AdaptiveHomeScreen> {
  final LoggerService _logger = LoggerService();
  String? _shownPromptThisBoot;

  /// N5：一次只处理一个 nav 请求；队列里的下一条等当前对话框结束后再取，
  /// 避免冷启动 available 被 pending 覆盖、或叠出两层对话框。
  bool _handlingRequest = false;

  /// N2：冷却期直接返回 pending 时的强制标记（来自 UpdateCheckResult.isMandatory）。
  bool _pendingMandatory = false;

  @override
  void initState() {
    super.initState();
    _logger.info('AdaptiveHomeScreen initState', tag: 'HomeBoot');
    getIt<UpdateNotificationService>().requests.addListener(_onNavRequest);
    // 延迟到第一帧渲染完成后再检查，避免阻塞 UI 初始化。
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _logger.info('postFrame: start background tasks', tag: 'HomeBoot');
      try {
        await getIt<UpdateService>().loadBadgeState();
        await NotificationService().requestPermission();
        // 1. 先检查更新（含强制更新的应用内对话框）。
        if (mounted) await _checkForUpdates();
        // 2. 再处理 pending（只发 UI 请求，不 await showDialog）。
        await _handlePending();
        // 3. 冷启动早于监听器挂载的 notification payload 兜底请求。
        // ValueNotifier 保留最后一次值，这里主动消费一次。
        if (mounted) _onNavRequest();
        _logger.info('postFrame: all background tasks done', tag: 'HomeBoot');
      } catch (e, stack) {
        _logger.error(
          'postFrame background tasks failed',
          tag: 'HomeBoot',
          error: e,
          stackTrace: stack,
        );
      }
    });
  }

  @override
  void dispose() {
    getIt<UpdateNotificationService>().requests.removeListener(_onNavRequest);
    super.dispose();
  }

  Future<void> _handlePending() async {
    final service = getIt<UpdateNotificationService>();
    final current = await getIt<UpdateService>().getCurrentVersion();
    // 升级完成后清掉旧 pending，避免再弹一次。
    await service.clearPendingIfInstalled(current);
    await service.checkPending();
  }

  Future<void> _checkForUpdates() async {
    final l10n = AppLocalizations.of(context);
    final service = getIt<UpdateService>();
    final notifier = getIt<UpdateNotificationService>();
    _logger.info('checkForUpdate starting', tag: 'HomeBoot');
    final result = await service.checkForUpdate();
    _logger.info(
      'checkForUpdate done: hasUpdate=${result.hasUpdate}, '
      'yanked=${result.yanked}, error=${result.error}',
      tag: 'HomeBoot',
    );

    if (result.yanked) {
      await NotificationService()
          .cancelNotification(UpdateNotificationService.notifIdAvailable);
      await NotificationService()
          .cancelNotification(UpdateNotificationService.notifIdReady);
      await getIt<UpdateSecureDownload>().clearPending();
    }

    if (!result.hasUpdate || result.updateInfo == null) {
      if (result.pending != null) {
        // N2：pending 阶段强制态仍在；由紧随其后的 _handlePending() 展示
        // 带 PopScope 的强制「待安装」框，不再发 9001、不再弹第二个下载入口。
        _pendingMandatory = result.isMandatory;
        _logger.info(
          'Cooldown routed to verified pending ${result.pending!.fullVersion} '
          '(mandatory=$_pendingMandatory)',
          tag: 'HomeBoot',
        );
      }
      return;
    }
    final info = result.updateInfo!;
    final mandatory = result.isMandatory;

    // 通知只是补充；强制更新必须走应用内对话框 + PopScope。
    await notifier.notifyUpdateAvailable(
      info,
      title: l10n.update_notification_availableTitle(info.version),
      body: l10n.update_notification_availableBody,
      mandatory: mandatory,
    );

    if (!mounted) return;
    if (await service.shouldShowInAppPrompt(
      info.fullVersion,
      mandatory: mandatory,
    )) {
      final current = await service.getCurrentVersion();
      if (!mounted) return;
      _shownPromptThisBoot = info.fullVersion;
      await UpdateDialog.show(
        context,
        updateInfo: info,
        currentVersion: current.fullVersionString,
        mandatory: mandatory,
      );
      // 低5：启动路径不在这里 checkPending()，统一由 postFrame 的
      // _handlePending() 驱动，避免一次成功下载连弹两次「待安装」框；
      // 队列侧还有按指纹去重兜底。
      await service.markInAppPrompted(info.fullVersion);
    }
    if (result.minCliVersion != null && mounted) {
      _logger.info(
        'Manifest requires minCliVersion=${result.minCliVersion}',
        tag: 'HomeBoot',
      );
    }
  }

  /// 通知点击 / 冷启动恢复的 UI 请求；不阻塞启动检查。
  void _onNavRequest() {
    if (_handlingRequest || !mounted) return;
    final request = getIt<UpdateNotificationService>().requests.value;
    if (request == null) return;
    _handlingRequest = true;
    getIt<UpdateNotificationService>().consumeRequest();
    unawaited(_drainRequest(request));
  }

  /// 中2：无论成功、抛异常还是对话框被卡住，`finally` 都复位
  /// `_handlingRequest` 并清掉队列去重指纹，避免后续 nav 请求永久排队。
  Future<void> _drainRequest(UpdateNavRequest request) async {
    try {
      await _handleRequest(request);
    } catch (e, stack) {
      _logger.error('Update nav request failed',
          tag: 'HomeBoot', error: e, stackTrace: stack);
    } finally {
      _handlingRequest = false;
      getIt<UpdateNotificationService>().markRequestHandled();
      if (mounted) _onNavRequest();
    }
  }

  Future<void> _handleRequest(UpdateNavRequest request) async {
    switch (request.target) {
      case UpdateNavTarget.available:
        final info = request.info;
        if (info == null || !mounted) return;
        // _checkForUpdates 已经为同一版本弹过，就不要叠第二层对话框。
        if (_shownPromptThisBoot == info.fullVersion) return;
        final service = getIt<UpdateService>();
        if (!await service.shouldShowInAppPrompt(
          info.fullVersion,
          mandatory: request.mandatory,
        )) {
          return;
        }
        final current = await service.getCurrentVersion();
        if (!mounted) return;
        _shownPromptThisBoot = info.fullVersion;
        final dialogResult = await UpdateDialog.show(
          context,
          updateInfo: info,
          currentVersion: current.fullVersionString,
          mandatory: request.mandatory,
        );
        // 高1：通知/冷启动恢复弹的强制框下载成功后，本会话也必须把
        // pending 交给 UI，否则用户能一直用旧版本到下次启动。
        if (shouldRouteToPending(dialogResult)) {
          unawaited(getIt<UpdateNotificationService>().checkPending());
        }
        await service.markInAppPrompted(info.fullVersion);
        break;
      case UpdateNavTarget.pending:
        final pending = request.pending;
        if (pending == null || !mounted) return;
        await _showPendingDialog(
          pending,
          request.verified,
          mandatory: request.mandatory || _pendingMandatory,
        );
        _pendingMandatory = false;
        break;
      case UpdateNavTarget.store:
        final url = request.storeUrl;
        // 高2：强制 store 恢复必须先展示带 PopScope 的强制框，不能只 openStore
        // 让用户从 App Store 返回后继续用旧版；在线检查路径也是这个口径。
        final info = request.info;
        if (requiresMandatoryStoreDialog(request) &&
            mounted &&
            _shownPromptThisBoot != info!.fullVersion) {
          _shownPromptThisBoot = info!.fullVersion;
          final current = await getIt<UpdateService>().getCurrentVersion();
          if (mounted) {
            unawaited(UpdateDialog.show(
              context,
              updateInfo: info,
              currentVersion: current.fullVersionString,
              mandatory: true,
            ));
          }
        }
        if (url != null) {
          unawaited(getIt<UpdateNotificationService>().openStore(url));
        }
        break;
    }
  }

  Future<void> _showPendingDialog(
    UpdatePending pending,
    bool verified, {
    required bool mandatory,
  }) async {
    final l10n = AppLocalizations.of(context);
    final zh = l10n.localeName.toLowerCase().startsWith('zh');
    final guidance = UpdateGuidance.forCapability(
      pending.capability,
      l10n.localeName,
      filePath: pending.path,
      downloadUrl: pending.downloadUrl,
    );

    final notifier = getIt<UpdateNotificationService>();
    final action = await UpdatePendingDialog.show(
      context,
      pending: pending,
      verified: verified,
      mandatory: mandatory,
      onOpen: mandatory
          ? () async {
              // 中2：返回值表示「这个过时的强制框能否安全关闭」。
              if (!verified) {
                final manifest = pending.manifest;
                await getIt<UpdateSecureDownload>().clearPending();
                if (manifest == null) {
                  // 无效 pending 已清，没有任何可绕过的强制更新。
                  if (mounted) unawaited(notifier.checkPending());
                  return true;
                }
                final restored =
                    await getIt<UpdateService>().restoreUpdate(manifest);
                if (!restored.accepted || restored.info == null) {
                  // 护栏拒绝（过期/撤回/回滚）也绝不能把会话卡死。
                  if (mounted) unawaited(notifier.checkPending());
                  return true;
                }
                if (!mounted) return true;
                final current =
                    await getIt<UpdateService>().getCurrentVersion();
                if (!mounted) return true;
                final dialogResult = await UpdateDialog.show(
                  context,
                  updateInfo: restored.info!,
                  currentVersion: current.fullVersionString,
                  mandatory: true,
                );
                final downloaded = shouldRouteToPending(dialogResult);
                if (downloaded && mounted) {
                  unawaited(notifier.checkPending());
                }
                // 重下载成功后关闭这个 verified=false 的旧框，由
                // checkPending() 驱动一个按最新 verified 重建的框。
                return downloaded;
              }
              final ok = await notifier.performPlatformAction(pending);
              if (ok) await notifier.confirmSuccess();
              if (mounted) unawaited(notifier.checkPending());
              return false;
            }
          : null,
    );

    if (action == null ||
        action == UpdatePendingAction.later ||
        action == UpdatePendingAction.dismiss) {
      return; // 稍后 / 已失效：不再重复驱动旧框
    }
    if (action == UpdatePendingAction.clear) {
      // 中4：清记录后必须重跑完整决策护栏（yanked/expiry/seq/rollout/URL/
      // platform/版本），不能只验签就重新下载。
      final manifest = pending.manifest;
      await getIt<UpdateSecureDownload>().clearPending();
      if (manifest == null || !mounted) return;
      final restored = await getIt<UpdateService>().restoreUpdate(manifest);
      if (!restored.accepted || restored.info == null) {
        if (mounted) unawaited(notifier.checkPending());
        return;
      }
      final info = restored.info!;
      final current = await getIt<UpdateService>().getCurrentVersion();
      if (!mounted) return;
      final dialogResult = await UpdateDialog.show(
        context,
        updateInfo: info,
        currentVersion: current.fullVersionString,
        mandatory: mandatory,
      );
      if (shouldRouteToPending(dialogResult)) {
        unawaited(notifier.checkPending());
      }
      return;
    }
    if (action == UpdatePendingAction.installed) {
      // 高1：版本没变时 confirmInstalled 拒绝清 pending，必须把框留着。
      final cleared = await notifier.confirmInstalled();
      if (!cleared && mounted) {
        await _showPendingDialog(pending, verified, mandatory: mandatory);
      }
      return;
    }
    final ok = await notifier.performPlatformAction(pending);
    if (ok) {
      // 平台动作成功只更新通知/指引；pending 保留到版本变化或用户明确确认。
      await notifier.confirmSuccess();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(guidance), duration: const Duration(seconds: 8)),
        );
      }
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            zh
                ? '未能打开更新文件，pending 已保留，可稍后重试。'
                : 'Could not open the update file. Pending record kept for retry.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final desktop = LayoutUtils.isDesktopLayout(context);
    return desktop ? const DesktopHomeScreen() : const MobileHomeShell();
  }
}

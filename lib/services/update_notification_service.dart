import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:open_file/open_file.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/update_model.dart';
import '../service_locator.dart';
import 'logger_service.dart';
import 'notification_service.dart';
import 'update_secure_download.dart';
import 'update_service.dart';
import 'update_signature.dart';

/// 通知点击 / 冷启动恢复后交给 UI 层的跳转请求。
enum UpdateNavTarget { available, pending, store }

class UpdateNavRequest {
  const UpdateNavRequest({
    required this.target,
    this.info,
    this.pending,
    this.storeUrl,
    this.verified = true,
    this.mandatory = false,
  });

  final UpdateNavTarget target;
  final UpdateInfo? info;
  final UpdatePending? pending;
  final String? storeUrl;
  final bool verified;

  /// 统一的强制标记：来自 UpdateCheckResult.isMandatory 或恢复路径重算的结果，
  /// **不再**从 UpdateInfo.isMandatory 单独取（会丢 forceUpgrade）。
  final bool mandatory;

  static UpdateNavRequest availableRequest(
    UpdateInfo info, {
    required bool mandatory,
  }) =>
      UpdateNavRequest(
        target: UpdateNavTarget.available,
        info: info,
        mandatory: mandatory,
      );

  static UpdateNavRequest pendingRequest(
    UpdatePending pending, {
    required bool verified,
    required bool mandatory,
  }) =>
      UpdateNavRequest(
        target: UpdateNavTarget.pending,
        pending: pending,
        verified: verified,
        mandatory: mandatory,
      );

  /// iOS 商店目标的生产者：通知恢复时由签名清单里的 storeUrl 生成。
  /// 带上 [info] 让 UI 在强制更新时能弹出带 PopScope 的对话框（高2）。
  static UpdateNavRequest storeRequest(
    String storeUrl, {
    required UpdateInfo info,
    required bool mandatory,
  }) =>
      UpdateNavRequest(
        target: UpdateNavTarget.store,
        info: info,
        storeUrl: storeUrl,
        mandatory: mandatory,
      );
}

/// 更新通知的薄封装。
///
/// 下载、校验、pending 全部走 [UpdateSecureDownload]；本类只负责通知、
/// 平台能力表（MANIFEST_V2.md §4）与 UI 跳转请求。它不持有 NavigatorKey，
/// 也不直接 `showDialog`：UI 层订阅 [requests] 自行决定怎么展示。
class UpdateNotificationService {
  static final UpdateNotificationService _instance =
      UpdateNotificationService._internal();
  factory UpdateNotificationService() => _instance;
  UpdateNotificationService._internal();

  static const int notifIdAvailable = UpdateSecureDownload.notifIdAvailable;
  static const int notifIdReady = UpdateSecureDownload.notifIdReady;
  static const String prefNotificationPayloadKey =
      UpdateSecureDownload.notificationPayloadKey;
  static const String prefStoreUrlKey = UpdateSecureDownload.storeUrlKey;
  static const String _payloadMandatoryKey = 'mandatory';

  /// 低5/中2：队列上限，防止重复 checkPending() 无限追加。
  static const int maxQueuedRequests = 8;

  final LoggerService _logger = LoggerService();
  UpdateSecureDownload _downloads = UpdateSecureDownload();

  /// N5：事件队列。`requests.value` 始终指向队首未消费请求，冷启动的
  /// `availableRequest` 不会被紧随其后的 `pendingRequest` 覆盖。
  final Queue<UpdateNavRequest> _queue = Queue<UpdateNavRequest>();
  final ValueNotifier<UpdateNavRequest?> requests =
      ValueNotifier<UpdateNavRequest?>(null);

  /// 当前正被 UI 处理的请求指纹；用于把「对话框还开着时重复 checkPending()」
  /// 合并掉，避免关掉第一个立刻弹第二个（低5）。
  String? _activeRequestKey;

  bool _initialized = false;

  /// 请求指纹：同一 target / 版本 / verified / mandatory 视为同一事件。
  static String requestKey(UpdateNavRequest request) {
    final version = request.info?.fullVersion ??
        request.pending?.fullVersion ??
        request.storeUrl ??
        '';
    return '${request.target.name}|$version|${request.verified}|${request.mandatory}';
  }

  /// 仅供测试注入带测试公钥 / 临时目录的下载实现。
  @visibleForTesting
  void configureForTesting(UpdateSecureDownload downloads) {
    _downloads = downloads;
  }

  void init() {
    if (_initialized) return;
    _initialized = true;
    NotificationService().addNotificationTapHandler(_handleNotificationTap);
    _logger.info('initialized (notification + UI routing only)',
        tag: 'UpdateNotification');
  }

  void _publish() {
    final next = _queue.isEmpty ? null : _queue.first;
    // 队首没变就不要通知，否则 consume 会递归把队列一次性清空。
    if (identical(requests.value, next)) return;
    requests.value = next;
  }

  /// 只消费一条；下一条随即成为队首。记下指纹供去重使用。
  void consumeRequest() {
    if (_queue.isNotEmpty) {
      _activeRequestKey = requestKey(_queue.removeFirst());
    }
    _publish();
  }

  /// UI 处理完一个请求后调用（含异常路径），清掉去重指纹。
  void markRequestHandled() => _activeRequestKey = null;

  /// 仅供单元测试重置单例内存态（不影响 SharedPreferences）。
  @visibleForTesting
  void resetForTesting() {
    _queue.clear();
    _activeRequestKey = null;
    requests.value = null;
  }

  /// N1：撤回版本必须把 payload、storeUrl、内存里的请求队列和两条通知一起清掉，
  /// 否则旧版本会从通知恢复路径复活并驱动强制下载。
  static Future<void> clearPayloadForYanked() async {
    await UpdateSecureDownload.clearNotificationPayload(
      includeStoreUrl: true,
      includeReady: true,
    );
    _instance._queue.clear();
    _instance._activeRequestKey = null;
    _instance.requests.value = null;
  }

  // ==================== 通知 ====================

  /// 检测到新版本：持久化 payload 并发送系统通知。
  ///
  /// [mandatory] 必须来自 `UpdateCheckResult.isMandatory`（含 forceUpgrade）。
  /// [title] / [body] 由 UI 层提前从 l10n 取出（本类不碰 BuildContext）。
  Future<void> notifyUpdateAvailable(
    UpdateInfo info, {
    required String title,
    required String body,
    required bool mandatory,
  }) async {
    if (await getIt<UpdateService>().isDecisionSuppressed(
      info.fullVersion,
      mandatory: mandatory,
    )) {
      _logger.info(
        'Version ${info.fullVersion} suppressed by update_decision',
        tag: 'UpdateNotification',
      );
      return;
    }
    await _saveNotificationPayload(info, mandatory: mandatory);
    // iOS：把签名清单里的商店地址真正持久化下来。
    if (info.capability == UpdateCapability.store &&
        isAllowedStoreUrl(info.downloadUrl)) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefStoreUrlKey, info.downloadUrl);
    }
    await NotificationService().showNotification(
      id: notifIdAvailable,
      title: title,
      body: body,
      payload: 'update_available',
    );
  }

  /// 下载完成后发「已就绪」通知（pending 已由下载服务写好）。
  Future<void> notifyReady(
    UpdatePending pending, {
    required String title,
    required String body,
  }) async {
    await NotificationService().cancelNotification(notifIdAvailable);
    await NotificationService().showNotification(
      id: notifIdReady,
      title: title,
      body: body,
      payload: 'update_ready',
    );
    _logger.info('Ready notification sent for ${pending.fullVersion}',
        tag: 'UpdateNotification');
  }

  // ==================== 冷启动恢复 ====================

  Future<void> restoreFromLaunchDetails() async {
    final details =
        await NotificationService().getNotificationAppLaunchDetails();
    final payload = details?.payload;
    if (payload == 'update_ready') {
      final restored = await checkPending();
      if (!restored) {
        await NotificationService().cancelNotification(notifIdReady);
      }
      return;
    }
    if (payload == 'update_available' || payload == null) {
      final restored = await _restoreAvailable(oneShot: payload == null);
      if (!restored && payload == null) {
        _logger.debug(
          'No launch details and no usable update payload',
          tag: 'UpdateNotification',
        );
      }
      return;
    }
    _logger.debug('Ignoring unrelated launch payload: $payload',
        tag: 'UpdateNotification');
  }

  /// 一次性消费 payload 时也撤下 9001，避免点击通知变成空操作。
  Future<void> _consumePayload(SharedPreferences prefs) async {
    await prefs.remove(prefNotificationPayloadKey);
    await NotificationService().cancelNotification(notifIdAvailable);
  }

  Future<bool> _restoreAvailable({required bool oneShot}) async {
    final raw = await _readNotificationPayload();
    final prefs = await SharedPreferences.getInstance();
    if (raw == null) {
      if (oneShot) await _consumePayload(prefs);
      return false;
    }
    // 恢复不是「读出来就信」：验签 + seq/platform/arch/URL/rollout +
    // expiry/yanked + 版本比较 + 重算强制标记由 UpdateService.restoreUpdate 完成。
    UpdateRestoreResult restored;
    try {
      restored = await getIt<UpdateService>().restoreUpdate(raw);
    } catch (e) {
      _logger.warning('Update payload restore failed: $e',
          tag: 'UpdateNotification');
      await _consumePayload(prefs);
      return false;
    }
    if (!restored.accepted) {
      await _consumePayload(prefs);
      if (restored.reason == UpdateRejectionReason.yanked) {
        await _downloads.clearPending();
        await clearPayloadForYanked();
      }
      _logger.warning(
        'Dropped unusable notification payload: ${restored.reason?.name} '
        '${restored.detail ?? ''}',
        tag: 'UpdateNotification',
      );
      return false;
    }
    final info = restored.info!;
    if (await getIt<UpdateService>().isDecisionSuppressed(
      info.fullVersion,
      mandatory: restored.mandatory,
    )) {
      if (oneShot) await _consumePayload(prefs);
      return false;
    }
    if (info.capability == UpdateCapability.store) {
      if (!isAllowedStoreUrl(info.downloadUrl)) {
        await _consumePayload(prefs);
        return false;
      }
      // 高2：普通冷启动（payload == null）不能在用户毫无交互时直接拉起商店。
      // 强制更新仍要发请求，但由 UI 先展示带 PopScope 的强制框。
      final autoLaunchAllowed =
          !oneShot || restored.mandatory;
      if (autoLaunchAllowed) {
        _emit(UpdateNavRequest.storeRequest(
          info.downloadUrl,
          info: info,
          mandatory: restored.mandatory,
        ));
      }
    } else {
      _emit(UpdateNavRequest.availableRequest(
        info,
        mandatory: restored.mandatory,
      ));
    }
    if (oneShot) await _consumePayload(prefs);
    return true;
  }

  void _emit(UpdateNavRequest request) {
    final key = requestKey(request);
    // 低5：同一次下载/同一次 checkPending 被驱动两次时只保留一条；
    // 当前正在显示的对话框也参与去重。
    if (key == _activeRequestKey ||
        _queue.any((queued) => requestKey(queued) == key)) {
      _logger.debug('Duplicate UI request dropped: $key',
          tag: 'UpdateNotification');
      return;
    }
    _queue.add(request);
    while (_queue.length > maxQueuedRequests) {
      _queue.removeFirst();
    }
    _publish();
    _logger.info('UI request ${request.target.name} (queued=${_queue.length})',
        tag: 'UpdateNotification');
  }

  void _handleNotificationTap(String? payload) {
    if (payload == null) return;
    _logger.info('Notification tapped: $payload',
        tag: 'UpdateNotification');
    if (payload == 'update_available') {
      unawaited(_restoreAvailable(oneShot: false));
    } else if (payload == 'update_ready') {
      unawaited(checkPending());
    }
  }

  // ==================== pending（非阻塞） ====================

  /// 检查待处理包：只读盘 + 重校验 + 发 UI 请求，**不 await showDialog**。
  /// 返回是否还有有效 pending；没有时顺手撤下 9002。
  Future<bool> checkPending() async {
    final pending = await _downloads.readPending();
    if (pending == null) {
      await NotificationService().cancelNotification(notifIdReady);
      return false;
    }
    final verified = await _downloads.revalidate(pending);
    final mandatory = await _pendingMandatory(pending);
    _logger.info(
      'Pending ${pending.fullVersion} verified=$verified mandatory=$mandatory '
      'at ${pending.path}',
      tag: 'UpdateNotification',
    );
    _emit(UpdateNavRequest.pendingRequest(
      pending,
      verified: verified,
      mandatory: mandatory,
    ));
    return true;
  }

  /// N2：从随 pending 持久化的签名清单里重算强制标记（不信任 pending 里的
  /// 布尔字段）。签名不过则不强制。
  Future<bool> _pendingMandatory(UpdatePending pending) async {
    final manifest = pending.manifest;
    if (manifest == null) return false;
    final verification = await verifyManifestDetailed(
      manifest,
      publicKeyHex: _downloads.publicKeyHex,
    );
    if (!verification.accepted) return false;
    final UpdateInfo info;
    try {
      info = UpdateInfo.fromJson(manifest);
    } on FormatException {
      return false;
    }
    // 中2：已撤回 / 已过期的清单不再是「强制」，否则会弹出一个只有
    // 「重新下载」且护栏必然拒绝的死锁强制框。
    if (info.yanked ||
        await UpdateSecureDownload.isYankedVersion(info) ||
        info.isExpiredAt(DateTime.now())) {
      return false;
    }
    VersionInfo current;
    try {
      current = await getIt<UpdateService>().getCurrentVersion();
    } catch (_) {
      return info.isMandatory;
    }
    return UpdateCheckResult.isMandatoryFor(
      info,
      forceUpgrade: UpdateService.forceUpgradeFor(info, current),
    );
  }

  /// 升级完成（版本号已变化）后清 pending。
  Future<bool> clearPendingIfInstalled(VersionInfo current) =>
      _downloads.clearPendingIfInstalled(current);

  // ==================== 平台能力表（§4） ====================

  /// Windows / Linux 的 `download` 能力要在文件管理器中显示下载物；
  /// 返回 `[executable, ...args]`，纯函数便于单测，不在这里执行下载物。
  static List<String>? revealFileCommand(String platform, String filePath) {
    if (filePath.isEmpty) return null;
    return switch (platform) {
      'windows' => <String>['explorer', '/select,${filePath.replaceAll('/', '\\')}'],
      'macos' => <String>['open', '-R', filePath],
      'linux' => <String>['xdg-open', File(filePath).parent.path],
      _ => null,
    };
  }

  Future<bool> performPlatformAction(UpdatePending pending) async {
    if (!await _downloads.revalidate(pending)) {
      _logger.warning('Refusing to open unverified pending file',
          tag: 'UpdateNotification');
      return false;
    }
    try {
      switch (pending.capability) {
        case UpdateCapability.install:
          if (!Platform.isAndroid) return false;
          final result = await OpenFile.open(pending.path);
          return result.type == ResultType.done;
        case UpdateCapability.guide:
          if (!Platform.isMacOS) return false;
          final result =
              await Process.run('open', ['-R', pending.path]);
          return result.exitCode == 0;
        case UpdateCapability.download:
          final platform = Platform.isWindows
              ? 'windows'
              : Platform.isLinux
                  ? 'linux'
                  : Platform.isMacOS
                      ? 'macos'
                      : '';
          final command = revealFileCommand(platform, pending.path);
          if (command != null) {
            final result =
                await Process.run(command.first, command.sublist(1));
            if (result.exitCode == 0) return true;
          }
          if (isAllowedUpdateUrl(pending.downloadUrl)) {
            return await launchUrl(
              Uri.parse(pending.downloadUrl),
              mode: LaunchMode.externalApplication,
            );
          }
          return false;
        case UpdateCapability.store:
          return openStore(pending.downloadUrl);
        case UpdateCapability.none:
          return false;
      }
    } catch (e, stack) {
      _logger.error(
        'Platform action ${pending.capability.wireName} failed',
        tag: 'UpdateNotification',
        error: e,
        stackTrace: stack,
      );
      return false;
    }
  }

  /// 平台动作成功只更新通知与指引，**不清 pending**。
  Future<void> confirmSuccess() async {
    await NotificationService().cancelNotification(notifIdAvailable);
    _logger.info(
      'Platform action succeeded; pending kept until version change or explicit confirmation',
      tag: 'UpdateNotification',
    );
  }

  /// 用户明确点「已完成安装」。高1：必须确认**版本真的变了**才能清 pending，
  /// 否则点一下按钮就抹掉唯一一份已下载包，6h 冷却内既无 pending 又无缓存，
  /// 强制更新被彻底绕过。返回 false 时调用方必须保留/重显强制框。
  /// 中3：清 pending 时同时清空内存队列，避免排队的第二层对话框继续弹出。
  Future<bool> confirmInstalled() async {
    final pending = await _downloads.readPending();
    if (pending == null) {
      await clearPayloadForYanked();
      return true;
    }
    final VersionInfo target;
    try {
      target = VersionInfo.parse(pending.fullVersion);
    } on FormatException {
      return false;
    }
    final VersionInfo current;
    try {
      current = await getIt<UpdateService>().getCurrentVersion();
    } catch (e) {
      _logger.warning('Cannot confirm install without current version: $e',
          tag: 'UpdateNotification');
      return false;
    }
    if (current.compareTo(target) < 0) {
      _logger.warning(
        'Install confirmation rejected: current=$current < pending=$target',
        tag: 'UpdateNotification',
      );
      return false;
    }
    await _downloads.clearPending();
    await clearPayloadForYanked();
    _logger.info('Version changed to $current, pending cleared',
        tag: 'UpdateNotification');
    return true;
  }

  /// iOS：短路到商店；只接受独立白名单里的商店地址并持久化真正的 storeUrl。
  Future<bool> openStore(String storeUrl) async {
    if (!isAllowedStoreUrl(storeUrl)) {
      _logger.warning('Rejected unsafe store URL: $storeUrl',
          tag: 'UpdateNotification');
      return false;
    }
    final uri = Uri.parse(storeUrl);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefStoreUrlKey, storeUrl);
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      _logger.warning('launchUrl failed: $e', tag: 'UpdateNotification');
      return false;
    }
  }

  Future<String?> readStoreUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(prefStoreUrlKey);
  }

  /// 通知点击后 UI 层可以用它直接跳商店。N11：只用当前签名清单里的
  /// storeUrl，不回退到没有版本绑定的陈旧 `prefStoreUrlKey`。
  Future<bool> routeIosStore(UpdateInfo info) async {
    if (!isAllowedStoreUrl(info.downloadUrl)) return false;
    return openStore(info.downloadUrl);
  }

  // ==================== SharedPreferences ====================

  Future<void> _saveNotificationPayload(
    UpdateInfo info, {
    required bool mandatory,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      prefNotificationPayloadKey,
      jsonEncode(<String, dynamic>{
        'info': info.toJson(),
        // 只作展示/诊断提示；恢复时会用 getCurrentVersion() 重算，绝不信任它。
        _payloadMandatoryKey: mandatory,
      }),
    );
  }

  /// 返回清单原始 JSON（兼容旧版直接写 info.toJson() 的 payload）。
  /// 以 SharedPreferences 为唯一权威：任何服务清掉该键后立即失效，
  /// 不再保留可能被漏清的内存副本（N1）。
  Future<Map<String, dynamic>?> _readNotificationPayload() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(prefNotificationPayloadKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final inner = decoded['info'];
      return inner is Map
          ? Map<String, dynamic>.from(inner)
          : decoded;
    } catch (e) {
      _logger.warning('Malformed notification payload: $e',
          tag: 'UpdateNotification');
      await prefs.remove(prefNotificationPayloadKey);
      return null;
    }
  }
}

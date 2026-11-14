import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/update_model.dart';
import 'logger_service.dart';
import 'update_checksum.dart';
import 'update_notification_service.dart';
import 'update_secure_download.dart';
import 'update_signature.dart';

/// 恢复路径（冷却 / 徽章 / 通知 payload）共用的结构化结果。
///
/// 所有恢复点都必须：重新验签 → 重查 expiry / yanked → 与当前版本比较 →
/// 用 [UpdateService.forceUpgradeFor] 重算 minSupportedVersion 推出的强制标记。
/// [mandatory] 是唯一允许传给通知 / 弹窗 / shouldShowInAppPrompt 的强制标记。
class UpdateRestoreResult {
  const UpdateRestoreResult._({
    required this.accepted,
    this.info,
    this.reason,
    this.detail,
    this.forceUpgrade = false,
  });

  final bool accepted;
  final UpdateInfo? info;
  final UpdateRejectionReason? reason;
  final String? detail;
  final bool forceUpgrade;

  bool get mandatory => accepted &&
      UpdateCheckResult.isMandatoryFor(info, forceUpgrade: forceUpgrade);

  factory UpdateRestoreResult.accepted(
    UpdateInfo info, {
    required bool forceUpgrade,
  }) =>
      UpdateRestoreResult._(
        accepted: true,
        info: info,
        forceUpgrade: forceUpgrade,
      );

  factory UpdateRestoreResult.rejected(
    UpdateRejectionReason reason,
    String detail,
  ) =>
      UpdateRestoreResult._(accepted: false, reason: reason, detail: detail);
}

/// 一次清单评估的结构化结果（纯逻辑，方便单测）。
class UpdateEvaluation {
  const UpdateEvaluation._({
    required this.kind,
    this.info,
    this.reason,
    this.detail,
    this.forceUpgrade = false,
  });

  final UpdateEvaluationKind kind;
  final UpdateInfo? info;
  final UpdateRejectionReason? reason;
  final String? detail;
  final bool forceUpgrade;

  bool get accepted => kind == UpdateEvaluationKind.accepted;
  bool get yanked => kind == UpdateEvaluationKind.yanked;

  String? get minCliVersion => info?.minCliVersion;

  factory UpdateEvaluation.accepted(UpdateInfo info, {required bool forceUpgrade}) =>
      UpdateEvaluation._(
        kind: UpdateEvaluationKind.accepted,
        info: info,
        forceUpgrade: forceUpgrade,
      );

  factory UpdateEvaluation.yanked(UpdateInfo info) =>
      UpdateEvaluation._(kind: UpdateEvaluationKind.yanked, info: info);

  factory UpdateEvaluation.rejected(
    UpdateRejectionReason reason,
    String detail,
  ) =>
      UpdateEvaluation._(kind: UpdateEvaluationKind.rejected, reason: reason, detail: detail);
}

enum UpdateEvaluationKind { accepted, rejected, yanked }

/// 一个「仍有效」的 pending + 它的签名清单（安装前已重新验签）。
class _ValidPending {
  const _ValidPending(this.pending, this.info);

  final UpdatePending pending;
  final UpdateInfo info;
}

/// 自动更新服务（清单 v2 决策核心）。
///
/// 请求的是按平台拆分的静态 JSON；**先验签，再做任何版本决策**，护栏顺序严格
/// 遵循 `docs/release/MANIFEST_V2.md` §3：schema → 验签 → platform/arch + URL →
/// expiry → seq → yanked → rollout → minSupportedVersion → version+buildNumber →
/// checksum/fileSize → 安装前重校验（由 [UpdateSecureDownload] 负责）。
///
/// 冷却使用两个真实时间戳（成功 6h / 失败 1h），不再伪造过去时间。
class UpdateService extends ChangeNotifier {
  static final UpdateService _instance = UpdateService._internal();
  factory UpdateService() => _instance;

  UpdateService._internal()
      : _client = http.Client(),
        _nowProvider = null,
        _testPublicKeyHex = kUpdatePublicKeyHex,
        _testPlatform = null,
        _testArch = null,
        _testDirectory = null;

  /// 纯逻辑测试入口：注入版本、HTTP client、时钟、测试公钥与本机平台/下载目录。
  @visibleForTesting
  UpdateService.forTesting({
    VersionInfo? currentVersion,
    http.Client? client,
    DateTime Function()? now,
    String publicKeyHex = kUpdatePublicKeyHex,
    String? platform,
    String? arch,
    Directory? directory,
  })  : _client = client ?? http.Client(),
        _testCurrentVersion = currentVersion,
        _nowProvider = now,
        _testPublicKeyHex = publicKeyHex,
        _testPlatform = platform,
        _testArch = arch,
        _testDirectory = directory;

  static const String _baseUrl = String.fromEnvironment(
    'UPDATE_BASE_URL',
    defaultValue: 'https://release.shepaw.com',
  );
  static const String _checkEndpoint = String.fromEnvironment(
    'UPDATE_CHECK_ENDPOINT',
    defaultValue: '/api/v1/latest-{platform}.json',
  );

  static const String prefLastSuccessTimeKey = 'update_last_success_time';
  static const String prefLastFailureTimeKey = 'update_last_failure_time';
  static const String _prefLegacyLastCheckTimeKey = 'update_last_check_time';
  static const String prefLastSeqKey = 'update_last_seq';
  static const String prefYankedSeqKey = UpdateSecureDownload.yankedSeqKey;
  static const String prefYankedVersionsKey =
      UpdateSecureDownload.yankedVersionsKey;
  static const String prefDecisionKey = 'update_decision';
  static const String prefInstallIdKey = 'update_install_id';
  static const String prefInAppPromptedVersionKey = 'update_in_app_prompted_version';
  static const String _prefCachedUpdateKey = UpdateSecureDownload.cachedInfoKey;
  static const String _prefSettingsBadgeDismissedVersionKey =
      'update_settings_badge_dismissed_version';
  static const String _prefCheckRowBadgeDismissedVersionKey =
      'update_check_row_badge_dismissed_version';
  static const String _prefCustomBaseUrlKey = 'update_custom_base_url';
  static const String _prefLegacyCustomCheckUrlKey = 'update_custom_check_url';
  static const String _prefLegacySkippedVersionKey = 'update_skipped_version';
  static const String _prefLegacyDeclinedVersionKey = 'update_declined_version';

  static const Duration _minCheckInterval = Duration(hours: 6);
  static const Duration _errorRetryInterval = Duration(hours: 1);
  static const Duration _requestTimeout = Duration(seconds: 10);

  /// 安全类拒绝（验签/URL/schema/checksum）走失败冷却；正常的「无更新」走成功冷却。
  static const Set<UpdateRejectionReason> _securityRejections =
      <UpdateRejectionReason>{
    UpdateRejectionReason.schemaVersion,
    UpdateRejectionReason.missingField,
    UpdateRejectionReason.invalidField,
    UpdateRejectionReason.missingSignature,
    UpdateRejectionReason.malformedSignature,
    UpdateRejectionReason.invalidSignature,
    UpdateRejectionReason.invalidPublicKey,
    UpdateRejectionReason.invalidUrl,
    UpdateRejectionReason.invalidFileName,
    UpdateRejectionReason.platformMismatch,
    UpdateRejectionReason.archMismatch,
    UpdateRejectionReason.checksum,
  };

  final LoggerService _logger = LoggerService();
  final http.Client _client;
  final DateTime Function()? _nowProvider;
  final String _testPublicKeyHex;

  PackageInfo? _packageInfo;
  VersionInfo? _testCurrentVersion;
  final String? _testPlatform;
  final String? _testArch;
  final Directory? _testDirectory;
  UpdateInfo? _availableUpdate;
  bool _decisionSuppressed = false;
  String? _settingsBadgeDismissedVersion;
  String? _checkRowBadgeDismissedVersion;
  Future<UpdateCheckResult>? _inFlight;
  bool _inFlightForce = false;
  int _inFlightToken = 0;
  Future<String>? _installIdFuture;

  DateTime _now() => _nowProvider?.call() ?? DateTime.now();

  /// 本机平台 / 架构（测试可注入，生产与 [UpdateService.localPlatform] 同源）。
  String? _localPlatform() => _testPlatform ?? updateLocalPlatform();
  String _localArch() => _testArch ?? updateLocalArch();

  /// 仅供测试：模拟「用户升级完成后重新进入冷却期」。
  @visibleForTesting
  set testCurrentVersion(VersionInfo version) => _testCurrentVersion = version;

  // ==================== 静态工具 ====================

  static String get defaultBaseUrl => _baseUrl;
  static String get checkEndpoint => _checkEndpoint;
  static String get defaultCheckUpdateUrl => '$defaultBaseUrl$_checkEndpoint';

  /// 默认检查地址 + 平台占位符替换 + 版本 query。
  ///
  /// 构造前与构造后都过 [isAllowedUpdateUrl]；自定义域名也必须是 HTTPS 白名单。
  static Uri resolveCheckUri({
    required String baseUrl,
    required String endpoint,
    required String platform,
    required String currentVersion,
    required String buildNumber,
  }) {
    if (!isAllowedUpdateUrl(baseUrl)) {
      throw UpdateRejected(
        UpdateRejectionReason.invalidUrl,
        '更新检查地址不是 HTTPS 白名单 origin: $baseUrl',
      );
    }
    final resolvedEndpoint = endpoint.replaceAll('{platform}', platform);
    final joined = baseUrl.endsWith('/') && resolvedEndpoint.startsWith('/')
        ? '$baseUrl${resolvedEndpoint.substring(1)}'
        : '$baseUrl$resolvedEndpoint';
    final base = Uri.parse(joined);
    final uri = base.replace(
      queryParameters: {
        ...base.queryParameters,
        'platform': platform,
        'currentVersion': currentVersion,
        'buildNumber': buildNumber,
      },
    );
    if (!isAllowedUpdateUrl(uri.toString())) {
      throw UpdateRejected(
        UpdateRejectionReason.invalidUrl,
        '解析后的更新检查地址不在白名单: ${uri.origin}',
      );
    }
    return uri;
  }

  /// 灰度分桶（跨端契约，三端必须一致）：
  /// `sha256(UTF8(installId))` 的**前 4 字节**按**大端 u32**解释后 `% 100`。
  /// 不是前 8 字节 u64、不是小端、不是 hex 字符串取模；改动会使同一批设备
  /// 在 Dart / Rust / Python 上落到不同的桶。固定夹具见
  /// `test/services/update_rollout_test.dart`。
  static int rolloutBucket(String installId) {
    final digest = crypto.sha256.convert(utf8.encode(installId)).bytes;
    var value = 0;
    for (var i = 0; i < 4; i++) {
      value = (value << 8) | digest[i];
    }
    return value % 100;
  }

  /// manifest 的 platform/arch 是否与本机匹配。
  ///
  /// macOS / iOS / Android 的 App 固定 `universal`；Windows / Linux 才按 CPU 架构比。
  static bool platformArchMatches(
    String manifestPlatform,
    String manifestArch,
    String localPlatform,
    String localArch,
  ) =>
      updatePlatformArchMatches(
        manifestPlatform,
        manifestArch,
        localPlatform,
        localArch,
      );

  static String? localPlatform() => updateLocalPlatform();

  static String localArch() => updateLocalArch();

  /// 契约 §3 step 4：expiry 是否过期。解析不了也按过期处理（拒绝优先）。
  static bool isManifestExpired(UpdateInfo info, DateTime now) =>
      info.isExpiredAt(now);

  /// 契约 §3 step 7：本机低于 minSupportedVersion 一律强制升级。
  ///
  /// 恢复路径统一调用它重算，而不是持久化一个「强制」布尔值：
  /// 后者一旦写进缓存 / 通知 payload 就可能与实际签名清单脱节。
  /// 非法 `minSupportedVersion` 由 [UpdateInfo.fromJson] / [validateManifestShape]
  /// 先行拒绝；这里只兜底，不把格式错误吞成「非强制」。
  static bool forceUpgradeFor(UpdateInfo info, VersionInfo current) {
    final minimum = info.minSupportedVersion;
    if (minimum == null || minimum.isEmpty) return false;
    return VersionInfo.parseVersionPart(current.versionString)
        .isLowerThan(VersionInfo.parseVersionPart(minimum));
  }

  static void requireValidMinimumVersion(UpdateInfo info) {
    final minimum = info.minSupportedVersion;
    if (minimum != null && minimum.isNotEmpty && !isValidVersionPart(minimum)) {
      throw FormatException('minSupportedVersion 非法: $minimum');
    }
    final cli = info.minCliVersion;
    if (cli != null && cli.isNotEmpty && !isValidVersionPart(cli)) {
      throw FormatException('minCliVersion 非法: $cli');
    }
  }

  /// 所有恢复点共用的验证入口：验签 → schema/类型 → platform/arch + URL →
  /// expiry → seq → yanked → rollout → minSupportedVersion → 版本比较 →
  /// 重算强制标记（契约 §3 的护栏顺序，与在线检查同口径）。
  ///
  /// `publicKeyHex` 走实例上的测试注入（[UpdateService.forTesting]），
  /// 让通知 / 徽章 / 冷却三条恢复路径与在线检查用同一把密钥。
  Future<UpdateRestoreResult> restoreUpdate(
    Map<String, dynamic> json, {
    DateTime? now,
  }) async {
    final verification = await verifyManifestDetailed(
      json,
      publicKeyHex: _testPublicKeyHex,
    );
    if (!verification.accepted) {
      return UpdateRestoreResult.rejected(
        verification.failure ?? UpdateRejectionReason.invalidSignature,
        verification.detail ?? '验签失败',
      );
    }
    final UpdateInfo info;
    try {
      info = UpdateInfo.fromJson(json);
      requireValidMinimumVersion(info); // N13：非法可选版本按 invalidField 拒绝
    } on FormatException catch (e) {
      return UpdateRestoreResult.rejected(
        UpdateRejectionReason.invalidField,
        e.message,
      );
    }
    final at = now ?? _now();
    final prefs = await SharedPreferences.getInstance();
    // 中5：撤回水位独立于 update_last_seq。同 seq 的幂等撤回不会推进
    // last_seq，只靠抹掉缓存/payload 挡不住已经读入内存或已 emit 的副本。
    final yankedSeq = prefs.getInt(prefYankedSeqKey) ?? 0;
    final yankedVersions =
        prefs.getStringList(prefYankedVersionsKey) ?? const <String>[];
    if (info.yanked ||
        info.seq <= yankedSeq ||
        yankedVersions.contains(info.fullVersion)) {
      return UpdateRestoreResult.rejected(
        UpdateRejectionReason.yanked,
        '恢复的清单 ${info.fullVersion} (seq=${info.seq}) 已被撤回',
      );
    }
    if (isManifestExpired(info, at)) {
      return UpdateRestoreResult.rejected(
        UpdateRejectionReason.expired,
        '清单已于 ${info.expiry} 过期',
      );
    }
    // N1/N3：恢复路径也必须做 platform/arch + URL 白名单，否则 iOS 设备可用
    // 一份合法签名的 macOS 清单把 tar.gz 下载成 pending。
    final platform = _localPlatform();
    final arch = _localArch();
    if (platform == null || info.platform != platform) {
      return UpdateRestoreResult.rejected(
        UpdateRejectionReason.platformMismatch,
        '恢复的清单平台 ${info.platform} 与本机 $platform 不符',
      );
    }
    if (!platformArchMatches(info.platform, info.arch, platform, arch)) {
      return UpdateRestoreResult.rejected(
        UpdateRejectionReason.archMismatch,
        '恢复的清单架构 ${info.arch} 与本机 $arch 不符',
      );
    }
    if (info.capability == UpdateCapability.store) {
      if (!isAllowedStoreUrl(info.downloadUrl)) {
        return UpdateRestoreResult.rejected(
          UpdateRejectionReason.invalidUrl,
          '恢复的 iOS storeUrl 不在商店白名单: ${info.downloadUrl}',
        );
      }
    } else {
      if (!isAllowedUpdateUrl(info.downloadUrl)) {
        return UpdateRestoreResult.rejected(
          UpdateRejectionReason.invalidUrl,
          '恢复的 downloadUrl 不在白名单: ${info.downloadUrl}',
        );
      }
      try {
        sanitizeUpdateFileName(info.downloadUrl, info.version);
      } on UpdateRejected catch (e) {
        return UpdateRestoreResult.rejected(e.reason, e.message);
      }
    }
    final lastSeq = prefs.getInt(prefLastSeqKey) ?? 0;
    // N1：yanked 清单会把 last_seq 推进到更大值；旧 payload 的 seq 更小，
    // 必须拒绝，否则撤回版本会从通知里复活。
    // 用 `>=` 而非严格 `>`：在线检查成功时就会推进 last_seq 到该清单的 seq，
    // 严格 `>` 会让正常的徽章/通知恢复立刻失效。
    if (info.seq < lastSeq) {
      return UpdateRestoreResult.rejected(
        UpdateRejectionReason.seqReplay,
        '恢复的清单 seq=${info.seq} 低于已见最大 seq=$lastSeq',
      );
    }
    final installId = await _getInstallId();
    final bucket = rolloutBucket(installId);
    if (bucket >= info.rollout) {
      return UpdateRestoreResult.rejected(
        UpdateRejectionReason.rollout,
        '恢复的清单未命中 rollout=${info.rollout} (bucket=$bucket)',
      );
    }
    final current = await getCurrentVersion();
    final VersionInfo latest;
    try {
      latest = VersionInfo.parse(info.fullVersion);
    } on FormatException catch (e) {
      return UpdateRestoreResult.rejected(
        UpdateRejectionReason.invalidField,
        e.message,
      );
    }
    if (!current.isLowerThan(latest)) {
      return UpdateRestoreResult.rejected(
        UpdateRejectionReason.versionNotNewer,
        '升级后重启：${info.fullVersion} 不高于本机 $current',
      );
    }
    return UpdateRestoreResult.accepted(
      info,
      forceUpgrade: forceUpgradeFor(info, current),
    );
  }

  /// 契约 §3 的完整护栏（纯逻辑 + 验签，不读写 SharedPreferences）。
  static Future<UpdateEvaluation> evaluateManifest(
    Map<String, dynamic> json, {
    required String platform,
    required String arch,
    required VersionInfo currentVersion,
    required int lastSeq,
    required String installId,
    required DateTime now,
    String publicKeyHex = kUpdatePublicKeyHex,
  }) async {
    // 1 + 2. schema / 类型 / 签名：任何失败都直接拒绝。
    final verification =
        await verifyManifestDetailed(json, publicKeyHex: publicKeyHex);
    if (!verification.accepted) {
      return UpdateEvaluation.rejected(
        verification.failure ?? UpdateRejectionReason.invalidSignature,
        verification.detail ?? '验签失败',
      );
    }

    final UpdateInfo info;
    try {
      info = UpdateInfo.fromJson(json);
      requireValidMinimumVersion(info);
    } on FormatException catch (e) {
      return UpdateEvaluation.rejected(
        UpdateRejectionReason.invalidField,
        e.message,
      );
    }

    // 3. platform / arch。iOS（capability=store）的 downloadUrl 是商店地址，
    // 不走下载 host / 扩展名白名单，改走独立的商店白名单（MANIFEST_V2.md §4）。
    if (info.platform != platform) {
      return UpdateEvaluation.rejected(
        UpdateRejectionReason.platformMismatch,
        '清单平台 ${info.platform} 与本机 $platform 不符',
      );
    }
    if (!platformArchMatches(info.platform, info.arch, platform, arch)) {
      return UpdateEvaluation.rejected(
        UpdateRejectionReason.archMismatch,
        '清单架构 ${info.arch} 与本机 $arch 不符',
      );
    }

    // 中6：`yanked` 进签名载荷，验签通过即可信任，必须排在 URL / expiry / seq
    // **之前**。否则发布方把上一版清单（expiry 已过期 / downloadUrl 无文件名）
    // 原样改 yanked:true 重签时，会返回 expired / invalidFileName，撤回状态
    // 永远不被清理，payload / pending / 9001 / 9002 全部留存。
    // 与 restoreUpdate 的 yanked-first 顺序统一。
    if (info.yanked) return UpdateEvaluation.yanked(info);

    if (info.capability == UpdateCapability.store) {
      if (!isAllowedStoreUrl(info.downloadUrl)) {
        return UpdateEvaluation.rejected(
          UpdateRejectionReason.invalidUrl,
          'iOS storeUrl 不在商店白名单: ${info.downloadUrl}',
        );
      }
    } else {
      if (!isAllowedUpdateUrl(info.downloadUrl)) {
        return UpdateEvaluation.rejected(
          UpdateRejectionReason.invalidUrl,
          'downloadUrl 不是 HTTPS 白名单地址: ${info.downloadUrl}',
        );
      }
      try {
        sanitizeUpdateFileName(info.downloadUrl, info.version);
      } on UpdateRejected catch (e) {
        return UpdateEvaluation.rejected(e.reason, e.message);
      }
    }

    // 4. expiry（ISO8601 UTC）。
    if (info.expiry != null && info.expiry!.isNotEmpty) {
      final expiry = DateTime.tryParse(info.expiry!);
      if (expiry == null) {
        return UpdateEvaluation.rejected(
          UpdateRejectionReason.invalidField,
          'expiry 不是合法 ISO8601: ${info.expiry}',
        );
      }
      if (!now.toUtc().isBefore(expiry.toUtc())) {
        return UpdateEvaluation.rejected(
          UpdateRejectionReason.expired,
          '清单已于 ${info.expiry} 过期',
        );
      }
    }

    // 4. seq 单调：严格大于本机已见最大 seq。
    if (info.seq <= lastSeq) {
      return UpdateEvaluation.rejected(
        UpdateRejectionReason.seqReplay,
        'seq=${info.seq} 不高于已见最大 seq=$lastSeq',
      );
    }

    // 6. rollout 确定性分桶。
    final bucket = rolloutBucket(installId);
    if (bucket >= info.rollout) {
      return UpdateEvaluation.rejected(
        UpdateRejectionReason.rollout,
        '安装 ID 分桶 $bucket 未命中 rollout=${info.rollout}',
      );
    }

    // 7. minSupportedVersion：低于它的客户端视为强制升级（与恢复路径同口径）。
    if (info.minSupportedVersion != null &&
        info.minSupportedVersion!.isNotEmpty) {
      try {
        VersionInfo.parseVersionPart(info.minSupportedVersion!);
      } on FormatException catch (e) {
        return UpdateEvaluation.rejected(
          UpdateRejectionReason.invalidField,
          e.message,
        );
      }
    }
    final forceUpgrade = forceUpgradeFor(info, currentVersion);

    // 8. version + buildNumber 严格比较；同版本不同 build 也算更新。
    final VersionInfo latest;
    try {
      latest = VersionInfo.parse(info.fullVersion);
    } on FormatException catch (e) {
      return UpdateEvaluation.rejected(
        UpdateRejectionReason.invalidField,
        e.message,
      );
    }
    if (!currentVersion.isLowerThan(latest)) {
      return UpdateEvaluation.rejected(
        UpdateRejectionReason.versionNotNewer,
        '清单版本 ${info.fullVersion} 不高于本机 $currentVersion',
      );
    }

    // 9. checksum 必填且为 sha256:；fileSize 必须是正整数。
    try {
      UpdateChecksum.requireValidChecksum(info.checksum);
    } on UpdateRejected catch (e) {
      return UpdateEvaluation.rejected(e.reason, e.message);
    }
    if (info.fileSize <= 0) {
      return UpdateEvaluation.rejected(
        UpdateRejectionReason.invalidField,
        'fileSize 必须为正整数: ${info.fileSize}',
      );
    }

    return UpdateEvaluation.accepted(info, forceUpgrade: forceUpgrade);
  }

  // ==================== 公开 API ====================

  bool get showSettingsRedDot =>
      _availableUpdate != null &&
      !_decisionSuppressed &&
      _settingsBadgeDismissedVersion != _availableUpdate!.fullVersion;

  bool get showCheckUpdateNewBadge =>
      _availableUpdate != null &&
      !_decisionSuppressed &&
      _checkRowBadgeDismissedVersion != _availableUpdate!.fullVersion;

  /// 从本地缓存恢复更新徽章状态（启动时调用）。
  ///
  /// 缓存里只存清单本身；恢复时重新验签 / 查 expiry 与 yanked / 比当前版本，
  /// 并用 [forceUpgradeFor] 重算强制标记——绝不信缓存里的「强制」布尔。
  Future<void> loadBadgeState() async {
    final cached = await _getCachedUpdateInfo();
    _availableUpdate = null;
    _decisionSuppressed = false;
    if (cached != null) {
      UpdateRestoreResult restored;
      try {
        restored = await restoreUpdate(cached.toJson());
      } catch (e) {
        restored = UpdateRestoreResult.rejected(
          UpdateRejectionReason.unknown,
          '徽章恢复失败: $e',
        );
      }
      if (!restored.accepted) {
        await _clearCachedUpdateInfo();
        if (restored.reason == UpdateRejectionReason.yanked) {
          await _clearYankedState();
        }
      } else {
        final info = restored.info!;
        _decisionSuppressed = await isDecisionSuppressed(
          info.fullVersion,
          mandatory: restored.mandatory,
        );
        if (!_decisionSuppressed) _availableUpdate = info;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    _settingsBadgeDismissedVersion =
        prefs.getString(_prefSettingsBadgeDismissedVersionKey);
    _checkRowBadgeDismissedVersion =
        prefs.getString(_prefCheckRowBadgeDismissedVersionKey);
    notifyListeners();
  }

  Future<void> dismissSettingsIconBadge() async {
    if (_availableUpdate == null) return;
    _settingsBadgeDismissedVersion = _availableUpdate!.fullVersion;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefSettingsBadgeDismissedVersionKey,
      _availableUpdate!.fullVersion,
    );
    notifyListeners();
  }

  Future<void> dismissCheckUpdateNewBadge() async {
    if (_availableUpdate == null) return;
    _checkRowBadgeDismissedVersion = _availableUpdate!.fullVersion;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefCheckRowBadgeDismissedVersionKey,
      _availableUpdate!.fullVersion,
    );
    notifyListeners();
  }

  /// 当前生效的检查 URL（展示用；由 [resolveCheckUri] 生成，带版本 query）。
  Future<String> getCheckUpdateUrl() async {
    final baseUrl = await getCheckUpdateBaseUrl();
    final platform = localPlatform() ?? 'unknown';
    final current = await getCurrentVersion();
    return resolveCheckUri(
      baseUrl: baseUrl,
      endpoint: _checkEndpoint,
      platform: platform,
      currentVersion: current.versionString,
      buildNumber: current.buildNumber.toString(),
    ).toString();
  }

  Future<String> getCheckUpdateBaseUrl() async =>
      (await _readCustomBaseUrl()) ?? defaultBaseUrl;

  Future<bool> hasCustomCheckUpdateBaseUrl() async =>
      (await _readCustomBaseUrl()) != null;

  /// 设置自定义更新服务器；null / 空串 / 默认域名表示恢复默认。
  Future<void> setCustomCheckUpdateBaseUrl(String? baseUrl) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = baseUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await prefs.remove(_prefCustomBaseUrlKey);
      await prefs.remove(_prefLegacyCustomCheckUrlKey);
    } else {
      final validated = validateCheckUpdateBaseUrl(trimmed);
      if (validated == null) {
        throw ArgumentError('只允许 HTTPS + host 白名单内的更新服务器');
      }
      if (validated == defaultBaseUrl) {
        await prefs.remove(_prefCustomBaseUrlKey);
      } else {
        await prefs.setString(_prefCustomBaseUrlKey, validated);
      }
      await prefs.remove(_prefLegacyCustomCheckUrlKey);
    }
    await _clearCachedUpdateInfo();
    await _setAvailableUpdate(null);
    // N9/中3：换检查站点时不仅要删 payload，还要清空内存里排队的 UI 请求，
    // 否则旧站点的 available/pending 请求仍会被驱动出第二层对话框。
    await UpdateNotificationService.clearPayloadForYanked();
    await prefs.remove(prefLastSuccessTimeKey);
    await prefs.remove(prefLastFailureTimeKey);
    await prefs.remove(_prefLegacyLastCheckTimeKey);
    notifyListeners();
  }

  /// 校验更新服务器：复用 [isAllowedUpdateUrl] 的完整白名单口径（HTTPS、
  /// 白名单 host、仅默认 443 端口、无 userinfo / 控制字符），并返回规范化
  /// origin。N4：以前只查 host，`:8443` 会被保存下来，随后 resolveCheckUri
  /// 每次都拒绝，把用户推进 1h 失败冷却。
  String? validateCheckUpdateBaseUrl(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return defaultBaseUrl;
    if (trimmed.contains('\n') || trimmed.contains('\r')) return null;
    final withScheme =
        trimmed.contains('://') ? trimmed : 'https://$trimmed';
    if (!isAllowedUpdateUrl(withScheme)) return null;
    final uri = Uri.parse(withScheme);
    return 'https://${uri.host.toLowerCase()}';
  }

  Future<VersionInfo> getCurrentVersion() async {
    final override = _testCurrentVersion;
    if (override != null) return override;
    final info = await _getPackageInfo();
    return VersionInfo.parse('${info.version}+${info.buildNumber}');
  }

  /// 检查更新。同一时刻只跑一个请求；`force:true` 不复用后台非 force 的请求，
  /// 而是等它结束后重新发一次真正的 force（R4#7）。N10：排队等待的 Future
  /// 本身也登记为 in-flight，避免两次 force 各发一次请求、生成两个 installId。
  Future<UpdateCheckResult> checkForUpdate({bool force = false}) {
    final existing = _inFlight;
    if (existing != null) {
      if (!force || _inFlightForce) return existing;
      final queued = _forceAfter(existing);
      _inFlight = queued;
      _inFlightForce = true;
      return queued;
    }
    return _startCheck(force: force);
  }

  Future<UpdateCheckResult> _startCheck({required bool force}) {
    final token = ++_inFlightToken;
    final result = _checkForUpdateInternal(force: force).whenComplete(() {
      // 只有链上最后一个请求有权清空 in-flight。
      if (_inFlightToken == token) {
        _inFlight = null;
        _inFlightForce = false;
      }
    });
    _inFlight = result;
    _inFlightForce = force;
    return result;
  }

  Future<UpdateCheckResult> _forceAfter(
    Future<UpdateCheckResult> nonForce,
  ) async {
    try {
      await nonForce;
    } catch (_) {
      // 后台检查异常也不能吞掉用户的手动检查。
    }
    return _startCheck(force: true);
  }

  // ==================== 决策状态（检查 / 通知 / 红点共用） ====================

  Future<UpdateDecisionRecord?> readDecision() async {
    final prefs = await SharedPreferences.getInstance();
    var raw = prefs.getString(prefDecisionKey);
    raw ??= await _migrateLegacyDecision(prefs);
    return UpdateDecisionRecord.fromJson(raw);
  }

  /// 是否抑制该版本的检查 / 通知 / 红点。
  Future<bool> isDecisionSuppressed(
    String fullVersion, {
    required bool mandatory,
    bool force = false,
    DateTime? now,
  }) async {
    if (force || mandatory) return false;
    final record = await readDecision();
    if (record == null) return false;
    return record.suppresses(
      fullVersion: fullVersion,
      mandatory: mandatory,
      force: force,
      now: now ?? _now(),
    );
  }

  Future<void> recordDecision(
    UpdateUserDecision decision,
    String fullVersion,
  ) async {
    final record = UpdateDecisionRecord(
      decision: decision,
      targetVersion: fullVersion,
      timestamp: _now(),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefDecisionKey, jsonEncode(record.toJson()));
    await prefs.remove(_prefLegacySkippedVersionKey);
    await prefs.remove(_prefLegacyDeclinedVersionKey);
    _decisionSuppressed = true;
    if (_availableUpdate?.fullVersion == fullVersion) {
      await _clearCachedUpdateInfo();
      await _setAvailableUpdate(null);
    }
    // N1/N9/中3：用户跳过/拒绝后，payload 与内存队列都不能继续驱动该版本。
    await UpdateNotificationService.clearPayloadForYanked();
    _logger.info(
      'Update decision ${decision.wireName} for $fullVersion',
      tag: 'UpdateService',
    );
  }

  /// 兼容旧调用点：跳过（针对完整版本串 `x.y.z+build`）。
  Future<void> skipVersion(String version) =>
      recordDecision(UpdateUserDecision.skip, version);

  Future<void> declineVersion(String version) =>
      recordDecision(UpdateUserDecision.decline, version);

  Future<void> snoozeVersion(String version) =>
      recordDecision(UpdateUserDecision.snooze, version);

  /// 兼容旧调用点：清掉整个决策记录。force 检查**不再**调用它。
  Future<void> clearSkippedVersion() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefDecisionKey);
    await prefs.remove(_prefLegacySkippedVersionKey);
    await prefs.remove(_prefLegacyDeclinedVersionKey);
    _decisionSuppressed = false;
    notifyListeners();
  }

  /// 非强制版本每版本最多弹一次应用内提示（通知作为补充）。
  Future<bool> shouldShowInAppPrompt(
    String fullVersion, {
    required bool mandatory,
  }) async {
    if (mandatory) return true;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(prefInAppPromptedVersionKey) != fullVersion;
  }

  Future<void> markInAppPrompted(String fullVersion) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefInAppPromptedVersionKey, fullVersion);
  }

  // ==================== 检查主流程 ====================

  Future<UpdateCheckResult> _checkForUpdateInternal({
    required bool force,
  }) async {
    final now = _now();

    if (!force) {
      final lastSuccess = await _getLastSuccessTime();
      final lastFailure = await _getLastFailureTime();
      final rolledBack = (lastSuccess != null && now.isBefore(lastSuccess)) ||
          (lastFailure != null && now.isBefore(lastFailure));
      if (rolledBack) {
        // 时钟回拨：清掉未来时间戳，否则会永久停检。
        _logger.warning(
          'Clock rollback detected, resetting update cooldown timestamps',
          tag: 'UpdateService',
        );
        await _resetTimestamps();
      } else {
        if (lastSuccess != null &&
            now.difference(lastSuccess) < _minCheckInterval) {
          return _cooldownResult(lastSuccess, now);
        }
        if (lastFailure != null &&
            now.difference(lastFailure) < _errorRetryInterval) {
          return _cooldownResult(lastFailure, now);
        }
      }
    }

    final platform = _localPlatform();
    if (platform == null) {
      return UpdateCheckResult(hasUpdate: false, timestamp: now);
    }

    try {
      final currentVersion = await getCurrentVersion();
      final baseUrl = await getCheckUpdateBaseUrl();
      final uri = resolveCheckUri(
        baseUrl: baseUrl,
        endpoint: _checkEndpoint,
        platform: platform,
        currentVersion: currentVersion.versionString,
        buildNumber: currentVersion.buildNumber.toString(),
      );

      // 只记录 origin + path，绝不打印响应体（里面含下载 URL）。
      _logger.info(
        'Checking for updates: ${uri.origin}${uri.path}',
        tag: 'UpdateService',
      );
      final started = _now();
      final response = await _getManifest(uri).timeout(_requestTimeout);
      _logger.info(
        'HTTP GET done: status=${response.statusCode}, '
        'bytes=${response.bodyBytes.length}, '
        'elapsed=${_now().difference(started).inMilliseconds}ms',
        tag: 'UpdateService',
      );

      if (response.statusCode == 204 || response.statusCode == 404) {
        await _saveLastSuccessTime(now);
        await _clearOnNoUpdate();
        return UpdateCheckResult(hasUpdate: false, timestamp: now);
      }
      if (response.statusCode != 200) {
        return _failureResult('HTTP ${response.statusCode}', now,
            UpdateRejectionReason.network);
      }

      final Map<String, dynamic> json;
      try {
        json = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      } on FormatException catch (e) {
        return _failureResult('invalid JSON: ${e.message}', now,
            UpdateRejectionReason.invalidField);
      }

      final prefs = await SharedPreferences.getInstance();
      final evaluation = await evaluateManifest(
        json,
        platform: platform,
        arch: _localArch(),
        currentVersion: currentVersion,
        lastSeq: prefs.getInt(prefLastSeqKey) ?? 0,
        installId: await _getInstallId(),
        now: now,
        publicKeyHex: _testPublicKeyHex,
      );

      // 中5/中6：yanked 是签名载荷字段，先验签就能信任；无论 URL / expiry /
      // seq 是否合法，都先清状态并记下撤回水位，再返回撤回结果。
      if (evaluation.yanked) {
        final info = evaluation.info!;
        await _saveYankedWatermark(info);
        await _clearYankedState();
        await _clearCachedUpdateInfo();
        await _setAvailableUpdate(null);
        await _saveSeqIfGreater(info.seq);
        await _saveLastSuccessTime(now);
        await prefs.remove(prefLastFailureTimeKey);
        _logger.warning(
          'Update seq=${info.seq} was yanked, cleared cache/pending/payload '
          'and recorded yanked watermark',
          tag: 'UpdateService',
        );
        return UpdateCheckResult(
          hasUpdate: false,
          timestamp: now,
          yanked: true,
          minCliVersion: info.minCliVersion,
          rejection: UpdateRejectionReason.yanked,
        );
      }

      final securityFailure = evaluation.reason != null &&
          _securityRejections.contains(evaluation.reason);
      if (securityFailure) {
        return _failureResult(
          evaluation.detail ?? '清单被拒绝',
          now,
          evaluation.reason!,
        );
      }
      await _saveLastSuccessTime(now);
      // 清掉上一次失败冷却，避免下次启动被旧失败时间戳挡住。
      await prefs.remove(prefLastFailureTimeKey);

      if (!evaluation.accepted) {
        await _clearOnNoUpdate();
        // 正常的「无更新」（过期 / 重放 / 灰度外 / 版本不新）不是检查失败。
        return UpdateCheckResult(
          hasUpdate: false,
          timestamp: now,
          rejection: evaluation.reason,
        );
      }

      final info = evaluation.info!;
      final mandatory = UpdateCheckResult.isMandatoryFor(
        info,
        forceUpgrade: evaluation.forceUpgrade,
      );
      // 同版本已经下载并校验通过：直接交给 pending 流程，不再报 hasUpdate、
      // 不再重写缓存，避免「下载完 → 重启 → 又提示下载」。
      final valid = await _validPending(fullVersion: info.fullVersion);
      if (valid != null) {
        await _saveSeqIfGreater(info.seq);
        return _pendingResult(
          info,
          valid.pending,
          now,
          forceUpgrade: evaluation.forceUpgrade,
        );
      }
      if (!force &&
          await isDecisionSuppressed(
            info.fullVersion,
            mandatory: mandatory,
            now: now,
          )) {
        await _clearOnNoUpdate();
        _decisionSuppressed = true;
        return UpdateCheckResult(
          hasUpdate: false,
          timestamp: now,
          rejection: UpdateRejectionReason.decisionSuppressed,
        );
      }

      await _saveCachedUpdateInfo(info);
      _decisionSuppressed = false;
      await _setAvailableUpdate(info);
      await _saveSeqIfGreater(info.seq);
      _logger.info(
        'Update available: ${info.fullVersion} (seq=${info.seq}, '
        'mandatory=$mandatory)',
        tag: 'UpdateService',
      );
      return UpdateCheckResult(
        hasUpdate: true,
        updateInfo: info,
        timestamp: now,
        minCliVersion: info.minCliVersion,
        forceUpgrade: evaluation.forceUpgrade,
      );
    } on TimeoutException catch (e) {
      return _failureResult('timeout: ${e.message}', now,
          UpdateRejectionReason.network);
    } on SocketException catch (e) {
      return _failureResult('network_error: ${e.message}', now,
          UpdateRejectionReason.network);
    } on UpdateRejected catch (e) {
      return _failureResult(e.message, now, e.reason);
    } catch (e, stack) {
      _logger.error(
        'Failed to check for update',
        tag: 'UpdateService',
        error: e,
        stackTrace: stack,
      );
      return _failureResult(e.toString(), now,
          UpdateRejectionReason.unknown);
    }
  }

  /// S4：清单 GET 关闭自动跟随，逐跳重跑 [isAllowedUpdateUrl]（含最终
  /// `response.request.url`）。`http.Client.get` 默认 followRedirects=true，
  /// 会让白名单外的 302 目标被静默放行。
  Future<http.Response> _getManifest(Uri start) async {
    var current = start;
    for (var hop = 0; hop <= UpdateSecureDownload.maxRedirects; hop++) {
      if (!isAllowedUpdateUrl(current.toString())) {
        throw UpdateRejected(
          UpdateRejectionReason.invalidUrl,
          '清单地址不在 HTTPS 白名单: ${current.origin}',
        );
      }
      final request = http.Request('GET', current)..followRedirects = false;
      final streamed = await _client.send(request).timeout(_requestTimeout);
      final redirect = streamed.isRedirect ||
          (streamed.statusCode >= 300 && streamed.statusCode < 400);
      if (redirect) {
        await streamed.stream.drain<void>();
        final location = streamed.headers['location'];
        if (location == null || location.isEmpty) {
          throw UpdateRejected(
            UpdateRejectionReason.invalidUrl,
            '清单重定向缺少 Location 头: ${current.origin}',
          );
        }
        current = current.resolve(location);
        continue;
      }
      final effective = streamed.request?.url ?? current;
      if (!isAllowedUpdateUrl(effective.toString())) {
        await streamed.stream.drain<void>();
        throw UpdateRejected(
          UpdateRejectionReason.invalidUrl,
          '最终响应地址不在 HTTPS 白名单: $effective',
        );
      }
      return http.Response.fromStream(streamed).timeout(_requestTimeout);
    }
    throw const UpdateRejected(
      UpdateRejectionReason.invalidUrl,
      '清单重定向次数超过上限（每跳都需重新校验白名单）',
    );
  }

  /// 冷却期不发起网络请求；但必须重新验签、重查 expiry / yanked、重新比版本、
  /// 重算 forceUpgrade。已下载的同版本 pending 优先于缓存返回（R4#1/#6/#8/#9）。
  Future<UpdateCheckResult> _cooldownResult(
    DateTime lastCheck,
    DateTime now,
  ) async {
    _logger.debug(
      'Update check in cooldown (${now.difference(lastCheck).inMinutes}min)',
      tag: 'UpdateService',
    );
    final valid = await _validPending();
    if (valid != null) {
      return _pendingResult(valid.info, valid.pending, lastCheck);
    }
    final cached = await _getCachedUpdateInfo();
    if (cached == null) {
      return UpdateCheckResult(hasUpdate: false, timestamp: lastCheck);
    }
    final restored = await restoreUpdate(cached.toJson(), now: now);
    if (!restored.accepted) {
      await _clearOnNoUpdate();
      if (restored.reason == UpdateRejectionReason.yanked) {
        await _clearYankedState();
      }
      return UpdateCheckResult(
        hasUpdate: false,
        timestamp: lastCheck,
        rejection: restored.reason,
        error: restored.detail,
      );
    }
    final info = restored.info!;
    if (await isDecisionSuppressed(
      info.fullVersion,
      mandatory: restored.mandatory,
      now: now,
    )) {
      await _clearOnNoUpdate();
      _decisionSuppressed = true;
      return UpdateCheckResult(
        hasUpdate: false,
        timestamp: lastCheck,
        rejection: UpdateRejectionReason.decisionSuppressed,
      );
    }
    _decisionSuppressed = false;
    await _setAvailableUpdate(info);
    return UpdateCheckResult(
      hasUpdate: true,
      updateInfo: info,
      timestamp: lastCheck,
      minCliVersion: info.minCliVersion,
      forceUpgrade: restored.forceUpgrade,
    );
  }

  /// N2/N8：pending 结果统一携带签名清单、minCliVersion 与 forceUpgrade，
  /// 让 `UpdateCheckResult.isMandatory` 在「已下载待安装」阶段仍然有效。
  Future<UpdateCheckResult> _pendingResult(
    UpdateInfo info,
    UpdatePending pending,
    DateTime timestamp, {
    bool? forceUpgrade,
  }) async {
    await _clearCachedUpdateInfo();
    await _setAvailableUpdate(null);
    _decisionSuppressed = false;
    final current = await getCurrentVersion();
    return UpdateCheckResult(
      hasUpdate: false,
      updateInfo: info,
      pending: pending,
      timestamp: timestamp,
      minCliVersion: info.minCliVersion,
      forceUpgrade: forceUpgrade ?? forceUpgradeFor(info, current),
    );
  }

  /// 读取「仍然有效」的 pending：版本仍高于本机、签名清单重验 + 文件重校验通过。
  /// [fullVersion] 非空时还要求与指定清单版本完全一致。
  Future<_ValidPending?> _validPending({String? fullVersion}) async {
    final downloads = UpdateSecureDownload(
      publicKeyHex: _testPublicKeyHex,
      directory: _testDirectory,
    );
    final pending = await downloads.readPending();
    if (pending == null) return null;
    if (fullVersion != null && pending.fullVersion != fullVersion) return null;
    final manifest = pending.manifest;
    if (manifest == null) return null;
    final UpdateInfo info;
    try {
      info = UpdateInfo.fromJson(manifest);
    } on FormatException {
      return null;
    }
    // 中4/中5：pending 里的签名清单同样要过撤回/过期水位。
    if (info.yanked ||
        await UpdateSecureDownload.isYankedVersion(info) ||
        isManifestExpired(info, _now())) {
      return null;
    }
    final VersionInfo target;
    try {
      target = VersionInfo.parse(pending.fullVersion);
    } on FormatException {
      return null;
    }
    final current = await getCurrentVersion();
    if (!current.isLowerThan(target)) return null;
    if (!await downloads.revalidate(pending)) return null;
    return _ValidPending(pending, info);
  }

  /// 撤回：清 pending、通知 payload（含 storeUrl / 内存副本）与两条通知。
  /// N1：不清 payload 的话，撤回版本会从通知里复活并驱动强制下载。
  Future<void> _clearYankedState() async {
    await UpdateSecureDownload().clearPending();
    await UpdateNotificationService.clearPayloadForYanked();
  }

  Future<UpdateCheckResult> _failureResult(
    String error,
    DateTime now,
    UpdateRejectionReason reason,
  ) async {
    _logger.warning('Update check rejected/failed: $error',
        tag: 'UpdateService');
    // 失败一律清缓存并撤下可用更新，避免展示未经重新验签的旧结果。
    await _clearOnNoUpdate();
    await _saveLastFailureTime(now);
    return UpdateCheckResult(
      hasUpdate: false,
      error: error,
      timestamp: now,
      rejection: reason,
    );
  }

  Future<void> _clearOnNoUpdate() async {
    await _clearCachedUpdateInfo();
    await _setAvailableUpdate(null);
  }

  // ==================== 私有辅助 ====================

  Future<PackageInfo> _getPackageInfo() async {
    _packageInfo ??= await PackageInfo.fromPlatform();
    return _packageInfo!;
  }

  /// N10：单飞。并发检查必须拿到同一个 installId，否则 rollout 分桶不一致。
  Future<String> _getInstallId() {
    final existing = _installIdFuture;
    if (existing != null) return existing;
    late final Future<String> wrapped;
    wrapped = _loadOrCreateInstallId().whenComplete(() {
      if (identical(_installIdFuture, wrapped)) _installIdFuture = null;
    });
    _installIdFuture = wrapped;
    return wrapped;
  }

  Future<String> _loadOrCreateInstallId() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(prefInstallIdKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final random = Random.secure();
    final id = List<String>.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await prefs.setString(prefInstallIdKey, id);
    return id;
  }

  Future<void> _saveSeqIfGreater(int seq) async {
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getInt(prefLastSeqKey) ?? 0;
    // 严格大于才接受；只有走到这里（成功 / 撤回）才更新。
    if (seq > last) await prefs.setInt(prefLastSeqKey, seq);
  }

  /// 中5：同 seq 的撤回是幂等的（契约 §6），`update_last_seq` 用严格 `>`
  /// 不会推进。必须独立记录撤回水位与版本集合，供恢复 / 下载 / 重校验兜底。
  /// 撤回版本集合上限：避免长期运行后 SharedPreferences 无限增长。
  /// 更老的撤回版本已由 [prefYankedSeqKey] 水位按 seq 兜住，不需要逐条保留。
  static const int maxYankedVersions = 20;

  Future<void> _saveYankedWatermark(UpdateInfo info) async {
    final prefs = await SharedPreferences.getInstance();
    final seq = prefs.getInt(prefYankedSeqKey) ?? 0;
    if (info.seq > seq) await prefs.setInt(prefYankedSeqKey, info.seq);
    final versions =
        prefs.getStringList(prefYankedVersionsKey) ?? <String>[];
    if (!versions.contains(info.fullVersion)) {
      versions.add(info.fullVersion);
      if (versions.length > maxYankedVersions) {
        versions.removeRange(0, versions.length - maxYankedVersions);
      }
      await prefs.setStringList(prefYankedVersionsKey, versions);
    }
  }

  Future<DateTime?> _getLastSuccessTime() async {
    final prefs = await SharedPreferences.getInstance();
    await _migrateLegacyTimestamp(prefs);
    return _timeFrom(prefs, prefLastSuccessTimeKey);
  }

  Future<DateTime?> _getLastFailureTime() async {
    final prefs = await SharedPreferences.getInstance();
    await _migrateLegacyTimestamp(prefs);
    return _timeFrom(prefs, prefLastFailureTimeKey);
  }

  DateTime? _timeFrom(SharedPreferences prefs, String key) {
    final ms = prefs.getInt(key);
    if (ms == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> _migrateLegacyTimestamp(SharedPreferences prefs) async {
    final legacy = prefs.getInt(_prefLegacyLastCheckTimeKey);
    if (legacy == null) return;
    if (!prefs.containsKey(prefLastSuccessTimeKey)) {
      await prefs.setInt(prefLastSuccessTimeKey, legacy);
    }
    await prefs.remove(_prefLegacyLastCheckTimeKey);
  }

  Future<void> _saveLastSuccessTime(DateTime time) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      prefLastSuccessTimeKey,
      time.millisecondsSinceEpoch,
    );
  }

  Future<void> _saveLastFailureTime(DateTime time) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      prefLastFailureTimeKey,
      time.millisecondsSinceEpoch,
    );
  }

  Future<void> _resetTimestamps() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefLastSuccessTimeKey);
    await prefs.remove(prefLastFailureTimeKey);
    await prefs.remove(_prefLegacyLastCheckTimeKey);
  }

  Future<UpdateInfo?> _getCachedUpdateInfo() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefCachedUpdateKey);
    if (raw == null) return null;
    try {
      return UpdateInfo.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      await prefs.remove(_prefCachedUpdateKey);
      return null;
    }
  }

  Future<void> _saveCachedUpdateInfo(UpdateInfo info) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefCachedUpdateKey, jsonEncode(info.toJson()));
  }

  Future<void> _clearCachedUpdateInfo() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefCachedUpdateKey);
  }

  Future<void> _setAvailableUpdate(UpdateInfo? info) async {
    _availableUpdate = info;
    notifyListeners();
  }

  Future<String?> _migrateLegacyDecision(SharedPreferences prefs) async {
    final legacySkip = prefs.getString(_prefLegacySkippedVersionKey);
    final legacyDecline = prefs.getString(_prefLegacyDeclinedVersionKey);
    final legacy = legacyDecline ?? legacySkip;
    if (legacy == null || legacy.isEmpty) return null;
    final record = UpdateDecisionRecord(
      decision: legacyDecline != null
          ? UpdateUserDecision.decline
          : UpdateUserDecision.skip,
      // 旧键只有三段版本；新版决策按完整版本串匹配，旧抑制自然失效一次。
      targetVersion: legacy,
      timestamp: DateTime.fromMillisecondsSinceEpoch(0),
    );
    final raw = jsonEncode(record.toJson());
    await prefs.setString(prefDecisionKey, raw);
    await prefs.remove(_prefLegacySkippedVersionKey);
    await prefs.remove(_prefLegacyDeclinedVersionKey);
    return raw;
  }

  Future<String?> _readCustomBaseUrl() async {
    final prefs = await SharedPreferences.getInstance();
    final custom = prefs.getString(_prefCustomBaseUrlKey)?.trim();
    if (custom != null && custom.isNotEmpty) {
      final validated = validateCheckUpdateBaseUrl(custom);
      if (validated == null || validated == defaultBaseUrl) {
        await prefs.remove(_prefCustomBaseUrlKey);
        await prefs.remove(_prefLegacyCustomCheckUrlKey);
        return null;
      }
      return validated;
    }

    final legacy = prefs.getString(_prefLegacyCustomCheckUrlKey)?.trim();
    if (legacy == null || legacy.isEmpty) return null;
    final migrated = validateCheckUpdateBaseUrl(legacy);
    if (migrated == null || migrated == defaultBaseUrl) {
      await prefs.remove(_prefLegacyCustomCheckUrlKey);
      return null;
    }
    await prefs.setString(_prefCustomBaseUrlKey, migrated);
    await prefs.remove(_prefLegacyCustomCheckUrlKey);
    return migrated;
  }
}

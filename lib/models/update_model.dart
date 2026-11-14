/// 应用更新相关的数据模型（清单 v2）。
///
/// 契约见 `docs/release/MANIFEST_V2.md`。这里只放数据结构与纯逻辑，
/// 决策顺序在 `UpdateService.evaluateManifest`，验签在 `UpdateSignature`。

// ignore_for_file: dangling_library_doc_comments

import 'dart:convert';

/// Dart RegExp 的 `$` 会匹配「末尾换行之前」的位置，所以所有 `^...$` 校验
/// 都必须额外确认 match 覆盖整个字符串。见 R1 安全复核第 2 条。
/// 三端统一的安全整数上界 `2^53 - 1`（见 MANIFEST_V2.md §1）。
/// Python `MAX_JSON_INT` / Rust `MAX_MANIFEST_INT` / Dart 本常量必须一致：
/// `seq` 越界会把「已见最大 seq」顶死，`rollout` 越界会饱和成全量放量。
const int kMaxManifestInt = 9007199254740991;

bool matchesEntirely(RegExp pattern, String value) {
  final match = pattern.firstMatch(value);
  return match != null && match.start == 0 && match.end == value.length;
}

/// 三段版本号的唯一严格口径（`x.y.z`，不 trim、不容尾随换行），
/// 且每一段都必须在 `0..kMaxManifestInt`。
bool isValidVersionPart(String value) {
  if (!matchesEntirely(RegExp(r'^\d+\.\d+\.\d+$'), value)) return false;
  for (final part in value.split('.')) {
    final parsed = int.tryParse(part);
    if (parsed == null || parsed > kMaxManifestInt) return false;
  }
  return true;
}
/// 清单被拒绝的原因。上层用它给日志与 UI 一个明确、可测试的结果。
enum UpdateRejectionReason {
  schemaVersion,
  missingField,
  invalidField,
  missingSignature,
  malformedSignature,
  invalidSignature,
  invalidPublicKey,
  invalidUrl,
  invalidFileName,
  platformMismatch,
  archMismatch,
  expired,
  seqReplay,
  yanked,
  rollout,
  versionNotNewer,
  checksum,
  diskSpace,
  network,
  fileMissing,
  fileIntegrity,
  decisionSuppressed,
  unknown,
}

/// 清单 / 下载物被拒绝时抛出的异常。
class UpdateRejected implements Exception {
  const UpdateRejected(this.reason, this.message);

  final UpdateRejectionReason reason;
  final String message;

  @override
  String toString() => 'UpdateRejected(${reason.name}): $message';
}

/// 版本信息：严格 `x.y.z+build`。
class VersionInfo implements Comparable<VersionInfo> {
  final int major;
  final int minor;
  final int patch;
  final int buildNumber;

  const VersionInfo({
    required this.major,
    required this.minor,
    required this.patch,
    required this.buildNumber,
  });

  static final RegExp _strict = RegExp(r'^(\d+)\.(\d+)\.(\d+)\+(\d+)$');

  /// 解析 `1.2.3+4`。任何其它形式（含缺 `+build`、负数、前导 `v`）都抛
  /// [FormatException]，不再静默退化成 0.0.0。
  factory VersionInfo.parse(String version) {
    // 不接受控制字符；`trim()` 会吃掉尾随换行，先显式拒绝。
    if (version.contains('\n') || version.contains('\r')) {
      throw FormatException('版本号包含控制字符: "$version"');
    }
    final normalized = version.trim();
    if (!matchesEntirely(_strict, normalized)) {
      throw FormatException(
        '非法版本号: "$version"（要求 x.y.z+build，全部为十进制数字）',
      );
    }
    final match = _strict.firstMatch(normalized)!;
    int part(int index) {
      final value = int.tryParse(match.group(index)!);
      if (value == null || value > kMaxManifestInt) {
        throw FormatException('版本号字段溢出或超出上界: "$version"');
      }
      return value;
    }

    return VersionInfo(
      major: part(1),
      minor: part(2),
      patch: part(3),
      buildNumber: part(4),
    );
  }

  /// 解析只有三段的版本（`minSupportedVersion` 用），build 固定为 0。
  static VersionInfo parseVersionPart(String version) {
    if (version.contains('\n') || version.contains('\r') ||
        !isValidVersionPart(version)) {
      throw FormatException('非法三段版本号: "$version"');
    }
    return VersionInfo.parse('$version+0');
  }

  String get versionString => '$major.$minor.$patch';

  /// 完整版本串 `1.2.3+4`：同版本不同 build 也算更新。
  String get fullVersionString => '$versionString+$buildNumber';

  /// 严格小于；比较包含 [buildNumber]。
  bool isLowerThan(VersionInfo other) => compareTo(other) < 0;

  bool isMajorUpdate(VersionInfo other) => major != other.major;

  bool isMinorUpdate(VersionInfo other) =>
      major == other.major && minor != other.minor;

  @override
  int compareTo(VersionInfo other) {
    for (final pair in [
      [major, other.major],
      [minor, other.minor],
      [patch, other.patch],
      [buildNumber, other.buildNumber],
    ]) {
      final diff = pair[0].compareTo(pair[1]);
      if (diff != 0) return diff;
    }
    return 0;
  }

  @override
  String toString() => fullVersionString;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VersionInfo &&
          runtimeType == other.runtimeType &&
          major == other.major &&
          minor == other.minor &&
          patch == other.patch &&
          buildNumber == other.buildNumber;

  @override
  int get hashCode =>
      major.hashCode ^ minor.hashCode ^ patch.hashCode ^ buildNumber.hashCode;
}

/// 下载进度信息
class DownloadProgress {
  final int downloadedBytes;
  final int? totalBytes;

  int get percentage {
    if (totalBytes == null || totalBytes == 0) return 0;
    return ((downloadedBytes / totalBytes!) * 100).clamp(0, 100).toInt();
  }

  bool get isComplete =>
      totalBytes != null && downloadedBytes >= totalBytes!;

  String get formattedProgress {
    if (totalBytes == null) return formatBytes(downloadedBytes);
    return '${formatBytes(downloadedBytes)} / ${formatBytes(totalBytes!)}';
  }

  DownloadProgress({
    required this.downloadedBytes,
    required this.totalBytes,
  });

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}

enum UpdateDownloadState { idle, downloading, completed, failed }

/// 平台能力表（MANIFEST_V2.md §4）。
enum UpdateCapability {
  /// Android：交系统安装器
  install('install'),

  /// macOS：Finder 中显示 + 明确「解压替换」指引，不声称自动安装
  guide('guide'),

  /// iOS：不下载，直接跳商店
  store('store'),

  /// Windows / Linux：下载并校验，给出文件位置；不执行下载物
  download('download'),

  /// 未知平台：不允许下载
  none('none');

  const UpdateCapability(this.wireName);
  final String wireName;

  static UpdateCapability fromWire(String? value) => switch (value) {
        'install' => UpdateCapability.install,
        'guide' => UpdateCapability.guide,
        'store' => UpdateCapability.store,
        'download' => UpdateCapability.download,
        _ => UpdateCapability.none,
      };

  static UpdateCapability forPlatform(String platform) => switch (platform) {
        'android' => UpdateCapability.install,
        'macos' => UpdateCapability.guide,
        'ios' => UpdateCapability.store,
        'windows' || 'linux' => UpdateCapability.download,
        _ => UpdateCapability.none,
      };
}

/// 清单 v2 的完整字段。
///
/// 所有进入签名载荷的字段都保留原始值（尤其 [buildNumber] 是字符串），
/// 这样缓存后重新验签仍能得到同一个规范载荷。
class UpdateInfo {
  final int schemaVersion;
  final String channel;
  final String platform;
  final String arch;
  final String version;
  final String buildNumber;
  final int seq;
  final String releaseDate;
  final String? expiry;
  final String downloadUrl;
  final int fileSize;
  final String checksum;
  final String signature;
  final String? packageSignature;
  final bool isMandatory;
  final int rollout;
  final bool yanked;
  final String? minSupportedVersion;
  final String? minCliVersion;
  final String? minMacOSVersion;
  final int? minAndroidSdk;
  final String description;

  UpdateInfo({
    required this.schemaVersion,
    required this.channel,
    required this.platform,
    required this.arch,
    required this.version,
    required this.buildNumber,
    required this.seq,
    required this.releaseDate,
    required this.downloadUrl,
    required this.fileSize,
    required this.checksum,
    required this.signature,
    required this.isMandatory,
    required this.rollout,
    required this.yanked,
    required this.description,
    this.expiry,
    this.packageSignature,
    this.minSupportedVersion,
    this.minCliVersion,
    this.minMacOSVersion,
    this.minAndroidSdk,
  });

  /// 完整版本串 `x.y.z+build`。
  String get fullVersion => '$version+$buildNumber';

  UpdateCapability get capability => UpdateCapability.forPlatform(platform);

  /// 契约 §3 step 4：expiry 是否过期（解析不了按过期处理）。
  /// 恢复、下载、安装前重校验三处共用，避免各自实现出现口径差。
  bool isExpiredAt(DateTime now) {
    final raw = expiry;
    if (raw == null || raw.isEmpty) return false;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return true;
    return !now.toUtc().isBefore(parsed.toUtc());
  }

  /// 严格类型校验：必填缺失、类型错误一律抛带字段名的 [FormatException]。
  ///
  /// 签名载荷里的 int / bool 字段**只接受 Dart int / bool**：字符串 `"42"`、
  /// `3.0`、`'true'` 的载荷文本与合法值逐字节相同，放行等于让无密钥者
  /// 改写 JSON 类型（S1/S5）。只有不进载荷的展示字段才允许宽松转换。
  factory UpdateInfo.fromJson(Map<String, dynamic> json) {
    Object? required(String key) {
      if (!json.containsKey(key) || json[key] == null) {
        throw FormatException('更新清单缺少必填字段: $key');
      }
      return json[key];
    }

    String string(String key) {
      final value = required(key);
      if (value is String) return value;
      throw FormatException('更新清单字段 $key 应为字符串，实际为 ${value.runtimeType}');
    }

    String? optionalString(String key) {
      final value = json[key];
      if (value == null || value == '') return null;
      if (value is String) return value;
      throw FormatException('更新清单字段 $key 应为字符串，实际为 ${value.runtimeType}');
    }

    /// 进签名载荷的可选字段。`expiry` 的显式空串与 Python
    /// `manifest_sign.py` / Rust 的口径不一致（两者都拒绝），不能当成缺失；
    /// 其余可选字段沿用发布端口径（空串等同缺失，非空再做格式校验）。
    String? optionalPayloadString(String key, {bool rejectEmpty = false}) {
      final value = json[key];
      if (value == null || !json.containsKey(key)) return null;
      if (value is! String) {
        throw FormatException('更新清单字段 $key 应为字符串，实际为 ${value.runtimeType}');
      }
      if (rejectEmpty && value.isEmpty) {
        throw FormatException('更新清单可选字段 $key 不得为空串（应缺失）');
      }
      return value.isEmpty ? null : value;
    }

    int integer(String key) {
      final value = required(key);
      if (value is int) return value;
      throw FormatException('更新清单字段 $key 应为 int，实际为 ${value.runtimeType}: $value');
    }

    /// 仅用于不进签名载荷的展示字段（如 minAndroidSdk）。
    int? optionalLooseInteger(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is int) return value;
      if (value is num && value.isFinite && value == value.toInt()) {
        return value.toInt();
      }
      if (value is String) {
        final parsed = int.tryParse(value);
        if (parsed != null) return parsed;
      }
      throw FormatException('更新清单字段 $key 应为十进制整数，实际为 $value');
    }

    bool boolean(String key) {
      final value = required(key);
      if (value is bool) return value;
      throw FormatException('更新清单字段 $key 应为 bool，实际为 ${value.runtimeType}: $value');
    }

    /// 可选版本字段：缺失 / null / 空串可接受，非空必须严格 `x.y.z`。
    String? optionalVersion(String key) {
      // 三端一致：Python validate_manifest 对 min* 用严格 x.y.z（空串会被拒），
      // Rust is_strict_semver 同样拒空串。可选字段应缺失，不能给空串。
      final value = optionalPayloadString(key, rejectEmpty: true);
      if (value == null) return null;
      if (!isValidVersionPart(value)) {
        throw FormatException('更新清单字段 $key 必须是 x.y.z，实际为 "$value"');
      }
      return value;
    }

    final version = string('version');
    if (!isValidVersionPart(version)) {
      throw FormatException('更新清单字段 version 非法: $version');
    }
    final buildNumber = string('buildNumber');
    if (!matchesEntirely(RegExp(r'^\d+$'), buildNumber) ||
        (int.tryParse(buildNumber) ?? -1) > kMaxManifestInt) {
      throw FormatException(
          '更新清单字段 buildNumber 非法或超出上界: $buildNumber');
    }
    final checksum = string('checksum');
    if (!matchesEntirely(RegExp(r'^sha256:[0-9a-fA-F]{64}$'), checksum)) {
      throw FormatException('更新清单字段 checksum 必须是 sha256:<64hex>: $checksum');
    }
    // schemaVersion 必须是 int 2：Dart/Rust/Python 三端都不接受字符串 "2"，
    // 否则规范载荷文本相同、验签仍会通过，绕过 schema 类型校验。
    final schemaVersion = required('schemaVersion');
    if (schemaVersion is! int || schemaVersion != 2) {
      throw FormatException(
        '更新清单 schemaVersion 必须为整数 2，实际为 $schemaVersion',
      );
    }
    final channel = string('channel');
    if (channel != 'stable' && channel != 'beta') {
      throw FormatException('更新清单字段 channel 必须是 stable/beta，实际为 $channel');
    }
    final info = UpdateInfo(
      schemaVersion: schemaVersion,
      channel: channel,
      platform: string('platform'),
      arch: string('arch'),
      version: version,
      buildNumber: buildNumber,
      seq: integer('seq'),
      releaseDate: string('releaseDate'),
      expiry: optionalPayloadString('expiry', rejectEmpty: true),
      downloadUrl: string('downloadUrl'),
      fileSize: integer('fileSize'),
      checksum: checksum,
      signature: string('signature'),
      packageSignature: optionalString('packageSignature'),
      isMandatory: boolean('isMandatory'),
      rollout: integer('rollout'),
      yanked: boolean('yanked'),
      minSupportedVersion: optionalVersion('minSupportedVersion'),
      minCliVersion: optionalVersion('minCliVersion'),
      minMacOSVersion: optionalString('minMacOSVersion'),
      minAndroidSdk: optionalLooseInteger('minAndroidSdk'),
      description: string('description'),
    );
    if (info.schemaVersion != 2) {
      throw FormatException('更新清单 schemaVersion 必须为 2，实际为 ${info.schemaVersion}');
    }
    if (info.fileSize <= 0) {
      throw FormatException('更新清单 fileSize 必须为正整数，实际为 ${info.fileSize}');
    }
    if (info.rollout < 0 || info.rollout > 100) {
      throw FormatException('更新清单 rollout 必须在 0..100，实际为 ${info.rollout}');
    }
    return info;
  }

  /// 完整往返（包含 buildNumber 与 seq），用于缓存、通知 payload 与重新验签。
  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'channel': channel,
        'platform': platform,
        'arch': arch,
        'version': version,
        'buildNumber': buildNumber,
        'seq': seq,
        'releaseDate': releaseDate,
        'expiry': expiry,
        'downloadUrl': downloadUrl,
        'fileSize': fileSize,
        'checksum': checksum,
        'signature': signature,
        'packageSignature': packageSignature,
        'isMandatory': isMandatory,
        'rollout': rollout,
        'yanked': yanked,
        'minSupportedVersion': minSupportedVersion,
        'minCliVersion': minCliVersion,
        'minMacOSVersion': minMacOSVersion,
        'minAndroidSdk': minAndroidSdk,
        'description': description,
      };
}

/// 用户决策（跳过 / 拒绝 / 稍后），三套旧状态合并为一条带时间戳的记录。
enum UpdateUserDecision {
  skip('skip'),
  decline('decline'),
  snooze('snooze');

  const UpdateUserDecision(this.wireName);
  final String wireName;

  static UpdateUserDecision? fromWire(String? value) => switch (value) {
        'skip' => UpdateUserDecision.skip,
        'decline' => UpdateUserDecision.decline,
        'snooze' => UpdateUserDecision.snooze,
        _ => null,
      };
}

class UpdateDecisionRecord {
  final UpdateUserDecision decision;

  /// 针对的完整版本串（含 build）。同版本新 build 会自动解除抑制。
  final String targetVersion;
  final DateTime timestamp;

  const UpdateDecisionRecord({
    required this.decision,
    required this.targetVersion,
    required this.timestamp,
  });

  static const Duration snoozeDuration = Duration(hours: 24);

  Map<String, dynamic> toJson() => {
        'decision': decision.wireName,
        'targetVersion': targetVersion,
        'timestamp': timestamp.millisecondsSinceEpoch,
      };

  static UpdateDecisionRecord? fromJson(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final decision = UpdateUserDecision.fromWire(json['decision'] as String?);
      final target = json['targetVersion'] as String?;
      final ts = json['timestamp'];
      if (decision == null || target == null || ts is! int) return null;
      return UpdateDecisionRecord(
        decision: decision,
        targetVersion: target,
        timestamp: DateTime.fromMillisecondsSinceEpoch(ts),
      );
    } catch (_) {
      return null;
    }
  }

  /// 纯逻辑：供检查、通知、红点三处共用的抑制判断。
  ///
  /// - [force] / [mandatory] 一律不抑制；
  /// - 目标版本串不同（例如同版本出了新 build）一律不抑制；
  /// - `snooze` 只在 [snoozeDuration] 内抑制；
  /// - 时间戳在未来（时钟回拨）视为无效，避免永久停检/停提示。
  bool suppresses({
    required String fullVersion,
    required bool mandatory,
    required bool force,
    required DateTime now,
  }) {
    if (force || mandatory) return false;
    if (targetVersion != fullVersion) return false;
    if (timestamp.isAfter(now)) return false;
    if (decision == UpdateUserDecision.snooze) {
      return now.difference(timestamp) < snoozeDuration;
    }
    return true;
  }
}

/// 更新检查结果。
class UpdateCheckResult {
  final bool hasUpdate;
  final UpdateInfo? updateInfo;
  final String? error;
  final DateTime timestamp;

  /// 命中的清单是撤回版本（上层负责清 pending / 通知 / 缓存）。
  final bool yanked;

  /// 清单要求的 CLI 最低版本，供 UI 提示。
  final String? minCliVersion;

  /// 本机低于 minSupportedVersion：即使 isMandatory=false 也必须强制升级。
  final bool forceUpgrade;

  /// 冷却期发现「同版本已下载且校验通过」的包时直接返回它，而不是再报 hasUpdate。
  final UpdatePending? pending;

  /// 被拒绝的原因（无更新时可能有值）。
  final UpdateRejectionReason? rejection;

  UpdateCheckResult({
    required this.hasUpdate,
    this.updateInfo,
    this.error,
    required this.timestamp,
    this.yanked = false,
    this.minCliVersion,
    this.forceUpgrade = false,
    this.rejection,
    this.pending,
  });

  bool get isFailed => error != null && !hasUpdate;

  bool get hasPending => pending != null;

  /// 统一的强制标记：通知 / 弹窗 / shouldShowInAppPrompt 一律用这个值，
  /// 不要再从 UpdateInfo.isMandatory 单独取（会丢掉 minSupportedVersion 推出的强制）。
  /// pending 也算「更新未落地」，否则下载完强制态会被绕过（N2）。
  bool get isMandatory =>
      (hasUpdate || hasPending) &&
      isMandatoryFor(updateInfo, forceUpgrade: forceUpgrade);

  /// 单一口径：isMandatory 或 forceUpgrade 任一为真即强制。
  static bool isMandatoryFor(
    UpdateInfo? info, {
    required bool forceUpgrade,
  }) =>
      info?.isMandatory == true || forceUpgrade;
}

/// 已下载待安装 / 待引导的记录（放在 models 层，避免 services ↔ models 循环依赖）。
class UpdatePending {
  final String path;
  final String version;
  final String buildNumber;
  final int seq;
  final String checksum;
  final int fileSize;
  final String downloadUrl;
  final String platform;
  final UpdateCapability capability;

  /// 完整签名清单（v2）。安装前必须重新验签并把 checksum/size/URL/版本/平台
  /// 逐项与该清单比对，否则本地可写 prefs 就能把任意 APK 塞给系统安装器（S3）。
  /// 旧 pending 没有这个字段，一律判失效。
  final Map<String, dynamic>? manifest;

  const UpdatePending({
    required this.path,
    required this.version,
    required this.buildNumber,
    required this.seq,
    required this.checksum,
    required this.fileSize,
    required this.downloadUrl,
    required this.platform,
    required this.capability,
    this.manifest,
  });

  String get fullVersion => '$version+$buildNumber';

  UpdatePending copyWith({
    String? path,
    String? version,
    String? buildNumber,
    int? seq,
    String? checksum,
    int? fileSize,
    String? downloadUrl,
    String? platform,
    UpdateCapability? capability,
    Map<String, dynamic>? manifest,
  }) =>
      UpdatePending(
        path: path ?? this.path,
        version: version ?? this.version,
        buildNumber: buildNumber ?? this.buildNumber,
        seq: seq ?? this.seq,
        checksum: checksum ?? this.checksum,
        fileSize: fileSize ?? this.fileSize,
        downloadUrl: downloadUrl ?? this.downloadUrl,
        platform: platform ?? this.platform,
        capability: capability ?? this.capability,
        manifest: manifest ?? this.manifest,
      );

  factory UpdatePending.fromJson(Map<String, dynamic> json) {
    String string(String key) {
      final value = json[key];
      if (value is String) return value;
      throw FormatException('pending 字段 $key 缺失或类型错误');
    }

    int integer(String key) {
      final value = json[key];
      if (value is int) return value;
      if (value is String) {
        final parsed = int.tryParse(value);
        if (parsed != null) return parsed;
      }
      throw FormatException('pending 字段 $key 缺失或类型错误');
    }

    return UpdatePending(
      path: string('path'),
      version: string('version'),
      buildNumber: string('buildNumber'),
      seq: integer('seq'),
      checksum: string('checksum'),
      fileSize: integer('fileSize'),
      downloadUrl: string('downloadUrl'),
      platform: string('platform'),
      capability: UpdateCapability.fromWire(json['capability'] as String?),
      manifest: json['manifest'] is Map
          ? Map<String, dynamic>.from(json['manifest'] as Map)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'path': path,
        'version': version,
        'buildNumber': buildNumber,
        'seq': seq,
        'checksum': checksum,
        'fileSize': fileSize,
        'downloadUrl': downloadUrl,
        'platform': platform,
        'capability': capability.wireName,
        'manifest': manifest,
      };
}

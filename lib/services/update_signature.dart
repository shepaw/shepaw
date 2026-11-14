import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../models/update_model.dart';

/// 内置 Ed25519 公钥（32 字节 hex）。
///
/// 轮换时必须同步 `tool/update_public_key.hex`、Rust `crates/cli/src/update.rs`
/// 并重新签发全部在服清单。契约：`docs/release/MANIFEST_V2.md` §2。
const String kUpdatePublicKeyHex =
    '3054fa4d95c9caeaefbac350cbe994968b2fb3c366eb1c81404421bdced55163';

/// 规范载荷固定前缀与行序（前缀 + 17 行 = 18 行，末尾无换行）。
const String kManifestPayloadPrefix = 'shepaw-update-manifest-v2';
const List<String> kManifestPayloadFields = <String>[
  'schemaVersion',
  'channel',
  'platform',
  'arch',
  'version',
  'buildNumber',
  'seq',
  'releaseDate',
  'expiry',
  'downloadUrl',
  'fileSize',
  'checksum',
  'isMandatory',
  'rollout',
  'yanked',
  'minSupportedVersion',
  'minCliVersion',
];
const Set<String> kManifestOptionalPayloadFields = <String>{
  'expiry',
  'minSupportedVersion',
  'minCliVersion',
};

/// 载荷里必须是 JSON int 的字段（字符串 `"42"` / `3.0` 一律拒绝）。
const Set<String> kManifestIntPayloadFields = <String>{
  'schemaVersion',
  'seq',
  'fileSize',
  'rollout',
};

/// 载荷里必须是 JSON bool 的字段（字符串 `'true'` 一律拒绝）。
const Set<String> kManifestBoolPayloadFields = <String>{
  'isMandatory',
  'yanked',
};

/// 更新检查 URL 与 downloadUrl 共用的 host 白名单。
const Set<String> kUpdateAllowedHosts = <String>{
  'release.shepaw.com',
  'github.com',
  'objects.githubusercontent.com',
  'release-assets.githubusercontent.com',
};

const String kUpdateSignaturePrefix = 'ed25519:';

/// iOS（capability==store）商店地址白名单。
///
/// 商店地址不是下载物：不走 `https://` + 下载 host 白名单，也不受扩展名白名单约束。
/// `itms-apps` 自定义 scheme 同样要校验 host，避免清单把用户导向任意站点。
const Set<String> kUpdateAllowedStoreHosts = <String>{
  'apps.apple.com',
  'testflight.apple.com',
  'itunes.apple.com',
};

const List<String> kUpdateAllowedStoreSchemes = <String>[
  'https',
  'itms-apps',
];

/// 允许的更新包扩展名。
const List<String> kUpdateAllowedExtensions = <String>[
  '.apk',
  '.tar.gz',
  '.zip',
  '.dmg',
  '.pkg',
  '.msi',
  '.exe',
];

/// 验签 / schema 校验的结构化结果。
class UpdateSignatureVerification {
  const UpdateSignatureVerification({
    required this.accepted,
    this.failure,
    this.detail,
  });

  final bool accepted;
  final UpdateRejectionReason? failure;
  final String? detail;

  @override
  String toString() => accepted
      ? 'UpdateSignatureVerification(accepted)'
      : 'UpdateSignatureVerification(${failure?.name}: $detail)';
}

/// 生成 MANIFEST_V2.md §2 的规范载荷：固定 18 行、无尾随换行。
///
/// bool 写小写 `true`/`false`，int 写十进制，可选字段缺失写空串，
/// 字符串字段（URL / hex / 日期）原样使用、不做归一化。
/// 缺字段 / 类型非法抛 [UpdateRejected]，绝不静默补零。
String canonicalManifestPayload(Map<String, dynamic> m) {
  final lines = <String>[kManifestPayloadPrefix];
  for (final key in kManifestPayloadFields) {
    final value = m[key];
    if (value == null || !m.containsKey(key)) {
      if (kManifestOptionalPayloadFields.contains(key)) {
        lines.add('');
        continue;
      }
      throw UpdateRejected(
        UpdateRejectionReason.missingField,
        '规范载荷缺少必填字段 $key',
      );
    }
    // 数值/布尔位绝不接收 String：载荷文本相同会让「无密钥改 JSON 类型」
    // 通过验签，而 Python/Rust 会拒绝同一份清单（S1）。
    if (kManifestIntPayloadFields.contains(key)) {
      if (value is! int) {
        throw UpdateRejected(
          UpdateRejectionReason.invalidField,
          '规范载荷字段 $key 必须是 int，实际为 ${value.runtimeType}',
        );
      }
      lines.add(value.toString());
    } else if (kManifestBoolPayloadFields.contains(key)) {
      if (value is! bool) {
        throw UpdateRejected(
          UpdateRejectionReason.invalidField,
          '规范载荷字段 $key 必须是 bool，实际为 ${value.runtimeType}',
        );
      }
      lines.add(value ? 'true' : 'false');
    } else if (value is String) {
      lines.add(value);
    } else {
      throw UpdateRejected(
        UpdateRejectionReason.invalidField,
        '规范载荷字段 $key 类型非法: ${value.runtimeType}',
      );
    }
  }
  return lines.join('\n');
}

/// 校验 schemaVersion 与必填字段（含签名字段是否存在）。
///
/// 这一步在验签之前；任何失败都抛 [UpdateRejected] 供上层拒绝。
void validateManifestShape(Map<String, dynamic> json) {
  // 三端契约：schemaVersion 必须是 JSON int 2。字符串 "2" 的规范载荷文本与 int
  // 完全一致（验签不会失败），若放行就会绕过「JSON 字段类型合法」这一步。
  final schema = json['schemaVersion'];
  if (schema is! int || schema != 2) {
    throw UpdateRejected(
      UpdateRejectionReason.schemaVersion,
      '更新清单 schemaVersion 必须为整数 2，实际为 $schema',
    );
  }
  // 签名先判存在/格式，避免被通用的「缺字段」错误掩盖；类型校验随后照做。
  final signature = json['signature'];
  if (signature == null || signature is! String || signature.isEmpty) {
    throw const UpdateRejected(
      UpdateRejectionReason.missingSignature,
      '更新清单缺少 signature',
    );
  }
  if (!signature.startsWith(kUpdateSignaturePrefix) ||
      !matchesEntirely(
        RegExp(r'^ed25519:[A-Za-z0-9+/]+={0,2}$'),
        signature,
      )) {
    throw const UpdateRejected(
      UpdateRejectionReason.malformedSignature,
      '更新清单 signature 必须以 "ed25519:" 开头且为标准 base64（无空白）',
    );
  }
  // 对**原始 Map** 逐字段锁定 JSON 类型：payload 文本里 "42" 与 42 相同，
  // 只靠 UpdateInfo.fromJson 的转换会放行无密钥的类型改写（S1/S5）。
  for (final key in kManifestPayloadFields) {
    final value = json[key];
    final optional = kManifestOptionalPayloadFields.contains(key);
    if (value == null || !json.containsKey(key)) {
      if (optional) continue;
      throw UpdateRejected(
        UpdateRejectionReason.missingField,
        '更新清单缺少载荷字段 $key',
      );
    }
    if (kManifestIntPayloadFields.contains(key)) {
      if (value is! int) {
        throw UpdateRejected(
          UpdateRejectionReason.invalidField,
          '更新清单字段 $key 必须是 int，实际为 ${value.runtimeType}',
        );
      }
      if (value < 0 || value > kMaxManifestInt) {
        throw UpdateRejected(
          UpdateRejectionReason.invalidField,
          '更新清单字段 $key 超出三端安全整数上界 $kMaxManifestInt: $value',
        );
      }
    } else if (kManifestBoolPayloadFields.contains(key)) {
      if (value is! bool) {
        throw UpdateRejected(
          UpdateRejectionReason.invalidField,
          '更新清单字段 $key 必须是 bool，实际为 ${value.runtimeType}',
        );
      }
    } else if (value is! String) {
      throw UpdateRejected(
        UpdateRejectionReason.invalidField,
        '更新清单字段 $key 必须是字符串，实际为 ${value.runtimeType}',
      );
    } else if (optional && key == 'expiry' && value.isEmpty) {
      // 三端一致：Python manifest_sign.py / Rust 都拒空串 expiry。
      // 不设过期请省略该字段（载荷里缺失即写空行）。
      throw UpdateRejected(
        UpdateRejectionReason.invalidField,
        '更新清单 expiry 不得为空串（应缺失）',
      );
    }
  }
  final channel = json['channel'] as String;
  if (channel != 'stable' && channel != 'beta') {
    throw UpdateRejected(
      UpdateRejectionReason.invalidField,
      '更新清单 channel 必须是 stable/beta，实际为 $channel',
    );
  }
  for (final key in <String>['minSupportedVersion', 'minCliVersion']) {
    final value = json[key];
    if (value == null) continue;
    // 与 Python validate_manifest / Rust is_strict_semver 同口径：
    // 空串不是「缺失」，直接拒；可选字段应当从 JSON 里省略。
    if (value == '' || !isValidVersionPart(value as String)) {
      throw UpdateRejected(
        UpdateRejectionReason.invalidField,
        '更新清单字段 $key 必须是 x.y.z 且不得为空串，实际为 "$value"',
      );
    }
  }
  // 严格类型 + 必填字段（抛 FormatException 时转换成 UpdateRejected）。
  try {
    UpdateInfo.fromJson(json);
  } on FormatException catch (e) {
    throw UpdateRejected(UpdateRejectionReason.invalidField, e.message);
  }
}

/// 验签的详细版本：返回明确失败原因，供上层清缓存 / 记录日志。
Future<UpdateSignatureVerification> verifyManifestDetailed(
  Map<String, dynamic> json, {
  String publicKeyHex = kUpdatePublicKeyHex,
}) async {
  try {
    validateManifestShape(json);
  } on UpdateRejected catch (e) {
    return UpdateSignatureVerification(
      accepted: false,
      failure: e.reason,
      detail: e.message,
    );
  }

  final pubBytes = _decodeHex32(publicKeyHex);
  if (pubBytes == null) {
    return const UpdateSignatureVerification(
      accepted: false,
      failure: UpdateRejectionReason.invalidPublicKey,
      detail: '公钥必须是 32 字节 hex',
    );
  }

  final raw = (json['signature'] as String)
      .substring(kUpdateSignaturePrefix.length);
  final List<int> signatureBytes;
  try {
    signatureBytes = base64.decode(raw);
  } on FormatException catch (e) {
    return UpdateSignatureVerification(
      accepted: false,
      failure: UpdateRejectionReason.malformedSignature,
      detail: 'signature 不是合法 base64: ${e.message}',
    );
  }
  if (signatureBytes.length != 64) {
    return UpdateSignatureVerification(
      accepted: false,
      failure: UpdateRejectionReason.malformedSignature,
      detail: 'Ed25519 签名必须 64 字节，实际 ${signatureBytes.length}',
    );
  }

  final String payload;
  try {
    payload = canonicalManifestPayload(json);
  } on UpdateRejected catch (e) {
    return UpdateSignatureVerification(
      accepted: false,
      failure: e.reason,
      detail: e.message,
    );
  }

  final signature = Signature(
    signatureBytes,
    publicKey: SimplePublicKey(pubBytes, type: KeyPairType.ed25519),
  );
  try {
    final ok = await Ed25519().verify(
      utf8.encode(payload),
      signature: signature,
    );
    return UpdateSignatureVerification(
      accepted: ok,
      failure: ok ? null : UpdateRejectionReason.invalidSignature,
      detail: ok ? null : 'Ed25519 验签失败（清单被篡改或密钥不匹配）',
    );
  } catch (e) {
    return UpdateSignatureVerification(
      accepted: false,
      failure: UpdateRejectionReason.invalidSignature,
      detail: 'Ed25519 验签异常: $e',
    );
  }
}

/// 验签入口。schemaVersion != 2、签名缺失/格式错/密码学失败都返回 false；
/// 需要失败原因时用 [verifyManifestDetailed]。
///
/// [publicKeyHex] 仅用于测试注入固定密钥对，生产走 [kUpdatePublicKeyHex]。
Future<bool> verifyManifestSignature(
  Map<String, dynamic> json, {
  String publicKeyHex = kUpdatePublicKeyHex,
}) async {
  final result = await verifyManifestDetailed(json, publicKeyHex: publicKeyHex);
  return result.accepted;
}

/// 解析并严格校验 URL 的 authority，返回规范化 host。
///
/// `Uri.parse` 会把 `%2E` 解码成 `.`、把部分 Unicode 空白归一化，因此必须在
/// **原始串**上限制 authority 字符集（S6）：
/// - 只允许 `[A-Za-z0-9.:-]`，顺带拒绝 `%`、反斜杠、userinfo、控制/Unicode 空白；
/// - 端口只允许缺省或字面 `:443`（[allow443Port] 为 false 时完全禁止端口）；
/// - 解析出的 host 必须精确等于 authority（或 `host:443`），杜绝编码绕过。
String? checkedUpdateUrlHost(
  String url, {
  required Set<String> allowedSchemes,
  required bool allow443Port,
}) {
  if (url.isEmpty || url.contains('\\')) return null;
  if (RegExp(r'[\s\u0000-\u001f\u007f]').hasMatch(url)) return null;
  final sep = url.indexOf('://');
  if (sep <= 0) return null;
  if (!allowedSchemes.contains(url.substring(0, sep).toLowerCase())) return null;
  final rest = url.substring(sep + 3);
  final end = rest.indexOf(RegExp(r'[/?#]'));
  final authority = end < 0 ? rest : rest.substring(0, end);
  if (authority.isEmpty ||
      !matchesEntirely(RegExp(r'^[A-Za-z0-9.:-]+$'), authority)) {
    return null;
  }
  final uri = Uri.tryParse(url);
  if (uri == null || uri.userInfo.isNotEmpty) return null;
  final host = uri.host.toLowerCase();
  if (host.isEmpty) return null;
  final lower = authority.toLowerCase();
  if (lower != host && !(allow443Port && lower == '$host:443')) return null;
  if (uri.hasPort && (!allow443Port || uri.port != 443)) return null;
  return host;
}

/// 只允许 HTTPS + host 白名单 + 默认端口（与发布端 verify-manifest 同口径）。
/// 重定向的每一跳都要重新调用本函数。
bool isAllowedUpdateUrl(String url) {
  final host = checkedUpdateUrlHost(
    url,
    allowedSchemes: const <String>{'https'},
    allow443Port: true,
  );
  return host != null && kUpdateAllowedHosts.contains(host);
}

/// 是否允许作为更新检查站点的 origin（含端口写法）。
bool isAllowedUpdateHost(String host) =>
    kUpdateAllowedHosts.contains(host.toLowerCase());

/// iOS 商店地址校验（MANIFEST_V2.md §4）：与下载物 URL 白名单相互独立。
///
/// - `https://apps.apple.com/...` / `https://testflight.apple.com/...`：
///   只允许默认 443 端口，禁止 userinfo；
/// - `itms-apps://apps.apple.com/...`（含 `itunes.apple.com`）：
///   同样按 host 精确匹配，不带端口；
/// - 其它 scheme / host 一律拒绝，绝不把用户导向清单指定的任意站点。
bool isAllowedStoreUrl(String url) {
  final host = checkedUpdateUrlHost(
    url,
    allowedSchemes: kUpdateAllowedStoreSchemes.toSet(),
    allow443Port: true,
  );
  if (host == null || !kUpdateAllowedStoreHosts.contains(host)) return false;
  final sep = url.indexOf('://');
  final scheme = url.substring(0, sep).toLowerCase();
  if (scheme != 'https' && scheme != 'itms-apps') return false;
  final rest = url.substring(sep + 3);
  final end = rest.indexOf(RegExp(r'[/?#]'));
  final authority = (end < 0 ? rest : rest.substring(0, end)).toLowerCase();
  // itms-apps 不带端口；https 允许缺省端口或字面 :443。
  if (scheme == 'itms-apps' && authority != host) return false;
  return true;
}

/// 从 URL 派生安全的下载文件名。
///
/// - 只取 basename（Uri.pathSegments 已 percent-decode）；
/// - 字符白名单 `[A-Za-z0-9._-]`，拒绝 `..`、路径分隔符、隐藏文件；
/// - 扩展名必须在 [kUpdateAllowedExtensions] 内；
/// - 任何异常抛 [UpdateRejected]，绝不把用户输入拼进文件路径。
String sanitizeUpdateFileName(String url, String version) {
  if (!isAllowedUpdateUrl(url)) {
    throw UpdateRejected(
      UpdateRejectionReason.invalidUrl,
      '更新 URL 非 HTTPS 白名单地址: $url',
    );
  }
  final uri = Uri.parse(url);
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segments.isEmpty) {
    throw UpdateRejected(
      UpdateRejectionReason.invalidFileName,
      '更新 URL 没有文件名 (version=$version)',
    );
  }
  final name = segments.last;
  bool invalid() => name.isEmpty ||
      name.length > 200 ||
      name.startsWith('.') ||
      name.contains('..') ||
      !matchesEntirely(RegExp(r'^[A-Za-z0-9._-]+$'), name);
  if (invalid()) {
    throw UpdateRejected(
      UpdateRejectionReason.invalidFileName,
      '更新文件名包含非法字符或路径穿越: $name (version=$version)',
    );
  }
  final lower = name.toLowerCase();
  if (!kUpdateAllowedExtensions.any((ext) => lower.endsWith(ext))) {
    throw UpdateRejected(
      UpdateRejectionReason.invalidFileName,
      '更新文件扩展名不在白名单: $name (version=$version)',
    );
  }
  return name;
}

List<int>? _decodeHex32(String hex) {
  if (!matchesEntirely(RegExp(r'^[0-9a-fA-F]{64}$'), hex)) return null;
  final normalized = hex.toLowerCase();
  return List<int>.generate(
    32,
    (i) => int.parse(normalized.substring(i * 2, i * 2 + 2), radix: 16),
  );
}

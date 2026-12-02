/// 应用启动参数与深链解析（D7 / D24 第 1 条）。
library;

import 'dart:convert';

/// 预览 / 安装后打开应用的启动参数。
class MiniAppLaunch {
  const MiniAppLaunch({
    required this.appId,
    this.draftId,
    this.page = 'home',
    this.workspace = false,
    this.preview = false,
    this.sessionId,
    this.title,
    this.peerId,
    this.previewSessionToken,
  });

  final String appId;
  final String? draftId;
  final String page;
  final bool workspace;
  final bool preview;
  final String? sessionId;
  final String? title;
  final String? peerId;
  final String? previewSessionToken;

  bool get isPreview => preview || draftId != null || workspace;
}

final RegExp _kBase64UrlQuery = RegExp(r'^[A-Za-z0-9_-]+=*$');
final RegExp _kBase64UrlValue = RegExp(r'^[A-Za-z0-9_-]+=*$');

/// 与主机 `package.rs` freeze 上限一致：200 个文件、单文件 2 MiB、整包 5 MiB。
const int kMiniAppMaxPackageFiles = 200;
const int kMiniAppMaxPackageFileBytes = 2 * 1024 * 1024;
const int kMiniAppMaxPackageTotalBytes = 5 * 1024 * 1024;
const int kMiniAppMaxPackageRelBytes = 256;

/// 包文件校验结果。`error` 非空时 `files` 恒为空，避免把畸形主机数据
/// 静默映射成「没有包文件」；`displayError` 带可用于 UI 的错误码前缀。
class MiniAppPackageFilesValidation {
  const MiniAppPackageFilesValidation.valid(this.files)
      : error = null,
        errorCode = null;

  const MiniAppPackageFilesValidation.invalid(
    this.error, {
    this.errorCode = 'E_INPUT_INVALID',
  }) : files = const <List<String>>[];

  final List<List<String>> files;
  final String? error;
  final String? errorCode;

  bool get isValid => error == null;

  String? get displayError =>
      error == null ? null : '${errorCode ?? 'E_INPUT_INVALID'}: $error';
}

List<int>? _decodeBase64Url(String value) {
  if (value.isEmpty || !_kBase64UrlValue.hasMatch(value)) return null;
  try {
    var padded = value;
    final remainder = padded.length % 4;
    if (remainder != 0) {
      padded = padded.padRight(padded.length + 4 - remainder, '=');
    }
    return base64Url.decode(padded);
  } catch (_) {
    return null;
  }
}

bool _isAsciiLetter(int codeUnit) =>
    (codeUnit >= 65 && codeUnit <= 90) ||
    (codeUnit >= 97 && codeUnit <= 122);

/// 与主机 `install_chain.rs::valid_package_path` 对齐：拒绝对路径 / 盘符 /
/// 反斜杠 / 任何 `..` / NUL / 空段 / `.` 段。
bool _validPackageRel(String rel) {
  if (rel.isEmpty ||
      rel.length > kMiniAppMaxPackageRelBytes ||
      rel.startsWith('/') ||
      rel.contains('..') ||
      rel.contains('\\') ||
      rel.contains('\u0000')) {
    return false;
  }
  if (rel.length >= 2 &&
      _isAsciiLetter(rel.codeUnitAt(0)) &&
      rel.codeUnitAt(1) == 0x3A) {
    return false;
  }
  for (final segment in rel.split('/')) {
    if (segment.isEmpty || segment == '.' || segment == '..') return false;
  }
  return true;
}

/// 把主机给回的 `package_files` 规范化成 `[[rel, b64url], ...]`。
///
/// App 侧提前做形状 / base64url 解码 / 路径 / 条目数 / 大小 / 必备文件检查，
/// 避免把畸形数组塞进 192 KiB 帧，最后才在主机第一步报一个误导性的
/// `E_CACHE_TAMPERED`。`allowEmpty` 只给 E1-2 旧主机结果 / 大包带外提示用；
/// 深链 `pkg` 与安装帧必须非空且完整。
MiniAppPackageFilesValidation validateMiniAppPackageFiles(
  Object? raw, {
  bool allowEmpty = false,
}) {
  if (raw == null) {
    return allowEmpty
        ? const MiniAppPackageFilesValidation.valid(<List<String>>[])
        : const MiniAppPackageFilesValidation.invalid('缺 package_files');
  }
  if (raw is! List) {
    return const MiniAppPackageFilesValidation.invalid(
      'package_files 必须是 [[相对路径, base64url(bytes)], …] 数组',
    );
  }
  if (raw.isEmpty) {
    return allowEmpty
        ? const MiniAppPackageFilesValidation.valid(<List<String>>[])
        : const MiniAppPackageFilesValidation.invalid(
            'package_files 为空，需带外传递 / 本批不支持',
          );
  }
  if (raw.length > kMiniAppMaxPackageFiles) {
    return const MiniAppPackageFilesValidation.invalid(
      '包内条目数超过 $kMiniAppMaxPackageFiles',
      errorCode: 'E_PAYLOAD_TOO_LARGE',
    );
  }
  final files = <List<String>>[];
  final seen = <String>{};
  var totalBytes = 0;
  for (final entry in raw) {
    if (entry is! List || entry.length != 2) {
      return const MiniAppPackageFilesValidation.invalid(
        'package_files 每项必须是 [相对路径, base64url(bytes)] 二元组',
      );
    }
    final rel = entry[0];
    final bytes = entry[1];
    if (rel is! String || bytes is! String) {
      return const MiniAppPackageFilesValidation.invalid(
        'package_files 的 rel 与文件字节都必须是字符串',
      );
    }
    if (!_validPackageRel(rel)) {
      return MiniAppPackageFilesValidation.invalid('包内路径不合法: $rel');
    }
    if (!seen.add(rel)) {
      return MiniAppPackageFilesValidation.invalid('package_files 里出现重复路径: $rel');
    }
    final decoded = _decodeBase64Url(bytes);
    if (decoded == null || decoded.isEmpty) {
      return MiniAppPackageFilesValidation.invalid(
        '$rel 的文件字节不是合法且非空的 base64url',
      );
    }
    if (decoded.length > kMiniAppMaxPackageFileBytes) {
      return MiniAppPackageFilesValidation.invalid(
        '单文件超过 2 MiB: $rel',
        errorCode: 'E_PAYLOAD_TOO_LARGE',
      );
    }
    totalBytes += decoded.length;
    if (totalBytes > kMiniAppMaxPackageTotalBytes) {
      return const MiniAppPackageFilesValidation.invalid(
        '整包超过 5 MiB 上限',
        errorCode: 'E_PAYLOAD_TOO_LARGE',
      );
    }
    files.add(<String>[rel, bytes]);
  }
  if (!seen.contains('signature.json') || !seen.contains('app.json')) {
    return const MiniAppPackageFilesValidation.invalid(
      '包里必须同时有 signature.json 与 app.json',
    );
  }
  return MiniAppPackageFilesValidation.valid(files);
}

/// 兼容便利函数：形状非法返回 null。需要明确错误文案时用
/// [validateMiniAppPackageFiles]。
List<List<String>>? normalizeMiniAppPackageFiles(Object? raw) {
  final check = validateMiniAppPackageFiles(raw);
  return check.isValid ? check.files : null;
}

/// 解码分享链接里的 `pkg`：base64url(规范化 JSON 数组)。
/// 查询串不允许 `%`，编码值只允许 base64url 与末尾 padding；
/// 解码后的数组必须过完整包文件校验。
List<List<String>>? decodeMiniAppPackageFiles(String? encoded) {
  if (encoded == null || !_kBase64UrlQuery.hasMatch(encoded)) return null;
  final bytes = _decodeBase64Url(encoded);
  if (bytes == null) return null;
  try {
    final decoded = jsonDecode(utf8.decode(bytes));
    final check = validateMiniAppPackageFiles(decoded);
    return check.isValid ? check.files : null;
  } catch (_) {
    return null;
  }
}

/// 安装帧里剥离 `&pkg=...`，保留 `source` / `p` 与原有查询顺序。
///
/// 主机 `share_material_from_frame` 优先消费帧内联 `package_files`，
/// `pkg_in_link` 只是结果字段、不是闸门；把同一份包字节同时放在链接和
/// `package_files` 里会让中等包超过 192 KiB 帧上限并在 App 侧被
/// `E_PAYLOAD_TOO_LARGE` 拒掉。这里只删 `pkg`，不改签名载荷 `p`。
String stripMiniAppPackageQuery(String link) {
  final marker = link.indexOf('?');
  if (marker < 0) return link;
  final prefix = link.substring(0, marker + 1);
  final retained = link.substring(marker + 1).split('&').where((part) {
    final separator = part.indexOf('=');
    final key = separator < 0 ? part : part.substring(0, separator);
    return key != 'pkg';
  }).toList(growable: false);
  return '$prefix${retained.join('&')}';
}

Map<String, String>? _rawQuery(String query) {
  if (query.isEmpty) return null;
  final values = <String, String>{};
  for (final part in query.split('&')) {
    if (part.isEmpty) return null;
    final separator = part.indexOf('=');
    final key = separator < 0 ? part : part.substring(0, separator);
    final value = separator < 0 ? '' : part.substring(separator + 1);
    // 同名的 p / pkg 会让签名载荷与包字节出现歧义，直接判畸形。
    if (key.isEmpty || values.containsKey(key)) return null;
    values[key] = value;
  }
  return values;
}

/// `shepaw://app/<id>/preview?draft=<draft_id>`。
abstract final class MiniAppDeepLink {
  static const scheme = 'shepaw';
  static const host = 'app';

  static MiniAppLaunch? parse(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme != scheme || uri.host != host) return null;
    final segments = uri.pathSegments;
    if (segments.isEmpty) return null;
    final appId = segments.first;
    if (appId.isEmpty) return null;
    final preview = segments.length > 1 && segments[1] == 'preview';
    final workspace = uri.queryParameters['source'] == 'workspace';
    return MiniAppLaunch(
      appId: appId,
      draftId: uri.queryParameters['draft'],
      page: uri.queryParameters['page'] ?? 'home',
      workspace: workspace,
      preview: preview,
      sessionId: uri.queryParameters['session'],
      title: uri.queryParameters['title'],
      peerId: uri.queryParameters['peer'],
      previewSessionToken: uri.queryParameters['token'],
    );
  }
}

/// P2-E1-2 分享二维码 / 链接：
/// `shepaw://app/<id>/share?source=group|link&p=<base64url(compact JSON)>[&pkg=<b64url>]`。
/// `p` 是主机 `share.create` 产出的自包含签名载荷，`pkg` 是 E1-4 追加的
/// 内联包字节；二维码文本就是整条 URI。主机保证 `pkg` 在 `p` 之后，解析
/// 本身按 key 读取，不受顺序影响。
class MiniAppShareDeepLink {
  const MiniAppShareDeepLink({
    required this.raw,
    required this.appId,
    required this.source,
    required this.payloadB64,
    this.packageB64,
    this.packageFiles = const <List<String>>[],
  });

  final String raw;
  final String appId;
  final String source;
  final String payloadB64;
  final String? packageB64;
  final List<List<String>> packageFiles;

  bool get hasInlinePackage => packageB64 != null;

  static MiniAppShareDeepLink? parse(String raw) {
    final text = raw.trim();
    final uri = Uri.tryParse(text);
    if (uri == null ||
        uri.scheme != MiniAppDeepLink.scheme ||
        uri.host != MiniAppDeepLink.host ||
        uri.path.contains('%') ||
        uri.query.contains('%')) {
      return null;
    }
    final segments = uri.pathSegments;
    if (segments.length != 2 || segments[1] != 'share') return null;
    final appId = segments.first;
    final query = _rawQuery(uri.query);
    if (query == null) return null;
    final unknownKey = query.keys
        .any((key) => key != 'source' && key != 'p' && key != 'pkg');
    final source = query['source'];
    final payloadB64 = query['p'];
    final packageB64 = query['pkg'];
    if (appId.isEmpty ||
        appId.contains('%') ||
        source == null ||
        (source != 'group' && source != 'link') ||
        payloadB64 == null ||
        !_kBase64UrlQuery.hasMatch(payloadB64) ||
        unknownKey) {
      return null;
    }
    var packageFiles = <List<String>>[];
    if (packageB64 != null) {
      if (!_kBase64UrlQuery.hasMatch(packageB64)) return null;
      final decoded = decodeMiniAppPackageFiles(packageB64);
      if (decoded == null) return null;
      packageFiles = decoded;
    }
    return MiniAppShareDeepLink(
      raw: text,
      appId: appId,
      source: source,
      payloadB64: payloadB64,
      packageB64: packageB64,
      packageFiles: packageFiles,
    );
  }
}

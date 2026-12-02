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
final RegExp _kBase64UrlValue = RegExp(r'^[A-Za-z0-9_-]*=*$');

/// 把主机给回的 `package_files` 规范化成 `[[rel, b64url], ...]`。
///
/// 重复 rel 会让主机无法按路径字典序重算包 hash；这里提前拒绝，避免
/// 把畸形数组塞进 192 KiB 帧再等主机回错。返回 null 表示形状非法。
List<List<String>>? normalizeMiniAppPackageFiles(Object? raw) {
  if (raw == null) return <List<String>>[];
  if (raw is! List) return null;
  final files = <List<String>>[];
  final seen = <String>{};
  for (final entry in raw) {
    if (entry is! List || entry.length != 2) return null;
    final rel = entry[0];
    final bytes = entry[1];
    if (rel is! String ||
        bytes is! String ||
        rel.isEmpty ||
        !_kBase64UrlValue.hasMatch(bytes) ||
        !seen.add(rel)) {
      return null;
    }
    files.add(<String>[rel, bytes]);
  }
  return files;
}

/// 解码分享链接里的 `pkg`：base64url(规范化 JSON 数组)。
/// 查询串不允许 `%`，编码值只允许 base64url 与末尾 padding；
/// 解码后的数组必须是无重复 `[rel, b64url]` 二元组。
List<List<String>>? decodeMiniAppPackageFiles(String? encoded) {
  if (encoded == null || !_kBase64UrlQuery.hasMatch(encoded)) return null;
  try {
    var padded = encoded;
    final remainder = padded.length % 4;
    if (remainder != 0) {
      padded = padded.padRight(padded.length + 4 - remainder, '=');
    }
    final decoded = jsonDecode(utf8.decode(base64Url.decode(padded)));
    return normalizeMiniAppPackageFiles(decoded);
  } catch (_) {
    return null;
  }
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

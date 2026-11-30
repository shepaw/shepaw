/// 应用启动参数与深链解析（D7 / D24 第 1 条）。
library;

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
/// `shepaw://app/<id>/share?source=group|link&p=<base64url(compact JSON)>`。
/// `p` 是主机 `share.create` 产出的自包含签名载荷，二维码文本就是整条 URI。
class MiniAppShareDeepLink {
  const MiniAppShareDeepLink({
    required this.raw,
    required this.appId,
    required this.source,
    required this.payloadB64,
  });

  final String raw;
  final String appId;
  final String source;
  final String payloadB64;

  static MiniAppShareDeepLink? parse(String raw) {
    final text = raw.trim();
    final uri = Uri.tryParse(text);
    if (uri == null ||
        uri.scheme != MiniAppDeepLink.scheme ||
        uri.host != MiniAppDeepLink.host) {
      return null;
    }
    final segments = uri.pathSegments;
    if (segments.length < 2 || segments[1] != 'share') return null;
    final appId = segments.first;
    final source = uri.queryParameters['source'];
    final payloadB64 = uri.queryParameters['p'];
    final unknownKey = uri.queryParameters.keys
        .any((key) => key != 'source' && key != 'p');
    final validPayload = payloadB64 != null &&
        RegExp(r'^[A-Za-z0-9_-]+=*$').hasMatch(payloadB64);
    if (appId.isEmpty ||
        appId.contains('%') ||
        source == null ||
        (source != 'group' && source != 'link') ||
        payloadB64 == null ||
        payloadB64.isEmpty ||
        !validPayload ||
        unknownKey) {
      return null;
    }
    return MiniAppShareDeepLink(
      raw: text,
      appId: appId,
      source: source,
      payloadB64: payloadB64,
    );
  }
}

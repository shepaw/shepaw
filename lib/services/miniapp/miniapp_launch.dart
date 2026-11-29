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

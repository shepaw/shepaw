/// 预览 / 应用深链路由：`shepaw://app/<id>/preview?draft=<draft_id>`。
library;

import 'package:flutter/material.dart';

import '../../services/miniapp/miniapp_launch.dart';
import '../../services/miniapp/miniapp_session.dart';
import '../../services/miniapp/miniapp_share_service.dart';
import 'miniapp_host_screen.dart';
import 'miniapp_share_landing_screen.dart';

abstract final class MiniAppPreviewRoute {
  static const String key = '/miniapp-preview';
  static const String shareKey = '/miniapp-share-landing';

  /// 解析深链并构造路由；不是应用深链时返回 null。
  /// 分享链接必须先于预览链接识别，否则 `/share` 会被当成普通已装应用深链。
  static Route<void>? routeFor(
    String raw, {
    MiniAppSession? session,
    MiniAppShareService? shareService,
  }) {
    final share = MiniAppShareDeepLink.parse(raw);
    if (share != null) {
      return MaterialPageRoute<void>(
        settings: const RouteSettings(name: shareKey),
        builder: (_) => MiniAppShareLandingScreen(
          link: share.raw,
          source: share.source,
          service: shareService,
        ),
      );
    }
    final launch = MiniAppDeepLink.parse(raw);
    if (launch == null) return null;
    return MaterialPageRoute<void>(
      settings: const RouteSettings(name: key),
      builder: (_) => MiniAppHostScreen(launch: launch, session: session),
    );
  }

  static Future<void> open(
    BuildContext context,
    MiniAppLaunch launch, {
    MiniAppSession? session,
  }) {
    return Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: key),
        builder: (_) => MiniAppHostScreen(launch: launch, session: session),
      ),
    );
  }

  static Future<void> openUri(
    BuildContext context,
    String raw, {
    MiniAppSession? session,
    MiniAppShareService? shareService,
  }) async {
    final route = routeFor(raw, session: session, shareService: shareService);
    if (route == null) return;
    await Navigator.of(context, rootNavigator: true).push(route);
  }
}

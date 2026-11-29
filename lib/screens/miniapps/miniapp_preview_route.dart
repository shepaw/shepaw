/// 预览 / 应用深链路由：`shepaw://app/<id>/preview?draft=<draft_id>`。
library;

import 'package:flutter/material.dart';

import '../../services/miniapp/miniapp_launch.dart';
import '../../services/miniapp/miniapp_session.dart';
import 'miniapp_host_screen.dart';

abstract final class MiniAppPreviewRoute {
  static const String key = '/miniapp-preview';

  /// 解析深链并构造路由；不是应用深链时返回 null。
  static Route<void>? routeFor(String raw, {MiniAppSession? session}) {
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
  }) async {
    final route = routeFor(raw, session: session);
    if (route == null) return;
    await Navigator.of(context, rootNavigator: true).push(route);
  }
}

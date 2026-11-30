import 'package:flutter/material.dart';

/// 登录 / 配对 / 启动这些门页。
///
/// 这些页面上既不能显示审核条，也不能让通知 / 深链直接推进聊天：手机冷启动
/// 时有效 token 和登录页可以同时存在，登录页才是用户这次会话的入口。
const loginGateRoutes = <String>{
  '/',
  '/setup',
  '/login',
  '/host-setup',
  '/welcome',
  '/host-install',
  '/create-password',
  '/setup-done',
  '/pouch-init',
  '/pouch-unlock',
  '/unlock',
  '/app-locked',
  '/remote-connect',
  '/phone-login',
};

/// `MaterialApp.routes` 里登记过的具名路由。
///
/// 和 `lib/main.dart` 的 `routes` 必须一致。单测会把源码里的
/// `pushNamed` / `pushReplacementNamed` 字面量对到这张表上，
/// 避免再出现指向未定义路由的入口。
const appNamedRoutes = <String>{
  '/setup',
  '/login',
  '/welcome',
  '/host-install',
  '/create-password',
  '/setup-done',
  '/host-setup',
  '/pouch-init',
  '/pouch-unlock',
  '/unlock',
  '/app-locked',
  '/remote-connect',
  '/phone-login',
  '/home',
  // main.dart 的 routes 里已注册（miniapp 深链预览入口），表必须同步，
  // 否则 named_routes_test 的「路由表 ↔ pushNamed 字面量」闸门会红。
  '/miniapp-preview',
};

/// 具名门页之外（聊天、主页等）不算门页。无名路由默认按登录后处理。
bool isLoginGateRoute(String? routeName) {
  final name = routeName?.trim() ?? '';
  if (name.isEmpty) return false;
  return loginGateRoutes.contains(name);
}

/// 记录根 Navigator 当前是否停在门页上，供审核条和深链校验共用。
class RouteGateObserver extends NavigatorObserver {
  RouteGateObserver();

  static final RouteGateObserver instance = RouteGateObserver();

  /// 启动时先当作门页处理，等第一张路由压栈后再判定。
  static final ValueNotifier<bool> onGate = ValueNotifier<bool>(true);

  Route<dynamic>? _topRoute;

  void _apply(Route<dynamic>? route) {
    // 弹窗 / 底部弹层沿用底下的页面：登录页上的弹窗不能把审核条带出来。
    if (route is PopupRoute) return;
    _topRoute = route;
    if (route == null) {
      onGate.value = true;
      return;
    }
    onGate.value = isLoginGateRoute(route.settings.name);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _apply(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _apply(previousRoute);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (_topRoute != null && oldRoute != null && oldRoute != _topRoute) return;
    _apply(newRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // pushNamedAndRemoveUntil('/home', (_) => false) 会先 didPush('/home')，
    // 再 didRemove 底下的旧路由（其 previousRoute 为 null）。移除非栈顶路由时
    // 不能把 onGate 改回旧路由或 null 的状态。
    if (_topRoute != null && route != _topRoute) return;
    _apply(previousRoute);
  }

  @override
  void didChangeTop(
    Route<dynamic> topRoute,
    Route<dynamic>? previousTopRoute,
  ) =>
      _apply(topRoute);
}

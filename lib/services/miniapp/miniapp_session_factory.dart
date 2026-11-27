/// 会话工厂：Phase 0 默认用内存 mock 执行器；P0-7 的预览会话落地后在这里
/// 换成 `MiniAppBridge`（`app` 帧 → `MiniAppHostExecutor`）。
library;

import 'miniapp_launch.dart';
import 'miniapp_mock_host.dart';
import 'miniapp_runtime.dart';
import 'miniapp_session.dart';

class MiniAppSessionFactory {
  MiniAppSession create({
    required MiniAppLaunch launch,
    void Function(MiniAppRuntimeEffect effect)? onEffect,
    void Function()? onCloseRequested,
  }) {
    final host = MiniAppMockHost();
    final runtime = host.buildRuntime(appId: launch.appId);
    return MiniAppSession(
      runtime: runtime,
      launch: launch,
      onEffect: onEffect,
      onCloseRequested: onCloseRequested,
    );
  }
}

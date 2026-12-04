/// P0-9 widget 测试用的最小会话。
library;

import 'package:shepaw/services/miniapp/miniapp_launch.dart';
import 'package:shepaw/services/miniapp/miniapp_runtime.dart';
import 'package:shepaw/services/miniapp/miniapp_session.dart';

class NoopMiniAppHostExecutor implements MiniAppHostExecutor {
  @override
  Future<MiniAppHostOutcome> invoke(MiniAppHostInvoke request) async =>
      const MiniAppHostOutcome();

  @override
  Future<MiniAppHostOutcome> eval(MiniAppHostEval request) async =>
      const MiniAppHostOutcome();
}

Map<String, Object?> slot(String id) => <String, Object?>{r'$slot': id};

MiniAppBinding binding(
  MiniAppBindingKind kind,
  String expr, {
  List<String> deps = const <String>[],
}) {
  return MiniAppBinding(kind: kind, expr: expr, deps: deps, type: 'any');
}

MiniAppSession testSession({
  Object? tree,
  Map<String, Object?> data = const <String, Object?>{},
  Map<String, MiniAppBinding> bindings = const <String, MiniAppBinding>{},
  Map<String, Object?> derived = const <String, Object?>{},
  List<String> allowedImageHosts = const <String>[],
  bool networkImagesAllowed = false,
  List<MiniAppRuntimeEffect> rootEffects = const <MiniAppRuntimeEffect>[],
  String page = 'home',
  String title = '测试页',
  List<String> grantedNetworkPermissions = const <String>[],
}) {
  final def = MiniAppPageDef(
    data: data,
    tree: tree,
    bindings: bindings,
    derived: derived,
  );
  final runtime = MiniAppRuntime(
    config: MiniAppRuntimeConfig(
      appId: 'test',
      rootPage: page,
      pages: <String, MiniAppPageDef>{page: def},
      allowedImageHosts: allowedImageHosts,
      networkImagesAllowed: networkImagesAllowed,
      rootEffects: rootEffects,
    ),
    executor: NoopMiniAppHostExecutor(),
  );
  return MiniAppSession(
    runtime: runtime,
    launch: MiniAppLaunch(appId: 'test', page: page, title: title),
    grantedNetworkPermissions: grantedNetworkPermissions,
  );
}

library;

import '../../service_locator.dart';
import 'miniapp_bridge.dart';
import 'miniapp_install_service.dart';
import 'miniapp_installed_executor.dart';
import 'miniapp_launch.dart';
import 'miniapp_runtime.dart';
import 'miniapp_session.dart';
import '../../peer/models/app_frames.dart';
import '../../peer/services/peer_connection_manager.dart';

class MiniAppSessionFactory {
  MiniAppSessionFactory({
    MiniAppBridge Function(MiniAppLaunch launch)? bridgeFactory,
    MiniAppInstallService? installService,
  })  : _bridgeFactory = bridgeFactory ?? _defaultBridge,
        _installService = installService;

  final MiniAppBridge Function(MiniAppLaunch launch) _bridgeFactory;
  final MiniAppInstallService? _installService;

  Future<MiniAppSession> create({
    required MiniAppLaunch launch,
    void Function(MiniAppRuntimeEffect effect)? onEffect,
    void Function()? onCloseRequested,
  }) async {
    if (launch.isPreview) {
      final bridge = _bridgeFactory(launch);
      late final Map<String, Object?> rendered;
      try {
        await bridge.openPreview();
        rendered = await bridge.render();
      } catch (_) {
        await bridge.close();
        rethrow;
      }
      final pages = _pages(rendered['pages']);
      final rootPage = rendered['page'] as String? ?? launch.page;
      pages.putIfAbsent(rootPage, () => const MiniAppPageDef());
      final rootDef = pages[rootPage]!;
      pages[rootPage] = MiniAppPageDef(
        data: rootDef.data,
        tree: rootDef.tree,
        bindings: rootDef.bindings,
        derived: _objectMap(rendered['derived']),
        list: rootDef.list,
        lists: rootDef.lists,
      );
      final networkHosts = _effectiveNetworkHosts(
        rendered['network'],
        rendered['permissions'],
      );
      final config = MiniAppRuntimeConfig(
        appId: launch.appId,
        appSessionId: launch.sessionId ?? bridge.previewSessionToken,
        rootPage: rootPage,
        openPages: false,
        pages: pages,
        actions: _actions(rendered['actions']),
        rootState: _objectMap(rendered['state']),
        rootRevision: _intValue(rendered['baseRevision']) ?? 0,
        rootEffects: (rendered['effects'] is List)
            ? (rendered['effects'] as List)
                .whereType<Map>()
                .map(
                  (effect) => MiniAppRuntimeEffect.fromJson(
                    effect.map<String, Object?>(
                      (key, value) => MapEntry(key.toString(), value),
                    ),
                  ),
                )
                .toList(growable: false)
            : const <MiniAppRuntimeEffect>[],
        env: MiniAppRuntimeEnv(
          now: DateTime.now().toUtc().toIso8601String(),
          timezone: 'UTC',
          platform: 'flutter',
          locale: 'zh-CN',
          theme: 'light',
        ),
        allowedImageHosts: networkHosts,
        networkImagesAllowed: networkHosts.isNotEmpty,
      );
      final runtime = MiniAppRuntime(config: config, executor: bridge);
      final session = MiniAppSession(
        runtime: runtime,
        launch: launch,
        onEffect: onEffect,
        onCloseRequested: onCloseRequested,
      );
      return session;
    }

    // 已安装应用（深链 / 应用卡片没有 draftId）：走 open 换
    // install_session_token，再按主机 render 结果装配镜像会话。
    // 不注入的话，非预览深链会直接落到错误浮层。
    final installService = _installService ??
        (getIt.isRegistered<MiniAppInstallService>()
            ? getIt<MiniAppInstallService>()
            : MiniAppInstallService());
    return MiniAppInstalledSessions.open(
      service: installService,
      appId: launch.appId,
      page: launch.page,
      title: launch.title,
      onEffect: onEffect,
      onCloseRequested: onCloseRequested,
    );
  }

  static MiniAppBridge _defaultBridge(MiniAppLaunch launch) {
    final manager = PeerConnectionManager.instance;
    final explicit = launch.peerId?.trim() ?? '';
    final active = manager.activeHostPeerId?.trim() ?? '';
    final connected = manager.connectedPeerIds;
    final fallback = connected.length == 1 ? connected.single : '';
    final peerId = explicit.isNotEmpty
        ? explicit
        : active.isNotEmpty
            ? active
            : fallback;
    if (peerId.isEmpty) {
      throw const AppFrameException(
        'E_OFFLINE',
        '找不到当前应用所属的主机连接',
      );
    }
    return MiniAppBridge(
      launch: launch,
      peerId: peerId,
      previewSessionToken: launch.previewSessionToken,
    );
  }

  static Map<String, MiniAppPageDef> _pages(Object? raw) {
    if (raw is! Map) return <String, MiniAppPageDef>{};
    final out = <String, MiniAppPageDef>{};
    raw.forEach((key, value) {
      if (value is Map) {
        out[key.toString()] = MiniAppPageDef.fromJson(_objectMap(value));
      }
    });
    return out;
  }

  static Map<String, MiniAppActionDef>? _actions(Object? raw) {
    if (raw is! Map) return null;
    final out = <String, MiniAppActionDef>{};
    raw.forEach((key, value) {
      if (value is Map) {
        out[key.toString()] = MiniAppActionDef.fromJson(_objectMap(value));
      }
    });
    return out;
  }

  static Map<String, Object?> _objectMap(Object? value) {
    if (value is! Map) return <String, Object?>{};
    return value.map<String, Object?>(
      (key, item) => MapEntry(key.toString(), item),
    );
  }

  static List<String> _strings(Object? value) {
    if (value is! List) return const <String>[];
    return value.whereType<String>().toList(growable: false);
  }

  static List<String> _effectiveNetworkHosts(
    Object? network,
    Object? permissions,
  ) {
    final manifestHosts = _strings(
      network is Map ? network['allow'] : null,
    ).map((host) => host.toLowerCase()).toSet();
    final grantedHosts = _strings(permissions)
        .where((permission) => permission.startsWith('net.request:'))
        .map((permission) =>
            permission.substring('net.request:'.length).toLowerCase())
        .where((host) => host.isNotEmpty)
        .toSet();
    final effective = <String>{};
    for (final manifest in manifestHosts) {
      for (final granted in grantedHosts) {
        if (manifest == granted) {
          effective.add(manifest);
        } else if (!manifest.startsWith('*.') &&
            _hostMatchesRule(manifest, granted)) {
          effective.add(manifest);
        } else if (!granted.startsWith('*.') &&
            _hostMatchesRule(granted, manifest)) {
          effective.add(granted);
        }
      }
    }
    return effective.toList(growable: false);
  }

  static bool _hostMatchesRule(String host, String rule) {
    if (rule.startsWith('*.')) {
      final suffix = rule.substring(1);
      return host.endsWith(suffix) &&
          host.length > suffix.length &&
          !host.substring(0, host.length - suffix.length).contains('.');
    }
    return host == rule;
  }

  static int? _intValue(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return null;
  }
}

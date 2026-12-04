/// 已安装应用的主机帧执行器（P1-2）。
///
/// 与 `MiniAppBridge` 同构，但运行时帧带 `install_session_token`，
/// 而不是 preview token；`render` 由 `MiniAppInstalledSessions.open`
/// 在装配会话前单独取一次。主机是唯一执行方，App 侧运行时只是镜像
/// （D1 / D24 第 4 条）。
library;

import 'miniapp_install_service.dart';
import 'miniapp_launch.dart';
import 'miniapp_runtime.dart';
import 'miniapp_session.dart';

class MiniAppInstalledExecutor
    implements
        MiniAppHostExecutor,
        MiniAppHandlerExecutor,
        MiniAppHostExecutorLifecycle,
        MiniAppHostPeerSource {
  MiniAppInstalledExecutor({
    required this.service,
    required this.appId,
    required this.installSessionToken,
  });

  final MiniAppInstallService service;
  final String appId;
  final String installSessionToken;

  @override
  String get hostPeerId => service.hostPeerId;

  @override
  Future<MiniAppHostOutcome> invoke(MiniAppHostInvoke request) {
    return _request(
      'invoke',
      <String, Object?>{
        'page': request.pageId,
        'page_session_id': request.pageSessionId,
        'instance_id': request.instanceId,
        'action': request.actionId,
        'action_id': request.actionId,
        'input': request.input,
        'stateSubset': request.stateSubset,
        'revision': request.revision,
        'env': request.env.toJson(),
      },
      requestId: request.requestId,
    );
  }

  @override
  Future<MiniAppHostOutcome> eval(MiniAppHostEval request) {
    return _request(
      'eval',
      <String, Object?>{
        'page': request.pageId,
        'page_session_id': request.pageSessionId,
        'instance_id': request.instanceId,
        'changedPaths': request.changedPaths,
        'stateSubset': request.stateSubset,
        'revision': request.revision,
        'env': request.env.toJson(),
      },
      requestId: request.requestId,
    );
  }

  @override
  Future<MiniAppHostOutcome> executeHandler(MiniAppHostHandler request) {
    return _request(
      'handler',
      <String, Object?>{
        'page': request.pageId,
        'page_session_id': request.pageSessionId,
        'instance_id': request.instanceId,
        'node_id': request.nodeId,
        'event_name': request.eventName,
        'item': request.item,
        'event': request.event,
        'input': request.input,
        'stateSubset': request.stateSubset,
        'revision': request.revision,
        'env': request.env.toJson(),
      },
      requestId: request.requestId,
    );
  }

  @override
  Future<void> close() async {}

  Future<MiniAppHostOutcome> _request(
    String op,
    Map<String, Object?> fields, {
    required String requestId,
  }) async {
    try {
      final result = await service.runtime(
        op: op,
        appId: appId,
        installSessionToken: installSessionToken,
        fields: fields,
        requestId: requestId,
      );
      return MiniAppHostOutcome.fromJson(result);
    } on MiniAppInstallException catch (error) {
      // 拒绝授权 / 包校验失败只变成浮层，应用已经打开的页面不受影响
      // （P1-2 验收：E_PERMISSION_DENIED 后应用仍能打开）。
      return MiniAppHostOutcome(
        error: MiniAppRuntimeError(code: error.code, message: error.message),
      );
    } catch (error) {
      return MiniAppHostOutcome(
        error: MiniAppRuntimeError(code: 'E_OFFLINE', message: '$error'),
      );
    }
  }
}

/// 打开一个已安装应用：`open` 换会话令牌 → `render` 取冻结页面树 →
/// 组装本地镜像会话，后续 invoke/eval/handler 都经
/// [MiniAppInstalledExecutor]。
abstract final class MiniAppInstalledSessions {
  static Future<MiniAppSession> open({
    required MiniAppInstallService service,
    required String appId,
    String page = 'home',
    String? title,
    void Function(MiniAppRuntimeEffect effect)? onEffect,
    void Function()? onCloseRequested,
  }) async {
    final opened = await service.open(appId);
    if (opened.installSessionToken.isEmpty) {
      throw const MiniAppInstallException(
        'E_APP_NOT_INSTALLED',
        '主机没有签发 install_session_token',
      );
    }
    final entry = opened.manifest['entry'];
    // 深链带 ?page= 时优先按目标页打开；否则用 manifest 的 entry。
    final requested = page.trim();
    final pageId = requested.isNotEmpty
        ? requested
        : (entry is String && entry.isNotEmpty ? entry : 'home');
    final rendered = await service.runtime(
      op: 'render',
      appId: appId,
      installSessionToken: opened.installSessionToken,
      fields: <String, Object?>{'page': pageId, 'revision': 0},
    );
    if (rendered['tree'] is! Map) {
      // 主机返回的页面树不合法时直接失败，让 _open 显示错误并可重试；
      // 否则会话会带着「无法重试」的错误浮层永远停在空白页。
      throw const MiniAppInstallException(
        'E_PAGE_NODE_INVALID',
        '主机没有返回可渲染的页面树',
      );
    }
    final state = _objectMap(rendered['state']);
    final Map<String, MiniAppPageDef> pages;
    final Map<String, MiniAppActionDef>? actions;
    try {
      pages = _pages(rendered['pages']);
      actions = _actions(rendered['actions']);
    } catch (_) {
      // 主机返回的嵌套字段类型异常不该变成 TypeError 后被当成 E_OFFLINE。
      throw const MiniAppInstallException(
        'E_INPUT_INVALID',
        '主机返回的页面/动作表格式不合法',
      );
    }
    // 入口页已经由主机执行过 onLoad，其 state/derived 覆盖编译结果。
    pages[pageId] = MiniAppPageDef.fromJson(<String, Object?>{
      'data': state,
      'tree': rendered['tree'],
      'bindings': rendered['bindings'],
      'derived': rendered['derived'],
      if (rendered['list'] is Map) 'list': rendered['list'],
      if (rendered['lists'] is List) 'lists': rendered['lists'],
    });
    final launch = MiniAppLaunch(
      appId: appId,
      page: pageId,
      sessionId: opened.sessionId,
      title: title ?? (opened.detail.name.isEmpty ? appId : opened.detail.name),
      preview: false,
    );
    // 有效图片域名 = manifest network.allow ∩ 用户**已授予**的
    // net.request scope。render 里的 permissions 只是声明集合，不能用它
    // 当授权结果，否则用户在授权页关掉 net.request 仍能拉远程图片。
    final hosts = _networkHosts(
      rendered['network'],
      opened.detail.grants,
    );
    // 用户在授权页真正放行过的 net.request scope 缓存在会话里：重连 resync
    // 的 render 回包只带 manifest 声明，不能拿它重新放开已拒绝的域名。
    final grantedNetworkPermissions = opened.detail.grants.entries
        .where((entry) =>
            entry.key.startsWith('net.request:') && entry.value == 'allow')
        .map((entry) => entry.key)
        .toList(growable: false);
    final executor = MiniAppInstalledExecutor(
      service: service,
      appId: appId,
      installSessionToken: opened.installSessionToken,
    );
    final effects = rendered['effects'] is List
        ? (rendered['effects']! as List)
            .whereType<Map>()
            .map(
              (effect) => MiniAppRuntimeEffect.fromJson(
                effect.map<String, Object?>(
                  (key, value) => MapEntry(key.toString(), value),
                ),
              ),
            )
            .toList(growable: false)
        : const <MiniAppRuntimeEffect>[];
    final runtime = MiniAppRuntime(
      config: MiniAppRuntimeConfig(
        appId: appId,
        appSessionId: opened.sessionId,
        rootPage: pageId,
        pages: pages,
        actions: actions,
        rootState: state,
        rootRevision: _intValue(rendered['baseRevision']) ?? 0,
        rootEffects: effects,
        // 页面表来自主机：只允许已声明的页，避免导航到空页面得到空白屏。
        openPages: false,
        // E1-8：只有 Phase 2 已装会话放开「需回值 effect 出现在 steps 中间」
        // 并按 §6.5 契约表校验步骤参数；预览 / 语料 runner 保持旧行为。
        valueEffectsAllowed: true,
        allowedImageHosts: hosts,
        networkImagesAllowed: hosts.isNotEmpty,
        env: MiniAppRuntimeEnv(
          now: DateTime.now().toUtc().toIso8601String(),
          timezone: 'UTC',
          platform: 'flutter',
          locale: 'zh-CN',
          theme: 'light',
        ),
      ),
      executor: executor,
    );
    final session = MiniAppSession(
      runtime: runtime,
      launch: launch,
      onEffect: onEffect,
      onCloseRequested: onCloseRequested,
      grantedNetworkPermissions: grantedNetworkPermissions,
    );
    try {
      await session.ready;
      // _initialize 自己吞掉了异常并转成 issue；这里把它变成可重试的失败，
      // 避免宿主壳显示一个点了「重试」什么也不做的空白页。
      final issue = session.issue;
      if (issue != null) {
        throw MiniAppInstallException(issue.code, issue.message ?? '页面初始化失败');
      }
    } catch (_) {
      // 初始化失败（页面树不合法 / 主机帧异常）不能把一个半初始化的
      // ChangeNotifier 和它的 debounce timer 留在内存里。
      session.dispose();
      rethrow;
    }
    return session;
  }
}

Map<String, Object?> _objectMap(Object? raw) =>
    raw is Map ? Map<String, Object?>.from(raw) : <String, Object?>{};

int? _intValue(Object? value) => value is int
    ? value
    : value is num
        ? value.toInt()
        : int.tryParse('$value');

Map<String, MiniAppPageDef> _pages(Object? raw) {
  if (raw is! Map) return <String, MiniAppPageDef>{};
  final out = <String, MiniAppPageDef>{};
  raw.forEach((key, value) {
    if (value is Map) {
      out[key.toString()] = MiniAppPageDef.fromJson(
        value.map<String, Object?>(
          (nestedKey, item) => MapEntry(nestedKey.toString(), item),
        ),
      );
    }
  });
  return out;
}

Map<String, MiniAppActionDef>? _actions(Object? raw) {
  if (raw is! Map) return null;
  final out = <String, MiniAppActionDef>{};
  raw.forEach((key, value) {
    if (value is Map) {
      out[key.toString()] = MiniAppActionDef.fromJson(
        value.map<String, Object?>(
          (nestedKey, item) => MapEntry(nestedKey.toString(), item),
        ),
      );
    }
  });
  return out;
}

/// 有效图片域名 = manifest network.allow ∩ 用户授予的 net.request scope，
/// 与 MiniAppSessionFactory 的口径一致（D4 第 6 条）。
List<String> _networkHosts(Object? network, Map<String, String> grants) {
  final manifestHosts = _strings(network is Map ? network['allow'] : null)
      .map((host) => host.toLowerCase())
      .toSet();
  // grants 的键是 `net.request:host`，值才是用户的决策。
  final grantedHosts = grants.entries
      .where((entry) =>
          entry.key.startsWith('net.request:') && entry.value == 'allow')
      .map((entry) => entry.key.substring('net.request:'.length).toLowerCase())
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
        // 只授权一个具体域名时，不能放宽成整张通配域名。
        effective.add(granted);
      }
    }
  }
  return effective.toList(growable: false);
}

List<String> _strings(Object? raw) => raw is List
    ? raw.whereType<String>().toList(growable: false)
    : const <String>[];

bool _hostMatchesRule(String host, String rule) {
  if (rule.startsWith('*.')) {
    final suffix = rule.substring(1);
    return host.endsWith(suffix) &&
        host.length > suffix.length &&
        !host.substring(0, host.length - suffix.length).contains('.');
  }
  return host == rule;
}

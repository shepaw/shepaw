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
import 'miniapp_runtime_types.dart';
import 'miniapp_session.dart';

class MiniAppInstalledExecutor
    implements
        MiniAppHostExecutor,
        MiniAppHandlerExecutor,
        MiniAppHostExecutorLifecycle {
  MiniAppInstalledExecutor({
    required this.service,
    required this.appId,
    required this.installSessionToken,
  });

  final MiniAppInstallService service;
  final String appId;
  final String installSessionToken;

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
    final pageId = opened.manifest['entry'] as String? ?? 'home';
    final rendered = await service.runtime(
      op: 'render',
      appId: appId,
      installSessionToken: opened.installSessionToken,
      fields: <String, Object?>{'page': pageId, 'revision': 0},
    );
    final state = _objectMap(rendered['state']);
    final page = MiniAppPageDef.fromJson(<String, Object?>{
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
      title: opened.detail.name.isEmpty ? appId : opened.detail.name,
      preview: false,
    );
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
        pages: <String, MiniAppPageDef>{pageId: page},
        rootState: state,
        rootRevision: _intValue(rendered['baseRevision']) ?? 0,
        rootEffects: effects,
        openPages: true,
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
    );
    await session.ready;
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

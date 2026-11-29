/// 已安装应用的主机帧桥（P1-2）。
///
/// 现有 `MiniAppHostExecutor` 是同步接口，而 `/peer/ws` 帧往返是异步的；
/// 完整的异步运行时改造在并行分支里（会改到 ~40 个文件）。这里用一个
/// 最小、可回退的桥：本地镜像先拿到主机的 `render` 树，用户交互时
/// executor 立即返回一个空结果，帧回来后再由 `applyHostOutcome` 把
/// `statePatch` / `derivedPatch` / effects / 错误应用到镜像。
/// 主机仍是唯一执行方（D24 第 4 条），App 不自己重算动作。
library;

import 'dart:async';

import '../../peer/models/app_frames.dart';
import 'miniapp_install_service.dart';
import 'miniapp_launch.dart';
import 'miniapp_runtime.dart';
import 'miniapp_session.dart';

class MiniAppInstalledExecutor implements MiniAppHostExecutor {
  MiniAppInstalledExecutor({
    required this.service,
    required this.appId,
    required this.installSessionToken,
    required this.onOutcome,
  });

  final MiniAppInstallService service;
  final String appId;
  final String installSessionToken;
  final void Function(MiniAppHostOutcome outcome) onOutcome;

  @override
  MiniAppHostOutcome invoke(MiniAppHostInvoke request) {
    _dispatch('invoke', <String, Object?>{
      'page': request.pageId,
      'action': request.actionId,
      'action_id': request.actionId,
      'input': request.input,
      'stateSubset': request.stateSubset,
      // 不传 revision：主机的 page_revision 与本地镜像不是同一个计数器。
      'env': _envJson(request.env),
    });
    return const MiniAppHostOutcome();
  }

  @override
  MiniAppHostOutcome eval(MiniAppHostEval request) {
    _dispatch('eval', <String, Object?>{
      'page': request.pageId,
      'changedPaths': request.changedPaths,
      'stateSubset': request.stateSubset,
      'env': _envJson(request.env),
    });
    return const MiniAppHostOutcome();
  }

  void _dispatch(String op, Map<String, Object?> fields) {
    unawaited(() async {
      try {
        final result = await service.runtime(
          op: op,
          appId: appId,
          installSessionToken: installSessionToken,
          fields: fields,
        );
        onOutcome(MiniAppHostOutcome.fromJson(result));
      } on MiniAppInstallException catch (error) {
        // 拒绝授权 / 包校验失败只显示浮层，应用已经打开的页面不受影响
        // （P1-2 验收：E_PERMISSION_DENIED 后应用仍能打开）。
        onOutcome(MiniAppHostOutcome(
          error: MiniAppRuntimeError(code: error.code, message: error.message),
        ));
      } catch (error) {
        onOutcome(MiniAppHostOutcome(
          error: MiniAppRuntimeError(code: 'E_OFFLINE', message: '$error'),
        ));
      }
    }());
  }
}

Map<String, Object?> _envJson(MiniAppRuntimeEnv env) => <String, Object?>{
      if (env.now != null) 'now': env.now,
      if (env.timezone != null) 'timezone': env.timezone,
      if (env.uuid != null) 'uuid': env.uuid,
      if (env.platform != null) 'platform': env.platform,
      if (env.locale != null) 'locale': env.locale,
      if (env.theme != null) 'theme': env.theme,
    };

/// 打开一个已安装应用：`open` 换会话令牌 → `render` 取冻结页面树 →
/// 组装本地镜像会话，后续 invoke/eval 都经 `MiniAppInstalledExecutor`。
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
        kAppErrorAppNotInstalled,
        '主机没有签发 install_session_token',
      );
    }
    final manifest = opened.detail.name;
    final pageId = opened.manifest['entry'] as String? ?? 'home';
    final rendered = await service.runtime(
      op: 'render',
      appId: appId,
      installSessionToken: opened.installSessionToken,
      fields: <String, Object?>{'page': pageId},
    );
    final state = _objectMap(rendered['state']);
    final page = MiniAppPageDef.fromJson(<String, Object?>{
      'data': state,
      'tree': rendered['tree'],
      'bindings': rendered['bindings'],
      'derived': rendered['derived'],
      if (rendered['list'] is Map) 'list': rendered['list'],
    });
    final launch = MiniAppLaunch(
      appId: appId,
      page: pageId,
      sessionId: opened.sessionId,
      title: manifest.isEmpty ? appId : manifest,
      preview: false,
    );
    late MiniAppSession session;
    final executor = MiniAppInstalledExecutor(
      service: service,
      appId: appId,
      installSessionToken: opened.installSessionToken,
      onOutcome: (outcome) => session.applyHostOutcome(outcome),
    );
    final runtime = MiniAppRuntime(
      config: MiniAppRuntimeConfig(
        appId: appId,
        appSessionId: opened.sessionId,
        rootPage: pageId,
        pages: <String, MiniAppPageDef>{pageId: page},
        rootState: state,
        openPages: true,
      ),
      executor: executor,
    );
    session = MiniAppSession(
      runtime: runtime,
      launch: launch,
      onEffect: onEffect,
      onCloseRequested: onCloseRequested,
    );
    return session;
  }
}

Map<String, Object?> _objectMap(Object? raw) =>
    raw is Map ? Map<String, Object?>.from(raw) : <String, Object?>{};

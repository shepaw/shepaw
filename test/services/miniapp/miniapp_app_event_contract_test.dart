/// P2-E1-8：app_event 白名单 + value_effects_allowed + onEvent 模型层校验。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/peer/models/app_frames.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/screens/miniapps/miniapp_host_screen.dart';
import 'package:shepaw/services/miniapp/miniapp_dev_tools.dart';
import 'package:shepaw/services/miniapp/miniapp_hot_reload.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';
import 'package:shepaw/services/miniapp/miniapp_runtime.dart';
import 'package:shepaw/services/miniapp/miniapp_session.dart';

import 'mock_host_executor.dart';

class _NoopExecutor implements MiniAppHostExecutor {
  @override
  Future<MiniAppHostOutcome> invoke(MiniAppHostInvoke request) async =>
      const MiniAppHostOutcome();

  @override
  Future<MiniAppHostOutcome> eval(MiniAppHostEval request) async =>
      const MiniAppHostOutcome();
}

/// 模拟 factory 已解析出单连接回退 peerId 的预览 Bridge。
class _PeerExecutor implements MiniAppHostExecutor, MiniAppHostPeerSource {
  @override
  String get hostPeerId => 'bridge-peer';

  @override
  Future<MiniAppHostOutcome> invoke(MiniAppHostInvoke request) async =>
      const MiniAppHostOutcome();

  @override
  Future<MiniAppHostOutcome> eval(MiniAppHostEval request) async =>
      const MiniAppHostOutcome();
}

MiniAppRuntime _runtime({
  bool valueEffectsAllowed = false,
  Map<String, MiniAppActionDef>? actions,
  Map<String, MiniAppPageDef>? pages,
}) =>
    MiniAppRuntime(
      config: MiniAppRuntimeConfig(
        appId: 'com.example.app',
        rootPage: 'home',
        openPages: false,
        pages: pages ??
            const <String, MiniAppPageDef>{
              'home': MiniAppPageDef(
                onEvent: <String, MiniAppEventHandler>{
                  'slip.changed': MiniAppEventHandler(
                    navigate: 'refreshed',
                    params: <String, Object?>{},
                  ),
                },
              ),
              'refreshed': MiniAppPageDef(),
              'detail': MiniAppPageDef(),
            },
        actions: actions,
        valueEffectsAllowed: valueEffectsAllowed,
      ),
      executor: _NoopExecutor(),
    );

Future<MiniAppStepOutput> _appEvent(
  MiniAppRuntime runtime,
  String name, [
  Map<String, Object?> payload = const <String, Object?>{},
]) async {
  await runtime.ready;
  return runtime.applyEvent(MiniAppAppEvent(name: name, payload: payload));
}

void main() {
  group('app_event 白名单（pinned addendum §E）', () {
    test('未知名字 / 凭据键 / 非对象 / 新事件超限一律拒绝', () {
      expect(validateAppEvent('totally.unknown', <String, Object?>{}),
          kAppErrorInputInvalid);
      expect(
        validateAppEvent(
          'notification.clicked',
          <String, Object?>{'install_session_token': 'leak'},
        ),
        kAppErrorInputInvalid,
      );
      expect(validateAppEvent('app.pause', <Object?>[1, 2]),
          kAppErrorInputInvalid);
      expect(
        validateAppEvent('media.state', <String, Object?>{
          'sessionId': 's1',
          'state': 'playing',
          'positionMs': 1,
          'otherAppData': 1,
        }),
        kAppErrorInputInvalid,
      );
      expect(
        validateAppEvent('app.resume',
            <String, Object?>{'reason': 'x' * (16 * 1024)}),
        kAppErrorInputInvalid,
      );
    });

    test('现役事件既有 payload 键继续可用，slip.changed 不被破坏', () {
      expect(
        validateAppEvent('slip.changed', <String, Object?>{'slip_id': 'sl_1'}),
        isNull,
      );
      expect(
        validateAppEvent('draft_changed', <String, Object?>{
          'draft_revision': 7,
          'snapshot_id': 's1',
          'sent_at_ms': 1,
          'source': 'draft',
          'tree': <String, Object?>{'type': 'text', 'text': 'x'},
        }),
        isNull,
      );
      expect(
        validateAppEvent('diagnostics', <String, Object?>{
          'snapshot_id': 's1',
          'diagnostics': <Object?>[],
          'sent_at_ms': 1,
        }),
        isNull,
      );
      expect(
        validateAppEvent('operator_mirror', <String, Object?>{
          'operator_session_id': 'o1',
          'page': 'home',
          'page_session_id': 'ps1',
          'revision': 3,
          'state': <String, Object?>{'password': '业务字段'},
        }),
        isNull,
      );
      expect(validateAppEvent('operator_takeover', <String, Object?>{}),
          isNull);
    });

    test('parseAppFrame 对 app_event 执行同一套白名单', () {
      expect(
        parseAppFrame(buildAppEventFrame(
          appId: 'com.example.app',
          event: 'slip.changed',
          payload: <String, Object?>{'slip_id': 'sl_1'},
        ))!.event,
        'slip.changed',
      );
      for (final frame in <Map<String, dynamic>>[
        buildAppEventFrame(appId: 'a', event: 'unknown.event'),
        buildAppEventFrame(
          appId: 'a',
          event: 'notification.clicked',
          payload: <String, Object?>{'approval_token': 'x'},
        ),
        buildAppEventFrame(appId: 'a', event: 'app.pause', payload: <Object?>[1]),
      ]) {
        expect(
          () => parseAppFrame(frame),
          throwsA(isA<AppFrameException>()
              .having((e) => e.code, 'code', kAppErrorInputInvalid)),
        );
      }
    });

    test('运行时忽略非法 app_event 并留诊断；slip.changed / deepLink 仍生效',
        () async {
      final runtime = _runtime();
      final unknown = await _appEvent(runtime, 'totally.unknown');
      expect(unknown.diagnostics.single.code, kAppErrorInputInvalid);
      expect(runtime.snapshot.page, 'home');

      final credential = await _appEvent(
        runtime,
        'notification.clicked',
        <String, Object?>{'preview_session_token': 'leak'},
      );
      expect(credential.diagnostics.single.code, kAppErrorInputInvalid);
      expect(runtime.snapshot.page, 'home');

      final changed = await _appEvent(
        runtime,
        'slip.changed',
        <String, Object?>{'slip_id': 'sl_1'},
      );
      expect(changed.diagnostics, isEmpty);
      expect(runtime.snapshot.page, 'refreshed');

      final deepLink = _runtime();
      final navigated = await _appEvent(
        deepLink,
        'notification.clicked',
        <String, Object?>{
          'notificationId': 'n1',
          'deepLink': 'shepaw://app/com.example.app/detail?id=t2',
        },
      );
      expect(navigated.diagnostics, isEmpty);
      expect(deepLink.snapshot.page, 'detail');
    });
  });

  group('value_effects_allowed（pinned addendum §D）', () {
    test('默认 false：conformance runner 硬钉旧 E_EFFECT_NOT_TERMINAL 规则',
        () async {
      expect(
        const MiniAppRuntimeConfig(rootPage: 'home').valueEffectsAllowed,
        isFalse,
      );
      final runtime = _runtime(
        actions: <String, MiniAppActionDef>{
          'ask': const MiniAppActionDef(
            type: MiniAppActionType.declarative,
            steps: <MiniAppActionStep>[
              MiniAppActionStep(
                call: 'ui.modal',
                args: <String, Object?>{'title': '确认', 'content': '继续？'},
              ),
              MiniAppActionStep(
                call: 'storage.get',
                args: <String, Object?>{'key': 'k'},
              ),
            ],
          ),
        },
      );
      await runtime.ready;
      final output = await runtime.applyEvent(const MiniAppInvokeEvent(
        action: 'ask',
        requestId: 'req_1',
      ));
      expect(output.diagnostics.single.code, 'E_EFFECT_NOT_TERMINAL');
    });

    test('true（已装 Phase 2）：需回值 call 可在中间；不回值 effect 仍须后缀',
        () async {
      Future<List<String>> codes(List<MiniAppActionStep> steps) async {
        final runtime = _runtime(
          valueEffectsAllowed: true,
          actions: <String, MiniAppActionDef>{
            'a': MiniAppActionDef(
                type: MiniAppActionType.declarative, steps: steps),
          },
        );
        await runtime.ready;
        final output = await runtime.applyEvent(const MiniAppInvokeEvent(
          action: 'a',
          requestId: 'req_x',
        ));
        return output.diagnostics.map((d) => d.code).toList();
      }

      expect(
        await codes(<MiniAppActionStep>[
          const MiniAppActionStep(
            call: 'ui.modal',
            args: <String, Object?>{'title': 't', 'content': 'c'},
          ),
          const MiniAppActionStep(
            call: 'storage.get',
            args: <String, Object?>{'key': 'k'},
          ),
        ]),
        isEmpty,
      );
      expect(
        await codes(<MiniAppActionStep>[
          const MiniAppActionStep(
            call: 'storage.get',
            args: <String, Object?>{'key': 'k'},
          ),
          const MiniAppActionStep(
            call: 'ui.toast',
            args: <String, Object?>{'text': 'ok'},
          ),
        ]),
        isEmpty,
      );
      expect(
        await codes(<MiniAppActionStep>[
          const MiniAppActionStep(
            call: 'ui.modal',
            args: <String, Object?>{'title': 't', 'content': 'c'},
          ),
          const MiniAppActionStep(
            call: 'ui.toast',
            args: <String, Object?>{'text': 'ok'},
          ),
        ]),
        isEmpty,
      );
      expect(
        await codes(<MiniAppActionStep>[
          const MiniAppActionStep(
            call: 'ui.toast',
            args: <String, Object?>{'text': 'ok'},
          ),
          const MiniAppActionStep(
            call: 'ui.modal',
            args: <String, Object?>{'title': 't', 'content': 'c'},
          ),
        ]),
        <String>['E_EFFECT_NOT_TERMINAL'],
      );
    });

    test('true 下非法参数 / 未知 call / offline:queue 被 _checkAction 拦下',
        () async {
      Future<String?> check(MiniAppActionDef def) async {
        final runtime = _runtime(
          valueEffectsAllowed: true,
          actions: <String, MiniAppActionDef>{'a': def},
        );
        await runtime.ready;
        final output = await runtime.applyEvent(const MiniAppInvokeEvent(
          action: 'a',
          requestId: 'req_y',
        ));
        return output.diagnostics.isEmpty ? null : output.diagnostics.single.code;
      }

      expect(
        await check(const MiniAppActionDef(
          type: MiniAppActionType.declarative,
          steps: <MiniAppActionStep>[
            MiniAppActionStep(call: 'ui.modal', args: <String, Object?>{}),
          ],
        )),
        'E_INPUT_INVALID',
      );
      expect(
        await check(const MiniAppActionDef(
          type: MiniAppActionType.declarative,
          steps: <MiniAppActionStep>[
            MiniAppActionStep(call: 'device.camera.capture'),
          ],
        )),
        'E_CAPABILITY_UNSUPPORTED',
      );
      expect(
        await check(const MiniAppActionDef(
          type: MiniAppActionType.declarative,
          offline: 'queue',
        )),
        'E_OFFLINE',
      );
      expect(
        await check(const MiniAppActionDef(
          type: MiniAppActionType.declarative,
          offline: 'queue',
          confirm: true,
        )),
        'E_INPUT_INVALID',
      );
    });
  });

  test('MiniAppPageDef 模型层校验 onEvent 键', () {
    expect(
      const MiniAppPageDef(
        onEvent: <String, MiniAppEventHandler>{
          'slip.changed': MiniAppEventHandler(navigate: 'x', params: {}),
        },
      ).invalidOnEventKeys,
      isEmpty,
    );
    expect(
      const MiniAppPageDef(
        onEvent: <String, MiniAppEventHandler>{
          'media.fake': MiniAppEventHandler(navigate: 'x', params: {}),
        },
      ).invalidOnEventKeys,
      <String>['media.fake'],
    );
  });

  test('复审4 offline:"queue" + 排除 call 名优先 E_CAPABILITY_UNSUPPORTED',
      () async {
    Future<String?> check(bool valueEffectsAllowed) async {
      final runtime = _runtime(
        valueEffectsAllowed: valueEffectsAllowed,
        actions: <String, MiniAppActionDef>{
          'a': const MiniAppActionDef(
            type: MiniAppActionType.declarative,
            offline: 'queue',
            steps: <MiniAppActionStep>[
              MiniAppActionStep(call: 'media.session'),
            ],
          ),
        },
      );
      await runtime.ready;
      final output = await runtime.applyEvent(const MiniAppInvokeEvent(
        action: 'a',
        requestId: 'req_g',
      ));
      return output.diagnostics.single.code;
    }

    expect(await check(false), 'E_CAPABILITY_UNSUPPORTED');
    expect(await check(true), 'E_CAPABILITY_UNSUPPORTED');
  });

  group('复审5 热更新事件先过 app_event 校验', () {
    test('顶层凭据键被拒，嵌套业务字段不被递归', () {
      expect(
        validateAppEvent('draft_changed', <String, Object?>{
          'draft_id': 'd1',
          'token': 'leak',
        }),
        kAppErrorInputInvalid,
      );
      expect(
        validateAppEvent('diagnostics', <String, Object?>{
          'preview_session_token': 'leak',
        }),
        kAppErrorInputInvalid,
      );
      expect(
        validateAppEvent('draft_changed', <String, Object?>{
          'draft_id': 'd1',
          'tree': <String, Object?>{'password': '业务字段'},
        }),
        isNull,
      );
    });

    test('parseMiniAppHotReloadEvent 拒绝顶层凭据 payload', () {
      final bad = buildAppEventFrame(
        appId: 'com.example.app',
        event: kAppEventDraftChanged,
        payload: <String, Object?>{'draft_id': 'd1', 'token': 'leak'},
      );
      expect(
        parseMiniAppHotReloadEvent(bad,
            appId: 'com.example.app', draftId: 'd1'),
        isNull,
      );
      final good = buildAppEventFrame(
        appId: 'com.example.app',
        event: kAppEventDraftChanged,
        payload: <String, Object?>{
          'draft_id': 'd1',
          'snapshot_id': 's1',
          'draft_revision': 1,
        },
      );
      expect(
        parseMiniAppHotReloadEvent(good,
            appId: 'com.example.app', draftId: 'd1'),
        isNotNull,
      );
    });

    testWidgets('宿主屏 early-return 前先校验：带 token 的热更新帧被忽略',
        (tester) async {
      final controller = StreamController<PeerControlEvent>.broadcast();
      addTearDown(controller.close);
      const launch = MiniAppLaunch(
        appId: 'com.example.app',
        draftId: 'dft_1',
        preview: true,
        peerId: 'host',
      );
      final session = MiniAppSession(
        runtime: _runtime(),
        launch: launch,
      );
      addTearDown(session.dispose);
      final devTools = MiniAppDevTools(
        launch: launch,
        control: controller.stream,
      );
      addTearDown(devTools.dispose);

      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: MiniAppHostScreen(
          launch: launch,
          session: session,
          devTools: devTools,
          control: controller.stream,
        ),
      ));
      await tester.pump();
      await session.ready;

      controller.add(PeerControlEvent(
        peerId: 'host',
        data: buildAppEventFrame(
          appId: 'com.example.app',
          event: kAppEventDraftChanged,
          payload: <String, Object?>{
            'draft_id': 'dft_1',
            'snapshot_id': 's1',
            'token': 'leak',
          },
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        devTools.log.any((entry) => entry.error == kAppErrorInputInvalid),
        isTrue,
      );
      expect(devTools.hotReloadCount, 0);
    });
  });

  test('复审8 conformance runner 显式硬钉 valueEffectsAllowed:false', () {
    final config = miniAppConfigFromInitial(<String, Object?>{
      'page': 'home',
      'state': <String, Object?>{},
    });
    expect(config.valueEffectsAllowed, isFalse);
  });

  test('复审补钉 MiniAppSession 从执行器解析出会话 peerId', () {
    MiniAppSession sessionWith(MiniAppLaunch launch) => MiniAppSession(
          runtime: MiniAppRuntime(
            config: const MiniAppRuntimeConfig(rootPage: 'home'),
            executor: _PeerExecutor(),
          ),
          launch: launch,
        );

    final fromBridge = sessionWith(const MiniAppLaunch(appId: 'a'));
    addTearDown(fromBridge.dispose);
    expect(fromBridge.resolvedHostPeerId, 'bridge-peer',
        reason: 'launch.peerId 为空时取 factory/Bridge 解析过的 peerId');

    final explicit = sessionWith(
      const MiniAppLaunch(appId: 'a', peerId: 'explicit-peer'),
    );
    addTearDown(explicit.dispose);
    expect(explicit.resolvedHostPeerId, 'explicit-peer');
  });
}

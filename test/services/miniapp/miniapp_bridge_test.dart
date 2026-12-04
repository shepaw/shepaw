import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/app_frames.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/services/miniapp/miniapp_bridge.dart';
import 'package:shepaw/services/miniapp/miniapp_install_service.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';
import 'package:shepaw/services/miniapp/miniapp_runtime.dart';
import 'package:shepaw/services/miniapp/miniapp_session_factory.dart';

void main() {
  test('bridge 发送 render 帧并按 request_id 回填结果', () async {
    final control = StreamController<PeerControlEvent>.broadcast();
    addTearDown(control.close);
    Map<String, dynamic>? sent;
    final bridge = MiniAppBridge(
      launch: const MiniAppLaunch(
        appId: 'com.example.demo',
        draftId: 'draft-1',
        page: 'home',
        peerId: 'peer-1',
        previewSessionToken: 'token-1',
      ),
      peerId: 'peer-1',
      previewSessionToken: 'token-1',
      control: control.stream,
      send: (frame) async {
        sent = frame;
        control.add(
          PeerControlEvent(
            peerId: 'peer-1',
            data: buildAppResultFrame(
              requestId: frame['request_id'] as String,
              op: frame['op'] as String,
              result: <String, dynamic>{
                'page': 'home',
                'tree': <String, dynamic>{'type': 'text', 'text': 'ok'},
                'state': <String, dynamic>{},
                'bindings': <String, dynamic>{},
                'derived': <String, dynamic>{},
                'pages': <String, dynamic>{
                  'home': <String, dynamic>{
                    'tree': <String, dynamic>{'type': 'text', 'text': 'ok'},
                  },
                },
                'baseRevision': 0,
              },
            ),
          ),
        );
        return true;
      },
    );
    addTearDown(bridge.close);

    final rendered = await bridge.render();
    expect(sent?['op'], 'render');
    expect(sent?['preview_session_token'], 'token-1');
    expect(rendered['page'], 'home');
  });

  test('bridge 将 invoke result 转成 runtime outcome', () async {
    final control = StreamController<PeerControlEvent>.broadcast();
    addTearDown(control.close);
    Map<String, dynamic>? sent;
    final bridge = MiniAppBridge(
      launch: const MiniAppLaunch(
        appId: 'com.example.demo',
        draftId: 'draft-1',
        peerId: 'peer-1',
        previewSessionToken: 'token-1',
      ),
      peerId: 'peer-1',
      previewSessionToken: 'token-1',
      control: control.stream,
      send: (frame) async {
        sent = frame;
        control.add(
          PeerControlEvent(
            peerId: 'peer-1',
            data: buildAppResultFrame(
              requestId: frame['request_id'] as String,
              op: frame['op'] as String,
              result: <String, dynamic>{
                'statePatch': <String, dynamic>{'count': 2},
                'derivedPatch': <String, dynamic>{'s1': 'fresh'},
                'baseRevision': 1,
              },
            ),
          ),
        );
        return true;
      },
    );
    addTearDown(bridge.close);

    final outcome = await bridge.invoke(
      const MiniAppHostInvoke(
        appId: 'com.example.demo',
        appSessionId: 'session-1',
        pageId: 'home',
        pageSessionId: 'i1',
        instanceId: 'i1',
        actionId: 'inc',
        requestId: 'r1',
        input: <String, Object?>{},
        stateSubset: <String, Object?>{'count': 1},
        revision: 1,
        env: MiniAppRuntimeEnv(),
      ),
    );
    expect(outcome.statePatch, <String, Object?>{'count': 2});
    expect(outcome.derivedPatch, <String, Object?>{'s1': 'fresh'});
    expect(outcome.baseRevision, 1);
    expect(sent?['request_id'], 'r1');
  });

  test('无缓存令牌时先 preview_open，再携带新令牌 render', () async {
    final control = StreamController<PeerControlEvent>.broadcast();
    addTearDown(control.close);
    final sentOps = <String>[];
    final bridge = MiniAppBridge(
      launch: const MiniAppLaunch(
        appId: 'com.example.demo',
        draftId: 'draft-1',
        peerId: 'peer-1',
      ),
      peerId: 'peer-1',
      control: control.stream,
      send: (frame) async {
        final op = frame['op'] as String;
        sentOps.add(op);
        control.add(
          PeerControlEvent(
            peerId: 'peer-1',
            data: buildAppResultFrame(
              requestId: frame['request_id'] as String,
              op: op,
              result: op == kAppPreviewOpenOp
                  ? <String, dynamic>{
                      'ok': true,
                      'preview_session_token': 'fresh-token',
                    }
                  : <String, dynamic>{
                      'page': 'home',
                      'state': <String, dynamic>{},
                      'pages': <String, dynamic>{},
                    },
            ),
          ),
        );
        return true;
      },
    );
    addTearDown(bridge.close);

    await bridge.openPreview();
    await bridge.render();
    expect(sentOps, <String>[kAppPreviewOpenOp, 'render']);
    expect(bridge.previewSessionToken, 'fresh-token');
  });

  test('app_error 的 path / line / hint 保留到 issue', () async {
    final control = StreamController<PeerControlEvent>.broadcast();
    addTearDown(control.close);
    final bridge = MiniAppBridge(
      launch: const MiniAppLaunch(
        appId: 'com.example.demo',
        draftId: 'draft-1',
        peerId: 'peer-1',
        previewSessionToken: 'token-1',
      ),
      peerId: 'peer-1',
      previewSessionToken: 'token-1',
      control: control.stream,
      send: (frame) async {
        control.add(
          PeerControlEvent(
            peerId: 'peer-1',
            data: <String, dynamic>{
              'type': 'app_error',
              'request_id': frame['request_id'],
              'op': frame['op'],
              'error': <String, dynamic>{
                'code': 'E_INPUT_INVALID',
                'message': 'bad',
                'path': 'pages/home.json',
                'line': 7,
                'hint': 'fix input',
              },
            },
          ),
        );
        return true;
      },
    );
    addTearDown(bridge.close);

    final outcome = await bridge.eval(
      const MiniAppHostEval(
        appId: 'com.example.demo',
        appSessionId: 'session-1',
        pageId: 'home',
        pageSessionId: 'i1',
        instanceId: 'i1',
        requestId: 'eval-1',
        changedPaths: <String>['draft'],
        stateSubset: <String, Object?>{},
        revision: 1,
        env: MiniAppRuntimeEnv(),
      ),
    );
    expect(outcome.error?.code, 'E_INPUT_INVALID');
    final issue = bridge.takeIssue()!;
    expect(issue.path, 'pages/home.json');
    expect(issue.line, 7);
    expect(issue.hint, 'fix input');
  });

  test('session factory 无缓存的卡片令牌时动态申请 preview_open', () async {
    final control = StreamController<PeerControlEvent>.broadcast();
    addTearDown(control.close);
    final sentOps = <String>[];
    const launch = MiniAppLaunch(
      appId: 'com.example.demo',
      draftId: 'draft-1',
      peerId: 'peer-1',
    );
    final bridge = MiniAppBridge(
      launch: launch,
      peerId: 'peer-1',
      control: control.stream,
      send: (frame) async {
        final op = frame['op'] as String;
        sentOps.add(op);
        control.add(
          PeerControlEvent(
            peerId: 'peer-1',
            data: buildAppResultFrame(
              requestId: frame['request_id'] as String,
              op: op,
              result: op == kAppPreviewOpenOp
                  ? <String, dynamic>{
                      'preview_session_token': 'fresh-token',
                    }
                  : <String, dynamic>{
                      'page': 'home',
                      'state': <String, dynamic>{},
                      'pages': <String, dynamic>{
                        'home': <String, dynamic>{
                          'tree': <String, dynamic>{
                            'type': 'text',
                            'text': 'ok',
                          },
                        },
                      },
                    },
            ),
          ),
        );
        return true;
      },
    );
    final session = await MiniAppSessionFactory(
      bridgeFactory: (_) => bridge,
    ).create(launch: launch);
    addTearDown(session.dispose);
    await session.ready;
    expect(sentOps, <String>[kAppPreviewOpenOp, 'render']);
  });

  test('session factory 用真实 render 结果创建预览会话', () async {
    final control = StreamController<PeerControlEvent>.broadcast();
    addTearDown(control.close);
    const launch = MiniAppLaunch(
      appId: 'com.example.demo',
      draftId: 'draft-1',
      peerId: 'peer-1',
      previewSessionToken: 'token-1',
    );
    final bridge = MiniAppBridge(
      launch: launch,
      peerId: 'peer-1',
      previewSessionToken: 'token-1',
      control: control.stream,
      send: (frame) async {
        control.add(
          PeerControlEvent(
            peerId: 'peer-1',
            data: buildAppResultFrame(
              requestId: frame['request_id'] as String,
              op: frame['op'] as String,
              result: <String, dynamic>{
                'page': 'home',
                'state': <String, dynamic>{'count': 1},
                'baseRevision': 0,
                'derived': <String, dynamic>{'s1': 'host value'},
                'network': <String, dynamic>{
                  'allow': <String>['b.com'],
                },
                'permissions': <String>['net.request:a.com'],
                'effects': <dynamic>[
                  <String, dynamic>{
                    'call': 'ui.toast',
                    'args': <String, dynamic>{'text': 'loaded'},
                  },
                ],
                'pages': <String, dynamic>{
                  'home': <String, dynamic>{
                    'data': <String, dynamic>{'count': 0},
                    'tree': <String, dynamic>{
                      'type': 'text',
                      'text': <String, dynamic>{r'$slot': 's1'},
                    },
                    'bindings': <String, dynamic>{
                      's1': <String, dynamic>{
                        'kind': 'host',
                        'expr': 'host.storage.value',
                        'deps': <String>['host.storage.value'],
                        'type': 'string',
                      },
                    },
                  },
                },
              },
            ),
          ),
        );
        return true;
      },
    );
    final factory = MiniAppSessionFactory(bridgeFactory: (_) => bridge);
    final session = await factory.create(launch: launch);
    addTearDown(session.dispose);
    await session.ready;
    expect(session.snapshot.stack, <String>['home']);
    expect(session.state['count'], 1);
    expect(session.toast, 'loaded');
    expect(session.tree, isNotNull);
    final resolved = session.resolveNode(session.tree) as Map;
    expect(resolved['text'], 'host value');
    expect(session.allowedImageHosts, isEmpty);
  });

  test('同 request_id 的事件帧 / 错 op 终态帧不能消费在途请求', () async {
    final control = StreamController<PeerControlEvent>.broadcast();
    addTearDown(control.close);
    const launch = MiniAppLaunch(
      appId: 'com.example.demo',
      draftId: 'draft-1',
      peerId: 'peer-1',
      previewSessionToken: 'token-1',
    );
    final bridge = MiniAppBridge(
      launch: launch,
      peerId: 'peer-1',
      previewSessionToken: 'token-1',
      control: control.stream,
      send: (frame) async {
        final id = frame['request_id'] as String;
        // 1) 事件帧（即使复用了 request_id）不是终态帧；
        // 2) 主机主动的 effect 帧也不是；
        // 3) 别的 op 的 app_result 不能顶掉 render 的等待者。
        control.add(PeerControlEvent(
          peerId: 'peer-1',
          data: <String, dynamic>{
            'type': AppFrameType.appEvent.wireName,
            'op': 'render',
            'request_id': id,
            'app_id': launch.appId,
            'event': 'notification.clicked',
            'payload': <String, dynamic>{},
          },
        ));
        control.add(PeerControlEvent(
          peerId: 'peer-1',
          data: <String, dynamic>{
            'type': AppFrameType.app.wireName,
            'op': kAppEffectOp,
            'request_id': id,
            'app_id': launch.appId,
            'effect': <String, dynamic>{
              'call': 'ui.modal',
              'args': <String, dynamic>{}
            },
          },
        ));
        control.add(PeerControlEvent(
          peerId: 'peer-1',
          data: buildAppResultFrame(
            requestId: id,
            op: kAppEffectSyncOp,
            result: <String, dynamic>{'resent': 1},
          ),
        ));
        control.add(PeerControlEvent(
          peerId: 'peer-1',
          data: buildAppResultFrame(
            requestId: id,
            op: 'render',
            result: <String, dynamic>{
              'page': 'home',
              'state': <String, dynamic>{},
              'pages': <String, dynamic>{},
            },
          ),
        ));
        return true;
      },
    );
    addTearDown(bridge.close);

    final rendered = await bridge.render().timeout(const Duration(seconds: 2));
    expect(rendered['page'], 'home');
  });

  test('空 op 的 app_error 仍能按 request_id 收尾', () async {
    final control = StreamController<PeerControlEvent>.broadcast();
    addTearDown(control.close);
    final bridge = MiniAppBridge(
      launch: const MiniAppLaunch(
        appId: 'com.example.demo',
        draftId: 'draft-1',
        peerId: 'peer-1',
        previewSessionToken: 'token-1',
      ),
      peerId: 'peer-1',
      previewSessionToken: 'token-1',
      control: control.stream,
      send: (frame) async {
        control.add(PeerControlEvent(
          peerId: 'peer-1',
          data: <String, dynamic>{
            'type': AppFrameType.appError.wireName,
            'request_id': frame['request_id'],
            // 畸形请求的主机会把 op 回成空串（parseAppFrame 允许）。
            'op': '',
            'error': <String, dynamic>{
              'code': 'E_INPUT_INVALID',
              'message': 'bad frame',
            },
          },
        ));
        return true;
      },
    );
    addTearDown(bridge.close);
    await expectLater(
      bridge.render().timeout(const Duration(seconds: 2)),
      throwsA(
        isA<AppFrameException>().having(
          (error) => error.code,
          'code',
          'E_INPUT_INVALID',
        ),
      ),
    );
  });

  test('生产工厂对非预览 Deep Link 走已装应用链路，不回退 mock', () async {
    // P1-2：非预览 launch 交给 MiniAppInstalledSessions.open；注入一个
    // 必定离线的 service，断言它确实没有回退到内存 mock 执行器。
    final installService = MiniAppInstallService(
      send: (_, __) async => true,
      readActive: () async => null,
      events: const Stream<PeerControlEvent>.empty(),
    );
    final factory = MiniAppSessionFactory(installService: installService);
    await expectLater(
      factory.create(
        launch: const MiniAppLaunch(appId: 'com.example.installed'),
      ),
      throwsA(
        isA<MiniAppInstallException>().having(
          (error) => error.code,
          'code',
          'E_OFFLINE',
        ),
      ),
    );
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/miniapp/miniapp_installed_executor.dart';

import 'miniapp_install_fake_host.dart';

void main() {
  _deniedNetworkGrantDisablesRemoteImages();
  _installedConfigUsesHostPagesAndNetwork();
  late FakeInstallHost host;

  setUp(() => host = FakeInstallHost());
  tearDown(() => host.dispose());

  test('已装会话：render 装配镜像，invoke 带 install_session_token', () async {
    host.onRequest = (op, frame) => switch (op) {
          'open' => host.result(frame, openBody()),
          'render' => host.result(frame, renderBody()),
          'invoke' => host.result(
            frame,
            <String, Object?>{
              'ok': true,
              'data': <String, Object?>{
                'todos': <Object?>[
                  <String, Object?>{'id': 'a', 'text': '写周报', 'done': false},
                ],
              },
              'statePatch': <String, Object?>{
                'todos': <Object?>[
                  <String, Object?>{'id': 'a', 'text': '写周报', 'done': false},
                ],
              },
              'effects': <Object?>[],
              'baseRevision': frame['revision'] ?? 0,
            },
          ),
          'eval' => host.result(
            frame,
            <String, Object?>{
              'derivedPatch': <String, Object?>{},
              'baseRevision': frame['revision'] ?? 0,
            },
          ),
          _ => host.result(frame, const <String, Object?>{'ok': true}),
        };

    final session = await MiniAppInstalledSessions.open(
      service: host.service(),
      appId: 'com.example.todo',
    );
    addTearDown(session.dispose);

    expect(session.tree, isNotNull);
    expect(session.launch.isPreview, isFalse);
    expect(host.frameFor('render')['install_session_token'], 'ist_open');

    await session.invoke('addTodo', <String, Object?>{'text': '写周报'});
    final invoke = host.frameFor('invoke');
    expect(invoke['install_session_token'], 'ist_open');
    expect(invoke.containsKey('preview_session_token'), isFalse);
    expect(invoke['action'], 'addTodo');
    expect((session.state['todos'] as List?)?.length, 1);
    // 让 eval 防抖窗口跑完，避免测试结束时留下挂起的 timer。
    await Future<void>.delayed(const Duration(milliseconds: 160));
  });

  test('拒绝权限只出错误浮层，应用页面仍然可用', () async {
    host.onRequest = (op, frame) => switch (op) {
          'open' => host.result(frame, openBody()),
          'render' => host.result(frame, renderBody()),
          'invoke' => host.error(
            frame,
            'E_PERMISSION_DENIED',
            '用户未授予 agent.chat',
          ),
          'eval' => host.result(
            frame,
            <String, Object?>{'derivedPatch': <String, Object?>{}},
          ),
          _ => host.result(frame, const <String, Object?>{'ok': true}),
        };

    final session = await MiniAppInstalledSessions.open(
      service: host.service(),
      appId: 'com.example.todo',
    );
    addTearDown(session.dispose);

    await session.invoke('askAi', <String, Object?>{'text': '写周报'});
    expect(session.issue?.code, 'E_PERMISSION_DENIED');
    expect(session.tree, isNotNull,
        reason: '被拒绝的能力不应关掉应用页面');
    await Future<void>.delayed(const Duration(milliseconds: 160));
  });
}

void _installedConfigUsesHostPagesAndNetwork() {
  test('已装会话采用主机页面表 / 动作表 / 图片域名交集', () async {
    final host = FakeInstallHost();
    addTearDown(host.dispose);
    host.onRequest = (op, frame) => switch (op) {
          'open' => host.result(frame, openBody()),
          'render' => host.result(
            frame,
            <String, Object?>{
              ...renderBody(),
              'pages': <String, Object?>{
                'home': <String, Object?>{
                  'data': <String, Object?>{},
                  'tree': <String, Object?>{
                    'type': 'text',
                    'text': 'home',
                  },
                },
                'detail': <String, Object?>{
                  'data': <String, Object?>{},
                  'tree': <String, Object?>{
                    'type': 'text',
                    'text': 'detail',
                  },
                },
              },
              'actions': <String, Object?>{
                'addTodo': <String, Object?>{
                  'type': 'declarative',
                  'steps': <Object?>[],
                },
              },
              'network': <String, Object?>{
                'allow': <Object?>['cdn.example.com'],
              },
              'permissions': <Object?>[
                'net.request:cdn.example.com',
                'agent.chat',
              ],
            },
          ),
          _ => host.result(frame, const <String, Object?>{'ok': true}),
        };
    final session = await MiniAppInstalledSessions.open(
      service: host.service(),
      appId: 'com.example.todo',
    );
    addTearDown(session.dispose);
    expect(session.runtime.pages.keys, containsAll(<String>['home', 'detail']));
    expect(session.runtime.actions?.keys, contains('addTodo'));
    expect(session.runtime.allowedImageHosts, <String>['cdn.example.com']);
    expect(session.runtime.networkImagesAllowed, isTrue);
  });
}

void _deniedNetworkGrantDisablesRemoteImages() {
  test('用户拒绝 net.request 后已装应用不能加载远程图片', () async {
    final host = FakeInstallHost();
    addTearDown(host.dispose);
    host.onRequest = (op, frame) => switch (op) {
          'open' => host.result(frame, <String, Object?>{
                ...openBody(),
                'grants': <String, Object?>{
                  'net.request:cdn.example.com': 'deny',
                },
              }),
          'render' => host.result(frame, <String, Object?>{
                ...renderBody(),
                'network': <String, Object?>{
                  'allow': <Object?>['cdn.example.com'],
                },
                'permissions': <Object?>['net.request:cdn.example.com'],
              }),
          _ => host.result(frame, const <String, Object?>{'ok': true}),
        };
    final session = await MiniAppInstalledSessions.open(
      service: host.service(),
      appId: 'com.example.todo',
    );
    addTearDown(session.dispose);
    expect(session.runtime.allowedImageHosts, isEmpty);
    expect(session.runtime.networkImagesAllowed, isFalse);
  });
}

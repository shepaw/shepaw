/// P1-3 开发者模式 UI：错误浮层、Bridge 日志、存储查看，以及预览页
/// 收到 `app_event` 后的热更新 / 诊断行为。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/app_frames.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/screens/miniapps/miniapp_host_screen.dart';
import 'package:shepaw/services/miniapp/miniapp_dev_tools.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';
import 'package:shepaw/services/miniapp/miniapp_runtime.dart';
import 'package:shepaw/services/miniapp/miniapp_session.dart';
import 'package:shepaw/services/miniapp/miniapp_session_factory.dart';

import '../../services/miniapp/miniapp_hot_reload_test.dart'
    show hotReloadPayload;
import '../../widgets/miniapp/miniapp_test_session.dart';

const _launch = MiniAppLaunch(
  appId: 'com.example.todo',
  draftId: 'dft_1',
  title: 'AI 待办',
);

/// 故意把 create() 挂起，模拟 openPreview()+render() 还没完成的加载期。
class _DelayedFactory extends MiniAppSessionFactory {
  _DelayedFactory(this.session);

  final MiniAppSession session;
  final Completer<void> gate = Completer<void>();

  @override
  Future<MiniAppSession> create({
    required MiniAppLaunch launch,
    void Function(MiniAppRuntimeEffect effect)? onEffect,
    void Function()? onCloseRequested,
  }) async {
    await gate.future;
    return session;
  }
}

void main() {
  testWidgets('开发者模式面板显示诊断 / Bridge 日志 / 存储', (tester) async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final tools = MiniAppDevTools(
      launch: _launch,
      control: controller.stream,
      send: (frame) async => true,
    );
    final session = testSession(
      tree: <String, Object?>{'type': 'text', 'text': '旧文案'},
      data: <String, Object?>{'draft': ''},
    );
    await session.ready;
    await session.setData(<String, Object?>{'draft': '用户正在输入'});
    addTearDown(() async {
      await controller.close();
      session.dispose();
      tools.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MiniAppHostScreen(
          launch: _launch,
          session: session,
          devTools: tools,
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('miniapp-dev-mode-toggle')), findsOneWidget);
    expect(find.byKey(const Key('miniapp-dev-panel')), findsNothing);

    await tester.tap(find.byKey(const Key('miniapp-dev-mode-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('miniapp-dev-panel')), findsOneWidget);
    expect(find.byKey(const Key('miniapp-dev-diagnostics')), findsOneWidget);
    expect(find.text('暂无诊断，草稿校验通过'), findsOneWidget);

    await tester.tap(find.byKey(const Key('miniapp-dev-tab-bridge')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('miniapp-dev-bridge-log')), findsOneWidget);

    await tester.tap(find.byKey(const Key('miniapp-dev-tab-storage')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('miniapp-dev-storage')), findsOneWidget);
    expect(find.textContaining('state.draft'), findsOneWidget);
  });

  testWidgets('draft_changed 热更新保留 state，diagnostics 保留树并显示诊断', (tester) async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final tools = MiniAppDevTools(
      launch: _launch,
      control: controller.stream,
      send: (frame) async => true,
    );
    final session = testSession(
      tree: <String, Object?>{'type': 'text', 'text': '旧文案'},
      data: <String, Object?>{'draft': ''},
    );
    await session.ready;
    await session.setData(<String, Object?>{'draft': '用户正在输入'});
    addTearDown(() async {
      await controller.close();
      session.dispose();
      tools.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MiniAppHostScreen(
          launch: _launch,
          session: session,
          devTools: tools,
        ),
      ),
    );
    await tester.pump();

    controller.add(PeerControlEvent(
      peerId: '',
      data: buildAppEventFrame(
        appId: _launch.appId,
        event: kAppEventDraftChanged,
        payload: hotReloadPayload(text: '新文案'),
      ),
    ));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect('${session.tree}', contains('新文案'));
    expect(session.state['draft'], '用户正在输入');
    expect(tools.hotReloadCount, 1);
    expect(find.byKey(const Key('miniapp-hot-reload-latency')), findsOneWidget);
    expect(find.byKey(const Key('miniapp-error-location')), findsNothing);

    controller.add(PeerControlEvent(
      peerId: '',
      data: buildAppEventFrame(
        appId: _launch.appId,
        event: kAppEventDiagnostics,
        payload: <String, Object?>{
          ...hotReloadPayload(text: '不该出现的半成品'),
          'diagnostics': <Object?>[
            <String, Object?>{
              'code': 'E_PAGE_NODE_INVALID',
              'message': 'pages/home.json:12 body 必须是对象',
              'path': 'pages/home.json',
              'line': 12,
            },
          ],
        },
      ),
    ));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const Key('miniapp-error-location')), findsOneWidget);
    expect(find.text('pages/home.json:12'), findsOneWidget);
    expect(find.text('E_PAGE_NODE_INVALID'), findsOneWidget);
    // 上一棵可用树没有被半成品替换。
    expect('${session.tree}', contains('新文案'));
    expect('${session.tree}', isNot(contains('不该出现的半成品')));
  });

  testWidgets('热更新保留用户已输入的文本（结构变化后也还原）', (tester) async {
    final session = testSession(
      tree: <String, Object?>{
        'type': 'input',
        'id': 'nameInput',
        'defaultValue': '',
      },
    );
    await session.ready;
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MiniAppHostScreen(
          launch: _launch,
          session: session,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.enterText(find.byType(TextField), '用户还没提交');
    await tester.pump();
    expect(find.text('用户还没提交'), findsOneWidget);

    // 新树给输入加了一层 column：即使 widget 被重建，文本也要还在。
    await session.applyHotReload(<String, Object?>{
      ...hotReloadPayload(),
      'pages': <String, Object?>{
        'home': <String, Object?>{
          'data': <String, Object?>{},
          'tree': <String, Object?>{
            'type': 'column',
            'children': <Object?>[
              <String, Object?>{
                'type': 'input',
                'id': 'nameInput',
                'defaultValue': '',
              },
            ],
          },
          'bindings': <String, Object?>{},
        },
      },
    });
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.text('用户还没提交'), findsOneWidget);
  });

  testWidgets('加载期到达的热更新会在会话挂上后重放', (tester) async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final session = testSession(
      tree: <String, Object?>{'type': 'text', 'text': '旧文案'},
    );
    await session.ready;
    // session 由 screen 拥有并在 dispose 时释放，这里不要再 dispose 一次。
    addTearDown(controller.close);
    final tools = MiniAppDevTools(
      launch: _launch,
      control: controller.stream,
      send: (frame) async => true,
    );
    final factory = _DelayedFactory(session);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MiniAppHostScreen(
          launch: _launch,
          devTools: tools,
          sessionFactory: factory,
        ),
      ),
    );
    await tester.pump();

    controller.add(PeerControlEvent(
      peerId: '',
      data: buildAppEventFrame(
        appId: _launch.appId,
        event: kAppEventDraftChanged,
        payload: hotReloadPayload(),
      ),
    ));
    await tester.pump();
    expect(tools.hotReloadCount, 0, reason: '加载期不能先报热更新成功');

    factory.gate.complete();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(tools.hotReloadCount, 1);
    expect('${session.tree}', contains('新文案'));
  });
}

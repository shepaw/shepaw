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

/// 模拟 requires_render 的额外 RTT，并记录主机 render 结果落地时刻。
class _TimedRenderExecutor implements MiniAppHostExecutor, MiniAppRenderSource {
  int renderCalls = 0;
  int? renderCompletedAtMs;

  @override
  Future<MiniAppHostOutcome> invoke(MiniAppHostInvoke request) async =>
      const MiniAppHostOutcome();

  @override
  Future<MiniAppHostOutcome> eval(MiniAppHostEval request) async =>
      const MiniAppHostOutcome();

  @override
  Future<Map<String, Object?>> render() async {
    renderCalls += 1;
    await Future<void>.value();
    renderCompletedAtMs = DateTime.now().millisecondsSinceEpoch;
    return <String, Object?>{
      'page': 'home',
      'pages': <String, Object?>{
        'home': <String, Object?>{
          'data': <String, Object?>{'draft': ''},
          'tree': <String, Object?>{'type': 'text', 'text': '主机当前树'},
          'bindings': <String, Object?>{},
        },
      },
      'actions': <String, Object?>{},
      'state': <String, Object?>{},
      'baseRevision': 0,
    };
  }
}

MiniAppSession _renderSession(_TimedRenderExecutor executor) {
  final runtime = MiniAppRuntime(
    config: const MiniAppRuntimeConfig(
      appId: 'test',
      rootPage: 'home',
      pages: <String, MiniAppPageDef>{
        'home': MiniAppPageDef(
          data: <String, Object?>{'draft': ''},
          tree: <String, Object?>{'type': 'text', 'text': '旧文案'},
        ),
      },
    ),
    executor: executor,
  );
  return MiniAppSession(
    runtime: runtime,
    launch: const MiniAppLaunch(appId: 'test', draftId: 'dft_1'),
  );
}

Map<String, Object?> _draftChangedPayload(
  Object? sentAtMs, {
  int revision = 3,
  String text = '新文案',
  bool requiresRender = false,
}) {
  final payload = <String, Object?>{
    ...hotReloadPayload(text: text),
    'draft_revision': revision,
    'sent_at_ms': sentAtMs,
    if (requiresRender) 'requires_render': true,
  };
  if (sentAtMs == null) payload.remove('sent_at_ms');
  return payload;
}

void _emitDraftChanged(
  StreamController<PeerControlEvent> controller,
  Map<String, Object?> payload,
) {
  controller.add(PeerControlEvent(
    peerId: '',
    data: buildAppEventFrame(
      appId: _launch.appId,
      event: kAppEventDraftChanged,
      payload: payload,
    ),
  ));
}

int _visibleLogCount(MiniAppDevTools tools) =>
    tools.log.where((entry) => entry.op == 'hot_reload_visible').length;

Future<void> _pumpUntilVisibleLogs(
  WidgetTester tester,
  MiniAppDevTools tools,
  int count,
) async {
  for (var i = 0; i < 10 && _visibleLogCount(tools) < count; i++) {
    await tester.pump();
  }
}

Future<void> _pumpHost(
  WidgetTester tester, {
  required MiniAppSession session,
  required MiniAppDevTools tools,
}) async {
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

    _emitDraftChanged(
      controller,
      _draftChangedPayload(DateTime.now().millisecondsSinceEpoch - 120),
    );
    await _pumpUntilVisibleLogs(tester, tools, 1);

    expect('${session.tree}', contains('新文案'));
    expect(session.state['draft'], '用户正在输入');
    expect(tools.hotReloadCount, 1);
    expect(find.byKey(const Key('miniapp-hot-reload-latency')), findsOneWidget);
    expect(find.byKey(const Key('miniapp-error-location')), findsNothing);
    final visibleLatency = tools.visibleLatencyMs;
    final paintedAt = tools.lastPaintedAtMs;
    final visibleLogs = _visibleLogCount(tools);
    expect(visibleLatency, isNotNull);
    expect(paintedAt, isNotNull);
    expect(visibleLogs, 1);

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
    // diagnostics 只换错误浮层：不新增可见更新，也不覆盖上一轮的 paint 终点。
    expect(tools.visibleLatencyMs, visibleLatency);
    expect(tools.lastPaintedAtMs, paintedAt);
    expect(_visibleLogCount(tools), visibleLogs);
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

  testWidgets('普通热更新 post-frame 之后才记 paint 时间戳，到可见 = paint − sent_at_ms',
      (tester) async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final tools = MiniAppDevTools(
      launch: _launch,
      control: controller.stream,
      send: (frame) async => true,
    );
    tools.setDevMode(true);
    final session = testSession(
      tree: <String, Object?>{'type': 'text', 'text': '旧文案'},
      data: <String, Object?>{'draft': ''},
    );
    await session.ready;
    addTearDown(() async {
      await controller.close();
      session.dispose();
      tools.dispose();
    });
    await _pumpHost(tester, session: session, tools: tools);

    final sentAt = DateTime.now().millisecondsSinceEpoch - 120;
    int? countAtPostFrame;
    int? paintedAtAtPostFrame;
    // 这个回调比预览页的 paint 测量回调先注册：它执行时帧已绘制，
    // 但测量回调还没写时间戳。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      countAtPostFrame = tools.hotReloadCount;
      paintedAtAtPostFrame = tools.lastPaintedAtMs;
    });
    _emitDraftChanged(controller, _draftChangedPayload(sentAt));
    expect(tools.lastPaintedAtMs, isNull);
    expect(tools.visibleLatencyMs, isNull);
    await _pumpUntilVisibleLogs(tester, tools, 1);
    // 测量回调里的 notifyListeners 会再排一帧，角标文本要等这帧才刷新。
    await tester.pump();

    expect(countAtPostFrame, 1, reason: '回调执行时新树已应用');
    expect(paintedAtAtPostFrame, isNull,
        reason: 'post-frame 测量回调之前不能提前记 paint');
    expect(tools.lastPaintedAtMs, isNotNull,
        reason: 'await tester.pump() 之后才补上 paint 终点');
    final paintedAt = tools.lastPaintedAtMs!;
    final visible = tools.visibleLatencyMs;
    expect(visible, paintedAt - sentAt);
    expect(tools.lastVisibleUpdateMs, paintedAt - sentAt);
    expect(tools.lastHotReloadLatencyMs, isNotNull);
    expect(visible, greaterThanOrEqualTo(tools.lastHotReloadLatencyMs!));

    final entry = tools.log.singleWhere(
      (entry) => entry.op == 'hot_reload_visible',
    );
    expect(entry.detail, contains('到可见 $visible ms'));
    final panelBadge =
        tester.widget<Text>(find.byKey(const Key('miniapp-dev-latency')));
    expect(panelBadge.data, contains('到可见 $visible ms'));
    expect(panelBadge.data,
        contains('解析 ${tools.lastHotReloadLatencyMs} ms'));
    final appBarBadge = tester.widget<Text>(
      find.byKey(const Key('miniapp-hot-reload-latency')),
    );
    expect(appBarBadge.data, contains('到可见 $visible ms'));
  });

  testWidgets('requires_render 分支把额外 render RTT 算进到可见窗口',
      (tester) async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final tools = MiniAppDevTools(
      launch: _launch,
      control: controller.stream,
      send: (frame) async => true,
    );
    final executor = _TimedRenderExecutor();
    final session = _renderSession(executor);
    await session.ready;
    addTearDown(() async {
      await controller.close();
      session.dispose();
      tools.dispose();
    });
    await _pumpHost(tester, session: session, tools: tools);

    final sentAt = DateTime.now().millisecondsSinceEpoch - 120;
    _emitDraftChanged(
      controller,
      _draftChangedPayload(sentAt, revision: 4, requiresRender: true),
    );
    await _pumpUntilVisibleLogs(tester, tools, 1);

    expect(executor.renderCalls, 1);
    expect('${session.tree}', contains('主机当前树'));
    expect(executor.renderCompletedAtMs, isNotNull);
    final renderCompleted = executor.renderCompletedAtMs!;
    expect(tools.lastPaintedAtMs, isNotNull);
    final paintedAt = tools.lastPaintedAtMs!;
    expect(paintedAt >= renderCompleted, isTrue,
        reason: 'paint 终点在额外 render RTT 之后');
    expect(tools.visibleLatencyMs, paintedAt - sentAt);
    expect(tools.visibleLatencyMs! >= renderCompleted - sentAt, isTrue,
        reason: '额外 RTT 落在同一个窗口内');
    final entry = tools.log.singleWhere(
      (entry) => entry.op == 'hot_reload_visible',
    );
    expect(entry.detail, contains('到可见 ${tools.visibleLatencyMs} ms'));
  });

  testWidgets('缺 sent_at_ms / 时钟倾斜时 post-frame 也不产生假到可见延迟',
      (tester) async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final tools = MiniAppDevTools(
      launch: _launch,
      control: controller.stream,
      send: (frame) async => true,
    );
    final session = testSession(
      tree: <String, Object?>{'type': 'text', 'text': '旧文案'},
    );
    await session.ready;
    addTearDown(() async {
      await controller.close();
      session.dispose();
      tools.dispose();
    });
    await _pumpHost(tester, session: session, tools: tools);

    final now = DateTime.now().millisecondsSinceEpoch;
    final starts = <Object?>[now + 5000, null, now - 60001];
    for (var i = 0; i < starts.length; i++) {
      final expectedLogs = i + 1;
      _emitDraftChanged(
        controller,
        _draftChangedPayload(
          starts[i],
          revision: 4 + i,
          text: '文案 $i',
        ),
      );
      await _pumpUntilVisibleLogs(tester, tools, expectedLogs);
      expect(_visibleLogCount(tools), expectedLogs);
      expect(tools.visibleLatencyMs, isNull,
          reason: 'sent_at_ms=${starts[i]}');
      expect(tools.lastVisibleUpdateMs, isNull);
      expect(tools.lastPaintedAtMs, isNotNull);
      final entry = tools.log.lastWhere(
        (entry) => entry.op == 'hot_reload_visible',
      );
      expect(entry.detail, contains('到可见 - ms'));
      expect(entry.detail, contains('无可信窗口'));
    }
  });
}

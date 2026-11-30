import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/screens/jade_slip_editor_screen.dart';
import 'package:shepaw/screens/miniapps/miniapp_host_screen.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';
import 'package:shepaw/services/miniapp/miniapp_runtime.dart';
import 'package:shepaw/services/miniapp/miniapp_session.dart';
import 'package:shepaw/services/miniapp/miniapp_session_factory.dart';

class _SlipEffectExecutor implements MiniAppHostExecutor, MiniAppHandlerExecutor {
  List<MiniAppRuntimeEffect> effects = const <MiniAppRuntimeEffect>[];

  @override
  Future<MiniAppHostOutcome> invoke(MiniAppHostInvoke request) async =>
      const MiniAppHostOutcome();

  @override
  Future<MiniAppHostOutcome> eval(MiniAppHostEval request) async =>
      const MiniAppHostOutcome();

  @override
  Future<MiniAppHostOutcome> executeHandler(
    MiniAppHostHandler request,
  ) async => MiniAppHostOutcome(effects: effects);
}

/// 让宿主壳自己把 `_executeEffect` 传给会话，再从会话真的发一次 effect。
class _CapturingFactory extends MiniAppSessionFactory {
  final executor = _SlipEffectExecutor();
  MiniAppSession? session;

  @override
  Future<MiniAppSession> create({
    required MiniAppLaunch launch,
    void Function(MiniAppRuntimeEffect effect)? onEffect,
    void Function()? onCloseRequested,
  }) async {
    final created = MiniAppSession(
      runtime: MiniAppRuntime(
        config: const MiniAppRuntimeConfig(rootPage: 'home'),
        executor: executor,
      ),
      launch: launch,
      onEffect: onEffect,
      onCloseRequested: onCloseRequested,
    );
    session = created;
    return created;
  }
}

class _RecordingObserver extends NavigatorObserver {
  final List<Route<dynamic>> pushed = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route);
    super.didPush(route, previousRoute);
  }
}

Widget _app(_CapturingFactory factory, _RecordingObserver observer) {
  return MaterialApp(
    navigatorObservers: <NavigatorObserver>[observer],
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: MiniAppHostScreen(
      launch: const MiniAppLaunch(appId: 'test'),
      sessionFactory: factory,
    ),
  );
}

Future<void> _dispatch(_CapturingFactory factory) {
  return factory.session!.dispatchHandler(
    const <String, Object?>{'call': 'slips.get'},
    nodeId: 'node-1',
    eventName: 'onTap',
  );
}

void main() {
  testWidgets('ui.openSlip 跳回原生玉简编辑器并 trim slipId', (tester) async {
    final factory = _CapturingFactory();
    final observer = _RecordingObserver();
    await tester.pumpWidget(_app(factory, observer));
    await tester.pump();
    await tester.pump();
    final session = factory.session;
    expect(session, isNotNull);

    factory.executor.effects = const <MiniAppRuntimeEffect>[
      MiniAppRuntimeEffect(
        call: 'ui.openSlip',
        args: <String, Object?>{'slipId': '  slip-42  '},
      ),
    ];
    final before = observer.pushed.length;
    await _dispatch(factory);

    expect(observer.pushed.length, before + 1);
    final route = observer.pushed.last;
    expect(route, isA<MaterialPageRoute<void>>());
    final widget = (route as MaterialPageRoute<void>).builder(
      tester.element(find.byType(MiniAppHostScreen)),
    );
    expect(widget, isA<JadeSlipEditorScreen>());
    expect((widget as JadeSlipEditorScreen).slipId, 'slip-42');
  });

  testWidgets('空白 / 非字符串 slipId 不导航', (tester) async {
    final factory = _CapturingFactory();
    final observer = _RecordingObserver();
    await tester.pumpWidget(_app(factory, observer));
    await tester.pump();
    await tester.pump();

    factory.executor.effects = const <MiniAppRuntimeEffect>[
      MiniAppRuntimeEffect(
        call: 'ui.openSlip',
        args: <String, Object?>{'slipId': '   '},
      ),
      MiniAppRuntimeEffect(call: 'ui.openSlip'),
      MiniAppRuntimeEffect(
        call: 'ui.openSlip',
        args: <String, Object?>{'slipId': 42},
      ),
    ];
    final before = observer.pushed.length;
    await _dispatch(factory);

    expect(observer.pushed.length, before);
  });
}

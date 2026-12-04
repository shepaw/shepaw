import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/screens/miniapps/miniapp_host_screen.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';
import 'package:shepaw/services/miniapp/miniapp_runtime.dart';
import 'package:shepaw/services/miniapp/miniapp_session.dart';

class _NoopExecutor implements MiniAppHostExecutor {
  const _NoopExecutor();
  @override
  Future<MiniAppHostOutcome> invoke(MiniAppHostInvoke request) async =>
      const MiniAppHostOutcome();

  @override
  Future<MiniAppHostOutcome> eval(MiniAppHostEval request) async =>
      const MiniAppHostOutcome();
}

MiniAppSession _sessionWithEventHandler() {
  final runtime = MiniAppRuntime(
    config: const MiniAppRuntimeConfig(
      appId: 'com.example.board',
      rootPage: 'home',
      pages: <String, MiniAppPageDef>{
        'home': MiniAppPageDef(
          onEvent: <String, MiniAppEventHandler>{
            'slip.changed': MiniAppEventHandler(
              navigate: 'refreshed',
              params: <String, Object?>{},
            ),
          },
        ),
        'refreshed': MiniAppPageDef(),
      },
    ),
    executor: const _NoopExecutor(),
  );
  return MiniAppSession(
    runtime: runtime,
    launch: const MiniAppLaunch(appId: 'com.example.board'),
  );
}

void main() {
  testWidgets('slip.changed app_event 派发给本应用的 onEvent 处理器', (tester) async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    addTearDown(controller.close);
    final session = _sessionWithEventHandler();
    addTearDown(session.dispose);

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: MiniAppHostScreen(
        launch: const MiniAppLaunch(
          appId: 'com.example.board',
          peerId: 'host',
        ),
        session: session,
        control: controller.stream,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await session.ready;
    expect(session.snapshot.page, 'home');

    // 别的 app 的事件不能被串进当前会话。
    controller.add(PeerControlEvent(
      peerId: 'host',
      data: <String, dynamic>{
        'type': 'app_event',
        'app_id': 'com.example.other',
        'event': 'slip.changed',
        'payload': <String, dynamic>{'slip_id': 'sl_1'},
      },
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(session.snapshot.page, 'home');

    // 第二台配对主机即使伪造出正确的 app_id，也不能触发本会话的
    // onEvent（controlEvents 是全部 peer 的广播，必须按绑定主机过滤）。
    controller.add(PeerControlEvent(
      peerId: 'foreign-host',
      data: <String, dynamic>{
        'type': 'app_event',
        'app_id': 'com.example.board',
        'event': 'slip.changed',
        'payload': <String, dynamic>{'slip_id': 'sl_1'},
      },
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(session.snapshot.page, 'home');

    // 本应用的事件触发 onEvent → 跳到 refreshed 页。
    controller.add(PeerControlEvent(
      peerId: 'host',
      data: <String, dynamic>{
        'type': 'app_event',
        'app_id': 'com.example.board',
        'event': 'slip.changed',
        'payload': <String, dynamic>{'slip_id': 'sl_1'},
      },
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(session.snapshot.page, 'refreshed');
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/screens/miniapps/miniapp_host_screen.dart';
import 'package:shepaw/service_locator.dart';
import 'package:shepaw/services/miniapp/miniapp_install_service.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';

import '../../widgets/miniapp/miniapp_test_session.dart';

import '../../services/miniapp/miniapp_install_fake_host.dart';

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: home,
    );

void main() {
  late FakeInstallHost host;

  setUp(() {
    host = FakeInstallHost();
    getIt.registerSingleton<MiniAppInstallService>(host.service());
  });
  tearDown(() async {
    host.dispose();
    await getIt.reset();
  });

  const draftLaunch = MiniAppLaunch(
    appId: 'com.example.todo',
    draftId: 'dft_1',
    title: 'AI 待办',
  );

  testWidgets('预览页有「安装到本机」入口，点开进确认页', (tester) async {
    host.onRequest = (op, frame) => host.result(frame, prepareBody());
    final session = testSession(title: 'AI 待办');
    addTearDown(session.dispose);
    await tester.pumpWidget(_app(MiniAppHostScreen(
      launch: draftLaunch,
      session: session,
    )));
    await tester.pump();

    final button = find.byKey(const Key('miniapp-install-to-device'));
    expect(button, findsOneWidget);
    expect(find.text('安装到本机'), findsOneWidget);

    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));

    // 入口确实走主机确认门：prepare 帧带 app_id / draft_id 且不带会话令牌。
    final prepareFrame = host.frameFor('install');
    expect(prepareFrame['phase'], 'prepare');
    expect(prepareFrame['app_id'], 'com.example.todo');
    expect(prepareFrame['draft_id'], 'dft_1');
    expect(prepareFrame['source'], 'self');
    expect(prepareFrame.containsKey('preview_session_token'), isFalse);
    expect(prepareFrame.containsKey('install_session_token'), isFalse);
  });

  testWidgets('已安装 / 没有草稿 id 的页面不显示安装入口', (tester) async {
    const installedLaunch = MiniAppLaunch(
      appId: 'com.example.todo',
      title: 'AI 待办',
    );
    final session = testSession(title: 'AI 待办');
    addTearDown(session.dispose);
    await tester.pumpWidget(_app(MiniAppHostScreen(
      launch: installedLaunch,
      session: session,
    )));
    await tester.pump();
    expect(find.byKey(const Key('miniapp-install-to-device')), findsNothing);
  });
}

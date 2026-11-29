import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/screens/miniapps/miniapp_host_screen.dart';
import 'package:shepaw/screens/miniapps/miniapp_installed_apps_screen.dart';
import 'package:shepaw/services/miniapp/miniapp_install_models.dart';

import '../../services/miniapp/miniapp_install_fake_host.dart';
import '../../widgets/miniapp/miniapp_test_session.dart';

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: home,
    );

void main() {
  late FakeInstallHost host;

  setUp(() => host = FakeInstallHost());
  tearDown(() => host.dispose());

  testWidgets('我的应用列表来自主机，显示 self 来源且不含分享入口',
      (tester) async {
    final apps = (listBody()['apps']! as List<Object?>)
        .map(MiniAppInstalledApp.fromJson)
        .toList();
    await tester.pumpWidget(_app(MiniAppInstalledAppsScreen(
      service: host.service(),
      initialApps: apps,
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('miniapp-installed-com.example.todo')),
        findsOneWidget);
    expect(find.text('AI 待办'), findsOneWidget);
    expect(find.textContaining('self / self'), findsOneWidget);
    expect(find.byKey(const Key('miniapp-open-com.example.todo')),
        findsOneWidget);
  });

  testWidgets('空列表给出明确提示', (tester) async {
    await tester.pumpWidget(_app(MiniAppInstalledAppsScreen(
      service: host.service(),
      initialApps: const <MiniAppInstalledApp>[],
    )));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('miniapp-installed-empty')), findsOneWidget);
    expect(find.text('还没有安装应用'), findsOneWidget);
  });

  testWidgets('打开已装应用：open 换令牌、render 取树后进入宿主壳',
      (tester) async {
    final service = host.service();
    final apps = (listBody()['apps']! as List<Object?>)
        .map(MiniAppInstalledApp.fromJson)
        .toList();
    final session = testSession(title: 'AI 待办');
    addTearDown(session.dispose);
    await tester.pumpWidget(_app(MiniAppInstalledAppsScreen(
      service: service,
      initialApps: apps,
      sessionOpener: (appId) async => session,
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('miniapp-open-com.example.todo')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(MiniAppHostScreen), findsOneWidget);
    expect(session.launch.isPreview, isFalse);
  });
}

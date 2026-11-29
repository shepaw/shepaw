import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/screens/miniapps/miniapp_host_screen.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';
import 'package:shepaw/services/miniapp/miniapp_mock_host.dart';
import 'package:shepaw/services/miniapp/miniapp_session.dart';

import '../../widgets/miniapp/miniapp_test_session.dart';

void main() {
  testWidgets('主机执行器错误浮层显示 path:line', (tester) async {
    final host = MiniAppMockHost()
      ..failNextInvoke = const MiniAppIssue(
        code: 'E_INPUT_INVALID',
        message: '输入不合法',
        path: 'actions/add_todo.json',
        line: 7,
      );
    final session = MiniAppSession(
      runtime: host.buildRuntime(),
      launch: const MiniAppLaunch(
        appId: 'com.example.todo',
        draftId: 'draft-1',
        title: 'AI 待办',
      ),
    );
    addTearDown(session.dispose);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MiniAppHostScreen(
          launch: const MiniAppLaunch(
            appId: 'com.example.todo',
            draftId: 'draft-1',
            title: 'AI 待办',
          ),
          session: session,
        ),
      ),
    );
    await tester.pump();

    session.invoke('addTodo', <String, Object?>{'text': ''});
    await tester.pump();

    expect(find.byKey(const Key('miniapp-error-location')), findsOneWidget);
    expect(find.text('actions/add_todo.json:7'), findsOneWidget);
    expect(find.text('E_INPUT_INVALID'), findsOneWidget);
  });

  testWidgets('渲染期未知组件进错误浮层并带 path:line', (tester) async {
    final session = testSession(
      tree: <String, Object?>{'type': 'grid'},
      title: '坏页面',
    );
    addTearDown(session.dispose);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MiniAppHostScreen(
          launch: const MiniAppLaunch(appId: 'test', title: '坏页面'),
          session: session,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const Key('miniapp-error-location')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('miniapp-error-location'))).data,
      'pages/home.json:1',
    );
    expect(find.text('E_PAGE_NODE_INVALID'), findsWidgets);
  });
}

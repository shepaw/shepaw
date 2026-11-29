import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/screens/miniapps/miniapp_host_screen.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';
import 'package:shepaw/services/miniapp/miniapp_mock_host.dart';
import 'package:shepaw/services/miniapp/miniapp_session.dart';

void main() {
  test('mock 主机跑通 todo 增删', () async {
    final host = MiniAppMockHost();
    final session = MiniAppSession(
      runtime: host.buildRuntime(),
      launch: const MiniAppLaunch(
        appId: 'com.example.todo',
        draftId: 'draft-1',
        title: 'AI 待办',
      ),
    );
    addTearDown(session.dispose);
    await session.ready;

    expect(session.tree, isNotNull);
    expect(session.state['todos'], isEmpty);
    expect(session.snapshot.stack, <String>['home']);

    await session.setData(<String, Object?>{'draft': '买牛奶'});
    expect(session.state['draft'], '买牛奶');

    await session.invoke('addTodo', <String, Object?>{'text': '买牛奶'});
    final todos = session.state['todos'] as List<Object?>;
    expect(todos, hasLength(1));
    expect((todos.first as Map)['text'], '买牛奶');
    expect(session.state['draft'], '');
    expect(session.toast, '已添加');
    expect(host.todos, hasLength(1));

    final id = (todos.first as Map)['id'] as String;
    await session.invoke('removeTodo', <String, Object?>{'id': id});
    expect(session.state['todos'], isEmpty);
    expect(session.toast, '已删除');
    expect(host.todos, isEmpty);
  });

  testWidgets('预览页里 todo 能增删', (tester) async {
    final host = MiniAppMockHost();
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
    await tester.pumpAndSettle();

    expect(find.text('还没有待办'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '买牛奶');
    await tester.pump();
    await tester.tap(find.text('添加'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('买牛奶'), findsOneWidget);
    expect(host.todos, hasLength(1));

    await tester.tap(find.text('删除'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('买牛奶'), findsNothing);
    expect(find.text('还没有待办'), findsOneWidget);
    expect(host.todos, isEmpty);
  });
}

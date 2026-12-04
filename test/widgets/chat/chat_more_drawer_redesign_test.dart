import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/widgets/chat/chat_more_drawer.dart';
import 'package:shepaw/widgets/chat/chat_panel_scope.dart';

/// 抽屉重构后的 Header / 搜索工具条契约：底部常驻 footer 归零、Header 多图标
/// 与 `⋯` 菜单、工具条里的 `+`、批量选择时整条工具条隐藏、以及原有 300ms
/// 搜索防抖都没有回退。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// [onPopRoute] 用 [ChatPanelScope] 顶掉 Navigator.pop，既能验证「先关面板
  /// 再回调」，也避免在 root 路由上 pop 掉整个测试页面。
  Widget drawerPage({
    required List<String> queries,
    List<ChatDrawerAction> headerIconActions = const [],
    List<ChatDrawerAction> headerMenuActions = const [],
    List<ChatDrawerAction> footerActions = const [],
    VoidCallback? onNewSession,
    ValueListenable<bool>? toolbarHidden,
    VoidCallback? onPopRoute,
  }) {
    return MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: ChatPanelScope(
          popRouteIfAny: onPopRoute ?? () {},
          child: ChatMoreDrawer(
            header: const Text('header'),
            searchHint: '搜索会话',
            headerIconActions: headerIconActions,
            headerMenuActions: headerMenuActions,
            footerActions: footerActions,
            onNewSession: onNewSession,
            toolbarHidden: toolbarHidden,
            bodyBuilder: (context, query) {
              queries.add(query);
              return Text('body:$query', key: const Key('search-body'));
            },
          ),
        ),
      ),
    );
  }

  testWidgets('footerActions 为空时底部不渲染 ListTile / 分隔线', (tester) async {
    final queries = <String>[];
    await tester.pumpWidget(drawerPage(queries: queries));

    expect(queries, ['']);
    expect(find.byType(ListTile), findsNothing);
    // 搜索工具条自己那条分隔线还在，但它在 body 上方，不是底部 footer。
    expect(find.byType(Divider), findsOneWidget);
    expect(
      tester.getRect(find.byType(Divider)).bottom,
      lessThanOrEqualTo(tester.getRect(find.text('body:')).top + 0.01),
    );
  });

  testWidgets('Header 多图标与 ⋯ 菜单：先关面板再触发各自回调', (tester) async {
    var iconTaps = 0;
    var editTaps = 0;
    var slipTaps = 0;
    var pops = 0;
    final queries = <String>[];
    await tester.pumpWidget(drawerPage(
      queries: queries,
      onPopRoute: () => pops++,
      headerIconActions: [
        ChatDrawerAction(
          icon: Icons.folder_open,
          label: '储物袋',
          onTap: () => iconTaps++,
        ),
      ],
      headerMenuActions: [
        ChatDrawerAction(
          icon: Icons.edit_outlined,
          label: '编辑信息',
          onTap: () => editTaps++,
        ),
        ChatDrawerAction(
          icon: Icons.note_alt_outlined,
          label: '转玉简',
          onTap: () => slipTaps++,
        ),
      ],
    ));

    expect(find.byIcon(Icons.folder_open), findsOneWidget);
    expect(find.byTooltip('储物袋'), findsOneWidget);
    expect(find.byKey(const Key('drawer_header_more')), findsOneWidget);
    // 菜单没打开前，菜单项文字不该出现在抽屉里。
    expect(find.text('转玉简'), findsNothing);

    await tester.tap(find.byIcon(Icons.folder_open));
    await tester.pump();
    expect(iconTaps, 1);
    expect(pops, 1, reason: '图标按钮也要先经 closePanelRoute');

    await tester.tap(find.byKey(const Key('drawer_header_more')));
    await tester.pumpAndSettle();
    expect(find.text('编辑信息'), findsOneWidget);
    expect(find.text('转玉简'), findsOneWidget);

    await tester.tap(find.text('转玉简'));
    await tester.pumpAndSettle();
    expect(slipTaps, 1);
    expect(editTaps, 0);
    expect(pops, 2, reason: '菜单项先关面板再回调');
  });

  testWidgets('菜单打开期间 actions 变短：按对象取值不越界、不错点', (tester) async {
    var oldSlip = 0;
    var newEdit = 0;
    final queries = <String>[];
    await tester.pumpWidget(drawerPage(
      queries: queries,
      headerMenuActions: [
        ChatDrawerAction(
            icon: Icons.edit_outlined, label: '编辑群信息', onTap: () {}),
        ChatDrawerAction(
            icon: Icons.assignment_outlined, label: '任务', onTap: () {}),
        ChatDrawerAction(
            icon: Icons.note_alt_outlined,
            label: '转玉简',
            onTap: () => oldSlip++),
      ],
    ));
    await tester.tap(find.byKey(const Key('drawer_header_more')));
    await tester.pumpAndSettle();
    expect(find.text('转玉简'), findsOneWidget);

    // 宿主切到单聊：菜单只剩 2 项，原来第 3 项的下标已经越界。
    await tester.pumpWidget(drawerPage(
      queries: queries,
      headerMenuActions: [
        ChatDrawerAction(
            icon: Icons.edit_outlined,
            label: '编辑 Agent',
            onTap: () => newEdit++),
        ChatDrawerAction(
            icon: Icons.note_alt_outlined, label: '转玉简(新)', onTap: () {}),
      ],
    ));
    await tester.pump();

    await tester.tap(find.text('转玉简'));
    await tester.pumpAndSettle();
    expect(oldSlip, 1, reason: '点的仍是打开菜单那一刻的第 3 项');
    expect(newEdit, 0, reason: '不能按下标复用到新列表里的编辑项');
    expect(tester.takeException(), isNull);
  });

  testWidgets('工具条 + 按钮触发 onNewSession，tooltip 是「新建会话」', (tester) async {
    var newSessions = 0;
    var pops = 0;
    final queries = <String>[];
    await tester.pumpWidget(drawerPage(
      queries: queries,
      onNewSession: () => newSessions++,
      onPopRoute: () => pops++,
    ));

    expect(find.byKey(const Key('drawer_new_session')), findsOneWidget);
    expect(find.byTooltip('新建会话'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);

    await tester.tap(find.byKey(const Key('drawer_new_session')));
    await tester.pump();

    expect(newSessions, 1);
    expect(pops, 1);
  });

  testWidgets('toolbarHidden 隐藏整条搜索工具条，body 拿到空查询', (tester) async {
    final hidden = ValueNotifier<bool>(false);
    addTearDown(hidden.dispose);
    final queries = <String>[];
    await tester.pumpWidget(drawerPage(
      queries: queries,
      onNewSession: () {},
      toolbarHidden: hidden,
    ));

    await tester.enterText(find.byType(TextField), 'abc');
    await tester.pump(const Duration(milliseconds: 300));
    expect(queries.last, 'abc');
    expect(find.byIcon(Icons.search), findsOneWidget);

    hidden.value = true;
    await tester.pump();
    expect(find.byIcon(Icons.search), findsNothing);
    expect(find.byKey(const Key('drawer_new_session')), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(Divider), findsNothing);
    expect(find.text('body:'), findsOneWidget);
    expect(queries.last, '', reason: '批量选择时 bodyBuilder 收到空查询');

    hidden.value = false;
    await tester.pump();
    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(find.byKey(const Key('drawer_new_session')), findsOneWidget);
    expect(find.byType(Divider), findsOneWidget);
    // 已提交的搜索词仍在，恢复工具条后继续交给 body。
    expect(queries.last, 'abc');
  });

  testWidgets('搜索输入仍是停手 300ms 才提交一次，清空立刻回完整列表', (tester) async {
    final queries = <String>[];
    await tester.pumpWidget(drawerPage(queries: queries));
    expect(queries, ['']);

    await tester.enterText(find.byType(TextField), 'a');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField), 'ab');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField), 'abc');
    await tester.pump(const Duration(milliseconds: 299));

    expect(queries.where((q) => q.isNotEmpty), isEmpty);

    await tester.pump(const Duration(milliseconds: 1));
    expect(queries.where((q) => q.isNotEmpty).toList(), ['abc']);
    expect(find.text('body:abc'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.clear));
    await tester.pump();
    expect(queries.last, '');
    expect(find.text('body:'), findsOneWidget);
  });
}

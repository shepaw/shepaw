import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/peer/models/folded_sessions.dart';
import 'package:shepaw/widgets/session_folders.dart';

/// 横向来源胶囊栏：精炼标签、独立计数字、选中态样式与回调。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final folders = [
    const SessionFolderSummary(
        kind: SessionFolderKind.group,
        count: 6,
        updatedAt: 0,
        latestTitle: ''),
    const SessionFolderSummary(
        kind: SessionFolderKind.delegated,
        count: 2,
        updatedAt: 0,
        latestTitle: ''),
    const SessionFolderSummary(
        kind: SessionFolderKind.flow,
        count: 1,
        updatedAt: 0,
        latestTitle: ''),
    const SessionFolderSummary(
        kind: SessionFolderKind.ide,
        count: 4,
        updatedAt: 0,
        latestTitle: ''),
    const SessionFolderSummary(
        kind: SessionFolderKind.terminal,
        count: 3,
        updatedAt: 0,
        latestTitle: ''),
  ];

  Widget page({
    required SessionFolderKind? selected,
    required List<SessionFolderKind?> selections,
  }) =>
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SessionFolderChipBar(
              folders: folders,
              selected: selected,
              onSelected: selections.add,
            ),
          ),
        ),
      );

  testWidgets('胶囊标签与计数分开渲染，栏高 38', (tester) async {
    final selections = <SessionFolderKind?>[];
    await tester.pumpWidget(page(selected: null, selections: selections));

    for (final label in ['私聊', '群聊', 'Agent 发起', '工作流', 'IDE', '终端']) {
      expect(find.text(label), findsOneWidget);
    }
    for (final count in ['6', '2', '1', '4', '3']) {
      expect(find.text(count), findsOneWidget,
          reason: '计数是标签旁边的独立 Text');
    }
    expect(
      find.byWidgetPredicate((w) => w is SizedBox && w.height == 38),
      findsOneWidget,
    );
    expect(find.byType(SessionFolderChipBar), findsOneWidget);
  });

  testWidgets('默认私聊选中态：w600 + 边框；其余胶囊无边框', (tester) async {
    final selections = <SessionFolderKind?>[];
    await tester.pumpWidget(page(selected: null, selections: selections));

    final privateStyle = tester.widget<Text>(find.text('私聊')).style!;
    final idleStyle = tester.widget<Text>(find.text('终端')).style!;
    expect(privateStyle.fontWeight, FontWeight.w600);
    expect(idleStyle.fontWeight, FontWeight.w500);
    expect(privateStyle.color, isNot(idleStyle.color));

    BoxDecoration decorationOf(String label) => tester
            .widget<Container>(find
                .ancestor(of: find.text(label), matching: find.byType(Container))
                .first)
            .decoration!
        as BoxDecoration;
    expect(decorationOf('私聊').border, isNotNull);
    expect(decorationOf('终端').border, isNull);

    // 换成 group 选中：选中态跟着走，私聊退回未选中。
    await tester.pumpWidget(
        page(selected: SessionFolderKind.group, selections: selections));
    expect(tester.widget<Text>(find.text('群聊')).style!.fontWeight,
        FontWeight.w600);
    expect(tester.widget<Text>(find.text('私聊')).style!.fontWeight,
        FontWeight.w500);
  });

  testWidgets('点私聊回调 null，点来源胶囊回调对应 kind', (tester) async {
    final selections = <SessionFolderKind?>[];
    await tester.pumpWidget(page(selected: null, selections: selections));

    await tester.tap(find.text('私聊'));
    await tester.pump();
    await tester.tap(find.text('IDE'));
    await tester.pump();
    await tester.tap(find.text('终端'));
    await tester.pump();

    expect(selections, [null, SessionFolderKind.ide, SessionFolderKind.terminal]);
  });
}

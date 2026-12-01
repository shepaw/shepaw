import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/jade_slip.dart';
import 'package:shepaw/screens/jade_slip_dispatch.dart';
import 'package:shepaw/screens/jade_slip_dispatch_dialog.dart';
import 'package:shepaw/widgets/jade_slip_quick_create/quick_create_strings.dart';

/// 已指派 Agent 的重复派发：会话选择收成一行，点「更改会话」才展开完整列表。
void main() {
  Widget app(
    JadeSlip slip, {
    bool? collapseSessions,
    void Function(JadeSlipDispatchChoice? choice)? onResult,
  }) =>
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: Scaffold(
          body: Builder(builder: (context) {
            return Center(
              child: FilledButton(
                onPressed: () async {
                  final choice = await showJadeSlipDispatchDialog(
                    context,
                    slip: slip,
                    agents: const [],
                    collapseSessions: collapseSessions,
                  );
                  onResult?.call(choice);
                },
                child: const Text('打开弹层'),
              ),
            );
          }),
        ),
      );

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('打开弹层'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  JadeSlip slip({
    String assignee = 'agent-1',
    String sourceChannelId = 'ch-1',
  }) =>
      JadeSlip(
        id: 's1',
        title: '测试玉简',
        assigneeAgentId: assignee,
        assigneeAgentName: '小助手',
        sourceChannelId: sourceChannelId,
        deviceId: 'd1',
        createdAt: 1,
        updatedAt: 2,
      );

  testWidgets('已指派 Agent 时会话选择默认收起，可再展开', (tester) async {
    await tester.pumpWidget(app(slip()));
    await open(tester);

    expect(find.byKey(const ValueKey('slip-dispatch-session-summary')),
        findsOneWidget);
    expect(find.text(qc(lookupAppLocalizations(const Locale('zh')), 'sessionReuse')), findsOneWidget);
    expect(find.text(qc(lookupAppLocalizations(const Locale('zh')), 'changeSession')), findsOneWidget);
    expect(find.text('当前会话'), findsNothing);
    expect(find.text('新开会话'), findsNothing);
    expect(find.text('指定会话'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('slip-dispatch-change-session')));
    await tester.pump();

    expect(find.byKey(const ValueKey('slip-dispatch-session-summary')),
        findsNothing);
    expect(find.text('当前会话'), findsOneWidget);
    expect(find.text('新开会话'), findsOneWidget);
    expect(find.text('指定会话'), findsOneWidget);
  });

  testWidgets('收起态确认一次即可派发，默认复用来源会话', (tester) async {
    JadeSlipDispatchChoice? choice;
    await tester.pumpWidget(app(slip(), onResult: (value) => choice = value));
    await open(tester);

    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(FilledButton),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(choice, isNotNull);
    expect(choice!.sessionTarget, JadeSlipSessionTarget.specific);
    expect(choice!.channelId, 'ch-1');
  });

  testWidgets('未指派 Agent 时保留完整的三种会话选项', (tester) async {
    await tester.pumpWidget(app(slip(assignee: '', sourceChannelId: '')));
    await open(tester);

    expect(find.byKey(const ValueKey('slip-dispatch-session-summary')),
        findsNothing);
    expect(find.text('当前会话'), findsOneWidget);
    expect(find.text('新开会话'), findsOneWidget);
    expect(find.text('指定会话'), findsOneWidget);
  });

  testWidgets('没有来源会话的已指派玉简默认新开任务会话', (tester) async {
    await tester.pumpWidget(app(slip(sourceChannelId: '')));
    await open(tester);

    expect(find.text(qc(lookupAppLocalizations(const Locale('zh')), 'sessionFresh')), findsOneWidget);
    expect(find.text(qc(lookupAppLocalizations(const Locale('zh')), 'sessionReuse')), findsNothing);
  });

  testWidgets('collapseSessions:false 可强制展开', (tester) async {
    await tester.pumpWidget(app(slip(), collapseSessions: false));
    await open(tester);

    expect(find.text('当前会话'), findsOneWidget);
    expect(find.byKey(const ValueKey('slip-dispatch-session-summary')),
        findsNothing);
  });
}

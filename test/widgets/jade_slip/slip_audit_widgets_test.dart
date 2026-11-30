import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/jade_slip.dart';
import 'package:shepaw/widgets/jade_slip/slip_contract_drawer.dart';
import 'package:shepaw/widgets/jade_slip/slip_handoff_strip.dart';
import 'package:shepaw/widgets/jade_slip/slip_review_card.dart';
import 'package:shepaw/widgets/jade_slip/slip_signature_badge.dart';

Widget _app(Widget child) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

JadeSlip _slip() => const JadeSlip(
      id: 's1',
      title: '契约',
      goal: '目标',
      constraints: '约束',
      doneWhen: '完成',
      contractVersion: 2,
      decisions: [JadeSlipDecision(id: 'd1', text: '决定一')],
      inputs: [JadeSlipInput(name: '需求', uri: 'pouch://x')],
      deliverables: [
        JadeSlipDeliverable(name: '文档', kind: JadeSlipDeliverableKind.doc),
      ],
      handoffs: [
        JadeSlipHandoff(
          id: 'h1',
          fromAgent: 'a1',
          toAgent: 'a2',
          wakeStatus: JadeSlipWakeStatus.pending,
        ),
      ],
      events: [
        JadeSlipEvent(
          id: 'e1',
          kind: 'decision',
          text: '决定一',
          createdAt: 1,
        ),
      ],
      deviceId: 'dev',
      createdAt: 1,
      updatedAt: 1,
    );

SlipReviewCard _card({
  required JadeSlipItem item,
  int contractVersion = 2,
}) =>
    SlipReviewCard(
      item: item,
      contractVersion: contractVersion,
      doneWhen: '完成标准',
      onAccept: () {},
      onReturn: () {},
      onOpenEvidence: (_) {},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('契约抽屉默认折叠，展开后才出现目标编辑器', (tester) async {
    final slip = _slip();
    final goal = TextEditingController(text: slip.goal);
    final constraints = TextEditingController(text: slip.constraints);
    final doneWhen = TextEditingController(text: slip.doneWhen);
    addTearDown(goal.dispose);
    addTearDown(constraints.dispose);
    addTearDown(doneWhen.dispose);

    await tester.pumpWidget(_app(SlipContractDrawer(
      slip: slip,
      goalController: goal,
      constraintsController: constraints,
      doneWhenController: doneWhen,
      onTextChanged: () {},
      onAddDecision: () {},
      onEditConclusion: () {},
      agentNameOf: (id) => id,
    )));

    expect(find.byKey(slipContractDrawerKey), findsOneWidget);
    expect(
      find.text('契约 v2 · 1 条决定 · 1 次交接 · 1 份产物'),
      findsOneWidget,
    );
    expect(find.byKey(slipGoalFieldKey), findsNothing);
    expect(find.byKey(slipAddDecisionKey), findsNothing);

    await tester.ensureVisible(find.byKey(slipContractDrawerKey));
    await tester.tap(find.byKey(slipContractDrawerKey));
    await tester.pump();

    expect(find.byKey(slipGoalFieldKey), findsOneWidget);
    expect(find.byKey(slipConstraintsFieldKey), findsOneWidget);
    expect(find.byKey(slipDoneWhenFieldKey), findsOneWidget);
    expect(find.byKey(slipAddDecisionKey), findsOneWidget);
    expect(find.byKey(slipDrawerConclusionCardKey), findsOneWidget);
    expect(find.text('+ 添加当前结论'), findsOneWidget);
  });

  testWidgets('旧版契约提交会高亮警告', (tester) async {
    const submission = JadeSlipSubmission(
      rev: 1,
      summary: '旧版总结',
      contractVersion: 1,
    );
    const item = JadeSlipItem(
      id: 'i1',
      text: '事项一',
      state: JadeSlipItemState.submitted,
      submission: submission,
      submissions: [submission],
    );
    await tester.pumpWidget(_app(_card(item: item)));

    expect(find.byKey(slipReviewCardKey('i1')), findsOneWidget);
    expect(find.byKey(slipExpiredContractKey('i1')), findsOneWidget);
    expect(find.text('基于旧版契约 v1 提交，当前契约 v2'), findsOneWidget);
  });

  testWidgets('两次提交出现 r1/r2 标签并可切换快照', (tester) async {
    const r1 = JadeSlipSubmission(
      rev: 1,
      summary: '第一版总结',
      contractVersion: 2,
    );
    const r2 = JadeSlipSubmission(
      rev: 2,
      summary: '第二版总结',
      contractVersion: 2,
    );
    const item = JadeSlipItem(
      id: 'i2',
      text: '事项二',
      state: JadeSlipItemState.submitted,
      submission: r2,
      submissions: [r1, r2],
    );
    await tester.pumpWidget(_app(_card(item: item)));

    expect(find.byKey(slipReviewRevTabKey('i2', 1)), findsOneWidget);
    expect(find.byKey(slipReviewRevTabKey('i2', 2)), findsOneWidget);
    expect(find.text('第二版总结'), findsOneWidget);
    expect(find.text('第一版总结'), findsNothing);

    await tester.ensureVisible(find.byKey(slipReviewRevTabKey('i2', 1)));
    await tester.tap(find.byKey(slipReviewRevTabKey('i2', 1)));
    await tester.pump();

    expect(find.text('第一版总结'), findsOneWidget);
    expect(find.text('第二版总结'), findsNothing);
  });

  testWidgets('She 代记签名显示待确认徽标', (tester) async {
    const submission = JadeSlipSubmission(
      rev: 1,
      summary: '代记总结',
      contractVersion: 2,
    );
    const item = JadeSlipItem(
      id: 'i3',
      text: '事项三',
      state: JadeSlipItemState.submitted,
      submission: submission,
      submissions: [submission],
      actedByRole: JadeSlipActedByRole.sheProxy,
      humanConfirmed: false,
    );
    await tester.pumpWidget(_app(_card(item: item)));

    expect(find.byType(SlipSignatureBadge), findsOneWidget);
    expect(find.text('She 代记（待确认）'), findsOneWidget);

    await tester.pumpWidget(_app(const SlipSignatureBadge()));
    expect(find.byKey(slipSignatureBadgeKey), findsOneWidget);
  });

  testWidgets('交接条把 id 解析成名字并显示唤醒状态与 She 代记', (tester) async {
    final handoff = JadeSlipHandoff(
      id: 'h1',
      itemId: 'i4',
      fromAgent: 'a1',
      toAgent: 'a2',
      note: '接手',
      wakeStatus: JadeSlipWakeStatus.pending,
      wakeChannelId: 'ch1',
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    const item = JadeSlipItem(
      id: 'i4',
      text: '事项四',
      actedByRole: JadeSlipActedByRole.sheProxy,
      humanConfirmed: false,
    );
    await tester.pumpWidget(_app(SlipHandoffStrip(
      handoffs: [handoff],
      items: const [item],
      agentNameOf: (id) => switch (id) {
            'a1' => 'Writer',
            'a2' => 'Reviewer',
            _ => id,
          },
      onOpenSession: (channelId, agentId, agentName) {},
    )));

    expect(find.byKey(slipHandoffStripKey), findsOneWidget);
    expect(find.text('1 次交接'), findsOneWidget);
    expect(find.text('Writer → Reviewer'), findsNothing);

    await tester.ensureVisible(find.byKey(slipHandoffStripKey));
    await tester.tap(find.byKey(slipHandoffStripKey));
    await tester.pump();

    expect(find.text('Writer → Reviewer'), findsOneWidget);
    expect(find.textContaining('待唤醒'), findsOneWidget);
    expect(find.text('She 代记（待确认）'), findsOneWidget);
  });
}

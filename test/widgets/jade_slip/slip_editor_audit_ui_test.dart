import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/jade_slip.dart';
import 'package:shepaw/screens/jade_slip_editor_screen.dart';
import 'package:shepaw/services/jade_slip_service.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/slip_scope_documents.dart';
import 'package:shepaw/widgets/jade_slip/slip_contract_drawer.dart';
import 'package:shepaw/widgets/jade_slip/slip_review_card.dart';
import 'package:shepaw/widgets/jade_slip/slip_review_section.dart';

import '../../storage/memory_scope_transport.dart';
import '../../storage/test_harness.dart';

/// 真实编辑页 + 内存袋子：验证首屏收薄与人工签名入口真的写回服务。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const self = 'aaaaaaaaaaaaaaaa';

  setUpAll(() async {
    await StorageTestHarness.init();
  });

  setUp(() async {
    final docs = SlipScopeDocuments(
      store: PouchScopeStore(
        transport: MemoryScopeTransport(),
        pouchId: 'test-pouch',
      ),
      deviceId: self,
    );
    JadeSlipService.instance.debugDocuments = () => docs;
  });

  tearDown(() async {
    JadeSlipService.instance.debugDocuments = null;
  });

  Widget app(Widget home) => MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: home,
      );

  Future<void> settle(WidgetTester tester, [int ms = 300]) async {
    await Future<void>.delayed(Duration(milliseconds: ms));
    await tester.pump();
  }

  Future<void> pumpEditor(WidgetTester tester, JadeSlip slip) async {
    await tester.pumpWidget(app(Scaffold(
      body: JadeSlipEditorScreen(
        slipId: slip.id,
        initialSlip: slip,
        embedded: true,
      ),
    )));
    await settle(tester);
  }

  Future<void> submitPrompt(
    WidgetTester tester,
    String text,
  ) async {
    // 真实 IO 的 runAsync 里不用 pumpAndSettle：它会在 dialog 动画和
    // EditableText 的 focus 重建之间踩到错误的 build scope。
    await settle(tester, 100);
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, text);
    await tester.pump();
    await tester.tap(find.text('保存'));
    await settle(tester, 500);
    await settle(tester);
  }

  testWidgets('首屏契约字段默认折叠，展开后目标编辑器才出现',
      (tester) async {
    await tester.runAsync(() async {
      final slip = await JadeSlipService.instance.create(
        title: '收薄',
        goal: '目标',
        constraints: '约束',
        doneWhen: '完成',
      );
      await pumpEditor(tester, slip);

      expect(find.byKey(slipContractDrawerKey), findsOneWidget);
      expect(
        find.text('契约 v1 · 0 条决定 · 0 次交接 · 0 份产物'),
        findsOneWidget,
      );
      expect(find.byKey(slipGoalFieldKey), findsNothing);

      await tester.ensureVisible(find.byKey(slipContractDrawerKey));
      await tester.tap(find.byKey(slipContractDrawerKey));
      await tester.pump();
      expect(find.byKey(slipGoalFieldKey), findsOneWidget);
    });
  });

  testWidgets('有 submitted 项才显示审核卡，无待审内容时不占审核区',
      (tester) async {
    await tester.runAsync(() async {
      const submission = JadeSlipSubmission(
        rev: 1,
        summary: '已完成',
        contractVersion: 1,
      );
      final submitted = await JadeSlipService.instance.create(
        title: '有审核',
        items: [
          const JadeSlipItem(
            id: 'i1',
            text: '事项一',
            state: JadeSlipItemState.submitted,
            submission: submission,
            submissions: [submission],
          ),
        ],
      );
      await pumpEditor(tester, submitted);
      expect(find.byKey(slipReviewSectionKey), findsOneWidget);
      expect(find.byKey(slipReviewCardKey('i1')), findsOneWidget);

      final plain = await JadeSlipService.instance.create(
        title: '无审核',
        items: const [JadeSlipItem(id: 'i2', text: '事项二')],
      );
      await pumpEditor(tester, plain);
      expect(find.byKey(slipReviewSectionKey), findsNothing);
      expect(find.byKey(slipReviewCardKey('i2')), findsNothing);
    });
  });

  testWidgets('确认验收标准按钮写回 confirmAcceptance', (tester) async {
    await tester.runAsync(() async {
      final slip = await JadeSlipService.instance.create(
        title: '待确认验收',
        items: [
          const JadeSlipItem(
            id: 'i1',
            text: '事项一',
            acceptance: JadeSlipAcceptance(criteria: ['能跑']),
          ),
        ],
      );
      await pumpEditor(tester, slip);

      expect(find.byKey(slipReviewSectionKey), findsOneWidget);
      expect(find.text('确认验收标准'), findsOneWidget);
      await tester.tap(find.text('确认验收标准'));
      await settle(tester, 500);
      await settle(tester);

      final persisted = await JadeSlipService.instance.getById(slip.id);
      expect(persisted?.items.single.acceptance?.isConfirmed, isTrue);
    });
  });

  testWidgets('契约抽屉里的添加决定按钮写回 addDecision', (tester) async {
    await tester.runAsync(() async {
      final slip = await JadeSlipService.instance.create(title: '加决定');
      await pumpEditor(tester, slip);

      await tester.ensureVisible(find.byKey(slipContractDrawerKey));
      await tester.tap(find.byKey(slipContractDrawerKey));
      await tester.pump();
      await tester.ensureVisible(find.byKey(slipAddDecisionKey));
      await tester.tap(find.byKey(slipAddDecisionKey));
      await submitPrompt(tester, '拍板决定');

      final persisted = await JadeSlipService.instance.getById(slip.id);
      expect(persisted?.decisions.map((e) => e.text), ['拍板决定']);
    });
  });

  testWidgets('结论卡片点开可编辑并写回 setConclusion', (tester) async {
    await tester.runAsync(() async {
      final created =
          await JadeSlipService.instance.create(title: '改结论');
      final slip = await JadeSlipService.instance.update(
        created.copyWith(
          currentConclusion: const JadeSlipConclusion(text: '旧结论'),
        ),
      );
      await pumpEditor(tester, slip);

      expect(find.byKey(slipConclusionCardKey), findsOneWidget);
      await tester.tap(find.byKey(slipConclusionCardKey));
      await submitPrompt(tester, '新结论');

      final persisted = await JadeSlipService.instance.getById(slip.id);
      expect(persisted?.currentConclusion?.text, '新结论');
    });
  });

  testWidgets('无审核内容时展开抽屉也能创建当前结论', (tester) async {
    await tester.runAsync(() async {
      final slip = await JadeSlipService.instance.create(title: '新建结论');
      await pumpEditor(tester, slip);
      expect(find.byKey(slipReviewSectionKey), findsNothing);

      await tester.ensureVisible(find.byKey(slipContractDrawerKey));
      await tester.tap(find.byKey(slipContractDrawerKey));
      await tester.pump();
      await tester.ensureVisible(find.byKey(slipDrawerConclusionCardKey));
      await tester.tap(find.byKey(slipDrawerConclusionCardKey));
      await submitPrompt(tester, '首版结论');

      final persisted = await JadeSlipService.instance.getById(slip.id);
      expect(persisted?.currentConclusion?.text, '首版结论');
    });
  });

  testWidgets('单项菜单取消此项写回 cancelItem', (tester) async {
    await tester.runAsync(() async {
      final slip = await JadeSlipService.instance.create(
        title: '取消项',
        items: const [JadeSlipItem(id: 'i1', text: '事项一')],
      );
      await pumpEditor(tester, slip);

      await tester.tap(find.byTooltip('更多'));
      await settle(tester, 300);
      await tester.pump(const Duration(milliseconds: 300));
      final cancelItem = find.text('取消此项（填原因）');
      await tester.ensureVisible(cancelItem);
      await tester.pump();
      await tester.tap(cancelItem);
      await submitPrompt(tester, '不需要了');

      final persisted = await JadeSlipService.instance.getById(slip.id);
      expect(persisted?.items.single.state, JadeSlipItemState.cancelled);
      expect(persisted?.items.single.cancelledReason, '不需要了');
    });
  });
}

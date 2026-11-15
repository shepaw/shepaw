import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/remote_agent.dart';
import 'package:shepaw/screens/instruction_set_screen.dart';
import 'package:shepaw/service_locator.dart';
import 'package:shepaw/services/composer_draft_service.dart';
import 'package:shepaw/services/instruction_set_service.dart';
import 'package:shepaw/services/jade_slip_service.dart';
import 'package:shepaw/services/local_database_service.dart';
import 'package:shepaw/services/she_service.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/slip_scope_documents.dart';

import '../storage/memory_scope_transport.dart';
import '../storage/test_harness.dart';

/// 真实 UI 链路：真实 [InstructionSetScreen] + 真实（ffi）数据库。
/// 宽窗口走主从：空列表里的系统指令 → 右侧新建、选所属 Agent、自动保存 → 删除。
///
/// DB 走真实异步，testWidgets 的 FakeAsync 下无法完成，因此所有涉及 DB
/// 的操作（含测试里的验证读取）都必须包在 runAsync 里，否则 `await` 真实
/// future 会死锁。
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await StorageTestHarness.init();
    setupServiceLocator();
  });

  setUp(() async {
    final db = LocalDatabaseService();
    final handle = await db.database;
    await handle.delete('instruction_sets');
    await handle.delete('agents');
    InstructionSetService.instance.debugResetLegacyMigration();
    // 模拟真实环境：agents 表里已有 She 自身，再加一个可指派的 Agent。
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.createRemoteAgent(RemoteAgent(
      id: SheService.sheId,
      name: '惜宝',
      token: 't',
      endpoint: 'local',
      protocol: ProtocolType.acp,
      connectionType: ConnectionType.http,
      createdAt: now,
      updatedAt: now,
    ));
    await db.createRemoteAgent(RemoteAgent(
      id: 'agent-weekly',
      name: '周报助手',
      token: 't',
      endpoint: 'local',
      protocol: ProtocolType.acp,
      connectionType: ConnectionType.http,
      createdAt: now,
      updatedAt: now,
    ));

    final docs = SlipScopeDocuments(
      store: PouchScopeStore(
        transport: MemoryScopeTransport(),
        pouchId: 'test-pouch',
      ),
      deviceId: 'aaaaaaaaaaaaaaaa',
    );
    JadeSlipService.instance.debugDocuments = () => docs;
  });

  tearDown(() {
    JadeSlipService.instance.debugDocuments = null;
  });

  Future<void> pumpScreen(WidgetTester tester, {String? channelId}) async {
    tester.view.physicalSize = const Size(1200 * 2, 900 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh'),
          home: InstructionSetScreen(
            channelId: channelId,
            agentId: channelId == null ? null : SheService.sheId,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('full journey: system seeded → create → detail → delete',
      (tester) async {
    await pumpScreen(tester);
    expect(find.text('指令集'), findsOneWidget);
    expect(find.text('沉淀指令'), findsOneWidget);

    await tester.tap(find.byTooltip('新建指令'));
    await tester.pump();

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('instruction-owner')));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('周报助手'), findsOneWidget);
      await tester.tap(find.text('周报助手'));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.enterText(
          find.byKey(const ValueKey('instruction-name')), '周报');
      await tester.enterText(
          find.byKey(const ValueKey('instruction-desc')), '每周一自动输出');
      await tester.enterText(
          find.byKey(const ValueKey('instruction-content')), '总结上周进度与本周计划');
      // 新建草稿不自动保存，要点保存按钮。
      await tester.tap(find.byKey(const ValueKey('instruction-save')));
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      await tester.pump(const Duration(milliseconds: 300));
    });
    await tester.pump();

    expect(find.text('周报'), findsWidgets);
    final items =
        (await tester.runAsync(() => InstructionSetService.instance.list())) ??
            const [];
    final mine = items
        .where((e) => e.name != InstructionSetService.systemInstructionName)
        .toList();
    expect(mine.length, 1);
    expect(mine.first.name, '周报');
    expect(mine.first.ownerAgentId, 'agent-weekly');
    expect(mine.first.ownerAgentName, '周报助手');

    expect(find.text('已保存'), findsOneWidget);
    expect(find.textContaining('创建时间'), findsOneWidget);
    expect(find.textContaining('最近更新'), findsOneWidget);
    expect(find.text('执行'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    expect(
      tester.getCenter(find.text('执行')).dx,
      lessThan(tester.getCenter(find.byIcon(Icons.delete_outline)).dx),
    );
    expect(find.textContaining('总结上周进度与本周计划'), findsOneWidget);
    expect(find.byKey(const ValueKey('instruction-owner')), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('instruction-owner')));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('惜宝'),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      await tester.pump(const Duration(milliseconds: 300));
    });
    await tester.pump();
    final reassigned =
        (await tester.runAsync(() => InstructionSetService.instance.list())) ??
            const [];
    final moved = reassigned.where((e) => e.name == '周报').toList();
    expect(moved, hasLength(1));
    expect(moved.single.ownerAgentId, SheService.sheId);
    expect(moved.single.ownerAgentName, '惜宝');

    await tester.runAsync(() async {
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('确定删除'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 300));
    });

    expect(find.text('周报'), findsNothing);
    final after =
        await tester.runAsync(() => InstructionSetService.instance.list()) ??
            const [];
    expect(
      after.where((e) => e.name != InstructionSetService.systemInstructionName),
      isEmpty,
    );
  });

  /// 手机窄屏的新建页必须有保存按钮：填写过程中不能靠自动保存落盘，
  /// 半成品也不该被写成一条指令。
  testWidgets('narrow create page saves only when the save button is tapped',
      (tester) async {
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('zh'),
          home: InstructionSetScreen(
            channelId: 'ch-narrow',
            agentId: SheService.sheId,
            startCreating: true,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('instruction-save')), findsOneWidget);

    await tester.runAsync(() async {
      await tester.enterText(
          find.byKey(const ValueKey('instruction-name')), '窄屏指令');
      await tester.enterText(
          find.byKey(const ValueKey('instruction-content')), '只在点保存后落盘');
      // 停笔足够久也不该自动保存。
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      await tester.pump(const Duration(milliseconds: 300));
    });

    final beforeSave =
        (await tester.runAsync(() => InstructionSetService.instance.list())) ??
            const [];
    expect(beforeSave.where((e) => e.name == '窄屏指令'), isEmpty);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('instruction-save')));
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      await tester.pump(const Duration(milliseconds: 300));
    });

    final afterSave =
        (await tester.runAsync(() => InstructionSetService.instance.list())) ??
            const [];
    expect(afterSave.where((e) => e.name == '窄屏指令'), hasLength(1));
    expect(find.text('已保存'), findsOneWidget);
  });

  /// 普通指令直接把正文填进当前会话，不另建玉简。
  testWidgets(
      'running a saved instruction drafts its content without a jade slip',
      (tester) async {
    await tester.runAsync(() => InstructionSetService.instance.create(
          name: '周报',
          content: '总结上周进度',
          ownerAgentId: SheService.sheId,
          ownerAgentName: '惜宝',
        ));
    await pumpScreen(tester, channelId: 'ch-weekly');
    await tester.tap(find.text('周报'));
    await tester.pump();

    final before =
        await tester.runAsync(() => JadeSlipService.instance.list()) ?? [];

    await tester.runAsync(() async {
      await tester.tap(find.text('填入当前对话'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 200));
    });

    expect(getIt<ComposerDraftService>().getDraft('ch-weekly'), '总结上周进度');
    final after =
        await tester.runAsync(() => JadeSlipService.instance.list()) ?? [];
    expect(after.length, before.length);
  });

  /// 内置「沉淀指令」的执行指向：预填当前会话的正文提到指令集，且不建玉简。
  testWidgets('running 沉淀指令 drafts into 指令集 without a jade slip',
      (tester) async {
    await pumpScreen(tester, channelId: 'ch-run');
    await tester.tap(find.text('沉淀指令'));
    await tester.pump();

    final before =
        await tester.runAsync(() => JadeSlipService.instance.list()) ?? [];

    await tester.runAsync(() async {
      await tester.tap(find.text('填入当前对话'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 200));
    });

    final draft = getIt<ComposerDraftService>().getDraft('ch-run');
    expect(draft, contains('指令集'));
    expect(draft, contains('shepaw instructions save'));
    expect(draft, isNot(contains('玉简「')));

    final after =
        await tester.runAsync(() => JadeSlipService.instance.list()) ?? [];
    expect(after.length, before.length);
    expect(
      after.any((s) => s.title == InstructionSetService.systemInstructionName),
      false,
    );
  });
}

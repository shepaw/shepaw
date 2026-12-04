import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/instruction_set.dart';
import 'package:shepaw/models/remote_agent.dart';
import 'package:shepaw/screens/instruction_set_editor_screen.dart';
import 'package:shepaw/screens/instruction_set_screen.dart';
import 'package:shepaw/screens/jade_slip_agent_picker.dart';
import 'package:shepaw/service_locator.dart';
import 'package:shepaw/services/audio_recording_service.dart';
import 'package:shepaw/services/composer_draft_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shepaw/services/instruction_command_client.dart';
import 'package:shepaw/services/instruction_set_service.dart';
import 'package:shepaw/services/jade_slip_service.dart';
import 'package:shepaw/services/local_database_service.dart';
import 'package:shepaw/services/she_service.dart';
import 'package:shepaw/storage/store_service.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/slip_scope_documents.dart';
import 'package:shepaw/widgets/chat/chat_input_area.dart';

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
    SharedPreferences.setMockInitialValues({});
    InstructionSetService.debugLocaleLanguageCode = 'zh';
    InstructionSetService.debugResetCommandBus();
    InstructionCommandClient.debugReset();
    StoreService.instance.scopeStoreOverride = null;
    StoreService.instance.currentPouchIdOverride = null;
    await getIt<ComposerDraftService>().reloadForActivePouch();
    final db = LocalDatabaseService();
    final handle = await db.database;
    await handle.delete('instruction_sets');
    await handle.delete('agents');
    InstructionSetService.instance.debugResetLegacyMigration();
    await InstructionSetService.instance.debugClearBuiltinTombstone();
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

  tearDown(() async {
    await InstructionSetService.debugWaitForBackground();
    JadeSlipService.instance.debugDocuments = null;
    InstructionSetService.debugResetCommandBus();
    InstructionCommandClient.debugReset();
    InstructionSetService.debugLocaleLanguageCode = null;
    StoreService.instance.scopeStoreOverride = null;
    StoreService.instance.currentPouchIdOverride = null;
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
      // 选人已改成贴着输入框的下拉菜单：菜单 300ms 弹出动画期间是
      // IgnorePointer，必须等动画收稳再点，否则 tap 会落在遮罩上丢掉。
      await tester.pumpAndSettle();
      expect(find.text('周报助手'), findsOneWidget);
      await tester.tap(find.text('周报助手'));
      // 菜单收起动画走完 showMenu 才把选择结果交回来；不等就填表保存，
      // owner 还停在「公共」。
      await tester.pumpAndSettle();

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
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
        of: find.byType(PopupMenuItem<JadeSlipAgentPick>),
        matching: find.text('惜宝'),
      ));
      await tester.pumpAndSettle();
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

  /// 普通指令挂一枚胶囊，不把长正文灌进输入框，也不另建玉简。
  testWidgets(
      'running a saved instruction attaches a pill without a jade slip',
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

    final draftService = getIt<ComposerDraftService>();
    expect(draftService.draftText('ch-weekly'), isEmpty);
    final pill = draftService.attachedInstruction('ch-weekly');
    expect(pill, isNotNull);
    expect(pill!.name, '周报');
    expect(pill.contentSnapshot, '总结上周进度');
    expect(pill.legacy, isFalse);
    final after =
        await tester.runAsync(() => JadeSlipService.instance.list()) ?? [];
    expect(after.length, before.length);
  });

  Map<String, dynamic> hubSummary({
    required String id,
    required String name,
    required String preview,
  }) =>
      <String, dynamic>{
        'id': id,
        'name': name,
        'description': '',
        // Hub list 不返回 content；正文搜索必须靠 body_preview。
        'body_preview': preview,
        'visibility': 'public',
        'visibility_version': 3,
        'owner_agent_id': '',
        'owner_agent_name': '',
        'builtin_id': 'distill_instruction',
        'send_on_select': true,
        'current': 1,
        'created_at': 10,
        'updated_at': 20,
      };

  testWidgets('uncached body gives an editable placeholder, not endless spinner',
      (tester) async {
    InstructionSetService.debugCommandAvailableOverride = () async => true;
    InstructionSetService.debugCommandCallOverride = (command, args) async {
      if (command == 'instructions.list') {
        return <String, dynamic>{
          'ok': true,
          'instructions': [
            hubSummary(id: 'hub-1', name: '周报', preview: ''),
          ],
          'tombstones': <String>[],
        };
      }
      if (command == 'instructions.get') {
        return <String, dynamic>{
          'ok': false,
          'error': <String, dynamic>{
            'code': 'unavailable',
            'message': 'bus down',
            'retryable': true,
          },
        };
      }
      return <String, dynamic>{'ok': true};
    };

    tester.view.physicalSize = const Size(1200 * 2, 900 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh'),
          home: const InstructionSetScreen(initialInstructionId: 'hub-1'),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byKey(const ValueKey('instruction-content')), findsOneWidget);
    expect(find.textContaining('指令正文未缓存'), findsOneWidget);
    expect(find.byTooltip('重试'), findsOneWidget);
  });

  testWidgets('management search matches Hub body_preview when content is empty',
      (tester) async {
    InstructionSetService.debugCommandAvailableOverride = () async => true;
    InstructionSetService.debugCommandCallOverride = (command, args) async {
      if (command == 'instructions.list') {
        return <String, dynamic>{
          'ok': true,
          'instructions': [
            hubSummary(id: 'hub-1', name: '周报', preview: '总结上周进度'),
          ],
          'tombstones': <String>[],
        };
      }
      if (command == 'instructions.get') {
        return <String, dynamic>{
          'ok': true,
          ...hubSummary(id: 'hub-1', name: '周报', preview: '总结上周进度'),
          'content': '总结上周进度',
        };
      }
      return <String, dynamic>{'ok': true};
    };

    await pumpScreen(tester);
    expect(find.text('周报'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '上周进度');
    await tester.pump();
    expect(find.text('周报'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '完全不存在的词');
    await tester.pump();
    expect(find.text('周报'), findsNothing);
    expect(find.textContaining('没有匹配'), findsOneWidget);
  });

  /// 内置「沉淀指令」按 builtin_id 路由：胶囊正文仍是原始快照，
  /// 发送时才包一层指向指令集的提示词，且不建玉简。
  testWidgets('running 沉淀指令 attaches a builtin pill without a jade slip',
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

    final draftService = getIt<ComposerDraftService>();
    expect(draftService.draftText('ch-run'), isEmpty);
    final pill = draftService.attachedInstruction('ch-run');
    expect(pill, isNotNull);
    expect(pill!.isDistill, isTrue);
    expect(pill.sendOnSelect, isTrue);
    final agentContent = InstructionSetService.runPromptForContent(
      pill.contentSnapshot,
      isBuiltin: pill.isDistill,
    );
    expect(agentContent, contains('指令集'));
    expect(agentContent, contains('shepaw instructions save'));
    expect(agentContent, isNot(contains('玉简「')));

    final after =
        await tester.runAsync(() => JadeSlipService.instance.list()) ?? [];
    expect(after.length, before.length);
    expect(
      after.any((s) => s.title == InstructionSetService.systemInstructionName),
      false,
    );
  });

  testWidgets('management page shows read-only status and drain error',
      (tester) async {
    await tester.runAsync(() async {
      final db = LocalDatabaseService();
      await db.upsertInstructionSet(
        InstructionSet(
          id: 'hub-cached',
          name: '周报',
          content: '缓存正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          cached: true,
          hubId: 'hub-cached',
        ).toRow(),
      );
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'pending-role',
          name: '待上送',
          content: '本地正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          pendingSync: true,
        ).toRow(),
      );
    });
    InstructionSetService.debugCommandAvailableOverride = () async => true;
    InstructionSetService.debugCommandCallOverride = (command, args) async {
      if (command == 'instructions.list' ||
          command == 'instructions.save') {
        return <String, dynamic>{
          'ok': false,
          'error': <String, dynamic>{
            'code': 'forbidden',
            'message': 'role gate',
            'retryable': false,
          },
        };
      }
      return <String, dynamic>{'ok': true};
    };
    await pumpScreen(tester);
    await tester.runAsync(() async {
      await InstructionSetService.debugWaitForBackground();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(find.textContaining('只读：当前设备无权管理指令集'), findsWidgets);
    expect(find.textContaining('离线修改尚未上传'), findsWidgets);
  });

  testWidgets('management page labels an uncached body explicitly',
      (tester) async {
    StoreService.instance.scopeStoreOverride = PouchScopeStore(
      transport: MemoryScopeTransport(),
      pouchId: 'empty-instruction-cache',
    );
    StoreService.instance.currentPouchIdOverride = 'empty-instruction-cache';
    InstructionSetService.debugCommandAvailableOverride = () async => false;
    await tester.runAsync(() async {
      await LocalDatabaseService().upsertInstructionSet(
        InstructionSet(
          id: 'hub-empty',
          name: '周报',
          content: '',
          bodyPreview: '仅预览',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          cached: true,
          hubId: 'hub-empty',
        ).toRow(),
      );
    });
    tester.view.physicalSize = const Size(1200 * 2, 900 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('zh'),
          home: InstructionSetScreen(initialInstructionId: 'hub-empty'),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await InstructionSetService.debugWaitForBackground();
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('指令正文未缓存'), findsWidgets);
    expect(find.textContaining('指令加载失败'), findsNothing);
  });

  testWidgets('changed event during hydration does not leave a spinner',
      (tester) async {
    InstructionSetService.debugCommandAvailableOverride = () async => true;
    InstructionSetService.debugCommandCallOverride = (command, args) async {
      if (command == 'instructions.list') {
        return <String, dynamic>{
          'ok': true,
          'instructions': [
            hubSummary(id: 'hub-1', name: '周报', preview: ''),
          ],
          'tombstones': <String>[],
        };
      }
      if (command == 'instructions.get') {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        return <String, dynamic>{
          'ok': false,
          'error': <String, dynamic>{
            'code': 'unavailable',
            'message': 'bus down',
            'retryable': true,
          },
        };
      }
      return <String, dynamic>{'ok': true};
    };
    tester.view.physicalSize = const Size(1200 * 2, 900 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('zh'),
          home: InstructionSetScreen(initialInstructionId: 'hub-1'),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      InstructionSetService.instance.applyRemoteChange(<String, dynamic>{
        'id': 'hub-1',
        'op': 'update',
      });
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await InstructionSetService.debugWaitForBackground();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byKey(const ValueKey('instruction-content')), findsOneWidget);
    expect(find.textContaining('指令正文未缓存'), findsWidgets);
  });

  testWidgets(
      'R4-2 changed while summaries load keeps the newest list and an honest revision',
      (tester) async {
    final service = InstructionSetService.instance;
    Map<String, dynamic> record(String id, String name, String preview) =>
        <String, dynamic>{
          'id': id,
          'name': name,
          'description': '',
          'body_preview': preview,
          'visibility': 'public',
          'visibility_version': 3,
          'owner_agent_id': '',
          'owner_agent_name': '',
          'builtin_id': id == 'hub-builtin'
              ? InstructionSet.builtinDistillInstruction
              : '',
          'send_on_select': false,
          'current': 1,
          'created_at': 10,
          'updated_at': 20,
        };
    final builtin = record('hub-builtin', '内置沉淀', '沉淀');
    Map<String, dynamic> response(List<Map<String, dynamic>> items) =>
        <String, dynamic>{
          'ok': true,
          'instructions': items,
          'tombstones': <String>[],
        };
    // E1 在飞时返 E2 之前的 Hub 名单；E2 到达后所有后续读返回新名单。
    final staleItems = <Map<String, dynamic>>[
      builtin,
      record('hub-old', '旧指令', '旧预览'),
    ];
    final latestItems = <Map<String, dynamic>>[
      builtin,
      record('hub-new', '新增指令', '新预览'),
    ];
    var holdLists = false;
    final gates = <Completer<Map<String, dynamic>>>[];
    InstructionSetService.debugCommandAvailableOverride = () async => true;
    InstructionSetService.debugCommandCallOverride = (command, args) async {
      if (command == 'instructions.list') {
        if (!holdLists) return response(latestItems);
        final gate = Completer<Map<String, dynamic>>();
        gates.add(gate);
        return gate.future;
      }
      return <String, dynamic>{'ok': true};
    };

    final controller = TextEditingController();
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh'),
          home: Scaffold(
            body: ChatInputArea(
              messageController: controller,
              textFieldFocusNode: focus,
              isLoading: false,
              isGroupMode: false,
              agentId: 'agent-r4',
              pendingAttachments: const [],
              groupAgents: const [],
              audioRecordingService: AudioRecordingService(),
              isRecording: false,
              isCancelZone: false,
              onSend: () {},
              onToggleAttachmentPanel: () {},
              showAttachmentPanel: false,
              onPickFile: () {},
              onPickFromStorageBag: () {},
              onRemoveAttachment: (_) {},
              onCreateInstruction: () {},
              slashCommands: const [],
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 350));
      await InstructionSetService.debugWaitForBackground();
    });
    await tester.pump();
    final state = tester.state<ChatInputAreaState>(find.byType(ChatInputArea));
    expect(state.debugInstructionSummaries, isNotNull);

    // 真实时序：E1 的摘要加载挂在 Hub list 上，E2 在 await 期间到达。
    await tester.runAsync(() async {
      holdLists = true;
      service.applyRemoteChange(<String, dynamic>{
        'id': 'hub-old',
        'op': 'delete',
      });
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(gates, isNotEmpty);
      expect(state.debugInstructionSummaries, isNull);
      service.applyRemoteChange(<String, dynamic>{
        'id': 'hub-new',
        'op': 'create',
      });
      await Future<void>.delayed(const Duration(milliseconds: 60));
      // E2 确实被记成 missed wakeup，而不是被 listener 直接丢掉。
      expect(state.debugPendingInstructionRefresh, isTrue);
      // 放行 E1：它拿到的仍是 E2 之前的名单。
      holdLists = false;
      final inFlight = gates.toList();
      gates.clear();
      for (final gate in inFlight) {
        if (!gate.isCompleted) gate.complete(response(staleItems));
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await InstructionSetService.debugWaitForBackground();
    });
    await tester.pump();

    final summaries = state.debugInstructionSummaries;
    expect(summaries, isNotNull);
    expect(summaries!.any((item) => item.name == '新增指令'), isTrue);
    expect(summaries.any((item) => item.name == '旧指令'), isFalse);
    // 只 stamp 开始加载时的 revision：键与 stamp 必须一致，绝不把 E2 之后的
    // revision 打在 E2 之前的名单上。
    expect(state.debugInstructionCacheKey, isNotNull);
    expect(
      state.debugInstructionCacheKey,
      'dm:agent-r4@${state.debugInstructionCacheRevision}',
    );
    expect(state.debugInstructionCacheRevision, isNot(-1));
  });

  testWidgets(
      'chat instruction chip opens instantly even while the Hub list hangs',
      (tester) async {
    // 坏网络：`instructions.list` 迟迟不回包（真实客户端最长 30s 超时）。
    // 点开下拉必须只吃本地 SQLite 快照，不能等任何 Command Bus 调用。
    final listGate = Completer<Map<String, dynamic>>();
    InstructionSetService.debugCommandAvailableOverride = () async => true;
    InstructionSetService.debugCommandCallOverride = (command, args) async {
      if (command == 'instructions.list') return listGate.future;
      return <String, dynamic>{'ok': true};
    };

    final db = LocalDatabaseService();
    await tester.runAsync(() => db.upsertInstructionSet(
          const InstructionSet(
            id: 'hub-local-cached',
            name: '本地缓存指令',
            content: '正文',
            ownerAgentId: '',
            cached: true,
            hubId: 'hub-local-cached',
            createdAt: 1,
            updatedAt: 2,
          ).toRow(),
        ));

    tester.view.physicalSize = const Size(1200 * 2, 900 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final controller = TextEditingController();
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh'),
          home: Scaffold(
            body: ChatInputArea(
              messageController: controller,
              textFieldFocusNode: focus,
              isLoading: false,
              isGroupMode: false,
              agentId: 'agent-weekly',
              pendingAttachments: const [],
              groupAgents: const [],
              audioRecordingService: AudioRecordingService(),
              isRecording: false,
              isCancelZone: false,
              onSend: () {},
              onToggleAttachmentPanel: () {},
              showAttachmentPanel: false,
              onPickFile: () {},
              onPickFromStorageBag: () {},
              onRemoveAttachment: (_) {},
              onCreateInstruction: () {},
              onManageInstructions: () {},
              slashCommands: const [],
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    final state = tester.state<ChatInputAreaState>(find.byType(ChatInputArea));
    // 等本地快照落地（纯 SQLite 读，不涉及上面的挂起请求）。
    await tester.runAsync(() async {
      for (var attempt = 0; attempt < 20; attempt++) {
        await state.debugInstructionPrime;
        if (state.debugLocalInstructionSummaries.isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pump();
    expect(
      state.debugLocalInstructionSummaries.any((i) => i.name == '本地缓存指令'),
      isTrue,
    );
    expect(listGate.isCompleted, isFalse);

    await tester.tap(find.text('指令集'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('新增指令'), findsOneWidget);
    expect(find.text('本地缓存指令'), findsOneWidget);
    // 菜单已经出现，而 Hub 的 list 仍然挂着 —— 证明点按路径零网络等待。
    expect(listGate.isCompleted, isFalse);

    // 收尾：放行后台请求，避免把挂起的 future 留给 tearDown。
    if (!listGate.isCompleted) {
      listGate.complete(<String, dynamic>{
        'ok': true,
        'instructions': <Map<String, dynamic>>[
          hubSummary(
            id: 'hub-local-cached',
            name: '本地缓存指令',
            preview: '正文',
          ),
        ],
        'tombstones': <String>[],
      });
    }
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
  });

  testWidgets('R4-3 legacy editor autosave after reconnect keeps the typed body',
      (tester) async {
    final service = InstructionSetService.instance;
    final db = LocalDatabaseService();
    const legacy = InstructionSet(
      id: 'legacy-widget',
      name: '遗留指令',
      content: '编辑前正文',
      ownerAgentId: '',
      createdAt: 1,
      updatedAt: 2,
    );
    await tester.runAsync(() => db.upsertInstructionSet(legacy.toRow()));

    var online = false;
    final saves = <Map<String, dynamic>>[];
    InstructionSetService.debugCommandAvailableOverride = () async => online;
    InstructionSetService.debugCommandCallOverride = (command, args) async {
      if (command == 'instructions.list') {
        return <String, dynamic>{
          'ok': true,
          'instructions': <Map<String, dynamic>>[
            hubSummary(id: 'hub-builtin', name: '内置沉淀', preview: '沉淀'),
          ],
          'tombstones': <String>[],
        };
      }
      if (command == 'instructions.save') {
        saves.add(Map<String, dynamic>.from(args));
        return <String, dynamic>{'ok': true, 'id': 'hub-legacy-widget'};
      }
      if (command == 'instructions.get') {
        if (args['id'] == 'hub-legacy-widget') {
          return <String, dynamic>{
            'ok': true,
            ...hubSummary(
              id: 'hub-legacy-widget',
              name: '遗留指令',
              preview: '用户新正文',
            ),
            'content': '用户新正文',
          };
        }
        return <String, dynamic>{
          'ok': false,
          'error': <String, dynamic>{
            'code': 'not_found',
            'message': '没有这条指令',
            'retryable': false,
          },
        };
      }
      return <String, dynamic>{'ok': true};
    };

    await tester.runAsync(() async {
      await service.currentRevision();
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('zh'),
          home: Scaffold(
            body: InstructionSetEditorScreen(
              item: legacy,
              embedded: true,
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(find.byKey(const ValueKey('instruction-content')), findsOneWidget);

    // 离线改字；停笔 debounce 还没触发时主机恢复在线。交互与计时都放在
    // runAsync 里，保证 Timer / DB future 走真实异步（与既有编辑器用例一致）。
    await tester.runAsync(() async {
      await tester.enterText(
        find.byKey(const ValueKey('instruction-content')),
        '用户新正文',
      );
      await tester.pump();
      online = true;
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      await InstructionSetService.debugWaitForBackground();
    });
    await tester.pump();

    expect(saves, hasLength(1));
    expect(saves.single['content'], '用户新正文');
    expect(saves.single['name'], '遗留指令');
    expect(saves.single['create_only'], isTrue);
    expect(find.textContaining('保存失败'), findsNothing);
    expect(
      await tester.runAsync(() => db.queryInstructionSetById('legacy-widget')),
      isNull,
    );
  });
}

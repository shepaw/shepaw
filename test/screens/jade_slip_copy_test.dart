import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/jade_slip.dart';
import 'package:shepaw/screens/jade_slip_editor_screen.dart';
import 'package:shepaw/services/jade_slip_service.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/slip_scope_documents.dart';

import '../storage/memory_scope_transport.dart';
import '../storage/test_harness.dart';

/// 编辑页「复制玉简信息」的真实 UI 回归：菜单在桌面嵌入式编辑页里也看得见，
/// 两个菜单项写进剪贴板的内容分别是全文快照和原始 JSON。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const self = 'aaaaaaaaaaaaaaaa';
  const copyMenuKey = ValueKey('jade-slip-copy-menu');

  late List<MethodCall> platformCalls;

  setUpAll(() async {
    await StorageTestHarness.init();
  });

  setUp(() async {
    platformCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      platformCalls.add(call);
      return null;
    });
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
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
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

  String? copiedText() {
    for (final call in platformCalls.reversed) {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments;
        if (args is Map) return args['text'] as String?;
      }
    }
    return null;
  }

  Future<String> openEditor(WidgetTester tester) async {
    final slip = await JadeSlipService.instance.create(title: '待排查的玉简');
    await tester.pumpWidget(app(Scaffold(
      body: JadeSlipEditorScreen(slipId: slip.id, embedded: true),
    )));
    await settle(tester);
    return slip.id;
  }

  Future<void> pick(WidgetTester tester, String label) async {
    await tester.tap(find.byKey(copyMenuKey));
    // 菜单是带动画的 overlay route，不等动画走完点不到菜单项。
    await tester.pumpAndSettle();
    expect(find.text(label), findsOneWidget);
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    await settle(tester, 500);
    await settle(tester);
  }

  testWidgets('复制完整信息：身份、报错线索、执行提示和原始 JSON 都进剪贴板',
      (tester) async {
    await tester.runAsync(() async {
      final slipId = await openEditor(tester);
      expect(find.byKey(copyMenuKey), findsOneWidget,
          reason: '嵌入式编辑页没有 AppBar，复制入口必须画在 body 里');

      await pick(tester, '复制完整信息（排查 / 执行）');

      final copied = copiedText();
      expect(copied, isNotNull);
      expect(copied, contains('标题：待排查的玉简'));
      expect(copied, contains('玉简 ID：$slipId'));
      expect(copied, contains('--- 运行与报错线索 ---'));
      expect(copied, contains('请 shepaw slip get --id $slipId 现读'));
      expect(copied, contains('--- 原始记录（JSON） ---'));
      expect(copied, contains('"kind": "jade_slip"'));
      expect(find.text('玉简信息已复制到剪贴板'), findsOneWidget);
    });
  });

  testWidgets('复制 JSON：只写落盘格式，不带给人看的段落', (tester) async {
    await tester.runAsync(() async {
      await openEditor(tester);
      await pick(tester, '复制 JSON（当前屏幕）');

      final copied = copiedText();
      expect(copied, isNotNull);
      expect(copied!.trimLeft(), startsWith('{\n  "kind": "jade_slip"'));
      expect(copied, isNot(contains('--- 交给 Agent 执行 ---')));
      expect(find.text('玉简信息已复制到剪贴板'), findsOneWidget);
    });
  });

  testWidgets('输入框里还没落盘的内容也进剪贴板，并标注未落盘', (tester) async {
    await tester.runAsync(() async {
      await openEditor(tester);
      // 不等 500ms 防抖，模拟「刚把报错敲进标题就点复制」。
      final titleField = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == '待排查的玉简',
      );
      expect(titleField, findsOneWidget);
      await tester.enterText(titleField, '待排查的玉简：ETIMEDOUT');
      await tester.pump();

      await pick(tester, '复制完整信息（排查 / 执行）');

      final copied = copiedText();
      expect(copied, contains('标题：待排查的玉简：ETIMEDOUT'));
      expect(copied, contains('尚未落盘'));
      expect(copied, contains('"title": "待排查的玉简：ETIMEDOUT"'));
    });
  });

  testWidgets('窄屏且「全部验收」也在时，多出的复制入口不挤出操作行',
      (tester) async {
    await tester.runAsync(() async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final slip = await JadeSlipService.instance.create(
        title: '窄屏玉简',
        items: const [
          JadeSlipItem(
            id: 'i1',
            text: '已提交的一项',
            state: JadeSlipItemState.submitted,
          ),
        ],
      );
      await tester.pumpWidget(app(Scaffold(
        body: JadeSlipEditorScreen(slipId: slip.id, embedded: true),
      )));
      await settle(tester);

      expect(find.text('验收 1'), findsOneWidget,
          reason: '这一行要同时挤下执行、验收、复制、删除');
      expect(find.byKey(copyMenuKey), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/widgets/chat/message_context_menu.dart';
import 'package:shepaw/widgets/jade_slip_quick_create/jade_slip_quick_create_seed.dart';
import 'package:shepaw/widgets/jade_slip_quick_create/quick_create_strings.dart';

/// 长按菜单的「转为玉简」：把选区文字 / 附件 URI / 来源会话交给快速发起。
/// 以及菜单分层：一级只放高频，诊断与单条存指令收进「更多」二级面板。
void main() {
  final zh = lookupAppLocalizations(const Locale('zh'));
  final menuFinder = find.byKey(messageContextMenuPanelKey);

  Widget app(WidgetTester tester, {
    required JadeSlipConvertRequest onConvert,
    TextScaler? textScaler,
    SelectedContent? selected,
    SelectedContent? Function()? getSelected,
    VoidCallback? onDismiss,
    void Function(Rect panelRect)? onPanelBoundsChanged,
    String? channelId,
    bool isGroupMode = false,
    VoidCallback? onViewTrace,
    void Function(String content)? onDistillInstruction,
    Rect anchorRect = const Rect.fromLTWH(100, 200, 100, 40),
    Offset? anchorTapPosition,
  }) {
    final message = Message(
      id: 'm1',
      from: MessageFrom(id: 'u1', type: 'user', name: '我'),
      channelId: 'msg-channel',
      type: MessageType.text,
      content: '整条消息内容',
      timestampMs: 1,
      metadata: <String, dynamic>{
        'attachments': <Map<String, dynamic>>[
          <String, dynamic>{'pouch_uri': 'pouch://p/a.png'},
        ],
        'pouch_uri_scoped': 'pouch://p/b.pdf',
      },
    );
    final materialApp = MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: Scaffold(
        body: Builder(builder: (context) {
          return Center(
            child: FilledButton(
              onPressed: () {
                showMessageContextMenu(
                  context,
                  message: message,
                  anchorRect: anchorRect,
                  anchorTapPosition: anchorTapPosition,
                  isGroupMode: isGroupMode,
                  channelId: channelId,
                  onReply: (_) {},
                  onViewTrace: onViewTrace,
                  onDistillInstruction: onDistillInstruction,
                  onDismiss: onDismiss,
                  onPanelBoundsChanged: onPanelBoundsChanged,
                  getSelectedContent: getSelected ?? (() => selected),
                  onConvertToJadeSlip: onConvert,
                );
              },
              child: const Text('打开菜单'),
            ),
          );
        }),
      ),
    );
    if (textScaler == null) return materialApp;
    // 覆在 MaterialApp 外面，rootOverlay 的浮层也读到这个 textScaler。
    return Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: materialApp,
      ),
    );
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.text('打开菜单'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  test('单条「存为指令」与会话级「将当前讨论沉淀为指令」中英文都不同名', () {
    final en = lookupAppLocalizations(const Locale('en'));
    expect(zh.chat_saveAsInstruction, isNot(zh.chat_distillDiscussion));
    expect(en.chat_saveAsInstruction, isNot(en.chat_distillDiscussion),
        reason: '英文若都叫 "Save as instruction"，单条/会话两种语义又会混淆');
    expect(zh.chat_distillDiscussion, startsWith('将当前讨论'));
    expect(zh.quickCreateConvertDiscussion, startsWith('将当前讨论'),
        reason: '顶栏两项句式要对称');
  });

  testWidgets('菜单显示「转为玉简」并优先带选区文字、附件和 channelId',
      (tester) async {
    JadeSlipQuickCreateSeed? captured;
    await tester.pumpWidget(app(
      tester,
      channelId: 'ch-from-menu',
      selected: const SelectedContent(plainText: '选中片段'),
      onConvert: (seed) => captured = seed,
    ));
    await openMenu(tester);

    expect(find.text(qc(zh, 'convertToSlip')), findsOneWidget);
    await tester.tap(find.text(qc(zh, 'convertToSlip')));
    await tester.pump();

    expect(captured, isNotNull);
    expect(captured!.rawText, '选中片段');
    expect(captured!.sourceChannelId, 'ch-from-menu');
    expect(captured!.attachmentUris,
        containsAll(<String>['pouch://p/a.png', 'pouch://p/b.pdf']));
  });

  testWidgets('未选文字时回退整条消息，channelId 用消息自带的',
      (tester) async {
    JadeSlipQuickCreateSeed? captured;
    await tester.pumpWidget(app(
      tester,
      selected: null,
      onConvert: (seed) => captured = seed,
    ));
    await openMenu(tester);
    await tester.tap(find.text(qc(zh, 'convertToSlip')));
    await tester.pump();

    expect(captured?.rawText, '整条消息内容');
    expect(captured?.sourceChannelId, 'msg-channel');
  });

  testWidgets('一级横排只有高频 4 项，不直接平铺诊断项',
      (tester) async {
    await tester.pumpWidget(app(
      tester,
      isGroupMode: true,
      onViewTrace: () {},
      onDistillInstruction: (_) {},
      onConvert: (_) {},
    ));
    await openMenu(tester);

    expect(find.text(zh.common_copy), findsOneWidget);
    expect(find.text(zh.common_reply), findsOneWidget);
    expect(find.text(qc(zh, 'convertToSlip')), findsOneWidget);
    expect(find.text(zh.common_more), findsOneWidget);

    for (final label in <String>[
      zh.chat_viewTrace,
      zh.chat_copyDiagnostics,
      zh.settings_diagBundle,
      zh.chat_saveAsInstruction,
    ]) {
      expect(find.text(label), findsNothing,
          reason: '「$label」应收进「更多」二级面板');
    }

    // 单行横排：整块浮层 = 42 的横条 + 8 的箭头，而不是 7×44 的长竖条。
    expect(tester.getSize(menuFinder).height, lessThan(60));
  });

  testWidgets('「更多」原地切到二级面板，返回可退回一级', (tester) async {
    await tester.pumpWidget(app(
      tester,
      onViewTrace: () {},
      onDistillInstruction: (_) {},
      onConvert: (_) {},
    ));
    await openMenu(tester);
    // 记录浮层 Element：若「更多」被实现成关闭再拉起新浮层/Sheet，
    // 这里会变成另一个 Element，断言立刻失败。
    final panelBefore = tester.element(menuFinder);

    await tester.tap(find.text(zh.common_more));
    await tester.pump();

    expect(tester.element(menuFinder), same(panelBefore),
        reason: '必须在同一个浮层里原地切换，不能销毁重建');
    expect(find.text(zh.common_back), findsOneWidget);
    expect(find.text(zh.chat_saveAsInstruction), findsOneWidget);
    expect(find.text(zh.chat_viewTrace), findsOneWidget);
    expect(find.text(zh.chat_copyDiagnostics), findsOneWidget);
    expect(find.text(zh.settings_diagBundle), findsOneWidget);
    expect(find.text(zh.common_copy), findsNothing,
        reason: '切换后一级横排应被替换，而不是叠在下面');
    expect(menuFinder, findsOneWidget, reason: '还是同一个浮层，选区不会被清掉');

    await tester.tap(find.text(zh.common_back));
    await tester.pump();
    expect(find.text(zh.common_copy), findsOneWidget);
    expect(find.text(zh.common_more), findsOneWidget);
    expect(find.text(zh.chat_viewTrace), findsNothing);
  });

  testWidgets('已有局部选区时，更多 → 存为指令仍拿到选区片段', (tester) async {
    String? captured;
    // 选区用可变 holder 模拟真实 SelectionArea：一旦浮层被销毁、
    // onDismiss 触发，_onMenuDismissed 会清掉选区。若「更多」走了
    // 关闭再重建的路径，下面就会拿到整条消息而不是「选中片段」。
    SelectedContent? current = const SelectedContent(plainText: '选中片段');
    await tester.pumpWidget(app(
      tester,
      getSelected: () => current,
      onDismiss: () => current = null,
      onDistillInstruction: (text) => captured = text,
      onConvert: (_) {},
    ));
    await openMenu(tester);
    await tester.tap(find.text(zh.common_more));
    await tester.pump();
    await tester.tap(find.text(zh.chat_saveAsInstruction));
    await tester.pump();

    expect(captured, '选中片段');
    expect(menuFinder, findsNothing);
  });

  testWidgets('二级面板的「查看 Trace」仍带单条消息回调', (tester) async {
    var traceTaps = 0;
    await tester.pumpWidget(app(
      tester,
      onViewTrace: () => traceTaps++,
      onConvert: (_) {},
    ));
    await openMenu(tester);
    await tester.tap(find.text(zh.common_more));
    await tester.pump();
    await tester.tap(find.text(zh.chat_viewTrace));
    await tester.pump();

    expect(traceTaps, 1);
    expect(menuFinder, findsNothing);
  });

  testWidgets('切到二级面板后 onPanelBoundsChanged 重报更高的矩形', (tester) async {
    final bounds = <Rect>[];
    await tester.pumpWidget(app(
      tester,
      onViewTrace: () {},
      onDistillInstruction: (_) {},
      onPanelBoundsChanged: bounds.add,
      onConvert: (_) {},
    ));
    await openMenu(tester);
    expect(bounds, isNotEmpty, reason: '浮层挂载后必须回报边界');
    final primary = bounds.last;

    await tester.tap(find.text(zh.common_more));
    await tester.pump();

    expect(bounds.last.height, greaterThan(primary.height + 100),
        reason: '二级面板更高，边界必须重报；否则下半部分会被判成「菜单外点击」');
    expect(bounds.last, equals(tester.getRect(menuFinder)));
  });

  testWidgets('二级面板上方放不下时翻到下方，不覆盖锚点', (tester) async {
    // 600px 视口、锚点 200..300、二级面板高 223px：上方只有 186px，
    // 下方放得下。若把 spaceBelow 再和 panelHeight 比一次（重复扣减），
    // 就会错误地保持 showAbove 并被 clamp 到 top=4，盖住锚点。
    await tester.pumpWidget(app(
      tester,
      anchorRect: const Rect.fromLTWH(100, 200, 100, 100),
      onViewTrace: () {},
      onDistillInstruction: (_) {},
      onConvert: (_) {},
    ));
    await openMenu(tester);
    await tester.tap(find.text(zh.common_more));
    await tester.pump();

    final rect = tester.getRect(menuFinder);
    expect(rect.top, greaterThanOrEqualTo(300),
        reason: '应翻到锚点下方 (310)，而不是被 clamp 到屏幕最顶 (4)');
    expect(rect.bottom, lessThanOrEqualTo(600));
  });

  testWidgets('超大气泡传触点时浮层就近锚定，而不是贴到屏幕最顶',
      (tester) async {
    await tester.pumpWidget(app(
      tester,
      anchorRect: const Rect.fromLTWH(0, -200, 400, 1200),
      anchorTapPosition: const Offset(200, 300),
      onConvert: (_) {},
    ));
    await openMenu(tester);

    final rect = tester.getRect(menuFinder);
    expect(rect.top, greaterThan(150),
        reason: '有触点时不应被 clamp 到屏幕最顶（4px）');
    expect(rect.top, lessThan(300), reason: '菜单应落在触点 (200,300) 附近');
  });

  group('系统大字号', () {
    /// 一级横排 4 项 + 二级 4 项，覆盖横条 / 竖排 / 返回栏三种高度。
    Widget scaledMenu(WidgetTester tester) => app(
          tester,
          textScaler: const TextScaler.linear(2.0),
          isGroupMode: true,
          onViewTrace: () {},
          onDistillInstruction: (_) {},
          onConvert: (_) {},
        );

    testWidgets('横排菜单按文案行高增高，按钮不再垂直溢出', (tester) async {
      await tester.pumpWidget(scaledMenu(tester));
      await openMenu(tester);

      // 默认字号是 42 横条 + 8 箭头 = 50；大字号下横条必须跟着长高。
      expect(tester.getSize(menuFinder).height, greaterThan(50));
      expect(tester.takeException(), isNull,
          reason: '旧的 42 固定高度 + vertical: 11 会 RenderFlex 垂直溢出');
      final panel = tester.getRect(menuFinder);
      for (final label in <String>[
        zh.common_copy,
        zh.common_reply,
        qc(zh, 'convertToSlip'),
        zh.common_more,
      ]) {
        final rect = tester.getRect(find.text(label));
        expect(rect.top, greaterThanOrEqualTo(panel.top));
        expect(rect.bottom, lessThanOrEqualTo(panel.bottom));
      }

      await tester.tap(find.text(qc(zh, 'convertToSlip')));
      await tester.pump();
      expect(menuFinder, findsNothing, reason: '放大后按钮仍要能点');
    });

    testWidgets('二级面板项高 / 返回栏与 barHeight 一致', (tester) async {
      await tester.pumpWidget(scaledMenu(tester));
      await openMenu(tester);
      final primaryHeight = tester.getSize(menuFinder).height;
      await tester.tap(find.text(zh.common_more));
      await tester.pump();

      expect(
          tester.getSize(menuFinder).height, greaterThan(primaryHeight + 100));
      expect(tester.takeException(), isNull);
      final panel = tester.getRect(menuFinder);
      for (final label in <String>[
        zh.common_back,
        zh.chat_saveAsInstruction,
        zh.chat_viewTrace,
        zh.chat_copyDiagnostics,
        zh.settings_diagBundle,
      ]) {
        final rect = tester.getRect(find.text(label));
        expect(rect.top, greaterThanOrEqualTo(panel.top), reason: '$label 溢出');
        expect(rect.bottom, lessThanOrEqualTo(panel.bottom),
            reason: '$label 溢出');
      }
    });

    testWidgets('窄屏大字号降级竖排时也不溢出', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(scaledMenu(tester));
      await openMenu(tester);

      // 横排宽度超过 390-24 时降级为 4×itemHeight 的竖排。
      expect(tester.getSize(menuFinder).height, greaterThan(150));
      expect(tester.takeException(), isNull);
      final panel = tester.getRect(menuFinder);
      for (final label in <String>[
        zh.common_copy,
        zh.common_more,
      ]) {
        final rect = tester.getRect(find.text(label));
        expect(rect.top, greaterThanOrEqualTo(panel.top));
        expect(rect.bottom, lessThanOrEqualTo(panel.bottom));
      }
    });
  });

  testWidgets('超大气泡无触点时沿用整块锚点（仍安全 clamp 在屏幕内）',
      (tester) async {
    await tester.pumpWidget(app(
      tester,
      anchorRect: const Rect.fromLTWH(0, -200, 400, 1200),
      onConvert: (_) {},
    ));
    await openMenu(tester);

    final rect = tester.getRect(menuFinder);
    expect(rect.top, lessThan(10),
        reason: '没有触点时必须沿用整块锚点，被 clamp 到安全区最顶（4px）；'
            '若也按触点锚定会落在 224 附近，此断言会失败');
    expect(rect.bottom, lessThanOrEqualTo(600));
  });
}

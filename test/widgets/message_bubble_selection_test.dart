import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/widgets/chat/message_context_menu.dart';
import 'package:shepaw/widgets/chat/message_long_press_handler.dart';
import 'package:shepaw/widgets/message_bubble.dart';

/// 气泡文本选择与抽屉手势共存的回归锚点：
/// 空闲气泡不包 SelectionArea（其横向拖拽识别器会抢走抽屉打开手势），
/// 长按选中后才挂载 SelectionArea。
///
/// 同时覆盖长按菜单的取消路径（气泡内轻点 / 气泡外按下 / Esc / 系统返回）、
/// 「拖动选区手柄不取消」的保护，以及「滚动只收浮层、保留选区」——长气泡
/// 要靠滚动把远端手柄带进视口才能选中跨屏片段。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final menuFinder = find.byKey(messageContextMenuPanelKey);

  /// builder 传下来的 onSelectionChanged，用来模拟「用户把选区收窄」。
  ValueChanged<SelectedContent?>? reportSelection;

  /// 所有 SelectionArea 上报（含 null = 清空选区）。
  final selectionReports = <SelectedContent?>[];
  FocusNode? capturedFocusNode;

  /// 直接喂给 handler 的 _selectedContent，模拟用户已拖手柄收窄选区。
  /// 真实的 SelectionArea 选区不走这里，滚动时会自行重新上报。
  void simulateSelection(String text) {
    final content = SelectedContent(plainText: text);
    reportSelection!(content);
  }

  Message textMessage(String id, String content) {
    return Message(
      id: id,
      content: content,
      timestampMs: 0,
      from: MessageFrom(id: 'a-1', type: 'agent', name: 'Agent'),
      type: MessageType.text,
    );
  }

  Widget handler(Message message,
      {void Function(String)? onDistillInstruction,
      bool hasSelectableText = true}) {
    return MessageLongPressHandler(
      message: message,
      isGroupMode: false,
      hasSelectableText: hasSelectableText,
      onReply: (_) {},
      onDistillInstruction: onDistillInstruction,
      builder: ({
        required textSelectionEnabled,
        required menuActive,
        required selectionAreaKey,
        required selectionFocusNode,
        required onSelectionChanged,
      }) {
        reportSelection = onSelectionChanged;
        capturedFocusNode = selectionFocusNode;
        return MessageBubble(
          message: message,
          isMyMessage: false,
          textSelectionEnabled: textSelectionEnabled,
          selectionAreaKey: selectionAreaKey,
          selectionFocusNode: selectionFocusNode,
          onSelectionChanged: (content) {
            selectionReports.add(content);
            onSelectionChanged(content);
          },
        );
      },
    );
  }

  Future<void> pumpApp(WidgetTester tester, Widget body) async {
    reportSelection = null;
    selectionReports.clear();
    capturedFocusNode = null;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: Scaffold(body: body),
      ),
    );
    await tester.pumpAndSettle();
  }

  // Align 让 SizedBox 拿到松散约束，气泡矩形可预测（400x160）。
  Future<void> pumpBubble(WidgetTester tester, Message message) => pumpApp(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 160,
            child: handler(message),
          ),
        ),
      );

  Future<void> pumpScrollableBubble(
    WidgetTester tester,
    ScrollController controller,
    Message message, {
    void Function(String)? onDistillInstruction,
    bool hasSelectableText = true,
  }) =>
      pumpApp(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 400,
            child: ListView(
              controller: controller,
              children: [
                SizedBox(
                  height: 160,
                  width: 400,
                  child: handler(
                    message,
                    onDistillInstruction: onDistillInstruction,
                    hasSelectableText: hasSelectableText,
                  ),
                ),
                const SizedBox(height: 800),
              ],
            ),
          ),
        ),
      );

  /// 长按打开菜单。触发长按的那根手指抬起不应误关（用 pointer id 隔离）。
  Future<void> openMenu(WidgetTester tester) async {
    final text = find.textContaining('hello', findRichText: true);
    expect(text, findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(text));
    await tester.pump(const Duration(milliseconds: 450));
    // SelectionArea 挂载后，内层 SelectableRegion 的长按识别器会同场竞技，
    // 第二次长按可能晚一帧才 accept；多推一点时间再留足 postFrame 帧。
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    // _onLongPress 用 addPostFrameCallback 串了 1+2 帧再 selectAll，
    // 后续用例要模拟「用户已收窄选区」必须先等这几帧走完。
    for (var i = 0; i < 8; i++) {
      await tester.pump();
    }
    expect(menuFinder, findsOneWidget, reason: '触发长按的手指抬起瞬间不应误关菜单');
  }

  /// 长按后滚动收浮层，进入「选区态」（菜单没了、选区还在）。
  Future<void> scrollIntoSelectionOnly(
    WidgetTester tester,
    ScrollController controller,
  ) async {
    await pumpScrollableBubble(
      tester,
      controller,
      textMessage('m-sel', 'hello selection only bubble'),
    );
    await openMenu(tester);
    controller.jumpTo(30);
    await tester.pump();
    expect(menuFinder, findsNothing);
    expect(find.byType(SelectionArea), findsOneWidget);
  }

  /// 气泡内、且不在浮层上的一个点。
  Offset bubbleTapPoint(WidgetTester tester) {
    final panel = tester.getRect(menuFinder).inflate(12);
    final text = tester.getRect(
      find.textContaining('hello', findRichText: true),
    );
    for (final candidate in <Offset>[
      text.center,
      const Offset(200, 100),
      const Offset(200, 140),
    ]) {
      if (!panel.contains(candidate)) return candidate;
    }
    throw StateError('找不到不与浮层重叠的气泡内触点');
  }

  testWidgets(
      'idle bubble has no SelectionArea so the drawer gesture is not stolen',
      (tester) async {
    await pumpBubble(tester, textMessage('m1', 'hello bubble text'));
    expect(find.byType(SelectionArea), findsNothing,
        reason: '空闲气泡不包 SelectionArea，选区的横向拖拽识别器不会抢走抽屉手势');
  });

  testWidgets('long-press still enables SelectionArea (selection works)',
      (tester) async {
    await pumpBubble(tester, textMessage('m2', 'hello selectable bubble'));
    expect(find.byType(SelectionArea), findsNothing,
        reason: '长按前为空闲态，无 SelectionArea');

    final text = find.textContaining('hello', findRichText: true);
    final gesture = await tester.startGesture(tester.getCenter(text));
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.byType(SelectionArea), findsOneWidget,
        reason: '长按选中后应挂载 SelectionArea（选区内拖拽/手柄优先，抽屉让位）');
  });

  testWidgets(
      'the finger that triggered the long press does not dismiss the menu',
      (tester) async {
    await pumpBubble(tester, textMessage('m3', 'hello long pressed bubble'));
    await openMenu(tester);
    // openMenu 内部已经断言；这里再确认选区仍挂着（没有走 _onMenuDismissed）。
    expect(find.byType(SelectionArea), findsOneWidget);
  });

  testWidgets(
      'a new touch reusing the trigger pointer id still dismisses the menu',
      (tester) async {
    await pumpBubble(tester, textMessage('m10', 'hello reused pointer bubble'));
    // 长按用 7 号指针；Android 会把这个 id 复用到下一次触摸。抬起不能
    // 误关，但紧接着同 id 的新触摸必须能正常取消菜单。
    const reusedPointer = 7;
    final text = find.textContaining('hello', findRichText: true);
    final gesture = await tester.startGesture(
      tester.getCenter(text),
      pointer: reusedPointer,
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    expect(menuFinder, findsOneWidget, reason: '触发手指抬起不应误关菜单');

    final tap = await tester.startGesture(
      bubbleTapPoint(tester),
      pointer: reusedPointer,
    );
    await tap.up();
    await tester.pump();

    expect(menuFinder, findsNothing);
    expect(find.byType(SelectionArea), findsNothing);
  });

  testWidgets('a tap inside the bubble dismisses menu and selection',
      (tester) async {
    await pumpBubble(tester, textMessage('m4', 'hello tappable bubble'));
    await openMenu(tester);
    expect(find.byType(SelectionArea), findsOneWidget);

    await tester.tapAt(bubbleTapPoint(tester));
    await tester.pump();

    expect(menuFinder, findsNothing, reason: '无论气泡多大，气泡内轻点都能立刻收起菜单');
    expect(find.byType(SelectionArea), findsNothing,
        reason: '收起菜单要同时取消高亮 / 卸载选区');
  });

  testWidgets('dragging inside the bubble keeps the menu (selection handles)',
      (tester) async {
    await pumpBubble(tester, textMessage('m5', 'hello draggable bubble'));
    await openMenu(tester);

    final gesture = await tester.startGesture(bubbleTapPoint(tester));
    await gesture.moveBy(const Offset(0, 30)); // 明显拖拽
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(menuFinder, findsOneWidget, reason: '拖动选区手柄 / 滑动超过阈值不应关闭菜单');
    expect(find.byType(SelectionArea), findsOneWidget);
  });

  testWidgets('a 10px selection-handle micro-adjust keeps menu and selection',
      (tester) async {
    await pumpBubble(tester, textMessage('m5b', 'hello micro drag bubble'));
    await openMenu(tester);

    final gesture = await tester.startGesture(bubbleTapPoint(tester));
    await gesture.moveBy(const Offset(0, 10)); // < kTouchSlop(18)，手柄微调
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(menuFinder, findsOneWidget, reason: '小于 18px 的手柄微调不能被当成轻点，否则选区会被清掉');
    expect(find.byType(SelectionArea), findsOneWidget);
  });

  testWidgets('a second finger tapping does not kill a drag in progress',
      (tester) async {
    await pumpBubble(tester, textMessage('m5c', 'hello multi touch bubble'));
    await openMenu(tester);

    final dragging = await tester.startGesture(
      bubbleTapPoint(tester),
      pointer: 11,
    );
    await dragging.moveBy(const Offset(0, 30));
    await tester.pump();

    final second = await tester.startGesture(
      bubbleTapPoint(tester),
      pointer: 12,
    );
    await second.up();
    await tester.pump();

    expect(menuFinder, findsOneWidget, reason: '第一根手指还在拖选区手柄时，第二根手指抬起不该收起菜单');
    await dragging.up();
    await tester.pump();
  });

  testWidgets('a pointer down outside bubble and panel dismisses immediately',
      (tester) async {
    await pumpBubble(tester, textMessage('m6', 'hello outside tap bubble'));
    await openMenu(tester);

    await tester.tapAt(const Offset(700, 500));
    await tester.pump();

    expect(menuFinder, findsNothing);
    expect(find.byType(SelectionArea), findsNothing);
  });

  testWidgets('dragging the bottom selection handle below the bubble keeps menu',
      (tester) async {
    await pumpBubble(tester, textMessage('m6b', 'hello bottom handle bubble'));
    await openMenu(tester);

    // 气泡是 400x160；底边外 36px 是水滴手柄的常见点击中心，且落在浮层
    // 水平范围之外，不会被误判成「点在菜单上」。
    const handle = Offset(40, 196);
    expect(tester.getRect(menuFinder).inflate(12).contains(handle), isFalse);
    final gesture = await tester.startGesture(handle);
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(menuFinder, findsOneWidget,
        reason: '底部手柄落点仍在免关区内，按下首帧不能立刻收起菜单');
    expect(find.byType(SelectionArea), findsOneWidget);
  });

  testWidgets('scrolling dismisses only the menu and keeps the selection',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await pumpScrollableBubble(
      tester,
      controller,
      textMessage('m7', 'hello scrollable bubble'),
    );
    await openMenu(tester);
    expect(capturedFocusNode!.hasFocus, isTrue);
    selectionReports.clear();

    controller.jumpTo(30); // > 6px 容差
    await tester.pump();

    expect(menuFinder, findsNothing, reason: '列表滚动超过容差要自动收起菜单，避免菜单飘在旧位置');
    expect(find.byType(SelectionArea), findsOneWidget,
        reason: '长气泡要滚动才能把远端手柄带进视口，滚动不能拆掉选区');
    expect(capturedFocusNode!.hasFocus, isTrue,
        reason: '滚动不能 unfocus，否则手柄和键盘选区一起失效');
    expect(selectionReports.where((content) => content == null), isEmpty,
        reason: '不能 clearSelection，否则跨屏片段永远选不出来');
  });

  testWidgets(
      're-long-press after scrolling restores the menu without selectAll',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    String? distilled;
    await pumpScrollableBubble(
      tester,
      controller,
      textMessage('m7b', 'hello long bubble to select'),
      onDistillInstruction: (text) => distilled = text,
    );
    await openMenu(tester);
    // 正对照：首次长按的 selectAll 确实会经 onSelectionChanged 上报整条，
    // 后面「唤回菜单不再 selectAll」的断言才有校准意义。
    expect(
      selectionReports
          .any((r) => r?.plainText == 'hello long bubble to select'),
      isTrue,
      reason: 'selectAll 必须能被观察到，否则「没有 selectAll」是假绿：$selectionReports',
    );
    controller.jumpTo(30);
    await tester.pump();
    expect(menuFinder, findsNothing);
    expect(find.byType(SelectionArea), findsOneWidget);

    // 注入「用户已收窄的片段」，专门验证唤回菜单时不会重新 selectAll。
    simulateSelection('选中的片段');
    await tester.pump();
    selectionReports.clear();
    await openMenu(tester);
    expect(menuFinder, findsOneWidget, reason: '再长按应能唤回菜单，才有复制/存为指令的落点');
    expect(find.byType(SelectionArea), findsOneWidget);
    expect(
      selectionReports
          .where((r) => r?.plainText == 'hello long bubble to select'),
      isEmpty,
      reason: '唤回菜单不能 selectAll，否则刚收窄的片段被整条覆盖：'
          '$selectionReports',
    );

    // 选区要真的能传进菜单动作（菜单是重新 showMessageContextMenu 建的）。
    await tester.tap(find.text('更多'));
    await tester.pump();
    await tester.tap(find.text('存为指令'));
    await tester.pump();
    expect(distilled, '选中的片段', reason: '唤回的菜单必须读到保留下来的选区');
  });

  group('selection-only mode (menu hidden by scroll)', () {
    testWidgets('a tap outside the bubble still clears the selection',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await scrollIntoSelectionOnly(tester, controller);

      await tester.tapAt(const Offset(700, 500));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }

      expect(find.byType(SelectionArea), findsNothing,
          reason: '轻点外部要能经系统 TapRegion 收尾，空闲气泡不能永久包着选区');
    });

    testWidgets('a scroll drag starting outside the bubble keeps the selection',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await scrollIntoSelectionOnly(tester, controller);

      final gesture = await tester.startGesture(const Offset(700, 500));
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(find.byType(SelectionArea), findsOneWidget,
          reason: '在空白处 / 相邻消息上起手滑动去够远端手柄不能被按下事件拆掉');
    });

    testWidgets('Esc tears down the selection while this route is current',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await scrollIntoSelectionOnly(tester, controller);

      final handled = await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(handled, isTrue);
      expect(find.byType(SelectionArea), findsNothing);
      // 弹窗盖住聊天页时 early key handler 要放行，见 _handleKeyEvent 的
      // ModalRoute.isCurrent 判断。
    });

    testWidgets('system back unmounts SelectionArea before popping',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await scrollIntoSelectionOnly(tester, controller);
      expect(
        find.byWidgetPredicate((w) => w is PopScope && !w.canPop),
        findsOneWidget,
      );

      final context = tester.element(find.byType(MessageLongPressHandler));
      final handled = await Navigator.of(context).maybePop();
      await tester.pump();

      expect(handled, isTrue);
      expect(find.byType(MessageLongPressHandler), findsOneWidget,
          reason: '第一次返回先收选区，不退页面');
      expect(find.byType(SelectionArea), findsNothing);
      expect(find.byWidgetPredicate((w) => w is PopScope && !w.canPop),
          findsNothing);
    });

    testWidgets('an empty selection report tears down SelectionArea',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await scrollIntoSelectionOnly(tester, controller);

      // 模拟用户轻点气泡 / 子树换了新 SelectableRegion，系统把选区清空。
      reportSelection!(null);
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }

      expect(find.byType(SelectionArea), findsNothing,
          reason: '空选区上报后经两帧复核再收尾，恢复空闲气泡');
    });

    testWidgets('a transient empty report during handle drag is tolerated',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await scrollIntoSelectionOnly(tester, controller);

      // 手柄拖到两端重合会瞬时上报空选区，紧接着又恢复非空。
      reportSelection!(null);
      await tester.pump();
      reportSelection!(const SelectedContent(plainText: '收窄后的片段'));
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }

      expect(find.byType(SelectionArea), findsOneWidget,
          reason: '不能在拖拽中途把 Region 和手柄一起卸掉');
    });

    testWidgets('a genuine empty selection is torn down despite a scroll',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await scrollIntoSelectionOnly(tester, controller);

      reportSelection!(null); // 选区真的被清空
      controller.jumpTo(45); // 宽限两帧内又来一次滚动
      for (var i = 0; i < 6; i++) {
        await tester.pump();
      }

      expect(find.byType(SelectionArea), findsNothing,
          reason: '滚动只重排宽限窗口，不能把真正的空选区收尾取消掉');
    });

    testWidgets('dragging inside the bubble keeps the selection',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await scrollIntoSelectionOnly(tester, controller);

      final gesture = await tester.startGesture(const Offset(200, 100));
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(find.byType(SelectionArea), findsOneWidget,
          reason: '选区态下拖手柄收窄不该被当成取消');
    });

    testWidgets('scrolling the bubble offscreen tears down the state',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await scrollIntoSelectionOnly(tester, controller);

      controller.jumpTo(controller.position.maxScrollExtent);
      for (var i = 0; i < 3; i++) {
        await tester.pump();
      }

      expect(find.byType(SelectionArea), findsNothing,
          reason: '气泡离屏后 Esc / PopScope 拦截不能留在一个看不见的 State 上');
      expect(find.byWidgetPredicate((w) => w is PopScope && !w.canPop),
          findsNothing);
      final handled = await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(handled, isFalse, reason: '离屏收尾后 Esc 应交回页面级处理');

      // 滚回可视区，确认是真的收尾而不是「widget 被停用所以找不到」。
      controller.jumpTo(0);
      await tester.pump();
      expect(find.byType(MessageLongPressHandler), findsOneWidget);
      expect(find.byType(SelectionArea), findsNothing);
    });
  });

  testWidgets('a streaming chunk tears down the stale selection',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await scrollIntoSelectionOnly(tester, controller);

    // 同一 handler State 收到新 content：正文变了，旧选区范围与缓存文字
    // 都不可信，必须完整收尾，不能留下半失效的选区态。
    await pumpApp(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 400,
          child: ListView(
            controller: controller,
            children: [
              SizedBox(
                height: 160,
                width: 400,
                child: handler(textMessage(
                    'm-sel', 'hello selection only bubble (new chunk)')),
              ),
              const SizedBox(height: 800),
            ],
          ),
        ),
      ),
    );
    controller.jumpTo(60);
    await tester.pump();

    expect(find.byType(MessageLongPressHandler), findsOneWidget);
    expect(find.byType(SelectionArea), findsNothing,
        reason: '流式 chunk 换正文后要回到空闲态，不能拿陈旧片段当选中结果');
    expect(find.byWidgetPredicate((w) => w is PopScope && !w.canPop),
        findsNothing);
  });

  testWidgets('a streaming chunk keeps an open menu alive', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await pumpScrollableBubble(
      tester,
      controller,
      textMessage('m-live', 'hello live menu'),
    );
    await openMenu(tester);

    // 流式 chunk 换正文：菜单动作本来就用 getMessage() 取实时文本，
    // 不能因为 chunk 把整个浮层关掉。
    await pumpApp(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 400,
          child: ListView(
            controller: controller,
            children: [
              SizedBox(
                height: 160,
                width: 400,
                child:
                    handler(textMessage('m-live', 'hello live menu (chunk)')),
              ),
              const SizedBox(height: 800),
            ],
          ),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }

    expect(menuFinder, findsOneWidget);
    expect(find.text('复制'), findsOneWidget);
  });

  testWidgets('a scroll during pending selectAll leaves no phantom state',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await pumpScrollableBubble(
      tester,
      controller,
      textMessage('m16', 'hello phantom bubble'),
    );
    final text = find.textContaining('hello', findRichText: true);
    final gesture = await tester.startGesture(tester.getCenter(text));
    await tester.pump(const Duration(milliseconds: 450));
    // _afterFrames(2, _selectAllText) 还没落地，此时滚动收浮层。
    controller.jumpTo(30);
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();

    expect(menuFinder, findsNothing);
    expect(find.byType(SelectionArea), findsNothing,
        reason: '没有选区可留时不能进入选区态，否则全局 PopScope / Esc 被幽灵拦截');
    expect(find.byWidgetPredicate((w) => w is PopScope && !w.canPop),
        findsNothing);
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.escape), isFalse);
  });

  testWidgets(
      'dismissal during pending long-press frames does not resurrect the menu',
      (tester) async {
    await pumpBubble(tester, textMessage('m13', 'hello epoch bubble'));
    final text = find.textContaining('hello', findRichText: true);
    final gesture = await tester.startGesture(tester.getCenter(text));
    await tester.pump(const Duration(milliseconds: 450));
    // _onLongPress 的 _afterFrames 链还在路上；此刻明确取消。
    final handled = await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(handled, isTrue);
    for (var i = 0; i < 8; i++) {
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();

    expect(menuFinder, findsNothing, reason: '在途的 postFrame 链要被收起作废');
    expect(find.byType(SelectionArea), findsNothing);
  });

  testWidgets('scrolling a non-selectable bubble releases the global handlers',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await pumpScrollableBubble(
      tester,
      controller,
      textMessage('m14', 'hello non selectable bubble'),
      hasSelectableText: false,
    );
    await openMenu(tester);
    controller.jumpTo(30);
    await tester.pump();
    expect(menuFinder, findsNothing);

    final handled = await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(handled, isFalse, reason: '没有选区态时滚动收起必须一并摘掉 Esc early handler');
  });

  testWidgets('a pending menu tap after scroll removal closes cleanly',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await pumpScrollableBubble(
      tester,
      controller,
      textMessage('m15', 'hello late menu tap'),
    );
    await openMenu(tester);

    // 按下一个一级动作（走 closeMenu），再让滚动把浮层摘掉。
    final gesture =
        await tester.startGesture(tester.getCenter(find.text('回复')));
    await tester.pump();
    controller.jumpTo(30); // 浮层先被滚动摘掉，按钮的 onTap 还在路上
    await tester.pump();
    expect(menuFinder, findsNothing);
    await gesture.up();
    await tester.pump();

    expect(tester.takeException(), isNull, reason: '菜单自己再摘同一个浮层不能触发重复 remove');
    expect(find.byType(SelectionArea), findsOneWidget);

    // 迟到的 closeMenu 也不能把滚动监听停掉。
    controller.jumpTo(controller.position.maxScrollExtent);
    for (var i = 0; i < 3; i++) {
      await tester.pump();
    }
    expect(find.byType(SelectionArea), findsNothing,
        reason: 'onWillClose 停过的滚动监听不能被迟到的 onDismiss 永久丢掉');
  });

  testWidgets('a menu action that scrolls synchronously closes cleanly',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    String? distilled;
    await pumpScrollableBubble(
      tester,
      controller,
      textMessage('m12', 'hello close menu while scrolling'),
      // afterClose 同步移动列表：onWillClose 必须先停滚动监听，否则浮层
      // 会被 _onScrollChanged 再摘一次，触发 OverlayEntry 重复 remove。
      onDistillInstruction: (text) {
        distilled = text;
        controller.jumpTo(60);
      },
    );
    await openMenu(tester);
    await tester.tap(find.text('更多'));
    await tester.pump();
    await tester.tap(find.text('存为指令'));
    await tester.pump();

    expect(distilled, isNotNull);
    expect(menuFinder, findsNothing);
    expect(find.byType(SelectionArea), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Esc key dismisses the menu', (tester) async {
    await pumpBubble(tester, textMessage('m8', 'hello escape bubble'));
    await openMenu(tester);

    final handled = await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(handled, isTrue, reason: 'Esc 应被 early key handler 报告为已处理');
    expect(menuFinder, findsNothing);
    expect(find.byType(SelectionArea), findsNothing);
  });

  testWidgets('Esc is intercepted before page-level key handlers',
      (tester) async {
    var lateEsc = 0;
    KeyEventResult spy(KeyEvent event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape) {
        lateEsc++;
      }
      return KeyEventResult.ignored;
    }

    FocusManager.instance.addLateKeyEventHandler(spy);
    addTearDown(() => FocusManager.instance.removeLateKeyEventHandler(spy));

    await pumpBubble(tester, textMessage('m8b', 'hello esc consumed bubble'));
    await openMenu(tester);

    final handled = await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(handled, isTrue);
    expect(lateEsc, 0,
        reason: 'Esc 必须在 FocusManager 的 early handler 被截断，'
            '否则输入框 / 页面级 Shortcuts 会被同一次 Esc 一起触发');
    expect(menuFinder, findsNothing);
  });

  testWidgets('system back dismisses the menu before popping the route',
      (tester) async {
    await pumpBubble(tester, textMessage('m9', 'hello back bubble'));
    await openMenu(tester);

    expect(
      find.byWidgetPredicate(
        (widget) => widget is PopScope && !widget.canPop,
      ),
      findsOneWidget,
      reason: '菜单打开时 PopScope 应拦截系统返回',
    );

    final context = tester.element(find.byType(MessageLongPressHandler));
    final handled = await Navigator.of(context).maybePop();
    await tester.pump();

    expect(handled, isTrue);
    expect(menuFinder, findsNothing, reason: '第一次返回先收起菜单');
    expect(find.byType(MessageLongPressHandler), findsOneWidget,
        reason: '页面不应被 pop');
    expect(find.byType(SelectionArea), findsNothing);

    final afterClose = find.byWidgetPredicate(
      (widget) => widget is PopScope && !widget.canPop,
    );
    expect(afterClose, findsNothing, reason: '菜单收起后 canPop 恢复 true，零副作用');
  });

  group('resolveMessageCopyText', () {
    const full = 'hello **world** full message';

    test('uses the current range selection when non-empty', () {
      expect(
        resolveMessageCopyText(
          full,
          const SelectedContent(plainText: 'selected part'),
        ),
        'selected part',
      );
    });

    test('falls back to the whole message when selection is empty', () {
      expect(
        resolveMessageCopyText(full, null),
        'hello **world** full message',
      );
      expect(
        resolveMessageCopyText(full, const SelectedContent(plainText: '')),
        'hello **world** full message',
      );
    });
  });
}

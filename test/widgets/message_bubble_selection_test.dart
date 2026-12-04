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
/// 同时覆盖长按菜单的取消路径（气泡内轻点 / 气泡外按下 / 滚动 / Esc /
/// 系统返回）与「拖动选区手柄不取消」的保护。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final menuFinder = find.byKey(messageContextMenuPanelKey);

  Message textMessage(String id, String content) {
    return Message(
      id: id,
      content: content,
      timestampMs: 0,
      from: MessageFrom(id: 'a-1', type: 'agent', name: 'Agent'),
      type: MessageType.text,
    );
  }

  Widget handler(Message message) {
    return MessageLongPressHandler(
      message: message,
      isGroupMode: false,
      hasSelectableText: true,
      onReply: (_) {},
      builder: ({
        required textSelectionEnabled,
        required menuActive,
        required selectionAreaKey,
        required selectionFocusNode,
        required onSelectionChanged,
      }) =>
          MessageBubble(
        message: message,
        isMyMessage: false,
        textSelectionEnabled: textSelectionEnabled,
        selectionAreaKey: selectionAreaKey,
        selectionFocusNode: selectionFocusNode,
        onSelectionChanged: onSelectionChanged,
      ),
    );
  }

  Future<void> pumpApp(WidgetTester tester, Widget body) async {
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
  Future<void> pumpBubble(WidgetTester tester, Message message) =>
      pumpApp(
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
    Message message,
  ) =>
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
                SizedBox(height: 160, width: 400, child: handler(message)),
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
    await tester.pump();
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    expect(menuFinder, findsOneWidget,
        reason: '触发长按的手指抬起瞬间不应误关菜单');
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

  testWidgets('idle bubble has no SelectionArea so the drawer gesture is not stolen',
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

  testWidgets('the finger that triggered the long press does not dismiss the menu',
      (tester) async {
    await pumpBubble(tester, textMessage('m3', 'hello long pressed bubble'));
    await openMenu(tester);
    // openMenu 内部已经断言；这里再确认选区仍挂着（没有走 _onMenuDismissed）。
    expect(find.byType(SelectionArea), findsOneWidget);
  });

  testWidgets('a new touch reusing the trigger pointer id still dismisses the menu',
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

    expect(menuFinder, findsNothing,
        reason: '无论气泡多大，气泡内轻点都能立刻收起菜单');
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

    expect(menuFinder, findsOneWidget,
        reason: '拖动选区手柄 / 滑动超过阈值不应关闭菜单');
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

    expect(menuFinder, findsOneWidget,
        reason: '小于 18px 的手柄微调不能被当成轻点，否则选区会被清掉');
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

    expect(menuFinder, findsOneWidget,
        reason: '第一根手指还在拖选区手柄时，第二根手指抬起不该收起菜单');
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

  testWidgets('scrolling the message list dismisses the menu',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await pumpScrollableBubble(
      tester,
      controller,
      textMessage('m7', 'hello scrollable bubble'),
    );
    await openMenu(tester);

    controller.jumpTo(30); // > 6px 容差
    await tester.pump();

    expect(menuFinder, findsNothing,
        reason: '列表滚动超过容差要自动收起菜单，避免菜单飘在旧位置');
    expect(find.byType(SelectionArea), findsNothing);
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

  testWidgets('Esc is intercepted before page-level key handlers', (tester) async {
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
    expect(afterClose, findsNothing,
        reason: '菜单收起后 canPop 恢复 true，零副作用');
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

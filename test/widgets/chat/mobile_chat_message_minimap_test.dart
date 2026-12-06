import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/gestures.dart'
    show LongPressGestureRecognizer, PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/widgets/chat/chat_message_minimap.dart'
    show ChatMinimapPainter, chatMinimapRailLinger;
import 'package:shepaw/widgets/chat/chat_nav_entry.dart';
import 'package:shepaw/widgets/chat/mobile_chat_message_minimap.dart'
    show
        MobileChatMessageMinimap,
        chatMobileMinimapEdgeKey,
        chatMobileMinimapRailKey;
import 'package:shepaw/widgets/drawer_swipe_detector.dart';

final DateTime _baseTime = DateTime.fromMillisecondsSinceEpoch(1700000000000);

List<Message> _messages(int count) {
  const contents = <String>[
    '第一条提问',
    '这是第二条回复的摘要',
    '第三条分析',
    '第四条结论',
  ];
  return <Message>[
    for (var i = 0; i < count; i++)
      Message.simple(
        id: 'm${i + 1}',
        channelId: 'channel-1',
        senderId: i.isEven ? 'local-user' : 'agent-1',
        senderName: i.isEven ? '我' : '小助手',
        senderType: i.isEven ? 'user' : 'agent',
        content: i < contents.length ? contents[i] : '消息 ${i + 1}',
        timestamp: _baseTime.add(Duration(minutes: i)),
        type: MessageType.text,
      ),
  ];
}

class _Harness {
  final ItemPositionsListener positions = ItemPositionsListener.create();
  final ValueNotifier<bool> hasMore = ValueNotifier<bool>(false);
  final ValueNotifier<bool> olderLoading = ValueNotifier<bool>(false);
  final ValueNotifier<bool> scrollActive = ValueNotifier<bool>(false);
  static const Key edgeKey = chatMobileMinimapEdgeKey;
  static const Key railKey = chatMobileMinimapRailKey;
  final List<ChatNavEntry> selected = <ChatNavEntry>[];
  final List<ChatNavEntry> scrubbed = <ChatNavEntry>[];
  int engageCalls = 0;
  int loadOlderCalls = 0;
  int drawerOpens = 0;
  int bubbleLongPresses = 0;
  ScrollController? listController;

  Widget minimap({
    int count = 4,
  }) {
    final navIndex = ChatNavIndexMemo().apply(
      messages: _messages(count),
      streamingIds: const <String>{},
      metadataRevision: 0,
      channelId: 'channel-1',
    );
    return MobileChatMessageMinimap(
      navIndex: navIndex,
      itemPositionsListener: positions,
      isAtBottom: (_) => false,
      scrollActive: scrollActive,
      hasMoreOlderMessages: hasMore,
      olderMessagesLoading: olderLoading,
      metadataRevision: 0,
      onSelectEntry: selected.add,
      onEngageUserScrolledUp: () => engageCalls++,
      onLoadOlder: () => loadOlderCalls++,
    );
  }

  /// Models ChatMessageList: keeps the original 16px horizontal padding so
  /// bubbles are not shifted for the left-side minimap.
  Widget _underlayList(bool withBubbleLongPress) {
    Widget row(int index) =>
        SizedBox(height: 80, child: Text('row $index'));
    return ListView.builder(
      controller: listController,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: 60,
      itemBuilder: (context, index) {
        if (!withBubbleLongPress) return row(index);
        return RawGestureDetector(
          behavior: HitTestBehavior.translucent,
          gestures: <Type, GestureRecognizerFactory>{
            LongPressGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                    LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(
                duration: const Duration(milliseconds: 400),
              ),
              (instance) => instance.onLongPressStart =
                  (_) => bubbleLongPresses++,
            ),
          },
          child: row(index),
        );
      },
    );
  }

  /// Full-screen-ish harness: minimap overlay on top of a scrollable list,
  /// inside the same DrawerSwipeDetector ChatScreen uses.
  Widget app({
    bool scrolling = false,
    bool hasMoreOlder = false,
    bool olderMessagesLoading = false,
    int count = 4,
    bool withUnderlay = false,
    bool withDrawer = false,
    bool withBubbleLongPress = false,
    EdgeInsets mediaPadding = EdgeInsets.zero,
  }) {
    hasMore.value = hasMoreOlder;
    olderLoading.value = olderMessagesLoading;
    scrollActive.value = scrolling;
    if (withUnderlay) {
      listController = ScrollController();
    }
    Widget body = SizedBox(
      width: 400,
      height: 600,
      child: Stack(
        children: [
          if (withUnderlay) _underlayList(withBubbleLongPress),
          Positioned.fill(child: minimap(count: count)),
        ],
      ),
    );
    if (withDrawer) {
      body = DrawerSwipeDetector(
        enabled: true,
        direction: DrawerSwipeDirection.rightToLeft,
        blockTrailingEdgeDrawerGesture: true,
        touchSlop: 8,
        minOpenDistance: 30,
        horizontalDominance: 1.0,
        verticalDominance: 2.0,
        onOpenDrawer: () => drawerOpens++,
        child: body,
      );
    }
    return MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(400, 600),
          padding: mediaPadding,
        ),
        child: Scaffold(body: body),
      ),
    );
  }
}

ChatMinimapPainter _painter(WidgetTester tester) => tester
    .widget<CustomPaint>(find.byKey(const Key('chat_mobile_minimap_painter')))
    .painter! as ChatMinimapPainter;

void main() {
  testWidgets('常态不显示导航条', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app());
    expect(find.byKey(_Harness.edgeKey), findsNothing);
    expect(find.byKey(_Harness.railKey), findsNothing);
  });

  testWidgets('滚动可见，停下后停留再消失；滚动中不消失', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(scrolling: true));
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    harness.scrollActive.value = false;
    await tester.pump();
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    harness.scrollActive.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    harness.scrollActive.value = false;
    await tester.pump();
    await tester.pump(chatMinimapRailLinger);
    expect(find.byKey(_Harness.railKey), findsNothing);
  });

  testWidgets('点按导航条会把停留时间重新算满', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(scrolling: true));
    harness.scrollActive.value = false;
    await tester.pump();
    final almostExpired =
        chatMinimapRailLinger - const Duration(milliseconds: 200);
    await tester.pump(almostExpired);
    expect(find.byKey(_Harness.railKey), findsOneWidget);

    await tester.tapAt(tester.getCenter(find.byKey(_Harness.edgeKey)));
    await tester.pump();
    await tester.pump(almostExpired);
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(_Harness.railKey), findsNothing);
  });

  testWidgets('未滚动时没有可点的导航条', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app());
    expect(find.byKey(_Harness.edgeKey), findsNothing);
    expect(find.byKey(_Harness.railKey), findsNothing);
    expect(harness.selected, isEmpty);
  });

  testWidgets('长按只呼出索引条与预览，不立即跳转；拖动后松手精确跳转',
      (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(scrolling: true));
    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 340));
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    final railTop = tester.getTopLeft(find.byKey(_Harness.railKey)).dy;
    expect(find.byKey(const Key('chat_mobile_minimap_preview')),
        findsOneWidget);
    expect(harness.engageCalls, 0);
    expect(_painter(tester).hoverProgress, 1);
    expect(harness.scrubbed, isEmpty,
        reason: 'summoning the rail must not jump the list');
    expect(harness.selected, isEmpty);

    await gesture.moveBy(const Offset(0, 36));
    await tester.pump(const Duration(milliseconds: 60));
    expect(harness.scrubbed, isEmpty);
    expect(harness.selected, isEmpty,
        reason: 'the list waits until the finger lifts');
    final painterBeforeRelease = _painter(tester);
    await gesture.up();
    await tester.pump();
    expect(harness.selected, hasLength(1));
    // The final position, not the long-press origin, decides the target.
    final dy = center.dy + 36 - railTop;
    final index = ((dy - painterBeforeRelease.contentTop) /
                painterBeforeRelease.pitch -
            0.5)
        .round()
        .clamp(0, painterBeforeRelease.entries.length - 1);
    expect(harness.selected.single.messageId,
        painterBeforeRelease.entries[index].messageId);
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    expect(find.byKey(const Key('chat_mobile_minimap_preview')), findsNothing);
  });

  testWidgets('顶部旧历史点触发加载更早而非选中消息', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(scrolling: true, hasMoreOlder: true));
    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    final gesture = await tester.startGesture(
      Offset(center.dx, 4),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump(const Duration(milliseconds: 340));
    expect(find.text('点击加载更早消息'), findsOneWidget);
    harness.olderLoading.value = true;
    await tester.pump();
    expect(find.text('正在加载更早消息…'), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(harness.loadOlderCalls, 1);
    expect(harness.selected, isEmpty);
    expect(harness.scrubbed, isEmpty);
  });

  testWidgets('局部截断的点回落到最早可见刻度，不误触发加载更早', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(scrolling: true, count: 260));
    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    final gesture = await tester.startGesture(Offset(center.dx, 50));
    await tester.pump(const Duration(milliseconds: 340));
    final painter = _painter(tester);
    expect(painter.showOlderDots, isTrue);
    await gesture.moveBy(const Offset(0, 1));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(harness.loadOlderCalls, 0);
    expect(harness.selected, hasLength(1));
    expect(harness.selected.single.messageId, painter.entries.first.messageId);
  });

  testWidgets('进入顶部旧历史点后不再补发拖拽跳转', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(scrolling: true, hasMoreOlder: true));
    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    // Track starts at (600 - 512) / 2 = 44; the dots occupy y=44..58.
    final gesture = await tester.startGesture(Offset(center.dx, 120));
    await tester.pump(const Duration(milliseconds: 340));
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
    }
    expect(find.text('点击加载更早消息'), findsOneWidget);
    expect(harness.scrubbed, isEmpty);
    expect(harness.selected, isEmpty);
    await tester.pump(const Duration(milliseconds: 60));
    expect(harness.scrubbed, isEmpty);
    await gesture.up();
    await tester.pump();
    expect(harness.loadOlderCalls, 1);
    expect(harness.selected, isEmpty);
  });

  testWidgets('导航条上的纵向滑动交给导航条，列表区域仍可滚动', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(
      harness.app(scrolling: true, withUnderlay: true, withDrawer: true),
    );
    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    final gesture = await tester.startGesture(Offset(center.dx, 300));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
    expect(harness.listController!.offset, 0);
    expect(harness.selected, hasLength(1));
    expect(_painter(tester).hoverProgress, 0);

    final listGesture = await tester.startGesture(const Offset(200, 300));
    for (var i = 0; i < 6; i++) {
      await listGesture.moveBy(const Offset(0, -20));
      await tester.pump();
    }
    await listGesture.up();
    await tester.pump();
    expect(harness.listController!.offset, greaterThan(0));
  });

  testWidgets('快/慢横滑都能打开右抽屉且不触发导航跳转', (tester) async {
    for (final slow in <bool>[false, true]) {
      final harness = _Harness();
      await tester.pumpWidget(
        harness.app(scrolling: true, withUnderlay: true, withDrawer: true),
      );
      final center = tester.getCenter(find.byKey(_Harness.edgeKey));
      final gesture = await tester.startGesture(Offset(center.dx, 300));
      if (slow) {
        // >320ms of total elapsed time, but each early move stays within the
        // long-press pre-accept slop; the drawer still wins the arena.
        await gesture.moveBy(const Offset(-10, 0));
        await tester.pump(const Duration(milliseconds: 200));
        await gesture.moveBy(const Offset(-10, 0));
        await tester.pump(const Duration(milliseconds: 200));
      }
      await gesture.moveBy(const Offset(-40, 2));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      expect(harness.drawerOpens, 1, reason: 'slow=$slow');
      expect(harness.selected, isEmpty, reason: 'slow=$slow');
      expect(harness.scrubbed, isEmpty, reason: 'slow=$slow');
      expect(harness.engageCalls, 0, reason: 'slow=$slow');
      harness.listController?.dispose();
      await tester.pump();
    }
  });

  testWidgets('可见时点击刻度会跳转', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(scrolling: true, withUnderlay: true));
    final railCenter = tester.getCenter(find.byKey(_Harness.railKey));
    await tester.tapAt(railCenter);
    await tester.pump();
    expect(harness.selected, hasLength(1));
    expect(harness.scrubbed, isEmpty);
  });

  testWidgets('拖拽期间位置变化不滑动压缩窗口', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(
      scrolling: true,
      count: 85,
      hasMoreOlder: true,
    ));
    await tester.pump();
    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 340));
    final before = _painter(tester);
    final firstId = before.entries.first.messageId;
    final lastId = before.entries.last.messageId;
    expect(before.entries.length, lessThan(85));

    await gesture.moveBy(const Offset(0, 24));
    await tester.pump(const Duration(milliseconds: 10));
    final positions = harness.positions.itemPositions
        as ValueNotifier<Iterable<ItemPosition>>;
    positions.value = <ItemPosition>[
      const ItemPosition(
        index: 10,
        itemLeadingEdge: 0.62,
        itemTrailingEdge: 0.76,
      ),
    ];
    await tester.pump();
    expect(_painter(tester).entries.first.messageId, firstId);
    expect(_painter(tester).entries.last.messageId, lastId);
    await gesture.up();
    await tester.pump();
  });

  testWidgets('长按拖拽被取消时只收起索引条，不提交跳转', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(scrolling: true));
    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 340));
    await gesture.moveBy(const Offset(0, 36));
    await tester.pump(const Duration(milliseconds: 60));
    expect(harness.scrubbed, isEmpty);
    expect(harness.selected, isEmpty);
    await gesture.cancel();
    await tester.pump();
    expect(harness.selected, isEmpty);
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    expect(find.byKey(const Key('chat_mobile_minimap_preview')), findsNothing);
  });

  testWidgets('多指触摸时只有第一根手指驱动索引条', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(scrolling: true, withDrawer: true));
    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    final first = await tester.startGesture(center);
    await tester.pump();
    final second = await tester.startGesture(Offset(center.dx, 200));
    await tester.pump(const Duration(milliseconds: 340));
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    expect(harness.engageCalls, 0);
    await second.moveBy(const Offset(0, 40));
    await tester.pump(const Duration(milliseconds: 60));
    expect(harness.scrubbed, isEmpty);
    expect(harness.selected, isEmpty);
    await first.moveBy(const Offset(0, 36));
    await tester.pump(const Duration(milliseconds: 60));
    expect(harness.engageCalls, 1);
    expect(harness.scrubbed, isEmpty);
    expect(harness.selected, isEmpty);
    await second.up();
    await first.up();
    await tester.pump();
    expect(harness.selected, hasLength(1));
  });

  testWidgets('按住不动松手也会跳转，并重新开始停留计时', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(scrolling: true));
    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 340));
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(harness.selected, hasLength(1));
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    expect(find.byKey(const Key('chat_mobile_minimap_preview')), findsNothing);
  });

  testWidgets('热区、细轨与预览卡都在左侧，细轨完全落在默认 16px 左留白内',
      (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(scrolling: true));
    final edgeRect = tester.getRect(find.byKey(_Harness.edgeKey));
    expect(edgeRect.left, 0);
    expect(edgeRect.right, 44);

    final gesture = await tester.startGesture(edgeRect.center);
    await tester.pump(const Duration(milliseconds: 340));
    final railRect = tester.getRect(find.byKey(_Harness.railKey));
    final previewRect = tester.getRect(
      find.byKey(const Key('chat_mobile_minimap_preview')),
    );
    expect(railRect.left, 0);
    // Sliding uses the desktop peak lengths, so the rail widens past the gutter.
    expect(railRect.right, 28);
    expect(_painter(tester).hoverProgress, 1);
    expect(_painter(tester).emphasizeActive, isTrue);
    expect(previewRect.left, greaterThan(railRect.right));
    expect(previewRect.right, lessThan(400));

    await gesture.up();
    await tester.pump();
  });

  testWidgets('横屏左安全区下热区、细轨与预览卡避开左刘海', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(
      harness.app(
        scrolling: true,
        mediaPadding: const EdgeInsets.only(left: 44),
      ),
    );
    final edgeRect = tester.getRect(find.byKey(_Harness.edgeKey));
    expect(edgeRect.left, 44);

    final gesture = await tester.startGesture(edgeRect.center);
    await tester.pump(const Duration(milliseconds: 340));
    final railRect = tester.getRect(find.byKey(_Harness.railKey));
    final previewRect = tester.getRect(
      find.byKey(const Key('chat_mobile_minimap_preview')),
    );
    expect(railRect.left, 44);
    expect(previewRect.left, greaterThan(railRect.right));

    await gesture.up();
    await tester.pump();
  });

  testWidgets('气泡长按菜单与左侧边缘长按各自生效、互不抢事件', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(
      scrolling: true,
      withUnderlay: true,
      withDrawer: true,
      withBubbleLongPress: true,
    ));
    // Bubble long press in the main list area and near the right edge both
    // belong to the bubble, never to the minimap.
    for (final x in <double>[200, 370]) {
      final bubbleGesture = await tester.startGesture(Offset(x, 300));
      await tester.pump(const Duration(milliseconds: 420));
      await bubbleGesture.up();
      await tester.pump();
    }
    expect(harness.bubbleLongPresses, 2);
    expect(harness.engageCalls, 0);

    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    final edgeGesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 420));
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    expect(harness.engageCalls, 0);
    expect(harness.bubbleLongPresses, 2);
    await edgeGesture.moveBy(const Offset(0, 36));
    await tester.pump(const Duration(milliseconds: 60));
    expect(harness.engageCalls, 1);
    await edgeGesture.up();
    await tester.pump();
    expect(harness.selected, hasLength(1));
  });

  testWidgets('同一气泡内滚动不触发细轨重绘，跨气泡时更新高亮索引', (tester) async {
    final harness = _Harness();
    final positions = harness.positions.itemPositions
        as ValueNotifier<Iterable<ItemPosition>>;
    // Entry 3 (m4) is displayReversedIndex 0; entry 2 (m3) is index 1.
    positions.value = const <ItemPosition>[
      ItemPosition(index: 0, itemLeadingEdge: 0.40, itemTrailingEdge: 0.90),
    ];
    await tester.pumpWidget(harness.app(scrolling: true));
    final firstPainter = _painter(tester);
    expect(firstPainter.activeIndex, 3);

    // Scrolling within the same bubble keeps the same active index and entries.
    positions.value = const <ItemPosition>[
      ItemPosition(index: 0, itemLeadingEdge: 0.55, itemTrailingEdge: 0.95),
    ];
    await tester.pump();
    final sameBubblePainter = _painter(tester);
    expect(identical(sameBubblePainter, firstPainter), isTrue);
    expect(sameBubblePainter.shouldRepaint(firstPainter), isFalse);

    // Crossing the focus line into m3 updates the active tick.
    positions.value = const <ItemPosition>[
      ItemPosition(index: 1, itemLeadingEdge: 0.55, itemTrailingEdge: 0.90),
    ];
    await tester.pump();
    expect(_painter(tester).activeIndex, 2);
  });

  testWidgets('条目不足三条时不显示导航条', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(scrolling: true, count: 2));
    expect(find.byKey(_Harness.edgeKey), findsNothing);
    expect(find.byKey(_Harness.railKey), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('iOS 左侧导航条上纵向滑动带右偏时不触发页面侧滑返回，斜向右滑返回也不误触导航条',
      (tester) async {
    final harness = _Harness();
    harness.scrollActive.value = true;
    final navigatorKey = GlobalKey<NavigatorState>();
    CupertinoPageRoute<void>? chatRoute;

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: const Scaffold(body: Text('home-page')),
      ),
    );

    chatRoute = CupertinoPageRoute<void>(
      builder: (_) => Scaffold(
        body: SizedBox(
          width: 400,
          height: 600,
          child: harness.minimap(count: 10),
        ),
      ),
    );
    navigatorKey.currentState!.push(chatRoute);
    await tester.pumpAndSettle();

    expect(find.byKey(_Harness.railKey), findsOneWidget);

    // 1. 从最左侧 10px（落在 iOS 20px 返回热区内）纵向滑动，同时伴随明显向右偏移
    //    （总 dx = +48px >> 18px）：导航条抢先胜出竞技场，不触发侧滑返回。
    final scrub = await tester.startGesture(const Offset(10, 200));
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await scrub.moveBy(const Offset(4, 12));
      await tester.pump();
      expect(chatRoute.popGestureInProgress, isFalse);
    }
    expect(find.byKey(const Key('chat_mobile_minimap_preview')),
        findsOneWidget);
    await scrub.up();
    await tester.pumpAndSettle();

    expect(find.text('home-page'), findsNothing);
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    expect(harness.selected, hasLength(1));

    // 2. 导航条松手跳转完成后（scrollActive 已经为 false，但导航条仍在停留期），
    //    列表位置变化会同步刷新高亮刻度。
    harness.scrollActive.value = false;
    await tester.pump();
    final positions = harness.positions.itemPositions
        as ValueNotifier<Iterable<ItemPosition>>;
    positions.value = const <ItemPosition>[
      ItemPosition(index: 5, itemLeadingEdge: 0.40, itemTrailingEdge: 0.85),
    ];
    await tester.pump();
    expect(_painter(tester).activeIndex, 4);

    // 3. 自然的左侧系统返回滑动（略带纵向偏斜 dx=12, dy=5）：全程不弹出预览卡、
    //    不被导航条劫持，页面正常侧滑返回。
    harness.selected.clear();
    final backSwipe = await tester.startGesture(const Offset(10, 200));
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 0; i < 40; i++) {
      await backSwipe.moveBy(const Offset(12, 5));
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byKey(const Key('chat_mobile_minimap_preview')),
          findsNothing);
    }
    expect(chatRoute.popGestureInProgress, isTrue);
    await backSwipe.up();
    await tester.pumpAndSettle();

    expect(find.text('home-page'), findsOneWidget);
    expect(harness.selected, isEmpty);
  });
}

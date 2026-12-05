import 'package:flutter/gestures.dart'
    show LongPressGestureRecognizer, PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/widgets/chat/chat_message_minimap.dart'
    show ChatMinimapPainter;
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
  double bubbleRightPadding = 42;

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
      onScrubEntry: scrubbed.add,
      onEngageUserScrolledUp: () => engageCalls++,
      onLoadOlder: () => loadOlderCalls++,
    );
  }

  /// Models ChatMessageList: the scrollable viewport covers the full width,
  /// while its right padding keeps bubble content (and the bubbles' own
  /// long-press recognizers) clear of the edge strip.
  Widget _underlayList(bool withBubbleLongPress) {
    Widget row(int index) =>
        SizedBox(height: 80, child: Text('row $index'));
    return ListView.builder(
      controller: listController,
      padding: EdgeInsets.only(right: bubbleRightPadding),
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
      home: Scaffold(body: body),
    );
  }
}

ChatMinimapPainter _painter(WidgetTester tester) => tester
    .widget<CustomPaint>(find.byKey(const Key('chat_mobile_minimap_painter')))
    .painter! as ChatMinimapPainter;

void main() {
  testWidgets('常态隐藏细轨，但保留长按边缘热区', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app());
    expect(find.byKey(_Harness.edgeKey), findsOneWidget);
    expect(find.byKey(_Harness.railKey), findsNothing);
  });

  testWidgets('滚动可见时浮现细轨，滚动结束自动收起', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(scrolling: true));
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    harness.scrollActive.value = false;
    await tester.pump();
    expect(find.byKey(_Harness.railKey), findsNothing);
  });

  testWidgets('短按边缘不弹出索引条也不触发跳转', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app());
    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await tester.pump();
    expect(find.byKey(_Harness.railKey), findsNothing);
    expect(harness.selected, isEmpty);
    expect(harness.scrubbed, isEmpty);
    expect(harness.engageCalls, 0);
  });

  testWidgets('长按只呼出索引条与预览，不立即跳转；拖动后松手精确跳转',
      (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app());
    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 340));
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    final railTop = tester.getTopLeft(find.byKey(_Harness.railKey)).dy;
    expect(find.byKey(const Key('chat_mobile_minimap_preview')),
        findsOneWidget);
    expect(harness.engageCalls, 1);
    expect(harness.scrubbed, isEmpty,
        reason: 'summoning the rail must not jump the list');
    expect(harness.selected, isEmpty);

    await gesture.moveBy(const Offset(0, 36));
    await tester.pump(const Duration(milliseconds: 60));
    expect(harness.scrubbed, isNotEmpty);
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
    expect(find.byKey(_Harness.railKey), findsNothing);
    expect(find.byKey(const Key('chat_mobile_minimap_preview')), findsNothing);
  });

  testWidgets('顶部旧历史点触发加载更早而非选中消息', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(hasMoreOlder: true));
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
    await tester.pumpWidget(harness.app(count: 260));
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
    await tester.pumpWidget(harness.app(hasMoreOlder: true));
    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    // Track starts at (600 - 512) / 2 = 44; the dots occupy y=44..58.
    final gesture = await tester.startGesture(Offset(center.dx, 120));
    await tester.pump(const Duration(milliseconds: 340));
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
    }
    expect(find.text('点击加载更早消息'), findsOneWidget);
    final count = harness.scrubbed.length;
    await tester.pump(const Duration(milliseconds: 60));
    expect(harness.scrubbed, hasLength(count));
    await gesture.up();
    await tester.pump();
    expect(harness.loadOlderCalls, 1);
    expect(harness.selected, isEmpty);
  });

  testWidgets('边缘热区让位给列表纵向滚动', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(
      harness.app(withUnderlay: true, withDrawer: true),
    );
    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    final gesture = await tester.startGesture(Offset(center.dx, 300));
    // Real finger moves come in frames; a single synthetic 120px jump is
    // consumed as the drag start and produces no scroll update.
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
    expect(harness.listController!.offset, greaterThan(0));
    expect(harness.selected, isEmpty);
    expect(harness.scrubbed, isEmpty);
    expect(harness.engageCalls, 0);
    expect(harness.drawerOpens, 0);
  });

  testWidgets('快/慢横滑都能打开右抽屉且不触发导航跳转', (tester) async {
    for (final slow in <bool>[false, true]) {
      final harness = _Harness();
      await tester.pumpWidget(
        harness.app(withUnderlay: true, withDrawer: true),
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

  testWidgets('细轨可见时不拦截点按', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(scrolling: true, withUnderlay: true));
    final railCenter = tester.getCenter(find.byKey(_Harness.railKey));
    await tester.tapAt(railCenter);
    await tester.pump();
    expect(harness.selected, isEmpty);
    expect(harness.scrubbed, isEmpty);
    expect(harness.engageCalls, 0);
  });

  testWidgets('拖拽期间位置变化不滑动压缩窗口', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(count: 85, hasMoreOlder: true));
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
    await tester.pumpWidget(harness.app());
    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 340));
    await gesture.moveBy(const Offset(0, 36));
    await tester.pump(const Duration(milliseconds: 60));
    expect(harness.scrubbed, isNotEmpty);
    await gesture.cancel();
    await tester.pump();
    expect(harness.selected, isEmpty);
    expect(find.byKey(_Harness.railKey), findsNothing);
    expect(find.byKey(const Key('chat_mobile_minimap_preview')), findsNothing);
  });

  testWidgets('多指触摸时只有第一根手指驱动索引条', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(withDrawer: true));
    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    final first = await tester.startGesture(center);
    await tester.pump();
    final second = await tester.startGesture(Offset(center.dx, 200));
    await tester.pump(const Duration(milliseconds: 340));
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    expect(harness.engageCalls, 1);
    await second.moveBy(const Offset(0, 40));
    await tester.pump(const Duration(milliseconds: 60));
    expect(harness.scrubbed, isEmpty);
    await first.moveBy(const Offset(0, 36));
    await tester.pump(const Duration(milliseconds: 60));
    expect(harness.scrubbed, isNotEmpty);
    await second.up();
    await first.up();
    await tester.pump();
    expect(harness.selected, hasLength(1));
  });

  testWidgets('长按不动直接松手只收起索引条，不提交跳转', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app());
    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 340));
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(harness.selected, isEmpty);
    expect(harness.scrubbed, isEmpty);
    expect(find.byKey(_Harness.railKey), findsNothing);
    expect(find.byKey(const Key('chat_mobile_minimap_preview')), findsNothing);
  });

  testWidgets('预留的列表右边距覆盖边缘热区', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app());
    final context = tester.element(find.byType(MobileChatMessageMinimap));
    final reserved = MobileChatMessageMinimap.reservedRightPadding(context);
    final stripLeft = tester.getTopLeft(find.byKey(_Harness.edgeKey)).dx;
    // Harness viewport is 400px wide.
    expect(reserved, greaterThanOrEqualTo(400 - stripLeft));
  });

  testWidgets('气泡长按菜单与边缘长按各自生效、互不抢事件', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(
      withUnderlay: true,
      withDrawer: true,
      withBubbleLongPress: true,
    ));
    // Bubble long press in the list area (padding keeps bubbles out of strip).
    final bubbleGesture = await tester.startGesture(const Offset(200, 300));
    await tester.pump(const Duration(milliseconds: 420));
    expect(harness.bubbleLongPresses, 1);
    expect(harness.engageCalls, 0);
    await bubbleGesture.up();
    await tester.pump();

    final center = tester.getCenter(find.byKey(_Harness.edgeKey));
    final edgeGesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 420));
    expect(find.byKey(_Harness.railKey), findsOneWidget);
    expect(harness.engageCalls, 1);
    expect(harness.bubbleLongPresses, 1);
    await edgeGesture.moveBy(const Offset(0, 36));
    await tester.pump(const Duration(milliseconds: 60));
    await edgeGesture.up();
    await tester.pump();
    expect(harness.selected, hasLength(1));
  });

  testWidgets('条目不足三条时只保留热区', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(count: 2));
    expect(find.byKey(_Harness.edgeKey), findsOneWidget);
    expect(find.byKey(_Harness.railKey), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

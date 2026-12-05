import 'package:flutter/gestures.dart'
    show
        PointerDeviceKind,
        PointerPanZoomEndEvent,
        PointerPanZoomStartEvent,
        PointerPanZoomUpdateEvent,
        PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/widgets/chat/chat_message_minimap.dart';
import 'package:shepaw/widgets/chat/chat_nav_entry.dart';

const Key _hotZoneKey = Key('chat_minimap_hot_zone');
const Key _painterKey = Key('chat_minimap_painter');
const Key _previewKey = Key('chat_minimap_preview');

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
  final List<ChatNavEntry> selected = <ChatNavEntry>[];
  final List<ChatNavEntry> scrubbed = <ChatNavEntry>[];
  int loadOlderCalls = 0;
  int engageCalls = 0;
  final ChangeNotifier content = ChangeNotifier();
  final ChangeNotifier streaming = ChangeNotifier();
  final ItemPositionsListener positions = ItemPositionsListener.create();
  final ValueNotifier<bool> loading = ValueNotifier<bool>(false);
  final ValueNotifier<bool> hasMore = ValueNotifier<bool>(false);
  final ChatNavIndexMemo displayIndexMemo = ChatNavIndexMemo();

  Widget app(
    List<Message> messages, {
    bool hasMoreOlder = false,
    Set<String> streamingIds = const <String>{},
    Map<String, Message>? messageById,
  }) {
    hasMore.value = hasMoreOlder;
    final effectiveMessageById = messageById ??
        <String, Message>{for (final m in messages) m.id: m};
    return MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SizedBox(
          width: 900,
          height: 600,
          child: ChatMessageMinimap(
            messages: messages,
            messageById: effectiveMessageById,
            streamingIds: streamingIds,
            contentListenable: content,
            streamingListenable: streaming,
            itemPositionsListener: positions,
            olderMessagesLoading: loading,
            hasMoreOlderMessages: hasMore,
            displayIndexMemo: displayIndexMemo,
            metadataRevision: 0,
            channelId: 'channel-1',
            onSelectEntry: selected.add,
            onScrubEntry: scrubbed.add,
            onEngageUserScrolledUp: () => engageCalls++,
            onLoadOlder: () => loadOlderCalls++,
            isAtBottom: (_) => false,
          ),
        ),
      ),
    );
  }
}

ChatMinimapPainter _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(find.byKey(_painterKey)).painter!
        as ChatMinimapPainter;

Offset _pointForEntry(WidgetTester tester, int index) {
  final painter = _painter(tester);
  final localY = painter.contentTop + (index + 0.5) * painter.pitch;
  return tester.getTopLeft(find.byKey(_hotZoneKey)) +
      Offset(10, localY);
}

Offset _olderHintPoint(WidgetTester tester) =>
    tester.getTopLeft(find.byKey(_hotZoneKey)) + const Offset(10, 4);

void main() {
  testWidgets('少于三条消息不渲染轨道；四条时绘制全部刻度', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(_messages(2)));
    expect(find.byKey(_hotZoneKey), findsNothing);

    await tester.pumpWidget(harness.app(_messages(4)));
    await tester.pump();
    final paint = tester.widget<CustomPaint>(find.byKey(_painterKey));
    final painter = paint.painter! as ChatMinimapPainter;
    expect(painter.entries.length, 4);
  });

  testWidgets('Hover 显示发送者与摘要，移出 120ms 后隐藏预览', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(_messages(4)));

    final gesture = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await gesture.addPointer(location: Offset.zero);
    await tester.pump();
    await gesture.moveTo(_pointForEntry(tester, 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));

    expect(find.byKey(_previewKey), findsOneWidget);
    expect(find.text('这是第二条回复的摘要'), findsOneWidget);
    expect(find.textContaining('小助手'), findsOneWidget);

    await gesture.moveTo(const Offset(700, 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(_painter(tester).pointerIndex, greaterThanOrEqualTo(0));
    await tester.pump(const Duration(milliseconds: 150));
    expect(_painter(tester).pointerIndex, -1);
    expect(find.byKey(_previewKey), findsNothing);
    await gesture.removePointer();
  });

  testWidgets('流式 chunk 刷新导航条里的消息快照', (tester) async {
    final harness = _Harness();
    final messages = _messages(4);
    final byId = <String, Message>{
      for (final m in messages) m.id: m,
    };
    await tester.pumpWidget(
      harness.app(
        messages,
        messageById: byId,
        streamingIds: const <String>{'m2'},
      ),
    );

    ChatNavEntry entryById(String id) => _painter(tester)
        .entries
        .firstWhere((entry) => entry.messageId == id);

    expect(entryById('m2').sourceMessage.content, '这是第二条回复的摘要');
    final updated = Message.simple(
      id: 'm2',
      channelId: 'channel-1',
      senderId: 'agent-1',
      senderName: '小助手',
      senderType: 'agent',
      content: '流式输出后的新摘要',
      timestamp: _baseTime.add(const Duration(minutes: 1)),
      type: MessageType.text,
    );
    messages[1] = updated;
    byId['m2'] = updated;
    harness.streaming.notifyListeners();
    await tester.pump();

    expect(entryById('m2').sourceMessage.content, '流式输出后的新摘要');
  });

  testWidgets('单击静止刻度回传当前 ChatNavEntry，静止热区不侵入 16px 气泡区',
      (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(_messages(4)));

    final hotZoneRect = tester.getRect(find.byKey(_hotZoneKey));
    expect(hotZoneRect.left, 0);
    expect(hotZoneRect.right, 16);
    // Ticks start on the pane edge and still end inside this gutter.
    expect(_painter(tester).tickOriginX, 0);

    final center = _pointForEntry(tester, 2);
    // At rest, x=22 belongs to the message bubble area and must not be
    // intercepted by the minimap.
    await tester.tapAt(Offset(22, center.dy));
    await tester.pump();
    expect(harness.selected, isEmpty);

    // Tapping inside the resting left margin selects the entry.
    await tester.tapAt(Offset(hotZoneRect.left + 10, center.dy));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));

    expect(harness.selected, hasLength(1));
    expect(harness.selected.single.messageId, 'm3');
    expect(harness.selected.single.displayReversedIndex, 1);
    expect(find.byKey(_previewKey), findsNothing);
  });

  testWidgets('悬停展开鱼眼后热区覆盖峰值右端，点击峰值仍可命中', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(_messages(4)));

    final center = _pointForEntry(tester, 2);
    final gesture = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await gesture.addPointer(location: Offset.zero);
    await tester.pump();
    await gesture.moveTo(Offset(8, center.dy));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));

    final expandedRect = tester.getRect(find.byKey(_hotZoneKey));
    expect(expandedRect.right, 28);
    expect(
      tester.getTopLeft(find.byKey(_previewKey)).dx,
      greaterThanOrEqualTo(expandedRect.right),
    );

    // x=22 sits on the hover peak (ticks start at the left edge).
    await tester.tapAt(Offset(expandedRect.left + 22, center.dy));
    await tester.pump();

    expect(harness.selected, hasLength(1));
    expect(harness.selected.single.messageId, 'm3');
    await gesture.removePointer();
  });

  testWidgets('顶部 ··· 悬停提示且点击加载更早消息', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(
      harness.app(_messages(4), hasMoreOlder: true),
    );

    final point = _olderHintPoint(tester);
    final gesture = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await gesture.addPointer(location: Offset.zero);
    await tester.pump();
    await gesture.moveTo(point);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(find.text('点击加载更早消息'), findsOneWidget);

    await tester.tapAt(point);
    await tester.pump();
    expect(harness.loadOlderCalls, 1);
    expect(harness.selected, isEmpty);
    await gesture.removePointer();
  });

  testWidgets('有更早历史且槽位满时最新刻度仍在热区内', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(
      harness.app(_messages(85), hasMoreOlder: true),
    );
    await tester.pump();

    final painter = _painter(tester);
    expect(painter.entries.length, lessThan(85));
    expect(painter.entries.last.messageId, 'm85');
    await tester.tapAt(_pointForEntry(tester, painter.entries.length - 1));
    await tester.pump();
    expect(harness.selected.single.messageId, 'm85');
  });

  testWidgets('Scrub 期间位置变化不滑动压缩窗口', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(
      harness.app(_messages(85), hasMoreOlder: true),
    );
    await tester.pump();

    final before = _painter(tester).entries;
    final firstId = before.first.messageId;
    final lastId = before.last.messageId;

    final gesture = await tester.startGesture(
      _pointForEntry(tester, 40),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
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

    final duringScrub = _painter(tester).entries;
    expect(duringScrub.first.messageId, firstId);
    expect(duringScrub.last.messageId, lastId);
    await gesture.up();
    await tester.pump();
  });

  testWidgets('指针在轨道内移动时鱼眼中心平滑逼近', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(_messages(4)));

    final gesture = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await gesture.addPointer(location: Offset.zero);
    await tester.pump();
    await gesture.moveTo(_pointForEntry(tester, 0));
    await tester.pump(const Duration(milliseconds: 160));
    expect(_painter(tester).pointerIndex, closeTo(0, 0.05));

    await gesture.moveTo(_pointForEntry(tester, 3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final mid = _painter(tester).pointerIndex;
    expect(mid, greaterThan(0));
    expect(mid, lessThan(3));

    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_painter(tester).pointerIndex, closeTo(3, 0.02));
    await gesture.removePointer();
  });

  testWidgets('按住拖拽节流联动，松手做一次精确选择', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.app(_messages(4)));

    final gesture = await tester.startGesture(
      _pointForEntry(tester, 1),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    await gesture.moveBy(const Offset(0, 24));
    await tester.pump(const Duration(milliseconds: 10));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump(const Duration(milliseconds: 10));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.up();
    await tester.pump();

    expect(harness.engageCalls, 1);
    expect(harness.scrubbed.length, greaterThanOrEqualTo(2));
    expect(harness.scrubbed.length, lessThan(4));
    expect(harness.selected, hasLength(1));
  });

  testWidgets('导航条上触控板双指滑动与滚轮穿透给消息列表，方向与气泡区一致',
      (tester) async {
    final harness = _Harness();
    final messages = _messages(10);
    final byId = <String, Message>{for (final m in messages) m.id: m};
    final scrollController = ScrollController(initialScrollOffset: 400);
    addTearDown(scrollController.dispose);
    var bubbleTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 900,
            height: 600,
            child: Stack(
              children: [
                ListView.builder(
                  controller: scrollController,
                  reverse: true,
                  itemCount: 30,
                  itemBuilder: (_, i) => GestureDetector(
                    onTap: () => bubbleTaps++,
                    child: SizedBox(height: 80, child: Text('row $i')),
                  ),
                ),
                Positioned.fill(
                  child: ChatMessageMinimap(
                    messages: messages,
                    messageById: byId,
                    streamingIds: const <String>{},
                    contentListenable: harness.content,
                    streamingListenable: harness.streaming,
                    itemPositionsListener: harness.positions,
                    olderMessagesLoading: harness.loading,
                    hasMoreOlderMessages: harness.hasMore,
                    displayIndexMemo: harness.displayIndexMemo,
                    metadataRevision: 0,
                    channelId: 'channel-1',
                    onSelectEntry: harness.selected.add,
                    onScrubEntry: harness.scrubbed.add,
                    onEngageUserScrolledUp: () => harness.engageCalls++,
                    onLoadOlder: () => harness.loadOlderCalls++,
                    isAtBottom: (_) => false,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final railPoint = _pointForEntry(tester, 3);
    const bubblePoint = Offset(400, 300);

    // 悬停到导航条上，热区展开到 28px。
    final hover = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await hover.addPointer(location: Offset.zero);
    await tester.pump();
    await hover.moveTo(railPoint);
    await tester.pump(const Duration(milliseconds: 160));
    expect(find.byKey(_previewKey), findsOneWidget);

    Future<double> dispatchTrackpadPan(Offset position, double dy) async {
      final before = scrollController.offset;
      tester.binding.handlePointerEvent(
        PointerPanZoomStartEvent(pointer: 50, position: position),
      );
      tester.binding.handlePointerEvent(
        PointerPanZoomUpdateEvent(
          pointer: 50,
          position: position,
          pan: Offset(0, dy / 2),
          panDelta: Offset(0, dy / 2),
        ),
      );
      tester.binding.handlePointerEvent(
        PointerPanZoomUpdateEvent(
          pointer: 50,
          position: position,
          pan: Offset(0, dy),
          panDelta: Offset(0, dy / 2),
        ),
      );
      tester.binding.handlePointerEvent(
        PointerPanZoomEndEvent(pointer: 50, position: position),
      );
      await tester.pumpAndSettle();
      return scrollController.offset - before;
    }

    // 1. 触控板双指滑动：在导航条上与在气泡区上滚动方向完全一致，且不误触发导航条拖拽。
    final trackpadOnBubble = await dispatchTrackpadPan(bubblePoint, -120);
    scrollController.jumpTo(400);
    await tester.pump();
    final trackpadOnRail = await dispatchTrackpadPan(railPoint, -120);

    expect(trackpadOnBubble, isNot(0));
    expect(trackpadOnRail, closeTo(trackpadOnBubble, 0.01));
    expect(harness.scrubbed, isEmpty);
    expect(harness.selected, isEmpty);
    expect(harness.engageCalls, 0);

    // 2. 鼠标滚轮：在导航条上同样能穿透滚动，且与气泡区方向一致。
    Future<double> dispatchWheel(Offset position, double dy) async {
      final before = scrollController.offset;
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: position,
          scrollDelta: Offset(0, dy),
        ),
      );
      await tester.pumpAndSettle();
      return scrollController.offset - before;
    }

    scrollController.jumpTo(400);
    await tester.pump();
    final wheelOnBubble = await dispatchWheel(bubblePoint, 100);
    scrollController.jumpTo(400);
    await tester.pump();
    final wheelOnRail = await dispatchWheel(railPoint, 100);

    expect(wheelOnBubble, isNot(0));
    expect(wheelOnRail, closeTo(wheelOnBubble, 0.01));

    // 3. 点击展开后的导航条（覆盖气泡左边缘 x=22）仍只命中导航条，不透传点击到气泡。
    await tester.tapAt(Offset(22, railPoint.dy));
    await tester.pump();
    expect(harness.selected, hasLength(1));
    expect(bubbleTaps, 0);

    // 4. 鼠标按住左键拖拽导航条仍可正常 scrub 定位。
    harness.selected.clear();
    final drag = await tester.startGesture(
      railPoint,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await drag.moveBy(const Offset(0, 40));
    await tester.pump(const Duration(milliseconds: 60));
    await drag.up();
    await tester.pump();
    expect(harness.scrubbed, isNotEmpty);
    expect(harness.selected, hasLength(1));

    await hover.removePointer();
  });
}

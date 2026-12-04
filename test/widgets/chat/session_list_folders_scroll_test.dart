import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/controllers/chat_controller.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/channel.dart';
import 'package:shepaw/peer/services/hub_folded_sessions.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/widgets/chat/agent_session_folders.dart';
import 'package:shepaw/widgets/chat/folded_session_items.dart';
import 'package:shepaw/widgets/chat/session_list_panel.dart';
import 'package:shepaw/widgets/session_folders.dart';

/// 手风琴已换成横向胶囊栏：胶囊默认选「私聊」，点别的来源就把主体换成
/// 独立滚动列表。这组用例锁住显隐规则、只读提示、切回时的滚动位、批量选择
/// 模式下隐藏胶囊栏，以及无来源组时整条胶囊栏不渲染。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ChatController controller;

  setUp(() {
    FoldedFolderMemory.debugClear();
    controller = ChatController(
      agentId: 'agent-1',
      initialAgentName: 'Agent',
      getUserId: () => 'user-1',
      getUserName: () => 'User',
    );
  });

  tearDown(() => controller.dispose());

  /// 主机回 IDE / 终端两个非空来源组；点开任意一组还能回一页明细。
  /// 明细里不放下发的展示名以外的 id 字段，免得名称兜底去碰本机数据库。
  HubFoldedSessions foldersHost(
    StreamController<PeerControlEvent> bus, {
    Object? folders = const [
      {'kind': 'ide', 'count': 1, 'latest_title': 'Cursor'},
      {'kind': 'terminal', 'count': 3, 'latest_title': '跑测试'},
    ],
  }) =>
      HubFoldedSessions(
        events: bus.stream,
        send: (peerId, frame) async {
          final id = frame['request_id'];
          if (frame['folder'] != null) {
            bus.add(PeerControlEvent(peerId: peerId, data: {
              'type': 'agent_sessions_resp',
              'request_id': id,
              'agent_id': 'ra1',
              'folder': frame['folder'],
              'sessions': [
                {
                  'session_id': 'part-${frame['folder']}-1',
                  'title': '在 Cursor 里写代码',
                  'updated_at': 1,
                  'message_count': 2,
                  'origin': {
                    'kind': frame['folder'],
                    'host_name': 'MacBook Pro',
                  },
                },
              ],
              'cursor': '',
            }));
            return true;
          }
          bus.add(PeerControlEvent(peerId: peerId, data: {
            'type': 'agent_sessions_resp',
            'request_id': id,
            'agent_id': 'ra1',
            'sessions': [],
            'folders': folders,
          }));
          return true;
        },
      );

  Widget panel(
    HubFoldedSessions client,
    List<Channel> sessions, {
    ValueNotifier<int>? selectionModeRequest,
    ValueNotifier<bool>? selectionMode,
    String agentId = 'agent-1',
  }) {
    final request = selectionModeRequest ?? ValueNotifier<int>(0);
    return MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 320,
            height: 360,
            child: SessionListPanel(
              sessions: sessions,
              currentChannelId: 's0',
              controller: controller,
              agentId: agentId,
              onSwitchSession: (_) {},
              onBatchDelete: (_) {},
              listRefreshTick: ValueNotifier<int>(0),
              selectionModeRequest: request,
              selectionMode: selectionMode,
              foldersClient: client,
              foldersTarget: (peerId: 'p1', remoteAgentId: 'ra1'),
            ),
          ),
        ),
      ),
    );
  }

  /// 主机摘要 / 明细是异步回包：有界 pump 等它们，别 pumpAndSettle（加载中会
  /// 有转不完的 CircularProgressIndicator）。
  Future<void> pumpHost(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> pumpPanel(WidgetTester tester, Widget page) async {
    // 桌面宽度下「只读记录」提示会走桌面文案；这里只断言「只读记录」四字。
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(page);
    await pumpHost(tester);
  }

  List<Channel> sessions(int count) => [
        for (var i = 0; i < count; i++)
          Channel(id: 's$i', name: '会话 $i', type: 'dm', members: const []),
      ];

  /// 私聊列表的滚动位置；胶囊栏自己也有一个水平 Scrollable，别取错。
  double privateOffset(WidgetTester tester) => tester
      .state<ScrollableState>(find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      ))
      .position
      .pixels;

  testWidgets('有 IDE / 终端来源组：渲染胶囊栏，主体仍是私聊 CustomScrollView', (tester) async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);

    await pumpPanel(tester, panel(foldersHost(bus), sessions(5)));

    expect(find.byType(SessionFolderChipBar), findsOneWidget);
    expect(find.text('私聊'), findsOneWidget);
    expect(find.text('IDE'), findsOneWidget);
    expect(find.text('终端'), findsOneWidget);
    expect(find.byType(CustomScrollView), findsOneWidget);
    expect(find.byType(SliverPrototypeExtentList), findsOneWidget);
    // 没有旧的垂直折叠行。
    expect(find.text('引擎终端 · 3'), findsNothing);
  });

  testWidgets('点来源胶囊把私聊列表换成 SessionFolderItems 并显示只读提示', (tester) async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);

    await pumpPanel(tester, panel(foldersHost(bus), sessions(5)));
    await tester.tap(find.text('IDE'));
    await pumpHost(tester);

    expect(find.byType(SessionFolderItems), findsOneWidget);
    expect(find.byType(SliverPrototypeExtentList), findsNothing);
    expect(find.textContaining('只读记录'), findsOneWidget);
    expect(find.text('在 Cursor 里写代码'), findsOneWidget);
  });

  testWidgets('切回私聊胶囊后滚动偏移由 PageStorageKey 恢复', (tester) async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);

    await pumpPanel(tester, panel(foldersHost(bus), sessions(60)));
    expect(privateOffset(tester), 0);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await pumpHost(tester);
    final scrolled = privateOffset(tester);
    expect(scrolled, greaterThan(0));

    await tester.tap(find.text('IDE'));
    await pumpHost(tester);
    expect(find.byType(SessionFolderItems), findsOneWidget);

    await tester.tap(find.text('私聊'));
    await pumpHost(tester);
    expect(find.byType(SliverPrototypeExtentList), findsOneWidget);
    expect(privateOffset(tester), closeTo(scrolled, 1.0));
  });

  testWidgets('进入批量选择：胶囊栏隐藏，出现选择头与底部删除条', (tester) async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);
    final request = ValueNotifier<int>(0);
    final selectionMode = ValueNotifier<bool>(false);
    addTearDown(request.dispose);
    addTearDown(selectionMode.dispose);

    await pumpPanel(
      tester,
      panel(
        foldersHost(bus),
        sessions(3),
        selectionModeRequest: request,
        selectionMode: selectionMode,
      ),
    );
    expect(find.byType(SessionFolderChipBar), findsOneWidget);

    request.value++;
    await tester.pump();

    expect(selectionMode.value, isTrue);
    expect(find.byType(SessionFolderChipBar), findsNothing);
    expect(find.text('选择会话'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    expect(find.byType(SliverPrototypeExtentList), findsOneWidget);
  });

  testWidgets('没有来源组时不渲染胶囊栏', (tester) async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);

    await pumpPanel(
        tester, panel(foldersHost(bus, folders: const []), sessions(3)));

    expect(find.byType(SessionFolderChipBar), findsNothing);
    expect(find.text('私聊'), findsNothing);
    expect(find.byType(CustomScrollView), findsOneWidget);
    expect(find.byType(SliverPrototypeExtentList), findsOneWidget);
  });

  testWidgets('面板卸载后长命 selectionMode 复位，重建时不会卡在隐藏工具条', (tester) async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);
    final request = ValueNotifier<int>(0);
    final selectionMode = ValueNotifier<bool>(false);
    addTearDown(request.dispose);
    addTearDown(selectionMode.dispose);

    await pumpPanel(
      tester,
      panel(foldersHost(bus), sessions(3),
          selectionModeRequest: request, selectionMode: selectionMode),
    );
    request.value++;
    await tester.pump();
    expect(selectionMode.value, isTrue, reason: '已进入批量选择');

    // 取消固定 / 窗口缩到非桌面：面板子树被卸载，但页面级 notifier 还在。
    await tester
        .pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox.shrink())));
    await tester.pump();
    expect(selectionMode.value, isFalse,
        reason: '列表 dispose 必须退出批量选择，否则重新钉回面板时工具条一直隐藏');
    expect(tester.takeException(), isNull);
  });

  testWidgets('切换聊天对象时清掉勾选与批量选择态，不跨 Agent 删除', (tester) async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);
    final request = ValueNotifier<int>(0);
    final selectionMode = ValueNotifier<bool>(false);
    addTearDown(request.dispose);
    addTearDown(selectionMode.dispose);

    await pumpPanel(
      tester,
      panel(foldersHost(bus), sessions(3),
          selectionModeRequest: request,
          selectionMode: selectionMode,
          agentId: 'agent-1'),
    );
    request.value++;
    await tester.pump();
    expect(find.byIcon(Icons.delete_outline), findsOneWidget,
        reason: '批量选择底部删除条已出现');

    // 同一面板里换聊天对象：State 保留，didUpdateWidget 必须把旧名单的
    // 勾选集合和选择态一起清掉。
    await pumpPanel(
      tester,
      panel(foldersHost(bus), sessions(3),
          selectionModeRequest: request,
          selectionMode: selectionMode,
          agentId: 'agent-2'),
    );

    expect(selectionMode.value, isFalse);
    expect(find.text('选择会话'), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    expect(find.byType(Checkbox), findsNothing);
    expect(find.byType(SessionFolderChipBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

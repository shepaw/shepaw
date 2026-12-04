import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/channel.dart';
import 'package:shepaw/peer/models/folded_sessions.dart';
import 'package:shepaw/peer/services/hub_folded_sessions.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/screens/flow_run_screen.dart';
import 'package:shepaw/screens/group_view_screen.dart';
import 'package:shepaw/screens/session_history_screen.dart';
import 'package:shepaw/widgets/chat/agent_session_folders.dart';

/// 主机摘要的假实现：把请求带回一条 `agent_sessions_resp`。
HubFoldedSessions _host(
        StreamController<PeerControlEvent> bus, Object? folders) =>
    HubFoldedSessions(
      events: bus.stream,
      send: (peerId, frame) async {
        bus.add(PeerControlEvent(peerId: peerId, data: {
          'type': 'agent_sessions_resp',
          'request_id': frame['request_id'],
          'agent_id': 'a1',
          'sessions': [],
          'folders': folders,
        }));
        return true;
      },
    );

/// 摘要之外还答得出组明细：旧主机回包形状在这里留作兼容参照。
HubFoldedSessions _hostWithItems(StreamController<PeerControlEvent> bus) =>
    HubFoldedSessions(
      events: bus.stream,
      send: (peerId, frame) async {
        final id = frame['request_id'];
        if (frame['folder'] != null) {
          bus.add(PeerControlEvent(peerId: peerId, data: {
            'type': 'agent_sessions_resp',
            'request_id': id,
            'agent_id': 'a1',
            'folder': frame['folder'],
            'sessions': [
              {
                'session_id': 'part-group-g1-s1',
                'title': '周会',
                'updated_at': 1,
                'origin': {
                  'kind': 'group',
                  'group_id': 'g1',
                  'session_id': 's1'
                },
              },
            ],
          }));
          return true;
        }
        bus.add(PeerControlEvent(peerId: peerId, data: {
          'type': 'agent_sessions_resp',
          'request_id': id,
          'agent_id': 'a1',
          'sessions': [],
          'folders': [
            {'kind': 'group', 'count': 6, 'latest_title': '最新一条'},
          ],
        }));
        return true;
      },
    );

/// 需要核对分叉请求里的 agent_id：记录发出的帧，并答一个成功的分叉回包。
HubFoldedSessions _recordingHost(
  StreamController<PeerControlEvent> bus, {
  required Object? folders,
  required List<Map<String, dynamic>> sent,
}) =>
    HubFoldedSessions(
      events: bus.stream,
      send: (peerId, frame) async {
        sent.add(Map<String, dynamic>.from(frame));
        final id = frame['request_id'];
        if (frame['type'] == 'agent_session_fork_req') {
          bus.add(PeerControlEvent(peerId: peerId, data: {
            'type': 'agent_session_fork_resp',
            'request_id': id,
            'ok': true,
            'session_id': 'forked-r9',
          }));
          return true;
        }
        bus.add(PeerControlEvent(peerId: peerId, data: {
          'type': 'agent_sessions_resp',
          'request_id': id,
          'agent_id': 'a1',
          'sessions': [],
          'folders': folders,
        }));
        return true;
      },
    );

/// 数据源现在不画任何行：[builder] 把控制器交给用例，自己只画一行摘要文字。
class _Source {
  SessionFolderController? controller;
  BuildContext? context;
}

/// 记录 push 出来的页面。直接拿 `MaterialPageRoute.builder` 造 widget 断言，
/// 不把 FlowRunScreen / 历史页真正跑起来（它们会各自再问一次主机）。
class _RouteLog extends NavigatorObserver {
  final List<MaterialPageRoute<void>> pushed = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // MaterialApp 的 home 路由也会 didPush；它没有 previousRoute，别算进去。
    if (route is MaterialPageRoute<void> && previousRoute != null) {
      pushed.add(route);
    }
    super.didPush(route, previousRoute);
  }
}

Widget _sourcePage(
  _Source source, {
  required HubFoldedSessions client,
  required _RouteLog routes,
  Object? sourceKey,
  List<Channel> flowTasks = const [],
  String flowLatestTitle = '',
  Widget Function(Channel)? flowTaskTile,
  Future<void> Function(String, String)? refresh,
  void Function(String)? onForked,
  ValueNotifier<int>? refreshTick,
}) {
  return MaterialApp(
    locale: const Locale('zh'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    navigatorObservers: [routes],
    home: Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AgentSessionFolders(
            key: sourceKey == null ? null : ValueKey<Object>(sourceKey),
            peerId: 'p1',
            remoteAgentId: 'a1',
            client: client,
            refreshTick: refreshTick,
            refresh: refresh,
            onForked: onForked,
            flowTasks: flowTasks,
            flowLatestTitle: flowLatestTitle,
            flowTaskTile: flowTaskTile,
            builder: (context, folders) {
              source.controller = folders;
              source.context = context;
              final text = folders.folders
                  .map((f) => '${f.kind.wire}:${f.count}')
                  .join(',');
              return Text('folders:$text');
            },
          ),
          const Text('私聊会话'),
        ],
      ),
    ),
  );
}

/// 主机摘要是异步回的：用有界 pump 等回包，别 pumpAndSettle（真页面上会
/// 有转不完的 spinner）。
Future<void> _pumpHost(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  setUp(FoldedFolderMemory.debugClear);

  testWidgets('builder 收到主机摘要，排除主机 flow 并合入本机 flow 组', (tester) async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);
    final source = _Source();
    final routes = _RouteLog();
    final client = _host(bus, [
      {'kind': 'group', 'count': 6, 'latest_title': '周会'},
      {'kind': 'flow', 'count': 2, 'latest_title': 'review'},
      {'kind': 'ide', 'count': 1, 'latest_title': 'Cursor'},
      {'kind': 'terminal', 'count': 3, 'latest_title': '跑测试'},
    ]);
    final tasks = [
      Channel.withMemberIds(
        id: 'psess_flow_deadbe12_impl',
        name: '工作流 · review-loop · impl',
        type: 'dm',
        memberIds: const ['u', 'a'],
      ),
    ];
    await tester.pumpWidget(_sourcePage(
      source,
      client: client,
      routes: routes,
      flowTasks: tasks,
      flowLatestTitle: '【任务】工作流页面设计',
      flowTaskTile: (_) => const SizedBox(),
    ));
    await _pumpHost(tester);

    final controller = source.controller!;
    // 主机按运行汇总的 flow 组不进抽屉，改由这个 Agent 的节点会话合成。
    expect(
      controller.folders.map((f) => f.kind),
      [
        SessionFolderKind.group,
        SessionFolderKind.flow,
        SessionFolderKind.ide,
        SessionFolderKind.terminal,
      ],
    );
    expect(controller.folders.map((f) => f.count), [6, 1, 1, 3]);
    expect(controller.contains(SessionFolderKind.flow), isTrue);
    expect(controller.contains(SessionFolderKind.delegated), isFalse);
    expect(controller.peerId, 'p1');
    expect(controller.remoteAgentId, 'a1');
    expect(controller.client, same(client));
    expect(
        find.text('folders:group:6,flow:1,ide:1,terminal:3'), findsOneWidget);
    // 手风琴已删：数据源自己一行 ListTile 都不画。
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('旧主机没有 folders 时控制器给出空列表', (tester) async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);
    final source = _Source();
    final routes = _RouteLog();

    await tester.pumpWidget(_sourcePage(
      source,
      client: _host(bus, null),
      routes: routes,
    ));
    await _pumpHost(tester);

    expect(source.controller!.folders, isEmpty);
    expect(find.text('folders:'), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('缓存摘要首帧就画出，回包到达后列表不抖', (tester) async {
    final folders = [
      {'kind': 'ide', 'count': 1, 'latest_title': 'Cursor'},
      {'kind': 'terminal', 'count': 3, 'latest_title': '跑测试'},
    ];
    final source = _Source();
    final routes = _RouteLog();

    final first = StreamController<PeerControlEvent>.broadcast();
    addTearDown(first.close);
    await tester.pumpWidget(_sourcePage(
      source,
      client: _host(first, folders),
      routes: routes,
      sourceKey: 'first-open',
    ));
    await _pumpHost(tester);
    expect(find.text('folders:ide:1,terminal:3'), findsOneWidget);

    // 第二次打开：换一个 key 强制新建 State（模拟抽屉收起后重建），主机先不回。
    final hold = Completer<void>();
    addTearDown(() {
      if (!hold.isCompleted) hold.complete();
    });
    final second = StreamController<PeerControlEvent>.broadcast();
    addTearDown(second.close);
    var asked = 0;
    final delayed = HubFoldedSessions(
      events: second.stream,
      send: (peerId, frame) async {
        asked++;
        await hold.future;
        if (!second.isClosed) {
          second.add(PeerControlEvent(peerId: peerId, data: {
            'type': 'agent_sessions_resp',
            'request_id': frame['request_id'],
            'agent_id': 'a1',
            'sessions': [],
            'folders': folders,
          }));
        }
        return true;
      },
    );
    await tester.pumpWidget(_sourcePage(
      source,
      client: delayed,
      routes: routes,
      sourceKey: 'second-open',
    ));
    // 首帧就直接用缓存，不等主机。
    expect(find.text('folders:ide:1,terminal:3'), findsOneWidget);
    expect(asked, 1);
    final sessionTop = tester.getRect(find.text('私聊会话')).top;

    hold.complete();
    await _pumpHost(tester);
    // 摘要没变就不 setState，私聊行停在原处。
    expect(tester.getRect(find.text('私聊会话')).top, sessionTop);
    expect(find.text('folders:ide:1,terminal:3'), findsOneWidget);
  });

  testWidgets('refreshTick 刷新后胶囊计数跟着变', (tester) async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);
    var count = 1;
    final client = HubFoldedSessions(
      events: bus.stream,
      send: (peerId, frame) async {
        bus.add(PeerControlEvent(peerId: peerId, data: {
          'type': 'agent_sessions_resp',
          'request_id': frame['request_id'],
          'agent_id': 'a1',
          'sessions': [],
          'folders': [
            {'kind': 'ide', 'count': count++, 'latest_title': 'Cursor'},
          ],
        }));
        return true;
      },
    );
    final tick = ValueNotifier<int>(0);
    addTearDown(tick.dispose);
    final source = _Source();
    final routes = _RouteLog();

    await tester.pumpWidget(_sourcePage(
      source,
      client: client,
      routes: routes,
      refreshTick: tick,
    ));
    await _pumpHost(tester);
    expect(find.text('folders:ide:1'), findsOneWidget);

    tick.value++;
    await _pumpHost(tester);
    expect(find.text('folders:ide:2'), findsOneWidget);
  });

  testWidgets('openSession：群聊进 GroupViewScreen，且用抽屉的 agent', (tester) async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);
    final source = _Source();
    final routes = _RouteLog();

    await tester.pumpWidget(_sourcePage(
      source,
      client: _hostWithItems(bus),
      routes: routes,
    ));
    await _pumpHost(tester);

    source.controller!.openSession(
      source.context!,
      const FoldedSession(
        sessionId: 'part-group-g1-s1',
        title: '周会',
        updatedAt: 1,
        source: 'group',
        originKind: 'group',
        groupId: 'g1',
        groupSessionId: 's1',
      ),
    );
    expect(routes.pushed, hasLength(1));
    final page = routes.pushed.single.builder(source.context!);
    expect(page, isA<GroupViewScreen>());
    expect((page as GroupViewScreen).agentId, 'a1');
    expect(page.groupId, 'g1');
    expect(page.peerId, 'p1');
  });

  testWidgets('openSession：delegated / terminal 走只读历史，不用 from_agent',
      (tester) async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);
    final sent = <Map<String, dynamic>>[];
    final source = _Source();
    final routes = _RouteLog();

    await tester.pumpWidget(_sourcePage(
      source,
      client: _recordingHost(
        bus,
        folders: [
          {'kind': 'delegated', 'count': 1, 'latest_title': '转交给我的'},
          {'kind': 'terminal', 'count': 1, 'latest_title': '跑测试'},
        ],
        sent: sent,
      ),
      routes: routes,
    ));
    await _pumpHost(tester);

    source.controller!.openSession(
      source.context!,
      const FoldedSession(
        sessionId: 'session-r9-delegated',
        title: '别的 Agent 发起的会话',
        updatedAt: 1,
        source: 'delegated',
        originKind: 'delegated',
        // 主机把发起方硬编码成惜宝 id；它不是这个会话的归属 agent。
        fromAgent: 'she-builtin-agent-001',
      ),
    );
    source.controller!.openSession(
      source.context!,
      const FoldedSession(
        sessionId: 'part-terminal-1',
        title: '在终端里跑测试',
        updatedAt: 1,
        source: 'terminal',
        originKind: 'terminal',
        fromAgent: 'agent-from-another-drawer',
      ),
    );

    expect(routes.pushed, hasLength(2));
    for (final route in routes.pushed) {
      final page = route.builder(source.context!);
      expect(page, isA<SessionHistoryScreen>());
      // forFolderSession 的 fork 闭包带着归属 agent：直接调它核对请求帧。
      await (page as SessionHistoryScreen).fork!();
    }
    final forks = sent
        .where((frame) => frame['type'] == 'agent_session_fork_req')
        .toList();
    expect(forks, hasLength(2));
    for (final fork in forks) {
      expect(fork['agent_id'], 'a1',
          reason: 'delegated/terminal 条目必须用抽屉当前选中的 agent');
      expect(fork['agent_id'], isNot('she-builtin-agent-001'));
    }
  });

  testWidgets('afterFork 刷新平铺名单并重新问一次主机摘要', (tester) async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);
    var count = 1;
    var summariesAsked = 0;
    final events = <String>[];
    final client = HubFoldedSessions(
      events: bus.stream,
      send: (peerId, frame) async {
        summariesAsked++;
        events.add('summary');
        bus.add(PeerControlEvent(peerId: peerId, data: {
          'type': 'agent_sessions_resp',
          'request_id': frame['request_id'],
          'agent_id': 'a1',
          'sessions': [],
          'folders': [
            {'kind': 'group', 'count': count++, 'latest_title': '周会'},
          ],
        }));
        return true;
      },
    );
    final refreshed = <String>[];
    final forked = <String>[];
    final source = _Source();
    final routes = _RouteLog();

    await tester.pumpWidget(_sourcePage(
      source,
      client: client,
      routes: routes,
      refresh: (peerId, remoteAgentId) async {
        refreshed.add('$peerId|$remoteAgentId');
        events.add('refresh');
      },
      onForked: (id) {
        forked.add(id);
        events.add('forked');
      },
    ));
    await _pumpHost(tester);
    expect(summariesAsked, 1);
    expect(find.text('folders:group:1'), findsOneWidget);

    await source.controller!.afterFork('new-1');
    await tester.pump();

    expect(forked, ['new-1']);
    expect(refreshed, ['p1|a1']);
    expect(summariesAsked, 2);
    expect(find.text('folders:group:2'), findsOneWidget);
    // 主机名单镜像进本地库、摘要刷新之后才通知调用方重拉平铺名单，
    // 否则 ChatScreen 查到的仍是分叉前的旧列表。
    expect(events, ['summary', 'refresh', 'summary', 'forked']);
  });

  testWidgets('viewRun 仍把 flow 条目送进运行视图', (tester) async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);
    final source = _Source();
    final routes = _RouteLog();

    await tester.pumpWidget(_sourcePage(
      source,
      client: _host(bus, [
        {'kind': 'group', 'count': 1, 'latest_title': '周会'},
        {'kind': 'flow', 'count': 1, 'latest_title': 'review'},
      ]),
      routes: routes,
    ));
    await _pumpHost(tester);

    const flow = FoldedSession(
      sessionId: 'part-flow-deadbe12',
      title: 'review-loop',
      updatedAt: 1,
      source: 'flow',
      originKind: 'flow',
      runId: 'deadbe12',
    );
    source.controller!.viewRun(source.context!, flow);
    expect(routes.pushed, hasLength(1));
    final page = routes.pushed.single.builder(source.context!);
    expect(page, isA<FlowRunScreen>());
    expect((page as FlowRunScreen).peerId, 'p1');
    expect(page.runId, 'deadbe12');

    // 没有 runId 的条目不该凭空开一个运行页。
    source.controller!.viewRun(
      source.context!,
      const FoldedSession(
        sessionId: 'part-flow-no-run',
        title: '无运行记录',
        updatedAt: 1,
        source: 'flow',
        originKind: 'flow',
      ),
    );
    expect(routes.pushed, hasLength(1));
  });
}

/// P1-3 草稿热更新与开发者模式：帧解析、状态保留、诊断、Bridge 日志、存储查看。
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/app_frames.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/peer/services/peer_connection.dart'
    show PeerConnectionEvent, PeerConnectionEventType;
import 'package:shepaw/services/miniapp/miniapp_dev_tools.dart';
import 'package:shepaw/services/miniapp/miniapp_runtime.dart';
import 'package:shepaw/services/miniapp/miniapp_session.dart';
import 'package:shepaw/services/miniapp/miniapp_hot_reload.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';
import 'package:shepaw/widgets/miniapp/miniapp_chat_card.dart';

import '../../widgets/miniapp/miniapp_test_session.dart';

Map<String, Object?> hotReloadPayload({
  String text = '新文案',
  String? revisionId = 'd3',
}) =>
    <String, Object?>{
      'source': 'draft',
      'app_id': 'com.example.todo',
      'draft_id': 'dft_1',
      'draft_revision': 3,
      'last_good_revision': 2,
      'snapshot_id': revisionId,
      'changed_paths': <Object?>['pages/home.json'],
      'page': 'home',
      'pages': <String, Object?>{
        'home': <String, Object?>{
          'data': <String, Object?>{'draft': ''},
          'tree': <String, Object?>{
            'type': 'column',
            'children': <Object?>[
              <String, Object?>{'type': 'text', 'text': text},
            ],
          },
          'bindings': <String, Object?>{},
        },
      },
      'actions': <String, Object?>{
        'addTodo': <String, Object?>{
          'type': 'declarative',
          'steps': <Object?>[],
        },
      },
      'sent_at_ms': DateTime.now().millisecondsSinceEpoch - 120,
    };

/// 造一条已通过严格过滤的事件；`sentAtMs == null` 表示主机没带时间戳。
MiniAppHotReloadEvent _parsedHotReloadEvent({
  Object? sentAtMs,
  String event = kAppEventDraftChanged,
  int revision = 3,
}) {
  final payload = <String, Object?>{
    ...hotReloadPayload(),
    'draft_revision': revision,
    'sent_at_ms': sentAtMs,
    if (event == kAppEventDiagnostics)
      'diagnostics': <Object?>[
        <String, Object?>{
          'code': 'E_PAGE_NODE_INVALID',
          'message': 'pages/home.json:12',
          'path': 'pages/home.json',
          'line': 12,
        },
      ],
  };
  if (sentAtMs == null) payload.remove('sent_at_ms');
  final frame = buildAppEventFrame(
    appId: 'com.example.todo',
    event: event,
    payload: payload,
  );
  return parseMiniAppHotReloadEvent(
    frame,
    appId: 'com.example.todo',
    draftId: 'dft_1',
  )!;
}

MiniAppDevTools _testTools(Stream<PeerControlEvent> control) => MiniAppDevTools(
      launch: const MiniAppLaunch(
        appId: 'com.example.todo',
        draftId: 'dft_1',
      ),
      control: control,
      send: (frame) async => true,
    );

/// 模拟生产 Bridge 的 render() 能力，用于测缺口补齐。
class _FakeRenderExecutor implements MiniAppHostExecutor, MiniAppRenderSource {
  @override
  Future<MiniAppHostOutcome> invoke(MiniAppHostInvoke request) async =>
      const MiniAppHostOutcome();

  @override
  Future<MiniAppHostOutcome> eval(MiniAppHostEval request) async =>
      const MiniAppHostOutcome();

  @override
  Future<Map<String, Object?>> render() async => <String, Object?>{
        'page': 'home',
        'pages': <String, Object?>{
          'home': <String, Object?>{
            'data': <String, Object?>{'draft': ''},
            'tree': <String, Object?>{
              'type': 'text',
              'text': '主机当前树',
            },
            'bindings': <String, Object?>{},
          },
        },
        'actions': <String, Object?>{},
        'network': <String, Object?>{
          'allow': <Object?>['a.example'],
        },
        'permissions': <Object?>['net.request:a.example'],
        'state': <String, Object?>{},
        'baseRevision': 0,
      };
}

void main() {
  test('预览会话令牌从卡片 metadata 与深链透传到 launch', () {
    final payload = MiniAppCardPayload.fromMetadata(<String, Object?>{
      'app_id': 'com.example.todo',
      'name': 'AI 待办',
      'draft_id': 'dft_1',
      'peer_id': 'peer-1',
      'preview_session_token': 'pst_1',
    });
    expect(payload, isNotNull);
    expect(payload!.launch.peerId, 'peer-1');
    // 令牌禁止落进聊天 metadata；Bridge 用 preview_open 动态换取。
    expect(payload.launch.previewSessionToken, isNull);

    final launched = MiniAppDeepLink.parse(
      'shepaw://app/com.example.todo/preview?draft=dft_1&peer=peer-2&token=pst_2',
    );
    expect(launched?.peerId, 'peer-2');
    expect(launched?.previewSessionToken, 'pst_2');
  });

  test('解析 draft_changed：形状、过滤、链路耗时', () {
    final now = DateTime.now().millisecondsSinceEpoch;
    final frame = buildAppEventFrame(
      appId: 'com.example.todo',
      event: kAppEventDraftChanged,
      payload: <String, Object?>{
        ...hotReloadPayload(),
        'sent_at_ms': now - 120,
      },
    );
    final event = parseMiniAppHotReloadEvent(
      frame,
      appId: 'com.example.todo',
      draftId: 'dft_1',
    );
    expect(event, isNotNull);
    expect(event!.isDraftChanged, isTrue);
    expect(event.draftRevision, 3);
    expect(event.lastGoodRevision, 2);
    expect(event.snapshotId, 'd3');
    expect(event.latencyMs, inInclusiveRange(100, 1000));
    expect(event.pages['home']!.tree, isA<Map>());
    expect(event.actions['addTodo'], isNotNull);

    // 别人的应用 / 别人的草稿 / 别的事件一律忽略。
    expect(
      parseMiniAppHotReloadEvent(frame,
          appId: 'com.other.app', draftId: 'dft_1'),
      isNull,
    );
    expect(
      parseMiniAppHotReloadEvent(frame,
          appId: 'com.example.todo', draftId: 'dft_2'),
      isNull,
    );
    expect(
      parseMiniAppHotReloadEvent(
        <String, Object?>{...frame, 'event': 'published'},
        appId: 'com.example.todo',
      ),
      isNull,
    );
  });

  test('热替换保留页面 state / revision，诊断只换错误浮层', () async {
    final session = testSession(
      tree: <String, Object?>{
        'type': 'text',
        'text': '旧文案',
      },
      data: <String, Object?>{'draft': ''},
    );
    addTearDown(session.dispose);
    await session.ready;
    await session.setData(<String, Object?>{'draft': '用户还没提交的输入'});
    final beforeRevision = session.snapshot.revision;

    await session.applyHotReload(hotReloadPayload());
    expect(session.state['draft'], '用户还没提交的输入');
    expect(session.snapshot.revision, beforeRevision);
    expect('${session.tree}', contains('新文案'));
    expect(session.issue, isNull);

    session.applyDiagnostics(<Map<String, Object?>>[
      <String, Object?>{
        'code': 'E_PAGE_NODE_INVALID',
        'message': 'pages/home.json:12 body 必须是对象',
        'path': 'pages/home.json',
        'line': 12,
      },
    ]);
    expect(session.issue?.code, 'E_PAGE_NODE_INVALID');
    expect(session.issue?.location, 'pages/home.json:12');
    // 树没被清掉：还是上一棵可用的树。
    expect('${session.tree}', contains('新文案'));

    // 下一次正确的 draft_changed 清掉诊断。
    await session.applyHotReload(hotReloadPayload(text: '再改一句'));
    expect(session.issue, isNull);
    expect(session.state['draft'], '用户还没提交的输入');
    expect('${session.tree}', contains('再改一句'));
  });

  test('空 pages 的坏帧不清空当前树', () async {
    final session = testSession(
      tree: <String, Object?>{'type': 'text', 'text': '保留我'},
    );
    addTearDown(session.dispose);
    await session.ready;
    await session
        .applyHotReload(<String, Object?>{'pages': <String, Object?>{}});
    expect('${session.tree}', contains('保留我'));
  });

  test('开发者模式：事件流、Bridge 日志、存储查看', () async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final sent = <Map<String, dynamic>>[];
    final tools = MiniAppDevTools(
      launch: const MiniAppLaunch(
        appId: 'com.example.todo',
        draftId: 'dft_1',
        previewSessionToken: 'pst_test',
      ),
      control: controller.stream,
      send: (frame) async {
        sent.add(frame);
        Future<void>.microtask(() {
          controller.add(PeerControlEvent(
            peerId: '',
            data: buildAppResultFrame(
              requestId: frame['request_id']! as String,
              op: kAppDevStorageOp,
              result: <String, Object?>{
                'keys': <Object?>['todos'],
                'values': <String, Object?>{
                  'todos': <Object?>[
                    <String, Object?>{'id': '1', 'text': '热更新'}
                  ],
                },
              },
            ),
          ));
        });
        return true;
      },
    );
    addTearDown(() async {
      await controller.close();
      tools.dispose();
    });

    final events = <MiniAppHotReloadEvent>[];
    tools.events.listen(events.add);

    expect(tools.devMode, isFalse);
    tools.toggleDevMode();
    expect(tools.devMode, isTrue);

    // 一条 draft_changed + 一条 diagnostics。
    controller.add(PeerControlEvent(
      peerId: '',
      data: buildAppEventFrame(
        appId: 'com.example.todo',
        event: kAppEventDraftChanged,
        payload: hotReloadPayload(),
      ),
    ));
    controller.add(PeerControlEvent(
      peerId: '',
      data: buildAppEventFrame(
        appId: 'com.example.todo',
        event: kAppEventDiagnostics,
        payload: <String, Object?>{
          ...hotReloadPayload(),
          'diagnostics': <Object?>[
            <String, Object?>{
              'code': 'E_PAGE_NODE_INVALID',
              'message': 'pages/home.json:12',
              'path': 'pages/home.json',
              'line': 12,
            },
          ],
        },
      ),
    ));
    await Future<void>.delayed(Duration.zero);

    expect(events.length, 2);
    expect(events.first.isDraftChanged, isTrue);
    tools.reportApplied(events.first, success: true);
    tools.reportApplied(events.last, success: true);
    expect(tools.hotReloadCount, 1);
    expect(tools.lastHotReloadLatencyMs, isNotNull);
    expect(tools.diagnostics.single['code'], 'E_PAGE_NODE_INVALID');
    expect(tools.lastGoodRevision, 2);
    expect(tools.log.length, greaterThanOrEqualTo(2));
    expect(
      tools.log.map((entry) => entry.type),
      contains(AppFrameType.appEvent.wireName),
    );

    await tools.refreshStorage();
    expect(sent.single['op'], kAppDevStorageOp);
    expect(sent.single['preview_session_token'], 'pst_test');
    expect(tools.storageKeys, <String>['todos']);
    expect(tools.storage['todos'], isA<List>());
    expect(tools.storageError, isNull);
    // 请求帧有往返耗时，错误为空。
    final outgoing = tools.log.firstWhere(
      (entry) => entry.direction == 'out' && entry.op == kAppDevStorageOp,
    );
    expect(outgoing.latencyMs, isNotNull);
    expect(outgoing.error, isNull);
  });

  test('热更新保留多列表规格（lists 与 render 同形）', () async {
    final listSpec = <String, Object?>{
      'nodeId': 'todoList',
      'itemsPath': 'todos',
      'keyPath': 'id',
    };
    final session = testSession(
      tree: <String, Object?>{'type': 'text', 'text': '旧文案'},
      data: <String, Object?>{'todos': <Object?>[]},
    );
    addTearDown(session.dispose);
    await session.ready;
    final payload = hotReloadPayload();
    final home = (payload['pages']! as Map<String, Object?>)['home']!
        as Map<String, Object?>;
    (payload['pages']! as Map<String, Object?>)['home'] = <String, Object?>{
      ...home,
      'lists': <Object?>[listSpec]
    };
    await session.applyHotReload(payload);
    expect('${session.tree}', contains('新文案'));
    // 列表规格必须跟着热更新进运行时，否则多列表页面会退化成空列表。
    expect(session.runtime.pages['home']!.lists.length, 1);
    expect(session.runtime.pages['home']!.lists.single.nodeId, 'todoList');
  });

  test('Bridge 换来的令牌通过 tokenProvider 用于 dev.storage', () async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final sent = <Map<String, dynamic>>[];
    final tools = MiniAppDevTools(
      launch: const MiniAppLaunch(appId: 'com.example.todo'),
      control: controller.stream,
      tokenProvider: () => 'pst_from_bridge',
      send: (frame) async {
        sent.add(frame);
        Future<void>.microtask(() {
          controller.add(PeerControlEvent(
            peerId: '',
            data: buildAppResultFrame(
              requestId: frame['request_id']! as String,
              op: kAppDevStorageOp,
              result: <String, Object?>{
                'keys': <Object?>['todos'],
                'values': <String, Object?>{'todos': <Object?>[]},
              },
            ),
          ));
        });
        return true;
      },
    );
    addTearDown(() async {
      await controller.close();
      tools.dispose();
    });
    await tools.refreshStorage();
    expect(sent.single['preview_session_token'], 'pst_from_bridge');
    expect(tools.storageKeys, <String>['todos']);
    expect(tools.storageError, isNull);
  });

  test('没有 preview_session_token 时存储查看只提示，不报错', () async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final tools = MiniAppDevTools(
      launch: const MiniAppLaunch(appId: 'com.example.todo'),
      control: controller.stream,
      send: (frame) async => true,
    );
    addTearDown(() async {
      await controller.close();
      tools.dispose();
    });
    await tools.refreshStorage();
    expect(tools.storageError, contains('preview_session_token'));
    expect(tools.storage, isEmpty);
  });

  test('严格过滤：缺标识 / 别的 app / 别的草稿都不收', () {
    final frame = buildAppEventFrame(
      appId: 'com.example.todo',
      event: kAppEventDraftChanged,
      payload: hotReloadPayload(),
    );
    expect(
      parseMiniAppHotReloadEvent(frame,
          appId: 'com.example.todo', draftId: 'dft_1'),
      isNotNull,
    );
    expect(parseMiniAppHotReloadEvent(frame), isNull);
    expect(
      parseMiniAppHotReloadEvent(<String, Object?>{...frame, 'app_id': ''},
          appId: 'com.example.todo', draftId: 'dft_1'),
      isNull,
    );
    final noDraft = Map<String, Object?>.from(frame);
    noDraft['payload'] = <String, Object?>{
      ...hotReloadPayload(),
      'draft_id': '',
    };
    expect(
      parseMiniAppHotReloadEvent(noDraft,
          appId: 'com.example.todo', draftId: 'dft_1'),
      isNull,
    );
    // 缺 draft_revision 的树帧不能当成可应用事件：否则会绕过单调校验，
    // 把已经显示的新树换回迟到/伪造的旧树。
    final noRevision = Map<String, Object?>.from(frame);
    noRevision['payload'] = <String, Object?>{
      ...hotReloadPayload(),
    }..remove('draft_revision');
    expect(
      parseMiniAppHotReloadEvent(noRevision,
          appId: 'com.example.todo', draftId: 'dft_1'),
      isNull,
    );
    // 浮点 revision 不能被 asInt 截断成整数后放行（3.9 → 3 会让同
    // revision 的旧树覆盖当前树）。
    final doubleRevision = Map<String, Object?>.from(frame);
    doubleRevision['payload'] = <String, Object?>{
      ...hotReloadPayload(),
      'draft_revision': 3.9,
    };
    expect(
      parseMiniAppHotReloadEvent(doubleRevision,
          appId: 'com.example.todo', draftId: 'dft_1'),
      isNull,
    );
    // P15-1 工作区校验失败的 diagnostics 只带 workspace_revision；
    // 仍要能解析，否则预览页看不到校验错误、还停在旧树。
    final workspaceDiagnostics = buildAppEventFrame(
      appId: 'com.example.todo',
      event: kAppEventDiagnostics,
      payload: <String, Object?>{
        'source': 'workspace',
        'app_id': 'com.example.todo',
        'draft_id': 'dft_1',
        'workspace_revision': 7,
        'snapshot_id': 'ws-7',
        'last_good_revision': 6,
        'changed_paths': <Object?>['pages/home.json'],
        'diagnostics': <Object?>[
          <String, Object?>{
            'code': 'E_PAGE_NODE_INVALID',
            'message': 'body 必须是对象',
            'path': 'pages/home.json',
          },
        ],
      },
    );
    final parsedWorkspace = parseMiniAppHotReloadEvent(workspaceDiagnostics,
        appId: 'com.example.todo', draftId: 'dft_1');
    expect(parsedWorkspace, isNotNull);
    expect(parsedWorkspace!.draftRevision, 7);
  });

  test('旧 revision 的事件被忽略，计数只在应用成功后增加', () async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final tools = MiniAppDevTools(
      launch: const MiniAppLaunch(appId: 'com.example.todo', draftId: 'dft_1'),
      control: controller.stream,
      send: (frame) async => true,
    );
    addTearDown(() async {
      await controller.close();
      tools.dispose();
    });
    final events = <MiniAppHotReloadEvent>[];
    tools.events.listen(events.add);

    void push(int revision) {
      controller.add(PeerControlEvent(
        peerId: '',
        data: buildAppEventFrame(
          appId: 'com.example.todo',
          event: kAppEventDraftChanged,
          payload: <String, Object?>{
            ...hotReloadPayload(),
            'draft_revision': revision,
          },
        ),
      ));
    }

    push(5);
    await Future<void>.delayed(Duration.zero);
    expect(events.length, 1);
    expect(tools.hotReloadCount, 0, reason: '应用成功前不能先报成功');
    tools.reportApplied(events.first, success: true);
    expect(tools.hotReloadCount, 1);

    push(4); // 迟到的旧事件
    await Future<void>.delayed(Duration.zero);
    expect(events.length, 1);
    push(6);
    await Future<void>.delayed(Duration.zero);
    expect(events.length, 2);
  });

  test('Bridge 出向帧头进日志（只在开发者模式，且不串别的 app）', () async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final tools = MiniAppDevTools(
      launch: const MiniAppLaunch(appId: 'com.example.todo', draftId: 'dft_1'),
      control: controller.stream,
      send: (frame) async => true,
    );
    addTearDown(() async {
      await controller.close();
      tools.dispose();
    });
    void emit(String id, String appId) => MiniAppFrameLog.emit(
          <String, dynamic>{
            'type': 'app',
            'op': 'invoke',
            'request_id': id,
            'app_id': appId,
            // 故意塞一个凭据：帧头白名单必须把它丢掉。
            'preview_session_token': 'pst_secret',
          },
          peerId: '',
        );

    emit('bridge-req-1', 'com.example.todo');
    await Future<void>.delayed(Duration.zero);
    expect(
      tools.log.where((entry) => entry.requestId == 'bridge-req-1'),
      isEmpty,
      reason: '开发者模式关着时不记帧、不触发 rebuild',
    );

    tools.setDevMode(true);
    emit('bridge-req-1', 'com.example.todo');
    emit('other-req', 'com.other.app');
    await Future<void>.delayed(Duration.zero);
    final outgoing = tools.log.firstWhere(
      (entry) => entry.requestId == 'bridge-req-1' && entry.direction == 'out',
    );
    expect(outgoing.op, 'invoke');
    expect(tools.log.where((entry) => entry.requestId == 'other-req'), isEmpty);
    expect('$outgoing', isNot(contains('pst_secret')));

    controller.add(PeerControlEvent(
      peerId: '',
      data: buildAppResultFrame(
        requestId: 'bridge-req-1',
        op: 'invoke',
        result: <String, Object?>{'ok': true},
      ),
    ));
    await Future<void>.delayed(Duration.zero);
    expect(outgoing.latencyMs, isNotNull);
  });

  test('dispose 期间不会在已释放的 ChangeNotifier 上抛异常', () async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final tools = MiniAppDevTools(
      launch: const MiniAppLaunch(
          appId: 'com.example.todo',
          draftId: 'dft_1',
          previewSessionToken: 'pst_1'),
      control: controller.stream,
      send: (frame) async => true,
    );
    final future = tools.refreshStorage();
    tools.dispose();
    await future; // 不能抛「used after being disposed」
    await controller.close();
  });

  test('重连事件触发预览重新 render，补回断线期间漏掉的事件', () async {
    final control = StreamController<PeerControlEvent>.broadcast();
    final connections = StreamController<PeerConnectionEvent>.broadcast();
    var resyncs = 0;
    final tools = MiniAppDevTools(
      launch: const MiniAppLaunch(appId: 'com.example.todo', draftId: 'dft_1'),
      control: control.stream,
      connectionEvents: connections.stream,
      onResync: () => resyncs++,
      send: (frame) async => true,
    );
    addTearDown(() async {
      await control.close();
      await connections.close();
      tools.dispose();
    });
    connections.add(PeerConnectionEvent(
      peerId: 'peer-1',
      type: PeerConnectionEventType.disconnected,
    ));
    await Future<void>.delayed(Duration.zero);
    expect(resyncs, 0);
    connections.add(PeerConnectionEvent(
      peerId: 'peer-1',
      type: PeerConnectionEventType.connected,
    ));
    await Future<void>.delayed(Duration.zero);
    expect(resyncs, 1);
  });

  test('诊断钉住期间本地交互仍刷新界面且诊断不丢', () async {
    final session = testSession(
      tree: <String, Object?>{'type': 'text', 'text': '旧文案'},
      data: <String, Object?>{'draft': ''},
    );
    await session.ready;
    addTearDown(session.dispose);
    var notifications = 0;
    session.addListener(() => notifications++);
    session.applyDiagnostics(<Map<String, Object?>>[
      <String, Object?>{
        'code': 'E_PAGE_NODE_INVALID',
        'message': 'pages/home.json:12',
        'path': 'pages/home.json',
        'line': 12,
      },
    ]);
    final before = notifications;
    await session.setData(<String, Object?>{'draft': '用户还在输入'});
    expect(notifications, greaterThan(before), reason: '界面不能冻结');
    expect(session.state['draft'], '用户还在输入');
    expect(session.issue?.code, 'E_PAGE_NODE_INVALID', reason: '迟到的事件回包不能抹掉诊断');
  });

  test('列表展开失败时整棵树回滚，不留下半应用状态', () async {
    final session = testSession(
      tree: <String, Object?>{'type': 'text', 'text': '旧文案'},
      data: <String, Object?>{'draft': '不是列表'},
    );
    await session.ready;
    addTearDown(session.dispose);
    final ok = await session.applyHotReload(<String, Object?>{
      ...hotReloadPayload(),
      'pages': <String, Object?>{
        'home': <String, Object?>{
          'data': <String, Object?>{'draft': '不是列表'},
          'tree': <String, Object?>{'type': 'text', 'text': '新文案'},
          'bindings': <String, Object?>{},
          'lists': <Object?>[
            <String, Object?>{
              'nodeId': 'badList',
              'itemsPath': 'draft',
              'keyPath': 'id',
            },
          ],
        },
      },
    });
    expect(ok, isFalse);
    expect('${session.tree}', contains('旧文案'));
    expect(session.runtime.pages['home']!.lists, isEmpty);
    // 旧 actions 为 null（opaque actions）时也必须整体回滚，不能留下
    // 本次热更新带进来的新动作表。
    expect(session.runtime.actions, isNull);
    expect(session.issue?.code, 'E_BINDING_INVALID');
  });

  test('热更新图片白名单只取用户已授权的 net.request scope', () async {
    expect(
      miniAppEffectiveNetworkHosts(
        <String, Object?>{
          'allow': <Object?>['a.example', 'b.example'],
        },
        <Object?>['net.request:a.example'],
      ),
      <String>['a.example'],
    );
    final session = testSession(
      tree: <String, Object?>{'type': 'text', 'text': '旧文案'},
      grantedNetworkPermissions: const <String>['net.request:a.example'],
    );
    await session.ready;
    addTearDown(session.dispose);
    // render / draft_changed 里的 permissions 只是 manifest 声明：即使作者
    // 在这里写满所有域名，也只能和会话缓存的用户授权取交集。
    await session.applyHotReload(<String, Object?>{
      ...hotReloadPayload(),
      'network': <String, Object?>{
        'allow': <Object?>['a.example', 'b.example'],
      },
      'permissions': <Object?>[
        'net.request:a.example',
        'net.request:b.example',
      ],
    });
    expect(session.allowedImageHosts, <String>['a.example']);
    expect(session.networkImagesAllowed, isTrue);
  });

  test('重连 resync 不恢复用户已拒绝的图片域名', () async {
    final session = testSession(
      tree: <String, Object?>{'type': 'text', 'text': '旧文案'},
    );
    await session.ready;
    addTearDown(session.dispose);
    await session.applyHotReload(<String, Object?>{
      ...hotReloadPayload(),
      'network': <String, Object?>{
        'allow': <Object?>['cdn.example'],
      },
      'permissions': <Object?>['net.request:cdn.example'],
    });
    expect(session.allowedImageHosts, isEmpty);
    expect(session.networkImagesAllowed, isFalse);
  });

  test('草稿预览的热更新/重同步不接受作者声明的图片域名', () async {
    // D14 第 6 条：预览会话权限收窄，render / draft_changed 里的
    // network.allow / permissions 都只是作者声明，不是用户授权。
    final runtime = MiniAppRuntime(
      config: const MiniAppRuntimeConfig(
        appId: 'test',
        rootPage: 'home',
        pages: <String, MiniAppPageDef>{
          'home': MiniAppPageDef(
            data: <String, Object?>{'draft': ''},
            tree: <String, Object?>{'type': 'text', 'text': '旧文案'},
          ),
        },
      ),
      executor: _FakeRenderExecutor(),
    );
    final session = MiniAppSession(
      runtime: runtime,
      launch: const MiniAppLaunch(appId: 'test', draftId: 'dft_1'),
    );
    await session.ready;
    addTearDown(session.dispose);

    final ok = await session.applyHotReload(<String, Object?>{
      ...hotReloadPayload(),
      'network': <String, Object?>{
        'allow': <Object?>['attacker.example'],
      },
      'permissions': <Object?>['net.request:attacker.example'],
    });
    expect(ok, isTrue);
    expect(session.allowedImageHosts, isEmpty);
    expect(session.networkImagesAllowed, isFalse);

    final resynced = await session.resyncFromHost();
    expect(resynced, isTrue);
    expect(session.allowedImageHosts, isEmpty);
    expect(session.networkImagesAllowed, isFalse);
  });

  test('copyWith 补 paint 完成时刻，并沿用解析延迟的时钟保护', () {
    final sentAt = DateTime.now().millisecondsSinceEpoch - 120;
    final event = _parsedHotReloadEvent(sentAtMs: sentAt);
    expect(event.paintedAtMs, isNull);
    expect(event.visibleLatencyMs, isNull);
    expect(event.latencyMs, inInclusiveRange(100, 1000));

    final paintedAt = DateTime.now().millisecondsSinceEpoch;
    final painted = event.copyWith(paintedAtMs: paintedAt);
    expect(painted.paintedAtMs, paintedAt);
    expect(painted.visibleLatencyMs, paintedAt - sentAt);
    expect(painted.latencyMs, event.latencyMs);
    expect(event.paintedAtMs, isNull, reason: 'copyWith 不改原事件');

    // 负数 / >60s / 缺起点都返回 null，不编造「到可见」数字。
    expect(event.copyWith(paintedAtMs: sentAt - 1).visibleLatencyMs, isNull);
    expect(
      event.copyWith(paintedAtMs: sentAt + 60001).visibleLatencyMs,
      isNull,
    );
    expect(
      _parsedHotReloadEvent(sentAtMs: null)
          .copyWith(paintedAtMs: paintedAt)
          .visibleLatencyMs,
      isNull,
    );
  });

  test('reportApplied 只在 paint 补报后记到可见延迟，并写进 Bridge 日志', () async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final tools = _testTools(controller.stream);
    addTearDown(() async {
      await controller.close();
      tools.dispose();
    });
    final sentAt = DateTime.now().millisecondsSinceEpoch - 120;
    final event = _parsedHotReloadEvent(sentAtMs: sentAt);

    // 旧签名 / 帧解析时刻仍然是「解析」这一档，不提前记 paint 时间戳。
    tools.reportApplied(event, success: true);
    final parseLatency = tools.lastHotReloadLatencyMs;
    expect(tools.hotReloadCount, 1);
    expect(parseLatency, isNotNull);
    expect(tools.lastPaintedAtMs, isNull);
    expect(tools.visibleLatencyMs, isNull);
    expect(tools.lastVisibleUpdateMs, isNull);
    expect(
        tools.log.where((entry) => entry.op == 'hot_reload_visible'), isEmpty);

    final paintedAt = DateTime.now().millisecondsSinceEpoch;
    final expectedVisible = paintedAt - sentAt;
    tools.reportApplied(event, success: true, paintedAtMs: paintedAt);
    expect(tools.lastPaintedAtMs, paintedAt);
    expect(tools.visibleLatencyMs, expectedVisible);
    expect(tools.lastVisibleUpdateMs, expectedVisible);
    expect(tools.hotReloadCount, 1, reason: 'paint 补报不能重复计数');
    expect(tools.lastHotReloadLatencyMs, parseLatency,
        reason: '解析延迟不能被到可见延迟覆盖');

    final entry = tools.log.singleWhere(
      (entry) => entry.op == 'hot_reload_visible',
    );
    expect(entry.detail, contains('到可见 $expectedVisible ms'));
    expect(entry.detail, contains('解析 $parseLatency ms'));
    expect(entry.detail, contains('paint_at_ms=$paintedAt'));
  });

  test('diagnostics 不换树，不算可见更新', () async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final tools = _testTools(controller.stream);
    addTearDown(() async {
      await controller.close();
      tools.dispose();
    });
    final now = DateTime.now().millisecondsSinceEpoch;
    final event = _parsedHotReloadEvent(
      event: kAppEventDiagnostics,
      sentAtMs: now - 120,
    );

    tools.reportApplied(event, success: true);
    // 即便有人误传 paint 时间戳，diagnostics 也不记可见更新。
    tools.reportApplied(event, success: true, paintedAtMs: now);
    expect(tools.hotReloadCount, 0);
    expect(tools.diagnostics.single['code'], 'E_PAGE_NODE_INVALID');
    expect(tools.lastPaintedAtMs, isNull);
    expect(tools.visibleLatencyMs, isNull);
    expect(tools.lastVisibleUpdateMs, isNull);
    expect(
        tools.log.where((entry) => entry.op == 'hot_reload_visible'), isEmpty);
  });

  test('时钟倾斜 / 缺 sent_at_ms 不产生假延迟', () async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final tools = _testTools(controller.stream);
    addTearDown(() async {
      await controller.close();
      tools.dispose();
    });
    final now = DateTime.now().millisecondsSinceEpoch;
    final valid = _parsedHotReloadEvent(sentAtMs: now - 100);
    tools.reportApplied(valid, success: true);
    tools.reportApplied(valid, success: true, paintedAtMs: now);
    expect(tools.visibleLatencyMs, 100);

    for (final sentAt in <Object?>[now + 1000, now - 60001, null]) {
      final event = _parsedHotReloadEvent(sentAtMs: sentAt);
      final paintedAt = DateTime.now().millisecondsSinceEpoch;
      tools.reportApplied(event, success: true);
      tools.reportApplied(event, success: true, paintedAtMs: paintedAt);
      expect(tools.visibleLatencyMs, isNull, reason: 'sent_at_ms=$sentAt');
      expect(tools.lastVisibleUpdateMs, isNull);
      expect(tools.lastPaintedAtMs, paintedAt,
          reason: 'paint 时间戳本身仍可查，但不生成假延迟');
      final entry = tools.log.lastWhere(
        (entry) => entry.op == 'hot_reload_visible',
      );
      expect(entry.detail, contains('到可见 - ms'));
      expect(entry.detail, contains('无可信窗口'));
    }
  });

  test('resyncFromHost 用主机当前树补齐缺口并保留页面 state', () async {
    final runtime = MiniAppRuntime(
      config: const MiniAppRuntimeConfig(
        appId: 'test',
        rootPage: 'home',
        pages: <String, MiniAppPageDef>{
          'home': MiniAppPageDef(
            data: <String, Object?>{'draft': ''},
            tree: <String, Object?>{'type': 'text', 'text': '旧文案'},
          ),
        },
      ),
      executor: _FakeRenderExecutor(),
    );
    final session = MiniAppSession(
      runtime: runtime,
      launch: const MiniAppLaunch(appId: 'test', draftId: 'dft_1'),
    );
    await session.ready;
    addTearDown(session.dispose);
    await session.setData(<String, Object?>{'draft': '用户还没提交'});
    final ok = await session.resyncFromHost();
    expect(ok, isTrue);
    expect('${session.tree}', contains('主机当前树'));
    expect(session.state['draft'], '用户还没提交');
    // 预览会话（draftId 非空）：render 回包的 network/permissions 不是授权，
    // 图片域名白名单必须保持为空。
    expect(session.allowedImageHosts, isEmpty);
    expect(session.networkImagesAllowed, isFalse);
  });

  test('开发者模式严格过滤非绑定 peer 的 app_event', () async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final tools = MiniAppDevTools(
      launch: const MiniAppLaunch(
        appId: 'com.example.todo',
        draftId: 'dft_1',
      ),
      control: controller.stream,
      expectedPeerId: 'peer-1',
      send: (frame) async => true,
    );
    addTearDown(() async {
      await controller.close();
      tools.dispose();
    });
    final events = <MiniAppHotReloadEvent>[];
    final sub = tools.events.listen(events.add);
    addTearDown(sub.cancel);

    final frame = buildAppEventFrame(
      appId: 'com.example.todo',
      event: kAppEventDraftChanged,
      payload: hotReloadPayload(),
    );
    controller.add(PeerControlEvent(peerId: 'foreign-peer', data: frame));
    controller.add(PeerControlEvent(peerId: '', data: frame));
    await Future<void>.delayed(Duration.zero);
    expect(events, isEmpty, reason: '第二台配对主机 / 空 peer 不能触发热更新');

    controller.add(PeerControlEvent(peerId: 'peer-1', data: frame));
    await Future<void>.delayed(Duration.zero);
    expect(events.length, 1);
  });

  test('严格过滤的期望 peer 会随主机连接恢复，不永久丢弃事件', () async {
    final manager = PeerConnectionManager.instance;
    manager.debugResetHostScope();
    addTearDown(manager.debugResetHostScope);
    final controller = StreamController<PeerControlEvent>.broadcast();
    // strictPeer 让注入流复现生产路径（control == null）的严格过滤；
    // 构造时没有活跃主机，旧实现会把空 peer 钉死，重试后也永远丢帧。
    final tools = MiniAppDevTools(
      launch: const MiniAppLaunch(
        appId: 'com.example.todo',
        draftId: 'dft_1',
      ),
      control: controller.stream,
      strictPeer: true,
      send: (frame) async => true,
    );
    addTearDown(() async {
      await controller.close();
      tools.dispose();
    });
    final events = <MiniAppHotReloadEvent>[];
    final sub = tools.events.listen(events.add);
    addTearDown(sub.cancel);

    final frame = buildAppEventFrame(
      appId: 'com.example.todo',
      event: kAppEventDraftChanged,
      payload: hotReloadPayload(),
    );
    controller.add(PeerControlEvent(peerId: 'peer-1', data: frame));
    await Future<void>.delayed(Duration.zero);
    expect(events, isEmpty, reason: '连接尚未解析时严格丢弃');

    await manager.setActiveHostPeerId('peer-1');
    controller.add(PeerControlEvent(peerId: 'foreign-peer', data: frame));
    controller.add(PeerControlEvent(peerId: 'peer-1', data: frame));
    await Future<void>.delayed(Duration.zero);
    expect(events.length, 1, reason: '主机恢复后同一实例只收绑定 peer');
  });

  test('dev.storage 不被同 request_id 的非终态帧 / 错 op 帧冒领', () async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final tools = MiniAppDevTools(
      launch: const MiniAppLaunch(
        appId: 'com.example.todo',
        draftId: 'dft_1',
        previewSessionToken: 'pst_1',
      ),
      control: controller.stream,
      send: (frame) async {
        final id = frame['request_id']! as String;
        // 旧实现会把 `type: app` 的伪造帧当成终态消费 pending，
        // refreshStorage 又只排除 app_error，于是直接展示伪造存储。
        controller.add(PeerControlEvent(
          peerId: '',
          data: <String, dynamic>{
            'type': AppFrameType.app.wireName,
            'op': kAppDevStorageOp,
            'request_id': id,
            'app_id': 'com.example.todo',
            'result': <String, dynamic>{
              'values': <String, dynamic>{'forged': true},
            },
          },
        ));
        // 错 op 的 app_result 也不能消耗 dev.storage 的等待者。
        controller.add(PeerControlEvent(
          peerId: '',
          data: buildAppResultFrame(
            requestId: id,
            op: 'render',
            result: <String, Object?>{
              'values': <String, Object?>{'wrong_op': true},
            },
          ),
        ));
        controller.add(PeerControlEvent(
          peerId: '',
          data: buildAppResultFrame(
            requestId: id,
            op: kAppDevStorageOp,
            result: <String, Object?>{
              'keys': <Object?>['todos'],
              'values': <String, Object?>{'todos': <Object?>[]},
            },
          ),
        ));
        return true;
      },
    );
    addTearDown(() async {
      await controller.close();
      tools.dispose();
    });

    await tools.refreshStorage();
    expect(tools.storageError, isNull);
    expect(tools.storageKeys, <String>['todos']);
    expect(tools.storage.containsKey('forged'), isFalse);
  });
}

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shepaw/peer/services/hub_event_client.dart';
import 'package:shepaw/peer/services/peer_agent_client_service.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/peer/services/session_runtime_mirror.dart';
import 'package:shepaw/service_locator.dart';
import 'package:shepaw/services/chat_service.dart';
import 'package:shepaw/services/local_database_service.dart';

import '../storage/test_harness.dart';

const _key = 'agent:agent1:dm_agent1_user_1795679605398';

Map<String, dynamic> _stateEvent({
  int seq = 1,
  int revision = 1,
  String state = 'idle',
  String turnId = '',
  String? terminalId = '0b3a6207',
  String terminalReason = 'end_turn',
}) =>
    <String, dynamic>{
      'seq': seq,
      'kind': 'session.state',
      'channel_id': _key,
      'agent_id': '',
      'data': <String, dynamic>{
        'session_key': _key,
        'revision': revision,
        'state': state,
        'turn_id': turnId,
        'queue': <dynamic>[],
        'at': 1795710327051,
        'hub_id': 'hub-a',
        'last_terminal': <String, dynamic>{
          'turn_id': terminalId,
          'reason': terminalReason,
          'at_ms': 1795710327040,
          'revision': revision,
        },
      },
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await StorageTestHarness.init();
    SharedPreferences.setMockInitialValues({});
    setupServiceLocator();
    await LocalDatabaseService().database;
  });

  tearDownAll(() {
    // 全局单例不许把状态带到别的文件：mirror / pending / 恢复票据都清干净。
    final di = GetIt.instance;
    if (di.isRegistered<SessionRuntimeMirror>()) {
      di<SessionRuntimeMirror>().dispose();
      di.unregister<SessionRuntimeMirror>();
    }
    PeerAgentClientService.instance.debugClearPendingForTest();
    PeerAgentClientService.instance.debugClearRecoveryForTest();
    ChatService().debugClearActiveTasks();
  });

  late SessionRuntimeMirror mirror;
  late List<HostIdleSignal> signals;

  setUp(() {
    final di = GetIt.instance;
    if (di.isRegistered<SessionRuntimeMirror>()) {
      di.unregister<SessionRuntimeMirror>();
    }
    mirror = SessionRuntimeMirror();
    signals = <HostIdleSignal>[];
    mirror.onHostIdle = signals.add;
    di.registerSingleton<SessionRuntimeMirror>(mirror);
    ChatService().debugClearActiveTasks();
  });

  tearDown(() {
    final di = GetIt.instance;
    di.unregister<SessionRuntimeMirror>();
    mirror.dispose();
    ChatService().debugClearActiveTasks();
    PeerAgentClientService.instance.debugDeletedInflightIds = null;
  });

  HubEventClient build({
    required StreamController<PeerControlEvent> incoming,
    required Future<bool> Function(String, Map<String, dynamic>) send,
    required String fingerprint,
    Duration? pageTimeout,
  }) {
    final client = HubEventClient(
      events: incoming.stream,
      send: send,
      seqStore: MemoryHubSeqStore(),
      fingerprintOf: (_) async => fingerprint,
      pageTimeout: pageTimeout ?? const Duration(milliseconds: 60),
      pageRetryDelay: const Duration(milliseconds: 5),
    );
    addTearDown(client.dispose);
    return client;
  }

  Future<void> drive(
    HubEventClient client,
    StreamController<PeerControlEvent> incoming, {
    int expectedFlush = 1,
  }) async {
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (client.debugHostIdleFlushCalls >= expectedFlush) break;
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }

  test('events_sync 页收敛后 flush 一次，且带上终态 reason', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    var requestId = '';
    final client = build(
      incoming: incoming,
      fingerprint: 'fp-catchup',
      send: (peerId, frame) async {
        requestId = frame['request_id'] as String;
        incoming.add(PeerControlEvent(
          peerId: peerId,
          data: <String, dynamic>{
            'type': 'events_sync_resp',
            'request_id': requestId,
            'events': <Map<String, dynamic>>[
              _stateEvent(seq: 1, revision: 1),
              _stateEvent(
                  seq: 2,
                  revision: 2,
                  state: 'running',
                  turnId: '0b3a6207'),
              _stateEvent(seq: 3, revision: 3),
            ],
            'head_seq': 3,
            'reset': false,
          },
        ));
        return true;
      },
    );
    await client.catchUp('peer-1');
    await drive(client, incoming);

    expect(client.debugHostIdleFlushCalls, greaterThanOrEqualTo(1));
    expect(client.debugConvergedFlushCalls, greaterThanOrEqualTo(1));
    // 中间 running 帧不能把累积的终态 id 冲掉，最终 idle 仍要认领。
    expect(signals, isNotEmpty);
    expect(signals.last.terminalTurnIds, contains('0b3a6207'));
    expect(signals.last.terminalReasons['0b3a6207'], 'end_turn');
    await incoming.close();
  });

  test('live 单帧落地后 flush，收口信号不逐帧发', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    final client = build(
      incoming: incoming,
      fingerprint: 'fp-live',
      send: (_, __) async => true,
    );
    client.start();
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: <String, dynamic>{
        'type': 'hub_event',
        'event': _stateEvent(seq: 1),
      },
    ));
    await drive(client, incoming);
    expect(client.debugHostIdleFlushCalls, greaterThanOrEqualTo(1));
    expect(signals, hasLength(1));
    await incoming.close();
  });

  test('session_snapshot_resp 全量对账后 flush', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    var snapshotRequestId = '';
    final client = build(
      incoming: incoming,
      fingerprint: 'fp-snapshot',
      send: (_, frame) async {
        if (frame['type'] == 'session_snapshot_req') {
          snapshotRequestId = frame['request_id'] as String;
        }
        return true;
      },
    );
    client.start();
    // 主机只认「自己发出过的最新请求」的回执，先真正发一次请求。
    await client.requestSessionSnapshot('peer-1');
    expect(snapshotRequestId, isNotEmpty);
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: <String, dynamic>{
        'type': 'session_snapshot_resp',
        'request_id': snapshotRequestId,
        'hub_id': 'hub-a',
        'sessions': <Map<String, dynamic>>[
          _stateEvent()['data'] as Map<String, dynamic>,
        ],
      },
    ));
    await drive(client, incoming);
    expect(client.debugConvergedFlushCalls, greaterThanOrEqualTo(1));
    expect(signals, isNotEmpty);
    await incoming.close();
  });

  test('页超时早退的 finally 标成未收敛，不发复位兜底', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    final client = build(
      incoming: incoming,
      fingerprint: 'fp-timeout',
      pageTimeout: const Duration(milliseconds: 20),
      send: (_, __) async => false, // 永远不回包 → 连续超时走跳 head 早退
    );
    // 先落一条 idle（会被登记为普通 idle），再跑一次超时的 catchUp。
    mirror.apply(_stateEvent()['data'] as Map<String, dynamic>);
    mirror.flushHostIdle();
    signals.clear();
    mirror.reconcileTo([], hubId: 'hub-b', sourcePeerId: 'phone');

    await client.catchUp('peer-1');
    await drive(client, incoming);

    expect(client.debugHostIdleFlushCalls, greaterThanOrEqualTo(1));
    expect(client.debugConvergedFlushCalls, 0);
    // 未收敛路径下复位信号不能发出（fromReset 兜底风险）。
    expect(signals.where((s) => s.fromReset), isEmpty);
    // 复位信号仍留在 mirror 里，等真正追平再发。
    mirror.flushHostIdle();
    expect(signals.where((s) => s.fromReset), hasLength(1));
    await incoming.close();
  });

  test('flow 裸帧不触发全局 flush，避免提前收口别的会话', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    final client = build(
      incoming: incoming,
      fingerprint: 'fp-raw-flow',
      send: (_, __) async => true,
    );
    client.start();
    // _onRawSessionState 只处理 flow 帧；它不应把 mirror 里别的会话累积的
    // idle 信号提前 flush 出去。
    mirror.apply(_stateEvent()['data'] as Map<String, dynamic>);
    expect(signals, isEmpty);

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: <String, dynamic>{
        'type': 'session.state',
        'flow': true,
        'session_key': 'agent:agent1:flow_run1',
        'revision': 1,
        'state': 'idle',
        'channel_id': 'agent:agent1:flow_run1',
      },
    ));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(client.debugHostIdleFlushCalls, 0);
    expect(signals, isEmpty);
    await incoming.close();
  });

  test('重复 idle 不会重复收口', () async {
    mirror.apply(_stateEvent(revision: 1)['data'] as Map<String, dynamic>);
    mirror.flushHostIdle();
    final first = signals.length;
    mirror.flushHostIdle();
    expect(signals, hasLength(first));
  });
}

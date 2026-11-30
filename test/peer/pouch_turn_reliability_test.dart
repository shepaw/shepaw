import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/pouch_turn_relay.dart';
import 'package:shepaw/peer/services/hub_event_client.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/peer/services/peer_turn_resume.dart';
import 'package:shepaw/storage/pouch_login.dart';
import 'package:shepaw/storage/pouch_session.dart';

import '../storage/test_harness.dart';

void main() {
  setUpAll(() async {
    await StorageTestHarness.init();
  });

  tearDown(() {
    PouchTurnRelay.instance.debugSendControlOverride = null;
    PouchTurnRelay.instance.debugDeliveryProbeDelay = null;
    PouchTurnRelay.instance.resetForPouchSwitch();
  });

  test('PouchTurnRelay 重连自动发 turn_attach_req 并按 UTF-16 offset 去重续流', () async {
    final sentFrames = <Map<String, dynamic>>[];
    PouchTurnRelay.instance.debugSendControlOverride = (peerId, frame) async {
      sentFrames.add(Map<String, dynamic>.from(frame));
      return true;
    };

    String? startedReqId;
    final receivedChunks = <String>[];
    final future = PouchTurnRelay.instance.forwardDm(
      hostPeerId: 'host-1',
      agentId: 'she-builtin-agent-001',
      content: '你好',
      userId: 'u1',
      userName: '我',
      channelId: 'dm_she_1',
      onRequestStarted: (id) => startedReqId = id,
      onStreamChunk: receivedChunks.add,
    );

    await pumpEventQueue();
    expect(startedReqId, isNotNull);
    final turnId = startedReqId!;

    // 断线前收到前两个字（offset=0）
    PouchTurnRelay.instance.onEvent({
      'request_id': turnId,
      'kind': 'chunk',
      'chunk': '你好',
      'offset': 0,
    });
    expect(receivedChunks, ['你好']);

    // 模拟重连：应自动发 turn_attach_req，且携带 known_content_length == 2
    PouchTurnRelay.instance.handlePeerReconnected('host-1');
    await pumpEventQueue();
    final attachFrame = sentFrames.firstWhere(
      (f) => f['type'] == 'turn_attach_req',
      orElse: () => <String, dynamic>{},
    );
    expect(attachFrame['turn_id'], turnId);
    expect(attachFrame['known_content_length'], 2);

    // 模拟回放重叠前缀（offset=0, chunk='你好世界'）：只应追加缺的后半段 '世界'
    PouchTurnRelay.instance.onEvent({
      'request_id': turnId,
      'kind': 'chunk',
      'chunk': '你好世界',
      'offset': 0,
    });
    PouchTurnRelay.instance.onEvent({
      'request_id': turnId,
      'kind': 'done',
      'agent_message_id': 'msg-1',
    });

    final result = await future;
    expect(receivedChunks, ['你好', '世界']);
    expect(result.text, '你好世界');
    expect(result.agentMessageId, 'msg-1');
  });

  test('PouchTurnRelay.readChat 支持短超时，断线不会挂死 30 分钟', () async {
    PouchTurnRelay.instance.debugSendControlOverride = (peerId, frame) async => true;

    await expectLater(
      PouchTurnRelay.instance.readChat(
        hostPeerId: 'host-1',
        op: 'page',
        channelId: 'dm_1',
        timeout: const Duration(milliseconds: 50),
      ),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('PouchTurnRelay.onPeerBusy 对未受理请求退避重试并在耗尽后快速失败', () async {
    var sendCount = 0;
    PouchTurnRelay.instance.debugSendControlOverride = (peerId, frame) async {
      sendCount++;
      return true;
    };
    PouchTurnRelay.instance.debugDeliveryProbeDelay = const Duration(minutes: 5);

    String? reqId;
    final future = PouchTurnRelay.instance.forwardDm(
      hostPeerId: 'host-1',
      agentId: 'she-builtin-agent-001',
      content: '测试限流',
      userId: 'u1',
      userName: '我',
      channelId: 'dm_she_2',
      onRequestStarted: (id) => reqId = id,
    );

    await pumpEventQueue();
    expect(sendCount, 1);
    expect(reqId, isNotNull);

    // 第 1 次 peer_busy → 触发补发
    PouchTurnRelay.instance.onPeerBusy({
      'request_id': reqId,
      'retry_after_ms': 300,
      'message': '主机正忙',
    });
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(sendCount, 2);

    // 第 2 次 peer_busy → 触发第 2 次补发
    PouchTurnRelay.instance.onPeerBusy({
      'request_id': reqId,
      'retry_after_ms': 300,
      'message': '主机正忙',
    });
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(sendCount, 3);

    // 第 3 次 peer_busy → 超过上限，立刻以 StateError 结束
    PouchTurnRelay.instance.onPeerBusy({
      'request_id': reqId,
      'retry_after_ms': 300,
      'message': '主机正忙，请稍后重试',
    });
    await expectLater(future, throwsA(isA<StateError>()));
  });

  test('applyTypedResumeDeltas 跨思考→正文断线续传时精确分离 progress 与 answer', () {
    final deltas = applyTypedResumeDeltas(
      rawDeltas: const [
        {'kind': 'progress', 'text': '先想一下再想两步'},
        {'kind': 'answer', 'text': '最终答案'},
      ],
      receivedLength: 4,
      baseLength: 0,
    );
    expect(deltas.length, 2);
    expect(deltas[0].kind, 'progress');
    expect(deltas[0].text, '再想两步');
    expect(deltas[1].kind, 'answer');
    expect(deltas[1].text, '最终答案');
  });

  test('PouchChannel.seal 在外层透传非敏感 request_id 和高优控制标记 prio', () async {
    final channel = PouchChannel(
      PouchSession(
        hubUrl: 'ws://127.0.0.1:9999',
        pouchId: 'p1',
        pouchName: 'My Pouch',
        hostPeerId: 'host-1',
        sessionId: 'sid-1',
        token: 'secret-token',
        expiresAtMs: DateTime.now().millisecondsSinceEpoch + 3600000,
      ),
    );
    final sealedCancel = await channel.seal({
      'type': 'agent_cancel',
      'request_id': 'req-cancel-1',
    });
    expect(sealedCancel['type'], 'pouch_sealed');
    expect(sealedCancel['request_id'], 'req-cancel-1');
    expect(sealedCancel['prio'], isTrue);

    final sealedHistory = await channel.seal({
      'type': 'agent_session_history_req',
      'request_id': 'req-hist-1',
    });
    expect(sealedHistory['request_id'], 'req-hist-1');
    expect(sealedHistory.containsKey('prio'), isFalse);
  });

  test('HubEventClient 重连时为已挂载的活回合重发 turn_attach_req 并按 offset 去重', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    final sent = <Map<String, dynamic>>[];
    final client = HubEventClient(
      events: incoming.stream,
      send: (peerId, frame) async {
        sent.add(Map<String, dynamic>.from(frame));
        return true;
      },
      seqStore: MemoryHubSeqStore(),
      fingerprintOf: (_) async => 'fp',
    );
    client.start();
    addTearDown(() async {
      await client.dispose();
      await incoming.close();
    });

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 1,
          'kind': 'turn.started',
          'channel_id': 'dm_reattach',
          'agent_id': 'she',
          'data': {'turn_id': 'turn-r1', 'channel_id': 'dm_reattach'},
        },
      },
    ));
    await pumpEventQueue();
    await Future<void>.delayed(const Duration(milliseconds: 30));

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'pouch_turn_event',
        'request_id': 'turn-r1',
        'kind': 'chunk',
        'chunk': '前半段',
        'offset': 0,
      },
    ));
    await pumpEventQueue();

    sent.clear();
    await client.reattachLiveTurnsForPeer('peer-1');
    final reattach = sent.where((f) => f['type'] == 'turn_attach_req').toList();
    expect(reattach, hasLength(1));
    expect(reattach.single['turn_id'], 'turn-r1');
    expect(reattach.single['known_content_length'], 3);
  });
}

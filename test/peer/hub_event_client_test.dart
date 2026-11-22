import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shepaw/models/channel.dart';
import 'package:shepaw/peer/hub_event_apply.dart';
import 'package:shepaw/peer/services/hub_event_client.dart';
import 'package:shepaw/peer/services/peer_agent_client_service.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/service_locator.dart';
import 'package:shepaw/services/local_database_service.dart';

import '../storage/test_harness.dart';

/// 读游标按「越早发起的读越慢」返回：不串行时先到的帧反而最后写，
/// 游标会倒退到 1，串行时每帧都在上一帧落盘后才读。
class _ReversedReadHubSeqStore implements HubSeqStore {
  final values = <String, int>{};
  var _reads = 0;

  @override
  Future<int> read(String fingerprint) async {
    final elapsed = _reads.clamp(0, 19);
    _reads += 1;
    await Future<void>.delayed(Duration(milliseconds: 20 - elapsed));
    return values[fingerprint] ?? 0;
  }

  @override
  Future<void> write(String fingerprint, int seq) async {
    values[fingerprint] = seq;
  }
}

void main() {
  setUpAll(() async {
    await StorageTestHarness.init();
    SharedPreferences.setMockInitialValues({});
    setupServiceLocator();
    await LocalDatabaseService().database;
  });

  test('补事件直到追上 head_seq', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    final sent = <int>[];
    final store = MemoryHubSeqStore();
    final client = HubEventClient(
      events: incoming.stream,
      send: (peerId, frame) async {
        final since = frame['since_seq'] as int;
        sent.add(since);
        final events = since == 0
            ? [
                {
                  'seq': 1,
                  'kind': 'agents.changed',
                  'data': <String, dynamic>{}
                },
              ]
            : [
                {
                  'seq': 2,
                  'kind': 'agents.changed',
                  'data': <String, dynamic>{}
                },
              ];
        incoming.add(PeerControlEvent(
          peerId: peerId,
          data: {
            'type': 'events_sync_resp',
            'request_id': frame['request_id'],
            'events': events,
            'head_seq': 2,
            'reset': false,
          },
        ));
        return true;
      },
      seqStore: store,
      fingerprintOf: (_) async => 'fp',
    );

    await client.catchUp('peer-1');

    expect(sent, [0, 1]);
    expect(store.values['fp'], 2);
    await incoming.close();
  });

  // 主机队列满时会回 `peer_busy`。原先这种回执既不在控制帧名单里，也没有
  // 人认领，补拉只能干等 8 秒超时——日志里只剩「超时」，看不出是主机忙。
  test('主机回 peer_busy 时补拉立刻收尾，不等满 8 秒', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    final store = MemoryHubSeqStore();
    final client = HubEventClient(
      events: incoming.stream,
      send: (peerId, frame) async {
        incoming.add(PeerControlEvent(
          peerId: peerId,
          data: {
            'type': 'peer_busy',
            'request_id': frame['request_id'],
            'code': 'host_busy',
            'retryable': true,
            'message': '主机正忙，这条消息没有收下，请稍后重试',
          },
        ));
        return true;
      },
      seqStore: store,
      fingerprintOf: (_) async => 'fp',
    );

    final started = DateTime.now();
    await client.catchUp('peer-1');
    final elapsed = DateTime.now().difference(started);

    // 三次重试各等一次退避（1s + 2s），但一次都不该走到 8 秒单页超时。
    expect(elapsed, lessThan(const Duration(seconds: 6)));
    expect(store.values['fp'], isNull);
    await incoming.close();
  });

  // 手机端出现过 since_seq 连续几天不动：每次重连都重拉同一页 500 条。
  // 根因是整页走完才写游标，而页里一条事件应用失败就会让循环中止。
  test('补拉时某条事件应用失败不会把游标钉死', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    final sent = <int>[];
    final store = MemoryHubSeqStore();
    final client = HubEventClient(
      events: incoming.stream,
      send: (peerId, frame) async {
        sent.add(frame['since_seq'] as int);
        incoming.add(PeerControlEvent(
          peerId: peerId,
          data: {
            'type': 'events_sync_resp',
            'request_id': frame['request_id'],
            'events': [
              {
                'seq': 1,
                'kind': 'turn.started',
                'channel_id': 'ch-poison',
                'agent_id': 'agent-1',
                'data': {'turn_id': 'poison'},
              },
              {
                'seq': 2,
                'kind': 'agents.changed',
                'data': <String, dynamic>{},
              },
            ],
            'head_seq': 2,
            'reset': false,
          },
        ));
        return true;
      },
      seqStore: store,
      fingerprintOf: (_) async => 'fp-poison',
      watchingTurn: (turnId) {
        if (turnId == 'poison') throw StateError('bad turn');
        return false;
      },
    );

    await client.catchUp('peer-1');

    // 坏事件被跳过，后面的照常应用，游标落在页尾。
    expect(sent, [0]);
    expect(store.values['fp-poison'], 2);
    await incoming.close();
  });

  // 主机那一页可能只是算得慢（debug 构建下翻二十万条要十秒），8 秒超时后
  // 回包照样会来。以前 finally 里直接把监听取消，迟到的页被无声丢掉，下一轮
  // 又让主机从头算一遍——这正是「since_seq 一直不变」那个自持循环。
  test('超时后迟到的补拉页在下一轮直接认领，不再让主机重算', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    final sent = <int>[];
    final store = MemoryHubSeqStore();
    final client = HubEventClient(
      events: incoming.stream,
      pageTimeout: const Duration(milliseconds: 100),
      pageRetryDelay: const Duration(milliseconds: 200),
      send: (peerId, frame) async {
        sent.add(frame['since_seq'] as int);
        if (sent.length == 1) {
          // 主机算这一页算了 130ms，超过 100ms 的单页超时。
          Timer(const Duration(milliseconds: 130), () {
            incoming.add(PeerControlEvent(
              peerId: peerId,
              data: {
                'type': 'events_sync_resp',
                'request_id': frame['request_id'],
                'events': [
                  {
                    'seq': 5,
                    'kind': 'agents.changed',
                    'data': <String, dynamic>{},
                  },
                ],
                'head_seq': 5,
                'reset': false,
              },
            ));
          });
        }
        return true;
      },
      seqStore: store,
      fingerprintOf: (_) async => 'fp-late',
    );

    await client.catchUp('peer-1');

    // 只发了一次请求：第二轮退避结束时，迟到的页已经躺在暂存里。
    expect(sent, [0]);
    expect(store.values['fp-late'], 5);
    await incoming.close();
  });

  // 连着几轮都拿不到页时不能永远钉在同一个游标上。心跳报的 head_seq 是
  // 主机亲口说的位置，跳过去；中间丢的那段历史作废，下次打开会话重建。
  test('连续失败后游标跳到 ping 的 head_seq，历史同步进度作废', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    final sent = <int>[];
    final store = MemoryHubSeqStore()..values['fp-jump'] = 10;
    final client = HubEventClient(
      events: incoming.stream,
      pageTimeout: const Duration(milliseconds: 50),
      pageRetryDelay: const Duration(milliseconds: 20),
      send: (peerId, frame) async {
        sent.add(frame['since_seq'] as int);
        return true; // 永远不回包
      },
      seqStore: store,
      fingerprintOf: (_) async => 'fp-jump',
    );
    client.start();
    addTearDown(client.dispose);

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {'type': 'ping', 'timestamp': 1, 'head_seq': 100},
    ));

    for (var i = 0; i < 100 && !sent.contains(100); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(store.values['fp-jump'], 100);
    expect(sent.first, 10, reason: '先从本地游标开始补');
    expect(sent.contains(100), isTrue, reason: '跳过去之后从 head 接着补');
    await incoming.close();
  });

  // 主机只是算得慢（大日志 + 冷缓存）时，多等一会儿就能补回来。超时后
  // 加长等待而不是直接跳到 head：跳过去等于把这段历史当成丢了。
  test('单页超时后加长等待，慢页仍会补回来而不是跳到 head', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    final sent = <int>[];
    final store = MemoryHubSeqStore()..values['fp-slow'] = 10;
    final client = HubEventClient(
      events: incoming.stream,
      pageTimeout: const Duration(milliseconds: 50),
      pageRetryDelay: const Duration(milliseconds: 20),
      send: (peerId, frame) async {
        sent.add(frame['since_seq'] as int);
        if (sent.length == 1) {
          // 这一页算了 300ms：第一次 50ms 超时，加长后的重试里才等到。
          Timer(const Duration(milliseconds: 300), () {
            incoming.add(PeerControlEvent(
              peerId: peerId,
              data: {
                'type': 'events_sync_resp',
                'request_id': frame['request_id'],
                'events': [
                  {
                    'seq': 11,
                    'kind': 'agents.changed',
                    'data': <String, dynamic>{},
                  },
                ],
                'head_seq': 11,
                'reset': false,
              },
            ));
          });
        }
        return true;
      },
      seqStore: store,
      fingerprintOf: (_) async => 'fp-slow',
    );
    client.start();
    addTearDown(client.dispose);

    // 心跳报的 head 远在前面：如果按「连续失败就跳 head」处理，游标会变 100。
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {'type': 'ping', 'timestamp': 1, 'head_seq': 100},
    ));

    for (var i = 0; i < 100 && store.values['fp-slow'] == 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(store.values['fp-slow'], 11, reason: '慢页补回来了，游标没有跳到 head');
    await incoming.close();
  });

  test('补拉进行中再请求会排队，收尾后按最新游标重跑', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    final sent = <int>[];
    final store = MemoryHubSeqStore();
    final firstPageReleased = Completer<void>();
    final secondPageSent = Completer<void>();
    var calls = 0;
    final client = HubEventClient(
      events: incoming.stream,
      send: (peerId, frame) async {
        final since = frame['since_seq'] as int;
        sent.add(since);
        calls += 1;
        if (calls == 1) {
          // 第一次请求挂在旧连接上：连接已换，但应答只能等单页超时。
          await firstPageReleased.future;
        }
        incoming.add(PeerControlEvent(
          peerId: peerId,
          data: {
            'type': 'events_sync_resp',
            'request_id': frame['request_id'],
            'events': calls == 1
                ? [
                    {
                      'seq': 1,
                      'kind': 'agents.changed',
                      'data': <String, dynamic>{},
                    },
                  ]
                : <Map<String, dynamic>>[],
            'head_seq': 1,
            'reset': false,
          },
        ));
        if (calls == 2 && !secondPageSent.isCompleted) {
          secondPageSent.complete();
        }
        return true;
      },
      seqStore: store,
      fingerprintOf: (_) async => 'fp',
    );

    final first = client.catchUp('peer-1');
    for (var i = 0; i < 50 && sent.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(sent, [0]);

    // 重连后上层会再发一次补拉；不能因为旧 job 还在跑就把它丢了。
    unawaited(client.catchUp('peer-1'));
    expect(sent, [0]);

    firstPageReleased.complete();
    await first;
    await secondPageSent.future.timeout(const Duration(seconds: 5));

    // 第二次用的是第一页落盘后的游标，不是旧的 0。
    expect(sent, [0, 1]);
    expect(store.values['fp'], 1);
    await incoming.close();
  });

  test('补拉期间的 live 事件暂存，收尾后按游标补应用', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    final sent = <int>[];
    final store = MemoryHubSeqStore();
    final firstPageReleased = Completer<void>();
    var calls = 0;
    final client = HubEventClient(
      events: incoming.stream,
      send: (peerId, frame) async {
        sent.add(frame['since_seq'] as int);
        calls += 1;
        if (calls == 1) await firstPageReleased.future;
        incoming.add(PeerControlEvent(
          peerId: peerId,
          data: {
            'type': 'events_sync_resp',
            'request_id': frame['request_id'],
            'events': [
              {'seq': 1, 'kind': 'agents.changed', 'data': <String, dynamic>{}},
            ],
            'head_seq': 1,
            'reset': false,
          },
        ));
        return true;
      },
      seqStore: store,
      fingerprintOf: (_) async => 'fp',
    );
    client.start();
    addTearDown(client.dispose);

    final syncing = client.catchUp('peer-1');
    for (var i = 0; i < 50 && sent.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(sent, [0]);

    // 第一页还没回来时又产生一条 live 事件。以前这里会被直接丢掉，
    // 只能等下一轮 ping 才能补上。
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 2,
          'kind': 'agents.changed',
          'channel_id': '',
          'agent_id': '',
          'data': <String, dynamic>{},
        },
      },
    ));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    firstPageReleased.complete();
    await syncing;

    // 回放只走暂存队列，游标推进到 2，不需要再发一次补拉请求。
    for (var i = 0; i < 50 && store.values['fp'] != 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(store.values['fp'], 2);
    expect(sent, [0]);
    await incoming.close();
  });

  test('channel.read 事件同步清除本机与 psess_ 会话的未读角标', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch;
    final bareId = 'dm_sync_read_$suffix';
    final psessId = 'psess_$bareId';

    await db.createChannel(
      Channel.withMemberIds(
        id: bareId,
        name: 'Sync Read',
        type: 'dm',
        memberIds: ['user', 'agent-$suffix'],
      ),
      'user',
    );
    await db.createChannel(
      Channel.withMemberIds(
        id: psessId,
        name: 'Sync Read Psess',
        type: 'dm',
        memberIds: ['user', 'agent-$suffix'],
      ),
      'user',
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final store = MemoryHubSeqStore();
    final client = HubEventClient(
      events: incoming.stream,
      send: (peerId, frame) async {
        incoming.add(PeerControlEvent(
          peerId: peerId,
          data: {
            'type': 'events_sync_resp',
            'request_id': frame['request_id'],
            'events': [
              {
                'seq': 1,
                'kind': 'message.created',
                'channel_id': bareId,
                'agent_id': 'agent-$suffix',
                'data': {
                  'id': 'm-unread-$suffix',
                  'channel_id': bareId,
                  'content': 'new reply',
                  'type': 'text',
                  'from': {'id': 'agent-$suffix', 'type': 'agent', 'name': 'A'},
                },
              },
              {
                'seq': 2,
                'kind': 'channel.read',
                'channel_id': bareId,
                'agent_id': 'agent-$suffix',
                'data': {
                  'channel_id': bareId,
                  'read_count': 1,
                },
              },
            ],
            'head_seq': 2,
            'reset': false,
          },
        ));
        return true;
      },
      seqStore: store,
      fingerprintOf: (_) async => 'fp-read',
    );

    await db.createMessage(
      id: 'm-psess-$suffix',
      channelId: psessId,
      senderId: 'agent-$suffix',
      senderType: 'agent',
      senderName: 'A',
      content: 'mirrored reply',
      isRead: 0,
    );
    expect(await db.getUnreadCountByChannel(psessId), 1);

    await client.catchUp('peer-1');

    expect(await db.getUnreadCountByChannel(bareId), 0);
    expect(await db.getUnreadCountByChannel(psessId), 0);
    await incoming.close();
  });

  test('channel.read 携带 all_sessions=true 时清除该 Agent 名下所有本地 DM 会话未读', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 1;
    final agentId = 'agent-all-$suffix';
    final ch1 = 'dm_user_$agentId';
    final ch2 = 'psess_sess_$suffix';

    await db.createChannel(
      Channel.withMemberIds(
        id: ch1,
        name: 'Default Shell',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );
    await db.createChannel(
      Channel.withMemberIds(
        id: ch2,
        name: 'Remote Session 2',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );
    await db.createMessage(
      id: 'm1-$suffix',
      channelId: ch1,
      senderId: agentId,
      senderType: 'agent',
      senderName: 'A',
      content: 'msg 1',
      isRead: 0,
    );
    await db.createMessage(
      id: 'm2-$suffix',
      channelId: ch2,
      senderId: agentId,
      senderType: 'agent',
      senderName: 'A',
      content: 'msg 2',
      isRead: 0,
    );
    expect(await db.getUnreadCountForAgent(agentId), 2);

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final store = MemoryHubSeqStore();
    final client = HubEventClient(
      events: incoming.stream,
      send: (peerId, frame) async {
        incoming.add(PeerControlEvent(
          peerId: peerId,
          data: {
            'type': 'events_sync_resp',
            'request_id': frame['request_id'],
            'events': [
              {
                'seq': 1,
                'kind': 'channel.read',
                'channel_id': ch2,
                'agent_id': agentId,
                'data': {
                  'channel_id': ch2,
                  'agent_id': agentId,
                  'all_sessions': true,
                },
              },
            ],
            'head_seq': 1,
            'reset': false,
          },
        ));
        return true;
      },
      seqStore: store,
      fingerprintOf: (_) async => 'fp-all-$suffix',
    );

    await client.catchUp('peer-1');

    expect(await db.getUnreadCountForAgent(agentId), 0);
    expect(await db.getUnreadCountByChannel(ch1), 0);
    expect(await db.getUnreadCountByChannel(ch2), 0);
    await incoming.close();
  });

  test('channel_digests 已读水位线自动拦截晚到的旧消息，新于水位线的消息仍计未读', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 2;
    final agentId = 'agent-wm-$suffix';
    final channelId = 'psess_wm_$suffix';

    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'Watermark Session',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );

    // 先记录会话已读水位为 t = 2000ms
    await db.upsertChannelReadWatermark(
      channelId,
      agentId: agentId,
      readAtMs: 2000,
    );

    // 晚到的旧消息 (t = 1500ms <= 2000ms)，即使传入 isRead: 0，落库时自动按水位线标为已读
    await db.createMessage(
      id: 'm-old-$suffix',
      channelId: channelId,
      senderId: agentId,
      senderType: 'agent',
      senderName: 'A',
      content: 'old message before watermark',
      createdAt: DateTime.fromMillisecondsSinceEpoch(1500, isUtc: true),
      isRead: 0,
    );
    expect(await db.getUnreadCountByChannel(channelId), 0);

    // 水位线之后的新消息 (t = 3000ms > 2000ms)，正常计为未读
    await db.createMessage(
      id: 'm-new-$suffix',
      channelId: channelId,
      senderId: agentId,
      senderType: 'agent',
      senderName: 'A',
      content: 'new message after watermark',
      createdAt: DateTime.fromMillisecondsSinceEpoch(3000, isUtc: true),
      isRead: 0,
    );
    expect(await db.getUnreadCountByChannel(channelId), 1);

    // 验证 pending_ops 队列读写与删除
    await db.enqueuePendingOp(
      opId: 'test-op-$suffix',
      kind: 'mark_read',
      targetId: channelId,
      payload: {'channel_id': channelId, 'agent_id': agentId},
    );
    final ops = await db.listPendingOps(kind: 'mark_read');
    expect(ops.any((r) => r['op_id'] == 'test-op-$suffix'), isTrue);
    await db.deletePendingOps(['test-op-$suffix']);
    final opsAfter = await db.listPendingOps(kind: 'mark_read');
    expect(opsAfter.any((r) => r['op_id'] == 'test-op-$suffix'), isFalse);
  });

  test('ping 上的 head_seq 比本地游标新就补洞', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    final sent = <int>[];
    final store = MemoryHubSeqStore()..values['fp'] = 3;
    final client = HubEventClient(
      events: incoming.stream,
      send: (peerId, frame) async {
        sent.add(frame['since_seq'] as int);
        incoming.add(PeerControlEvent(
          peerId: peerId,
          data: {
            'type': 'events_sync_resp',
            'request_id': frame['request_id'],
            'events': [
              {'seq': 4, 'kind': 'agents.changed', 'data': <String, dynamic>{}},
            ],
            'head_seq': 4,
            'reset': false,
          },
        ));
        return true;
      },
      seqStore: store,
      fingerprintOf: (_) async => 'fp',
    );
    client.start();
    addTearDown(client.dispose);

    // 主机说到了 4，本地停在 3。被丢掉的若是最后一帧，后面再没有帧来，
    // seq 连续性自检永远发现不了，只有 ping 上这个数字能。
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {'type': 'ping', 'timestamp': 1, 'head_seq': 4},
    ));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(sent, [3]);
    expect(store.values['fp'], 4);
    await incoming.close();
  });

  test('ping 上的 head_seq 不比本地新就不发请求', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    final sent = <int>[];
    final store = MemoryHubSeqStore()..values['fp'] = 3;
    final client = HubEventClient(
      events: incoming.stream,
      send: (peerId, frame) async {
        sent.add(frame['since_seq'] as int);
        return true;
      },
      seqStore: store,
      fingerprintOf: (_) async => 'fp',
    );
    client.start();
    addTearDown(client.dispose);

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {'type': 'ping', 'timestamp': 1, 'head_seq': 3},
    ));
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(sent, isEmpty);
    await incoming.close();
  });

  test('续传回合的 chunk 合并落库，最后一个也不丢', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 3;
    final channelId = 'dm_live_$suffix';
    final agentId = 'agent-live-$suffix';
    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'Live',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: MemoryHubSeqStore(),
      fingerprintOf: (_) async => 'fp-live-$suffix',
      watchingTurn: (_) => false,
    );
    client.start();
    addTearDown(client.dispose);

    const turnId = 'turn-live';
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 1,
          'kind': 'turn.started',
          'channel_id': channelId,
          'agent_id': agentId,
          'data': {'turn_id': turnId},
        },
      },
    ));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    for (final piece in const ['你', '好', '呀']) {
      incoming.add(PeerControlEvent(
        peerId: 'peer-1',
        data: {
          'type': 'pouch_turn_event',
          'request_id': turnId,
          'kind': 'chunk',
          'chunk': piece,
        },
      ));
    }
    // 合并窗口（100ms）之后，累积正文应完整落在占位行上。
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final row = await db.getMessageById(liveTurnPlaceholderId(turnId));
    expect(row?['content'], '你好呀');

    // done 时再补一次，避免尾巴卡在窗口里。
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {'type': 'pouch_turn_event', 'request_id': turnId, 'kind': 'done'},
    ));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await db.deleteMessage(liveTurnPlaceholderId(turnId));
    await incoming.close();
  });

  test('别的端发起的回合占位写到本机正在看的 psess_ 会话', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 11;
    final bareId = 'dm_she_user_$suffix';
    final psessId = 'psess_$bareId';
    const agentId = 'she-builtin-agent-001';
    await db.createChannel(
      Channel.withMemberIds(
        id: psessId,
        name: 'She',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: MemoryHubSeqStore(),
      fingerprintOf: (_) async => 'fp-psess-$suffix',
      watchingTurn: (_) => false,
    );
    client.start();
    addTearDown(client.dispose);

    const turnId = 'turn-psess';
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 1,
          'kind': 'turn.started',
          'channel_id': bareId,
          'agent_id': agentId,
          'data': {
            'turn_id': turnId,
            'channel_id': bareId,
            'agent_id': agentId,
          },
        },
      },
    ));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    final row = await db.getMessageById(liveTurnPlaceholderId(turnId));
    expect(row?['channel_id'], psessId);
    expect(client.channelHasLiveTurn(psessId), isTrue);
    expect(client.channelHasLiveTurn(bareId), isFalse);
    await db.deleteMessage(liveTurnPlaceholderId(turnId));
    await incoming.close();
  });

  test('live 事件突发时按顺序串行，游标落在最后一帧', () async {
    final incoming = StreamController<PeerControlEvent>.broadcast();
    // 读得越晚的帧回得越快：不串行时后到的帧先写游标，先到的后写，游标会倒退。
    final store = _ReversedReadHubSeqStore();
    final client = HubEventClient(
      events: incoming.stream,
      send: (peerId, frame) async {
        if (frame['type'] == 'events_sync_req') {
          incoming.add(PeerControlEvent(
            peerId: peerId,
            data: {
              'type': 'events_sync_resp',
              'request_id': frame['request_id'],
              'events': const <Map<String, dynamic>>[],
              'head_seq': store.values['fp'] ?? 0,
              'reset': false,
            },
          ));
        }
        return true;
      },
      seqStore: store,
      fingerprintOf: (_) async => 'fp',
    );
    client.start();
    addTearDown(client.dispose);

    for (var seq = 1; seq <= 30; seq++) {
      incoming.add(PeerControlEvent(
        peerId: 'peer-1',
        data: {
          'type': 'hub_event',
          'event': {
            'seq': seq,
            'kind': 'agents.changed',
            'data': <String, dynamic>{},
          },
        },
      ));
    }
    for (var i = 0; i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (store.values['fp'] == 30) break;
    }

    expect(store.values['fp'], 30);
    await incoming.close();
  });

  test('attach 丢失后清理流式占位', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 8;
    final channelId = 'dm_attach_lost_$suffix';
    final agentId = 'agent-attach-lost-$suffix';
    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'Attach Lost',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final attachRequestIds = <String>[];
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, frame) async {
        if (frame['type'] == 'turn_attach_req') {
          attachRequestIds.add(frame['request_id'] as String);
        }
        return true;
      },
      seqStore: MemoryHubSeqStore(),
      fingerprintOf: (_) async => 'fp-attach-lost-$suffix',
      watchingTurn: (_) => false,
    );
    client.start();
    addTearDown(client.dispose);

    const turnId = 'turn-attach-lost';
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 1,
          'kind': 'turn.started',
          'channel_id': channelId,
          'agent_id': agentId,
          'data': {'turn_id': turnId, 'channel_id': channelId},
        },
      },
    ));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (attachRequestIds.isNotEmpty) break;
    }
    expect(attachRequestIds, isNotEmpty);

    final placeholder = await db.getMessageById(liveTurnPlaceholderId(turnId));
    expect(placeholder, isNotNull);
    final liveChannelId = placeholder!['channel_id'] as String;
    expect(client.channelHasLiveTurn(liveChannelId), isTrue);

    // 主机找不到这个回合：用 attach 请求的 id 回 agent_error（end_reason=lost）。
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'agent_error',
        'request_id': attachRequestIds.single,
        'code': 'attach_lost',
        'message': 'turn is gone',
        'end_reason': 'lost',
      },
    ));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (await db.getMessageById(liveTurnPlaceholderId(turnId)) == null) {
        break;
      }
    }

    expect(await db.getMessageById(liveTurnPlaceholderId(turnId)), isNull);
    expect(client.channelHasLiveTurn(liveChannelId), isFalse);
    await incoming.close();
  });

  test('pouch_turn_event error 清理流式占位', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 9;
    final channelId = 'dm_turn_error_$suffix';
    final agentId = 'agent-turn-error-$suffix';
    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'Turn Error',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: MemoryHubSeqStore(),
      fingerprintOf: (_) async => 'fp-turn-error-$suffix',
      watchingTurn: (_) => false,
    );
    client.start();
    addTearDown(client.dispose);

    const turnId = 'turn-error';
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 1,
          'kind': 'turn.started',
          'channel_id': channelId,
          'agent_id': agentId,
          'data': {'turn_id': turnId, 'channel_id': channelId},
        },
      },
    ));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (await db.getMessageById(liveTurnPlaceholderId(turnId)) != null) {
        break;
      }
    }
    expect(await db.getMessageById(liveTurnPlaceholderId(turnId)), isNotNull);

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'pouch_turn_event',
        'request_id': turnId,
        'kind': 'chunk',
        'chunk': '半句话',
      },
    ));
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'pouch_turn_event',
        'request_id': turnId,
        'kind': 'error',
        'message': 'boom',
      },
    ));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (await db.getMessageById(liveTurnPlaceholderId(turnId)) == null) {
        break;
      }
    }

    // 错误之后没有 turn.finished 兜底，占位不删就永远停在 streaming。
    expect(await db.getMessageById(liveTurnPlaceholderId(turnId)), isNull);
    await incoming.close();
  });

  test('reset 之后作废历史同步进度', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch;
    final channelId = 'dm_reset_$suffix';
    final agentId = 'agent_reset_$suffix';

    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'Reset',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );
    await db.upsertPeerHistoryCursor(
      PeerHistoryCursorEntry(
        channelId: channelId,
        remoteSessionId: 'remote_$suffix',
        cursor: 'cursor-1',
        total: 5,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    await PeerAgentClientService.instance
        .setLastHistorySyncAt(agentId, DateTime.now().toUtc());

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final store = MemoryHubSeqStore()..values['fp'] = 10;
    final client = HubEventClient(
      events: incoming.stream,
      send: (peerId, frame) async {
        incoming.add(PeerControlEvent(
          peerId: peerId,
          data: {
            'type': 'events_sync_resp',
            'request_id': frame['request_id'],
            'events': [
              {
                'seq': 20,
                'kind': 'agents.changed',
                'data': <String, dynamic>{}
              },
            ],
            'head_seq': 20,
            'reset': true,
          },
        ));
        return true;
      },
      seqStore: store,
      fingerprintOf: (_) async => 'fp',
    );

    await client.catchUp('peer-1');

    // 事件日志被裁掉那段补不回来，本地记的进度不再可信，交给下次打开会话
    // 时从头重建。
    expect(await db.getPeerHistoryCursor(channelId), isNull);
    expect(
      await PeerAgentClientService.instance.getLastHistorySyncAt(agentId),
      isNull,
    );
    await incoming.close();
  });

  test('主机回传的 peerhist_ 行取代本机同 id 的用户消息，不留下两条', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 4;
    final channelId = 'dm_twin_$suffix';
    final agentId = 'agent-twin-$suffix';
    final localId = 'u-twin-$suffix';

    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'Twin',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );
    // 发送时本机先用这个 id 落库；主机沿用同一个 id 回传。
    await db.createMessage(
      id: localId,
      channelId: channelId,
      senderId: 'user',
      senderType: 'user',
      senderName: 'Me',
      content: '同一条提问',
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: MemoryHubSeqStore(),
      fingerprintOf: (_) async => 'fp-twin-$suffix',
    );
    client.start();
    addTearDown(client.dispose);

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 1,
          'kind': 'message.created',
          'channel_id': channelId,
          'agent_id': agentId,
          'data': {
            'id': 'peerhist_$localId',
            'channel_id': channelId,
            'agent_id': agentId,
            'content': '同一条提问',
            'type': 'text',
            'from': {'id': 'user', 'type': 'user', 'name': 'Me'},
          },
        },
      },
    ));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(await db.getMessageById(localId), isNull);
    expect(await db.getMessageById('peerhist_$localId'), isNotNull);
    await incoming.close();
  });

  test('本机行已经是主机形态时不会重键，引用也不会悬空', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 7;
    final channelId = 'dm_sameform_$suffix';
    final agentId = 'agent-sameform-$suffix';
    final localId = 'peerhist_u-sameform-$suffix';
    final replyRowId = 'a-sameform-$suffix';

    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'SameForm',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );
    // 第三方 agent 的 DM：本机落库时就用主机回包的形态，主机回包里 id 逐字相同。
    await db.createMessage(
      id: localId,
      channelId: channelId,
      senderId: 'user',
      senderType: 'user',
      senderName: 'Me',
      content: '同一条提问',
    );
    await db.createMessage(
      id: replyRowId,
      channelId: channelId,
      senderId: agentId,
      senderType: 'agent',
      senderName: 'Agent',
      content: '正在流式回复',
      metadata: const {'status': 'streaming'},
      replyToId: localId,
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: MemoryHubSeqStore(),
      fingerprintOf: (_) async => 'fp-sameform-$suffix',
    );
    client.start();
    addTearDown(client.dispose);

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 1,
          'kind': 'message.created',
          'channel_id': channelId,
          'agent_id': agentId,
          'data': {
            'id': localId,
            'channel_id': channelId,
            'agent_id': agentId,
            'content': '同一条提问',
            'type': 'text',
            'from': {'id': 'user', 'type': 'user', 'name': 'Me'},
          },
        },
      },
    ));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    final rows = await db.getChannelMessages(channelId);
    expect(rows.where((r) => r['id'] == localId).length, 1);
    expect(await db.getMessageById('u-sameform-$suffix'), isNull);
    final replyRow = await db.getMessageById(replyRowId);
    expect(replyRow!['reply_to_id'], localId);
    await incoming.close();
  });

  test('老行重放 message.created 时补上主机附件引用，不盖掉别的 metadata', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 11;
    final channelId = 'dm_attach_$suffix';
    final agentId = 'agent-attach-$suffix';
    final rowId = 'peerhist_u-attach-$suffix';

    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'Attach',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );
    await db.createMessage(
      id: rowId,
      channelId: channelId,
      senderId: 'user',
      senderType: 'user',
      senderName: 'Me',
      content: '看图',
      metadata: const {'status': 'done'},
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: MemoryHubSeqStore(),
      fingerprintOf: (_) async => 'fp-attach-$suffix',
    );
    client.start();
    addTearDown(client.dispose);

    final refs = [
      {
        'file_id': 'f1',
        'pouch_uri':
            'pouch://pouch-1/agent:a1:session:s1/attachments/scaled_1.jpg',
        'file_name': 'scaled_1.jpg',
        'mime_type': 'image/jpeg',
        'size': 321,
        'type': 'image',
      },
    ];
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 1,
          'kind': 'message.created',
          'channel_id': channelId,
          'agent_id': agentId,
          'data': {
            'id': rowId,
            'channel_id': channelId,
            'agent_id': agentId,
            'content': '看图',
            'type': 'text',
            'from': {'id': 'user', 'type': 'user', 'name': 'Me'},
            'metadata': {'attachments': refs},
          },
        },
      },
    ));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    final row = await db.getMessageById(rowId);
    final meta = jsonDecode(row!['metadata'] as String) as Map<String, dynamic>;
    expect(meta['attachments'], refs);
    expect(meta['status'], 'done');
    await incoming.close();
  });

  test('用户行被 peerhist_ 重键时，指向它的引用一起搬过去', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 6;
    final channelId = 'dm_requote_$suffix';
    final agentId = 'agent-requote-$suffix';
    final localId = 'u-requote-$suffix';
    final replyRowId = 'a-requote-$suffix';

    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'ReQuote',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );
    // 发送时本机先落这条裸 id 的提问，助手那条回复行引用的就是它。
    await db.createMessage(
      id: localId,
      channelId: channelId,
      senderId: 'user',
      senderType: 'user',
      senderName: 'Me',
      content: '引用了上一条的提问',
    );
    await db.createMessage(
      id: replyRowId,
      channelId: channelId,
      senderId: agentId,
      senderType: 'agent',
      senderName: 'Agent',
      content: '正在流式回复',
      metadata: const {'status': 'streaming'},
      replyToId: localId,
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: MemoryHubSeqStore(),
      fingerprintOf: (_) async => 'fp-requote-$suffix',
    );
    client.start();
    addTearDown(client.dispose);

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 1,
          'kind': 'message.created',
          'channel_id': channelId,
          'agent_id': agentId,
          'data': {
            'id': 'peerhist_$localId',
            'channel_id': channelId,
            'agent_id': agentId,
            'content': '引用了上一条的提问',
            'type': 'text',
            'from': {'id': 'user', 'type': 'user', 'name': 'Me'},
          },
        },
      },
    ));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    // 提问行换了 id，但流式那条留下来的回复行指着新 id —— 不再是悬空引用
    // （否则整列重建时气泡上会渲染出「原消息不可用」）。
    expect(await db.getMessageById(localId), isNull);
    expect(await db.getMessageById('peerhist_$localId'), isNotNull);
    final replyRow = await db.getMessageById(replyRowId);
    expect(replyRow, isNotNull);
    expect(replyRow!['reply_to_id'], 'peerhist_$localId');
    await incoming.close();
  });

  test('惜宝形态的引用按裸 id 落库，不套 peerhist_ 前缀', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 4;
    final channelId = 'dm_she_quote_$suffix';
    final agentId = 'she-builtin-agent-001';
    final targetId = 'she-msg-$suffix';
    final quoteId = 'she-quote-$suffix';

    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'SheQuote',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );
    // 惜宝通道的行是裸 id（主机那条 emit 路径不带前缀）。
    await db.createMessage(
      id: targetId,
      channelId: channelId,
      senderId: agentId,
      senderType: 'agent',
      senderName: 'She',
      content: '被引用的那条',
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: MemoryHubSeqStore(),
      fingerprintOf: (_) async => 'fp-shequote-$suffix',
    );
    client.start();
    addTearDown(client.dispose);

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 1,
          'kind': 'message.created',
          'channel_id': channelId,
          'agent_id': agentId,
          'data': {
            'id': quoteId,
            'channel_id': channelId,
            'agent_id': agentId,
            'content': '引用上一句',
            'type': 'text',
            'reply_to': targetId,
            'from': {'id': 'user', 'type': 'user', 'name': 'Me'},
          },
        },
      },
    ));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    final row = await db.getMessageById(quoteId);
    expect(row, isNotNull);
    // 一律套 `peerhist_` 会指向一条本机不存在的行。
    expect(row!['reply_to_id'], targetId);
    await incoming.close();
  });

  test('主机回传的助手 peerhist_ 行收掉本机 uuid 副本，并留下 thinking', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 5;
    final channelId = 'dm_reply_twin_$suffix';
    final agentId = 'agent-reply-$suffix';
    final requestId = 'req-$suffix';
    final localId = 'local-reply-$suffix';

    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'Reply Twin',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );
    await db.createMessage(
      id: localId,
      channelId: channelId,
      senderId: agentId,
      senderType: 'agent',
      senderName: 'A',
      content: '同一段回复',
      metadata: {
        'request_id': requestId,
        'progress_content': '先想了一下',
        'collapsible_title': 'Thinking',
      },
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: MemoryHubSeqStore(),
      fingerprintOf: (_) async => 'fp-reply-$suffix',
    );
    client.start();
    addTearDown(client.dispose);

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 1,
          'kind': 'message.created',
          'channel_id': channelId,
          'agent_id': agentId,
          'data': {
            'id': 'peerhist_$requestId',
            'channel_id': channelId,
            'agent_id': agentId,
            'content': '同一段回复',
            'type': 'text',
            'from': {'id': agentId, 'type': 'agent', 'name': 'A'},
          },
        },
      },
    ));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (await db.getMessageById('peerhist_$requestId') != null) break;
    }

    expect(await db.getMessageById(localId), isNull);
    final mirrored = await db.getMessageById('peerhist_$requestId');
    expect(mirrored, isNotNull);
    final rawMeta = mirrored!['metadata'] as String?;
    expect(rawMeta, isNotNull);
    final meta = jsonDecode(rawMeta!) as Map<String, dynamic>;
    expect(meta['progress_content'], '先想了一下');
    expect(meta['collapsible_title'], 'Thinking');
    await incoming.close();
  });

  // 工作流节点的分片是广播-only：App 在后台断连时连 turn.started 一起丢，
  // 重连只回放 durable 的进度事件。占位行必须能按确定性 id 自己建出来，
  // 否则从抽屉进这条没结束的会话还是一片空白。
  test('message.updated 回放时按 id 建出运行中的流式占位', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 71;
    final channelId = 'psess_flow_run_$suffix';
    final agentId = 'agent-flow-$suffix';
    final turnId = 'flow-run-$suffix-a1';
    final placeholderId = 'hub-live-$turnId';

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: MemoryHubSeqStore(),
      fingerprintOf: (_) async => 'fp-flow-$suffix',
    );
    client.start();
    addTearDown(client.dispose);

    Map<String, dynamic> progress(String content, int seq) => {
          'seq': seq,
          'kind': 'message.updated',
          'channel_id': channelId,
          'agent_id': agentId,
          'data': {
            'id': placeholderId,
            'channel_id': channelId,
            'agent_id': agentId,
            'session_id': 'flow_run_$suffix',
            'turn_id': turnId,
            'content': content,
            'metadata': {'status': 'streaming'},
          },
        };

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {'type': 'hub_event', 'event': progress('正在写第一段…', 1)},
    ));
    Map<String, dynamic>? row;
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      row = await db.getMessageById(placeholderId);
      if (row != null) break;
    }
    expect(row, isNotNull, reason: 'turn.started 丢了也要能建出流式占位');
    expect(row!['content'], '正在写第一段…');
    expect(row['channel_id'], channelId);
    expect(row['sender_type'], 'agent');
    final meta = jsonDecode(row['metadata'] as String) as Map<String, dynamic>;
    expect(meta['status'], 'streaming');

    // 后续进度带的是整段正文，同一个 id 覆盖，不能多出第二条气泡。
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': progress('正在写第一段…第二段', 2),
      },
    ));
    Map<String, dynamic>? updated;
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      updated = await db.getMessageById(placeholderId);
      if (updated?['content'] == '正在写第一段…第二段') break;
    }
    expect(updated?['content'], '正在写第一段…第二段');
    final rows = await db.getChannelMessages(channelId);
    expect(rows.where((r) => r['id'] == placeholderId).length, 1);
    await incoming.close();
  });

  // 节流的 durable 进度会落后于在线设备已刷进库的正文；旧版主机还可能只发
  // 截断后的尾部。短快照绝不能把已经出字的正文往回覆盖。
  test('message.updated 的落后快照不回退已落库的流式正文', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 73;
    final channelId = 'psess_flow_tail_$suffix';
    final agentId = 'agent-tail-$suffix';
    final placeholderId = 'hub-live-flow-tail-$suffix-a1';

    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'Running',
        type: 'dm',
        memberIds: ['user', agentId],
        isPrivate: true,
      ),
      'user',
    );
    final fullText = '完整回答的前半段。' * 40;
    await db.createMessage(
      id: placeholderId,
      channelId: channelId,
      senderId: agentId,
      senderType: 'agent',
      senderName: 'A',
      content: fullText,
      metadata: const {'status': 'streaming'},
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final store = MemoryHubSeqStore();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: store,
      fingerprintOf: (_) async => 'fp-tail-$suffix',
    );
    client.start();
    addTearDown(client.dispose);

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 1,
          'kind': 'message.updated',
          'channel_id': channelId,
          'agent_id': agentId,
          'data': {
            'id': placeholderId,
            'channel_id': channelId,
            'agent_id': agentId,
            'session_id': 'flow_tail_$suffix',
            'turn_id': 'flow-tail-$suffix-a1',
            'content': '只剩半截的尾部',
            'metadata': {'status': 'streaming'},
          },
        },
      },
    ));
    // 游标写入说明这一帧已经 dispatch 完成，再断言才不是「事件还没到」的假绿。
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if ((store.values['fp-tail-$suffix'] ?? 0) >= 1) break;
    }
    expect((store.values['fp-tail-$suffix'] ?? 0) >= 1, isTrue,
        reason: '事件应已被处理');
    final row = await db.getMessageById(placeholderId);
    expect(row?['content'], fullText, reason: '落后/截断的快照不能盖掉全文');

    // 反过来，真正更长的新快照必须能推进正文（否则「较长者胜」会写成
    // 永远不动，测试就假绿了）。
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 2,
          'kind': 'message.updated',
          'channel_id': channelId,
          'agent_id': agentId,
          'data': {
            'id': placeholderId,
            'channel_id': channelId,
            'agent_id': agentId,
            'session_id': 'flow_tail_$suffix',
            'turn_id': 'flow-tail-$suffix-a1',
            'content': '$fullText又出了一段',
            'metadata': {'status': 'streaming'},
          },
        },
      },
    ));
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if ((store.values['fp-tail-$suffix'] ?? 0) >= 2) break;
    }
    expect((store.values['fp-tail-$suffix'] ?? 0) >= 2, isTrue);
    final grownRow = await db.getMessageById(placeholderId);
    expect(grownRow?['content'], '$fullText又出了一段');
    await incoming.close();
  });

  // durable 事件只写日志、30 秒后才补拉。回合早已收尾时回放它们不能重建
  // 幽灵 streaming 占位，否则重进页面会一直「正在输入」。
  test('已收尾回合的迟到进度不重建幽灵占位', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 79;
    final channelId = 'psess_flow_settled_$suffix';
    final agentId = 'agent-settled-$suffix';
    final turnId = 'flow-settled-$suffix-a1';
    final placeholderId = 'hub-live-$turnId';

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final store = MemoryHubSeqStore();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: store,
      fingerprintOf: (_) async => 'fp-settled-$suffix',
    );
    client.start();
    addTearDown(client.dispose);

    Map<String, dynamic> event(int seq, String kind, Map<String, dynamic> data) =>
        {
          'seq': seq,
          'kind': kind,
          'channel_id': channelId,
          'agent_id': agentId,
          'data': data,
        };

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': event(1, 'turn.finished', {
          'turn_id': turnId,
          'channel_id': channelId,
          'agent_id': agentId,
        }),
      },
    ));
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': event(2, 'message.updated', {
          'id': placeholderId,
          'channel_id': channelId,
          'agent_id': agentId,
          'session_id': 'flow_settled_$suffix',
          'turn_id': turnId,
          'content': '迟到的旧进度',
          'metadata': {'status': 'streaming'},
        }),
      },
    ));
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if ((store.values['fp-settled-$suffix'] ?? 0) >= 2) break;
    }
    expect(
      await db.getMessageById(placeholderId),
      isNull,
      reason: '已收尾的回合不能再被旧进度重建占位',
    );

    // 再补一条更晚的进度也一样：settled 是持久依据，不能靠「这一条来得晚」
    // 就把气泡复活。
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': event(3, 'message.updated', {
          'id': placeholderId,
          'channel_id': channelId,
          'agent_id': agentId,
          'session_id': 'flow_settled_$suffix',
          'turn_id': turnId,
          'content': '又一条迟到进度',
          'metadata': {'status': 'streaming'},
        }),
      },
    ));
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if ((store.values['fp-settled-$suffix'] ?? 0) >= 3) break;
    }
    expect((store.values['fp-settled-$suffix'] ?? 0) >= 3, isTrue);
    expect(await db.getMessageById(placeholderId), isNull);
    await incoming.close();
  });

  // 引擎等后台任务时会多次 end_turn，主机可能先发半段、再补终态全文；手机
  // 离线后 events_sync 重放也是同一条 message.created 先后两次。旧逻辑只合并
  // metadata 不碰 content，终态全文被 ConflictAlgorithm.ignore 丢掉，气泡永远
  // 停在「等待后台结果…」那半段。
  test('同一 id 的 message.created 重放终态全文时升级半段正文，只升不降', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 91;
    final channelId = 'dm_upgrade_$suffix';
    final agentId = 'agent-upgrade-$suffix';
    final rowId = 'a-upgrade-$suffix';
    const partial = '等待后台结果（两个代码探索 agent 正在分别扫 App 侧和 Rust 主机侧）。';
    final full = '$partial\n\n# App 支持小程序：实现拆解与开发包设计\n\n${'完整正文。' * 300}';

    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'Upgrade',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );
    await db.createMessage(
      id: rowId,
      channelId: channelId,
      senderId: agentId,
      senderType: 'agent',
      senderName: 'A',
      content: partial,
      metadata: const {'status': 'done', 'progress_content': '先扫代码'},
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final store = MemoryHubSeqStore();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: store,
      fingerprintOf: (_) async => 'fp-upgrade-$suffix',
    );
    client.start();
    addTearDown(client.dispose);

    void emitCreated(int seq, String content) {
      incoming.add(PeerControlEvent(
        peerId: 'peer-1',
        data: {
          'type': 'hub_event',
          'event': {
            'seq': seq,
            'kind': 'message.created',
            'channel_id': channelId,
            'agent_id': agentId,
            'data': {
              'id': rowId,
              'channel_id': channelId,
              'agent_id': agentId,
              'content': content,
              'type': 'text',
              'from': {'id': agentId, 'type': 'agent', 'name': 'A'},
            },
          },
        },
      ));
    }

    Future<void> drain(int minSeq) async {
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        if ((store.values['fp-upgrade-$suffix'] ?? 0) >= minSeq) break;
      }
    }

    // 更短的迟到快照不能把已有正文退回。
    emitCreated(1, '更短的旧快照');
    await drain(1);
    expect((await db.getMessageById(rowId))?['content'], partial);

    // 终态全文必须补进来。
    emitCreated(2, full);
    await drain(2);
    final row = await db.getMessageById(rowId);
    expect(row?['content'], full);
    final meta = jsonDecode(row!['metadata'] as String) as Map<String, dynamic>;
    expect(meta['progress_content'], '先扫代码',
        reason: '补正文不能整份盖掉已有的进度 metadata');
    await incoming.close();
  });

  // 手机在正文生成期间断连：App 30s 兜底会把半段占位标 finalized 保留下来，
  // 重连回放的 durable 快照已经累计到全文。settled 守卫必须继续挡住幽灵
  // streaming 气泡，但要把更长的正文补进已保留的那一行。
  test('已收尾保留的占位回放更长 durable 正文时补齐全文，不复活 streaming', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 92;
    final channelId = 'psess_settled_full_$suffix';
    final agentId = 'agent-settled-full-$suffix';
    final turnId = 'flow-full-$suffix-a1';
    final placeholderId = 'hub-live-$turnId';
    final full = '完整正文。' * 400;

    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'Settled Full',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );
    await db.createMessage(
      id: placeholderId,
      channelId: channelId,
      senderId: agentId,
      senderType: 'agent',
      senderName: 'A',
      content: '等待后台结果…',
      metadata: const {'status': 'done', 'finalized': true},
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final store = MemoryHubSeqStore();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: store,
      fingerprintOf: (_) async => 'fp-settled-full-$suffix',
    );
    client.start();
    addTearDown(client.dispose);

    Map<String, dynamic> event(int seq, String kind, Map<String, dynamic> data) => {
          'seq': seq,
          'kind': kind,
          'channel_id': channelId,
          'agent_id': agentId,
          'data': data,
        };

    Future<void> drain(int minSeq) async {
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        if ((store.values['fp-settled-full-$suffix'] ?? 0) >= minSeq) break;
      }
    }

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': event(1, 'turn.finished', {
          'turn_id': turnId,
          'channel_id': channelId,
          'agent_id': agentId,
        }),
      },
    ));
    await drain(1);

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': event(2, 'message.updated', {
          'id': placeholderId,
          'channel_id': channelId,
          'agent_id': agentId,
          'session_id': 'flow_full_$suffix',
          'turn_id': turnId,
          'content': full,
          'metadata': {'status': 'streaming'},
        }),
      },
    ));
    await drain(2);

    final row = await db.getMessageById(placeholderId);
    expect(row?['content'], full, reason: '重连回放必须把半段补成全文');
    final meta = jsonDecode(row!['metadata'] as String) as Map<String, dynamic>;
    expect(meta['finalized'], isTrue, reason: '不能把已收尾气泡退回 streaming');
    expect(meta['status'], 'done');
    await incoming.close();
  });

  // 冷启动：内存里的 settled 集合是空的，但库里还留着 30s 兜底 finalize 标
  // 记过的占位行。events_sync 回放的 durable 进度不能走常规分支把它改回
  // status: streaming、重新挂 live turn / 兜底计时器；只能把更长的正文补进去。
  test('冷启动后已收尾占位被回放时不复活 streaming', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 93;
    final channelId = 'psess_cold_settled_$suffix';
    final agentId = 'agent-cold-settled-$suffix';
    final turnId = 'flow-cold-$suffix-a1';
    final placeholderId = 'hub-live-$turnId';
    final full = '完整正文。' * 400;

    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'Cold Settled',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );
    await db.createMessage(
      id: placeholderId,
      channelId: channelId,
      senderId: agentId,
      senderType: 'agent',
      senderName: 'A',
      content: '等待后台结果…',
      metadata: const {'status': 'done', 'finalized': true},
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final store = MemoryHubSeqStore();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: store,
      fingerprintOf: (_) async => 'fp-cold-settled-$suffix',
    );
    client.start();
    addTearDown(client.dispose);

    // 不发 turn.finished：这个 client 实例的内存里根本没有 settled 状态，
    // 只能靠 DB 行上的 finalized 标记识别「已收尾保留的半段」。
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 1,
          'kind': 'message.updated',
          'channel_id': channelId,
          'agent_id': agentId,
          'data': {
            'id': placeholderId,
            'channel_id': channelId,
            'agent_id': agentId,
            'session_id': 'flow_cold_$suffix',
            'turn_id': turnId,
            'content': full,
            'metadata': {'status': 'streaming'},
          },
        },
      },
    ));
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if ((store.values['fp-cold-settled-$suffix'] ?? 0) >= 1) break;
    }

    final row = await db.getMessageById(placeholderId);
    expect(row?['content'], full, reason: '冷启动回放也要能把半段补成全文');
    final meta = jsonDecode(row!['metadata'] as String) as Map<String, dynamic>;
    expect(meta['finalized'], isTrue, reason: 'finalized 标记不能被回放盖掉');
    expect(meta['status'], 'done', reason: '已收尾气泡不能退回 streaming');
    expect(client.debugHasFinalizeTimer(turnId), isFalse,
        reason: '不能重新挂 30s 兜底计时器、复活 live turn');
    await incoming.close();
  });

  // P2-1：正文按事件 seq 分代，不再只靠长度猜哪一份是新的。
  test('终态 message.created 新的一代哪怕更短也取胜（主机订正 / 脱敏）', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 101;
    final channelId = 'dm_redaction_$suffix';
    final agentId = 'agent-redaction-$suffix';
    final rowId = 'a-redaction-$suffix';
    final original = '原始回答，包含一段后来被主机脱敏的内容。' * 20;
    const redacted = '订正后的短回答。';

    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'Redaction',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final store = MemoryHubSeqStore();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: store,
      fingerprintOf: (_) async => 'fp-redaction-$suffix',
    );
    client.start();
    addTearDown(client.dispose);

    void emitCreated(int seq, String content) {
      incoming.add(PeerControlEvent(
        peerId: 'peer-1',
        data: {
          'type': 'hub_event',
          'event': {
            'seq': seq,
            'kind': 'message.created',
            'channel_id': channelId,
            'agent_id': agentId,
            'data': {
              'id': rowId,
              'channel_id': channelId,
              'agent_id': agentId,
              'content': content,
              'type': 'text',
              'from': {'id': agentId, 'type': 'agent', 'name': 'A'},
            },
          },
        },
      ));
    }

    Future<void> drain(int minSeq) async {
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        if ((store.values['fp-redaction-$suffix'] ?? 0) >= minSeq) break;
      }
    }

    emitCreated(1, original);
    await drain(1);
    expect((await db.getMessageById(rowId))?['content'], original);

    emitCreated(2, redacted);
    await drain(2);
    final row = await db.getMessageById(rowId);
    expect(row?['content'], redacted, reason: '新的一代是权威，不能被旧长度挡住');
    final meta = jsonDecode(row!['metadata'] as String) as Map<String, dynamic>;
    expect(meta[hubContentSeqMetaKey], 2, reason: '版本要跟着升级');
    await incoming.close();
  });

  test('重置后回放的旧一代终态快照不盖回新答案', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 102;
    final channelId = 'dm_stale_final_$suffix';
    final agentId = 'agent-stale-final-$suffix';
    final rowId = 'a-stale-final-$suffix';
    const current = '新答案（短）';
    final stale = '上一代被丢弃的长答案。' * 200;

    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'Stale Final',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );
    await db.createMessage(
      id: rowId,
      channelId: channelId,
      senderId: agentId,
      senderType: 'agent',
      senderName: 'A',
      content: current,
      metadata: const {'status': 'done', hubContentSeqMetaKey: 100},
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final store = MemoryHubSeqStore();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: store,
      fingerprintOf: (_) async => 'fp-stale-final-$suffix',
    );
    client.start();
    addTearDown(client.dispose);

    // 游标已被主机重置，旧事件以 seq=1 重新回放；比库里那代（100）旧。
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 1,
          'kind': 'message.created',
          'channel_id': channelId,
          'agent_id': agentId,
          'data': {
            'id': rowId,
            'channel_id': channelId,
            'agent_id': agentId,
            'content': stale,
            'type': 'text',
            'from': {'id': agentId, 'type': 'agent', 'name': 'A'},
          },
        },
      },
    ));
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if ((store.values['fp-stale-final-$suffix'] ?? 0) >= 1) break;
    }

    final row = await db.getMessageById(rowId);
    expect(row?['content'], current, reason: '旧一代更长也不能盖回新答案');
    final meta = jsonDecode(row!['metadata'] as String) as Map<String, dynamic>;
    expect(meta[hubContentSeqMetaKey], 100, reason: '版本不能被旧事件降级');
    await incoming.close();
  });

  test('durable 进度的旧一代长快照不收，且版本标记不被整份回写抹掉', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 103;
    final channelId = 'psess_stale_progress_$suffix';
    final agentId = 'agent-stale-progress-$suffix';
    final turnId = 'flow-stale-$suffix-a1';
    final placeholderId = 'hub-live-$turnId';
    const current = '在线设备已经出字的半段';
    final stale = '上一代被丢弃的长进度。' * 200;

    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'Stale Progress',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );
    await db.createMessage(
      id: placeholderId,
      channelId: channelId,
      senderId: agentId,
      senderType: 'agent',
      senderName: 'A',
      content: current,
      metadata: const {'status': 'streaming', hubContentSeqMetaKey: 100},
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final store = MemoryHubSeqStore();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: store,
      fingerprintOf: (_) async => 'fp-stale-progress-$suffix',
    );
    client.start();
    addTearDown(client.dispose);

    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 1,
          'kind': 'message.updated',
          'channel_id': channelId,
          'agent_id': agentId,
          'data': {
            'id': placeholderId,
            'channel_id': channelId,
            'agent_id': agentId,
            'session_id': 'flow_stale_$suffix',
            'turn_id': turnId,
            'content': stale,
            'metadata': {'status': 'streaming'},
          },
        },
      },
    ));
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if ((store.values['fp-stale-progress-$suffix'] ?? 0) >= 1) break;
    }

    final row = await db.getMessageById(placeholderId);
    expect(row?['content'], current, reason: '旧一代 durable 快照不能回写正文');
    final meta = jsonDecode(row!['metadata'] as String) as Map<String, dynamic>;
    expect(meta[hubContentSeqMetaKey], 100,
        reason: '整份 metadata 回写不能把版本标记抹掉');
    expect(meta['status'], 'streaming');
    await incoming.close();
  });

  test('已收尾占位拒绝上一代更长的 durable 快照（retry 复用 turn_id）', () async {
    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch + 104;
    final channelId = 'psess_settled_stale_$suffix';
    final agentId = 'agent-settled-stale-$suffix';
    final turnId = 'flow-settled-stale-$suffix-a1';
    final placeholderId = 'hub-live-$turnId';
    const current = '重试后的新答案（短）';
    final stale = '上一代被丢弃的长答案。' * 200;

    await db.createChannel(
      Channel.withMemberIds(
        id: channelId,
        name: 'Settled Stale',
        type: 'dm',
        memberIds: ['user', agentId],
      ),
      'user',
    );
    await db.createMessage(
      id: placeholderId,
      channelId: channelId,
      senderId: agentId,
      senderType: 'agent',
      senderName: 'A',
      content: current,
      metadata: const {
        'status': 'done',
        'finalized': true,
        hubContentSeqMetaKey: 100,
      },
    );

    final incoming = StreamController<PeerControlEvent>.broadcast();
    final store = MemoryHubSeqStore();
    final client = HubEventClient(
      events: incoming.stream,
      send: (_, __) async => true,
      seqStore: store,
      fingerprintOf: (_) async => 'fp-settled-stale-$suffix',
    );
    client.start();
    addTearDown(client.dispose);

    // 不发 turn.finished：靠库里的 finalized 识别已收尾（冷启动路径）。
    incoming.add(PeerControlEvent(
      peerId: 'peer-1',
      data: {
        'type': 'hub_event',
        'event': {
          'seq': 1,
          'kind': 'message.updated',
          'channel_id': channelId,
          'agent_id': agentId,
          'data': {
            'id': placeholderId,
            'channel_id': channelId,
            'agent_id': agentId,
            'session_id': 'flow_settled_stale_$suffix',
            'turn_id': turnId,
            'content': stale,
            'metadata': {'status': 'streaming'},
          },
        },
      },
    ));
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if ((store.values['fp-settled-stale-$suffix'] ?? 0) >= 1) break;
    }

    final row = await db.getMessageById(placeholderId);
    expect(row?['content'], current, reason: '旧一代更长也不能盖回重试后的答案');
    final meta = jsonDecode(row!['metadata'] as String) as Map<String, dynamic>;
    expect(meta['finalized'], isTrue);
    expect(meta[hubContentSeqMetaKey], 100);
    await incoming.close();
  });
}

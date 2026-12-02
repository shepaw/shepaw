import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shepaw/controllers/chat_controller.dart';
import 'package:shepaw/peer/pouch_turn_relay.dart';
import 'package:shepaw/peer/services/peer_agent_client_service.dart';
import 'package:shepaw/peer/services/session_runtime_mirror.dart';
import 'package:shepaw/service_locator.dart' show getIt;
import 'package:shepaw/services/local_database_service.dart';

import '../storage/test_harness.dart';

/// 队列控制面的强确认闭环：op uuid 匹配、快照落地、超时 / 换袋子收口，
/// 以及队列满 / 跨端删除在 relay 和 client service 两侧的可辨别错误。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final relay = PouchTurnRelay.instance;
  final svc = PeerAgentClientService.instance;
  SessionRuntimeMirror? previousMirror;
  late SessionRuntimeMirror mirror;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await StorageTestHarness.init();
    if (!getIt.isRegistered<LocalDatabaseService>()) {
      getIt.registerSingleton<LocalDatabaseService>(LocalDatabaseService());
    }
  });

  setUp(() async {
    previousMirror = getIt.isRegistered<SessionRuntimeMirror>()
        ? getIt<SessionRuntimeMirror>()
        : null;
    if (previousMirror != null) {
      await getIt.unregister<SessionRuntimeMirror>();
    }
    mirror = SessionRuntimeMirror();
    getIt.registerSingleton<SessionRuntimeMirror>(mirror);
    relay.resetForPouchSwitch();
    relay.debugSendControlOverride = null;
    svc.debugSendControlOverride = null;
    svc.debugDeletedInflightIds = <String>[];
  });

  tearDown(() async {
    relay.debugSendControlOverride = null;
    relay.resetForPouchSwitch();
    svc.debugSendControlOverride = null;
    svc.debugDeletedInflightIds = null;
    await getIt.unregister<SessionRuntimeMirror>();
    mirror.dispose();
    if (previousMirror != null) {
      getIt.registerSingleton<SessionRuntimeMirror>(previousMirror!);
    }
  });

  Future<void> waitUntil(bool Function() ready) async {
    for (var i = 0; i < 200; i++) {
      if (ready()) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('条件在 2s 内没有满足');
  }

  Map<String, dynamic> snapshot({
    int revision = 7,
    List<Map<String, dynamic>>? queue,
    String hubId = 'hub-a',
    String sessionKey = 'agent:a:s1',
  }) =>
      <String, dynamic>{
        'session_key': sessionKey,
        'revision': revision,
        'state': 'idle',
        'turn_id': '',
        'queue': queue ??
            <Map<String, dynamic>>[
              <String, dynamic>{
                'request_id': 'q2',
                'position': 1,
                'preview': '第二条',
                'content': '第二条',
              },
            ],
        'at': 1700,
        'hub_id': hubId,
      };

  Map<String, dynamic> queuedItem(String id) => <String, dynamic>{
        'request_id': id,
        'position': 1,
        'preview': '正文$id',
        'content': '正文$id',
      };

  test('mutateQueue 只认匹配 opId 的 queue_ack 并把快照喂给 mirror', () async {
    // 先确立 hub 身份：迟到 / 别的设备的 ACK 快照一律先喂给 mirror，由
    // mirror 自己的 hub 身份闸门拒绝不属于这台主机的帧。
    mirror.reconcileTo(const <Map<String, dynamic>>[], hubId: 'hub-a');
    final frames = <Map<String, dynamic>>[];
    relay.debugSendControlOverride = (peerId, frame) async {
      frames.add(Map<String, dynamic>.from(frame));
      return true;
    };
    final ackSnapshot = snapshot();
    final future = relay.mutateQueue(
      hostPeerId: 'host-1',
      channelId: 'ch-1',
      op: 'remove',
      sessionKey: 'agent:a:s1',
      itemId: 'q1',
      itemIds: const <String>['q1'],
      targetIndex: 0,
      timeout: const Duration(seconds: 1),
    );
    await pumpEventQueue();
    expect(frames.single['type'], 'pouch_session_queue');
    expect(frames.single['session_key'], 'agent:a:s1');
    expect(frames.single['item_ids'], <String>['q1']);
    expect(frames.single['target_index'], 0);
    final opId = frames.single['request_id'] as String;
    expect(relay.debugPendingQueueOpIds, <String>[opId]);

    var settled = false;
    unawaited(future.then((_) => settled = true));
    relay.onEvent(<String, dynamic>{
      'request_id': 'another-op',
      'kind': 'queue_ack',
      'status': 'ok',
      'snapshot': snapshot(revision: 99, hubId: 'hub-b'),
    });
    await pumpEventQueue();
    expect(settled, isFalse, reason: '不是这次 op 的 ACK 不能提前收口');
    expect(mirror.stateFor('agent:a:s1').revision, 0,
        reason: '别的 hub 的迟到快照不能污染本机镜像');

    relay.onEvent(<String, dynamic>{
      'request_id': opId,
      'kind': 'queue_ack',
      'status': 'ok',
      'affected_ids': <String>['q1'],
      'snapshot': ackSnapshot,
      'message': null,
    });
    final ack = await future;
    expect(ack.status, 'ok');
    expect(ack.changed, isTrue);
    expect(ack.accepted, isTrue);
    expect(ack.alreadyStarted, isFalse);
    expect(ack.affectedIds, <String>['q1']);
    expect(ack.snapshot?['revision'], 7);
    expect(mirror.stateFor('agent:a:s1').revision, 7);
    expect(relay.debugPendingQueueOpIds, isEmpty);
  });

  test('mutateQueue 超时抛错后迟到的 queue_ack 仍收敛镜像且不误伤回合', () async {
    final frames = <Map<String, dynamic>>[];
    relay.debugSendControlOverride = (peerId, frame) async {
      frames.add(Map<String, dynamic>.from(frame));
      return true;
    };
    // 主机把 rev 推到 8 并广播丢了：本机 raw 还停在 rev7 的 q1。
    // 用户点删除、主机回 not_found（不会再广播 session.state），但帧迟到。
    mirror.apply(snapshot(
      revision: 7,
      queue: <Map<String, dynamic>>[queuedItem('q1')],
    ));
    final shield = mirror.registerQueueMutation(
      sessionKey: 'agent:a:s1',
      kind: QueueMutationKind.remove,
      targetIds: const <String>['q1'],
    );
    expect(mirror.stateFor('agent:a:s1').queue, isEmpty);

    final future = relay.mutateQueue(
      hostPeerId: 'host-1',
      channelId: 'ch-1',
      op: 'remove',
      itemId: 'q1',
      itemIds: const <String>['q1'],
      // 20ms 代表正式环境里的 6s 超时；ACK 在它之后才到。
      timeout: const Duration(milliseconds: 20),
    );
    await expectLater(future, throwsA(isA<TimeoutException>()));
    expect(relay.debugPendingQueueOpIds, isEmpty);
    // 控制器按失败回滚护盾，q1 会短暂回弹。
    mirror.settleQueueMutation(shield, success: false);
    expect(mirror.stateFor('agent:a:s1').queue.single.requestId, 'q1');

    final opId = frames.single['request_id'] as String;
    final turnFuture = relay.debugSeedRelayPending(requestId: 'late-ack-turn');
    expect(
      () => relay.onEvent(<String, dynamic>{
        'request_id': opId,
        'kind': 'queue_ack',
        'status': 'not_found',
        'affected_ids': <String>[],
        'snapshot': snapshot(revision: 8, queue: <Map<String, dynamic>>[]),
      }),
      returnsNormally,
      reason: '迟到的 ACK 不能再 complete 已被摘掉的 completer',
    );
    await pumpEventQueue();
    expect(mirror.stateFor('agent:a:s1').queue, isEmpty,
        reason: '迟到的 not_found 快照是唯一收敛源');
    expect(mirror.stateFor('agent:a:s1').revision, 8);
    expect(relay.debugPendingQueueOpIds, isEmpty);
    expect(relay.isWatching('late-ack-turn'), isTrue,
        reason: 'op uuid 的 ACK 不能把同进程其它回合收口');
    relay.onEvent(<String, dynamic>{
      'request_id': 'late-ack-turn',
      'kind': 'done',
    });
    await expectLater(turnFuture, completes);
  });

  test('旧主机 queue_ok / error 兼容为 ok / error', () async {
    final frames = <Map<String, dynamic>>[];
    relay.debugSendControlOverride = (peerId, frame) async {
      frames.add(Map<String, dynamic>.from(frame));
      return true;
    };
    final okFuture = relay.mutateQueue(
      hostPeerId: 'host-1',
      channelId: 'ch-1',
      op: 'remove',
      itemId: 'q1',
    );
    await pumpEventQueue();
    final okId = frames.last['request_id'] as String;
    relay.onEvent(<String, dynamic>{
      'request_id': okId,
      'kind': 'queue_ok',
    });
    final okAck = await okFuture;
    expect(okAck.status, 'ok');
    expect(okAck.accepted, isTrue);
    expect(okAck.snapshot, isNull);

    final errFuture = relay.mutateQueue(
      hostPeerId: 'host-1',
      channelId: 'ch-1',
      op: 'edit',
      itemId: 'q1',
      content: '新正文',
    );
    await pumpEventQueue();
    final errId = frames.last['request_id'] as String;
    relay.onEvent(<String, dynamic>{
      'request_id': errId,
      'kind': 'error',
      'message': '主机内部失败',
    });
    final errAck = await errFuture;
    expect(errAck.status, 'error');
    expect(errAck.accepted, isFalse);
    expect(errAck.message, '主机内部失败');
    expect(relay.debugPendingQueueOpIds, isEmpty);
  });

  test('旧主机 queue_ok 只解除本地等待、不证明删除（草稿不回填），迟到 queue_ack 快照仍收敛',
      () async {
    final frames = <Map<String, dynamic>>[];
    relay.debugSendControlOverride = (peerId, frame) async {
      frames.add(Map<String, dynamic>.from(frame));
      // mutateQueue 先登记 opId 再发帧，同步回包能真实走完 ACK 路径。
      relay.onEvent(<String, dynamic>{
        'request_id': frame['request_id'],
        'kind': 'queue_ok',
      });
      return true;
    };
    mirror.apply(snapshot(
      revision: 7,
      queue: <Map<String, dynamic>>[queuedItem('q1'), queuedItem('q2')],
    ));

    // 1) 回执语义：老主机只要认识 op 名就回 queue_ok，空队列 clear / 迟到的
    // remove 也回。它不能算 removed，只能算「可以停止本地等待」。
    final legacyAck = await relay.mutateQueue(
      hostPeerId: 'host-1',
      channelId: 'ch-1',
      op: 'remove',
      sessionKey: 'agent:a:s1',
      itemId: 'q1',
      itemIds: const <String>['q1'],
    );
    expect(frames.single['type'], 'pouch_session_queue');
    expect(legacyAck.status, 'ok');
    expect(legacyAck.legacyOk, isTrue);
    expect(legacyAck.affectedIds, isEmpty);
    expect(legacyAck.snapshot, isNull);
    expect(legacyAck.removedAttachments, isEmpty);
    expect(legacyAck.removed, isFalse,
        reason: 'queue_ok 不保证删过条目，不能驱动草稿 / 附件回填或 gone');
    expect(legacyAck.releaseLocalWaits, isTrue,
        reason: '但足以停止本地等待，否则发送 Future 挂到 25h watchdog');
    expect(const QueueMutationAck(status: 'ok').removed, isFalse);
    expect(const QueueMutationAck(status: 'ok').releaseLocalWaits, isFalse,
        reason: 'v2 queue_ack 没有 affectedIds 时也不能释放');
    expect(
      const QueueMutationAck(
        status: 'ok',
        affectedIds: <String>['q1'],
      ).removed,
      isTrue,
    );

    // 2) 控制器 seam：真实跑一次撤回。legacyOk 必须解开本机在途等待，
    // 但绝不能把 q1 的正文 / 附件放回输入框（旧的 removed=true 就会）。
    const cid = 'psess_legacy_ok';
    final controller = ChatController(
      agentId: 'legacy-agent',
      initialAgentName: 'A1',
      initialChannelId: cid,
      getUserId: () => 'u',
      getUserName: () => 'U',
    );
    addTearDown(controller.dispose);
    controller.currentChannelId = cid;
    controller.debugSkipReloadsForTest = true;
    controller.debugAgentSourcePeerId = 'peer-legacy';
    final key = controller.sessionRuntimeKey!;
    mirror.apply(snapshot(
      sessionKey: key,
      revision: 7,
      queue: <Map<String, dynamic>>[queuedItem('q1')],
    ));
    final wait = svc.debugSeedPendingTurn(
      requestId: 'q1',
      peerId: 'peer-legacy',
      channelId: cid,
    );
    addTearDown(svc.debugClearPendingForTest);
    final events = <ChatEvent>[];
    final subscription = controller.events.listen(events.add);
    addTearDown(subscription.cancel);

    final restored = await controller.withdrawQueuedMessageAsync('q1');
    // 事件总线异步投递：先让微任务落地再断言有没有 Restore 事件。
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(restored, isFalse, reason: 'removed=false 的撤回不能报告成功');
    expect(events.whereType<RestoreQueueToComposerEvent>(), isEmpty,
        reason: '旧的 removed=true 会把 q1 全文塞回输入框，诱导重复发送');
    await expectLater(
      wait.timeout(const Duration(seconds: 1)),
      completes,
      reason: '控制器必须按 ack.releaseLocalWaits 解开本机等待',
    );
    expect(svc.hasInflightForChannel(cid), isFalse);

    // 3) 超时后迟到的 queue_ack 带权威快照，仍是唯一的收敛源。
    relay.debugSendControlOverride = (peerId, frame) async {
      frames.add(Map<String, dynamic>.from(frame));
      return true;
    };
    final lateFuture = relay.mutateQueue(
      hostPeerId: 'host-1',
      channelId: 'ch-1',
      op: 'remove',
      sessionKey: 'agent:a:s1',
      itemId: 'q2',
      itemIds: const <String>['q2'],
      timeout: const Duration(milliseconds: 20),
    );
    await pumpEventQueue();
    final lateId = frames.last['request_id'] as String;
    await expectLater(lateFuture, throwsA(isA<TimeoutException>()));
    expect(relay.debugPendingQueueOpIds, isEmpty);
    expect(
      () => relay.onEvent(<String, dynamic>{
        'request_id': lateId,
        'kind': 'queue_ack',
        'status': 'ok',
        'affected_ids': <String>['q2'],
        'snapshot': snapshot(revision: 8, queue: <Map<String, dynamic>>[]),
      }),
      returnsNormally,
    );
    await pumpEventQueue();
    expect(mirror.stateFor('agent:a:s1').revision, 8);
    expect(mirror.stateFor('agent:a:s1').queue, isEmpty,
        reason: '迟到 ACK 的权威快照照样收敛镜像');
    expect(relay.debugPendingQueueOpIds, isEmpty);
  });

  test('queue_dropped 不越过 relay 守卫：已收正文的 running 回合不被 service 丢弃',
      () async {
    const id = 'dup-running-1';
    final svcFuture = svc.debugSeedPendingTurn(
      requestId: id,
      peerId: 'peer-1',
      channelId: 'ch-dup',
    );
    final relayFuture = relay.debugSeedRelayPending(requestId: id);
    var relayCompleted = false;
    var svcCompleted = false;
    unawaited(relayFuture.then((_) => relayCompleted = true));
    unawaited(svcFuture.then((_) => svcCompleted = true));

    relay.onSessionAck(<String, dynamic>{
      'request_id': id,
      'disposition': 'queued',
    });
    relay.onEvent(<String, dynamic>{
      'request_id': id,
      'kind': 'chunk',
      'chunk': '已经流出的正文',
      'offset': 0,
    });
    // running 快照丢帧：mirror 查不到这条，单靠 isRequestRunning 会误放。
    expect(mirror.isRequestRunning(id), isFalse);
    final flags = relay.debugPendingFlags(id);
    expect(flags?.hostQueued, isFalse,
        reason: 'chunk 进度帧已经解除排队标记');
    expect(flags!.receivedContentLength, greaterThan(0));
    expect(relay.canDiscardQueuedTurn(id), isFalse);
    expect(relay.canDiscardQueuedTurn('no-such-turn'), isTrue,
        reason: 'relay 没有在途回合时没有可孤儿化的东西');
    expect(relay.debugPendingFlags('no-such-turn'), isNull);

    svc.debugInjectControlForTest(
      'pouch_turn_event',
      <String, dynamic>{
        'request_id': id,
        'kind': 'queue_dropped',
        'end_reason': 'cancelled',
        'session_key': 'agent:a:s1',
      },
      peerId: 'peer-1',
    );
    await pumpEventQueue();
    expect(relayCompleted, isFalse,
        reason: 'service 先跑的 releaseQueuedLocalWaits 不能无条件 discardPending');
    expect(svcCompleted, isFalse);
    expect(relay.isWatching(id), isTrue);
    expect(svc.hasInflightForChannel('ch-dup'), isTrue);

    // 回合自己收尾时 done 仍能解开 relay 的 completer。
    relay.onEvent(<String, dynamic>{'request_id': id, 'kind': 'done'});
    await expectLater(relayFuture, completes);
    svc.debugClearPendingForTest();
  });

  test('session_ack{queued} 丢帧时 queue_dropped 同时解开 service 与 relay 等待',
      () async {
    const id = 'queued-ack-lost';
    // 单播回执整帧丢失：两端都只挂着「已发出、还没任何主机帧」的在途回合。
    final svcFuture = svc.debugSeedPendingTurn(
      requestId: id,
      peerId: 'peer-1',
      channelId: 'ch-ack-lost',
    );
    final relayFuture = relay.debugSeedRelayPending(requestId: id);
    final flags = relay.debugPendingFlags(id);
    expect(flags, isNotNull);
    expect(flags!.hostQueued, isFalse);
    expect(flags.heardFromHost, isFalse);
    expect(flags.receivedContentLength, 0);
    expect(mirror.isRequestRunning(id), isFalse);
    expect(relay.canDiscardQueuedTurn(id), isTrue,
        reason: 'queue_dropped 自己就是主机移除证据，不能等 hostQueued');

    var svcCompleted = false;
    var relayCompleted = false;
    unawaited(svcFuture.then((_) => svcCompleted = true));
    unawaited(relayFuture.then((_) => relayCompleted = true));

    // 走 service 的真实 control handler：releaseQueuedLocalWaits → relay.onEvent。
    svc.debugInjectControlForTest(
      'pouch_turn_event',
      <String, dynamic>{
        'request_id': id,
        'kind': 'queue_dropped',
        'end_reason': 'cancelled',
        'session_key': 'agent:a:s1',
      },
      peerId: 'peer-1',
    );
    await pumpEventQueue();
    expect(svcCompleted, isTrue, reason: 'service 的等待不能被旧 hostQueued 闸门挂死');
    expect(relayCompleted, isTrue, reason: 'relay 的 queue_dropped 守卫必须同源放行');
    await expectLater(
      svcFuture.timeout(const Duration(seconds: 1)),
      completes,
    );
    await expectLater(
      relayFuture.timeout(const Duration(seconds: 1)),
      completes,
    );
    expect(svc.hasInflightForChannel('ch-ack-lost'), isFalse);
    expect(relay.isWatching(id), isFalse);
    expect(relay.debugPendingFlags(id), isNull,
        reason: 'relay 的 _pending 槽位也要被摘掉');
    svc.debugClearPendingForTest();
  });

  test('resetForPouchSwitch 以 error ack 收口在途队列改动', () async {
    final frames = <Map<String, dynamic>>[];
    relay.debugSendControlOverride = (peerId, frame) async {
      frames.add(Map<String, dynamic>.from(frame));
      return true;
    };
    final future = relay.mutateQueue(
      hostPeerId: 'host-1',
      channelId: 'ch-1',
      op: 'reorder',
      itemIds: const <String>['q1'],
      targetIndex: 0,
    );
    await pumpEventQueue();
    expect(frames.single['request_id'], isA<String>());
    relay.resetForPouchSwitch();
    final ack = await future;
    expect(ack.status, 'error');
    expect(ack.message, '换了储物袋');
    expect(relay.debugPendingQueueOpIds, isEmpty);
  });

  test('换袋子后迟到的 queue_ack 不会复活已完成的 completer', () async {
    final frames = <Map<String, dynamic>>[];
    relay.debugSendControlOverride = (peerId, frame) async {
      frames.add(Map<String, dynamic>.from(frame));
      return true;
    };
    final future = relay.mutateQueue(
      hostPeerId: 'host-1',
      channelId: 'ch-1',
      op: 'remove',
      itemId: 'q1',
      itemIds: const <String>['q1'],
    );
    await pumpEventQueue();
    final opId = frames.single['request_id'] as String;
    relay.resetForPouchSwitch();
    expect((await future).status, 'error');
    expect(
      () => relay.onEvent(<String, dynamic>{
        'request_id': opId,
        'kind': 'queue_ack',
        'status': 'ok',
        'affected_ids': const <String>['q1'],
        'snapshot': snapshot(revision: 9, queue: <Map<String, dynamic>>[]),
      }),
      returnsNormally,
      reason: 'completed 的 completer 不能再 complete 一次',
    );
    await pumpEventQueue();
    expect(relay.debugPendingQueueOpIds, isEmpty);
    expect(mirror.stateFor('agent:a:s1').revision, 9);
  });

  test('queue_ack 记录来源 peerId；accepted 与 removed 语义分开', () async {
    final frames = <Map<String, dynamic>>[];
    relay.debugSendControlOverride = (peerId, frame) async {
      frames.add(Map<String, dynamic>.from(frame));
      return true;
    };
    final future = relay.mutateQueue(
      hostPeerId: 'host-b',
      channelId: 'ch-1',
      op: 'remove',
      itemId: 'q1',
      itemIds: const <String>['q1'],
    );
    await pumpEventQueue();
    final opId = frames.single['request_id'] as String;
    svc.debugInjectControlForTest(
      'pouch_turn_event',
      <String, dynamic>{
        'request_id': opId,
        'kind': 'queue_ack',
        'status': 'not_found',
        'affected_ids': <String>[],
        'snapshot': snapshot(revision: 7),
      },
      peerId: 'peer-b',
    );
    final ack = await future;
    expect(ack.status, 'not_found');
    expect(ack.accepted, isTrue, reason: 'accepted 语义保持不变');
    expect(ack.removed, isFalse, reason: '没有 affectedIds 就不能释放本地等待');
    expect(
      const QueueMutationAck(status: 'ok', affectedIds: <String>['q1']).removed,
      isTrue,
    );
    expect(mirror.stateFor('agent:a:s1').hostPeerId, 'peer-b',
        reason: 'ACK 快照要归到回执来自的那台主机');
  });

  test('queue_ack 的 removed_attachments 只收合法 pouch:// 配对并补齐文件名',
      () async {
    relay.debugSendControlOverride = (peerId, frame) async {
      relay.onEvent(<String, dynamic>{
        'request_id': frame['request_id'],
        'kind': 'queue_ack',
        'status': 'ok',
        'affected_ids': <String>['q-att'],
        'removed_attachments': <Object?>[
          <String, dynamic>{
            'file_name': 'a.pdf',
            'pouch_uri': 'pouch://p/a.pdf',
          },
          <String, dynamic>{'pouch_uri': 'pouch://p/b.png'}, // 缺文件名
          <String, dynamic>{
            'file_name': '',
            'pouch_uri': 'pouch://p/c.png',
          }, // 空文件名
          <String, dynamic>{
            'file_name': 7,
            'pouch_uri': 'pouch://p/d.png',
          }, // 非字符串文件名
          <String, dynamic>{
            'file_name': 'e.png',
            'pouch_uri': 'file:///tmp/e.png',
          }, // 非 pouch://
          <String, dynamic>{
            'file_name': 'f.png',
            'pouch_uri': '',
          }, // 空 uri
          <String, dynamic>{'file_name': 'g.png'}, // 缺 uri
          'not-a-map',
          42,
          <String, dynamic>{
            'file_name': 'h.png',
            'pouch_uri': 'pouch://p/h.png',
            'extra': 'ignored',
          },
        ],
        'snapshot': snapshot(revision: 8),
      });
      return true;
    };
    final ack = await relay.mutateQueue(
      hostPeerId: 'host-1',
      channelId: 'ch-1',
      op: 'remove',
      sessionKey: 'agent:a:s1',
      itemId: 'q-att',
      itemIds: const <String>['q-att'],
    );
    expect(ack.removed, isTrue);
    expect(ack.releaseLocalWaits, isTrue);
    expect(ack.removedAttachments, <Map<String, dynamic>>[
      <String, dynamic>{'file_name': 'a.pdf', 'pouch_uri': 'pouch://p/a.pdf'},
      <String, dynamic>{'file_name': '附件', 'pouch_uri': 'pouch://p/b.png'},
      <String, dynamic>{'file_name': '附件', 'pouch_uri': 'pouch://p/c.png'},
      <String, dynamic>{'file_name': '附件', 'pouch_uri': 'pouch://p/d.png'},
      <String, dynamic>{'file_name': 'h.png', 'pouch_uri': 'pouch://p/h.png'},
    ], reason: '脏值跳过、缺名字兜底、只保留成对字段给撤回路径');

    // 老主机 / edit / move / noop 都没有该字段；字段类型不对也不能凭空造附件。
    expect(const QueueMutationAck(status: 'ok').removedAttachments, isEmpty);
    relay.debugSendControlOverride = (peerId, frame) async {
      relay.onEvent(<String, dynamic>{
        'request_id': frame['request_id'],
        'kind': 'queue_ack',
        'status': 'noop',
        'removed_attachments': 'not-a-list',
      });
      return true;
    };
    final noopAck = await relay.mutateQueue(
      hostPeerId: 'host-1',
      channelId: 'ch-1',
      op: 'move',
      itemId: 'q-att',
    );
    expect(noopAck.status, 'noop');
    expect(noopAck.removedAttachments, isEmpty);
    expect(noopAck.removed, isFalse);
    expect(noopAck.releaseLocalWaits, isFalse);
    expect(relay.debugPendingQueueOpIds, isEmpty);
  });

  test('queue_dropped 释放本机等待并收口 relay 的 _pending 排队回合', () async {
    final svcFuture = svc.debugSeedPendingTurn(
      requestId: 'dropped-1',
      peerId: 'peer-1',
      channelId: 'ch-drop',
    );
    // relay 自己的 _pending 也要真被这次定向终止收掉：只靠 service 的
    // discardPending 不会移除槽位，删掉 relay 的 queue_dropped 分支会挂死。
    final relayFuture = relay.debugSeedRelayPending(requestId: 'dropped-1');
    relay.onSessionAck(<String, dynamic>{
      'request_id': 'dropped-1',
      'disposition': 'queued',
    });
    expect(relay.isWatching('dropped-1'), isTrue);
    svc.debugInjectControlForTest(
      'pouch_turn_event',
      <String, dynamic>{
        'request_id': 'dropped-1',
        'kind': 'queue_dropped',
        'end_reason': 'cancelled',
        'session_key': 'agent:a:s1',
      },
      peerId: 'peer-1',
    );
    final result = await svcFuture;
    expect(result.metadata?['queue_dropped'], isTrue);
    expect(svc.hasInflightForChannel('ch-drop'), isFalse);
    await expectLater(relayFuture, completes);
    expect(relay.isWatching('dropped-1'), isFalse,
        reason: 'relay 的 queue_dropped 分支必须把排队回合从 _pending 摘掉');
  });

  test('queue_dropped 不会掐断已经流出正文的 running 回合', () async {
    final turnFuture = relay.debugSeedRelayPending(requestId: 'running-1');
    relay.onSessionAck(<String, dynamic>{
      'request_id': 'running-1',
      'disposition': 'queued',
    });
    relay.onEvent(<String, dynamic>{
      'request_id': 'running-1',
      'kind': 'chunk',
      'chunk': '已经开跑的正文',
      'offset': 0,
    });
    relay.onEvent(<String, dynamic>{
      'request_id': 'running-1',
      'kind': 'queue_dropped',
      'end_reason': 'cancelled',
      'session_key': 'agent:a:s1',
    });
    var completed = false;
    unawaited(turnFuture.then((_) => completed = true));
    await pumpEventQueue();
    expect(completed, isFalse);
    expect(relay.isWatching('running-1'), isTrue);
    relay.onEvent(<String, dynamic>{
      'request_id': 'running-1',
      'kind': 'done',
    });
    await expectLater(turnFuture, completes);
  });

  test('session_ack 队列满拒收在 relay 与 client service 都保留 QueueFullException',
      () async {
    final relayFuture = relay.debugSeedRelayPending(requestId: 'qf-relay');
    relay.onSessionAck(<String, dynamic>{
      'request_id': 'qf-relay',
      'disposition': 'rejected',
      'code': 'queue_full',
      'message': '这路会话已经有 50 条消息在排队',
    });
    await expectLater(
      relayFuture,
      throwsA(predicate(
        (error) =>
            error is QueueFullException && error.message.contains('50 条消息在排队'),
        'relay 侧要能识别 QueueFullException',
      )),
    );

    final svcFuture = svc.debugSeedPendingTurn(
      requestId: 'qf-service',
      peerId: 'peer-1',
      channelId: 'ch-queue-full',
    );
    svc.debugInjectControlForTest(
      'session_ack',
      <String, dynamic>{
        'request_id': 'qf-service',
        'disposition': 'rejected',
        'code': 'queue_full',
        'message': '这路会话已经有 50 条消息在排队',
      },
      peerId: 'peer-1',
    );
    await expectLater(
      svcFuture,
      throwsA(predicate(
        (error) =>
            error is QueueFullException && '$error'.contains('50 条消息在排队'),
        'client service 侧要能识别 QueueFullException',
      )),
    );
  });

  test('forwardDm / forwardGroup 的 onQueued 只在 session_ack{queued} 触发',
      () async {
    final frames = <Map<String, dynamic>>[];
    relay.debugSendControlOverride = (peerId, frame) async {
      frames.add(Map<String, dynamic>.from(frame));
      return true;
    };

    var dmQueued = 0;
    final dmFuture = relay.forwardDm(
      hostPeerId: 'host-1',
      agentId: 'she-builtin-agent-001',
      content: '惜宝 DM',
      userId: 'u1',
      userName: '我',
      channelId: 'dm_she_1',
      onQueued: () => dmQueued++,
    );
    await waitUntil(() => frames.any((f) => f['type'] == 'pouch_dm_turn'));
    final dmId = frames.last['request_id'] as String;
    relay.onSessionAck(<String, dynamic>{
      'request_id': dmId,
      'disposition': 'started',
    });
    expect(dmQueued, 0);
    relay.onSessionAck(<String, dynamic>{
      'request_id': dmId,
      'disposition': 'queued',
    });
    expect(dmQueued, 1);
    // 单播 session_ack 丢帧后主机会重发：同一 request_id 的第二份 queued
    // 不能再把乐观气泡 / 本地 DB 行撤一次。
    relay.onSessionAck(<String, dynamic>{
      'request_id': dmId,
      'disposition': 'queued',
    });
    expect(dmQueued, 1, reason: 'onQueued 必须恰好触发一次');
    relay.onEvent(<String, dynamic>{'request_id': dmId, 'kind': 'done'});
    await dmFuture;

    var groupQueued = 0;
    final groupFuture = relay.forwardGroup(
      hostPeerId: 'host-1',
      channelId: 'group_g1',
      content: '群消息',
      userId: 'u1',
      userName: '我',
      onQueued: () => groupQueued++,
    );
    await waitUntil(() => frames.any((f) => f['type'] == 'pouch_group_turn'));
    final groupId = frames.lastWhere(
      (f) => f['type'] == 'pouch_group_turn',
    )['request_id'] as String;
    relay.onSessionAck(<String, dynamic>{
      'request_id': groupId,
      'disposition': 'queued',
    });
    relay.onSessionAck(<String, dynamic>{
      'request_id': groupId,
      'disposition': 'queued',
    });
    expect(groupQueued, 1);
    relay.onEvent(<String, dynamic>{'request_id': groupId, 'kind': 'done'});
    await groupFuture;

    // rejected 是主机拒收（队列满），不是「已排队」：回调不能触发，且要把
    // QueueFullException 原样交回发送方。
    var rejectedQueued = 0;
    final rejectedFuture = relay.forwardDm(
      hostPeerId: 'host-1',
      agentId: 'she-builtin-agent-001',
      content: '惜宝 DM 拒收',
      userId: 'u1',
      userName: '我',
      channelId: 'dm_she_1',
      onQueued: () => rejectedQueued++,
    );
    bool rejectedFrame(Map<String, dynamic> frame) =>
        frame['type'] == 'pouch_dm_turn' && frame['content'] == '惜宝 DM 拒收';
    await waitUntil(() => frames.any(rejectedFrame));
    final rejectedId = frames.lastWhere(rejectedFrame)['request_id'] as String;
    relay.onSessionAck(<String, dynamic>{
      'request_id': rejectedId,
      'disposition': 'rejected',
      'code': 'queue_full',
      'message': '这路会话已经排满',
    });
    await expectLater(rejectedFuture, throwsA(isA<QueueFullException>()));
    expect(rejectedQueued, 0, reason: 'rejected 不能当成 queued 触发撤回');
  });
}

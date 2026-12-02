import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/services/peer_agent_client_service.dart';
import 'package:shepaw/peer/services/peer_turn_recovery.dart';

/// 恢复票据对 resume 应答的处理：主机还活着不判死、终态立即对账、
/// error 立即失败、failed 票据迟到 done 复活一次。不依赖 sqflite。
void main() {
  final svc = PeerAgentClientService.instance;
  final attempts = <String>[];
  final events = <PeerTurnRecoveryEvent>[];

  PeerRecoveryTicket ticket({
    String requestId = 'req-live',
    String channelId = 'ch-live',
    String state = kPeerRecoveryStateRecovering,
    int? createdAtMs,
  }) =>
      PeerRecoveryTicket(
        requestId: requestId,
        peerId: 'peer-1',
        remoteAgentId: 'remote-1',
        localAgentId: 'local-1',
        channelId: channelId,
        sessionId: '',
        userMessageId: 'msg-1',
        userId: 'user-1',
        userName: '我',
        agentName: 'agent',
        receivedLength: 4,
        promptContent: '你好',
        createdAtMs: createdAtMs ?? DateTime.now().millisecondsSinceEpoch,
        state: state,
      );

  void inject(String requestId, Map<String, dynamic> extra) {
    svc.debugInjectControlForTest(
      'agent_turn_resume_resp',
      {'request_id': requestId, ...extra},
      peerId: 'peer-1',
    );
  }

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 20));

  late StreamSubscription<PeerTurnRecoveryEvent> sub;

  setUp(() {
    attempts.clear();
    events.clear();
    sub = svc.recoveryEvents.listen(events.add);
    svc.debugPersistRecoveryTicketOverride = (_) async => true;
    svc.debugDeleteRecoveryTicketOverride = (_) async => true;
    svc.debugRecoveryAttemptOverride = (id) async => attempts.add(id);
  });

  tearDown(() async {
    await sub.cancel();
    svc.debugPersistRecoveryTicketOverride = null;
    svc.debugDeleteRecoveryTicketOverride = null;
    svc.debugRecoveryAttemptOverride = null;
    svc.debugClearRecoveryForTest();
  });

  test('票据收到 streaming → 宽限期起点归零、hostActive、5 秒内再试', () async {
    final far = DateTime.now().millisecondsSinceEpoch + 60000;
    svc.debugSeedRecoveryTicket(
      ticket().copyWith(firstMissAtMs: 12345, nextAttemptAtMs: far),
    );
    inject('req-live', {'status': 'streaming', 'delta': 'abc'});
    await settle();

    final t = svc.debugRecoveryTicket('req-live')!;
    expect(t.firstMissAtMs, 0);
    expect(t.hostActive, isTrue);
    expect(t.nextAttemptAtMs, lessThan(far));
    expect(
      peerRecoveryShouldGiveUp(
        syncSucceeded: true,
        hostActive: t.hostActive,
        now: DateTime.now().add(const Duration(hours: 2)),
        firstMissAtMs: t.firstMissAtMs,
      ),
      isFalse,
      reason: '主机还在跑的回合不能因宽限期耗尽被判死',
    );
    expect(attempts, isEmpty, reason: 'streaming 不触发即时对账');
    expect(events, isEmpty, reason: '不写消息、不弹提示');
  });

  test('票据收到 done → 只触发一次即时对账，命中后 recovered', () async {
    svc.debugRecoveryAttemptOverride = (id) async {
      attempts.add(id);
      await svc.debugFinishRecovery(id, recovered: true);
    };
    svc.debugSeedRecoveryTicket(
      ticket().copyWith(
        nextAttemptAtMs: DateTime.now().millisecondsSinceEpoch + 60000,
      ),
    );
    inject('req-live', {'status': 'done', 'content': 'x'});
    inject('req-live', {'status': 'done', 'content': 'x'});
    await settle();

    expect(attempts, ['req-live']);
    expect(svc.debugRecoveryTicket('req-live'), isNull);
    expect(events.map((e) => e.phase), [PeerTurnRecoveryPhase.recovered]);
  });

  test('票据 done 扑空：nextAttemptAtMs 归零后不自激', () async {
    svc.debugSeedRecoveryTicket(
      ticket().copyWith(
        nextAttemptAtMs: DateTime.now().millisecondsSinceEpoch + 60000,
      ),
    );
    inject('req-live', {'status': 'done'});
    inject('req-live', {'status': 'done'});
    inject('req-live', {'status': 'done'});
    await settle();
    expect(attempts, hasLength(1));
    expect(svc.debugRecoveryTicket('req-live')!.nextAttemptAtMs, 0,
        reason: '上一轮还在跑时，5 秒节拍也会立刻接手');
  });

  test('票据收到 error → 立即 failed 并带上主机原因', () async {
    svc.debugSeedRecoveryTicket(ticket());
    inject('req-live', {'status': 'error', 'message': '模型额度用完'});
    await settle();

    expect(svc.debugRecoveryTicket('req-live'), isNull);
    expect(svc.debugHasRecoveryFailure('req-live'), isTrue);
    final failed = events.singleWhere(
      (e) => e.phase == PeerTurnRecoveryPhase.failed,
    );
    expect(failed.reason, '模型额度用完');
    expect(peerRecoveryFailedMessage(failed.reason), contains('模型额度用完'));
    expect(
      svc.recoveryStateFor('ch-live')?.phase,
      PeerTurnRecoveryPhase.failed,
    );
  });

  test('票据收到 lost / expired → 保持 recovering', () async {
    svc.debugSeedRecoveryTicket(ticket());
    inject('req-live', {'status': 'lost', 'retryable': false});
    inject('req-live', {'status': 'expired'});
    await settle();
    expect(svc.debugRecoveryTicket('req-live'), isNotNull);
    expect(events, isEmpty);
    expect(attempts, isEmpty);
  });

  test('failed 票据收到迟到 done → 复活一次并立即对账', () async {
    final failed = ticket(state: kPeerRecoveryStateFailed)
        .copyWith(firstMissAtMs: 999);
    svc.debugSeedRecoveryTicket(failed);
    inject('req-live', {'status': 'done'});
    await settle();

    final revived = svc.debugRecoveryTicket('req-live');
    expect(revived, isNotNull);
    expect(revived!.isFailed, isFalse);
    expect(revived.firstMissAtMs, 0);
    expect(revived.createdAtMs, failed.createdAtMs, reason: 'TTL 不被刷新');
    expect(svc.debugHasRecoveryFailure('req-live'), isFalse);
    expect(attempts, ['req-live']);
    expect(events.map((e) => e.phase), [PeerTurnRecoveryPhase.recovering]);

    // 再次失败后，同一进程内的迟到 done 不再复活。
    await svc.debugFinishRecovery('req-live', recovered: false);
    inject('req-live', {'status': 'done'});
    await settle();
    expect(svc.debugRecoveryTicket('req-live'), isNull);
    expect(svc.debugHasRecoveryFailure('req-live'), isTrue);
    expect(attempts, ['req-live']);
  });

  test('failed 票据已过 TTL → 迟到 done 不复活', () async {
    svc.debugSeedRecoveryTicket(ticket(
      state: kPeerRecoveryStateFailed,
      createdAtMs: DateTime.now()
          .subtract(kPeerRecoveryTtl + const Duration(minutes: 1))
          .millisecondsSinceEpoch,
    ));
    inject('req-live', {'status': 'done'});
    await settle();
    expect(svc.debugRecoveryTicket('req-live'), isNull);
    expect(svc.debugHasRecoveryFailure('req-live'), isTrue);
    expect(attempts, isEmpty);
  });

  test('复活落盘期间点了停止 → 不复活、不对账', () async {
    svc.debugPersistRecoveryTicketOverride = (_) async {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      return true;
    };
    svc.debugSeedRecoveryTicket(ticket(state: kPeerRecoveryStateFailed));
    inject('req-live', {'status': 'done'});
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await svc.cancelInflightTurnsForChannel('ch-live');
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(svc.debugRecoveryTicket('req-live'), isNull);
    expect(attempts, isEmpty);
    expect(
      events.map((e) => e.phase),
      isNot(contains(PeerTurnRecoveryPhase.recovering)),
    );
  });

  test('进页只回放 failed，不重放「正在补回」', () {
    expect(peerRecoveryReplayOnEnter(PeerTurnRecoveryPhase.failed), isTrue);
    expect(
      peerRecoveryReplayOnEnter(PeerTurnRecoveryPhase.recovering),
      isFalse,
    );
    expect(peerRecoveryFailedMessage(''), '这条回复没能补回，可手动重发');
    expect(peerRecoveryFailedMessage('  '), '这条回复没能补回，可手动重发');
    expect(peerRecoveryFailedMessage('x' * 200).length, lessThan(120));
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/services/peer_agent_client_service.dart';
import 'package:shepaw/peer/services/peer_inflight_turn.dart';
import 'package:shepaw/peer/services/peer_turn_recovery.dart';

/// 恢复票据的纯逻辑 + 状态事件：不依赖 sqflite / 真实连接。
void main() {
  PeerRecoveryTicket ticket({
    String requestId = 'req-1',
    String channelId = 'ch-1',
    String sessionId = '',
    int createdAtMs = 1000,
    String prompt = '你好',
  }) =>
      PeerRecoveryTicket(
        requestId: requestId,
        peerId: 'peer-1',
        remoteAgentId: 'remote-1',
        localAgentId: 'local-1',
        channelId: channelId,
        sessionId: sessionId,
        userMessageId: 'msg-1',
        userId: 'user-1',
        userName: '我',
        agentName: 'p-shepaw-tclaude',
        receivedLength: 12,
        promptContent: prompt,
        createdAtMs: createdAtMs,
      );

  group('PeerRecoveryTicket', () {
    test('toMap/fromMap 往返保留状态、主机标记与退避', () {
      final original = ticket().copyWith(
        attempts: 4,
        nextAttemptAtMs: 9999,
        state: kPeerRecoveryStateFailed,
      );
      final restored = PeerRecoveryTicket.fromMap(original.toMap());
      expect(restored.requestId, original.requestId);
      expect(restored.channelId, original.channelId);
      expect(restored.promptContent, original.promptContent);
      expect(restored.receivedLength, original.receivedLength);
      expect(restored.attempts, 4);
      expect(restored.nextAttemptAtMs, 9999);
      expect(restored.state, kPeerRecoveryStateFailed);
      expect(restored.isFailed, isTrue);
      expect(restored.hostActive, isFalse);
      expect(restored.toMap()['host_active'], 0);
      expect(restored.firstMissAtMs, 0);
    });

    test('旧版 host_heard 列兼容 + firstMissAtMs 往返', () {
      final original = ticket().copyWith(firstMissAtMs: 4242);
      final row = Map<String, Object?>.from(original.toMap())
        ..remove('host_active')
        ..['host_heard'] = 1;
      final restored = PeerRecoveryTicket.fromMap(row);
      expect(restored.hostActive, isTrue);
      expect(restored.firstMissAtMs, 4242);
    });

    test('失败态必须落盘可重建：fromMap 读回仍是 failed', () {
      final failed = ticket().copyWith(state: kPeerRecoveryStateFailed);
      expect(PeerRecoveryTicket.fromMap(failed.toMap()).isFailed, isTrue);
    });

    test('sessionId 可空：syncHistory 会从 channelId 推导远端会话', () {
      expect(ticket().isActionable, isTrue);
      expect(ticket(channelId: '').isActionable, isFalse);
      expect(ticket(requestId: '').isActionable, isFalse);
    });

    test('长提问完整保留，不截断原文', () {
      final long = 'a' * 30000;
      final row = ticket(prompt: long).toMap();
      expect(row['prompt_content'], long);
    });

    test('TTL 与退避', () {
      final now = DateTime.fromMillisecondsSinceEpoch(
        1000 + kPeerRecoveryTtl.inMilliseconds + 1,
      );
      expect(isPeerRecoveryTicketExpired(ticket(), now: now), isTrue);
      expect(
        isPeerRecoveryTicketExpired(
          ticket(),
          now: DateTime.fromMillisecondsSinceEpoch(1000),
        ),
        isFalse,
      );
      expect(isPeerRecoveryTicketExpired(ticket(createdAtMs: 0), now: now),
          isTrue);
      expect(peerRecoveryRetryDelay(0), const Duration(seconds: 2));
      expect(peerRecoveryRetryDelay(4), const Duration(minutes: 1));
      expect(peerRecoveryRetryDelay(99), const Duration(minutes: 1));
      for (var i = 1; i < 4; i++) {
        expect(
          peerRecoveryRetryDelay(i).inMilliseconds,
          greaterThan(peerRecoveryRetryDelay(i - 1).inMilliseconds),
        );
      }
    });
  });

  group('频道归一化与在途记录', () {
    test('psess_ 壳与 legacy 会话 id 视为同一频道', () {
      expect(samePeerRecoveryChannel('psess_s1', 'psess_s1'), isTrue);
      expect(samePeerRecoveryChannel('psess_s1', 's1'), isTrue);
      expect(samePeerRecoveryChannel('s1', 'psess_s1'), isTrue);
      expect(samePeerRecoveryChannel('psess_s1', 'psess_s2'), isFalse);
    });

    test('allowRecovery 随在途记录落盘，跨进程 hydrate 不丢', () {
      const rec = PeerInflightTurnRecord(
        requestId: 'r',
        peerId: 'p',
        remoteAgentId: 'a',
        localAgentId: 'l',
        channelId: 'c',
        sessionId: 's',
        userMessageId: 'm',
        userId: 'u',
        userName: 'n',
        agentName: 'agent',
        receivedLength: 0,
        promptContent: '你好',
        allowRecovery: true,
        startedAtMs: 1,
        updatedAtMs: 2,
      );
      final restored = PeerInflightTurnRecord.fromMap(rec.toMap());
      expect(restored.allowRecovery, isTrue);
      expect(restored.promptContent, '你好');
    });
  });

  group('可恢复失败分类', () {
    test('只有 PeerTurnRecoverableException 才算传输层可恢复', () {
      const failure = PeerTurnRecoverableException(
        requestId: 'req-1',
        reason: 'resume_no_answer',
      );
      expect(isRecoverableSendError(failure), isTrue);
      expect(isRecoverableSendError(Exception('boom')), isFalse);
      expect(isRecoverableSendError(StateError('boom')), isFalse);
    });

    test('宽限期从首次成功同步起算，不把离线时间算进去', () {
      final firstMiss = 1000;
      final now = DateTime.fromMillisecondsSinceEpoch(
        firstMiss + kPeerRecoveryGiveUpWhenIdle.inMilliseconds + 1,
      );
      // 还没有「同步成功但远端无回复」的记录，不许收口（离线再久也不行）。
      expect(
        peerRecoveryShouldGiveUp(
          syncSucceeded: true,
          hostActive: false,
          now: now,
          firstMissAtMs: 0,
        ),
        isFalse,
      );
      // 同步失败不能当「远端没有回复」，否则一次断网就误判死。
      expect(
        peerRecoveryShouldGiveUp(
          syncSucceeded: false,
          hostActive: false,
          now: now,
          firstMissAtMs: firstMiss,
        ),
        isFalse,
      );
      // 主机从没活跃：宽限期短。
      expect(
        peerRecoveryShouldGiveUp(
          syncSucceeded: true,
          hostActive: false,
          now: now,
          firstMissAtMs: firstMiss,
        ),
        isTrue,
      );
      // 主机活跃（长任务）：同样时刻仍在宽限期内。
      expect(
        peerRecoveryShouldGiveUp(
          syncSucceeded: true,
          hostActive: true,
          now: now,
          firstMissAtMs: firstMiss,
        ),
        isFalse,
      );
      expect(
        peerRecoveryShouldGiveUp(
          syncSucceeded: true,
          hostActive: true,
          now: DateTime.fromMillisecondsSinceEpoch(
            firstMiss + kPeerRecoveryGiveUpWhenHostActive.inMilliseconds + 1,
          ),
          firstMissAtMs: firstMiss,
        ),
        isTrue,
      );
    });

    test('文案不再诱导重新发送', () {
      const failure = PeerTurnRecoverableException(requestId: 'req-1');
      expect(failure.toString(), contains('补回'));
      expect(failure.toString(), isNot(contains('请重新发送')));
    });

    test('事件携带回填输入框所需的原文与用户消息 id', () {
      final event = PeerTurnRecoveryEvent(
        PeerTurnRecoveryPhase.failed,
        ticket(),
      );
      expect(event.channelId, 'ch-1');
      expect(event.requestId, 'req-1');
      expect(event.promptContent, '你好');
      expect(event.userMessageId, 'msg-1');
    });
  });

  group('票据状态机（服务层 test seam）', () {
    final svc = PeerAgentClientService.instance;

    setUp(() {
      // 单测没有 sqflite binding；用内存 seam 顶替票据落盘。
      svc.debugPersistRecoveryTicketOverride = (_) async => true;
      svc.debugDeleteRecoveryTicketOverride = (_) async => true;
      // 这一组测票据本身：让「续传无应答」立刻越过低频续传上限交给票据。
      svc.debugResumeSlowPollCapOverride = Duration.zero;
    });

    tearDown(() async {
      svc.debugSendControlOverride = null;
      svc.debugResumeResponseTimeoutOverride = null;
      svc.debugResumeSlowPollCapOverride = null;
      svc.debugPersistRecoveryTicketOverride = null;
      svc.debugDeleteRecoveryTicketOverride = null;
      svc.debugClearRecoveryForTest();
      await svc.cancelInflightTurnsForChannel('ch-recovery');
    });

    test('补回成功 → 删票据并广播 recovered', () async {
      final events = <PeerTurnRecoveryEvent>[];
      final sub = svc.recoveryEvents.listen(events.add);
      svc.debugSendControlOverride = (_, __) async => true;
      svc.debugResumeResponseTimeoutOverride = const Duration(milliseconds: 20);
      final errors = <Object>[];
      svc
          .debugSeedPendingTurn(
            requestId: 'req-recover',
            peerId: 'peer-1',
            localAgentId: 'local-1',
            channelId: 'ch-recovery',
            suspended: true,
            allowRecovery: true,
          )
          .then((_) {}, onError: errors.add);
      await svc.debugResumeSuspendedTurns('peer-1');

      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (svc.debugRecoveryTicket('req-recover') == null &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(svc.debugRecoveryTicket('req-recover'), isNotNull);

      await svc.debugFinishRecovery('req-recover', recovered: true);
      // broadcast 流异步投递，给事件一个事件循环轮次。
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(svc.debugRecoveryTicket('req-recover'), isNull);
      expect(events.map((e) => e.phase), contains(PeerTurnRecoveryPhase.recovered));
      expect(errors, hasLength(1));
      await sub.cancel();
    });

    test('没有会话锚点 → 退回普通失败，不假装能自愈', () async {
      svc.debugSendControlOverride = (_, __) async => true;
      svc.debugResumeResponseTimeoutOverride = const Duration(milliseconds: 20);
      final errors = <Object>[];
      svc
          .debugSeedPendingTurn(
            requestId: 'req-no-channel',
            peerId: 'peer-1',
            suspended: true,
            allowRecovery: true,
          )
          .then((_) {}, onError: errors.add);
      await svc.debugResumeSuspendedTurns('peer-1');

      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (errors.isEmpty && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(errors, hasLength(1));
      expect(errors.single, isNot(isA<PeerTurnRecoverableException>()));
      expect(errors.single.toString(), contains('请重新发送'));
      expect(svc.debugRecoveryTicketCount, 0);
    });

    test('补回失败 → 删票据、保留一次「回填原文」提示', () async {
      final events = <PeerTurnRecoveryEvent>[];
      final sub = svc.recoveryEvents.listen(events.add);
      svc.debugSendControlOverride = (_, __) async => true;
      svc.debugResumeResponseTimeoutOverride = const Duration(milliseconds: 20);
      svc
          .debugSeedPendingTurn(
            requestId: 'req-fail',
            peerId: 'peer-1',
            localAgentId: 'local-1',
            channelId: 'ch-recovery',
            suspended: true,
            allowRecovery: true,
          )
          .then((_) {}, onError: (_) {});
      await svc.debugResumeSuspendedTurns('peer-1');

      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (svc.debugRecoveryTicket('req-fail') == null &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await svc.debugFinishRecovery('req-fail', recovered: false);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(svc.debugRecoveryTicket('req-fail'), isNull);
      expect(events.map((e) => e.phase), contains(PeerTurnRecoveryPhase.failed));
      expect(
        svc.recoveryStateFor('ch-recovery')?.phase,
        PeerTurnRecoveryPhase.failed,
      );
      await svc.dismissRecoveryFailure('req-fail');
      expect(svc.recoveryStateFor('ch-recovery'), isNull);
      await sub.cancel();
    });

    test('票据落盘失败 → 退回普通失败，不静默丢消息', () async {
      svc.debugPersistRecoveryTicketOverride = (_) async => false;
      svc.debugSendControlOverride = (_, __) async => true;
      svc.debugResumeResponseTimeoutOverride = const Duration(milliseconds: 20);
      final errors = <Object>[];
      svc
          .debugSeedPendingTurn(
            requestId: 'req-db-fail',
            peerId: 'peer-1',
            localAgentId: 'local-1',
            channelId: 'ch-recovery',
            suspended: true,
            allowRecovery: true,
          )
          .then((_) {}, onError: errors.add);
      await svc.debugResumeSuspendedTurns('peer-1');
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (errors.isEmpty && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(errors, hasLength(1));
      expect(errors.single, isNot(isA<PeerTurnRecoverableException>()));
      expect(errors.single.toString(), contains('请重新发送'));
      expect(svc.debugRecoveryTicketCount, 0);
    });

    test('会话壳收敛后，用 legacy channelId 点停止仍能作废票据', () async {
      svc.debugSendControlOverride = (_, __) async => true;
      svc.debugResumeResponseTimeoutOverride = const Duration(milliseconds: 20);
      svc
          .debugSeedPendingTurn(
            requestId: 'req-shell',
            peerId: 'peer-1',
            localAgentId: 'local-1',
            channelId: 'psess_shell',
            suspended: true,
            allowRecovery: true,
          )
          .then((_) {}, onError: (_) {});
      await svc.debugResumeSuspendedTurns('peer-1');
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (svc.debugRecoveryTicket('req-shell') == null &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(svc.debugRecoveryTicket('req-shell'), isNotNull);
      expect(svc.recoveryStatesFor('shell'), hasLength(1));
      await svc.cancelInflightTurnsForChannel('shell');
      expect(svc.debugRecoveryTicket('req-shell'), isNull);
      await svc.cancelInflightTurnsForChannel('psess_shell');
    });

    test('停止频道 A 不会吞掉频道 B 正在收口的失败票据', () async {
      svc.debugSendControlOverride = (_, __) async => true;
      svc.debugResumeResponseTimeoutOverride = const Duration(milliseconds: 20);
      svc
          .debugSeedPendingTurn(
            requestId: 'req-b',
            peerId: 'peer-1',
            localAgentId: 'local-1',
            channelId: 'ch-b',
            suspended: true,
            allowRecovery: true,
          )
          .then((_) {}, onError: (_) {});
      await svc.debugResumeSuspendedTurns('peer-1');
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (svc.debugRecoveryTicket('req-b') == null &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(svc.debugRecoveryTicket('req-b'), isNotNull);

      // 让 failed 落盘停住，制造「收口中、票据已不在 _recoveryTickets」窗口。
      svc.debugPersistRecoveryTicketOverride = (_) async {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        return true;
      };
      final finishing = svc.debugFinishRecovery('req-b', recovered: false);
      await svc.cancelInflightTurnsForChannel('ch-a');
      await finishing;
      expect(
        svc.recoveryStateFor('ch-b')?.phase,
        PeerTurnRecoveryPhase.failed,
        reason: '无关频道的停止不能删掉 B 的 failed 票据与回填入口',
      );
      svc.debugPersistRecoveryTicketOverride = (_) async => true;
    });

    test('迟到的 lost 探针应答不得提前关闭票据', () async {
      svc.debugSendControlOverride = (_, __) async => true;
      svc.debugResumeResponseTimeoutOverride = const Duration(milliseconds: 20);
      svc
          .debugSeedPendingTurn(
            requestId: 'req-late-lost',
            peerId: 'peer-1',
            localAgentId: 'local-1',
            channelId: 'ch-recovery',
            suspended: true,
            allowRecovery: true,
          )
          .then((_) {}, onError: (_) {});
      await svc.debugResumeSuspendedTurns('peer-1');
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (svc.debugRecoveryTicket('req-late-lost') == null &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(svc.debugRecoveryTicket('req-late-lost'), isNotNull);
      svc.debugInjectControlForTest(
        'agent_turn_resume_resp',
        {
          'request_id': 'req-late-lost',
          'status': 'lost',
          'retryable': false,
        },
        peerId: 'peer-1',
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(svc.debugRecoveryTicket('req-late-lost'), isNotNull);
      expect(
        svc.recoveryStateFor('ch-recovery')?.phase,
        PeerTurnRecoveryPhase.recovering,
      );
    });
  });
}

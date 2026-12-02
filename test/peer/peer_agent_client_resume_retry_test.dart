import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/services/peer_agent_client_service.dart';
import 'package:shepaw/peer/services/peer_turn_recovery.dart';

/// 断点续传的应答看门狗：resume_req 发出后无应答时自动重发（重连竞态会偶发
/// 吞掉恰好那一帧），收到应答即退役；重试耗尽后不判死，转入有界低频续传，
/// 只有上限到点仍无应答才开持久化的恢复票据去远端补回结果。
///
/// 背景：长任务（Claude Code 回合）跨多次 peer 重连时，单帧 resume_req 可能
/// 石沉大海而 hub 端任务仍活着 —— 原实现 10s 无应答即判死整个回合。
void main() {
  group('PeerAgentClientService.resume watchdog', () {
    final svc = PeerAgentClientService.instance;
    final sentFrames = <({String peerId, Map<String, dynamic> json})>[];

    List<Map<String, dynamic>> resumeReqs() => sentFrames
        .map((f) => f.json)
        .where((j) => j['type'] == 'agent_turn_resume_req')
        .toList();

    setUp(() {
      sentFrames.clear();
      svc.debugPersistRecoveryTicketOverride = (_) async => true;
      svc.debugDeleteRecoveryTicketOverride = (_) async => true;
      svc.debugSendControlOverride = (peerId, json) async {
        sentFrames.add((peerId: peerId, json: json));
        return true;
      };
      svc.debugResumeResponseTimeoutOverride = const Duration(milliseconds: 40);
    });

    tearDown(() async {
      svc.debugSendControlOverride = null;
      svc.debugResumeResponseTimeoutOverride = null;
      svc.debugReconnectCatchUpIntervalOverride = null;
      svc.debugResumeSlowPollDelayOverride = null;
      svc.debugResumeSlowPollCapOverride = null;
      svc.debugPersistRecoveryTicketOverride = null;
      svc.debugDeleteRecoveryTicketOverride = null;
      svc.debugClearRecoveryForTest();
      // 兜底清理种子 turn，避免跨用例污染单例状态。
      await svc.cancelInflightTurnsForChannel('ch-retry');
      await svc.cancelInflightTurnsForChannel('ch-retry-2');
      await svc.cancelInflightTurnsForChannel('ch-retry-3');
    });

    test('重试耗尽后不判死：继续低频续传，不开票据、不报错', () async {
      svc.debugResumeSlowPollDelayOverride = const Duration(milliseconds: 30);
      final outcomes = <Object>[];
      svc
          .debugSeedPendingTurn(
            requestId: 'req-1',
            peerId: 'peer-1',
            localAgentId: 'local-1',
            channelId: 'ch-retry',
            suspended: true,
            allowRecovery: true,
          )
          .then(outcomes.add, onError: outcomes.add);

      await svc.debugResumeSuspendedTurns('peer-1');
      expect(resumeReqs(), hasLength(1));

      // 初试 + 2 次重发 ≈ 120ms 后进入低频续传；再等几轮。
      await _waitUntil(() => resumeReqs().length >= 6);

      expect(outcomes, isEmpty, reason: '主机可能还在跑，不能判死');
      expect(svc.debugRecoveryTicket('req-1'), isNull,
          reason: '抖动场景不该开票据（不弹「正在从历史记录补回」）');
      expect(svc.hasInflightForChannel('ch-retry'), isTrue,
          reason: '流式占位 / 停止按钮依赖在途回合还在');
      expect(
        resumeReqs().every((j) =>
            j['request_id'] == 'req-1' && j['known_content_length'] == 0),
        isTrue,
      );
    });

    test('低频续传期间主机回 streaming → 接回原气泡并按已收长度补拉', () async {
      svc.debugResumeSlowPollDelayOverride = const Duration(milliseconds: 30);
      svc.debugReconnectCatchUpIntervalOverride =
          const Duration(milliseconds: 40);
      final outcomes = <Object>[];
      final chunks = <String>[];
      svc
          .debugSeedPendingTurn(
            requestId: 'req-1',
            peerId: 'peer-1',
            localAgentId: 'local-1',
            channelId: 'ch-retry',
            suspended: true,
            allowRecovery: true,
          )
          .then(outcomes.add, onError: outcomes.add);
      svc.attachPendingHandlers('req-1', onChunk: chunks.add);

      await svc.debugResumeSuspendedTurns('peer-1');
      await _waitUntil(() => resumeReqs().length >= 4);
      expect(outcomes, isEmpty);

      svc.debugInjectControlForTest(
        'agent_turn_resume_resp',
        {'request_id': 'req-1', 'status': 'streaming', 'delta': '第一段'},
        peerId: 'peer-1',
      );
      expect(chunks, ['第一段'], reason: 'delta 回到原流式气泡');

      final before = resumeReqs().length;
      await _waitUntil(() => resumeReqs().length > before);
      expect(resumeReqs().last['known_content_length'], 3,
          reason: '续上后改由 3s 补拉，按已收长度继续');

      svc.debugInjectControlForTest(
        'agent_turn_resume_resp',
        {'request_id': 'req-1', 'status': 'streaming', 'delta': '第二段'},
        peerId: 'peer-1',
      );
      svc.debugInjectControlForTest(
        'agent_turn_resume_resp',
        {
          'request_id': 'req-1',
          'status': 'done',
          'delta': '第三段',
          'content': '第一段第二段第三段',
        },
        peerId: 'peer-1',
      );
      await _waitUntil(() => outcomes.isNotEmpty);
      expect(chunks.join(), '第一段第二段第三段', reason: '正文单调增长');
      expect(outcomes.single, isA<PeerChatResult>());
      expect(svc.debugRecoveryTicketCount, 0);
      expect(svc.hasInflightForChannel('ch-retry'), isFalse);

      // 收口后不应再有续传帧（慢轮询 / 补拉都已退役）。
      final settled = resumeReqs().length;
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(resumeReqs().length, settled);
    });

    test('低频续传期间主机回 lost → 仍按既有语义收口', () async {
      svc.debugResumeSlowPollDelayOverride = const Duration(milliseconds: 30);
      svc.debugResumeSlowPollCapOverride = const Duration(minutes: 5);
      final errors = <Object>[];
      svc
          .debugSeedPendingTurn(
            requestId: 'req-1',
            peerId: 'peer-1',
            localAgentId: 'local-1',
            channelId: 'ch-retry',
            suspended: true,
            allowRecovery: true,
          )
          .then((_) {}, onError: errors.add);
      await svc.debugResumeSuspendedTurns('peer-1');
      await _waitUntil(() => resumeReqs().length >= 4);

      svc.debugInjectControlForTest(
        'agent_turn_resume_resp',
        {'request_id': 'req-1', 'status': 'lost', 'retryable': false},
        peerId: 'peer-1',
      );
      await _waitUntil(() => errors.isNotEmpty);
      expect(errors.single, isA<PeerTurnRecoverableException>());
      expect(svc.debugRecoveryTicket('req-1'), isNotNull);
    });

    test('上限到点仍一帧应答都没有 → 才交给恢复票据', () async {
      svc.debugResumeSlowPollDelayOverride = const Duration(milliseconds: 30);
      svc.debugResumeSlowPollCapOverride = const Duration(milliseconds: 250);
      final errors = <Object>[];
      svc
          .debugSeedPendingTurn(
            requestId: 'req-1',
            peerId: 'peer-1',
            localAgentId: 'local-1',
            channelId: 'ch-retry',
            suspended: true,
            allowRecovery: true,
          )
          .then((_) {}, onError: errors.add);

      await svc.debugResumeSuspendedTurns('peer-1');
      await _waitUntil(() => errors.isNotEmpty);

      expect(errors.single, isA<PeerTurnRecoverableException>(),
          reason: '可恢复失败不能再诱导用户重发');
      expect(errors.single.toString(), contains('不要重复发送'));
      expect(svc.debugRecoveryTicket('req-1'), isNotNull);
      expect(resumeReqs().length, greaterThan(3),
          reason: '到点前一直在低频续传');
      expect(svc.hasInflightForChannel('ch-retry'), isFalse);
    });

    test('收到 resume_resp 后看门狗退役：不重发、不误杀', () async {
      final outcomes = <Object>[];
      svc
          .debugSeedPendingTurn(
            requestId: 'req-2',
            peerId: 'peer-1',
            channelId: 'ch-retry-2',
            suspended: true,
            allowRecovery: true,
          )
          .then(outcomes.add, onError: outcomes.add);

      await svc.debugResumeSuspendedTurns('peer-1');
      expect(resumeReqs(), hasLength(1));

      // 对端应答（streaming 续传成功）→ resumeInFlight 复位，看门狗退役。
      svc.debugInjectControlForTest(
        'agent_turn_resume_resp',
        {
          'request_id': 'req-2',
          'status': 'streaming',
          'delta': 'hello',
        },
        peerId: 'peer-1',
      );

      // 跨多个看门狗周期：若应答未让看门狗退役，早该重发 / 失败。
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(resumeReqs(), hasLength(1), reason: '收到应答后不应再重发');
      expect(outcomes, isEmpty, reason: '续传中的 turn 不应被误杀');
      expect(svc.hasInflightForChannel('ch-retry-2'), isTrue);
    });

    test('重连续传成功后按短周期补拉，直到收到终态', () async {
      final outcomes = <Object>[];
      svc.debugReconnectCatchUpIntervalOverride =
          const Duration(milliseconds: 40);
      svc
          .debugSeedPendingTurn(
            requestId: 'req-3',
            peerId: 'peer-1',
            channelId: 'ch-retry-3',
            suspended: true,
            allowRecovery: true,
          )
          .then(outcomes.add, onError: outcomes.add);

      await svc.debugResumeSuspendedTurns('peer-1');
      expect(resumeReqs(), hasLength(1));

      // 主机还活着、回 streaming：旧连接已经不在转发流里，后续正文只能补拉。
      svc.debugInjectControlForTest(
        'agent_turn_resume_resp',
        {'request_id': 'req-3', 'status': 'streaming', 'delta': '第一段'},
        peerId: 'peer-1',
      );

      await _waitUntil(() => resumeReqs().length >= 2);
      expect(
        resumeReqs()[1]['known_content_length'],
        3,
        reason: '补拉应从已收到的长度继续，不重复回放',
      );

      svc.debugInjectControlForTest(
        'agent_turn_resume_resp',
        {
          'request_id': 'req-3',
          'status': 'done',
          'delta': '第二段',
          'content': '第一段第二段',
        },
        peerId: 'peer-1',
      );

      await _waitUntil(() => outcomes.isNotEmpty);
      expect(outcomes.single, isA<PeerChatResult>());
      expect(svc.hasInflightForChannel('ch-retry-3'), isFalse);
    });

    test('续传应答到手后清掉慢轮询状态，下一轮断连不复用过期截止', () async {
      svc.debugResumeSlowPollDelayOverride = const Duration(milliseconds: 20);
      svc.debugResumeSlowPollCapOverride = const Duration(milliseconds: 400);
      final outcomes = <Object>[];
      svc
          .debugSeedPendingTurn(
            requestId: 'req-1',
            peerId: 'peer-1',
            localAgentId: 'local-1',
            channelId: 'ch-retry',
            suspended: true,
            allowRecovery: true,
          )
          .then(outcomes.add, onError: outcomes.add);

      await svc.debugResumeSuspendedTurns('peer-1');
      await _waitUntil(() => svc.debugResumeSlowPollActive('req-1'));
      expect(svc.debugResumePollDeadlineMs('req-1'), isNotNull);

      svc.debugInjectControlForTest(
        'agent_turn_resume_resp',
        {'request_id': 'req-1', 'status': 'streaming', 'delta': '接上了'},
        peerId: 'peer-1',
      );
      expect(outcomes, isEmpty);
      expect(
        svc.debugResumeSlowPollActive('req-1'),
        isFalse,
        reason: '续上后必须清掉 deadline，否则下次断连会把健康回合立刻判死',
      );

      svc.debugInjectControlForTest(
        'agent_turn_resume_resp',
        {'request_id': 'req-1', 'status': 'done', 'content': '接上了'},
        peerId: 'peer-1',
      );
      await _waitUntil(() => outcomes.isNotEmpty);
    });

    test('慢轮询期间持续出字 → 截止时刻顺延，不交给票据', () async {
      svc.debugResumeSlowPollDelayOverride = const Duration(milliseconds: 20);
      svc.debugResumeSlowPollCapOverride = const Duration(milliseconds: 300);
      final outcomes = <Object>[];
      svc
          .debugSeedPendingTurn(
            requestId: 'req-1',
            peerId: 'peer-1',
            localAgentId: 'local-1',
            channelId: 'ch-retry',
            suspended: true,
            allowRecovery: true,
          )
          .then(outcomes.add, onError: outcomes.add);

      await svc.debugResumeSuspendedTurns('peer-1');
      await _waitUntil(() => svc.debugResumeSlowPollActive('req-1'));
      final first = svc.debugResumePollDeadlineMs('req-1')!;
      for (var i = 0; i < 3; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        svc.debugInjectControlForTest(
          'agent_chunk',
          {'request_id': 'req-1', 'content': '字$i'},
          peerId: 'peer-1',
        );
      }
      expect(svc.debugResumePollDeadlineMs('req-1'), greaterThan(first),
          reason: 'live chunk 证明主机还活着，不能按 45min 上限把回合判死');
      expect(outcomes, isEmpty);
      expect(svc.debugRecoveryTicket('req-1'), isNull);

      svc.debugInjectControlForTest(
        'agent_done',
        {'request_id': 'req-1', 'content': '字'},
        peerId: 'peer-1',
      );
      await _waitUntil(() => outcomes.isNotEmpty);
    });

    test('发帧 await 期间断连重连 → 仍按同一回合续上，不误判死', () async {
      final gate = Completer<bool>();
      var firstSend = true;
      svc.debugSendControlOverride = (peerId, json) async {
        sentFrames.add((peerId: peerId, json: json));
        if (json['type'] == 'agent_turn_resume_req' && firstSend) {
          firstSend = false;
          return gate.future;
        }
        return true;
      };
      svc.debugResumeResponseTimeoutOverride = const Duration(milliseconds: 60);
      svc.debugResumeSlowPollDelayOverride = const Duration(milliseconds: 20);
      final outcomes = <Object>[];
      svc
          .debugSeedPendingTurn(
            requestId: 'req-1',
            peerId: 'peer-1',
            localAgentId: 'local-1',
            channelId: 'ch-retry',
            suspended: true,
            allowRecovery: true,
          )
          .then(outcomes.add, onError: outcomes.add);

      // 第一帧的 sendControl 挂住；期间断连复位 resumeInFlight，重连又发出
      // 第二帧。放行后旧帧的看门狗只认自己的序号，不能把它当成新帧。
      final pending = svc.debugResumeSuspendedTurns('peer-1');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      svc.debugSuspendPendingForPeer('peer-1');
      await svc.debugResumeSuspendedTurns('peer-1');
      gate.complete(true);
      await pending;

      svc.debugInjectControlForTest(
        'agent_turn_resume_resp',
        {'request_id': 'req-1', 'status': 'streaming', 'delta': '接上了'},
        peerId: 'peer-1',
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(outcomes, isEmpty, reason: '两次看门狗超时都不能把回合判死');
      expect(svc.debugRecoveryTicket('req-1'), isNull);
      expect(svc.debugResumeSlowPollActive('req-1'), isFalse);

      svc.debugInjectControlForTest(
        'agent_turn_resume_resp',
        {'request_id': 'req-1', 'status': 'done', 'content': '接上了'},
        peerId: 'peer-1',
      );
      await _waitUntil(() => outcomes.isNotEmpty);
    });

    test('陈旧应答看门狗不会把已接回的回合拖回慢轮询', () async {
      svc.debugResumeResponseTimeoutOverride = const Duration(milliseconds: 60);
      svc.debugResumeSlowPollDelayOverride = const Duration(milliseconds: 20);
      svc.debugReconnectCatchUpIntervalOverride =
          const Duration(milliseconds: 5);
      final outcomes = <Object>[];
      svc
          .debugSeedPendingTurn(
            requestId: 'req-1',
            peerId: 'peer-1',
            localAgentId: 'local-1',
            channelId: 'ch-retry',
            suspended: true,
            allowRecovery: true,
          )
          .then(outcomes.add, onError: outcomes.add);

      await svc.debugResumeSuspendedTurns('peer-1');
      // 第 4 帧是慢轮询发出的 resume_req，它的看门狗此刻已在守候。
      await _waitUntil(() => resumeReqs().length >= 4);
      svc.debugInjectControlForTest(
        'agent_turn_resume_resp',
        {'request_id': 'req-1', 'status': 'streaming', 'delta': '接上了'},
        peerId: 'peer-1',
      );
      expect(svc.debugResumeSlowPollActive('req-1'), isFalse);

      // 等过陈旧看门狗的超时窗口：期间补拉探针持续在途，旧看门狗若没按
      // 帧序号退役，会重新置起 suspendedSince 并把回合拖回慢轮询。
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(svc.debugResumeSlowPollActive('req-1'), isFalse,
          reason: '上一帧的看门狗不能覆盖新探针在途时的状态');
      expect(outcomes, isEmpty);

      svc.debugInjectControlForTest(
        'agent_turn_resume_resp',
        {'request_id': 'req-1', 'status': 'done', 'content': '接上了'},
        peerId: 'peer-1',
      );
      await _waitUntil(() => outcomes.isNotEmpty);
    });
  });
}

Future<void> _waitUntil(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart'
    show FlutterError, FlutterErrorDetails;
import 'package:flutter_test/flutter_test.dart';import 'package:get_it/get_it.dart';
import 'package:shepaw/app_bootstrap.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/peer/services/peer_agent_client_service.dart';
import 'package:shepaw/peer/services/peer_inflight_turn.dart';
import 'package:shepaw/peer/pouch_turn_relay.dart';
import 'package:shepaw/peer/services/peer_turn_recovery.dart';
import 'package:shepaw/peer/services/session_runtime_mirror.dart';
import 'package:shepaw/services/chat_service.dart';
import 'package:shepaw/services/local_database_service.dart';
import 'package:shepaw/services/messaging/agent_messaging_service.dart';
import 'package:shepaw/services/peer_turn_settlement.dart';
import 'package:shepaw/services/task/task_models.dart';
import 'package:uuid/uuid.dart';

import '../storage/test_harness.dart';

const _session = 'dm_agent1_user_1795679605398';
const _hostKey = 'agent:agent1:dm_agent1_user_1795679605398';
const _channel = 'psess_$_session';
const _now = 1795710328000;

ActiveTask _task(
  String id, {
  String channelId = _channel,
  String userMessageId = 'user-msg-1',
  String agentName = '惜宝',
  int? startedAtMs,
  String? requestId = '0b3a6207',
  int? lastActivityAtMs,
}) {
  final task = ActiveTask(
    taskId: id,
    agentId: 'agent1',
    agentName: agentName,
    channelId: channelId,
    userMessageId: userMessageId,
    userId: 'user',
    userName: 'User',
    startedAtMs: startedAtMs ?? _now - 60000,
  );
  if (requestId != null) {
    task.metadata = <String, dynamic>{'request_id': requestId};
  }
  if (lastActivityAtMs != null) task.lastActivityAtMs = lastActivityAtMs;
  return task;
}

HostIdleSignal _signal({
  String sessionKey = _hostKey,
  Set<String> terminalTurnIds = const {'0b3a6207'},
  Map<String, String>? terminalReasons,
  Set<String> seenTurnIds = const <String>{},
  int atMs = _now - 1000,
  bool fromReset = false,
}) =>
    HostIdleSignal(
      sessionKey: sessionKey,
      terminalTurnIds: terminalTurnIds,
      terminalReasons: terminalReasons ??
          <String, String>{
            for (final id in terminalTurnIds) id: 'end_turn',
          },
      seenTurnIds: seenTurnIds,
      atMs: atMs,
      revision: 303,
      hubId: 'hub-a',
      fromReset: fromReset,
    );

void main() {
  // settleInflightTurnsForHostIdle 会清磁盘 inflight 行、占位 finalized 也会
  // 读写消息表；测试里先把 binding 与存储 harness 起好，避免 path_provider /
  // SharedPreferences 报未初始化。
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await StorageTestHarness.init();
    await LocalDatabaseService().database;
  });

  group('会话键归一化', () {
    test('主机三种写法与本机两种频道都能对上', () {
      expect(barePeerSessionId(_hostKey), _session);
      expect(barePeerSessionId('psess_$_session'), _session);
      expect(barePeerSessionId(_session), _session);
      expect(hostSessionMatchesChannel(_hostKey, _channel), isTrue);
      expect(hostSessionMatchesChannel(_hostKey, _session), isTrue);
      expect(hostSessionMatchesChannel('psess_$_session', _channel), isTrue);
    });

    test('任意远端 sessionId（官方终端 / IDE 会话）也能对上', () {
      expect(barePeerSessionId('agent:agent1:sess-9'), 'sess-9');
      expect(hostSessionMatchesChannel('agent:agent1:sess-9', 'psess_sess-9'),
          isTrue);
      expect(hostSessionMatchesChannel('agent:agent1:sess-9', 'sess-9'),
          isTrue);
      expect(hostSessionMatchesChannel('agent:agent1:gmd_abc', 'psess_gmd_abc'),
          isTrue);
    });

    test('含冒号的 sessionId 按 agentId 之后的第一个冒号切', () {
      // 主机 session_queue.rs::split_agent_key 用 split_once(':')，sid 允许
      // 带冒号；lastIndexOf 会把 'group:g1:s1' 截成 's1' 整批漏收。
      final split = splitAgentSessionKey('agent:agent1:group:g1:s1');
      expect(split.agentId, 'agent1');
      expect(split.sessionId, 'group:g1:s1');
      expect(barePeerSessionId('agent:agent1:group:g1:s1'), 'group:g1:s1');
      expect(
        hostSessionMatchesChannel(
            'agent:agent1:group:g1:s1', 'psess_group:g1:s1'),
        isTrue,
      );
    });

    test('本机 agent id 与主机 agent_id 不同口径时照样匹配', () {
      expect(
        hostSessionMatchesChannel(
            'agent:hub-remote-9:psess_dm_agent1_user_1795679605398', _channel),
        isTrue,
      );
    });

    test('别的会话 / 空串 / 群频道不匹配', () {
      expect(hostSessionMatchesChannel(_hostKey, 'dm_agent1_user_999'),
          isFalse);
      expect(hostSessionMatchesChannel('', _channel), isFalse);
      expect(hostSessionMatchesChannel(_hostKey, ''), isFalse);
      expect(hostSessionMatchesChannel(_hostKey, 'group_abc'), isFalse);
    });
  });

  group('hostRequestIdOf', () {
    test('取 metadata.request_id，去掉空白', () {
      expect(hostRequestIdOf(_task('a')), '0b3a6207');
      final spaced = _task('b');
      spaced.metadata = <String, dynamic>{'request_id': '  abc  '};
      expect(hostRequestIdOf(spaced), 'abc');
    });

    test('没有受理凭据时返回空串', () {
      expect(hostRequestIdOf(_task('a', requestId: null)), '');
      final bad = _task('b');
      bad.metadata = <String, dynamic>{'request_id': 123};
      expect(hostRequestIdOf(bad), '');
    });
  });

  group('hostIdleSettlesDmTask（精确认领，不猜时间）', () {
    test('主机宣告该 request 终态就收，与回合时长 / 任务年龄无关', () {
      // 短回合 <3 秒：旧实现的「到达时刻 − 创建时刻 >= 3s」会永久漏收。
      final short = _task('short', startedAtMs: _now - 500);
      expect(
        hostIdleSettlesDmTask(
          channelId: _channel,
          task: short,
          signal: _signal(),
          nowMs: _now,
        ),
        isTrue,
      );
      // 长回合 3 小时也一样。
      final long = _task('long', startedAtMs: _now - 3 * 3600 * 1000);
      expect(
        hostIdleSettlesDmTask(
          channelId: _channel,
          task: long,
          signal: _signal(),
          nowMs: _now,
        ),
        isTrue,
      );
    });

    test('回放 6 小时前的旧 idle 不收用户刚发的下一轮（阻断 1）', () {
      // 旧 idle 宣告的是上一轮的 turn id；新任务 4 秒前创建、request id 不同。
      final fresh = _task(
        'fresh',
        startedAtMs: _now - 4000,
        requestId: 'new-turn-uuid',
      );
      expect(
        hostIdleSettlesDmTask(
          channelId: _channel,
          task: fresh,
          signal: _signal(terminalTurnIds: const {'0b3a6207'}),
          nowMs: _now,
        ),
        isFalse,
      );
    });

    test('主机未受理（没有 request_id）的任务一律不收（阻断 2）', () {
      final unsent = _task('unsent', requestId: null);
      expect(
        hostIdleSettlesDmTask(
          channelId: _channel,
          task: unsent,
          signal: _signal(fromReset: true, seenTurnIds: const {'0b3a6207'}),
          nowMs: _now,
        ),
        isFalse,
      );
    });

    test('主机时钟快到未来时整批作废', () {
      expect(
        hostIdleSettlesDmTask(
          channelId: _channel,
          task: _task('a'),
          signal: _signal(atMs: _now + 3600 * 1000),
          nowMs: _now,
        ),
        isFalse,
      );
    });

    test('别的会话 / 别的 request 不收', () {
      expect(
        hostIdleSettlesDmTask(
          channelId: 'psess_other',
          task: _task('a'),
          signal: _signal(),
          nowMs: _now,
        ),
        isFalse,
      );
      expect(
        hostIdleSettlesDmTask(
          channelId: _channel,
          task: _task('a', requestId: 'other-turn'),
          signal: _signal(),
          nowMs: _now,
        ),
        isFalse,
      );
    });

    test('非复位信号即使静默很久也不做兜底', () {
      final old = _task(
        'old',
        startedAtMs: _now - 3600 * 1000,
        lastActivityAtMs: _now - 3600 * 1000,
        requestId: 'old-turn',
      );
      expect(
        hostIdleSettlesDmTask(
          channelId: _channel,
          task: old,
          signal: _signal(
            terminalTurnIds: const <String>{},
            seenTurnIds: const {'old-turn'},
          ),
          nowMs: _now,
        ),
        isFalse,
      );
    });

    test('复位兜底：主机受理过 + 两段静默都满足才收', () {
      final stale = _task(
        'stale',
        startedAtMs: _now - 60000,
        lastActivityAtMs: _now - 60000,
        requestId: 'old-turn',
      );
      final signal = _signal(
        terminalTurnIds: const <String>{},
        seenTurnIds: const {'old-turn'},
        fromReset: true,
      );
      expect(
        hostIdleSettlesDmTask(
          channelId: _channel,
          task: stale,
          signal: signal,
          nowMs: _now,
        ),
        isTrue,
      );
      // 主机没登记过这个 request → 不收。
      expect(
        hostIdleSettlesDmTask(
          channelId: _channel,
          task: stale,
          signal: _signal(
            terminalTurnIds: const <String>{},
            seenTurnIds: const <String>{},
            fromReset: true,
          ),
          nowMs: _now,
        ),
        isFalse,
      );
    });

    test('复位兜底：最近还有入站帧 / 任务刚创建都不收', () {
      final active = _task(
        'active',
        startedAtMs: _now - 60000,
        lastActivityAtMs: _now - 1000,
        requestId: 'old-turn',
      );
      final signal = _signal(
        terminalTurnIds: const <String>{},
        seenTurnIds: const {'old-turn'},
        fromReset: true,
      );
      expect(
        hostIdleSettlesDmTask(
          channelId: _channel,
          task: active,
          signal: signal,
          nowMs: _now,
        ),
        isFalse,
      );
      final fresh =
          _task('fresh', startedAtMs: _now - 1000, requestId: 'old-turn');
      fresh.lastActivityAtMs = _now - 1000;
      expect(
        hostIdleSettlesDmTask(
          channelId: _channel,
          task: fresh,
          signal: signal,
          nowMs: _now,
        ),
        isFalse,
      );
    });
  });

  group('shouldSettleRecoveryPhase', () {
    test('只在本地放弃这一轮的相位收口', () {
      expect(shouldSettleRecoveryPhase(PeerTurnRecoveryPhase.recovering),
          isFalse);
      expect(shouldSettleRecoveryPhase(PeerTurnRecoveryPhase.recovered), isTrue);
      expect(shouldSettleRecoveryPhase(PeerTurnRecoveryPhase.failed), isTrue);
      expect(shouldSettleRecoveryPhase(PeerTurnRecoveryPhase.cancelled), isTrue);
    });
  });

  group('settleTrackedDmTasks', () {
    test('按频道 / userMessageId 精确挑选，收口时刷 typing 并释放前台', () {
      final stale = _task('stale');
      final otherChannel = _task('other', channelId: 'psess_other_session');
      final newer = _task('newer',
          channelId: _session, userMessageId: 'user-msg-2');
      final alreadyDone = _task('done')..isComplete = true;
      final tasks = <String, ActiveTask>{
        _channel: stale,
        'psess_other_session': otherChannel,
        _session: newer,
        'channel_done': alreadyDone,
      };
      final typingSnapshots = <Set<String>>[];
      final released = <String>[];
      var finished = 0;
      stale.onTaskFinished = () => finished++;

      final settled = settleTrackedDmTasks(
        activeTasks: tasks,
        shouldSettle: (channelId, task) =>
            hostSessionMatchesChannel(_hostKey, channelId) &&
            task.userMessageId == 'user-msg-1',
        release: (channelId, task) => releaseTrackedDmTask(
          activeTasks: tasks,
          channelId: channelId,
          task: task,
          updateTypingAgentIds: () => typingSnapshots.add(tasks.values
              .where((t) => !t.isComplete)
              .map((t) => t.agentId)
              .toSet()),
          releaseForegroundTask: released.add,
        ),
      );

      expect(settled, 1);
      expect(tasks.containsKey(_channel), isFalse);
      expect(stale.isComplete, isTrue);
      expect(stale.dbSaveCompleter.isCompleted, isTrue);
      expect(finished, 1);
      expect(released, ['惜宝']);
      expect(typingSnapshots.single, {'agent1'});
      expect(tasks['psess_other_session'], same(otherChannel));
      expect(tasks[_session], same(newer));
      expect(tasks['channel_done'], same(alreadyDone));
    });

    test('同一 task 挂在两个 key 下时，第二个 key 不会重复 release', () {
      final task = _task('shared');
      final tasks = <String, ActiveTask>{'a': task, 'b': task};
      var releases = 0;
      final settled = settleTrackedDmTasks(
        activeTasks: tasks,
        shouldSettle: (_, __) => true,
        release: (_, t) {
          releases++;
          t.isComplete = true;
        },
      );
      expect(settled, 1);
      expect(releases, 1);
    });

    test('重复收口不会再摘一次表', () {
      final task = _task('t1');
      final tasks = {_channel: task};
      var releases = 0;
      final first = settleTrackedDmTasks(
        activeTasks: tasks,
        shouldSettle: (_, __) => true,
        release: (channelId, t) {
          releases++;
          releaseTrackedDmTask(
            activeTasks: tasks,
            channelId: channelId,
            task: t,
            updateTypingAgentIds: () {},
            releaseForegroundTask: (_) {},
          );
        },
      );
      final second = settleTrackedDmTasks(
        activeTasks: tasks,
        shouldSettle: (_, __) => true,
        release: (_, __) => releases++,
      );
      expect(first, 1);
      expect(second, 0);
      expect(releases, 1);
    });
  });

  // 直接打 ChatService 的生产入口，断言抽屉 typing 的两个 ValueNotifier、
  // 前台释放、半成品行删除与 send Future 解挂；纯函数测试即使把入口改成
  // return 0 也会全绿，这组用例就是防这个。
  group('ChatService 生产入口', () {
    late ChatService service;
    late List<String> released;

    setUp(() {
      service = ChatService();
      released = <String>[];
      service.debugReleaseForegroundTask = released.add;
      service.debugClearActiveTasks();
      service.debugNowMs = () => _now;
    });

    tearDown(() {
      service.debugReleaseForegroundTask = null;
      service.debugNowMs = null;
      service.debugClearActiveTasks();
      PeerAgentClientService.instance.debugClearRecoveryForTest();
      PeerAgentClientService.instance.debugClearPendingForTest();
    });

    test('主机 idle 精确认领：typing 清空、释放前台、删 partial', () {
      final task = _task('stale');
      task.partialMessageId = 'partial-1';
      var deleted = 0;
      task.deletePartial = () async {
        deleted++;
        task.partialMessageId = null;
      };
      service.debugRegisterActiveTask(_channel, task);
      expect(service.typingChannelIds.value, contains(_channel));
      expect(service.typingAgentIds.value, contains('agent1'));

      expect(service.settleHostIdleTurn(_signal()), 1);

      expect(task.isComplete, isTrue);
      expect(task.dbSaveCompleter.isCompleted, isTrue);
      expect(service.typingChannelIds.value, isNot(contains(_channel)));
      expect(service.typingAgentIds.value, isNot(contains('agent1')));
      expect(released, ['惜宝']);
      expect(deleted, 1);
      expect(task.partialMessageId, isNull);
      expect(task.deletePartial, isNull);
    });

    test('回放旧 idle 不收刚发的下一轮（真正的全局回归用例）', () {
      final fresh = _task(
        'fresh',
        startedAtMs: _now - 4000,
        requestId: 'brand-new-turn',
      );
      service.debugRegisterActiveTask(_channel, fresh);

      expect(
        service.settleHostIdleTurn(
          _signal(terminalTurnIds: const {'0b3a6207'}),
        ),
        0,
      );
      expect(fresh.isComplete, isFalse);
      expect(service.typingChannelIds.value, contains(_channel));
      expect(released, isEmpty);
    });

    test('主机未受理的回合不被收口', () {
      final unsent = _task('unsent', requestId: null);
      service.debugRegisterActiveTask(_channel, unsent);
      expect(service.settleHostIdleTurn(_signal(fromReset: true)), 0);
      expect(unsent.isComplete, isFalse);
    });

    test('短回合（<3 秒）也能收口', () {
      final short = _task('short', startedAtMs: _now - 500);
      service.debugRegisterActiveTask(_channel, short);
      expect(service.settleHostIdleTurn(_signal()), 1);
      expect(short.isComplete, isTrue);
    });

    test('主机时钟快到未来时整批不收', () {
      final task = _task('future');
      service.debugRegisterActiveTask(_channel, task);
      expect(
        service.settleHostIdleTurn(_signal(atMs: _now + 3600 * 1000)),
        0,
      );
      expect(task.isComplete, isFalse);
    });

    test('冷启动 hydration 用原始发送时刻，终态认领照样收', () {
      final restored = _task(
        'restored',
        startedAtMs: _now - 6 * 3600 * 1000,
      );
      service.debugRegisterActiveTask(_channel, restored);
      expect(service.settleHostIdleTurn(_signal()), 1);
      expect(restored.isComplete, isTrue);
    });

    test('任意远端 sessionId / 含冒号 sid 也能收口', () {
      final a = _task('sess', channelId: 'psess_sess-9');
      final b = _task('group', channelId: 'psess_group:g1:s1');
      service.debugRegisterActiveTask('psess_sess-9', a);
      service.debugRegisterActiveTask('psess_group:g1:s1', b);

      expect(
        service.settleHostIdleTurn(
          _signal(sessionKey: 'agent:agent1:sess-9'),
        ),
        1,
      );
      expect(
        service.settleHostIdleTurn(
          _signal(sessionKey: 'agent:agent1:group:g1:s1'),
        ),
        1,
      );
      expect(a.isComplete, isTrue);
      expect(b.isComplete, isTrue);
    });

    test('别的会话的 idle 不误收', () {
      final task = _task('other');
      service.debugRegisterActiveTask(_channel, task);
      expect(
        service.settleHostIdleTurn(
          _signal(sessionKey: 'agent:agent1:dm_agent1_user_999'),
        ),
        0,
      );
      expect(task.isComplete, isFalse);
    });

    test('恢复票据按 userMessageId 精确认领，不碰同频道的下一轮', () {
      // 旧假绿用例把「下一轮」放在别的频道，退化成「按频道全收」也会全绿。
      final stale = _task('stale', userMessageId: 'u1');
      final newer = _task('newer',
          channelId: _channel, userMessageId: 'u2', requestId: 'new-turn');
      service.debugRegisterActiveTask(_channel, stale);
      service.debugHoldDeferredTask(_channel, newer);

      expect(
        service.settleRecoveryTurn(channelId: _channel, userMessageId: 'u1'),
        1,
      );
      expect(stale.isComplete, isTrue);
      expect(newer.isComplete, isFalse);
      // 退化成「按频道全收」会连 newer 一起 release（2 次）并 complete 它的
      // dbSaveCompleter；这两条断言就是防那个退化。deferred 任务不在
      // _activeTasks 里，所以 typing 集合清空是预期的，不能拿它当断言。
      expect(released, ['惜宝']);
      expect(newer.dbSaveCompleter.isCompleted, isFalse);
    });

    test('票据缺 userMessageId 时不做退化匹配，由主机 idle 路径兜底', () {
      final stale = _task('stale', userMessageId: '');
      service.debugRegisterActiveTask(_channel, stale);
      expect(
        service.settleRecoveryTurn(channelId: _channel, userMessageId: ''),
        0,
      );
      expect(stale.isComplete, isFalse);
      expect(service.settleHostIdleTurn(_signal()), 1);
      expect(stale.isComplete, isTrue);
    });

    test('活跃表 + 排队表一起收口，前台计数全部归零', () {
      final active = _task('active');
      final queued = _task('queued', userMessageId: 'queued');
      // 同频道里用户刚发的下一轮：request id 不同，旧 idle 不能收掉它。
      final fresh = _task('fresh',
          userMessageId: 'fresh', requestId: 'new-turn');
      service.debugRegisterActiveTask(_channel, active);
      service.debugHoldDeferredTask(_channel, queued);
      service.debugHoldDeferredTask(_channel, fresh);

      expect(service.settleHostIdleTurn(_signal()), 2);
      expect(active.isComplete, isTrue);
      expect(queued.isComplete, isTrue);
      expect(queued.dbSaveCompleter.isCompleted, isTrue);
      expect(fresh.isComplete, isFalse);
      expect(released, ['惜宝', '惜宝']);
      // fresh 仍留在排队表，可由后续恢复票据精确认领。
      expect(
        service.settleRecoveryTurn(channelId: _channel, userMessageId: 'fresh'),
        1,
      );
      expect(fresh.isComplete, isTrue);
    });

    test('release 抛异常时不冒泡，前台/completer/typing/partial 仍被收口', () {
      // 旧假绿用例把抛错点放在 ValueNotifier listener 上，但 Flutter
      // notifyListeners 会吞掉 listener 异常并 reportError，try/catch 根本
      // 不会进。这里让注入的 release 真的抛错，才覆盖到隔离路径。
      final task = _task('boom');
      task.partialMessageId = 'partial-boom';
      var deleted = 0;
      task.deletePartial = () async => deleted++;
      service.debugRegisterActiveTask(_channel, task);
      service.debugReleaseForegroundTask = (_) => throw StateError('release boom');

      final previousOnError = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails _) {};
      try {
        expect(() => service.settleHostIdleTurn(_signal()), returnsNormally);
      } finally {
        FlutterError.onError = previousOnError;
      }
      expect(task.isComplete, isTrue);
      expect(task.dbSaveCompleter.isCompleted, isTrue);
      expect(service.typingChannelIds.value, isNot(contains(_channel)));
      expect(service.typingAgentIds.value, isNot(contains('agent1')));
      // 抛错时 Expando 未置位，后续正常终态路径还能重放 release；这里不
      // 补偿二次 release，正是为了避免前台计数被减两次。
      expect(released, isEmpty);
      expect(deleted, 1);
    });

    test('send Future 被解挂、磁盘 inflight 行真的被清（根因闭环）', () async {
      const requestId = '0b3a6207';
      final deleted = <String>[];
      PeerAgentClientService.instance.debugDeletedInflightIds = deleted;
      addTearDown(() =>
          PeerAgentClientService.instance.debugDeletedInflightIds = null);
      final future = PeerAgentClientService.instance.debugSeedPendingTurn(
        requestId: requestId,
        peerId: 'p',
        channelId: _channel,
        sessionId: _session,
      );
      var done = false;
      unawaited(future.then((_) => done = true));
      final task = _task('stale');
      service.debugRegisterActiveTask(_channel, task);

      expect(service.settleHostIdleTurn(_signal()), 1);
      await future;
      await Future<void>.delayed(Duration.zero);
      expect(done, isTrue);
      expect(
        PeerAgentClientService.instance.hasInflightForChannel(_channel),
        isFalse,
      );
      // 不只是内存态：deleteInflightTurn 的调用路径必须真的走到。
      expect(deleted, contains(requestId));
    });

    test('审批卡未答时不解挂 pending、不删磁盘行（阻断 1）', () async {
      const requestId = '0b3a6207';
      final deleted = <String>[];
      PeerAgentClientService.instance.debugDeletedInflightIds = deleted;
      addTearDown(() =>
          PeerAgentClientService.instance.debugDeletedInflightIds = null);
      final future = PeerAgentClientService.instance.debugSeedPendingTurn(
        requestId: requestId,
        peerId: 'p',
        channelId: _channel,
        sessionId: _session,
      );
      PeerAgentClientService.instance.debugSeedApprovalGate(
        requestId,
        openApprovals: 1,
        bufferedDone: true,
      );
      var futureDone = false;
      unawaited(future.then((_) => futureDone = true));
      final task = _task('stale');
      service.debugRegisterActiveTask(_channel, task);

      // UI 侧照常收口（typing / 前台），但 send Future 与 pending 保持原样。
      expect(service.settleHostIdleTurn(_signal()), 1);
      expect(task.isComplete, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(futureDone, isFalse);
      expect(
        PeerAgentClientService.instance.debugPendingExists(requestId),
        isTrue,
      );
      expect(deleted, isEmpty, reason: 'pending 还在，磁盘行不能提前删');
    });

    test('显式失败 reason 全集走错误终态（重要 2）', () async {
      const failedReasons = <String>[
        'cancelled',
        'error',
        'lost',
        'node_offline',
        'hub_restart',
        'superseded',
        'timeout',
        'timeout_turn',
        'timeout_hard',
      ];
      for (final reason in failedReasons) {
        const requestId = '0b3a6207';
        PeerAgentClientService.instance.debugDeletedInflightIds = <String>[];
        final future = PeerAgentClientService.instance.debugSeedPendingTurn(
          requestId: requestId,
          peerId: 'p',
          channelId: _channel,
          sessionId: _session,
        );
        final task = _task('stale-$reason');
        service.debugRegisterActiveTask(_channel, task);
        expect(
          service.settleHostIdleTurn(
            _signal(terminalReasons: {'0b3a6207': reason}),
          ),
          1,
        );
        await expectLater(future, throwsA(isA<Exception>()));
        await Future<void>.delayed(Duration.zero);
        service.debugClearActiveTasks();
      }
      PeerAgentClientService.instance.debugDeletedInflightIds = null;
    });

    test('带正文的成功 reason 与未知 reason 不误写成错误（重要 3）',
        () async {
      // timeout_explained / cursor_notice / reply_settle / timeout_idle 在主机
      // 侧都可能是带正文的 TurnEnd::Finished；未知透传值也不能猜成失败。
      // 关键是「绝不凭空合成终稿」：没有 durable 正文时带 host_idle 标记，
      // 让发送路径跳过落库而不是写「Task completed」。
      const successReasons = <String>[
        'end_turn',
        'reply_settle',
        'timeout_explained',
        'cursor_notice',
        'timeout_idle',
        'brand_new_host_reason',
      ];
      for (final reason in successReasons) {
        const requestId = '0b3a6207';
        PeerAgentClientService.instance.debugDeletedInflightIds = <String>[];
        final future = PeerAgentClientService.instance.debugSeedPendingTurn(
          requestId: requestId,
          peerId: 'p',
          channelId: _channel,
          sessionId: _session,
        );
        final task = _task('ok-$reason');
        service.debugRegisterActiveTask(_channel, task);
        expect(
          service.settleHostIdleTurn(
            _signal(terminalReasons: {'0b3a6207': reason}),
          ),
          1,
        );
        final result = await future;
        expect(result.content, isEmpty, reason: '不许凭空造终稿');
        expect(result.metadata?['host_idle'], isTrue,
            reason: '发送路径据此跳过空回复落库');
        await Future<void>.delayed(Duration.zero);
        service.debugClearActiveTasks();
      }
      PeerAgentClientService.instance.debugDeletedInflightIds = null;
    });

    test('审批归零后 host_idle 进 metadata，不写 Task completed（最终复审）',
        () async {
      const requestId = '0b3a6207';
      PeerAgentClientService.instance.debugDeletedInflightIds = <String>[];
      addTearDown(() =>
          PeerAgentClientService.instance.debugDeletedInflightIds = null);
      final future = PeerAgentClientService.instance.debugSeedPendingTurn(
        requestId: requestId,
        peerId: 'p',
        channelId: _channel,
        sessionId: _session,
      );
      PeerAgentClientService.instance.debugSeedApprovalGate(
        requestId,
        openApprovals: 1,
      );
      final task = _task('approval');
      service.debugRegisterActiveTask(_channel, task);
      expect(service.settleHostIdleTurn(_signal()), 1);
      await Future<void>.delayed(Duration.zero);

      PeerAgentClientService.instance.debugResolveApprovals(requestId);
      final result = await future;
      expect(result.content, isEmpty);
      expect(result.metadata?['host_idle'], isTrue,
          reason: '_finishPending 只透 data.metadata，顶层标记会丢');
    });

    test('审批归零后失败 reason 走错误终态而非成功（最终复审）', () async {
      const requestId = '0b3a6207';
      PeerAgentClientService.instance.debugDeletedInflightIds = <String>[];
      addTearDown(() =>
          PeerAgentClientService.instance.debugDeletedInflightIds = null);
      final future = PeerAgentClientService.instance.debugSeedPendingTurn(
        requestId: requestId,
        peerId: 'p',
        channelId: _channel,
        sessionId: _session,
      );
      PeerAgentClientService.instance.debugSeedApprovalGate(
        requestId,
        openApprovals: 1,
      );
      final task = _task('approval-fail');
      service.debugRegisterActiveTask(_channel, task);
      expect(
        service.settleHostIdleTurn(
          _signal(terminalReasons: const {'0b3a6207': 'error'}),
        ),
        1,
      );
      await Future<void>.delayed(Duration.zero);

      PeerAgentClientService.instance.debugResolveApprovals(requestId);
      await expectLater(future, throwsA(isA<Exception>()));
    });

    test('终态 reason 分派：deferred 不写 Task completed', () async {
      const requestId = '0b3a6207';
      PeerAgentClientService.instance.debugDeletedInflightIds = <String>[];
      addTearDown(() =>
          PeerAgentClientService.instance.debugDeletedInflightIds = null);
      final future = PeerAgentClientService.instance.debugSeedPendingTurn(
        requestId: requestId,
        peerId: 'p',
        channelId: _channel,
        sessionId: _session,
      );
      final task = _task('stale');
      service.debugRegisterActiveTask(_channel, task);

      expect(
        service.settleHostIdleTurn(
          _signal(terminalReasons: const {'0b3a6207': 'deferred'}),
        ),
        1,
      );
      final result = await future;
      // deferred 必须带进 metadata，_sendViaPeerProtocol 才会跳过空回复。
      expect(result.metadata?['deferred'], isTrue);
      await Future<void>.delayed(Duration.zero);
    });

    test('终态 reason 分派：error / cancelled 走错误终态而非成功', () async {
      for (final reason in <String>['error', 'cancelled']) {
        const requestId = '0b3a6207';
        PeerAgentClientService.instance.debugDeletedInflightIds = <String>[];
        final future = PeerAgentClientService.instance.debugSeedPendingTurn(
          requestId: requestId,
          peerId: 'p',
          channelId: _channel,
          sessionId: _session,
        );
        final task = _task('stale-$reason');
        service.debugRegisterActiveTask(_channel, task);

        expect(
          service.settleHostIdleTurn(
            _signal(terminalReasons: {'0b3a6207': reason}),
          ),
          1,
        );
        await expectLater(future, throwsA(isA<Exception>()));
        await Future<void>.delayed(Duration.zero);
      }
      PeerAgentClientService.instance.debugDeletedInflightIds = null;
    });

    test('孤儿兜底只清 UI，不解挂仍在跑的 send Future', () async {
      const requestId = 'orphan-turn';
      PeerAgentClientService.instance.debugDeletedInflightIds = <String>[];
      addTearDown(() =>
          PeerAgentClientService.instance.debugDeletedInflightIds = null);
      var futureDone = false;
      final future = PeerAgentClientService.instance.debugSeedPendingTurn(
        requestId: requestId,
        peerId: 'p',
        channelId: 'psess_no_such_session',
        sessionId: 'no_such_session',
      );
      unawaited(future.then((_) => futureDone = true));
      final stale = _task(
        'orphan',
        channelId: 'psess_no_such_session',
        requestId: requestId,
        startedAtMs: _now - 10 * 60 * 1000,
        lastActivityAtMs: _now - 10 * 60 * 1000,
      );
      final di = GetIt.instance;
      final previous = di.isRegistered<SessionRuntimeMirror>()
          ? di<SessionRuntimeMirror>()
          : null;
      if (previous != null) di.unregister<SessionRuntimeMirror>();
      final mirror = SessionRuntimeMirror();
      di.registerSingleton<SessionRuntimeMirror>(mirror);
      addTearDown(() {
        di.unregister<SessionRuntimeMirror>();
        if (previous != null) {
          di.registerSingleton<SessionRuntimeMirror>(previous);
        }
        mirror.dispose();
      });
      service.debugRegisterActiveTask('psess_no_such_session', stale);

      expect(service.settleOrphanedDmTasks(), 1);
      expect(stale.isComplete, isTrue);
      // 关键：drawer typing 清了，但远端可能还在跑，绝不把 send Future 判死。
      expect(futureDone, isFalse);
      expect(
        PeerAgentClientService.instance.hasInflightForChannel(
          'psess_no_such_session',
        ),
        isTrue,
      );
      expect(PeerAgentClientService.instance.debugDeletedInflightIds, isEmpty);
    });

    test('孤儿兜底：mirror 无该会话 + 静默 5 分钟才收', () {
      final stale = _task(
        'orphan',
        channelId: 'psess_no_such_session',
        startedAtMs: _now - 10 * 60 * 1000,
        lastActivityAtMs: _now - 10 * 60 * 1000,
      );
      final fresh = _task(
        'fresh',
        channelId: 'psess_no_such_session_2',
        startedAtMs: _now - 1000,
        lastActivityAtMs: _now - 1000,
      );
      final di = GetIt.instance;
      final previous = di.isRegistered<SessionRuntimeMirror>()
          ? di<SessionRuntimeMirror>()
          : null;
      if (previous != null) di.unregister<SessionRuntimeMirror>();
      final mirror = SessionRuntimeMirror();
      di.registerSingleton<SessionRuntimeMirror>(mirror);
      addTearDown(() {
        di.unregister<SessionRuntimeMirror>();
        if (previous != null) {
          di.registerSingleton<SessionRuntimeMirror>(previous);
        }
        mirror.dispose();
      });
      service.debugRegisterActiveTask('psess_no_such_session', stale);
      service.debugRegisterActiveTask('psess_no_such_session_2', fresh);

      expect(service.settleOrphanedDmTasks(), 1);
      expect(stale.isComplete, isTrue);
      expect(fresh.isComplete, isFalse);
    });

    test('startedAtMs=0 的老库降级行不会被当成刚创建', () {
      final legacy = _task('legacy', startedAtMs: 0);
      service.debugRegisterActiveTask(_channel, legacy);
      // 精确认领不依赖任务年龄，老行照样按 turn_id 收。
      expect(service.settleHostIdleTurn(_signal()), 1);
      expect(legacy.isComplete, isTrue);
      expect(legacy.startedAtMs, 0);
    });

    test('重复 idle 幂等：第二次 flush 不再 release 前台', () {
      final task = _task('dup');
      service.debugRegisterActiveTask(_channel, task);
      expect(service.settleHostIdleTurn(_signal()), 1);
      expect(released, ['惜宝']);
      // 已摘表，重复信号命中不到任何任务。
      expect(service.settleHostIdleTurn(_signal()), 0);
      expect(released, ['惜宝']);
    });

    test('deferred 排队回合收口也删 partial（重要 4）', () {
      final queued = _task('queued', userMessageId: 'u-queued');
      queued.partialMessageId = 'partial-queued';
      var deleted = 0;
      queued.deletePartial = () async {
        deleted++;
        queued.partialMessageId = null;
      };
      service.debugHoldDeferredTask(_channel, queued);
      expect(service.settleHostIdleTurn(_signal()), 1);
      expect(queued.isComplete, isTrue);
      expect(deleted, 1);
      expect(queued.partialMessageId, isNull);
      expect(queued.deletePartial, isNull);
    });

    test('双删 partial 幂等：deletePartial 只调用一次', () {
      final task = _task('partial');
      task.partialMessageId = 'p1';
      var deleted = 0;
      task.deletePartial = () async {
        deleted++;
        task.partialMessageId = null;
      };
      service.debugRegisterActiveTask(_channel, task);
      expect(service.settleHostIdleTurn(_signal()), 1);
      expect(service.settleHostIdleTurn(_signal()), 0);
      expect(deleted, 1);
      expect(task.partialMessageId, isNull);
    });

    test('getIt.reset 后重注册 mirror 仍自动带上收口回调', () {
      final di = GetIt.instance;
      final previous = di.isRegistered<SessionRuntimeMirror>()
          ? di<SessionRuntimeMirror>()
          : null;
      final mirror = SessionRuntimeMirror();
      if (previous != null) di.unregister<SessionRuntimeMirror>();
      di.registerSingleton<SessionRuntimeMirror>(mirror);
      addTearDown(() {
        di.unregister<SessionRuntimeMirror>();
        if (previous != null) {
          di.registerSingleton<SessionRuntimeMirror>(previous);
        }
        mirror.dispose();
      });
      // 组合根的接线点每次都可重放（幂等），不依赖静态订阅防重位。
      AppBootstrap.debugBindPeerTurnSettlement();
      expect(mirror.onHostIdle, isNotNull);

      final task = _task('reset');
      service.debugRegisterActiveTask(_channel, task);
      expect(
        mirror.apply(<String, dynamic>{
          'session_key': _hostKey,
          'revision': 1,
          'state': 'idle',
          'turn_id': '',
          'queue': <dynamic>[],
          'at': _now - 1000,
          'last_terminal': <String, dynamic>{
            'turn_id': '0b3a6207',
            'reason': 'end_turn',
          },
        }),
        isTrue,
      );
      mirror.flushHostIdle();
      expect(task.isComplete, isTrue);
    });

    test('主机 idle 精确把 hub-live 占位标 finalized（重要 5）', () async {
      // 用真实 DB：ChatService 的 _finalizeHostIdlePlaceholders 只认
      // status:streaming 且未 finalized 的 hub-live-<turnId> 行。
      const placeholderId = 'hub-live-0b3a6207';
      final db = LocalDatabaseService();
      await db.createMessage(
        id: placeholderId,
        channelId: _channel,
        senderId: 'agent1',
        senderType: 'agent',
        senderName: '惜宝',
        content: '半段',
        messageType: 'text',
        metadata: <String, dynamic>{
          'status': 'streaming',
          'request_id': '0b3a6207',
        },
      );
      addTearDown(() async {
        try {
          await db.deleteMessage(placeholderId);
        } catch (_) {}
      });

      final task = _task('placeholder');
      service.debugRegisterActiveTask(_channel, task);
      expect(service.settleHostIdleTurn(_signal()), 1);
      // 占位收尾是 fire-and-forget，等它跑完。
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        final row = await db.getMessageById(placeholderId);
        final meta = row?['metadata'];
        if (meta is String && meta.contains('finalized')) break;
      }
      final row = await db.getMessageById(placeholderId);
      expect(row, isNotNull);
      expect(row!['metadata'], contains('finalized'));
      expect(row['metadata'], contains('done'));
    });

    test('relay forwardDm 拿到 request id 并能按主机终态解挂', () async {
      // 直接测 relay 的两个原语：onRequestStarted 透传 + settlePendingForHostIdle。
      String? seenId;
      final relay = PouchTurnRelay.instance;
      const requestId = 'relay-turn-1';
      // 用 debugSeedPendingTurn 的对等物：relay._forward 是私有的，这里通过
      // settlePendingForHostIdle 造一个 pending 并验证它被解开。
      final future = relay.debugSeedRelayPending(
        requestId: requestId,
        onRequestStarted: (id) => seenId = id,
      );
      expect(seenId, requestId);
      var done = false;
      unawaited(future.then((_) => done = true));
      expect(
        relay.settlePendingForHostIdle(<String, String>{requestId: 'end_turn'}),
        1,
      );
      await future;
      expect(done, isTrue);
      // 重复解挂幂等。
      expect(
        relay.settlePendingForHostIdle(<String, String>{requestId: 'end_turn'}),
        0,
      );
    });

    test('组合根接线：mirror 收敛后直接清掉抽屉 typing', () {
      final di = GetIt.instance;
      final hadRegistration = di.isRegistered<SessionRuntimeMirror>();
      final previous =
          hadRegistration ? di<SessionRuntimeMirror>() : null;
      final mirror = SessionRuntimeMirror();
      if (hadRegistration) di.unregister<SessionRuntimeMirror>();
      di.registerSingleton<SessionRuntimeMirror>(mirror);
      addTearDown(() {
        di.unregister<SessionRuntimeMirror>();
        if (previous != null) {
          di.registerSingleton<SessionRuntimeMirror>(previous);
        }
        mirror.dispose();
      });
      AppBootstrap.debugBindPeerTurnSettlement();

      final task = _task('e2e');
      service.debugRegisterActiveTask(_channel, task);

      expect(
        mirror.apply(<String, dynamic>{
          'session_key': _hostKey,
          'revision': 1,
          'state': 'idle',
          'turn_id': '',
          'queue': <dynamic>[],
          'at': _now - 1000,
          'last_terminal': <String, dynamic>{
            'turn_id': '0b3a6207',
            'reason': 'end_turn',
          },
        }),
        isTrue,
      );
      // 逐帧不发信号，必须收敛后才收口。
      expect(task.isComplete, isFalse);
      mirror.flushHostIdle();
      expect(task.isComplete, isTrue);
      expect(service.typingChannelIds.value, isNot(contains(_channel)));
      expect(released, ['惜宝']);
    });
  });

  group('恢复票据事件端到端（组合根订阅链）', () {
    late ChatService service;
    late List<String> released;

    setUp(() {
      service = ChatService();
      released = <String>[];
      service.debugReleaseForegroundTask = released.add;
      service.debugClearActiveTasks();
      AppBootstrap.debugBindPeerTurnSettlement();
    });

    tearDown(() {
      service.debugReleaseForegroundTask = null;
      service.debugClearActiveTasks();
      PeerAgentClientService.instance.debugClearRecoveryForTest();
      PeerAgentClientService.instance.debugClearPendingForTest();
    });

    PeerTurnRecoveryEvent event(
      PeerTurnRecoveryPhase phase,
      String userMessageId,
    ) =>
        PeerTurnRecoveryEvent(
          phase,
          PeerRecoveryTicket(
            requestId: 'r1',
            peerId: 'p',
            remoteAgentId: 'ra',
            localAgentId: 'agent1',
            channelId: _channel,
            sessionId: _session,
            userMessageId: userMessageId,
            userId: 'user',
            userName: 'User',
            agentName: '惜宝',
            receivedLength: 0,
            promptContent: 'hi',
            createdAtMs: _now,
          ),
        );

    for (final phase in <PeerTurnRecoveryPhase>[
      PeerTurnRecoveryPhase.recovered,
      PeerTurnRecoveryPhase.failed,
      PeerTurnRecoveryPhase.cancelled,
    ]) {
      test('$phase 相位收口同一轮，recovering 不收', () async {
        final stale = _task('stale', userMessageId: 'u1');
        service.debugRegisterActiveTask(_channel, stale);

        PeerAgentClientService.instance
            .debugEmitRecoveryEvent(event(PeerTurnRecoveryPhase.recovering, 'u1'));
        await Future<void>.delayed(Duration.zero);
        expect(stale.isComplete, isFalse);

        PeerAgentClientService.instance.debugEmitRecoveryEvent(event(phase, 'u1'));
        await Future<void>.delayed(Duration.zero);
        expect(stale.isComplete, isTrue);
        expect(released, ['惜宝']);
      });
    }
  });

  group('hydration / 恢复回合收尾', () {
    test('buildRestoredDmTask 保留磁盘记录里的原始 startedAtMs', () {
      const rec = PeerInflightTurnRecord(
        requestId: 'r1',
        peerId: 'p',
        remoteAgentId: 'ra',
        localAgentId: 'agent1',
        channelId: _channel,
        sessionId: _session,
        userMessageId: 'u1',
        userId: 'user',
        userName: 'User',
        agentName: '惜宝',
        receivedLength: 0,
        startedAtMs: 1000000,
        updatedAtMs: 1000000,
      );
      final task = AgentMessagingService.buildRestoredDmTask(
        rec: rec,
        agentId: 'agent1',
        agentName: '惜宝',
      );
      expect(task.startedAtMs, 1000000);
      expect(task.channelId, _channel);
      expect(task.userMessageId, 'u1');
    });

    test('finishRestoredDmTurn 不摘掉槽位上已被下一轮占用的任务', () {
      final tasks = <String, ActiveTask>{};
      final releasedNames = <String>[];
      AgentMessagingService build() => AgentMessagingService(
            db: LocalDatabaseService(),
            uuid: const Uuid(),
            activeTasks: tasks,
            saveMessageToChannel: (Message m, String id,
                    {String? channelId}) async {},
            updateTypingAgentIds: () {},
            releaseForegroundTask: releasedNames.add,
            loadChannelMessages: (String id, {int limit = 100}) async =>
                <Message>[],
            getMessageById: (String id) async => null,
          );

      final restored = _task('restored');
      tasks[_channel] = restored;
      build().finishRestoredDmTurn(_channel, restored);
      expect(tasks, isEmpty);
      expect(restored.isComplete, isTrue);
      expect(restored.dbSaveCompleter.isCompleted, isTrue);
      expect(releasedNames, ['惜宝']);

      final newer = _task('newer');
      final restored2 = _task('restored2');
      tasks[_channel] = newer;
      releasedNames.clear();
      build().finishRestoredDmTurn(_channel, restored2);
      expect(tasks[_channel], same(newer));
      expect(newer.isComplete, isFalse);
      expect(restored2.isComplete, isTrue);
      expect(releasedNames, ['惜宝']);
    });
  });
}

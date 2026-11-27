import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/services/session_runtime_mirror.dart';

const _key = 'agent:agent1:dm_agent1_user_1795679605398';

/// 字段与 SessionState.fromSnapshot / 主机 session_runtime.rs::snapshot() 一致。
Map<String, dynamic> snap({
  String key = _key,
  int revision = 1,
  String state = 'running',
  String turnId = 't1',
  Object? lastTerminal,
  List<Map<String, dynamic>>? queue,
  int at = 1795710327051,
  String hubId = 'hub-a',
  bool flow = false,
}) =>
    <String, dynamic>{
      'session_key': key,
      'revision': revision,
      'generation': 7,
      'state': state,
      // 主机 snapshot() 在 idle 时把这三个字段置空，夹具跟生产保持一致。
      'turn_id': state == 'running' ? turnId : '',
      'peer_id': state == 'running' ? 'phone' : '',
      'phase': state == 'running' ? 'streaming' : '',
      'answer_settled': false,
      'started_at_ms': 1795710000000,
      'last_progress_at_ms': 1795710300000,
      'last_terminal': lastTerminal,
      'queue': queue ?? <Map<String, dynamic>>[],
      'at': at,
      'hub_id': hubId,
      if (flow) 'flow': true,
    };

Map<String, dynamic> terminal({
  String turnId = '0b3a6207',
  int revision = 2,
}) =>
    <String, dynamic>{
      'turn_id': turnId,
      'reason': 'end_turn',
      'at_ms': 1795710327040,
      'revision': revision,
    };

void main() {
  late SessionRuntimeMirror mirror;
  late List<HostIdleSignal> signals;

  setUp(() {
    mirror = SessionRuntimeMirror();
    signals = <HostIdleSignal>[];
    mirror.onHostIdle = signals.add;
  });

  tearDown(() => mirror.dispose());

  test('running 帧不发信号；idle 帧只在 flush 后发一条并带终态 turn id', () {
    expect(mirror.apply(snap(revision: 1)), isTrue);
    mirror.flushHostIdle();
    expect(signals, isEmpty);

    expect(
      mirror.apply(snap(
        revision: 2,
        state: 'idle',
        turnId: '',
        lastTerminal: terminal(),
      )),
      isTrue,
    );
    // 收敛前不发：回放里这条 idle 后面可能紧跟 running(rev+1)。
    expect(signals, isEmpty);

    mirror.flushHostIdle();
    expect(signals, hasLength(1));
    expect(signals.single.sessionKey, _key);
    expect(signals.single.terminalTurnIds, {'0b3a6207'});
    expect(signals.single.fromReset, isFalse);
    expect(signals.single.atMs, 1795710327051);

    // flush 幂等：没有新的权威帧不重复收口。
    mirror.flushHostIdle();
    expect(signals, hasLength(1));
  });

  test('回放中 idle(revN) → running(revN+1) 的窗口不收口（阻断 1）', () {
    // 真实事故形态：主机每轮结束发 idle、下轮开始发 running。逐帧同步发信号
    // 会把正在跑的新回合连同排队任务一起摘掉。
    expect(
      mirror.apply(snap(
        revision: 2,
        state: 'idle',
        turnId: '',
        lastTerminal: terminal(turnId: '41c5a1d8'),
      )),
      isTrue,
    );
    expect(
      mirror.apply(snap(
        revision: 3,
        state: 'running',
        turnId: '0b3a6207',
        lastTerminal: terminal(turnId: '41c5a1d8'),
      )),
      isTrue,
    );
    mirror.flushHostIdle();
    expect(signals, isEmpty);

    // 主机最终真的 idle 了才发，且带上两帧累积的终态 id。
    expect(
      mirror.apply(snap(
        revision: 4,
        state: 'idle',
        turnId: '',
        lastTerminal: terminal(turnId: '0b3a6207', revision: 4),
      )),
      isTrue,
    );
    mirror.flushHostIdle();
    expect(signals, hasLength(1));
    expect(signals.single.terminalTurnIds, {'41c5a1d8', '0b3a6207'});
  });

  test('events_sync 重放的旧 revision 被拒，不重复收口', () {
    expect(
      mirror.apply(snap(
          revision: 5,
          state: 'idle',
          turnId: '',
          lastTerminal: terminal())),
      isTrue,
    );
    mirror.flushHostIdle();
    signals.clear();
    expect(
      mirror.apply(snap(
          revision: 3,
          state: 'idle',
          turnId: '',
          lastTerminal: terminal())),
      isFalse,
    );
    mirror.flushHostIdle();
    expect(signals, isEmpty);
  });

  test('队列还没空时不算「没有任何在途回合」', () {
    expect(
      mirror.apply(snap(
        revision: 1,
        state: 'idle',
        turnId: '',
        queue: [
          <String, dynamic>{'request_id': 'r2', 'position': 1},
        ],
        lastTerminal: terminal(),
      )),
      isTrue,
    );
    mirror.flushHostIdle();
    expect(signals, isEmpty);
  });

  test('queue 里的 request id 也进 seenTurnIds', () {
    expect(
      mirror.apply(snap(
        revision: 1,
        state: 'running',
        turnId: 'running-1',
        queue: [
          <String, dynamic>{'request_id': 'queued-2', 'position': 1},
        ],
      )),
      isTrue,
    );
    expect(
      mirror.apply(snap(
          revision: 2,
          state: 'idle',
          turnId: '',
          lastTerminal: terminal())),
      isTrue,
    );
    mirror.flushHostIdle();
    expect(signals.single.seenTurnIds, {'running-1', 'queued-2'});
  });

  test('flow 节点会话不触发 DM 任务收口', () {
    expect(
      mirror.apply(snap(
        key: 'agent:agent1:flow_run1',
        revision: 1,
        state: 'idle',
        turnId: '',
        lastTerminal: terminal(),
        flow: true,
      )),
      isTrue,
    );
    mirror.flushHostIdle();
    expect(signals, isEmpty);
  });

  test('全量对账的 force 落地也会发出 host idle 信号', () {
    expect(
      mirror.apply(
        snap(
          revision: 1,
          state: 'idle',
          turnId: '',
          lastTerminal: terminal(),
        ),
        force: true,
      ),
      isTrue,
    );
    mirror.flushHostIdle();
    expect(signals, hasLength(1));
    expect(signals.single.sessionKey, _key);
  });

  test('reconcileTo 的直接复位（换 hub / 快照缺会话）标成 fromReset', () {
    // 这两条路径不经过 apply()：主机换代或全量快照里没有该会话时，
    // 旧 hub 不会再补一条 idle，必须由复位本身通知组合根。
    expect(mirror.apply(snap(revision: 1, state: 'running')), isTrue);
    mirror.flushHostIdle();
    signals.clear();
    mirror.reconcileTo([], hubId: 'hub-b', sourcePeerId: 'phone');
    mirror.flushHostIdle();
    expect(signals.any((s) => s.sessionKey == _key && s.fromReset), isTrue);

    signals.clear();
    // hubId 必须与换代后的 _hubId 一致，否则 apply 会被身份校验拒掉，
    // 测不到「快照缺会话」这条复位路径。
    expect(
      mirror.apply(snap(
        revision: 2,
        state: 'running',
        hubId: 'hub-b',
      )),
      isTrue,
    );
    mirror.flushHostIdle();
    mirror.reconcileTo(
      [
        snap(
          key: 'agent:agent1:other-session',
          state: 'idle',
          hubId: 'hub-b',
        )
      ],
      hubId: 'hub-b',
      sourcePeerId: 'phone',
    );
    mirror.flushHostIdle();
    expect(signals.any((s) => s.sessionKey == _key && s.fromReset), isTrue);
  });

  test('快照里仍 running 的会话不发收口信号（换 hub 也不发）', () {
    expect(
      mirror.apply(snap(revision: 1, state: 'running', hubId: 'hub-a')),
      isTrue,
    );
    mirror.flushHostIdle();
    signals.clear();
    mirror.reconcileTo(
      [snap(key: _key, revision: 2, state: 'running', hubId: 'hub-a')],
      hubId: 'hub-a',
      sourcePeerId: 'phone',
    );
    mirror.flushHostIdle();
    expect(signals, isEmpty);
    expect(mirror.peek(_key)?.value.isRunning, isTrue);

    // 真正换代：_hubId 已经是 hub-a，新 hub 同一 key 仍 running。
    signals.clear();
    mirror.reconcileTo(
      [snap(key: _key, revision: 3, state: 'running', hubId: 'hub-b')],
      hubId: 'hub-b',
      sourcePeerId: 'phone',
    );
    mirror.flushHostIdle();
    expect(signals, isEmpty);
    expect(mirror.peek(_key)?.value.isRunning, isTrue);
  });

  test('换 hub / 缺会话复位对 flow 会话不发 DM 收口信号', () {
    const flowKey = 'agent:agent1:flow_run1';
    expect(
      mirror.apply(
          snap(key: flowKey, revision: 1, state: 'running', hubId: 'hub-a')),
      isTrue,
    );
    mirror.flushHostIdle();
    signals.clear();
    mirror.reconcileTo([], hubId: 'hub-b', sourcePeerId: 'phone');
    mirror.flushHostIdle();
    expect(signals.where((s) => s.sessionKey == flowKey), isEmpty);
  });

  test('换代清空 sessions 时，已 idle 的旧会话也发复位信号', () {
    // 旧实现 `if (!current.isRunning && current.queue.isEmpty) continue`
    // 会把这条唯一的权威信号吞掉，ActiveTask 永久挂着。
    expect(
      mirror.apply(snap(
          revision: 1,
          state: 'idle',
          turnId: '',
          lastTerminal: terminal())),
      isTrue,
    );
    mirror.flushHostIdle();
    signals.clear();
    mirror.reconcileTo([], hubId: 'hub-a', sourcePeerId: 'phone');
    mirror.flushHostIdle();
    expect(signals.where((s) => s.sessionKey == _key), hasLength(1));
  });

  test('换代不清空终态 / 受理过的 request id，复位信号仍能认领', () {
    expect(
      mirror.apply(snap(
        revision: 1,
        state: 'running',
        turnId: '70c708d0',
      )),
      isTrue,
    );
    expect(
      mirror.apply(snap(
          revision: 2,
          state: 'idle',
          turnId: '',
          lastTerminal: terminal(turnId: '70c708d0', revision: 2))),
      isTrue,
    );
    mirror.flushHostIdle();
    signals.clear();
    mirror.reconcileTo([], hubId: 'hub-b', sourcePeerId: 'phone');
    mirror.flushHostIdle();
    final reset = signals.firstWhere((s) => s.sessionKey == _key);
    expect(reset.fromReset, isTrue);
    expect(reset.terminalTurnIds, contains('70c708d0'));
    expect(reset.seenTurnIds, contains('70c708d0'));
  });

  test('没绑定回调时行为不变', () {
    mirror.onHostIdle = null;
    expect(
      mirror.apply(snap(
        revision: 1,
        state: 'idle',
        turnId: '',
        lastTerminal: terminal(),
      )),
      isTrue,
    );
    expect(() => mirror.flushHostIdle(), returnsNormally);
    expect(mirror.peek(_key)?.value.isRunning, isFalse);
  });

  test('组合根晚绑定：未绑定期间的权威 idle 不会永久丢信号', () {
    mirror.onHostIdle = null;
    expect(
      mirror.apply(snap(
        revision: 1,
        state: 'idle',
        turnId: '',
        lastTerminal: terminal(),
      )),
      isTrue,
    );
    mirror.flushHostIdle();
    expect(signals, isEmpty);

    // 启动早期 / getIt reset 后重注册 mirror 才绑好回调。
    mirror.onHostIdle = signals.add;
    mirror.flushHostIdle();
    expect(signals, hasLength(1));
    expect(signals.single.terminalTurnIds, {'0b3a6207'});
  });

  test('终态 reason 逐帧累积并随信号带出，换代不清空', () {
    expect(
      mirror.apply(snap(
        revision: 1,
        state: 'running',
        turnId: '41c5a1d8',
        lastTerminal: terminal(turnId: '70c708d0', revision: 1),
      )),
      isTrue,
    );
    expect(
      mirror.apply(snap(
        revision: 2,
        state: 'idle',
        turnId: '',
        lastTerminal: <String, dynamic>{
          'turn_id': '41c5a1d8',
          'reason': 'deferred',
          'at_ms': 1795710327040,
          'revision': 2,
        },
      )),
      isTrue,
    );
    mirror.flushHostIdle();
    expect(signals.single.terminalReasons, {
      '70c708d0': 'end_turn',
      '41c5a1d8': 'deferred',
    });

    signals.clear();
    mirror.reconcileTo([], hubId: 'hub-b', sourcePeerId: 'phone');
    mirror.flushHostIdle();
    final reset = signals.firstWhere((s) => s.sessionKey == _key);
    expect(reset.terminalReasons['41c5a1d8'], 'deferred');
  });

  test('未收敛的早退只发精确认领，不发复位兜底', () {
    expect(
      mirror.apply(snap(
          revision: 1,
          state: 'idle',
          turnId: '',
          lastTerminal: terminal())),
      isTrue,
    );
    // 模拟页超时 finally：pending 里的普通 idle 仍可发（有终态凭据），
    // 但复位信号必须留到真正追平。
    mirror.reconcileTo([], hubId: 'hub-b', sourcePeerId: 'phone');
    mirror.flushHostIdle(allowResetFallback: false);
    expect(signals.where((s) => s.fromReset), isEmpty);

    signals.clear();
    mirror.flushHostIdle();
    expect(signals.where((s) => s.fromReset), hasLength(1));
  });

  test('flow 会话键里带冒号也能识别，不当成 DM 收口', () {
    expect(mirror.apply(snap(
      key: 'agent:agent1:flow:run:node',
      revision: 1,
      state: 'idle',
      turnId: '',
      lastTerminal: terminal(),
      flow: true,
    )), isTrue);
    mirror.flushHostIdle();
    expect(signals, isEmpty);
  });

  test('sessionKeys 暴露当前镜像登记过的会话', () {
    expect(mirror.sessionKeys, isEmpty);
    mirror.apply(snap(revision: 1, state: 'running'));
    expect(mirror.sessionKeys, contains(_key));
  });
}

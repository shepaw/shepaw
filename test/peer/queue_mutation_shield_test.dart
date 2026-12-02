import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/services/session_runtime_mirror.dart';

/// Pending Mutation Shield：主机 raw 状态与 UI 投影分离，旧快照不回弹、
/// ACK / 超时精准收敛，且不伪造 revision。
void main() {
  const key = 'agent:a:s1';

  Map<String, dynamic> item(
    String id, {
    int position = 1,
    String? content,
    String? userMessageId,
  }) =>
      <String, dynamic>{
        'request_id': id,
        'position': position,
        'preview': content ?? '预览$id',
        'content': content ?? '正文$id',
        if (userMessageId != null) 'user_message_id': userMessageId,
      };

  Map<String, dynamic> snap({
    String sessionKey = key,
    int revision = 1,
    String state = 'idle',
    String turnId = '',
    List<Map<String, dynamic>>? queue,
  }) =>
      <String, dynamic>{
        'session_key': sessionKey,
        'revision': revision,
        'state': state,
        'turn_id': turnId,
        'peer_id': 'phone',
        'queue': queue ?? <Map<String, dynamic>>[],
        'at': 1000 + revision,
        'hub_id': 'hub-a',
      };

  List<String> ids(SessionRuntimeMirror mirror, [String sessionKey = key]) =>
      mirror
          .stateFor(sessionKey)
          .queue
          .map((queued) => queued.requestId)
          .toList(growable: false);

  test('QueuedItem.fromJson 解析主机增量元数据，老快照用默认值', () {
    final rich = QueuedItem.fromJson(<String, dynamic>{
      'request_id': 'q1',
      'position': 3,
      'preview': '摘要',
      'content': '完整正文',
      'user_message_id': 'u-1',
      'reply_to_id': 'm-1',
      'reply_quote': '引用',
      'attachment_count': 2,
      'attachment_names': <String>['a.pdf', 'b.png'],
      'instruction_name': '写代码',
      'queued_at_ms': 1764590400000,
    });
    expect(rich.userMessageId, 'u-1');
    expect(rich.replyToId, 'm-1');
    expect(rich.replyQuote, '引用');
    expect(rich.attachmentCount, 2);
    expect(rich.attachmentNames, <String>['a.pdf', 'b.png']);
    expect(rich.instructionName, '写代码');
    expect(rich.queuedAtMs, 1764590400000);
    expect(rich.optimistic, isFalse);
    expect(rich.withContent('改后').content, '改后');
    expect(rich.withPosition(9).position, 9);

    final legacy = QueuedItem.fromJson(<String, dynamic>{
      'request_id': 'q2',
      'position': 1,
      'preview': '老',
    });
    expect(legacy.content, '老');
    expect(legacy.userMessageId, isNull);
    expect(legacy.attachmentCount, 0);
    expect(legacy.attachmentNames, isEmpty);
    expect(legacy.queuedAtMs, isNull);
  });

  test('护盾挡住在途旧快照，失败精准回滚；成功快照先落地再摘护盾', () {
    final mirror = SessionRuntimeMirror();
    addTearDown(mirror.dispose);
    mirror.apply(snap(
      revision: 4,
      queue: <Map<String, dynamic>>[item('q1'), item('q2')],
    ));
    final opId = mirror.registerQueueMutation(
      sessionKey: key,
      kind: QueueMutationKind.remove,
      targetIds: const <String>['q1'],
    );
    expect(ids(mirror), <String>['q2']);
    expect(mirror.stateFor(key).revision, 4);

    // 在途的上一轮 session.state(rev+1) 仍带着刚删掉的 q1；投影必须继续隐藏。
    mirror.apply(snap(
      revision: 5,
      queue: <Map<String, dynamic>>[item('q1'), item('q2')],
    ));
    expect(ids(mirror), <String>['q2']);
    expect(mirror.stateFor(key).revision, 5,
        reason: '投影不能伪造 revision，也不能把主机 revision 吞掉');

    mirror.settleQueueMutation(opId, success: false);
    expect(ids(mirror), <String>['q1', 'q2']);

    final successOp = mirror.registerQueueMutation(
      sessionKey: key,
      kind: QueueMutationKind.remove,
      targetIds: const <String>['q1'],
    );
    // ACK 快照仍带着刚删掉的 q1（老主机 / not_found 都可能出现）：快照
    // 自己不负责隐藏，只有「护盾还在时先应用快照」才不会把 q1 闪回。
    // 去掉护盾再应用快照会让第一次通知就带上 q1，这条断言会失败。
    final notifier = mirror.notifierFor(key);
    final observed = <List<String>>[];
    void onChange() => observed.add(
          notifier.value.queue
              .map((queued) => queued.requestId)
              .toList(growable: false),
        );
    notifier.addListener(onChange);
    addTearDown(() => notifier.removeListener(onChange));
    mirror.settleQueueMutation(
      successOp,
      success: true,
      snapshot: snap(
        revision: 6,
        queue: <Map<String, dynamic>>[item('q1'), item('q2')],
      ),
    );
    expect(observed, isNotEmpty);
    expect(observed.first, <String>['q2'], reason: '应用快照的那一刻护盾必须还挂着，不能先摘护盾');
    expect(ids(mirror), <String>['q1', 'q2'], reason: '权威快照仍报告 q1，摘掉护盾后以主机为准');
    expect(mirror.stateFor(key).revision, 6);

    // 主机随后真的把 q1 删掉：护盾已摘，权威快照直接收敛并保持隐藏。
    mirror.apply(snap(
      revision: 7,
      queue: <Map<String, dynamic>>[item('q2')],
    ));
    expect(ids(mirror), <String>['q2']);
  });

  test('乐观编辑与重排只改投影，失败回滚且 revision 不变', () {
    final mirror = SessionRuntimeMirror();
    addTearDown(mirror.dispose);
    final base = <Map<String, dynamic>>[
      item('q1'),
      item('q2'),
      item('q3'),
    ];
    mirror.apply(snap(revision: 3, queue: base));

    final editOp = mirror.registerQueueMutation(
      sessionKey: key,
      kind: QueueMutationKind.edit,
      targetIds: const <String>['q2'],
      payload: <String, dynamic>{'content': '最新正文'},
    );
    expect(mirror.stateFor(key).queue[1].content, '最新正文');
    expect(mirror.stateFor(key).queue[1].preview, '最新正文');
    expect(mirror.stateFor(key).revision, 3);
    mirror.settleQueueMutation(editOp, success: false);
    expect(mirror.stateFor(key).queue[1].content, '正文q2');

    final reorderOp = mirror.registerQueueMutation(
      sessionKey: key,
      kind: QueueMutationKind.reorder,
      targetIds: const <String>['q3'],
      payload: <String, dynamic>{'item_id': 'q3', 'target_index': 0},
    );
    expect(ids(mirror), <String>['q3', 'q1', 'q2']);
    expect(mirror.stateFor(key).queue.map((e) => e.position), <int>[1, 2, 3]);
    mirror.settleQueueMutation(
      reorderOp,
      success: true,
      snapshot: snap(
        revision: 4,
        queue: <Map<String, dynamic>>[
          item('q3'),
          item('q1'),
          item('q2'),
        ],
      ),
    );
    expect(ids(mirror), <String>['q3', 'q1', 'q2']);
    expect(mirror.stateFor(key).revision, 4);
  });

  test('乐观入队按 user_message_id 去重，且 revision 不被伪造', () {
    final mirror = SessionRuntimeMirror();
    addTearDown(mirror.dispose);
    mirror.addOptimisticQueuedItem(
      sessionKey: key,
      requestId: 'local-q',
      content: '用户刚写的消息',
      userMessageId: 'u-42',
    );
    expect(mirror.stateFor(key).queue.single.requestId, 'local-q');
    expect(mirror.stateFor(key).queue.single.optimistic, isTrue);
    expect(mirror.stateFor(key).revision, 0);

    mirror.apply(snap(
      revision: 1,
      queue: <Map<String, dynamic>>[
        item('host-q', userMessageId: 'u-42'),
      ],
    ));
    expect(ids(mirror), <String>['host-q'], reason: '权威条目到达后不重复显示');
    expect(mirror.stateFor(key).queue.single.optimistic, isFalse);
    expect(mirror.stateFor(key).revision, 1);
  });

  test('主机快照只有 request_id 时也按归一 id 与乐观入队去重', () {
    final mirror = SessionRuntimeMirror();
    addTearDown(mirror.dispose);
    mirror.addOptimisticQueuedItem(
      sessionKey: key,
      requestId: 'opt_peerhist_u-42',
      content: '用户刚写的消息',
      userMessageId: 'u-42',
    );
    expect(ids(mirror), <String>['opt_peerhist_u-42']);
    mirror.apply(snap(
      revision: 1,
      queue: <Map<String, dynamic>>[item('u-42')],
    ));
    expect(ids(mirror), <String>['u-42'],
        reason: '老主机只给 turn request_id，8s TTL 里不能显示两遍');
    expect(mirror.stateFor(key).queue.single.optimistic, isFalse);

    final shellMirror = SessionRuntimeMirror();
    addTearDown(shellMirror.dispose);
    shellMirror.addOptimisticQueuedItem(
      sessionKey: key,
      requestId: 'opt_peerhist_u-7',
      content: '带壳的消息',
      userMessageId: 'u-7',
    );
    shellMirror.apply(snap(
      revision: 1,
      queue: <Map<String, dynamic>>[item('peerhist_u-7')],
    ));
    expect(ids(shellMirror), <String>['peerhist_u-7'],
        reason: 'peerhist_ 壳归一后也要能认领');

    final wrappedMirror = SessionRuntimeMirror();
    addTearDown(wrappedMirror.dispose);
    wrappedMirror.addOptimisticQueuedItem(
      sessionKey: key,
      requestId: 'opt_u-9',
      content: '用户消息',
      userMessageId: 'u-9',
    );
    wrappedMirror.apply(snap(
      revision: 1,
      queue: <Map<String, dynamic>>[
        item('host-turn-9', userMessageId: 'peerhist_u-9'),
      ],
    ));
    expect(ids(wrappedMirror), <String>['host-turn-9'],
        reason: 'host 的 user_message_id 带壳时也要归一比较');
  });

  test('reconcileTo 清掉在途乐观入队，不留幽灵排队条并发出 host idle', () {
    final mirror = SessionRuntimeMirror();
    addTearDown(mirror.dispose);
    mirror.reconcileTo(<Map<String, dynamic>>[], hubId: 'hub-a');
    mirror.addOptimisticQueuedItem(
      sessionKey: key,
      requestId: 'opt_u-1',
      content: '冷启动刚发的消息',
      userMessageId: 'u-1',
    );
    expect(ids(mirror), <String>['opt_u-1']);
    final signals = <HostIdleSignal>[];
    mirror.onHostIdle = signals.add;

    // 全量快照里没有这个 key：raw 是 idle + 空队列，旧实现会 continue，
    // notifier 永远停在带乐观项的投影副本上，flushHostIdle 也不发信号。
    mirror.reconcileTo(<Map<String, dynamic>>[], hubId: 'hub-a');
    expect(ids(mirror), isEmpty, reason: '_clearQueueOps 之后必须从 raw 重新投影');
    expect(mirror.debugHasActiveQueueTimer, isFalse,
        reason: '在途护盾的 8s Timer 必须一并取消');
    mirror.flushHostIdle();
    expect(signals, hasLength(1));
    expect(signals.single.sessionKey, key);
    expect(signals.single.fromReset, isTrue);
  });

  testWidgets('dispose 取消在途护盾的 8 秒过期 Timer', (tester) async {
    final mirror = SessionRuntimeMirror();
    mirror.apply(snap(
      revision: 2,
      queue: <Map<String, dynamic>>[item('q1')],
    ));
    mirror.registerQueueMutation(
      sessionKey: key,
      kind: QueueMutationKind.remove,
      targetIds: const <String>['q1'],
    );
    expect(mirror.debugHasActiveQueueTimer, isTrue);
    mirror.dispose();
    expect(mirror.debugHasActiveQueueTimer, isFalse,
        reason: 'dispose 必须 cancel 护盾 Timer，否则退出时挂住');
    // testWidgets 的 FakeAsync 也会因为残留 Timer 让本用例失败。
    expect(tester.takeException(), isNull);
  });

  test('settleQueueMutation 带 sourcePeerId 时幂等快照也补 hostPeerId', () {
    final mirror = SessionRuntimeMirror();
    addTearDown(mirror.dispose);
    final ackSnapshot = snap(
      revision: 2,
      queue: <Map<String, dynamic>>[item('q1')],
    );
    mirror.apply(ackSnapshot);
    expect(mirror.stateFor(key).hostPeerId, isEmpty);
    final opId = mirror.registerQueueMutation(
      sessionKey: key,
      kind: QueueMutationKind.remove,
      targetIds: const <String>['q1'],
    );
    // 与 raw 同 revision：apply 幂等拒掉，但回执来自 peer-b 仍要记住。
    mirror.settleQueueMutation(
      opId,
      success: true,
      snapshot: ackSnapshot,
      sourcePeerId: 'peer-b',
    );
    expect(mirror.stateFor(key).hostPeerId, 'peer-b');
    expect(mirror.stateFor(key).revision, 2);
    expect(ids(mirror), <String>['q1']);
  });

  testWidgets('挂起操作 8 秒自动过期后重新投影', (tester) async {
    final mirror = SessionRuntimeMirror();
    addTearDown(mirror.dispose);
    mirror.apply(snap(
      revision: 2,
      queue: <Map<String, dynamic>>[item('q1'), item('q2')],
    ));
    // 显式给 8s：默认 TTL 已抬到 15s（6s 重连 + 6s ACK + 余量），
    // 这里继续验证「TTL 到期就失败回滚 + 从 raw 重投影」这条行为本身。
    mirror.registerQueueMutation(
      sessionKey: key,
      kind: QueueMutationKind.remove,
      targetIds: const <String>['q1'],
      ttl: const Duration(seconds: 8),
    );
    expect(ids(mirror), <String>['q2']);
    await tester.pump(const Duration(seconds: 8));
    expect(ids(mirror), <String>['q1', 'q2']);
    expect(mirror.stateFor(key).revision, 2);
  });

  testWidgets('默认护盾 TTL 盖住 6s 重连 + 6s ACK：过了 8 秒仍挡住旧快照',
      (tester) async {
    final mirror = SessionRuntimeMirror();
    addTearDown(mirror.dispose);
    mirror.apply(snap(
      revision: 2,
      queue: <Map<String, dynamic>>[item('q1'), item('q2')],
    ));
    mirror.registerQueueMutation(
      sessionKey: key,
      kind: QueueMutationKind.remove,
      targetIds: const <String>['q1'],
    );
    // 先精确卡在旧默认的 8s：默认若被改回 8s，Timer 在这一刻就会过期，
    // 下面两条断言立即失败（不是靠后面 9s / 15s 的宽松窗口蒙混过去）。
    await tester.pump(const Duration(seconds: 8));
    expect(mirror.debugHasActiveQueueTimer, isTrue,
        reason: '真实 ACK 最长 12s 才到，护盾不能先过期');
    expect(ids(mirror), <String>['q2'], reason: '8s 时删掉的 q1 不能闪回');
    await tester.pump(const Duration(seconds: 1));
    expect(mirror.debugHasActiveQueueTimer, isTrue,
        reason: '真实 ACK 最长 12s 才到，护盾不能先过期');
    expect(ids(mirror), <String>['q2']);

    // 15s 兜底照常过期并从最新 raw 重投影，行为不变。
    await tester.pump(const Duration(seconds: 6));
    expect(mirror.debugHasActiveQueueTimer, isFalse);
    expect(ids(mirror), <String>['q1', 'q2']);
    expect(mirror.stateFor(key).revision, 2);
  });

  test('dropQueuedRequests 与 restoreQueueSnapshots 保持批次回滚语义', () {
    final mirror = SessionRuntimeMirror();
    addTearDown(mirror.dispose);
    mirror.apply(snap(
      revision: 4,
      queue: <Map<String, dynamic>>[item('q1'), item('q2')],
    ));
    final first = mirror.dropQueuedRequests(const <String>['q1']);
    final second = mirror.dropQueuedRequests(const <String>['q2']);
    expect(ids(mirror), isEmpty);
    expect(mirror.stateFor(key).revision, 4);

    mirror.restoreQueueSnapshots(first, const <String>['q1']);
    expect(ids(mirror), <String>['q1'], reason: '第一次失败不能把后一次已删的 q2 复活');
    mirror.restoreQueueSnapshots(second, const <String>['q2']);
    expect(ids(mirror).toSet(), <String>{'q1', 'q2'});

    // 旧 saved 遇到更高 revision 快照时，清掉同 id 的 stale 护盾但不复活条目。
    final stale = mirror.dropQueuedRequests(const <String>['q1']);
    mirror.apply(snap(
      revision: 5,
      queue: <Map<String, dynamic>>[item('q2')],
    ));
    mirror.restoreQueueSnapshots(stale, const <String>['q1']);
    expect(ids(mirror), <String>['q2']);
    expect(mirror.stateFor(key).revision, 5);
  });

  test('notifierForChannel 命中原样 psess_ 键并用 remoteAgentId 消歧', () {
    final mirror = SessionRuntimeMirror();
    addTearDown(mirror.dispose);
    mirror.apply(snap(
      sessionKey: 'psess_s1',
      state: 'running',
      turnId: 'raw',
    ));
    mirror.apply(snap(
      sessionKey: 'agent:a:s1',
      state: 'running',
      turnId: 'a',
    ));
    mirror.apply(snap(
      sessionKey: 'agent:b:s1',
      state: 'running',
      turnId: 'b',
    ));
    expect(mirror.notifierForChannel('psess_s1')?.value.turnId, 'raw');
    expect(
      mirror.notifierForChannel('s1', remoteAgentId: 'b')?.value.turnId,
      'b',
    );
    expect(mirror.notifierForChannel('s1'), isNull,
        reason: '两个 Agent 撞后缀且没给 remoteAgentId 时仍不猜');
  });

  test('apply(sourcePeerId:) 写入 hostPeerId 且旧快照仍被拒绝', () {
    final mirror = SessionRuntimeMirror();
    addTearDown(mirror.dispose);
    expect(
      mirror.apply(
        snap(
          revision: 1,
          queue: <Map<String, dynamic>>[item('q1')],
        ),
        sourcePeerId: 'peer-7',
      ),
      isTrue,
    );
    expect(mirror.stateFor(key).hostPeerId, 'peer-7');

    final opId = mirror.registerQueueMutation(
      sessionKey: key,
      kind: QueueMutationKind.remove,
      targetIds: const <String>['q1'],
    );
    expect(mirror.stateFor(key).hostPeerId, 'peer-7',
        reason: '投影 copy 必须保留 hostPeerId');
    mirror.settleQueueMutation(opId, success: false);

    expect(
      mirror.apply(snap(
        revision: 2,
        queue: <Map<String, dynamic>>[item('q1')],
      )),
      isTrue,
    );
    expect(mirror.stateFor(key).hostPeerId, 'peer-7');
    expect(
      mirror.apply(snap(
        revision: 2,
        queue: <Map<String, dynamic>>[item('q1')],
      )),
      isFalse,
      reason: '同 revision 的旧帧仍按 reduceSessionState 拒绝',
    );
    expect(mirror.stateFor(key).hostPeerId, 'peer-7');
  });
}

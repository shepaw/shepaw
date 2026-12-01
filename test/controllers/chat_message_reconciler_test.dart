import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/controllers/chat_message_reconciler.dart';
import 'package:shepaw/models/message.dart';

Message _agent(
  String id, {
  required String agentId,
  String content = '',
  int ts = 1,
  Map<String, dynamic>? metadata,
}) {
  return Message(
    id: id,
    content: content,
    timestampMs: ts,
    from: MessageFrom(id: agentId, type: 'agent', name: agentId),
    to: MessageFrom(id: 'u', type: 'user', name: 'U'),
    type: MessageType.text,
    metadata: metadata,
  );
}

Message _user(String id, {String content = 'hi', int ts = 1}) {
  return Message(
    id: id,
    content: content,
    timestampMs: ts,
    from: MessageFrom(id: 'u', type: 'user', name: 'U'),
    type: MessageType.text,
  );
}

void main() {
  group('ChatMessageReconciler.findReusableDmStreamingHost', () {
    test('prefers partialMessageId match', () {
      final partial = _agent(
        'partial_1',
        agentId: 'agent',
        content: 'Hello',
        metadata: {'status': 'streaming'},
      );
      final other = _agent(
        'partial_2',
        agentId: 'agent',
        content: 'Other',
        ts: 2,
        metadata: {'status': 'streaming'},
      );
      final found = ChatMessageReconciler.findReusableDmStreamingHost(
        messages: [partial, other],
        agentId: 'agent',
        partialMessageId: 'partial_1',
      );
      expect(found?.id, 'partial_1');
    });

    test('falls back to latest status=streaming for agent', () {
      final older = _agent(
        'p1',
        agentId: 'agent',
        content: 'a',
        ts: 1,
        metadata: {'status': 'streaming'},
      );
      final newer = _agent(
        'p2',
        agentId: 'agent',
        content: 'ab',
        ts: 2,
        metadata: {'status': 'streaming'},
      );
      final done = _agent('done', agentId: 'agent', content: 'old', ts: 0);
      final found = ChatMessageReconciler.findReusableDmStreamingHost(
        messages: [done, older, newer],
        agentId: 'agent',
        partialMessageId: null,
      );
      expect(found?.id, 'p2');
    });

    test('returns null when no streaming host', () {
      final found = ChatMessageReconciler.findReusableDmStreamingHost(
        messages: [_agent('done', agentId: 'agent', content: 'done')],
        agentId: 'agent',
      );
      expect(found, isNull);
    });
  });

  group('ChatMessageReconciler.mergeDmStreamingPlaceholders', () {
    test('returns db list when no streaming temps', () {
      final db = [_user('u1'), _agent('a1', agentId: 'agent')];
      final merged = ChatMessageReconciler.mergeDmStreamingPlaceholders(
        current: db,
        dbMessages: db,
      );
      expect(merged, same(db));
    });

    test('keeps active empty streaming placeholder before first token arrives', () {
      final emptyTemp = _agent(
        'streaming_first',
        agentId: 'agent',
        content: '',
        ts: 20,
      );
      final db = [_user('u1', ts: 10)];
      final merged = ChatMessageReconciler.mergeDmStreamingPlaceholders(
        current: [...db, emptyTemp],
        dbMessages: db,
        activeStreamingId: 'streaming_first',
      );
      expect(merged.map((m) => m.id), ['u1', 'streaming_first']);
    });

    Message stepsOnlyTemp() => _agent(
          'streaming_steps',
          agentId: 'agent',
          content: '',
          ts: 20,
          metadata: {
            'progress_steps': [
              {
                'id': 'th-1',
                'type': 'thought',
                'title': 'Thinking',
                'status': 'running',
              },
            ],
          },
        );

    test('active progress_steps-only temp is kept via activeStreamingId', () {
      final temp = stepsOnlyTemp();
      final db = [_user('u1', ts: 10)];
      final merged = ChatMessageReconciler.mergeDmStreamingPlaceholders(
        current: [...db, temp],
        dbMessages: db,
        activeStreamingId: 'streaming_steps',
      );
      expect(merged.map((m) => m.id), ['u1', 'streaming_steps']);
    });

    test('drops stale progress_steps-only temp after the turn ends', () {
      // 终态事件丢失时不能留下一条永远清不掉的空「Thinking」气泡。
      final temp = stepsOnlyTemp();
      final db = [_user('u1', ts: 10)];
      final merged = ChatMessageReconciler.mergeDmStreamingPlaceholders(
        current: [...db, temp],
        dbMessages: db,
      );
      expect(merged.map((m) => m.id), ['u1']);
    });

    test('a live turn does not preserve an unrelated stale temp', () {
      final stale = _agent(
        'streaming_old',
        agentId: 'agent',
        content: '',
        ts: 5,
        metadata: {
          'progress_steps': [
            {'id': 'th-old', 'title': 'Thinking', 'status': 'running'},
          ],
        },
      );
      final active = _agent('streaming_active', agentId: 'agent', ts: 20);
      final db = [_user('u1', ts: 10)];
      final merged = ChatMessageReconciler.mergeDmStreamingPlaceholders(
        current: [...db, stale, active],
        dbMessages: db,
        activeStreamingId: 'streaming_active',
      );
      expect(merged.map((m) => m.id), ['u1', 'streaming_active']);
    });

    test('repointed messageId still protects the newest temp but not stale ones', () {
      Map<String, dynamic> stepsMeta(String title) => {
            'progress_steps': [
              {'id': title, 'title': 'Thinking', 'status': 'running'},
            ],
          };
      final stale = _agent('streaming_old',
          agentId: 'agent', content: '', ts: 5, metadata: stepsMeta('old'));
      final newest = _agent('streaming_new',
          agentId: 'agent', content: '', ts: 20, metadata: stepsMeta('new'));
      final db = [_user('u1', ts: 10)];
      final merged = ChatMessageReconciler.mergeDmStreamingPlaceholders(
        current: [...db, stale, newest],
        dbMessages: db,
        // repointAnchor 把 messageId 改指到落库的 peerhist_* 行。
        activeStreamingId: 'peerhist_final',
        liveTurnActive: true,
      );
      expect(merged.map((m) => m.id), ['u1', 'streaming_new']);
    });

    test('keeps visible streaming temp when DB has no agent row', () {
      final temp = _agent(
        'streaming_1',
        agentId: 'agent',
        content: 'partial',
        ts: 20,
      );
      final db = [_user('u1', ts: 10)];
      final merged = ChatMessageReconciler.mergeDmStreamingPlaceholders(
        current: [...db, temp],
        dbMessages: db,
      );
      expect(merged.map((m) => m.id), ['u1', 'streaming_1']);
    });

    test('fills empty DB shell with richer streaming content', () {
      final temp = _agent(
        'streaming_1',
        agentId: 'agent',
        content: 'Hello',
        ts: 30,
        metadata: {'progress_content': 'thinking'},
      );
      final shell = _agent(
        'db_shell',
        agentId: 'agent',
        content: '',
        ts: 25,
        metadata: {'status': 'streaming'},
      );
      final merged = ChatMessageReconciler.mergeDmStreamingPlaceholders(
        current: [_user('u1', ts: 10), temp],
        dbMessages: [_user('u1', ts: 10), shell],
      );
      final agent = merged.firstWhere((m) => m.id == 'db_shell');
      expect(agent.content, 'Hello');
      expect(agent.metadata?['progress_content'], 'thinking');
      expect(agent.metadata?['status'], 'streaming');
      expect(merged.any((m) => m.id == 'streaming_1'), isFalse);
    });

    test('folds live temp into flushed partial that already has text', () {
      final temp = _agent(
        'streaming_reattach_1',
        agentId: 'agent',
        content: 'Hello world',
        ts: 30,
      );
      final flushed = _agent(
        'partial_db',
        agentId: 'agent',
        content: 'Hello',
        ts: 25,
        metadata: {'status': 'streaming', 'is_partial': true},
      );
      final prior = _agent(
        'older_done',
        agentId: 'agent',
        content: 'previous turn',
        ts: 5,
      );
      final merged = ChatMessageReconciler.mergeDmStreamingPlaceholders(
        current: [_user('u1', ts: 10), prior, flushed, temp],
        dbMessages: [_user('u1', ts: 10), prior, flushed],
      );
      expect(merged.map((m) => m.id), ['older_done', 'u1', 'partial_db']);
      final host = merged.firstWhere((m) => m.id == 'partial_db');
      expect(host.content, 'Hello world');
      expect(host.metadata?['status'], 'streaming');
      expect(merged.any((m) => m.id.startsWith('streaming_')), isFalse);
    });

    test('surfaces a new user row without the streaming placeholder', () {
      final streaming = _agent(
        'streaming_1',
        agentId: 'agent',
        content: '还在写',
        ts: 20,
      );
      final flush = _agent(
        'partial_db',
        agentId: 'agent',
        content: 'flush',
        ts: 21,
        metadata: const {'status': 'streaming'},
      );
      final fresh = ChatMessageReconciler.rowsToSurfaceDuringLiveTurn(
        current: [_user('u1', ts: 10), streaming],
        dbMessages: [
          _user('u1', ts: 10),
          _user('queued-1', content: '接着说', ts: 30),
          flush,
          streaming,
        ],
      );
      expect(fresh.map((m) => m.id), ['queued-1']);
    });

    test(
        'does not duplicate optimistic temp_user_* when its persisted UUID row is in dbMessages',
        () {
      final tempUser = _user('temp_user_1000', content: '你好', ts: 1000);
      final streaming = _agent(
        'streaming_1000',
        agentId: 'agent',
        content: '',
        ts: 1001,
      );
      final fresh = ChatMessageReconciler.rowsToSurfaceDuringLiveTurn(
        current: [tempUser, streaming],
        dbMessages: [
          _user('uuid-persisted-1', content: '你好', ts: 1005),
        ],
      );
      expect(fresh, isEmpty);
    });

    test(
        'surfaces a second queued user message even when temp_user_* is present',
        () {
      final tempUser = _user('temp_user_1000', content: '第一条', ts: 1000);
      final streaming = _agent(
        'streaming_1000',
        agentId: 'agent',
        content: '回复中',
        ts: 1001,
      );
      final fresh = ChatMessageReconciler.rowsToSurfaceDuringLiveTurn(
        current: [tempUser, streaming],
        dbMessages: [
          _user('uuid-persisted-1', content: '第一条', ts: 1005),
          _user('queued-2', content: '第一条', ts: 1020),
          _user('queued-3', content: '第二条', ts: 1030),
        ],
      );
      expect(fresh.map((m) => m.id), ['queued-2', 'queued-3']);
    });

    test(
        'drops hub-live-* placeholder when live streaming_* exists for same agent',
        () {
      final temp = _agent(
        'streaming_1000',
        agentId: 'she',
        content: '正在回答',
        ts: 1001,
      );
      final hubLive = _agent(
        'hub-live-turn1',
        agentId: 'she',
        content: '',
        ts: 1002,
        metadata: const {'status': 'streaming'},
      );
      final merged = ChatMessageReconciler.mergeDmStreamingPlaceholders(
        current: [_user('u1', ts: 1000), temp],
        dbMessages: [_user('u1', ts: 1000), hubLive],
      );
      expect(merged.map((m) => m.id), ['u1', 'streaming_1000']);
    });

    test('keeps a new streaming turn beside an older completed reply', () {
      final temp = _agent(
        'streaming_reattach_2',
        agentId: 'agent',
        content: '还在写第二轮',
        ts: 40,
      );
      final previous = _agent(
        'done_1',
        agentId: 'agent',
        content: '第一轮已经答完',
        ts: 20,
      );
      final merged = ChatMessageReconciler.mergeDmStreamingPlaceholders(
        current: [_user('u1', ts: 10), previous, _user('u2', content: '再问', ts: 30), temp],
        dbMessages: [_user('u1', ts: 10), previous, _user('u2', content: '再问', ts: 30)],
      );
      expect(merged.map((m) => m.id), ['u1', 'done_1', 'u2', 'streaming_reattach_2']);
    });

    test('ignores empty streaming temps', () {
      final temp = _agent('streaming_1', agentId: 'agent', content: '');
      final db = [_user('u1'), _agent('a1', agentId: 'agent', content: 'done')];
      final merged = ChatMessageReconciler.mergeDmStreamingPlaceholders(
        current: [...db, temp],
        dbMessages: db,
      );
      expect(merged.map((m) => m.id), ['u1', 'a1']);
    });
  });

  group('ChatMessageReconciler.reconcileGroupMessages', () {
    test('replaces with db when no temps', () {
      final db = [_user('u1'), _agent('a1', agentId: 'a')];
      final result = ChatMessageReconciler.reconcileGroupMessages(
        current: [_user('old')],
        dbMessages: db,
      );
      expect(result.messages.map((m) => m.id), ['u1', 'a1']);
      expect(result.pendingKeyMigrations, isEmpty);
    });

    test('pass1 matches exact content and reports migration', () {
      final temp = _agent(
        'group_streaming_a_1',
        agentId: 'a',
        content: 'Answer',
        ts: 20,
      );
      final dbMsg = _agent('db1', agentId: 'a', content: 'Answer', ts: 21);
      final result = ChatMessageReconciler.reconcileGroupMessages(
        current: [_user('temp_user_1', ts: 10), temp],
        dbMessages: [_user('u_db', content: 'hi', ts: 10), dbMsg],
      );
      expect(result.pendingKeyMigrations['group_streaming_a_1'], 'db1');
      expect(result.messages.any((m) => m.id == 'db1'), isTrue);
      expect(result.messages.any((m) => m.id == 'group_streaming_a_1'), isFalse);
    });

    test('pass2 matches unique sender when content differs', () {
      final temp = _agent(
        'group_streaming_a_1',
        agentId: 'a',
        content: 'Alpha: Answer',
        ts: 20,
      );
      final dbMsg = _agent('db1', agentId: 'a', content: 'Answer', ts: 21);
      final result = ChatMessageReconciler.reconcileGroupMessages(
        current: [temp],
        dbMessages: [dbMsg],
      );
      expect(result.pendingKeyMigrations['group_streaming_a_1'], 'db1');
      expect(result.messages.single.id, 'db1');
    });

    test('keeps unmatched group_streaming with content when DB save missing', () {
      final temp = _agent(
        'group_streaming_a_1',
        agentId: 'a',
        content: 'only copy',
        ts: 20,
      );
      final result = ChatMessageReconciler.reconcileGroupMessages(
        current: [_user('temp_user_1', ts: 10), temp],
        dbMessages: [_user('u_db', content: 'hi', ts: 10)],
      );
      expect(result.messages.any((m) => m.id == 'group_streaming_a_1'), isTrue);
      expect(result.messages.any((m) => m.id == 'temp_user_1'), isFalse);
    });

    test('drops empty unmatched temps when not live', () {
      final temp = _agent(
        'group_streaming_a_1',
        agentId: 'a',
        content: '',
        ts: 20,
      );
      final result = ChatMessageReconciler.reconcileGroupMessages(
        current: [temp],
        dbMessages: [_user('u_db', ts: 10)],
        liveStreamingIds: const {},
      );
      expect(result.messages.any((m) => m.id.startsWith('group_streaming_')), isFalse);
    });

    test('keeps empty live group_streaming even when sender has history', () {
      final temp = _agent(
        'group_streaming_a_1',
        agentId: 'a',
        content: '',
        ts: 100,
      );
      final historical = _agent('db_old', agentId: 'a', content: '旧回复', ts: 10);
      final result = ChatMessageReconciler.reconcileGroupMessages(
        current: [temp],
        dbMessages: [historical, _user('u_db', ts: 5)],
        liveStreamingIds: {'group_streaming_a_1'},
      );
      expect(result.pendingKeyMigrations, isEmpty);
      expect(result.messages.any((m) => m.id == 'group_streaming_a_1'), isTrue);
      expect(result.messages.any((m) => m.id == 'db_old'), isTrue);
    });

    test('pass2 does not fold a live temp onto an older historical bubble', () {
      final temp = _agent(
        'group_streaming_a_1',
        agentId: 'a',
        content: '正在摸底…',
        ts: 100,
      );
      final historical = _agent('db_old', agentId: 'a', content: '旧回复', ts: 10);
      final result = ChatMessageReconciler.reconcileGroupMessages(
        current: [temp],
        dbMessages: [historical],
        liveStreamingIds: {'group_streaming_a_1'},
      );
      expect(result.pendingKeyMigrations, isEmpty);
      expect(result.messages.any((m) => m.id == 'group_streaming_a_1'), isTrue);
      expect(result.messages.any((m) => m.id == 'db_old'), isTrue);
    });

    test('appends unmatched db rows', () {
      final temp = _agent(
        'group_streaming_a_1',
        agentId: 'a',
        content: 'x',
        ts: 20,
      );
      final dbMatched = _agent('db1', agentId: 'a', content: 'x', ts: 21);
      final dbExtra = _agent('db2', agentId: 'b', content: 'other', ts: 22);
      final result = ChatMessageReconciler.reconcileGroupMessages(
        current: [temp],
        dbMessages: [dbMatched, dbExtra],
      );
      expect(result.messages.map((m) => m.id).toList(), ['db1', 'db2']);
    });

    test('keeps unresolved group_peer_approval host beside same-agent db row',
        () {
      final approvalHost = _agent(
        'group_peer_approval_cid1',
        agentId: 'peer-a',
        content: 'Allow shell?',
        ts: 20,
        metadata: {
          'action_confirmation': {
            'confirmation_id': 'cid1',
            'confirmation_context': 'peer',
            'prompt': 'Allow shell?',
            'actions': [
              {'id': 'allow', 'label': 'Allow'},
            ],
          },
        },
      );
      final dbReply = _agent(
        'db_peer_reply',
        agentId: 'peer-a',
        content: 'working…',
        ts: 21,
      );
      final result = ChatMessageReconciler.reconcileGroupMessages(
        current: [approvalHost],
        dbMessages: [dbReply],
      );
      // Pass-2 adopts the host onto the DB row but must keep the card.
      final adopted = result.messages.firstWhere((m) => m.id == 'db_peer_reply');
      expect(
        adopted.metadata?['action_confirmation']?['confirmation_id'],
        'cid1',
      );
      expect(result.pendingKeyMigrations['group_peer_approval_cid1'], 'db_peer_reply');
    });

    test('drops resolved group_peer_approval host when same-agent db exists',
        () {
      final approvalHost = _agent(
        'group_peer_approval_cid2',
        agentId: 'peer-a',
        content: 'Allow shell?',
        ts: 20,
        metadata: {
          'action_confirmation': {
            'confirmation_id': 'cid2',
            'selected_action_id': 'allow',
          },
        },
      );
      final dbReply = _agent(
        'db_peer_reply',
        agentId: 'peer-a',
        content: 'done',
        ts: 21,
        metadata: {
          'action_confirmation': {
            'confirmation_id': 'cid2',
            'selected_action_id': 'allow',
          },
        },
      );
      final result = ChatMessageReconciler.reconcileGroupMessages(
        current: [approvalHost],
        dbMessages: [dbReply],
      );
      expect(
        result.messages.any((m) => m.id == 'group_peer_approval_cid2'),
        isFalse,
      );
      expect(
        result.messages
            .firstWhere((m) => m.id == 'db_peer_reply')
            .metadata?['action_confirmation']?['selected_action_id'],
        'allow',
      );
    });
  });

  group('ChatMessageReconciler.dbHasTurnReply', () {
    test('本回合 flush 行（时间戳在回合开始后）→ true', () {
      final db = [
        _agent(
          'old_partial',
          agentId: 'a1',
          content: 'old',
          ts: 5,
          metadata: {'status': 'streaming'},
        ),
        _agent(
          'msg_p1',
          agentId: 'a1',
          content: 'Hello',
          ts: 20,
          metadata: {'status': 'streaming'},
        ),
      ];
      expect(
        ChatMessageReconciler.dbHasTurnReply(
          dbMessages: db,
          turnBeganAtMs: 10,
        ),
        isTrue,
      );
    });

    test('只有回合开始前的旧 flush 行 → false', () {
      final db = [
        _agent(
          'old_partial',
          agentId: 'a1',
          content: 'old',
          ts: 5,
          metadata: {'status': 'streaming'},
        ),
      ];
      expect(
        ChatMessageReconciler.dbHasTurnReply(
          dbMessages: db,
          turnBeganAtMs: 10,
        ),
        isFalse,
      );
    });

    test('终态行（无 status: streaming）不算回复 → false', () {
      final db = [_agent('db_reply', agentId: 'a1', content: 'done', ts: 20)];
      expect(
        ChatMessageReconciler.dbHasTurnReply(
          dbMessages: db,
          turnBeganAtMs: 10,
        ),
        isFalse,
      );
    });

    test('用户消息不算回复 → false', () {
      final db = [_user('user_1', ts: 20)];
      expect(
        ChatMessageReconciler.dbHasTurnReply(
          dbMessages: db,
          turnBeganAtMs: 10,
        ),
        isFalse,
      );
    });

    test('回合开始时间为 null（无流式会话）→ false', () {
      final db = [
        _agent(
          'msg_p1',
          agentId: 'a1',
          content: 'Hello',
          ts: 20,
          metadata: {'status': 'streaming'},
        ),
      ];
      expect(
        ChatMessageReconciler.dbHasTurnReply(
          dbMessages: db,
          turnBeganAtMs: null,
        ),
        isFalse,
      );
    });
  });

  group('rowsToSurfaceDuringLiveTurn', () {
    test('活回合期间后台同步下来的历史 Agent 回复正常浮出，仅拦截本轮新 Agent 回复', () {
      final current = [
        _user('u_now', content: '新问题', ts: 100),
        _agent('streaming_now', agentId: 'she', content: '', ts: 100),
      ];
      final db = [
        _user('peerhist_u_old', content: '历史问题', ts: 10),
        _agent('peerhist_a_old', agentId: 'she', content: '历史回复', ts: 20),
        _user('u_now', content: '新问题', ts: 100),
        _agent('a_now', agentId: 'she', content: '本轮已完成回复', ts: 110),
      ];
      final surfaced = ChatMessageReconciler.rowsToSurfaceDuringLiveTurn(
        current: current,
        dbMessages: db,
        turnBeganAtMs: 100,
      );
      expect(
        surfaced.map((m) => m.id).toList(),
        ['peerhist_u_old', 'peerhist_a_old'],
      );
    });

    test('内存中已有裸 ID 的历史消息时，不因 peerhist_ 前缀重复浮出', () {
      final current = [
        _user('u_old', content: '历史问题', ts: 10),
        _agent('a_old', agentId: 'she', content: '历史回复', ts: 20),
        _user('u_now', content: '新问题', ts: 100),
        _agent('streaming_now', agentId: 'she', content: '', ts: 100),
      ];
      final db = [
        _user('peerhist_u_old', content: '历史问题', ts: 10),
        _agent('peerhist_a_old', agentId: 'she', content: '历史回复', ts: 20),
      ];
      final surfaced = ChatMessageReconciler.rowsToSurfaceDuringLiveTurn(
        current: current,
        dbMessages: db,
        turnBeganAtMs: 100,
      );
      expect(surfaced, isEmpty);
    });

    test('群回合收尾对账时保留子 Agent 流式思考/工具进度条与 hub_interaction 元数据', () {
      final temp = _agent(
        'group_streaming_claude_1',
        agentId: 'claude',
        content: '已完成重构。',
        ts: 100,
        metadata: {
          'collapsible': true,
          'collapsible_title': 'Read src/auth.rs',
          'progress_content': 'Thinking\n先查看登录模块\n\nRead src/auth.rs',
          'auto_collapse': true,
          'hub_interaction': {
            'host_peer_id': 'host-1',
            'interaction_id': 'ix-1',
            'interaction_type': 'action_confirmation',
          },
        },
      );
      final dbMsg = _agent(
        'db_claude_1',
        agentId: 'claude',
        content: '已完成重构。',
        ts: 102,
      );
      final result = ChatMessageReconciler.reconcileGroupMessages(
        current: [temp],
        dbMessages: [dbMsg],
      );
      final merged = result.messages.single;
      expect(merged.id, 'db_claude_1');
      expect(
        merged.metadata?['progress_content'],
        'Thinking\n先查看登录模块\n\nRead src/auth.rs',
      );
      expect(merged.metadata?['collapsible_title'], 'Read src/auth.rs');
      expect(merged.metadata?['collapsible'], isFalse);
      expect(merged.metadata?['auto_collapse'], isTrue);
      expect(
        (merged.metadata?['hub_interaction'] as Map?)?['interaction_id'],
        'ix-1',
      );
    });
  });

  group('shouldAdoptHubLivePlaceholder', () {
    test('内存里有活回合时采用占位', () {
      expect(
        ChatMessageReconciler.shouldAdoptHubLivePlaceholder(
          mirrorLive: true,
          metadata: const {'status': 'streaming'},
        ),
        isTrue,
      );
    });

    test('内存里没有活回合，但 DB 行还在 streaming 时也采用（抽屉进页）', () {
      expect(
        ChatMessageReconciler.shouldAdoptHubLivePlaceholder(
          mirrorLive: false,
          metadata: const {'status': 'streaming'},
        ),
        isTrue,
      );
    });

    test('已收尾的旧占位不再挂成正在输入', () {
      expect(
        ChatMessageReconciler.shouldAdoptHubLivePlaceholder(
          mirrorLive: true,
          metadata: const {'finalized': true},
        ),
        isFalse,
      );
      expect(
        ChatMessageReconciler.shouldAdoptHubLivePlaceholder(
          mirrorLive: false,
          metadata: const {'finalized': true, 'status': 'streaming'},
        ),
        isFalse,
      );
      expect(
        ChatMessageReconciler.shouldAdoptHubLivePlaceholder(
          mirrorLive: false,
          metadata: null,
        ),
        isFalse,
      );
    });
  });
}

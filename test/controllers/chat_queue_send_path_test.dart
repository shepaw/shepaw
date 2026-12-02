import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/controllers/chat_attachment_coordinator.dart';
import 'package:shepaw/controllers/chat_controller.dart';
import 'package:shepaw/controllers/chat_send_planner.dart';
import 'package:shepaw/controllers/dm_send_turn_planner.dart';
import 'package:shepaw/models/attachment_data.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/models/pending_attachment.dart';
import 'package:shepaw/models/remote_agent.dart';
import 'package:shepaw/services/attachment_service.dart';
import 'package:shepaw/peer/pouch_turn_relay.dart';
import 'package:shepaw/peer/services/hub_event_client.dart'
    show pendingHostUserContentMetaKey;
import 'package:shepaw/peer/services/peer_agent_client_service.dart';
import 'package:shepaw/peer/services/session_runtime_mirror.dart';
import 'package:shepaw/service_locator.dart' show getIt;
import 'package:shepaw/services/local_database_service.dart';
import 'package:shepaw/services/task/acp_task_contract.dart';
import 'package:shepaw/services/task/task_models.dart';
import 'package:shepaw/storage/pouch_session.dart';

import '../storage/test_harness.dart';

/// 附件服务替身：不碰真实 pouch 读写，只在 SQLite 里留可验证的临时行。
class _StubAttachmentService extends AttachmentService {
  _StubAttachmentService() : super(LocalDatabaseService());

  final savedMessages = <Message>[];
  bool failBuild = false;
  bool oversize = false;
  var sequence = 0;

  /// 在 saveAttachment 的 await 窗口里触发副作用（例如切频道），用来覆盖
  /// persistPending 期间的状态竞态。
  void Function()? onSave;

  @override
  Future<Message?> saveAttachment({
    required File file,
    String? storeUri,
    String? displayName,
    required String channelId,
    required String userId,
    required String userName,
    required String agentId,
    String? channelType,
    String? parentGroupId,
  }) async {
    final name = displayName ?? 'foo.png';
    final id = 'att_${++sequence}';
    final uri = storeUri ?? 'pouch://files/$name';
    // 与真实 AttachmentService.saveAttachment 同形状的描述：一旦控制器又把
    // 附件气泡正文当回合正文，文件名 / 📷 / pouch:// 会立刻暴露回归。
    final description = '📷 Image: $name (1.2 MB)\n[$name]($uri)';
    final metadata = <String, dynamic>{
      'pouch_uri': uri,
      'name': name,
      'type': 'image',
      'size': 5,
    };
    final message = Message(
      id: id,
      channelId: channelId,
      content: description,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
      from: MessageFrom(id: userId, type: 'user', name: userName),
      type: MessageType.image,
      metadata: metadata,
    );
    // 测试 harness 的 SQLite 在 setUpAll 之后跨用例共享，而每个用例新建的
    // stub 都从 att_1 开始编号。先清掉上一个用例留下的同 id 行，否则第二个
    // 用例插入时就会 UNIQUE constraint failed —— 这是替身的编号问题，不是
    // 产品行为（真实 AttachmentService 用 uuid 生成 id）。
    await LocalDatabaseService().deleteMessage(id);
    await LocalDatabaseService().createMessage(
      id: id,
      channelId: channelId,
      senderId: userId,
      senderType: 'user',
      senderName: userName,
      content: message.content,
      messageType: 'image',
      metadata: metadata,
    );
    onSave?.call();
    savedMessages.add(message);
    return message;
  }

  @override
  Future<AttachmentData?> buildAttachmentData(Message message) async {
    if (failBuild) return null;
    return AttachmentData(
      fileName: message.metadata?['name'] as String? ?? 'foo.png',
      mimeType: 'image/png',
      sizeBytes: oversize ? AttachmentData.maxSizeBytes + 1 : 5,
      bytes: Uint8List(0),
      semanticType: 'image',
      extraMetadata: <String, dynamic>{
        'pouch_uri': message.metadata?['pouch_uri'],
      },
    );
  }
}

PendingAttachment stubPendingAttachment() => PendingAttachment(
      id: 'pending-1',
      file: File('/tmp/queue-review-attachment.png'),
      fileName: 'foo.png',
      fileSize: 5,
      type: PendingAttachmentType.image,
    );

/// 排队期零气泡 / 竞态撤回 / 群聊 A1 保护 / 队列控制面路由。
///
/// 控制器用例不跑 init()：群回合走 [ChatController.debugGroupSendOverride]，
/// 不碰真实网络与本地库；其余是纯逻辑 planner 断言。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(StorageTestHarness.init);

  Message bubble(String id, {String content = 'hello'}) => Message(
        id: id,
        content: content,
        timestampMs: 1,
        from: MessageFrom(id: 'u', type: 'user', name: 'U'),
        type: MessageType.text,
      );

  ChatController controller({
    String channelId = 'group_q1',
    String agentId = 'admin',
  }) {
    final c = ChatController(
      agentId: agentId,
      initialAgentName: 'Admin',
      initialChannelId: channelId,
      getUserId: () => 'u',
      getUserName: () => 'U',
    );
    c.currentChannelId = channelId;
    return c;
  }

  RemoteAgent agent() => RemoteAgent(
        id: 'a1',
        name: 'A1',
        avatar: '🤖',
        token: 't',
        endpoint: '',
        protocol: ProtocolType.peer,
        connectionType: ConnectionType.http,
        status: AgentStatus.online,
        metadata: const <String, dynamic>{},
        createdAt: 1,
        updatedAt: 1,
      );

  group('ChatSendPlanner.deferTurnUi / 主机队列', () {
    test('queue.isNotEmpty 单独就能触发延迟 UI（排队期零气泡）', () {
      expect(
        ChatSendPlanner.deferTurnUi(
          hostRunning: false,
          localProcessing: false,
          localStreaming: false,
          hasInflightTurn: false,
          hostQueueNonEmpty: true,
        ),
        isTrue,
      );
      expect(
        ChatSendPlanner.deferTurnUi(
          hostRunning: false,
          localProcessing: false,
          localStreaming: false,
          hasInflightTurn: false,
        ),
        isFalse,
      );
    });
  });

  group('DmSendTurnPlanner.withdrawQueuedOnHostAck', () {
    test('空占位 + 用户气泡 + 附件气泡一起原子撤回，返回要删的 DB 行', () {
      final messages = <Message>[
        bubble('user-1'),
        bubble('att-1', content: '[File]'),
        bubble('streaming-1', content: ''),
      ];
      final map = <String, Message>{for (final m in messages) m.id: m};

      final withdrawn = DmSendTurnPlanner.withdrawQueuedOnHostAck(
        messages: messages,
        messageIdMap: map,
        userMessageId: 'user-1',
        streamingId: 'streaming-1',
        attachmentMessageIds: const <String>['att-1'],
      );

      expect(withdrawn, <String>['user-1', 'att-1']);
      expect(messages, isEmpty);
      expect(map, isEmpty);
    });

    test('占位已写出正文时不撤任何东西（迟到的 queued 不能截断输出）', () {
      final messages = <Message>[
        bubble('user-1'),
        bubble('streaming-1', content: '正在回答'),
      ];
      final map = <String, Message>{for (final m in messages) m.id: m};

      final withdrawn = DmSendTurnPlanner.withdrawQueuedOnHostAck(
        messages: messages,
        messageIdMap: map,
        userMessageId: 'user-1',
        streamingId: 'streaming-1',
      );

      expect(withdrawn, isNull);
      expect(messages.map((m) => m.id), <String>['user-1', 'streaming-1']);
      expect(map.keys, containsAll(<String>['user-1', 'streaming-1']));
    });
  });

  group('群聊排队不推进 groupTurnGate（A1）', () {
    late ChatController c;
    late int previousEpoch;
    late ACPCancellationToken previousToken;

    setUp(() {
      c = controller();
      c.groupAgents = <RemoteAgent>[agent()];
      previousEpoch = c.groupTurnGate.beginTurn();
      previousToken = ACPCancellationToken();
      c.acpCancellationToken = previousToken;
      c.isProcessing = true;
    });

    tearDown(() {
      c.debugGroupSendOverride = null;
      c.dispose();
    });

    test('deferredTurn 且没有首帧：零气泡、gate / 共用状态全归上一轮', () async {
      c.debugGroupSendOverride = (onHostQueued, onAgentStart) async {};

      await c.processGroupMessage('排队消息', deferredTurn: true);

      expect(c.messages, isEmpty);
      expect(c.groupTurnGate.isCurrent(previousEpoch), isTrue);
      expect(c.isProcessing, isTrue);
      expect(identical(c.acpCancellationToken, previousToken), isTrue);
    });

    test('首帧才激活：推进 gate、插入本轮用户气泡', () async {
      c.debugGroupSendOverride = (onHostQueued, onAgentStart) async {
        onAgentStart('a1', 'A1');
      };

      await c.processGroupMessage('排队消息', deferredTurn: true);

      expect(c.groupTurnGate.isCurrent(previousEpoch), isFalse);
      expect(
        c.messages.any((m) => m.from.type == 'user' && m.content == '排队消息'),
        isTrue,
      );
    });

    test('误判空闲被主机排进队列：撤回用户气泡并交还上一轮状态', () async {
      c.debugGroupSendOverride = (onHostQueued, onAgentStart) async {
        onHostQueued();
      };

      await c.processGroupMessage('竞态消息', deferredTurn: false);

      expect(c.messages, isEmpty);
      expect(c.groupTurnGate.isCurrent(previousEpoch), isTrue);
      expect(c.isProcessing, isTrue);
      expect(identical(c.acpCancellationToken, previousToken), isTrue);
    });

    test('误判空闲收到 queued 时一并撤回附件气泡', () async {
      final attachment = bubble('att-1', content: 'file.pdf');
      c.messages.add(attachment);
      c.messageIdMap[attachment.id] = attachment;
      c.debugGroupSendOverride = (onHostQueued, onAgentStart) async {
        onHostQueued();
      };

      await c.processGroupMessage(
        '竞态消息',
        deferredTurn: false,
        attachmentMessages: <Message>[attachment],
      );

      expect(c.messages.where((m) => m.id == 'att-1'), isEmpty);
      expect(c.messages.where((m) => m.content == '竞态消息'), isEmpty);
    });
  });

  group('_queueHostPeerId 四级路由', () {
    late ChatController c;
    var registeredMirror = false;

    setUp(() {
      if (!getIt.isRegistered<SessionRuntimeMirror>()) {
        getIt.registerSingleton<SessionRuntimeMirror>(SessionRuntimeMirror());
        registeredMirror = true;
      } else {
        registeredMirror = false;
      }
      c = controller(channelId: 'psess_route');
    });

    tearDown(() {
      c.dispose();
      if (registeredMirror) {
        getIt.unregister<SessionRuntimeMirror>();
      }
    });

    test('第 1 级：session.state 记录的来源 peer 优先', () async {
      final mirror = getIt<SessionRuntimeMirror>();
      mirror.apply(
        <String, dynamic>{
          'session_key': c.sessionRuntimeKey,
          'revision': 1,
          'state': 'idle',
          'turn_id': '',
          'peer_id': 'phone',
          'queue': <Map<String, dynamic>>[],
          'at': 1001,
          'hub_id': 'hub-a',
        },
        sourcePeerId: 'peer-from-state',
      );

      expect(
        await c.debugQueueHostPeerId('psess_route'),
        'peer-from-state',
      );
    });

    test('第 3 级：没有 state / 在途连接时退回 Agent 配对主机', () async {
      c.debugAgentSourcePeerId = 'peer-from-agent';
      expect(
        await c.debugQueueHostPeerId('psess_route'),
        'peer-from-agent',
      );
    });

    test('冷启动空占位不挡住后来到达的 agent: 键权威快照', () {
      c.dispose();
      c = controller(channelId: 'dm_agent_user_a', agentId: 'a1');
      // 第一次读取会在裸 channel_id 上建一个空 notifier；agent_chat 的主机
      // key 却是 `agent:<id>:<session>`，不能被这个占位永久遮住。
      expect(c.sessionState?.value.queue, isEmpty);

      getIt<SessionRuntimeMirror>().apply(
        <String, dynamic>{
          'session_key': 'agent:a1:dm_agent_user_a',
          'revision': 1,
          'state': 'running',
          'turn_id': 't1',
          'queue': <Map<String, dynamic>>[
            <String, dynamic>{
              'request_id': 'q1',
              'position': 1,
              'preview': '待发',
              'content': '待发全文',
            },
          ],
          'at': 1002,
          'hub_id': 'hub-a',
        },
        sourcePeerId: 'peer-from-state',
      );

      expect(c.sessionState?.value.sessionKey, 'agent:a1:dm_agent_user_a');
      expect(c.sessionState?.value.queue.length, 1);
    });

    test('Peer ACP 的 psess_ 频道用 agent: 键', () {
      c.dispose();
      c = controller(channelId: 'psess_remote', agentId: 'codex');
      c.debugAgentSourcePeerId = 'peer-1';
      expect(c.sessionRuntimeKey, 'agent:codex:remote');
    });

    test('惜宝 DM 即使是 peer 也用原始 channel id', () {
      c.dispose();
      c = controller(channelId: 'psess_she', agentId: 'she-builtin-agent-001');
      c.debugAgentSourcePeerId = 'peer-1';
      expect(c.sessionRuntimeKey, 'psess_she');
    });

    test('仅含乐观条的 revision 0 占位不挡住权威快照', () {
      c.dispose();
      c = controller(channelId: 'psess_remote', agentId: 'codex');
      c.debugAgentSourcePeerId = 'peer-1';
      final mirror = getIt<SessionRuntimeMirror>();
      mirror.addOptimisticQueuedItem(
        sessionKey: 'psess_remote',
        requestId: 'opt_u1',
        content: '排队中',
        userMessageId: 'u1',
      );
      mirror.apply(
        <String, dynamic>{
          'session_key': 'agent:codex:remote',
          'revision': 2,
          'state': 'running',
          'turn_id': 't1',
          'queue': <Map<String, dynamic>>[
            <String, dynamic>{
              'request_id': 'q1',
              'position': 1,
              'preview': '待发',
              'content': '待发全文',
            },
          ],
          'at': 1003,
          'hub_id': 'hub-a',
        },
        sourcePeerId: 'peer-1',
      );

      expect(c.sessionState?.value.sessionKey, 'agent:codex:remote');
      expect(c.sessionState?.value.revision, 2);
      expect(c.sessionState?.value.queue.single.requestId, 'q1');
    });
  });

  // -------------------------------------------------------------------------
  // 控制器级集成：排队期零气泡、队列满拒收、群聊 gate、done 独占、ACK 收敛。
  // 全部走 debug* seam，不起真实网络 / 主机连接。
  // -------------------------------------------------------------------------
  group('控制器发送路径集成', () {
    late ChatController c;
    late SessionRuntimeMirror mirror;
    var registeredMirror = false;

    Future<void> seedAgent(String id) =>
        LocalDatabaseService().createRemoteAgent(RemoteAgent(
          id: id,
          name: 'A1',
          avatar: '',
          token: 't',
          endpoint: 'ws://fake',
          protocol: ProtocolType.peer,
          connectionType: ConnectionType.http,
          status: AgentStatus.online,
          metadata: <String, dynamic>{
            'source_peer_id': 'peer-x',
            'remote_agent_id': id,
          },
          createdAt: 1,
          updatedAt: 1,
        ));

    ChatController makeController(String channelId, String agentId) {
      final controller = ChatController(
        agentId: agentId,
        initialAgentName: 'A1',
        initialChannelId: channelId,
        getUserId: () => 'u',
        getUserName: () => 'U',
      );
      controller.currentChannelId = channelId;
      controller.debugSkipReloadsForTest = true;
      return controller;
    }

    Map<String, dynamic> snapshot(
      String key, {
      required int revision,
      String state = 'idle',
      List<Map<String, dynamic>> queue = const <Map<String, dynamic>>[],
      String turnId = '',
    }) =>
        <String, dynamic>{
          'session_key': key,
          'revision': revision,
          'state': state,
          'turn_id': turnId,
          'peer_id': 'phone',
          'queue': queue,
          'at': 1000 + revision,
          'hub_id': 'hub-test',
        };

    /// 撤回附件气泡时 SQLite 删除是 best-effort 异步，等它落地再断言。
    Future<List<Map<String, dynamic>>> waitForRowGone(
      String cid,
      String id,
    ) async {
      late List<Map<String, dynamic>> rows;
      for (var i = 0; i < 20; i++) {
        rows = await LocalDatabaseService().getChannelMessages(cid);
        if (rows.every((r) => r['id'] != id)) return rows;
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      return rows;
    }

    setUp(() {
      registeredMirror = !getIt.isRegistered<SessionRuntimeMirror>();
      if (registeredMirror) {
        mirror = SessionRuntimeMirror();
        getIt.registerSingleton<SessionRuntimeMirror>(mirror);
      } else {
        mirror = getIt<SessionRuntimeMirror>();
        mirror.resetForPouchSwitch();
      }
      PouchTurnRelay.instance.debugSendControlOverride = null;
      PeerAgentClientService.instance.debugClearPendingForTest();
    });

    tearDown(() {
      c.debugDmSendOverride = null;
      c.debugGroupSendOverride = null;
      c.dispose();
      c.chatService.debugClearActiveTasks();
      PouchSessionStore.readOverride = null;
      mirror.resetForPouchSwitch();
      PouchTurnRelay.instance.resetForPouchSwitch();
      PouchTurnRelay.instance.debugSendControlOverride = null;
      PeerAgentClientService.instance.debugClearPendingForTest();
      if (registeredMirror) {
        getIt.unregister<SessionRuntimeMirror>();
      }
    });

    test('deferUi DM：零气泡 / 无 SQLite 用户行 / 镜像里有乐观排队项', () async {
      const cid = 'psess_dm_defer';
      await seedAgent('a_defer');
      c = makeController(cid, 'a_defer');
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async =>
          null;

      await c.processMessage('排队消息', deferredTurn: true);

      expect(c.messages, isEmpty, reason: '排队期不能有任何乐观气泡');
      final rows = await LocalDatabaseService().getChannelMessages(cid);
      expect(
        rows.where((r) => r['sender_type'] == 'user'),
        isEmpty,
        reason: '本地 SQLite 也不能提前写用户行',
      );
      final state = mirror.stateFor(c.sessionRuntimeKey!);
      expect(state.queue.length, 1);
      expect(state.queue.single.optimistic, isTrue);
      expect(state.queue.single.content, '排队消息');
    });

    test('队列满：Toast + 草稿回填 + 护盾收口 + 无系统错误气泡，且还原 P 的流式锚点', () async {
      const cid = 'psess_dm_full';
      await seedAgent('a_full');
      c = makeController(cid, 'a_full');
      // 模拟上一轮 P 正在流式输出。
      final pBubble = Message(
        id: 'streaming-P',
        content: '已出字',
        timestampMs: 1,
        from: MessageFrom(id: 'a_full', type: 'agent', name: 'A1'),
        type: MessageType.text,
      );
      c.messages.add(pBubble);
      c.messageIdMap[pBubble.id] = pBubble;
      c.streaming.begin('streaming-P', fromId: 'a_full');
      c.streaming.append('已出字');
      c.isProcessing = true;
      final previousToken = ACPCancellationToken();
      c.acpCancellationToken = previousToken;

      final events = <ChatEvent>[];
      final sub = c.events.listen(events.add);
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async {
        // 主机先说 queued（注册 0ms 横幅护盾），随后这一条被队列满拒收。
        onHostQueued();
        throw const QueueFullException('主机会话队列已满');
      };

      await c.processMessage('被拒收的提问', deferredTurn: false);
      // broadcast 事件在微任务里投递： cancel 之前先让它们落地。
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await sub.cancel();

      expect(
        events.whereType<ShowSnackBarEvent>().any(
              (event) => event.message == 'chat_queueFull',
            ),
        isTrue,
      );
      expect(
        events.whereType<RestoreQueueToComposerEvent>().any(
              (event) => event.content == '被拒收的提问',
            ),
        isTrue,
        reason: '队列满要把原文交回输入框',
      );
      expect(events.whereType<ShowErrorSnackBarEvent>(), isEmpty);
      expect(
        c.messages.where((m) => m.type == MessageType.system),
        isEmpty,
        reason: '队列满不写系统错误气泡',
      );
      expect(c.streaming.messageId, 'streaming-P');
      expect(c.streaming.content, '已出字');
      expect(identical(c.acpCancellationToken, previousToken), isTrue);
      expect(c.isProcessing, isTrue, reason: '不能关掉上一轮的停止按钮');
      expect(
        mirror.stateFor(c.sessionRuntimeKey!).queue,
        isEmpty,
        reason: '0ms 横幅护盾必须立刻收口',
      );
    });

    test('DM 出队激活用排队期间编辑过的正文（主机先弹队列再发首帧）', () async {
      const cid = 'psess_dm_edit';
      await seedAgent('a_edit');
      c = makeController(cid, 'a_edit');
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async {
        final key = c.sessionRuntimeKey!;
        final userId = mirror.stateFor(key).queue.single.userMessageId!;
        // 1) 条目还在队列里：编辑正文（护盾投影 / 主机快照都会触发 changes）。
        mirror.apply(snapshot(
          key,
          revision: 2,
          queue: <Map<String, dynamic>>[
            <String, dynamic>{
              'request_id': 'q-edit',
              'position': 1,
              'preview': '编辑后…',
              'content': '编辑后的完整正文',
              'user_message_id': userId,
            },
          ],
        ));
        // 2) 主机出队：先弹条目再广播 running+queue=[]，最后才推首帧。
        mirror.apply(snapshot(key, revision: 3, state: 'running', turnId: 't'));
        onStreamChunk('你好');
        return null;
      };

      await c.processMessage('原文', deferredTurn: true);

      final userBubbles = c.messages
          .where((m) => m.from.type == 'user' && m.content.isNotEmpty)
          .toList();
      expect(userBubbles.length, 1);
      expect(userBubbles.single.content, '编辑后的完整正文');
      expect(
        userBubbles.single.metadata?[pendingHostUserContentMetaKey],
        isTrue,
      );
    });

    test('群聊排队回合在首帧前不推进 groupTurnGate，且 0ms 横幅可见', () async {
      const cid = 'group_defer_gate';
      c = makeController(cid, 'a1');
      c.groupAgents = <RemoteAgent>[agent()];
      final previousEpoch = c.groupTurnGate.beginTurn();
      bool? gateUnchangedBeforeFirstEvent;
      int? bannerCountBeforeFirstEvent;
      c.debugGroupSendOverride = (onHostQueued, onAgentStart) async {
        gateUnchangedBeforeFirstEvent =
            c.groupTurnGate.isCurrent(previousEpoch);
        bannerCountBeforeFirstEvent = mirror.stateFor(cid).queue.length;
        onAgentStart('a1', 'A1');
      };

      await c.processGroupMessage('排队消息', deferredTurn: true);

      expect(gateUnchangedBeforeFirstEvent, isTrue);
      expect(bannerCountBeforeFirstEvent, 1);
      expect(c.groupTurnGate.isCurrent(previousEpoch), isFalse);
      expect(
        c.messages.any((m) => m.from.type == 'user' && m.content == '排队消息'),
        isTrue,
      );
    });

    test('done 独占的群回合也补建用户气泡（onAllDone 激活）', () async {
      const cid = 'group_done_only';
      c = makeController(cid, 'a1');
      c.groupAgents = <RemoteAgent>[agent()];
      final previousEpoch = c.groupTurnGate.beginTurn();
      c.debugGroupSendOverride = (onHostQueued, onAgentStart) async {
        c.debugGroupAllDoneForTest?.call();
      };

      await c.processGroupMessage('done-only', deferredTurn: true);

      expect(c.groupTurnGate.isCurrent(previousEpoch), isFalse);
      expect(
        c.messages
            .any((m) => m.from.type == 'user' && m.content == 'done-only'),
        isTrue,
      );
    });

    test('激活的 DM 用户气泡带上 deferChatInsert 的附件引用', () async {
      const cid = 'psess_dm_attach';
      await seedAgent('a_attach');
      c = makeController(cid, 'a_attach');
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async {
        onStreamChunk('你好');
        return null;
      };
      final attachment = AttachmentData(
        fileName: 'report.pdf',
        mimeType: 'application/pdf',
        sizeBytes: 42,
        bytes: Uint8List(0),
        semanticType: 'document',
        extraMetadata: <String, dynamic>{
          'pouch_uri': 'pouch://files/report.pdf',
        },
      );

      await c.processMessage(
        '带附件的提问',
        deferredTurn: true,
        attachments: <AttachmentData>[attachment],
      );

      final bubble = c.messages.firstWhere((m) => m.from.type == 'user');
      final refs = bubble.metadata?['attachments'] as List?;
      expect(refs, isNotNull);
      expect(refs!.single['pouch_uri'], 'pouch://files/report.pdf');
      expect(bubble.metadata?[pendingHostUserContentMetaKey], isTrue);
    });

    test('迟到的 group queued 回执不复位已激活的回合', () async {
      const cid = 'group_late_ack';
      c = makeController(cid, 'a1');
      c.groupAgents = <RemoteAgent>[agent()];
      final previousEpoch = c.groupTurnGate.beginTurn();
      bool? bubbleSurvivedLateAck;
      bool? processingSurvivedLateAck;
      c.debugGroupSendOverride = (onHostQueued, onAgentStart) async {
        onAgentStart('a1', 'A1'); // 首帧：激活本轮
        onHostQueued(); // 迟到的 queued
        bubbleSurvivedLateAck =
            c.messages.any((m) => m.from.type == 'user' && m.content == '已经开跑');
        processingSurvivedLateAck = c.isProcessing;
      };

      await c.processGroupMessage('已经开跑', deferredTurn: false);

      expect(c.groupTurnGate.isCurrent(previousEpoch), isFalse);
      expect(bubbleSurvivedLateAck, isTrue);
      expect(processingSurvivedLateAck, isTrue);
      expect(
        c.messages.any((m) => m.from.type == 'user' && m.content == '已经开跑'),
        isTrue,
      );
    });

    test('群聊出队激活用排队期间编辑过的正文', () async {
      const cid = 'group_edit';
      c = makeController(cid, 'a1');
      c.groupAgents = <RemoteAgent>[agent()];
      c.debugGroupSendOverride = (onHostQueued, onAgentStart) async {
        final userId = mirror.stateFor(cid).queue.single.userMessageId!;
        mirror.apply(snapshot(
          cid,
          revision: 2,
          queue: <Map<String, dynamic>>[
            <String, dynamic>{
              'request_id': 'q-group-edit',
              'position': 1,
              'preview': '编辑后…',
              'content': '群聊编辑后的正文',
              'user_message_id': userId,
            },
          ],
        ));
        onAgentStart('a1', 'A1');
      };

      await c.processGroupMessage('群聊原文', deferredTurn: true);

      expect(
        c.messages.any((m) => m.from.type == 'user' && m.content == '群聊编辑后的正文'),
        isTrue,
      );
    });

    test('queue_ack not_found 不解开本地等待，ok+affectedIds 才解开', () async {
      const cid = 'psess_ack';
      await seedAgent('a_ack');
      c = makeController(cid, 'a_ack');
      c.debugAgentSourcePeerId = 'peer-ack';
      mirror.apply(snapshot(
        cid,
        revision: 1,
        queue: <Map<String, dynamic>>[
          <String, dynamic>{
            'request_id': 'q1',
            'position': 1,
            'preview': '待发',
            'content': '待发全文',
          },
        ],
      ));
      final svc = PeerAgentClientService.instance;
      final pending = svc.debugSeedPendingTurn(
        requestId: 'q1',
        peerId: 'peer-ack',
        channelId: cid,
      );
      final relay = PouchTurnRelay.instance;
      relay.debugSendControlOverride = (peerId, frame) async {
        scheduleMicrotask(() => relay.onEvent(<String, dynamic>{
              'request_id': frame['request_id'],
              'kind': 'queue_ack',
              'status': 'not_found',
              'affected_ids': <String>[],
            }));
        return true;
      };

      c.removeQueuedMessage('q1');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        svc.hasInflightForChannel(cid),
        isTrue,
        reason: 'not_found 不代表条目被删除，本地等待不能释放',
      );

      relay.debugSendControlOverride = (peerId, frame) async {
        scheduleMicrotask(() => relay.onEvent(<String, dynamic>{
              'request_id': frame['request_id'],
              'kind': 'queue_ack',
              'status': 'ok',
              'affected_ids': <String>['q1'],
            }));
        return true;
      };
      c.removeQueuedMessage('q1');
      await expectLater(pending, completes);
      expect(svc.hasInflightForChannel(cid), isFalse);
    });

    test('延迟 DM 被丢弃时不复活上一轮已收尾的 isProcessing / 流式锚点', () async {
      const cid = 'psess_dm_deferred_discard';
      await seedAgent('a_discard');
      c = makeController(cid, 'a_discard');
      final pBubble = Message(
        id: 'streaming-P',
        content: '已出字',
        timestampMs: 1,
        from: MessageFrom(id: 'a_discard', type: 'agent', name: 'A1'),
        type: MessageType.text,
      );
      c.messages.add(pBubble);
      c.messageIdMap[pBubble.id] = pBubble;
      c.streaming.begin('streaming-P', fromId: 'a_discard');
      c.streaming.append('已出字');
      c.isProcessing = true;
      final previousToken = ACPCancellationToken();
      c.acpCancellationToken = previousToken;
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async {
        // P 在 Q 排队期间收尾：共用状态已被上一轮自己的 finally 清掉。
        c.streaming.clear();
        c.isProcessing = false;
        throw const QueuedMessageDiscarded();
      };

      await c.processMessage('被删掉的排队消息', deferredTurn: true);

      expect(c.isProcessing, isFalse, reason: 'Q 从未接管共用 UI，不能把 P 的完成态还原成正在输出');
      expect(c.streaming.messageId, isNull, reason: 'P 已完成的气泡不能再被当成 Q 的流式锚点');
      expect(c.streaming.content, isEmpty);
      expect(identical(c.acpCancellationToken, previousToken), isTrue);
      expect(mirror.stateFor(c.sessionRuntimeKey!).queue, isEmpty,
          reason: '0ms 横幅护盾也要在丢弃时收口');
    });

    test('延迟 DM 发帧失败时不复活上一轮已收尾的共用状态', () async {
      const cid = 'psess_dm_deferred_failure';
      await seedAgent('a_failure');
      c = makeController(cid, 'a_failure');
      c.streaming.begin('streaming-P', fromId: 'a_failure');
      c.isProcessing = true;
      final previousToken = ACPCancellationToken();
      c.acpCancellationToken = previousToken;
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async {
        c.streaming.clear();
        c.isProcessing = false;
        throw StateError('host still holds the queued turn');
      };

      await c.processMessage('排队但发帧失败', deferredTurn: true);

      expect(c.isProcessing, isFalse);
      expect(c.streaming.messageId, isNull);
      expect(identical(c.acpCancellationToken, previousToken), isTrue);
    });

    test('撤回只在 ok+affectedIds 时回填草稿，其余 ACK 状态都不回填', () async {
      const cid = 'psess_withdraw_ack';
      await seedAgent('a_withdraw');
      c = makeController(cid, 'a_withdraw');
      c.debugAgentSourcePeerId = 'peer-withdraw';
      final queued = <Map<String, dynamic>>[
        <String, dynamic>{
          'request_id': 'q-withdraw',
          'position': 1,
          'preview': '待发',
          'content': '待发全文',
        },
      ];
      mirror.apply(snapshot(cid, revision: 1, queue: queued));
      final relay = PouchTurnRelay.instance;
      var revision = 1;
      final events = <ChatEvent>[];
      final sub = c.events.listen(events.add);
      final results = <bool>[];
      for (final status in <String>[
        'already_started',
        'noop',
        'not_found',
        'ok',
      ]) {
        relay.debugSendControlOverride = (peerId, frame) async {
          scheduleMicrotask(() => relay.onEvent(<String, dynamic>{
                'request_id': frame['request_id'],
                'kind': 'queue_ack',
                'status': status,
                'affected_ids':
                    status == 'ok' ? <String>['q-withdraw'] : <String>[],
                'snapshot': snapshot(cid, revision: ++revision, queue: queued),
              }));
          return true;
        };
        results.add(await c.withdrawQueuedMessageAsync('q-withdraw'));
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await sub.cancel();

      expect(results, <bool>[false, false, false, true]);
      final restored = events.whereType<RestoreQueueToComposerEvent>().toList();
      expect(restored, hasLength(1),
          reason: 'already_started / noop / not_found 都带快照但不是删除');
      expect(restored.single.content, '待发全文');
    });

    test('编辑弹窗 ok/noop 报告成功、not_found 报告 gone，ok 快照带新正文', () async {
      const cid = 'psess_edit_ack';
      await seedAgent('a_edit_ack');
      c = makeController(cid, 'a_edit_ack');
      c.debugAgentSourcePeerId = 'peer-edit';
      final queued = <Map<String, dynamic>>[
        <String, dynamic>{
          'request_id': 'q-edit-ack',
          'position': 1,
          'preview': '原文',
          'content': '原文',
        },
      ];
      mirror.apply(snapshot(cid, revision: 1, queue: queued));
      final relay = PouchTurnRelay.instance;
      var revision = 1;
      final results = <QueueEditResult>[];
      for (final status in <String>['noop', 'not_found', 'ok']) {
        final ackContent = status == 'ok' ? '改过的正文' : '原文';
        relay.debugSendControlOverride = (peerId, frame) async {
          scheduleMicrotask(() => relay.onEvent(<String, dynamic>{
                'request_id': frame['request_id'],
                'kind': 'queue_ack',
                'status': status,
                'affected_ids':
                    status == 'ok' ? <String>['q-edit-ack'] : <String>[],
                'snapshot': snapshot(
                  cid,
                  revision: ++revision,
                  queue: <Map<String, dynamic>>[
                    <String, dynamic>{
                      'request_id': 'q-edit-ack',
                      'position': 1,
                      'preview': ackContent,
                      'content': ackContent,
                    },
                  ],
                ),
              }));
          return true;
        };
        results.add(await c.editQueuedMessageAsync('q-edit-ack', '改过的正文'));
      }

      expect(results, <QueueEditResult>[
        QueueEditResult.applied, // noop：正文已经是用户输入的那份
        QueueEditResult.gone,
        QueueEditResult.applied,
      ]);
      expect(
        mirror
            .stateFor(cid)
            .queue
            .singleWhere((item) => item.requestId == 'q-edit-ack')
            .content,
        '改过的正文',
        reason: 'ok 的权威快照必须带编辑后正文，旧正文回放会立刻暴露回归',
      );
    });

    test('0ms 乐观排队项不会把合成 opt_ id 发给主机', () async {
      const cid = 'psess_opt_guard';
      await seedAgent('a_opt_guard');
      c = makeController(cid, 'a_opt_guard');
      c.debugAgentSourcePeerId = 'peer-opt';
      final key = c.sessionRuntimeKey!;
      mirror.addOptimisticQueuedItem(
        sessionKey: key,
        requestId: 'opt_u1',
        content: '还在提交',
        userMessageId: 'u1',
      );
      var frames = 0;
      PouchTurnRelay.instance.debugSendControlOverride = (peerId, frame) async {
        frames++;
        return true;
      };
      final events = <ChatEvent>[];
      final sub = c.events.listen(events.add);

      expect(c.removeQueuedMessage('opt_u1'), isFalse);
      expect(await c.withdrawQueuedMessageAsync('opt_u1'), isFalse);
      expect(
        await c.editQueuedMessageAsync('opt_u1', '改过'),
        QueueEditResult.failed,
      );
      expect(c.moveQueuedMessage('opt_u1', 1), isFalse);
      expect(c.reorderQueuedMessage('opt_u1', 0), isFalse);
      expect(c.editQueuedMessage('opt_u1', '改过'), isFalse);
      c.clearQueuedMessages();
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await sub.cancel();

      expect(frames, 0, reason: '合成 id 发给主机只会得到 not_found');
      expect(
        events.whereType<ShowSnackBarEvent>().any(
              (event) => event.message == 'chat_queueStillSubmitting',
            ),
        isTrue,
      );
      expect(mirror.stateFor(key).queue.single.optimistic, isTrue);
    });

    test('群聊出队激活也补回附件引用与 pending 用户行标记', () async {
      const cid = 'group_defer_attach';
      c = makeController(cid, 'a1');
      c.groupAgents = <RemoteAgent>[agent()];
      c.debugGroupSendOverride = (onHostQueued, onAgentStart) async {
        onAgentStart('a1', 'A1');
      };
      final attachment = AttachmentData(
        fileName: 'report.pdf',
        mimeType: 'application/pdf',
        sizeBytes: 42,
        bytes: Uint8List(0),
        semanticType: 'document',
        extraMetadata: <String, dynamic>{
          'pouch_uri': 'pouch://files/report.pdf',
        },
      );

      await c.processGroupMessage(
        '群聊带附件的提问',
        deferredTurn: true,
        attachments: <AttachmentData>[attachment],
      );

      final bubble = c.messages.firstWhere((m) => m.from.type == 'user');
      final refs = bubble.metadata?['attachments'] as List?;
      expect(refs, isNotNull);
      expect(refs!.single['pouch_uri'], 'pouch://files/report.pdf');
      expect(bubble.metadata?[pendingHostUserContentMetaKey], isTrue);

      Map<String, dynamic>? row;
      for (var attempt = 0; attempt < 20 && row == null; attempt++) {
        final rows = await LocalDatabaseService().getChannelMessages(cid);
        for (final candidate in rows) {
          if (candidate['id'] == bubble.id) {
            row = candidate;
            break;
          }
        }
        if (row == null) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      }
      expect(row, isNotNull, reason: '出队激活的用户气泡要落本地库');
      final metadata =
          jsonDecode(row!['metadata'] as String) as Map<String, dynamic>;
      expect(metadata[pendingHostUserContentMetaKey], isTrue);
      expect((metadata['attachments'] as List).single['pouch_uri'],
          'pouch://files/report.pdf');
    });

    test('主机快照已开跑但无排队条目时，DM 的 0ms 横幅在 finally 收口', () async {
      const cid = 'psess_dm_started_no_queue';
      await seedAgent('a_started');
      c = makeController(cid, 'a_started');
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async {
        // App 误判忙碌，主机其实已经开跑；队列快照里永远不会有这条消息。
        mirror.apply(snapshot(cid, revision: 2, state: 'running', turnId: 't'));
        return null;
      };

      await c.processMessage('其实立刻开跑', deferredTurn: true);

      expect(mirror.stateFor(cid).queue, isEmpty, reason: '不能让幽灵横幅挂满 8s TTL');
    });

    test('出队激活的流式气泡时间戳晚于上一轮回复', () async {
      const cid = 'psess_dm_activate_time';
      await seedAgent('a_time');
      c = makeController(cid, 'a_time');
      final earlier = Message(
        id: 'a1',
        content: '上一轮回复',
        timestampMs: 5000,
        from: MessageFrom(id: 'a_time', type: 'agent', name: 'A1'),
        type: MessageType.text,
      );
      c.messages.add(earlier);
      c.messageIdMap[earlier.id] = earlier;
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async {
        onStreamChunk('新回复');
        return null;
      };

      await c.processMessage('第二轮', deferredTurn: true);

      final ids = c.messages.map((m) => m.content).toList();
      final user = c.messages.firstWhere((m) => m.content == '第二轮');
      final streaming =
          c.messages.firstWhere((m) => m.id.startsWith('streaming_'));
      expect(user.timestampMs, greaterThan(earlier.timestampMs));
      expect(streaming.timestampMs, greaterThan(user.timestampMs));
      expect(
        ids.indexOf('上一轮回复'),
        lessThan(ids.indexOf('第二轮')),
      );
      expect(
        ids.indexOf('第二轮'),
        lessThan(c.messages.indexWhere((m) => m.id == streaming.id)),
      );
    });

    test('群聊出队激活后 0ms 横幅立刻收口', () async {
      const cid = 'group_defer_settle';
      c = makeController(cid, 'a1');
      c.groupAgents = <RemoteAgent>[agent()];
      c.debugGroupSendOverride = (onHostQueued, onAgentStart) async {
        onAgentStart('a1', 'A1');
      };

      await c.processGroupMessage('排队消息', deferredTurn: true);

      expect(mirror.stateFor(cid).queue, isEmpty);
    });

    test('迟到的 queued 回执不会顶掉更新的 ActiveTask', () async {
      const cid = 'psess_dm_newer_task';
      await seedAgent('a_newer');
      c = makeController(cid, 'a_newer');
      final chat = c.chatService;
      chat.debugClearActiveTasks();
      ActiveTask task(String id) => ActiveTask(
            taskId: 'task-$id',
            agentId: 'a_newer',
            agentName: 'A1',
            channelId: cid,
            userMessageId: id,
            userId: 'u',
            userName: 'U',
          );
      final p = task('P-user');
      final r = task('R-user');
      chat.debugRegisterActiveTask(cid, p);
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async {
        // Q 已暂存 P；此刻更新的 R 接管了槽位，随后才收到 Q 的 queued。
        chat.debugRegisterActiveTask(cid, r);
        onHostQueued();
        return null;
      };

      await c.processMessage('Q', deferredTurn: false);

      expect(identical(chat.getActiveTask(cid), r), isTrue,
          reason: '控制器必须按 current.userMessageId 守卫服务层的无条件还原');
      chat.debugClearActiveTasks();
    });

    test('路由解析期间切频道，队列帧仍用操作发起时的 session_key', () async {
      const cid = 'psess_route_switch';
      await seedAgent('a_route_switch');
      c = makeController(cid, 'a_route_switch');
      mirror.apply(snapshot(
        cid,
        revision: 1,
        queue: <Map<String, dynamic>>[
          <String, dynamic>{
            'request_id': 'q-switch',
            'position': 1,
            'preview': '待发',
            'content': '待发全文',
          },
        ],
      ));
      final relay = PouchTurnRelay.instance;
      Map<String, dynamic>? sentFrame;
      relay.debugSendControlOverride = (peerId, frame) async {
        sentFrame = Map<String, dynamic>.from(frame);
        scheduleMicrotask(() => relay.onEvent(<String, dynamic>{
              'request_id': frame['request_id'],
              'kind': 'queue_ack',
              'status': 'ok',
              'affected_ids': <String>['q-switch'],
              'snapshot': snapshot(cid, revision: 2),
            }));
        return true;
      };
      PouchSessionStore.readOverride = () async {
        // currentRoute() 的 await 点：模拟用户在路由解析期间切到另一个会话。
        c.currentChannelId = 'psess_route_switched';
        return const PouchSession(
          hubUrl: 'https://hub.test',
          pouchId: 'pouch',
          pouchName: 'Pouch',
          hostPeerId: 'peer-route',
        );
      };

      c.removeQueuedMessage('q-switch');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(sentFrame, isNotNull);
      expect(sentFrame!['session_key'], cid,
          reason: '护盾 op 登记在切频道前的 key，帧必须用同一份快照');
      expect(sentFrame!['channel_id'], cid);
      expect(sentFrame!['session_key'], isNot('psess_route_switched'));
    });

    test('撤回找不到原消息且无引文时不挂空引用条，有引文时正常挂回', () async {
      const cid = 'psess_withdraw_reply';
      await seedAgent('a_withdraw_reply');
      c = makeController(cid, 'a_withdraw_reply');
      final relay = PouchTurnRelay.instance;
      var rev = 1;
      Future<void> runWithdraw(String reqId, {String? replyQuote}) async {
        mirror.apply(
          snapshot(
            cid,
            revision: rev++,
            queue: <Map<String, dynamic>>[
              <String, dynamic>{
                'request_id': reqId,
                'position': 1,
                'preview': '待发',
                'content': '完整正文',
                'reply_to_id': 'missing-origin',
                if (replyQuote != null) 'reply_quote': replyQuote,
              },
            ],
          ),
          sourcePeerId: 'peer-1',
        );
        relay.debugSendControlOverride = (peerId, frame) async {
          scheduleMicrotask(() => relay.onEvent(<String, dynamic>{
                'request_id': frame['request_id'],
                'kind': 'queue_ack',
                'status': 'ok',
                'affected_ids': <String>[reqId],
                'snapshot': snapshot(cid, revision: rev++),
              }));
          return true;
        };
        expect(await c.withdrawQueuedMessageAsync(reqId), isTrue);
      }

      await runWithdraw('q-empty-quote');
      expect(c.replyingToMessage, isNull,
          reason: '原消息不在当前分页且无引文时，不应挂空白引用条');

      await runWithdraw('q-with-quote', replyQuote: '被引用的一段话');
      expect(c.replyingToMessage?.id, 'missing-origin');
      expect(c.replyQuoteText, '被引用的一段话');
    });

    test('主机消息抢先落库且时钟超前时，出队流式气泡仍排在用户气泡之后', () async {
      const cid = 'psess_clock_skew';
      await seedAgent('a_clock');
      c = makeController(cid, 'a_clock');
      final futureMs = DateTime.now().millisecondsSinceEpoch + 60000;
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async {
        // 模拟主机 message.created 抢先以超前 60s 的时间戳落库并放进列表。
        final opt = c.sessionState?.value.queue.single;
        final userId = opt?.userMessageId ?? '';
        expect(userId, isNotEmpty);
        final hostUser = Message(
          id: userId,
          content: '第二轮',
          timestampMs: futureMs,
          from: MessageFrom(id: 'u', type: 'user', name: 'U'),
          type: MessageType.text,
        );
        c.messages.add(hostUser);
        c.messageIdMap[hostUser.id] = hostUser;
        onStreamChunk('新回复');
        return null;
      };

      await c.processMessage('第二轮', deferredTurn: true);

      final userIndex = c.messages.indexWhere((m) => m.content == '第二轮');
      final streamingIndex =
          c.messages.indexWhere((m) => m.id.startsWith('streaming_'));
      expect(userIndex, greaterThanOrEqualTo(0));
      expect(streamingIndex, greaterThan(userIndex));
      expect(
        c.messages[streamingIndex].timestampMs,
        greaterThan(c.messages[userIndex].timestampMs),
      );
    });

    // ---- A1: 附件发送必须和文本回合共用零气泡排队路径 ----
    test('排队期纯附件 DM 只把中性占位 [附件] 交给回合，附件走引用', () async {
      const cid = 'psess_attach_only_dm';
      await seedAgent('a_attach_only');
      c = makeController(cid, 'a_attach_only');
      c.isProcessing = true; // 触发 earlyDeferUi
      c.attachmentCoordinator.debugAttachmentServiceForTest =
          _StubAttachmentService();
      var sendCalls = 0;
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async {
        sendCalls++;
        // 真正传给回合的正文：不能再是附件气泡的 📷 / pouch:// 描述。
        expect(c.lastUserQuestion, '[附件]',
            reason: 'H4：附件只由 attachments + 主机 implicit 提示表达');
        final turnContent = c.lastUserQuestion!;
        expect(turnContent.contains('pouch://'), isFalse);
        expect(turnContent.contains('📷'), isFalse);
        expect(turnContent.contains('foo.png'), isFalse);
        expect(mirror.stateFor(c.sessionRuntimeKey!).queue.single.content,
            '[附件]',
            reason: '排队项的正文也必须只是中性占位');

        final rows = await LocalDatabaseService().getChannelMessages(cid);
        expect(rows.where((r) => r['sender_type'] == 'user'), isEmpty,
            reason: '排队期不能写用户行');
        expect(c.messages, isEmpty, reason: '附件气泡也不能提前上屏');
        onStreamChunk('回复');
        return null;
      };

      await c.sendMessage(
        content: '',
        pendingAttachments: <PendingAttachment>[stubPendingAttachment()],
        clearMessageController: () {},
      );

      expect(sendCalls, 1);
      expect(c.messages.where((m) => m.id == 'att_1'), isEmpty,
          reason: '不能有独立的附件气泡');
      final rows = await LocalDatabaseService().getChannelMessages(cid);
      expect(rows.where((r) => r['id'] == 'att_1'), isEmpty,
          reason: '临时附件 SQLite 行已在构建成功后删除');
      final userBubbles =
          c.messages.where((m) => m.from.type == 'user').toList();
      expect(userBubbles, hasLength(1));
      expect(userBubbles.single.content, '[附件]');
      // 附件引用随帧交给主机，激活的用户气泡靠 activatedBubbleAttachmentRefs
      // 渲染，正文里不再重复 pouch://。
      final refs = userBubbles.single.metadata?['attachments'] as List?;
      expect(refs, isNotNull);
      expect(refs!.length, 1);
      expect(refs.single['pouch_uri'], 'pouch://files/foo.png');
      expect(refs.single['file_name'], 'foo.png');
    });

    test('排队期纯附件群聊真的派出 group 回合（旧路径一条都不发）', () async {
      const cid = 'group_attach_only';
      c = makeController(cid, 'a1');
      c.isGroupMode = true;
      c.groupAgents = <RemoteAgent>[agent()];
      c.isProcessing = true;
      c.attachmentCoordinator.debugAttachmentServiceForTest =
          _StubAttachmentService();
      var groupSendCalls = 0;
      c.debugGroupSendOverride = (onHostQueued, onAgentStart) async {
        groupSendCalls++;
        final queued = mirror.stateFor(cid).queue.single;
        expect(queued.content, '[附件]',
            reason: '群聊也必须走 processGroupMessage 的零气泡排队项');
        onAgentStart('a1', 'A1');
      };

      await c.sendMessage(
        content: '',
        pendingAttachments: <PendingAttachment>[stubPendingAttachment()],
        clearMessageController: () {},
      );

      expect(groupSendCalls, 1, reason: 'H3/H4：纯附件群聊必须真的派出一个群回合');
      final userBubbles =
          c.messages.where((m) => m.from.type == 'user').toList();
      expect(userBubbles, hasLength(1));
      expect(userBubbles.single.content, '[附件]');
      final refs = userBubbles.single.metadata?['attachments'] as List?;
      expect(refs?.single['pouch_uri'], 'pouch://files/foo.png');
      expect(c.messages.where((m) => m.id == 'att_1'), isEmpty);
      final rows = await LocalDatabaseService().getChannelMessages(cid);
      expect(rows.where((r) => r['id'] == 'att_1'), isEmpty);
    });

    test('排队期空白正文 + 附件不提前插附件气泡，也不重复挂引用', () async {
      const cid = 'psess_whitespace_attach';
      await seedAgent('a_ws_attach');
      c = makeController(cid, 'a_ws_attach');
      c.isProcessing = true;
      c.attachmentCoordinator.debugAttachmentServiceForTest =
          _StubAttachmentService();
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async {
        expect(c.messages, isEmpty, reason: '空白正文也要 deferChatInsert');
        final rows = await LocalDatabaseService().getChannelMessages(cid);
        expect(rows.where((r) => r['id'] == 'att_1'), isEmpty);
        onStreamChunk('回复');
        return null;
      };

      await c.sendMessage(
        content: '   ',
        pendingAttachments: <PendingAttachment>[stubPendingAttachment()],
        clearMessageController: () {},
      );

      expect(c.messages.where((m) => m.id == 'att_1'), isEmpty);
      final userBubbles =
          c.messages.where((m) => m.from.type == 'user').toList();
      expect(userBubbles.length, 1);
      final refs = (userBubbles.single.metadata?['attachments'] as List?) ??
          const <dynamic>[];
      expect(refs.length, 1, reason: '同一 pouch_uri 只挂在激活的用户气泡一次');
      expect(refs.single['pouch_uri'], 'pouch://files/foo.png');
    });

    test('persistPending 构建失败：保留 DB 行 / 补气泡 / 报告拒收', () async {
      c = makeController('psess_attach_reject', 'a1');
      final stub = _StubAttachmentService()..failBuild = true;
      final coordinator = ChatAttachmentCoordinator(stub);
      final saved = <Message>[];
      final deleted = <String>[];
      final reasons = <String>[];

      final result = await coordinator.persistPending(
        pending: <PendingAttachment>[stubPendingAttachment()],
        channelId: 'psess_attach_reject',
        userId: 'u',
        userName: 'U',
        agentId: 'a1',
        deferChatInsert: true,
        deleteSavedMessage: (id) async => deleted.add(id),
        onMessageSaved: saved.add,
        onAttachmentRejected: reasons.add,
      );

      expect(result.messages.length, 1);
      expect(result.data, isEmpty);
      expect(result.rejectedCount, 1);
      expect(saved.length, 1);
      expect(saved.single.id, 'att_1');
      expect(reasons, <String>['build_failed']);
      expect(deleted, isEmpty, reason: '失败时不能删临时 DB 行');
      final rows =
          await LocalDatabaseService().getChannelMessages('psess_attach_reject');
      expect(rows.where((r) => r['id'] == 'att_1').length, 1);
    });

    // ---- 二轮复审：纯附件去重 / 拒收清理 / 定向 ACK 撤回 / 上传期切频道 ----
    test('H3 非排队群聊纯附件只留一条用户气泡、一行用户记录', () async {
      const cid = 'group_attach_nondeferred';
      c = makeController(cid, 'a1');
      c.isGroupMode = true;
      c.groupAgents = <RemoteAgent>[agent()];
      c.attachmentCoordinator.debugAttachmentServiceForTest =
          _StubAttachmentService();
      var groupSendCalls = 0;
      c.debugGroupSendOverride = (onHostQueued, onAgentStart) async {
        groupSendCalls++;
        final bubbles =
            c.messages.where((m) => m.from.type == 'user').toList();
        expect(bubbles, hasLength(1),
            reason: 'H3：不能再提前插一份独立的附件气泡');
        expect(bubbles.single.content, '[附件]');
        // 主机 message.created 会持久化这唯一一条用户行；本地不应再留附件行。
        await LocalDatabaseService().createMessage(
          id: bubbles.single.id,
          channelId: cid,
          senderId: 'u',
          senderType: 'user',
          senderName: 'U',
          content: bubbles.single.content,
        );
      };

      await c.sendMessage(
        content: '',
        pendingAttachments: <PendingAttachment>[stubPendingAttachment()],
        clearMessageController: () {},
      );

      expect(groupSendCalls, 1, reason: '非排队群聊也必须真的派出 group 回合');
      expect(c.messages, hasLength(1));
      expect(c.messages.single.content, '[附件]');
      expect(c.messages.any((m) => m.id == 'att_1'), isFalse,
          reason: '没有单独的附件气泡');
      final rows = await waitForRowGone(cid, 'att_1');
      expect(rows, hasLength(1), reason: '只剩主机持久化的那一条用户行');
      expect(rows.single['id'], c.messages.single.id);
      expect(rows.single['sender_type'], 'user');
    });

    test('H5 附件全部被拒收：撤回孤儿气泡 / DB 行，只弹一次拒收提示', () async {
      const cid = 'psess_attach_all_rejected';
      await seedAgent('a_all_rejected');
      c = makeController(cid, 'a_all_rejected');
      c.isProcessing = true; // deferChatInsert=true：拒收时补了气泡和 DB 行
      c.attachmentCoordinator.debugAttachmentServiceForTest =
          _StubAttachmentService()..failBuild = true;
      var sendCalls = 0;
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async {
        sendCalls++;
        return null;
      };
      final events = <ChatEvent>[];
      final sub = c.events.listen(events.add);

      await c.sendMessage(
        content: '',
        pendingAttachments: <PendingAttachment>[stubPendingAttachment()],
        clearMessageController: () {},
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await sub.cancel();

      expect(sendCalls, 0, reason: '没有可发送的附件就不该开回合');
      expect(c.messages, isEmpty, reason: '孤儿附件气泡必须撤回');
      expect((await waitForRowGone(cid, 'att_1')).where((r) => r['id'] == 'att_1'),
          isEmpty, reason: '孤儿 SQLite 行必须删掉');
      final toasts = events.whereType<ShowSnackBarEvent>().toList();
      expect(toasts, hasLength(1), reason: '不能再弹第二条 Toast');
      expect(toasts.single.message, 'chat_queueAttachmentBuildFailed');
      expect(events.whereType<RestoreQueueToComposerEvent>(), isEmpty);
    });

    test('M5 上传期间切频道：不派回合、不留气泡、不留孤儿 DB 行', () async {
      const cid = 'psess_switch_during_upload';
      const other = 'psess_switch_during_upload_other';
      await seedAgent('a_switch_upload');
      c = makeController(cid, 'a_switch_upload');
      final stub = _StubAttachmentService();
      stub.onSave = () => c.currentChannelId = other;
      c.attachmentCoordinator.debugAttachmentServiceForTest = stub;
      var sendCalls = 0;
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async {
        sendCalls++;
        return null;
      };

      await c.sendMessage(
        content: '',
        pendingAttachments: <PendingAttachment>[stubPendingAttachment()],
        clearMessageController: () {},
      );

      expect(c.currentChannelId, other);
      expect(sendCalls, 0, reason: 'A 的回合不能发给切过去的 B');
      expect(c.messages, isEmpty, reason: '迟到的附件气泡不能挂进 B 的聊天流');
      expect((await waitForRowGone(cid, 'att_1')).where((r) => r['id'] == 'att_1'),
          isEmpty);
      final otherRows = await LocalDatabaseService().getChannelMessages(other);
      expect(otherRows, isEmpty, reason: 'B 频道也不能凭空多一行');
    });

    test('M2 撤回按定向 ACK 的 removed_attachments 回填两个具名引用', () async {
      const cid = 'psess_withdraw_refs';
      await seedAgent('a_withdraw_refs');
      c = makeController(cid, 'a_withdraw_refs');
      c.debugAgentSourcePeerId = 'peer-withdraw-refs';
      // 老主机 previews 的 URIs/名字故意错位且已下线：撤回不能再读它们。
      mirror.apply(snapshot(cid, revision: 1, queue: <Map<String, dynamic>>[
        <String, dynamic>{
          'request_id': 'q-refs',
          'position': 1,
          'preview': '',
          'content': '',
          'attachment_names': <String>['错位的名字'],
          'attachment_uris': <String>['pouch://files/stale.png'],
        },
      ]));
      final relay = PouchTurnRelay.instance;
      relay.debugSendControlOverride = (peerId, frame) async {
        scheduleMicrotask(() => relay.onEvent(<String, dynamic>{
              'request_id': frame['request_id'],
              'kind': 'queue_ack',
              'status': 'ok',
              'affected_ids': <String>['q-refs'],
              'removed_attachments': <Map<String, dynamic>>[
                <String, dynamic>{
                  'file_name': 'alpha.png',
                  'pouch_uri': 'pouch://files/alpha.png',
                },
                <String, dynamic>{
                  'file_name': 'beta.pdf',
                  'pouch_uri': 'pouch://files/beta.pdf',
                },
                <String, dynamic>{
                  'file_name': 'local.tmp',
                  'pouch_uri': '/tmp/local.tmp',
                },
              ],
              'snapshot': snapshot(cid, revision: 2),
            }));
        return true;
      };
      final events = <ChatEvent>[];
      final sub = c.events.listen(events.add);

      expect(await c.withdrawQueuedMessageAsync('q-refs'), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await sub.cancel();

      final restored = events.whereType<RestoreQueueToComposerEvent>().toList();
      expect(restored, hasLength(1), reason: '纯附件空正文也要靠附件回填');
      expect(restored.single.content, '');
      expect(restored.single.attachments, hasLength(2),
          reason: '非 pouch:// 引用必须丢掉');
      expect(restored.single.attachments.map((a) => a.fileName),
          <String>['alpha.png', 'beta.pdf']);
      expect(
        restored.single.attachments
            .map((a) => a.extraMetadata?['pouch_uri']),
        <String>['pouch://files/alpha.png', 'pouch://files/beta.pdf'],
      );
      expect(restored.single.attachments.every((a) => a.bytes.isEmpty), isTrue);
    });

    test('M2 ACK 无 removed_attachments 时只回填正文，纯附件则不回填', () async {
      const cid = 'psess_withdraw_no_refs';
      await seedAgent('a_withdraw_no_refs');
      c = makeController(cid, 'a_withdraw_no_refs');
      c.debugAgentSourcePeerId = 'peer-withdraw-no-refs';
      Map<String, dynamic> item(String id, String text) =>
          <String, dynamic>{
            'request_id': id,
            'position': 1,
            'preview': text,
            'content': text,
            'attachment_names': <String>['旧名字.png'],
            'attachment_uris': <String>['pouch://files/old.png'],
          };
      mirror.apply(snapshot(cid, revision: 1, queue: <Map<String, dynamic>>[
        item('q-text', '待发全文'),
      ]));
      final relay = PouchTurnRelay.instance;
      var revision = 1;
      void ackWithoutRefs(String id) {
        relay.debugSendControlOverride = (peerId, frame) async {
          scheduleMicrotask(() => relay.onEvent(<String, dynamic>{
                'request_id': frame['request_id'],
                'kind': 'queue_ack',
                'status': 'ok',
                'affected_ids': <String>[id],
                'snapshot': snapshot(cid, revision: ++revision),
              }));
          return true;
        };
      }
      final events = <ChatEvent>[];
      final sub = c.events.listen(events.add);

      ackWithoutRefs('q-text');
      expect(await c.withdrawQueuedMessageAsync('q-text'), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final restored = events.whereType<RestoreQueueToComposerEvent>().toList();
      expect(restored, hasLength(1));
      expect(restored.single.content, '待发全文');
      expect(restored.single.attachments, isEmpty,
          reason: '主机 previews 的旧字段不能再驱动附件回填');

      // 纯附件排队条 + 空 ACK：没有任何东西可回填，绝不造空草稿。
      mirror.apply(snapshot(cid, revision: ++revision,
          queue: <Map<String, dynamic>>[item('q-pure', '')]));
      ackWithoutRefs('q-pure');
      expect(await c.withdrawQueuedMessageAsync('q-pure'), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await sub.cancel();
      expect(events.whereType<RestoreQueueToComposerEvent>(), hasLength(1));
    });

    test('M1 延迟 DM 主机快照 idle/队列已散但无 agentResponse 时不补气泡',
        () async {
      const cid = 'psess_dm_idle_no_response';
      await seedAgent('a_idle_no_response');
      c = makeController(cid, 'a_idle_no_response');
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async {
        // 比发送时更新的 idle 快照且本条已不在队列里：旧兜底会据此补气泡。
        mirror.apply(snapshot(c.sessionRuntimeKey!, revision: 7));
        return null;
      };

      await c.processMessage('从未开跑', deferredTurn: true);

      expect(c.messages, isEmpty,
          reason: '快照收敛不等于这一轮跑过；别台设备删条也会造成同样快照');
      expect(c.messages.any((m) => m.id.startsWith('streaming_')), isFalse);
    });

    test('老主机 queue_ok 释放本地等待但不回填草稿，v2 ok 才回填', () async {
      const cid = 'psess_legacy_queue_ok';
      await seedAgent('a_legacy_ok');
      c = makeController(cid, 'a_legacy_ok');
      c.debugAgentSourcePeerId = 'peer-legacy';
      final queued = <Map<String, dynamic>>[
        <String, dynamic>{
          'request_id': 'q-legacy',
          'position': 1,
          'preview': '待发',
          'content': '待发全文',
        },
      ];
      mirror.apply(snapshot(cid, revision: 1, queue: queued));
      final svc = PeerAgentClientService.instance;
      final pending = svc.debugSeedPendingTurn(
        requestId: 'q-legacy',
        peerId: 'peer-legacy',
        channelId: cid,
      );
      final relay = PouchTurnRelay.instance;
      relay.debugSendControlOverride = (peerId, frame) async {
        scheduleMicrotask(() => relay.onEvent(<String, dynamic>{
              'request_id': frame['request_id'],
              'kind': 'queue_ok',
            }));
        return true;
      };
      final events = <ChatEvent>[];
      final sub = c.events.listen(events.add);

      expect(await c.withdrawQueuedMessageAsync('q-legacy'), isFalse);
      await expectLater(pending, completes);
      expect(svc.hasInflightForChannel(cid), isFalse,
          reason: 'legacyOk 只够停止本地等待，否则发送 Future 挂 25h');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(events.whereType<RestoreQueueToComposerEvent>(), isEmpty,
          reason: 'queue_ok 不代表条目真的被删掉');

      mirror.apply(snapshot(cid, revision: 2, queue: queued));
      relay.debugSendControlOverride = (peerId, frame) async {
        scheduleMicrotask(() => relay.onEvent(<String, dynamic>{
              'request_id': frame['request_id'],
              'kind': 'queue_ack',
              'status': 'ok',
              'affected_ids': <String>['q-legacy'],
              'snapshot': snapshot(cid, revision: 3),
            }));
        return true;
      };
      expect(await c.withdrawQueuedMessageAsync('q-legacy'), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await sub.cancel();
      final restored = events.whereType<RestoreQueueToComposerEvent>().toList();
      expect(restored, hasLength(1));
      expect(restored.single.content, '待发全文');
    });

    test('M7 同文编辑的 noop ACK 按成功关闭弹层且不弹 Toast', () async {
      const cid = 'psess_edit_noop';
      await seedAgent('a_edit_noop');
      c = makeController(cid, 'a_edit_noop');
      c.debugAgentSourcePeerId = 'peer-edit-noop';
      final queued = <Map<String, dynamic>>[
        <String, dynamic>{
          'request_id': 'q-edit-noop',
          'position': 1,
          'preview': '原文',
          'content': '原文',
        },
      ];
      mirror.apply(snapshot(cid, revision: 1, queue: queued));
      final relay = PouchTurnRelay.instance;
      relay.debugSendControlOverride = (peerId, frame) async {
        scheduleMicrotask(() => relay.onEvent(<String, dynamic>{
              'request_id': frame['request_id'],
              'kind': 'queue_ack',
              'status': 'noop',
              'affected_ids': <String>[],
              'snapshot': snapshot(cid, revision: 2, queue: queued),
            }));
        return true;
      };
      final events = <ChatEvent>[];
      final sub = c.events.listen(events.add);

      expect(
        await c.editQueuedMessageAsync('q-edit-noop', '原文'),
        QueueEditResult.applied,
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await sub.cancel();
      expect(events.whereType<ShowSnackBarEvent>(), isEmpty);
      expect(events.whereType<ShowErrorSnackBarEvent>(), isEmpty);
      expect(
        mirror.stateFor(cid).queue.single.content,
        '原文',
        reason: 'noop 的权威快照必须保持同文，不能回放旧值',
      );
    });

    // ---- A2: 只有 session.state(running) 也要激活 ----
    test('排队 DM 只有 running 快照没有 chunk 也补建用户气泡与流式占位', () async {
      const cid = 'psess_dm_running_only';
      await seedAgent('a_running');
      c = makeController(cid, 'a_running');
      var chunks = 0;
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async {
        final key = c.sessionRuntimeKey!;
        final userId = mirror.stateFor(key).queue.single.userMessageId!;
        final queuedItem = <String, dynamic>{
          'request_id': 'q-real',
          'position': 1,
          'preview': '排队消息',
          'content': '排队消息',
          'user_message_id': userId,
        };
        mirror.apply(snapshot(
          key,
          revision: 1,
          queue: <Map<String, dynamic>>[queuedItem],
        ));
        // 只靠 watchHostTurnStart 认领 turn_id 激活：
        // 1) override 返回 null（agentResponse == null），发帧成功兜底不会激活；
        // 2) running 快照仍把本条列为排队项，hostConvergedWithoutThisTurn
        //    为 false，快照收敛兜底也不会激活。
        // 摘掉 watcher 后这条用例必须失败，不再被两条兜底掩盖。
        mirror.apply(snapshot(
          key,
          revision: 2,
          state: 'running',
          turnId: 'q-real',
          queue: <Map<String, dynamic>>[queuedItem],
        ));
        return null;
      };

      await c.processMessage('排队消息', deferredTurn: true);

      expect(chunks, 0, reason: '整轮没有任何 chunk');
      expect(
        c.messages.any(
            (m) => m.from.type == 'user' && m.content == '排队消息'),
        isTrue,
      );
      expect(c.messages.any((m) => m.id.startsWith('streaming_')), isTrue);
    });

    test('排队群聊只有 running 快照没有流式帧也补建用户气泡', () async {
      const cid = 'group_running_only';
      c = makeController(cid, 'a1');
      c.isGroupMode = true;
      c.groupAgents = <RemoteAgent>[agent()];
      final previousEpoch = c.groupTurnGate.beginTurn();
      c.debugGroupSendOverride = (onHostQueued, onAgentStart) async {
        final userId = mirror.stateFor(cid).queue.single.userMessageId!;
        mirror.apply(snapshot(
          cid,
          revision: 1,
          queue: <Map<String, dynamic>>[
            <String, dynamic>{
              'request_id': 'q-real-group',
              'position': 1,
              'preview': '群排队消息',
              'content': '群排队消息',
              'user_message_id': userId,
            },
          ],
        ));
        mirror.apply(snapshot(
          cid,
          revision: 2,
          state: 'running',
          turnId: 'q-real-group',
        ));
      };

      await c.processGroupMessage('群排队消息', deferredTurn: true);

      expect(
        c.messages.any(
            (m) => m.from.type == 'user' && m.content == '群排队消息'),
        isTrue,
      );
      expect(c.groupTurnGate.isCurrent(previousEpoch), isFalse);
    });

    // ---- A3: 迟到的 queued 回执用发送时捕获的 session_key ----
    test('切频道后迟到的 queued 回执仍把 0ms 横幅挂到发送时的 session_key',
        () async {
      const cid = 'psess_switch_late_ack';
      const other = 'psess_switch_other';
      await seedAgent('a_switch_ack');
      c = makeController(cid, 'a_switch_ack');
      final capturedKey = c.sessionRuntimeKey!;
      c.debugDmSendOverride = ({
        required onHostQueued,
        required onStreamChunk,
      }) async {
        c.currentChannelId = other;
        onHostQueued();
        return null;
      };

      await c.processMessage('切频道消息', deferredTurn: false);

      expect(mirror.stateFor(capturedKey).queue.single.optimistic, isTrue);
      expect(mirror.stateFor(other).queue, isEmpty,
          reason: '横幅不能落到切过去的新频道');
    });
  });
}

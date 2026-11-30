import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../models/attachment_data.dart';
import '../../models/client_device_info.dart';
import '../../models/message.dart';
import '../../services/local_database_service.dart';
import '../../services/logger_service.dart';
import '../../storage/pouch_context_switcher.dart';
import '../../storage/pouch_sqlite.dart';
import '../../storage/pouch_role.dart';
import '../../storage/pouch_session.dart';
import 'pouch_attachment.dart';
import 'services/hub_group_sessions.dart';
import 'services/peer_connection_manager.dart';
import 'services/peer_connection.dart';
import 'services/peer_inflight_turn.dart';
import 'services/peer_turn_resume.dart';

/// 用户从排队面板删掉了一条还没开跑的消息。
///
/// 这不是发送失败：不要写错误气泡，也不要把正文倒回输入框。
class QueuedMessageDiscarded implements Exception {
  const QueuedMessageDiscarded();
}

/// 客户端把群编排 / 本机回合交给持有储物袋的主机。
///
/// 主机收到后在本机跑现有的 [ChatService] 路径，再用事件帧把流式结果送回。
class PouchTurnRelay {
  PouchTurnRelay._();

  static final PouchTurnRelay instance = PouchTurnRelay._();

  static const groupRequestType = 'pouch_group_turn';
  static const dmRequestType = 'pouch_dm_turn';
  static const readRequestType = 'pouch_chat_read';
  static const interactionResponseType = 'pouch_interaction_resp';
  static const eventType = 'pouch_turn_event';

  static const queueRequestType = 'pouch_session_queue';

  static const controlTypes = <String>[
    groupRequestType,
    dmRequestType,
    readRequestType,
    interactionResponseType,
    eventType,
    queueRequestType,
  ];

  static const _pendingReadPrefsKey = 'pouch_pending_read_channels_v1';
  static const _pendingReadAllAgentsPrefsKey =
      'pouch_pending_read_all_agents_v1';

  String _scopedPref(String base) {
    final pouch = PouchSqlite.activePouchId;
    if (pouch == null || pouch.isEmpty) return base;
    return '$base:$pouch';
  }

  void resetForPouchSwitch() {
    _markReadDebounceTimer?.cancel();
    _markReadDebounceTimer = null;
    _pendingReadChannelIds.clear();
    _pendingReadAgentByChannel.clear();
    _pendingReadAllAgentIds.clear();
    for (final turn in _pending.values) {
      turn.disposeTimers();
      if (!turn.completer.isCompleted) {
        turn.completer.completeError(StateError('换了储物袋'));
      }
    }
    _pending.clear();
    _attachRequests.clear();
    _lanes.clear();
  }

  final _uuid = const Uuid();
  final _pending = <String, _PendingTurn>{};
  /// `turn_attach_req.request_id` → 正在续流的回合 `turnId`。
  final _attachRequests = <String, String>{};
  final _lanes = <String, Future<void>>{};
  StreamSubscription<PeerConnectionEvent>? _connSub;

  /// 单测注入发送通道，避免依赖真实 PeerConnectionManager。
  @visibleForTesting
  Future<bool> Function(String peerId, Map<String, dynamic> frame)?
      debugSendControlOverride;

  /// 单测可缩短投递探测延迟。
  @visibleForTesting
  Duration? debugDeliveryProbeDelay;

  static const Duration _defaultDeliveryProbeDelay = Duration(seconds: 12);
  static const Duration _defaultReadTimeout = Duration(seconds: 15);

  void _ensureConnectionListener() {
    _connSub ??= PeerConnectionManager.instance.events.listen((event) {
      if (event.type == PeerConnectionEventType.connected) {
        handlePeerReconnected(event.peerId);
      }
    });
  }

  /// 连接重建后，为该主机上仍在等待中的 DM/群聊回合自动发 `turn_attach_req` 续流，
  /// 避免断线后 Hub `LiveTurns` 摘掉旧订阅者导致气泡冻死。
  @visibleForTesting
  void handlePeerReconnected(String peerId) {
    if (peerId.isEmpty || _pending.isEmpty) return;
    for (final entry in _pending.entries.toList()) {
      final turnId = entry.key;
      final pending = entry.value;
      if (!pending.trackLiveTurn ||
          pending.hostPeerId != peerId ||
          pending.completer.isCompleted) {
        continue;
      }
      unawaited(_reattachTurn(peerId, turnId, pending));
    }
  }

  Future<bool> _sendControlFrame(
    String peerId,
    Map<String, dynamic> frame, {
    Duration? waitForReconnect,
  }) {
    final override = debugSendControlOverride;
    if (override != null) return override(peerId, frame);
    return PeerConnectionManager.instance.sendControl(
      peerId,
      frame,
      waitForReconnect: waitForReconnect,
    );
  }

  Future<void> _reattachTurn(
    String peerId,
    String turnId,
    _PendingTurn pending,
  ) async {
    if (pending.reattaching || pending.completer.isCompleted) return;
    if (!identical(_pending[turnId], pending)) return;
    pending.reattaching = true;
    final attachReqId = _uuid.v4();
    _attachRequests.removeWhere((_, id) => id == turnId);
    _attachRequests[attachReqId] = turnId;
    try {
      final sent = await _sendControlFrame(
        peerId,
        <String, dynamic>{
          'type': 'turn_attach_req',
          'request_id': attachReqId,
          'turn_id': turnId,
          'known_content_length': pending.receivedContentLength,
        },
        waitForReconnect: const Duration(seconds: 6),
      );
      if (!sent) {
        _attachRequests.remove(attachReqId);
      }
    } catch (_) {
      _attachRequests.remove(attachReqId);
    } finally {
      pending.reattaching = false;
    }
  }
  final _pendingReadChannelIds = <String>{};
  final _pendingReadAgentByChannel = <String, String>{};
  final _pendingReadAllAgentIds = <String>{};
  Timer? _markReadDebounceTimer;
  bool _flushingReads = false;
  final _files = PouchAttachmentClient(
    send: (peerId, frame) =>
        PeerConnectionManager.instance.sendControl(peerId, frame),
  );

  void onFileAck(Map<String, dynamic> data) => _files.onAck(data);

  /// App 不在本机跑回合。没登录袋子就停，不退回本地编排。
  static Future<PouchTurnRoute> currentRoute() async {
    final session = await PouchSessionStore.readActive();
    if (session == null) {
      throw StateError('请先登录储物袋');
    }
    if (session.isLoggedIn(DateTime.now().millisecondsSinceEpoch)) {
      await PouchContextSwitcher.install(session);
    }
    return PouchTurnRoute.decide(PouchRole.client(session.hostPeerId));
  }

  /// 群回合帧（协议 v2）：带 `pouch_id`、`group_id`，以及这一端选过的
  /// `session_id`。没选过就不带，主机取群 meta 的 current_session。
  static Map<String, dynamic> groupTurnFrame({
    required String channelId,
    required String content,
    required String userId,
    required String userName,
    required Map<String, dynamic> deviceInfo,
    String pouchId = '',
    String groupId = '',
    String? sessionId,
    String? userMessageId,
    List<String> mentionedAgentIds = const [],
    String? replyToId,
    String? replyQuoteText,
    List<Map<String, dynamic>>? attachmentRefs,
    // 设计视图点选的上下文（C.3）：`{flow: {ref}, selection: [...]}`，主机据此
    // 把选中节点的原文带给群主，不必用语言描述"第二个并行里那个"。
    Map<String, dynamic>? flowContext,
  }) {
    return <String, dynamic>{
      'type': groupRequestType,
      if (pouchId.isNotEmpty) 'pouch_id': pouchId,
      'channel_id': channelId,
      if (groupId.isNotEmpty) 'group_id': groupId,
      if (sessionId != null && sessionId.isNotEmpty) 'session_id': sessionId,
      'content': content,
      'user_id': userId,
      'user_name': userName,
      if (flowContext != null) ...flowContext,
      if (userMessageId != null)
        'user_message_id': bareMessageId(userMessageId),
      'mentioned_agent_ids': mentionedAgentIds,
      if (replyToId != null) 'reply_to_id': bareMessageId(replyToId),
      if (replyQuoteText != null) 'reply_quote_text': replyQuoteText,
      if (attachmentRefs != null) 'attachments': attachmentRefs,
      ...deviceInfo,
    };
  }

  Future<void> forwardGroup({
    required String hostPeerId,
    required String channelId,
    required String content,
    required String userId,
    required String userName,
    String? userMessageId,
    List<String> mentionedAgentIds = const [],
    String? replyToId,
    String? replyQuoteText,
    List<AttachmentData>? attachments,
    void Function(String agentId, String agentName, String chunk)?
        onStreamChunk,
    void Function(String agentId, String agentName)? onAgentStart,
    void Function(String agentId, String agentName, bool skipped)? onAgentDone,
    void Function()? onAllDone,
    void Function(
            String agentId, String agentName, Map<String, dynamic> metadata)?
        onMessageMetadata,
    Future<Map<String, dynamic>?> Function(
      String agentId,
      String agentName,
      String interactionType,
      Map<String, dynamic> data,
    )? onInteractionRequest,

    /// 主机回显本轮实际用的会话和任务（B 4.5）。
    void Function(String sessionId, String? taskId)? onSessionResolved,

    /// 设计视图点选的上下文（C.3），原样并进群回合帧。
    Map<String, dynamic>? flowContext,
  }) async {
    final refs = await _attachmentRefs(
      hostPeerId: hostPeerId,
      attachments: attachments,
      agentId: 'she-builtin-agent-001',
      channelId: channelId,
      placement: 'group',
    );
    final deviceInfo = await ClientDeviceInfo.current();
    final pouchId = (await PouchSessionStore.readActive())?.pouchId ?? '';
    final groupId = channelId.startsWith('group_') ? channelId : '';
    final sessionId =
        groupId.isEmpty ? null : GroupSessionSelection.of(groupId);
    final done = await _forward(
      hostPeerId: hostPeerId,
      channelId: channelId,
      trackLiveTurn: true,
      frame: groupTurnFrame(
        channelId: channelId,
        content: content,
        userId: userId,
        userName: userName,
        deviceInfo: deviceInfo.toWireFields(),
        pouchId: pouchId,
        groupId: groupId,
        sessionId: sessionId,
        userMessageId: userMessageId,
        mentionedAgentIds: mentionedAgentIds,
        replyToId: replyToId,
        replyQuoteText: replyQuoteText,
        attachmentRefs: refs,
        flowContext: flowContext,
      ),
      onEvent: (event) {
        if (event['kind'] == 'interaction') {
          unawaited(_answerInteraction(
            hostPeerId: hostPeerId,
            event: event,
            onInteractionRequest: onInteractionRequest,
          ));
          return;
        }
        final agentId = event['agent_id'] as String? ?? '';
        final agentName = event['agent_name'] as String? ?? '';
        switch (event['kind']) {
          case 'start':
            onAgentStart?.call(agentId, agentName);
          case 'metadata':
            final raw = event['metadata'];
            if (raw is Map) {
              onMessageMetadata?.call(
                agentId,
                agentName,
                Map<String, dynamic>.from(raw),
              );
            }
          case 'chunk':
            onStreamChunk?.call(
              agentId,
              agentName,
              event['chunk'] as String? ?? '',
            );
          case 'agent_done':
            onAgentDone?.call(agentId, agentName, event['skipped'] == true);
          case 'done':
            final resolved = event['session_id'] as String? ?? '';
            final taskId = event['task_id'] as String?;
            if (resolved.isNotEmpty && groupId.isNotEmpty) {
              GroupSessionSelection.select(groupId, resolved);
            }
            onSessionResolved?.call(resolved, taskId);
            onAllDone?.call();
        }
      },
    );
    if (done['kind'] == 'queue_dropped') {
      throw const QueuedMessageDiscarded();
    }
  }

  /// 把本机 LLM 回合交给主机。返回主机流式拼出的正文，以及主机记下的回复 id。
  Future<({String text, String? agentMessageId, bool hostIdle})> forwardDm({
    required String hostPeerId,
    required String agentId,
    required String content,
    required String userId,
    required String userName,
    String? channelId,
    String? userMessageId,
    String? replyToId,
    String? replyQuoteText,
    List<AttachmentData>? attachments,
    void Function(String chunk)? onStreamChunk,

    /// 主机下发的折叠区元数据（思考、工具步骤），字段同 `agent_metadata`。
    void Function(Map<String, dynamic> metadata)? onMetadata,

    /// 模型的推理文本片段，不属于回复正文。
    void Function(String chunk)? onThinking,
    Future<Map<String, dynamic>?> Function(
      String agentId,
      String agentName,
      String interactionType,
      Map<String, dynamic> data,
    )? onInteractionRequest,
    void Function(String requestId)? onRequestStarted,
  }) async {
    final buffer = StringBuffer();
    final refs = await _attachmentRefs(
      hostPeerId: hostPeerId,
      attachments: attachments,
      agentId: agentId,
      channelId: channelId ?? '',
      placement: 'dm',
    );
    final deviceInfo = await ClientDeviceInfo.current();
    final pouchId = (await PouchSessionStore.readActive())?.pouchId ?? '';
    final done = await _forward(
      hostPeerId: hostPeerId,
      channelId: channelId,
      trackLiveTurn: true,
      onRequestStarted: onRequestStarted,
      frame: <String, dynamic>{
        'type': dmRequestType,
        if (pouchId.isNotEmpty) 'pouch_id': pouchId,
        'agent_id': agentId,
        'content': content,
        'user_id': userId,
        'user_name': userName,
        if (userMessageId != null)
          'user_message_id': bareMessageId(userMessageId),
        if (replyToId != null) 'reply_to_id': bareMessageId(replyToId),
        if (replyQuoteText != null) 'reply_quote_text': replyQuoteText,
        if (channelId != null) 'channel_id': channelId,
        if (refs != null) 'attachments': refs,
        ...deviceInfo.toWireFields(),
      },
      onEvent: (event) {
        if (event['kind'] == 'interaction') {
          unawaited(_answerInteraction(
            hostPeerId: hostPeerId,
            event: event,
            onInteractionRequest: onInteractionRequest,
          ));
          return;
        }
        if (event['kind'] == 'metadata') {
          final raw = event['metadata'];
          if (raw is Map) onMetadata?.call(Map<String, dynamic>.from(raw));
          return;
        }
        if (event['kind'] == 'thinking') {
          final chunk = event['chunk'] as String? ?? '';
          if (chunk.isNotEmpty) onThinking?.call(chunk);
          return;
        }
        if (event['kind'] == 'chunk') {
          final chunk = event['chunk'] as String? ?? '';
          buffer.write(chunk);
          onStreamChunk?.call(chunk);
        }
      },
    );
    if (done['kind'] == 'queue_dropped') {
      throw const QueuedMessageDiscarded();
    }
    final agentMessageId = (done['agent_message_id'] as String?)?.trim();
    return (
      text: buffer.toString(),
      agentMessageId: agentMessageId == null || agentMessageId.isEmpty
          ? null
          : agentMessageId,
      hostIdle: done['host_idle'] == true,
    );
  }

  /// 向主机要一页消息，或一个条数。本机和远程都从这里进。
  Future<PouchChatReadBody> readChat({
    required String hostPeerId,
    required String op,
    required String channelId,
    int? limit,
    String? beforeCreatedAt,
    String? messageId,
    bool compact = false,
    Duration timeout = _defaultReadTimeout,
  }) async {
    final pouchId = (await PouchSessionStore.readActive())?.pouchId ?? '';
    final done = await _forward(
      hostPeerId: hostPeerId,
      timeout: timeout,
      frame: <String, dynamic>{
        'type': readRequestType,
        if (pouchId.isNotEmpty) 'pouch_id': pouchId,
        'op': op,
        'channel_id': channelId,
        if (limit != null) 'limit': limit,
        if (beforeCreatedAt != null) 'before_created_at': beforeCreatedAt,
        if (messageId != null) 'message_id': messageId,
        if (compact) 'compact': true,
      },
      onEvent: (_) {},
    );
    return PouchChatReadBody.decode(done);
  }

  /// 将频道已读状态同步到主机（合并短时间内的批量已读；离线时持久化待重连补发）。
  void scheduleMarkRead(
    String channelId, {
    String? agentId,
    bool allSessions = false,
  }) {
    final trimmed = channelId.trim();
    final trimmedAgent = agentId?.trim() ?? '';
    if (allSessions && trimmedAgent.isNotEmpty) {
      _pendingReadAllAgentIds.add(trimmedAgent);
    }
    if (trimmed.isNotEmpty &&
        !trimmed.startsWith('gmd_') &&
        !trimmed.startsWith('shed_')) {
      _pendingReadChannelIds.add(trimmed);
      if (trimmedAgent.isNotEmpty) {
        _pendingReadAgentByChannel[trimmed] = trimmedAgent;
      }
    }
    if (_pendingReadChannelIds.isEmpty && _pendingReadAllAgentIds.isEmpty) {
      return;
    }
    _markReadDebounceTimer?.cancel();
    _markReadDebounceTimer = Timer(const Duration(milliseconds: 150), () {
      _markReadDebounceTimer = null;
      unawaited(flushPendingReads());
    });
  }

  /// 立即向主机发送挂起的已读频道列表；离线或发送失败时保留在本地等待下次重连补发。
  Future<void> flushPendingReads([String? explicitHostPeerId]) async {
    if (_flushingReads) return;
    _flushingReads = true;
    try {
      try {
        final prefs = await SharedPreferences.getInstance();
        final saved = prefs.getStringList(_scopedPref(_pendingReadPrefsKey));
        if (saved != null && saved.isNotEmpty) {
          _pendingReadChannelIds.addAll(saved.where((s) => s.isNotEmpty));
        }
        final savedAgents =
            prefs.getStringList(_scopedPref(_pendingReadAllAgentsPrefsKey));
        if (savedAgents != null && savedAgents.isNotEmpty) {
          _pendingReadAllAgentIds.addAll(
            savedAgents.where((s) => s.isNotEmpty),
          );
        }
      } catch (_) {}

      final outboxOpIds = <String>[];
      try {
        final ops =
            await LocalDatabaseService().listPendingOps(kind: 'mark_read');
        for (final row in ops) {
          final opId = row['op_id'] as String? ?? '';
          if (opId.isNotEmpty) outboxOpIds.add(opId);
          final rawPayload = row['payload'] as String? ?? '';
          if (rawPayload.isEmpty) continue;
          final decoded = jsonDecode(rawPayload);
          if (decoded is! Map) continue;
          final cid = (decoded['channel_id'] as String?)?.trim() ?? '';
          final aid = (decoded['agent_id'] as String?)?.trim() ?? '';
          final all = decoded['all_sessions'] == true;
          if (all && aid.isNotEmpty) {
            _pendingReadAllAgentIds.add(aid);
          }
          if (cid.isNotEmpty) {
            _pendingReadChannelIds.add(cid);
            if (aid.isNotEmpty) {
              _pendingReadAgentByChannel[cid] = aid;
            }
          }
        }
      } catch (_) {}

      if (_pendingReadChannelIds.isEmpty && _pendingReadAllAgentIds.isEmpty) {
        return;
      }

      String? hostPeerId = explicitHostPeerId;
      if (hostPeerId == null || hostPeerId.isEmpty) {
        try {
          final route = await currentRoute();
          if (route.runLocal) {
            _pendingReadChannelIds.clear();
            _pendingReadAgentByChannel.clear();
            _pendingReadAllAgentIds.clear();
            await _savePendingReadPrefs(const {}, const {}, const {});
            if (outboxOpIds.isNotEmpty) {
              await LocalDatabaseService().deletePendingOps(outboxOpIds);
            }
            return;
          }
          hostPeerId = route.hostPeerId;
        } catch (_) {
          await _savePendingReadPrefs(
            _pendingReadChannelIds,
            _pendingReadAgentByChannel,
            _pendingReadAllAgentIds,
          );
          return;
        }
      }
      if (hostPeerId == null || hostPeerId.isEmpty) {
        await _savePendingReadPrefs(
          _pendingReadChannelIds,
          _pendingReadAgentByChannel,
          _pendingReadAllAgentIds,
        );
        return;
      }

      final batchChannels = _pendingReadChannelIds.toList();
      final batchAgentByChannel =
          Map<String, String>.from(_pendingReadAgentByChannel);
      final batchAllAgents = _pendingReadAllAgentIds.toList();
      _pendingReadChannelIds.clear();
      _pendingReadAgentByChannel.clear();
      _pendingReadAllAgentIds.clear();

      try {
        final byAgent = <String, List<String>>{};
        for (final cid in batchChannels) {
          final aid = batchAgentByChannel[cid] ?? '';
          byAgent.putIfAbsent(aid, () => <String>[]).add(cid);
        }
        for (final aid in batchAllAgents) {
          byAgent.putIfAbsent(aid, () => <String>[]);
        }
        for (final entry in byAgent.entries) {
          final aid = entry.key;
          final cids = entry.value;
          final markAll = aid.isNotEmpty && batchAllAgents.contains(aid);
          if (cids.isEmpty && !markAll) continue;
          await _forward(
            hostPeerId: hostPeerId,
            frame: <String, dynamic>{
              'type': readRequestType,
              'op': 'mark_read',
              'channel_id': cids.isNotEmpty ? cids.first : aid,
              if (cids.isNotEmpty) 'channel_ids': cids,
              if (aid.isNotEmpty) 'agent_id': aid,
              if (markAll) 'all_sessions': true,
            },
            onEvent: (_) {},
          ).timeout(const Duration(seconds: 6));
        }
        if (outboxOpIds.isNotEmpty) {
          await LocalDatabaseService().deletePendingOps(outboxOpIds);
        }
        await _savePendingReadPrefs(
          _pendingReadChannelIds,
          _pendingReadAgentByChannel,
          _pendingReadAllAgentIds,
        );
      } catch (_) {
        _pendingReadChannelIds.addAll(batchChannels);
        _pendingReadAgentByChannel.addAll(batchAgentByChannel);
        _pendingReadAllAgentIds.addAll(batchAllAgents);
        await _savePendingReadPrefs(
          _pendingReadChannelIds,
          _pendingReadAgentByChannel,
          _pendingReadAllAgentIds,
        );
      }
    } finally {
      _flushingReads = false;
    }
  }

  Future<void> _savePendingReadPrefs(
    Iterable<String> ids,
    Map<String, String> agentByChannel,
    Iterable<String> allAgentIds,
  ) async {
    final list = ids.where((s) => s.isNotEmpty).toSet().toList();
    final agentList = allAgentIds.where((s) => s.isNotEmpty).toSet().toList();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (list.isEmpty) {
        await prefs.remove(_scopedPref(_pendingReadPrefsKey));
      } else {
        await prefs.setStringList(_scopedPref(_pendingReadPrefsKey), list);
      }
      if (agentList.isEmpty) {
        await prefs.remove(_scopedPref(_pendingReadAllAgentsPrefsKey));
      } else {
        await prefs.setStringList(
          _scopedPref(_pendingReadAllAgentsPrefsKey),
          agentList,
        );
      }
    } catch (_) {}
    try {
      final db = LocalDatabaseService();
      for (final cid in list) {
        final aid = agentByChannel[cid] ?? '';
        await db.enqueuePendingOp(
          opId: 'mark_read:ch:$cid',
          kind: 'mark_read',
          targetId: cid,
          payload: <String, dynamic>{
            'channel_id': cid,
            if (aid.isNotEmpty) 'agent_id': aid,
          },
        );
      }
      for (final aid in agentList) {
        await db.enqueuePendingOp(
          opId: 'mark_read:agent:$aid',
          kind: 'mark_read',
          targetId: aid,
          payload: <String, dynamic>{
            'agent_id': aid,
            'all_sessions': true,
          },
        );
      }
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>?> _attachmentRefs({
    required String hostPeerId,
    required List<AttachmentData>? attachments,
    required String agentId,
    required String channelId,
    required String placement,
  }) async {
    if (attachments == null || attachments.isEmpty) return null;
    final refs = <Map<String, dynamic>>[];
    for (final attachment in attachments) {
      if (!attachment.hasBytes) {
        throw StateError('附件没有内容: ${attachment.fileName}');
      }
      if (attachment.exceedsSizeLimit) {
        throw StateError(
          '附件过大（上限 ${AttachmentData.maxSizeBytes ~/ (1024 * 1024)}MB）: '
          '${attachment.fileName}',
        );
      }
      final fileId = await _files.push(
        peerId: hostPeerId,
        attachment: attachment,
        agentId: agentId,
        channelId: channelId,
        placement: placement,
        // 群用这一端选过的会话；hub 路由的单聊把 channelId 当会话 id，
        // 和聊天日志的 `agent:<aid>:session:<channelId>` 落在同一分区。
        // 不带的话主机会退到 agent 私有区，图和会话就分家了。
        sessionId: placement == 'group'
            ? (GroupSessionSelection.of(channelId) ?? '')
            : channelId,
      );
      refs.add(attachment.toPeerRefJson(fileId, stripClientStoreUri: true));
    }
    return refs;
  }

  static Future<void> _answerInteraction({
    required String hostPeerId,
    required Map<String, dynamic> event,
    required Future<Map<String, dynamic>?> Function(
      String agentId,
      String agentName,
      String interactionType,
      Map<String, dynamic> data,
    )? onInteractionRequest,
  }) async {
    Map<String, dynamic>? result;
    try {
      if (onInteractionRequest != null) {
        final raw = event['data'];
        final payload = raw is Map
            ? Map<String, dynamic>.from(raw.cast<String, dynamic>())
            : <String, dynamic>{};
        final interactionId = event['interaction_id'] as String? ?? '';
        final interactionType = event['interaction_type'] as String? ?? '';
        if (hostPeerId.isNotEmpty && interactionId.isNotEmpty) {
          payload['_hub_interaction'] = <String, dynamic>{
            'host_peer_id': hostPeerId,
            'interaction_id': interactionId,
            'interaction_type': interactionType,
            if (event['request_id'] is String) 'turn_id': event['request_id'],
          };
        }
        result = await onInteractionRequest(
          event['agent_id'] as String? ?? '',
          event['agent_name'] as String? ?? '',
          interactionType,
          payload,
        );
      }
    } catch (_) {
      result = null;
    }
    if (result == null || result['_non_blocking'] == true) return;
    // 卡帧带的归属（`ask_ui_for_agent` 写的 channel_id，主机侧已剥 psess_
    // 壳并归一 default）：主机据此挡住别的会话里残留的同 id 卡被误点。
    // 老帧 / 旧主机可能还带壳，这里再归一一次；不带该字段就跳过校验。
    final rawChannel = (event['channel_id'] as String?)?.trim() ?? '';
    final cardChannel = rawChannel.startsWith('psess_')
        ? rawChannel.substring('psess_'.length)
        : rawChannel;
    final payloadFrame = <String, dynamic>{
      'type': interactionResponseType,
      'request_id': event['request_id'],
      'interaction_id': event['interaction_id'],
      'result': result,
      if (cardChannel.isNotEmpty && cardChannel != 'default')
        'channel_id': cardChannel,
    };
    var sent = await instance._sendControlFrame(
      hostPeerId,
      payloadFrame,
      waitForReconnect: const Duration(seconds: 8),
    );
    if (!sent) {
      await Future<void>.delayed(const Duration(seconds: 1));
      sent = await instance._sendControlFrame(
        hostPeerId,
        payloadFrame,
        waitForReconnect: const Duration(seconds: 8),
      );
    }
    if (!sent) {
      LoggerService().warning(
        '交互响应未能送达主机 interactionId=${event['interaction_id']} '
        'requestId=${event['request_id']}',
        tag: 'PouchTurnRelay',
      );
    }
  }

  bool isWatching(String turnId) => _pending.containsKey(turnId);

  /// 这路会话的回合还在主机上跑。跟进的消息可以先交到主机排队。
  bool isWatchingChannel(String channelId) {
    if (channelId.isEmpty) return false;
    for (final pending in _pending.values) {
      if (!pending.completer.isCompleted && pending.channelId == channelId) {
        return true;
      }
    }
    return false;
  }

  /// 同一会话还有回合在跑时，把下一条先放到主机上。
  ///
  /// 返回 true 表示主机只是收下了，还没开始跑。返回 false 表示主机当时
  /// 正好空着，这条已经跑完。
  Future<bool> enqueueDm({
    required String hostPeerId,
    required String requestId,
    required String channelId,
    required String agentId,
    required String Function() content,
    required bool Function() stillQueued,
    required String userId,
    required String userName,
    String? replyToId,
    String? replyQuoteText,
    List<AttachmentData>? attachments,
  }) {
    return _lane(channelId, () async {
      if (!stillQueued()) return true;
      final text = content().trim();
      if (text.isEmpty) return true;
      final refs = await _attachmentRefs(
        hostPeerId: hostPeerId,
        attachments: attachments,
        agentId: agentId,
        channelId: channelId,
        placement: 'dm',
      );
      if (!stillQueued()) return true;
      final deviceInfo = await ClientDeviceInfo.current();
      final pouchId = (await PouchSessionStore.readActive())?.pouchId ?? '';
      final done = await _forward(
        hostPeerId: hostPeerId,
        requestId: requestId,
        channelId: channelId,
        frame: <String, dynamic>{
          'type': dmRequestType,
          if (pouchId.isNotEmpty) 'pouch_id': pouchId,
          'agent_id': agentId,
          'content': text,
          'user_id': userId,
          'user_name': userName,
          'user_message_id': bareMessageId(requestId),
          'channel_id': channelId,
          if (replyToId != null) 'reply_to_id': bareMessageId(replyToId),
          if (replyQuoteText != null) 'reply_quote_text': replyQuoteText,
          if (refs != null) 'attachments': refs,
          ...deviceInfo.toWireFields(),
        },
        onEvent: (_) {},
        completeOn: const {'done', 'queued', 'queue_ok', 'start'},
      );
      return done['kind'] == 'queued';
    });
  }

  /// 群里的下一条，同样先落到主机。
  Future<bool> enqueueGroup({
    required String hostPeerId,
    required String requestId,
    required String channelId,
    required String Function() content,
    required bool Function() stillQueued,
    required String userId,
    required String userName,
    List<String> mentionedAgentIds = const [],
    String? replyToId,
    String? replyQuoteText,
    List<AttachmentData>? attachments,
  }) {
    return _lane(channelId, () async {
      if (!stillQueued()) return true;
      final text = content().trim();
      if (text.isEmpty) return true;
      final refs = await _attachmentRefs(
        hostPeerId: hostPeerId,
        attachments: attachments,
        agentId: 'she-builtin-agent-001',
        channelId: channelId,
        placement: 'group',
      );
      if (!stillQueued()) return true;
      final deviceInfo = await ClientDeviceInfo.current();
      final pouchId = (await PouchSessionStore.readActive())?.pouchId ?? '';
      final groupId = channelId.startsWith('group_') ? channelId : '';
      final sessionId =
          groupId.isEmpty ? null : GroupSessionSelection.of(groupId);
      final done = await _forward(
        hostPeerId: hostPeerId,
        requestId: requestId,
        channelId: channelId,
        frame: groupTurnFrame(
          channelId: channelId,
          content: text,
          userId: userId,
          userName: userName,
          deviceInfo: deviceInfo.toWireFields(),
          pouchId: pouchId,
          groupId: groupId,
          sessionId: sessionId,
          userMessageId: requestId,
          mentionedAgentIds: mentionedAgentIds,
          replyToId: replyToId,
          replyQuoteText: replyQuoteText,
          attachmentRefs: refs,
        ),
        onEvent: (_) {},
        completeOn: const {'done', 'queued', 'queue_ok', 'start'},
      );
      return done['kind'] == 'queued';
    });
  }

  /// 用户删掉一条还没开跑的排队消息：解开正在等主机的那次发送。
  ///
  /// 不在这里发取消帧。调用方先确认主机收下了 `agent_cancel`，再调这个，
  /// 避免帧没送到就把本地等待掐掉、回合后来又跑起来却没人接。
  /// 主机 `session.state` 明确宣告这些 request 已终态（live `done` 丢了）：
  /// 解开还在等 relay `_pending` 的 forwardDm / sendDmTurn Future，让发送路径
  /// 自己完成最终落库与 completion。只认明确宣告的 id，不猜时间。
  /// [ok] 为 false 时（cancelled / error / lost 等）用错误终态收口。
  /// `host_idle` 标记告诉 _relayHostTurn：主机已宣告终态，但 live done 丢了，
  /// 这里没有终稿。不要拿空 content 存一条随机 UUID 的空气泡，正文交给
  /// durable `message.created`（若连它也丢了，恢复票据会补回）。
  /// [terminalReasons] 的 reason 只用于诊断与 deferred 标记，不猜成功/失败：
  /// relay 侧没有「错误终态」的等价 completeError 通道，合成错误同样会写
  /// 一条错误气泡，不如交给主机 durable 事件与恢复票据裁决。
  int settlePendingForHostIdle(Map<String, String> terminalReasons) {
    var settled = 0;
    for (final entry in terminalReasons.entries) {
      final rid = entry.key;
      if (rid.isEmpty) continue;
      final pending = _pending[rid];
      if (pending == null || pending.completer.isCompleted) continue;
      pending.done = <String, dynamic>{
        'kind': 'done',
        'request_id': rid,
        'content': '',
        'host_idle': true,
        'host_idle_reason': entry.value,
        if (entry.value == 'deferred') 'deferred': true,
      };
      _pending.remove(rid);
      pending.completer.complete();
      settled++;
    }
    return settled;
  }

  void discardPending(String requestId) {
    if (requestId.isEmpty) return;
    final pending = _pending[requestId];
    if (pending == null || pending.completer.isCompleted) return;
    pending.done = const {'kind': 'queue_dropped'};
    pending.completer.complete();
  }

  /// 测试 seam：造一个挂在 relay `_pending` 上的在途回合，验证
  /// [settlePendingForHostIdle] 真能把等着的 Future 解开。
  /// 线上不调用；不设 watchdog（单测不跑 30 分钟）。
  @visibleForTesting
  Future<void> debugSeedRelayPending({
    required String requestId,
    void Function(String requestId)? onRequestStarted,
  }) {
    final pending = _PendingTurn(
      (_) {},
      hostPeerId: '',
      channelId: '',
    );
    _pending[requestId] = pending;
    onRequestStarted?.call(requestId);
    return pending.completer.future;
  }

  /// 手机上改了队列：编辑、删除、调顺序、清空。
  ///
  /// 不进回合那条车道。车道要等整轮 `done`，删除会排在正在跑的回合后面，
  /// 点了像没反应。这里把改动直接交给主机，界面以 `session.state` 为准。
  Future<void> mutateQueue({
    required String hostPeerId,
    required String channelId,
    required String op,
    String? itemId,
    String? content,
    int? delta,
  }) async {
    final sent = await PeerConnectionManager.instance.sendControl(
      hostPeerId,
      <String, dynamic>{
        'type': queueRequestType,
        'request_id': _uuid.v4(),
        'op': op,
        'channel_id': channelId,
        if (itemId != null) 'item_id': itemId,
        if (content != null) 'content': content,
        if (delta != null) 'delta': delta,
      },
      waitForReconnect: const Duration(seconds: 6),
    );
    if (!sent) {
      throw StateError('无法把队列改动交给主机');
    }
  }

  /// 主机裁决回执（`session_ack`）：这条请求已被受理，`started` 或 `queued`。
  /// 旧路径等 `pouch_turn_event kind:queued`，主机已不再发那种帧；这里把
  /// 回执转成在途 turn 认得的 kind，避免 `_forward` 一直干等到超时。
  void onSessionAck(Map<String, dynamic> data) {
    final requestId = data['request_id'] as String? ?? '';
    if (!_pending.containsKey(requestId)) return;
    final disposition = data['disposition'] as String? ?? '';
    if (disposition == 'rejected') {
      onEvent(<String, dynamic>{
        'request_id': requestId,
        'kind': 'error',
        'message': data['message'] as String? ?? '主机会话队列已满',
      });
      return;
    }
    // started / queued 都**不** complete：_forward 要等真正的 done。
    // 旧实现把 queued 转成 kind:'queued'，而它在 completeOn 里，会让排队
    // 消息立刻返回空 buffer、落一条空回复。
    final pending = _pending[requestId];
    if (pending != null) {
      pending.heardFromHost = true;
      pending.deliveryProbeTimer?.cancel();
      pending.deliveryProbeTimer = null;
      if (disposition == 'queued') {
        pending.hostQueued = true;
        pending.onProgress?.call();
      } else if (disposition == 'started') {
        pending.hostQueued = false;
        pending.onProgress?.call();
      }
    }
  }

  /// 主机对 `turn_attach_req` 回了 `agent_error (end_reason: lost)`。
  /// 如果这轮之前从未收到主机任何确认（大概率写进半开连接），立刻补发一次或报错，
  /// 避免在 30 分钟 watchdog 里死等；如果主机曾受理过，则收口为 host_idle 交由历史兜底。
  void onAttachError(Map<String, dynamic> data) {
    final attachReqId = data['request_id'] as String? ?? '';
    final turnId = _attachRequests.remove(attachReqId);
    if (turnId == null) return;
    final pending = _pending[turnId];
    if (pending == null || pending.completer.isCompleted) return;
    if (!pending.heardFromHost &&
        pending.resendCount == 0 &&
        pending.outgoingFrame != null) {
      pending.resendCount++;
      unawaited(_resendTurn(turnId, pending));
      return;
    }
    if (pending.heardFromHost) {
      // 主机曾受理，但 LiveTurns 槽已被淘汰（回合早已结束或主机重启）：
      // 用 host_idle 收口，交由 durable message.created / 历史对账补齐。
      pending.done = <String, dynamic>{
        'kind': 'done',
        'request_id': turnId,
        'content': '',
        'host_idle': true,
        'host_idle_reason': 'attach_lost',
      };
      pending.disposeTimers();
      _pending.remove(turnId);
      pending.completer.complete();
      return;
    }
    pending.disposeTimers();
    _pending.remove(turnId);
    pending.completer.completeError(
      StateError(data['message'] as String? ?? '消息未能送达主机，请重新发送'),
    );
  }

  /// 主机队列满 / 限流回 `peer_busy`：对尚未被受理的回合做有限次退避重发，
  /// 次数用尽后立即报错收口，不再静默挂死到 30 分钟超时。
  void onPeerBusy(Map<String, dynamic> data) {
    final requestId = data['request_id'] as String? ?? '';
    if (requestId.isEmpty) return;
    final pending = _pending[requestId];
    if (pending == null || pending.completer.isCompleted || pending.heardFromHost) {
      return;
    }
    final retryAfterMs = (data['retry_after_ms'] as num?)?.toInt() ?? 1000;
    final delayMs = retryAfterMs.clamp(300, 5000);
    if (pending.resendCount < 2 && pending.outgoingFrame != null) {
      pending.resendCount++;
      pending.retryTimer?.cancel();
      pending.retryTimer = Timer(Duration(milliseconds: delayMs), () {
        pending.retryTimer = null;
        if (!pending.completer.isCompleted &&
            identical(_pending[requestId], pending) &&
            !pending.heardFromHost) {
          unawaited(_resendTurn(requestId, pending));
        }
      });
      return;
    }
    pending.disposeTimers();
    _pending.remove(requestId);
    pending.completer.completeError(
      StateError(data['message'] as String? ?? '主机正忙，请稍后重试'),
    );
  }

  Future<void> _resendTurn(String turnId, _PendingTurn pending) async {
    final frame = pending.outgoingFrame;
    if (frame == null || pending.completer.isCompleted) return;
    final sent = await _sendControlFrame(
      pending.hostPeerId,
      frame,
      waitForReconnect: const Duration(seconds: 6),
    );
    if (!identical(_pending[turnId], pending) || pending.completer.isCompleted) {
      return;
    }
    if (!sent) {
      pending.disposeTimers();
      _pending.remove(turnId);
      pending.completer.completeError(StateError('无法把回合交给储物袋主机'));
      return;
    }
    _armDeliveryProbe(turnId, pending);
  }

  /// `session.state` 里 durable 的队列信息：session_ack 是单播直发、可能丢帧，
  /// 用权威队列自愈 hostQueued，避免排队中的回合按 30 分钟被误判失败。
  void noteHostQueue(Iterable<dynamic>? queueItems) {
    if (queueItems == null) return;
    final ids = <String>{
      for (final item in queueItems)
        if (item is Map) (item['request_id'] as String?) ?? '',
    }..remove('');
    for (final entry in _pending.entries) {
      if (!ids.contains(entry.key) || entry.value.hostQueued) continue;
      entry.value.hostQueued = true;
      entry.value.onProgress?.call();
    }
  }

  void onEvent(Map<String, dynamic> data) {
    final requestId = data['request_id'] as String? ?? '';
    final pending = _pending[requestId];
    if (pending == null) return;
    pending.heardFromHost = true;
    pending.deliveryProbeTimer?.cancel();
    pending.deliveryProbeTimer = null;
    final kind = data['kind'] as String? ?? '';
    // 任何回合进度帧（chunk/thinking/tool_*/start/metadata/done）都说明已经
    // 开跑，解除排队标记并重挂 watchdog；只有 error/queued 例外。
    if (kind != 'error' && kind != 'queued') {
      pending.hostQueued = false;
      pending.onProgress?.call();
    }
    if (kind == 'error') {
      pending.disposeTimers();
      _attachRequests.removeWhere((_, id) => id == requestId);
      _pending.remove(requestId);
      final message = data['message'] as String? ?? '主机回合失败';
      if (!pending.completer.isCompleted) {
        pending.completer.completeError(StateError(message));
      }
      return;
    }
    var dispatched = data;
    if (kind == 'chunk') {
      final chunk = data['chunk'] as String? ?? '';
      final offset = data['offset'];
      if (offset is int) {
        final aligned = alignLiveChunk(
          content: chunk,
          offset: offset,
          receivedLength: pending.receivedContentLength,
        );
        if (aligned.gap) {
          unawaited(_reattachTurn(pending.hostPeerId, requestId, pending));
          return;
        }
        final rest = aligned.content;
        if (rest == null || rest.isEmpty) return;
        pending.receivedContentLength += rest.length;
        if (rest != chunk) {
          dispatched = <String, dynamic>{...data, 'chunk': rest};
        }
      } else {
        pending.receivedContentLength += chunk.length;
      }
    }
    pending.onEvent(dispatched);
    if (pending.completeOn.contains(kind)) {
      pending.done = dispatched;
      pending.disposeTimers();
      _attachRequests.removeWhere((_, id) => id == requestId);
      _pending.remove(requestId);
      if (!pending.completer.isCompleted) pending.completer.complete();
    }
  }

  void _armDeliveryProbe(String turnId, _PendingTurn pending) {
    if (!pending.trackLiveTurn) return;
    pending.deliveryProbeTimer?.cancel();
    final delay = debugDeliveryProbeDelay ?? _defaultDeliveryProbeDelay;
    pending.deliveryProbeTimer = Timer(delay, () {
      pending.deliveryProbeTimer = null;
      if (pending.completer.isCompleted ||
          pending.heardFromHost ||
          pending.hostQueued ||
          !identical(_pending[turnId], pending)) {
        return;
      }
      unawaited(_reattachTurn(pending.hostPeerId, turnId, pending));
    });
  }

  Future<T> _lane<T>(String channelId, Future<T> Function() action) {
    final previous = _lanes[channelId] ?? Future<void>.value();
    late final Future<T> result;
    result = previous.then(
      (_) => action(),
      onError: (Object _, StackTrace __) => action(),
    );
    final settled = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    _lanes[channelId] = settled;
    return result.whenComplete(() {
      if (identical(_lanes[channelId], settled)) {
        _lanes.remove(channelId);
      }
    });
  }

  Future<Map<String, dynamic>> _forward({
    required String hostPeerId,
    required Map<String, dynamic> frame,
    required void Function(Map<String, dynamic> event) onEvent,
    String? requestId,
    String? channelId,
    bool trackLiveTurn = false,
    Duration? timeout,
    void Function(String requestId)? onRequestStarted,
    Set<String> completeOn = const {'done', 'queued', 'queue_ok'},
  }) async {
    if (trackLiveTurn) _ensureConnectionListener();
    final id = requestId ?? _uuid.v4();
    // request id 在 relay 内部生成；必须在发帧前回填给调用方的 ActiveTask，
    // 否则主机 idle 精确认领（metadata['request_id']）永远命中不到惜宝
    // relay / forwardDm 这条主链，抽屉 typing 与前台图标会一直挂着。
    onRequestStarted?.call(id);
    frame['request_id'] = id;
    final pending = _PendingTurn(
      onEvent,
      hostPeerId: hostPeerId,
      channelId: channelId ?? '',
      trackLiveTurn: trackLiveTurn,
      outgoingFrame: Map<String, dynamic>.from(frame),
      completeOn: completeOn,
    );
    _pending[id] = pending;
    final sent = await _sendControlFrame(
      hostPeerId,
      frame,
      // 切网后旧连接常先断开，connectivity 监听到稳定要 ~800ms 去抖 + 探活。
      // 用户手速快时等不到，主动重连并等一小会儿再交回合。
      waitForReconnect: const Duration(seconds: 6),
    );
    if (!sent) {
      pending.disposeTimers();
      _pending.remove(id);
      throw StateError('无法把回合交给储物袋主机');
    }
    _armDeliveryProbe(id, pending);
    // 等待 completer：错误回执（queue 满 / 引擎失败）能原样抛给调用方。
    // watchdog 用单调 Timer 收口，进度帧或 hostQueued 变化时经 onProgress
    // 重挂窗口——不用墙钟、不轮询、定时器数量与进度帧数同阶。
    Timer? watchdog;
    void armWatchdog() {
      watchdog?.cancel();
      final limit = timeout ??
          (pending.hostQueued
              ? const Duration(hours: 25)
              : const Duration(minutes: 30));
      watchdog = Timer(limit, () {
        if (pending.completer.isCompleted) return;
        pending.disposeTimers();
        _attachRequests.removeWhere((_, turnId) => turnId == id);
        _pending.remove(id);
        pending.completer.completeError(
          TimeoutException('主机回合超时未收尾', limit),
        );
      });
    }

    pending.onProgress = armWatchdog;
    armWatchdog();
    try {
      await pending.completer.future;
    } finally {
      watchdog?.cancel();
      pending.disposeTimers();
      pending.onProgress = null;
      _attachRequests.removeWhere((_, turnId) => turnId == id);
      _pending.remove(id);
    }
    return pending.done;
  }
}

String _wireType(MessageType type) {
  switch (type) {
    case MessageType.permissionAudit:
      return 'permission_audit';
    case MessageType.text:
    case MessageType.image:
    case MessageType.file:
    case MessageType.audio:
    case MessageType.system:
      return type.name;
  }
}

class PouchChatReadBody {
  const PouchChatReadBody({this.messages = const [], this.count});

  final List<Message> messages;
  final int? count;

  static Map<String, dynamic> encode({
    List<Message> messages = const [],
    int? count,
    bool compact = false,
  }) =>
      <String, dynamic>{
        'kind': 'done',
        if (count != null) 'count': count,
        'messages': [
          for (final message in messages)
            _wireMessage(message, compact: compact),
        ],
      };

  /// 预览帧去掉思考/工具折叠块。它和正文一样大，首屏不靠它。
  static Map<String, dynamic> _wireMessage(
    Message message, {
    required bool compact,
  }) {
    final json = <String, dynamic>{
      ...message.toJson(),
      'type': _wireType(message.type),
      if (message.replyTo != null) 'reply_to': message.replyTo,
    };
    if (!compact) return json;
    final meta = json['metadata'];
    if (meta is! Map ||
        !(meta.containsKey('progress_content') ||
            meta.containsKey('progress_steps'))) {
      return json;
    }
    final copy = Map<String, dynamic>.from(meta);
    copy.remove('progress_content');
    copy.remove('progress_steps');
    json['metadata'] = copy.isEmpty ? null : copy;
    return json;
  }

  static PouchChatReadBody decode(Map<String, dynamic> done) {
    final raw = done['messages'];
    final messages = <Message>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is! Map) continue;
        final json = item.cast<String, dynamic>();
        final base = Message.fromJson(json);
        final reply = json['reply_to'] as String?;
        messages.add(reply == null
            ? base
            : Message(
                id: base.id,
                from: base.from,
                to: base.to,
                channelId: base.channelId,
                type: base.type,
                content: base.content,
                timestampMs: base.timestampMs,
                replyTo: reply,
                metadata: base.metadata,
              ));
      }
    }
    return PouchChatReadBody(
      messages: messages,
      count: (done['count'] as num?)?.toInt(),
    );
  }
}

class PouchInteractionWait {
  PouchInteractionWait._();

  static final _waiting = <String, Completer<Map<String, dynamic>?>>{};

  static Future<Map<String, dynamic>?> wait(String id) {
    final completer = Completer<Map<String, dynamic>?>();
    _waiting[id] = completer;
    return completer.future;
  }

  static void complete(Map<String, dynamic> data) {
    final id = data['interaction_id'] as String? ?? '';
    final completer = _waiting.remove(id);
    if (completer == null || completer.isCompleted) return;
    final result = data['result'];
    completer.complete(
      result is Map ? result.cast<String, dynamic>() : null,
    );
  }
}

class _PendingTurn {
  _PendingTurn(
    this.onEvent, {
    required this.hostPeerId,
    required this.channelId,
    this.trackLiveTurn = false,
    this.outgoingFrame,
    this.completeOn = const {'done', 'queued', 'queue_ok'},
  });

  final void Function(Map<String, dynamic> event) onEvent;
  final String hostPeerId;
  final String channelId;
  final bool trackLiveTurn;
  final Map<String, dynamic>? outgoingFrame;
  final Set<String> completeOn;
  final Completer<void> completer = Completer<void>();
  Map<String, dynamic> done = const {};

  /// 主机已把这条收进会话队列：排队超过 30 分钟是正常情况（上一轮还没
  /// 跑完），超时上限放宽到 25 小时，避免误判失败后主机又照常执行。
  bool hostQueued = false;

  /// 已收到该回合的 UTF-16 正文长度，用于断线重连 `turn_attach_req` 断点续传与去重。
  int receivedContentLength = 0;

  /// 是否已收到过主机针对本回合的任意帧（`session_ack` 或 `pouch_turn_event`）。
  bool heardFromHost = false;

  /// 是否已有 `turn_attach_req` 在途，避免短时间重复发。
  bool reattaching = false;

  /// `peer_busy` / `attach_lost` 自动补发计数。
  int resendCount = 0;

  Timer? deliveryProbeTimer;
  Timer? retryTimer;

  /// 收到进度帧时重挂 watchdog。由 _forward 设置。
  void Function()? onProgress;

  void disposeTimers() {
    deliveryProbeTimer?.cancel();
    deliveryProbeTimer = null;
    retryTimer?.cancel();
    retryTimer = null;
  }
}

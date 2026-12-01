import '../models/message.dart';
import '../services/approval/cli_audit_fold.dart';
import 'streaming_action_confirmation.dart';

/// Result of reconciling in-memory group placeholders with DB rows.
class GroupReconcileResult {
  final List<Message> messages;

  /// Temp streaming ids that were replaced by a DB message id.
  /// Callers should migrate pending Completer keys accordingly.
  final Map<String, String> pendingKeyMigrations;

  const GroupReconcileResult({
    required this.messages,
    required this.pendingKeyMigrations,
  });
}

/// Pure helpers for merging temporary group / DM streaming bubbles with DB rows.
class ChatMessageReconciler {
  ChatMessageReconciler._();

  static bool isGroupTempId(String id) =>
      id.startsWith('group_streaming_') ||
      id.startsWith('wf_streaming_') ||
      id.startsWith('group_peer_approval_') ||
      id.startsWith('temp_user_');

  static bool isDmStreamingId(String id) =>
      id.startsWith('streaming_') || id.startsWith('peer_approval_');

  static bool hasVisibleAgentContent(Message m) {
    if (!m.from.isAgent) return false;
    if (StreamingActionConfirmation.hasPendingCard(m.metadata)) return true;
    if (CliAuditFold.read(m.metadata).isNotEmpty) return true;
    if (m.content.trim().isNotEmpty) return true;
    final progress = m.metadata?['progress_content'];
    return progress is String && progress.trim().isNotEmpty;
  }

  /// 只把「正文 / 思考正文 / 待答卡片」算作可见内容。
  /// 只有 progress_steps / collapsible_title、没有正文的占位由
  /// [mergeDmStreamingPlaceholders] 的 `activeStreamingId` 单独保护：
  /// 回合结束后这类空占位必须能被清掉，不留幽灵「Thinking」气泡。
  static bool hasVisibleTempContent(Message m) {
    if (StreamingActionConfirmation.hasPendingCard(m.metadata)) return true;
    if (CliAuditFold.read(m.metadata).isNotEmpty) return true;
    if (m.content.trim().isNotEmpty) return true;
    final progress = m.metadata?['progress_content'];
    return progress is String && progress.trim().isNotEmpty;
  }

  /// Whether [m] is an in-flight streaming flush row (`status: streaming`).
  static bool isFlushedStreamingPartial(Message m) =>
      m.from.isAgent && m.metadata?['status'] == 'streaming';

  /// 判断 [dbMessages] 中是否已出现 [turnBeganAtMs] 之后、本回合的 flush
  /// 回复行（`status: streaming`）。用于解除「活回合 + 回复已落库」的
  /// streaming defer：回复已通过 flush 旁路落库而终态事件（task.completed
  /// / agent_done）丢失时，直接 merge 让回复渲染——占位折叠进 flush 行，
  /// 后续 chunk 经 repointAnchor 继续应用，不再干等终态事件。
  static bool dbHasTurnReply({
    required List<Message> dbMessages,
    required int? turnBeganAtMs,
  }) {
    final began = turnBeganAtMs;
    if (began == null) return false;
    return dbMessages.any((m) =>
        m.from.isAgent &&
        m.timestampMs >= began &&
        isFlushedStreamingPartial(m));
  }

  /// Fold pending interactive metadata from a temp host onto the DB row that
  /// replaces it. Critical for orphan peer approvals: pass-2 sender matching
  /// would otherwise drop `action_confirmation` when the saved turn message
  /// raced ahead of `agent_approval_req`.
  static Message mergeTempInteractionOntoDb({
    required Message temp,
    required Message dbMsg,
  }) {
    const keys = [
      'action_confirmation',
      'plan_approval',
      'single_select',
      'multi_select',
      'form',
      'file_upload',
    ];
    final tempMeta = temp.metadata;
    if (tempMeta == null || tempMeta.isEmpty) return dbMsg;

    final merged = Map<String, dynamic>.from(dbMsg.metadata ?? {});
    var changed = false;
    for (final key in keys) {
      final tempSection = tempMeta[key];
      if (tempSection is! Map) continue;
      final dbSection = merged[key];
      final dbSelected = dbSection is Map ? dbSection['selected_action_id'] : null;
      final dbOption = dbSection is Map ? dbSection['selected_option_id'] : null;
      final dbOptions = dbSection is Map ? dbSection['selected_option_ids'] : null;
      final alreadyResolved =
          dbSelected != null || dbOption != null || dbOptions != null;
      if (alreadyResolved) continue;
      if (dbSection == null) {
        merged[key] = Map<String, dynamic>.from(tempSection);
        changed = true;
      }
    }
    final tempAudit = tempMeta[CliAuditFold.metadataKey];
    if (tempAudit is List && tempAudit.isNotEmpty) {
      final dbAudit = merged[CliAuditFold.metadataKey];
      final dbLen = dbAudit is List ? dbAudit.length : 0;
      if (tempAudit.length >= dbLen) {
        merged[CliAuditFold.metadataKey] = [
          for (final item in tempAudit)
            if (item is Map) Map<String, dynamic>.from(item),
        ];
        if (tempMeta[CliAuditFold.hostFlag] == true) {
          merged[CliAuditFold.hostFlag] = true;
        }
        changed = true;
      }
    }
    final tempHubIx = tempMeta['hub_interaction'];
    if (tempHubIx is Map && merged['hub_interaction'] == null) {
      merged['hub_interaction'] = Map<String, dynamic>.from(tempHubIx);
      changed = true;
    }
    final tempProgress = tempMeta['progress_content'];
    if (tempProgress is String &&
        tempProgress.trim().isNotEmpty &&
        merged['progress_content'] == null) {
      merged['progress_content'] = tempProgress;
      merged['collapsible'] = false;
      if (tempMeta['collapsible_title'] != null) {
        merged['collapsible_title'] = tempMeta['collapsible_title'];
      }
      merged['auto_collapse'] = tempMeta['auto_collapse'] ?? true;
      final tempSteps = tempMeta['progress_steps'];
      if (tempSteps is List && merged['progress_steps'] == null) {
        merged['progress_steps'] = tempSteps;
      }
      changed = true;
    }
    if (!changed) return dbMsg;

    return Message(
      id: dbMsg.id,
      content: dbMsg.content.trim().isNotEmpty ? dbMsg.content : temp.content,
      timestampMs: dbMsg.timestampMs,
      from: dbMsg.from,
      to: dbMsg.to ?? temp.to,
      type: dbMsg.type,
      replyTo: dbMsg.replyTo ?? temp.replyTo,
      channelId: dbMsg.channelId ?? temp.channelId,
      metadata: merged,
    );
  }

  /// Find a DB / in-memory host bubble to reuse when reattaching a live DM task.
  ///
  /// Prefers [partialMessageId] (the ActiveTask flush row), then the latest
  /// same-agent message still marked `status: streaming`. Returns null when
  /// reattach should create a fresh `streaming_*` placeholder.
  static Message? findReusableDmStreamingHost({
    required List<Message> messages,
    required String agentId,
    String? partialMessageId,
  }) {
    final partialId = partialMessageId;
    if (partialId != null && partialId.isNotEmpty) {
      for (final m in messages) {
        if (m.id == partialId) return m;
      }
    }
    for (var i = messages.length - 1; i >= 0; i--) {
      final m = messages[i];
      if (m.from.id != agentId) continue;
      if (isFlushedStreamingPartial(m)) return m;
    }
    return null;
  }

  /// Merge in-memory DM `streaming_*` placeholders with [dbMessages].
  ///
  /// Keep the placeholder when it still has visible content and no usable DB
  /// agent message exists yet (e.g. peer cancel before answer text).
  ///
  /// When a flushed partial (`status: streaming`) already exists for the same
  /// agent — even if it already has visible text — fold the live temp into
  /// that row so switch-back does not show two near-duplicate bubbles.
  static String _bareMessageId(String id) =>
      id.startsWith('peerhist_') ? id.substring(9) : id;

  /// 活回合推迟整表替换时，库里新到的、还没在屏幕上的普通消息。
  ///
  /// 流式占位、flush 行、正在流式输出的本轮 agent 新行，以及屏幕已有 `temp_user_*`
  /// 乐观气泡对应的本轮用户消息都留给正式 merge，避免和正在显示的气泡叠成两条。
  /// 但早于 [turnBeganAtMs] 的历史 agent 回复必须正常放行上屏，否则进页即发送时
  /// 后台同步下来的历史回复会被拦掉，变成「只有发送的消息、没有历史回复」。
  static List<Message> rowsToSurfaceDuringLiveTurn({
    required List<Message> current,
    required List<Message> dbMessages,
    int? turnBeganAtMs,
  }) {
    final seen = <String>{
      for (final message in current) ...[
        message.id,
        _bareMessageId(message.id),
      ],
    };
    final tempUsers = [
      for (final message in current)
        if (message.id.startsWith('temp_user_')) message,
    ];
    final streamingAgentIds = {
      for (final message in current)
        if (isDmStreamingId(message.id) && message.from.isAgent)
          message.from.id,
    };

    final matchedTempUserIds = <String>{};
    final matchedDbIds = <String>{};
    if (tempUsers.isNotEmpty) {
      // Pass 1: 精确匹配同发送者 + 同内容，一个 temp_user_* 只消费一条落库行，
      // 不会误吞后续排队发出、恰好同文的另一条消息。
      for (final dbMsg in dbMessages) {
        if (seen.contains(dbMsg.id) ||
            seen.contains(_bareMessageId(dbMsg.id))) {
          continue;
        }
        for (final temp in tempUsers) {
          if (matchedTempUserIds.contains(temp.id)) continue;
          if (temp.from.id == dbMsg.from.id &&
              temp.content.trim() == dbMsg.content.trim()) {
            matchedTempUserIds.add(temp.id);
            matchedDbIds.add(dbMsg.id);
            break;
          }
        }
      }
      // Pass 2: 兜底匹配同发送者且时间戳不早于乐观气泡的落库行。
      for (final dbMsg in dbMessages) {
        if (seen.contains(dbMsg.id) ||
            seen.contains(_bareMessageId(dbMsg.id)) ||
            matchedDbIds.contains(dbMsg.id)) {
          continue;
        }
        for (final temp in tempUsers) {
          if (matchedTempUserIds.contains(temp.id)) continue;
          if (temp.from.id == dbMsg.from.id &&
              dbMsg.timestampMs >= temp.timestampMs) {
            matchedTempUserIds.add(temp.id);
            matchedDbIds.add(dbMsg.id);
            break;
          }
        }
      }
    }

    return [
      for (final row in dbMessages)
        if (!seen.contains(row.id) &&
            !seen.contains(_bareMessageId(row.id)) &&
            !matchedDbIds.contains(row.id) &&
            !isFlushedStreamingPartial(row) &&
            !isDmStreamingId(row.id) &&
            !row.id.startsWith('hub-live-') &&
            !(row.from.isAgent &&
                streamingAgentIds.contains(row.from.id) &&
                (turnBeganAtMs == null || row.timestampMs >= turnBeganAtMs)))
          row,
    ];
  }

  static List<Message> mergeDmStreamingPlaceholders({
    required List<Message> current,
    required List<Message> dbMessages,
    String? activeStreamingId,
    bool liveTurnActive = false,
  }) {
    final streamingTemps = current.where((m) => isDmStreamingId(m.id)).toList();
    if (streamingTemps.isEmpty) return dbMessages;

    // 剔除主机在活回合开始时生成的空占位（hub-live-*）——只要内存中已有本轮
    // streaming_* 气泡，留着 hub-live-* 只会让屏幕上多出一个或折叠错目标。
    final streamingAgentIds = {
      for (final temp in streamingTemps)
        if (temp.from.isAgent) temp.from.id,
    };
    final messages = [
      for (final m in dbMessages)
        if (!m.id.startsWith('hub-live-') ||
            !streamingAgentIds.contains(m.from.id))
          m,
    ];

    // repointAnchor 会把 streaming.messageId 改指到落库的 peerhist_* 行，
    // 这时 activeStreamingId 不再是任何 temp 的 id；按时间戳挑本轮最新的
    // temp 保护（不能按列表顺序，幽灵占位可能排在活占位后面），但绝不把
    // 上一轮遗留的旧 temp 一起保活。
    final tempIds = {for (final t in streamingTemps) t.id};
    final idPointsAtTemp =
        activeStreamingId != null && tempIds.contains(activeStreamingId);
    String? fallbackId;
    int? fallbackTs;
    if (liveTurnActive && !idPointsAtTemp) {
      // 严格大于才替换：时间戳打平时保留列表里更靠前的那个（幽灵占位
      // 通常排在活占位后面），避免把后出现的旧占位选成主角。
      for (final temp in streamingTemps) {
        if (fallbackTs == null || temp.timestampMs > fallbackTs) {
          fallbackId = temp.id;
          fallbackTs = temp.timestampMs;
        }
      }
    }

    for (final temp in streamingTemps) {
      final isActiveTemp =
          (activeStreamingId != null && temp.id == activeStreamingId) ||
              (fallbackId != null && temp.id == fallbackId);
      // 当前仍在等待首 token 的活跃流式占位绝不能被提前删掉，否则后续所有
      // onStreamChunk 找不到宿主气泡会被静默丢弃，直到回合结束才整条弹出来。
      // 只有本轮活跃占位允许「只有思考/工具步骤、没有正文」也留着；
      // 其它占位（含上一轮失败留下的）回合结束后必须能被清掉。
      if (!isActiveTemp && !hasVisibleTempContent(temp)) continue;

      final sameSenderDb = messages
          .where((m) => m.from.isAgent && m.from.id == temp.from.id)
          .toList();

      if (sameSenderDb.isEmpty) {
        messages.add(temp);
        continue;
      }

      // Prefer the in-flight flush row (may already contain text); fall back to
      // an empty shell left by a prior reconcile.
      Message? adoptTarget;
      for (final m in sameSenderDb.reversed) {
        if (isFlushedStreamingPartial(m)) {
          adoptTarget = m;
          break;
        }
      }
      if (adoptTarget == null) {
        for (final m in sameSenderDb.reversed) {
          if (!hasVisibleAgentContent(m)) {
            adoptTarget = m;
            break;
          }
        }
      }
      if (adoptTarget == null) {
        // 同发送者已经有更早的完整回复时，不能把这一轮的流式占位丢掉。
        // 只有正文已经和某条落库回复一致时，才说明这一轮已经在库里。
        final saved = sameSenderDb.any((m) =>
            m.content.trim().isNotEmpty &&
            m.content.trim() == temp.content.trim());
        if (!saved) messages.add(temp);
        continue;
      }

      final idx = messages.indexWhere((m) => m.id == adoptTarget!.id);
      if (idx == -1) continue;

      // Live temp is usually ahead of the last flush — prefer it when non-empty.
      final content = temp.content.trim().isNotEmpty
          ? temp.content
          : adoptTarget.content;

      messages[idx] = Message(
        id: adoptTarget.id,
        content: content,
        timestampMs: adoptTarget.timestampMs,
        from: adoptTarget.from,
        to: adoptTarget.to ?? temp.to,
        type: adoptTarget.type,
        replyTo: adoptTarget.replyTo ?? temp.replyTo,
        channelId: adoptTarget.channelId ?? temp.channelId,
        metadata: {
          ...?adoptTarget.metadata,
          ...?temp.metadata,
          'status': adoptTarget.metadata?['status'] ?? 'streaming',
        },
      );
    }

    sortMessagesByTime(messages);
    return messages;
  }

  /// Whether [dbMsg] can fold a live temp from the same sender.
  ///
  /// Must not adopt an older historical bubble — that would erase the
  /// in-flight `group_streaming_*` host and drop subsequent chunks until
  /// the member's final persist. Only a flushed partial or a row created
  /// at/after the temp (same turn) is a valid fold target.
  static bool canAdoptTempOntoDb({
    required Message temp,
    required Message dbMsg,
  }) {
    if (isFlushedStreamingPartial(dbMsg)) return true;
    // Placeholder is created at onAgentStart; this turn's persist is later.
    return dbMsg.timestampMs >= temp.timestampMs;
  }

  /// Reconcile in-memory group temps with [dbMessages].
  ///
  /// Pass 1 matches exact content; pass 2 matches unique sender only when
  /// the DB row is this turn's persist (flush or newer timestamp).
  ///
  /// [liveStreamingIds] is the in-flight `group_streaming_*` / `wf_streaming_*`
  /// set. Empty live temps in that set are kept — a mid-turn DB write
  /// (admin persist, first member done) must not drop a member who has not
  /// produced the first token yet. When null, every current streaming temp
  /// is treated as live.
  static GroupReconcileResult reconcileGroupMessages({
    required List<Message> current,
    required List<Message> dbMessages,
    Set<String>? liveStreamingIds,
  }) {
    final tempMessages = <String, int>{};
    for (int i = 0; i < current.length; i++) {
      final id = current[i].id;
      if (isGroupTempId(id)) tempMessages[id] = i;
    }

    if (tempMessages.isEmpty) {
      return GroupReconcileResult(
        messages: List<Message>.from(dbMessages),
        pendingKeyMigrations: const {},
      );
    }

    final messages = List<Message>.from(current);
    final matchedDbIds = <String>{};
    final usedTempIds = <String>{};
    final pendingKeyMigrations = <String, String>{};

    void adopt(String tempId, Message dbMsg) {
      final idx = tempMessages[tempId]!;
      final tempMsg = messages[idx];
      messages[idx] = mergeTempInteractionOntoDb(temp: tempMsg, dbMsg: dbMsg);
      matchedDbIds.add(dbMsg.id);
      usedTempIds.add(tempId);
      pendingKeyMigrations[tempId] = dbMsg.id;
    }

    // Pass 1: exact content match
    for (final dbMsg in dbMessages) {
      if (matchedDbIds.contains(dbMsg.id)) continue;
      String? matchedTempId;
      for (final entry in tempMessages.entries) {
        if (usedTempIds.contains(entry.key)) continue;
        final tempMsg = messages[entry.value];
        if (tempMsg.from.id == dbMsg.from.id &&
            tempMsg.content.trim() == dbMsg.content.trim()) {
          matchedTempId = entry.key;
          break;
        }
      }
      if (matchedTempId != null) adopt(matchedTempId, dbMsg);
    }

    // Pass 2: unique remaining temp from the same sender
    for (final dbMsg in dbMessages) {
      if (matchedDbIds.contains(dbMsg.id)) continue;
      final candidates = tempMessages.entries
          .where((e) =>
              !usedTempIds.contains(e.key) &&
              messages[e.value].from.id == dbMsg.from.id)
          .toList();
      if (candidates.length == 1) {
        final tempMsg = messages[candidates.first.value];
        if (canAdoptTempOntoDb(temp: tempMsg, dbMsg: dbMsg)) {
          adopt(candidates.first.key, dbMsg);
        }
      }
    }

    final dbSenderIds = dbMessages.map((m) => m.from.id).toSet();
    final liveIds = liveStreamingIds ??
        messages
            .where((m) =>
                m.id.startsWith('group_streaming_') ||
                m.id.startsWith('wf_streaming_'))
            .map((m) => m.id)
            .toSet();
    messages.removeWhere((m) {
      if (!isGroupTempId(m.id)) return false;
      if (usedTempIds.contains(m.id)) return false;
      if (m.id.startsWith('group_streaming_') && liveIds.contains(m.id)) {
        return false;
      }
      if (m.id.startsWith('group_streaming_') &&
          m.content.trim().isNotEmpty &&
          !dbSenderIds.contains(m.from.id)) {
        return false;
      }
      if ((m.id.startsWith('wf_streaming_') ||
              m.id.startsWith('group_peer_approval_')) &&
          !dbSenderIds.contains(m.from.id)) {
        return false;
      }
      if (m.id.startsWith('wf_streaming_') && liveIds.contains(m.id)) {
        return false;
      }
      // Orphan peer approvals that raced past agent_done land on a dedicated
      // host. Keep unresolved cards even when the same agent already has a DB
      // row — otherwise reconcile drops the only review entry and the peer
      // stays blocked.
      if (m.id.startsWith('group_peer_approval_')) {
        final ac = m.metadata?['action_confirmation'];
        if (ac is Map && ac['selected_action_id'] == null) {
          return false;
        }
      }
      return true;
    });

    final existingIds = messages.map((m) => m.id).toSet();
    for (final dbMsg in dbMessages) {
      if (!existingIds.contains(dbMsg.id) && !matchedDbIds.contains(dbMsg.id)) {
        messages.add(dbMsg);
      }
    }

    sortMessagesByTime(messages);
    return GroupReconcileResult(
      messages: messages,
      pendingKeyMigrations: pendingKeyMigrations,
    );
  }

  /// 从抽屉重建 ChatScreen 时，HubEventClient 的内存 live 表可能还没有这个
  /// 回合（进程刚起、chunk 帧是在别的页面期间到的），但 DB 里已经有带
  /// `status: streaming` 的 `hub-live-*` 行。只认内存表会整页空白。
  /// 反过来，没有内存态、也没有 streaming 标记的旧占位不能挂成「正在输入」，
  /// 否则回合早结束了 UI 还在转圈。
  static bool shouldAdoptHubLivePlaceholder({
    required bool mirrorLive,
    required Map<String, dynamic>? metadata,
  }) {
    if (metadata?['finalized'] == true) return false;
    return mirrorLive || metadata?['status'] == 'streaming';
  }
}

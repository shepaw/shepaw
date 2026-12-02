part of 'chat_controller.dart';

// ---------------------------------------------------------------------------
// Messaging / streaming send path
//
// DM + group send, stop, reattach, and in-band interaction host updates.
// Declared as a mixin so [_ChatControllerBase] can keep abstract hooks that
// workflow / loadMessages call, while the bulky implementations live here.
// ---------------------------------------------------------------------------

mixin _MessagingOps on _ChatControllerBase {
  /// 纯附件回合的正文占位：主机靠 `attachments` 与自己的 `[implicit]` 提示
  /// 表达附件，App 靠 `activatedBubbleAttachmentRefs` 渲染引用。绝不能把
  /// `saveAttachment` 写进气泡的 `📷 Image: ... (pouch://...)` 描述当正文：
  /// 那会变成模型看到的 user message、被持久化进聊天历史、还在激活气泡里
  /// 原样显示，且与主机签名的 `attachments[].pouch_uri` 重复。
  String _attachmentTurnContent() => '[附件]';

  void _forgetDiscardedOutgoing(String? messageId) {
    if (messageId == null || messageId.isEmpty) return;
    messages.removeWhere((message) => message.id == messageId);
    messageIdMap.remove(messageId);
    unawaited(() async {
      try {
        await chatService.deleteMessage(messageId);
      } catch (_) {}
    }());
    _notify();
  }

  /// Held from the start of [sendMessage] until the composer is cleared, so a
  /// second tap during the attachment lookup cannot send the same text twice.
  bool _composerSendLocked = false;

  // ---------------------------------------------------------------------------
  // Reattach to background tasks
  // ---------------------------------------------------------------------------

  @override
  void reattachToActiveTask() {
    if (currentChannelId == null) return;

    final activeTask = chatService.getActiveTask(currentChannelId!);
    if (activeTask == null) return;

    // Prefer the flushed partial already loaded from DB so switch-back does
    // not stack a second near-duplicate streaming bubble.
    final reusable = ChatMessageReconciler.findReusableDmStreamingHost(
      messages: messages,
      agentId: activeTask.agentId,
      partialMessageId: activeTask.partialMessageId,
    );
    final hostId = reusable?.id ??
        'streaming_reattach_${DateTime.now().millisecondsSinceEpoch}';

    streaming.begin(hostId, fromId: activeTask.agentId);
    streaming.content = activeTask.accumulatedContent;

    // 复用的占位可能带着上一回合的旧时间戳（flush 行可能几分钟前就落库），
    // 沿用它会让「正在回复」的气泡被排序顶到列表上方——抬到当前最新消息之后。
    int? seedTs;
    if (reusable != null) {
      var maxOther = 0;
      for (final m in messages) {
        if (m.id == reusable.id) continue;
        if (m.timestampMs > maxOther) maxOther = m.timestampMs;
      }
      if (reusable.timestampMs <= maxOther) seedTs = maxOther + 1;
    }
    var seeded = reusable != null
        ? ChatStreamingText.withUpdatedContent(
            reusable,
            streaming.content,
            timestampMs: seedTs,
          )
        : ChatStreamingText.withUpdatedContent(
            ChatStreamingText.placeholder(
              id: hostId,
              from: MessageFrom(
                id: activeTask.agentId,
                type: 'agent',
                name: activeTask.agentName,
              ),
              to: MessageFrom(
                id: activeTask.userId,
                type: 'user',
                name: activeTask.userName,
              ),
              timestampMs: DateTime.now().millisecondsSinceEpoch + 1,
            ),
            streaming.content,
          );
    final liveMeta = activeTask.metadata;
    if (liveMeta != null && liveMeta.isNotEmpty) {
      seeded = ChatStreamingText.withMergedMetadata(seeded, liveMeta);
    }

    isProcessing = true;
    if (reusable != null) {
      final idx = messages.indexWhere((m) => m.id == reusable.id);
      if (idx >= 0) {
        messages[idx] = seeded;
      } else {
        messages.add(seeded);
      }
    } else {
      messages.add(seeded);
    }
    messageIdMap[seeded.id] = seeded;
    _notify();
    _emit(RequestScrollToBottomEvent(force: !isUserScrolledUp));

    acpCancellationToken = ACPCancellationToken();

    chatService.attachTaskUI(
      currentChannelId!,
      onStreamChunk: (chunk) {
        streaming.append(chunk);
        streaming.applyContentTo(messages, messageIdMap);
        scheduleStreamingRebuild();
      },
      onActionConfirmation: _handleStreamingActionConfirmation,
      onMessageMetadata: (metadata) {
        streaming.applyMetadataTo(messages, messageIdMap, metadata);
        scheduleStreamingRebuild();
      },
      // 主机 `agent_done` 帧的兜底：终态清理由 SessionRuntimeMirror 的
      // running→idle 跃迁主导（见 _onSessionRuntimeChanged），这里保证落库
      // 刷新和本地队列排空仍会发生。两条路径都只由主机帧触发，App 不猜终态。
      onTaskFinished: () async {
        await activeTask.waitForSave();
        acpCancellationToken = null;
        streaming.clear();
        isProcessing = false;
        await loadMessages();
        _notify();
      },
    );
  }

  @override
  void reattachToGroupActiveTasks() {
    if (currentChannelId == null) return;

    final activeTasks = chatService.getActiveGroupTasks(currentChannelId!);
    if (activeTasks.isEmpty) return;

    groupTurn.clear();
    final turn = groupTurn;

    for (final entry in activeTasks.entries) {
      final aid = entry.key;
      final task = entry.value;
      final host = ChatStreamingText.findStreamingHost(
        messages,
        fromId: aid,
        group: true,
      );
      final sid = host?.id ??
          (task.partialMessageId != null &&
                  messageIdMap.containsKey(task.partialMessageId)
              ? task.partialMessageId!
              : GroupInteractionPlanner.groupStreamingId(aid));
      turn.begin(aid, sid, initialContent: task.accumulatedContent);

      isProcessing = true;
      respondingAgentNames.add(task.agentName);
      groupStreamingMessageIds.add(sid);

      if (host != null || messageIdMap.containsKey(sid)) {
        ChatGroupStreamingTracker.applyContentById(
          sid,
          task.accumulatedContent.isNotEmpty
              ? task.accumulatedContent
              : (messageIdMap[sid]?.content ?? ''),
          messages,
          messageIdMap,
        );
        final liveMeta = task.metadata;
        if (liveMeta != null && liveMeta.isNotEmpty) {
          final existingMsg = messageIdMap[sid];
          if (existingMsg != null) {
            final idx = messages.indexWhere((m) => m.id == sid);
            final merged = ChatStreamingText.withMergedMetadata(
              existingMsg,
              liveMeta,
            );
            if (idx >= 0) messages[idx] = merged;
            messageIdMap[sid] = merged;
          }
        }
        continue;
      }

      var streamingMessage = ChatStreamingText.withUpdatedContent(
        ChatStreamingText.placeholder(
          id: sid,
          from: MessageFrom(id: aid, type: 'agent', name: task.agentName),
          timestampMs: DateTime.now().millisecondsSinceEpoch + 1,
        ),
        task.accumulatedContent,
      );
      final liveMeta = task.metadata;
      if (liveMeta != null && liveMeta.isNotEmpty) {
        streamingMessage =
            ChatStreamingText.withMergedMetadata(streamingMessage, liveMeta);
      }
      messages.add(streamingMessage);
      messageIdMap[streamingMessage.id] = streamingMessage;
    }
    _notify();
    _emit(RequestScrollToBottomEvent(force: !isUserScrolledUp));

    chatService.attachGroupTaskUI(
      currentChannelId!,
      onStreamChunk: (aid, agentNameVal, chunk) {
        if (turn.appendAndApply(aid, chunk, messages, messageIdMap) == null) {
          return;
        }
        scheduleStreamingRebuild();
      },
      onMessageMetadata: (aid, agentNameVal, metadata) {
        if (turn.applyMetadata(aid, metadata, messages, messageIdMap) == null) {
          return;
        }
        scheduleStreamingRebuild();
      },
      onTaskFinished: (aid, agentNameVal) {
        final sid = turn.finish(aid);
        if (sid != null) groupStreamingMessageIds.remove(sid);
        respondingAgentNames.remove(agentNameVal);
        _notify();

        if (turn.isEmpty) {
          reconcileGroupMessages().then((_) {
            final cid = currentChannelId;
            if (cid != null && chatService.isGroupChannelOrchestrating(cid)) {
              // This member finished; the group loop is still dispatching.
              _syncGroupStreamingHostsFromActiveTasks();
              return;
            }
            isProcessing = false;
            respondingAgentNames.clear();
            groupStreamingMessageIds.clear();
            _notify();
          });
        }
      },
    );
  }

  /// After mid-turn reconcile (or CLI approval), create hosts for group
  /// members that started while the UI was parked on the previous bubble.
  @override
  void _syncGroupStreamingHostsFromActiveTasks() {
    if (!isGroupMode || currentChannelId == null) return;
    final activeTasks = chatService.getActiveGroupTasks(currentChannelId!);
    if (activeTasks.isEmpty) return;

    var added = false;
    for (final entry in activeTasks.entries) {
      final aid = entry.key;
      final task = entry.value;
      final existingSid = groupTurn.idFor(aid);
      if (existingSid != null && messageIdMap.containsKey(existingSid)) {
        continue;
      }
      final host = ChatStreamingText.findStreamingHost(
        messages,
        fromId: aid,
        group: true,
      );
      final sid = host?.id ??
          (task.partialMessageId != null &&
                  messageIdMap.containsKey(task.partialMessageId)
              ? task.partialMessageId!
              : GroupInteractionPlanner.groupStreamingId(aid));
      groupTurn.begin(aid, sid, initialContent: task.accumulatedContent);
      groupStreamingMessageIds.add(sid);
      respondingAgentNames.add(task.agentName);
      if (host == null && !messageIdMap.containsKey(sid)) {
        var streamingMessage = ChatStreamingText.withUpdatedContent(
          ChatStreamingText.placeholder(
            id: sid,
            from: MessageFrom(id: aid, type: 'agent', name: task.agentName),
            timestampMs: DateTime.now().millisecondsSinceEpoch + 1,
          ),
          task.accumulatedContent,
        );
        final liveMeta = task.metadata;
        if (liveMeta != null && liveMeta.isNotEmpty) {
          streamingMessage =
              ChatStreamingText.withMergedMetadata(streamingMessage, liveMeta);
        }
        messages.add(streamingMessage);
        messageIdMap[streamingMessage.id] = streamingMessage;
        added = true;
      }
    }

    // Original send callbacks are gone (isProcessing already false) but
    // ChatService is still orchestrating — bind live chunk hooks.
    if (!isProcessing) {
      isProcessing = true;
      reattachToGroupActiveTasks();
      return;
    }
    if (added) {
      _notify();
      _emit(RequestScrollToBottomEvent(force: !isUserScrolledUp));
    }
  }

  /// Re-emit a GroupInteractionRequestEvent for any pending plan_approval
  /// that survived a channel switch. Called from loadMessages() so the UI
  /// can re-render the approve/reject card after navigating back.
  @override
  void _reattachPendingPlanApproval() {
    if (currentChannelId == null) return;
    final pendingApproval =
        chatService.getPendingPlanApproval(currentChannelId!);
    if (pendingApproval == null) return;

    final msgId = pendingApproval.messageId;
    if (msgId.isEmpty || !messageIdMap.containsKey(msgId)) return;

    // Re-emit the event so the UI shows the interactive card again.
    _emit(GroupInteractionRequestEvent(
      agentId: pendingApproval.agentId,
      agentName: pendingApproval.agentName,
      interactionType: 'plan_approval',
      data: Map<String, dynamic>.from(pendingApproval.planData),
      groupStreamingMessageId: msgId,
    ));
  }

  // ---------------------------------------------------------------------------
  // Sending messages
  // ---------------------------------------------------------------------------

  /// 用户回答了一张已经转入回合外等待的提问。
  ///
  /// 旧回合已经结束，主机不会把答案送回那个工具调用；用正常的发送路径开
  /// 新的一轮，流式、排队、落库和停止按钮全部复用。
  @override
  Future<void> sendDeferredFormFollowUp(
    String content, {
    Object? instructionName,
  }) =>
      sendMessage(
        content: content,
        pendingAttachments: <PendingAttachment>[],
        clearMessageController: () {},
        instructionName: instructionName,
      );

  Future<void> sendMessage({
    required String content,
    required List<PendingAttachment> pendingAttachments,
    required VoidCallback clearMessageController,
    String? replyToId,

    /// 引用回复时选中的部分文字（可选）；为空表示引用整条消息。
    String? replyQuoteText,
    List<MentionEntry> mentions = const [],

    /// 指令集预填标记：发送指令时携带指令标题，写入消息 metadata，
    /// 气泡只展示标题、完整内容作为隐式消息投递给 agent。
    Object? instructionName,

    /// 保留输入框的引用回复状态。
    ///
    /// 指令是一键直接发送的独立动作，不该顺手把用户正在引用的消息带出去，
    /// 也不该清掉用户还没发的那条回复。
    bool preserveReplyState = false,
  }) async {
    if (isViewingGroupBoundMemberSession) {
      _emit(ShowSnackBarEvent('chat_groupBoundInputDisabled'));
      return;
    }

    final hasPendingAttachments = pendingAttachments.isNotEmpty;
    LoggerService().debug('User sending message', tag: 'ChatController');

    final early = ChatSendPlanner.decide(
      content: content,
      hasAttachments: hasPendingAttachments,
      isGroupMode: isGroupMode,
      hasAgent: agentId != null,
    );
    if (early == ChatSendDisposition.empty) return;
    if (early == ChatSendDisposition.noAgent) {
      _emit(ShowSnackBarEvent('chat_noAgentSelected'));
      return;
    }

    if (_composerSendLocked) return;
    _composerSendLocked = true;
    late final List<PendingAttachment> attachmentsToSend;
    try {
      if (!isGroupMode && agentId != null && hasPendingAttachments) {
        final agent = await localDatabaseService.getRemoteAgentById(agentId!);
        if (agent != null) {
          final validation = ChatAttachmentValidator.validatePendingForAgent(
            agent,
            pendingAttachments,
          );
          if (!validation.ok) {
            _emit(ShowSnackBarEvent(validation.errorKey!));
            return;
          }
        }
      }

      attachmentsToSend = List<PendingAttachment>.from(pendingAttachments);
      pendingAttachments.clear();
      clearMessageController();
    } finally {
      _composerSendLocked = false;
    }

    // Capture reply state
    final capturedReplyToId =
        preserveReplyState ? null : (replyToId ?? replyingToMessage?.id);
    final capturedReplyQuoteText =
        preserveReplyState ? null : (replyQuoteText ?? this.replyQuoteText);
    if (!preserveReplyState) cancelReply();

    // 附件要上传并拿 pouch_uri，这一步发生在 ChatSendPlanner.decide 之前。
    // 「是否排队」必须在上传前用同一套信号算一次并贯穿整条发送路径：否则附件
    // 气泡已经插进聊天流、正文却被判成排队，或反过来。这里用的是发送当下的
    // 主机镜像 + 本机在途状态（与 ChatSendPlanner.deferTurnUi 完全同口径），
    // 不依赖上传耗时后的二次猜测。
    final runtimeState = sessionState?.value;
    final earlyDeferUi = ChatSendPlanner.deferTurnUi(
      hostRunning: runtimeState?.isRunning ?? false,
      localProcessing: isProcessing,
      localStreaming: streaming.isActive,
      hasInflightTurn: PeerAgentClientService.instance
          .hasInflightForChannel(currentChannelId ?? ''),
      hostQueueNonEmpty: runtimeState?.queue.isNotEmpty ?? false,
    );

    // 上传期间可能切频道：这次发送的身份快照必须在 await 之前固定。尤其
    // `isGroupMode` 现在决定纯附件走哪条路由，晚读会拿 B 的身份把 A 的附件
    // 发给 DM 并解引用 `agentId!`。
    final sendChannelId = currentChannelId;
    final sendIsGroupMode = isGroupMode;
    final sendAgentId = agentId;
    final sendParentGroupId = sendIsGroupMode
        ? (groupChannel?.groupFamilyId ?? currentChannelId)
        : null;

    // 群聊纯附件由 processGroupMessage 的那一条用户气泡承载引用：不能再
    // 提前插一份附件气泡，否则内存里两条气泡、本地 / 主机各留一行用户记录。
    // 非排队 DM 纯附件仍走旧的 sendAttachmentToAgent，气泡必须照旧上屏。
    final pureAttachment = content.trim().isEmpty;
    final deferChatInsert = earlyDeferUi || (sendIsGroupMode && pureAttachment);
    var attachmentRejectionNotified = false;
    final persisted = await attachmentCoordinator.persistPending(
      pending: attachmentsToSend,
      channelId: sendChannelId ?? '',
      userId: getUserId(),
      userName: getUserName(),
      agentId: sendAgentId ?? '',
      channelType: sendIsGroupMode ? 'group' : null,
      parentGroupId: sendParentGroupId,
      deferChatInsert: deferChatInsert,
      deleteSavedMessage: (messageId) => chatService.deleteMessage(messageId),
      onMessageSaved: (message) {
        // 上传途中切了频道：A 的附件气泡不能挂进 B 的聊天流。
        if (currentChannelId != sendChannelId) return;
        messages.add(message);
        messageIdMap[message.id] = message;
        _notify();
        _emit(RequestScrollToBottomEvent(force: true));
      },
      onAttachmentRejected: (reason) {
        if (attachmentRejectionNotified) return;
        attachmentRejectionNotified = true;
        // 语义化 key：由聊天页按当前 locale 解析，超限与构建失败分开提示。
        _emit(ShowSnackBarEvent(
          reason == 'oversize'
              ? 'chat_queueAttachmentTooLarge'
              : 'chat_queueAttachmentBuildFailed',
        ));
      },
    );
    final savedAttachmentMessages = persisted.messages;
    final attachmentDataList = persisted.data;
    final hasAttachments = attachmentDataList.isNotEmpty;

    /// 撤回这次 persistPending 已经上屏 / 落库的附件：气泡同步撤，SQLite 行
    /// 异步删。拒收 Toast 已经由 onAttachmentRejected 弹过，这里不重复提示。
    void withdrawPersistedAttachmentUi() {
      for (final message in savedAttachmentMessages) {
        _forgetDiscardedOutgoing(message.id);
        unawaited(() async {
          try {
            await chatService.deleteMessage(message.id);
          } catch (_) {}
        }());
      }
    }

    // 上传期间切频道：不把 A 的回合发给 B，也不在 B 里留 A 的附件行。
    if (currentChannelId != sendChannelId) {
      withdrawPersistedAttachmentUi();
      return;
    }

    // 「这条立刻发还是排队」由主机 SessionRuntime 裁决，App 一律把消息交出去。
    // 旧代码用本地 isProcessing + 静默秒数猜上一轮有没有结束，正是气泡提前
    // 停下、新消息又被主机判成排队的根源。
    var disposition = ChatSendPlanner.decide(
      content: content,
      hasAttachments: hasAttachments,
      isGroupMode: sendIsGroupMode,
      hasAgent: sendAgentId != null,
    );

    switch (disposition) {
      case ChatSendDisposition.empty:
      case ChatSendDisposition.noAgent:
        // 附件全被拒收时 persistPending 已经补了气泡 / DB 行，而这里没有
        // 任何回合会接管它们：必须撤回，否则聊天里挂一条永不投递的孤儿。
        if (persisted.rejectedCount > 0 && !hasAttachments) {
          withdrawPersistedAttachmentUi();
        }
        return;
      case ChatSendDisposition.attachmentsOnly:
        // 纯附件也要交给主机 SessionRuntime 裁决：合成一条短占位正文，与文本
        // 回合共用 deferredTurn / onHostQueued 路径。逐条 sendAttachmentToAgent
        // 会抢上一轮的 streaming 锚点；群聊更是一条都不发，附件气泡和 DB 行
        // 却已经插好，成了永不投递的孤儿。
        if (earlyDeferUi || sendIsGroupMode) {
          final attachmentContent = _attachmentTurnContent();
          if (sendIsGroupMode) {
            await processGroupMessage(
              attachmentContent,
              replyToId: capturedReplyToId,
              replyQuoteText: capturedReplyQuoteText,
              attachments: hasAttachments ? attachmentDataList : null,
              attachmentMessages:
                  hasAttachments ? savedAttachmentMessages : null,
              mentions: mentions,
              instructionName: instructionName,
              deferredTurn: earlyDeferUi,
            );
          } else {
            await processMessage(
              attachmentContent,
              replyToId: capturedReplyToId,
              replyQuoteText: capturedReplyQuoteText,
              attachments: hasAttachments ? attachmentDataList : null,
              attachmentMessages:
                  hasAttachments ? savedAttachmentMessages : null,
              instructionName: instructionName,
              deferredTurn: earlyDeferUi,
            );
          }
          return;
        }
        // 非排队 DM 保留旧的逐条发送：此时没有上一轮在跑，不存在抢锚点问题。
        for (final msg in savedAttachmentMessages) {
          await sendAttachmentToAgent(msg);
        }
        return;
      case ChatSendDisposition.queueText:
        // 防御性分支：主机是唯一裁决者，正常路径不该再命中这里。真到了也
        // 一律直接交出去，绝不往本机塞第二份待发列表。排队时附件不能再用
        // 旧逐条发送路径重复开一个回合，统一随正文帧交给主机。
        if (!earlyDeferUi && hasAttachments && !sendIsGroupMode) {
          for (final msg in savedAttachmentMessages) {
            await sendAttachmentToAgent(msg);
          }
        }
        await processMessage(
          content,
          replyToId: capturedReplyToId,
          replyQuoteText: capturedReplyQuoteText,
          attachments: hasAttachments ? attachmentDataList : null,
          attachmentMessages: hasAttachments ? savedAttachmentMessages : null,
          instructionName: instructionName,
          deferredTurn: earlyDeferUi,
        );
        return;
      case ChatSendDisposition.sendGroup:
        LoggerService().debug(
          'sendMessage -> processGroupMessage (isGroupMode=true, '
          'groupAgents=${groupAgents.length}, adminId=$groupAdminAgentId)',
          tag: 'ChatController',
        );
        await processGroupMessage(
          content,
          replyToId: capturedReplyToId,
          replyQuoteText: capturedReplyQuoteText,
          attachments: hasAttachments ? attachmentDataList : null,
          attachmentMessages:
              hasAttachments ? savedAttachmentMessages : null,
          mentions: mentions,
          instructionName: instructionName,
          deferredTurn: earlyDeferUi,
        );
        return;
      case ChatSendDisposition.sendDm:
        await processMessage(
          content,
          replyToId: capturedReplyToId,
          replyQuoteText: capturedReplyQuoteText,
          attachments: hasAttachments ? attachmentDataList : null,
          attachmentMessages: hasAttachments ? savedAttachmentMessages : null,
          instructionName: instructionName,
          deferredTurn: earlyDeferUi,
        );
        return;
    }
  }

  /// Stop only the current message being streamed, but leave the queue intact
  /// so that the next queued message can be processed.
  void stopCurrentMessageOnly() {
    LoggerService().debug('Stopping current message only (queue preserved)',
        tag: 'ChatController');

    if (streamingMessageId != null) {
      final stoppedId = streamingMessageId!;
      final idx = messages.indexWhere((m) => m.id == stoppedId);
      if (idx != -1) {
        final current = messages[idx];
        final updated = ChatStreamingText.markMessageStopped(
          current,
          contentOverride: streamingContent,
        );
        messages[idx] = updated;
        messageIdMap[current.id] = updated;
      }
      streaming.clear();
      _notify();
    }

    if (currentChannelId != null) {
      unawaited(chatService.cancelActiveDmTask(
        currentChannelId!,
        contentOverride: streamingContent.isNotEmpty ? streamingContent : null,
        sessionKey: sessionRuntimeKey,
        runtimeTurnId: currentChannelRuntimeTurnId,
      ));
    }

    acpCancellationToken?.cancel();
    // 不碰主机队列：后续排队消息由 SessionRuntime 自己出队。
    isProcessing = false;
    _notify();
  }

  /// 群聊：只停止 [messageId] 对应单个 agent 的流式回合，其他 agent 继续。
  /// 队列决策推迟到最后一条在途消息结束：停止的恰是最后一条 → 倒回输入框；
  /// 否则队列不动，剩余 agent 自然结束后由既有路径排空。
  void stopGroupAgentMessage(String messageId) {
    if (!groupStreamingMessageIds.contains(messageId)) return;

    final existing = messageIdMap[messageId];
    if (existing == null) return;

    // —— 普通群 agent 回合：只停这一个 agent ——
    final agentId = existing.from.id;
    final idx = messages.indexOf(existing);
    if (idx != -1) {
      final updated = ChatStreamingText.markMessageStopped(messages[idx]);
      messages[idx] = updated;
      messageIdMap[updated.id] = updated;
    }
    groupStreamingMessageIds.remove(messageId);
    respondingAgentNames.remove(existing.from.name);

    // 完成该 agent 挂起的交互 Completer，避免取消后悬空。
    for (final key in pendingGroupInteractions.keys.toList()) {
      final e = pendingGroupInteractions[key]!;
      if (e.agentId == agentId && !e.result.isCompleted) {
        e.result.complete(null);
        pendingGroupInteractions.remove(key);
      }
    }

    // 只取消这一个 agent 的底层传输，不碰共享 token（否则会停掉全体）。
    final channelId = currentChannelId;
    if (channelId != null) {
      chatService.cancelGroupAgentTask(channelId, agentId);
    }

    // 队列决策：若已无任何在途消息（含尚未 start 流式的任务），说明停掉的
    // 正是最后一条 → 倒回输入框；否则队列不动，等剩余 agent 自然结束排空。
    final hasOtherInFlight = channelId != null &&
        chatService.getActiveGroupTasks(channelId).isNotEmpty;
    final wasLast = groupStreamingMessageIds.isEmpty && !hasOtherInFlight;
    if (wasLast) {
      _restoreQueueToComposer();
      isProcessing = false;
    }
    _notify();
  }

  void stopStreaming() {
    LoggerService().debug('Stopping streaming', tag: 'ChatController');
    // Defensive: UI routes this to DM mode today, but cancelling the shared
    // token without superseding the group epoch would revive the overlap bug.
    groupTurnGate.invalidate();

    if (streamingMessageId != null) {
      final stoppedId = streamingMessageId!;
      final idx = messages.indexWhere((m) => m.id == stoppedId);
      if (idx != -1) {
        final current = messages[idx];
        final updated = ChatStreamingText.markMessageStopped(
          current,
          contentOverride: streamingContent,
        );
        messages[idx] = updated;
        messageIdMap[current.id] = updated;
      }
      streaming.clear();
      _notify();
    }

    if (currentChannelId != null) {
      unawaited(chatService.cancelActiveDmTask(
        currentChannelId!,
        contentOverride: streamingContent.isNotEmpty ? streamingContent : null,
        sessionKey: sessionRuntimeKey,
        runtimeTurnId: currentChannelRuntimeTurnId,
      ));
    }

    acpCancellationToken?.cancel();
    _cancelCliApprovalsForCurrentChannel();

    // 手动停止：把队列内容倒回输入框，由用户决定是否重发（队列清空）。
    // 队列为空时 _restoreQueueToComposer 直接返回，不影响输入框。
    _restoreQueueToComposer();
    isProcessing = false;
    _notify();
  }

  void stopGroupStreaming() {
    LoggerService().debug('Stopping group streaming', tag: 'ChatController');
    groupTurnGate.invalidate();

    // Mark all active group streaming messages with [Stopped]
    for (final sid in groupStreamingMessageIds) {
      final existing = messageIdMap[sid];
      if (existing != null) {
        final idx = messages.indexOf(existing);
        if (idx != -1) {
          final updated = ChatStreamingText.markMessageStopped(messages[idx]);
          messages[idx] = updated;
          messageIdMap[updated.id] = updated;
        }
      }
    }

    // Cancel the cancellation token to stop all active agent tasks
    acpCancellationToken?.cancel();

    // Force-complete all group tasks in ChatService so typing indicators
    // are cleared and reattach won't resume cancelled tasks.
    if (currentChannelId != null) {
      chatService.cancelActiveGroupTasks(currentChannelId!);
    }

    // Cancel any pending plan_approval so the orchestration loop terminates.
    if (currentChannelId != null) {
      chatService.cancelPlanApproval(currentChannelId!);
    }
    _cancelCliApprovalsForCurrentChannel();

    // Complete all pending group interaction Completers with null.
    // Note: plan_approval is no longer tracked here — its Completer is in
    // ChatService._pendingPlanApprovals and was cancelled above.
    for (final e in pendingGroupInteractions.values) {
      if (!e.result.isCompleted) e.result.complete(null);
    }
    pendingGroupInteractions.clear();

    // Reset group streaming state
    respondingAgentNames.clear();
    groupStreamingMessageIds.clear();
    groupTurn.clear();
    // 手动停止：把队列内容倒回输入框，由用户决定是否重发（队列清空）。
    _restoreQueueToComposer();
    isProcessing = false;
    _notify();
  }

  // 「正文停了一会儿、没有工具、没有审批」曾经被用来强行结束在途回合、
  // 放行下一条。现在回合终态只由主机宣布，这几个本地猜测已全部删除：
  // App 不再有权 `_finishPending`。

  // 本地入队 / 主机托管排队已删除：消息一律直接发出，由主机
  // SessionRuntime 裁决 started / queued；ChatQueuePanel 只镜像 mirror.queue。

  // 本地排空循环（processNextInQueue）已删除：队列由主机 SessionRuntime
  // 自己出队，App 不再从本地列表逐条派发。

  /// 流式占位贴在对应的用户消息后面，再按时间稳定排序。
  void _placeStreamingBubble(Message user, Message streaming) {
    DmSendTurnPlanner.placeStreamingAfterUser(
      messages: messages,
      user: user,
      streaming: streaming,
    );
    messageIdMap[streaming.id] = streaming;
    sortMessagesByTime(messages);
  }

  // ---------------------------------------------------------------------------
  // Process DM message
  // ---------------------------------------------------------------------------

  @override
  Future<void> processMessage(String content,
      {String? replyToId,
      String? replyQuoteText,
      List<AttachmentData>? attachments,
      List<Message>? attachmentMessages,
      Object? instructionName,
      bool? deferredTurn}) async {
    final userId = getUserId();
    final userName = getUserName();
    // 排队回合可能几分钟后才开跑，期间用户会切会话；激活 ActiveTask 必须用
    // 发送时的频道，不能用当时的 currentChannelId。
    final sendChannelId = currentChannelId;

    // 「上一轮还在跑」不再拦截发送：主机 SessionRuntime 会把这条排进队列。
    // 这里只决定本机 UI 何时接管 —— 排队回合共用的 streaming / isProcessing /
    // ActiveTask 仍属于上一轮，不能现在就抢过来。
    // 主机事后回 queued 时要改成「先别占流式 UI」，所以不是 final。
    final runtimeState = sessionState?.value;
    var deferUi = deferredTurn ??
        ChatSendPlanner.deferTurnUi(
          hostRunning: runtimeState?.isRunning ?? false,
          localProcessing: isProcessing,
          localStreaming: streaming.isActive,
          hasInflightTurn: PeerAgentClientService.instance
              .hasInflightForChannel(currentChannelId ?? ''),
          // 主机队列非空时这一条必然排在队尾：排队期零气泡，不抢上一轮 UI。
          hostQueueNonEmpty: runtimeState?.queue.isNotEmpty ?? false,
        );
    // 发送当下的判定：排队回合没等到自己开跑就收尾时，一份共用状态都不能碰。
    final initiallyDeferred = deferUi;
    // 主机快照水位：用于识别「App 以为在排队、主机其实已开跑且没有这份
    // 排队快照」的成功路径，及时收掉 0ms 横幅，而不是等 8s TTL。
    final hostQueueRevisionAtSend = sessionState?.value.revision ?? 0;
    // 竞态 queued 时把 isProcessing / token 交还给上一轮，而不是一律清掉：
    // 主机说排队往往正因为上一轮还在跑。
    final prevProcessing = isProcessing;
    final prevToken = acpCancellationToken;
    // 每条回合自带取消令牌，排队期间不覆盖正在跑那一轮的 token。
    final turnToken = ACPCancellationToken();
    var myEpoch = deferUi ? 0 : ++_dmTurnEpoch;
    // 排队回合是否已经接管 UI。声明在 try 外，finally 才能判断共用状态
    // 是不是我们的；没接管就一个字段都不能碰。
    var uiActivated = false;
    if (!deferUi) {
      isProcessing = true;
      acpCancellationToken = turnToken;
    }
    _notify();

    lastUserQuestion = content;

    // Set to true when the agent supports async-confirmation: the task lives
    // on past this method's return, and the finally block must NOT clear
    // `streamingMessageId` / `isProcessing` — those belong to the task's
    // onTaskFinished callback, which fires later when task.completed arrives.
    bool awaitingAsyncTask = false;
    // 发送失败标记：失败时保留 backlog 并暂停自动排空（由用户手动恢复），
    // 避免一条失败后级联自动发送下一条。排队回合在未开跑前失败也不能碰
    // 上一轮的共用状态（见 finally 里的 ownsTurnUi）。
    bool sendFailed = false;
    String? outgoingUserMessageId;
    String? outgoingStreamingId;

    // 主机出队会先弹出 item 再广播 `session.state(running, queue=[])`，
    // 所以「最新编辑正文」必须在条目还在队列里时缓存。监听只属于这一回合，
    // finally 里必须摘掉。
    final sendQueueSessionKey = _queueSessionKey ?? '';
    String cachedTurnContent = content;
    VoidCallback? stopQueuedContentWatch;
    VoidCallback? stopHostStartWatch;
    // `streaming.begin(Q.id)` 会顶掉上一轮的锚点：撤回时原样交还，否则
    // P 的下一片 chunk 会在空锚点上造出幽灵「...」气泡。
    final previousStreamingAnchor =
        DmSendTurnPlanner.snapshotStreamingAnchor(streaming);
    // 0ms 乐观排队项的 opId：主机拒收 / 发送失败 / 被丢弃时精准收口，
    // 不能让 8s Timer 独自兜底（幽灵横幅 + 立刻重发重复一条）。
    String? optimisticQueueOpId;
    var optimisticQueueSettled = false;

    void settleOptimisticQueueItem() {
      if (optimisticQueueSettled || optimisticQueueOpId == null) return;
      optimisticQueueSettled = true;
      _settleQueueMutation(optimisticQueueOpId, success: false);
    }

    /// 主机权威快照已推进、且不再把本回合列为排队项：说明主机已经开跑
    /// 或已经收尾，`_autoSettleEnqueueDuplicates` 永远等不到匹配条目。
    /// 没有新快照（如纯本地测试 seam / 主机仍在处理）时保持 0ms 横幅，
    /// 不能凭空伪造主机 revision。
    bool hostConvergedWithoutThisTurn(String userMessageId) {
      if (sendQueueSessionKey.isEmpty || userMessageId.isEmpty) return false;
      final state = _queueMirror?.peek(sendQueueSessionKey)?.value;
      if (state == null || state.revision <= hostQueueRevisionAtSend) {
        return false;
      }
      final bare = bareMessageId(userMessageId);
      return !state.queue.any(
        (item) => !item.optimistic && queueIdentityKeys(item).contains(bare),
      );
    }

    void ensureOptimisticQueueItem(String userMessageId) {
      if (optimisticQueueOpId != null) return;
      final mirror = _queueMirror;
      // 0ms 横幅必须和 hostConvergedWithoutThisTurn / 正文监听挂在同一份
      // 发送时捕获的 session_key：切频道后 _queueSessionKey 已属于别的会话。
      final key = sendQueueSessionKey;
      if (mirror == null || key.isEmpty) return;
      optimisticQueueOpId = mirror.addOptimisticQueuedItem(
        sessionKey: key,
        requestId: 'opt_$userMessageId',
        content: cachedTurnContent,
        userMessageId: bareMessageId(userMessageId),
      );
    }

    /// 本回合从未激活就把共用状态交还给上一轮。已经接管过 UI 的回合
    /// 走自己的收尾，绝不把正在输出的 P 复位。
    void restorePreviousTurnState() {
      // 迟到的 queued 回执可能来自已经切走的频道：此时共用状态全属于 B。
      if (currentChannelId != sendChannelId) return;
      if (uiActivated) return;
      // 发送当下就 defer 的回合从未碰过任何共用状态：prevProcessing /
      // previousStreamingAnchor 都是上一轮 P 的。P 可能已经收尾并清掉了
      // 它们，撤回 / 失败时再「还原」反而会把已结束的回合复活成
      // 「正在输出」，后续 chunk 还会追加到 P 的旧气泡。与 finally 的
      // `(!initiallyDeferred || uiActivated)` 同口径。
      if (initiallyDeferred) return;
      DmSendTurnPlanner.restoreStreamingAnchor(
        streaming,
        previous: previousStreamingAnchor,
        replacedId: outgoingStreamingId ?? '',
      );
      if (identical(acpCancellationToken, turnToken)) {
        acpCancellationToken = prevToken;
      }
      isProcessing = prevProcessing;
      if (myEpoch == _dmTurnEpoch && myEpoch != 0) {
        _dmTurnEpoch -= 1;
      }
      deferUi = true;
      myEpoch = 0;
      uiActivated = false;
      _notify();
    }

    void restoreStashedActiveTask() {
      final cid = sendChannelId;
      final id = outgoingUserMessageId;
      if (cid == null || cid.isEmpty || id == null || id.isEmpty) return;
      chatService.restoreStashedActiveDmTask(cid, userMessageId: id);
    }

    try {
      final remoteAgent =
          await localDatabaseService.getRemoteAgentById(agentId!);
      if (remoteAgent == null) throw Exception('Agent not found');

      final isLocal = remoteAgent.isLocal;

      if (!isLocal && remoteAgent.endpoint.isEmpty) {
        throw Exception('Agent has no valid endpoint');
      }

      // 旧的「本会话有在途回合 → 弹『上一轮回复仍在继续』并 return」已删除。
      // 主机是唯一裁决者：忙时它按 request_id 入队并回 session_ack{queued}，
      // 出队后仍用原 request_id 推 chunk。App 只需要为排队回合延迟接管 UI。

      // 注意：不再在此做前置的 checkAgentHealth 探测。
      // AgentMessagingService 内部在建连阶段已带 3 次指数退避重试 +
      // checkAgentHealth 兜底，并通过 onReconnecting 回调把进度推给 UI。
      // 移除这里可以避免"一次失败就抛出"的体验，并减少一次冗余 ping。

      final optimistic = DmSendTurnPlanner.buildOptimisticPair(
        content: content,
        userId: userId,
        userName: userName,
        agentId: remoteAgent.id,
        agentName: remoteAgent.name,
        userMessageId: localUserMessageIdFor(remoteAgent, const Uuid().v4()),
        replyToId: replyToId,
        replyQuoteText: replyQuoteText,
        instructionName: instructionName,
      );
      // 排队期零气泡：不插用户气泡、不写 messageIdMap、不建流式占位、
      // 不前置写 SQLite（服务层也按 deferredTurn 跳过）。只在镜像里挂一条
      // optimistic 排队项，让弱网点发送后横幅 0ms 可见；主机权威快照到达后
      // 按 user_message_id 自动收口，不会重复显示。
      awaitingHostHistory = false;
      outgoingUserMessageId = optimistic.user.id;
      outgoingStreamingId = optimistic.streaming.id;
      // 出队激活前先记发送时的占位时间；activateTurnUi 会改成激活时刻，
      // 避免乐观 streaming.timestampMs 被 sortMessagesByTime 顶到上一轮上面。
      var activatedStreamingAtMs = optimistic.streaming.timestampMs;
      if (deferUi) {
        ensureOptimisticQueueItem(optimistic.user.id);
      } else {
        messages.add(optimistic.user);
        messageIdMap[optimistic.user.id] = optimistic.user;
        streaming.begin(optimistic.streaming.id, fromId: remoteAgent.id);
        _placeStreamingBubble(optimistic.user, optimistic.streaming);
      }
      // 编辑队列项时立刻把新正文缓存下来；监听范围只有这一回合。
      stopQueuedContentWatch = watchQueuedTurnContent(
        userMessageId: optimistic.user.id,
        sessionKey: sendQueueSessionKey,
        channelId: sendChannelId ?? '',
        onContent: (next) => cachedTurnContent = next,
      );

      // 本轮累积的正文与 metadata。streaming.clear() 会把 content 清空、
      // 外部刷新又可能把气泡整体移除，自愈重建必须靠这两份本地副本，
      // 不能只读 streaming.content。
      final liveContent = StringBuffer();
      final liveMetadata = <String, dynamic>{};

      /// 返回 true 表示本回合的帧可以写进当前频道共用的 streaming / 气泡 /
      /// token。排队回合可能几分钟后才开跑，期间用户切到了别的会话；这时
      /// `messages` / `streaming` / `isProcessing` / `acpCancellationToken`
      /// 全都属于新频道，绝不能把旧频道的占位、spinner 和取消令牌塞进去
      ///（停止按钮会因此停掉另一个频道的回合）。只跳过 UI 接管、不置
      /// `uiActivated`：用户切回原频道后下一帧仍会正常激活。
      /// 出队那一刻才写本地库，且打上 pending 标记，让主机 message.created
      /// 能用编辑后的权威正文覆盖。失败不阻断流式输出（durable 事件会补齐）。
      Future<void> persistActivatedUserBubble(Message bubble) async {
        final cid = sendChannelId;
        if (cid == null || cid.isEmpty) return;
        try {
          await localDatabaseService.createMessage(
            id: bubble.id,
            channelId: cid,
            senderId: bubble.from.id,
            senderType: 'user',
            senderName: bubble.from.name,
            content: bubble.content,
            messageType: bubble.type.toString().split('.').last,
            replyToId: bubble.replyTo,
            metadata: bubble.metadata,
          );
        } catch (_) {
          // 与主机 message.created 抢同一主键、或测试没起本地库都按 best-effort。
        }
      }

      bool activateTurnUi() {
        if (!deferUi) return true;
        if (currentChannelId != sendChannelId) return false;
        if (uiActivated) return true;
        uiActivated = true;
        // 主机已经开跑：0ms 乐观排队项立刻收口，不伪造主机 revision，
        // 也不等 8s TTL 留下「1 条排队」的幽灵横幅。
        settleOptimisticQueueItem();
        myEpoch = ++_dmTurnEpoch;
        final activatedNowMs = DateTime.now().millisecondsSinceEpoch;
        // 排队期间没有用户气泡（竞态 queued 时也已撤回）：用最新正文 +
        // 激活时刻补建，时间戳才紧贴上一轮回复、排在本轮流式气泡之前。
        if (!messageIdMap.containsKey(optimistic.user.id)) {
          final bubble = QueuedMessage(
            id: optimistic.user.id,
            // 发送期缓存下来的最新编辑正文：主机出队时队列已被清空，
            // 此刻再查镜像只能拿到发送闭包里的旧正文。
            content: cachedTurnContent,
            replyToId: replyToId,
            replyQuoteText: replyQuoteText,
            instructionName: instructionName,
            hostOwned: true,
          ).toChatBubble(
            userId: userId,
            userName: userName,
            nowMs: activatedNowMs,
          );
          final attachmentRefs = activatedBubbleAttachmentRefs(
            attachments: attachments,
            attachmentMessages: attachmentMessages,
          );
          final activated = ChatStreamingText.withMergedMetadata(
            bubble,
            <String, dynamic>{
              ...?optimistic.user.metadata,
              ...?bubble.metadata,
              pendingHostUserContentMetaKey: true,
              // deferChatInsert 的附件没有独立气泡，引用必须挂在激活的
              // 用户气泡上，persistActivatedUserBubble 会一并落库。
              if (attachmentRefs.isNotEmpty) 'attachments': attachmentRefs,
            },
          );
          messages.add(activated);
          messageIdMap[activated.id] = activated;
          sortMessagesByTime(messages);
          unawaited(persistActivatedUserBubble(activated));
        }
        // 发送时的 optimistic.streaming.timestampMs 是入队时刻，比上一轮
        // 回复更早。出队后必须改成激活时刻 + 1，否则排序会把它插到上一轮上面；
        // 若主机 message.created 抢先落库且主机时钟更快，也要排在用户气泡之后。
        final existingUser = messageIdMap[optimistic.user.id];
        final baseStamp =
            existingUser != null && existingUser.timestampMs > activatedNowMs
                ? existingUser.timestampMs
                : activatedNowMs;
        final streamingStamp = baseStamp + 1;
        activatedStreamingAtMs = streamingStamp;
        final activeStreaming = ChatStreamingText.withUpdatedContent(
          messageIdMap[optimistic.streaming.id] ?? optimistic.streaming,
          messageIdMap[optimistic.streaming.id]?.content ??
              optimistic.streaming.content,
          timestampMs: streamingStamp,
        );
        if (!messageIdMap.containsKey(optimistic.streaming.id)) {
          _placeStreamingBubble(
            messageIdMap[optimistic.user.id] ?? optimistic.user,
            activeStreaming,
          );
        } else {
          final index = messages.indexWhere((m) => m.id == activeStreaming.id);
          if (index >= 0) {
            messages[index] = activeStreaming;
          } else {
            messages.add(activeStreaming);
          }
          messageIdMap[activeStreaming.id] = activeStreaming;
          sortMessagesByTime(messages);
        }
        streaming.begin(optimistic.streaming.id, fromId: remoteAgent.id);
        isProcessing = true;
        acpCancellationToken = turnToken;
        if (sendChannelId != null && sendChannelId.isNotEmpty) {
          chatService.activateDeferredDmTask(
            sendChannelId,
            userMessageId: optimistic.user.id,
          );
        }
        _notify();
        // 排队期间用户可能已经上翻阅读历史；出队别强行把视图拽到底部。
        _emit(RequestScrollToBottomEvent(force: !isUserScrolledUp));
        return true;
      }

      // 排过队的回合出队时主机不补发 session_ack{started}，只有
      // session.state(running, turn_id=<request_id>) + message.created；
      // 一整轮没有 chunk 时首帧激活永远等不到。按 turn_id 认领 running
      // 快照，复用上面的幂等 activateTurnUi()。
      stopHostStartWatch = watchHostTurnStart(
        userMessageId: optimistic.user.id,
        sessionKey: sendQueueSessionKey,
        onStarted: () {
          activateTurnUi();
        },
      );

      /// 外部刷新把流式占位顶掉时，按原始乐观占位的位置和身份原地补回，
      /// 并带上本轮累积的 metadata 与已经收到的正文。不能用 `DateTime.now()`
      /// + `messages.add`：那会丢掉思考/工具卡片、交互卡，还会把回复排到
      /// 排队期间新发出的用户消息后面。
      void reviveStreamingBubble() {
        // 排队回合期间用户可能已经切到别的频道：这一轮的帧不能把 A 的
        // 回复插进 B 的消息列表。
        if (sendChannelId != null && currentChannelId != sendChannelId) return;
        final sid = streaming.messageId ?? optimistic.streaming.id;
        // 审批卡由 _handleStreamingActionConfirmation 单独落库，刷新后会从
        // DB 恢复；这里只合并本轮累积的流式 metadata，不读 ActiveTask.metadata
        // （它属于「当前频道唯一的活跃任务」，排队回合下可能是别的回合，
        // 且含 request_id / peer_id 等内部路由键，不该进消息渲染 metadata）。
        var revived = ChatStreamingText.withUpdatedContent(
          ChatStreamingText.placeholder(
            id: sid,
            from: optimistic.streaming.from,
            to: optimistic.streaming.to,
            timestampMs: activatedStreamingAtMs,
          ),
          liveContent.toString(),
        );
        if (liveMetadata.isNotEmpty) {
          revived = ChatStreamingText.withMergedMetadata(revived, liveMetadata);
        }
        // streaming 被 clear() 过的话，除了 messageId 之外锚点字段也是 null，
        // 不补回去会让后续 repointAnchor / activeWithin 判不出这一轮。
        streaming.messageId = sid;
        streaming.fromId ??= optimistic.streaming.from.id;
        streaming.beganAtMs ??= activatedStreamingAtMs;
        streaming.lastActivityAtMs ??= DateTime.now().millisecondsSinceEpoch;
        // clear() 会把 content 清空；不回填的话下一片 chunk 的
        // applyContentTo 只会把「clear 之后的后缀」写回气泡，之前收到的
        // 正文会整段消失。
        streaming.content = liveContent.toString();
        DmSendTurnPlanner.placeStreamingAfterUser(
          messages: messages,
          user: optimistic.user,
          streaming: revived,
        );
        messageIdMap[sid] = revived;
        _notify();
      }

      // Resume live follow before the async scroll event is delivered — a
      // sticky scrolled-up flag from a prior turn would otherwise suppress
      // streaming rebuilds and follow-scrolls for this turn.
      isUserScrolledUp = false;
      _notify();
      _emit(RequestScrollToBottomEvent(force: true));

      if (currentChannelId != null &&
          !remoteAgent.isPeerAgent &&
          !relaysHostSheTurn(remoteAgent)) {
        final currentMessages = await chatService.loadChannelMessages(
          currentChannelId!,
          limit: 40,
        );
        historySentCount =
            currentMessages.where((m) => m.type == MessageType.text).length;
      }

      void handleHostQueued() {
        // 本机以为能马上开跑，主机却收进了队列：原子撤回乐观用户气泡、
        // 关联附件气泡、空的「...」占位与共用状态（含本地 SQLite 行），
        // 停止按钮交还给上一轮。真正开跑时 activateTurnUi 再用最新正文
        // 把用户气泡和占位插回来。已经写出正文的不撤，避免迟到的 queued
        // 把正在输出的回合清掉。
        if (deferUi || uiActivated) return;
        final withdrawn = DmSendTurnPlanner.withdrawQueuedOnHostAck(
          messages: messages,
          messageIdMap: messageIdMap,
          userMessageId: optimistic.user.id,
          streamingId: optimistic.streaming.id,
          attachmentMessageIds: [
            for (final message in attachmentMessages ?? const <Message>[])
              message.id,
          ],
        );
        if (withdrawn == null) return;
        for (final id in withdrawn) {
          unawaited(() async {
            try {
              await chatService.deleteMessage(id);
            } catch (_) {}
          }());
        }
        // 撤回必须把上一轮的流式锚点、代际、token 一起交还；缺了锚点
        // 还原，P 的下一片 chunk 会在空锚点上造出幽灵「...」气泡。
        restorePreviousTurnState();
        if (sendChannelId != null && sendChannelId.isNotEmpty) {
          // 服务层的 deferQueuedAndRestoreActiveDmTask 会无条件把暂存的
          // previous 写回 _activeTasks。Q 之后若已有更新的 R 接管了槽位，
          // 这条迟到的 queued 回执绝不能拿 P 去顶掉 R。
          final active = chatService.getActiveTask(sendChannelId);
          final ownedByThisTurn =
              active == null || active.userMessageId == optimistic.user.id;
          if (ownedByThisTurn) {
            chatService.deferQueuedAndRestoreActiveDmTask(
              sendChannelId,
              userMessageId: optimistic.user.id,
            );
          }
        }
        // 竞态入队也要 0ms 横幅，不能等主机快照。
        ensureOptimisticQueueItem(optimistic.user.id);
        _notify();
      }

      void handleStreamChunk(String chunk) {
        if (!activateTurnUi()) return;
        liveContent.write(chunk);
        streaming.append(chunk);
        if (streaming.applyContentTo(messages, messageIdMap) == null) {
          // 极端竞态下流式占位被外部刷新移除：立即原地补回宿主气泡并刷新列表，
          // 绝不静默丢弃首条消息的流式输出。
          reviveStreamingBubble();
          return;
        }
        scheduleStreamingRebuild();
      }

      // `sendMessageToAgent(deferredTurn:false)` 会用 Q 的 ActiveTask 顶掉
      // `_activeTasks[channelId]` 里 P 的任务；先暂存，queued 时才能还原，
      // Stop 不会错误地结束还在排队的 Q。
      if (!deferUi && sendChannelId != null && sendChannelId.isNotEmpty) {
        chatService.stashActiveDmTask(
          sendChannelId,
          userMessageId: optimistic.user.id,
        );
      }
      final dmSendOverride = debugDmSendOverride;
      final agentResponse = dmSendOverride != null
          ? await dmSendOverride(
              onHostQueued: handleHostQueued,
              onStreamChunk: handleStreamChunk,
            )
          : await chatService.sendMessageToAgent(
              content: content,
              agent: remoteAgent,
              userId: userId,
              userName: userName,
              channelId: currentChannelId,
              userMessageId: optimistic.user.id,
              replyToId: replyToId,
              replyQuoteText: replyQuoteText,
              dmSystemPrompt: dmSystemPrompt,
              acpCancellationToken: turnToken,
              attachments: attachments,
              instructionName: instructionName,
              // 带附件的消息不能走恢复票据：票据存不下附件本体，最终失败时
              // 无法完整回填，不如直接沿用普通失败（原文 + 附件一起回到输入框）。
              allowTurnRecovery: attachments == null || attachments.isEmpty,
              deferredTurn: deferUi,
              onHostQueued: handleHostQueued,
              onReconnecting: (attempt, total) {
                if (attempt == 0) {
                  _emit(HideReconnectingSnackBarEvent());
                } else {
                  _emit(ShowReconnectingSnackBarEvent(attempt, total));
                }
              },
              onOsToolConfirmation: requestCliApproval,
              onStreamChunk: handleStreamChunk,
              onActionConfirmation: (actionData) {
                if (!activateTurnUi()) return;
                _handleStreamingActionConfirmation(actionData);
              },
              onSingleSelect: (selectData) {
                if (!activateTurnUi()) return;
                final patch = <String, dynamic>{
                  'single_select': Map<String, dynamic>.from(selectData),
                };
                liveMetadata.addAll(patch);
                _updateStreamingMetadata(patch);
              },
              onMultiSelect: (selectData) {
                if (!activateTurnUi()) return;
                final patch = <String, dynamic>{
                  'multi_select': Map<String, dynamic>.from(selectData),
                };
                liveMetadata.addAll(patch);
                _updateStreamingMetadata(patch);
              },
              onFileUpload: (uploadData) {
                if (!activateTurnUi()) return;
                final patch = <String, dynamic>{
                  'file_upload': Map<String, dynamic>.from(uploadData),
                };
                liveMetadata.addAll(patch);
                _updateStreamingMetadata(patch);
              },
              onForm: (formData) {
                if (!activateTurnUi()) return;
                _showPeerFormCard(formData);
              },
              onFileMessage: (fileData) async {
                if (!activateTurnUi()) return;
                await _handleFileMessage(fileData);
              },
              onMessageMetadata: (metadata) {
                if (!activateTurnUi()) return;
                // 累积整轮 metadata：自愈重建时只拿到当前这一帧 patch 会丢掉
                // 之前所有思考/工具步骤与交互卡。
                liveMetadata.addAll(metadata);
                if (streaming.applyMetadataTo(
                        messages, messageIdMap, metadata) ==
                    null) {
                  reviveStreamingBubble();
                  return;
                }
                scheduleStreamingRebuild();
              },
              onRequestHistory: (historyData) {
                pendingHistoryRequest = Map<String, dynamic>.from(historyData);
              },
            );

      // 无 chunk 的延迟回合：发帧正常返回且主机确实给了这一轮的回复时，
      // 补一次幂等激活，别把用户气泡和占位整轮丢掉。主机快照收敛（idle /
      // 队列里已经没有本条）本身**不能**证明这一轮开跑过：别台设备删掉排队
      // 条、或 running 快照丢帧都会让它为真，凭空补出一条从未跑过的气泡。
      // 排队回合的主激活路径是 watchHostTurnStart（认领 turn_id）；这里只
      // 认「sendMessageToAgent 真的返回了 agentResponse」。
      if (initiallyDeferred &&
          !uiActivated &&
          !sendFailed &&
          agentResponse != null) {
        activateTurnUi();
      }

      final handledHistorySupplement = await _handleHistorySupplementIfNeeded(
        remoteAgent: remoteAgent,
        userId: userId,
        userName: userName,
        agentResponse: agentResponse,
      );

      final turn = DmSendTurnPlanner.afterAgentSend(
        // 异步确认（async_confirmation）是 ACP 独有的能力，peer 侧没有，
        // 主机也未实现 —— 随 ACP 一起退役，恒为 false。
        supportsAsyncConfirmation: false,
        hasChannel: currentChannelId != null,
        hasActiveTask: awaitingAsyncTask,
        handledHistorySupplement: handledHistorySupplement,
        agentResponseIsNull: agentResponse == null,
      );
      // awaitingAsyncTask already set when hooking ActiveTask; keep in sync.
      awaitingAsyncTask = turn.awaitingAsyncTask || awaitingAsyncTask;

      if (turn.showNullResponseError) {
        _emit(ShowSnackBarEvent('chat_responseError:${remoteAgent.name}'));
      }

      isAgentOnline = true;
      _notify();
      // In async mode, skip loadMessages() here — the DB save happens later
      // (in onTaskCompleted), so reloading now would overwrite the in-memory
      // streaming content with a stale DB snapshot. The onTaskFinished
      // callback does its own loadMessages() when the task actually ends.
      if (turn.loadMessagesNow && !debugSkipReloadsForTest) {
        await loadMessages();
      }
    } on QueuedMessageDiscarded {
      _forgetDiscardedOutgoing(outgoingUserMessageId);
      _forgetDiscardedOutgoing(outgoingStreamingId);
      for (final attachmentMessage in attachmentMessages ?? const <Message>[]) {
        _forgetDiscardedOutgoing(attachmentMessage.id);
      }
      // 从没开跑的回合：0ms 横幅护盾精准收口，共用状态与 ActiveTask
      // 一并交还上一轮；已开跑的回合走自己的流式收尾。
      settleOptimisticQueueItem();
      if (!uiActivated) {
        restorePreviousTurnState();
        restoreStashedActiveTask();
      } else if (outgoingStreamingId != null &&
          streaming.messageId == outgoingStreamingId) {
        streaming.clear();
        if (identical(acpCancellationToken, turnToken)) {
          acpCancellationToken = null;
        }
        isProcessing = false;
      }
    } catch (e, stackTrace) {
      LoggerService().error('Send message failed',
          tag: 'ChatController', error: e, stackTrace: stackTrace);
      if (!debugSkipReloadsForTest) {
        await loadMessages();
      }
      final err = e.toString();
      final recoverable = isRecoverableSendError(e);
      final queueFull = isQueueFullRejection(e);
      // 失败路径要清掉本轮的 streaming / isProcessing（finally 靠这个标记），
      // 但可恢复失败不回填输入框、不弹错误 toast：原文还留在对话里，恢复
      // 票据正在从远端补回结果；把文本塞回输入框只会诱发重复发送。
      sendFailed = true;
      // 任何「本回合从未激活」的失败都要把上一轮的流式锚点 / token /
      // ActiveTask 交还，并立刻收掉 0ms 横幅护盾。
      if (!uiActivated) {
        settleOptimisticQueueItem();
        restorePreviousTurnState();
        restoreStashedActiveTask();
      }
      if (!recoverable) {
        if (queueFull) {
          // 队列满：主机根本没收下这一条。撤回误判空闲时抢先建的用户气泡 /
          // 附件气泡 / 空占位（loadMessages 可能刚把本地行读回来，所以放在
          // reload 之后），只弹 Toast + 回填草稿，绝不写系统错误气泡。
          _forgetDiscardedOutgoing(outgoingUserMessageId);
          _forgetDiscardedOutgoing(outgoingStreamingId);
          for (final attachmentMessage
              in attachmentMessages ?? const <Message>[]) {
            _forgetDiscardedOutgoing(attachmentMessage.id);
          }
          _restoreQueueToComposer(
            failedContent: content,
            failedAttachments: attachments,
          );
          _emit(ShowSnackBarEvent('chat_queueFull'));
        } else {
          _restoreQueueToComposer(
            failedContent: content,
            failedAttachments: attachments,
          );
          if (err.contains('not reachable after')) {
            _emit(ShowErrorSnackBarEvent('chat_reconnectFailed'));
          } else {
            _emit(ShowErrorSnackBarEvent('$e'));
          }
        }
      }
    } finally {
      // 每条终态路径都只收口一次 0ms 护盾：catch / QueuedMessageDiscarded
      // 已收口的由 optimisticQueueSettled 去重；这里补上成功路径（激活过
      // UI，或主机快照已证明本回合不再排队）。主机仍在处理、没有任何新
      // 快照时保留横幅，不伪造权威 revision。
      if (uiActivated ||
          sendFailed ||
          hostConvergedWithoutThisTurn(outgoingUserMessageId ?? '')) {
        settleOptimisticQueueItem();
      }
      // 监听只属于这一回合，且没有走 queued 分支的暂存引用也不能留着。
      stopQueuedContentWatch?.call();
      stopHostStartWatch?.call();
      final cid = sendChannelId;
      final id = outgoingUserMessageId;
      if (cid != null && cid.isNotEmpty && id != null && id.isNotEmpty) {
        chatService.discardStashedActiveDmTask(cid, userMessageId: id);
      }
      // 排队回合没等到自己开跑就收尾（如主机队列已满 / 发送失败）时，共用
      // 的 streaming / isProcessing / token 仍属于上一轮，这里一个都不能碰。
      final ownsTurnUi = (!deferUi || uiActivated) &&
          (!initiallyDeferred || uiActivated) &&
          myEpoch != 0 &&
          myEpoch == _dmTurnEpoch;
      // 已经换回合时别把新回合的 token 一起清掉。
      void clearOwnedToken() {
        if (identical(acpCancellationToken, turnToken)) {
          acpCancellationToken = null;
        }
      }

      if (sendFailed) {
        if (awaitingAsyncTask) {
          // 异步确认路径：task 仍在后台跑，流式状态交给 onTaskFinished 清理，
          // 这里只暂停队列排空（避免级联）。
          _notify();
        } else if (ownsTurnUi) {
          // 失败路径：清理当前回合状态，但不碰主机队列，避免级联自动发送。
          clearOwnedToken();
          streaming.clear();
          pendingHistoryRequest = null;
          isProcessing = false;
          _notify();
        }
      } else if (awaitingAsyncTask) {
        // 异步确认路径：本轮任务仍在后台跑，isProcessing / 流式状态交给
        // activeTask.onTaskFinished 清理——回合真正结束时它负责置
        // isProcessing=false；后续排队消息由主机自己出队，App 不并发派发。
      } else if (ownsTurnUi) {
        clearOwnedToken();
        streaming.clear();
        pendingHistoryRequest = null;
        isProcessing = false;
        _notify();
      }
    }
  }

  /// Run the optional history-supplement / re-answer loop after a DM send.
  /// Returns true when a supplement path was entered (approved by the user).
  Future<bool> _handleHistorySupplementIfNeeded({
    required RemoteAgent remoteAgent,
    required String userId,
    required String userName,
    required Message? agentResponse,
  }) async {
    if (pendingHistoryRequest == null) return false;

    final historyData = pendingHistoryRequest!;
    pendingHistoryRequest = null;
    final request = HistoryRequestInfo.fromMap(historyData);

    if (agentResponse != null) {
      try {
        await chatService.deleteMessage(agentResponse.id);
      } catch (_) {}
    }

    // Reason is already shown in the approval dialog — do not also insert a
    // duplicate system message into the chat the user is currently viewing.
    final dialogEvent = ShowHistoryRequestDialogEvent(request.reason);
    _emit(dialogEvent);
    final approved = await dialogEvent.result.future;
    if (!approved) {
      return false;
    }

    streaming.begin(
      'streaming_reanswer_${DateTime.now().millisecondsSinceEpoch}',
      fromId: remoteAgent.id,
    );
    acpCancellationToken = ACPCancellationToken();

    final reanswer = ChatStreamingText.placeholder(
      id: streaming.messageId!,
      from: MessageFrom(
          id: remoteAgent.id, type: 'agent', name: remoteAgent.name),
      to: MessageFrom(id: userId, type: 'user', name: userName),
      timestampMs: DateTime.now().millisecondsSinceEpoch + 1,
    );
    messages.add(reanswer);
    messageIdMap[reanswer.id] = reanswer;
    _notify();
    _emit(RequestScrollToBottomEvent(force: true));

    var currentRequestedCount = request.requestedCount;
    try {
      for (var round = 0;
          round < DmSendTurnPlanner.maxHistorySupplementRounds;
          round++) {
        final supplementResult = await chatService.sendHistorySupplement(
          agent: remoteAgent,
          sessionId: currentChannelId!,
          requestId: request.requestId,
          originalQuestion: lastUserQuestion ?? '',
          offset: historySentCount,
          batchSize: currentRequestedCount,
          onStreamChunk: (chunk) {
            streaming.append(chunk);
            streaming.applyContentTo(messages, messageIdMap);
            scheduleStreamingRebuild();
          },
          acpCancellationToken: acpCancellationToken,
        );

        final decision = DmSendTurnPlanner.evaluateSupplementRound(
          supplementIsNull: supplementResult == null,
          actualSentCount: supplementResult?.actualSentCount ?? 0,
          messageContent: supplementResult?.message.content ?? '',
          pendingHistoryRequest: supplementResult?.pendingHistoryRequest,
        );

        switch (decision.action) {
          case HistorySupplementRoundAction.noMoreHistory:
            addSystemHint('No more history records available');
            messages.removeWhere((m) => m.id == streamingMessageId);
            messageIdMap.remove(streamingMessageId);
            _notify();
            return true;
          case HistorySupplementRoundAction.needMoreHistory:
            historySentCount += decision.actualSentCount;
            if (decision.deleteEmptySupplementMessage &&
                supplementResult != null) {
              try {
                await chatService.deleteMessage(supplementResult.message.id);
              } catch (_) {}
            }
            // Already approved once; continue quietly without more system spam.
            streamingContent = '';
            acpCancellationToken = ACPCancellationToken();
            currentRequestedCount =
                decision.nextRequestedCount ?? currentRequestedCount;
            continue;
          case HistorySupplementRoundAction.reanswerReady:
            historySentCount += decision.actualSentCount;
            return true;
        }
      }
    } catch (e) {
      messages.removeWhere((m) => m.id == streamingMessageId);
      messageIdMap.remove(streamingMessageId);
      _notify();
      _emit(ShowErrorSnackBarEvent('chat_historyLoadFailed:$e'));
    }
    return true;
  }

  @override
  void _updateStreamingMetadata(Map<String, dynamic> metadata) {
    streaming.applyMetadataTo(messages, messageIdMap, metadata);
    // Keep content in sync with the session accumulator when present.
    if (streaming.isActive && streaming.content.isNotEmpty) {
      streaming.applyContentTo(messages, messageIdMap);
    }
    _notify();
  }

  /// Attach (or replace) an in-band action-confirmation card on the active
  /// streaming bubble. Supports multiple sequential approvals on the same turn:
  /// each new `confirmation_id` replaces the prior card and clears any stale
  /// `selected_action_id` from the previous approval.
  ///
  /// Peer DM path: if `streamingMessageId` was already cleared (e.g. a racing
  /// `agent_done` finished the turn before the approval frame arrived), fall
  /// back to the latest agent message so the card is still visible.
  void _handleStreamingActionConfirmation(Map<String, dynamic> actionData) {
    final confirmationId = actionData['confirmation_id'] as String? ?? '';
    // 路由字段不进卡片数据，但归属本身要落到消息顶层：孤儿 / 补投卡在
    // submitApproval 时靠它带 channel_id，轮询靠它对齐会话与主机。
    final cardChannel =
        (actionData['card_channel_id'] ?? actionData['channel_id'])
                ?.toString()
                .trim() ??
            '';
    final cardPeer = (actionData['card_peer_id'] ?? actionData['peer_id'])
            ?.toString()
            .trim() ??
        '';
    final routing = <String, dynamic>{
      if (cardChannel.isNotEmpty) 'card_channel_id': cardChannel,
      if (cardPeer.isNotEmpty) 'card_peer_id': cardPeer,
    };
    LoggerService().info(
      'onActionConfirmation: confirmationId=$confirmationId '
      'streamingMessageId=$streamingMessageId isProcessing=$isProcessing '
      'actions=${(actionData['actions'] as List?)?.length ?? 0} '
      'context=${actionData['confirmation_context']}',
      tag: 'PeerApproval',
    );

    final streamingId = StreamingActionConfirmation.resolveHostMessageId(
      preferredId: streamingMessageId,
      messageIdMap: messageIdMap,
      messages: messages,
    );

    if (streamingId == null) {
      // No host bubble yet — create a dedicated peer-approval placeholder so
      // the card is never silently dropped.
      if (agentId == null) {
        LoggerService().warning(
          'onActionConfirmation: no streamingMessageId and no agentId — UI not attached',
          tag: 'PeerApproval',
        );
        return;
      }
      final userId = getUserId();
      final userName = getUserName();
      final displayName = agentName ?? 'Agent';
      // 孤儿卡用 `approval_id` 派生确定性 id：补投 / 重开页面落到同一行，
      // 不会每打开一次就多一张一样的卡。
      final sid = actionData['orphan'] == true && confirmationId.isNotEmpty
          ? PeerApprovalPayload.approvalCardMessageId(confirmationId)
          : StreamingActionConfirmation.dmFallbackId(agentId!);
      if (messages.any((m) => m.id == sid)) {
        return;
      }
      final sm = StreamingActionConfirmation.buildFallbackBubble(
        id: sid,
        agentId: agentId!,
        agentName: displayName,
        userId: userId,
        userName: userName,
        actionData: actionData,
      );
      // 会话归属落在消息顶层（和表单卡一致）：重启后仍能校验这张审批卡
      // 是不是本会话的卡，有效性轮询也靠它对齐。
      final cardMessage = routing.isEmpty
          ? sm
          : ChatStreamingText.withMergedMetadata(sm, routing);
      messages.add(cardMessage);
      messageIdMap[sid] = cardMessage;
      streamingMessageId = sid;
      streamingContent = cardMessage.content;
      // Orphan cards (hub restarted mid-approval) have no live turn behind
      // them — showing a spinner would never clear.
      if (actionData['orphan'] != true) {
        isProcessing = true;
      }
      _notify();
      _emit(RequestScrollToBottomEvent(force: true));
      LoggerService().info(
        'onActionConfirmation: created fallback bubble sid=$sid',
        tag: 'PeerApproval',
      );
      // Persist so a subsequent loadMessages cannot drop the card.
      if (currentChannelId != null) {
        localDatabaseService
            .createMessage(
              id: sid,
              channelId: currentChannelId!,
              senderId: agentId!,
              senderType: 'agent',
              senderName: displayName,
              content: cardMessage.content,
              messageType: 'text',
              metadata: cardMessage.metadata,
            )
            .ignore();
      }
      return;
    }

    final idx = messages.indexWhere((m) => m.id == streamingId);
    if (idx == -1) {
      LoggerService().warning(
        'onActionConfirmation: message not found for id=$streamingId',
        tag: 'PeerApproval',
      );
      return;
    }
    if (StreamingActionConfirmation.replacesPrior(
      existingMetadata: messages[idx].metadata,
      confirmationId: confirmationId,
    )) {
      final prev = messages[idx].metadata?['action_confirmation'];
      LoggerService().info(
        'onActionConfirmation: new approval replaces prior '
        'prevId=${prev is Map ? prev['confirmation_id'] : null} '
        'prevSelected=${prev is Map ? prev['selected_action_id'] : null} '
        '→ $confirmationId',
        tag: 'PeerApproval',
      );
    }
    final updated = StreamingActionConfirmation.attachToHost(
      host: messages[idx],
      actionData: actionData,
      contentOverride: streamingContent,
    );
    final cardMessage = routing.isEmpty
        ? updated
        : ChatStreamingText.withMergedMetadata(updated, routing);
    messages[idx] = cardMessage;
    messageIdMap[cardMessage.id] = cardMessage;
    // Keep streamingMessageId pointing at the host bubble so subsequent
    // sequential approvals land on the same card.
    streamingMessageId ??= streamingId;
    LoggerService().debug(
      'onActionConfirmation: attached seq=${updated.metadata?['approval_seq']} '
      'msgLen=${updated.content.length}',
      tag: 'PeerApproval',
    );
    _notify();
    // Persist so loadMessages after sendChat cannot revive a card-less bubble.
    localDatabaseService
        .updateMessageMetadata(streamingId, cardMessage.metadata ?? {})
        .ignore();
  }

  /// 把表单卡显示成一条独立消息行，**不贴到正在流式的宿主气泡上**。
  ///
  /// 宿主气泡会在回合结束时删除/重建；卡片贴在上面时，重开页面或 reconcile
  /// 又会从 SQLite 载入确定性卡片行，屏幕上就同时出现两张都能提交的表单。
  /// 卡片本身是一条普通消息，回合结束时随流式气泡一起消失的只有回复正文。
  ///
  /// 同一个 `approval_id` 只对应一条行：重复投递（重连补发、跨设备广播）
  /// 更新原行的 metadata，不新增消息。
  void _showPeerFormCard(Map<String, dynamic> formData) {
    final formId = formData['form_id']?.toString() ?? '';
    if (formId.isEmpty) return;
    // 卡片属于别的会话时不进当前列表；服务层已按发起回合的频道落库，
    // 切回那个会话会从 DB 载入。
    // P6：帧里的 `channel_id` 是裸主机会话 id（`flow_<rid8>_she`），本机
    // 打开的却是 `psess_flow_<rid8>_she`。两者是同一条会话，别因为字符串
    // 不相等就把已经打开的工作流会话里的卡丢掉（否则要退出重进才看得见）。
    final frameChannel = formData['channel_id']?.toString().trim() ?? '';
    final current = currentChannelId;
    // 无归属卡不能再进当前列表：多会话并发时「谁打开就归谁」会把同一张卡
    // 挂进任意会话，用户就在错的会话里把它答了。它们只由服务层的固定频道
    // 落库 + 全局横幅呈现。
    final belongsHere = frameChannel.isNotEmpty &&
        (frameChannel == current ||
            (current != null &&
                frameChannel == hostSessionIdForChannel(current)));
    if (!belongsHere) {
      return;
    }
    // 先落库：卡片的重开可见性靠这条确定性行，而不是随时会被 reconcile
    // 掉的流式气泡。重复投递由 id 冲突忽略。
    _persistPeerFormCard(formData);
    final messageId = PeerApprovalPayload.formCardMessageId(formId);
    // 路由字段只用来定位会话；写进消息 metadata 会混进卡片数据里。
    final data = Map<String, dynamic>.from(formData)
      ..remove('peer_id')
      ..remove('remote_agent_id')
      ..remove('channel_id')
      ..remove('orphan');
    final existing = messageIdMap[messageId];
    if (existing != null) {
      // 保留本地已经填好/提交/作废的状态。`{...existing, ...data}` 在
      // `existing is Map` 之后运行时类型是 `Map<dynamic, dynamic>`，
      // 列表里 `as Map<String, dynamic>` 会抛，release 上整段消息区变成灰屏。
      final form = FormFieldShape.mergeCard(existing.metadata?['form'], data);
      // 归属是服务层落库时写进 DB 的，内存气泡里可能没有。整份回写会把这一列
      // 抹掉，reload 之后 dock / 提交校验就都跳过了；这里只 patch form，其它
      // 字段（card_channel_id / card_peer_id / 附件…）留给 merge 语义保留。
      final patch = <String, dynamic>{
        'form': form,
        if (frameChannel.isNotEmpty) 'card_channel_id': frameChannel,
      };
      final updated = ChatStreamingText.withMergedMetadata(existing, patch);
      final idx = messages.indexWhere((m) => m.id == messageId);
      if (idx != -1) messages[idx] = updated;
      messageIdMap[messageId] = updated;
      _notify();
      localDatabaseService.mergeMessageMetadata(messageId, patch).ignore();
      return;
    }
    final aid = agentId;
    final channel = currentChannelId;
    if (aid == null || channel == null) {
      LoggerService().warning(
        'onForm: no agent/channel for formId=$formId — UI not attached',
        tag: 'PeerApproval',
      );
      return;
    }
    final sm = StreamingActionConfirmation.buildFallbackBubble(
      id: messageId,
      agentId: aid,
      agentName: agentName ?? 'Agent',
      userId: getUserId(),
      userName: getUserName(),
      actionData: {...data, 'prompt': data['title'] ?? ''},
      metadataKey: 'form',
    );
    messages.add(sm);
    messageIdMap[messageId] = sm;
    LoggerService().info(
      'onForm: formId=$formId rendered as messageId=$messageId',
      tag: 'PeerApproval',
    );
    _notify();
    _emit(RequestScrollToBottomEvent(force: true));
  }

  /// 把表单卡落成一条确定性 id 的消息行。
  ///
  /// 卡片以前只挂在流式气泡的内存 metadata 上：聊天页重开、控制器重建、
  /// DB reconcile 都会让它消失，而主机还在等回答。落库之后重开页面，
  /// FormBubble 仍能从消息 metadata 里渲染出来并继续提交。
  void _persistPeerFormCard(Map<String, dynamic> formData) {
    // 能走到这里，_showPeerFormCard 已经确认卡属于当前会话。帧里的
    // `channel_id` 可能是裸主机会话 id（`flow_…`），直接拿它当本机频道会写出
    // 一条没有会话行的幽灵消息；一律用本机频道 id。
    final channelId = currentChannelId;
    if (channelId == null) return;
    final senderId = agentId;
    if (senderId == null) return;
    unawaited(PeerAgentClientService.instance.persistFormCard(
      formData: formData,
      channelId: channelId,
      senderId: senderId,
      senderName: agentName ?? '',
    ));
  }

  /// 渲染一张孤儿 AskUserQuestion 表单：hub 在手机重连后补发，但本地已经没有
  /// 活动 turn 能挂 `onForm` 了。和回合内收到的卡走同一条路：落到确定性
  /// 消息行上，FormBubble 和 `handleFormSubmitted` 都不用改 —— 提交只需要
  /// metadata 里的 `form.peer_form`。
  @override
  void _handleStreamingForm(Map<String, dynamic> formData) {
    final formId = formData['form_id'] as String? ?? '';
    LoggerService().info(
      'onForm(orphan): formId=$formId channelId=$currentChannelId',
      tag: 'PeerApproval',
    );
    _showPeerFormCard(formData);
  }

  /// Resolve (or create) the group message bubble that should host an interactive
  /// component. For peer-relayed tool approvals, ensures a visible card even when
  /// the streaming placeholder was already reconciled away.
  @override
  String? _resolveGroupInteractionMessageId({
    required String agentId,
    required String agentName,
    required String interactionType,
    required Map<String, dynamic> data,
    String? preferredSid,
  }) {
    if (preferredSid != null && messageIdMap.containsKey(preferredSid)) {
      return preferredSid;
    }

    if (!GroupInteractionPlanner.needsPeerApprovalFallback(
      preferredSid: preferredSid,
      preferredExists:
          preferredSid != null && messageIdMap.containsKey(preferredSid),
      interactionType: interactionType,
      data: data,
      hasChannel: currentChannelId != null,
    )) {
      return preferredSid;
    }

    final userId = getUserId();
    final userName = getUserName();
    final sid = StreamingActionConfirmation.groupFallbackId(agentId);
    final sm = StreamingActionConfirmation.buildFallbackBubble(
      id: sid,
      agentId: agentId,
      agentName: agentName,
      userId: userId,
      userName: userName,
      actionData: data,
      metadataKey: interactionType,
    );
    messages.add(sm);
    messageIdMap[sm.id] = sm;
    groupStreamingMessageIds.add(sid);
    localDatabaseService
        .createMessage(
          id: sid,
          channelId: currentChannelId!,
          senderId: agentId,
          senderType: 'agent',
          senderName: agentName,
          content: sm.content,
          messageType: 'text',
          metadata: sm.metadata,
        )
        .ignore();
    _notify();
    _emit(RequestScrollToBottomEvent(force: true));
    return sid;
  }

  /// Surface a peer `agent_approval_req` that arrived after group `sendChat`
  /// already completed (orphan). Without this, the card never appears in the
  /// group and the remote agent stays blocked on the hub.
  @override
  void _handleGroupOrphanPeerApproval({
    required String agentId,
    required String agentName,
    required Map<String, dynamic> actionData,
  }) {
    if (currentChannelId == null) return;

    final data = Map<String, dynamic>.from(actionData);
    data['confirmation_context'] ??= 'peer';
    // 归属要留在消息顶层（和 DM 的 _handleStreamingActionConfirmation
    // 同款）：群孤儿卡原来把 channel_id / peer_id 一起丢掉，结果既没法在
    // submitApproval 带 channel_id，也没法进有效性轮询。
    final cardChannel =
        (data['card_channel_id'] ?? data['channel_id'])?.toString().trim() ??
            '';
    final cardPeer =
        (data['card_peer_id'] ?? data['peer_id'])?.toString().trim() ?? '';
    final routing = <String, dynamic>{
      if (cardChannel.isNotEmpty) 'card_channel_id': cardChannel,
      if (cardPeer.isNotEmpty) 'card_peer_id': cardPeer,
    };
    // Strip routing-only fields so message metadata stays card-shaped.
    data.remove('peer_id');
    data.remove('remote_agent_id');
    data.remove('channel_id');
    data.remove('card_peer_id');
    data.remove('card_channel_id');

    final confirmationId = data['confirmation_id'] as String? ?? '';
    LoggerService().info(
      'group orphan peer approval: agent=$agentName '
      'confirmationId=$confirmationId channel=$currentChannelId',
      tag: 'PeerApproval',
    );

    // Prefer an existing same-agent bubble (latest), else create fallback host.
    String? preferredSid;
    for (final m in messages.reversed) {
      if (m.from.isAgent && m.from.id == agentId) {
        preferredSid = m.id;
        break;
      }
    }

    final sid = _resolveGroupInteractionMessageId(
      agentId: agentId,
      agentName: agentName,
      interactionType: 'action_confirmation',
      data: data,
      preferredSid: preferredSid,
    );
    if (sid == null) return;

    _updateGroupStreamingMetadata(sid, 'action_confirmation', data);
    // 内存里同样要带归属：轮询 / dock / 提交校验都直接读 messages，
    // 只写 DB 的话重开页面之前都看不到。
    if (routing.isNotEmpty) {
      final idx = messages.indexWhere((m) => m.id == sid);
      if (idx != -1) {
        final updated =
            ChatStreamingText.withMergedMetadata(messages[idx], routing);
        messages[idx] = updated;
        messageIdMap[sid] = updated;
        _notify();
      }
    }
    localDatabaseService.mergeMessageMetadata(
      sid,
      {
        'action_confirmation': data,
        ...routing,
      },
    ).ignore();

    final hubItem = PendingApprovalItem.fromInteraction(
      channelId: currentChannelId!,
      agentId: agentId,
      agentName: agentName,
      interactionType: 'action_confirmation',
      data: data,
      messageId: sid,
    );
    if (hubItem != null) {
      PendingApprovalHub.instance.upsert(hubItem);
    }

    _notify();
    _emit(RequestScrollToBottomEvent(force: true));
  }

  /// 群聊版孤儿表单：卡片属于群里的某个 peer 成员，不属于 `agentId`。
  /// 与 [_handleGroupOrphanPeerApproval] 同构，只是挂到 `form` 键上。
  @override
  void _handleGroupOrphanPeerForm({
    required String agentId,
    required String agentName,
    required Map<String, dynamic> formData,
  }) {
    if (currentChannelId == null) return;

    final data = Map<String, dynamic>.from(formData)
      ..remove('peer_id')
      ..remove('remote_agent_id')
      ..remove('channel_id')
      ..remove('orphan');
    final formId = data['form_id'] as String? ?? '';
    LoggerService().info(
      'group orphan peer form: agent=$agentName formId=$formId '
      'channelId=$currentChannelId',
      tag: 'PeerApproval',
    );

    String? preferredSid;
    for (final m in messages.reversed) {
      if (m.from.isAgent && m.from.id == agentId) {
        preferredSid = m.id;
        break;
      }
    }

    final sid = _resolveGroupInteractionMessageId(
      agentId: agentId,
      agentName: agentName,
      interactionType: 'form',
      data: data,
      preferredSid: preferredSid,
    );
    if (sid == null) return;

    _updateGroupStreamingMetadata(sid, 'form', data);
    localDatabaseService
        .updateMessageMetadata(
          sid,
          GroupInteractionPlanner.metadataForPersist(
            existing: messageIdMap[sid]?.metadata,
            interactionType: 'form',
            data: data,
          ),
        )
        .ignore();

    _notify();
    _emit(RequestScrollToBottomEvent(force: true));
  }

  @override
  void _updateGroupStreamingMetadata(
      String streamingId, String key, Map<String, dynamic> data) {
    ChatGroupStreamingTracker.putMetadataKey(
      streamingId,
      key,
      data,
      messages,
      messageIdMap,
    );
    _notify();
  }

  Future<void> _handleFileMessage(Map<String, dynamic> fileData) async {
    try {
      int? resolvedSize;
      final url = fileData['url'] as String?;
      final rawSize = (fileData['size'] as num?)?.toInt();
      if (url != null && isPouchUri(url) && (rawSize == null || rawSize == 0)) {
        // Agent 产物只给 pouch:// 引用时，向储物袋取真实大小用于展示。
        try {
          resolvedSize = await StoreUriReader.instance.sizeOf(url);
        } catch (_) {}
      } else if (InboundFileMessageParser.needsLocalSizeProbe(url, rawSize) &&
          url != null) {
        try {
          final f = File(url);
          if (await f.exists()) resolvedSize = await f.length();
        } catch (_) {}
      }

      final draft = InboundFileMessageParser.parse(
        fileData,
        resolvedSize: resolvedSize ?? rawSize,
      );
      if (draft == null) return;

      final currentAgentName = agentName ?? 'Agent';
      final messageId = 'file_${DateTime.now().millisecondsSinceEpoch}';
      await localDatabaseService.createMessage(
        id: messageId,
        channelId: currentChannelId ?? '',
        senderId: agentId ?? '',
        senderType: 'agent',
        senderName: currentAgentName,
        content: draft.content,
        messageType: draft.messageType.toString().split('.').last,
        metadata: draft.metadata,
      );

      await loadMessages();
    } catch (e) {
      _emit(ShowErrorSnackBarEvent('chat_fileMessageFailed:$e'));
    }
  }

  // ---------------------------------------------------------------------------
  // Process group message
  // ---------------------------------------------------------------------------

  @override
  Future<void> processGroupMessage(String content,
      {String? replyToId,
      String? replyQuoteText,
      List<AttachmentData>? attachments,
      List<Message>? attachmentMessages,
      List<MentionEntry> mentions = const [],
      Object? instructionName,
      String? continueOrchestrationId,
      bool? deferredTurn}) async {
    if (currentChannelId == null || groupAgents.isEmpty) {
      LoggerService().debug(
          'processGroupMessage ABORTED: channelId=$currentChannelId, groupAgents=${groupAgents.length}',
          tag: 'ChatController');
      return;
    }
    // 不再因为本地 isProcessing 把消息塞进本机队列：群回合也一律交给主机
    // SessionRuntime 裁决 started / queued，App 不维护第二份待发列表。
    LoggerService().debug(
        'processGroupMessage: channelId=$currentChannelId, agents=${groupAgents.map((a) => a.name).toList()}, adminId=$groupAdminAgentId',
        tag: 'ChatController');

    final userId = getUserId();
    final userName = getUserName();
    final sendChannelId = currentChannelId;
    final sendUserMessageId = const Uuid().v4();
    final state = sessionState?.value;
    // 与 DM 同口径：主机快照水位推进且本回合已不在队列里时，0ms 横幅
    // 必须在 finally 精准收口，不能等 8s TTL。
    final hostQueueRevisionAtSend = state?.revision ?? 0;
    // 与 DM 同一套五信号：队列非空必然排在队尾。以前这里无条件
    // beginTurn / groupTurn.clear / 覆写 isProcessing，会把上一轮正在流式
    // 的群聊回合静默截断（A1）。
    var deferUi = deferredTurn ??
        ChatSendPlanner.deferTurnUi(
          hostRunning: state?.isRunning ?? false,
          localProcessing: isProcessing,
          localStreaming: streaming.isActive,
          hasInflightTurn: PeerAgentClientService.instance
              .hasInflightForChannel(sendChannelId ?? ''),
          hostQueueNonEmpty: state?.queue.isNotEmpty ?? false,
        );

    final turnToken = ACPCancellationToken();
    final turn = groupTurn;
    int? myEpoch; // 只在 activateGroupTurnUi 里赋值：没激活就绝不动共用状态
    var uiActivated = false;
    var sharedStateOwned = false;
    // 终态失败标记：finally 据此把 0ms 护盾收口一次（与 DM 同口径）。
    var sendFailed = false;
    // 发送当下就记下上一轮的共用状态：失败 / queued 撤回时必须原样交还，
    // 不能因为 deferred 路径没调 insertOptimisticGroupUi 就丢掉这几个值。
    final prevProcessing = isProcessing;
    final prevToken = acpCancellationToken;
    final prevScrolledUp = isUserScrolledUp;

    // 与 DM 同口径：主机出队前把编辑后的正文缓存下来，激活时用缓存。
    final sendQueueSessionKey = _queueSessionKey ?? '';
    String cachedTurnContent = content;
    VoidCallback? stopQueuedContentWatch;
    VoidCallback? stopHostStartWatch;
    String? optimisticQueueOpId;
    var optimisticQueueSettled = false;

    void settleOptimisticQueueItem() {
      if (optimisticQueueSettled || optimisticQueueOpId == null) return;
      optimisticQueueSettled = true;
      _settleQueueMutation(optimisticQueueOpId, success: false);
    }

    /// 主机权威快照已推进且本回合不再排队：0ms 护盾必须立刻收口。
    bool hostConvergedWithoutThisTurn() {
      if (sendQueueSessionKey.isEmpty) return false;
      final state = _queueMirror?.peek(sendQueueSessionKey)?.value;
      if (state == null || state.revision <= hostQueueRevisionAtSend) {
        return false;
      }
      final bare = bareMessageId(sendUserMessageId);
      return !state.queue.any(
        (item) => !item.optimistic && queueIdentityKeys(item).contains(bare),
      );
    }

    void ensureOptimisticQueueItem() {
      if (optimisticQueueOpId != null) return;
      final mirror = _queueMirror;
      // 与 hostConvergedWithoutThisTurn / 正文监听同一份发送时捕获的 key：
      // 切频道后不能再把 A 的 0ms 横幅挂到 B 的会话上。
      final key = sendQueueSessionKey;
      if (mirror == null || key.isEmpty) return;
      optimisticQueueOpId = mirror.addOptimisticQueuedItem(
        sessionKey: key,
        requestId: 'opt_$sendUserMessageId',
        content: cachedTurnContent,
        userMessageId: bareMessageId(sendUserMessageId),
      );
    }

    /// 从未激活的回合收尾：把共用状态原样交还上一轮（包括停止按钮）。
    void restorePreviousSharedState() {
      // 切频道后这一份 isProcessing / token / 滚动态属于 B 的回合。
      if (currentChannelId != sendChannelId) return;
      if (uiActivated || myEpoch != null) return;
      if (sharedStateOwned) {
        if (identical(acpCancellationToken, turnToken)) {
          acpCancellationToken = prevToken;
        }
        isProcessing = prevProcessing;
        isUserScrolledUp = prevScrolledUp;
      }
      sharedStateOwned = false;
      uiActivated = false;
      myEpoch = null;
    }

    Message buildUserMessage({int? nowMs}) =>
        GroupInteractionPlanner.buildOptimisticUserMessage(
          content: cachedTurnContent,
          userId: userId,
          userName: userName,
          userMessageId: sendUserMessageId,
          replyToId: replyToId,
          replyQuoteText: replyQuoteText,
          instructionName: instructionName,
          nowMs: nowMs,
        );

    bool insertUserBubble(Message bubble) {
      if (messageIdMap.containsKey(bubble.id)) return false;
      messages.add(bubble);
      messageIdMap[bubble.id] = bubble;
      sortMessagesByTime(messages);
      return true;
    }

    void forgetGroupOutgoingBubbles() {
      _forgetDiscardedOutgoing(sendUserMessageId);
      for (final message in attachmentMessages ?? const <Message>[]) {
        _forgetDiscardedOutgoing(message.id);
      }
    }

    /// 排队期附件没有独立气泡（`deferChatInsert` 删了临时 DB 行）：出队
    /// 补建用户气泡时把 `pouch://` 引用挂回 metadata，并打上 pending 标记，
    /// 让主机 `message.created` 能用编辑后的权威正文覆盖本地行。与 DM 的
    /// `activateTurnUi` 完全同口径。
    Message withActivatedUserMetadata(Message bubble) {
      final refs = activatedBubbleAttachmentRefs(attachments: attachments);
      return ChatStreamingText.withMergedMetadata(
        bubble,
        <String, dynamic>{
          ...?bubble.metadata,
          pendingHostUserContentMetaKey: true,
          if (refs.isNotEmpty) 'attachments': refs,
        },
      );
    }

    /// 出队那一刻才写本地库，失败不阻断流式输出（durable 事件会补齐）。
    Future<void> persistActivatedUserBubble(Message bubble) async {
      final cid = sendChannelId;
      if (cid == null || cid.isEmpty) return;
      try {
        await localDatabaseService.createMessage(
          id: bubble.id,
          channelId: cid,
          senderId: bubble.from.id,
          senderType: 'user',
          senderName: bubble.from.name,
          content: bubble.content,
          messageType: bubble.type.toString().split('.').last,
          replyToId: bubble.replyTo,
          metadata: bubble.metadata,
        );
      } catch (_) {
        // 与主机 message.created 抢同一主键、或测试没起本地库都按 best-effort。
      }
    }

    /// 主机真正开始这一轮（首个群流式事件 / session_ack started）才推进代际、
    /// 清群流式 tracker、插入本轮用户气泡并占用共用状态。
    /// channel 已经切走时不接管：用户切回原频道后下一帧仍会激活。
    bool activateGroupTurnUi() {
      if (currentChannelId != sendChannelId) return false;
      if (uiActivated) return true;
      uiActivated = true;
      // 主机已经开跑：0ms 乐观排队项立刻收口，不伪造主机 revision。
      settleOptimisticQueueItem();
      myEpoch = groupTurnGate.beginTurn();
      turn.clear();
      final bubble = withActivatedUserMetadata(
        buildUserMessage(nowMs: DateTime.now().millisecondsSinceEpoch),
      );
      if (insertUserBubble(bubble)) {
        unawaited(persistActivatedUserBubble(bubble));
      }
      isProcessing = true;
      acpCancellationToken = turnToken;
      sharedStateOwned = true;
      isUserScrolledUp = false;
      _notify();
      _emit(RequestScrollToBottomEvent(force: true));
      return true;
    }

    /// 误判空闲但仍保留即时上屏：只插用户气泡 / 占 isProcessing，
    /// **不**推进 groupTurnGate、不清 groupTurn。万一主机回 queued，
    /// 上一轮的代际和流式状态完全没被抢走，撤回即可恢复。
    void insertOptimisticGroupUi() {
      insertUserBubble(
        buildUserMessage(nowMs: DateTime.now().millisecondsSinceEpoch),
      );
      isProcessing = true;
      acpCancellationToken = turnToken;
      sharedStateOwned = true;
      isUserScrolledUp = false;
      _notify();
      _emit(RequestScrollToBottomEvent(force: true));
    }

    if (!deferUi) insertOptimisticGroupUi();
    // 排队期零气泡：横幅 0ms 可见；编辑正文在队列里时同步缓存下来。
    if (deferUi) ensureOptimisticQueueItem();
    stopQueuedContentWatch = watchQueuedTurnContent(
      userMessageId: sendUserMessageId,
      sessionKey: sendQueueSessionKey,
      channelId: sendChannelId ?? '',
      onContent: (next) => cachedTurnContent = next,
    );
    // 排过队的群回合出队时只有 session.state(running, turn_id=<request_id>)，
    // 没有 session_ack{started}；整轮没有 onAgentStart / chunk 时也必须补建
    // 用户气泡并推进 gate。只用发送时捕获的 session_key 认领。
    stopHostStartWatch = watchHostTurnStart(
      userMessageId: sendUserMessageId,
      sessionKey: sendQueueSessionKey,
      onStarted: () {
        if (deferUi) activateGroupTurnUi();
      },
    );

    /// 每个群流式帧都先确认本回合已激活（首帧即 session_ack started 的等价
    /// 信号，relay 目前只透出流事件），再按自己的 myEpoch 判代际。
    bool ownsGroupTurn() {
      if (currentChannelId != sendChannelId) return false;
      if (!uiActivated && !activateGroupTurnUi()) return false;
      return myEpoch != null && groupTurnGate.isCurrent(myEpoch!);
    }

    void handleHostQueued() {
      // 竞态误判：撤回本轮用户气泡，把 isProcessing / token / 滚动态
      // 交还给上一轮。gate 从未推进过，所以上一轮的 groupTurnGate 和
      // groupTurn 完全没被动过；真正出队时首帧会重新激活本轮。
      // 已经激活（首帧写出了正文）时迟到的 queued 一律忽略：不能复位
      // uiActivated / myEpoch，更不能重跑 beginTurn / turn.clear。
      final alreadyActivated = uiActivated || myEpoch != null;
      if (deferUi || alreadyActivated) return;
      deferUi = true;
      forgetGroupOutgoingBubbles();
      restorePreviousSharedState();
      // 竞态入队也要 0ms 横幅，不能等主机快照。
      ensureOptimisticQueueItem();
      _notify();
    }

    void handleAgentStart(String aid, String anm) {
      if (!ownsGroupTurn()) return;
      final sid = GroupInteractionPlanner.groupStreamingId(aid);
      turn.begin(aid, sid);
      final sm = GroupInteractionPlanner.buildAgentStreamingPlaceholder(
        sid: sid,
        agentId: aid,
        agentName: anm,
        userId: userId,
        userName: userName,
      );
      respondingAgentNames.add(anm);
      groupStreamingMessageIds.add(sid);
      messages.add(sm);
      messageIdMap[sm.id] = sm;
      _notify();
      _emit(RequestScrollToBottomEvent(force: !isUserScrolledUp));
    }

    void handleAllDone() {
      // `done` 独占的回合（或 route.runLocal）没有任何 chunk / started
      // 帧：排队回合必须在这里补建用户气泡并推进代际，否则聊天里连
      // 提问本身都不留。切到别的频道时不接管。
      if (!deferUi || currentChannelId != sendChannelId) return;
      ownsGroupTurn();
    }

    try {
      final agentIds = groupAgents.map((a) => a.id).toList();
      final mentionedAgentIds = GroupMentionResolver.resolveAgentIds(
        content: content,
        mentions: mentions,
        agents: [
          for (final a in groupAgents) (id: a.id, name: a.name),
        ],
      );
      var userMsgMetadata =
          GroupInteractionPlanner.userMessageMentionsMetadata(mentions);
      // 指令集消息：旧 String 标题或结构化快照都能写进落库 metadata。
      userMsgMetadata =
          instructionMessageMetadata(instructionName, userMsgMetadata);
      // 引用回复：选中部分文字随落库 metadata 持久化，气泡引用块优先展示。
      if (replyQuoteText != null && replyQuoteText.isNotEmpty) {
        userMsgMetadata ??= <String, dynamic>{};
        userMsgMetadata['reply_quote'] = replyQuoteText;
      }

      // 投射 chat.message.mention（poll_only，仅记录 + 供显式订阅）。
      // 群聊里 @ 已由编排 / 提及处理直接消费，这里不做 active 唤醒，避免重复回复。
      if (mentionedAgentIds.isNotEmpty) {
        try {
          final snippet =
              content.length > 80 ? content.substring(0, 80) : content;
          for (final mentionedId in mentionedAgentIds) {
            EventBus.instance.emitSystem(
              systemDomain: 'chat',
              type: 'chat.message.mention',
              payload: {
                'summary': '用户在群中 @了你',
                'message_id': sendUserMessageId,
                'channel_id': currentChannelId,
                'snippet': snippet,
              },
              scope: EventScope(
                channelId: currentChannelId,
                agentId: mentionedId,
              ),
            );
          }
        } catch (_) {
          // 事件系统不可用时不影响发消息
        }
      }

      // 测试 seam：不碰真实网络 / 本地库，由用例注入首帧 / queued 回执。
      final groupSendOverride = debugGroupSendOverride;
      if (groupSendOverride != null) {
        // 让纯逻辑用例可以模拟「只有 done、没有任何流式帧」的回合。
        debugGroupAllDoneForTest = handleAllDone;
        await groupSendOverride(handleHostQueued, handleAgentStart);
        return;
      }

      await chatService.sendMessageToGroup(
        channelId: currentChannelId!,
        content: content,
        userId: userId,
        userName: userName,
        agentIds: agentIds,
        mentionedAgentIds: mentionedAgentIds,
        mentionOnlyMode: mentionOnlyMode,
        adminAgentId: groupAdminAgentId,
        userMessageId: sendUserMessageId,
        replyToId: replyToId,
        replyQuoteText: replyQuoteText,
        instructionName: instructionName,
        flowMode: groupChannel?.flowMode ?? false,
        // 每个回合独立 token，排队期间不覆盖正在跑那一轮的取消句柄。
        acpCancellationToken: turnToken,
        userMessageMetadata: userMsgMetadata,
        continueOrchestrationId: continueOrchestrationId,
        attachments: attachments,
        onHostQueued: handleHostQueued,
        onAgentStart: handleAgentStart,
        onStreamChunk: (aid, anm, chunk) {
          if (!ownsGroupTurn()) return;
          if (turn.appendAndApply(aid, chunk, messages, messageIdMap) == null) {
            return;
          }
          scheduleStreamingRebuild();
        },
        onMessageMetadata: (aid, anm, metadata) {
          if (!ownsGroupTurn()) return;
          // thinking/进度增量：直接合并到该 agent 的群流式气泡 metadata
          // （与 DM 的 applyMetadataTo 同款），折叠块随 thinking 流式展开。
          if (turn.applyMetadata(aid, metadata, messages, messageIdMap) ==
              null) {
            return;
          }
          scheduleStreamingRebuild();
        },
        onAgentDone: (aid, anm, skipped) {
          if (!ownsGroupTurn()) return;
          final sid = turn.idFor(aid);
          if (GroupInteractionPlanner.shouldDropSkippedPlaceholder(
            skipped: skipped,
            sid: sid,
          )) {
            messages.removeWhere((m) => m.id == sid);
            messageIdMap.remove(sid);
            groupStreamingMessageIds.remove(sid!);
          } else if (sid != null) {
            groupStreamingMessageIds.remove(sid);
          }
          turn.finish(aid);
          respondingAgentNames.remove(anm);
          _notify();
        },
        onAllDone: handleAllDone,
        onInteractionRequest:
            (agentId, agentName, interactionType, data) async {
          if (!ownsGroupTurn()) return null;
          return _handleProcessGroupInteractionRequest(
            turn: turn,
            agentId: agentId,
            agentName: agentName,
            interactionType: interactionType,
            data: data,
          );
        },
      );

      if (myEpoch != null && groupTurnGate.isCurrent(myEpoch!)) {
        await reconcileGroupMessages();
        markMessagesAsReadIfAtBottom();
      }
    } on QueuedMessageDiscarded {
      sendFailed = true;
      forgetGroupOutgoingBubbles();
      // 没激活就收尾的排队回合：0ms 横幅护盾收口，共用状态原样交还。
      settleOptimisticQueueItem();
      restorePreviousSharedState();
    } catch (e, stackTrace) {
      sendFailed = true;
      LoggerService().error('processGroupMessage error: $e',
          tag: 'ChatController', error: e, stackTrace: stackTrace);
      // 从未激活的回合（队列满 / 发帧失败 / 被丢弃）：撤回 0ms 横幅并
      // 把 isProcessing / token / 滚动态交还上一轮，绝不关掉 P 的停止按钮。
      settleOptimisticQueueItem();
      restorePreviousSharedState();
      if (isQueueFullRejection(e)) {
        // 队列满：Toast + 草稿回填，不写系统错误气泡、不弹群聊错误 toast。
        forgetGroupOutgoingBubbles();
        _restoreQueueToComposer(
          failedContent: content,
          failedAttachments: attachments,
        );
        _emit(ShowSnackBarEvent('chat_queueFull'));
      } else {
        // 失败后把当前群消息（含附件）+ 队列剩余消息倒回输入框。
        _restoreQueueToComposer(
          failedContent: content,
          failedAttachments: attachments,
        );
        if (myEpoch == null || groupTurnGate.isCurrent(myEpoch!)) {
          _emit(ShowErrorSnackBarEvent('chat_groupChatError:$e'));
        }
      }
    } finally {
      // 每条终态路径都只收口一次 0ms 护盾：catch / QueuedMessageDiscarded
      // 已收口的由 once-guard 去重；这里补上成功路径（激活过 UI，或主机
      // 快照已证明本回合不再排队）。没有新主机快照时保留横幅。
      if (uiActivated || sendFailed || hostConvergedWithoutThisTurn()) {
        settleOptimisticQueueItem();
      }
      debugGroupAllDoneForTest = null;
      stopQueuedContentWatch?.call();
      stopHostStartWatch?.call();
      // 只在本回合**确实激活过**（myEpoch 只在 activateGroupTurnUi 里赋值）
      // 且代际仍是自己的时候清理。排队回合没激活 / 失败 / 被拒时，共用
      // 状态全属于上一轮，一个字段都不能碰。
      final canClean = sharedStateOwned &&
          myEpoch != null &&
          groupTurnGate.isCurrent(myEpoch!);
      if (canClean) {
        turn.clear();
        streaming.clear();
        for (final e in pendingGroupInteractions.values) {
          if (!e.result.isCompleted) e.result.complete(null);
        }
        pendingGroupInteractions.clear();
        respondingAgentNames.clear();
        groupStreamingMessageIds.clear();
        if (identical(acpCancellationToken, turnToken)) {
          acpCancellationToken = null;
        }
        isProcessing = false;
        _notify();
        // 失败时保留 backlog 并暂停自动排空，等待用户手动恢复。
      } else if (!uiActivated && myEpoch == null) {
        // 从未激活（done 独占 / runLocal / 主机仍在排队）也不能把乐观占用的
        // isProcessing / token 留在界面上：原样交还发送前那一份。
        restorePreviousSharedState();
      }
    }
  }

  /// Attach an interactive card during [processGroupMessage] and await (or
  /// immediately complete) the user's response.
  Future<Map<String, dynamic>?> _handleProcessGroupInteractionRequest({
    required ChatGroupStreamingTracker turn,
    required String agentId,
    required String agentName,
    required String interactionType,
    required Map<String, dynamic> data,
  }) async {
    final hubInteractionRaw = data.remove('_hub_interaction');
    final hubInteraction = hubInteractionRaw is Map
        ? Map<String, dynamic>.from(hubInteractionRaw.cast<String, dynamic>())
        : null;
    var sid = turn.idFor(agentId);
    if (sid == null) {
      await reconcileGroupMessages();
      final savedMsgId = GroupInteractionPlanner.takeSavedMessageId(data);
      sid = GroupInteractionPlanner.resolvePreferredSid(
        streamingSid: null,
        savedMessageId: savedMsgId,
        hasMessage: messageIdMap.containsKey,
      );
    }

    sid = _resolveGroupInteractionMessageId(
      agentId: agentId,
      agentName: agentName,
      interactionType: interactionType,
      data: data,
      preferredSid: sid,
    );

    if (sid != null) {
      _updateGroupStreamingMetadata(sid, interactionType, data);
      if (hubInteraction != null) {
        _updateGroupStreamingMetadata(sid, 'hub_interaction', hubInteraction);
      }
      final persistedMeta = GroupInteractionPlanner.metadataForPersist(
        existing: messageIdMap[sid]?.metadata,
        interactionType: interactionType,
        data: data,
      );
      if (hubInteraction != null) {
        persistedMeta['hub_interaction'] = hubInteraction;
      }
      localDatabaseService.updateMessageMetadata(sid, persistedMeta).ignore();
    }

    final event = GroupInteractionRequestEvent(
      agentId: agentId,
      agentName: agentName,
      interactionType: interactionType,
      data: data,
      groupStreamingMessageId: sid ?? agentId,
    );
    final pendingKey = GroupInteractionPlanner.pendingKey(
      interactionType: interactionType,
      data: data,
      sid: sid,
      agentId: agentId,
    );
    pendingGroupInteractions[pendingKey] = event;
    _notify();
    _emit(event);

    if (currentChannelId != null) {
      final hubItem = PendingApprovalItem.fromInteraction(
        channelId: currentChannelId!,
        agentId: agentId,
        agentName: agentName,
        interactionType: interactionType,
        data: data,
        messageId: sid,
      );
      if (hubItem != null) {
        PendingApprovalHub.instance.upsert(hubItem);
      }
    }

    if (GroupInteractionPlanner.isNonBlocking(interactionType)) {
      if (!event.result.isCompleted) {
        event.result.complete(GroupInteractionPlanner.nonBlockingResult());
      }
      pendingGroupInteractions.remove(pendingKey);
      _notify();
      return GroupInteractionPlanner.nonBlockingResult();
    }

    try {
      // 审批等待不设超时：用户何时处理审批卡片由用户决定。
      return await event.result.future;
    } finally {
      pendingGroupInteractions.remove(pendingKey);
      _notify();
    }
  }

  // ---------------------------------------------------------------------------
  // Send attachment to agent
  // ---------------------------------------------------------------------------

  Future<bool> _validateAttachmentDataForAgent(
    RemoteAgent agent,
    AttachmentData attachment,
  ) async {
    final result =
        ChatAttachmentValidator.validateDataForAgent(agent, attachment);
    if (!result.ok) {
      _emit(ShowSnackBarEvent(result.errorKey!));
    }
    return result.ok;
  }

  Future<void> sendAttachmentToAgent(Message attachmentMessage) async {
    final attachmentData =
        await attachmentService.buildAttachmentData(attachmentMessage);
    if (attachmentData == null) return;
    if (attachmentData.exceedsSizeLimit) {
      _emit(ShowSnackBarEvent('chat_queueAttachmentTooLarge'));
      return;
    }

    if (agentId != null) {
      final agent = await localDatabaseService.getRemoteAgentById(agentId!);
      if (agent != null &&
          !await _validateAttachmentDataForAgent(agent, attachmentData)) {
        return;
      }
    }

    final userId = getUserId();
    final userName = getUserName();

    isProcessing = true;
    _notify();

    acpCancellationToken = ACPCancellationToken();

    try {
      final remoteAgent =
          await localDatabaseService.getRemoteAgentById(agentId!);
      if (remoteAgent == null) throw Exception('Agent not found');

      final isLocal = remoteAgent.isLocal;
      if (!isLocal && remoteAgent.endpoint.isEmpty) {
        throw Exception('Agent has no valid endpoint');
      }

      streaming.begin('streaming_${DateTime.now().millisecondsSinceEpoch}');
      final sm = ChatStreamingText.placeholder(
        id: streaming.messageId!,
        from: MessageFrom(
            id: remoteAgent.id, type: 'agent', name: remoteAgent.name),
        to: MessageFrom(id: userId, type: 'user', name: userName),
        timestampMs: DateTime.now().millisecondsSinceEpoch + 1,
      );

      messages.add(sm);
      messageIdMap[sm.id] = sm;
      isUserScrolledUp = false;
      _notify();
      _emit(RequestScrollToBottomEvent(force: true));

      final agentResponse = await chatService.sendMessageToAgent(
        content: attachmentMessage.content,
        agent: remoteAgent,
        userId: userId,
        userName: userName,
        channelId: currentChannelId,
        dmSystemPrompt: dmSystemPrompt,
        acpCancellationToken: acpCancellationToken,
        attachments: [attachmentData],
        existingUserMessage: attachmentMessage,
        onStreamChunk: (chunk) {
          streaming.append(chunk);
          streaming.applyContentTo(messages, messageIdMap);
          scheduleStreamingRebuild();
        },
      );

      if (agentResponse != null) {
        final idx = messages.indexWhere((m) => m.id == streamingMessageId);
        if (idx != -1) {
          messages[idx] = agentResponse;
          messageIdMap.remove(streamingMessageId);
          messageIdMap[agentResponse.id] = agentResponse;
        }
        _notify();
      } else {
        messages.removeWhere((m) => m.id == streamingMessageId);
        messageIdMap.remove(streamingMessageId);
        _notify();
      }
    } catch (e) {
      messages.removeWhere((m) => m.id == streamingMessageId);
      messageIdMap.remove(streamingMessageId);
      _notify();
      // 可恢复失败和主发送路径一致：不倒回输入框、不弹错误 toast，
      // 等恢复票据补回；否则补回成功后输入框里还挂着同一份内容。
      if (isRecoverableSendError(e)) return;
      // 失败后把附件消息文本 + 附件本体 + 队列剩余消息倒回输入框。
      _restoreQueueToComposer(
        failedContent: attachmentMessage.content,
        failedAttachments: [attachmentData],
      );
      _emit(ShowErrorSnackBarEvent('chat_fileMessageFailed:$e'));
    } finally {
      streaming.clear();
      isProcessing = false;
      _notify();
      // 失败时保留 backlog 并暂停自动排空，等待用户手动恢复。
    }
  }

  @override
  void scheduleStreamingRebuild({bool refreshList = false}) {
    if (refreshList) _pendingListRefresh = true;
    if (_pendingStreamingRebuild) return;
    _pendingStreamingRebuild = true;
    // addPostFrameCallback 不会主动请求帧：没有别的产帧源（转圈动画只在
    // showAvatar 为真时渲染、用户上滑后连 follow-scroll 也会被跳过）时，
    // 通知会一直滞留，攒到回合末 _notify() 才一次性刷出。这里显式请求帧。
    WidgetsBinding.instance.ensureVisualUpdate();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingStreamingRebuild = false;
      // dispose 竞态：已销毁的 listenable 不可再通知。
      if (_contentListenableDisposed) return;
      final refreshListNow = _pendingListRefresh;
      _pendingListRefresh = false;
      // chunk 只通知正在输出的气泡。交互卡 / reconcile 才重建整列。
      streamingListenable.notifyListeners();
      if (refreshListNow) contentListenable.notifyListeners();
    });
  }
}

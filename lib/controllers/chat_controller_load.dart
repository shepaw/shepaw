part of 'chat_controller.dart';

// ---------------------------------------------------------------------------
// Message loading + peer device label resolution
// ---------------------------------------------------------------------------

mixin _LoadOps on _ChatControllerBase {
  /// 进页加载代际。信箱拉取改到输入框解锁之后，切会话时用它丢掉过期结果。
  int _messageLoadEpoch = 0;

  /// 最近一次从会话储物袋补进气泡的附件。刷新消息列表时复用，避免把气泡刷掉。
  String? _cachedPouchChannel;
  List<SessionPouchFile> _cachedPouchFiles = const [];
  Map<String, String> _cachedPouchUris = const {};

  /// [_setupInboxPush] 的安装序号。只让最后一次安装清掉并重建订阅，
  /// 避免过期的进页拉取把新会话的订阅清掉。

  // ---------------------------------------------------------------------------
  // Message loading
  // ---------------------------------------------------------------------------

  @override
  Future<void> loadMessages() async {
    final epoch = ++_messageLoadEpoch;
    isLoading = true;
    awaitingHostHistory = false;
    _notify();

    try {
      final userId = getUserId();

      switch (ChatLoadChannelPlanner.decideChannel(
        currentChannelId: currentChannelId,
        initialChannelId: initialChannelId,
        agentId: agentId,
      )) {
        case ChatLoadChannelAction.keepCurrent:
          break;
        case ChatLoadChannelAction.useInitial:
          currentChannelId = initialChannelId;
        case ChatLoadChannelAction.resolveFromAgent:
          final latestChannelId =
              await chatService.getLatestActiveChannelId(userId, agentId!);
          currentChannelId = latestChannelId ??
              chatService.generateChannelId(userId, agentId!);
        case ChatLoadChannelAction.abort:
          isLoading = false;
          _notify();
          return;
      }

      // 本机 agent 仍记住「上次打开的是哪条」，好让再进这个对话回到原处。
      // 主机上的 agent 不改活跃时间：列表顺序以主机为准，两台客户端才一致。
      final openedAgentId = agentId;
      final openedAgent = openedAgentId == null
          ? null
          : await localDatabaseService.getRemoteAgentById(openedAgentId);
      if (openedAgent?.isPeerAgent != true) {
        await localDatabaseService.touchChannelUpdatedAt(currentChannelId!);
      }

      AppLifecycleService().setActiveChannel(currentChannelId);
      NotificationService().cancelNotification(currentChannelId.hashCode);

      // 审批路由按频道登记：原位换频道后，归属本频道的审批才打到这个
      // controller。旧频道的回合仍在跑，它们的审批按各自的 channelId 走别的
      // 路由（或落库 + 顶部提醒），不会再串到当前页面。
      CliApprovalCoordinator.instance.register(
        _cliApprovalHandler,
        channelId: currentChannelId,
      );

      // Surface service-side DB writes (member failure notices, orchestration
      // system messages) in the chat immediately.
      _subscribeChannelUpdates();

      // 始终从数据库读取最新 name/avatar，避免会话列表等入口传入过期的缓存值。
      // 后面装收件箱还要用同一个 agent，这里读一次就行。
      RemoteAgent? resolvedAgent;
      if (agentId != null) {
        resolvedAgent = await localDatabaseService.getRemoteAgentById(agentId!);
        _relaysHostSheTurn =
            resolvedAgent != null && relaysHostSheTurn(resolvedAgent);
        _agentSourcePeerId = resolvedAgent != null && resolvedAgent.isPeerAgent
            ? resolvedAgent.sourcePeerId
            : null;
        if (resolvedAgent != null) {
          agentName = resolvedAgent.name;
          agentAvatar = resolvedAgent.avatar;
        }
      }

      // Detect group mode & resolve agent info from channel metadata
      final channel =
          await localDatabaseService.getChannelById(currentChannelId!);
      // channel 已落库时按 channel 解析；全新会话（channel 尚未持久化）回退到
      // 构造参数 agentId，确保 peer agent 首次对话也能展示来源设备标签。
      sourceDeviceLabel = channel != null
          ? await _resolveSourceDeviceLabel(channel)
          : await _resolveClientPeerAgentDeviceLabel(null);
      // Reset group-bound DM markers; re-set below when applicable.
      sourceGroupChannelId = null;
      sourceGroupName = null;
      sourceSheChannelId = null;

      if (channel != null && channel.isGroup) {
        isGroupMode = true;
        groupChannel = channel;
        mentionOnlyMode = channel.isAllMembersMentionMode;
        final agentIds =
            ChatLoadChannelPlanner.groupAgentMemberIds(channel, userId);
        // 一次 IN (...) 拿全：逐个查是 N 次串行 sqflite 往返。
        groupAgents = await localDatabaseService.getRemoteAgentsByIds(agentIds);
        groupAdminAgentId = channel.adminAgentId;
      } else if (channel != null && channel.isDM) {
        isGroupMode = false;
        groupChannel = null;
        groupAgents = [];
        groupAdminAgentId = null;
        // Load DM channel's custom system prompt
        dmSystemPrompt = channel.systemPrompt;
        if (channel.isGroupBoundMemberSession) {
          sourceGroupChannelId = channel.sourceGroupChannelId;
          final sourceGroup = await localDatabaseService
              .getChannelById(channel.sourceGroupChannelId!);
          sourceGroupName = sourceGroup?.name ?? channel.name;
          // One-time backfill: copy this agent's prior group replies into the
          // bound session so older groups still show session history.
          await GroupMemberSessionService(localDatabaseService)
              .backfillAgentMessagesFromGroupIfNeeded(
            memberSessionId: channel.id,
            groupChannelId: channel.sourceGroupChannelId!,
            agentId: agentId ??
                ChatLoadChannelPlanner.firstAgentMemberId(channel) ??
                '',
          );
        }
        if (channel.isSheBoundSession) {
          sourceSheChannelId = channel.sourceSheChannelId;
        }
        if (agentName == null) {
          // Resolve agent name/avatar from channel when not provided
          // (e.g. navigating from search results by channelId only)
          final agentMemberId =
              ChatLoadChannelPlanner.firstAgentMemberId(channel);
          if (agentMemberId != null) {
            final agent =
                await localDatabaseService.getRemoteAgentById(agentMemberId);
            if (agent != null) {
              agentName = agent.name;
              agentAvatar = agent.avatar;
            }
          }
        }
      } else if (channel != null && !channel.isGroup && agentName == null) {
        isGroupMode = false;
        // Non-group, non-DM typed channel — resolve agent name from channel
        final agentMemberId =
            ChatLoadChannelPlanner.firstAgentMemberId(channel);
        if (agentMemberId != null) {
          final agent =
              await localDatabaseService.getRemoteAgentById(agentMemberId);
          if (agent != null) {
            agentName = agent.name;
            agentAvatar = agent.avatar;
          }
        }
      }

      // 标题「连接中」只等这一次本地查询，不跟后面的消息/信箱加载绑在一起。
      _rememberStatusAgent(channel);

      // 工作区 URI 与消息查询没有依赖：先并行起跑，取到消息后再等它
      // （渲染附件要用），不再把每个 agent 的 store 读排在消息查询前面。
      final workspaceUris = _refreshWorkspaceUris();

      final windowLimit = _dbWindowLimit();
      final loadedMessages = List<Message>.from(
        await chatService.loadLocalChannelMessages(
          currentChannelId!,
          limit: windowLimit,
        ),
      );

      // 进页收信改到输入框解锁之后：信箱 HTTP 最长 15s，之前会把
      // isLoading 一直拉着，发送按钮转圈、输入框不可用。
      final inboxAgents = <RemoteAgent>[];
      if (isGroupMode) {
        inboxAgents.addAll(groupAgents);
      } else if (resolvedAgent != null) {
        inboxAgents.add(resolvedAgent);
      }

      await workspaceUris;
      _installLoadedMessages(loadedMessages);
      // 条数先看本机。主机 count 跟在历史页后面，不挡这一帧。
      await _refreshLocalHasMoreOlderMessages();
      _reapplyCachedSessionPouchImages();
      final channelId = currentChannelId!;
      // 本机加载完就解锁输入框：主机那一页（外网代理下数秒）只决定消息区
      // 显示内容还是空状态，不该再把发送按钮卡成转圈。
      final hostHistory = ChatLoadChannelPlanner.decideHostHistory(
        hasLocalMessages: messages.isNotEmpty,
        hostHasNoRecord: chatService.isFreshLocalChannel(channelId),
      );
      isLoading = false;
      // 等主机那一页时先压住「还没有消息」，避免空会话闪一下。
      awaitingHostHistory = hostHistory == ChatHostHistoryAction.pullAndWait;
      _notify();
      switch (hostHistory) {
        case ChatHostHistoryAction.skip:
          // 本机刚建、还没发给主机的会话，主机那边一定没有记录。
          unawaited(_refreshSessionPouchImages(epoch, channelId));
          break;
        case ChatHostHistoryAction.pullInBackground:
          unawaited(_pullHostHistory(
            epoch: epoch,
            channelId: channelId,
            waitsForHost: false,
            peerAgent: resolvedAgent,
          ));
        case ChatHostHistoryAction.pullAndWait:
          unawaited(_pullHostHistory(
            epoch: epoch,
            channelId: channelId,
            waitsForHost: true,
            peerAgent: resolvedAgent,
          ));
      }

      // 进入任何 peer agent 会话都预热：进程被空闲回收后，重进历史会话
      // 也要能提前把 ACP 进程起回来，别让首条消息撞上冷启动。
      // warmSession 在主机侧有去重（已有进程直接返回），不会重复起。
      if (!isGroupMode &&
          resolvedAgent != null &&
          resolvedAgent.isPeerAgent &&
          !relaysHostSheTurn(resolvedAgent)) {
        unawaited(PeerAgentClientService.instance.warmSession(
          agent: resolvedAgent,
          channelId: channelId,
        ));
      }

      await PendingApprovalHub.instance.reconcileForChannel(
        currentChannelId!,
        messages,
      );

      markMessagesAsReadIfAtBottom();

      // 若用户正在上翻查看历史（如流式回合结束触发的 loadMessages），保留视口位置，不强拉回底部。
      _emit(RequestScrollToBottomEvent(force: !isUserScrolledUp));

      if (!isGroupMode) {
        reattachToActiveTask();
      }
      // 离开前回合内收到、还没收场的提问 / 审批卡：历史装好之后再补，
      // 构造时的那次补投早于载入，会被整表安装盖掉。
      unawaited(replayOpenInteractionsAfterLoad());
      if (isGroupMode) {
        reattachToGroupActiveTasks();
        _reattachPendingPlanApproval();
        // 进程被杀后内存编排循环消亡：检查群工作空间最新编排状态，
        // 非终态时提示用户「发消息即可从断点继续」（幂等，同一轮次只提示一次）。
        // 切群再回来时循环仍在 ChatService 里，这里会直接跳过。
        await chatService
            .maybeNotifyInterruptedOrchestration(currentChannelId!);
        final interruptedInfo =
            chatService.getInterruptedTaskInfo(currentChannelId!);
        if (interruptedInfo != null) {
          chatService.clearInterruptedTaskInfo(currentChannelId!);
          await reloadMessagesFromDB();
          _emit(ShowRetrySnackBarEvent(
            'chat_connectionInterrupted',
            'chat_connectionInterruptedRetry',
            interruptedInfo,
          ));
        }
      }
      // 消息装好之后立刻对账一次卡片有效性，之后每 15 秒复查；
      // 切走 / dispose 会取消（见 stopCardValidityWatch）。
      startCardValidityWatch();
    } catch (e) {
      isLoading = false;
      // 加载失败就别再压着空状态了——主机那一页不会来了。
      awaitingHostHistory = false;
      _notify();
      _emit(ShowErrorSnackBarEvent('chat_loadFailed:$e'));
    }
  }

  /// 原位切换到 [channelId]（桌面停靠面板点击会话）。保持本 controller 与
  /// 页面的面板子树存活，只拆 channel 级 UI 挂接与回合状态，然后复用
  /// [loadMessages] 的完整加载路径（decideChannel 见 currentChannelId
  /// 非空即 keepCurrent）。草稿由调用方（屏幕层）负责保存/恢复。
  ///
  /// 与 dispose() 的语义对齐：
  /// - 只 detach 任务/工作流 UI，不 cancel——旧频道回合后台继续跑，
  ///   用户切回时 reattach 接管；
  /// - 不清 messageQueue（按频道存放在 ChatService 侧，随新频道 getter
  ///   自动切换，loadMessages 末尾排空）；
  /// - 不碰 controller 生命周期级资源（_healthCheckTimer、_peerConnSub、
  ///   _orphanApprovalSub、_eventController、contentListenable）。
  Future<void> switchChannel(String channelId) async {
    final oldChannelId = currentChannelId;
    if (oldChannelId == null || oldChannelId == channelId) return;

    // 离开旧会话就不再替它轮询卡片；loadMessages 末尾会重新起一个。
    stopCardValidityWatch();

    // 1. 先把旧会话在途正文落进本机库，再拆 UI。桌面切换会拆掉当前页，
    //    没落库的流式气泡不会出现在下一页读到的缓存里。
    await chatService.flushInFlightDmPartial(channelId: oldChannelId);
    await chatService.flushInFlightGroupPartials(channelId: oldChannelId);
    chatService.detachTaskUI(oldChannelId);
    chatService.detachGroupTaskUI(oldChannelId);

    // 2. 作废旧编排代际：旧回合的 finally / 流式回调全部变 no-op
    //    （与 stopStreaming 同款，见 GroupTurnGate 注释）。
    groupTurnGate.invalidate();

    // A6-2：这个 id 属于旧频道的运行中回合。留着它，在新频道按停止会把
    // 旧会话的 flow turn id 当成本频道的发出去（误停 A / 发到错误主机）。
    _runtimeActiveTurnId = null;

    // 3. 清 DM 流式会话，且不触发 deferred-reload 链：必须先复位标志再
    //    clear()——clear() 会调 onClear → _onStreamingSessionCleared →
    //    reloadMessagesFromDB()，否则会在新频道上误跑一次 reconcile。
    _dmReconcileAfterStreaming = false;
    _dmReconcileFallbackTimer?.cancel();
    streaming.clear();

    // 4. 复位群回合状态：不 cancel 共享 token（与 dispose 一致，旧回合
    //    后台继续），只补完挂起的交互 Completer 防悬空。
    groupStreamingMessageIds.clear();
    groupTurn.clear();
    respondingAgentNames.clear();
    for (final e in pendingGroupInteractions.values) {
      if (!e.result.isCompleted) e.result.complete(null);
    }
    pendingGroupInteractions.clear();
    isProcessing = false;
    acpCancellationToken = null;

    // 5. 取消 channel 级订阅（loadMessages 内会全部重建，此处只为断开
    //    旧频道的写入路径）。
    _channelUpdateSub?.cancel();
    _channelUpdateSub = null;
    _agentTaskCompletionSub?.cancel();
    _agentTaskCompletionSub = null;
    if (_typingListener != null) {
      chatService.typingChannelIds.removeListener(_typingListener!);
      _typingListener = null;
    }

    // 7. 复位会话级 UI 态：loadMessages 首次 _notify 前不会清这些字段。
    //    isGroupMode / sourceDeviceLabel 由 loadMessages 按频道元数据重推。
    replyingToMessage = null;
    replyQuoteText = null;
    highlightedMessageId = null;
    hasMoreOlderMessages = false;
    mentionOnlyMode = false;
    dmSystemPrompt = null;
    sourceGroupChannelId = null;
    sourceGroupName = null;
    sourceSheChannelId = null;
    groupChannel = null;
    groupAgents = [];
    groupAdminAgentId = null;

    // 8. 换频道并清空消息（messageIdMap 同步清空：DM merge 路径按
    //    from.id 折叠占位，带着旧列表跑会把旧频道占位并进新频道气泡）。
    currentChannelId = channelId;
    isUserScrolledUp = false;
    messages = [];
    rebuildMessageIdMap();
    _cachedPouchChannel = null;
    _cachedPouchFiles = const [];
    _cachedPouchUris = const {};

    // 9. 正常加载新频道：末尾会 reattach 活跃任务、恢复工作流上下文、
    //    排空新频道队列并发 RequestScrollToBottomEvent(force: true)。
    await loadMessages();
  }

  @override
  Future<int> loadOlderMessages() async {
    final channelId = currentChannelId;
    if (channelId == null) return 0;
    if (!hasMoreOlderMessages || isLoadingOlderMessages) return 0;
    if (messages.isEmpty) return 0;

    isLoadingOlderMessages = true;
    olderMessagesLoading.value = true;
    var added = 0;
    var pouchChanged = false;

    try {
      Message? oldest;
      for (final message in messages) {
        if (message.id.startsWith(pouchAttachmentMessagePrefix)) continue;
        oldest = message;
        break;
      }
      if (oldest == null) return 0;
      final beforeCreatedAt =
          await localDatabaseService.getMessageCreatedAt(oldest.id) ??
              messageCreatedAt(
                DateTime.fromMillisecondsSinceEpoch(oldest.timestampMs),
              );
      if (currentChannelId != channelId) return 0;
      final older = await chatService.loadOlderChannelMessages(
        channelId,
        beforeCreatedAt: beforeCreatedAt,
        limit: ChatMessageWindow.pageSize,
      );
      if (currentChannelId != channelId) return 0;

      final fresh = <Message>[];
      for (final m in older) {
        if (messageIdMap.containsKey(m.id)) continue;
        fresh.add(m);
      }

      if (fresh.isNotEmpty) {
        messages.insertAll(0, fresh);
        for (final m in fresh) {
          messageIdMap[m.id] = m;
        }
      }
      added = fresh.length;

      // 满页说明更早的记录可能还在，图片仍限制在已载入的时间范围内。
      hasMoreOlderMessages = older.length >= ChatMessageWindow.pageSize;
      pouchChanged = _applyCachedSessionPouchImages();
      return added;
    } catch (e) {
      LoggerService().warning(
        'loadOlderMessages failed: $e',
        tag: 'ChatController',
        error: e,
      );
      return 0;
    } finally {
      isLoadingOlderMessages = false;
      olderMessagesLoading.value = false;
      if (added > 0 || pouchChanged) _notify();
    }
  }

  /// 把一页查询结果装进列表，并接上还在流式输出的占位。
  void _installLoadedMessages(List<Message> loadedMessages) {
    if (isGroupMode) {
      messages = loadedMessages;
    } else {
      _mergeDmStreamingPlaceholders(
        loadedMessages,
        preserveInMemoryHistory: true,
      );
    }
    rebuildMessageIdMap();
    // 占位若被 merge 折叠进 DB 行（id 改名），立即回指锚点，恢复
    // streaming 标记与后续 chunk 的应用目标。
    streaming.repointAnchor(messages);
    // 锚点已不在 messages（占位被替换且无宿主可回指）且没有存活任务 →
    // 孤儿 streaming 会话。留着会让 streaming.isActive 永远为 true，
    // 后续 reloadMessagesFromDB 全部被 defer（UI 卡「等待回复」，
    // 重进才恢复）。活回合由后面的 reattachToActiveTask 重新 begin。
    final channelId = currentChannelId;
    if (channelId != null &&
        streaming.isOrphan(
          messages: messages,
          hasLiveTask: _hasLiveDmTurn(channelId),
        )) {
      streaming.clear();
    }
    _expireStaleCliApprovalCards();
    _adoptHubLiveMirror();
  }

  /// 本机页先上屏。主机最近一页回来再合并。本机为空时先要一小段预览再补全页。
  ///
  /// [waitsForHost] 表示这一趟挡着「还没有消息」空状态（[awaitingHostHistory]）：
  /// 本机是空的，主机那一页没回来之前不知道是真没有还是还没到。输入框不受影响，
  /// 它只跟本机加载绑定。
  /// `psess_` 壳是主机同步下来的会话：正文在 AgentSessionStore，而不是惜宝的
  /// ChatLog。`pouch_chat_read` 只查 ChatLog，拿它拉这类会话永远返回空页 ——
  /// 从抽屉进一条还在跑的工作流会话就成了「一条消息都没有」（提问没镜像，
  /// 最终回复又要等回合收尾才落库）。改走 `agent_session_history_req`；
  /// 拿不到主机路由时退回原路径，不让判定失败变成硬失败。
  Future<void> _pullHostHistory({
    required int epoch,
    required String channelId,
    required bool waitsForHost,
    RemoteAgent? peerAgent,
  }) async {
    var released = !waitsForHost;
    try {
      if (usesSyncedPeerHistoryChannel(channelId) &&
          await _mirrorSyncedPeerHistory(
            epoch: epoch,
            channelId: channelId,
            agent: peerAgent,
          )) {
        return;
      }
      if (!_hostHistoryStillCurrent(epoch, channelId)) return;
      if (waitsForHost) {
        final preview = await chatService.readHostChannelMessages(
          channelId: channelId,
          limit: ChatMessageWindow.hostPreviewLimit,
          compact: true,
        );
        if (!_hostHistoryStillCurrent(epoch, channelId)) return;
        if (preview != null && preview.isNotEmpty) {
          _mergeHostIntoView(preview);
        }
        awaitingHostHistory = false;
        released = true;
        _notify();
        if (messages.isNotEmpty) {
          _emit(RequestScrollToBottomEvent(force: true));
        }
        // 预览没回来就别马上再要更大的一页，否则失败要连等两个超时。
        if (preview == null || preview.isEmpty) return;
      }

      final page = await chatService.readHostChannelMessages(
        channelId: channelId,
        limit: ChatMessageWindow.initialLimit,
      );
      if (!_hostHistoryStillCurrent(epoch, channelId)) return;
      if (page != null && page.isNotEmpty) {
        _mergeHostIntoView(page);
        _notify();
        // 人还在底部就跟上新进来的主机记录。已经往上翻了就不动。
        _emit(RequestScrollToBottomEvent(force: waitsForHost));
        await PendingApprovalHub.instance.reconcileForChannel(
          channelId,
          messages,
        );
      }
      if (_hostHistoryStillCurrent(epoch, channelId)) {
        await _refreshHasMoreOlderMessages();
      }
    } catch (e, st) {
      LoggerService().warning(
        'host history pull failed: $e\n$st',
        tag: 'ChatController',
        error: e,
      );
    } finally {
      if (_hostHistoryStillCurrent(epoch, channelId)) {
        unawaited(_refreshSessionPouchImages(epoch, channelId));
      }
      if (!released && _hostHistoryStillCurrent(epoch, channelId)) {
        awaitingHostHistory = false;
        _notify();
      }
    }
  }

  /// 首屏直接拉主机会话库（而不是惜宝 ChatLog），把提问 / 已落库的消息 /
  /// 运行中的流式占位镜像回本机。之后主机再来 `message.created` 会走常规
  /// 增量刷新，这里只负责「刚进页就有东西看」。
  ///
  /// 返回 false 表示这条会话拿不到可用的主机路由 / agent id，调用方应退回
  /// 原来的 ChatLog 路径，而不是把空状态一直挂着。
  Future<bool> _mirrorSyncedPeerHistory({
    required int epoch,
    required String channelId,
    required RemoteAgent? agent,
  }) async {
    // 内置惜宝 / 老数据可能没有 remoteAgentId；agent 行 id 本身就是主机用来
    // 查会话库的 agent id（`she-builtin-agent-001` / peer agent 的 hub id）。
    final remoteAgentId = agent?.remoteAgentId?.isNotEmpty == true
        ? agent!.remoteAgentId!
        : (agent?.id ?? '');
    var peerId = agent?.sourcePeerId ?? '';
    if (peerId.isEmpty) {
      try {
        final route = await PouchTurnRelay.currentRoute();
        if (!route.runLocal) peerId = route.hostPeerId ?? '';
      } catch (_) {
        // 没登录 / 本机就是主机：发不出 agent_session_history_req，交给回退。
      }
    }
    if (peerId.isEmpty || remoteAgentId.isEmpty) return false;
    final localAgentId = agent?.id ?? remoteAgentId;
    final written = await PeerAgentClientService.instance.syncHistory(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      localAgentId: localAgentId,
      agentName: agent?.name ?? '',
      channelId: channelId,
      userId: getUserId(),
      userName: getUserName(),
    );
    if (!_hostHistoryStillCurrent(epoch, channelId)) return true;
    if (written <= 0) {
      // 空页 / 请求失败：这条会话可能并不是主机会话库里的会话（群、IDE、
      // 委派、惜宝普通 DM），或者主机还没连上。退回原来的 ChatLog 路径，
      // 不能因为判定过宽就把本来能读到历史的会话变成硬空页。
      return false;
    }
    await reloadMessagesFromDB();
    // 历史是异步落库的：loadMessages() 里那次补投与剪枝跑在它之前，拿到的
    // 还是空窗口。以重装后的 messages 再跑一遍，待答卡片和过期审批才对得上。
    await PendingApprovalHub.instance.reconcileForChannel(channelId, messages);
    unawaited(replayOpenInteractionsAfterLoad());
    await _refreshHasMoreOlderMessages();
    _notify();
    // 这段历史是进页后异步补回来的，用户可能已经往上翻旧消息了。和首屏加载
    // 用同一口径：force 会把 _isUserScrolledUp 清掉并强制跳到底部，把人从正在
    // 读的位置拽走。
    _emit(RequestScrollToBottomEvent(force: !isUserScrolledUp));
    return true;
  }

  bool _hostHistoryStillCurrent(int epoch, String channelId) =>
      epoch == _messageLoadEpoch && currentChannelId == channelId;

  /// 会话储物袋里已经有、但聊天记录还没引用的附件，补进气泡。
  ///
  /// 手机发出的图片会先写进主机袋子。消息如果没带上引用，PC 打开同一会话
  /// 只能在储物袋里看到文件。这里用和抽屉「储物袋」相同的目录，把缺的补上。
  Future<void> _refreshSessionPouchImages(int epoch, String channelId) async {
    if (!_hostHistoryStillCurrent(epoch, channelId)) return;
    try {
      final target = await _sessionAttachmentTarget();
      if (target == null || !_hostHistoryStillCurrent(epoch, channelId)) {
        return;
      }
      final store = await StoreService.instance.scopeStore();
      if (!_hostHistoryStillCurrent(epoch, channelId)) return;
      final entries = await store.listChildren(target.scope, path: target.path);
      if (!_hostHistoryStillCurrent(epoch, channelId)) return;
      final prefix = target.path.trim().replaceAll(RegExp(r'^/+|/+$'), '');
      final files = <SessionPouchFile>[];
      final uris = <String, String>{};
      for (final entry in entries) {
        if (entry.isDir) continue;
        final path = entry.path.trim().replaceAll(RegExp(r'^/+'), '');
        if (path.isEmpty) continue;
        if (prefix.isNotEmpty &&
            path != prefix &&
            !path.startsWith('$prefix/')) {
          continue;
        }
        files.add(SessionPouchFile(
          path: path,
          size: entry.size,
          mtimeMs: _epochMs(entry.mtimeMs),
        ));
        uris[path] = store.uriFor(target.scope, path).format();
      }
      _cachedPouchChannel = channelId;
      _cachedPouchFiles = files;
      _cachedPouchUris = uris;
      if (_applyCachedSessionPouchImages()) _notify();
    } catch (error) {
      LoggerService().debug(
        'session pouch images skipped: $error',
        tag: 'ChatController',
      );
    }
  }

  /// 返回 true 表示气泡列表变了，调用方需要通知界面。
  @override
  bool _reapplyCachedSessionPouchImages() {
    if (_cachedPouchChannel != currentChannelId) return false;
    if (_cachedPouchFiles.isEmpty &&
        !messages.any((m) => m.id.startsWith(pouchAttachmentMessagePrefix))) {
      return false;
    }
    return _applyCachedSessionPouchImages();
  }

  /// 返回 true 表示气泡列表变了，调用方需要通知界面。
  bool _applyCachedSessionPouchImages() {
    final channelId = currentChannelId;
    if (channelId == null || channelId != _cachedPouchChannel) return false;
    final withoutSynthetic = [
      for (final message in messages)
        if (!message.id.startsWith(pouchAttachmentMessagePrefix)) message,
    ];
    final extra = messagesForUnreferencedPouchFiles(
      existing: withoutSynthetic,
      files: _cachedPouchFiles,
      uriFor: (path) => _cachedPouchUris[path] ?? '',
      channelId: channelId,
      userId: getUserId(),
      userName: getUserName(),
      oldestIncludedMs: _oldestLoadedMessageMs(withoutSynthetic),
    );
    if (_sameSyntheticIds(messages, extra)) return false;
    messages = [...withoutSynthetic, ...extra];
    sortMessagesByTime(messages);
    rebuildMessageIdMap();
    return true;
  }

  bool _sameSyntheticIds(List<Message> current, List<Message> extra) {
    if (extra.isEmpty) {
      return !current.any((m) => m.id.startsWith(pouchAttachmentMessagePrefix));
    }
    final currentById = <String, Message>{
      for (final message in current)
        if (message.id.startsWith(pouchAttachmentMessagePrefix))
          message.id: message,
    };
    if (currentById.length != extra.length) return false;
    for (final message in extra) {
      final existing = currentById[message.id];
      if (existing == null) return false;
      if (existing.timestampMs != message.timestampMs) return false;
      if (existing.from.id != message.from.id) return false;
      if (existing.from.name != message.from.name) return false;
      if (existing.metadata?['pouch_uri'] != message.metadata?['pouch_uri']) {
        return false;
      }
    }
    return true;
  }

  /// 还有更早的消息没载入时，不把窗口之前的图片插到列表头顶。
  /// 历史已经到头则返回 null，早于第一条消息的图片也显示。
  int? _oldestLoadedMessageMs(List<Message> persisted) {
    if (!hasMoreOlderMessages) return null;
    int? oldest;
    for (final message in persisted) {
      final id = message.id;
      if (id.startsWith('streaming_') ||
          id.startsWith('group_streaming_') ||
          id.startsWith('hint_') ||
          id.startsWith('hub-live-')) {
        continue;
      }
      final ms = message.timestampMs;
      if (oldest == null || ms < oldest) oldest = ms;
    }
    return oldest;
  }

  int _epochMs(int raw) {
    if (raw > 0 && raw < 100000000000) return raw * 1000;
    return raw;
  }

  /// 和抽屉里「储物袋」打开的是同一目录。
  Future<ChatStorageOpenTarget?> _sessionAttachmentTarget() async {
    final channelId = currentChannelId;
    if (channelId == null || channelId.isEmpty) return null;
    if (isGroupMode) {
      return resolveChatStorageOpen(
        group: true,
        channelId: channelId,
        sessionId: GroupSessionSelection.of(channelId) ?? '',
      );
    }
    final id = agentId;
    if (id == null || id.isEmpty) return null;
    final stored = await localDatabaseService.getRemoteAgentById(id);
    final hostShe = stored != null && relaysHostSheTurn(stored);
    final identity = resolveChatStorageIdentity(
      agentId: stored?.id ?? id,
      channelId: channelId,
      hostTurn: stored == null || stored.isLocal || hostShe,
      hostShe: hostShe,
      remoteAgentId: stored?.remoteAgentId,
      hostSheAgentId: stored == null ? null : hostSheTurnAgentId(stored),
    );
    return resolveChatStorageOpen(
      group: false,
      agentId: identity.agentId,
      channelId: identity.channelId,
    );
  }

  void _mergeHostIntoView(List<Message> hostMessages) {
    messages = mergeHostAndLocalMessages(
      List<Message>.from(messages),
      hostMessages,
    );
    // 主机在活回合开始时会生成 hub-live-* 空占位；内存里已有本轮
    // streaming_* 气泡时留着它会多出一个重复的「正在输入」。只做这一项
    // 过滤，不再跑整次 reconcile —— 二次合并会让旧本地行盖掉主机订正，
    // 也可能把 host 下来的 peer_approval_* 审批卡滤掉。
    final streamingAgentIds = <String>{
      for (final m in messages)
        if (ChatMessageReconciler.isDmStreamingId(m.id) && m.from.isAgent)
          m.from.id,
    };
    if (streamingAgentIds.isNotEmpty) {
      messages = [
        for (final m in messages)
          if (!m.id.startsWith('hub-live-') ||
              !streamingAgentIds.contains(m.from.id))
            m,
      ];
    }
    rebuildMessageIdMap();
    streaming.repointAnchor(messages);
    final channelId = currentChannelId;
    if (channelId != null &&
        streaming.isOrphan(
          messages: messages,
          hasLiveTask: _hasLiveDmTurn(channelId),
        )) {
      streaming.clear();
    }
    _expireStaleCliApprovalCards();
    _adoptHubLiveMirror();
    _applyCachedSessionPouchImages();
  }

  Future<void> _refreshLocalHasMoreOlderMessages() async {
    final channelId = currentChannelId;
    if (channelId == null) {
      hasMoreOlderMessages = false;
      return;
    }
    final total = await chatService.countLocalChannelMessages(channelId);
    hasMoreOlderMessages = total > _persistedMessageCount();
  }

  int _persistedMessageCount() {
    return messages.where((m) {
      final id = m.id;
      return !id.startsWith(pouchAttachmentMessagePrefix) &&
          !id.startsWith('streaming_') &&
          !id.startsWith('group_streaming_') &&
          !id.startsWith('hint_');
    }).length;
  }

  @override
  Future<void> _refreshHasMoreOlderMessages() async {
    final channelId = currentChannelId;
    if (channelId == null) {
      hasMoreOlderMessages = false;
      return;
    }
    try {
      final total = await chatService.countChannelMessages(channelId);
      // 内存里可能有还没落库的流式占位，条数对比时去掉。
      hasMoreOlderMessages = total > _persistedMessageCount();
    } catch (_) {
      hasMoreOlderMessages = messages.length >= ChatMessageWindow.initialLimit;
    }
  }

  /// 解析当前会话的来源设备标签。
  ///
  /// 覆盖两类「来自配对设备」的会话：
  /// - **Host 侧入站会话**（`peer__{peerId}__{agentId}`）：从 channel 成员中取出
  ///   `peer:{peerId}` 成员，按 peerId 查配对设备名；查不到时回退到 channel 名称中
  ///   `← ` 之后的部分。
  /// - **Client 侧访问对端分享的 agent**（普通 `dm_` channel，agent 为 peer 类型）：
  ///   从 agent 成员对应的 [RemoteAgent.sourcePeerId] 实时查配对设备名，回退到
  ///   [RemoteAgent.sourcePeerName] 快照。
  ///
  /// 都解析不到时返回 null。
  Future<String?> _resolveSourceDeviceLabel(Channel channel) async {
    if (isPeerAgentChannel(channel.id)) {
      return _resolveHostInboundDeviceLabel(channel);
    }
    return _resolveClientPeerAgentDeviceLabel(channel);
  }

  /// Host 侧：本机被某配对设备访问时的入站会话来源设备名。
  Future<String?> _resolveHostInboundDeviceLabel(Channel channel) async {
    final peers = await _peerDeviceEntries();
    return PeerDeviceLabelResolver.hostInboundLabel(
      channel: channel,
      peers: peers,
    );
  }

  /// Client 侧：当前 DM 会话访问的是对端分享的 peer agent 时的来源设备名。
  Future<String?> _resolveClientPeerAgentDeviceLabel(Channel? channel) async {
    final targetAgentId = PeerDeviceLabelResolver.clientAgentId(
      channel: channel,
      fallbackAgentId: agentId,
    );
    if (targetAgentId == null) return null;

    try {
      final agent =
          await localDatabaseService.getRemoteAgentById(targetAgentId);
      if (agent == null) return null;
      final peers = await _peerDeviceEntries();
      return PeerDeviceLabelResolver.clientPeerAgentLabel(
        isPeerAgent: agent.isPeerAgent,
        isShe: relaysHostSheTurn(agent),
        sourcePeerId: agent.sourcePeerId,
        sourcePeerNameSnapshot: agent.sourcePeerName,
        peers: peers,
      );
    } catch (_) {}
    return null;
  }

  Future<List<({String id, String deviceName})>> _peerDeviceEntries() async {
    try {
      final peers = await PeerStorageService().loadAllPeers();
      return [
        for (final p in peers) (id: p.id, deviceName: p.deviceName),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// 本地历史已经上屏、输入框已解锁之后再拉信箱。新回复到了再补进列表，
  /// 不替换当前列表，避免这段等待期间用户发出的消息被盖掉。
  /// 频道解析出来后立刻用本地在线状态结束「连接中」，不必等消息加载。
  void _rememberStatusAgent(Channel? channel) {
    if (isGroupMode) return;
    final id = agentId ??
        (channel == null
            ? null
            : ChatLoadChannelPlanner.firstAgentMemberId(channel));
    if (id == null || id.isEmpty) return;
    _statusAgentId = id;
    unawaited(refreshAgentStatus());
  }
}

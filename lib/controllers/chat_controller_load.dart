part of 'chat_controller.dart';

// ---------------------------------------------------------------------------
// Message loading
// ---------------------------------------------------------------------------

mixin _LoadOps on _ChatControllerBase {
  /// 进页加载代际。信箱拉取改到输入框解锁之后，切会话时用它丢掉过期结果。
  int _messageLoadEpoch = 0;

  /// Cursor used when older-history pages contain only already-loaded rows.
  /// Without it, a duplicate-only full page would either repeat forever or
  /// hide still-older rows.
  String? _olderHistoryCursorBefore;
  String? _olderHistoryCursorChannelId;
  final Set<String> _olderHistorySkippedIds = <String>{};
  int _olderHistoryLimitBonus = 0;
  bool _olderHistoryCursorExhausted = false;
  int _olderHistoryStateEpoch = 0;
  int _olderHistoryLoadGeneration = 0;
  int _localHasMoreRefreshEpoch = 0;
  int _remoteHasMoreRefreshEpoch = 0;
  int _lastRemoteHasMoreRefreshCompletedEpoch = 0;
  bool _pendingHasMoreRefreshLocal = false;
  bool _pendingHasMoreRefreshRemote = false;

  /// One duplicate-only page expands the next query instead of chaining remote
  /// reads. Keep a hard ceiling so a large same-timestamp batch cannot grow a
  /// query to thousands of hydrated rows.
  static const int _maxOlderHistoryPageLimit = ChatMessageWindow.pageSize * 4;
  int get _olderHistoryPageLimit {
    final requested =
        ChatMessageWindow.pageSize + _olderHistoryLimitBonus;
    return requested > _maxOlderHistoryPageLimit
        ? _maxOlderHistoryPageLimit
        : requested;
  }

  void _clearOlderHistoryCursor() {
    // This only clears local paging state; it must not invalidate count
    // refreshes that are still in flight.
    _olderHistoryCursorBefore = null;
    _olderHistoryCursorChannelId = null;
    _olderHistorySkippedIds.clear();
    _olderHistoryLimitBonus = 0;
    _olderHistoryCursorExhausted = false;
  }

  void _bumpOlderHistoryStateEpoch() => _olderHistoryStateEpoch++;

  bool _olderPageStillCurrent(String channelId, int loadGeneration) =>
      currentChannelId == channelId &&
      loadGeneration == _olderHistoryLoadGeneration;

  bool _olderPageDataStillCurrent(
    String channelId,
    int loadGeneration,
    int stateEpoch,
  ) =>
      _olderPageStillCurrent(channelId, loadGeneration) &&
      stateEpoch == _olderHistoryStateEpoch;

  String _inclusiveCreatedAtCursor(Message message, String? storedCreatedAt) {
    final parsed = storedCreatedAt == null
        ? null
        : DateTime.tryParse(storedCreatedAt)?.toUtc();
    final base = parsed ??
        DateTime.fromMillisecondsSinceEpoch(
          message.timestampMs,
          isUtc: true,
        );
    // `getChannelMessagesBefore` uses a strict `<`; adding 1ms makes the
    // query inclusive of every row sharing the original created_at timestamp.
    return messageCreatedAt(base.add(const Duration(milliseconds: 1)));
  }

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
    _clearOlderHistoryCursor();
    _bumpOlderHistoryStateEpoch();
    _olderHistoryLoadGeneration++;
    // A stale older-page task will skip its finally cleanup by generation;
    // clear the shared loading state here so a reload cannot wedge paging.
    isLoadingOlderMessages = false;
    _pendingHasMoreRefreshLocal = false;
    _pendingHasMoreRefreshRemote = false;
    if (!_disposed) olderMessagesLoading.value = false;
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

    // A paging request from the old channel must not keep the new channel's
    // has-more refreshes behind an `isLoadingOlderMessages` guard.
    isLoadingOlderMessages = false;
    if (!_disposed) olderMessagesLoading.value = false;
    _clearOlderHistoryCursor();
    _bumpOlderHistoryStateEpoch();
    _olderHistoryLoadGeneration++;
    _localHasMoreRefreshEpoch++;
    _remoteHasMoreRefreshEpoch++;
    _lastRemoteHasMoreRefreshCompletedEpoch++;
    _pendingHasMoreRefreshLocal = false;
    _pendingHasMoreRefreshRemote = false;
    hasMoreOlderMessages = false;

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
    //    isGroupMode 由 loadMessages 按频道元数据重推。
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
    // Search results are a non-contiguous window; never append older transcript
    // rows while a query is installed, even after isSearching has returned to false.
    if (searchQuery.isNotEmpty || isSearching) return 0;
    if (!hasMoreOlderMessages || isLoadingOlderMessages) return 0;
    if (messages.isEmpty) return 0;

    // Invalidate any in-flight background count refresh; paging owns the
    // duplicate cursor and has-more state until this call finishes.
    _bumpOlderHistoryStateEpoch();
    final stateEpochAtStart = _olderHistoryStateEpoch;
    final loadGeneration = ++_olderHistoryLoadGeneration;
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
      String beforeCreatedAt;
      if (_olderHistoryCursorChannelId == channelId &&
          _olderHistoryCursorBefore != null) {
        beforeCreatedAt = _olderHistoryCursorBefore!;
      } else {
        _clearOlderHistoryCursor();
        final storedCreatedAt =
            await localDatabaseService.getMessageCreatedAt(oldest.id);
        beforeCreatedAt =
            _inclusiveCreatedAtCursor(oldest, storedCreatedAt);
      }
      if (!_olderPageDataStillCurrent(channelId, loadGeneration, stateEpochAtStart)) return 0;

      // One page per click. Duplicate-only pages expand the inclusive cursor's
      // limit instead of chaining four potentially slow remote reads.
      final requestedLimit = _olderHistoryPageLimit;
      final olderPage = await chatService.loadOlderChannelMessages(
        channelId,
        beforeCreatedAt: beforeCreatedAt,
        limit: requestedLimit,
      );
      if (!_olderPageDataStillCurrent(channelId, loadGeneration, stateEpochAtStart)) return 0;

      final knownIds = <String>{
        ...messageIdMap.keys,
        ..._olderHistorySkippedIds,
      };
      final fresh = <Message>[];
      for (final m in olderPage) {
        if (knownIds.add(m.id)) fresh.add(m);
      }

      void installFreshRows() {
        if (fresh.isEmpty) return;
        sortMessagesByTime(fresh);
        messages.insertAll(0, fresh);
        for (final m in fresh) {
          messageIdMap[m.id] = m;
        }
        _clearOlderHistoryCursor();
      }

      var exhaustedByCursorCeiling = false;
      if (fresh.isNotEmpty) {
        installFreshRows();
      } else {
        // Keep the inclusive timestamp cursor and grow the page within a hard
        // ceiling until the duplicate block plus older rows fit in one query.
        if (_olderHistorySkippedIds.length < 500) {
          for (final m in olderPage) {
            if (_olderHistorySkippedIds.length >= 500) break;
            _olderHistorySkippedIds.add(m.id);
          }
        }
        const maxBonus =
            _maxOlderHistoryPageLimit - ChatMessageWindow.pageSize;
        _olderHistoryLimitBonus =
            (_olderHistoryLimitBonus + olderPage.length)
                .clamp(0, maxBonus)
                .toInt();
        if (olderPage.isNotEmpty) {
          final oldestInPage = olderPage.reduce(
            (a, b) => a.timestampMs <= b.timestampMs ? a : b,
          );
          final storedCreatedAt = await localDatabaseService
              .getMessageCreatedAt(oldestInPage.id);
          if (!_olderPageDataStillCurrent(channelId, loadGeneration, stateEpochAtStart)) return 0;
          _olderHistoryCursorBefore =
              _inclusiveCreatedAtCursor(oldestInPage, storedCreatedAt);
          _olderHistoryCursorChannelId = channelId;
          // Without a (created_at,rowid) keyset cursor, stop at the hard page
          // ceiling rather than hydrating the whole transcript. Keep the
          // exhausted marker until the message window is replaced.
          if (_olderHistoryPageLimit >= _maxOlderHistoryPageLimit) {
            exhaustedByCursorCeiling = true;
            _olderHistoryCursorExhausted = true;
          }
        }
      }
      added = fresh.length;
      final pageFull = olderPage.length >= requestedLimit;
      // The minimap listens to hasMoreOlderMessagesNotifier directly; no whole
      // controller/list rebuild is needed for this flag alone.
      hasMoreOlderMessages = pageFull && !exhaustedByCursorCeiling;
      if (!hasMoreOlderMessages && !exhaustedByCursorCeiling) {
        _clearOlderHistoryCursor();
      }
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
      // A stale paging task must not clear flags owned by a newer channel or
      // a newer load-older request.
      if (_olderPageStillCurrent(channelId, loadGeneration)) {
        isLoadingOlderMessages = false;
        if (!_disposed) {
          olderMessagesLoading.value = false;
          if (added > 0 || pouchChanged) _notify();
          final pendingLocal = _pendingHasMoreRefreshLocal;
          final pendingRemote = _pendingHasMoreRefreshRemote;
          _pendingHasMoreRefreshLocal = false;
          _pendingHasMoreRefreshRemote = false;
          if (pendingLocal) {
            unawaited(_refreshHasMoreCount(local: true, retry: false));
          }
          if (pendingRemote) {
            unawaited(_refreshHasMoreCount(local: false, retry: false));
          }
        }
      }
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

  int _hasMoreRefreshEpoch({required bool local}) =>
      local ? _localHasMoreRefreshEpoch : _remoteHasMoreRefreshEpoch;

  bool _hasMoreRefreshStillCurrent({
    required bool local,
    required String channelId,
    required int refreshEpoch,
    required int pagingEpoch,
    required List<Message> messagesAtStart,
    required int messageCountAtStart,
  }) {
    return currentChannelId == channelId &&
        refreshEpoch == _hasMoreRefreshEpoch(local: local) &&
        pagingEpoch == _olderHistoryStateEpoch &&
        !isLoadingOlderMessages &&
        identical(messages, messagesAtStart) &&
        messages.length == messageCountAtStart;
  }

  void _retryHasMoreRefreshAfterListChange({
    required bool local,
    required bool retry,
    required String channelId,
    required int refreshEpoch,
    required int pagingEpoch,
    required List<Message> messagesAtStart,
    required int messageCountAtStart,
  }) {
    // Retry at most once; a continuously changing list must not chain remote
    // count requests. Local and remote refreshes use independent epochs.
    final listChanged = !identical(messages, messagesAtStart) ||
        messages.length != messageCountAtStart;
    final pagingChanged = pagingEpoch != _olderHistoryStateEpoch;
    if (retry ||
        isSearching ||
        searchQuery.isNotEmpty ||
        currentChannelId != channelId ||
        refreshEpoch != _hasMoreRefreshEpoch(local: local) ||
        (!listChanged && !pagingChanged)) {
      return;
    }
    if (isLoadingOlderMessages) {
      if (local) {
        _pendingHasMoreRefreshLocal = true;
      } else {
        _pendingHasMoreRefreshRemote = true;
      }
      return;
    }
    unawaited(_refreshHasMoreCount(local: local, retry: true));
  }

  Future<void> _refreshLocalHasMoreOlderMessages() =>
      _refreshHasMoreCount(local: true, retry: false);

  @override
  Future<void> _refreshHasMoreOlderMessages() =>
      _refreshHasMoreCount(local: false, retry: false);

  Future<void> _refreshHasMoreCount({
    required bool local,
    required bool retry,
  }) async {
    final refreshEpoch = local
        ? ++_localHasMoreRefreshEpoch
        : ++_remoteHasMoreRefreshEpoch;
    final wasMore = hasMoreOlderMessages;
    final channelId = currentChannelId;
    if (channelId == null) {
      _applyHasMoreRefresh(false, wasMore: wasMore);
      return;
    }
    // Search results are non-contiguous and never support older paging.
    if (isSearching || searchQuery.isNotEmpty) {
      _applyHasMoreRefresh(false, wasMore: wasMore);
      return;
    }
    // Defer behind paging instead of dropping the refresh entirely.
    if (isLoadingOlderMessages) {
      if (local) {
        _pendingHasMoreRefreshLocal = true;
      } else {
        _pendingHasMoreRefreshRemote = true;
      }
      return;
    }
    final remoteStartedAtStart = _remoteHasMoreRefreshEpoch;
    final remoteCompletedAtStart =
        _lastRemoteHasMoreRefreshCompletedEpoch;
    final pagingEpoch = _olderHistoryStateEpoch;
    final messagesAtStart = messages;
    final messageCountAtStart = messages.length;
    try {
      final total = local
          ? await chatService.countLocalChannelMessages(channelId)
          : await chatService.countChannelMessages(channelId);
      if (!_hasMoreRefreshStillCurrent(
        local: local,
        channelId: channelId,
        refreshEpoch: refreshEpoch,
        pagingEpoch: pagingEpoch,
        messagesAtStart: messagesAtStart,
        messageCountAtStart: messageCountAtStart,
      )) {
        _retryHasMoreRefreshAfterListChange(
          local: local,
          retry: retry,
          channelId: channelId,
          refreshEpoch: refreshEpoch,
          pagingEpoch: pagingEpoch,
          messagesAtStart: messagesAtStart,
          messageCountAtStart: messageCountAtStart,
        );
        return;
      }
      _applyHasMoreCountResult(
        local: local,
        refreshEpoch: refreshEpoch,
        remoteStartedAtStart: remoteStartedAtStart,
        remoteCompletedAtStart: remoteCompletedAtStart,
        next: total > _persistedMessageCount(),
        wasMore: wasMore,
      );
    } catch (_) {
      if (!_hasMoreRefreshStillCurrent(
        local: local,
        channelId: channelId,
        refreshEpoch: refreshEpoch,
        pagingEpoch: pagingEpoch,
        messagesAtStart: messagesAtStart,
        messageCountAtStart: messageCountAtStart,
      )) {
        _retryHasMoreRefreshAfterListChange(
          local: local,
          retry: retry,
          channelId: channelId,
          refreshEpoch: refreshEpoch,
          pagingEpoch: pagingEpoch,
          messagesAtStart: messagesAtStart,
          messageCountAtStart: messageCountAtStart,
        );
        return;
      }
      _applyHasMoreCountResult(
        local: local,
        refreshEpoch: refreshEpoch,
        remoteStartedAtStart: remoteStartedAtStart,
        remoteCompletedAtStart: remoteCompletedAtStart,
        next: messages.length >= ChatMessageWindow.initialLimit,
        wasMore: wasMore,
      );
    }
  }

  void _applyHasMoreCountResult({
    required bool local,
    required int refreshEpoch,
    required int remoteStartedAtStart,
    required int remoteCompletedAtStart,
    required bool next,
    required bool wasMore,
  }) {
    // A local count must not overwrite a remote count that started or finished
    // while it was in flight; remote host history is authoritative.
    if (local &&
        (_remoteHasMoreRefreshEpoch != remoteStartedAtStart ||
            _lastRemoteHasMoreRefreshCompletedEpoch !=
                remoteCompletedAtStart)) {
      return;
    }
    if (!local) {
      _lastRemoteHasMoreRefreshCompletedEpoch = refreshEpoch;
    }
    _applyHasMoreRefresh(next, wasMore: wasMore);
  }

  void _applyHasMoreRefresh(bool next, {bool? wasMore}) {
    final previous = wasMore ?? hasMoreOlderMessages;
    // A cursor that hit the same-timestamp ceiling cannot be safely restarted
    // by a count refresh; only a new message window clears that marker.
    final effectiveNext = next && !_olderHistoryCursorExhausted;
    if (!effectiveNext) {
      if (!_olderHistoryCursorExhausted) _clearOlderHistoryCursor();
    } else if (!previous) {
      // Fresh false→true transition starts from the current oldest row.
      _clearOlderHistoryCursor();
    }
    hasMoreOlderMessages = effectiveNext;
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
  void onMessageWindowReplaced() {
    // Any whole-window replacement (search/quote jump, reconcile, reload)
    // invalidates a cursor derived from the previous oldest row.
    _clearOlderHistoryCursor();
    _bumpOlderHistoryStateEpoch();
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

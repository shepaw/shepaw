import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../controllers/chat_controller.dart';
import '../../models/channel.dart';
import '../../services/local_database_service.dart';
import '../../utils/layout_utils.dart';
import '../../utils/session_utils.dart';
import '../../l10n/app_localizations.dart';
import '../../services/session/client_session_sync.dart';
import '../../services/session/folded_target.dart';
import '../../peer/models/folded_sessions.dart';
import '../../peer/services/hub_folded_sessions.dart';
import 'session_unread_badge.dart';
import 'session_list_header_menu.dart';
import 'session_preview_entry.dart';
import 'session_row_menu.dart';
import '../discard_changes_scope.dart';
import 'chat_panel_scope.dart';
import '../session_folders.dart';
import 'agent_session_folders.dart';
import 'folded_session_items.dart';

Widget _selectionCheckbox(
  BuildContext context, {
  required bool selected,
  required bool enabled,
  required VoidCallback? onToggle,
}) {
  final box = Checkbox(
    value: selected,
    onChanged: enabled ? (_) => onToggle?.call() : null,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.compact,
  );
  if (enabled) return box;
  return Tooltip(
    message: AppLocalizations.of(context).chat_currentSessionCannotDelete,
    child: box,
  );
}

/// Session list panel for DM (1-on-1) chat sessions.
///
/// Shows all sessions for a given agent, supports:
/// - Creating new sessions
/// - Switching between sessions
/// - Batch selection & deletion
///
/// 标题栏、搜索框与「新建会话 / 列表管理」已并入抽屉工具条，本组件只负责
/// 胶囊筛选栏、列表本身与批量选择 UI。
class SessionListPanel extends StatelessWidget {
  final List<Channel> sessions;
  final String? currentChannelId;
  final ChatController controller;

  final ValueChanged<String> onSwitchSession;
  final ValueChanged<List<String>> onBatchDelete;
  final String? agentName;
  final String? agentAvatar;
  final String? agentId;

  /// 外部驱动的列表刷新（全部已读后自增，未读角标与预览随之刷新）。
  final ValueListenable<int> listRefreshTick;

  /// 外部驱动的批量选择进入（「更多」菜单点编辑后自增）。
  final ValueListenable<int> selectionModeRequest;


  /// 折叠组里分叉成功后通知宿主重拉平铺名单，切回「私聊」时能看到新会话。
  final void Function(String sessionId)? onForked;

  /// 批量选择状态：由列表层写入，抽屉据此隐藏搜索 / 新建工具条。
  final ValueNotifier<bool>? selectionMode;

  /// 每会话底部菜单「查看 Trace」回调（按该会话过滤）。
  final void Function(String channelId, String channelName)? onViewTrace;

  /// 每会话底部菜单「分叉」回调。
  final void Function(Channel session)? onForkSession;

  /// 每会话底部菜单「复制到」回调（复制到另一个 agent 的新会话）。
  final void Function(Channel session)? onCopyToAgent;

  /// 每会话底部菜单「重置会话」回调（仅当前会话行显示）。
  final VoidCallback? onResetSession;

  /// 跨抽屉开关存活的行预览缓存。由 [ChatScreen] 持有；为空则组件自建。
  final Map<String, SessionPreviewEntry>? previewCache;

  /// 折叠组问主机用的客户端。测试里换成假的；为空时用 [HubFoldedSessions]。
  final HubFoldedSessions? foldersClient;

  /// 折叠组要问的主机与主机上的 Agent。测试里直接给；为空时按 [agentId] 查库解析
  /// （本机 Agent、群或查不到时不画折叠组）。
  final ({String peerId, String remoteAgentId})? foldersTarget;

  const SessionListPanel({
    super.key,
    required this.sessions,
    this.currentChannelId,
    required this.controller,
    required this.onSwitchSession,
    required this.onBatchDelete,
    this.agentName,
    this.agentAvatar,
    this.agentId,
    required this.listRefreshTick,
    required this.selectionModeRequest,
    this.selectionMode,
    this.onForked,
    this.onViewTrace,
    this.onForkSession,
    this.onCopyToAgent,
    this.onResetSession,
    this.previewCache,
    this.foldersClient,
    this.foldersTarget,
  });

  @override
  Widget build(BuildContext context) {
    return _SessionListContent(
      sessions: sessions,
      currentChannelId: currentChannelId,
      controller: controller,
      onSwitchSession: onSwitchSession,
      onBatchDelete: onBatchDelete,
      listRefreshTick: listRefreshTick,
      selectionModeRequest: selectionModeRequest,
      onViewTrace: onViewTrace,
      onForkSession: onForkSession,
      onCopyToAgent: onCopyToAgent,
      onResetSession: onResetSession,
      previewCache: previewCache,
      foldersClient: foldersClient,
      foldersTarget: foldersTarget,
      selectionMode: selectionMode,
      onForked: onForked,
      agentId: agentId,
    );
  }
}

class _SessionListContent extends StatefulWidget {
  final List<Channel> sessions;
  final String? currentChannelId;

  /// 用于读取 [ChatService.typingChannelIds] 以显示会话的「输入中」状态。
  final ChatController controller;

  final ValueChanged<String> onSwitchSession;
  final ValueChanged<List<String>> onBatchDelete;
  final ValueListenable<int> listRefreshTick;
  final ValueListenable<int> selectionModeRequest;
  final ValueNotifier<bool>? selectionMode;

  /// 当前聊天对象：切换时重置胶囊选中态（桌面固定面板）。
  final String? agentId;


  /// 每会话底部菜单「查看 Trace」回调（按该会话过滤）。
  final void Function(String channelId, String channelName)? onViewTrace;

  /// 每会话底部菜单「分叉」回调。
  final void Function(Channel session)? onForkSession;

  /// 每会话底部菜单「复制到」回调（复制到另一个 agent 的新会话）。
  final void Function(Channel session)? onCopyToAgent;

  /// 每会话底部菜单「重置会话」回调（仅当前会话行显示）。
  final VoidCallback? onResetSession;

  /// 跨抽屉开关存活的行预览缓存；为空则 [State] 自建一份。
  final Map<String, SessionPreviewEntry>? previewCache;

  /// 折叠组问主机用的客户端；为空时用 [HubFoldedSessions]。
  final HubFoldedSessions? foldersClient;

  /// 折叠组要问的主机；为空时按 agentId 查库解析。
  final ({String peerId, String remoteAgentId})? foldersTarget;

  /// 分叉成功后通知宿主重拉平铺名单。
  final void Function(String sessionId)? onForked;

  const _SessionListContent({
    required this.sessions,
    this.currentChannelId,
    required this.controller,
    required this.onSwitchSession,
    required this.onBatchDelete,
    required this.listRefreshTick,
    required this.selectionModeRequest,
    this.selectionMode,
    this.agentId,
    this.onForked,
    this.onViewTrace,
    this.onForkSession,
    this.onCopyToAgent,
    this.onResetSession,
    this.previewCache,
    this.foldersClient,
    this.foldersTarget,
  });

  @override
  State<_SessionListContent> createState() => _SessionListContentState();
}

class _SessionListContentState extends State<_SessionListContent> {
  bool _isSelectionMode = false;
  Set<String> _selectedIds = {};
  final _databaseService = LocalDatabaseService();

  /// 查库解析出来的折叠组目标；调用方直接给（[widget.foldersTarget]）时不用它。
  ({String peerId, String remoteAgentId})? _resolvedFoldersTarget;

  /// 当前选中的来源胶囊；null = 私聊。切来源只换主体，不重新问主机摘要。
  SessionFolderKind? _selectedFolder;

  /// 折叠组要问的主机与主机上的 Agent；本机 Agent、群或查不到时为空（不画胶囊栏）。
  ({String peerId, String remoteAgentId})? get _foldersTarget =>
      widget.foldersTarget ?? _resolvedFoldersTarget;

  Future<void> _resolveFoldersTarget() async {
    // 调用方（测试）直接给了目标就不必查库。
    if (widget.foldersTarget != null) return;
    final target = await resolveFoldedTarget(
      agentId: widget.controller.agentId,
      isGroupMode: widget.controller.isGroupMode,
      database: _databaseService,
    );
    if (!mounted || target == null) return;
    final changed = _resolvedFoldersTarget?.peerId != target.peerId ||
        _resolvedFoldersTarget?.remoteAgentId != target.remoteAgentId;
    setState(() {
      _resolvedFoldersTarget = target;
      if (changed) _selectedFolder = null;
    });
  }

  /// 组件自建的回退缓存（未传入 [previewCache] 时使用，例如测试）。
  final Map<String, SessionPreviewEntry> _localPreviews = {};

  /// 行级预览缓存（channelId → 最近一次查询结果）。
  ///
  /// 优先用调用方传入的 [previewCache]（跨抽屉路由存活）；否则用本地 map。
  /// 渲染永远读缓存（无 FutureBuilder 空态），数据过期时后台重查。
  Map<String, SessionPreviewEntry> get _previews =>
      widget.previewCache ?? _localPreviews;

  @override
  void initState() {
    super.initState();
    widget.listRefreshTick.addListener(_onExternalListRefresh);
    widget.selectionModeRequest.addListener(_onSelectionModeRequested);
    // 复用跨路由缓存时只把「最新消息时间已变」的行标过期（见
    // [_markChangedStale]）：原先无条件全量标过期，等于每次左滑都把所有
    // 会话的首条/最新/未读重查一遍，耗时随聊天内容增长。首帧不闪占位由
    // 缓存本身保证，不需要靠全量重查换取新鲜度。
    if (widget.previewCache != null && _previews.isNotEmpty) {
      _markChangedStale();
    }
    _refreshStalePreviews();
    unawaited(_resolveFoldersTarget());
  }

  /// 逐个比对「最新消息时间」与「未读数」，只把实际变过的行标过期或原地更新。
  ///
  /// 一次 `MAX(created_at) GROUP BY channel_id` + 一次 `COUNT(*) GROUP BY channel_id`
  /// 替代对所有行重跑首条/最新正文查询；内容未变的会话直接沿用缓存。
  Future<void> _markChangedStale() async {
    final ids = widget.sessions.map((s) => s.id).toList();
    if (ids.isEmpty) return;
    final times = await _databaseService.getLatestMessageTimesByChannels(ids);
    final unreads = await _databaseService.getUnreadCountsByChannels(ids);
    if (!mounted) return;
    var unreadChanged = false;
    for (final id in ids) {
      final entry = _previews[id];
      if (entry == null) continue;
      final data = entry.data;
      // 尚无缓存数据的行保持初始 stale，由 _refreshStalePreviews 补齐。
      if (data == null) continue;
      final cachedAt = data.$2?['created_at'] as String?;
      final cached = cachedAt != null ? DateTime.tryParse(cachedAt) : null;
      final live = times[id];
      if ((cached == null && live != null) ||
          (cached != null &&
              (live == null || !live.isAtSameMomentAs(cached)))) {
        entry.stale = true;
        continue;
      }
      final liveUnread = unreads[id] ?? 0;
      if (data.$3 != liveUnread) {
        entry.data = (data.$1, data.$2, liveUnread, data.$4);
        unreadChanged = true;
      }
    }
    if (unreadChanged && mounted) {
      setState(() {});
    }
    _refreshStalePreviews();
  }

  /// 批量补齐所有过期行的预览：3 次查询替代每会话 3 次的 N×3 串行往返
  /// （50 个会话原本是 150 次 sqflite 往返）。
  Future<void> _refreshStalePreviews() async {
    final ids = widget.sessions.map((s) => s.id).where((id) {
      final e = _previews[id];
      return e == null || (e.stale && !e.refreshing);
    }).toList();
    if (ids.isEmpty) return;

    // 先标记为刷新中，避免逐行再各发起一次查询。
    for (final id in ids) {
      _previews.putIfAbsent(id, SessionPreviewEntry.new)
        ..stale = false
        ..refreshing = true;
    }

    try {
      final firsts = await _databaseService.getFirstMessagesByChannels(ids);
      final latests = await _databaseService.getLatestMessagesByChannels(ids);
      final unreads = await _databaseService.getUnreadCountsByChannels(ids);
      if (!mounted) return;
      for (final id in ids) {
        final e = _previews[id];
        if (e == null) continue;
        e.data = (firsts[id], latests[id], unreads[id] ?? 0, null);
        e.refreshing = false;
      }
      setState(() {});
    } catch (_) {
      if (!mounted) return;
      for (final id in ids) {
        _previews[id]?.refreshing = false;
      }
    }
  }

  @override
  void didUpdateWidget(_SessionListContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.listRefreshTick != oldWidget.listRefreshTick) {
      oldWidget.listRefreshTick.removeListener(_onExternalListRefresh);
      widget.listRefreshTick.addListener(_onExternalListRefresh);
    }
    if (widget.selectionModeRequest != oldWidget.selectionModeRequest) {
      oldWidget.selectionModeRequest.removeListener(_onSelectionModeRequested);
      widget.selectionModeRequest.addListener(_onSelectionModeRequested);
    }
    if (widget.currentChannelId != oldWidget.currentChannelId) {
      markSwitchedSessionPreviewsStale(
        _previews,
        fromChannelId: oldWidget.currentChannelId,
        toChannelId: widget.currentChannelId,
      );
    }
    // 桌面固定面板切换聊天对象 / 主机时，胶囊回到「私聊」，别把上一个
    // Agent 的来源列表带过来。
    if (oldWidget.agentId != widget.agentId ||
        oldWidget.foldersTarget?.peerId != widget.foldersTarget?.peerId ||
        oldWidget.foldersTarget?.remoteAgentId !=
            widget.foldersTarget?.remoteAgentId) {
      _selectedFolder = null;
      // 勾选集合属于上一个名单：不清的话底部「删除所选 (N)」会按旧 id
      // 删掉另一个 Agent 的会话，而用户眼前是新 Agent 的面板。
      _isSelectionMode = false;
      _selectedIds.clear();
      if (widget.selectionMode?.value == true) {
        widget.selectionMode!.value = false;
      }
    }
    // 会话被删后缓存条目随手清理
    _previews.removeWhere((k, _) => !widget.sessions.any((s) => s.id == k));
    // 新增/过期的会话用批量查询补齐（无待补项时直接返回）。
    _refreshStalePreviews();
  }

  @override
  void dispose() {
    widget.listRefreshTick.removeListener(_onExternalListRefresh);
    widget.selectionModeRequest.removeListener(_onSelectionModeRequested);
    // 固定面板被卸载（取消固定 / 窗口缩到非桌面 / 换聊天对象）后，页面级
    // 的 selectionMode notifier 会活下来；不复位，下次重建面板时工具条会
    // 一直被当成「批量选择中」隐藏，连退出的入口也一起没了。
    widget.selectionMode?.value = false;
    super.dispose();
  }

  void _onSelectionModeRequested() {
    if (!mounted) return;
    widget.selectionMode?.value = true;
    setState(() {
      _isSelectionMode = true;
      _selectedIds.clear();
    });
  }

  /// 外部全量刷新（全部已读后 tick 自增）：全部行标记过期，重建时后台重查。
  void _onExternalListRefresh() {
    if (!mounted) return;
    _markAllStale();
    setState(() {});
    _refreshStalePreviews();
  }

  void _markAllStale() {
    for (final e in _previews.values) {
      e.stale = true;
    }
  }

  /// 取该行的预览条目；无缓存或已过期则发起后台重查（完成后原地更新）。
  SessionPreviewEntry _entryFor(String channelId) {
    final entry = _previews.putIfAbsent(channelId, SessionPreviewEntry.new);
    if (entry.stale && !entry.refreshing) {
      entry
        ..stale = false
        ..refreshing = true;
      _querySessionPreview(channelId).then((data) {
        entry
          ..data = (data.$1, data.$2, data.$3, null)
          ..refreshing = false;
        if (mounted) setState(() {});
      }).catchError((_) {
        entry.refreshing = false;
      });
    }
    return entry;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      children: [
        if (_isSelectionMode) _buildSelectionHeader(l10n),
        Expanded(child: _buildBody(context)),
        if (_isSelectionMode) _buildBottomBar(l10n),
      ],
    );
  }

  /// 列表主体：有来源组时上方一条横向胶囊栏，胶囊选中谁就画谁的独立列表；
  /// 默认（或没有来源组 / 批量选择）直接是原来的等高私聊列表。
  Widget _buildBody(BuildContext context) {
    // 工作流派给这个 Agent 的节点会话收进「工作流」来源。没有来源组
    // （本机 Agent、群）或正在批量选择时，仍留在平铺列表里。
    final nestFlowTasks = !_isSelectionMode && _foldersTarget != null;
    final flowTasks = nestFlowTasks
        ? [
            for (final session in widget.sessions)
              if (session.isFlowTaskSession) session,
          ]
        : const <Channel>[];
    final listed = nestFlowTasks
        ? [
            for (final session in widget.sessions)
              if (!session.isFlowTaskSession) session,
          ]
        : widget.sessions;
    final target = _foldersTarget;
    if (_isSelectionMode || target == null) {
      return _buildPrivateList(listed);
    }
    return AgentSessionFolders(
      peerId: target.peerId,
      remoteAgentId: target.remoteAgentId,
      refreshTick: widget.listRefreshTick,
      client: widget.foldersClient,
      onForked: widget.onForked,
      flowTasks: flowTasks,
      flowLatestTitle:
          flowTasks.isEmpty ? '' : _sessionListTitle(flowTasks.first),
      flowTaskTile: (session) => _sessionTile(context, session),
      builder: (context, folders) => _buildFolderView(
        context,
        folders,
        listed,
        flowTasks,
      ),
    );
  }

  Widget _buildFolderView(
    BuildContext context,
    SessionFolderController folders,
    List<Channel> listed,
    List<Channel> flowTasks,
  ) {
    // 只算「当前有效」的选中项，不急于把 _selectedFolder 清空：主机刷新
    // 偶尔会短暂漏掉某个组，等它回来时用户原本选的来源应当自动恢复，
    // 而不是被一帧后的 setState 硬切回私聊。真正被删光的组则一直回落私聊。
    final wanted = _selectedFolder;
    final selected = wanted != null && folders.contains(wanted) ? wanted : null;
    if (selected == null && folders.folders.isEmpty) {
      return _buildPrivateList(listed);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SessionFolderChipBar(
          folders: folders.folders,
          selected: selected,
          onSelected: (kind) => setState(() => _selectedFolder = kind),
          hasUnreadPrivate: _hasUnreadPrivate(listed),
        ),
        Expanded(
          child: KeyedSubtree(
            key: ValueKey<SessionFolderKind?>(selected),
            child: _buildSelectedList(
              context,
              folders,
              selected,
              listed,
              flowTasks,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSelectedList(
    BuildContext context,
    SessionFolderController folders,
    SessionFolderKind? selected,
    List<Channel> listed,
    List<Channel> flowTasks,
  ) {
    if (selected == null) return _buildPrivateList(listed);
    // 本机工作流节点会话能继续聊，沿用私聊行（预览 / 未读 / 当前行高亮）。
    if (selected == SessionFolderKind.flow && flowTasks.isNotEmpty) {
      return ListView.builder(
        key: const PageStorageKey<String>('flow-task-list'),
        prototypeItem: const _SessionTilePrototype(),
        padding: EdgeInsets.zero,
        itemCount: flowTasks.length,
        itemBuilder: (context, index) => RepaintBoundary(
          child: _sessionTile(context, flowTasks[index]),
        ),
      );
    }
    return SessionFolderItems(
      key: ValueKey<SessionFolderKind>(selected),
      peerId: folders.peerId,
      agentId: folders.remoteAgentId,
      folder: selected,
      client: folders.client,
      showReadOnlyHint: selected != SessionFolderKind.flow,
      onOpen: (session) => folders.openSession(context, session),
      onViewRun: (session) => folders.viewRun(context, session),
      onForked: (id) => unawaited(folders.afterFork(id)),
    );
  }

  /// 私聊列表仍是等高 sliver：抽屉收起即销毁整棵路由，重开时新的 viewport
  /// 要从上次的滚动偏移恢复。给了原型后 Sliver 能由偏移 O(1) 算出首个可见行。
  /// [PageStorageKey] 保证切到别的来源再切回来时滚动位还在。
  Widget _buildPrivateList(List<Channel> listed) {
    return CustomScrollView(
      key: const PageStorageKey<String>('dm-session-list'),
      slivers: [
        SliverPrototypeExtentList.builder(
          prototypeItem: const _SessionTilePrototype(),
          itemCount: listed.length,
          itemBuilder: (context, index) => RepaintBoundary(
            child: _sessionTile(context, listed[index]),
          ),
        ),
      ],
    );
  }

  /// 除当前会话外是否存在未读私聊（驱动「私聊」胶囊旁的小橙点）。
  bool _hasUnreadPrivate(List<Channel> listed) {
    for (final session in listed) {
      if (session.id == widget.currentChannelId) continue;
      final count = _previews[session.id]?.data?.$3 ?? 0;
      if (count > 0) return true;
    }
    return false;
  }

  Widget _buildSelectionHeader(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () {
                  widget.selectionMode?.value = false;
                  setState(() {
                    _isSelectionMode = false;
                    _selectedIds.clear();
                  });
                },
              ),
              Text(
                l10n.chat_selectSessions,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => setState(() {
                  _selectedIds = widget.sessions
                      .where((s) => s.id != widget.currentChannelId)
                      .map((s) => s.id)
                      .toSet();
                }),
                child: Text(l10n.osTool_selectAll),
              ),
              TextButton(
                onPressed: () => setState(() {
                  final newSet = <String>{};
                  for (final s in widget.sessions) {
                    if (s.id == widget.currentChannelId) continue;
                    if (!_selectedIds.contains(s.id)) {
                      newSet.add(s.id);
                    }
                  }
                  _selectedIds = newSet;
                }),
                child: Text(l10n.chat_invertSelection),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 16, bottom: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                l10n.chat_selectedCount(_selectedIds.length),
                style: TextStyle(fontSize: 13, color: Colors.grey[600]),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 私聊行仍走等高 sliver（[SliverPrototypeExtentList]）：抽屉收起即销毁整棵
  /// 路由，重开时新的 viewport 要从上次的滚动偏移恢复；原型让它能由偏移 O(1)
  /// 算出首个可见行，只建可视行。来源组不再铺在列表里，改由胶囊栏切换。

  /// 列表上这一行的标题：首条消息的第一句，没有就用会话名。
  String _sessionListTitle(Channel session) {
    final preview = _entryFor(session.id).data;
    final firstContent = SessionUtils.sessionTitleFromMessageRow(preview?.$1);
    final firstTitle = firstContent == null
        ? null
        : SessionUtils.splitFirstSentence(firstContent).first;
    return SessionUtils.cleanClaudeSessionTitle(firstTitle ?? session.name) ??
        session.name;
  }

  Future<(Map<String, dynamic>?, Map<String, dynamic>?, int)>
      _querySessionPreview(String channelId) async {
    final firstMessage =
        await _databaseService.getFirstChannelMessage(channelId);
    final latestMessage =
        await _databaseService.getLatestChannelMessage(channelId);
    final unreadCount =
        await _databaseService.getUnreadCountByChannel(channelId);
    return (firstMessage, latestMessage, unreadCount);
  }

  Widget _sessionTile(BuildContext context, Channel session) {
    final isCurrent = session.id == widget.currentChannelId;
    final preview = _entryFor(session.id).data;
    final unreadCount = isCurrent ? 0 : preview?.$3 ?? 0;
    return _buildSessionTile(
      context,
      session,
      isCurrent,
      preview?.$1,
      preview?.$2,
      unreadCount: unreadCount,
      selectionMode: _isSelectionMode,
      selected: _selectedIds.contains(session.id),
      selectionEnabled: !isCurrent,
      onSelectionToggle: isCurrent
          ? null
          : () => setState(() {
                if (_selectedIds.contains(session.id)) {
                  _selectedIds.remove(session.id);
                } else {
                  _selectedIds.add(session.id);
                }
              }),
    );
  }

  Widget _buildSessionTile(
    BuildContext context,
    Channel session,
    bool isCurrentSession,
    Map<String, dynamic>? firstMessage,
    Map<String, dynamic>? latestMessage, {
    int unreadCount = 0,
    bool selectionMode = false,
    bool selected = false,
    bool selectionEnabled = true,
    VoidCallback? onSelectionToggle,
  }) {
    final isGroupBound = session.isGroupBoundMemberSession;
    final isSheBound = session.isSheBoundSession;
    final isBound = isGroupBound || isSheBound;
    // 第一行 = 首条可展示消息的第一句；跳过 Claude 命令伪消息与 Hub Scope Card。
    final firstContent = SessionUtils.sessionTitleFromMessageRow(firstMessage);
    final firstTitle = firstContent == null
        ? null
        : SessionUtils.splitFirstSentence(firstContent).first;
    final titleText =
        SessionUtils.cleanClaudeSessionTitle(firstTitle ?? session.name) ??
            'Session';
    // 第二行 = 首条消息的剩余部分；首句即整条（无剩余）时回落到最新消息。
    final firstRest = firstContent == null
        ? ''
        : SessionUtils.splitFirstSentence(firstContent).rest;
    // 最新消息是从库里直接取的原文，和标题一样可能带引擎标签 / [implicit]
    // 提示块：整块滤掉，列表上只留用户看得懂的话。
    final latestContent = SessionUtils.cleanClaudeSessionTitle(
            latestMessage?['content'] as String?) ??
        '';
    final isSameMessage = firstMessage != null &&
        latestMessage != null &&
        firstMessage['id'] == latestMessage['id'];
    // 没有首条真实消息（如 gmd 成员会话只有创建时的系统说明）时，最新
    // 消息同样可能是系统消息：不拿它做预览，回落到下方的 fallbackPreview。
    final preview = firstRest.isNotEmpty
        ? firstRest
        : (firstMessage == null || isSameMessage ? '' : latestContent);
    // 无消息时的兜底：绑定会话优先显示描述，其余显示占位文案（与旧行为一致）。
    final boundDesc = isBound ? (session.description ?? '').trim() : '';
    final l10n = AppLocalizations.of(context);
    final fallbackPreview = boundDesc.isNotEmpty
        ? boundDesc
        : (isGroupBound ? l10n.chat_groupBoundSession : l10n.home_noMessages);
    final createdAtStr = latestMessage?['created_at'] as String?;
    String timeText = '';
    if (createdAtStr != null) {
      try {
        final dt = DateTime.parse(createdAtStr);
        final now = DateTime.now();
        if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
          timeText =
              '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
        } else {
          timeText = '${dt.month}/${dt.day}';
        }
      } catch (_) {}
    }

    // 当前会话整行淡橘。类型靠标题旁的 She / Group / 来源角标，未读是
    // 标题行右侧的数字，不再放 40×40 图标。

    // 每会话底部菜单回调（查看会话仅非当前会话；重置仅当前会话）。
    final viewSession =
        isCurrentSession ? null : () => widget.onSwitchSession(session.id);
    final viewTrace = widget.onViewTrace == null
        ? null
        : () => widget.onViewTrace!(session.id, session.name);
    final forkSession = widget.onForkSession == null
        ? null
        : () => widget.onForkSession!(session);
    final copyToAgent = widget.onCopyToAgent == null
        ? null
        : () => widget.onCopyToAgent!(session);
    final resetSession = isCurrentSession ? widget.onResetSession : null;
    // 长按 /「更多」可以删正在查看的会话；批量选择仍禁用当前行，避免多选误删。
    final deleteSession = () => _deleteSession(session);
    final isDesktop = LayoutUtils.isDesktopLayout(context);

    return SessionRowHoverHost(
      enabled: isDesktop && !selectionMode,
      builder: (context, hover) {
        return ListTile(
          tileColor: isCurrentSession ? Colors.orange.withOpacity(0.08) : null,
          contentPadding: selectionMode
              ? const EdgeInsets.fromLTRB(8, 0, 16, 0)
              : const EdgeInsets.symmetric(horizontal: 16),
          horizontalTitleGap: selectionMode ? 8 : 0,
          leading: selectionMode
              ? _selectionCheckbox(
                  context,
                  selected: selected,
                  enabled: selectionEnabled,
                  onToggle: onSelectionToggle,
                )
              : null,
          title: Row(
            children: [
              Expanded(
                child: Text(
                  titleText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  // 标题就是会话的第一句话，与第二行同字号，不再按「标题」加重。
                  style: const TextStyle(fontSize: 14),
                ),
              ),
              if (isAgentClientSessionSource(session.sessionOrigin))
                _SessionOriginTag(origin: session.sessionOrigin!),
              if (isGroupBound)
                Container(
                  margin: const EdgeInsets.only(left: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.teal.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'Group',
                    style: TextStyle(
                      fontSize: 10,
                      color: Colors.teal[700],
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (isSheBound)
                Container(
                  margin: const EdgeInsets.only(left: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.orange.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'She',
                    style: TextStyle(
                      fontSize: 10,
                      color: Colors.orange[700],
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (unreadCount > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: SessionUnreadBadge(count: unreadCount),
                ),
            ],
          ),
          // 活跃会话（agent 正在该会话处理任务）显示「输入中」，样式与主页
          // 对话列表一致；监听 typingChannelIds 实时更新，不触发整条重查库。
          // 时间在预览行右端；桌面悬停时该位置换成「更多」，不挤占标题。
          subtitle: sessionPreviewLine(
            context: context,
            timeText: timeText,
            showMore: hover.showMore,
            onMorePressed: hover.showMore
                ? (buttonContext) => hover.holdWhileOpen(
                      () => showSessionRowPopupMenu(
                        context,
                        buttonContext: buttonContext,
                        session: session,
                        sessionTitle: titleText,
                        isCurrentSession: isCurrentSession,
                        onViewSession: viewSession,
                        onViewTrace: viewTrace,
                        onForkSession: forkSession,
                        onCopyToAgent: copyToAgent,
                        onResetSession: resetSession,
                        onDeleteSession: deleteSession,
                      ),
                    )
                : null,
            preview: selectionMode && !selectionEnabled
                ? Text(
                    AppLocalizations.of(context)
                        .chat_currentSessionCannotDelete,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                  )
                : ValueListenableBuilder<Set<String>>(
                    valueListenable:
                        widget.controller.chatService.typingChannelIds,
                    // 常态（非「输入中」）副标题提到 child：监听翻转时复用同一个 Text
                    // 实例，不必重建带两行省略号排版的段落。
                    child: Text(
                      preview.isNotEmpty ? preview : fallbackPreview,
                      // 两行同尺寸：第二行给到两行高度，多显示一些内容。
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey[600],
                      ),
                    ),
                    builder: (context, typingChannelIds, child) {
                      if (typingChannelIds.contains(session.id)) {
                        return Text(
                          AppLocalizations.of(context).home_typing,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.green[600],
                            fontStyle: FontStyle.italic,
                          ),
                        );
                      }
                      return child!;
                    },
                  ),
          ),
          onTap: selectionMode
              ? (selectionEnabled ? onSelectionToggle : null)
              : isCurrentSession
                  ? () => closePanelRoute(context)
                  : () {
                      closePanelRoute(context);
                      widget.onSwitchSession(session.id);
                    },
          onLongPress: selectionMode || isDesktop
              ? null
              : () => showSessionRowMenu(
                    context,
                    session: session,
                    sessionTitle: titleText,
                    isCurrentSession: isCurrentSession,
                    onViewSession: viewSession,
                    onViewTrace: viewTrace,
                    onForkSession: forkSession,
                    onCopyToAgent: copyToAgent,
                    onResetSession: resetSession,
                    onDeleteSession: deleteSession,
                  ),
        );
      },
    );
  }

  /// 删除单个会话：确认后走批量删除同一条路径（关面板 → 交给调用方删）。
  Future<void> _deleteSession(Channel session) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showConfirmDialog(
      context,
      title: l10n.chat_deleteSession,
      message: l10n.chat_deleteSessionContent,
      confirmLabel: l10n.common_delete,
    );
    if (!confirmed || !mounted) return;
    ChatPanelScope.notifySessionDeleted(context);
    closePanelRoute(context);
    widget.onBatchDelete([session.id]);
  }

  Widget _buildBottomBar(AppLocalizations l10n) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            icon: const Icon(Icons.delete_outline),
            label: Text(l10n.chat_deleteSelected(_selectedIds.length)),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            onPressed: _selectedIds.isEmpty
                ? null
                : () async {
                    final count = _selectedIds.length;
                    final confirmed = await showConfirmDialog(
                      context,
                      title: l10n.chat_deleteSession,
                      message: l10n.chat_batchDeleteContent(count),
                      confirmLabel: l10n.common_delete,
                    );
                    if (!confirmed || !mounted) return;
                    final ids = _selectedIds.toList();
                    closePanelRoute(context);
                    widget.onBatchDelete(ids);
                  },
          ),
        ),
      ),
    );
  }
}

/// 这个 agent 自己的官方终端或 IDE 会话标签，例如 Cursor IDE、Claude Code。
class _SessionOriginTag extends StatelessWidget {
  final String origin;

  const _SessionOriginTag({required this.origin});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final surface = parseClientSessionOrigin(origin).surface;
    final label = clientSessionOriginLabel(
      origin,
      ide: l10n.session_originIde,
      cli: l10n.session_originCli,
    );
    final color = switch (surface) {
      kSessionOriginIde => Colors.blue.shade700,
      kSessionOriginTerminal => Colors.indigo.shade700,
      _ => Colors.blueGrey.shade700,
    };
    return Container(
      margin: const EdgeInsets.only(left: 8),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// 会话行的行高原型，只给 [ListView.builder] 的 `prototypeItem` 量高度用
/// （等价于 Offstage：不绘制、不参与命中测试）。
///
/// 结构与 [_SessionListContentState._buildSessionTile] 保持一致（无 leading、
/// 单行标题 + 最多两行副标题），这样量出来的高度随字号/主题走，不写死像素值。
/// 预览行右端的时间字号更小，不额外增加行高。
class _SessionTilePrototype extends StatelessWidget {
  const _SessionTilePrototype();

  @override
  Widget build(BuildContext context) {
    return const ListTile(
      contentPadding: EdgeInsets.symmetric(horizontal: 16),
      title: Text(' ', maxLines: 1, style: TextStyle(fontSize: 14)),
      // 两个换行 = 两行副标题的高度（会话行副标题 maxLines: 2）。
      subtitle: Text('\n', maxLines: 2, style: TextStyle(fontSize: 14)),
    );
  }
}

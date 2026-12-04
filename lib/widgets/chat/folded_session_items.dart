import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../peer/models/folded_sessions.dart';
import '../../peer/services/hub_folded_sessions.dart';
import '../../theme/app_theme.dart';
import '../../utils/layout_utils.dart';
import '../../utils/session_utils.dart';
import '../session_folders.dart';
import 'folder_display_names.dart';
import 'session_row_menu.dart';

/// 选中某个来源后的独立会话列表（折叠方案 §2.2 的重构版）。
///
/// 只读、可以分叉到私聊；分页按主机给的游标走。和原来的手风琴展开不同，
/// 这里自己持有滚动区，切换来源只换主体，不再把只读行挤进私聊列表。
class SessionFolderItems extends StatefulWidget {
  const SessionFolderItems({
    super.key,
    required this.peerId,
    required this.agentId,
    required this.folder,
    this.parentSession = '',
    this.client,
    this.onOpen,
    this.onViewRun,
    this.onForked,
    this.showReadOnlyHint = true,
    this.displayNames,
  });

  final String peerId;

  /// 主机上的 Agent id（不是本机的 RemoteAgent.id）。
  final String agentId;
  final SessionFolderKind folder;
  final String parentSession;
  final HubFoldedSessions? client;

  /// 点一项：打开它的会话（工作流节点是私聊，其余是只读记录）。
  final void Function(FoldedSession session)? onOpen;

  /// 工作流条目的次级入口：「查看运行」。
  final void Function(FoldedSession session)? onViewRun;

  /// 分叉成功后，新私聊会话的 id；调用方在这里刷新平铺名单。
  final void Function(String sessionId)? onForked;

  /// 本机 flowTasks 能继续对话，不显示「只读记录」提示。
  final bool showReadOnlyHint;

  /// 名称兜底解析器；测试里注入假的 lookup，生产默认查本机库。
  final FolderDisplayNames? displayNames;

  @override
  State<SessionFolderItems> createState() => _SessionFolderItemsState();
}

class _SessionFolderItemsState extends State<SessionFolderItems> {
  late final HubFoldedSessions _client = widget.client ?? HubFoldedSessions();
  late final FolderDisplayNames _names =
      widget.displayNames ?? FolderDisplayNames();
  final List<FoldedSession> _items = [];
  String? _cursor;
  bool _loading = false;
  bool _failed = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    unawaited(_more());
  }

  Future<void> _more() async {
    if (_loading || (_started && _cursor == null)) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    final page = await _client.page(
      widget.peerId,
      widget.agentId,
      widget.folder,
      cursor: _cursor ?? '',
      parentSession: widget.parentSession,
    );
    if (!mounted) return;
    if (page == null) {
      setState(() {
        _loading = false;
        _started = true;
        _failed = true;
        // 第一页失败时允许重试。
        if (_items.isEmpty) _started = false;
      });
      return;
    }
    // 先把这一页画出来，再后台补名称：查库不该把首屏卡在 spinner 上。
    // 只有当前来源真正用到的那类名字才解析（IDE / 终端不需要群名）。
    unawaited(_resolveNames(page.items));
    setState(() {
      _loading = false;
      _started = true;
      _items.addAll(page.items);
      _cursor = page.cursor;
    });
  }

  /// 后台补齐这一页的展示名；解析完了只重画 Pill，不重新拉主机分页。
  Future<void> _resolveNames(List<FoldedSession> page) async {
    final folder = widget.folder;
    await _names.prepare(
      page,
      resolveAgents: folder == SessionFolderKind.delegated,
      resolveGroups: folder == SessionFolderKind.group,
    );
    if (mounted) setState(() {});
  }

  Future<void> _fork(FoldedSession session) async {
    final result =
        await _client.fork(widget.peerId, widget.agentId, session.sessionId);
    if (!mounted) return;
    final id = result.sessionId;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(id == null
          ? (result.error ?? AppLocalizations.of(context).folder_forkFailed)
          : AppLocalizations.of(context).folder_forked),
    ));
    if (id != null) widget.onForked?.call(id);
  }

  /// 组里的一行：两行结构（标题 + 时间 / 来源 Pill + 统计）。
  /// 和私聊会话行一个规矩：桌面悬停（或菜单打开期间）时间平滑换成「更多」；
  /// 移动端没有悬停，改成长按弹底部菜单。
  Widget _sessionRow(
    BuildContext context,
    AppLocalizations l10n,
    FoldedSession session,
    String title,
    bool isDesktop,
  ) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8);
    final timeText = sessionFolderShortTime(session.updatedAt);
    return SessionRowHoverHost(
      enabled: isDesktop,
      builder: (context, hover) {
        return InkWell(
          onTap: widget.onOpen == null ? null : () => widget.onOpen!(session),
          onLongPress:
              isDesktop ? null : () => _showForkSheet(context, l10n, session),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Flexible(
                            child: _SourcePill(
                              folder: widget.folder,
                              session: session,
                              names: _names,
                              l10n: l10n,
                            ),
                          ),
                          if (session.messageCount != null &&
                              session.messageCount! > 0) ...[
                            const SizedBox(width: 6),
                            Text(
                              '· ${l10n.folder_messageCount(session.messageCount!)}',
                              style: TextStyle(fontSize: 11, color: muted),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 56,
                  height: 24,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 150),
                    child: hover.showMore
                        ? Builder(builder: (buttonContext) {
                            return IconButton(
                              key: const ValueKey<String>('folder-row-more'),
                              tooltip: l10n.folder_more,
                              icon: const Icon(Icons.more_vert, size: 20),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints.tightFor(
                                  width: 32, height: 24),
                              onPressed: () => hover.holdWhileOpen(
                                () => _showForkMenu(
                                    context, buttonContext, l10n, session),
                              ),
                            );
                          })
                        : (timeText.isEmpty
                            ? const SizedBox(
                                key: ValueKey<String>('folder-row-no-time'),
                                width: 56,
                                height: 24,
                              )
                            : Text(
                                key: const ValueKey<String>('folder-row-time'),
                                timeText,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.right,
                                style: TextStyle(fontSize: 12, color: muted),
                              )),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 桌面：在「更多」按钮旁弹出下拉菜单（与会话行同一套路）。
  Future<void> _showForkMenu(
    BuildContext context,
    BuildContext buttonContext,
    AppLocalizations l10n,
    FoldedSession session,
  ) async {
    final overlayBox =
        Overlay.of(buttonContext).context.findRenderObject() as RenderBox?;
    final buttonBox = buttonContext.findRenderObject() as RenderBox?;
    if (overlayBox == null || buttonBox == null || !buttonBox.hasSize) return;
    final rect =
        overlayBox.globalToLocal(buttonBox.localToGlobal(Offset.zero)) &
            buttonBox.size;
    final choice = await showMenu<String>(
      context: buttonContext,
      position: RelativeRect.fromSize(rect, overlayBox.size),
      items: [
        if (session.isFlow && widget.onViewRun != null)
          PopupMenuItem<String>(
            value: 'run',
            child: Text(l10n.flow_viewRun),
          ),
        PopupMenuItem<String>(value: 'fork', child: Text(l10n.folder_fork)),
      ],
    );
    // showMenu 是一个路由：等它关掉再回来时，列表行可能已经被替换 / 卸载
    // （分组刷新、筛选变化）。和移动端 sheet 路径一致，先确认 context 还
    // 活着，否则访问 widget 会抛 "This widget has been unmounted"。
    if (!context.mounted) return;
    if (choice == 'run') {
      widget.onViewRun?.call(session);
    } else if (choice == 'fork') {
      await _fork(session);
    }
  }

  /// 移动端：长按弹底部菜单（没有悬停，这是唯一的入口）。
  Future<void> _showForkSheet(
    BuildContext context,
    AppLocalizations l10n,
    FoldedSession session,
  ) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (session.isFlow && widget.onViewRun != null)
              ListTile(
                leading: const Icon(Icons.account_tree_outlined),
                title: Text(l10n.flow_viewRun),
                onTap: () => Navigator.pop(sheetContext, 'run'),
              ),
            ListTile(
              leading: const Icon(Icons.call_split),
              title: Text(l10n.folder_fork),
              onTap: () => Navigator.pop(sheetContext, 'fork'),
            ),
          ],
        ),
      ),
    );
    if (choice == 'run' && context.mounted) {
      widget.onViewRun?.call(session);
    } else if (choice == 'fork' && context.mounted) {
      await _fork(session);
    }
  }

  /// 工作流组里要画出来的记录。同一次运行只留一条；节点名和
  /// `工作流 <run id>` 是流程步骤的占位，不是用户发起时说的那句话。
  static List<FoldedSession> flowInitiationRecords(List<FoldedSession> items) {
    final seen = <String>{};
    final out = <FoldedSession>[];
    for (final session in items) {
      if (session.runId.isEmpty || _isFlowStepPlaceholder(session)) continue;
      if (!seen.add(session.runId)) continue;
      if (SessionUtils.firstSentenceTitle(session.title) == null) continue;
      out.add(session);
    }
    return out;
  }

  static bool _isFlowStepPlaceholder(FoldedSession session) {
    final title = session.title.trim();
    if (title.isEmpty) return true;
    if (session.nodeKey.isNotEmpty && title == session.nodeKey) return true;
    return session.runId.isNotEmpty && title == '工作流 ${session.runId}';
  }

  /// 主机给的标题里可能整段是引擎标签或 `[implicit]` 提示：清掉；清完没东西
  /// 就用通用文案。行右端已经展示同一条会话的时间，标题不能再拿时间兜底，
  /// 否则同一行会出现两个一模一样的「09:05」还看不出是什么。
  String _title(AppLocalizations l10n, FoldedSession session) =>
      SessionUtils.cleanClaudeSessionTitle(session.title) ??
      l10n.folder_unknownSession;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isDesktop = LayoutUtils.isDesktopLayout(context);
    // 工作流组只列发起过的运行，一条运行一行，标题是启动时的第一句话。
    // 流程库和模板不从这里进。
    final sessions = widget.folder == SessionFolderKind.flow
        ? flowInitiationRecords(_items)
        : _items;
    final showHint =
        widget.showReadOnlyHint && widget.folder != SessionFolderKind.flow;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHint)
          Container(
            height: 28,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text(
              isDesktop
                  ? l10n.folder_readOnlyHintDesktop
                  : l10n.folder_readOnlyHintMobile,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color:
                    theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
              ),
            ),
          ),
        Expanded(
          child: _buildBody(context, l10n, sessions, isDesktop),
        ),
      ],
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppLocalizations l10n,
    List<FoldedSession> sessions,
    bool isDesktop,
  ) {
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
    }
    if (_failed && _items.isEmpty) {
      return Center(
        child: TextButton(onPressed: _more, child: Text(l10n.folder_retry)),
      );
    }
    if (sessions.isEmpty && _cursor == null) {
      return Center(
        child: Text(
          l10n.folder_empty,
          style: TextStyle(
            fontSize: 13,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    final hasFooter = _cursor != null || _loading;
    return ListView.builder(
      // 切到别的来源再切回来时，PageStorage 至少把滚动偏移还回来。
      // key 带上主机 / Agent，避免桌面固定面板里 A 的偏移串到 B 的列表。
      key: PageStorageKey<String>(
          'folder-items-${widget.peerId}:${widget.agentId}:${widget.folder.wire}'),
      padding: EdgeInsets.zero,
      itemCount: sessions.length + (hasFooter ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= sessions.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: _loading
                  ? const CircularProgressIndicator(strokeWidth: 2.5)
                  : TextButton(
                      onPressed: _more, child: Text(l10n.folder_loadMore)),
            ),
          );
        }
        final session = sessions[index];
        final title = widget.folder == SessionFolderKind.flow
            ? (SessionUtils.firstSentenceTitle(session.title) ??
                _title(l10n, session))
            : _title(l10n, session);
        return _sessionRow(context, l10n, session, title, isDesktop);
      },
    );
  }
}

/// 第二行的结构化来源标签。不同来源用不同的淡色底 + 前景色，深浅色自适应。
class _SourcePill extends StatelessWidget {
  const _SourcePill({
    required this.folder,
    required this.session,
    required this.names,
    required this.l10n,
  });

  final SessionFolderKind folder;
  final FoldedSession session;
  final FolderDisplayNames names;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    late final IconData icon;
    late final String label;
    late final Color background;
    late final Color foreground;
    switch (folder) {
      case SessionFolderKind.delegated:
        icon = Icons.smart_toy_outlined;
        label = names.agentLabel(session, l10n);
        background = AppColors.primary.withValues(alpha: 0.12);
        foreground = dark ? AppColors.primaryLight : AppColors.primaryDark;
      case SessionFolderKind.group:
        icon = Icons.groups_outlined;
        label = names.groupLabel(session, l10n);
        background = Colors.teal.withValues(alpha: 0.12);
        foreground = dark ? Colors.teal.shade300 : Colors.teal.shade700;
      case SessionFolderKind.flow:
        icon = Icons.account_tree_outlined;
        final node = l10n.folder_node(session.nodeKey);
        label = session.nodeKey.isNotEmpty ? node : l10n.folder_flow;
        background = Colors.indigo.withValues(alpha: 0.12);
        foreground = dark ? Colors.indigo.shade300 : Colors.indigo.shade700;
      case SessionFolderKind.ide:
        icon = Icons.laptop_mac;
        label = session.hostName.isNotEmpty
            ? session.hostName
            : l10n.folder_chipIde;
        background = Colors.blue.withValues(alpha: 0.10);
        foreground = dark ? Colors.blue.shade300 : Colors.blue.shade700;
      case SessionFolderKind.terminal:
        icon = Icons.terminal;
        label = session.hostName.isNotEmpty
            ? session.hostName
            : l10n.folder_chipTerminal;
        background = theme.colorScheme.surfaceContainerHighest;
        foreground = theme.colorScheme.onSurfaceVariant;
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 160),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: foreground),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: foreground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

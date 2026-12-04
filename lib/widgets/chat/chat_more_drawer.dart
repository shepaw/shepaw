import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import 'chat_panel_scope.dart';

/// 抽屉里的一个操作条目（储物袋 / 编辑 / 转玉简 …）。
///
/// 既用于底部兼容入口，也用于 Header 的图标按钮与 `⋯` 菜单：
/// - 作为图标按钮时 [label] 当 tooltip；
/// - 作为菜单项时 [label] 是菜单文字。
class ChatDrawerAction {
  const ChatDrawerAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;

  /// 纯回调：组件会先 pop 抽屉再调用，调用方无需关心抽屉关闭。
  final VoidCallback onTap;
}

/// 群聊 / 单聊「更多」右侧抽屉（豆包风格）。
///
/// 纯布局组件，不感知群聊/单聊模式：调用方（ChatScreen）构造 header、Header
/// 图标 / `⋯` 菜单、以及搜索工具条里的「新建会话 + 列表管理」。搜索框为真实
/// 输入框，提交给 [bodyBuilder] 的查询与对话列表搜索一样是惰性的：连续输入
/// 只在停手 300ms 后提交一次，清空立刻回到完整列表。
///
/// 布局自上而下只有三段紧凑头部（Header / 搜索工具条 / 由 body 自己画的胶囊
/// 栏）与一个全高滚动列表，**底部常驻 Footer 默认为 0px**；
/// [footerActions] 仅为兼容旧调用方保留，传空列表不渲染任何东西。
///
/// 除搜索输入外，所有点击（关闭、header、菜单、底部操作）统一先经
/// [closePanelRoute] 关闭面板再执行回调：抽屉形态 pop 抽屉路由，避免
/// 调用方持有 ChatScreen 的 context 误 pop 掉聊天页路由；停靠（固定）
/// 形态由外层 [ChatPanelScope] 接管，面板保留不动。
class ChatMoreDrawer extends StatefulWidget {
  /// 头像 + 名称行（调用方构造），点击整个区域触发 [headerOnTap]。
  final Widget header;

  /// 点头像/名称区域 → 查看详情（先关抽屉再回调）。
  final VoidCallback? headerOnTap;

  /// 兼容旧的单个 Header 尾部按钮；新代码请用 [headerIconActions]。
  final IconData? headerTrailingIcon;
  final String? headerTrailingTooltip;
  final VoidCallback? onHeaderTrailing;

  /// Header 右侧的直达图标按钮（单聊：储物袋；群聊：群成员）。
  final List<ChatDrawerAction> headerIconActions;

  /// Header 的 `⋯` 菜单项（编辑 / 任务 / 转玉简 …）；为空时不显示菜单按钮。
  final List<ChatDrawerAction> headerMenuActions;

  /// 搜索框提示文案。
  final String searchHint;

  /// 已提交的搜索词变化时重建 body：调用方按 query 过滤会话列表。
  /// 空查询表示完整列表。输入过程中不会逐字调用。
  final Widget Function(BuildContext context, String query) bodyBuilder;

  /// 搜索工具条右侧的「新建会话」入口；为空时不画 `+` 按钮。
  final VoidCallback? onNewSession;

  /// 搜索工具条右侧的列表管理按钮（[SessionListHeaderMoreButton]）。
  final Widget? listMoreButton;

  /// 批量选择模式时由会话列表层置 true：隐藏搜索 / 新建工具条，
  /// 由列表自己画选择头与底部删除条。
  final ValueListenable<bool>? toolbarHidden;

  final List<ChatDrawerAction> footerActions;

  /// 是否已固定为停靠面板（钉住图标呈按下态）。
  final bool pinned;

  /// 钉住按钮回调；为 null 时不显示（移动端抽屉无固定能力）。
  final VoidCallback? onPinToggle;

  /// 关闭按钮回调；为 null 时退回 pop 当前路由（抽屉形态）。
  final VoidCallback? onClose;

  const ChatMoreDrawer({
    super.key,
    required this.header,
    this.headerOnTap,
    this.headerTrailingIcon,
    this.headerTrailingTooltip,
    this.onHeaderTrailing,
    this.headerIconActions = const [],
    this.headerMenuActions = const [],
    required this.searchHint,
    required this.bodyBuilder,
    this.onNewSession,
    this.listMoreButton,
    this.toolbarHidden,
    this.footerActions = const [],
    this.pinned = false,
    this.onPinToggle,
    this.onClose,
  });

  @override
  State<ChatMoreDrawer> createState() => _ChatMoreDrawerState();
}

class _ChatMoreDrawerState extends State<ChatMoreDrawer> {
  /// 与对话列表搜索同一窗口：停手后才把查询交给 body，
  /// 避免每敲一个字符就扫一遍消息。
  static const _searchDebounce = Duration(milliseconds: 300);

  final _searchController = TextEditingController();

  /// 没有外部 [ChatMoreDrawer.toolbarHidden] 时的兜底（永远是 false）。
  final ValueNotifier<bool> _defaultToolbarHidden = ValueNotifier<bool>(false);

  /// 输入框非空（只驱动清除按钮，不触发搜索）。
  bool _hasInput = false;

  /// 已经提交给 [ChatMoreDrawer.bodyBuilder] 的查询。
  String _committedQuery = '';

  Timer? _searchDebounceTimer;

  @override
  void dispose() {
    _searchDebounceTimer?.cancel();
    _searchController.dispose();
    _defaultToolbarHidden.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    final active = value.trim().isNotEmpty;
    _searchDebounceTimer?.cancel();
    if (!active) {
      if (_hasInput || _committedQuery.isNotEmpty) {
        setState(() {
          _hasInput = false;
          _committedQuery = '';
        });
      }
      return;
    }
    if (!_hasInput) {
      setState(() => _hasInput = true);
    }
    _searchDebounceTimer = Timer(_searchDebounce, () {
      if (!mounted) return;
      final q = _searchController.text.trim();
      if (q.isEmpty || q == _committedQuery) return;
      setState(() => _committedQuery = q);
    });
  }

  /// 清除按钮改的是 controller，不会走 [TextField.onChanged]，要自己提交空查询。
  void _clearSearch() {
    _searchDebounceTimer?.cancel();
    _searchController.clear();
    if (!_hasInput && _committedQuery.isEmpty) return;
    setState(() {
      _hasInput = false;
      _committedQuery = '';
    });
  }

  void _popThen(BuildContext context, VoidCallback? action) {
    closePanelRoute(context);
    action?.call();
  }

  Widget _iconButton({
    required BuildContext context,
    required IconData icon,
    required String? tooltip,
    required VoidCallback? onPressed,
    Color? color,
    Key? key,
  }) {
    return IconButton(
      key: key,
      icon: Icon(icon, size: 20, color: color),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 36, height: 36),
      visualDensity: VisualDensity.compact,
      tooltip: tooltip,
      onPressed: onPressed == null ? null : () => _popThen(context, onPressed),
    );
  }

  Widget _buildHeader(
      BuildContext context, AppLocalizations l10n, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: widget.headerOnTap == null
                  ? null
                  : () => _popThen(context, widget.headerOnTap),
              behavior: HitTestBehavior.opaque,
              child: widget.header,
            ),
          ),
          if (widget.headerTrailingIcon != null)
            _iconButton(
              context: context,
              icon: widget.headerTrailingIcon!,
              tooltip: widget.headerTrailingTooltip,
              onPressed: widget.onHeaderTrailing,
            ),
          for (final action in widget.headerIconActions)
            _iconButton(
              context: context,
              icon: action.icon,
              tooltip: action.label,
              onPressed: action.onTap,
            ),
          if (widget.headerMenuActions.isNotEmpty)
            SizedBox(
              width: 36,
              height: 36,
              child: PopupMenuButton<ChatDrawerAction>(
                key: const Key('drawer_header_more'),
                tooltip: l10n.common_more,
                padding: EdgeInsets.zero,
                iconSize: 20,
                icon: const Icon(Icons.more_horiz, size: 20),
                itemBuilder: (context) => [
                  for (final action in widget.headerMenuActions)
                    PopupMenuItem<ChatDrawerAction>(
                      // value 直接带动作对象：菜单开着期间 headerMenuActions
                      // 变短（宿主切单聊 / 群聊）也不会按下标越界或点错项。
                      value: action,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(action.icon, size: 18),
                          const SizedBox(width: 12),
                          Text(action.label),
                        ],
                      ),
                    ),
                ],
                onSelected: (action) => _popThen(context, action.onTap),
              ),
            ),
          // 钉住：固定为右侧停靠面板（仅桌面）。放在关闭键左侧。
          if (widget.onPinToggle != null)
            IconButton(
              icon: Icon(
                widget.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                size: 20,
                color: widget.pinned
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 36, height: 36),
              visualDensity: VisualDensity.compact,
              tooltip:
                  widget.pinned ? l10n.chat_unpinPanel : l10n.chat_pinPanel,
              // 面板形态切换，不 pop 抽屉（旧行为）。
              onPressed: widget.onPinToggle,
            ),
          IconButton(
            icon: const Icon(Icons.close, size: 20),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 36, height: 36),
            visualDensity: VisualDensity.compact,
            tooltip: l10n.common_close,
            onPressed: widget.onClose ?? () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar(
      BuildContext context, AppLocalizations l10n, ThemeData theme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.search,
                        size: 18,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          onChanged: _onSearchChanged,
                          textInputAction: TextInputAction.search,
                          style: const TextStyle(fontSize: 14),
                          decoration: InputDecoration(
                            hintText: widget.searchHint,
                            hintStyle: TextStyle(
                              fontSize: 14,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            isDense: true,
                            border: InputBorder.none,
                          ),
                        ),
                      ),
                      if (_hasInput)
                        IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                              width: 28, height: 28),
                          visualDensity: VisualDensity.compact,
                          tooltip: l10n.common_clear,
                          onPressed: _clearSearch,
                        ),
                    ],
                  ),
                ),
              ),
              if (widget.onNewSession != null) ...[
                const SizedBox(width: 8),
                Tooltip(
                  message: l10n.chat_newSession,
                  child: Material(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      key: const Key('drawer_new_session'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _popThen(context, widget.onNewSession),
                      child: const SizedBox(
                        width: 36,
                        height: 36,
                        child: Icon(
                          Icons.add,
                          size: 20,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              // 搜索结果页里没有「批量选择」列表，这个菜单此时是死入口。
              if (widget.listMoreButton != null && _committedQuery.isEmpty)
                widget.listMoreButton!,
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final hidden = widget.toolbarHidden ?? _defaultToolbarHidden;
    return ValueListenableBuilder<bool>(
      valueListenable: hidden,
      builder: (context, selectionMode, _) {
        // 进入批量选择时即便搜索框里还有字，也按完整列表交给 body：
        // 此时 body 自己画的是带复选框的名单。搜索词原样保留，退出批量
        // 选择后工具条回来仍接着上一次的查询。
        final query = selectionMode ? '' : _committedQuery;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(context, l10n, theme),
            if (!selectionMode) _buildToolbar(context, l10n, theme),
            // ── 会话列表（按已提交的搜索词过滤）──
            Expanded(
              child: widget.bodyBuilder(context, query),
            ),
            // ── 底部操作：默认无 ──
            if (widget.footerActions.isNotEmpty) ...[
              const Divider(height: 1),
              for (final action in widget.footerActions)
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  leading: Icon(action.icon, size: 20),
                  title: Text(
                    action.label,
                    style: const TextStyle(fontSize: 15),
                  ),
                  onTap: () => _popThen(context, action.onTap),
                ),
            ],
          ],
        );
      },
    );
  }
}

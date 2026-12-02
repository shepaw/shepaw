import 'dart:async' show Timer, unawaited;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, LogicalKeyboardKey;

import '../../controllers/chat_events.dart';
import '../../l10n/app_localizations.dart';
import '../../models/queued_message.dart';
import '../../peer/services/session_runtime_mirror.dart';

const Duration _queueAnimDuration = Duration(milliseconds: 220);
const double _queueExpandedMaxHeight = 220;

/// 同步 void `onDelete` 没有 ACK Future 可等：锁最长保留 15s（与
/// [SessionRuntimeMirror.registerQueueMutation] 的护盾 TTL 对齐），真实作用
/// 是抑制同一条目的重复 `remove` 帧。乐观护盾通常在同帧就把行从投影里摘掉，
/// 所以这**不是**给用户看的 loading 态：spinner 可能一帧都画不出来。
const Duration _deleteFallback = Duration(seconds: 15);
const Key _queueBadgeKey = Key('chat_queue_badge');
const Key _queueCollapsedRowKey = Key('chat_queue_collapsed_row');
const Key _queueExpandedTitleKey = Key('chat_queue_expanded_title');

/// 主机会话队列面板：折叠态只有一行（状态点 + 计数 + 队首全文 + 元信息 +
/// 单条快捷操作），展开态是可拖拽排序的列表。
///
/// 直接订阅 [SessionRuntimeMirror] 的 ValueNotifier，`session_ack` /
/// `session.state` 一到达同帧重画，不经过整页 `setState` 门控——旧实现要
/// 手滑一下才看得到排队条，就是被外层结构快照挡住了。
/// UI 局部状态（展开/折叠）用本地 `setState`，符合状态管理约定。
///
/// 视觉语言与 `PendingInteractionDock` / `ChatReplyPreview` / `ChatInputArea`
/// 对齐：中性浮层、1px outlineVariant 边框、6px 柔和状态点，危险色只用于
/// 展开态的「清空全部」。
class ChatQueuePanel extends StatefulWidget {
  /// 没有 [state] 时的兜底列表（如旧调用方 / 测试）。
  final List<QueuedMessage> items;

  /// 传了就以主机镜像为准，[items] 不参与渲染。
  final ValueListenable<SessionState>? state;
  final void Function(String id, String newContent) onEdit;
  final void Function(String id) onDelete;
  final void Function(String id, int delta) onMove;
  final VoidCallback onClearAll;

  /// 有 ACK 闭环的编辑。[QueueEditResult.applied] / [QueueEditResult.gone]
  /// 关闭编辑层；[QueueEditResult.failed] 与抛错只在层内报错。
  /// 未提供时退回同步 [onEdit] 并立即关闭。
  final Future<QueueEditResult> Function(String id, String content)?
      onEditAsync;

  /// 拖拽 / 置顶：把 [id] 挪到 0-based 的绝对位置 [targetIndex]。
  /// 旧调用方不传时安全 no-op（拖拽依然可交互，但不会发帧）。
  final void Function(String id, int targetIndex)? onReorder;

  /// 撤回至输入框：控制器在 ACK 成功后发 `RestoreQueueToComposerEvent`。
  final void Function(String id)? onWithdraw;
  final Future<bool> Function(String id)? onWithdrawAsync;

  /// 审批 / 提问停靠卡可见时强制单行折叠并隐藏展开箭头，避免三重停靠
  /// 挤压消息视口。
  final bool compactOnly;

  /// 0ms 本地乐观排队项的 id。它们的 `opt_` requestId 只是本机合成的，
  /// 主机还没有可操作的 `request_id`；这些行在权威快照到达前不可编辑。
  final Set<String> optimisticIds;

  const ChatQueuePanel({
    super.key,
    required this.items,
    this.state,
    required this.onEdit,
    required this.onDelete,
    required this.onMove,
    required this.onClearAll,
    this.onEditAsync,
    this.onReorder,
    this.onWithdraw,
    this.onWithdrawAsync,
    this.compactOnly = false,
    this.optimisticIds = const <String>{},
  });

  @override
  State<ChatQueuePanel> createState() => _ChatQueuePanelState();
}

class _ChatQueuePanelState extends State<ChatQueuePanel> {
  bool _expanded = false;

  /// 同步 void 删除回调没有 ACK 可等：按 id 压住最多 15s 的重复点击，避免
  /// 一次连点发出第二帧 `remove`。主机快照把条目移走或兜底到期就解锁。
  /// **这不是可见的 loading 状态**：乐观护盾同帧移除行时锁会立刻被
  /// [_buildPanel] 清掉，折叠行本来也没有 spinner。失败 Toast 与条目回滚
  /// 由控制器的事件总线负责，这里不额外弹。
  final Set<String> _pendingDeletes = <String>{};
  final Map<String, Timer> _deleteTimers = <String, Timer>{};

  bool get _showExpanded => !widget.compactOnly && _expanded;

  void _toggleExpanded() {
    if (widget.compactOnly) return;
    setState(() => _expanded = !_expanded);
  }

  @override
  void dispose() {
    for (final timer in _deleteTimers.values) {
      timer.cancel();
    }
    _deleteTimers.clear();
    super.dispose();
  }

  void _clearDeleteLock(String id) {
    _deleteTimers.remove(id)?.cancel();
    _pendingDeletes.remove(id);
  }

  @override
  Widget build(BuildContext context) {
    final listenable = widget.state;
    if (listenable == null) {
      return _buildPanel(context, [
        for (final item in widget.items)
          _QueueView.fromQueuedMessage(
            item,
            optimistic: item.id.startsWith('opt_') ||
                widget.optimisticIds.contains(item.id),
          ),
      ]);
    }
    return ValueListenableBuilder<SessionState>(
      valueListenable: listenable,
      builder: (context, snapshot, _) => _buildPanel(context, [
        for (final item in snapshot.queue)
          _QueueView.fromQueuedItem(
            item,
            optimistic: item.optimistic ||
                item.requestId.startsWith('opt_') ||
                widget.optimisticIds.contains(item.requestId),
          ),
      ]),
    );
  }

  Widget _buildPanel(BuildContext context, List<_QueueView> items) {
    // 主机快照把条目移走就解锁。放在 items.isEmpty 早退之前：单条删除成功
    // 时队列会整空，那时也必须把锁与兜底 Timer 一起清掉。乐观护盾常常在
    // 同帧就移走条目，于是这里顺手清锁，展开行的 spinner 并不会真的绘制。
    final alive = items.map((item) => item.id).toSet();
    for (final id in _pendingDeletes.toList(growable: false)) {
      if (!alive.contains(id)) _clearDeleteLock(id);
    }
    if (items.isEmpty) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background = isDark
        ? colorScheme.surfaceContainerHigh
        : colorScheme.surfaceContainerLow;
    final expanded = _showExpanded;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: colorScheme.outlineVariant, width: 1),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          expanded
              ? _buildExpandedHeader(context, items.length)
              : _buildCollapsedRow(context, items),
          AnimatedSize(
            duration: _queueAnimDuration,
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: expanded
                ? _buildExpandedBody(context, items)
                : const SizedBox(width: double.infinity, height: 0),
          ),
        ],
      ),
    );
  }

  Widget _buildCollapsedRow(BuildContext context, List<_QueueView> items) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final first = items.first;
    final single = items.length == 1;

    return InkWell(
      key: _queueCollapsedRowKey,
      onTap: _toggleExpanded,
      child: SizedBox(
        height: 40,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              _statusDot(context),
              const SizedBox(width: 8),
              Container(
                key: _queueBadgeKey,
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  l10n.chat_queueBadge(items.length),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      flex: 3,
                      child: Text(
                        // 主机 preview 是截断的摘要；折叠态也要展示完整正文，
                        // 编辑过的内容不能丢字（省略由 ellipsis 在渲染层做）。
                        first.content,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                    // 窄屏同时有附件 / 引用 / 指令时，微标在剩余宽度里省略，
                    // 不再把右侧按钮挤出屏幕；正文保持更高权重避免过早截断。
                    ..._queueMetadataPills(context, first, compact: true)
                        .map((pill) => Flexible(child: pill)),
                  ],
                ),
              ),
              if (first.optimistic)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Text(
                    l10n.pouch_busy,
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              if (single && !first.optimistic) ...[
                IconButton(
                  key: const Key('chat_queue_collapsed_withdraw'),
                  icon: const Icon(Icons.reply, size: 16),
                  tooltip: l10n.chat_queueRetract,
                  onPressed: () => unawaited(_withdraw(first.id)),
                  color: colorScheme.onSurfaceVariant,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  visualDensity: VisualDensity.compact,
                ),
                IconButton(
                  key: const Key('chat_queue_collapsed_delete'),
                  icon: const Icon(Icons.close, size: 16),
                  tooltip: l10n.common_delete,
                  onPressed: () => _delete(first.id),
                  color: colorScheme.onSurfaceVariant,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  visualDensity: VisualDensity.compact,
                ),
              ],
              if (!widget.compactOnly)
                IconButton(
                  key: const Key('chat_queue_expand'),
                  icon: const Icon(Icons.expand_more, size: 18),
                  tooltip: l10n.chat_queueExpand,
                  onPressed: _toggleExpanded,
                  color: colorScheme.onSurfaceVariant,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExpandedHeader(BuildContext context, int count) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 40,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            _statusDot(context),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${l10n.chat_queueExpandedTitle(count)} · ${l10n.chat_queueAutoSendHint}',
                key: _queueExpandedTitleKey,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
            if (count >= 2)
              TextButton(
                key: const Key('chat_queue_clear_all'),
                onPressed: () => unawaited(_confirmClear(context)),
                style: TextButton.styleFrom(
                  foregroundColor: colorScheme.error,
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 28),
                  textStyle: const TextStyle(fontSize: 11),
                ),
                child: Text(l10n.chat_queueClearAllShort),
              ),
            IconButton(
              icon: const Icon(Icons.expand_less, size: 18),
              tooltip: l10n.chat_queueCollapse,
              onPressed: _toggleExpanded,
              color: colorScheme.onSurfaceVariant,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExpandedBody(BuildContext context, List<_QueueView> items) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(height: 1, thickness: 1, color: colorScheme.outlineVariant),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: _queueExpandedMaxHeight),
          child: ReorderableListView.builder(
            shrinkWrap: true,
            primary: false,
            buildDefaultDragHandles: false,
            padding: const EdgeInsets.only(bottom: 4),
            itemCount: items.length,
            onReorder: (oldIndex, newIndex) =>
                _handleReorder(items, oldIndex, newIndex),
            itemBuilder: (context, index) {
              final item = items[index];
              final deleting = _pendingDeletes.contains(item.id);
              return _QueueExpandedRow(
                key: ValueKey('chat_queue_row_${item.id}'),
                index: index,
                item: item,
                optimistic: item.optimistic,
                onPin: item.optimistic || index == 0
                    ? null
                    : () => widget.onReorder?.call(item.id, 0),
                onEdit: item.optimistic
                    ? null
                    : () => unawaited(_editItem(context, item)),
                onWithdraw: item.optimistic
                    ? null
                    : () => unawaited(_withdraw(item.id)),
                onDelete:
                    deleting || item.optimistic ? null : () => _delete(item.id),
                deleting: deleting,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _statusDot(BuildContext context) => Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary,
          shape: BoxShape.circle,
        ),
      );

  void _handleReorder(List<_QueueView> items, int oldIndex, int newIndex) {
    final reorder = widget.onReorder;
    if (reorder == null || oldIndex < 0 || oldIndex >= items.length) return;
    // 0ms 乐观行不对应任何主机 request_id；它还在列表里时可见位置与主机
    // 的真实队列下标也不一致，重排一律等权威快照到达后再说。
    if (items.any((item) => item.optimistic)) return;
    // ReorderableListView 的 newIndex 是「插入点」，向下拖时要减一换算成
    // 最终的 0-based 绝对位置；只发一次 reorder 帧。
    final targetIndex = (newIndex > oldIndex ? newIndex - 1 : newIndex)
        .clamp(0, items.length - 1);
    if (targetIndex == oldIndex) return;
    reorder(items[oldIndex].id, targetIndex);
  }

  void _delete(String id) {
    if (_pendingDeletes.contains(id)) return;
    setState(() => _pendingDeletes.add(id));
    widget.onDelete(id);
    // 同步 void 回调没有 ACK：锁只用来保证「最多 15s 内不再对同一 id 发
    // 第二帧 remove」，不是可见 loading。条目从快照消失或兜底到期即解锁；
    // 护盾同帧移走条目时，锁会由 _buildPanel 直接清掉。
    _deleteTimers[id]?.cancel();
    _deleteTimers[id] = Timer(_deleteFallback, () {
      _deleteTimers.remove(id);
      if (!mounted) return;
      if (_pendingDeletes.remove(id)) setState(() {});
    });
  }

  Future<void> _withdraw(String id) async {
    final async = widget.onWithdrawAsync;
    if (async == null) {
      widget.onWithdraw?.call(id);
      return;
    }
    try {
      await async(id);
    } catch (_) {
      // 失败文案由控制器经事件总线发，这里不再叠一条 SnackBar。
    }
  }

  Future<QueueEditResult> _submitEdit(String id, String content) async {
    final async = widget.onEditAsync;
    if (async == null) {
      widget.onEdit(id, content);
      return QueueEditResult.applied;
    }
    try {
      return await async(id, content);
    } catch (_) {
      return QueueEditResult.failed;
    }
  }

  Future<void> _editItem(BuildContext context, _QueueView item) async {
    final isWide = MediaQuery.sizeOf(context).width >= 600;
    final sheet = _QueueEditSheet(
      initialContent: item.content,
      onSubmit: (content) => _submitEdit(item.id, content),
    );
    if (isWide) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: sheet,
          ),
        ),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // 移动端自适应高度：键盘弹出时把 sheet 顶上去。
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: sheet,
      ),
    );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.chat_queueClearAll),
        content: Text(l10n.chat_queueClearConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.common_cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              l10n.common_delete,
              style: TextStyle(color: colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (ok == true && mounted) widget.onClearAll();
  }
}

/// 面板内部统一视图：同时接主机 `QueuedItem`（含 §4 增量元数据）与旧调用方
/// 传入的 `QueuedMessage`，避免把 int 附件数硬凑成 `AttachmentData` 列表。
class _QueueView {
  const _QueueView({
    required this.id,
    required this.content,
    this.attachmentCount = 0,
    this.hasQuote = false,
    this.quoteText,
    this.instructionName,
    this.optimistic = false,
  });

  final String id;
  final String content;
  final int attachmentCount;
  final bool hasQuote;
  final String? quoteText;
  final String? instructionName;

  /// 本机 0ms 乐观排队项：主机还没认领，任何队列操作都会 `not_found`。
  final bool optimistic;

  factory _QueueView.fromQueuedItem(
    QueuedItem item, {
    bool optimistic = false,
  }) {
    // 主机没下发这些字段时（老主机 / 老模型）按缺省处理，不留死图标。
    final quote = _asText(item.replyQuote);
    final replyTo = _asText(item.replyToId);
    return _QueueView(
      id: item.requestId,
      content: item.content,
      attachmentCount: _asCount(item.attachmentCount),
      hasQuote: (replyTo?.isNotEmpty ?? false) || (quote?.isNotEmpty ?? false),
      quoteText: quote,
      instructionName: _asText(item.instructionName),
      optimistic: optimistic,
    );
  }

  factory _QueueView.fromQueuedMessage(
    QueuedMessage item, {
    bool optimistic = false,
  }) =>
      _QueueView(
        id: item.id,
        content: item.content,
        attachmentCount: item.attachments?.length ?? 0,
        hasQuote: item.replyToId != null ||
            (item.replyQuoteText?.isNotEmpty ?? false),
        quoteText: item.replyQuoteText,
        instructionName: _asText(item.instructionName),
        optimistic: optimistic,
      );
}

/// 元数据字段都是「可选 + 缺省」，用 Object? 承接以兼容 int/int?、String/String?。
int _asCount(Object? raw) => raw is num ? raw.toInt() : 0;
String? _asText(Object? raw) => raw?.toString();

class _QueueExpandedRow extends StatelessWidget {
  const _QueueExpandedRow({
    super.key,
    required this.index,
    required this.item,
    required this.onPin,
    required this.onEdit,
    required this.onWithdraw,
    required this.onDelete,
    required this.deleting,
    this.optimistic = false,
  });

  final int index;
  final _QueueView item;
  final VoidCallback? onPin;
  final VoidCallback? onEdit;
  final VoidCallback? onWithdraw;
  final VoidCallback? onDelete;
  final bool deleting;
  final bool optimistic;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          optimistic
              ? const SizedBox(width: 20, height: 16)
              : ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Icon(
                      Icons.drag_handle,
                      size: 16,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
          Text(
            '[${index + 1}]',
            style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.content,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colorScheme.onSurface),
                ),
                if (item.attachmentCount > 0 ||
                    item.hasQuote ||
                    item.instructionName?.isNotEmpty == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(
                      // 和折叠行一样给每颗 pill 一个 Flexible：窄屏上 3 颗
                      // 微标 / 很长的 instructionName 否则会把 Row 撑溢出。
                      children: _queueMetadataPills(
                            context,
                            item,
                            compact: false,
                          )
                          .map((pill) => Flexible(child: pill))
                          .toList(growable: false),
                    ),
                  ),
              ],
            ),
          ),
          if (optimistic)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Text(
                l10n.pouch_busy,
                style: TextStyle(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else ...[
            if (onPin != null)
              _compactTextAction(context, l10n.chat_queuePinTop, onPin!),
            _compactTextAction(context, l10n.common_edit, onEdit!),
            IconButton(
              icon: const Icon(Icons.reply, size: 16),
              tooltip: l10n.chat_queueRetract,
              onPressed: onWithdraw,
              color: colorScheme.onSurfaceVariant,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              visualDensity: VisualDensity.compact,
            ),
            deleting
                ? const SizedBox(
                    width: 28,
                    height: 28,
                    child: Center(
                      child: SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 1.5),
                      ),
                    ),
                  )
                : IconButton(
                    icon: const Icon(Icons.close, size: 16),
                    tooltip: l10n.common_delete,
                    onPressed: onDelete,
                    color: colorScheme.onSurfaceVariant,
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 28, minHeight: 28),
                    visualDensity: VisualDensity.compact,
                  ),
          ],
        ],
      ),
    );
  }
}

Widget _compactTextAction(
    BuildContext context, String label, VoidCallback onTap) {
  return Padding(
    padding: const EdgeInsets.only(left: 2),
    child: TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        minimumSize: const Size(0, 26),
        textStyle: const TextStyle(fontSize: 11),
      ),
      child: Text(label),
    ),
  );
}

/// 元信息微标：折叠态跟在队首全文后面，展开态跟在正文第二行。
/// 数据来自主机 §4 的 attachment_count / reply_quote / instruction_name。
List<Widget> _queueMetadataPills(
  BuildContext context,
  _QueueView item, {
  required bool compact,
}) {
  final l10n = AppLocalizations.of(context);
  final colorScheme = Theme.of(context).colorScheme;
  Widget pill(String label, [String? tooltip]) {
    final child = Container(
      margin: const EdgeInsets.only(left: 4),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: compact ? 10 : 11,
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    );
    return tooltip == null || tooltip.isEmpty
        ? child
        : Tooltip(message: tooltip, child: child);
  }

  return [
    if (item.attachmentCount > 0)
      pill(l10n.chat_queueAttachmentCount(item.attachmentCount)),
    if (item.hasQuote)
      pill(
        '↩ ${l10n.chat_queueQuote}',
        item.quoteText?.isNotEmpty == true
            ? item.quoteText
            : l10n.chat_queueQuote,
      ),
    if (item.instructionName?.isNotEmpty == true)
      pill('⚡ ${item.instructionName!}', l10n.chat_queueInstruction),
  ];
}

/// 自适应编辑层：移动端是底部 sheet，桌面端居中弹层。
/// minLines 3 / maxLines 8、Cmd/Ctrl+Enter 保存、保存中 spinner，
/// 只有 onEditAsync 回 true 才关闭，失败保留输入并内联报错。
class _QueueEditSheet extends StatefulWidget {
  const _QueueEditSheet({
    required this.initialContent,
    required this.onSubmit,
  });

  final String initialContent;
  final Future<QueueEditResult> Function(String content) onSubmit;

  @override
  State<_QueueEditSheet> createState() => _QueueEditSheetState();
}

class _QueueEditSheetState extends State<_QueueEditSheet> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialContent)
      ..selection = TextSelection.collapsed(
        offset: widget.initialContent.length,
      );
    // 输入框本身处理 Cmd/Ctrl+Enter，避免被多行 TextField 的换行处理吞掉。
    _focusNode = FocusNode(onKeyEvent: (node, event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.enter &&
          (HardwareKeyboard.instance.isMetaPressed ||
              HardwareKeyboard.instance.isControlPressed)) {
        unawaited(_save());
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || _controller.text.trim().isEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    QueueEditResult result;
    try {
      result = await widget.onSubmit(_controller.text);
    } catch (_) {
      result = QueueEditResult.failed;
    }
    if (!mounted) return;
    if (result == QueueEditResult.applied || result == QueueEditResult.gone) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _saving = false;
      _error = AppLocalizations.of(context).chat_queueEditFailed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    // 焦点落在按钮等其它节点时也支持快捷键保存。
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () =>
            unawaited(_save()),
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): () =>
            unawaited(_save()),
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.chat_queueEditTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              focusNode: _focusNode,
              autofocus: true,
              minLines: 3,
              maxLines: 8,
              onChanged: (_) {
                // 输入变化时刷新「保存」的禁用态并清掉上一次内联报错。
                setState(() => _error = null);
              },
              decoration: InputDecoration(
                hintText: l10n.chat_queueEditHint,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(fontSize: 12, color: colorScheme.error),
                ),
              ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  child: Text(l10n.common_cancel),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _saving || _controller.text.trim().isEmpty
                      ? null
                      : () => unawaited(_save()),
                  child: _saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l10n.chat_queueSave),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

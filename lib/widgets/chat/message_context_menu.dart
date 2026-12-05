import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../../models/message.dart';
import '../../services/group/group_task_status.dart';
import '../../l10n/app_localizations.dart';
import '../../services/error_handler_service.dart';
import '../../services/diagnostic_context.dart';
import '../../services/diagnostic_bundle_service.dart';
import '../../services/diagnostic_log_service.dart';
import '../jade_slip_quick_create/jade_slip_quick_create_seed.dart';
import '../jade_slip_quick_create/quick_create_strings.dart';

/// A single action in the message floating context menu.
class MessageMenuAction {
  final String label;
  final VoidCallback onTap;
  final Color? color;

  const MessageMenuAction({
    required this.label,
    required this.onTap,
    this.color,
  });
}

/// 整个浮层（一级横排或「更多」二级面板）的根 widget 锚点。
/// 供 widget test 判断菜单是否存在 / 取定位矩形，避免依赖具体文案或 locale。
@visibleForTesting
const ValueKey<String> messageContextMenuPanelKey =
    ValueKey<String>('message_context_menu_panel');

/// Resolves what the Copy action should write to the clipboard: the user's
/// current range selection when one exists, otherwise the full message.
@visibleForTesting
String resolveMessageCopyText(
  String fullContent,
  SelectedContent? selected,
) {
  if (selected != null && selected.plainText.isNotEmpty) {
    return selected.plainText;
  }
  return GroupTaskStatusParser.strip(fullContent);
}

/// 浮层的一次性摘除句柄。
///
/// [OverlayEntry.mounted] 看的是浮层 widget 是否已在树上，插入后到首帧构建
/// 之间为 false、remove() 之后又仍有一帧为 true，两个方向都不能作为
/// 「是否已摘除」的判据。菜单动作与宿主的滚动收起可能摘同一个浮层，这里
/// 用一次性标记保证幂等、且与调用顺序无关。
class MessageMenuHandle {
  MessageMenuHandle(this._entry);

  OverlayEntry? _entry;

  bool get mounted => _entry != null;

  /// 摘除浮层；返回本次调用是否真的摘掉了（重复调用返回 false）。
  bool remove() {
    final entry = _entry;
    if (entry == null) return false;
    _entry = null;
    entry.remove();
    return true;
  }
}

/// Shows a WeChat-style floating context menu anchored to [anchorRect].
///
/// 一级横排只放高频操作；排障与单条存指令收在「更多」二级面板里，切换时
/// 浮层不销毁，选区不会丢失。[anchorTapPosition] 是长按/右键的触点，气泡
/// 过大时改用它就近锚定，避免菜单被 clamp 到屏幕最顶/最底。
///
/// Returns a [MessageMenuHandle] so the caller can dismiss it.
MessageMenuHandle showMessageContextMenu(
  BuildContext context, {
  required Message message,
  required Rect anchorRect,
  required bool isGroupMode,
  String? channelId,
  Offset? anchorTapPosition,
  required void Function(String? selectedText) onReply,
  VoidCallback? onViewTrace,
  void Function(String content)? onDistillInstruction,
  VoidCallback? onDismiss,

  /// 在摘浮层之前通知宿主。宿主的滚动监听必须此刻就停：afterClose 里引用
  /// 回复 / 打开编辑器可能同步移动消息列表，浮层若被滚动监听再摘一次，
  /// 幂等句柄之外还会多走一次收起分支。
  VoidCallback? onWillClose,
  void Function(Rect panelRect)? onPanelBoundsChanged,
  SelectedContent? Function()? getSelectedContent,
  JadeSlipConvertRequest? onConvertToJadeSlip,
  // 流式 chunk 会不断用新 Message 重建气泡；动作闭包按「点击时」取值，
  // 不用长按那一刻的半截文本 / 缺失 trace_id。
  Message Function()? getMessage,
}) {
  final menuL10n = AppLocalizations.of(context);
  final distillInstruction = onDistillInstruction;

  Message currentMessage() => getMessage?.call() ?? message;

  late final MessageMenuHandle menuHandle;

  void closeMenu({VoidCallback? afterClose}) {
    // 先摘浮层：afterClose 里的同步滚动不该再让浮层被摘第二次。
    final removed = menuHandle.remove();
    // 浮层已被滚动 / 外部轻点摘掉时（removed=false），这是迟到的一代：
    // 动作照常执行（用户确实点了按钮），但不再通知宿主停监听 / 收尾，
    // 免得干扰已经开始的下一代菜单。
    // onWillClose / afterClose 都可能抛异常（宿主副作用、导航断言），
    // 动作与宿主状态仍要在 finally 里收尾。
    try {
      if (removed) onWillClose?.call();
      afterClose?.call();
    } finally {
      if (removed) onDismiss?.call();
    }
  }

  void copyText() {
    // Prefer the user's current range selection (e.g. narrowed with the
    // selection handles) when one exists; otherwise fall back to the whole
    // message. Writing to the clipboard explicitly avoids the
    // SelectableRegion.copySelection no-op when the selection is empty
    // (common on mobile before Markdown selectables finish registering /
    // selectAll races), which looked like a successful Copy with nothing
    // pasted.
    Clipboard.setData(
      ClipboardData(
        text: resolveMessageCopyText(
          currentMessage().content,
          getSelectedContent?.call(),
        ),
      ),
    );
    showTopToast(
      context,
      menuL10n.chat_copiedToClipboard,
      icon: Icons.check_circle,
      color: Colors.green,
    );
  }

  void copyDiagnostics() {
    // 只带 ID 与构建号，不带聊天正文：用户把这段贴给 Agent 即可定位回合。
    final text =
        DiagnosticContext.fromMessage(currentMessage(), channelId: channelId)
            .toCopyText(DiagnosticLogService.instance.identity);
    Clipboard.setData(ClipboardData(text: text));
    showTopToast(
      context,
      menuL10n.diag_copied,
      icon: Icons.check_circle,
      color: Colors.green,
    );
  }

  Future<void> packageDiagnostics() async {
    // 直接从有问题的那条消息出包，context.json 自动带上会话与消息 ID，
    // 用户不必再描述「是哪个对话」。
    final ctx =
        DiagnosticContext.fromMessage(currentMessage(), channelId: channelId);
    showTopToast(
      context,
      menuL10n.diag_bundleWorking,
      icon: Icons.upload_file,
      color: Colors.blue,
    );
    try {
      await DiagnosticBundleService.instance.createAndShare(context: ctx);
    } catch (_) {
      // 出包可能耗时数秒，期间气泡所在 widget 可能已经销毁。
      if (!context.mounted) return;
      showTopToast(
        context,
        menuL10n.diag_bundleFailed,
        icon: Icons.error_outline,
        color: Colors.red,
      );
    }
  }

  // ── 一级：始终高频、移动端稳定单行横排 ──
  final primaryActions = <MessageMenuAction>[
    MessageMenuAction(
      label: menuL10n.common_copy,
      onTap: () => closeMenu(afterClose: copyText),
    ),
    if (!message.from.isUser || isGroupMode)
      MessageMenuAction(
        label: menuL10n.common_reply,
        onTap: () => closeMenu(
          afterClose: () {
            // 与复制一致：优先携带当前选区文字，未选中时回退整条引用。
            final selected = getSelectedContent?.call()?.plainText;
            onReply((selected == null || selected.isEmpty) ? null : selected);
          },
        ),
      ),
    if (onConvertToJadeSlip != null)
      MessageMenuAction(
        label: qc(menuL10n, 'convertToSlip'),
        onTap: () => closeMenu(afterClose: () {
          final selected = getSelectedContent?.call()?.plainText;
          final live = currentMessage();
          final text = (selected == null || selected.trim().isEmpty)
              ? resolveMessageCopyText(live.content, null)
              : selected;
          onConvertToJadeSlip(JadeSlipQuickCreateSeed(
            rawText: text,
            attachmentUris: jadeSlipAttachmentUrisFromMetadata(
              live.metadata,
            ),
            sourceChannelId: channelId ?? live.channelId ?? '',
          ));
        }),
      ),
  ];

  // ── 二级：业务沉淀 / 诊断排障，两组之间用细分隔线分开 ──
  final businessActions = <MessageMenuAction>[
    if (distillInstruction != null)
      MessageMenuAction(
        // 单条消息 / 选区直达编辑器；会话级「让 AI 总结讨论」在顶栏
        // 「当前讨论转化」菜单，两者文案必须不同名。
        label: menuL10n.chat_saveAsInstruction,
        onTap: () {
          final text = resolveMessageCopyText(
            currentMessage().content,
            getSelectedContent?.call(),
          );
          closeMenu(afterClose: () => distillInstruction(text));
        },
      ),
  ];
  final diagnosticActions = <MessageMenuAction>[
    if (onViewTrace != null)
      MessageMenuAction(
        label: menuL10n.chat_viewTrace,
        onTap: () => closeMenu(afterClose: onViewTrace),
      ),
    MessageMenuAction(
      label: menuL10n.chat_copyDiagnostics,
      onTap: () => closeMenu(afterClose: copyDiagnostics),
    ),
    MessageMenuAction(
      label: menuL10n.settings_diagBundle,
      onTap: () => closeMenu(afterClose: () {
        unawaited(packageDiagnostics());
      }),
    ),
  ];
  final secondaryGroups = <List<MessageMenuAction>>[
    if (businessActions.isNotEmpty) businessActions,
    if (diagnosticActions.isNotEmpty) diagnosticActions,
  ];

  final entry = OverlayEntry(
    builder: (overlayContext) => _MessageFloatingMenuOverlay(
      anchorRect: anchorRect,
      anchorTapPosition: anchorTapPosition,
      primaryActions: primaryActions,
      secondaryGroups: secondaryGroups,
      moreLabel: menuL10n.common_more,
      backLabel: menuL10n.common_back,
      onPanelBoundsChanged: onPanelBoundsChanged,
    ),
  );

  menuHandle = MessageMenuHandle(entry);
  Overlay.of(context, rootOverlay: true).insert(entry);
  return menuHandle;
}

/// WeChat-style dark floating toolbar with a downward arrow.
///
/// 点「更多」时在**同一个浮层**里原地切到二级面板：不销毁浮层、
/// 不触发 onDismiss，SelectionArea 与选区都保持原样。
class _MessageFloatingMenuOverlay extends StatefulWidget {
  final Rect anchorRect;
  final Offset? anchorTapPosition;
  final List<MessageMenuAction> primaryActions;
  final List<List<MessageMenuAction>> secondaryGroups;
  final String moreLabel;
  final String backLabel;
  final void Function(Rect panelRect)? onPanelBoundsChanged;

  const _MessageFloatingMenuOverlay({
    required this.anchorRect,
    required this.anchorTapPosition,
    required this.primaryActions,
    required this.secondaryGroups,
    required this.moreLabel,
    required this.backLabel,
    this.onPanelBoundsChanged,
  });

  @override
  State<_MessageFloatingMenuOverlay> createState() =>
      _MessageFloatingMenuOverlayState();
}

class _MessageFloatingMenuOverlayState
    extends State<_MessageFloatingMenuOverlay> {
  final _panelKey = GlobalKey();
  bool _showSecondary = false;

  void _reportBounds({int retries = 3}) {
    final box = _panelKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) {
      if (retries > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _reportBounds(retries: retries - 1);
        });
        // 回调本身不申请帧；面板首帧没尺寸时没有别的脏帧，重试会永远挂着，
        // 宿主的 _menuPanelRect 就一直是 null。
        SchedulerBinding.instance.scheduleFrame();
      }
      return;
    }
    widget.onPanelBoundsChanged?.call(
      box.localToGlobal(Offset.zero) & box.size,
    );
  }

  void _switchSecondary(bool value) {
    if (_showSecondary == value) return;
    // build 里每帧都会重报边界，二级面板变高 / 换位后自然跟着更新。
    setState(() => _showSecondary = value);
  }

  static const _menuBg = Color(0xFF4C4C4C);
  static const _arrowSize = 8.0;
  static const _gap = 10.0;
  // 默认尺寸；系统大字号时由 _labelLineHeight 反推更大的值（见 build）。
  static const _menuBarHeight = 42.0;
  static const _verticalItemHeight = 44.0;
  static const _backHeaderHeight = 38.0;
  static const _groupDividerHeight = 1.0;
  // 横排按钮上下留白沿用旧的 vertical: 11；竖排项与返回栏给 12 的余量。
  static const _horizontalBarPadding = 22.0;
  static const _verticalItemPadding = 12.0;

  Rect _effectiveAnchor(double screenHeight, EdgeInsets padding) {
    final usableHeight =
        math.max(0.0, screenHeight - padding.top - padding.bottom);
    final tap = widget.anchorTapPosition;
    final oversized = widget.anchorRect.height > usableHeight * 0.45 ||
        widget.anchorRect.top < padding.top ||
        widget.anchorRect.bottom > screenHeight - padding.bottom;
    if (tap != null && oversized) {
      // 超大气泡：用触点构造紧凑虚拟锚点，菜单就近落在手指/鼠标旁边。
      return Rect.fromCenter(center: tap, width: 24, height: 32);
    }
    return widget.anchorRect;
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    const horizontalMargin = 12.0;
    final maxMenuWidth = screenSize.width - horizontalMargin * 2;

    final groups = widget.secondaryGroups
        .where((group) => group.isNotEmpty)
        .toList(growable: false);
    final hasSecondary = groups.isNotEmpty;
    final secondary = _showSecondary && hasSecondary;
    final primary = <MessageMenuAction>[
      ...widget.primaryActions,
      if (hasSecondary)
        MessageMenuAction(
          label: widget.moreLabel,
          onTap: () => _switchSecondary(true),
        ),
    ];

    // 宽度已经按 MediaQuery.textScaler 测了，高度不能还是硬编码：系统字号
    // 放大后 14px 文案的行高会超过 42 / 44，SizedBox 的紧约束就会让横排
    // 按钮 / 二级项垂直溢出。用实际行高（含中文 fallback 字体 metrics）反推
    // 各段高度，并保证 barHeight 与子项渲染高度严格一致。
    final labelHeight = _labelLineHeight(context, <String>[
      ...primary.map((action) => action.label),
      for (final group in groups)
        for (final action in group) action.label,
      widget.backLabel,
    ]);
    final itemHeight =
        math.max(_verticalItemHeight, labelHeight + _verticalItemPadding);
    final backHeaderHeight =
        math.max(_backHeaderHeight, labelHeight + _verticalItemPadding);
    final horizontalBarHeight =
        math.max(_menuBarHeight, labelHeight + _horizontalBarPadding);

    late final double menuWidth;
    late final double barHeight;
    late final bool vertical;
    if (secondary) {
      final items = <MessageMenuAction>[
        for (final group in groups) ...group,
      ];
      vertical = false;
      menuWidth = math.min(
        math.max(_longestLabelWidth(context, items) + 32, 176.0),
        maxMenuWidth,
      );
      // 高度必须和 _buildSecondaryMenu 实际渲染的子项严格一致，
      // 否则 SizedBox 的紧约束会让 Column 溢出。
      barHeight = backHeaderHeight +
          items.length * itemHeight +
          math.max(0, groups.length - 1) * _groupDividerHeight;
    } else {
      final horizontalWidth = _estimateMenuWidth(context, primary) + 8;
      vertical = horizontalWidth > maxMenuWidth;
      menuWidth = vertical
          ? (_longestLabelWidth(context, primary) + 32)
              .clamp(140.0, maxMenuWidth)
          : horizontalWidth;
      barHeight =
          vertical ? primary.length * itemHeight : horizontalBarHeight;
    }

    final effectiveAnchor = _effectiveAnchor(screenSize.height, padding);
    final anchorCenterX = effectiveAnchor.center.dx;
    var left = anchorCenterX - menuWidth / 2;
    left = left.clamp(
      horizontalMargin,
      math.max(
          horizontalMargin, screenSize.width - menuWidth - horizontalMargin),
    );

    final usableHeight =
        math.max(0.0, screenSize.height - padding.top - padding.bottom);
    // 软键盘高度走 viewInsets 而不是 padding，二级面板不能被键盘压住。
    final bottomInset =
        math.max(padding.bottom, MediaQuery.viewInsetsOf(context).bottom);
    final minTop = padding.top + 4;
    final panelHeight = barHeight + _arrowSize;
    final maxTop = math.max(
      minTop,
      screenSize.height - panelHeight - bottomInset - 4,
    );
    final anchorY = effectiveAnchor.center.dy;

    var showAbove = anchorY > padding.top + usableHeight * 0.4;
    // maxTop 已经扣过 panelHeight，所以「下方放得下」的判据是
    // `anchor.bottom + gap <= maxTop`（即 spaceBelow >= 0），不能再拿
    // panelHeight 和 spaceBelow 比一次，否则等于要求 2×panelHeight 的余量。
    final spaceAbove = effectiveAnchor.top - _gap - minTop;
    final spaceBelow = maxTop - (effectiveAnchor.bottom + _gap);
    final fitsAbove = panelHeight <= spaceAbove;
    final fitsBelow = spaceBelow >= 0;
    if (showAbove && !fitsAbove && fitsBelow) {
      showAbove = false;
    } else if (!showAbove && !fitsBelow && fitsAbove) {
      showAbove = true;
    }

    var top = showAbove
        ? effectiveAnchor.top - _gap - panelHeight
        : effectiveAnchor.bottom + _gap;
    top = top.clamp(minTop, maxTop);

    final arrowOnTop = !showAbove;
    // clamp 之后按整块锚矩形的实际落位判断是否重叠；重叠时隐藏箭头，
    // 免得画出一个指向面板内部 / 面板外的错误方向。
    final panelBottom = top + panelHeight;
    final overlapsAnchor =
        effectiveAnchor.bottom > top && effectiveAnchor.top < panelBottom;
    final arrowVisible = !overlapsAnchor &&
        (showAbove
            ? panelBottom <= effectiveAnchor.top
            : top >= effectiveAnchor.bottom);
    final arrowLeft = (anchorCenterX - left - _arrowSize)
        .clamp(
          8.0,
          math.max(8.0, menuWidth - 20.0),
        )
        .toDouble();

    final menuWidget = SizedBox(
      width: menuWidth,
      height: barHeight,
      child: Material(
        color: _menuBg,
        elevation: 6,
        shadowColor: const Color(0x40000000),
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: secondary
            ? _buildSecondaryMenu(groups, itemHeight, backHeaderHeight)
            : vertical
                ? _buildVerticalMenu(primary, itemHeight)
                : _buildMenuContent(primary, barHeight),
      ),
    );

    final arrowWidget = arrowVisible
        ? Padding(
            padding: EdgeInsets.only(left: arrowLeft),
            child: CustomPaint(
              size: const Size(_arrowSize * 2, _arrowSize),
              painter: _MenuArrowPainter(
                color: _menuBg,
                pointsUp: arrowOnTop,
              ),
            ),
          )
        // 保持列高 = panelHeight，让回传的边界与实际布局一致。
        : const SizedBox(height: _arrowSize);

    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children:
          arrowOnTop ? [arrowWidget, menuWidget] : [menuWidget, arrowWidget],
    );

    // MediaQuery（窗口缩放 / 旋转 / 键盘）变化会让 left/top/width 重排；
    // 每次 build 后都重报边界，否则 MessageLongPressHandler 拿旧矩形判定
    // 「菜单外点击」，新位置上的按钮会点不到。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reportBounds();
    });

    return Positioned(
      key: _panelKey,
      left: left,
      top: top,
      width: menuWidth,
      child: TapRegion(
        // Web 上 SelectableRegion 的 onTapOutside 会 unfocus 并清空选区；
        // 同一 groupId 让浮层内的点击不算「外部」，点「更多」不丢选区。
        groupId: SelectableRegion,
        child: Material(
          key: messageContextMenuPanelKey,
          color: Colors.transparent,
          child: column,
        ),
      ),
    );
  }

  Widget _buildSecondaryMenu(
    List<List<MessageMenuAction>> groups,
    double itemHeight,
    double backHeaderHeight,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: backHeaderHeight,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: Colors.white24, width: 0.5),
              ),
            ),
            child: InkWell(
              onTap: () => _switchSecondary(false),
              splashColor: Colors.white24,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    const Icon(Icons.chevron_left,
                        size: 18, color: Colors.white70),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        widget.backLabel,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        for (var i = 0; i < groups.length; i++) ...[
          if (i > 0)
            const Divider(
              height: _groupDividerHeight,
              thickness: _groupDividerHeight,
              color: Colors.white24,
            ),
          for (final action in groups[i])
            _MenuActionButton(
                action: action, expanded: true, itemHeight: itemHeight),
        ],
      ],
    );
  }
}

double _estimateMenuWidth(
  BuildContext context,
  List<MessageMenuAction> actions,
) {
  const style = TextStyle(color: Colors.white, fontSize: 14);
  const buttonHPadding = 12.0;
  const dividerWidth = 0.5;
  final textScaler = MediaQuery.textScalerOf(context);
  var width = 0.0;
  for (var i = 0; i < actions.length; i++) {
    final painter = TextPainter(
      text: TextSpan(text: actions[i].label, style: style),
      textDirection: Directionality.of(context),
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    width += painter.width + buttonHPadding * 2;
    if (i < actions.length - 1) width += dividerWidth;
  }
  return width;
}

/// 同一 fontSize 下文案行高由字体 metrics + [MediaQuery.textScalerOf] 决定。
/// 用真实文案测一遍比 fontSize * 系数猜得准（中文会走 fallback 字体），
/// 菜单各段高度都跟着它长，大字号无障碍设置下才不会垂直溢出。
double _labelLineHeight(BuildContext context, Iterable<String> labels) {
  const style = TextStyle(fontSize: 14);
  final textScaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  var height = 0.0;
  for (final label in labels) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: direction,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    height = math.max(height, painter.height);
  }
  return height;
}

Widget _buildMenuContent(
  List<MessageMenuAction> actions,
  double barHeight,
) {
  // 横排按钮直接占满整条横栏：不再靠 vertical: 11 的 Padding 撑高度，
  // 大字号下也不会超出 SizedBox(height: barHeight) 的紧约束。
  return Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < actions.length; i++) ...[
        if (i > 0)
          Container(
            width: 0.5,
            margin: const EdgeInsets.symmetric(vertical: 10),
            color: Colors.white24,
          ),
        _MenuActionButton(action: actions[i], itemHeight: barHeight),
      ],
    ],
  );
}

Widget _buildVerticalMenu(
  List<MessageMenuAction> actions,
  double itemHeight,
) {
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final action in actions)
        _MenuActionButton(
            action: action, expanded: true, itemHeight: itemHeight),
    ],
  );
}

double _longestLabelWidth(
  BuildContext context,
  List<MessageMenuAction> actions,
) {
  const style = TextStyle(color: Colors.white, fontSize: 14);
  final textScaler = MediaQuery.textScalerOf(context);
  var width = 0.0;
  for (final action in actions) {
    final painter = TextPainter(
      text: TextSpan(text: action.label, style: style),
      textDirection: Directionality.of(context),
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    if (painter.width > width) width = painter.width;
  }
  return width;
}

class _MenuActionButton extends StatelessWidget {
  final MessageMenuAction action;
  final bool expanded;

  /// 已按系统字号放大后的行高：横排用横栏整高，竖排 / 二级用固定项高。
  final double itemHeight;

  const _MenuActionButton({
    required this.action,
    required this.itemHeight,
    this.expanded = false,
  });

  @override
  Widget build(BuildContext context) {
    final label = Text(
      action.label,
      style: TextStyle(
        color: action.color ?? Colors.white,
        fontSize: 14,
        fontWeight: FontWeight.w400,
      ),
      maxLines: 1,
      softWrap: false,
      // 极端长文案 / 大字号无障碍设置下宁可省略，也不要被 Clip 硬裁掉
      // 「更多」等最右侧按钮。
      overflow: TextOverflow.ellipsis,
    );
    return InkWell(
      onTap: action.onTap,
      splashColor: Colors.white24,
      highlightColor: Colors.white10,
      child: SizedBox(
        height: itemHeight,
        width: expanded ? double.infinity : null,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: expanded ? 16 : 12),
          child: Align(
            alignment: expanded ? Alignment.centerLeft : Alignment.center,
            child: label,
          ),
        ),
      ),
    );
  }
}

class _MenuArrowPainter extends CustomPainter {
  final Color color;
  final bool pointsUp;

  const _MenuArrowPainter({required this.color, required this.pointsUp});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final path = Path();
    if (pointsUp) {
      path.moveTo(size.width / 2, 0);
      path.lineTo(size.width, size.height);
      path.lineTo(0, size.height);
    } else {
      path.moveTo(0, 0);
      path.lineTo(size.width, 0);
      path.lineTo(size.width / 2, size.height);
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _MenuArrowPainter oldDelegate) =>
      color != oldDelegate.color || pointsUp != oldDelegate.pointsUp;
}

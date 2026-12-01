import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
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

/// Shows a WeChat-style floating context menu anchored to [anchorRect].
///
/// Returns the [OverlayEntry] so the caller can dismiss it.
OverlayEntry showMessageContextMenu(
  BuildContext context, {
  required Message message,
  required Rect anchorRect,
  required bool isGroupMode,
  String? channelId,
  required void Function(String? selectedText) onReply,
  VoidCallback? onViewTrace,
  void Function(String content)? onDistillInstruction,
  VoidCallback? onDismiss,
  void Function(Rect panelRect)? onPanelBoundsChanged,
  SelectedContent? Function()? getSelectedContent,
  JadeSlipConvertRequest? onConvertToJadeSlip,
}) {
  final menuL10n = AppLocalizations.of(context);
  final distillInstruction = onDistillInstruction;

  OverlayEntry? menuEntry;

  void closeMenu({VoidCallback? afterClose}) {
    afterClose?.call();
    menuEntry?.remove();
    menuEntry = null;
    onDismiss?.call();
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
          message.content,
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
    final text = DiagnosticContext.fromMessage(message, channelId: channelId)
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
    final ctx = DiagnosticContext.fromMessage(message, channelId: channelId);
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

  final actions = <MessageMenuAction>[
    if (onViewTrace != null)
      MessageMenuAction(
        label: menuL10n.chat_viewTrace,
        onTap: () => closeMenu(afterClose: onViewTrace),
      ),
    MessageMenuAction(
      label: menuL10n.common_copy,
      onTap: () => closeMenu(afterClose: copyText),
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
    MessageMenuAction(
      label: qc(menuL10n, 'convertToSlip'),
      onTap: () => closeMenu(afterClose: () {
        final selected = getSelectedContent?.call()?.plainText;
        final text = (selected == null || selected.trim().isEmpty)
            ? resolveMessageCopyText(message.content, null)
            : selected;
        onConvertToJadeSlip?.call(JadeSlipQuickCreateSeed(
          rawText: text,
          attachmentUris: jadeSlipAttachmentUrisFromMetadata(
            message.metadata,
          ),
          sourceChannelId: channelId ?? message.channelId ?? '',
        ));
      }),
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
    if (distillInstruction != null)
      MessageMenuAction(
        label: menuL10n.instructionSet_distill,
        onTap: () {
          final text = resolveMessageCopyText(
            message.content,
            getSelectedContent?.call(),
          );
          closeMenu(afterClose: () => distillInstruction(text));
        },
      ),
  ];

  menuEntry = OverlayEntry(
    builder: (overlayContext) => _MessageFloatingMenuOverlay(
      anchorRect: anchorRect,
      actions: actions,
      onPanelBoundsChanged: onPanelBoundsChanged,
    ),
  );

  final overlayState = Overlay.of(context, rootOverlay: true);
  overlayState.insert(menuEntry!);
  return menuEntry!;
}

/// WeChat-style dark floating toolbar with a downward arrow.
class _MessageFloatingMenuOverlay extends StatefulWidget {
  final Rect anchorRect;
  final List<MessageMenuAction> actions;
  final void Function(Rect panelRect)? onPanelBoundsChanged;

  const _MessageFloatingMenuOverlay({
    required this.anchorRect,
    required this.actions,
    this.onPanelBoundsChanged,
  });

  @override
  State<_MessageFloatingMenuOverlay> createState() =>
      _MessageFloatingMenuOverlayState();
}

class _MessageFloatingMenuOverlayState
    extends State<_MessageFloatingMenuOverlay> {
  final _panelKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reportBounds());
  }

  void _reportBounds({int retries = 3}) {
    final box = _panelKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) {
      if (retries > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _reportBounds(retries: retries - 1);
        });
      }
      return;
    }
    widget.onPanelBoundsChanged?.call(
      box.localToGlobal(Offset.zero) & box.size,
    );
  }

  static const _menuBg = Color(0xFF4C4C4C);
  static const _arrowSize = 8.0;
  static const _gap = 10.0;
  static const _menuBarHeight = 42.0;
  static const _verticalItemHeight = 44.0;

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    const horizontalMargin = 12.0;
    final maxMenuWidth = screenSize.width - horizontalMargin * 2;
    // TextPainter 比实际排版略窄，留一点余量，避免横条差几个像素就溢出。
    final horizontalWidth = _estimateMenuWidth(context, widget.actions) + 8;
    final vertical = horizontalWidth > maxMenuWidth;
    final menuWidth = vertical
        ? (_longestLabelWidth(context, widget.actions) + 32)
            .clamp(140.0, maxMenuWidth)
        : horizontalWidth;
    final barHeight =
        vertical ? widget.actions.length * _verticalItemHeight : _menuBarHeight;

    final anchorCenterX = widget.anchorRect.center.dx;
    var left = anchorCenterX - menuWidth / 2;
    left = left.clamp(
      horizontalMargin,
      screenSize.width - menuWidth - horizontalMargin,
    );

    final showAbove = widget.anchorRect.center.dy > screenSize.height * 0.4;
    final arrowLeft =
        (anchorCenterX - left - _arrowSize).clamp(8.0, menuWidth - 20.0);
    final panelHeight = barHeight + _arrowSize;

    var top = showAbove
        ? widget.anchorRect.top - _gap - panelHeight
        : widget.anchorRect.bottom + _gap;
    top = top.clamp(
      padding.top + 4,
      screenSize.height - panelHeight - padding.bottom - 4,
    );

    final menuWidget = SizedBox(
      width: menuWidth,
      height: barHeight,
      child: Material(
        color: _menuBg,
        elevation: 6,
        shadowColor: const Color(0x40000000),
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: vertical
            ? _buildVerticalMenu(widget.actions)
            : _buildMenuContent(widget.actions),
      ),
    );

    final arrowWidget = Padding(
      padding: EdgeInsets.only(left: arrowLeft),
      child: CustomPaint(
        size: const Size(_arrowSize * 2, _arrowSize),
        painter: _MenuArrowPainter(
          color: _menuBg,
          pointsUp: !showAbove,
        ),
      ),
    );

    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children:
          showAbove ? [menuWidget, arrowWidget] : [arrowWidget, menuWidget],
    );

    return Positioned(
      key: _panelKey,
      left: left,
      top: top,
      width: menuWidth,
      child: Material(
        color: Colors.transparent,
        child: column,
      ),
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
  var width = 0.0;
  for (var i = 0; i < actions.length; i++) {
    final painter = TextPainter(
      text: TextSpan(text: actions[i].label, style: style),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    width += painter.width + buttonHPadding * 2;
    if (i < actions.length - 1) width += dividerWidth;
  }
  return width;
}

Widget _buildMenuContent(List<MessageMenuAction> actions) {
  return IntrinsicHeight(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0)
            Container(
              width: 0.5,
              margin: const EdgeInsets.symmetric(vertical: 10),
              color: Colors.white24,
            ),
          _MenuActionButton(action: actions[i]),
        ],
      ],
    ),
  );
}

Widget _buildVerticalMenu(List<MessageMenuAction> actions) {
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final action in actions)
        _MenuActionButton(action: action, expanded: true),
    ],
  );
}

double _longestLabelWidth(
  BuildContext context,
  List<MessageMenuAction> actions,
) {
  const style = TextStyle(color: Colors.white, fontSize: 14);
  var width = 0.0;
  for (final action in actions) {
    final painter = TextPainter(
      text: TextSpan(text: action.label, style: style),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    if (painter.width > width) width = painter.width;
  }
  return width;
}

class _MenuActionButton extends StatelessWidget {
  final MessageMenuAction action;
  final bool expanded;

  const _MenuActionButton({
    required this.action,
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
    );
    return InkWell(
      onTap: action.onTap,
      splashColor: Colors.white24,
      highlightColor: Colors.white10,
      child: expanded
          ? SizedBox(
              height: _MessageFloatingMenuOverlayState._verticalItemHeight,
              width: double.infinity,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(alignment: Alignment.centerLeft, child: label),
              ),
            )
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: label,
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

import 'package:flutter/material.dart';

import 'bounded_expandable_body.dart';

/// A wrapper widget that allows long content to be collapsed/expanded.
///
/// Useful for "thinking" messages or verbose agent output that should
/// be collapsed by default or auto-collapsed when streaming finishes.
///
/// When collapsed, only the header is shown — content is fully hidden, unless
/// [collapsedPreview] is supplied (long replies show their opening lines so a
/// collapsed answer cannot be mistaken for a truncated one).
class CollapsibleMessageBubble extends StatefulWidget {
  final Widget child;
  final bool initiallyCollapsed;
  final bool autoCollapseOnComplete;
  final bool isStreaming;
  final String? title;
  final bool isMyMessage;

  /// Header label used only while collapsed. Long replies pass an explicit
  /// "Expand message" label here so the chevron + label say what to do.
  final String? collapsedLabel;

  /// Plain-text opening of the body, shown (max 3 lines) only while collapsed.
  /// The full body is still [child] and is rendered untouched once expanded.
  final String? collapsedPreview;

  /// When set, the expanded body gets this max height and scrolls internally.
  /// Thinking / tool progress can grow to tens of thousands of characters;
  /// leaving it unbounded stretches the bubble across several screens.
  final double? maxExpandedHeight;

  /// Label for the compact collapse row shown below a height-bounded body.
  final String? collapseLabel;

  const CollapsibleMessageBubble({
    Key? key,
    required this.child,
    this.initiallyCollapsed = false,
    this.autoCollapseOnComplete = false,
    this.isStreaming = false,
    this.title,
    this.isMyMessage = false,
    this.collapsedLabel,
    this.collapsedPreview,
    this.maxExpandedHeight,
    this.collapseLabel,
  }) : super(key: key);

  @override
  State<CollapsibleMessageBubble> createState() =>
      _CollapsibleMessageBubbleState();
}

class _CollapsibleMessageBubbleState extends State<CollapsibleMessageBubble> {
  late bool _isCollapsed;
  bool _wasStreaming = false;

  @override
  void initState() {
    super.initState();
    _isCollapsed = widget.initiallyCollapsed;
    _wasStreaming = widget.isStreaming;
  }

  @override
  void didUpdateWidget(covariant CollapsibleMessageBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Detect streaming completion: was streaming, now not streaming
    if (widget.autoCollapseOnComplete &&
        _wasStreaming &&
        !widget.isStreaming) {
      setState(() {
        _isCollapsed = true;
      });
    }
    _wasStreaming = widget.isStreaming;
  }

  void _toggle() {
    setState(() {
      _isCollapsed = !_isCollapsed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final headerColor =
        widget.isMyMessage ? Colors.white70 : onSurface.withValues(alpha: 0.54);
    final chevronColor =
        widget.isMyMessage ? Colors.white60 : onSurface.withValues(alpha: 0.45);
    final previewColor =
        widget.isMyMessage ? Colors.white70 : onSurface.withValues(alpha: 0.78);
    final label = _isCollapsed && widget.collapsedLabel != null
        ? widget.collapsedLabel!
        : widget.title;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Header row with title and toggle
        GestureDetector(
          onTap: _toggle,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: EdgeInsets.only(bottom: _isCollapsed ? 0 : 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _isCollapsed
                      ? Icons.chevron_right
                      : Icons.expand_more,
                  size: 18,
                  color: chevronColor,
                ),
                const SizedBox(width: 2),
                if (label != null)
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: headerColor,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (widget.isStreaming) ...[
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 10,
                    height: 10,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      valueColor: AlwaysStoppedAnimation<Color>(headerColor),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        // 折叠时长回答只留一个「详情」标题会被当成回复被截断。露出正文开头
        // 三行 + 明确的展开标签，用户既能确认全文在，又不必渲染整篇 Markdown。
        if (_isCollapsed &&
            widget.collapsedPreview != null &&
            widget.collapsedPreview!.isNotEmpty)
          GestureDetector(
            onTap: _toggle,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 2),
              child: Text(
                widget.collapsedPreview!,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: previewColor,
                ),
              ),
            ),
          ),
        if (!_isCollapsed) ...[
          if (widget.maxExpandedHeight != null)
            BoundedExpandableBody(
              maxHeight: widget.maxExpandedHeight!,
              followTail: widget.isStreaming,
              child: widget.child,
            )
          else
            widget.child,
          if (widget.maxExpandedHeight != null)
            CollapseBlockFooter(
              color: headerColor,
              label: widget.collapseLabel,
              onTap: _toggle,
            ),
        ],
      ],
    );
  }
}

import 'package:flutter/material.dart';

/// 展开后的限高可滚区：超过 [maxHeight] 的部分走内部滚动条，避免几十次工具
/// 调用或大段 thinking 把气泡撑到好几屏高。
///
/// [followTail] 为真（流式输出）时自动跟到内容末尾，用户手动往上滚动后停止
/// 跟随，直到再次滚回底部，免得新步骤把正在看的内容拽走。
class BoundedExpandableBody extends StatefulWidget {
  final Widget child;
  final double maxHeight;
  final bool followTail;

  const BoundedExpandableBody({
    super.key,
    required this.child,
    required this.maxHeight,
    this.followTail = false,
  });

  @override
  State<BoundedExpandableBody> createState() => _BoundedExpandableBodyState();
}

class _BoundedExpandableBodyState extends State<BoundedExpandableBody> {
  final ScrollController _controller = ScrollController();
  bool _pinnedToBottom = true;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_trackPin);
    _scheduleFollowTail();
  }

  @override
  void didUpdateWidget(covariant BoundedExpandableBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scheduleFollowTail();
  }

  @override
  void dispose() {
    _controller.removeListener(_trackPin);
    _controller.dispose();
    super.dispose();
  }

  void _trackPin() {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    // 内容变长但还没跟上时 maxScrollExtent 先变大，这里会短暂置为 false；
    // _scheduleFollowTail 已在布局前捕获跟随意图，这一帧结束跳到底后恢复。
    _pinnedToBottom = position.maxScrollExtent - position.pixels <= 24.0;
  }

  void _scheduleFollowTail() {
    // 在布局前捕获意图：这一帧里 _trackPin 可能因内容增长先置为 false。
    final shouldFollow = widget.followTail && _pinnedToBottom;
    if (!shouldFollow) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.followTail || !_controller.hasClients) return;
      final position = _controller.position;
      if (position.maxScrollExtent > 0 &&
          position.pixels < position.maxScrollExtent) {
        _controller.jumpTo(position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: widget.maxHeight),
      // 桌面平台的 ScrollBehavior 本就会给 Scrollable 套一层滚动条；这里统一
      // 换成常驻细滚动条，手机上也能看出限高区下面还有内容。内容没超高时
      // Scrollbar 自己不画滑块。
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: Scrollbar(
          controller: _controller,
          thumbVisibility: true,
          thickness: 4,
          radius: const Radius.circular(4),
          child: SingleChildScrollView(
            controller: _controller,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// 展开区下方的常驻「收起」入口。阶梯折叠区限高后，表头可能在气泡顶部而
/// 用户正看着底部的回答，这里让他们不必滑回顶部就能再折起来。
class CollapseBlockFooter extends StatelessWidget {
  final Color color;
  final String? label;
  final VoidCallback onTap;

  const CollapseBlockFooter({
    super.key,
    required this.color,
    required this.onTap,
    this.label,
  });

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.expand_less, size: 16, color: color),
              if (label != null && label!.isNotEmpty) ...[
                const SizedBox(width: 2),
                Text(label!, style: TextStyle(fontSize: 11, color: color)),
              ],
            ],
          ),
        ),
      );
}

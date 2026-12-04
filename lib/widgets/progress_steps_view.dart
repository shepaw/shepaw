import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/progress_step.dart';

/// 气泡上方的多层折叠区：摘要行 → 步骤列表 → 单步详情（思考正文 / 工具入参与执行结果）。
///
/// 数据来自主机下发的 `metadata.progress_steps`。摘要行流式时显示当前动作，
/// 结束后收成「思考 3 秒 · 5 次工具调用」；展开是逐行的步骤，带有耗时、
/// 思考正文或工具入参/输出/错误的步骤可以再点开查看详情（耗时按毫秒显示）。
class ProgressStepsView extends StatefulWidget {
  final List<ProgressStep> steps;

  /// 折叠区所属的这一段还在进行中（决定摘要行文案和转圈）。
  final bool isStreaming;
  final bool hasAnswer;
  final bool autoCollapse;
  final bool isMyMessage;

  /// 稳定状态键（如 `request_id` / `message.id`），用于在流式占位 id 切换为
  /// 落库 id 时保留用户手动展开/收起的折叠状态。
  final String? stateKey;

  /// 渲染步骤正文（思考文字）。由气泡传入，沿用气泡自己的 markdown 样式。
  final Widget Function(BuildContext context, String body, bool streaming)
      bodyBuilder;

  const ProgressStepsView({
    super.key,
    required this.steps,
    required this.isStreaming,
    required this.hasAnswer,
    required this.autoCollapse,
    required this.isMyMessage,
    required this.bodyBuilder,
    this.stateKey,
  });

  /// 摘要行文案。独立成纯函数，方便单测。
  static String headerText(
    AppLocalizations l10n,
    List<ProgressStep> steps, {
    required bool streaming,
  }) {
    if (streaming) {
      ProgressStep? running;
      for (final step in steps.reversed) {
        if (step.isRunning) {
          running = step;
          break;
        }
      }
      if (running == null) return l10n.progress_steps_working;
      if (running.type == ProgressStepType.thought) {
        return l10n.progress_steps_thinking;
      }
      final summary = running.summary;
      return summary == null
          ? '${running.title}…'
          : '${running.title}: $summary';
    }

    var thoughtMs = 0;
    var hasThought = false;
    var tools = 0;
    var failed = 0;
    for (final step in steps) {
      if (step.omitted > 0) {
        tools += step.omittedTools >= 0 ? step.omittedTools : step.omitted;
        continue;
      }
      switch (step.type) {
        case ProgressStepType.thought:
          hasThought = true;
          thoughtMs += step.duration?.inMilliseconds ?? 0;
        case ProgressStepType.tool:
          tools++;
          if (step.status == ProgressStepStatus.failed) failed++;
        case ProgressStepType.plan:
          break;
      }
    }
    final thoughtSeconds = thoughtMs >= 1000 ? (thoughtMs / 1000).round() : 0;
    final parts = <String>[
      if (hasThought)
        thoughtSeconds >= 1
            ? l10n.progress_steps_thought_for(thoughtSeconds)
            : l10n.progress_steps_thought,
      if (tools > 0) l10n.progress_steps_tool_calls(tools),
      if (failed > 0) l10n.progress_steps_failed(failed),
    ];
    if (parts.isEmpty) return steps.isEmpty ? '' : steps.first.title;
    return parts.join(' · ');
  }

  static String formatDuration(Duration d) {
    if (d.isNegative) return '';
    final seconds = (d.inMilliseconds + 500) ~/ 1000;
    if (seconds < 60) return '${seconds}s';
    return '${seconds ~/ 60}m ${seconds % 60}s';
  }

  static String formatDetailedDuration(Duration d) {
    if (d.isNegative) return '';
    return '${d.inMilliseconds}ms';
  }

  static IconData iconFor(ProgressStep step) {
    if (step.type == ProgressStepType.thought) return Icons.psychology_outlined;
    if (step.type == ProgressStepType.plan) return Icons.checklist;
    switch (step.toolKind) {
      case 'read':
        return Icons.description_outlined;
      case 'edit':
        return Icons.edit_outlined;
      case 'delete':
        return Icons.delete_outline;
      case 'move':
        return Icons.drive_file_move_outlined;
      case 'search':
        return Icons.search;
      case 'execute':
        return Icons.terminal;
      case 'fetch':
        return Icons.public;
      case 'think':
        return Icons.psychology_outlined;
      default:
        return Icons.build_outlined;
    }
  }

  @override
  State<ProgressStepsView> createState() => _ProgressStepsViewState();
}

/// 跨占位换壳（`streaming_*` → `peerhist_*`）保留用户手动展开/收起状态的小型 LRU 缓存。
class _SavedExpandState {
  bool expanded;
  bool userToggled;
  final Map<String, bool> stepOverride;

  _SavedExpandState({
    required this.expanded,
    required this.userToggled,
    Map<String, bool>? stepOverride,
  }) : stepOverride = stepOverride ?? <String, bool>{};
}

class _ProgressStepsViewState extends State<ProgressStepsView> {
  static final Map<String, _SavedExpandState> _savedStates = {};
  static const int _maxSavedStates = 128;

  late bool _expanded;
  bool _userToggled = false;
  final Map<String, bool> _stepOverride = {};

  @override
  void initState() {
    super.initState();
    final key = widget.stateKey;
    final saved = key != null && key.isNotEmpty ? _savedStates[key] : null;
    if (saved != null && saved.userToggled) {
      _expanded = saved.expanded;
      _userToggled = true;
      _stepOverride.addAll(saved.stepOverride);
    } else {
      _expanded = widget.isStreaming && !widget.hasAnswer;
    }
  }

  void _persistState() {
    final key = widget.stateKey;
    if (key == null || key.isEmpty) return;
    _savedStates.remove(key);
    _savedStates[key] = _SavedExpandState(
      expanded: _expanded,
      userToggled: _userToggled,
      stepOverride: Map<String, bool>.from(_stepOverride),
    );
    while (_savedStates.length > _maxSavedStates) {
      _savedStates.remove(_savedStates.keys.first);
    }
  }

  @override
  void didUpdateWidget(covariant ProgressStepsView old) {
    super.didUpdateWidget(old);
    if (old.stateKey != widget.stateKey) {
      final key = widget.stateKey;
      final saved = key != null && key.isNotEmpty ? _savedStates[key] : null;
      _stepOverride.clear();
      if (saved != null && saved.userToggled) {
        _expanded = saved.expanded;
        _userToggled = true;
        _stepOverride.addAll(saved.stepOverride);
      } else {
        _userToggled = false;
        _expanded = widget.isStreaming && !widget.hasAnswer;
      }
      return;
    }
    if (_userToggled || !widget.autoCollapse) return;
    final answerStarted = widget.hasAnswer && !old.hasAnswer;
    final finished = old.isStreaming && !widget.isStreaming;
    if ((answerStarted || finished) && _expanded) {
      setState(() => _expanded = false);
    }
  }

  bool _stepExpanded(ProgressStep step) {
    final override = _stepOverride[step.id];
    if (override != null) return override;
    // 正在流出来的思考默认摊开，看得到它在想什么；结束后自己收起。
    return widget.isStreaming &&
        step.isRunning &&
        step.type == ProgressStepType.thought;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final headerColor =
        widget.isMyMessage ? Colors.white70 : onSurface.withValues(alpha: 0.54);
    final chevronColor =
        widget.isMyMessage ? Colors.white60 : onSurface.withValues(alpha: 0.45);
    final header = ProgressStepsView.headerText(
      l10n,
      widget.steps,
      streaming: widget.isStreaming,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: () => setState(() {
            _userToggled = true;
            _expanded = !_expanded;
            _persistState();
          }),
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: EdgeInsets.only(bottom: _expanded ? 4 : 0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _expanded ? Icons.expand_more : Icons.chevron_right,
                  size: 18,
                  color: chevronColor,
                ),
                const SizedBox(width: 2),
                Flexible(
                  child: Text(
                    header,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: headerColor,
                    ),
                  ),
                ),
                if (widget.isStreaming) ...[
                  const SizedBox(width: 6),
                  _Spinner(color: headerColor),
                ],
              ],
            ),
          ),
        ),
        if (_expanded)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final step in widget.steps)
                  _StepRow(
                    step: step,
                    l10n: l10n,
                    color: headerColor,
                    isMyMessage: widget.isMyMessage,
                    expanded: _stepExpanded(step),
                    streaming: widget.isStreaming && step.isRunning,
                    bodyBuilder: widget.bodyBuilder,
                    onToggle: step.hasExpandableContent
                        ? () => setState(() {
                              _userToggled = true;
                              _stepOverride[step.id] = !_stepExpanded(step);
                              _persistState();
                            })
                        : null,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 交错输出（回答段 1 → 再次进入思考/工具）时在正文下方展示的紧凑实时状态条：
/// 顶部折叠区在正文开始后已自动收起（或已滚出视口上方），这里让用户始终能
/// 看到当前正在执行的思考或工具调用，而不是气泡底部一片静止。
class ProgressLiveActivityPill extends StatelessWidget {
  final List<ProgressStep> steps;
  final bool isMyMessage;

  const ProgressLiveActivityPill({
    super.key,
    required this.steps,
    required this.isMyMessage,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final fg = isMyMessage ? Colors.white70 : onSurface.withValues(alpha: 0.65);
    final bg = isMyMessage
        ? Colors.white.withValues(alpha: 0.12)
        : onSurface.withValues(alpha: 0.06);
    ProgressStep? active;
    for (final step in steps.reversed) {
      if (step.isRunning) {
        active = step;
        break;
      }
    }
    final label = ProgressStepsView.headerText(l10n, steps, streaming: true);
    final icon = active != null
        ? ProgressStepsView.iconFor(active)
        : Icons.hourglass_top_rounded;

    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Spinner(color: fg),
          const SizedBox(width: 6),
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: fg),
            ),
          ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  final ProgressStep step;
  final AppLocalizations l10n;
  final Color color;
  final bool isMyMessage;
  final bool expanded;
  final bool streaming;
  final VoidCallback? onToggle;
  final Widget Function(BuildContext, String, bool) bodyBuilder;

  const _StepRow({
    required this.step,
    required this.l10n,
    required this.color,
    required this.isMyMessage,
    required this.expanded,
    required this.streaming,
    required this.bodyBuilder,
    this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final failed = step.status == ProgressStepStatus.failed;
    final title = step.omitted > 0
        ? l10n.progress_steps_earlier(step.omitted)
        : step.title;
    final duration = step.duration == null
        ? ''
        : ProgressStepsView.formatDuration(step.duration!);
    final textStyle = TextStyle(fontSize: 12, color: color);

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(ProgressStepsView.iconFor(step), size: 14, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: title,
                    style: textStyle.copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (step.summary != null)
                    TextSpan(text: '  ${step.summary}', style: textStyle),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (duration.isNotEmpty) ...[
            const SizedBox(width: 6),
            Text(duration, style: textStyle.copyWith(fontSize: 11)),
          ],
          const SizedBox(width: 6),
          if (step.isRunning)
            _Spinner(color: color)
          else if (failed)
            const Icon(Icons.error_outline, size: 14, color: Colors.redAccent)
          else
            Icon(Icons.check, size: 14, color: color),
          if (onToggle != null) ...[
            const SizedBox(width: 2),
            Icon(
              expanded ? Icons.expand_less : Icons.expand_more,
              size: 16,
              color: color,
            ),
          ],
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        onToggle == null ? row : InkWell(onTap: onToggle, child: row),
        if (!expanded && failed && step.hasError)
          Padding(
            padding: const EdgeInsets.only(left: 20, bottom: 2),
            child: Text(
              step.error!.split('\n').first,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                color: Colors.redAccent,
              ),
            ),
          ),
        if (expanded && step.hasExpandableContent)
          Container(
            margin: const EdgeInsets.only(left: 6, bottom: 4),
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: color.withValues(alpha: 0.4), width: 2),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (step.duration != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.schedule, size: 11, color: color),
                        const SizedBox(width: 4),
                        Text(
                          ProgressStepsView.formatDetailedDuration(
                              step.duration!),
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            color: color,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (step.hasBody)
                  _BoundedThinkingBox(
                    streaming: streaming,
                    child: bodyBuilder(context, step.body!, streaming),
                  ),
                if (step.hasInput)
                  _ToolDetailBlock(
                    label: 'Input',
                    text: step.input!,
                    isError: false,
                    isMyMessage: isMyMessage,
                    maxHeight: 150,
                  ),
                if (step.hasOutput)
                  _ToolDetailBlock(
                    label: 'Output',
                    text: step.output!,
                    isError: false,
                    isMyMessage: isMyMessage,
                    maxHeight: 220,
                  ),
                if (step.hasError)
                  _ToolDetailBlock(
                    label: 'Error',
                    text: step.error!,
                    isError: true,
                    isMyMessage: isMyMessage,
                    maxHeight: 180,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 思考正文限高可滚容器：流式展开时限制最大高度并自动滚到底部，
/// 避免长推理过程把聊天视口撑爆到数屏高。
class _BoundedThinkingBox extends StatefulWidget {
  final bool streaming;
  final Widget child;

  const _BoundedThinkingBox({
    required this.streaming,
    required this.child,
  });

  @override
  State<_BoundedThinkingBox> createState() => _BoundedThinkingBoxState();
}

class _BoundedThinkingBoxState extends State<_BoundedThinkingBox> {
  final ScrollController _controller = ScrollController();
  bool _pinnedToBottom = true;

  @override
  void didUpdateWidget(covariant _BoundedThinkingBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.streaming && _pinnedToBottom) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_controller.hasClients || !_pinnedToBottom) return;
        final max = _controller.position.maxScrollExtent;
        if (max > 0 && _controller.offset < max) {
          _controller.jumpTo(max);
        }
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: widget.streaming ? 200 : 420,
      ),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is UserScrollNotification ||
              notification is ScrollUpdateNotification) {
            final metrics = notification.metrics;
            final distanceFromBottom = metrics.maxScrollExtent - metrics.pixels;
            _pinnedToBottom = distanceFromBottom <= 24.0;
          }
          return false;
        },
        child: SingleChildScrollView(
          controller: _controller,
          child: widget.child,
        ),
      ),
    );
  }
}

class _ToolDetailBlock extends StatelessWidget {
  final String label;
  final String text;
  final bool isError;
  final bool isMyMessage;
  final double maxHeight;

  const _ToolDetailBlock({
    required this.label,
    required this.text,
    required this.isError,
    required this.isMyMessage,
    required this.maxHeight,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bgColor = isError
        ? Colors.redAccent.withValues(alpha: 0.08)
        : (isMyMessage
            ? Colors.white.withValues(alpha: 0.1)
            : colorScheme.surface.withValues(alpha: 0.7));
    final borderColor = isError
        ? Colors.redAccent.withValues(alpha: 0.35)
        : colorScheme.outline.withValues(alpha: 0.25);
    final labelColor = isError
        ? Colors.redAccent
        : (isMyMessage
            ? Colors.white70
            : colorScheme.onSurface.withValues(alpha: 0.55));
    final bodyColor = isError
        ? (isMyMessage ? Colors.red[100] : Colors.red[700])
        : (isMyMessage ? Colors.white : colorScheme.onSurface);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 4, bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: labelColor,
            ),
          ),
          const SizedBox(height: 2),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: SingleChildScrollView(
              child: Text(
                text,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11.5,
                  height: 1.35,
                  color: bodyColor,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Spinner extends StatelessWidget {
  final Color color;
  const _Spinner({required this.color});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 10,
        height: 10,
        child: CircularProgressIndicator(
          strokeWidth: 1.5,
          valueColor: AlwaysStoppedAnimation<Color>(color),
        ),
      );
}

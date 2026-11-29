/// `view` / `row` / `column` / `card` / `scroll` 组件。
library;

import 'package:flutter/material.dart';

import 'miniapp_node.dart';
import 'miniapp_scope.dart';
import 'miniapp_theme.dart';

class MiniAppViewWidget extends StatelessWidget {
  const MiniAppViewWidget({super.key, required this.node, required this.scope});

  final Map<String, dynamic> node;
  final MiniAppNodeScope scope;

  @override
  Widget build(BuildContext context) {
    final children = (node['children'] as List?) ?? const [];
    if (children.isEmpty) return const SizedBox.shrink();
    final gap = miniAppDouble(scope.resolve(node['gap'])) ?? 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: miniAppCrossAxisAlignment(node['align']),
      mainAxisAlignment: miniAppMainAxisAlignment(node['justify']),
      children: miniAppChildren(
        scope: scope,
        children: children,
        gap: gap,
        horizontal: false,
        applyFlex: false,
      ),
    );
  }
}

class MiniAppRowWidget extends StatelessWidget {
  const MiniAppRowWidget({super.key, required this.node, required this.scope});

  final Map<String, dynamic> node;
  final MiniAppNodeScope scope;

  @override
  Widget build(BuildContext context) {
    final children = (node['children'] as List?) ?? const [];
    final gap = miniAppDouble(scope.resolve(node['gap'])) ?? 0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final applyFlex = constraints.hasBoundedWidth && _hasFlex(children);
        return Row(
          mainAxisSize: applyFlex ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: miniAppCrossAxisAlignment(node['align']),
          mainAxisAlignment: miniAppMainAxisAlignment(node['justify']),
          children: miniAppChildren(
            scope: scope,
            children: children,
            gap: gap,
            horizontal: true,
            applyFlex: applyFlex,
          ),
        );
      },
    );
  }
}

class MiniAppColumnWidget extends StatelessWidget {
  const MiniAppColumnWidget({
    super.key,
    required this.node,
    required this.scope,
  });

  final Map<String, dynamic> node;
  final MiniAppNodeScope scope;

  @override
  Widget build(BuildContext context) {
    final children = (node['children'] as List?) ?? const [];
    final gap = miniAppDouble(scope.resolve(node['gap'])) ?? 0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final applyFlex = constraints.hasBoundedHeight && _hasFlex(children);
        return Column(
          mainAxisSize: applyFlex ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: miniAppCrossAxisAlignment(node['align']),
          mainAxisAlignment: miniAppMainAxisAlignment(node['justify']),
          children: miniAppChildren(
            scope: scope,
            children: children,
            gap: gap,
            horizontal: false,
            applyFlex: applyFlex,
          ),
        );
      },
    );
  }
}

bool _hasFlex(List<Object?> children) {
  return children.any(
    (child) => child is Map && (miniAppDouble(child['flex']) ?? 0) > 0,
  );
}

class MiniAppScrollWidget extends StatelessWidget {
  const MiniAppScrollWidget({
    super.key,
    required this.node,
    required this.scope,
  });

  final Map<String, dynamic> node;
  final MiniAppNodeScope scope;

  @override
  Widget build(BuildContext context) {
    final children = (node['children'] as List?) ?? const [];
    final horizontal = node['direction'] == 'horizontal';
    final gap = miniAppDouble(scope.resolve(node['gap'])) ?? 0;
    final items = miniAppChildren(
      scope: scope,
      children: children,
      gap: gap,
      horizontal: horizontal,
      applyFlex: false,
    );
    final content = horizontal
        ? Row(mainAxisSize: MainAxisSize.min, children: items)
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: items,
          );
    return SingleChildScrollView(
      scrollDirection: horizontal ? Axis.horizontal : Axis.vertical,
      child: content,
    );
  }
}

class MiniAppCardWidget extends StatelessWidget {
  const MiniAppCardWidget({super.key, required this.node, required this.scope});

  final Map<String, dynamic> node;
  final MiniAppNodeScope scope;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = scope.resolveString(node['title']);
    final subtitle = scope.resolveString(node['subtitle']);
    final children = (node['children'] as List?) ?? const [];
    final gap = miniAppDouble(scope.resolve(node['gap'])) ?? 8;
    final parts = <Widget>[
      if (title != null && title.isNotEmpty)
        Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
      if (subtitle != null && subtitle.isNotEmpty)
        Text(
          subtitle,
          style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
        ),
      ...miniAppChildren(
        scope: scope,
        children: children,
        gap: gap,
        horizontal: false,
        applyFlex: false,
      ),
    ];
    Widget body = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < parts.length; i++) ...[
            if (i > 0) SizedBox(height: gap),
            parts[i],
          ],
        ],
      ),
    );
    // onTap 由 MiniAppNodeView 的通用包装统一处理，避免和卡片自身各派发一次。
    return body;
  }
}

/// 12 个 Phase 0 组件的递归分发器 + 节点通用属性包装。
///
/// 组件只做「展示 + 事件」，业务逻辑在主机动作里（Spec §4.4）。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/miniapp/miniapp_session.dart';
import '../../services/miniapp/miniapp_component_validation.dart';
import 'miniapp_button.dart';
import 'miniapp_containers.dart';
import 'miniapp_image.dart';
import 'miniapp_input.dart';
import 'miniapp_list.dart';
import 'miniapp_scope.dart';
import 'miniapp_status.dart';
import 'miniapp_text.dart';
import 'miniapp_theme.dart';

/// 页面树里的单个节点。列表项模板也走这里，带 `item` 上下文。
class MiniAppNodeView extends StatelessWidget {
  const MiniAppNodeView({
    super.key,
    required this.session,
    required this.node,
    this.item,
  });

  final MiniAppSession session;
  final Object? node;
  final Map<String, Object?>? item;

  @override
  Widget build(BuildContext context) {
    try {
      if (node is! Map) {
        throw MiniAppIssue(
          code: 'E_PAGE_NODE_INVALID',
          message: 'node must be an object',
          path: session.pagePath,
          line: 1,
        );
      }
      final map = Map<String, Object?>.from(node as Map);
      final componentIssue = validateMiniAppComponent(map);
      if (componentIssue != null) {
        throw MiniAppIssue(
          code: componentIssue.code,
          message: 'invalid ${map['type']}: ${componentIssue.field}',
          path: session.pagePath,
          line: 1,
        );
      }
      final nodeId = map['id'];
      final scope = MiniAppNodeScope(
        session: session,
        item: item,
        nodeId: nodeId is String ? nodeId : null,
      );
      if (map.containsKey('visible') &&
          !scope.resolveBool(map['visible'], fallback: false)) {
        return const SizedBox.shrink();
      }
      final child = _buildByType(context, map, scope);
      return _wrap(context, map, scope, child);
    } catch (e) {
      final issue = session.issueFor(e);
      // 不在 build 里直接 notifyListeners，避免 setState during build。
      scheduleMicrotask(() => session.reportIssue(issue));
      return MiniAppInlineError(issue: issue);
    }
  }

  Widget _buildByType(
    BuildContext context,
    Map<String, Object?> node,
    MiniAppNodeScope scope,
  ) {
    final type = node['type'];
    switch (type) {
      case 'view':
        return MiniAppViewWidget(node: node, scope: scope);
      case 'row':
        return MiniAppRowWidget(node: node, scope: scope);
      case 'column':
        return MiniAppColumnWidget(node: node, scope: scope);
      case 'text':
        return MiniAppTextWidget(node: node, scope: scope);
      case 'image':
        return MiniAppImageWidget(node: node, scope: scope);
      case 'button':
        return MiniAppButtonWidget(node: node, scope: scope);
      case 'input':
        return MiniAppInputWidget(node: node, scope: scope);
      case 'list':
        return MiniAppListWidget(node: node, scope: scope);
      case 'card':
        return MiniAppCardWidget(node: node, scope: scope);
      case 'scroll':
        return MiniAppScrollWidget(node: node, scope: scope);
      case 'empty':
        return MiniAppEmptyWidget(node: node, scope: scope);
      case 'loading':
        return MiniAppLoadingWidget(node: node, scope: scope);
      default:
        throw MiniAppIssue(
          code: 'E_PAGE_NODE_INVALID',
          message: type == null
              ? 'node is missing "type"'
              : 'unknown component type "$type"',
          path: scope.session.pagePath,
          line: 1,
          hint: '可用组件见规范 §4.4（Phase 0）',
        );
    }
  }

  Widget _wrap(
    BuildContext context,
    Map<String, Object?> node,
    MiniAppNodeScope scope,
    Widget child,
  ) {
    final type = node['type'];
    Widget out = child;

    final rawWidth = node['width'];
    final rawHeight = node['height'];
    final width = _dimension(scope, rawWidth);
    final height = _dimension(scope, rawHeight);
    if (width != null || height != null) {
      out = SizedBox(width: width, height: height, child: out);
    }

    final resolvedStyle = scope.resolve(node['style']);
    final style = miniAppDecoration(context, resolvedStyle);
    final padding = node['padding'] == null
        ? null
        : miniAppSpacing(scope.resolve(node['padding']));
    final margin = node['margin'] == null
        ? null
        : miniAppSpacing(scope.resolve(node['margin']));
    if (style != null || padding != null || margin != null) {
      out = Container(
        decoration: style,
        padding: padding,
        margin: margin,
        child: out,
      );
    }

    final opacity = miniAppDouble(
      scope.resolve(resolvedStyle is Map ? resolvedStyle['opacity'] : null),
    );
    if (opacity != null) {
      out = Opacity(opacity: opacity.clamp(0.0, 1.0), child: out);
    }

    final isButton = type == 'button';
    final isInput = type == 'input';
    final disabled = node['disabled'] == null
        ? false
        : scope.resolveBool(node['disabled'], fallback: false);
    if (!isButton &&
        !isInput &&
        !disabled &&
        (node['onTap'] != null || node['onLongPress'] != null)) {
      out = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: node['onTap'] == null
            ? null
            : () => scope.dispatch(node['onTap'], eventName: 'onTap'),
        onLongPress: node['onLongPress'] == null
            ? null
            : () =>
                scope.dispatch(node['onLongPress'], eventName: 'onLongPress'),
        child: out,
      );
    }
    // 用稳定 node id 包一层 KeyedSubtree：热更新改了 padding/visible 等
    // 外层包装时，Flutter 仍能按 key 认出同一棵子树，不 dispose 输入控件。
    // 列表项模板不在这里加 key，避免同一 id 的多个条目撞 key。
    final stableKey = scope.item == null && scope.nodeId != null
        ? ValueKey('node:${scope.nodeId}')
        : null;
    return KeyedSubtree(key: stableKey, child: out);
  }

  static double? _dimension(MiniAppNodeScope scope, Object? raw) {
    if (raw == null) return null;
    final resolved = scope.resolve(raw);
    if (resolved == 'auto') return null;
    if (resolved == '100%') return double.infinity;
    if (resolved is num) return resolved.toDouble();
    return null;
  }
}

/// 节点渲染失败的占位，避免一个坏节点炸掉整页。
class MiniAppInlineError extends StatelessWidget {
  const MiniAppInlineError({super.key, required this.issue});

  final MiniAppIssue issue;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final location = issue.location;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.error.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            issue.code,
            style: TextStyle(
              color: scheme.error,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
          if (location.isNotEmpty)
            Text(
              location,
              key: const Key('miniapp-inline-error-location'),
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontFamily: 'monospace',
                fontSize: 11,
              ),
            ),
          Text(
            issue.message ?? '',
            style: TextStyle(color: scheme.onSurface, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// 有序子节点 + `gap`，供 row / column / view / scroll 共用。
List<Widget> miniAppChildren({
  required MiniAppNodeScope scope,
  required List<Object?> children,
  required double gap,
  required bool horizontal,
  bool applyFlex = false,
}) {
  final out = <Widget>[];
  for (var i = 0; i < children.length; i++) {
    final raw = children[i];
    final flex = raw is Map ? miniAppDouble(raw['flex'])?.toInt() ?? 0 : 0;
    final childId = raw is Map ? raw['id'] : null;
    final childType = raw is Map ? raw['type'] : 'node';
    Widget child = MiniAppNodeView(
      key: ValueKey('child:$i:${childId is String ? childId : childType}'),
      session: scope.session,
      node: raw,
      item: scope.item,
    );
    if (applyFlex && flex > 0) {
      // Expanded 必须是 Row/Column 的直接子节点，所以只在这里包一层。
      child = Expanded(flex: flex, child: child);
    }
    if (i > 0 && gap > 0) {
      out.add(horizontal ? SizedBox(width: gap) : SizedBox(height: gap));
    }
    out.add(child);
  }
  return out;
}

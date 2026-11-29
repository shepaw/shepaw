/// `list` 组件：虚拟列表 + 稳定 key + empty / refresh / endReached。
library;

import 'package:flutter/material.dart';

import '../../services/miniapp/miniapp_session.dart';
import 'miniapp_node.dart';
import 'miniapp_scope.dart';

class MiniAppListWidget extends StatefulWidget {
  const MiniAppListWidget({super.key, required this.node, required this.scope});

  final Map<String, Object?> node;
  final MiniAppNodeScope scope;

  @override
  State<MiniAppListWidget> createState() => _MiniAppListWidgetState();
}

class _MiniAppListWidgetState extends State<MiniAppListWidget> {
  bool _endReachedFired = false;

  MiniAppIssue _invalid(String message) => MiniAppIssue(
        code: 'E_PAGE_NODE_INVALID',
        message: message,
        path: widget.scope.session.pagePath,
        line: 1,
      );

  @override
  Widget build(BuildContext context) {
    final items = widget.scope.resolveList(widget.node['items']);
    if (items == null) {
      throw _invalid('list.items must be an array');
    }
    if (items.isEmpty) {
      final empty = widget.node['empty'];
      if (empty == null) return const SizedBox.shrink();
      return MiniAppNodeView(session: widget.scope.session, node: empty);
    }
    final template = widget.node['item'];
    if (template is! Map) {
      throw _invalid('list.item is required');
    }
    final templateMap = Map<String, Object?>.from(template);
    final onRefresh = widget.node['onRefresh'];
    final onEndReached = widget.node['onEndReached'];

    final list = LayoutBuilder(
      builder: (context, constraints) => ListView.builder(
        shrinkWrap: !constraints.hasBoundedHeight,
        primary: false,
        padding: EdgeInsets.zero,
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final rawItem = items[index];
          final item = rawItem is Map
              ? Map<String, Object?>.from(rawItem)
              : <String, Object?>{'value': rawItem};
          String? key;
          final rawKey = templateMap['key'];
          if (rawKey != null) {
            key = widget.scope.resolveKey(rawKey, withItem: item);
          }
          return MiniAppNodeView(
            key: ValueKey(key ?? '${templateMap['id'] ?? 'item'}-$index'),
            session: widget.scope.session,
            node: templateMap,
            item: item,
          );
        },
      ),
    );

    Widget wrapped = onEndReached == null
        ? list
        : NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              final metrics = notification.metrics;
              if (metrics.extentAfter < 200 && !_endReachedFired) {
                _endReachedFired = true;
                widget.scope.dispatch(onEndReached, eventName: 'onEndReached');
              } else if (metrics.extentAfter > 400 && _endReachedFired) {
                _endReachedFired = false;
              }
              return false;
            },
            child: list,
          );

    if (onRefresh != null) {
      wrapped = RefreshIndicator(
        onRefresh: () async {
          widget.scope.dispatch(onRefresh, eventName: 'onRefresh');
          // 等主机回包把 items 换掉前，先让指示器转一小会儿。
          await Future<void>.delayed(const Duration(milliseconds: 300));
        },
        child: wrapped,
      );
    }
    return wrapped;
  }
}

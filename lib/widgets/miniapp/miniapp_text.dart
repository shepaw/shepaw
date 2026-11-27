/// `text` 组件。
library;

import 'package:flutter/material.dart';

import 'miniapp_scope.dart';
import 'miniapp_theme.dart';

class MiniAppTextWidget extends StatelessWidget {
  const MiniAppTextWidget({super.key, required this.node, required this.scope});

  final Map<String, dynamic> node;
  final MiniAppNodeScope scope;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = scope.resolveString(node['text']) ?? '';
    final size = miniAppDouble(scope.resolve(node['size'])) ?? 15;
    final weight = miniAppFontWeight(node['weight']);
    final color =
        miniAppColor(context, scope.resolve(node['color'])) ?? scheme.onSurface;
    final align = miniAppTextAlign(node['align']);
    final maxLines = node['maxLines'] is int ? node['maxLines'] as int : null;
    return Text(
      text,
      style: TextStyle(fontSize: size, fontWeight: weight, color: color),
      textAlign: align,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}

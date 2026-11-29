/// `button` 组件：primary / secondary / text / danger。
library;

import 'package:flutter/material.dart';

import 'miniapp_scope.dart';
import 'miniapp_theme.dart';

class MiniAppButtonWidget extends StatelessWidget {
  const MiniAppButtonWidget({
    super.key,
    required this.node,
    required this.scope,
  });

  final Map<String, dynamic> node;
  final MiniAppNodeScope scope;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = scope.resolveString(node['text']);
    final iconName = node['icon'] is String ? node['icon'] as String : null;
    final disabled = node['disabled'] == null
        ? false
        : scope.resolveBool(node['disabled'], fallback: false);
    final variant = node['variant'];
    final VoidCallback? onPressed = disabled
        ? null
        : () => scope.dispatch(node['onTap'], eventName: 'onTap');

    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (iconName != null && iconName.isNotEmpty)
          Icon(miniAppIcon(iconName), size: 18),
        if (iconName != null &&
            iconName.isNotEmpty &&
            text != null &&
            text.isNotEmpty)
          const SizedBox(width: 6),
        if (text != null && text.isNotEmpty) Text(text),
      ],
    );

    switch (variant) {
      case 'secondary':
        return OutlinedButton(onPressed: onPressed, child: content);
      case 'text':
        return TextButton(onPressed: onPressed, child: content);
      case 'danger':
        return FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          child: content,
        );
      case 'primary':
      default:
        return FilledButton(onPressed: onPressed, child: content);
    }
  }
}

/// 页面样式解析：颜色 token、间距、圆角、边框、阴影（Spec §4.6）。
library;

import 'package:flutter/material.dart';

/// `$brand` / `$bg` / `$text` / `$muted` / `$danger` / `$success`。
Color? miniAppColor(BuildContext context, Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  final scheme = Theme.of(context).colorScheme;
  switch (raw) {
    case r'$brand':
      return scheme.primary;
    case r'$bg':
      return scheme.surface;
    case r'$text':
      return scheme.onSurface;
    case r'$muted':
      return scheme.onSurfaceVariant;
    case r'$danger':
      return scheme.error;
    case r'$success':
      return const Color(0xFF16A34A);
  }
  return _parseHexColor(raw);
}

Color? _parseHexColor(String raw) {
  final text = raw.startsWith('#') ? raw.substring(1) : raw;
  final value = int.tryParse(text, radix: 16);
  if (value == null) return null;
  if (text.length == 3) {
    final r = text[0];
    final g = text[1];
    final b = text[2];
    return Color(int.tryParse('FF$r$r$g$g$b$b', radix: 16) ?? 0);
  }
  if (text.length == 6) {
    return Color(0xFF000000 | value);
  }
  if (text.length == 8) {
    // CSS / Web convention is #RRGGBBAA; Flutter stores AARRGGBB.
    final rgb = value >> 8;
    final alpha = value & 0xFF;
    return Color((alpha << 24) | rgb);
  }
  return null;
}

double? miniAppDouble(Object? raw) {
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw);
  return null;
}

EdgeInsets miniAppSpacing(Object? raw) {
  if (raw is num) return EdgeInsets.all(raw.toDouble());
  if (raw is List && raw.isNotEmpty) {
    final values = [for (final v in raw) miniAppDouble(v) ?? 0];
    return switch (values.length) {
      1 => EdgeInsets.all(values[0]),
      2 => EdgeInsets.symmetric(vertical: values[0], horizontal: values[1]),
      3 => EdgeInsets.fromLTRB(values[1], values[0], values[1], values[2]),
      _ => EdgeInsets.fromLTRB(values[3], values[0], values[1], values[2]),
    };
  }
  return EdgeInsets.zero;
}

BoxDecoration? miniAppDecoration(BuildContext context, Object? raw) {
  if (raw is! Map) return null;
  Color? color = miniAppColor(context, raw['background']);
  final radius = miniAppDouble(raw['radius']);
  BoxBorder? border;
  final rawBorder = raw['border'];
  if (rawBorder is Map) {
    border = Border.all(
      width: miniAppDouble(rawBorder['width']) ?? 1,
      color: miniAppColor(context, rawBorder['color']) ??
          Theme.of(context).dividerColor,
    );
  }
  final shadows = <BoxShadow>[];
  final rawShadow = raw['shadow'];
  if (rawShadow is Map) {
    shadows.add(
      BoxShadow(
        color: miniAppColor(context, rawShadow['color']) ?? Colors.black26,
        blurRadius: miniAppDouble(rawShadow['blur']) ?? 0,
        offset: Offset(
          miniAppDouble(rawShadow['x']) ?? 0,
          miniAppDouble(rawShadow['y']) ?? 0,
        ),
      ),
    );
  }
  if (color == null && border == null && radius == null && shadows.isEmpty) {
    return null;
  }
  return BoxDecoration(
    color: color,
    border: border,
    borderRadius: radius == null ? null : BorderRadius.circular(radius),
    boxShadow: shadows.isEmpty ? null : shadows,
  );
}

TextAlign? miniAppTextAlign(Object? raw) {
  return switch (raw) {
    'start' => TextAlign.start,
    'center' => TextAlign.center,
    'end' => TextAlign.end,
    _ => null,
  };
}

CrossAxisAlignment miniAppCrossAxisAlignment(Object? raw) {
  return switch (raw) {
    'start' => CrossAxisAlignment.start,
    'center' => CrossAxisAlignment.center,
    'end' => CrossAxisAlignment.end,
    'stretch' => CrossAxisAlignment.stretch,
    _ => CrossAxisAlignment.start,
  };
}

MainAxisAlignment miniAppMainAxisAlignment(Object? raw) {
  return switch (raw) {
    'start' => MainAxisAlignment.start,
    'center' => MainAxisAlignment.center,
    'end' => MainAxisAlignment.end,
    'between' => MainAxisAlignment.spaceBetween,
    'around' => MainAxisAlignment.spaceAround,
    _ => MainAxisAlignment.start,
  };
}

FontWeight miniAppFontWeight(Object? raw) {
  return switch (raw) {
    400 => FontWeight.w400,
    500 => FontWeight.w500,
    600 => FontWeight.w600,
    700 => FontWeight.w700,
    '400' => FontWeight.w400,
    '500' => FontWeight.w500,
    '600' => FontWeight.w600,
    '700' => FontWeight.w700,
    _ => FontWeight.w400,
  };
}

/// 少量图标名到 Flutter 图标的映射。未知图标名显示 `Icons.circle_outlined`。
IconData miniAppIcon(String? name) {
  return switch (name) {
    'plus' || 'add' => Icons.add,
    'close' => Icons.close,
    'check' => Icons.check,
    'delete' || 'trash' => Icons.delete_outline,
    'search' => Icons.search,
    'refresh' => Icons.refresh,
    'arrow_back' || 'back' => Icons.arrow_back,
    'copy' => Icons.copy,
    'inbox' => Icons.inbox_outlined,
    'error' => Icons.error_outline,
    _ => Icons.circle_outlined,
  };
}

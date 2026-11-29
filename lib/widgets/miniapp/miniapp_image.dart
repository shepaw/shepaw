/// `image` 组件：包内 / 网络 / pouch 资源。pouch:// 先显示占位。
library;

import 'package:flutter/material.dart';

import 'miniapp_scope.dart';
import 'miniapp_theme.dart';

class MiniAppImageWidget extends StatelessWidget {
  const MiniAppImageWidget({
    super.key,
    required this.node,
    required this.scope,
  });

  final Map<String, dynamic> node;
  final MiniAppNodeScope scope;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final src = scope.resolveString(node['src']);
    final fit = switch (node['mode']) {
      'contain' => BoxFit.contain,
      'fill' => BoxFit.fill,
      _ => BoxFit.cover,
    };
    final radius = miniAppDouble(scope.resolve(node['radius'])) ?? 0;
    Widget placeholder = Container(
      color: scheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(Icons.image_outlined, color: scheme.onSurfaceVariant),
    );
    Widget image;
    if (src == null || src.isEmpty) {
      image = placeholder;
    } else if (src.startsWith('http://') || src.startsWith('https://')) {
      final uri = Uri.tryParse(src);
      if (!scope.session.networkImagesAllowed ||
          !_networkImageAllowed(uri, scope.session.allowedImageHosts)) {
        image = placeholder;
      } else {
        image = Image.network(
          src,
          fit: fit,
          errorBuilder: (_, __, ___) => placeholder,
        );
      }
    } else if (src.startsWith('pouch://') || src.startsWith('asset://')) {
      // pouch 内容寻址与 asset:// 解析由 P0-6/P0-7 接；先给稳定占位。
      image = placeholder;
    } else {
      image = Image.asset(
        src,
        fit: fit,
        errorBuilder: (_, __, ___) => placeholder,
      );
    }
    if (radius > 0) {
      image = ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: image,
      );
    }
    return image;
  }
}

bool _networkImageAllowed(Uri? uri, List<String> allowedHosts) {
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return false;
  }
  final host = uri.host.toLowerCase();
  if (host == 'localhost' ||
      host.endsWith('.localhost') ||
      host.endsWith('.local') ||
      host.contains(':') ||
      !host.contains('.') ||
      RegExp(r'^\d+$').hasMatch(host) ||
      host.startsWith('0x') ||
      RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(host)) {
    return false;
  }
  for (final raw in allowedHosts) {
    final rule = raw.trim().toLowerCase();
    if (rule.isEmpty) continue;
    if (rule.startsWith('*.')) {
      final suffix = rule.substring(1);
      if (host.endsWith(suffix) &&
          host.length > suffix.length &&
          !host.substring(0, host.length - suffix.length).contains('.')) {
        return true;
      }
    } else if (host == rule) {
      return true;
    }
  }
  return false;
}

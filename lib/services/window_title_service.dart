import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// Syncs the native OS window title with the in-app locale on desktop.
class WindowTitleService {
  WindowTitleService._();

  static const _channel = MethodChannel('shepaw/window');

  static bool get isSupported =>
      Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  static Future<void> setTitle(String title) async {
    if (!isSupported || title.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('setTitle', title);
    } catch (_) {
      // Native handler may be unavailable during tests or on unsupported builds.
    }
  }

  static bool? _titlebarHidden;

  /// macOS 收起标题栏，红绿灯留在内容上。登录页和主窗口都走这里。
  static Future<void> setTitlebarHidden(bool hidden) async {
    if (!Platform.isMacOS || _titlebarHidden == hidden) return;
    _titlebarHidden = hidden;
    try {
      await _channel.invokeMethod<void>('setTitlebarHidden', hidden);
    } catch (_) {
      _titlebarHidden = null;
    }
  }
}

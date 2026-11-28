import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../l10n/app_localizations.dart';
import '../services/window_title_service.dart';

/// Keeps the native desktop window title aligned with [AppLocalizations.appTitle].
class WindowTitleSync extends StatefulWidget {
  final Widget child;

  const WindowTitleSync({super.key, required this.child});

  @override
  State<WindowTitleSync> createState() => _WindowTitleSyncState();
}

class _WindowTitleSyncState extends State<WindowTitleSync> {
  Locale? _lastLocale;

  @override
  void initState() {
    super.initState();
    WindowTitleService.setTitlebarHidden(true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleSync();
  }

  void _scheduleSync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final locale = Localizations.localeOf(context);
      if (_lastLocale == locale) return;
      _lastLocale = locale;
      final title = AppLocalizations.of(context).appTitle;
      WindowTitleService.setTitle(title);
    });
  }

  @override
  Widget build(BuildContext context) {
    return MacHiddenTitlebar(child: widget.child);
  }
}

/// 子窗口也走同一套标题栏。内容不再被整段往下推。
class MacHiddenTitlebar extends StatelessWidget {
  const MacHiddenTitlebar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// 侧栏顶部留给红绿灯的那一段，同时用来拖窗口。
/// 红绿灯底边约 20，再留 18（与头像下方相邻图标的间距一致），
/// 减去头像自身 8 的上内边距，所以占位取 30。
class MacSidebarDragSpacer extends StatelessWidget {
  const MacSidebarDragSpacer();

  @override
  Widget build(BuildContext context) {
    if (!Platform.isMacOS) return const SizedBox(height: 12);
    return const SizedBox(
      height: 30,
      width: double.infinity,
      child: WindowDragStrip(),
    );
  }
}

/// 按住拖动窗口。本身不占额外空白。
class WindowDragStrip extends StatelessWidget {
  const WindowDragStrip({this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) async {
        try {
          await windowManager.startDragging();
        } catch (_) {}
      },
      child: child ?? const SizedBox.expand(),
    );
  }
}

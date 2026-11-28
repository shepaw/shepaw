import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../l10n/app_localizations.dart';
import '../services/route_gate.dart';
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
    RouteGateObserver.onGate.addListener(_syncChrome);
    WindowTitleService.setTitlebarHidden(RouteGateObserver.onGate.value);
  }

  @override
  void dispose() {
    RouteGateObserver.onGate.removeListener(_syncChrome);
    super.dispose();
  }

  void _syncChrome() {
    WindowTitleService.setTitlebarHidden(RouteGateObserver.onGate.value);
    if (mounted) setState(() {});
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
    final drag = Platform.isMacOS && RouteGateObserver.onGate.value;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (drag)
          const Positioned(
            top: 0,
            left: 0,
            right: 160,
            height: 36,
            child: _LoginDragStrip(),
          ),
      ],
    );
  }
}

/// 标题栏收起后，顶部空白还能拖窗口。右边留给语言按钮。
class _LoginDragStrip extends StatelessWidget {
  const _LoginDragStrip();

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) async {
        try {
          await windowManager.startDragging();
        } catch (_) {}
      },
      child: const SizedBox.expand(),
    );
  }
}

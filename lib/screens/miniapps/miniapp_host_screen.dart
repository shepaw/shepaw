/// 预览 / 安装后打开应用的宿主壳：生命周期、错误边界、错误浮层。
///
/// 页面树只在这里全屏渲染；聊天消息里只有应用卡片（D24 第 1 条）。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../service_locator.dart';
import '../../services/miniapp/miniapp_launch.dart';
import '../../services/miniapp/miniapp_runtime.dart';
import '../../services/miniapp/miniapp_session.dart';
import '../../services/miniapp/miniapp_session_factory.dart';
import '../../widgets/miniapp/miniapp_renderer.dart';

class MiniAppHostScreen extends StatefulWidget {
  const MiniAppHostScreen({
    super.key,
    required this.launch,
    this.session,
  });

  final MiniAppLaunch launch;

  /// 测试注入；为空时用 DI 工厂创建。
  final MiniAppSession? session;

  @override
  State<MiniAppHostScreen> createState() => _MiniAppHostScreenState();
}

class _MiniAppHostScreenState extends State<MiniAppHostScreen> {
  late final MiniAppSession _session;
  late final bool _ownsSession;
  String? _lastToast;

  @override
  void initState() {
    super.initState();
    _ownsSession = widget.session == null;
    _session = widget.session ??
        (getIt.isRegistered<MiniAppSessionFactory>()
                ? getIt<MiniAppSessionFactory>()
                : MiniAppSessionFactory())
            .create(
          launch: widget.launch,
          onEffect: _executeEffect,
          onCloseRequested: _requestClose,
        );
    _session.addListener(_onSessionChanged);
  }

  void _onSessionChanged() {
    if (!mounted) return;
    final toast = _session.toast;
    if (toast == null) {
      _lastToast = null;
      return;
    }
    if (toast != _lastToast) {
      _lastToast = toast;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(toast), duration: const Duration(seconds: 2)),
      );
      _session.clearToast();
    }
  }

  void _executeEffect(MiniAppRuntimeEffect effect) {
    if (effect.call == 'clipboard.write') {
      final text = effect.args['text'];
      if (text is String) {
        Clipboard.setData(ClipboardData(text: text));
      }
    }
  }

  void _requestClose() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  void _handleBack() {
    if (_session.canGoBack) {
      _session.back();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChanged);
    if (_ownsSession) _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _session,
      builder: (context, _) {
        final issue = _session.issue;
        final tree = _session.tree;
        return PopScope(
          canPop: !_session.canGoBack,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _session.canGoBack) _session.back();
          },
          child: Scaffold(
            appBar: AppBar(
              leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: _handleBack,
              ),
              title: Text(_session.title),
            ),
            body: SafeArea(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: tree == null
                        ? _buildEmpty(issue)
                        : MiniAppRenderer(session: _session),
                  ),
                  if (issue != null && tree != null)
                    Positioned(
                      left: 8,
                      right: 8,
                      top: 8,
                      child: MiniAppErrorOverlay(
                        issue: issue,
                        onRetry: _session.clearIssue,
                        onDismiss: _session.clearIssue,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmpty(MiniAppIssue? issue) {
    if (issue != null) {
      return Center(
        child: MiniAppErrorOverlay(
          issue: issue,
          onRetry: _session.clearIssue,
          onDismiss: null,
        ),
      );
    }
    return const Center(child: CircularProgressIndicator());
  }
}

/// 错误浮层：固定展示 `path:line`（Spec §11.1）。
class MiniAppErrorOverlay extends StatelessWidget {
  const MiniAppErrorOverlay({
    super.key,
    required this.issue,
    required this.onRetry,
    this.onDismiss,
  });

  final MiniAppIssue issue;
  final VoidCallback onRetry;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final location = issue.location;
    return Material(
      color: scheme.errorContainer,
      borderRadius: BorderRadius.circular(12),
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, color: scheme.onErrorContainer, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    issue.code,
                    style: TextStyle(
                      color: scheme.onErrorContainer,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                  if (location.isNotEmpty)
                    Text(
                      location,
                      key: const Key('miniapp-error-location'),
                      style: TextStyle(
                        color: scheme.onErrorContainer,
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                    ),
                  Text(
                    issue.message ?? '',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: scheme.onErrorContainer,
                      fontSize: 12,
                    ),
                  ),
                  if (issue.hint != null)
                    Text(
                      issue.hint!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: scheme.onErrorContainer,
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
            ),
            TextButton(onPressed: onRetry, child: const Text('重试')),
            if (onDismiss != null)
              IconButton(
                icon: const Icon(Icons.close, size: 18),
                color: scheme.onErrorContainer,
                onPressed: onDismiss,
              ),
          ],
        ),
      ),
    );
  }
}

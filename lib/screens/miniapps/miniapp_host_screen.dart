/// 预览 / 安装后打开应用的宿主壳：生命周期、错误边界、错误浮层。
///
/// 页面树只在这里全屏渲染；聊天消息里只有应用卡片（D24 第 1 条）。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../../peer/models/app_frames.dart';
import '../../service_locator.dart';
import '../../services/miniapp/miniapp_install_models.dart';
import '../../services/miniapp/miniapp_install_service.dart';
import '../../services/miniapp/miniapp_launch.dart';
import '../../services/miniapp/miniapp_runtime.dart';
import '../../services/miniapp/miniapp_session.dart';
import '../../services/miniapp/miniapp_session_factory.dart';
import '../../widgets/miniapp/miniapp_renderer.dart';
import 'miniapp_install_confirm_screen.dart';

class MiniAppHostScreen extends StatefulWidget {
  const MiniAppHostScreen({
    super.key,
    required this.launch,
    this.session,
    this.sessionFactory,
  });

  final MiniAppLaunch launch;

  /// 测试注入；为空时用 DI 工厂创建。
  final MiniAppSession? session;
  final MiniAppSessionFactory? sessionFactory;

  @override
  State<MiniAppHostScreen> createState() => _MiniAppHostScreenState();
}

class _MiniAppHostScreenState extends State<MiniAppHostScreen> {
  MiniAppSession? _session;
  bool _ownsSession = false;
  MiniAppIssue? _loadError;
  String? _lastToast;
  bool _installing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSession());
  }

  Future<void> _loadSession() async {
    if (widget.session != null) {
      _attach(widget.session!, owns: false);
      return;
    }
    try {
      final factory = widget.sessionFactory ??
          (getIt.isRegistered<MiniAppSessionFactory>()
              ? getIt<MiniAppSessionFactory>()
              : MiniAppSessionFactory());
      final session = await factory.create(
        launch: widget.launch,
        onEffect: _executeEffect,
        onCloseRequested: _requestClose,
      );
      if (!mounted) {
        session.dispose();
        return;
      }
      _attach(session, owns: true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadError = _loadIssue(error));
    }
  }

  void _attach(MiniAppSession session, {required bool owns}) {
    final previous = _session;
    if (previous != null) previous.removeListener(_onSessionChanged);
    if (_ownsSession) previous?.dispose();
    setState(() {
      _session = session;
      _ownsSession = owns;
      _loadError = null;
    });
    session.addListener(_onSessionChanged);
    scheduleMicrotask(_onSessionChanged);
  }

  MiniAppIssue _loadIssue(Object error) {
    if (error is AppFrameException) {
      return MiniAppIssue(
        code: error.code,
        message: error.message,
        path: error.path,
        line: error.line,
        hint: error.hint,
      );
    }
    return MiniAppIssue(code: 'E_OFFLINE', message: '$error');
  }

  void _onSessionChanged() {
    if (!mounted) return;
    final session = _session;
    if (session == null) return;
    final toast = session.toast;
    if (toast == null) {
      _lastToast = null;
      return;
    }
    if (toast != _lastToast) {
      _lastToast = toast;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(toast), duration: const Duration(seconds: 2)),
      );
      session.clearToast();
    }
  }

  void _executeEffect(MiniAppRuntimeEffect effect) {
    if (effect.call == 'clipboard.write') {
      final text = effect.args['text'];
      if (text is String) {
        Clipboard.setData(ClipboardData(text: text));
      }
    } else if (effect.call == 'ui.modal') {
      final title = effect.args['title'];
      final content = effect.args['content'];
      final confirmText = effect.args['confirmText'];
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title is String ? title : ''),
            content: content is String ? Text(content) : null,
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(confirmText is String ? confirmText : '确定'),
              ),
            ],
          ),
        );
      });
    }
  }

  void _requestClose() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  /// 预览页的「安装到本机」入口（D24 第 9 条）：先让主机冻结草稿，
  /// 再进确认 / 授权页。已安装应用的页面不显示这个按钮。
  Future<void> _installToHost() async {
    final draftId = widget.launch.draftId;
    if (draftId == null || draftId.isEmpty || !mounted || _installing) return;
    setState(() {
      _installing = true;
    });
    final l10n = AppLocalizations.of(context);
    final service = getIt.isRegistered<MiniAppInstallService>()
        ? getIt<MiniAppInstallService>()
        : MiniAppInstallService();
    try {
      final prepared = await service.prepare(
        appId: widget.launch.appId,
        draftId: draftId,
      );
      if (!mounted) return;
      final result = await Navigator.of(context).push<MiniAppInstallResult>(
        MaterialPageRoute<MiniAppInstallResult>(
          builder: (_) => MiniAppInstallConfirmScreen(
            service: service,
            prepare: prepared,
          ),
        ),
      );
      if (result == null || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${l10n.miniapp_installDone} v${result.installedVersion}',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final code = error is MiniAppInstallException ? error.code : 'E_OFFLINE';
      final message =
          error is MiniAppInstallException ? error.message : '$error';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${l10n.miniapp_installFailed}: $code $message'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _installing = false;
        });
      }
    }
  }

  void _handleBack() {
    final session = _session;
    if (session == null) return;
    if (session.canGoBack) {
      unawaited(session.back());
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  void dispose() {
    _session?.removeListener(_onSessionChanged);
    if (_ownsSession) _session?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    if (session == null) {
      return PopScope(
        canPop: true,
        child: Scaffold(
          appBar: AppBar(title: Text(widget.launch.title ?? 'AI 应用')),
          body: Center(
            child: _loadError == null
                ? const CircularProgressIndicator()
                : MiniAppErrorOverlay(
                    issue: _loadError!,
                    onRetry: () {
                      setState(() => _loadError = null);
                      unawaited(_loadSession());
                    },
                    onDismiss: null,
                  ),
          ),
        ),
      );
    }
    return AnimatedBuilder(
      animation: session,
      builder: (context, _) {
        final issue = session.issue;
        final tree = session.tree;
        return PopScope(
          canPop: !session.canGoBack,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && session.canGoBack) unawaited(session.back());
          },
          child: Scaffold(
            appBar: AppBar(
              leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: _handleBack,
              ),
              title: Text(session.title),
              actions: [
                if (widget.launch.isPreview &&
                    (widget.launch.draftId ?? '').isNotEmpty)
                  TextButton(
                    key: const Key('miniapp-install-to-device'),
                    onPressed: _installing ? null : _installToHost,
                    child: Text(AppLocalizations.of(context).miniapp_installToDevice),
                  ),
              ],
            ),
            body: SafeArea(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: tree == null
                        ? _buildEmpty(issue, session)
                        : MiniAppRenderer(session: session),
                  ),
                  if (issue != null && tree != null)
                    Positioned(
                      left: 8,
                      right: 8,
                      top: 8,
                      child: MiniAppErrorOverlay(
                        issue: issue,
                        onRetry: () => unawaited(session.retry()),
                        onDismiss: session.clearIssue,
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

  Widget _buildEmpty(MiniAppIssue? issue, MiniAppSession session) {
    if (issue != null) {
      return Center(
        child: MiniAppErrorOverlay(
          issue: issue,
          onRetry: () => unawaited(session.retry()),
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

/// 预览 / 安装后打开应用的宿主壳：生命周期、错误边界、错误浮层。
///
/// 页面树只在这里全屏渲染；聊天消息里只有应用卡片（D24 第 1 条）。
/// P1-3：订阅 `app_event: draft_changed` 热替换树（保留页面状态），
/// `diagnostics` 保留上一棵树并显示诊断；开发者模式面板挂在这里。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../../peer/models/app_frames.dart';
import '../../peer/services/peer_connection_manager.dart';
import '../../service_locator.dart';
import '../../services/miniapp/miniapp_dev_tools.dart';
import '../../services/miniapp/miniapp_effect_service.dart';
import '../../services/miniapp/miniapp_hot_reload.dart';
import '../../services/miniapp/miniapp_install_models.dart';
import '../../services/miniapp/miniapp_install_service.dart';
import '../../services/miniapp/miniapp_installed_executor.dart';
import '../../services/miniapp/miniapp_launch.dart';
import '../../services/miniapp/miniapp_runtime.dart';
import '../../services/miniapp/miniapp_session.dart';
import '../../services/miniapp/miniapp_session_factory.dart';
import '../../widgets/miniapp/miniapp_dev_panel.dart';
import '../../widgets/miniapp/miniapp_renderer.dart';
import '../jade_slip_editor_screen.dart';
import 'miniapp_install_confirm_screen.dart';

class MiniAppHostScreen extends StatefulWidget {
  const MiniAppHostScreen({
    super.key,
    required this.launch,
    this.session,
    this.sessionFactory,
    this.devTools,
    this.control,
  });

  final MiniAppLaunch launch;

  /// 测试注入；为空时用 DI 工厂创建。
  final MiniAppSession? session;
  final MiniAppSessionFactory? sessionFactory;

  /// 测试注入；为空时按 launch 连到配对主机。
  final MiniAppDevTools? devTools;

  /// 测试注入 app_event 控制流；为空时用全局 PeerConnectionManager。
  final Stream<PeerControlEvent>? control;

  @override
  State<MiniAppHostScreen> createState() => _MiniAppHostScreenState();
}

class _MiniAppHostScreenState extends State<MiniAppHostScreen> {
  MiniAppSession? _session;
  bool _ownsSession = false;
  MiniAppIssue? _loadError;
  String? _lastToast;
  bool _installing = false;
  late final MiniAppDevTools _devTools;
  StreamSubscription<MiniAppHotReloadEvent>? _hotReloadSub;
  // Phase 5：主机推来的业务事件（slip.changed 等）按 app_id 派发给当前会话。
  StreamSubscription<PeerControlEvent>? _appEventSub;
  // 加载期到达的事件 / 重连 resync 请求：等会话挂上再重放。
  MiniAppHotReloadEvent? _pendingHotReload;
  bool _pendingResync = false;
  // E1-8：本屏绑定 effect 服务拿到的 owner token（dispose 只解绑自己）。
  String? _effectOwner;

  @override
  void initState() {
    super.initState();
    _devTools = widget.devTools ??
        MiniAppDevTools(
          launch: widget.launch,
          control: widget.control,
          tokenProvider: () => _session?.previewSessionToken,
          onResync: () {
            final session = _session;
            if (session == null) {
              _pendingResync = true;
              return;
            }
            unawaited(session.resyncFromHost());
          },
        );
    _devTools.addListener(_onDevToolsChanged);
    _hotReloadSub = _devTools.events.listen(_onHotReload);
    _appEventSub =
        (widget.control ?? PeerConnectionManager.instance.controlEvents)
            .listen(_onHostAppEvent);
    unawaited(_loadSession());
  }

  void _onHostAppEvent(PeerControlEvent event) {
    // controlEvents 是全部已连接 peer 的广播：只收本会话绑定的那台主机。
    // 解析不出期望 peer 时全部丢弃，不能让另一台配对主机借 app_id 触发
    // onEvent / 热更新（与 MiniAppEffectService 的 _isTrustedPeer 同口径）。
    final expected = _expectedPeerId();
    if (expected.isEmpty || event.peerId != expected) return;
    final data = event.data;
    if (data['type'] != AppFrameType.appEvent.wireName) return;
    // 只认自己这个应用：别的 app 的事件不能串进当前会话（主机按 app_id
    // 分设备投递，这里再按 app_id 兜一层，防止伪造帧或串台）。
    final appId = data['app_id'];
    if (appId is! String || appId.isEmpty || appId != widget.launch.appId) {
      return;
    }
    final name = data['event'];
    if (name is! String || name.isEmpty) return;
    final payload = data['payload'];
    // E1-8 / 复审 5：热更新事件也必须先过 app_event 校验（对象 + 顶层
    // 凭据 denylist；现役事件没有键白名单 / 16 KiB 上限），再 early-return
    // 交给 MiniAppDevTools，否则带 token 的 payload 会被静默接受。
    final eventCode = validateAppEvent(name, payload);
    if (eventCode != null) {
      _devTools.recordLocal(
        'app_event',
        detail: '已忽略事件 $name',
        error: eventCode,
      );
      return;
    }
    // 热更新事件由 MiniAppDevTools 独占处理，别在这里重复派发。
    if (name == kAppEventDraftChanged || name == kAppEventDiagnostics) return;
    // 未知事件 / 凭据 payload / 超限 / 非对象一律忽略并记录诊断，
    // 不落聊天消息；现役事件的既有 payload 键不受影响。
    final session = _session;
    if (session == null) return;
    unawaited(session.dispatchHostAppEvent(
      name,
      payload is Map
          ? Map<String, Object?>.from(payload)
          : const <String, Object?>{},
    ));
  }

  String _expectedPeerId() {
    final explicit = widget.launch.peerId?.trim() ?? '';
    if (explicit.isNotEmpty) return explicit;
    final resolved = _session?.resolvedHostPeerId.trim() ?? '';
    if (resolved.isNotEmpty) return resolved;
    return PeerConnectionManager.instance.activeHostPeerId?.trim() ?? '';
  }

  void _onDevToolsChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _onHotReload(MiniAppHotReloadEvent event) async {
    if (!mounted) return;
    final session = _session;
    if (session == null) {
      // openPreview()+render() 还没完成：先存最后一条，_attach 后重放，
      // 不能让开发者模式先报「热更新成功」而页面还停在旧树。
      _pendingHotReload = event;
      return;
    }
    await _applyHotReload(session, event);
  }

  Future<void> _applyHotReload(
    MiniAppSession session,
    MiniAppHotReloadEvent event,
  ) async {
    if (event.isDraftChanged) {
      // 主机标记 requires_render（大草稿 / 事件缺口）：重新拉全量树。
      // resyncFromHost() 内含额外一次 render RTT；post-frame 回调在它返回
      // 之后才注册，所以这段 RTT 落在同一个「到可见」窗口内。
      if (event.payload['requires_render'] == true) {
        final ok = await session.resyncFromHost();
        _devTools.reportApplied(event, success: ok);
        _devTools.recordLocal(
          'hot_reload',
          detail: 'requires_render ${session.lastResyncError ?? ''}',
          error: ok ? null : (session.lastResyncError ?? 'E_OFFLINE'),
        );
        _scheduleVisibleReport(event, success: ok);
        return;
      }
      var ok = false;
      try {
        ok = await session.applyHotReload(event.payload);
      } catch (_) {
        ok = false;
      }
      _devTools.reportApplied(event, success: ok);
      _devTools.recordLocal(
        'hot_reload',
        detail: '解析 ${event.latencyMs ?? '-'} ms · ${event.snapshotId ?? '-'}',
        error: ok ? null : 'E_INPUT_INVALID',
      );
      _scheduleVisibleReport(event, success: ok);
    } else {
      // 校验失败：不替换树，只把诊断塞进已有的错误浮层。diagnostics
      // 不算「可见更新」，不安排 post-frame 回调、不记 paint 延迟。
      session.applyDiagnostics(event.diagnostics);
      _devTools.reportApplied(event, success: true);
    }
  }

  /// 只有 `draft_changed` 成功应用后才安排 paint 终点。
  ///
  /// 起点用主机 payload 构造时的 `sent_at_ms`（不是 WS 真正 send 时刻，
  /// 主机侧仍有残留口径差）；终点在这里的 `addPostFrameCallback` 里取
  /// `DateTime.now()`，即 session.applyHotReload / resyncFromHost 完成并
  /// `notifyListeners()` 触发 rebuild 后的下一帧 paint 完成。窗口含帧解析、
  /// 树应用、额外 `render` RTT 和 paint。addPostFrameCallback 不主动请求帧，
  /// 所以显式 ensureVisualUpdate；页面已关闭时直接丢弃回调。
  void _scheduleVisibleReport(
    MiniAppHotReloadEvent event, {
    bool success = false,
  }) {
    if (!mounted || !success || !event.isDraftChanged) return;
    WidgetsBinding.instance.ensureVisualUpdate();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _devTools.reportApplied(
        event,
        success: true,
        paintedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    });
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
    final pending = _pendingHotReload;
    _pendingHotReload = null;
    if (pending != null) {
      unawaited(_applyHotReload(session, pending));
    }
    if (_pendingResync) {
      _pendingResync = false;
      unawaited(session.resyncFromHost());
    }
    _attachEffectService(session);
  }

  /// E1-8：把当前会话（app_id + **不带令牌**的 session_id + 会话令牌）
  /// 绑到全局 effect 执行器。缺令牌 / 缺 session_id 时宁可不绑，
  /// 也不给别的会话执行 ui.modal / clipboard.read。
  void _attachEffectService(MiniAppSession session) {
    if (!getIt.isRegistered<MiniAppEffectService>()) return;
    final runtimeExecutor = session.runtime.executor;
    var tokenKind = AppSessionTokenKind.preview;
    String token = session.previewSessionToken ?? '';
    if (runtimeExecutor is MiniAppInstalledExecutor) {
      tokenKind = AppSessionTokenKind.install;
      token = runtimeExecutor.installSessionToken;
    }
    final sessionId = session.launch.sessionId ?? '';
    if (token.isEmpty || sessionId.isEmpty) return;
    _effectOwner = getIt<MiniAppEffectService>().attach(
      appId: session.launch.appId,
      sessionId: sessionId,
      sessionToken: token,
      tokenKind: tokenKind,
      modalHandler: _showEffectModal,
      // factory / Bridge 已解析的主机 peerId（未启用 host scope 时也有值）。
      peerId: session.resolvedHostPeerId,
      ownerToken: 'miniapp_host_${identityHashCode(this)}',
    );
  }

  /// `op:"effect"` 的 ui.modal：与旧的「只显示不回值」对话框不同，
  /// 这里必须把用户选择作为 `{confirmed}` 回报主机。
  Future<Object?> _showEffectModal(Map<String, Object?> args) async {
    if (!mounted) return false;
    final title = args['title'];
    final content = args['content'];
    final confirmText = args['confirmText'];
    final cancelText = args['cancelText'];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title is String ? title : ''),
        content: content is String ? Text(content) : null,
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(cancelText is String ? cancelText : '取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmText is String ? confirmText : '确定'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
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
    } else if (effect.call == 'ui.openSlip') {
      _openSlip(effect);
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

  /// 跳回原生玉简工作台：高频编辑与正式签署（接受 / 决定 / 取消）只在
  /// Native Flutter 页面里完成，不由 MiniApp 复刻，也不暴露给能力网关。
  void _openSlip(MiniAppRuntimeEffect effect) {
    if (!mounted) return;
    final raw = effect.args['slipId'];
    final slipId = raw is String ? raw.trim() : '';
    if (slipId.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => JadeSlipEditorScreen(slipId: slipId),
      ),
    );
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
    _hotReloadSub?.cancel();
    _appEventSub?.cancel();
    _devTools.removeListener(_onDevToolsChanged);
    _session?.removeListener(_onSessionChanged);
    final owner = _effectOwner;
    if (owner != null && getIt.isRegistered<MiniAppEffectService>()) {
      getIt<MiniAppEffectService>().detach(owner);
      _effectOwner = null;
    }
    if (_ownsSession) _session?.dispose();
    // 注入的 devTools 也由屏幕统一释放（dispose 内部有幂等保护）。
    _devTools.dispose();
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
                    child: Text(
                        AppLocalizations.of(context).miniapp_installToDevice),
                  ),
                if (_devTools.hotReloadCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Center(
                      child: Text(
                        '解析 ${_devTools.lastHotReloadLatencyMs ?? '-'} ms · '
                        '到可见 ${_devTools.visibleLatencyMs ?? '-'} ms',
                        key: const Key('miniapp-hot-reload-latency'),
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ),
                IconButton(
                  key: const Key('miniapp-dev-mode-toggle'),
                  icon: Icon(_devTools.devMode
                      ? Icons.bug_report
                      : Icons.bug_report_outlined),
                  tooltip: '开发者模式',
                  onPressed: _devTools.toggleDevMode,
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
                  if (_devTools.devMode)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: MiniAppDevPanel(
                        devTools: _devTools,
                        session: session,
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

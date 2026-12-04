/// P0-9 UI 会话层：把 P0-8 的无头运行时包成 ChangeNotifier。
///
/// 运行时仍负责 state / revision / patch 顺序 / 导航栈 / request_id 幂等；
/// 这一层只做三件事：
/// - 把页面事件翻译成 `MiniAppRuntimeEvent`；
/// - 把 effect 里的 toast / clipboard / ui.openSlip 交给宿主执行，并保留最后一次 toast；
/// - 把运行时 diagnostic / 执行器错误转成带 `path:line` 的错误浮层数据。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../peer/services/peer_connection_manager.dart';
import 'miniapp_hot_reload.dart';
import 'miniapp_launch.dart';
import 'miniapp_runtime.dart';

/// 错误浮层的数据。`location` 就是 `pages/home.json:12`。
class MiniAppIssue {
  const MiniAppIssue({
    required this.code,
    this.message,
    this.path,
    this.line,
    this.hint,
  });

  final String code;
  final String? message;
  final String? path;
  final int? line;
  final String? hint;

  String get location {
    final p = path;
    if (p == null || p.isEmpty) return '';
    final l = line;
    return l == null ? p : '$p:$l';
  }

  @override
  String toString() {
    final at = location.isEmpty ? '' : ' ($location)';
    return '$code: ${message ?? ''}$at';
  }
}

/// 执行器可以附带更精确的错误位置（动作文件 / 页面行号）。
abstract class MiniAppIssueSource {
  MiniAppIssue? takeIssue();
}

class MiniAppSession extends ChangeNotifier {
  MiniAppSession({
    required this.runtime,
    required this.launch,
    this.onEffect,
    this.onCloseRequested,
    this.evalDebounce = const Duration(milliseconds: 100),
    this.grantedNetworkPermissions = const <String>[],
  }) {
    _ready = _initialize();
  }

  final MiniAppRuntime runtime;
  final MiniAppLaunch launch;

  /// 已装会话里用户**实际授予**的 `net.request:*` scope（来自 opened.detail.grants）。
  /// render / draft_changed 里的 `permissions` 只是 manifest 声明，重连 resync
  /// 不能拿它当授权结果，否则用户关掉的域名会在重连后悄悄恢复（D14 第 6 条）。
  final List<String> grantedNetworkPermissions;

  /// toast / clipboard / ui.openSlip 等需要界面执行的 effect；导航由运行时自己处理。
  /// 可后期绑定：从「我的应用」注入的镜像会话不经过 factory，由宿主列表页
  /// 在拿到会话后补上，否则这些 effect 会静默丢失。
  void Function(MiniAppRuntimeEffect effect)? onEffect;

  /// 根页面 `ui.back` / 运行时关闭时请求宿主退出预览。同上可后期绑定。
  void Function()? onCloseRequested;

  /// 本地 state 变化后等待 host 槽位重算的防抖窗口（§10.4）。
  final Duration evalDebounce;

  final List<MiniAppIssue> _issues = <MiniAppIssue>[];
  // 校验失败推来的诊断：在作者修好之前不能被普通事件的 _consume 清掉。
  List<MiniAppIssue>? _pinnedIssues;
  // 输入控件按 node id 存的字面文本：热更新若重建 widget 也能还原。
  final Map<String, String> _inputValues = <String, String>{};
  String? _toast;
  String? _lastResyncError;
  int _seq = 0;
  int _evalGeneration = 0;
  Timer? _evalTimer;
  String? _evalPage;
  List<String> _evalPaths = const <String>[];
  bool _disposed = false;
  late final Future<void> _ready;
  Future<void> _eventTail = Future<void>.value();
  Future<void> Function()? _lastRetry;

  List<MiniAppIssue> get issues => List.unmodifiable(_issues);
  MiniAppIssue? get issue => _issues.isEmpty ? null : _issues.first;
  String? get toast => _toast;
  String? get lastResyncError => _lastResyncError;
  Future<void> get ready => _ready;

  MiniAppRuntimeSnapshot get snapshot => runtime.snapshot;
  Object? get tree => runtime.rawTree;
  Map<String, Object?> get state => snapshot.state;
  List<String> get allowedImageHosts => runtime.allowedImageHosts;
  bool get networkImagesAllowed => runtime.networkImagesAllowed;
  bool get canGoBack => snapshot.stack.length > 1;
  String get title {
    final t = launch.title;
    return t == null || t.isEmpty ? 'AI 应用' : t;
  }

  String get pagePath => 'pages/${snapshot.page ?? launch.page}.json';

  /// 预览会话令牌。生产 Bridge 在 `openPreview()` 里向主机换取令牌；
  /// 开发者模式的存储查看从这里转读，而不依赖卡片 metadata。
  /// 输入控件按 node id 存的字面文本（热更新重建 widget 时还原）。
  String? inputValue(String nodeId) => _inputValues[nodeId];

  void setInputValue(String nodeId, String text) {
    _inputValues[nodeId] = text;
  }

  void clearInputValue(String nodeId) {
    _inputValues.remove(nodeId);
  }

  String? get previewSessionToken {
    final executor = runtime.executor;
    if (executor is MiniAppSessionTokenSource) {
      final token = (executor as MiniAppSessionTokenSource).previewSessionToken;
      if (token.isNotEmpty) return token;
    }
    return launch.previewSessionToken;
  }

  /// E1-8：本会话实际绑定的主机 peerId，顺序与 factory 的解析一致：
  /// `launch.peerId` → 执行器已解析的 `hostPeerId`（预览 Bridge 的
  /// explicit/active/single-connected 回退，或安装服务的实际发帧主机）
  /// → `activeHostPeerId`。为空时 effect 服务继续丢弃所有来源帧。
  String get resolvedHostPeerId {
    final explicit = launch.peerId?.trim() ?? '';
    if (explicit.isNotEmpty) return explicit;
    final executor = runtime.executor;
    if (executor is MiniAppHostPeerSource) {
      final resolved = (executor as MiniAppHostPeerSource).hostPeerId.trim();
      if (resolved.isNotEmpty) return resolved;
    }
    return PeerConnectionManager.instance.activeHostPeerId?.trim() ?? '';
  }

  /// 解析节点里的 `$slot` / 路径 / local 表达式；列表项带 `item`，
  /// 事件 handler 在触发时再带 `event`。
  Object? resolveNode(
    Object? value, {
    Map<String, Object?>? item,
    Map<String, Object?>? event,
    Map<String, Object?>? input,
  }) {
    return runtime.resolveNode(value, item: item, event: event, input: input);
  }

  Future<void> setData(Map<String, Object?> patch) {
    return _apply(MiniAppSetDataEvent(patch: patch));
  }

  Future<void> navigate(String page, {Map<String, Object?> params = const {}}) {
    _cancelEval();
    return _apply(MiniAppNavigateEvent(page: page, params: params));
  }

  Future<void> back() {
    _cancelEval();
    return _apply(const MiniAppBackEvent());
  }

  Future<void> invoke(String action, Map<String, Object?> input) {
    return _apply(
      MiniAppInvokeEvent(
        action: action,
        requestId: _nextRequestId(),
        input: input,
      ),
    );
  }

  /// 测试 / 幂等重放用：带显式 request_id。
  Future<void> invokeWithRequestId(
    String requestId,
    String action,
    Map<String, Object?> input,
  ) {
    return _apply(
      MiniAppInvokeEvent(action: action, requestId: requestId, input: input),
    );
  }

  /// 页面节点上的 handler：`setData` / `action` / `navigate` / `back`。
  Future<void> dispatchHandler(
    Object? handler, {
    Map<String, Object?>? item,
    Map<String, Object?>? event,
    String? nodeId,
    String? eventName,
  }) async {
    if (_disposed) return;
    try {
      _lastRetry = () => dispatchHandler(
            handler,
            item: item,
            event: event,
            nodeId: nodeId,
            eventName: eventName,
          );
      if (_isHostHandler(handler)) {
        await _runHostHandler(
          (nodeId ?? '').trim(),
          (eventName ?? '').trim(),
          item: item,
          event: event,
        );
        return;
      }
      final rawMap = handler is Map && handler[r'$slot'] is String
          ? runtime.resolveNode(handler, item: item, event: event)
          : handler;
      if (rawMap is! Map) return;
      final map = Map<String, Object?>.from(rawMap);
      final setData = map['setData'];
      if (setData is Map) {
        final resolvedPatch =
            runtime.resolveNode(setData, item: item, event: event);
        if (resolvedPatch is Map) {
          await this.setData(Map<String, Object?>.from(resolvedPatch));
          if (_disposed) return;
        }
      }
      final action = map['action'];
      if (action is String && action.isNotEmpty) {
        final rawInput = map['input'];
        await invoke(
          action,
          rawInput is Map
              ? Map<String, Object?>.from(
                  runtime.resolveNode(rawInput, item: item, event: event)
                      as Map,
                )
              : const {},
        );
        if (_disposed) return;
      }
      final navigate = map['navigate'];
      if (navigate is String && navigate.isNotEmpty) {
        final target = runtime.resolveNode(navigate, item: item, event: event);
        if (target is! String || target.isEmpty) return;
        final rawParams = map['params'];
        await this.navigate(
          target,
          params: rawParams is Map
              ? Map<String, Object?>.from(
                  runtime.resolveNode(rawParams, item: item, event: event)
                      as Map,
                )
              : const {},
        );
        if (_disposed) return;
      } else if (navigate is Map && navigate['page'] is String) {
        final target =
            runtime.resolveNode(navigate['page'], item: item, event: event);
        if (target is! String || target.isEmpty) return;
        final rawParams = navigate['params'];
        await this.navigate(
          target,
          params: rawParams is Map
              ? Map<String, Object?>.from(
                  runtime.resolveNode(rawParams, item: item, event: event)
                      as Map,
                )
              : const {},
        );
        if (_disposed) return;
      }
      if (map['back'] == true) {
        await back();
        if (_disposed) return;
      }
      if (map['toast'] is String) {
        final text = runtime.resolveNode(
          map['toast'],
          item: item,
          event: event,
        );
        _toast = text is String ? text : null;
        onEffect?.call(
          MiniAppRuntimeEffect(
            call: 'ui.toast',
            args: <String, Object?>{'text': _toast},
          ),
        );
        notifyListeners();
      }
      if (map['modal'] is Map) {
        final modal = runtime.resolveNode(
          map['modal'],
          item: item,
          event: event,
        );
        if (modal is! Map) return;
        onEffect?.call(
          MiniAppRuntimeEffect(
            call: 'ui.modal',
            args: Map<String, Object?>.from(modal),
          ),
        );
      }
      if (map['refresh'] == true) {
        await _refreshHostBindings();
        if (_disposed) return;
      }
      final call = map['call'];
      if (call is String && call.isNotEmpty) {
        await _runHostHandler(
          (nodeId ?? '').trim(),
          (eventName ?? '').trim(),
          item: item,
          event: event,
        );
      }
      if (_issues.isEmpty) _lastRetry = null;
    } catch (e) {
      reportIssue(issueFor(e));
    }
  }

  bool _isHostHandler(Object? handler) {
    if (handler is List) return true;
    return handler is Map && handler['call'] is String;
  }

  Future<void> _runHostHandler(
    String nodeId,
    String eventName, {
    Map<String, Object?>? item,
    Map<String, Object?>? event,
    String? replayRequestId,
  }) {
    final requestId = replayRequestId ?? _nextRequestId();
    final next = _eventTail.then((_) async {
      await _ready;
      if (_disposed || snapshot.closed) return;
      runtime.gcRequests(DateTime.now().millisecondsSinceEpoch);
      final output = await runtime.applyHandler(
        nodeId,
        eventName,
        requestId,
        item: item,
        event: event,
      );
      if (!_disposed) {
        if (output.diagnostics.isNotEmpty) {
          _lastRetry = () => _runHostHandler(
                nodeId,
                eventName,
                item: item,
                event: event,
                replayRequestId: requestId,
              );
        }
        _consume(output);
      }
    });
    _eventTail = next.catchError((Object _) {});
    return next;
  }

  /// 本地 state 变化后，命中 host 槽位时防抖发一次 eval（§10.4）。
  void _scheduleEval() {
    final snap = snapshot;
    if (snap.stale.isEmpty || _evalPaths.isEmpty) return;
    _evalPage = snap.page;
    _evalTimer?.cancel();
    final generation = ++_evalGeneration;
    _evalTimer = Timer(evalDebounce, () {
      unawaited(_runEval(generation));
    });
  }

  void _cancelEval() {
    _evalTimer?.cancel();
    _evalGeneration += 1;
    _evalPaths = const <String>[];
  }

  Future<void> _runEval(int generation) async {
    if (_disposed || generation != _evalGeneration) return;
    final page = _evalPage;
    if (page == null || snapshot.page != page) return;
    final paths = _evalPaths;
    _evalPaths = const <String>[];
    await _apply(
      MiniAppEvalEvent(requestId: _nextRequestId(), changedPaths: paths),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _evalTimer?.cancel();
    final executor = runtime.executor;
    if (executor is MiniAppHostExecutorLifecycle) {
      unawaited((executor as MiniAppHostExecutorLifecycle).close());
    }
    super.dispose();
  }

  Future<void> _apply(MiniAppRuntimeEvent event) {
    final next = _eventTail.then((_) => _applyNow(event));
    _eventTail = next.catchError((Object _) {});
    return next;
  }

  Future<void> _applyNow(MiniAppRuntimeEvent event) async {
    await _ready;
    if (_disposed) return;
    final before = Map<String, Object?>.of(snapshot.state);
    // 运行时没有时钟；由调用方在事件前锚定，幂等记录才有 TTL。
    runtime.gcRequests(DateTime.now().millisecondsSinceEpoch);
    final output = await runtime.applyEvent(event);
    if (_disposed) return;
    if (output.diagnostics.isNotEmpty) {
      _lastRetry = () => _apply(event);
    }
    _consume(output);
    if (_disposed || output.snapshot.closed || event is MiniAppEvalEvent) {
      return;
    }
    final after = snapshot.state;
    final changed = <String>{
      ...before.keys,
      ...after.keys,
    }.where((key) => !miniAppJsonEquals(before[key], after[key])).toList();
    if (changed.isNotEmpty) {
      _evalPaths = <String>{..._evalPaths, ...changed}.toList(growable: false);
    }
    _scheduleEval();
  }

  Future<void> _initialize() async {
    try {
      final output = await runtime.ready;
      if (!_disposed) _consume(output);
    } catch (e) {
      if (!_disposed) reportIssue(issueFor(e));
    }
  }

  /// 主机主动推来的 `app_event`（如 `slip.changed`）。宿主屏按 app_id 过滤后
  /// 调这里，交给运行时页面声明的 `onEvent` 处理器，让派生看板局部刷新。
  /// 和 UI 事件共用同一条 `_apply` 串行队列，避免与用户在途操作打架。
  Future<void> dispatchHostAppEvent(
    String name,
    Map<String, Object?> payload,
  ) {
    if (name.isEmpty || _disposed) return Future<void>.value();
    return _apply(
      MiniAppAppEvent(name: name, payload: Map<String, Object?>.of(payload)),
    );
  }

  Future<void> _refreshHostBindings() {
    final page = snapshot.page;
    if (page == null) return Future<void>.value();
    _cancelEval();
    return _apply(
      MiniAppEvalEvent(
        requestId: _nextRequestId(),
        changedPaths: const <String>[],
      ),
    );
  }

  void _consume(MiniAppStepOutput output) {
    if (_disposed) return;
    _issues.clear();
    if (output.diagnostics.isEmpty) _lastRetry = null;
    for (final diagnostic in output.diagnostics) {
      final source = runtime.executor is MiniAppIssueSource
          ? (runtime.executor as MiniAppIssueSource).takeIssue()
          : null;
      _issues.add(
        source ??
            MiniAppIssue(
              code: diagnostic.code,
              message: diagnostic.message,
              path: pagePath,
              line: 1,
            ),
      );
    }
    for (final effect in output.effects) {
      if (effect.call == 'ui.toast') {
        final text = effect.args['text'];
        _toast = text is String ? text : null;
        onEffect?.call(effect);
      } else if (effect.call == 'clipboard.write') {
        onEffect?.call(effect);
      } else if (effect.call == 'ui.openSlip') {
        // 玉简只在原生工作台里编辑 / 签署：这个 effect 必须交给宿主壳
        // 做 Navigator 跳转，不能像 ui.navigate / ui.back 那样被运行时吞掉。
        onEffect?.call(effect);
      } else if (effect.call != 'ui.navigate' && effect.call != 'ui.back') {
        onEffect?.call(effect);
      }
    }
    // 钉住的校验诊断最后恢复，但绝不能提前 return：toast / clipboard /
    // modal / 关闭回调 / notifyListeners 都要照常走，否则预览界面会卡死。
    if (_pinnedIssues != null) {
      _issues
        ..clear()
        ..addAll(_pinnedIssues!);
    }
    if (output.snapshot.closed) onCloseRequested?.call();
    if (!_disposed) notifyListeners();
  }

  MiniAppIssue issueFor(Object error) {
    if (error is MiniAppIssue) return error;
    return MiniAppIssue(
      code: 'E_BINDING_INVALID',
      message: '$error',
      path: pagePath,
      line: 1,
    );
  }

  void reportIssue(MiniAppIssue issue) {
    if (_disposed) return;
    final current = _issues.isEmpty ? null : _issues.first;
    if (current != null &&
        current.code == issue.code &&
        current.message == issue.message &&
        current.path == issue.path &&
        current.line == issue.line) {
      return;
    }
    _issues
      ..clear()
      ..add(issue);
    notifyListeners();
  }

  /// 草稿热更新（`app_event: draft_changed`）：事件里已经带全量树，
  /// 直接热替换编译产物，不再发 `render` 往返；页面 state / 栈 / revision
  /// 由 `MiniAppRuntime.replaceDefinitions` 原样保留。
  /// 返回是否真的应用成功，供开发者模式决定是否计入热更新次数。
  Future<bool> applyHotReload(Map<String, Object?> payload) async {
    if (_disposed) return false;
    final pages = parseHotReloadPages(payload['pages']);
    if (pages.isEmpty) return false;
    // 空 actions 是「作者删掉了所有动作」，不能当成「字段省略」而留下旧动作。
    final actions = payload.containsKey('actions')
        ? parseHotReloadActions(payload['actions'])
        : null;
    // 已装应用：用「network.allow ∩ 本会话缓存的用户授权 net.request:*」交集，
    // 热更新 / 重连不能把未授权的域名放进图片白名单；payload 里的
    // `permissions` 是作者声明，绝不参与授权判定。草稿预览的 network /
    // permissions 只是作者声明（D14 第 6 条预览权限收窄），一律钉成空白名单。
    final isPreview = launch.isPreview;
    final hosts = isPreview
        ? const <String>[]
        : (payload.containsKey('network') || payload.containsKey('permissions'))
            ? miniAppEffectiveNetworkHosts(
                payload['network'], grantedNetworkPermissions)
            : null;
    // 只有主机显式声明 full_snapshot 才清空 pages 表；缺字段按增量合并，
    // 避免未来一条局部 patch 把导航栈上其它页定义清掉。
    final fullSnapshot = payload['full_snapshot'] == true;
    _cancelEval();
    // 链式排到事件队列尾部；onError 必须兜住前一个事件抛出的异常，
    // 否则 _eventTail 永久 faulted，后续每个 applyHotReload 的 Completer
    // 都不会完成（预览页 await 永久挂起）。
    final result = Completer<bool>();
    final previous = _eventTail;
    _eventTail = previous.then((_) async {
      if (_disposed) {
        if (!result.isCompleted) result.complete(false);
        return;
      }
      try {
        final ok = runtime.replaceDefinitions(
          pages: pages,
          actions: actions,
          fullSnapshot: fullSnapshot,
          allowedImageHosts: hosts,
          networkImagesAllowed: isPreview ? false : hosts?.isNotEmpty,
        );
        if (!ok) {
          reportIssue(MiniAppIssue(
            code: 'E_BINDING_INVALID',
            message: '热更新后的列表绑定无法展开，已保留上一棵树',
            path: pagePath,
            line: 1,
          ));
          if (!result.isCompleted) result.complete(false);
          return;
        }
        _pinnedIssues = null;
        _issues.clear();
        notifyListeners();
        if (!result.isCompleted) result.complete(true);
      } catch (error) {
        reportIssue(issueFor(error));
        if (!result.isCompleted) result.complete(false);
      }
    }, onError: (Object error) {
      if (!result.isCompleted) result.complete(false);
    });
    // 兜底超时：即便事件队列被外部卡住，调用方也不会永久挂起。
    return result.future.timeout(
      const Duration(seconds: 12),
      onTimeout: () => false,
    );
  }

  /// 校验失败：保留上一棵可用的树，只把诊断换成错误浮层数据，并钉住它。
  void applyDiagnostics(List<Map<String, Object?>> diagnostics) {
    if (_disposed || diagnostics.isEmpty) return;
    final issues =
        diagnostics.map(_issueFromDiagnostic).toList(growable: false);
    _pinnedIssues = issues;
    _issues
      ..clear()
      ..addAll(issues);
    notifyListeners();
  }

  /// 主机事件缺口 / 大树 requires_render：向生产 Bridge 重新拉一份完整树，
  /// 复用 applyHotReload 的「保留页面状态」路径，不重建会话。
  Future<bool> resyncFromHost() async {
    if (_disposed) return false;
    final executor = runtime.executor;
    if (executor is! MiniAppRenderSource) return false;
    try {
      final rendered = await (executor as MiniAppRenderSource).render();
      if (parseHotReloadPages(rendered['pages']).isEmpty) return false;
      _lastResyncError = null;
      return await applyHotReload(<String, Object?>{
        ...rendered,
        'full_snapshot': true,
      });
    } catch (error) {
      // AppFrameException.toString() 已经带 code: message。
      _lastResyncError = '$error';
      return false;
    }
  }

  MiniAppIssue _issueFromDiagnostic(Map<String, Object?> diagnostic) {
    final path = diagnostic['path'];
    final message = diagnostic['message'];
    return MiniAppIssue(
      code: diagnostic['code'] is String
          ? diagnostic['code']! as String
          : 'E_VALIDATION_FAILED',
      message: message is String ? message : null,
      path: path is String && path.isNotEmpty ? path : pagePath,
      line: asInt(diagnostic['line']),
      hint: diagnostic['hint'] is String ? diagnostic['hint']! as String : null,
    );
  }

  Future<void> retry() async {
    clearIssue();
    final action = _lastRetry;
    if (action != null) await action();
  }

  void clearIssue() {
    _pinnedIssues = null;
    if (_issues.isEmpty) return;
    _issues.clear();
    notifyListeners();
  }

  void clearToast() {
    if (_toast == null) return;
    _toast = null;
    notifyListeners();
  }

  String _nextRequestId() =>
      'app-${DateTime.now().microsecondsSinceEpoch}-${++_seq}';
}

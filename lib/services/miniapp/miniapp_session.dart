/// P0-9 UI 会话层：把 P0-8 的无头运行时包成 ChangeNotifier。
///
/// 运行时仍负责 state / revision / patch 顺序 / 导航栈 / request_id 幂等；
/// 这一层只做三件事：
/// - 把页面事件翻译成 `MiniAppRuntimeEvent`；
/// - 把 effect 里的 toast / clipboard 交给宿主执行，并保留最后一次 toast；
/// - 把运行时 diagnostic / 执行器错误转成带 `path:line` 的错误浮层数据。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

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
  }) {
    _ready = _initialize();
  }

  final MiniAppRuntime runtime;
  final MiniAppLaunch launch;

  /// toast / clipboard 等需要界面执行的 effect；导航由运行时自己处理。
  final void Function(MiniAppRuntimeEffect effect)? onEffect;

  /// 根页面 `ui.back` / 运行时关闭时请求宿主退出预览。
  final void Function()? onCloseRequested;

  /// 本地 state 变化后等待 host 槽位重算的防抖窗口（§10.4）。
  final Duration evalDebounce;

  final List<MiniAppIssue> _issues = <MiniAppIssue>[];
  String? _toast;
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
      } else if (effect.call != 'ui.navigate' && effect.call != 'ui.back') {
        onEffect?.call(effect);
      }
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

  Future<void> retry() async {
    clearIssue();
    final action = _lastRetry;
    if (action != null) await action();
  }

  void clearIssue() {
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

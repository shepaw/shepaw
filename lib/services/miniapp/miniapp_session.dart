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
    _consume(runtime.initOutput);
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

  List<MiniAppIssue> get issues => List.unmodifiable(_issues);
  MiniAppIssue? get issue => _issues.isEmpty ? null : _issues.first;
  String? get toast => _toast;

  MiniAppRuntimeSnapshot get snapshot => runtime.snapshot;
  Object? get tree => runtime.rawTree;
  Map<String, Object?> get state => snapshot.state;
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

  void setData(Map<String, Object?> patch) {
    _apply(MiniAppSetDataEvent(patch: patch));
  }

  void navigate(String page, {Map<String, Object?> params = const {}}) {
    _cancelEval();
    _apply(MiniAppNavigateEvent(page: page, params: params));
  }

  void back() {
    _cancelEval();
    _apply(const MiniAppBackEvent());
  }

  void invoke(String action, Map<String, Object?> input) {
    _apply(MiniAppInvokeEvent(
      action: action,
      requestId: _nextRequestId(),
      input: input,
    ));
  }

  /// 测试 / 幂等重放用：带显式 request_id。
  void invokeWithRequestId(
    String requestId,
    String action,
    Map<String, Object?> input,
  ) {
    _apply(MiniAppInvokeEvent(
      action: action,
      requestId: requestId,
      input: input,
    ));
  }

  /// 页面节点上的 handler：`setData` / `action` / `navigate` / `back`。
  void dispatchHandler(
    Object? handler, {
    Map<String, Object?>? item,
    Map<String, Object?>? event,
  }) {
    try {
      final resolved = runtime.resolveNode(handler, item: item, event: event);
      if (resolved is! Map) return;
      final map = Map<String, Object?>.from(resolved);
      final setData = map['setData'];
      if (setData is Map) {
        this.setData(Map<String, Object?>.from(setData));
      }
      final action = map['action'];
      if (action is String && action.isNotEmpty) {
        final rawInput = map['input'];
        invoke(
          action,
          rawInput is Map ? Map<String, Object?>.from(rawInput) : const {},
        );
      }
      final navigate = map['navigate'];
      if (navigate is Map && navigate['page'] is String) {
        final rawParams = navigate['params'];
        this.navigate(
          navigate['page'] as String,
          params: rawParams is Map
              ? Map<String, Object?>.from(rawParams)
              : const {},
        );
      }
      if (map['back'] == true) {
        back();
      }
    } catch (e) {
      reportIssue(issueFor(e));
    }
  }

  /// 本地 state 变化后，命中 host 槽位时防抖发一次 eval（§10.4）。
  void _scheduleEval() {
    final snap = snapshot;
    if (snap.stale.isEmpty || _evalPaths.isEmpty) return;
    _evalPage = snap.page;
    _evalTimer?.cancel();
    final generation = ++_evalGeneration;
    _evalTimer = Timer(evalDebounce, () => _runEval(generation));
  }

  void _cancelEval() {
    _evalTimer?.cancel();
    _evalGeneration += 1;
    _evalPaths = const <String>[];
  }

  void _runEval(int generation) {
    if (_disposed || generation != _evalGeneration) return;
    final page = _evalPage;
    if (page == null || snapshot.page != page) return;
    final paths = _evalPaths;
    _evalPaths = const <String>[];
    _apply(MiniAppEvalEvent(
      requestId: _nextRequestId(),
      changedPaths: paths,
    ));
  }

  @override
  void dispose() {
    _disposed = true;
    _evalTimer?.cancel();
    super.dispose();
  }

  /// P1-2：帧往返结束后把主机的 `statePatch` / `derivedPatch` / effects /
  /// 错误应用到本地镜像。错误只显示为浮层，不影响应用已经打开的页面。
  void applyHostOutcome(MiniAppHostOutcome outcome) {
    if (_disposed) return;
    _consume(runtime.applyHostOutcome(outcome));
  }

  void _apply(MiniAppRuntimeEvent event) {
    final before = Map<String, Object?>.of(snapshot.state);
    // 运行时没有时钟；由调用方在事件前锚定，幂等记录才有 TTL。
    runtime.gcRequests(DateTime.now().millisecondsSinceEpoch);
    _consume(runtime.applyEvent(event));
    if (event is MiniAppEvalEvent) return;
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

  void _consume(MiniAppStepOutput output) {
    _issues.clear();
    for (final diagnostic in output.diagnostics) {
      final source = runtime.executor is MiniAppIssueSource
          ? (runtime.executor as MiniAppIssueSource).takeIssue()
          : null;
      _issues.add(source ??
          MiniAppIssue(
            code: diagnostic.code,
            message: diagnostic.message,
            path: pagePath,
            line: 1,
          ));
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
    notifyListeners();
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
    _issues
      ..clear()
      ..add(issue);
    notifyListeners();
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

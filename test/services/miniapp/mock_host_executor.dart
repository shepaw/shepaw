/// 语料 runner 用的 MockExecutor 与配置/比较工具（仅测试使用）。
library;

import 'dart:convert';

import 'package:shepaw/services/miniapp/miniapp_runtime.dart';

/// 按 `requestId` 从 `mockResults` 取 `HostOutcome`，不访问真实主机能力。
class MockMiniAppHostExecutor implements MiniAppHostExecutor {
  MockMiniAppHostExecutor(this.results);

  factory MockMiniAppHostExecutor.fromJson(Object? json) {
    final results = <String, MiniAppHostOutcome>{};
    if (json is Map) {
      json.forEach((key, value) {
        if (value is Map) {
          results[key.toString()] = MiniAppHostOutcome.fromJson(
            value.map<String, Object?>(
              (innerKey, innerValue) =>
                  MapEntry(innerKey.toString(), innerValue),
            ),
          );
        }
      });
    }
    return MockMiniAppHostExecutor(results);
  }

  final Map<String, MiniAppHostOutcome> results;

  MiniAppHostOutcome _lookup(String requestId) {
    final found = results[requestId];
    if (found != null) return found;
    return MiniAppHostOutcome(
      ok: false,
      error: MiniAppRuntimeError(
        code: 'E_INPUT_INVALID',
        message: 'missing mock result $requestId',
      ),
    );
  }

  @override
  Future<MiniAppHostOutcome> invoke(MiniAppHostInvoke request) async =>
      _lookup(request.requestId);

  @override
  Future<MiniAppHostOutcome> eval(MiniAppHostEval request) async =>
      _lookup(request.requestId);
}

/// 从语料 `initial` 构造运行时配置。语义对齐 Rust `config_from_initial`。
MiniAppRuntimeConfig miniAppConfigFromInitial(Map<String, Object?> initial) {
  final rootPage = initial['page'] as String? ?? '';
  final pagesJson = initial['pages'];
  final openPages = pagesJson == null;
  final pages = <String, MiniAppPageDef>{};
  if (pagesJson is Map) {
    pagesJson.forEach((key, value) {
      if (value is Map) {
        pages[key.toString()] = MiniAppPageDef.fromJson(
          value.map<String, Object?>(
            (innerKey, innerValue) => MapEntry(innerKey.toString(), innerValue),
          ),
        );
      }
    });
  }
  final rootBase = pages[rootPage] ?? const MiniAppPageDef();
  pages[rootPage] = MiniAppPageDef.withInitialOverrides(rootBase, initial);

  final actionsJson = initial['actions'];
  Map<String, MiniAppActionDef>? actions;
  if (actionsJson is Map) {
    actions = <String, MiniAppActionDef>{};
    actionsJson.forEach((key, value) {
      if (value is Map) {
        actions![key.toString()] = MiniAppActionDef.fromJson(
          value.map<String, Object?>(
            (innerKey, innerValue) => MapEntry(innerKey.toString(), innerValue),
          ),
        );
      }
    });
  }

  final stateJson = initial['state'];
  return MiniAppRuntimeConfig(
    appId: 'app',
    appSessionId: 'session',
    rootPage: rootPage,
    openPages: openPages,
    pages: pages,
    actions: actions,
    rootState: stateJson is Map
        ? stateJson.map<String, Object?>(
            (key, value) => MapEntry(key.toString(), value),
          )
        : null,
    rootRevision: _intValue(initial['revision']) ?? 0,
    env: MiniAppRuntimeEnv.fromJson(initial['env']),
    // pinned addendum §D：conformance runner 硬钉 false，不依赖构造默认值。
    valueEffectsAllowed: false,
  );
}

/// 跑一个 runtime-conformance 用例，返回累计结果（设计 §11.2）。
Future<Map<String, Object?>> runRuntimeConformanceCase(
  Map<String, Object?> testCase,
) async {
  final initial = testCase['initial'];
  if (initial is! Map) {
    throw ArgumentError('case missing initial');
  }
  final config = miniAppConfigFromInitial(
    initial.map<String, Object?>(
      (key, value) => MapEntry(key.toString(), value),
    ),
  );
  final executor = MockMiniAppHostExecutor.fromJson(testCase['mockResults']);
  final runtime = MiniAppRuntime(config: config, executor: executor);
  final init = await runtime.ready;

  final effects = <MiniAppRuntimeEffect>[...init.effects];
  final lifecycle = <String>[...init.lifecycle];
  final errors = <MiniAppDiagnostic>[...init.diagnostics];

  final events = testCase['events'];
  if (events is! List) {
    throw ArgumentError('case missing events');
  }
  for (final raw in events) {
    if (raw is! Map) throw ArgumentError('event must be an object');
    final output = await runtime.applyEvent(
      MiniAppRuntimeEvent.fromJson(
        raw.map<String, Object?>(
          (key, value) => MapEntry(key.toString(), value),
        ),
      ),
    );
    if (output.replayed) continue;
    effects.addAll(output.effects);
    lifecycle.addAll(output.lifecycle);
    errors.addAll(output.diagnostics);
  }

  final result = runtime.snapshot.toJson();
  result['effects'] = effects.map((effect) => effect.toJson()).toList();
  result['lifecycle'] = lifecycle;
  result['errors'] = errors.map((error) => error.toConformanceJson()).toList();
  return result;
}

/// `expect` 是子集精确断言：出现的字段逐字段深比较，未出现的不检查。
String? runtimeConformanceMismatch(
  Map<String, Object?> actual,
  Map<String, Object?> expect,
) {
  for (final entry in expect.entries) {
    if (!actual.containsKey(entry.key)) {
      return 'missing field ${entry.key}';
    }
    if (!miniAppJsonEquals(actual[entry.key], entry.value)) {
      return '${entry.key}:\n  expected ${jsonEncode(entry.value)}\n'
          '  actual   ${jsonEncode(actual[entry.key])}';
    }
  }
  return null;
}

int? _intValue(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return null;
}

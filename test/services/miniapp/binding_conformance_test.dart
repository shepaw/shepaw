/// P0-8：Dart 侧跑 binding-conformance。
///
/// 语料在 App 仓库 `docs/schemas/binding-conformance.json`（v4，123 例）。
/// 任务只要求 `scope = local` 的用例，这里两种 scope 都跑：求值器本身同时
/// 实现了 host 语义，多跑一遍能在两端镜像时尽早发现偏差。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/miniapp/miniapp_binding_eval.dart';

void main() {
  test('binding-conformance 全部用例与槽位分类', () {
    final file = File('docs/schemas/binding-conformance.json');
    expect(file.existsSync(), isTrue, reason: '找不到 ${file.path}');
    final document = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final cases = document['cases'] as List<dynamic>;
    expect(cases.length, greaterThanOrEqualTo(80));

    final failures = <String>[];
    var localCases = 0;
    for (final raw in cases) {
      final testCase = (raw as Map).cast<String, Object?>();
      final name = testCase['name'] as String;
      final scopeName = testCase['scope'] as String;
      final scope = scopeName == 'host'
          ? MiniAppBindingScope.host
          : MiniAppBindingScope.local;
      if (scope == MiniAppBindingScope.local) localCases += 1;
      final expr = testCase['expr'] as String;
      final context = _objectMap(testCase['context']);
      final isTemplate = testCase['template'] == true;
      final limits = _limits(testCase['limits']);
      final expectedError = testCase['expectError'] as String?;

      try {
        final result = isTemplate
            ? interpolateMiniAppBinding(
                expr,
                context,
                scope: scope,
                limits: limits,
              )
            : evalMiniAppBinding(
                expr,
                context,
                scope: scope,
                limits: limits,
              );
        if (expectedError != null) {
          failures.add('$name: 期望 $expectedError，得到 ${jsonEncode(result)}');
          continue;
        }
        if (!miniAppJsonEqualsForTest(result, testCase['expect'])) {
          failures.add(
            '$name: 期望 ${jsonEncode(testCase['expect'])}，'
            '得到 ${jsonEncode(result)}',
          );
        }
        if (!isTemplate) {
          final kind = classifyMiniAppBinding(expr);
          final expectedKind = testCase['kind'] as String;
          if (kind.name != expectedKind) {
            failures.add('$name: 槽位种类 ${kind.name} != $expectedKind');
          }
        }
      } on MiniAppBindingError catch (error) {
        if (expectedError == null) {
          failures.add('$name: 意外错误 ${error.code}（${error.message}）');
        } else if (error.code != expectedError) {
          failures.add(
            '$name: 期望 $expectedError，得到 ${error.code}（${error.message}）',
          );
        }
      }
    }
    expect(localCases, greaterThanOrEqualTo(80));
    expect(failures, isEmpty, reason: failures.join('\n'));
  });
}

MiniAppEvalLimits _limits(Object? raw) {
  if (raw is! Map) return MiniAppEvalLimits.spec;
  return MiniAppEvalLimits.spec.copyWith(
    maxSteps: _intValue(raw['maxSteps']),
    maxNodes: _intValue(raw['maxAstNodes']),
    maxBytes: _intValue(raw['maxExprBytes']),
  );
}

Map<String, Object?> _objectMap(Object? value) {
  if (value is! Map) return <String, Object?>{};
  return value.map<String, Object?>(
    (key, item) => MapEntry(key.toString(), item),
  );
}

int? _intValue(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return null;
}

/// 对象键无关、数字按 double 比较的深比较。
bool miniAppJsonEqualsForTest(Object? left, Object? right) {
  if (left is num && right is num) {
    return left.toDouble() == right.toDouble();
  }
  if (left is List && right is List) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i += 1) {
      if (!miniAppJsonEqualsForTest(left[i], right[i])) return false;
    }
    return true;
  }
  if (left is Map && right is Map) {
    if (left.length != right.length) return false;
    for (final entry in left.entries) {
      if (!right.containsKey(entry.key)) return false;
      if (!miniAppJsonEqualsForTest(entry.value, right[entry.key])) return false;
    }
    return true;
  }
  return left == right;
}

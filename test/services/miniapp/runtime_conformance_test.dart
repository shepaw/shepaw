/// P0-8：Dart 侧跑 runtime-conformance（81 例）。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'mock_host_executor.dart';

void main() {
  test('runtime-conformance 全部用例', () async {
    final file = File('docs/schemas/runtime-conformance.json');
    expect(file.existsSync(), isTrue, reason: '找不到 ${file.path}');
    final document =
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final cases = document['cases'] as List<dynamic>;
    expect(cases.length, greaterThanOrEqualTo(40));

    final failures = <String>[];
    for (final raw in cases) {
      final testCase = (raw as Map).cast<String, Object?>();
      final name = testCase['name'] as String? ?? '<unnamed>';
      try {
        final actual = await runRuntimeConformanceCase(testCase);
        final expectMap = _objectMap(testCase['expect']);
        final mismatch = runtimeConformanceMismatch(actual, expectMap);
        if (mismatch != null) failures.add('$name: $mismatch');
      } on Object catch (error, stack) {
        failures.add('$name: runner error: $error\n$stack');
      }
    }
    expect(
      failures,
      isEmpty,
      reason:
          '${failures.length} / ${cases.length} 个用例失败：\n${failures.join('\n\n')}',
    );
  });
}

Map<String, Object?> _objectMap(Object? value) {
  if (value is! Map) return <String, Object?>{};
  return value.map<String, Object?>(
    (key, item) => MapEntry(key.toString(), item),
  );
}

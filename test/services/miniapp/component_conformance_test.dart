import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/miniapp/miniapp_component_validation.dart';

void main() {
  test('component-cases.json 全部通过组件形状校验', () {
    final file = File('docs/schemas/component-cases.json');
    expect(file.existsSync(), isTrue);
    final document =
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final cases = document['cases'] as List<dynamic>;
    final failures = <String>[];
    for (final raw in cases) {
      final testCase = Map<String, Object?>.from(raw as Map);
      final expected = Map<String, Object?>.from(testCase['expect'] as Map);
      final actual = validateMiniAppComponent(testCase['node']);
      final expectedOk = expected['ok'] == true;
      if (expectedOk != (actual == null)) {
        failures
            .add('${testCase['name']}: expected ok=$expectedOk, got $actual');
        continue;
      }
      if (!expectedOk) {
        final error = Map<String, Object?>.from(expected['error'] as Map);
        if (actual?.code != error['code'] || actual?.field != error['field']) {
          failures.add(
            '${testCase['name']}: expected $error, got '
            '${actual?.code}/${actual?.field}',
          );
        }
      }
    }
    expect(failures, isEmpty, reason: failures.join('\n'));
  });
}

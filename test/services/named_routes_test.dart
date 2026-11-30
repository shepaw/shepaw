import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/route_gate.dart';

/// 把源码里的具名跳转对到 [appNamedRoutes]，拦住再指向不存在的路由。
void main() {
  test('路由表和 pushNamed 字面量一致', () {
    final mainSrc = File('lib/main.dart').readAsStringSync();
    final registered = RegExp(r"'(/[^']+)':\s*\(")
        .allMatches(mainSrc)
        .map((match) => match.group(1)!)
        .toSet();
    expect(registered, appNamedRoutes);
    expect(loginGateRoutes.difference(appNamedRoutes), {'/'});
    expect(appNamedRoutes.contains('/hosts'), isFalse);
    expect(appNamedRoutes.contains('/welcome'), isTrue);
    expect(appNamedRoutes.contains('/miniapp-preview'), isTrue);

    final missing = <String>[];
    final navCall = RegExp(
      r'(?:pushNamed|pushReplacementNamed|pushNamedAndRemoveUntil|_replace)\s*\(',
    );
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final text = entity.readAsStringSync();
      for (final match in navCall.allMatches(text)) {
        final window = text.substring(
          match.start,
          (match.start + 180).clamp(0, text.length),
        );
        for (final route in RegExp(r"'(/[^']+)'").allMatches(window)) {
          final name = route.group(1)!;
          if (!appNamedRoutes.contains(name)) {
            missing.add('${entity.path} -> $name');
          }
        }
      }
    }
    expect(missing, isEmpty);
  });
}

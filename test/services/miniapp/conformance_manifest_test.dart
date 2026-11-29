/// P0-10：语料与清单 `docs/schemas/conformance.sha256` 必须一致。
///
/// 主机仓库 `spec/conformance/` 保留同一份副本并校验同一份清单；
/// 改语料后没跑 `tool/sync_conformance.sh`，这里就会失败。
library;

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('conformance.sha256 与语料文件一致', () {
    final manifest = File('docs/schemas/conformance.sha256');
    expect(manifest.existsSync(), isTrue, reason: '缺少 ${manifest.path}');
    final lines = manifest
        .readAsLinesSync()
        .where((line) => line.trim().isNotEmpty)
        .toList();
    expect(lines, isNotEmpty);
    final problems = <String>[];
    for (final line in lines) {
      final parts = line.trim().split(RegExp(r'\s+'));
      final expected = parts.first;
      final name = parts.last.replaceFirst('*', '');
      final file = File('docs/schemas/$name');
      if (!file.existsSync()) {
        problems.add('$name 不存在');
        continue;
      }
      final actual = sha256.convert(file.readAsBytesSync()).toString();
      if (actual != expected) problems.add('$name hash 不一致');
    }
    final listed = lines
        .map((l) => l.trim().split(RegExp(r'\s+')).last.replaceFirst('*', ''))
        .toSet();
    for (final entity in Directory('docs/schemas').listSync()) {
      final name = entity.uri.pathSegments.last;
      if (name.contains('conformance') &&
          name.endsWith('.json') &&
          !listed.contains(name)) {
        problems.add('$name 未登记在清单里');
      }
    }
    expect(
      problems,
      isEmpty,
      reason:
          '${problems.join('; ')}。运行 tool/sync_conformance.sh <主机仓库> 同步并提交两端。',
    );
  });
}

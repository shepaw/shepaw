import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/diagnostic_config.dart';

void main() {
  late Directory dir;

  Future<File> put(String name, String content) async {
    final f = File('${dir.path}/$name');
    await f.writeAsString(content);
    return f;
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('diag_retention');
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  List<RetentionGroup> groups() => [
        RetentionGroup(RegExp(r'^diag_info_'), 14),
        RetentionGroup(RegExp(r'^diag_'), 90),
      ];

  test('expired files deleted, today protected, unknown files untouched', () async {
    final old = await put('diag_2026-01-01.jsonl', 'old problem');
    final freshInfo = await put('diag_info_2026-11-17.jsonl', 'recent info');
    final today = await put('diag_2026-11-18.jsonl', 'active');
    final unknown = await put('notes.txt', 'keep me');
    final now = DateTime.utc(2026, 11, 18);

    final dry = await DiagnosticRetention.apply(
      dir: dir,
      groups: groups(),
      maxTotalBytes: 1024 * 1024,
      protectedNames: {'diag_2026-11-18.jsonl'},
      now: now,
      dryRun: true,
    );
    expect(dry.deleted, contains('diag_2026-01-01.jsonl'));
    expect(await old.exists(), isTrue, reason: 'dry-run must not touch disk');

    final wet = await DiagnosticRetention.apply(
      dir: dir,
      groups: groups(),
      maxTotalBytes: 1024 * 1024,
      protectedNames: {'diag_2026-11-18.jsonl'},
      now: now,
    );
    expect(wet.deleted, contains('diag_2026-01-01.jsonl'));
    expect(await old.exists(), isFalse);
    expect(await freshInfo.exists(), isTrue);
    expect(await today.exists(), isTrue);
    expect(await unknown.exists(), isTrue);
    expect(wet.deletedBytes, greaterThan(0));
  });

  test('info files expire at 14 days while problem files live 90', () async {
    final oldInfo = await put('diag_info_2026-11-01.jsonl', 'old info');
    final oldProblem = await put('diag_2026-11-01.jsonl', 'old problem');
    await DiagnosticRetention.apply(
      dir: dir,
      groups: groups(),
      maxTotalBytes: 1024 * 1024,
      protectedNames: const {},
      now: DateTime.utc(2026, 11, 18),
    );
    expect(await oldInfo.exists(), isFalse);
    expect(await oldProblem.exists(), isTrue);
  });

  test('directory cap deletes oldest first, never the protected active file', () async {
    await put('diag_2026-11-16.jsonl', 'x' * 100);
    await put('diag_2026-11-17.jsonl', 'x' * 100);
    final active = await put('diag_2026-11-18.jsonl', 'x' * 100);
    final result = await DiagnosticRetention.apply(
      dir: dir,
      groups: groups(),
      maxTotalBytes: 150,
      protectedNames: {'diag_2026-11-18.jsonl'},
      now: DateTime.utc(2026, 11, 18),
    );
    expect(result.deleted.length, greaterThanOrEqualTo(1));
    expect(await active.exists(), isTrue);
    expect(result.kept, contains('diag_2026-11-18.jsonl'));
  });

  test('a file dated exactly N days ago is kept until the day rolls over',
      () async {
    final now = DateTime.utc(2026, 11, 18, 15, 30);
    final boundary = DateTime.utc(2026, 11, 4); // exactly 14 days by date
    final name = 'diag_info_'
        '${boundary.year.toString().padLeft(4, '0')}-'
        '${boundary.month.toString().padLeft(2, '0')}-'
        '${boundary.day.toString().padLeft(2, '0')}.jsonl';
    final file = await put(name, 'boundary');
    // mtime 用当天凌晨，才能覆盖「按整天算而不是按 now-Nd 的时分」这条。
    await file.setLastModified(DateTime.utc(2026, 11, 4, 3, 0).toLocal());
    await DiagnosticRetention.apply(
      dir: dir,
      groups: [
        RetentionGroup(RegExp(r'^diag_info_'), 14),
        RetentionGroup(RegExp(r'^diag_'), 90),
      ],
      maxTotalBytes: 1024 * 1024,
      protectedNames: const {},
      now: now,
    );
    expect(await file.exists(), isTrue,
        reason: '按整天算保留期，恰好第 14 天不该被提前删掉');
  });

  test('dayFromName parses and rejects bad names', () {
    expect(DiagnosticRetention.dayFromName('diag_2026-11-18.jsonl'),
        DateTime.utc(2026, 11, 18));
    expect(DiagnosticRetention.dayFromName('app_2026-11-16.log'),
        DateTime.utc(2026, 11, 16));
    expect(DiagnosticRetention.dayFromName('no-date-here.txt'), isNull);
  });
}

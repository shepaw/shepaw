import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/app_paths.dart';
import 'package:shepaw/services/diagnostic_bundle_service.dart';
import 'package:shepaw/services/diagnostic_event.dart';
import 'package:shepaw/services/diagnostic_identity.dart';
import 'package:shepaw/services/diagnostic_log_service.dart';
import 'package:shepaw/services/diagnostic_scan_service.dart';
import 'package:shepaw/services/logger_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory diagDir;

  String today() => diagnosticUtcStamp().substring(0, 10);

  Future<void> writeEvents(List<Map<String, dynamic>> events,
      {String? name}) async {
    final file = File('${diagDir.path}/${name ?? 'diag_${today()}.jsonl'}');
    await file.writeAsString(
      '${events.map((e) => jsonEncode(e)).join('\n')}\n',
      mode: FileMode.append,
    );
  }

  Map<String, dynamic> event(
    String name, {
    String level = 'warn',
    String? requestId,
    String? channelId,
    DateTime? at,
    String component = 'app',
  }) =>
      {
        'v': 1,
        'ts': diagnosticUtcStamp(at),
        'level': level,
        'component': component,
        'event': name,
        'message': 'unit-test event',
        if (requestId != null) 'request_id': requestId,
        if (channelId != null) 'channel_id': channelId,
        'build_id': 'app/1.0+1',
      };

  setUp(() async {
    root = await Directory.systemTemp.createTemp('diag_scan');
    AppPaths.setRootForTesting(root);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async {
        final d = Directory('${root.path}/${call.method}');
        if (!await d.exists()) await d.create(recursive: true);
        return d.path;
      },
    );
    DiagnosticBundleService.hubRootOverrideForTesting = '${root.path}/no-hub';
    DiagnosticBundleService.localCliSupportedOverrideForTesting = false;
    DiagnosticBundleService.disableMobileSnapshotForTesting = true;
    await DiagnosticLogService.instance.resetForTesting();
    await LoggerService().resetForTesting();
    await LoggerService().initialize();
    await DiagnosticLogService.instance.initialize(
      identity: DiagnosticIdentity.fallback,
      runCleanup: false,
    );
    DiagnosticScanService.instance.resetForTesting();
    diagDir = DiagnosticLogService.instance.directory!;
  });

  tearDown(() async {
    DiagnosticScanService.instance.resetForTesting();
    await DiagnosticLogService.instance.resetForTesting();
    await LoggerService().resetForTesting();
    AppPaths.setRootForTesting(null);
    DiagnosticBundleService.hubRootOverrideForTesting = null;
    DiagnosticBundleService.localCliSupportedOverrideForTesting = null;
    DiagnosticBundleService.disableMobileSnapshotForTesting = false;
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('distinct turns within the dedupe window both keep their IDs', () async {
    final diag = DiagnosticLogService.instance;
    for (final rid in const ['req-a', 'req-b']) {
      diag.record(
        level: DiagLevel.info,
        event: 'turn.started',
        message: 'peer request sent',
        requestId: rid,
        channelId: 'ch-1',
      );
      diag.record(
        level: DiagLevel.info,
        event: 'turn.finished',
        message: 'peer request completed',
        requestId: rid,
      );
    }
    await diag.flush();

    final files = await diag.eventFiles();
    final text = (await Future.wait(files.map((f) => f.readAsString()))).join();
    expect(text, contains('req-a'));
    expect(text, contains('req-b'));
    expect('turn.started'.allMatches(text).length, 2);
    expect('turn.finished'.allMatches(text).length, 2);
  });

  test('a failed turn is not reported as stalled', () async {
    final old = DateTime.now().toUtc().subtract(const Duration(minutes: 12));
    await writeEvents([
      event('turn.started',
          level: 'info', requestId: 'req-failed', at: old),
      event('turn.error', level: 'warn', requestId: 'req-failed'),
    ]);
    final report = await DiagnosticScanService.instance.scan();
    expect(report.findings.any((f) => f.signature == 'turn.no_terminal'),
        isFalse);
  });

  test('detects a turn that started but never reached a terminal', () async {
    final old = DateTime.now().toUtc().subtract(const Duration(minutes: 12));
    await writeEvents([
      event('turn.started',
          level: 'info', requestId: 'req-stall', channelId: 'ch-1', at: old),
      event('turn.started', level: 'info', requestId: 'req-ok', at: old),
      event('turn.finished', level: 'info', requestId: 'req-ok'),
    ]);

    final report = await DiagnosticScanService.instance.scan();
    final finding = report.findings
        .where((f) => f.signature == 'turn.no_terminal')
        .toList();
    expect(finding, hasLength(1));
    final stalled = finding.first.evidence['stalled'] as List;
    expect(stalled.length, 1);
    expect(stalled.first['request_id'], 'req-stall');
    expect(stalled.first['channel_id'], 'ch-1');
  });

  test('flags new signatures and spikes, and ack silences them', () async {
    await writeEvents(List.generate(
      6,
      (_) => event('error.network', level: 'error'),
    ));
    // 制造一个低基线，让 6 次命中「≥3 倍且 ≥5 样本」。
    await File('${diagDir.path}/baseline.json').writeAsString(jsonEncode({
      'schema': 'shepaw-diag-baseline-v1',
      'days': {
        '2000-01-01': {'app.error.network': 1},
      },
    }));

    final first = await DiagnosticScanService.instance.scan();
    expect(first.findings.any((f) => f.signature == 'app.error.network:spike'),
        isTrue);

    await DiagnosticScanService.instance
        .ack('app.error.network:spike', reason: 'known network blip');
    final second = await DiagnosticScanService.instance.scan();
    expect(second.findings.any((f) => f.signature == 'app.error.network:spike'),
        isFalse);
    expect(second.suppressed, greaterThan(0));

    await DiagnosticScanService.instance.unack('app.error.network:spike');
    final third = await DiagnosticScanService.instance.scan();
    expect(third.findings.any((f) => f.signature == 'app.error.network:spike'),
        isTrue);
  });

  test('detects Flutter error clusters and reconnect storms in text logs',
      () async {
    final stamp = '${today()} 12:00:00.000';
    final lines = <String>[
      for (var i = 0; i < 3; i++)
        '[$stamp] [ERROR] [Flutter] framework boom $i',
      for (var i = 0; i < 7; i++)
        '[$stamp] [WARNING] [ChannelTunnel] peer reconnected $i',
    ];
    final logs = Directory('${root.path}/logs');
    if (!await logs.exists()) await logs.create(recursive: true);
    await File('${logs.path}/app_${today()}.log')
        .writeAsString('${lines.join('\n')}\n');

    final report = await DiagnosticScanService.instance.scan();
    expect(report.findings.any((f) => f.signature == 'flutter.error_cluster'),
        isTrue);
    expect(report.findings.any((f) => f.signature == 'peer.reconnect_storm'),
        isTrue);
  });

  test('scanIfDue throttles, latestReport reads the persisted findings',
      () async {
    final first = await DiagnosticScanService.instance.scanIfDue(force: true);
    expect(first, isNotNull);
    final second = await DiagnosticScanService.instance.scanIfDue();
    expect(second, isNull);
    final persisted = await DiagnosticScanService.instance.latestReport();
    expect(persisted, isNotNull);
    expect(persisted!.generatedAtUtc.endsWith('Z'), isTrue);
  });

  test('text-log detectors respect windowMins', () async {
    String stamp(DateTime t) {
      String p(int n, [int w = 2]) => n.toString().padLeft(w, '0');
      return '${p(t.year, 4)}-${p(t.month)}-${p(t.day)} '
          '${p(t.hour)}:${p(t.minute)}:${p(t.second)}.${p(t.millisecond, 3)}';
    }

    final old = DateTime.now().subtract(const Duration(hours: 5));
    final logs = Directory('${root.path}/logs');
    if (!await logs.exists()) await logs.create(recursive: true);
    await File('${logs.path}/app_${today()}.log').writeAsString(
      '${List.generate(3, (_) => '[${stamp(old)}] [ERROR] [Flutter] old boom').join('\n')}\n',
    );

    final narrow = await DiagnosticScanService.instance.scan(windowMins: 60);
    expect(narrow.findings.any((f) => f.signature == 'flutter.error_cluster'),
        isFalse);

    final wide = await DiagnosticScanService.instance.scan(windowMins: 1440);
    expect(wide.findings.any((f) => f.signature == 'flutter.error_cluster'),
        isTrue);
  });

  test('baseline file stays bounded', () async {
    await writeEvents([event('error.one', level: 'error')]);
    await DiagnosticScanService.instance.scan();
    final decoded = jsonDecode(
            await File('${diagDir.path}/baseline.json').readAsString())
        as Map;
    final days = decoded['days'] as Map;
    expect(days.length, lessThanOrEqualTo(8));
    expect(days.containsKey(today()), isTrue);
  });
}

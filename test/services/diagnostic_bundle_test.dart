import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/services/app_paths.dart';
import 'package:shepaw/services/diagnostic_bundle_service.dart';
import 'package:shepaw/services/diagnostic_config.dart';
import 'package:shepaw/services/diagnostic_context.dart';
import 'package:shepaw/services/diagnostic_event.dart';
import 'package:shepaw/services/diagnostic_identity.dart';
import 'package:shepaw/services/diagnostic_log_service.dart';
import 'package:shepaw/services/diagnostic_scan_service.dart';
import 'package:shepaw/services/logger_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('diag_bundle');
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
    DiagnosticBundleService.hubRootOverrideForTesting =
        '${root.path}/no-hub-here';
    DiagnosticBundleService.localCliSupportedOverrideForTesting = false;
    DiagnosticBundleService.disableMobileSnapshotForTesting = true;
    await DiagnosticLogService.instance.resetForTesting();
    DiagnosticScanService.instance.resetForTesting();
    await LoggerService().resetForTesting();
    await LoggerService().initialize();
    await DiagnosticLogService.instance.initialize(
      identity: const DiagnosticIdentity(
        appVersion: '9.9.9',
        buildNumber: '42',
        platform: 'test',
        deviceId: 'dev123456',
        deviceName: 'test-device',
        deviceForm: 'desktop',
        utcOffset: '+08:00',
        timeZoneName: 'CST',
      ),
      runCleanup: false,
    );
  });

  tearDown(() async {
    await DiagnosticLogService.instance.resetForTesting();
    DiagnosticScanService.instance.resetForTesting();
    await LoggerService().resetForTesting();
    AppPaths.setRootForTesting(null);
    DiagnosticBundleService.hubRootOverrideForTesting = null;
    DiagnosticBundleService.localCliSupportedOverrideForTesting = null;
    DiagnosticBundleService.disableMobileSnapshotForTesting = false;
    DiagnosticBundleService.mobileSnapshotFetcherForTesting = null;
    if (await root.exists()) await root.delete(recursive: true);
  });

  Message sampleMessage() => Message(
        id: 'peerhist_abc123',
        channelId: 'psess_dm_she_user_1794927124123',
        from: MessageFrom(id: 'u1', type: 'user', name: 'me'),
        content: 'private chat content must never appear in the bundle',
        type: MessageType.text,
        timestampMs: DateTime.utc(2026, 11, 18, 14).millisecondsSinceEpoch,
        metadata: const {
          'request_id': 'req-42',
          'trace_id': 'trace-7',
        },
      );

  test('events are batched into one JSONL file per flush with UTC + join keys',
      () async {
    final diag = DiagnosticLogService.instance;
    for (var i = 0; i < 5; i++) {
      diag.record(
        level: DiagLevel.warn,
        event: 'app.warn.unit_test',
        message: 'line $i',
        requestId: 'req-42',
        channelId: 'psess_dm_she_user_1794927124123',
      );
    }
    await diag.flush();

    final files = await diag.eventFiles();
    final problem = files.firstWhere(
      (f) => f.uri.pathSegments.last.startsWith('diag_') &&
          !f.uri.pathSegments.last.startsWith('diag_info_'),
    );
    final lines = (await problem.readAsString())
        .trim()
        .split('\n')
        .where((l) => l.isNotEmpty)
        .toList();
    expect(lines.length, greaterThanOrEqualTo(5));
    for (final line in lines) {
      final parsed = DiagnosticEvent.tryParse(line);
      expect(parsed, isNotNull);
      expect(parsed!.ts.endsWith('Z'), isTrue);
      expect(parsed.requestId, 'req-42');
      expect(parsed.channelId, 'psess_dm_she_user_1794927124123');
    }
    // 一次 flush 只产生一个文件的一次 append，且 info 与 warn 分文件保留。
    expect(files.any((f) => f.uri.pathSegments.last.startsWith('diag_info_')),
        isTrue);
  });

  test('duplicate events collapse and queue overflow is reported', () async {
    final diag = DiagnosticLogService.instance;
    for (var i = 0; i < 20; i++) {
      diag.record(
        level: DiagLevel.warn,
        event: 'app.warn.noisy',
        message: 'same repeated failure',
      );
    }
    await diag.flush();
    final files = await diag.eventFiles();
    final problem = files.firstWhere(
      (f) => f.uri.pathSegments.last.startsWith('diag_') &&
          !f.uri.pathSegments.last.startsWith('diag_info_'),
    );
    final text = await problem.readAsString();
    expect(text, contains('diag.event_repeat'));
    expect('same repeated failure'.allMatches(text).length, 1);
  });

  test('copy diagnostics text carries IDs but no chat content', () {
    final ctx = DiagnosticContext.fromMessage(sampleMessage());
    final text = ctx.toCopyText(DiagnosticLogService.instance.identity);
    expect(text, contains('request_id(turn_id): req-42'));
    expect(text, contains('trace_id: trace-7'));
    expect(text, contains('channel_id: psess_dm_she_user_1794927124123'));
    expect(text, contains('build_id: app/9.9.9+42'));
    expect(text, contains('chat_content: excluded'));
    expect(text, isNot(contains('private chat content')));
  });

  test('one-click bundle is a self-describing, redacted, bounded zip', () async {
    final diag = DiagnosticLogService.instance;
    diag.record(
      level: DiagLevel.error,
      event: 'app.error.unit_test',
      message: 'token=supersecret-123456 failed',
      requestId: 'req-42',
    );
    await diag.flush();
    LoggerService().warning(
      'network rejected api_key=supersecret-123456',
      tag: 'Test',
    );
    await LoggerService().flush();

    final result = await DiagnosticBundleService.instance.createBundle(
      context: DiagnosticContext.fromMessage(sampleMessage()),
    );

    expect(result.bytes, greaterThan(0));
    expect(result.bytes, lessThan(DiagnosticConfig.maxBundleBytes));
    expect(result.partCount, greaterThan(3));

    final archive =
        ZipDecoder().decodeBytes(await File(result.path).readAsBytes());
    final byName = <String, ArchiveFile>{
      for (final f in archive.files) f.name: f,
    };
    String content(String name) =>
        utf8.decode(byName[name]!.content as List<int>);

    expect(byName.keys, contains('manifest.json'));
    expect(byName.keys, contains('context.json'));
    expect(byName.keys, contains('README.txt'));
    expect(byName.keys, contains('findings.json'));
    expect(byName.keys, contains('SOP.txt'));
    expect(byName.keys.any((n) => n.startsWith('app/events/')), isTrue);
    expect(byName.keys.any((n) => n.startsWith('app/logs/')), isTrue);

    final manifest = jsonDecode(content('manifest.json')) as Map;
    expect(manifest['schema'], 'shepaw-diag-bundle-v1');
    expect(manifest['host_part']['status'], 'unavailable');
    expect(manifest['identity']['build_id'], 'app/9.9.9+42');
    expect(manifest['retention']['text_log_days'],
        DiagnosticConfig.textLogRetentionDays);
    expect(manifest.containsKey('findings_count'), isTrue);
    expect((manifest['parts'] as List).isNotEmpty, isTrue);
    expect(content('SOP.txt'), contains('合进 main'));
    // 出包对 JSON 部件也做了一遍脱敏，必须保证它没把 JSON 写坏。
    expect(() => jsonDecode(content('findings.json')), returnsNormally);
    expect(() => jsonDecode(content('context.json')), returnsNormally);

    final ctx = jsonDecode(content('context.json')) as Map;
    expect(ctx['request_id_turn_id'], 'req-42');
    expect(ctx['text_preview'], isNull);
    expect(ctx.containsKey('content'), isFalse);

    // 两处出现的明文密钥都被遮掉，聊天正文没进包。
    final allText = byName.values
        .where((f) => f.name.endsWith('.log') ||
            f.name.endsWith('.jsonl') ||
            f.name.endsWith('.json'))
        .map((f) => utf8.decode(f.content as List<int>))
        .join('\n');
    expect(allText, isNot(contains('supersecret-123456')));
    expect(allText, isNot(contains('private chat content')));
  });

  test('mobile bundle merges a paired-host snapshot and rejects unsafe paths',
      () async {
    DiagnosticBundleService.disableMobileSnapshotForTesting = false;
    DiagnosticBundleService.mobileSnapshotFetcherForTesting =
        (peerId, channelId) async => {
      'hub_log.txt':
          '2026-11-18T00:00:00.000Z WARN tunnel token=supersecret-999',
      'turns_index.json': '{"turns":{}}',
      '../escape.txt': 'must not be packaged',
    };

    final result = await DiagnosticBundleService.instance.createBundle(
      context: DiagnosticContext.fromMessage(sampleMessage()),
    );
    final archive =
        ZipDecoder().decodeBytes(await File(result.path).readAsBytes());
    final names = archive.files.map((f) => f.name).toList();
    expect(names, contains('host/remote/hub_log.txt'));
    expect(names, contains('host/remote/turns_index.json'));
    expect(names.any((n) => n.contains('escape')), isFalse);

    final hub = utf8.decode(archive.files
        .firstWhere((f) => f.name == 'host/remote/hub_log.txt')
        .content as List<int>);
    expect(hub, isNot(contains('supersecret-999')));

    final manifest = jsonDecode(utf8.decode(archive.files
        .firstWhere((f) => f.name == 'manifest.json')
        .content as List<int>)) as Map;
    expect(manifest['host_part']['status'], 'available');
    expect(manifest['host_part']['source'], contains('paired host'));
  });

  test('a failed event write is requeued and retried, not silently dropped',
      () async {
    final diag = DiagnosticLogService.instance;
    diag.record(
      level: DiagLevel.error,
      event: 'app.error.requeue',
      message: 'must survive a failed write',
    );
    // 删掉 diag 目录让 append 失败；事件应回到队列而不是随批次消失。
    await diag.directory!.delete(recursive: true);
    await diag.flush();
    await diag.directory!.create(recursive: true);
    await diag.flush();

    final files = await diag.eventFiles();
    final text = (await Future.wait(files.map((f) => f.readAsString()))).join();
    expect(text, contains('app.error.requeue'));
    expect(text, contains('must survive a failed write'));
  });

  test('critical JSON parts survive even when optional logs fill the budget',
      () async {
    final logs = Directory('${root.path}/logs');
    if (!await logs.exists()) await logs.create(recursive: true);
    // 12 × 1.5 MiB > 16 MiB 出包上限，且不会被有界读盘裁掉太多。
    final chunk = 'x' * (1536 * 1024);
    for (var i = 0; i < 12; i++) {
      // 必须带日期，否则 logFilesForBundle 会因 dayFromName 为 null 直接跳过。
      final day = diagnosticUtcStamp().substring(0, 10);
      await File('${logs.path}/app_${day}_bulk_$i.log').writeAsString(chunk);
    }

    final result = await DiagnosticBundleService.instance.createBundle(
      context: DiagnosticContext.fromMessage(sampleMessage()),
    );
    final archive =
        ZipDecoder().decodeBytes(await File(result.path).readAsBytes());
    final byName = <String, ArchiveFile>{
      for (final f in archive.files) f.name: f,
    };
    expect(byName.containsKey('manifest.json'), isTrue);
    expect(byName.containsKey('context.json'), isTrue);
    expect(byName.containsKey('findings.json'), isTrue);
    expect(
      () => jsonDecode(utf8.decode(
          byName['manifest.json']!.content as List<int>)),
      returnsNormally,
    );
  });

  test('desktop host snapshot strips queued chat bodies', () async {
    DiagnosticBundleService.disableMobileSnapshotForTesting = false;
    DiagnosticBundleService.localCliSupportedOverrideForTesting = true;
    final hub = Directory('${root.path}/fake-hub');
    await hub.create(recursive: true);
    DiagnosticBundleService.hubRootOverrideForTesting = hub.path;
    await File('${hub.path}/session-queue.json').writeAsString(jsonEncode({
      'channels': {
        'dm_x': [
          {
            'message': {
              'request_id': 'req-q1',
              'content': 'PRIVATE QUEUED CHAT BODY',
              'message': 'PRIVATE QUEUED CHAT BODY 2',
            },
          },
        ],
      },
    }));

    final result = await DiagnosticBundleService.instance.createBundle(
      context: DiagnosticContext.fromMessage(sampleMessage()),
    );
    final archive =
        ZipDecoder().decodeBytes(await File(result.path).readAsBytes());
    final all = archive.files
        .map((f) => utf8.decode(f.content as List<int>))
        .join('\n');
    expect(all, isNot(contains('PRIVATE QUEUED CHAT BODY')));
    expect(all, contains('req-q1'));

    DiagnosticBundleService.localCliSupportedOverrideForTesting = false;
    DiagnosticBundleService.disableMobileSnapshotForTesting = true;
  });

  test('two concurrent bundles with different contexts both write real zips',
      () async {
    final a = DiagnosticBundleService.instance.createBundle();
    final again = DiagnosticBundleService.instance.createBundle();
    final b = DiagnosticBundleService.instance.createBundle(
      context: DiagnosticContext.fromMessage(sampleMessage()),
    );
    final results = await Future.wait([a, again, b]);
    expect(results[0].path, results[1].path,
        reason: 'same-context call must share the in-flight build');
    for (final result in [results[0], results[2]]) {
      expect(result.path, isNotEmpty);
      expect(await File(result.path).exists(), isTrue);
      expect(result.bytes, greaterThan(0));
    }
    expect(results[0].path, isNot(results[2].path),
        reason: 'same-millisecond builds must not overwrite each other');
  });

  test('old bundles and logs are cleaned without touching the active file',
      () async {
    final tmp = Directory('${root.path}/getTemporaryDirectory');
    if (!await tmp.exists()) await tmp.create(recursive: true);
    final stale = File('${tmp.path}/shepaw-diag-20000101000000000-dev.zip');
    await stale.writeAsBytes([1, 2, 3]);
    // 把 mtime 推到 30 天前，触发 7 天保留期。
    final old = DateTime.now().subtract(const Duration(days: 30));
    await stale.setLastModified(old);

    final diag = DiagnosticLogService.instance;
    final oldEvent = File('${diag.directory!.path}/diag_2000-01-01.jsonl');
    await oldEvent.writeAsString('{"v":1}\n');
    await oldEvent.setLastModified(old);
    final activeName = 'diag_${diagnosticUtcStamp().substring(0, 10)}.jsonl';
    final active = File('${diag.directory!.path}/$activeName');
    await active.writeAsString('');

    final report = await diag.cleanup();
    expect(report.deleted, contains('diag_2000-01-01.jsonl'));
    expect(await stale.exists(), isFalse);
    expect(await active.exists(), isTrue);
  });
}

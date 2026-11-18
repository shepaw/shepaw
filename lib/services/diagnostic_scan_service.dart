import 'dart:convert';
import 'dart:io';

import 'diagnostic_config.dart';
import 'diagnostic_event.dart';
import 'diagnostic_log_service.dart';
import 'logger_service.dart';

/// 一条隐藏 bug 候选。`signature` 是稳定的点分名，用于跨天去重与 ack。
class DiagnosticFinding {
  final String signature;
  final String severity;
  final int count;
  final String firstSeenUtc;
  final String suggestedNextStep;
  final Map<String, dynamic> evidence;

  const DiagnosticFinding({
    required this.signature,
    required this.severity,
    required this.count,
    required this.firstSeenUtc,
    required this.suggestedNextStep,
    required this.evidence,
  });

  Map<String, dynamic> toJson() => {
        'signature': signature,
        'severity': severity,
        'count': count,
        'first_seen_utc': firstSeenUtc,
        'suggested_next_step': suggestedNextStep,
        'evidence': evidence,
      };

  static DiagnosticFinding? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final sig = raw['signature'];
    if (sig is! String) return null;
    return DiagnosticFinding(
      signature: sig,
      severity: raw['severity'] is String ? raw['severity'] as String : 'low',
      count: raw['count'] is int ? raw['count'] as int : 1,
      firstSeenUtc:
          raw['first_seen_utc'] is String ? raw['first_seen_utc'] as String : '',
      suggestedNextStep: raw['suggested_next_step'] is String
          ? raw['suggested_next_step'] as String
          : '',
      evidence: raw['evidence'] is Map
          ? Map<String, dynamic>.from(raw['evidence'] as Map)
          : <String, dynamic>{},
    );
  }
}

class DiagnosticScanReport {
  final String generatedAtUtc;
  final int windowMins;
  final int eventsScanned;
  final int suppressed;
  final List<DiagnosticFinding> findings;
  final Map<String, int> signatureCounts;

  const DiagnosticScanReport({
    required this.generatedAtUtc,
    required this.windowMins,
    required this.eventsScanned,
    required this.suppressed,
    required this.findings,
    required this.signatureCounts,
  });

  bool get isEmpty => findings.isEmpty;

  Map<String, dynamic> toJson() => {
        'schema': 'shepaw-diag-scan-v1',
        'generated_at_utc': generatedAtUtc,
        'window_mins': windowMins,
        'events_scanned': eventsScanned,
        'suppressed': suppressed,
        'signature_counts': signatureCounts,
        'findings': findings.map((f) => f.toJson()).toList(),
      };

  static DiagnosticScanReport? tryParse(String text) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) return null;
      final rawFindings = decoded['findings'];
      return DiagnosticScanReport(
        generatedAtUtc: decoded['generated_at_utc'] is String
            ? decoded['generated_at_utc'] as String
            : diagnosticUtcStamp(),
        windowMins: decoded['window_mins'] is int
            ? decoded['window_mins'] as int
            : DiagnosticConfig.scanWindowMins,
        eventsScanned: decoded['events_scanned'] is int
            ? decoded['events_scanned'] as int
            : 0,
        suppressed:
            decoded['suppressed'] is int ? decoded['suppressed'] as int : 0,
        findings: rawFindings is List
            ? rawFindings
                .map(DiagnosticFinding.tryParse)
                .whereType<DiagnosticFinding>()
                .toList()
            : const <DiagnosticFinding>[],
        signatureCounts: decoded['signature_counts'] is Map
            ? (decoded['signature_counts'] as Map)
                .map((k, v) => MapEntry(k.toString(), v is int ? v : 0))
            : <String, int>{},
      );
    } catch (_) {
      return null;
    }
  }
}

/// App 侧主动巡检：**一次性命令**，不常驻、不轮询、不开后台定时器。
///
/// 五个确定性检查器（新错误签名 / 突增 / 回合无终态 / Flutter 异常聚集 /
/// 重连风暴）比「grep ERROR」值钱：App 单文件曾有 649 条重复 WARNING。
/// 基线、静默账本、当天结论都落在 `<documents>/diag/`，受第 1 期保留期管理。
class DiagnosticScanService {
  DiagnosticScanService._();
  static final DiagnosticScanService instance = DiagnosticScanService._();

  static const String _baselineFile = 'baseline.json';
  static const String _knownIssuesFile = 'known_issues.json';
  static const String _findingsPrefix = 'findings_';
  static const String _findingsSuffix = '.json';

  DateTime? _lastScan;
  Future<DiagnosticScanReport>? _scanInFlight;

  /// 测试用：清掉节流状态。
  void resetForTesting() {
    _lastScan = null;
    _scanInFlight = null;
  }

  /// 24 小时内最多自动跑一次；出包与设置页都走这个入口。
  Future<DiagnosticScanReport?> scanIfDue({bool force = false}) async {
    final now = DateTime.now();
    if (!force &&
        _lastScan != null &&
        now.difference(_lastScan!) < DiagnosticConfig.cleanupMinInterval) {
      return null;
    }
    _lastScan = now;
    return scan();
  }

  Future<DiagnosticScanReport> scan({
    int windowMins = DiagnosticConfig.scanWindowMins,
    bool persist = true,
  }) {
    // 双击「运行诊断巡检」不该并发跑两遍、互相覆盖 findings/baseline。
    final running = _scanInFlight;
    if (running != null) return running;
    final future = _runScan(windowMins, persist);
    _scanInFlight = future;
    return future.whenComplete(() => _scanInFlight = null);
  }

  Future<DiagnosticScanReport> _runScan(int windowMins, bool persist) async {
    try {
      final diag = DiagnosticLogService.instance;
      await diag.initialize(runCleanup: false);
      await diag.flush();
      await LoggerService().flush();
      final dir = diag.directory;
      if (dir == null) {
        return DiagnosticScanReport(
          generatedAtUtc: diagnosticUtcStamp(),
          windowMins: windowMins,
          eventsScanned: 0,
          suppressed: 0,
          findings: const [],
          signatureCounts: const {},
        );
      }

      final now = DateTime.now().toUtc();
      final since = now.subtract(Duration(minutes: windowMins));
      final events = await _readEvents(since);
      final logs = await _readLogLines(since, windowMins);

      final counts = <String, int>{};
      final firstSeen = <String, String>{};
      var errorEvents = 0;
      final sigLevels = <String, String>{};
      for (final e in events) {
        // 签名基线只看问题级事件：app.start / turn.finished / diag.scan 这类
        // 正常 info 事件不该被当成「新错误签名」报出来。
        if (e.level != 'warn' && e.level != 'error') continue;
        if (e.event.startsWith('diag.')) continue;
        final sig = '${e.component}.${e.event}';
        counts[sig] = (counts[sig] ?? 0) + 1;
        firstSeen.putIfAbsent(sig, () => e.ts);
        sigLevels.putIfAbsent(sig, () => e.level);
        if (e.level == 'error') errorEvents++;
      }

      final baseline = await _readJson(dir, _baselineFile);
      final dayKey = diagnosticUtcStamp(now).substring(0, 10);
      final days = _baselineDays(baseline);
      final prior = <String, double>{};
      for (final key in days.keys) {
        if (key == dayKey) continue;
        final bucket = days[key];
        if (bucket is! Map) continue;
        bucket.forEach((sig, value) {
          if (value is num) {
            prior[sig.toString()] = (prior[sig.toString()] ?? 0) + value;
          }
        });
      }
      final priorDayCount = (days.keys.where((k) => k != dayKey).length)
          .clamp(1, DiagnosticConfig.scanBaselineDays);

      final known = await _readJson(dir, _knownIssuesFile);
      final knownEntries = known['entries'] is Map
          ? Map<String, dynamic>.from(known['entries'] as Map)
          : <String, dynamic>{};
      final acked = <String>{};
      knownEntries.forEach((sig, value) {
        if (value is! Map) return;
        final at = DateTime.tryParse(value['acked_at_utc']?.toString() ?? '');
        final ttl = value['expires_days'] is int
            ? value['expires_days'] as int
            : DiagnosticConfig.scanKnownIssueDays;
        if (at == null) return;
        if (now.difference(at.toUtc()) <= Duration(days: ttl)) acked.add(sig);
      });

      final findings = <DiagnosticFinding>[];
      var ackedCount = 0;
      void add(
        String signature,
        String severity,
        int count,
        String next,
        Map<String, dynamic> evidence, {
        String? firstSeenUtc,
      }) {
        if (acked.contains(signature)) {
          ackedCount++;
          return;
        }
        findings.add(DiagnosticFinding(
          signature: signature,
          severity: severity,
          count: count,
          firstSeenUtc: firstSeenUtc ?? diagnosticUtcStamp(now),
          suggestedNextStep: next,
          evidence: evidence,
        ));
      }

      // 1) 新签名 / 2) 突增
      counts.forEach((sig, count) {
        final avg = (prior[sig] ?? 0) / priorDayCount;
        final isNew = !prior.containsKey(sig);
        final level = sigLevels[sig] ?? 'warn';
        if (isNew && (count >= 2 || level == 'error')) {
          add(
            '$sig:new',
            level == 'error' ? 'high' : 'medium',
            count,
            '新错误签名，先按 request_id 拉时序；确认是误报就静默该签名',
            {'window_count': count, 'level': level, 'error_events': errorEvents},
            firstSeenUtc: firstSeen[sig],
          );
        }
        if (!isNew &&
            count >= DiagnosticConfig.scanSpikeMinSamples &&
            count >= DiagnosticConfig.scanSpikeFactor * (avg < 1 ? 1 : avg)) {
          add(
            '$sig:spike',
            'high',
            count,
            '按 build_id 分组确认是否伴随新版本突增',
            {'window_count': count, 'baseline_avg': avg},
            firstSeenUtc: firstSeen[sig],
          );
        }
      });

      // 3) 回合无终态
      final starts = <String, DiagnosticEvent>{};
      final terminals = <String>{};
      for (final e in events) {
        final rid = e.requestId;
        if (rid == null || rid.isEmpty) continue;
        if (e.event == 'turn.started') starts.putIfAbsent(rid, () => e);
        if (e.event == 'turn.finished' ||
            e.event == 'turn.error' ||
            e.event == 'turn.deferred') {
          terminals.add(rid);
        }
      }
      final stalled = <Map<String, dynamic>>[];
      starts.forEach((rid, e) {
        if (terminals.contains(rid)) return;
        final at = DateTime.tryParse(e.ts)?.toUtc();
        if (at == null) return;
        final age = now.difference(at).inMinutes;
        if (age < DiagnosticConfig.scanStallMins) return;
        stalled.add({
          'request_id': rid,
          'channel_id': e.channelId,
          'message_id': e.messageId,
          'age_mins': age,
        });
      });
      if (stalled.isNotEmpty) {
        add(
          'turn.no_terminal',
          'high',
          stalled.length,
          '看 session-runtime.json 的 running 与 session-queue.json 是否积压；'
              '在主机上跑 shepaw diag trace <request_id>',
          {'stalled': stalled.take(5).toList()},
        );
      }

      // 4) Flutter / Zone 异常聚集
      var frameworkErrors = 0;
      String? firstFramework;
      for (final line in logs) {
        if (line.contains('[ERROR]') &&
            (line.contains('[Flutter]') || line.contains('[Zone]'))) {
          frameworkErrors++;
          firstFramework ??= line.length > 200 ? line.substring(0, 200) : line;
        }
      }
      if (frameworkErrors >= DiagnosticConfig.scanFlutterClusterThreshold) {
        add(
          'flutter.error_cluster',
          'high',
          frameworkErrors,
          '按 build_id 关联是否新版本引入，取第一条栈定位组件',
          {'sample': firstFramework ?? ''},
        );
      }

      // 5) 重连风暴（10 分钟滑窗）
      final buckets = <int, int>{};
      for (final line in logs) {
        if (!_isReconnectLine(line)) continue;
        final ts = _logTimestamp(line);
        if (ts == null) continue;
        final key = ts.toUtc().millisecondsSinceEpoch ~/
            (DiagnosticConfig.scanReconnectWindowMins * 60 * 1000);
        buckets[key] = (buckets[key] ?? 0) + 1;
      }
      final peak = buckets.values.isEmpty
          ? 0
          : buckets.values.reduce((a, b) => a > b ? a : b);
      if (peak >= DiagnosticConfig.scanReconnectThreshold) {
        add(
          'peer.reconnect_storm',
          'medium',
          peak,
          '检查 hub.log 同时段的 tunnel error 与 events sync reset',
          {'window_mins': DiagnosticConfig.scanReconnectWindowMins},
        );
      }

      final severityRank = {'high': 0, 'medium': 1, 'low': 2};
      findings.sort((a, b) {
        final s = (severityRank[a.severity] ?? 3)
            .compareTo(severityRank[b.severity] ?? 3);
        return s != 0 ? s : b.count.compareTo(a.count);
      });
      final limited = findings.take(DiagnosticConfig.scanFindingsLimit).toList();

      final report = DiagnosticScanReport(
        generatedAtUtc: diagnosticUtcStamp(now),
        windowMins: windowMins,
        eventsScanned: events.length,
        suppressed: ackedCount,
        findings: limited,
        signatureCounts: counts,
      );

      if (persist) {
        await _writeJson(dir, '$_findingsPrefix$dayKey$_findingsSuffix',
            report.toJson());
        days[dayKey] = counts;
        // 基线只保留最近 N 天，避免文件无限增长。
        final keys = days.keys.toList()..sort();
        final overflow = keys.length - DiagnosticConfig.scanBaselineDays;
        for (var i = 0; i < overflow; i++) {
          days.remove(keys[i]);
        }
        await _writeJson(dir, _baselineFile, {
          'schema': 'shepaw-diag-baseline-v1',
          'days': days,
        });
        DiagnosticLogService.instance.record(
          level: DiagLevel.info,
          event: 'diag.scan',
          message: '${limited.length} findings from ${events.length} events',
        );
      }
      return report;
    } finally {
      // 无状态需要复位；并发去重由 scan() 的 _scanInFlight 负责。
    }
  }

  Future<DiagnosticScanReport?> latestReport() async {
    final dir = DiagnosticLogService.instance.directory;
    if (dir == null) return null;
    final files = <File>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File) {
        final name = entity.uri.pathSegments.last;
        if (name.startsWith(_findingsPrefix) &&
            name.endsWith(_findingsSuffix)) {
          files.add(entity);
        }
      }
    }
    if (files.isEmpty) return null;
    files.sort((a, b) => b.path.compareTo(a.path));
    try {
      return DiagnosticScanReport.tryParse(await files.first.readAsString());
    } catch (_) {
      return null;
    }
  }

  Future<void> ack(String signature, {String reason = '', int? days}) async {
    final dir = DiagnosticLogService.instance.directory;
    if (dir == null) return;
    final data = await _readJson(dir, _knownIssuesFile);
    final entries = data['entries'] is Map
        ? Map<String, dynamic>.from(data['entries'] as Map)
        : <String, dynamic>{};
    // 静默账本不进保留期分组（它是状态不是日志），必须在这里自己收紧：
    // 去掉过期项并限制条目数，否则长期运行会无限增长。
    final now = DateTime.now().toUtc();
    entries.removeWhere((_, value) {
      if (value is! Map) return true;
      final at = DateTime.tryParse(value['acked_at_utc']?.toString() ?? '');
      if (at == null) return true;
      final ttl = value['expires_days'] is int
          ? value['expires_days'] as int
          : DiagnosticConfig.scanKnownIssueDays;
      return now.difference(at.toUtc()) > Duration(days: ttl);
    });
    if (entries.length >= 256) {
      final keys = entries.keys.toList();
      for (final key in keys.take(entries.length - 255)) {
        entries.remove(key);
      }
    }
    entries[signature] = {
      'acked_at_utc': diagnosticUtcStamp(),
      'reason': reason,
      'expires_days': days ?? DiagnosticConfig.scanKnownIssueDays,
    };
    await _writeJson(dir, _knownIssuesFile, {
      'schema': 'shepaw-diag-known-issues-v1',
      'entries': entries,
    });
  }

  Future<void> unack(String signature) async {
    final dir = DiagnosticLogService.instance.directory;
    if (dir == null) return;
    final data = await _readJson(dir, _knownIssuesFile);
    final entries = data['entries'] is Map
        ? Map<String, dynamic>.from(data['entries'] as Map)
        : <String, dynamic>{};
    entries.remove(signature);
    await _writeJson(dir, _knownIssuesFile, {
      'schema': 'shepaw-diag-known-issues-v1',
      'entries': entries,
    });
  }

  Future<Map<String, dynamic>> _readJson(Directory dir, String name) async {
    try {
      final file = File('${dir.path}/$name');
      if (!await file.exists()) return <String, dynamic>{};
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<void> _writeJson(
      Directory dir, String name, Map<String, dynamic> value) async {
    try {
      await File('${dir.path}/$name')
          .writeAsString(const JsonEncoder.withIndent('  ').convert(value));
    } catch (_) {}
  }

  Map<String, dynamic> _baselineDays(Map<String, dynamic> baseline) {
    final raw = baseline['days'];
    return raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
  }

  Future<List<DiagnosticEvent>> _readEvents(DateTime since) async {
    final out = <DiagnosticEvent>[];
    final files = await DiagnosticLogService.instance.eventFiles();
    // 问题级文件优先，再按日期新→旧：否则 info 文件（14 天保留）会把
    // 8 MiB 读盘预算吃光，今天的 warn/error 一条都读不到。
    files.sort((a, b) {
      final an = a.uri.pathSegments.last;
      final bn = b.uri.pathSegments.last;
      final ap = an.startsWith('diag_info_') ? 1 : 0;
      final bp = bn.startsWith('diag_info_') ? 1 : 0;
      return ap != bp ? ap.compareTo(bp) : bn.compareTo(an);
    });
    var bytes = 0;
    for (final file in files) {
      if (bytes >= DiagnosticConfig.scanMaxEventBytes) break;
      try {
        bytes += await file.length();
        final raw = utf8.decode(await file.readAsBytes(), allowMalformed: true);
        for (final line in raw.split('\n')) {
          final e = DiagnosticEvent.tryParse(line);
          if (e == null) continue;
          final at = DateTime.tryParse(e.ts)?.toUtc();
          if (at == null || at.isBefore(since)) continue;
          out.add(e);
        }
      } catch (_) {}
    }
    return out;
  }

  Future<List<String>> _readLogLines(DateTime since, int windowMins) async {
    final out = <String>[];
    final files = await LoggerService().logFilesForBundle(
        days: (windowMins / 1440).ceil() + 1);
    var bytes = 0;
    for (final file in files) {
      if (bytes >= DiagnosticConfig.scanMaxLogBytes) break;
      try {
        bytes += await file.length();
        final raw = utf8.decode(await file.readAsBytes(), allowMalformed: true);
        for (final line in raw.split('\n')) {
          // 文本日志检测器也受 windowMins 约束。没有时间戳的行是栈续行或
          // 无时间信息的噪音，一律不参与统计：否则 scan(windowMins: 60)
          // 仍会把两天前（或压根没时间）的 Flutter 异常算进来。
          final ts = _logTimestamp(line);
          if (ts == null || ts.toUtc().isBefore(since)) continue;
          out.add(line);
        }
      } catch (_) {}
    }
    return out;
  }

  bool _isReconnectLine(String line) {
    final lower = line.toLowerCase();
    return lower.contains('reconnect') ||
        lower.contains('disconnected') ||
        lower.contains('tunnel error') ||
        lower.contains('heartbeat') ||
        lower.contains('handshake complete');
  }

  DateTime? _logTimestamp(String line) {
    final m = RegExp(r'^\[(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2}\.\d+)\]')
        .firstMatch(line);
    if (m == null) return null;
    return DateTime.tryParse('${m.group(1)}T${m.group(2)}');
  }
}

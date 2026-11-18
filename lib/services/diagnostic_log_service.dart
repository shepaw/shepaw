import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'app_paths.dart';
import 'diagnostic_config.dart';
import 'diagnostic_event.dart';
import 'diagnostic_identity.dart';

/// 结构化诊断事件流。
///
/// 性能约定（见 docs/diagnostics/CONTRACT.md §3）：调用方 [record] 是同步 void，
/// 不做 I/O、不 await、不编码 JSON；写盘由 2 秒定时器批量完成，每次 flush
/// 每个目标文件只 append 一次。队列有界、重复事件按 60 秒窗口合并。
class DiagnosticLogService {
  DiagnosticLogService._();
  static final DiagnosticLogService instance = DiagnosticLogService._();

  Directory? _dir;
  DiagnosticIdentity _identity = DiagnosticIdentity.fallback;
  bool _initialized = false;
  DateTime? _lastCleanup;

  final List<DiagnosticEvent> _queue = [];
  final Map<String, _DedupeBucket> _dedupe = {};
  Timer? _flushTimer;
  bool _flushing = false;
  Future<void>? _flushInFlight;
  int _dropped = 0;

  DiagnosticIdentity get identity => _identity;
  Directory? get directory => _dir;
  bool get isInitialized => _initialized;

  /// 测试用：钉住身份，避免插件通道未 mock 时每次都去问平台。
  void setIdentityForTesting(DiagnosticIdentity identity) {
    _identity = identity;
  }

  Future<void> initialize({
    bool runCleanup = true,
    DiagnosticIdentity? identity,
  }) async {
    if (_initialized) return;
    _identity = identity ?? await DiagnosticIdentity.resolve();
    final root = await AppPaths.documents();
    final dir = Directory('${root.path}/${DiagnosticConfig.diagDirName}');
    if (!await dir.exists()) await dir.create(recursive: true);
    _dir = dir;
    _initialized = true;

    record(
      level: DiagLevel.info,
      event: 'app.start',
      message: 'diagnostic log initialized, build=${_identity.buildId}',
    );
    if (runCleanup) await cleanupIfDue(force: true);
    await flush();
  }

  /// 记录一条事件。**永不阻塞调用方**。
  void record({
    required DiagLevel level,
    required String event,
    required String message,
    String component = 'app',
    String? tag,
    String? traceId,
    String? requestId,
    String? channelId,
    String? sessionId,
    String? messageId,
    Object? error,
    StackTrace? stack,
  }) {
    if (level == DiagLevel.debug) return; // debug 不进结构化流

    final now = DateTime.now();
    final dirty = DiagnosticRedactor.redact(message.replaceAll('\n', '\\n'));
    // 回合事件按设计是「每个 turn 一条」，且消息文本是常量；绝不能参与
    // 60 秒合并，否则第二个回合的 turn.started（user_message_id → request_id
    // 的唯一关联）会丢掉，巡检还会把正常回合误报成 turn.no_terminal。
    final lifecycle = event.startsWith('turn.') || event.startsWith('diag.');
    if (!lifecycle) {
      // 普通事件按 (event, message, 相关 ID) 合并：同一会话的重复告警仍合并，
      // 不同 request 的同类错误互不吞掉。
      final key = '$event|${dirty.hashCode}|${requestId ?? ''}|'
          '${messageId ?? ''}|${channelId ?? ''}';
      final bucket = _dedupe[key];
      if (bucket != null &&
          now.difference(bucket.firstAt) < DiagnosticConfig.dedupeWindow) {
        bucket.count += 1;
        return;
      }
      _dedupe[key] = _DedupeBucket(firstAt: now);
      if (_dedupe.length > 256) _pruneDedupe(now);
    }

    final entry = DiagnosticEvent.now(
      level: level,
      event: event,
      message: message,
      component: component,
      tag: tag,
      traceId: traceId,
      requestId: requestId,
      channelId: channelId,
      sessionId: sessionId,
      messageId: messageId,
      deviceId: _identity.deviceId,
      buildId: _identity.buildId,
      error: error,
      stack: stack,
      at: now,
    );

    if (_queue.length >= DiagnosticConfig.queueCapacity) {
      // 丢最旧保最新：错误现场比历史 info 值钱。
      _queue.removeAt(0);
      _dropped += 1;
    }
    _queue.add(entry);

    if (!DiagnosticConfig.delayedFlushEnabled) {
      // widget test：不注册 Timer、不排微任务，只留在内存队列里；
      // 测试需要落盘时显式调用 flush()。避免改变既有用例的异步时序。
      return;
    }
    if (_queue.length >= DiagnosticConfig.flushBatchSize) {
      _flushTimer?.cancel();
      _flushTimer = null;
      Timer.run(() => unawaited(flush()));
    } else {
      _flushTimer ??= Timer(DiagnosticConfig.flushInterval, () {
        _flushTimer = null;
        unawaited(flush());
      });
    }
  }

  void _pruneDedupe(DateTime now) {
    _dedupe.removeWhere((_, b) =>
        now.difference(b.firstAt) >= DiagnosticConfig.dedupeWindow);
    // 窗口内就已经超过 256 种不同事件时，直接清一半，避免字典膨胀。
    if (_dedupe.length > 256) {
      final keys = _dedupe.keys.take(_dedupe.length ~/ 2).toList();
      for (final k in keys) {
        _dedupe.remove(k);
      }
    }
  }

  String _fileNameFor(DiagnosticEvent e) {
    final day = e.ts.length >= 10
        ? e.ts.substring(0, 10)
        : diagnosticUtcStamp().substring(0, 10);
    return e.isProblem ? 'diag_$day.jsonl' : 'diag_info_$day.jsonl';
  }

  /// 批量落盘。读取 / 出包 / 退出前必须调用，保证看到的是最新事件。
  /// 并发调用共用同一个 future：`await flush()` 必须是同步点，否则生命周期
  /// flush 与出包 flush 撞上时，后者会读到还没写完的文件。
  Future<void> flush() {
    final running = _flushInFlight;
    if (running != null) return running;
    final future = _flushOnce();
    _flushInFlight = future;
    return future.whenComplete(() => _flushInFlight = null);
  }

  Future<void> _flushOnce() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (_flushing) return;
    if (_queue.isEmpty && _dropped == 0 && !_hasUnemittedRepeats()) return;
    final dir = _dir;
    if (dir == null) {
      // 未初始化且确实有东西要写：保留队列并重排定时器，
      // initialize 末尾会立刻再 flush。没东西时直接返回，不留后台定时器。
      if (DiagnosticConfig.delayedFlushEnabled) {
        _flushTimer ??= Timer(DiagnosticConfig.flushInterval, () {
          _flushTimer = null;
          unawaited(flush());
        });
      }
      return;
    }

    _flushing = true;
    try {
      final batch = List<DiagnosticEvent>.from(_queue);
      _queue.clear();

      final extra = <DiagnosticEvent>[];
      _dedupe.forEach((key, b) {
        final delta = b.count - b.emitted;
        if (delta > 0) {
          extra.add(DiagnosticEvent.now(
            level: DiagLevel.warn,
            event: 'diag.event_repeat',
            message: '${key.split('|').first} repeated $delta times in 60s',
            deviceId: _identity.deviceId,
            buildId: _identity.buildId,
          ));
          b.emitted = b.count;
        }
      });
      if (_dropped > 0) {
        extra.add(DiagnosticEvent.now(
          level: DiagLevel.warn,
          event: 'diag.queue_overflow',
          message: '$_dropped diagnostic events dropped (queue full)',
          deviceId: _identity.deviceId,
          buildId: _identity.buildId,
        ));
        _dropped = 0;
      }

      final groups = <String, List<DiagnosticEvent>>{};
      for (final e in [...batch, ...extra]) {
        groups.putIfAbsent(_fileNameFor(e), () => <DiagnosticEvent>[]).add(e);
      }

      for (final entry in groups.entries) {
        final file = File('${dir.path}/${entry.key}');
        try {
          if (await file.exists() &&
              await file.length() > DiagnosticConfig.maxEventFileBytes) {
            final rotated = File('${dir.path}/${_rotatedName(entry.key)}');
            if (await rotated.exists()) await rotated.delete();
            await file.rename(rotated.path);
          }
          final payload = entry.value.map((e) => e.encode()).join('\n');
          await file.writeAsString('$payload\n', mode: FileMode.append);
        } catch (_) {
          // 写失败不能丢事件：整批放回队首，下一轮重试（队列仍有界）。
          _requeue(entry.value);
        }
      }
    } finally {
      _flushing = false;
      // 本次 await 写盘期间又进队列的事件必须再排一轮：进来时定时器已被
      // 取消，若不重排，「最后一次错误」会永远停在内存里。
      if (_queue.isNotEmpty || _dropped > 0 || _hasUnemittedRepeats()) {
        _scheduleFlush();
      }
    }
  }

  void _requeue(List<DiagnosticEvent> failed) {
    if (failed.isEmpty) return;
    final room = DiagnosticConfig.queueCapacity - _queue.length;
    if (room <= 0) {
      _dropped += failed.length;
      return;
    }
    final keep = failed.length > room
        ? failed.sublist(failed.length - room) // 保最新的
        : failed;
    _queue.insertAll(0, keep);
  }

  void _scheduleFlush() {
    if (!DiagnosticConfig.delayedFlushEnabled) return;
    _flushTimer ??= Timer(DiagnosticConfig.flushInterval, () {
      _flushTimer = null;
      unawaited(flush());
    });
  }

  String _rotatedName(String name) {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    return name.replaceAll('.jsonl', '.$stamp.jsonl');
  }

  bool _hasUnemittedRepeats() =>
      _dedupe.values.any((b) => b.count > b.emitted);

  static final RegExp _eventFilePattern =
      RegExp(r'^diag(?:_info)?_\d{4}-\d{2}-\d{2}(?:\.\d+)?\.jsonl$');

  /// 有效期内的结构化事件文件（旧→新），供出包使用。
  Future<List<File>> eventFiles({DateTime? now}) async {
    final dir = _dir;
    if (dir == null || !await dir.exists()) return const [];
    final ref = (now ?? DateTime.now()).toUtc();
    final out = <File>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (!_eventFilePattern.hasMatch(name)) continue;
      final day = DiagnosticRetention.dayFromName(name);
      if (day == null) continue;
      final isInfo = name.startsWith('diag_info_');
      final days = isInfo
          ? DiagnosticConfig.infoEventRetentionDays
          : DiagnosticConfig.problemEventRetentionDays;
      final cutoffDay = DateTime.utc(ref.year, ref.month, ref.day)
          .subtract(Duration(days: days));
      if (day.isBefore(cutoffDay)) continue;
      out.add(entity);
    }
    out.sort((a, b) => a.path.compareTo(b.path));
    return out;
  }

  /// 只在启动与用户主动出包时跑；24 小时内最多一次。
  Future<RetentionResult?> cleanupIfDue({bool force = false}) async {
    final now = DateTime.now();
    if (!force &&
        _lastCleanup != null &&
        now.difference(_lastCleanup!) < DiagnosticConfig.cleanupMinInterval) {
      return null;
    }
    _lastCleanup = now;
    return cleanup();
  }

  Future<RetentionResult> cleanup({bool dryRun = false}) async {
    final dir = _dir;
    if (dir == null) {
      return const RetentionResult(deleted: [], deletedBytes: 0, kept: []);
    }
    final now = DateTime.now().toUtc();
    final today = diagnosticUtcStamp(now).substring(0, 10);
    final protected = <String>{
      'diag_$today.jsonl',
      'diag_info_$today.jsonl',
    };

    final result = await DiagnosticRetention.apply(
      dir: dir,
      groups: [
        RetentionGroup(RegExp(r'^diag_info_'),
            DiagnosticConfig.infoEventRetentionDays),
        RetentionGroup(RegExp(r'^findings_'), 30),
        RetentionGroup(RegExp(r'^diag_'),
            DiagnosticConfig.problemEventRetentionDays),
      ],
      maxTotalBytes: DiagnosticConfig.maxEventDirBytes,
      protectedNames: protected,
      now: now,
      dryRun: dryRun,
    );

    // 出包临时产物：7 天 + 只留最近 3 个。
    try {
      final tmp = Directory((await getTemporaryDirectory()).path);
      if (await tmp.exists()) {
        final newest = <File>[];
        await for (final entity in tmp.list(followLinks: false)) {
          if (entity is File &&
              entity.uri.pathSegments.last
                  .startsWith(DiagnosticConfig.bundlePrefix) &&
              entity.path.endsWith('.zip')) {
            newest.add(entity);
          }
        }
        newest.sort((a, b) =>
            b.statSync().modified.compareTo(a.statSync().modified));
        final keep = <String>{};
        for (final f in newest.take(DiagnosticConfig.keepRecentBundles)) {
          final age = now.difference(f.statSync().modified.toUtc());
          // 「只留最近 3 个」不能保护已经过期的包，否则 7 天保留期形同虚设。
          if (age <= const Duration(days: DiagnosticConfig.bundleRetentionDays)) {
            keep.add(f.uri.pathSegments.last);
          }
        }
        await DiagnosticRetention.apply(
          dir: tmp,
          groups: [
            RetentionGroup(
              RegExp(r'^shepaw-diag-.*\.zip$'),
              DiagnosticConfig.bundleRetentionDays,
            ),
          ],
          maxTotalBytes:
              DiagnosticConfig.maxBundleBytes * DiagnosticConfig.keepRecentBundles,
          protectedNames: keep,
          now: now,
          dryRun: dryRun,
        );
      }
    } catch (_) {}

    if (!dryRun && result.hasChanges) {
      record(
        level: DiagLevel.warn,
        event: 'diag.retention',
        message: 'deleted ${result.deleted.length} diag files, '
            '${result.deletedBytes} bytes',
      );
    }
    return result;
  }

  /// 测试用：清掉定时器与内存状态。
  Future<void> resetForTesting() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    await flush();
    _queue.clear();
    _dedupe.clear();
    _dropped = 0;
    _flushing = false;
    _flushInFlight = null;
    _initialized = false;
    _dir = null;
    _lastCleanup = null;
    _identity = DiagnosticIdentity.fallback;
  }
}

class _DedupeBucket {
  final DateTime firstAt;
  int count = 1;
  // 首条本身已作为正常事件写出，只有「额外重复」才需要汇总成
  // diag.event_repeat；否则每次 flush 都会误报 "repeated 1 times"。
  int emitted = 1;

  _DedupeBucket({required this.firstAt});
}

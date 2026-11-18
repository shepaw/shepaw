import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'app_paths.dart';
import 'package:intl/intl.dart';
import 'diagnostic_config.dart';
import 'diagnostic_event.dart';
import 'diagnostic_log_service.dart';
import 'log_file_parser.dart';

/// 日志级别
enum LogLevel {
  debug,
  info,
  warning,
  error,
}

extension LogLevelSeverity on LogLevel {
  /// Higher means more severe. Used for "this level and above" filters.
  int get severity {
    switch (this) {
      case LogLevel.debug:
        return 0;
      case LogLevel.info:
        return 1;
      case LogLevel.warning:
        return 2;
      case LogLevel.error:
        return 3;
    }
  }
}

/// 本地日志服务
///
/// P1: 日志记录和监控
class LoggerService extends ChangeNotifier {
  static final LoggerService _instance = LoggerService._internal();
  factory LoggerService() => _instance;
  LoggerService._internal();

  File? _logFile;
  bool _initialized = false;
  bool _logDirVerified = false;
  final List<LogEntry> _memoryLogs = [];
  static const int _maxMemoryLogs = 1000;
  static const int _maxLogFileSizeMB = 10;
  static const int _maxDiskEntries = 2000;

  Timer? _notifyTimer;
  Timer? _writeTimer;
  final List<String> _pendingLines = <String>[];
  bool _writing = false;
  Future<void>? _flushInFlight;
  int _pendingGeneration = 0;
  List<LogEntry>? _diskCache;
  DateTime? _diskCacheTime;

  /// Debug is console-only in debug builds; release/profile skip it entirely
  /// (no memory, no disk). Info and above always record.
  static bool recordsLevel(LogLevel level, {bool? debugMode}) {
    final debug = debugMode ?? kDebugMode;
    return level != LogLevel.debug || debug;
  }

  /// 初始化日志服务
  Future<void> initialize() async {
    if (_initialized) return;

    try {
      final dir = await AppPaths.documents();
      final logDir = Directory('${dir.path}/logs');
      if (!await logDir.exists()) {
        await logDir.create(recursive: true);
      }

      final dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
      _logFile = File('${logDir.path}/app_$dateStr.log');

      // 检查文件大小，如果超过限制则轮转
      if (await _logFile!.exists()) {
        final fileSize = await _logFile!.length();
        if (fileSize > _maxLogFileSizeMB * 1024 * 1024) {
          await _rotateLogFile();
        }
      }

      _initialized = true;
      // 有效期清理：启动只跑一次，绝不在写路径上扫目录。
      await clearOldLogs();
      info('LoggerService initialized', tag: 'Logger');
    } catch (e) {
      // Logger itself failed — fall back to print as last resort
      if (kDebugMode) print('Failed to initialize logger: $e');
    }
  }

  /// 轮转日志文件
  Future<void> _rotateLogFile() async {
    if (_logFile == null) return;

    try {
      final timestamp = DateFormat('yyyy-MM-dd_HH-mm-ss').format(DateTime.now());
      final newPath = '${_logFile!.path}.$timestamp.old';
      await _logFile!.rename(newPath);
      _logFile = File(_logFile!.path);
    } catch (e) {
      if (kDebugMode) print('Failed to rotate log file: $e');
    }
  }

  /// 写入日志
  Future<void> _writeLog(LogLevel level, String message, {String? tag, dynamic error, StackTrace? stackTrace}) async {
    if (!recordsLevel(level)) return;

    final timestamp = DateFormat('yyyy-MM-dd HH:mm:ss.SSS').format(DateTime.now());
    final levelStr = level.toString().split('.').last.toUpperCase();
    final tagStr = tag != null ? ' [$tag]' : '';

    var logMessage = '[$timestamp] [$levelStr]$tagStr $message';

    if (error != null) {
      logMessage += '\nError: $error';
    }

    if (stackTrace != null) {
      logMessage += '\nStackTrace: $stackTrace';
    }

    // 添加到内存日志
    _memoryLogs.add(LogEntry(
      timestamp: DateTime.now(),
      level: level,
      message: message,
      tag: tag,
      error: error?.toString(),
      stackTrace: stackTrace?.toString(),
    ));

    // 保持内存日志数量限制
    if (_memoryLogs.length > _maxMemoryLogs) {
      _memoryLogs.removeAt(0);
    }

    _scheduleNotify();

    // debug 构建同时打控制台；release 只写文件（且不含 debug 级）
    if (kDebugMode) {
      print(logMessage);
    }

    // warn/error 同时进结构化诊断流：只入内存队列，不做文件 I/O。
    if (level == LogLevel.warning || level == LogLevel.error) {
      DiagnosticLogService.instance.record(
        level: level == LogLevel.error
            ? DiagLevel.error
            : DiagLevel.warn,
        event: _diagnosticEventName(level, tag),
        message: message,
        tag: tag,
        error: error,
        stack: stackTrace,
      );
    }

    // 文本日志改批量写：调用方不再每条 open/append/close。
    _enqueueLine(logMessage);
  }

  String _diagnosticEventName(LogLevel level, String? tag) {
    final suffix = (tag ?? 'general')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    return 'app.${level == LogLevel.error ? 'error' : 'warn'}.$suffix';
  }

  void _enqueueLine(String line) {
    _pendingLines.add(line);
    if (!DiagnosticConfig.delayedFlushEnabled) {
      // widget test 里既不注册 Timer 也不排微任务：避免 pending Timer 断言，
      // 也避免额外的异步 I/O 改变用例时序。读取 / 导出 / 出包前会显式 flush()。
      return;
    }
    if (_pendingLines.length >= DiagnosticConfig.flushBatchSize) {
      _writeTimer?.cancel();
      _writeTimer = null;
      Timer.run(() => unawaited(_flushLines()));
    } else {
      _writeTimer ??= Timer(DiagnosticConfig.flushInterval, () {
        _writeTimer = null;
        unawaited(_flushLines());
      });
    }
  }

  /// 真正的写盘入口，并发调用共用同一个 future。所有定时器路径都调这里，
  /// 这样 `await flush()` 一定会等到正在进行的写盘结束。
  Future<void> _flushLines() {
    final running = _flushInFlight;
    if (running != null) return running;
    final future = _flushLinesOnce();
    _flushInFlight = future;
    return future.whenComplete(() {
      if (identical(_flushInFlight, future)) _flushInFlight = null;
    });
  }

  Future<void> _flushLinesOnce() async {
    _writeTimer?.cancel();
    _writeTimer = null;
    if (_writing || _pendingLines.isEmpty) return;
    final file = _logFile;
    if (!_initialized || file == null) {
      // 未就绪：保留队列并重排定时器，否则取消后这批可能永远不落盘。
      // 测试环境不注册定时器，避免 widget test 的 pending Timer 断言。
      if (DiagnosticConfig.delayedFlushEnabled) {
        _writeTimer ??= Timer(DiagnosticConfig.flushInterval, () {
          _writeTimer = null;
          unawaited(_flushLines());
        });
      }
      return;
    }

    _writing = true;
    try {
      if (!_logDirVerified) {
        final logDir = file.parent;
        if (!await logDir.exists()) await logDir.create(recursive: true);
        _logDirVerified = true;
      }
      final batch = List<String>.from(_pendingLines);
      final generation = _pendingGeneration;
      await file.writeAsString('${batch.join('\n')}\n', mode: FileMode.append);
      // 只在写成功后移除；await 期间新进的行留在队列里，下一批再写。
      // clearAllLogs / resetForTesting 会换代，换代后队列里已全是新行，
      // 不能再按 batch.length 把新行误删。
      if (_pendingGeneration == generation && _pendingLines.length >= batch.length) {
        _pendingLines.removeRange(0, batch.length);
      }
      if (await file.length() > _maxLogFileSizeMB * 1024 * 1024) {
        await _rotateLogFile();
      }
    } catch (e) {
      if (kDebugMode) print('Failed to write log to file: $e');
    } finally {
      _writing = false;
      // 写盘期间新进的行 / 写失败留下的行必须再排一轮：进来时定时器已被
      // 取消，若不重排，最后几条日志会永远停在内存里。
      if (_pendingLines.isNotEmpty &&
          DiagnosticConfig.delayedFlushEnabled) {
        _writeTimer ??= Timer(DiagnosticConfig.flushInterval, () {
          _writeTimer = null;
          unawaited(_flushLines());
        });
      }
    }
  }

  /// 读取 / 导出 / 出包前调用，保证看到最新一批日志。
  Future<void> flush() => _flushLines();

  void _scheduleNotify() {
    _notifyTimer?.cancel();
    _notifyTimer = Timer(const Duration(milliseconds: 200), notifyListeners);
  }

  /// Debug 日志
  void debug(String message, {String? tag}) {
    _writeLog(LogLevel.debug, message, tag: tag);
  }

  /// Info 日志
  void info(String message, {String? tag}) {
    _writeLog(LogLevel.info, message, tag: tag);
  }

  /// Warning 日志
  void warning(String message, {String? tag, dynamic error}) {
    _writeLog(LogLevel.warning, message, tag: tag, error: error);
  }

  /// Error 日志
  void error(String message, {String? tag, dynamic error, StackTrace? stackTrace}) {
    _writeLog(LogLevel.error, message, tag: tag, error: error, stackTrace: stackTrace);
  }

  /// 获取内存中的日志
  List<LogEntry> getMemoryLogs({LogLevel? level, String? tag}) {
    var logs = _memoryLogs.where((_) => true);
    if (level != null) {
      logs = logs.where((log) => log.level == level);
    }
    if (tag != null) {
      logs = logs.where((log) => log.tag == tag);
    }
    return logs.toList();
  }

  /// 读取磁盘日志（含子窗口场景：内存为空时仍能看到主进程写入的文件）。
  Future<List<LogEntry>> readPersistedLogs({int maxEntries = _maxDiskEntries}) async {
    await flush();
    final cached = _diskCache;
    final cachedAt = _diskCacheTime;
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < const Duration(seconds: 2)) {
      return cached;
    }
    try {
      final logDir = await _resolveLogDir();
      if (logDir == null || !await logDir.exists()) return const [];

      final files = await logDir.list().toList();
      final logFiles = files
          .whereType<File>()
          .where((f) => f.path.contains('.log'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

      final entries = <LogEntry>[];
      for (final file in logFiles) {
        try {
          entries.addAll(LogFileParser.parse(await file.readAsString()));
        } catch (e) {
          if (kDebugMode) print('Failed to read log file ${file.path}: $e');
        }
      }

      final result = entries.length <= maxEntries
          ? entries
          : entries.sublist(entries.length - maxEntries);
      _diskCache = result;
      _diskCacheTime = DateTime.now();
      return result;
    } catch (e) {
      if (kDebugMode) print('Failed to read persisted logs: $e');
      return const [];
    }
  }

  /// 内存 + 磁盘合并后的完整视图（新→旧）。
  Future<List<LogEntry>> getDisplayLogs() async {
    final disk = await readPersistedLogs();
    return LogCatalog.mergeNewestFirst(_memoryLogs, disk);
  }

  Future<Directory?> _resolveLogDir() async {
    if (_logFile != null) return _logFile!.parent;
    try {
      final dir = await AppPaths.documents();
      return Directory('${dir.path}/logs');
    } catch (_) {
      return null;
    }
  }

  /// 获取所有已使用的 tag 列表
  List<String> getUsedTags() {
    return _memoryLogs
        .where((log) => log.tag != null)
        .map((log) => log.tag!)
        .toSet()
        .toList()
      ..sort();
  }

  /// Tags from a log snapshot (memory or merged disk).
  static List<String> tagsOf(Iterable<LogEntry> logs) {
    return logs
        .where((log) => log.tag != null)
        .map((log) => log.tag!)
        .toSet()
        .toList()
      ..sort();
  }

  /// 测试用：清掉定时器与进程内状态，让每个用例从干净的目录开始。
  Future<void> resetForTesting() async {
    _pendingGeneration++;
    _writeTimer?.cancel();
    _writeTimer = null;
    _notifyTimer?.cancel();
    _notifyTimer = null;
    _pendingLines.clear();
    _memoryLogs.clear();
    _diskCache = null;
    _diskCacheTime = null;
    _writing = false;
    _flushInFlight = null;
    _initialized = false;
    _logFile = null;
    _logDirVerified = false;
  }

  /// 获取日志文件路径
  String? getLogFilePath() => _logFile?.path;

  /// 清除超过有效期的文本日志，并按目录总量上限从最旧开始删。
  ///
  /// 只在 LoggerService.initialize 与用户主动出包时调用，绝不在写路径上扫目录。
  Future<RetentionResult> clearOldLogs({
    int daysToKeep = DiagnosticConfig.textLogRetentionDays,
    bool dryRun = false,
  }) async {
    final dir = await _resolveLogDir();
    if (dir == null || !await dir.exists()) {
      return const RetentionResult(deleted: [], deletedBytes: 0, kept: []);
    }
    final active = _logFile?.uri.pathSegments.last ?? '';
    return DiagnosticRetention.apply(
      dir: dir,
      groups: [RetentionGroup(RegExp(r'^app_.*\.log'), daysToKeep)],
      maxTotalBytes: DiagnosticConfig.maxTextLogDirBytes,
      protectedNames: active.isEmpty ? const {} : {active},
      now: DateTime.now().toUtc(),
      dryRun: dryRun,
    );
  }

  /// 出包用：有效期内的文本日志文件（新→旧）。
  Future<List<File>> logFilesForBundle({
    int days = DiagnosticConfig.textLogRetentionDays,
  }) async {
    await flush();
    final dir = await _resolveLogDir();
    if (dir == null || !await dir.exists()) return const [];
    final now = DateTime.now().toUtc();
    final cutoffDay = DateTime.utc(now.year, now.month, now.day)
        .subtract(Duration(days: days));
    final out = <File>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (!RegExp(r'^app_.*\.log').hasMatch(name)) continue;
      final day = DiagnosticRetention.dayFromName(name);
      if (day == null || day.isBefore(cutoffDay)) continue;
      out.add(entity);
    }
    out.sort((a, b) => b.path.compareTo(a.path));
    return out;
  }

  /// 清空内存日志与当前日志文件，供查看器「清除」使用。
  Future<void> clearAllLogs() async {
    await flush();
    _pendingGeneration++;
    _writeTimer?.cancel();
    _writeTimer = null;
    _pendingLines.clear();
    _memoryLogs.clear();
    _diskCache = null;
    _diskCacheTime = null;
    try {
      final logDir = await _resolveLogDir();
      if (logDir != null && await logDir.exists()) {
        final files = await logDir.list().toList();
        for (final entity in files) {
          if (entity is File && entity.path.contains('.log')) {
            try {
              await entity.delete();
            } catch (e) {
              if (kDebugMode) print('Failed to delete log file ${entity.path}: $e');
            }
          }
        }
      }
      if (_logFile != null) {
        await _logFile!.writeAsString('');
      }
    } catch (e) {
      if (kDebugMode) print('Failed to clear all logs: $e');
    }
    notifyListeners();
  }

  /// 导出日志
  Future<String?> exportLogs() async {
    await flush();
    if (_logFile == null) return null;

    try {
      final tempDir = await getTemporaryDirectory();
      final exportFile = File('${tempDir.path}/logs_export_${DateTime.now().millisecondsSinceEpoch}.txt');

      // 读取所有日志文件
      final logDir = _logFile!.parent;
      final files = await logDir.list().toList();
      final logFiles = files.whereType<File>().where((f) => f.path.contains('.log')).toList();

      // 按时间排序
      logFiles.sort((a, b) => a.path.compareTo(b.path));

      // 合并所有日志
      final buffer = StringBuffer();
      for (final file in logFiles) {
        buffer.writeln('\n========== ${file.path} ==========\n');
        buffer.writeln(await file.readAsString());
      }

      await exportFile.writeAsString(buffer.toString());
      return exportFile.path;
    } catch (e) {
      error('Failed to export logs', tag: 'Logger', error: e);
      return null;
    }
  }
}

/// 日志条目
class LogEntry {
  final DateTime timestamp;
  final LogLevel level;
  final String message;
  final String? tag;
  final String? error;
  final String? stackTrace;

  LogEntry({
    required this.timestamp,
    required this.level,
    required this.message,
    this.tag,
    this.error,
    this.stackTrace,
  });

  String get levelString => level.toString().split('.').last.toUpperCase();

  String get timeString {
    final now = DateTime.now();
    final sameDay = timestamp.year == now.year &&
        timestamp.month == now.month &&
        timestamp.day == now.day;
    if (sameDay) {
      return DateFormat('HH:mm:ss.SSS').format(timestamp);
    }
    return DateFormat('MM-dd HH:mm:ss').format(timestamp);
  }

  bool get hasDetails =>
      (error != null && error!.isNotEmpty) ||
      (stackTrace != null && stackTrace!.isNotEmpty);

  String get dedupeKey {
    final ms = timestamp.millisecondsSinceEpoch ~/ 10;
    return '$ms|${level.name}|${tag ?? ''}|$message';
  }

  String get copyText {
    final buffer = StringBuffer();
    final tagLabel = tag != null ? ' [$tag]' : '';
    buffer.write('[${DateFormat('yyyy-MM-dd HH:mm:ss.SSS').format(timestamp)}] [$levelString]$tagLabel $message');
    if (error != null && error!.isNotEmpty) {
      buffer.write('\nError: $error');
    }
    if (stackTrace != null && stackTrace!.isNotEmpty) {
      buffer.write('\nStackTrace: $stackTrace');
    }
    return buffer.toString();
  }
}

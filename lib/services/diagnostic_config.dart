import 'dart:io';

/// 诊断体系的所有上限与有效期集中在这里，方便按设备档位调整。
///
/// 设计目标：日志永不成为性能负担，也永不无限增长。写路径上不做目录扫描、
/// 不做 stat、不读版本号；清理只在服务初始化与用户主动出包时跑。
class DiagnosticConfig {
  DiagnosticConfig._();

  static const int schemaVersion = 1;

  // ---- 有效期 ----
  static const int textLogRetentionDays = 14;
  static const int infoEventRetentionDays = 14;
  static const int problemEventRetentionDays = 90;
  static const int bundleRetentionDays = 7;
  static const int keepRecentBundles = 3;

  // ---- 体积上限 ----
  static const int maxTextLogDirBytes = 64 * 1024 * 1024;
  static const int maxEventDirBytes = 32 * 1024 * 1024;
  static const int maxEventFileBytes = 4 * 1024 * 1024;
  static const int maxBundleBytes = 16 * 1024 * 1024;

  // ---- 写路径 ----
  static const int queueCapacity = 512;
  static const int flushBatchSize = 64;
  static const Duration flushInterval = Duration(seconds: 2);
  static const Duration dedupeWindow = Duration(seconds: 60);
  static const Duration cleanupMinInterval = Duration(hours: 24);
  static const Duration bundleTimeout = Duration(seconds: 15);

  // ---- 单条记录裁剪 ----
  static const int maxMessageChars = 2048;
  static const int maxErrorChars = 4096;
  static const int maxStackChars = 8192;

  // ---- 主动巡检（第 2 期，全部是一次性命令，无常驻定时器）----
  static const int scanWindowMins = 24 * 60;
  static const int scanFindingsLimit = 20;
  static const double scanSpikeFactor = 3.0;
  static const int scanSpikeMinSamples = 5;
  static const int scanStallMins = 5;
  static const int scanReconnectWindowMins = 10;
  static const int scanReconnectThreshold = 6;
  static const int scanFlutterClusterThreshold = 3;
  static const int scanBaselineDays = 7;
  static const int scanKnownIssueDays = 90;
  static const int scanSnapshotMaxBytes = 256 * 1024;
  static const Duration scanSnapshotTimeout = Duration(seconds: 4);
  // 单次巡检最多读多少字节：历史上 App 日志目录到过 315 MB，不设上限的话
  // 巡检本身就会变成新的性能负担。优先读最新文件，读满即停。
  static const int scanMaxEventBytes = 8 * 1024 * 1024;
  static const int scanMaxLogBytes = 8 * 1024 * 1024;

  static const String diagDirName = 'diag';
  static const String bundlePrefix = 'shepaw-diag-';

  static bool? _flutterTest;

  /// `flutter test` 会断言测试结束后没有 pending Timer。批量刷盘的 2 秒
  /// 定时器在 widget test 里会踩这个断言，所以测试环境不注册定时器、
  /// 也不额外排异步任务，事件只留在内存队列里（读取 / 导出 / 出包前本来
  /// 就会显式 flush）。生产环境仍是定时器批量写。
  static bool get delayedFlushEnabled {
    final cached = _flutterTest;
    if (cached != null) return !cached;
    try {
      _flutterTest = Platform.environment['FLUTTER_TEST'] == 'true';
    } catch (_) {
      _flutterTest = false;
    }
    return !_flutterTest!;
  }
}

/// 一组文件的保留天数；按 [pattern] 顺序匹配，先命中者生效。
class RetentionGroup {
  final RegExp pattern;
  final int days;
  const RetentionGroup(this.pattern, this.days);
}

class RetentionResult {
  final List<String> deleted;
  final int deletedBytes;
  final List<String> kept;

  const RetentionResult({
    required this.deleted,
    required this.deletedBytes,
    required this.kept,
  });

  bool get hasChanges => deleted.isNotEmpty;
}

/// 通用保留期执行器：按文件名里的日期 + 文件 mtime 双重判定，
/// 再按目录总量上限从最旧开始删。当前正在写的文件由 [protectedNames] 保护。
class DiagnosticRetention {
  DiagnosticRetention._();

  static final RegExp _dateInName =
      RegExp(r'(\d{4})-(\d{2})-(\d{2})');

  static DateTime? dayFromName(String name) {
    final m = _dateInName.firstMatch(name);
    if (m == null) return null;
    final y = int.tryParse(m.group(1)!);
    final mo = int.tryParse(m.group(2)!);
    final d = int.tryParse(m.group(3)!);
    if (y == null || mo == null || d == null) return null;
    try {
      return DateTime.utc(y, mo, d);
    } catch (_) {
      return null;
    }
  }

  static Future<RetentionResult> apply({
    required Directory dir,
    required List<RetentionGroup> groups,
    required int maxTotalBytes,
    required Set<String> protectedNames,
    required DateTime now,
    bool dryRun = false,
  }) async {
    if (!await dir.exists()) {
      return const RetentionResult(deleted: [], deletedBytes: 0, kept: []);
    }

    final candidates = <_Candidate>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      RetentionGroup? group;
      for (final g in groups) {
        if (g.pattern.hasMatch(name)) {
          group = g;
          break;
        }
      }
      if (group == null) continue; // 不认识的文件一律不动
      final day = dayFromName(name);
      int size;
      DateTime modified;
      try {
        final stat = await entity.stat();
        size = stat.size;
        modified = stat.modified.toUtc();
      } catch (_) {
        continue;
      }
      candidates.add(_Candidate(
        file: entity,
        name: name,
        day: day,
        modified: modified,
        size: size,
        days: group.days,
      ));
    }

    final deleted = <String>[];
    var deletedBytes = 0;
    final survivors = <_Candidate>[];

    for (final c in candidates) {
      if (protectedNames.contains(c.name)) {
        survivors.add(c);
        continue;
      }
      final cutoff = now.toUtc().subtract(Duration(days: c.days));
      final cutoffDay = DateTime.utc(cutoff.year, cutoff.month, cutoff.day);
      final byName = c.day != null && c.day!.isBefore(cutoffDay);
      // mtime 也必须按整天比：now-Nd 带时分，会把恰好第 N 天、当天凌晨
      // 写入的文件提前最多 24 小时删掉。
      final modifiedDay = DateTime.utc(
          c.modified.year, c.modified.month, c.modified.day);
      final byMtime = modifiedDay.isBefore(cutoffDay);
      if (byName || byMtime) {
        deleted.add(c.name);
        deletedBytes += c.size;
        if (!dryRun) {
          try {
            await c.file.delete();
          } catch (_) {
            // 删不掉就留着，下一轮再试；不能因为清理失败影响业务。
            deleted.removeLast();
            deletedBytes -= c.size;
            survivors.add(c);
          }
        }
      } else {
        survivors.add(c);
      }
    }

    // 总量上限：从最旧开始删，永远不删今天正在写的文件。
    var total = survivors.fold<int>(0, (sum, c) => sum + c.size);
    if (total > maxTotalBytes) {
      survivors.sort((a, b) {
        final ad = a.day ?? a.modified;
        final bd = b.day ?? b.modified;
        final cmp = ad.compareTo(bd);
        return cmp != 0 ? cmp : a.name.compareTo(b.name);
      });
      final remaining = <_Candidate>[];
      for (final c in survivors) {
        if (total <= maxTotalBytes || protectedNames.contains(c.name)) {
          remaining.add(c);
          continue;
        }
        deleted.add(c.name);
        deletedBytes += c.size;
        total -= c.size;
        if (!dryRun) {
          try {
            await c.file.delete();
          } catch (_) {
            deleted.removeLast();
            deletedBytes -= c.size;
            total += c.size;
            remaining.add(c);
          }
        }
      }
      survivors
        ..clear()
        ..addAll(remaining);
    }

    return RetentionResult(
      deleted: deleted,
      deletedBytes: deletedBytes,
      kept: survivors.map((c) => c.name).toList(),
    );
  }
}

class _Candidate {
  final File file;
  final String name;
  final DateTime? day;
  final DateTime modified;
  final int size;
  final int days;

  const _Candidate({
    required this.file,
    required this.name,
    required this.day,
    required this.modified,
    required this.size,
    required this.days,
  });
}

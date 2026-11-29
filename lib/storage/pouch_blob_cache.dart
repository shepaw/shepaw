/// 按 `sha256` 命名的本地 LRU 磁盘缓存（RFC §6.5）。
///
/// 布局：`<root>/blobs/<前2位hex>/<64位sha256>`。
/// - 只存不可变内容寻址字节，无一致性冲突；
/// - 读取时校验 sha256 并刷新文件 mtime 作为 LRU 访问时间戳；
/// - 写入后若总占用超过 [maxBytes]，自动按 mtime 从旧到新淘汰直至回落到预算以内；
/// - 单个条目大于 [maxBytes] 时直接跳过缓存，避免把整盘热缓存清空。
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;

final RegExp _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');

class PouchBlobCache {
  PouchBlobCache({
    required this.rootDir,
    this.maxBytes = defaultMaxBytes,
    this.verifyOnRead = true,
    this.tempFileTtl = const Duration(hours: 1),
  });

  /// 默认 256 MiB 磁盘缓存上限。
  static const int defaultMaxBytes = 256 * 1024 * 1024;

  final Directory rootDir;
  final int maxBytes;
  final bool verifyOnRead;
  final Duration tempFileTtl;
  int? _estimatedBytes;

  Directory get blobsDir => Directory(p.join(rootDir.path, 'blobs'));

  static bool isValidSha256(String sha256) =>
      _sha256Pattern.hasMatch(sha256.toLowerCase());

  File? _fileFor(String sha256) {
    final norm = sha256.trim().toLowerCase();
    if (!isValidSha256(norm)) return null;
    return File(p.join(blobsDir.path, norm.substring(0, 2), norm));
  }

  /// 读取已缓存的字节；不存在或校验失败时返回 null（损坏文件自动清理）。
  Future<Uint8List?> get(String sha256) async {
    final norm = sha256.trim().toLowerCase();
    final file = _fileFor(norm);
    if (file == null || !await file.exists()) return null;
    try {
      final bytes = await file.readAsBytes();
      if (verifyOnRead) {
        final actual = crypto.sha256.convert(bytes).toString();
        if (actual != norm) {
          await _deleteQuietly(file);
          return null;
        }
      }
      // 刷新 mtime 标记最近访问，供 LRU 淘汰使用。
      try {
        await file.setLastModified(DateTime.now());
      } catch (_) {}
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// 写入缓存（原子 temp + rename），返回实际 sha256。
  Future<String> put(Uint8List bytes, {String? expectedSha256}) async {
    final actual = crypto.sha256.convert(bytes).toString();
    if (expectedSha256 != null &&
        expectedSha256.trim().isNotEmpty &&
        expectedSha256.trim().toLowerCase() != actual) {
      throw ArgumentError(
        'blob sha256 mismatch: expected=$expectedSha256 actual=$actual',
      );
    }
    if (maxBytes <= 0 || bytes.length > maxBytes) {
      return actual;
    }
    final target = _fileFor(actual)!;
    if (!await target.parent.exists()) {
      await target.parent.create(recursive: true);
    }
    if (await target.exists()) {
      try {
        await target.setLastModified(DateTime.now());
      } catch (_) {}
      return actual;
    }
    final tmp = File(
      '${target.path}.tmp.${DateTime.now().microsecondsSinceEpoch}',
    );
    await tmp.writeAsBytes(bytes, flush: false);
    var installed = false;
    try {
      await tmp.rename(target.path);
      installed = true;
    } catch (_) {
      await _deleteQuietly(tmp);
    }
    if (!installed) {
      _estimatedBytes = null;
      await evictIfNeeded();
      return actual;
    }
    final estimated = _estimatedBytes;
    if (estimated == null || estimated + bytes.length > maxBytes) {
      await evictIfNeeded();
    } else {
      _estimatedBytes = estimated + bytes.length;
    }
    return actual;
  }

  /// 是否已缓存该 sha256。
  Future<bool> contains(String sha256) async {
    final file = _fileFor(sha256);
    if (file == null) return false;
    return file.exists();
  }

  /// 当前缓存总字节数与条目数。
  Future<({int bytes, int count})> stats() async {
    if (!await blobsDir.exists()) return (bytes: 0, count: 0);
    var totalBytes = 0;
    var count = 0;
    await for (final entity
        in blobsDir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!isValidSha256(name)) continue;
      try {
        final st = await entity.stat();
        totalBytes += st.size;
        count++;
      } catch (_) {}
    }
    _estimatedBytes = totalBytes;
    return (bytes: totalBytes, count: count);
  }

  /// 按 LRU 顺序淘汰超限缓存，返回被淘汰的文件数。
  Future<int> evictIfNeeded() async {
    if (!await blobsDir.exists()) return 0;
    final items = <({File file, int size, DateTime mtime})>[];
    var total = 0;
    await for (final entity
        in blobsDir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!isValidSha256(name)) {
        // 只清理已经过期的临时文件；并发 put 可能正往刚创建的 .tmp 写。
        if (name.contains('.tmp.')) {
          try {
            final stat = await entity.stat();
            if (DateTime.now().difference(stat.modified) > tempFileTtl) {
              await _deleteQuietly(entity);
            }
          } catch (_) {}
        }
        continue;
      }
      try {
        final st = await entity.stat();
        items.add((file: entity, size: st.size, mtime: st.modified));
        total += st.size;
      } catch (_) {}
    }
    _estimatedBytes = total;
    if (total <= maxBytes) return 0;
    items.sort((a, b) {
      final byTime = a.mtime.compareTo(b.mtime);
      if (byTime != 0) return byTime;
      return a.file.path.compareTo(b.file.path);
    });
    var removed = 0;
    for (final item in items) {
      if (total <= maxBytes) break;
      await _deleteQuietly(item.file);
      total -= item.size;
      removed++;
    }
    _estimatedBytes = total;
    return removed;
  }

  /// 清空全部本地 blob 缓存。
  Future<void> clear() async {
    if (await blobsDir.exists()) {
      await blobsDir.delete(recursive: true);
    }
    _estimatedBytes = null;
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}

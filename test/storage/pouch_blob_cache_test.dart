import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shepaw/storage/pouch_blob_cache.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('pouch-blob-cache-');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('put / get 命中并按 sha256 落盘', () async {
    final cache = PouchBlobCache(rootDir: tempDir, maxBytes: 1024);
    final payload = Uint8List.fromList(List<int>.generate(64, (i) => i));
    final hash = await cache.put(payload);

    expect(hash, crypto.sha256.convert(payload).toString());
    expect(await cache.contains(hash), isTrue);
    expect(await cache.get(hash), equals(payload));
    final st = await cache.stats();
    expect(st.count, 1);
    expect(st.bytes, 64);
  });

  test('磁盘文件损坏时 get 返回 null 并自动清理', () async {
    final cache = PouchBlobCache(rootDir: tempDir, maxBytes: 1024);
    final payload = Uint8List.fromList([1, 2, 3, 4, 5]);
    final hash = await cache.put(payload);

    final file = File(p.join(cache.blobsDir.path, hash.substring(0, 2), hash));
    await file.writeAsBytes([9, 9, 9]);

    expect(await cache.get(hash), isNull);
    expect(await file.exists(), isFalse);
  });

  test('超过 maxBytes 时按 LRU 淘汰最久未用的 blob', () async {
    final cache = PouchBlobCache(rootDir: tempDir, maxBytes: 120);
    final a = Uint8List.fromList(List<int>.filled(50, 1));
    final b = Uint8List.fromList(List<int>.filled(50, 2));
    final c = Uint8List.fromList(List<int>.filled(50, 3));

    final hashA = await cache.put(a);
    final fileA =
        File(p.join(cache.blobsDir.path, hashA.substring(0, 2), hashA));
    await fileA.setLastModified(DateTime.now().subtract(const Duration(minutes: 5)));

    final hashB = await cache.put(b);
    final fileB =
        File(p.join(cache.blobsDir.path, hashB.substring(0, 2), hashB));
    await fileB.setLastModified(DateTime.now().subtract(const Duration(minutes: 3)));

    // 访问 A 刷新其 LRU 时间戳，使 B 成为最旧条目
    expect(await cache.get(hashA), equals(a));

    // 写入 C (50 + 50 + 50 = 150 > 120)，应优先淘汰 B，保留 A 和 C
    final hashC = await cache.put(c);

    expect(await cache.contains(hashB), isFalse);
    expect(await cache.contains(hashA), isTrue);
    expect(await cache.contains(hashC), isTrue);
    final st = await cache.stats();
    expect(st.bytes, 100);
    expect(st.count, 2);
  });

  test('淘汰扫描不会删除并发写入中的新 .tmp 文件', () async {
    final cache = PouchBlobCache(
      rootDir: tempDir,
      maxBytes: 1024,
      tempFileTtl: const Duration(minutes: 10),
    );
    await cache.blobsDir.create(recursive: true);
    final active = File(p.join(cache.blobsDir.path, 'active.tmp.123'));
    final stale = File(p.join(cache.blobsDir.path, 'stale.tmp.122'));
    await active.writeAsBytes([1, 2, 3]);
    await stale.writeAsBytes([4, 5, 6]);
    await stale.setLastModified(
      DateTime.now().subtract(const Duration(hours: 1)),
    );

    await cache.evictIfNeeded();

    expect(await active.exists(), isTrue);
    expect(await stale.exists(), isFalse);
  });
}

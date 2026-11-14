import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/storage/host_attachment_thumb_cache.dart';
import 'package:shepaw/storage/store_file_visual.dart';

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('shepaw_thumb_cache_test');
  });

  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  const uri = 'pouch://pouch-1/agent:a1:session:s1/attachments/a.jpg';
  const device = 'aaaaaaaaaaaaaaaa';
  const space = 'runtime';
  const path = 'a1/c1/attachments/a.jpg';

  HostAttachmentThumbCache cacheWith(
    Future<void> Function(String uri, File dest) copy,
  ) =>
      HostAttachmentThumbCache(copyTo: copy);

  test('pulls host bytes into the local cache and reuses them', () async {
    var calls = 0;
    final cache = cacheWith((_, dest) async {
      calls++;
      await dest.writeAsBytes([1, 2, 3]);
    });
    final first = await cache.materialize(
      uri: uri,
      deviceId: device,
      space: space,
      path: path,
      sizeBytes: 3,
      storeRoot: tmp.path,
    );
    expect(first, isNotNull);
    expect(await first!.readAsBytes(), [1, 2, 3]);
    expect(first.path.contains('.cache/$device/$space'), isTrue);

    final second = await cache.materialize(
      uri: uri,
      deviceId: device,
      space: space,
      path: path,
      sizeBytes: 3,
      storeRoot: tmp.path,
    );
    expect(second!.path, first.path);
    expect(calls, 1);
  });

  test('skips non-pouch, oversized and empty-target requests', () async {
    var calls = 0;
    final cache = cacheWith((_, dest) async {
      calls++;
      await dest.writeAsBytes([1]);
    });
    for (final bad in <String?>[
      null,
      'https://example.com/a.jpg',
      'file:///tmp/a.jpg',
    ]) {
      expect(
        await cache.materialize(
          uri: bad,
          deviceId: device,
          space: space,
          path: path,
          sizeBytes: 1,
          storeRoot: tmp.path,
        ),
        isNull,
      );
    }
    expect(
      await cache.materialize(
        uri: uri,
        deviceId: device,
        space: space,
        path: path,
        sizeBytes: StoreFileVisual.maxThumbnailSourceBytes + 1,
        storeRoot: tmp.path,
      ),
      isNull,
    );
    expect(
      await cache.materialize(
        uri: uri,
        deviceId: '',
        space: space,
        path: path,
        sizeBytes: 1,
        storeRoot: tmp.path,
      ),
      isNull,
    );
    expect(calls, 0);
  });

  test('a failed or empty read leaves no half file behind', () async {
    final failing = cacheWith((_, __) async => throw StateError('offline'));
    expect(
      await failing.materialize(
        uri: uri,
        deviceId: device,
        space: space,
        path: path,
        sizeBytes: 10,
        storeRoot: tmp.path,
      ),
      isNull,
    );

    final empty = cacheWith((_, dest) async => dest.writeAsBytes([]));
    expect(
      await empty.materialize(
        uri: uri,
        deviceId: device,
        space: space,
        path: path,
        sizeBytes: 10,
        storeRoot: tmp.path,
      ),
      isNull,
    );
    expect(
      Directory(tmp.path)
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.part') || f.path.endsWith('a.jpg')),
      isEmpty,
    );
  });
}

import 'dart:io';

import 'package:path/path.dart' as p;

import 'store_file_visual.dart';
import 'store_protocol.dart';
import 'store_uri_reader.dart';

typedef PouchCopyTo = Future<void> Function(String uri, File dest);

/// 储物袋缩略图用的本机镜像。
///
/// 附件字节可能只在主机那只 v3 袋子里（`pouch://<pouch_id>/<scope>/…`），
/// 本机 v2 store 没有副本。这里按地址拉一份落到 `.cache/<device>/<space>/`，
/// 和远端读取的既有缓存目录保持一致；同一地址只拉一次。
///
/// [copyTo] 可注入，便于在不连 hub 的用例里验证行为。
class HostAttachmentThumbCache {
  const HostAttachmentThumbCache({this.copyTo});

  final PouchCopyTo? copyTo;

  Future<File?> materialize({
    required String? uri,
    required String deviceId,
    required String space,
    required String path,
    required int sizeBytes,
    required String storeRoot,
  }) async {
    if (uri == null || uri.isEmpty || !isPouchUri(uri)) return null;
    if (deviceId.isEmpty || path.isEmpty || storeRoot.isEmpty) return null;
    // 本来也不会画缩略图，别为了一个类型图标把整份大文件拉下来。
    if (sizeBytes > StoreFileVisual.maxThumbnailSourceBytes) return null;

    final segments = path.split('/').where((s) => s.isNotEmpty);
    final cached = File(p.normalize(p.joinAll([
      storeRoot,
      '.cache',
      deviceId,
      space,
      ...segments,
    ])));
    if (await cached.exists() && await cached.length() > 0) {
      final cachedSize = await cached.length();
      // 同一路径被覆盖（大小变了）时不能用旧缓存；deviceId 用 pouchId，
      // 换一只袋子也自然落到另一份缓存，不会串到别家的字节。
      if (sizeBytes <= 0 || cachedSize == sizeBytes) return cached;
    }

    final copy = copyTo ?? StoreUriReader.instance.copyTo;
    final tmp = File('${cached.path}.part');
    try {
      await cached.parent.create(recursive: true);
      await copy(uri, tmp);
      if (await tmp.length() == 0) {
        await tmp.delete();
        return null;
      }
      await tmp.rename(cached.path);
    } catch (_) {
      // 袋子读失败（离线 / 跨袋 / ACL）只退回类型图标，不留下半份文件。
      if (await tmp.exists()) await tmp.delete();
      return null;
    }
    return cached;
  }
}

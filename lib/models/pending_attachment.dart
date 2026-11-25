import 'dart:io';
import 'package:uuid/uuid.dart';
import 'package:path/path.dart' as path;

import '../storage/store_uri_reader.dart';
import 'store_attachment_ref.dart';

enum PendingAttachmentType { image, file }

class PendingAttachment {
  final String id;
  final File file;
  final String fileName;
  final int fileSize;
  final PendingAttachmentType type;
  final bool isFromClipboard;

  /// 非空时表示来自储物袋引用，发送时不复制。
  final StoreAttachmentRef? storeRef;

  PendingAttachment({
    required this.id,
    required this.file,
    required this.fileName,
    required this.fileSize,
    required this.type,
    this.isFromClipboard = false,
    this.storeRef,
  });

  bool get isStoreReference => storeRef != null;

  static const _imageExtensions = {
    '.jpg',
    '.jpeg',
    '.png',
    '.gif',
    '.bmp',
    '.webp',
  };

  static PendingAttachmentType inferType(String filePath) {
    final ext = path.extension(filePath).toLowerCase();
    return _imageExtensions.contains(ext)
        ? PendingAttachmentType.image
        : PendingAttachmentType.file;
  }

  static Future<PendingAttachment> fromFile(
    File file, {
    bool isFromClipboard = false,
  }) async {
    final fileName = path.basename(file.path);
    final fileSize = await file.length();
    final type = inferType(file.path);

    // 缩略图按显示尺寸从文件解码，不在这里把原图整份读进内存。
    // 否则一次多选几张大图，每张的完整字节都会留在队列里。
    return PendingAttachment(
      id: const Uuid().v4(),
      file: file,
      fileName: fileName,
      fileSize: fileSize,
      type: type,
      isFromClipboard: isFromClipboard,
    );
  }

  static Future<PendingAttachment?> fromStoreRef(StoreAttachmentRef ref) async {
    final file = await ref.resolveLocalFile() ?? await _materialize(ref);
    if (file == null) return null;

    final type = inferType(ref.displayName);

    return PendingAttachment(
      id: const Uuid().v4(),
      file: file,
      fileName: ref.displayName,
      fileSize: ref.sizeBytes,
      type: type,
      storeRef: ref,
    );
  }

  /// 主机袋子里的文件不在本机目录。落到临时文件，输入框和发送才能读到字节。
  static Future<File?> _materialize(StoreAttachmentRef ref) async {
    try {
      final dir = await Directory.systemTemp.createTemp('shepaw_pouch_att');
      final base = path.basename(ref.displayName.trim());
      final cleaned = base.replaceAll(RegExp(r'[\\/:\0]+'), '_');
      final dest =
          File(path.join(dir.path, cleaned.isEmpty ? 'file' : cleaned));
      await StoreUriReader.instance.copyTo(ref.storeUri, dest);
      return dest;
    } catch (_) {
      return null;
    }
  }

  static String formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}

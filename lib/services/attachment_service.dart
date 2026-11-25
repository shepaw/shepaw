import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as path;
import 'local_database_service.dart';
import 'local_file_storage_service.dart';
import 'logger_service.dart';
import '../models/client_device_info.dart';
import '../models/message.dart';
import '../models/attachment_data.dart';
import '../models/store_attachment_ref.dart';
import '../peer/services/peer_attachment_placement.dart';
import '../storage/attachment_store_writer.dart';
import '../storage/runtime_mirror_service.dart';
import '../storage/runtime_paths.dart';
import 'messaging/host_attachment_sync.dart';
import 'messaging/message_implicit_prompt.dart';
import 'package:uuid/uuid.dart';
import '../storage/store_protocol.dart';
import '../storage/store_uri_reader.dart';

/// 附件服务：聊天附件经 store 写入
/// `runtime/<owner>/<channel>/attachments/<hash>`，消息 metadata 存 `pouch_uri`。
/// 旧 `files/chat/<hash>` URI 仍可读。
class AttachmentService {
  final LocalDatabaseService _database;
  final ImagePicker _imagePicker = ImagePicker();
  final _uuid = const Uuid();

  AttachmentService(this._database);

  /// 消息 metadata 里的 v3 袋子地址（过渡期与 `pouch_uri` 双写）。
  ///
  /// 只给本地读路径与后续切换用：不上 wire（`toPeerRefJson` 会剥掉），
  /// 也不进隐式提示——主机自己会把附件收进自己的袋子。
  static const scopedUriMetaKey = 'pouch_uri_scoped';

  /// 便捷静态入口（widget 层无注入场景）。
  static AttachmentService get shared =>
      AttachmentService(LocalDatabaseService());

  /// 静态解析附件文件（`pouch_uri` → 本机 [File]）。
  static Future<File?> resolveFile(Map<String, dynamic>? metadata) {
    if (metadata == null) return Future.value(null);
    return shared.resolveAttachmentFile(metadata);
  }

  /// 消息气泡展示用：先认老消息的 `metadata['path']` 相对路径，再解析
  /// `pouch_uri` / `pouch_uri_scoped`。两种图片气泡共用，别各自只实现一半——
  /// 之前多图网格只认 `path`，而 `saveAttachment` 只写 `pouch_uri`，于是
  /// 连发图片全部落成灰色裂图框。
  static Future<File?> resolveMessageFile(
      Map<String, dynamic>? metadata) async {
    if (metadata == null) return null;
    // 主机签发的引用优先：地址落在正确的 v3 分区，各端登录同一只袋子都能
    // 读；`metadata['pouch_uri']` 是发送端本机 v2 缓存，只有那一台有字节。
    for (final ref in hostAttachmentRefs(metadata['attachments'])) {
      final uri = ref['pouch_uri'] as String? ?? '';
      if (uri.isEmpty) continue;
      final file = await resolveFile(<String, dynamic>{'pouch_uri': uri});
      if (file != null) return file;
    }
    final relativePath = metadata['path'] as String?;
    if (relativePath != null && relativePath.isNotEmpty) {
      try {
        final fullPath =
            await LocalFileStorageService().getFullPath(relativePath);
        final file = File(fullPath);
        if (await file.exists()) return file;
      } catch (_) {}
    }
    return resolveFile(metadata);
  }

  /// 从消息 metadata 提取 `pouch://` 引用。
  ///
  /// 优先显式 `pouch_uri`；兼容旧消息只把 `pouch://` 放在 `source_url`
  /// （Agent 产物 `ui.fileMessage` 链路）的情况。非 store 引用返回 null。
  static String? storeUriOf(Map<String, dynamic>? metadata) {
    if (metadata == null) return null;
    final explicit = metadata['pouch_uri'] as String?;
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final url = metadata['source_url'] as String?;
    if (url != null && isPouchUri(url)) return url;
    return null;
  }

  // ────────────────────────────── 附件 store 读写 ──

  /// 解析 runtime owner：群聊 → groupFamilyId / channelId；单聊 → agentId。
  /// 群绑定成员 DM 走 sourceGroupChannelId，避免附件落到成员自己的 runtime。
  Future<String> _resolveRuntimeOwner({
    required String agentId,
    required String channelId,
    String? channelType,
    String? parentGroupId,
  }) async {
    var type = channelType?.trim();
    var parent = parentGroupId?.trim();
    String? sourceGroup;
    try {
      final ch = await _database.getChannelById(channelId);
      if (ch != null) {
        if (type == null || type.isEmpty) type = ch.type;
        if (type == 'group' && (parent == null || parent.isEmpty)) {
          parent = ch.groupFamilyId;
        }
        sourceGroup = ch.sourceGroupChannelId;
      }
    } catch (_) {
      /* fail-open：回退 agentId */
    }
    return RuntimePaths.resolveOwnerId(
      agentId: agentId,
      channelId: channelId,
      channelType: type,
      parentGroupId: parent,
      sourceGroupChannelId: sourceGroup,
    );
  }

  /// 附件内容写入 runtime attachments（hash 去重），返回 store URI。
  ///
  /// [deviceId] 非空时写入该 device 目录（peer 缓存与宿主 URI 对齐）。
  Future<String> _storeAttachmentBytes(
    Uint8List bytes, {
    required String ownerId,
    required String channelId,
    String? deviceId,
  }) =>
      AttachmentStoreWriter.storeBytes(
        bytes,
        ownerId: ownerId,
        channelId: channelId,
        deviceId: deviceId,
      );

  /// Peer 隧道：落点与宿主 `runtime/<A>/<peer__…>/` 一致；本机 DM 用本地 owner/channel。
  Future<({String ownerId, String channelId, String? deviceId})>
      _resolveStoreTarget({
    required String agentId,
    required String channelId,
    String? channelType,
    String? parentGroupId,
  }) async {
    try {
      final agent = await _database.getRemoteAgentById(agentId);
      if (agent != null) {
        final peer = await resolvePeerAttachmentPlacement(
          agent: agent,
          localChannelId: channelId,
        );
        if (peer != null) {
          return (
            ownerId: peer.ownerId,
            channelId: peer.channelId,
            deviceId: peer.deviceId,
          );
        }
      }
    } catch (_) {
      /* fall through to local */
    }
    final ownerId = await _resolveRuntimeOwner(
      agentId: agentId,
      channelId: channelId,
      channelType: channelType,
      parentGroupId: parentGroupId,
    );
    return (ownerId: ownerId, channelId: channelId, deviceId: null);
  }

  static void _putStoreUriMetadata(
    Map<String, dynamic> target,
    String storeUri,
  ) {
    final hint = MessageImplicitPrompt.renderStoreReadHint([storeUri]);
    MessageImplicitPrompt.putInMetadata(
      target,
      hint: hint,
      uris: [storeUri],
    );
  }

  // 不再由 App 额外往 v3 袋子写一份镜像：主机在 `pouch_file_*` / `agent_file_*`
  // 上传时已经把附件写进正确的分区，并把签发的地址放进
  // `metadata.attachments` 广播给各端。App 再写一份只会多出一个落点不同的
  // 副本（还可能出现同一张图在袋子里两份、渲染各读一份）。本机 v2 `runtime`
  // 副本只作乐观气泡和离线缓存。旧消息里已有的 `pouch_uri_scoped` 仍兼容读。

  /// 解析附件文件（消息气泡展示用）。
  ///
  /// 先认本机 v2 缓存；三段式 v3 地址（主机签发或旧镜像）物化到本机缓存；
  /// 旧消息双写的 `pouch_uri_scoped` 只作最后兜底。
  Future<File?> resolveAttachmentFile(Map<String, dynamic> metadata) async {
    final storeUri = storeUriOf(metadata);
    if (storeUri == null || storeUri.isEmpty) return null;
    if (PouchV2Uri.tryParse(storeUri) != null) {
      return _materializeScoped(storeUri);
    }
    final file = await StoreAttachmentRef.fileFromStoreUri(storeUri);
    if (file != null) return file;
    final scoped = (metadata[scopedUriMetaKey] as String?)?.trim() ?? '';
    return scoped.isEmpty ? null : _materializeScoped(scoped);
  }

  /// 把袋子里的文件落到本机 temp 缓存（同一地址复用同一份）。
  Future<File?> _materializeScoped(String storeUri) async {
    try {
      final dir = Directory(
        path.join(Directory.systemTemp.path, 'shepaw_scoped_att'),
      );
      await dir.create(recursive: true);
      final digest = crypto.sha256.convert(utf8.encode(storeUri)).toString();
      final dest = File(path.join(dir.path, digest));
      if (await dest.exists() && await dest.length() > 0) return dest;
      // 先写临时文件再改名：写到一半被中断/两个气泡同时物化时，缓存里
      // 不会留下半份文件被下次直接复用。
      final tmp = File('${dest.path}.part');
      try {
        await StoreUriReader.instance.copyTo(storeUri, tmp);
        if (await tmp.length() == 0) {
          await tmp.delete();
          return null;
        }
        await tmp.rename(dest.path);
      } catch (_) {
        if (await tmp.exists()) await tmp.delete();
        rethrow;
      }
      return dest;
    } catch (e) {
      LoggerService().error(
        'Scoped attachment materialize failed: $storeUri',
        tag: 'Attachment',
        error: e,
      );
      return null;
    }
  }

  /// 选择图片
  Future<File?> pickImage({ImageSource source = ImageSource.gallery}) async {
    try {
      final XFile? image = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1920,
        maxHeight: 1080,
        imageQuality: 85,
      );

      if (image == null) return null;

      return File(image.path);
    } catch (e) {
      LoggerService().error('Error picking image', tag: 'Attachment', error: e);
      rethrow;
    }
  }

  /// 选择一个或多个文件。用户取消时返回空列表。
  Future<List<File>> pickFiles() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: true,
        withReadStream: false,
      );

      if (result == null || result.files.isEmpty) return const [];

      final files = <File>[];
      var skipped = 0;
      for (final picked in result.files) {
        final filePath = picked.path;
        if (filePath == null || filePath.isEmpty) {
          skipped++;
          continue;
        }
        files.add(File(filePath));
      }
      // 用户确实选了文件，但一个本地路径都没有：不能当成取消。
      if (files.isEmpty) {
        throw StateError(
          'Picked ${result.files.length} file(s) but none had a local path',
        );
      }
      if (skipped > 0) {
        LoggerService().warning(
          'pickFiles skipped $skipped file(s) without a local path',
          tag: 'Attachment',
        );
      }
      return files;
    } catch (e) {
      LoggerService().error('Error picking file', tag: 'Attachment', error: e);
      rethrow;
    }
  }

  /// 保存附件并创建消息。
  ///
  /// [storeUri] 非空时引用储物袋已有文件，不复制；否则写入
  /// `runtime/<owner>/<channel>/attachments/<hash>`。
  /// [channelType] / [parentGroupId] 用于群聊 runtime owner 解析。
  Future<Message?> saveAttachment({
    required File file,
    String? storeUri,
    String? displayName,
    required String channelId,
    required String userId,
    required String userName,
    required String agentId,
    String? channelType,
    String? parentGroupId,
  }) async {
    try {
      if (!await file.exists()) return null;

      final name = displayName ?? path.basename(file.path);
      final fileType = _getFileType(name);
      final fileSize = await file.length();
      final target = await _resolveStoreTarget(
        agentId: agentId,
        channelId: channelId,
        channelType: channelType,
        parentGroupId: parentGroupId,
      );

      final String resolvedUri;
      if (storeUri != null && storeUri.isNotEmpty) {
        resolvedUri = storeUri;
      } else {
        final bytes = await file.readAsBytes();
        resolvedUri = await _storeAttachmentBytes(
          bytes,
          ownerId: target.ownerId,
          channelId: target.channelId,
          deviceId: target.deviceId,
        );
      }

      final attachmentData = ClientDeviceInfo.stampMetadata({
        'pouch_uri': resolvedUri,
        'name': name,
        'type': fileType,
        'size': fileSize,
      });
      _putStoreUriMetadata(attachmentData, resolvedUri);

      MessageType messageType;
      if (fileType == 'image') {
        messageType = MessageType.image;
      } else if (fileType == 'audio') {
        messageType = MessageType.audio;
      } else {
        messageType = MessageType.file;
      }

      final messageId = _uuid.v4();
      final now = DateTime.now();

      final message = Message(
        id: messageId,
        channelId: channelId,
        from: MessageFrom(
          id: userId,
          type: 'user',
          name: userName,
        ),
        type: messageType,
        content: _createAttachmentContent(attachmentData),
        timestampMs: now.millisecondsSinceEpoch,
        metadata: attachmentData,
      );

      // 保存到数据库
      await _database.createMessage(
        id: messageId,
        channelId: channelId,
        senderId: userId,
        senderType: 'user',
        senderName: userName,
        content: message.content,
        messageType: message.type.toString().split('.').last,
        metadata: attachmentData,
      );

      RuntimeMirrorService.instance.scheduleSessionMirror(
        ownerId: target.ownerId,
        channelId: target.channelId,
        deviceId: target.deviceId,
        messagesChannelId: channelId,
      );

      return message;
    } catch (e) {
      LoggerService()
          .error('Error saving attachment', tag: 'Attachment', error: e);
      return null;
    }
  }

  /// 保存语音消息
  Future<Message?> saveVoiceMessage({
    required String filePath,
    required int durationMs,
    required List<double> waveform,
    required String channelId,
    required String userId,
    required String userName,
    required String agentId,
    String? channelType,
    String? parentGroupId,
  }) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return null;

      final target = await _resolveStoreTarget(
        agentId: agentId,
        channelId: channelId,
        channelType: channelType,
        parentGroupId: parentGroupId,
      );
      final bytes = await file.readAsBytes();
      final storeUri = await _storeAttachmentBytes(
        bytes,
        ownerId: target.ownerId,
        channelId: target.channelId,
        deviceId: target.deviceId,
      );

      final metadata = ClientDeviceInfo.stampMetadata({
        'pouch_uri': storeUri,
        'name': path.basename(filePath),
        'type': 'audio',
        'size': bytes.length,
        'duration_ms': durationMs,
        'waveform': waveform,
      });
      _putStoreUriMetadata(metadata, storeUri);

      final durationSec = (durationMs / 1000).round();
      final content = 'Voice message (${durationSec}s)';

      final messageId = _uuid.v4();
      final now = DateTime.now();

      final message = Message(
        id: messageId,
        channelId: channelId,
        from: MessageFrom(
          id: userId,
          type: 'user',
          name: userName,
        ),
        type: MessageType.audio,
        content: content,
        timestampMs: now.millisecondsSinceEpoch,
        metadata: metadata,
      );

      await _database.createMessage(
        id: messageId,
        channelId: channelId,
        senderId: userId,
        senderType: 'user',
        senderName: userName,
        content: content,
        messageType: 'audio',
        metadata: metadata,
      );

      RuntimeMirrorService.instance.scheduleSessionMirror(
        ownerId: target.ownerId,
        channelId: target.channelId,
        deviceId: target.deviceId,
        messagesChannelId: channelId,
      );

      // 删除临时文件
      try {
        await file.delete();
      } catch (_) {}

      return message;
    } catch (e) {
      LoggerService()
          .error('Error saving voice message', tag: 'Attachment', error: e);
      return null;
    }
  }

  /// Build an [AttachmentData] from a saved attachment [Message].
  ///
  /// Reads the file bytes from local storage and constructs the data object
  /// that can be forwarded to an agent. Returns null if the file cannot be read
  /// or the message has no attachment metadata.
  Future<AttachmentData?> buildAttachmentData(Message message) async {
    try {
      final metadata = message.metadata;
      if (metadata == null) return null;

      final storeUri = metadata['pouch_uri'] as String?;
      if (storeUri == null || storeUri.isEmpty) return null;

      final file = await StoreAttachmentRef.fileFromStoreUri(storeUri);
      final Uint8List? bytes;
      final String fallbackName;
      if (file != null) {
        bytes = await file.readAsBytes();
        fallbackName = path.basename(file.path);
      } else {
        // 文件在主机袋子上，本机目录没有这份副本。
        bytes = await _readAttachmentBytes(storeUri, metadata);
        if (bytes == null) {
          LoggerService().error('Store attachment not found: $storeUri',
              tag: 'Attachment');
          return null;
        }
        fallbackName = metadata['name'] as String? ?? 'file';
      }

      final fileName = metadata['name'] as String? ?? fallbackName;
      final semanticType = metadata['type'] as String? ?? 'file';
      final sizeBytes = metadata['size'] as int? ?? bytes.length;
      final mimeType = _getMimeType(fileName, semanticType);

      // Collect extra metadata (e.g. duration_ms for audio, pouch_uri for pouch)
      Map<String, dynamic>? extra;
      void putExtra(String key, dynamic value) {
        extra ??= <String, dynamic>{};
        extra![key] = value;
      }

      if (metadata.containsKey('duration_ms')) {
        putExtra('duration_ms', metadata['duration_ms']);
      }
      putExtra('pouch_uri', storeUri);
      final scopedUri = metadata[scopedUriMetaKey];
      if (scopedUri is String && scopedUri.isNotEmpty) {
        putExtra(scopedUriMetaKey, scopedUri);
      }
      final implicit = MessageImplicitPrompt.fromMetadata(metadata);
      if (implicit != null) {
        putExtra(MessageImplicitPrompt.metaKey, implicit);
      }
      final listed = metadata[MessageImplicitPrompt.urisMetaKey];
      if (listed is List && listed.isNotEmpty) {
        putExtra(MessageImplicitPrompt.urisMetaKey, listed);
      }

      return AttachmentData(
        fileName: fileName,
        mimeType: mimeType,
        sizeBytes: sizeBytes,
        bytes: bytes,
        semanticType: semanticType,
        extraMetadata: extra,
      );
    } catch (e) {
      LoggerService()
          .error('Error building attachment data', tag: 'Attachment', error: e);
      return null;
    }
  }

  /// 按地址读字节：先读 `pouch_uri`，读不到再退回双写的 `pouch_uri_scoped`。
  Future<Uint8List?> _readAttachmentBytes(
    String storeUri,
    Map<String, dynamic> metadata,
  ) async {
    try {
      return await StoreUriReader.instance.read(storeUri);
    } catch (_) {
      final scoped = (metadata[scopedUriMetaKey] as String?)?.trim() ?? '';
      if (scoped.isEmpty || scoped == storeUri) return null;
      try {
        return await StoreUriReader.instance.read(scoped);
      } catch (_) {
        return null;
      }
    }
  }

  /// Infer MIME type from file name extension, with [semanticType] as fallback.
  String _getMimeType(String fileName, String semanticType) {
    final ext = path.extension(fileName).toLowerCase();
    const mimeMap = {
      '.jpg': 'image/jpeg',
      '.jpeg': 'image/jpeg',
      '.png': 'image/png',
      '.gif': 'image/gif',
      '.bmp': 'image/bmp',
      '.webp': 'image/webp',
      '.mp4': 'video/mp4',
      '.mov': 'video/quicktime',
      '.avi': 'video/x-msvideo',
      '.mkv': 'video/x-matroska',
      '.webm': 'video/webm',
      '.mp3': 'audio/mpeg',
      '.wav': 'audio/wav',
      '.m4a': 'audio/mp4',
      '.aac': 'audio/aac',
      '.ogg': 'audio/ogg',
      '.pdf': 'application/pdf',
      '.doc': 'application/msword',
      '.docx':
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      '.txt': 'text/plain',
      '.md': 'text/markdown',
    };
    if (mimeMap.containsKey(ext)) return mimeMap[ext]!;

    // Fallback based on semantic type
    return switch (semanticType) {
      'image' => 'image/png',
      'audio' => 'audio/mpeg',
      'video' => 'video/mp4',
      'document' => 'application/octet-stream',
      _ => 'application/octet-stream',
    };
  }

  /// 获取文件类型
  String _getFileType(String filePath) {
    final extension = path.extension(filePath).toLowerCase();

    final imageExtensions = ['.jpg', '.jpeg', '.png', '.gif', '.bmp', '.webp'];
    final videoExtensions = ['.mp4', '.mov', '.avi', '.mkv', '.webm'];
    final audioExtensions = ['.mp3', '.wav', '.m4a', '.aac', '.ogg'];
    final documentExtensions = ['.pdf', '.doc', '.docx', '.txt', '.md'];

    if (imageExtensions.contains(extension)) return 'image';
    if (videoExtensions.contains(extension)) return 'video';
    if (audioExtensions.contains(extension)) return 'audio';
    if (documentExtensions.contains(extension)) return 'document';

    return 'file';
  }

  /// 创建附件内容
  String _createAttachmentContent(Map<String, dynamic> attachmentData) {
    final fileName = attachmentData['name'] ?? 'Unknown file';
    final fileType = attachmentData['type'] ?? 'file';
    final fileSize = attachmentData['size'] ?? 0;
    final storeUri = attachmentData['pouch_uri'] as String?;

    // 格式化文件大小
    String formattedSize;
    if (fileSize < 1024) {
      formattedSize = '$fileSize B';
    } else if (fileSize < 1024 * 1024) {
      formattedSize = '${(fileSize / 1024).toStringAsFixed(1)} KB';
    } else {
      formattedSize = '${(fileSize / (1024 * 1024)).toStringAsFixed(1)} MB';
    }

    final String base;
    if (fileType == 'image') {
      base = '📷 Image: $fileName ($formattedSize)';
    } else if (fileType == 'video') {
      base = '🎥 Video: $fileName ($formattedSize)';
    } else if (fileType == 'audio') {
      base = '🎵 Audio: $fileName ($formattedSize)';
    } else {
      base = '📎 File: $fileName ($formattedSize)';
    }
    if (storeUri == null || storeUri.isEmpty) return base;
    return '$base\n[$fileName]($storeUri)';
  }

  /// 格式化文件大小
  static String formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024)
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}

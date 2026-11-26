import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';
import '../models/message.dart';
import '../models/remote_agent.dart';
import '../services/logger_service.dart';
import '../services/local_file_storage_service.dart';
import '../services/local_database_service.dart';
import '../services/attachment_service.dart';
import '../services/file_download_service.dart';
import '../services/store_open_service.dart';
import '../services/ws_file_transfer_service.dart';
import '../services/task/acp_task_contract.dart';
import '../services/chat_service.dart';
import '../services/peer_key_utils.dart';
import '../service_locator.dart' show acpServerOrNull;
import '../screens/image_viewer_screen.dart';

/// Displays image messages with three download states:
/// - **pending**: shows base64 thumbnail (or placeholder) with a download icon overlay
/// - **downloading**: shows thumbnail with a circular progress indicator
/// - **completed**: shows the full-res local image; tap opens the gallery viewer
class ImageMessageBubble extends StatefulWidget {
  final Message message;
  final bool isMyMessage;

  /// All image messages in the conversation, used for gallery navigation.
  final List<Message> allImageMessages;

  /// Index of this message within [allImageMessages].
  final int imageIndex;

  const ImageMessageBubble({
    Key? key,
    required this.message,
    required this.isMyMessage,
    this.allImageMessages = const [],
    this.imageIndex = 0,
  }) : super(key: key);

  @override
  State<ImageMessageBubble> createState() => _ImageMessageBubbleState();
}

class _ImageMessageBubbleState extends State<ImageMessageBubble> {
  /// One of 'pending', 'downloading', 'completed'.
  String _downloadStatus = 'completed';
  double _progress = 0.0;
  File? _imageFile;
  Uint8List? _thumbnailBytes;

  /// 附件地址可能是后台异步写回的（v3 双写、主机权威 URI），解析失败不能
  /// 永远停在转圈；metadata 变化时重新解析一次。
  int _loadGeneration = 0;
  bool _loadFailed = false;
  late String _signature;

  @override
  void initState() {
    super.initState();
    _signature = _currentSignature();
    _initState();
  }

  @override
  void didUpdateWidget(covariant ImageMessageBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _currentSignature();
    if (next != _signature) {
      _signature = next;
      _initState();
    }
  }

  String _currentSignature() {
    final meta = widget.message.metadata;
    return '${widget.message.id}|${meta?['pouch_uri']}|'
        '${meta?[AttachmentService.scopedUriMetaKey]}|${meta?['path']}|'
        '${meta?['download_status']}';
  }

  void _initState() {
    final meta = widget.message.metadata;
    _imageFile = null;
    _loadFailed = false;
    // Default to 'completed' for backward compat with existing messages
    _downloadStatus = meta?['download_status'] as String? ?? 'completed';
    // pouch:// 引用已在本机储物袋中，无需下载；本机缓存可解析则直接展示，
    // 否则保持 pending（点击走 StoreOpenService 预览）。
    if (_storeUri != null && _downloadStatus == 'pending') {
      _promoteStoreImageIfLocal();
    }

    // Decode thumbnail if available
    final thumbB64 = meta?['thumbnail_base64'] as String?;
    if (thumbB64 != null && thumbB64.isNotEmpty) {
      try {
        _thumbnailBytes = base64Decode(thumbB64);
      } catch (_) {}
    }

    if (_downloadStatus == 'completed') {
      _loadLocalImage();
    }
  }

  /// `pouch://` 引用：显式 `pouch_uri`，或旧消息 `source_url` 里的 pouch://。
  String? get _storeUri => AttachmentService.storeUriOf(widget.message.metadata);

  /// 本机储物袋缓存存在时把 pouch:// 图片升级为 completed 直接展示。
  Future<void> _promoteStoreImageIfLocal() async {
    try {
      final file = await AttachmentService.resolveMessageFile(widget.message.metadata);
      if (file != null && await file.exists()) {
        if (!mounted) return;
        setState(() {
          _downloadStatus = 'completed';
          _imageFile = file;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadLocalImage() async {
    final metadata = widget.message.metadata;
    final generation = ++_loadGeneration;
    try {
      // 老消息 `path` + 现行 `pouch_uri` 都要认。
      final file = await AttachmentService.resolveMessageFile(metadata);
      if (!mounted || generation != _loadGeneration) return;
      if (file != null && await file.exists()) {
        setState(() {
          _imageFile = file;
          _loadFailed = false;
        });
      } else {
        setState(() => _loadFailed = true);
      }
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() => _loadFailed = true);
    }
  }

  Future<void> _startDownload() async {
    final url = widget.message.metadata?['source_url'] as String?;
    final fileId = widget.message.metadata?['file_id'] as String?;
    final storeUri = _storeUri;
    // 只有袋子地址（没有 source_url / file_id）的附件也要能点开预览。
    if (storeUri == null &&
        (url == null || url.isEmpty) &&
        (fileId == null || fileId.isEmpty)) {
      return;
    }

    // pouch:// 引用已在本机储物袋中，无需下载；本机缓存可解析则直接展示，
    // 否则交给 StoreOpenService 预览/物化。
    if (storeUri != null) {
      final file = await AttachmentService.resolveMessageFile(widget.message.metadata);
      if (file != null && await file.exists()) {
        if (mounted) {
          setState(() {
            _downloadStatus = 'completed';
            _imageFile = file;
          });
        }
        return;
      }
      if (!mounted) return;
      await StoreOpenService.instance.openStoreUri(context, storeUri);
      return;
    }

    setState(() {
      _downloadStatus = 'downloading';
      _progress = 0.0;
    });

    try {
      String? relativePath;

      // 1. Try WebSocket binary transfer if file_id is available
      if (fileId != null && fileId.isNotEmpty) {
        final wsResult = await _tryWebSocketDownload(fileId);
        if (wsResult != null) {
          relativePath = wsResult.relativePath;
        }
      }

      // 2. Fall back to HTTP if WebSocket unavailable
      if (relativePath == null && url != null && url.isNotEmpty) {
        final httpResult = await FileDownloadService().downloadAndSave(
          url,
          fileName: widget.message.metadata?['name'] as String?,
          mimeType: widget.message.metadata?['type'] as String?,
          expectedSize: (widget.message.metadata?['size'] as num?)?.toInt(),
          onProgress: (received, total) {
            if (mounted && total != null && total > 0) {
              setState(() {
                _progress = received / total;
              });
            }
          },
        );
        relativePath = httpResult.relativePath;
      }

      if (relativePath == null) {
        throw Exception('No download method available');
      }

      if (!mounted) return;

      // Update message metadata in DB
      final existingMeta =
          Map<String, dynamic>.from(widget.message.metadata ?? {});
      existingMeta['path'] = relativePath;
      existingMeta['download_status'] = 'completed';

      await LocalDatabaseService().updateMessage(
        messageId: widget.message.id,
        content: widget.message.content,
        metadata: existingMeta,
      );

      // Also update in-memory metadata so subsequent taps work immediately
      widget.message.metadata?['path'] = relativePath;
      widget.message.metadata?['download_status'] = 'completed';

      // Load the downloaded file
      final fullPath =
          await LocalFileStorageService().getFullPath(relativePath);
      final file = File(fullPath);

      if (mounted) {
        setState(() {
          _downloadStatus = 'completed';
          _imageFile = file;
        });
      }
    } catch (e) {
      LoggerService().error('image download failed', tag: 'ImageBubble', error: e);
      if (mounted) {
        setState(() {
          _downloadStatus = 'pending';
          _progress = 0.0;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).chat_downloadFailed)),
        );
      }
    }
  }

  /// ACP 直连已退役，文件不再经 WS 拉取（见 docs/roadmap_host_authority.md）。
  Future<WsFileDownloadResult?> _tryWebSocketDownload(String fileId) async {
    return null;
  }

  Future<void> _openViewer() async {
    if (_imageFile == null) return;

    // Build gallery items from all image messages
    final galleryItems = <ImageGalleryItem>[];

    if (widget.allImageMessages.isNotEmpty) {
      for (final msg in widget.allImageMessages) {
        try {
          final file = await AttachmentService.resolveMessageFile(msg.metadata);
          if (file != null) {
            galleryItems.add(ImageGalleryItem(
              file: file,
              title: msg.metadata?['name'] as String?,
            ));
          }
        } catch (_) {
          // Skip images that can't be resolved
        }
      }
    }

    // Fallback: if gallery building failed, show single image
    if (galleryItems.isEmpty) {
      galleryItems.add(ImageGalleryItem(
        file: _imageFile!,
        title: widget.message.metadata?['name'] as String?,
      ));
    }

    // Determine actual index (may differ if some images failed to load)
    int actualIndex = widget.imageIndex.clamp(0, galleryItems.length - 1);

    if (!mounted) return;

    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        pageBuilder: (context, animation, secondaryAnimation) {
          return ImageViewerScreen(
            images: galleryItems,
            initialIndex: actualIndex,
            heroTagPrefix: 'chat_image',
          );
        },
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  static const BoxConstraints _imageConstraints = BoxConstraints(
    maxWidth: 220,
    maxHeight: 280,
  );

  /// Decode cache width only — setting both width and height forces a square
  /// bitmap and distorts non-square images.
  int get _cacheWidth {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return (_imageConstraints.maxWidth * dpr).round();
  }

  Widget _buildThumbnailOrPlaceholder() {
    if (_thumbnailBytes != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: _imageConstraints,
          child: Image.memory(
            _thumbnailBytes!,
            fit: BoxFit.contain,
            cacheWidth: _cacheWidth,
            errorBuilder: (context, error, stackTrace) {
              return _buildPlaceholder();
            },
          ),
        ),
      );
    }
    return _buildPlaceholder();
  }

  Widget _buildPlaceholder() {
    final name = widget.message.metadata?['name'] as String? ?? '';
    return Container(
      width: 180,
      height: 120,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.grey[300],
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.image, color: Colors.grey, size: 36),
          if (name.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, height: 1.2),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // State: completed with image file loaded
    if (_downloadStatus == 'completed' && _imageFile != null) {
      return GestureDetector(
        onTap: _openViewer,
        child: Hero(
          tag: 'chat_image_${widget.imageIndex}',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: _imageConstraints,
              child: Image.file(
                _imageFile!,
                fit: BoxFit.contain,
                // Only cacheWidth: Flutter preserves aspect ratio when height is omitted.
                cacheWidth: _cacheWidth,
                errorBuilder: (context, error, stackTrace) {
                  return const SizedBox(
                    width: 180,
                    height: 80,
                    child: Center(
                      child: Icon(Icons.broken_image, color: Colors.grey),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
    }

    // State: completed but file not loaded yet (loading from disk)
    if (_downloadStatus == 'completed' && _imageFile == null) {
      // 解析失败就别无限转圈：留一个可点的占位图，点开走袋子预览。
      if (_loadFailed) {
        return GestureDetector(
          onTap: _startDownload,
          child: _buildPlaceholder(),
        );
      }
      return const SizedBox(
        width: 180,
        height: 120,
        child: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    // State: downloading — thumbnail/placeholder + progress indicator
    if (_downloadStatus == 'downloading') {
      return Stack(
        alignment: Alignment.center,
        children: [
          _buildThumbnailOrPlaceholder(),
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.5),
              shape: BoxShape.circle,
            ),
            child: Padding(
              padding: const EdgeInsets.all(8.0),
              child: CircularProgressIndicator(
                value: _progress > 0 ? _progress : null,
                strokeWidth: 3,
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ),
          ),
        ],
      );
    }

    // State: pending — thumbnail/placeholder + download icon overlay
    return GestureDetector(
      onTap: _startDownload,
      child: Stack(
        alignment: Alignment.center,
        children: [
          _buildThumbnailOrPlaceholder(),
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.5),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.download_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
        ],
      ),
    );
  }
}

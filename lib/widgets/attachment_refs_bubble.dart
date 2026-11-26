import 'dart:io';

import 'package:flutter/material.dart';

import '../screens/image_viewer_screen.dart';
import '../services/attachment_service.dart';
import '../services/messaging/host_attachment_sync.dart';
import '../services/store_open_service.dart';

/// 渲染主机在 `metadata.attachments` 里回传的附件引用。
///
/// 主机现在把签发的 `pouch://` 地址随消息广播/历史回放带出来，别的设备
/// 才能看到别人发的图。地址指向主机袋子，读的时候走 `StoreUriReader` 的
/// v3 物化（配对设备会向主机发读帧，ACL 允许 PouchUser 读非 system 分区）。
class AttachmentRefsBubble extends StatefulWidget {
  const AttachmentRefsBubble({
    super.key,
    required this.attachments,
    this.isMyMessage = false,
  });

  final List<Map<String, dynamic>> attachments;
  final bool isMyMessage;

  @override
  State<AttachmentRefsBubble> createState() => _AttachmentRefsBubbleState();
}

class _AttachmentRefsBubbleState extends State<AttachmentRefsBubble> {
  static const double _thumbSize = 80.0;
  static const double _spacing = 4.0;

  List<File?> _files = const [];
  bool _loading = true;
  int _generation = 0;
  late String _signature;

  @override
  void initState() {
    super.initState();
    _signature = _currentSignature();
    _load();
  }

  @override
  void didUpdateWidget(covariant AttachmentRefsBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _currentSignature();
    if (next != _signature) {
      _signature = next;
      _load();
    }
  }

  String _currentSignature() => widget.attachments
      .map((ref) => '${ref['pouch_uri']}|${ref['file_name']}')
      .join('~');

  Future<void> _load() async {
    final generation = ++_generation;
    // initState 里 _loading 已是 true；只有地址变化后的重解析才回到加载态。
    if (mounted && !_loading) setState(() => _loading = true);
    final files = await Future.wait([
      for (final ref in widget.attachments)
        if (isImageAttachmentRef(ref))
          AttachmentService.resolveMessageFile(<String, dynamic>{
            'pouch_uri': ref['pouch_uri'],
          })
        else
          Future<File?>.value(null),
    ]);
    if (!mounted || generation != _generation) return;
    setState(() {
      _files = files;
      _loading = false;
    });
  }

  Future<void> _openGallery(int tappedIndex) async {
    final items = <ImageGalleryItem>[];
    for (var i = 0; i < widget.attachments.length; i++) {
      final file = i < _files.length ? _files[i] : null;
      if (file == null) continue;
      items.add(ImageGalleryItem(
        file: file,
        title: attachmentRefName(widget.attachments[i]),
      ));
    }
    if (items.isEmpty) {
      await _openUri(widget.attachments[tappedIndex]['pouch_uri'] as String);
      return;
    }
    final fileAtIndex =
        tappedIndex < _files.length ? _files[tappedIndex] : null;
    var initial = fileAtIndex == null
        ? 0
        : items.indexWhere((item) => item.file.path == fileAtIndex.path);
    if (initial < 0) initial = 0;
    if (!mounted) return;
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        pageBuilder: (context, animation, secondaryAnimation) =>
            ImageViewerScreen(
          images: items,
          initialIndex: initial,
          heroTagPrefix: 'chat_attachment',
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  Future<void> _openUri(String uri) async {
    if (!mounted) return;
    await StoreOpenService.instance.openStoreUri(context, uri);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const SizedBox(
        width: 160,
        height: 60,
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    return Wrap(
      spacing: _spacing,
      runSpacing: _spacing,
      children: [
        for (var i = 0; i < widget.attachments.length; i++)
          _buildTile(i),
      ],
    );
  }

  Widget _buildTile(int index) {
    final ref = widget.attachments[index];
    final uri = ref['pouch_uri'] as String;
    final name = attachmentRefName(ref);
    if (!isImageAttachmentRef(ref)) {
      return GestureDetector(
        onTap: () => _openUri(uri),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 220),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.attach_file, size: 16),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  name.isEmpty ? uri.split('/').last : name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final file = index < _files.length ? _files[index] : null;
    return GestureDetector(
      onTap: () => file != null ? _openGallery(index) : _openUri(uri),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: _thumbSize,
          height: _thumbSize,
          child: file != null
              ? Image.file(
                  file,
                  fit: BoxFit.cover,
                  cacheWidth:
                      (_thumbSize * MediaQuery.devicePixelRatioOf(context))
                          .round(),
                  errorBuilder: (context, error, stackTrace) =>
                      _imagePlaceholder(name),
                )
              : _imagePlaceholder(name),
        ),
      ),
    );
  }

  Widget _imagePlaceholder(String name) => Container(
        color: Colors.grey[300],
        alignment: Alignment.center,
        padding: const EdgeInsets.all(4),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.image, color: Colors.grey, size: 22),
            if (name.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 10, height: 1.1),
              ),
            ],
          ],
        ),
      );
}

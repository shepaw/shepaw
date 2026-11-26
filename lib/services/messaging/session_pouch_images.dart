import 'dart:convert';

import '../../models/message.dart';
import 'host_attachment_sync.dart';

/// 会话储物袋 `attachments/` 里的一个文件。
///
/// 手机发出的图片会先落到主机袋子。聊天消息如果没带上这份引用，
/// 别的设备只能在储物袋里看到文件，气泡里是空的。
class SessionPouchFile {
  const SessionPouchFile({
    required this.path,
    required this.size,
    required this.mtimeMs,
  });

  /// scope 内路径，例如 `attachments/shot.jpg`。
  final String path;
  final int size;
  final int mtimeMs;
}

/// 只存在于会话储物袋、还没有被任何聊天气泡引用的图片，补成一条本机气泡。
///
/// 只补图片。其它文件留在储物袋里，避免把产物、文档整批灌进对话。
/// 不落库。消息一旦带上同一路径、同名文件，或本机已经有一张同样大小的
/// 图片气泡，这里就不再补，避免发送端看到两遍。
const String pouchAttachmentMessagePrefix = 'pouchatt_';

List<Message> messagesForUnreferencedPouchFiles({
  required List<Message> existing,
  required List<SessionPouchFile> files,
  required String Function(String path) uriFor,
  required String channelId,
  required String userId,
  required String userName,
  int? oldestIncludedMs,
}) {
  final referenced = referencedPouchFileKeys(existing);
  final listedPaths = <String>{};
  final listedNames = <String>{};
  for (final file in files) {
    final path = _scopePath(file.path);
    if (path.isEmpty) continue;
    listedPaths.add(path);
    final name = path.split('/').last.toLowerCase();
    if (name.isNotEmpty) listedNames.add(name);
  }
  // 只统计「对不上这份目录」的本机图片。主机把原名改成内容哈希时，
  // 发送端已经有一张同样大小的气泡，不能再补一条。已经对上文件名的
  // 图片不要占这个名额，否则同大小的另一张图会被错藏。
  final imageSizes = _unmatchedLocalImageSizes(
    existing,
    paths: listedPaths,
    names: listedNames,
  );
  final out = <Message>[];
  final seen = <String>{};
  for (final file in files) {
    final path = _scopePath(file.path);
    if (path.isEmpty) continue;
    final name = path.split('/').last.trim();
    if (name.isEmpty || name.startsWith('.')) continue;
    if (!isPouchImageName(name)) continue;
    if (!seen.add(path)) continue;
    if (oldestIncludedMs != null &&
        (file.mtimeMs <= 0 || file.mtimeMs < oldestIncludedMs)) {
      continue;
    }
    if (referenced.contains(path) || referenced.contains(name.toLowerCase())) {
      continue;
    }
    if (file.size > 0) {
      final left = imageSizes[file.size] ?? 0;
      if (left > 0) {
        imageSizes[file.size] = left - 1;
        continue;
      }
    }
    final uri = uriFor(path).trim();
    if (!uri.startsWith('pouch://')) continue;
    out.add(Message(
      id: '$pouchAttachmentMessagePrefix${_idFor(path)}',
      channelId: channelId,
      from: MessageFrom(id: userId, type: 'user', name: userName),
      type: MessageType.image,
      content: name,
      timestampMs: file.mtimeMs > 0 ? file.mtimeMs : 0,
      metadata: <String, dynamic>{
        'pouch_uri': uri,
        'name': name,
        'type': 'image',
        'size': file.size,
        'download_status': 'completed',
      },
    ));
  }
  return out;
}

/// 消息里已经指向的袋子路径（解码后）和文件名（小写）。
Set<String> referencedPouchFileKeys(Iterable<Message> messages) {
  final keys = <String>{};
  void addName(String? name) {
    final trimmed = name?.trim() ?? '';
    if (trimmed.isEmpty) return;
    keys.add(trimmed.toLowerCase());
  }

  void addUri(String? uri) {
    if (uri == null || !uri.startsWith('pouch://')) return;
    final noQuery = uri.split('?').first;
    final rest = noQuery.substring('pouch://'.length);
    final slash = rest.indexOf('/');
    if (slash < 0) return;
    final afterId = rest.substring(slash + 1);
    final slash2 = afterId.indexOf('/');
    if (slash2 < 0) return;
    final scopePath = _decodePath(afterId.substring(slash2 + 1));
    if (scopePath.isEmpty) return;
    keys.add(scopePath);
    addName(scopePath.split('/').last);
  }

  for (final message in messages) {
    if (message.id.startsWith(pouchAttachmentMessagePrefix)) continue;
    final meta = message.metadata;
    if (meta != null) {
      final direct = meta['pouch_uri'];
      if (direct is String) addUri(direct);
      final source = meta['source_url'];
      if (source is String) addUri(source);
      if (message.type == MessageType.image ||
          message.type == MessageType.file) {
        final name = meta['name'];
        if (name is String) addName(name);
      }
      for (final ref in hostAttachmentRefs(meta['attachments'])) {
        addUri(ref['pouch_uri'] as String?);
        addName(attachmentRefName(ref));
      }
    }
    for (final name in _captionFileNames(message.content)) {
      addName(name);
    }
    for (final match in _pouchUriInText.allMatches(message.content)) {
      addUri(match.group(0));
    }
  }
  return keys;
}

final _captionName = RegExp(
  r'(?:📷|🎥|🎵|📎)\s+[^:\n]+:\s*([^\n(]+?)\s*(?:\(|$)',
);
final _pouchLinkName = RegExp(r'\[([^\]]+)\]\(pouch://');
final _pouchUriInText = RegExp(r'pouch://[^\s)\]]+');

/// 发送端拼在正文里的「📷 Image: name.jpg (12 KB)」，不是随便出现的文件名。
Iterable<String> _captionFileNames(String content) sync* {
  if (content.isEmpty) return;
  for (final match in _captionName.allMatches(content)) {
    final name = match.group(1)?.trim() ?? '';
    if (name.isNotEmpty) yield name;
  }
  for (final match in _pouchLinkName.allMatches(content)) {
    final name = match.group(1)?.trim() ?? '';
    if (name.isNotEmpty) yield name;
  }
}

/// 本机图片气泡里，还对不上这份目录的那些大小。
Map<int, int> _unmatchedLocalImageSizes(
  Iterable<Message> messages, {
  required Set<String> paths,
  required Set<String> names,
}) {
  final counts = <int, int>{};
  for (final message in messages) {
    if (message.id.startsWith(pouchAttachmentMessagePrefix)) continue;
    if (message.type != MessageType.image) continue;
    final keys = referencedPouchFileKeys([message]);
    if (keys.any(paths.contains) || keys.any(names.contains)) continue;
    final size = message.metadata?['size'];
    if (size is! num || size <= 0) continue;
    final bytes = size.toInt();
    counts[bytes] = (counts[bytes] ?? 0) + 1;
  }
  return counts;
}

String _scopePath(String raw) => raw.trim().replaceAll(RegExp(r'^/+'), '');

bool isPouchImageName(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return false;
  const exts = {
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'heic',
    'heif',
    'bmp',
  };
  return exts.contains(name.substring(dot + 1).toLowerCase());
}

String _decodePath(String raw) {
  return raw.split('/').map((segment) {
    try {
      return Uri.decodeComponent(segment);
    } catch (_) {
      return segment;
    }
  }).join('/');
}

/// 路径编码进 id。同一会话里路径唯一，中文和空格也不会撞成同一条气泡。
String _idFor(String path) {
  return base64Url.encode(utf8.encode(path)).replaceAll('=', '');
}

/// 主机在消息 `metadata.attachments` 里回传的结构化附件引用。
///
/// 主机只把附件地址广播给各端，App 不再为它派生新的数据库行（那会打乱
/// 历史同步的条数对齐与清理）。渲染时：
///
/// - 其他设备没有本机乐观图片气泡 → 引用全部画出来；
/// - 发送端本机已经有两张乐观图片气泡 → 按「文件名 + 大小」把重复引用
///   过滤掉，只显示一次；本机气泡自己靠 `pouch_uri` 解析显示。
///
/// 纯 Dart，不碰数据库。
library;

import 'dart:convert';

import '../../models/message.dart';

/// 主机签发的附件引用在「储物袋 → 运行时 → 附件」里的一行。
///
/// [uri] 是 `pouch://<pouch_id>/<scope>/<path>`，指向当前登录的那只主机
/// 袋子；只要各端登录同一只袋子就能读，不像 v2 `pouch://runtime/…` 那样
/// 每台设备各自解析成自己的本地树。
class HostAttachmentRow {
  const HostAttachmentRow({
    required this.uri,
    required this.name,
    required this.size,
    required this.mtimeMs,
  });

  final String uri;
  final String name;
  final int size;
  final int mtimeMs;
}

/// 从本地消息库的行里抽出主机签发的附件引用。
///
/// `metadata.attachments` 随广播 / 历史同步落到各端，而 v2
/// `runtime/<owner>/<channel>/attachments/` 只写在发送设备本机。所以储物袋
/// 的「附件」栏要靠这些引用列行：换一台设备也有同样的条目，预览按 [uri]
/// 走袋子的 v3 读，不再依赖本机是否有那份字节。
///
/// [scopeOwner] 给定时只保留 `agent:<owner>…` / `group:<owner>…`，或
/// `files/uploads/<owner>/…` 的引用，免得某个 agent 的运行时里混进别的
/// 会话的附件。
List<HostAttachmentRow> hostAttachmentRows(
  Iterable<Map<String, dynamic>> rows, {
  String? scopeOwner,
  int limit = 200,
}) {
  final owner = scopeOwner?.trim() ?? '';
  final out = <HostAttachmentRow>[];
  final seen = <String>{};
  for (final row in rows) {
    Map<String, dynamic>? meta;
    final raw = row['metadata'];
    if (raw is Map) {
      meta = Map<String, dynamic>.from(raw);
    } else if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) meta = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    if (meta == null) continue;
    for (final ref in hostAttachmentRefs(meta['attachments'])) {
      final uri = ref['pouch_uri'] as String? ?? '';
      if (!seen.add(uri)) continue;
      if (owner.isNotEmpty && !_refBelongsToOwner(uri, owner)) continue;
      var name = attachmentRefName(ref).trim();
      if (name.isEmpty) {
        final tail = uri.split('?').first.split('/').last;
        try {
          name = Uri.decodeComponent(tail);
        } catch (_) {
          name = tail;
        }
      }
      out.add(HostAttachmentRow(
        uri: uri,
        name: name,
        size: ref['size'] is num ? (ref['size'] as num).toInt() : 0,
        mtimeMs: _rowMtimeMs(row),
      ));
      if (out.length >= limit) return out..sort(_newer);
    }
  }
  return out..sort(_newer);
}

int _newer(HostAttachmentRow a, HostAttachmentRow b) =>
    b.mtimeMs.compareTo(a.mtimeMs);

int _rowMtimeMs(Map<String, dynamic> row) {
  final created = row['created_at'];
  if (created is num) return created.toInt();
  if (created is String && created.isNotEmpty) {
    return DateTime.tryParse(created)?.millisecondsSinceEpoch ?? 0;
  }
  return 0;
}

/// v3 地址第二段是 scope：`agent:<aid>:session:<sid>` /
/// `group:<gid>:session:<sid>` / `group:<gid>:shared`。
bool _refBelongsToOwner(String uri, String owner) {
  final rest =
      uri.startsWith('pouch://') ? uri.substring('pouch://'.length) : '';
  if (rest.isEmpty) return false;
  final segments = rest.split('/');
  if (segments.length < 2) return false;
  final scope = segments[1];
  // `pouch_file_*` 上传落在共享的 `files` scope，owner 写在路径里：
  // `files/uploads/<owner>/<channel>/attachments/<hash>`。
  if (scope == 'files' && uri.contains('/$owner/')) return true;
  for (final kind in const ['agent', 'group']) {
    final prefix = '$kind:$owner';
    if (scope == prefix || scope.startsWith('$prefix:')) {
      return true;
    }
  }
  return false;
}

/// 只认主机签发的袋子地址；客户端塞进来的 http/base64 等一律忽略。
List<Map<String, dynamic>> hostAttachmentRefs(Object? raw) {
  if (raw is! List) return const <Map<String, dynamic>>[];
  final out = <Map<String, dynamic>>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final ref = Map<String, dynamic>.from(item);
    final uri = ref['pouch_uri'];
    if (uri is! String || !uri.startsWith('pouch://')) continue;
    out.add(ref);
    if (out.length >= 8) break;
  }
  return out;
}

bool isImageAttachmentRef(Map<String, dynamic> ref) {
  final type = ref['type'];
  if (type is String && type == 'image') return true;
  final mime = ref['mime_type'];
  return mime is String && mime.toLowerCase().startsWith('image/');
}

String attachmentRefName(Map<String, dynamic> ref) {
  final name = ref['file_name'] ?? ref['name'];
  return name is String ? name : '';
}

String _normName(String value) => value.trim().toLowerCase();

String _sizeOf(Map<String, dynamic> meta) {
  final value = meta['size'];
  return value is num ? value.toInt().toString() : '';
}

String _localKey(Map<String, dynamic> meta) {
  final name = meta['name'];
  if (name is! String) return '';
  final normalized = _normName(name);
  if (normalized.isEmpty) return '';
  return '$normalized|${_sizeOf(meta)}';
}

/// 主机引用里，本机还没有画成乐观气泡的那些。
///
/// 大小可能因为压缩/旧数据对不上，所以再按文件名兜一次；宁可少画一张
/// 重复图，也不要在发送端出现两遍。
List<Map<String, dynamic>> hostAttachmentRefsNotShownLocally(
  Object? raw,
  Iterable<Message> localImageMessages,
) {
  final refs = hostAttachmentRefs(raw);
  if (refs.isEmpty || localImageMessages.isEmpty) return refs;
  final exact = <String>{};
  final byName = <String>{};
  for (final message in localImageMessages) {
    final meta = message.metadata;
    if (meta == null) continue;
    final uri = meta['pouch_uri'];
    if (uri is! String || !uri.startsWith('pouch://')) continue;
    final key = _localKey(meta);
    if (key.isEmpty) continue;
    exact.add(key);
    byName.add(key.split('|').first);
  }
  return [
    for (final ref in refs)
      if (!exact.contains(
              '${_normName(attachmentRefName(ref))}|${_sizeOf(ref)}') &&
          !byName.contains(_normName(attachmentRefName(ref))))
        ref,
  ];
}

/// 带图消息在主机侧的正文可能还带着发送端拼的附件说明行和
/// `[name](pouch://...)` 链接。气泡已经画了附件，这些文字和（指向发送端
/// 本机 store 的）死链就不该再显示一遍。
String stripAttachmentCaption(String text) {
  final linkPattern = RegExp(r'^\[[^\]]*\]\(pouch://[^)]*\)$');
  final out = <String>[];
  for (final line in text.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.startsWith('📷 ') ||
        trimmed.startsWith('🎥 ') ||
        trimmed.startsWith('🎵 ') ||
        trimmed.startsWith('📎 ')) {
      continue;
    }
    if (linkPattern.hasMatch(trimmed)) continue;
    out.add(line);
  }
  return out.join('\n').trim();
}

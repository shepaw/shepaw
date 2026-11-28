// 聊天消息 metadata → 袋子附件文件名的映射。
//
// 主机把聊天附件按 sha256 落进袋子（`chat/<sha256>`、
// `runtime/<owner>/<channel>/attachments/<sha256>`），路径里没有原始文件名。
// 消息 metadata 里的 `pouch_uri` + `name` / `file_name` 是本地唯一还能拿到
// 原名的来源；这里把它们整理成「sha256 → 文件名」，供储物袋列表展示。

import 'dart:convert';

import 'store_protocol.dart';

final _sha256Leaf = RegExp(r'^[0-9a-f]{64}$', caseSensitive: false);

/// 从本地消息行里提取附件原名。
///
/// 返回 `scope id → sha256 → 文件名`。必须带 scope 这一层：同一份内容可能
/// 同时出现在群 A 和群 B 的袋子里，但两边消息里的文件名不一定相同，不能
/// 用一个全局 hash 表把 B 的名字带到 A 的列表里。
Map<String, Map<String, String>> pouchAttachmentNames(
  Iterable<Map<String, dynamic>> rows,
) {
  final out = <String, Map<String, String>>{};

  void add(Object? raw) {
    if (raw is! Map) return;
    final uri = raw['pouch_uri'] ?? raw['store_uri'] ?? raw['uri'];
    if (uri is! String || !uri.startsWith('pouch://')) return;
    final name = raw['file_name'] ?? raw['name'] ?? raw['filename'];
    if (name is! String) return;
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final parsed = PouchV2Uri.tryParse(uri);
    if (parsed == null || parsed.path.isEmpty) return;
    final leaf = parsed.path.split('/').last;
    if (!_sha256Leaf.hasMatch(leaf)) return;
    out
        .putIfAbsent(parsed.scope, () => <String, String>{})
        .putIfAbsent(leaf.toLowerCase(), () => trimmed);
  }

  for (final row in rows) {
    final meta = _decodeMetadata(row['metadata']);
    if (meta == null) continue;
    // 本机乐观消息把附件放在顶层（`pouch_uri` + `name`）；
    // 主机广播 / 历史同步的引用在 `attachments` 列表里。
    add(meta);
    final attachments = meta['attachments'];
    if (attachments is List) {
      for (final item in attachments) {
        add(item);
      }
    }
    final source = meta['source_url'];
    if (source is String && source.startsWith('pouch://')) {
      add(<String, dynamic>{
        'pouch_uri': source,
        'name': meta['name'],
        'file_name': meta['file_name'],
      });
    }
  }
  return out;
}

Map<String, dynamic>? _decodeMetadata(Object? raw) {
  if (raw is Map) return Map<String, dynamic>.from(raw);
  if (raw is! String || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
  } catch (_) {
    return null;
  }
}

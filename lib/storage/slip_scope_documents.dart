import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'host_pouch_documents.dart';
import 'pouch_scope.dart';
import 'pouch_scope_store.dart';
import 'store_protocol.dart';

/// 玉简的 Pouch v4 权威读写面（ADR-3 / ADR-5）：
///
/// 统一收口到第一方系统应用 `app:com.shepaw.slip`：
/// - 玉简记录：`records(collection = "slips", record_id = <id>)`（1 次 RPC 返回全部列表，
///   消灭 N+1 全盘扫描）；
/// - 玉简附件：`entries` 路径 `data/slips/<id>/files/<file>`。
///
/// 对上层仍保持 `HostPouchDocuments` 相对路径契约（`<id>.json`、`<id>/files/<file>`），
/// `JadeSlipService` 无需改动业务逻辑。
class SlipScopeDocuments implements HostPouchDocuments {
  SlipScopeDocuments({
    required PouchScopeStore store,
    required this.deviceId,
    int cacheEntries = 128,
  })  : _store = store,
        _cacheLimit = cacheEntries;

  static const collection = 'slips';

  final PouchScopeStore _store;
  final int _cacheLimit;

  /// 最近读过的记录或附件（相对路径 → 字节）。
  final Map<String, Uint8List> _cache = <String, Uint8List>{};

  @override
  final String deviceId;

  @override
  String uri(String space, String path) {
    final target = _target(space, path);
    if (target.isRecord) {
      return _store
          .uriFor(PouchScope.slipApp, 'records/$collection/${target.slipId}')
          .format();
    }
    return _store.uriFor(PouchScope.slipApp, target.entryPath!).format();
  }

  @override
  Future<List<StoreEntry>> list(String space, {String? prefix}) async {
    _requireSlips(space);
    final trimmedPrefix = (prefix ?? '').replaceFirst(RegExp(r'^/+'), '');
    final out = <StoreEntry>[];
    String? cursor;
    do {
      final page = await _store.recordQuery(
        PouchScope.slipApp,
        collection,
        limit: 200,
        cursor: cursor,
      );
      for (final rec in page.records) {
        final slipId = rec.recordId.trim();
        if (slipId.isEmpty) continue;
        final rel = '$slipId.json';
        if (trimmedPrefix.isNotEmpty && !rel.startsWith(trimmedPrefix)) {
          continue;
        }
        final encoded = Uint8List.fromList(utf8.encode(jsonEncode(rec.bodyJson)));
        // record.query 为了保持列表轻量，超大玉简只回 `_overflow` 小桩；
        // 桩不能进读缓存，否则 JadeSlipService.list() 随后的 _readSlip 会把
        // 桩当成完整玉简，下一次写就把 blob 里的真实正文覆盖掉。
        // record.get 才是权威：主机会展开 blob 返回完整 body_json。
        // 清掉可能由上一次 list()/read() 留下的桩缓存，让 read() 落到 record.get。
        if (rec.bodyMap?['_overflow'] == true) {
          invalidate(rel);
        } else {
          _remember(rel, encoded);
        }
        out.add(StoreEntry(
          path: rel,
          size: encoded.length,
          sha256: '',
          mtimeMs: rec.updatedMs,
          title: rec.title,
          version: rec.version,
        ));
      }
      cursor = page.nextCursor;
    } while (cursor != null && cursor.isNotEmpty);
    out.sort((a, b) => a.path.compareTo(b.path));
    return out;
  }

  @override
  Future<Uint8List?> read(
    String space,
    String path, {
    String? knownHash,
    int? knownSize,
  }) async {
    final target = _target(space, path);
    final key = path.replaceFirst(RegExp(r'^/+'), '').trim();
    final cached = _cache[key];
    if (cached != null) return cached;
    if (target.isRecord) {
      final rec = await _store.recordGet(
        PouchScope.slipApp,
        collection,
        target.slipId,
      );
      if (rec == null) return null;
      // 纵深防御：主机 record.get 会把 `_overflow` 桩展开成完整 JSON；万一
      // 漏过来（旧主机 / 历史坏记录），绝不能把只有 5 个字段的桩缓存起来，
      // 更不能让 JadeSlip.fromJson 把它当成完整玉简、下一次写回抹掉正文。
      if (rec.bodyMap?['_overflow'] == true) {
        invalidate(key);
        throw StoreException(
          StoreError.internal,
          'host returned an overflow stub without the blob',
        );
      }
      final bytes = Uint8List.fromList(utf8.encode(jsonEncode(rec.bodyJson)));
      _remember(key, bytes);
      return bytes;
    }
    final bytes = await _store.read(
      PouchScope.slipApp,
      target.entryPath!,
      knownSha256: knownHash,
    );
    if (bytes == null) return null;
    _remember(key, bytes);
    return bytes;
  }

  @override
  void invalidate(String path) {
    _cache.remove(path.replaceFirst(RegExp(r'^/+'), '').trim());
  }

  /// 写玉简记录：App 一律把完整的 body_json 交给主机。
  ///
  /// 超过 64 KiB 时主机 `record.put` 会自己把大字段溢出成 blob，并留一份
  /// `_overflow` 小桩；`record.get` 读的时候会展开 blob 返回完整 JSON。
  /// 所以这里不能自己截断 body、也不能自己构造 `_overflow` 桩。
  @override
  Future<void> writeBytes(String space, String path, Uint8List bytes) async {
    final target = _target(space, path);
    final key = path.replaceFirst(RegExp(r'^/+'), '').trim();
    if (target.isRecord) {
      final decoded = jsonDecode(utf8.decode(bytes));
      final map = decoded is Map ? decoded : const <String, dynamic>{};
      final title = (map['title'] as String?)?.trim() ?? '';
      final status = (map['status'] as String?)?.trim() ?? 'open';
      final updatedAt = (map['updated_at'] as num?)?.toInt();
      final existing = await _store.recordGet(
        PouchScope.slipApp,
        collection,
        target.slipId,
      );
      await _store.recordPut(
        PouchScope.slipApp,
        collection,
        target.slipId,
        decoded as Object,
        expectedVersion: existing?.version ?? 0,
        status: status,
        title: title,
        sortKey: updatedAt,
      );
      _cache.remove(key);
      return;
    }
    final current = await _store.meta(PouchScope.slipApp, target.entryPath!);
    await _store.write(
      PouchScope.slipApp,
      target.entryPath!,
      bytes,
      expectedVersion: current?.version ?? 0,
      pouchClass: PouchClass.blob,
    );
    _cache.remove(key);
  }

  @override
  Future<int> writeFile(String space, String path, File file) async {
    final bytes = await file.readAsBytes();
    await writeBytes(space, path, bytes);
    return bytes.length;
  }

  @override
  Future<void> delete(String space, String path, {bool folder = false}) async {
    final target = _target(space, path);
    final key = path.replaceFirst(RegExp(r'^/+'), '').trim();
    if (target.isRecord) {
      try {
        await _store.recordDelete(
          PouchScope.slipApp,
          collection,
          target.slipId,
        );
      } on StoreException catch (e) {
        if (e.code != StoreError.notFound) rethrow;
      }
      _cache.remove(key);
      return;
    }
    final entryPath = target.entryPath!;
    if (!folder) {
      try {
        await _store.delete(PouchScope.slipApp, entryPath);
      } on StoreException catch (e) {
        if (e.code != StoreError.notFound) rethrow;
      }
      _cache.remove(key);
      return;
    }
    final children = await _store.listChildren(
      PouchScope.slipApp,
      path: entryPath,
    );
    for (final child in children) {
      await _store.delete(PouchScope.slipApp, child.path);
      _cache.remove(child.path);
    }
  }

  ({bool isRecord, String slipId, String? entryPath}) _target(
    String space,
    String path,
  ) {
    _requireSlips(space);
    final rel = path.replaceFirst(RegExp(r'^/+'), '').trim();
    if (rel.isEmpty) {
      throw ArgumentError('empty slips path');
    }
    final slash = rel.indexOf('/');
    if (slash < 0) {
      if (!rel.endsWith('.json') || rel.length <= '.json'.length) {
        throw ArgumentError('not a jade slip record: $path');
      }
      final id = rel.substring(0, rel.length - '.json'.length);
      return (isRecord: true, slipId: id, entryPath: null);
    }
    final id = rel.substring(0, slash);
    final rest = rel.substring(slash + 1);
    if (!rest.startsWith('files/')) {
      throw ArgumentError('not a jade slip attachment: $path');
    }
    return (
      isRecord: false,
      slipId: id,
      entryPath: 'data/slips/$id/$rest',
    );
  }

  void _requireSlips(String space) {
    if (space != StoreSpace.slips) {
      throw ArgumentError('slip scope documents only handle slips: $space');
    }
  }

  void _remember(String key, Uint8List bytes) {
    _cache.remove(key);
    _cache[key] = bytes;
    while (_cache.length > _cacheLimit) {
      _cache.remove(_cache.keys.first);
    }
  }
}

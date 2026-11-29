import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:shepaw/storage/pouch_scope.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/store_protocol.dart';

/// 测试用的 Pouch v4 完整内存传输：支持 entries / records / changes / recall。
class MemoryScopeTransport implements PouchScopeTransport, PouchV4Transport {
  final writes = <({String scope, String path, Uint8List bytes})>[];
  final files = <String, Uint8List>{};
  final versions = <String, int>{};
  final records = <String, PouchRecord>{};
  final recordFields = <String, List<PouchRecordField>>{};
  final changes = <PouchChangeRow>[];

  int epoch = 1;
  int _seq = 0;
  int _versionClock = 0;

  static String keyOf(PouchScope scope, String path) => '${scope.id}/$path';
  static String recordKeyOf(
    PouchScope scope,
    String collection,
    String recordId,
  ) =>
      '${scope.id}|$collection|$recordId';

  @override
  Future<PouchListPage> list({
    required String pouchId,
    required PouchScope scope,
    String? prefix,
    int limit = 1000,
    String? cursor,
  }) async {
    final head = '${scope.id}/';
    final entries = <StoreEntry>[];
    for (final entry in files.entries) {
      if (!entry.key.startsWith(head)) continue;
      final path = entry.key.substring(head.length);
      final dir = prefix?.trim() ?? '';
      if (dir.isNotEmpty && path != dir && !path.startsWith('$dir/')) {
        continue;
      }
      final hash = crypto.sha256.convert(entry.value).toString();
      entries.add(StoreEntry(
        path: path,
        size: entry.value.length,
        sha256: hash,
        mtimeMs: 0,
        version: versions[entry.key] ?? 1,
      ));
    }
    return PouchListPage(entries: entries);
  }

  @override
  Future<Uint8List?> read({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async =>
      files[keyOf(scope, path)];

  @override
  Future<List<String>> scopes({
    required String pouchId,
    required String prefix,
  }) async {
    final infos = await listScopesDetailed(
      pouchId: pouchId,
      prefix: prefix.isEmpty ? null : prefix,
    );
    return <String>[for (final s in infos) s.id];
  }

  @override
  Future<List<PouchScopeInfo>> listScopesDetailed({
    required String pouchId,
    String? prefix,
    String? domain,
    String? parent,
    int? limit,
  }) async {
    final ids = <String>{};
    for (final key in files.keys) {
      final slash = key.indexOf('/');
      if (slash > 0) ids.add(key.substring(0, slash));
    }
    for (final rec in records.values) {
      ids.add(rec.scope);
    }
    final list = <PouchScopeInfo>[];
    for (final id in ids.toList()..sort()) {
      if (prefix != null && prefix.isNotEmpty && !id.startsWith(prefix)) {
        continue;
      }
      final parsed = PouchScope.tryParse(id);
      if (domain != null &&
          domain.isNotEmpty &&
          (parsed?.domain ?? '') != domain) {
        continue;
      }
      if (parent != null &&
          parent.isNotEmpty &&
          (parsed?.parentId ?? '') != parent) {
        continue;
      }
      list.add(PouchScopeInfo(
        id: id,
        isolation: parsed?.isolation.wire ?? 'workspace',
        domain: parsed?.domain ?? '',
        ownerId: parsed?.ownerId ?? '',
        parent: parsed?.parentId,
      ));
      if (limit != null && list.length >= limit) break;
    }
    return list;
  }

  @override
  Future<PouchFileMeta?> meta({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async {
    final k = keyOf(scope, path);
    final bytes = files[k];
    if (bytes == null) return null;
    return PouchFileMeta(
      path: path,
      size: bytes.length,
      version: versions[k] ?? 1,
      mtimeMs: 0,
      sha256: crypto.sha256.convert(bytes).toString(),
    );
  }

  @override
  Future<void> write({
    required String pouchId,
    required PouchScope scope,
    required String path,
    required Uint8List bytes,
    int? expectedVersion,
  }) =>
      writeEntry(
        pouchId: pouchId,
        scope: scope,
        path: path,
        bytes: bytes,
        expectedVersion: expectedVersion,
      );

  @override
  Future<void> writeEntry({
    required String pouchId,
    required PouchScope scope,
    required String path,
    required Uint8List bytes,
    int? expectedVersion,
    PouchClass pouchClass = PouchClass.doc,
    String kind = 'file',
    String title = '',
    String mime = '',
    Map<String, dynamic>? metaJson,
    bool? retainTrash,
  }) async {
    final k = keyOf(scope, path);
    final cur = versions[k];
    if (expectedVersion != null) {
      if (expectedVersion == 0 && cur != null) {
        throw StoreException(StoreError.versionConflict, 'already exists');
      }
      if (expectedVersion > 0 && cur != expectedVersion) {
        throw StoreException(StoreError.versionConflict, 'version mismatch');
      }
    }
    final nextVer = ++_versionClock;
    writes.add((scope: scope.id, path: path, bytes: bytes));
    files[k] = bytes;
    versions[k] = nextVer;
    final hash = crypto.sha256.convert(bytes).toString();
    changes.add(PouchChangeRow(
      seq: ++_seq,
      txId: 'tx-$_seq',
      op: 'entry_put',
      scope: scope.id,
      target: path,
      version: nextVer,
      pouchClass: pouchClass.wire,
      object: hash,
      size: bytes.length,
      atMs: DateTime.now().millisecondsSinceEpoch,
      author: 'test',
    ));
  }

  @override
  Future<void> delete({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async {
    final k = keyOf(scope, path);
    files.remove(k);
    versions.remove(k);
    changes.add(PouchChangeRow(
      seq: ++_seq,
      txId: 'tx-$_seq',
      op: 'entry_del',
      scope: scope.id,
      target: path,
      version: ++_versionClock,
      atMs: DateTime.now().millisecondsSinceEpoch,
      author: 'test',
    ));
  }

  @override
  Future<int> recordPut({
    required String pouchId,
    required PouchScope scope,
    required String collection,
    required String recordId,
    required Object bodyJson,
    int? expectedVersion,
    String status = '',
    String title = '',
    int? sortKey,
    bool retainTrash = true,
    bool keepExistingBlob = false,
    Uint8List? blobBytes,
    List<PouchRecordField> indexedFields = const <PouchRecordField>[],
  }) async {
    final k = recordKeyOf(scope, collection, recordId);
    final existing = records[k];
    if (expectedVersion != null) {
      if (expectedVersion == 0 && existing != null) {
        throw StoreException(StoreError.versionConflict, 'record exists');
      }
      if (expectedVersion > 0 && existing?.version != expectedVersion) {
        throw StoreException(StoreError.versionConflict, 'record conflict');
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final ver = ++_versionClock;
    records[k] = PouchRecord(
      scope: scope.id,
      collection: collection,
      recordId: recordId,
      version: ver,
      status: status,
      title: title,
      sortKey: sortKey ?? now,
      bodyJson: bodyJson,
      blobObject: blobBytes != null
          ? crypto.sha256.convert(blobBytes).toString()
          : (keepExistingBlob ? existing?.blobObject : null),
      createdMs: existing?.createdMs ?? now,
      updatedMs: now,
      author: 'test',
    );
    recordFields[k] = List<PouchRecordField>.from(indexedFields);
    changes.add(PouchChangeRow(
      seq: ++_seq,
      txId: 'tx-$_seq',
      op: 'record_put',
      scope: scope.id,
      target: '$collection/$recordId',
      version: ver,
      atMs: now,
      author: 'test',
    ));
    return ver;
  }

  @override
  Future<PouchRecord?> recordGet({
    required String pouchId,
    required PouchScope scope,
    required String collection,
    required String recordId,
  }) async =>
      records[recordKeyOf(scope, collection, recordId)];

  @override
  Future<PouchRecordPage> recordQuery({
    required String pouchId,
    required PouchScope scope,
    required String collection,
    String? status,
    List<PouchFieldFilter> fieldFilters = const <PouchFieldFilter>[],
    bool sortDesc = true,
    int limit = 100,
    String? cursor,
  }) async {
    final matched = <PouchRecord>[];
    for (final entry in records.entries) {
      final rec = entry.value;
      if (rec.scope != scope.id || rec.collection != collection) continue;
      if (status != null && status.isNotEmpty && rec.status != status) continue;
      if (fieldFilters.isNotEmpty) {
        final fields = recordFields[entry.key] ?? const <PouchRecordField>[];
        var ok = true;
        for (final f in fieldFilters) {
          final hit = fields.any((val) {
            if (val.field != f.field) return false;
            if (f.eqText != null) return val.valText == f.eqText;
            if (f.eqNum != null) return val.valNum == f.eqNum;
            if (f.min != null && val.valNum < f.min!) return false;
            if (f.max != null && val.valNum > f.max!) return false;
            return true;
          });
          if (!hit) {
            ok = false;
            break;
          }
        }
        if (!ok) continue;
      }
      matched.add(rec);
    }
    matched.sort((a, b) => sortDesc
        ? b.sortKey.compareTo(a.sortKey)
        : a.sortKey.compareTo(b.sortKey));
    return PouchRecordPage(
      records: matched.length > limit ? matched.sublist(0, limit) : matched,
    );
  }

  @override
  Future<void> recordDelete({
    required String pouchId,
    required PouchScope scope,
    required String collection,
    required String recordId,
    int? expectedVersion,
    bool retainTrash = true,
  }) async {
    final k = recordKeyOf(scope, collection, recordId);
    if (!records.containsKey(k)) {
      throw StoreException(StoreError.notFound, 'record not found');
    }
    records.remove(k);
    recordFields.remove(k);
    changes.add(PouchChangeRow(
      seq: ++_seq,
      txId: 'tx-$_seq',
      op: 'record_del',
      scope: scope.id,
      target: '$collection/$recordId',
      version: ++_versionClock,
      atMs: DateTime.now().millisecondsSinceEpoch,
      author: 'test',
    ));
  }

  @override
  Future<PouchChangesPage> changesPull({
    required String pouchId,
    int sinceSeq = 0,
    int limit = 500,
  }) async {
    final rows = changes.where((r) => r.seq > sinceSeq).take(limit).toList();
    return PouchChangesPage(
      rows: rows,
      headSeq: _seq,
      epoch: epoch,
    );
  }

  @override
  Future<List<PouchRecallHit>> recallSearch({
    required String pouchId,
    required PouchRecallQuery query,
  }) async {
    final q = (query.query ?? '').trim().toLowerCase();
    final hits = <PouchRecallHit>[];
    for (final entry in files.entries) {
      final slash = entry.key.indexOf('/');
      if (slash <= 0) continue;
      final scopeId = entry.key.substring(0, slash);
      final path = entry.key.substring(slash + 1);
      if (query.scope != null &&
          query.scope!.isNotEmpty &&
          scopeId != query.scope) {
        continue;
      }
      final bodyText = _tryUtf8(entry.value);
      if (q.isNotEmpty &&
          !path.toLowerCase().contains(q) &&
          !bodyText.toLowerCase().contains(q)) {
        continue;
      }
      hits.add(PouchRecallHit(
        uri: 'pouch://$pouchId/$scopeId/$path',
        sourceKind: 'entry',
        scope: scopeId,
        domain: PouchScope.tryParse(scopeId)?.domain ?? '',
        pathOrKey: path,
        kind: 'file',
        status: '',
        title: path.split('/').last,
        tags: const <String>[],
        mtimeMs: 0,
        score: 1.0,
        snippet: bodyText.length > 80 ? bodyText.substring(0, 80) : bodyText,
      ));
    }
    for (final rec in records.values) {
      if (query.scope != null &&
          query.scope!.isNotEmpty &&
          rec.scope != query.scope) {
        continue;
      }
      final text = '${rec.title} ${jsonEncode(rec.bodyJson)}'.toLowerCase();
      if (q.isNotEmpty && !text.contains(q)) continue;
      hits.add(PouchRecallHit(
        uri:
            'pouch://$pouchId/${rec.scope}/data/${rec.collection}/${rec.recordId}?source=record',
        sourceKind: 'record',
        scope: rec.scope,
        domain: PouchScope.tryParse(rec.scope)?.domain ?? '',
        pathOrKey: 'data/${rec.collection}/${rec.recordId}',
        kind: rec.collection,
        status: rec.status,
        title: rec.title,
        tags: const <String>[],
        mtimeMs: rec.updatedMs,
        score: 1.0,
        snippet: rec.title,
      ));
    }
    if (hits.length > query.limit) return hits.sublist(0, query.limit);
    return hits;
  }

  @override
  Future<PouchRecallSummary> recallSummary({
    required String pouchId,
    required String uri,
  }) async =>
      PouchRecallSummary(
        uri: uri,
        scope: '',
        kind: '',
        status: '',
        title: uri,
        tags: const <String>[],
        summary: 'summary:$uri',
        mtimeMs: 0,
        version: 1,
        chunkCount: 1,
      );

  @override
  Future<PouchRecallChunk> recallChunk({
    required String pouchId,
    required String uri,
    required int chunkIndex,
  }) async =>
      PouchRecallChunk(
        uri: uri,
        chunkIndex: chunkIndex,
        byteStart: 0,
        byteEnd: 0,
        text: 'chunk:$chunkIndex:$uri',
      );

  static String _tryUtf8(Uint8List bytes) {
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return '';
    }
  }
}

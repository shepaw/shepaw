/// Pouch v4 统一客户端（`type = "pouch", v = 4`）。
///
/// 对齐 Rust `crates/pouch/src/v4/protocol.rs` 与 `v4/socket.rs`，支持全部 5 组正交操作：
/// - Scope：`scopes.list`
/// - Entry：`entry.list` / `entry.meta` / `entry.read` / `entry.delete`
/// - Upload：`upload.begin` / `upload.chunk` / `upload.status` / `upload.abort` / `upload.commit`
/// - Record：`record.put` / `record.get` / `record.query` / `record.delete`
/// - Sync & Recall：`changes.pull` / `recall.search`（含 L1 `summary` / `chunk` 渐进披露）
///
/// 同时可选挂载：
/// - [PouchBlobCache]：按 `sha256` 命名的本地 LRU 磁盘缓存（读穿加速 + 断网可看已打开文件）
/// - [PouchMirrorDb]：本地只读元数据镜像 SQLite（消费 `changes.pull` 追平，断网可只读浏览）
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../peer/services/peer_connection_manager.dart';
import 'pouch_blob_cache.dart';
import 'pouch_mirror_db.dart';
import 'pouch_scope.dart';
import 'pouch_session.dart';
import 'store_protocol.dart';

/// hub `entry.list` 的一页：条目 + 下一页游标（没有更多时 `nextCursor` 为 null）。
class PouchListPage {
  const PouchListPage({required this.entries, this.nextCursor});

  final List<StoreEntry> entries;
  final String? nextCursor;

  bool get hasMore => (nextCursor ?? '').isNotEmpty;
}

/// scope 里一份文件的元数据（hub 的 `entry.meta`）。
class PouchFileMeta {
  const PouchFileMeta({
    required this.path,
    required this.size,
    required this.version,
    required this.mtimeMs,
    this.sha256 = '',
    this.pouchClass = PouchClass.doc,
    this.kind = 'file',
    this.title = '',
    this.mime = '',
    this.author = '',
    this.uri = '',
    this.metaJson,
  });

  final String path;
  final int size;
  final int version;
  final int mtimeMs;
  final String sha256;
  final PouchClass pouchClass;
  final String kind;
  final String title;
  final String mime;
  final String author;
  final String uri;
  final Map<String, dynamic>? metaJson;

  factory PouchFileMeta.fromJson(Map<String, dynamic> json) {
    final rawMeta = json['meta_json'];
    return PouchFileMeta(
      path: json['path'] as String? ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      version: (json['version'] as num?)?.toInt() ?? 0,
      mtimeMs: (json['mtime_ms'] as num?)?.toInt() ??
          (json['mtime'] as num?)?.toInt() ??
          0,
      sha256: json['sha256'] as String? ?? '',
      pouchClass: PouchClass.parse(json['class'] as String?),
      kind: json['kind'] as String? ?? 'file',
      title: json['title'] as String? ?? '',
      mime: json['mime'] as String? ?? '',
      author: json['author'] as String? ?? '',
      uri: json['uri'] as String? ?? '',
      metaJson:
          rawMeta is Map ? Map<String, dynamic>.from(rawMeta) : null,
    );
  }
}

/// 与 hub 交换 Pouch v4 帧的传输层。测试里可替换为内存实现，不碰网络。
abstract class PouchScopeTransport {
  /// 列 scope 下 `prefix` 开头的条目（扁平路径）。
  Future<PouchListPage> list({
    required String pouchId,
    required PouchScope scope,
    String? prefix,
    int limit = 1000,
    String? cursor,
  });

  /// 读整份文件；不存在返回 null。
  Future<Uint8List?> read({
    required String pouchId,
    required PouchScope scope,
    required String path,
  });

  /// 列 [prefix] 开头的 scope ID 列表。
  Future<List<String>> scopes({
    required String pouchId,
    required String prefix,
  });

  /// 一份文件的元数据（含读–改–写要用的版本号）；不存在返回 null。
  Future<PouchFileMeta?> meta({
    required String pouchId,
    required PouchScope scope,
    required String path,
  });

  /// 写整份文件。
  ///
  /// [expectedVersion]：
  /// - `null` 时按 v4 `expected_version: "any"`（覆盖或新建）；
  /// - `0` 时按 `"missing"`（仅新建）；
  /// - 正整数时按精确 CAS 版本号校验，冲突回 `version_conflict`。
  Future<void> write({
    required String pouchId,
    required PouchScope scope,
    required String path,
    required Uint8List bytes,
    int? expectedVersion,
  });

  Future<void> delete({
    required String pouchId,
    required PouchScope scope,
    required String path,
  });
}

/// Pouch v4 扩展能力接口（详细 scope 列表、带元数据写、`record.*`、`changes.pull`、`recall.search`）。
abstract class PouchV4Transport {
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
  });

  Future<List<PouchScopeInfo>> listScopesDetailed({
    required String pouchId,
    String? prefix,
    String? domain,
    String? parent,
    int? limit,
  });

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
  });

  Future<PouchRecord?> recordGet({
    required String pouchId,
    required PouchScope scope,
    required String collection,
    required String recordId,
  });

  Future<PouchRecordPage> recordQuery({
    required String pouchId,
    required PouchScope scope,
    required String collection,
    String? status,
    List<PouchFieldFilter> fieldFilters = const <PouchFieldFilter>[],
    bool sortDesc = true,
    int limit = 100,
    String? cursor,
  });

  Future<void> recordDelete({
    required String pouchId,
    required PouchScope scope,
    required String collection,
    required String recordId,
    int? expectedVersion,
    bool retainTrash = true,
  });

  Future<PouchChangesPage> changesPull({
    required String pouchId,
    int sinceSeq = 0,
    int limit = 500,
  });

  Future<List<PouchRecallHit>> recallSearch({
    required String pouchId,
    required PouchRecallQuery query,
  });

  Future<PouchRecallSummary> recallSummary({
    required String pouchId,
    required String uri,
  });

  Future<PouchRecallChunk> recallChunk({
    required String pouchId,
    required String uri,
    required int chunkIndex,
  });
}

/// 兼容旧接口名的单 Scope 搜索传输抽象（测试可直接实现）。
abstract class PouchScopeSearchTransport {
  Future<List<Map<String, dynamic>>> search({
    required String pouchId,
    required PouchScope scope,
    required String query,
    String? prefix,
    int limit = 200,
  });
}

/// 走配对通道给 hub 发 Pouch v4 帧（`type = "pouch", v = 4`）。
class HubPouchScopeTransport
    implements PouchScopeTransport, PouchV4Transport, PouchScopeSearchTransport {
  HubPouchScopeTransport({
    required this.peerId,
    required Future<bool> Function(String peerId, Map<String, dynamic> frame)
        send,
    Stream<PeerControlEvent>? events,
    Duration timeout = const Duration(seconds: 20),
  })  : _send = send,
        _events = events ?? PeerConnectionManager.instance.controlEvents,
        _timeout = timeout;

  /// 主机那条配对的 peer id。
  final String peerId;

  final Future<bool> Function(String peerId, Map<String, dynamic> frame) _send;
  final Stream<PeerControlEvent> _events;
  final Duration _timeout;
  final _uuid = const Uuid();

  /// 单块大小：64 KiB。
  static const chunkSize = 64 * 1024;

  @override
  Future<PouchListPage> list({
    required String pouchId,
    required PouchScope scope,
    String? prefix,
    int limit = 1000,
    String? cursor,
  }) async {
    final data = await _call(
      op: PouchV4Op.entryList,
      pouchId: pouchId,
      scope: scope,
      fields: <String, dynamic>{
        if (prefix != null && prefix.isNotEmpty) 'prefix': prefix,
        'limit': limit,
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    return _pageOf(data);
  }

  @override
  Future<List<Map<String, dynamic>>> search({
    required String pouchId,
    required PouchScope scope,
    required String query,
    String? prefix,
    int limit = 200,
  }) async {
    final hits = await recallSearch(
      pouchId: pouchId,
      query: PouchRecallQuery(
        query: query,
        scope: scope.id,
        exactScope: true,
        limit: limit,
      ),
    );
    final normPrefix = (prefix ?? '').trim().replaceAll(RegExp(r'^/+|/+$'), '');
    return _recallHitsToSearchRows(
      hits,
      prefix: normPrefix,
      scopeId: scope.id,
    );
  }

  @override
  Future<Uint8List?> read({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async {
    final out = BytesBuilder(copy: false);
    var offset = 0;
    while (true) {
      final Map<String, dynamic> data;
      try {
        data = await _call(
          op: PouchV4Op.entryRead,
          pouchId: pouchId,
          scope: scope,
          fields: <String, dynamic>{
            'path': path,
            'offset': offset,
            'length': chunkSize,
          },
        );
      } on StoreException catch (e) {
        if (e.code == StoreError.notFound) return null;
        rethrow;
      }
      final encoded = data['data'] as String? ?? '';
      final bytes = encoded.isEmpty ? Uint8List(0) : base64Decode(encoded);
      if (bytes.isNotEmpty) out.add(bytes);
      final size = (data['size'] as num?)?.toInt() ?? 0;
      final eof = data['eof'] == true;
      offset += bytes.length;
      if (eof || bytes.isEmpty || offset >= size) break;
    }
    return out.takeBytes();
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
    final normalized = normalizeStorePath(path);
    final begin = await _call(
      op: PouchV4Op.uploadBegin,
      pouchId: pouchId,
      scope: scope,
      fields: <String, dynamic>{
        'path': normalized,
        'size': bytes.length,
      },
    );
    final uploadId = (begin['upload_id'] as String?)?.trim() ?? '';
    if (uploadId.isEmpty) {
      throw StoreException(StoreError.internal, 'upload.begin 没有 upload_id');
    }
    try {
      var offset = 0;
      do {
        final end = (offset + chunkSize) > bytes.length
            ? bytes.length
            : offset + chunkSize;
        await _call(
          op: PouchV4Op.uploadChunk,
          pouchId: pouchId,
          scope: scope,
          fields: <String, dynamic>{
            'upload_id': uploadId,
            'offset': offset,
            'data': base64Encode(bytes.sublist(offset, end)),
          },
        );
        offset = end;
      } while (offset < bytes.length);
      await _call(
        op: PouchV4Op.uploadCommit,
        pouchId: pouchId,
        scope: scope,
        fields: <String, dynamic>{
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'upload_id': uploadId,
              'class': pouchClass.wire,
              'kind': kind,
              if (title.isNotEmpty) 'title': title,
              if (mime.isNotEmpty) 'mime': mime,
              if (metaJson != null) 'meta_json': metaJson,
              'expected_version': _encodeExpectedVersion(expectedVersion),
              if (retainTrash != null) 'retain_trash': retainTrash,
            },
          ],
        },
      );
    } catch (_) {
      await abortInFlightUpload(
        (op, fields) async {
          await _call(
            op: op,
            pouchId: pouchId,
            scope: scope,
            fields: fields,
            timeout: const Duration(seconds: 2),
          );
        },
        uploadId,
      );
      rethrow;
    }
  }

  @override
  Future<void> delete({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async {
    await _call(
      op: PouchV4Op.entryDelete,
      pouchId: pouchId,
      scope: scope,
      fields: <String, dynamic>{'path': normalizeStorePath(path)},
    );
  }

  @override
  Future<List<String>> scopes({
    required String pouchId,
    required String prefix,
  }) async {
    final items = await listScopesDetailed(
      pouchId: pouchId,
      prefix: prefix.isEmpty ? null : prefix,
    );
    return <String>[for (final s in items) s.id];
  }

  @override
  Future<List<PouchScopeInfo>> listScopesDetailed({
    required String pouchId,
    String? prefix,
    String? domain,
    String? parent,
    int? limit,
  }) async {
    final data = await _call(
      op: PouchV4Op.scopesList,
      pouchId: pouchId,
      fields: <String, dynamic>{
        if (prefix != null && prefix.isNotEmpty) 'prefix': prefix,
        if (domain != null && domain.isNotEmpty) 'domain': domain,
        if (parent != null && parent.isNotEmpty) 'parent': parent,
        if (limit != null) 'limit': limit,
      },
    );
    return _scopeInfosOf(data);
  }

  @override
  Future<PouchFileMeta?> meta({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async {
    try {
      final data = await _call(
        op: PouchV4Op.entryMeta,
        pouchId: pouchId,
        scope: scope,
        fields: <String, dynamic>{'path': path},
      );
      return PouchFileMeta.fromJson(data);
    } on StoreException catch (e) {
      if (e.code == StoreError.notFound) return null;
      rethrow;
    }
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
    final data = await _call(
      op: PouchV4Op.recordPut,
      pouchId: pouchId,
      scope: scope,
      fields: <String, dynamic>{
        'collection': collection,
        'record_id': recordId,
        'body_json': bodyJson,
        'expected_version': _encodeExpectedVersion(expectedVersion),
        if (status.isNotEmpty) 'status': status,
        if (title.isNotEmpty) 'title': title,
        if (sortKey != null) 'sort_key': sortKey,
        'retain_trash': retainTrash,
        'keep_existing_blob': keepExistingBlob,
        if (blobBytes != null) 'blob_base64': base64Encode(blobBytes),
        if (indexedFields.isNotEmpty)
          'indexed_fields': [for (final f in indexedFields) f.toJson()],
      },
    );
    return (data['version'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<PouchRecord?> recordGet({
    required String pouchId,
    required PouchScope scope,
    required String collection,
    required String recordId,
  }) async {
    final data = await _call(
      op: PouchV4Op.recordGet,
      pouchId: pouchId,
      scope: scope,
      fields: <String, dynamic>{
        'collection': collection,
        'record_id': recordId,
      },
    );
    final raw = data['record'];
    if (raw is! Map) return null;
    return PouchRecord.fromJson(Map<String, dynamic>.from(raw));
  }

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
    final data = await _call(
      op: PouchV4Op.recordQuery,
      pouchId: pouchId,
      scope: scope,
      fields: <String, dynamic>{
        'collection': collection,
        if (status != null && status.isNotEmpty) 'status': status,
        if (fieldFilters.isNotEmpty)
          'field_filters': [for (final f in fieldFilters) f.toJson()],
        'sort_desc': sortDesc,
        'limit': limit,
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    return _recordPageOf(data);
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
    await _call(
      op: PouchV4Op.recordDelete,
      pouchId: pouchId,
      scope: scope,
      fields: <String, dynamic>{
        'collection': collection,
        'record_id': recordId,
        'expected_version': expectedVersion == null
            ? 'any'
            : _encodeExpectedVersion(expectedVersion),
        'retain_trash': retainTrash,
      },
    );
  }

  @override
  Future<PouchChangesPage> changesPull({
    required String pouchId,
    int sinceSeq = 0,
    int limit = 500,
  }) async {
    final data = await _call(
      op: PouchV4Op.changesPull,
      pouchId: pouchId,
      fields: <String, dynamic>{
        'since_seq': sinceSeq,
        'limit': limit,
      },
    );
    return PouchChangesPage.fromJson(data);
  }

  @override
  Future<List<PouchRecallHit>> recallSearch({
    required String pouchId,
    required PouchRecallQuery query,
  }) async {
    final data = await _call(
      op: PouchV4Op.recallSearch,
      pouchId: pouchId,
      fields: query.toFrameFields(),
    );
    return _recallHitsOf(data);
  }

  @override
  Future<PouchRecallSummary> recallSummary({
    required String pouchId,
    required String uri,
  }) async {
    final data = await _call(
      op: PouchV4Op.recallSearch,
      pouchId: pouchId,
      fields: <String, dynamic>{
        'action': 'summary',
        'uri': uri,
      },
    );
    return PouchRecallSummary.fromJson(data);
  }

  @override
  Future<PouchRecallChunk> recallChunk({
    required String pouchId,
    required String uri,
    required int chunkIndex,
  }) async {
    final data = await _call(
      op: PouchV4Op.recallSearch,
      pouchId: pouchId,
      fields: <String, dynamic>{
        'action': 'chunk',
        'uri': uri,
        'chunk_index': chunkIndex,
      },
    );
    return PouchRecallChunk.fromJson(data);
  }

  Future<Map<String, dynamic>> _call({
    required String op,
    required String pouchId,
    PouchScope? scope,
    Map<String, dynamic> fields = const {},
    Duration? timeout,
  }) async {
    final reqId = 'p-${_uuid.v4()}';
    final effectiveTimeout = timeout ?? _timeout;
    final done = Completer<Map<String, dynamic>>();
    final sub = _events.listen((event) {
      if (done.isCompleted) return;
      if (event.peerId != peerId) return;
      final type = event.type;
      if (type == 'peer_busy') {
        final busyId = event.data['request_id'];
        if (busyId is String && busyId.isNotEmpty && busyId != reqId) return;
        final message = (event.data['message'] as String?)?.trim();
        done.completeError(StoreException(
          StoreError.masterOffline,
          message != null && message.isNotEmpty ? message : '主机正忙，请稍后重试',
        ));
        return;
      }
      if (type != kStoreControlType) return;
      final data = event.data;
      if (data['req_id'] != reqId) return;
      final responseOp = data['op'] as String?;
      if (responseOp == PouchV4Op.result) {
        final payload = data['data'];
        done.complete(payload is Map
            ? Map<String, dynamic>.from(payload)
            : <String, dynamic>{});
      } else if (responseOp == PouchV4Op.error) {
        done.completeError(StoreException(
          (data['code'] as String?)?.trim().isNotEmpty == true
              ? data['code'] as String
              : StoreError.internal,
          (data['message'] as String?) ?? '',
        ));
      }
    });
    try {
      final sent = await _send(
        peerId,
        pouchRequestFrame(
          op: op,
          reqId: reqId,
          pouchId: pouchId,
          scope: scope,
          fields: fields,
        ),
      ).timeout(effectiveTimeout, onTimeout: () => false);
      if (!sent) {
        throw StoreException(StoreError.masterOffline, '连不上这台主机');
      }
      return await done.future.timeout(
        effectiveTimeout,
        onTimeout: () => throw StoreException(
          StoreError.masterOffline,
          '$op 超时',
        ),
      );
    } finally {
      await sub.cancel();
    }
  }
}

/// 构造一条 Pouch v4 请求帧（配对通道与本机 `pouch.sock` 共用同一份字段）。
Map<String, dynamic> pouchRequestFrame({
  required String op,
  required String reqId,
  required String pouchId,
  PouchScope? scope,
  Map<String, dynamic> fields = const <String, dynamic>{},
}) =>
    <String, dynamic>{
      'type': kStoreControlType,
      'ns': kStoreControlType,
      'op': op,
      'v': kPouchProtocolVersionV4,
      'req_id': reqId,
      'request_id': reqId,
      'pouch_id': pouchId,
      if (scope != null) 'scope': scope.id,
      ...fields,
    };

/// 编码 `expected_version`（对齐 Rust `v4::protocol.rs::parse_expected_version`）：
/// - `null` 或 `<= 0` → `"missing"`（Rust 对 Doc/Blob 禁止 `"any"`，必须声明期望版本）
/// - `> 0` → 精确版本整数
Object _encodeExpectedVersion(int? expectedVersion) {
  if (expectedVersion == null || expectedVersion <= 0) return 'missing';
  return expectedVersion;
}

/// begin 之后任一步失败，主动撤掉本次在途上传，立刻归还上传槽位。
Future<void> abortInFlightUpload(
  Future<void> Function(String op, Map<String, dynamic> fields) send,
  String uploadId,
) async {
  try {
    await send(PouchV4Op.uploadAbort, <String, dynamic>{'upload_id': uploadId});
  } catch (_) {}
}

List<PouchScopeInfo> _scopeInfosOf(Map<String, dynamic> data) {
  final raw = data['scopes'] as List? ?? const [];
  final out = <PouchScopeInfo>[];
  for (final item in raw) {
    if (item is Map) {
      final info = PouchScopeInfo.fromJson(Map<String, dynamic>.from(item));
      if (info.id.isNotEmpty) out.add(info);
    } else if (item is String && item.trim().isNotEmpty) {
      final id = item.trim();
      final parsed = PouchScope.tryParse(id);
      out.add(PouchScopeInfo(
        id: id,
        isolation: parsed?.isolation.wire ?? 'workspace',
        domain: parsed?.domain ?? '',
        ownerId: parsed?.ownerId ?? '',
        parent: parsed?.parentId,
      ));
    }
  }
  return out;
}

PouchListPage _pageOf(Map<String, dynamic> data) {
  final raw = data['entries'] as List? ?? const [];
  final next = (data['next_cursor'] as String?)?.trim() ?? '';
  return PouchListPage(
    entries: <StoreEntry>[
      for (final item in raw)
        if (item is Map) StoreEntry.fromJson(Map<String, dynamic>.from(item)),
    ],
    nextCursor: next.isEmpty ? null : next,
  );
}

PouchRecordPage _recordPageOf(Map<String, dynamic> data) {
  final raw = data['records'] as List? ?? const [];
  final next = (data['next_cursor'] as String?)?.trim() ?? '';
  return PouchRecordPage(
    records: <PouchRecord>[
      for (final item in raw)
        if (item is Map) PouchRecord.fromJson(Map<String, dynamic>.from(item)),
    ],
    nextCursor: next.isEmpty ? null : next,
  );
}

List<PouchRecallHit> _recallHitsOf(Map<String, dynamic> data) {
  final raw = data['hits'] as List? ?? const [];
  return <PouchRecallHit>[
    for (final item in raw)
      if (item is Map) PouchRecallHit.fromJson(Map<String, dynamic>.from(item)),
  ];
}

List<Map<String, dynamic>> _recallHitsToSearchRows(
  List<PouchRecallHit> hits, {
  String prefix = '',
  String scopeId = '',
}) {
  final out = <Map<String, dynamic>>[];
  for (final hit in hits) {
    if (hit.isRecord) continue;
    // recall 的 scope 过滤本身含子 scope；单 scope 搜索必须在这里收紧，
    // 否则命中的 path 会被拿回当前 scope 打开。
    if (scopeId.isNotEmpty && hit.scope != scopeId) continue;
    final path = hit.pathOrKey;
    if (prefix.isNotEmpty &&
        path != prefix &&
        !path.startsWith('$prefix/')) {
      continue;
    }
    out.add(<String, dynamic>{
      'path': path,
      'scope': hit.scope,
      'uri': hit.uri,
      'title': hit.title,
      'kind': hit.kind.isEmpty ? 'file' : hit.kind,
      'size': 0,
      'sha256': '',
      'mtime_ms': hit.mtimeMs,
      'score': hit.score,
    });
  }
  return out;
}

int _pathSearchScore(String name, String path, String token) {
  if (name == token) return 500;
  if (name.startsWith(token)) return 400;
  if (name.contains(token)) return 300;
  if (path.contains(token)) return 100;
  return 0;
}

/// 走本机 hub 的并发 Unix socket（`pouch.sock`，v4 协议）。
class LocalPouchSocketTransport
    implements PouchScopeTransport, PouchV4Transport, PouchScopeSearchTransport {
  LocalPouchSocketTransport({
    required this.socketPath,
    required this.pouchId,
    this.timeout = const Duration(seconds: 20),
  });

  final String socketPath;
  final String pouchId;
  final Duration timeout;
  final _uuid = const Uuid();
  Socket? _socket;
  StreamIterator<String>? _lines;
  Future<void> _serial = Future<void>.value();

  static const chunkSize = HubPouchScopeTransport.chunkSize;

  @override
  Future<PouchListPage> list({
    required String pouchId,
    required PouchScope scope,
    String? prefix,
    int limit = 1000,
    String? cursor,
  }) async {
    final data = await _call(
      PouchV4Op.entryList,
      scope,
      fields: <String, dynamic>{
        if (prefix != null && prefix.isNotEmpty) 'prefix': prefix,
        'limit': limit,
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    return _pageOf(data);
  }

  @override
  Future<List<Map<String, dynamic>>> search({
    required String pouchId,
    required PouchScope scope,
    required String query,
    String? prefix,
    int limit = 200,
  }) async {
    final hits = await recallSearch(
      pouchId: pouchId,
      query: PouchRecallQuery(
        query: query,
        scope: scope.id,
        exactScope: true,
        limit: limit,
      ),
    );
    final normPrefix = (prefix ?? '').trim().replaceAll(RegExp(r'^/+|/+$'), '');
    return _recallHitsToSearchRows(
      hits,
      prefix: normPrefix,
      scopeId: scope.id,
    );
  }

  @override
  Future<Uint8List?> read({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async {
    final out = BytesBuilder(copy: false);
    var offset = 0;
    while (true) {
      final Map<String, dynamic> data;
      try {
        data = await _call(
          PouchV4Op.entryRead,
          scope,
          fields: <String, dynamic>{
            'path': path,
            'offset': offset,
            'length': chunkSize,
          },
        );
      } on StoreException catch (e) {
        if (e.code == StoreError.notFound) return null;
        rethrow;
      }
      final encoded = data['data'] as String? ?? '';
      final bytes = encoded.isEmpty ? Uint8List(0) : base64Decode(encoded);
      if (bytes.isNotEmpty) out.add(bytes);
      final size = (data['size'] as num?)?.toInt() ?? 0;
      final eof = data['eof'] == true;
      offset += bytes.length;
      if (eof || bytes.isEmpty || offset >= size) break;
    }
    return out.takeBytes();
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
    final normalized = normalizeStorePath(path);
    final begin = await _call(
      PouchV4Op.uploadBegin,
      scope,
      fields: <String, dynamic>{'path': normalized, 'size': bytes.length},
    );
    final uploadId = (begin['upload_id'] as String?)?.trim() ?? '';
    if (uploadId.isEmpty) {
      throw StoreException(StoreError.internal, 'upload.begin 没有 upload_id');
    }
    try {
      var offset = 0;
      do {
        final end = (offset + chunkSize) > bytes.length
            ? bytes.length
            : offset + chunkSize;
        await _call(
          PouchV4Op.uploadChunk,
          scope,
          fields: <String, dynamic>{
            'upload_id': uploadId,
            'offset': offset,
            'data': base64Encode(bytes.sublist(offset, end)),
          },
        );
        offset = end;
      } while (offset < bytes.length);
      await _call(
        PouchV4Op.uploadCommit,
        scope,
        fields: <String, dynamic>{
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'upload_id': uploadId,
              'class': pouchClass.wire,
              'kind': kind,
              if (title.isNotEmpty) 'title': title,
              if (mime.isNotEmpty) 'mime': mime,
              if (metaJson != null) 'meta_json': metaJson,
              'expected_version': _encodeExpectedVersion(expectedVersion),
              if (retainTrash != null) 'retain_trash': retainTrash,
            },
          ],
        },
      );
    } catch (_) {
      await abortInFlightUpload(
        (op, fields) async {
          await _call(
            op,
            scope,
            fields: fields,
            timeoutOverride: const Duration(seconds: 2),
          );
        },
        uploadId,
      );
      rethrow;
    }
  }

  @override
  Future<void> delete({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async {
    await _call(
      PouchV4Op.entryDelete,
      scope,
      fields: <String, dynamic>{'path': normalizeStorePath(path)},
    );
  }

  @override
  Future<List<String>> scopes({
    required String pouchId,
    required String prefix,
  }) async {
    final items = await listScopesDetailed(
      pouchId: pouchId,
      prefix: prefix.isEmpty ? null : prefix,
    );
    return <String>[for (final s in items) s.id];
  }

  @override
  Future<List<PouchScopeInfo>> listScopesDetailed({
    required String pouchId,
    String? prefix,
    String? domain,
    String? parent,
    int? limit,
  }) async {
    final data = await _call(
      PouchV4Op.scopesList,
      null,
      fields: <String, dynamic>{
        if (prefix != null && prefix.isNotEmpty) 'prefix': prefix,
        if (domain != null && domain.isNotEmpty) 'domain': domain,
        if (parent != null && parent.isNotEmpty) 'parent': parent,
        if (limit != null) 'limit': limit,
      },
    );
    return _scopeInfosOf(data);
  }

  @override
  Future<PouchFileMeta?> meta({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async {
    try {
      final data = await _call(
        PouchV4Op.entryMeta,
        scope,
        fields: <String, dynamic>{'path': path},
      );
      return PouchFileMeta.fromJson(data);
    } on StoreException catch (e) {
      if (e.code == StoreError.notFound) return null;
      rethrow;
    }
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
    final data = await _call(
      PouchV4Op.recordPut,
      scope,
      fields: <String, dynamic>{
        'collection': collection,
        'record_id': recordId,
        'body_json': bodyJson,
        'expected_version': _encodeExpectedVersion(expectedVersion),
        if (status.isNotEmpty) 'status': status,
        if (title.isNotEmpty) 'title': title,
        if (sortKey != null) 'sort_key': sortKey,
        'retain_trash': retainTrash,
        'keep_existing_blob': keepExistingBlob,
        if (blobBytes != null) 'blob_base64': base64Encode(blobBytes),
        if (indexedFields.isNotEmpty)
          'indexed_fields': [for (final f in indexedFields) f.toJson()],
      },
    );
    return (data['version'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<PouchRecord?> recordGet({
    required String pouchId,
    required PouchScope scope,
    required String collection,
    required String recordId,
  }) async {
    final data = await _call(
      PouchV4Op.recordGet,
      scope,
      fields: <String, dynamic>{
        'collection': collection,
        'record_id': recordId,
      },
    );
    final raw = data['record'];
    if (raw is! Map) return null;
    return PouchRecord.fromJson(Map<String, dynamic>.from(raw));
  }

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
    final data = await _call(
      PouchV4Op.recordQuery,
      scope,
      fields: <String, dynamic>{
        'collection': collection,
        if (status != null && status.isNotEmpty) 'status': status,
        if (fieldFilters.isNotEmpty)
          'field_filters': [for (final f in fieldFilters) f.toJson()],
        'sort_desc': sortDesc,
        'limit': limit,
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    return _recordPageOf(data);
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
    await _call(
      PouchV4Op.recordDelete,
      scope,
      fields: <String, dynamic>{
        'collection': collection,
        'record_id': recordId,
        'expected_version': expectedVersion == null
            ? 'any'
            : _encodeExpectedVersion(expectedVersion),
        'retain_trash': retainTrash,
      },
    );
  }

  @override
  Future<PouchChangesPage> changesPull({
    required String pouchId,
    int sinceSeq = 0,
    int limit = 500,
  }) async {
    final data = await _call(
      PouchV4Op.changesPull,
      null,
      fields: <String, dynamic>{
        'since_seq': sinceSeq,
        'limit': limit,
      },
    );
    return PouchChangesPage.fromJson(data);
  }

  @override
  Future<List<PouchRecallHit>> recallSearch({
    required String pouchId,
    required PouchRecallQuery query,
  }) async {
    final data = await _call(
      PouchV4Op.recallSearch,
      null,
      fields: query.toFrameFields(),
    );
    return _recallHitsOf(data);
  }

  @override
  Future<PouchRecallSummary> recallSummary({
    required String pouchId,
    required String uri,
  }) async {
    final data = await _call(
      PouchV4Op.recallSearch,
      null,
      fields: <String, dynamic>{
        'action': 'summary',
        'uri': uri,
      },
    );
    return PouchRecallSummary.fromJson(data);
  }

  @override
  Future<PouchRecallChunk> recallChunk({
    required String pouchId,
    required String uri,
    required int chunkIndex,
  }) async {
    final data = await _call(
      PouchV4Op.recallSearch,
      null,
      fields: <String, dynamic>{
        'action': 'chunk',
        'uri': uri,
        'chunk_index': chunkIndex,
      },
    );
    return PouchRecallChunk.fromJson(data);
  }

  Future<Map<String, dynamic>> _call(
    String op,
    PouchScope? scope, {
    Map<String, dynamic> fields = const <String, dynamic>{},
    Duration? timeoutOverride,
  }) {
    // SocketV4 支持单连接多帧；所有请求串行复用一条连接，避免每个 64 KiB
    // 上传分片都重新 connect 并让 Hub 起一个 OS 线程。
    return _serialized(
      () => _callOnce(
        op,
        scope,
        fields: fields,
        timeoutOverride: timeoutOverride,
        allowReconnect: true,
      ),
    );
  }

  Future<T> _serialized<T>(Future<T> Function() action) async {
    final previous = _serial;
    final release = Completer<void>();
    _serial = release.future;
    await previous;
    try {
      return await action();
    } finally {
      release.complete();
    }
  }

  Future<void> _resetConnection() async {
    final lines = _lines;
    _lines = null;
    _socket?.destroy();
    _socket = null;
    if (lines != null) {
      await lines.cancel();
    }
  }

  Future<void> close() => _serialized(_resetConnection);

  Future<Map<String, dynamic>> _callOnce(
    String op,
    PouchScope? scope, {
    required Map<String, dynamic> fields,
    Duration? timeoutOverride,
    required bool allowReconnect,
  }) async {
    final effectiveTimeout = timeoutOverride ?? timeout;
    final reqId = 'l-${_uuid.v4()}';
    try {
      var socket = _socket;
      if (socket == null || _lines == null) {
        try {
          socket = await Socket.connect(
            InternetAddress(socketPath, type: InternetAddressType.unix),
            0,
            timeout: effectiveTimeout,
          );
        } catch (e) {
          throw StoreException(StoreError.masterOffline, '连不上本机 hub：$e');
        }
        _socket = socket;
        _lines = StreamIterator<String>(
          socket
              .cast<List<int>>()
              .transform(utf8.decoder)
              .transform(const LineSplitter()),
        );
      }
      socket.add(utf8.encode('${jsonEncode(pouchRequestFrame(
        op: op,
        reqId: reqId,
        pouchId: pouchId,
        scope: scope,
        fields: fields,
      ))}\n'));
      await socket.flush().timeout(
        effectiveTimeout,
        onTimeout: () => throw StoreException(
          StoreError.masterOffline,
          '$op 发送超时',
        ),
      );
      final hasLine = await _lines!
          .moveNext()
          .timeout(
            effectiveTimeout,
            onTimeout: () => throw StoreException(
              StoreError.masterOffline,
              '$op 超时',
            ),
          );
      if (!hasLine) {
        throw const _PouchSocketDisconnected();
      }
      Object? decoded;
      try {
        decoded = jsonDecode(_lines!.current);
      } catch (_) {
        throw const _PouchSocketProtocolError('hub 回包不是 JSON');
      }
      if (decoded is! Map) {
        throw const _PouchSocketProtocolError('hub 回包不是对象');
      }
      final reply = Map<String, dynamic>.from(decoded);
      if (reply['req_id'] != reqId) {
        throw const _PouchSocketProtocolError('hub 回包 req_id 不匹配');
      }
      final responseOp = reply['op'] as String?;
      if (responseOp == PouchV4Op.result) {
        final payload = reply['data'];
        return payload is Map
            ? Map<String, dynamic>.from(payload)
            : <String, dynamic>{};
      }
      final code = (reply['code'] as String?)?.trim() ?? '';
      throw StoreException(
        code.isEmpty ? StoreError.internal : code,
        (reply['message'] as String?) ?? '',
      );
    } catch (e) {
      if (e is StoreException) {
        if (e.code == StoreError.masterOffline) {
          await _resetConnection();
        }
        rethrow;
      }
      final reconnectable = e is SocketException || e is _PouchSocketDisconnected;
      final mustReset = reconnectable ||
          e is _PouchSocketProtocolError;
      if (mustReset) {
        await _resetConnection();
      }
      if (allowReconnect && reconnectable) {
        return _callOnce(
          op,
          scope,
          fields: fields,
          timeoutOverride: timeoutOverride,
          allowReconnect: false,
        );
      }
      if (e is SocketException || e is _PouchSocketDisconnected) {
        throw StoreException(StoreError.masterOffline, '本机 hub 断开了连接');
      }
      if (e is _PouchSocketProtocolError) {
        throw StoreException(StoreError.internal, e.message);
      }
      rethrow;
    }
  }
}

class _PouchSocketDisconnected implements Exception {
  const _PouchSocketDisconnected();
}

class _PouchSocketProtocolError implements Exception {
  const _PouchSocketProtocolError(this.message);
  final String message;
}

/// 当前登录的袋子 + 主机通道；没登录返回 null。
Future<HubPouchScopeTransport?> activeHubPouchTransport() async {
  final session = await PouchSessionStore.readActive();
  if (session == null || session.hostPeerId.isEmpty) return null;
  return HubPouchScopeTransport(
    peerId: session.hostPeerId,
    send: (peerId, frame) =>
        PeerConnectionManager.instance.sendControl(peerId, frame),
  );
}

/// Pouch v4 读写、查询、召回与本地镜像统一入口。
class PouchScopeStore {
  PouchScopeStore({
    required this.transport,
    required this.pouchId,
    this.blobCache,
    this.mirrorDb,
  });

  final PouchScopeTransport transport;

  /// 当前袋子的 id（帧里的 `pouch_id`，也是地址的第一段）。
  final String pouchId;

  /// 可选本地 LRU 磁盘缓存（按 sha256 读穿缓存）。
  final PouchBlobCache? blobCache;

  /// 可选本地只读元数据镜像（断网只读兜底 + `changes.pull` 追平）。
  final PouchMirrorDb? mirrorDb;

  PouchV4Transport? get _v4 =>
      transport is PouchV4Transport ? transport as PouchV4Transport : null;

  bool _searchOpUnsupported = false;
  Future<({int appliedRows, int headSeq, bool epochReset})>?
      _mirrorSyncInFlight;

  final Map<String, ({List<StoreEntry> files, int atMs})> _fallbackSearchLists =
      <String, ({List<StoreEntry> files, int atMs})>{};
  static const int _fallbackSearchTtlMs = 30 * 1000;
  static const int _fallbackSearchCacheLimit = 4;

  void clearSearchCache() => _fallbackSearchLists.clear();

  /// 列 `scope` 下 [path] 这一层的子项（目录折叠成一条）。
  ///
  /// 联网成功时自动写入 [mirrorDb]；当主机离线且挂载了 [mirrorDb] 时自动退回本地只读镜像。
  Future<List<StoreEntry>> listChildren(
    PouchScope scope, {
    String path = '',
    int limit = 1000,
  }) async {
    final prefix = path.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    try {
      final flat = <StoreEntry>[];
      String? cursor;
      do {
        final page = await transport.list(
          pouchId: pouchId,
          scope: scope,
          prefix: prefix.isEmpty ? null : prefix,
          limit: limit,
          cursor: cursor,
        );
        flat.addAll(page.entries);
        if (page.entries.isEmpty) break;
        cursor = page.nextCursor;
      } while (cursor != null && cursor.isNotEmpty);
      final mirror = mirrorDb;
      if (mirror != null) {
        unawaited(mirror.cacheEntries(
          scope.id,
          flat,
          prefix: prefix,
          replaceRange: true,
        ));
      }
      return foldScopeListing(flat, path: prefix);
    } on StoreException catch (e) {
      final mirror = mirrorDb;
      if (e.code == StoreError.masterOffline && mirror != null) {
        final cached = await mirror.listEntries(scope.id, prefix: prefix);
        return foldScopeListing(cached, path: prefix);
      }
      rethrow;
    }
  }

  /// 列 [prefix] 开头的 scope ID 列表；离线且有 [mirrorDb] 时回退本地镜像。
  Future<List<String>> scopes(String prefix) async {
    final v4 = _v4;
    try {
      if (v4 != null) {
        final infos = await v4.listScopesDetailed(
          pouchId: pouchId,
          prefix: prefix.isEmpty ? null : prefix,
        );
        final mirror = mirrorDb;
        if (mirror != null) {
          unawaited(mirror.cacheScopes(infos, replaceAll: prefix.isEmpty));
        }
        return <String>[for (final s in infos) s.id];
      }
      return await transport.scopes(pouchId: pouchId, prefix: prefix);
    } on StoreException catch (e) {
      final mirror = mirrorDb;
      if (e.code == StoreError.masterOffline && mirror != null) {
        final cached = await mirror.listScopes(
          prefix: prefix.isEmpty ? null : prefix,
        );
        return <String>[for (final s in cached) s.id];
      }
      rethrow;
    }
  }

  /// 列带完整隔离与领域信息的 Scope 列表。
  Future<List<PouchScopeInfo>> listScopesDetailed({
    String? prefix,
    String? domain,
    String? parent,
    int? limit,
  }) async {
    final v4 = _v4;
    if (v4 == null) {
      final ids = await transport.scopes(
        pouchId: pouchId,
        prefix: prefix ?? '',
      );
      return <PouchScopeInfo>[
        for (final id in ids)
          PouchScopeInfo(
            id: id,
            isolation: PouchScope.tryParse(id)?.isolation.wire ?? 'workspace',
            domain: PouchScope.tryParse(id)?.domain ?? '',
            ownerId: PouchScope.tryParse(id)?.ownerId ?? '',
            parent: PouchScope.tryParse(id)?.parentId,
          ),
      ];
    }
    try {
      final infos = await v4.listScopesDetailed(
        pouchId: pouchId,
        prefix: prefix,
        domain: domain,
        parent: parent,
        limit: limit,
      );
      final mirror = mirrorDb;
      if (mirror != null) {
        unawaited(mirror.cacheScopes(
          infos,
          replaceAll: prefix == null && domain == null && parent == null,
        ));
      }
      return infos;
    } on StoreException catch (e) {
      final mirror = mirrorDb;
      if (e.code == StoreError.masterOffline && mirror != null) {
        return mirror.listScopes(prefix: prefix, domain: domain);
      }
      rethrow;
    }
  }

  /// 这个 scope 里最近改过的文件（新→旧）。
  Future<List<StoreEntry>> recentFiles(
    PouchScope scope, {
    int limit = 20,
  }) async {
    try {
      final flat = <StoreEntry>[];
      String? cursor;
      do {
        final page = await transport.list(
          pouchId: pouchId,
          scope: scope,
          limit: 1000,
          cursor: cursor,
        );
        flat.addAll(page.entries);
        if (page.entries.isEmpty) break;
        cursor = page.nextCursor;
      } while (cursor != null && cursor.isNotEmpty);
      final mirror = mirrorDb;
      if (mirror != null) {
        unawaited(mirror.cacheEntries(scope.id, flat, replaceRange: true));
      }
      return recentScopeFiles(flat, limit: limit);
    } on StoreException catch (e) {
      final mirror = mirrorDb;
      if (e.code == StoreError.masterOffline && mirror != null) {
        final cached = await mirror.recentEntries(scope.id, limit: limit);
        return recentScopeFiles(cached, limit: limit);
      }
      rethrow;
    }
  }

  /// 平铺列出 scope 里的文件。
  Future<List<StoreEntry>> listFiles(
    PouchScope scope, {
    int scanLimit = 5000,
  }) async {
    final cap = scanLimit < 1 ? 1 : scanLimit;
    final out = <StoreEntry>[];
    String? cursor;
    while (out.length < cap) {
      final page = await transport.list(
        pouchId: pouchId,
        scope: scope,
        limit: 1000,
        cursor: cursor,
      );
      for (final entry in page.entries) {
        if (entry.isDir) continue;
        out.add(entry);
        if (out.length >= cap) break;
      }
      cursor = page.nextCursor;
      if (cursor == null || cursor.isEmpty) break;
    }
    return out;
  }

  /// 跨 Scope 统一召回检索（优先走 Hub `recall.search`；离线有镜像时自动回退本地搜索）。
  Future<List<PouchRecallHit>> recallSearch(PouchRecallQuery query) async {
    final v4 = _v4;
    if (v4 != null) {
      try {
        return await v4.recallSearch(pouchId: pouchId, query: query);
      } on StoreException catch (e) {
        final mirror = mirrorDb;
        if (e.code == StoreError.masterOffline && mirror != null) {
          return mirror.searchOffline(
            query.query ?? '',
            scope: query.scope,
            limit: query.limit,
          );
        }
        rethrow;
      }
    }
    final mirror = mirrorDb;
    if (mirror != null) {
      return mirror.searchOffline(
        query.query ?? '',
        scope: query.scope,
        limit: query.limit,
      );
    }
    return const <PouchRecallHit>[];
  }

  /// L1 渐进披露：获取单条命中的摘要与块数。
  Future<PouchRecallSummary> recallSummary(String uri) {
    final v4 = _v4;
    if (v4 == null) {
      throw StoreException(StoreError.badOp, 'transport does not support recall');
    }
    return v4.recallSummary(pouchId: pouchId, uri: uri);
  }

  /// L1 渐进披露：读取指定分块正文。
  Future<PouchRecallChunk> recallChunk(String uri, int chunkIndex) {
    final v4 = _v4;
    if (v4 == null) {
      throw StoreException(StoreError.badOp, 'transport does not support recall');
    }
    return v4.recallChunk(pouchId: pouchId, uri: uri, chunkIndex: chunkIndex);
  }

  /// 单 Scope 搜索（兼容原有签名，优先走 `recall.search` / `search` transport）。
  Future<List<StoreEntry>> search(
    PouchScope scope, {
    required String query,
    String prefix = '',
    int limit = 200,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const <StoreEntry>[];
    final cap = limit.clamp(1, 500);
    final searchTransport = transport is PouchScopeSearchTransport
        ? transport as PouchScopeSearchTransport
        : null;
    if (!_searchOpUnsupported && searchTransport != null) {
      try {
        final rows = await searchTransport.search(
          pouchId: pouchId,
          scope: scope,
          query: q,
          prefix: prefix,
          limit: cap,
        );
        return <StoreEntry>[
          for (final row in rows)
            if ((row['path'] as String? ?? '').trim().isNotEmpty &&
                ((row['scope'] as String?) ?? scope.id) == scope.id)
              StoreEntry.fromJson(row),
        ];
      } on StoreException catch (e) {
        if (e.code != StoreError.badOp) rethrow;
        _searchOpUnsupported = true;
      }
    }

    final tokens = q
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .take(8)
        .toList();
    if (tokens.isEmpty) return const <StoreEntry>[];
    final normalizedPrefix = prefix.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final now = DateTime.now().millisecondsSinceEpoch;
    final cached = _fallbackSearchLists[scope.id];
    var files = cached != null && now - cached.atMs < _fallbackSearchTtlMs
        ? cached.files
        : null;
    if (files == null) {
      files = await listFiles(scope);
      _rememberFallbackList(scope.id, files);
    }
    final scored = <({StoreEntry entry, int score})>[];
    for (final entry in files) {
      if (normalizedPrefix.isNotEmpty &&
          entry.path != normalizedPrefix &&
          !entry.path.startsWith('$normalizedPrefix/')) {
        continue;
      }
      final path = entry.path.toLowerCase();
      final name = path.split('/').last;
      var score = 0;
      var matched = true;
      for (final token in tokens) {
        final tokenScore = _pathSearchScore(name, path, token);
        if (tokenScore <= 0) {
          matched = false;
          break;
        }
        score += tokenScore;
      }
      if (matched) scored.add((entry: entry, score: score));
    }
    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return b.entry.mtimeMs.compareTo(a.entry.mtimeMs);
    });
    return <StoreEntry>[for (final item in scored.take(cap)) item.entry];
  }

  void _rememberFallbackList(String scopeId, List<StoreEntry> files) {
    _fallbackSearchLists.remove(scopeId);
    _fallbackSearchLists[scopeId] = (
      files: files,
      atMs: DateTime.now().millisecondsSinceEpoch,
    );
    while (_fallbackSearchLists.length > _fallbackSearchCacheLimit) {
      _fallbackSearchLists.remove(_fallbackSearchLists.keys.first);
    }
  }

  /// 读一份文件；如果传入已知 [knownSha256] 且命中本地 [blobCache] 则直接返回缓存，
  /// 未命中则从 Hub 拉取并自动写入 [blobCache]。不存在返回 null。
  Future<Uint8List?> read(
    PouchScope scope,
    String path, {
    String? knownSha256,
  }) async {
    final cache = blobCache;
    if (cache != null &&
        knownSha256 != null &&
        PouchBlobCache.isValidSha256(knownSha256)) {
      final hit = await cache.get(knownSha256);
      if (hit != null) return hit;
    }
    final bytes = await transport.read(
      pouchId: pouchId,
      scope: scope,
      path: path,
    );
    if (bytes != null && cache != null) {
      try {
        await cache.put(bytes);
      } catch (_) {}
    }
    return bytes;
  }

  /// 一份文件的元数据（含版本号）；不存在返回 null。
  Future<PouchFileMeta?> meta(PouchScope scope, String path) =>
      transport.meta(pouchId: pouchId, scope: scope, path: path);

  /// 写一份文件，返回它的 v4 地址。
  Future<String> write(
    PouchScope scope,
    String path,
    Uint8List bytes, {
    int? expectedVersion,
    PouchClass pouchClass = PouchClass.doc,
    String kind = 'file',
    String title = '',
    String mime = '',
    Map<String, dynamic>? metaJson,
    bool? retainTrash,
  }) async {
    final normalized = scopeStorePath(path);
    Future<void> doWrite(int? ver) async {
      final v4 = _v4;
      if (v4 != null) {
        await v4.writeEntry(
          pouchId: pouchId,
          scope: scope,
          path: normalized,
          bytes: bytes,
          expectedVersion: ver,
          pouchClass: pouchClass,
          kind: kind,
          title: title,
          mime: mime,
          metaJson: metaJson,
          retainTrash: retainTrash,
        );
      } else {
        await transport.write(
          pouchId: pouchId,
          scope: scope,
          path: normalized,
          bytes: bytes,
          expectedVersion: ver,
        );
      }
    }

    try {
      await doWrite(expectedVersion);
    } on StoreException catch (e) {
      // 调用方未显式传 expectedVersion（null）时，首次按 missing 写入若发现文件已存在，
      // 自动拉一次 meta 版本再执行 CAS 覆盖；显式传了版本号则原样抛冲突。
      if (expectedVersion == null && e.code == StoreError.versionConflict) {
        final current = await meta(scope, normalized);
        if (current != null) {
          await doWrite(current.version);
        } else {
          rethrow;
        }
      } else {
        rethrow;
      }
    }
    final cache = blobCache;
    if (cache != null) {
      try {
        await cache.put(bytes);
      } catch (_) {}
    }
    return uriFor(scope, normalized).format();
  }

  Future<void> delete(PouchScope scope, String path) => transport.delete(
        pouchId: pouchId,
        scope: scope,
        path: scopeStorePath(path),
      );

  // ── 内置统一 records 集合原语 ──────────────────────────────────────────────

  Future<int> recordPut(
    PouchScope scope,
    String collection,
    String recordId,
    Object bodyJson, {
    int? expectedVersion,
    String status = '',
    String title = '',
    int? sortKey,
    bool retainTrash = true,
    bool keepExistingBlob = false,
    Uint8List? blobBytes,
    List<PouchRecordField> indexedFields = const <PouchRecordField>[],
  }) {
    final v4 = _v4;
    if (v4 == null) {
      throw StoreException(StoreError.badOp, 'transport does not support records');
    }
    return v4.recordPut(
      pouchId: pouchId,
      scope: scope,
      collection: collection,
      recordId: recordId,
      bodyJson: bodyJson,
      expectedVersion: expectedVersion,
      status: status,
      title: title,
      sortKey: sortKey,
      retainTrash: retainTrash,
      keepExistingBlob: keepExistingBlob,
      blobBytes: blobBytes,
      indexedFields: indexedFields,
    );
  }

  Future<PouchRecord?> recordGet(
    PouchScope scope,
    String collection,
    String recordId,
  ) {
    final v4 = _v4;
    if (v4 == null) {
      throw StoreException(StoreError.badOp, 'transport does not support records');
    }
    return v4.recordGet(
      pouchId: pouchId,
      scope: scope,
      collection: collection,
      recordId: recordId,
    );
  }

  Future<PouchRecordPage> recordQuery(
    PouchScope scope,
    String collection, {
    String? status,
    List<PouchFieldFilter> fieldFilters = const <PouchFieldFilter>[],
    bool sortDesc = true,
    int limit = 100,
    String? cursor,
  }) async {
    final v4 = _v4;
    if (v4 == null) {
      throw StoreException(StoreError.badOp, 'transport does not support records');
    }
    try {
      final page = await v4.recordQuery(
        pouchId: pouchId,
        scope: scope,
        collection: collection,
        status: status,
        fieldFilters: fieldFilters,
        sortDesc: sortDesc,
        limit: limit,
        cursor: cursor,
      );
      final mirror = mirrorDb;
      if (mirror != null &&
          cursor == null &&
          status == null &&
          fieldFilters.isEmpty) {
        unawaited(mirror.cacheRecords(
          scope.id,
          collection,
          page.records,
          replaceCollection: !page.hasMore,
        ));
      }
      return page;
    } on StoreException catch (e) {
      final mirror = mirrorDb;
      if (e.code == StoreError.masterOffline && mirror != null) {
        final cached = await mirror.queryRecords(
          scope.id,
          collection,
          status: status,
          limit: limit,
        );
        return PouchRecordPage(records: cached);
      }
      rethrow;
    }
  }

  Future<void> recordDelete(
    PouchScope scope,
    String collection,
    String recordId, {
    int? expectedVersion,
    bool retainTrash = true,
  }) {
    final v4 = _v4;
    if (v4 == null) {
      throw StoreException(StoreError.badOp, 'transport does not support records');
    }
    return v4.recordDelete(
      pouchId: pouchId,
      scope: scope,
      collection: collection,
      recordId: recordId,
      expectedVersion: expectedVersion,
      retainTrash: retainTrash,
    );
  }

  /// 消费 `changes.pull` 追平本地 [mirrorDb]；若 `epoch` 变化会自动重置镜像并重拉 Scope 列表。
  Future<({int appliedRows, int headSeq, bool epochReset})> syncMirror({
    int pageLimit = 500,
    int maxPages = 50,
  }) async {
    final running = _mirrorSyncInFlight;
    if (running != null) return running;
    final task = _syncMirrorInner(pageLimit: pageLimit, maxPages: maxPages);
    _mirrorSyncInFlight = task;
    return task.whenComplete(() {
      if (identical(_mirrorSyncInFlight, task)) {
        _mirrorSyncInFlight = null;
      }
    });
  }

  Future<({int appliedRows, int headSeq, bool epochReset})> _syncMirrorInner({
    required int pageLimit,
    required int maxPages,
  }) async {
    final mirror = mirrorDb;
    final v4 = _v4;
    if (mirror == null || v4 == null) {
      return (appliedRows: 0, headSeq: 0, epochReset: false);
    }
    var state = await mirror.readState();
    var totalApplied = 0;
    var epochReset = false;
    var pages = 0;
    while (pages < maxPages) {
      pages++;
      final page = await v4.changesPull(
        pouchId: pouchId,
        sinceSeq: state.headSeq,
        limit: pageLimit,
      );
      final res = await mirror.applyChanges(page);
      if (res.needsFullRefresh) {
        epochReset = true;
        final scopes = await v4.listScopesDetailed(pouchId: pouchId);
        await mirror.cacheScopes(scopes, replaceAll: true);
        state = await mirror.readState();
        pages = 0;
        continue;
      }
      totalApplied += res.appliedRows;
      state = await mirror.readState();
      if (page.rows.length < pageLimit || state.headSeq >= page.headSeq) {
        break;
      }
    }
    await _hydrateMirrorRecords(mirror, v4);
    return (
      appliedRows: totalApplied,
      headSeq: state.headSeq,
      epochReset: epochReset,
    );
  }

  Future<void> _hydrateMirrorRecords(
    PouchMirrorDb mirror,
    PouchV4Transport v4,
  ) async {
    final pending = await mirror.recordsNeedingHydration();
    for (final item in pending) {
      final scope = PouchScope.tryParse(item.scope);
      if (scope == null) continue;
      try {
        final record = await v4.recordGet(
          pouchId: pouchId,
          scope: scope,
          collection: item.collection,
          recordId: item.recordId,
        );
        if (record != null) {
          await mirror.cacheRecords(
            item.scope,
            item.collection,
            <PouchRecord>[record],
          );
        }
      } on StoreException {
        // 保持空壳，下一次 syncMirror 会继续尝试回源。
      }
    }
  }

  /// 这只袋子里某个 scope 的地址。
  PouchV2Uri uriFor(PouchScope scope, [String path = '']) =>
      PouchV2Uri(pouchId: pouchId, scope: scope.id, path: path);
}

/// scope 里的路径：允许调用方带前导 `/`（从地址里抄来的），其余按 store
/// 路径规则规范化（拒绝穿越与点段）。
String scopeStorePath(String path) =>
    normalizeStorePath(path.trim().replaceAll(RegExp(r'^/+'), ''));

/// 内部记账/占位条目：`.keep` 这类点开头的文件不进「最近」。
bool isInternalScopeFile(String path) =>
    path.split('/').where((s) => s.isNotEmpty).lastOrNull?.startsWith('.') ??
    false;

/// 一堆扁平条目里最近改过的文件（新→旧，最多 [limit] 条）。
List<StoreEntry> recentScopeFiles(
  Iterable<StoreEntry> entries, {
  int limit = 20,
}) {
  final files = entries
      .where((entry) => !entry.isDir && !isInternalScopeFile(entry.path))
      .toList()
    ..sort((a, b) {
      final byTime = b.mtimeMs.compareTo(a.mtimeMs);
      return byTime != 0 ? byTime : a.path.compareTo(b.path);
    });
  if (files.length > limit) return files.sublist(0, limit);
  return files;
}

/// hub 的 `entry.list` 回的是扁平路径；浏览器只要当前一层的子项。
List<StoreEntry> foldScopeListing(
  Iterable<StoreEntry> entries, {
  String path = '',
}) {
  final prefix = path.trim().replaceAll(RegExp(r'^/+|/+$'), '');
  final dirs = <String, int>{};
  final files = <StoreEntry>[];
  for (final entry in entries) {
    final entryPath = entry.path.trim().replaceAll(RegExp(r'^/+'), '');
    if (entryPath.isEmpty) continue;
    final String rest;
    if (prefix.isEmpty) {
      rest = entryPath;
    } else if (entryPath == prefix) {
      continue;
    } else if (entryPath.startsWith('$prefix/')) {
      rest = entryPath.substring(prefix.length + 1);
    } else {
      continue;
    }
    if (rest.isEmpty) continue;
    final slash = rest.indexOf('/');
    if (slash < 0) {
      if (!entry.isDir) files.add(entry);
      continue;
    }
    final name = rest.substring(0, slash);
    final childPath = prefix.isEmpty ? name : '$prefix/$name';
    final mtime = dirs[childPath];
    if (mtime == null || entry.mtimeMs > mtime) {
      dirs[childPath] = entry.mtimeMs;
    }
  }
  final out = <StoreEntry>[
    for (final item in dirs.entries)
      StoreEntry(
        path: item.key,
        size: 0,
        sha256: '',
        mtimeMs: item.value,
        kind: 'dir',
      ),
    ...files,
  ]..sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return a.path.compareTo(b.path);
    });
  return out;
}

/// Pouch v4 通用客户端数据模型（与 Rust `crates/pouch/src/v4/` 严格字段对齐）。
///
/// 独立为纯 Dart 文件，不依赖旧 `local_store.dart`，便于全仓彻底拆除旧双轨存储。
library;

/// store / pouch 协议错误（对应 Rust `PouchError`）。
class StoreException implements Exception {
  StoreException(this.code, [this.message = '']);

  final String code;
  final String message;

  @override
  String toString() => 'StoreException($code): $message';
}

/// Pouch v4 显式存储类别（对应 Rust `v4::Class`）。
enum PouchClass {
  doc('doc'),
  blob('blob'),
  log('log'),
  secret('secret'),
  cache('cache'),
  temp('temp');

  const PouchClass(this.wire);

  final String wire;

  static PouchClass parse(String? raw, {PouchClass fallback = PouchClass.doc}) {
    switch (raw) {
      case 'doc':
        return PouchClass.doc;
      case 'blob':
        return PouchClass.blob;
      case 'log':
        return PouchClass.log;
      case 'secret':
        return PouchClass.secret;
      case 'cache':
        return PouchClass.cache;
      case 'temp':
        return PouchClass.temp;
      default:
        return fallback;
    }
  }
}

/// list/meta 返回的文件/目录条目（兼容 v4 `entry.*` 字段）。
class StoreEntry {
  StoreEntry({
    required this.path,
    required this.size,
    required this.sha256,
    required this.mtimeMs,
    this.kind = 'file',
    this.pouchClass = PouchClass.doc,
    this.title = '',
    this.mime = '',
    this.version = 0,
    this.author = '',
    this.uri = '',
    this.metaJson,
  });

  final String path;
  final int size;
  final String sha256;
  final int mtimeMs;

  /// `'file'` | `'dir'` | 业务语义类型（如 `'image'` / `'markdown'`）。
  final String kind;
  final PouchClass pouchClass;
  final String title;
  final String mime;
  final int version;
  final String author;
  final String uri;
  final Map<String, dynamic>? metaJson;

  bool get isDir => kind == 'dir';

  Map<String, dynamic> toJson() => <String, dynamic>{
        'path': path,
        'size': size,
        'sha256': sha256,
        'mtime': mtimeMs,
        'mtime_ms': mtimeMs,
        if (kind != 'file') 'kind': kind,
        'class': pouchClass.wire,
        if (title.isNotEmpty) 'title': title,
        if (mime.isNotEmpty) 'mime': mime,
        if (version > 0) 'version': version,
        if (author.isNotEmpty) 'author': author,
        if (uri.isNotEmpty) 'uri': uri,
        if (metaJson != null) 'meta_json': metaJson,
      };

  factory StoreEntry.fromJson(Map<String, dynamic> json) {
    final rawMeta = json['meta_json'];
    return StoreEntry(
      path: json['path'] as String? ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      sha256: json['sha256'] as String? ?? '',
      mtimeMs: (json['mtime_ms'] as num?)?.toInt() ??
          (json['mtime'] as num?)?.toInt() ??
          0,
      kind: json['kind'] as String? ?? 'file',
      pouchClass: PouchClass.parse(json['class'] as String?),
      title: json['title'] as String? ?? '',
      mime: json['mime'] as String? ?? '',
      version: (json['version'] as num?)?.toInt() ?? 0,
      author: json['author'] as String? ?? '',
      uri: json['uri'] as String? ?? '',
      metaJson:
          rawMeta is Map ? Map<String, dynamic>.from(rawMeta) : null,
    );
  }
}

/// `scopes.list` 返回的 Scope 描述行。
class PouchScopeInfo {
  const PouchScopeInfo({
    required this.id,
    required this.isolation,
    required this.domain,
    required this.ownerId,
    this.parent,
    this.attrsJson,
    this.createdMs = 0,
  });

  final String id;
  final String isolation;
  final String domain;
  final String ownerId;
  final String? parent;
  final Map<String, dynamic>? attrsJson;
  final int createdMs;

  factory PouchScopeInfo.fromJson(Map<String, dynamic> json) {
    final rawAttrs = json['attrs_json'];
    return PouchScopeInfo(
      id: json['id'] as String? ?? '',
      isolation: json['isolation'] as String? ?? 'workspace',
      domain: json['domain'] as String? ?? '',
      ownerId: json['owner_id'] as String? ?? '',
      parent: json['parent'] as String?,
      attrsJson:
          rawAttrs is Map ? Map<String, dynamic>.from(rawAttrs) : null,
      createdMs: (json['created_ms'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 内置统一 `records` 集合原语单条记录（对应 Rust `v4::Record`）。
class PouchRecord {
  const PouchRecord({
    required this.scope,
    required this.collection,
    required this.recordId,
    required this.version,
    required this.status,
    required this.title,
    required this.sortKey,
    required this.bodyJson,
    this.blobObject,
    required this.createdMs,
    required this.updatedMs,
    required this.author,
  });

  final String scope;
  final String collection;
  final String recordId;
  final int version;
  final String status;
  final String title;
  final int sortKey;
  final Object? bodyJson;
  final String? blobObject;
  final int createdMs;
  final int updatedMs;
  final String author;

  Map<String, dynamic>? get bodyMap =>
      bodyJson is Map ? Map<String, dynamic>.from(bodyJson as Map) : null;

  factory PouchRecord.fromJson(Map<String, dynamic> json) => PouchRecord(
        scope: json['scope'] as String? ?? '',
        collection: json['collection'] as String? ?? '',
        recordId: json['record_id'] as String? ?? '',
        version: (json['version'] as num?)?.toInt() ?? 0,
        status: json['status'] as String? ?? '',
        title: json['title'] as String? ?? '',
        sortKey: (json['sort_key'] as num?)?.toInt() ?? 0,
        bodyJson: json['body_json'],
        blobObject: json['blob_object'] as String?,
        createdMs: (json['created_ms'] as num?)?.toInt() ?? 0,
        updatedMs: (json['updated_ms'] as num?)?.toInt() ?? 0,
        author: json['author'] as String? ?? '',
      );
}

/// `record.query` 分页结果。
class PouchRecordPage {
  const PouchRecordPage({required this.records, this.nextCursor});

  final List<PouchRecord> records;
  final String? nextCursor;

  bool get hasMore => (nextCursor ?? '').isNotEmpty;
}

/// `record.put` 的二级索引字段。
class PouchRecordField {
  const PouchRecordField.text(this.field, this.valText) : valNum = 0.0;
  const PouchRecordField.number(this.field, this.valNum) : valText = '';

  final String field;
  final String valText;
  final double valNum;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'field': field,
        'val_text': valText,
        'val_num': valNum,
      };
}

/// `record.query` 的二级索引过滤条件。
class PouchFieldFilter {
  const PouchFieldFilter.eqText(this.field, this.eqText)
      : eqNum = null,
        min = null,
        max = null;

  const PouchFieldFilter.eqNum(this.field, this.eqNum)
      : eqText = null,
        min = null,
        max = null;

  const PouchFieldFilter.rangeNum(this.field, {this.min, this.max})
      : eqText = null,
        eqNum = null;

  final String field;
  final String? eqText;
  final double? eqNum;
  final double? min;
  final double? max;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'field': field,
        if (eqText != null) 'eq_text': eqText,
        if (eqNum != null) 'eq_num': eqNum,
        if (min != null) 'min': min,
        if (max != null) 'max': max,
      };
}

/// `changes.pull` 单条变更行（对应 Rust `v4::ChangeRow`）。
class PouchChangeRow {
  const PouchChangeRow({
    required this.seq,
    required this.txId,
    required this.op,
    required this.scope,
    required this.target,
    required this.version,
    this.pouchClass,
    this.object,
    this.size,
    required this.atMs,
    required this.author,
  });

  final int seq;
  final String txId;
  final String op;
  final String scope;
  final String target;
  final int version;
  final String? pouchClass;
  final String? object;
  final int? size;
  final int atMs;
  final String author;

  factory PouchChangeRow.fromJson(Map<String, dynamic> json) => PouchChangeRow(
        seq: (json['seq'] as num?)?.toInt() ?? 0,
        txId: json['tx_id'] as String? ?? '',
        op: json['op'] as String? ?? '',
        scope: json['scope'] as String? ?? '',
        target: json['target'] as String? ?? '',
        version: (json['version'] as num?)?.toInt() ?? 0,
        pouchClass: json['class'] as String?,
        object: json['object'] as String?,
        size: (json['size'] as num?)?.toInt(),
        atMs: (json['at_ms'] as num?)?.toInt() ?? 0,
        author: json['author'] as String? ?? '',
      );
}

/// `changes.pull` 分页响应。
class PouchChangesPage {
  const PouchChangesPage({
    required this.rows,
    required this.headSeq,
    required this.epoch,
  });

  final List<PouchChangeRow> rows;
  final int headSeq;
  final int epoch;

  factory PouchChangesPage.fromJson(Map<String, dynamic> json) {
    final raw = json['rows'] as List? ?? const [];
    return PouchChangesPage(
      rows: <PouchChangeRow>[
        for (final item in raw)
          if (item is Map)
            PouchChangeRow.fromJson(Map<String, dynamic>.from(item)),
      ],
      headSeq: (json['head_seq'] as num?)?.toInt() ?? 0,
      epoch: (json['epoch'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 跨 Scope 统一召回查询参数（对应 Rust `RecallQuery`）。
class PouchRecallQuery {
  const PouchRecallQuery({
    this.query,
    this.scope,
    this.exactScope = false,
    this.domain,
    this.kind,
    this.status,
    this.tags = const <String>[],
    this.sinceMs,
    this.untilMs,
    this.level = 'L0',
    this.limit = 20,
  });

  final String? query;
  final String? scope;
  final bool exactScope;
  final String? domain;
  final String? kind;
  final String? status;
  final List<String> tags;
  final int? sinceMs;
  final int? untilMs;
  final String level;
  final int limit;

  Map<String, dynamic> toFrameFields() => <String, dynamic>{
        if (query != null && query!.trim().isNotEmpty) 'q': query!.trim(),
        if (scope != null && scope!.isNotEmpty) 'scope': scope,
        if (exactScope) 'exact_scope': true,
        if (domain != null && domain!.isNotEmpty) 'domain': domain,
        if (kind != null && kind!.isNotEmpty) 'kind': kind,
        if (status != null && status!.isNotEmpty) 'status': status,
        if (tags.isNotEmpty) 'tags': tags,
        if (sinceMs != null) 'since_ms': sinceMs,
        if (untilMs != null) 'until_ms': untilMs,
        'level': level,
        'limit': limit,
      };
}

/// 跨 Scope 统一召回单条命中（对应 Rust `RecallHit`）。
class PouchRecallHit {
  const PouchRecallHit({
    required this.uri,
    required this.sourceKind,
    required this.scope,
    required this.domain,
    required this.pathOrKey,
    required this.kind,
    required this.status,
    required this.title,
    required this.tags,
    required this.mtimeMs,
    required this.score,
    required this.snippet,
    this.summary,
    this.chunkCount,
    this.chunkText,
  });

  final String uri;
  final String sourceKind;
  final String scope;
  final String domain;
  final String pathOrKey;
  final String kind;
  final String status;
  final String title;
  final List<String> tags;
  final int mtimeMs;
  final double score;
  final String snippet;
  final String? summary;
  final int? chunkCount;
  final String? chunkText;

  bool get isRecord => sourceKind == 'record';

  factory PouchRecallHit.fromJson(Map<String, dynamic> json) {
    final rawTags = json['tags'] as List? ?? const [];
    return PouchRecallHit(
      uri: json['uri'] as String? ?? '',
      sourceKind: json['source_kind'] as String? ?? 'entry',
      scope: json['scope'] as String? ?? '',
      domain: json['domain'] as String? ?? '',
      pathOrKey: json['path_or_key'] as String? ?? '',
      kind: json['kind'] as String? ?? '',
      status: json['status'] as String? ?? '',
      title: json['title'] as String? ?? '',
      tags: <String>[
        for (final t in rawTags)
          if (t is String) t,
      ],
      mtimeMs: (json['mtime_ms'] as num?)?.toInt() ?? 0,
      score: (json['score'] as num?)?.toDouble() ?? 0.0,
      snippet: json['snippet'] as String? ?? '',
      summary: json['summary'] as String?,
      chunkCount: (json['chunk_count'] as num?)?.toInt(),
      chunkText: json['chunk_text'] as String?,
    );
  }
}

/// L1 摘要响应（`recall.search` + `action = "summary"`）。
class PouchRecallSummary {
  const PouchRecallSummary({
    required this.uri,
    required this.scope,
    required this.kind,
    required this.status,
    required this.title,
    required this.tags,
    required this.summary,
    required this.mtimeMs,
    required this.version,
    required this.chunkCount,
  });

  final String uri;
  final String scope;
  final String kind;
  final String status;
  final String title;
  final List<String> tags;
  final String summary;
  final int mtimeMs;
  final int version;
  final int chunkCount;

  factory PouchRecallSummary.fromJson(Map<String, dynamic> json) {
    final rawTags = json['tags'] as List? ?? const [];
    return PouchRecallSummary(
      uri: json['uri'] as String? ?? '',
      scope: json['scope'] as String? ?? '',
      kind: json['kind'] as String? ?? '',
      status: json['status'] as String? ?? '',
      title: json['title'] as String? ?? '',
      tags: <String>[
        for (final t in rawTags)
          if (t is String) t,
      ],
      summary: json['summary'] as String? ?? '',
      mtimeMs: (json['mtime_ms'] as num?)?.toInt() ?? 0,
      version: (json['version'] as num?)?.toInt() ?? 0,
      chunkCount: (json['chunk_count'] as num?)?.toInt() ?? 0,
    );
  }
}

/// L1 分块正文（`recall.search` + `action = "chunk"`）。
class PouchRecallChunk {
  const PouchRecallChunk({
    required this.uri,
    required this.chunkIndex,
    required this.byteStart,
    required this.byteEnd,
    required this.text,
  });

  final String uri;
  final int chunkIndex;
  final int byteStart;
  final int byteEnd;
  final String text;

  factory PouchRecallChunk.fromJson(Map<String, dynamic> json) =>
      PouchRecallChunk(
        uri: json['uri'] as String? ?? '',
        chunkIndex: (json['chunk_index'] as num?)?.toInt() ?? 0,
        byteStart: (json['byte_start'] as num?)?.toInt() ?? 0,
        byteEnd: (json['byte_end'] as num?)?.toInt() ?? 0,
        text: json['text'] as String? ?? '',
      );
}

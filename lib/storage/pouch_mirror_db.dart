/// Flutter App 侧本地只读元数据镜像（`mirror.sqlite`，RFC §6.5）。
///
/// 定位（ADR-1）：
/// - Rust Hub 是唯一权威存储，App 侧绝不在本地直接提交业务写或维护平行真值；
/// - `mirror.sqlite` 仅消费 Hub 的 `changes.pull` 与列表查询结果缓存元数据摘要
///   （`scopes` / `entries` / `records`），用于：
///   1. 储物袋浏览器秒开与断网只读浏览；
///   2. `changes_epoch` 漂移（如 Hub 换机 / 恢复备份）时自动清空并重新拉取；
///   3. 离线本地文件名/标题模糊搜索兜底。
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'pouch_scope.dart';
import 'store_protocol.dart';

class PouchMirrorState {
  const PouchMirrorState({
    required this.pouchId,
    required this.headSeq,
    required this.epoch,
    required this.updatedMs,
  });

  final String pouchId;
  final int headSeq;
  final int epoch;
  final int updatedMs;
}

class PouchMirrorDb {
  PouchMirrorDb._(this._db, this.pouchId, this.dbPath);

  final Database _db;
  final String pouchId;
  final String dbPath;

  static const int _schemaVersion = 3;
  static const int _unsetEpoch = -1;
  static bool _ffiReady = false;

  static DatabaseFactory _resolveFactory(DatabaseFactory? factory) {
    if (factory != null) return factory;
    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
      if (!_ffiReady) {
        sqfliteFfiInit();
        _ffiReady = true;
      }
      return databaseFactoryFfi;
    }
    return databaseFactory;
  }

  /// 打开指定袋子的本地只读镜像库（`<rootDir>/mirror.sqlite`）。
  static Future<PouchMirrorDb> open({
    required Directory rootDir,
    required String pouchId,
    DatabaseFactory? factory,
  }) async {
    if (!await rootDir.exists()) {
      await rootDir.create(recursive: true);
    }
    final dbPath = p.join(rootDir.path, 'mirror.sqlite');
    final dbFactory = _resolveFactory(factory);
    final db = await dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: _schemaVersion,
        onCreate: (db, version) async {
          await _createSchema(db, pouchId);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            // v1 的 applyChanges 使用了错误的 op 名导致漏写 entry_put，升级时重置游标全量重拉。
            await db.delete('mirror_entries');
            await db.delete('mirror_records');
            await db.update('mirror_meta', <String, Object?>{
              'head_seq': 0,
              'epoch': _unsetEpoch,
            }, where: 'id = 1');
          }
          if (oldVersion < 3) {
            await db.execute(
              'ALTER TABLE mirror_records ADD COLUMN hydrated INTEGER NOT NULL DEFAULT 1',
            );
          }
        },
        onOpen: (db) async {
          await db.execute('PRAGMA journal_mode = WAL');
          await db.execute('PRAGMA synchronous = NORMAL');
        },
      ),
    );
    // 确保 meta 行存在
    final existing = await db.query('mirror_meta', where: 'id = 1', limit: 1);
    if (existing.isEmpty) {
      await db.insert('mirror_meta', <String, Object?>{
        'id': 1,
        'pouch_id': pouchId,
        'head_seq': 0,
        'epoch': _unsetEpoch,
        'updated_ms': DateTime.now().millisecondsSinceEpoch,
      });
    }
    return PouchMirrorDb._(db, pouchId, dbPath);
  }

  static Future<void> _createSchema(Database db, String pouchId) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS mirror_meta (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        pouch_id TEXT NOT NULL,
        head_seq INTEGER NOT NULL DEFAULT 0,
        epoch INTEGER NOT NULL DEFAULT 0,
        updated_ms INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS mirror_scopes (
        id TEXT PRIMARY KEY,
        isolation TEXT NOT NULL,
        domain TEXT NOT NULL,
        owner_id TEXT NOT NULL,
        parent TEXT,
        attrs_json TEXT,
        created_ms INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS mirror_entries (
        scope TEXT NOT NULL,
        path TEXT NOT NULL,
        class TEXT NOT NULL DEFAULT 'doc',
        kind TEXT NOT NULL DEFAULT 'file',
        title TEXT NOT NULL DEFAULT '',
        mime TEXT NOT NULL DEFAULT '',
        size INTEGER NOT NULL DEFAULT 0,
        sha256 TEXT NOT NULL DEFAULT '',
        mtime_ms INTEGER NOT NULL DEFAULT 0,
        version INTEGER NOT NULL DEFAULT 0,
        author TEXT NOT NULL DEFAULT '',
        uri TEXT NOT NULL DEFAULT '',
        meta_json TEXT,
        PRIMARY KEY (scope, path)
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_mirror_entries_mtime ON mirror_entries(scope, mtime_ms DESC)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS mirror_records (
        scope TEXT NOT NULL,
        collection TEXT NOT NULL,
        record_id TEXT NOT NULL,
        version INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT '',
        title TEXT NOT NULL DEFAULT '',
        sort_key INTEGER NOT NULL DEFAULT 0,
        body_json TEXT NOT NULL DEFAULT '{}',
        blob_object TEXT,
        created_ms INTEGER NOT NULL DEFAULT 0,
        updated_ms INTEGER NOT NULL DEFAULT 0,
        author TEXT NOT NULL DEFAULT '',
        hydrated INTEGER NOT NULL DEFAULT 1,
        PRIMARY KEY (scope, collection, record_id)
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_mirror_records_sort ON mirror_records(scope, collection, sort_key DESC)',
    );
    await db.insert('mirror_meta', <String, Object?>{
      'id': 1,
      'pouch_id': pouchId,
      'head_seq': 0,
      'epoch': _unsetEpoch,
      'updated_ms': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> close() => _db.close();

  Future<PouchMirrorState> readState() async {
    final rows = await _db.query('mirror_meta', where: 'id = 1', limit: 1);
    if (rows.isEmpty) {
      return PouchMirrorState(
        pouchId: pouchId,
        headSeq: 0,
        epoch: _unsetEpoch,
        updatedMs: 0,
      );
    }
    final r = rows.first;
    return PouchMirrorState(
      pouchId: r['pouch_id'] as String? ?? pouchId,
      headSeq: (r['head_seq'] as num?)?.toInt() ?? 0,
      epoch: (r['epoch'] as num?)?.toInt() ?? _unsetEpoch,
      updatedMs: (r['updated_ms'] as num?)?.toInt() ?? 0,
    );
  }

  /// 清空全部缓存数据并重置游标到新 [epoch]（用于换机 / epoch 漂移）。
  Future<void> resetForEpoch(int epoch) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction((txn) async {
      await txn.delete('mirror_scopes');
      await txn.delete('mirror_entries');
      await txn.delete('mirror_records');
      await txn.update('mirror_meta', <String, Object?>{
        'head_seq': 0,
        'epoch': epoch,
        'updated_ms': now,
      }, where: 'id = 1');
    });
  }

  /// 缓存一次 `scopes.list` 结果（[replaceAll] 为 true 时整表替换为最新视图）。
  Future<void> cacheScopes(
    List<PouchScopeInfo> scopes, {
    bool replaceAll = false,
  }) async {
    await _db.transaction((txn) async {
      if (replaceAll) {
        await txn.delete('mirror_scopes');
      }
      for (final s in scopes) {
        await txn.insert('mirror_scopes', <String, Object?>{
          'id': s.id,
          'isolation': s.isolation,
          'domain': s.domain,
          'owner_id': s.ownerId,
          'parent': s.parent,
          'attrs_json': s.attrsJson == null ? null : jsonEncode(s.attrsJson),
          'created_ms': s.createdMs,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  /// 缓存指定 scope 下（或某前缀下）的条目列表。
  Future<void> cacheEntries(
    String scopeId,
    List<StoreEntry> entries, {
    String prefix = '',
    bool replaceRange = false,
  }) async {
    final normPrefix = prefix.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    await _db.transaction((txn) async {
      if (replaceRange) {
        if (normPrefix.isEmpty) {
          await txn.delete(
            'mirror_entries',
            where: 'scope = ?',
            whereArgs: <Object?>[scopeId],
          );
        } else {
          await txn.delete(
            'mirror_entries',
            where: r"scope = ? AND (path = ? OR path LIKE ? ESCAPE '\')",
            whereArgs: <Object?>[
              scopeId,
              normPrefix,
              '${_escapeLike(normPrefix)}/%',
            ],
          );
        }
      }
      for (final e in entries) {
        if (e.isDir) continue;
        await txn.insert('mirror_entries', <String, Object?>{
          'scope': scopeId,
          'path': e.path,
          'class': e.pouchClass.wire,
          'kind': e.kind,
          'title': e.title,
          'mime': e.mime,
          'size': e.size,
          'sha256': e.sha256,
          'mtime_ms': e.mtimeMs,
          'version': e.version,
          'author': e.author,
          'uri': e.uri,
          'meta_json': e.metaJson == null ? null : jsonEncode(e.metaJson),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  /// 缓存结构化记录。
  Future<void> cacheRecords(
    String scopeId,
    String collection,
    List<PouchRecord> records, {
    bool replaceCollection = false,
  }) async {
    await _db.transaction((txn) async {
      if (replaceCollection) {
        await txn.delete(
          'mirror_records',
          where: 'scope = ? AND collection = ?',
          whereArgs: <Object?>[scopeId, collection],
        );
      }
      for (final r in records) {
        await txn.insert('mirror_records', <String, Object?>{
          'scope': scopeId,
          'collection': collection,
          'record_id': r.recordId,
          'version': r.version,
          'status': r.status,
          'title': r.title,
          'sort_key': r.sortKey,
          'body_json': jsonEncode(r.bodyJson),
          'blob_object': r.blobObject,
          'created_ms': r.createdMs,
          'updated_ms': r.updatedMs,
          'author': r.author,
          'hydrated': 1,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  /// 应用一批 `changes.pull` 增量行。
  ///
  /// 返回 `needsFullRefresh = true` 表示服务端 `epoch` 发生变化，镜像已自动清空重置，
  /// 调用方应随后重拉一次 `scopes.list` / 关注目录。
  Future<({bool needsFullRefresh, int appliedRows, int headSeq})> applyChanges(
    PouchChangesPage page,
  ) async {
    final current = await readState();
    final epochChanged =
        current.epoch != _unsetEpoch && current.epoch != page.epoch;
    if (epochChanged) {
      await resetForEpoch(page.epoch);
      return (needsFullRefresh: true, appliedRows: 0, headSeq: 0);
    }

    var latestSeq = current.headSeq;
    var nextSeq = current.headSeq;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction((txn) async {
      for (final row in page.rows) {
        if (row.seq > latestSeq) latestSeq = row.seq;
        switch (row.op) {
          case 'entry_put':
          case 'put':
            // 确保 scope 至少有一条占位记录
            await _ensureScopeRow(txn, row.scope, row.atMs);
            await txn.rawInsert(
              '''
              INSERT INTO mirror_entries (
                scope, path, class, kind, title, mime, size, sha256, mtime_ms, version, author, uri
              ) VALUES (?, ?, ?, 'file', '', '', ?, ?, ?, ?, ?, ?)
              ON CONFLICT(scope, path) DO UPDATE SET
                class = excluded.class,
                size = excluded.size,
                sha256 = CASE WHEN excluded.sha256 != '' THEN excluded.sha256 ELSE mirror_entries.sha256 END,
                mtime_ms = excluded.mtime_ms,
                version = excluded.version,
                author = excluded.author
              ''',
              <Object?>[
                row.scope,
                row.target,
                row.pouchClass ?? 'doc',
                row.size ?? 0,
                row.object ?? '',
                row.atMs,
                row.version,
                row.author,
                PouchV2Uri(
                  pouchId: pouchId,
                  scope: row.scope,
                  path: row.target,
                ).format(),
              ],
            );
          case 'entry_del':
          case 'delete':
            await txn.delete(
              'mirror_entries',
              where: 'scope = ? AND path = ?',
              whereArgs: <Object?>[row.scope, row.target],
            );
          case 'record_put':
            await _ensureScopeRow(txn, row.scope, row.atMs);
            final parts = _splitRecordTarget(row.target);
            if (parts != null) {
              await txn.rawInsert(
                '''
                INSERT INTO mirror_records (
                  scope, collection, record_id, version, status, title, sort_key, body_json,
                  blob_object, created_ms, updated_ms, author, hydrated
                ) VALUES (?, ?, ?, ?, '', '', ?, '{}', ?, ?, ?, ?, 0)
                ON CONFLICT(scope, collection, record_id) DO UPDATE SET
                  version = excluded.version,
                  blob_object = excluded.blob_object,
                  updated_ms = excluded.updated_ms,
                  author = excluded.author,
                  hydrated = 0
                ''',
                <Object?>[
                  row.scope,
                  parts.$1,
                  parts.$2,
                  row.version,
                  row.atMs,
                  row.object,
                  row.atMs,
                  row.atMs,
                  row.author,
                ],
              );
            }
          case 'record_del':
          case 'record_delete':
            final parts = _splitRecordTarget(row.target);
            if (parts != null) {
              await txn.delete(
                'mirror_records',
                where: 'scope = ? AND collection = ? AND record_id = ?',
                whereArgs: <Object?>[row.scope, parts.$1, parts.$2],
              );
            }
          case 'scope_put':
            await _ensureScopeRow(txn, row.scope, row.atMs);
          case 'scope_del':
          case 'scope_delete':
            final childPattern = '${_escapeLike(row.scope)}:%';
            await txn.delete(
              'mirror_scopes',
              where: r"id = ? OR id LIKE ? ESCAPE '\'",
              whereArgs: <Object?>[row.scope, childPattern],
            );
            await txn.delete(
              'mirror_entries',
              where: r"scope = ? OR scope LIKE ? ESCAPE '\'",
              whereArgs: <Object?>[row.scope, childPattern],
            );
            await txn.delete(
              'mirror_records',
              where: r"scope = ? OR scope LIKE ? ESCAPE '\'",
              whereArgs: <Object?>[row.scope, childPattern],
            );
          default:
            break;
        }
      }
      nextSeq = page.headSeq > latestSeq && page.rows.isEmpty
          ? page.headSeq
          : latestSeq;
      await txn.update('mirror_meta', <String, Object?>{
        'head_seq': nextSeq,
        'epoch': page.epoch,
        'updated_ms': now,
      }, where: 'id = 1');
    });
    return (
      needsFullRefresh: false,
      appliedRows: page.rows.length,
      headSeq: nextSeq,
    );
  }

  Future<void> _ensureScopeRow(
    Transaction txn,
    String scopeId,
    int atMs,
  ) async {
    final parsed = PouchScope.tryParse(scopeId);
    if (parsed == null) return;
    await txn.insert('mirror_scopes', <String, Object?>{
      'id': parsed.id,
      'isolation': parsed.isolation.wire,
      'domain': parsed.domain,
      'owner_id': parsed.ownerId,
      'parent': parsed.parentId,
      'created_ms': atMs,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static (String, String)? _splitRecordTarget(String target) {
    final idx = target.indexOf('/');
    if (idx <= 0 || idx >= target.length - 1) return null;
    return (target.substring(0, idx), target.substring(idx + 1));
  }

  /// 离线只读查询已镜像的 Scope 列表。
  Future<List<PouchScopeInfo>> listScopes({
    String? prefix,
    String? domain,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    if (prefix != null && prefix.isNotEmpty) {
      where.add(r"id LIKE ? ESCAPE '\'");
      args.add('${_escapeLike(prefix)}%');
    }
    if (domain != null && domain.isNotEmpty) {
      where.add('domain = ?');
      args.add(domain);
    }
    final rows = await _db.query(
      'mirror_scopes',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'id ASC',
    );
    return <PouchScopeInfo>[
      for (final r in rows)
        PouchScopeInfo(
          id: r['id'] as String? ?? '',
          isolation: r['isolation'] as String? ?? 'workspace',
          domain: r['domain'] as String? ?? '',
          ownerId: r['owner_id'] as String? ?? '',
          parent: r['parent'] as String?,
          attrsJson: _decodeMap(r['attrs_json'] as String?),
          createdMs: (r['created_ms'] as num?)?.toInt() ?? 0,
        ),
    ];
  }

  /// 离线只读列出某个 Scope 下的扁平文件条目。
  Future<List<StoreEntry>> listEntries(
    String scopeId, {
    String prefix = '',
    int limit = 2000,
  }) async {
    final norm = prefix.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final escaped = _escapeLike(norm);
    final rows = norm.isEmpty
        ? await _db.query(
            'mirror_entries',
            where: 'scope = ?',
            whereArgs: <Object?>[scopeId],
            orderBy: 'path ASC',
            limit: limit,
          )
        : await _db.query(
            'mirror_entries',
            where: r"scope = ? AND (path = ? OR path LIKE ? ESCAPE '\')",
            whereArgs: <Object?>[scopeId, norm, '$escaped/%'],
            orderBy: 'path ASC',
            limit: limit,
          );
    return <StoreEntry>[for (final r in rows) _entryFromRow(r)];
  }

  /// 离线只读查询某 Scope 最近修改的文件。
  Future<List<StoreEntry>> recentEntries(
    String scopeId, {
    int limit = 20,
  }) async {
    final rows = await _db.query(
      'mirror_entries',
      where: 'scope = ?',
      whereArgs: <Object?>[scopeId],
      orderBy: 'mtime_ms DESC, path ASC',
      limit: limit,
    );
    return <StoreEntry>[for (final r in rows) _entryFromRow(r)];
  }

  /// 离线只读跨 Scope 本地模糊搜索（联网时优先用 Hub 的 `recall.search`）。
  Future<List<PouchRecallHit>> searchOffline(
    String query, {
    String? scope,
    int limit = 30,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const <PouchRecallHit>[];
    final escaped = q
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
    final like = '%$escaped%';
    final entryRows = await _db.query(
      'mirror_entries',
      where: scope != null && scope.isNotEmpty
          ? r"scope = ? AND (path LIKE ? ESCAPE '\' OR title LIKE ? ESCAPE '\')"
          : r"(path LIKE ? ESCAPE '\' OR title LIKE ? ESCAPE '\')",
      whereArgs: scope != null && scope.isNotEmpty
          ? <Object?>[scope, like, like]
          : <Object?>[like, like],
      orderBy: 'mtime_ms DESC',
      limit: limit,
    );
    final recordRows = await _db.query(
      'mirror_records',
      where: scope != null && scope.isNotEmpty
          ? r"scope = ? AND (title LIKE ? ESCAPE '\' OR record_id LIKE ? ESCAPE '\' OR body_json LIKE ? ESCAPE '\')"
          : r"(title LIKE ? ESCAPE '\' OR record_id LIKE ? ESCAPE '\' OR body_json LIKE ? ESCAPE '\')",
      whereArgs: scope != null && scope.isNotEmpty
          ? <Object?>[scope, like, like, like]
          : <Object?>[like, like, like],
      orderBy: 'updated_ms DESC',
      limit: limit,
    );

    final hits = <PouchRecallHit>[
      for (final r in entryRows)
        PouchRecallHit(
          uri: (r['uri'] as String? ?? '').isNotEmpty
              ? r['uri'] as String
              : 'pouch://$pouchId/${r['scope']}/${r['path']}',
          sourceKind: 'entry',
          scope: r['scope'] as String? ?? '',
          domain:
              PouchScope.tryParse(r['scope'] as String? ?? '')?.domain ?? '',
          pathOrKey: r['path'] as String? ?? '',
          kind: r['kind'] as String? ?? 'file',
          status: '',
          title: (r['title'] as String? ?? '').isNotEmpty
              ? r['title'] as String
              : p.basename(r['path'] as String? ?? ''),
          tags: const <String>[],
          mtimeMs: (r['mtime_ms'] as num?)?.toInt() ?? 0,
          score: 1.0,
          snippet: r['path'] as String? ?? '',
        ),
      for (final r in recordRows)
        PouchRecallHit(
          uri: _recordRecallUri(
            pouchId,
            r['scope'] as String? ?? '',
            r['collection'] as String? ?? '',
            r['record_id'] as String? ?? '',
          ),
          sourceKind: 'record',
          scope: r['scope'] as String? ?? '',
          domain:
              PouchScope.tryParse(r['scope'] as String? ?? '')?.domain ?? '',
          pathOrKey: _recordAclPath(
            r['scope'] as String? ?? '',
            r['collection'] as String? ?? '',
            r['record_id'] as String? ?? '',
          ),
          kind: r['collection'] as String? ?? 'record',
          status: r['status'] as String? ?? '',
          title: (r['title'] as String? ?? '').isNotEmpty
              ? r['title'] as String
              : r['record_id'] as String? ?? '',
          tags: const <String>[],
          mtimeMs: (r['updated_ms'] as num?)?.toInt() ?? 0,
          score: 1.0,
          snippet: '${r['collection']}/${r['record_id']}',
        ),
    ]..sort((a, b) => b.mtimeMs.compareTo(a.mtimeMs));

    if (hits.length > limit) return hits.sublist(0, limit);
    return hits;
  }

  /// `record_put` 增量只有版本和 blob 引用；后续由 Store 回源补拉完整正文。
  Future<List<({String scope, String collection, String recordId})>>
      recordsNeedingHydration({int limit = 200}) async {
    final rows = await _db.query(
      'mirror_records',
      columns: <String>['scope', 'collection', 'record_id'],
      where: 'hydrated = 0',
      orderBy: 'updated_ms ASC',
      limit: limit,
    );
    return <({String scope, String collection, String recordId})>[
      for (final row in rows)
        (
          scope: row['scope'] as String? ?? '',
          collection: row['collection'] as String? ?? '',
          recordId: row['record_id'] as String? ?? '',
        ),
    ];
  }

  static String _recordAclPath(
    String scopeId,
    String collection,
    String recordId,
  ) {
    final scope = PouchScope.tryParse(scopeId);
    return scope?.isolation == PouchIsolation.sandbox
        ? 'data/$collection/$recordId'
        : '$collection/$recordId';
  }

  static String _recordRecallUri(
    String pouchId,
    String scopeId,
    String collection,
    String recordId,
  ) {
    final base = PouchV2Uri(
      pouchId: pouchId,
      scope: scopeId,
      path: _recordAclPath(scopeId, collection, recordId),
    ).format();
    return '$base?source=record';
  }

  /// 离线只读查询已缓存的结构化记录。
  Future<List<PouchRecord>> queryRecords(
    String scopeId,
    String collection, {
    String? status,
    int limit = 100,
  }) async {
    final rows = status != null && status.isNotEmpty
        ? await _db.query(
            'mirror_records',
            where: 'scope = ? AND collection = ? AND status = ?',
            whereArgs: <Object?>[scopeId, collection, status],
            orderBy: 'sort_key DESC',
            limit: limit,
          )
        : await _db.query(
            'mirror_records',
            where: 'scope = ? AND collection = ?',
            whereArgs: <Object?>[scopeId, collection],
            orderBy: 'sort_key DESC',
            limit: limit,
          );
    return <PouchRecord>[
      for (final r in rows)
        PouchRecord(
          scope: r['scope'] as String? ?? scopeId,
          collection: r['collection'] as String? ?? collection,
          recordId: r['record_id'] as String? ?? '',
          version: (r['version'] as num?)?.toInt() ?? 0,
          status: r['status'] as String? ?? '',
          title: r['title'] as String? ?? '',
          sortKey: (r['sort_key'] as num?)?.toInt() ?? 0,
          bodyJson: _decodeAny(r['body_json'] as String?),
          blobObject: r['blob_object'] as String?,
          createdMs: (r['created_ms'] as num?)?.toInt() ?? 0,
          updatedMs: (r['updated_ms'] as num?)?.toInt() ?? 0,
          author: r['author'] as String? ?? '',
        ),
    ];
  }

  static StoreEntry _entryFromRow(Map<String, Object?> r) => StoreEntry(
    path: r['path'] as String? ?? '',
    size: (r['size'] as num?)?.toInt() ?? 0,
    sha256: r['sha256'] as String? ?? '',
    mtimeMs: (r['mtime_ms'] as num?)?.toInt() ?? 0,
    kind: r['kind'] as String? ?? 'file',
    pouchClass: PouchClass.parse(r['class'] as String?),
    title: r['title'] as String? ?? '',
    mime: r['mime'] as String? ?? '',
    version: (r['version'] as num?)?.toInt() ?? 0,
    author: r['author'] as String? ?? '',
    uri: r['uri'] as String? ?? '',
    metaJson: _decodeMap(r['meta_json'] as String?),
  );

  static Map<String, dynamic>? _decodeMap(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  static Object? _decodeAny(String? raw) {
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      return jsonDecode(raw);
    } catch (_) {
      return <String, dynamic>{};
    }
  }
}

String _escapeLike(String raw) =>
    raw.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');

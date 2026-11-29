import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/storage/pouch_blob_cache.dart';
import 'package:shepaw/storage/pouch_mirror_db.dart';
import 'package:shepaw/storage/pouch_scope.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/store_protocol.dart';

import 'memory_scope_transport.dart';

class _OfflineWrapperTransport
    implements PouchScopeTransport, PouchV4Transport {
  _OfflineWrapperTransport(this.inner);

  final MemoryScopeTransport inner;
  bool offline = false;

  void _check() {
    if (offline) {
      throw StoreException(StoreError.masterOffline, 'hub offline');
    }
  }

  @override
  Future<PouchListPage> list({
    required String pouchId,
    required PouchScope scope,
    String? prefix,
    int limit = 1000,
    String? cursor,
  }) {
    _check();
    return inner.list(
      pouchId: pouchId,
      scope: scope,
      prefix: prefix,
      limit: limit,
      cursor: cursor,
    );
  }

  @override
  Future<Uint8List?> read({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) {
    _check();
    return inner.read(pouchId: pouchId, scope: scope, path: path);
  }

  @override
  Future<List<String>> scopes({
    required String pouchId,
    required String prefix,
  }) {
    _check();
    return inner.scopes(pouchId: pouchId, prefix: prefix);
  }

  @override
  Future<PouchFileMeta?> meta({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) {
    _check();
    return inner.meta(pouchId: pouchId, scope: scope, path: path);
  }

  @override
  Future<void> write({
    required String pouchId,
    required PouchScope scope,
    required String path,
    required Uint8List bytes,
    int? expectedVersion,
  }) {
    _check();
    return inner.write(
      pouchId: pouchId,
      scope: scope,
      path: path,
      bytes: bytes,
      expectedVersion: expectedVersion,
    );
  }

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
  }) {
    _check();
    return inner.writeEntry(
      pouchId: pouchId,
      scope: scope,
      path: path,
      bytes: bytes,
      expectedVersion: expectedVersion,
      pouchClass: pouchClass,
      kind: kind,
      title: title,
      mime: mime,
      metaJson: metaJson,
      retainTrash: retainTrash,
    );
  }

  @override
  Future<void> delete({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) {
    _check();
    return inner.delete(pouchId: pouchId, scope: scope, path: path);
  }

  @override
  Future<List<PouchScopeInfo>> listScopesDetailed({
    required String pouchId,
    String? prefix,
    String? domain,
    String? parent,
    int? limit,
  }) {
    _check();
    return inner.listScopesDetailed(
      pouchId: pouchId,
      prefix: prefix,
      domain: domain,
      parent: parent,
      limit: limit,
    );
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
  }) {
    _check();
    return inner.recordPut(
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

  @override
  Future<PouchRecord?> recordGet({
    required String pouchId,
    required PouchScope scope,
    required String collection,
    required String recordId,
  }) {
    _check();
    return inner.recordGet(
      pouchId: pouchId,
      scope: scope,
      collection: collection,
      recordId: recordId,
    );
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
  }) {
    _check();
    return inner.recordQuery(
      pouchId: pouchId,
      scope: scope,
      collection: collection,
      status: status,
      fieldFilters: fieldFilters,
      sortDesc: sortDesc,
      limit: limit,
      cursor: cursor,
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
  }) {
    _check();
    return inner.recordDelete(
      pouchId: pouchId,
      scope: scope,
      collection: collection,
      recordId: recordId,
      expectedVersion: expectedVersion,
      retainTrash: retainTrash,
    );
  }

  @override
  Future<PouchChangesPage> changesPull({
    required String pouchId,
    int sinceSeq = 0,
    int limit = 500,
  }) {
    _check();
    return inner.changesPull(
      pouchId: pouchId,
      sinceSeq: sinceSeq,
      limit: limit,
    );
  }

  @override
  Future<List<PouchRecallHit>> recallSearch({
    required String pouchId,
    required PouchRecallQuery query,
  }) {
    _check();
    return inner.recallSearch(pouchId: pouchId, query: query);
  }

  @override
  Future<PouchRecallSummary> recallSummary({
    required String pouchId,
    required String uri,
  }) {
    _check();
    return inner.recallSummary(pouchId: pouchId, uri: uri);
  }

  @override
  Future<PouchRecallChunk> recallChunk({
    required String pouchId,
    required String uri,
    required int chunkIndex,
  }) {
    _check();
    return inner.recallChunk(
      pouchId: pouchId,
      uri: uri,
      chunkIndex: chunkIndex,
    );
  }
}

void main() {
  late Directory tempDir;
  late PouchMirrorDb mirror;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('pouch-mirror-db-');
    mirror = await PouchMirrorDb.open(rootDir: tempDir, pouchId: 'pouch-1');
  });

  tearDown(() async {
    await mirror.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('syncMirror 消费 changes.pull 追平，断网后可只读浏览、搜文件与读已缓存 blob', () async {
    final mem = MemoryScopeTransport();
    final net = _OfflineWrapperTransport(mem);
    final cache = PouchBlobCache(rootDir: tempDir, maxBytes: 1024 * 1024);
    final store = PouchScopeStore(
      transport: net,
      pouchId: 'pouch-1',
      blobCache: cache,
      mirrorDb: mirror,
    );

    final bytes = Uint8List.fromList(utf8.encode('hello pouch v4 mirror'));
    await store.write(PouchScope.files, 'docs/readme.md', bytes);
    await store.recordPut(
      PouchScope.slipApp,
      'slips',
      'sl_1',
      <String, dynamic>{'id': 'sl_1', 'title': '周报汇总'},
      title: '周报汇总',
      status: 'open',
    );

    final syncRes = await store.syncMirror();
    expect(syncRes.appliedRows, 2);
    expect(syncRes.headSeq, 2);
    expect(syncRes.epochReset, isFalse);

    // 顺手拉一次 recordQuery 把完整标题与 body 写进 mirror
    await store.recordQuery(PouchScope.slipApp, 'slips');
    final meta = await store.meta(PouchScope.files, 'docs/readme.md');
    expect(meta, isNotNull);

    // 断网！
    net.offline = true;

    // 1. 离线列出 files 根与子目录
    final rootChildren = await store.listChildren(PouchScope.files);
    expect(rootChildren.map((e) => e.path), contains('docs'));
    final docChildren = await store.listChildren(
      PouchScope.files,
      path: 'docs',
    );
    expect(docChildren.map((e) => e.path), ['docs/readme.md']);

    // 2. 离线读已缓存 sha256 blob 直接命中磁盘缓存
    final cachedBytes = await store.read(
      PouchScope.files,
      'docs/readme.md',
      knownSha256: meta!.sha256,
    );
    expect(cachedBytes, equals(bytes));

    // 3. 离线跨 Scope 搜索命中文件与玉简记录
    final hits = await store.recallSearch(const PouchRecallQuery(query: '周报'));
    expect(hits.map((h) => h.title), contains('周报汇总'));
    final fileHits = await store.recallSearch(
      const PouchRecallQuery(query: 'readme'),
    );
    expect(fileHits.map((h) => h.pathOrKey), contains('docs/readme.md'));
  });

  test('服务端 epoch 漂移时自动重置镜像并重新同步', () async {
    final mem = MemoryScopeTransport();
    final store = PouchScopeStore(
      transport: mem,
      pouchId: 'pouch-1',
      mirrorDb: mirror,
    );

    await store.write(
      PouchScope.files,
      'old.txt',
      Uint8List.fromList(utf8.encode('old')),
    );
    await store.syncMirror();
    expect((await mirror.listEntries('files')).map((e) => e.path), ['old.txt']);

    // 模拟换机恢复后 epoch 递增且 old.txt 不复存在
    mem.files.clear();
    mem.changes.clear();
    mem.epoch = 2;
    await store.write(
      PouchScope.files,
      'new.txt',
      Uint8List.fromList(utf8.encode('new')),
    );

    final res = await store.syncMirror();
    expect(res.epochReset, isTrue);
    final after = await mirror.listEntries('files');
    expect(after.map((e) => e.path), ['new.txt']);
  });

  test('服务端 epoch 从 0 漂移到 1 时也能触发镜像清空重置，且 LIKE 正确转义下划线', () async {
    final mem = MemoryScopeTransport()..epoch = 0;
    final store = PouchScopeStore(
      transport: mem,
      pouchId: 'pouch-1',
      mirrorDb: mirror,
    );

    await store.write(
      PouchScope.files,
      'in_1234/report.md',
      Uint8List.fromList(utf8.encode('r1')),
    );
    await store.write(
      PouchScope.files,
      'inX1234/other.md',
      Uint8List.fromList(utf8.encode('r2')),
    );
    await store.syncMirror();

    // 下划线字面匹配：只命中 in_1234，不能把 _ 当单字符通配符命中 inX1234
    final exactHits = await mirror.searchOffline('in_1234');
    expect(exactHits.map((h) => h.pathOrKey).toList(), ['in_1234/report.md']);

    // epoch 从 0 → 1 首次漂移也必须重置镜像
    mem.files.clear();
    mem.changes.clear();
    mem.epoch = 1;
    await store.write(
      PouchScope.files,
      'fresh.md',
      Uint8List.fromList(utf8.encode('fresh')),
    );
    final res = await store.syncMirror();
    expect(res.epochReset, isTrue);
    expect((await mirror.listEntries('files')).map((e) => e.path), [
      'fresh.md',
    ]);
  });

  test('scope_del 会删除整棵子 scope，不留离线陈旧数据', () async {
    await mirror.cacheScopes(const <PouchScopeInfo>[
      PouchScopeInfo(
        id: 'group:g1',
        isolation: 'workspace',
        domain: 'group',
        ownerId: 'g1',
      ),
      PouchScopeInfo(
        id: 'group:g1:session:s1',
        isolation: 'workspace',
        domain: 'session',
        ownerId: 's1',
        parent: 'group:g1',
      ),
    ]);
    await mirror.cacheEntries('group:g1', <StoreEntry>[
      StoreEntry(path: 'shared/root.txt', size: 1, sha256: '', mtimeMs: 1),
    ]);
    await mirror.cacheEntries('group:g1:session:s1', <StoreEntry>[
      StoreEntry(path: 'tasks/secret.txt', size: 1, sha256: '', mtimeMs: 2),
    ]);
    await mirror.cacheRecords('group:g1:session:s1', 'tasks', <PouchRecord>[
      const PouchRecord(
        scope: 'group:g1:session:s1',
        collection: 'tasks',
        recordId: 't1',
        version: 1,
        status: 'open',
        title: '子会话任务',
        sortKey: 1,
        bodyJson: <String, dynamic>{'title': '子会话任务'},
        createdMs: 1,
        updatedMs: 1,
        author: 'a1',
      ),
    ]);

    final result = await mirror.applyChanges(
      const PouchChangesPage(
        rows: <PouchChangeRow>[
          PouchChangeRow(
            seq: 1,
            txId: 'tx-delete',
            op: 'scope_del',
            scope: 'group:g1',
            target: '',
            version: 2,
            atMs: 2,
            author: 'hub',
          ),
        ],
        headSeq: 1,
        epoch: 1,
      ),
    );
    expect(result.appliedRows, 1);
    expect(await mirror.listScopes(), isEmpty);
    expect(await mirror.listEntries('group:g1'), isEmpty);
    expect(await mirror.listEntries('group:g1:session:s1'), isEmpty);
    expect(await mirror.queryRecords('group:g1:session:s1', 'tasks'), isEmpty);
  });

  test('路径和 scope 前缀中的 _ 与 % 按字面匹配，不误删相邻缓存', () async {
    await mirror.cacheScopes(const <PouchScopeInfo>[
      PouchScopeInfo(
        id: 'agent:a_1',
        isolation: 'workspace',
        domain: 'agent',
        ownerId: 'a_1',
      ),
      PouchScopeInfo(
        id: 'agent:aX1',
        isolation: 'workspace',
        domain: 'agent',
        ownerId: 'aX1',
      ),
    ]);
    await mirror.cacheEntries('files', <StoreEntry>[
      StoreEntry(path: 'a_b/old.md', size: 1, sha256: '', mtimeMs: 1),
      StoreEntry(path: 'aXb/neighbor.md', size: 1, sha256: '', mtimeMs: 1),
      StoreEntry(path: 'a%b/percent.md', size: 1, sha256: '', mtimeMs: 1),
      StoreEntry(
          path: 'aAnythingB/neighbor.md', size: 1, sha256: '', mtimeMs: 1),
    ]);

    await mirror.cacheEntries(
      'files',
      <StoreEntry>[
        StoreEntry(path: 'a_b/new.md', size: 1, sha256: '', mtimeMs: 2),
      ],
      prefix: 'a_b',
      replaceRange: true,
    );

    expect(
      (await mirror.listEntries('files')).map((e) => e.path),
      containsAll(<String>[
        'a_b/new.md',
        'aXb/neighbor.md',
        'a%b/percent.md',
        'aAnythingB/neighbor.md',
      ]),
    );
    expect(
      (await mirror.listEntries('files', prefix: 'a_b')).map((e) => e.path),
      ['a_b/new.md'],
    );
    expect((await mirror.listScopes(prefix: 'agent:a_1')).map((s) => s.id), [
      'agent:a_1',
    ]);
  });
}

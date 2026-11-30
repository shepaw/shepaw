import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/slip_scope_migration.dart';
import 'package:shepaw/storage/local_store.dart';
import 'package:shepaw/storage/pouch_scope.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/store_protocol.dart';
import 'package:shepaw/storage/store_service.dart';

import '../storage/memory_scope_transport.dart';
import '../storage/test_harness.dart';

/// Pouch v4 权威面：记录走 `app:com.shepaw.slip` 的 records(slips)，
/// 附件走同一 scope 的 `data/slips/<id>/files/`。离线桩也必须实现 v4 原语。
class _V4ScopeTransport extends MemoryScopeTransport {
  _V4ScopeTransport({this.offline = false});

  final bool offline;
  final recordPuts = <({
    String scope,
    String collection,
    String recordId,
    int? expectedVersion
  })>[];

  void _guard() {
    if (offline) {
      throw StoreException(StoreError.masterOffline, '主机不在线');
    }
  }

  @override
  Future<PouchFileMeta?> meta({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) {
    _guard();
    return super.meta(pouchId: pouchId, scope: scope, path: path);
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
    _guard();
    return super.writeEntry(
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
  Future<PouchRecord?> recordGet({
    required String pouchId,
    required PouchScope scope,
    required String collection,
    required String recordId,
  }) {
    _guard();
    return super.recordGet(
      pouchId: pouchId,
      scope: scope,
      collection: collection,
      recordId: recordId,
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
    _guard();
    recordPuts.add((
      scope: scope.id,
      collection: collection,
      recordId: recordId,
      expectedVersion: expectedVersion,
    ));
    return super.recordPut(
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
}

void main() {
  const pouchId = 'a95b5782-4d50-45d2-83e1-8e40954d1239';
  const device = 'aaaaaaaaaaaaaaaa';
  const slipId = 'sl_legacy1';
  const attachmentPath = 'data/slips/$slipId/files/a.txt';
  late LocalStore store;
  late _V4ScopeTransport transport;
  String? marker;

  setUpAll(() async {
    await StorageTestHarness.init();
    await StoreService.instance.start();
  });

  setUp(() async {
    SlipScopeMigration.resetForTest();
    marker = null;
    transport = _V4ScopeTransport();
    StoreService.instance.scopeStoreOverride =
        PouchScopeStore(transport: transport, pouchId: pouchId);
    StoreService.instance.currentPouchIdOverride = pouchId;
    SlipScopeMigration.debugReadMarker = () async => marker;
    SlipScopeMigration.debugWriteMarker = (id) async => marker = id;

    store = await StoreService.instance.localStore();
    await store.putBytes(
      deviceId: device,
      space: StoreSpace.slips,
      path: '$slipId.json',
      bytes: Uint8List.fromList(utf8.encode(jsonEncode(<String, dynamic>{
        'id': slipId,
        'title': '旧玉简',
        'status': 'open',
        'updated_at': 42,
      }))),
    );
    await store.putBytes(
      deviceId: device,
      space: StoreSpace.slips,
      path: '$slipId/files/a.txt',
      bytes: Uint8List.fromList([9, 8]),
    );
  });

  tearDown(() async {
    StoreService.instance.scopeStoreOverride = null;
    StoreService.instance.currentPouchIdOverride = null;
    SlipScopeMigration.resetForTest();
    for (final path in ['$slipId.json', '$slipId/files/a.txt', slipId]) {
      try {
        await store.delete(device, StoreSpace.slips, path);
      } on StoreException {
        // 已经不在了
      }
    }
  });

  final recordKey = MemoryScopeTransport.recordKeyOf(
    PouchScope.slipApp,
    'slips',
    slipId,
  );
  final attachmentKey = MemoryScopeTransport.keyOf(
    PouchScope.slipApp,
    attachmentPath,
  );

  test('v2 存量玉简补进 app:com.shepaw.slip 记录，附件走 v4 数据路径', () async {
    await SlipScopeMigration.ensure();

    expect(transport.recordPuts, hasLength(1));
    expect(transport.recordPuts.single.scope, PouchScope.slipApp.id);
    expect(transport.recordPuts.single.collection, 'slips');
    expect(transport.recordPuts.single.recordId, slipId);
    expect(transport.recordPuts.single.expectedVersion, 0);
    final record = transport.records[recordKey];
    expect(record, isNotNull);
    expect(record!.scope, PouchScope.slipApp.id);
    expect(record.collection, 'slips');
    expect(record.recordId, slipId);
    expect(record.status, 'open');
    expect(record.title, '旧玉简');
    expect(record.sortKey, 42);
    expect((record.bodyJson as Map)['title'], '旧玉简');

    expect(transport.writes, hasLength(1));
    expect(transport.writes.single.scope, PouchScope.slipApp.id);
    expect(transport.writes.single.path, attachmentPath);
    expect(transport.files[attachmentKey]?.toList(), [9, 8]);
    expect(marker, pouchId);
  });

  test('host 上已有的 v4 记录/附件不覆盖', () async {
    await transport.recordPut(
      pouchId: pouchId,
      scope: PouchScope.slipApp,
      collection: 'slips',
      recordId: slipId,
      bodyJson: <String, dynamic>{'id': slipId, 'title': 'host 版'},
      expectedVersion: 0,
      status: 'open',
      title: 'host 版',
    );
    await transport.writeEntry(
      pouchId: pouchId,
      scope: PouchScope.slipApp,
      path: attachmentPath,
      bytes: Uint8List.fromList([42]),
      expectedVersion: 0,
      pouchClass: PouchClass.blob,
    );
    final recordPutsBefore = transport.recordPuts.length;
    final writesBefore = transport.writes.length;

    await SlipScopeMigration.ensure();

    expect(transport.recordPuts, hasLength(recordPutsBefore));
    expect(transport.writes, hasLength(writesBefore));
    expect((transport.records[recordKey]!.bodyJson as Map)['title'], 'host 版');
    expect(transport.files[attachmentKey]?.toList(), [42]);
    expect(marker, pouchId);
  });

  test('按袋子记标记：同一只 v4 袋子第二次不再扫', () async {
    await SlipScopeMigration.ensure();
    expect(transport.recordPuts, hasLength(1));
    expect(transport.writes, hasLength(1));
    expect(marker, pouchId);

    // 模拟重启：内存状态清掉，标记还在。
    SlipScopeMigration.resetForTest();
    SlipScopeMigration.debugReadMarker = () async => marker;
    SlipScopeMigration.debugWriteMarker = (id) async => marker = id;
    await SlipScopeMigration.ensure();

    expect(transport.recordPuts, hasLength(1));
    expect(transport.writes, hasLength(1));
  });

  test('主机不在线：不落标记，下次还能再试', () async {
    final offline = _V4ScopeTransport(offline: true);
    StoreService.instance.scopeStoreOverride =
        PouchScopeStore(transport: offline, pouchId: pouchId);

    await SlipScopeMigration.ensure();

    expect(offline.recordPuts, isEmpty);
    expect(offline.writes, isEmpty);
    expect(offline.records, isEmpty);
    expect(offline.files, isEmpty);
    expect(marker, isNull);
  });

  test('没有 v4 袋子时什么都不做', () async {
    StoreService.instance.scopeStoreOverride = null;
    StoreService.instance.currentPouchIdOverride = null;

    await SlipScopeMigration.ensure();

    expect(transport.recordPuts, isEmpty);
    expect(transport.writes, isEmpty);
    expect(marker, isNull);
  });
}

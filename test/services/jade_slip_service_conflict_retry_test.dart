import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/jade_slip_service.dart';
import 'package:shepaw/storage/local_store.dart';
import 'package:shepaw/storage/pouch_scope.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/slip_scope_documents.dart';
import 'package:shepaw/storage/store_protocol.dart';

import '../storage/memory_scope_transport.dart';
import '../storage/test_harness.dart';

/// 在 `meta` 和 `commit` 之间模拟主机抢先写了一版：把另一版字节塞进底层
/// 袋子，然后抛 `version_conflict`。用来验证服务层不会拿旧快照整份覆盖。
class _ConflictOnceTransport implements PouchScopeTransport {
  final MemoryScopeTransport inner = MemoryScopeTransport();
  bool armed = false;
  bool fired = false;

  String _key(PouchScope scope, String path) =>
      MemoryScopeTransport.keyOf(scope, path);

  @override
  Future<PouchListPage> list({
    required String pouchId,
    required PouchScope scope,
    String? prefix,
    int limit = 1000,
    String? cursor,
  }) =>
      inner.list(
        pouchId: pouchId,
        scope: scope,
        prefix: prefix,
        limit: limit,
        cursor: cursor,
      );

  @override
  Future<Uint8List?> read({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) =>
      inner.read(pouchId: pouchId, scope: scope, path: path);

  @override
  Future<List<String>> scopes({
    required String pouchId,
    required String prefix,
  }) =>
      inner.scopes(pouchId: pouchId, prefix: prefix);

  @override
  Future<PouchFileMeta?> meta({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) =>
      inner.meta(pouchId: pouchId, scope: scope, path: path);

  @override
  Future<void> delete({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) =>
      inner.delete(pouchId: pouchId, scope: scope, path: path);

  @override
  Future<void> write({
    required String pouchId,
    required PouchScope scope,
    required String path,
    required Uint8List bytes,
    int? expectedVersion,
  }) async {
    if (armed && !fired) {
      fired = true;
      final doc = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      doc['goal'] = 'from-host';
      doc['flow_status'] = 'needs_review';
      // 主机顺手改了清单：重试时若拿权威副本重算 touchedItems，会把
      // 「主机回写」误判成「人动了清单」，从而清掉上面的状态锁。
      final hostItems = <dynamic>[
        ...(doc['items'] as List? ?? const <dynamic>[]),
        <String, dynamic>{
          'id': 'host-item',
          'text': '主机并发加的一项',
          'state': 'open',
        },
      ];
      doc['items'] = hostItems;
      doc['updated_at'] = (doc['updated_at'] as num) + 10;
      inner.files[_key(scope, path)] =
          Uint8List.fromList(utf8.encode(jsonEncode(doc)));
      throw StoreException(StoreError.versionConflict, 'simulated');
    }
    await inner.write(
      pouchId: pouchId,
      scope: scope,
      path: path,
      bytes: bytes,
      expectedVersion: expectedVersion,
    );
  }
}

void main() {
  setUpAll(() async {
    await StorageTestHarness.init();
  });

  test('version_conflict 时重试，并保住主机并发写的字段', () async {
    final transport = _ConflictOnceTransport();
    final docs = SlipScopeDocuments(
      store: PouchScopeStore(transport: transport, pouchId: 'test-pouch'),
      deviceId: 'conflict-test-device',
    );
    JadeSlipService.instance.debugDocuments = () => docs;
    addTearDown(() => JadeSlipService.instance.debugDocuments = null);

    final created = await JadeSlipService.instance.create(title: 'A');
    transport.armed = true;

    final saved = await JadeSlipService.instance.update(
      created.copyWith(title: 'B'),
    );

    expect(transport.fired, isTrue, reason: '应当真的走到过一次冲突并重试');
    expect(saved.title, 'B');
    expect(saved.goal, 'from-host', reason: '主机并发写的字段不能被调用方的旧快照整份覆盖掉');
    expect(saved.flowStatus, 'needs_review',
        reason: '重试时不能把主机回写误判成「人动了清单」而清掉状态锁');
    expect(saved.items.length, 1, reason: '主机并发加的清单项要保住');
    expect(saved.items.single.text, '主机并发加的一项');

    final raw = transport.inner.files['slip:${created.id}/slip.json'];
    expect(raw, isNotNull);
    final onDisk = jsonDecode(utf8.decode(raw!)) as Map<String, dynamic>;
    expect(onDisk['title'], 'B');
    expect(onDisk['goal'], 'from-host');
    expect(onDisk['flow_status'], 'needs_review');
  });

  test('delete removes the slip from the following list', () async {
    final transport = MemoryScopeTransport();
    final docs = SlipScopeDocuments(
      store: PouchScopeStore(transport: transport, pouchId: 'test-pouch'),
      deviceId: 'delete-test-device',
    );
    final service = JadeSlipService.instance;
    service.debugDocuments = () => docs;
    addTearDown(() => service.debugDocuments = null);

    final keep = await service.create(title: '留下');
    final drop = await service.create(title: '删掉');
    await service.list(includeArchived: true);
    await service.delete(drop.id);

    expect(service.peekById(drop.id), isNull);
    expect(await service.getById(drop.id), isNull);
    await expectLater(
      service.update(drop.copyWith(title: '复活')),
      throwsA(isA<StateError>()),
    );
    final listed = await service.list(includeArchived: true);
    expect(listed.map((slip) => slip.id), contains(keep.id));
    expect(listed.map((slip) => slip.id), isNot(contains(drop.id)));
  });
}

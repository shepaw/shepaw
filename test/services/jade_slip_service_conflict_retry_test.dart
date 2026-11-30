import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/jade_slip_service.dart';
import 'package:shepaw/storage/pouch_scope.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/slip_scope_documents.dart';
import 'package:shepaw/storage/store_protocol.dart';

import '../storage/memory_scope_transport.dart';
import '../storage/test_harness.dart';

/// 在 v4 `recordGet` 和 `recordPut` 之间模拟主机抢先写了一版：把另一版记录
/// 塞进 `app:com.shepaw.slip` 的 records(slips)，然后抛 `version_conflict`。
/// 用来验证服务层不会拿旧快照整份覆盖。
class _ConflictOnceTransport extends MemoryScopeTransport {
  bool armed = false;
  bool fired = false;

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
    Future<int> put(Object body) => super.recordPut(
          pouchId: pouchId,
          scope: scope,
          collection: collection,
          recordId: recordId,
          bodyJson: body,
          expectedVersion: expectedVersion,
          status: status,
          title: title,
          sortKey: sortKey,
          retainTrash: retainTrash,
          keepExistingBlob: keepExistingBlob,
          blobBytes: blobBytes,
          indexedFields: indexedFields,
        );
    if (!armed || fired) return put(bodyJson);

    fired = true;
    final doc = Map<String, dynamic>.from(bodyJson as Map);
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
    await put(doc);
    throw StoreException(StoreError.versionConflict, 'simulated');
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

    final raw = transport.records[MemoryScopeTransport.recordKeyOf(
      PouchScope.slipApp,
      SlipScopeDocuments.collection,
      created.id,
    )];
    expect(raw, isNotNull);
    final onDisk =
        jsonDecode(jsonEncode(raw!.bodyJson)) as Map<String, dynamic>;
    expect(onDisk['title'], 'B');
    expect(onDisk['goal'], 'from-host');
    expect(onDisk['flow_status'], 'needs_review');
    expect((onDisk['items'] as List).single['text'], '主机并发加的一项');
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

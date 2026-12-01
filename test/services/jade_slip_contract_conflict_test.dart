import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/jade_slip.dart';
import 'package:shepaw/services/jade_slip_service.dart';
import 'package:shepaw/storage/pouch_scope.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/slip_scope_documents.dart';
import 'package:shepaw/storage/store_protocol.dart';

import '../storage/memory_scope_transport.dart';

/// 模拟「App 读完之后主机抢先写了一版」：主机把契约版本推到 5、改了 goal、
/// 追加了一条事件和一项清单，然后 App 的 record.put 收到 version_conflict。
/// 用来验证重试时既不能丢本次升版，也不能把主机并发写入整份覆盖掉。
class _HostConcurrentWriteTransport extends MemoryScopeTransport {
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
    if (!armed || fired) {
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
    fired = true;
    final key = MemoryScopeTransport.recordKeyOf(scope, collection, recordId);
    final current = records[key]!;
    final doc = Map<String, dynamic>.from(current.bodyJson as Map);
    doc['contract_version'] = 5;
    doc['goal'] = 'host-goal';
    doc['events'] = <dynamic>[
      ...(doc['events'] as List? ?? const <dynamic>[]),
      <String, dynamic>{
        'id': 'host-ev',
        'kind': 'host_wrote',
        'text': '主机并发写的事件',
        'created_at': 1,
      },
    ];
    doc['items'] = <dynamic>[
      ...(doc['items'] as List? ?? const <dynamic>[]),
      <String, dynamic>{
        'id': 'host-item',
        'text': '主机并发加的一项',
        'state': 'open',
      },
    ];
    doc['updated_at'] = (doc['updated_at'] as num) + 10;
    await super.recordPut(
      pouchId: pouchId,
      scope: scope,
      collection: collection,
      recordId: recordId,
      bodyJson: doc,
      expectedVersion: current.version,
      status: status,
      title: title,
      sortKey: sortKey,
      retainTrash: retainTrash,
      keepExistingBlob: keepExistingBlob,
      blobBytes: blobBytes,
      indexedFields: indexedFields,
    );
    throw StoreException(StoreError.versionConflict, 'simulated');
  }
}

void main() {
  late _HostConcurrentWriteTransport transport;
  late SlipScopeDocuments docs;

  setUp(() {
    transport = _HostConcurrentWriteTransport();
    docs = SlipScopeDocuments(
      store: PouchScopeStore(transport: transport, pouchId: 'test-pouch'),
      deviceId: 'self',
    );
    JadeSlipService.instance.debugDocuments = () => docs;
  });

  tearDown(() {
    JadeSlipService.instance.debugDocuments = null;
  });

  test('CAS 冲突重试仍升契约版本，且保住主机并发写的事件与清单项', () async {
    final created = await JadeSlipService.instance.create(
      title: '并发升版',
      goal: 'A',
      items: const [JadeSlipItem(id: 'i1', text: '做事')],
    );
    expect(created.contractVersion, 1);

    transport.armed = true;
    final updated = await JadeSlipService.instance.update(
      created.copyWith(goal: 'B'),
    );

    // 基线取权威副本（主机推到 v5），不是调用方手里的 v1。
    expect(updated.contractVersion, 6, reason: '必须在权威版本上 +1');
    expect(updated.goal, 'B', reason: '本次改动不能被回滚');

    final eventKinds = updated.events.map((e) => e.kind).toList();
    expect(
      eventKinds.where((kind) => kind == 'contract_changed').length,
      1,
      reason: '冲突重试不能漏掉也不能重复追加升版事件: $eventKinds',
    );
    expect(eventKinds, contains('host_wrote'), reason: '主机并发事件不能丢');

    final itemIds = updated.items.map((i) => i.id).toList();
    expect(itemIds, contains('i1'));
    expect(itemIds, contains('host-item'), reason: '主机并发清单项不能丢');

    // 落盘的权威副本也必须一致，不能只是内存对象好看。
    final stored = await JadeSlipService.instance.getById(updated.id);
    expect(stored!.contractVersion, 6);
    expect(stored.goal, 'B');
    expect(stored.events.map((e) => e.kind), contains('host_wrote'));
    expect(stored.items.map((i) => i.id), contains('host-item'));
  });
}

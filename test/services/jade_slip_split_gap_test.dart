import 'dart:convert';

// flutter_test re-exports package:test's test()/expect()/setUp()/tearDown().
// This is a pure service test: no widgets, no TestWidgetsFlutterBinding needed.
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/jade_slip.dart';
import 'package:shepaw/services/jade_slip_service.dart';
import 'package:shepaw/storage/pouch_scope.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/slip_scope_documents.dart';
import 'package:shepaw/storage/store_protocol.dart';

import '../storage/memory_scope_transport.dart';

/// 模拟主机：`record.query` 为了保持列表轻量只回 `_overflow` 小桩，
/// `record.get` 才展开 blob 返回完整 body_json。
class _OverflowQueryTransport extends MemoryScopeTransport {
  Map<String, dynamic>? stubBody;
  Map<String, dynamic>? fullBody;
  int getCalls = 0;

  static PouchRecord _withBody(PouchRecord rec, Object body) => PouchRecord(
        scope: rec.scope,
        collection: rec.collection,
        recordId: rec.recordId,
        version: rec.version,
        status: rec.status,
        title: rec.title,
        sortKey: rec.sortKey,
        bodyJson: body,
        blobObject: rec.blobObject,
        createdMs: rec.createdMs,
        updatedMs: rec.updatedMs,
        author: rec.author,
      );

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
    final page = await super.recordQuery(
      pouchId: pouchId,
      scope: scope,
      collection: collection,
      status: status,
      fieldFilters: fieldFilters,
      sortDesc: sortDesc,
      limit: limit,
      cursor: cursor,
    );
    final stub = stubBody;
    if (stub == null) return page;
    return PouchRecordPage(
      records: [for (final rec in page.records) _withBody(rec, stub)],
      nextCursor: page.nextCursor,
    );
  }

  @override
  Future<PouchRecord?> recordGet({
    required String pouchId,
    required PouchScope scope,
    required String collection,
    required String recordId,
  }) async {
    final rec = await super.recordGet(
      pouchId: pouchId,
      scope: scope,
      collection: collection,
      recordId: recordId,
    );
    if (rec == null) return null;
    getCalls++;
    final full = fullBody;
    return full == null ? rec : _withBody(rec, full);
  }
}

void main() {
  late MemoryScopeTransport transport;
  late SlipScopeDocuments docs;

  setUp(() {
    transport = MemoryScopeTransport();
    docs = SlipScopeDocuments(
      store: PouchScopeStore(transport: transport, pouchId: 'test-pouch'),
      deviceId: 'self',
    );
    JadeSlipService.instance.debugDocuments = () => docs;
  });

  tearDown(() {
    JadeSlipService.instance.debugDocuments = null;
  });

  /// 直接从内存传输的 records 里数某条父简的子简，绕开服务层跨用例的快照。
  List<Map<String, dynamic>> childBodies(String parentId) => [
        for (final record in transport.records.values)
          if (record.scope == PouchScope.slipApp.id &&
              record.collection == SlipScopeDocuments.collection &&
              record.bodyJson is Map &&
              (record.bodyJson as Map)['parent_id'] == parentId)
            (record.bodyJson as Map).cast<String, dynamic>(),
      ];

  Future<JadeSlip> createParent() => JadeSlipService.instance.create(
        title: '父简',
        items: const [JadeSlipItem(id: 'item-1', text: '清单项')],
      );

  test('不同文本的 gap 各拆出一条独立子简，不动 item.childSlipId', () async {
    final service = JadeSlipService.instance;
    final parent = await createParent();

    final first = await service.splitGap(
      id: parent.id,
      itemId: 'item-1',
      title: '  缺口 A  ',
    );
    final second = await service.splitGap(
      id: parent.id,
      itemId: 'item-1',
      title: '缺口 B',
    );

    expect(second.items.single.gaps.length, 2);
    final gapA = second.items.single.gaps[0];
    final gapB = second.items.single.gaps[1];
    expect(gapA.text, '缺口 A');
    expect(gapB.text, '缺口 B');
    expect(gapA.childSlipId, isNotEmpty);
    expect(gapB.childSlipId, isNotEmpty);
    expect(gapA.childSlipId, isNot(gapB.childSlipId));
    expect(first.items.single.gaps.single.childSlipId, gapA.childSlipId);
    expect(second.items.single.childSlipId, isEmpty);

    final children = childBodies(parent.id);
    expect(children.length, 2);
    expect(
      children.map((body) => body['id']).toSet(),
      {gapA.childSlipId, gapB.childSlipId},
    );
    expect(children.map((body) => body['title']).toSet(), {'缺口 A', '缺口 B'});
    for (final childId in [gapA.childSlipId, gapB.childSlipId]) {
      final child = await service.getById(childId);
      expect(child, isNotNull);
      expect(child!.parentId, parent.id);
      expect(child.sourceItemId, 'item-1');
    }
    expect(
      second.events.where((event) => event.kind == 'gap_split').length,
      2,
    );
    expect(second.events.last.text, '未做项「缺口 B」拆成子简');
  });

  test('同文本 gap 重复拆分只建一条子简、只发一次事件', () async {
    final service = JadeSlipService.instance;
    final parent = await createParent();

    final first = await service.splitGap(
      id: parent.id,
      itemId: 'item-1',
      title: '同一个缺口',
    );
    final second = await service.splitGap(
      id: parent.id,
      itemId: 'item-1',
      title: '同一个缺口',
    );

    expect(second.items.single.gaps.length, 1);
    expect(
      second.items.single.gaps.single.childSlipId,
      first.items.single.gaps.single.childSlipId,
    );
    expect(childBodies(parent.id).length, 1);
    expect(
      second.events.where((event) => event.kind == 'gap_split').length,
      1,
      reason: '幂等的第二次调用不应再追加事件',
    );

    final reloaded = await service.getById(parent.id);
    expect(reloaded, isNotNull);
    expect(reloaded!.items.single.gaps.length, 1);
  });

  test('同文本但还没挂子简的 gap 被复用，不追加重复项', () async {
    final service = JadeSlipService.instance;
    final parent = await createParent();
    final submitted = await service.submitItem(
      id: parent.id,
      itemId: 'item-1',
      summary: '提交一次',
      gaps: const ['已有缺口'],
    );
    final gapId = submitted.items.single.gaps.single.id;

    final updated = await service.splitGap(
      id: parent.id,
      itemId: 'item-1',
      title: '已有缺口',
    );

    expect(updated.items.single.gaps.length, 1);
    expect(updated.items.single.gaps.single.id, gapId);
    expect(updated.items.single.gaps.single.childSlipId, isNotEmpty);
    expect(updated.items.single.childSlipId, isEmpty);
    expect(childBodies(parent.id).length, 1);
  });

  test('gap 拆分不会覆盖 splitItem 留下的 item.childSlipId', () async {
    final service = JadeSlipService.instance;
    final parent = await createParent();
    final splitChild = await service.splitItem(
      id: parent.id,
      itemId: 'item-1',
    );
    final before = await service.getById(parent.id);
    expect(before!.items.single.childSlipId, splitChild.id);

    final updated = await service.splitGap(
      id: parent.id,
      itemId: 'item-1',
      title: '缺口 C',
    );

    expect(updated.items.single.childSlipId, splitChild.id);
    final gapChildId = updated.items.single.gaps.single.childSlipId;
    expect(gapChildId, isNotEmpty);
    expect(gapChildId, isNot(splitChild.id));
    expect(childBodies(parent.id).length, 2);
  });

  test('超过 64 KiB 的正文写全量 JSON，App 不生成 _overflow 桩', () async {
    final service = JadeSlipService.instance;
    final body = '正文开头 ${'x' * (72 * 1024)}';
    final created = await service.create(title: '大简', body: body);

    final raw = transport.records[MemoryScopeTransport.recordKeyOf(
      PouchScope.slipApp,
      SlipScopeDocuments.collection,
      created.id,
    )];
    expect(raw, isNotNull);
    final stored = (raw!.bodyJson as Map).cast<String, dynamic>();
    expect(utf8.encode(jsonEncode(stored)).length, greaterThan(64 * 1024));
    expect(stored['body'], body.trim());
    expect(jsonEncode(stored).contains('_overflow'), isFalse,
        reason: '主机负责溢出；App 侧写入必须仍是完整 body_json');
    expect(raw.blobObject, isNull, reason: 'App 不应自己塞 blob');

    final readBack = await service.getById(created.id);
    expect(readBack, isNotNull);
    expect(readBack!.body, body.trim(), reason: '完整正文读回来不能丢数据');
  });

  test('record.query 只回 _overflow 桩时，list 不缓存桩、read 拿全量正文', () async {
    final overflowTransport = _OverflowQueryTransport();
    final overflowDocs = SlipScopeDocuments(
      store: PouchScopeStore(
        transport: overflowTransport,
        pouchId: 'test-pouch',
      ),
      deviceId: 'self',
    );
    final service = JadeSlipService.instance;
    service.debugDocuments = () => overflowDocs;

    final longBody = '正文开头 ${'x' * (72 * 1024)}';
    final created = await service.create(title: '溢出的简', body: longBody);
    final raw = overflowTransport.records[MemoryScopeTransport.recordKeyOf(
      PouchScope.slipApp,
      SlipScopeDocuments.collection,
      created.id,
    )];
    expect(raw, isNotNull);
    final fullBody = (raw!.bodyJson as Map).cast<String, dynamic>();
    expect(utf8.encode(jsonEncode(fullBody)).length, greaterThan(64 * 1024));
    overflowTransport.fullBody = fullBody;
    overflowTransport.stubBody = <String, dynamic>{
      'id': created.id,
      'title': '溢出的简',
      'status': 'open',
      'updated_at': fullBody['updated_at'],
      '_overflow': true,
    };

    // 存储层：list 仍要给出这条记录的 StoreEntry，但不能把桩塞进读缓存。
    final entries = await overflowDocs.list(StoreSpace.slips);
    expect(entries.length, 1);
    expect(entries.single.path, '${created.id}.json');
    expect(entries.single.size, lessThan(1024),
        reason: 'record.query 刻意只回轻量桩');
    final getsBeforeRead = overflowTransport.getCalls;
    final bytes = await overflowDocs.read(StoreSpace.slips, entries.single.path);
    expect(bytes, isNotNull);
    final decoded = jsonDecode(utf8.decode(bytes!)) as Map<String, dynamic>;
    expect(decoded['_overflow'], isNull);
    expect(decoded['body'], longBody.trim());
    expect(overflowTransport.getCalls, greaterThan(getsBeforeRead),
        reason: '桩不能被命中缓存；read 必须落到 record.get 取权威副本');

    // 业务层：JadeSlipService.list() 的 _readSlip 也不该把桩解析成一条空简。
    final listed = await service.list(includeArchived: true);
    expect(listed.length, 1);
    expect(listed.single.id, created.id);
    expect(listed.single.body, longBody.trim(),
        reason: '完整正文若在 list 阶段被桩替换，下一次写就会把正文清掉');
  });
}

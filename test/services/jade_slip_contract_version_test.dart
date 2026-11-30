import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/jade_slip.dart';
import 'package:shepaw/services/jade_slip_service.dart';
import 'package:shepaw/storage/pouch_scope.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/slip_scope_documents.dart';

import '../storage/memory_scope_transport.dart';

/// App 编辑页保存时的契约版本递增，必须与主机 `slips.rs::update` 同口径：
/// 只有 goal / constraints / done_when 实质变化才 +1，重复保存不涨版。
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

  Future<JadeSlip> fresh(String id) async =>
      (await JadeSlipService.instance.getById(id))!;

  test('改契约字段才升版，重复保存同一值不涨版', () async {
    final created = await JadeSlipService.instance.create(
      title: '契约',
      goal: '上线',
      constraints: '不迁移',
      doneWhen: '全绿',
    );
    // 新建自带 v1；第一次改动 goal 升到 v2。
    expect(created.contractVersion, 1);

    final first = await JadeSlipService.instance
        .update(created.copyWith(goal: '上线 v2'));
    expect(first.contractVersion, 2);
    expect(first.events.where((e) => e.kind == 'contract_changed').length, 1);
    expect(first.events.last.text, contains('v1 → v2'));
    expect(first.events.last.text, contains('goal'));

    // 用权威副本再保存一次同样的值：不该再涨版、不该再加事件。
    final again = await JadeSlipService.instance.update(await fresh(first.id));
    expect(again.contractVersion, 2);
    expect(again.events.where((e) => e.kind == 'contract_changed').length, 1);

    // 同时改 constraints 与 done_when：升一版、事件里写明两个字段。
    final both = await JadeSlipService.instance.update(
      (await fresh(first.id)).copyWith(
        constraints: '可以灰度',
        doneWhen: '全绿且基准达标',
      ),
    );
    expect(both.contractVersion, 3);
    expect(both.events.last.text, contains('v2 → v3'));
    expect(both.events.last.text, contains('constraints'));
    expect(both.events.last.text, contains('done_when'));
  });

  test('改标题 / 正文 / 清单不升版', () async {
    final created = await JadeSlipService.instance.create(title: '原题目');
    final renamed = await JadeSlipService.instance.update(
      created.copyWith(title: '新题目', body: '补一段说明'),
    );
    expect(renamed.contractVersion, 1);
    expect(
      renamed.events.where((e) => e.kind == 'contract_changed'),
      isEmpty,
    );

    final withItem = await JadeSlipService.instance.addItem(
      id: renamed.id,
      text: '做一件事',
    );
    expect(withItem.contractVersion, 1);
    expect(
      withItem.events.where((e) => e.kind == 'contract_changed'),
      isEmpty,
    );
  });
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/instruction_set.dart';
import 'package:shepaw/services/instruction_set_service.dart';
import 'package:shepaw/services/local_database_service.dart';
import 'package:shepaw/storage/instruction_documents.dart';
import 'package:shepaw/storage/pouch_scope.dart';
import 'package:shepaw/storage/store_protocol.dart';
import 'package:shepaw/storage/store_service.dart';

import '../storage/test_harness.dart';

void main() {
  setUpAll(() async {
    await StorageTestHarness.init();
    await LocalDatabaseService().database;
  });

  setUp(() async {
    final handle = await LocalDatabaseService().database;
    await handle.delete('instruction_sets');
    InstructionSetService.instance.debugResetLegacyMigration();
  });

  tearDown(() {
    StoreService.instance.scopeStoreOverride = null;
    StoreService.instance.currentPouchIdOverride = null;
  });

  test('a host instruction record shows up in the instruction set', () async {
    final transport = StorageTestHarness.installMemoryPouchScope();
    const id = '11111111-1111-4111-8111-111111111111';
    await transport.recordPut(
      pouchId: 'test-pouch',
      scope: PouchScope.instructionApp,
      collection: InstructionDocuments.collection,
      recordId: id,
      title: '递归评审&合入',
      status: 'private',
      indexedFields: const [PouchRecordField.text('name', '递归评审&合入')],
      bodyJson: {
        'id': id,
        'name': '递归评审&合入',
        'description': '',
        'owner_agent_id': 'she-builtin-agent-001',
        'owner_agent_name': '惜宝',
        'visibility_version': 2,
        'current': 1,
        'created_at': 10,
        'updated_at': 20,
      },
    );
    transport.files[
            '${PouchScope.instructionApp.id}/${InstructionDocuments.revisionPath(id, 1)}'] =
        Uint8List.fromList(utf8.encode('先审一遍'));

    final loaded = await InstructionSetService.instance.getByName('递归评审&合入');
    expect(loaded, isNotNull);
    expect(loaded!.content, '先审一遍');
    expect(loaded.ownerAgentName, '惜宝');
    expect(loaded.ownerAgentId, 'she-builtin-agent-001');

    final created = await InstructionSetService.instance.create(
      name: '另一条',
      content: '正文',
      ownerAgentId: 'she-builtin-agent-001',
      ownerAgentName: '惜宝',
    );
    final rec = transport.records[
        '${PouchScope.instructionApp.id}|${InstructionDocuments.collection}|${created.id}'];
    expect(rec, isNotNull);
    expect(rec!.title, '另一条');
    expect(
      utf8.decode(
        transport.files[
            '${PouchScope.instructionApp.id}/${InstructionDocuments.revisionPath(created.id, 1)}']!,
      ),
      '正文',
    );
  });

  test('a legacy record without visibility_version is public', () async {
    final transport = StorageTestHarness.installMemoryPouchScope();
    const id = '44444444-4444-4444-8444-444444444444';
    await transport.recordPut(
      pouchId: 'test-pouch',
      scope: PouchScope.instructionApp,
      collection: InstructionDocuments.collection,
      recordId: id,
      title: '旧公共指令',
      indexedFields: const [PouchRecordField.text('name', '旧公共指令')],
      bodyJson: {
        'id': id,
        'name': '旧公共指令',
        'description': '',
        'owner_agent_id': 'agent-a',
        'owner_agent_name': '甲',
        'current': 1,
        'created_at': 10,
        'updated_at': 20,
      },
    );
    transport.files[
            '${PouchScope.instructionApp.id}/${InstructionDocuments.revisionPath(id, 1)}'] =
        Uint8List.fromList(utf8.encode('旧正文'));

    final loaded = await InstructionSetService.instance
        .getByName('旧公共指令', viewerAgentId: 'agent-b');
    expect(loaded, isNotNull);
    expect(loaded!.isPublic, true);
    expect(loaded.ownerAgentId, '');
    expect(loaded.ownerAgentName, '');
  });

  test('a legacy SQLite row is copied into the pouch exactly once', () async {
    final transport = StorageTestHarness.installMemoryPouchScope();
    const id = '22222222-2222-4222-8222-222222222222';
    final now = DateTime.now().millisecondsSinceEpoch;
    await LocalDatabaseService().upsertInstructionSet(
      InstructionSet(
        id: id,
        name: '旧指令',
        content: '旧正文',
        ownerAgentId: 'she-builtin-agent-001',
        ownerAgentName: '惜宝',
        createdAt: now,
        updatedAt: now,
      ).toRow(),
    );

    final first = await InstructionSetService.instance.list();
    expect(first.where((item) => item.name == '旧指令'), hasLength(1));
    expect(
      transport.records[
          '${PouchScope.instructionApp.id}|${InstructionDocuments.collection}|$id'],
      isNotNull,
    );
    expect(
      utf8.decode(transport.files[
          '${PouchScope.instructionApp.id}/${InstructionDocuments.revisionPath(id, 1)}']!),
      '旧正文',
    );

    final second = await InstructionSetService.instance.list();
    expect(second.where((item) => item.name == '旧指令'), hasLength(1));
    final count = transport.records.values
        .where((r) =>
            r.scope == PouchScope.instructionApp.id &&
            r.collection == InstructionDocuments.collection)
        .length;
    expect(count, 2);
  });

  test('renaming a migrated instruction does not resurrect the SQLite snapshot',
      () async {
    StorageTestHarness.installMemoryPouchScope();
    const id = '55555555-5555-4555-8555-555555555555';
    final now = DateTime.now().millisecondsSinceEpoch;
    await LocalDatabaseService().upsertInstructionSet(
      InstructionSet(
        id: id,
        name: '旧名字',
        content: '正文',
        ownerAgentId: '',
        createdAt: now,
        updatedAt: now,
      ).toRow(),
    );

    await InstructionSetService.instance.list();
    await InstructionSetService.instance.update(id: id, name: '新名字');

    final listed = await InstructionSetService.instance.list();
    expect(listed.where((item) => item.id == id), hasLength(1));
    expect(listed.where((item) => item.name == '旧名字'), isEmpty);
    expect(listed.where((item) => item.name == '新名字'), hasLength(1));
  });

  test('delete removes the record and every revision', () async {
    final transport = StorageTestHarness.installMemoryPouchScope();
    const id = '33333333-3333-4333-8333-333333333333';
    await transport.recordPut(
      pouchId: 'test-pouch',
      scope: PouchScope.instructionApp,
      collection: InstructionDocuments.collection,
      recordId: id,
      title: '要删的指令',
      bodyJson: {
        'id': id,
        'name': '要删的指令',
        'description': '',
        'owner_agent_id': 'she-builtin-agent-001',
        'owner_agent_name': '惜宝',
        'current': 2,
        'created_at': 10,
        'updated_at': 20,
      },
    );
    for (final revision in [1, 2]) {
      transport.files[
              '${PouchScope.instructionApp.id}/${InstructionDocuments.revisionPath(id, revision)}'] =
          Uint8List.fromList(utf8.encode('第 $revision 版'));
    }

    await InstructionSetService.instance.delete(id);

    expect(
      transport.records.containsKey(
        '${PouchScope.instructionApp.id}|${InstructionDocuments.collection}|$id',
      ),
      isFalse,
    );
    expect(
      transport.files.keys
          .where((key) => key.contains('data/instructions/$id/')),
      isEmpty,
    );
  });
}

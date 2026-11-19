import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/instruction_set.dart';
import 'package:shepaw/services/instruction_set_service.dart';
import 'package:shepaw/services/local_database_service.dart';
import 'package:shepaw/storage/pouch_scope.dart';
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
    final scope = PouchScope.instruction(id);
    transport.files['${scope.id}/meta.json'] = Uint8List.fromList(utf8.encode(
      jsonEncode({
        'id': id,
        'name': '递归评审&合入',
        'description': '',
        'owner_agent_id': 'she-builtin-agent-001',
        'owner_agent_name': '惜宝',
        'visibility_version': 2,
        'current': 1,
        'created_at': 10,
        'updated_at': 20,
      }),
    ));
    transport.files['${scope.id}/revisions/1/INSTRUCTION.md'] =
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
    final meta = utf8.decode(
      transport.files['instruction:${created.id}/meta.json']!,
    );
    expect(meta, contains('另一条'));
    expect(
      utf8.decode(
        transport
            .files['instruction:${created.id}/revisions/1/INSTRUCTION.md']!,
      ),
      '正文',
    );
  });

  test('a legacy record without visibility_version is public', () async {
    final transport = StorageTestHarness.installMemoryPouchScope();
    const id = '44444444-4444-4444-8444-444444444444';
    final scope = PouchScope.instruction(id);
    // 旧的 owner 字段只表示「谁生成的」，不是可见范围。
    transport.files['${scope.id}/meta.json'] = Uint8List.fromList(utf8.encode(
      jsonEncode({
        'id': id,
        'name': '旧公共指令',
        'description': '',
        'owner_agent_id': 'agent-a',
        'owner_agent_name': '甲',
        'current': 1,
        'created_at': 10,
        'updated_at': 20,
      }),
    ));
    transport.files['${scope.id}/revisions/1/INSTRUCTION.md'] =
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
    final scope = PouchScope.instruction(id);
    expect(transport.files['${scope.id}/meta.json'], isNotNull);
    expect(
      utf8.decode(transport.files['${scope.id}/revisions/1/INSTRUCTION.md']!),
      '旧正文',
    );

    // 第二次列表走的是同一个袋子，不能再从 SQLite 抄一份出来。
    final second = await InstructionSetService.instance.list();
    expect(second.where((item) => item.name == '旧指令'), hasLength(1));
    final scopes = transport.files.keys
        .map((key) => key.split('/').first)
        .where((scopeId) => scopeId.startsWith('instruction:'))
        .toSet();
    // 「旧指令」+ 内置「沉淀指令」，没有第三条。
    expect(scopes, hasLength(2));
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

    // SQLite 快照还叫旧名字；按 id 命中袋子里的那条，不能把旧名字再列出来。
    final listed = await InstructionSetService.instance.list();
    expect(listed.where((item) => item.id == id), hasLength(1));
    expect(listed.where((item) => item.name == '旧名字'), isEmpty);
    expect(listed.where((item) => item.name == '新名字'), hasLength(1));
  });

  test('delete removes the meta and every revision', () async {
    final transport = StorageTestHarness.installMemoryPouchScope();
    const id = '33333333-3333-4333-8333-333333333333';
    final scope = PouchScope.instruction(id);
    transport.files['${scope.id}/meta.json'] = Uint8List.fromList(utf8.encode(
      jsonEncode({
        'id': id,
        'name': '要删的指令',
        'description': '',
        'owner_agent_id': 'she-builtin-agent-001',
        'owner_agent_name': '惜宝',
        'current': 2,
        'created_at': 10,
        'updated_at': 20,
      }),
    ));
    for (final revision in [1, 2]) {
      transport.files['${scope.id}/revisions/$revision/INSTRUCTION.md'] =
          Uint8List.fromList(utf8.encode('第 $revision 版'));
    }

    await InstructionSetService.instance.delete(id);

    expect(
      transport.files.keys.where((key) => key.startsWith('${scope.id}/')),
      isEmpty,
    );
  });
}

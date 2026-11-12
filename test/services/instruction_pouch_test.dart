import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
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
}

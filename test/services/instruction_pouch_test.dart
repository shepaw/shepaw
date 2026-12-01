import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shepaw/models/instruction_set.dart';
import 'package:shepaw/services/instruction_command_client.dart';
import 'package:shepaw/services/instruction_set_service.dart';
import 'package:shepaw/services/local_database_service.dart';
import 'package:shepaw/storage/instruction_documents.dart';
import 'package:shepaw/storage/pouch_scope.dart';
import 'package:shepaw/storage/store_protocol.dart';
import 'package:shepaw/storage/store_service.dart';

import '../storage/memory_scope_transport.dart';
import '../storage/test_harness.dart';

void main() {
  setUpAll(() async {
    await StorageTestHarness.init();
    await LocalDatabaseService().database;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final handle = await LocalDatabaseService().database;
    await handle.delete('instruction_sets');
    StoreService.instance.scopeStoreOverride = null;
    StoreService.instance.currentPouchIdOverride = null;
    InstructionSetService.debugResetCommandBus();
    InstructionCommandClient.debugReset();
    InstructionSetService.instance.debugResetLegacyMigration();
    await InstructionSetService.instance.debugClearBuiltinTombstone();
  });

  tearDown(() {
    StoreService.instance.scopeStoreOverride = null;
    StoreService.instance.currentPouchIdOverride = null;
    InstructionSetService.debugResetCommandBus();
    InstructionCommandClient.debugReset();
  });

  Future<void> putHostRecord(
    MemoryScopeTransport transport, {
    required String id,
    required String name,
    required String content,
    String ownerAgentId = '',
    String ownerAgentName = '',
    int visibilityVersion = 2,
    int current = 1,
  }) async {
    await transport.recordPut(
      pouchId: 'test-pouch',
      scope: PouchScope.instructionApp,
      collection: InstructionDocuments.collection,
      recordId: id,
      title: name,
      status: ownerAgentId.isEmpty ? 'public' : 'private',
      indexedFields: [PouchRecordField.text('name', name)],
      bodyJson: {
        'id': id,
        'name': name,
        'description': '',
        'owner_agent_id': ownerAgentId,
        'owner_agent_name': ownerAgentName,
        if (visibilityVersion > 0) 'visibility_version': visibilityVersion,
        'current': current,
        'created_at': 10,
        'updated_at': 20,
      },
    );
    transport.files[
            '${PouchScope.instructionApp.id}/${InstructionDocuments.revisionPath(id, current)}'] =
        Uint8List.fromList(utf8.encode(content));
  }

  Map<String, dynamic> hubBuiltin() => {
        'id': 'hub-builtin',
        'name': '内置沉淀',
        'description': '',
        'body_preview': '沉淀...',
        'visibility': 'public',
        'visibility_version': 3,
        'builtin_id': InstructionSet.builtinDistillInstruction,
        'send_on_select': true,
        'current': 1,
        'created_at': 10,
        'updated_at': 20,
        'updated_by': 'cli',
      };

  test('bus unavailable: host Pouch records remain a compatible read path',
      () async {
    final transport = StorageTestHarness.installMemoryPouchScope();
    await putHostRecord(
      transport,
      id: '11111111-1111-4111-8111-111111111111',
      name: '递归评审&合入',
      content: '先审一遍',
      ownerAgentId: 'she-builtin-agent-001',
      ownerAgentName: '惜宝',
    );
    InstructionSetService.debugCommandAvailableOverride = () async => false;

    final loaded = await InstructionSetService.instance
        .getByName('递归评审&合入');
    expect(loaded, isNotNull);
    expect(loaded!.content, '先审一遍');
    expect(loaded.ownerAgentName, '惜宝');
    expect(loaded.ownerAgentId, 'she-builtin-agent-001');

    final summaries = await InstructionSetService.instance.listSummaries();
    expect(summaries, hasLength(1));
    expect(summaries.single.content, isEmpty);
  });

  test('offline list prefers the Hub read cache over stale Pouch records',
      () async {
    final transport = StorageTestHarness.installMemoryPouchScope();
    await putHostRecord(
      transport,
      id: '55555555-5555-4555-8555-555555555555',
      name: '旧记录',
      content: '旧正文',
    );
    await LocalDatabaseService().upsertInstructionSet(
      const InstructionSet(
        id: 'hub-live',
        name: '缓存指令',
        content: 'Hub 正文',
        ownerAgentId: '',
        createdAt: 1,
        updatedAt: 2,
        cached: true,
        hubId: 'hub-live',
      ).toRow(),
    );
    InstructionSetService.debugCommandAvailableOverride = () async => false;

    final items = await InstructionSetService.instance.list();
    expect(items.where((item) => item.name == '旧记录'), isEmpty);
    expect(items.single.name, '缓存指令');
    expect(items.single.content, 'Hub 正文');
  });

  test('legacy record without visibility_version is public', () async {
    final transport = StorageTestHarness.installMemoryPouchScope();
    await putHostRecord(
      transport,
      id: '44444444-4444-4444-8444-444444444444',
      name: '旧公共指令',
      content: '旧正文',
      ownerAgentId: 'agent-a',
      ownerAgentName: '甲',
      visibilityVersion: 0,
    );
    InstructionSetService.debugCommandAvailableOverride = () async => false;
    final loaded = await InstructionSetService.instance
        .getByName('旧公共指令', viewerAgentId: 'agent-b');
    expect(loaded, isNotNull);
    expect(loaded!.isPublic, isTrue);
    expect(loaded.ownerAgentId, '');
    expect(loaded.ownerAgentName, '');
  });

  test('online create calls instructions.save and never writes Pouch records',
      () async {
    final transport = StorageTestHarness.installMemoryPouchScope();
    final calls = <String>[];
    InstructionSetService.debugCommandAvailableOverride = () async => true;
    InstructionSetService.debugCommandCallOverride = (command, args) async {
      calls.add(command);
      if (command == 'instructions.save') {
        expect(args['name'], '另一条');
        expect(args['content'], '正文');
        return {'ok': true, 'action': 'created', 'id': 'hub-created'};
      }
      if (command == 'instructions.get') {
        return {
          'ok': true,
          'id': 'hub-created',
          'name': '另一条',
          'content': '正文',
          'visibility': 'public',
          'current': 1,
          'created_at': 10,
          'updated_at': 20,
        };
      }
      return {'ok': true};
    };

    final created = await InstructionSetService.instance.create(
      name: '另一条',
      content: '正文',
      ownerAgentId: 'she-builtin-agent-001',
      ownerAgentName: '惜宝',
    );
    expect(created.id, 'hub-created');
    expect(calls, contains('instructions.save'));
    expect(
      transport.records[
          '${PouchScope.instructionApp.id}|${InstructionDocuments.collection}|hub-created'],
      isNull,
    );
    // 在线 get 成功后落 SQLite 只读缓存（不是待上送行），供断线时读正文。
    final readCache =
        await LocalDatabaseService().queryInstructionSetByName('另一条');
    expect(readCache, isNotNull);
    expect(readCache!.cached, isTrue);
    expect(readCache.pendingSync, isFalse);
    expect(readCache.content, '正文');
  });

  test('online delete calls instructions.delete; Hub owns Pouch cleanup',
      () async {
    final transport = StorageTestHarness.installMemoryPouchScope();
    await putHostRecord(
      transport,
      id: '33333333-3333-4333-8333-333333333333',
      name: '要删的指令',
      content: '正文',
      current: 2,
    );
    final calls = <String>[];
    InstructionSetService.debugCommandAvailableOverride = () async => true;
    InstructionSetService.debugCommandCallOverride = (command, args) async {
      calls.add(command);
      if (command == 'instructions.get') {
        return {
          'ok': true,
          'id': '33333333-3333-4333-8333-333333333333',
          'name': '要删的指令',
          'content': '正文',
          'visibility': 'public',
          'current': 2,
          'created_at': 10,
          'updated_at': 20,
        };
      }
      return {'ok': true};
    };

    await InstructionSetService.instance
        .delete('33333333-3333-4333-8333-333333333333');
    expect(calls, contains('instructions.delete'));
    // App 不再自己删 record / revision 文件，避免双端写契约分叉。
    expect(
      transport.records.containsKey(
        '${PouchScope.instructionApp.id}|${InstructionDocuments.collection}|33333333-3333-4333-8333-333333333333',
      ),
      isTrue,
    );
  });

  test('online list drops migrated SQLite rows and never merges ghosts',
      () async {
    StorageTestHarness.installMemoryPouchScope();
    await LocalDatabaseService().upsertInstructionSet(
      InstructionSet(
        id: '22222222-2222-4222-8222-222222222222',
        name: '幽灵旧行',
        content: '旧正文',
        ownerAgentId: '',
        createdAt: 1,
        updatedAt: 2,
      ).toRow(),
    );
    final calls = <String>[];
    InstructionSetService.debugCommandAvailableOverride = () async => true;
    InstructionSetService.debugCommandCallOverride = (command, args) async {
      calls.add(command);
      if (command == 'instructions.list') {
        return {
          'ok': true,
          'count': 1,
          'instructions': [hubBuiltin()],
          'tombstones': <String>[],
        };
      }
      return {'ok': true, 'action': 'updated'};
    };

    final listed = await InstructionSetService.instance.list();
    expect(listed.where((item) => item.name == '幽灵旧行'), isEmpty);
    expect(listed.single.id, 'hub-builtin');
    // 升级前遗留行走 create_only 新写，不再拿本地 uuid 发 update。
    expect(calls, contains('instructions.save'));
    expect(calls, isNot(contains('instructions.update')));
    expect(
      await LocalDatabaseService()
          .queryInstructionSetById('22222222-2222-4222-8222-222222222222'),
      isNull,
    );
  });
}

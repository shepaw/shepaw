import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shepaw/models/instruction_set.dart';
import 'package:shepaw/services/instruction_command_client.dart';
import 'package:shepaw/services/instruction_set_service.dart';
import 'package:shepaw/services/local_database_service.dart';
import 'package:shepaw/storage/store_service.dart';

import '../storage/test_harness.dart';

void main() {
  setUpAll(() async {
    await StorageTestHarness.init();
    await LocalDatabaseService().database;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    InstructionSetService.debugLocaleLanguageCode = 'zh';
    InstructionSetService.debugResetCommandBus();
    StoreService.instance.scopeStoreOverride = null;
    StoreService.instance.currentPouchIdOverride = null;
    // 清空指令表，保证用例互不干扰。
    final db = LocalDatabaseService();
    final dbHandle = await db.database;
    await dbHandle.delete('instruction_sets');
    InstructionSetService.instance.debugResetLegacyMigration();
    await InstructionSetService.instance.debugClearBuiltinTombstone();
  });

  tearDown(() async {
    await InstructionSetService.debugWaitForBackground();
    InstructionSetService.debugResetCommandBus();
    InstructionCommandClient.debugReset();
    InstructionSetService.debugLocaleLanguageCode = null;
  });

  group('InstructionSetService', () {
    test('create persists and read back', () async {
      final created = await InstructionSetService.instance.create(
        name: '季度报告',
        description: '汇总季度销售',
        content: '总结 Q2 销售额、TOP3 亮点与风险',
        ownerAgentId: 'agent-a',
        ownerAgentName: 'Agent A',
      );

      final loaded = await InstructionSetService.instance.getByName('季度报告');
      expect(loaded, isNotNull);
      expect(loaded!.id, created.id);
      expect(loaded.content, '总结 Q2 销售额、TOP3 亮点与风险');
      expect(loaded.ownerAgentId, 'agent-a');
      expect(loaded.ownerAgentName, 'Agent A');
    });

    test('list filters by owner and orders by updated desc', () async {
      final service = InstructionSetService.instance;
      await service.create(
        name: 'a',
        content: 'c1',
        ownerAgentId: 'agent-a',
      );
      await service.create(
        name: 'b',
        content: 'c2',
        ownerAgentId: 'agent-b',
      );
      await service.create(
        name: 'c',
        content: 'c3',
        ownerAgentId: 'agent-a',
      );

      // list() 会确保内置系统指令「沉淀指令」存在，故全量为 4。
      final all = await service.list();
      expect(all.length, 4);
      expect(
        all.any((e) => e.name == InstructionSetService.systemInstructionName),
        isTrue,
      );

      final ownerA = await service.list(ownerAgentId: 'agent-a');
      expect(ownerA.length, 2);
      expect(ownerA.every((e) => e.ownerAgentId == 'agent-a'), isTrue);
    });

    test('create with duplicate name throws InstructionSetNameTaken', () async {
      final service = InstructionSetService.instance;
      await service.create(
        name: 'dup',
        content: 'c1',
        ownerAgentId: 'agent-a',
      );
      await expectLater(
        service.create(
          name: 'dup',
          content: 'c2',
          ownerAgentId: 'agent-b',
        ),
        throwsA(isA<InstructionSetNameTaken>()),
      );
    });

    test('update content/description/name', () async {
      final service = InstructionSetService.instance;
      final created = await service.create(
        name: '原始',
        description: '旧描述',
        content: '旧内容',
        ownerAgentId: 'agent-a',
      );

      final updated = await service.update(
        id: created.id,
        name: '新名',
        description: '新描述',
        content: '新内容',
      );
      expect(updated.name, '新名');
      expect(updated.description, '新描述');
      expect(updated.content, '新内容');
      expect(updated.ownerAgentId, 'agent-a');

      final reassigned = await service.update(
        id: created.id,
        ownerAgentId: 'agent-b',
        ownerAgentName: '助手 B',
      );
      expect(reassigned.ownerAgentId, 'agent-b');
      expect(reassigned.ownerAgentName, '助手 B');
      expect(reassigned.name, '新名');

      final reloaded = await service.getByName('新名');
      expect(reloaded!.content, '新内容');
      expect(reloaded.ownerAgentId, 'agent-b');
      expect(reloaded.ownerAgentName, '助手 B');
      expect(await service.getByName('原始'), isNull);
    });

    test('update with empty description clears it', () async {
      final service = InstructionSetService.instance;
      final created = await service.create(
        name: 'x',
        description: '要清空',
        content: 'c',
        ownerAgentId: 'agent-a',
      );
      final updated = await service.update(id: created.id, description: '');
      expect(updated.description, isNull);
    });

    test('delete removes the instruction', () async {
      final service = InstructionSetService.instance;
      final created = await service.create(
        name: '待删',
        content: 'c',
        ownerAgentId: 'agent-a',
      );
      await service.delete(created.id);
      expect(await service.getById(created.id), isNull);
      expect(await service.getByName('待删'), isNull);
      // 内置系统指令仍会由 list() 保证存在。
      final rest = await service.list();
      expect(
        rest.any((e) => e.name == InstructionSetService.systemInstructionName),
        isTrue,
      );
    });

    test('store record path helpers', () {
      const item = InstructionSet(
        id: 'abc',
        name: 'n',
        content: 'c',
        ownerAgentId: 'a',
        createdAt: 1,
        updatedAt: 2,
      );
      expect(item.relPath, 'sets/abc.json');
      expect(InstructionSet.isRecordPath('sets/abc.json'), isTrue);
      expect(InstructionSet.idFromRecordPath('sets/abc.json'), 'abc');
      expect(InstructionSet.isRecordPath('sets/abc/extra.json'), isFalse);
    });

    test('list seeds built-in system instruction 沉淀指令', () async {
      final service = InstructionSetService.instance;
      final all = await service.list();
      final system = all
          .where((e) => e.name == InstructionSetService.systemInstructionName)
          .toList();
      expect(system, hasLength(1));
      expect(system.single.content,
          InstructionSetService.systemInstructionContent);
      expect(system.single.ownerAgentId, '');
      expect(system.single.isPublic, isTrue);
      // 幂等：重复 list 不会产生重复系统指令。
      final again = await service.list();
      expect(
        again.where(
            (e) => e.name == InstructionSetService.systemInstructionName),
        hasLength(1),
      );
    });

    Map<String, dynamic> hubBuiltin() => {
          'id': 'hub-builtin',
          'name': '内置沉淀',
          'description': '',
          'body_preview': '沉淀...',
          'visibility': 'public',
          'visibility_version': 3,
          'owner_agent_id': '',
          'owner_agent_name': '',
          'default_agent_id': '',
          'default_agent_name': '',
          'builtin_id': InstructionSet.builtinDistillInstruction,
          'pinned': false,
          'send_on_select': true,
          'current': 2,
          'created_at': 10,
          'updated_at': 20,
          'updated_by': 'cli',
          'last_used_at': 0,
          'use_count': 0,
        };

    test('online list is Hub-authoritative and drains legacy rows as new writes',
        () async {
      final service = InstructionSetService.instance;
      await LocalDatabaseService().upsertInstructionSet(
        const InstructionSet(
          id: 'ghost-1',
          name: '幽灵旧行',
          content: '旧正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
        ).toRow(),
      );
      final calls = <String>[];
      final saveArgs = <Map<String, dynamic>>[];
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        calls.add(command);
        if (command == 'instructions.save') {
          saveArgs.add(Map<String, dynamic>.from(args));
        }
        if (command == 'instructions.list') {
          return {
            'ok': true,
            'count': 1,
            'instructions': [hubBuiltin()],
            'tombstones': <String>[],
          };
        }
        return {'ok': true, 'action': 'created'};
      };

      // list() 本身只读；bus null→可用时显式 drain 一次，遗留行按
      // create_only 新写上送，绝不拿本地 uuid 发 instructions.update。
      final items = await service.list();
      expect(items, hasLength(1));
      expect(items.single.id, 'hub-builtin');
      expect(items.where((item) => item.name == '幽灵旧行'), isEmpty);
      expect(calls, isNot(contains('instructions.update')));
      expect(saveArgs, hasLength(1));
      expect(saveArgs.single['create_only'], isTrue);
      expect(saveArgs.single.containsKey('id'), isFalse);
      expect(
        await LocalDatabaseService().queryInstructionSetById('ghost-1'),
        isNull,
      );
      // 在线列表还落了一份只读缓存，供下一次离线读使用。
      final cached =
          await LocalDatabaseService().queryInstructionSetById('hub-builtin');
      expect(cached?.cached, isTrue);
      expect(cached?.pendingSync, isFalse);
    });

    test('offline writes carry pending_sync and clear after online sync',
        () async {
      final service = InstructionSetService.instance;
      InstructionSetService.debugCommandAvailableOverride = () async => false;
      final created = await service.create(
        name: '离线新写',
        content: '待同步正文',
      );
      expect(created.pendingSync, isTrue);
      expect(
        (await LocalDatabaseService().queryInstructionSetById(created.id))
            ?.pendingSync,
        isTrue,
      );
      final offline = await service.list();
      expect(offline.where((item) => item.name == '离线新写'), hasLength(1));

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
        return {'ok': true, 'action': 'created', 'id': 'hub-new'};
      };
      final online = await service.list();
      expect(online.where((item) => item.name == '离线新写'), isEmpty);
      expect(calls, contains('instructions.save'));
      expect(
        await LocalDatabaseService().queryInstructionSetById(created.id),
        isNull,
      );
    });

    test('offline update on a cached Hub row replays update by Hub id',
        () async {
      final service = InstructionSetService.instance;
      // 在线 list/get 落下的只读缓存代表一条已存在的 Hub 记录。
      await LocalDatabaseService().upsertInstructionSet(
        const InstructionSet(
          id: 'hub-existing',
          name: '原名',
          content: '原正文',
          ownerAgentId: 'agent-a',
          ownerAgentName: '甲',
          createdAt: 1,
          updatedAt: 2,
          cached: true,
          hubId: 'hub-existing',
        ).toRow(),
      );
      InstructionSetService.debugCommandAvailableOverride = () async => false;
      final updated = await service.update(
        id: 'hub-existing',
        name: '改名',
        ownerAgentId: '',
      );
      expect(updated.hubId, 'hub-existing');
      expect(updated.pendingSync, isTrue);

      Map<String, dynamic>? updateArgs;
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.update') {
          updateArgs = Map<String, dynamic>.from(args);
        }
        if (command == 'instructions.list') {
          return {
            'ok': true,
            'count': 1,
            'instructions': [hubBuiltin()],
            'tombstones': <String>[],
          };
        }
        return {'ok': true};
      };
      await service.list();
      expect(updateArgs, isNotNull);
      expect(updateArgs!['id'], 'hub-existing');
      expect(updateArgs!['new_name'], '改名');
      expect(updateArgs!['public'], isTrue);
      expect(
        await LocalDatabaseService().queryInstructionSetById('hub-existing'),
        isNull,
      );
    });

    test('deleted builtin tombstone stops auto reseeding', () async {
      final service = InstructionSetService.instance;
      await LocalDatabaseService().upsertInstructionSet(
        const InstructionSet(
          id: 'builtin-1',
          name: '沉淀指令',
          content: '沉淀正文',
          ownerAgentId: '',
          builtinId: InstructionSet.builtinDistillInstruction,
          sendOnSelect: true,
          createdAt: 1,
          updatedAt: 2,
          cached: true,
          hubId: 'builtin-1',
        ).toRow(),
      );
      final calls = <String>[];
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        calls.add(command);
        if (command == 'instructions.get') {
          return {
            'ok': true,
            ...hubBuiltin(),
            'id': 'builtin-1',
            'content': '沉淀正文',
          };
        }
        if (command == 'instructions.list') {
          return {
            'ok': true,
            'count': 0,
            'instructions': <Map<String, dynamic>>[],
            'tombstones': [InstructionSet.builtinDistillInstruction],
          };
        }
        return {'ok': true};
      };
      await service.delete('builtin-1');
      final after = await service.list();
      expect(after, isEmpty);
      expect(calls, contains('instructions.delete'));
      expect(calls, isNot(contains('instructions.save')));
    });

    Map<String, dynamic> hubRecord({
      required String id,
      required String name,
      required String content,
      String builtinId = '',
      bool sendOnSelect = false,
    }) =>
        <String, dynamic>{
          ...hubBuiltin(),
          'id': id,
          'name': name,
          'content': content,
          'body_preview': content,
          'builtin_id': builtinId,
          'send_on_select': sendOnSelect,
        };

    Map<String, dynamic> listResponse(
      List<Map<String, dynamic>> items, {
      List<String> tombstones = const <String>[],
    }) =>
        <String, dynamic>{
          'ok': true,
          'count': items.length,
          'instructions': items,
          'tombstones': tombstones,
        };

    Map<String, dynamic> cachedRow({
      required String id,
      required String name,
      required String content,
      String builtinId = '',
      bool pendingDelete = false,
    }) =>
        InstructionSet(
          id: id,
          name: name,
          content: content,
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          builtinId: builtinId,
          cached: true,
          hubId: id,
          pendingDelete: pendingDelete,
        ).toRow();

    Map<String, dynamic> hubSummary({
      required String id,
      required String name,
      required String preview,
      String builtinId = '',
      bool sendOnSelect = false,
      int updatedAt = 20,
    }) =>
        <String, dynamic>{
          ...hubBuiltin(),
          'id': id,
          'name': name,
          'body_preview': preview,
          'builtin_id': builtinId,
          'send_on_select': sendOnSelect,
          'updated_at': updatedAt,
        };

    Map<String, dynamic> errorResponse(
      String code, {
      bool retryable = false,
      String message = 'hub error',
    }) =>
        <String, dynamic>{
          'ok': false,
          'error': <String, dynamic>{
            'code': code,
            'message': message,
            'retryable': retryable,
          },
        };

    test('applyRemoteChange bumps revision and notifies listeners', () {
      final service = InstructionSetService.instance;
      var notifications = 0;
      void listener() => notifications++;
      service.addListener(listener);
      final before = service.revision;
      service.applyRemoteChange();
      expect(service.revision, before + 1);
      expect(notifications, 1);
      service.removeListener(listener);
    });

    // ------------------------- 第二轮修复 -------------------------

    test('online list hydrates full bodies so offline list/get/update/delete work',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      // Hub list 只有摘要；正文只能由 false→true 的后台 hydrate 用 get 补齐。
      final remote = <String, dynamic>{
        ...hubBuiltin(),
        'id': 'hub-1',
        'name': '周报',
        'body_preview': '总结本周',
        'builtin_id': InstructionSet.builtinDistillInstruction,
        'send_on_select': true,
      };
      final calls = <Map<String, dynamic>>[];
      void record(String command, Map<String, dynamic> args) => calls.add(
            <String, dynamic>{
              'command': command,
              'args': Map<String, dynamic>.from(args),
            },
          );
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        record(command, args);
        if (command == 'instructions.list') return listResponse([remote]);
        if (command == 'instructions.get') {
          return <String, dynamic>{
            'ok': true,
            ...remote,
            'content': '总结本周',
          };
        }
        return <String, dynamic>{'ok': true};
      };

      // 真实时序：只在线 list()，绝不先手工 getById() 掩盖空缓存正文。
      final online = await service.list();
      expect(online.single.id, 'hub-1');
      expect((await db.queryInstructionSetById('hub-1'))?.cached, isTrue);
      expect((await db.queryInstructionSetById('hub-1'))?.content, isEmpty);
      await InstructionSetService.debugWaitForBackground();
      expect(
        calls.where((call) => call['command'] == 'instructions.get'),
        hasLength(1),
      );
      expect((await db.queryInstructionSetById('hub-1'))?.content, '总结本周');

      InstructionSetService.debugCommandAvailableOverride = () async => false;
      InstructionSetService.debugCommandCallOverride = null;
      final offline = await service.list();
      expect(offline.where((item) => item.id == 'hub-1').single.content,
          '总结本周');
      expect((await service.getById('hub-1'))?.content, '总结本周');

      final updated = await service.update(id: 'hub-1', content: '总结本月');
      expect(updated.content, '总结本月');
      expect(updated.pendingSync, isTrue);
      expect(updated.cached, isFalse);
      expect(updated.hubId, 'hub-1');
      expect((await service.getById('hub-1'))?.content, '总结本月');
      expect(
        (await service.list()).where((item) => item.id == 'hub-1').single.content,
        '总结本月',
      );

      await service.delete('hub-1');
      expect(await service.getById('hub-1'), isNull);
      expect((await service.list()).where((item) => item.id == 'hub-1'),
          isEmpty);
      final tombstone = await db.queryInstructionSetById('hub-1');
      expect(tombstone?.pendingDelete, isTrue);
      expect(tombstone?.hubId, 'hub-1');

      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        record(command, args);
        if (command == 'instructions.list') return listResponse([remote]);
        return <String, dynamic>{'ok': true};
      };
      await service.drainPending();
      expect(
        calls.any((call) =>
            call['command'] == 'instructions.delete' &&
            call['args']['id'] == 'hub-1'),
        isTrue,
      );
      // 墓碑上送成功即删；这里没有再调 list，所以不会被重新缓存。
      expect(await db.queryInstructionSetById('hub-1'), isNull);
    });

    test('online list is read-only when there are no pending rows', () async {
      final commands = <String>[];
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        commands.add(command);
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        return <String, dynamic>{'ok': true};
      };
      // 第一次上线允许后台 hydrate 补正文；稳定后第二次 list 必须是纯读，
      // 不发任何写命令，也不逐条 get。
      await InstructionSetService.instance.list();
      await InstructionSetService.debugWaitForBackground();
      commands.clear();
      await InstructionSetService.instance.list();
      expect(commands.where((command) => command != 'instructions.list'),
          isEmpty);
    });

    test('drain failure keeps the local row and retries on the next drain',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      InstructionSetService.debugCommandAvailableOverride = () async => false;
      final created = await service.create(
        name: '离线',
        content: '待同步正文',
      );
      expect(created.pendingSync, isTrue);

      var fail = true;
      final saveArgs = <Map<String, dynamic>>[];
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        if (command == 'instructions.save') {
          saveArgs.add(Map<String, dynamic>.from(args));
          if (fail) {
            return <String, dynamic>{
              'ok': false,
              'error': <String, dynamic>{
                'code': 'unavailable',
                'message': 'bus down',
                'retryable': true,
              },
            };
          }
          return <String, dynamic>{'ok': true, 'action': 'created'};
        }
        return <String, dynamic>{'ok': true};
      };

      await expectLater(
        service.drainPending(),
        throwsA(isA<InstructionCommandException>()),
      );
      expect(await db.queryInstructionSetById(created.id), isNotNull);
      expect(InstructionSetService.debugLastDrainError, isNotNull);

      fail = false;
      await service.drainPending();
      expect(saveArgs, hasLength(2));
      expect(saveArgs.every((args) => args['create_only'] == true), isTrue);
      expect(await db.queryInstructionSetById(created.id), isNull);
      expect(InstructionSetService.debugLastDrainError, isNull);
    });

    test('bus null→available transition drains pending rows exactly once',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      InstructionSetService.debugCommandAvailableOverride = () async => false;
      final created = await service.create(name: '离线', content: '待同步正文');
      final saves = <Map<String, dynamic>>[];
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.save') {
          saves.add(Map<String, dynamic>.from(args));
        }
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        return <String, dynamic>{'ok': true};
      };
      await service.list();
      expect(saves, hasLength(1));
      expect(saves.single['create_only'], isTrue);
      expect(await db.queryInstructionSetById(created.id), isNull);
      await service.list();
      expect(saves, hasLength(1));
    });

    test('viewer-filtered hidden builtin is never overwritten', () async {
      final commands = <String>[];
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        commands.add(command);
        if (command == 'instructions.list') {
          if (args.containsKey('viewer') || args.containsKey('owner')) {
            return listResponse(
                [hubRecord(id: 'other', name: '普通', content: '')]);
          }
          // 不带 owner/viewer 的独立 list 仍能看到改名 / 改私有的内置指令。
          return listResponse([
            hubRecord(
              id: 'builtin-renamed',
              name: '我的沉淀',
              content: '用户正文',
              builtinId: InstructionSet.builtinDistillInstruction,
              sendOnSelect: true,
            ),
          ]);
        }
        return <String, dynamic>{'ok': true};
      };
      await InstructionSetService.instance.list(viewerAgentId: 'agent-b');
      expect(commands, isNot(contains('instructions.save')));
      expect(commands.where((c) => c == 'instructions.list'), hasLength(2));
    });

    test('writing a read cache never clobbers a same-name pending row',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.list') {
          return listResponse([
            hubBuiltin(),
            hubRecord(id: 'hub-1', name: '周报', content: '远端正文'),
          ]);
        }
        return <String, dynamic>{'ok': true};
      };
      // 先把 bus 翻成可用，避免本次插入的 pending 行立刻被 drain 上送。
      await service.currentRevision();
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'local-1',
          name: '周报',
          content: '本地正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          pendingSync: true,
        ).toRow(),
      );
      final items = await service.list();
      expect(items.where((item) => item.id == 'local-1').single.content,
          '本地正文');
      final local = await db.queryInstructionSetById('local-1');
      expect(local?.pendingSync, isTrue);
      expect(local?.content, '本地正文');
      // 同名 Hub 项的缓存被跳过，不能借 UNIQUE(name) 把本地行替换掉。
      expect(await db.queryInstructionSetById('hub-1'), isNull);
    });

    test('viewer-filtered list purges the cache using the full remote set',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      await db.upsertInstructionSet(
        cachedRow(id: 'private-1', name: '私有指令', content: '私有正文'),
      );
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.list') {
          if (args.containsKey('viewer')) {
            // viewer 过滤后看不到 private-1，但它仍在 Hub 全量列表里。
            return listResponse([hubBuiltin()]);
          }
          return listResponse([
            hubBuiltin(),
            hubRecord(id: 'private-1', name: '私有指令', content: ''),
          ]);
        }
        return <String, dynamic>{'ok': true};
      };
      await service.list(viewerAgentId: 'agent-b');
      expect(await db.queryInstructionSetById('private-1'), isNotNull);
    });

    test('builtin seeding happens once per pouch and Hub tombstones win',
        () async {
      final service = InstructionSetService.instance;
      var saves = 0;
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.save') saves++;
        if (command == 'instructions.list') {
          return listResponse(
            <Map<String, dynamic>>[],
            tombstones: <String>[InstructionSet.builtinDistillInstruction],
          );
        }
        return <String, dynamic>{'ok': true};
      };
      await service.list();
      await service.list();
      expect(saves, 0);

      service.resetForPouchSwitch();
      StoreService.instance.currentPouchIdOverride = 'pouch-seed';
      final seedArgs = <Map<String, dynamic>>[];
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.save') {
          saves++;
          seedArgs.add(Map<String, dynamic>.from(args));
        }
        if (command == 'instructions.list') {
          return listResponse(<Map<String, dynamic>>[]);
        }
        return <String, dynamic>{'ok': true};
      };
      await service.list();
      await service.list();
      expect(saves, 1);
      expect(seedArgs.single['create_only'], isTrue);
      expect(seedArgs.single['builtin_id'],
          InstructionSet.builtinDistillInstruction);
    });

    test('busDown read errors fall back to the SQLite read cache', () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      await db.upsertInstructionSet(
        cachedRow(id: 'hub-1', name: '周报', content: '缓存正文'),
      );
      var listDown = true;
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.list') {
          if (listDown) {
            return <String, dynamic>{
              'ok': false,
              'error': <String, dynamic>{
                'code': 'unknown_command',
                'message': 'unknown command',
              },
            };
          }
          return listResponse([hubBuiltin()]);
        }
        if (command == 'instructions.get' ||
            command == 'instructions.history') {
          return <String, dynamic>{
            'ok': false,
            'error': <String, dynamic>{
              'code': 'unavailable',
              'message': 'bus down',
              'retryable': true,
            },
          };
        }
        return <String, dynamic>{'ok': true};
      };

      expect(
        (await service.list()).where((item) => item.id == 'hub-1').single.content,
        '缓存正文',
      );
      expect((await service.getById('hub-1'))?.content, '缓存正文');
      expect((await service.getByName('周报'))?.content, '缓存正文');
      expect(await service.history(id: 'hub-1'), isNotEmpty);

      // 远端已删的 cached 行会在下一次在线 list 成功后清掉，绝不诈尸。
      listDown = false;
      expect((await service.list()).where((item) => item.id == 'hub-1'),
          isEmpty);
      expect(await db.queryInstructionSetById('hub-1'), isNull);
    });

    test('drain handles cached / new / update / legacy / tombstone rows',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      await db.upsertInstructionSet(
        cachedRow(id: 'cached-1', name: '缓存行', content: '缓存正文'),
      );
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'new-1',
          name: '离线新写',
          content: '新正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 3,
          pendingSync: true,
        ).toRow(),
      );
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'upd-1',
          name: '离线改名',
          content: '改后正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 4,
          pendingSync: true,
          hubId: 'hub-upd',
        ).toRow(),
      );
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'legacy-1',
          name: '升级遗留',
          content: '旧正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 5,
        ).toRow(),
      );
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'del-1',
          name: '__deleted__del-1',
          content: '',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 6,
          pendingSync: true,
          pendingDelete: true,
          hubId: 'hub-del',
        ).toRow(),
      );

      final calls = <Map<String, dynamic>>[];
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        calls.add(<String, dynamic>{
          'command': command,
          'args': Map<String, dynamic>.from(args),
        });
        if (command == 'instructions.list') return listResponse([hubBuiltin()]);
        return <String, dynamic>{'ok': true};
      };
      await service.drainPending();

      final updates = calls
          .where((call) => call['command'] == 'instructions.update')
          .toList();
      expect(updates, hasLength(1));
      expect(updates.single['args']['id'], 'hub-upd');
      expect(updates.single['args']['new_name'], '离线改名');
      final saves = calls
          .where((call) => call['command'] == 'instructions.save')
          .toList();
      expect(saves, hasLength(2));
      expect(saves.every((call) => call['args']['create_only'] == true), isTrue);
      expect(
        saves.every((call) => !call['args'].containsKey('id')),
        isTrue,
      );
      final deletes = calls
          .where((call) => call['command'] == 'instructions.delete')
          .toList();
      expect(deletes, hasLength(1));
      expect(deletes.single['args']['id'], 'hub-del');
      // cached 行绝不上送，也绝不被删。
      expect((await db.queryInstructionSetById('cached-1'))?.cached, isTrue);
      for (final id in <String>['new-1', 'upd-1', 'legacy-1', 'del-1']) {
        expect(await db.queryInstructionSetById(id), isNull);
      }
    });

    test('nested data error keeps the Hub business code', () async {
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        return <String, dynamic>{
          'data': <String, dynamic>{
            'ok': false,
            'error': <String, dynamic>{
              'code': 'already_exists',
              'message': '同名指令已存在',
            },
          },
        };
      };
      await expectLater(
        InstructionSetService.instance.create(name: '重名', content: '正文'),
        throwsA(isA<InstructionSetNameTaken>()),
      );
    });

    test('online create sends create_only and maps already_exists', () async {
      Map<String, dynamic>? saveArgs;
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.save') {
          saveArgs = Map<String, dynamic>.from(args);
          return <String, dynamic>{
            'ok': false,
            'error': <String, dynamic>{
              'code': 'already_exists',
              'message': '同名指令已存在',
            },
          };
        }
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        return <String, dynamic>{'ok': true};
      };
      await expectLater(
        InstructionSetService.instance.create(name: '周报', content: '正文'),
        throwsA(isA<InstructionSetNameTaken>()),
      );
      expect(saveArgs?['create_only'], isTrue);
    });

    test('bus false→true flip finishes rename-then-create without manual drain',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'new-1',
          name: '周报',
          content: '本地正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          pendingSync: true,
        ).toRow(),
      );
      final saves = <Map<String, dynamic>>[];
      var firstClash = true;
      InstructionSetService.debugCommandAvailableOverride = () async => false;
      await service.currentRevision();
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.save') {
          saves.add(Map<String, dynamic>.from(args));
          if (firstClash && args['name'] == '周报') {
            firstClash = false;
            return <String, dynamic>{
              'ok': false,
              'error': <String, dynamic>{
                'code': 'already_exists',
                'message': '同名指令已存在',
              },
            };
          }
          return <String, dynamic>{'ok': true, 'action': 'created'};
        }
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        return <String, dynamic>{'ok': true};
      };

      // 端到端只靠 _bus() 的 false→true 翻转；不手工连调两次 drain。
      await service.list();
      await InstructionSetService.debugWaitForBackground();
      expect(saves, hasLength(2));
      expect(saves.first['name'], '周报');
      expect(saves.last['name'], '周报 (本机副本)');
      expect(saves.last['content'], '本地正文');
      expect(saves.last['create_only'], isTrue);
      expect(await db.queryInstructionSetById('new-1'), isNull);
      expect(InstructionSetService.debugLastDrainError, isNull);
    });

    test('not_found on offline update converts to create_only in one drain',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'upd-1',
          name: '离线改名',
          content: '本地正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          pendingSync: true,
          hubId: 'hub-upd',
        ).toRow(),
      );
      Map<String, dynamic>? saveArgs;
      InstructionSetService.debugCommandAvailableOverride = () async => false;
      await service.currentRevision();
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.update') {
          return <String, dynamic>{
            'ok': false,
            'error': <String, dynamic>{
              'code': 'not_found',
              'message': '没有这条指令',
            },
          };
        }
        if (command == 'instructions.save') {
          saveArgs = Map<String, dynamic>.from(args);
        }
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        return <String, dynamic>{'ok': true};
      };

      // 同一 drain 内有界重跑：not_found 转新写后立刻 create_only 上送。
      await service.list();
      await InstructionSetService.debugWaitForBackground();
      expect(saveArgs?['create_only'], isTrue);
      expect(saveArgs?['name'], '离线改名');
      expect(saveArgs?['content'], '本地正文');
      expect(await db.queryInstructionSetById('upd-1'), isNull);
      expect(InstructionSetService.debugLastDrainError, isNull);
    });

    test('pendingDelete tombstone survives busDown, clears on not_found',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'del-1',
          name: '__deleted__del-1',
          content: '',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          pendingSync: true,
          pendingDelete: true,
          hubId: 'hub-del',
        ).toRow(),
      );
      var down = true;
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.delete') {
          if (down) {
            return <String, dynamic>{
              'ok': false,
              'error': <String, dynamic>{
                'code': 'unavailable',
                'message': 'bus down',
                'retryable': true,
              },
            };
          }
          return <String, dynamic>{
            'ok': false,
            'error': <String, dynamic>{
              'code': 'not_found',
              'message': '没有这条指令',
            },
          };
        }
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        return <String, dynamic>{'ok': true};
      };

      await expectLater(
        service.drainPending(),
        throwsA(isA<InstructionCommandException>()),
      );
      expect(await db.queryInstructionSetById('del-1'), isNotNull);
      down = false;
      await service.drainPending();
      expect(await db.queryInstructionSetById('del-1'), isNull);
    });

    test('pouch reset uses real timing and keeps all scoped tombstones',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      StoreService.instance.currentPouchIdOverride = 'pouch-a';
      await db.upsertInstructionSet(
        cachedRow(
          id: 'builtin-a',
          name: '沉淀指令',
          content: '正文',
          builtinId: InstructionSet.builtinDistillInstruction,
        ),
      );
      InstructionSetService.debugCommandAvailableOverride = () async => false;
      await service.delete('builtin-a');
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getStringList('instruction_builtin_tombstones_v1:pouch-a'),
        contains(InstructionSet.builtinDistillInstruction),
      );
      expect(
        prefs.getStringList('instruction_builtin_tombstones_v1'),
        isNull,
      );

      // 先把 bus 翻成可用，再按生产真实时序 reset（切换前）→ 改 pouch。
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.list') {
          return listResponse(<Map<String, dynamic>>[]);
        }
        return <String, dynamic>{'ok': true};
      };
      await service.currentRevision();
      service.resetForPouchSwitch();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(
        prefs.getStringList('instruction_builtin_tombstones_v1:pouch-a'),
        contains(InstructionSet.builtinDistillInstruction),
      );
      StoreService.instance.currentPouchIdOverride = 'pouch-b';

      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'switch-1',
          name: '切换后待上送',
          content: '切换袋子后写入',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          pendingSync: true,
        ).toRow(),
      );
      var seedSaves = 0;
      final pendingSaves = <Map<String, dynamic>>[];
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.save') {
          if (args['builtin_id'] == InstructionSet.builtinDistillInstruction) {
            seedSaves++;
          } else {
            pendingSaves.add(Map<String, dynamic>.from(args));
          }
        }
        if (command == 'instructions.list') {
          return listResponse(<Map<String, dynamic>>[]);
        }
        return <String, dynamic>{'ok': true};
      };
      await service.list();
      await InstructionSetService.debugWaitForBackground();
      // reset 把 bus/pouch 状态清零，新袋子的 pending 行等到了 false→true drain。
      expect(pendingSaves, hasLength(1));
      expect(pendingSaves.single['name'], '切换后待上送');
      expect(await db.queryInstructionSetById('switch-1'), isNull);
      expect(seedSaves, 1);
      expect(
        prefs.getStringList('instruction_builtin_tombstones_v1:pouch-a'),
        contains(InstructionSet.builtinDistillInstruction),
      );
    });

    // ------------------------- 第三轮修复 -------------------------

    test('old SQLite rows already migrated to Hub are cleaned before drain',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'legacy-1',
          name: '旧已迁移',
          content: '旧快照正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
        ).toRow(),
      );
      final saves = <Map<String, dynamic>>[];
      InstructionSetService.debugCommandAvailableOverride = () async => false;
      await service.currentRevision();
      final migrated = hubSummary(
        id: 'hub-old',
        name: '旧已迁移',
        preview: '远端正文',
      );
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.save') {
          saves.add(Map<String, dynamic>.from(args));
        }
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin(), migrated]);
        }
        return <String, dynamic>{'ok': true};
      };
      await service.list();
      await InstructionSetService.debugWaitForBackground();
      expect(saves, isEmpty);
      expect(await db.queryInstructionSetById('legacy-1'), isNull);
    });

    test('changed updated_at / body_preview clears stale cached body', () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      await db.upsertInstructionSet(
        InstructionSet(
          id: 'hub-1',
          name: '周报',
          content: '旧正文',
          bodyPreview: '旧预览',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 10,
          cached: true,
          hubId: 'hub-1',
        ).toRow(),
      );
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.list') {
          return listResponse([
            hubBuiltin(),
            hubSummary(
              id: 'hub-1',
              name: '周报',
              preview: '新预览',
              updatedAt: 11,
            ),
          ]);
        }
        if (command == 'instructions.get') {
          return errorResponse('unavailable',
              retryable: true, message: 'bus down');
        }
        return <String, dynamic>{'ok': true};
      };
      await service.currentRevision();
      await service.list();
      await InstructionSetService.debugWaitForBackground();
      final cached = await db.queryInstructionSetById('hub-1');
      expect(cached?.content, isEmpty);
      expect(cached?.bodyPreview, '新预览');
    });

    test('applyRemoteChange invalidates matching body and forces full list',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      await db.upsertInstructionSet(
        cachedRow(id: 'hub-1', name: '周报', content: '旧正文'),
      );
      final calls = <String>[];
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        calls.add(command);
        if (command == 'instructions.list') {
          return listResponse([
            hubBuiltin(),
            hubSummary(
              id: 'hub-1',
              name: '周报',
              preview: '新预览',
              updatedAt: 21,
            ),
          ]);
        }
        if (command == 'instructions.get') {
          return errorResponse('unavailable',
              retryable: true, message: 'bus down');
        }
        return <String, dynamic>{'ok': true};
      };
      await service.currentRevision();
      service.applyRemoteChange(<String, dynamic>{
        'id': 'hub-1',
        'op': 'update',
        'revision': 2,
      });
      await InstructionSetService.debugWaitForBackground();
      expect(calls, contains('instructions.list'));
      final cached = await db.queryInstructionSetById('hub-1');
      expect(cached?.content, isEmpty);
      expect(cached?.bodyPreview, '新预览');
    });

    test('applyRemoteChange delete removes cached row before offline', () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      await db.upsertInstructionSet(
        cachedRow(id: 'hub-1', name: '周报', content: '缓存正文'),
      );
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        if (command == 'instructions.get') {
          return errorResponse('unavailable',
              retryable: true, message: 'bus down');
        }
        return <String, dynamic>{'ok': true};
      };
      await service.currentRevision();
      service.applyRemoteChange(<String, dynamic>{
        'id': 'hub-1',
        'op': 'delete',
      });
      await InstructionSetService.debugWaitForBackground();
      expect(await db.queryInstructionSetById('hub-1'), isNull);
      InstructionSetService.debugCommandAvailableOverride = () async => false;
      final offline = await service.list();
      expect(offline.where((item) => item.id == 'hub-1'), isEmpty);
    });

    test('getById not_found synchronously clears the cached row', () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      await db.upsertInstructionSet(
        cachedRow(id: 'hub-1', name: '周报', content: '缓存正文'),
      );
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.get') {
          return errorResponse('not_found', message: '没有这条指令');
        }
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        return <String, dynamic>{'ok': true};
      };
      await service.currentRevision();
      expect(await service.getById('hub-1'), isNull);
      expect(await db.queryInstructionSetById('hub-1'), isNull);
    });

    test('Hub tombstones replace cached set and sync the scoped key', () async {
      final service = InstructionSetService.instance;
      StoreService.instance.currentPouchIdOverride = 'tomb-sync';
      const key = 'instruction_builtin_tombstones_v1:tomb-sync';
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        key,
        <String>[InstructionSet.builtinDistillInstruction],
      );
      var mode = 0;
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.list') {
          if (mode == 1) {
            return listResponse(
              <Map<String, dynamic>>[],
              tombstones: <String>[
                InstructionSet.builtinDistillInstruction,
              ],
            );
          }
          return listResponse([hubBuiltin()]);
        }
        return <String, dynamic>{'ok': true};
      };
      await service.list();
      await InstructionSetService.debugWaitForBackground();
      expect(prefs.getStringList(key), isNull);
      mode = 1;
      await service.list();
      await InstructionSetService.debugWaitForBackground();
      expect(
        prefs.getStringList(key),
        contains(InstructionSet.builtinDistillInstruction),
      );
      mode = 0;
      await service.list();
      await InstructionSetService.debugWaitForBackground();
      expect(prefs.getStringList(key), isNull);
    });

    test('forbidden is read-only fallback, visible, and never cooldown-retried',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      await db.upsertInstructionSet(
        cachedRow(id: 'hub-1', name: '周报', content: '缓存正文'),
      );
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'pending-forbidden',
          name: '待上送',
          content: '本地正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          pendingSync: true,
        ).toRow(),
      );
      final saves = <Map<String, dynamic>>[];
      InstructionSetService.debugCommandAvailableOverride = () async => false;
      await service.currentRevision();
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.list') {
          return errorResponse('forbidden', message: 'role gate');
        }
        if (command == 'instructions.save') {
          saves.add(Map<String, dynamic>.from(args));
          return errorResponse('forbidden', message: 'role gate');
        }
        return <String, dynamic>{'ok': true};
      };
      final items = await service.list();
      expect(items.where((item) => item.id == 'hub-1'), hasLength(1));
      expect(service.readOnly, isTrue);
      expect(service.lastDrainError, isA<InstructionCommandException>());
      expect(InstructionSetService.debugDrainRetryPaused, isTrue);
      expect(
        InstructionSetService.debugNextDrainRetryAt.isBefore(DateTime.now()),
        isTrue,
      );
      expect(saves, hasLength(1));
      await service.list();
      await service.list();
      expect(saves, hasLength(1)); // 没有每 2 秒重发全量 pending。
      final created = await service.create(
        name: '本地新写',
        content: '只落本地',
      );
      expect(created.pendingSync, isTrue);
      expect(saves, hasLength(2));
      await InstructionSetService.debugWaitForBackground();
    });

    test('invalid_args also falls back to the read-only cache', () async {
      final service = InstructionSetService.instance;
      await LocalDatabaseService().upsertInstructionSet(
        cachedRow(id: 'hub-1', name: '周报', content: '缓存正文'),
      );
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.list' ||
            command == 'instructions.get') {
          return errorResponse('invalid_args', message: 'bad args');
        }
        return <String, dynamic>{'ok': true};
      };
      final items = await service.list();
      expect(
        items.where((item) => item.id == 'hub-1').single.content,
        '缓存正文',
      );
      expect(service.readOnly, isTrue);
      expect((await service.getById('hub-1'))?.content, '缓存正文');
      await InstructionSetService.debugWaitForBackground();
    });

    test('builtin seeding failure is swallowed and recorded', () async {
      final service = InstructionSetService.instance;
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.list') {
          return listResponse(<Map<String, dynamic>>[]);
        }
        if (command == 'instructions.save') {
          return errorResponse('instructions_error', message: 'seed failed');
        }
        return <String, dynamic>{'ok': true};
      };
      expect(await service.list(), isEmpty);
      expect(service.lastSeedError, isA<InstructionCommandException>());
      await InstructionSetService.debugWaitForBackground();
    });

    test('permanent row error is isolated with exponential row backoff',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'bad-1',
          name: '坏行',
          content: '坏正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          pendingSync: true,
        ).toRow(),
      );
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'good-2',
          name: '好行',
          content: '好正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 3,
          pendingSync: true,
        ).toRow(),
      );
      final saves = <Map<String, dynamic>>[];
      InstructionSetService.debugCommandAvailableOverride = () async => false;
      await service.currentRevision();
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.save') {
          saves.add(Map<String, dynamic>.from(args));
          if (args['name'] == '坏行') {
            return errorResponse('instructions_error', message: 'bad row');
          }
          return <String, dynamic>{'ok': true};
        }
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        return <String, dynamic>{'ok': true};
      };
      await service.list();
      await InstructionSetService.debugWaitForBackground();
      expect(await db.queryInstructionSetById('bad-1'), isNotNull);
      expect(await db.queryInstructionSetById('good-2'), isNull);
      expect(saves.where((args) => args['name'] == '好行'), hasLength(1));
      expect(
        InstructionSetService.debugRowRetryAt('bad-1')?.isAfter(DateTime.now()),
        isTrue,
      );
      // 行级退避不再把整个在线会话锁死：pause 保持 false，下一次 `_bus()`
      // 在 retryAt 到期后会重新排程一次 drain。
      expect(InstructionSetService.debugDrainRetryPaused, isFalse);
      expect(
        InstructionSetService.debugNextDrainRetryAt.isAfter(DateTime.now()),
        isTrue,
      );
      final before = saves.length;
      await service.drainPending();
      expect(saves, hasLength(before)); // 坏行在退避窗口内被行级跳过。
    });

    test('all Hub lookups use hubId when local row id differs', () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      final calls = <Map<String, dynamic>>[];
      final full = <String, dynamic>{
        ...hubSummary(
          id: 'hub-real',
          name: '映射指令',
          preview: '远端全文',
          updatedAt: 20,
        ),
        'content': '远端全文',
      };
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        calls.add(<String, dynamic>{
          'command': command,
          'args': Map<String, dynamic>.from(args),
        });
        if (command == 'instructions.get') {
          return <String, dynamic>{'ok': true, ...full};
        }
        if (command == 'instructions.history') {
          return <String, dynamic>{'ok': true, 'revisions': <Map<String, dynamic>>[]};
        }
        if (command == 'instructions.rollback') {
          return <String, dynamic>{'ok': true, 'id': 'hub-real'};
        }
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        return <String, dynamic>{'ok': true};
      };
      await service.currentRevision();
      await db.upsertInstructionSet(
        InstructionSet(
          id: 'local-id',
          name: '映射指令',
          content: '缓存正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          cached: true,
          hubId: 'hub-real',
        ).toRow(),
      );
      expect(await service.getById('local-id'), isNotNull);
      await service.history(id: 'local-id');
      await service.rollback(id: 'local-id', revision: 1);
      await service.update(id: 'local-id', content: '改后全文');
      await service.delete('local-id');
      final targeted = calls.where((call) => const <String>{
            'instructions.get',
            'instructions.history',
            'instructions.rollback',
            'instructions.update',
            'instructions.delete',
          }.contains(call['command'])).toList();
      expect(targeted, isNotEmpty);
      expect(targeted.every((call) => call['args']['id'] == 'hub-real'), isTrue);
      expect(await db.queryInstructionSetById('local-id'), isNull);
      await InstructionSetService.debugWaitForBackground();
    });

    test('online edit of a pending local uuid stays local', () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      final calls = <String>[];
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        calls.add(command);
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        return <String, dynamic>{'ok': true};
      };
      await service.currentRevision();
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'local-new',
          name: '离线新写',
          content: '原文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          pendingSync: true,
        ).toRow(),
      );
      final updated = await service.update(id: 'local-new', content: '改后');
      expect(updated.content, '改后');
      expect(updated.pendingSync, isTrue);
      expect(updated.hubId, isEmpty);
      expect((await db.queryInstructionSetById('local-new'))?.content, '改后');
      expect(calls, isNot(contains('instructions.update')));
      expect(calls, isNot(contains('instructions.get')));
      await InstructionSetService.debugWaitForBackground();
    });

    test('update new_name collision becomes local copy in one drain', () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'upd-1',
          name: '改名',
          content: '本地正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          pendingSync: true,
          hubId: 'hub-upd',
        ).toRow(),
      );
      final updates = <Map<String, dynamic>>[];
      final saves = <Map<String, dynamic>>[];
      InstructionSetService.debugCommandAvailableOverride = () async => false;
      await service.currentRevision();
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.update') {
          updates.add(Map<String, dynamic>.from(args));
          return errorResponse('already_exists', message: '同名指令已存在');
        }
        if (command == 'instructions.save') {
          saves.add(Map<String, dynamic>.from(args));
        }
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        return <String, dynamic>{'ok': true};
      };
      await service.list();
      await InstructionSetService.debugWaitForBackground();
      expect(updates, hasLength(1));
      expect(saves, hasLength(1));
      expect(saves.single['name'], '改名 (本机副本)');
      expect(saves.single['content'], '本地正文');
      expect(saves.single['create_only'], isTrue);
      expect(await db.queryInstructionSetById('upd-1'), isNull);
    });

    test('pending local row never sends local uuid to history/rollback',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      final calls = <String>[];
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        calls.add(command);
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        return <String, dynamic>{'ok': true};
      };
      await service.currentRevision();
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'local-pending',
          name: '离线新写',
          content: '本地正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          pendingSync: true,
        ).toRow(),
      );
      final revisions = await service.history(id: 'local-pending');
      expect(revisions, hasLength(1));
      await expectLater(
        service.rollback(id: 'local-pending', revision: 1),
        throwsA(isA<InstructionCommandUnavailable>()),
      );
      expect(calls, isNot(contains('instructions.history')));
      expect(calls, isNot(contains('instructions.rollback')));
      expect(calls, isNot(contains('instructions.get')));
      await InstructionSetService.debugWaitForBackground();
    });

    // ------------------------- 第四轮修复（最终门禁） -------------------------

    test('R4-1 expired row backoff is re-drained by one list()', () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      var clock = DateTime(2026, 12, 1, 9);
      InstructionSetService.debugNowOverride = () => clock;
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'backoff-1',
          name: '坏行',
          content: '待上送正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          pendingSync: true,
        ).toRow(),
      );
      InstructionSetService.debugCommandAvailableOverride = () async => false;
      await service.currentRevision();

      var fail = true;
      final saves = <Map<String, dynamic>>[];
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        if (command == 'instructions.save') {
          saves.add(Map<String, dynamic>.from(args));
          if (fail) {
            return errorResponse('instructions_error', message: 'bad row');
          }
          return <String, dynamic>{'ok': true, 'id': 'hub-backoff-1'};
        }
        return <String, dynamic>{'ok': true};
      };

      // 首次上线：一条 pending 行拿非重试错误，进入 2 秒行级退避。
      await service.list();
      expect(saves, hasLength(1));
      expect(await db.queryInstructionSetById('backoff-1'), isNotNull);
      expect(InstructionSetService.debugDrainRetryPaused, isFalse);
      final retryAt = InstructionSetService.debugRowRetryAt('backoff-1');
      expect(retryAt, isNotNull);
      expect(retryAt!.isAfter(clock), isTrue);
      // 退避窗口内反复读不会重发，也不会重新锁死整个在线会话。
      await service.list();
      await service.currentRevision();
      expect(saves, hasLength(1));

      // 真实时序：退避到期后仅靠一次 list() 就重新上送成功。
      clock = clock.add(const Duration(seconds: 3));
      fail = false;
      await service.list();
      await InstructionSetService.debugWaitForBackground();
      expect(saves, hasLength(2));
      expect(saves.last['content'], '待上送正文');
      expect(await db.queryInstructionSetById('backoff-1'), isNull);
      expect(InstructionSetService.debugLastDrainError, isNull);
    });

    test('R4-1 forbidden recovery drains queued writes after a successful list',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      InstructionSetService.debugCommandAvailableOverride = () async => false;
      final created = await service.create(
        name: '待上送',
        content: '排队正文',
      );
      expect(created.pendingSync, isTrue);

      var forbidden = true;
      final saves = <Map<String, dynamic>>[];
      // Hub 的内置沉淀指令用 App 默认名：避免离线播种产生的本地遗留行在
      // 恢复后被 legacy 对账当成新指令重复上送（与本用例无关）。
      Map<String, dynamic> remoteBuiltin() => <String, dynamic>{
            ...hubBuiltin(),
            'name': InstructionSetService.systemInstructionName,
          };
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.list') {
          return forbidden
              ? errorResponse('forbidden', message: 'role gate')
              : listResponse([remoteBuiltin()]);
        }
        if (command == 'instructions.save') {
          saves.add(Map<String, dynamic>.from(args));
          return forbidden
              ? errorResponse('forbidden', message: 'role gate')
              : <String, dynamic>{'ok': true, 'id': 'hub-queued'};
        }
        return <String, dynamic>{'ok': true};
      };

      // 首次上线 drain 撞 forbidden：本轮停止冷却重发，pause 生效。
      await service.list();
      expect(saves, hasLength(1));
      expect(service.readOnly, isTrue);
      expect(InstructionSetService.debugDrainRetryPaused, isTrue);
      await service.list();
      await service.currentRevision();
      expect(saves, hasLength(1));

      // 设备角色恢复：仅靠一次成功 list() 就自动上送排队写。
      forbidden = false;
      await service.list();
      await InstructionSetService.debugWaitForBackground();
      expect(saves, hasLength(2));
      expect(saves.last['content'], '排队正文');
      expect(await db.queryInstructionSetById(created.id), isNull);
      expect(InstructionSetService.debugLastDrainError, isNull);
      expect(service.readOnly, isFalse);
    });

    test('R4-3 offline legacy editor flush uploads the new body, not the old snapshot',
        () async {
      final service = InstructionSetService.instance;
      final db = LocalDatabaseService();
      // v41 前遗留行：非 cached、非 pendingSync、无 hubId。
      await db.upsertInstructionSet(
        const InstructionSet(
          id: 'legacy-editor',
          name: '遗留指令',
          content: '编辑前正文',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
        ).toRow(),
      );
      InstructionSetService.debugCommandAvailableOverride = () async => false;
      await service.currentRevision();
      // 离线打开编辑器：读到旧正文并占位保护当前编辑。
      final opened = await service.getById('legacy-editor');
      expect(opened?.content, '编辑前正文');
      service.beginInstructionEdit('legacy-editor');

      final saves = <Map<String, dynamic>>[];
      final updates = <Map<String, dynamic>>[];
      InstructionSetService.debugCommandAvailableOverride = () async => true;
      InstructionSetService.debugCommandCallOverride = (command, args) async {
        if (command == 'instructions.list') {
          return listResponse([hubBuiltin()]);
        }
        if (command == 'instructions.save') {
          saves.add(Map<String, dynamic>.from(args));
          return <String, dynamic>{'ok': true, 'id': 'hub-legacy-editor'};
        }
        if (command == 'instructions.update') {
          updates.add(Map<String, dynamic>.from(args));
          return <String, dynamic>{'ok': true};
        }
        if (command == 'instructions.get') {
          if (args['id'] == 'hub-legacy-editor') {
            return <String, dynamic>{
              'ok': true,
              ...hubSummary(
                id: 'hub-legacy-editor',
                name: '遗留指令',
                preview: '用户新正文',
              ),
              'content': '用户新正文',
            };
          }
          return errorResponse('not_found', message: '没有这条指令');
        }
        return <String, dynamic>{'ok': true};
      };

      // 主机上线与停笔自动保存交错：update() 在任何 _bus() 之前先把用户
      // 新正文落盘，编辑器占位保证 drain 不会先删掉旧快照。
      final saved = await service.update(
        id: 'legacy-editor',
        content: '用户新正文',
      );
      expect(saved.content, '用户新正文');
      expect(saved.pendingSync, isTrue);
      expect(
        (await db.queryInstructionSetById('legacy-editor'))?.content,
        '用户新正文',
      );
      // flush 完成后释放占位并自动上送（没有手工调用 drainPending）。
      await service.endInstructionEdit('legacy-editor');
      await InstructionSetService.debugWaitForBackground();
      expect(saves, hasLength(1));
      expect(saves.single['content'], '用户新正文');
      expect(saves.single['create_only'], isTrue);
      expect(saves.single['content'], isNot('编辑前正文'));
      expect(await db.queryInstructionSetById('legacy-editor'), isNull);

      // 编辑器仍持有本地 uuid：继续自动保存也不会抛 instruction not found。
      await expectLater(
        service.update(id: 'legacy-editor', content: '第二次新正文'),
        completes,
      );
      expect(updates, hasLength(1));
      expect(updates.single['content'], '第二次新正文');
      expect(updates.single['id'], 'hub-legacy-editor');
      await InstructionSetService.debugWaitForBackground();
    });
  });
}

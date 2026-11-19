import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/clis/shepaw/chat/chat_agent_scope.dart';
import 'package:shepaw/clis/shepaw/instructions/instructions_namespace.dart';
import 'package:shepaw/clis/shepaw/instructions/save_command.dart';
import 'package:shepaw/clis/shepaw/instructions/update_command.dart';
import 'package:shepaw/clis/shepaw/instructions/delete_command.dart';
import 'package:shepaw/clis/shepaw/instructions/run_command.dart';
import 'package:shepaw/services/instruction_set_service.dart';
import 'package:shepaw/services/jade_slip_service.dart';
import 'package:shepaw/services/local_database_service.dart';
import 'package:shepaw/services/she_service.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/slip_scope_documents.dart';

import '../storage/memory_scope_transport.dart';
import '../storage/test_harness.dart';

void main() {
  setUpAll(() async {
    await StorageTestHarness.init();
    await LocalDatabaseService().database;
  });

  setUp(() async {
    final db = LocalDatabaseService();
    final handle = await db.database;
    await handle.delete('instruction_sets');
    InstructionSetService.instance.debugResetLegacyMigration();

    final docs = SlipScopeDocuments(
      store: PouchScopeStore(
        transport: MemoryScopeTransport(),
        pouchId: 'test-pouch',
      ),
      deviceId: 'aaaaaaaaaaaaaaaa',
    );
    JadeSlipService.instance.debugDocuments = () => docs;
  });

  tearDown(() {
    JadeSlipService.instance.debugDocuments = null;
  });

  /// 在指定执行者 Zone 中运行 [body]。
  Future<T> asAgent<T>(String agentId, Future<T> Function() body) =>
      ChatAgentScope.runScoped(agentId: agentId, body: body);

  group('instructions namespace', () {
    test('registered and exposes all commands', () async {
      final help = await InstructionsNamespace.instance.getHelpAsync();
      final commands = help['commands'] as Map<String, dynamic>;
      for (final name in ['save', 'list', 'get', 'update', 'delete', 'run']) {
        expect(commands.containsKey(name), true,
            reason: 'namespace should expose instructions $name');
      }
    });
  });

  group('instructions save', () {
    test('defaults to public (no specified agent)', () async {
      final result = await asAgent(
          'agent-a',
          () => SaveInstructionCommand()
              .execute({'name': '日报', 'content': '输出今日工作日报'}));
      expect(result['success'], true);
      expect(result['action'], 'created');
      expect(result['owner_agent_id'], '');
      expect(result['visibility'], 'public');

      final loaded = await InstructionSetService.instance.getByName('日报');
      expect(loaded!.ownerAgentId, '');
      expect(loaded.isPublic, true);
    });

    test('--agent makes it private to that agent', () async {
      final result = await asAgent(
          'agent-a',
          () => SaveInstructionCommand().execute({
                'name': '私有',
                'content': '只有 A 能用',
                'agent': 'agent-a',
              }));
      expect(result['success'], true);
      expect(result['owner_agent_id'], 'agent-a');
      expect(result['visibility'], 'private');

      final hidden = await asAgent(
          'agent-b',
          () => InstructionsNamespace.instance.commands['get']!
              .execute({'name': '私有'}));
      expect(hidden['error'], contains('not found'));

      final visible = await asAgent(
          'agent-a',
          () => InstructionsNamespace.instance.commands['get']!
              .execute({'name': '私有'}));
      expect(visible['content'], '只有 A 能用');
    });

    test('save same name updates instead of creating', () async {
      await asAgent(
          'agent-a',
          () =>
              SaveInstructionCommand().execute({'name': 'x', 'content': 'v1'}));
      final result = await asAgent(
          'agent-a',
          () =>
              SaveInstructionCommand().execute({'name': 'x', 'content': 'v2'}));
      expect(result['success'], true);
      expect(result['action'], 'updated');

      final list = await InstructionSetService.instance.list();
      final mine = list
          .where((e) => e.name != InstructionSetService.systemInstructionName)
          .toList();
      expect(mine.length, 1);
      expect(mine.first.content, 'v2');
    });

    test('save same name on a private instruction by non-owner is denied',
        () async {
      await asAgent(
          'agent-a',
          () => SaveInstructionCommand().execute({
                'name': 'x',
                'content': 'v1',
                'agent': 'agent-a',
              }));
      final result = await asAgent(
          'agent-b',
          () =>
              SaveInstructionCommand().execute({'name': 'x', 'content': 'v2'}));
      // 看不到的私有指令按「不存在」处理，不泄露存在性和归属。
      expect(result['error'], isNotNull);
      expect(result['error'] as String, contains('not found'));
      expect(
          (await InstructionSetService.instance.getByName('x'))!.content, 'v1');
    });

    test('saving again without --public keeps it private', () async {
      await asAgent(
          'agent-a',
          () => SaveInstructionCommand().execute({
                'name': 'x',
                'content': 'v1',
                'agent': 'agent-a',
              }));
      final result = await asAgent(
          'agent-a',
          () =>
              SaveInstructionCommand().execute({'name': 'x', 'content': 'v2'}));
      expect(result['success'], true);
      expect(result['visibility'], 'private');
      final loaded = await InstructionSetService.instance.getByName('x');
      expect(loaded!.ownerAgentId, 'agent-a');
    });

    test('another agent can maintain a public instruction but not privatize it',
        () async {
      await asAgent(
          'agent-a',
          () =>
              SaveInstructionCommand().execute({'name': 'p', 'content': 'v1'}));
      final edited = await asAgent(
          'agent-b',
          () =>
              SaveInstructionCommand().execute({'name': 'p', 'content': 'v2'}));
      expect(edited['success'], true);
      expect(edited['visibility'], 'public');

      final grab = await asAgent(
          'agent-b',
          () => SaveInstructionCommand().execute({
                'name': 'p',
                'content': 'v3',
                'agent': 'agent-b',
              }));
      expect(grab['error'], isNotNull);
      expect(grab['error'] as String, contains('Permission denied'));
      final loaded = await InstructionSetService.instance.getByName('p');
      expect(loaded!.isPublic, true);
      expect(loaded.content, 'v2');
    });

    test('missing flags return structured errors', () async {
      final missingName =
          await SaveInstructionCommand().execute({'content': 'c'});
      expect(missingName['error'], contains('--name'));
      final missingContent =
          await SaveInstructionCommand().execute({'name': 'n'});
      expect(missingContent['error'], contains('--content'));
    });
  });

  group('instructions update / delete permission', () {
    test('owner can update', () async {
      await asAgent(
          'agent-a',
          () => SaveInstructionCommand().execute({
                'name': 'x',
                'content': 'v1',
                'agent': 'agent-a',
              }));
      final result = await asAgent(
          'agent-a',
          () => UpdateInstructionCommand()
              .execute({'name': 'x', 'content': 'v2'}));
      expect(result['success'], true);
      expect(
          (await InstructionSetService.instance.getByName('x'))!.content, 'v2');
    });

    test('update without --public keeps it private', () async {
      await asAgent(
          'agent-a',
          () => SaveInstructionCommand().execute({
                'name': 'x',
                'content': 'v1',
                'agent': 'agent-a',
              }));
      final result = await asAgent(
          'agent-a',
          () => UpdateInstructionCommand()
              .execute({'name': 'x', 'content': 'v2'}));
      expect(result['success'], true);
      expect(result['visibility'], 'private');
      final loaded = await InstructionSetService.instance.getByName('x');
      expect(loaded!.ownerAgentId, 'agent-a');
    });

    test('She can update any instruction', () async {
      await asAgent(
          'agent-a',
          () => SaveInstructionCommand().execute({
                'name': 'x',
                'content': 'v1',
                'agent': 'agent-a',
              }));
      final result = await asAgent(
          SheService.sheId,
          () => UpdateInstructionCommand()
              .execute({'name': 'x', 'content': 'v2'}));
      expect(result['success'], true);
    });

    test('non-owner agent cannot update', () async {
      await asAgent(
          'agent-a',
          () => SaveInstructionCommand().execute({
                'name': 'x',
                'content': 'v1',
                'agent': 'agent-a',
              }));
      final result = await asAgent(
          'agent-b',
          () => UpdateInstructionCommand()
              .execute({'name': 'x', 'content': 'v2'}));
      expect(result['error'], isNotNull);
      expect(result['error'] as String, contains('not found'));
    });

    test('non-owner agent cannot delete', () async {
      await asAgent(
          'agent-a',
          () => SaveInstructionCommand().execute({
                'name': 'x',
                'content': 'v1',
                'agent': 'agent-a',
              }));
      final result = await asAgent(
          'agent-b', () => DeleteInstructionCommand().execute({'name': 'x'}));
      expect(result['error'], isNotNull);
      expect(result['error'] as String, contains('not found'));
      expect(await InstructionSetService.instance.getByName('x'), isNotNull);
    });

    test('public instruction cannot be deleted by an agent', () async {
      await asAgent(
          'agent-a',
          () =>
              SaveInstructionCommand().execute({'name': 'p', 'content': 'v1'}));
      final result = await asAgent(
          'agent-b', () => DeleteInstructionCommand().execute({'name': 'p'}));
      expect(result['error'], isNotNull);
      expect(result['error'] as String, contains('Permission denied'));
      expect(await InstructionSetService.instance.getByName('p'), isNotNull);
    });

    test('owner can delete', () async {
      await asAgent(
          'agent-a',
          () => SaveInstructionCommand().execute({
                'name': 'x',
                'content': 'v1',
                'agent': 'agent-a',
              }));
      final result = await asAgent(
          'agent-a', () => DeleteInstructionCommand().execute({'name': 'x'}));
      expect(result['success'], true);
      expect(await InstructionSetService.instance.getByName('x'), isNull);
    });
  });

  group('instructions get / list', () {
    test('get returns full content', () async {
      await asAgent(
          'agent-a',
          () => SaveInstructionCommand().execute(
              {'name': 'y', 'content': 'content-y', 'desc': 'desc-y'}));
      final result = await asAgent(
          'agent-b',
          () => InstructionsNamespace.instance.commands['get']!.execute({
                'name': 'y',
              }));
      expect(result['name'], 'y');
      expect(result['content'], 'content-y');
      expect(result['description'], 'desc-y');
    });

    test('list shows saved instructions', () async {
      await asAgent(
          'agent-a',
          () => SaveInstructionCommand()
              .execute({'name': 'y', 'content': 'content-y'}));
      final result = await asAgent('agent-b',
          () => InstructionsNamespace.instance.commands['list']!.execute({}));
      // 内置系统指令「沉淀指令」始终存在，故 count 为 2。
      expect(result['count'], 2);
      final names = (result['instructions'] as List)
          .map((e) => (e as Map)['name'])
          .toList();
      expect(names, contains('y'));
      expect(names, contains(InstructionSetService.systemInstructionName));
    });
  });

  group('instructions run', () {
    test('public instruction runs directly for the caller', () async {
      await asAgent(
          'agent-a',
          () => SaveInstructionCommand()
              .execute({'name': 'task', 'content': 'do the thing'}));
      final result = await asAgent(
          'agent-a', () => RunInstructionCommand().execute({'name': 'task'}));
      expect(result['success'], true);
      expect(result['content'], 'do the thing');
      expect(result.containsKey('jade_slip_id'), false);
      final slips = await JadeSlipService.instance.list();
      expect(slips.any((s) => s.title == 'task'), false);
    });

    test('returns content for direct execution when owner is She', () async {
      await asAgent(
          SheService.sheId,
          () => SaveInstructionCommand().execute({
                'name': 'task',
                'content': 'do the thing',
                'agent': SheService.sheId,
              }));
      final result = await asAgent(SheService.sheId,
          () => RunInstructionCommand().execute({'name': 'task'}));
      expect(result['success'], true);
      expect(result['content'], 'do the thing');
      expect(result.containsKey('jade_slip_id'), false);
    });

    test('built-in 沉淀指令 targets 指令集 and creates no jade slip', () async {
      await InstructionSetService.instance.seedSystemInstructions();
      final before = await JadeSlipService.instance.list();
      final result = await asAgent(
          SheService.sheId,
          () => RunInstructionCommand()
              .execute({'name': InstructionSetService.systemInstructionName}));
      expect(result['success'], true);

      final content = result['content'] as String;
      expect(content, contains('指令集'));
      expect(content, contains('shepaw instructions save'));
      expect(content, isNot(contains('玉简「')));
      expect(content, isNot(contains('shepaw slip')));
      expect(result.containsKey('jade_slip_id'), false);

      final after = await JadeSlipService.instance.list();
      expect(after.length, before.length);
      expect(
        after
            .any((s) => s.title == InstructionSetService.systemInstructionName),
        false,
      );
    });

    test('unknown instruction returns error', () async {
      final result = await RunInstructionCommand().execute({'name': 'nope'});
      expect(result['error'], isNotNull);
      expect(result['error'] as String, contains('not found'));
    });
  });
}

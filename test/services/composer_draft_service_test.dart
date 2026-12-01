import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shepaw/models/instruction_message.dart';
import 'package:shepaw/services/composer_draft_service.dart';

void main() {
  test('set/get/clear draft by key', () {
    final service = ComposerDraftService();
    expect(service.getDraft('ch-1'), '');

    service.setDraft('ch-1', 'hello');
    expect(service.getDraft('ch-1'), 'hello');
    expect(service.getDraft('ch-2'), '');
    expect(service.draftUpdatedAt('ch-1'), isNotNull);

    service.setDraft('ch-1', '   ');
    expect(service.getDraft('ch-1'), '');
    expect(service.draftUpdatedAt('ch-1'), isNull);

    service.setDraft('ch-1', 'again');
    service.clearDraft('ch-1');
    expect(service.getDraft('ch-1'), '');
  });

  test('dual-writes agent and group list aliases', () {
    final service = ComposerDraftService();
    service.setDraft(
      'ch-1',
      'hello',
      agentId: 'a1',
      groupFamilyId: 'g1',
    );
    expect(service.getDraft('ch-1'), 'hello');
    expect(service.getDraft(ComposerDraftService.agentListKey('a1')), 'hello');
    expect(service.getDraft(ComposerDraftService.groupListKey('g1')), 'hello');

    service.clearDraft('ch-1', agentId: 'a1', groupFamilyId: 'g1');
    expect(service.getDraft('ch-1'), '');
    expect(service.getDraft(ComposerDraftService.agentListKey('a1')), '');
    expect(service.getDraft(ComposerDraftService.groupListKey('g1')), '');
  });

  test('migrate copies draft and keeps list aliases', () {
    final service = ComposerDraftService();
    service.setDraft('agent:a1', 'draft');
    service.migrate(fromKey: 'agent:a1', toKey: 'ch-1');
    expect(service.getDraft('agent:a1'), 'draft');
    expect(service.getDraft('ch-1'), 'draft');
  });

  test('migrate drops non-alias source keys', () {
    final service = ComposerDraftService();
    service.setDraft('temp-key', 'draft');
    service.migrate(fromKey: 'temp-key', toKey: 'ch-1');
    expect(service.getDraft('temp-key'), '');
    expect(service.getDraft('ch-1'), 'draft');
  });

  test('migrate does not copy an alias that already belongs to another channel',
      () {
    final service = ComposerDraftService();
    service.setDraft('ch-1', 'unsent', agentId: 'a1');
    service.migrate(fromKey: 'agent:a1', toKey: 'ch-2');
    expect(service.getDraft('ch-1'), 'unsent');
    expect(service.getDraft('ch-2'), '');
    expect(service.getDraft(ComposerDraftService.agentListKey('a1')), 'unsent');
  });

  test('migrate keeps existing target draft', () {
    final service = ComposerDraftService();
    service.setDraft('agent:a1', 'from-agent');
    service.setDraft('ch-1', 'from-channel');
    service.migrate(fromKey: 'agent:a1', toKey: 'ch-1');
    expect(service.getDraft('agent:a1'), 'from-agent');
    expect(service.getDraft('ch-1'), 'from-channel');
  });

  test('keyFor prefers channelId over agentId', () {
    expect(
      ComposerDraftService.keyFor(channelId: 'ch-1', agentId: 'a1'),
      'ch-1',
    );
    expect(
      ComposerDraftService.keyFor(channelId: null, agentId: 'a1'),
      'agent:a1',
    );
    expect(ComposerDraftService.keyFor(), isNull);
  });

  test('publish and notify flag notify listeners', () {
    final service = ComposerDraftService();
    var count = 0;
    service.addListener(() => count++);

    service.setDraft('ch-1', 'quiet');
    expect(count, 0);

    service.setDraft('ch-1', 'loud', notify: true);
    expect(count, 1);

    service.publish();
    expect(count, 2);

    service.clearDraft('ch-1');
    expect(count, 3);
  });

  test('setDraft keeps text in memory and flush writes it', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final service = ComposerDraftService();
    service.setDraft('ch-1', 'hello');
    expect(service.getDraft('ch-1'), 'hello');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('composer_drafts_v1'), isNull);

    await service.flush();
    expect(prefs.getString('composer_drafts_v1'), contains('hello'));
  });

  test('setDraft does not bump updatedAt when text is unchanged', () {
    final service = ComposerDraftService();
    service.setDraft('ch-1', 'hello');
    final first = service.draftUpdatedAt('ch-1');
    service.setDraft('ch-1', 'hello');
    expect(service.draftUpdatedAt('ch-1'), first);
  });

  test('instruction pill survives text edits and is removed only by ×', () {
    final service = ComposerDraftService();
    expect(service.attachedInstruction('ch-1'), isNull);

    final pill = AttachedInstruction(
      id: 'i-1',
      name: '沉淀指令',
      contentSnapshot: '总结 {{目标}}',
      builtinId: 'distill_instruction',
      sendOnSelect: true,
      variables: InstructionVariable.initialValues('总结 {{目标}}'),
    );
    service.attachInstruction('ch-1', pill);
    expect(service.attachedInstruction('ch-1')?.name, '沉淀指令');

    // 手动改字 / 清空文字都不清胶囊；只有 removeAttachedInstruction 才移除。
    service.setDraft('ch-1', '补充说明：重点看并发');
    expect(service.attachedInstruction('ch-1')?.name, '沉淀指令');
    expect(service.draftText('ch-1'), '补充说明：重点看并发');
    service.setDraft('ch-1', '   ');
    expect(service.attachedInstruction('ch-1')?.name, '沉淀指令');
    expect(service.draftText('ch-1'), '');

    service.removeAttachedInstruction('ch-1');
    expect(service.attachedInstruction('ch-1'), isNull);
  });

  test('clearDraft clears both text and attached instruction', () {
    final service = ComposerDraftService();
    service.setDraft('ch-1', 'text');
    service.attachInstruction(
      'ch-1',
      const AttachedInstruction(id: 'i-1', name: '周报', contentSnapshot: '正文'),
    );
    expect(service.hasDraft('ch-1'), isTrue);
    service.clearDraft('ch-1');
    expect(service.getDraft('ch-1'), '');
    expect(service.attachedInstruction('ch-1'), isNull);
    expect(service.hasDraft('ch-1'), isFalse);
  });

  test('instruction variables can be updated without losing draft text', () {
    final service = ComposerDraftService();
    final pill = AttachedInstruction(
      id: 'i-2',
      name: '带参数',
      contentSnapshot: '审阅 {{分支名}} 并翻译成 {{目标语言:中文}}',
      variables: InstructionVariable.initialValues(
        '审阅 {{分支名}} 并翻译成 {{目标语言:中文}}',
      ),
    );
    service.attachInstruction('ch-1', pill);
    service.setDraft('ch-1', '补充说明');
    service.updateInstructionVariables('ch-1', {
      '分支名': 'main',
      '目标语言': '中文',
    });
    expect(service.draftText('ch-1'), '补充说明');
    expect(service.attachedInstruction('ch-1')?.renderContent(),
        '审阅 main 并翻译成 中文');
  });

  test('legacy instruction marker migrates to a pill and old key is cleared',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({
      'composer_drafts_v1': '''
{"drafts":{"agent:a1":"旧草稿"},"instructions":{"agent:a1":"沉淀指令"},"updatedAt":{"agent:a1":"2026-07-12T12:00:00.000Z"}}
''',
    });

    final service = ComposerDraftService();
    await service.restoreFromDisk();
    expect(service.draftText('agent:a1'), '旧草稿');
    final pill = service.attachedInstruction('agent:a1');
    expect(pill?.name, '沉淀指令');
    expect(pill?.legacy, isTrue);

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('composer_drafts_v1')!;
    expect(raw, isNot(contains('"instructions"')));
    expect(raw, contains('"attached_instructions"'));
  });

  test('structured pill persists across restoreFromDisk', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final service = ComposerDraftService();
    service.setDraft('ch-1', '补充说明');
    service.attachInstruction(
      'ch-1',
      const AttachedInstruction(
        id: 'i-3',
        name: 'PR 评审',
        contentSnapshot: '审 PR',
      ),
    );
    await service.flush();

    final restored = ComposerDraftService();
    await restored.restoreFromDisk();
    expect(restored.draftText('ch-1'), '补充说明');
    expect(restored.attachedInstruction('ch-1')?.name, 'PR 评审');
    expect(restored.attachedInstruction('ch-1')?.contentSnapshot, '审 PR');
  });

  test('restoreFromDisk loads persisted drafts', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({
      'composer_drafts_v1': '''
{"drafts":{"agent:a1":"saved draft"},"updatedAt":{"agent:a1":"2026-07-12T12:00:00.000Z"}}
''',
    });

    final service = ComposerDraftService();
    await service.restoreFromDisk();
    expect(service.getDraft('agent:a1'), 'saved draft');
    expect(service.draftUpdatedAt('agent:a1'), isNotNull);
  });
}

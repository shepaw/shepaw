import 'dart:convert';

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

  /// 旧版本会把胶囊同时写到频道 key 与列表别名，模拟已落盘的历史数据。
  Future<ComposerDraftService> restoredLegacyAliasPill() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const pill = AttachedInstruction(
      id: 'i-jade',
      name: '玉简整理',
      contentSnapshot: '整理玉简',
    );
    SharedPreferences.setMockInitialValues({
      'composer_drafts_v1': jsonEncode({
        'attached_instructions': {
          'ch-1': pill.toJson(),
          ComposerDraftService.agentListKey('a1'): pill.toJson(),
          ComposerDraftService.groupListKey('g1'): pill.toJson(),
        },
      }),
    });
    final service = ComposerDraftService();
    await service.restoreFromDisk();
    return service;
  }

  test('attached instruction is channel-scoped: alias only keeps a timestamp',
      () {
    final service = ComposerDraftService();
    const pill = AttachedInstruction(
      id: 'i-jade',
      name: '玉简整理',
      contentSnapshot: '整理玉简',
    );
    // 从会话 ch-1 挂胶囊：只有 channel key 有胶囊，列表别名只记时间戳。
    service.attachInstruction('ch-1', pill, agentId: 'a1', groupFamilyId: 'g1');
    final alias = ComposerDraftService.agentListKey('a1');
    expect(service.attachedInstruction('ch-1'), isNotNull);
    expect(service.attachedInstruction(alias), isNull);
    expect(service.attachedInstruction(ComposerDraftService.groupListKey('g1')),
        isNull);
    expect(service.draftUpdatedAt(alias), isNotNull);

    // 切到 ch-2：别名上已经没有胶囊可串。
    service.migrate(fromKey: alias, toKey: 'ch-2');
    expect(service.attachedInstruction('ch-1'), isNotNull);
    expect(service.attachedInstruction('ch-2'), isNull);

    // 同一 agent 下再切一条会话，仍然干净。
    service.migrate(fromKey: alias, toKey: 'ch-3');
    expect(service.attachedInstruction('ch-3'), isNull);

    // 胶囊变量改动也只落在当前会话。
    service.updateInstructionVariables('ch-1', {'目标': '本周'}, agentId: 'a1');
    service.migrate(fromKey: alias, toKey: 'ch-4');
    expect(service.attachedInstruction('ch-4'), isNull);
    expect(service.attachedInstruction(alias), isNull);
  });

  test('restored legacy list-alias pills are dropped, not carried to ch-2',
      () async {
    final service = await restoredLegacyAliasPill();
    final alias = ComposerDraftService.agentListKey('a1');
    expect(service.attachedInstruction('ch-1'), isNotNull);
    // 旧盘里别名上的胶囊全是别的会话的镜像，恢复时直接丢掉。
    expect(service.attachedInstruction(alias), isNull);
    expect(service.attachedInstruction(ComposerDraftService.groupListKey('g1')),
        isNull);
    service.migrate(fromKey: alias, toKey: 'ch-2');
    expect(service.attachedInstruction('ch-2'), isNull);
  });

  test('a pill picked before channel resolution survives an identical pill '
      'in another session', () {
    final service = ComposerDraftService();
    const pill = AttachedInstruction(
      id: 'i-jade',
      name: '玉简整理',
      contentSnapshot: '整理玉简',
    );
    final alias = ComposerDraftService.agentListKey('a1');
    // 另一条会话已经挂了同一条公共指令。
    service.attachInstruction('ch-1', pill, agentId: 'a1');
    // 新会话 channelId 还没解析：胶囊挂在 agent 别名主 key 上。
    service.attachInstruction(alias, pill, agentId: 'a1');
    service.migrate(fromKey: alias, toKey: 'ch-2');
    // 绝不能靠「内容一样」判定成镜像而把用户刚挂的胶囊丢掉。
    expect(service.attachedInstruction('ch-1'), isNotNull);
    expect(service.attachedInstruction('ch-2'), isNotNull);
    expect(service.attachedInstruction(alias), isNull);
  });

  test('channel operations do not touch another session\'s unassigned pill', () {
    final service = ComposerDraftService();
    final alias = ComposerDraftService.agentListKey('a1');
    const pending = AttachedInstruction(
      id: 'i-pending',
      name: '未落频道',
      contentSnapshot: '待办',
    );
    const other = AttachedInstruction(
      id: 'i-other',
      name: '另一条会话',
      contentSnapshot: '周报',
    );
    service.attachInstruction(alias, pending, agentId: 'a1');
    // 同一 agent 的 ch-1 里挂 / 改 / 删 / 清空，都不能动上面那枚胶囊。
    service.attachInstruction('ch-1', other, agentId: 'a1');
    expect(service.attachedInstruction(alias)?.name, '未落频道');
    service.updateInstructionVariables('ch-1', {'目标': '本周'}, agentId: 'a1');
    expect(service.attachedInstruction(alias)?.variables, isEmpty);
    service.removeAttachedInstruction('ch-1', agentId: 'a1');
    expect(service.attachedInstruction(alias)?.name, '未落频道');
    service.clearDraft('ch-1', agentId: 'a1');
    expect(service.attachedInstruction(alias)?.name, '未落频道');

    // 原会话频道解析后，胶囊仍然能落到自己的频道。
    service.migrate(fromKey: alias, toKey: 'ch-2');
    expect(service.attachedInstruction('ch-2')?.name, '未落频道');
    expect(service.attachedInstruction(alias), isNull);
  });

  test('restore-style migrate never steals another session\'s pill', () {
    final service = ComposerDraftService();
    final alias = ComposerDraftService.agentListKey('a1');
    const pending = AttachedInstruction(
      id: 'i-pending',
      name: '未落频道',
      contentSnapshot: '待办',
    );
    service.attachInstruction(alias, pending, agentId: 'a1');
    service.setDraft(alias, '补充说明');
    // 会话列表恢复草稿：只搬文本，胶囊留在原会话。
    service.migrate(fromKey: alias, toKey: 'ch-1', carryPill: false);
    expect(service.getDraft('ch-1'), '补充说明');
    expect(service.attachedInstruction('ch-1'), isNull);
    expect(service.attachedInstruction(alias)?.name, '未落频道');
    // 原会话频道解析后照样能带走自己的胶囊。
    service.migrate(fromKey: alias, toKey: 'ch-2');
    expect(service.attachedInstruction('ch-2')?.name, '未落频道');
  });

  test('unassigned pill survives restoreFromDisk and then migrates', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final alias = ComposerDraftService.agentListKey('a1');
    final service = ComposerDraftService();
    service.attachInstruction(
      alias,
      const AttachedInstruction(
        id: 'i-jade',
        name: '玉简整理',
        contentSnapshot: '整理玉简',
      ),
      agentId: 'a1',
    );
    await service.flush();

    final restored = ComposerDraftService();
    await restored.restoreFromDisk();
    expect(restored.attachedInstruction(alias)?.name, '玉简整理');
    restored.migrate(fromKey: alias, toKey: 'ch-1');
    expect(restored.attachedInstruction('ch-1')?.name, '玉简整理');
    expect(restored.attachedInstruction(alias), isNull);
  });

  test('attached instruction on an unresolved agent key still migrates', () {
    final service = ComposerDraftService();
    final alias = ComposerDraftService.agentListKey('a1');
    const pill = AttachedInstruction(
      id: 'i-jade',
      name: '玉简整理',
      contentSnapshot: '整理玉简',
    );
    // channelId 还没解析出来时，agent: 别名本身就是主草稿 key。
    service.attachInstruction(alias, pill, agentId: 'a1');
    service.migrate(fromKey: alias, toKey: 'ch-1');
    expect(service.attachedInstruction('ch-1'), isNotNull);
    expect(service.attachedInstruction(alias), isNull);

    // 落地之后别名不再有胶囊：再切一条会话不能复制过去。
    service.migrate(fromKey: alias, toKey: 'ch-2');
    expect(service.attachedInstruction('ch-2'), isNull);
  });

  test('migrating an alias still carries fresh draft text without a pill',
      () async {
    final service = await restoredLegacyAliasPill();
    final alias = ComposerDraftService.agentListKey('a1');
    // 用户在「还没有频道 id」的新会话里敲了字：文本落在 agent 别名主 key。
    service.setDraft(alias, '新会话补充说明');
    service.migrate(fromKey: alias, toKey: 'ch-2');
    expect(service.getDraft('ch-2'), '新会话补充说明');
    // 旧盘里的别名胶囊已被丢弃，不能把新会话的文本一起挡掉。
    expect(service.attachedInstruction('ch-2'), isNull);
  });

  test('clearing a pill on its channel leaves no alias copy behind', () {
    final service = ComposerDraftService();
    final alias = ComposerDraftService.agentListKey('a1');
    service.attachInstruction(
      'ch-1',
      const AttachedInstruction(id: 'i-1', name: '周报', contentSnapshot: '正文'),
      agentId: 'a1',
    );
    // 全局搜索进来的会话 agentId 可能为空：clearDraft 只拿到频道 key。
    service.clearDraft('ch-1');
    expect(service.attachedInstruction(alias), isNull);
    service.migrate(fromKey: alias, toKey: 'ch-2');
    expect(service.attachedInstruction('ch-2'), isNull);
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
{"drafts":{"ch-1":"旧草稿"},"instructions":{"ch-1":"沉淀指令","agent:a1":"旧镜像"},"updatedAt":{"ch-1":"2026-07-12T12:00:00.000Z"}}
''',
    });

    final service = ComposerDraftService();
    await service.restoreFromDisk();
    expect(service.draftText('ch-1'), '旧草稿');
    final pill = service.attachedInstruction('ch-1');
    expect(pill?.name, '沉淀指令');
    expect(pill?.legacy, isTrue);
    // 旧版镜像到列表别名的标题不能复活成胶囊，否则升级后会串到别的会话。
    expect(service.attachedInstruction('agent:a1'), isNull);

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

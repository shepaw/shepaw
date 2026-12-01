import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/instruction_message.dart';

void main() {
  group('InstructionVariable', () {
    test('parses required and defaulted placeholders in order', () {
      final variables = InstructionVariable.parse(
        '审阅 {{分支名}} 并输出 {{目标语言:中文}}，再看 {{分支名}}',
      );
      expect(variables.map((v) => v.name), ['分支名', '目标语言']);
      expect(variables.first.hasDefault, isFalse);
      expect(variables.last.defaultValue, '中文');
      expect(InstructionVariable.initialValues(
        '审阅 {{分支名}} 并输出 {{目标语言:中文}}',
      ), {'分支名': '', '目标语言': '中文'});
    });

    test('missing only reports unfilled required variables', () {
      const template = '审阅 {{分支名}}，输出 {{目标语言:中文}}';
      expect(InstructionVariable.missing(template, const {}), ['分支名']);
      expect(
        InstructionVariable.missing(template, const {'分支名': 'main'}),
        isEmpty,
      );
      expect(
        InstructionVariable.expand(template, const {'分支名': 'main'}),
        '审阅 main，输出 中文',
      );
    });
  });

  group('structured instruction metadata', () {
    test('legacy String only exposes the title', () {
      final parsed = AttachedInstruction.parseMetadata('沉淀指令');
      expect(parsed, isNotNull);
      expect(parsed!.name, '沉淀指令');
      expect(parsed.legacy, isTrue);
      expect(parsed.contentSnapshot, '');
      expect(AttachedInstruction.titleOf('沉淀指令'), '沉淀指令');
      expect(AttachedInstruction.titleOf(42), isNull);
      expect(
        AttachedInstruction.normalizeInstructionMetadata('沉淀指令'),
        '沉淀指令',
      );
    });

    test('structured metadata survives normalization and expands variables', () {
      const pill = AttachedInstruction(
        id: 'inst-1',
        name: 'PR 评审',
        contentSnapshot: '审阅 {{分支名}}',
        revision: 3,
        variables: {'分支名': 'main'},
      );
      final metadata = pill.toMessageMetadata(userNote: '重点看并发');
      expect(metadata['id'], 'inst-1');
      expect(metadata['revision'], 3);
      expect(metadata['content_snapshot'], '审阅 main');
      expect(metadata['user_note'], '重点看并发');
      expect(metadata['variables'], {'分支名': 'main'});

      final parsed = AttachedInstruction.parseMetadata(metadata);
      expect(parsed?.name, 'PR 评审');
      expect(parsed?.userNote, '重点看并发');
      expect(parsed?.contentSnapshot, '审阅 main');
      expect(
        AttachedInstruction.normalizeInstructionMetadata(metadata),
        isA<Map<String, dynamic>>(),
      );
    });

    test('instructionMessageMetadata preserves other metadata keys', () {
      final result = instructionMessageMetadata(
        '沉淀指令',
        <String, dynamic>{'reply_quote': '原文'},
      );
      expect(result?['reply_quote'], '原文');
      expect(result?['instruction'], '沉淀指令');
      expect(instructionMessageMetadata(null, null), isNull);
    });

    test('deliveredContent is the real content_snapshot and stays structured',
        () {
      const pill = AttachedInstruction(
        id: 'inst-1',
        name: 'PR 评审',
        contentSnapshot: '审阅 {{分支名}}',
        variables: {'分支名': 'main'},
      );
      const delivered = '审阅 main\n\n补充说明：\n重点看并发';
      final metadata = pill.toMessageMetadata(
        userNote: '重点看并发',
        deliveredContent: delivered,
      );
      expect(metadata['content_snapshot'], delivered);
      expect(metadata['user_note'], '重点看并发');

      final parsed = AttachedInstruction.parseMetadata(metadata);
      expect(parsed?.contentSnapshot, delivered);
      final normalized = AttachedInstruction.normalizeInstructionMetadata(
        metadata,
      );
      expect(normalized, isA<Map<String, dynamic>>());
      expect(
        (normalized! as Map<String, dynamic>)['content_snapshot'],
        delivered,
      );
    });

    test('structured legacy capsule with empty id stays structured', () {
      const legacy = AttachedInstruction(
        id: '',
        name: '旧指令',
        contentSnapshot: '',
        legacy: true,
      );
      final metadata = legacy.toMessageMetadata(
        userNote: '用户补充说明',
        deliveredContent: '',
      );
      expect(metadata['id'], isEmpty);
      expect(metadata['content_snapshot'], isEmpty);
      expect(metadata['legacy'], isTrue);
      expect(metadata['user_note'], '用户补充说明');

      final normalized =
          AttachedInstruction.normalizeInstructionMetadata(metadata);
      expect(normalized, isA<Map<String, dynamic>>());
      expect(
        (normalized! as Map<String, dynamic>)['user_note'],
        '用户补充说明',
      );
      // 真正的旧 String 格式仍保持 String，避免历史消息被改写。
      expect(
        AttachedInstruction.normalizeInstructionMetadata('旧指令'),
        '旧指令',
      );
    });
  });
}

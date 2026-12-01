import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/acp_protocol.dart';
import 'package:shepaw/models/instruction_set.dart';
import 'package:shepaw/widgets/chat/slash_command_picker.dart';

void main() {
  group('SlashCommandPicker.filter', () {
    const commands = [
      SlashCommandInfo(name: 'plan', description: 'Plan work'),
      SlashCommandInfo(name: 'compact', description: 'Compact the conversation'),
      SlashCommandInfo(name: 'context', description: 'Show tokens'),
      SlashCommandInfo(name: 'review', description: 'Review a PR'),
    ];

    test('returns everything (capped at 20) when query is empty', () {
      final out = SlashCommandPicker.filter(commands, '');
      expect(out.length, 4);
      expect(out.map((c) => c.name).toList(), ['plan', 'compact', 'context', 'review']);
    });

    test('prefix matches rank above contains matches', () {
      final out = SlashCommandPicker.filter(commands, 'co');
      // 'compact' and 'context' both start with 'co', 'compact' also contains via description
      expect(out.first.name, 'compact');
      expect(out.take(2).map((c) => c.name).toSet(), {'compact', 'context'});
    });

    test('matches description via contains', () {
      final out = SlashCommandPicker.filter(commands, 'token');
      expect(out.length, 1);
      expect(out.first.name, 'context');
    });

    test('case-insensitive matching on name', () {
      final out = SlashCommandPicker.filter(commands, 'PL');
      expect(out.first.name, 'plan');
    });

    test('empty result for no match', () {
      final out = SlashCommandPicker.filter(commands, 'zzz');
      expect(out, isEmpty);
    });

    test('caps at 20 entries', () {
      final many = List.generate(50, (i) => SlashCommandInfo(name: 'cmd$i'));
      final out = SlashCommandPicker.filter(many, '');
      expect(out.length, 20);
    });
  });

  group('SlashPaletteEntry instructions', () {
    InstructionSet instruction(String name, String description) =>
        InstructionSet(
          id: name,
          name: name,
          content: '',
          ownerAgentId: '',
          createdAt: 1,
          updatedAt: 2,
          description: description,
        );

    test('empty query keeps the instruction group when commands fill the limit',
        () {
      final entries = SlashPaletteEntry.build(
        commands: List.generate(
          30,
          (index) => SlashCommandInfo(name: 'cmd$index'),
        ),
        instructions: [
          instruction('日报生成', '写每日总结'),
          instruction('PR 评审', '按团队规范审代码'),
        ],
        instructionGroupLabel: '指令',
      );
      final out = SlashPaletteEntry.filter(entries, '');
      expect(out, hasLength(20));
      expect(out.where((entry) => entry.isHeader), hasLength(1));
      expect(out.where((entry) => entry.instruction != null), isNotEmpty);
      expect(out.last.isHeader, isFalse);
    });

    test('fuzzy matches instruction name + description with a group header', () {
      final entries = SlashPaletteEntry.build(
        commands: const [
          SlashCommandInfo(name: 'plan', description: 'Plan work'),
        ],
        instructions: [
          instruction('日报生成', '写每日总结'),
          instruction('PR 评审', '按团队规范审代码'),
        ],
        instructionGroupLabel: '指令',
      );
      final byName = SlashPaletteEntry.filter(entries, '日报');
      expect(byName.where((e) => e.isHeader), hasLength(1));
      expect(
        byName.where((e) => e.instruction?.name == '日报生成'),
        hasLength(1),
      );
      final byDescription = SlashPaletteEntry.filter(entries, '团队规范');
      expect(
        byDescription.where((e) => e.instruction?.name == 'PR 评审'),
        hasLength(1),
      );
      expect(SlashPaletteEntry.firstSelectable(byName), 1);
      expect(SlashPaletteEntry.nextSelectable(byName, 1, -1), 1);
    });
  });

  testWidgets('long argument hints ellipsize instead of overflowing',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 280,
            child: SlashCommandPicker(
              commands: const [
                SlashCommandInfo(
                  name: 'session-new',
                  description:
                      'Ask the agent to compress this chat and open a new session',
                  argumentHint:
                      '--reason context_too_long --summary "key points"',
                  scope: CommandScope.builtin,
                ),
              ],
              query: '',
              selectedIndex: 0,
              onSelect: (_) {},
              onHover: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.textContaining('/session-new'), findsOneWidget);
  });
}

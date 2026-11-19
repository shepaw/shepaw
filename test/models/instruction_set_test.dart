import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/instruction_set.dart';

void main() {
  group('InstructionSet visibility', () {
    test('no owner is public and visible to every agent', () {
      const item = InstructionSet(
        id: '1',
        name: '公共',
        content: 'c',
        ownerAgentId: '',
        createdAt: 1,
        updatedAt: 2,
      );
      expect(item.visibilityVersion, InstructionSet.currentVisibilityVersion);
      expect(item.isPublic, true);
      expect(item.visibleTo('agent-a'), true);
      expect(item.visibleTo('agent-b'), true);
      expect(item.visibleTo(''), true);
    });

    test('a named owner makes it private to that agent only', () {
      const item = InstructionSet(
        id: '2',
        name: '私有',
        content: 'c',
        ownerAgentId: 'agent-a',
        createdAt: 1,
        updatedAt: 2,
      );
      expect(item.isPublic, false);
      expect(item.visibleTo('agent-a'), true);
      expect(item.visibleTo('agent-b'), false);
      // 空 viewer 是管理视角，不按 Agent 过滤。
      expect(item.visibleTo(''), true);
    });

    test('legacy rows treat the owner as creator, not visibility', () {
      final item = InstructionSet.fromRow({
        'id': '3',
        'name': '旧指令',
        'content': 'c',
        'owner_agent_id': 'agent-a',
        'owner_agent_name': '甲',
        'visibility_version': 0,
        'created_at': 1,
        'updated_at': 2,
      });
      expect(item.hasExplicitVisibility, false);
      expect(item.isPublic, true);
      expect(item.ownerAgentId, '');
      expect(item.ownerAgentName, '');
      expect(item.visibleTo('agent-b'), true);
    });

    test('explicit private rows survive a row round-trip', () {
      const item = InstructionSet(
        id: '4',
        name: '私有',
        content: 'c',
        ownerAgentId: 'agent-a',
        ownerAgentName: '甲',
        createdAt: 1,
        updatedAt: 2,
      );
      final row = item.toRow();
      expect(row['visibility_version'], InstructionSet.currentVisibilityVersion);
      final back = InstructionSet.fromRow(row);
      expect(back.isPublic, false);
      expect(back.ownerAgentId, 'agent-a');
      expect(back.ownerAgentName, '甲');
    });
  });
}

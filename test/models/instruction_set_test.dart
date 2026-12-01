import 'dart:convert';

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

  group('InstructionSet Hub / SQLite fields', () {
    test('fromHubJson reads list brief and get revisions', () {
      final brief = InstructionSet.fromHubJson({
        'id': 'hub-1',
        'name': 'PR 评审',
        'description': '按规范审代码',
        'body_preview': '前 120 字摘要',
        'visibility': 'public',
        'visibility_version': 3,
        'owner_agent_id': '',
        'owner_agent_name': '',
        'default_agent_id': 'agent-a',
        'default_agent_name': '甲',
        'builtin_id': '',
        'pinned': true,
        'send_on_select': false,
        'current': 7,
        'created_at': 10,
        'updated_at': 20,
        'updated_by': 'cli',
        'last_used_at': 21,
        'use_count': 9,
      });
      expect(brief.content, isEmpty, reason: 'list 绝不返回 content');
      expect(brief.bodyPreview, '前 120 字摘要');
      expect(brief.visibility, 'public');
      expect(brief.defaultAgentId, 'agent-a');
      expect(brief.defaultAgentName, '甲');
      expect(brief.pinned, isTrue);
      expect(brief.shouldSendOnSelect, isFalse);
      expect(brief.current, 7);
      expect(brief.updatedBy, 'cli');
      expect(brief.lastUsedAt, 21);
      expect(brief.useCount, 9);

      final full = InstructionSet.fromHubJson({
        'id': 'hub-1',
        'name': 'PR 评审',
        'content': '完整正文',
        'visibility': 'private',
        'owner_agent_id': 'agent-a',
        'builtin_id': 'distill_instruction',
        'current': 2,
        'created_at': 10,
        'updated_at': 20,
        'revisions': [
          {
            'revision': 1,
            'updated_at': 10,
            'updated_by': 'user',
            'preview': 'v1',
          },
          {
            'revision': 2,
            'updated_at': 20,
            'updated_by': 'cli',
            'preview': 'v2',
          },
        ],
      });
      expect(full.content, '完整正文');
      expect(full.isPublic, isFalse);
      expect(full.isDistill, isTrue);
      expect(full.shouldSendOnSelect, isTrue);
      expect(full.revisions.length, 2);
      expect(full.revisions.last.preview, 'v2');
    });

    test('new fields round-trip through SQLite metadata_json', () {
      const item = InstructionSet(
        id: 'row-1',
        name: '周报',
        content: '总结本周',
        ownerAgentId: '',
        createdAt: 1,
        updatedAt: 2,
        builtinId: 'distill_instruction',
        defaultAgentId: 'agent-a',
        defaultAgentName: '甲',
        pinned: true,
        sendOnSelect: true,
        current: 4,
        updatedBy: 'user',
        lastUsedAt: 3,
        useCount: 5,
        bodyPreview: '总结...',
        pendingSync: true,
        hubId: 'hub-original',
        revisions: [
          InstructionRevision(
            revision: 4,
            updatedAt: 2,
            updatedBy: 'user',
            preview: '总结...',
          ),
        ],
      );
      final row = item.toRow();
      expect(row['pending_sync'], 1);
      expect(jsonDecode(row['metadata_json'] as String), isA<Map>());
      final back = InstructionSet.fromRow(row);
      expect(back.builtinId, 'distill_instruction');
      expect(back.defaultAgentId, 'agent-a');
      expect(back.defaultAgentName, '甲');
      expect(back.pinned, isTrue);
      expect(back.sendOnSelect, isTrue);
      expect(back.current, 4);
      expect(back.updatedBy, 'user');
      expect(back.lastUsedAt, 3);
      expect(back.useCount, 5);
      expect(back.bodyPreview, '总结...');
      expect(back.pendingSync, isTrue);
      expect(back.hubId, 'hub-original');
      expect(back.revisions.single.revision, 4);
    });

    test('cached read-cache marker round-trips through metadata_json', () {
      const item = InstructionSet(
        id: 'hub-1',
        name: '周报',
        content: '总结本周',
        ownerAgentId: '',
        createdAt: 1,
        updatedAt: 2,
        cached: true,
        hubId: 'hub-1',
      );
      final row = item.toRow();
      expect(row['pending_sync'], 0);
      expect(jsonDecode(row['metadata_json'] as String)['cached'], isTrue);
      final back = InstructionSet.fromRow(row);
      expect(back.cached, isTrue);
      expect(back.pendingSync, isFalse);
      expect(back.hubId, 'hub-1');
      // 离线改缓存行必须能清掉 cached / 转成待上送行。
      final pending = back.copyWith(
        pendingSync: true,
        cached: false,
      );
      expect(pending.cached, isFalse);
      expect(pending.pendingSync, isTrue);
    });
  });
}

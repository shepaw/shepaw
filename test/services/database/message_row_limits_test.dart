import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/channel.dart';
import 'package:shepaw/services/database/message_row_limits.dart';
import 'package:shepaw/services/local_database_service.dart';

import '../../storage/test_harness.dart';

void main() {
  group('capMessageMetadata', () {
    test('小 metadata 原样保留', () {
      final meta = <String, dynamic>{
        'status': 'completed',
        'pouch_uri': 'pouch://x/y',
      };
      expect(capMessageMetadata(meta), equals(meta));
    });

    test('progress_content / 步骤字段（含 title、summary）各自封顶', () {
      final capped = capMessageMetadata(<String, dynamic>{
        'progress_content': 'a' * 200000,
        'progress_steps': [
          {
            'id': 's1',
            'body': 'b' * 20000,
            'output': 'o' * 20000,
            'title': 't' * 20000,
            'summary': 's' * 20000,
          },
        ],
      })!;
      expect((capped['progress_content'] as String).length, lessThan(40000));
      final step = (capped['progress_steps'] as List).first as Map;
      for (final key in ['body', 'output', 'title', 'summary']) {
        expect((step[key] as String).length,
            lessThanOrEqualTo(kMaxMessageStepFieldUnits + 1),
            reason: '$key 未封顶');
      }
      expect(jsonEncode(capped).length,
          lessThanOrEqualTo(kMaxMessageMetadataUnits));
    });

    test('progress_content 的头尾省略结构不会被叶子裁剪毁掉', () {
      final capped = capMessageMetadata(<String, dynamic>{
        'progress_content': 'HEAD${'a' * 200000}TAIL',
        'status': 'completed',
      })!;
      final text = capped['progress_content'] as String;
      expect(text.startsWith('HEAD'), isTrue);
      expect(text.contains('中间省略'), isTrue);
      expect(text.endsWith('TAIL'), isTrue);
    });

    test('上千个工具步骤时按总长度收口，omitted 计数精确', () {
      final steps = <Map<String, dynamic>>[
        {'id': 'omitted', 'type': 'tool', 'omitted': 600},
        for (var i = 0; i < 800; i++)
          {
            'id': 's$i',
            'title': 'Read file $i',
            'body': 'x' * 3000,
          },
      ];
      final capped = capMessageMetadata(<String, dynamic>{
        'progress_steps': steps,
        'pouch_uri': 'pouch://p1/f',
      })!;
      expect(jsonEncode(capped).length,
          lessThanOrEqualTo(kMaxMessageMetadataUnits));
      expect(capped['pouch_uri'], 'pouch://p1/f');
      final kept = capped['progress_steps'] as List;
      expect(kept.length, lessThanOrEqualTo(kMaxMessageProgressSteps));
      expect(kept.first['id'], 'omitted');
      expect(kept.last['id'], 's799');
      // 801 个元素里实际保留下来的真实步骤数决定 omitted，不能少算。
      final keptReal = kept.length - 1;
      expect(kept.first['omitted'], 600 + 800 - keptReal);
      expect(kept.first['title'], '${600 + 800 - keptReal} earlier steps');
    });

    test('嵌套超大结构不丢关键字段与卡片 payload', () {
      final capped = capMessageMetadata(<String, dynamic>{
        'status': 'completed',
        'pouch_uri': 'pouch://p1/attachments/a',
        'card_channel_id': 'ch-1',
        'wire_content': 'wire-1',
        'ui_hidden': true,
        'attachments': [
          {'pouch_uri': 'pouch://p1/attachments/a'},
        ],
        'form': {
          'title': '确认',
          'fields': ['z' * 300000],
        },
        'action_confirmation': {'approval_id': 'ap-1'},
        'deep': {
          'blob': ['z' * 300000, 'y' * 300000],
        },
        'blob': 'z' * 200000,
      })!;
      expect(jsonEncode(capped).length,
          lessThanOrEqualTo(kMaxMessageMetadataUnits));
      for (final key in [
        'status',
        'pouch_uri',
        'card_channel_id',
        'wire_content',
        'ui_hidden',
        'attachments',
        'form',
        'action_confirmation',
      ]) {
        expect(capped.containsKey(key), isTrue, reason: '$key 被丢弃');
      }
      expect(capped['status'], 'completed');
      expect(capped['pouch_uri'], 'pouch://p1/attachments/a');
      expect(capped['action_confirmation']['approval_id'], 'ap-1');
    });

    test('没有 progress 字段的超大字符串也会收口', () {
      final capped = capMessageMetadata(<String, dynamic>{
        'blob': 'z' * 200000,
        'status': 'completed',
      })!;
      expect(jsonEncode(capped).length,
          lessThanOrEqualTo(kMaxMessageMetadataUnits));
      expect(capped['status'], 'completed');
      expect(capped['blob'], isNot('z' * 200000));
    });

    test('关键键本身超大时也不被删除，且最终 JSON 有界', () {
      final capped = capMessageMetadata(<String, dynamic>{
        'wire_content': 'w' * 700000,
        'form': {
          for (var i = 0; i < 200; i++) 'f$i': 'v' * 5000,
        },
        'attachments': [
          {'pouch_uri': 'pouch://p1/attachments/a'},
        ],
        'status': 'completed',
        'card_channel_id': 'ch-1',
      })!;
      expect(jsonEncode(capped).length,
          lessThanOrEqualTo(kMaxMessageMetadataUnits));
      for (final key in [
        'wire_content',
        'form',
        'attachments',
        'status',
        'card_channel_id',
      ]) {
        expect(capped.containsKey(key), isTrue, reason: '$key 被丢弃');
      }
      expect(capped['status'], 'completed');
      expect(capped['card_channel_id'], 'ch-1');
    });
  });

  group('capMessageRowForStorage', () {
    test('正文原样保留，只裁 metadata', () {
      final content = 'c' * 100000;
      final row = capMessageRowForStorage(<String, dynamic>{
        'id': 'm1',
        'content': content,
        'metadata': jsonEncode(<String, dynamic>{
          'progress_content': 'p' * 100000,
        }),
      });
      expect(row['content'], content);
      final meta = jsonDecode(row['metadata'] as String) as Map<String, dynamic>;
      expect((meta['progress_content'] as String).length, lessThan(40000));
    });

    test('投影辅助列不会写进库', () {
      final row = capMessageRowForStorage(<String, dynamic>{
        'id': 'm1',
        'content': 'hi',
        kMessageContentOversizedColumn: 1,
      });
      expect(row.containsKey(kMessageContentOversizedColumn), isFalse);
    });

    test('坏 JSON 的 metadata 保留合法桩而不是 NULL', () {
      final row = capMessageRowForStorage(<String, dynamic>{
        'metadata': '{not json',
      });
      expect(row['metadata'], kMetadataTrimmedStub);
    });

    test('非对象 metadata 保留有界表示', () {
      final row = capMessageRowForStorage(<String, dynamic>{
        'metadata': jsonEncode([
          {'pouch_uri': 'pouch://p1/a'},
        ]),
      });
      final meta = jsonDecode(row['metadata'] as String) as Map<String, dynamic>;
      expect(meta['metadata_trimmed'], true);
      expect(meta['legacy_metadata'], isA<List>());
    });
  });

  group('SQLite 大行', () {
    setUpAll(() async {
      await StorageTestHarness.init();
      await LocalDatabaseService().database;
    });

    var seq = 0;

    Future<({LocalDatabaseService db, String channelId, String id})> seed() async {
      final db = LocalDatabaseService();
      final suffix = '${DateTime.now().microsecondsSinceEpoch}-${seq++}';
      final channelId = 'dm-oversize-$suffix';
      final id = 'msg-oversize-$suffix';
      await db.createChannel(
        Channel.withMemberIds(
          id: channelId,
          name: 'Oversize DM',
          type: 'dm',
          memberIds: ['user', 'agent-$suffix'],
          isPrivate: true,
        ),
        'user',
      );
      return (db: db, channelId: channelId, id: id);
    }

    Future<void> insertDirtyRow(
      LocalDatabaseService db,
      String channelId,
      String id, {
      String bigText = 'p',
      bool withSteps = false,
      String? content,
    }) async {
      final rawDb = await db.database;
      await rawDb.insert('messages', {
        'id': id,
        'channel_id': channelId,
        'sender_id': 'agent',
        'sender_type': 'agent',
        'sender_name': 'A',
        'content': content ?? 'answer',
        'message_type': 'text',
        'metadata': jsonEncode(<String, dynamic>{
          'progress_content': bigText * 700000,
          if (withSteps)
            'progress_steps': [
              for (var i = 0; i < 1000; i++) {'id': 's$i', 'body': 'x' * 3000},
            ],
          'pouch_uri': 'pouch://p1/attachments/a',
          'status': 'completed',
        }),
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'is_read': 1,
      });
    }

    test('绕过写入裁剪的大行：分页查询不抛错且恢复出关键字段', () async {
      final s = await seed();
      await insertDirtyRow(s.db, s.channelId, s.id, withSteps: true);

      final rows = await s.db.getChannelMessages(s.channelId, limit: 80);
      expect(rows.length, 1);
      expect(rows.first['content'], 'answer');
      final encoded = rows.first['metadata'] as String;
      expect(encoded.length, lessThanOrEqualTo(kMaxMessageMetadataUnits));
      final meta = jsonDecode(encoded) as Map<String, dynamic>;
      expect(meta['pouch_uri'], 'pouch://p1/attachments/a');
      expect(meta['status'], 'completed');
      expect(rows.first.containsKey(kMessageContentOversizedColumn), isFalse);
    });

    test('超长正文在 DB 里是全文，读侧分块补全不丢尾部', () async {
      final s = await seed();
      final full = 'HEAD${'x' * 200000}TAIL';
      await insertDirtyRow(s.db, s.channelId, s.id, content: full);
      final rawDb = await s.db.database;

      // 库里保存的是完整正文，没有被写入时截断。
      final stored = await rawDb.rawQuery(
        'SELECT length(content) AS n FROM messages WHERE id = ?',
        [s.id],
      );
      expect(stored.first['n'] as int, greaterThan(kMaxMessageTextUnits));

      final row = await s.db.getMessageById(s.id);
      expect(row!['content'], full);
      expect((await s.db.getChannelMessages(s.channelId)).first['content'],
          full);
    });

    test('会话列表 / 增量同步的读路径也不会被大行打断', () async {
      final s = await seed();
      await insertDirtyRow(s.db, s.channelId, s.id);

      expect((await s.db.getLatestChannelMessage(s.channelId))?['id'], s.id);
      expect((await s.db.getFirstChannelMessage(s.channelId))?['id'], s.id);
      expect((await s.db.listNonPeerhistMessages(s.channelId)).length, 1);
      expect((await s.db.getMessageById(s.id))?['metadata'], isNotNull);
    });

    test('投影桩下 mergeMessageMetadata 不抹掉关键字段', () async {
      final s = await seed();
      await insertDirtyRow(s.db, s.channelId, s.id);
      await s.db.mergeMessageMetadata(s.id, {'status': 'closed'});
      final row = await s.db.getMessageById(s.id);
      final meta = jsonDecode(row!['metadata'] as String) as Map<String, dynamic>;
      expect(meta['status'], 'closed');
      expect(meta['pouch_uri'], 'pouch://p1/attachments/a');
    });

    test('repairOversizedMessageRows 裁小脏行且不丢普通字段', () async {
      final s = await seed();
      await insertDirtyRow(s.db, s.channelId, s.id);
      final rawDb = await s.db.database;

      final report = await repairOversizedMessageRows(rawDb);
      expect(report.repaired, greaterThanOrEqualTo(1));
      expect(report.ok, isTrue);

      final row = await s.db.getMessageById(s.id);
      final meta = jsonDecode(row!['metadata'] as String) as Map<String, dynamic>;
      expect(meta['pouch_uri'], 'pouch://p1/attachments/a');
      expect(meta['status'], 'completed');
      expect((meta['progress_content'] as String).length, lessThan(40000));
      expect((row['metadata'] as String).length,
          lessThanOrEqualTo(kMaxMessageMetadataUnits));
    });

    test('自愈不再改写正文，重复执行是幂等的', () async {
      final s = await seed();
      await insertDirtyRow(s.db, s.channelId, s.id, content: 'c' * 200000);
      final rawDb = await s.db.database;

      final first = await repairOversizedMessageRows(rawDb);
      expect(first.repaired, greaterThanOrEqualTo(1));
      final rows = await rawDb.rawQuery(
        'SELECT length(content) AS n FROM messages WHERE id = ?',
        [s.id],
      );
      expect(rows.first['n'] as int, 200000);
      final second = await repairOversizedMessageRows(rawDb);
      expect(second.repaired, 0);
    });

    test('读不出来的脏行保持原样，留给下次开库重试', () async {
      final s = await seed();
      final rawDb = await s.db.database;
      await rawDb.insert('messages', {
        'id': s.id,
        'channel_id': s.channelId,
        'sender_id': 'agent',
        'sender_type': 'agent',
        'sender_name': 'A',
        'content': 'answer',
        'message_type': 'text',
        // 超大但非法 JSON：recover 会失败，绝不能被桩覆盖掉。
        'metadata': 'NOT_JSON${'x' * 700000}',
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'is_read': 1,
      });
      final report = await repairOversizedMessageRows(rawDb);
      expect(report.failed, greaterThanOrEqualTo(1));
      expect(report.ok, isFalse);
      final rows = await rawDb.rawQuery(
        'SELECT length(metadata) AS n FROM messages WHERE id = ?',
        [s.id],
      );
      expect(rows.first['n'] as int, greaterThan(kMaxMessageMetadataUnits));
    });

    test('createMessage 写入时裁 metadata 但保留正文全文', () async {
      final s = await seed();
      final content = 'HEAD${'x' * 200000}TAIL';
      await s.db.createMessage(
        id: s.id,
        channelId: s.channelId,
        senderId: 'agent',
        senderType: 'agent',
        senderName: 'A',
        content: content,
        metadata: <String, dynamic>{
          'progress_content': 'p' * 700000,
          'status': 'completed',
        },
      );
      final row = await s.db.getMessageById(s.id);
      final meta = jsonDecode(row!['metadata'] as String) as Map<String, dynamic>;
      expect(meta['status'], 'completed');
      expect((meta['progress_content'] as String).length, lessThan(40000));
      expect((row['metadata'] as String).length,
          lessThanOrEqualTo(kMaxMessageMetadataUnits));
      expect(row['content'], content);
    });

    test('数据库重开时 onOpen 自愈历史脏行', () async {
      final s = await seed();
      await insertDirtyRow(s.db, s.channelId, s.id);
      final rawDb = await s.db.database;
      final before = await rawDb.rawQuery(
        'SELECT length(metadata) AS n FROM messages WHERE id = ?',
        [s.id],
      );
      expect((before.first['n'] as int) > kMaxMessageMetadataUnits, isTrue);

      await s.db.close();
      final reopened = await s.db.database;
      final rows = await reopened.rawQuery(
        'SELECT metadata FROM messages WHERE id = ?',
        [s.id],
      );
      final encoded = rows.first['metadata'] as String;
      expect(encoded.length, lessThanOrEqualTo(kMaxMessageMetadataUnits));
      final meta = jsonDecode(encoded) as Map<String, dynamic>;
      expect(meta['status'], 'completed');
      expect(meta['pouch_uri'], 'pouch://p1/attachments/a');
    });

    test('自愈分块读回含 emoji 的 metadata 不错位', () async {
      final s = await seed();
      await insertDirtyRow(s.db, s.channelId, s.id, bigText: '🙂');
      final rawDb = await s.db.database;
      final report = await repairOversizedMessageRows(rawDb);
      expect(report.repaired, greaterThanOrEqualTo(1));
      final rows = await rawDb.rawQuery(
        'SELECT metadata FROM messages WHERE id = ?',
        [s.id],
      );
      final meta = jsonDecode(rows.first['metadata'] as String)
          as Map<String, dynamic>;
      expect(meta['status'], 'completed');
      expect((meta['progress_content'] as String).length, lessThan(40000));
    });
  });
}

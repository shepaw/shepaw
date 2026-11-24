import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/services/peer_agent_client_service.dart';
import 'package:shepaw/peer/services/peer_inflight_turn.dart';

void main() {
  group('selectDirtySessions', () {
    final t0 = DateTime.utc(2026, 7, 12, 12, 0);
    final sessions = [
      PeerRemoteSession(
          sessionId: 'a', updatedAt: t0.subtract(const Duration(hours: 2))),
      PeerRemoteSession(
          sessionId: 'b', updatedAt: t0.subtract(const Duration(minutes: 1))),
      PeerRemoteSession(
          sessionId: 'c', updatedAt: t0.add(const Duration(minutes: 5))),
      PeerRemoteSession(sessionId: 'd'), // no updatedAt
    ];

    test('null lastSyncAt marks every session dirty', () {
      final dirty = selectDirtySessions(sessions, lastSyncAt: null);
      expect(dirty.map((s) => s.sessionId).toList(), ['a', 'b', 'c', 'd']);
    });

    test('filters by lastSyncAt minus overlap', () {
      // since = t0 - 2min → b (t0-1min), c (t0+5), d (null) are dirty; a is not
      final dirty = selectDirtySessions(sessions, lastSyncAt: t0);
      expect(dirty.map((s) => s.sessionId).toList(), ['b', 'c', 'd']);
    });

    test('includes session exactly at since boundary', () {
      final since = t0.subtract(kPeerHistorySyncOverlap);
      final boundary = [
        PeerRemoteSession(sessionId: 'edge', updatedAt: since),
        PeerRemoteSession(
          sessionId: 'before',
          updatedAt: since.subtract(const Duration(milliseconds: 1)),
        ),
      ];
      final dirty = selectDirtySessions(boundary, lastSyncAt: t0);
      expect(dirty.map((s) => s.sessionId).toList(), ['edge']);
    });

    test('missing updatedAt is dirty once, then skipped after it is mirrored',
        () {
      final dirty = selectDirtySessions(
        [PeerRemoteSession(sessionId: 'no-ts')],
        lastSyncAt: t0,
      );
      expect(dirty.single.sessionId, 'no-ts');

      final again = selectDirtySessions(
        [PeerRemoteSession(sessionId: 'no-ts')],
        lastSyncAt: t0,
        syncedUnstampedIds: {'no-ts'},
      );
      expect(again, isEmpty);
    });

    test('prioritizeSessionId moves matching session to front', () {
      final dirty = selectDirtySessions(
        sessions,
        lastSyncAt: t0,
        prioritizeSessionId: 'c',
      );
      expect(dirty.map((s) => s.sessionId).toList(), ['c', 'b', 'd']);
    });

    test(
        'sessionsMissingLocalTranscript keeps empty shells that the watermark skipped',
        () {
      final missing = sessionsMissingLocalTranscript(
        sessions,
        alreadyDirty: {'b', 'c', 'd'},
        syncedUnstampedIds: {},
        emptyLocalSessionIds: {'a'},
      );
      expect(missing.map((s) => s.sessionId).toList(), ['a']);
    });

    test(
        'sessionsMissingLocalTranscript skips a shell already recorded as empty',
        () {
      final missing = sessionsMissingLocalTranscript(
        sessions,
        alreadyDirty: {'b', 'c', 'd'},
        syncedUnstampedIds: {'a'},
        emptyLocalSessionIds: {'a'},
      );
      expect(missing, isEmpty);
    });

    test('prioritizeSessionId is a no-op when session is not dirty', () {
      final dirty = selectDirtySessions(
        sessions,
        lastSyncAt: t0,
        prioritizeSessionId: 'a',
      );
      expect(dirty.map((s) => s.sessionId).toList(), ['b', 'c', 'd']);
    });
  });

  group('peerHistoryNeedsRewrite', () {
    Map<String, dynamic> row(String role, String content, DateTime at) => {
          'sender_type': role,
          'content': content,
          'created_at': at.toIso8601String(),
        };

    test('ignores a later stamp on unchanged text', () {
      final local = DateTime.utc(2026, 7, 1, 10);
      final later = local.add(const Duration(hours: 5));
      final history = [
        PeerHistoryMessage(role: 'user', content: 'hello', createdAt: later),
      ];
      expect(
        peerHistoryNeedsRewrite(
          history: history,
          existingAsc: [row('user', 'hello', local)],
          createdAts: [later],
        ),
        isFalse,
      );
    });

    test('applies an earlier stamp so a bad now-anchor can correct', () {
      final local = DateTime.utc(2026, 9, 29, 8);
      final earlier = DateTime.utc(2026, 7, 1, 10);
      final history = [
        PeerHistoryMessage(role: 'user', content: 'hello', createdAt: earlier),
      ];
      expect(
        peerHistoryNeedsRewrite(
          history: history,
          existingAsc: [row('user', 'hello', local)],
          createdAts: [earlier],
        ),
        isTrue,
      );
    });

    test('rewrites when the text changed', () {
      final at = DateTime.utc(2026, 7, 1, 10);
      final history = [
        PeerHistoryMessage(role: 'agent', content: 'new', createdAt: at),
      ];
      expect(
        peerHistoryNeedsRewrite(
          history: history,
          existingAsc: [row('agent', 'old', at)],
          createdAts: [at],
        ),
        isTrue,
      );
    });
  });

  group('peerHistoryLastSyncPrefsKey', () {
    test('is stable per agent id', () {
      expect(
        peerHistoryLastSyncPrefsKey('peeragent_x_y'),
        'peer_history_last_sync_peeragent_x_y',
      );
    });
  });

  group('collectLocalBoundRemoteSessionIds', () {
    test('includes psess channels and legacy live channels', () {
      final remote = {'sess-a', 'dm_user_agent_123'};
      final bound = collectLocalBoundRemoteSessionIds(
        [
          'psess_sess-a',
          'dm_user_agent_123',
          'dm_user_agent_999', // unknown locally — not bound
        ],
        remote,
      );
      expect(bound, {'sess-a', 'dm_user_agent_123'});
    });
  });

  group('resolveLocalPeerChannelId', () {
    test('prefers legacy live channel over psess shell', () {
      expect(
        resolveLocalPeerChannelId(
          'dm_user_agent_123',
          psessExists: true,
          legacyExists: true,
        ),
        'dm_user_agent_123',
      );
    });

    test('uses psess when only psess exists', () {
      expect(
        resolveLocalPeerChannelId(
          'sess-a',
          psessExists: true,
          legacyExists: false,
        ),
        'psess_sess-a',
      );
    });

    test('defaults to psess for brand-new remote session', () {
      expect(
        resolveLocalPeerChannelId(
          'sess-new',
          psessExists: false,
          legacyExists: false,
        ),
        'psess_sess-new',
      );
    });
  });

  group('peerRemoteSessionIdForLocalChannel', () {
    test('maps psess and legacy channels', () {
      final known = {'dm_user_agent_123', 'sess-b'};
      expect(
        peerRemoteSessionIdForLocalChannel(
          'psess_sess-b',
          knownRemoteSessionIds: known,
        ),
        'sess-b',
      );
      expect(
        peerRemoteSessionIdForLocalChannel(
          'dm_user_agent_123',
          knownRemoteSessionIds: known,
        ),
        'dm_user_agent_123',
      );
      expect(
        peerRemoteSessionIdForLocalChannel(
          'dm_user_agent_other',
          knownRemoteSessionIds: known,
        ),
        isNull,
      );
    });
  });

  group('localChannelBindsRemoteSession', () {
    test('matches psess and legacy ids', () {
      expect(
        localChannelBindsRemoteSession('psess_abc', 'abc'),
        isTrue,
      );
      expect(
        localChannelBindsRemoteSession('dm_user_agent_1', 'dm_user_agent_1'),
        isTrue,
      );
      expect(
        localChannelBindsRemoteSession('psess_abc', 'xyz'),
        isFalse,
      );
    });
  });

  group('peerHistoryDisplayFields', () {
    test('marks pure Scope Card as ui_hidden', () {
      final m = PeerHistoryMessage(
        role: 'user',
        content: '## 当前储物袋作用域\n- schema: v1 · mode: `acp`',
      );
      final out = peerHistoryDisplayFields(m);
      expect(out.metadata?['ui_hidden'], isTrue);
      expect(out.metadata?['history_exclude'], isTrue);
    });

    test('strips Scope Card prefix for bundled user text', () {
      final m = PeerHistoryMessage(
        role: 'user',
        content: '## 当前储物袋作用域\n- device: `x`\n\n排查 bug',
      );
      final out = peerHistoryDisplayFields(m);
      expect(out.content, '排查 bug');
      expect(out.metadata?['wire_content'], m.content);
      expect(out.metadata?['ui_hidden'], isNull);
    });

    test('keeps markdown newlines in the synced answer', () {
      final m = PeerHistoryMessage(
        role: 'agent',
        content: '上一行\n\n## 标题\n\n正文',
      );
      final out = peerHistoryDisplayFields(m);
      expect(out.content, '上一行\n\n## 标题\n\n正文');
      expect(out.metadata?['wire_content'], isNull);
    });

    test('正文里的 <app_id> 占位符不触发折叠，也不写 wire_content', () {
      // 2026-11-23：含 `<app_id>` / `<pouch_id>` 的 1261 字回复被标题口径当成
      // 「未闭合引擎标签」砍成 365 字落库，气泡再也拿不回全文。
      const reply = '已按这四条写入 D20。\n\n'
          '逻辑 scope 仍是 `app:<app_id>`，'
          'pouch URI 是 `pouch://<pouch_id>/<scope>/<path>`。\n\n'
          '## 现在真正剩余的待确定\n\n- 首批 5 个应用名单。\n\n'
          '验证：JSON 解析通过。';
      final m = PeerHistoryMessage(role: 'agent', content: reply);
      final out = peerHistoryDisplayFields(m);
      expect(out.content, reply);
      expect(out.metadata?['wire_content'], isNull);
      expect(out.metadata?['ui_hidden'], isNull);
    });

    test('honors Hub protocol metadata without content heuristics', () {
      final m = PeerHistoryMessage.fromJson({
        'role': 'user',
        'content': 'plain user text',
        'metadata': {
          'ui_hidden': true,
          'history_exclude': true,
          'kind': 'scope_card_stable',
        },
      })!;
      final out = peerHistoryDisplayFields(
        m,
        baseMetadata: peerHistoryMessageMetadata(m),
      );
      expect(out.metadata?['ui_hidden'], isTrue);
      expect(out.metadata?['history_exclude'], isTrue);
      expect(out.metadata?['kind'], 'scope_card_stable');
    });
  });

  group('metadataPreservingProgress', () {
    test('keeps stored tool progress when the new row has none', () {
      final kept = metadataPreservingProgress(
        incoming: const {'client_device_id': 'phone'},
        existingMetadataJson: jsonEncode({
          'progress_content': 'Thinking\n先看调用点',
          'collapsible_title': 'Bash',
          'auto_collapse': true,
        }),
      );
      expect(kept?['progress_content'], 'Thinking\n先看调用点');
      expect(kept?['collapsible_title'], 'Bash');
      expect(kept?['client_device_id'], 'phone');
    });

    test('a newer progress block replaces the stored one', () {
      final kept = metadataPreservingProgress(
        incoming: const {'progress_content': 'Thinking\n新的'},
        existingMetadataJson:
            jsonEncode({'progress_content': 'Thinking\n旧的'}),
      );
      expect(kept?['progress_content'], 'Thinking\n新的');
    });
  });

  group('PeerHistoryMessage.fromJson progress fields', () {
    test('parses the reconstructed progress section', () {
      final m = PeerHistoryMessage.fromJson({
        'role': 'agent',
        'content': 'Done.',
        'progress_content': 'Thinking…\n[completed] Bash\n```\nls\n```',
        'progress_title': 'Bash',
        'progress_auto_collapse': false,
      })!;
      expect(m.progressContent, contains('[completed] Bash'));
      expect(m.progressTitle, 'Bash');
      expect(m.progressAutoCollapse, isFalse);
    });

    test('treats missing/empty progress as absent (backward compatible)', () {
      final legacy = PeerHistoryMessage.fromJson({
        'role': 'agent',
        'content': 'plain',
      })!;
      expect(legacy.progressContent, isNull);
      expect(legacy.progressTitle, isNull);
      expect(legacy.progressAutoCollapse, isNull);

      final empty = PeerHistoryMessage.fromJson({
        'role': 'agent',
        'content': 'plain',
        'progress_content': '',
      })!;
      expect(empty.progressContent, isNull);
    });
  });

  group('preservedReadStateForHistorySync', () {
    test('returns 0 for brand-new remote rows', () {
      expect(
        preservedReadStateForHistorySync(
          remote: PeerHistoryMessage(role: 'agent', content: 'hi'),
        ),
        0,
      );
    });

    test('preserves read bit when role and content are unchanged', () {
      expect(
        preservedReadStateForHistorySync(
          remote: PeerHistoryMessage(role: 'agent', content: 'hi'),
          existingRow: {
            'sender_type': 'agent',
            'content': 'hi',
            'is_read': 1,
          },
        ),
        1,
      );
    });

    test('keeps read bit when stored text was only whitespace-collapsed', () {
      expect(
        preservedReadStateForHistorySync(
          remote: PeerHistoryMessage(
            role: 'agent',
            content: '上一行\n\n## 标题',
          ),
          existingRow: {
            'sender_type': 'agent',
            'content': '上一行 ## 标题',
            'is_read': 1,
            'metadata': '{"wire_content":"上一行\\n\\n## 标题"}',
          },
        ),
        1,
      );
    });

    test('resets to unread when content changed on remote', () async {
      expect(
        preservedReadStateForHistorySync(
          remote: PeerHistoryMessage(role: 'agent', content: 'updated'),
          existingRow: {
            'sender_type': 'agent',
            'content': 'old',
            'is_read': 1,
          },
        ),
        0,
      );
    });

    test('honors host-recorded is_read=true even when local row is absent or unread', () {
      final fromHost = PeerHistoryMessage.fromJson({
        'role': 'agent',
        'content': 'already read on another client',
        'is_read': true,
      })!;
      expect(fromHost.isRead, isTrue);
      expect(preservedReadStateForHistorySync(remote: fromHost), 1);
      expect(
        peerHistoryRowNeedsWrite(
          message: fromHost,
          existingRow: {
            'sender_type': 'agent',
            'content': 'already read on another client',
            'created_at': '2026-07-01T10:00:00.000Z',
            'is_read': 0,
          },
          createdAt: DateTime.utc(2026, 7, 1, 10),
        ),
        isTrue,
      );
    });

    test('host authority: remote unread overrides a local read', () {
      final fromHost = PeerHistoryMessage.fromJson({
        'role': 'agent',
        'content': 'answer',
      })!;
      expect(fromHost.isRead, isNot(true));
      expect(
        peerHistoryRowNeedsWrite(
          message: fromHost,
          existingRow: {
            'sender_type': 'agent',
            'content': 'answer',
            'created_at': '2026-07-01T10:00:00.000Z',
            'is_read': 1,
          },
          createdAt: DateTime.utc(2026, 7, 1, 10),
        ),
        isTrue,
      );
    });

    test('a still-pending mark_read is not an unread verdict', () {
      // 上行迟到时主机那边当然还没读到。这时候跟过去会让红点莫名复活。
      final fromHost = PeerHistoryMessage.fromJson({
        'role': 'agent',
        'content': 'answer',
      })!;
      expect(
        peerHistoryRowNeedsWrite(
          message: fromHost,
          existingRow: {
            'sender_type': 'agent',
            'content': 'answer',
            'created_at': '2026-07-01T10:00:00.000Z',
            'is_read': 1,
          },
          createdAt: DateTime.utc(2026, 7, 1, 10),
          keepLocalRead: true,
        ),
        isFalse,
      );
    });
  });

  group('peerHistoryMessageMetadata', () {
    test('maps progress into the live stream metadata shape', () {
      final meta = peerHistoryMessageMetadata(
        PeerHistoryMessage(
          role: 'agent',
          content: 'answer',
          progressContent: 'thinking',
          progressTitle: 'Thinking',
        ),
      )!;
      expect(meta['progress_content'], 'thinking');
      expect(meta['collapsible'], isTrue);
      expect(meta['collapsible_title'], 'Thinking');
      expect(meta['auto_collapse'], isTrue);
    });

    test('keeps a reply quote from hub history', () {
      final meta = peerHistoryMessageMetadata(
        PeerHistoryMessage(
          role: 'user',
          content: '二',
          metadata: {'reply_quote': '一'},
        ),
      )!;
      expect(meta['reply_quote'], '一');
      expect(peerHistoryReplyToId('m1'), 'peerhist_m1');
      expect(peerHistoryReplyToId('peerhist_m1'), 'peerhist_m1');
      expect(peerHistoryReplyToId('  '), isNull);
    });

    test('falls back to Details title and null when no progress', () {
      final titled = peerHistoryMessageMetadata(
        PeerHistoryMessage(role: 'agent', content: 'a', progressContent: 'p'),
      )!;
      expect(titled['collapsible_title'], 'Details');
      expect(
        peerHistoryMessageMetadata(
          PeerHistoryMessage(role: 'agent', content: 'a'),
        ),
        isNull,
      );
    });
  });

  group('assignPeerHistoryTimestamps', () {
    final end = DateTime.utc(2026, 7, 12, 12, 0);

    test('uses remote createdAt when present', () {
      final t1 = DateTime.utc(2026, 7, 1, 10);
      final t2 = DateTime.utc(2026, 7, 1, 10, 1);
      final history = [
        PeerHistoryMessage(role: 'user', content: 'a', createdAt: t1),
        PeerHistoryMessage(role: 'agent', content: 'b', createdAt: t2),
      ];
      expect(
        assignPeerHistoryTimestamps(history, sessionUpdatedAt: end),
        [t1, t2],
      );
    });

    test('anchors to sessionUpdatedAt when remote has no stamps', () {
      final history = [
        PeerHistoryMessage(role: 'user', content: 'a'),
        PeerHistoryMessage(role: 'agent', content: 'b'),
        PeerHistoryMessage(role: 'user', content: 'c'),
      ];
      final times = assignPeerHistoryTimestamps(
        history,
        sessionUpdatedAt: end,
        existingById: {
          'peerhist_x':
              DateTime.utc(2026, 7, 12, 11, 59), // ignored: no remote stamps
        },
        idFor: (m, i) => 'peerhist_$i',
      );
      expect(times, [
        end.subtract(const Duration(minutes: 2)),
        end.subtract(const Duration(minutes: 1)),
        end,
      ]);
    });

    test(
        'preserves existing local time for unstamped gaps when any remote stamp exists',
        () {
      final remote = DateTime.utc(2026, 7, 1, 10);
      final local = DateTime.utc(2026, 7, 1, 10, 0, 30);
      final history = [
        PeerHistoryMessage(role: 'user', content: 'a', createdAt: remote),
        PeerHistoryMessage(role: 'agent', content: 'b'), // no stamp
      ];
      final times = assignPeerHistoryTimestamps(
        history,
        existingById: {'peerhist_1': local},
        sessionUpdatedAt: end,
        idFor: (m, i) => 'peerhist_$i',
      );
      expect(times[0], remote);
      expect(times[1], local);
    });

    test(
        'reuses existing local time over the session anchor (idempotent resync)',
        () {
      final local0 = DateTime.utc(2026, 7, 1, 10);
      final local1 = DateTime.utc(2026, 7, 1, 10, 0, 30);
      final history = [
        PeerHistoryMessage(role: 'user', content: 'a'),
        PeerHistoryMessage(role: 'agent', content: 'b'),
      ];
      final times = assignPeerHistoryTimestamps(
        history,
        existingById: {'peerhist_0': local0, 'peerhist_1': local1},
        sessionUpdatedAt: end,
        latestMirroredLocalAt: local1,
        idFor: (m, i) => 'peerhist_$i',
      );
      expect(times, [local0, local1]);
    });

    test('enforces non-decreasing order', () {
      final earlier = DateTime.utc(2026, 7, 1, 10);
      final later = DateTime.utc(2026, 7, 1, 11);
      final history = [
        PeerHistoryMessage(role: 'user', content: 'a', createdAt: later),
        PeerHistoryMessage(role: 'agent', content: 'b', createdAt: earlier),
      ];
      final times = assignPeerHistoryTimestamps(history, sessionUpdatedAt: end);
      expect(times[0], later);
      expect(times[1], later.add(const Duration(seconds: 1)));
    });

    test('合成批不早于已镜像的本地消息（会话锚过期时整体前移）', () {
      final remoteEnd = DateTime.utc(2026, 7, 12, 11, 55);
      final mirroredLatest = DateTime.utc(2026, 7, 12, 12, 0);
      final history = [
        PeerHistoryMessage(role: 'user', content: 'a'),
        PeerHistoryMessage(role: 'agent', content: 'b'),
      ];
      final times = assignPeerHistoryTimestamps(
        history,
        sessionUpdatedAt: remoteEnd,
        latestMirroredLocalAt: mirroredLatest,
      );
      // 批内间隔保持 1 分钟，末条落在本地最新消息之后。
      expect(times.last, mirroredLatest.add(const Duration(seconds: 1)));
      expect(
        times.last.difference(times.first),
        const Duration(minutes: 1),
      );
    });

    test('本地不比整批新时不平移（幂等）', () {
      final remoteEnd = DateTime.utc(2026, 7, 12, 12, 0);
      final history = [
        PeerHistoryMessage(role: 'user', content: 'a'),
        PeerHistoryMessage(role: 'agent', content: 'b'),
      ];
      final times = assignPeerHistoryTimestamps(
        history,
        sessionUpdatedAt: remoteEnd,
        latestMirroredLocalAt: remoteEnd.subtract(const Duration(minutes: 5)),
      );
      expect(times.last, remoteEnd);
    });

    test('权威远端时间不因本地下界而平移（回复不会被顶到新消息之后）', () {
      // 上一回合已镜像；用户又发了一条，远端 transcript 还没有它。
      final q1 = DateTime.utc(2026, 7, 12, 11, 50);
      final a1 = DateTime.utc(2026, 7, 12, 11, 50, 1);
      final justSentLocally = DateTime.utc(2026, 7, 12, 12, 0);
      final history = [
        PeerHistoryMessage(role: 'user', content: 'Q1', createdAt: q1),
        PeerHistoryMessage(role: 'agent', content: 'A1', createdAt: a1),
      ];
      final times = assignPeerHistoryTimestamps(
        history,
        existingById: {'peerhist_0': q1, 'peerhist_1': a1},
        latestMirroredLocalAt: a1,
        idFor: (m, i) => 'peerhist_$i',
      );
      expect(times, [q1, a1]);
      expect(times.last.isBefore(justSentLocally), isTrue);
    });

    test('重复同步不会把整段 transcript 往后推（幂等）', () {
      final q1 = DateTime.utc(2026, 7, 12, 11, 50);
      final a1 = DateTime.utc(2026, 7, 12, 11, 50, 1);
      final history = [
        PeerHistoryMessage(role: 'user', content: 'Q1', createdAt: q1),
        PeerHistoryMessage(role: 'agent', content: 'A1', createdAt: a1),
      ];
      var existing = {'peerhist_0': q1, 'peerhist_1': a1};
      // 本地存在一条更新的实时行（远端尚未收录）。
      var mirroredLatest = a1;
      for (var round = 0; round < 4; round++) {
        final times = assignPeerHistoryTimestamps(
          history,
          existingById: existing,
          latestMirroredLocalAt: mirroredLatest,
          idFor: (m, i) => 'peerhist_$i',
        );
        expect(times, [q1, a1], reason: 'round $round drifted');
        existing = {'peerhist_0': times[0], 'peerhist_1': times[1]};
        mirroredLatest = times.last;
      }
    });
  });

  group('localMessageIdsToDeleteOnPeerHistorySync', () {
    PeerHistorySyncLocalRow row(
      String id,
      String type,
      String content, {
      String? replyToId,
    }) {
      return PeerHistorySyncLocalRow(
        id: id,
        senderType: type,
        content: content,
        replyToId: replyToId,
      );
    }

    test('same text in two turns does not drop the second reply', () {
      const question = '储物袋有哪些文件呢？';
      const answer = '主要文件都在这里';
      final deleted = localMessageIdsToDeleteOnPeerHistorySync(
        localRows: [
          row('u1', 'user', question),
          row('a1', 'agent', answer, replyToId: 'u1'),
          row('u2', 'user', question),
          row('a2', 'agent', answer, replyToId: 'u2'),
        ],
        remoteIds: {'peerhist_u', 'peerhist_a'},
        remoteRoleContentKeys: {
          peerHistoryRoleContentKey('user', question),
          peerHistoryRoleContentKey('agent', answer),
        },
        preserveIds: const {},
        remoteAgentContents: const [answer],
        remoteTranscript: const [
          PeerHistoryRemoteEntry(role: 'user', content: question),
          PeerHistoryRemoteEntry(role: 'agent', content: answer),
        ],
      );
      expect(deleted, {'u1', 'a1'});
      expect(deleted.contains('u2'), isFalse);
      expect(deleted.contains('a2'), isFalse);
    });
  });

  group('peerHistoryShouldPrefetchOpenChannel', () {
    test(
        'blank channel without a cursor starts history before the session list',
        () {
      expect(
        peerHistoryShouldPrefetchOpenChannel(
          localMessageCount: 0,
          hasCursorRow: false,
        ),
        isTrue,
      );
    });

    test(
        'a stored cursor, including an empty transcript, waits for incremental sync',
        () {
      expect(
        peerHistoryShouldPrefetchOpenChannel(
          localMessageCount: 0,
          hasCursorRow: true,
        ),
        isFalse,
      );
      expect(
        peerHistoryShouldPrefetchOpenChannel(
          localMessageCount: 12,
          hasCursorRow: false,
        ),
        isFalse,
      );
    });
  });

  // 首屏历史按频道形态选存储：psess_ 是主机同步下来的会话壳，正文在
  // AgentSessionStore；惜宝 flow 节点会话同样是这种壳，不能靠 isPeerAgent 判断。
  group('usesSyncedPeerHistoryChannel', () {
    test('工作流节点会话走主机会话库', () {
      expect(
        usesSyncedPeerHistoryChannel('psess_flow_a1b2c3d4_design'),
        isTrue,
      );
      expect(usesSyncedPeerHistoryChannel('psess_flow_a1b2c3d4_she'), isTrue);
      expect(usesSyncedPeerHistoryChannel('psess_dm_agent-1_user_123'), isTrue);
    });

    test('本机 DM / 群 / IDE / 占位频道留在原来的 ChatLog 路径', () {
      expect(usesSyncedPeerHistoryChannel('dm_agent-1_user_123'), isFalse);
      expect(usesSyncedPeerHistoryChannel('group_abc'), isFalse);
      expect(usesSyncedPeerHistoryChannel(''), isFalse);
      // 主机会话库对这些返回只读页，甚至空正文，不能让整表重装盖掉合并视图。
      expect(usesSyncedPeerHistoryChannel('psess_group_abc'), isFalse);
      expect(usesSyncedPeerHistoryChannel('psess_ext-1'), isFalse);
      expect(usesSyncedPeerHistoryChannel('psess_part-flow-r1-a1'), isFalse);
    });
  });

  // 从抽屉进一条还在跑的工作流会话：本机可能有在途回合，但不能因此跳过
  // 当前会话的 store-backed 历史同步，否则提问 / 流式占位都拉不回来。
  group('shouldSkipHistoryForInflight', () {
    test('后台会话有在途回合时跳过', () {
      expect(
        shouldSkipHistoryForInflight(
          hasInflight: true,
          isPrioritized: false,
        ),
        isTrue,
      );
    });

    test('当前打开的会话有在途回合也不跳过', () {
      expect(
        shouldSkipHistoryForInflight(
          hasInflight: true,
          isPrioritized: true,
        ),
        isFalse,
      );
    });

    test('没有在途回合时一律同步', () {
      expect(
        shouldSkipHistoryForInflight(
          hasInflight: false,
          isPrioritized: false,
        ),
        isFalse,
      );
      expect(
        shouldSkipHistoryForInflight(
          hasInflight: false,
          isPrioritized: true,
        ),
        isFalse,
      );
    });
  });

  group('replyToIdInLocalForm', () {
    test('agent 会话的引用落成本机的 peerhist_ 形态', () {
      expect(replyToIdInLocalForm('u1', hostWrapsIds: true), 'peerhist_u1');
      // 主机剥过前缀，本机形态就是加回来；重复调用不该再叠一层。
      expect(
        replyToIdInLocalForm('peerhist_u1', hostWrapsIds: true),
        'peerhist_u1',
      );
    });

    test('惜宝与群聊的引用保持裸 id', () {
      expect(replyToIdInLocalForm('u1', hostWrapsIds: false), 'u1');
      expect(replyToIdInLocalForm('peerhist_u1', hostWrapsIds: false), 'u1');
    });

    test('没有引用时是 null', () {
      expect(replyToIdInLocalForm(null, hostWrapsIds: true), isNull);
      expect(replyToIdInLocalForm('  ', hostWrapsIds: false), isNull);
    });
  });

  group('mergeSyncHistoryAnchor', () {
    final earlier = DateTime.utc(2026, 7, 12, 12, 0);
    final later = earlier.add(const Duration(minutes: 5));

    test('首屏没带锚点时采用 incremental 的时间', () {
      expect(mergeSyncHistoryAnchor(null, later), later);
    });

    test('后到的 null 不能抹掉已有锚点', () {
      expect(mergeSyncHistoryAnchor(later, null), later);
    });

    test('只允许升级到更晚的时间', () {
      expect(mergeSyncHistoryAnchor(earlier, later), later);
      expect(mergeSyncHistoryAnchor(later, earlier), later);
      expect(mergeSyncHistoryAnchor(null, null), isNull);
    });
  });
}

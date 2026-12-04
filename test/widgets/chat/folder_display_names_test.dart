import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/channel.dart';
import 'package:shepaw/models/remote_agent.dart';
import 'package:shepaw/peer/models/folded_sessions.dart';
import 'package:shepaw/services/she_service.dart';
import 'package:shepaw/widgets/chat/folder_display_names.dart';
import 'package:shepaw/widgets/session_folders.dart';

/// 名称兜底只依赖这两个 Future，测试里给一份固定数据，不碰 sqflite。
class _FakeLookup implements FolderNameLookup {
  _FakeLookup({this.agents = const [], this.channels = const {}});

  List<RemoteAgent> agents;
  final Map<String, List<Channel>> channels;
  final List<String> channelQueries = [];
  var agentQueries = 0;
  var failChannelsOnce = false;

  @override
  Future<List<RemoteAgent>> loadAgents() async {
    agentQueries++;
    return agents;
  }

  @override
  Future<List<Channel>> loadChannels(String groupId) async {
    channelQueries.add(groupId);
    if (failChannelsOnce) {
      failChannelsOnce = false;
      throw StateError('db not ready');
    }
    return channels[groupId] ?? const <Channel>[];
  }
}

RemoteAgent _agent({
  required String id,
  required String name,
  String? remoteAgentId,
}) =>
    RemoteAgent(
      id: id,
      name: name,
      token: '',
      endpoint: '',
      protocol: ProtocolType.peer,
      connectionType: ConnectionType.websocket,
      createdAt: 0,
      updatedAt: 0,
      metadata: remoteAgentId == null
          ? const <String, dynamic>{}
          : <String, dynamic>{'remote_agent_id': remoteAgentId},
    );

Channel _channel(String id, String name) =>
    Channel(id: id, name: name, type: 'group', members: const []);

FoldedSession _session({
  String id = 's',
  String fromAgent = '',
  String fromAgentName = '',
  String groupId = '',
  String groupName = '',
}) =>
    FoldedSession(
      sessionId: id,
      title: '',
      updatedAt: 0,
      source: '',
      originKind: '',
      fromAgent: fromAgent,
      fromAgentName: fromAgentName,
      groupId: groupId,
      groupName: groupName,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final l10n = lookupAppLocalizations(const Locale('zh'));

  test('sessionFolderShortTime：当天 / 当年 / 跨年 / 0', () {
    final now = DateTime(2026, 6, 15, 12, 30);
    int stamp(int year, int month, int day, [int hour = 8, int minute = 0]) =>
        DateTime(year, month, day, hour, minute).millisecondsSinceEpoch;

    expect(sessionFolderShortTime(stamp(2026, 6, 15, 9, 5), now: now), '09:05');
    expect(sessionFolderShortTime(stamp(2026, 3, 4), now: now), '3/4');
    expect(sessionFolderShortTime(stamp(2025, 12, 30), now: now), '25/12/30');
    expect(sessionFolderShortTime(0, now: now), '');
    expect(sessionFolderShortTime(-1, now: now), '');
  });

  test('FoldedSession.fromJson 解析展示名，旧主机缺字段时默认空串', () {
    final parsed = FoldedSession.fromJson({
      'session_id': 'part-1',
      'title': '排查超时',
      'updated_at': 42,
      'source': 'hub',
      'message_count': 6,
      'from_agent_name': '小助手',
      'group_name': '设计群',
      'origin': {
        'kind': 'delegated',
        'from_agent': 'agent-x',
        'group_id': 'g1',
        'host_name': 'MacBook Pro',
        'node_key': 'impl',
      },
    });
    expect(parsed.fromAgentName, '小助手');
    expect(parsed.groupName, '设计群');
    // 原有字段不受影响。
    expect(parsed.sessionId, 'part-1');
    expect(parsed.fromAgent, 'agent-x');
    expect(parsed.groupId, 'g1');
    expect(parsed.hostName, 'MacBook Pro');
    expect(parsed.nodeKey, 'impl');
    expect(parsed.messageCount, 6);

    final legacy = FoldedSession.fromJson({
      'session_id': 'part-2',
      'title': '旧主机条目',
      'updated_at': 1,
      'source': 'hub',
      'origin': {'kind': 'group', 'group_id': 'g2'},
    });
    expect(legacy.fromAgentName, '');
    expect(legacy.groupName, '');
    expect(legacy.messageCount, isNull);
  });

  test('FolderDisplayNames：发起方 / 群名按优先级解析，绝不露出机器 ID', () async {
    final lookup = _FakeLookup(
      agents: [
        _agent(id: 'local-1', name: '本机助手'),
        _agent(id: 'local-2', name: '远端助手', remoteAgentId: 'ra-remote-2'),
        _agent(id: 'local-3', name: SheService.sheName),
      ],
      channels: {
        'g-local': [_channel('g-local', '本地群名')],
        // 名字等于 id 时不算解析成功，要退回「群聊」。
        'g-id-only': [_channel('g-id-only', 'g-id-only')],
      },
    );
    final names = FolderDisplayNames(lookup: lookup);
    final sessions = [
      _session(fromAgent: SheService.sheId),
      _session(fromAgent: SheService.sheId, fromAgentName: SheService.sheName),
      _session(fromAgent: 'local-1', fromAgentName: '主机给的名字'),
      _session(fromAgent: 'local-1'),
      _session(fromAgent: 'ra-remote-2'),
      _session(fromAgent: 'local-3'),
      _session(fromAgent: '3f2504e0-4f89-41d3-9a0c-0305e82c3301'),
      _session(groupId: 'g-host', groupName: '主机群名'),
      _session(groupId: 'g-local'),
      _session(groupId: 'g-id-only'),
      _session(groupId: 'g-unknown'),
    ];
    await names.prepare(sessions);

    // ① 内置惜宝：空名 / 默认 'She' 都本地化成「惜宝」。
    expect(names.agentLabel(sessions[0], l10n), l10n.she_name);
    expect(l10n.she_name, '惜宝');
    expect(names.agentLabel(sessions[1], l10n), '惜宝');
    // ② 主机下发的名字优先于本机缓存。
    expect(names.agentLabel(sessions[2], l10n), '主机给的名字');
    // ③ 本机 Agent 表：按 id 与 remote_agent_id 都能命中。
    expect(names.agentLabel(sessions[3], l10n), '本机助手');
    expect(names.agentLabel(sessions[4], l10n), '远端助手');
    expect(names.agentLabel(sessions[5], l10n), '惜宝',
        reason: '缓存里的默认名 She 应经 resolveDisplayName 本地化');
    // ④ 长 UUID 不直接显示。
    expect(names.agentLabel(sessions[6], l10n), l10n.folder_unknownAgent);
    expect(l10n.folder_unknownAgent, '其他 Agent');

    // 群名：主机 → 本机 Channel → 通用兜底。
    expect(names.groupLabel(sessions[7], l10n), '主机群名');
    expect(names.groupLabel(sessions[8], l10n), '本地群名');
    expect(names.groupLabel(sessions[9], l10n), l10n.folder_group);
    expect(names.groupLabel(sessions[10], l10n), l10n.folder_group);
    expect(l10n.folder_group, '群聊');

    // 已有主机群名的条目不去查库；其余按 id 缓存，只查一次。
    expect(lookup.agentQueries, 1);
    expect(lookup.channelQueries, ['g-local', 'g-id-only', 'g-unknown']);
    await names.prepare(sessions);
    expect(lookup.agentQueries, 1);
    expect(lookup.channelQueries, ['g-local', 'g-id-only', 'g-unknown']);
  });

  test('空 Agent 名单不算解析成功，同步完成后下一页能补上名字', () async {
    final lookup = _FakeLookup();
    final names = FolderDisplayNames(lookup: lookup);
    final session = _session(fromAgent: 'agent-late');
    await names.prepare([session]);
    expect(lookup.agentQueries, 1);
    expect(names.agentLabel(session, l10n), l10n.folder_unknownAgent);

    // 模拟 Agent 表稍后同步完成：同一个 resolver 必须再查一次。
    lookup.agents = [_agent(id: 'agent-late', name: '迟到的助手')];
    await names.prepare([session]);
    expect(lookup.agentQueries, 2);
    expect(names.agentLabel(session, l10n), '迟到的助手');
    // 拿到非空名单后不再重复查库。
    await names.prepare([session]);
    expect(lookup.agentQueries, 2);
  });

  test('按来源开关解析：IDE / 终端页不为用不到的名字查库', () async {
    final lookup = _FakeLookup(
      agents: [_agent(id: 'agent-1', name: '助手')],
      channels: {
        'g1': [_channel('g1', '群名')],
      },
    );
    final names = FolderDisplayNames(lookup: lookup);
    final sessions = [
      _session(fromAgent: 'agent-1'),
      _session(groupId: 'g1'),
    ];

    await names.prepare(sessions, resolveAgents: false, resolveGroups: false);
    expect(lookup.agentQueries, 0, reason: '两类都关掉时一次库都不查');
    expect(lookup.channelQueries, isEmpty);

    await names.prepare(sessions, resolveAgents: false, resolveGroups: true);
    expect(lookup.agentQueries, 0, reason: '群聊页不该查 Agent 表');
    expect(lookup.channelQueries, ['g1']);
    expect(names.groupLabel(sessions[1], l10n), '群名');
  });

  test('群名查询失败不写缓存，下一页会重试', () async {
    final lookup = _FakeLookup(channels: {
      'g1': [_channel('g1', '研发群')],
    })
      ..failChannelsOnce = true;
    final names = FolderDisplayNames(lookup: lookup);
    final session = _session(groupId: 'g1');

    await names.prepare([session], resolveAgents: false);
    expect(names.groupLabel(session, l10n), l10n.folder_group);

    await names.prepare([session], resolveAgents: false);
    expect(lookup.channelQueries, ['g1', 'g1'],
        reason: '第一次抛异常不能当成「查过且没名字」缓存下来');
    expect(names.groupLabel(session, l10n), '研发群');
  });

  test('短机器 id 也不会原样显示，只有人类可读名字可直显', () async {
    final lookup = _FakeLookup();
    final names = FolderDisplayNames(lookup: lookup);
    for (final id in ['a1', 'ra-remote-2', 'claude-main', 'agent-9']) {
      final session = _session(fromAgent: id);
      await names.prepare([session], resolveGroups: false);
      expect(names.agentLabel(session, l10n), l10n.folder_unknownAgent,
          reason: id);
    }
    final human = _session(fromAgent: '小助手');
    await names.prepare([human], resolveGroups: false);
    expect(names.agentLabel(human, l10n), '小助手');
  });
}

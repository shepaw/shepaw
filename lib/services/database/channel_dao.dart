import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import '../../models/channel.dart';
import '../../peer/pouch_turn_relay.dart';
import '../../storage/pouch_chat_log.dart';
import '../../utils/session_utils.dart';
import '../local_database_service.dart';
import '../messaging/chat_history_content.dart';
import 'message_row_limits.dart';

/// In-flight streaming/partial flushes, hidden prompt artifacts, and system/audit
/// rows are not unread agent replies — exclude them from unread tallies.
const _kSqlExcludeStreamingUnread = r'''
  AND m.id NOT GLOB 'hub-live-*'
  AND m.message_type NOT IN ('system', 'permission_audit')
  AND (
    m.metadata IS NULL
    OR (
      (
        json_extract(m.metadata, '$.status') IS NULL
        OR json_extract(m.metadata, '$.status') NOT IN ('streaming', 'partial')
      )
      AND COALESCE(json_extract(m.metadata, '$.ui_hidden'), 0) != 1
    )
  )
''';

const _kSqlExcludeStreamingUnreadBare = r'''
  AND id NOT GLOB 'hub-live-*'
  AND channel_id NOT GLOB 'gmd_*'
  AND channel_id NOT GLOB 'shed_*'
  AND message_type NOT IN ('system', 'permission_audit')
  AND (
    metadata IS NULL
    OR (
      (
        json_extract(metadata, '$.status') IS NULL
        OR json_extract(metadata, '$.status') NOT IN ('streaming', 'partial')
      )
      AND COALESCE(json_extract(metadata, '$.ui_hidden'), 0) != 1
    )
  )
''';

/// `IN (?, ?, ...)` 单批的 id 数量上限，留出余量以避开 SQLite 绑定变量上限。
const int _kSqlChunkSize = 500;

/// Channel / 成员 / 会话相关的数据访问层。
extension ChannelDao on LocalDatabaseService {
  /// 创建 Channel
  Future<void> createChannel(Channel channel, String createdBy) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();

    await db.insert(
      'channels',
      {
        'id': channel.id,
        'name': channel.name,
        'description': channel.description,
        'type': channel.type,
        'avatar_path': channel.avatar,
        'is_private': channel.isPrivate ? 1 : 0,
        'parent_group_id': channel.parentGroupId,
        'source_group_channel_id': channel.sourceGroupChannelId,
        'source_she_channel_id': channel.sourceSheChannelId,
        'system_prompt': channel.systemPrompt,
        'max_loop_rounds': channel.maxLoopRounds,
        'mention_mode': channel.mentionMode,
        'planning_mode': 0, // deprecated, kept for migration compatibility
        'flow_mode': channel.flowMode ? 1 : 0,
        'enable_stage_gate': channel.enableStageGate ? 1 : 0,
        'session_origin': channel.sessionOrigin,
        'created_at': now,
        'updated_at': now,
        'created_by': createdBy,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    // 添加成员（保留角色信息）
    for (final member in channel.members) {
      await addChannelMember(channel.id, member.id,
          role: member.role, groupBio: member.groupBio);
    }
  }

  /// 获取所有 Channel
  Future<List<Channel>> getAllChannels() async {
    final db = await database;
    final results = await db.query('channels', orderBy: 'created_at DESC');

    List<Channel> channels = [];
    for (final map in results) {
      final members = await getChannelMembers(map['id'] as String);
      channels.add(_channelFromMap(map, members));
    }
    return channels;
  }

  /// 获取顶层群聊（不含群子会话），成员一次性批量加载。
  ///
  /// 通讯录只需要 `type = 'group' AND parent_group_id IS NULL` 的会话。走
  /// [getAllChannels] 会把全部 DM / 群子会话 / She 中转会话一并拉出，并对
  /// 每个会话串行查成员（1 + 2N 次 sqflite 往返，N 为会话数），是打开通讯录
  /// 的主要耗时来源。这里固定 2 次查询完成。
  Future<List<Channel>> getTopLevelGroups() async {
    final db = await database;
    final results = await db.query(
      'channels',
      where: "type = 'group' AND parent_group_id IS NULL",
      orderBy: 'created_at DESC',
    );
    if (results.isEmpty) return const [];

    final membersByChannel = await _loadMembersByChannel(
      db,
      results.map((m) => m['id'] as String).toList(),
    );
    return [
      for (final map in results)
        _channelFromMap(map, membersByChannel[map['id'] as String] ?? const []),
    ];
  }

  /// 按名称 / 描述模糊搜索会话，成员批量加载。
  ///
  /// 搜索只需要命中的少量会话，走 [getAllChannels] 会把全表拉出来再在内存里
  /// 过滤，并逐个会话串行查成员（1 + 2N 次往返，N 为全部会话数）。这里固定
  /// 2 次查询：1 次命中 + 1 次批量取成员。
  ///
  /// SQLite 的 LIKE 默认对 ASCII 大小写不敏感，与原先在 Dart 侧
  /// `toLowerCase().contains()` 的匹配语义一致。
  Future<List<Channel>> searchChannels(String query, {int limit = 50}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final db = await database;
    final results = await db.query(
      'channels',
      where: 'name LIKE ? OR description LIKE ?',
      whereArgs: ['%$q%', '%$q%'],
      orderBy: 'created_at DESC',
      limit: limit,
    );
    if (results.isEmpty) return const [];

    final membersByChannel = await _loadMembersByChannel(
      db,
      results.map((m) => m['id'] as String).toList(),
    );
    return [
      for (final map in results)
        _channelFromMap(map, membersByChannel[map['id'] as String] ?? const []),
    ];
  }

  /// 根据 ID 获取 Channel
  Future<Channel?> getChannelById(String id) async {
    final db = await database;
    final results =
        await db.query('channels', where: 'id = ?', whereArgs: [id]);
    if (results.isEmpty) return null;

    final members = await getChannelMembers(id);
    return _channelFromMap(results.first, members);
  }

  /// 更新 Channel
  Future<void> updateChannel(Channel channel) async {
    final db = await database;
    await db.update(
      'channels',
      {
        'name': channel.name,
        'description': channel.description,
        'type': channel.type,
        'avatar_path': channel.avatar,
        'is_private': channel.isPrivate ? 1 : 0,
        'source_group_channel_id': channel.sourceGroupChannelId,
        'source_she_channel_id': channel.sourceSheChannelId,
        'system_prompt': channel.systemPrompt,
        'max_loop_rounds': channel.maxLoopRounds,
        'mention_mode': channel.mentionMode,
        'planning_mode': 0, // deprecated, kept for migration compatibility
        'flow_mode': channel.flowMode ? 1 : 0,
        'enable_stage_gate': channel.enableStageGate ? 1 : 0,
        'session_origin': channel.sessionOrigin,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [channel.id],
    );
  }

  /// 只记客户端会话来源，不动 [updated_at]。
  ///
  /// 来源标签不代表「刚打开过」。走 [updateChannel] 会把历史会话顶到列表最前。
  Future<void> setChannelSessionOrigin(String channelId, String origin) async {
    final db = await database;
    await db.update(
      'channels',
      {'session_origin': origin},
      where: 'id = ?',
      whereArgs: [channelId],
    );
  }

  /// 只改标题，不动 [updated_at]。
  ///
  /// 远端历史同步刷新 IDE 会话名时用这条。走 [updateChannel] 会把 updated_at
  /// 写成现在，历史会话就会变成「最近打开」的那条，盖住本机新建的会话。
  Future<void> updateChannelName(String channelId, String name) async {
    final db = await database;
    await db.update(
      'channels',
      {'name': name},
      where: 'id = ?',
      whereArgs: [channelId],
    );
  }

  /// 更新 Channel 的 updated_at 时间戳
  Future<void> touchChannelUpdatedAt(String channelId) async {
    final db = await database;
    await db.update(
      'channels',
      {'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [channelId],
    );
  }

  /// 批量取 channel 的 updated_at。会话列表跟主机排序时用它，不必逐条查。
  Future<Map<String, DateTime>> getChannelUpdatedAts(
    List<String> channelIds,
  ) async {
    if (channelIds.isEmpty) return const {};
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT id, updated_at FROM channels '
      'WHERE id IN (${List.filled(channelIds.length, '?').join(',')})',
      channelIds,
    );
    final times = <String, DateTime>{};
    for (final row in rows) {
      final at = DateTime.tryParse(row['updated_at'] as String? ?? '');
      final id = row['id'] as String?;
      if (id != null && at != null) times[id] = at;
    }
    return times;
  }

  /// 将 Channel 的 updated_at 显式设为指定时间（用于同步远端会话的真实活跃时间）。
  Future<void> setChannelUpdatedAt(String channelId, DateTime at) async {
    final db = await database;
    await db.update(
      'channels',
      {'updated_at': at.toIso8601String()},
      where: 'id = ?',
      whereArgs: [channelId],
    );
  }

  /// 删除 Channel
  Future<void> deleteChannel(String id) async {
    final db = await database;
    await db.delete('channels', where: 'id = ?', whereArgs: [id]);
    // 游标还在的话，下次同步只会拿到最后一条，删掉的历史回不来。
    await db.delete(
      'peer_history_cursor',
      where: 'channel_id = ?',
      whereArgs: [id],
    );
  }

  /// 添加 Channel 成员
  Future<void> addChannelMember(String channelId, String agentId,
      {String role = 'member', String? groupBio}) async {
    final db = await database;
    await db.insert(
      'channel_members',
      {
        'channel_id': channelId,
        'agent_id': agentId,
        'role': role,
        'group_bio': groupBio,
        'joined_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// 更新 Channel 成员角色
  Future<void> updateChannelMemberRole(
      String channelId, String agentId, String role) async {
    final db = await database;
    await db.update(
      'channel_members',
      {'role': role},
      where: 'channel_id = ? AND agent_id = ?',
      whereArgs: [channelId, agentId],
    );
  }

  /// 更新 Channel 成员的群内能力描述
  Future<void> updateChannelMemberGroupBio(
      String channelId, String agentId, String? groupBio) async {
    final db = await database;
    await db.update(
      'channel_members',
      {'group_bio': groupBio},
      where: 'channel_id = ? AND agent_id = ?',
      whereArgs: [channelId, agentId],
    );
  }

  /// 移除 Channel 成员
  Future<void> removeChannelMember(String channelId, String agentId) async {
    final db = await database;
    await db.delete(
      'channel_members',
      where: 'channel_id = ? AND agent_id = ?',
      whereArgs: [channelId, agentId],
    );
  }

  /// 获取 Channel 成员 ID 列表
  Future<List<String>> getChannelMemberIds(String channelId) async {
    final db = await database;
    final results = await db.query(
      'channel_members',
      columns: ['agent_id'],
      where: 'channel_id = ?',
      whereArgs: [channelId],
    );
    return results.map((r) => r['agent_id'] as String).toList();
  }

  /// 获取 Channel 成员（包含角色信息）
  ///
  /// `channel_members` 表无 type 列，历史写入把本地用户也当普通成员落库。
  /// 重载时按「agent_id 是否存在于 agents 表」判定类型：存在即 agent，否则
  /// 为 user（本地用户）。避免本地用户被误判成 agent 后：建自聊幽灵 DM、
  /// 进空间成员表、被当作 agent 派发、绕过「最后一个 agent」守卫。
  Future<List<ChannelMember>> getChannelMembers(String channelId) async {
    final db = await database;
    final results = await db.query(
      'channel_members',
      columns: ['agent_id', 'role', 'group_bio', 'joined_at'],
      where: 'channel_id = ?',
      whereArgs: [channelId],
    );
    if (results.isEmpty) return const [];
    final memberIds = results.map((r) => r['agent_id'] as String).toList();
    final agentRows = await db.query(
      'agents',
      columns: ['id'],
      where: 'id IN (${List.filled(memberIds.length, '?').join(',')})',
      whereArgs: memberIds,
    );
    final agentIdSet = agentRows.map((r) => r['id'] as String).toSet();
    return results
        .map((r) => ChannelMember(
              id: r['agent_id'] as String,
              type: agentIdSet.contains(r['agent_id'] as String)
                  ? 'agent'
                  : 'user',
              role: r['role'] as String? ?? 'member',
              groupBio: r['group_bio'] as String?,
              joinedAt: DateTime.tryParse(r['joined_at'] as String? ?? '')
                      ?.millisecondsSinceEpoch ??
                  0,
            ))
        .toList();
  }

  /// 获取某 user 和 agent 之间最近活跃的 channel（按最新消息时间排序）
  ///
  /// 排除群聊 / She 自动创建的绑定会话，避免打开单聊时落到派生上下文。
  Future<String?> getLatestActiveChannelForUserAndAgent(
      String userId, String agentId) async {
    final db = await database;
    // 查找同时包含 userId 和 agentId 的 dm channel，按最近访问时间排序
    final results = await db.rawQuery('''
      SELECT c.id FROM channels c
      INNER JOIN channel_members cm1 ON c.id = cm1.channel_id AND cm1.agent_id = ?
      INNER JOIN channel_members cm2 ON c.id = cm2.channel_id AND cm2.agent_id = ?
      WHERE c.type = 'dm'
        AND (c.source_group_channel_id IS NULL OR c.source_group_channel_id = '')
        AND (c.source_she_channel_id IS NULL OR c.source_she_channel_id = '')
      ORDER BY c.updated_at DESC
      LIMIT 1
    ''', [userId, agentId]);

    if (results.isEmpty) return null;
    return results.first['id'] as String;
  }

  /// agent → 其 DM 会话 id（按 [channels.updated_at] 倒序）。
  ///
  /// 批量版 [getLatestMessageForAgent] / [getUnreadCountForAgent] 的会话集合：
  /// 口径与这两个查询一致——只要求 agent 是成员，排除群子会话
  /// （source_group_channel_id）与 She 中转（source_she_channel_id）。
  Future<Map<String, List<String>>> getAgentDmChannelIds(
      List<String> agentIds) async {
    if (agentIds.isEmpty) return const {};
    final db = await database;
    final out = <String, List<String>>{};
    for (var start = 0; start < agentIds.length; start += _kSqlChunkSize) {
      final end = start + _kSqlChunkSize > agentIds.length
          ? agentIds.length
          : start + _kSqlChunkSize;
      final chunk = agentIds.sublist(start, end);
      final rows = await db.rawQuery(
        'SELECT cm.agent_id AS agent_id, c.id AS channel_id '
        'FROM channel_members cm '
        'INNER JOIN channels c ON c.id = cm.channel_id '
        "WHERE cm.agent_id IN (${List.filled(chunk.length, '?').join(',')}) "
        "AND c.type = 'dm' "
        'AND (c.source_group_channel_id IS NULL '
        "OR c.source_group_channel_id = '') "
        "AND (c.source_she_channel_id IS NULL OR c.source_she_channel_id = '') "
        'ORDER BY c.updated_at DESC',
        chunk,
      );
      for (final row in rows) {
        (out[row['agent_id'] as String] ??= <String>[])
            .add(row['channel_id'] as String);
      }
    }
    return out;
  }

  /// agent → 同时包含 [userId] 的最近访问 DM 会话 id。
  ///
  /// 批量版 [getLatestActiveChannelForUserAndAgent]：比 [getAgentDmChannelIds]
  /// 多一条「user 也是成员」的约束，会话列表点进空会话时用的就是它。
  Future<Map<String, String>> getLatestActiveChannelIdsForAgents(
      String userId, List<String> agentIds) async {
    if (agentIds.isEmpty) return const {};
    final db = await database;
    final out = <String, String>{};
    for (var start = 0; start < agentIds.length; start += _kSqlChunkSize) {
      final end = start + _kSqlChunkSize > agentIds.length
          ? agentIds.length
          : start + _kSqlChunkSize;
      final chunk = agentIds.sublist(start, end);
      final rows = await db.rawQuery(
        'SELECT cm1.agent_id AS agent_id, c.id AS channel_id '
        'FROM channels c '
        'INNER JOIN channel_members cm1 '
        'ON c.id = cm1.channel_id AND cm1.agent_id IN '
        '(${List.filled(chunk.length, '?').join(',')}) '
        'INNER JOIN channel_members cm2 '
        'ON c.id = cm2.channel_id AND cm2.agent_id = ? '
        "WHERE c.type = 'dm' "
        'AND (c.source_group_channel_id IS NULL '
        "OR c.source_group_channel_id = '') "
        "AND (c.source_she_channel_id IS NULL OR c.source_she_channel_id = '') "
        'ORDER BY c.updated_at DESC',
        [...chunk, userId],
      );
      for (final row in rows) {
        // 已按 updated_at 倒序，先到的就是最近访问的那条。
        out.putIfAbsent(
          row['agent_id'] as String,
          () => row['channel_id'] as String,
        );
      }
    }
    return out;
  }

  /// 查询绑定到指定 She↔用户 会话的所有 She 中转 DM 会话。
  Future<List<Channel>> getSheBoundSessions(String sheChannelId) async {
    final db = await database;
    final results = await db.query(
      'channels',
      where: "type = 'dm' AND source_she_channel_id = ?",
      whereArgs: [sheChannelId],
      orderBy: 'created_at DESC',
    );

    final channels = <Channel>[];
    for (final map in results) {
      final members = await getChannelMembers(map['id'] as String);
      channels.add(_channelFromMap(map, members));
    }
    return channels;
  }

  /// 查询绑定到指定 She↔用户 会话的群会话（She 外部触发派发用）。
  Future<List<Channel>> getSheBoundGroupSessions(String sheChannelId) async {
    final db = await database;
    final results = await db.query(
      'channels',
      where: "type = 'group' AND source_she_channel_id = ?",
      whereArgs: [sheChannelId],
      orderBy: 'created_at DESC',
    );

    final channels = <Channel>[];
    for (final map in results) {
      final members = await getChannelMembers(map['id'] as String);
      channels.add(_channelFromMap(map, members));
    }
    return channels;
  }

  /// 查找某群家族下绑定到指定 She 会话的群会话（至多一个）。
  Future<Channel?> findSheBoundGroupSession({
    required String sheChannelId,
    required String groupFamilyId,
  }) async {
    final db = await database;
    final results = await db.rawQuery('''
      SELECT c.* FROM channels c
      WHERE c.type = 'group'
        AND c.source_she_channel_id = ?
        AND (c.id = ? OR c.parent_group_id = ?)
      ORDER BY c.created_at DESC
      LIMIT 1
    ''', [sheChannelId, groupFamilyId, groupFamilyId]);
    if (results.isEmpty) return null;
    final map = results.first;
    final members = await getChannelMembers(map['id'] as String);
    return _channelFromMap(map, members);
  }

  /// 查询绑定到指定群会话的所有成员 DM 会话。
  Future<List<Channel>> getMemberSessionsForGroupChannel(
      String groupChannelId) async {
    final db = await database;
    final results = await db.query(
      'channels',
      where: "type = 'dm' AND source_group_channel_id = ?",
      whereArgs: [groupChannelId],
      orderBy: 'created_at DESC',
    );

    final channels = <Channel>[];
    for (final map in results) {
      final members = await getChannelMembers(map['id'] as String);
      channels.add(_channelFromMap(map, members));
    }
    return channels;
  }

  /// 获取某个群聊的所有会话（包括原始群聊和所有子会话）
  Future<List<Channel>> getGroupSessions(String parentGroupId) async {
    final db = await database;
    final results = await db.rawQuery('''
      SELECT c.* FROM channels c
      WHERE c.type = 'group' AND (c.id = ? OR c.parent_group_id = ?)
      ORDER BY c.created_at DESC
    ''', [parentGroupId, parentGroupId]);

    List<Channel> channels = [];
    for (final map in results) {
      final members = await getChannelMembers(map['id'] as String);
      channels.add(_channelFromMap(map, members));
    }
    return channels;
  }

  /// 获取某个群家族下所有会话的 id（含群本身与全部子会话），单次查询。
  ///
  /// [getGroupSessions] 会逐条加载成员（1+2N 次往返），但会话列表只用 id 去
  /// 批量查未读数。这里固定 1 次查询，顺序与 [getGroupSessions] 一致。
  Future<List<String>> getGroupSessionIds(String parentGroupId) async {
    final db = await database;
    final results = await db.rawQuery(
      'SELECT c.id FROM channels c '
      "WHERE c.type = 'group' AND (c.id = ? OR c.parent_group_id = ?) "
      'ORDER BY c.created_at DESC',
      [parentGroupId, parentGroupId],
    );
    return results.map((r) => r['id'] as String).toList();
  }

  /// 一次拿多个群家族的会话 id（[getGroupSessionIds] 的批量版）。
  ///
  /// 会话列表每个群单独查一次，20 个群就是 20 次往返；这里一次 `IN (...)`
  /// 取回全部再按家族分组，顺序沿用 created_at DESC。
  Future<Map<String, List<String>>> getGroupSessionIdsByFamilies(
    List<String> parentGroupIds,
  ) async {
    final families = parentGroupIds.toSet().toList();
    if (families.isEmpty) return const {};
    final db = await database;
    final placeholders = families.map((_) => '?').join(', ');
    final args = <Object?>[...families, ...families];
    final results = await db.rawQuery(
      'SELECT c.id, c.parent_group_id FROM channels c '
      "WHERE c.type = 'group' AND (c.id IN ($placeholders) "
      'OR c.parent_group_id IN ($placeholders)) '
      'ORDER BY c.created_at DESC',
      args,
    );
    final byFamily = <String, LinkedHashSet<String>>{};
    for (final row in results) {
      final id = row['id'] as String?;
      if (id == null) continue;
      final parent = row['parent_group_id'] as String?;
      // 家族根（id 就是家族）与子会话（parent_group_id 指向家族）都要算进
      // 对应家族；两者同时成立时两边都进，跟单查版一致。
      if (families.contains(id)) {
        (byFamily[id] ??= LinkedHashSet<String>()).add(id);
      }
      if (parent != null && families.contains(parent)) {
        (byFamily[parent] ??= LinkedHashSet<String>()).add(id);
      }
    }
    return {
      for (final entry in byFamily.entries) entry.key: entry.value.toList(),
    };
  }

  /// 一次拿多个群家族里最近活跃的会话（[getLatestActiveGroupChannel] 批量版）。
  Future<Map<String, String>> getLatestActiveGroupChannels(
    List<String> parentGroupIds,
  ) async {
    final families = parentGroupIds.toSet().toList();
    if (families.isEmpty) return const {};
    final db = await database;
    final placeholders = families.map((_) => '?').join(', ');
    final results = await db.rawQuery(
      'SELECT c.id, c.parent_group_id FROM channels c '
      "WHERE c.type = 'group' AND (c.id IN ($placeholders) "
      'OR c.parent_group_id IN ($placeholders)) '
      'ORDER BY c.updated_at DESC',
      <Object?>[...families, ...families],
    );
    final byFamily = <String, String>{};
    for (final row in results) {
      final id = row['id'] as String?;
      if (id == null) continue;
      final parent = row['parent_group_id'] as String?;
      // 已按 updated_at DESC 排好，先出现的就是该家族最近活跃的。
      if (families.contains(id)) byFamily.putIfAbsent(id, () => id);
      if (parent != null && families.contains(parent)) {
        byFamily.putIfAbsent(parent, () => id);
      }
    }
    return byFamily;
  }

  /// 获取某个群聊家族中最近活跃的会话（按 updated_at 排序）
  Future<String?> getLatestActiveGroupChannel(String parentGroupId) async {
    final db = await database;
    final results = await db.rawQuery('''
      SELECT c.id FROM channels c
      WHERE c.type = 'group' AND (c.id = ? OR c.parent_group_id = ?)
      ORDER BY c.updated_at DESC
      LIMIT 1
    ''', [parentGroupId, parentGroupId]);

    if (results.isEmpty) return null;
    return results.first['id'] as String;
  }

  /// 获取某 agent 参与的所有 dm 类型 channels
  Future<List<Channel>> getChannelsForAgent(String agentId) async {
    final db = await database;
    final results = await db.rawQuery('''
      SELECT c.* FROM channels c
      INNER JOIN channel_members cm ON c.id = cm.channel_id
      WHERE cm.agent_id = ? AND c.type = 'dm'
      ORDER BY c.updated_at DESC
    ''', [agentId]);

    // 与 getTopLevelGroups 同源：批量取成员，避免 1+2N 次串行往返。
    final membersByChannel = await _loadMembersByChannel(
      db,
      results.map((m) => m['id'] as String).toList(),
    );
    return [
      for (final map in results)
        _channelFromMap(map, membersByChannel[map['id'] as String] ?? const []),
    ];
  }

  /// 批量取多个 channel 的最新消息时间（单次查询）。
  ///
  /// 会话列表排序只需要时间戳，逐条 [getLatestChannelMessage] 的 N 次往返
  /// 是打开会话列表卡顿的另一半来源。created_at 是 ISO 文本，MAX 即最新。
  /// 返回的 map 不含没有任何消息的 channel。
  Future<Map<String, DateTime>> getLatestMessageTimesByChannels(
      List<String> channelIds) async {
    if (channelIds.isEmpty) return const {};
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT channel_id, MAX(created_at) AS latest FROM messages '
      'WHERE channel_id IN (${List.filled(channelIds.length, '?').join(',')}) '
      'GROUP BY channel_id',
      channelIds,
    );
    final times = <String, DateTime>{};
    for (final r in rows) {
      final t = DateTime.tryParse(r['latest'] as String? ?? '');
      if (t != null) times[r['channel_id'] as String] = t;
    }
    return times;
  }

  /// 获取 channel 的 updated_at（会话活跃时间：创建/进入/发消息都会刷新）。
  ///
  /// 会话列表排序用它兜底：新建空会话还没有消息时，也能按活跃时间排在前面。
  Future<DateTime?> getChannelUpdatedAt(String channelId) async {
    final db = await database;
    final results = await db.query(
      'channels',
      columns: ['updated_at'],
      where: 'id = ?',
      whereArgs: [channelId],
    );
    if (results.isEmpty) return null;
    return DateTime.tryParse(results.first['updated_at'] as String? ?? '');
  }

  /// 获取 channel 最新一条消息（用于会话列表预览）
  Future<Map<String, dynamic>?> getLatestChannelMessage(
      String channelId) async {
    final db = await database;
    final results = await hydrateMessageRows(
      db,
      await db.query(
        'messages',
        columns: [messageSafeColumnsSql],
        where: 'channel_id = ?',
        whereArgs: [channelId],
        orderBy: 'created_at DESC',
        limit: 1,
      ),
    );
    return results.isEmpty ? null : results.first;
  }

  /// 获取 channel 第一条**可展示**的非系统消息（会话列表用首句作标题）。
  ///
  /// 跳过 system / permission_audit；跳过 Hub 同步的 Scope Card 等内部说明书
  /// （`metadata.ui_hidden` 或正文匹配 [SessionUtils.isHubInternalPromptArtifact]）。
  Future<Map<String, dynamic>?> getFirstChannelMessage(String channelId) async {
    final db = await database;
    final results = await hydrateMessageRows(
      db,
      await db.query(
        'messages',
        columns: [messageSafeColumnsSql],
        where: 'channel_id = ? AND message_type NOT IN (?, ?)',
        whereArgs: [channelId, 'system', 'permission_audit'],
        orderBy: 'created_at ASC, rowid ASC',
        limit: 20,
      ),
    );
    for (final row in results) {
      if (_isDisplayableSessionTitleRow(row)) return row;
    }
    return null;
  }

  bool _isDisplayableSessionTitleRow(Map<String, dynamic> row) {
    final metaRaw = row['metadata'] as String?;
    if (metaRaw != null && metaRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(metaRaw);
        if (decoded is Map &&
            decoded[ChatHistoryContent.uiHiddenMetaKey] == true) {
          return false;
        }
      } catch (_) {}
    }
    return SessionUtils.sessionTitleFromMessageRow(row) != null;
  }

  /// 每个会话最多扫描前多少条消息去找可展示的标题行（与单条
  /// [getFirstChannelMessage] 的 limit 一致）。
  static const int _kSessionTitleScanLimit = 20;

  /// 批量取多个 channel 的首条可展示非系统消息。
  ///
  /// 语义同 [getFirstChannelMessage]。
  ///
  /// **按会话分片、每片有界**：旧实现是一条 `WHERE channel_id IN (...)` 的
  /// `SELECT m.*`（无 LIMIT），把涉及会话的**全部**消息行（含完整
  /// content / metadata）搬过 platform channel 后才在 Dart 侧丢弃多余的
  /// —— 搬运量随聊天内容线性增长，是「聊天久了左滑开抽屉变卡」的主因。
  /// 这里改为每会话一条 `LIMIT [_kSessionTitleScanLimit]` 的有界查询，由
  /// [Batch] 合成**一次** platform channel 往返：既限制了数据量，也保留
  /// 了原先「避免 N×3 次串行往返」的初衷。
  Future<Map<String, Map<String, dynamic>>> getFirstMessagesByChannels(
      List<String> channelIds) async {
    if (channelIds.isEmpty) return const {};
    final db = await database;
    final batch = db.batch();
    for (final id in channelIds) {
      batch.rawQuery(
        'SELECT $messageSafeColumnsSql FROM messages '
        "WHERE channel_id = ? AND message_type NOT IN ('system', 'permission_audit') "
        'ORDER BY created_at ASC, rowid ASC LIMIT ?',
        [id, _kSessionTitleScanLimit],
      );
    }
    final out = <String, Map<String, dynamic>>{};
    for (final result in await batch.commit()) {
      if (result is! List) continue;
      final rows = await hydrateMessageRows(
        db,
        result.whereType<Map<String, dynamic>>().toList(),
      );
      for (final row in rows) {
        final cid = row['channel_id'] as String?;
        if (cid == null || out.containsKey(cid)) continue;
        if (_isDisplayableSessionTitleRow(row)) out[cid] = row;
      }
    }
    return out;
  }

  /// 批量取多个 channel 的最新一条消息，语义同 [getLatestChannelMessage]。
  ///
  /// 同样按会话有界查询 + [Batch] 合并往返：旧实现的相关子查询
  /// `m.id = (SELECT ... LIMIT 1)` 要对每个会话的每一行做一次判定并回表
  /// 读整行，SQL 侧依旧扫过全部消息。
  Future<Map<String, Map<String, dynamic>>> getLatestMessagesByChannels(
      List<String> channelIds) async {
    if (channelIds.isEmpty) return const {};
    final db = await database;
    final batch = db.batch();
    for (final id in channelIds) {
      batch.rawQuery(
        'SELECT $messageSafeColumnsSql FROM messages WHERE channel_id = ? '
        'ORDER BY created_at DESC LIMIT 1',
        [id],
      );
    }
    final out = <String, Map<String, dynamic>>{};
    for (final result in await batch.commit()) {
      if (result is! List || result.isEmpty) continue;
      final rows = await hydrateMessageRows(
        db,
        result.whereType<Map<String, dynamic>>().toList(),
      );
      if (rows.isEmpty) continue;
      final row = rows.first;
      final cid = row['channel_id'] as String?;
      if (cid != null) out[cid] = row;
    }
    return out;
  }

  /// Agent 所有 DM 会话中最新一条消息（跨会话，用于列表排序/预览）。
  Future<Map<String, dynamic>?> getLatestMessageForAgent(String agentId) async {
    final db = await database;
    final results = await db.rawQuery('''
      SELECT ${messageSafeColumns(prefix: 'm.')} FROM messages m
      INNER JOIN channels c ON m.channel_id = c.id
      INNER JOIN channel_members cm ON c.id = cm.channel_id AND cm.agent_id = ?
      WHERE c.type = 'dm'
        AND (c.source_group_channel_id IS NULL OR c.source_group_channel_id = '')
        AND (c.source_she_channel_id IS NULL OR c.source_she_channel_id = '')
      ORDER BY m.created_at DESC
      LIMIT 1
    ''', [agentId]);
    final hydrated = await hydrateMessageRows(db, results);
    return hydrated.isEmpty ? null : hydrated.first;
  }

  /// Agent 所有 DM 会话的未读总数（跨会话）。
  Future<int> getUnreadCountForAgent(String agentId) async {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT COUNT(*) as count FROM messages m
      INNER JOIN channels c ON m.channel_id = c.id
      INNER JOIN channel_members cm ON c.id = cm.channel_id AND cm.agent_id = ?
      WHERE c.type = 'dm'
        AND (c.source_group_channel_id IS NULL OR c.source_group_channel_id = '')
        AND (c.source_she_channel_id IS NULL OR c.source_she_channel_id = '')
        AND m.is_read = 0 AND m.sender_type = ?
        $_kSqlExcludeStreamingUnread
    ''', [agentId, 'agent']);
    return (result.first['count'] as int?) ?? 0;
  }

  /// Agent 其他 DM 会话（不含 [excludeChannelId]）的未读总数。
  Future<int> getUnreadCountForAgentExcludingChannel(
    String agentId,
    String excludeChannelId,
  ) async {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT COUNT(*) as count FROM messages m
      INNER JOIN channels c ON m.channel_id = c.id
      INNER JOIN channel_members cm ON c.id = cm.channel_id AND cm.agent_id = ?
      WHERE c.type = 'dm'
        AND (c.source_group_channel_id IS NULL OR c.source_group_channel_id = '')
        AND (c.source_she_channel_id IS NULL OR c.source_she_channel_id = '')
        AND m.channel_id != ?
        AND m.is_read = 0 AND m.sender_type = ?
        $_kSqlExcludeStreamingUnread
    ''', [agentId, excludeChannelId, 'agent']);
    return (result.first['count'] as int?) ?? 0;
  }

  /// 群家族其他会话（不含 [excludeChannelId]）的未读总数。
  Future<int> getUnreadCountForGroupFamilyExcludingChannel(
    String parentGroupId,
    String excludeChannelId,
  ) async {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT COUNT(*) as count FROM messages m
      INNER JOIN channels c ON m.channel_id = c.id
      WHERE c.type = 'group'
        AND (c.id = ? OR c.parent_group_id = ?)
        AND m.channel_id != ?
        AND m.is_read = 0 AND m.sender_type = ?
        $_kSqlExcludeStreamingUnread
    ''', [parentGroupId, parentGroupId, excludeChannelId, 'agent']);
    return (result.first['count'] as int?) ?? 0;
  }

  /// 群家族所有会话中最新一条消息（跨子会话，用于列表排序/预览）。
  Future<Map<String, dynamic>?> getLatestMessageForGroupFamily(
    String parentGroupId,
  ) async {
    final db = await database;
    final results = await db.rawQuery('''
      SELECT ${messageSafeColumns(prefix: 'm.')} FROM messages m
      INNER JOIN channels c ON m.channel_id = c.id
      WHERE c.type = 'group'
        AND (c.id = ? OR c.parent_group_id = ?)
      ORDER BY m.created_at DESC
      LIMIT 1
    ''', [parentGroupId, parentGroupId]);
    final hydrated = await hydrateMessageRows(db, results);
    return hydrated.isEmpty ? null : hydrated.first;
  }

  /// 一次拿多个群家族的最新一条消息（[getLatestMessageForGroupFamily] 批量版）。
  ///
  /// 先按 channel 聚合出「每个 channel 的最新一条」（SQLite 的 bare column +
  /// MAX() 语义），再在内存里按家族取最新。比每个家族查一次少 N-1 次往返。
  Future<Map<String, Map<String, dynamic>>> getLatestMessagesForGroupFamilies(
    List<String> parentGroupIds, {
    Map<String, List<String>>? sessionIdsByFamily,
  }) async {
    final families = parentGroupIds.toSet().toList();
    if (families.isEmpty) return const {};
    final byFamily = sessionIdsByFamily ?? await getGroupSessionIdsByFamilies(families);
    final allChannels = <String>{
      for (final ids in byFamily.values) ...ids,
    }.toList();
    if (allChannels.isEmpty) return const {};
    final db = await database;
    final placeholders = allChannels.map((_) => '?').join(', ');
    final results = await db.rawQuery(
      'SELECT ${messageSafeColumns(prefix: 'm.')}, MAX(m.created_at) FROM messages m '
      'WHERE m.channel_id IN ($placeholders) '
      'GROUP BY m.channel_id',
      allChannels,
    );
    final hydrated = await hydrateMessageRows(db, results);
    final latestByChannel = <String, Map<String, dynamic>>{
      for (final row in hydrated)
        if (row['channel_id'] is String) row['channel_id'] as String: row,
    };
    final out = <String, Map<String, dynamic>>{};
    for (final family in families) {
      Map<String, dynamic>? best;
      for (final channelId in byFamily[family] ?? const <String>[]) {
        final row = latestByChannel[channelId];
        if (row == null) continue;
        if (best == null ||
            _createdAtOf(row).compareTo(_createdAtOf(best)) > 0) {
          best = row;
        }
      }
      if (best != null) out[family] = best;
    }
    return out;
  }

  String _createdAtOf(Map<String, dynamic> row) =>
      (row['created_at'] as String?) ?? '';

  /// 获取 channel 未读消息数（仅统计 agent 发送的未读消息）
  Future<int> getUnreadCountByChannel(String channelId) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM messages '
      'WHERE channel_id = ? AND is_read = 0 AND sender_type = ?'
      '$_kSqlExcludeStreamingUnreadBare',
      [channelId, 'agent'],
    );
    return (result.first['count'] as int?) ?? 0;
  }

  /// 批量统计多个 channel 的未读数（单次查询）。
  ///
  /// 替代调用方逐个调用 [getUnreadCountByChannel] 的 N 次串行往返——会话列表
  /// 「更多」菜单要统计总未读，逐条查会明显卡顿。返回的 map 不含未读为 0
  /// 的 channel。
  Future<Map<String, int>> getUnreadCountsByChannels(
      List<String> channelIds) async {
    if (channelIds.isEmpty) return const {};
    final db = await database;
    final counts = <String, int>{};
    // 绑定变量数量受 SQLite 上限约束（老设备常见 999），会话数多时分片查询。
    for (var start = 0; start < channelIds.length; start += _kSqlChunkSize) {
      var end = start + _kSqlChunkSize;
      if (end > channelIds.length) end = channelIds.length;
      final chunk = channelIds.sublist(start, end);
      final rows = await db.rawQuery(
        'SELECT channel_id, COUNT(*) AS count FROM messages '
        'WHERE channel_id IN (${List.filled(chunk.length, '?').join(',')}) '
        'AND is_read = 0 AND sender_type = ?'
        '$_kSqlExcludeStreamingUnreadBare'
        ' GROUP BY channel_id',
        [...chunk, 'agent'],
      );
      for (final r in rows) {
        counts[r['channel_id'] as String] = (r['count'] as int?) ?? 0;
      }
    }
    return counts;
  }

  /// 标记 channel 所有消息为已读（默认同步上报主机，使多客户端同步后不复活未读角标）。
  Future<void> markChannelMessagesAsRead(
    String channelId, {
    bool syncToHost = true,
  }) async {
    final db = await database;
    final updated = await db.update(
      'messages',
      {'is_read': 1},
      where: 'channel_id = ? AND is_read = 0',
      whereArgs: [channelId],
    );
    await upsertChannelReadWatermark(
      channelId,
      readAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final log = PouchChatLog.bound;
    if (log != null) {
      unawaited(log.markChannelRead(channelId).catchError((Object _) {}));
    }
    if (updated > 0) {
      notifyChannelActivity(channelId);
    }
    if (syncToHost) {
      final remoteAgentId = await _resolveRemoteAgentIdForChannel(db, channelId);
      PouchTurnRelay.instance.scheduleMarkRead(
        channelId,
        agentId: remoteAgentId,
      );
    }
  }

  /// 按主机已读水位线将该频道内 `created_at <= [readAt]` 的未读消息标为已读。
  Future<void> markChannelMessagesAsReadBefore(
    String channelId,
    DateTime readAt, {
    int? readCount,
    int? messageCount,
    bool syncToHost = false,
  }) async {
    final db = await database;
    final cutoffMs = readAt.millisecondsSinceEpoch;
    if (cutoffMs <= 0) return;
    await upsertChannelReadWatermark(
      channelId,
      readAtMs: cutoffMs,
      readCount: readCount,
      messageCount: messageCount,
    );
    final cutoffIso = messageCreatedAt(readAt);
    final updated = await db.update(
      'messages',
      {'is_read': 1},
      where: 'channel_id = ? AND is_read = 0 AND created_at <= ?',
      whereArgs: [channelId, cutoffIso],
    );
    if (updated > 0) {
      notifyChannelActivity(channelId);
    }
    if (syncToHost) {
      final remoteAgentId = await _resolveRemoteAgentIdForChannel(db, channelId);
      PouchTurnRelay.instance.scheduleMarkRead(
        channelId,
        agentId: remoteAgentId,
      );
    }
  }

  /// 将指定 Agent（支持本地 agentId 或主机 remote_agent_id）名下所有 DM 会话消息置为已读。
  Future<void> markAllAgentChannelsAsRead(
    String agentId, {
    DateTime? beforeOrAt,
    bool syncToHost = true,
  }) async {
    final trimmed = agentId.trim();
    if (trimmed.isEmpty) return;
    final db = await database;

    final agentRows = await db.rawQuery(
      "SELECT id, json_extract(metadata, '\$.remote_agent_id') AS remote_id "
      'FROM agents '
      "WHERE id = ? OR json_extract(metadata, '\$.remote_agent_id') = ?",
      [trimmed, trimmed],
    );
    final localAgentIds = <String>{trimmed};
    String? remoteAgentId;
    for (final row in agentRows) {
      final id = (row['id'] as String?)?.trim() ?? '';
      final rid = (row['remote_id'] as String?)?.trim() ?? '';
      if (id.isNotEmpty) localAgentIds.add(id);
      if (rid.isNotEmpty) remoteAgentId ??= rid;
    }
    remoteAgentId ??= trimmed;

    final watermarkMs = (beforeOrAt ?? DateTime.now()).millisecondsSinceEpoch;
    for (final aid in <String>{...localAgentIds, remoteAgentId}) {
      await upsertChannelReadWatermark('__agent__$aid', readAtMs: watermarkMs);
    }

    final placeholders = List.filled(localAgentIds.length, '?').join(',');
    final channelRows = await db.rawQuery(
      'SELECT DISTINCT c.id AS channel_id '
      'FROM channels c '
      'INNER JOIN channel_members cm ON c.id = cm.channel_id '
      "WHERE c.type = 'dm' AND cm.agent_id IN ($placeholders)",
      localAgentIds.toList(),
    );
    final channelIds = <String>[
      for (final r in channelRows)
        if ((r['channel_id'] as String?)?.trim().isNotEmpty == true)
          (r['channel_id'] as String).trim(),
    ];

    var totalUpdated = 0;
    if (channelIds.isNotEmpty) {
      final cidPlaceholders = List.filled(channelIds.length, '?').join(',');
      if (beforeOrAt != null && beforeOrAt.millisecondsSinceEpoch > 0) {
        final cutoffIso = messageCreatedAt(beforeOrAt);
        totalUpdated = await db.update(
          'messages',
          {'is_read': 1},
          where:
              'channel_id IN ($cidPlaceholders) AND is_read = 0 AND created_at <= ?',
          whereArgs: [...channelIds, cutoffIso],
        );
      } else {
        totalUpdated = await db.update(
          'messages',
          {'is_read': 1},
          where: 'channel_id IN ($cidPlaceholders) AND is_read = 0',
          whereArgs: channelIds,
        );
      }
      final log = PouchChatLog.bound;
      for (final cid in channelIds) {
        await upsertChannelReadWatermark(cid, readAtMs: watermarkMs);
        if (log != null) {
          unawaited(log.markChannelRead(cid).catchError((Object _) {}));
        }
      }
    }

    if (totalUpdated > 0) {
      notifyChannelActivity(channelIds.isNotEmpty ? channelIds.first : trimmed);
    }

    if (syncToHost) {
      if (channelIds.isEmpty) {
        PouchTurnRelay.instance.scheduleMarkRead(
          '',
          agentId: remoteAgentId,
          allSessions: true,
        );
      } else {
        for (var i = 0; i < channelIds.length; i++) {
          PouchTurnRelay.instance.scheduleMarkRead(
            channelIds[i],
            agentId: remoteAgentId,
            allSessions: i == 0,
          );
        }
      }
    }
  }

  /// 单调递增更新频道的已读水位线（持久化于 `channel_digests` 表）。
  Future<void> upsertChannelReadWatermark(
    String channelId, {
    String? agentId,
    String? remoteSessionId,
    required int readAtMs,
    int? readCount,
    int? messageCount,
  }) async {
    final cid = channelId.trim();
    if (cid.isEmpty || readAtMs <= 0) return;
    try {
      final db = await database;
      final existing = await db.query(
        'channel_digests',
        columns: ['read_at_ms', 'read_count', 'message_count', 'agent_id'],
        where: 'channel_id = ?',
        whereArgs: [cid],
        limit: 1,
      );
      final prevReadAt =
          existing.isNotEmpty ? (existing.first['read_at_ms'] as int? ?? 0) : 0;
      final prevReadCount =
          existing.isNotEmpty ? (existing.first['read_count'] as int? ?? 0) : 0;
      final prevMsgCount = existing.isNotEmpty
          ? (existing.first['message_count'] as int? ?? 0)
          : 0;
      final prevAgent =
          existing.isNotEmpty ? existing.first['agent_id'] as String? : null;

      final nextReadAt = readAtMs > prevReadAt ? readAtMs : prevReadAt;
      final nextReadCount = (readCount != null && readCount > prevReadCount)
          ? readCount
          : prevReadCount;
      final nextMsgCount = (messageCount != null && messageCount > prevMsgCount)
          ? messageCount
          : prevMsgCount;
      final nowMs = DateTime.now().millisecondsSinceEpoch;

      await db.insert(
        'channel_digests',
        {
          'channel_id': cid,
          'agent_id': agentId ?? prevAgent,
          'remote_session_id': remoteSessionId,
          'message_count': nextMsgCount,
          'read_count': nextReadCount,
          'read_at_ms': nextReadAt,
          'updated_at': nowMs,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  /// 查询频道（或对应 Agent 全局）的最大已读时间戳水位线（毫秒）。
  Future<int> getChannelReadWatermarkMs(
    String channelId, {
    String? agentId,
  }) async {
    final cid = channelId.trim();
    if (cid.isEmpty) return 0;
    try {
      final db = await database;
      final bare = cid.startsWith('psess_') ? cid.substring(6) : cid;
      final psess = 'psess_$bare';
      final keys = <String>{
        cid,
        bare,
        psess,
        if (agentId != null && agentId.trim().isNotEmpty)
          '__agent__${agentId.trim()}',
      };
      final placeholders = List.filled(keys.length, '?').join(',');
      final rows = await db.rawQuery(
        'SELECT MAX(read_at_ms) AS max_read_at '
        'FROM channel_digests '
        'WHERE channel_id IN ($placeholders)',
        keys.toList(),
      );
      if (rows.isNotEmpty) {
        return (rows.first['max_read_at'] as int?) ?? 0;
      }
    } catch (_) {}
    return 0;
  }

  /// 将离线待同步的操作写入 `pending_ops` Outbox 表。
  Future<void> enqueuePendingOp({
    required String opId,
    required String kind,
    required String targetId,
    required Map<String, dynamic> payload,
  }) async {
    try {
      final db = await database;
      await db.insert(
        'pending_ops',
        {
          'op_id': opId,
          'kind': kind,
          'target_id': targetId,
          'payload': jsonEncode(payload),
          'created_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  /// 读取 `pending_ops` 表中挂起的离线操作（按创建时间升序）。
  Future<List<Map<String, dynamic>>> listPendingOps({String? kind}) async {
    try {
      final db = await database;
      return await db.query(
        'pending_ops',
        where: kind != null ? 'kind = ?' : null,
        whereArgs: kind != null ? [kind] : null,
        orderBy: 'created_at ASC',
      );
    } catch (_) {
      return const [];
    }
  }

  /// 删除已成功同步到主机的离线操作。
  Future<void> deletePendingOps(List<String> opIds) async {
    if (opIds.isEmpty) return;
    try {
      final db = await database;
      final placeholders = List.filled(opIds.length, '?').join(',');
      await db.delete(
        'pending_ops',
        where: 'op_id IN ($placeholders)',
        whereArgs: opIds,
      );
    } catch (_) {}
  }

  Future<String?> _resolveRemoteAgentIdForChannel(
    Database db,
    String channelId,
  ) async {
    try {
      final rows = await db.rawQuery(
        "SELECT COALESCE(json_extract(a.metadata, '\$.remote_agent_id'), a.id) AS remote_id "
        'FROM channel_members cm '
        'INNER JOIN agents a ON a.id = cm.agent_id '
        'WHERE cm.channel_id = ? '
        'LIMIT 1',
        [channelId],
      );
      if (rows.isNotEmpty) {
        final rid = (rows.first['remote_id'] as String?)?.trim();
        if (rid != null && rid.isNotEmpty) return rid;
      }
    } catch (_) {}
    return null;
  }
}

/// 批量加载多个 channel 的成员：单次查询覆盖全部，替代逐条 [ChannelDao
/// .getChannelMembers] 的 1+2N 次串行往返。
///
/// `channel_members` 无 type 列，用 EXISTS 判定 agent_id 是否存在于 agents
/// 表（与 getChannelMembers 一致）；顺序按 rowid，与该方法的返回顺序相同。
/// 返回的 map 不含无成员的 channel。
Future<Map<String, List<ChannelMember>>> _loadMembersByChannel(
    Database db, List<String> channelIds) async {
  if (channelIds.isEmpty) return const {};
  final rows = await db.rawQuery(
    'SELECT cm.channel_id AS channel_id, cm.agent_id AS agent_id, '
    'cm.role AS role, cm.group_bio AS group_bio, cm.joined_at AS joined_at, '
    'EXISTS(SELECT 1 FROM agents a WHERE a.id = cm.agent_id) AS is_agent '
    'FROM channel_members cm '
    'WHERE cm.channel_id IN (${List.filled(channelIds.length, '?').join(',')}) '
    'ORDER BY cm.id',
    channelIds,
  );

  final byChannel = <String, List<ChannelMember>>{};
  for (final r in rows) {
    byChannel.putIfAbsent(r['channel_id'] as String, () => []).add(
          ChannelMember(
            id: r['agent_id'] as String,
            type: (r['is_agent'] as int) == 1 ? 'agent' : 'user',
            role: r['role'] as String? ?? 'member',
            groupBio: r['group_bio'] as String?,
            joinedAt: DateTime.tryParse(r['joined_at'] as String? ?? '')
                    ?.millisecondsSinceEpoch ??
                0,
          ),
        );
  }
  return byChannel;
}

Channel _channelFromMap(Map<String, dynamic> map, List<ChannelMember> members) {
  return Channel(
    id: map['id'],
    name: map['name'],
    description: map['description'],
    type: map['type'],
    avatar: map['avatar_path'],
    members: members,
    isPrivate: map['is_private'] == 1,
    lastMessage: null,
    lastMessageTime: null,
    unreadCount: 0,
    parentGroupId: map['parent_group_id'] as String?,
    sourceGroupChannelId: map['source_group_channel_id'] as String?,
    sourceSheChannelId: map['source_she_channel_id'] as String?,
    systemPrompt: map['system_prompt'] as String?,
    maxLoopRounds: map['max_loop_rounds'] as int?,
    mentionMode: map['mention_mode'] as String?,
    // planning_mode column kept for migration compatibility but no longer used
    flowMode: (map['flow_mode'] as int?) == 1,
    enableStageGate: (map['enable_stage_gate'] as int?) == 1,
    sessionOrigin: map['session_origin'] as String?,
  );
}

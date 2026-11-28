// 储物袋目录名 → 可读标签（Agent / 群名称与头像）解析。

import '../services/local_database_service.dart';
import '../models/channel.dart';
import 'store_protocol.dart';

/// 目录名为 agent/群 id 的分区；其余分区（files/public/backups 等）不做解析，
/// 避免把用户自建目录误解析成 Agent/群。
const _labelResolvableSpaces = <String>{
  StoreSpace.workspaces,
  StoreSpace.runtime,
  StoreSpace.cognition,
  StoreSpace.memory, // legacy：cognition 别名，同样按 <agentId> 布局
  StoreSpace.artifacts, // legacy：owner 目录布局，命中不了则原样
  StoreSpace.tools, // 旧的 tools/agents/<agentId>/ 仍按智能体解析
};

/// 储物袋中 agent/群 id 目录的可读标签。
class StorageFolderLabel {
  const StorageFolderLabel({
    required this.label,
    required this.avatar,
    required this.isGroup,
    required this.resolved,
  });

  /// 未解析时的原样标签（label = 原始目录名，显示文件夹图标）。
  factory StorageFolderLabel.unresolved(String name) => StorageFolderLabel(
        label: name,
        avatar: '',
        isGroup: false,
        resolved: false,
      );

  /// 展示名；未解析时为原始目录名。
  final String label;

  /// 头像（emoji/URL/asset）；空串 = 无自定义头像（UI 用默认图标兜底）。
  final String avatar;

  /// 是否为群目录（决定无头像时的默认图标）。
  final bool isGroup;

  /// 是否已解析为真实 Agent/群。
  final bool resolved;
}

/// 把储物袋目录名解析为可读标签。
///
/// - 群：目录名就是群 id（`group_<uuid>`）。先按原名查 channel，未命中且带
///   `group_` 前缀时再剥一层。命中且 [Channel.isGroup] 才标为群，避免把 DM 误标成群。
/// - Agent：本地与远端共用 `agents` 表，[LocalDatabaseService.getAgentById] 即可。
/// - 解析失败一律返回 [StorageFolderLabel.unresolved]，不抛异常。
Future<StorageFolderLabel> resolveStorageFolderLabel(
  String space,
  String name, {
  LocalDatabaseService? db,
}) async {
  if (name.isEmpty || !_labelResolvableSpaces.contains(space)) {
    return StorageFolderLabel.unresolved(name);
  }
  final dao = db ?? LocalDatabaseService();

  try {
    final ch = await _channelByLooseId(dao, name);
    if (ch != null && ch.isGroup) {
      return StorageFolderLabel(
        label: ch.name,
        avatar: ch.avatar ?? '',
        isGroup: true,
        resolved: true,
      );
    }
  } catch (_) {
    // DB 异常不影响目录浏览，回落。
  }

  try {
    final agent = await dao.getAgentById(name);
    if (agent != null) {
      return StorageFolderLabel(
        label: agent.name,
        avatar: agent.avatar,
        isGroup: false,
        resolved: true,
      );
    }
  } catch (_) {}

  return StorageFolderLabel.unresolved(name);
}

/// 不做分区限制的目录名解析：名字命中群 / 会话 / 助手时返回可读标签。
///
/// 和 [resolveStorageFolderLabel] 的区别：这里接受会话频道（DM）和任何
/// 分区里的 id，供 v3 scope / 袋子根目录这种没有 space 语义的地方使用。
Future<StorageFolderLabel> resolveStorageNameLabel(
  String name, {
  LocalDatabaseService? db,
}) async {
  if (name.isEmpty) return StorageFolderLabel.unresolved(name);
  final dao = db ?? LocalDatabaseService();

  try {
    final ch = await _channelByLooseId(dao, name);
    final label = ch?.name.trim() ?? '';
    if (ch != null && label.isNotEmpty) {
      return StorageFolderLabel(
        label: label,
        avatar: ch.avatar ?? '',
        isGroup: ch.isGroup,
        resolved: true,
      );
    }
  } catch (_) {}

  try {
    final agent = await dao.getAgentById(name);
    final label = agent?.name.trim() ?? '';
    if (agent != null && label.isNotEmpty) {
      return StorageFolderLabel(
        label: label,
        avatar: agent.avatar,
        isGroup: false,
        resolved: true,
      );
    }
  } catch (_) {}

  return StorageFolderLabel.unresolved(name);
}

/// 按目录名/scope id 的常见写法依次试频道表：
/// 原名、去掉/补上 `group_`、去掉/补上 `psess_`。
Future<Channel?> _channelByLooseId(
  LocalDatabaseService dao,
  String name,
) async {
  final keys = <String>{name};
  if (name.startsWith('group_')) keys.add(name.substring('group_'.length));
  if (name.startsWith('psess_')) keys.add(name.substring('psess_'.length));
  keys.add('group_$name');
  keys.add('psess_$name');
  for (final key in keys) {
    if (key.isEmpty) continue;
    try {
      final ch = await dao.getChannelById(key);
      if (ch != null) return ch;
    } catch (_) {}
  }
  return null;
}

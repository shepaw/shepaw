/// 指令集条目——在对话中可复用的一项任务指令。
///
/// [ownerAgentId] 是「指定 Agent」，同时决定可见性和执行路由：
/// - 空字符串 = 公共指令，所有 Agent 都能看到和使用；
/// - 非空 = 私有指令，只有该 Agent 能看到和使用（执行也路由回它）。
class InstructionSet {
  const InstructionSet({
    required this.id,
    required this.name,
    this.description,
    required this.content,
    required this.ownerAgentId,
    this.ownerAgentName = '',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String? description;
  final String content;
  final String ownerAgentId;

  /// 指定 Agent 的显示名快照（用于 UI 展示；agent 改名后不回写）。
  /// 公共指令为空字符串。
  final String ownerAgentName;
  final int createdAt;
  final int updatedAt;

  /// 没有指定 Agent：所有 Agent 可见、可用。
  bool get isPublic => ownerAgentId.trim().isEmpty;

  /// [agentId] 能否看到并使用这条指令。
  ///
  /// 传空字符串表示「不按 Agent 过滤」（管理页 / 用户视角），此时全部可见。
  bool visibleTo(String agentId) {
    final viewer = agentId.trim();
    if (viewer.isEmpty) return true;
    return isPublic || ownerAgentId.trim() == viewer;
  }

  /// 旧的近期列表路径。已配对时权威在 `instruction:<id>`，不在这条路径上。
  String get relPath => 'sets/$id.json';

  static bool isRecordPath(String path) {
    final parts = path.split('/');
    return parts.length == 2 &&
        parts.first == 'sets' &&
        parts.last.endsWith('.json');
  }

  static String? idFromRecordPath(String path) {
    if (!isRecordPath(path)) return null;
    final leaf = path.substring(path.lastIndexOf('/') + 1);
    return leaf.substring(0, leaf.length - '.json'.length);
  }

  factory InstructionSet.fromRow(Map<String, dynamic> row) => InstructionSet(
        id: row['id'] as String,
        name: row['name'] as String,
        description: row['description'] as String?,
        content: row['content'] as String,
        ownerAgentId: row['owner_agent_id'] as String,
        ownerAgentName: (row['owner_agent_name'] as String?) ?? '',
        createdAt: (row['created_at'] as num?)?.toInt() ?? 0,
        updatedAt: (row['updated_at'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toRow() => {
        'id': id,
        'name': name,
        'description': description,
        'content': content,
        'owner_agent_id': ownerAgentId,
        'owner_agent_name': ownerAgentName,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  InstructionSet copyWith({
    String? name,
    String? description,
    String? content,
    String? ownerAgentId,
    String? ownerAgentName,
    int? updatedAt,
    bool clearDescription = false,
  }) =>
      InstructionSet(
        id: id,
        name: name ?? this.name,
        description:
            clearDescription ? null : (description ?? this.description),
        content: content ?? this.content,
        ownerAgentId: ownerAgentId ?? this.ownerAgentId,
        ownerAgentName: ownerAgentName ?? this.ownerAgentName,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
}

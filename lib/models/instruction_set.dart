import 'dart:convert';

/// 一条指令的历史版本摘要（Hub `instructions.get/history` 返回）。
class InstructionRevision {
  const InstructionRevision({
    required this.revision,
    required this.updatedAt,
    required this.updatedBy,
    required this.preview,
  });

  final int revision;
  final int updatedAt;
  final String updatedBy;
  final String preview;

  factory InstructionRevision.fromJson(Object? raw) {
    final json = raw is Map
        ? Map<String, dynamic>.from(raw)
        : const <String, dynamic>{};
    return InstructionRevision(
      revision: _intOf(json['revision']) ?? 1,
      updatedAt: _intOf(json['updated_at']) ?? 0,
      updatedBy: json['updated_by']?.toString() ?? '',
      preview: json['preview']?.toString() ??
          json['body_preview']?.toString() ??
          '',
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'revision': revision,
        'updated_at': updatedAt,
        'updated_by': updatedBy,
        'preview': preview,
      };
}

/// 指令集条目——在对话中可复用的一项任务指令。
///
/// [ownerAgentId] 仍决定可见范围（Phase 3 才拆 visibility/default_agent），
/// 但 Hub 从 v3 起会显式下发 [visibility] / [visibilityVersion]。旧 SQLite 行
/// 没有版本标记时按公共处理，避免升级后旧指令突然变成私有。
class InstructionSet {
  const InstructionSet({
    required this.id,
    required this.name,
    required this.content,
    required this.ownerAgentId,
    required this.createdAt,
    required this.updatedAt,
    this.description,
    this.ownerAgentName = '',
    this.visibilityVersion = currentVisibilityVersion,
    this.visibility,
    this.defaultAgentId = '',
    this.defaultAgentName = '',
    this.builtinId = '',
    this.pinned = false,
    this.sendOnSelect,
    this.current = 1,
    this.updatedBy = '',
    this.lastUsedAt = 0,
    this.useCount = 0,
    this.bodyPreview,
    this.revisions = const <InstructionRevision>[],
    this.pendingSync = false,
    this.pendingDelete = false,
    this.cached = false,
    this.hubId = '',
  });

  final String id;
  final String name;
  final String? description;
  final String content;
  final String ownerAgentId;
  final int createdAt;
  final int updatedAt;

  /// 指定 Agent 的显示名快照（用于 UI 展示；agent 改名后不回写）。
  final String ownerAgentName;

  /// 可见性语义版本。Hub 当前是 `3`；旧表 `2` 仍是显式可见性，`0` 按公共。
  final int visibilityVersion;

  /// Hub 下发的显式可见范围：`public` / `private`；旧记录为空。
  final String? visibility;

  /// Phase 3 预留：默认执行路由，当前只展示、不参与会话内可见性判断。
  final String defaultAgentId;
  final String defaultAgentName;

  /// 稳定内置标识，判定系统行为只认它，不认名称。
  final String builtinId;
  final bool pinned;

  /// 点选即发。null 表示跟随内置默认值（沉淀指令为 true）。
  final bool? sendOnSelect;
  final int current;
  final String updatedBy;
  final int lastUsedAt;
  final int useCount;
  final String? bodyPreview;
  final List<InstructionRevision> revisions;

  /// 离线新写等待上线同步。Hub 在线列表不合并这些旧行。
  final bool pendingSync;
  final bool pendingDelete;

  /// Hub 在线读成功后落下的 SQLite 只读缓存。
  /// 缓存行绝不当作待上送数据；离线时它提供正文与列表，避免 Pouch 镜像
  /// 不可读（StoreException）时整页空白。
  final bool cached;

  /// 离线修改已有 Hub 指令时，记住原 Hub id 以便用 `update` 精确回填。
  final String hubId;

  /// 当前代码写出的可见性版本。
  static const int currentVisibilityVersion = 3;
  static const String builtinDistillInstruction = 'distill_instruction';

  /// 这条记录是否已经带明确的可见性语义。
  bool get hasExplicitVisibility =>
      (visibility != null && visibility!.trim().isNotEmpty) ||
      visibilityVersion >= 2;

  /// 没有指定 Agent：所有 Agent 可见、可用。
  bool get isPublic {
    final explicit = visibility?.trim().toLowerCase() ?? '';
    if (explicit.isNotEmpty) return explicit != 'private';
    if (!hasExplicitVisibility) return true;
    return ownerAgentId.trim().isEmpty;
  }

  bool get isBuiltin => builtinId.trim().isNotEmpty;
  bool get isDistill => builtinId.trim() == builtinDistillInstruction;

  /// 内置沉淀指令默认点选即发；普通指令默认挂胶囊。
  bool get shouldSendOnSelect => sendOnSelect ?? isDistill;

  /// [agentId] 能否看到并使用这条指令。
  /// 传空字符串表示「不按 Agent 过滤」（管理页 / 用户视角）。
  bool visibleTo(String agentId) {
    final viewer = agentId.trim();
    if (viewer.isEmpty) return true;
    if (!hasExplicitVisibility) return true;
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

  /// Hub `instructions.list/get` 的 snake_case JSON。
  ///
  /// `list` 明确不返回 `content`：此时 [content] 为空，UI 选中后再调
  /// `instructions.get` 取正文，避免列表拉回整篇长指令。
  factory InstructionSet.fromHubJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ??
        json['record_id']?.toString() ??
        '';
    final name = json['name']?.toString() ?? '';
    final ownerId = json['owner_agent_id']?.toString() ?? '';
    final visibility = json['visibility']?.toString();
    final version = _intOf(json['visibility_version']) ??
        (visibility == null ? 0 : currentVisibilityVersion);
    final explicit = version >= 2 || (visibility?.trim().isNotEmpty ?? false);
    final builtinId = json['builtin_id']?.toString() ?? '';
    final sendRaw = json['send_on_select'];
    return InstructionSet(
      id: id,
      name: name,
      description: _clean(json['description']?.toString()),
      content: json['content']?.toString() ??
          json['content_snapshot']?.toString() ??
          '',
      ownerAgentId: explicit ? ownerId : '',
      ownerAgentName: explicit
          ? (json['owner_agent_name']?.toString() ?? '')
          : '',
      visibilityVersion: version,
      visibility: visibility,
      defaultAgentId: json['default_agent_id']?.toString() ?? '',
      defaultAgentName: json['default_agent_name']?.toString() ?? '',
      builtinId: builtinId,
      pinned: json['pinned'] == true,
      sendOnSelect: sendRaw is bool ? sendRaw : null,
      current: _intOf(json['current'] ?? json['revision']) ?? 1,
      updatedBy: json['updated_by']?.toString() ?? '',
      lastUsedAt: _intOf(json['last_used_at']) ?? 0,
      useCount: _intOf(json['use_count']) ?? 0,
      bodyPreview: _clean(json['body_preview']?.toString()),
      revisions: _revisionsFrom(json['revisions']),
      createdAt: _intOf(json['created_at']) ?? 0,
      updatedAt: _intOf(json['updated_at']) ?? 0,
      hubId: json['hub_id']?.toString() ?? '',
    );
  }

  /// SQLite 行 / 旧 Pouch record meta。新字段放在 `metadata_json` 里，
  /// 兼容旧表只有基础列的情况。
  factory InstructionSet.fromRow(Map<String, dynamic> row) {
    final extras = _metadataJson(row['metadata_json']);
    final merged = <String, dynamic>{
      ...extras,
      ...row,
      // 旧表的版本列才是权威；metadata_json 里的版本只用于补充新字段。
      if (row['visibility_version'] != null)
        'visibility_version': row['visibility_version'],
    };
    final version = _intOf(merged['visibility_version']) ?? 0;
    final visibility = merged['visibility']?.toString();
    final explicit = version >= 2 || (visibility?.trim().isNotEmpty ?? false);
    final builtinId = merged['builtin_id']?.toString() ?? '';
    final sendRaw = merged['send_on_select'];
    return InstructionSet(
      id: merged['id']?.toString() ?? '',
      name: merged['name']?.toString() ?? '',
      description: _clean(merged['description']?.toString()),
      content: merged['content']?.toString() ?? '',
      // 旧表的 owner 只是生成者，不是可见范围；丢掉它，按公共处理。
      ownerAgentId: explicit
          ? (merged['owner_agent_id']?.toString() ?? '')
          : '',
      ownerAgentName: explicit
          ? (merged['owner_agent_name']?.toString() ?? '')
          : '',
      visibilityVersion: version,
      visibility: visibility,
      defaultAgentId: merged['default_agent_id']?.toString() ?? '',
      defaultAgentName: merged['default_agent_name']?.toString() ?? '',
      builtinId: builtinId,
      pinned: merged['pinned'] == true,
      sendOnSelect: sendRaw is bool ? sendRaw : null,
      current: _intOf(merged['current']) ?? 1,
      updatedBy: merged['updated_by']?.toString() ?? '',
      lastUsedAt: _intOf(merged['last_used_at']) ?? 0,
      useCount: _intOf(merged['use_count']) ?? 0,
      bodyPreview: _clean(merged['body_preview']?.toString()),
      revisions: _revisionsFrom(merged['revisions']),
      createdAt: _intOf(merged['created_at']) ?? 0,
      updatedAt: _intOf(merged['updated_at']) ?? 0,
      pendingSync: merged['pending_sync'] == true ||
          merged['pending_sync'] == 1,
      pendingDelete: merged['pending_delete'] == true ||
          merged['pending_delete'] == 1,
      cached: merged['cached'] == true || merged['cached'] == 1,
      hubId: merged['hub_id']?.toString() ?? '',
    );
  }

  /// SQLite 列。新字段收进 `metadata_json`，避免为每个 Hub 字段改表。
  Map<String, dynamic> toRow() => <String, dynamic>{
        'id': id,
        'name': name,
        'description': description,
        'content': content,
        'owner_agent_id': ownerAgentId,
        'owner_agent_name': ownerAgentName,
        'visibility_version': visibilityVersion,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'pending_sync': pendingSync ? 1 : 0,
        'metadata_json': jsonEncode(<String, dynamic>{
          if (visibility != null) 'visibility': visibility,
          'default_agent_id': defaultAgentId,
          'default_agent_name': defaultAgentName,
          'builtin_id': builtinId,
          'pinned': pinned,
          if (sendOnSelect != null) 'send_on_select': sendOnSelect,
          'current': current,
          'updated_by': updatedBy,
          'last_used_at': lastUsedAt,
          'use_count': useCount,
          if (bodyPreview != null) 'body_preview': bodyPreview,
          'revisions': [
            for (final revision in revisions) revision.toJson(),
          ],
          'pending_delete': pendingDelete,
          'cached': cached,
          if (hubId.isNotEmpty) 'hub_id': hubId,
        }),
      };

  InstructionSet copyWith({
    String? id,
    String? name,
    String? description,
    String? content,
    String? ownerAgentId,
    String? ownerAgentName,
    int? visibilityVersion,
    String? visibility,
    String? defaultAgentId,
    String? defaultAgentName,
    String? builtinId,
    bool? pinned,
    bool? sendOnSelect,
    int? current,
    String? updatedBy,
    int? lastUsedAt,
    int? useCount,
    String? bodyPreview,
    List<InstructionRevision>? revisions,
    bool? pendingSync,
    bool? pendingDelete,
    String? hubId,
    bool? cached,
    int? updatedAt,
    bool clearDescription = false,
  }) =>
      InstructionSet(
        id: id ?? this.id,
        name: name ?? this.name,
        description:
            clearDescription ? null : (description ?? this.description),
        content: content ?? this.content,
        ownerAgentId: ownerAgentId ?? this.ownerAgentId,
        ownerAgentName: ownerAgentName ?? this.ownerAgentName,
        visibilityVersion: visibilityVersion ?? this.visibilityVersion,
        visibility: visibility ?? this.visibility,
        defaultAgentId: defaultAgentId ?? this.defaultAgentId,
        defaultAgentName: defaultAgentName ?? this.defaultAgentName,
        builtinId: builtinId ?? this.builtinId,
        pinned: pinned ?? this.pinned,
        sendOnSelect: sendOnSelect ?? this.sendOnSelect,
        current: current ?? this.current,
        updatedBy: updatedBy ?? this.updatedBy,
        lastUsedAt: lastUsedAt ?? this.lastUsedAt,
        useCount: useCount ?? this.useCount,
        bodyPreview: bodyPreview ?? this.bodyPreview,
        revisions: revisions ?? this.revisions,
        pendingSync: pendingSync ?? this.pendingSync,
        pendingDelete: pendingDelete ?? this.pendingDelete,
        hubId: hubId ?? this.hubId,
        cached: cached ?? this.cached,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  static List<InstructionRevision> _revisionsFrom(Object? raw) {
    if (raw is! List) return const <InstructionRevision>[];
    return [
      for (final entry in raw)
        if (entry is Map && entry.isNotEmpty)
          InstructionRevision.fromJson(entry),
    ];
  }

  static Map<String, dynamic> _metadataJson(Object? raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is! String || raw.isEmpty) return const <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : const <String, dynamic>{};
    } catch (_) {
      return const <String, dynamic>{};
    }
  }

  static String? _clean(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}

int? _intOf(Object? value) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

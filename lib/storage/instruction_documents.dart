import 'dart:convert';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../models/instruction_set.dart';
import 'local_store.dart';
import 'pouch_scope.dart';
import 'pouch_scope_store.dart';
import 'store_protocol.dart';

/// 主机惜宝和 App 共用的指令布局：`instruction:<id>`。
///
/// `meta.json` 放显示名，`revisions/<n>/INSTRUCTION.md` 放正文。
/// 显示名可以是中文；scope id 用 uuid，因为 scope 语法不接受中文和 `&`。
class InstructionDocuments {
  InstructionDocuments(this._store);

  final PouchScopeStore _store;
  static const _uuid = Uuid();

  static const metaFile = 'meta.json';
  static const contentFile = 'INSTRUCTION.md';

  /// 列出指令。
  ///
  /// [includeContent] 为 false 时只读 `meta.json`，不读正文；聊天输入框的
  /// 下拉只需要名称/描述，能省掉每条一次读文件。选中后再按 id 取正文。
  /// [viewerAgentId] 非空时按可见性过滤（公共 + 该 Agent 的私有）；
  /// [publicOnly] 只留公共指令（群聊菜单）。[ownerAgentId] 是精确归属过滤。
  Future<List<InstructionSet>> list({
    String? ownerAgentId,
    String? viewerAgentId,
    bool publicOnly = false,
    bool includeContent = true,
  }) async {
    final ids = await _store.scopes('instruction:');
    // 各 scope 互不依赖，并发读；否则 N 条指令就是 2N 次串行往返。
    final loaded = await Future.wait(
      ids.map((scopeId) => _readScope(scopeId, includeContent: includeContent)),
    );
    final owner = ownerAgentId?.trim() ?? '';
    final viewer = viewerAgentId?.trim() ?? '';
    final items = <InstructionSet>[];
    for (final item in loaded) {
      if (item == null) continue;
      if (owner.isNotEmpty && item.ownerAgentId != owner) continue;
      if (publicOnly && !item.isPublic) continue;
      if (!publicOnly && viewer.isNotEmpty && !item.visibleTo(viewer)) {
        continue;
      }
      items.add(item);
    }
    items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return items;
  }

  Future<InstructionSet?> getById(
    String id, {
    bool includeContent = true,
    String? viewerAgentId,
  }) async {
    final item = await _readScope(
      'instruction:${id.trim()}',
      includeContent: includeContent,
    );
    final viewer = viewerAgentId?.trim() ?? '';
    if (item == null || (viewer.isNotEmpty && !item.visibleTo(viewer))) {
      return null;
    }
    return item;
  }

  Future<InstructionSet?> getByName(
    String name, {
    bool includeContent = true,
    String? viewerAgentId,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    for (final item in await list(
      includeContent: includeContent,
      viewerAgentId: viewerAgentId,
    )) {
      if (item.name == trimmed) return item;
    }
    return null;
  }

  Future<InstructionSet> create({
    required String name,
    String? description,
    required String content,
    String ownerAgentId = '',
    String ownerAgentName = '',
    String? id,
    int? createdAt,
  }) async {
    final trimmedName = name.trim();
    final trimmedContent = content.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('instruction name cannot be empty');
    }
    if (trimmedContent.isEmpty) {
      throw ArgumentError('instruction content cannot be empty');
    }
    final existing = await getByName(trimmedName);
    if (existing != null) {
      throw StateError('instruction name taken: $trimmedName');
    }
    return _createRecord(
      name: trimmedName,
      description: _clean(description),
      content: trimmedContent,
      ownerAgentId: ownerAgentId,
      ownerAgentName: ownerAgentName,
      id: id,
      createdAt: createdAt,
    );
  }

  /// 已确认名字没被占用时落盘。批量迁移要逐条写，调用方手里已有名称表，
  /// 不能再让每条记录各扫一遍袋子。
  Future<InstructionSet> _createRecord({
    required String name,
    required String? description,
    required String content,
    required String ownerAgentId,
    required String ownerAgentName,
    String? id,
    int? createdAt,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final recordId = _usableId(id) ?? _uuid.v4();
    return _write(
      id: recordId,
      name: name,
      description: description,
      content: content,
      ownerAgentId: ownerAgentId,
      ownerAgentName: ownerAgentName,
      current: 1,
      createdAt: createdAt ?? now,
      updatedAt: now,
    );
  }

  /// 把 SQLite 里的旧行并进储物袋。同名已在、且袋子更新，则保留袋子那份。
  ///
  /// [known] 是调用方已经读到的袋子现状（按显示名索引）。批量迁移时传进来，
  /// 免得每一行都重新扫一遍袋子；新写入的记录会补进这张表。
  Future<void> reconcileFromLegacy(
    InstructionSet item, {
    Map<String, InstructionSet>? known,
  }) async {
    final byName = known ?? {for (final each in await list()) each.name: each};
    final name = item.name.trim();
    final existing = byName[name];
    if (existing == null) {
      final content = item.content.trim();
      // 旧表里名称或正文为空的坏行不值得搬；create 本来也会拒绝它们。
      if (name.isEmpty || content.isEmpty) return;
      final created = await _createRecord(
        name: name,
        description: _clean(item.description),
        content: content,
        // 旧记录没有可见性标记：owner 是生成者，搬进袋子时按公共处理。
        ownerAgentId:
            item.hasExplicitVisibility ? item.ownerAgentId : '',
        ownerAgentName:
            item.hasExplicitVisibility ? item.ownerAgentName : '',
        id: item.id,
        createdAt: item.createdAt,
      );
      byName[created.name] = created;
      return;
    }
    if (item.updatedAt <= existing.updatedAt) return;
    final updated = await update(
      id: existing.id,
      content: item.content,
      description: item.description,
      ownerAgentId: item.hasExplicitVisibility ? item.ownerAgentId : '',
      ownerAgentName:
          item.hasExplicitVisibility ? item.ownerAgentName : '',
      clearDescription: item.description == null,
    );
    byName[updated.name] = updated;
  }

  Future<InstructionSet> update({
    required String id,
    String? name,
    String? description,
    String? content,
    String? ownerAgentId,
    String? ownerAgentName,
    bool clearDescription = false,
  }) async {
    final existing = await getById(id);
    if (existing == null) {
      throw StateError('instruction not found: $id');
    }
    final nextName = (name ?? existing.name).trim();
    if (nextName.isEmpty) {
      throw ArgumentError('instruction name cannot be empty');
    }
    if (nextName != existing.name) {
      final clash = await getByName(nextName);
      if (clash != null && clash.id != id) {
        throw StateError('instruction name taken: $nextName');
      }
    }
    final nextContent = content?.trim();
    final body = (nextContent == null || nextContent.isEmpty)
        ? existing.content
        : nextContent;
    String? nextDescription = existing.description;
    if (clearDescription) {
      nextDescription = null;
    } else if (description != null) {
      nextDescription = _clean(description);
    }
    final bumped = nextContent != null &&
        nextContent.isNotEmpty &&
        nextContent != existing.content;
    final current = await _currentRevision(id);
    // 非 null 表示改可见性；空字符串就是「转为公共」，不能再当“没传”。
    final nextOwnerId =
        ownerAgentId == null ? existing.ownerAgentId : ownerAgentId.trim();
    final nextOwnerName = ownerAgentId == null
        ? existing.ownerAgentName
        : nextOwnerId == existing.ownerAgentId
            ? (ownerAgentName ?? existing.ownerAgentName)
            : (ownerAgentName ?? '');
    return _write(
      id: id,
      name: nextName,
      description: nextDescription,
      content: body,
      ownerAgentId: nextOwnerId,
      ownerAgentName: nextOwnerName,
      current: bumped ? current + 1 : current,
      createdAt: existing.createdAt,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<void> delete(String id) async {
    final scope = PouchScope.tryParse('instruction:${id.trim()}');
    if (scope == null) return;
    final current = await _currentRevision(id);
    await _deleteIfExists(scope, metaFile);
    // meta.json 一删这条记录就看不见了；历史 revision 也一起清掉，别留空壳。
    for (var revision = 1; revision <= current; revision++) {
      await _deleteIfExists(scope, 'revisions/$revision/$contentFile');
    }
  }

  Future<void> _deleteIfExists(PouchScope scope, String path) async {
    try {
      await _store.delete(scope, path);
    } on StoreException catch (error) {
      if (error.code == StoreError.notFound) return;
      rethrow;
    }
  }

  Future<InstructionSet> _write({
    required String id,
    required String name,
    required String? description,
    required String content,
    required String ownerAgentId,
    required String ownerAgentName,
    required int current,
    required int createdAt,
    required int updatedAt,
  }) async {
    final scope = PouchScope.instruction(id);
    final meta = <String, Object?>{
      'id': id,
      'name': name,
      'owner_agent_id': ownerAgentId,
      'owner_agent_name': ownerAgentName,
      // 旧版本没有这个字段，owner 只是生成者；从这里开始才表示可见范围。
      'visibility_version': InstructionSet.currentVisibilityVersion,
      'current': current,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
    if (description != null && description.isNotEmpty) {
      meta['description'] = description;
    } else {
      meta['description'] = '';
    }
    await _put(
      scope,
      'revisions/$current/$contentFile',
      Uint8List.fromList(utf8.encode(content)),
    );
    await _put(
      scope,
      metaFile,
      Uint8List.fromList(utf8.encode(jsonEncode(meta))),
    );
    return InstructionSet(
      id: id,
      name: name,
      description: _clean(description),
      content: content,
      ownerAgentId: ownerAgentId,
      ownerAgentName: ownerAgentName,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  Future<void> _put(PouchScope scope, String path, Uint8List bytes) async {
    final existing = await _store.meta(scope, path);
    await _store.write(
      scope,
      path,
      bytes,
      expectedVersion: existing?.version,
    );
  }

  Future<InstructionSet?> _readScope(
    String scopeId, {
    bool includeContent = true,
  }) async {
    final scope = PouchScope.tryParse(scopeId);
    if (scope == null || scope.kind != PouchScopeKind.instruction) return null;
    final raw = await _store.read(scope, metaFile);
    if (raw == null || raw.isEmpty) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(raw));
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    final meta = decoded.cast<String, Object?>();
    final name = (meta['name'] as String?)?.trim() ?? '';
    if (name.isEmpty) return null;
    final current = (meta['current'] as num?)?.toInt() ?? 1;
    final revision = current < 1 ? 1 : current;
    final visibilityVersion =
        (meta['visibility_version'] as num?)?.toInt() ?? 0;
    final explicit =
        visibilityVersion >= InstructionSet.currentVisibilityVersion;
    var content = '';
    if (includeContent) {
      final body = await _store.read(scope, 'revisions/$revision/$contentFile');
      content = body == null ? '' : utf8.decode(body).trim();
    }
    return InstructionSet(
      id: (meta['id'] as String?)?.trim().isNotEmpty == true
          ? (meta['id'] as String).trim()
          : scope.ownerId,
      name: name,
      description: _clean(meta['description'] as String?),
      content: content,
      // 旧记录没有可见性标记：owner 是当时的生成者，按公共处理。
      ownerAgentId:
          explicit ? ((meta['owner_agent_id'] as String?)?.trim() ?? '') : '',
      ownerAgentName:
          explicit ? ((meta['owner_agent_name'] as String?) ?? '') : '',
      visibilityVersion: visibilityVersion,
      createdAt: (meta['created_at'] as num?)?.toInt() ?? 0,
      updatedAt: (meta['updated_at'] as num?)?.toInt() ?? 0,
    );
  }

  Future<int> _currentRevision(String id) async {
    final scope = PouchScope.tryParse('instruction:$id');
    if (scope == null) return 1;
    final raw = await _store.read(scope, metaFile);
    if (raw == null) return 1;
    try {
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is Map) {
        final current = (decoded['current'] as num?)?.toInt() ?? 1;
        return current < 1 ? 1 : current;
      }
    } catch (_) {}
    return 1;
  }

  String? _usableId(String? id) {
    final trimmed = id?.trim() ?? '';
    if (trimmed.isEmpty || !isValidPouchScopeId(trimmed)) return null;
    return trimmed;
  }

  String? _clean(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}

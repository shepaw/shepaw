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

  Future<List<InstructionSet>> list({String? ownerAgentId}) async {
    final ids = await _store.scopes('instruction:');
    final items = <InstructionSet>[];
    for (final scopeId in ids) {
      final item = await _readScope(scopeId);
      if (item == null) continue;
      if (ownerAgentId != null &&
          ownerAgentId.isNotEmpty &&
          item.ownerAgentId != ownerAgentId) {
        continue;
      }
      items.add(item);
    }
    items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return items;
  }

  Future<InstructionSet?> getById(String id) =>
      _readScope('instruction:${id.trim()}');

  Future<InstructionSet?> getByName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    for (final item in await list()) {
      if (item.name == trimmed) return item;
    }
    return null;
  }

  Future<InstructionSet> create({
    required String name,
    String? description,
    required String content,
    required String ownerAgentId,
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
        ownerAgentId: item.ownerAgentId,
        ownerAgentName: item.ownerAgentName,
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
      ownerAgentId: item.ownerAgentId,
      ownerAgentName: item.ownerAgentName,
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
    return _write(
      id: id,
      name: nextName,
      description: nextDescription,
      content: body,
      ownerAgentId: (ownerAgentId == null || ownerAgentId.trim().isEmpty)
          ? existing.ownerAgentId
          : ownerAgentId.trim(),
      ownerAgentName: ownerAgentId == null
          ? existing.ownerAgentName
          : (ownerAgentName ?? existing.ownerAgentName),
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

  Future<InstructionSet?> _readScope(String scopeId) async {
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
    final body = await _store.read(scope, 'revisions/$revision/$contentFile');
    final content = body == null ? '' : utf8.decode(body).trim();
    return InstructionSet(
      id: (meta['id'] as String?)?.trim().isNotEmpty == true
          ? (meta['id'] as String).trim()
          : scope.ownerId,
      name: name,
      description: _clean(meta['description'] as String?),
      content: content,
      ownerAgentId: (meta['owner_agent_id'] as String?)?.trim() ?? '',
      ownerAgentName: (meta['owner_agent_name'] as String?) ?? '',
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

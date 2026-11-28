import 'dart:convert';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../models/instruction_set.dart';
import 'pouch_scope.dart';
import 'pouch_scope_store.dart';
import 'store_protocol.dart';

/// 主机惜宝和 App 共用的 Pouch v4 指令布局（ADR-3 / ADR-5）：
///
/// 收口到第一方系统应用 `app:com.shepaw.instruction`：
/// - 元数据与当前快照：`records(collection = "instructions", record_id = <id>)`
///   （带二级索引字段 `name`，1 次 RPC 列出全部指令）；
/// - 历史修订正文：`data/instructions/<id>/revisions/<n>/INSTRUCTION.md`。
class InstructionDocuments {
  InstructionDocuments(this._store);

  final PouchScopeStore _store;
  static const _uuid = Uuid();

  static const collection = 'instructions';
  static const contentFile = 'INSTRUCTION.md';

  static String revisionPath(String id, int revision) =>
      'data/instructions/$id/revisions/$revision/$contentFile';

  /// 列出指令。
  Future<List<InstructionSet>> list({
    String? ownerAgentId,
    String? viewerAgentId,
    bool publicOnly = false,
    bool includeContent = true,
  }) async {
    final records = <PouchRecord>[];
    String? cursor;
    do {
      final page = await _store.recordQuery(
        PouchScope.instructionApp,
        collection,
        limit: 200,
        cursor: cursor,
      );
      records.addAll(page.records);
      cursor = page.nextCursor;
    } while (cursor != null && cursor.isNotEmpty);

    final loaded = await Future.wait(
      records.map((r) => _fromRecord(r, includeContent: includeContent)),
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
    final trimmed = id.trim();
    if (trimmed.isEmpty) return null;
    final rec = await _store.recordGet(
      PouchScope.instructionApp,
      collection,
      trimmed,
    );
    if (rec == null) return null;
    final item = await _fromRecord(rec, includeContent: includeContent);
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
    final page = await _store.recordQuery(
      PouchScope.instructionApp,
      collection,
      fieldFilters: <PouchFieldFilter>[
        PouchFieldFilter.eqText('name', trimmed),
      ],
      limit: 10,
    );
    final viewer = viewerAgentId?.trim() ?? '';
    for (final rec in page.records) {
      final item = await _fromRecord(rec, includeContent: includeContent);
      if (item == null || item.name != trimmed) continue;
      if (viewer.isNotEmpty && !item.visibleTo(viewer)) continue;
      return item;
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
      expectedVersion: 0,
    );
  }

  Future<void> reconcileFromLegacy(
    InstructionSet item, {
    Map<String, InstructionSet>? known,
  }) async {
    final byName = known ?? {for (final each in await list()) each.name: each};
    final name = item.name.trim();
    final existing = byName[name];
    if (existing == null) {
      final content = item.content.trim();
      if (name.isEmpty || content.isEmpty) return;
      final created = await _createRecord(
        name: name,
        description: _clean(item.description),
        content: content,
        ownerAgentId: item.hasExplicitVisibility ? item.ownerAgentId : '',
        ownerAgentName: item.hasExplicitVisibility ? item.ownerAgentName : '',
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
      ownerAgentName: item.hasExplicitVisibility ? item.ownerAgentName : '',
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
    final rec = await _store.recordGet(
      PouchScope.instructionApp,
      collection,
      id.trim(),
    );
    final existing =
        rec == null ? null : await _fromRecord(rec, includeContent: true);
    if (rec == null || existing == null) {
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
    final current = _revisionOfRecord(rec);
    final nextOwnerId =
        ownerAgentId == null ? existing.ownerAgentId : ownerAgentId.trim();
    final nextOwnerName = ownerAgentId == null
        ? existing.ownerAgentName
        : nextOwnerId == existing.ownerAgentId
            ? (ownerAgentName ?? existing.ownerAgentName)
            : (ownerAgentName ?? '');
    return _write(
      id: existing.id,
      name: nextName,
      description: nextDescription,
      content: body,
      ownerAgentId: nextOwnerId,
      ownerAgentName: nextOwnerName,
      current: bumped ? current + 1 : current,
      createdAt: existing.createdAt,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      expectedVersion: rec.version,
    );
  }

  Future<void> delete(String id) async {
    final trimmed = id.trim();
    if (trimmed.isEmpty) return;
    final rec = await _store.recordGet(
      PouchScope.instructionApp,
      collection,
      trimmed,
    );
    final current = rec == null ? 0 : _revisionOfRecord(rec);
    try {
      await _store.recordDelete(
        PouchScope.instructionApp,
        collection,
        trimmed,
      );
    } on StoreException catch (error) {
      if (error.code != StoreError.notFound) rethrow;
    }
    for (var revision = 1; revision <= current; revision++) {
      await _deleteIfExists(
        PouchScope.instructionApp,
        revisionPath(trimmed, revision),
      );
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
    required int expectedVersion,
  }) async {
    final meta = <String, Object?>{
      'id': id,
      'name': name,
      'owner_agent_id': ownerAgentId,
      'owner_agent_name': ownerAgentName,
      'visibility_version': InstructionSet.currentVisibilityVersion,
      'current': current,
      'created_at': createdAt,
      'updated_at': updatedAt,
      'description': description ?? '',
    };
    final revPath = revisionPath(id, current);
    final existingRev = await _store.meta(PouchScope.instructionApp, revPath);
    await _store.write(
      PouchScope.instructionApp,
      revPath,
      Uint8List.fromList(utf8.encode(content)),
      expectedVersion: existingRev?.version ?? 0,
    );
    await _store.recordPut(
      PouchScope.instructionApp,
      collection,
      id,
      meta,
      expectedVersion: expectedVersion,
      status: ownerAgentId.isEmpty ? 'public' : 'private',
      title: name,
      sortKey: updatedAt,
      indexedFields: <PouchRecordField>[
        PouchRecordField.text('name', name),
        if (ownerAgentId.isNotEmpty)
          PouchRecordField.text('owner_agent_id', ownerAgentId),
      ],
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

  Future<InstructionSet?> _fromRecord(
    PouchRecord rec, {
    bool includeContent = true,
  }) async {
    final meta = rec.bodyMap;
    if (meta == null) return null;
    final name = (meta['name'] as String?)?.trim() ?? rec.title.trim();
    if (name.isEmpty) return null;
    final id = (meta['id'] as String?)?.trim().isNotEmpty == true
        ? (meta['id'] as String).trim()
        : rec.recordId;
    final revision = _revisionOfRecord(rec);
    final visibilityVersion =
        (meta['visibility_version'] as num?)?.toInt() ?? 0;
    final explicit =
        visibilityVersion >= InstructionSet.currentVisibilityVersion;
    var content = '';
    if (includeContent) {
      final body = await _store.read(
        PouchScope.instructionApp,
        revisionPath(id, revision),
      );
      content = body == null ? '' : utf8.decode(body).trim();
    }
    return InstructionSet(
      id: id,
      name: name,
      description: _clean(meta['description'] as String?),
      content: content,
      ownerAgentId:
          explicit ? ((meta['owner_agent_id'] as String?)?.trim() ?? '') : '',
      ownerAgentName:
          explicit ? ((meta['owner_agent_name'] as String?) ?? '') : '',
      visibilityVersion: visibilityVersion,
      createdAt: (meta['created_at'] as num?)?.toInt() ?? rec.createdMs,
      updatedAt: (meta['updated_at'] as num?)?.toInt() ?? rec.updatedMs,
    );
  }

  int _revisionOfRecord(PouchRecord rec) {
    final raw = (rec.bodyMap?['current'] as num?)?.toInt() ?? 1;
    return raw < 1 ? 1 : raw;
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

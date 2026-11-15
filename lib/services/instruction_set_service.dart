import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/instruction_set.dart';
import '../storage/instruction_documents.dart';
import '../storage/local_store.dart';
import '../storage/store_service.dart';
import 'local_database_service.dart';
import 'she_service.dart';

/// 指令集业务服务：管理可复用的任务指令。
///
/// [InstructionSet.ownerAgentId] 为空表示公共指令，所有 Agent 可见可用；
/// 非空表示私有，只有该 Agent 能看到和使用，执行也路由回它。
/// 已配对主机时，权威在储物袋 `instruction:<id>`，和主机惜宝的
/// `instructions save` 是同一份；没配对时仍落在 `shepaw.db` 的
/// `instruction_sets` 表。
///
/// 使用单例模式，与项目其他服务保持一致。
class InstructionSetService {
  InstructionSetService._();
  static final InstructionSetService instance = InstructionSetService._();

  static const String table = 'instruction_sets';

  /// 内置系统指令：首次访问时自动播种，无需用户手动创建。
  /// 它不指定 Agent（公共），任何 Agent 都能看到和使用。
  static const String systemInstructionName = '沉淀指令';
  static const String systemInstructionContent =
      '将最近的任务总结为一个指令，方便下次唤醒你完成相同任务时，你能够直接理解';

  final LocalDatabaseService _db = LocalDatabaseService();
  static const Uuid _uuid = Uuid();

  /// 旧 SQLite → 储物袋的一次性迁移已完成（本进程内同一袋子只扫一遍）。
  ///
  /// 每次列表都全量对一遍旧表，是输入框下拉卡顿的主要来源之一。
  bool _legacyMigrationDone = false;
  String? _legacyMigrationPouchId;

  /// 列出指令（更新时间倒序）。
  ///
  /// - [ownerAgentId] 精确过滤某个指定 Agent（空不参与过滤）；
  /// - [viewerAgentId] 按可见性过滤：公共 + 该 Agent 的私有；
  /// - [publicOnly] 只留公共指令（群聊菜单）；
  /// - [includeContent] 为 false 时只读 meta，聊天下拉用。
  ///
  /// 每次读取都会确保内置系统指令存在（幂等）。
  Future<List<InstructionSet>> list({
    String? ownerAgentId,
    String? viewerAgentId,
    bool publicOnly = false,
    bool includeContent = true,
  }) async {
    final docs = await _documents();
    if (docs == null) {
      await seedSystemInstructions();
      return _filter(
        await _db.queryAllInstructionSets(ownerAgentId: ownerAgentId),
        viewerAgentId: viewerAgentId,
        publicOnly: publicOnly,
      );
    }
    try {
      // 换了袋子（登录/配对变化）要重新播种、迁移一次。
      String? pouchId;
      try {
        pouchId = await StoreService.instance.currentPouchId();
      } catch (_) {}
      final migrationDone = _legacyMigrationDone &&
          (pouchId == null ||
              pouchId.isEmpty ||
              _legacyMigrationPouchId == pouchId);
      List<InstructionSet> remote;
      if (migrationDone) {
        remote = _filter(
          await docs.list(includeContent: includeContent),
          ownerAgentId: ownerAgentId,
          viewerAgentId: viewerAgentId,
          publicOnly: publicOnly,
        );
      } else {
        final migrated =
            await _migrateSqlite(docs, includeContent: includeContent);
        if (migrated != null) {
          _legacyMigrationDone = true;
          _legacyMigrationPouchId = pouchId;
          remote = _filter(
            migrated,
            ownerAgentId: ownerAgentId,
            viewerAgentId: viewerAgentId,
            publicOnly: publicOnly,
          );
        } else {
          remote = _filter(
            await docs.list(includeContent: includeContent),
            ownerAgentId: ownerAgentId,
            viewerAgentId: viewerAgentId,
            publicOnly: publicOnly,
          );
        }
      }
      final names = remote.map((item) => item.name).toSet();
      final local = await _db.queryAllInstructionSets(ownerAgentId: ownerAgentId);
      final merged = [
        ...remote,
        ..._filter(
          local.where((item) => !names.contains(item.name)).toList(),
          viewerAgentId: viewerAgentId,
          publicOnly: publicOnly,
        ),
      ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return merged.map(_normalizeSystemVisibility).toList();
    } on StoreException {
      await seedSystemInstructions();
      return _filter(
        await _db.queryAllInstructionSets(ownerAgentId: ownerAgentId),
        viewerAgentId: viewerAgentId,
        publicOnly: publicOnly,
      ).map(_normalizeSystemVisibility).toList();
    }
  }

  /// 只读 meta 的列表，供聊天输入框下拉用；选中后再按 id 取正文。
  Future<List<InstructionSet>> listSummaries({
    String? viewerAgentId,
    bool publicOnly = false,
  }) =>
      list(
        viewerAgentId: viewerAgentId,
        publicOnly: publicOnly,
        includeContent: false,
      );

  List<InstructionSet> _filter(
    List<InstructionSet> items, {
    String? ownerAgentId,
    String? viewerAgentId,
    bool publicOnly = false,
  }) {
    final owner = ownerAgentId?.trim() ?? '';
    final viewer = viewerAgentId?.trim() ?? '';
    final normalized = items.map(_normalizeSystemVisibility).toList();
    return [
      for (final item in normalized)
        if ((owner.isEmpty || item.ownerAgentId == owner) &&
            (!publicOnly || item.isPublic) &&
            (publicOnly || viewer.isEmpty || item.visibleTo(viewer)))
          item,
    ];
  }

  /// 早期版本把内置「沉淀指令」记在惜宝名下；它本来就该对所有 Agent 可见。
  ///
  /// 只在读取时归一，不写回袋子：用户如果把这条指令改成指定别的 Agent，
  /// 按用户的选择显示。
  InstructionSet _normalizeSystemVisibility(InstructionSet item) {
    if (!isSystemInstruction(item)) return item;
    if (item.ownerAgentId != SheService.sheId) return item;
    return item.copyWith(ownerAgentId: '', ownerAgentName: '');
  }

  /// 播种内置系统指令（幂等：按名称查询，不存在才创建）。
  ///
  /// 系统指令是公共的（不指定 Agent），任何 Agent 都能看到和使用。
  /// 播种失败（如数据库尚未就绪）不阻塞列表读取。
  Future<void> seedSystemInstructions() async {
    try {
      final existing =
          await _db.queryInstructionSetByName(systemInstructionName);
      if (existing != null) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.upsertInstructionSet(
        InstructionSet(
          id: _uuid.v4(),
          name: systemInstructionName,
          content: systemInstructionContent,
          ownerAgentId: '',
          ownerAgentName: '',
          createdAt: now,
          updatedAt: now,
        ).toRow(),
      );
    } catch (_) {
      // 播种失败不阻塞指令集列表。
    }
  }

  /// 是否内置系统指令「沉淀指令」。
  ///
  /// 它的执行产出本身就是一条指令（落到指令集），
  /// 因此执行时不建玉简跟踪，消息也指向指令集。
  static bool isSystemInstruction(InstructionSet item) =>
      item.name == systemInstructionName;

  /// 内置「沉淀指令」执行时下发给 agent 的正文：结果落在指令集。
  static String systemInstructionRunPrompt(String content) =>
      '这次执行的结果记在指令集：把要沉淀的内容总结成一条指令，'
      '用 shepaw instructions save 保存，不要新建玉简。\n$content';

  /// 执行一条指令时真正下发的正文。
  ///
  /// 内置「沉淀指令」要包一层提示词，结果才落在指令集；其余指令直接用正文。
  /// 指令集页的「运行」和输入框的指令选择都必须走这里，否则两处行为不一。
  static String runPromptFor(InstructionSet item) => isSystemInstruction(item)
      ? systemInstructionRunPrompt(item.content)
      : item.content;

  /// 按主键查询。
  ///
  /// [viewerAgentId] 非空时按可见性校验：别的 Agent 的私有指令等同于不存在。
  Future<InstructionSet?> getById(
    String id, {
    String? viewerAgentId,
    bool includeContent = true,
  }) async {
    final docs = await _documents();
    if (docs == null) {
      final row = await _db.queryInstructionSetById(id);
      return _visible(row, viewerAgentId);
    }
    try {
      final found = await docs.getById(
        id,
        viewerAgentId: viewerAgentId,
        includeContent: includeContent,
      );
      if (found != null) return _normalizeSystemVisibility(found);
      if (viewerAgentId != null && viewerAgentId.trim().isNotEmpty) return null;
      final legacy = await _db.queryInstructionSetById(id);
      if (legacy == null) return null;
      await docs.reconcileFromLegacy(legacy);
      final migrated = await docs.getByName(
        legacy.name,
        viewerAgentId: viewerAgentId,
        includeContent: includeContent,
      );
      return _normalizeSystemVisibility(migrated ?? legacy);
    } on StoreException {
      return _visible(await _db.queryInstructionSetById(id), viewerAgentId);
    }
  }

  /// 按唯一名称查询。
  ///
  /// [viewerAgentId] 非空时按可见性过滤；看不到的指令按“不存在”处理。
  Future<InstructionSet?> getByName(
    String name, {
    String? viewerAgentId,
    bool includeContent = true,
  }) async {
    final docs = await _documents();
    if (docs == null) {
      return _visible(await _db.queryInstructionSetByName(name), viewerAgentId);
    }
    try {
      final found = await docs.getByName(
        name,
        viewerAgentId: viewerAgentId,
        includeContent: includeContent,
      );
      if (found != null) return _normalizeSystemVisibility(found);
      if (viewerAgentId != null && viewerAgentId.trim().isNotEmpty) return null;
      final legacy = await _db.queryInstructionSetByName(name);
      if (legacy == null) return null;
      await docs.reconcileFromLegacy(legacy);
      final migrated = await docs.getByName(
        name,
        viewerAgentId: viewerAgentId,
        includeContent: includeContent,
      );
      return _normalizeSystemVisibility(migrated ?? legacy);
    } on StoreException {
      return _visible(await _db.queryInstructionSetByName(name), viewerAgentId);
    }
  }

  InstructionSet? _visible(InstructionSet? item, String? viewerAgentId) {
    if (item == null) return null;
    final viewer = viewerAgentId?.trim() ?? '';
    if (viewer.isNotEmpty && !item.visibleTo(viewer)) return null;
    return _normalizeSystemVisibility(item);
  }

  /// 新建指令。name 已存在时抛 [InstructionSetNameTaken]（CLI 应引导更新）。
  Future<InstructionSet> create({
    required String name,
    String? description,
    required String content,
    String ownerAgentId = '',
    String ownerAgentName = '',
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('instruction name cannot be empty');
    }
    if (content.trim().isEmpty) {
      throw ArgumentError('instruction content cannot be empty');
    }
    final docs = await _documents();
    if (docs != null) {
      try {
        if (await docs.getByName(trimmedName) != null) {
          throw InstructionSetNameTaken(trimmedName);
        }
        return await docs.create(
          name: trimmedName,
          description: description,
          content: content,
          ownerAgentId: ownerAgentId,
          ownerAgentName: ownerAgentName,
        );
      } on StateError catch (error) {
        if (error.toString().contains('name taken')) {
          throw InstructionSetNameTaken(trimmedName);
        }
        rethrow;
      } on StoreException {
        // 袋子写不进去时先落 SQLite，下次列表再并进去。
      }
    }

    final existing = await _db.queryInstructionSetByName(trimmedName);
    if (existing != null) {
      throw InstructionSetNameTaken(trimmedName);
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final entry = InstructionSet(
      id: _uuid.v4(),
      name: trimmedName,
      description: _clean(description),
      content: content.trim(),
      ownerAgentId: ownerAgentId,
      ownerAgentName: ownerAgentName,
      createdAt: now,
      updatedAt: now,
    );
    await _db.upsertInstructionSet(entry.toRow());
    return entry;
  }

  /// 更新已有指令（描述传空字符串可清空）。
  ///
  /// [ownerAgentId] 传 null 保持原可见性；传空字符串转为公共；传 Agent id
  /// 转为只有该 Agent 可见。改指定 Agent 时一并写入 [ownerAgentName]。
  Future<InstructionSet> update({
    required String id,
    String? name,
    String? description,
    String? content,
    String? ownerAgentId,
    String? ownerAgentName,
  }) async {
    final docs = await _documents();
    final existing = docs != null
        ? await getById(id)
        : await _db.queryInstructionSetById(id);
    if (existing == null) {
      throw StateError('instruction not found: $id');
    }
    if (docs != null) {
      final newName = (name ?? existing.name).trim();
      if (newName.isEmpty) {
        throw ArgumentError('instruction name cannot be empty');
      }
      final clearDescription =
          description != null && _clean(description) == null;
      try {
        if (newName != existing.name) {
          final clash = await docs.getByName(newName);
          if (clash != null && clash.id != id) {
            throw InstructionSetNameTaken(newName);
          }
        }
        return await docs.update(
          id: id,
          name: name,
          description: description,
          content: content,
          ownerAgentId: ownerAgentId,
          ownerAgentName: ownerAgentName,
          clearDescription: clearDescription,
        );
      } on StoreException {
        // 袋子写不进去时改 SQLite，下次列表按更新时间并回去。
      }
    }

    final newName = (name ?? existing.name).trim();
    if (newName.isEmpty) {
      throw ArgumentError('instruction name cannot be empty');
    }
    // 重名检查（排除自身）
    if (newName != existing.name) {
      final clash = await _db.queryInstructionSetByName(newName);
      if (clash != null && clash.id != id) {
        throw InstructionSetNameTaken(newName);
      }
    }

    // 描述：传空字符串表示清空；传 null 表示保持原值。
    String? newDescription;
    var clearDescription = false;
    if (description != null) {
      newDescription = _clean(description);
      clearDescription = newDescription == null;
    } else {
      newDescription = existing.description;
    }

    // 非 null 即改可见性；空字符串表示转公共，不能当成“没传”。
    final nextOwnerId =
        ownerAgentId == null ? existing.ownerAgentId : ownerAgentId.trim();
    final nextOwnerName = ownerAgentId == null
        ? existing.ownerAgentName
        : nextOwnerId == existing.ownerAgentId
            ? (ownerAgentName ?? existing.ownerAgentName)
            : (ownerAgentName ?? '');
    final updated = existing.copyWith(
      name: newName,
      description: newDescription,
      clearDescription: clearDescription,
      content: content?.trim(),
      ownerAgentId: nextOwnerId,
      ownerAgentName: nextOwnerName,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _db.upsertInstructionSet(updated.toRow());
    return updated;
  }

  /// 删除指令。
  Future<void> delete(String id) async {
    final docs = await _documents();
    if (docs != null) await docs.delete(id);
    await _db.deleteInstructionSet(id);
  }

  Future<InstructionDocuments?> _documents() async {
    final store = await StoreService.instance.scopeStoreOrNull();
    if (store == null) return null;
    return InstructionDocuments(store);
  }

  /// 把还只在 SQLite 里的旧指令抄进储物袋，返回袋子现状。
  ///
  /// 只在进程内第一次列表时扫一遍袋子：逐条迁移共用这张名称表，不让每条
  /// 记录各扫一遍；返回整份远程列表，调用方也不用再读第二次。
  /// 读不到袋子时返回 null，由调用方走普通列表路径。
  Future<List<InstructionSet>?> _migrateSqlite(
    InstructionDocuments docs, {
    required bool includeContent,
  }) async {
    final known = <String, InstructionSet>{};
    try {
      for (final item in await docs.list(includeContent: includeContent)) {
        known[item.name] = item;
      }
    } catch (_) {
      return null;
    }
    final List<InstructionSet> rows;
    try {
      rows = await _db.queryAllInstructionSets();
    } catch (_) {
      return known.values.toList();
    }
    for (final row in rows) {
      try {
        await docs.reconcileFromLegacy(row, known: known);
      } catch (_) {
        // 这一条没写进袋子，列表仍会带上 SQLite 里的原文。
      }
    }
    await _seedPouch(docs, known);
    return known.values.toList();
  }

  Future<void> _seedPouch(
    InstructionDocuments docs,
    Map<String, InstructionSet> known,
  ) async {
    try {
      if (known.containsKey(systemInstructionName)) return;
      final created = await docs.create(
        name: systemInstructionName,
        content: systemInstructionContent,
      );
      known[created.name] = created;
    } catch (_) {
      // 播种失败不阻塞指令集列表。
    }
  }

  /// 测试用：新的内存袋子要重新走一次旧数据迁移与内置指令播种。
  @visibleForTesting
  void debugResetLegacyMigration() {
    _legacyMigrationDone = false;
    _legacyMigrationPouchId = null;
  }

  String? _clean(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}

/// name 已被占用（新建时撞名）。
class InstructionSetNameTaken implements Exception {
  InstructionSetNameTaken(this.name);
  final String name;
  @override
  String toString() => 'An instruction named "$name" already exists. '
      'Use update to modify it, or pick another name.';
}

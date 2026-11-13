import 'package:uuid/uuid.dart';

import '../models/instruction_set.dart';
import '../storage/instruction_documents.dart';
import '../storage/local_store.dart';
import '../storage/store_service.dart';
import 'local_database_service.dart';
import 'she_service.dart';

/// 指令集业务服务：管理可复用的任务指令。
///
/// 每个指令记录生成它的 agent（[InstructionSet.ownerAgentId]），
/// 执行时自动路由回该 agent。已配对主机时，权威在储物袋
/// `instruction:<id>`，和主机惜宝的 `instructions save` 是同一份；
/// 没配对时仍落在 `shepaw.db` 的 `instruction_sets` 表。
///
/// 使用单例模式，与项目其他服务保持一致。
class InstructionSetService {
  InstructionSetService._();
  static final InstructionSetService instance = InstructionSetService._();

  static const String table = 'instruction_sets';

  /// 内置系统指令：首次访问时自动播种，无需用户手动创建。
  static const String systemInstructionName = '沉淀指令';
  static const String systemInstructionContent =
      '将最近的任务总结为一个指令，方便下次唤醒你完成相同任务时，你能够直接理解';

  final LocalDatabaseService _db = LocalDatabaseService();
  static const Uuid _uuid = Uuid();

  /// 列出全部指令，可按 owner 过滤（更新时间倒序）。
  /// 每次读取都会确保内置系统指令存在（幂等）。
  Future<List<InstructionSet>> list({String? ownerAgentId}) async {
    final docs = await _documents();
    if (docs == null) {
      await seedSystemInstructions();
      return _db.queryAllInstructionSets(ownerAgentId: ownerAgentId);
    }
    try {
      final known = await _migrateSqlite(docs);
      await _seedPouch(docs, known);
      final remote = await docs.list(ownerAgentId: ownerAgentId);
      final names = remote.map((item) => item.name).toSet();
      final local =
          await _db.queryAllInstructionSets(ownerAgentId: ownerAgentId);
      final merged = [
        ...remote,
        ...local.where((item) => !names.contains(item.name)),
      ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return merged;
    } on StoreException {
      await seedSystemInstructions();
      return _db.queryAllInstructionSets(ownerAgentId: ownerAgentId);
    }
  }

  /// 播种内置系统指令（幂等：按名称查询，不存在才创建）。
  ///
  /// 系统指令归属 She：从指令集执行时会路由到 She 的会话并预填内容。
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
          ownerAgentId: SheService.sheId,
          ownerAgentName: SheService.sheName,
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
  Future<InstructionSet?> getById(String id) async {
    final docs = await _documents();
    if (docs == null) return _db.queryInstructionSetById(id);
    try {
      final found = await docs.getById(id);
      if (found != null) return found;
      final legacy = await _db.queryInstructionSetById(id);
      if (legacy == null) return null;
      await docs.reconcileFromLegacy(legacy);
      return await docs.getByName(legacy.name) ?? legacy;
    } on StoreException {
      return _db.queryInstructionSetById(id);
    }
  }

  /// 按唯一名称查询。
  Future<InstructionSet?> getByName(String name) async {
    final docs = await _documents();
    if (docs == null) return _db.queryInstructionSetByName(name);
    try {
      final found = await docs.getByName(name);
      if (found != null) return found;
      final legacy = await _db.queryInstructionSetByName(name);
      if (legacy == null) return null;
      await docs.reconcileFromLegacy(legacy);
      return await docs.getByName(name) ?? legacy;
    } on StoreException {
      return _db.queryInstructionSetByName(name);
    }
  }

  /// 新建指令。name 已存在时抛 [InstructionSetNameTaken]（CLI 应引导更新）。
  Future<InstructionSet> create({
    required String name,
    String? description,
    required String content,
    required String ownerAgentId,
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
  /// [ownerAgentId] 非空时改所属 Agent，并一并写入 [ownerAgentName]。
  /// 不传则保持原所属人。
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

    final nextOwnerId = (ownerAgentId == null || ownerAgentId.trim().isEmpty)
        ? existing.ownerAgentId
        : ownerAgentId.trim();
    final nextOwnerName = ownerAgentId == null
        ? existing.ownerAgentName
        : (ownerAgentName ?? existing.ownerAgentName);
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

  /// 把还只在 SQLite 里的旧指令抄进储物袋，返回袋子现状（按显示名索引）。
  ///
  /// 只在开头扫一遍袋子：逐条迁移时共用这张表，不再让每条记录各扫一遍。
  Future<Map<String, InstructionSet>> _migrateSqlite(
      InstructionDocuments docs) async {
    final List<InstructionSet> rows;
    try {
      rows = await _db.queryAllInstructionSets();
    } catch (_) {
      return const <String, InstructionSet>{};
    }
    final known = <String, InstructionSet>{};
    try {
      for (final item in await docs.list()) {
        known[item.name] = item;
      }
      for (final row in rows) {
        try {
          await docs.reconcileFromLegacy(row, known: known);
        } catch (_) {
          // 这一条没写进袋子，列表仍会带上 SQLite 里的原文。
        }
      }
    } catch (_) {
      // 读不到袋子现状就先不迁移；这次列表会退回 SQLite。
    }
    return known;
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
        ownerAgentId: SheService.sheId,
        ownerAgentName: SheService.sheName,
      );
      known[created.name] = created;
    } catch (_) {
      // 播种失败不阻塞指令集列表。
    }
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

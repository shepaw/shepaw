import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/instruction_set.dart';
import '../peer/services/peer_agent_ids.dart';
import '../storage/instruction_documents.dart';
import '../storage/local_store.dart';
import '../storage/store_service.dart';
import 'local_database_service.dart';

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

  /// 数据版本：任何会影响指令列表的变更都会 +1。
  ///
  /// 聊天输入框的摘要缓存用它判断是否过期；外部（别的页面 / CLI）改完指令
  /// 后，下一次打开菜单会重新拉，而不是先显示旧列表。
  int _revision = 0;
  int get revision => _revision;

  /// 先确认当前储物袋状态，再返回数据版本。
  ///
  /// 登录 / 配对刚完成时，只有真正访问一次储物袋才能发现「SQLite 快照
  /// 已经不该再用」。聊天输入框打开菜单前调用它，避免先渲染旧缓存。
  Future<int> currentRevision() async {
    await _documents();
    return _revision;
  }

  /// 上次 `_documents()` 看到的袋子可用状态。登录 / 配对变化时储物袋从
  /// null 变为可用，旧缓存（SQLite 快照）必须作废。
  bool _pouchWasAvailable = false;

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
      // 换了袋子（登录/配对变化）要重新播种、迁移一次。袋子 id 读不到时
      // 不能当成「还是同一个袋子」——那会跳过新袋子的播种和迁移。
      String? pouchId;
      try {
        pouchId = await StoreService.instance.currentPouchId();
      } catch (_) {}
      final samePouch = pouchId != null &&
          pouchId.isNotEmpty &&
          _legacyMigrationPouchId == pouchId;
      final migrationDone = _legacyMigrationDone && samePouch;
      List<InstructionSet> remoteAll;
      if (migrationDone) {
        remoteAll = await docs.list(includeContent: includeContent);
      } else {
        final migrated =
            await _migrateSqlite(docs, includeContent: includeContent);
        if (migrated != null) {
          _legacyMigrationDone = true;
          _legacyMigrationPouchId = pouchId;
          remoteAll = migrated;
        } else {
          remoteAll = await docs.list(includeContent: includeContent);
        }
      }
      // 去重必须用**未按 viewer 过滤**的袋子全集：否则一条在袋子里已转成
      // 私有的指令，会因为当前 viewer 看不到而被 SQLite 的旧公共快照补回来。
      final names = remoteAll.map((item) => item.name).toSet();
      // 同 id 也算同一条：改名后 SQLite 快照还留着旧名字，只按名字去重会
      // 把这条旧记录当成新指令补回来。
      final pouchIds = remoteAll.map((item) => item.id).toSet();
      final remote = _filter(
        remoteAll,
        ownerAgentId: ownerAgentId,
        viewerAgentId: viewerAgentId,
        publicOnly: publicOnly,
      );
      final local = await _db.queryAllInstructionSets(ownerAgentId: ownerAgentId);
      final merged = [
        ...remote,
        ..._filter(
          local
              .where((item) =>
                  !names.contains(item.name) && !pouchIds.contains(item.id))
              .toList(),
          viewerAgentId: viewerAgentId,
          publicOnly: publicOnly,
        ),
      ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return merged;
    } on StoreException {
      await seedSystemInstructions();
      return _filter(
        await _db.queryAllInstructionSets(ownerAgentId: ownerAgentId),
        viewerAgentId: viewerAgentId,
        publicOnly: publicOnly,
      );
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
    return [
      for (final item in items)
        if ((owner.isEmpty || item.ownerAgentId == owner) &&
            (!publicOnly || item.isPublic) &&
            (publicOnly || viewer.isEmpty || item.visibleTo(viewer)))
          item,
    ];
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
      if (found != null) return found;
      if (viewerAgentId != null && viewerAgentId.trim().isNotEmpty) return null;
      final legacy = await _db.queryInstructionSetById(id);
      if (legacy == null) return null;
      await docs.reconcileFromLegacy(legacy);
      final migrated = await docs.getByName(
        legacy.name,
        viewerAgentId: viewerAgentId,
        includeContent: includeContent,
      );
      return migrated ?? legacy;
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
      if (found != null) return found;
      if (viewerAgentId != null && viewerAgentId.trim().isNotEmpty) return null;
      final legacy = await _db.queryInstructionSetByName(name);
      if (legacy == null) return null;
      await docs.reconcileFromLegacy(legacy);
      final migrated = await docs.getByName(
        name,
        viewerAgentId: viewerAgentId,
        includeContent: includeContent,
      );
      return migrated ?? legacy;
    } on StoreException {
      return _visible(await _db.queryInstructionSetByName(name), viewerAgentId);
    }
  }

  InstructionSet? _visible(InstructionSet? item, String? viewerAgentId) {
    if (item == null) return null;
    final viewer = viewerAgentId?.trim() ?? '';
    if (viewer.isNotEmpty && !item.visibleTo(viewer)) return null;
    return item;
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
        final created = await docs.create(
          name: trimmedName,
          description: description,
          content: content,
          ownerAgentId: ownerAgentId,
          ownerAgentName: ownerAgentName,
        );
        _revision++;
        return created;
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
    _revision++;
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
        final updated = await docs.update(
          id: id,
          name: name,
          description: description,
          content: content,
          ownerAgentId: ownerAgentId,
          ownerAgentName: ownerAgentName,
          clearDescription: clearDescription,
        );
        _revision++;
        return updated;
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
      visibilityVersion: InstructionSet.currentVisibilityVersion,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _db.upsertInstructionSet(updated.toRow());
    _revision++;
    return updated;
  }

  /// 删除指令。
  Future<void> delete(String id) async {
    final docs = await _documents();
    if (docs != null) await docs.delete(id);
    await _db.deleteInstructionSet(id);
    _revision++;
  }

  Future<InstructionDocuments?> _documents() async {
    final store = await StoreService.instance.scopeStoreOrNull();
    final available = store != null;
    if (available != _pouchWasAvailable) {
      // 登录 / 配对状态变化：SQLite 快照与袋子里的权威数据不是一回事，
      // 让所有按 revision 缓存的列表失效。
      _pouchWasAvailable = available;
      _revision++;
    }
    if (!available) return null;
    return InstructionDocuments(store);
  }

  /// 本机 agent 行 id → 指令里保存的 Hub agent id。
  ///
  /// 对端 Agent 在本机可能是名册卡片 UUID，而主机侧只认 Hub id；指令的
  /// owner/viewer 必须用后者，否则「指定给某个 Agent」在两边对不上。
  Future<String> canonicalAgentId(String agentId) async {
    final id = agentId.trim();
    if (id.isEmpty) return '';
    final agent = await _db.getRemoteAgentById(id);
    if (agent != null && agent.isPeerAgent) return hubAgentIdOf(agent);
    return hubAgentIdFromRaw(id);
  }

  /// 指令里的 Hub agent id → 本机 agent 行 id（打开会话 / 派发时用）。
  Future<String> localAgentId(String canonicalId) async {
    final id = canonicalId.trim();
    if (id.isEmpty) return '';
    final direct = await _db.getRemoteAgentById(id);
    if (direct != null) return direct.id;
    for (final agent in await _db.getAllRemoteAgents()) {
      if (hubAgentIdOf(agent) == id) return agent.id;
    }
    return id;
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
      // 旧表读失败不能算迁移完成，否则这些行以后永远进不了袋子。
      return null;
    }
    var complete = true;
    for (final row in rows) {
      try {
        await docs.reconcileFromLegacy(row, known: known);
      } catch (_) {
        // 这一条没写进袋子，列表仍会带上 SQLite 里的原文；下一轮再试。
        complete = false;
      }
    }
    await _seedPouch(docs, known);
    return complete ? known.values.toList() : null;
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

  void resetForPouchSwitch() {
    debugResetLegacyMigration();
    _revision++;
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

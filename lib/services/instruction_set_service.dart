import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/instruction_set.dart';
import '../peer/services/peer_agent_ids.dart';
import '../storage/instruction_documents.dart';
import '../storage/local_store.dart';
import '../storage/store_service.dart';
import 'instruction_command_client.dart';
import 'local_database_service.dart';

/// 指令集业务服务：管理可复用的任务指令。
///
/// 已配对且 Hub Command Bus 在线时，`instructions.*` 是唯一在线读写入口；
/// Hub 独占 Pouch schema / ACL / revision GC / changed 事件。离线或 bus 不
/// 可用时才回落本地 SQLite，离线新写带 `pending_sync`，恢复在线同步后删除。
///
/// 在线读成功后会把 Hub 条目写成 SQLite **只读缓存**（`metadata_json.cached`）：
/// 断线后 Pouch 镜像常常读不到，缓存保证列表与正文都还在。缓存行永远不
/// 参与上送；只有 pending / tombstone / 升级前遗留行才由 [drainPending] 上送。
class InstructionSetService extends ChangeNotifier {
  InstructionSetService._();
  static final InstructionSetService instance = InstructionSetService._();

  static const String table = 'instruction_sets';

  /// 内置指令只认稳定 ID；中文名只是 zh 首播默认值，不再是判定条件。
  static const String builtinDistillId =
      InstructionSet.builtinDistillInstruction;
  static const String systemInstructionName = '沉淀指令';
  static const String systemInstructionContent =
      '将最近的任务总结为一个指令，方便下次唤醒你完成相同任务时，你能够直接理解';
  static const String systemInstructionNameEn = 'Distill Instruction';
  static const String systemInstructionContentEn =
      'Summarize the recent task as a reusable instruction so that next time '
      'you are invoked you can understand the same task immediately.';

  static String defaultBuiltinName(String languageCode) =>
      languageCode.toLowerCase().startsWith('en')
          ? systemInstructionNameEn
          : systemInstructionName;
  static String defaultBuiltinContent(String languageCode) =>
      languageCode.toLowerCase().startsWith('en')
          ? systemInstructionContentEn
          : systemInstructionContent;

  /// Locale 在 [AppBootstrap.initialize] 最开头就同步进来，早于任何 `list()`；
  /// `MaterialApp.builder` 里的同步只负责用户运行时改语言。
  static String _localeLanguageCode = 'zh';
  @visibleForTesting
  static String? debugLocaleLanguageCode;
  static void configureLocale(String? languageCode) {
    _localeLanguageCode =
        (languageCode ?? '').toLowerCase().startsWith('en') ? 'en' : 'zh';
  }

  static String get _languageCode =>
      debugLocaleLanguageCode ?? _localeLanguageCode;

  final LocalDatabaseService _db = LocalDatabaseService();
  static const Uuid _uuid = Uuid();

  /// 数据版本：任何会影响指令列表的变更都会 +1。
  int _revision = 0;
  int get revision => _revision;

  /// 上次 `_documents()` / `_bus()` 看到的袋子与 bus 可用状态。
  bool _pouchWasAvailable = false;
  bool _busWasAvailable = false;
  final Set<String> _legacyMigratedPouches = <String>{};
  final Set<String> _hubTombstones = <String>{};
  String _hubTombstonePouchId = '';

  /// 内置播种只在每只袋子判定一次；判定用不带 viewer 的独立 list。
  final Set<String> _builtinCheckedPouches = <String>{};
  final Set<String> _builtinSeededPouches = <String>{};

  /// 显式 drain 的状态：失败保留本地行、记录错误。busDown 才做冷却重试；
  /// `forbidden` / `invalid_args` 等不可重试错误不再每 2 秒重发全量 pending。
  bool _draining = false;
  Object? _lastDrainError;
  DateTime _nextDrainRetryAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _drainRetryPaused = false;
  bool _forceDrainAttempt = false;
  int _drainFailureCount = 0;
  final Map<String, DateTime> _rowRetryAt = <String, DateTime>{};
  final Map<String, int> _rowFailureCount = <String, int>{};

  /// `_drainRetryPaused` 只表示「权限类的非重试门还没解除」：本轮不做冷却
  /// 重发，但新的本地写 / 成功写 / 成功 list / 显式重试都会解除它。
  /// 行级退避（_rowRetryAt）与它完全分开，到期后在 `_bus()` 里重新排程。
  bool _drainRecoveryAttempted = false;
  bool _drainRequested = false;
  Future<void>? _scheduledDrainTask;

  /// 编辑器正在编辑的本地行：首次上线 drain 绝不能拿编辑前的旧快照上送 /
  /// 删行。flush 写完后由 [endInstructionEdit] 释放并排程一次 drain。
  final Set<String> _activeEditIds = <String>{};

  /// 离线新写上送成功后保留「本地 uuid → Hub id」映射，编辑器继续按旧 id
  /// 自动保存时不会拿到 `not_found`。
  final Map<String, String> _drainedHubIds = <String, String>{};

  /// 测试 seam：让行级退避可以在不真的 sleep 的情况下到期。
  @visibleForTesting
  static DateTime Function()? debugNowOverride;

  DateTime _now() => debugNowOverride?.call() ?? DateTime.now();

  /// Hub 角色门 / 参数错误：读路径只读回落，UI 必须显式提示，不伪装可写。
  bool _readOnly = false;
  Object? _lastCommandError;
  Object? _lastSeedError;

  /// `instructions.changed` 到达后强制对齐 Hub 全量列表；按事件 id 失效正文。
  bool _cacheDirty = false;
  bool _hydrateOnNextFullList = false;
  bool _refreshingRemoteCache = false;
  bool _hydratingReadCache = false;
  Future<void>? _hydrateTask;
  Future<void>? _refreshTask;

  static const _tombstoneKey = 'instruction_builtin_tombstones_v1';

  /// 测试 seam：直接伪造 Hub Command Bus 的可用性与命令回包。
  @visibleForTesting
  static Future<bool> Function()? debugCommandAvailableOverride;
  @visibleForTesting
  static Future<Map<String, dynamic>> Function(
    String command,
    Map<String, dynamic> args,
  )? debugCommandCallOverride;

  @visibleForTesting
  static void debugResetCommandBus() {
    debugCommandAvailableOverride = null;
    debugCommandCallOverride = null;
    debugNowOverride = null;
    final service = instance;
    service._busWasAvailable = false;
    service._pouchWasAvailable = false;
    service._lastDrainError = null;
    service._lastCommandError = null;
    service._lastSeedError = null;
    service._nextDrainRetryAt = DateTime.fromMillisecondsSinceEpoch(0);
    service._drainRetryPaused = false;
    service._drainRecoveryAttempted = false;
    service._drainRequested = false;
    service._forceDrainAttempt = false;
    service._drainFailureCount = 0;
    service._scheduledDrainTask = null;
    service._activeEditIds.clear();
    service._drainedHubIds.clear();
    service._rowRetryAt.clear();
    service._rowFailureCount.clear();
    service._readOnly = false;
    service._cacheDirty = false;
    service._hydrateOnNextFullList = false;
    service._refreshingRemoteCache = false;
    service._hydratingReadCache = false;
    service._hydrateTask = null;
    service._refreshTask = null;
    service._hubTombstonePouchId = '';
    service._builtinCheckedPouches.clear();
    service._builtinSeededPouches.clear();
  }

  @visibleForTesting
  static Object? get debugLastDrainError => instance._lastDrainError;

  @visibleForTesting
  static DateTime get debugNextDrainRetryAt => instance._nextDrainRetryAt;

  @visibleForTesting
  static bool get debugDrainRetryPaused => instance._drainRetryPaused;

  @visibleForTesting
  static DateTime? debugRowRetryAt(String id) => instance._rowRetryAt[id];

  /// 等后台 hydrate / changed 事件刷新完成，避免测试靠碰运气 sleep。
  @visibleForTesting
  static Future<void> debugWaitForBackground() async {
    for (var attempt = 0; attempt < 6; attempt++) {
      final tasks = <Future<void>>[
        if (instance._hydrateTask != null) instance._hydrateTask!,
        if (instance._refreshTask != null) instance._refreshTask!,
        if (instance._scheduledDrainTask != null)
          instance._scheduledDrainTask!,
      ];
      if (tasks.isEmpty) return;
      await Future.wait(tasks);
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// 最近一次 drain 的失败原因（成功为 null）。UI / 诊断可以据此提示
  /// 「离线写尚未上传」；错误不会被静默吞掉，本地行也不会被删。
  Object? get lastDrainError => _lastDrainError;

  /// 最近一次命令错误（含读 / 播种 / drain），供 UI 展示可见状态。
  Object? get lastCommandError => _lastCommandError;

  /// 当前设备是否只能只读使用指令缓存。
  bool get readOnly => _readOnly;

  /// 内置播种失败原因；播种绝不阻塞列表。
  Object? get lastSeedError => _lastSeedError;

  /// 先确认当前储物袋 / bus 状态，再返回数据版本。
  Future<int> currentRevision() async {
    await _bus();
    await _documents();
    return _revision;
  }

  /// 列出指令（更新时间倒序）。
  ///
  /// 在线态以 Hub `instructions.list` 为准：成功结果落一份 SQLite 读缓存，
  /// 并把尚未上送的本地写按 id 叠加上去（保证离线新建在重连期间可见）。
  /// `list()` 本身只读缓存，绝不在每一行上发写命令；上送只由显式 drain 做。
  Future<List<InstructionSet>> list({
    String? ownerAgentId,
    String? viewerAgentId,
    bool publicOnly = false,
    bool includeContent = true,
  }) async {
    final client = await _bus();
    if (client != null) {
      try {
        // 独立的不带 owner/viewer 的列表同时服务两件事：内置存在性判定、
        // 以及按「远端全量 id 集合」对齐读缓存。带过滤条件的列表绝不能
        // 用来清缓存，否则别人私有的 cached 行会被误删。
        var all = await _remoteList(const <String, dynamic>{});
        final seeded = await _maybeSeedBuiltin(all);
        if (seeded) all = await _remoteList(const <String, dynamic>{});
        final args = <String, dynamic>{
          if (ownerAgentId != null && ownerAgentId.trim().isNotEmpty)
            'owner': ownerAgentId.trim(),
          if (viewerAgentId != null && viewerAgentId.trim().isNotEmpty)
            'viewer': await canonicalAgentId(viewerAgentId),
        };
        final remote = args.isEmpty ? all : await _remoteList(args);
        await _refreshReadCache(all);
        _cacheDirty = false;
        final rows = await _db.queryAllInstructionSets();
        final merged = _mergePendingForDisplay(remote, rows);
        // 成功 list 说明设备角色至少已恢复；解除权限门并按需排程一次 drain。
        _noteListSuccess();
        _maybeScheduleAutoDrain();
        return _stripContent(
          _filter(
            merged,
            ownerAgentId: ownerAgentId,
            viewerAgentId: viewerAgentId,
            publicOnly: publicOnly,
          ),
          includeContent: includeContent,
        );
      } on InstructionCommandUnavailable {
        // 命令调用中掉线：本次读退回本地，不把本地行写回 Hub。
      } on InstructionCommandException catch (error) {
        if (!_readFallback(error)) rethrow;
        // bus 类错误与 forbidden / invalid_args 都回落到只读缓存；
        // 后者不进 _busDown，也不会被误判成「总线暂时不可用」。
        if (_isReadOnlyFallback(error)) _noteFailure(error);
      }
    }
    return _listOffline(
      ownerAgentId: ownerAgentId,
      viewerAgentId: viewerAgentId,
      publicOnly: publicOnly,
      includeContent: includeContent,
    );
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

  /// 纯本地 SQLite 读缓存的摘要：不碰 Command Bus，也不读 Pouch。
  ///
  /// 给聊天输入框下拉做「零网络等待」的首帧菜单。Hub 在线时权威名单仍由
  /// [listSummaries] 在后台刷新；坏网络 / 冷启动时 `instructions.list` 可能
  /// 要等满 30s 超时，点开菜单绝不能陪着一起等。合并口径与 [_listOffline]
  /// 一致（cached 打底、离线新写按 id 覆盖、tombstone 剔除），只是不读
  /// Pouch 兼容镜像，也不播种内置指令。
  Future<List<InstructionSet>> cachedSummaries({
    String? viewerAgentId,
    bool publicOnly = false,
  }) async {
    final rows = await _db.queryAllInstructionSets();
    final byId = <String, InstructionSet>{};
    for (final row in rows) {
      if (row.cached && !row.pendingDelete) byId[row.id] = row;
    }
    for (final row in rows) {
      if (!row.cached && !row.pendingDelete) byId[row.id] = row;
    }
    final tombstones = <String>{
      for (final row in rows)
        if (row.pendingDelete) ...<String>[
          row.id,
          if (row.hubId.isNotEmpty) row.hubId,
        ],
    };
    for (final id in tombstones) {
      byId.remove(id);
    }
    return _stripContent(
      _filter(
        byId.values.toList(),
        viewerAgentId: viewerAgentId,
        publicOnly: publicOnly,
      ),
      includeContent: false,
    );
  }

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
        if (!item.pendingDelete &&
            (owner.isEmpty || item.ownerAgentId == owner) &&
            (!publicOnly || item.isPublic) &&
            (publicOnly || viewer.isEmpty || item.visibleTo(viewer)))
          item,
    ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  List<InstructionSet> _stripContent(
    List<InstructionSet> items, {
    required bool includeContent,
  }) {
    if (includeContent) return items;
    return [
      for (final item in items)
        if (item.content.isEmpty) item else item.copyWith(content: ''),
    ];
  }

  /// 播种内置系统指令（离线 / CLI 路径，幂等）。
  ///
  /// 按 `builtin_id` 判断；旧版只按中文名种的行会就地补上 builtin_id，
  /// 但系统运行路由始终只认 builtin_id。删除后的 tombstone 阻止复活。
  Future<void> seedSystemInstructions() async {
    if (await _builtinDeleted()) return;
    try {
      final rows = await _db.queryAllInstructionSets();
      final legacy = rows.where(
        (item) =>
            !item.isDistill &&
            item.builtinId.isEmpty &&
            (item.name == systemInstructionName ||
                item.name == systemInstructionNameEn),
      );
      for (final item in legacy) {
        await _db.upsertInstructionSet(
          item
              .copyWith(
                builtinId: builtinDistillId,
                sendOnSelect: true,
                visibilityVersion: InstructionSet.currentVisibilityVersion,
              )
              .toRow(),
        );
      }
      if (rows.any((item) => item.isDistill) || legacy.isNotEmpty) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.upsertInstructionSet(
        _builtinEntry(now).toRow(),
      );
    } catch (_) {
      // 播种失败不阻塞指令集列表。
    }
  }

  InstructionSet _builtinEntry(int now) => InstructionSet(
        id: _uuid.v4(),
        name: defaultBuiltinName(_languageCode),
        content: defaultBuiltinContent(_languageCode),
        ownerAgentId: '',
        ownerAgentName: '',
        builtinId: builtinDistillId,
        sendOnSelect: true,
        visibilityVersion: InstructionSet.currentVisibilityVersion,
        createdAt: now,
        updatedAt: now,
        updatedBy: 'user',
      );

  /// 是否内置沉淀指令。只认稳定 ID，重命名后仍然生效。
  static bool isSystemInstruction(InstructionSet item) => item.isDistill;

  /// 内置「沉淀指令」执行时下发给 agent 的正文：结果落在指令集。
  /// 保留中文提示词，主机 CLI / 惜宝工具链仍依赖这段文本。
  static String systemInstructionRunPrompt(String content) =>
      '这次执行的结果记在指令集：把要沉淀的内容总结成一条指令，'
      '用 shepaw instructions save 保存，不要新建玉简。\n$content';

  static String runPromptForContent(
    String content, {
    required bool isBuiltin,
  }) =>
      isBuiltin ? systemInstructionRunPrompt(content) : content;

  /// 执行一条指令时真正下发的正文。
  static String runPromptFor(InstructionSet item) =>
      runPromptForContent(item.content, isBuiltin: isSystemInstruction(item));

  /// 按主键查询。在线态权威在 Hub；离线时 pending 本地行 > 读缓存 >
  /// 旧 Pouch 兼容记录。绝不因为镜像读失败就返回 null。
  Future<InstructionSet?> getById(
    String id, {
    String? viewerAgentId,
    bool includeContent = true,
  }) async {
    var local = await _localByAnyId(id);
    if (local?.pendingDelete == true) return null;
    if (_isLocalOnlyPending(local)) return _visible(local, viewerAgentId);
    if (await _bus() != null) {
      // false→true 翻转可能已把待上送行 drain 掉，必须以 drain 后的本地态为准。
      local = await _localByAnyId(id);
      if (local?.pendingDelete == true) return null;
      final pending = local != null && !local.cached && !local.pendingDelete
          ? local
          : null;
      final target = local != null ? _hubTarget(local) : _resolveId(id);
      try {
        final payload = await _call('instructions.get', <String, dynamic>{
          'id': target,
        });
        final item = InstructionSet.fromHubJson(payload);
        final cached = await _cacheRemoteItem(
          item,
          localId: local?.id,
          hubTarget: target,
        );
        _noteReadSuccess();
        return _visible(pending ?? cached, viewerAgentId);
      } on InstructionCommandException catch (error) {
        if (_isNotFound(error)) {
          await _forgetCached(id, target);
          return _visible(pending, viewerAgentId);
        }
        if (!_readFallback(error)) rethrow;
        _noteFailure(error);
      } on InstructionCommandUnavailable {
        // 掉线：读本地兼容路径。
      }
    }
    final pending = local != null && !local.cached && !local.pendingDelete
        ? local
        : null;
    if (pending != null) return _visible(pending, viewerAgentId);
    final cached = local != null && local.cached && !local.pendingDelete
        ? local
        : null;
    if (cached != null && cached.content.isNotEmpty) {
      return _visible(cached, viewerAgentId);
    }
    final docs = await _documents();
    if (docs != null) {
      try {
        final found = await docs.getById(
          _hubTarget(cached ?? local ?? InstructionSet(
                id: id,
                name: '',
                content: '',
                ownerAgentId: '',
                createdAt: 0,
                updatedAt: 0,
              )),
          viewerAgentId: viewerAgentId,
          includeContent: includeContent,
        );
        if (found != null && (found.content.isNotEmpty || cached == null)) {
          return found;
        }
      } on StoreException {
        // 袋子读失败时直接用读缓存，不再退化成空。
      }
    }
    return _visible(cached, viewerAgentId);
  }

  /// 按唯一名称查询。在线态权威在 Hub；离线同样先看本地行再兼容 Pouch。
  Future<InstructionSet?> getByName(
    String name, {
    String? viewerAgentId,
    bool includeContent = true,
  }) async {
    var local = await _db.queryInstructionSetByName(name);
    if (local?.pendingDelete == true) return null;
    if (_isLocalOnlyPending(local)) return _visible(local, viewerAgentId);
    if (await _bus() != null) {
      local = await _db.queryInstructionSetByName(name);
      if (local?.pendingDelete == true) return null;
      final pending = local != null && !local.cached && !local.pendingDelete
          ? local
          : null;
      final target = local != null ? _hubTarget(local) : '';
      try {
        final payload = await _call('instructions.get', <String, dynamic>{
          if (target.isNotEmpty) 'id': target else 'name': name,
        });
        final item = InstructionSet.fromHubJson(payload);
        final cached = await _cacheRemoteItem(
          item,
          localId: local?.id,
          hubTarget: target.isNotEmpty ? target : item.id,
        );
        _noteReadSuccess();
        return _visible(pending ?? cached, viewerAgentId);
      } on InstructionCommandException catch (error) {
        if (_isNotFound(error)) {
          await _forgetCached(local?.id ?? '', target);
          return _visible(pending, viewerAgentId);
        }
        if (!_readFallback(error)) rethrow;
        _noteFailure(error);
      } on InstructionCommandUnavailable {
        // 掉线：读本地兼容路径。
      }
    }
    final pending = local != null && !local.cached && !local.pendingDelete
        ? local
        : null;
    if (pending != null) return _visible(pending, viewerAgentId);
    final cached = local != null && local.cached && !local.pendingDelete
        ? local
        : null;
    final docs = await _documents();
    if (docs == null) await seedSystemInstructions();
    if (docs != null && (cached == null || cached.content.isEmpty)) {
      try {
        final found = await docs.getByName(
          name,
          viewerAgentId: viewerAgentId,
          includeContent: includeContent,
        );
        if (found != null && (found.content.isNotEmpty || cached == null)) {
          return found;
        }
      } on StoreException {
        // 袋子读失败时直接用读缓存。
      }
    }
    if (docs == null && cached == null) {
      final seeded = await _db.queryInstructionSetByName(name);
      return _visible(seeded, viewerAgentId);
    }
    return _visible(cached, viewerAgentId);
  }

  InstructionSet? _visible(InstructionSet? item, String? viewerAgentId) {
    if (item == null || item.pendingDelete) return null;
    final viewer = viewerAgentId?.trim() ?? '';
    if (viewer.isNotEmpty && !item.visibleTo(viewer)) return null;
    return item;
  }

  /// 新建指令。name 已存在时抛 [InstructionSetNameTaken]。
  Future<InstructionSet> create({
    required String name,
    String? description,
    required String content,
    String ownerAgentId = '',
    String ownerAgentName = '',
    String builtinId = '',
    bool? sendOnSelect,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('instruction name cannot be empty');
    }
    if (content.trim().isEmpty) {
      throw ArgumentError('instruction content cannot be empty');
    }
    if (await _bus() != null) {
      try {
        final payload = await _call('instructions.save', <String, dynamic>{
          'name': trimmedName,
          'content': content.trim(),
          'desc': _clean(description) ?? '',
          'owner': ownerAgentId.trim(),
          'owner_name': ownerAgentName.trim(),
          if (builtinId.isNotEmpty) 'builtin_id': builtinId,
          if (sendOnSelect != null) 'send_on_select': sendOnSelect,
          // Hub 撞名返回 already_exists，绝不就地覆写已有指令。
          'create_only': true,
        });
        _noteWriteSuccess();
        final id = payload['id']?.toString().trim() ?? '';
        final now = DateTime.now().millisecondsSinceEpoch;
        final fallback = InstructionSet(
          id: id,
          name: trimmedName,
          description: _clean(description),
          content: content.trim(),
          ownerAgentId: ownerAgentId.trim(),
          ownerAgentName: ownerAgentName.trim(),
          builtinId: builtinId,
          sendOnSelect: sendOnSelect,
          visibilityVersion: InstructionSet.currentVisibilityVersion,
          createdAt: now,
          updatedAt: now,
          hubId: id,
        );
        final created = id.isEmpty ? null : await getById(id);
        if (id.isNotEmpty) {
          // Hub save/update 只返回摘要：把本次已知全文立刻写入只读缓存，
          // 不依赖「用户恰好先点开过 get」才保证离线可用。
          await _cacheRemoteItem(
            (created ?? fallback).copyWith(
              id: id,
              name: trimmedName,
              description: _clean(description),
              clearDescription: _clean(description) == null,
              content: content.trim(),
              bodyPreview: _preview(content.trim()),
              ownerAgentId: ownerAgentId.trim(),
              ownerAgentName: ownerAgentName.trim(),
              builtinId: builtinId,
              visibilityVersion: InstructionSet.currentVisibilityVersion,
              hubId: id,
              cached: false,
              pendingSync: false,
              pendingDelete: false,
            ),
            localId: id,
            hubTarget: id,
            knownContent: content.trim(),
          );
        }
        _bumpRevision();
        return created ?? fallback;
      } on InstructionCommandException catch (error) {
        if (_isNameTaken(error)) {
          throw InstructionSetNameTaken(trimmedName);
        }
        if (!_readFallback(error)) rethrow;
        // forbidden / invalid_args：只落本地 pending，UI 显式提示只读。
        _noteFailure(error);
      } on InstructionCommandUnavailable {
        // 离线回落 SQLite。
      }
    }

    if (await _nameTakenOffline(trimmedName)) {
      throw InstructionSetNameTaken(trimmedName);
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final entry = InstructionSet(
      id: _uuid.v4(),
      name: trimmedName,
      description: _clean(description),
      content: content.trim(),
      ownerAgentId: ownerAgentId.trim(),
      ownerAgentName: ownerAgentName.trim(),
      builtinId: builtinId,
      sendOnSelect: sendOnSelect,
      visibilityVersion: InstructionSet.currentVisibilityVersion,
      createdAt: now,
      updatedAt: now,
      updatedBy: 'user',
      pendingSync: true,
    );
    await _db.upsertInstructionSet(entry.toRow());
    _resetRowRetry(entry.id);
    _noteLocalWrite();
    _bumpRevision();
    return entry;
  }

  /// 更新已有指令。描述传空字符串可清空；
  /// [newRevision] 由编辑器「保存新版本」显式触发，自动保存保持 false，
  /// 让 Hub 按同一编辑会话合并版本。
  Future<InstructionSet> update({
    required String id,
    String? name,
    String? description,
    String? content,
    String? ownerAgentId,
    String? ownerAgentName,
    String? builtinId,
    bool? sendOnSelect,
    bool newRevision = false,
  }) async {
    // v41 前遗留行没有 pending_sync / hub_id：用户可能在离线编辑器里持有
    // 本地 uuid 并改了正文。任何 `_bus()`（尤其 getById 触发的首次上线
    // drain）都会先把它当「旧快照」按编辑前正文上送并删本地行，随后
    // update() 再按本地 uuid 查 Hub 必然 not_found。
    // 因此在这里、调用任何 `_bus()` 之前，先把用户当前编辑落到本地并打
    // pending_sync：drain 的 _isLegacyRow 不再匹配它，走正常离线修改上送。
    final legacy = await _localByAnyId(id);
    final legacyEdit = legacy != null && _isLegacyRow(legacy);
    InstructionSet? existing;
    if (legacyEdit) {
      final base = legacy;
      final snapshotName = (name ?? base.name).trim();
      if (snapshotName.isEmpty) {
        throw ArgumentError('instruction name cannot be empty');
      }
      final snapshotOwnerId =
          ownerAgentId == null ? base.ownerAgentId : ownerAgentId.trim();
      final snapshotOwnerName = ownerAgentId == null
          ? base.ownerAgentName
          : snapshotOwnerId == base.ownerAgentId
              ? (ownerAgentName ?? base.ownerAgentName)
              : (ownerAgentName ?? '');
      final snapshotContent =
          (content != null && content.trim().isNotEmpty)
              ? content.trim()
              : base.content;
      final snapshot = base.copyWith(
        name: snapshotName,
        description: description,
        clearDescription: description != null && _clean(description) == null,
        content: snapshotContent,
        ownerAgentId: snapshotOwnerId,
        ownerAgentName: snapshotOwnerName,
        builtinId: builtinId,
        sendOnSelect: sendOnSelect,
        visibilityVersion: InstructionSet.currentVisibilityVersion,
        updatedBy: 'user',
        updatedAt: _now().millisecondsSinceEpoch,
        pendingSync: true,
        pendingDelete: false,
        cached: false,
      );
      await _db.upsertInstructionSet(snapshot.toRow());
      _resetRowRetry(id);
      existing = snapshot;
    } else {
      existing = await getById(id);
    }
    if (existing == null) {
      throw StateError('instruction not found: $id');
    }
    final newName = (name ?? existing.name).trim();
    if (newName.isEmpty) {
      throw ArgumentError('instruction name cannot be empty');
    }
    final clearDescription =
        description != null && _clean(description) == null;
    final nextOwnerId =
        ownerAgentId == null ? existing.ownerAgentId : ownerAgentId.trim();
    final nextOwnerName = ownerAgentId == null
        ? existing.ownerAgentName
        : nextOwnerId == existing.ownerAgentId
            ? (ownerAgentName ?? existing.ownerAgentName)
            : (ownerAgentName ?? '');
    final finalContent =
        (content != null && content.trim().isNotEmpty)
            ? content.trim()
            : existing.content;
    final hubTarget = _hubTarget(existing);
    // 待上送的本地行（含没拿到 Hub id 的新写）绝不能用本地 uuid 发在线
    // update；先改本地，等 drain 统一按 hubId / create_only 上送。
    final pendingLocal = (existing.pendingSync &&
            !existing.cached &&
            !existing.pendingDelete) ||
        _activeEditIds.contains(id.trim());
    if (!pendingLocal && await _bus() != null) {
      try {
        final args = <String, dynamic>{
          'id': hubTarget,
          'name': existing.name,
          if (newName != existing.name) 'new_name': newName,
          if (content != null && content.trim().isNotEmpty)
            'content': content.trim(),
          if (description != null) 'desc': description.trim(),
          if (ownerAgentId != null) ...<String, dynamic>{
            'public': ownerAgentId.trim().isEmpty,
            if (ownerAgentId.trim().isNotEmpty) 'owner': ownerAgentId.trim(),
            if (ownerAgentName != null || existing.ownerAgentName.isNotEmpty)
              'owner_name':
                  (ownerAgentName ?? existing.ownerAgentName).trim(),
          },
          if (builtinId != null) 'builtin_id': builtinId,
          if (sendOnSelect != null) 'send_on_select': sendOnSelect,
          if (newRevision) 'new_version': true,
        };
        if (newRevision && !args.containsKey('content')) {
          args['content'] = existing.content;
        }
        if (args.length > 2) {
          await _call('instructions.update', args);
          _noteWriteSuccess();
          final updated = await getById(id);
          await _cacheRemoteItem(
            (updated ?? existing).copyWith(
              id: existing.id,
              name: newName,
              description: description ?? existing.description,
              clearDescription: clearDescription,
              content: finalContent,
              bodyPreview: _preview(finalContent),
              ownerAgentId: nextOwnerId,
              ownerAgentName: nextOwnerName,
              builtinId: builtinId,
              sendOnSelect: sendOnSelect,
              visibilityVersion: InstructionSet.currentVisibilityVersion,
              hubId: hubTarget,
              cached: false,
              pendingSync: false,
              pendingDelete: false,
            ),
            localId: existing.id,
            hubTarget: hubTarget,
            knownContent: finalContent,
          );
          _bumpRevision();
          return updated ?? existing.copyWith(name: newName);
        }
        return existing;
      } on InstructionCommandException catch (error) {
        if (_isNameTaken(error)) {
          throw InstructionSetNameTaken(newName);
        }
        if (!_readFallback(error)) rethrow;
        _noteFailure(error);
      } on InstructionCommandUnavailable {
        // 离线回落 SQLite。
      }
    }
    if (newName != existing.name &&
        await _nameTakenOffline(newName, excludeId: id)) {
      throw InstructionSetNameTaken(newName);
    }
    // cached 行是 Hub 记录的读缓存：离线改它要记住 Hub id 并转成待上送行；
    // 升级前遗留行 / 离线新写没有 Hub id，上送时按 create_only 新建。
    final hubId = existing.hubId.isNotEmpty
        ? existing.hubId
        : (existing.cached ? existing.id : '');
    final updated = existing.copyWith(
      name: newName,
      description: description,
      clearDescription: clearDescription,
      content: content?.trim(),
      ownerAgentId: nextOwnerId,
      ownerAgentName: nextOwnerName,
      builtinId: builtinId,
      sendOnSelect: sendOnSelect,
      visibilityVersion: InstructionSet.currentVisibilityVersion,
      updatedBy: 'user',
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      pendingSync: true,
      pendingDelete: false,
      cached: false,
      hubId: hubId,
    );
    await _db.upsertInstructionSet(updated.toRow());
    _resetRowRetry(id);
    _noteLocalWrite();
    _bumpRevision();
    return updated;
  }

  /// 删除指令。内置沉淀指令删后写 tombstone，不再自动复活。
  /// 即使本地/Hub 都查不到，也按 id 落 pendingDelete 墓碑，重连后按 id 删 Hub。
  Future<void> delete(String id) async {
    // 遗留旧快照没有 pending_sync：先把删除意图落到本地，避免任何 `_bus()`
    // 触发的首次上线 drain 把编辑前正文上送 / 把行当旧快照清掉。
    final legacy = await _localByAnyId(id);
    final legacyLocal = legacy != null && _isLegacyRow(legacy);
    if (legacyLocal) {
      await _db.upsertInstructionSet(
        legacy
            .copyWith(
              name: '__deleted__${legacy.id}',
              pendingDelete: true,
              pendingSync: true,
              cached: false,
              updatedAt: _now().millisecondsSinceEpoch,
            )
            .toRow(),
      );
    }
    final existing = await _localItem(id);
    if (existing?.isDistill == true) {
      await _markBuiltinDeleted();
    }
    final localById = await _localByAnyId(id);
    final localHubId = localById?.hubId.trim() ?? '';
    final localRowId = localById?.id.trim() ?? '';
    final hubTarget = existing != null
        ? _hubTarget(existing)
        : localHubId.isNotEmpty
            ? localHubId
            : localRowId.isNotEmpty
                ? localRowId
                : _resolveId(id);
    // 待上送的本地行 / 编辑器正在编辑的遗留行不能直接在线删；本地落墓碑后
    // 由 drain 按 hubId / id 上送。
    final pendingLocal = legacyLocal ||
        (existing != null &&
            existing.pendingSync &&
            !existing.cached &&
            !existing.pendingDelete);
    if (!pendingLocal && await _bus() != null) {
      try {
        await _call('instructions.delete', <String, dynamic>{
          'id': hubTarget,
          if (existing != null && existing.name.isNotEmpty)
            'name': existing.name,
        });
        _noteWriteSuccess();
        await _deleteLocalForTarget(id, hubTarget);
        _bumpRevision();
        return;
      } on InstructionCommandUnavailable {
        // 调用过程中掉线：落离线删除标记。
      } on InstructionCommandException catch (error) {
        if (_isNotFound(error)) {
          await _deleteLocalForTarget(id, hubTarget);
          _bumpRevision();
          return;
        }
        if (!_readFallback(error)) rethrow;
        // forbidden / invalid_args：本地落墓碑，UI 提示只读，不假装远端已删。
        _noteFailure(error);
      }
    }
    final localRow = await _localByAnyId(id);
    final hubId = (localRow?.hubId.isNotEmpty ?? false)
        ? localRow!.hubId
        : (existing?.hubId ?? '');
    // 从未上送过的离线新写可以直接删；其余都留墓碑，重连后按 id 删 Hub。
    final localOnly = !legacyLocal &&
        localRow != null &&
        !localRow.cached &&
        localRow.pendingSync &&
        localRow.hubId.isEmpty &&
        hubId.isEmpty;
    if (localOnly) {
      await _db.deleteInstructionSet(id);
    } else {
      final now = DateTime.now().millisecondsSinceEpoch;
      final base = localRow ??
          existing ??
          InstructionSet(
            id: id,
            name: '',
            content: '',
            ownerAgentId: '',
            createdAt: now,
            updatedAt: now,
          );
      // name 列 UNIQUE：墓碑用稳定占位名，避免撞掉同名指令行。
      await _db.upsertInstructionSet(
        base
            .copyWith(
              name: '__deleted__$id',
              pendingDelete: true,
              pendingSync: true,
              cached: false,
              hubId: hubId,
              updatedAt: now,
            )
            .toRow(),
      );
    }
    _resetRowRetry(id);
    _noteLocalWrite();
    _bumpRevision();
  }

  /// 历史版本摘要。Hub 在线时读 `instructions.history`；离线时从兼容记录派生。
  Future<List<InstructionRevision>> history({
    String? id,
    String? name,
  }) async {
    final localId = id?.trim() ?? '';
    final local = localId.isNotEmpty
        ? await _localByAnyId(localId)
        : (name?.trim().isNotEmpty ?? false)
            ? await _db.queryInstructionSetByName(name!.trim())
            : null;
    final target = local != null
        ? _hubTarget(local)
        : _resolveId(localId);
    final pendingLocal = local != null &&
        local.pendingSync &&
        !local.cached &&
        !local.pendingDelete;
    // 待上送本地行没有可用的 Hub id / 版本链，禁止把本地 uuid 发给 Hub。
    if (!pendingLocal && await _bus() != null) {
      try {
        final payload = await _call('instructions.history', <String, dynamic>{
          if (target.isNotEmpty)
            'id': target
          else if (name != null && name.trim().isNotEmpty)
            'name': name.trim(),
        });
        _noteReadSuccess();
        final raw = payload['revisions'];
        if (raw is List) {
          return InstructionSet.fromHubJson(
            <String, dynamic>{...payload, 'revisions': raw},
          ).revisions;
        }
        return const <InstructionRevision>[];
      } on InstructionCommandException catch (error) {
        if (_isNotFound(error)) return const <InstructionRevision>[];
        if (!_readFallback(error)) rethrow;
        _noteFailure(error);
      } on InstructionCommandUnavailable {
        // 离线派生当前版本。
      }
    }
    final item = id != null && id.trim().isNotEmpty
        ? await getById(id)
        : await getByName(name ?? '');
    if (item == null) return const <InstructionRevision>[];
    if (item.revisions.isNotEmpty) return item.revisions;
    return <InstructionRevision>[
      InstructionRevision(
        revision: item.current,
        updatedAt: item.updatedAt,
        updatedBy: item.updatedBy,
        preview: item.bodyPreview ?? _preview(item.content),
      ),
    ];
  }

  /// 把历史版本写成新 revision（不破坏历史链）。
  Future<InstructionSet> rollback({
    String? id,
    String? name,
    required int revision,
  }) async {
    final localId = id?.trim() ?? '';
    Future<InstructionSet?> lookupLocal() async => localId.isNotEmpty
        ? await _localByAnyId(localId)
        : (name?.trim().isNotEmpty ?? false)
            ? await _db.queryInstructionSetByName(name!.trim())
            : null;
    final local = await lookupLocal();
    final pendingLocal = local != null &&
        local.pendingSync &&
        !local.cached &&
        !local.pendingDelete;
    if (pendingLocal) {
      // 离线写尚未 drain：绝不能拿本地 uuid 发在线 rollback。
      throw InstructionCommandUnavailable('指令尚未上传到 Hub，暂不能回滚历史版本');
    }
    if (await _bus() == null) {
      throw InstructionCommandUnavailable('历史版本回滚需要在线 Hub');
    }
    final refreshed = await lookupLocal();
    final effective = refreshed ?? local;
    final target = effective != null
        ? _hubTarget(effective)
        : _resolveId(localId);
    try {
      final payload = await _call('instructions.rollback', <String, dynamic>{
        if (target.isNotEmpty)
          'id': target
        else if (name != null && name.trim().isNotEmpty)
          'name': name.trim(),
        'revision': revision,
      });
      _noteWriteSuccess();
      final rolledId = payload['id']?.toString().trim() ?? target;
      final item = rolledId.isNotEmpty
          ? await getById(effective?.id.isNotEmpty == true
              ? effective!.id
              : rolledId)
          : null;
      _bumpRevision();
      if (item != null) return item;
      return InstructionSet.fromHubJson(payload);
    } on InstructionCommandException catch (error) {
      _noteFailure(error);
      if (_busDown(error)) {
        throw InstructionCommandUnavailable('历史版本回滚需要在线 Hub');
      }
      rethrow;
    }
  }

  /// Hub `instructions.changed` 到达时调用：按事件 id 立即失效正文缓存，
  /// delete 直接删 cached 行；其它 op 标记 dirty，并在 bus 可用时强制拉
  /// 一次不带 owner/viewer 的全量 list 重新对齐缓存。
  void applyRemoteChange([Map? data]) {
    _bumpRevision();
    final event = data == null
        ? const <String, dynamic>{}
        : Map<String, dynamic>.from(data);
    final id = (event['id']?.toString() ??
            event['record_id']?.toString() ??
            event['hub_id']?.toString() ??
            '')
        .trim();
    final op = event['op']?.toString().trim().toLowerCase() ?? '';
    _cacheDirty = true;
    final invalidation = op == 'delete' && id.isNotEmpty
        ? _deleteCachedForEvent(id)
        : _invalidateCachedContent(id.isEmpty ? null : id);
    _startRemoteRefresh(invalidation);
  }

  void _startRemoteRefresh([Future<void>? before]) {
    final base = _refreshTask ?? Future<void>.value();
    final task = base.then((_) => _runRemoteRefresh(before));
    _refreshTask = task;
    unawaited(task.whenComplete(() {
      if (identical(_refreshTask, task)) _refreshTask = null;
    }));
  }

  Future<void> _runRemoteRefresh([Future<void>? before]) async {
    try {
      if (before != null) await before;
      final available = await _busAvailableNow();
      await _refreshRemoteCacheIfDirty(available);
    } catch (error) {
      _noteFailure(error);
      debugPrint('InstructionSetService remote refresh failed: $error');
    }
  }

  Future<void> _refreshRemoteCacheIfDirty(bool available) async {
    if (!available || !_cacheDirty || _refreshingRemoteCache) return;
    _refreshingRemoteCache = true;
    try {
      final all = await _remoteList(const <String, dynamic>{});
      await _refreshReadCache(all);
      _cacheDirty = false;
      _startReadCacheHydration();
      // changed 事件对齐成功后必须再通知一次 UI：ChatInputArea 的摘要可能在
      // 对齐时已经加载完成，不通知就会把旧名单当成最新版本一直用下去。
      _noteListSuccess();
      _maybeScheduleAutoDrain();
      _bumpRevision();
    } catch (error) {
      if (_isReadOnlyFallback(error)) _noteFailure(error);
      debugPrint('InstructionSetService remote refresh failed: $error');
    } finally {
      _refreshingRemoteCache = false;
    }
  }

  /// 只在 bus false→true / changed 事件对齐后触发：逐条补空正文，最多并发 4 条。
  /// 绝不在每次 list / listSummaries 里逐条发 get（聊天输入框每次打开都会读）。
  void _startReadCacheHydration() {
    final base = _hydrateTask ?? Future<void>.value();
    final task = base.then((_) => _hydrateReadCache());
    _hydrateTask = task;
    unawaited(task.whenComplete(() {
      if (identical(_hydrateTask, task)) _hydrateTask = null;
    }));
  }

  Future<void> _hydrateReadCache() async {
    if (_hydratingReadCache) return;
    _hydratingReadCache = true;
    try {
      if (!await _busAvailableNow()) return;
      final rows = await _db.queryAllInstructionSets();
      final stale = <InstructionSet>[
        for (final row in rows)
          if (row.cached && !row.pendingDelete && row.content.trim().isEmpty)
            row,
      ];
      if (stale.isEmpty) return;
      final workers = stale.length < 4 ? stale.length : 4;
      var index = 0;
      Future<void> worker() async {
        while (true) {
          final current = index++;
          if (current >= stale.length) return;
          await _hydrateOneCacheRow(stale[current]);
        }
      }

      await Future.wait<void>([
        for (var i = 0; i < workers; i++) worker(),
      ]);
    } catch (error) {
      debugPrint('InstructionSetService cache hydration failed: $error');
    } finally {
      _hydratingReadCache = false;
    }
  }

  Future<void> _hydrateOneCacheRow(InstructionSet row) async {
    final target = _hubTarget(row);
    try {
      final payload = await _call('instructions.get', <String, dynamic>{
        'id': target,
      });
      final item = InstructionSet.fromHubJson(payload);
      if (item.content.trim().isEmpty) return;
      final existing = await _db.queryInstructionSetById(row.id);
      if (existing == null || !existing.cached || existing.pendingDelete) return;
      await _cacheRemoteItem(
        item,
        localId: row.id,
        hubTarget: target,
      );
    } on InstructionCommandException catch (error) {
      if (_isNotFound(error)) await _forgetCached(row.id, target);
      if (_isReadOnlyFallback(error)) _noteFailure(error);
    } on InstructionCommandUnavailable {
      // 补水是后台优化：掉线就保留空正文 cached 行，下次上线再补。
    }
  }

  /// 显式把 SQLite 里的待上送行交给 Hub。
  ///
  /// 读路径不再隐式同步；bus 从不可用翻转为可用时由 `_bus()` 触发一次。
  /// busDown 用指数冷却重试；坏行按行隔离并指数退避，到期后 `_bus()` 会
  /// 重新排程一次 drain；只有权限类（`forbidden` / `invalid_args`）非重试
  /// 错误才把自动重试暂停到「角色恢复 / 新本地写 / 显式重试」为止。
  /// [force] 供管理页「重试同步」与恢复后的排程使用，会清掉行级退避。
  Future<void> drainPending({bool force = false}) async {
    if (_draining) return;
    _draining = true;
    if (force) {
      _drainRetryPaused = false;
      _drainRecoveryAttempted = false;
      _drainFailureCount = 0;
      _nextDrainRetryAt = _now();
      _rowRetryAt.clear();
      _rowFailureCount.clear();
      _forceDrainAttempt = true;
    }
    _drainRequested = false;
    try {
      _DrainSummary summary;
      try {
        summary = await _syncPendingSqlite();
      } catch (error) {
        summary = _DrainSummary(
          error: error,
          retryCooldown: _busDown(error),
          permissionPause: _isPermissionError(error),
        );
      }
      final error = summary.error;
      if (error != null) {
        _lastDrainError = error;
        _noteFailure(error);
        if (summary.retryCooldown || _busDown(error)) {
          // 总线掉线：指数冷却后由 _bus() 自动重试。
          _drainRetryPaused = false;
          _drainFailureCount++;
          _nextDrainRetryAt = _now().add(
            Duration(seconds: _backoffSeconds(_drainFailureCount)),
          );
        } else if (summary.permissionPause || _isPermissionError(error)) {
          // 权限门：本轮停止冷却重发，但绝不永久锁死——成功写 / 成功 list /
          // 新的本地写 / 显式重试都会解除 pause。
          _pauseForPermission();
        } else {
          // 普通不可重试业务错误：坏行已在 _rowRetryAt 退避，到期后由
          // _bus() 重新排程一次 drain，不占用全局冷却。
          _drainRetryPaused = false;
          _drainFailureCount = 0;
          _nextDrainRetryAt =
              _nextRowRetryAt() ?? _now().add(const Duration(seconds: 2));
        }
        debugPrint('InstructionSetService drain failed: $error');
        throw error;
      }
      if (summary.hasSkipped) {
        // 行级退避 / 编辑器占位 / 权限门跳过的行：保留可见错误，按最早
        // retryAt 排下一次 drain；只有权限门仍生效时才保持 pause。
        final statusError = _lastCommandError ?? _lastDrainError;
        _drainRetryPaused = _readOnly &&
            statusError != null &&
            _isPermissionError(statusError);
        _drainFailureCount = 0;
        final rowDue = _nextRowRetryAt();
        _nextDrainRetryAt = _drainRetryPaused
            ? DateTime.fromMillisecondsSinceEpoch(0)
            : summary.blockedByEdit && rowDue == null
                ? _now().add(const Duration(minutes: 5))
                : (rowDue ?? _now());
        return;
      }
      _lastDrainError = null;
      if (!_readOnly) _lastCommandError = null;
      _drainRetryPaused = false;
      _drainRecoveryAttempted = false;
      _nextDrainRetryAt = DateTime.fromMillisecondsSinceEpoch(0);
      _drainFailureCount = 0;
      _rowRetryAt.clear();
      _rowFailureCount.clear();
    } finally {
      _draining = false;
    }
  }

  Future<void> _retryDrain() async {
    try {
      await drainPending();
    } catch (_) {
      // drainPending 已记录可见错误；这里只防 unhandled async error。
    }
  }

  /// 排程一次后台 drain。同一时刻只挂一个任务，避免每次 `_bus()` 都重复发。
  void _scheduleDrain({bool force = false}) {
    if (_draining || _scheduledDrainTask != null) return;
    if (force) _forceDrainAttempt = true;
    final task = _retryDrain();
    _scheduledDrainTask = task;
    unawaited(task.whenComplete(() {
      if (identical(_scheduledDrainTask, task)) _scheduledDrainTask = null;
    }));
  }

  /// 每次 `_bus()` / 成功读之后调用：行退避到期、冷却到期或有新本地写时
  /// 重新排程一次 drain。权限门未解除时保持暂停。
  void _maybeScheduleAutoDrain() {
    if (!_busWasAvailable ||
        _drainRetryPaused ||
        _draining ||
        _scheduledDrainTask != null) {
      return;
    }
    final now = _now();
    final cooldownDue =
        _lastDrainError != null && !_nextDrainRetryAt.isAfter(now);
    final rowDue = _rowRetryAt.values.any((at) => !at.isAfter(now));
    if (!_drainRequested && !cooldownDue && !rowDue) return;
    _scheduleDrain(force: true);
  }

  DateTime? _nextRowRetryAt() {
    DateTime? earliest;
    for (final at in _rowRetryAt.values) {
      if (earliest == null || at.isBefore(earliest)) earliest = at;
    }
    return earliest;
  }

  Future<InstructionDocuments?> _documents() async {
    bool available = false;
    InstructionDocuments? docs;
    try {
      final store = await StoreService.instance.scopeStoreOrNull();
      available = store != null;
      if (store != null) docs = InstructionDocuments(store);
    } on StoreException {
      // 主机离线 / 镜像不可读：不要中断读路径，直接走 SQLite 缓存。
      available = false;
    } catch (_) {
      available = false;
    }
    if (available != _pouchWasAvailable) {
      _pouchWasAvailable = available;
      _bumpRevision();
    }
    return docs;
  }

  Future<bool> _busAvailableNow() async {
    final override = debugCommandAvailableOverride;
    return override != null
        ? await override()
        : (debugCommandCallOverride != null ||
            await InstructionCommandClient.instance.available);
  }

  Future<InstructionCommandClient?> _bus() async {
    final wasAvailable = _busWasAvailable;
    final available = await _busAvailableNow();
    if (available != wasAvailable) {
      _busWasAvailable = available;
      _bumpRevision();
    }
    if (available && !wasAvailable) {
      // 重连后的第一次可用：上送离线写一次，并补一次空正文缓存。
      _drainRetryPaused = false;
      _drainFailureCount = 0;
      _forceDrainAttempt = true;
      try {
        await drainPending();
      } catch (error) {
        // 错误已由 drainPending 记进 _lastDrainError，本地行全部保留；
        // 读路径不能因为上送失败而整页空白。
        _lastDrainError = error;
      }
      // 等本次 / 下一次成功全量 list 写完空正文缓存后再后台补水，
      // 避免 hydrate 与 _refreshReadCache 抢跑；仍只由 false→true 翻转触发一次。
      _hydrateOnNextFullList = true;
      if (_cacheDirty) _startRemoteRefresh();
    }
    if (available) {
      // 坏行退避到期 / 冷却到期 / 新本地写 / 角色恢复都在这里重新排程一次
      // drain，不必等下一次重连或切袋。
      _maybeScheduleAutoDrain();
      if (_cacheDirty && _refreshTask == null) _startRemoteRefresh();
    }
    return available ? InstructionCommandClient.instance : null;
  }

  void _bumpRevision() {
    _revision++;
    notifyListeners();
  }

  Future<Map<String, dynamic>> _call(
    String command,
    Map<String, dynamic> args,
  ) async {
    final override = debugCommandCallOverride;
    final raw = override != null
        ? await override(command, args)
        : await InstructionCommandClient.instance.call(command, args: args);
    return _payload(raw);
  }

  Map<String, dynamic> _payload(Map<String, dynamic> raw) {
    if (raw['ok'] == false) {
      final error = raw['error'];
      final map = error is Map
          ? Map<String, dynamic>.from(error)
          : const <String, dynamic>{};
      throw InstructionCommandException(
        code: map['code']?.toString() ??
            raw['code']?.toString() ??
            'instructions_error',
        message: map['message']?.toString() ??
            raw['error']?.toString() ??
            '指令集命令执行失败',
        retryable: map['retryable'] == true || raw['retryable'] == true,
      );
    }
    final nested = raw['data'];
    if (nested is Map &&
        (nested.containsKey('ok') ||
            nested.containsKey('instructions') ||
            nested.containsKey('revisions'))) {
      final data = Map<String, dynamic>.from(nested);
      if (data['ok'] == false) {
        final error = data['error'];
        final errorMap = error is Map
            ? Map<String, dynamic>.from(error)
            : const <String, dynamic>{};
        throw InstructionCommandException(
          code: errorMap['code']?.toString() ??
              data['code']?.toString() ??
              'instructions_error',
          message: errorMap['message']?.toString() ??
              data['message']?.toString() ??
              data['error']?.toString() ??
              '指令集命令执行失败',
          retryable: errorMap['retryable'] == true || data['retryable'] == true,
        );
      }
      return data;
    }
    return raw;
  }

  bool _busDown(Object error) =>
      error is InstructionCommandUnavailable ||
      (error is InstructionCommandException &&
          (error.retryable ||
              const {
                'unavailable',
                'unsupported_command',
                'unknown_command',
                'retryable',
                'bus_unavailable',
              }.contains(error.code)));

  bool _readFallback(Object error) =>
      _busDown(error) || _isReadOnlyFallback(error);

  /// 角色门 / 参数错误：属于「只读回落」但不是总线掉线，绝不进冷却重试。
  bool _isReadOnlyFallback(Object error) =>
      error is InstructionCommandException &&
      const <String>{'forbidden', 'invalid_args'}.contains(error.code);

  bool _isNonRetryable(Object error) =>
      error is InstructionCommandException &&
      !error.retryable &&
      !_busDown(error);

  bool _isPermissionError(Object error) => _isReadOnlyFallback(error);

  void _noteFailure(Object error) {
    final previous = _lastCommandError;
    if (_readOnly &&
        !_isReadOnlyFallback(error) &&
        previous != null &&
        _isReadOnlyFallback(previous)) {
      // 保留权限门错误，别被后续 busDown 覆盖掉可见状态。
      return;
    }
    _lastCommandError = error;
    if (_isReadOnlyFallback(error)) _readOnly = true;
  }

  void _noteReadSuccess() {
    if (!_readOnly) _lastCommandError = null;
  }

  void _noteWriteSuccess() {
    _readOnly = false;
    _lastCommandError = null;
    _lastSeedError = null;
    // 一次成功写就是设备角色已恢复的最强证据：清掉权限门 pause。
    _drainRetryPaused = false;
    _drainRecoveryAttempted = false;
    _drainFailureCount = 0;
    _nextDrainRetryAt = _now();
  }

  /// 新的本地写必须允许再试一次上送：清掉权限门 pause，下一次 `_bus()`
  /// 就会排程 drain（不在这条写路径里同步重发，避免把整页读打挂）。
  void _noteLocalWrite() {
    _drainRequested = true;
    _drainRetryPaused = false;
    _drainRecoveryAttempted = false;
    _drainFailureCount = 0;
    _nextDrainRetryAt = _now();
    _forceDrainAttempt = true;
  }

  /// 成功 list 说明设备角色从 forbidden 恢复了：每个 pause 周期只自动
  /// 重试一次，避免「写仍被禁但 list 可读」时每次读都重发全量 pending。
  void _noteListSuccess() {
    if (!_drainRetryPaused || _drainRecoveryAttempted) return;
    _noteReadSuccess();
    _drainRecoveryAttempted = true;
    _resumeDrainAfterRecovery();
  }

  void _resumeDrainAfterRecovery() {
    _drainRetryPaused = false;
    _drainFailureCount = 0;
    _nextDrainRetryAt = _now();
    _forceDrainAttempt = true;
    _drainRequested = true;
  }

  void _pauseForPermission() {
    _drainRetryPaused = true;
    _drainRecoveryAttempted = false;
    _drainFailureCount = 0;
    _nextDrainRetryAt = DateTime.fromMillisecondsSinceEpoch(0);
  }

  /// 编辑器打开一条本地行时占位：首次上线 drain 不会把用户正在改的旧
  /// 快照以编辑前正文上送 / 删行。flush 完成后由 [endInstructionEdit]
  /// 释放并排程一次 drain，此时本地行已经是用户的新正文。
  void beginInstructionEdit(String id) {
    final trimmed = id.trim();
    if (trimmed.isNotEmpty) _activeEditIds.add(trimmed);
  }

  /// 同步释放占位，不启动任何后台任务（编辑器 dispose 用）。下一次 `_bus()`
  /// 会按正常状态翻转 / 退避到期逻辑处理待上送行。
  void releaseInstructionEdit(String id) {
    _activeEditIds.remove(id.trim());
  }

  /// flush 完成后释放占位，并立刻把用户的新正文排进 drain。
  Future<void> endInstructionEdit(String id) async {
    releaseInstructionEdit(id);
    if (_activeEditIds.isNotEmpty) return;
    _drainRequested = true;
    _nextDrainRetryAt = _now();
    _forceDrainAttempt = true;
    if (await _busAvailableNow()) await _bus();
  }

  String _resolveId(String id) {
    final trimmed = id.trim();
    return _drainedHubIds[trimmed] ?? trimmed;
  }

  String _hubTarget(InstructionSet item) => item.hubId.trim().isNotEmpty
      ? item.hubId.trim()
      : item.id.trim();

  Future<InstructionSet?> _localByAnyId(String id) async {
    final trimmed = id.trim();
    if (trimmed.isEmpty) return null;
    final direct = await _db.queryInstructionSetById(trimmed);
    if (direct != null) return direct;
    final alias = _drainedHubIds[trimmed];
    if (alias != null && alias.isNotEmpty) {
      final byAlias = await _db.queryInstructionSetById(alias);
      if (byAlias != null) return byAlias;
    }
    for (final row in await _db.queryAllInstructionSets()) {
      if (row.hubId.trim() == trimmed ||
          (alias != null &&
              alias.isNotEmpty &&
              row.hubId.trim() == alias)) {
        return row;
      }
    }
    return null;
  }

  bool _isLocalOnlyPending(InstructionSet? item) =>
      item != null &&
      item.pendingSync &&
      !item.cached &&
      !item.pendingDelete &&
      item.hubId.trim().isEmpty;

  Future<void> _deleteLocalForTarget(String localId, String hubTarget) async {
    final targets = <String>{localId.trim(), hubTarget.trim()}..remove('');
    if (targets.isEmpty) return;
    for (final row in await _db.queryAllInstructionSets()) {
      if (targets.contains(row.id) || targets.contains(row.hubId.trim())) {
        await _db.deleteInstructionSet(row.id);
      }
    }
    _resetRowRetry(localId);
  }

  Future<void> _forgetCached(String localId, String hubTarget) async {
    final targets = <String>{localId.trim(), hubTarget.trim()}..remove('');
    if (targets.isEmpty) return;
    for (final row in await _db.queryAllInstructionSets()) {
      if (row.cached &&
          (targets.contains(row.id) || targets.contains(row.hubId.trim()))) {
        await _db.deleteInstructionSet(row.id);
      }
    }
  }

  Future<void> _deleteCachedForEvent(String id) => _forgetCached(id, id);

  /// 按 changed 事件 id 失效正文；拿不到 id 时全清，避免离线读到旧正文。
  Future<void> _invalidateCachedContent(String? id) async {
    final target = id?.trim() ?? '';
    for (final row in await _db.queryAllInstructionSets()) {
      if (!row.cached || row.pendingDelete || row.content.isEmpty) continue;
      if (target.isNotEmpty &&
          row.id != target &&
          row.hubId.trim() != target) {
        continue;
      }
      await _db.upsertInstructionSet(
        row.copyWith(content: '', bodyPreview: row.bodyPreview ?? '').toRow(),
      );
    }
  }

  int _backoffSeconds(int failures) {
    var shift = failures - 1;
    if (shift < 0) shift = 0;
    if (shift > 8) shift = 8;
    final seconds = 2 * (1 << shift);
    return seconds > 300 ? 300 : seconds;
  }

  void _pauseRow(String id, Object error) {
    final attempts = (_rowFailureCount[id] ?? 0) + 1;
    _rowFailureCount[id] = attempts;
    _rowRetryAt[id] = _now().add(
      Duration(seconds: _backoffSeconds(attempts)),
    );
  }

  void _resetRowRetry(String id) {
    _rowRetryAt.remove(id);
    _rowFailureCount.remove(id);
  }

  bool _isNotFound(Object error) =>
      error is InstructionCommandException &&
      (error.code == 'not_found' ||
          error.message.contains('没有这条指令') ||
          error.message.contains('not found'));

  bool _isNameTaken(Object error) =>
      error is InstructionCommandException &&
      (error.code == 'already_exists' ||
          error.code.contains('taken') ||
          error.code.contains('exists') ||
          error.message.contains('同名') ||
          error.message.contains('已存在') ||
          error.message.contains('already exists'));

  /// Hub 每次成功的全量 `instructions.list` 都是 tombstone 真相源：替换旧集合，
  /// 而不是只累加；CLI / 另一设备重建 builtin 后可以解除本机抑制。
  Future<void> _recordTombstones(
    Map<String, dynamic> payload,
    List<InstructionSet> all,
  ) async {
    final raw = payload['tombstones'];
    final tombstones = raw is List
        ? <String>{
            for (final value in raw)
              if (value.toString().trim().isNotEmpty)
                value.toString().trim(),
          }
        : <String>{};
    final pouchId = await _pouchId();
    if (_hubTombstonePouchId != pouchId) {
      _hubTombstones.clear();
      _hubTombstonePouchId = pouchId;
    }
    _hubTombstones
      ..clear()
      ..addAll(tombstones);
    await _syncLocalTombstoneKey(all);
  }

  Future<void> _syncLocalTombstoneKey(List<InstructionSet> all) async {
    final hubDeleted = _hubTombstones.contains(builtinDistillId);
    final builtinExists = all.any((item) => item.isDistill);
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = await _scopedTombstoneKey();
      final values =
          (prefs.getStringList(key) ?? const <String>[]).toSet();
      if (hubDeleted) {
        if (!values.contains(builtinDistillId)) {
          values.add(builtinDistillId);
          await prefs.setStringList(key, values.toList());
        }
        return;
      }
      // 只有 Hub 明确无 tombstone 且全量列表已含 builtin 才清本地键；
      // 否则保留用户删除 / 尚未播种的状态，避免自动复活。
      if (builtinExists && values.remove(builtinDistillId)) {
        if (values.isEmpty) {
          await prefs.remove(key);
        } else {
          await prefs.setStringList(key, values.toList());
        }
      }
    } catch (_) {
      // 进程内 Hub tombstone 仍然是权威；落盘失败只影响冷启动。
    }
  }

  Future<List<InstructionSet>> _remoteList(
    Map<String, dynamic> args,
  ) async {
    final payload = await _call('instructions.list', args);
    final raw = payload['instructions'];
    final items = raw is List
        ? <InstructionSet>[
            for (final entry in raw)
              if (entry is Map)
                InstructionSet.fromHubJson(Map<String, dynamic>.from(entry)),
          ]
        : <InstructionSet>[];
    if (args.isEmpty) await _recordTombstones(payload, items);
    return items;
  }

  /// 内置存在性判定用不带 owner/viewer 的全量列表：用户把内置改私有或改名后，
  /// 被 viewer 过滤的列表会误判成「不存在」，触发按默认名覆写正文。
  /// 返回本次是否真的播种了内置指令（调用方据此重拉一次全量列表）。
  Future<bool> _maybeSeedBuiltin(List<InstructionSet> all) async {
    final pouchId = await _pouchId();
    if (_builtinCheckedPouches.contains(pouchId) ||
        _builtinSeededPouches.contains(pouchId)) {
      return false;
    }
    if (all.any((item) => item.isDistill) || await _builtinDeleted()) {
      _builtinCheckedPouches.add(pouchId);
      return false;
    }
    try {
      await _seedBuiltinOnline();
      _noteWriteSuccess();
    } catch (error) {
      // 播种失败一律吞掉：列表只读即可，绝不把整页打挂。
      _lastSeedError = error;
      _noteFailure(error);
      debugPrint('InstructionSetService builtin seeding failed: $error');
      if (!_busDown(error)) _builtinCheckedPouches.add(pouchId);
      return false;
    }
    _builtinSeededPouches.add(pouchId);
    _builtinCheckedPouches.add(pouchId);
    return true;
  }

  Future<void> _seedBuiltinOnline() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final item = _builtinEntry(now);
    await _call('instructions.save', <String, dynamic>{
      'name': item.name,
      'content': item.content,
      'desc': '',
      'owner': '',
      'owner_name': '',
      'builtin_id': builtinDistillId,
      'send_on_select': true,
      'create_only': true,
    });
  }

  /// 在线读成功后写 SQLite 读缓存；同名/同 id 的 pending 行绝不被覆盖。
  /// [localId] / [hubTarget] 用于本地行 id 与 Hub id 不一致时保留本地键；
  /// [knownContent] 用于 create/update 成功后立刻缓存本次已知全文。
  Future<InstructionSet> _cacheRemoteItem(
    InstructionSet item, {
    String? localId,
    String? hubTarget,
    String? knownContent,
  }) async {
    final target = (hubTarget?.trim().isNotEmpty ?? false)
        ? hubTarget!.trim()
        : _hubTarget(item);
    final rowId = (localId?.trim().isNotEmpty ?? false)
        ? localId!.trim()
        : item.id.trim();
    final content = (knownContent?.trim().isNotEmpty ?? false)
        ? knownContent!.trim()
        : item.content;
    final normalized = item.copyWith(
      id: rowId,
      content: content,
      bodyPreview: knownContent != null
          ? _preview(content)
          : (item.bodyPreview ?? ''),
      hubId: target,
      pendingSync: false,
      pendingDelete: false,
      cached: false,
    );
    if (target.isEmpty || rowId.isEmpty) return normalized;
    final existing = await _db.queryInstructionSetById(rowId);
    if (existing != null && !existing.cached) return normalized;
    await _writeCacheRow(normalized, existing);
    return normalized;
  }

  Future<void> _writeCacheRow(
    InstructionSet item,
    InstructionSet? existing,
  ) async {
    // name 列 UNIQUE + ConflictAlgorithm.replace：若同名的是一条待上送行 /
    // 墓碑，写缓存会把它整行删掉。宁可少一份缓存，也绝不丢用户写。
    final sameName = await _db.queryInstructionSetByName(item.name);
    if (sameName != null && sameName.id != item.id) return;
    // Hub 改了正文（updated_at / body_preview 变化）时旧正文必须失效；
    // 下次上线 hydrate 用 instructions.get 补全文，绝不拿旧正文冒充新版本。
    final stale = existing != null &&
        (existing.updatedAt != item.updatedAt ||
            (existing.bodyPreview ?? '') != (item.bodyPreview ?? ''));
    final content = item.content.isNotEmpty
        ? item.content
        : (stale ? '' : (existing?.content ?? ''));
    await _db.upsertInstructionSet(
      item
          .copyWith(
            content: content,
            bodyPreview: item.bodyPreview ?? '',
            pendingSync: false,
            pendingDelete: false,
            cached: true,
            hubId: item.hubId.isNotEmpty ? item.hubId : item.id,
          )
          .toRow(),
    );
  }

  /// 每次在线 list 成功都对齐缓存：远端已删的 cached 行要清掉，避免诈尸。
  Future<void> _refreshReadCache(List<InstructionSet> remote) async {
    final rows = await _db.queryAllInstructionSets();
    final byId = <String, InstructionSet>{
      for (final row in rows) row.id: row,
    };
    final remoteIds = <String>{
      for (final item in remote)
        if (item.id.trim().isNotEmpty) item.id.trim(),
    };
    for (final row in rows) {
      if (row.cached &&
          !remoteIds.contains(row.id) &&
          !(row.hubId.trim().isNotEmpty &&
              remoteIds.contains(row.hubId.trim()))) {
        await _db.deleteInstructionSet(row.id);
      }
    }
    for (final item in remote) {
      var existing = byId[item.id];
      if (existing == null || !existing.cached) {
        for (final row in rows) {
          if (row.cached && row.hubId.trim() == item.id.trim()) {
            existing = row;
            break;
          }
        }
      }
      if (existing != null && !existing.cached) continue;
      await _writeCacheRow(
        item.copyWith(
          id: existing?.id ?? item.id,
          bodyPreview: item.bodyPreview ?? '',
          hubId: item.id,
        ),
        existing,
      );
    }
    if (_hydrateOnNextFullList) {
      _hydrateOnNextFullList = false;
      _startReadCacheHydration();
    }
  }

  /// 在线列表仍以 Hub 为准，但尚未上送的本地写必须可见；pendingDelete
  /// 墓碑先抹掉同名远端行，pending 行按 id 覆盖（不再用 ids.contains 过滤）。
  List<InstructionSet> _mergePendingForDisplay(
    List<InstructionSet> remote,
    List<InstructionSet> rows,
  ) {
    final tombstones = <String>{
      for (final row in rows)
        if (row.pendingDelete) ...<String>[
          row.id,
          if (row.hubId.isNotEmpty) row.hubId,
        ],
    };
    final byId = <String, InstructionSet>{};
    for (final item in remote) {
      if (tombstones.contains(item.id) || tombstones.contains(item.hubId)) {
        continue;
      }
      byId[item.id] = item;
    }
    for (final row in rows) {
      if (row.cached || row.pendingDelete || !row.pendingSync) continue;
      byId[row.id] = row;
    }
    return byId.values.toList();
  }

  Future<List<InstructionSet>> _listOffline({
    String? ownerAgentId,
    String? viewerAgentId,
    bool publicOnly = false,
    bool includeContent = true,
  }) async {
    final docs = await _documents();
    if (docs == null) await seedSystemInstructions();
    var rows = await _db.queryAllInstructionSets();
    final byId = <String, InstructionSet>{};
    final hasCache = rows.any((row) => row.cached && !row.pendingDelete);
    // 一旦有 Hub 读缓存，就以 cached + pending 为准：Pouch 镜像可能还留着
    // Hub 已删的旧 record，合回来就是「诈尸」。只有从未在线过（没有缓存）时
    // 才把 docs 当兼容读路径。
    if (docs != null && !hasCache) {
      try {
        final remote = await docs.list(
          ownerAgentId: ownerAgentId,
          viewerAgentId: viewerAgentId,
          publicOnly: publicOnly,
          includeContent: includeContent,
        );
        for (final item in remote) {
          byId[item.id] = item;
        }
      } on StoreException {
        // Pouch 镜像不可读：直接用 SQLite 读缓存，不再退化成空。
      }
    }
    // cached 行 + pending 行为准；pending 按 id 覆盖同 id 的 cached 行。
    for (final row in rows) {
      if (row.cached && !row.pendingDelete) {
        byId[row.id] = row;
      }
    }
    for (final row in rows) {
      if (!row.cached && !row.pendingDelete) {
        byId[row.id] = row;
      }
    }
    final tombstones = <String>{
      for (final row in rows)
        if (row.pendingDelete) ...<String>[
          row.id,
          if (row.hubId.isNotEmpty) row.hubId,
        ],
    };
    for (final id in tombstones) {
      byId.remove(id);
    }
    // docs == null 时 seedSystemInstructions 可能刚插入内置行，重读一次。
    if (docs == null) {
      rows = await _db.queryAllInstructionSets();
      for (final row in rows) {
        byId[row.id] = row;
      }
      for (final id in tombstones) {
        byId.remove(id);
      }
    }
    return _stripContent(
      _filter(
        byId.values.toList(),
        ownerAgentId: ownerAgentId,
        viewerAgentId: viewerAgentId,
        publicOnly: publicOnly,
      ),
      includeContent: includeContent,
    );
  }

  Future<bool> _nameTakenOffline(String name, {String? excludeId}) async {
    final docs = await _documents();
    if (docs != null) {
      try {
        final clash = await docs.getByName(name);
        if (clash != null && clash.id != excludeId) return true;
      } on StoreException {
        // 袋子读不了时只按 SQLite 判重。
      }
    }
    final clash = await _db.queryInstructionSetByName(name);
    return clash != null && clash.id != excludeId && !clash.pendingDelete;
  }

  /// 离线删除要拿到的本地快照：只读 SQLite / 旧 Pouch 兼容记录，不走 Hub。
  Future<InstructionSet?> _localItem(String id) async {
    final local = await _localByAnyId(id);
    if (local != null && !local.pendingDelete) return local;
    final docs = await _documents();
    if (docs == null) return null;
    try {
      return await docs.getById(local != null ? _hubTarget(local) : id);
    } on StoreException {
      return null;
    }
  }

  bool _isLegacyRow(InstructionSet row) =>
      !row.cached &&
      !row.pendingSync &&
      !row.pendingDelete &&
      row.hubId.trim().isEmpty;

  /// 旧版 `_migrateSqlite` 把行写进 Hub records 却没删 SQLite；首次上线 drain
  /// 前用 Hub 全量列表对账，同名 / 同 id 的旧快照直接清理，绝不重复上送。
  Future<bool> _reconcileLegacyRows(
    List<InstructionSet> pending,
    List<InstructionSet> all,
  ) async {
    final remoteIds = <String>{
      for (final item in all)
        if (item.id.trim().isNotEmpty) item.id.trim(),
    };
    final remoteNames = <String>{
      for (final item in all) item.name.trim(),
    };
    var changed = false;
    for (final row in pending) {
      if (_activeEditIds.contains(row.id)) continue;
      if (!_isLegacyRow(row)) continue;
      if (remoteIds.contains(row.id.trim()) ||
          remoteNames.contains(row.name.trim())) {
        await _db.deleteInstructionSet(row.id);
        _resetRowRetry(row.id);
        changed = true;
      }
    }
    return changed;
  }

  /// 上线后把 SQLite 里的离线新写 / 修改 / 墓碑 / 遗留行交给 Hub。
  /// cached 读缓存行绝不参与；恢复分支在同一 drain 内有界重跑（最多 3 轮）。
  Future<_DrainSummary> _syncPendingSqlite() async {
    var changed = false;
    Object? firstError;
    var retryCooldown = false;
    var pauseRetry = false;
    var permissionPause = false;
    var blockedByEdit = false;
    var hasSkipped = false;
    Set<String>? rerunIds;
    try {
      var rows = await _db.queryAllInstructionSets();
      List<InstructionSet> filterPending() => <InstructionSet>[
            for (final row in rows)
              if (!row.cached &&
                  (rerunIds == null || rerunIds.contains(row.id)))
                row,
          ];
      for (var round = 0; round < 3; round++) {
        var pending = filterPending();
        if (round == 0 && pending.any(_isLegacyRow)) {
          try {
            final all = await _remoteList(const <String, dynamic>{});
            changed = await _reconcileLegacyRows(pending, all) || changed;
            rows = await _db.queryAllInstructionSets();
            pending = filterPending();
          } catch (error) {
            _noteFailure(error);
            firstError ??= error;
            if (_busDown(error)) {
              retryCooldown = true;
            } else {
              pauseRetry = true;
              if (_isPermissionError(error)) permissionPause = true;
            }
            break;
          }
        }
        if (pending.isEmpty) break;
        final nextRerunIds = <String>{};
        var busWentDown = false;
        for (final row in pending) {
          if (_activeEditIds.contains(row.id)) {
            // 编辑器正持有这条本地行：绝不用编辑前正文上送 / 删行。
            hasSkipped = true;
            blockedByEdit = true;
            continue;
          }
          final now = _now();
          final retryAt = _rowRetryAt[row.id];
          if (retryAt != null && retryAt.isAfter(now)) {
            hasSkipped = true;
            continue;
          }
          final statusError = _lastCommandError ?? _lastDrainError;
          if (_readOnly &&
              statusError != null &&
              _isNonRetryable(statusError) &&
              !_forceDrainAttempt) {
            // 角色门 / 永久错误未解除：跳过整批，不做自动冷却重发。
            hasSkipped = true;
            continue;
          }
          try {
            final result = await _syncRow(row);
            changed = changed || result.changed;
            if (result.needsRerun) nextRerunIds.add(row.id);
            _resetRowRetry(row.id);
          } catch (error) {
            _noteFailure(error);
            firstError ??= error;
            if (_busDown(error)) {
              retryCooldown = true;
              busWentDown = true;
              break;
            }
            if (_isNonRetryable(error)) {
              pauseRetry = true;
              if (_isPermissionError(error)) permissionPause = true;
              // forbidden / invalid_args 是非重试权限错误；不做指数退避。
              // 其它永久错误按行隔离并指数退避，绝不阻塞后续行。
              if (!_isReadOnlyFallback(error)) _pauseRow(row.id, error);
              continue;
            }
            _pauseRow(row.id, error);
            retryCooldown = true;
          }
        }
        if (busWentDown || nextRerunIds.isEmpty) break;
        rerunIds = nextRerunIds;
        rows = await _db.queryAllInstructionSets();
      }
    } finally {
      _forceDrainAttempt = false;
    }
    if (changed) _bumpRevision();
    return _DrainSummary(
      error: firstError,
      retryCooldown: retryCooldown,
      pauseRetry: pauseRetry,
      permissionPause: permissionPause,
      blockedByEdit: blockedByEdit,
      hasSkipped: hasSkipped,
    );
  }

  Future<_SyncRowResult> _syncRow(InstructionSet row) async {
    if (row.cached) return const _SyncRowResult();
    if (row.pendingDelete) {
      final target = row.hubId.isNotEmpty ? row.hubId : row.id;
      try {
        await _call('instructions.delete', <String, dynamic>{'id': target});
      } on InstructionCommandException catch (error) {
        if (!_isNotFound(error)) rethrow;
        // 远端已删：清掉本地墓碑即可。
      }
      _noteWriteSuccess();
      await _db.deleteInstructionSet(row.id);
      return const _SyncRowResult(changed: true);
    }
    final common = <String, dynamic>{
      'name': row.name,
      'content': row.content,
      'desc': row.description ?? '',
      'owner': row.ownerAgentId,
      'owner_name': row.ownerAgentName,
      if (row.builtinId.isNotEmpty) 'builtin_id': row.builtinId,
      if (row.sendOnSelect != null) 'send_on_select': row.sendOnSelect,
    };
    if (row.hubId.isNotEmpty) {
      // 离线修改已有 Hub 记录：按 id 精确回填，远端已删则不丢本地正文。
      try {
        await _call('instructions.update', <String, dynamic>{
          ...common,
          'id': row.hubId,
          'new_name': row.name,
          'public': row.ownerAgentId.trim().isEmpty,
        });
      } on InstructionCommandException catch (error) {
        if (_isNotFound(error) || _isNameTaken(error)) {
          final renamed = _isNameTaken(error)
              ? await _nextLocalCopyName(row.name, row.id)
              : row.name;
          await _db.upsertInstructionSet(
            row
                .copyWith(
                  name: renamed,
                  hubId: '',
                  pendingSync: true,
                  pendingDelete: false,
                  cached: false,
                )
                .toRow(),
          );
          // 同一 drain 内立即再跑一轮：转 create_only 新写，绝不留在 SQLite。
          return const _SyncRowResult(changed: true, needsRerun: true);
        }
        rethrow;
      }
      _noteWriteSuccess();
      if (row.hubId.trim().isNotEmpty) {
        _drainedHubIds[row.id] = row.hubId.trim();
      }
      await _db.deleteInstructionSet(row.id);
      return const _SyncRowResult(changed: true);
    }
    // 离线新写 / 升级前遗留行：create_only，绝不按 name 覆写远端已有指令。
    Map<String, dynamic> saved;
    try {
      saved = await _call('instructions.save', <String, dynamic>{
        ...common,
        'create_only': true,
      });
    } on InstructionCommandException catch (error) {
      if (_isNameTaken(error)) {
        final renamed = await _nextLocalCopyName(row.name, row.id);
        await _db.upsertInstructionSet(
          row
              .copyWith(
                name: renamed,
                pendingSync: true,
                pendingDelete: false,
                cached: false,
              )
              .toRow(),
        );
        return const _SyncRowResult(changed: true, needsRerun: true);
      }
      rethrow;
    }
    _noteWriteSuccess();
    final savedId = saved['id']?.toString().trim() ?? '';
    if (savedId.isNotEmpty) _drainedHubIds[row.id] = savedId;
    await _db.deleteInstructionSet(row.id);
    return const _SyncRowResult(changed: true);
  }

  /// 同名冲突时给本地副本改名；已带后缀就递增，避免每次 drain 改成同一个名字。
  Future<String> _nextLocalCopyName(String name, String excludeId) async {
    final match = RegExp(r' \(本机副本(?: (\d+))?\)$').firstMatch(name);
    final base = match == null ? name : name.substring(0, match.start);
    final start = match == null
        ? 1
        : (int.tryParse(match.group(1) ?? '') ?? 1) + 1;
    for (var index = start; index < start + 100; index++) {
      final candidate = index == 1
          ? '$base (本机副本)'
          : '$base (本机副本 $index)';
      if (!await _nameTakenOffline(candidate, excludeId: excludeId)) {
        return candidate;
      }
    }
    return '$base (本机副本 ${start + 100})';
  }

  Future<String> _pouchId() async {
    try {
      return (await StoreService.instance.currentPouchId())?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<String> _scopedTombstoneKey() async {
    final pouchId = await _pouchId();
    return pouchId.isEmpty ? _tombstoneKey : '$_tombstoneKey:$pouchId';
  }

  Future<bool> _builtinDeleted() async {
    if (_hubTombstones.contains(builtinDistillId)) return true;
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList(await _scopedTombstoneKey()) ??
              const <String>[])
          .contains(builtinDistillId);
    } catch (_) {
      return false;
    }
  }

  Future<void> _markBuiltinDeleted() async {
    _hubTombstones.add(builtinDistillId);
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = await _scopedTombstoneKey();
      final values = (prefs.getStringList(key) ?? const <String>[]).toSet()
        ..add(builtinDistillId);
      await prefs.setStringList(key, values.toList());
    } catch (_) {
      // 进程内 tombstone 仍然生效；落盘失败只影响冷启动。
    }
  }

  Future<String> canonicalAgentId(String agentId) async {
    final id = agentId.trim();
    if (id.isEmpty) return '';
    final agent = await _db.getRemoteAgentById(id);
    if (agent != null && agent.isPeerAgent) return hubAgentIdOf(agent);
    return hubAgentIdFromRaw(id);
  }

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

  void resetForPouchSwitch() {
    debugResetLegacyMigration();
    _hubTombstones.clear();
    _hubTombstonePouchId = '';
    _builtinCheckedPouches.clear();
    _builtinSeededPouches.clear();
    _lastDrainError = null;
    _lastCommandError = null;
    _lastSeedError = null;
    _readOnly = false;
    _nextDrainRetryAt = DateTime.fromMillisecondsSinceEpoch(0);
    _drainRetryPaused = false;
    _drainRecoveryAttempted = false;
    _drainRequested = false;
    _forceDrainAttempt = false;
    _drainFailureCount = 0;
    _scheduledDrainTask = null;
    _activeEditIds.clear();
    _drainedHubIds.clear();
    _rowRetryAt.clear();
    _rowFailureCount.clear();
    _busWasAvailable = false;
    _pouchWasAvailable = false;
    _cacheDirty = false;
    _hydrateOnNextFullList = false;
    _refreshingRemoteCache = false;
    _hydratingReadCache = false;
    _hydrateTask = null;
    _refreshTask = null;
    // 只清内存态与旧版无前缀的全局键。生产调用点在切换前的 _suspend()，
    // 这里删袋子分桶键会清错袋子；各袋子的 tombstone 必须原样保留。
    unawaited(_clearTombstoneKeys());
    _bumpRevision();
  }

  Future<void> _clearTombstoneKeys() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_tombstoneKey);
    } catch (_) {}
  }

  /// 测试用：新的内存袋子要重新走一次旧数据迁移与内置指令播种。
  @visibleForTesting
  void debugResetLegacyMigration() {
    _legacyMigratedPouches.clear();
  }

  @visibleForTesting
  Future<void> debugClearBuiltinTombstone() async {
    _hubTombstones.clear();
    _hubTombstonePouchId = '';
    _builtinCheckedPouches.clear();
    _builtinSeededPouches.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_tombstoneKey);
      await prefs.remove(await _scopedTombstoneKey());
    } catch (_) {}
  }

  String? _clean(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  String _preview(String content) {
    final flat = content.replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.length <= 120 ? flat : flat.substring(0, 120);
  }
}

class _DrainSummary {
  const _DrainSummary({
    this.error,
    this.retryCooldown = false,
    this.pauseRetry = false,
    this.permissionPause = false,
    this.blockedByEdit = false,
    this.hasSkipped = false,
  });

  final Object? error;
  final bool retryCooldown;
  final bool pauseRetry;
  final bool permissionPause;
  final bool blockedByEdit;
  final bool hasSkipped;
}

class _SyncRowResult {
  const _SyncRowResult({
    this.changed = false,
    this.needsRerun = false,
  });

  final bool changed;
  final bool needsRerun;
}

/// name 已被占用（新建时撞名）。
class InstructionSetNameTaken implements Exception {
  InstructionSetNameTaken(this.name);
  final String name;
  @override
  String toString() => 'An instruction named "$name" already exists. '
      'Use update to modify it, or pick another name.';
}

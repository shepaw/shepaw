import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../models/jade_slip.dart';
import '../peer/services/peer_connection_manager.dart';
import '../storage/host_pouch_documents.dart';
import '../storage/local_store.dart' show StoreException;
import '../storage/slip_scope_documents.dart';
import '../storage/store_protocol.dart';
import 'logger_service.dart';
import 'slip_scope_migration.dart';

/// 玉简业务服务：读写储物袋里的待办。
///
/// 权威只有一份：v3 袋子的 `slip:<id>` / `slip.json`，附件
/// `slip:<id>` / `files/<file>`。
///
/// 这里的路径一律用 v2 的相对路径（`<id>.json`、`<id>/files/<file>`），
/// 映射在 SlipScopeDocuments 里做；地址一律经 docs.uri() 出。
class JadeSlipService {
  JadeSlipService._() {
    // 有人开始订阅 changes 才挂主机事件监听：纯单测 / 内存袋子环境不会因此
    // 去碰连接管理器，也避免重复订阅。
    _changes.onListen = ensureHostChangeSync;
  }
  static final JadeSlipService instance = JadeSlipService._();

  static const _tag = 'JadeSlip';
  static const _uuid = Uuid();

  final _log = LoggerService();
  final _changes = StreamController<void>.broadcast();

  StreamSubscription<PeerControlEvent>? _hostSub;
  bool _hostSyncStarted = false;

  /// 主机把工作流终态回写进玉简后发 `slip.changed`，这里重读那一条并通知 UI。
  ///
  /// 只订阅一次；失败（比如还没配对）也不影响本地读写，下次订阅仍可重试。
  void ensureHostChangeSync() {
    if (_hostSyncStarted || _hostSub != null) return;
    _hostSyncStarted = true;
    try {
      _hostSub = PeerConnectionManager.instance.controlEvents.listen(
        _onControlEvent,
        onError: (Object e) {
          _log.warning('host control stream: $e', tag: _tag);
        },
      );
    } catch (e) {
      // 订阅没挂上：放开标记，下一个订阅者（或下次 onListen）再试。
      _hostSyncStarted = false;
      _log.warning('cannot subscribe to host control events: $e', tag: _tag);
    }
  }

  void _onControlEvent(PeerControlEvent event) {
    if (event.type != 'slip.changed') return;
    if (!PeerConnectionManager.instance.acceptsBusinessFrom(event.peerId)) {
      return;
    }
    final slipId = (event.data['slip_id'] as String? ?? '').trim();
    if (slipId.isEmpty) return;
    unawaited(refreshFromHost(slipId));
  }

  /// 测试用：直接灌一条主机控制帧，验证回写通知链路。
  @visibleForTesting
  void debugHandleHostEvent(Map<String, dynamic> data) =>
      _onControlEvent(PeerControlEvent(peerId: 'host', data: data));

  /// 主机权威副本刚被改过：重读并刷新内存快照，然后通知列表/详情。
  /// 读失败（主机离线等）静默忽略 —— 回写失败不该影响 UI 正常使用。
  Future<void> refreshFromHost(String id) async {
    final trimmed = id.trim();
    if (trimmed.isEmpty) return;
    try {
      final docs = await _docs();
      // 主机直接写了权威副本，本地读缓存可能还是旧字节。
      docs.invalidate('$trimmed.json');
      final slip = await _readSlip(
        docs,
        '$trimmed.json',
        forceSnapshot: true,
      );
      if (slip != null) _notify();
    } catch (e) {
      _log.warning('refresh slip $trimmed after host change: $e', tag: _tag);
    }
  }

  /// 测试用：解绑主机事件监听，避免跨用例串味。
  @visibleForTesting
  void debugResetHostChangeSync() {
    unawaited(_hostSub?.cancel());
    _hostSub = null;
    _hostSyncStarted = false;
  }

  /// 最近一次在某个 `deviceId` 上读到或写入的玉简内存快照（id -> JadeSlip）。
  /// 供 `childrenOf` / 详情页秒开复用，避免点击详情时再做整表扫描。
  String? _snapshotDeviceId;
  final Map<String, JadeSlip> _snapshotById = <String, JadeSlip>{};

  /// 刚删掉的 id。进行中的列表回包还拿着旧字节时，不能把它们塞回快照。
  /// 之后一次没被打断的列表如果又读到这条（从回收站恢复），再把它放开。
  final Set<String> _deletedIds = <String>{};
  bool _snapshotComplete = false;
  int _mutationEpoch = 0;
  final Map<String, Future<void>> _writeChains = <String, Future<void>>{};

  /// 测试注入：整个读写面换掉（用内存 scope 传输）。
  @visibleForTesting
  HostPouchDocuments Function()? debugDocuments;

  /// 每次取流都补一次主机订阅：广播流的 onListen 只在 0→1 时触发，第一次
  /// 订阅失败（比如连接管理器还没起来）时，后来的页面要靠这里重试。
  Stream<void> get changes {
    ensureHostChangeSync();
    return _changes.stream;
  }

  /// 按玉简 id 串行化读改写事务，防止连续勾选/编辑并发覆盖（lost update）。
  Future<T> _serializeBySlip<T>(String id, Future<T> Function() action) {
    final key = id.trim();
    final prev = _writeChains[key] ?? Future<void>.value();
    final completer = Completer<T>();
    late final Future<void> current;
    current = prev.catchError((_) {}).then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    }).whenComplete(() {
      if (identical(_writeChains[key], current)) {
        _writeChains.remove(key);
      }
    });
    _writeChains[key] = current;
    return completer.future;
  }

  /// 若内存快照里已有该玉简，同步返回（用于详情页首帧零等待渲染）。
  JadeSlip? peekById(String id) {
    final trimmed = id.trim();
    if (trimmed.isEmpty) return null;
    return _snapshotById[trimmed];
  }

  /// 若内存已完成过整表扫描，直接同步返回子简列表。
  List<JadeSlip>? peekChildrenOf(String id) {
    if (!_snapshotComplete) return null;
    final trimmed = id.trim();
    if (trimmed.isEmpty) return const [];
    final children =
        _snapshotById.values.where((s) => s.parentId == trimmed).toList();
    children.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return children;
  }

  /// 若内存已完成过整表扫描，直接基于最新快照计算筛选列表（零网络往返）。
  List<JadeSlip>? peekList({
    JadeSlipStatus? status,
    String? query,
    bool includeArchived = false,
  }) {
    if (!_snapshotComplete) return null;
    var list = _snapshotById.values.toList();
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return _filterSlips(
      list,
      status: status,
      query: query,
      includeArchived: includeArchived,
    );
  }

  List<JadeSlip> _filterSlips(
    List<JadeSlip> list, {
    JadeSlipStatus? status,
    String? query,
    bool includeArchived = false,
  }) {
    var out = list;
    if (!includeArchived) {
      out = out.where((s) => s.status != JadeSlipStatus.archived).toList();
    }
    if (status != null) {
      out = out.where((s) => s.status == status).toList();
    }
    final q = query?.trim().toLowerCase() ?? '';
    if (q.isNotEmpty) {
      out = out.where((s) {
        if (s.title.toLowerCase().contains(q)) return true;
        if (s.body.toLowerCase().contains(q)) return true;
        return s.items.any((i) => i.text.toLowerCase().contains(q));
      }).toList();
    }
    return out;
  }

  void resetForPouchSwitch() {
    _snapshotDeviceId = null;
    _snapshotById.clear();
    _deletedIds.clear();
    _snapshotComplete = false;
    _mutationEpoch++;
    _notify();
  }

  void _syncDeviceSnapshot(String deviceId) {
    if (_snapshotDeviceId != deviceId) {
      _snapshotDeviceId = deviceId;
      _snapshotById.clear();
      _snapshotComplete = false;
    }
  }

  void _putSnapshot(JadeSlip slip, {bool force = false}) {
    if (_deletedIds.contains(slip.id)) {
      // 普通回读不能把刚删的记录塞回来。主机明确推过来的新副本
      // （例如从回收站恢复）才放开。
      if (!force) return;
      _deletedIds.remove(slip.id);
    }
    _syncDeviceSnapshot(slip.deviceId);
    final existing = _snapshotById[slip.id];
    // 防御并发旧读回包覆盖刚写入的新快照。
    // force：主机回写是权威更新，即使设备时钟有偏差也要收下。
    if (!force && existing != null && existing.updatedAt > slip.updatedAt) {
      return;
    }
    _snapshotById[slip.id] = slip;
  }

  void _replaceFullSnapshot(
    String deviceId,
    Iterable<JadeSlip> slips, {
    required bool allowPrune,
  }) {
    _syncDeviceSnapshot(deviceId);
    final incomingIds = <String>{};
    for (final s in slips) {
      incomingIds.add(s.id);
      _putSnapshot(s);
    }
    if (allowPrune) {
      _snapshotById.removeWhere((id, _) => !incomingIds.contains(id));
    }
    _snapshotComplete = true;
  }

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  /// 权威在哪台设备、怎么读写。
  ///
  /// 每次操作解析一次（要读 PouchSession），所以调用方解析后往下传，
  /// 不要在循环里反复取。
  Future<HostPouchDocuments> _docs() async {
    final injected = debugDocuments;
    if (injected != null) return injected();
    return HostPouchDocumentsFactory.resolve();
  }

  /// v2 本机 `slips/<device>/…` → v3 `slip:<id>` 的一次性导入。
  ///
  /// 只在这个读写面确实是 v3 scope（[SlipScopeDocuments]）时跑：测试注入的
  /// 本机 store、以及还没切 v3 的机器都不该去碰袋子。
  Future<void> _ensureSlipScopeMigration(HostPouchDocuments docs) async {
    // 测试注入的读写面不代表真实袋子，不去扫本机存量。
    if (debugDocuments != null) return;
    if (docs is! SlipScopeDocuments) return;
    await SlipScopeMigration.ensure();
  }

  Future<JadeSlip?> _readSlip(
    HostPouchDocuments docs,
    String path, {
    String? knownHash,
    int? knownSize,
    bool forceSnapshot = false,
  }) async {
    try {
      final bytes = await docs.read(
        StoreSpace.slips,
        path,
        knownHash: knownHash,
        knownSize: knownSize,
      );
      if (bytes == null) return null;
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) return null;
      final slip = JadeSlip.fromJson(
        decoded.cast<String, dynamic>(),
        deviceId: docs.deviceId,
      );
      if (slip.id.isEmpty) return null;
      // 旧记录里可能嵌着别的设备 id；权威已统一，读出来就归一。
      final normalized = slip.deviceId == docs.deviceId
          ? slip
          : slip.copyWith(deviceId: docs.deviceId);
      _putSnapshot(normalized, force: forceSnapshot);
      return normalized;
    } on HostOfflineException {
      rethrow; // 「连不上主机」不能降级成「这条简不存在」。
    } catch (e) {
      _log.warning('read slip ${docs.deviceId}/$path: $e', tag: _tag);
      return null;
    }
  }

  Future<JadeSlip?> _readCurrentOrFetch(String id) async {
    final trimmed = id.trim();
    if (trimmed.isEmpty) return null;
    final docs = await _docs();
    await _ensureSlipScopeMigration(docs);
    if (_snapshotDeviceId == docs.deviceId) {
      final cached = _snapshotById[trimmed];
      if (cached != null) return cached;
    }
    return _readSlip(docs, '$trimmed.json');
  }

  /// 读–改–写带版本重试：主机侧 `slips::mutate_slip` 同样最多 3 次。
  ///
  /// `SlipScopeDocuments.writeBytes` 是「meta 取版本 → commit 带
  /// expected_version」的单次 CAS；主机 / 另一台设备 / 工作流终态回写只要在
  /// 这两帧之间改过同一条 `slip.json`，commit 就回 `version_conflict`。以前
  /// 这里没有重试，编辑页直接把异常变成「保存失败」。
  ///
  /// 重试不是拿旧的整份快照硬盖：重读权威副本，只把本次相对「调用方手里的
  /// 基准」改过的顶层字段重新贴上去，其余字段保留主机刚写的（工作流终态、
  /// 别的设备勾的清单），避免把并发改动吃掉。
  Future<JadeSlip> _writeAndNotify(
    HostPouchDocuments docs,
    JadeSlip next,
  ) async {
    if (next.title.trim().isEmpty) {
      throw ArgumentError('jade slip title cannot be empty');
    }
    final cached =
        _snapshotDeviceId == docs.deviceId ? _snapshotById[next.id] : null;
    // 换设备 / 冷启动后可能没有内存快照：补读一份当前权威副本当基准，
    // 否则冲突重试时无从判断哪些字段是本次改的。
    final base = cached ?? await _readSlip(docs, '${next.id}.json');
    final changedKeys = _changedTopLevelKeys(base, next);
    // 状态锁只看「本次相对基准有没有动清单」，必须在重试循环外算一次。
    // 若拿重读回来的权威副本再比一次，主机刚回写的终态 / 清单会被误判成
    // 「人动了清单」，从而把 flow_status 锁清掉。
    // 按内容比（与主机 `item_signature` 同一口径），不能按对象身份：调用方
    // 手里的玉简可能是另一次解码出来的同值副本。
    final touchedItems =
        base != null && _itemSignature(base) != _itemSignature(next);
    JadeSlip? fresh;
    for (var attempt = 0;; attempt++) {
      final effective = fresh == null
          ? next
          : _reapplyChanges(fresh, next, changedKeys, base, docs.deviceId);
      // 契约版本必须在本次尝试里以「当前权威副本」为基准重算：第一次写
      // 若因版本冲突没落盘，那次算出的升版和事件也不存在，重试必须照样
      // 补上；同时基线版本只能取权威副本，不能用调用方可能过期的 next。
      final reference = fresh ?? base;
      final slip = _composeWrite(docs, effective, reference, touchedItems);
      _mutationEpoch++;
      try {
        await _writeSlip(docs, slip);
      } on StoreException catch (e) {
        if (e.code != StoreError.versionConflict || attempt >= 2) rethrow;
        // 版本被别人推进了：丢掉读缓存，拿最新副本再合一次。
        docs.invalidate('${next.id}.json');
        fresh = await _readSlip(
          docs,
          '${next.id}.json',
          forceSnapshot: true,
        );
        if (fresh == null) rethrow;
        continue;
      }
      _notify();
      return slip;
    }
  }

  /// 本次写相对基准改了哪些顶层字段（按 JSON 值比，不按对象身份）。
  static Set<String> _changedTopLevelKeys(JadeSlip? base, JadeSlip next) {
    final before = base?.toJson() ?? <String, dynamic>{};
    final after = next.toJson();
    final keys = <String>{...before.keys, ...after.keys};
    return <String>{
      for (final key in keys)
        if (jsonEncode(before[key]) != jsonEncode(after[key])) key,
    };
  }

  /// 把改动重新贴到重读回来的权威副本上；其余字段一律以权威副本为准。
  ///
  /// 日志型数组（事件 / 留言 / 决定 / 交接 / 附件）和清单都不能整份替换：
  /// 版本冲突期间主机可能刚追加了事件或勾了另一项，整份覆盖会把它们抹掉。
  /// 按 id 合并：主机新增的留着、用户改过的用本次的、用户相对基准删掉的移除。
  /// `contract_version` 是权威版本号，绝不能被调用方的过期快照盖回去。
  static JadeSlip _reapplyChanges(
    JadeSlip fresh,
    JadeSlip next,
    Set<String> changedKeys,
    JadeSlip? base,
    String deviceId,
  ) {
    final merged = <String, dynamic>{...fresh.toJson()};
    final after = next.toJson();
    final before = base?.toJson() ?? <String, dynamic>{};
    for (final key in changedKeys) {
      if (key == 'contract_version') continue;
      if (!after.containsKey(key)) {
        merged.remove(key);
        continue;
      }
      final value = after[key];
      final current = merged[key];
      final original = before[key];
      if (value is List && current is List) {
        if (key == 'items') {
          merged[key] = _mergeItems(
            current,
            value,
            original is List ? original : const <dynamic>[],
          );
        } else if (_appendOnlyKeys.contains(key)) {
          merged[key] = _mergeAppendOnly(
            current,
            value,
            original is List ? original : const <dynamic>[],
          );
        } else {
          merged[key] = value;
        }
      } else {
        merged[key] = value;
      }
    }
    return JadeSlip.fromJson(merged, deviceId: deviceId);
  }

  static const _appendOnlyKeys = <String>{
    'events',
    'comments',
    'decisions',
    'handoffs',
    'attachments',
  };

  static Object? _idOf(Object? entry) => entry is Map ? entry['id'] : null;

  /// 只追加的日志：以权威副本为主，补上本次新增的，去掉用户删掉的。
  static List<dynamic> _mergeAppendOnly(
    List<dynamic> fresh,
    List<dynamic> next,
    List<dynamic> before,
  ) {
    final beforeIds = before.map(_idOf).whereType<String>().toSet();
    final nextIds = next.map(_idOf).whereType<String>().toSet();
    final freshIds = fresh.map(_idOf).whereType<String>().toSet();
    final out = <dynamic>[];
    for (final entry in fresh) {
      final id = _idOf(entry);
      if (id is String && beforeIds.contains(id) && !nextIds.contains(id)) {
        continue; // 基准里有、本次删掉的
      }
      out.add(entry);
    }
    for (final entry in next) {
      final id = _idOf(entry);
      if (id == null || (!beforeIds.contains(id) && !freshIds.contains(id))) {
        out.add(entry); // 本次新增（没有 id 的条目无法判重，保守保留）
      }
    }
    return out;
  }

  /// 清单：用户改过的项覆盖权威副本，主机并发新增的项保留，用户删除的移除。
  static List<dynamic> _mergeItems(
    List<dynamic> fresh,
    List<dynamic> next,
    List<dynamic> before,
  ) {
    final beforeIds = before.map(_idOf).whereType<String>().toSet();
    final pending = <String, dynamic>{};
    for (final entry in next) {
      final id = _idOf(entry);
      if (id is String) pending[id] = entry;
    }
    final out = <dynamic>[];
    for (final entry in fresh) {
      final id = _idOf(entry);
      if (id is String && pending.containsKey(id)) {
        out.add(pending.remove(id)); // 用户改过这一项
      } else if (id is String && beforeIds.contains(id)) {
        // 基准里有、本次删掉的
      } else {
        out.add(entry); // 主机并发新增
      }
    }
    out.addAll(pending.values); // 用户新增的项
    return out;
  }

  static List<String> _contractDiff(JadeSlip? before, JadeSlip after) {
    if (before == null) return const <String>[];
    return <String>[
      for (final field in const ['goal', 'constraints', 'done_when'])
        if (_contractValue(before, field) != _contractValue(after, field)) field,
    ];
  }

  static String _contractValue(JadeSlip slip, String field) => switch (field) {
        'goal' => slip.goal.trim(),
        'constraints' => slip.constraints.trim(),
        'done_when' => slip.doneWhen.trim(),
        _ => '',
      };

  JadeSlip _composeWrite(
    HostPouchDocuments docs,
    JadeSlip next,
    JadeSlip? prev,
    bool touchedItems,
  ) {
    var now = DateTime.now().millisecondsSinceEpoch;
    if (prev != null && now <= prev.updatedAt) {
      now = prev.updatedAt + 1;
    }
    // 人动了清单（勾选 / 验收 / 退回 / 阻塞 / 增删项）就把工作流终态的状态锁
    // 交回清单派生：否则「待验收」会一直压住用户刚做的改动。
    // 只改标题、预设输入、flowRuns 时保留锁。touchedItems 由调用方在重试
    // 循环外按基准算好，重试时不能重算。
    // 契约版本 delta 基于「权威基准 → 本次要写的内容」算，基线版本也取权威
    // 基准；这样重试时既不会漏升版，也不会把主机的新版本回退成过期值。
    final contractChanged = _contractDiff(prev, next);
    final bump = contractChanged.isNotEmpty;
    final from = (prev ?? next).contractVersion;
    final to = from + 1;
    final names = <String>[
      for (final field in contractChanged)
        switch (field) {
          'goal' => 'goal',
          'constraints' => 'constraints',
          'done_when' => 'done_when',
          _ => field,
        },
    ];
    return next
        .copyWith(
          title: next.title.trim(),
          deviceId: docs.deviceId,
          updatedAt: now,
          flowStatus: touchedItems ? '' : null,
          contractVersion: bump ? to : null,
          events: bump
              ? [
                  ...next.events,
                  _event(
                    kind: 'contract_changed',
                    text: '修改了 ${names.join('、')}（v$from → v$to）',
                  ),
                ]
              : null,
        )
        .withDerivedStatus(updatedAt: now);
  }

  /// 把上一版提交快照归档到 item.submissions（按 rev 去重、最多留 20 版），
  /// 与主机 archive_submission 同口径。
  static List<JadeSlipSubmission> _archivedSubmissions(JadeSlipItem item) {
    final previous = item.submission;
    if (previous == null) return item.submissions;
    final out = <JadeSlipSubmission>[
      ...item.submissions.where((s) => s.rev != previous.rev),
      previous,
    ];
    return out.length > 20 ? out.sublist(out.length - 20) : out;
  }

  static String _itemSignature(JadeSlip slip) => jsonEncode([
        for (final item in slip.items)
          [item.id, item.text, item.state.name, item.cancelledReason],
      ]);

  Future<void> _writeSlip(HostPouchDocuments docs, JadeSlip slip) async {
    // 列表上正在打开的编辑页在 dispose 时会再写一次。删除已经落盘后
    // 这次写会把记录救回来，所以直接拒绝。
    if (_deletedIds.contains(slip.id)) {
      throw StateError('jade slip deleted: ${slip.id}');
    }
    final normalized = slip.copyWith(deviceId: docs.deviceId);
    final bytes = Uint8List.fromList(
      utf8.encode(
          const JsonEncoder.withIndent('  ').convert(normalized.toJson())),
    );
    await docs.writeBytes(StoreSpace.slips, slip.relPath, bytes);
    _putSnapshot(normalized);
  }

  /// 列出主机上的玉简。主机不可达时抛 [HostOfflineException]。
  Future<List<JadeSlip>> list({
    JadeSlipStatus? status,
    String? query,
    bool includeArchived = false,
  }) async {
    final docs = await _docs();
    await _ensureSlipScopeMigration(docs);
    final epochBefore = _mutationEpoch;
    final entries = await docs.list(StoreSpace.slips);
    final recordEntries = [
      for (final entry in entries)
        // 顶层同时有 `<id>.json` 记录和 `<id>/files/…` 附件目录。
        if (!entry.isDir && JadeSlip.isRecordPath(entry.path)) entry,
    ];
    final loaded = await Future.wait([
      for (final entry in recordEntries)
        _readSlip(
          docs,
          entry.path,
          knownHash: entry.sha256.isEmpty ? null : entry.sha256,
          knownSize: entry.size,
        ),
    ]);
    var list = <JadeSlip>[
      for (final slip in loaded)
        if (slip != null) slip,
    ];
    final stable = _mutationEpoch == epochBefore;
    if (stable) {
      // 这次列表没有和删除交错。主机上还在的，视为从回收站恢复。
      final live = <String>{for (final slip in list) slip.id};
      _deletedIds.removeWhere(live.contains);
    } else {
      list = [
        for (final slip in list)
          if (!_deletedIds.contains(slip.id)) slip,
      ];
    }
    _replaceFullSnapshot(
      docs.deviceId,
      list,
      allowPrune: stable,
    );
    // 用合并后的最新快照构造返回列表，防止 list 期间发生的写入被旧读回包覆盖。
    if (_snapshotDeviceId == docs.deviceId) {
      list = _snapshotById.values.toList();
    }
    if (!stable) {
      list = [
        for (final slip in list)
          if (!_deletedIds.contains(slip.id)) slip,
      ];
    }
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return _filterSlips(
      list,
      status: status,
      query: query,
      includeArchived: includeArchived,
    );
  }

  Future<int> countOpen() async {
    final all = await list();
    return all.where((s) => s.isOpen).length;
  }

  /// 按 id 取一条。直接读 `slips/<主机>/<id>.json`，不列全目录 —— 主机离线时
  /// 还能从读缓存里把看过的那条打开（只读）。
  ///
  /// 主机不可达且无缓存时抛 [HostOfflineException]。
  Future<JadeSlip?> getById(String id) async {
    final trimmed = id.trim();
    if (trimmed.isEmpty) return null;
    if (_deletedIds.contains(trimmed)) return null;
    final docs = await _docs();
    await _ensureSlipScopeMigration(docs);
    final slip = await _readSlip(docs, '$trimmed.json');
    if (slip == null &&
        _snapshotDeviceId == docs.deviceId &&
        _snapshotById.remove(trimmed) != null) {
      _notify();
    }
    return slip;
  }

  Future<List<JadeSlip>> childrenOf(String id) async {
    final trimmed = id.trim();
    if (trimmed.isEmpty) return const [];
    final docs = await _docs();
    if (_snapshotComplete && _snapshotDeviceId == docs.deviceId) {
      final cached = peekChildrenOf(trimmed);
      if (cached != null) return cached;
    }
    final all = await list(includeArchived: true);
    return all.where((s) => s.parentId == trimmed).toList();
  }

  /// 把父简上的一项拆成一条子简。子简记住父简和来源事项。
  Future<JadeSlip> splitItem({
    required String id,
    required String itemId,
  }) async {
    final parent = await getById(id);
    if (parent == null) throw StateError('jade slip not found: $id');
    JadeSlipItem? item;
    for (final candidate in parent.items) {
      if (candidate.id == itemId) item = candidate;
    }
    if (item == null) throw StateError('jade slip item not found: $itemId');
    if (item.childSlipId.isNotEmpty) {
      final existing = await getById(item.childSlipId);
      if (existing != null) return existing;
    }
    final child = await create(
      title: item.text,
      parentId: parent.id,
      sourceItemId: item.id,
      assigneeAgentId: item.assigneeAgentId,
      assigneeAgentName: item.assigneeAgentName,
    );
    await _mapItem(
      parent.id,
      item.id,
      (current) => current.copyWith(childSlipId: child.id),
    );
    return child;
  }

  Future<JadeSlip> create({
    required String title,
    String body = '',
    String goal = '',
    String constraints = '',
    String doneWhen = '',
    List<JadeSlipItem>? items,
    JadeSlipPriority priority = JadeSlipPriority.none,
    String assigneeAgentId = '',
    String assigneeAgentName = '',
    int? dueAtMs,
    String sourceInstructionId = '',
    String parentId = '',
    String sourceItemId = '',
    List<String> tags = const [],
    bool parseMarkdownItems = true,
  }) async {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      throw ArgumentError('jade slip title cannot be empty');
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final parsed = parseMarkdownItems
        ? JadeSlip.itemsFromMarkdown(body)
        : const <JadeSlipItem>[];
    final merged = <JadeSlipItem>[
      ...?items,
      ...parsed.where(
        (p) => !(items ?? const []).any((i) => i.text == p.text),
      ),
    ];
    final docs = await _docs();
    final slip = JadeSlip(
      id: _uuid.v4(),
      title: trimmedTitle,
      body: body.trim(),
      goal: goal.trim(),
      constraints: constraints.trim(),
      doneWhen: doneWhen.trim(),
      items: merged,
      priority: priority,
      assigneeAgentId: assigneeAgentId.trim(),
      assigneeAgentName: assigneeAgentName.trim(),
      dueAtMs: dueAtMs,
      tags: tags,
      sourceInstructionId: sourceInstructionId.trim(),
      parentId: parentId.trim(),
      sourceItemId: sourceItemId.trim(),
      deviceId: docs.deviceId,
      createdAt: now,
      updatedAt: now,
    ).withDerivedStatus();
    _mutationEpoch++;
    await _writeSlip(docs, slip);
    _notify();
    return slip;
  }

  Future<JadeSlip> update(JadeSlip next) {
    if (next.title.trim().isEmpty) {
      throw ArgumentError('jade slip title cannot be empty');
    }
    return _serializeBySlip(next.id, () async {
      final docs = await _docs();
      return _writeAndNotify(docs, next);
    });
  }

  Future<JadeSlip> setItemDone({
    required String id,
    required String itemId,
    required bool done,
    String actorId = '',
    String actorName = '',
    String sessionId = '',
  }) =>
      _serializeBySlip(id, () async {
        final slip = await _readCurrentOrFetch(id);
        if (slip == null) {
          throw StateError('jade slip not found: $id');
        }
        final now = DateTime.now().millisecondsSinceEpoch;
        final target = slip.items.firstWhere(
          (e) => e.id == itemId,
          orElse: () => JadeSlipItem(id: itemId, text: ''),
        );
        final submission = done
            ? JadeSlipSubmission(
                rev: (target.submission?.rev ?? 0) + 1,
                summary: '通过勾选提交',
                submittedBy: actorId,
                sessionId: sessionId,
                submittedAt: now,
                supersedesRev: target.submission?.rev,
                contractVersion: slip.contractVersion,
              )
            : null;
        final items = [
          for (final item in slip.items)
            if (item.id == itemId)
              item.copyWith(
                state:
                    done ? JadeSlipItemState.submitted : JadeSlipItemState.open,
                blockedReason: '',
                returnReason: '',
                submission: submission,
                actorId: actorId.isEmpty ? null : actorId,
                actorName: actorName.isEmpty ? null : actorName,
                sessionId: sessionId.isEmpty ? null : sessionId,
                updatedAt: now,
              )
            else
              item,
        ];
        if (items.every((e) => e.id != itemId)) {
          throw StateError('jade slip item not found: $itemId');
        }
        final changed = items.firstWhere((e) => e.id == itemId);
        final docs = await _docs();
        return _writeAndNotify(
          docs,
          slip.copyWith(
            items: items,
            events: [
              ...slip.events,
              _event(
                kind: done ? 'submitted' : 'reopened',
                text: done ? '提交「${changed.text}」' : '重新打开「${changed.text}」',
                itemId: itemId,
                actorId: actorId,
                actorName: actorName,
              ),
            ],
          ),
        );
      });

  Future<JadeSlip> _mapItem(
    String id,
    String itemId,
    JadeSlipItem Function(JadeSlipItem item) change, {
    JadeSlipEvent? event,
  }) =>
      _serializeBySlip(id, () async {
        final slip = await _readCurrentOrFetch(id);
        if (slip == null) throw StateError('jade slip not found: $id');
        var found = false;
        final items = <JadeSlipItem>[];
        for (final item in slip.items) {
          if (item.id == itemId) {
            found = true;
            items.add(change(item));
          } else {
            items.add(item);
          }
        }
        if (!found) throw StateError('jade slip item not found: $itemId');
        final docs = await _docs();
        return _writeAndNotify(
          docs,
          slip.copyWith(
            items: items,
            events: event == null ? slip.events : [...slip.events, event],
          ),
        );
      });

  /// 人验收某一项。Agent 的勾选只表示已提交。
  Future<JadeSlip> acceptItem({
    required String id,
    required String itemId,
    String actorId = '',
    String actorName = '',
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final slip = await _mapItem(
      id,
      itemId,
      (item) => item.copyWith(
        state: JadeSlipItemState.accepted,
        actorId: actorId,
        actorName: actorName,
        blockedReason: '',
        returnReason: '',
        updatedAt: now,
      ),
      event: _event(
        kind: 'accepted',
        text: '验收通过',
        itemId: itemId,
        actorId: actorId,
        actorName: actorName,
      ),
    );
    await _rollupAcceptedChild(slip);
    return (await getById(id)) ?? slip;
  }

  /// 没有清单的子简整条验收。有清单时仍逐项验收。
  Future<JadeSlip> acceptWhole({
    required String id,
    String actorId = '',
    String actorName = '',
  }) async {
    final slip = await getById(id);
    if (slip == null) throw StateError('jade slip not found: $id');
    if (slip.items.isEmpty) {
      final done = await update(slip.copyWith(status: JadeSlipStatus.done));
      await _rollupAcceptedChild(done);
      return (await getById(id)) ?? done;
    }
    var current = slip;
    var acceptedAny = false;
    for (final item in slip.items) {
      if (item.state == JadeSlipItemState.submitted) {
        current = await acceptItem(
          id: id,
          itemId: item.id,
          actorId: actorId,
          actorName: actorName,
        );
        acceptedAny = true;
      }
    }
    // 没有待验收项、清单也已收完、却挂着工作流的「待验收」锁（清单早已收完
    // 又跑了一次）：整条验收就是确认这次运行结果。显式标 done，由
    // withDerivedStatus 放锁，与主机 `slip accept` 同一规则。
    if (!acceptedAny &&
        current.flowStatus == 'needs_review' &&
        !current.hasOpenItems) {
      current = await update(current.copyWith(
        status: JadeSlipStatus.done,
        events: [
          ...current.events,
          _event(
            kind: 'accepted',
            text: '验收工作流结果',
            actorId: actorId,
            actorName: actorName,
          ),
        ],
      ));
    }
    return current;
  }

  /// 子简验收通过后，父简上对应事项变为已提交，等人在父简上验收。
  Future<void> _rollupAcceptedChild(JadeSlip slip) async {
    if (slip.parentId.isEmpty || slip.sourceItemId.isEmpty) return;
    if (slip.status != JadeSlipStatus.done && !slip.allItemsDone) return;
    final parent = await getById(slip.parentId);
    if (parent == null) return;
    JadeSlipItem? item;
    for (final candidate in parent.items) {
      if (candidate.id == slip.sourceItemId) item = candidate;
    }
    if (item == null || item.state == JadeSlipItemState.accepted) return;
    if (item.state == JadeSlipItemState.submitted) return;
    await setItemDone(
      id: parent.id,
      itemId: item.id,
      done: true,
    );
  }

  /// 退回已提交的项，留下原因，状态回到 open。
  Future<JadeSlip> returnItem({
    required String id,
    required String itemId,
    required String reason,
    String actorId = '',
    String actorName = '',
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final slip = await _mapItem(
      id,
      itemId,
      (item) => item.copyWith(
        state: JadeSlipItemState.open,
        blockedReason: '',
        returnReason: reason.trim(),
        updatedAt: now,
      ),
      event: _event(
        kind: 'returned',
        text: reason.trim().isEmpty ? '退回' : '退回：${reason.trim()}',
        itemId: itemId,
        actorId: actorId,
        actorName: actorName,
      ),
    );
    if (reason.trim().isEmpty) return slip;
    return addComment(
      id: id,
      text: reason.trim(),
      authorId: actorId,
      authorName: actorName,
      itemId: itemId,
    );
  }

  Future<JadeSlip> blockItem({
    required String id,
    required String itemId,
    required String reason,
    String actorId = '',
    String actorName = '',
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return _mapItem(
      id,
      itemId,
      (item) => item.copyWith(
        state: JadeSlipItemState.blocked,
        actorId: actorId,
        actorName: actorName,
        blockedReason: reason.trim(),
        updatedAt: now,
      ),
    );
  }

  Future<JadeSlip> addEvidence({
    required String id,
    required String itemId,
    required String uri,
  }) async {
    final ref = uri.trim();
    if (ref.isEmpty) throw ArgumentError('evidence uri cannot be empty');
    final current = await _readCurrentOrFetch(id);
    if (current == null) throw StateError('jade slip not found: $id');
    if (current.items.any(
      (item) => item.id == itemId && item.evidence.any((e) => e.uri == ref),
    )) {
      return current;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    return _mapItem(
      id,
      itemId,
      (item) => item.copyWith(
        evidence: [...item.evidence, JadeSlipEvidence(uri: ref)],
        updatedAt: now,
      ),
      event: _event(
        kind: 'evidence',
        text: '附上证据 $ref',
        itemId: itemId,
      ),
    );
  }

  /// 把清单中的一项交给另一个 Agent。空 id 表示取消这项的协作指派。
  Future<JadeSlip> assignItem({
    required String id,
    required String itemId,
    required String assigneeAgentId,
    String assigneeAgentName = '',
  }) =>
      _serializeBySlip(id, () async {
        final slip = await _readCurrentOrFetch(id);
        if (slip == null) {
          throw StateError('jade slip not found: $id');
        }
        final now = DateTime.now().millisecondsSinceEpoch;
        final agentId = assigneeAgentId.trim();
        final agentName = assigneeAgentName.trim();
        JadeSlipItem? previous;
        for (final item in slip.items) {
          if (item.id == itemId) previous = item;
        }
        final items = [
          for (final item in slip.items)
            if (item.id == itemId)
              item.copyWith(
                assigneeAgentId: agentId,
                assigneeAgentName: agentName,
                clearAssignee: agentId.isEmpty,
                updatedAt: now,
              )
            else
              item,
        ];
        if (previous == null) {
          throw StateError('jade slip item not found: $itemId');
        }
        final from = previous.assigneeAgentName.isEmpty
            ? previous.assigneeAgentId
            : previous.assigneeAgentName;
        final to = agentName.isEmpty ? agentId : agentName;
        final note = agentId.isEmpty
            ? '取消「${previous.text}」的协作指派'
            : '「${previous.text}」交给 $to${from.isEmpty ? '' : '（原 $from）'}';
        final comment = JadeSlipComment(
          id: JadeSlipComment.newId(),
          authorId: agentId.isEmpty ? 'user' : agentId,
          authorName: to,
          itemId: itemId.trim(),
          text: note,
          createdAt: now,
        );
        final docs = await _docs();
        return _writeAndNotify(
          docs,
          slip.copyWith(
            items: items,
            comments: [...slip.comments, comment],
            events: [
              ...slip.events,
              _event(
                kind: 'assigned',
                text: note,
                itemId: itemId,
                actorId: agentId,
                actorName: to,
              ),
            ],
          ),
        );
      });

  Future<JadeSlip> addItem({
    required String id,
    required String text,
  }) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('item text cannot be empty');
    }
    return _serializeBySlip(id, () async {
      final slip = await _readCurrentOrFetch(id);
      if (slip == null) {
        throw StateError('jade slip not found: $id');
      }
      final item = JadeSlipItem(id: JadeSlipItem.newId(), text: trimmed);
      final docs = await _docs();
      return _writeAndNotify(docs, slip.copyWith(items: [...slip.items, item]));
    });
  }

  Future<JadeSlip> updateItemText({
    required String id,
    required String itemId,
    required String text,
  }) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('item text cannot be empty');
    }
    return _serializeBySlip(id, () async {
      final slip = await _readCurrentOrFetch(id);
      if (slip == null) {
        throw StateError('jade slip not found: $id');
      }
      final items = [
        for (final item in slip.items)
          if (item.id == itemId) item.copyWith(text: trimmed) else item,
      ];
      if (items.every((e) => e.id != itemId)) {
        throw StateError('jade slip item not found: $itemId');
      }
      final docs = await _docs();
      return _writeAndNotify(docs, slip.copyWith(items: items));
    });
  }

  Future<JadeSlip> removeItem({
    required String id,
    required String itemId,
  }) =>
      _serializeBySlip(id, () async {
        final slip = await _readCurrentOrFetch(id);
        if (slip == null) {
          throw StateError('jade slip not found: $id');
        }
        final items = [
          for (final item in slip.items)
            if (item.id != itemId) item,
        ];
        if (items.length == slip.items.length) {
          throw StateError('jade slip item not found: $itemId');
        }
        final docs = await _docs();
        return _writeAndNotify(
          docs,
          slip.copyWith(
            items: items,
            removedItemIds: [...slip.removedItemIds, itemId],
          ),
        );
      });

  /// 追加一条留言。作者由调用方给定（App 内是本机用户，CLI 是执行中的 Agent）。
  Future<JadeSlip> addComment({
    required String id,
    required String text,
    required String authorId,
    String authorName = '',
    String itemId = '',
  }) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('comment text cannot be empty');
    }
    return _serializeBySlip(id, () async {
      final slip = await _readCurrentOrFetch(id);
      if (slip == null) {
        throw StateError('jade slip not found: $id');
      }
      final comment = JadeSlipComment(
        id: JadeSlipComment.newId(),
        authorId: authorId,
        authorName: authorName.trim(),
        itemId: itemId.trim(),
        text: trimmed,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );
      final docs = await _docs();
      return _writeAndNotify(
        docs,
        slip.copyWith(comments: [...slip.comments, comment]),
      );
    });
  }

  Future<JadeSlip> removeComment({
    required String id,
    required String commentId,
  }) =>
      _serializeBySlip(id, () async {
        final slip = await _readCurrentOrFetch(id);
        if (slip == null) {
          throw StateError('jade slip not found: $id');
        }
        final remaining = [
          for (final c in slip.comments)
            if (c.id != commentId) c,
        ];
        if (remaining.length == slip.comments.length) {
          throw StateError('jade slip comment not found: $commentId');
        }
        final docs = await _docs();
        return _writeAndNotify(docs, slip.copyWith(comments: remaining));
      });

  Future<JadeSlip> addAttachment({
    required String id,
    required File file,
    String? displayName,
  }) async {
    if (!await file.exists()) {
      throw ArgumentError('attachment file not found: ${file.path}');
    }
    return _serializeBySlip(id, () async {
      final slip = await _readCurrentOrFetch(id);
      if (slip == null) {
        throw StateError('jade slip not found: $id');
      }
      final attId = JadeSlipAttachment.newId();
      final name = (displayName ?? p.basename(file.path)).trim();
      final safe = _safeFileName(name.isEmpty ? attId : name);
      final rel = '${slip.id}/files/$attId-$safe';
      final docs = await _docs();
      final size = await docs.writeFile(StoreSpace.slips, rel, file);
      final att = JadeSlipAttachment(
        id: attId,
        name: name.isEmpty ? safe : name,
        path: rel,
        sizeBytes: size,
      );
      return _writeAndNotify(
        docs,
        slip.copyWith(attachments: [...slip.attachments, att]),
      );
    });
  }

  Future<JadeSlip> removeAttachment({
    required String id,
    required String attachmentId,
  }) =>
      _serializeBySlip(id, () async {
        final slip = await _readCurrentOrFetch(id);
        if (slip == null) {
          throw StateError('jade slip not found: $id');
        }
        JadeSlipAttachment? found;
        final remaining = <JadeSlipAttachment>[];
        for (final att in slip.attachments) {
          if (att.id == attachmentId) {
            found = att;
          } else {
            remaining.add(att);
          }
        }
        if (found == null) {
          throw StateError('jade slip attachment not found: $attachmentId');
        }
        final docs = await _docs();
        await docs.delete(StoreSpace.slips, found.path);
        return _writeAndNotify(docs, slip.copyWith(attachments: remaining));
      });

  Future<JadeSlip> complete(String id) => _serializeBySlip(id, () async {
        final slip = await _readCurrentOrFetch(id);
        if (slip == null) {
          throw StateError('jade slip not found: $id');
        }
        final now = DateTime.now().millisecondsSinceEpoch;
        final items = <JadeSlipItem>[];
        var changed = 0;
        for (final item in slip.items) {
          if (item.state == JadeSlipItemState.accepted ||
              item.state == JadeSlipItemState.blocked ||
              item.state == JadeSlipItemState.cancelled) {
            items.add(item);
            continue;
          }
          changed++;
          items.add(item.copyWith(
            state: JadeSlipItemState.submitted,
            blockedReason: '',
            returnReason: '',
            cancelledReason: '',
            submission: JadeSlipSubmission(
              rev: (item.submission?.rev ?? 0) + 1,
              summary: '批量提交',
              submittedAt: now,
              supersedesRev: item.submission?.rev,
              contractVersion: slip.contractVersion,
            ),
            submissions: _archivedSubmissions(item),
            updatedAt: now,
          ));
        }
        final docs = await _docs();
        return _writeAndNotify(
          docs,
          slip.copyWith(
            items: items,
            events: changed == 0
                ? slip.events
                : [
                    ...slip.events,
                    _event(kind: 'submitted', text: '批量提交 $changed 项'),
                  ],
          ),
        );
      });

  Future<void> delete(String id) => _serializeBySlip(id, () async {
        final trimmed = id.trim();
        final docs = await _docs();
        final slip = await _readCurrentOrFetch(trimmed);
        _deletedIds.add(trimmed);
        try {
          if (slip != null) {
            _mutationEpoch++;
            for (final att in slip.attachments) {
              await docs.delete(StoreSpace.slips, att.path);
            }
            await docs.delete(StoreSpace.slips, slip.relPath);
          }
        } catch (_) {
          // 文件还在。撤掉墓碑，否则这条会一直打不开。
          _deletedIds.remove(trimmed);
          rethrow;
        }
        final removed = _snapshotById.remove(trimmed) != null;
        if (removed || slip != null) _notify();
      });

  JadeSlipEvent _event({
    required String kind,
    required String text,
    String itemId = '',
    String actorId = '',
    String actorName = '',
  }) {
    return JadeSlipEvent(
      id: JadeSlipItem.newId(),
      kind: kind,
      actorId: actorId,
      actorName: actorName,
      itemId: itemId,
      text: text,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  // ---------------------------------------------------------------------------
  // P2：工作契约

  /// 提交一项：必须带摘要；新 rev 会作废上一次验收（accepted → submitted）。
  Future<JadeSlip> submitItem({
    required String id,
    required String itemId,
    required String summary,
    List<String> verify = const [],
    List<String> gaps = const [],
    List<String> codeRefs = const [],
    String actorId = '',
    String actorName = '',
    String sessionId = '',
  }) {
    final text = summary.trim();
    if (text.isEmpty) {
      throw ArgumentError('submission summary cannot be empty');
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    return _serializeBySlip(id, () async {
      final slip = await _readCurrentOrFetch(id);
      if (slip == null) throw StateError('jade slip not found: $id');
      var wasAccepted = false;
      var rev = 1;
      var found = false;
      final items = <JadeSlipItem>[];
      for (final item in slip.items) {
        if (item.id != itemId) {
          items.add(item);
          continue;
        }
        found = true;
        wasAccepted = item.state == JadeSlipItemState.accepted;
        rev = (item.submission?.rev ?? 0) + 1;
        final submission = JadeSlipSubmission(
          rev: rev,
          summary: text,
          verify: verify,
          gaps: gaps,
          codeRefs: codeRefs,
          submittedBy: actorId,
          sessionId: sessionId,
          submittedAt: now,
          supersedesRev: item.submission?.rev,
          contractVersion: slip.contractVersion,
        );
        final newGaps = gaps.isEmpty
            ? item.gaps
            : [
                ...item.gaps,
                for (final gap in gaps)
                  JadeSlipGap(id: JadeSlipItem.newId(), text: gap),
              ];
        items.add(item.copyWith(
          state: JadeSlipItemState.submitted,
          blockedReason: '',
          returnReason: '',
          cancelledReason: '',
          submission: submission,
          submissions: _archivedSubmissions(item),
          gaps: newGaps,
          actorId: actorId.trim().isEmpty ? null : actorId.trim(),
          sessionId: sessionId.trim().isEmpty ? null : sessionId.trim(),
          actedByRole: wasAccepted ? '' : item.actedByRole,
          clearHumanConfirmed: wasAccepted,
          updatedAt: now,
        ));
      }
      if (!found) throw StateError('jade slip item not found: $itemId');
      final docs = await _docs();
      return _writeAndNotify(
        docs,
        slip.copyWith(
          items: items,
          events: [
            ...slip.events,
            _event(
              kind: wasAccepted ? 'submission_replaced' : 'submitted',
              text: wasAccepted
                  ? '新提交 r$rev 取代 r${rev - 1}，需重新验收'
                  : '提交 r$rev：$text',
              itemId: itemId,
              actorId: actorId,
              actorName: actorName,
            ),
          ],
        ),
      );
    });
  }

  Future<JadeSlip> addStructuredEvidence({
    required String id,
    required String itemId,
    required JadeSlipEvidence evidence,
  }) async {
    final current = await _readCurrentOrFetch(id);
    if (current == null) throw StateError('jade slip not found: $id');
    if (current.items.any((item) =>
        item.id == itemId && item.evidence.any((e) => e.key == evidence.key))) {
      return current;
    }
    return _mapItem(
      id,
      itemId,
      (item) => item.copyWith(
        evidence: [...item.evidence, evidence],
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
      event: _event(
        kind: 'evidence',
        text: '附上证据 ${evidence.displayName}',
        itemId: itemId,
      ),
    );
  }

  Future<JadeSlip> proposeAcceptance({
    required String id,
    required String itemId,
    required List<String> criteria,
    List<String> verify = const [],
    String actorId = '',
    String actorName = '',
  }) =>
      _mapItem(
        id,
        itemId,
        (item) => item.copyWith(
          acceptance: JadeSlipAcceptance(criteria: criteria, verify: verify),
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
        event: _event(
          kind: 'acceptance_proposed',
          text: '提议验收标准：${criteria.join('；')}',
          itemId: itemId,
          actorId: actorId,
          actorName: actorName,
        ),
      );

  Future<JadeSlip> confirmAcceptance({
    required String id,
    required String itemId,
    String actorId = '',
    String actorName = '',
  }) =>
      _mapItem(
        id,
        itemId,
        (item) => item.copyWith(
          acceptance: (item.acceptance ?? const JadeSlipAcceptance()).copyWith(
            confirmedBy: actorId,
            confirmedAt: DateTime.now().millisecondsSinceEpoch,
          ),
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
        event: _event(
          kind: 'acceptance_confirmed',
          text: '确认验收标准',
          itemId: itemId,
          actorId: actorId,
          actorName: actorName,
        ),
      );

  Future<JadeSlip> addDecision({
    required String id,
    required String text,
    List<String> itemIds = const [],
    String actorId = '',
    String actorName = '',
    String sourceChannelId = '',
  }) =>
      _serializeBySlip(id, () async {
        final slip = await _readCurrentOrFetch(id);
        if (slip == null) throw StateError('jade slip not found: $id');
        final decision = JadeSlipDecision(
          id: JadeSlipItem.newId(),
          text: text.trim(),
          decidedBy: actorId,
          decidedAt: DateTime.now().millisecondsSinceEpoch,
          sourceChannelId: sourceChannelId,
          itemIds: itemIds,
        );
        final version = slip.contractVersion + 1;
        final docs = await _docs();
        return _writeAndNotify(
          docs,
          slip.copyWith(
            decisions: [...slip.decisions, decision],
            contractVersion: version,
            events: [
              ...slip.events,
              _event(
                kind: 'decision',
                text: text.trim(),
                actorId: actorId,
                actorName: actorName,
              ),
              _event(
                kind: 'contract_changed',
                text: '契约版本 v$version',
                actorId: actorId,
              ),
            ],
          ),
        );
      });

  /// 覆盖式当前结论，不追加。
  Future<JadeSlip> setConclusion({
    required String id,
    required String text,
    List<String> evidence = const [],
    String actorId = '',
    String actorName = '',
  }) =>
      _serializeBySlip(id, () async {
        final slip = await _readCurrentOrFetch(id);
        if (slip == null) throw StateError('jade slip not found: $id');
        final conclusion = JadeSlipConclusion(
          text: text.trim(),
          by: actorId,
          at: DateTime.now().millisecondsSinceEpoch,
          evidence: evidence,
          submissionRev: slip.maxSubmissionRev,
        );
        final docs = await _docs();
        return _writeAndNotify(
          docs,
          slip.copyWith(
            currentConclusion: conclusion,
            events: [
              ...slip.events,
              _event(
                kind: 'conclusion_changed',
                text: '更新当前结论',
                actorId: actorId,
                actorName: actorName,
              ),
            ],
          ),
        );
      });

  Future<JadeSlip> cancelItem({
    required String id,
    required String itemId,
    required String reason,
    String actorId = '',
    String actorName = '',
  }) =>
      _mapItem(
        id,
        itemId,
        (item) => item.copyWith(
          state: JadeSlipItemState.cancelled,
          cancelledReason: reason.trim(),
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
        event: _event(
          kind: 'cancelled',
          text: '取消：${reason.trim()}',
          itemId: itemId,
          actorId: actorId,
          actorName: actorName,
        ),
      );

  /// gaps 一键转子简：每条 gap 独占一条子简（标题就是 gap 文本）。
  ///
  /// 不复用 `splitItem`：后者会把子简记到 `item.childSlipId` 上，那是清单项
  /// 自己拆简的位置，多个 gap 会互相覆盖。同文本的 gap 已挂子简就直接返回
  /// 父简，避免重复建简；已有同文本但还没挂子简的 gap（例如提交时生成的）
  /// 则复用那条，不新增重复项。
  Future<JadeSlip> splitGap({
    required String id,
    required String itemId,
    required String title,
  }) =>
      _serializeBySlip(id, () async {
        final slip = await getById(id);
        if (slip == null) throw StateError('jade slip not found: $id');
        JadeSlipItem? item;
        for (final candidate in slip.items) {
          if (candidate.id == itemId) item = candidate;
        }
        if (item == null) {
          throw StateError('jade slip item not found: $itemId');
        }
        final text = title.trim();
        var reuseIndex = -1;
        for (var i = 0; i < item.gaps.length; i++) {
          final gap = item.gaps[i];
          if (gap.text.trim() != text) continue;
          if (gap.childSlipId.isNotEmpty) return slip;
          if (reuseIndex < 0) reuseIndex = i;
        }
        final child = await create(
          title: text,
          parentId: slip.id,
          sourceItemId: item.id,
        );
        final gaps = <JadeSlipGap>[
          for (var i = 0; i < item.gaps.length; i++)
            if (i == reuseIndex)
              JadeSlipGap(
                id: item.gaps[i].id,
                text: item.gaps[i].text,
                childSlipId: child.id,
              )
            else
              item.gaps[i],
        ];
        if (reuseIndex < 0) {
          gaps.add(JadeSlipGap(
            id: JadeSlipItem.newId(),
            text: text,
            childSlipId: child.id,
          ));
        }
        final docs = await _docs();
        return _writeAndNotify(
          docs,
          slip.copyWith(
            items: [
              for (final candidate in slip.items)
                if (candidate.id == itemId)
                  candidate.copyWith(
                    gaps: gaps,
                    updatedAt: DateTime.now().millisecondsSinceEpoch,
                  )
                else
                  candidate,
            ],
            events: [
              ...slip.events,
              _event(
                kind: 'gap_split',
                text: '未做项「$text」拆成子简',
                itemId: itemId,
              ),
            ],
          ),
        );
      });

  /// 这条玉简记录的地址：v3 是 `pouch://<pouch_id>/slip:<id>/slip.json`，
  /// 过渡期（没有 active_pouch）仍是 v2 的 `pouch://slips/<id>.json`。
  Future<String> uriOf(JadeSlip slip) async {
    final docs = await _docs();
    return _uriOf(docs, slip.relPath);
  }

  /// 附件地址。v3 是 `pouch://<pouch_id>/slip:<id>/files/<file>`。
  ///
  /// 模型上的 [JadeSlipAttachment.uri] 不认识袋子 id，只能给 v2 形式；
  /// 打开附件一律走这里。
  Future<String> attachmentUri(
      JadeSlip slip, JadeSlipAttachment attachment) async {
    final docs = await _docs();
    return _uriOf(docs, attachment.path);
  }

  /// 三个入口共用同一份 path → pouch 地址映射，别让单附件打开、CLI 输出、
  /// 人工复制拼出不同规则的地址。
  static String _uriOf(HostPouchDocuments docs, String path) =>
      docs.uri(StoreSpace.slips, path);

  /// 人工复制用：一次解析读写面，给出玉简记录和全部附件的 pouch 地址。
  /// 分开调 [uriOf] / [attachmentUri] 会为每个附件重解一次登录态（安全存储
  /// + 数据库），而且会话中途切换时可能拼出不同袋子 id 的地址。
  ///
  /// 单个附件可能是旧格式的 path（_target 会抛），别让一条坏地址把记录
  /// 地址和其他附件一起丢掉；拼不出来的交给模型退回 v2 形式。
  /// [urisByPath] 按 path 索引：旧记录里可能有重复的 attachment.id，
  /// 按 id 取会让两个不同附件拿到同一个地址。
  Future<
      ({
        String recordUri,
        Map<String, String> attachmentUris,
        Map<String, String> urisByPath,
      })> copyUris(JadeSlip slip) async {
    final docs = await _docs();
    var recordUri = '';
    try {
      recordUri = _uriOf(docs, slip.relPath);
    } catch (_) {
      // 记录地址本身拼不出来也不影响附件地址。
    }
    final attachmentUris = <String, String>{};
    final urisByPath = <String, String>{};
    for (final attachment in slip.attachments) {
      try {
        final uri = _uriOf(docs, attachment.path).trim();
        if (uri.isEmpty) continue;
        attachmentUris[attachment.id] = uri;
        urisByPath[attachment.path] = uri;
      } catch (_) {
        // 旧格式 / 非法 path：跳过这一个，模型会退回 v2 形式。
      }
    }
    return (
      recordUri: recordUri,
      attachmentUris: attachmentUris,
      urisByPath: urisByPath,
    );
  }
}

String _safeFileName(String name) {
  final base = p.basename(name).trim();
  final cleaned = base.replaceAll(RegExp(r'[\\/:\0]+'), '_');
  if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') return 'file';
  return cleaned;
}

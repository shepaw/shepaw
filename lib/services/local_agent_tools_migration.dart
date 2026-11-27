import 'dart:typed_data';

import '../storage/device_identity.dart';
import '../storage/local_store.dart';
import '../storage/memory_paths.dart';
import '../storage/pouch_scope.dart';
import '../storage/pouch_scope_store.dart';
import '../storage/store_protocol.dart';
import '../storage/store_service.dart';
import 'instruction_set_service.dart';
import 'local_database_service.dart';
import 'logger_service.dart';

/// 一次性把本机旧布局搬到新目录。
///
/// - `tools/agents/<id>/…` → `agent:<id>/tools/…`
/// - SQLite 里的指令集 → 储物袋 `instruction:<id>`
///
/// 只扫本机 device，不扫别的设备目录。功能还没上线，所以搬完就删掉旧文件，
/// 不再留一条长期兼容的读路径。目标上已经有同名文件就跳过、也不删源。
class LocalAgentToolsMigration {
  LocalAgentToolsMigration._();

  static const _tag = 'LocalAgentToolsMigration';
  static const markerKey = 'storage.agent_tools_layout_v1';

  static final _log = LoggerService();
  static String? _settled;
  static Future<void>? _inflight;

  static void resetForPouchSwitch() {
    _settled = null;
  }

  static Future<void> ensure() {
    final running = _inflight;
    if (running != null) return running;
    late final Future<void> run;
    run = _run().whenComplete(() {
      if (identical(_inflight, run)) _inflight = null;
    });
    _inflight = run;
    return run;
  }

  static Future<void> _run() async {
    final PouchScopeStore scoped;
    try {
      scoped = await StoreService.instance.scopeStore();
    } on StoreException {
      return;
    }
    final pouchId = scoped.pouchId;
    if (pouchId.isEmpty || _settled == pouchId) return;
    try {
      if (await LocalDatabaseService().getUserValue(markerKey) == pouchId) {
        _settled = pouchId;
        return;
      }
      final deviceId = await DeviceIdentity.deviceId();
      final local = await StoreService.instance.localStore();
      final moved = await moveAgentTools(
        local: local,
        scoped: scoped,
        deviceId: deviceId,
      );
      await InstructionSetService.instance.list();
      await LocalDatabaseService().setUserValue(markerKey, pouchId);
      _settled = pouchId;
      if (moved > 0) {
        _log.info('moved $moved agent tool files into agent scopes', tag: _tag);
      }
    } on StoreException catch (error) {
      if (error.code == StoreError.masterOffline ||
          error.code == StoreError.notPaired) {
        return;
      }
      _log.warning('agent tools migration skipped: $error', tag: _tag);
    } catch (error) {
      _log.warning('agent tools migration skipped: $error', tag: _tag);
    }
  }

  /// 搬 [deviceId] 这一台本机 `tools/agents/<id>/` 下的文件。返回搬走的份数。
  static Future<int> moveAgentTools({
    required LocalStore local,
    required PouchScopeStore scoped,
    required String deviceId,
  }) async {
    final List<StoreEntry> entries;
    try {
      entries = await local.list(
        deviceId,
        StoreSpace.tools,
        prefix: '${StoreSpace.toolsAgentsDir}/',
        computeHash: false,
      );
    } on StoreException catch (error) {
      if (error.code == StoreError.notFound) return 0;
      rethrow;
    }
    var moved = 0;
    for (final entry in entries) {
      if (entry.isDir) continue;
      final target = _targetOf(entry.path);
      if (target == null) continue;
      final scope = PouchScope.agent(target.agentId);
      final rel = target.rel;
      if (await scoped.meta(scope, rel) != null) continue;
      final bytes = await _readAll(local, deviceId, entry.path);
      if (bytes == null) continue;
      await scoped.write(scope, rel, bytes);
      await local.delete(deviceId, StoreSpace.tools, entry.path);
      moved++;
    }
    return moved;
  }

  static ({String agentId, String rel})? _targetOf(String path) {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.length < 3 || parts.first != StoreSpace.toolsAgentsDir) {
      return null;
    }
    final agentId = MemoryPaths.agentScopeId(parts[1]);
    if (!isValidPouchScopeId(agentId)) return null;
    final rest = parts.sublist(2).join('/');
    if (rest.isEmpty) return null;
    return (agentId: agentId, rel: '${StoreSpace.agentToolsDir}/$rest');
  }

  static Future<Uint8List?> _readAll(
    LocalStore store,
    String deviceId,
    String path,
  ) async {
    const chunk = LocalStore.maxBinaryReadChunk;
    final pieces = <int>[];
    var offset = 0;
    try {
      while (true) {
        final (data, _, eof) = await store.read(
          deviceId,
          StoreSpace.tools,
          path,
          offset,
          chunk,
        );
        pieces.addAll(data);
        if (eof || data.isEmpty) break;
        offset += data.length;
      }
    } on StoreException catch (error) {
      if (error.code == StoreError.notFound) return null;
      rethrow;
    }
    return Uint8List.fromList(pieces);
  }
}

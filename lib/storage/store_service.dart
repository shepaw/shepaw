import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../services/app_paths.dart';
import 'package:uuid/uuid.dart';

import '../peer/models/paired_peer.dart' show PeerConnectionState;
import '../peer/models/peer_store_share.dart';
import '../peer/services/peer_connection.dart'
    show PeerConnectionEvent, PeerConnectionEventType;
import '../peer/services/peer_connection_manager.dart';
import '../peer/services/peer_storage_service.dart';
import '../services/local_database_service.dart';
import '../services/logger_service.dart';
import 'device_cursor_store.dart';
import 'device_identity.dart';
import 'import_auth_service.dart';
import 'local_store.dart';
import 'master_migration_service.dart';
import 'pouch_blob_cache.dart';
import 'pouch_local_socket.dart';
import 'pouch_mirror_db.dart';
import 'pouch_scope.dart';
import 'pouch_scope_store.dart';
import 'pouch_session.dart';
import 'store_binary_frame.dart';
import 'store_remote_fetcher.dart';
import 'mirror_hash_gate.dart';
import 'runtime_paths.dart';
import 'seed_authorization.dart';
import 'store_protocol.dart';
import 'sync_engine.dart';
import 'volume_usage.dart';

/// 存储空间编排服务（docs/storage_protocol_spec.md v1，M2）。
///
/// - master 指针（KV 持久化，默认本机）与 loopback 入口；
/// - 客户端调用：master 是本机 → loopback；否则经 peer 控制帧远程调用；
/// - master 侧：处理入站 store 帧——按 trust_level + 出站分享白名单做 ACL、
///   调用者身份 = 配对指纹（写路径收敛的锚点）。
class StoreService {
  StoreService._();
  static final StoreService instance = StoreService._();

  static const _tag = 'Store';
  static const _auditTag = 'StoreAudit';
  static const _masterKey = 'storage.master_device_id';
  static const _callTimeout = Duration(seconds: 15);
  static const _heavyCallTimeout = Duration(seconds: 60);
  static const _listCallTimeout = Duration(seconds: 45);
  static const _migrateThrottle = Duration(seconds: 30);

  final _log = LoggerService();
  final _manager = PeerConnectionManager.instance;
  final _peerStorage = PeerStorageService();
  final _uuid = const Uuid();
  final seedAuth = SeedAuthorization();
  DateTime? _lastMigrateAt;

  LocalStore? _store;
  ImportAuthService? _importAuth;
  DeviceCursorStore? _cursorStore;
  StreamSubscription<PeerControlEvent>? _controlSub;
  StreamSubscription<PeerBinaryEvent>? _binarySub;
  StreamSubscription<PeerConnectionEvent>? _connSub;
  final _pending = <String, Completer<Map<String, dynamic>?>>{};

  // ────────────────────────────── 生命周期 ──

  Future<void> start() async {
    _controlSub ??= _manager.controlEvents.listen(_onControl);
    _binarySub ??= _manager.binaryEvents.listen(_onBinary);
    _connSub ??= _manager.events.listen((e) {
      if (e.type == PeerConnectionEventType.connected) {
        unawaited(_onPeerConnected(e.peerId));
      }
    });
    final store = await _localStore();
    await store.spaceRegistry.load();
    await store.eventLog.load();
    final removed = await store.gcStaging();
    if (removed > 0) {
      _log.info('gc staging: removed $removed stale sessions', tag: _tag);
    }
    final purged = await store.gcRecycle();
    if (purged > 0) {
      _log.info('gc recycle: purged $purged bytes', tag: _tag);
    }
  }

  Future<void> stop() async {
    await _controlSub?.cancel();
    _controlSub = null;
    await _binarySub?.cancel();
    _binarySub = null;
    await _connSub?.cancel();
    _connSub = null;
  }

  Future<LocalStore> _localStore() async {
    final existing = _store;
    if (existing != null) return existing;
    final docs = await AppPaths.documents();
    final root = Directory(p.join(docs.path, 'shepaw', 'pouch'));
    await root.create(recursive: true);
    return _store = LocalStore(root: root);
  }

  Future<ImportAuthService> _importAuthService() async {
    final existing = _importAuth;
    if (existing != null) return existing;
    final store = await _localStore();
    return _importAuth = ImportAuthService(storeRoot: store.root);
  }

  Future<DeviceCursorStore> _deviceCursorStore() async {
    final existing = _cursorStore;
    if (existing != null) return existing;
    final store = await _localStore();
    return _cursorStore = DeviceCursorStore(storeRoot: store.root);
  }

  /// 本机 LocalStore（同步引擎读取本机正式区用）。
  Future<LocalStore> localStore() => _localStore();

  // ─────────────────────────── scope 读写（G4）──

  /// 测试替换：不碰网络。
  @visibleForTesting
  PouchScopeStore? scopeStoreOverride;

  /// 测试替换：当前袋子 id（默认从登录会话 / 本机 hub 读）。
  @visibleForTesting
  String? currentPouchIdOverride;

  /// 测试替换：本机 hub 目录（默认 `~/.config/shepaw-hub`）。
  @visibleForTesting
  String? localHubRootOverride;

  PouchScopeStore? _cachedScopeStore;
  String? _cachedScopeKey;
  PouchMirrorDb? _cachedMirrorDb;
  int _scopeCacheGeneration = 0;
  Future<({PouchBlobCache? cache, PouchMirrorDb? mirror})>?
      _openingScopeHelpers;
  String? _openingScopePouchId;

  /// 换袋子后丢掉上一只的 scope 通道与只读镜像连接，下次按新的登录态再建。
  void resetScopeCache() {
    _scopeCacheGeneration++;
    final oldStore = _cachedScopeStore;
    _cachedScopeStore = null;
    _cachedScopeKey = null;
    final mirror = _cachedMirrorDb;
    _cachedMirrorDb = null;
    if (mirror != null) {
      unawaited(mirror.close());
    }
    final transport = oldStore?.transport;
    if (transport is LocalPouchSocketTransport) {
      unawaited(transport.close());
    }
  }

  Future<({PouchBlobCache? cache, PouchMirrorDb? mirror})> _openLocalV4Helpers(
    String pouchId,
  ) async {
    final pending = _openingScopeHelpers;
    if (pending != null) {
      if (_openingScopePouchId == pouchId) return pending;
      try {
        await pending;
      } catch (_) {}
    }
    final generation = _scopeCacheGeneration;
    late final Future<({PouchBlobCache? cache, PouchMirrorDb? mirror})> task;
    task = _openLocalV4HelpersNow(pouchId, generation).whenComplete(() {
      if (identical(_openingScopeHelpers, task)) {
        _openingScopeHelpers = null;
        _openingScopePouchId = null;
      }
    });
    _openingScopeHelpers = task;
    _openingScopePouchId = pouchId;
    return task;
  }

  Future<({PouchBlobCache? cache, PouchMirrorDb? mirror})>
      _openLocalV4HelpersNow(String pouchId, int generation) async {
    try {
      final docs = await AppPaths.documents();
      final pouchDir = Directory(p.join(docs.path, 'shepaw', 'pouches', pouchId));
      final cache = PouchBlobCache(rootDir: pouchDir);
      final mirror = await PouchMirrorDb.open(
        rootDir: pouchDir,
        pouchId: pouchId,
      );
      if (generation != _scopeCacheGeneration) {
        await mirror.close();
        return (cache: cache, mirror: null);
      }
      final previous = _cachedMirrorDb;
      if (previous != null && !identical(previous, mirror)) {
        await previous.close();
      }
      _cachedMirrorDb = mirror;
      return (cache: cache, mirror: mirror);
    } catch (_) {
      return (cache: null, mirror: null);
    }
  }

  /// 当前袋子的 id：登录过就是登录的那只；本机 hub 有 `pouch.sock` 时是
  /// `hub.json` 的活跃袋子；都没有返回 null。
  Future<String?> currentPouchId() async {
    final override = currentPouchIdOverride;
    if (override != null) return override;
    final session = await PouchSessionStore.readActive();
    if (session != null && session.pouchId.isNotEmpty) return session.pouchId;
    return (await _localPouchEndpoint())?.pouchId;
  }

  /// 本机 hub 的通道；没有 `pouch.sock` 或没有活跃袋子时返回 null。
  Future<LocalPouchEndpoint?> _localPouchEndpoint() => findLocalPouchEndpoint(
        hubRoot: localHubRootOverride,
      );

  /// 当前袋子的 Pouch v4 读写面（自动挂载本地 LRU 缓存 `blobs/` 与只读镜像 `mirror.sqlite`）。
  Future<PouchScopeStore> scopeStore() async {
    final override = scopeStoreOverride;
    if (override != null) return override;
    final generation = _scopeCacheGeneration;
    final session = await PouchSessionStore.readActive();
    if (session != null && session.hostPeerId.isNotEmpty) {
      final key = '${session.pouchId}|${session.hostPeerId}';
      final cached = _cachedScopeStore;
      if (cached != null && _cachedScopeKey == key) return cached;
      final helpers = await _openLocalV4Helpers(session.pouchId);
      final store = PouchScopeStore(
        transport: HubPouchScopeTransport(
          peerId: session.hostPeerId,
          send: (peerId, frame) => _manager.sendControl(peerId, frame),
        ),
        pouchId: session.pouchId,
        blobCache: helpers.cache,
        mirrorDb: helpers.mirror,
      );
      if (generation == _scopeCacheGeneration) {
        _cachedScopeStore = store;
        _cachedScopeKey = key;
      }
      return store;
    }
    final local = await _localPouchEndpoint();
    if (local != null) {
      final key = 'local|${local.pouchId}|${local.socketPath}';
      final cached = _cachedScopeStore;
      if (cached != null && _cachedScopeKey == key) return cached;
      final helpers = await _openLocalV4Helpers(local.pouchId);
      final store = PouchScopeStore(
        transport: LocalPouchSocketTransport(
          socketPath: local.socketPath,
          pouchId: local.pouchId,
        ),
        pouchId: local.pouchId,
        blobCache: helpers.cache,
        mirrorDb: helpers.mirror,
      );
      if (generation == _scopeCacheGeneration) {
        _cachedScopeStore = store;
        _cachedScopeKey = key;
      }
      return store;
    }
    throw StoreException(StoreError.notPaired, '还没有登录袋子');
  }

  /// 同 [scopeStore]，但没有可用的 v3 袋子时返回 null（不抛）。
  ///
  /// 给「v3 优先、没有就退回 v2」的调用方判断用（[G4] 过渡期）。
  Future<PouchScopeStore?> scopeStoreOrNull() async {
    final override = scopeStoreOverride;
    if (override != null) return override;
    try {
      return await scopeStore();
    } on StoreException catch (e) {
      if (e.code == StoreError.notPaired) return null;
      rethrow;
    }
  }

  /// 列 scope 下 [path] 这一层的子项。
  Future<List<StoreEntry>> listScope(
    PouchScope scope, {
    String path = '',
    int limit = 1000,
  }) async =>
      (await scopeStore()).listChildren(scope, path: path, limit: limit);

  /// 读 scope 里的文件；不存在返回 null。
  Future<Uint8List?> readScope(PouchScope scope, String path) async =>
      (await scopeStore()).read(scope, path);

  /// 写 scope 里的文件，返它的 v3 地址。
  Future<String> writeScopeBytes(
    PouchScope scope,
    String path,
    Uint8List bytes,
  ) async =>
      (await scopeStore()).write(scope, path, bytes);

  Future<void> deleteScopePath(PouchScope scope, String path) async =>
      (await scopeStore()).delete(scope, path);

  /// runtime 用量按子类拆分（sessions / attachments / artifacts / mirrors /
  /// other / versions）。遍历一次目录，供用量页按需调用（不进 stats 帧，
  /// 避免每次 stats 都全量走动 runtime）。
  Future<Map<String, int>> runtimeUsageBreakdown(String deviceId) async =>
      (await _localStore()).runtimeUsageBreakdown(deviceId);

  /// store 根目录（同步引擎/授权服务共用）。
  Future<Directory> storeRoot() async => (await _localStore()).root;

  /// 远端 master 是否在线（同步引擎用）。
  Future<bool> masterOnline() async {
    final masterId = await masterDeviceId();
    return isDeviceOnline(masterId);
  }

  /// 指定 device_id（指纹）是否可达：本机恒 true；否则要求已配对且已连接。
  Future<bool> isDeviceOnline(String deviceId) async {
    final self = await DeviceIdentity.deviceId();
    if (deviceId == self) return true;
    final peers = await _peerStorage.loadAllPeers();
    final peer = peers.where((p) => p.fingerprint == deviceId).firstOrNull;
    if (peer == null) return false;
    return _manager.connectedPeerIds.contains(peer.id);
  }

  /// 跨端写优先服务端（workspaces）：属主在线 → 属主；否则 master 镜像。
  Future<String> preferredWriteServer(String ownerDeviceId) async {
    if (await isDeviceOnline(ownerDeviceId)) return ownerDeviceId;
    return masterDeviceId();
  }

  /// 写入 workspaces（可跨 owner device）。本机直接落盘；他端经属主/master。
  ///
  /// 返回 `pouch://workspaces/<homeDeviceId>/<relPath>`。
  Future<String> writeWorkspaceFile({
    required String homeDeviceId,
    required String relPath,
    required Uint8List content,
    String? sha256Hex,
  }) async {
    final self = await DeviceIdentity.deviceId();
    final hash = sha256Hex ?? crypto.sha256.convert(content).toString();
    final path = normalizeStorePath(relPath);

    Future<void> putVia(
        Future<Map<String, dynamic>?> Function(StoreFrame) send) async {
      final begin = await send(StoreFrame(
        op: StoreOp.writeBegin,
        payload: <String, dynamic>{
          'space': StoreSpace.workspaces,
          'device': homeDeviceId,
          'path': path,
          'size': content.length,
          'sha256': hash,
        },
      ));
      if (begin == null || begin.containsKey('_error')) {
        throw StoreException(
          begin?['_error'] as String? ?? StoreError.internal,
          begin?['message'] as String? ?? 'write.begin failed',
        );
      }
      final uploadId = begin['upload_id'] as String;
      var offset = 0;
      while (offset < content.length) {
        final end = (offset + LocalStore.maxReadChunk) > content.length
            ? content.length
            : offset + LocalStore.maxReadChunk;
        final chunk = await send(StoreFrame(
          op: StoreOp.writeChunk,
          payload: <String, dynamic>{
            'space': StoreSpace.workspaces,
            'device': homeDeviceId,
            'upload_id': uploadId,
            'offset': offset,
            'data': base64Encode(content.sublist(offset, end)),
          },
        ));
        if (chunk == null || chunk.containsKey('_error')) {
          throw StoreException(
            chunk?['_error'] as String? ?? StoreError.internal,
            chunk?['message'] as String? ?? 'write.chunk failed',
          );
        }
        offset = end;
      }
      final committed = await send(StoreFrame(
        op: StoreOp.commit,
        payload: <String, dynamic>{
          'space': StoreSpace.workspaces,
          'device': homeDeviceId,
          'upload_ids': [uploadId],
        },
      ));
      if (committed == null ||
          committed.containsKey('_error') ||
          (committed['failed'] as List?)?.isNotEmpty == true) {
        throw StoreException(
          committed?['_error'] as String? ?? StoreError.internal,
          committed?['message'] as String? ??
              'commit failed: ${committed?['failed']}',
        );
      }
    }

    if (homeDeviceId == self) {
      final store = await _localStore();
      await store.putBytes(
        deviceId: self,
        space: StoreSpace.workspaces,
        path: path,
        bytes: content,
        sha256Hex: hash,
      );
    } else {
      final server = await preferredWriteServer(homeDeviceId);
      if (server == self) {
        await putVia((f) => _dispatch(f,
            callerDeviceId: self,
            trustLevel: TrustLevel.owner,
            loopback: true));
      } else {
        await putVia((f) => callPeer(server, f));
      }
    }
    return storeUriWithRef(StoreSpace.workspaces, path);
  }

  /// 写入任意分区。本机直接落盘；主机目录经已登录的主机连接，手机和电脑同一条协议。
  Future<void> writeDeviceBytes({
    required String deviceId,
    required String space,
    required String path,
    required Uint8List bytes,
  }) async {
    final self = await DeviceIdentity.deviceId();
    final normalized = normalizeStorePath(path);
    if (deviceId == self) {
      final store = await _localStore();
      await store.putBytes(
        deviceId: self,
        space: space,
        path: normalized,
        bytes: bytes,
      );
      return;
    }
    final hash = crypto.sha256.convert(bytes).toString();
    Future<Map<String, dynamic>?> send(StoreFrame frame) =>
        callPeer(deviceId, frame);
    final begin = await send(StoreFrame(
      op: StoreOp.writeBegin,
      payload: <String, dynamic>{
        'space': space,
        'device': deviceId,
        'path': normalized,
        'size': bytes.length,
        'sha256': hash,
      },
    ));
    _throwStoreResult(begin, 'write.begin failed');
    final uploadId = begin!['upload_id'] as String;
    if (bytes.isEmpty) {
      _throwStoreResult(
        await send(StoreFrame(
          op: StoreOp.writeChunk,
          payload: <String, dynamic>{
            'space': space,
            'device': deviceId,
            'upload_id': uploadId,
            'offset': 0,
            'data': '',
          },
        )),
        'write.chunk failed',
      );
    } else {
      var offset = 0;
      while (offset < bytes.length) {
        final end = (offset + LocalStore.maxReadChunk) > bytes.length
            ? bytes.length
            : offset + LocalStore.maxReadChunk;
        _throwStoreResult(
          await send(StoreFrame(
            op: StoreOp.writeChunk,
            payload: <String, dynamic>{
              'space': space,
              'device': deviceId,
              'upload_id': uploadId,
              'offset': offset,
              'data': base64Encode(bytes.sublist(offset, end)),
            },
          )),
          'write.chunk failed',
        );
        offset = end;
      }
    }
    _throwStoreResult(
      await send(StoreFrame(
        op: StoreOp.commit,
        payload: <String, dynamic>{
          'space': space,
          'device': deviceId,
          'upload_ids': [uploadId],
        },
      )),
      'commit failed',
    );
  }

  /// 写入任意分区，内容来自磁盘文件（流式，不整份进内存）。
  ///
  /// 与 [writeDeviceBytes] 同一条协议；本机落盘走 [LocalStore.putFile]。
  /// 返回写入的字节数。
  Future<int> writeDeviceFile({
    required String deviceId,
    required String space,
    required String path,
    required File file,
  }) async {
    final self = await DeviceIdentity.deviceId();
    final normalized = normalizeStorePath(path);
    if (deviceId == self) {
      final store = await _localStore();
      final put = await store.putFile(
        deviceId: self,
        space: space,
        path: normalized,
        file: file,
      );
      return put.size;
    }
    final size = await file.length();
    final hash =
        (await crypto.sha256.bind(file.openRead()).first).toString();
    Future<Map<String, dynamic>?> send(StoreFrame frame) =>
        callPeer(deviceId, frame);
    final begin = await send(StoreFrame(
      op: StoreOp.writeBegin,
      payload: <String, dynamic>{
        'space': space,
        'device': deviceId,
        'path': normalized,
        'size': size,
        'sha256': hash,
      },
    ));
    _throwStoreResult(begin, 'write.begin failed');
    final uploadId = begin!['upload_id'] as String;
    if (size == 0) {
      _throwStoreResult(
        await send(StoreFrame(
          op: StoreOp.writeChunk,
          payload: <String, dynamic>{
            'space': space,
            'device': deviceId,
            'upload_id': uploadId,
            'offset': 0,
            'data': '',
          },
        )),
        'write.chunk failed',
      );
    } else {
      final raf = await file.open();
      try {
        var offset = 0;
        final buf = Uint8List(LocalStore.maxReadChunk);
        while (true) {
          final n = await raf.readInto(buf);
          if (n <= 0) break;
          _throwStoreResult(
            await send(StoreFrame(
              op: StoreOp.writeChunk,
              payload: <String, dynamic>{
                'space': space,
                'device': deviceId,
                'upload_id': uploadId,
                'offset': offset,
                'data': base64Encode(buf.sublist(0, n)),
              },
            )),
            'write.chunk failed',
          );
          offset += n;
        }
      } finally {
        await raf.close();
      }
    }
    _throwStoreResult(
      await send(StoreFrame(
        op: StoreOp.commit,
        payload: <String, dynamic>{
          'space': space,
          'device': deviceId,
          'upload_ids': [uploadId],
        },
      )),
      'commit failed',
    );
    return size;
  }

  /// 删除文件；[folder] 时删掉该前缀下的全部文件。
  Future<void> deleteDevicePath({
    required String deviceId,
    required String space,
    required String path,
    bool folder = false,
  }) async {
    final self = await DeviceIdentity.deviceId();
    final normalized = normalizeStorePath(path);
    if (deviceId == self) {
      final store = await _localStore();
      await store.delete(self, space, normalized);
      return;
    }
    if (!folder) {
      await _remoteDelete(deviceId, space, normalized);
      return;
    }
    final entries = await listDevice(
      deviceId: deviceId,
      space: space,
      prefix: normalized,
      limit: 5000,
      computeHash: false,
    );
    final paths = <String>[
      for (final entry in entries)
        if (!entry.isDir && entry.path.isNotEmpty) entry.path,
    ];
    for (final item in paths) {
      await _remoteDelete(deviceId, space, item);
    }
  }

  /// 同分区改名。远端没有单独的 rename，读出后写到新路径再删旧的。
  Future<void> renameDevicePath({
    required String deviceId,
    required String space,
    required String fromPath,
    required String toPath,
    String sha256 = '',
    int size = 0,
  }) async {
    final self = await DeviceIdentity.deviceId();
    final from = normalizeStorePath(fromPath);
    final to = normalizeStorePath(toPath);
    if (deviceId == self) {
      final store = await _localStore();
      await store.rename(self, space, from, to, sha256: sha256, size: size);
      return;
    }
    final bytes = await _readDeviceBytes(deviceId, space, from);
    await writeDeviceBytes(
      deviceId: deviceId,
      space: space,
      path: to,
      bytes: bytes,
    );
    await _remoteDelete(deviceId, space, from);
  }

  Future<Uint8List> _readDeviceBytes(
    String deviceId,
    String space,
    String path,
  ) async {
    final out = BytesBuilder(copy: false);
    var offset = 0;
    while (true) {
      final chunk = await readRemoteChunk(
        serverDeviceId: deviceId,
        deviceId: deviceId,
        space: space,
        path: path,
        offset: offset,
        length: StoreTransfer.jsonChunk,
        binary: false,
      );
      if (chunk.bytes.isNotEmpty) out.add(chunk.bytes);
      if (chunk.eof || chunk.bytes.isEmpty) break;
      offset += chunk.bytes.length;
      if (offset >= chunk.fileSize && chunk.fileSize > 0) break;
    }
    return out.takeBytes();
  }

  Future<void> _remoteDelete(
    String deviceId,
    String space,
    String path,
  ) async {
    final result = await callPeer(
      deviceId,
      StoreFrame(
        op: StoreOp.delete,
        payload: <String, dynamic>{
          'space': space,
          'device': deviceId,
          'path': path,
        },
      ),
    );
    if (result?['_error'] == StoreError.notFound) return;
    _throwStoreResult(result, 'delete failed');
  }

  void _throwStoreResult(Map<String, dynamic>? result, String fallback) {
    if (result == null || result.containsKey('_error')) {
      throw StoreException(
        result?['_error'] as String? ?? StoreError.internal,
        result?['message'] as String? ?? fallback,
      );
    }
  }

  /// 跨端读优先服务端：属主在线 → 直读属主；否则走 master（镜像备份）。
  ///
  /// 共享储物袋产品语义：owner 配对默认互读对方当前分享内容（双方写出站
  /// 白名单）；指定 master 后还可在属主离线时读其备份镜像。
  Future<String> preferredReadServer(String ownerDeviceId) async {
    if (await isDeviceOnline(ownerDeviceId)) return ownerDeviceId;
    return masterDeviceId();
  }

  /// 列出某设备某分区目录。
  ///
  /// URI 里的 [deviceId] 先匹配本机或对端：本机直列；他端经
  /// [preferredReadServer]（属主在线直读，否则 master 镜像）。
  Future<List<StoreEntry>> listDevice({
    required String deviceId,
    required String space,
    String? prefix,
    int limit = 100,
    int? depth,

    /// 为 true 时始终读本机磁盘上的 `<deviceId>/…`（peer 本地缓存 /
    /// local_fallback），不走跨端 store.list。
    bool preferLocalCache = false,

    /// 浏览/搜索可关哈希；同步路径保持默认 true。
    bool computeHash = true,
  }) async {
    final self = await DeviceIdentity.deviceId();
    if (deviceId == self || preferLocalCache) {
      final store = await _localStore();
      return store.list(deviceId, space,
          prefix: prefix, limit: limit, depth: depth, computeHash: computeHash);
    }
    return _listViaServer(
      serverId: await preferredReadServer(deviceId),
      deviceId: deviceId,
      space: space,
      prefix: prefix,
      limit: limit,
      depth: depth,
      computeHash: computeHash,
    );
  }

  /// 直连指定服务端列目录，不走 [preferredReadServer] 的回落。
  ///
  /// 权威只在一台设备（如主机上的玉简）时必须用这个：[listDevice] 在属主离线
  /// 时会回落到本机 master，把本机那份空目录当成对端的。
  Future<List<StoreEntry>> listViaServer({
    required String serverDeviceId,
    required String deviceId,
    required String space,
    String? prefix,
    int limit = 100,
    int? depth,
    bool computeHash = true,
  }) =>
      _listViaServer(
        serverId: serverDeviceId,
        deviceId: deviceId,
        space: space,
        prefix: prefix,
        limit: limit,
        depth: depth,
        computeHash: computeHash,
      );

  Future<List<StoreEntry>> _listViaServer({
    required String serverId,
    required String deviceId,
    required String space,
    String? prefix,
    required int limit,
    int? depth,
    required bool computeHash,
  }) async {
    final data = await callPeer(
      serverId,
      StoreFrame(
        op: StoreOp.list,
        payload: <String, dynamic>{
          'space': space,
          'device': deviceId,
          if (prefix != null && prefix.isNotEmpty) 'path': prefix,
          'limit': limit,
          if (depth != null) 'depth': depth,
          if (!computeHash) 'hash': false,
        },
      ),
    );
    if (data == null || data.containsKey('_error')) {
      final code = data?['_error'] as String? ?? StoreError.masterOffline;
      throw StoreException(code, data?['message'] as String? ?? '');
    }
    final raw = data['entries'] as List? ?? const [];
    return [
      for (final e in raw)
        if (e is Map) StoreEntry.fromJson(Map<String, dynamic>.from(e)),
    ];
  }

  /// 非本机 device：属主在线直读，否则 master。本机没有跨端回退。
  Future<String?> fallbackReadServer(String deviceId) async {
    final self = await DeviceIdentity.deviceId();
    if (deviceId == self) return null;
    return preferredReadServer(deviceId);
  }

  // ────────────────────────────── master 指针 ──

  /// 当前 master 的 device_id（默认本机，M6 支持指定/迁移）。
  Future<String> masterDeviceId() async {
    final db = LocalDatabaseService();
    final stored = await db.getUserValue(_masterKey);
    if (stored != null && stored.isNotEmpty) return stored;
    return DeviceIdentity.deviceId();
  }

  Future<void> setMasterDeviceId(String deviceId) async {
    final db = LocalDatabaseService();
    await db.setUserValue(_masterKey, deviceId);
  }

  Future<bool> isMaster() async =>
      await masterDeviceId() == await DeviceIdentity.deviceId();

  /// 仅 master 本机：永久删除他端镜像目录并清游标账。
  Future<int> purgeMirroredDevice(String deviceId) async {
    if (!await isMaster()) {
      throw StoreException(StoreError.notMaster, 'not master');
    }
    final self = await DeviceIdentity.deviceId();
    final store = await _localStore();
    final bytes = await store.purgeDevice(deviceId, selfDeviceId: self);
    await (await _deviceCursorStore()).remove(deviceId);
    return bytes;
  }

  // ────────────────────────────── 客户端调用 ──

  /// 客户端 API：向 master 发请求并等结果。master 是本机时走 loopback。
  Future<Map<String, dynamic>?> call(StoreFrame frame) async {
    final self = await DeviceIdentity.deviceId();
    if (await masterDeviceId() == self) {
      return _dispatch(frame,
          callerDeviceId: self, trustLevel: TrustLevel.owner, loopback: true);
    }
    // 远端 master：经配对通道发送（M4 起叠加本地优先队列）
    final masterId = await masterDeviceId();
    final peers = await _peerStorage.loadAllPeers();
    final masterPeer =
        peers.where((p) => p.fingerprint == masterId).firstOrNull;
    if (masterPeer == null) {
      return _errorData(StoreError.notPaired, 'master device not paired');
    }
    return _callPeerId(masterPeer.id, frame);
  }

  // ── v4.2 客户端方法：版本化 / 血缘 / 交接（spec §1.5 / §2.9）──

  /// 版本清单。
  Future<Map<String, dynamic>?> versionsList({
    required String space,
    required String device,
    required String path,
  }) =>
      call(StoreFrame(op: StoreOp.versionsList, payload: <String, dynamic>{
        'space': space,
        'device': device,
        'path': path,
      }));

  /// 读取指定版本（`ref` = `v<N>` 或 `<sha256[:16+]>`）。
  Future<Map<String, dynamic>?> versionsRead({
    required String space,
    required String device,
    required String path,
    required String ref,
    int offset = 0,
    int length = LocalStore.maxReadChunk,
  }) =>
      call(StoreFrame(op: StoreOp.versionsRead, payload: <String, dynamic>{
        'space': space,
        'device': device,
        'path': path,
        'ref': ref,
        'offset': offset,
        'length': length,
      }));

  /// 任务血缘 manifest。
  Future<Map<String, dynamic>?> manifest({
    required String space,
    required String device,
    required String path,
  }) =>
      call(StoreFrame(op: StoreOp.manifest, payload: <String, dynamic>{
        'space': space,
        'device': device,
        'path': path,
      }));

  /// 产物状态 + 血缘。
  Future<Map<String, dynamic>?> artifactState(String uri) => call(StoreFrame(
      op: StoreOp.artifactState, payload: <String, dynamic>{'uri': uri}));

  /// 交接确认（幂等；agentId 通常为本机 device_id 伪 agent）。
  Future<Map<String, dynamic>?> handoffAck(String uri, String agentId) =>
      call(StoreFrame(
          op: StoreOp.handoffAck,
          payload: <String, dynamic>{'uri': uri, 'agent_id': agentId}));

  /// 全文 / 语义检索（M5 / 向量 P1；经 Noise 调 master 的 `search` 帧）。
  Future<Map<String, dynamic>?> search({
    required String q,
    String? space,
    String? device,
    String? state,
    int limit = 50,
    bool semantic = false,
  }) {
    return call(StoreFrame(
        op: StoreOp.search,
        payload: _searchPayload(
          q: q,
          space: space,
          device: device,
          state: state,
          limit: limit,
          semantic: semantic,
        )));
  }

  /// 按目标设备检索：本机/本地缓存直搜磁盘；他端走 [preferredReadServer]。
  Future<List<Map<String, dynamic>>> searchDevice({
    required String q,
    required String deviceId,
    String? space,
    int limit = 50,
    bool preferLocalCache = false,
  }) async {
    final self = await DeviceIdentity.deviceId();
    if (deviceId == self || preferLocalCache) {
      final store = await _localStore();
      return store.search(
        query: q,
        space: space,
        device: deviceId,
        limit: limit,
      );
    }
    return _parseSearchResults(await callPeer(
      await preferredReadServer(deviceId),
      StoreFrame(
        op: StoreOp.search,
        payload: _searchPayload(
          q: q,
          space: space,
          device: deviceId,
          limit: limit,
        ),
      ),
    ));
  }

  static Map<String, dynamic> _searchPayload({
    required String q,
    String? space,
    String? device,
    String? state,
    int limit = 50,
    bool semantic = false,
  }) {
    final payload = <String, dynamic>{
      'q': q,
      'limit': limit,
      if (semantic) 'semantic': true,
    };
    if (space != null && space.isNotEmpty) payload['space'] = space;
    if (device != null && device.isNotEmpty) payload['device'] = device;
    if (state != null && state.isNotEmpty) payload['state'] = state;
    return payload;
  }

  static List<Map<String, dynamic>> _parseSearchResults(
      Map<String, dynamic>? data) {
    if (data == null || data.containsKey('_error')) {
      final code = data?['_error'] as String? ?? StoreError.masterOffline;
      throw StoreException(code, data?['message'] as String? ?? '');
    }
    final raw = data['results'] as List? ?? const [];
    return [
      for (final e in raw)
        if (e is Map) Map<String, dynamic>.from(e),
    ];
  }

  /// 事件列表（`seq > since`；可选 `kind` 过滤，如 `handoff.created`）。
  Future<Map<String, dynamic>?> eventsList({
    int since = 0,
    int limit = 50,
    String? kind,
  }) {
    final payload = <String, dynamic>{'since': since, 'limit': limit};
    if (kind != null) payload['kind'] = kind;
    return call(StoreFrame(op: StoreOp.eventsList, payload: payload));
  }

  /// 内置 + 已声明自定义空间。
  Future<Map<String, dynamic>?> spaceList() =>
      call(StoreFrame(op: StoreOp.spaceList, payload: const {}));

  /// 声明自定义空间（仅 loopback / admin）。
  Future<Map<String, dynamic>?> spaceDeclare({
    required String name,
    String visibility = 'private',
    String encryption = 'none',
    String retention = 'none',
    String importGrant = 'allowed',
  }) =>
      call(StoreFrame(op: StoreOp.spaceDeclare, payload: <String, dynamic>{
        'name': name,
        'visibility': visibility,
        'encryption': encryption,
        'retention': retention,
        'import_grant': importGrant,
      }));

  /// 向指定设备（device_id）直发请求（换机导入路径 A：旧设备在场，
  /// 由旧设备直接服务，§5.4）。
  Future<Map<String, dynamic>?> callPeer(
      String deviceId, StoreFrame frame) async {
    final self = await DeviceIdentity.deviceId();
    if (deviceId == self) {
      return _dispatch(frame,
          callerDeviceId: self, trustLevel: TrustLevel.owner, loopback: true);
    }
    final peers = await _peerStorage.loadAllPeers();
    final peer = peers.where((p) => p.fingerprint == deviceId).firstOrNull;
    if (peer == null) {
      return _errorData(StoreError.notPaired, 'device not paired');
    }
    return _callPeerId(peer.id, frame);
  }

  /// 远端读一块：`encoding=bin` 时对端用 `SPB1` 回正文，旧对端仍回 JSON base64。
  Future<StoreReadChunk> readRemoteChunk({
    required String serverDeviceId,
    required String deviceId,
    required String space,
    required String path,
    required int offset,
    required int length,
    required bool binary,
    String? grantId,
    String? versionRef,
  }) async {
    final res = await callPeer(
      serverDeviceId,
      StoreFrame(
        op: versionRef != null ? StoreOp.versionsRead : StoreOp.read,
        payload: <String, dynamic>{
          'space': space,
          'device': deviceId,
          'path': path,
          'offset': offset,
          'length': length,
          if (binary) 'encoding': StoreTransfer.encodingBin,
          if (grantId != null) 'grant': grantId,
          if (versionRef != null) 'ref': versionRef,
        },
      ),
    );
    if (res == null || res.containsKey('_error')) {
      throw StoreException(
        res?['_error'] as String? ?? StoreError.masterOffline,
        res?['message'] as String? ?? '',
      );
    }
    return StoreReadChunk.fromResult(res);
  }

  Future<Map<String, dynamic>?> _callPeerId(
      String peerId, StoreFrame frame) async {
    final reqId = frame.reqId ?? 'r-${_uuid.v4()}';
    final completer = Completer<Map<String, dynamic>?>();
    _pending[reqId] = completer;
    try {
      final wire = StoreFrame(
          op: frame.op, reqId: reqId, v: frame.v, payload: frame.payload);
      final timeout = _timeoutFor(frame);
      return await () async {
        final ok = await _manager.sendControl(peerId, wire.toJson());
        if (!ok) return _errorData(StoreError.masterOffline);
        return await completer.future;
      }()
          .timeout(timeout, onTimeout: () {
        return _errorData(
            StoreError.masterOffline, 'timed out after ${timeout.inSeconds}s');
      });
    } finally {
      _pending.remove(reqId);
    }
  }

  Map<String, dynamic> _errorData(String code, [String? message]) =>
      <String, dynamic>{
        '_error': code,
        if (message != null) 'message': message,
      };

  /// 浏览/分块读写按体积放大超时；短控制帧仍 15s。
  static Duration _timeoutFor(StoreFrame frame) {
    switch (frame.op) {
      case StoreOp.writeChunk:
      case StoreOp.commit:
      case StoreOp.read:
      case StoreOp.versionsRead:
        return _heavyCallTimeout;
      case StoreOp.list:
      case StoreOp.writeBegin:
      case StoreOp.search:
      case StoreOp.eventsList:
        return _listCallTimeout;
      default:
        return _callTimeout;
    }
  }

  // ────────────────────────────── master 侧帧处理 ──

  void _onBinary(PeerBinaryEvent event) {
    final chunk = StoreBinaryChunk.tryDecode(event.plaintext);
    if (chunk == null) return;
    final completer = _pending.remove(chunk.reqId);
    completer?.complete(<String, dynamic>{
      'data': chunk.bytes,
      'size': chunk.fileSize,
      'eof': chunk.eof,
      '_encoding': StoreTransfer.encodingBin,
    });
  }

  void _onControl(PeerControlEvent event) {
    Map<String, dynamic>? decoded;
    try {
      decoded = event.data;
      final frame = StoreFrame.tryParse(decoded);
      if (frame == null) return;
      _handleInbound(event.peerId, frame).catchError((Object e, StackTrace st) {
        _log.error('inbound ${frame.op} handling failed',
            tag: _tag, error: e, stackTrace: st);
      });
    } on FormatException catch (e) {
      _log.warning('malformed store frame from ${event.peerId}: $e', tag: _tag);
    }
  }

  Future<void> _handleInbound(String peerId, StoreFrame frame) async {
    final peer = await _peerStorage.getPeerById(peerId);
    if (peer == null) {
      await _reply(peerId, frame, StoreError.notPaired);
      return;
    }
    // 响应帧：完成挂起的 Completer（本机作为客户端时的回程）
    if (frame.op == StoreOp.result || frame.op == StoreOp.error) {
      final reqId = frame.reqId;
      if (reqId != null && _pending.containsKey(reqId)) {
        _pending.remove(reqId)!.complete(frame.payload['data'] != null
            ? (frame.payload['data'] as Map).cast<String, dynamic>()
            : _errorData(
                frame.payload['code'] as String? ?? StoreError.internal,
                frame.payload['message'] as String?));
      }
      return;
    }
    // 分享目录宣布（无 req_id）：缓存对端分享给我的 space/path
    if (frame.op == StoreOp.shareAnnounce && frame.reqId == null) {
      await _receiveShareAnnounce(peerId, peer.fingerprint, frame);
      return;
    }
    // friend 级管理/同步类 op 仍拒绝（读共享分区走白名单，见 ACL）
    if (peer.trustLevel != TrustLevel.owner &&
        _friendRejectedAtGate(frame.op)) {
      _log.warning(
          'reject ${frame.op} from friend-level peer ${peer.deviceName} ($peerId)',
          tag: _auditTag);
      await _reply(peerId, frame, StoreError.untrusted);
      return;
    }
    if (!frame.versionSupported) {
      await _reply(peerId, frame, StoreError.unsupportedVersion);
      return;
    }
    // 换机导入授权推送（请求方侧落库，无 req_id 的通知帧）
    if (frame.op == StoreOp.importGrant && frame.reqId == null) {
      await _receivePushedGrant(peer.fingerprint, frame);
      return;
    }
    // master 指针广播（M6，无 req_id）
    if (frame.op == StoreOp.masterPointer && frame.reqId == null) {
      final masterId = frame.payload['master'] as String? ?? '';
      // 安全：广播声称的 master 必须是发送者本人（防任意 owner 劫持指针）
      if (masterId != peer.fingerprint) {
        _log.warning(
            'reject forged master.pointer master=$masterId from ${peer.fingerprint}',
            tag: _auditTag);
        return;
      }
      await MasterMigrationService.instance.applyPointer(
        masterId: masterId,
        epoch: frame.payload['epoch'] as int? ?? 0,
        fromDeviceId: peer.fingerprint,
      );
      return;
    }
    final configured = await _peerStorage.getSharedStoreAllowlist(peerId);
    final allowlist = await _peerStorage.effectiveOutboundAllowlist(peerId);
    // owner 从未配置出站分享：ACL 用默认；异步落库并 announce。
    if (configured.isEmpty && peer.trustLevel == TrustLevel.owner) {
      unawaited(() async {
        final seeded =
            await _peerStorage.ensureOwnerDefaultOutboundSharesIfUnset(peerId);
        if (seeded) await pushShareAnnounce(peerId);
      }());
    }
    final originId = frame.payload['from_peer_id'] as String?;
    final origin =
        originId == null ? null : await _peerStorage.getPeerById(originId);
    final caller = callerForStoreFrame(
      connectedPeerId: peer.id,
      connectedFingerprint: peer.fingerprint,
      connectedTrust: peer.trustLevel,
      fromDevice: frame.payload['from_device'] as String?,
      fromPeerId: originId,
      knownOrigin: origin == null
          ? null
          : KnownRelayPeer(
              id: origin.id,
              fingerprint: origin.fingerprint,
              trustLevel: origin.trustLevel,
            ),
    );
    // 调用者身份：Hub 转发时用盖章的请求者，直连时用这条 Noise 通道。
    final data = await _dispatch(
      frame,
      callerDeviceId: caller.deviceId,
      trustLevel: caller.trustLevel,
      loopback: false,
      shareAllowlist: allowlist,
    );
    await _replyData(peerId, frame, data);
  }

  /// 入站早拒：friend 不可做的管理/同步类（与 ACL `_friendDeniedOp` 对齐的子集，
  /// 避免无 req_id 通知以外的请求进入 dispatch）。
  bool _friendRejectedAtGate(String op) => switch (op) {
        StoreOp.syncHello ||
        StoreOp.syncCursors ||
        StoreOp.masterPointer ||
        StoreOp.masterPointerQuery ||
        StoreOp.masterMigrate ||
        StoreOp.importRequest ||
        StoreOp.importPending ||
        StoreOp.recycleEmpty ||
        StoreOp.spaceDeclare =>
          true,
        _ => false,
      };

  Future<void> _receiveShareAnnounce(
    String peerId,
    String fromDevice,
    StoreFrame frame,
  ) async {
    try {
      final device = frame.payload['device'] as String? ?? fromDevice;
      final raw = frame.payload['shares'];
      final entries = <PeerStoreShareEntry>[];
      if (raw is List) {
        for (final item in raw) {
          if (item is Map) {
            entries.add(PeerStoreShareEntry.fromAnnounceJson(
                item.cast<String, dynamic>()));
          }
        }
      }
      await _peerStorage.replaceInboundStoreShares(
        peerId,
        deviceId: device,
        entries: entries,
      );
      _log.info(
          'received share.announce from $peerId device=$device '
          'entries=${entries.length}',
          tag: _tag);
    } catch (e) {
      _log.warning('invalid share.announce: $e', tag: _tag);
    }
  }

  /// 重连时：owner 且从未配置出站分享则回填默认，再 announce。
  Future<void> _onPeerConnected(String peerId) async {
    try {
      await _peerStorage.ensureOwnerDefaultOutboundSharesIfUnset(peerId);
    } catch (e) {
      _log.warning('ensure owner default shares failed: $e', tag: _tag);
    }
    await pushShareAnnounce(peerId);
  }

  /// 向配对设备推送本机出站分享目录。
  Future<void> pushShareAnnounce(String peerId) async {
    try {
      final self = await DeviceIdentity.deviceId();
      final entries = await _peerStorage.getSharedStoreEntries(peerId);
      await _manager.sendControl(
        peerId,
        StoreFrame(
          op: StoreOp.shareAnnounce,
          payload: <String, dynamic>{
            'device': self,
            'shares': [for (final e in entries) e.toAnnounceJson()],
          },
        ).toJson(),
      );
    } catch (e) {
      _log.warning('push share.announce failed: $e', tag: _tag);
    }
  }

  /// 替换出站分享并在在线时推送 announce。
  Future<void> setOutboundStoreShares(
    String peerId,
    Iterable<PeerStoreShareEntry> entries,
  ) async {
    await _peerStorage.replaceStoreShares(peerId, entries);
    if (_manager.getPeerState(peerId) == PeerConnectionState.connected) {
      await pushShareAnnounce(peerId);
    }
  }

  /// 请求方收到服务侧签发的授权推送：持久化到 received。
  ///
  /// 路径 B（master 代签）时发送方 fingerprint ≠ `old_device`，必须采信
  /// payload 中的 `old_device`；缺省/非法时才回退 [fromDevice]（路径 A）。
  Future<void> _receivePushedGrant(String fromDevice, StoreFrame frame) async {
    try {
      final self = await DeviceIdentity.deviceId();
      final payloadOld = frame.payload['old_device'] as String?;
      final oldDevice = isValidDeviceId(payloadOld) ? payloadOld! : fromDevice;
      final grant = ImportGrant(
        grantId: frame.payload['grant_id'] as String,
        oldDevice: oldDevice,
        newDevice: self,
        spaces: (frame.payload['spaces'] as List).cast<String>(),
        issuedAtMs: frame.payload['issued_at'] as int? ?? 0,
        expiresAtMs: frame.payload['expires_at'] as int? ?? 0,
      );
      if (grant.oldDevice.isEmpty || grant.newDevice.isEmpty) return;
      final auth = await _importAuthService();
      await auth.saveReceivedGrant(grant);
      ImportGrantBus.instance.emitReceived(grant);
      _log.info(
          'received import grant ${grant.grantId} from $fromDevice '
          '(old=${grant.oldDevice})',
          tag: _tag);
    } catch (e) {
      _log.warning('invalid pushed import grant: $e', tag: _tag);
    }
  }

  /// 测试钩子：模拟入站无 req_id 的 `import.grant` 推送。
  @visibleForTesting
  Future<void> receivePushedGrantForTest(String fromDevice, StoreFrame frame) =>
      _receivePushedGrant(fromDevice, frame);

  /// 签发后把授权推送给请求方（新设备）。
  Future<void> _pushGrantToRequester(ImportGrant grant) async {
    try {
      final peers = await _peerStorage.loadAllPeers();
      final requester =
          peers.where((p) => p.fingerprint == grant.newDevice).firstOrNull;
      if (requester == null) {
        _log.warning(
            'grant requester ${grant.newDevice} not paired; grant pending',
            tag: _tag);
        return;
      }
      await _manager.sendControl(
          requester.id,
          StoreFrame(op: StoreOp.importGrant, payload: <String, dynamic>{
            'grant_id': grant.grantId,
            'old_device': grant.oldDevice,
            'spaces': grant.spaces,
            'issued_at': grant.issuedAtMs,
            'expires_at': grant.expiresAtMs,
          }).toJson());
    } catch (e) {
      _log.warning('push grant failed: $e', tag: _tag);
    }
  }

  Future<void> _reply(String peerId, StoreFrame frame, String code,
      [String? message]) async {
    await _manager.sendControl(
        peerId, storeError(frame.reqId, code, message).toJson());
  }

  Future<void> _replyData(
      String peerId, StoreFrame frame, Map<String, dynamic> data) async {
    if (data.containsKey('_error')) {
      await _reply(
          peerId, frame, data['_error'] as String, data['message'] as String?);
      return;
    }
    final bin = data['_bin'];
    if (bin is Uint8List && frame.reqId != null && _wantsBinary(frame)) {
      final ok = await _manager.sendPlain(
        peerId,
        StoreBinaryChunk(
          reqId: frame.reqId!,
          offset: frame.payload['offset'] as int? ?? 0,
          fileSize: (data['size'] as num?)?.toInt() ?? bin.length,
          eof: data['eof'] == true,
          bytes: bin,
        ).encode(),
      );
      if (!ok) {
        await _reply(peerId, frame, StoreError.masterOffline);
      }
      return;
    }
    await _manager.sendControl(peerId, storeResult(frame.reqId, data).toJson());
  }

  static bool _wantsBinary(StoreFrame frame) =>
      frame.payload['encoding'] == StoreTransfer.encodingBin &&
      (frame.op == StoreOp.read || frame.op == StoreOp.versionsRead);

  static int _readLength(StoreFrame frame) {
    final raw = frame.payload['length'];
    final max = _wantsBinary(frame)
        ? LocalStore.maxBinaryReadChunk
        : LocalStore.maxReadChunk;
    final requested = raw is int
        ? raw
        : raw is num
            ? raw.toInt()
            : max;
    if (requested < 1 || requested > max) {
      throw StoreException(StoreError.badOp, 'length must be 1..$max');
    }
    return requested;
  }

  static Map<String, dynamic> _readPayload(
    (Uint8List, int, bool) result, {
    required bool binary,
  }) {
    final (data, size, eof) = result;
    if (binary) {
      return <String, dynamic>{
        '_bin': data,
        'size': size,
        'eof': eof,
      };
    }
    return <String, dynamic>{
      'data': base64Encode(data),
      'size': size,
      'eof': eof,
    };
  }

  // ────────────────────────────── 统一执行器（loopback 与远端共用）──

  /// 写目标 device：默认调用者；[StoreSpace.ownerCrossWritable] 里的分区允许
  /// frame.device 指向他端。
  ///
  /// 这里不再复核 device 形态或路径：ACL 写分支（[checkStoreAclWith]）已经要求
  /// owner + 合法 device id，走得到这一步的都放行过了。
  String _writeDeviceId(StoreFrame frame, String callerDeviceId) {
    final device = frame.device;
    if (device == null || device.isEmpty || device == callerDeviceId) {
      return callerDeviceId;
    }
    if (frame.space != null && StoreSpace.isOwnerCrossWritable(frame.space!)) {
      return device;
    }
    return callerDeviceId;
  }

  /// 测试钩子：以指定调用者身份/信任等级走完整 dispatch（含 grant 校验）。
  @visibleForTesting
  Future<Map<String, dynamic>> dispatchForTest(
    StoreFrame frame, {
    required String callerDeviceId,
    required String trustLevel,
    bool loopback = false,
    PeerStoreShareAllowlist? shareAllowlist,
  }) =>
      _dispatch(frame,
          callerDeviceId: callerDeviceId,
          trustLevel: trustLevel,
          loopback: loopback,
          shareAllowlist: shareAllowlist);

  Future<Map<String, dynamic>> _dispatch(
    StoreFrame frame, {
    required String callerDeviceId,
    required String trustLevel,
    required bool loopback,
    PeerStoreShareAllowlist? shareAllowlist,
  }) async {
    final store = await _localStore();
    await store.spaceRegistry.load();
    // ACL（含路径/形态校验的粗筛；细粒度路径错误在执行期抛出）
    final verdict = checkStoreAclWith(
      frame,
      callerDeviceId: callerDeviceId,
      trustLevel: trustLevel,
      loopback: loopback,
      visibility: store.spaceVisibility,
      shareAllowed: shareAllowlist == null
          ? null
          : (space, path) => shareAllowlist.allows(space, path),
    );
    if (verdict != StoreAcl.allow) {
      if (verdict == StoreAcl.denyAcl) {
        _log.warning(
            'acl denied: ${frame.op} caller=$callerDeviceId payload=${frame.payload}',
            tag: _auditTag);
      }
      return _errorData(storeAclErrorCode(verdict));
    }

    // B2 fencing：已罢免节点拒绝镜像写入（带 upto_seq）与 hello（防幽灵 ack）
    if (_needsMasterFence(frame) && !await isMaster()) {
      final master = await masterDeviceId();
      _log.warning(
          'not_master fence: ${frame.op} caller=$callerDeviceId master=$master',
          tag: _auditTag);
      return _errorData(StoreError.notMaster, 'master=$master');
    }

    try {
      // 私有分区跨端读取：显式分享（白名单命中）直接放行（runtime 另有
      // 文件级细粒度策略）；否则校验导入授权实体（spec §5.4）；
      // 升主种子拷贝（seed: true）须经 SeedAuthorization（sync.cursors 开启）。
      if ((frame.op == StoreOp.list ||
              frame.op == StoreOp.meta ||
              frame.op == StoreOp.read) &&
          frame.device != null &&
          frame.device != callerDeviceId &&
          !((frame.space != null &&
                  store.spaceVisibility(frame.space!) == true) ||
              StoreSpace.sharedReadable.contains(frame.space))) {
        final shareHit = shareAllowlist != null &&
            shareAllowlist.allows(
              frame.space!,
              frame.op == StoreOp.list
                  ? (frame.payload['path'] as String?)
                  : frame.path,
            );
        if (!shareHit) {
          if (frame.payload['seed'] == true) {
            if (!loopback && !seedAuth.isAuthorized(callerDeviceId)) {
              _log.warning(
                  'seed denied (no migrate window) caller=$callerDeviceId '
                  '${frame.device}/${frame.space}',
                  tag: _auditTag);
              return _errorData(StoreError.aclDenied, 'seed not authorized');
            }
          } else {
            final grantId = frame.payload['grant'] as String?;
            final auth = await _importAuthService();
            final ok = grantId != null &&
                await auth.validate(grantId,
                    oldDevice: frame.device!,
                    newDevice: callerDeviceId,
                    space: frame.space!);
            if (!ok) {
              _log.warning(
                  'invalid import grant from $callerDeviceId for ${frame.device}/${frame.space}',
                  tag: _auditTag);
              return _errorData(StoreError.aclDenied, 'invalid import grant');
            }
          }
        } else if (frame.op != StoreOp.list &&
            frame.space == StoreSpace.runtime &&
            !await _runtimeShareAllowsFile(store, frame)) {
          _log.warning(
              'runtime share denied: ${frame.op} caller=$callerDeviceId '
              '${frame.device}/${frame.path}',
              tag: _auditTag);
          return _errorData(StoreError.aclDenied,
              'runtime share: attachments/artifacts only');
        }
      }

      switch (frame.op) {
        case StoreOp.list:
          final device = frame.device ?? callerDeviceId;
          final rawLimit = frame.payload['limit'] as int?;
          final limit = rawLimit == null
              ? 1000
              : rawLimit.clamp(1, MirrorHashGate.listLimit);
          final rawDepth = frame.payload['depth'];
          final depth = rawDepth is int
              ? rawDepth
              : rawDepth is num
                  ? rawDepth.toInt()
                  : int.tryParse('$rawDepth');
          var listed = await store.listPaged(
            device,
            frame.space!,
            prefix: frame.payload['path'] as String?,
            limit: limit,
            depth: depth,
            computeHash: frame.payload['hash'] != false,
            cursor: frame.payload['cursor'] as String?,
          );
          var entries = listed.entries;
          // 跨端 list：按出站分享白名单过滤条目（runtime 分享再收窄到
          // 附件/产物文件；目录保持可见以导航）
          if (shareAllowlist != null &&
              device != callerDeviceId &&
              !shareAllowlist.isWholeSpace(frame.space!)) {
            entries = [
              for (final e in entries)
                if (shareAllowlist.allowsListedPath(frame.space!, e.path) &&
                    (frame.space != StoreSpace.runtime ||
                        e.isDir ||
                        RuntimeSharePolicy.allowsFileRead(e.path)))
                  e
            ];
          }
          return <String, dynamic>{
            'entries': [for (final e in entries) e.toJson()],
            'next_cursor': listed.nextCursor,
          };

        case StoreOp.meta:
          final meta = await store.meta(
              frame.device ?? callerDeviceId, frame.space!, frame.path!);
          // 分享下的 runtime 目录 meta 不随附子清单（文件列表走 list + 白名单）
          if (meta['kind'] == 'dir' &&
              frame.space == StoreSpace.runtime &&
              frame.device != null &&
              frame.device != callerDeviceId &&
              shareAllowlist != null &&
              shareAllowlist.allows(frame.space!, frame.path)) {
            return <String, dynamic>{'kind': 'dir'};
          }
          return meta;

        case StoreOp.read:
          return _readPayload(
            await store.read(
              frame.device ?? callerDeviceId,
              frame.space!,
              frame.path!,
              frame.payload['offset'] as int? ?? 0,
              _readLength(frame),
            ),
            binary: _wantsBinary(frame),
          );

        case StoreOp.writeBegin:
          final writeDevice = _writeDeviceId(frame, callerDeviceId);
          final (uploadId, received) = await store.writeBegin(
            deviceId: writeDevice,
            space: frame.space!,
            path: frame.path!,
            size: frame.payload['size'] as int? ?? -1,
            sha256: frame.payload['sha256'] as String? ?? '',
            uploadId: frame.payload['upload_id'] as String?,
          );
          return <String, dynamic>{
            'upload_id': uploadId,
            'received': received,
            'device': writeDevice,
          };

        case StoreOp.writeChunk:
          final writeDevice = _writeDeviceId(frame, callerDeviceId);
          final received = await store.writeChunk(
            writeDevice,
            frame.space!,
            frame.payload['upload_id'] as String,
            frame.payload['offset'] as int? ?? 0,
            base64Decode(frame.payload['data'] as String),
          );
          return <String, dynamic>{'received': received};

        case StoreOp.commit:
          final writeDevice = _writeDeviceId(frame, callerDeviceId);
          final retentionRaw = frame.payload['retention'];
          final retention = retentionRaw is Map
              ? Map<String, dynamic>.from(retentionRaw)
              : null;
          final manifestRaw = frame.payload['manifest'];
          final manifest = manifestRaw is Map
              ? Map<String, dynamic>.from(manifestRaw)
              : null;
          final publish = frame.payload['publish'] == true;
          final (committed, failed) = await store.commit(
            writeDevice,
            frame.space!,
            (frame.payload['upload_ids'] as List).cast<String>(),
            retention: retention,
            manifest: manifest,
            publish: publish,
          );
          // v3：携带 upto_seq 时推进该设备游标（spec §6.2）
          int? appliedSeq;
          final uptoSeq = frame.payload['upto_seq'] as int?;
          if (uptoSeq != null && failed.isEmpty) {
            appliedSeq = await (await _deviceCursorStore())
                .advance(writeDevice, uptoSeq);
          }
          return <String, dynamic>{
            'committed': [for (final f in committed) f.path],
            'failed': failed,
            if (appliedSeq != null) 'applied_seq': appliedSeq,
          };

        case StoreOp.delete:
          String recycled = '';
          var alreadyGone = false;
          try {
            recycled = await store.delete(
              frame.device ?? callerDeviceId,
              frame.space!,
              frame.path!,
            );
          } on StoreException catch (e) {
            if (e.code != StoreError.notFound) rethrow;
            // 幂等：sync 重放时目标已不存在仍推进游标
            alreadyGone = true;
          }
          int? appliedSeq;
          final uptoSeq = frame.payload['upto_seq'] as int?;
          if (uptoSeq != null) {
            appliedSeq = await (await _deviceCursorStore())
                .advance(callerDeviceId, uptoSeq);
          }
          return <String, dynamic>{
            'recycled': recycled,
            if (alreadyGone) 'already_gone': true,
            if (appliedSeq != null) 'applied_seq': appliedSeq,
          };

        case StoreOp.recycleList:
          final entries = await store.recycleList();
          return <String, dynamic>{
            'entries': [for (final e in entries) e.toJson()],
          };

        case StoreOp.recycleRestore:
          final restored = await store
              .recycleRestore(frame.payload['recycle_path'] as String);
          return <String, dynamic>{'restored': restored};

        case StoreOp.recycleEmpty:
          final purged = await store.recycleEmpty();
          return <String, dynamic>{'purged_bytes': purged};

        case StoreOp.versionsList:
          return await store.versionsList(
            frame.device ?? callerDeviceId,
            frame.space!,
            frame.path!,
          );

        case StoreOp.versionsRead:
          return _readPayload(
            await store.versionsRead(
              frame.device ?? callerDeviceId,
              frame.space!,
              frame.path!,
              frame.payload['ref'] as String? ?? '',
              offset: frame.payload['offset'] as int? ?? 0,
              length: _readLength(frame),
            ),
            binary: _wantsBinary(frame),
          );

        case StoreOp.manifest:
          return await store.readManifest(
            frame.device ?? callerDeviceId,
            frame.space!,
            frame.path!,
          );

        case StoreOp.stats:
          final base = await store.stats(blocking: false);
          // v3：本机未同步占用与游标水位（spec §6.1，管理页展示）
          final journal = SyncEngine.instance.journal;
          if (journal != null) {
            base['unsynced_count'] = await journal.pendingCount();
            base['unsynced_bytes'] = await journal.pendingBytes();
            final cursors = await journal.cursors();
            base['change_seq'] = cursors.changeSeq;
            base['ack_seq'] = cursors.ackSeq;
          }
          // 方案 §7/§12：卷用量（供 80% 告警）；探测失败则省略字段
          final volume = await VolumeUsage.probe(store.root.path);
          if (volume != null) {
            base['volume_total_bytes'] = volume.totalBytes;
            base['volume_free_bytes'] = volume.freeBytes;
            base['volume_used_ratio'] = volume.usedRatio;
            base['volume_warn'] = volume.needsAttention;
          }
          return base;

        // ── 变更游标对账（v3，spec §6.2）──
        case StoreOp.syncHello:
          final cursors = await _deviceCursorStore();
          return <String, dynamic>{
            'applied_seq': await cursors.appliedSeq(callerDeviceId),
          };

        // ── master 迁移 / 指针（v4，方案 §6.5）──
        case StoreOp.syncCursors:
          // 拉游标 = 升主种子窗口开启信号（短时授权 seed 读私有分区）
          seedAuth.authorize(callerDeviceId);
          final cursors = await _deviceCursorStore();
          return <String, dynamic>{'cursors': await cursors.all()};

        case StoreOp.masterPointerQuery:
          return <String, dynamic>{
            'master': await masterDeviceId(),
            'epoch': await MasterMigrationService.instance.currentEpoch(),
          };

        case StoreOp.masterMigrate:
          // 节流：防任意 owner 连打升主
          final now = DateTime.now();
          if (!loopback &&
              _lastMigrateAt != null &&
              now.difference(_lastMigrateAt!) < _migrateThrottle) {
            return _errorData(StoreError.badOp, 'migrate rate limited');
          }
          _lastMigrateAt = now;
          // 对端请求本机升主
          final result = await MasterMigrationService.instance.promoteSelf();
          return <String, dynamic>{
            'master': result.newMasterId,
            'epoch': result.epoch,
            'old_master_reachable': result.oldMasterReachable,
            'cursors': result.seededCursors,
            'broadcast_peers': result.broadcastPeers,
            'seeded_files': result.seededFiles,
            'hash_gate': result.hashGate.toJson(),
          };

        // ── 换机导入授权（v2，§5.4）──
        case StoreOp.importRequest:
          final auth = await _importAuthService();
          final created = await auth.createRequest(
            oldDevice: frame.payload['old_device'] as String,
            newDevice: callerDeviceId,
          );
          final req = created.request;
          _log.info(
              'import request from $callerDeviceId for ${req.oldDevice}'
              '${created.created ? '' : ' (deduped)'}',
              tag: _auditTag);
          if (created.created) {
            ImportRequestBus.instance.emitCreated(req);
          }
          return <String, dynamic>{
            'request_id': req.requestId,
            'status': req.status,
          };

        case StoreOp.importPending:
          final auth = await _importAuthService();
          final pending = await auth.pendingRequests();
          return <String, dynamic>{
            'requests': [for (final r in pending) r.toJson()],
          };

        case StoreOp.importGrant:
          // 仅 loopback（用户在场确认，ACL 已强制）
          final auth = await _importAuthService();
          final grant = await auth.grant(frame.payload['request_id'] as String);
          _log.info('import granted ${grant.grantId} to ${grant.newDevice}',
              tag: _auditTag);
          // 推送授权给请求方（新设备）
          unawaited(_pushGrantToRequester(grant));
          return <String, dynamic>{'grant': grant.toJson()};

        case StoreOp.importReject:
          final auth = await _importAuthService();
          await auth.reject(frame.payload['request_id'] as String);
          return <String, dynamic>{'rejected': true};

        case StoreOp.importGrants:
          final auth = await _importAuthService();
          final role = frame.payload['role'] as String? ?? 'received';
          final grants = role == 'issued'
              ? await auth.issuedGrants()
              : await auth.receivedGrants();
          return <String, dynamic>{
            'grants': [for (final g in grants) g.toJson()],
          };

        case StoreOp.spaceList:
          await store.spaceRegistry.load();
          return <String, dynamic>{
            'spaces': [
              for (final profile in store.spaceRegistry.listAll())
                profile.toJson()
            ],
          };

        case StoreOp.spaceDeclare:
          final name = frame.payload['name'] as String? ?? '';
          final profile = await store.spaceRegistry.declare(
            name: name,
            visibility: frame.payload['visibility'] as String? ?? 'private',
            encryption: frame.payload['encryption'] as String? ?? 'none',
            retention: frame.payload['retention'] as String? ?? 'none',
            importGrant: frame.payload['import_grant'] as String? ?? 'allowed',
          );
          await Directory(p.join(store.root.path, callerDeviceId, profile.name))
              .create(recursive: true);
          return <String, dynamic>{'space': profile.toJson()};

        case StoreOp.search:
          final q = '${frame.payload['q'] ?? ''}'.trim();
          if (q.isEmpty) {
            return _errorData(StoreError.badOp, 'empty query');
          }
          final rawLimit = frame.payload['limit'];
          final limit = rawLimit is int
              ? rawLimit
              : rawLimit is num
                  ? rawLimit.toInt()
                  : int.tryParse('$rawLimit') ?? 50;
          final results = await store.search(
            query: q,
            space: frame.payload['space'] as String?,
            device: frame.payload['device'] as String?,
            state: frame.payload['state'] as String?,
            limit: limit,
          );
          return <String, dynamic>{
            'query': q,
            'total': results.length,
            'results': results,
          };

        case StoreOp.eventsList:
          final sinceRaw = frame.payload['since'];
          final since = sinceRaw is int
              ? sinceRaw
              : sinceRaw is num
                  ? sinceRaw.toInt()
                  : int.tryParse('$sinceRaw') ?? 0;
          final limitRaw = frame.payload['limit'];
          final evLimit = limitRaw is int
              ? limitRaw
              : limitRaw is num
                  ? limitRaw.toInt()
                  : int.tryParse('$limitRaw') ?? 50;
          final listed = await store.eventLog.list(
            since: since,
            limit: evLimit,
            kind: frame.payload['kind'] as String?,
          );
          return <String, dynamic>{
            'events': listed.events,
            'latest_seq': listed.latestSeq,
          };

        default:
          return _errorData(StoreError.badOp, 'unsupported op ${frame.op}');
      }
    } on StoreException catch (e) {
      return _errorData(e.code, e.message);
    } on BadPathException catch (e) {
      return _errorData(StoreError.badPath, e.reason);
    } on FormatException catch (e) {
      return _errorData(StoreError.badOp, '$e');
    } catch (e) {
      _log.error('dispatch ${frame.op} failed', tag: _tag, error: e);
      return _errorData(StoreError.internal, '$e');
    }
  }

  /// runtime 分享细粒度判定：目录可导航；非目录文件仅放行附件/产物。
  /// 不存在/坏路径一律拒绝（不向未授权方泄露存在性）。
  Future<bool> _runtimeShareAllowsFile(
      LocalStore store, StoreFrame frame) async {
    try {
      final kind =
          await store.entityKind(frame.device!, frame.space!, frame.path!);
      return kind == 'dir' || RuntimeSharePolicy.allowsFileRead(frame.path!);
    } on StoreException {
      return false;
    }
  }

  /// 仅挡住 sync 镜像写入（commit/delete 带 `upto_seq`）与 `sync.hello`。
  /// 属主跨端写 workspaces、本机用户写入不得被升主栅栏误伤。
  static bool _needsMasterFence(StoreFrame frame) {
    if (frame.op == StoreOp.syncHello) return true;
    if (frame.op == StoreOp.commit || frame.op == StoreOp.delete) {
      return frame.payload['upto_seq'] is num;
    }
    return false;
  }
}

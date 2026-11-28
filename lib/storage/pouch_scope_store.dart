/// 按 scope 读写 hub 的 v3 袋子（[G4]）。
///
/// hub 的手机帧只认 `scope` + `pouch_id`（`crates/pouch/src/protocol.rs`）。
/// 这里把帧的收发收在一处，调用方只给 [PouchScope] 和路径，不再自己拼
/// `space`/`device`，也不自己拼地址（地址一律走 [PouchV2Uri]）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../peer/services/peer_connection_manager.dart';
import 'local_store.dart';
import 'pouch_local_socket.dart';
import 'pouch_scope.dart';
import 'pouch_session.dart';
import 'store_protocol.dart';

/// hub `list` 的一页：条目 + 下一页游标（没有更多时 `nextCursor` 为 null）。
class PouchListPage {
  const PouchListPage({required this.entries, this.nextCursor});

  final List<StoreEntry> entries;
  final String? nextCursor;

  bool get hasMore => (nextCursor ?? '').isNotEmpty;
}

/// scope 里一份文件的元数据（hub 的 `meta`）。
///
/// [version] 是读–改–写要回填给 `commit.expected_version` 的那个数字；
/// v3 的 `put` 必须声明期望版本（A 第 8 节），帧层不透传就没法做 CAS。
class PouchFileMeta {
  const PouchFileMeta({
    required this.path,
    required this.size,
    required this.version,
    required this.mtimeMs,
    this.sha256 = '',
  });

  final String path;
  final int size;
  final int version;
  final int mtimeMs;
  final String sha256;

  factory PouchFileMeta.fromJson(Map<String, dynamic> json) => PouchFileMeta(
        path: json['path'] as String? ?? '',
        size: (json['size'] as num?)?.toInt() ?? 0,
        version: (json['version'] as num?)?.toInt() ?? 0,
        mtimeMs: (json['mtime'] as num?)?.toInt() ??
            (json['mtime_ms'] as num?)?.toInt() ??
            0,
        sha256: json['sha256'] as String? ?? '',
      );
}

/// 与 hub 交换 v3 帧的传输层。测试里换成假实现，不碰网络。
abstract class PouchScopeTransport {
  /// 列 scope 下 `prefix` 开头的条目（hub 返回的是扁平的完整路径）。
  /// [cursor] 是上一页的 `next_cursor`，原样回给 hub。
  Future<PouchListPage> list({
    required String pouchId,
    required PouchScope scope,
    String? prefix,
    int limit = 1000,
    String? cursor,
  });

  /// 读整份文件；不存在返回 null。
  Future<Uint8List?> read({
    required String pouchId,
    required PouchScope scope,
    required String path,
  });

  /// 列 [prefix] 开头的 scope（字面前缀，例：slip:、group:）。
  ///
  /// hub 只回调用方能读的那些；读不到时抛 [StoreException]，空列表表示
  /// 「确实一个都没有」。
  Future<List<String>> scopes({
    required String pouchId,
    required String prefix,
  });

  /// 一份文件的元数据（含读–改–写要用的版本号）；不存在返回 null。
  Future<PouchFileMeta?> meta({
    required String pouchId,
    required PouchScope scope,
    required String path,
  });

  /// 写整份文件。
  ///
  /// [expectedVersion] 是读–改–写用的版本号（hub 的 commit.expected_version）：
  /// 带上它、而文件已经被别人改过时，hub 回 version_conflict，不会静默覆盖。
  Future<void> write({
    required String pouchId,
    required PouchScope scope,
    required String path,
    required Uint8List bytes,
    int? expectedVersion,
  });

  Future<void> delete({
    required String pouchId,
    required PouchScope scope,
    required String path,
  });
}

/// 主机侧索引搜索能力。老 host 不支持这个 op 时，[PouchScopeStore.search]
/// 会回落到翻 `list` 的客户端匹配。
abstract class PouchScopeSearchTransport {
  Future<List<Map<String, dynamic>>> search({
    required String pouchId,
    required PouchScope scope,
    required String query,
    String? prefix,
    int limit = 200,
  });
}

/// 走配对通道给 hub 发 `pouch` 帧（协议 v2：scope + pouch_id）。
class HubPouchScopeTransport
    implements PouchScopeTransport, PouchScopeSearchTransport {
  HubPouchScopeTransport({
    required this.peerId,
    required Future<bool> Function(String peerId, Map<String, dynamic> frame)
        send,
    Stream<PeerControlEvent>? events,
    Duration timeout = const Duration(seconds: 20),
  })  : _send = send,
        _events = events ?? PeerConnectionManager.instance.controlEvents,
        _timeout = timeout;

  /// 主机那条配对的 peer id。
  final String peerId;

  final Future<bool> Function(String peerId, Map<String, dynamic> frame) _send;
  final Stream<PeerControlEvent> _events;
  final Duration _timeout;
  final _uuid = const Uuid();

  /// 单块大小：hub 的暂存上限 20 MB，这里取常用的 64 KiB。
  static const chunkSize = 64 * 1024;

  @override
  Future<PouchListPage> list({
    required String pouchId,
    required PouchScope scope,
    String? prefix,
    int limit = 1000,
    String? cursor,
  }) async {
    final data = await _call(
      op: StoreOp.list,
      pouchId: pouchId,
      scope: scope,
      fields: <String, dynamic>{
        if (prefix != null && prefix.isNotEmpty) 'path': prefix,
        'limit': limit,
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    return _pageOf(data);
  }

  @override
  Future<List<Map<String, dynamic>>> search({
    required String pouchId,
    required PouchScope scope,
    required String query,
    String? prefix,
    int limit = 200,
  }) async {
    final data = await _call(
      op: StoreOp.search,
      pouchId: pouchId,
      scope: scope,
      fields: <String, dynamic>{
        'q': query,
        if (prefix != null && prefix.isNotEmpty) 'path': prefix,
        'limit': limit,
      },
    );
    return _searchResultsOf(data);
  }

  @override
  Future<Uint8List?> read({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async {
    final out = BytesBuilder(copy: false);
    var offset = 0;
    while (true) {
      final Map<String, dynamic> data;
      try {
        data = await _call(
          op: StoreOp.read,
          pouchId: pouchId,
          scope: scope,
          fields: <String, dynamic>{
            'path': path,
            'offset': offset,
            'length': chunkSize,
          },
        );
      } on StoreException catch (e) {
        if (e.code == StoreError.notFound) return null;
        rethrow;
      }
      final encoded = data['data'] as String? ?? '';
      final bytes = encoded.isEmpty ? Uint8List(0) : base64Decode(encoded);
      if (bytes.isNotEmpty) out.add(bytes);
      final size = (data['size'] as num?)?.toInt() ?? 0;
      final eof = data['eof'] == true;
      offset += bytes.length;
      if (eof || bytes.isEmpty || offset >= size) break;
    }
    return out.takeBytes();
  }

  @override
  Future<void> write({
    required String pouchId,
    required PouchScope scope,
    required String path,
    required Uint8List bytes,
    int? expectedVersion,
  }) async {
    final normalized = normalizeStorePath(path);
    final begin = await _call(
      op: StoreOp.writeBegin,
      pouchId: pouchId,
      scope: scope,
      fields: <String, dynamic>{
        'path': normalized,
        'size': bytes.length,
      },
    );
    final uploadId = (begin['upload_id'] as String?)?.trim() ?? '';
    if (uploadId.isEmpty) {
      throw StoreException(StoreError.internal, 'write.begin 没有 upload_id');
    }
    try {
      var offset = 0;
      do {
        final end = (offset + chunkSize) > bytes.length
            ? bytes.length
            : offset + chunkSize;
        await _call(
          op: StoreOp.writeChunk,
          pouchId: pouchId,
          scope: scope,
          fields: <String, dynamic>{
            'upload_id': uploadId,
            'offset': offset,
            'data': base64Encode(bytes.sublist(offset, end)),
          },
        );
        offset = end;
      } while (offset < bytes.length);
      await _call(
        op: StoreOp.commit,
        pouchId: pouchId,
        scope: scope,
        fields: <String, dynamic>{
          'upload_ids': [uploadId],
          if (expectedVersion != null) 'expected_version': expectedVersion,
        },
      );
    } catch (_) {
      await abortInFlightUpload(
        (op, fields) async {
          await _call(
            op: op,
            pouchId: pouchId,
            scope: scope,
            fields: fields,
            timeout: const Duration(seconds: 2),
          );
        },
        uploadId,
      );
      rethrow;
    }
  }

  @override
  Future<void> delete({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async {
    await _call(
      op: StoreOp.delete,
      pouchId: pouchId,
      scope: scope,
      fields: <String, dynamic>{'path': normalizeStorePath(path)},
    );
  }

  @override
  Future<List<String>> scopes({
    required String pouchId,
    required String prefix,
  }) async {
    final data = await _call(
      op: StoreOp.scopes,
      pouchId: pouchId,
      fields: <String, dynamic>{'prefix': prefix},
    );
    return _scopesOf(data);
  }

  @override
  Future<PouchFileMeta?> meta({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async {
    try {
      final data = await _call(
        op: StoreOp.meta,
        pouchId: pouchId,
        scope: scope,
        fields: <String, dynamic>{'path': path},
      );
      return PouchFileMeta.fromJson(data);
    } on StoreException catch (e) {
      if (e.code == StoreError.notFound) return null;
      rethrow;
    }
  }

  /// [timeout] 只给「尽力而为」的帧用（撤上传）：普通读写仍用 [_timeout]。
  /// 超时必须由这次 _call 自己收尾，外层再套一层 Future.timeout 会留下一个
  /// 没人等、还占着控制流订阅的 20 秒 future。
  Future<Map<String, dynamic>> _call({
    required String op,
    required String pouchId,
    PouchScope? scope,
    Map<String, dynamic> fields = const {},
    Duration? timeout,
  }) async {
    final reqId = 'p-${_uuid.v4()}';
    final effectiveTimeout = timeout ?? _timeout;
    final done = Completer<Map<String, dynamic>>();
    final sub = _events.listen((event) {
      if (done.isCompleted) return;
      if (event.peerId != peerId) return;
      final type = event.type;
      if (type == 'peer_busy') {
        // 主机队列满 / 限流：这一帧没被收下。pouchRequestFrame 现在带
        // request_id，拒收回执能精确对上被拒的那一帧，不该打断别的同时在途
        // 的 pouch 调用。老主机回执里没有 request_id（空串）时才按「同一条
        // 连接上被拒」兜底立刻失败，别让调用方白等一次超时。
        final busyId = event.data['request_id'];
        if (busyId is String && busyId.isNotEmpty && busyId != reqId) return;
        final message = (event.data['message'] as String?)?.trim();
        done.completeError(StoreException(
          StoreError.masterOffline,
          message != null && message.isNotEmpty ? message : '主机正忙，请稍后重试',
        ));
        return;
      }
      if (type != 'pouch') return;
      final data = event.data;
      if (data['req_id'] != reqId) return;
      final responseOp = data['op'] as String?;
      if (responseOp == StoreOp.result) {
        final payload = data['data'];
        done.complete(payload is Map
            ? Map<String, dynamic>.from(payload)
            : <String, dynamic>{});
      } else if (responseOp == StoreOp.error) {
        done.completeError(StoreException(
          (data['code'] as String?)?.trim().isNotEmpty == true
              ? data['code'] as String
              : StoreError.internal,
          (data['message'] as String?) ?? '',
        ));
      }
    });
    try {
      final sent = await _send(
        peerId,
        pouchRequestFrame(
          op: op,
          reqId: reqId,
          pouchId: pouchId,
          scope: scope,
          fields: fields,
        ),
      ).timeout(effectiveTimeout, onTimeout: () => false);
      if (!sent) {
        throw StoreException(StoreError.masterOffline, '连不上这台主机');
      }
      return await done.future.timeout(
        effectiveTimeout,
        onTimeout: () => throw StoreException(
          StoreError.masterOffline,
          '$op 超时',
        ),
      );
    } finally {
      await sub.cancel();
    }
  }
}

/// 一条 pouch v2 帧（配对通道和本机 socket 共用同一份字段）。
///
/// [scope] 为 null 时不带 scope 字段：只有 scopes（按前缀列）用得到。
/// 同时带 `req_id` 与 `request_id`：帧层用前者回包，peer 服务的拒收回执
/// （`peer_busy` / rate_limited）只认后者。缺了它，主机忙时所有在途 pouch
/// 调用都会收到一条 request_id 为空的广播并一起失败；补上之后拒收只对
/// 被拒的那一帧生效。
Map<String, dynamic> pouchRequestFrame({
  required String op,
  required String reqId,
  required String pouchId,
  PouchScope? scope,
  Map<String, dynamic> fields = const <String, dynamic>{},
}) =>
    <String, dynamic>{
      'type': kStoreControlType,
      'ns': kStoreControlType,
      'op': op,
      'v': 2,
      'req_id': reqId,
      'request_id': reqId,
      'pouch_id': pouchId,
      if (scope != null) 'scope': scope.id,
      ...fields,
    };

/// begin 之后任一步失败，都要主动把这次在途写入撤掉。
///
/// 主机把每次 `write.begin` 记成一条 upload，按设备只给 8 个槽位；断连、
/// 超时、commit 回错都会让半截上传占着槽位不放，攒满之后这台设备就再也
/// 写不进任何东西（连玉简正文也算一次「上传」，界面却报「上传文件太多」）。
/// 撤不掉也不能盖掉原始异常：新主机对闲置上传有 10 分钟 TTL 兜底，老主机
/// 不认这个 op 会回 bad_op。短超时由调用方传给自己的 _call（见 write），
/// 发送、连接、回包都在 _call 内部封顶并由它自己收尾订阅 / socket，
/// 既不留没人等的 future，也不会把 write() 卡死在半开连接上。
Future<void> abortInFlightUpload(
  Future<void> Function(String op, Map<String, dynamic> fields) send,
  String uploadId,
) async {
  try {
    await send(StoreOp.writeAbort, <String, dynamic>{'upload_id': uploadId});
  } catch (_) {
    // 回执丢了 / 上传其实已经 commit 成功 / 主机还没有这个 op。
  }
}

/// `scopes` 的 "data" → scope id 列表。
List<String> _scopesOf(Map<String, dynamic> data) {
  final raw = data['scopes'] as List? ?? const [];
  return <String>[
    for (final item in raw)
      if (item is String && item.trim().isNotEmpty) item.trim(),
  ];
}

/// `list` 的 "data" → 一页。
PouchListPage _pageOf(Map<String, dynamic> data) {
  final raw = data['entries'] as List? ?? const [];
  final next = (data['next_cursor'] as String?)?.trim() ?? '';
  return PouchListPage(
    entries: <StoreEntry>[
      for (final item in raw)
        if (item is Map) StoreEntry.fromJson(Map<String, dynamic>.from(item)),
    ],
    nextCursor: next.isEmpty ? null : next,
  );
}

/// `search` 的 "data" → 命中条目（元数据 + uri/score）。
List<Map<String, dynamic>> _searchResultsOf(Map<String, dynamic> data) {
  final raw = data['results'] as List? ?? const [];
  return <Map<String, dynamic>>[
    for (final item in raw)
      if (item is Map) Map<String, dynamic>.from(item),
  ];
}

int _pathSearchScore(String name, String path, String token) {
  if (name == token) return 500;
  if (name.startsWith(token)) return 400;
  if (name.contains(token)) return 300;
  if (path.contains(token)) return 100;
  return 0;
}

/// 走本机 hub 的 Unix socket（未配对、App 就装在 hub 那台机器上）。
///
/// 帧和配对通道是同一套，只有传输不同：一条连接一次请求，回包按换行分隔，
/// 带同一个 `req_id`。socket 不在时调用方根本拿不到这个 transport
/// （见 [findLocalPouchEndpoint]）；运行中连不上按 `masterOffline` 报。
class LocalPouchSocketTransport
    implements PouchScopeTransport, PouchScopeSearchTransport {
  LocalPouchSocketTransport({
    required this.socketPath,
    required this.pouchId,
    this.timeout = const Duration(seconds: 20),
  });

  final String socketPath;
  final String pouchId;
  final Duration timeout;
  final _uuid = const Uuid();

  /// 与配对通道同块大小：hub 的帧层暂存上限 20 MB。
  static const chunkSize = HubPouchScopeTransport.chunkSize;

  @override
  Future<PouchListPage> list({
    required String pouchId,
    required PouchScope scope,
    String? prefix,
    int limit = 1000,
    String? cursor,
  }) async {
    final data = await _call(
      StoreOp.list,
      scope,
      fields: <String, dynamic>{
        if (prefix != null && prefix.isNotEmpty) 'path': prefix,
        'limit': limit,
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    return _pageOf(data);
  }

  @override
  Future<List<Map<String, dynamic>>> search({
    required String pouchId,
    required PouchScope scope,
    required String query,
    String? prefix,
    int limit = 200,
  }) async {
    final data = await _call(
      StoreOp.search,
      scope,
      fields: <String, dynamic>{
        'q': query,
        if (prefix != null && prefix.isNotEmpty) 'path': prefix,
        'limit': limit,
      },
    );
    return _searchResultsOf(data);
  }

  @override
  Future<Uint8List?> read({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async {
    final out = BytesBuilder(copy: false);
    var offset = 0;
    while (true) {
      final Map<String, dynamic> data;
      try {
        data = await _call(
          StoreOp.read,
          scope,
          fields: <String, dynamic>{
            'path': path,
            'offset': offset,
            'length': chunkSize,
          },
        );
      } on StoreException catch (e) {
        if (e.code == StoreError.notFound) return null;
        rethrow;
      }
      final encoded = data['data'] as String? ?? '';
      final bytes = encoded.isEmpty ? Uint8List(0) : base64Decode(encoded);
      if (bytes.isNotEmpty) out.add(bytes);
      final size = (data['size'] as num?)?.toInt() ?? 0;
      final eof = data['eof'] == true;
      offset += bytes.length;
      if (eof || bytes.isEmpty || offset >= size) break;
    }
    return out.takeBytes();
  }

  @override
  Future<void> write({
    required String pouchId,
    required PouchScope scope,
    required String path,
    required Uint8List bytes,
    int? expectedVersion,
  }) async {
    final normalized = normalizeStorePath(path);
    final begin = await _call(
      StoreOp.writeBegin,
      scope,
      fields: <String, dynamic>{'path': normalized, 'size': bytes.length},
    );
    final uploadId = (begin['upload_id'] as String?)?.trim() ?? '';
    if (uploadId.isEmpty) {
      throw StoreException(StoreError.internal, 'write.begin 没有 upload_id');
    }
    try {
      var offset = 0;
      do {
        final end = (offset + chunkSize) > bytes.length
            ? bytes.length
            : offset + chunkSize;
        await _call(
          StoreOp.writeChunk,
          scope,
          fields: <String, dynamic>{
            'upload_id': uploadId,
            'offset': offset,
            'data': base64Encode(bytes.sublist(offset, end)),
          },
        );
        offset = end;
      } while (offset < bytes.length);
      await _call(
        StoreOp.commit,
        scope,
        fields: <String, dynamic>{
          'upload_ids': [uploadId],
          if (expectedVersion != null) 'expected_version': expectedVersion,
        },
      );
    } catch (_) {
      await abortInFlightUpload(
        (op, fields) async {
          await _call(
            op,
            scope,
            fields: fields,
            timeoutOverride: const Duration(seconds: 2),
          );
        },
        uploadId,
      );
      rethrow;
    }
  }

  @override
  Future<void> delete({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async {
    await _call(
      StoreOp.delete,
      scope,
      fields: <String, dynamic>{'path': normalizeStorePath(path)},
    );
  }

  @override
  Future<List<String>> scopes({
    required String pouchId,
    required String prefix,
  }) async {
    final data = await _call(
      StoreOp.scopes,
      null,
      fields: <String, dynamic>{'prefix': prefix},
    );
    return _scopesOf(data);
  }

  @override
  Future<PouchFileMeta?> meta({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async {
    try {
      final data = await _call(
        StoreOp.meta,
        scope,
        fields: <String, dynamic>{'path': path},
      );
      return PouchFileMeta.fromJson(data);
    } on StoreException catch (e) {
      if (e.code == StoreError.notFound) return null;
      rethrow;
    }
  }

  /// [scope] 为 null 时不带 scope 字段（scopes 按前缀列，没有单个 scope）。
  /// [timeout] 只给撤上传这类尽力而为的帧缩短等待，普通读写仍用 [timeout]。
  Future<Map<String, dynamic>> _call(
    String op,
    PouchScope? scope, {
    Map<String, dynamic> fields = const <String, dynamic>{},
    Duration? timeoutOverride,
  }) async {
    final effectiveTimeout = timeoutOverride ?? timeout;
    final reqId = 'l-${_uuid.v4()}';
    final Socket socket;
    try {
      socket = await Socket.connect(
        InternetAddress(socketPath, type: InternetAddressType.unix),
        0,
        timeout: effectiveTimeout,
      );
    } catch (e) {
      throw StoreException(StoreError.masterOffline, '连不上本机 hub：$e');
    }
    final done = Completer<Map<String, dynamic>>();
    late final StreamSubscription<String> sub;
    sub = socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
      (line) {
        if (done.isCompleted) return;
        Object? decoded;
        try {
          decoded = jsonDecode(line);
        } catch (_) {
          done.completeError(
            StoreException(StoreError.internal, 'hub 回包不是 JSON'),
          );
          return;
        }
        if (decoded is! Map) {
          done.completeError(
            StoreException(StoreError.internal, 'hub 回包不是对象'),
          );
          return;
        }
        final reply = Map<String, dynamic>.from(decoded);
        final responseOp = reply['op'] as String?;
        if (responseOp == StoreOp.result) {
          final payload = reply['data'];
          done.complete(payload is Map
              ? Map<String, dynamic>.from(payload)
              : <String, dynamic>{});
        } else {
          final code = (reply['code'] as String?)?.trim() ?? '';
          done.completeError(StoreException(
            code.isEmpty ? StoreError.internal : code,
            (reply['message'] as String?) ?? '',
          ));
        }
      },
      onError: (Object e) {
        if (!done.isCompleted) {
          done.completeError(
            StoreException(StoreError.masterOffline, '本机 hub 出错：$e'),
          );
        }
      },
      onDone: () {
        if (!done.isCompleted) {
          done.completeError(
            StoreException(StoreError.masterOffline, '本机 hub 断开了连接'),
          );
        }
      },
    );
    try {
      socket.add(utf8.encode('${jsonEncode(pouchRequestFrame(
        op: op,
        reqId: reqId,
        pouchId: pouchId,
        scope: scope,
        fields: fields,
      ))}\n'));
      // 发送也要有上限：半开连接上 flush 可能永远不返回，撤上传这种尽力而为
      // 的帧不能把整个 write() 卡住。超时由这次 _call 自己抛，finally 会销毁
      // socket，不留悬挂连接。
      await socket.flush().timeout(
        effectiveTimeout,
        onTimeout: () => throw StoreException(
          StoreError.masterOffline,
          '$op 发送超时',
        ),
      );
      return await done.future.timeout(
        effectiveTimeout,
        onTimeout: () => throw StoreException(
          StoreError.masterOffline,
          '$op 超时',
        ),
      );
    } finally {
      await sub.cancel();
      socket.destroy();
    }
  }
}

/// 当前登录的袋子 + 主机通道；没登录返回 null。
Future<HubPouchScopeTransport?> activeHubPouchTransport() async {
  final session = await PouchSessionStore.readActive();
  if (session == null || session.hostPeerId.isEmpty) return null;
  return HubPouchScopeTransport(
    peerId: session.hostPeerId,
    send: (peerId, frame) =>
        PeerConnectionManager.instance.sendControl(peerId, frame),
  );
}

/// scope 的读写出入口：地址从这里格式化，别处不许拼字符串。
class PouchScopeStore {
  PouchScopeStore({required this.transport, required this.pouchId});

  final PouchScopeTransport transport;

  /// 当前袋子的 id（帧里的 `pouch_id`，也是地址的第一段）。
  final String pouchId;

  /// 老 host 回 `bad_op` 后就不再每敲一次都试一遍索引搜索。
  bool _searchOpUnsupported = false;

  /// 老 host 回落搜索用的扁平清单；30 秒内复用，上传/删除时清掉。
  final Map<String, ({List<StoreEntry> files, int atMs})> _fallbackSearchLists =
      <String, ({List<StoreEntry> files, int atMs})>{};
  static const int _fallbackSearchTtlMs = 30 * 1000;
  static const int _fallbackSearchCacheLimit = 4;

  /// 文件夹内容变了（上传/删除）时让老 host 的回落搜索重新拉清单。
  void clearSearchCache() => _fallbackSearchLists.clear();

  /// 列 `scope` 下 [path] 这一层的子项（目录折叠成一条）。
  ///
  /// hub 的 `list` 是分页的（[limit] 一页、`next_cursor` 接下一页）：这里把
  /// 所有页都翻完再折叠，调用方拿到的仍是"一整层"。
  Future<List<StoreEntry>> listChildren(
    PouchScope scope, {
    String path = '',
    int limit = 1000,
  }) async {
    final prefix = path.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final flat = <StoreEntry>[];
    String? cursor;
    do {
      final page = await transport.list(
        pouchId: pouchId,
        scope: scope,
        prefix: prefix.isEmpty ? null : prefix,
        limit: limit,
        cursor: cursor,
      );
      flat.addAll(page.entries);
      if (page.entries.isEmpty) break;
      cursor = page.nextCursor;
    } while (cursor != null && cursor.isNotEmpty);
    return foldScopeListing(flat, path: prefix);
  }

  /// 列 [prefix] 开头的 scope（玉简、群共享目录这类入口）。
  ///
  /// 空列表 = 确实一个都没有；读不到会抛 [StoreException]（带错误码），
  /// 调用方不要把它当空态。
  Future<List<String>> scopes(String prefix) =>
      transport.scopes(pouchId: pouchId, prefix: prefix);

  /// 这个 scope 里最近改过的文件（翻整个 scope，不限层级）。
  ///
  /// 「最近」按文件的 mtime 算：上传、覆盖、从别处同步进来都会刷新它，
  /// 不另外记访问日志（v3 没有，记了也只在这台设备上看得到）。
  /// 读不到时抛 [StoreException]，调用方别当空态。
  Future<List<StoreEntry>> recentFiles(
    PouchScope scope, {
    int limit = 20,
  }) async {
    final flat = <StoreEntry>[];
    String? cursor;
    do {
      final page = await transport.list(
        pouchId: pouchId,
        scope: scope,
        limit: 1000,
        cursor: cursor,
      );
      flat.addAll(page.entries);
      if (page.entries.isEmpty) break;
      cursor = page.nextCursor;
    } while (cursor != null && cursor.isNotEmpty);
    return recentScopeFiles(flat, limit: limit);
  }

  /// 平铺列出 scope 里的文件，供客户端搜索 / 统计用。
  ///
  /// v3 的 `list` 本身就是扁平路径（不带目录记录），这里只负责翻页并截断
  /// 扫描量，不折叠目录。默认最多扫 5000 条，和旧版搜索的上限一致。
  Future<List<StoreEntry>> listFiles(
    PouchScope scope, {
    int scanLimit = 5000,
  }) async {
    final cap = scanLimit < 1 ? 1 : scanLimit;
    final out = <StoreEntry>[];
    String? cursor;
    while (out.length < cap) {
      final page = await transport.list(
        pouchId: pouchId,
        scope: scope,
        limit: 1000,
        cursor: cursor,
      );
      for (final entry in page.entries) {
        if (entry.isDir) continue;
        out.add(entry);
        if (out.length >= cap) break;
      }
      cursor = page.nextCursor;
      if (cursor == null || cursor.isEmpty) break;
    }
    return out;
  }

  /// 在 host 的 SQLite 索引里搜当前 scope 的路径。
  ///
  /// 新 host 走 `search` op：SQL 里先按 token 过滤，只回命中条目。老 host
  /// 不认这个 op（`bad_op`）时回落到 [listFiles] + 客户端路径匹配。
  Future<List<StoreEntry>> search(
    PouchScope scope, {
    required String query,
    String prefix = '',
    int limit = 200,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const <StoreEntry>[];
    final cap = limit.clamp(1, 500);
    final searchTransport = transport is PouchScopeSearchTransport
        ? transport as PouchScopeSearchTransport
        : null;
    if (!_searchOpUnsupported && searchTransport != null) {
      try {
        final rows = await searchTransport.search(
          pouchId: pouchId,
          scope: scope,
          query: q,
          prefix: prefix,
          limit: cap,
        );
        return <StoreEntry>[
          for (final row in rows)
            if ((row['path'] as String? ?? '').trim().isNotEmpty)
              StoreEntry.fromJson(row),
        ];
      } on StoreException catch (e) {
        if (e.code != StoreError.badOp) rethrow;
        _searchOpUnsupported = true;
      }
    }

    // 老 host / 假 transport：把同一个 scope 的扁平清单拉回来再过滤。
    final tokens = q
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .take(8)
        .toList();
    if (tokens.isEmpty) return const <StoreEntry>[];
    final normalizedPrefix = prefix.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final now = DateTime.now().millisecondsSinceEpoch;
    final cached = _fallbackSearchLists[scope.id];
    var files = cached != null && now - cached.atMs < _fallbackSearchTtlMs
        ? cached.files
        : null;
    if (files == null) {
      files = await listFiles(scope);
      _rememberFallbackList(scope.id, files);
    }
    final scored = <({StoreEntry entry, int score})>[];
    for (final entry in files) {
      if (normalizedPrefix.isNotEmpty &&
          entry.path != normalizedPrefix &&
          !entry.path.startsWith('$normalizedPrefix/')) {
        continue;
      }
      final path = entry.path.toLowerCase();
      final name = path.split('/').last;
      var score = 0;
      var matched = true;
      for (final token in tokens) {
        final tokenScore = _pathSearchScore(name, path, token);
        if (tokenScore <= 0) {
          matched = false;
          break;
        }
        score += tokenScore;
      }
      if (matched) scored.add((entry: entry, score: score));
    }
    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return b.entry.mtimeMs.compareTo(a.entry.mtimeMs);
    });
    return <StoreEntry>[for (final item in scored.take(cap)) item.entry];
  }

  void _rememberFallbackList(String scopeId, List<StoreEntry> files) {
    _fallbackSearchLists.remove(scopeId);
    _fallbackSearchLists[scopeId] = (
      files: files,
      atMs: DateTime.now().millisecondsSinceEpoch,
    );
    while (_fallbackSearchLists.length > _fallbackSearchCacheLimit) {
      _fallbackSearchLists.remove(_fallbackSearchLists.keys.first);
    }
  }

  /// 读一份文件；不存在返回 null。
  Future<Uint8List?> read(PouchScope scope, String path) =>
      transport.read(pouchId: pouchId, scope: scope, path: path);

  /// 一份文件的元数据（含版本号）；不存在返回 null。
  Future<PouchFileMeta?> meta(PouchScope scope, String path) =>
      transport.meta(pouchId: pouchId, scope: scope, path: path);

  /// 写一份文件，返回它的 v3 地址。
  ///
  /// [expectedVersion] 是读–改–写带上的版本号；文件被别人改过时抛
  /// `version_conflict`，不会静默覆盖。
  Future<String> write(
    PouchScope scope,
    String path,
    Uint8List bytes, {
    int? expectedVersion,
  }) async {
    final normalized = scopeStorePath(path);
    await transport.write(
      pouchId: pouchId,
      scope: scope,
      path: normalized,
      bytes: bytes,
      expectedVersion: expectedVersion,
    );
    return uriFor(scope, normalized).format();
  }

  Future<void> delete(PouchScope scope, String path) => transport.delete(
        pouchId: pouchId,
        scope: scope,
        path: scopeStorePath(path),
      );

  /// 这只袋子里某个 scope 的地址。
  PouchV2Uri uriFor(PouchScope scope, [String path = '']) =>
      PouchV2Uri(pouchId: pouchId, scope: scope.id, path: path);
}

/// scope 里的路径：允许调用方带前导 `/`（从地址里抄来的），其余按 store
/// 路径规则规范化（拒绝穿越与点段）。
String scopeStorePath(String path) =>
    normalizeStorePath(path.trim().replaceAll(RegExp(r'^/+'), ''));

/// 内部记账/占位条目：`.keep` 这类点开头的文件不进「最近」。
bool isInternalScopeFile(String path) =>
    path.split('/').where((s) => s.isNotEmpty).lastOrNull?.startsWith('.') ??
    false;

/// 一堆扁平条目里最近改过的文件（新→旧，最多 [limit] 条）。
///
/// 丢掉目录条目和点开头的文件；mtime 相同的按路径排，顺序稳定（测试可复现）。
List<StoreEntry> recentScopeFiles(
  Iterable<StoreEntry> entries, {
  int limit = 20,
}) {
  final files = entries
      .where((entry) => !entry.isDir && !isInternalScopeFile(entry.path))
      .toList()
    ..sort((a, b) {
      final byTime = b.mtimeMs.compareTo(a.mtimeMs);
      return byTime != 0 ? byTime : a.path.compareTo(b.path);
    });
  if (files.length > limit) return files.sublist(0, limit);
  return files;
}

/// hub 的 `list` 回的是扁平路径；浏览器只要当前一层的子项。
///
/// - `docs/a.md` → 文件 `docs/a.md`；
/// - `docs/sub/b.md` → 目录 `docs/sub`；
/// - 与 `path` 不在同一层的条目丢掉。
List<StoreEntry> foldScopeListing(
  Iterable<StoreEntry> entries, {
  String path = '',
}) {
  final prefix = path.trim().replaceAll(RegExp(r'^/+|/+$'), '');
  final dirs = <String, int>{};
  final files = <StoreEntry>[];
  for (final entry in entries) {
    final entryPath = entry.path.trim().replaceAll(RegExp(r'^/+'), '');
    if (entryPath.isEmpty) continue;
    final String rest;
    if (prefix.isEmpty) {
      rest = entryPath;
    } else if (entryPath == prefix) {
      continue;
    } else if (entryPath.startsWith('$prefix/')) {
      rest = entryPath.substring(prefix.length + 1);
    } else {
      continue;
    }
    if (rest.isEmpty) continue;
    final slash = rest.indexOf('/');
    if (slash < 0) {
      if (!entry.isDir) files.add(entry);
      continue;
    }
    final name = rest.substring(0, slash);
    final childPath = prefix.isEmpty ? name : '$prefix/$name';
    final mtime = dirs[childPath];
    if (mtime == null || entry.mtimeMs > mtime) {
      dirs[childPath] = entry.mtimeMs;
    }
  }
  final out = <StoreEntry>[
    for (final item in dirs.entries)
      StoreEntry(
        path: item.key,
        size: 0,
        sha256: '',
        mtimeMs: item.value,
        kind: 'dir',
      ),
    ...files,
  ]..sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return a.path.compareTo(b.path);
    });
  return out;
}

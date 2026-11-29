/// 本机自装的帧服务（P1-2）。
///
/// App 只发 `app` 帧、按 `request_id` 收 `app_result` / `app_error`；
/// 安装态、授权判定、版本与包校验全在主机（D1 / D14）。管理 op 走
/// 已认证连接 + 主机确认门的 `approval_token`，运行 op 走
/// `install_session_token`。
library;

import 'dart:async';

import 'package:uuid/uuid.dart';

import '../../peer/models/app_frames.dart';
import '../../peer/services/peer_connection_manager.dart';
import '../../storage/pouch_session.dart';
import 'miniapp_install_models.dart';

typedef MiniAppInstallSender = Future<bool> Function(
  String peerId,
  Map<String, dynamic> frame,
);

class MiniAppInstallException implements Exception {
  const MiniAppInstallException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

class MiniAppInstallService {
  MiniAppInstallService({
    MiniAppInstallSender? send,
    Future<PouchSession?> Function()? readActive,
    this.peerId,
    Stream<PeerControlEvent>? events,
    this.timeout = const Duration(seconds: 15),
  })  : _send = send ?? PeerConnectionManager.instance.sendControl,
        _readActive = readActive ?? PouchSessionStore.readActive,
        events = events ?? PeerConnectionManager.instance.controlEvents;

  final MiniAppInstallSender _send;
  final Future<PouchSession?> Function() _readActive;
  /// 测试注入：跳过读登录态。
  final String? peerId;
  final Stream<PeerControlEvent> events;
  final Duration timeout;
  final Uuid _uuid = const Uuid();

  Future<MiniAppInstallPrepare> prepare({
    required String appId,
    required String draftId,
    String source = 'self',
  }) async {
    final reply = await _requestRaw(
      'install',
      <String, Object?>{
        'phase': 'prepare',
        'app_id': appId,
        'draft_id': draftId,
        'source': source,
      },
    );
    return MiniAppInstallPrepare.fromJson(reply);
  }

  Future<MiniAppInstallResult> commit({
    required String approvalToken,
    required Map<String, bool> grants,
    String source = 'self',
  }) async {
    final reply = await _requestRaw(
      'install',
      <String, Object?>{
        'phase': 'commit',
        'source': source,
        'grants': grants,
      },
      approvalToken: approvalToken,
    );
    return MiniAppInstallResult.fromJson(reply);
  }

  Future<List<MiniAppInstalledApp>> list() async {
    final reply = await _requestRaw('list', const <String, Object?>{});
    final apps = reply['apps'];
    if (apps is! List) return const <MiniAppInstalledApp>[];
    return apps
        .map(MiniAppInstalledApp.fromJson)
        .where((app) => app.appId.isNotEmpty)
        .toList(growable: false);
  }

  Future<MiniAppInstalledApp> detail(String appId) async {
    final reply = await _requestRaw('get', <String, Object?>{'app_id': appId});
    return MiniAppInstalledApp.fromJson(reply);
  }

  Future<MiniAppOpenedApp> open(String appId) async {
    final reply = await _requestRaw('open', <String, Object?>{'app_id': appId});
    return MiniAppOpenedApp.fromJson(reply);
  }

  Future<Map<String, String>> setPermissions({
    required String appId,
    required String approvalToken,
    required Map<String, bool> grants,
  }) async {
    final reply = await _requestRaw(
      'permission',
      <String, Object?>{
        'app_id': appId,
        'grants': grants,
      },
      approvalToken: approvalToken,
    );
    return _stringMap(reply['grants']);
  }

  Future<void> uninstall({
    required String appId,
    required String approvalToken,
  }) async {
    await _requestRaw(
      'uninstall',
      <String, Object?>{'app_id': appId},
      approvalToken: approvalToken,
    );
  }

  /// 已安装应用的 render / eval / invoke。`MiniAppInstalledExecutor` 用它
  /// 把主机能力结果带回来，App 侧运行时只是镜像。
  Future<Map<String, Object?>> runtime({
    required String op,
    required String appId,
    required String installSessionToken,
    Map<String, Object?> fields = const <String, Object?>{},
    String? requestId,
  }) async {
    final id = requestId ?? _uuid.v4();
    final frame = buildAppInstalledRuntimeRequest(
      requestId: id,
      op: op,
      appId: appId,
      installSessionToken: installSessionToken,
      fields: fields,
    );
    return _sendFrame(frame, id);
  }

  Future<Map<String, Object?>> _requestRaw(
    String op,
    Map<String, Object?> fields, {
    String? approvalToken,
  }) async {
    final requestId = _uuid.v4();
    final appId = fields['app_id'] as String?;
    final frame = buildAppManagementRequest(
      requestId: requestId,
      op: op,
      appId: appId,
      fields: fields,
      approvalToken: approvalToken,
    );
    return _sendFrame(frame, requestId);
  }

  Future<Map<String, Object?>> _sendFrame(
    Map<String, dynamic> frame,
    String requestId,
  ) async {
    final validation = validateAppRequest(frame);
    if (validation != null) {
      throw MiniAppInstallException(validation, 'app 帧本地校验失败');
    }
    final host = peerId ?? (await _readActive())?.hostPeerId ?? '';
    if (host.trim().isEmpty) {
      throw const MiniAppInstallException('E_OFFLINE', '还没有连接主机');
    }
    final done = Completer<Map<String, dynamic>>();
    void offline(Object error, [StackTrace? stack]) {
      if (!done.isCompleted) {
        done.completeError(
          MiniAppInstallException('E_OFFLINE', '与主机的连接已断开: $error'),
        );
      }
    }

    final sub = events.listen(
      (event) {
        if (done.isCompleted) return;
        if (event.peerId != host) return;
        final type = AppFrameType.fromWire(event.data['type']);
        if (type != AppFrameType.appResult && type != AppFrameType.appError) {
          return;
        }
        if (event.data['request_id'] != requestId) return;
        // 会话级 request_id 可能被缓存复用；op 不一致必须当成串帧丢弃，
        // 不能把别的 op 的 result 当成当前请求消费。
        final op = event.data['op'];
        if (op is String && op.isNotEmpty && op != frame['op']) {
          return;
        }
        done.complete(event.data);
      },
      onError: offline,
      onDone: () => offline('control stream closed'),
    );
    try {
      final sent = await _send(host, frame);
      if (!sent) {
        throw const MiniAppInstallException('E_OFFLINE', '控制帧没有发出去');
      }
      final reply = await done.future.timeout(timeout);
      if (reply['type'] == AppFrameType.appError.wireName) {
        final error = reply['error'];
        final code = error is Map && error['code'] is String
            ? error['code'] as String
            : null;
        final message = error is Map && error['message'] is String
            ? error['message'] as String
            : null;
        throw MiniAppInstallException(
          code ?? kAppErrorCapabilityUnsupported,
          message ?? '主机拒绝了请求',
        );
      }
      final result = reply['result'];
      final map = _object(result);
      // 主机把 patch 也放在响应顶层，合并进 result 供运行时统一消费。
      // `revision` 不合并：那是主机自己的页面 revision 序号，不是本地
      // 运行时的 baseRevision，硬套会让 patch 被当成过期而丢弃。
      for (final key in [
        'statePatch',
        'derivedPatch',
        'renderPatch',
        'baseRevision',
      ]) {
        if (reply.containsKey(key) && !map.containsKey(key)) {
          map[key] = reply[key];
        }
      }
      return map;
    } on TimeoutException {
      // 本地链路丢失/超时按 E_OFFLINE 处理：App 运行时把它归为可重试，
      // 且主机用同一个 request_id 幂等重放不会重复副作用（D15）。
      throw const MiniAppInstallException('E_OFFLINE', '等待主机回复超时');
    } finally {
      await sub.cancel();
    }
  }
}

Map<String, Object?> _object(Object? raw) =>
    raw is Map ? Map<String, Object?>.from(raw) : <String, Object?>{};

Map<String, String> _stringMap(Object? raw) => raw is Map
    ? raw.map((key, value) => MapEntry('$key', '$value'))
    : const <String, String>{};

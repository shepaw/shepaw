/// 本机自装的帧服务（P1-2）。
///
/// App 只发 `app` 帧、按 `request_id` 收 `app_result` / `app_error`；
/// 安装态、授权判定、版本与包校验全在主机（D1 / D14）。管理 op 走
/// 已认证连接 + 主机确认门的 `approval_token`，运行 op 走
/// `install_session_token`。
library;

import 'dart:async';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:uuid/uuid.dart';

import '../../peer/models/app_frames.dart';
import '../../peer/services/peer_connection_manager.dart';
import '../../storage/pouch_session.dart';
import 'miniapp_install_models.dart';
import 'miniapp_launch.dart';

typedef MiniAppInstallSender = Future<bool> Function(
  String peerId,
  Map<String, dynamic> frame,
);

typedef MiniAppClientVersionReader = Future<String> Function();

/// 与 `pubspec.yaml` 的 `version: 1.0.24+1` 对齐；升级发版时同步改这里。
/// 只在平台插件读不到版本时兜底，不能是空串或非 semver。
const String kMiniAppFallbackClientVersion = '1.0.24';

final RegExp _kMiniAppSemver =
    RegExp(r'^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$');

String _normalizeClientVersion(String raw) {
  final trimmed = raw.trim();
  // PackageInfo.version 一般不含 buildNumber；万一带回 `+1`，先去掉 build
  // metadata，保持主机 minClientVersion 解析口径稳定。
  return trimmed.split('+').first;
}

/// 生产默认：读本机真实 App 版本。测试通过构造参数
/// `clientVersionReader` 注入固定 semver。
Future<String> readMiniAppClientVersion() async {
  try {
    final normalized =
        _normalizeClientVersion((await PackageInfo.fromPlatform()).version);
    if (_kMiniAppSemver.hasMatch(normalized)) return normalized;
  } catch (_) {
    // 平台通道不可用（flutter_test / 桌面未注册插件）时走发版常量。
  }
  return kMiniAppFallbackClientVersion;
}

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
    MiniAppClientVersionReader? clientVersionReader,
  })  : _send = send ?? PeerConnectionManager.instance.sendControl,
        _readActive = readActive ?? PouchSessionStore.readActive,
        _clientVersionReader = clientVersionReader ?? readMiniAppClientVersion,
        events = events ?? PeerConnectionManager.instance.controlEvents;

  final MiniAppInstallSender _send;
  final Future<PouchSession?> Function() _readActive;
  final MiniAppClientVersionReader _clientVersionReader;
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

  /// P2-E1-4：group|link 分享安装的 prepare。包字节、来源、链接和真实 App
  /// 版本都交给主机按 D24 cl.7 全链重验；主机是确认门，`approval_token`
  /// 只能由 prepare 回包携带，App 不生成、不缓存授权结论。
  ///
  /// [clientVersion] 仅给测试/特殊调用覆盖；生产路径不传，由
  /// `clientVersionReader` 默认值读 `PackageInfo.fromPlatform().version`。
  Future<MiniAppSharedPrepare> prepareShared({
    required String link,
    required String source,
    required List<List<String>> packageFiles,
    String? clientVersion,
    String? appId,
  }) async {
    final version = await _resolveClientVersion(clientVersion);
    final reply = await _requestRaw(
      'install',
      _sharedFields(
        phase: 'prepare',
        link: link,
        source: source,
        packageFiles: packageFiles,
        clientVersion: version,
        appId: appId,
      ),
    );
    return MiniAppSharedPrepare.fromJson(
      reply,
      source: source,
      clientVersion: version,
    );
  }

  /// P2-E1-4：commit 重跑全链 + 消费一次性令牌。`approval_token` 走管理帧
  /// 的确认门字段，不进会话令牌矩阵。
  Future<MiniAppSharedInstallResult> commitShared({
    required String approvalToken,
    required Map<String, bool> grants,
    required String link,
    required String source,
    required List<List<String>> packageFiles,
    String? clientVersion,
  }) async {
    if (approvalToken.trim().isEmpty) {
      throw const MiniAppInstallException(
        kAppErrorApprovalRequired,
        '缺主机签发的 approval_token',
      );
    }
    final version = await _resolveClientVersion(clientVersion);
    final reply = await _requestRaw(
      'install',
      _sharedFields(
        phase: 'commit',
        link: link,
        source: source,
        packageFiles: packageFiles,
        clientVersion: version,
        grants: grants,
      ),
      approvalToken: approvalToken,
    );
    return MiniAppSharedInstallResult.fromJson(reply, source: source);
  }

  Future<String> _resolveClientVersion(String? override) async {
    String raw;
    try {
      raw = override ?? await _clientVersionReader();
    } catch (_) {
      raw = kMiniAppFallbackClientVersion;
    }
    final normalized = _normalizeClientVersion(raw);
    if (!_kMiniAppSemver.hasMatch(normalized)) {
      throw MiniAppInstallException(
        kAppErrorInputInvalid,
        'client_version 不是有效 semver: $raw',
      );
    }
    return normalized;
  }

  Map<String, Object?> _sharedFields({
    required String phase,
    required String link,
    required String source,
    required List<List<String>> packageFiles,
    required String clientVersion,
    String? appId,
    Map<String, bool>? grants,
  }) {
    if (source != 'group' && source != 'link') {
      throw const MiniAppInstallException(
        kAppErrorInputInvalid,
        '分享安装只接受 group|link 来源',
      );
    }
    final parsed = MiniAppShareDeepLink.parse(link);
    if (parsed == null || parsed.source != source) {
      throw const MiniAppInstallException(
        kAppErrorInputInvalid,
        '分享链接格式不对，或 source 与链接不一致',
      );
    }
    final files = normalizeMiniAppPackageFiles(packageFiles);
    if (files == null || files.isEmpty) {
      throw const MiniAppInstallException(
        kAppErrorInputInvalid,
        '缺 package_files：大包需带外传递，本批不支持无包字节安装',
      );
    }
    // app_id 以链接为准，避免 App 覆盖已签名载荷里的路由提示。
    final resolvedAppId = parsed.appId.isNotEmpty ? parsed.appId : (appId ?? '');
    return <String, Object?>{
      'phase': phase,
      'source': source,
      'link': link,
      'package_files': files,
      'client_version': clientVersion,
      if (resolvedAppId.isNotEmpty) 'app_id': resolvedAppId,
      if (grants != null) 'grants': grants,
    };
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

/// P2-E1-2 分享帧服务：Service + ChangeNotifier，沿用 `/peer/ws` 管理帧。
///
/// 只发 `op: "share"` 的 `versions` / `create` / `resolve` 三个 phase；
/// 不发 `install_session_token`，不碰 Command Bus，不注册新的全局服务。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../peer/models/app_frames.dart';
import '../../peer/services/peer_connection_manager.dart';
import '../../storage/pouch_session.dart';
import 'miniapp_install_service.dart';
import 'miniapp_launch.dart';
import 'miniapp_share_models.dart';

enum MiniAppShareStatus { idle, loading, ready, error }

class MiniAppShareService extends ChangeNotifier {
  MiniAppShareService({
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
  final String? peerId;
  final Stream<PeerControlEvent> events;
  final Duration timeout;
  final Uuid _uuid = const Uuid();

  MiniAppShareStatus status = MiniAppShareStatus.idle;
  String? activePhase;
  String? errorCode;
  String? errorMessage;
  List<MiniAppShareVersion> versions = const <MiniAppShareVersion>[];
  MiniAppShareInvite? invite;
  MiniAppShareResolution? resolution;

  Future<List<MiniAppShareVersion>> loadVersions(String appId) {
    return _guard('versions', () async {
      if (appId.trim().isEmpty) {
        throw const MiniAppInstallException('E_INPUT_INVALID', '缺 app_id');
      }
      final reply = await _requestRaw(
        'share',
        <String, Object?>{
          'phase': 'versions',
          'app_id': appId,
        },
      );
      final rows = reply['versions'];
      versions = rows is List
          ? rows
              .map((row) => MiniAppShareVersion.fromJson(_object(row)))
              .where((row) => row.version.isNotEmpty)
              .toList(growable: false)
          : const <MiniAppShareVersion>[];
      return versions;
    });
  }

  Future<MiniAppShareInvite> createInvite({
    required String appId,
    required String version,
    required String source,
    int? ttlMs,
    // 作者侧默认请求内联包字节；主机装不下链接上限时回 package_files +
    // pkg_in_link:false + hint，由作者侧明确展示带外传递缺口。
    bool includePackage = true,
  }) {
    return _guard('create', () async {
      _validateSource(source);
      final reply = await _requestRaw(
        'share',
        <String, Object?>{
          'phase': 'create',
          'app_id': appId,
          'version': version,
          'source': source,
          'include_package': includePackage,
          if (ttlMs != null) 'ttl_ms': ttlMs,
        },
      );
      invite = MiniAppShareInvite.fromJson(reply);
      return invite!;
    });
  }

  Future<MiniAppShareResolution> resolve({
    required String source,
    required String link,
  }) {
    return _guard('resolve', () async {
      _validateSource(source);
      final parsed = MiniAppShareDeepLink.parse(link);
      if (parsed == null) {
        throw const MiniAppInstallException(
          'E_INPUT_INVALID',
          '分享链接格式不对，必须是 shepaw://app/<id>/share?...',
        );
      }
      if (parsed.source != source) {
        throw const MiniAppInstallException(
          'E_INPUT_INVALID',
          '链接里的 source 与选择的来源不一致',
        );
      }
      final reply = await _requestRaw(
        'share',
        <String, Object?>{
          'phase': 'resolve',
          'source': source,
          'app_id': parsed.appId,
          'link': link,
        },
      );
      final body = <String, Object?>{...reply, 'link': link};
      // 老主机没有 pkg_in_link / package_files 时，仍能从已解析的链接读回
      // 内联包；新主机显式回 false（带外大包）时以主机结论为准。主机若回了
      // 非空的畸形数组，保持原样让模型给出「主机返回的包文件非法」状态。
      final rawFiles = body['package_files'];
      final filesMissing = rawFiles == null ||
          (rawFiles is List && rawFiles.isEmpty && parsed.packageFiles.isNotEmpty);
      if (filesMissing && parsed.packageFiles.isNotEmpty) {
        body['package_files'] = parsed.packageFiles;
      }
      if (body['pkg_in_link'] == null) {
        body['pkg_in_link'] = parsed.hasInlinePackage;
      }
      resolution = MiniAppShareResolution.fromJson(body);
      return resolution!;
    });
  }

  void _validateSource(String source) {
    if (source != 'group' && source != 'link') {
      throw const MiniAppInstallException(
        'E_CAPABILITY_UNSUPPORTED',
        '分享只接受 group|link；self 不能分享、channel 提交未开放',
      );
    }
  }

  Future<T> _guard<T>(String phase, Future<T> Function() action) async {
    _begin(phase);
    try {
      final value = await action();
      _succeed(phase);
      return value;
    } on MiniAppInstallException catch (error) {
      _fail(error.code, error.message, phase);
      rethrow;
    } catch (error) {
      final wrapped = MiniAppInstallException('E_INPUT_INVALID', '$error');
      _fail(wrapped.code, wrapped.message, phase);
      throw wrapped;
    }
  }

  void _begin(String phase) {
    status = MiniAppShareStatus.loading;
    activePhase = phase;
    errorCode = null;
    errorMessage = null;
    notifyListeners();
  }

  void _succeed(String phase) {
    status = MiniAppShareStatus.ready;
    activePhase = phase;
    notifyListeners();
  }

  void _fail(String code, String message, String phase) {
    status = MiniAppShareStatus.error;
    activePhase = phase;
    errorCode = code;
    errorMessage = message;
    notifyListeners();
  }

  Future<Map<String, Object?>> _requestRaw(
    String op,
    Map<String, Object?> fields,
  ) async {
    final requestId = _uuid.v4();
    final appId = fields['app_id'] as String?;
    final frame = buildAppManagementRequest(
      requestId: requestId,
      op: op,
      appId: appId,
      fields: fields,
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
        final op = event.data['op'];
        if (op is String && op.isNotEmpty && op != frame['op']) return;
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
      return _object(reply['result']);
    } on TimeoutException {
      throw const MiniAppInstallException('E_OFFLINE', '等待主机回复超时');
    } finally {
      await sub.cancel();
    }
  }
}

Map<String, Object?> _object(Object? raw) => raw is Map
    ? Map<String, Object?>.from(raw)
    : const <String, Object?>{};

/// Production transport for preview sessions: app frames over `/peer/ws`.
library;

import 'dart:async';

import '../../peer/models/app_frames.dart';
import '../../peer/services/peer_connection_manager.dart';
import 'miniapp_launch.dart';
import 'miniapp_runtime.dart';
import 'miniapp_session.dart';

typedef MiniAppFrameSender = Future<bool> Function(Map<String, dynamic> frame);

/// 一个在途请求：终态帧必须同时匹配 request_id 和 op，不能让带同 id 的
/// `app_event` / 其它 op 的响应提前消费掉等待者（主机也可能重发 effect）。
class _PendingBridgeRequest {
  const _PendingBridgeRequest(this.op, this.completer);

  final String op;
  final Completer<Map<String, dynamic>> completer;
}

class MiniAppBridge
    implements
        MiniAppHostExecutor,
        MiniAppHandlerExecutor,
        MiniAppHostExecutorLifecycle,
        MiniAppIssueSource,
        MiniAppSessionTokenSource,
        MiniAppRenderSource,
        MiniAppHostPeerSource {
  MiniAppBridge({
    required this.launch,
    required this.peerId,
    String? previewSessionToken,
    MiniAppFrameSender? send,
    Stream<PeerControlEvent>? control,
    this.timeout = const Duration(seconds: 12),
    this.onHostEffect,
  })  : _previewSessionToken = previewSessionToken?.trim() ?? '',
        _send = send ??
            ((frame) =>
                PeerConnectionManager.instance.sendControl(peerId, frame)),
        _control = control ??
            PeerConnectionManager.instance.controlEvents.where(
              (event) => event.peerId == peerId,
            );

  final MiniAppLaunch launch;
  final String peerId;
  @override
  String get hostPeerId => peerId;
  String _previewSessionToken;
  @override
  String get previewSessionToken => _previewSessionToken;
  final Duration timeout;
  final MiniAppFrameSender _send;
  final Stream<PeerControlEvent> _control;

  /// E1-8：主机主动发来的 `app` / `op:"effect"` 分发钩子。它带着 effect
  /// 自己的 request_id，不能拿去完成预览 invoke 的 _pending completer。
  /// 生产路径由全局 MiniAppEffectService 订阅 control 流；这里给测试 /
  /// 单会话宿主保留一条可注入的 seam。
  final Future<bool> Function(Map<String, dynamic>)? onHostEffect;

  final Map<String, _PendingBridgeRequest> _pending =
      <String, _PendingBridgeRequest>{};
  StreamSubscription<PeerControlEvent>? _subscription;
  int _seq = 0;
  MiniAppIssue? _lastIssue;

  @override
  Future<Map<String, Object?>> render() async {
    final result = await _request('render', <String, Object?>{
      'page': launch.page,
    });
    return _objectMap(result);
  }

  Future<void> openPreview() async {
    if (_previewSessionToken.isNotEmpty) return;
    final draftId = launch.draftId?.trim() ?? '';
    if (draftId.isEmpty) {
      throw const AppFrameException('E_INPUT_INVALID', '预览卡片缺少 draft_id');
    }
    final result = await _request(
      kAppPreviewOpenOp,
      <String, Object?>{'draft_id': draftId},
      requiresSession: false,
    );
    final map = _objectMap(result);
    final token = map['preview_session_token'];
    if (token is! String || token.isEmpty) {
      throw const AppFrameException(
        'E_SESSION_TOKEN_KIND',
        '主机未返回 preview_session_token',
      );
    }
    _previewSessionToken = token;
  }

  @override
  Future<MiniAppHostOutcome> invoke(MiniAppHostInvoke request) async {
    try {
      final result = await _request(
        'invoke',
        <String, Object?>{
          'page': request.pageId,
          'page_session_id': request.pageSessionId,
          'instance_id': request.instanceId,
          'action': request.actionId,
          'action_id': request.actionId,
          'input': request.input,
          'stateSubset': request.stateSubset,
          'revision': request.revision,
          'env': request.env.toJson(),
        },
        requestId: request.requestId,
      );
      return MiniAppHostOutcome.fromJson(_objectMap(result));
    } catch (error) {
      return _failure(error);
    }
  }

  @override
  Future<MiniAppHostOutcome> eval(MiniAppHostEval request) async {
    try {
      final result = await _request(
        'eval',
        <String, Object?>{
          'page': request.pageId,
          'page_session_id': request.pageSessionId,
          'instance_id': request.instanceId,
          'changedPaths': request.changedPaths,
          'stateSubset': request.stateSubset,
          'revision': request.revision,
          'env': request.env.toJson(),
        },
        requestId: request.requestId,
      );
      return MiniAppHostOutcome.fromJson(_objectMap(result));
    } catch (error) {
      return _failure(error);
    }
  }

  @override
  Future<MiniAppHostOutcome> executeHandler(
    MiniAppHostHandler request,
  ) async {
    try {
      final result = await _request(
        'handler',
        <String, Object?>{
          'page': request.pageId,
          'page_session_id': request.pageSessionId,
          'instance_id': request.instanceId,
          'node_id': request.nodeId,
          'event_name': request.eventName,
          'item': request.item,
          'event': request.event,
          'input': request.input,
          'stateSubset': request.stateSubset,
          'revision': request.revision,
          'env': request.env.toJson(),
        },
        requestId: request.requestId,
      );
      return MiniAppHostOutcome.fromJson(_objectMap(result));
    } catch (error) {
      return _failure(error);
    }
  }

  Future<Object?> _request(
    String op,
    Map<String, Object?> fields, {
    String? requestId,
    bool requiresSession = true,
  }) async {
    _subscription ??= _control.listen(
      _onControl,
      onDone: () => _failPending(
        const MiniAppRuntimeError(code: 'E_OFFLINE', message: '与主机的连接已关闭'),
      ),
      onError: (Object error, StackTrace _) => _failPending(
        MiniAppRuntimeError(code: 'E_OFFLINE', message: '与主机的连接失败: $error'),
      ),
    );
    if (requiresSession && _previewSessionToken.isEmpty) {
      throw const AppFrameException(
        'E_SESSION_TOKEN_KIND',
        '预览令牌尚未建立',
      );
    }
    final id = requestId ??
        'miniapp-${++_seq}-${DateTime.now().microsecondsSinceEpoch}';
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = _PendingBridgeRequest(op, completer);
    final frame = <String, dynamic>{
      'type': AppFrameType.app.wireName,
      'op': op,
      'protocolVersion': kAppProtocolVersion,
      'request_id': id,
      'app_id': launch.appId,
      if (_previewSessionToken.isNotEmpty)
        'preview_session_token': _previewSessionToken,
      ...fields,
    };
    final invalid = validateAppRequest(frame);
    if (invalid != null) {
      _pending.remove(id);
      throw AppFrameException(invalid, '本地 app 帧校验失败');
    }
    MiniAppFrameLog.emit(frame, peerId: peerId);
    try {
      if (!await _send(frame)) {
        throw const AppFrameException('E_OFFLINE', 'app 帧发送失败');
      }
      final reply = await completer.future.timeout(timeout);
      final parsed = parseAppFrame(reply);
      if (parsed == null) {
        throw const AppFrameException('E_INPUT_INVALID', '不是 app 帧响应');
      }
      if (parsed.type == AppFrameType.appError) {
        final error = parsed.error ?? const <String, dynamic>{};
        final path = error['path'];
        final line = error['line'];
        final hint = error['hint'];
        throw AppFrameException(
          parsed.errorCode ?? 'E_INPUT_INVALID',
          parsed.errorMessage ?? '主机执行失败',
          path: path is String ? path : null,
          line: line is int ? line : (line is num ? line.toInt() : null),
          hint: hint is String ? hint : null,
        );
      }
      if (parsed.type != AppFrameType.appResult || parsed.requestId != id) {
        throw const AppFrameException('E_INPUT_INVALID', 'app_result 与请求不匹配');
      }
      return parsed.result;
    } on TimeoutException {
      throw const AppFrameException('E_OFFLINE', '等待主机预览响应超时');
    } finally {
      _pending.remove(id);
    }
  }

  void _onControl(PeerControlEvent event) {
    final type = AppFrameType.fromWire(event.data['type']);
    // 只有终态帧（app_result / app_error）能完成在途请求。app_event、
    // 主机主动的 effect 以及任何 `app` 帧都不带「对某个请求的应答」语义，
    // 即使碰巧复用了 request_id 也不能消费 pending（否则真正的回包会被丢）。
    if (type == null || !type.isResponse) {
      if (isHostAppEffectFrame(event.data)) {
        final hook = onHostEffect;
        if (hook != null) unawaited(hook(event.data));
      }
      return;
    }
    final op = event.data['op'];
    if (op is! String) return;
    final requestId = event.data['request_id'];
    if (requestId is! String) return;
    final pending = _pending[requestId];
    if (pending == null || pending.completer.isCompleted) return;
    // `app_error` 允许 op 为空串（畸形请求的回包只靠 request_id 配对）；
    // 其余终态帧必须匹配发出时的 op。
    final opMatches =
        pending.op == op || (type == AppFrameType.appError && op.isEmpty);
    if (!opMatches) return;
    _pending.remove(requestId);
    pending.completer.complete(Map<String, dynamic>.from(event.data));
  }

  void _failPending(MiniAppRuntimeError error) {
    for (final pending in _pending.values) {
      if (!pending.completer.isCompleted) {
        pending.completer.completeError(
          AppFrameException(error.code, error.message ?? '主机不可用'),
        );
      }
    }
    _pending.clear();
  }

  MiniAppHostOutcome _failure(Object error) {
    final frameError = error is AppFrameException ? error : null;
    final code = frameError?.code ?? 'E_INPUT_INVALID';
    final message = error.toString();
    _lastIssue = MiniAppIssue(
      code: code,
      message: message,
      path: frameError?.path,
      line: frameError?.line,
      hint: frameError?.hint,
    );
    return MiniAppHostOutcome(
      ok: false,
      error: MiniAppRuntimeError(code: code, message: message),
    );
  }

  @override
  MiniAppIssue? takeIssue() {
    final issue = _lastIssue;
    _lastIssue = null;
    return issue;
  }

  @override
  Future<void> close() async {
    _failPending(
      const MiniAppRuntimeError(code: 'E_OFFLINE', message: '预览已关闭'),
    );
    await _subscription?.cancel();
    _subscription = null;
  }

  Map<String, Object?> _objectMap(Object? value) {
    if (value is! Map) return <String, Object?>{};
    return value.map<String, Object?>(
      (key, item) => MapEntry(key.toString(), item),
    );
  }
}

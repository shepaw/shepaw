/// P2-E1-8：需回值 effect 的 App 侧执行器（protocol.md §4.3）。
///
/// 主机 → App：`app` 帧 `op:"effect"`，带 effect 自己的 `request_id`；
/// App → 主机：`app_result` / `app_error`，`op:"effect"`，不回显令牌。
/// 只实现 `ui.modal` / `clipboard.read` / `ui.share`（已有 share_plus 路径），
/// 其余设备 / 媒体 / 通知 / 语音 / 后台调用一律回 E_CAPABILITY_UNSUPPORTED，
/// 不假装实现原生能力、不引入新插件（D11 第 6 条）。
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../peer/models/app_frames.dart';
import 'miniapp_capability_contract.dart';

/// 发一帧控制帧；测试注入自己的桩，不需要活主机。
typedef MiniAppEffectSender = Future<bool> Function(Map<String, dynamic> frame);

/// 返回 `confirmed` / `text` / `shared` 的值；注入 null 表示能力不可用。
typedef MiniAppModalHandler = Future<Object?> Function(
    Map<String, Object?> args);
typedef MiniAppClipboardReader = Future<Object?> Function();
typedef MiniAppShareHandler = Future<Object?> Function(
    Map<String, Object?> args);
typedef MiniAppEffectDiagnostic = void Function(String code, String message);

class _CachedEffect {
  const _CachedEffect(this.frame, this.at);

  final Map<String, dynamic> frame;
  final DateTime at;
}

class MiniAppEffectExecutor {
  MiniAppEffectExecutor({
    required MiniAppEffectSender sender,
    this.appId = '',
    this.sessionId = '',
    this.sessionToken = '',
    this.tokenKind = AppSessionTokenKind.install,
    MiniAppModalHandler? modalHandler,
    MiniAppClipboardReader? clipboardReader,
    MiniAppShareHandler? shareHandler,
    this.onDiagnostic,
    this.cacheTtl = const Duration(minutes: 10),
    this.maxCacheEntries = 1024,
    DateTime Function()? now,
  })  : _sender = sender,
        _modalHandler = modalHandler,
        _clipboardReader = clipboardReader ?? _defaultClipboardReader,
        _shareHandler = shareHandler ?? _defaultShareHandler,
        _now = now ?? DateTime.now;

  final MiniAppEffectSender _sender;
  final MiniAppModalHandler? _modalHandler;
  final MiniAppClipboardReader _clipboardReader;
  final MiniAppShareHandler _shareHandler;
  final MiniAppEffectDiagnostic? onDiagnostic;
  final Duration cacheTtl;
  final int maxCacheEntries;
  final DateTime Function() _now;

  /// 当前活跃会话。effect 帧的 app_id / session_id 必须同时匹配，
  /// 否则不执行任何副作用，直接回 `E_INPUT_INVALID`。
  final String appId;
  final String sessionId;
  final String sessionToken;
  final AppSessionTokenKind tokenKind;

  /// request_id → **首次终态响应**（`app_result` / `app_error`），10 分钟幂等
  /// 窗口、有上限。入站形状 / 会话校验失败一律不缓存，避免伪造帧毒化幂等窗口。
  final Map<String, _CachedEffect> _cache = <String, _CachedEffect>{};
  final Map<String, Future<Map<String, dynamic>>> _inFlight =
      <String, Future<Map<String, dynamic>>>{};
  int _generation = 0;
  bool _disposed = false;

  List<String> get cachedRequestIds =>
      List<String>.unmodifiable(_cache.keys);

  /// 处理一条 inbound control 帧；不是 `op:"effect"` 返回 false。
  ///
  /// 顺序（复审 1/3/7）：**每帧**先校验帧形状 + app_id/session_id，再查
  /// 去重缓存 / 单飞；校验失败绝不写缓存，避免伪造的同 id 帧毒化幂等窗口，
  /// 也避免重复帧带着错误会话直接命中已缓存的成功结果。
  Future<bool> handleControlFrame(Map<String, dynamic> frame) async {
    if (_disposed || !isHostAppEffectFrame(frame)) return false;
    final requestId = frame['request_id'];
    if (requestId is! String || requestId.isEmpty) {
      _diagnose(
        kAppErrorInputInvalid,
        'effect frame without request_id ignored',
      );
      return true;
    }
    final preflight = _preflightError(frame, requestId);
    if (preflight != null) {
      if (!_disposed) await _send(preflight);
      return true;
    }
    final generation = _generation;
    final reply = await _responseFor(frame, requestId, generation);
    // dispose / 重新 attach 会让 generation 前进：弹窗里 pop 之后绝不发陈旧回复。
    if (_disposed || generation != _generation) return true;
    final sent = await _send(reply);
    if (!sent && !_disposed && generation == _generation) {
      // 回复丢了也不能删缓存：主机仍把这条 effect 记为 Awaiting，
      // 重连 / 重放会用同一个 request_id 再发一帧。删掉缓存会让
      // `ui.modal` / `ui.share` 这类设备副作用执行第二次。
      _diagnose(
        kAppErrorOffline,
        'effect reply send failed; cached reply retained for $requestId',
      );
    }
    return true;
  }

  /// 每帧都要跑的入站校验；返回非 null 时直接作为 `app_error` 回复，
  /// **不进缓存 / 单飞**。
  Map<String, dynamic>? _preflightError(
    Map<String, dynamic> frame,
    String requestId,
  ) {
    try {
      final parsed = parseAppFrame(frame)!;
      if (appId.isEmpty ||
          sessionId.isEmpty ||
          parsed.appId != appId ||
          parsed.sessionId != sessionId) {
        return _error(
          requestId,
          kAppErrorInputInvalid,
          'effect app_id/session_id does not match the active session',
        );
      }
      if (parsed.effect == null) {
        return _error(requestId, kAppErrorInputInvalid, 'missing effect body');
      }
      return null;
    } on AppFrameException catch (error) {
      // 帧层的 E_CLIENT_UNSUPPORTED 不在主机 effect 错误白名单
      // （pending::ALLOWED_EFFECT_ERROR_CODES）里：直接回它会被主机丢掉，
      // 该 effect 永远停在 Awaiting 并被反复重发。归一化成协议允许的
      // E_INPUT_INVALID，帧仍然被拒绝且不执行任何副作用。
      final code = error.code == kAppErrorClientUnsupported
          ? kAppErrorInputInvalid
          : error.code;
      return _error(requestId, code, error.message);
    } on Object catch (error) {
      return _error(
        requestId,
        kAppErrorInputInvalid,
        'malformed effect frame: $error',
      );
    }
  }

  /// 断线重连：发 `op:"effect.sync"`，主机用**同一 request_id** 重发
  /// Awaiting effect，去重缓存保证不会二次弹窗 / 二次读剪贴板。
  Future<bool> syncAfterReconnect() async {
    if (_disposed) return false;
    if (appId.isEmpty || sessionId.isEmpty) {
      _diagnose(kAppErrorInputInvalid, 'effect.sync needs an active session');
      return false;
    }
    final frame = buildAppEffectSyncRequest(
      // pinned addendum §B：sync id 固定 `sync_<uuid>` 前缀。
      requestId: 'sync_${const Uuid().v4()}',
      appId: appId,
      sessionId: sessionId,
      tokenKind: tokenKind,
      token: sessionToken,
    );
    final invalid = validateAppRequest(frame);
    if (invalid != null) {
      _diagnose(invalid, 'effect.sync frame rejected locally');
      return false;
    }
    try {
      return await _sender(frame);
    } on Object catch (error) {
      _diagnose(kAppErrorOffline, 'effect.sync send failed: $error');
      return false;
    }
  }

  /// 按注入时钟清理过期 / 超限条目；纯状态，不起后台 Timer。
  void gcRequests([DateTime? now]) {
    final at = now ?? _now();
    _cache.removeWhere((_, entry) => at.difference(entry.at) > cacheTtl);
    while (_cache.length > maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  void dispose() {
    // generation 闸：在途 effect 完成后也不会再 send / 写缓存。
    _disposed = true;
    _generation += 1;
    _cache.clear();
    _inFlight.clear();
  }

  Future<Map<String, dynamic>> _responseFor(
    Map<String, dynamic> frame,
    String requestId,
    int generation,
  ) async {
    gcRequests();
    final cached = _cache[requestId];
    if (cached != null) return cached.frame;
    final running = _inFlight[requestId];
    if (running != null) return running;
    final future = _execute(frame, requestId);
    _inFlight[requestId] = future;
    try {
      final reply = await future;
      // 终态回复（成功或能力/参数错误）都缓存：主机 pending 表在收到
      // 回复前会一直用同一 request_id 重发 effect 帧，若错误帧不缓存，
      // 已执行过的 handler 会被再跑一次。入站形状/会话校验失败不进这里，
      // 不会毒化幂等窗口；dispose / 换 owner 之后也绝不回填。
      final terminal = reply['type'] == AppFrameType.appResult.wireName ||
          reply['type'] == AppFrameType.appError.wireName;
      if (!_disposed && generation == _generation && terminal) {
        _cache[requestId] = _CachedEffect(reply, _now());
        gcRequests();
      }
      return reply;
    } finally {
      _inFlight.remove(requestId);
    }
  }

  Future<Map<String, dynamic>> _execute(
    Map<String, dynamic> frame,
    String requestId,
  ) async {
    AppFrame parsed;
    try {
      parsed = parseAppFrame(frame)!;
    } on Object catch (error) {
      return _error(
        requestId,
        kAppErrorInputInvalid,
        'malformed effect frame: $error',
      );
    }
    if (appId.isEmpty ||
        sessionId.isEmpty ||
        parsed.appId != appId ||
        parsed.sessionId != sessionId) {
      return _error(
        requestId,
        kAppErrorInputInvalid,
        'effect app_id/session_id does not match the active session',
      );
    }
    final effect = parsed.effect;
    if (effect == null) {
      return _error(requestId, kAppErrorInputInvalid, 'missing effect body');
    }
    final call = effect['call'] as String;
    final rawArgs = effect['args'];
    final args = rawArgs is Map
        ? rawArgs.map<String, Object?>(
            (key, value) => MapEntry(key.toString(), value),
          )
        : <String, Object?>{};
    final gate = validateCallGate(call);
    if (gate != null) return _error(requestId, gate, 'call "$call" excluded');
    final argsCode = validateArgs(call, args);
    if (argsCode != null) {
      return _error(requestId, argsCode, 'invalid args for "$call"');
    }

    Object? value;
    try {
      switch (call) {
        case 'ui.modal':
          final handler = _modalHandler;
          if (handler == null) {
            return _unsupported(requestId, call);
          }
          value = <String, Object?>{'confirmed': await handler(args)};
          break;
        case 'clipboard.read':
          value = <String, Object?>{'text': await _clipboardReader()};
          break;
        case 'ui.share':
          value = <String, Object?>{'shared': await _shareHandler(args)};
          break;
        default:
          return _unsupported(requestId, call);
      }
    } on MissingPluginException {
      // App 平台插件缺失是「能力未实现」，不是参数/执行错误（D11 第 6 条）。
      return _unsupported(requestId, call);
    } on Object catch (error) {
      return _error(
        requestId,
        kAppErrorInputInvalid,
        'effect "$call" failed: $error',
      );
    }
    final resultCode = validateResult(call, value);
    if (resultCode != null) {
      return _error(requestId, resultCode, 'invalid result for "$call"');
    }
    return buildAppEffectResultFrame(requestId: requestId, value: value);
  }

  Map<String, dynamic> _unsupported(String requestId, String call) => _error(
        requestId,
        kAppErrorCapabilityUnsupported,
        'App does not implement "$call" in this wave (D11 item 6)',
      );

  Map<String, dynamic> _error(
    String requestId,
    String code,
    String message,
  ) {
    _diagnose(code, message);
    return buildAppEffectErrorFrame(
      requestId: requestId,
      code: code,
      message: message,
    );
  }

  /// 返回是否真的发出；`false` 时调用方让该条幂等缓存失效以便重试。
  Future<bool> _send(Map<String, dynamic> reply) async {
    if (_disposed) return false;
    try {
      return await _sender(reply);
    } on Object catch (error) {
      _diagnose(kAppErrorOffline, 'effect reply send failed: $error');
      return false;
    }
  }

  void _diagnose(String code, String message) {
    final sink = onDiagnostic;
    if (sink != null) sink(code, message);
  }
}

Future<Object?> _defaultClipboardReader() async {
  final data = await Clipboard.getData(Clipboard.kTextPlain);
  return data?.text ?? '';
}

Future<Object?> _defaultShareHandler(Map<String, Object?> args) async {
  final text = args['text'];
  final uri = args['uri'];
  final content = text is String && text.isNotEmpty
      ? text
      : (uri is String ? uri : '');
  if (content.isEmpty) return false;
  final result = await Share.shareWithResult(content);
  return result.status != ShareResultStatus.dismissed;
}

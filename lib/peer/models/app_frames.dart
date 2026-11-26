/// AI 应用平台 Phase 0 帧族（RFC §6.3、D24 第 2/15 条、D18 第 7/11 条）。
///
/// 与主机 `crates/protocol/src/frames.rs` 的 `InboundFrame::App*` 变体和
/// `docs/schemas/app-frame.schema.json` 是同一份契约。Phase 0 只注册帧骨架
/// 和调试 op `echo`，不实现任何业务 op。
library;

import 'dart:convert';

/// App→Host 的 JSON 控制帧上限（D18 第 7 条）：传输层 256 KiB 留信封开销。
const int kAppFrameMaxBytes = 192 * 1024;

/// `app` 帧协议版本（D18 第 11 条）。主机不认的版本回 `E_CLIENT_UNSUPPORTED`。
const int kAppProtocolVersion = 1;

/// 调试用 op：主机把 `payload` 原样装进 `app_result` 回给请求方。
/// 它不在 RFC §6.3 的业务 op 表里，只用于 Phase 0 第 1 周的链路延迟 spike。
const String kAppEchoOp = 'echo';

/// Spec §11 里本帧族会用到的错误码。
const String kAppErrorPayloadTooLarge = 'E_PAYLOAD_TOO_LARGE';
const String kAppErrorSessionTokenKind = 'E_SESSION_TOKEN_KIND';
const String kAppErrorCapabilityUnsupported = 'E_CAPABILITY_UNSUPPORTED';
const String kAppErrorClientUnsupported = 'E_CLIENT_UNSUPPORTED';

/// D24 第 2 条令牌矩阵里必须使用 `install_session_token` 的管理类 op。
const Set<String> kAppInstallTokenOps = {'install', 'publish', 'submit'};

/// 帧族的四个 `type`。不要用字符串字面量到处比较，统一走这里。
enum AppFrameType {
  app('app'),
  appResult('app_result'),
  appError('app_error'),
  appEvent('app_event');

  const AppFrameType(this.wireName);

  final String wireName;

  static AppFrameType? fromWire(Object? type) {
    if (type is! String) return null;
    for (final value in AppFrameType.values) {
      if (value.wireName == type) return value;
    }
    return null;
  }

  static bool isAppFrame(Object? type) => fromWire(type) != null;

  /// 是不是「对某个 request_id 的响应」；事件没有 request_id。
  bool get isResponse => this == AppFrameType.appResult || this == AppFrameType.appError;
}

/// 两种会话令牌（D24 第 2 条）：草稿预览 / 安装态。
enum AppSessionTokenKind {
  preview('preview_session_token'),
  install('install_session_token');

  const AppSessionTokenKind(this.fieldName);

  final String fieldName;
}

/// 帧校验失败。带 Spec §11 的错误码，供调试入口直接展示。
class AppFrameException implements Exception {
  const AppFrameException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

/// 解析后的 app 帧。原始 map 全量保留，业务 op 的字段后续在这里扩展，
/// 帧骨架不猜字段含义。
class AppFrame {
  AppFrame.parse(Map<String, dynamic> raw)
      : type = AppFrameType.fromWire(raw['type']) ??
            (throw const AppFrameException(
              'E_INPUT_INVALID',
              'not an app frame type',
            )),
        raw = Map<String, dynamic>.unmodifiable(raw);

  final AppFrameType type;
  final Map<String, dynamic> raw;

  String get op => raw['op'] is String ? raw['op'] as String : '';
  String get requestId =>
      raw['request_id'] is String ? raw['request_id'] as String : '';
  int get protocolVersion =>
      raw['protocolVersion'] is int ? raw['protocolVersion'] as int : kAppProtocolVersion;
  String get appId => raw['app_id'] is String ? raw['app_id'] as String : '';
  String get appVersion =>
      raw['app_version'] is String ? raw['app_version'] as String : '';
  String get event => raw['event'] is String ? raw['event'] as String : '';
  Object? get result => raw['result'];
  Object? get payload => raw['payload'];

  /// `app_error` 的 `{code, message}`；不是错误帧时返回 null。
  Map<String, dynamic>? get error {
    final value = raw['error'];
    return value is Map ? Map<String, dynamic>.from(value) : null;
  }

  String? get errorCode => error?['code'] as String?;
  String? get errorMessage => error?['message'] as String?;

  bool get isEcho => type == AppFrameType.app && op == kAppEchoOp;

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

/// 解析一个解密后的控制帧。不是 app 帧族返回 null；形状不对抛
/// [AppFrameException]（不静默降级成聊天消息）。
AppFrame? parseAppFrame(Map<String, dynamic> raw) {
  final type = AppFrameType.fromWire(raw['type']);
  if (type == null) return null;
  final frame = AppFrame.parse(raw);
  if (type == AppFrameType.app) {
    if (raw.containsKey('op') && raw['op'] is! String) {
      throw const AppFrameException('E_INPUT_INVALID', 'op must be a string');
    }
  }
  if ((type == AppFrameType.app || type.isResponse) &&
      raw.containsKey('request_id') &&
      raw['request_id'] is! String) {
    throw const AppFrameException('E_INPUT_INVALID', 'request_id must be a string');
  }
  if (type == AppFrameType.app &&
      raw.containsKey('protocolVersion') &&
      raw['protocolVersion'] is! int) {
    throw const AppFrameException('E_INPUT_INVALID', 'protocolVersion must be an int');
  }
  if (type == AppFrameType.appError &&
      raw.containsKey('error') &&
      raw['error'] is! Map) {
    throw const AppFrameException('E_INPUT_INVALID', 'error must be an object');
  }
  return frame;
}

/// 帧携带的会话令牌种类。`null` 表示两种都带了或一种都没带（D24 第 2 条
/// 「带且只带一种」），主机应回 `E_SESSION_TOKEN_KIND`。
AppSessionTokenKind? appSessionTokenKind(Map<String, dynamic> frame) {
  AppSessionTokenKind? found;
  for (final kind in AppSessionTokenKind.values) {
    final value = frame[kind.fieldName];
    if (value is String && value.isNotEmpty) {
      if (found != null) return null;
      found = kind;
    }
  }
  return found;
}

/// 帧的紧凑 JSON UTF-8 字节数，用来在发送前复核 192 KiB 上限。
int appFrameBytes(Map<String, dynamic> frame) =>
    utf8.encode(jsonEncode(frame)).length;

/// 发帧前的本地校验；返回 Spec §11 错误码，`null` 表示可以发。
/// 与主机 `app_frame_reply` 的前三道检查一一对应（大小 / 版本 / 令牌矩阵）。
String? validateAppRequest(Map<String, dynamic> frame) {
  if (appFrameBytes(frame) > kAppFrameMaxBytes) {
    return kAppErrorPayloadTooLarge;
  }
  final version = frame['protocolVersion'];
  if (version != null && (version is! int || version != kAppProtocolVersion)) {
    return kAppErrorClientUnsupported;
  }
  final kind = appSessionTokenKind(frame);
  if (kind == null) return kAppErrorSessionTokenKind;
  final op = frame['op'];
  if (op is String &&
      kAppInstallTokenOps.contains(op) &&
      kind != AppSessionTokenKind.install) {
    return kAppErrorSessionTokenKind;
  }
  return null;
}

/// 构造调试 echo 请求。默认带 preview token（Phase 0 的载体是草稿预览，
/// D24 第 1/2 条）；spike 不验签，token 只是让主机过令牌矩阵。
Map<String, dynamic> buildAppEchoRequest({
  required String requestId,
  required Object? payload,
  String appId = 'com.shepaw.spike',
  String appVersion = '0.0.1',
  AppSessionTokenKind tokenKind = AppSessionTokenKind.preview,
  String token = 'spike-preview-token',
}) =>
    {
      'type': AppFrameType.app.wireName,
      'op': kAppEchoOp,
      'protocolVersion': kAppProtocolVersion,
      'request_id': requestId,
      'app_id': appId,
      'app_version': appVersion,
      tokenKind.fieldName: token,
      'payload': payload,
    };

/// 构造 `app_result`（主机回包形状，也供 App 侧单测/调试桩使用）。
Map<String, dynamic> buildAppResultFrame({
  required String requestId,
  required String op,
  Object? result,
  AppSessionTokenKind? tokenKind,
  String? token,
}) =>
    {
      'type': AppFrameType.appResult.wireName,
      'request_id': requestId,
      'op': op,
      'result': result ?? <String, dynamic>{},
      if (tokenKind != null && token != null) tokenKind.fieldName: token,
    };

/// 构造 `app_error`；`error` 固定是 `{code, message}`。
Map<String, dynamic> buildAppErrorFrame({
  required String requestId,
  required String op,
  required String code,
  required String message,
}) =>
    {
      'type': AppFrameType.appError.wireName,
      'request_id': requestId,
      'op': op,
      'error': {'code': code, 'message': message},
    };

/// 构造 `app_event`（主机主动推的事件，不带 request_id）。
Map<String, dynamic> buildAppEventFrame({
  required String appId,
  required String event,
  Object? payload,
}) =>
    {
      'type': AppFrameType.appEvent.wireName,
      'app_id': appId,
      'event': event,
      'payload': payload ?? <String, dynamic>{},
    };

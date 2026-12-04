/// AI 应用平台 Phase 0 帧族（RFC §6.3、D24 第 2/15 条、D18 第 7/11 条）。
///
/// 与主机 `crates/protocol/src/frames.rs` 的 `InboundFrame::App*` 变体和
/// `docs/schemas/app-frame.schema.json` 是同一份契约。主机预览实现
/// `render` / `eval` / `invoke` / `handler`，调试探针继续使用 `echo`；
/// 管理类 op 的 Principal + approval token 授权由后续阶段定义。
library;

import 'dart:convert';

/// App→Host 的 JSON 控制帧上限（D18 第 7 条）：传输层 256 KiB 留信封开销。
const int kAppFrameMaxBytes = 192 * 1024;

/// 调试 `echo` 的 payload 上限（D24 第 8 条链路 spike 口径）。
const int kAppEchoPayloadMaxBytes = 16 * 1024;

/// 系统事件 / effect 参数的 payload 上限（E1-8 constraints）。
const int kAppEventPayloadMaxBytes = 16 * 1024;

/// E1-8 挂起/恢复协议：主机 → App 的 effect 帧、重连后的 effect 同步帧。
/// 复用现有四帧，不新增第五种 `type`（protocol.md §4.1）。
const String kAppEffectOp = 'effect';
const String kAppEffectSyncOp = 'effect.sync';

/// 会话令牌的 UTF-8 字节上限（D24 第 2 条令牌矩阵）。
const int kAppSessionTokenMaxBytes = 512;

/// `app` 帧协议版本（D18 第 11 条）。主机不认的版本回 `E_CLIENT_UNSUPPORTED`。
const int kAppProtocolVersion = 1;

/// 调试用 op：主机把 `payload` 原样装进 `app_result` 回给请求方。
/// 它不在 RFC §6.3 的业务 op 表里，只用于 Phase 0 第 1 周的链路延迟 spike。
const String kAppEchoOp = 'echo';
const String kAppPreviewOpenOp = 'preview_open';

/// P1-3 草稿热更新事件（RFC §6.3 / §10）。
const String kAppEventDraftChanged = 'draft_changed';
const String kAppEventDiagnostics = 'diagnostics';

/// 开发者模式「应用存储查看」op：只读预览会话的 scratch KV。
const String kAppDevStorageOp = 'dev.storage';

/// Spec §11 里本帧族会用到的错误码。
const String kAppErrorInputInvalid = 'E_INPUT_INVALID';
const String kAppErrorClientUnsupported = 'E_CLIENT_UNSUPPORTED';
const String kAppErrorSessionTokenKind = 'E_SESSION_TOKEN_KIND';
const String kAppErrorPayloadTooLarge = 'E_PAYLOAD_TOO_LARGE';
const String kAppErrorCapabilityUnsupported = 'E_CAPABILITY_UNSUPPORTED';
const String kAppErrorPermissionDenied = 'E_PERMISSION_DENIED';
const String kAppErrorPermissionMissing = 'E_PERMISSION_MISSING';
const String kAppErrorApprovalRequired = 'E_APPROVAL_REQUIRED';
const String kAppErrorAppNotInstalled = 'E_APP_NOT_INSTALLED';
const String kAppErrorCacheTampered = 'E_CACHE_TAMPERED';
const String kAppErrorSignatureInvalid = 'E_SIGNATURE_INVALID';
const String kAppErrorDataMigrationMissing = 'E_DATA_MIGRATION_MISSING';
const String kAppErrorOffline = 'E_OFFLINE';
const String kAppErrorTimeout = 'E_TIMEOUT';
const String kAppErrorEffectNotTerminal = 'E_EFFECT_NOT_TERMINAL';

/// P1-2 的管理 op：走已认证连接的 Principal + 主机签发的
/// `approval_token`，**不**带 `preview_session_token` /
/// `install_session_token`（D24 第 2 条）。`publish` / `submit` /
/// `share` / `export` 也列进来，好让主机明确回「Phase 1 不支持」。
const Set<String> kAppManagementOps = <String>{
  'install',
  'list',
  'get',
  'open',
  'permission',
  'uninstall',
  'publish',
  'submit',
  'share',
  'export',
};

bool appManagementOp(String op) => kAppManagementOps.contains(op);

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
  bool get isResponse =>
      this == AppFrameType.appResult || this == AppFrameType.appError;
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
  const AppFrameException(
    this.code,
    this.message, {
    this.path,
    this.line,
    this.hint,
  });

  final String code;
  final String message;
  final String? path;
  final int? line;
  final String? hint;

  @override
  String toString() => '$code: $message';
}

/// 解析后的 app 帧。原始 map 全量保留，业务 op 的字段后续在这里扩展，
/// 帧骨架不猜字段含义。
class AppFrame {
  AppFrame.parse(Map<String, dynamic> raw)
      : type = AppFrameType.fromWire(raw['type']) ??
            (throw const AppFrameException(
              kAppErrorInputInvalid,
              'not an app frame type',
            )),
        raw = Map<String, dynamic>.unmodifiable(raw);

  final AppFrameType type;
  final Map<String, dynamic> raw;

  String get op => raw['op'] is String ? raw['op'] as String : '';
  String get requestId =>
      raw['request_id'] is String ? raw['request_id'] as String : '';
  int get protocolVersion => raw['protocolVersion'] is int
      ? raw['protocolVersion'] as int
      : kAppProtocolVersion;
  String get appId => raw['app_id'] is String ? raw['app_id'] as String : '';
  String get appVersion =>
      raw['app_version'] is String ? raw['app_version'] as String : '';
  String get event => raw['event'] is String ? raw['event'] as String : '';
  String get sessionId =>
      raw['session_id'] is String ? raw['session_id'] as String : '';
  Object? get result => raw['result'];
  Object? get payload => raw['payload'];

  /// 主机 → App 的 `op:"effect"` 体：`{call, args}`；不是 effect 帧时为 null。
  Map<String, Object?>? get effect {
    final value = raw['effect'];
    if (value is! Map) return null;
    return value.map<String, Object?>(
      (key, item) => MapEntry(key.toString(), item),
    );
  }

  /// effect 成功响应的 `result.value`；形状不对返回 null。
  Object? get resultValue {
    final value = raw['result'];
    return value is Map && value.containsKey('value') ? value['value'] : null;
  }

  /// `app_error` 的 `{code, message}`；不是错误帧时返回 null。
  Map<String, dynamic>? get error {
    final value = raw['error'];
    return value is Map ? Map<String, dynamic>.from(value) : null;
  }

  /// 主机 / 中间设备可能给 `code` / `message` 塞任意类型，硬转会在解析帧时抛错。
  String? get errorCode {
    final value = error?['code'];
    return value is String ? value : null;
  }

  String? get errorMessage {
    final value = error?['message'];
    return value is String ? value : null;
  }

  bool get isEcho => type == AppFrameType.app && op == kAppEchoOp;

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

/// 解析一个解密后的控制帧。不是 app 帧族返回 null；形状不对（含缺必填字段）
/// 抛 [AppFrameException]（不静默降级成聊天消息）。
AppFrame? parseAppFrame(Map<String, dynamic> raw) {
  final type = AppFrameType.fromWire(raw['type']);
  if (type == null) return null;
  switch (type) {
    case AppFrameType.app:
      // 请求帧：op / request_id 非空，protocolVersion 必须是受支持的 int。
      // 值不匹配时主机侧也会回 E_CLIENT_UNSUPPORTED；App 不能把 v2 帧
      // 当成 v1 语义执行（例如按 v1 读取剪贴板并回包）。
      _requireString(raw, 'op');
      _requireString(raw, 'request_id');
      final version = raw['protocolVersion'];
      if (version is! int) {
        throw const AppFrameException(
          kAppErrorInputInvalid,
          'protocolVersion must be an int',
        );
      }
      if (version != kAppProtocolVersion) {
        throw AppFrameException(
          kAppErrorClientUnsupported,
          'unsupported protocolVersion: $version',
        );
      }
      if (raw['op'] == kAppEffectOp) {
        // 主机 → App 的挂起 effect（protocol.md §4.1）：没有 session_id /
        // effect 体就不能安全执行，也不能凭空造一个 request_id 回包。
        _requireString(raw, 'app_id');
        _requireString(raw, 'session_id');
        final effect = raw['effect'];
        if (effect is! Map ||
            effect['call'] is! String ||
            (effect['call'] as String).isEmpty ||
            effect['args'] is! Map) {
          throw const AppFrameException(
            kAppErrorInputInvalid,
            'app effect requires {call, args}',
          );
        }
      }
      break;
    case AppFrameType.appResult:
      _requireString(raw, 'request_id');
      _requireString(raw, 'op');
      if (!raw.containsKey('result')) {
        throw const AppFrameException(
          kAppErrorInputInvalid,
          'app_result requires result',
        );
      }
      break;
    case AppFrameType.appError:
      // 请求本身畸形时主机回的 app_error 允许 request_id / op 为空串。
      _requireString(raw, 'request_id', nonEmpty: false);
      _requireString(raw, 'op', nonEmpty: false);
      if (raw['error'] is! Map) {
        throw const AppFrameException(
          kAppErrorInputInvalid,
          'app_error requires an error object',
        );
      }
      break;
    case AppFrameType.appEvent:
      _requireString(raw, 'app_id', nonEmpty: false);
      _requireString(raw, 'event');
      if (!raw.containsKey('payload')) {
        throw const AppFrameException(
          kAppErrorInputInvalid,
          'app_event requires payload',
        );
      }
      final eventCode =
          validateAppEvent(raw['event'] as String, raw['payload']);
      if (eventCode != null) {
        throw AppFrameException(
          eventCode,
          'app_event rejected: ${raw['event']}',
        );
      }
      break;
  }
  return AppFrame.parse(raw);
}

void _requireString(
  Map<String, dynamic> raw,
  String key, {
  bool nonEmpty = true,
}) {
  final value = raw[key];
  if (value is! String || (nonEmpty && value.isEmpty)) {
    throw AppFrameException(
      kAppErrorInputInvalid,
      '$key must be a ${nonEmpty ? 'non-empty ' : ''}string',
    );
  }
}

/// 帧携带的会话令牌种类。`null` 表示矩阵不合法：两种都带、一种都没带，
/// 或某个 key 存在但值不是「非空且 ≤ 512 字节的 String」。
/// Phase 0 骨架只做结构校验，不按 op 种类挑令牌。
AppSessionTokenKind? appSessionTokenKind(Map<String, dynamic> frame) {
  AppSessionTokenKind? found;
  for (final kind in AppSessionTokenKind.values) {
    if (!frame.containsKey(kind.fieldName)) continue;
    final value = frame[kind.fieldName];
    if (value is! String ||
        value.isEmpty ||
        utf8.encode(value).length > kAppSessionTokenMaxBytes) {
      return null;
    }
    if (found != null) return null;
    found = kind;
  }
  return found;
}

/// 帧 / 任意 JSON 值的紧凑 UTF-8 字节数。
int appFrameBytes(Map<String, dynamic> frame) =>
    utf8.encode(jsonEncode(frame)).length;

int appValueBytes(Object? value) => utf8.encode(jsonEncode(value)).length;

/// Spec §5.1 七项 + 现役生命周期/运营事件（protocol.md §3、
/// constraints.md 修订版）。`slip.changed` 是现役功能，不能删；
/// `operator_takeover` 与 `operator_mirror` 也不能因白名单收紧而失效。
const Set<String> kAppSystemEvents = <String>{
  'notification.clicked',
  'media.state',
  'media.remoteCommand',
  'schedule.fired',
  'background.sync',
  'app.resume',
  'app.pause',
  'draft_changed',
  'diagnostics',
  'published',
  'submitted',
  'review_status',
  'update_available',
  'installed',
  'uninstalled',
  'telemetry',
  'operator_mirror',
  'operator_takeover',
  'slip.changed',
};

/// 严格键白名单只作用于 §5.1 的 7 个新事件；现役事件保留既有 payload 键。
const Map<String, Set<String>> kAppStrictEventPayloadKeys =
    <String, Set<String>>{
  'notification.clicked': <String>{'notificationId', 'deepLink', 'payload'},
  'media.state': <String>{'sessionId', 'state', 'positionMs'},
  'media.remoteCommand': <String>{'sessionId', 'command'},
  'schedule.fired': <String>{'scheduleId', 'firedAt'},
  'background.sync': <String>{'reason', 'quotaRemaining'},
  'app.resume': <String>{'reason'},
  'app.pause': <String>{'reason'},
};

const Set<String> _kAppCredentialExactKeys = <String>{
  'token',
  'secret',
  'password',
  'credential',
  'private_key',
  'approval_token',
  'install_session_token',
  'preview_session_token',
};

/// 凭据类键名。`operator_session_id` 是不透明会话 id，不在拒绝范围。
bool isAppCredentialKey(String key) {
  final lower = key.toLowerCase();
  if (lower == 'operator_session_id') return false;
  if (_kAppCredentialExactKeys.contains(lower)) return true;
  // 与主机 `contract::credential_like_key` 同源：去掉 - / _ 后
  // `privateKey` / `private-key` 也要命中，不能只看 `private_key`。
  final compact = lower.replaceAll(RegExp(r'[-_]'), '');
  if (compact == 'privatekey') return true;
  return lower.contains('token') ||
      lower.contains('secret') ||
      lower.contains('password') ||
      lower.contains('credential');
}

/// 事件 payload 通用校验（pinned addendum §E）：
/// 所有事件都要求 payload 是对象、且**仅顶层**键名不能带凭据；
/// **只有** Spec §5.1 的 7 个新事件再做 ≤16 KiB + 严格键白名单。
/// 现役事件（`draft_changed` 会内联整棵树，上限 2 MiB）不套 16 KiB，
/// 也不递归进 `data` / `page` 子树（编译产物里的 `password` 是业务键）。
/// 返回 `null` 表示合法，否则 Spec §11 错误码。
String? validateAppEventPayload(Object? payload, {String? event}) {
  if (payload is! Map) return kAppErrorInputInvalid;
  for (final key in payload.keys) {
    if (key is! String || isAppCredentialKey(key)) {
      return kAppErrorInputInvalid;
    }
  }
  final strict = event == null ? null : kAppStrictEventPayloadKeys[event];
  if (strict == null) return null;
  int bytes;
  try {
    bytes = appValueBytes(payload);
  } on Object {
    return kAppErrorInputInvalid;
  }
  if (bytes > kAppEventPayloadMaxBytes) return kAppErrorInputInvalid;
  for (final key in payload.keys) {
    if (!strict.contains(key)) return kAppErrorInputInvalid;
  }
  return null;
}

/// 事件名 + payload 一起校验（未知名字 → `E_INPUT_INVALID`）。
String? validateAppEvent(String event, Object? payload) {
  if (!kAppSystemEvents.contains(event)) return kAppErrorInputInvalid;
  return validateAppEventPayload(payload, event: event);
}

/// `app` 帧是不是主机发来的 `op:"effect"`（需回值 effect 挂起协议）。
/// 该方向**不带任何会话令牌**（pinned addendum §A，令牌矩阵只管出站）。
bool isHostAppEffectFrame(Map<String, dynamic> frame) =>
    frame['type'] == AppFrameType.app.wireName &&
    frame['op'] == kAppEffectOp;

/// 主机对 `effect.sync` 的 ack：`app_result{op:"effect.sync",result:{resent:n}}`。
bool isAppEffectSyncAck(Map<String, dynamic> frame) =>
    frame['type'] == AppFrameType.appResult.wireName &&
    frame['op'] == kAppEffectSyncOp;

int? appEffectSyncResentCount(Map<String, dynamic> frame) {
  if (!isAppEffectSyncAck(frame)) return null;
  final result = frame['result'];
  if (result is! Map) return null;
  final resent = result['resent'];
  return resent is int ? resent : null;
}

/// 发帧前的本地校验；返回 Spec §11 错误码，`null` 表示可以发。
/// 顺序与主机 `app_frame_reply` 一致：大小 → 版本 → 字段形状 → 令牌矩阵 → op 分发。
/// 注意 [appFrameBytes] 走 `jsonEncode`，注入非 JSON 值时会抛异常，调用方应
/// 逐次 catch 并按 `invalid_frame` 分类，不要让它炸掉整轮测量。
String? validateAppRequest(Map<String, dynamic> frame) {
  if (appFrameBytes(frame) > kAppFrameMaxBytes) {
    return kAppErrorPayloadTooLarge;
  }
  final version = frame['protocolVersion'];
  if (version is! int || version != kAppProtocolVersion) {
    return kAppErrorClientUnsupported;
  }
  if (frame['type'] != AppFrameType.app.wireName) {
    return kAppErrorInputInvalid;
  }
  final op = frame['op'];
  final requestId = frame['request_id'];
  if (op is! String ||
      op.isEmpty ||
      requestId is! String ||
      requestId.isEmpty) {
    return kAppErrorInputInvalid;
  }
  // `preview_open` 动态申请预览令牌、管理 op 走 Principal + approval_token，
  // 两者都不使用应用会话令牌（D24 第 2 条）。管理 op 反过来带任何一种
  // 会话令牌都是口径冲突，主机也会回 E_SESSION_TOKEN_KIND。
  // 按 key 是否存在判断：两种都带 / 值非法时 appSessionTokenKind 返回
  // null，只按它判断会把这类帧误当成合法免令牌帧。
  final token = appSessionTokenKind(frame);
  final hasTokenKey = frame.containsKey('preview_session_token') ||
      frame.containsKey('install_session_token');
  if (op == kAppPreviewOpenOp && hasTokenKey) {
    return kAppErrorSessionTokenKind;
  }
  if (appManagementOp(op)) {
    if (hasTokenKey) {
      return kAppErrorSessionTokenKind;
    }
  } else if (token == null && op != kAppPreviewOpenOp) {
    return kAppErrorSessionTokenKind;
  }
  if (op == kAppEffectSyncOp) {
    // 令牌矩阵在上面的分支已强制「带且只带一种」；这里再限定 sync
    // 只能同步一个明确的活跃会话，不允许跨 app / 空 session 拉别人的 effect。
    final sessionId = frame['session_id'];
    final appId = frame['app_id'];
    if (sessionId is! String ||
        sessionId.isEmpty ||
        appId is! String ||
        appId.isEmpty) {
      return kAppErrorInputInvalid;
    }
  }
  if (op == kAppEchoOp &&
      appValueBytes(frame['payload']) > kAppEchoPayloadMaxBytes) {
    return kAppErrorInputInvalid;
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
/// 响应一律不回显请求令牌，默认不带任何令牌；新契约下最多允许带一种。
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

/// 构造 `app_error`；`error` 固定是 `{code, message}`。默认不带令牌。
Map<String, dynamic> buildAppErrorFrame({
  required String requestId,
  required String op,
  required String code,
  required String message,
  AppSessionTokenKind? tokenKind,
  String? token,
}) =>
    {
      'type': AppFrameType.appError.wireName,
      'request_id': requestId,
      'op': op,
      'error': {'code': code, 'message': message},
      if (tokenKind != null && token != null) tokenKind.fieldName: token,
    };

/// 构造管理类 op 请求（P1-2）。`fields` 里放 op 自己的参数；
/// `approvalToken` 只给需要主机确认门的 op（commit / permission / uninstall）。
Map<String, dynamic> buildAppManagementRequest({
  required String requestId,
  required String op,
  Map<String, Object?> fields = const <String, Object?>{},
  String? approvalToken,
  String? appId,
}) =>
    {
      'type': AppFrameType.app.wireName,
      'op': op,
      'protocolVersion': kAppProtocolVersion,
      'request_id': requestId,
      if (appId != null && appId.isNotEmpty) 'app_id': appId,
      if (approvalToken != null && approvalToken.isNotEmpty)
        'approval_token': approvalToken,
      ...fields,
    };

/// 构造已安装应用的运行时 op（render / eval / invoke）。
Map<String, dynamic> buildAppInstalledRuntimeRequest({
  required String requestId,
  required String op,
  required String appId,
  required String installSessionToken,
  Map<String, Object?> fields = const <String, Object?>{},
}) =>
    {
      'type': AppFrameType.app.wireName,
      'op': op,
      'protocolVersion': kAppProtocolVersion,
      'request_id': requestId,
      'app_id': appId,
      AppSessionTokenKind.install.fieldName: installSessionToken,
      ...fields,
    };

/// 构造 `app_event`（主机主动推的事件，不带 request_id）。默认不带令牌。
Map<String, dynamic> buildAppEventFrame({
  required String appId,
  required String event,
  Object? payload,
  AppSessionTokenKind? tokenKind,
  String? token,
}) =>
    {
      'type': AppFrameType.appEvent.wireName,
      'app_id': appId,
      'event': event,
      'payload': payload ?? <String, dynamic>{},
      if (tokenKind != null && token != null) tokenKind.fieldName: token,
    };

/// 主机 → App 的 effect 请求（测试桩 / 双端交叉校验用）。
/// `request_id` 是 effect 自己的幂等键，不是原 invoke 的 request_id。
Map<String, dynamic> buildAppEffectRequest({
  required String requestId,
  required String appId,
  required String sessionId,
  required String call,
  Map<String, Object?>? args,
}) =>
    {
      'type': AppFrameType.app.wireName,
      'op': kAppEffectOp,
      'protocolVersion': kAppProtocolVersion,
      'request_id': requestId,
      'app_id': appId,
      'session_id': sessionId,
      'effect': <String, Object?>{
        'call': call,
        'args': args ?? <String, Object?>{},
      },
    };

/// App → 主机的 effect 成功响应；不回显任何会话令牌（D24 第 15 条）。
Map<String, dynamic> buildAppEffectResultFrame({
  required String requestId,
  required Object? value,
}) =>
    buildAppResultFrame(
      requestId: requestId,
      op: kAppEffectOp,
      result: <String, Object?>{'value': value},
    );

/// App → 主机的 effect 失败响应；同样不带令牌。
Map<String, dynamic> buildAppEffectErrorFrame({
  required String requestId,
  required String code,
  required String message,
}) =>
    buildAppErrorFrame(
      requestId: requestId,
      op: kAppEffectOp,
      code: code,
      message: message,
    );

/// 断线重连后 App 主动发的同步请求（pinned addendum §B）：sync id 为
/// `sync_<uuid>`，主机先回 ack，再用**原 effect 的同一 request_id** 重发
/// Awaiting effect。带且只带一种会话令牌。
Map<String, dynamic> buildAppEffectSyncRequest({
  required String requestId,
  required String appId,
  required String sessionId,
  AppSessionTokenKind tokenKind = AppSessionTokenKind.install,
  String token = '',
}) =>
    {
      'type': AppFrameType.app.wireName,
      'op': kAppEffectSyncOp,
      'protocolVersion': kAppProtocolVersion,
      'request_id': requestId,
      'app_id': appId,
      'session_id': sessionId,
      tokenKind.fieldName: token,
    };

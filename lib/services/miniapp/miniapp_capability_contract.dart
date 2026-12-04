/// P2-E1-8：AI 应用能力调用契约表（Spec §6.5）的 Dart 镜像。
///
/// 与主机 `crates/api/src/app/contract.rs` 同一份口径：
/// `/tmp/shepaw-e1-8-protocol.md` §2 + `/tmp/shepaw-e1-8-constraints.md`。
/// 纯 Dart，不读时钟、不做 IO；所有函数返回 `null` 表示通过，否则返回
/// Spec §11 的错误码。约束：未知字段一律拒绝、字符串 ≤4096 字节、
/// args/result payload ≤16 KiB、uri/ref/fileRef 不接受绝对文件路径。
library;

import 'dart:convert';

import '../../peer/models/app_frames.dart';

export '../../peer/models/app_frames.dart'
    show kAppSystemEvents, validateAppEvent;

const String kMiniAppErrorInputInvalid = 'E_INPUT_INVALID';
const String kMiniAppErrorCapabilityUnsupported = 'E_CAPABILITY_UNSUPPORTED';
const String kMiniAppErrorOffline = 'E_OFFLINE';
const String kMiniAppErrorEffectNotTerminal = 'E_EFFECT_NOT_TERMINAL';
const String kMiniAppErrorPermissionMissing = 'E_PERMISSION_MISSING';

const int kMiniAppMaxStringBytes = 4096;
const int kMiniAppPayloadMaxBytes = 16 * 1024;

/// 现役扩展（D24 之后陆续加的调用）不进 §6.5 表，但保留原有行为。
bool isMiniAppLegacyCall(String call) =>
    call == 'ui.openSlip' || call.startsWith('slips.');

bool isMiniAppStateCall(String call) => call.startsWith('state.');

/// 事件名白名单（协议 §3 + constraints 修订版）。以 app_frames.dart 为准。
Set<String> get systemEvents => kAppSystemEvents;

/// 事件 payload 校验（对象 + ≤16 KiB + 凭据键拒绝 + 7 个新事件的严格键白名单）。
String? validateEvent(String event, Object? payload) =>
    validateAppEvent(event, payload);

/// Spec §6.5 表里的 capability 映射。D24 第 16 条的「免声明」不是把映射
/// 抹掉，而是 [requiresCapabilityDeclaration] 另设的授权门槛：
/// `ui.*` / `events.emit` / `state.*` 的 steps 不必写进 permissions。
String? requiredCapability(String call) => _capabilities[call];

/// D24 第 16 条：与主机 `requires_capability_declaration` 同一口径，
/// `ui.*` / `events.emit` / `state.*` 免声明，其余一律要求声明；是否真的过
/// capability_gate 再由 `requiredCapability(call)` 的映射决定。这里**不能**
/// 以「映射非空」为前提，否则 `slips.*` 等没有落在 §6.5 表里的现役扩展
/// 会在镜像侧被误判为免声明。
bool requiresCapabilityDeclaration(String call) =>
    !call.startsWith('ui.') &&
    call != 'events.emit' &&
    !isMiniAppStateCall(call);

const Map<String, String> _capabilities = <String, String>{
  'storage.get': 'storage.read',
  'storage.stat': 'storage.read',
  'storage.set': 'storage.write',
  'storage.remove': 'storage.write',
  'storage.list': 'storage.read',
  'pouch.read': 'pouch.read',
  'pouch.write': 'pouch.write',
  'pouch.list': 'pouch.read',
  'net.request': 'net.request',
  'ui.share': 'ui.share',
  'clipboard.read': 'clipboard.read',
  'clipboard.write': 'clipboard.write',
  'events.emit': 'events.emit',
  'media.play': 'media.play',
  'media.control': 'media.play',
  'media.record': 'device.microphone',
  'notification.schedule': 'notification.local',
  'notification.cancel': 'notification.local',
  'document.import': 'document.import',
  'document.export': 'document.export',
  'device.gallery.pick': 'device.gallery',
  'speech.tts': 'speech.tts',
  'speech.asr': 'speech.asr',
  'background.sync.register': 'background.sync',
  // 现役 slips 能力网关（主机 contract.rs 同源）；不在 §6.5 表里，但
  // 运行期闸门按这些映射取 capability，镜像不能缺。
  'slips.list': 'slips.read',
  'slips.get': 'slips.read',
  'slips.create': 'slips.write',
  'slips.comment': 'slips.write',
  'slips.addItem': 'slips.write',
};

/// §6.5 全表（含 10 个 Wave 1 设备 call）。
const Set<String> _knownCalls = <String>{
  'storage.get',
  'storage.stat',
  'storage.set',
  'storage.remove',
  'storage.list',
  'pouch.read',
  'pouch.write',
  'pouch.list',
  'net.request',
  'ui.navigate',
  'ui.back',
  'ui.toast',
  'ui.modal',
  'ui.share',
  'clipboard.read',
  'clipboard.write',
  'events.emit',
  'document.import',
  'document.export',
  'media.play',
  'media.control',
  'media.record',
  'notification.schedule',
  'notification.cancel',
  'device.gallery.pick',
  'speech.tts',
  'speech.asr',
  'background.sync.register',
};

bool knownCall(String call) => _knownCalls.contains(call);

const Map<String, List<String>> _emittedEvents = <String, List<String>>{
  'media.play': <String>['media.state'],
  'media.control': <String>['media.state'],
  'notification.schedule': <String>['schedule.fired', 'notification.clicked'],
  'background.sync.register': <String>['background.sync'],
};

List<String> emittedEvents(String call) =>
    _emittedEvents[call] ?? const <String>[];

/// 需要回值的 effect（协议 §2）：Phase 2 挂起/恢复协议覆盖的调用。
bool isValueEffect(String call) {
  if (call == 'ui.modal' ||
      call == 'ui.share' ||
      call == 'clipboard.read') {
    return true;
  }
  for (final prefix in const <String>[
    'device.',
    'media.',
    'document.',
    'speech.',
    'notification.',
    'background.',
  ]) {
    if (call.startsWith(prefix)) return true;
  }
  return false;
}

/// `onEvent` 键校验：白名单事件直接放行；其余按应用自定义事件处理，
/// 但不允许冒用系统命名空间、不允许凭据类名字。
String? validateOnEventKey(String name) {
  if (kAppSystemEvents.contains(name)) return null;
  if (name.isEmpty || name.length > 128) return kMiniAppErrorInputInvalid;
  if (isAppCredentialKey(name)) return kMiniAppErrorInputInvalid;
  if (!RegExp(r'^[a-z][a-z0-9_]*(\.[a-z0-9_]+)*$').hasMatch(name)) {
    return kMiniAppErrorInputInvalid;
  }
  final head = name.split('.').first;
  if (_reservedEventHeads.contains(head)) return kMiniAppErrorInputInvalid;
  return null;
}

const Set<String> _reservedEventHeads = <String>{
  'notification',
  'media',
  'app',
  'background',
  'schedule',
  'speech',
  'device',
  'document',
  'net',
  'storage',
  'pouch',
  'clipboard',
  'ui',
  'events',
  'slip',
  'operator',
  'draft',
  'diagnostics',
  'published',
  'submitted',
  'review',
  'update',
  'installed',
  'uninstalled',
  'telemetry',
};

List<String> validateOnEventKeys(Iterable<String> keys) => keys
    .where((key) => validateOnEventKey(key) != null)
    .toList(growable: false);

/// D24 第 12 / 17 条 + pinned addendum §G：`offline:"queue"` → E_OFFLINE；
/// `confirm:true` 与 queue 的组合按 §G 第 3 条回 `E_INPUT_INVALID`。
String? validateOfflinePolicy(String? offline, {bool confirm = false}) {
  if (offline == 'queue') {
    return confirm ? kMiniAppErrorInputInvalid : kMiniAppErrorOffline;
  }
  if (offline != null && offline.isNotEmpty && offline != 'reject') {
    return kMiniAppErrorInputInvalid;
  }
  return null;
}

/// D24 第 12 / 19 条：能力租约、后台媒体、camera/location/file 没有调用契约。
bool isExcludedCall(String call) {
  if (call.startsWith('app.lease.')) return true;
  if (call == 'media.session' || call.startsWith('media.session.')) return true;
  for (final prefix in const <String>[
    'device.camera',
    'device.location',
    'device.file',
  ]) {
    if (call == prefix || call.startsWith('$prefix.')) return true;
  }
  return false;
}

/// 离线写一律 `E_OFFLINE`（不静默排队，不引入 app_pending_ops / lease 表）。
bool isOfflineWriteCall(String call) {
  switch (call) {
    case 'storage.set':
    case 'storage.remove':
    case 'pouch.write':
    case 'document.export':
    case 'notification.schedule':
    case 'notification.cancel':
    case 'background.sync.register':
    case 'ui.share':
    case 'events.emit':
    case 'net.request':
      return true;
    default:
      return false;
  }
}

/// 声明期 / 调用前的统一门：排除项 → E_CAPABILITY_UNSUPPORTED；
/// 离线写 → E_OFFLINE；未知 call → E_CAPABILITY_UNSUPPORTED。
String? validateCallGate(
  String call, {
  bool hostOnline = true,
  bool allowLegacy = true,
}) {
  if (isExcludedCall(call)) return kMiniAppErrorCapabilityUnsupported;
  if (allowLegacy && isMiniAppLegacyCall(call)) return null;
  if (isMiniAppStateCall(call)) return null;
  if (!knownCall(call)) return kMiniAppErrorCapabilityUnsupported;
  if (!hostOnline && isOfflineWriteCall(call)) return kMiniAppErrorOffline;
  return null;
}

/// steps[].call 的完整镜像校验（声明期 / 预览 / 已装应用共用）。
/// `events.emit` 走带页面上下文的校验器：自定义事件名必须在该应用页的
/// `onEvent` 里声明过（pinned addendum §F）。
String? validateStepCall(
  String call,
  Object? args, {
  Set<String> declaredEvents = const <String>{},
}) {
  final gate = validateCallGate(call);
  if (gate != null) return gate;
  if (isMiniAppLegacyCall(call) || isMiniAppStateCall(call)) return null;
  if (call == 'events.emit') {
    return validateEmitArgs(args, declaredEvents: declaredEvents);
  }
  return validateArgs(call, args);
}

/// 带页面上下文的 `events.emit` 校验器。纯函数 [validateArgs] 只认
/// 系统事件白名单；声明过的自定义事件在这里放行。
String? validateEmitArgs(
  Object? args, {
  Set<String> declaredEvents = const <String>{},
}) {
  if (args is! Map) return kMiniAppErrorInputInvalid;
  final map = _stringKeyed(args);
  if (map == null || !_keysAllowed(map, _argsKeys['events.emit']!)) {
    return kMiniAppErrorInputInvalid;
  }
  final nameCode = _requireString(map, 'name', allowEmpty: false);
  if (nameCode != null) return nameCode;
  final name = map['name'] as String;
  if (!kAppSystemEvents.contains(name) && !declaredEvents.contains(name)) {
    return kMiniAppErrorInputInvalid;
  }
  if (map.containsKey('payload')) {
    return validateAppEventPayload(map['payload'], event: name);
  }
  return null;
}

// ---------------------------------------------------------------------------
// args
// ---------------------------------------------------------------------------

/// 返回 `null` 表示 args 合法；否则 `E_INPUT_INVALID` / `E_CAPABILITY_UNSUPPORTED`。
/// 纯函数：`events.emit` 的 name **只查系统事件白名单**（pinned addendum §F）。
String? validateArgs(String call, Object? args) {
  if (!knownCall(call)) return kMiniAppErrorCapabilityUnsupported;
  if (args is! Map) return kMiniAppErrorInputInvalid;
  final map = _stringKeyed(args);
  // `events.emit` 的 payload 由按事件分级的 validateAppEventPayload 处理：
  // 现役事件允许内联整棵树（pinned addendum §E），不能在这里一刀切 16 KiB。
  if (map == null || (call != 'events.emit' && _tooLarge(map))) {
    return kMiniAppErrorInputInvalid;
  }
  final allowed = _argsKeys[call];
  if (allowed == null) return kMiniAppErrorCapabilityUnsupported;
  if (!_keysAllowed(map, allowed)) return kMiniAppErrorInputInvalid;

  switch (call) {
    case 'storage.get':
      return _requireString(map, 'key') ??
          _optionalBool(map, 'withVersion');
    case 'storage.stat':
      return _requireString(map, 'key');
    case 'storage.set':
      final code = _requireString(map, 'key');
      if (code != null) return code;
      if (!map.containsKey('value')) return kMiniAppErrorInputInvalid;
      return _optionalInt(map, 'expectedVersion');
    case 'storage.remove':
      return _requireString(map, 'key') ??
          _optionalInt(map, 'expectedVersion');
    case 'storage.list':
      return _optionalString(map, 'prefix');
    case 'pouch.read':
      final hasUri = map.containsKey('uri');
      final hasScope = map.containsKey('scope');
      final hasPath = map.containsKey('path');
      if (hasUri) {
        if (hasScope || hasPath) return kMiniAppErrorInputInvalid;
        return _requireString(map, 'uri', allowEmpty: false, uriLike: true);
      }
      if (!hasScope || !hasPath) return kMiniAppErrorInputInvalid;
      return _requireString(map, 'scope') ?? _requireString(map, 'path');
    case 'pouch.write':
      final code = _requireString(map, 'uri', allowEmpty: false, uriLike: true);
      if (code != null) return code;
      if (!map.containsKey('data')) return kMiniAppErrorInputInvalid;
      return _optionalString(map, 'mime');
    case 'pouch.list':
      return _requireString(map, 'uri', allowEmpty: false, uriLike: true) ??
          _optionalInt(map, 'depth', min: 0);
    case 'net.request':
      final method = _requireEnum(
        map,
        'method',
        const <String>{'GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD'},
      );
      if (method != null) return method;
      final url = _requireString(map, 'url', allowEmpty: false, uriLike: true);
      if (url != null) return url;
      return _optionalMap(map, 'headers');
    case 'ui.navigate':
      return _requireString(map, 'page') ?? _optionalMap(map, 'params');
    case 'ui.back':
    case 'clipboard.read':
      return null;
    case 'ui.toast':
      return _requireString(map, 'text');
    case 'ui.modal':
      return _requireString(map, 'title') ??
          _requireString(map, 'content') ??
          _optionalString(map, 'confirmText') ??
          _optionalString(map, 'cancelText');
    case 'ui.share':
      if (!map.containsKey('text') && !map.containsKey('uri')) {
        return kMiniAppErrorInputInvalid;
      }
      return _optionalString(map, 'text') ??
          _optionalString(map, 'uri', uriLike: true);
    case 'clipboard.write':
      return _requireString(map, 'text');
    case 'events.emit':
      final nameCode = _requireString(map, 'name', allowEmpty: false);
      if (nameCode != null) return nameCode;
      final name = map['name'] as String;
      if (!kAppSystemEvents.contains(name)) {
        return kMiniAppErrorInputInvalid;
      }
      if (map.containsKey('payload')) {
        return validateAppEventPayload(map['payload'], event: name);
      }
      return null;
    case 'document.export':
      final format = _requireEnum(
        map,
        'format',
        const <String>{'json', 'csv', 'txt', 'md'},
      );
      if (format != null) return format;
      final hasData = map.containsKey('data');
      final hasUri = map.containsKey('pouch_uri');
      if (hasData == hasUri) return kMiniAppErrorInputInvalid;
      final uriCode = _optionalString(map, 'pouch_uri', uriLike: true);
      if (uriCode != null) return uriCode;
      return _optionalString(map, 'filename', maxBytes: 256);
    case 'media.play':
      final source = map['source'];
      if (source is! Map) return kMiniAppErrorInputInvalid;
      final src = _stringKeyed(source);
      if (src == null || !_keysAllowed(src, const <String>{'uri', 'kind'})) {
        return kMiniAppErrorInputInvalid;
      }
      final uri = _requireString(src, 'uri', allowEmpty: false, uriLike: true);
      if (uri != null) return uri;
      final kind = _requireEnum(src, 'kind', const <String>{'audio', 'video'});
      if (kind != null) return kind;
      return _optionalString(map, 'title', maxBytes: 256) ??
          _optionalBool(map, 'loop') ??
          _optionalNum(map, 'volume', min: 0, max: 1);
    case 'media.control':
      final opCode = _requireString(map, 'sessionId') ??
          _requireEnum(
            map,
            'op',
            const <String>{'play', 'pause', 'seek', 'stop', 'setVolume'},
          );
      if (opCode != null) return opCode;
      final posCode = _optionalInt(map, 'positionMs', min: 0);
      if (posCode != null) return posCode;
      final volCode = _optionalNum(map, 'volume', min: 0, max: 1);
      if (volCode != null) return volCode;
      final op = map['op'] as String;
      if (op == 'seek' && !map.containsKey('positionMs')) {
        return kMiniAppErrorInputInvalid;
      }
      if (op == 'setVolume' && !map.containsKey('volume')) {
        return kMiniAppErrorInputInvalid;
      }
      return null;
    case 'media.record':
      final format = _requireEnum(
        map,
        'format',
        const <String>{'wav', 'm4a', 'mp3'},
      );
      if (format != null) return format;
      return _requireInt(map, 'maxDurationMs', min: 1, max: 600000);
    case 'notification.schedule':
      final code = _requireString(map, 'id', maxBytes: 128) ??
          _requireString(map, 'title', maxBytes: 256) ??
          _requireString(map, 'body') ??
          _requireInt(map, 'fireAt', min: 1) ??
          _optionalString(map, 'deepLink');
      return code;
    case 'notification.cancel':
      return _requireString(map, 'notificationId');
    case 'document.import':
      final pick = _requireEnum(map, 'pick', const <String>{'file', 'pouch'});
      if (pick != null) return pick;
      if (!map.containsKey('mimeTypes')) return null;
      final mime = map['mimeTypes'];
      if (mime is! List) return kMiniAppErrorInputInvalid;
      for (final item in mime) {
        if (item is! String ||
            !const <String>{'text/plain', 'text/markdown', 'text/*'}
                .contains(item)) {
          return kMiniAppErrorInputInvalid;
        }
      }
      return null;
    case 'device.gallery.pick':
      return _optionalBool(map, 'multiple') ??
          _optionalEnum(
            map,
            'mediaType',
            const <String>{'image', 'video', 'any'},
          );
    case 'speech.tts':
      return _requireString(map, 'text', allowEmpty: false) ??
          _optionalString(map, 'voice') ??
          _optionalNum(map, 'rate', min: 0.5, max: 2.0);
    case 'speech.asr':
      final duration = _requireInt(map, 'maxDurationMs', min: 1, max: 600000);
      if (duration != null) return duration;
      if (!map.containsKey('locale')) return null;
      final locale = map['locale'];
      if (locale is! String ||
          !RegExp(r'^[A-Za-z]{2,8}(-[A-Za-z0-9]{1,8})*$').hasMatch(locale)) {
        return kMiniAppErrorInputInvalid;
      }
      return null;
    case 'background.sync.register':
      final tags = map['tags'];
      if (tags is! List || tags.isEmpty || tags.length > 16) {
        return kMiniAppErrorInputInvalid;
      }
      for (final tag in tags) {
        if (tag is! String || tag.isEmpty || _bytes(tag) > 64) {
          return kMiniAppErrorInputInvalid;
        }
      }
      return _requireInt(map, 'minIntervalSec', min: 60);
  }
  return kMiniAppErrorCapabilityUnsupported;
}

// ---------------------------------------------------------------------------
// result
// ---------------------------------------------------------------------------

/// 返回 `null` 表示 result 合法；`storage.get` 是动态结果，不做形状校验。
String? validateResult(String call, Object? value) {
  if (!knownCall(call)) return kMiniAppErrorCapabilityUnsupported;
  if (call == 'storage.get') return null;
  if (value is! Map) return kMiniAppErrorInputInvalid;
  final map = _stringKeyed(value);
  if (map == null || _tooLarge(map)) return kMiniAppErrorInputInvalid;
  final keys = _resultKeys[call];
  if (keys == null || !_keysAllowed(map, keys)) {
    return kMiniAppErrorInputInvalid;
  }

  switch (call) {
    case 'storage.stat':
      return _requireBool(map, 'exists') ??
          _requireInt(map, 'version') ??
          _requireInt(map, 'size');
    case 'storage.set':
    case 'pouch.write':
      return _requireInt(map, 'version');
    case 'storage.remove':
      return _requireBool(map, 'removed');
    case 'storage.list':
      return _requireList(map, 'keys');
    case 'pouch.read':
      if (!map.containsKey('data')) return kMiniAppErrorInputInvalid;
      return _requireInt(map, 'version') ?? _optionalString(map, 'mime');
    case 'pouch.list':
      return _requireList(map, 'entries');
    case 'net.request':
      if (!map.containsKey('body')) return kMiniAppErrorInputInvalid;
      return _requireInt(map, 'status') ?? _requireMap(map, 'headers');
    case 'ui.navigate':
    case 'ui.toast':
    case 'clipboard.write':
    case 'events.emit':
    case 'document.export':
      final code = _requireBool(map, call == 'document.export' ? 'exported' : 'ok');
      if (code != null) return code;
      if (call == 'document.export') {
        return _requireString(map, 'ref', allowEmpty: false, uriLike: true);
      }
      return null;
    case 'ui.back':
      final hasOk = map.containsKey('ok');
      final hasClosed = map.containsKey('closed');
      if (hasOk == hasClosed) return kMiniAppErrorInputInvalid;
      return _optionalBool(map, hasOk ? 'ok' : 'closed');
    case 'ui.modal':
      return _requireBool(map, 'confirmed');
    case 'ui.share':
      return _requireBool(map, 'shared');
    case 'clipboard.read':
      return _requireString(map, 'text');
    case 'media.play':
      return _requireString(map, 'sessionId') ??
          _requireInt(map, 'durationMs', min: 0) ??
          _requireString(map, 'state');
    case 'media.control':
      return _requireString(map, 'state') ??
          _requireInt(map, 'positionMs', min: 0);
    case 'media.record':
      return _requireString(map, 'fileRef', allowEmpty: false, uriLike: true) ??
          _requireInt(map, 'durationMs', min: 0);
    case 'notification.schedule':
      return _requireString(map, 'notificationId') ??
          _requireInt(map, 'scheduledAt', min: 1);
    case 'notification.cancel':
      return _requireBool(map, 'cancelled');
    case 'document.import':
      final code = _requireString(map, 'docId') ??
          _requireString(map, 'title') ??
          _requireList(map, 'sections');
      if (code != null) return code;
      for (final section in map['sections'] as List) {
        if (section is! Map) return kMiniAppErrorInputInvalid;
      }
      return null;
    case 'device.gallery.pick':
      final files = map['files'];
      if (files is! List) return kMiniAppErrorInputInvalid;
      for (final file in files) {
        if (file is! Map) return kMiniAppErrorInputInvalid;
        final item = _stringKeyed(file);
        if (item == null ||
            !_keysAllowed(
              item,
              const <String>{'ref', 'mimeType', 'width', 'height'},
            )) {
          return kMiniAppErrorInputInvalid;
        }
        final code = _requireString(item, 'ref', uriLike: true) ??
            _requireString(item, 'mimeType') ??
            _optionalNum(item, 'width', min: 0) ??
            _optionalNum(item, 'height', min: 0);
        if (code != null) return code;
      }
      return null;
    case 'speech.tts':
      return _requireString(map, 'utteranceId');
    case 'speech.asr':
      return _requireString(map, 'text') ??
          _requireNum(map, 'confidence', min: 0, max: 1);
    case 'background.sync.register':
      return _requireString(map, 'registrationId');
  }
  return kMiniAppErrorCapabilityUnsupported;
}

// ---------------------------------------------------------------------------
// 内部工具
// ---------------------------------------------------------------------------

const Map<String, Set<String>> _argsKeys = <String, Set<String>>{
  'storage.get': <String>{'key', 'withVersion'},
  'storage.stat': <String>{'key'},
  'storage.set': <String>{'key', 'value', 'expectedVersion'},
  'storage.remove': <String>{'key', 'expectedVersion'},
  'storage.list': <String>{'prefix'},
  'pouch.read': <String>{'uri', 'scope', 'path'},
  'pouch.write': <String>{'uri', 'data', 'mime'},
  'pouch.list': <String>{'uri', 'depth'},
  'net.request': <String>{'method', 'url', 'headers', 'body'},
  'ui.navigate': <String>{'page', 'params'},
  'ui.back': <String>{},
  'ui.toast': <String>{'text'},
  'ui.modal': <String>{'title', 'content', 'confirmText', 'cancelText'},
  'ui.share': <String>{'text', 'uri'},
  'clipboard.read': <String>{},
  'clipboard.write': <String>{'text'},
  'events.emit': <String>{'name', 'payload'},
  'document.export': <String>{'format', 'data', 'pouch_uri', 'filename'},
  'media.play': <String>{'source', 'title', 'loop', 'volume'},
  'media.control': <String>{'sessionId', 'op', 'positionMs', 'volume'},
  'media.record': <String>{'format', 'maxDurationMs'},
  'notification.schedule': <String>{'id', 'title', 'body', 'fireAt', 'deepLink'},
  'notification.cancel': <String>{'notificationId'},
  'document.import': <String>{'pick', 'mimeTypes'},
  'device.gallery.pick': <String>{'multiple', 'mediaType'},
  'speech.tts': <String>{'text', 'voice', 'rate'},
  'speech.asr': <String>{'locale', 'maxDurationMs'},
  'background.sync.register': <String>{'tags', 'minIntervalSec'},
};

const Map<String, Set<String>> _resultKeys = <String, Set<String>>{
  'storage.stat': <String>{'exists', 'version', 'size'},
  'storage.set': <String>{'version'},
  'storage.remove': <String>{'removed'},
  'storage.list': <String>{'keys'},
  'pouch.read': <String>{'data', 'version', 'mime'},
  'pouch.write': <String>{'version'},
  'pouch.list': <String>{'entries'},
  'net.request': <String>{'status', 'headers', 'body'},
  'ui.navigate': <String>{'ok'},
  'ui.back': <String>{'ok', 'closed'},
  'ui.toast': <String>{'ok'},
  'ui.modal': <String>{'confirmed'},
  'ui.share': <String>{'shared'},
  'clipboard.read': <String>{'text'},
  'clipboard.write': <String>{'ok'},
  'events.emit': <String>{'ok'},
  'document.export': <String>{'exported', 'ref'},
  'media.play': <String>{'sessionId', 'durationMs', 'state'},
  'media.control': <String>{'state', 'positionMs'},
  'media.record': <String>{'fileRef', 'durationMs'},
  'notification.schedule': <String>{'notificationId', 'scheduledAt'},
  'notification.cancel': <String>{'cancelled'},
  'document.import': <String>{'docId', 'title', 'sections'},
  'device.gallery.pick': <String>{'files'},
  'speech.tts': <String>{'utteranceId'},
  'speech.asr': <String>{'text', 'confidence'},
  'background.sync.register': <String>{'registrationId'},
};

Map<String, Object?>? _stringKeyed(Map value) {
  final out = <String, Object?>{};
  for (final entry in value.entries) {
    if (entry.key is! String) return null;
    out[entry.key as String] = entry.value;
  }
  return out;
}

bool _keysAllowed(Map<String, Object?> map, Set<String> allowed) {
  for (final key in map.keys) {
    if (!allowed.contains(key)) return false;
  }
  return true;
}

bool _tooLarge(Object? value) {
  try {
    return utf8.encode(jsonEncode(value)).length > kMiniAppPayloadMaxBytes;
  } on Object {
    return true;
  }
}

int _bytes(String value) => utf8.encode(value).length;

bool _absoluteFilePath(String value) {
  if (value.startsWith('/') || value.startsWith('\\')) return true;
  return RegExp(r'^[A-Za-z]:').hasMatch(value);
}

String? _validateString(
  Object? value, {
  required bool allowEmpty,
  int maxBytes = kMiniAppMaxStringBytes,
  bool uriLike = false,
}) {
  if (value is! String) return kMiniAppErrorInputInvalid;
  if (!allowEmpty && value.isEmpty) return kMiniAppErrorInputInvalid;
  if (_bytes(value) > maxBytes) return kMiniAppErrorInputInvalid;
  if (uriLike && _absoluteFilePath(value)) return kMiniAppErrorInputInvalid;
  return null;
}

String? _requireString(
  Map<String, Object?> map,
  String key, {
  bool allowEmpty = true,
  int maxBytes = kMiniAppMaxStringBytes,
  bool uriLike = false,
}) {
  if (!map.containsKey(key)) return kMiniAppErrorInputInvalid;
  return _validateString(
    map[key],
    allowEmpty: allowEmpty,
    maxBytes: maxBytes,
    uriLike: uriLike,
  );
}

String? _optionalString(
  Map<String, Object?> map,
  String key, {
  int maxBytes = kMiniAppMaxStringBytes,
  bool uriLike = false,
}) {
  if (!map.containsKey(key)) return null;
  return _validateString(map[key], allowEmpty: true, maxBytes: maxBytes,
      uriLike: uriLike);
}

String? _requireEnum(Map<String, Object?> map, String key, Set<String> values) {
  final value = map[key];
  if (value is! String || !values.contains(value)) {
    return kMiniAppErrorInputInvalid;
  }
  return null;
}

String? _optionalEnum(
  Map<String, Object?> map,
  String key,
  Set<String> values,
) {
  if (!map.containsKey(key)) return null;
  return _requireEnum(map, key, values);
}

bool _isInt(Object? value) {
  if (value is int) return true;
  if (value is! num || !value.isFinite) return false;
  return value == value.roundToDouble();
}

int _intValue(Object? value) => (value as num).toInt();

String? _requireInt(
  Map<String, Object?> map,
  String key, {
  num? min,
  num? max,
}) {
  final value = map[key];
  if (!_isInt(value)) return kMiniAppErrorInputInvalid;
  final asInt = _intValue(value);
  if (min != null && asInt < min) return kMiniAppErrorInputInvalid;
  if (max != null && asInt > max) return kMiniAppErrorInputInvalid;
  return null;
}

String? _optionalInt(
  Map<String, Object?> map,
  String key, {
  num? min,
  num? max,
}) {
  if (!map.containsKey(key)) return null;
  return _requireInt(map, key, min: min, max: max);
}

String? _requireNum(
  Map<String, Object?> map,
  String key, {
  num? min,
  num? max,
}) {
  final value = map[key];
  if (value is! num || value.isNaN || value.isInfinite) {
    return kMiniAppErrorInputInvalid;
  }
  if (min != null && value < min) return kMiniAppErrorInputInvalid;
  if (max != null && value > max) return kMiniAppErrorInputInvalid;
  return null;
}

String? _optionalNum(
  Map<String, Object?> map,
  String key, {
  num? min,
  num? max,
}) {
  if (!map.containsKey(key)) return null;
  return _requireNum(map, key, min: min, max: max);
}

String? _requireBool(Map<String, Object?> map, String key) =>
    map[key] is bool ? null : kMiniAppErrorInputInvalid;

String? _optionalBool(Map<String, Object?> map, String key) =>
    !map.containsKey(key) ? null : _requireBool(map, key);

String? _requireMap(Map<String, Object?> map, String key) =>
    map[key] is Map ? null : kMiniAppErrorInputInvalid;

String? _optionalMap(Map<String, Object?> map, String key) =>
    !map.containsKey(key) ? null : _requireMap(map, key);

String? _requireList(Map<String, Object?> map, String key) =>
    map[key] is List ? null : kMiniAppErrorInputInvalid;

/// 给调用方做 result 的「未知字段」检查（不重复各 call 的必填逻辑）。
String? validateResultKeys(String call, Object? value) {
  if (call == 'storage.get') return null;
  final allowed = _resultKeys[call];
  if (allowed == null) return kMiniAppErrorCapabilityUnsupported;
  if (value is! Map) return kMiniAppErrorInputInvalid;
  final map = _stringKeyed(value);
  if (map == null) return kMiniAppErrorInputInvalid;
  return _keysAllowed(map, allowed) ? null : kMiniAppErrorInputInvalid;
}


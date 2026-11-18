import 'dart:convert';

import 'diagnostic_config.dart';

/// UTC 毫秒精度时间戳。全链路统一口径，避免 hub.log(UTC) / App 本地时间
/// / epoch ms 三种格式混在一起时把「卡了 5 分钟」误判成「卡了 8 小时」。
String diagnosticUtcStamp([DateTime? at]) {
  final u = (at ?? DateTime.now()).toUtc();
  String pad(int n, int w) => n.toString().padLeft(w, '0');
  return '${pad(u.year, 4)}-${pad(u.month, 2)}-${pad(u.day, 2)}T'
      '${pad(u.hour, 2)}:${pad(u.minute, 2)}:${pad(u.second, 2)}.'
      '${pad(u.millisecond, 3)}Z';
}

enum DiagLevel { debug, info, warn, error }

extension DiagLevelWire on DiagLevel {
  String get wire {
    switch (this) {
      case DiagLevel.debug:
        return 'debug';
      case DiagLevel.info:
        return 'info';
      case DiagLevel.warn:
        return 'warn';
      case DiagLevel.error:
        return 'error';
    }
  }
}

/// 契约 v1 的一条结构化诊断事件。字段含义见 docs/diagnostics/CONTRACT.md。
class DiagnosticEvent {
  final int v;
  final String ts;
  final String level;
  final String component;
  final String event;
  final String message;
  final String? tag;
  final String? traceId;
  final String? requestId;
  final String? channelId;
  final String? sessionId;
  final String? messageId;
  final String? deviceId;
  final String? buildId;
  final String? error;
  final String? stack;

  const DiagnosticEvent({
    this.v = DiagnosticConfig.schemaVersion,
    required this.ts,
    required this.level,
    required this.component,
    required this.event,
    required this.message,
    this.tag,
    this.traceId,
    this.requestId,
    this.channelId,
    this.sessionId,
    this.messageId,
    this.deviceId,
    this.buildId,
    this.error,
    this.stack,
  });

  bool get isProblem => level == 'warn' || level == 'error';

  factory DiagnosticEvent.now({
    required DiagLevel level,
    required String event,
    required String message,
    String component = 'app',
    String? tag,
    String? traceId,
    String? requestId,
    String? channelId,
    String? sessionId,
    String? messageId,
    String? deviceId,
    String? buildId,
    Object? error,
    StackTrace? stack,
    DateTime? at,
  }) {
    return DiagnosticEvent(
      ts: diagnosticUtcStamp(at),
      level: level.wire,
      component: component,
      event: DiagnosticRedactor.clip(
          DiagnosticRedactor.redact(event), 120),
      message: DiagnosticRedactor.clip(
        DiagnosticRedactor.redact(message.replaceAll('\n', '\\n')),
        DiagnosticConfig.maxMessageChars,
      ),
      tag: tag,
      traceId: traceId,
      requestId: requestId,
      channelId: channelId,
      sessionId: sessionId,
      messageId: messageId,
      deviceId: deviceId,
      buildId: buildId,
      error: error == null
          ? null
          : DiagnosticRedactor.clip(
              DiagnosticRedactor.redact(error.toString()),
              DiagnosticConfig.maxErrorChars,
            ),
      stack: stack == null
          ? null
          : DiagnosticRedactor.clip(
              DiagnosticRedactor.redact(stack.toString()),
              DiagnosticConfig.maxStackChars,
            ),
    );
  }

  Map<String, dynamic> toJson() {
    final out = <String, dynamic>{
      'v': v,
      'ts': ts,
      'level': level,
      'component': component,
      'event': event,
      'message': message,
    };
    void put(String key, String? value) {
      if (value != null && value.isNotEmpty) out[key] = value;
    }

    put('tag', tag);
    put('trace_id', traceId);
    put('request_id', requestId);
    put('channel_id', channelId);
    put('session_id', sessionId);
    put('message_id', messageId);
    put('device_id', deviceId);
    put('build_id', buildId);
    put('error', error);
    put('stack', stack);
    return out;
  }

  String encode() => jsonEncode(toJson());

  static DiagnosticEvent? tryParse(String line) {
    if (line.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(line);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      final ts = map['ts'];
      final event = map['event'];
      final message = map['message'];
      if (ts is! String || event is! String || message is! String) return null;
      String? str(String key) => map[key] is String ? map[key] as String : null;
      return DiagnosticEvent(
        v: map['v'] is int ? map['v'] as int : 1,
        ts: ts,
        level: str('level') ?? 'info',
        component: str('component') ?? 'app',
        event: event,
        message: message,
        tag: str('tag'),
        traceId: str('trace_id'),
        requestId: str('request_id'),
        channelId: str('channel_id'),
        sessionId: str('session_id'),
        messageId: str('message_id'),
        deviceId: str('device_id'),
        buildId: str('build_id'),
        error: str('error'),
        stack: str('stack'),
      );
    } catch (_) {
      return null;
    }
  }
}

/// 写入前 / 出包前的脱敏。只遮密钥类值，不遮任何 ID 字段。
///
/// 两条路径：能解析成 JSON 的走**结构化脱敏**（按 key 替换整个值，输出仍是
/// 合法 JSON）；纯文本走行级正则。早期版本只用一条正则扫原始文本，会把
/// `"password":"correct horse battery staple"` 只遮掉第一个词、把
/// `{"token": null}` 改成非法 JSON，还会把 64 位 build_id 哈希吃掉。
class DiagnosticRedactor {
  DiagnosticRedactor._();

  static const String _mask = '<redacted>';

  static const Set<String> _exactKeys = {
    'apikey',
    'token',
    'accesstoken',
    'calltoken',
    'authtoken',
    'sessiontoken',
    'password',
    'passwd',
    'pwd',
    'secret',
    'clientsecret',
    'credential',
    'authorization',
    'bearer',
    'privatekey',
    'signingkey',
  };
  static const Set<String> _buildIdKeys = {
    'buildid',
    'sha256',
    'hash',
    'digest',
    'checksum',
    'filehash',
  };

  static bool _isSensitiveKey(String? key) {
    if (key == null) return false;
    final k = key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (_exactKeys.contains(k)) return true;
    return k.endsWith('apikey') ||
        k.endsWith('token') ||
        k.endsWith('secret') ||
        k.endsWith('password');
  }

  static const Set<String> _idKeys = {
    'traceid',
    'requestid',
    'channelid',
    'sessionid',
    'messageid',
    'turnid',
    'callid',
    'deviceid',
    'buildid',
    'hostid',
    'peerid',
    'userid',
    'agentid',
  };

  static bool _isIdKey(String? key) {
    if (key == null) return false;
    final k = key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    return _idKeys.contains(k);
  }

  static bool _isBuildIdKey(String? key) {
    if (key == null) return false;
    final k = key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    return _buildIdKeys.contains(k);
  }

  static final RegExp _bearer = RegExp(
    r'\bbearer\s+[A-Za-z0-9._\-+/=]{8,}',
    caseSensitive: false,
  );
  static final RegExp _providerKey = RegExp(
    r'\b(?:sk|ghp|gho|github_pat)[-_][A-Za-z0-9_\-]{16,}\b',
  );
  static final RegExp _longHex = RegExp(r'\b[A-Fa-f0-9]{64,}\b');
  // 只认「赋值一直延伸到 hex 起点」的上下文；\b 防止匹配 api_key_hash 的尾部。
  static final RegExp _protectedHexPrefix = RegExp(
    r'(?:\b(?:trace|request|message|channel|session|turn|call|device|build|host|peer)_id\s*[=:]\s*$'
    r'|\b(?:build_id|buildid|sha256|hash|digest|checksum)\s*[=:]\s*[\w./+-]{0,24}$)',
    caseSensitive: false,
  );

  static const String _keyNames =
      r'api[_-]?key|access[_-]?token|call[_-]?token|auth[_-]?token|token|'
      r'password|passwd|pwd|secret|credential|authorization';
  static final RegExp _kvDouble = RegExp(
    '(\\b(?:$_keyNames)\\b["\']?\\s*[:=]\\s*")([^"]*)(")',
    caseSensitive: false,
  );
  static final RegExp _kvSingle = RegExp(
    "(\\b(?:$_keyNames)\\b['\"]?\\s*[:=]\\s*')([^']*)(')",
    caseSensitive: false,
  );
  static final RegExp _kvBare = RegExp(
    '(\\b(?:$_keyNames)\\b["\']?\\s*[:=]\\s*)((?!bearer\\b)[^\\s,;}\\]"\']+)',
    caseSensitive: false,
  );

  /// 入口：整段 JSON、JSONL 每行 JSON、其余按纯文本逐行处理。
  static String redact(String input) {
    if (input.isEmpty) return input;
    final whole = _tryRedactJson(input);
    if (whole != null) return whole;
    if (!input.contains('\n')) return _redactText(input);
    return input.split('\n').map(_redactLine).join('\n');
  }

  static String _redactLine(String line) {
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      final parsed = _tryRedactJson(line);
      if (parsed != null) return parsed;
    }
    return _redactText(line);
  }

  static String? _tryRedactJson(String text) {
    final trimmed = text.trimLeft();
    if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) return null;
    try {
      final decoded = jsonDecode(text);
      return jsonEncode(_redactJsonValue(decoded));
    } catch (_) {
      return null;
    }
  }

  static dynamic _redactJsonValue(dynamic value, {String? key}) {
    // 敏感 key 的任何类型值都换成 JSON 字符串，保证输出仍是合法 JSON。
    if (_isSensitiveKey(key)) return _mask;
    if (value is Map) {
      return <String, dynamic>{
        for (final entry in value.entries)
          entry.key.toString():
              _redactJsonValue(entry.value, key: entry.key.toString()),
      };
    }
    if (value is List) {
      return value.map((item) => _redactJsonValue(item)).toList();
    }
    if (value is String) {
      // 构建哈希原样保留；ID 值只跳过 64-hex 掩码（避免 join key 被吃掉），
      // 但**仍要跑其他脱敏规则** —— 上游把 token 误塞进 request_id 时不能漏。
      if (_isBuildIdKey(key)) return value;
      return _redactText(value, preserveLongHex: _isIdKey(key));
    }
    return value;
  }

  static String _redactText(String input, {bool preserveLongHex = false}) {
    var out = input.replaceAllMapped(_bearer, (_) => 'Bearer $_mask');
    // 引号包裹的值整段替换（含空格/逗号），JSON 引号结构保持不变。
    out = out.replaceAllMapped(_kvDouble, (m) => '${m[1]}$_mask${m[3]}');
    out = out.replaceAllMapped(_kvSingle, (m) => '${m[1]}$_mask${m[3]}');
    out = out.replaceAllMapped(_kvBare, (m) => '${m[1]}$_mask');
    out = out.replaceAllMapped(_providerKey, (_) => _mask);
    // 裸 64 位十六进制按密钥处理，但「紧挨着 ID / 构建哈希赋值」的值必须
    // 保留 —— SOP 第一步就要靠 build_id 对齐当时实际运行的构建。
    // 判据必须锚定到赋值末尾：早期用 prefix.contains('hash') 会让
    // `hash check failed: <secret>` / `api_key_hash=<secret>` 整个漏出去。
    if (!preserveLongHex) {
      out = out.replaceAllMapped(_longHex, (m) {
        final from = m.start > 48 ? m.start - 48 : 0;
        final prefix = out.substring(from, m.start).toLowerCase();
        if (_protectedHexPrefix.hasMatch(prefix)) return m.group(0)!;
        return _mask;
      });
    }
    return out;
  }

  /// 按 UTF-16 code unit 裁剪，避免切在代理对中间。
  static String clip(String input, int max) {
    if (max <= 0 || input.length <= max) return input;
    var end = max;
    final last = input.codeUnitAt(end);
    final prev = input.codeUnitAt(end - 1);
    if (last >= 0xDC00 && last <= 0xDFFF && prev >= 0xD800 && prev <= 0xDBFF) {
      end -= 1;
    }
    return '${input.substring(0, end)}…';
  }
}

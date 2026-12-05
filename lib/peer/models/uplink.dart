import 'dart:convert';

/// 本机作为提供方 A 挂到上游主机的一条 uplink（`uplink_*` 帧的摘要对象）。
///
/// 主机是唯一真相源：`uplinks.json` 里存的字段与运行时状态（`online` /
/// `transport` / `active_turns`）一起通过 `uplink_list_resp`、
/// `uplink_status_changed` 和各写操作的响应下发。老主机可能少给字段，
/// 所以解析一律走容错默认值。
class Uplink {
  const Uplink({
    required this.id,
    required this.hostFingerprint,
    this.hostName = '',
    this.enabled = true,
    this.online = false,
    this.transport = 'offline',
    this.activeTurns = 0,
    this.mode = 'share',
    this.capabilities = const [],
    this.shareAllAgents = false,
    this.sharedAgents = const [],
    this.shareResume = true,
    this.shareSoul = false,
    this.archiveExternal = false,
    this.maxConcurrency = 0,
    this.localEndpoint,
    this.channelEndpoint,
    this.joinedAtMs,
  });

  final String id;
  final String hostFingerprint;
  final String hostName;
  final bool enabled;
  final bool online;

  /// `local` / `channel` / `offline`。
  final String transport;
  final int activeTurns;

  /// `share` / `managed`。
  final String mode;
  final List<String> capabilities;
  final bool shareAllAgents;
  final List<String> sharedAgents;
  final bool shareResume;
  final bool shareSoul;
  final bool archiveExternal;

  /// 0 表示跟随整机并发上限。
  final int maxConcurrency;
  final String? localEndpoint;
  final String? channelEndpoint;
  final int? joinedAtMs;

  static const shareMode = 'share';
  static const managedMode = 'managed';
  static const capAgents = 'agents';
  static const capManage = 'manage';

  factory Uplink.fromJson(Map<String, dynamic> json) => Uplink(
        id: _text(json['id']) ?? '',
        hostFingerprint: _text(json['host_fingerprint']) ?? '',
        hostName: _text(json['host_name']) ?? '',
        enabled: _bool(json['enabled'], fallback: true),
        online: _bool(json['online']),
        transport: _text(json['transport']) ?? 'offline',
        activeTurns: _int(json['active_turns']),
        mode: _text(json['mode']) ?? shareMode,
        capabilities: _strings(json['capabilities']),
        shareAllAgents: _bool(json['share_all_agents']),
        sharedAgents: _strings(json['shared_agents']),
        shareResume: _bool(json['share_resume'], fallback: true),
        shareSoul: _bool(json['share_soul']),
        archiveExternal: _bool(json['archive_external']),
        maxConcurrency: _int(json['max_concurrency']),
        localEndpoint: _text(json['local_endpoint']),
        channelEndpoint: _text(json['channel_endpoint']),
        joinedAtMs: _nullableInt(json['joined_at_ms']),
      );

  /// 无 id 且无指纹的条目无法被任何管理帧定位，直接丢掉。
  static Uplink? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final json = <String, dynamic>{
      for (final entry in raw.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
    final uplink = Uplink.fromJson(json);
    if (uplink.id.isEmpty && uplink.hostFingerprint.isEmpty) return null;
    return uplink;
  }

  static List<Uplink> listFromJson(Object? raw) {
    if (raw is! List) return const <Uplink>[];
    return <Uplink>[
      for (final item in raw)
        if (tryParse(item) case final uplink?) uplink,
    ];
  }

  static List<Uplink> listFromResponse(Map<String, dynamic>? response) =>
      listFromJson(response?['uplinks']);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'host_fingerprint': hostFingerprint,
        'host_name': hostName,
        'enabled': enabled,
        'online': online,
        'transport': transport,
        'active_turns': activeTurns,
        'mode': mode,
        'capabilities': capabilities,
        'share_all_agents': shareAllAgents,
        'shared_agents': sharedAgents,
        'share_resume': shareResume,
        'share_soul': shareSoul,
        'archive_external': archiveExternal,
        'max_concurrency': maxConcurrency,
        if (localEndpoint != null) 'local_endpoint': localEndpoint,
        if (channelEndpoint != null) 'channel_endpoint': channelEndpoint,
        if (joinedAtMs != null) 'joined_at_ms': joinedAtMs,
      };

  static const _unset = Object();

  Uplink copyWith({
    String? id,
    String? hostFingerprint,
    String? hostName,
    bool? enabled,
    bool? online,
    String? transport,
    int? activeTurns,
    String? mode,
    List<String>? capabilities,
    bool? shareAllAgents,
    List<String>? sharedAgents,
    bool? shareResume,
    bool? shareSoul,
    bool? archiveExternal,
    int? maxConcurrency,
    Object? localEndpoint = _unset,
    Object? channelEndpoint = _unset,
    Object? joinedAtMs = _unset,
  }) =>
      Uplink(
        id: id ?? this.id,
        hostFingerprint: hostFingerprint ?? this.hostFingerprint,
        hostName: hostName ?? this.hostName,
        enabled: enabled ?? this.enabled,
        online: online ?? this.online,
        transport: transport ?? this.transport,
        activeTurns: activeTurns ?? this.activeTurns,
        mode: mode ?? this.mode,
        capabilities: capabilities ?? this.capabilities,
        shareAllAgents: shareAllAgents ?? this.shareAllAgents,
        sharedAgents: sharedAgents ?? this.sharedAgents,
        shareResume: shareResume ?? this.shareResume,
        shareSoul: shareSoul ?? this.shareSoul,
        archiveExternal: archiveExternal ?? this.archiveExternal,
        maxConcurrency: maxConcurrency ?? this.maxConcurrency,
        localEndpoint: identical(localEndpoint, _unset)
            ? this.localEndpoint
            : localEndpoint as String?,
        channelEndpoint: identical(channelEndpoint, _unset)
            ? this.channelEndpoint
            : channelEndpoint as String?,
        joinedAtMs: identical(joinedAtMs, _unset)
            ? this.joinedAtMs
            : joinedAtMs as int?,
      );

  bool get isManaged => mode == managedMode;
  bool hasCapability(String cap) => capabilities.contains(cap);
  bool get canManage => hasCapability(capManage);

  /// 连接状态给页面用：局域网 / 隧道 / 离线。
  String get transportLabel => switch (transport) {
        'local' => '局域网',
        'channel' => '隧道',
        _ => '离线',
      };

  String get modeLabel => isManaged ? '全托管模式' : '仅共享 Agent';

  /// 指纹或 host_name 都没有时给列表一个可点击的兜底标题。
  String get displayName {
    if (hostName.trim().isNotEmpty) return hostName.trim();
    if (hostFingerprint.isNotEmpty) return hostFingerprint;
    return id;
  }

  bool exportsAgent(String agentId) =>
      shareAllAgents || sharedAgents.contains(agentId);

  @override
  String toString() => jsonEncode(toJson());
}

String? _text(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  return text.isEmpty ? null : text;
}

bool _bool(Object? value, {bool fallback = false}) =>
    value is bool ? value : fallback;

int _int(Object? value) => value is num ? value.toInt() : 0;

int? _nullableInt(Object? value) => value is num ? value.toInt() : null;

List<String> _strings(Object? value) {
  if (value is! List) return const <String>[];
  return List<String>.unmodifiable([
    for (final item in value)
      if (item is String && item.trim().isNotEmpty) item.trim(),
  ]);
}

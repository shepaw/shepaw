import 'dart:convert';
import 'dart:typed_data';

import '../../l10n/app_localizations.dart';

/// 配对设备连接状态
enum PeerConnectionState {
  disconnected,
  connecting,
  connected;

  String toJson() => name;

  static PeerConnectionState fromJson(String value) {
    return PeerConnectionState.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PeerConnectionState.disconnected,
    );
  }
}

extension PeerConnectionStateL10n on PeerConnectionState {
  /// 设备列表中的连接状态文案。
  String listStatusLabel(
    AppLocalizations l10n, {
    bool showE2eWhenConnected = false,
  }) {
    switch (this) {
      case PeerConnectionState.connected:
        return showE2eWhenConnected
            ? l10n.peerList_connectedE2e
            : l10n.peerList_connected;
      case PeerConnectionState.connecting:
        return l10n.peerChat_statusConnecting;
      case PeerConnectionState.disconnected:
        return l10n.peerList_disconnected;
    }
  }
}

/// 本机在这段配对关系中的角色
enum PeerPairingRole {
  /// 本机主动发起配对（扫描了对方的二维码）
  initiator,

  /// 本机被动接受配对（展示二维码、被对方扫描）
  responder;

  String toJson() => name;

  static PeerPairingRole? fromJson(String? value) {
    if (value == null) return null;
    for (final r in PeerPairingRole.values) {
      if (r.name == value) return r;
    }
    return null;
  }
}

/// 设备在主机名册里的身份：主机、工作节点、客户端。
class NodeRole {
  NodeRole._();

  static const host = 'host';
  static const worker = 'worker';
  static const client = 'client';
}

/// 设备形态：桌面、移动、服务器。
class DeviceForm {
  DeviceForm._();

  static const desktop = 'desktop';
  static const mobile = 'mobile';
  static const server = 'server';

  /// 本机形态，按平台给出。
  static String forPlatform(String platform) {
    switch (platform.toLowerCase()) {
      case 'android':
      case 'ios':
        return mobile;
      default:
        return desktop;
    }
  }
}

/// 工作节点向宿主方开放的能力位（设计 A.2 / B.3）。
///
/// 能力位由提供方的 `uplinks.json` 决定，经 `device.hello` /
/// `worker.agents` 同步给宿主方，再随设备名册下发给 App。
class NodeCapabilities {
  NodeCapabilities._();

  static const agents = 'agents';
  static const manage = 'manage';
  static const fsBrowse = 'fs_browse';
  static const engineControl = 'engine_control';
  static const cmdExec = 'cmd_exec';

  /// 老节点不上报 `capabilities` 时按「全托管」兜底：缺字段是老节点，
  /// 不是「没有任何权限」。主机自己始终拥有完整能力。
  static const legacyDefaults = <String>[
    agents,
    manage,
    fsBrowse,
    engineControl,
    cmdExec,
  ];
}

/// 宿主方对某工作节点的储物袋访问策略（设计 A.3）。
class WorkerPouchAccess {
  WorkerPouchAccess._();

  static const standard = 'standard';
  static const scoped = 'scoped';
  static const none = 'none';

  static const values = <String>[standard, scoped, none];

  /// 未知 / 缺省取值一律退回默认策略，避免把老帧当成「完全隔离」。
  static String normalize(Object? value) {
    if (value is String && values.contains(value.trim())) return value.trim();
    return standard;
  }
}

/// 已配对的远端 Shepaw 设备
class PairedPeer {
  /// 配对关系唯一 ID
  final String id;

  /// 对方设备名称
  final String deviceName;

  /// 对方设备 UUID
  final String deviceId;

  /// 对方 X25519 公钥 (32 bytes)
  final Uint8List publicKey;

  /// 公钥 SHA-256 指纹（前 16 位 hex）
  final String fingerprint;

  /// 对方的 Channel 端点 URL（用于外网 NAT 穿透，可选）
  final String? channelEndpoint;

  /// 对方上次已知的内网地址（ws://ip:port/peer/ws，可选）
  final String? localEndpoint;

  /// 配对时间（毫秒时间戳）
  final int pairedAt;

  /// 最后在线时间（毫秒时间戳）
  final int? lastSeen;

  /// 连接状态（运行时状态，不持久化）
  final PeerConnectionState state;

  /// 是否已屏蔽
  final bool isBlocked;

  /// 本机在这段配对中的角色（发起方 / 被连接方）。历史数据可能为 null。
  final PeerPairingRole? pairingRole;

  /// 配对信任分级（docs/storage_space_plan.md §4）：
  /// `owner`（自己的设备，开放存储空间/记忆交换/执行委托）|
  /// `friend`（他人的设备，预留；store.*/memory.* 一律拒绝并审计）。
  final String trustLevel;

  /// 对方在主机名册里的身份（`host` / `worker` / `client`），旧数据为 null。
  final String? nodeRole;

  /// 对方形态（`desktop` / `mobile` / `server`），旧数据为 null。
  final String? form;

  /// 对方平台（`macos`、`android`……），旧数据为 null。
  final String? platform;

  /// 工作节点开放给宿主方的能力位。空列表 + 工作节点/主机身份 = 老节点，
  /// 按 [NodeCapabilities.legacyDefaults] 兜底，而不是「没有权限」。
  final List<String> capabilities;

  /// 宿主方给这个工作节点的储物袋访问策略，只有主机侧配置有意义。
  final String pouchAccess;

  /// 提供方的主机形态（`"full"` / `"lite"`），旧数据为 null。
  final String? hostMode;

  PairedPeer({
    required this.id,
    required this.deviceName,
    required this.deviceId,
    required this.publicKey,
    required this.fingerprint,
    this.channelEndpoint,
    this.localEndpoint,
    required this.pairedAt,
    this.lastSeen,
    this.state = PeerConnectionState.disconnected,
    this.isBlocked = false,
    this.pairingRole,
    this.trustLevel = 'owner',
    this.nodeRole,
    this.form,
    this.platform,
    this.capabilities = const <String>[],
    this.pouchAccess = WorkerPouchAccess.standard,
    this.hostMode,
  });

  /// 身份，旧数据一律当作客户端。
  String get effectiveRole {
    switch (nodeRole) {
      case NodeRole.host:
      case NodeRole.worker:
      case NodeRole.client:
        return nodeRole!;
      default:
        return NodeRole.client;
    }
  }

  /// 能登录储物袋的主机。没记身份的旧数据里，只有本机扫码连上的那一方可能是主机。
  bool get isHost {
    if (nodeRole != null) return nodeRole == NodeRole.host;
    return pairingRole == PeerPairingRole.initiator;
  }

  /// 形态，旧数据按平台推断：工作节点是服务器，手机平台是移动端，其余是桌面。
  String get effectiveForm {
    switch (form) {
      case DeviceForm.desktop:
      case DeviceForm.mobile:
      case DeviceForm.server:
        return form!;
    }
    if (effectiveRole == NodeRole.worker) return DeviceForm.server;
    return DeviceForm.forPlatform(platform ?? '');
  }

  /// 获取首选连接端点（优先内网直连）
  String? get preferredEndpoint => localEndpoint ?? channelEndpoint;

  /// 是否有可用端点
  bool get hasEndpoint => channelEndpoint != null || localEndpoint != null;

  /// 实际生效的能力位。老节点（空 capabilities 的主机 / 工作节点）按全托管
  /// 兜底；手机等客户端没有上报能力位就是没有能力位。
  List<String> get effectiveCapabilities {
    if (capabilities.isNotEmpty) return capabilities;
    if (isHost || effectiveRole == NodeRole.worker) {
      return NodeCapabilities.legacyDefaults;
    }
    return const <String>[];
  }

  bool _hasCapability(String cap) => effectiveCapabilities.contains(cap);

  bool get canManageAgents => _hasCapability(NodeCapabilities.manage);
  bool get canBrowseFs => _hasCapability(NodeCapabilities.fsBrowse);
  bool get canControlEngine => _hasCapability(NodeCapabilities.engineControl);
  bool get canExecCmd => _hasCapability(NodeCapabilities.cmdExec);

  /// 本机主机，或开放了 `agents` 能力位的工作节点，都能跑 Agent。
  bool get canHostAgents => isHost || _hasCapability(NodeCapabilities.agents);

  /// 角色短标签（用于会话列表/标题栏小徽标）。
  String? pairingRoleShortLabel(AppLocalizations l10n) {
    switch (pairingRole) {
      case PeerPairingRole.initiator:
        return l10n.peerRole_initiatorShort;
      case PeerPairingRole.responder:
        return l10n.peerRole_responderShort;
      case null:
        return null;
    }
  }

  /// 角色完整描述（用于设备详情页）。
  String? pairingRoleDescription(AppLocalizations l10n) {
    switch (pairingRole) {
      case PeerPairingRole.initiator:
        return l10n.peerRole_initiatorDesc;
      case PeerPairingRole.responder:
        return l10n.peerRole_responderDesc;
      case null:
        return null;
    }
  }

  /// 从 JSON（数据库行）创建
  factory PairedPeer.fromJson(Map<String, dynamic> json) {
    return PairedPeer(
      id: json['id'] as String,
      deviceName: json['device_name'] as String,
      deviceId: json['device_id'] as String,
      publicKey: Uint8List.fromList(
        (jsonDecode(json['public_key'] as String) as List).cast<int>(),
      ),
      fingerprint: json['fingerprint'] as String,
      channelEndpoint: json['channel_endpoint'] as String?,
      localEndpoint: json['local_endpoint'] as String?,
      pairedAt: json['paired_at'] as int,
      lastSeen: json['last_seen'] as int?,
      state: PeerConnectionState.disconnected, // 运行时状态，不从 DB 恢复
      isBlocked: (json['is_blocked'] as int? ?? 0) == 1,
      pairingRole: PeerPairingRole.fromJson(json['pairing_role'] as String?),
      trustLevel: json['trust_level'] as String? ?? 'owner',
      nodeRole: _nonEmpty(json['role']),
      form: _nonEmpty(json['form']),
      platform: _nonEmpty(json['platform']),
      capabilities: _stringList(json['capabilities']),
      pouchAccess: WorkerPouchAccess.normalize(json['pouch_access']),
      hostMode: _hostMode(json['host_mode']),
    );
  }

  /// 转换为 JSON（用于数据库存储 / 名单帧）
  ///
  /// 设备级 SQLite 表已有 capabilities / pouch_access / host_mode 三列
  /// （旧库由 ALTER TABLE 补上），只在值非默认时追加这三个键，老数据照旧
  /// 能 `INSERT OR REPLACE`；能力位沿用 `public_key` 的写法存 JSON 字符串，
  /// [fromJson] 同时接受数组（线上名册帧）和字符串（本地行）。
  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{
      'id': id,
      'device_name': deviceName,
      'device_id': deviceId,
      'public_key': jsonEncode(publicKey.toList()),
      'fingerprint': fingerprint,
      'channel_endpoint': channelEndpoint,
      'local_endpoint': localEndpoint,
      'paired_at': pairedAt,
      'last_seen': lastSeen,
      'is_blocked': isBlocked ? 1 : 0,
      'pairing_role': pairingRole?.toJson(),
      'trust_level': trustLevel,
      'role': nodeRole,
      'form': form,
      'platform': platform,
    };
    if (capabilities.isNotEmpty) {
      json['capabilities'] = jsonEncode(capabilities);
    }
    if (pouchAccess != WorkerPouchAccess.standard) {
      json['pouch_access'] = pouchAccess;
    }
    final mode = hostMode;
    if (mode != null && mode.isNotEmpty) {
      json['host_mode'] = mode;
    }
    return json;
  }

  /// 复制并修改部分字段
  PairedPeer copyWith({
    String? id,
    String? deviceName,
    String? deviceId,
    Uint8List? publicKey,
    String? fingerprint,
    String? channelEndpoint,
    bool clearChannelEndpoint = false,
    String? localEndpoint,
    int? pairedAt,
    int? lastSeen,
    PeerConnectionState? state,
    bool? isBlocked,
    PeerPairingRole? pairingRole,
    String? trustLevel,
    String? nodeRole,
    String? form,
    String? platform,
    List<String>? capabilities,
    String? pouchAccess,
    String? hostMode,
  }) {
    return PairedPeer(
      id: id ?? this.id,
      deviceName: deviceName ?? this.deviceName,
      deviceId: deviceId ?? this.deviceId,
      publicKey: publicKey ?? this.publicKey,
      fingerprint: fingerprint ?? this.fingerprint,
      channelEndpoint: clearChannelEndpoint
          ? null
          : (channelEndpoint ?? this.channelEndpoint),
      localEndpoint: localEndpoint ?? this.localEndpoint,
      pairedAt: pairedAt ?? this.pairedAt,
      lastSeen: lastSeen ?? this.lastSeen,
      state: state ?? this.state,
      isBlocked: isBlocked ?? this.isBlocked,
      pairingRole: pairingRole ?? this.pairingRole,
      trustLevel: trustLevel ?? this.trustLevel,
      nodeRole: nodeRole ?? this.nodeRole,
      form: form ?? this.form,
      platform: platform ?? this.platform,
      capabilities: capabilities ?? this.capabilities,
      pouchAccess: pouchAccess ?? this.pouchAccess,
      hostMode: _hostMode(hostMode) ?? this.hostMode,
    );
  }

  @override
  String toString() => 'PairedPeer($deviceName, fp=$fingerprint)';
}

String? _nonEmpty(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  return text.isEmpty ? null : text;
}

/// 主机形态只有 full / lite 两种，空串和未知值都当作老节点没上报。
String? _hostMode(Object? value) {
  final text = _nonEmpty(value);
  return text == 'full' || text == 'lite' ? text : null;
}

/// 名册帧给的是数组，本地 SQLite 行存的是 JSON 字符串；两种都要读得回来，
/// 脏数据（非字符串元素、坏 JSON、其它类型）一律当成「没有上报能力位」。
List<String> _stringList(Object? value) {
  if (value is List) {
    return <String>[
      for (final item in value)
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
  }
  if (value is String && value.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is List) return _stringList(decoded);
    } catch (_) {
      // 坏字符串不作为能力位，交给老节点兜底逻辑。
    }
  }
  return const <String>[];
}

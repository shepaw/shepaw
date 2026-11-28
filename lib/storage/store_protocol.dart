/// store.* 帧模型、路径规范化与 ACL 判定（docs/storage_protocol_spec.md v1）。
///
/// 本文件为纯逻辑：不含文件系统与网络，所有判定可单测（含攻击 fixture）。
library;

import 'dart:convert';

import 'pouch_scope.dart';

export 'pouch_types.dart';

/// 协议版本。v4 统一收口为 `type = "pouch", v = 4`（RFC §6.4）。
const int kStoreProtocolVersion = 4;
const int kPouchProtocolVersionV4 = 4;

/// peer 层控制帧路由 type / 协议命名空间。
const String kStoreControlType = 'pouch';

/// 袋子 URI 前缀。
const String kPouchUriPrefix = 'pouch://';

/// 是不是袋子地址。
bool isPouchUri(String uri) => uri.startsWith(kPouchUriPrefix);

/// 正文里是否出现袋子地址。
bool containsPouchUri(String text) => text.contains(kPouchUriPrefix);

/// 去掉 `pouch://`。不是袋子地址时返回 null。
String? stripPouchUriPrefix(String uri) {
  if (!isPouchUri(uri)) return null;
  return uri.substring(kPouchUriPrefix.length);
}

/// 远端读传输参数（spec §2.3：`encoding=bin` 可选，旧对端回退 JSON/base64）。
class StoreTransfer {
  StoreTransfer._();

  /// `read` / `versions.read` 请求字段：正文走 Noise 明文二进制帧，不经 JSON base64。
  static const encodingBin = 'bin';

  /// JSON/base64 兼容块（旧对端 / 未声明 encoding）。
  static const jsonChunk = 64 * 1024;

  /// 二进制读块。外层 envelope 上限 4MiB，256KiB 留足 Noise/JSON 封装余量。
  static const binaryChunk = 256 * 1024;

  /// 滑动窗口：同时在飞的 `read` 数（req_id 多路复用）。
  static const pipelineWindow = 8;
}

/// store.* 操作（spec §2）。
class StoreOp {
  StoreOp._();

  static const list = 'list';
  static const meta = 'meta';
  static const read = 'read';

  /// 按 id 前缀列 scope（v3 袋子；没有单个 scope 可指）。
  static const scopes = 'scopes';
  static const writeBegin = 'write.begin';
  static const writeChunk = 'write.chunk';

  /// 撤掉一次中途失败的在途上传，立刻归还主机的写入槽位（v3 帧层）。
  /// 老主机不认这个 op 会回 bad_op，调用方按尽力而为处理。
  static const writeAbort = 'write.abort';
  static const commit = 'commit';
  static const delete = 'delete';
  static const recycleList = 'recycle.list';
  static const recycleRestore = 'recycle.restore';
  static const recycleEmpty = 'recycle.empty';
  static const stats = 'stats';

  // 换机导入授权（v2，spec §5）
  static const importRequest = 'import.request';
  static const importPending = 'import.pending';
  static const importGrant = 'import.grant';
  static const importGrants = 'import.grants';
  static const importReject = 'import.reject';

  // 变更游标对账（v3，spec §6）
  static const syncHello = 'sync.hello';
  // master 迁移与指针（v4，方案 §6.5）
  static const syncCursors = 'sync.cursors';
  static const masterPointer = 'master.pointer';
  static const masterPointerQuery = 'master.pointer.query';
  static const masterMigrate = 'master.migrate';

  // v4.2 版本化与血缘（spec §1.5）
  static const versionsList = 'versions.list';
  static const versionsRead = 'versions.read';
  static const manifest = 'manifest';
  // v4.2 交接与产物状态机（spec §2.9）
  static const handoffCreate = 'handoff.create';
  static const handoffAck = 'handoff.ack';
  static const artifactState = 'artifact.state';

  // v4.3 空间属性模型（Step 2）
  static const spaceList = 'space.list';
  static const spaceDeclare = 'space.declare';

  // v4.3 M5 App 通道（search / events.list）
  static const search = 'search';
  static const eventsList = 'events.list';

  /// 出站分享目录宣布（无 req_id 通知帧）：本机分享给对端的 space/path 白名单。
  static const shareAnnounce = 'share.announce';

  static const result = 'result';
  static const error = 'error';
}

/// Pouch v4 协议帧操作名（严格对齐 Rust `crates/pouch/src/v4/protocol.rs`）。
class PouchV4Op {
  PouchV4Op._();

  // Scope
  static const scopesList = 'scopes.list';

  // Entry
  static const entryList = 'entry.list';
  static const entryMeta = 'entry.meta';
  static const entryRead = 'entry.read';
  static const entryDelete = 'entry.delete';

  // Upload (流式上传 + 事务化多文件提交)
  static const uploadBegin = 'upload.begin';
  static const uploadChunk = 'upload.chunk';
  static const uploadStatus = 'upload.status';
  static const uploadAbort = 'upload.abort';
  static const uploadCommit = 'upload.commit';

  // Record (统一内置集合原语)
  static const recordPut = 'record.put';
  static const recordGet = 'record.get';
  static const recordQuery = 'record.query';
  static const recordDelete = 'record.delete';

  // Sync & Recall
  static const changesPull = 'changes.pull';
  static const recallSearch = 'recall.search';

  // Reply
  static const result = 'result';
  static const error = 'error';
}

/// 错误码（spec §1）。
class StoreError {
  StoreError._();

  static const unsupportedVersion = 'unsupported_version';
  static const untrusted = 'untrusted';
  static const notPaired = 'not_paired';
  static const aclDenied = 'acl_denied';
  static const badPath = 'bad_path';
  static const badOp = 'bad_op';
  static const hashMismatch = 'hash_mismatch';
  static const notFound = 'not_found';
  static const ambiguousRef = 'ambiguous_ref';
  static const badUri = 'bad_uri';
  static const quotaExceeded = 'quota_exceeded';
  static const stateConflict = 'state_conflict';
  static const stagingState = 'staging_state';
  static const masterOffline = 'master_offline';
  static const notMaster = 'not_master';
  static const internal = 'internal';

  // ── v3 袋子协议（G4）──
  static const badScope = 'bad_scope';

  /// 地址里的袋子 id 不是当前这只袋子。
  static const crossPouchDenied = 'cross_pouch_denied';

  /// 帧里的 pouch_id 和主机的袋子不一致。
  static const pouchMismatch = 'pouch_mismatch';

  /// 读–改–写带的版本号已经过期（`expected_version` 不是当前版本）。
  static const versionConflict = 'version_conflict';
}

/// 目录分区（spec §0 / docs/CLIENT_PROFILES.md）。
class StoreSpace {
  StoreSpace._();

  /// 跨 owner 共享工作区（owner 可跨 device 读写）。
  static const workspaces = 'workspaces';

  /// Agent/群运行时镜像与 channel 附件/产物（默认 private）。
  static const runtime = 'runtime';
  static const files = 'files';
  static const public_ = 'public';
  static const backups = 'backups';

  /// Legacy：旧产物区（只读兼容；新写入走 [runtime]）。
  static const artifacts = 'artifacts';

  /// Legacy：旧私有附件区（只读兼容）。
  static const attachments = 'attachments';

  /// Legacy chat uploads under `files/chat/<sha256>`（旧 URI 兼容）。
  static const chatAttachmentPrefix = 'chat';

  /// 玉简：用户待办（专属 UI，不进「文件」浏览）。
  /// 落盘：`slips/<device>/<id>.json`，跨设备随储物袋镜像。
  static const slips = 'slips';

  /// 指令集：可复用任务指令（专属 UI，不进「文件」浏览）。
  static const instructions = 'instructions';

  /// Agent 认知权威空间（soul + 结构化记忆）：
  /// `cognition/<agentId>/soul.md`、`…/entries/*.json`、`…/peers/<peerId>/…`。
  static const cognition = 'cognition';

  /// Legacy：旧认知空间名（只读兼容；新写入走 [cognition]）。
  static const memory = 'memory';

  /// 应用自己的库。不挂在宿主指纹下，URI 固定为 `pouch://app/...`。
  static const app = 'app';

  /// [app] 分区的设备段。不是 Noise 指纹，换宿主后地址不变。
  static const appDevice = 'shepaw';

  /// 大家共用的 MCP、规则、技能、指令。用户可见，归在「智能体」。
  ///
  /// 分区根上是共用的一份。某个智能体自己的一份不在这里，而在
  /// `agent:<id>/[agentToolsDir]/` 下，子目录与这里同名。
  ///
  /// - [toolsMcpDir]`/<name>/` 共用的 MCP
  /// - [toolsRulesDir]`/<name>/` 共用的规则
  /// - [toolsSkillsDir]`/<name>/SKILL.md` 共用的技能
  /// - [toolsInstructionsDir]/ 共用的指令文件。指令集记录本身在
  ///   `instruction:<id>` scope，不在这个目录里。
  static const tools = 'tools';

  static const toolsMcpDir = 'mcp';
  static const toolsRulesDir = 'rules';
  static const toolsSkillsDir = 'skills';
  static const toolsInstructionsDir = 'instructions';

  /// 旧位置 `tools/agents/<id>/`。新写入走 [agentToolsDir]。
  static const toolsAgentsDir = 'agents';

  /// 智能体专属目录里的工具子目录：`agent:<id>/tools/`。
  static const agentToolsDir = 'tools';

  /// 共用分区根上的目录，浏览时按这个顺序理解。
  static const toolsTopDirs = <String>[
    toolsMcpDir,
    toolsRulesDir,
    toolsSkillsDir,
    toolsInstructionsDir,
  ];

  /// `agent:<id>/tools/<mcp|rules|skills|instructions>` 里的相对路径。
  static String agentToolsRel(String kind) => '$agentToolsDir/$kind';

  /// 系统技能在 [tools] 分区内的相对路径（App 级技能）。
  static const systemSkillRelPath = 'skills/shepaw-system/SKILL.md';

  /// 同步/导出枚举：新内置 + legacy（旧树仍需镜像）。
  static const all = <String>[
    workspaces,
    runtime,
    files,
    slips,
    instructions,
    public_,
    backups,
    cognition,
    memory, // legacy
    artifacts,
    attachments,
    tools,
    app,
  ];

  /// 浏览「我的」：用户文件面。玉简 / 指令集走专属入口，不进普通文件夹列表。
  /// `public` 与 `files` 对 owner 同权，已无独立「公开这个文件夹」产品入口，
  /// 故不再展示；协议 / CLI / 「最近」仍识别该分区。
  static const userBrowserSpaces = <String>[
    files,
  ];

  /// 专属 UI 分区：有独立列表页，不能再当普通文件夹出现在「我的」。
  static const dedicatedUserSpaces = <String>{
    slips,
    instructions,
  };

  /// 协议保留、分区列表隐藏。`public` 不再单独展示。
  /// `artifacts` 是旧产物区，新文件在 runtime/…/artifacts/，不再给入口。
  static const hiddenUserBrowserSpaces = <String>{
    public_,
    artifacts,
  };

  /// 浏览「智能体」：工作区 / 运行时 / 认知 / 工具。
  static const agentBrowserSpaces = <String>[
    workspaces,
    runtime,
    cognition,
    tools,
  ];

  /// 「最近」收录的分区：浏览面 + 玉简/指令集 + 仍可能有存量的 public / 旧产物。
  static const recentSpaces = <String>[
    files,
    slips,
    instructions,
    public_,
    artifacts,
    ...agentBrowserSpaces,
  ];

  /// 兼容别名：等同 [userBrowserSpaces]。
  static const defaultBrowserSpaces = userBrowserSpaces;

  /// 兼容别名：等同 [agentBrowserSpaces]。
  static const advancedBrowserSpaces = agentBrowserSpaces;

  /// Browser 全量：我的 + 智能体（不含 backups 密文、legacy memory）。
  static const browserSpaces = <String>[
    ...userBrowserSpaces,
    ...agentBrowserSpaces,
  ];

  /// [allowed] 中「我的」分区，保持 [userBrowserSpaces] 顺序；
  /// 未归类的自定义空间跟在后面，避免 `space.declare` 后找不到。
  static List<String> userVisibleSpaces(Iterable<String> allowed) {
    final set = allowed.toSet();
    final out = <String>[
      for (final s in userBrowserSpaces)
        if (set.contains(s)) s,
    ];
    for (final s in allowed) {
      if (dedicatedUserSpaces.contains(s) ||
          hiddenUserBrowserSpaces.contains(s)) {
        continue;
      }
      if (!userBrowserSpaces.contains(s) &&
          !agentBrowserSpaces.contains(s) &&
          !out.contains(s)) {
        out.add(s);
      }
    }
    return out;
  }

  /// [allowed] 中「智能体」分区，保持 [agentBrowserSpaces] 顺序。
  static List<String> agentVisibleSpaces(Iterable<String> allowed) {
    final set = allowed.toSet();
    return [
      for (final s in agentBrowserSpaces)
        if (set.contains(s)) s,
    ];
  }

  /// 兼容别名：等同 [userVisibleSpaces]。
  static List<String> defaultVisibleSpaces(Iterable<String> allowed) =>
      userVisibleSpaces(allowed);

  /// 兼容别名：等同 [agentVisibleSpaces]。
  static List<String> advancedVisibleSpaces(Iterable<String> allowed) =>
      agentVisibleSpaces(allowed);

  /// Owner 端默认可跨端读的分区（不含 private 的 runtime / cognition）。
  static const sharedReadable = <String>[
    workspaces,
    files,
    slips,
    instructions,
    public_,
    artifacts,
    tools,
  ];

  /// Owner 默认可跨 device **写** 的分区。
  ///
  /// - `workspaces`：群工作区的属主目录。
  /// - `slips`：玉简权威在主机，客户端直接写主机的 `slips/<主机指纹>/`，
  ///   本地只留读缓存（见 docs/jade_slip_host_authority_decision.md）。
  ///
  /// 进入这张清单 = 任一 owner 设备可写任一 owner 设备的 `<device>/<space>/`
  /// 树（ACL 写分支与 `StoreService._writeDeviceId` 共用这一份判断）。
  static const ownerCrossWritable = <String>[workspaces, slips];

  static bool isValid(String s) => all.contains(s);

  /// 认知读写应使用的权威 space（新写入一律 cognition）。
  static String get cognitionCanonical => cognition;

  /// 认知相关 space（权威 + legacy），用于兼容读。
  static const cognitionAliases = <String>[cognition, memory];

  static bool isCognitionSpace(String s) => s == cognition || s == memory;

  static bool isOwnerCrossWritable(String s) => ownerCrossWritable.contains(s);

  /// 自定义空间语法：`^[a-z][a-z0-9-]{0,31}$`（与 Rust space.declare 一致）。
  static bool isValidSyntax(String s) =>
      s.length >= 1 &&
      s.length <= 32 &&
      RegExp(r'^[a-z][a-z0-9-]*$').hasMatch(s);

  /// 系统保留名（不可 `space.declare`）：内置分区 + 点目录机制名。
  static const reservedDeclareNames = <String>{
    'system',
    'recycle',
    'versions',
    'staging',
    'nexuspouch',
    tools,
  };

  static bool isReservedDeclareName(String name) =>
      all.contains(name) || reservedDeclareNames.contains(name);

  /// 内置空间可见性：`true`=shared，`false`=private，`null`=未知。
  static bool? visibilityOf(String space) => _builtinVisibility(space);

  /// Agent 产物占用计入软配额的分区（runtime 为主，legacy 兼容）。
  static const agentQuotaSpaces = <String>{
    runtime,
    artifacts,
    attachments,
    cognition,
  };

  static List<SpaceProfile> get builtinProfiles => [
        SpaceProfile.builtin(workspaces, visibility: 'shared'),
        SpaceProfile.builtin(runtime, visibility: 'private'),
        SpaceProfile.builtin(files, visibility: 'shared'),
        SpaceProfile.builtin(slips, visibility: 'shared'),
        SpaceProfile.builtin(instructions, visibility: 'shared'),
        SpaceProfile.builtin(public_, visibility: 'shared'),
        SpaceProfile.builtin(backups,
            visibility: 'private', encryption: 'client', retention: 'gfs'),
        SpaceProfile.builtin(cognition, visibility: 'private'),
        SpaceProfile.builtin(memory, visibility: 'private'),
        SpaceProfile.builtin(artifacts, visibility: 'shared'),
        SpaceProfile.builtin(attachments,
            visibility: 'private', encryption: 'client'),
        SpaceProfile.builtin(tools, visibility: 'shared'),
        SpaceProfile.builtin(app, visibility: 'private'),
      ];
}

/// 空间属性（spec §0.5；`space.list` / `space.declare`）。
class SpaceProfile {
  SpaceProfile({
    required this.name,
    required this.visibility,
    this.encryption = 'none',
    this.retention = 'none',
    this.importGrant = 'allowed',
    this.builtin = false,
  });

  factory SpaceProfile.builtin(
    String name, {
    required String visibility,
    String encryption = 'none',
    String retention = 'none',
    String importGrant = 'allowed',
  }) =>
      SpaceProfile(
        name: name,
        visibility: visibility,
        encryption: encryption,
        retention: retention,
        importGrant: importGrant,
        builtin: true,
      );

  final String name;
  final String visibility;
  final String encryption;
  final String retention;
  final String importGrant;
  final bool builtin;

  bool get isShared => visibility == 'shared';

  Map<String, dynamic> toJson() => <String, dynamic>{
        'name': name,
        'visibility': visibility,
        'encryption': encryption,
        'retention': retention,
        'import_grant': importGrant,
        'builtin': builtin,
      };

  factory SpaceProfile.fromJson(Map<String, dynamic> json) => SpaceProfile(
        name: json['name'] as String? ?? '',
        visibility: json['visibility'] as String? ?? 'private',
        encryption: json['encryption'] as String? ?? 'none',
        retention: json['retention'] as String? ?? 'none',
        importGrant: json['import_grant'] as String? ?? 'allowed',
        builtin: json['builtin'] == true,
      );
}

/// 一帧 store.* 消息。
class StoreFrame {
  StoreFrame({required this.op, required this.payload, this.reqId, this.v = 1});

  final String op;
  final String? reqId;
  final int v;

  /// op 特有字段（不含 type/ns/op/v/req_id）。
  final Map<String, dynamic> payload;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'type': kStoreControlType,
        'ns': kStoreControlType,
        'op': op,
        'v': v,
        if (reqId != null) 'req_id': reqId,
        ...payload,
      };

  static StoreFrame? tryParse(Map<String, dynamic> json) {
    if (json['ns'] != kStoreControlType) return null;
    final op = json['op'];
    if (op is! String) throw const FormatException('store frame missing op');
    final payload = Map<String, dynamic>.of(json)
      ..remove('type')
      ..remove('ns')
      ..remove('op')
      ..remove('v')
      ..remove('req_id');
    return StoreFrame(
      op: op,
      reqId: json['req_id'] as String?,
      v: json['v'] as int? ?? 0,
      payload: payload,
    );
  }

  bool get versionSupported => v >= 1 && v <= kStoreProtocolVersion;

  String? get space => payload['space'] as String?;
  String? get device => payload['device'] as String?;
  String? get path => payload['path'] as String?;

  @override
  String toString() => 'StoreFrame($op req=$reqId)';
}

/// 成功响应帧。
StoreFrame storeResult(String? reqId, Map<String, dynamic> data) => StoreFrame(
    op: StoreOp.result, reqId: reqId, payload: <String, dynamic>{'data': data});

/// 失败响应帧。
StoreFrame storeError(String? reqId, String code, [String? message]) =>
    StoreFrame(op: StoreOp.error, reqId: reqId, payload: <String, dynamic>{
      'code': code,
      if (message != null) 'message': message,
    });

// ─────────────────────────────────────────────────────────────────────────────
// 路径规范化（spec §4）
// ─────────────────────────────────────────────────────────────────────────────

class BadPathException implements Exception {
  BadPathException(this.reason);
  final String reason;
  @override
  String toString() => 'BadPathException: $reason';
}

/// 规范化 store 相对路径：统一分隔符、去冗余段、拒绝危险形态。
/// 返回规范化后的相对路径（不含首尾 `/`）；非法时抛 [BadPathException]。
String normalizeStorePath(String raw) {
  if (raw.isEmpty) throw BadPathException('empty path');
  if (raw.contains('\x00')) throw BadPathException('NUL in path');
  if (raw.startsWith('/') || raw.startsWith('~') || raw.startsWith('\\')) {
    throw BadPathException('absolute path');
  }
  // Windows 盘符 / UNC（含 `\\?\` 扩展路径与 `//server/...`）
  if (RegExp(r'^[a-zA-Z]:[\\/]?').hasMatch(raw) ||
      raw.startsWith('\\\\') ||
      raw.startsWith('//')) {
    throw BadPathException('drive/unc path');
  }
  final segments = raw.replaceAll('\\', '/').split('/');
  final out = <String>[];
  for (final seg in segments) {
    if (seg.isEmpty || seg == '.') continue;
    if (seg == '..') throw BadPathException('path traversal');
    if (seg.startsWith('.')) throw BadPathException('dot segment: $seg');
    out.add(seg);
  }
  if (out.isEmpty) throw BadPathException('resolves to empty');
  return out.join('/');
}

/// device_id 形态校验（16 hex，Noise 公钥哈希）。
bool isValidDeviceId(String? device) =>
    device != null && RegExp(r'^[0-9a-f]{16}$').hasMatch(device);

/// Hub 转发袋子帧时盖上的请求者。直连对端自报的字段不采用。
class StoreCaller {
  const StoreCaller({required this.deviceId, required this.trustLevel});

  final String deviceId;
  final String trustLevel;
}

class KnownRelayPeer {
  const KnownRelayPeer({
    required this.id,
    required this.fingerprint,
    required this.trustLevel,
  });

  final String id;
  final String fingerprint;
  final String trustLevel;
}

/// 连接方是自己的 Hub（owner）时，用帧上的 `from_device` / `from_peer_id` 做 ACL。
/// 这两个字段由 Hub 写入，并会删掉请求方自带的副本。
/// 能对上本地配对记录时用那台设备的信任级；对不上则按 friend，不升成 owner。
StoreCaller callerForStoreFrame({
  required String connectedPeerId,
  required String connectedFingerprint,
  required String connectedTrust,
  String? fromDevice,
  String? fromPeerId,
  KnownRelayPeer? knownOrigin,
}) {
  final fallback = StoreCaller(
    deviceId: connectedFingerprint,
    trustLevel: connectedTrust,
  );
  if (connectedTrust != TrustLevel.owner) return fallback;
  final device = fromDevice?.trim().toLowerCase() ?? '';
  final originPeer = fromPeerId?.trim() ?? '';
  if (!isValidDeviceId(device) || originPeer.isEmpty) return fallback;
  if (originPeer == connectedPeerId) return fallback;
  if (device == connectedFingerprint.toLowerCase()) return fallback;
  if (knownOrigin != null) {
    if (knownOrigin.id != originPeer ||
        knownOrigin.fingerprint.toLowerCase() != device) {
      return fallback;
    }
    return StoreCaller(
      deviceId: knownOrigin.fingerprint,
      trustLevel: knownOrigin.trustLevel,
    );
  }
  return StoreCaller(deviceId: device, trustLevel: TrustLevel.friend);
}

/// [app] 分区在帧里用的 device：不是 Noise 指纹，换宿主后不变。只和
/// [StoreSpace.app] 一起用；地址里不带设备段，所以只出现在 `store.*` 帧。
bool isPouchAppDevice(String? device) => device == StoreSpace.appDevice;

bool isAddressableStoreDevice(String? device, String? space) =>
    isValidDeviceId(device) ||
    (space == StoreSpace.app && isPouchAppDevice(device));

/// 内容哈希形态（64 hex）。
bool isValidContentSha256(String? sha) =>
    sha != null && RegExp(r'^[0-9a-f]{64}$').hasMatch(sha);

// ─────────────────────────────────────────────────────────────────────────────
// store URI 与版本引用（spec §1.5，v4.2）
// ─────────────────────────────────────────────────────────────────────────────

enum StoreUriRefKind { latest, hash, seq }

/// `pouch://<space>/<path>@<ref>` 的版本引用段。
class StoreUriRef {
  const StoreUriRef.latest()
      : kind = StoreUriRefKind.latest,
        value = null;
  const StoreUriRef.hash(String this.value) : kind = StoreUriRefKind.hash;
  const StoreUriRef.seq(int value)
      : value = value,
        kind = StoreUriRefKind.seq;

  final StoreUriRefKind kind;
  final Object? value;

  bool get isLatest => kind == StoreUriRefKind.latest;

  @override
  String toString() => switch (kind) {
        StoreUriRefKind.latest => '',
        StoreUriRefKind.hash => '@$value',
        StoreUriRefKind.seq => '@v$value',
      };
}

/// 解析 pouch:// URI（含可选 `@ref` / `?ref=`），返回 space/path/ref。
///
/// 地址不带设备段（docs/pouch_uri_no_device_decision.md）：
/// `pouch://<space>/<path>`。设备只在 `store.*` 帧里传，不进地址，
/// 读写时按「当前这只袋子」的宿主 device 解析（[HostPouchTarget] 语义）。
/// 畸形引用 → [FormatException](bad_uri)；点段/穿越 → [BadPathException]。
///
/// [allowEmptyPath] 为 true 时允许分区根 `pouch://<space>`（浏览/list）；
/// 读文件仍应保持默认（必须带 path）。
({String space, String path, StoreUriRef ref}) parseStoreUri(String raw,
    {bool allowEmptyPath = false}) {
  final withoutQuery = raw.split('?').first;
  final stripped = stripPouchUriPrefix(withoutQuery);
  final rest = stripped ?? raw;
  final segments = rest.split('/').where((s) => s.isNotEmpty).toList();
  if (segments.isEmpty || (!allowEmptyPath && segments.length < 2)) {
    throw FormatException(allowEmptyPath
        ? 'bad_uri: missing space'
        : 'bad_uri: missing space/path');
  }
  final space = segments[0];
  // 主机 v2 的地址第一段是袋子 id（`pouch://<pouch_id>/<scope>/<path>`），
  // 不是 space。别把它当分区名去拼本地路径，交给 [PouchV2Uri]。
  if (looksLikePouchId(space) && segments.length >= 2) {
    throw const FormatException('bad_uri: pouch v2 uri, use PouchV2Uri');
  }
  // 自定义空间：语法合法即可（属性/ACL 由服务端 space registry 裁定）。
  if (!StoreSpace.isValidSyntax(space)) {
    throw FormatException('bad_uri: unknown space $space');
  }
  // Markdown / Uri.tryParse 常把非 ASCII 路径编成 %XX；磁盘上是 UTF-8 文件名。
  var rel = segments.sublist(1).map(_decodeStoreUriSegment).join('/');

  // 点前缀段保留（.staging/.recycle/.versions/.nexuspouch 系统目录）。
  for (final seg in rel.split('/')) {
    if (seg.isEmpty) continue;
    if (seg.startsWith('.')) throw BadPathException('dot segment: $seg');
    if (seg == '..') throw BadPathException('path traversal');
  }

  var ref = const StoreUriRef.latest();
  final at = rel.lastIndexOf('@');
  if (at >= 0) {
    final suffix = rel.substring(at + 1);
    final parsed = _parseRefToken(suffix);
    if (parsed != null) {
      rel = rel.substring(0, at);
      ref = parsed;
    } else if (_looksLikeRefAttempt(suffix)) {
      throw FormatException('bad_uri: invalid version ref @$suffix');
    }
  }
  if (ref.isLatest) {
    final query = raw.contains('?') ? raw.substring(raw.indexOf('?') + 1) : '';
    final refParam = query
        .split('&')
        .firstWhere((kv) => kv.startsWith('ref='), orElse: () => '');
    if (refParam.isNotEmpty) {
      final v = refParam.substring(4);
      ref = _parseRefToken(v) ??
          (throw FormatException('bad_uri: invalid ref $v'));
    }
  }
  return (space: space, path: rel, ref: ref);
}

/// 袋子 id 的字面形状（UUID，或 16 位以上的 hex）。
bool looksLikePouchId(String value) {
  final uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  return uuid.hasMatch(value) || RegExp(r'^[0-9a-fA-F]{16,}$').hasMatch(value);
}

/// Decode one path segment; leave alone if not valid percent-encoding.
String _decodeStoreUriSegment(String segment) {
  try {
    return Uri.decodeComponent(segment);
  } catch (_) {
    return segment;
  }
}

StoreUriRef? parseStoreVersionRef(String s) {
  if (s.startsWith('@')) s = s.substring(1);
  if (s.startsWith('?ref=')) s = s.substring(5);
  return _parseRefToken(s);
}

StoreUriRef? _parseRefToken(String s) {
  if (s.length >= 16 && RegExp(r'^[0-9a-fA-F]{16,}$').hasMatch(s)) {
    return StoreUriRef.hash(s.toLowerCase());
  }
  if (s.startsWith('v')) {
    final n = int.tryParse(s.substring(1));
    if (n != null && n >= 1) return StoreUriRef.seq(n);
  }
  return null;
}

bool _looksLikeRefAttempt(String s) =>
    s.startsWith('v') ||
    (s.isNotEmpty && RegExp(r'^[0-9a-fA-F]+$').hasMatch(s)) ||
    (s.length >= 16 && RegExp(r'^[0-9a-zA-Z]+$').hasMatch(s));

/// 格式化带版本引用的 store URI：`pouch://<space>/<path>`。
///
/// 不带设备段（docs/pouch_uri_no_device_decision.md）。
String storeUriWithRef(String space, String path, [StoreUriRef? ref]) =>
    'pouch://$space/$path${ref?.toString() ?? ''}';

/// 文件分享链接：Markdown `[displayName](storeUri)`。
String formatStoreMarkdownLink(String displayName, String storeUri) =>
    '[$displayName]($storeUri)';

/// 手机帧协议 v2 的袋子地址：`pouch://<pouch_id>/<scope>/<path>`（G4 / B 4.5）。
///
/// 第一段是袋子 id，第二段是 scope（可带 `:`，如 `agent:<aid>:session:<sid>`、
/// `group:<gid>:shared`），其余是路径。**不再**把第一段当 space 解释：
/// 旧的两段式地址是 App 本机 store 的形态，两者不要混用（[parseStoreUri] 负责它）。
///
/// 路径按 `/` 分段、逐段 percent-encoding；`%XX` 一律大写、编解码可逆
/// （hub 的 `v3/uri.rs`）。scope 与 id 不编码，直接出现在地址里。
class PouchV2Uri {
  const PouchV2Uri({
    required this.pouchId,
    required this.scope,
    required this.path,
  });

  final String pouchId;

  /// scope 的规范形式（未经编码）。
  final String scope;

  /// 解码后的路径（不含首尾 `/`）。
  final String path;

  bool get hasPath => path.isNotEmpty;

  /// 解析后的 scope；构造时已校验，这里不会抛。
  PouchScope get parsedScope => PouchScope.parse(scope);

  /// 不是 `pouch://` 或形状/编码不对时返回 null；调用方按「不是袋子地址」处理。
  ///
  /// 两段式（`pouch://files/a`）不是 v3 地址：第一段成了袋子 id、第二段不是
  /// 合法 scope，因此返回 null，不会静默当成旧地址。
  static PouchV2Uri? tryParse(String raw) {
    final withoutQuery = raw.trim().split('?').first;
    final stripped = stripPouchUriPrefix(withoutQuery);
    if (stripped == null) return null;
    final parts = stripped.split('/');
    if (parts.length < 2) return null;
    final pouchId = parts[0];
    final scope = parts[1];
    if (!isValidPouchScopeId(pouchId)) return null;
    if (PouchScope.tryParse(scope) == null) return null;
    var rawPath = parts.sublist(2).join('/');
    while (rawPath.startsWith('/')) {
      rawPath = rawPath.substring(1);
    }
    while (rawPath.endsWith('/')) {
      rawPath = rawPath.substring(0, rawPath.length - 1);
    }
    final path = rawPath.isEmpty ? '' : decodePouchPath(rawPath);
    if (path == null) return null;
    return PouchV2Uri(pouchId: pouchId, scope: scope, path: path);
  }

  /// 严格解析：非法地址抛 `bad_uri`，scope 语法不对抛 `bad_scope`。
  static PouchV2Uri parse(String raw) {
    final withoutQuery = raw.trim().split('?').first;
    final stripped = stripPouchUriPrefix(withoutQuery);
    if (stripped == null) {
      throw const FormatException('bad_uri: not a pouch uri');
    }
    final parts = stripped.split('/');
    if (parts.length < 2) {
      throw const FormatException('bad_uri: missing pouch_id/scope');
    }
    final pouchId = parts[0];
    final scope = parts[1];
    if (!isValidPouchScopeId(pouchId)) {
      throw FormatException('bad_uri: invalid pouch_id $pouchId');
    }
    if (PouchScope.tryParse(scope) == null) {
      throw FormatException('bad_scope: $scope');
    }
    var rawPath = parts.sublist(2).join('/');
    while (rawPath.startsWith('/')) {
      rawPath = rawPath.substring(1);
    }
    while (rawPath.endsWith('/')) {
      rawPath = rawPath.substring(0, rawPath.length - 1);
    }
    final path = rawPath.isEmpty ? '' : decodePouchPath(rawPath);
    if (path == null) {
      throw FormatException('bad_uri: invalid percent-encoding $rawPath');
    }
    return PouchV2Uri(pouchId: pouchId, scope: scope, path: path);
  }

  /// 重新编码成可复制的地址（路径逐段 `%XX` 大写）。
  String format() {
    if (path.isEmpty) return 'pouch://$pouchId/$scope';
    final encoded = path.split('/').map(encodePouchPathSegment).join('/');
    return 'pouch://$pouchId/$scope/$encoded';
  }

  PouchV2Uri copyWith({String? pouchId, String? scope, String? path}) =>
      PouchV2Uri(
        pouchId: pouchId ?? this.pouchId,
        scope: scope ?? this.scope,
        path: path ?? this.path,
      );

  @override
  String toString() => format();

  @override
  bool operator ==(Object other) =>
      other is PouchV2Uri &&
      other.pouchId == pouchId &&
      other.scope == scope &&
      other.path == path;

  @override
  int get hashCode => Object.hash(pouchId, scope, path);
}

/// 未保留字符照抄，其余按 `%XX` 大写编码（hub `encode_segment`）。
String encodePouchPathSegment(String segment) {
  final out = StringBuffer();
  for (final byte in utf8.encode(segment)) {
    final unreserved = (byte >= 0x30 && byte <= 0x39) ||
        (byte >= 0x41 && byte <= 0x5a) ||
        (byte >= 0x61 && byte <= 0x7a) ||
        byte == 0x2d ||
        byte == 0x5f ||
        byte == 0x2e ||
        byte == 0x7e;
    if (unreserved) {
      out.writeCharCode(byte);
    } else {
      out.write('%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
  }
  return out.toString();
}

/// 解码整段路径（`/` 保留为分隔符）。编码不完整时返回 null。
String? decodePouchPath(String raw) {
  final bytes = <int>[];
  var index = 0;
  while (index < raw.length) {
    final char = raw.codeUnitAt(index);
    if (char == 0x25) {
      if (index + 2 >= raw.length) return null;
      final hi = _hexValue(raw.codeUnitAt(index + 1));
      final lo = _hexValue(raw.codeUnitAt(index + 2));
      if (hi == null || lo == null) return null;
      bytes.add(hi * 16 + lo);
      index += 3;
      continue;
    }
    bytes.addAll(utf8.encode(raw.substring(index, index + 1)));
    index += 1;
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return null;
  }
}

int? _hexValue(int code) {
  if (code >= 0x30 && code <= 0x39) return code - 0x30;
  if (code >= 0x41 && code <= 0x46) return code - 0x41 + 10;
  if (code >= 0x61 && code <= 0x66) return code - 0x61 + 10;
  return null;
}

// ─────────────────────────────────────────────────────────────────────────────
// ACL 判定（spec §3）
// ─────────────────────────────────────────────────────────────────────────────

/// ACL 判定结果。
enum StoreAcl { allow, denyUntrusted, denyAcl, denyBadOp, denyBadPath }

/// 信任等级。
class TrustLevel {
  TrustLevel._();
  static const owner = 'owner';
  static const friend = 'friend';
}

/// store.* 帧的 ACL 判定（纯函数）。
///
/// [callerDeviceId] 调用者设备 id（Noise 对端公钥哈希；loopback 为本机 id）。
/// [trustLevel] 调用者信任分级。
/// [loopback] 是否 master 本机用户本地调用（recycle.empty 唯一放行路径）。
/// [shareAllowed] 跨端读 shared 分区时的 path 白名单；`null` 时 owner 保持
/// 整区开放（测试/存量兼容），friend 拒绝跨端 shared 访问。
/// 删除他端文件仅限 owner（分享白名单默认只读）。
///
/// 注意：`seed: true` 在 ACL 层对 owner 粗放行；服务侧须另做短时授权
/// （见 [SeedAuthorization]，由 `sync.cursors` 开启）。
StoreAcl checkStoreAcl(
  StoreFrame frame, {
  required String callerDeviceId,
  required String trustLevel,
  required bool loopback,
  bool Function(String space, String? path)? shareAllowed,
}) =>
    checkStoreAclWith(
      frame,
      callerDeviceId: callerDeviceId,
      trustLevel: trustLevel,
      loopback: loopback,
      visibility: _builtinVisibility,
      shareAllowed: shareAllowed,
    );

/// 内置空间可见性：`true`=shared，`false`=private，`null`=未知。
bool? _builtinVisibility(String space) => switch (space) {
      StoreSpace.workspaces ||
      StoreSpace.files ||
      StoreSpace.slips ||
      StoreSpace.instructions ||
      StoreSpace.public_ ||
      StoreSpace.artifacts ||
      StoreSpace.tools =>
        true,
      StoreSpace.runtime ||
      StoreSpace.cognition ||
      StoreSpace.memory ||
      StoreSpace.attachments ||
      StoreSpace.backups ||
      StoreSpace.app =>
        false,
      _ => null,
    };

/// friend 仍一律拒绝的管理/同步类 op（不可靠白名单开放）。
bool _friendDeniedOp(String op) => switch (op) {
      StoreOp.recycleList ||
      StoreOp.recycleRestore ||
      StoreOp.recycleEmpty ||
      StoreOp.importRequest ||
      StoreOp.importPending ||
      StoreOp.importGrant ||
      StoreOp.importReject ||
      StoreOp.importGrants ||
      StoreOp.syncHello ||
      StoreOp.syncCursors ||
      StoreOp.masterPointer ||
      StoreOp.masterPointerQuery ||
      StoreOp.masterMigrate ||
      StoreOp.spaceDeclare ||
      StoreOp.spaceList ||
      StoreOp.stats ||
      StoreOp.search ||
      StoreOp.eventsList ||
      StoreOp.handoffCreate ||
      StoreOp.handoffAck =>
        true,
      _ => false,
    };

/// 跨端访问 shared 分区时是否允许（读；删除见 delete 分支）。
StoreAcl _crossSharedAccess({
  required String trustLevel,
  required String space,
  required String? path,
  required bool Function(String space, String? path)? shareAllowed,
}) {
  if (shareAllowed != null) {
    return shareAllowed(space, path) ? StoreAcl.allow : StoreAcl.denyAcl;
  }
  // 无白名单回调：owner 整区兼容；friend 拒绝
  if (trustLevel == TrustLevel.owner) return StoreAcl.allow;
  return StoreAcl.denyAcl;
}

/// 属性驱动 ACL（Step 2）：`visibility(space)` 返回 `true`(shared) /
/// `false`(private) / `null`(未知)。未知空间 → denyBadOp。
StoreAcl checkStoreAclWith(
  StoreFrame frame, {
  required String callerDeviceId,
  required String trustLevel,
  required bool loopback,
  bool? Function(String space)? visibility,
  bool Function(String space, String? path)? shareAllowed,
}) {
  bool? vis(String s) => visibility?.call(s) ?? _builtinVisibility(s);
  final isOwner = trustLevel == TrustLevel.owner;
  if (!isOwner && _friendDeniedOp(frame.op)) {
    return StoreAcl.denyUntrusted;
  }

  final space = frame.space;
  final device = frame.device;
  bool known(String s) => vis(s) != null || StoreSpace.isValid(s);
  bool shared(String s) => vis(s) == true;

  switch (frame.op) {
    // ── 写操作：默认目标目录恒为调用者；workspaces 允许 owner 跨 device 写 ──
    case StoreOp.writeBegin:
    case StoreOp.writeChunk:
    case StoreOp.commit:
    case StoreOp.handoffCreate:
      if (space != null && !known(space)) {
        return StoreAcl.denyBadOp;
      }
      // write.begin 必须带 space；chunk/commit 以 upload_id 关联（space 可省）
      if (frame.op == StoreOp.writeBegin && space == null) {
        return StoreAcl.denyBadOp;
      }
      if (device != null && device != callerDeviceId) {
        if (isOwner &&
            isAddressableStoreDevice(device, space) &&
            isPouchAppDevice(device)) {
          return StoreAcl.allow;
        }
        // workspaces：owner 可写任意 owner 设备目录；friend / 其它 space 拒绝
        if (space != null &&
            StoreSpace.isOwnerCrossWritable(space) &&
            isOwner &&
            isValidDeviceId(device)) {
          return StoreAcl.allow;
        }
        return StoreAcl.denyAcl;
      }
      return StoreAcl.allow;

    // ── 删除：共享分区仅 owner 可删他端（须白名单）；friend 分享只读 ──
    case StoreOp.delete:
    case StoreOp.handoffAck:
      if (space == null || !known(space)) {
        return StoreAcl.denyBadOp;
      }
      final targetOwn = device == null || device == callerDeviceId;
      if (!targetOwn) {
        if (isOwner && isPouchAppDevice(device) && space == StoreSpace.app) {
          return StoreAcl.allow;
        }
        if (!shared(space) || !isOwner) return StoreAcl.denyAcl;
        final cross = _crossSharedAccess(
          trustLevel: trustLevel,
          space: space,
          path: frame.path,
          shareAllowed: shareAllowed,
        );
        if (cross != StoreAcl.allow) return cross;
      }
      if (device != null && !isValidDeviceId(device)) {
        return StoreAcl.denyBadOp;
      }
      return StoreAcl.allow;

    // ── 读取类：共享分区可读他端（须白名单）；私有分区仅本端——
    // 或持有效换机导入授权（grant）；或升主种子拷贝（seed: true，owner）──
    case StoreOp.list:
    case StoreOp.meta:
    case StoreOp.read:
    case StoreOp.versionsList:
    case StoreOp.versionsRead:
    case StoreOp.manifest:
    case StoreOp.artifactState:
      if (space == null || !known(space)) {
        return StoreAcl.denyBadOp;
      }
      final targetOwn = device == null || device == callerDeviceId;
      final path = frame.op == StoreOp.list
          ? (frame.payload['path'] as String?)
          : frame.path;
      if (!targetOwn && shared(space)) {
        final cross = _crossSharedAccess(
          trustLevel: trustLevel,
          space: space,
          path: path,
          shareAllowed: shareAllowed,
        );
        if (cross != StoreAcl.allow) return cross;
      } else if (!targetOwn && !shared(space)) {
        if (isOwner && isPouchAppDevice(device) && space == StoreSpace.app) {
          return StoreAcl.allow;
        }
        // 显式分享（白名单命中）的私有分区前缀可跨端读（如 runtime 分享；
        // 文件级细粒度策略由服务侧执行，见 store_service._dispatch）
        if (shareAllowed != null && shareAllowed(space, path)) {
          return StoreAcl.allow;
        }
        // seed:true：ACL 粗放行；运行时由 SeedAuthorization 收敛为迁移窗口
        final seed = frame.payload['seed'] == true;
        if (seed) {
          if (!isOwner) return StoreAcl.denyUntrusted;
          if (!isValidDeviceId(device)) {
            return StoreAcl.denyBadOp;
          }
          return StoreAcl.allow;
        }
        final grant = frame.payload['grant'];
        if (grant is! String || grant.isEmpty) return StoreAcl.denyAcl;
        if (!isOwner) return StoreAcl.denyUntrusted;
      }
      if (device != null && !isValidDeviceId(device)) {
        return StoreAcl.denyBadOp;
      }
      return StoreAcl.allow;

    // ── 回收站 ──
    case StoreOp.recycleList:
    case StoreOp.recycleRestore:
      return StoreAcl.allow; // owner 级（spec §3 M2 从宽）
    case StoreOp.recycleEmpty:
      // 仅 master 本机用户（loopback）
      return loopback ? StoreAcl.allow : StoreAcl.denyAcl;

    // ── 换机导入授权（v2）──
    case StoreOp.importRequest:
      // 新设备 → 旧设备/master 发起；目标不能是自己
      final oldDevice = frame.payload['old_device'];
      if (!isValidDeviceId(oldDevice) || oldDevice == callerDeviceId) {
        return StoreAcl.denyBadOp;
      }
      return StoreAcl.allow;
    case StoreOp.importPending:
      return StoreAcl.allow;
    case StoreOp.importGrant:
    case StoreOp.importReject:
    case StoreOp.importGrants:
      // 签发/拒绝/授权清单：仅服务侧本机用户（用户在场确认是信任锚）
      return loopback ? StoreAcl.allow : StoreAcl.denyAcl;

    case StoreOp.stats:
    case StoreOp.spaceList:
    case StoreOp.search:
    case StoreOp.eventsList:
      return StoreAcl.allow;
    case StoreOp.spaceDeclare:
      // 自定义空间声明：仅 master 本机（loopback）
      return loopback ? StoreAcl.allow : StoreAcl.denyAcl;

    // 游标对账：仅本设备目录（spec §6.2）
    case StoreOp.syncHello:
      final device = frame.payload['device'];
      if (!isValidDeviceId(device) || device != callerDeviceId) {
        return StoreAcl.denyAcl;
      }
      return StoreAcl.allow;

    // master 迁移（v4，方案 §6.5）：owner 可读游标账 / 查指针；
    // master.migrate 仅目标本机 loopback 或由对方主动执行（入站允许 owner 触发）
    case StoreOp.syncCursors:
    case StoreOp.masterPointerQuery:
      return StoreAcl.allow;
    case StoreOp.masterMigrate:
      // 远端请求本机升主：owner 可触发；正式落盘仍在本机编排
      return StoreAcl.allow;
    case StoreOp.masterPointer:
      // 通知帧在入站早退；若落入 ACL 则允许 owner
      return StoreAcl.allow;

    case StoreOp.shareAnnounce:
      // 通知帧在入站早退；落入 ACL 时放行（owner/friend 均可推送自己的分享目录）
      return StoreAcl.allow;

    default:
      // 未知 op（含伪造的授权类 op）
      return StoreAcl.denyBadOp;
  }
}

/// ACL 结果 → 错误码。
String storeAclErrorCode(StoreAcl verdict) => switch (verdict) {
      StoreAcl.denyUntrusted => StoreError.untrusted,
      StoreAcl.denyAcl => StoreError.aclDenied,
      StoreAcl.denyBadOp => StoreError.badOp,
      StoreAcl.denyBadPath => StoreError.badPath,
      StoreAcl.allow => StoreError.internal,
    };

/// P1-2 本机自装的帧结果模型（D24 第 9 条、RFC §6.3）。
///
/// 主机是唯一权威：这里只做形状解析，不缓存授权结论、不推断版本。
library;

/// 主机给回的权限差异：发布态是对象 `{previous_version, added, removed}`，
/// E1-2 的旧测试桩曾用 `List<String>`。两种形状都收，统一产出可显示的行，
/// 不能把对象静默丢成空列表（落地页会误报「无权限差异」）。
class MiniAppPermissionDiff {
  const MiniAppPermissionDiff({
    this.previousVersion,
    this.added = const <String>[],
    this.removed = const <String>[],
    this.legacyRows = const <String>[],
  });

  static const empty = MiniAppPermissionDiff();

  factory MiniAppPermissionDiff.fromJson(Object? raw) {
    if (raw is Map) {
      final map = _object(raw);
      final previous = _str(map['previous_version']);
      return MiniAppPermissionDiff(
        previousVersion: previous.isEmpty ? null : previous,
        added: _strings(map['added']),
        removed: _strings(map['removed']),
      );
    }
    if (raw is List) {
      return MiniAppPermissionDiff(legacyRows: _strings(raw));
    }
    return MiniAppPermissionDiff.empty;
  }

  final String? previousVersion;
  final List<String> added;
  final List<String> removed;
  final List<String> legacyRows;

  bool get isEmpty => added.isEmpty && removed.isEmpty && legacyRows.isEmpty;

  /// 给 UI 的统一显示行；旧 `List<String>` 原样保留，对象拆成中文行。
  List<String> get rows {
    if (legacyRows.isNotEmpty) return legacyRows;
    return <String>[
      if (previousVersion != null && previousVersion!.isNotEmpty)
        '对比版本：$previousVersion',
      for (final permission in added) '新增 $permission',
      for (final permission in removed) '移除 $permission',
      if (added.isEmpty && removed.isEmpty) '无权限差异（以 manifest 声明为准）',
    ];
  }
}

/// 主机 `chain` 报告里的一步；顺序由主机 D24 cl.7 固定，App 只读不重排。
class MiniAppChainStep {
  const MiniAppChainStep({
    required this.name,
    required this.status,
    required this.detail,
  });

  factory MiniAppChainStep.fromJson(Object? raw) {
    final map = _object(raw);
    final detail = map['detail'];
    return MiniAppChainStep(
      name: _str(map['name'], _str(map['step'])),
      status: _str(map['status']),
      detail: detail is String ? detail : (detail?.toString() ?? ''),
    );
  }

  final String name;
  final String status;
  final String detail;
}

/// 授权页里的一项权限。
class MiniAppPermissionRequest {
  const MiniAppPermissionRequest({
    required this.permission,
    required this.capability,
    required this.scope,
    required this.persistent,
    required this.defaultDecision,
    this.current,
  });

  factory MiniAppPermissionRequest.fromJson(Object? raw) {
    final map = _object(raw);
    return MiniAppPermissionRequest(
      permission: _str(map['permission'], _str(map['capability'])),
      capability: _str(map['capability']),
      scope: _str(map['scope']),
      persistent: map['persistent'] == true,
      defaultDecision: _decision(map['default']) ?? 'deny',
      current: _decision(map['current']),
    );
  }

  final String permission;
  final String capability;
  final String scope;
  final bool persistent;
  final String defaultDecision;
  final String? current;

  /// 常驻能力默认关，必须由用户在授权 UI 里显式打开（D24 第 9 条）。
  bool get initiallyAllowed => (current ?? defaultDecision) == 'allow';
}

class MiniAppInstallPrepare {
  const MiniAppInstallPrepare({
    required this.appId,
    required this.draftId,
    required this.name,
    required this.version,
    required this.installedVersion,
    required this.packageHash,
    required this.rootHash,
    required this.source,
    required this.trustTier,
    required this.keyId,
    required this.keyKind,
    required this.publicKey,
    required this.dataVersion,
    required this.installedDataVersion,
    required this.approvalToken,
    required this.approvalExpiresAt,
    required this.permissions,
    required this.declaredPermissions,
    required this.warnings,
    required this.upgrade,
    required this.shareable,
    required this.channelSubmission,
  });

  factory MiniAppInstallPrepare.fromJson(Object? raw) {
    final map = _object(raw);
    return MiniAppInstallPrepare(
      appId: map['app_id'] as String? ?? '',
      draftId: map['draft_id'] as String? ?? '',
      name: map['name'] as String? ?? '',
      version: map['version'] as String? ?? '',
      installedVersion: map['installed_version'] as String?,
      packageHash: map['package_hash'] as String? ?? '',
      rootHash: map['root_hash'] as String? ?? '',
      source: map['source'] as String? ?? '',
      trustTier: map['trust_tier'] as String? ?? '',
      keyId: map['key_id'] as String? ?? '',
      keyKind: map['key_kind'] as String? ?? '',
      publicKey: map['public_key'] as String? ?? '',
      dataVersion: _int(map['data_version']) ?? 1,
      installedDataVersion: _int(map['installed_data_version']) ?? 1,
      approvalToken: map['approval_token'] as String? ?? '',
      approvalExpiresAt: _int(map['approval_expires_at']) ?? 0,
      permissions: (map['permissions'] as List<Object?>? ?? const <Object?>[])
          .map(MiniAppPermissionRequest.fromJson)
          .where((item) => item.permission.isNotEmpty)
          .toList(growable: false),
      declaredPermissions: _strings(map['declared_permissions']),
      warnings: _objects(map['warnings']),
      upgrade: map['upgrade'] as bool? ?? false,
      shareable: map['shareable'] as bool? ?? false,
      channelSubmission: map['channel_submission'] as bool? ?? false,
    );
  }

  final String appId;
  final String draftId;
  final String name;
  final String version;
  final String? installedVersion;
  final String packageHash;
  final String rootHash;
  final String source;
  final String trustTier;
  final String keyId;
  final String keyKind;
  final String publicKey;
  final int dataVersion;
  final int installedDataVersion;
  final String approvalToken;
  final int approvalExpiresAt;
  final List<MiniAppPermissionRequest> permissions;
  final List<String> declaredPermissions;
  final List<Map<String, Object?>> warnings;
  final bool upgrade;
  final bool shareable;
  final bool channelSubmission;

  Map<String, bool> defaultGrants() => <String, bool>{
        for (final item in permissions) item.permission: item.initiallyAllowed,
      };
}

class MiniAppInstallResult {
  const MiniAppInstallResult({
    required this.appId,
    required this.installedVersion,
    required this.packageHash,
    required this.source,
    required this.trustTier,
    required this.upgraded,
    required this.previousVersion,
    required this.dataVersion,
    required this.grants,
    required this.installSessionToken,
    required this.sessionId,
    required this.deviceId,
    required this.expiresAt,
    required this.shareable,
    required this.channelSubmission,
  });

  factory MiniAppInstallResult.fromJson(Object? raw) {
    final map = _object(raw);
    return MiniAppInstallResult(
      appId: map['app_id'] as String? ?? '',
      installedVersion: map['installed_version'] as String? ?? '',
      packageHash: map['package_hash'] as String? ?? '',
      source: map['source'] as String? ?? '',
      trustTier: map['trust_tier'] as String? ?? '',
      upgraded: map['upgraded'] as bool? ?? false,
      previousVersion: map['previous_version'] as String?,
      dataVersion: _int(map['data_version']) ?? 1,
      grants: _stringMap(map['grants']),
      installSessionToken: map['install_session_token'] as String? ?? '',
      sessionId: map['session_id'] as String? ?? '',
      deviceId: map['device_id'] as String? ?? '',
      expiresAt: _int(map['expires_at']) ?? 0,
      shareable: map['shareable'] as bool? ?? false,
      channelSubmission: map['channel_submission'] as bool? ?? false,
    );
  }

  final String appId;
  final String installedVersion;
  final String packageHash;
  final String source;
  final String trustTier;
  final bool upgraded;
  final String? previousVersion;
  final int dataVersion;
  final Map<String, String> grants;
  final String installSessionToken;
  final String sessionId;
  final String deviceId;
  final int expiresAt;
  final bool shareable;
  final bool channelSubmission;
}

/// P2-E1-4 `install.prepare` 的 group|link 结果。主机跑完 D24 cl.7 全链
/// 才签发一次性 `approval_token`；App 只解析，不重算绑定、不生成令牌。
class MiniAppSharedPrepare {
  const MiniAppSharedPrepare({
    required this.appId,
    required this.version,
    required this.installedVersion,
    required this.name,
    required this.description,
    required this.icon,
    required this.homepage,
    required this.publisherId,
    required this.keyId,
    required this.publicKey,
    required this.source,
    required this.sourcePolicy,
    required this.permissionDiff,
    required this.permissions,
    required this.warnings,
    required this.approvalToken,
    required this.approvalExpiresAt,
    required this.approvalBinding,
    required this.approvalBindingDigest,
    required this.firstTrust,
    required this.tofu,
    required this.chain,
    required this.shareable,
    required this.channelSubmission,
    required this.packageHash,
    required this.rootHash,
    required this.trustTier,
    required this.clientVersion,
    required this.upgrade,
    required this.manifest,
    this.requestId,
  });

  factory MiniAppSharedPrepare.fromJson(
    Object? raw, {
    String? source,
    String? clientVersion,
    String? requestId,
  }) {
    final map = _object(raw);
    final manifest = _object(map['manifest']);
    final publisher = _object(map['publisher']);
    final tofu = _object(map['tofu']);
    final permissionsRaw = map['permissions'];
    return MiniAppSharedPrepare(
      appId: _str(map['app_id']),
      version: _str(map['version']),
      installedVersion: _nullableStr(map['installed_version']),
      name: _str(map['name'], _str(manifest['name'])),
      description: _str(map['description'], _str(manifest['description'])),
      icon: _str(map['icon'], _str(manifest['icon'])),
      homepage: _str(map['homepage'], _str(manifest['homepage'])),
      publisherId: _str(map['publisher_id'], _str(publisher['id'])),
      keyId: _str(map['key_id'], _str(publisher['keyId'])),
      publicKey: _str(map['public_key'], _str(publisher['publicKey'])),
      source: _str(map['source'], source ?? ''),
      sourcePolicy: _object(map['source_policy']),
      permissionDiff: MiniAppPermissionDiff.fromJson(map['permission_diff']),
      permissions: permissionsRaw is List
          ? permissionsRaw
              .map(MiniAppPermissionRequest.fromJson)
              .where((item) => item.permission.isNotEmpty)
              .toList(growable: false)
          : const <MiniAppPermissionRequest>[],
      warnings: _messageObjects(map['warnings']),
      approvalToken: _str(map['approval_token']),
      approvalExpiresAt: _int(map['approval_expires_at']) ?? 0,
      approvalBinding: _object(map['approval_binding']),
      approvalBindingDigest: _str(map['approval_binding_digest']),
      firstTrust: map['first_trust'] == true || tofu['first_trust'] == true,
      tofu: tofu,
      chain: _chain(map['chain']),
      shareable: map['shareable'] == true,
      channelSubmission: map['channel_submission'] == true,
      packageHash: _str(map['package_hash']),
      rootHash: _str(map['root_hash']),
      trustTier: _str(map['trust_tier']),
      clientVersion: _str(map['client_version'], clientVersion ?? ''),
      upgrade: map['upgrade'] == true,
      manifest: manifest,
      requestId: requestId,
    );
  }

  final String appId;
  final String version;
  final String? installedVersion;
  final String name;
  final String description;
  final String icon;
  final String homepage;
  final String publisherId;
  final String keyId;
  final String publicKey;
  final String source;
  final Map<String, Object?> sourcePolicy;
  final MiniAppPermissionDiff permissionDiff;
  final List<MiniAppPermissionRequest> permissions;
  final List<Map<String, Object?>> warnings;
  final String approvalToken;
  final int approvalExpiresAt;
  final Map<String, Object?> approvalBinding;
  final String approvalBindingDigest;
  final bool firstTrust;
  final Map<String, Object?> tofu;
  final List<MiniAppChainStep> chain;
  final bool shareable;
  final bool channelSubmission;
  final String packageHash;
  final String rootHash;
  final String trustTier;
  final String clientVersion;
  final bool upgrade;
  final Map<String, Object?> manifest;
  final String? requestId;

  List<String> get permissionDiffRows => permissionDiff.rows;

  Map<String, bool> defaultGrants() => <String, bool>{
        for (final item in permissions) item.permission: item.initiallyAllowed,
      };
}

/// `install.commit` 的 group|link 结果：主机写安装态后回有序链与审计。
class MiniAppSharedInstallResult {
  const MiniAppSharedInstallResult({
    required this.appId,
    required this.installedVersion,
    required this.source,
    required this.chain,
    required this.audit,
    required this.grants,
    required this.installSessionToken,
    required this.trustTier,
    required this.approvalBindingDigest,
    required this.shareable,
    required this.channelSubmission,
    this.requestId,
  });

  factory MiniAppSharedInstallResult.fromJson(
    Object? raw, {
    String? source,
    String? requestId,
  }) {
    final map = _object(raw);
    return MiniAppSharedInstallResult(
      appId: _str(map['app_id']),
      installedVersion: _str(map['installed_version']),
      source: _str(map['source'], source ?? ''),
      chain: _chain(map['chain']),
      audit: _messageObjects(map['audit']),
      grants: _stringMap(map['grants']),
      installSessionToken: _str(map['install_session_token']),
      trustTier: _str(map['trust_tier']),
      approvalBindingDigest: _str(map['approval_binding_digest']),
      shareable: map['shareable'] == true,
      channelSubmission: map['channel_submission'] == true,
      requestId: requestId,
    );
  }

  final String appId;
  final String installedVersion;
  final String source;
  final List<MiniAppChainStep> chain;
  final List<Map<String, Object?>> audit;
  final Map<String, String> grants;
  final String installSessionToken;
  final String trustTier;
  final String approvalBindingDigest;
  final bool shareable;
  final bool channelSubmission;
  final String? requestId;
}

/// 常驻能力（D24 第 9 条 / 主机 `package.rs::PERSISTENT_CAPABILITIES`）。
/// 主机 `get` 不带 `permissions_view` 时也要认出来：默认关闭、需显式开启。
const Set<String> kMiniAppPersistentCapabilities = <String>{
  'notification.push',
  'media.session',
  'background.sync',
};

const Map<String, String> _kCapabilityLabels = <String, String>{
  'storage.read': '应用数据读取',
  'storage.write': '应用数据写入',
  'pouch.read': '储物袋读取',
  'pouch.write': '储物袋写入',
  'pouch.delete': '储物袋删除（v1 未开放）',
  'pouch.admin': '储物袋管理（v1 未开放）',
  'net.request': '网络请求',
  'agent.chat': '与 Agent 对话',
  'instructions.run': '运行指令',
  'flow.start': '启动工作流',
  'notification.push': '推送通知（常驻）',
  'notification.local': '本地通知',
  'media.session': '媒体会话（常驻）',
  'media.play': '媒体播放',
  'background.sync': '后台同步（常驻）',
  'document.import': '导入文档',
  'identity.current': '当前身份',
  'analytics.app': '应用统计',
};

const Map<String, String> _kCapabilityFamilies = <String, String>{
  'storage': '应用数据',
  'pouch': '储物袋',
  'net': '网络',
  'agent': 'Agent',
  'instructions': '指令',
  'flow': '工作流',
  'device': '设备能力',
  'media': '媒体',
  'notification': '通知',
  'schedule': '定时任务',
  'background': '后台任务',
  'speech': '语音',
  'document': '文档',
  'identity': '身份',
  'analytics': '统计',
  'payment': '支付',
  'map': '地图',
  'search': '搜索',
  'camera': '相机',
};

/// D17 cl.6：授权 UI 不直接把 `capability[:scope]` 原始串甩给用户。
String miniAppCapabilityLabel(String capability) {
  final exact = _kCapabilityLabels[capability];
  if (exact != null) return exact;
  final family = capability.split('.').first;
  final familyLabel = _kCapabilityFamilies[family];
  return familyLabel == null ? capability : '$familyLabel（$capability）';
}

/// `group:<gid>:shared` 里的 gid；其他 scope（域名 / app scope / 目标 id）返回 null。
String? miniAppGroupIdFromScope(String scope) =>
    RegExp(r'^group:(.+):shared$').firstMatch(scope)?.group(1);

/// scope 的人类可读显示文案。群名由调用方异步查好传进来；查不到时退回 gid，
/// 绝不把未知群静默显示成空字符串。
String miniAppScopeLabel(String scope, Map<String, String> groupNames) {
  if (scope.isEmpty) return '无 scope（仅应用自身）';
  final gid = miniAppGroupIdFromScope(scope);
  if (gid != null) {
    final name = groupNames[gid];
    return name == null || name.isEmpty ? '群共享：$gid' : '群共享：$name';
  }
  if (scope.startsWith('app:')) return '应用自身数据：$scope';
  if (scope.startsWith('group:')) return '群作用域：$scope';
  if (scope.contains('.')) return '域名：$scope';
  return '目标：$scope';
}

/// 授权 UI 里的一条可切换权限。key 是主机 `grants` 的原始键
/// `capability[:scope]`，保存时原样回传，UI 不重新拼装键（D17 主键）。
class MiniAppGrantItem {
  const MiniAppGrantItem({
    required this.key,
    required this.capability,
    required this.scope,
    required this.persistent,
  });

  final String key;
  final String capability;
  final String scope;
  final bool persistent;
}

class MiniAppGrantGroup {
  const MiniAppGrantGroup({
    required this.capability,
    required this.items,
  });

  final String capability;
  final List<MiniAppGrantItem> items;

  String get label => miniAppCapabilityLabel(capability);
  bool get persistent => items.any((item) => item.persistent);
}

/// D17 cl.3：自己的 `app:<app_id>` 是隐式允许、不进 grant。主机若把这类
/// 声明项放进 `permissions_view` 但没落 grant，UI 也不能凭空造一条授权键
/// 交回 `permission` op（否则主机白名单会回 `E_SCOPE_NOT_GRANTABLE`）。
bool miniAppIsImplicitOwnAppScope(String scope, String appId) =>
    appId.isNotEmpty && scope.isNotEmpty && scope == 'app:$appId';

/// 把 `get` 返回的 grants 按 capability 聚合、scope 留在组内展开。
/// `permissions_view` 只补元数据（persistent / 未落 grant 的声明项），
/// 决策仍以主机 grants 为准；App 不推断白名单、不替主机做授权判定。
List<MiniAppGrantGroup> groupMiniAppGrants(
  Map<String, String> grants,
  List<MiniAppPermissionRequest> permissionsView, {
  String appId = '',
}) {
  final viewByCapability = <String, MiniAppPermissionRequest>{
    for (final item in permissionsView)
      if (item.capability.isNotEmpty) item.capability: item,
  };
  final keys = <String>[
    ...grants.keys,
    for (final item in permissionsView)
      if (item.permission.isNotEmpty &&
          !grants.containsKey(item.permission) &&
          !miniAppIsImplicitOwnAppScope(item.scope, appId))
        item.permission,
  ];
  final grouped = <String, List<MiniAppGrantItem>>{};
  for (final key in keys) {
    final colon = key.indexOf(':');
    final capability = colon < 0 ? key : key.substring(0, colon);
    final scope = colon < 0 ? '' : key.substring(colon + 1);
    final view = viewByCapability[capability];
    final persistent = view?.persistent == true ||
        kMiniAppPersistentCapabilities.contains(capability);
    (grouped[capability] ??= <MiniAppGrantItem>[]).add(
      MiniAppGrantItem(
        key: key,
        capability: capability,
        scope: scope,
        persistent: persistent,
      ),
    );
  }
  return <MiniAppGrantGroup>[
    for (final entry in grouped.entries)
      MiniAppGrantGroup(capability: entry.key, items: entry.value),
  ];
}

/// 初始化逐项开关：只有 `allow` 算开；`deny` / `ask` 都是关。
/// `permissions_view` 里尚未落 grant 的声明项按主机的 default/current 补上。
Map<String, bool> miniAppGrantDecisions(MiniAppInstalledApp detail) =>
    <String, bool>{
      for (final entry in detail.grants.entries)
        entry.key: entry.value == 'allow',
      for (final item in detail.permissionsView)
        if (item.permission.isNotEmpty &&
            !detail.grants.containsKey(item.permission) &&
            !miniAppIsImplicitOwnAppScope(item.scope, detail.appId))
          item.permission: item.initiallyAllowed,
    };

/// `app_audit` 的一行（主机 `install_store.rs::audit`）。
/// 字段缺失 / 换了命名都按空值兜底；来源展示至少落到 app / version，
/// 有 session / device / source 时一并带上。
class MiniAppAuditEntry {
  const MiniAppAuditEntry({
    required this.id,
    required this.appId,
    required this.appVersion,
    required this.capability,
    required this.paramsDigest,
    required this.outcome,
    required this.createdAt,
    required this.sessionId,
    required this.source,
    required this.deviceId,
  });

  factory MiniAppAuditEntry.fromJson(
    Object? raw, {
    String fallbackAppId = '',
    String fallbackVersion = '',
  }) {
    final map = _object(raw);
    return MiniAppAuditEntry(
      id: _str(map['id'], _str(map['audit_id'])),
      appId: _str(map['app_id'], fallbackAppId),
      appVersion:
          _str(map['app_version'], _str(map['version'], fallbackVersion)),
      capability: _str(map['capability'], _str(map['action'])),
      paramsDigest: _str(map['params_digest']),
      outcome: _str(map['outcome']),
      createdAt: _int(map['created_at']) ?? 0,
      sessionId: _str(
        map['session_id'],
        _str(map['session'], _str(map['install_session_id'])),
      ),
      source: _str(map['source']),
      deviceId: _str(map['device_id']),
    );
  }

  final String id;
  final String appId;
  final String appVersion;
  final String capability;
  final String paramsDigest;
  final String outcome;
  final int createdAt;
  final String sessionId;
  final String source;
  final String deviceId;

  /// 主机可能写 decision（allow/deny/ask）也可能写 outcome（allowed/denied）；
  /// 视图统一归一成 allowed / denied / missing / privileged / other。
  String get normalizedOutcome {
    switch (outcome.toLowerCase()) {
      case 'allow':
      case 'allowed':
      case 'applied':
        return 'allowed';
      case 'deny':
      case 'denied':
      case 'e_permission_denied':
        return 'denied';
      case 'missing':
      case 'e_permission_missing':
        return 'missing';
      case 'privileged':
        return 'privileged';
      case '':
        return 'other';
      default:
        return outcome.toLowerCase();
    }
  }

  String get outcomeLabel {
    switch (normalizedOutcome) {
      case 'allowed':
        return '允许 allowed';
      case 'denied':
        return '拒绝 denied';
      case 'missing':
        return '缺失 missing';
      case 'privileged':
        return '特权 privileged';
      default:
        return outcome.isEmpty ? '其他 unknown' : '其他 $outcome';
    }
  }

  String get shortDigest => paramsDigest.isEmpty
      ? '—'
      : paramsDigest.length <= 12
          ? paramsDigest
          : '${paramsDigest.substring(0, 12)}…';

  /// created_at 是 epoch 毫秒；按本机时区格式化，异常值不假装成真实时间。
  String get timeLabel {
    if (createdAt <= 0) return '时间未知';
    final dt = DateTime.fromMillisecondsSinceEpoch(createdAt);
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${dt.year}-${pad(dt.month)}-${pad(dt.day)} '
        '${pad(dt.hour)}:${pad(dt.minute)}:${pad(dt.second)}';
  }

  /// 来源归属：应用 / 版本 / 会话；主机暂不回会话时明确写「—」。
  String get sourceLabel => '${appId.isEmpty ? '未知应用' : appId} · '
      'v${appVersion.isEmpty ? '?' : appVersion} · '
      '会话 ${sessionId.isEmpty ? '—' : sessionId}'
      '${source.isEmpty ? '' : ' · $source'}'
      '${deviceId.isEmpty ? '' : ' · $deviceId'}';
}

class MiniAppInstalledApp {
  const MiniAppInstalledApp({
    required this.appId,
    required this.name,
    required this.installedVersion,
    required this.packageHash,
    required this.source,
    required this.trustTier,
    required this.status,
    required this.dataVersion,
    required this.installedAt,
    required this.updatedAt,
    required this.grants,
    required this.keyId,
    required this.audit,
    required this.shareable,
    required this.channelSubmission,
    required this.approvalToken,
    required this.approvalExpiresAt,
    // 以下四项是可选增强：E1-5 主机可能给 `permissions_view` 与审计分页
    // 元数据；老主机没有这些字段时不能影响既有 list / get 解析。
    this.permissionsView = const <MiniAppPermissionRequest>[],
    this.auditTotal,
    this.auditHasMore = false,
    this.auditBefore,
  });

  factory MiniAppInstalledApp.fromJson(Object? raw) {
    final map = _object(raw);
    final auditRaw = map['audit'];
    final auditMeta =
        auditRaw is Map ? _object(auditRaw) : const <String, Object?>{};
    final auditRows = auditRaw is Map
        ? (auditMeta['rows'] ?? auditMeta['items'] ?? auditMeta['audit'])
        : auditRaw;
    return MiniAppInstalledApp(
      appId: map['app_id'] as String? ?? '',
      name: map['name'] as String? ?? '',
      installedVersion: map['installed_version'] as String? ?? '',
      packageHash: map['package_hash'] as String? ?? '',
      source: map['source'] as String? ?? '',
      trustTier: map['trust_tier'] as String? ?? '',
      status: map['status'] as String? ?? '',
      dataVersion: _int(map['data_version']) ?? 1,
      installedAt: _int(map['installed_at']) ?? 0,
      updatedAt: _int(map['updated_at']) ?? 0,
      grants: _stringMap(map['grants']),
      keyId: map['key_id'] as String? ?? '',
      audit: _objects(auditRows),
      permissionsView:
          (map['permissions_view'] as List<Object?>? ?? const <Object?>[])
              .map(MiniAppPermissionRequest.fromJson)
              .where((item) => item.permission.isNotEmpty)
              .toList(growable: false),
      auditTotal: _int(
        auditMeta['total'] ??
            auditMeta['audit_total'] ??
            map['audit_total'] ??
            map['total'],
      ),
      auditHasMore: _bool(
        auditMeta['has_more'] ??
            auditMeta['audit_has_more'] ??
            map['audit_has_more'] ??
            map['has_more'],
      ),
      auditBefore: _int(
        auditMeta['before'] ??
            auditMeta['cursor'] ??
            map['audit_before'] ??
            map['cursor'],
      ),
      shareable: map['shareable'] as bool? ?? false,
      channelSubmission: map['channel_submission'] as bool? ?? false,
      approvalToken: map['approval_token'] as String? ?? '',
      approvalExpiresAt: _int(map['approval_expires_at']) ?? 0,
    );
  }

  final String appId;
  final String name;
  final String installedVersion;
  final String packageHash;
  final String source;
  final String trustTier;
  final String status;
  final int dataVersion;
  final int installedAt;
  final int updatedAt;
  final Map<String, String> grants;
  final String keyId;
  final List<Map<String, Object?>> audit;
  final bool shareable;
  final bool channelSubmission;
  final String approvalToken;
  final int approvalExpiresAt;
  final List<MiniAppPermissionRequest> permissionsView;
  final int? auditTotal;
  final bool auditHasMore;
  final int? auditBefore;

  /// 审计分页：外层把更早的行追加进来后，用同一份详情重建视图元数据。
  /// 只替换 audit 与三个分页字段，其余主机权威字段原样保留。
  MiniAppInstalledApp withAuditPage({
    required List<Map<String, Object?>> rows,
    required bool hasMore,
    required int? total,
    required int? before,
  }) =>
      MiniAppInstalledApp(
        appId: appId,
        name: name,
        installedVersion: installedVersion,
        packageHash: packageHash,
        source: source,
        trustTier: trustTier,
        status: status,
        dataVersion: dataVersion,
        installedAt: installedAt,
        updatedAt: updatedAt,
        grants: grants,
        keyId: keyId,
        audit: rows,
        shareable: shareable,
        channelSubmission: channelSubmission,
        approvalToken: approvalToken,
        approvalExpiresAt: approvalExpiresAt,
        permissionsView: permissionsView,
        auditTotal: total,
        auditHasMore: hasMore,
        auditBefore: before,
      );
}

/// `open` 的返回：除了详情，还有打开应用要用的会话令牌与冻结 manifest。
class MiniAppOpenedApp {
  const MiniAppOpenedApp({
    required this.detail,
    required this.manifest,
    required this.installSessionToken,
    required this.sessionId,
    required this.deviceId,
    required this.expiresAt,
    required this.approvalToken,
    required this.approvalExpiresAt,
    required this.permissionsView,
  });

  factory MiniAppOpenedApp.fromJson(Object? raw) {
    final map = _object(raw);
    return MiniAppOpenedApp(
      detail: MiniAppInstalledApp.fromJson(map),
      manifest: _object(map['manifest']),
      installSessionToken: map['install_session_token'] as String? ?? '',
      sessionId: map['session_id'] as String? ?? '',
      deviceId: map['device_id'] as String? ?? '',
      expiresAt: _int(map['expires_at']) ?? 0,
      approvalToken: map['approval_token'] as String? ?? '',
      approvalExpiresAt: _int(map['approval_expires_at']) ?? 0,
      permissionsView: _objects(map['permissions_view']),
    );
  }

  final MiniAppInstalledApp detail;
  final Map<String, Object?> manifest;
  final String installSessionToken;
  final String sessionId;
  final String deviceId;
  final int expiresAt;
  final String approvalToken;
  final int approvalExpiresAt;
  final List<Map<String, Object?>> permissionsView;
}

Map<String, Object?> _object(Object? raw) =>
    raw is Map ? Map<String, Object?>.from(raw) : <String, Object?>{};

String _str(Object? raw, [String fallback = '']) =>
    raw is String ? raw : fallback;

String? _nullableStr(Object? raw) =>
    raw is String && raw.isNotEmpty ? raw : null;

String? _decision(Object? raw) {
  if (raw is String) return raw;
  if (raw is bool) return raw ? 'allow' : 'deny';
  return null;
}

List<Map<String, Object?>> _messageObjects(Object? raw) => raw is List
    ? raw
        .map((item) =>
            item is Map ? _object(item) : <String, Object?>{'message': '$item'})
        .toList(growable: false)
    : const <Map<String, Object?>>[];

List<MiniAppChainStep> _chain(Object? raw) => raw is List
    ? raw
        .map(MiniAppChainStep.fromJson)
        .where((step) => step.name.isNotEmpty)
        .toList(growable: false)
    : const <MiniAppChainStep>[];

List<Map<String, Object?>> _objects(Object? raw) => raw is List
    ? raw.map(_object).toList(growable: false)
    : const <Map<String, Object?>>[];

List<String> _strings(Object? raw) => raw is List
    ? raw.whereType<String>().toList(growable: false)
    : const <String>[];

Map<String, String> _stringMap(Object? raw) => raw is Map
    ? raw.map((key, value) => MapEntry('$key', '$value'))
    : const <String, String>{};

int? _int(Object? raw) => raw is int
    ? raw
    : raw is num
        ? raw.toInt()

        : raw == null
            ? null
            : int.tryParse('$raw');

bool _bool(Object? raw) =>
    raw == true || raw == 1 || (raw is String && raw.toLowerCase() == 'true');

// ---- P2-E1-7 卸载 / 更新 / 回滚视图模型（纯追加，不改动上面的既有类） ----

/// `install.phase = rollback.prepare` 的主机结果。目标版本 / 包摘要 /
/// 绑定摘要都由主机从 `previous_version` 重算；`approval_token` 是主机
/// 签发的一次性确认令牌，App 只透传给 `rollback`，绝不自行生成或复用。
class MiniAppRollbackPrepare {
  const MiniAppRollbackPrepare({
    required this.appId,
    required this.targetVersion,
    required this.targetPackageHash,
    required this.approvalToken,
    required this.approvalExpiresAt,
    required this.approvalBindingDigest,
  });

  factory MiniAppRollbackPrepare.fromJson(Object? raw) {
    final map = _object(raw);
    return MiniAppRollbackPrepare(
      appId: _str(map['app_id']),
      targetVersion: _str(map['target_version']),
      targetPackageHash: _str(map['target_package_hash']),
      approvalToken: _str(map['approval_token']),
      approvalExpiresAt: _int(map['approval_expires_at']) ?? 0,
      approvalBindingDigest: _str(map['approval_binding_digest']),
    );
  }

  final String appId;
  final String targetVersion;
  final String targetPackageHash;
  final String approvalToken;
  final int approvalExpiresAt;
  final String approvalBindingDigest;

  bool get hasApprovalToken => approvalToken.trim().isNotEmpty;
}

/// `install.phase = rollback` 的结果：主机切换回目标版本并恢复旧快照。
class MiniAppRollbackResult {
  const MiniAppRollbackResult({
    required this.appId,
    required this.installedVersion,
    required this.packageHash,
    required this.rolledBackFrom,
    required this.dataVersion,
    required this.installSessionToken,
    required this.sessionId,
    required this.deviceId,
    required this.expiresAt,
  });

  factory MiniAppRollbackResult.fromJson(Object? raw) {
    final map = _object(raw);
    return MiniAppRollbackResult(
      appId: _str(map['app_id']),
      installedVersion: _str(map['installed_version']),
      packageHash: _str(map['package_hash']),
      rolledBackFrom: _nullableStr(map['rolled_back_from']),
      dataVersion: _int(map['data_version']) ?? 1,
      installSessionToken: _str(map['install_session_token']),
      sessionId: _str(map['session_id']),
      deviceId: _str(map['device_id']),
      expiresAt: _int(map['expires_at']) ?? 0,
    );
  }

  final String appId;
  final String installedVersion;
  final String packageHash;
  final String? rolledBackFrom;
  final int dataVersion;
  final String installSessionToken;
  final String sessionId;
  final String deviceId;
  final int expiresAt;

  /// 回滚后「上一版本」就是被换下来的那个版本；主机字段名是
  /// `rolled_back_from`，UI 统一按 previousVersion 展示。
  String? get previousVersion => rolledBackFrom;
}

/// 生命周期面板的只读视图模型。主机 `get` / `install.prepare` /
/// `rollback.prepare` / `rollback` 的回包形状不完全一致，这里只做防御式
/// 解析：**快照状态、previous_version、dataVersion 增量都允许缺失**，
/// 绝不要求主机必须返回，也绝不替主机推断版本或快照存在与否。
class MiniAppLifecycleInfo {
  const MiniAppLifecycleInfo({
    this.appId = '',
    this.installedVersion = '',
    this.previousVersion,
    this.dataVersion = 1,
    this.installedDataVersion = 1,
    this.draftId = '',
    this.status = '',
    this.activeSnapshotId = '',
    this.previousSnapshotId = '',
    this.snapshotState = '',
    this.snapshots = const <Map<String, Object?>>[],
    this.warnings = const <Map<String, Object?>>[],
  });

  factory MiniAppLifecycleInfo.fromJson(Object? raw) {
    final map = _object(raw);
    final snapshot = _object(map['snapshot']);
    final permissionDiff = _object(map['permission_diff']);
    final warnings = _messageObjects(map['warnings']);
    // prepare 回包里的 installed_version 是「当前已装版本」，升级成功后
    // 它就是 previous_version；get 回包里的 installed_version 则是当前版本。
    // 主机 get 永远带 draft_id 键（没草稿时是 null），所以绝不能靠
    // containsKey('draft_id') 判断这是不是 prepare 回包：那样会把首次安装
    // 的当前版本伪造成 previous_version，凭空启用回滚按钮。
    final prepareLike = map.containsKey('version') ||
        map.containsKey('upgrade') ||
        map['phase'] == 'prepare';
    var previous = _str(map['previous_version']);
    if (previous.isEmpty) previous = _str(permissionDiff['previous_version']);
    if (previous.isEmpty && prepareLike) {
      previous = _str(map['installed_version']);
    }
    if (previous.isEmpty) previous = _str(map['rolled_back_from']);
    if (previous.isEmpty) previous = _str(map['target_version']);
    final rawSnapshots = map['snapshots'];
    final snapshots = rawSnapshots is List
        ? _objects(rawSnapshots)
        : rawSnapshots is Map
        ? <Map<String, Object?>>[_object(rawSnapshots)]
        : <Map<String, Object?>>[];
    final dataVersion = _int(map['data_version']) ?? 1;
    return MiniAppLifecycleInfo(
      appId: _str(map['app_id']),
      installedVersion: _str(map['installed_version']),
      previousVersion: _nullableStr(previous),
      dataVersion: dataVersion,
      installedDataVersion:
          _int(map['installed_data_version']) ??
          _int(map['previous_data_version']) ??
          dataVersion,
      draftId: _str(map['draft_id']),
      status: _str(map['status']),
      activeSnapshotId: _str(
        map['active_snapshot_id'],
        _str(
          map['activeSnapshotId'],
          _str(
            snapshot['active_snapshot_id'],
            _str(snapshot['active_id'], _str(map['snapshot_id'])),
          ),
        ),
      ),
      previousSnapshotId: _str(
        map['previous_snapshot_id'],
        _str(map['previousSnapshotId'], _str(snapshot['previous_snapshot_id'])),
      ),
      snapshotState: _str(
        map['snapshot_state'],
        _str(
          map['snapshotState'],
          _str(snapshot['state'], _str(snapshot['status'])),
        ),
      ),
      snapshots: snapshots,
      warnings: warnings,
    );
  }

  /// 「我的应用」列表只有 list 行的字段；缺失项保持未知，不推断快照。
  factory MiniAppLifecycleInfo.fromInstalledApp(MiniAppInstalledApp app) =>
      MiniAppLifecycleInfo(
        appId: app.appId,
        installedVersion: app.installedVersion,
        dataVersion: app.dataVersion,
        status: app.status,
      );

  factory MiniAppLifecycleInfo.fromPrepare(MiniAppInstallPrepare prepare) =>
      MiniAppLifecycleInfo(
        appId: prepare.appId,
        installedVersion: prepare.installedVersion ?? '',
        previousVersion: prepare.previousVersion,
        dataVersion: prepare.dataVersion,
        installedDataVersion: prepare.installedDataVersion,
        draftId: prepare.draftId,
        warnings: prepare.warnings,
      );

  factory MiniAppLifecycleInfo.fromRollbackPrepare(
    MiniAppRollbackPrepare prepare,
  ) => MiniAppLifecycleInfo(
    appId: prepare.appId,
    previousVersion: _nullableStr(prepare.targetVersion),
  );

  final String appId;
  final String installedVersion;
  final String? previousVersion;
  final int dataVersion;
  final int installedDataVersion;
  final String draftId;
  final String status;
  final String activeSnapshotId;
  final String previousSnapshotId;
  final String snapshotState;
  final List<Map<String, Object?>> snapshots;
  final List<Map<String, Object?>> warnings;

  bool get hasPreviousVersion =>
      previousVersion != null && previousVersion!.isNotEmpty;
  int get dataVersionDelta => dataVersion - installedDataVersion;
  bool get hasSnapshotInfo =>
      activeSnapshotId.isNotEmpty ||
      previousSnapshotId.isNotEmpty ||
      snapshotState.isNotEmpty ||
      snapshots.isNotEmpty;

  String get snapshotLabel {
    if (activeSnapshotId.isNotEmpty) return '数据快照：$activeSnapshotId';
    if (previousSnapshotId.isNotEmpty) return '可回滚快照：$previousSnapshotId';
    if (snapshotState.isNotEmpty) return '快照状态：$snapshotState';
    if (snapshots.isNotEmpty) return '快照：主机记录了 ${snapshots.length} 份';
    return '快照状态：主机未返回（不推断）';
  }

  /// `get` 刷新只覆盖主机明说的版本/状态，保留已经拿到的 previous /
  /// 快照信息，避免把「未返回」误写成「不存在」。
  MiniAppLifecycleInfo withDetail(MiniAppInstalledApp app) =>
      MiniAppLifecycleInfo(
        appId: app.appId.isNotEmpty ? app.appId : appId,
        installedVersion: app.installedVersion.isNotEmpty
            ? app.installedVersion
            : installedVersion,
        previousVersion: previousVersion,
        dataVersion: app.dataVersion,
        installedDataVersion: installedDataVersion,
        draftId: draftId,
        status: app.status,
        activeSnapshotId: activeSnapshotId,
        previousSnapshotId: previousSnapshotId,
        snapshotState: snapshotState,
        snapshots: snapshots,
        warnings: warnings,
      );

  /// rollback.prepare 的 target_version 是主机重验过的回滚点。
  MiniAppLifecycleInfo withPreviousVersion(String version) =>
      MiniAppLifecycleInfo(
        appId: appId,
        installedVersion: installedVersion,
        previousVersion: version.isEmpty ? previousVersion : version,
        dataVersion: dataVersion,
        installedDataVersion: installedDataVersion,
        draftId: draftId,
        status: status,
        activeSnapshotId: activeSnapshotId,
        previousSnapshotId: previousSnapshotId,
        snapshotState: snapshotState,
        snapshots: snapshots,
        warnings: warnings,
      );
}

/// `install.prepare` 已经回 `upgrade` / `installed_version` /
/// `data_version` / `installed_data_version` / `warnings`；用扩展把它们
/// 统一成 E1-7 的「previous_version / dataVersion 增量」视图，不重构
/// MiniAppInstallPrepare（E1-5 也在改这个模型文件）。
extension MiniAppUpgradeView on MiniAppInstallPrepare {
  bool get isUpgrade => upgrade || (installedVersion?.isNotEmpty ?? false);
  String? get previousVersion => _nullableStr(installedVersion);
  int get dataVersionDelta => dataVersion - installedDataVersion;
  List<Map<String, Object?>> get migrationWarnings => warnings;
}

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

  bool get isEmpty =>
      added.isEmpty && removed.isEmpty && legacyRows.isEmpty;

  /// 给 UI 的统一显示行；旧 `List<String>` 原样保留，对象拆成中文行。
  List<String> get rows {
    if (legacyRows.isNotEmpty) return legacyRows;
    return <String>[
      if (previousVersion != null && previousVersion!.isNotEmpty)
        '对比版本：$previousVersion',
      for (final permission in added) '新增 $permission',
      for (final permission in removed) '移除 $permission',
      if (added.isEmpty && removed.isEmpty)
        '无权限差异（以 manifest 声明为准）',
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
  bool get initiallyAllowed =>
      (current ?? defaultDecision) == 'allow';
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
        for (final item in permissions)
          item.permission: item.initiallyAllowed,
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
        for (final item in permissions)
          item.permission: item.initiallyAllowed,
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
  });

  factory MiniAppInstalledApp.fromJson(Object? raw) {
    final map = _object(raw);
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
      audit: _objects(map['audit']),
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
        .map((item) => item is Map
            ? _object(item)
            : <String, Object?>{'message': '$item'})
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
        : int.tryParse('$raw');

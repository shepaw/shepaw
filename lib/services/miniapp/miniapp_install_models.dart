/// P1-2 本机自装的帧结果模型（D24 第 9 条、RFC §6.3）。
///
/// 主机是唯一权威：这里只做形状解析，不缓存授权结论、不推断版本。
library;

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
      permission: map['permission'] as String? ?? map['capability'] as String? ?? '',
      capability: map['capability'] as String? ?? '',
      scope: map['scope'] as String? ?? '',
      persistent: map['persistent'] as bool? ?? false,
      defaultDecision: map['default'] as String? ?? 'deny',
      current: map['current'] as String?,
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

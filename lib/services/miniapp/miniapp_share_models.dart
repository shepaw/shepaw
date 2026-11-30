/// P2-E1-2 分享帧的纯数据模型；不引入新的状态框架或序列化代码生成。
library;

Map<String, Object?> _map(Object? raw) => raw is Map
    ? Map<String, Object?>.from(raw)
    : const <String, Object?>{};

List<Object?> _list(Object? raw) =>
    raw is List ? List<Object?>.from(raw) : const <Object?>[];

String _str(Object? raw, [String fallback = '']) =>
    raw is String ? raw : fallback;

int _int(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  return 0;
}

bool _bool(Object? raw) => raw == true;

class MiniAppShareVersion {
  const MiniAppShareVersion({
    required this.appId,
    required this.version,
    required this.packageHash,
    required this.rootHash,
    required this.keyId,
    required this.trustTier,
    required this.lifecycle,
    required this.publishedAt,
    required this.reviewBundlePath,
    required this.reviewBundleHash,
    required this.permissions,
    required this.tests,
    required this.shareable,
  });

  factory MiniAppShareVersion.fromJson(Map<String, Object?> json) {
    return MiniAppShareVersion(
      appId: _str(json['app_id']),
      version: _str(json['version']),
      packageHash: _str(json['package_hash']),
      rootHash: _str(json['root_hash']),
      keyId: _str(json['key_id']),
      trustTier: _str(json['trust_tier']),
      lifecycle: _str(json['lifecycle']),
      publishedAt: _int(json['published_at']),
      reviewBundlePath: _str(json['review_bundle_path']),
      reviewBundleHash: _str(json['review_bundle_hash']),
      permissions: _list(json['permissions']),
      tests: _map(json['tests']),
      shareable: _bool(json['shareable']),
    );
  }

  final String appId;
  final String version;
  final String packageHash;
  final String rootHash;
  final String keyId;
  final String trustTier;
  final String lifecycle;
  final int publishedAt;
  final String reviewBundlePath;
  final String reviewBundleHash;
  final List<Object?> permissions;
  final Map<String, Object?> tests;
  final bool shareable;
}

class MiniAppShareInvite {
  const MiniAppShareInvite({
    required this.appId,
    required this.version,
    required this.source,
    required this.packageHash,
    required this.rootHash,
    required this.publisher,
    required this.publisherId,
    required this.keyId,
    required this.publicKey,
    required this.issuedAt,
    required this.expiresAt,
    required this.manifest,
    required this.versionInfo,
    required this.signatureBundle,
    required this.sourcePolicy,
    required this.tofu,
    required this.payload,
    required this.payloadB64,
    required this.link,
    required this.qrText,
  });

  factory MiniAppShareInvite.fromJson(Map<String, Object?> json) {
    final publisher = _map(json['publisher']);
    final link = _str(json['link']);
    return MiniAppShareInvite(
      appId: _str(json['app_id']),
      version: _str(json['version']),
      source: _str(json['source']),
      packageHash: _str(json['package_hash']),
      rootHash: _str(json['root_hash']),
      publisher: publisher,
      publisherId: _str(json['publisher_id'], _str(publisher['id'])),
      keyId: _str(json['key_id'], _str(publisher['keyId'])),
      publicKey: _str(json['public_key'], _str(publisher['publicKey'])),
      issuedAt: _int(json['issued_at']),
      expiresAt: _int(json['expires_at']),
      manifest: _map(json['manifest']),
      versionInfo: _map(json['version_info']),
      signatureBundle: _map(json['signature_bundle']),
      sourcePolicy: _map(json['source_policy']),
      tofu: _map(json['tofu']),
      payload: _map(json['payload']),
      payloadB64: _str(json['payload_b64']),
      link: link,
      qrText: _str(json['qr_text'], link),
    );
  }

  final String appId;
  final String version;
  final String source;
  final String packageHash;
  final String rootHash;
  final Map<String, Object?> publisher;
  final String publisherId;
  final String keyId;
  final String publicKey;
  final int issuedAt;
  final int expiresAt;
  final Map<String, Object?> manifest;
  final Map<String, Object?> versionInfo;
  final Map<String, Object?> signatureBundle;
  final Map<String, Object?> sourcePolicy;
  final Map<String, Object?> tofu;
  final Map<String, Object?> payload;
  final String payloadB64;
  final String link;
  final String qrText;
}

class MiniAppShareResolution {
  const MiniAppShareResolution({
    required this.appId,
    required this.version,
    required this.source,
    required this.packageHash,
    required this.rootHash,
    required this.publisher,
    required this.publisherId,
    required this.keyId,
    required this.publicKey,
    required this.issuedAt,
    required this.expiresAt,
    required this.manifest,
    required this.versionInfo,
    required this.signatureBundle,
    required this.permissions,
    required this.permissionDiff,
    required this.sourcePolicy,
    required this.tofu,
    required this.install,
  });

  factory MiniAppShareResolution.fromJson(Map<String, Object?> json) {
    final publisher = _map(json['publisher']);
    return MiniAppShareResolution(
      appId: _str(json['app_id']),
      version: _str(json['version']),
      source: _str(json['source']),
      packageHash: _str(json['package_hash']),
      rootHash: _str(json['root_hash']),
      publisher: publisher,
      publisherId: _str(json['publisher_id'], _str(publisher['id'])),
      keyId: _str(json['key_id'], _str(publisher['keyId'])),
      publicKey: _str(json['public_key'], _str(publisher['publicKey'])),
      issuedAt: _int(json['issued_at']),
      expiresAt: _int(json['expires_at']),
      manifest: _map(json['manifest']),
      versionInfo: _map(json['version_info']),
      signatureBundle: _map(json['signature_bundle']),
      permissions: _list(json['permissions']),
      permissionDiff: _list(json['permission_diff']),
      sourcePolicy: _map(json['source_policy']),
      tofu: _map(json['tofu']),
      install: _map(json['install']),
    );
  }

  bool get firstTrust => _bool(tofu['first_trust']);
  String get pinStatus => _str(tofu['status']);
  String get pinCollection =>
      _str(tofu['pin_collection'], 'app_share_pins');
  String get pinId => _str(tofu['pin_id']);
  Map<String, Object?> get pinTuple => _map(tofu['pinned_tuple']);

  final String appId;
  final String version;
  final String source;
  final String packageHash;
  final String rootHash;
  final Map<String, Object?> publisher;
  final String publisherId;
  final String keyId;
  final String publicKey;
  final int issuedAt;
  final int expiresAt;
  final Map<String, Object?> manifest;
  final Map<String, Object?> versionInfo;
  final Map<String, Object?> signatureBundle;
  final List<Object?> permissions;
  final List<Object?> permissionDiff;
  final Map<String, Object?> sourcePolicy;
  final Map<String, Object?> tofu;
  final Map<String, Object?> install;
}

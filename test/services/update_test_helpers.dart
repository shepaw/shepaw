import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'package:shepaw/services/update_signature.dart';

/// 固定测试密钥（32 字节 seed）——绝不用于生产。
final List<int> testSigningSeed = List<int>.filled(32, 7);

const String testChecksum =
    'sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

final Ed25519 _algorithm = Ed25519();

Future<SimpleKeyPair> testKeyPair() =>
    _algorithm.newKeyPairFromSeed(testSigningSeed);

Future<String> testPublicKeyHex() async {
  final pair = await testKeyPair();
  final public = await pair.extractPublicKey();
  return public.bytes
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
}

/// 一份合法的 v2 清单（不含 signature）；用 [signManifest] 签名后使用。
Map<String, dynamic> baseV2Manifest() => <String, dynamic>{
      'schemaVersion': 2,
      'channel': 'stable',
      'platform': 'macos',
      'arch': 'universal',
      'version': '1.0.24',
      'buildNumber': '2',
      'seq': 2,
      'releaseDate': '2026-11-14T00:00:00Z',
      'downloadUrl':
          'https://release.shepaw.com/download/shepaw-1.0.24-macos-universal.tar.gz',
      'fileSize': 1024,
      'checksum': testChecksum,
      'isMandatory': false,
      'rollout': 100,
      'yanked': false,
      'description': 'release notes',
    };

/// 用测试私钥对规范载荷签名，返回可直接交给验签函数的清单。
Future<Map<String, dynamic>> signManifest(Map<String, dynamic> unsigned) async {
  final pair = await testKeyPair();
  final payload = canonicalManifestPayload(unsigned);
  final signature = await _algorithm.sign(
    utf8.encode(payload),
    keyPair: pair,
  );
  return <String, dynamic>{
    ...unsigned,
    'signature': 'ed25519:${base64.encode(signature.bytes)}',
  };
}

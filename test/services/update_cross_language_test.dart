import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/update_signature.dart';

/// 跨语言联调夹具：由 tool/manifest_sign.py 用生产私钥签发的 v2 清单。
/// Dart / Rust / Python 三端必须都能对同一份清单验签通过，
/// 任一端改动规范载荷行序都会让这里的断言失败。
const String _fixturePath = 'test/fixtures/manifest_v2_sample.json';

const String _expectedPayload = 'shepaw-update-manifest-v2\n'
    '2\n'
    'stable\n'
    'macos\n'
    'universal\n'
    '1.0.24\n'
    '2\n'
    '42\n'
    '2026-11-14T00:00:00Z\n'
    '2027-11-14T00:00:00Z\n'
    'https://release.shepaw.com/download/shepaw-1.0.24-macos-release.tar.gz\n'
    '12345678\n'
    'sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n'
    'false\n'
    '100\n'
    'false\n'
    '1.0.20\n'
    '0.1.2';

Map<String, dynamic> _fixture() =>
    jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;

void main() {
  group('跨语言签名夹具（Python 签发 → Dart 验签）', () {
    test('规范载荷与发布端逐字节一致（18 行、无尾随换行）', () {
      final payload = canonicalManifestPayload(_fixture());
      expect(payload, _expectedPayload);
      expect(payload.split('\n').length, 18);
      expect(payload.endsWith('\n'), isFalse);
    });

    test('生产公钥能验证发布端签发的清单', () async {
      expect(await verifyManifestSignature(_fixture()), isTrue);
    });

    test('篡改任一进载荷的字段都会被拒绝', () async {
      for (final field in <String>[
        'version',
        'buildNumber',
        'seq',
        'downloadUrl',
        'checksum',
        'rollout',
        'yanked',
        'minSupportedVersion',
        'minCliVersion',
      ]) {
        final tampered = _fixture();
        tampered[field] = field == 'seq' || field == 'rollout'
            ? 43
            : field == 'yanked'
                ? true
                : field == 'checksum'
                    ? 'sha256:${'b' * 64}'
                    : field == 'downloadUrl'
                        ? 'https://evil.example.com/payload'
                        : 'tampered';
        expect(
          await verifyManifestSignature(tampered),
          isFalse,
          reason: '字段 $field 被篡改后仍验签通过',
        );
      }
    });

    test('删除签名或换掉公钥都拒绝', () async {
      final unsigned = _fixture()..remove('signature');
      expect(await verifyManifestSignature(unsigned), isFalse);
      expect(
        await verifyManifestSignature(
          _fixture(),
          publicKeyHex: '11' * 32,
        ),
        isFalse,
      );
    });
  });
}

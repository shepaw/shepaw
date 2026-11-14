import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/update_model.dart';
import 'package:shepaw/services/update_checksum.dart';
import 'package:shepaw/services/update_service.dart';

import 'update_test_helpers.dart';

void main() {
  group('UpdateService.resolveCheckUri', () {
    test('substitutes platform and appends version query', () {
      final uri = UpdateService.resolveCheckUri(
        baseUrl: 'https://release.shepaw.com',
        endpoint: '/api/v1/latest-{platform}.json',
        platform: 'macos',
        currentVersion: '1.0.22',
        buildNumber: '1',
      );

      expect(uri.origin, 'https://release.shepaw.com');
      expect(uri.path, '/api/v1/latest-macos.json');
      expect(uri.queryParameters['platform'], 'macos');
      expect(uri.queryParameters['currentVersion'], '1.0.22');
      expect(uri.queryParameters['buildNumber'], '1');
    });

    test('keeps a dynamic single endpoint without rewriting the path', () {
      final uri = UpdateService.resolveCheckUri(
        baseUrl: 'https://release.shepaw.com',
        endpoint: '/api/v1/check-update',
        platform: 'android',
        currentVersion: '1.0.22',
        buildNumber: '1',
      );

      expect(uri.path, '/api/v1/check-update');
      expect(uri.queryParameters['platform'], 'android');
    });
  });

  group('UpdateInfo v2 静态清单', () {
    test('解析全部 v2 字段并按完整版本串比较', () {
      final info = UpdateInfo.fromJson(
        baseV2Manifest()
          ..['signature'] = 'ed25519:AAAA'
          ..['version'] = '1.0.23'
          ..['buildNumber'] = '2',
      );

      expect(info.version, '1.0.23');
      expect(info.downloadUrl.contains('macos-universal.tar.gz'), isTrue);
      expect(info.checksum.startsWith('sha256:'), isTrue);
      expect(info.seq, 2);
      expect(info.rollout, 100);
      expect(info.yanked, isFalse);
      expect(info.toJson()['buildNumber'], '2');
      expect(info.toJson()['seq'], 2);

      final current = VersionInfo.parse('1.0.22+9');
      final latest = VersionInfo.parse(info.fullVersion);
      expect(current.isLowerThan(latest), isTrue);
      // 同版本不同 build 也算更新。
      expect(
        VersionInfo.parse('1.0.23+1').isLowerThan(latest),
        isTrue,
      );
    });
  });

  group('UpdateChecksum', () {
    test('accepts sha256 prefix and rejects a mismatch', () {
      const hex =
          '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824';
      expect(
        UpdateChecksum.matchesBytes('hello'.codeUnits, 'sha256:$hex'),
        isTrue,
      );
      expect(
        UpdateChecksum.matchesBytes('hello'.codeUnits, 'sha256:${'0' * 64}'),
        isFalse,
      );
    });

    test('缺 checksum 一律拒绝（v2 不再视为通过）', () {
      expect(UpdateChecksum.matchesBytes([1, 2, 3], null), isFalse);
      expect(UpdateChecksum.matchesBytes([1, 2, 3], ''), isFalse);
      expect(UpdateChecksum.skipWhenMissing, isFalse);
    });

    test('rejects a malformed checksum', () {
      expect(UpdateChecksum.parseExpectedHex('md5:abc'), isNull);
      expect(UpdateChecksum.parseExpectedHex('a' * 64), isNull);
      expect(UpdateChecksum.matchesBytes([1], 'not-a-hash'), isFalse);
      expect(
        () => UpdateChecksum.requireValidChecksum(null),
        throwsA(isA<Exception>()),
      );
    });
  });
}

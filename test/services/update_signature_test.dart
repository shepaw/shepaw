import 'package:flutter_test/flutter_test.dart';

import 'package:shepaw/models/update_model.dart';
import 'package:shepaw/services/update_service.dart';
import 'package:shepaw/services/update_signature.dart';

import 'update_test_helpers.dart';

void main() {
  group('canonicalManifestPayload', () {
    test('严格 18 行、固定行序、bool 小写、可选字段空串、无尾随换行', () {
      final manifest = baseV2Manifest()
        ..['expiry'] = ''
        ..['minSupportedVersion'] = ''
        ..['minCliVersion'] = ''
        ..['isMandatory'] = true
        ..['yanked'] = false
        ..['seq'] = 7
        ..['fileSize'] = 123456;
      final payload = canonicalManifestPayload(manifest);

      const expected = 'shepaw-update-manifest-v2\n'
          '2\n'
          'stable\n'
          'macos\n'
          'universal\n'
          '1.0.24\n'
          '2\n'
          '7\n'
          '2026-11-14T00:00:00Z\n'
          '\n'
          'https://release.shepaw.com/download/shepaw-1.0.24-macos-universal.tar.gz\n'
          '123456\n'
          'sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\n'
          'true\n'
          '100\n'
          'false\n'
          '\n';
      expect(payload, expected);
      // 末尾的换行是第 18 行（空串可选字段）之前的 join 分隔符，
      // 不是额外追加的尾随换行：split 后必须恰好 18 行。
      expect(payload.split('\n').sublist(16), <String>['', '']);
      expect(payload.split('\n').length, 18);
    });

    test('可选字段有值时原样写入，必填字段缺失抛明确异常', () {
      final manifest = baseV2Manifest()
        ..['expiry'] = '2027-01-01T00:00:00Z'
        ..['minSupportedVersion'] = '1.0.10'
        ..['minCliVersion'] = '0.4.0';
      final lines = canonicalManifestPayload(manifest).split('\n');
      expect(lines[9], '2027-01-01T00:00:00Z');
      expect(lines[16], '1.0.10');
      expect(lines[17], '0.4.0');

      final broken = baseV2Manifest()..remove('checksum');
      expect(
        () => canonicalManifestPayload(broken),
        throwsA(isA<UpdateRejected>().having(
          (e) => e.reason,
          'reason',
          UpdateRejectionReason.missingField,
        )),
      );
    });
  });

  group('verifyManifestSignature', () {
    test('测试密钥签发的清单验签通过', () async {
      final publicKeyHex = await testPublicKeyHex();
      final signed = await signManifest(baseV2Manifest());
      expect(
        await verifyManifestSignature(signed, publicKeyHex: publicKeyHex),
        isTrue,
      );
      final detailed =
          await verifyManifestDetailed(signed, publicKeyHex: publicKeyHex);
      expect(detailed.accepted, isTrue);
      expect(detailed.failure, isNull);
    });

    test('篡改任何已签字段都会失败', () async {
      final publicKeyHex = await testPublicKeyHex();
      final signed = await signManifest(baseV2Manifest());
      for (final key in [
        'version',
        'buildNumber',
        'seq',
        'rollout',
        'yanked',
        'minSupportedVersion',
        'downloadUrl',
        'checksum',
        'fileSize',
        'isMandatory',
      ]) {
        final tampered = Map<String, dynamic>.from(signed);
        tampered[key] = switch (key) {
          'seq' => 999,
          'rollout' => 1,
          'yanked' => true,
          'fileSize' => 1,
          'isMandatory' => true,
          _ => 'tampered',
        };
        // 只有值真的变了才断言（isMandatory 原式是 false）。
        if (tampered[key] == signed[key]) continue;
        expect(
          await verifyManifestSignature(tampered, publicKeyHex: publicKeyHex),
          isFalse,
          reason: '篡改 $key 后仍验签通过',
        );
      }
    });

    test('签名缺失 / 格式错 / schemaVersion != 2 有明确失败原因', () async {
      final publicKeyHex = await testPublicKeyHex();
      final unsigned = baseV2Manifest();
      final missing = await verifyManifestDetailed(
        unsigned,
        publicKeyHex: publicKeyHex,
      );
      expect(missing.accepted, isFalse);
      expect(missing.failure, UpdateRejectionReason.missingSignature);

      final badPrefix = Map<String, dynamic>.from(unsigned)
        ..['signature'] = 'rsa:AAAA';
      final malformed = await verifyManifestDetailed(
        badPrefix,
        publicKeyHex: publicKeyHex,
      );
      expect(malformed.failure, UpdateRejectionReason.malformedSignature);

      final badSchema = await signManifest(
        baseV2Manifest()..['schemaVersion'] = 1,
      );
      final schema = await verifyManifestDetailed(
        badSchema,
        publicKeyHex: publicKeyHex,
      );
      expect(schema.failure, UpdateRejectionReason.schemaVersion);

      final badBase64 = Map<String, dynamic>.from(unsigned)
        ..['signature'] = 'ed25519:%%%';
      final decoded = await verifyManifestDetailed(
        badBase64,
        publicKeyHex: publicKeyHex,
      );
      expect(decoded.failure, UpdateRejectionReason.malformedSignature);
    });

    test('schemaVersion 字符串 "2" 与带空白的签名一律拒绝', () async {
      final publicKeyHex = await testPublicKeyHex();
      final signed = await signManifest(baseV2Manifest());
      // 载荷里 "2" 与 2 的文本一致，签名字节也一致；只有原始 Map 的
      // JSON 类型校验能挡住这种无密钥改写。
      final asString = Map<String, dynamic>.from(signed)
        ..['schemaVersion'] = '2';
      final result = await verifyManifestDetailed(
        asString,
        publicKeyHex: publicKeyHex,
      );
      expect(result.accepted, isFalse);
      expect(result.failure, UpdateRejectionReason.schemaVersion);

      final whitespace = Map<String, dynamic>.from(signed)
        ..['signature'] = '${signed['signature']}\n';
      expect(
        (await verifyManifestDetailed(
          whitespace,
          publicKeyHex: publicKeyHex,
        )).failure,
        UpdateRejectionReason.malformedSignature,
      );
      expect(
        (await verifyManifestDetailed(
          signed,
          publicKeyHex: '${'ab' * 32}\n',
        )).failure,
        UpdateRejectionReason.invalidPublicKey,
      );
    });

    test('expiry 显式空串在验签前就被拒绝（与 Python/Rust 一致）', () async {
      final publicKeyHex = await testPublicKeyHex();
      final signed = await signManifest(baseV2Manifest());
      final withEmpty = Map<String, dynamic>.from(signed)..['expiry'] = '';
      final result = await verifyManifestDetailed(
        withEmpty,
        publicKeyHex: publicKeyHex,
      );
      expect(result.accepted, isFalse);
      expect(result.failure, UpdateRejectionReason.invalidField);
    });

    test('正式公钥不能验证测试密钥签发的清单', () async {
      final signed = await signManifest(baseV2Manifest());
      expect(await verifyManifestSignature(signed), isFalse);
    });
  });

  group('isAllowedUpdateUrl', () {
    test('http、陌生 host、userinfo 一律拒绝', () {
      expect(
        isAllowedUpdateUrl('http://release.shepaw.com/a/latest-macos.json'),
        isFalse,
      );
      expect(isAllowedUpdateUrl('https://evil.example.com/a.apk'), isFalse);
      expect(
        isAllowedUpdateUrl('https://release.shepaw.com.evil.com/a.apk'),
        isFalse,
      );
      expect(
        isAllowedUpdateUrl('https://user@github.com/a/b.apk'),
        isFalse,
      );
      expect(isAllowedUpdateUrl(''), isFalse);
      expect(isAllowedUpdateUrl('https://github.com/a\nX'), isFalse);
    });

    test('GitHub 与官方资产域名放行', () {
      for (final host in [
        'release.shepaw.com',
        'github.com',
        'objects.githubusercontent.com',
        'release-assets.githubusercontent.com',
      ]) {
        expect(isAllowedUpdateUrl('https://$host/path/asset.tar.gz'), isTrue,
            reason: host);
      }
    });

    test('非 443 显式端口拒绝，与发布端 verify-manifest 同口径', () {
      expect(
        isAllowedUpdateUrl('https://release.shepaw.com:8443/a/latest.json'),
        isFalse,
      );
      expect(
        isAllowedUpdateUrl('https://github.com:443/a/b.apk'),
        isTrue,
      );
    });
  });

  group('sanitizeUpdateFileName', () {
    const url = 'https://release.shepaw.com/download';
    test('合法 basename 保留', () {
      expect(
        sanitizeUpdateFileName('$url/ShePaw-1.0.24-macos-universal.tar.gz',
            '1.0.24'),
        'ShePaw-1.0.24-macos-universal.tar.gz',
      );
      expect(sanitizeUpdateFileName('$url/app.apk', '1.0.24'), 'app.apk');
      expect(sanitizeUpdateFileName('$url/setup.msi', '1.0.24'), 'setup.msi');
    });

    test('路径穿越 / 非法字符 / 隐藏文件 / 扩展名白名单之外一律拒绝', () {
      for (final bad in [
        '$url/..%2F..%2Fetc%2Fpasswd.apk',
        '$url/evil%20name.apk',
        '$url/.hidden.apk',
        '$url/shepaw.sh',
        '$url/shepaw.tar.bz2',
        '$url/no-extension',
      ]) {
        expect(
          () => sanitizeUpdateFileName(bad, '1.0.24'),
          throwsA(isA<UpdateRejected>()),
          reason: bad,
        );
      }
    });

    test('非白名单 URL 也拒绝', () {
      expect(
        () => sanitizeUpdateFileName('http://evil.example.com/x.apk', '1'),
        throwsA(isA<UpdateRejected>().having(
          (e) => e.reason,
          'reason',
          UpdateRejectionReason.invalidUrl,
        )),
      );
    });

    test('文件名带尾随换行（%0A）不能被末尾匹配绕过', () {
      const url = 'https://release.shepaw.com/download';
      for (final bad in [
        '$url/app.apk%0A',
        '$url/app.apk%0Ainjected',
        '$url/app%0A.apk',
      ]) {
        expect(
          () => sanitizeUpdateFileName(bad, '1.0.24'),
          throwsA(isA<UpdateRejected>().having(
            (e) => e.reason,
            'reason',
            UpdateRejectionReason.invalidFileName,
          )),
          reason: bad,
        );
      }
    });
  });

  group('isAllowedStoreUrl', () {
    test('iOS 商店地址独立白名单，不放行任意 https 站点', () {
      expect(isAllowedStoreUrl('https://apps.apple.com/app/id1'), isTrue);
      expect(
        isAllowedStoreUrl('https://testflight.apple.com/join/ABC'),
        isTrue,
      );
      expect(isAllowedStoreUrl('itms-apps://apps.apple.com/app/id1'), isTrue);
      expect(isAllowedStoreUrl('https://evil.example.com/app/id1'), isFalse);
      expect(
        isAllowedStoreUrl('https://apps.apple.com.evil.com/app/id1'),
        isFalse,
      );
      expect(isAllowedStoreUrl('http://apps.apple.com/app/id1'), isFalse);
      expect(isAllowedStoreUrl('itms-apps://evil.example.com/app'), isFalse);
    });
  });

  group('UpdateService URL 校验', () {
    test('resolveCheckUri 拒绝 http / 陌生 host', () {
      Uri build(String base) => UpdateService.resolveCheckUri(
            baseUrl: base,
            endpoint: '/api/v1/latest-{platform}.json',
            platform: 'macos',
            currentVersion: '1.0.23',
            buildNumber: '1',
          );
      expect(build('https://release.shepaw.com').path,
          '/api/v1/latest-macos.json');
      expect(
        () => build('http://release.shepaw.com'),
        throwsA(isA<UpdateRejected>().having(
          (e) => e.reason,
          'reason',
          UpdateRejectionReason.invalidUrl,
        )),
      );
      expect(
        () => build('https://evil.example.com'),
        throwsA(isA<UpdateRejected>()),
      );
    });

    test('validateCheckUpdateBaseUrl 只允许 HTTPS 白名单', () {
      final service = UpdateService.forTesting();
      expect(
        service.validateCheckUpdateBaseUrl('http://release.shepaw.com'),
        isNull,
      );
      expect(service.validateCheckUpdateBaseUrl('evil.example.com'), isNull);
      expect(
        service.validateCheckUpdateBaseUrl('release.shepaw.com'),
        'https://release.shepaw.com',
      );
      expect(
        service.validateCheckUpdateBaseUrl('https://github.com'),
        'https://github.com',
      );
      // N4：非 443 端口、控制字符一律拒绝，不能存进设置后再每次撞失败冷却。
      expect(
        service.validateCheckUpdateBaseUrl('https://github.com:8443'),
        isNull,
      );
      expect(
        service.validateCheckUpdateBaseUrl('https://github.com:443'),
        'https://github.com',
      );
      expect(service.validateCheckUpdateBaseUrl('github.com\nX'), isNull);
    });
  });

  group('S1/S5 载荷字段 JSON 类型锁定', () {
    test('字符串型 seq / fileSize / rollout / bool 一律验签失败', () async {
      final publicKeyHex = await testPublicKeyHex();
      final signed = await signManifest(baseV2Manifest());
      final replacements = <String, Object>{
        'seq': '2',
        'fileSize': '1024',
        'rollout': '100',
        'isMandatory': 'true',
        'yanked': 'false',
        'schemaVersion': '2',
      };
      for (final entry in replacements.entries) {
        final tampered = Map<String, dynamic>.from(signed)
          ..[entry.key] = entry.value;
        final result = await verifyManifestDetailed(
          tampered,
          publicKeyHex: publicKeyHex,
        );
        expect(result.accepted, isFalse,
            reason: '${entry.key}=${entry.value} 仍能验签通过');
      }
    });

    test('canonicalManifestPayload 拒绝数值/布尔位上的字符串与 double', () {
      for (final key in ['schemaVersion', 'seq', 'fileSize', 'rollout']) {
        for (final bad in <Object>['2', 2.0, 2.5]) {
          expect(
            () => canonicalManifestPayload(
              baseV2Manifest()..[key] = bad,
            ),
            throwsA(isA<UpdateRejected>().having(
              (e) => e.reason,
              'reason',
              UpdateRejectionReason.invalidField,
            )),
            reason: '$key=$bad',
          );
        }
      }
      for (final key in ['isMandatory', 'yanked']) {
        expect(
          () => canonicalManifestPayload(
            baseV2Manifest()..[key] = 'false',
          ),
          throwsA(isA<UpdateRejected>()),
          reason: key,
        );
      }
    });

    test('channel / 可选版本字段在验签前就被拒绝（S7）', () async {
      final publicKeyHex = await testPublicKeyHex();
      final signed = await signManifest(baseV2Manifest());
      for (final entry in <String, Object>{
        'channel': 'rc',
        'minSupportedVersion': '1.0.2\n',
        'minCliVersion': 'v1.0.2',
      }.entries) {
        final tampered = Map<String, dynamic>.from(signed)
          ..[entry.key] = entry.value;
        final result = await verifyManifestDetailed(
          tampered,
          publicKeyHex: publicKeyHex,
        );
        expect(result.accepted, isFalse, reason: entry.key);
        expect(result.failure, UpdateRejectionReason.invalidField);
      }
    });
  });

  group('S6 authority 归一化收紧', () {
    test('percent-encoded host / 反斜杠 / Unicode 空白 / 非字面 443 端口拒绝', () {
      for (final bad in <String>[
        'https://github%2Ecom/a/b.apk',
        'https://github.com\\@evil.example.com/x.apk',
        'https://github.com /x.apk',
        'https://github.com:0443/x.apk',
        'https://github.com:8443/x.apk',
        'https://user@github.com/x.apk',
        'https://github.com./x.apk',
        'https://github.com\nX',
      ]) {
        expect(isAllowedUpdateUrl(bad), isFalse, reason: bad);
        expect(isAllowedStoreUrl(bad), isFalse, reason: bad);
      }
      expect(isAllowedUpdateUrl('https://github.com/x.apk'), isTrue);
      expect(isAllowedUpdateUrl('https://github.com:443/x.apk'), isTrue);
      expect(isAllowedStoreUrl('https://apps.apple.com:443/app/id1'), isTrue);
    });
  });
}

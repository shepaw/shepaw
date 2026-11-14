import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:shepaw/models/update_model.dart';

import 'update_test_helpers.dart';

void main() {
  group('VersionInfo.parse（严格三段 + +build）', () {
    test('合法输入', () {
      final v = VersionInfo.parse('1.2.3+45');
      expect(v.versionString, '1.2.3');
      expect(v.fullVersionString, '1.2.3+45');
      expect(VersionInfo.parseVersionPart('1.2.3').buildNumber, 0);
    });

    test('非法输入一律抛 FormatException', () {
      for (final bad in [
        '1.2.3',
        '1.2+3',
        '1.2.3.4+1',
        'v1.2.3+1',
        '1.2.x+1',
        '1.2.3+',
        '1.2.3+-1',
        '',
        // Dart RegExp 的 `$` 会匹配末尾换行之前，必须显式拒绝控制字符。
        '1.2.3+1\n',
        '1.2.3+1\r',
        '1.2.3+1\ninjected',
      ]) {
        expect(
          () => VersionInfo.parse(bad),
          throwsA(isA<FormatException>()),
          reason: bad,
        );
      }
      for (final bad in ['1.2.3\n', '1.2.3\ninjected', ' 1.2.3']) {
        expect(
          () => VersionInfo.parseVersionPart(bad),
          throwsA(isA<FormatException>()),
          reason: bad,
        );
      }
    });

    test('isLowerThan 比较完整版本（含 buildNumber）', () {
      expect(
        VersionInfo.parse('1.0.24+1')
            .isLowerThan(VersionInfo.parse('1.0.24+2')),
        isTrue,
      );
      expect(
        VersionInfo.parse('1.0.24+2')
            .isLowerThan(VersionInfo.parse('1.0.24+2')),
        isFalse,
      );
      expect(
        VersionInfo.parse('1.0.25+1')
            .isLowerThan(VersionInfo.parse('2.0.0+1')),
        isTrue,
      );
    });
  });

  group('UpdateInfo.fromJson / toJson', () {
    test('必填字段缺失抛带字段名的 FormatException', () {
      for (final key in [
        'schemaVersion',
        'channel',
        'platform',
        'arch',
        'version',
        'buildNumber',
        'seq',
        'releaseDate',
        'downloadUrl',
        'fileSize',
        'checksum',
        'signature',
        'isMandatory',
        'rollout',
        'yanked',
        'description',
      ]) {
        final broken = baseV2Manifest()
          ..['signature'] = 'ed25519:AAAA'
          ..remove(key);
        expect(
          () => UpdateInfo.fromJson(broken),
          throwsA(isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains(key),
          )),
          reason: '缺 $key 应报错',
        );
      }
    });

    test('schemaVersion != 2 / 类型非法 / checksum 格式错都拒绝', () {
      expect(
        () => UpdateInfo.fromJson(
            baseV2Manifest()..['schemaVersion'] = 1),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => UpdateInfo.fromJson(baseV2Manifest()..['seq'] = 'not-a-number'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => UpdateInfo.fromJson(baseV2Manifest()..['isMandatory'] = 'yes'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => UpdateInfo.fromJson(baseV2Manifest()..['checksum'] = 'deadbeef'),
        throwsA(isA<FormatException>()),
      );
    });

    test('toJson 含 buildNumber 与 seq，且能完整往返', () {
      final manifest = baseV2Manifest()
        ..['signature'] = 'ed25519:AAAA'
        ..['expiry'] = '2027-01-01T00:00:00Z'
        ..['minSupportedVersion'] = '1.0.10'
        ..['minCliVersion'] = '0.4.0'
        ..['minMacOSVersion'] = '11.0'
        ..['minAndroidSdk'] = 21;
      final info = UpdateInfo.fromJson(manifest);
      final json = info.toJson();
      expect(json['buildNumber'], '2');
      expect(json['seq'], 2);
      expect(json['schemaVersion'], 2);
      expect(json['yanked'], isFalse);
      expect(info.fullVersion, '1.0.24+2');
      final roundTrip = UpdateInfo.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
      );
      expect(roundTrip.toJson(), json);
    });

    test('schemaVersion 只接受 int 2；末行换行的字段值一律拒绝', () {
      expect(
        () => UpdateInfo.fromJson(
            baseV2Manifest()..['schemaVersion'] = '2'),
        throwsA(isA<FormatException>()),
      );
      for (final key in ['version', 'buildNumber', 'checksum']) {
        final raw = key == 'checksum'
            ? '${baseV2Manifest()[key]}\n'
            : '${baseV2Manifest()[key]}\n';
        expect(
          () => UpdateInfo.fromJson(baseV2Manifest()..[key] = raw),
          throwsA(isA<FormatException>()),
          reason: '$key 带尾随换行仍被接受',
        );
      }
    });

    test('可选载荷字段 expiry 显式空串一律拒绝（三端口径：缺失而非空串）', () {
      expect(
        () => UpdateInfo.fromJson(
          baseV2Manifest()
            ..['signature'] = 'ed25519:AAAA'
            ..['expiry'] = '',
        ),
        throwsA(isA<FormatException>()),
      );
      // 三端一致：Python validate_manifest / Rust is_strict_semver 都拒空串，
      // 可选字段应当从 JSON 里省略，不能给空串。
      expect(
        () => UpdateInfo.fromJson(
          baseV2Manifest()
            ..['signature'] = 'ed25519:AAAA'
            ..['minSupportedVersion'] = '',
        ),
        throwsA(isA<FormatException>()),
      );
      // null / 缺失仍表示「无值」，保证 toJson 往返可用。
      final info = UpdateInfo.fromJson(
        baseV2Manifest()
          ..['signature'] = 'ed25519:AAAA'
          ..['expiry'] = null,
      );
      expect(info.expiry, isNull);
      expect(UpdateInfo.fromJson(info.toJson()).toJson(), info.toJson());
    });

    test('载荷 int/bool 字段拒绝 num、数字串、布尔串（S1/S5）', () {
      Map<String, dynamic> withValue(String key, Object value) =>
          baseV2Manifest()
            ..['signature'] = 'ed25519:AAAA'
            ..[key] = value;
      for (final key in ['schemaVersion', 'seq', 'fileSize', 'rollout']) {
        for (final bad in <Object>['2', 3.0, 2.5]) {
          expect(
            () => UpdateInfo.fromJson(withValue(key, bad)),
            throwsA(isA<FormatException>()),
            reason: '$key=$bad 仍被接受',
          );
        }
      }
      for (final key in ['isMandatory', 'yanked']) {
        for (final bad in <Object>['true', 1]) {
          expect(
            () => UpdateInfo.fromJson(withValue(key, bad)),
            throwsA(isA<FormatException>()),
            reason: '$key=$bad 仍被接受',
          );
        }
      }
      // buildNumber 契约本来就是字符串；minAndroidSdk 不进载荷，可宽松转换。
      final info = UpdateInfo.fromJson(
        baseV2Manifest()
          ..['signature'] = 'ed25519:AAAA'
          ..['buildNumber'] = '12'
          ..['minAndroidSdk'] = '21',
      );
      expect(info.buildNumber, '12');
      expect(info.minAndroidSdk, 21);
    });

    test('channel / 可选版本字段严格校验（S7）', () {
      Map<String, dynamic> withValue(String key, Object value) =>
          baseV2Manifest()
            ..['signature'] = 'ed25519:AAAA'
            ..[key] = value;
      for (final bad in <Object>['rc', '', 'STABLE', 2]) {
        expect(() => UpdateInfo.fromJson(withValue('channel', bad)),
            throwsA(isA<FormatException>()), reason: 'channel=$bad');
      }
      for (final key in ['minSupportedVersion', 'minCliVersion']) {
        for (final bad in <Object>['1.0', '1.0.2\n', ' 1.0.2', 'v1.0.2', 2]) {
          expect(() => UpdateInfo.fromJson(withValue(key, bad)),
              throwsA(isA<FormatException>()), reason: '$key=$bad');
        }
      }
      expect(
        UpdateInfo.fromJson(withValue('minSupportedVersion', '1.0.20'))
            .minSupportedVersion,
        '1.0.20',
      );
    });
  });

  group('平台能力表', () {
    test('按 MANIFEST_V2.md §4 映射', () {
      expect(
        UpdateCapability.forPlatform('android'),
        UpdateCapability.install,
      );
      expect(UpdateCapability.forPlatform('macos'), UpdateCapability.guide);
      expect(UpdateCapability.forPlatform('ios'), UpdateCapability.store);
      expect(
        UpdateCapability.forPlatform('windows'),
        UpdateCapability.download,
      );
      expect(UpdateCapability.forPlatform('linux'), UpdateCapability.download);
      expect(UpdateCapability.forPlatform('web'), UpdateCapability.none);
      expect(UpdateCapability.fromWire('guide'), UpdateCapability.guide);
      expect(UpdateCapability.fromWire(null), UpdateCapability.none);
    });
  });

  test('UpdateCheckResult.isMandatoryFor 是唯一的强制口径', () {
    final info = UpdateInfo.fromJson(
      baseV2Manifest()..['signature'] = 'ed25519:AAAA',
    );
    expect(
      UpdateCheckResult.isMandatoryFor(info, forceUpgrade: false),
      isFalse,
    );
    expect(
      UpdateCheckResult.isMandatoryFor(info, forceUpgrade: true),
      isTrue,
      reason: 'minSupportedVersion 推出的 forceUpgrade 不能丢',
    );
    expect(
      UpdateCheckResult.isMandatoryFor(null, forceUpgrade: true),
      isTrue,
    );
    final result = UpdateCheckResult(
      hasUpdate: true,
      updateInfo: info,
      timestamp: DateTime.utc(2026, 11, 14),
      forceUpgrade: true,
    );
    expect(result.isMandatory, isTrue);
    expect(result.hasPending, isFalse);
  });

  test('UpdateDecisionRecord.fromJson 对坏数据返回 null', () {
    expect(UpdateDecisionRecord.fromJson(null), isNull);
    expect(UpdateDecisionRecord.fromJson('not json'), isNull);
    expect(UpdateDecisionRecord.fromJson('{"decision":"nope"}'), isNull);
    final record = UpdateDecisionRecord(
      decision: UpdateUserDecision.snooze,
      targetVersion: '1.0.24+2',
      timestamp: DateTime.utc(2026, 11, 14),
    );
    final parsed = UpdateDecisionRecord.fromJson(jsonEncode(record.toJson()));
    expect(parsed!.decision, UpdateUserDecision.snooze);
    expect(parsed.targetVersion, '1.0.24+2');
  });
}

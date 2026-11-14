import 'package:flutter_test/flutter_test.dart';

import 'package:shepaw/models/update_model.dart';
import 'package:shepaw/services/update_service.dart';

import 'update_test_helpers.dart';

void main() {
  final now = DateTime.utc(2026, 11, 14, 12);

  Future<UpdateEvaluation> evaluate(
    Map<String, dynamic> manifest, {
    VersionInfo current = const _V(1, 0, 23, 1),
    int lastSeq = 1,
    String installId = 'test-install-id',
    required String publicKeyHex,
  }) =>
      UpdateService.evaluateManifest(
        manifest,
        platform: 'macos',
        arch: 'universal',
        currentVersion: current,
        lastSeq: lastSeq,
        installId: installId,
        now: now,
        publicKeyHex: publicKeyHex,
      );

  test('合法清单按契约顺序全部通过', () async {
    final publicKeyHex = await testPublicKeyHex();
    final signed = await signManifest(baseV2Manifest());
    final result = await evaluate(signed, publicKeyHex: publicKeyHex);
    expect(result.accepted, isTrue);
    expect(result.info!.fullVersion, '1.0.24+2');
    expect(result.forceUpgrade, isFalse);
  });

  test('seq 不严格大于已见最大 seq 时拒绝重放', () async {
    final publicKeyHex = await testPublicKeyHex();
    final signed = await signManifest(baseV2Manifest()..['seq'] = 2);
    final replay = await evaluate(signed, lastSeq: 2, publicKeyHex: publicKeyHex);
    expect(replay.accepted, isFalse);
    expect(replay.reason, UpdateRejectionReason.seqReplay);
    final fresh = await evaluate(signed, lastSeq: 1, publicKeyHex: publicKeyHex);
    expect(fresh.accepted, isTrue);
  });

  test('expiry 过期直接拒绝', () async {
    final publicKeyHex = await testPublicKeyHex();
    final signed = await signManifest(
      baseV2Manifest()..['expiry'] = '2026-11-13T00:00:00Z',
    );
    final result = await evaluate(signed, publicKeyHex: publicKeyHex);
    expect(result.accepted, isFalse);
    expect(result.reason, UpdateRejectionReason.expired);

    final future = await signManifest(
      baseV2Manifest()..['expiry'] = '2027-01-01T00:00:00Z',
    );
    expect((await evaluate(future, publicKeyHex: publicKeyHex)).accepted,
        isTrue);
  });

  test('yanked 给出撤回标记（即便 seq 已见）', () async {
    final publicKeyHex = await testPublicKeyHex();
    final signed = await signManifest(baseV2Manifest()..['yanked'] = true);
    final result =
        await evaluate(signed, lastSeq: 99, publicKeyHex: publicKeyHex);
    expect(result.yanked, isTrue);
    expect(result.accepted, isFalse);
    expect(result.info!.seq, 2);
  });

  test('中6：yanked 排在 URL/expiry/seq 之前，过期+坏 URL 的撤回仍返回 yanked',
      () async {
    final publicKeyHex = await testPublicKeyHex();
    final expiredYanked = await signManifest(
      baseV2Manifest()
        ..['yanked'] = true
        ..['expiry'] = '2026-11-13T00:00:00Z',
    );
    final expired = await evaluate(
      expiredYanked,
      lastSeq: 99,
      publicKeyHex: publicKeyHex,
    );
    expect(expired.yanked, isTrue, reason: '过期不能盖掉撤回');
    expect(expired.reason, isNull);

    final badUrlYanked = await signManifest(
      baseV2Manifest()
        ..['yanked'] = true
        ..['downloadUrl'] = 'https://release.shepaw.com/download/',
    );
    final badUrl = await evaluate(
      badUrlYanked,
      lastSeq: 99,
      publicKeyHex: publicKeyHex,
    );
    expect(badUrl.yanked, isTrue, reason: '坏文件名不能盖掉撤回');
    expect(badUrl.reason, isNull);

    final evilUrlYanked = await signManifest(
      baseV2Manifest()
        ..['yanked'] = true
        ..['downloadUrl'] = 'https://evil.example.com/x.tar.gz',
    );
    expect(
      (await evaluate(evilUrlYanked, lastSeq: 99,
              publicKeyHex: publicKeyHex))
          .yanked,
      isTrue,
    );
  });

  test('rollout 按安装 ID 哈希确定性分桶', () async {
    final publicKeyHex = await testPublicKeyHex();
    var zeroBucketId = '';
    for (var i = 0; i < 200; i++) {
      final candidate = 'device-$i';
      if (UpdateService.rolloutBucket(candidate) == 0) {
        zeroBucketId = candidate;
        break;
      }
    }
    expect(zeroBucketId, isNotEmpty);
    expect(
      UpdateService.rolloutBucket(zeroBucketId),
      UpdateService.rolloutBucket(zeroBucketId),
    );

    final rolloutZero = await signManifest(baseV2Manifest()..['rollout'] = 0);
    final rejected = await evaluate(
      rolloutZero,
      installId: zeroBucketId,
      publicKeyHex: publicKeyHex,
    );
    expect(rejected.reason, UpdateRejectionReason.rollout);

    final rolloutOne = await signManifest(baseV2Manifest()..['rollout'] = 1);
    final accepted = await evaluate(
      rolloutOne,
      installId: zeroBucketId,
      publicKeyHex: publicKeyHex,
    );
    expect(accepted.accepted, isTrue);
  });

  test('minSupportedVersion 触发强制升级', () async {
    final publicKeyHex = await testPublicKeyHex();
    final signed = await signManifest(
      baseV2Manifest()..['minSupportedVersion'] = '1.0.20',
    );
    final forced = await evaluate(
      signed,
      current: const _V(1, 0, 10, 1),
      publicKeyHex: publicKeyHex,
    );
    expect(forced.accepted, isTrue);
    expect(forced.forceUpgrade, isTrue);

    final normal = await evaluate(signed, publicKeyHex: publicKeyHex);
    expect(normal.forceUpgrade, isFalse);
  });

  test('version + buildNumber 严格比较，同版本新 build 也算更新', () async {
    final publicKeyHex = await testPublicKeyHex();
    final signed = await signManifest(baseV2Manifest());
    final sameBuild = await evaluate(
      signed,
      current: const _V(1, 0, 24, 2),
      publicKeyHex: publicKeyHex,
    );
    expect(sameBuild.reason, UpdateRejectionReason.versionNotNewer);
    final oldBuild = await evaluate(
      signed,
      current: const _V(1, 0, 24, 1),
      publicKeyHex: publicKeyHex,
    );
    expect(oldBuild.accepted, isTrue);
  });

  test('验签在版本决策之前：签名不对时不会返回 hasUpdate', () async {
    final signed = await signManifest(baseV2Manifest());
    final result = await evaluate(signed, publicKeyHex: testPublicKeyHexSync());
    expect(result.accepted, isFalse);
    expect(result.reason, UpdateRejectionReason.invalidSignature);
  });

  test('platform / arch / URL / checksum 护栏', () async {
    final publicKeyHex = await testPublicKeyHex();
    final wrongPlatform = await signManifest(
      baseV2Manifest()..['platform'] = 'android',
    );
    expect(
      (await evaluate(wrongPlatform, publicKeyHex: publicKeyHex)).reason,
      UpdateRejectionReason.platformMismatch,
    );
    final wrongArch = await signManifest(
      baseV2Manifest()..['arch'] = 'x86_64',
    );
    expect(
      (await evaluate(wrongArch, publicKeyHex: publicKeyHex)).reason,
      UpdateRejectionReason.archMismatch,
    );
    final badUrl = await signManifest(
      baseV2Manifest()
        ..['downloadUrl'] = 'https://evil.example.com/payload.tar.gz',
    );
    expect(
      (await evaluate(badUrl, publicKeyHex: publicKeyHex)).reason,
      UpdateRejectionReason.invalidUrl,
    );

    // checksum 字段必须 sha256:<64hex>，否则 fromJson 就拒绝。
    expect(
      () => UpdateInfo.fromJson(
        baseV2Manifest()..['checksum'] = 'md5:deadbeef',
      ),
      throwsA(isA<FormatException>()),
    );
  });

  group('update_decision（跳过 / 拒绝 / 稍后共用）', () {
    test('跳过后同版本新 build 仍能提示', () {
      final record = UpdateDecisionRecord(
        decision: UpdateUserDecision.skip,
        targetVersion: '1.0.24+2',
        timestamp: now.subtract(const Duration(hours: 1)),
      );
      expect(
        record.suppresses(
          fullVersion: '1.0.24+2',
          mandatory: false,
          force: false,
          now: now,
        ),
        isTrue,
      );
      expect(
        record.suppresses(
          fullVersion: '1.0.24+3',
          mandatory: false,
          force: false,
          now: now,
        ),
        isFalse,
      );
      expect(
        record.suppresses(
          fullVersion: '1.0.24+2',
          mandatory: true,
          force: false,
          now: now,
        ),
        isFalse,
      );
      expect(
        record.suppresses(
          fullVersion: '1.0.24+2',
          mandatory: false,
          force: true,
          now: now,
        ),
        isFalse,
      );
    });

    test('snooze 有期限、时钟回拨不会永久抑制', () {
      final snooze = UpdateDecisionRecord(
        decision: UpdateUserDecision.snooze,
        targetVersion: '1.0.24+2',
        timestamp: now.subtract(const Duration(hours: 25)),
      );
      expect(
        snooze.suppresses(
          fullVersion: '1.0.24+2',
          mandatory: false,
          force: false,
          now: now,
        ),
        isFalse,
      );
      final future = UpdateDecisionRecord(
        decision: UpdateUserDecision.decline,
        targetVersion: '1.0.24+2',
        timestamp: now.add(const Duration(days: 1)),
      );
      expect(
        future.suppresses(
          fullVersion: '1.0.24+2',
          mandatory: false,
          force: false,
          now: now,
        ),
        isFalse,
      );
    });
  });
}

/// 与正式公钥不同的固定 hex，用于「密钥不匹配」用例。
String testPublicKeyHexSync() => '00' * 32;

class _V extends VersionInfo {
  const _V(int major, int minor, int patch, int build)
      : super(
          major: major,
          minor: minor,
          patch: patch,
          buildNumber: build,
        );
}

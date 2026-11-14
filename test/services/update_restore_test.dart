import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shepaw/models/update_model.dart';
import 'package:shepaw/service_locator.dart';
import 'package:shepaw/services/notification_service.dart';
import 'package:shepaw/services/update_notification_service.dart';
import 'package:shepaw/services/update_secure_download.dart';
import 'package:shepaw/services/update_service.dart';

import 'update_test_helpers.dart';

/// R4#1 / #6 / #8 / #9 / #10 / #15 + N1/N2/N5/N8：缓存、徽章、通知 payload
/// 三条恢复路径与 pending 生命周期的回归测试。
class _PendingFixture {
  const _PendingFixture(this.pending, this.dir, this.info);

  final UpdatePending pending;
  final Directory dir;
  final UpdateInfo info;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime.utc(2026, 11, 14, 12);
  late String publicKeyHex;
  final cancelled = <int>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    publicKeyHex = await testPublicKeyHex();
    cancelled.clear();
    NotificationService.cancelObserver = cancelled.add;
    await getIt.reset();
    UpdateNotificationService().resetForTesting();
  });

  tearDown(() async {
    NotificationService.cancelObserver = null;
    await getIt.reset();
  });

  Map<String, dynamic> manifest({
    bool mandatory = false,
    String? minSupportedVersion = '1.0.20',
    String? expiry,
    bool yanked = false,
    String platform = '',
    String? url,
  }) =>
      baseV2Manifest()
        ..['platform'] = platform.isEmpty
            ? (UpdateService.localPlatform() ?? 'macos')
            : platform
        ..['arch'] = UpdateService.localArch()
        ..['isMandatory'] = mandatory
        ..['minSupportedVersion'] = minSupportedVersion
        ..['expiry'] = expiry
        ..['yanked'] = yanked
        ..['downloadUrl'] = url ??
            'https://release.shepaw.com/download/shepaw-1.0.24-macos-universal.tar.gz';

  UpdateService service({
    String current = '1.0.19+1',
    Directory? directory,
    String? platform,
  }) =>
      UpdateService.forTesting(
        currentVersion: VersionInfo.parse(current),
        now: () => now,
        publicKeyHex: publicKeyHex,
        directory: directory,
        platform: platform,
        arch: platform == null ? null : 'universal',
      );

  Future<void> putCached(Map<String, dynamic> signed) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      UpdateSecureDownload.cachedInfoKey,
      jsonEncode(UpdateInfo.fromJson(signed).toJson()),
    );
    await prefs.setInt(
      UpdateService.prefLastSuccessTimeKey,
      now.subtract(const Duration(hours: 1)).millisecondsSinceEpoch,
    );
  }

  Future<void> putPayload(Map<String, dynamic> info, {bool mandatory = false}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      UpdateNotificationService.prefNotificationPayloadKey,
      jsonEncode(<String, dynamic>{'info': info, 'mandatory': mandatory}),
    );
  }

  /// S3/N2：造一个带完整签名清单、能通过 revalidate 的 pending。
  Future<_PendingFixture> putVerifiedPending({
    int seq = 2,
    String? expiry,
  }) async {
    final dir = await Directory.systemTemp.createTemp('shepaw-pending-');
    addTearDown(() => dir.delete(recursive: true));
    final bytes = utf8.encode('pending bytes');
    final file = File('${dir.path}/ShePaw-1.0.24.apk');
    await file.writeAsBytes(bytes);
    final url = 'https://release.shepaw.com/download/ShePaw-1.0.24.apk';
    final signed = await signManifest(
      baseV2Manifest()
        ..['platform'] = UpdateService.localPlatform() ?? 'macos'
        ..['arch'] = UpdateService.localArch()
        ..['seq'] = seq
        ..['downloadUrl'] = url
        ..['fileSize'] = bytes.length
        ..['checksum'] = 'sha256:${sha256.convert(bytes)}'
        ..['minSupportedVersion'] = '1.0.20'
        ..['expiry'] = expiry,
    );
    final info = UpdateInfo.fromJson(signed);
    final pending = UpdatePending(
      path: file.path,
      version: info.version,
      buildNumber: info.buildNumber,
      seq: info.seq,
      checksum: info.checksum,
      fileSize: info.fileSize,
      downloadUrl: info.downloadUrl,
      platform: info.platform,
      capability: info.capability,
      manifest: Map<String, dynamic>.from(info.toJson()),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      UpdateSecureDownload.pendingKey,
      jsonEncode(pending.toJson()),
    );
    return _PendingFixture(pending, dir, info);
  }

  void configureDownloads(Directory dir) {
    UpdateNotificationService().configureForTesting(
      UpdateSecureDownload(publicKeyHex: publicKeyHex, directory: dir),
    );
  }

  group('forceUpgrade 三条恢复路径', () {
    test('冷却期：minSupportedVersion 推出的强制标记不丢', () async {
      final signed = await signManifest(manifest());
      await putCached(signed);

      final result = await service().checkForUpdate();
      expect(result.hasUpdate, isTrue, reason: result.error);
      expect(result.updateInfo!.isMandatory, isFalse,
          reason: '清单本身 isMandatory=false');
      expect(result.forceUpgrade, isTrue);
      expect(result.isMandatory, isTrue);
    });

    test('徽章恢复：强制更新不被决策抑制，升级后不再显示', () async {
      final signed = await signManifest(manifest());
      SharedPreferences.setMockInitialValues({
        UpdateSecureDownload.cachedInfoKey:
            jsonEncode(UpdateInfo.fromJson(signed).toJson()),
        UpdateService.prefDecisionKey: jsonEncode(
          UpdateDecisionRecord(
            decision: UpdateUserDecision.skip,
            targetVersion: '1.0.24+2',
            timestamp: now.subtract(const Duration(hours: 1)),
          ).toJson(),
        ),
      });
      final forced = service();
      await forced.loadBadgeState();
      expect(forced.showSettingsRedDot, isTrue);
      expect(forced.showCheckUpdateNewBadge, isTrue);

      // 升级后重启：缓存已不比本机新，徽章必须消失。
      final upgraded = service(current: '1.0.24+2');
      await upgraded.loadBadgeState();
      expect(upgraded.showSettingsRedDot, isFalse);
      expect(upgraded.showCheckUpdateNewBadge, isFalse);
      expect(
        (await SharedPreferences.getInstance())
            .getString(UpdateSecureDownload.cachedInfoKey),
        isNull,
      );
    });

    test('通知 payload 恢复：验签 + 版本比较 + 重算强制标记', () async {
      final signed = await signManifest(manifest());
      // payload 里的 mandatory 提示故意写 false，恢复必须自己重算成 true。
      await putPayload(signed, mandatory: false);
      getIt.registerSingleton<UpdateService>(service());

      await UpdateNotificationService().restoreFromLaunchDetails();
      final request = UpdateNotificationService().requests.value;
      expect(request, isNotNull);
      expect(request!.target, UpdateNavTarget.available);
      expect(request.info!.fullVersion, '1.0.24+2');
      expect(request.mandatory, isTrue,
          reason: '不能信 payload 里的 false，也不能只取 info.isMandatory');
      expect(
        (await SharedPreferences.getInstance()).getString(
          UpdateNotificationService.prefNotificationPayloadKey,
        ),
        isNull,
        reason: '一次性 payload 消费后必须删掉',
      );
      expect(cancelled, contains(UpdateSecureDownload.notifIdAvailable));
    });
  });

  group('payload 恢复失败即删 payload', () {
    test('篡改 downloadUrl 的 payload 不产生 UI 请求', () async {
      final signed = await signManifest(manifest());
      final tampered = Map<String, dynamic>.from(signed)
        ..['downloadUrl'] = 'https://evil.example.com/payload.tar.gz';
      await putPayload(tampered);
      getIt.registerSingleton<UpdateService>(service());

      await UpdateNotificationService().restoreFromLaunchDetails();
      expect(UpdateNotificationService().requests.value, isNull);
      expect(
        (await SharedPreferences.getInstance()).getString(
          UpdateNotificationService.prefNotificationPayloadKey,
        ),
        isNull,
      );
    });

    test('升级后残留的旧版本 payload 不再弹旧版本', () async {
      await putPayload(await signManifest(manifest()));
      getIt.registerSingleton<UpdateService>(service(current: '1.0.24+9'));

      await UpdateNotificationService().restoreFromLaunchDetails();
      expect(UpdateNotificationService().requests.value, isNull);
      expect(
        (await SharedPreferences.getInstance()).getString(
          UpdateNotificationService.prefNotificationPayloadKey,
        ),
        isNull,
      );
    });

    test('expiry / yanked 在恢复时重查，yanked 顺带清 pending 与通知', () async {
      final expired = await signManifest(
        manifest(expiry: '2026-11-14T11:00:00Z'),
      );
      await putPayload(expired);
      getIt.registerSingleton<UpdateService>(service());
      await UpdateNotificationService().restoreFromLaunchDetails();
      expect(UpdateNotificationService().requests.value, isNull);
      expect(
        (await SharedPreferences.getInstance()).getString(
          UpdateNotificationService.prefNotificationPayloadKey,
        ),
        isNull,
      );

      UpdateNotificationService().resetForTesting();
      SharedPreferences.setMockInitialValues({});
      final yanked = await signManifest(manifest(yanked: true));
      await putPayload(yanked);
      final fixture = await putVerifiedPending();
      configureDownloads(fixture.dir);
      expect(fixture.pending.fullVersion, '1.0.24+2');
      await UpdateNotificationService().restoreFromLaunchDetails();
      expect(UpdateNotificationService().requests.value, isNull);
      expect(
        (await SharedPreferences.getInstance())
            .getString(UpdateSecureDownload.pendingKey),
        isNull,
      );
      expect(cancelled, contains(UpdateSecureDownload.notifIdReady));
    });
  });

  group('冷却期 expiry / pending', () {
    test('过期缓存不再提示，且缓存被清掉', () async {
      final signed = await signManifest(
        manifest(expiry: '2026-11-14T11:00:00Z'),
      );
      await putCached(signed);
      final result = await service().checkForUpdate();
      expect(result.hasUpdate, isFalse);
      expect(result.rejection, UpdateRejectionReason.expired);
      expect(
        (await SharedPreferences.getInstance())
            .getString(UpdateSecureDownload.cachedInfoKey),
        isNull,
      );
    });

    test('同版本有效 pending 直接返回 pending，不再报 hasUpdate（N2/N8）',
        () async {
      final fixture = await putVerifiedPending();
      configureDownloads(fixture.dir);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        UpdateService.prefLastSuccessTimeKey,
        now.subtract(const Duration(hours: 1)).millisecondsSinceEpoch,
      );
      await prefs.setString(
        UpdateSecureDownload.cachedInfoKey,
        jsonEncode(UpdateInfo.fromJson(await signManifest(manifest())).toJson()),
      );

      final result = await service(directory: fixture.dir).checkForUpdate();
      expect(result.hasUpdate, isFalse);
      expect(result.hasPending, isTrue);
      expect(result.pending!.fullVersion, fixture.pending.fullVersion);
      // N2：pending 阶段强制态不能丢（minSupportedVersion=1.0.20 > 本机 1.0.19）。
      expect(result.updateInfo, isNotNull);
      expect(result.forceUpgrade, isTrue);
      expect(result.isMandatory, isTrue);
      expect(result.minCliVersion, fixture.info.minCliVersion);
      expect(
        prefs.getString(UpdateSecureDownload.cachedInfoKey),
        isNull,
        reason: 'pending 接管后缓存必须作废',
      );
    });
  });

  group('Windows/Linux download 能力', () {
    test('revealFileCommand 给出平台对应的显示命令，不执行下载物', () {
      expect(
        UpdateNotificationService.revealFileCommand(
          'windows',
          'C:/tmp/shepaw.apk',
        ),
        <String>['explorer', r'/select,C:\tmp\shepaw.apk'],
      );
      expect(
        UpdateNotificationService.revealFileCommand('linux', '/tmp/shepaw.msi'),
        <String>['xdg-open', '/tmp'],
      );
      expect(
        UpdateNotificationService.revealFileCommand('macos', '/tmp/shepaw.zip'),
        <String>['open', '-R', '/tmp/shepaw.zip'],
      );
      expect(
        UpdateNotificationService.revealFileCommand('web', '/tmp/x'),
        isNull,
      );
      expect(
        UpdateNotificationService.revealFileCommand('windows', ''),
        isNull,
      );
    });
  });

  group('pending 生命周期', () {
    test('confirmSuccess 只更新通知，不清 pending', () async {
      await putVerifiedPending();
      final notifier = UpdateNotificationService();
      await notifier.confirmSuccess();
      expect(await UpdateSecureDownload().readPending(), isNotNull);
      expect(cancelled, contains(UpdateSecureDownload.notifIdAvailable));
      expect(cancelled, isNot(contains(UpdateSecureDownload.notifIdReady)));
    });

    test('高1：版本没变时「已完成安装」不能清 pending', () async {
      await putVerifiedPending();
      getIt.registerSingleton<UpdateService>(service(current: '1.0.19+1'));
      expect(await UpdateNotificationService().confirmInstalled(), isFalse);
      expect(await UpdateSecureDownload().readPending(), isNotNull);
      // pending 仍在，强制框会被重新驱动。
      expect(await UpdateNotificationService().checkPending(), isTrue);
    });

    test('用户明确「已完成安装」且版本已变化才清 pending 并撤下 9002', () async {
      await putVerifiedPending();
      getIt.registerSingleton<UpdateService>(service(current: '1.0.24+2'));
      expect(await UpdateNotificationService().confirmInstalled(), isTrue);
      expect(await UpdateSecureDownload().readPending(), isNull);
      expect(cancelled, contains(UpdateSecureDownload.notifIdReady));
    });

    test('clearPendingIfInstalled 只在版本变化后清', () async {
      await putVerifiedPending();
      final downloads = UpdateSecureDownload();
      expect(
        await downloads.clearPendingIfInstalled(VersionInfo.parse('1.0.19+1')),
        isFalse,
      );
      expect(await downloads.readPending(), isNotNull);
      expect(
        await downloads.clearPendingIfInstalled(VersionInfo.parse('1.0.24+2')),
        isTrue,
      );
      expect(await downloads.readPending(), isNull);
    });

    test('checkPending 没有 pending 时撤下 9002', () async {
      expect(await UpdateNotificationService().checkPending(), isFalse);
      expect(UpdateNotificationService().requests.value, isNull);
      expect(cancelled, contains(UpdateSecureDownload.notifIdReady));
    });
  });

  group('N1 撤回版本不能从通知 payload 复活', () {
    test('seq 被 yanked 清单推进后，旧 seq 的强制 payload 被拒绝并删除',
        () async {
      final old = await signManifest(
        manifest(mandatory: true)..['seq'] = 42,
      );
      await putPayload(old, mandatory: true);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(UpdateService.prefLastSeqKey, 43);
      getIt.registerSingleton<UpdateService>(service());

      await UpdateNotificationService().restoreFromLaunchDetails();
      expect(UpdateNotificationService().requests.value, isNull);
      expect(
        prefs.getString(UpdateNotificationService.prefNotificationPayloadKey),
        isNull,
      );
    });

    test('端到端：在线命中 yanked 时 payload/storeUrl/pending/通知全清', () async {
      final old = await signManifest(
        manifest(mandatory: true)..['seq'] = 42,
      );
      await putPayload(old, mandatory: true);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        UpdateNotificationService.prefStoreUrlKey,
        'https://apps.apple.com/app/id1',
      );
      final fixture = await putVerifiedPending(seq: 42);
      configureDownloads(fixture.dir);

      final yanked = await signManifest(
        manifest(yanked: true)..['seq'] = 43,
      );
      final client = MockClient(
        (request) async => http.Response(jsonEncode(yanked), 200),
      );
      final svc = UpdateService.forTesting(
        currentVersion: VersionInfo.parse('1.0.19+1'),
        now: () => now,
        publicKeyHex: publicKeyHex,
        client: client,
      );
      getIt.registerSingleton<UpdateService>(svc);
      final result = await svc.checkForUpdate(force: true);
      expect(result.yanked, isTrue);
      expect(
        prefs.getString(UpdateNotificationService.prefNotificationPayloadKey),
        isNull,
      );
      expect(prefs.getString(UpdateNotificationService.prefStoreUrlKey), isNull);
      expect(prefs.getString(UpdateSecureDownload.pendingKey), isNull);

      // 冷启动恢复再也拿不到那份被撤回的强制清单。
      await UpdateNotificationService().restoreFromLaunchDetails();
      expect(UpdateNotificationService().requests.value, isNull);
    });
  });

  group('N1/N3/N13 恢复路径补齐在线护栏', () {
    test('恢复路径拒绝非本机 platform 的合法签名清单', () async {
      final other = UpdateService.localPlatform() == 'ios' ? 'macos' : 'ios';
      final signed = await signManifest(
        manifest(platform: other, url: 'https://apps.apple.com/app/id1'),
      );
      final result = await service().restoreUpdate(signed);
      expect(result.accepted, isFalse);
      expect(result.reason, UpdateRejectionReason.platformMismatch);
    });

    test('恢复路径重查 URL 白名单与 rollout', () async {
      final badUrl = await signManifest(
        manifest(url: 'https://evil.example.com/payload.tar.gz'),
      );
      expect(
        (await service().restoreUpdate(badUrl)).reason,
        UpdateRejectionReason.invalidUrl,
      );
      final zeroRollout = await signManifest(manifest()..['rollout'] = 0);
      expect(
        (await service().restoreUpdate(zeroRollout)).reason,
        UpdateRejectionReason.rollout,
      );
    });

    test('中4：N7 重进下载前 restoreUpdate 拒绝已撤回/过期清单', () async {
      final withdrawn = await signManifest(manifest(yanked: true));
      expect(
        (await service().restoreUpdate(withdrawn)).reason,
        UpdateRejectionReason.yanked,
      );
      final expired = await signManifest(
        manifest(expiry: '2026-11-14T11:00:00Z'),
      );
      expect(
        (await service().restoreUpdate(expired)).reason,
        UpdateRejectionReason.expired,
      );
      final url = await signManifest(
        manifest(url: 'https://evil.example.com/x.tar.gz'),
      );
      expect(
        (await service().restoreUpdate(url)).reason,
        UpdateRejectionReason.invalidUrl,
      );
    });

    test('N13：恢复路径与在线检查一样拒绝非法 minSupportedVersion', () async {
      final bad = await signManifest(
        manifest()..['minSupportedVersion'] = '1.0',
      );
      final restored = await service().restoreUpdate(bad);
      expect(restored.accepted, isFalse);
      expect(restored.reason, UpdateRejectionReason.invalidField);
    });
  });

  group('N5 nav 请求队列', () {
    test('available 不被随后的 pending 覆盖，consumeRequest 每次只消费一条',
        () async {
      await putPayload(await signManifest(manifest()));
      getIt.registerSingleton<UpdateService>(service());
      await UpdateNotificationService().restoreFromLaunchDetails();
      expect(UpdateNotificationService().requests.value!.target,
          UpdateNavTarget.available);

      final fixture = await putVerifiedPending();
      configureDownloads(fixture.dir);
      expect(await UpdateNotificationService().checkPending(), isTrue);
      expect(UpdateNotificationService().requests.value!.target,
          UpdateNavTarget.available);

      UpdateNotificationService().consumeRequest();
      expect(UpdateNotificationService().requests.value!.target,
          UpdateNavTarget.pending);
      UpdateNotificationService().consumeRequest();
      expect(UpdateNotificationService().requests.value, isNull);
    });

    /// 造出 [available, pending] 两条排队请求（中3 复现场景）。
    Future<void> queueTwoRequests(String current) async {
      await putPayload(await signManifest(manifest()));
      getIt.registerSingleton<UpdateService>(service(current: current));
      await UpdateNotificationService().restoreFromLaunchDetails();
      final fixture = await putVerifiedPending();
      configureDownloads(fixture.dir);
      await UpdateNotificationService().checkPending();
      expect(UpdateNotificationService().requests.value, isNotNull);
    }

    test('中3：recordDecision 清空内存队列', () async {
      await queueTwoRequests('1.0.19+1');
      await getIt<UpdateService>()
          .recordDecision(UpdateUserDecision.skip, '1.0.24+2');
      expect(UpdateNotificationService().requests.value, isNull);
    });

    test('中3：setCustomCheckUpdateBaseUrl 清空内存队列', () async {
      await queueTwoRequests('1.0.19+1');
      await getIt<UpdateService>().setCustomCheckUpdateBaseUrl(null);
      expect(UpdateNotificationService().requests.value, isNull);
    });

    test('中2：过期清单的 pending 不再算强制（不弹死锁强制框）', () async {
      final fixture = await putVerifiedPending(
        expiry: '2020-01-01T00:00:00Z',
      );
      configureDownloads(fixture.dir);
      getIt.registerSingleton<UpdateService>(service());
      expect(await UpdateNotificationService().checkPending(), isTrue);
      final request = UpdateNotificationService().requests.value;
      expect(request, isNotNull);
      expect(request!.verified, isFalse);
      expect(request.mandatory, isFalse);
    });

    test('低5：重复 checkPending() 与「处理中」请求按指纹去重', () async {
      final fixture = await putVerifiedPending();
      configureDownloads(fixture.dir);
      getIt.registerSingleton<UpdateService>(service());
      final notifier = UpdateNotificationService();

      await notifier.checkPending();
      await notifier.checkPending();
      expect(notifier.requests.value, isNotNull);
      notifier.consumeRequest();
      expect(notifier.requests.value, isNull,
          reason: '两条相同 pending 请求必须合并成一条');

      // 正在处理的请求也参与去重，避免关掉第一个立刻弹第二个。
      await notifier.checkPending();
      expect(notifier.requests.value, isNull);
      notifier.markRequestHandled();
      await notifier.checkPending();
      expect(notifier.requests.value, isNotNull);
    });

    test('额外：撤回版本集合有上限，不会无限增长', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        UpdateService.prefYankedVersionsKey,
        List<String>.generate(30, (i) => '9.0.$i+1'),
      );
      final yanked = await signManifest(manifest(yanked: true));
      final client = MockClient(
        (request) async => http.Response(jsonEncode(yanked), 200),
      );
      final svc = UpdateService.forTesting(
        currentVersion: VersionInfo.parse('1.0.19+1'),
        now: () => now,
        publicKeyHex: publicKeyHex,
        client: client,
      );
      expect((await svc.checkForUpdate(force: true)).yanked, isTrue);
      final versions =
          prefs.getStringList(UpdateService.prefYankedVersionsKey)!;
      expect(versions.length, lessThanOrEqualTo(UpdateService.maxYankedVersions));
      expect(versions, contains('1.0.24+2'));
    });

    test('中3：confirmInstalled 成功时清空内存队列', () async {
      await queueTwoRequests('1.0.24+2');
      expect(await UpdateNotificationService().confirmInstalled(), isTrue);
      expect(UpdateNotificationService().requests.value, isNull);
    });
  });

  group('中5 同 seq 撤回水位', () {
    test('同 seq 撤回写独立水位，恢复与下载侧都拒绝该版本', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(UpdateService.prefLastSeqKey, 42);
      final old = await signManifest(manifest()..['seq'] = 42);
      final yanked =
          await signManifest(manifest(yanked: true)..['seq'] = 42);
      final client = MockClient(
        (request) async => http.Response(jsonEncode(yanked), 200),
      );
      final svc = UpdateService.forTesting(
        currentVersion: VersionInfo.parse('1.0.19+1'),
        now: () => now,
        publicKeyHex: publicKeyHex,
        client: client,
      );
      final result = await svc.checkForUpdate(force: true);
      expect(result.yanked, isTrue, reason: result.error);
      expect(prefs.getInt(UpdateService.prefYankedSeqKey), 42);
      expect(
        prefs.getStringList(UpdateService.prefYankedVersionsKey),
        contains('1.0.24+2'),
      );
      // 已经读入内存的旧 payload 副本也不能复活。
      expect(
        (await svc.restoreUpdate(old)).reason,
        UpdateRejectionReason.yanked,
      );
      expect(
        await UpdateSecureDownload.isYankedVersion(UpdateInfo.fromJson(old)),
        isTrue,
      );
    });
  });
}

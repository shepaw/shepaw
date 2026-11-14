import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shepaw/models/update_model.dart';
import 'package:shepaw/screens/adaptive_home_screen.dart';
import 'package:shepaw/service_locator.dart';
import 'package:shepaw/services/notification_service.dart';
import 'package:shepaw/services/update_notification_service.dart';
import 'package:shepaw/services/update_secure_download.dart';
import 'package:shepaw/services/update_service.dart';
import 'package:shepaw/services/update_signature.dart';

import 'update_test_helpers.dart';

/// R4#3 + 安全复核第 3 条：iOS 商店地址的独立白名单、清单评估与跳转生产者。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const storeUrl = 'https://apps.apple.com/app/id1234567890';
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

  Map<String, dynamic> iosManifest({String url = storeUrl}) =>
      baseV2Manifest()
        ..['platform'] = 'ios'
        ..['arch'] = 'universal'
        ..['downloadUrl'] = url
        ..['minSupportedVersion'] = '1.0.20'
        ..['isMandatory'] = false;

  Future<UpdateEvaluation> evaluate(
    Map<String, dynamic> signed,
  ) =>
      UpdateService.evaluateManifest(
        signed,
        platform: 'ios',
        arch: 'universal',
        currentVersion: VersionInfo.parse('1.0.19+1'),
        lastSeq: 1,
        installId: 'ios-device',
        now: now,
        publicKeyHex: publicKeyHex,
      );

  group('isAllowedStoreUrl', () {
    test('只放行 https / itms-apps + 商店 host 白名单', () {
      expect(isAllowedStoreUrl(storeUrl), isTrue);
      expect(
        isAllowedStoreUrl('https://testflight.apple.com/join/ABC123'),
        isTrue,
      );
      expect(
        isAllowedStoreUrl('itms-apps://apps.apple.com/app/id1234567890'),
        isTrue,
      );
      expect(
        isAllowedStoreUrl('itms-apps://itunes.apple.com/app/id1234567890'),
        isTrue,
      );
      expect(isAllowedStoreUrl('https://apps.apple.com:443/app/id1'), isTrue);
    });

    test('任意站点 / 相似域名 / 非 443 端口 / http / userinfo 一律拒绝', () {
      for (final bad in <String>[
        'https://evil.example.com/app/id1',
        'https://apps.apple.com.evil.com/app/id1',
        'http://apps.apple.com/app/id1',
        'https://apps.apple.com:8443/app/id1',
        'https://user@apps.apple.com/app/id1',
        'itms-apps://evil.example.com/app/id1',
        'itms-apps://apps.apple.com:80/app/id1',
        'itms-apps://evil.example.com\nX',
        'javascript:alert(1)',
        '',
      ]) {
        expect(isAllowedStoreUrl(bad), isFalse, reason: bad);
      }
    });
  });

  group('evaluateManifest iOS store', () {
    test('商店地址跳过下载 URL host / 扩展名白名单', () async {
      final result = await evaluate(await signManifest(iosManifest()));
      expect(result.accepted, isTrue, reason: result.detail);
      expect(result.info!.capability, UpdateCapability.store);
      expect(result.forceUpgrade, isTrue,
          reason: 'minSupportedVersion 推出的强制标记仍然生效');
    });

    test('生成器式 tar.gz 或非白名单商店地址一律拒绝', () async {
      final archive = await evaluate(
        await signManifest(
          iosManifest(
            url:
                'https://release.shepaw.com/download/shepaw-1.0.24-ios.tar.gz',
          ),
        ),
      );
      expect(archive.reason, UpdateRejectionReason.invalidUrl);

      final evil = await evaluate(
        await signManifest(
          iosManifest(url: 'https://apps.apple.com.evil.com/app/id1'),
        ),
      );
      expect(evil.reason, UpdateRejectionReason.invalidUrl);
    });
  });

  group('store 跳转与持久化', () {
    test('openStore 拒绝陌生 host 且不落盘', () async {
      final notifier = UpdateNotificationService();
      expect(await notifier.openStore('https://evil.example.com/app'), isFalse);
      expect(await notifier.readStoreUrl(), isNull);
    });

    test('routeIosStore 优先用签名清单里的真实 storeUrl，不用陈旧兜底值', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        UpdateNotificationService.prefStoreUrlKey,
        'https://release.shepaw.com/download/ios.tar.gz',
      );
      final info = UpdateInfo.fromJson(await signManifest(iosManifest()));
      // launchUrl 在纯单元测试里没有平台通道，返回 false 属预期；落盘仍会发生。
      await UpdateNotificationService().routeIosStore(info);
      expect(await UpdateNotificationService().readStoreUrl(), storeUrl);
    });

    test('N11：清单 storeUrl 非法时不回退到陈旧的 prefStoreUrlKey', () async {
      const stale = 'https://apps.apple.com/app/id999999';
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        UpdateNotificationService.prefStoreUrlKey,
        stale,
      );
      final info = UpdateInfo.fromJson(
        await signManifest(
          iosManifest(url: 'https://evil.example.com/app/id1'),
        ),
      );
      expect(await UpdateNotificationService().routeIosStore(info), isFalse);
      expect(await UpdateNotificationService().readStoreUrl(), stale,
          reason: '不能用无版本绑定的旧 storeUrl 覆盖或跳转');
    });

    test('notifyUpdateAvailable 对 store 清单持久化真正的 storeUrl', () async {
      getIt.registerSingleton<UpdateService>(
        UpdateService.forTesting(
          currentVersion: VersionInfo.parse('1.0.19+1'),
          now: () => now,
          publicKeyHex: publicKeyHex,
        ),
      );
      final info = UpdateInfo.fromJson(await signManifest(iosManifest()));
      await UpdateNotificationService().notifyUpdateAvailable(
        info,
        title: 'new',
        body: 'new',
        mandatory: true,
      );
      expect(await UpdateNotificationService().readStoreUrl(), storeUrl);
      final payload = (await SharedPreferences.getInstance())
          .getString(UpdateNotificationService.prefNotificationPayloadKey);
      expect(payload, isNotNull);
      expect(
        (jsonDecode(payload!) as Map<String, dynamic>)['mandatory'],
        isTrue,
      );
    });

    test('通知恢复产出 UpdateNavTarget.store，且带重算的 mandatory', () async {
      final signed = await signManifest(iosManifest());
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        UpdateNotificationService.prefNotificationPayloadKey,
        jsonEncode(<String, dynamic>{'info': signed, 'mandatory': false}),
      );
      getIt.registerSingleton<UpdateService>(
        // 恢复路径会校验 platform/arch；单元测试运行在 macOS，注入 iOS。
        UpdateService.forTesting(
          currentVersion: VersionInfo.parse('1.0.19+1'),
          now: () => now,
          publicKeyHex: publicKeyHex,
          platform: 'ios',
          arch: 'universal',
        ),
      );

      await UpdateNotificationService().restoreFromLaunchDetails();
      final request = UpdateNotificationService().requests.value;
      expect(request, isNotNull);
      expect(request!.target, UpdateNavTarget.store);
      expect(request.storeUrl, storeUrl);
      expect(request.mandatory, isTrue);
      expect(request.info, isNotNull);
      expect(requiresMandatoryStoreDialog(request), isTrue,
          reason: '高2：store 恢复必须带 info+mandatory 让 UI 弹强制框');
      expect(cancelled, contains(UpdateSecureDownload.notifIdAvailable));
    });

    Future<void> putStorePayload({required bool mandatory}) async {
      final signed = await signManifest(
        iosManifest()
          ..['isMandatory'] = mandatory
          ..remove('minSupportedVersion'),
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        UpdateNotificationService.prefNotificationPayloadKey,
        jsonEncode(<String, dynamic>{'info': signed, 'mandatory': mandatory}),
      );
      getIt.registerSingleton<UpdateService>(
        UpdateService.forTesting(
          currentVersion: VersionInfo.parse('1.0.19+1'),
          now: () => now,
          publicKeyHex: publicKeyHex,
          platform: 'ios',
          arch: 'universal',
        ),
      );
    }

    test('高2：非强制 iOS store payload 在普通冷启动不自动拉起商店', () async {
      await putStorePayload(mandatory: false);
      // getNotificationAppLaunchDetails() 返回 null → 普通冷启动。
      await UpdateNotificationService().restoreFromLaunchDetails();
      expect(UpdateNotificationService().requests.value, isNull);
      expect(
        (await SharedPreferences.getInstance()).getString(
          UpdateNotificationService.prefNotificationPayloadKey,
        ),
        isNull,
      );
    });

    test('高2：强制 iOS store 恢复仍产出带强制标记的 store 请求', () async {
      await putStorePayload(mandatory: true);
      await UpdateNotificationService().restoreFromLaunchDetails();
      final request = UpdateNotificationService().requests.value;
      expect(request, isNotNull);
      expect(request!.target, UpdateNavTarget.store);
      expect(request.mandatory, isTrue);
      expect(requiresMandatoryStoreDialog(request), isTrue);
    });
  });
}

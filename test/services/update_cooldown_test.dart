import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shepaw/models/update_model.dart';
import 'package:shepaw/services/update_secure_download.dart';
import 'package:shepaw/services/update_service.dart';

import 'update_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late String publicKeyHex;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    publicKeyHex = await testPublicKeyHex();
  });

  Map<String, dynamic> localManifest({String build = '2', int seq = 2}) =>
      baseV2Manifest()
        ..['platform'] = UpdateService.localPlatform() ?? 'macos'
        ..['arch'] = UpdateService.localArch()
        ..['buildNumber'] = build
        ..['seq'] = seq;

  MockClient okClient(Map<String, dynamic> manifest, {int Function()? onCall}) =>
      MockClient((request) async {
        onCall?.call();
        return http.Response(jsonEncode(manifest), 200);
      });

  UpdateService service(
    http.Client client, {
    String current = '1.0.23+1',
  }) =>
      UpdateService.forTesting(
        currentVersion: VersionInfo.parse(current),
        client: client,
        publicKeyHex: publicKeyHex,
      );

  test('冷却期不联网，重新比对本机版本与缓存，一致才返回 hasUpdate', () async {
    final signed = await signManifest(localManifest());
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'update_cached_info',
      jsonEncode(UpdateInfo.fromJson(signed).toJson()),
    );
    await prefs.setInt(
      UpdateService.prefLastSuccessTimeKey,
      DateTime.now().millisecondsSinceEpoch,
    );

    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      throw StateError('冷却期不应联网');
    });
    final svc = service(client);
    final first = await svc.checkForUpdate();
    expect(first.hasUpdate, isTrue, reason: first.error);
    expect(first.updateInfo!.fullVersion, '1.0.24+2');
    expect(calls, 0);

    // 模拟用户已经升级到更高版本：冷却路径必须清缓存并返回无更新。
    svc.testCurrentVersion = VersionInfo.parse('1.0.24+9');
    final second = await svc.checkForUpdate();
    expect(second.hasUpdate, isFalse);
    expect(
      (await SharedPreferences.getInstance()).getString('update_cached_info'),
      isNull,
    );
  });

  test('时钟回拨（未来时间戳）重置冷却，不会永久停检', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      UpdateService.prefLastSuccessTimeKey,
      DateTime.now().add(const Duration(days: 2)).millisecondsSinceEpoch,
    );
    await prefs.setInt(
      UpdateService.prefLastFailureTimeKey,
      DateTime.now().add(const Duration(days: 3)).millisecondsSinceEpoch,
    );

    var calls = 0;
    final signed = await signManifest(localManifest());
    final svc = service(okClient(signed, onCall: () => calls++));
    final result = await svc.checkForUpdate();
    expect(result.hasUpdate, isTrue, reason: result.error);
    expect(calls, 1);
    final after = await SharedPreferences.getInstance();
    expect(after.containsKey(UpdateService.prefLastFailureTimeKey), isFalse);
    expect(after.getInt(UpdateService.prefLastSuccessTimeKey), isNotNull);
  });

  test('失败时清缓存并撤下可用更新，记录真实失败时间戳', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('update_cached_info', '{"old":"junk"}');
    final client = MockClient((request) async {
      throw const SocketException('offline');
    });
    final result = await service(client).checkForUpdate();
    expect(result.hasUpdate, isFalse);
    expect(result.error, isNotNull);
    final after = await SharedPreferences.getInstance();
    expect(after.getString('update_cached_info'), isNull);
    expect(after.getInt(UpdateService.prefLastFailureTimeKey), isNotNull);
  });

  test('跳过后同版本新 build 仍能提示；force 绕过抑制但不改决策', () async {
    final skip = UpdateDecisionRecord(
      decision: UpdateUserDecision.skip,
      targetVersion: '1.0.24+2',
      timestamp: DateTime.now().subtract(const Duration(hours: 1)),
    );
    SharedPreferences.setMockInitialValues({
      UpdateService.prefDecisionKey: jsonEncode(skip.toJson()),
    });

    final same = await signManifest(localManifest());
    final suppressed = await service(okClient(same)).checkForUpdate();
    expect(suppressed.hasUpdate, isFalse);
    expect(
      suppressed.rejection,
      UpdateRejectionReason.decisionSuppressed,
    );

    // 让下一次检查真的走网络（上一次成功已写入 6h 冷却）。
    final prefsAfterSkip = await SharedPreferences.getInstance();
    await prefsAfterSkip.remove(UpdateService.prefLastSuccessTimeKey);

    final newBuild = await signManifest(localManifest(build: '3', seq: 3));
    final prompted = await service(okClient(newBuild)).checkForUpdate();
    expect(prompted.hasUpdate, isTrue, reason: prompted.error);
    expect(prompted.updateInfo!.fullVersion, '1.0.24+3');
    expect(
      (await SharedPreferences.getInstance())
          .getString(UpdateService.prefDecisionKey),
      isNotNull,
      reason: '同一份决策记录应保留，只是不再匹配新 build',
    );

    // force=true 只绕过节流与决策抑制，不做 clearSkippedVersion。
    SharedPreferences.setMockInitialValues({
      UpdateService.prefDecisionKey: jsonEncode(skip.toJson()),
    });
    final forced = await service(okClient(same)).checkForUpdate(force: true);
    expect(forced.hasUpdate, isTrue, reason: forced.error);
    expect(
      (await SharedPreferences.getInstance())
          .getString(UpdateService.prefDecisionKey),
      isNotNull,
    );
  });

  test('成功后才推进 update_last_seq', () async {
    final signed = await signManifest(localManifest(seq: 7));
    final result = await service(okClient(signed)).checkForUpdate();
    expect(result.hasUpdate, isTrue, reason: result.error);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(UpdateService.prefLastSeqKey), 7);

    final replay = await service(okClient(signed)).checkForUpdate(force: true);
    expect(replay.hasUpdate, isFalse);
    expect(replay.rejection, UpdateRejectionReason.seqReplay);
    expect(
      (await SharedPreferences.getInstance())
          .getInt(UpdateService.prefLastSeqKey),
      7,
    );
  });

  test('yanked 清缓存与 pending 并给出结果标记', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('update_cached_info', '{"old":"junk"}');
    await prefs.setString(
      UpdateSecureDownload.pendingKey,
      jsonEncode(const UpdatePending(
        path: '/tmp/fake.apk',
        version: '1.0.23',
        buildNumber: '1',
        seq: 1,
        checksum: testChecksum,
        fileSize: 10,
        downloadUrl: 'https://release.shepaw.com/download/old.apk',
        platform: 'android',
        capability: UpdateCapability.install,
      ).toJson()),
    );
    final yanked = await signManifest(localManifest()..['yanked'] = true);
    final result = await service(okClient(yanked)).checkForUpdate();
    expect(result.yanked, isTrue);
    expect(result.hasUpdate, isFalse);
    final after = await SharedPreferences.getInstance();
    expect(after.getString('update_cached_info'), isNull);
    expect(after.getString(UpdateSecureDownload.pendingKey), isNull);
    expect(after.getInt(UpdateService.prefLastSeqKey), 2);
  });

  test('force:true 不复用后台非 force 的 in-flight Future，会真正再发一次', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      // 第二次请求换更大的 seq，否则会被 seqReplay 拒绝，测不出「真的发了」。
      final signed = await signManifest(localManifest(seq: calls == 1 ? 2 : 3));
      return http.Response(jsonEncode(signed), 200);
    });
    final svc = service(client);
    final background = svc.checkForUpdate();
    final forced = svc.checkForUpdate(force: true);
    expect(identical(background, forced), isFalse);

    final firstResult = await background;
    final forcedResult = await forced;
    expect(firstResult.hasUpdate, isTrue, reason: firstResult.error);
    expect(forcedResult.hasUpdate, isTrue, reason: forcedResult.error);
    expect(calls, 2, reason: 'force 必须等后台结束后再发一次真正的 force 检查');
  });

  test('两个并发 force 检查共享同一个 force in-flight Future', () async {
    final signed = await signManifest(localManifest());
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return http.Response(jsonEncode(signed), 200);
    });
    final svc = service(client);
    final first = svc.checkForUpdate(force: true);
    final second = svc.checkForUpdate(force: true);
    expect(identical(first, second), isTrue);
    await expectLater(first, completes);
    expect(calls, 1);
  });

  test('N10：后台 + 两次 force 只发两次请求，installId 单飞', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final signed = await signManifest(localManifest(seq: calls == 1 ? 2 : 3));
      return http.Response(jsonEncode(signed), 200);
    });
    final svc = service(client);
    final background = svc.checkForUpdate();
    final first = svc.checkForUpdate(force: true);
    final second = svc.checkForUpdate(force: true);
    expect(identical(first, second), isTrue,
        reason: '排队 force 的 Future 必须登记为 in-flight');
    await background;
    final forced = await first;
    expect(forced.hasUpdate, isTrue, reason: forced.error);
    expect(calls, 2);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(UpdateService.prefInstallIdKey), isNotNull);
  });

  test('N4：历史含非 443 端口的自定义域名在读取时被剔除', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('update_custom_base_url', 'https://github.com:8443');
    final svc = service(MockClient((request) async => http.Response('', 200)));
    expect(await svc.getCheckUpdateBaseUrl(), UpdateService.defaultBaseUrl);
    expect(prefs.getString('update_custom_base_url'), isNull);
  });

  test('S4：清单 302 到非白名单 host 直接拒绝，不跟随', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      return http.Response('', 302, headers: const <String, String>{
        'location': 'https://evil.example.com/latest-macos.json',
      });
    });
    final result = await service(client).checkForUpdate(force: true);
    expect(result.hasUpdate, isFalse);
    expect(result.rejection, UpdateRejectionReason.invalidUrl);
    expect(calls, 1, reason: '白名单外的 Location 不应再发请求');
  });

  test('S4：清单 302 到 GitHub 资产域名逐跳放行', () async {
    final signed = await signManifest(localManifest());
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      if (calls == 1) {
        return http.Response('', 302, headers: const <String, String>{
          'location':
              'https://objects.githubusercontent.com/latest-macos.json',
        });
      }
      return http.Response(jsonEncode(signed), 200);
    });
    final result = await service(client).checkForUpdate(force: true);
    expect(result.hasUpdate, isTrue, reason: result.error);
    expect(calls, 2);
  });
}

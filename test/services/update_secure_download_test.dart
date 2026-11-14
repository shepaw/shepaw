import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shepaw/models/update_model.dart';
import 'package:shepaw/services/notification_service.dart';
import 'package:shepaw/services/update_secure_download.dart';

import 'update_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late String publicKeyHex;
  final cancelled = <int>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    publicKeyHex = await testPublicKeyHex();
    cancelled.clear();
    NotificationService.cancelObserver = cancelled.add;
  });

  tearDown(() => NotificationService.cancelObserver = null);

  const assetUrl = 'https://release.shepaw.com/download/ShePaw-1.0.24.apk';

  Map<String, dynamic> unsignedFor(
    List<int> bytes, {
    String? checksum,
    String? url,
    String? platform,
  }) =>
      baseV2Manifest()
        ..['downloadUrl'] = url ?? assetUrl
        ..['fileSize'] = bytes.length
        ..['checksum'] = checksum ?? 'sha256:${sha256.convert(bytes)}'
        ..['platform'] = platform ?? (updateLocalPlatform() ?? 'macos');

  Future<UpdateInfo> infoFor(
    List<int> bytes, {
    String? checksum,
    String? url,
    String? platform,
  }) async {
    final signed = await signManifest(
      unsignedFor(bytes, checksum: checksum, url: url, platform: platform),
    );
    return UpdateInfo.fromJson(signed);
  }

  Future<Directory> tempDir() async {
    final dir = await Directory.systemTemp.createTemp('shepaw-download-');
    addTearDown(() => dir.delete(recursive: true));
    return dir;
  }

  test('https 白名单 + 校验 + 原子 rename + pending 落盘/重校验', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(UpdateSecureDownload.cachedInfoKey, '{"stale":true}');
    final dir = await tempDir();
    final bytes = utf8.encode('verified update bytes');
    final client = _FakeClient([
      _FakeClient.response(200, bytes),
    ]);
    final pending = await UpdateSecureDownload(
      publicKeyHex: publicKeyHex,
    ).download(
      await infoFor(bytes),
      directory: dir,
      client: client,
      attempts: 1,
    );

    expect(client.requested, hasLength(1));
    expect(client.requested.single.toString(), assetUrl);
    expect(pending.path, '${dir.path}/ShePaw-1.0.24.apk');
    expect(File(pending.path).existsSync(), isTrue);
    expect(await File(pending.path).readAsBytes(), bytes);
    expect(File('${dir.path}/ShePaw-1.0.24.apk.part').existsSync(), isFalse);
    expect(pending.capability, isNot(UpdateCapability.store));
    expect(pending.checksum, 'sha256:${sha256.convert(bytes)}');
    expect(pending.manifest, isNotNull,
        reason: 'S3：pending 必须带完整签名清单');
    expect(pending.manifest!['signature'], isA<String>());
    // R4#6：下载成功后清掉「有更新」缓存，重启不再重复发 9001 / 重复给下载入口。
    expect(prefs.getString(UpdateSecureDownload.cachedInfoKey), isNull);
    // N9：下载落地后通知 payload 与 9001 都要撤掉。
    expect(prefs.getString(UpdateSecureDownload.notificationPayloadKey),
        isNull);
    expect(cancelled, contains(UpdateSecureDownload.notifIdAvailable));

    // 用同一个测试公钥 + 同一个目录构造，才能重验签与校验目录归属（N12/S3）。
    final downloads = UpdateSecureDownload(
      publicKeyHex: publicKeyHex,
      directory: dir,
    );
    expect((await downloads.readPending())!.path, pending.path);
    expect(await downloads.revalidate(pending), isTrue);
    expect(
      await downloads.revalidate(
        pending.copyWith(checksum: testChecksum),
      ),
      isFalse,
    );
    expect(
      await downloads.clearPendingIfInstalled(VersionInfo.parse('1.0.24+2')),
      isTrue,
    );
    expect(await downloads.readPending(), isNull);
    // R4#15：清 pending 时撤下「已就绪」通知 9002。
    expect(cancelled, contains(UpdateSecureDownload.notifIdReady));
  });

  test('校验失败删除 .part，不留 pending', () async {
    final dir = await tempDir();
    final bytes = utf8.encode('verified update bytes');
    final wrong = 'sha256:${'0' * 64}';
    final client = _FakeClient([_FakeClient.response(200, bytes)]);
    await expectLater(
      UpdateSecureDownload(publicKeyHex: publicKeyHex).download(
        await infoFor(bytes, checksum: wrong),
        directory: dir,
        client: client,
        attempts: 1,
      ),
      throwsA(isA<UpdateRejected>()),
    );
    expect(File('${dir.path}/ShePaw-1.0.24.apk.part').existsSync(), isFalse);
    expect(File('${dir.path}/ShePaw-1.0.24.apk').existsSync(), isFalse);
    expect(await UpdateSecureDownload().readPending(), isNull);
  });

  test('逐跳重新校验白名单：GitHub 资产域名放行，陌生 host 拒绝', () async {
    final dir = await tempDir();
    final bytes = utf8.encode('github asset bytes');
    final githubRedirect = _FakeClient.response(302, const <int>[],
        headers: const {
          'location':
              'https://objects.githubusercontent.com/ShePaw-1.0.24.apk'
        },
        isRedirect: true);
    final okClient = _FakeClient([
      githubRedirect,
      _FakeClient.response(200, bytes),
    ]);
    final pending = await UpdateSecureDownload(
      publicKeyHex: publicKeyHex,
    ).download(
      await infoFor(bytes),
      directory: dir,
      client: okClient,
      attempts: 1,
    );
    expect(okClient.requested, hasLength(2));
    expect(okClient.requested.last.host,
        'objects.githubusercontent.com');
    expect(pending.path, '${dir.path}/ShePaw-1.0.24.apk');

    final evilClient = _FakeClient([
      _FakeClient.response(302, const <int>[],
          headers: const {'location': 'https://evil.example.com/payload.apk'},
          isRedirect: true),
    ]);
    await expectLater(
      UpdateSecureDownload(publicKeyHex: publicKeyHex).download(
        await infoFor(bytes),
        directory: await tempDir(),
        client: evilClient,
        attempts: 1,
      ),
      throwsA(isA<UpdateRejected>().having(
        (e) => e.reason,
        'reason',
        UpdateRejectionReason.invalidUrl,
      )),
    );
    expect(evilClient.requested, hasLength(1),
        reason: '重定向到陌生 host 后不应再发请求');
  });

  test('非白名单 downloadUrl 或未消毒文件名直接拒绝', () async {
    final dir = await tempDir();
    final bytes = utf8.encode('x');
    final badInfo = UpdateInfo.fromJson(
      await signManifest(
        unsignedFor(bytes, url: 'http://evil.example.com/payload.apk'),
      ),
    );
    await expectLater(
      UpdateSecureDownload(publicKeyHex: publicKeyHex).download(badInfo,
          directory: dir, client: _FakeClient([]), attempts: 1),
      throwsA(isA<UpdateRejected>().having(
        (e) => e.reason,
        'reason',
        UpdateRejectionReason.invalidUrl,
      )),
    );
  });

  test('download() 前重新验签：传入被篡改的 UpdateInfo 一律拒绝', () async {
    final bytes = utf8.encode('x');
    final signed = await signManifest(unsignedFor(bytes));
    final tampered = UpdateInfo.fromJson(
      Map<String, dynamic>.from(signed)
        ..['downloadUrl'] =
            'https://release.shepaw.com/download/other.apk',
    );
    await expectLater(
      UpdateSecureDownload(publicKeyHex: publicKeyHex).download(
        tampered,
        directory: await tempDir(),
        client: _FakeClient([]),
        attempts: 1,
      ),
      throwsA(isA<UpdateRejected>().having(
        (e) => e.reason,
        'reason',
        UpdateRejectionReason.invalidSignature,
      )),
    );
  });

  test('iOS store 能力不允许下载', () async {
    final bytes = utf8.encode('x');
    final ios = UpdateInfo.fromJson(
      await signManifest(
        unsignedFor(bytes, url: 'https://apps.apple.com/app/id123')
          ..['platform'] = 'ios',
      ),
    );
    await expectLater(
      UpdateSecureDownload(publicKeyHex: publicKeyHex).download(
        ios,
        directory: await tempDir(),
        client: _FakeClient([]),
        attempts: 1,
      ),
      throwsA(isA<UpdateRejected>().having(
        (e) => e.reason,
        'reason',
        UpdateRejectionReason.platformMismatch,
      )),
    );
  });

  test('Windows/Linux 指引给出白名单下载页，拒绝陌生站点', () {
    final guidance = UpdateGuidance.desktop(
      'en',
      downloadUrl: assetUrl,
    );
    expect(guidance, contains('Download page: $assetUrl'));
    expect(
      UpdateGuidance.desktop('en',
          downloadUrl: 'https://evil.example.com/x.msi'),
      isNot(contains('evil.example.com')),
    );
  });

  test('N3：download() 由本机平台决定 capability，跨平台签名清单拒绝', () async {
    final bytes = utf8.encode('x');
    final other = updateLocalPlatform() == 'ios' ? 'macos' : 'ios';
    await expectLater(
      UpdateSecureDownload(publicKeyHex: publicKeyHex).download(
        await infoFor(bytes, platform: other),
        directory: await tempDir(),
        client: _FakeClient([]),
        attempts: 1,
      ),
      throwsA(isA<UpdateRejected>().having(
        (e) => e.reason,
        'reason',
        UpdateRejectionReason.platformMismatch,
      )),
    );
  });

  test('N6：超过清单 fileSize 立即拒绝，不留 .part / pending', () async {
    final dir = await tempDir();
    final bytes = utf8.encode('0123456789'); // 10 字节
    // 清单声明只有 5 字节；签名按 5 生成。
    final signed = await signManifest(
      baseV2Manifest()
        ..['downloadUrl'] = assetUrl
        ..['fileSize'] = 5
        ..['checksum'] = 'sha256:${sha256.convert(bytes)}',
    );
    final info = UpdateInfo.fromJson(signed);
    final client = _FakeClient([
      _FakeClient.chunks(200, [
        bytes.sublist(0, 4),
        bytes.sublist(4),
      ]),
    ]);
    await expectLater(
      UpdateSecureDownload(publicKeyHex: publicKeyHex).download(
        info,
        directory: dir,
        client: client,
        attempts: 1,
      ),
      throwsA(isA<UpdateRejected>().having(
        (e) => e.reason,
        'reason',
        UpdateRejectionReason.fileIntegrity,
      )),
    );
    expect(File('${dir.path}/ShePaw-1.0.24.apk.part').existsSync(), isFalse);
    expect(await UpdateSecureDownload().readPending(), isNull);
  });

  test('N6：超时取消订阅并关闭 sink，重试可以重新写同一个 .part', () async {
    final dir = await tempDir();
    final bytes = utf8.encode('retry-ok');
    final client = _FakeClient([
      _FakeClient.hanging(200),
      _FakeClient.response(200, bytes),
    ]);
    final pending = await UpdateSecureDownload(
      publicKeyHex: publicKeyHex,
    ).download(
      await infoFor(bytes),
      directory: dir,
      client: client,
      attempts: 2,
      timeout: const Duration(milliseconds: 30),
    );
    expect(client.requested, hasLength(2));
    expect(await File(pending.path).readAsBytes(), bytes);
    expect(File('${dir.path}/ShePaw-1.0.24.apk.part').existsSync(), isFalse);
  });

  test('S3/N12：无签名清单或越界路径的 pending 一律失效', () async {
    final dir = await tempDir();
    final bytes = utf8.encode('verified update bytes');
    final info = await infoFor(bytes);
    final outside = await tempDir();
    final outsideFile = File('${outside.path}/evil.apk');
    await outsideFile.writeAsBytes(bytes);
    final manifest = Map<String, dynamic>.from(info.toJson());

    UpdatePending pendingFor({
      required String path,
      Map<String, dynamic>? signed,
      String? checksum,
    }) =>
        UpdatePending(
          path: path,
          version: info.version,
          buildNumber: info.buildNumber,
          seq: info.seq,
          checksum: checksum ?? info.checksum,
          fileSize: info.fileSize,
          downloadUrl: info.downloadUrl,
          platform: info.platform,
          capability: info.capability,
          manifest: signed,
        );

    final downloads = UpdateSecureDownload(
      publicKeyHex: publicKeyHex,
      directory: dir,
    );
    final prefs = await SharedPreferences.getInstance();

    // 旧 pending 无 manifest：读到即清理。
    final legacy = pendingFor(path: '${dir.path}/x.apk');
    await prefs.setString(
      UpdateSecureDownload.pendingKey,
      jsonEncode(legacy.toJson()),
    );
    expect(await downloads.readPending(), isNull);
    expect(prefs.getString(UpdateSecureDownload.pendingKey), isNull);

    // 有签名清单但 checksum 被改：字段绑定失败。
    expect(
      await downloads.revalidate(pendingFor(
        path: '${dir.path}/x.apk',
        signed: manifest,
        checksum: testChecksum,
      )),
      isFalse,
    );
    // 文件真实但路径不在 updates 目录：N12 拒绝。
    expect(
      await downloads.revalidate(pendingFor(
        path: outsideFile.path,
        signed: manifest,
      )),
      isFalse,
    );
  });

  test('中4/中5：download() 入口拒绝 yanked / 过期 / 撤回水位清单', () async {
    final bytes = utf8.encode('x');
    Future<UpdateInfo> makeInfo({
      bool yanked = false,
      String? expiry,
    }) async {
      final signed = await signManifest(
        baseV2Manifest()
          ..['platform'] = updateLocalPlatform() ?? 'macos'
          ..['arch'] = 'universal'
          ..['downloadUrl'] = assetUrl
          ..['fileSize'] = bytes.length
          ..['checksum'] = 'sha256:${sha256.convert(bytes)}'
          ..['yanked'] = yanked
          ..['expiry'] = expiry,
      );
      return UpdateInfo.fromJson(signed);
    }

    Future<void> expectRejected(UpdateInfo info,
        UpdateRejectionReason reason) async {
      await expectLater(
        UpdateSecureDownload(publicKeyHex: publicKeyHex).download(
          info,
          directory: await tempDir(),
          client: _FakeClient([]),
          attempts: 1,
        ),
        throwsA(isA<UpdateRejected>().having(
          (e) => e.reason,
          'reason',
          reason,
        )),
      );
    }

    await expectRejected(
      await makeInfo(yanked: true),
      UpdateRejectionReason.yanked,
    );
    await expectRejected(
      await makeInfo(expiry: '2020-01-01T00:00:00Z'),
      UpdateRejectionReason.expired,
    );

    // 同 seq 撤回后，即使手里还留着一份「看起来合法」的旧清单也不能重下载。
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(UpdateSecureDownload.yankedSeqKey, 2);
    await prefs.setStringList(
      UpdateSecureDownload.yankedVersionsKey,
      <String>['1.0.24+2'],
    );
    await expectRejected(await makeInfo(), UpdateRejectionReason.yanked);
  });

  test('中4：revalidate 拒绝已撤回水位的 pending 清单', () async {
    final dir = await tempDir();
    final bytes = utf8.encode('verified update bytes');
    final info = await infoFor(bytes);
    final pending = UpdatePending(
      path: '${dir.path}/ShePaw-1.0.24.apk',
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
    final downloads = UpdateSecureDownload(
      publicKeyHex: publicKeyHex,
      directory: dir,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      UpdateSecureDownload.yankedVersionsKey,
      <String>[info.fullVersion],
    );
    expect(await downloads.revalidate(pending), isFalse);
  });
}

class _FakeClient extends http.BaseClient {
  _FakeClient(this._responses);

  final List<http.StreamedResponse> _responses;
  final List<Uri> requested = <Uri>[];

  static http.StreamedResponse response(
    int status,
    List<int> bytes, {
    Map<String, String> headers = const {},
    bool isRedirect = false,
  }) =>
      http.StreamedResponse(
        Stream<List<int>>.fromIterable([bytes]),
        status,
        contentLength: bytes.length,
        headers: headers,
        isRedirect: isRedirect,
      );

  static http.StreamedResponse chunks(
    int status,
    List<List<int>> parts,
  ) {
    final total = parts.fold<int>(0, (sum, p) => sum + p.length);
    return http.StreamedResponse(
      Stream<List<int>>.fromIterable(parts),
      status,
      contentLength: total,
    );
  }

  /// 永远不发数据也不结束的流，用于超时路径（订阅必须能被 cancel）。
  static http.StreamedResponse hanging(int status) => http.StreamedResponse(
        Stream<List<int>>.fromFuture(Completer<List<int>>().future),
        status,
        contentLength: 0,
      );

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requested.add(request.url);
    if (_responses.isEmpty) throw StateError('unexpected HTTP request');
    return _responses.removeAt(0);
  }

  @override
  void close() {}
}

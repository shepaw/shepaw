import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/miniapp/miniapp_install_service.dart';
import 'package:shepaw/services/miniapp/miniapp_share_models.dart';
import 'package:shepaw/services/miniapp/miniapp_share_service.dart';

import 'miniapp_share_fake_host.dart';

void main() {
  late FakeShareHost host;

  setUp(() => host = FakeShareHost());
  tearDown(() => host.dispose());

  test('share.versions 用管理帧拉已发布版本', () async {
    final service = host.service();
    final versions = await service.loadVersions('com.example.todo');
    expect(versions, hasLength(1));
    expect(versions.first.version, '1.0.0');
    expect(service.status, MiniAppShareStatus.ready);
    final frame = host.lastFrame();
    expect(frame['op'], 'share');
    expect(frame['phase'], 'versions');
    expect(frame['app_id'], 'com.example.todo');
    expect(frame.containsKey('install_session_token'), false);
  });

  test('share.create 默认请求内联 pkg，并把 package_files 暴露给作者侧', () async {
    final service = host.service();
    final invite = await service.createInvite(
      appId: 'com.example.todo',
      version: '1.0.0',
      source: 'link',
      ttlMs: 3600000,
    );
    expect(invite.qrText, invite.link);
    expect(invite.link, contains('source=link&p='));
    expect(invite.link, contains('&pkg='));
    expect(invite.pkgInLink, isTrue);
    expect(invite.packageFiles, samplePackageFiles);
    expect(invite.sourcePolicy['channel_submission'], false);
    expect(service.invite, isNotNull);
    final frame = host.lastFrame();
    expect(frame['phase'], 'create');
    expect(frame['source'], 'link');
    expect(frame['include_package'], isTrue);
    expect(frame['ttl_ms'], 3600000);
  });

  test('includePackage=false 走 E1-2 兼容形状，不内联 pkg', () async {
    final service = host.service();
    final invite = await service.createInvite(
      appId: 'com.example.todo',
      version: '1.0.0',
      source: 'link',
      includePackage: false,
    );
    expect(invite.link, isNot(contains('&pkg=')));
    expect(invite.pkgInLink, isFalse);
    expect(invite.packageFiles, isEmpty);
    expect(invite.packageHint, isNotEmpty);
    expect(host.lastFrame()['include_package'], isFalse);
  });

  test('share.resolve 返回 TOFU 判定与签名包引用', () async {
    final service = host.service();
    final resolution = await service.resolve(
      source: 'group',
      link: sampleGroupShareLink,
    );
    expect(resolution.firstTrust, true);
    expect(resolution.pinCollection, 'app_share_pins');
    expect(resolution.signatureBundle['signature_path'], 'signature.json');
    final frame = host.lastFrame();
    expect(frame['phase'], 'resolve');
    expect(frame['source'], 'group');
    expect(frame['app_id'], 'com.example.todo');
    expect(frame['link'], sampleGroupShareLink);
  });

  test('resolve 暴露对象形 permission_diff、介绍字段与 package_files', () async {
    final service = host.service();
    final link = shareLinkWithPackageFor('group');
    host.onRequest = (phase, frame) =>
        host.result(frame, resolveBody(source: 'group', includePackage: true));
    final resolution = await service.resolve(source: 'group', link: link);
    expect(resolution.packageFiles, samplePackageFiles);
    expect(resolution.pkgInLink, isTrue);
    expect(resolution.name, 'AI 待办');
    expect(resolution.description, '分享版本介绍');
    expect(resolution.icon, 'assets/icon.png');
    expect(resolution.homepage, 'https://example.com/todo');
    expect(resolution.permissionDiff.previousVersion, '0.9.0');
    expect(resolution.permissionDiff.added, <String>['storage.read']);
    expect(resolution.permissionDiff.removed, <String>['notification.push']);
    expect(
      resolution.permissionDiffRows,
      containsAll(<String>[
        '对比版本：0.9.0',
        '新增 storage.read',
        '移除 notification.push',
      ]),
    );
  });

  test('MiniAppShareResolution 仍兼容旧 List<String> permission_diff', () {
    final resolution = MiniAppShareResolution.fromJson(
      resolveBody(
        source: 'link',
        permissionDiff: <Object?>['新增 storage.read'],
      ),
    );
    expect(resolution.permissionDiffRows, <String>['新增 storage.read']);
    expect(resolution.pkgInLink, isFalse);
    expect(resolution.packageFilesError, isNull);
  });

  test('share.create 的 E_PAYLOAD_TOO_LARGE 原样透传给作者侧', () async {
    final service = host.service();
    host.onRequest = (phase, frame) => host.error(
          frame,
          'E_PAYLOAD_TOO_LARGE',
          '链接与帧都放不下包字节；需带外传递',
        );
    await expectLater(
      service.createInvite(
        appId: 'com.example.todo',
        version: '1.0.0',
        source: 'link',
      ),
      throwsA(
        isA<MiniAppInstallException>().having(
          (error) => error.code,
          'code',
          'E_PAYLOAD_TOO_LARGE',
        ),
      ),
    );
    expect(service.status, MiniAppShareStatus.error);
    expect(service.errorCode, 'E_PAYLOAD_TOO_LARGE');
  });

  test('pkg_in_link=false 但 resolve 回传 package_files 时仍能内联安装', () async {
    final service = host.service();
    host.onRequest = (phase, frame) => host.result(
          frame,
          resolveBody(
            source: 'group',
            includePackage: false,
            packageFiles: samplePackageFiles,
          ),
        );
    final resolution = await service.resolve(
      source: 'group',
      link: sampleGroupShareLink,
    );
    expect(resolution.pkgInLink, isFalse);
    expect(resolution.packageFiles, samplePackageFiles);
    expect(resolution.packageFilesError, isNull);
  });

  test('主机返回畸形 package_files 时保留可区分错误状态', () async {
    final service = host.service();
    final malformed = <Object?>[
      <Object?>['app.json', 'YQ'],
      <Object?>['signature.json', ''],
    ];
    host.onRequest = (phase, frame) => host.result(
          frame,
          resolveBody(source: 'group', packageFiles: malformed),
        );
    final resolution = await service.resolve(
      source: 'group',
      link: sampleGroupShareLink,
    );
    expect(resolution.packageFiles, isEmpty);
    expect(resolution.packageFilesError, isNotNull);
    expect(resolution.packageFilesError, contains('主机返回的包文件非法'));
  });

  test('主机错误映射成异常并落到 error 状态', () async {
    final service = host.service();
    host.onRequest = (phase, frame) => host.error(
          frame,
          'E_SHARE_EXPIRED',
          '分享链接已过期',
        );
    await expectLater(
      service.resolve(source: 'link', link: sampleShareLink),
      throwsA(
        isA<MiniAppInstallException>()
            .having((error) => error.code, 'code', 'E_SHARE_EXPIRED'),
      ),
    );
    expect(service.status, MiniAppShareStatus.error);
    expect(service.errorCode, 'E_SHARE_EXPIRED');
  });

  test('self / channel / 非法链接在发帧前被拒', () async {
    final service = host.service();
    await expectLater(
      service.createInvite(
        appId: 'com.example.todo',
        version: '1.0.0',
        source: 'self',
      ),
      throwsA(isA<MiniAppInstallException>()),
    );
    await expectLater(
      service.createInvite(
        appId: 'com.example.todo',
        version: '1.0.0',
        source: 'channel',
      ),
      throwsA(isA<MiniAppInstallException>()),
    );
    await expectLater(
      service.resolve(source: 'channel', link: sampleShareLink),
      throwsA(isA<MiniAppInstallException>()),
    );
    await expectLater(
      service.resolve(source: 'link', link: 'https://not-shepaw.invalid'),
      throwsA(isA<MiniAppInstallException>()),
    );
    expect(host.frames, isEmpty);
    expect(service.status, MiniAppShareStatus.error);
  });
}

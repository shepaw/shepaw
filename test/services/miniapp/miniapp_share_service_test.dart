import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/miniapp/miniapp_install_service.dart';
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

  test('share.create 生成二维码文本并绑定来源', () async {
    final service = host.service();
    final invite = await service.createInvite(
      appId: 'com.example.todo',
      version: '1.0.0',
      source: 'link',
      ttlMs: 3600000,
    );
    expect(invite.qrText, invite.link);
    expect(invite.link, contains('source=link&p='));
    expect(invite.sourcePolicy['channel_submission'], false);
    expect(service.invite, isNotNull);
    final frame = host.lastFrame();
    expect(frame['phase'], 'create');
    expect(frame['source'], 'link');
    expect(frame['ttl_ms'], 3600000);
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

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/app_frames.dart';
import 'package:shepaw/screens/miniapps/miniapp_share_install_confirm_screen.dart';
import 'package:shepaw/screens/miniapps/miniapp_share_landing_screen.dart';
import 'package:shepaw/services/miniapp/miniapp_share_models.dart';

import '../../services/miniapp/miniapp_install_fake_host.dart';
import '../../services/miniapp/miniapp_share_fake_host.dart';

Widget _app(Widget home) => MaterialApp(home: home);

void main() {
  late FakeShareHost shareHost;
  late FakeInstallHost installHost;

  setUp(() {
    shareHost = FakeShareHost();
    installHost = FakeInstallHost();
  });
  tearDown(() {
    shareHost.dispose();
    installHost.dispose();
  });

  testWidgets('落地页显示对象形权限差异 / TOFU / CTA 与无包提示', (tester) async {
    final resolution = MiniAppShareResolution.fromJson(
      resolveBody(source: 'group', firstTrust: true),
    );
    await tester.pumpWidget(_app(MiniAppShareLandingScreen(
      link: sampleGroupShareLink,
      source: 'group',
      service: shareHost.service(),
      initialResolution: resolution,
      clientVersionReader: () async => '1.0.24',
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('miniapp-share-landing')), findsOneWidget);
    expect(find.textContaining('来源：group'), findsOneWidget);
    expect(find.textContaining('keyId：0123456789abcdef'), findsOneWidget);
    expect(find.textContaining('对比版本：0.9.0'), findsOneWidget);
    expect(find.textContaining('新增 storage.read'), findsOneWidget);
    expect(find.textContaining('移除 notification.push'), findsOneWidget);
    expect(find.textContaining('TOFU 首次信任'), findsOneWidget);
    expect(find.textContaining('commit 才会写入'), findsOneWidget);
    expect(find.textContaining('app_share_pins'), findsWidgets);
    expect(find.textContaining('P2-E1-4'), findsOneWidget);
    expect(find.textContaining('本页不直接安装、不直接授权'), findsOneWidget);
    expect(find.byKey(const Key('miniapp-share-install')), findsOneWidget);
    expect(find.byKey(const Key('miniapp-share-package-hint')), findsOneWidget);
    expect(
      tester.widget<FilledButton>(
        find.byKey(const Key('miniapp-share-install')),
      ).onPressed,
      isNull,
      reason: 'packageFiles 为空 / pkgInLink=false 时不能静默发安装帧',
    );
    expect(shareHost.frames, isEmpty);
    expect(installHost.frames, isEmpty);
  });

  testWidgets('有内联 pkg 时 CTA prepareShared 并推到分享安装确认页',
      (tester) async {
    final link = shareLinkWithPackageFor('group');
    final resolution = MiniAppShareResolution.fromJson(
      resolveBody(source: 'group', includePackage: true),
    );
    installHost.onRequest = (op, frame) =>
        installHost.result(frame, sharedPrepareBody());
    await tester.pumpWidget(_app(MiniAppShareLandingScreen(
      link: link,
      source: 'group',
      service: shareHost.service(),
      initialResolution: resolution,
      installService: installHost.service(
        clientVersionReader: () async => '1.0.24',
      ),
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('miniapp-share-package-hint')), findsNothing);
    final cta = find.byKey(const Key('miniapp-share-install'));
    await tester.ensureVisible(cta);
    await tester.pumpAndSettle();
    await tester.tap(cta);
    await pumpShare(tester);

    expect(find.byType(MiniAppShareInstallConfirmScreen), findsOneWidget);
    expect(find.byKey(const Key('miniapp-share-install-intro')), findsOneWidget);
    final frame = installHost.frameFor('install');
    expect(frame['phase'], 'prepare');
    expect(frame['source'], 'group');
    expect(frame['package_files'], samplePackageFiles);
    expect(frame['client_version'], '1.0.24');
    expect(frame['link'], isNot(contains('&pkg=')));
    expect(appFrameBytes(frame), lessThan(kAppFrameMaxBytes));
    expect(shareHost.frames, isEmpty);
  });

  testWidgets('pkg_in_link=false 但主机返回 package_files 时仍允许内联安装',
      (tester) async {
    final resolution = MiniAppShareResolution.fromJson(
      resolveBody(
        source: 'group',
        includePackage: false,
        packageFiles: samplePackageFiles,
      ),
    );
    expect(resolution.pkgInLink, isFalse);
    expect(resolution.packageFiles, samplePackageFiles);
    installHost.onRequest = (op, frame) =>
        installHost.result(frame, sharedPrepareBody());
    await tester.pumpWidget(_app(MiniAppShareLandingScreen(
      link: sampleGroupShareLink,
      source: 'group',
      service: shareHost.service(),
      initialResolution: resolution,
      installService: installHost.service(
        clientVersionReader: () async => '1.0.24',
      ),
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('miniapp-share-package-hint')), findsNothing);
    final cta = find.byKey(const Key('miniapp-share-install'));
    expect(tester.widget<FilledButton>(cta).onPressed, isNotNull);
    await tester.ensureVisible(cta);
    await tester.pumpAndSettle();
    await tester.tap(cta);
    await pumpShare(tester);

    expect(find.byType(MiniAppShareInstallConfirmScreen), findsOneWidget);
    final frame = installHost.frameFor('install');
    expect(frame['package_files'], samplePackageFiles);
    expect(frame['link'], sampleGroupShareLink);
    expect(appFrameBytes(frame), lessThan(kAppFrameMaxBytes));
  });

  testWidgets('主机返回的包文件非法时给可区分提示并禁用 CTA', (tester) async {
    final malformed = <Object?>[
      <Object?>['app.json', 'YQ'],
      <Object?>['signature.json', ''],
    ];
    final resolution = MiniAppShareResolution.fromJson(
      resolveBody(source: 'group', packageFiles: malformed),
    );
    expect(resolution.packageFilesError, isNotNull);
    expect(resolution.packageFiles, isEmpty);
    await tester.pumpWidget(_app(MiniAppShareLandingScreen(
      link: sampleGroupShareLink,
      source: 'group',
      service: shareHost.service(),
      initialResolution: resolution,
      clientVersionReader: () async => '1.0.24',
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('miniapp-share-package-hint')), findsOneWidget);
    expect(find.textContaining('主机返回的包文件非法'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(
        find.byKey(const Key('miniapp-share-install')),
      ).onPressed,
      isNull,
    );
    expect(installHost.frames, isEmpty);
  });
}

Future<void> pumpShare(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
  await tester.pumpAndSettle();
}

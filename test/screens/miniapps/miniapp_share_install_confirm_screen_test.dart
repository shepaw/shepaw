import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/screens/miniapps/miniapp_share_install_confirm_screen.dart';
import 'package:shepaw/services/miniapp/miniapp_install_models.dart';
import 'package:shepaw/services/miniapp/miniapp_share_models.dart';

import '../../services/miniapp/miniapp_install_fake_host.dart';
import '../../services/miniapp/miniapp_share_fake_host.dart';

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: home,
    );

void main() {
  late FakeInstallHost host;

  setUp(() => host = FakeInstallHost());
  tearDown(() => host.dispose());

  MiniAppSharedPrepare prepare() =>
      MiniAppSharedPrepare.fromJson(sharedPrepareBody());

  MiniAppShareInstallConfirmScreen screen(MiniAppSharedPrepare value) =>
      MiniAppShareInstallConfirmScreen(
        service: host.service(clientVersionReader: () async => '1.0.24'),
        prepare: value,
        link: sharedShareLink,
        source: 'group',
        packageFiles: sharedPackageFiles,
        resolution: MiniAppShareResolution.fromJson(
          resolveBody(source: 'group', includePackage: true),
        ),
      );

  testWidgets('确认页展示主机对象形差异 / TOFU / 警告，逐项开关进入 grants',
      (tester) async {
    host.onRequest = (op, frame) {
      if (frame['phase'] == 'commit') {
        return host.result(frame, sharedCommitBody());
      }
      return host.result(frame, sharedPrepareBody());
    };
    await tester.pumpWidget(_app(screen(prepare())));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('miniapp-share-install-confirm')), findsOneWidget);
    expect(find.byKey(const Key('miniapp-share-install-intro')), findsOneWidget);
    expect(find.text('AI 待办'), findsOneWidget);
    expect(find.textContaining('版本 1.2.0'), findsOneWidget);
    expect(find.textContaining('分享版本的介绍文案'), findsOneWidget);
    expect(find.textContaining('发布者：local'), findsOneWidget);
    expect(find.textContaining('keyId 0123456789abcdef'), findsOneWidget);
    expect(find.textContaining('来源：group（群内分发）'), findsOneWidget);
    expect(find.textContaining('可见范围：仅群内成员可见'), findsOneWidget);
    expect(find.byKey(const Key('miniapp-share-tofu-warning')), findsOneWidget);
    expect(find.textContaining('首次信任（TOFU）警告'), findsOneWidget);
    expect(find.byKey(const Key('miniapp-share-permission-diff')), findsOneWidget);
    expect(find.textContaining('对比版本：1.1.0'), findsOneWidget);
    expect(find.textContaining('新增 camera.capture'), findsOneWidget);
    expect(find.textContaining('移除 notification.push'), findsOneWidget);
    expect(find.textContaining('当前 App 版本 1.0.24 低于 minClientVersion 2.0.0'),
        findsOneWidget);
    final pushSwitch =
        find.byKey(const Key('miniapp-share-permission-notification.push'));
    expect(pushSwitch, findsOneWidget);
    expect(tester.widget<SwitchListTile>(pushSwitch).value, isFalse);

    // 用户拒绝 agent.chat：commit 帧里必须是 false，且令牌来自 prepare 回包。
    final agentSwitch =
        find.byKey(const Key('miniapp-share-permission-agent.chat'));
    await tester.ensureVisible(agentSwitch);
    await tester.pumpAndSettle();
    await tester.tap(agentSwitch);
    await tester.pumpAndSettle();
    final submit = find.byKey(const Key('miniapp-share-install-submit'));
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await pumpSharedInstall(tester);

    final commit = host.frameFor('install');
    expect(commit['phase'], 'commit');
    expect(commit['approval_token'], 'apt_shared_1');
    expect(commit['client_version'], '1.0.24');
    expect(commit['package_files'], sharedPackageFiles);
    final grants = commit['grants'] as Map<String, dynamic>;
    expect(grants['agent.chat'], isFalse);
    expect(grants['storage.read'], isTrue);
    expect(grants['camera.capture'], isFalse);
    expect(grants['notification.push'], isFalse);
  });

  testWidgets('一次性令牌失败后重新 prepare，保留用户已关掉的权限',
      (tester) async {
    var commits = 0;
    host.onRequest = (op, frame) {
      if (frame['phase'] == 'commit') {
        commits += 1;
        if (commits == 1) {
          return host.error(
            frame,
            'E_APPROVAL_REQUIRED',
            '确认令牌已过期',
          );
        }
        return host.result(frame, sharedCommitBody());
      }
      return host.result(frame, sharedPrepareBody(token: 'apt_shared_2'));
    };
    await tester.pumpWidget(_app(screen(prepare())));
    await tester.pumpAndSettle();

    final agentSwitch =
        find.byKey(const Key('miniapp-share-permission-agent.chat'));
    await tester.ensureVisible(agentSwitch);
    await tester.pumpAndSettle();
    await tester.tap(agentSwitch);
    await tester.pumpAndSettle();
    final submit = find.byKey(const Key('miniapp-share-install-submit'));
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await pumpSharedInstall(tester);

    expect(find.byType(MiniAppShareInstallConfirmScreen), findsOneWidget);
    expect(find.byKey(const Key('miniapp-share-install-submit')), findsOneWidget);
    expect(
      host.frames.where((frame) => frame['phase'] == 'prepare').length,
      1,
      reason: '失败后必须重新 prepare 换一次性令牌',
    );
    // SnackBar 与重新 prepare 各有异步计时；等按钮真正恢复成可提交状态。
    await waitForSubmitReady(tester, submit);
    // SnackBar 的 4 秒计时也要走完，避免遮住第二次点击。
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await waitForSubmitReady(tester, submit);
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await pumpSharedInstall(tester);

    final commitFrames = host.frames
        .where((frame) => frame['phase'] == 'commit')
        .toList(growable: false);
    expect(commitFrames, hasLength(2));
    expect(commitFrames.first['approval_token'], 'apt_shared_1');
    expect(commitFrames.last['approval_token'], 'apt_shared_2');
    expect(
      (commitFrames.last['grants'] as Map<String, dynamic>)['agent.chat'],
      isFalse,
      reason: '重新 prepare 不能把用户关掉的权限恢复成默认 allow',
    );
  });
}

Future<void> pumpSharedInstall(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
  await tester.pumpAndSettle();
}

Future<void> waitForSubmitReady(WidgetTester tester, Finder submit) async {
  var ready = false;
  for (var i = 0; i < 30 && !ready; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
    final button = tester.widget<FilledButton>(submit);
    final child = button.child;
    ready = button.onPressed != null &&
        child is Text &&
        child.data == '确认安装到本机';
  }
  expect(ready, isTrue, reason: '重新 prepare 后按钮应恢复成可提交状态');
  await tester.pumpAndSettle();
}

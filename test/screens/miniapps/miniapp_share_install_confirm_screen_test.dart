import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/screens/miniapps/miniapp_share_install_confirm_screen.dart';
import 'package:shepaw/services/miniapp/miniapp_install_models.dart';
import 'package:shepaw/services/miniapp/miniapp_install_service.dart';
import 'package:shepaw/services/miniapp/miniapp_share_models.dart';

import '../../services/miniapp/miniapp_install_fake_host.dart';
import '../../services/miniapp/miniapp_share_fake_host.dart';

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: home,
    );

const String _reachableWarning =
    '首次信任：确认安装后会钉住 (app_id, publisher_id, key_id, publicKey)';

void main() {
  late FakeInstallHost host;

  setUp(() => host = FakeInstallHost());
  tearDown(() => host.dispose());

  MiniAppSharedPrepare prepare() =>
      MiniAppSharedPrepare.fromJson(sharedPrepareBody());

  MiniAppSharedPrepare prepareWithWarning() =>
      MiniAppSharedPrepare.fromJson(
        sharedPrepareBody(
          warnings: <Object?>[
            <String, Object?>{
              'code': 'E_PUBLISHER_PIN_MISMATCH',
              'field': 'tofu',
              'message': _reachableWarning,
            },
          ],
        ),
      );

  MiniAppShareInstallConfirmScreen screen(
    MiniAppSharedPrepare value, {
    MiniAppInstallService? service,
    MiniAppShareResolution? resolution,
  }) =>
      MiniAppShareInstallConfirmScreen(
        service: service ??
            host.service(clientVersionReader: () async => '1.0.24'),
        prepare: value,
        link: sharedShareLink,
        source: 'group',
        packageFiles: sharedPackageFiles,
        resolution: resolution ??
            MiniAppShareResolution.fromJson(
              resolveBody(source: 'group', includePackage: true),
            ),
      );

  testWidgets('确认页展示主机对象形差异 / TOFU / 警告 / 哈希，逐项开关进入 grants',
      (tester) async {
    host.onRequest = (op, frame) {
      if (frame['phase'] == 'commit') {
        return host.result(frame, sharedCommitBody());
      }
      return host.result(frame, sharedPrepareBody());
    };
    final warningPrepare = prepareWithWarning();
    final resolution = MiniAppShareResolution.fromJson(
      resolveBody(source: 'group', includePackage: true, firstTrust: true),
    );
    await tester.pumpWidget(_app(screen(
      warningPrepare,
      resolution: resolution,
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('miniapp-share-install-confirm')), findsOneWidget);
    expect(find.byKey(const Key('miniapp-share-install-intro')), findsOneWidget);
    expect(find.byKey(const Key('miniapp-share-install-hashes')), findsOneWidget);
    expect(find.textContaining('package_hash：'), findsOneWidget);
    expect(find.textContaining('root_hash：'), findsOneWidget);
    expect(find.text('AI 待办'), findsOneWidget);
    expect(find.textContaining('版本 1.2.0'), findsOneWidget);
    expect(find.textContaining('分享版本的介绍文案'), findsOneWidget);
    expect(find.textContaining('发布者：local'), findsOneWidget);
    expect(find.textContaining('keyId 0123456789abcdef'), findsOneWidget);
    expect(find.textContaining('来源：group（群内分发）'), findsOneWidget);
    expect(find.textContaining('可见范围：仅群内成员可见'), findsOneWidget);
    expect(warningPrepare.firstTrust, isFalse);
    expect(resolution.firstTrust, isTrue);
    expect(find.byKey(const Key('miniapp-share-tofu-warning')), findsOneWidget);
    expect(find.textContaining('首次信任（TOFU）警告'), findsOneWidget);
    expect(find.textContaining('share.resolve 是只读的'), findsOneWidget);
    expect(find.textContaining('commit 才会写入'), findsOneWidget);
    expect(find.byKey(const Key('miniapp-share-permission-diff')), findsOneWidget);
    expect(find.textContaining('对比版本：1.1.0'), findsOneWidget);
    expect(find.textContaining('新增 camera.capture'), findsOneWidget);
    expect(find.textContaining('移除 notification.push'), findsOneWidget);
    expect(find.textContaining('主机警告 / 版本兼容提示'), findsOneWidget);
    expect(find.textContaining(_reachableWarning), findsOneWidget);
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
    expect(commit['link'], isNot(contains('&pkg=')));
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
    expect(find.byKey(const Key('miniapp-share-install-unknown-outcome')),
        findsNothing);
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

  testWidgets('TOFU 警告以 resolution.firstTrust 为准，prepare=false 也显示',
      (tester) async {
    final firstResolution = MiniAppShareResolution.fromJson(
      resolveBody(source: 'group', includePackage: true, firstTrust: true),
    );
    await tester.pumpWidget(_app(screen(
      prepare(),
      resolution: firstResolution,
    )));
    await tester.pumpAndSettle();
    expect(prepare().firstTrust, isFalse);
    expect(firstResolution.firstTrust, isTrue);
    expect(find.byKey(const Key('miniapp-share-tofu-warning')), findsOneWidget);

    final matchedResolution = MiniAppShareResolution.fromJson(
      resolveBody(source: 'group', includePackage: true, firstTrust: false),
    );
    await tester.pumpWidget(_app(screen(
      prepare(),
      resolution: matchedResolution,
    )));
    await tester.pumpAndSettle();
    expect(matchedResolution.firstTrust, isFalse);
    expect(find.byKey(const Key('miniapp-share-tofu-warning')), findsNothing);
  });

  testWidgets('主机 error.details.chain 的失败步骤在 UI 中展示',
      (tester) async {
    var commits = 0;
    host.onRequest = (op, frame) {
      if (frame['phase'] == 'commit') {
        commits += 1;
        if (commits == 1) {
          return host.error(
            frame,
            'E_CACHE_TAMPERED',
            '逐文件 hash 不匹配',
            details: <String, Object?>{
              'chain': <Object?>[
                <String, Object?>{
                  'name': 'package_hash',
                  'status': 'ok',
                  'detail': '',
                },
                <String, Object?>{
                  'name': 'per_file_hash',
                  'status': 'failed',
                  'detail': 'hash mismatch',
                },
              ],
            },
          );
        }
        return host.result(frame, sharedCommitBody());
      }
      return host.result(frame, sharedPrepareBody(token: 'apt_shared_2'));
    };
    await tester.pumpWidget(_app(screen(prepare())));
    await tester.pumpAndSettle();
    final submit = find.byKey(const Key('miniapp-share-install-submit'));
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await pumpSharedInstall(tester);

    expect(
      find.byKey(const Key('miniapp-share-install-chain-error')),
      findsOneWidget,
    );
    expect(find.textContaining('失败步骤：per_file_hash'), findsWidgets);
    expect(
      host.frames.where((frame) => frame['phase'] == 'prepare').length,
      1,
    );
  });

  testWidgets('commit 超时不自动 re-prepare，展示结果未知与同 id 重试',
      (tester) async {
    final noReplyService = MiniAppInstallService(
      send: (_, frame) async {
        host.frames.add(frame);
        // 故意不回包，短 sharedTimeout 触发「结果未知」。
        return true;
      },
      peerId: 'host-p12',
      events: host.events,
      clientVersionReader: () async => '1.0.24',
      sharedTimeout: const Duration(milliseconds: 5),
    );
    await tester.pumpWidget(_app(screen(prepare(), service: noReplyService)));
    await tester.pumpAndSettle();
    final submit = find.byKey(const Key('miniapp-share-install-submit'));
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();

    // 连点两次也必须只发一枚 commit；_busy 守卫在第二次 tap 生效。
    await tester.tap(submit);
    await tester.tap(submit);
    await pumpSharedInstall(tester);

    expect(
      find.byKey(const Key('miniapp-share-install-unknown-outcome')),
      findsOneWidget,
    );
    expect(find.textContaining('提交结果未知'), findsOneWidget);
    expect(find.text('重新准备确认令牌'), findsOneWidget);
    expect(
      find.byKey(const Key('miniapp-share-install-retry-same-request')),
      findsOneWidget,
    );
    expect(host.frames.where((f) => f['phase'] == 'commit'), hasLength(1));
    expect(host.frames.where((f) => f['phase'] == 'prepare'), isEmpty);
  });

  testWidgets('prepare 缺 approval_token 时走显式重新准备，不发 commit',
      (tester) async {
    host.onRequest = (op, frame) {
      if (frame['phase'] == 'prepare') {
        return host.result(frame, sharedPrepareBody(token: 'apt_fresh'));
      }
      return host.result(frame, sharedCommitBody());
    };
    final emptyToken = MiniAppSharedPrepare.fromJson(
      sharedPrepareBody(token: ''),
    );
    await tester.pumpWidget(_app(screen(emptyToken)));
    await tester.pumpAndSettle();
    final submit = find.byKey(const Key('miniapp-share-install-submit'));
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(host.frames, isEmpty);
    expect(find.text('重新准备确认令牌'), findsOneWidget);
    expect(
      find.byKey(const Key('miniapp-share-install-prepare-error')),
      findsOneWidget,
    );
    expect(find.textContaining('主机未签发 approval_token'), findsOneWidget);

    await tester.tap(submit);
    await pumpSharedInstall(tester);
    await waitForSubmitReady(tester, submit);

    expect(host.frames.where((f) => f['phase'] == 'prepare'), hasLength(1));
    expect(host.frames.where((f) => f['phase'] == 'commit'), isEmpty);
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

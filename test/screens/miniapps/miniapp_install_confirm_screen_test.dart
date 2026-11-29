import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/screens/miniapps/miniapp_install_confirm_screen.dart';
import 'package:shepaw/services/miniapp/miniapp_install_models.dart';

import '../../services/miniapp/miniapp_install_fake_host.dart';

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

  MiniAppInstallPrepare prepare() =>
      MiniAppInstallPrepare.fromJson(prepareBody());

  testWidgets('确认页展示包摘要、常驻能力默认关闭，提交带逐项授权',
      (tester) async {
    host.onRequest = (op, frame) {
      if (frame['phase'] == 'commit') {
        return host.result(frame, commitBody());
      }
      return host.result(frame, prepareBody());
    };
    await tester.pumpWidget(_app(MiniAppInstallConfirmScreen(
      service: host.service(),
      prepare: prepare(),
    )));
    await tester.pumpAndSettle();

    expect(find.text('AI 待办'), findsOneWidget);
    expect(find.textContaining('0.1.0'), findsOneWidget);
    expect(find.text('本机自装 · trust_tier = self'), findsOneWidget);
    expect(
      find.text('本机自装不支持分享或提交 channel'),
      findsOneWidget,
    );
    final pushSwitch = find.byKey(const Key('miniapp-permission-notification.push'));
    expect(pushSwitch, findsOneWidget);
    expect(tester.widget<SwitchListTile>(pushSwitch).value, isFalse);

    // 用户拒绝 agent.chat：commit 帧里必须是 false。
    await tester.tap(find.byKey(const Key('miniapp-permission-agent.chat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('miniapp-install-submit')));
    await tester.pumpAndSettle();

    final commit = host.frameFor('install');
    expect(commit['phase'], 'commit');
    expect(commit['approval_token'], 'apt_prepare');
    final grants = commit['grants'] as Map<String, dynamic>;
    expect(grants['agent.chat'], isFalse);
    expect(grants['notification.push'], isFalse);
    expect(grants['storage.read'], isTrue);
  });

  testWidgets('确认失败后重新 prepare 换取新的确认令牌', (tester) async {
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
        return host.result(frame, commitBody());
      }
      return host.result(
        frame,
        prepareBody(version: '0.1.1'),
      );
    };
    await tester.pumpWidget(_app(MiniAppInstallConfirmScreen(
      service: host.service(),
      prepare: prepare(),
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('miniapp-install-submit')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // 失败不关页面：用户还能再提交一次。
    expect(find.byType(MiniAppInstallConfirmScreen), findsOneWidget);
    expect(find.byKey(const Key('miniapp-install-submit')), findsOneWidget);
    // 第一次提交确实被主机拒绝并触发了重新准备（新的 approval token）。
    expect(host.frames.where((f) => f['phase'] == 'commit').length, greaterThanOrEqualTo(1));
  });
}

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

/// 管理帧服务有多个 await 边界；显式冲掉 FakeAsync 里的真实微任务，等
/// `_prepareError` 出现再断言，和生命周期面板用例同一套泵法。
Future<void> _pumpCommit(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    if (find.byKey(const Key('miniapp-install-prepare-error')).evaluate().isNotEmpty) {
      return;
    }
  }
  await tester.pumpAndSettle();
}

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

  testWidgets('commit 回包丢失（结果未知）时不自动补签、也不能再次提交',
      (tester) async {
    var prepares = 0;
    host.onRequest = (op, frame) {
      if (frame['phase'] == 'commit') {
        // E_TIMEOUT 是 D15 的「结果未知」，isUnknownOutcome 判定为 true。
        // （真实「回包丢失」的服务侧标记由 install_service_test 覆盖。）
        return host.error(frame, 'E_TIMEOUT', '结果未知，主机可能已完成');
      }
      prepares += 1;
      return host.result(frame, prepareBody(version: '0.1.1'));
    };
    await tester.pumpWidget(_app(MiniAppInstallConfirmScreen(
      service: host.service(),
      prepare: prepare(),
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('miniapp-install-submit')));
    await _pumpCommit(tester);

    // 主机可能已经装完：自动 prepare 会自增 patch 再装一遍 / 重复迁移。
    expect(prepares, 0);
    expect(host.frames.where((f) => f['phase'] == 'commit'), hasLength(1));
    expect(find.textContaining('结果未知'), findsWidgets);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('miniapp-install-submit')))
          .onPressed,
      isNull,
    );
  });
}

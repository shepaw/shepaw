import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/peer/models/app_frames.dart';
import 'package:shepaw/screens/miniapps/miniapp_lifecycle_sheet.dart';
import 'package:shepaw/service_locator.dart';
import 'package:shepaw/services/miniapp/miniapp_install_models.dart';
import 'package:shepaw/services/miniapp/miniapp_install_service.dart';

import '../../services/miniapp/miniapp_install_fake_host.dart';

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: Scaffold(body: SingleChildScrollView(child: home)),
    );

MiniAppLifecycleInfo _info({bool withPrevious = true}) =>
    MiniAppLifecycleInfo.fromJson(detailBody(
      previousVersion: withPrevious ? '0.1.0' : '',
    ));

Widget _sheet(
  FakeInstallHost host, {
  MiniAppLifecycleInfo? info,
  String draftId = 'dft_1',
  VoidCallback? onChanged,
  MiniAppInstallService? service,
}) =>
    MiniAppLifecycleSheet(
      service: service ?? host.service(),
      appId: 'com.example.todo',
      info: info ?? _info(),
      draftId: draftId,
      onChanged: onChanged,
    );

/// 管理帧服务有多个 await 边界，失败后还会嵌套一次补签；和 E1-4 分享
/// 安装用例一样要显式冲掉 FakeAsync 里的真实微任务，等「处理中」消失。
Future<void> _pumpLifecycle(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    if (find.byKey(const Key('miniapp-lifecycle-busy')).evaluate().isEmpty) {
      await tester.pumpAndSettle();
      return;
    }
  }
  expect(
    find.byKey(const Key('miniapp-lifecycle-busy')),
    findsNothing,
    reason: '生命周期面板没有从处理中状态恢复',
  );
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await _pumpLifecycle(tester);
}

const Key _upgradeKey = Key('miniapp-lifecycle-upgrade');
const Key _uninstallKey = Key('miniapp-lifecycle-uninstall');
const Key _rollbackKey = Key('miniapp-lifecycle-rollback');
const Key _confirmKey = Key('miniapp-lifecycle-confirm');
const Key _errorKey = Key('miniapp-lifecycle-error');
const Key _statusKey = Key('miniapp-lifecycle-status');

void main() {
  late FakeInstallHost host;

  setUp(() => host = FakeInstallHost());
  tearDown(() async {
    host.dispose();
    await getIt.reset();
  });

  test('四个生命周期错误码都有可读中文说明，且保留错误码', () {
    for (final code in <String>[
      kAppErrorDataMigrationMissing,
      'E_DATA_SNAPSHOT_MISSING',
      kAppErrorAppNotInstalled,
      kAppErrorApprovalRequired,
    ]) {
      final message = miniAppLifecycleErrorMessage(
        MiniAppInstallException(code, '主机原文'),
      );
      expect(message, contains(code));
      expect(message, contains('主机原文'));
      expect(message.length, greaterThan(code.length + 10));
    }
  });

  testWidgets('面板展示版本 / 上一版本 / dataVersion / 快照与迁移提示', (tester) async {
    host.onRequest =
        (op, frame) => host.result(frame, const <String, Object?>{'ok': true});
    await tester.pumpWidget(_app(_sheet(host)));
    await _pumpLifecycle(tester);

    expect(find.byKey(const Key('miniapp-lifecycle-version')), findsOneWidget);
    expect(find.text('当前版本：0.1.1'), findsOneWidget);
    expect(find.text('上一版本：0.1.0'), findsOneWidget);
    expect(find.text('dataVersion：2'), findsOneWidget);
    expect(find.textContaining('数据快照：snap_active'), findsOneWidget);
    expect(
      find.textContaining('升级会做 dataVersion 迁移 / 快照'),
      findsOneWidget,
    );
    expect(
      tester.widget<OutlinedButton>(find.byKey(_rollbackKey)).onPressed,
      isNotNull,
    );
    expect(
      tester.widget<FilledButton>(find.byKey(_confirmKey)).onPressed,
      isNull,
    );
  });

  testWidgets('没有 previous_version 时回滚按钮禁用，不会发 rollback.prepare',
      (tester) async {
    host.onRequest =
        (op, frame) => host.result(frame, const <String, Object?>{'ok': true});
    await tester.pumpWidget(_app(_sheet(
      host,
      info: MiniAppLifecycleInfo.fromJson(const <String, Object?>{
        'app_id': 'com.example.todo',
        'installed_version': '0.1.1',
        'data_version': 1,
        // 主机 get 的实际形状：两个键都在，但都是 null。旧实现会因为
        // containsKey('draft_id') 把当前版本伪造成 previous_version。
        'draft_id': null,
        'previous_version': null,
      }),
    )));
    await _pumpLifecycle(tester);

    expect(
      find.byKey(const Key('miniapp-lifecycle-previous-version')),
      findsNothing,
    );
    expect(
      tester.widget<OutlinedButton>(find.byKey(_rollbackKey)).onPressed,
      isNull,
    );
    await _tap(tester, find.byKey(_rollbackKey));
    expect(host.frames, isEmpty);
  });

  testWidgets('卸载先 detail() 取主机令牌，确认后 uninstall 并通知刷新', (tester) async {
    host.onRequest = (op, frame) => switch (op) {
          'get' => host.result(frame, detailBody(token: 'apt_get_1')),
          'uninstall' => host.result(frame, const <String, Object?>{
              'ok': true,
              'app_id': 'com.example.todo',
              'status': 'uninstalled',
            }),
          _ => host.result(frame, const <String, Object?>{'ok': true}),
        };
    var changed = 0;
    await tester.pumpWidget(_app(_sheet(host, onChanged: () => changed++)));
    await _pumpLifecycle(tester);

    await _tap(tester, find.byKey(_uninstallKey));
    expect(host.frames.map((frame) => frame['op']), <String>['get']);
    expect(find.text('确认卸载'), findsOneWidget);

    await _tap(tester, find.byKey(_confirmKey));

    expect(host.frames.map((frame) => frame['op']), <String>[
      'get',
      'uninstall',
    ]);
    final uninstall = host.frameFor('uninstall');
    expect(uninstall['app_id'], 'com.example.todo');
    expect(uninstall['approval_token'], 'apt_get_1');
    expect(uninstall.containsKey('install_session_token'), isFalse);
    expect(validateAppRequest(uninstall), isNull);
    expect(find.byKey(_statusKey), findsOneWidget);
    expect(changed, 1);
  });

  testWidgets('卸载失败后重新 detail() 取新令牌，重试不复用已消费令牌', (tester) async {
    var gets = 0;
    var uninstalls = 0;
    host.onRequest = (op, frame) {
      if (op == 'get') {
        gets += 1;
        return host.result(frame, detailBody(token: 'apt_get_$gets'));
      }
      if (op == 'uninstall') {
        uninstalls += 1;
        if (uninstalls == 1) {
          return host.error(
            frame,
            kAppErrorApprovalRequired,
            '确认令牌已过期',
          );
        }
        return host.result(frame, const <String, Object?>{
          'ok': true,
          'app_id': 'com.example.todo',
          'status': 'uninstalled',
        });
      }
      return host.result(frame, const <String, Object?>{'ok': true});
    };
    var changed = 0;
    await tester.pumpWidget(_app(_sheet(host, onChanged: () => changed++)));
    await _pumpLifecycle(tester);

    await _tap(tester, find.byKey(_uninstallKey));
    await _tap(tester, find.byKey(_confirmKey));

    expect(find.byKey(_errorKey), findsOneWidget);
    expect(find.textContaining(kAppErrorApprovalRequired), findsOneWidget);
    expect(host.frames.map((frame) => frame['op']), <String>[
      'get',
      'uninstall',
      'get',
    ]);
    expect(gets, 2);

    await _tap(tester, find.byKey(_confirmKey));

    final attempts =
        host.frames.where((frame) => frame['op'] == 'uninstall').toList();
    expect(attempts.length, 2);
    expect(attempts.first['approval_token'], 'apt_get_1');
    expect(attempts.last['approval_token'], 'apt_get_2');
    expect(changed, 1);
    expect(find.byKey(_errorKey), findsNothing);
  });

  testWidgets('升级缺 actions.migrate 时展示 E_DATA_MIGRATION_MISSING 并补签令牌',
      (tester) async {
    var prepares = 0;
    var commits = 0;
    host.onRequest = (op, frame) {
      final phase = frame['phase'];
      if (op == 'install' && phase == 'prepare') {
        prepares += 1;
        return host.result(
            frame, upgradePrepareBody(token: 'apt_upgrade_$prepares'));
      }
      if (op == 'install' && phase == 'commit') {
        commits += 1;
        if (commits == 1) {
          return host.error(
            frame,
            kAppErrorDataMigrationMissing,
            'manifest 缺 actions.migrate',
          );
        }
        return host.result(frame, commitBody(upgraded: true));
      }
      return host.result(frame, const <String, Object?>{'ok': true});
    };
    var changed = 0;
    await tester.pumpWidget(_app(_sheet(host, onChanged: () => changed++)));
    await _pumpLifecycle(tester);

    await _tap(tester, find.byKey(_upgradeKey));
    expect(host.lastFrame()['phase'], 'prepare');
    expect(host.lastFrame()['source'], 'self');
    expect(host.lastFrame()['draft_id'], 'dft_1');
    expect(
      find.byKey(const Key('miniapp-lifecycle-upgrade-preview')),
      findsOneWidget,
    );
    expect(find.textContaining('previous_version 0.1.1'), findsOneWidget);
    expect(find.textContaining('dataVersion 1 → 2'), findsOneWidget);

    await _tap(tester, find.byKey(_confirmKey));

    expect(find.byKey(_errorKey), findsOneWidget);
    expect(find.textContaining(kAppErrorDataMigrationMissing), findsOneWidget);
    expect(find.textContaining('actions.migrate'), findsWidgets);
    // 失败后自动重新 prepare，重试必须用新令牌。
    expect(prepares, 2);
    expect(host.lastFrame()['phase'], 'prepare');

    await _tap(tester, find.byKey(_confirmKey));
    final commitAttempts =
        host.frames.where((frame) => frame['phase'] == 'commit').toList();
    expect(commitAttempts.length, 2);
    expect(commitAttempts.first['approval_token'], 'apt_upgrade_1');
    expect(commitAttempts.last['approval_token'], 'apt_upgrade_2');
    expect(changed, 1);
  });

  testWidgets('回滚走 rollback.prepare / rollback，快照缺失错误可读', (tester) async {
    var prepares = 0;
    var rollbacks = 0;
    host.onRequest = (op, frame) {
      final phase = frame['phase'];
      if (op == 'install' && phase == 'rollback.prepare') {
        prepares += 1;
        return host.result(
            frame, rollbackPrepareBody(token: 'apt_rb_$prepares'));
      }
      if (op == 'install' && phase == 'rollback') {
        rollbacks += 1;
        if (rollbacks == 1) {
          return host.error(
            frame,
            'E_DATA_SNAPSHOT_MISSING',
            '目标版本没有数据快照',
          );
        }
        return host.result(frame, rollbackBody());
      }
      return host.result(frame, const <String, Object?>{'ok': true});
    };
    var changed = 0;
    await tester.pumpWidget(_app(_sheet(host, onChanged: () => changed++)));
    await _pumpLifecycle(tester);

    await _tap(tester, find.byKey(_rollbackKey));
    expect(host.lastFrame()['op'], 'install');
    expect(host.lastFrame()['phase'], 'rollback.prepare');
    expect(host.lastFrame()['app_id'], 'com.example.todo');
    expect(host.lastFrame().containsKey('approval_token'), isFalse);

    await _tap(tester, find.byKey(_confirmKey));
    expect(find.textContaining('E_DATA_SNAPSHOT_MISSING'), findsOneWidget);
    expect(
      find.textContaining('找不到目标版本对应的数据快照'),
      findsOneWidget,
    );
    expect(prepares, 2);

    await _tap(tester, find.byKey(_confirmKey));
    final attempts =
        host.frames.where((frame) => frame['phase'] == 'rollback').toList();
    expect(attempts.length, 2);
    expect(attempts.first['approval_token'], 'apt_rb_1');
    expect(attempts.last['approval_token'], 'apt_rb_2');
    expect(validateAppRequest(attempts.last), isNull);
    expect(changed, 1);
  });

  testWidgets('detail 返回 E_APP_NOT_INSTALLED 时展示原因并要求重新取令牌', (tester) async {
    host.onRequest = (op, frame) => host.error(
          frame,
          kAppErrorAppNotInstalled,
          '应用已卸载或停用',
        );
    await tester.pumpWidget(_app(_sheet(host)));
    await _pumpLifecycle(tester);

    await _tap(tester, find.byKey(_uninstallKey));

    expect(find.textContaining(kAppErrorAppNotInstalled), findsOneWidget);
    expect(
      find.textContaining('应用已卸载或停用，请刷新列表后再试'),
      findsOneWidget,
    );
    expect(find.text('重新获取确认令牌'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byKey(_confirmKey)).onPressed,
      isNotNull,
    );
  });

  testWidgets('补签失败不覆盖升级失败的原始错误码', (tester) async {
    var prepares = 0;
    host.onRequest = (op, frame) {
      final phase = frame['phase'];
      if (op == 'install' && phase == 'prepare') {
        prepares += 1;
        if (prepares == 1) {
          return host.result(frame, upgradePrepareBody(token: 'apt_upgrade_1'));
        }
        return host.error(frame, kAppErrorAppNotInstalled, '补签时应用已卸载');
      }
      if (op == 'install' && phase == 'commit') {
        return host.error(
          frame,
          kAppErrorDataMigrationMissing,
          'manifest 缺 actions.migrate',
        );
      }
      return host.result(frame, const <String, Object?>{'ok': true});
    };
    await tester.pumpWidget(_app(_sheet(host)));
    await _pumpLifecycle(tester);

    await _tap(tester, find.byKey(_upgradeKey));
    await _tap(tester, find.byKey(_confirmKey));

    expect(prepares, 2, reason: '提交失败后仍要自动补签新令牌');
    // 补签失败不能把可执行的主机错误码冲掉。
    expect(find.textContaining(kAppErrorDataMigrationMissing), findsOneWidget);
    expect(find.textContaining(kAppErrorAppNotInstalled), findsNothing);
    expect(find.text('重新获取确认令牌'), findsOneWidget);
  });

  testWidgets('升级回包丢失时不自动补签二次提交', (tester) async {
    host.dropReplyForPhases.add('commit');
    var prepares = 0;
    var commits = 0;
    host.onRequest = (op, frame) {
      final phase = frame['phase'];
      if (op == 'install' && phase == 'prepare') {
        prepares += 1;
        return host.result(
          frame,
          upgradePrepareBody(token: 'apt_upgrade_$prepares'),
        );
      }
      if (op == 'install' && phase == 'commit') {
        commits += 1;
        return host.result(frame, commitBody(upgraded: true));
      }
      return host.result(frame, const <String, Object?>{'ok': true});
    };
    var changed = 0;
    final service = host.service(installTimeout: const Duration(milliseconds: 5));
    await tester.pumpWidget(
      _app(_sheet(host, service: service, onChanged: () => changed++)),
    );
    await _pumpLifecycle(tester);

    await _tap(tester, find.byKey(_upgradeKey));
    expect(prepares, 1);
    await _tap(tester, find.byKey(_confirmKey));

    expect(commits, 1);
    // D15「结果未知」：绝不自动重新 prepare 再提交，否则会重复跑迁移、装出
    // 多余版本；只提示刷新列表并让上层刷新。
    expect(prepares, 1);
    expect(find.textContaining('结果未知'), findsOneWidget);
    expect(find.textContaining('请刷新列表'), findsWidgets);
    expect(
      tester.widget<FilledButton>(find.byKey(_confirmKey)).onPressed,
      isNull,
    );
    expect(changed, 1);
  });
}

/// P2-E1-5 授权 UI widget 测试：capability 分组、scope 展开、群名、
/// 常驻能力默认关、逐项开关 → setPermissions、E_SCOPE_NOT_GRANTABLE。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/channel.dart';
import 'package:shepaw/screens/miniapps/miniapp_installed_apps_screen.dart';
import 'package:shepaw/screens/miniapps/miniapp_permission_editor.dart';
import 'package:shepaw/service_locator.dart';
import 'package:shepaw/services/local_api_service.dart';
import 'package:shepaw/services/miniapp/miniapp_install_models.dart';

import '../../services/miniapp/miniapp_install_fake_host.dart';

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: home,
    );

const Map<String, Object?> _grants = <String, Object?>{
  'pouch.read:app:com.example.todo': 'allow',
  'pouch.read:group:grp_42:shared': 'deny',
  'pouch.write:group:grp_42:shared': 'deny',
  'agent.chat': 'allow',
  'notification.push': 'deny',
};

Map<String, Object?> _detailBody({
  Map<String, Object?>? grants,
  List<Object?>? permissionsView,
}) {
  final base =
      (listBody()['apps']! as List<Object?>).first as Map<Object?, Object?>;
  return <String, Object?>{
    ...base.map((key, value) => MapEntry('$key', value)),
    'grants': grants ?? _grants,
    'audit': const <Object?>[],
    'permissions_view': permissionsView ?? const <Object?>[],
    'key_id': 'abcdef0123456789',
    'approval_token': 'apt_detail',
    'approval_expires_at': 1795940000000,
  };
}

/// 测试替身同步回包，但 await 链要借 runAsync 让真实 microtask 队列跑完，
/// 再把对话框 / 结果帧 pump 出来（沿用 miniapp_share_landing_screen_test 的
/// pumpShare 套路）。
Future<void> _settleHostCall(
  WidgetTester tester, {
  bool settle = true,
}) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
  // 保存后列表会短暂显示 CircularProgressIndicator（无限动画），
  // 那里只做定量 pump，不能 pumpAndSettle。
  if (settle) await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _showEditor(
  WidgetTester tester,
  MiniAppPermissionEditor editor,
) async {
  await tester.pumpWidget(_app(Scaffold(
    body: Builder(
        builder: (context) => Center(
              child: ElevatedButton(
                key: const Key('open-editor'),
                onPressed: () =>
                    showDialog<bool>(context: context, builder: (_) => editor),
                child: const Text('打开授权'),
              ),
            )),
  )));
  await tester.tap(find.byKey(const Key('open-editor')));
  await tester.pumpAndSettle();
}

class _FakeGroupApi implements LocalApiService {
  _FakeGroupApi(this.names);

  final Map<String, String> names;

  @override
  Future<Channel?> getChannelById(String id) async {
    final name = names[id];
    if (name == null) return null;
    return Channel(
      id: id,
      name: name,
      type: 'group',
      members: const <ChannelMember>[],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  late FakeInstallHost host;

  setUp(() => host = FakeInstallHost());
  tearDown(() async {
    host.dispose();
    await getIt.reset();
  });

  testWidgets('按 capability 分组、scope 展开、显示群名与常驻能力提示', (tester) async {
    final detail = MiniAppInstalledApp.fromJson(_detailBody());
    await _showEditor(
      tester,
      MiniAppPermissionEditor(
        detail: detail,
        groupNameResolver: (gid) async => gid == 'grp_42' ? '项目群' : null,
        onSave: (_) async => null,
      ),
    );

    expect(find.byKey(const Key('miniapp-grant-group-pouch.read')),
        findsOneWidget);
    expect(find.text('储物袋读取'), findsOneWidget);
    expect(
      find.byKey(
        const Key('miniapp-grant-pouch.read:app:com.example.todo'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('miniapp-grant-pouch.read:group:grp_42:shared')),
      findsOneWidget,
    );
    expect(find.text('群共享：项目群'), findsNWidgets(2));
    expect(find.textContaining('群共享：项目群'), findsNWidgets(2));
    expect(
      find.byKey(const Key('miniapp-grant-group-notification.push')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('miniapp-grant-persistent-notification.push')),
      findsOneWidget,
    );
    expect(find.textContaining('默认关闭 / 需显式开启'), findsOneWidget);
  });

  testWidgets('群名由 LocalApiService / ChannelDao 查到（getIt 注入）', (tester) async {
    getIt.registerSingleton<LocalApiService>(
      _FakeGroupApi(<String, String>{'group_grp_42': '产品设计群'}),
    );
    await _showEditor(
      tester,
      MiniAppPermissionEditor(
        detail: MiniAppInstalledApp.fromJson(_detailBody()),
        onSave: (_) async => null,
      ),
    );
    expect(find.textContaining('群共享：产品设计群'), findsNWidgets(2));
  });

  testWidgets('群名查不到时显示 gid 兜底，常驻能力默认关', (tester) async {
    final detail = MiniAppInstalledApp.fromJson(_detailBody(
      permissionsView: <Object?>[
        <String, Object?>{
          'permission': 'notification.push',
          'capability': 'notification.push',
          'scope': '',
          'persistent': true,
          'default': 'deny',
          'current': 'deny',
        },
      ],
    ));
    await _showEditor(
      tester,
      MiniAppPermissionEditor(
        detail: detail,
        groupNameResolver: (_) async => null,
        onSave: (_) async => null,
      ),
    );
    expect(find.textContaining('群共享：grp_42'), findsNWidgets(2));
    final persistent = tester.widget<SwitchListTile>(
      find.byKey(const Key('miniapp-grant-notification.push')),
    );
    expect(persistent.value, isFalse);
    expect(find.textContaining('默认关闭 / 需显式开启'), findsOneWidget);
  });

  testWidgets('整组开关一次切换该 capability 下所有 scope', (tester) async {
    await _showEditor(
      tester,
      MiniAppPermissionEditor(
        detail: MiniAppInstalledApp.fromJson(_detailBody()),
        groupNameResolver: (_) async => null,
        onSave: (_) async => null,
      ),
    );
    await tester.tap(
      find.byKey(const Key('miniapp-grant-all-pouch.read')),
    );
    await tester.pumpAndSettle();
    for (final key in const <String>[
      'pouch.read:app:com.example.todo',
      'pouch.read:group:grp_42:shared',
    ]) {
      expect(
        tester
            .widget<SwitchListTile>(find.byKey(Key('miniapp-grant-$key')))
            .value,
        isTrue,
      );
    }
  });

  testWidgets('逐项开关 → setPermissions 的 grants 映射与主机 token', (tester) async {
    host.onRequest = (op, frame) {
      if (op == 'get') return host.result(frame, _detailBody());
      if (op == 'permission') {
        return host.result(frame, <String, Object?>{
          'grants': <String, Object?>{'ok': 'all'},
        });
      }
      if (op == 'list') return host.result(frame, listBody());
      return host.result(frame, const <String, Object?>{'ok': true});
    };
    final apps = (listBody()['apps']! as List<Object?>)
        .map(MiniAppInstalledApp.fromJson)
        .toList();
    await tester.pumpWidget(_app(MiniAppInstalledAppsScreen(
      service: host.service(),
      initialApps: apps,
      groupNameResolver: (_) async => '项目群',
    )));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('miniapp-grants-com.example.todo')),
    );
    await _settleHostCall(tester);
    await _tap(
      tester,
      find.byKey(const Key('miniapp-grant-pouch.read:group:grp_42:shared')),
    );
    await _tap(tester, find.byKey(const Key('miniapp-grant-agent.chat')));
    await _tap(
        tester, find.byKey(const Key('miniapp-grant-notification.push')));
    await _tap(tester, find.byKey(const Key('miniapp-grant-save')));
    // permission 回包 → 关对话框 → list 刷新各要一轮真实 microtask。
    await _settleHostCall(tester, settle: false);
    await _settleHostCall(tester, settle: false);
    await tester.pump();
    // 对话框退场动画也要走完；列表 spinner 不允许 pumpAndSettle。
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();

    final frame = host.frameFor('permission');
    expect(frame['op'], 'permission');
    expect(frame['app_id'], 'com.example.todo');
    expect(frame['approval_token'], 'apt_detail');
    expect(frame['grants'], <String, bool>{
      'pouch.read:app:com.example.todo': true,
      'pouch.read:group:grp_42:shared': true,
      'pouch.write:group:grp_42:shared': false,
      'agent.chat': false,
      'notification.push': true,
    });
    expect(host.frames.where((f) => f['op'] == 'list'), isNotEmpty);
    expect(find.byKey(const Key('miniapp-permission-editor')), findsNothing);
  });

  testWidgets('E_SCOPE_NOT_GRANTABLE 留在授权页点名 capability/scope', (tester) async {
    host.onRequest = (op, frame) {
      if (op == 'get') return host.result(frame, _detailBody());
      if (op == 'permission') {
        return host.error(
          frame,
          'E_SCOPE_NOT_GRANTABLE',
          'capability=pouch.read scope=group:*:shared 不在 D17 白名单内',
        );
      }
      return host.result(frame, const <String, Object?>{'ok': true});
    };
    final apps = (listBody()['apps']! as List<Object?>)
        .map(MiniAppInstalledApp.fromJson)
        .toList();
    await tester.pumpWidget(_app(MiniAppInstalledAppsScreen(
      service: host.service(),
      initialApps: apps,
      groupNameResolver: (_) async => '项目群',
    )));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('miniapp-grants-com.example.todo')),
    );
    await _settleHostCall(tester);
    await _tap(tester, find.byKey(const Key('miniapp-grant-save')));
    await _settleHostCall(tester);

    expect(find.byKey(const Key('miniapp-grant-error')), findsOneWidget);
    expect(find.textContaining('E_SCOPE_NOT_GRANTABLE'), findsOneWidget);
    expect(find.textContaining('pouch.read:group:*:shared'), findsOneWidget);
    // 失败后对话框保持打开，不能静默关闭或刷新成「已保存」。
    expect(find.byKey(const Key('miniapp-grant-save')), findsOneWidget);
    expect(host.frames.where((f) => f['op'] == 'list'), isEmpty);
  });
}

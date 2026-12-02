/// P2-E1-5 `app_audit` 查询视图：倒序、outcome / capability 过滤、
/// 计数、空态、来源展示、分页钩子与「我的应用」入口。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/screens/miniapps/miniapp_audit_view.dart';
import 'package:shepaw/screens/miniapps/miniapp_installed_apps_screen.dart';
import 'package:shepaw/services/miniapp/miniapp_install_models.dart';

import '../../services/miniapp/miniapp_install_fake_host.dart';

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: home,
    );

Future<void> _settleHostCall(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
  await tester.pumpAndSettle();
}

Map<String, Object?> _auditRow({
  required String id,
  required String capability,
  required String outcome,
  required int createdAt,
  String sessionId = 'ins_1',
}) =>
    <String, Object?>{
      'id': id,
      'app_id': 'com.example.todo',
      'app_version': '0.1.0',
      'capability': capability,
      'params_digest': 'abcdef1234567890',
      'outcome': outcome,
      'created_at': createdAt,
      'session_id': sessionId,
      'source': 'self',
      'device_id': 'dev-p12',
    };

const int _older = 1795940000000;
const int _newer = 1795940060000;

final List<Object?> _rows = <Object?>[
  _auditRow(
    id: 'a1',
    capability: 'pouch.read',
    outcome: 'allowed',
    createdAt: _older,
  ),
  _auditRow(
    id: 'a2',
    capability: 'net.request',
    outcome: 'denied',
    createdAt: _newer,
    sessionId: 'ins_2',
  ),
  _auditRow(
    id: 'a3',
    capability: 'flow.start',
    outcome: 'missing',
    createdAt: _older - 1000,
  ),
  _auditRow(
    id: 'a4',
    capability: 'identity.current',
    outcome: 'privileged',
    createdAt: _older - 2000,
  ),
];

Map<String, Object?> _detailBody({
  List<Object?>? audit,
  Map<String, Object?>? extra,
}) {
  final base =
      (listBody()['apps']! as List<Object?>).first as Map<Object?, Object?>;
  return <String, Object?>{
    ...base.map((key, value) => MapEntry('$key', value)),
    'grants': const <String, Object?>{'pouch.read': 'allow'},
    'audit': audit ?? _rows,
    'approval_token': 'apt_detail',
    ...?extra,
  };
}

void main() {
  late FakeInstallHost host;

  setUp(() => host = FakeInstallHost());
  tearDown(() => host.dispose());

  testWidgets('allowed / denied 行展示版本、来源、摘要与格式化时间', (tester) async {
    await tester.pumpWidget(_app(MiniAppAuditView(
      app: MiniAppInstalledApp.fromJson(_detailBody()),
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('miniapp-audit-view')), findsOneWidget);
    expect(find.byKey(const Key('miniapp-audit-row-a1')), findsOneWidget);
    expect(find.byKey(const Key('miniapp-audit-row-a2')), findsOneWidget);
    expect(find.textContaining('允许 allowed'), findsOneWidget);
    expect(find.textContaining('拒绝 denied'), findsOneWidget);
    expect(find.textContaining('版本 0.1.0'), findsNWidgets(4));
    expect(find.textContaining('摘要 abcdef123456…'), findsNWidgets(4));
    expect(find.textContaining('ins_1'), findsNWidgets(3));
    expect(find.textContaining('ins_2'), findsOneWidget);
    expect(
      find.textContaining(RegExp(r'\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}')),
      findsNWidgets(4),
    );
    // 最新的 a2 在最上面。
    expect(
      tester.getTopLeft(find.byKey(const Key('miniapp-audit-row-a2'))).dy,
      lessThan(
        tester.getTopLeft(find.byKey(const Key('miniapp-audit-row-a1'))).dy,
      ),
    );
  });

  testWidgets('计数摘要与 outcome 过滤', (tester) async {
    await tester.pumpWidget(_app(MiniAppAuditView(
      app: MiniAppInstalledApp.fromJson(_detailBody()),
    )));
    await tester.pumpAndSettle();

    expect(
      find.textContaining(
        '共 4 条 · 允许 1 · 拒绝 1 · 缺失 1 · 特权 1 · 当前显示 4 条',
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const Key('miniapp-audit-outcome-denied')),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('miniapp-audit-row-a2')), findsOneWidget);
    expect(find.byKey(const Key('miniapp-audit-row-a1')), findsNothing);
    expect(find.textContaining('当前显示 1 条'), findsOneWidget);
  });

  testWidgets('capability 搜索过滤', (tester) async {
    await tester.pumpWidget(_app(MiniAppAuditView(
      app: MiniAppInstalledApp.fromJson(_detailBody()),
    )));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('miniapp-audit-search')),
      'net.request',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('miniapp-audit-row-a2')), findsOneWidget);
    expect(find.byKey(const Key('miniapp-audit-row-a1')), findsNothing);

    await tester.enterText(
      find.byKey(const Key('miniapp-audit-search')),
      '不存在的 capability',
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('miniapp-audit-filtered-empty')),
      findsOneWidget,
    );
  });

  testWidgets('空审计给出明确空态', (tester) async {
    await tester.pumpWidget(_app(MiniAppAuditView(
      app: MiniAppInstalledApp.fromJson(
        _detailBody(audit: const <Object?>[]),
      ),
    )));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('miniapp-audit-empty')), findsOneWidget);
    expect(find.text('暂无能力调用记录'), findsOneWidget);
  });

  testWidgets('分页元数据只展示 + 回调钩子，不自己造帧', (tester) async {
    int? before;
    await tester.pumpWidget(_app(MiniAppAuditView(
      app: MiniAppInstalledApp.fromJson(_detailBody(
        extra: const <String, Object?>{
          'audit_total': 120,
          'audit_has_more': true,
          'audit_before': _older,
        },
      )),
      onLoadMore: (value) async => before = value,
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('miniapp-audit-more-hint')), findsOneWidget);
    expect(find.textContaining('主机共 120 条，已加载 4 条'), findsOneWidget);
    await tester.tap(find.byKey(const Key('miniapp-audit-load-more')));
    await tester.pumpAndSettle();
    expect(before, _older);
  });

  testWidgets('我的应用页审计入口：get 回包的行进入审计视图', (tester) async {
    host.onRequest = (op, frame) {
      if (op == 'get') return host.result(frame, _detailBody());
      return host.result(frame, const <String, Object?>{'ok': true});
    };
    final apps = (listBody()['apps']! as List<Object?>)
        .map(MiniAppInstalledApp.fromJson)
        .toList();
    await tester.pumpWidget(_app(MiniAppInstalledAppsScreen(
      service: host.service(),
      initialApps: apps,
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('miniapp-audit-open')), findsOneWidget);
    expect(
      find.byKey(const Key('miniapp-audit-open-com.example.todo')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('miniapp-audit-open')));
    await _settleHostCall(tester);

    expect(find.byType(MiniAppAuditView), findsOneWidget);
    expect(find.textContaining('允许 allowed'), findsOneWidget);
    expect(find.textContaining('拒绝 denied'), findsOneWidget);
    expect(host.frames.where((f) => f['op'] == 'get'), hasLength(1));
  });
}

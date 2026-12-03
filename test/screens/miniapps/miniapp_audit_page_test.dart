/// P2-E1-5 审计分页接线回归：`get` 带 `audit_before` / `audit_limit` 游标、
/// 追加更早行、到底收口、多应用各用自己的游标、无进展不无限翻页。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/screens/miniapps/miniapp_audit_page.dart';
import 'package:shepaw/services/miniapp/miniapp_install_models.dart';

import '../../services/miniapp/miniapp_install_fake_host.dart';

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: home,
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
  await tester.pumpAndSettle();
}

const int _cursor = 1795940000000;

Map<String, Object?> _row(
  String id,
  int createdAt, {
  String appId = 'com.example.todo',
}) =>
    <String, Object?>{
      'id': id,
      'app_id': appId,
      'app_version': '0.1.0',
      'capability': 'pouch.read',
      'params_digest': 'abcdef1234567890',
      'outcome': 'allowed',
      'created_at': createdAt,
      'session_id': 'ins_1',
      'source': 'self',
      'device_id': 'dev-p12',
    };

Map<String, Object?> _detail({
  required String appId,
  required List<Object?> rows,
  required bool hasMore,
  required int? before,
  int? total,
}) =>
    <String, Object?>{
      'app_id': appId,
      'name': 'AI 待办',
      'installed_version': '0.1.0',
      'package_hash': 'hash',
      'source': 'self',
      'trust_tier': 'self',
      'status': 'active',
      'grants': <String, Object?>{},
      'audit': rows,
      'audit_total': total,
      'audit_has_more': hasMore,
      'audit_before': before,
      'approval_token': 'apt_get',
      'approval_expires_at': 1795940000000,
      'shareable': false,
      'channel_submission': false,
    };

MiniAppInstalledApp _appDetail(Map<String, Object?> body) =>
    MiniAppInstalledApp.fromJson(body);

void main() {
  testWidgets('单应用：加载更早记录带游标，追加行后到底收口', (tester) async {
    final host = FakeInstallHost();
    addTearDown(host.dispose);
    final firstPage = _detail(
      appId: 'com.example.todo',
      rows: <Object?>[_row('new-1', 3000), _row('new-2', 2500)],
      hasMore: true,
      before: _cursor,
      total: 4,
    );
    host.onRequest = (op, frame) {
      if (op != 'get') {
        return host.result(frame, const <String, Object?>{'ok': true});
      }
      return host.result(
        frame,
        _detail(
          appId: 'com.example.todo',
          rows: <Object?>[_row('old-1', 1900), _row('old-2', 1500)],
          hasMore: false,
          before: 1400,
          total: 4,
        ),
      );
    };
    await tester.pumpWidget(_app(MiniAppAuditPage(
      service: host.service(),
      details: <MiniAppInstalledApp>[_appDetail(firstPage)],
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('miniapp-audit-row-new-1')), findsOneWidget);
    expect(find.byKey(const Key('miniapp-audit-load-more')), findsOneWidget);
    await tester.tap(find.byKey(const Key('miniapp-audit-load-more')));
    await _settle(tester);

    final gets = host.frames.where((frame) => frame['op'] == 'get').toList();
    expect(gets, hasLength(1), reason: '只在点「加载更早」时才发游标 get');
    expect(gets.single['audit_before'], _cursor);
    expect(gets.single['audit_limit'], 50);
    expect(find.byKey(const Key('miniapp-audit-row-old-1')), findsOneWidget);
    expect(find.byKey(const Key('miniapp-audit-row-old-2')), findsOneWidget);
    expect(find.byKey(const Key('miniapp-audit-load-more')), findsNothing,
        reason: '主机 audit_has_more=false 后按钮必须收口');
  });

  testWidgets('多应用：合并视图按每个应用自己的游标翻页', (tester) async {
    final host = FakeInstallHost();
    addTearDown(host.dispose);
    const appA = 'com.example.a';
    const appB = 'com.example.b';
    final details = <MiniAppInstalledApp>[
      _appDetail(_detail(
        appId: appA,
        rows: <Object?>[_row('a-1', 3000, appId: appA)],
        hasMore: true,
        before: 2000,
        total: 2,
      )),
      _appDetail(_detail(
        appId: appB,
        rows: <Object?>[_row('b-1', 2900, appId: appB)],
        hasMore: true,
        before: 1000,
        total: 2,
      )),
    ];
    host.onRequest = (op, frame) {
      if (op != 'get') {
        return host.result(frame, const <String, Object?>{'ok': true});
      }
      final appId = frame['app_id'] as String? ?? '';
      return host.result(
        frame,
        _detail(
          appId: appId,
          rows: <Object?>[_row('older-$appId', 500, appId: appId)],
          hasMore: false,
          before: 400,
          total: 2,
        ),
      );
    };
    await tester.pumpWidget(_app(MiniAppAuditPage(
      service: host.service(),
      details: details,
      title: '全部应用 · 能力调用审计',
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('miniapp-audit-load-more')), findsOneWidget);
    await tester.tap(find.byKey(const Key('miniapp-audit-load-more')));
    await _settle(tester);

    final gets = host.frames.where((frame) => frame['op'] == 'get').toList();
    expect(gets, hasLength(2));
    expect(
      gets.firstWhere((frame) => frame['app_id'] == appA)['audit_before'],
      2000,
    );
    expect(
      gets.firstWhere((frame) => frame['app_id'] == appB)['audit_before'],
      1000,
      reason: '不能拿 A 的时间线去翻 B 的页',
    );
    expect(find.byKey(const Key('miniapp-audit-row-older-$appA')), findsOneWidget);
    expect(find.byKey(const Key('miniapp-audit-row-older-$appB')), findsOneWidget);
  });

  testWidgets('主机没有新行且游标不前进时收口，不无限翻页', (tester) async {
    final host = FakeInstallHost();
    addTearDown(host.dispose);
    host.onRequest = (op, frame) => host.result(
          frame,
          _detail(
            appId: 'com.example.todo',
            rows: const <Object?>[],
            hasMore: true,
            before: _cursor,
            total: 0,
          ),
        );
    await tester.pumpWidget(_app(MiniAppAuditPage(
      service: host.service(),
      details: <MiniAppInstalledApp>[
        _appDetail(_detail(
          appId: 'com.example.todo',
          rows: <Object?>[_row('new-1', 3000)],
          hasMore: true,
          before: _cursor,
          total: 1,
        )),
      ],
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('miniapp-audit-load-more')));
    await _settle(tester);
    expect(find.byKey(const Key('miniapp-audit-load-more')), findsNothing);
  });
}

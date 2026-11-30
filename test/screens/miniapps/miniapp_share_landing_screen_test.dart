import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/screens/miniapps/miniapp_share_landing_screen.dart';
import 'package:shepaw/services/miniapp/miniapp_share_models.dart';

import '../../services/miniapp/miniapp_share_fake_host.dart';

Widget _app(Widget home) => MaterialApp(home: home);

void main() {
  late FakeShareHost host;

  setUp(() => host = FakeShareHost());
  tearDown(() => host.dispose());

  testWidgets('落地页显示来源 / keyId / 权限差异 / TOFU 首次信任', (tester) async {
    final resolution = MiniAppShareResolution.fromJson(
      resolveBody(source: 'group', firstTrust: true),
    );
    await tester.pumpWidget(_app(MiniAppShareLandingScreen(
      link: sampleGroupShareLink,
      source: 'group',
      service: host.service(),
      initialResolution: resolution,
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('miniapp-share-landing')), findsOneWidget);
    expect(find.textContaining('来源：group'), findsOneWidget);
    expect(find.textContaining('keyId：0123456789abcdef'), findsOneWidget);
    expect(find.textContaining('新增 storage.read'), findsOneWidget);
    expect(find.textContaining('TOFU 首次信任'), findsOneWidget);
    expect(find.textContaining('app_share_pins'), findsWidgets);
    expect(find.textContaining('P2-E1-4'), findsOneWidget);
    expect(find.textContaining('本页不安装、不授权'), findsOneWidget);
    expect(host.frames, isEmpty);
  });
}

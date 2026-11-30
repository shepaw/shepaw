import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/screens/miniapps/miniapp_share_open_screen.dart';

import '../../services/miniapp/miniapp_share_fake_host.dart';

Widget _app(Widget home) => MaterialApp(home: home);

void main() {
  late FakeShareHost host;

  setUp(() => host = FakeShareHost());
  tearDown(() => host.dispose());

  testWidgets('粘贴分享链接进入落地页并解析载荷', (tester) async {
    final service = host.service();
    await tester.pumpWidget(_app(MiniAppShareOpenScreen(service: service)));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('miniapp-share-link-field')),
      sampleShareLink,
    );
    await tester.tap(find.byKey(const Key('miniapp-share-open')));
    await pumpShare(tester);

    expect(find.byKey(const Key('miniapp-share-landing')), findsOneWidget);
    expect(find.textContaining('来源：link'), findsOneWidget);
    expect(find.textContaining('TOFU 首次信任'), findsOneWidget);
    expect(host.frameFor('resolve')['phase'], 'resolve');
    expect(host.frameFor('resolve')['source'], 'link');
  });
}


Future<void> pumpShare(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
}

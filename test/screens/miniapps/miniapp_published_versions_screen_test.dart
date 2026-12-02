import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shepaw/screens/miniapps/miniapp_published_versions_screen.dart';
import 'package:shepaw/services/miniapp/miniapp_share_models.dart';

import '../../services/miniapp/miniapp_share_fake_host.dart';

Widget _app(Widget home) => MaterialApp(home: home);

void main() {
  late FakeShareHost host;

  setUp(() => host = FakeShareHost());
  tearDown(() => host.dispose());

  testWidgets('已发布版本列表可选 link 来源并展示二维码', (tester) async {
    final rawVersions = versionsBody()['versions']! as List<Object?>;
    final versions = rawVersions
        .map((raw) => MiniAppShareVersion.fromJson(
              Map<String, Object?>.from(raw as Map),
            ))
        .toList();
    final service = host.service();
    await tester.pumpWidget(_app(MiniAppPublishedVersionsScreen(
      service: service,
      appId: 'com.example.todo',
      initialVersions: versions,
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('miniapp-published-1.0.0')), findsOneWidget);
    await tester.tap(find.byKey(const Key('miniapp-share-version-1.0.0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('miniapp-share-source-link')), findsOneWidget);
    await tester.tap(find.byKey(const Key('miniapp-share-source-link')));
    await pumpShare(tester);
    await tester.pumpAndSettle();

    expect(
      host.frames.any((frame) => frame['phase'] == 'create'),
      isTrue,
      reason: '选择来源后应发出 share.create',
    );
    expect(find.byKey(const Key('miniapp-share-invite')), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.textContaining('shepaw://app/com.example.todo/share'), findsWidgets);
    final frame = host.frameFor('create');
    expect(frame['source'], 'link');
    expect(frame['version'], '1.0.0');
  });

  testWidgets('share.create 回 E_PAYLOAD_TOO_LARGE 时展示带外传递提示',
      (tester) async {
    final rawVersions = versionsBody()['versions']! as List<Object?>;
    final versions = rawVersions
        .map((raw) => MiniAppShareVersion.fromJson(
              Map<String, Object?>.from(raw as Map),
            ))
        .toList();
    host.onRequest = (phase, frame) {
      if (phase == 'create') {
        return host.error(
          frame,
          'E_PAYLOAD_TOO_LARGE',
          '链接与帧都放不下包字节；需带外传递',
        );
      }
      return host.result(frame, <String, Object?>{'ok': true});
    };
    await tester.pumpWidget(_app(MiniAppPublishedVersionsScreen(
      service: host.service(),
      appId: 'com.example.todo',
      initialVersions: versions,
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('miniapp-share-version-1.0.0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('miniapp-share-source-link')));
    await pumpShare(tester);
    await tester.pumpAndSettle();

    expect(host.frameFor('create')['include_package'], isTrue);
    expect(find.byKey(const Key('miniapp-share-invite')), findsNothing);
    expect(
      find.textContaining('包过大，需带外传递 / 本批不支持'),
      findsOneWidget,
    );
  });
}


Future<void> pumpShare(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
}

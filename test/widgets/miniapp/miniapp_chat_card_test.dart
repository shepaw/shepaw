import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/screens/miniapps/miniapp_host_screen.dart';
import 'package:shepaw/widgets/miniapp/miniapp_chat_card.dart';

void main() {
  test('从消息 metadata 解析应用卡片', () {
    final payload = MiniAppCardPayload.fromMetadata(<String, Object?>{
      'app_id': 'com.example.todo',
      'draft_id': 'draft-1',
      'name': 'AI 待办',
      'description': '用一句话添加待办',
    });
    expect(payload, isNotNull);
    expect(payload!.appId, 'com.example.todo');
    expect(payload.draftId, 'draft-1');
    expect(payload.launch.page, 'home');
    expect(payload.launch.isPreview, true);
    expect(payload.launch.previewSessionToken, isNull);
    expect(
      MiniAppCardPayload.fromMetadata(<String, Object?>{'name': '缺 app_id'}),
      isNull,
    );
    expect(MiniAppCardPayload.fromMetadata(null), isNull);
  });

  testWidgets('聊天卡片只给入口，点开进入全屏预览', (tester) async {
    const payload = MiniAppCardPayload(
      appId: 'com.example.todo',
      name: 'AI 待办',
      description: '用一句话添加待办',
      draftId: 'draft-1',
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: MiniAppChatCard(payload: payload)),
      ),
    );

    expect(find.text('AI 待办'), findsOneWidget);
    expect(find.text('用一句话添加待办'), findsOneWidget);
    expect(find.text('打开草稿预览'), findsOneWidget);
    expect(find.text('要做什么？'), findsNothing);

    await tester.tap(find.byType(MiniAppChatCard));
    await tester.pumpAndSettle();
    expect(find.byType(MiniAppHostScreen), findsOneWidget);
  });
}

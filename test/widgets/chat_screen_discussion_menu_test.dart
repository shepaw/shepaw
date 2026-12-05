import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/channel.dart';
import 'package:shepaw/screens/chat_screen.dart';
import 'package:shepaw/service_locator.dart';
import 'package:shepaw/services/local_database_service.dart';

import '../storage/test_harness.dart';

/// 聊天页顶栏的「当前讨论转化」菜单：转玉简 + 沉淀指令同处一个菜单，
/// 两项文案句式对称，都不与单条消息「存为指令」混淆。
/// 真机链路复现用真实 ChatScreen + ffi 内存库，与侧滑用例同一套脚手架。
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await StorageTestHarness.init();
    setupServiceLocator();
  });

  testWidgets('AppBar 讨论转化菜单同时提供转玉简与沉淀指令', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final db = LocalDatabaseService();
    final suffix = DateTime.now().microsecondsSinceEpoch;
    final agentId = 'agent-menu-$suffix';
    final channelId = 'dm_user_$agentId-$suffix';
    await tester.runAsync(() async {
      await db.createChannel(
        Channel.withMemberIds(
          id: channelId,
          name: 'Menu',
          type: 'dm',
          memberIds: ['user', agentId],
          isPrivate: true,
        ),
        'user',
      );
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: ChatScreen(
          agentId: agentId,
          agentName: 'Agent',
          channelId: channelId,
        ),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final menu = find.byKey(const Key('chat_discussion_actions_menu'));
    expect(menu, findsOneWidget, reason: '顶栏应该有统一的讨论转化菜单');
    await tester.tap(menu);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final zh = lookupAppLocalizations(const Locale('zh'));
    expect(find.text(zh.quickCreateConvertDiscussion), findsOneWidget);
    expect(find.text(zh.chat_distillDiscussion), findsOneWidget);
    expect(zh.chat_distillDiscussion, startsWith('将当前讨论'),
        reason: '顶栏两项句式要对称，别一长一短');
  });
}

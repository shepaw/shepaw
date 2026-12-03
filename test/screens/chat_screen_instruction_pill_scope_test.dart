import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/channel.dart';
import 'package:shepaw/models/instruction_message.dart';
import 'package:shepaw/screens/chat_screen.dart';
import 'package:shepaw/service_locator.dart';
import 'package:shepaw/services/composer_draft_service.dart';
import 'package:shepaw/services/local_database_service.dart';

import '../storage/test_harness.dart';

/// 输入框上方的指令胶囊按会话归属：切到同一 Agent 的另一条会话时，
/// 上一会话挂的胶囊不能跟着过去。
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await StorageTestHarness.init();
    setupServiceLocator();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await getIt<ComposerDraftService>().reloadForActivePouch();
  });

  Future<void> pumpChatScreen(
    WidgetTester tester, {
    required String agentId,
    required String channelId,
  }) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh'),
          home: ChatScreen(
            // 生产里切会话整页重建（桌面用 ValueKey(selected.key)）；测试
            // 里不显式加 key 会复用旧 State，测不出胶囊是否跨会话。
            key: ValueKey('chat_$channelId'),
            agentId: agentId,
            agentName: 'Agent',
            channelId: channelId,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('attached instruction pill belongs to one session only',
      (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final suffix = DateTime.now().microsecondsSinceEpoch;
    final agentId = 'agent-pill-$suffix';
    final channelA = 'dm_user_$agentId-a-$suffix';
    final channelB = 'dm_user_$agentId-b-$suffix';
    final db = LocalDatabaseService();
    await tester.runAsync(() async {
      for (final id in <String>[channelA, channelB]) {
        await db.createChannel(
          Channel.withMemberIds(
            id: id,
            name: 'Pill',
            type: 'dm',
            memberIds: <String>['user', agentId],
            isPrivate: true,
          ),
          'user',
        );
      }
    });

    // 会话 A 里选中一条指令，挂上胶囊。
    getIt<ComposerDraftService>().attachInstruction(
      channelA,
      const AttachedInstruction(
        id: 'i-jade',
        name: '玉简整理',
        contentSnapshot: '整理玉简',
      ),
      agentId: agentId,
    );

    await pumpChatScreen(tester, agentId: agentId, channelId: channelA);
    expect(find.text('玉简整理'), findsOneWidget,
        reason: '胶囊应出现在挂上它的会话 A');

    // 整页切到会话 B（会话列表点选 / 路由替换）。
    await pumpChatScreen(tester, agentId: agentId, channelId: channelB);
    expect(find.text('玉简整理'), findsNothing,
        reason: '会话 B 的输入框上方不应出现会话 A 的胶囊');
  });
}

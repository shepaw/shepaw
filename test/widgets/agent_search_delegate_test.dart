import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/channel.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/services/local_database_service.dart';
import 'package:shepaw/services/message_search_service.dart';
import 'package:shepaw/widgets/agent_search_delegate.dart';
import 'package:shepaw/widgets/shepaw_search_page.dart';

void main() {
  testWidgets('zh 搜索结果的频道兜底、未知频道和星期不再是英文', (tester) async {
    final sentAt = DateTime.now().subtract(const Duration(days: 2));
    final delegate = AgentSearchDelegate(
      agents: const [],
      databaseService: LocalDatabaseService(),
      messageSearchService: MessageSearchService(LocalDatabaseService()),
      debugSearchChannels: (_) async => [
        Channel(id: 'g1', name: '设计组', type: 'group', members: const []),
        Channel(id: 'd1', name: '私聊甲', type: 'dm', members: const []),
      ],
      debugSearchMessages: (_) async => [
        MessageSearchResult(
          channelName: '',
          message: Message(
            id: 'm1',
            from: MessageFrom(id: 'u', type: 'user', name: '我'),
            channelId: 'g1',
            type: MessageType.text,
            content: '这里有关键词',
            timestampMs: sentAt.millisecondsSinceEpoch,
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: FilledButton(
                onPressed: () {
                  showShepawSearch(
                    context: context,
                    delegate: delegate,
                    query: '关键词',
                  );
                },
                child: const Text('搜索'),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('搜索'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(find.text('群'), findsWidgets);
    expect(find.text('聊天'), findsOneWidget);
    expect(find.text('未知'), findsOneWidget);
    final weekday = MaterialLocalizations.of(
      tester.element(find.text('未知')),
    ).narrowWeekdays[sentAt.weekday % 7];
    expect(find.text(weekday), findsOneWidget);
    for (final english in const [
      'Group',
      'Chat',
      'Unknown',
      'Mon',
      'Tue',
      'Wed',
      'Thu',
      'Fri',
      'Sat',
      'Sun',
    ]) {
      expect(find.text(english), findsNothing);
    }
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/widgets/collapsible_message_bubble.dart';
import 'package:shepaw/widgets/message_bubble.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Message longAnswer({
    Map<String, dynamic>? metadata,
    String? content,
  }) => Message(
        id: 'm-long',
        content: content ?? '这是一段很长的回答。' * 400,
        timestampMs: 0,
        from: MessageFrom(id: 'agent-1', type: 'agent', name: 'Agent'),
        type: MessageType.text,
        metadata: metadata,
      );

  Map<String, dynamic> thinkingMetadata() => {
        'progress_content': '先想一下',
        'collapsible_title': 'Thinking',
        'collapsible': true,
        'auto_collapse': true,
      };

  Future<void> pumpBubble(
    WidgetTester tester,
    Message message, {
    required bool isLatestMessage,
    bool isMyMessage = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          // 展开的 4000 字回答比测试视口高；给纵向无界约束，避免
          // RenderFlex overflow 掩盖真正的断言。
          body: SingleChildScrollView(
            child: MessageBubble(
              message: message,
              isMyMessage: isMyMessage,
              isLatestMessage: isLatestMessage,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('历史里的长回答仍然折叠', (tester) async {
    await pumpBubble(tester, longAnswer(), isLatestMessage: false);

    expect(find.byType(CollapsibleMessageBubble), findsOneWidget);
  });

  testWidgets('最新一条长回答保持展开，回合结束不会突然消失', (tester) async {
    await pumpBubble(tester, longAnswer(), isLatestMessage: true);

    expect(find.byType(CollapsibleMessageBubble), findsNothing);
  });

  testWidgets('最新回答带 thinking 时只折叠 thinking，正文保持展开', (tester) async {
    await pumpBubble(
      tester,
      longAnswer(metadata: thinkingMetadata()),
      isLatestMessage: true,
    );

    expect(find.byType(CollapsibleMessageBubble), findsOneWidget);
    expect(find.text('Thinking'), findsOneWidget);
  });

  testWidgets('历史回答带 thinking 时 thinking 和正文都折叠', (tester) async {
    await pumpBubble(
      tester,
      longAnswer(metadata: thinkingMetadata()),
      isLatestMessage: false,
    );

    expect(find.byType(CollapsibleMessageBubble), findsNWidgets(2));
  });

  // 折叠时长回答以前只剩一个「详情」标题，正文全隐藏，用户会以为回复被
  // 截断了。折叠态要露出正文开头 + 明确的展开标签，展开后仍是完整 Markdown。
  testWidgets('历史长回答折叠时露出正文开头，点击后展示完整正文', (tester) async {
    await pumpBubble(tester, longAnswer(), isLatestMessage: false);

    final collapsed = tester.widget<CollapsibleMessageBubble>(
      find.byType(CollapsibleMessageBubble),
    );
    expect(collapsed.collapsedPreview, isNotNull);
    expect(collapsed.collapsedPreview, contains('这是一段很长的回答'));
    expect(find.text(collapsed.collapsedPreview!), findsOneWidget,
        reason: '折叠态要真的把正文开头渲染出来，而不只是带个属性');
    expect(collapsed.collapsedLabel, isNotNull);
    expect(RegExp(r'\d').hasMatch(collapsed.collapsedLabel!), isTrue,
        reason: '折叠标签要带全文字数，明确告诉用户后面还有正文');
    expect(find.byType(StableMarkdownBody), findsNothing,
        reason: '折叠时不应布局整篇 Markdown');
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);

    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();

    expect(find.byType(StableMarkdownBody), findsOneWidget);
    expect(find.byIcon(Icons.expand_more), findsOneWidget);
  });

  test('折叠预览压平空白且限制扫描长度', () {
    expect(MessageBubble.collapsedPreviewOf(''), '');
    expect(MessageBubble.collapsedPreviewOf('  a\n\n  b  '), 'a b');
    final preview = MessageBubble.collapsedPreviewOf('很长' * 1000);
    expect(preview.length, lessThanOrEqualTo(320));
  });

  test('折叠预览不会把 emoji 的代理对切半', () {
    // 😀 占 319 / 320 两个 code unit，正好骑在扫描边界上。
    final head = 'a' * 319;
    final tail = 'b' * 20;
    final preview = MessageBubble.collapsedPreviewOf('$head😀$tail');
    expect(preview, head);
    expect(preview.codeUnits.last, lessThan(0xD800));
  });

  testWidgets('折叠标签按 Unicode 字符数统计，emoji 不算两个字', (tester) async {
    final content = '😀' * 10 + '回答。' * 1300;
    await pumpBubble(
      tester,
      longAnswer(content: content),
      isLatestMessage: false,
    );

    final collapsed = tester.widget<CollapsibleMessageBubble>(
      find.byType(CollapsibleMessageBubble),
    );
    expect(collapsed.collapsedLabel, contains('${content.runes.length}'));
    expect(collapsed.collapsedLabel, isNot(contains('${content.length}')));
  });

  testWidgets('长用户消息的折叠标签用通用措辞，不说 answer', (tester) async {
    await pumpBubble(
      tester,
      longAnswer(),
      isLatestMessage: false,
      isMyMessage: true,
    );

    final collapsed = tester.widget<CollapsibleMessageBubble>(
      find.byType(CollapsibleMessageBubble),
    );
    expect(collapsed.collapsedLabel, contains('Show full message'));
    expect(collapsed.collapsedLabel, isNot(contains('answer')));
  });
}

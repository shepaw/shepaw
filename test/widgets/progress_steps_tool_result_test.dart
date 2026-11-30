import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/models/progress_step.dart';
import 'package:shepaw/services/messaging/stream_content_splitter.dart';
import 'package:shepaw/widgets/message_bubble.dart';
import 'package:shepaw/widgets/progress_steps_view.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('zh'),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  test('ProgressStep 解析 input / output / error / omitted_tools 字段', () {
    final steps = ProgressStep.parseList([
      {
        'id': 'omitted',
        'type': 'tool',
        'title': '5 earlier steps',
        'status': 'completed',
        'omitted': 5,
        'omitted_tools': 2,
      },
      {
        'id': 'c1',
        'type': 'tool',
        'title': 'Bash',
        'tool_kind': 'execute',
        'summary': 'cargo test',
        'status': 'failed',
        'input': '{"command": "cargo test"}',
        'output': 'running 2 tests',
        'error': 'assertion failed at line 42',
      },
    ]);
    expect(steps, hasLength(2));
    expect(steps[0].omittedTools, 2);
    expect(steps[1].hasInput, isTrue);
    expect(steps[1].hasOutput, isTrue);
    expect(steps[1].hasError, isTrue);
    expect(steps[1].hasExpandableContent, isTrue);
  });

  testWidgets('工具步骤可点击展开查看 Input / Output / Error，失败行自带首行错误预览',
      (tester) async {
    final steps = ProgressStep.parseList([
      {
        'id': 't1',
        'type': 'tool',
        'title': 'Bash',
        'tool_kind': 'execute',
        'summary': 'git status',
        'status': 'failed',
        'input': '{"command": "git status"}',
        'output': 'On branch main',
        'error': 'fatal: not a git repository\ndetail line 2',
      },
    ]);

    await tester.pumpWidget(
      _wrap(
        ProgressStepsView(
          stateKey: 'req-tool-1',
          steps: steps,
          isStreaming: false,
          hasAnswer: true,
          autoCollapse: true,
          isMyMessage: false,
          bodyBuilder: (_, body, __) => Text(body),
        ),
      ),
    );

    // 默认收起：展开步骤列表
    await tester.tap(find.byType(GestureDetector).first);
    await tester.pumpAndSettle();

    // 失败步骤收起态自带首行错误预览，详情卡片尚未展开
    expect(find.text('fatal: not a git repository'), findsOneWidget);
    expect(find.text('Input'), findsNothing);
    expect(find.text('Output'), findsNothing);

    // 点击该工具行展开完整入参 / 输出 / 错误详情
    await tester.tap(find.textContaining('Bash'));
    await tester.pumpAndSettle();

    expect(find.text('Input'), findsOneWidget);
    expect(find.text('{"command": "git status"}'), findsOneWidget);
    expect(find.text('Output'), findsOneWidget);
    expect(find.text('On branch main'), findsOneWidget);
    expect(find.text('Error'), findsOneWidget);
    expect(find.text('fatal: not a git repository\ndetail line 2'), findsOneWidget);
  });

  testWidgets('交错输出（已有正文 + 工具正在运行）在正文下方显示 ProgressLiveActivityPill',
      (tester) async {
    final msg = Message(
      id: 'streaming_interleaved',
      from: MessageFrom(id: 'agent-1', type: 'agent', name: 'Coder'),
      type: MessageType.text,
      content: '我先检查一下构建日志。',
      timestampMs: 1700000000000,
      metadata: {
        'request_id': 'req-interleaved',
        'collapsible': true,
        'progress_steps': [
          {
            'id': 'tool-1',
            'type': 'tool',
            'title': 'Bash',
            'tool_kind': 'execute',
            'summary': 'cargo check',
            'status': 'running',
          },
        ],
      },
    );

    await tester.pumpWidget(
      _wrap(
        MessageBubble(
          message: msg,
          isMyMessage: false,
          isStreaming: true,
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(ProgressLiveActivityPill), findsOneWidget);
    expect(find.textContaining('Bash: cargo check'), findsWidgets);
  });

  test('StreamContentSplitter.onThinkingChunk 不污染正文且全量 progress_steps 复位 stepsBroken', () {
    final splitter = StreamContentSplitter();
    splitter.stepsBroken = true;
    splitter.divertToProgress = false;
    splitter.alreadySplitUpstream = true;

    splitter.onThinkingChunk('内部推理过程');
    expect(splitter.answerContent, isEmpty);
    expect(splitter.progressContent, contains('内部推理过程'));

    final meta = splitter.onMetadata({
      'collapsible': false,
      'progress_steps': [
        {'id': 'th-1', 'type': 'thought', 'title': 'Thinking', 'status': 'completed'},
      ],
    });
    expect(splitter.stepsBroken, isFalse);
    expect(meta['progress_steps'], isA<List>());
    expect((meta['progress_steps'] as List).length, 1);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/progress_step.dart';
import 'package:shepaw/widgets/progress_steps_view.dart';

const _steps = [
  ProgressStep(
    id: 'th-1',
    type: ProgressStepType.thought,
    title: 'Thinking',
    status: ProgressStepStatus.completed,
    body: '先看一下目录',
  ),
  ProgressStep(
    id: 't1',
    type: ProgressStepType.tool,
    title: 'Bash',
    toolKind: 'execute',
    summary: 'pnpm test',
    status: ProgressStepStatus.completed,
  ),
  ProgressStep(
    id: 't2',
    type: ProgressStepType.tool,
    title: 'Read',
    toolKind: 'read',
    status: ProgressStepStatus.failed,
  ),
];

Widget _host({
  required List<ProgressStep> steps,
  required bool streaming,
  bool hasAnswer = false,
}) {
  return MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: ProgressStepsView(
        steps: steps,
        isStreaming: streaming,
        hasAnswer: hasAnswer,
        autoCollapse: true,
        isMyMessage: false,
        bodyBuilder: (context, body, streaming) => Text(body),
      ),
    ),
  );
}

void main() {
  testWidgets('finished turn shows a one-line summary, collapsed',
      (tester) async {
    await tester.pumpWidget(_host(steps: _steps, streaming: false));
    await tester.pumpAndSettle();
    expect(find.text('Thought · 2 tool calls · 1 failed'), findsOneWidget);
    expect(find.textContaining('pnpm test'), findsNothing);
  });

  testWidgets(
      'tapping the header lists steps; tapping a thought shows its body',
      (tester) async {
    await tester.pumpWidget(_host(steps: _steps, streaming: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thought · 2 tool calls · 1 failed'));
    await tester.pump();
    expect(find.textContaining('pnpm test'), findsOneWidget);
    expect(find.text('先看一下目录'), findsNothing);

    await tester.tap(find.text('Thinking'));
    await tester.pump();
    expect(find.text('先看一下目录'), findsOneWidget);
  });

  testWidgets(
      'streaming shows the running step in the header and auto-collapses '
      'once the answer starts', (tester) async {
    const running = [
      ProgressStep(
        id: 't1',
        type: ProgressStepType.tool,
        title: 'Bash',
        summary: 'pnpm test',
        status: ProgressStepStatus.running,
      ),
    ];
    await tester.pumpWidget(_host(steps: running, streaming: true));
    await tester.pump();
    // 流式且还没有正文：默认展开，头部和步骤行里都能看到当前动作。
    expect(find.text('Bash: pnpm test'), findsOneWidget);
    expect(find.textContaining('pnpm test'), findsNWidgets(2));

    await tester.pumpWidget(_host(
      steps: const [
        ProgressStep(
          id: 't1',
          type: ProgressStepType.tool,
          title: 'Bash',
          summary: 'pnpm test',
          status: ProgressStepStatus.completed,
        ),
      ],
      streaming: false,
      hasAnswer: true,
    ));
    await tester.pump();
    expect(find.text('1 tool calls'), findsOneWidget);
    expect(find.textContaining('pnpm test'), findsNothing);
  });

  test('formatDuration rounds to nearest second and formatDetailedDuration shows ms',
      () {
    expect(ProgressStepsView.formatDuration(Duration.zero), '0s');
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 245)),
      '0s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 499)),
      '0s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 500)),
      '1s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 999)),
      '1s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 1250)),
      '1s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 1500)),
      '2s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 59500)),
      '1m 0s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(seconds: 65)),
      '1m 5s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: -1)),
      '',
    );

    expect(ProgressStepsView.formatDetailedDuration(Duration.zero), '0ms');
    expect(
      ProgressStepsView.formatDetailedDuration(
          const Duration(milliseconds: 245)),
      '245ms',
    );
    expect(
      ProgressStepsView.formatDetailedDuration(
          const Duration(milliseconds: 1250)),
      '1250ms',
    );
    expect(
      ProgressStepsView.formatDetailedDuration(
          const Duration(milliseconds: -1)),
      '',
    );
  });

  testWidgets(
      'sub-second tool call shows 0s in the list and exact ms when expanded',
      (tester) async {
    final start = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    final steps = [
      ProgressStep(
        id: 't-fast',
        type: ProgressStepType.tool,
        title: 'Read',
        toolKind: 'read',
        summary: 'lib/main.dart',
        status: ProgressStepStatus.completed,
        startedAt: start,
        endedAt: start.add(const Duration(milliseconds: 245)),
      ),
      ProgressStep(
        id: 't-round-up',
        type: ProgressStepType.tool,
        title: 'Grep',
        toolKind: 'search',
        summary: 'formatDuration',
        status: ProgressStepStatus.completed,
        startedAt: start,
        endedAt: start.add(const Duration(milliseconds: 680)),
      ),
      ProgressStep(
        id: 't-slow',
        type: ProgressStepType.tool,
        title: 'Bash',
        toolKind: 'execute',
        summary: 'flutter test',
        status: ProgressStepStatus.completed,
        startedAt: start,
        endedAt: start.add(const Duration(milliseconds: 1680)),
        output: 'All tests passed!',
      ),
    ];

    await tester.pumpWidget(_host(steps: steps, streaming: false));
    await tester.pumpAndSettle();

    // 展开步骤列表：245ms -> 0s，680ms -> 1s，1680ms -> 2s；详细毫秒尚未展开。
    await tester.tap(find.text('3 tool calls'));
    await tester.pump();
    expect(find.text('0s'), findsOneWidget);
    expect(find.text('1s'), findsOneWidget);
    expect(find.text('2s'), findsOneWidget);
    expect(find.text('245ms'), findsNothing);
    expect(find.text('680ms'), findsNothing);
    expect(find.text('1680ms'), findsNothing);

    // 点开仅有耗时的快工具行，能看到精确毫秒数。
    await tester.tap(find.textContaining('Read'));
    await tester.pump();
    expect(find.text('245ms'), findsOneWidget);

    await tester.tap(find.textContaining('Grep'));
    await tester.pump();
    expect(find.text('680ms'), findsOneWidget);

    // 点开带输出的工具行，也能看到精确毫秒数与输出。
    await tester.tap(find.textContaining('Bash'));
    await tester.pump();
    expect(find.text('1680ms'), findsOneWidget);
    expect(find.text('All tests passed!'), findsOneWidget);
  });
}

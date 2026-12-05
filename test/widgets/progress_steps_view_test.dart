import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/l10n/app_localizations_en.dart';
import 'package:shepaw/l10n/app_localizations_zh.dart';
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

  test('formatDuration uses seconds with two decimals and larger units', () {
    expect(ProgressStepsView.formatDuration(Duration.zero), '0s');
    // 毫秒变成秒的两位小数（10ms 精度），最小单位始终是秒。
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 1)),
      '0s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 5)),
      '0.01s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 245)),
      '0.25s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 499)),
      '0.50s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 999)),
      '1s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 1000)),
      '1s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 1250)),
      '1.25s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 1680)),
      '1.68s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 59500)),
      '59.50s',
    );
    // 两位小数取整正好跨过一分钟时，必须进位到分档，不能显示 60.00s。
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 59999)),
      '1m',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 60000)),
      '1m',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 65000)),
      '1m 5s',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 70245)),
      '1m 10s',
    );
    // 小时档。
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 3600000)),
      '1h',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: 3900000)),
      '1h 5m',
    );
    expect(
      ProgressStepsView.formatDuration(const Duration(milliseconds: -1)),
      '',
    );
  });

  test('headerText carries summed thought time into larger units', () {
    final start = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    List<ProgressStep> thoughts(List<int> ms) => [
          for (var i = 0; i < ms.length; i++)
            ProgressStep(
              id: 'th-$i',
              type: ProgressStepType.thought,
              title: 'Thinking',
              status: ProgressStepStatus.completed,
              startedAt: start,
              endedAt: start.add(Duration(milliseconds: ms[i])),
            ),
        ];

    // 245 + 680 = 925ms，按秒的两位小数显示。
    expect(
      ProgressStepsView.headerText(
          AppLocalizationsEn(), thoughts(const [245, 680]),
          streaming: false),
      'Thought for 0.93s',
    );
    expect(
      ProgressStepsView.headerText(
          AppLocalizationsZh(), thoughts(const [245, 680]),
          streaming: false),
      '思考 0.93s',
    );
    // 一分钟内仍是秒档，超过一分钟只到分/秒、不带小数。
    expect(
      ProgressStepsView.headerText(
          AppLocalizationsEn(), thoughts(const [59500]),
          streaming: false),
      'Thought for 59.50s',
    );
    expect(
      ProgressStepsView.headerText(
          AppLocalizationsEn(), thoughts(const [70245]),
          streaming: false),
      'Thought for 1m 10s',
    );
    expect(
      ProgressStepsView.headerText(
          AppLocalizationsZh(), thoughts(const [70245]),
          streaming: false),
      '思考 1m 10s',
    );
    // 没有时间戳的老数据仍只写「已思考」，不把未知说成 0 毫秒。
    expect(
      ProgressStepsView.headerText(AppLocalizationsEn(), _steps,
          streaming: false),
      'Thought · 2 tool calls · 1 failed',
    );
  });

  testWidgets('tool rows show carried durations without a second tap',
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
        id: 't-sub-second',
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
      ProgressStep(
        id: 't-long',
        type: ProgressStepType.tool,
        title: 'Cargo',
        toolKind: 'execute',
        summary: 'cargo build',
        status: ProgressStepStatus.completed,
        startedAt: start,
        endedAt: start.add(
            const Duration(seconds: 70, milliseconds: 245)),
      ),
    ];

    await tester.pumpWidget(_host(steps: steps, streaming: false));
    await tester.pumpAndSettle();

    // 展开列表即可看到毫秒并入秒的两位小数、以及再往上的分档。
    await tester.tap(find.text('4 tool calls'));
    await tester.pump();
    expect(find.text('0.25s'), findsOneWidget);
    expect(find.text('0.68s'), findsOneWidget);
    expect(find.text('1.68s'), findsOneWidget);
    expect(find.text('1m 10s'), findsOneWidget);
    expect(find.text('245ms'), findsNothing);
    expect(find.text('1s 680ms'), findsNothing);

    // 只有耗时的行不再多一层展开箭头（表头 + 带输出的那一行，共两个）。
    expect(find.byIcon(Icons.expand_more), findsNWidgets(2));

    // 带输出的工具行仍可展开查看详情，行尾耗时不受影响。
    await tester.tap(find.textContaining('Bash'));
    await tester.pump();
    expect(find.text('All tests passed!'), findsOneWidget);
    expect(find.text('1.68s'), findsOneWidget);
  });
}

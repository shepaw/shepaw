import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/jade_slip.dart';
import 'package:shepaw/screens/jade_slip_screen.dart';
import 'package:shepaw/services/jade_slip_service.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/slip_scope_documents.dart';
import 'package:shepaw/widgets/jade_slip_quick_create/quick_create_strings.dart';

import '../../storage/memory_scope_transport.dart';
import '../../storage/test_harness.dart';

/// Phase 3.2：列表行徽标 + 待验收 / 归属 Agent 本地筛选。
/// 主机读写面用内存袋子，筛选只走同一份快照，不发额外请求。
void main() {
  const self = 'aaaaaaaaaaaaaaaa';

  setUpAll(() async {
    await StorageTestHarness.init();
  });

  setUp(() {
    final docs = SlipScopeDocuments(
      store: PouchScopeStore(
        transport: MemoryScopeTransport(),
        pouchId: 'test-pouch',
      ),
      deviceId: self,
    );
    JadeSlipService.instance
      ..resetForPouchSwitch()
      ..debugDocuments = () => docs;
  });

  tearDown(() {
    JadeSlipService.instance.debugDocuments = null;
  });

  Widget app() => const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('zh'),
        home: Scaffold(body: JadeSlipScreen(embedded: true)),
      );

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(app());
      for (var i = 0; i < 6; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
  }

  testWidgets('有 submitted / blocked / gaps 时列表行出现对应徽标', (tester) async {
    late String reviewId;
    late String plainId;
    await tester.runAsync(() async {
      final review = await JadeSlipService.instance.create(
        title: '待验收玉简',
        items: const <JadeSlipItem>[
          JadeSlipItem(
            id: 'i1',
            text: '已提交项',
            state: JadeSlipItemState.submitted,
          ),
          JadeSlipItem(
            id: 'i2',
            text: '被堵项',
            state: JadeSlipItemState.blocked,
            gaps: <JadeSlipGap>[
              JadeSlipGap(id: 'g1', text: '缺资料'),
            ],
          ),
        ],
      );
      final plain = await JadeSlipService.instance.create(title: '普通玉简');
      reviewId = review.id;
      plainId = plain.id;
    });
    await pumpScreen(tester);

    expect(find.byKey(ValueKey('slip-badge-review-$reviewId')), findsOneWidget);
    expect(find.byKey(ValueKey('slip-badge-blocked-$reviewId')), findsOneWidget);
    expect(find.byKey(ValueKey('slip-badge-gaps-$reviewId')), findsOneWidget);
    expect(find.text('${qc(lookupAppLocalizations(const Locale('zh')), 'badgeReview')} 1'), findsOneWidget);
    expect(find.byKey(ValueKey('slip-badge-review-$plainId')), findsNothing);
    expect(find.byKey(ValueKey('slip-badge-gaps-$plainId')), findsNothing);
  });

  testWidgets('待验收筛选只留有待验收项的玉简', (tester) async {
    await tester.runAsync(() async {
      await JadeSlipService.instance.create(
        title: '待验收玉简',
        items: const <JadeSlipItem>[
          JadeSlipItem(
            id: 'i1',
            text: '已提交项',
            state: JadeSlipItemState.submitted,
          ),
        ],
      );
      await JadeSlipService.instance.create(title: '普通玉简');
    });
    await pumpScreen(tester);

    expect(find.text('待验收玉简'), findsOneWidget);
    expect(find.text('普通玉简'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('slip-review-filter')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.text('待验收玉简'), findsOneWidget);
    expect(find.text('普通玉简'), findsNothing);
  });

  testWidgets('归属 Agent 下拉只留该 Agent 的玉简', (tester) async {
    await tester.runAsync(() async {
      await JadeSlipService.instance.create(
        title: '甲的任务',
        assigneeAgentId: 'a1',
        assigneeAgentName: '甲',
      );
      await JadeSlipService.instance.create(
        title: '乙的任务',
        assigneeAgentId: 'a2',
        assigneeAgentName: '乙',
      );
    });
    await pumpScreen(tester);

    await tester.tap(find.byKey(const ValueKey('slip-agent-filter')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byWidgetPredicate(
      (w) =>
          w is PopupMenuItem &&
          w.child is Text &&
          (w.child! as Text).data == '甲',
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.text('甲的任务'), findsOneWidget);
    expect(find.text('乙的任务'), findsNothing);
  });

  test('归属 Agent 筛选：未指派与具体 agent 互斥', () {
    const unassigned = JadeSlip(
      id: 'a',
      title: '空',
      deviceId: 'd',
      createdAt: 1,
      updatedAt: 1,
    );
    const assigned = JadeSlip(
      id: 'b',
      title: '有主',
      assigneeAgentId: 'agent-1',
      deviceId: 'd',
      createdAt: 1,
      updatedAt: 1,
    );
    expect(jadeSlipMatchesAgentFilter(unassigned, jadeSlipNoAssigneeFilter),
        isTrue);
    expect(jadeSlipMatchesAgentFilter(assigned, jadeSlipNoAssigneeFilter),
        isFalse);
    expect(jadeSlipMatchesAgentFilter(assigned, 'agent-1'), isTrue);
    expect(jadeSlipMatchesAgentFilter(unassigned, 'agent-1'), isFalse);
  });
}

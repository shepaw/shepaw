import 'package:shepaw/l10n/app_localizations.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/jade_slip.dart';
import 'package:shepaw/widgets/jade_slip_quick_create/jade_slip_quick_create_sheet.dart';
import 'package:shepaw/widgets/jade_slip_quick_create/jade_slip_quick_create_seed.dart';
import 'package:shepaw/widgets/jade_slip_quick_create/quick_create_strings.dart';
import 'package:shepaw/widgets/jade_slip_quick_create/slip_draft.dart';

/// Step1 → step2 的 widget 回归。服务、派发、导航全部注入假实现，不碰真主机，
/// 也不依赖另一个 agent 正在改的编辑页。
void main() {
  Widget app(_FakeCreate fake, JadeSlipQuickCreateSeed seed) => MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => unawaited(showJadeSlipQuickCreateSheet(
                  context,
                  seed: seed,
                  onCreate: fake.create,
                  onDispatch: fake.dispatch,
                  onOpenDetail: fake.openDetail,
                  onBlankCreate: fake.blank,
                  draftResolver: fake.resolve,
                )),
                child: const Text('打开快速发起'),
              ),
            ),
          ),
        ),
      );

  Future<void> openSheet(
    WidgetTester tester,
    _FakeCreate fake, {
    JadeSlipQuickCreateSeed seed = const JadeSlipQuickCreateSeed(),
  }) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(fake, seed));
    await tester.tap(find.text('打开快速发起'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> pumpAsync(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
  }

  testWidgets('第一步显示输入与两个创建入口', (tester) async {
    final fake = _FakeCreate();
    await openSheet(tester, fake);

    expect(find.text(qc(lookupAppLocalizations(const Locale('zh')), 'intentStep')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-create-input')), findsOneWidget);
    expect(find.text(qc(lookupAppLocalizations(const Locale('zh')), 'aiDraft')), findsOneWidget);
    expect(find.text(qc(lookupAppLocalizations(const Locale('zh')), 'blankSlip')), findsOneWidget);
    expect(find.text(qc(lookupAppLocalizations(const Locale('zh')), 'blankForm')), findsOneWidget);
    expect(fake.createCalls, 0);
  });

  testWidgets('草稿请求失败时仍出降级预览，并能创建一条玉简', (tester) async {
    final fake = _FakeCreate()
      ..resolve = (seed) async => throw StateError('offline');
    await openSheet(tester, fake);

    await tester.enterText(
      find.byKey(const ValueKey('quick-create-input')),
      '做一个登录页\n- [ ] 改按钮\n- [ ] 补单测',
    );
    await tester.tap(find.byKey(const ValueKey('quick-create-ai')));
    await pumpAsync(tester);

    expect(find.byKey(const ValueKey('quick-create-preview')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-create-degraded')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('quick-create-title')),
        matching: find.text('做一个登录页'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('quick-create-checklist')),
        matching: find.textContaining('改按钮'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('quick-create-checklist')),
        matching: find.textContaining('补单测'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('quick-create-save')));
    await pumpAsync(tester);

    expect(fake.drafts.single.degraded, isTrue);
    expect(fake.drafts.single.items, ['改按钮', '补单测']);
    expect(fake.createCalls, 1, reason: '「仅保存草稿」只创建一条玉简');
    expect(fake.openDetailCalls, 1);
    expect(fake.dispatchCalls, 0);
    expect(fake.createdSlip?.title, '做一个登录页');
  });

  testWidgets('主机回包成功时预览非降级草稿，创建并派发只创建一次', (tester) async {
    final fake = _FakeCreate()
      ..resolve = (seed) async => <String, dynamic>{
            'type': 'slip_draft_resp',
            'request_id': 'r1',
            'data': <String, dynamic>{
              'success': true,
              'degraded': false,
              'draft': <String, dynamic>{
                'title': '主机整理好的标题',
                'goal': '把登录页改完',
                'constraints': '不能改接口',
                'done_when': '单测通过',
                'items': <String>['改样式', '补单测'],
                'deliverables': <Map<String, dynamic>>[
                  <String, dynamic>{'name': '设计稿', 'kind': 'doc'},
                ],
                'suggested_executor': <String, dynamic>{
                  'kind': 'agent',
                  'id': 'agent-1',
                  'name': '小助手',
                },
              },
            },
          };
    await openSheet(tester, fake);

    await tester.enterText(
      find.byKey(const ValueKey('quick-create-input')),
      '把登录页改完',
    );
    await tester.tap(find.byKey(const ValueKey('quick-create-ai')));
    await pumpAsync(tester);

    expect(find.text('主机整理好的标题'), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-create-degraded')), findsNothing);
    expect(find.textContaining('小助手'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('quick-create-dispatch')));
    await pumpAsync(tester);

    expect(fake.drafts.single.degraded, isFalse);
    expect(fake.createCalls, 1);
    expect(fake.dispatchCalls, 1);
    expect(fake.openDetailCalls, 0);
    expect(fake.dispatchedSlip?.id, fake.createdSlip?.id);
  });

  testWidgets('回包 data 为空时降级，仍可创建并派发', (tester) async {
    final fake = _FakeCreate()
      ..resolve = (seed) async => <String, dynamic>{
            'type': 'slip_draft_resp',
            'request_id': 'r2',
            'data': null,
          };
    await openSheet(tester, fake);

    await tester.enterText(
      find.byKey(const ValueKey('quick-create-input')),
      '离线也要能发车',
    );
    await tester.tap(find.byKey(const ValueKey('quick-create-ai')));
    await pumpAsync(tester);

    expect(find.byKey(const ValueKey('quick-create-degraded')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quick-create-dispatch')));
    await pumpAsync(tester);

    expect(fake.createCalls, 1);
    expect(fake.dispatchCalls, 1);
    expect(fake.drafts.single.title, '离线也要能发车');
  });

  testWidgets('「直接建空白玉简」走旧路径，不在弹层里重复创建', (tester) async {
    final fake = _FakeCreate();
    await openSheet(tester, fake);

    await tester.tap(find.byKey(const ValueKey('quick-create-blank')));
    await pumpAsync(tester);

    expect(fake.blankCalls, 1);
    expect(fake.createCalls, 0);
  });

  testWidgets('预览卡片可轻改标题', (tester) async {
    final fake = _FakeCreate()
      ..resolve = (seed) async => <String, dynamic>{'error': 'no host'};
    await openSheet(tester, fake);

    await tester.enterText(
      find.byKey(const ValueKey('quick-create-input')),
      '原标题',
    );
    await tester.tap(find.byKey(const ValueKey('quick-create-ai')));
    await pumpAsync(tester);
    await tester.tap(find.byKey(const ValueKey('quick-create-title')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const ValueKey('quick-create-edit-title')),
      '改过的标题',
    );
    await tester.tap(find.text(qc(lookupAppLocalizations(const Locale('zh')), 'save')));
    await pumpAsync(tester);
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('quick-create-title')),
        matching: find.text('改过的标题'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('quick-create-save')));
    await pumpAsync(tester);
    expect(fake.createdSlip?.title, '改过的标题');
    expect(fake.createCalls, 1);
  });

  testWidgets('聊天入口预填的附件与来源会话随草稿一起交给创建回调',
      (tester) async {
    final fake = _FakeCreate()
      ..resolve = (seed) async => <String, dynamic>{'error': 'offline'};
    await openSheet(
      tester,
      fake,
      seed: const JadeSlipQuickCreateSeed(
        rawText: '把这段讨论整理一下',
        contextMessages: <String>['甲：先做 A', '乙：再做 B'],
        attachmentUris: <String>['pouch://p/a.png'],
        sourceChannelId: 'ch-1',
      ),
    );

    await tester.tap(find.byKey(const ValueKey('quick-create-ai')));
    await pumpAsync(tester);
    await tester.tap(find.byKey(const ValueKey('quick-create-save')));
    await pumpAsync(tester);

    expect(fake.drafts, hasLength(1));
    final draft = fake.drafts.single;
    expect(draft.seed.sourceChannelId, 'ch-1');
    expect(draft.seed.attachmentUris, ['pouch://p/a.png']);
    expect(draft.body, contains('甲：先做 A'));
    expect(draft.body, contains('pouch://p/a.png'));
    expect(fake.createCalls, 1);
  });
}

class _FakeCreate {
  int createCalls = 0;
  int dispatchCalls = 0;
  int openDetailCalls = 0;
  int blankCalls = 0;
  final List<SlipDraft> drafts = <SlipDraft>[];
  JadeSlip? createdSlip;
  JadeSlip? dispatchedSlip;

  Future<Map<String, dynamic>> Function(JadeSlipQuickCreateSeed seed) resolve =
      (seed) async => <String, dynamic>{'error': 'offline'};

  Future<JadeSlip> create(SlipDraft draft) async {
    createCalls++;
    drafts.add(draft);
    return createdSlip = JadeSlip(
      id: 'slip-$createCalls',
      title: draft.title,
      body: draft.body,
      goal: draft.goal,
      deviceId: 'dev',
      createdAt: 1,
      updatedAt: 1,
    );
  }

  Future<void> dispatch(JadeSlip slip, SlipDraft draft) async {
    dispatchCalls++;
    dispatchedSlip = slip;
  }

  void openDetail(JadeSlip slip) {
    openDetailCalls++;
  }

  Future<void> blank() async {
    blankCalls++;
  }
}

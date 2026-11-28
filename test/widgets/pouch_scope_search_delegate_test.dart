import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/storage/pouch_types.dart';
import 'package:shepaw/widgets/storage/pouch_scope_search_delegate.dart';

void main() {
  testWidgets('支持当前空间与全袋召回双模式切换并回传命中结果', (tester) async {
    PouchSearchSelection? selected;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  selected = await showSearch<PouchSearchSelection?>(
                    context: context,
                    delegate: PouchScopeSearchDelegate(
                      hint: '搜索',
                      scopeLabel: '文件',
                      nameOf: (e) => e.path.split('/').last,
                      search: (q) async => <StoreEntry>[
                        StoreEntry(
                          path: 'docs/$q.md',
                          size: 12,
                          sha256: '',
                          mtimeMs: 0,
                        ),
                      ],
                      globalRecall: (q) async => <PouchRecallHit>[
                        PouchRecallHit(
                          uri: 'pouch://p1/app:com.shepaw.slip/records/slips/s1',
                          sourceKind: 'record',
                          scope: 'app:com.shepaw.slip',
                          domain: 'app',
                          pathOrKey: 'slips/s1',
                          kind: 'slips',
                          status: 'open',
                          title: '周报汇总-$q',
                          tags: const <String>[],
                          mtimeMs: 100,
                          score: 1.0,
                          snippet: '本周进展摘要',
                        ),
                      ],
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '架构');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('架构.md'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pouch-search-mode-global')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('周报汇总-架构'), findsOneWidget);

    await tester.tap(find.text('周报汇总-架构'));
    await tester.pumpAndSettle();
    expect(selected?.recallHit?.uri,
        'pouch://p1/app:com.shepaw.slip/records/slips/s1');
  });
}

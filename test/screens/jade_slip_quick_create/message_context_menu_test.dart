import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/widgets/chat/message_context_menu.dart';
import 'package:shepaw/widgets/jade_slip_quick_create/jade_slip_quick_create_seed.dart';
import 'package:shepaw/widgets/jade_slip_quick_create/quick_create_strings.dart';

/// 长按菜单的「转为玉简」：把选区文字 / 附件 URI / 来源会话交给快速发起。
void main() {
  Widget app(WidgetTester tester, {
    required JadeSlipConvertRequest onConvert,
    SelectedContent? selected,
    String? channelId,
  }) {
    final message = Message(
      id: 'm1',
      from: MessageFrom(id: 'u1', type: 'user', name: '我'),
      channelId: 'msg-channel',
      type: MessageType.text,
      content: '整条消息内容',
      timestampMs: 1,
      metadata: <String, dynamic>{
        'attachments': <Map<String, dynamic>>[
          <String, dynamic>{'pouch_uri': 'pouch://p/a.png'},
        ],
        'pouch_uri_scoped': 'pouch://p/b.pdf',
      },
    );
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: Scaffold(
        body: Builder(builder: (context) {
          return Center(
            child: FilledButton(
              onPressed: () {
                showMessageContextMenu(
                  context,
                  message: message,
                  anchorRect: const Rect.fromLTWH(100, 200, 100, 40),
                  isGroupMode: false,
                  channelId: channelId,
                  onReply: (_) {},
                  getSelectedContent: () => selected,
                  onConvertToJadeSlip: onConvert,
                );
              },
              child: const Text('打开菜单'),
            ),
          );
        }),
      ),
    );
  }

  testWidgets('菜单显示「转为玉简」并优先带选区文字、附件和 channelId',
      (tester) async {
    JadeSlipQuickCreateSeed? captured;
    await tester.pumpWidget(app(
      tester,
      channelId: 'ch-from-menu',
      selected: const SelectedContent(plainText: '选中片段'),
      onConvert: (seed) => captured = seed,
    ));
    await tester.tap(find.text('打开菜单'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text(qc(lookupAppLocalizations(const Locale('zh')), 'convertToSlip')), findsOneWidget);
    await tester.tap(find.text(qc(lookupAppLocalizations(const Locale('zh')), 'convertToSlip')));
    await tester.pump();

    expect(captured, isNotNull);
    expect(captured!.rawText, '选中片段');
    expect(captured!.sourceChannelId, 'ch-from-menu');
    expect(captured!.attachmentUris,
        containsAll(<String>['pouch://p/a.png', 'pouch://p/b.pdf']));
  });

  testWidgets('未选文字时回退整条消息，channelId 用消息自带的',
      (tester) async {
    JadeSlipQuickCreateSeed? captured;
    await tester.pumpWidget(app(
      tester,
      selected: null,
      onConvert: (seed) => captured = seed,
    ));
    await tester.tap(find.text('打开菜单'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text(qc(lookupAppLocalizations(const Locale('zh')), 'convertToSlip')));
    await tester.pump();

    expect(captured?.rawText, '整条消息内容');
    expect(captured?.sourceChannelId, 'msg-channel');
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/onboarding/widgets/gate_widgets.dart';
import 'package:shepaw/providers/locale_provider.dart';

void main() {
  const screen = Size(400, 800);
  const keyboard = 300.0;

  testWidgets('键盘弹起时 footer 贴着键盘顶边，主按钮不被挤出可视区', (tester) async {
    await tester.binding.setSurfaceSize(screen);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: screen,
            viewInsets: EdgeInsets.only(bottom: keyboard),
          ),
          child: GateScaffold(
            title: '标题',
            body: [
              TextField(),
              SizedBox(height: 20),
              FilledButton(onPressed: null, child: Text('提交')),
            ],
            footer: Text('忘记密码'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final keyboardTop = screen.height - keyboard;

    // Scaffold 已经按键盘高度收缩了 body，button 必须完整露在键盘上方。
    expect(
      tester.getBottomLeft(find.byType(FilledButton)).dy,
      lessThanOrEqualTo(keyboardTop),
    );

    // footer 停在键盘正上方。这里再补一次 viewInsets 的话，它会被顶到
    // 屏幕中间，表单也跟着被挤出可视区（手机端键盘弹起时的问题）。
    final footerBottom = tester.getBottomLeft(find.text('忘记密码')).dy;
    expect(footerBottom, greaterThan(keyboardTop - 100));
    expect(footerBottom, lessThanOrEqualTo(keyboardTop));
  });

  testWidgets('右上角可以切换语言', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final locale = LocaleProvider();
    addTearDown(locale.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<LocaleProvider>.value(
        value: locale,
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const GateScaffold(
            title: '标题',
            body: [Text('内容')],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byIcon(Icons.language), findsOneWidget);
    await tester.tap(find.byIcon(Icons.language));
    await tester.pumpAndSettle();
    expect(find.text('English'), findsWidgets);
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();
    expect(locale.locale?.languageCode, 'en');
  });
}

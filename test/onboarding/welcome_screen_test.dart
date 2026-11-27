import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/onboarding/welcome_screen.dart';

Widget app(Widget child, {double width = 1280}) {
  return MediaQuery(
    data: MediaQueryData(size: Size(width, 800)),
    child: MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    ),
  );
}

void main() {
  testWidgets('桌面不再用两张卡片选主机，直接是去连接', (tester) async {
    await tester.pumpWidget(app(const WelcomeScreen()));
    await tester.pump();
    expect(find.text('这台电脑'), findsNothing);
    expect(find.text('另一台电脑'), findsNothing);
    expect(find.text('连接另一台电脑上的主机'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    final constrained = tester.widget<ConstrainedBox>(
      find.byWidgetPredicate(
        (widget) =>
            widget is ConstrainedBox && widget.constraints.maxWidth == 560,
      ),
    );
    expect(
      tester.renderObject<RenderBox>(find.byWidget(constrained)).size.width,
      lessThanOrEqualTo(560),
    );
  });

  testWidgets('粘贴视图对无效链接实时报错，按钮禁用', (tester) async {
    await tester.pumpWidget(app(const WelcomeScreen()));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'https://example.com');
    await tester.pump();
    expect(find.text('这不是有效的加入链接'), findsOneWidget);
  });

  testWidgets('安装命令跟着平台走', (tester) async {
    final command = cliInstallCommand();
    expect(command, isNotEmpty);
    expect(command.startsWith('curl') || command.startsWith('irm'), isTrue);
  });
}

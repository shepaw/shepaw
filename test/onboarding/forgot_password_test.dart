import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/onboarding/forgot_password.dart';

void main() {
  testWidgets('远端忘记密码是一张说明卡，命令单独放出来', (tester) async {
    late AppLocalizations l10n;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            l10n = AppLocalizations.of(context);
            return TextButton(
              onPressed: () => showForgotPassword(
                context,
                localHost: false,
                hostPeerId: 'remote',
              ),
              child: const Text('open'),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text(l10n.forgot_remoteTitle), findsOneWidget);
    expect(find.text(l10n.forgot_remoteLead), findsOneWidget);
    expect(find.text('shepaw password set'), findsOneWidget);
    expect(find.byIcon(Icons.copy), findsOneWidget);

    await tester.tap(find.text(l10n.common_confirm));
    await tester.pumpAndSettle();
    expect(find.text(l10n.forgot_remoteTitle), findsNothing);
  });
}

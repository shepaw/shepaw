import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/onboarding/setup_done_screen.dart';
import 'package:shepaw/services/onboarding_service.dart';
import 'package:shepaw/storage/pouch_session.dart';

/// 完成页的「进入惜宝」必须自己置位首登标记。
///
/// 主界面首帧会 `consumeFirstEntryPending()`；标记只由这一下写入，漏了它
/// 新用户就只会落到空会话列表，惜宝的第一次开口永远不会发生。
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // 会话读取挂起：页面停在加载态，不会真的去签加入码（也就不碰网络）。
    PouchSessionStore.readOverride = () => Completer<PouchSession?>().future;
  });

  tearDown(() {
    PouchSessionStore.readOverride = null;
    PouchSessionStore.debugResetCache();
  });

  Widget app() => MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const SetupDoneScreen(),
        routes: {
          '/home': (_) => const Scaffold(body: Text('home')),
        },
      );

  testWidgets('点「进入惜宝」置位首登标记', (tester) async {
    await tester.pumpWidget(app());
    await tester.pump();

    await tester.tap(find.text('进入惜宝'));
    await tester.pump();
    await tester.pump();

    expect(await OnboardingService().consumeFirstEntryPending(), isTrue);
  });

  testWidgets('点「以后再说」不置位首登标记', (tester) async {
    await tester.pumpWidget(app());
    await tester.pump();

    await tester.tap(find.text('以后再说'));
    await tester.pump();
    await tester.pump();

    expect(await OnboardingService().consumeFirstEntryPending(), isFalse);
  });
}

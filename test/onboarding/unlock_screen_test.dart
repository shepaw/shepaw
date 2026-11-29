import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/onboarding/gate_entry.dart';
import 'package:shepaw/onboarding/host_entry.dart';
import 'package:shepaw/onboarding/known_host_store.dart';
import 'package:shepaw/onboarding/phone_pouch_memory.dart';
import 'package:shepaw/onboarding/unlock_screen.dart';
import 'package:shepaw/onboarding/widgets/gate_widgets.dart';
import 'package:shepaw/storage/pouch_login_client.dart';
import 'gate_controller_test.dart' as shared;

typedef Harness = shared.FakeDeps;

/// 把页面挂起来，顺手把 l10n 取出来给断言用。
Future<AppLocalizations> pumpUnlock(
  WidgetTester tester, {
  required UnlockArgs args,
  required shared.FakeDeps fake,
  Brightness brightness = Brightness.light,
}) async {
  late AppLocalizations l10n;
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh'),
      theme: ThemeData(brightness: brightness),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) {
          l10n = AppLocalizations.of(context);
          return UnlockScreen(
              key: ValueKey<Object>(args), args: args, deps: fake.build());
        },
      ),
    ),
  );
  await tester.pump();
  return l10n;
}

class Boom implements Exception {
  const Boom();

  @override
  String toString() => 'Boom';
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('只有一个密码框，没有袋子单选和袋子名输入', (tester) async {
    await pumpUnlock(
      tester,
      args: const UnlockArgs(hostPeerId: 'peer-1'),
      fake: Harness(current: shared.session()),
    );
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byType(RadioListTile<String>), findsNothing);
  });

  testWidgets('欢迎语里是「欢迎回来」', (tester) async {
    await pumpUnlock(
      tester,
      args: const UnlockArgs(hostPeerId: 'peer-1'),
      fake: Harness(current: shared.session()),
    );
    expect(find.textContaining('欢迎回来'), findsOneWidget);
  });

  testWidgets('页头是惜宝 logo，不是锁图标', (tester) async {
    await pumpUnlock(
      tester,
      args: const UnlockArgs(hostPeerId: 'peer-1'),
      fake: Harness(current: shared.session()),
    );
    expect(find.byIcon(Icons.lock_outline), findsNothing);
    final logo = tester.widget<Image>(find.byType(Image));
    expect(
      (logo.image as AssetImage).assetName,
      'assets/images/shepaw_icon.png',
    );
  });

  testWidgets('主机离线时给出说明和重试，不弹原始错误', (tester) async {
    await pumpUnlock(
      tester,
      args: const UnlockArgs(hostPeerId: 'peer-1'),
      fake: Harness(
        current: shared.session(),
        connectError: const Boom(),
        listError: const Boom(),
      ),
    );
    expect(find.byType(GateStatusCard), findsOneWidget);
    expect(find.textContaining('Boom'), findsNothing);
    expect(find.textContaining('Exception'), findsNothing);
    // 说明卡在密码框上面，表单不再被错误行拆开。
    expect(
      tester.getTopLeft(find.byType(GateStatusCard)).dy,
      lessThan(tester.getTopLeft(find.byType(TextField)).dy),
    );
    // 状态行里不再塞一颗重试，重试只留在卡片上。
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('空的本机主机不会多写一行「连不上主机」', (tester) async {
    final l10n = await pumpUnlock(
      tester,
      args: const UnlockArgs(hostPeerId: ''),
      fake: Harness(resolveLocal: () async => null),
    );
    expect(find.text(l10n.gate_errorUnreachable), findsNothing);
    expect(find.text(l10n.hostOffline_local), findsOneWidget);
    expect(find.text(l10n.gate_retry), findsOneWidget);
  });

  testWidgets('锁定后主按钮变成倒计时', (tester) async {
    await pumpUnlock(
      tester,
      args: const UnlockArgs(hostPeerId: 'peer-1'),
      fake: Harness(
        current: shared.session(),
        loginError: const PouchPasswordRequired(
          '试错太多次',
          code: 'locked',
          retryAfter: const Duration(seconds: 2),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'secret1');
    await tester.tap(find.byType(FilledButton).first);
    await tester.pump();
    expect(find.textContaining('秒后再试'), findsOneWidget);
    // 让倒计时的定时器走完，别留到 tearDown。
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('原因条只在有理由时出现', (tester) async {
    final expected = <UnlockReason, bool>{
      UnlockReason.expired: false,
      UnlockReason.switched: false,
      UnlockReason.credentialRejected: true,
      UnlockReason.hostRestarted: true,
      UnlockReason.inviteInvalid: true,
    };
    for (final entry in expected.entries) {
      final l10n = await pumpUnlock(
        tester,
        args: UnlockArgs(hostPeerId: 'peer-1', reason: entry.key),
        fake: Harness(current: shared.session()),
      );
      final present = <bool>[
        find.text(l10n.unlock_whyCredential).evaluate().isNotEmpty,
        find.text(l10n.unlock_whyRestarted).evaluate().isNotEmpty,
        find.text(l10n.unlock_whyInvite).evaluate().isNotEmpty,
      ].any((found) => found);
      expect(present, entry.value, reason: '${entry.key}');
    }
  });

  testWidgets('下拉里是记过的主机，末项是去连接', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      KnownHostStore.key: jsonEncode(<Object>[
        <String, Object>{
          'id': 'peer-1',
          'name': 'EDENZOU-MB2',
          'local': false,
          'used': 2,
        },
        <String, Object>{
          'id': 'peer-2',
          'name': 'OFFICE-PC',
          'local': false,
          'used': 1,
        },
      ]),
      PhonePouchMemory.keyFor('peer-2'): jsonEncode(<Object>[
        <String, Object>{'id': 'bag-2', 'name': '书房'},
      ]),
    });
    final l10n = await pumpUnlock(
      tester,
      args: const UnlockArgs(hostPeerId: 'peer-1', localHost: true),
      fake: Harness(current: shared.session()),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.unlock_switchHost), findsNothing);
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await tester.pumpAndSettle();
    expect(find.text('EDENZOU-MB2'), findsWidgets);
    expect(find.text('OFFICE-PC'), findsOneWidget);
    expect(find.text('Eden 的储物袋'), findsWidgets);
    expect(find.text('书房'), findsOneWidget);
    expect(find.textContaining('在线'), findsWidgets);
    expect(find.text(l10n.unlock_hostLocal), findsNothing);
    expect(find.textContaining('本机'), findsWidgets);
    expect(find.text(l10n.unlock_hostRemote), findsOneWidget);
    expect(find.text(l10n.welcome_thisComputer), findsNothing);
    expect(find.text(l10n.welcome_goConnect), findsOneWidget);

    await tester.tap(find.text('EDENZOU-MB2').last);
    await tester.pump();
    expect(find.textContaining('本机'), findsWidgets);
    expect(find.textContaining('远端 ·'), findsNothing);

    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OFFICE-PC'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(HostModeStore.key), HostMode.remote.name);

    // 主题变了会重建。不能被路由上原来的那台主机拽回去。
    await pumpUnlock(
      tester,
      args: const UnlockArgs(hostPeerId: 'peer-1', localHost: true),
      fake: Harness(current: shared.session()),
      brightness: Brightness.dark,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsOneWidget);
  });

  testWidgets('换到刚接入的主机后，页面重建仍选中它', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      KnownHostStore.key: jsonEncode(<Object>[
        <String, Object>{
          'id': 'peer-1',
          'name': 'EDENZOU-MB2',
          'local': true,
          'used': 2,
        },
        <String, Object>{
          'id': 'peer-2',
          'name': 'OFFICE-PC',
          'local': false,
          'used': 1,
        },
      ]),
    });
    final generation = ValueNotifier<int>(0);
    addTearDown(generation.dispose);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ValueListenableBuilder<int>(
          valueListenable: generation,
          builder: (context, value, child) {
            return UnlockScreen(
              args: UnlockArgs(hostPeerId: 'peer-1', localHost: true),
              deps: Harness(current: shared.session()).build(),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OFFICE-PC'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(HostModeStore.key), HostMode.remote.name);

    generation.value = 1;
    await tester.pumpAndSettle();
    expect(prefs.getString(HostModeStore.key), HostMode.remote.name);
    expect(find.text('OFFICE-PC'), findsNothing);
  });

  testWidgets('还没选主机时，下拉里可以去连接', (tester) async {
    final l10n = await pumpUnlock(
      tester,
      args: const UnlockArgs(hostPeerId: '', awaitingHost: true),
      fake: Harness(current: shared.session()),
    );
    expect(find.text(l10n.unlock_chooseHost), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await tester.pumpAndSettle();
    expect(find.text(l10n.welcome_thisComputer), findsOneWidget);
    expect(find.text(l10n.welcome_goConnect), findsOneWidget);
    await tester.tap(find.text(l10n.welcome_goConnect));
    await tester.pumpAndSettle();
    expect(find.text(l10n.connect_title), findsOneWidget);
  });
}

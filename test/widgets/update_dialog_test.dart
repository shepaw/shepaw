import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/update_model.dart';
import 'package:shepaw/screens/adaptive_home_screen.dart';
import 'package:shepaw/service_locator.dart';
import 'package:shepaw/services/update_notification_service.dart';
import 'package:shepaw/services/update_secure_download.dart';
import 'package:shepaw/widgets/update_dialog.dart';
import 'package:shepaw/widgets/update_download_dialog.dart';

import '../services/update_test_helpers.dart';

/// R4#2 / #3：强制更新不可被返回键或下载流程的显式 pop 绕过；
/// iOS store 分支不走下载 URL 白名单。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await getIt.reset();
    UpdateNotificationService().resetForTesting();
  });

  tearDown(() async => getIt.reset());

  Widget app(Widget child) => MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: Center(child: child)),
      );

  UpdateInfo info({String platform = 'macos', String? url}) => UpdateInfo.fromJson(
        baseV2Manifest()
          ..['signature'] = 'ed25519:AAAA'
          ..['platform'] = platform
          ..['arch'] = 'universal'
          ..['downloadUrl'] = url ??
              'https://release.shepaw.com/download/shepaw-1.0.24-macos.tar.gz'
          ..['minSupportedVersion'] = '1.0.20',
      );

  Future<void> open(
    WidgetTester tester,
    Future<Object?> Function(BuildContext context) show,
  ) async {
    await tester.pumpWidget(app(Builder(
      builder: (context) => ElevatedButton(
        onPressed: () => show(context),
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  test('高1：通知恢复路径的下载结果交接判定', () {
    expect(shouldRouteToPending(null), isFalse);
    final info = UpdateInfo.fromJson(
      baseV2Manifest()..['signature'] = 'ed25519:AAAA',
    );
    expect(
      shouldRouteToPending(
        UpdateDialogResult(info: info, enteredInstallFlow: false),
      ),
      isFalse,
    );
    expect(
      shouldRouteToPending(
        UpdateDialogResult(info: info, enteredInstallFlow: true),
      ),
      isTrue,
      reason: '下载成功后通知恢复路径也必须调 checkPending()',
    );
  });

  testWidgets('下载对话框整个生命周期 PopScope(canPop:false)，返回键关不掉',
      (tester) async {
    await open(
      tester,
      (context) => showDialog<UpdateDownloadOutcome>(
        context: context,
        barrierDismissible: false,
        builder: (_) => UpdateDownloadDialog(
          updateInfo: info(),
          readyTitle: 'Ready',
          readyBody: 'Ready body',
        ),
      ),
    );
    // 默认下载实现用内置公钥，测试清单验签失败 → 进入 failed 态，不会有动画。
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(UpdateDownloadDialog), findsOneWidget);
    final scopeFinder = find.descendant(
      of: find.byType(UpdateDownloadDialog),
      matching: find.byType(PopScope),
    );
    expect(scopeFinder, findsOneWidget);
    expect(tester.widget<PopScope>(scopeFinder).canPop, isFalse);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    // maybePop 返回 true 表示「已处理」，doNotPop 场景也返回 true；
    // 真正的断言是对话框仍在。
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(UpdateDownloadDialog), findsOneWidget,
        reason: '系统返回键不能把下载框关掉');
  });

  testWidgets('强制框：下载失败 / 取消不会 pop 外层对话框', (tester) async {
    Future<UpdateDialogResult?>? dialogResult;
    await open(
      tester,
      (context) {
        dialogResult = UpdateDialog.show(
          context,
          updateInfo: info(),
          currentVersion: '1.0.19+1',
          mandatory: true, // isMandatory=false + forceUpgrade 推出的强制
        );
        return dialogResult!;
      },
    );

    expect(find.byType(UpdateDialog), findsOneWidget);
    final scopeFinder = find.descendant(
      of: find.byType(UpdateDialog),
      matching: find.byType(PopScope),
    );
    expect(tester.widget<PopScope>(scopeFinder).canPop, isFalse);
    expect(find.text('Required Update'), findsOneWidget);

    await tester.tap(find.text('Download Now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(UpdateDownloadDialog), findsOneWidget);

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateDownloadDialog), findsNothing);
    expect(find.byType(UpdateDialog), findsOneWidget,
        reason: '失败/取消时绝不能无条件 Navigator.pop() 关掉外层强制框');
    expect(dialogResult, isNotNull);
    await navigatorMaybePop(tester);
    await tester.pumpAndSettle();
    expect(find.byType(UpdateDialog), findsOneWidget);
  });

  testWidgets('强制框：只有真正进入安装流程才关闭，并把下载结果交给调用方',
      (tester) async {
    getIt.registerSingleton<UpdateNotificationService>(
      UpdateNotificationService(),
    );
    final pending = UpdatePending(
      path: '/tmp/verified.apk',
      version: '1.0.24',
      buildNumber: '2',
      seq: 2,
      checksum: testChecksum,
      fileSize: 10,
      downloadUrl:
          'https://release.shepaw.com/download/shepaw-1.0.24-macos.tar.gz',
      platform: 'macos',
      capability: UpdateCapability.guide,
    );
    final fake = _FakeDownloads(pending);

    Future<UpdateDialogResult?>? dialogResult;
    await open(
      tester,
      (context) {
        dialogResult = UpdateDialog.show(
          context,
          updateInfo: info(),
          currentVersion: '1.0.19+1',
          mandatory: true,
          downloads: fake,
        );
        return dialogResult!;
      },
    );

    await tester.tap(find.text('Download Now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(UpdateDownloadDialog), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    expect(find.byType(UpdateDialog), findsNothing);
    final result = await dialogResult!;
    expect(result, isNotNull);
    expect(result!.enteredInstallFlow, isTrue);
    expect(result.filePath, pending.path);
    expect(result.info.fullVersion, '1.0.24+2');
  });

  testWidgets('iOS store 分支不走下载 URL 白名单（不会被判成 unsafe URL）',
      (tester) async {
    getIt.registerSingleton<UpdateNotificationService>(
      UpdateNotificationService(),
    );
    await open(
      tester,
      (context) => UpdateDialog.show(
        context,
        updateInfo: info(
          platform: 'ios',
          url: 'https://apps.apple.com/app/id1234567890',
        ),
        currentVersion: '1.0.19+1',
        mandatory: true,
      ),
    );
    expect(find.text('Open Store'), findsOneWidget);
    await tester.tap(find.text('Open Store'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // 纯单测里 launchUrl 没有平台通道会失败，但必须走到 store 分支，
    // 而不是被 isAllowedUpdateUrl 当成「非白名单下载 URL」。
    expect(find.textContaining('(unsafe URL)'), findsNothing);
    expect(find.byType(UpdateDialog), findsOneWidget);
  });

  testWidgets('N11：iOS 强制更新即使 launchUrl 成功打开商店也不关闭对话框',
      (tester) async {
    // 让 url_launcher 的 MethodChannel 返回成功，模拟真实打开商店。
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance!.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    getIt.registerSingleton<UpdateNotificationService>(
      UpdateNotificationService(),
    );
    Future<UpdateDialogResult?>? result;
    await open(
      tester,
      (context) {
        result = UpdateDialog.show(
          context,
          updateInfo: info(
            platform: 'ios',
            url: 'https://apps.apple.com/app/id1234567890',
          ),
          currentVersion: '1.0.19+1',
          mandatory: true,
        );
        return result!;
      },
    );
    await tester.tap(find.text('Open Store'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    // 强制框必须留着，直到版本变化或用户明确完成安装。
    expect(find.byType(UpdateDialog), findsOneWidget);
    // 商店地址已被持久化，且不回退到陈旧值。
    expect(
      await UpdateNotificationService().readStoreUrl(),
      'https://apps.apple.com/app/id1234567890',
    );
  });

  testWidgets('高1：强制 pending 框任何按钮都不 pop，返回键/屏障也关不掉',
      (tester) async {
    final pending = UpdatePending(
      path: '/tmp/verified.apk',
      version: '1.0.24',
      buildNumber: '2',
      seq: 2,
      checksum: testChecksum,
      fileSize: 10,
      downloadUrl:
          'https://release.shepaw.com/download/shepaw-1.0.24-macos.tar.gz',
      platform: 'macos',
      capability: UpdateCapability.guide,
    );
    var openCalls = 0;
    Future<UpdatePendingAction?>? result;
    await open(
      tester,
      (context) {
        result = UpdatePendingDialog.show(
          context,
          pending: pending,
          verified: true,
          mandatory: true,
          onOpen: () async {
            openCalls++;
            return false; // 平台动作完成但强制态仍在 → 不关闭
          },
        );
        return result!;
      },
    );
    expect(find.byType(UpdatePendingDialog), findsOneWidget);
    final scopeFinder = find.descendant(
      of: find.byType(UpdatePendingDialog),
      matching: find.byType(PopScope),
    );
    expect(tester.widget<PopScope>(scopeFinder).canPop, isFalse);
    // 高1：能显式 Navigator.pop 的三个按钮在强制态一律不渲染。
    expect(find.text('Later'), findsNothing);
    expect(find.text("I've installed it"), findsNothing);
    expect(find.text('Clear and re-download'), findsNothing);

    await navigatorMaybePop(tester);
    await tester.pumpAndSettle();
    expect(find.byType(UpdatePendingDialog), findsOneWidget);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.byType(UpdatePendingDialog), findsOneWidget);

    // 唯一的按钮只执行平台动作，不 pop。
    await tester.tap(find.text('Open / View'));
    await tester.pumpAndSettle();
    expect(openCalls, 1);
    expect(find.byType(UpdatePendingDialog), findsOneWidget,
        reason: '强制框不能返回任何 action，也不能被按钮关闭');
  });

  testWidgets('中2：强制 + 校验失败，护栏拒绝时允许安全关闭而不卡死',
      (tester) async {
    final pending = UpdatePending(
      path: '/tmp/broken.apk',
      version: '1.0.24',
      buildNumber: '2',
      seq: 2,
      checksum: testChecksum,
      fileSize: 10,
      downloadUrl:
          'https://release.shepaw.com/download/shepaw-1.0.24-macos.tar.gz',
      platform: 'macos',
      capability: UpdateCapability.guide,
    );
    var calls = 0;
    Future<UpdatePendingAction?>? result;
    await open(
      tester,
      (context) {
        result = UpdatePendingDialog.show(
          context,
          pending: pending,
          verified: false,
          mandatory: true,
          onOpen: () async {
            calls++;
            return true; // 模拟护栏拒绝 / pending 已失效
          },
        );
        return result!;
      },
    );
    expect(find.text('Re-download'), findsOneWidget);
    expect(find.text("I've installed it"), findsNothing);
    expect(find.text('Clear and re-download'), findsNothing);
    // 强制框默认仍挡返回键与屏障。
    await navigatorMaybePop(tester);
    await tester.pumpAndSettle();
    expect(find.byType(UpdatePendingDialog), findsOneWidget);

    await tester.tap(find.text('Re-download'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(await result!, UpdatePendingAction.dismiss);
    expect(find.byType(UpdatePendingDialog), findsNothing,
        reason: 'pending 已失效时不能让会话永久卡在强制框');
  });

  testWidgets('低4：非强制 + 校验失败的主按钮返回 clear（真正重新下载）',
      (tester) async {
    final pending = UpdatePending(
      path: '/tmp/broken.apk',
      version: '1.0.24',
      buildNumber: '2',
      seq: 2,
      checksum: testChecksum,
      fileSize: 10,
      downloadUrl:
          'https://release.shepaw.com/download/shepaw-1.0.24-macos.tar.gz',
      platform: 'macos',
      capability: UpdateCapability.guide,
    );
    Future<UpdatePendingAction?>? result;
    await open(
      tester,
      (context) {
        result = UpdatePendingDialog.show(
          context,
          pending: pending,
          verified: false,
          mandatory: false,
        );
        return result!;
      },
    );
    expect(find.text('Re-download'), findsOneWidget);
    expect(find.text('Clear and re-download'), findsNothing);
    await tester.tap(find.text('Re-download'));
    await tester.pumpAndSettle();
    expect(await result!, UpdatePendingAction.clear);
  });

  testWidgets('非强制 pending 框仍可返回 installed / later', (tester) async {
    final pending = UpdatePending(
      path: '/tmp/verified.apk',
      version: '1.0.24',
      buildNumber: '2',
      seq: 2,
      checksum: testChecksum,
      fileSize: 10,
      downloadUrl:
          'https://release.shepaw.com/download/shepaw-1.0.24-macos.tar.gz',
      platform: 'macos',
      capability: UpdateCapability.guide,
    );
    Future<UpdatePendingAction?>? result;
    await open(
      tester,
      (context) {
        result = UpdatePendingDialog.show(
          context,
          pending: pending,
          verified: true,
          mandatory: false,
        );
        return result!;
      },
    );
    expect(find.text("I've installed it"), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);
    await tester.tap(find.text("I've installed it"));
    await tester.pumpAndSettle();
    expect(await result!, UpdatePendingAction.installed);
    expect(find.byType(UpdatePendingDialog), findsNothing);
  });
}

Future<bool> navigatorMaybePop(WidgetTester tester) =>
    tester.state<NavigatorState>(find.byType(Navigator)).maybePop();

class _FakeDownloads extends UpdateSecureDownload {
  _FakeDownloads(this.pending);

  final UpdatePending pending;

  @override
  Future<UpdatePending> download(
    UpdateInfo info, {
    void Function(int received, int? total)? onProgress,
    Directory? directory,
    http.Client? client,
    int attempts = UpdateSecureDownload.maxAttempts,
    Duration? timeout,
  }) async =>
      pending;
}

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/onboarding/gate_entry.dart';
import 'package:shepaw/onboarding/gate_navigator.dart';
import 'package:shepaw/onboarding/host_entry.dart';
import 'package:shepaw/onboarding/offline_entry.dart';
import 'package:shepaw/storage/pouch_login_keeper.dart';
import 'package:shepaw/storage/pouch_session.dart';

void main() {
  late bool Function() originalHostDemandsPassword;

  setUp(() {
    originalHostDemandsPassword = hostDemandsPassword;
    hostDemandsPassword = () => false;
    OfflineEntry.active.value = false;
  });

  tearDown(() {
    hostDemandsPassword = originalHostDemandsPassword;
    OfflineEntry.active.value = false;
  });

  test('没有 hint、主机也没要密码时，不补解锁原因', () {
    expect(hintForGate(null), isNull);
  });

  test('调用方已经带了解锁原因就沿用', () {
    const hint = GateHint(unlockReason: UnlockReason.credentialRejected);
    hostDemandsPassword = () => true;
    expect(hintForGate(hint), same(hint));
  });

  test('冷启动没有 hint，主机已经要密码时补上主机重启', () {
    hostDemandsPassword = () => true;
    expect(hintForGate(null)?.unlockReason, UnlockReason.hostRestarted);
  });

  test('远端会话还没过期，但主机已要密码：进解锁页而不是主页', () {
    hostDemandsPassword = () => true;
    const now = 1000;
    const session = PouchSession(
      hubUrl: 'ws://127.0.0.1:18794/peer/ws',
      pouchId: 'pouch-a',
      pouchName: '书房',
      hostPeerId: 'peer-remote',
      token: 'login-token',
      sessionId: 'sid-1',
      expiresAtMs: now + 5000,
    );
    final entry = resolveGate(
      isDesktop: true,
      mode: HostMode.remote,
      cli: LocalCliStatus.running,
      localPasswordSet: null,
      session: session,
      credentialValid: false,
      rememberedHostId: session.hostPeerId,
      nowMs: now,
      requireRelogin: hintForGate(null)?.unlockReason != null,
    );
    expect(entry, isA<GoUnlock>());
    final unlock = entry as GoUnlock;
    expect(unlock.hostPeerId, 'peer-remote');
    expect(unlock.reason, UnlockReason.expired);
  });

  test('点去登录或清理密码需求时，同步清掉离线进入标记', () {
    var opened = 0;
    final keeper = PouchLoginKeeper(
      events: const Stream.empty(),
      readSession: () async => null,
      login: ({required hostPeerId, required pouchId, String? credential}) =>
          throw UnimplementedError(),
      persist: (_) async {},
      install: (_) async {},
      forgetSession: () async {},
      clearChannel: () {},
      openChooser: () => opened += 1,
    );

    OfflineEntry.active.value = true;
    keeper.requestSignIn();
    expect(OfflineEntry.active.value, isFalse);
    expect(opened, 1);

    OfflineEntry.active.value = true;
    keeper.clearPasswordRequired();
    expect(OfflineEntry.active.value, isFalse);
  });
}

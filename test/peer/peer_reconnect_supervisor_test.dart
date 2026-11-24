import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/paired_peer.dart';
import 'package:shepaw/peer/services/peer_connection.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/services/app_lifecycle_service.dart';

/// Android 息屏回来后「主机离线、点重试也没用、只有重启 App 能恢复」的回归用例。
///
/// 根因是重连链会永久停摆：resumeAll 清掉全部定时器后只押在一次拨号上，
/// 那次拨号卡住时 _connecting 永不复位，之后所有重连守卫都被短路。
/// 第二轮评审又指出兜底本身不能依赖读库、不能复用代次、不能把超时
/// 弃跑的握手留在新连接上，这些场景都在下面有对应用例。
void main() {
  final mgr = PeerConnectionManager.instance;

  PairedPeer peer(String id) => PairedPeer(
        id: id,
        deviceName: 'host-$id',
        deviceId: id,
        publicKey: Uint8List.fromList(List<int>.filled(32, 1)),
        fingerprint: 'fp-$id',
        pairedAt: DateTime.now().millisecondsSinceEpoch,
      );

  setUp(() async {
    await mgr.stop();
    mgr.debugSetRunning(true);
    mgr.debugSupervisorPeers = [peer('peer-1')];
    mgr.debugResumePeers = [peer('peer-1')];
    mgr.debugDoConnectOverride = (peer) async {};
  });

  tearDown(() async {
    mgr.debugSupervisorPeers = null;
    mgr.debugResumePeers = null;
    mgr.debugDoConnectOverride = null;
    await mgr.stop();
  });

  test('看门狗复位卡死的拨号尝试并真的重新发起连接', () async {
    final attempts = <String>[];
    mgr.debugDoConnectOverride = (p) async => attempts.add(p.id);
    mgr.debugMarkStuckAttempt(
      'peer-1',
      DateTime.now().subtract(const Duration(minutes: 2)),
    );
    expect(mgr.debugIsConnecting('peer-1'), isTrue);

    // 巡检是纯同步的：不能在这里 await 任何读库 / 平台通道。
    mgr.debugRunReconnectSupervisor();

    expect(mgr.debugIsConnecting('peer-1'), isFalse,
        reason: '卡死的 _connecting 必须被放开，否则后续重连全被守卫挡回');
    expect(mgr.debugHasReconnectTimer('peer-1'), isTrue,
        reason: '复位后必须补一条重连链');
    // 保底重连链（走既有退避）触发后要真的拨号，而不只是留个标记。
    await Future<void>.delayed(const Duration(milliseconds: 2300));
    expect(attempts, contains('peer-1'));
  });

  test('刚开始的拨号不会被看门狗误判为卡死', () async {
    mgr.debugMarkStuckAttempt('peer-1', DateTime.now());

    mgr.debugRunReconnectSupervisor();

    expect(mgr.debugIsConnecting('peer-1'), isTrue);
  });

  test('重连 Timer 触发后从表里移除，不再被当成仍在排队', () async {
    mgr.debugScheduleReconnect(peer('peer-1'), delay: Duration.zero);
    expect(mgr.debugHasReconnectTimer('peer-1'), isTrue);

    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(mgr.debugHasReconnectTimer('peer-1'), isFalse,
        reason: '已 fire 的 Timer 留在 map 里会让 _ensureReconnectScheduled 误判');
  });

  test('hidden 也算进入后台，回前台才会恢复登录与重连', () {
    expect(AppLifecycleService.startsBackground(AppLifecycleState.hidden),
        isTrue);
    expect(AppLifecycleService.startsBackground(AppLifecycleState.paused),
        isTrue);
    expect(AppLifecycleService.startsBackground(AppLifecycleState.inactive),
        isTrue);
    expect(AppLifecycleService.startsBackground(AppLifecycleState.resumed),
        isFalse);
  });

  test('读库查不到的幽灵记账也能复位，且不阻塞正常 peer 补链', () async {
    // 旧实现先 await _storage.getPeerById(peerId)：查不到就跳过复位，
    // 挂起则整个巡检停住，连第二步「给所有离线设备补链」都走不到。
    mgr.debugMarkStuckAttempt(
      'ghost',
      DateTime.now().subtract(const Duration(minutes: 2)),
    );
    expect(mgr.debugIsConnecting('ghost'), isTrue);

    mgr.debugRunReconnectSupervisor();

    expect(mgr.debugIsConnecting('ghost'), isFalse,
        reason: '复位只看内存记账，不能依赖数据库查得到这个 peer');
    expect(mgr.debugHasPendingAttempt('ghost'), isFalse);
    expect(mgr.debugHasReconnectTimer('peer-1'), isTrue,
        reason: '幽灵记账不能挡住其他 peer 的补链');
  });

  test('stop→start 后旧拨号的 finally 不会误清新拨号状态', () async {
    mgr.debugMarkStuckAttempt(
      'peer-1',
      DateTime.now().subtract(const Duration(minutes: 2)),
    );
    final oldGen = mgr.debugConnectingGen('peer-1');

    await mgr.stop();
    expect(mgr.debugConnectGen, greaterThanOrEqualTo(oldGen),
        reason: '全局代次计数不能被 stop 清零');
    mgr.debugSetRunning(true);
    mgr.debugMarkStuckAttempt('peer-1', DateTime.now());
    final newGen = mgr.debugConnectingGen('peer-1');
    expect(newGen, isNot(oldGen), reason: '重启后的拨号必须拿到不同代次');

    mgr.debugFinishConnectAttempt('peer-1', oldGen);
    expect(mgr.debugIsConnecting('peer-1'), isTrue,
        reason: '旧 gen 结束时不能清掉新尝试的 _connecting');
  });

  test('disconnectPeer 作废在途拨号，不再留下 phantom 重试', () async {
    mgr.debugMarkStuckAttempt(
      'peer-1',
      DateTime.now().subtract(const Duration(minutes: 2)),
    );

    await mgr.disconnectPeer('peer-1');

    expect(mgr.debugIsConnecting('peer-1'), isFalse);
    expect(mgr.debugHasPendingAttempt('peer-1'), isFalse);
    expect(mgr.debugHasReconnectTimer('peer-1'), isFalse);
  });

  test('长时间后台回前台立即复位卡死拨号，不等下一轮巡检', () async {
    mgr.debugMarkStuckAttempt(
      'peer-1',
      DateTime.now().subtract(const Duration(minutes: 5)),
    );

    await mgr.resumeAll(
      backgroundedFor: const Duration(minutes: 5),
      fromForeground: true,
    );

    expect(mgr.debugIsConnecting('peer-1'), isFalse);
    expect(mgr.debugHasReconnectTimer('peer-1'), isTrue);
  });

  test('切网 resumeAll 不掐断刚开始的合法拨号', () async {
    // network_monitor_service 传的是合成的 1 分钟 backgroundedFor；
    // 6s 前的进展仍在合法的 8s 平台通道读取窗口内。
    mgr.debugMarkStuckAttempt(
      'peer-1',
      DateTime.now().subtract(const Duration(seconds: 6)),
    );

    await mgr.resumeAll(backgroundedFor: const Duration(minutes: 1));

    expect(mgr.debugIsConnecting('peer-1'), isTrue,
        reason: '切网不能走前台快速复位，否则每次网络抖动都把在途拨号掐掉');
  });

  test('切网不清 4403 标记，只有真正回前台才清', () async {
    mgr.debugMarkKeyMismatch('peer-1');

    await mgr.resumeAll(backgroundedFor: const Duration(minutes: 1));
    expect(mgr.debugIsKeyMismatch('peer-1'), isTrue,
        reason: '每次 Wi-Fi 抖动都向密钥失配主机拨一次会刷爆主机 decrypt 日志');

    await mgr.resumeAll(
      backgroundedFor: const Duration(minutes: 1),
      fromForeground: true,
    );
    expect(mgr.debugIsKeyMismatch('peer-1'), isFalse);
  });

  test('已删除配对不会再被补链或重拨', () async {
    mgr.debugSupervisorPeers = [peer('peer-2')]; // peer-1 已删

    mgr.debugScheduleReconnect(peer('peer-1'), delay: Duration.zero);
    mgr.debugRunReconnectSupervisor();

    expect(mgr.debugHasReconnectTimer('peer-1'), isFalse);
  });

  test('已关闭的 conn 上 connectViaWebSocket 抛错，不会被误判为连上', () async {
    final conn = PeerConnection(peer: peer('peer-1'));
    await conn.close();

    await expectLater(
      conn.connectViaWebSocket('ws://127.0.0.1:1/peer/ws'),
      throwsA(isA<StateError>()),
    );
  });
}

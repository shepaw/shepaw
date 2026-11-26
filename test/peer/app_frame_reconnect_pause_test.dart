import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/paired_peer.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';

/// app 帧 echo 调试页独占连接时，manager 不能再给它排后台重连 / 开第二条连接。
/// 只走 debug* 测试缝，不起真实 socket、不读 SQLite。
void main() {
  final mgr = PeerConnectionManager.instance;

  PairedPeer peer() => PairedPeer(
        id: 'host-1',
        deviceName: '测试主机',
        deviceId: 'dev-1',
        publicKey: Uint8List.fromList(List<int>.filled(32, 1)),
        fingerprint: 'fp-1',
        pairedAt: DateTime.now().millisecondsSinceEpoch,
        nodeRole: NodeRole.host,
      );

  late List<String> attempts;

  setUp(() async {
    await mgr.stop();
    attempts = <String>[];
    mgr.debugSetRunning(true);
    mgr.debugSupervisorPeers = [peer()];
    mgr.debugResumePeers = [peer()];
    mgr.debugDoConnectOverride = (p) async => attempts.add(p.id);
  });

  tearDown(() async {
    mgr.debugSupervisorPeers = null;
    mgr.debugResumePeers = null;
    mgr.debugDoConnectOverride = null;
    await mgr.stop();
  });

  test('pause 取消已排的重连链，之后所有排重连路径都不生效', () async {
    mgr.debugScheduleReconnect(peer(), delay: const Duration(seconds: 5));
    expect(mgr.debugHasReconnectTimer('host-1'), isTrue);

    mgr.pauseAutoReconnect('host-1');

    expect(mgr.debugIsAutoReconnectPaused('host-1'), isTrue);
    expect(mgr.debugHasReconnectTimer('host-1'), isFalse,
        reason: '已排队的重连定时器必须被取消并移除');
    mgr.debugScheduleReconnect(peer(), delay: Duration.zero);
    expect(mgr.debugHasReconnectTimer('host-1'), isFalse);
    mgr.debugRunReconnectSupervisor();
    expect(mgr.debugHasReconnectTimer('host-1'), isFalse,
        reason: '看门狗巡检也不能给暂停中的 peer 补链');
    expect(attempts, isEmpty);
  });

  test('暂停期间 resumeAll / 主动拨号都不会开第二条连接', () async {
    mgr.pauseAutoReconnect('host-1');

    await mgr.resumeAll();
    Object? caught;
    try {
      await mgr.connectToPeer(peer(), ignoreTieBreak: true);
    } catch (e) {
      caught = e;
    }

    expect(caught, isNotNull, reason: '暂停期间拨号被挡掉，connectToPeer 会报未连上');
    expect(attempts, isEmpty);
    expect(mgr.debugIsAutoReconnectPaused('host-1'), isTrue);
  });

  test('resume 解除暂停并主动拨一次恢复主连接', () async {
    mgr.pauseAutoReconnect('host-1');
    expect(mgr.debugIsAutoReconnectPaused('host-1'), isTrue);

    await mgr.resumeAutoReconnect('host-1', peer());

    expect(mgr.debugIsAutoReconnectPaused('host-1'), isFalse);
    expect(attempts, ['host-1'], reason: '未在连接态就要恢复一次主连接');
    // 恢复后看门狗又能正常补链了。
    mgr.debugRunReconnectSupervisor();
    expect(mgr.debugHasReconnectTimer('host-1'), isTrue);
  });

  test('stop 清空暂停集合，恢复默认行为', () async {
    mgr.pauseAutoReconnect('host-1');
    await mgr.stop();
    expect(mgr.debugIsAutoReconnectPaused('host-1'), isFalse);

    mgr.debugSetRunning(true);
    mgr.debugRunReconnectSupervisor();
    expect(mgr.debugHasReconnectTimer('host-1'), isTrue,
        reason: '没有显式暂停时默认重连行为完全不变');
  });
}

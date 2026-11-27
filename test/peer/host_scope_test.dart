import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/paired_peer.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';

void main() {
  final manager = PeerConnectionManager.instance;

  tearDown(() async {
    manager.debugSupervisorPeers = null;
    manager.debugDoConnectOverride = null;
    manager.debugResetHostScope();
    await manager.stop();
  });

  PairedPeer makePeer(String id) => PairedPeer(
        id: id,
        deviceName: id,
        deviceId: 'dev-$id',
        publicKey: Uint8List.fromList(List<int>.filled(32, id.hashCode & 0xff)),
        fingerprint: 'fp-$id',
        pairedAt: 1,
      );

  test('还没限定主机时，业务帧都收下', () {
    expect(manager.acceptsBusinessFrom('host-a'), isTrue);
    expect(manager.acceptsBusinessFrom('host-b'), isTrue);
  });

  test('限定到一台主机后，只收它的业务帧', () async {
    await manager.setActiveHostPeerId('host-b');
    expect(manager.acceptsBusinessFrom('host-b'), isTrue);
    expect(manager.acceptsBusinessFrom('host-a'), isFalse);

    await manager.setActiveHostPeerId(null);
    expect(manager.acceptsBusinessFrom('host-b'), isFalse);
  });

  test('切到新主机时中止旧主机的在途拨号并取消重连定时器', () async {
    final peerA = makePeer('host-a');
    final peerB = makePeer('host-b');
    manager.debugSetRunning(true);
    manager.debugSupervisorPeers = [peerA, peerB];
    manager.debugDoConnectOverride = (_) async {};

    manager.debugScheduleReconnect(peerA, delay: const Duration(seconds: 30));
    manager.debugMarkStuckAttempt('host-a', DateTime.now());
    expect(manager.debugHasReconnectTimer('host-a'), isTrue);
    expect(manager.debugIsConnecting('host-a'), isTrue);

    await manager.setActiveHostPeerId('host-b');

    expect(manager.debugHasReconnectTimer('host-a'), isFalse);
    expect(manager.debugIsConnecting('host-a'), isFalse);
    // 看门狗巡检也不会再给 host-a 排重连。
    manager.debugRunReconnectSupervisor();
    expect(manager.debugHasReconnectTimer('host-a'), isFalse);
  });
}

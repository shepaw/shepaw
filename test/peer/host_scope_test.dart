import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';

void main() {
  final manager = PeerConnectionManager.instance;

  tearDown(manager.debugResetHostScope);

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
}

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/screens/agent_source_badge.dart';

void main() {
  test('工作节点离线时为 true，其余为 false', () {
    expect(
      agentNodeOffline(const {
        'source_peer_id': 'host',
        'node_id': 'fc57',
        'node_name': 'gpu-box',
        'online': false,
      }),
      isTrue,
    );
    expect(agentNodeOffline(const {'source_peer_id': 'host'}), isFalse);
  });
}

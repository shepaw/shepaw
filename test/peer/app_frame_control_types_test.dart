import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/app_frames.dart';
import 'package:shepaw/peer/services/peer_connection.dart';

void main() {
  test('app 帧族四个 type 都进 _controlTypes 白名单', () {
    for (final type in AppFrameType.values) {
      expect(
        PeerConnection.isControlFrameType(type.wireName),
        isTrue,
        reason: '${type.wireName} 不在名单里会被静默丢掉，请求方只能等超时',
      );
    }
  });

  test('相似但不在契约里的 type 不会被误收', () {
    expect(PeerConnection.isControlFrameType('app_req'), isFalse);
    expect(PeerConnection.isControlFrameType('app.result'), isFalse);
    expect(PeerConnection.isControlFrameType('APP'), isFalse);
    expect(PeerConnection.isControlFrameType(null), isFalse);
    expect(PeerConnection.isControlFrameType('agent_chat'), isTrue);
  });
}

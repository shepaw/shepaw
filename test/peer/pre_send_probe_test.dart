import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/paired_peer.dart';
import 'package:shepaw/peer/services/peer_connection.dart';

/// 发前探活的回归用例：每个调用方必须各自持有自己的探测窗口，
/// 晚加入者不能被先加入者的绝对截止线截断。
void main() {
  PairedPeer peer(String id) => PairedPeer(
        id: id,
        deviceName: 'host-$id',
        deviceId: id,
        publicKey: Uint8List.fromList(List<int>.filled(32, 1)),
        fingerprint: 'fp-$id',
        pairedAt: DateTime.now().millisecondsSinceEpoch,
      );

  group('probeLiveness 独立超时', () {
    test('每个调用方各自持有自己的截止时间', () async {
      final conn = PeerConnection(peer: peer('probe-1'));
      conn.debugSetConnectedForProbe();
      conn.debugHeartbeatOverride = () async {};

      final short =
          conn.probeLiveness(timeout: const Duration(milliseconds: 300));
      final long =
          conn.probeLiveness(timeout: const Duration(milliseconds: 1500));

      expect(await short, isFalse, reason: '短预算到点就该判死');
      var longDone = false;
      unawaited(long.then((_) => longDone = true));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(
        longDone,
        isFalse,
        reason: '短预算超时不能把长调用方的探测一起结束（旧单飞实现的 bug）',
      );

      // 模拟对端 pong：长调用方应当拿到 true，而不是被短超时连坐。
      conn.debugNoteInbound();
      expect(await long, isTrue);
      await conn.close();
    });

    test('晚加入的调用方拿到完整探测窗口', () async {
      final conn = PeerConnection(peer: peer('probe-late'));
      conn.debugSetConnectedForProbe();
      conn.debugHeartbeatOverride = () async {};

      final first =
          conn.probeLiveness(timeout: const Duration(milliseconds: 500));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final late =
          conn.probeLiveness(timeout: const Duration(milliseconds: 1200));
      // 等 first 的 500ms 截止过去，再让 pong 到达；留 300ms 余量防抖。
      await Future<void>.delayed(const Duration(milliseconds: 500));
      conn.debugNoteInbound();

      expect(await first, isFalse);
      expect(
        await late,
        isTrue,
        reason: 't=200 加入的探测应活到 t=1400，不能被 t=500 的共享截止截断',
      );
      await conn.close();
    });

    test('连接未建立时立即返回 false', () async {
      final conn = PeerConnection(peer: peer('probe-2'));
      conn.debugHeartbeatOverride = () async {};
      expect(await conn.probeLiveness(), isFalse);
      await conn.close();
    });
  });
}

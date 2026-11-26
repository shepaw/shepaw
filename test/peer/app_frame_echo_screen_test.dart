import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/paired_peer.dart';
import 'package:shepaw/peer/screens/app_frame_echo_screen.dart';

PairedPeer _peer() => PairedPeer(
      id: 'host-1',
      deviceName: '测试主机',
      deviceId: 'dev-1',
      publicKey: Uint8List(32),
      fingerprint: 'fp',
      pairedAt: 0,
      localEndpoint: 'ws://192.168.1.2:18793/peer/ws',
      channelEndpoint: 'wss://channel.example/proxy/c1/peer/ws',
    );

void main() {
  testWidgets('调试入口给出局域网 / 经中继两条链路和 200 次默认量程',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AppFrameEchoScreen(peersLoader: () async => [_peer()]),
    ));
    await tester.pumpAndSettle();

    expect(find.text('App 帧 echo 延迟（调试）'), findsOneWidget);
    expect(find.text('局域网 200 次'), findsOneWidget);
    expect(find.text('经中继 200 次'), findsOneWidget);
    expect(find.textContaining('p95 预算 < 300 ms'), findsOneWidget);
    expect(find.textContaining('p95 预算 < 800 ms'), findsOneWidget);
    expect(find.text('ws://192.168.1.2:18793/peer/ws'), findsOneWidget);
    expect(find.text('wss://channel.example/proxy/c1/peer/ws'), findsOneWidget);
  });

  testWidgets('没有配对主机时给出提示而不是空页', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AppFrameEchoScreen(
        peersLoader: () async => [],
        count: 3,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('没有已配对的主机'), findsOneWidget);
    expect(find.text('局域网 3 次'), findsOneWidget);
  });
}

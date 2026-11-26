import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/app_frames.dart';
import 'package:shepaw/peer/models/paired_peer.dart';
import 'package:shepaw/peer/screens/app_frame_echo_screen.dart';
import 'package:shepaw/peer/services/app_frame_echo_probe.dart';
import 'package:shepaw/peer/services/peer_connection.dart';
import 'package:shepaw/storage/pouch_login.dart';
import 'package:shepaw/storage/pouch_session.dart';

PairedPeer _peer({
  String? channelEndpoint = 'wss://channel.example/proxy/c1/peer/ws',
}) =>
    PairedPeer(
      id: 'host-1',
      deviceName: '测试主机',
      deviceId: 'dev-1',
      publicKey: Uint8List(32),
      fingerprint: 'fp',
      pairedAt: 0,
      localEndpoint: 'ws://192.168.1.2:18793/peer/ws',
      channelEndpoint: channelEndpoint,
      nodeRole: NodeRole.host,
    );

PouchSession _session(String hostPeerId) => PouchSession(
      hubUrl: 'ws://127.0.0.1:18793/peer/ws',
      pouchId: 'pouch-a',
      pouchName: '书房',
      hostPeerId: hostPeerId,
      token: 'login-token',
      sessionId: 'sid-1',
      expiresAtMs: DateTime.now().millisecondsSinceEpoch + 600000,
    );

/// 不碰真实 socket 的 PeerConnection：只覆盖调试页用到的四个成员。
class _FakeConnection extends PeerConnection {
  _FakeConnection(
    PairedPeer peer, {
    this.autoReply = true,
    this.failAt = -1,
    this.connectGate,
  }) : super(peer: peer);

  final bool autoReply;
  final int failAt;
  final Completer<void>? connectGate;
  final _control = StreamController<Map<String, dynamic>>.broadcast();
  final sent = <Map<String, dynamic>>[];
  final endpoints = <String>[];
  int closeCount = 0;

  @override
  Stream<Map<String, dynamic>> get control => _control.stream;

  @override
  Future<void> connectViaWebSocket(
    String endpoint, {
    Duration timeout = const Duration(seconds: 10),
    Duration handshakeTimeout = const Duration(seconds: 15),
  }) async {
    endpoints.add(endpoint);
    final gate = connectGate;
    if (gate != null) await gate.future;
  }

  @override
  Future<void> sendControl(Map<String, dynamic> json) async {
    sent.add(json);
    if (!autoReply) return;
    final id = json['request_id'] as String;
    if (sent.length - 1 == failAt) {
      _control.add(buildAppErrorFrame(
        requestId: id,
        op: kAppEchoOp,
        code: kAppErrorInputInvalid,
        message: 'bad frame',
      ));
      return;
    }
    _control.add(buildAppResultFrame(
      requestId: id,
      op: kAppEchoOp,
      result: {'payload': json['payload']},
    ));
  }

  @override
  Future<void> close() async {
    closeCount++;
    if (!_control.isClosed) await _control.close();
  }
}

/// 报告卡在 ListView 底部，默认 800x600 测试视口不会构建它。
void _useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// 假探针：报告由用例给定；onFrame 用于「停止」用例真的发帧并让
/// cancel() 收口，避免「不再继续发帧」成为恒真断言。
class _FakeProbe extends AppFrameEchoProbe {
  _FakeProbe({required this.report, this.onFrame})
      : super(
          send: (_) async => true,
          control: const Stream<Map<String, dynamic>>.empty(),
        );

  final AppEchoReport report;
  /// 停止用例用它真的发帧，避免「不再继续发帧」成为恒真断言。
  final Future<bool> Function(Map<String, dynamic>)? onFrame;
  bool cancelCalled = false;
  int sentCount = 0;

  @override
  Future<AppEchoReport> run({
    required AppEchoRoute route,
    int count = 200,
    Object? Function(int index)? payloadFor,
  }) async {
    final sendFrame = onFrame;
    if (sendFrame != null) {
      // 逐帧发，直到 cancel() 置位；每帧之间让出 microtask，
      // 保证 widget 的 tap 能落在循环中间。
      while (!cancelCalled) {
        sentCount++;
        await sendFrame(buildAppEchoRequest(
          requestId: 'stop-$sentCount',
          payload: {'seq': sentCount},
        ));
        await Future<void>.delayed(Duration.zero);
      }
    }
    return report;
  }

  @override
  void cancel() {
    cancelCalled = true;
  }
}

/// pumpAndSettle 不会等探针的异步链收口，按帧推进直到报告卡出现。
Future<void> _waitForReport(WidgetTester tester) async {
  for (var i = 0; i < 100; i++) {
    await tester.pump(const Duration(milliseconds: 5));
    if (find.text('复制结果').evaluate().isNotEmpty) return;
  }
  fail('报告卡没有出现（探针未在预期时间内收口）');
}

void main() {
  setUp(() {
    PouchChannel.clear();
  });

  tearDown(() {
    PouchChannel.clear();
  });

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
    expect(find.textContaining('测量期间与该主机的主连接会暂时中断'),
        findsOneWidget);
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

  testWidgets('公网 ws:// 中继端点归一化成 wss://', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AppFrameEchoScreen(
        peersLoader: () async => [
          _peer(channelEndpoint: 'ws://channel.example/proxy/c1/peer/ws'),
        ],
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('wss://channel.example/proxy/c1/peer/ws'), findsOneWidget);
  });

  testWidgets('没有中继链路时给出明确说明，不空跑', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AppFrameEchoScreen(
        peersLoader: () async => [_peer(channelEndpoint: null)],
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('本机 CLI 没有中继链路'), findsOneWidget);
  });

  testWidgets('未登录袋子时不开跑，也不创建连接', (tester) async {
    final connections = <_FakeConnection>[];
    var paused = 0;
    var resumed = 0;
    await tester.pumpWidget(MaterialApp(
      home: AppFrameEchoScreen(
        peersLoader: () async => [_peer()],
        count: 3,
        connectionFactory: (peer) {
          final conn = _FakeConnection(peer);
          connections.add(conn);
          return conn;
        },
        pauseReconnect: (_) => paused++,
        resumeReconnect: (_, __) async => resumed++,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('局域网 3 次'));
    await tester.pumpAndSettle();

    expect(find.text('请先登录袋子再测量'), findsOneWidget);
    expect(connections, isEmpty, reason: '没登录就连连接都不该开');
    expect(paused, 0);
    expect(resumed, 0);
  });

  testWidgets('登录会话与所选主机不一致时不开跑', (tester) async {
    PouchChannel.install(_session('another-host'));
    final connections = <_FakeConnection>[];
    await tester.pumpWidget(MaterialApp(
      home: AppFrameEchoScreen(
        peersLoader: () async => [_peer()],
        count: 3,
        connectionFactory: (peer) {
          final conn = _FakeConnection(peer);
          connections.add(conn);
          return conn;
        },
        pauseReconnect: (_) {},
        resumeReconnect: (_, __) async {},
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('局域网 3 次'));
    await tester.pumpAndSettle();

    expect(find.textContaining('登录会话与所选主机不一致'), findsOneWidget);
    expect(connections, isEmpty);
  });

  testWidgets('complete=false 时即使 p95 很低也显示未达标', (tester) async {
    _useTallViewport(tester);
    PouchChannel.install(_session('host-1'));
    final conn = _FakeConnection(_peer(), failAt: 1);
    final incomplete = AppEchoReport(
      route: AppEchoRoute.lan,
      count: 4,
      samplesMs: const [1.0, 2.0, 3.0],
      failures: 1,
      errors: const ['timeout'],
    );
    await tester.pumpWidget(MaterialApp(
      home: AppFrameEchoScreen(
        peersLoader: () async => [_peer()],
        count: 4,
        connectionFactory: (peer) => conn,
        probeFactory: (_, __) => _FakeProbe(report: incomplete),
        pauseReconnect: (_) {},
        resumeReconnect: (_, __) async {},
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('局域网 4 次'));
    await _waitForReport(tester);

    expect(incomplete.p95, lessThan(300));
    expect(incomplete.complete, isFalse);
    expect(find.text('未达标'), findsOneWidget);
    expect(find.text('达标'), findsNothing);
    expect(find.textContaining('n=3/4'), findsOneWidget);
    expect(find.text('复制结果'), findsOneWidget);
    expect(find.byIcon(Icons.warning), findsWidgets);
    expect(conn.closeCount, greaterThanOrEqualTo(1));
  });

  testWidgets('整轮跑满且零失败才显示达标，pause/resume 成对调用',
      (tester) async {
    _useTallViewport(tester);
    PouchChannel.install(_session('host-1'));
    final conn = _FakeConnection(_peer());
    final complete = AppEchoReport(
      route: AppEchoRoute.lan,
      count: 3,
      samplesMs: const [1.0, 2.0, 3.0],
      failures: 0,
      errors: const [],
    );
    var paused = 0;
    var resumed = 0;
    await tester.pumpWidget(MaterialApp(
      home: AppFrameEchoScreen(
        peersLoader: () async => [_peer()],
        count: 3,
        connectionFactory: (peer) => conn,
        probeFactory: (_, __) => _FakeProbe(report: complete),
        pauseReconnect: (_) => paused++,
        resumeReconnect: (_, __) async => resumed++,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('局域网 3 次'));
    await _waitForReport(tester);

    expect(find.text('达标'), findsOneWidget);
    expect(find.textContaining('n=3/3'), findsOneWidget);
    expect(paused, 1);
    expect(resumed, 1);
    expect(conn.endpoints, ['ws://192.168.1.2:18793/peer/ws']);
  });

  testWidgets('dispose 后 setState 不抛，连接被关掉', (tester) async {
    PouchChannel.install(_session('host-1'));
    final gate = Completer<void>();
    final conn = _FakeConnection(_peer(), connectGate: gate);
    var paused = 0;
    var resumed = 0;
    await tester.pumpWidget(MaterialApp(
      home: AppFrameEchoScreen(
        peersLoader: () async => [_peer()],
        count: 3,
        connectionFactory: (peer) => conn,
        pauseReconnect: (_) => paused++,
        resumeReconnect: (_, __) async => resumed++,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('局域网 3 次'));
    await tester.pump();
    expect(find.text('停止'), findsOneWidget);

    // 页面销毁时连接还在握手：之后的 await/setState 都不能抛。
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    gate.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(conn.closeCount, greaterThanOrEqualTo(1));
    expect(paused, 1);
    expect(resumed, 1);
  });

  testWidgets('点停止会取消本轮，不再继续发帧', (tester) async {
    _useTallViewport(tester);
    PouchChannel.install(_session('host-1'));
    // 真调 send()，cancel() 之前会持续发帧；停止后必须停在当前在途那一帧。
    final conn = _FakeConnection(_peer(), autoReply: false);
    late _FakeProbe probe;
    await tester.pumpWidget(MaterialApp(
      home: AppFrameEchoScreen(
        peersLoader: () async => [_peer()],
        count: 200,
        connectionFactory: (peer) => conn,
        probeFactory: (send, _) {
          probe = _FakeProbe(
            report: AppEchoReport(
              route: AppEchoRoute.lan,
              count: 200,
              samplesMs: const [],
              failures: 1,
              errors: const ['control_closed'],
              abortReason: 'control_closed',
            ),
            onFrame: send,
          );
          return probe;
        },
        pauseReconnect: (_) {},
        resumeReconnect: (_, __) async {},
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('局域网 200 次'));
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(find.text('停止'), findsOneWidget);
    expect(conn.sent.length, greaterThan(0),
        reason: '探针必须真的在发帧，否则停止断言是恒真断言');
    final beforeStop = conn.sent.length;
    await tester.tap(find.text('停止'));
    await _waitForReport(tester);

    expect(tester.takeException(), isNull);
    expect(probe.cancelCalled, isTrue, reason: '停止必须调用 probe.cancel()');
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 5));
    }
    expect(conn.sent.length, lessThan(beforeStop + 3),
        reason: '停止后最多再完成当前在途的一次发送，不再开新的一轮');
    expect(find.text('未达标'), findsOneWidget);
  });
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/app_frames.dart';
import 'package:shepaw/peer/services/app_frame_echo_probe.dart';

/// 假主机：可调延迟 / 出错 / 不回包 / 注入控制帧 / 注入畸形回包 / 关流。
class _FakeHost {
  _FakeHost({
    this.reply = true,
    this.error = false,
    this.controlType,
    this.controlFrame,
    this.replyBuilder,
  });

  final bool reply;
  final bool error;
  final String? controlType;
  final Map<String, dynamic>? controlFrame;
  final Map<String, dynamic> Function(Map<String, dynamic> frame)? replyBuilder;
  final controller = StreamController<Map<String, dynamic>>.broadcast();
  final sent = <Map<String, dynamic>>[];

  Future<bool> send(Map<String, dynamic> frame) async {
    sent.add(frame);
    if (!reply) return true;
    final id = frame['request_id'] as String;
    final Map<String, dynamic> response;
    if (controlType != null || controlFrame != null) {
      response = controlFrame ?? <String, dynamic>{'type': controlType};
    } else if (replyBuilder != null) {
      response = replyBuilder!(frame);
    } else if (error) {
      response = buildAppErrorFrame(
        requestId: id,
        op: kAppEchoOp,
        code: kAppErrorPayloadTooLarge,
        message: 'too big',
      );
    } else {
      response = buildAppResultFrame(
        requestId: id,
        op: kAppEchoOp,
        result: {'payload': frame['payload']},
      );
    }
    // 模拟异步收发：主机回包不会和发送在同一个 microtask。
    Future.microtask(() {
      if (!controller.isClosed) controller.add(response);
    });
    return true;
  }

  void emitControl(String type) {
    if (!controller.isClosed) controller.add(<String, dynamic>{'type': type});
  }

  void emitStreamError(Object error) {
    if (!controller.isClosed) controller.addError(error);
  }

  Future<void> close() => controller.close();
}

/// 等到假主机收到第一帧再注入故障，避免抢在 listen 之前发。
Future<void> _waitForFirstSend(_FakeHost host) async {
  for (var i = 0; i < 200 && host.sent.isEmpty; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  expect(host.sent, isNotEmpty, reason: '探针没有发出第一帧');
}

void main() {
  test('200 次串行 echo：帧形态正确，p50/p95/p99 有样本', () async {
    final host = _FakeHost();
    final probe = AppFrameEchoProbe(
      send: host.send,
      control: host.controller.stream,
      timeout: const Duration(seconds: 1),
    );
    final report = await probe.run(
      route: AppEchoRoute.lan,
      count: 200,
      payloadFor: (index) => {'seq': index, 'text': '你好'},
    );

    expect(host.sent.length, 200);
    expect(report.samplesMs.length, 200);
    expect(report.failures, 0, reason: report.errors.join('\n'));
    expect(report.errors, isEmpty);
    expect(report.complete, isTrue);
    expect(report.hasSamples, isTrue);
    expect(report.p95, greaterThanOrEqualTo(report.p50));
    expect(report.p99, greaterThanOrEqualTo(report.p95));
    expect(report.maxMs, greaterThanOrEqualTo(report.p99));
    for (final frame in host.sent) {
      expect(frame['type'], 'app');
      expect(frame['op'], kAppEchoOp);
      expect(validateAppRequest(frame), isNull);
    }
    // 每次 request_id 都不一样（runId 含时间戳 + 单调计数），避免跨调用串号。
    expect(
      host.sent.map((f) => f['request_id']).toSet().length,
      200,
    );
    expect(report.toJson()['route'], 'lan');
    expect(report.toJson()['samples'], 200);
    expect(report.toJson()['complete'], isTrue);
    expect(report.summary(), contains('n=200/200'));
    expect(jsonEncode(report.toJson()), isNotEmpty);
    await host.close();
  });

  test('连续两次运行的 requestId 前缀不串号', () async {
    final host = _FakeHost();
    final probe = AppFrameEchoProbe(
      send: host.send,
      control: host.controller.stream,
      timeout: const Duration(seconds: 1),
    );
    await probe.run(route: AppEchoRoute.lan, count: 4);
    await probe.run(route: AppEchoRoute.lan, count: 4);
    expect(host.sent.length, 8);
    expect(host.sent.map((f) => f['request_id']).toSet().length, 8);
    await host.close();
  });

  test('主机回 app_error 分类为 app_error:<code>，不污染样本', () async {
    final host = _FakeHost(error: true);
    final probe = AppFrameEchoProbe(
      send: host.send,
      control: host.controller.stream,
      timeout: const Duration(seconds: 1),
      consecutiveFailureLimit: 10,
    );
    final report = await probe.run(route: AppEchoRoute.relay, count: 5);
    expect(report.samplesMs, isEmpty);
    expect(report.failures, 5);
    expect(report.errors, List.filled(5, 'app_error:E_PAYLOAD_TOO_LARGE'));
    expect(report.hasSamples, isFalse);
    expect(report.complete, isFalse);
    expect(report.summary(), contains('n=0/5'));
    expect(report.summary(), contains('失败 5'));
    await host.close();
  });

  test('没有回包时按 timeout 分类，不会卡住整轮', () async {
    final host = _FakeHost(reply: false);
    final probe = AppFrameEchoProbe(
      send: host.send,
      control: host.controller.stream,
      timeout: const Duration(milliseconds: 20),
    );
    final report = await probe.run(route: AppEchoRoute.lan, count: 3);
    expect(report.failures, 3);
    expect(report.samplesMs, isEmpty);
    expect(report.errors, List.filled(3, 'timeout'));
    await host.close();
  });

  test('发送失败 / 发送抛异常都分类为 send_failed', () async {
    final controller = StreamController<Map<String, dynamic>>.broadcast();
    final probe = AppFrameEchoProbe(
      send: (_) async => false,
      control: controller.stream,
      timeout: const Duration(milliseconds: 20),
      consecutiveFailureLimit: 5,
    );
    final report = await probe.run(route: AppEchoRoute.lan, count: 2);
    expect(report.failures, 2);
    expect(report.errors, ['send_failed', 'send_failed']);

    final throwing = AppFrameEchoProbe(
      send: (_) async => throw StateError('socket gone'),
      control: controller.stream,
      timeout: const Duration(milliseconds: 20),
      consecutiveFailureLimit: 5,
    );
    final thrownReport = await throwing.run(route: AppEchoRoute.lan, count: 2);
    expect(thrownReport.errors, ['send_failed', 'send_failed']);
    await controller.close();
  });

  test('畸形回包 / 回包 op 不符 / echo 内容不符分别分类', () async {
    final missingResult = _FakeHost(
      replyBuilder: (frame) => <String, dynamic>{
        'type': 'app_result',
        'request_id': frame['request_id'],
        'op': kAppEchoOp,
      },
    );
    var probe = AppFrameEchoProbe(
      send: missingResult.send,
      control: missingResult.controller.stream,
      timeout: const Duration(milliseconds: 100),
      consecutiveFailureLimit: 5,
    );
    var report = await probe.run(route: AppEchoRoute.lan, count: 1);
    expect(report.errors, ['invalid_frame']);
    await missingResult.close();

    // 同 request_id 但 op 不对：能配对上，回包内容不是 echo 的 app_result。
    final wrongOp = _FakeHost(
      replyBuilder: (frame) => buildAppResultFrame(
        requestId: frame['request_id'] as String,
        op: 'other',
        result: {'payload': frame['payload']},
      ),
    );
    probe = AppFrameEchoProbe(
      send: wrongOp.send,
      control: wrongOp.controller.stream,
      timeout: const Duration(milliseconds: 100),
      consecutiveFailureLimit: 5,
    );
    report = await probe.run(route: AppEchoRoute.lan, count: 1);
    expect(report.errors, ['mismatch']);
    await wrongOp.close();

    final wrongPayload = _FakeHost(
      replyBuilder: (frame) => buildAppResultFrame(
        requestId: frame['request_id'] as String,
        op: kAppEchoOp,
        result: const {'payload': {'seq': -1}},
      ),
    );
    probe = AppFrameEchoProbe(
      send: wrongPayload.send,
      control: wrongPayload.controller.stream,
      timeout: const Duration(milliseconds: 100),
      consecutiveFailureLimit: 5,
    );
    report = await probe.run(route: AppEchoRoute.lan, count: 1);
    expect(report.errors, ['mismatch']);
    await wrongPayload.close();
  });

  group('fail-fast', () {
    // 只列主机真正会作为 type 发出的链路级控制帧。agent_error 是普通回合
    // 终态（主机换连接后也可能推过来），不能据此中止整轮测量。
    const controlCases = <String, String>{
      'pouch_login_required': 'login_required',
      'peer_busy': 'host_busy',
    };
    for (final entry in controlCases.entries) {
      test('${entry.key} 立即中止整轮，不等 8s × 200', () async {
        final host = _FakeHost(controlType: entry.key);
        final probe = AppFrameEchoProbe(
          send: host.send,
          control: host.controller.stream,
          timeout: const Duration(seconds: 2),
        );
        final stopwatch = Stopwatch()..start();
        final report = await probe.run(route: AppEchoRoute.lan, count: 200);
        stopwatch.stop();
        expect(host.sent.length, 1, reason: '收到致命控制帧后不应继续发帧');
        expect(report.errors, contains(entry.value));
        expect(report.abortReason, entry.value);
        expect(report.complete, isFalse);
        expect(stopwatch.elapsed.inMilliseconds, lessThan(1000),
            reason: '链路不通时必须立即收口');
        await host.close();
      });
    }

    test('带 request_id 的致命控制帧也不会被当成 app 回包', () async {
      final host = _FakeHost(
        controlFrame: <String, dynamic>{
          'type': 'pouch_login_required',
          'request_id': 'not-an-app-reply',
          'reason': 'login expired',
        },
      );
      final probe = AppFrameEchoProbe(
        send: host.send,
        control: host.controller.stream,
        timeout: const Duration(seconds: 2),
      );
      final report = await probe.run(route: AppEchoRoute.lan, count: 200);
      expect(host.sent.length, 1);
      expect(report.errors, contains('login_required'));
      expect(report.abortReason, 'login_required');
      await host.close();
    });

    test('peer_busy 带上主机细分原因 code', () async {
      final host = _FakeHost(
        controlFrame: <String, dynamic>{
          'type': 'peer_busy',
          'code': 'rate_limited',
          'retry_after_ms': 50,
        },
      );
      final probe = AppFrameEchoProbe(
        send: host.send,
        control: host.controller.stream,
        timeout: const Duration(seconds: 2),
      );
      final report = await probe.run(route: AppEchoRoute.lan, count: 200);
      expect(report.abortReason, 'host_busy:rate_limited');
      await host.close();
    });

    test('agent_error 是普通回合终态，不中止整轮测量', () async {
      // 调试页换连接后主机可能把别的回合的 agent_error 推到当前连接，
      // 它既不是 app 帧也不是链路级控制帧，应当被忽略而不是丢掉 200 次。
      final host = _FakeHost();
      final probe = AppFrameEchoProbe(
        send: host.send,
        control: host.controller.stream,
        timeout: const Duration(milliseconds: 100),
      );
      final future = probe.run(route: AppEchoRoute.lan, count: 3);
      await _waitForFirstSend(host);
      host.controller.add(<String, dynamic>{
        'type': 'agent_error',
        'request_id': 'some-other-turn',
        'code': 'host_busy',
        'error': '另一回合的终态',
      });
      final report = await future;
      expect(report.complete, isTrue, reason: report.errors.join('\n'));
      expect(report.samplesMs.length, 3);
      await host.close();
    });

    test('控制流 onDone 立即把所有 pending 置失败并中止整轮', () async {
      final host = _FakeHost(reply: false);
      final probe = AppFrameEchoProbe(
        send: host.send,
        control: host.controller.stream,
        timeout: const Duration(seconds: 2),
        consecutiveFailureLimit: 100,
      );
      final stopwatch = Stopwatch()..start();
      final future = probe.run(route: AppEchoRoute.lan, count: 200);
      await _waitForFirstSend(host);
      await host.close();
      final report = await future;
      stopwatch.stop();
      expect(host.sent.length, 1);
      expect(report.errors, contains('control_closed'));
      expect(report.abortReason, 'control_closed');
      expect(stopwatch.elapsed.inMilliseconds, lessThan(1000));
    });

    test('控制流 onError 也立即中止整轮', () async {
      final host = _FakeHost(reply: false);
      final probe = AppFrameEchoProbe(
        send: host.send,
        control: host.controller.stream,
        timeout: const Duration(seconds: 2),
        consecutiveFailureLimit: 100,
      );
      final future = probe.run(route: AppEchoRoute.lan, count: 200);
      await _waitForFirstSend(host);
      host.emitStreamError(StateError('decrypt failed'));
      final report = await future;
      expect(host.sent.length, 1);
      expect(report.errors, contains('control_closed'));
      expect(report.abortReason, 'control_closed');
      await host.close();
    });

    test('连续失败达到阈值即中止整轮', () async {
      final host = _FakeHost(reply: false);
      final probe = AppFrameEchoProbe(
        send: host.send,
        control: host.controller.stream,
        timeout: const Duration(milliseconds: 5),
        consecutiveFailureLimit: 3,
      );
      final stopwatch = Stopwatch()..start();
      final report = await probe.run(route: AppEchoRoute.lan, count: 200);
      stopwatch.stop();
      expect(host.sent.length, 3);
      expect(report.failures, 3);
      expect(report.errors, List.filled(3, 'timeout'));
      expect(report.abortReason, 'consecutive_failures');
      expect(stopwatch.elapsed.inMilliseconds, lessThan(1000));
      await host.close();
    });

    test('整轮 deadline 到点中止，不等 200 次超时', () async {
      final host = _FakeHost(reply: false);
      final probe = AppFrameEchoProbe(
        send: host.send,
        control: host.controller.stream,
        timeout: const Duration(seconds: 2),
        consecutiveFailureLimit: 100,
        maxDuration: const Duration(milliseconds: 20),
      );
      final stopwatch = Stopwatch()..start();
      final report = await probe.run(route: AppEchoRoute.relay, count: 200);
      stopwatch.stop();
      expect(host.sent.length, 1);
      expect(report.errors, contains('timeout'));
      expect(report.abortReason, 'timeout');
      expect(report.complete, isFalse);
      expect(stopwatch.elapsed.inMilliseconds, lessThan(1000));
      await host.close();
    });

    test('cancel() 立即停跑，cancelled 置位', () async {
      final host = _FakeHost(reply: false);
      final probe = AppFrameEchoProbe(
        send: host.send,
        control: host.controller.stream,
        timeout: const Duration(seconds: 2),
        consecutiveFailureLimit: 100,
      );
      expect(probe.cancelled, isFalse);
      final future = probe.run(route: AppEchoRoute.lan, count: 200);
      await _waitForFirstSend(host);
      probe.cancel();
      final report = await future;
      expect(probe.cancelled, isTrue);
      expect(host.sent.length, 1);
      expect(report.abortReason, 'control_closed');
      expect(report.complete, isFalse);
      await host.close();
    });
  });

  test('validateAppRequest 抛异常（payload 非 JSON）不炸掉整轮', () async {
    final host = _FakeHost();
    final probe = AppFrameEchoProbe(
      send: host.send,
      control: host.controller.stream,
      timeout: const Duration(milliseconds: 100),
      consecutiveFailureLimit: 5,
    );
    final report = await probe.run(
      route: AppEchoRoute.lan,
      count: 4,
      payloadFor: (index) => index == 0 ? Object() : {'seq': index},
    );
    expect(report.samplesMs.length, 3);
    expect(report.failures, 1);
    expect(report.errors, ['invalid_frame']);
    expect(report.complete, isFalse);
    await host.close();
  });

  group('AppEchoReport', () {
    test('nearest-rank 与主机侧口径一致', () {
      final report = AppEchoReport(
        route: AppEchoRoute.lan,
        count: 10,
        samplesMs: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
            .map((e) => e.toDouble())
            .toList(),
        failures: 0,
        errors: const [],
      );
      expect(report.p50, 5);
      expect(report.p95, 10);
      expect(report.p99, 10);
      expect(report.minMs, 1);
      expect(report.maxMs, 10);
      expect(report.complete, isTrue);
    });

    test('199/200 次成功且 p95 很低也不算 complete', () {
      final report = AppEchoReport(
        route: AppEchoRoute.lan,
        count: 200,
        samplesMs: List<double>.filled(199, 1.0),
        failures: 1,
        errors: const ['timeout'],
      );
      expect(report.p95, lessThan(300));
      expect(report.complete, isFalse);
    });

    test('空样本的 NaN 在 toJson 里全部变 null，jsonEncode 不抛', () {
      final report = AppEchoReport(
        route: AppEchoRoute.relay,
        count: 3,
        samplesMs: const [],
        failures: 3,
        errors: const ['timeout'],
      );
      expect(report.p95.isNaN, isTrue);
      final json = report.toJson();
      for (final key in ['min_ms', 'p50_ms', 'p95_ms', 'p99_ms', 'max_ms']) {
        expect(json[key], isNull, reason: '$key 不能是 NaN');
      }
      expect(json['samples'], 0);
      expect(json['complete'], isFalse);
      expect(jsonEncode(json), contains('"p95_ms":null'));
      expect(report.summary(), contains('n=0/3'));
      expect(report.summary(), contains('失败 3'));
      expect(report.summary(), contains('未完整'));
    });
  });
}

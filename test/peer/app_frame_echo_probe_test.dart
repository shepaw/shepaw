import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/app_frames.dart';
import 'package:shepaw/peer/services/app_frame_echo_probe.dart';

/// 假主机：收到 app/echo 原样回 app_result，可调延迟 / 出错 / 不回包。
class _FakeHost {
  _FakeHost({this.reply = true, this.error = false});

  final bool reply;
  final bool error;
  final controller = StreamController<Map<String, dynamic>>.broadcast();
  final sent = <Map<String, dynamic>>[];

  Future<bool> send(Map<String, dynamic> frame) async {
    sent.add(frame);
    if (!reply) return true;
    final id = frame['request_id'] as String;
    final Map<String, dynamic> response = error
        ? buildAppErrorFrame(
            requestId: id,
            op: kAppEchoOp,
            code: kAppErrorPayloadTooLarge,
            message: 'too big',
          )
        : buildAppResultFrame(
            requestId: id,
            op: kAppEchoOp,
            result: {'payload': frame['payload']},
            tokenKind: AppSessionTokenKind.preview,
            token: 'spike-preview-token',
          );
    // 模拟异步收发：主机回包不会和发送在同一个 microtask。
    Future.microtask(() {
      if (!controller.isClosed) controller.add(response);
    });
    return true;
  }

  Future<void> close() => controller.close();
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
    expect(report.hasSamples, isTrue);
    expect(report.p95, greaterThanOrEqualTo(report.p50));
    expect(report.p99, greaterThanOrEqualTo(report.p95));
    expect(report.maxMs, greaterThanOrEqualTo(report.p99));
    for (final frame in host.sent) {
      expect(frame['type'], 'app');
      expect(frame['op'], kAppEchoOp);
      expect(validateAppRequest(frame), isNull);
    }
    // 每次 request_id 都不一样，避免跨调用串号。
    expect(
      host.sent.map((f) => f['request_id']).toSet().length,
      200,
    );
    expect(report.toJson()['route'], 'lan');
    expect(report.toJson()['samples'], 200);
    expect(report.summary(), contains('p95='));
    await host.close();
  });

  test('主机回 app_error 记为失败，不污染样本', () async {
    final host = _FakeHost(error: true);
    final probe = AppFrameEchoProbe(
      send: host.send,
      control: host.controller.stream,
      timeout: const Duration(seconds: 1),
    );
    final report = await probe.run(route: AppEchoRoute.relay, count: 5);
    expect(report.samplesMs, isEmpty);
    expect(report.failures, 5);
    expect(report.errors.first, contains(kAppErrorPayloadTooLarge));
    expect(report.hasSamples, isFalse);
    expect(report.summary(), contains('0/5'));
    await host.close();
  });

  test('没有回包时按超时计失败，不会卡住整轮', () async {
    final host = _FakeHost(reply: false);
    final probe = AppFrameEchoProbe(
      send: host.send,
      control: host.controller.stream,
      timeout: const Duration(milliseconds: 20),
    );
    final report = await probe.run(route: AppEchoRoute.lan, count: 3);
    expect(report.failures, 3);
    expect(report.samplesMs, isEmpty);
    await host.close();
  });

  test('发送失败也不产生样本', () async {
    final controller = StreamController<Map<String, dynamic>>.broadcast();
    final probe = AppFrameEchoProbe(
      send: (_) async => false,
      control: controller.stream,
      timeout: const Duration(milliseconds: 20),
    );
    final report = await probe.run(route: AppEchoRoute.lan, count: 2);
    expect(report.failures, 2);
    expect(report.errors.first, contains('没有发出去'));
    await controller.close();
  });

  group('AppEchoReport 百分位', () {
    test('nearest-rank 与主机侧口径一致', () {
      final report = AppEchoReport(
        route: AppEchoRoute.lan,
        count: 10,
        samplesMs: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map((e) => e.toDouble()).toList(),
        failures: 0,
        errors: const [],
      );
      expect(report.p50, 5);
      expect(report.p95, 10);
      expect(report.p99, 10);
      expect(report.minMs, 1);
      expect(report.maxMs, 10);
    });

    test('空样本的百分位是 NaN，toJson 不会抛', () {
      final report = AppEchoReport(
        route: AppEchoRoute.relay,
        count: 3,
        samplesMs: const [],
        failures: 3,
        errors: const ['timeout'],
      );
      expect(report.p95.isNaN, isTrue);
      expect(report.toJson()['samples'], 0);
      expect(report.summary(), contains('3 次失败'));
    });
  });
}

/// Phase 0 延迟 spike 的 App 侧调试探针：串行发 `op: "echo"` 的 `app` 帧，
/// 按 `request_id` 配对 `app_result` / `app_error`，记录一次调用的完整往返
/// 延迟（发出 → 收到响应），算 p50 / p95 / p99（D24 第 8 条）。
///
/// 不依赖 UI、不依赖具体连接：调用方注入发送函数和解密后的 control 帧流。
/// 调试页用真实的 `PeerConnection.connectViaWebSocket`，单测用假桩。
library;

import 'dart:async';
import 'dart:math' as math;

import '../models/app_frames.dart';

typedef AppFrameSender = Future<bool> Function(Map<String, dynamic> frame);

/// 两条链路：局域网直连主机 / 经 channel 中继连主机。
enum AppEchoRoute {
  lan('局域网'),
  relay('经中继');

  const AppEchoRoute(this.label);

  final String label;
}

class AppEchoReport {
  AppEchoReport({
    required this.route,
    required this.count,
    required this.samplesMs,
    required this.failures,
    required this.errors,
  });

  final AppEchoRoute route;
  final int count;
  final List<double> samplesMs;
  final int failures;
  final List<String> errors;

  /// nearest-rank 百分位，和主机侧 spike 报告口径一致。
  double percentile(int p) {
    if (samplesMs.isEmpty) return double.nan;
    final sorted = List<double>.from(samplesMs)..sort();
    final rank = (p / 100 * sorted.length).ceil();
    final index = math.max(1, math.min(rank, sorted.length)) - 1;
    return sorted[index];
  }

  double get p50 => percentile(50);
  double get p95 => percentile(95);
  double get p99 => percentile(99);
  double get minMs => samplesMs.isEmpty
      ? double.nan
      : (List<double>.from(samplesMs)..sort()).first;
  double get maxMs => samplesMs.isEmpty
      ? double.nan
      : (List<double>.from(samplesMs)..sort()).last;

  bool get hasSamples => samplesMs.isNotEmpty;

  String summary() {
    if (!hasSamples) {
      return '${route.label}: 0/$count 次成功，$failures 次失败'
          '${errors.isEmpty ? '' : '，首个错误：${errors.first}'}';
    }
    final buffer = StringBuffer()
      ..writeln('${route.label}: n=${samplesMs.length}/$count, 失败 $failures')
      ..writeln('min=${minMs.toStringAsFixed(2)}ms')
      ..writeln('p50=${p50.toStringAsFixed(2)}ms')
      ..writeln('p95=${p95.toStringAsFixed(2)}ms')
      ..writeln('p99=${p99.toStringAsFixed(2)}ms')
      ..writeln('max=${maxMs.toStringAsFixed(2)}ms');
    for (final error in errors.take(3)) {
      buffer.writeln('错误: $error');
    }
    return buffer.toString().trimRight();
  }

  Map<String, dynamic> toJson() => {
        'route': route.name,
        'count': count,
        'samples': samplesMs.length,
        'failures': failures,
        'min_ms': minMs,
        'p50_ms': p50,
        'p95_ms': p95,
        'p99_ms': p99,
        'max_ms': maxMs,
        'errors': errors,
      };
}

class AppFrameEchoProbe {
  AppFrameEchoProbe({
    required this.send,
    required this.control,
    this.timeout = const Duration(seconds: 8),
    this.requestIdPrefix = 'app-echo',
  });

  final AppFrameSender send;
  final Stream<Map<String, dynamic>> control;
  final Duration timeout;

  /// 每次运行都会拼上时间戳，避免跨两次测量串号。
  final String requestIdPrefix;

  /// 串行跑 [count] 次（默认 200）。串行是为了量「一次调用的往返」，
  /// 不让并发排队把 p95 抬上去（D18 第 3 条也是按页面会话串行）。
  Future<AppEchoReport> run({
    required AppEchoRoute route,
    int count = 200,
    Object? Function(int index)? payloadFor,
  }) async {
    final pending = <String, Completer<Map<String, dynamic>>>{};
    final samples = <double>[];
    final errors = <String>[];
    var failures = 0;
    final runId = DateTime.now().microsecondsSinceEpoch;

    final subscription = control.listen((frame) {
      if (!AppFrameType.isAppFrame(frame['type'])) return;
      final id = frame['request_id'];
      if (id is! String) return;
      final completer = pending.remove(id);
      if (completer != null && !completer.isCompleted) {
        completer.complete(frame);
      }
    });

    try {
      for (var index = 0; index < count; index++) {
        final requestId = '$requestIdPrefix-$runId-$index';
        final payload = payloadFor?.call(index) ??
            <String, dynamic>{
              'seq': index,
              'sent_at_ms': DateTime.now().millisecondsSinceEpoch,
            };
        final frame = buildAppEchoRequest(
          requestId: requestId,
          payload: payload,
        );
        final invalid = validateAppRequest(frame);
        if (invalid != null) {
          failures++;
          errors.add('#$index 本地校验: $invalid');
          continue;
        }
        final completer = Completer<Map<String, dynamic>>();
        pending[requestId] = completer;
        final stopwatch = Stopwatch()..start();
        try {
          final sent = await send(frame);
          if (!sent) throw StateError('控制帧没有发出去');
          final reply = await completer.future.timeout(timeout);
          stopwatch.stop();
          final parsed = parseAppFrame(reply);
          if (parsed == null || parsed.requestId != requestId) {
            throw StateError('回包 request_id 对不上: $reply');
          }
          if (parsed.type == AppFrameType.appError) {
            throw StateError('${parsed.errorCode}: ${parsed.errorMessage}');
          }
          if (parsed.type != AppFrameType.appResult || parsed.op != kAppEchoOp) {
            throw StateError('回包不是 echo 的 app_result: $reply');
          }
          final result = parsed.result;
          final echoed = result is Map ? result['payload'] : null;
          if (!_jsonEquals(echoed, payload)) {
            throw StateError('echo 内容与请求不一致');
          }
          samples.add(stopwatch.elapsedMicroseconds / 1000.0);
        } catch (err) {
          failures++;
          errors.add('#$index: $err');
        } finally {
          pending.remove(requestId);
        }
      }
    } finally {
      await subscription.cancel();
      pending.clear();
    }

    return AppEchoReport(
      route: route,
      count: count,
      samplesMs: samples,
      failures: failures,
      errors: errors,
    );
  }
}

/// 只比较 JSON 值，不比较 map 的键顺序（主机 serde_json 会重排键）。
bool _jsonEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_jsonEquals(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is num && b is num) return a == b;
  return a == b;
}

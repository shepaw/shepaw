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

/// 失败分类。`errors` 里只存分类后的短字符串，不塞原始堆栈文本，
/// 否则一次测量就能把日志刷满、也带不回真机报告。
enum AppEchoFailure {
  timeout('timeout'),
  appError('app_error'),
  sendFailed('send_failed'),
  loginRequired('login_required'),
  hostBusy('host_busy'),
  controlClosed('control_closed'),
  mismatch('mismatch'),
  invalidFrame('invalid_frame');

  const AppEchoFailure(this.wireName);

  final String wireName;

  /// `app_error` 会附上 Spec §11 的错误码：`app_error:E_PAYLOAD_TOO_LARGE`。
  String label([String? code]) => this == AppEchoFailure.appError
      ? 'app_error:${code == null || code.isEmpty ? 'UNKNOWN' : code}'
      : wireName;
}

/// 这些控制帧说明「整条链路已经不能测了」，收到就立即中止整轮，而不是
/// 继续等 8s × 200 次超时。只列主机真正会作为 `type` 发出的帧：
/// `pouch_login_required`（登录门禁）与 `peer_busy`（限流 / 队列满）。
/// 主机把限流原因放在 `peer_busy` 的 `code` 里，不另发 `rate_limited` /
/// `queue_full` / `pouch_login_expired` 这些 type；`agent_error` 是普通回合
/// 终态，调试页换连接后主机也可能推过来，不能据此判整条链路不可测。
const Map<String, AppEchoFailure> kAppEchoAbortControlTypes = {
  'pouch_login_required': AppEchoFailure.loginRequired,
  'peer_busy': AppEchoFailure.hostBusy,
};

class AppEchoReport {
  AppEchoReport({
    required this.route,
    required this.count,
    required this.samplesMs,
    required this.failures,
    required this.errors,
    this.abortReason,
  });

  final AppEchoRoute route;
  final int count;
  final List<double> samplesMs;
  final int failures;
  final List<String> errors;

  /// 整轮中止原因（fail-fast / cancel / deadline）；正常跑完为 null。
  final String? abortReason;

  /// 达标的前提是「全部次数都成功」：199 次超时 + 1 次成功不算达标。
  bool get complete => failures == 0 && samplesMs.length == count;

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
    final buffer = StringBuffer()
      ..writeln('${route.label}: n=${samplesMs.length}/$count, '
          '失败 $failures, ${complete ? '完整' : '未完整'}');
    if (hasSamples) {
      buffer
        ..writeln('min=${minMs.toStringAsFixed(2)}ms')
        ..writeln('p50=${p50.toStringAsFixed(2)}ms')
        ..writeln('p95=${p95.toStringAsFixed(2)}ms')
        ..writeln('p99=${p99.toStringAsFixed(2)}ms')
        ..writeln('max=${maxMs.toStringAsFixed(2)}ms');
    } else {
      buffer.writeln('无有效样本，百分位不可用');
    }
    if (abortReason != null) buffer.writeln('中止: $abortReason');
    for (final error in errors.take(3)) {
      buffer.writeln('错误: $error');
    }
    return buffer.toString().trimRight();
  }

  /// 空样本的百分位是 NaN，`jsonEncode` 不支持 NaN/Infinity，统一写成 null。
  static double? _jsonMs(double value) => value.isFinite ? value : null;

  Map<String, dynamic> toJson() => {
        'route': route.name,
        'count': count,
        'samples': samplesMs.length,
        'failures': failures,
        'complete': complete,
        'min_ms': _jsonMs(minMs),
        'p50_ms': _jsonMs(p50),
        'p95_ms': _jsonMs(p95),
        'p99_ms': _jsonMs(p99),
        'max_ms': _jsonMs(maxMs),
        'errors': errors,
        'abort_reason': abortReason,
      };
}

class AppFrameEchoProbe {
  AppFrameEchoProbe({
    required this.send,
    required this.control,
    this.timeout = const Duration(seconds: 8),
    this.requestIdPrefix = 'app-echo',
    this.consecutiveFailureLimit = 3,
    this.maxDuration,
  });

  final AppFrameSender send;
  final Stream<Map<String, dynamic>> control;
  final Duration timeout;

  /// 每次运行都会拼上「时间戳 + 单调计数」的 runId，避免时钟回拨串号。
  final String requestIdPrefix;

  /// 连续失败达到这个数就中止整轮（链路不通时不要挂 8s × 200）。
  final int consecutiveFailureLimit;

  /// 整轮 deadline，默认 `count * timeout`（串行超时的理论上限），但最多 5 分钟。
  final Duration? maxDuration;

  /// 默认 deadline 的硬上限：正常 200 次串行 echo 远用不满， intermittent
  /// 失败（不是连续失败、触发不了 fail-fast）也不能把整轮拖到 20+ 分钟。
  static const Duration defaultMaxDurationCap = Duration(minutes: 5);

  static int _runSeq = 0;

  bool _cancelled = false;
  bool get cancelled => _cancelled;
  _RoundState? _activeRound;

  /// 调试页 dispose / 用户点「停止」时调用：立即中止本轮，不再发新帧。
  void cancel() {
    _cancelled = true;
    _activeRound?.abort(AppEchoFailure.controlClosed.label());
  }

  /// 串行跑 [count] 次（默认 200）。串行是为了量「一次调用的往返」，
  /// 不让并发排队把 p95 抬上去（D18 第 3 条也是按页面会话串行）。
  Future<AppEchoReport> run({
    required AppEchoRoute route,
    int count = 200,
    Object? Function(int index)? payloadFor,
  }) async {
    final round = _RoundState();
    _activeRound = round;
    // 每轮显式复位，复用同一个 probe 再 run() 不会带着上一次的 cancel 状态。
    _cancelled = false;
    final runId = '${DateTime.now().microsecondsSinceEpoch}-${++_runSeq}';
    final pending = round.pending;
    final samples = <double>[];
    final errors = <String>[];
    var failures = 0;
    var consecutiveFailures = 0;
    final theoreticalBudget = timeout * count;
    final budget = maxDuration ??
        (theoreticalBudget > defaultMaxDurationCap
            ? defaultMaxDurationCap
            : theoreticalBudget);
    // 单调时钟：NTP 向前跳时墙钟会把正常 200 次误判成 deadline。
    final elapsed = Stopwatch()..start();
    Timer? deadlineTimer;

    final subscription = control.listen(
      (frame) {
        if (round.aborted) return;
        final type = frame['type'];
        if (type is String) {
          final abortKind = kAppEchoAbortControlTypes[type];
          if (abortKind != null) {
            // 保留主机的细分原因（peer_busy 的 code: rate_limited /
            // queue_full），真机报告里能看出是限流还是排队。
            final code = frame['code'];
            round.abort(code is String && code.isNotEmpty
                ? '${abortKind.label()}:$code'
                : abortKind.label());
            return;
          }
        }
        if (!AppFrameType.isAppFrame(type)) return;
        final id = frame['request_id'];
        if (id is! String) return;
        final completer = pending.remove(id);
        if (completer != null && !completer.isCompleted) {
          completer.complete(_ProbeReply.frame(frame));
        }
      },
      onDone: () => round.abort(AppEchoFailure.controlClosed.label()),
      onError: (Object error, StackTrace stack) =>
          round.abort(AppEchoFailure.controlClosed.label()),
    );

    try {
      deadlineTimer = Timer(
        budget,
        () => round.abort(AppEchoFailure.timeout.label()),
      );
      for (var index = 0; index < count; index++) {
        // cancel / 控制流关闭 / 致命控制帧 / deadline 都不再开新的一轮。
        if (_cancelled || round.aborted || elapsed.elapsed >= budget) {
          round.abort(round.abortReason ??
              (_cancelled
                  ? AppEchoFailure.controlClosed.label()
                  : AppEchoFailure.timeout.label()));
          break;
        }
        final requestId = '$requestIdPrefix-$runId-$index';
        final completer = Completer<_ProbeReply>();
        pending[requestId] = completer;
        final stopwatch = Stopwatch()..start();
        String? failure;
        try {
          final payload = payloadFor?.call(index) ??
              <String, dynamic>{
                'seq': index,
                'sent_at_ms': DateTime.now().millisecondsSinceEpoch,
              };
          final frame = buildAppEchoRequest(
            requestId: requestId,
            payload: payload,
          );
          // validateAppRequest 的 appFrameBytes 会 jsonEncode：payloadFor 注入
          // 非 JSON 值时会抛异常，必须逐次接住，不能炸掉整轮。
          final invalid = validateAppRequest(frame);
          if (invalid != null) {
            // 带上 Spec §11 错误码，别把五种本地校验失败都压成 invalid_frame。
            throw _ProbeFailure('${AppEchoFailure.invalidFrame.label()}:$invalid');
          }
          if (_cancelled || round.aborted) {
            throw _ProbeFailure(
              round.abortReason ?? AppEchoFailure.controlClosed.label(),
            );
          }
          final bool sent;
          try {
            sent = await send(frame);
          } catch (_) {
            throw _ProbeFailure(AppEchoFailure.sendFailed.label());
          }
          if (!sent) {
            throw _ProbeFailure(AppEchoFailure.sendFailed.label());
          }
          if (round.aborted) {
            throw _ProbeFailure(round.abortReason!);
          }
          final reply = await completer.future.timeout(timeout);
          if (reply.abortReason != null) {
            throw _ProbeFailure(reply.abortReason!);
          }
          stopwatch.stop();
          // 形状不对（缺必填字段）会抛 AppFrameException → invalid_frame。
          final parsed = parseAppFrame(reply.frame!);
          if (parsed == null || parsed.requestId != requestId) {
            throw _ProbeFailure(AppEchoFailure.mismatch.label());
          }
          if (parsed.type == AppFrameType.appError) {
            throw _ProbeFailure(
              AppEchoFailure.appError.label(parsed.errorCode),
            );
          }
          if (parsed.type != AppFrameType.appResult ||
              parsed.op != kAppEchoOp) {
            throw _ProbeFailure(AppEchoFailure.mismatch.label());
          }
          final result = parsed.result;
          final echoed = result is Map ? result['payload'] : null;
          if (!_jsonEquals(echoed, payload)) {
            throw _ProbeFailure(AppEchoFailure.mismatch.label());
          }
          samples.add(stopwatch.elapsedMicroseconds / 1000.0);
        } on TimeoutException {
          failure = AppEchoFailure.timeout.label();
        } on AppFrameException {
          failure = AppEchoFailure.invalidFrame.label();
        } on _ProbeFailure catch (err) {
          failure = err.classification;
        } catch (_) {
          // jsonEncode 拒绝非 JSON 值等意外异常：按畸形帧计，不带堆栈文本。
          failure = AppEchoFailure.invalidFrame.label();
        } finally {
          pending.remove(requestId);
        }

        if (failure == null) {
          consecutiveFailures = 0;
          continue;
        }
        failures++;
        errors.add(failure);
        consecutiveFailures++;
        if (round.aborted || _cancelled) break;
        if (consecutiveFailures >= consecutiveFailureLimit) {
          round.abort('consecutive_failures');
          break;
        }
      }
    } finally {
      deadlineTimer?.cancel();
      await subscription.cancel();
      pending.clear();
      if (identical(_activeRound, round)) _activeRound = null;
    }

    return AppEchoReport(
      route: route,
      count: count,
      samplesMs: samples,
      failures: failures,
      errors: errors,
      abortReason: round.abortReason,
    );
  }
}

/// 一次响应正常帧 / 中止标记。用普通值而非 completeError，避免 abort 发生在
/// 「已创建 completer 但还没 await」的窗口里产生未处理的异步错误。
class _ProbeReply {
  const _ProbeReply.frame(this.frame) : abortReason = null;
  const _ProbeReply.abort(this.abortReason) : frame = null;

  final Map<String, dynamic>? frame;
  final String? abortReason;
}

class _ProbeFailure implements Exception {
  const _ProbeFailure(this.classification);

  final String classification;
}

/// 本轮的 pending 记账 + 中止状态。abort 立即把所有 pending 置失败，
/// 让正在等 8s 超时的那一次立刻收口，整轮不再继续。
class _RoundState {
  final pending = <String, Completer<_ProbeReply>>{};
  String? abortReason;

  bool get aborted => abortReason != null;

  void abort(String reason) {
    if (abortReason != null) return;
    abortReason = reason;
    for (final completer in pending.values.toList()) {
      if (!completer.isCompleted) {
        completer.complete(_ProbeReply.abort(reason));
      }
    }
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

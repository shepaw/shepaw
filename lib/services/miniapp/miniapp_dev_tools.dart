/// P1-3 开发者模式：Bridge 日志（帧 / 耗时 / 错误）+ 应用存储查看 +
/// `app_event` 订阅。错误浮层本体在 `MiniAppHostScreen`，诊断数据也从这里取。
///
/// 一个预览会话一个实例，不进全局 DI：日志、开关、存储快照都是这个预览页
/// 的局部状态，关掉页面就一起释放（CLAUDE.md 的状态管理约定）。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../peer/models/app_frames.dart';
import '../../peer/services/peer_connection.dart'
    show PeerConnectionEvent, PeerConnectionEventType;
import '../../peer/services/peer_connection_manager.dart';
import 'miniapp_host_executor.dart';
import 'miniapp_hot_reload.dart';
import 'miniapp_launch.dart';

/// 发一帧 app 控制帧。默认走配对主机的 `/peer/ws`；测试注入自己的桩。
typedef MiniAppDevFrameSender = Future<bool> Function(
    Map<String, dynamic> frame);

/// Bridge 日志里的一行。请求帧在回包到达时补上耗时和错误。
class MiniAppBridgeLogEntry {
  MiniAppBridgeLogEntry({
    required this.at,
    required this.direction,
    required this.type,
    required this.op,
    this.requestId = '',
    this.detail,
  });

  final DateTime at;
  final String direction;
  final String type;
  final String op;
  final String requestId;
  final String? detail;
  int? latencyMs;
  String? error;

  String get timeLabel {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(at.hour)}:${two(at.minute)}:${two(at.second)}.'
        '${at.millisecond.toString().padLeft(3, '0')}';
  }
}

class MiniAppDevTools extends ChangeNotifier {
  MiniAppDevTools({
    required this.launch,
    Stream<PeerControlEvent>? control,
    MiniAppDevFrameSender? send,
    String? Function()? tokenProvider,
    Stream<PeerConnectionEvent>? connectionEvents,
    this.onResync,
    this.maxLogEntries = 200,
    this.requestTimeout = const Duration(seconds: 5),
    // 测试 / 单会话宿主注入 control 流时可显式钉死信任的 peer；生产路径
    // 用全局广播流，必须按每次事件时解析出的期望 peer 严格过滤。
    this.expectedPeerId,
    // 仅回归用例使用：注入 control 流的同时复现生产路径的严格过滤。
    this.strictPeer = false,
  })  : _control = control ?? PeerConnectionManager.instance.controlEvents,
        _connectionEvents = connectionEvents ??
            (control != null
                ? const Stream<PeerConnectionEvent>.empty()
                : PeerConnectionManager.instance.events),
        _strictPeer = control == null || expectedPeerId != null || strictPeer,
        _tokenProvider = tokenProvider,
        _send = send ??
            ((frame) => PeerConnectionManager.instance.sendControl(
                  _resolvePeerId(launch),
                  frame,
                )) {
    _subscription = _control.listen(
      _onControl,
      onError: (Object error) {
        _logFrame('in', 'control', 'stream', detail: '$error');
      },
    );
    // 断线期间事件是即时态、不会补发：重连时让预览页重新 render 一次，
    // 避免手机停在旧树（事件缺口 + 大树的 requires_render 也走同一个回调）。
    _connectionSub = _connectionEvents.listen((event) {
      if (_disposed) return;
      final expected = _expectedPeer();
      if (event.type == PeerConnectionEventType.connected &&
          (_strictPeer
              ? (expected.isNotEmpty && event.peerId == expected)
              : (expected.isEmpty || event.peerId == expected))) {
        onResync?.call();
      }
    });
    // 生产 Bridge 的出向帧头也进日志：请求/响应按 request_id 配对算 RTT。
    // 只在开发者模式开着时记，避免每个 app 帧都触发整屏 rebuild。
    _frameSub = MiniAppFrameLog.headers.listen(_onBridgeFrame);
  }

  void _onBridgeFrame(MiniAppFrameHeader header) {
    if (_disposed || !_devMode) return;
    final appId = header['app_id'];
    if (appId is String && appId.isNotEmpty && appId != launch.appId) {
      return;
    }
    final peerId = header['peer_id'];
    final expected = _expectedPeer();
    if (_strictPeer) {
      if (expected.isEmpty || peerId is! String || peerId != expected) return;
    } else if (expected.isNotEmpty &&
        peerId is String &&
        peerId.isNotEmpty &&
        peerId != expected) {
      return;
    }
    recordOutgoing(header);
  }

  final MiniAppLaunch launch;
  final int maxLogEntries;
  final Duration requestTimeout;
  final VoidCallback? onResync;
  final String? expectedPeerId;
  final bool strictPeer;
  final bool _strictPeer;
  final Stream<PeerControlEvent> _control;
  final Stream<PeerConnectionEvent> _connectionEvents;
  final MiniAppDevFrameSender _send;
  final String? Function()? _tokenProvider;
  StreamSubscription<MiniAppFrameHeader>? _frameSub;

  /// 期望 peer 按事件时解析，不能在构造时钉死：冷启动 / 断线重连时
  /// `activeHostPeerId` 可能还没就绪，构造时空值会让整屏 dev tools 永久
  /// 丢弃所有帧（会话重试并不会重建 late final 的 _devTools）。
  String _expectedPeer() {
    final explicit = expectedPeerId?.trim() ?? '';
    if (explicit.isNotEmpty) return explicit;
    return _resolvePeerId(launch);
  }

  /// 和 MiniAppSessionFactory 的 _defaultBridge 保持同一套主机选择口径。
  static String _resolvePeerId(MiniAppLaunch launch) {
    final manager = PeerConnectionManager.instance;
    final explicit = launch.peerId?.trim() ?? '';
    final active = manager.activeHostPeerId?.trim() ?? '';
    final connected = manager.connectedPeerIds;
    final fallback = connected.length == 1 ? connected.single : '';
    return explicit.isNotEmpty
        ? explicit
        : active.isNotEmpty
            ? active
            : fallback;
  }

  final List<MiniAppBridgeLogEntry> _log = <MiniAppBridgeLogEntry>[];
  final Map<String, MiniAppBridgeLogEntry> _outgoing =
      <String, MiniAppBridgeLogEntry>{};
  final Map<String, Completer<Map<String, dynamic>>> _pending =
      <String, Completer<Map<String, dynamic>>>{};
  final StreamController<MiniAppHotReloadEvent> _events =
      StreamController<MiniAppHotReloadEvent>.broadcast();
  StreamSubscription<PeerControlEvent>? _subscription;
  StreamSubscription<PeerConnectionEvent>? _connectionSub;
  int _seq = 0;
  bool _disposed = false;

  bool _devMode = false;
  int? _lastHotReloadLatencyMs;
  // 「到可见」是 paint 完成 - sent_at_ms；paint 原始时间戳单独留档。
  int? _lastVisibleLatencyMs;
  int? _lastPaintedAtMs;
  // 两个 draft_changed 挨得很近时，迟到的旧 post-frame 回调不能覆盖新值。
  int? _lastVisibleEventReceivedAtMs;
  int? _lastGoodRevision;
  int? _lastSeenRevision;
  int _hotReloadCount = 0;
  List<Map<String, Object?>> _diagnostics = <Map<String, Object?>>[];
  Map<String, Object?> _storage = <String, Object?>{};
  List<String> _storageKeys = <String>[];
  String? _storageError;

  bool get devMode => _devMode;

  /// 主机→帧解析的链路延迟，口径不变，绝不被「到可见」延迟覆盖。
  int? get lastHotReloadLatencyMs => _lastHotReloadLatencyMs;

  /// 最后一次端到端可见延迟（ms，不是时间戳）：paint 完成 − `sent_at_ms`。
  int? get lastVisibleUpdateMs => _lastVisibleLatencyMs;
  int? get visibleLatencyMs => _lastVisibleLatencyMs;

  /// 本轮成功应用的新树完成 paint 的 epoch ms；等待下一帧 paint 时为 null。
  /// 时钟倾斜时它仍有诊断价值，但对应的 [visibleLatencyMs] 会是 null。
  int? get lastPaintedAtMs => _lastPaintedAtMs;
  int? get lastGoodRevision => _lastGoodRevision;
  int get hotReloadCount => _hotReloadCount;
  List<Map<String, Object?>> get diagnostics => List.unmodifiable(_diagnostics);
  List<MiniAppBridgeLogEntry> get log => List.unmodifiable(_log);
  Map<String, Object?> get storage => Map.unmodifiable(_storage);
  List<String> get storageKeys => List.unmodifiable(_storageKeys);
  String? get storageError => _storageError;
  Stream<MiniAppHotReloadEvent> get events => _events.stream;
  bool get hasToken =>
      (_tokenProvider?.call() ?? launch.previewSessionToken)?.isNotEmpty ??
      false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void setDevMode(bool value) {
    if (_devMode == value || _disposed) return;
    _devMode = value;
    _notify();
  }

  void toggleDevMode() => setDevMode(!_devMode);

  /// 外部（预览页 / Bridge）发出的 app 帧也记一笔，回包到达时补耗时。
  void recordOutgoing(Map<String, dynamic> frame) {
    if (_disposed) return;
    final type = frame['type'] is String ? frame['type']! as String : '';
    final op = frame['op'] is String ? frame['op']! as String : '';
    final requestId =
        frame['request_id'] is String ? frame['request_id']! as String : '';
    final entry = _logFrame('out', type, op, requestId: requestId);
    if (requestId.isNotEmpty) _outgoing[requestId] = entry;
  }

  /// 本地（mock 执行器 / 页面事件）也留一行，开发者模式不至于空白。
  void recordLocal(String op, {String? detail, String? error}) {
    if (_disposed) return;
    final entry = _logFrame('local', 'local', op, detail: detail);
    entry.error = error;
    _notify();
  }

  void _onControl(PeerControlEvent event) {
    if (_disposed) return;
    // controlEvents 是所有已连接 peer 的广播：生产路径按本会话的期望 peer
    // 严格过滤，解析不到主机就全丢；显式注入的 control 流由调用方自己限定
    // 来源（测试 seam），仍拒绝明确不匹配的 peer。
    final expected = _expectedPeer();
    if (_strictPeer) {
      if (expected.isEmpty || event.peerId != expected) return;
    } else if (expected.isNotEmpty && event.peerId != expected) {
      return;
    }
    final data = event.data;
    final frameType = AppFrameType.fromWire(data['type']);
    if (frameType == null) return;
    final op = data['op'] is String ? data['op']! as String : '';
    final requestId =
        data['request_id'] is String ? data['request_id']! as String : '';
    final error = data['error'] is Map
        ? (data['error']! as Map)['code']?.toString()
        : null;

    if (frameType == AppFrameType.appEvent) {
      final hotReload = parseMiniAppHotReloadEvent(
        data,
        appId: launch.appId,
        draftId: launch.draftId,
      );
      _logFrame(
        'in',
        frameType.wireName,
        data['event'] is String ? data['event']! as String : '',
        detail: hotReload == null
            ? '已忽略（不是本应用/本草稿）'
            : '解析 ${hotReload.latencyMs ?? '-'} ms · '
                '${hotReload.snapshotId ?? '-'}',
      );
      if (hotReload != null) _acceptHotReload(hotReload);
      return;
    }

    final entry = _logFrame('in', frameType.wireName, op, requestId: requestId);
    entry.error = error;
    // 只有终态帧（app_result / app_error）能补 RTT、结束在途请求；
    // dev.storage 的 pending 还要求 op 匹配，事件帧 / 主机主动 effect 不能冒领。
    if (frameType.isResponse && requestId.isNotEmpty) {
      final outgoing = _outgoing.remove(requestId);
      if (outgoing != null) {
        outgoing.latencyMs =
            DateTime.now().difference(outgoing.at).inMilliseconds;
        outgoing.error = error;
      }
      // app_error 允许 op 为空串（畸形请求的回包仍靠 request_id 配对），
      // 其余终态帧必须匹配本工具发出的 dev.storage op。
      final opMatches = op == kAppDevStorageOp ||
          (frameType == AppFrameType.appError && op.isEmpty);
      if (opMatches) {
        final pending = _pending.remove(requestId);
        if (pending != null && !pending.isCompleted) {
          pending.complete(Map<String, dynamic>.from(data));
        }
      }
    }
  }

  void _acceptHotReload(MiniAppHotReloadEvent event) {
    if (_disposed) return;
    final revision = event.draftRevision;
    // 单调递增：迟到 / 乱序 / 缺 revision 的旧事件不能把树拉回旧 revision。
    // 只拒绝「严格更旧」的事件；同一 revision 的 diagnostics 仍要能显示。
    if (revision == null ||
        (_lastSeenRevision != null && revision < _lastSeenRevision!)) {
      _logFrame('in', 'app_event',
          event.isDraftChanged ? 'draft_changed' : 'diagnostics',
          detail: '已忽略（缺少 draft_revision 或 revision 不比当前新）');
      return;
    }
    final requiresRender = event.payload['requires_render'] == true;
    if (event.isDraftChanged) {
      if (!requiresRender && event.pages.isEmpty) {
        _logFrame('in', 'app_event', 'draft_changed',
            detail: '已忽略（pages 为空且未标记 requires_render）');
        return;
      }
    } else if (event.diagnostics.isEmpty) {
      _logFrame('in', 'app_event', 'diagnostics',
          detail: '已忽略（diagnostics 为空）');
      return;
    }
    // revision 在上面的守卫里已保证非空。
    _lastSeenRevision = revision;
    _lastGoodRevision =
        (event.isDraftChanged ? event.draftRevision : event.lastGoodRevision) ??
            _lastGoodRevision;
    // 事件本身带全量树：缺口 / requires_render 都由事件消费方处理，
    // 这里不再额外触发 onResync，避免一次事件发两次 render。
    if (!_events.isClosed) _events.add(event);
    _notify();
  }

  /// 预览页真正应用完事件后回报：只有成功才计入热更新次数和「解析」延迟角标。
  /// [paintedAtMs] 是可选的 post-frame 补报，仅由成功的 `draft_changed` 触发；
  /// 它不重复计数，也不碰 [lastHotReloadLatencyMs]。
  ///
  /// 测量窗口（A4）：起点 = 主机 payload 构造时的 `sent_at_ms`（**不是** WS
  /// 真正 send 时刻，主机侧仍有这段口径差）；终点 = 应用新树并
  /// `notifyListeners()` 后下一帧 `addPostFrameCallback` 里取到的 paint 完成
  /// 时刻。窗口内含帧解析、树应用、`requires_render` 的额外 `render` RTT
  /// 和一次 paint；`diagnostics` 不换树、不算「可见更新」，应用失败也不算。
  /// 真机复测：对齐主机与手机时钟（或只比同一时基），打开开发者模式，
  /// `app.write` 改一句后查 `hot_reload_visible` 这条日志的「到可见 X ms」；
  /// `requires_render` 单独分档，重复多次取 p95，不要拿帧解析延迟冒充 1 秒。
  void reportApplied(
    MiniAppHotReloadEvent event, {
    required bool success,
    int? paintedAtMs,
  }) {
    if (_disposed) return;
    if (paintedAtMs != null) {
      // 只有「新树成功应用 + post-frame 回调」才会走这里。
      if (success && event.isDraftChanged) {
        _reportVisibleUpdate(event, paintedAtMs: paintedAtMs);
      }
      return;
    }
    if (!success) {
      recordLocal('hot_reload', detail: '应用失败', error: 'E_INPUT_INVALID');
      return;
    }
    if (event.isDraftChanged) {
      _diagnostics = <Map<String, Object?>>[];
      _hotReloadCount += 1;
      // 新树还没 paint：先清掉上一次「到可见」，等 post-frame 回调补报，
      // 面板不会拿上一轮数字冒充本轮结果。
      _lastVisibleLatencyMs = null;
      _lastPaintedAtMs = null;
      _markVisibleEvent(event);
    } else {
      _diagnostics = event.diagnostics;
    }
    _lastHotReloadLatencyMs = event.latencyMs ?? _lastHotReloadLatencyMs;
    _notify();
  }

  void _markVisibleEvent(MiniAppHotReloadEvent event) {
    final seen = _lastVisibleEventReceivedAtMs;
    if (seen == null || event.receivedAtMs > seen) {
      _lastVisibleEventReceivedAtMs = event.receivedAtMs;
    }
  }

  void _reportVisibleUpdate(
    MiniAppHotReloadEvent event, {
    int? paintedAtMs,
  }) {
    if (paintedAtMs == null) return;
    final seen = _lastVisibleEventReceivedAtMs;
    if (seen != null && event.receivedAtMs < seen) return;
    _markVisibleEvent(event);
    final paintedEvent = event.copyWith(paintedAtMs: paintedAtMs);
    final visible = paintedEvent.visibleLatencyMs;
    _lastVisibleLatencyMs = visible;
    _lastPaintedAtMs = paintedAtMs;
    // 缺起点 / 时钟倾斜 / >60s 一律不编造延迟，但日志仍留下可查的
    // paint 时间戳和不可信原因。
    final reason = visible == null
        ? (paintedEvent.sentAtMs == null ? 'sent_at_ms 缺失' : '时钟倾斜或窗口 >60s')
        : null;
    recordLocal(
      'hot_reload_visible',
      detail: '到可见 ${visible ?? '-'} ms · '
          '解析 ${paintedEvent.latencyMs ?? '-'} ms · '
          'sent_at_ms=${paintedEvent.sentAtMs ?? '-'} · '
          'paint_at_ms=$paintedAtMs · '
          'revision=${paintedEvent.draftRevision ?? '-'} · '
          '${paintedEvent.snapshotId ?? '-'}'
          '${reason == null ? '' : ' · 无可信窗口（$reason）'}',
    );
  }

  MiniAppBridgeLogEntry _logFrame(
    String direction,
    String type,
    String op, {
    String requestId = '',
    String? detail,
  }) {
    final entry = MiniAppBridgeLogEntry(
      at: DateTime.now(),
      direction: direction,
      type: type,
      op: op,
      requestId: requestId,
      detail: detail,
    );
    _log.add(entry);
    if (_log.length > maxLogEntries) {
      _log.removeRange(0, _log.length - maxLogEntries);
    }
    _notify();
    return entry;
  }

  /// 开发者模式「应用存储查看」：向主机要一份预览会话 scratch KV 的只读快照。
  /// 没有 preview_session_token（例如本地 mock 预览）时退回空表，
  /// 面板仍会展示当前页面的 state / derived。
  Future<void> refreshStorage() async {
    if (_disposed) return;
    // 生产链路里令牌由 Bridge 的 openPreview() 向主机换取，卡片 metadata
    // 不一定带 token；这里优先问会话，再退回 launch。
    final token = _tokenProvider?.call() ?? launch.previewSessionToken;
    if (token == null || token.isEmpty) {
      _storageError = '没有 preview_session_token，仅显示本地 state';
      _notify();
      return;
    }
    final requestId =
        'dev-storage-${++_seq}-${DateTime.now().microsecondsSinceEpoch}';
    final frame = <String, dynamic>{
      'type': AppFrameType.app.wireName,
      'op': kAppDevStorageOp,
      'protocolVersion': kAppProtocolVersion,
      'request_id': requestId,
      'app_id': launch.appId,
      'preview_session_token': token,
    };
    final invalid = validateAppRequest(frame);
    if (invalid != null) {
      _storageError = invalid;
      _notify();
      return;
    }
    final completer = Completer<Map<String, dynamic>>();
    _pending[requestId] = completer;
    recordOutgoing(frame);
    try {
      if (!await _send(frame)) {
        _storageError = 'E_OFFLINE';
        _notify();
        return;
      }
      final reply = await completer.future.timeout(requestTimeout);
      final parsed = parseAppFrame(reply);
      if (parsed == null ||
          parsed.type == AppFrameType.appError ||
          parsed.type != AppFrameType.appResult ||
          parsed.op != kAppDevStorageOp ||
          parsed.requestId != requestId) {
        _storageError = parsed?.errorCode ?? 'E_INPUT_INVALID';
        _notify();
        return;
      }
      final result = asObjectMap(parsed.result);
      _storage = asObjectMap(result['values']);
      final keys = result['keys'];
      _storageKeys = keys is List
          ? keys.whereType<String>().toList(growable: false)
          : (_storage.keys.toList()..sort());
      _storageError = null;
    } on TimeoutException {
      _storageError = 'E_TIMEOUT';
    } catch (error) {
      _storageError = '$error';
    } finally {
      _pending.remove(requestId);
      _notify();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _frameSub?.cancel();
    _subscription?.cancel();
    _connectionSub?.cancel();
    // 用正常的 app_error 帧收尾，别在已 dispose 的 ChangeNotifier 上抛异常。
    for (final entry in _pending.entries) {
      if (!entry.value.isCompleted) {
        entry.value.complete(buildAppErrorFrame(
          requestId: entry.key,
          op: kAppDevStorageOp,
          code: 'E_OFFLINE',
          message: '预览已关闭',
        ));
      }
    }
    _pending.clear();
    _events.close();
    super.dispose();
  }
}

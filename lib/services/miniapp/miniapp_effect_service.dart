/// P2-E1-8：effect 帧的全局分发服务（Service + Stream，无新状态框架）。
///
/// 订阅 `/peer/ws` 的 control 流；主机发来的 `app` / `op:"effect"` 交给当前
/// 活跃会话的 [MiniAppEffectExecutor]。重连（PeerConnectionEventType.connected）
/// 时发 `op:"effect.sync"`，由执行器的 request_id 去重缓存保证幂等。
/// 组合根在 `lib/service_locator.dart` 注册，遵守 CLAUDE.md 的 DI 约定。
library;

import 'dart:async';

import '../../peer/models/app_frames.dart';
import '../../peer/services/peer_connection.dart'
    show PeerConnectionEvent, PeerConnectionEventType;
import '../../peer/services/peer_connection_manager.dart';
import 'miniapp_effect_executor.dart';

class MiniAppEffectService {
  MiniAppEffectService({
    Stream<PeerControlEvent>? control,
    Stream<PeerConnectionEvent>? connectionEvents,
    MiniAppEffectSender? sender,
    String? peerId,
    String Function()? activePeerId,
  })  : _control = control ?? PeerConnectionManager.instance.controlEvents,
        _connectionEvents = connectionEvents ??
            (control != null
                ? const Stream<PeerConnectionEvent>.empty()
                : PeerConnectionManager.instance.events),
        _senderOverride = sender,
        _configuredPeerId = peerId,
        _fallbackPeerId = activePeerId ??
            (() {
              if (peerId != null && peerId.isNotEmpty) return peerId;
              return PeerConnectionManager.instance.activeHostPeerId?.trim() ??
                  '';
            }) {
    // 控制流出错只记录、不抛出：一条坏帧不能把整轮会话拖死。
    _controlSub = _control.listen(_onControl);
    _connectionSub = _connectionEvents.listen(_onConnection);
  }

  final Stream<PeerControlEvent> _control;
  final Stream<PeerConnectionEvent> _connectionEvents;

  /// 测试注入的 sender；为空时走 [_send] 的默认主机解析。
  final MiniAppEffectSender? _senderOverride;
  final String? _configuredPeerId;

  /// 会话未绑定 peerId 时的回退（构造注入 / `activeHostPeerId`）。
  /// `/peer/ws` 的 control 帧是**所有已连接 peer 的广播**，不按来源过滤
  /// 会让别的 peer 伪造同 app_id/session_id 触发 UI 副作用。
  final String Function() _fallbackPeerId;
  final List<String> _diagnostics = <String>[];
  StreamSubscription<PeerControlEvent>? _controlSub;
  StreamSubscription<PeerConnectionEvent>? _connectionSub;
  MiniAppEffectExecutor? _executor;
  String? _owner;
  String? _boundPeerId;
  int _ownerSeq = 0;
  bool _disposed = false;

  List<String> get diagnostics => List<String>.unmodifiable(_diagnostics);

  /// 当前用于入站过滤与出向回包路由的期望 peer（诊断 / 回归测试可读）。
  String get expectedPeerId => _expectedPeerId();

  /// 当前活跃会话；测试可直接注入 executor 而不连主机。
  MiniAppEffectExecutor? get executor => _executor;

  /// 宿主屏在拿到会话令牌后绑定。返回 owner token：堆叠 host screen 时
  /// 旧屏 dispose 只能解绑自己，不能把新屏的 executor 一起清掉。
  String attach({
    required String appId,
    required String sessionId,
    required String sessionToken,
    required MiniAppModalHandler modalHandler,
    AppSessionTokenKind tokenKind = AppSessionTokenKind.install,
    MiniAppClipboardReader? clipboardReader,
    MiniAppShareHandler? shareHandler,
    String? ownerToken,
    String? peerId,
  }) {
    final owner = _nextOwner(ownerToken);
    if (_disposed) return owner;
    _executor?.dispose();
    _executor = MiniAppEffectExecutor(
      sender: _send,
      appId: appId,
      sessionId: sessionId,
      sessionToken: sessionToken,
      tokenKind: tokenKind,
      modalHandler: modalHandler,
      clipboardReader: clipboardReader,
      shareHandler: shareHandler,
      onDiagnostic: _record,
    );
    _owner = owner;
    // 会话解析出的 peerId 优先于 activeHostPeerId：未启用 host scope 时
    // factory 会通过单连接回退打开应用，manager 的 activeHostPeerId 为空。
    _boundPeerId = peerId?.trim() ?? '';
    return owner;
  }

  /// 直接注入一个已构造的执行器（测试 seam）。
  String attachExecutor(
    MiniAppEffectExecutor executor, {
    String? ownerToken,
    String? peerId,
  }) {
    final owner = _nextOwner(ownerToken);
    if (_disposed) return owner;
    _executor?.dispose();
    _executor = executor;
    _owner = owner;
    _boundPeerId = peerId?.trim() ?? '';
    return owner;
  }

  /// 只解绑当前 owner；传了不匹配的 owner token 时是 no-op。
  void detach([String? ownerToken]) {
    if (ownerToken != null && ownerToken != _owner) return;
    _executor?.dispose();
    _executor = null;
    _owner = null;
    _boundPeerId = null;
  }

  String _nextOwner(String? explicit) {
    if (explicit != null && explicit.isNotEmpty) return explicit;
    return 'effect_owner_${++_ownerSeq}';
  }

  void _record(String code, String message) =>
      _recordLine('$code: $message');

  void _recordLine(String line) {
    if (_diagnostics.length >= 200) _diagnostics.removeAt(0);
    _diagnostics.add(line);
  }

  /// 出向帧也按同一个「会话 peer → activeHostPeerId」顺序解析主机，
  /// 避免入站按 session peer 过滤、回包却发到别的 peer（或空 peer）。
  Future<bool> _send(Map<String, dynamic> frame) {
    final override = _senderOverride;
    if (override != null) return override(frame);
    final bound = _expectedPeerId();
    final peer = bound.isNotEmpty
        ? bound
        : _resolvePeerId(_configuredPeerId);
    return PeerConnectionManager.instance.sendControl(peer, frame);
  }

  /// 期望 peer：优先当前绑定会话解析出的 peerId，再回退到构造注入 /
  /// `activeHostPeerId`。**为空时继续丢弃所有来源帧**，不退回照单全收。
  String _expectedPeerId() {
    final bound = _boundPeerId?.trim() ?? '';
    if (bound.isNotEmpty) return bound;
    return _fallbackPeerId().trim();
  }

  bool _isTrustedPeer(String peerId, String source) {
    final expected = _expectedPeerId();
    if (expected.isEmpty || peerId != expected) {
      _recordLine(
        'E_INPUT_INVALID: dropped $source from non-bound peer '
        '$peerId (expected $expected)',
      );
      return false;
    }
    return true;
  }

  void _onControl(PeerControlEvent event) {
    if (_disposed) return;
    // 复审 2：controlEvents 是所有已连接 peer 的广播，先按活跃主机过滤。
    if (!_isTrustedPeer(event.peerId, 'control frame')) return;
    final data = event.data;
    // pinned addendum §B：主机先回 `app_result{op:"effect.sync",result:{resent:n}}`。
    // 这只是同步 ack，不是 invoke 的最终结果，不能进 _pending / UI。
    if (isAppEffectSyncAck(data)) {
      final resent = appEffectSyncResentCount(data);
      _recordLine('effect.sync ack: resent=${resent ?? '?'}');
      return;
    }
    if (!isHostAppEffectFrame(data)) return;
    final executor = _executor;
    if (executor == null) {
      final requestId = data['request_id'];
      if (requestId is String && requestId.isNotEmpty) {
        unawaited(_rejectNoSession(requestId));
      }
      return;
    }
    unawaited(executor.handleControlFrame(data));
  }

  Future<void> _rejectNoSession(String requestId) async {
    try {
      await _send(buildAppEffectErrorFrame(
        requestId: requestId,
        code: kAppErrorInputInvalid,
        message: 'no active miniapp session for effect',
      ));
    } on Object catch (error) {
      if (_diagnostics.length >= 200) _diagnostics.removeAt(0);
      _diagnostics.add('E_OFFLINE: effect reject send failed: $error');
    }
  }

  void _onConnection(PeerConnectionEvent event) {
    if (_disposed) return;
    if (event.type != PeerConnectionEventType.connected) return;
    // 复审 2：别的 peer 连上不能触发本会话的 effect.sync。
    if (!_isTrustedPeer(event.peerId, 'connected event')) return;
    final executor = _executor;
    if (executor != null) unawaited(executor.syncAfterReconnect());
  }

  /// 供宿主屏 / 测试显式驱动一次重连同步。
  Future<bool> syncAfterReconnect() async =>
      await (_executor?.syncAfterReconnect() ?? Future<bool>.value(false));

  void dispose() {
    _disposed = true;
    _controlSub?.cancel();
    _connectionSub?.cancel();
    detach();
  }

  static String _resolvePeerId(String? explicit) {
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final manager = PeerConnectionManager.instance;
    final active = manager.activeHostPeerId?.trim() ?? '';
    if (active.isNotEmpty) return active;
    final connected = manager.connectedPeerIds;
    return connected.length == 1 ? connected.single : '';
  }
}

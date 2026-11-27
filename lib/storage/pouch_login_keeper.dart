import 'dart:async';

import 'package:flutter/foundation.dart';
import '../onboarding/gate_entry.dart';
import '../onboarding/gate_navigator.dart';
import '../onboarding/offline_entry.dart';
import '../services/route_gate.dart';
import '../peer/services/peer_connection_manager.dart';
import '../service_locator.dart';
import '../services/logger_service.dart';
import 'pouch_credential_store.dart';
import 'pouch_grant.dart';
import 'pouch_login.dart';
import 'pouch_login_client.dart';
import 'pouch_context_switcher.dart';
import 'pouch_session.dart';

typedef PouchRelogin = Future<PouchLoginGrant> Function({
  required String hostPeerId,
  required String pouchId,
  String? credential,
});

/// 主机重启后登录态只活在内存里。收到 `pouch_login_required` 时用同一只袋子再登一次。
///
/// 被拦下的那一帧不在这里重发。重新登录成功后 [relogged] 响一次，调用方重发自己的请求。
class PouchLoginKeeper {
  PouchLoginKeeper({
    required this.events,
    required this.readSession,
    required this.login,
    required this.persist,
    required this.install,
    required this.forgetSession,
    required this.clearChannel,
    required this.openChooser,
    this.releaseContext,
    this.credentials,
    this.log,
  });

  static final PouchLoginKeeper instance = PouchLoginKeeper.production();

  factory PouchLoginKeeper.production() {
    late final PouchLoginKeeper keeper;
    keeper = PouchLoginKeeper(
      events: PeerConnectionManager.instance.controlEvents,
      readSession: PouchSessionStore.readActive,
      login: ({required hostPeerId, required pouchId, String? credential}) =>
          requestPouchLogin(
        hostPeerId: hostPeerId,
        pouchId: pouchId,
        credential: credential,
      ),
      persist: (session) async {
        await PouchSessionStore(await PouchSessionStore.appFile())
            .save(session);
      },
      install: PouchContextSwitcher.install,
      forgetSession: () async {
        await PouchSessionStore(await PouchSessionStore.appFile()).forget();
      },
      clearChannel: PouchChannel.clear,
      credentials: PouchCredentialStore.instance,
      // 走 GateNavigator：它知道自己该去解锁页还是欢迎页，还带上「主机重启了」
      // 这个原因，解锁页才能解释为什么要输一次密码。
      // 还在门页或导航器还没起来时不抢导航：启动页自己的进门决策会读
      // passwordRequired，MyApp 里的 PouchReloginCoordinator 也会在离开门页时兜底。
      // 袋子被删除（passwordRequired == false）时同样必须能从主页退回门页。
      openChooser: () {
        final context = navigatorKey.currentContext;
        if (context == null || RouteGateObserver.onGate.value) return;
        final needsPassword = keeper.passwordRequired.value;
        unawaited(
          GateNavigator.go(
            context,
            hint: needsPassword
                ? const GateHint(unlockReason: UnlockReason.hostRestarted)
                : null,
          ),
        );
      },
      log: (message) => LoggerService().info(message, tag: 'PouchLoginKeeper'),
      releaseContext: PouchContextSwitcher.release,
    );
    return keeper;
  }

  final Stream<PeerControlEvent> events;
  final Future<PouchSession?> Function() readSession;
  final PouchRelogin login;
  final Future<void> Function(PouchSession session) persist;
  final PouchSessionInstall install;
  final Future<void> Function() forgetSession;
  final void Function() clearChannel;
  final void Function() openChooser;

  /// 袋子在主机上没了。生产环境拆掉本地上下文；测试默认空操作。
  final Future<void> Function()? releaseContext;

  /// 本机保存的设备凭据。为空表示这个环境不支持免密恢复（测试里不传即可）。
  final PouchCredentialStore? credentials;

  /// 重登过程的诊断日志。主机日志是 INFO 级且不含 App 侧因果链，这条链路
  /// 走坏时用户只看到「没有回复」，不写日志根本查不下去。
  final void Function(String message)? log;

  StreamSubscription<PeerControlEvent>? _sub;
  Future<void>? _inflight;
  final _relogged = StreamController<void>.broadcast();
  int _reloginGeneration = 0;

  /// 主机已经明确要密码。用户重新登录成功之前不再自动重试，否则每一帧被
  /// 拒都会再打一次密码接口，很快把主机的试错额度烧光。
  bool _needsUserPassword = false;

  /// 连续失败次数，用来退避。网络抖动时不要每 10 秒撞一次主机。
  int _failureCount = 0;
  DateTime? _retryNotBefore;

  static const _retryDelays = <Duration>[
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 16),
    Duration(seconds: 30),
    Duration(seconds: 60),
  ];

  /// 主机要求输密码、自动恢复已经走不通了。
  ///
  /// 冷启动的进门决策会读它：磁盘上的会话可能还没过期，但主机已经拒绝了，
  /// 这时不能进主页。登录页之外如果还停得住，提示条用它说明原因。
  final ValueNotifier<bool> _passwordRequired = ValueNotifier<bool>(false);

  ValueListenable<bool> get passwordRequired => _passwordRequired;

  /// 登录页（选主机 / 选袋子 / 输密码）还在树上的层数。
  ///
  /// 主机再要密码时如果把当前页 `pushNamedAndRemoveUntil` 掉，新页面一连上
  /// 又会收到 `pouch_login_required`，再推一次。页面和密码框就这样死循环。
  int _gateDepth = 0;

  /// 重新登录成功。不缓冲，错过的一方用 [reloginGeneration] 判断。
  Stream<void> get relogged => _relogged.stream;

  /// 成功重登的次数。用来避免在监听 [relogged] 之前就错过事件。
  int get reloginGeneration => _reloginGeneration;

  /// 等到一次比 [seenGeneration] 更新的重登，最多 8 秒。
  Future<void> waitForRelogin({
    required int seenGeneration,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (_reloginGeneration > seenGeneration) return;
    final done = Completer<void>();
    final sub = _relogged.stream.listen((_) {
      if (!done.isCompleted) done.complete();
    });
    try {
      if (_reloginGeneration > seenGeneration) return;
      await done.future.timeout(timeout);
    } finally {
      await sub.cancel();
    }
  }

  /// 登录页 `initState` 调用。和 [releaseGate] 成对。
  void retainGate() {
    _gateDepth += 1;
  }

  /// 登录页 `dispose` 调用。
  void releaseGate() {
    if (_gateDepth > 0) _gateDepth -= 1;
  }

  void _requestChooser() {
    if (_gateDepth > 0) return;
    openChooser();
  }

  /// 提示条上的「去登录」。
  void requestSignIn() {
    OfflineEntry.active.value = false;
    _requestChooser();
  }

  /// 密码登录成功了（登录页 / 手机认证页），提示条该收起来。
  void clearPasswordRequired() {
    _needsUserPassword = false;
    _failureCount = 0;
    _retryNotBefore = null;
    _passwordRequired.value = false;
    OfflineEntry.active.value = false;
  }

  void start() {
    _sub ??= events.listen(_onEvent);
  }

  void _onEvent(PeerControlEvent event) {
    if (event.type != 'pouch_login_required') return;
    // 已经让用户去输密码了。再自动试只会继续失败，还会触发主机限流。
    if (_needsUserPassword) return;
    final notBefore = _retryNotBefore;
    if (notBefore != null && DateTime.now().isBefore(notBefore)) return;
    if (_inflight != null) return;
    _inflight = _relogin(event).whenComplete(() => _inflight = null);
  }

  Future<void> _relogin(PeerControlEvent event) async {
    final session = await readSession();
    if (session == null || session.hostPeerId != event.peerId) {
      log?.call('主机 ${event.peerId} 要求重新登录，但本地登录态对不上，跳过');
      return;
    }
    if (session.pouchId.isEmpty) return;
    final credential = await _readCredential(session);
    final byCredential = (credential ?? '').isNotEmpty;
    log?.call(
      '主机要求重新登录：pouch=${session.pouchId}'
      '${byCredential ? '（设备凭据）' : ''}',
    );
    try {
      final grant = await login(
        hostPeerId: session.hostPeerId,
        pouchId: session.pouchId,
        credential: credential,
      );
      await _acceptGrant(session, grant);
    } on PouchCredentialRejected catch (error) {
      // 凭据过期、改过密码、解除过配对。删掉本机这张，用内存里的密码再试一次；
      // 没有密码就走登录页（host 回 password_required）。
      log?.call('设备凭据被拒绝：pouch=${session.pouchId} error=$error');
      await _dropCredential(session);
      try {
        final grant = await login(
          hostPeerId: session.hostPeerId,
          pouchId: session.pouchId,
        );
        await _acceptGrant(session, grant);
      } catch (retryError) {
        log?.call('重新登录失败：pouch=${session.pouchId} error=$retryError');
        await _handleFailure(session, retryError);
      }
    } catch (error) {
      log?.call('重新登录失败：pouch=${session.pouchId} error=$error');
      await _handleFailure(session, error);
    }
  }

  Future<bool> _isStillActive(PouchSession session) async {
    final current = await readSession();
    return current != null &&
        current.hostPeerId == session.hostPeerId &&
        current.pouchId == session.pouchId;
  }

  Future<void> _acceptGrant(PouchSession session, PouchLoginGrant grant) async {
    // 等待主机回包期间用户可能已经退出登录或切了袋子，不能把旧会话装回去。
    if (!await _isStillActive(session)) return;
    // 和冷启动的静默续期共用同一段：装会话、发新凭据，两边不能各写一份。
    await applyLoginGrant(
      session: session,
      grant: grant,
      persist: persist,
      install: install,
      saveCredential: ({
        required String hostPeerId,
        required String pouchId,
        required String credential,
        required int expiresAtMs,
      }) =>
          _saveCredential(session, credential, expiresAtMs),
    );
    _reloginGeneration += 1;
    _needsUserPassword = false;
    _failureCount = 0;
    _retryNotBefore = null;
    _passwordRequired.value = false;
    OfflineEntry.active.value = false;
    log?.call('重新登录成功：pouch=${session.pouchId}');
    if (!_relogged.isClosed) _relogged.add(null);
  }

  Future<void> _handleFailure(PouchSession session, Object error) async {
    // 退出登录或切袋子期间，在途重登请求返回失败不能再亮黄条或抢导航。
    if (!await _isStillActive(session)) return;
    // 主机不认这只袋子（主机重建过、活动袋子换成了别的）。本地那张还没
    // 过期的登录是废的：留着它，重新装回来的每一帧依旧会被主机丢掉，
    // 界面一片空白，也没人去登录页 —— 用户只看到「没有回复」。所以这里
    // 必须先认「袋子没了」，再看登录是否过期。
    if (_pouchGone(error)) {
      await forgetSession();
      await _dropCredential(session);
      clearChannel();
      await releaseContext?.call();
      _needsUserPassword = false;
      _failureCount = 0;
      _retryNotBefore = null;
      _passwordRequired.value = false;
      _requestChooser();
      return;
    }
    // 主机重启后不认磁盘上那张还没过期的登录。沿用它的话，模型名单这类
    // 密封请求会被丢掉，界面一直是空的。要密码就回登录页，同时让顶部的
    // 提示条说明原因。
    if (error is PouchPasswordRequired) {
      log?.call('需要重新输入主机密码：pouch=${session.pouchId}，转到登录页');
      clearChannel();
      _needsUserPassword = true;
      _failureCount = 0;
      _retryNotBefore = null;
      _passwordRequired.value = true;
      _requestChooser();
      return;
    }
    _scheduleRetry();
    final existing = await readSession();
    final now = DateTime.now().millisecondsSinceEpoch;
    if (existing != null && existing.isLoggedIn(now)) {
      install(existing);
    }
  }

  void _scheduleRetry() {
    _failureCount = _failureCount >= _retryDelays.length
        ? _retryDelays.length
        : _failureCount + 1;
    final delay = _retryDelays[_failureCount - 1];
    _retryNotBefore = DateTime.now().add(delay);
    log?.call('重新登录失败，${delay.inSeconds} 秒后再试');
  }

  Future<String?> _readCredential(PouchSession session) async {
    final store = credentials;
    if (store == null) return null;
    final saved = await store.readValid(
      hostPeerId: session.hostPeerId,
      pouchId: session.pouchId,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    if (saved == null) return null;
    return saved.credential;
  }

  Future<void> _saveCredential(
    PouchSession session,
    String credential,
    int expiresAtMs,
  ) async {
    final store = credentials;
    if (store == null) return;
    await store.save(
      hostPeerId: session.hostPeerId,
      pouchId: session.pouchId,
      credential: credential,
      expiresAtMs: expiresAtMs,
    );
  }

  Future<void> _dropCredential(PouchSession session) async {
    final store = credentials;
    if (store == null) return;
    await store.delete(session.hostPeerId);
  }
}

bool _pouchGone(Object error) => error.toString().contains('没有这只袋子');

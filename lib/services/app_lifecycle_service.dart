import 'dart:async';
import 'package:flutter/widgets.dart';
import '../storage/runtime_mirror_service.dart';
import 'logger_service.dart';
import 'diagnostic_log_service.dart';
import '../task/services/scheduled_task_service.dart';
import '../peer/pouch_duties.dart';
import '../peer/services/peer_connection_manager.dart';
import 'event/event_bus.dart';
import 'event/event_scope.dart';
import 'local_user_identity.dart';

/// Global singleton that observes the app lifecycle and tracks which
/// chat channel the user is currently viewing.
class AppLifecycleService with WidgetsBindingObserver {
  static final AppLifecycleService _instance = AppLifecycleService._internal();
  factory AppLifecycleService() => _instance;
  AppLifecycleService._internal();

  bool _observing = false;

  /// Whether the app is currently in the foreground.
  bool isInForeground = true;

  /// The channel ID the user is currently viewing, or null.
  String? activeChannelId;

  /// Timestamp (milliseconds since epoch) when the app entered background.
  int? _backgroundedAtMs;

  /// Broadcasts resume events with the duration spent in background.
  final StreamController<Duration> _onResumeController =
      StreamController<Duration>.broadcast();

  /// 进入后台或锁屏。用来把袋子登录密钥从内存清掉。
  final StreamController<void> _onLockController =
      StreamController<void>.broadcast();

  Stream<void> get onLock => _onLockController.stream;

  /// Stream that fires when the app resumes from background,
  /// carrying the duration it was backgrounded.
  Stream<Duration> get onResume => _onResumeController.stream;

  final StreamController<String?> _activeChannelController =
      StreamController<String?>.broadcast();

  /// Fires whenever [setActiveChannel] changes the viewed channel.
  Stream<String?> get onActiveChannelChanged => _activeChannelController.stream;

  /// Start observing the app lifecycle. Safe to call multiple times.
  void init() {
    if (_observing) return;
    _observing = true;
    WidgetsBinding.instance.addObserver(this);
  }

  /// Set the active channel (call from ChatScreen).
  void setActiveChannel(String? channelId) {
    if (activeChannelId == channelId) return;
    activeChannelId = channelId;
    if (!_activeChannelController.isClosed) {
      _activeChannelController.add(channelId);
    }
  }

  /// Returns true when the notification should be suppressed:
  /// the app is in the foreground AND the user is viewing this exact channel.
  bool shouldSuppressNotification(String channelId) {
    return isInForeground && activeChannelId == channelId;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _emitLifecycleEvent(state);
    isInForeground = state == AppLifecycleState.resumed;

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      // 切后台：debounce 里待写的会话镜像立即落盘，不等计时器。
      unawaited(RuntimeMirrorService.instance.flushPendingSessions());
      // 批量日志同理：2 秒定时器在系统挂起后不会再触发，退出前的最后
      // 几条错误必须在这里落盘。fire-and-forget，绝不阻塞生命周期回调。
      unawaited(LoggerService().flush());
      unawaited(DiagnosticLogService.instance.flush());
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (_backgroundedAtMs == null && !_onLockController.isClosed) {
        _onLockController.add(null);
      }
    }
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      // Record when the app entered background (only on the first transition).
      _backgroundedAtMs ??= DateTime.now().millisecondsSinceEpoch;
      // 客户端没有时钟。主机上的时钟不随进后台停。
      if (PouchDuties.schedulerFollowsAppBackground(PouchDutyState.isHost)) {
        ScheduledTaskService().pauseScheduler();
      }
    } else if (state == AppLifecycleState.resumed && _backgroundedAtMs != null) {
      final duration = Duration(
        milliseconds: DateTime.now().millisecondsSinceEpoch - _backgroundedAtMs!,
      );
      _backgroundedAtMs = null;
      _onResumeController.add(duration);
      if (PouchDuties.schedulerFollowsAppBackground(PouchDutyState.isHost)) {
        ScheduledTaskService().resumeScheduler();
      }
      // 立即恢复 P2P 连接（手机亮屏后不等心跳周期）。
      // 传入后台时长：较久后台后强制刷新可能已半开的陈旧连接。
      PeerConnectionManager.instance.resumeAll(backgroundedFor: duration);
    }
  }

  /// 投射 `system.app.lifecycle`（poll_only，无订阅方时只进审计日志）。
  ///
  /// 事件系统不可用时静默失败——生命周期处理不能被事件系统拖累。
  void _emitLifecycleEvent(AppLifecycleState state) {
    try {
      final foreground = state == AppLifecycleState.resumed;
      EventBus.instance.emitSystem(
        systemDomain: 'system',
        type: 'system.app.lifecycle',
        payload: {
          'summary': foreground ? '应用进入前台' : '应用进入后台',
          'state': foreground ? 'foreground' : 'background',
        },
        scope: EventScope(ownerId: LocalUserIdentity.id),
      );
    } catch (_) {
      // ignore: 事件系统未就绪 / 类型未注册
    }
  }

  void dispose() {
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
      _observing = false;
    }
    _onResumeController.close();
    _onLockController.close();
    _activeChannelController.close();
  }
}

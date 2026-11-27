import 'dart:async';

/// 主机已经要求重新登录时，确保应用停在门页而不是留在主界面。
///
/// 和 [AppLockCoordinator] 同构：同时响应「需要密码」与「路由离开门页」两个信号。
/// 不论是因为冷启动竞态进了主页、从应用锁返回、还是在主页使用途中主机重启，
/// 只要主机要求重新登录且不在门页（也非用户主动离线进入），就退出到登录页。
class PouchReloginCoordinator {
  PouchReloginCoordinator({
    required this.passwordRequired,
    required this.onGate,
    required this.offlineEntry,
    required this.openGate,
    required this.schedule,
  });

  final bool Function() passwordRequired;

  /// 根导航栈顶是不是门页（登录 / 解锁 / 启动页 / 锁屏本身）。
  final bool Function() onGate;

  /// 用户在解锁页主动选了「先进主页（离线）」。
  final bool Function() offlineEntry;

  /// 切回门页。返回时说明本次进门导航已经完成。
  final Future<void> Function() openGate;

  /// 把导航延到下一帧执行，避免在 Navigator `didPush` / `didPop` 同步通知
  /// 期间重入路由栈。
  final void Function(void Function() task) schedule;

  bool _scheduled = false;
  bool _navigating = false;

  bool get _shouldLeave => passwordRequired() && !onGate() && !offlineEntry();

  /// 状态或路由变化时调用。
  void check() {
    if (_navigating || _scheduled || !_shouldLeave) return;
    _scheduled = true;
    schedule(() {
      _scheduled = false;
      unawaited(_run());
    });
  }

  Future<void> _run() async {
    if (_navigating || !_shouldLeave) return;
    _navigating = true;
    try {
      await openGate();
    } catch (_) {
      // 导航异常不能让守卫永久锁死，下次状态或路由变化时还能再试。
    } finally {
      _navigating = false;
    }
  }
}

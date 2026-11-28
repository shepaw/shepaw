import 'dart:async';

import 'package:flutter/material.dart';

import '../peer/models/paired_peer.dart';
import '../peer/pairing_endpoints.dart';
import '../peer/services/peer_connection_manager.dart';
import '../peer/services/peer_storage_service.dart';
import '../services/cli_host.dart';
import '../services/cli_pouch.dart';
import '../services/logger_service.dart';
import '../storage/pouch_credential_store.dart';
import '../storage/pouch_context_switcher.dart';
import '../storage/pouch_session.dart';
import '../utils/platform_utils.dart';
import 'credential_restore.dart';
import 'gate_entry.dart';
import 'host_entry.dart';
import 'host_install_controller.dart';
import 'host_install_screen.dart';
import 'known_host_store.dart';
import 'phone_host_store.dart';

/// 调用方带过来的上下文。比如 keeper 把人带到解锁页时，要说是主机重启了。
class GateHint {
  const GateHint({this.unlockReason});

  final UnlockReason? unlockReason;
}

/// 所有「进门」的唯一入口：Splash、退出登录、keeper 要密码、切换主机之后。
///
/// 它只负责三件事：把 [resolveGate] 需要的输入收齐、把结果记下来、然后离开
/// 当前页。判断本身在那个纯函数里，改判断请改那里，别在这里加分支。
class GateNavigator {
  /// [minDisplay] 用来避免启动页闪一下：离开当前页之前至少等这么久。
  static Future<void> go(
    BuildContext context, {
    GateHint? hint,
    Duration minDisplay = Duration.zero,
    ValueNotifier<GatePhase>? phase,
    HostInstallController? install,
    Duration inPlaceBudget = const Duration(seconds: 2),
  }) async {
    final started = DateTime.now();
    final isDesktop = isDesktopPlatform;
    final session = await PouchSessionStore.readActive();
    final host = session == null
        ? null
        : await PeerStorageService().getPeerById(session.hostPeerId);
    final mode = await HostModeStore.read();
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    // 手机没有本机 shepaw。
    final LocalCliStatus cliStatus;
    final CliHostEndpoint? cli;
    if (isDesktop) {
      cliStatus = await CliHost.probe();
      cli = await CliHost.detect();
    } else {
      cliStatus = LocalCliStatus.notInstalled;
      cli = null;
    }

    // 只有「主机就是这台电脑」时才问密码状态。`shepaw password status` 只读
    // 磁盘，不依赖 Hub 在跑——新电脑上 Hub 恰恰起不来（要先有袋子），正是
    // 要靠它问出「还没设过密码」。问不到（超时 / 抛错）留 null，交给决策表。
    // mode 还是 unset 且 CLI 没跑时决策表只回 GoWelcome / 远端那几行，这一问
    // 的结果用不上，别在冷启动里白跑一次 CLI。
    bool? localPasswordSet;
    final needPasswordStatus = isDesktop &&
        mode != HostMode.remote &&
        (mode == HostMode.thisComputer || cliStatus == LocalCliStatus.running);
    if (needPasswordStatus) {
      String? binary;
      try {
        binary = cli?.binary ?? await CliHost.resolveBinary();
        if (binary != null) {
          // 新装的 CLI 冷启动（Windows 首次扫盘、PBKDF2）可能比 3 秒慢；
          // 这里超时就等于「没问出来」，会把首次装机又推回「准备主机」死锁。
          // 进程本身给 10 秒，外层再留 2 秒覆盖 Process.start / 解码。
          localPasswordSet = await CliPouch.passwordIsSet(binary)
              .timeout(const Duration(seconds: 12));
        }
      } catch (error) {
        LoggerService().warning(
          'pouch password status failed: $error',
          tag: 'Gate',
        );
      }
      // 问不出密码状态时**不猜**，再问一次本机有没有袋子（account list 也是
      // 纯文件读取）。空名单说明是新电脑，必须去建袋子：Hub 缺 active_pouch
      // 时「准备主机」永远起不来。有袋子时保持 null，交给准备主机把 Hub 拉起来
      // ——那台机器有 active_pouch，起得来。Hub 已经在跑时不抢规则 11 的判断。
      if (localPasswordSet == null &&
          binary != null &&
          cliStatus != LocalCliStatus.running) {
        try {
          final noPouch = await CliPouch.hasNoPouch(binary)
              .timeout(const Duration(seconds: 10));
          if (noPouch) localPasswordSet = false;
        } catch (error) {
          LoggerService().warning(
            'pouch account list failed: $error',
            tag: 'Gate',
          );
        }
      }
    }

    final credentialValid = session != null &&
        await PouchCredentialStore.instance.readValid(
              hostPeerId: session.hostPeerId,
              pouchId: session.pouchId,
              nowMs: nowMs,
            ) !=
            null;

    final selected = await KnownHostStore.lastSelectedId();
    final rememberedHostId = (selected != null && selected.isNotEmpty)
        ? selected
        : (isDesktop ? session?.hostPeerId : await PhoneHostStore.read());

    final entry = resolveGate(
      isDesktop: isDesktop,
      mode: mode,
      cli: cliStatus,
      localPasswordSet: localPasswordSet,
      session: session,
      credentialValid: credentialValid,
      rememberedHostId: rememberedHostId,
      nowMs: nowMs,
      localCliFingerprint: cli?.fingerprint,
      sessionHostFingerprint: host?.fingerprint,
      // 带解锁原因（例如主机重启）进来时，磁盘上的未过期会话已被主机拒绝，
      // 必须忽略它，避免在 /home 上再次推 /home 触发双 PlatformMenuBar 断言。
      requireRelogin: hint?.unlockReason != null,
    );

    final record = entry.recordMode;
    if (record != null) await HostModeStore.write(record);
    if (!context.mounted) return;
    LoggerService().info(
      'gate ${entry.runtimeType} mode=$mode cli=$cliStatus '
      'passwordSet=$localPasswordSet credential=$credentialValid',
      tag: 'Gate',
    );

    await _hold(context, started, minDisplay);
    if (!context.mounted) return;
    await _dispatch(
      context,
      entry,
      cli: cli,
      cliStatus: cliStatus,
      session: session,
      host: host,
      hint: hint,
      phase: phase,
      install: install,
      inPlaceBudget: inPlaceBudget,
    );
  }

  static Future<void> _hold(
    BuildContext context,
    DateTime started,
    Duration minDisplay,
  ) async {
    final elapsed = DateTime.now().difference(started);
    if (elapsed >= minDisplay) return;
    await Future<void>.delayed(minDisplay - elapsed);
  }

  static Future<void> _dispatch(
    BuildContext context,
    GateEntry entry, {
    required CliHostEndpoint? cli,
    required LocalCliStatus cliStatus,
    required PouchSession? session,
    required PairedPeer? host,
    GateHint? hint,
    ValueNotifier<GatePhase>? phase,
    HostInstallController? install,
    Duration inPlaceBudget = const Duration(seconds: 2),
  }) async {
    switch (entry) {
      case GoHome():
        await _enterHome(context, session: session, cli: cli, host: host);

      case TryRestore(:final hostPeerId, :final fallback):
        final result = await productionCredentialRestore(cli: cli)
            .run(hostPeerId: hostPeerId);
        if (!context.mounted) return;
        switch (result) {
          case RestoreResult.restored:
            _replace(context, '/home');
          case RestoreResult.rejected:
            await _unlock(
              context,
              hostPeerId: hostPeerId,
              reason: UnlockReason.credentialRejected,
              cli: cli,
            );
          case RestoreResult.unreachable:
            await _unlock(
              context,
              hostPeerId: hostPeerId,
              reason: hint?.unlockReason ?? UnlockReason.expired,
              cli: cli,
            );
          case RestoreResult.none:
            await _dispatch(
              context,
              fallback,
              cli: cli,
              cliStatus: cliStatus,
              session: session,
              host: host,
              hint: hint,
              phase: phase,
              install: install,
              inPlaceBudget: inPlaceBudget,
            );
        }

      case GoWelcome():
        _replace(context, '/welcome');

      case GoHostInstall(:final reason):
        await _hostInstall(
          context,
          reason: reason,
          cli: cli,
          cliStatus: cliStatus,
          session: session,
          host: host,
          hint: hint,
          phase: phase,
          install: install,
          inPlaceBudget: inPlaceBudget,
        );

      case GoCreatePassword():
        _replace(context, '/create-password');

      case GoUnlock(:final hostPeerId, :final reason):
        await _unlock(
          context,
          hostPeerId: hostPeerId,
          reason: hint?.unlockReason ?? reason,
          cli: cli,
        );
    }
  }

  /// 桌面本机主机的 peer id 要等配对之后才有。
  static Future<String> _localHostId(CliHostEndpoint? cli) async {
    if (cli == null) return '';
    try {
      return (await CliHost.ensurePaired(cli)).id;
    } catch (error) {
      LoggerService().warning('ensurePaired failed: $error', tag: 'Gate');
      return '';
    }
  }

  static Future<void> _unlock(
    BuildContext context, {
    required String hostPeerId,
    required UnlockReason reason,
    required CliHostEndpoint? cli,
  }) async {
    final requested = hostPeerId.trim();
    final local = requested.isEmpty;
    final id = local ? await _localHostId(cli) : requested;
    if (id.isNotEmpty) {
      await KnownHostStore.remember(
        peerId: id,
        name: '',
        local: local,
      );
    }
    if (!context.mounted) return;
    _replace(
      context,
      '/unlock',
      arguments: UnlockArgs(
        hostPeerId: id,
        reason: reason,
        localHost: local,
      ),
    );
  }

  /// 登录态还有效：先把本机主机的地址收回环，再进主页。
  static Future<void> _enterHome(
    BuildContext context, {
    required PouchSession? session,
    required CliHostEndpoint? cli,
    required PairedPeer? host,
  }) async {
    final id = (host?.id ?? session?.hostPeerId ?? '').trim();
    if (id.isNotEmpty) {
      await KnownHostStore.remember(
        peerId: id,
        name: host?.deviceName ?? '',
        local:
            cli != null && sameFingerprint(cli.fingerprint, host?.fingerprint),
      );
    }
    if (cli != null && sameFingerprint(cli.fingerprint, host?.fingerprint)) {
      try {
        await CliHost.attach(cli);
      } on HostUnresponsiveException {
        if (!context.mounted) return;
        _replace(
          context,
          '/unlock',
          arguments: UnlockArgs(hostPeerId: id),
        );
        return;
      }
    } else if (session != null) {
      await PouchContextSwitcher.install(session);
      if (host != null) {
        unawaited(
          PeerConnectionManager.instance.connectToPeer(host).catchError(
            (Object error, StackTrace stack) {
              LoggerService().warning(
                'host connect failed: $error',
                tag: 'Gate',
              );
            },
          ),
        );
      }
    }
    if (!context.mounted) return;
    _replace(context, '/home');
  }

  static Future<void> _hostInstall(
    BuildContext context, {
    required HostInstallReason reason,
    required CliHostEndpoint? cli,
    required LocalCliStatus cliStatus,
    required PouchSession? session,
    required PairedPeer? host,
    GateHint? hint,
    ValueNotifier<GatePhase>? phase,
    HostInstallController? install,
    Duration inPlaceBudget = const Duration(seconds: 2),
  }) async {
    if (reason == HostInstallReason.unresponsive) {
      _replace(
        context,
        '/unlock',
        arguments: UnlockArgs(
          hostPeerId: (host?.id ?? session?.hostPeerId ?? '').trim(),
        ),
      );
      return;
    }
    final controller = install ??
        HostInstallController(
          reason: reason == HostInstallReason.firstInstall
              ? HostInstallReason.firstInstall
              : HostInstallReason.notRunning,
          log: (message) => LoggerService().info(message, tag: 'HostInstall'),
        );
    phase?.value = GatePhase.startingHost;
    unawaited(controller.start());
    final deadline = DateTime.now().add(inPlaceBudget);
    while (!controller.done &&
        controller.failedStep == null &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!context.mounted) return;
    if (!controller.done && controller.failedStep == null) {
      _replaceHostInstall(context, controller);
      return;
    }
    if (controller.done) {
      await go(context, hint: hint, minDisplay: Duration.zero);
      return;
    }
    _replaceHostInstall(context, controller);
  }

  static void _replaceHostInstall(
    BuildContext context,
    HostInstallController controller,
  ) {
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/host-install'),
        builder: (_) => HostInstallScreen(controller: controller),
      ),
      (_) => false,
    );
  }
}

void _replace(BuildContext context, String route, {Object? arguments}) {
  // 清空整条根路由栈：如果从 [/home, 子页面] 被 keeper 带去解锁页，只替换栈顶会把
  // 旧 /home（以及其中的 PlatformMenuBar）留在栈底，重新登录后会再次撞锁。
  Navigator.of(context, rootNavigator: true).pushNamedAndRemoveUntil(
    route,
    (_) => false,
    arguments: arguments,
  );
}

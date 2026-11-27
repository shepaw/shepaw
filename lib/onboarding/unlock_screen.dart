import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../peer/models/paired_peer.dart';
import '../services/logger_service.dart';
import '../storage/pouch_login_keeper.dart';
import '../utils/platform_utils.dart';
import 'gate_controller.dart';
import 'gate_navigator.dart';
import 'gate_pouch.dart';
import 'gate_entry.dart';
import 'forgot_password.dart';
import 'host_entry.dart';
import 'known_host_store.dart';
import 'offline_entry.dart';
import 'phone_host_store.dart';
import 'gate_errors.dart';
import 'welcome_screen.dart';
import 'widgets/gate_widgets.dart';

/// 两端共用的解锁页：只有一个主机密码框。
///
/// 一台主机只有一只袋子，所以袋子在界面上不出现 —— 它在 [GateController] 里
/// 推出来，只在欢迎语里露个名字。以前桌面和手机各有三个不同的袋子页，
/// 这里合成一个。
class UnlockScreen extends StatefulWidget {
  const UnlockScreen({super.key, this.args, this.deps});

  final UnlockArgs? args;

  /// 测试注入。生产走 [GateDeps.production]。
  final GateDeps? deps;

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final _password = TextEditingController();
  final _focus = FocusNode();
  late final GateController _gate;
  UnlockArgs? _args;

  /// 路由带进来的那份参数。用户在页内换过主机之后，重建不能再把它套回去。
  UnlockArgs? _appliedRouteArgs;
  bool _argsRead = false;
  bool _entered = false;
  bool _userPicked = false;
  List<KnownHost> _hosts = const [];
  String _rememberedId = '';
  String _rememberedName = '';

  @override
  void initState() {
    super.initState();
    PouchLoginKeeper.instance.retainGate();
    _gate = GateController(deps: widget.deps ?? GateDeps.production());
    _gate.addListener(_onChanged);
    unawaited(_loadHosts());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _readArgs();
  }

  @override
  void didUpdateWidget(covariant UnlockScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 同一条路由上参数换了（比如 keeper 换了一台主机）要重新认一遍。
    if (widget.args != oldWidget.args) _readArgs();
  }

  void _readArgs() {
    final raw = ModalRoute.of(context)?.settings.arguments;
    final next = raw is UnlockArgs ? raw : widget.args;
    if (next == null) return;
    if (identical(_appliedRouteArgs, next)) return;
    _appliedRouteArgs = next;
    _argsRead = true;
    _args = next;
    if (next.awaitingHost) {
      _gate.thisComputer = false;
      return;
    }
    _gate.thisComputer = next.localHost || next.hostPeerId.isEmpty;
    unawaited(_gate.load(next.hostPeerId));
  }

  Future<void> _loadHosts() async {
    List<KnownHost> hosts;
    try {
      hosts = await KnownHostStore.read();
    } catch (_) {
      hosts = const [];
    }
    if (!mounted) return;
    setState(() => _hosts = hosts);
    final args = _args;
    if (_userPicked || args == null || !args.awaitingHost) return;
    if (_gate.hostPeerId.isNotEmpty || hosts.isEmpty) return;
    await _selectHost(hosts.first);
  }

  void _onChanged() {
    if (!mounted) return;
    final id = _gate.hostPeerId.trim();
    final name = _gate.peer?.deviceName.trim() ?? '';
    if (id.isNotEmpty &&
        (id != _rememberedId || (name.isNotEmpty && name != _rememberedName))) {
      _rememberedId = id;
      if (name.isNotEmpty) _rememberedName = name;
      unawaited(_rememberCurrent(id, name));
    }
    // 主机连上之后凭据续期成功，不用用户再点一次。
    if (_gate.restored && !_entered) {
      _entered = true;
      Navigator.of(context).pushReplacementNamed('/home');
      return;
    }
    setState(() {});
  }

  Future<void> _rememberCurrent(String id, String name) async {
    try {
      final local = _gate.thisComputer;
      final hosts = await KnownHostStore.remember(
        peerId: id,
        name: name,
        local: local,
      );
      if (!mounted || _gate.hostPeerId != id) {
        if (mounted) setState(() => _hosts = hosts);
        return;
      }
      if (!local) await PhoneHostStore.write(id);
      if (!mounted) return;
      setState(() => _hosts = hosts);
    } catch (error) {
      LoggerService().warning('remember host failed: $error', tag: 'Gate');
    }
  }

  @override
  void dispose() {
    PouchLoginKeeper.instance.releaseGate();
    _gate.removeListener(_onChanged);
    _gate.dispose();
    _password.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context);
    if (_gate.busy || _gate.locked) return;
    final password = _password.text;
    if (password.length < 6) {
      setState(() {});
      return;
    }
    final ok = await _gate.submitPassword(password);
    if (!mounted) return;
    if (ok) {
      _entered = true;
      Navigator.of(context).pushReplacementNamed('/home');
      return;
    }
    _password.clear();
    _focus.requestFocus();
    LoggerService().info('unlock failed: ${_gate.error?.kind}', tag: 'Gate');
    setState(() {});
    if (_gate.error?.kind == GateErrorKind.wrongPassword) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.unlock_wrongPassword)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final args = _args;
    final scheme = Theme.of(context).colorScheme;
    final host = _gate.peer;
    final hostName = host?.deviceName ?? '';
    final reason = args?.reason ?? UnlockReason.expired;
    final locked = _gate.lockedFor;
    final error = _gate.error;
    final chosen =
        args != null && (!args.awaitingHost || _gate.hostPeerId.isNotEmpty);
    final offline = chosen && _gate.reach == HostReachability.offline;
    // 离线卡片已经说明连不上。再写一行「连不上主机」会和卡片、状态行叠在一起。
    final looseError = error != null &&
        error.kind != GateErrorKind.credentialRejected &&
        !(offline && error.kind == GateErrorKind.unreachable);

    return PopScope(
      canPop: false,
      child: GateScaffold(
        avatar: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Image.asset(
            'assets/images/shepaw_icon.png',
            width: 72,
            height: 72,
          ),
        ),
        title: chosen ? _welcome(l10n) : l10n.welcome_title,
        subtitle: chosen ? null : l10n.welcome_desktopIntro,
        body: [
          Center(
            child: _HostMenu(
              hosts: _hosts,
              currentId: _gate.hostPeerId,
              hostName: hostName.isEmpty ? l10n.appTitle : hostName,
              status: chosen ? _gate.reach : null,
              thisComputer: _gate.thisComputer,
              offerThisComputer: offerThisComputer(
                isDesktop: isDesktopPlatform,
                hosts: _hosts,
              ),
              enabled: !_gate.busy,
              onHost: _selectHost,
              onThisComputer: _useThisComputer,
              onConnect: _connectAnother,
            ),
          ),
          if (chosen && _reasonText(l10n, reason) != null) ...[
            const SizedBox(height: 16),
            _ReasonBar(text: _reasonText(l10n, reason)!),
          ],
          if (offline) ...[
            const SizedBox(height: 16),
            GateStatusCard(
              title: _gate.thisComputer
                  ? l10n.hostOffline_local
                  : l10n.hostOffline_remote(hostName),
              primaryLabel: l10n.gate_retry,
              onPrimary: () => _gate.retryConnect(),
              detail: error?.detail,
            ),
          ],
          if (chosen) ...[
            const SizedBox(height: 20),
            PasswordField(
              controller: _password,
              focusNode: _focus,
              autofocus: true,
              enabled: !_gate.busy && locked == null,
              shakeKey: _gate.shakeKey,
              onSubmitted: (_) => _submit(),
            ),
            if (looseError) ...[
              const SizedBox(height: 12),
              Text(
                gateErrorTitle(l10n, error),
                style: TextStyle(color: scheme.error),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _gate.busy || locked != null ? null : _submit,
              child: Text(_buttonLabel(l10n, locked)),
            ),
            if (offline && _gate.pouch != null)
              TextButton(
                onPressed: _gate.busy ? null : _enterOffline,
                child: Text(l10n.gate_enterOffline),
              ),
          ],
        ],
        footer: chosen
            ? Center(
                child: TextButton(
                  onPressed: _gate.busy ? null : _forgot,
                  child: Text(l10n.unlock_forgot),
                ),
              )
            : null,
      ),
    );
  }

  String _welcome(AppLocalizations l10n) {
    final name = welcomeName(_gate.pouchName);
    return name.isEmpty
        ? l10n.unlock_welcomeBackPlain
        : l10n.unlock_welcomeBack(name);
  }

  String _buttonLabel(AppLocalizations l10n, Duration? locked) {
    if (locked != null) {
      return l10n.unlock_lockedCountdown(locked.inSeconds.toString());
    }
    return _gate.busy ? l10n.unlock_entering : l10n.unlock_enter;
  }

  String? _reasonText(AppLocalizations l10n, UnlockReason reason) {
    switch (reason) {
      case UnlockReason.expired:
      case UnlockReason.switched:
        return null;
      case UnlockReason.credentialRejected:
        return l10n.unlock_whyCredential;
      case UnlockReason.hostRestarted:
        return l10n.unlock_whyRestarted;
      case UnlockReason.inviteInvalid:
        return l10n.unlock_whyInvite;
    }
  }

  Future<void> _forgot() async {
    await showForgotPassword(
      context,
      localHost: _gate.thisComputer,
      hostPeerId: _gate.hostPeerId,
    );
  }

  /// 主机连不上但本机有缓存：先看东西，连上了自动续期。
  Future<void> _enterOffline() async {
    OfflineEntry.active.value = true;
    if (!mounted) return;
    await Navigator.of(context).pushReplacementNamed('/home');
  }

  Future<void> _selectHost(KnownHost host) async {
    _userPicked = true;
    _password.clear();
    _entered = false;
    _argsRead = true;
    _args = UnlockArgs(
      hostPeerId: host.peerId,
      reason: UnlockReason.switched,
      localHost: host.local,
    );
    _gate.thisComputer = host.local;
    if (mounted) setState(() {});
    try {
      await HostModeStore.write(
        host.local ? HostMode.thisComputer : HostMode.remote,
      );
      if (!host.local) await PhoneHostStore.write(host.peerId);
    } catch (error) {
      LoggerService().warning('switch host failed: $error', tag: 'Gate');
    }
    if (!mounted) return;
    await _gate.load(host.peerId);
  }

  /// 第一次把主机放在这台电脑上。后面的安装、设密码仍走原来的进门判断。
  Future<void> _useThisComputer() async {
    _userPicked = true;
    try {
      await HostModeStore.write(HostMode.thisComputer);
    } catch (error) {
      LoggerService().warning('choose local host failed: $error', tag: 'Gate');
    }
    if (!mounted) return;
    await GateNavigator.go(context);
  }

  /// 连一台还没记过的主机。桌面粘贴加入链接；手机去扫码（也可以再粘贴）。
  Future<void> _connectAnother() async {
    _userPicked = true;
    if (!isDesktopPlatform) {
      await Navigator.of(context).pushReplacementNamed('/welcome');
      return;
    }
    final peer = await Navigator.of(context).push<PairedPeer>(
      MaterialPageRoute<PairedPeer>(
        builder: (_) => const ConnectRemoteView(popOnPaired: true),
      ),
    );
    if (!mounted) return;
    List<KnownHost> hosts;
    try {
      hosts = await KnownHostStore.read();
    } catch (_) {
      hosts = _hosts;
    }
    if (!mounted) return;
    setState(() => _hosts = hosts);
    if (peer == null) return;
    await _selectHost(
      KnownHost(
        peerId: peer.id,
        name: peer.deviceName,
        local: false,
        usedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }
}

/// 当前主机，点开是以前连过的主机，最后一项是「去连接」。
class _HostMenu extends StatelessWidget {
  const _HostMenu({
    required this.hosts,
    required this.currentId,
    required this.hostName,
    required this.status,
    required this.thisComputer,
    required this.offerThisComputer,
    required this.enabled,
    required this.onHost,
    required this.onThisComputer,
    required this.onConnect,
  });

  final List<KnownHost> hosts;
  final String currentId;
  final String hostName;
  final HostReachability? status;
  final bool thisComputer;
  final bool offerThisComputer;
  final bool enabled;
  final ValueChanged<KnownHost> onHost;
  final VoidCallback onThisComputer;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final entries = hostMenuEntries(
      hosts: hosts,
      offerThisComputer: offerThisComputer,
    );
    final reach = status;
    return MenuAnchor(
      alignmentOffset: const Offset(0, 6),
      style: MenuStyle(
        minimumSize: WidgetStateProperty.all(const Size(240, 0)),
      ),
      menuChildren: [
        for (var i = 0; i < entries.length; i++) ...[
          if (entries[i].kind == HostMenuKind.connect && i > 0) const Divider(),
          _item(context, l10n, entries[i]),
        ],
      ],
      builder: (context, controller, child) {
        return Material(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: !enabled
                ? null
                : () {
                    if (controller.isOpen) {
                      controller.close();
                    } else {
                      controller.open();
                    }
                  },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (reach == null)
                    Text(
                      l10n.unlock_chooseHost,
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  else
                    HostStatusPill(
                      hostName: hostName,
                      status: reach,
                      thisComputer: thisComputer,
                    ),
                  Icon(
                    Icons.arrow_drop_down,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _item(
      BuildContext context, AppLocalizations l10n, HostMenuEntry entry) {
    switch (entry.kind) {
      case HostMenuKind.host:
        final host = entry.host!;
        final current = host.peerId == currentId;
        final name = host.name.trim().isEmpty ? host.peerId : host.name;
        return MenuItemButton(
          onPressed: enabled ? () => onHost(host) : null,
          leadingIcon: Icon(
            current ? Icons.check : Icons.computer_outlined,
            size: 18,
          ),
          child: Text(name),
        );
      case HostMenuKind.thisComputer:
        return MenuItemButton(
          onPressed: enabled ? onThisComputer : null,
          leadingIcon: const Icon(Icons.computer_outlined, size: 18),
          child: Text(l10n.welcome_thisComputer),
        );
      case HostMenuKind.connect:
        return MenuItemButton(
          onPressed: enabled ? onConnect : null,
          leadingIcon: const Icon(Icons.link, size: 18),
          child: Text(l10n.welcome_goConnect),
        );
    }
  }
}

class _ReasonBar extends StatelessWidget {
  const _ReasonBar({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(text, style: Theme.of(context).textTheme.bodySmall),
    );
  }
}

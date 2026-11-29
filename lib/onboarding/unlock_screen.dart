import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../peer/models/paired_peer.dart';
import '../services/logger_service.dart';
import '../theme/app_theme.dart';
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
import 'phone_pouch_memory.dart';
import 'gate_errors.dart';
import 'welcome_screen.dart';
import 'widgets/gate_widgets.dart';

/// 两端共用的解锁页：只有一个主机密码框。
///
/// 一台主机只有一只袋子。名字和在线状态写在主机列表的每一行上，欢迎语里
/// 也露一次。以前桌面和手机各有三个不同的袋子页，这里合成一个。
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
  bool _entered = false;
  bool _userPicked = false;
  List<KnownHost> _hosts = const [];

  /// 每台主机上次见过的储物袋名。当前这台以 [GateController.pouchName] 为准。
  Map<String, String> _pouchNames = const {};

  /// 已经连上的主机。当前这台另外看 [GateController.reach]。
  Set<String> _onlineIds = const {};
  StreamSubscription<Set<String>>? _onlineSub;
  String _rememberedId = '';
  String _rememberedName = '';
  String _localCheckedId = '';
  int _menuFold = 0;

  /// 后一次记下的名单才允许刷到界面上。慢的那次不能把新的本机标记盖掉。
  int _hostsGen = 0;

  @override
  void initState() {
    super.initState();
    PouchLoginKeeper.instance.retainGate();
    final deps = widget.deps ?? GateDeps.production();
    _gate = GateController(deps: deps);
    _gate.addListener(_onChanged);
    final online = deps.connectedIds?.call();
    if (online != null) {
      _onlineSub = online.listen((ids) {
        if (!mounted) return;
        setState(() => _onlineIds = ids);
      });
    }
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
    // 父组件每次重建都会 new 一份同样的参数。用户已经换过主机时，不能再套回去。
    if (_userPicked && _sameUnlockArgs(_appliedRouteArgs, next)) {
      _appliedRouteArgs = next;
      return;
    }
    _appliedRouteArgs = next;
    _args = next;
    if (next.awaitingHost) {
      _gate.thisComputer = false;
      return;
    }
    _gate.thisComputer = next.localHost || next.hostPeerId.isEmpty;
    unawaited(_gate.load(next.hostPeerId));
  }

  bool _sameUnlockArgs(UnlockArgs? a, UnlockArgs? b) {
    if (a == null || b == null) return false;
    return a.hostPeerId == b.hostPeerId &&
        a.localHost == b.localHost &&
        a.awaitingHost == b.awaitingHost &&
        a.reason == b.reason &&
        a.offline == b.offline;
  }

  Future<void> _loadHosts() async {
    List<KnownHost> hosts;
    try {
      hosts = await KnownHostStore.read();
    } catch (_) {
      hosts = const [];
    }
    final names = <String, String>{};
    for (final host in hosts) {
      try {
        final remembered = await PhonePouchMemory.read(host.peerId);
        final name = remembered.isEmpty ? '' : remembered.last.name.trim();
        if (name.isNotEmpty) names[host.peerId] = name;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _hosts = hosts;
      _pouchNames = names;
    });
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
    if (id.isNotEmpty && id != _localCheckedId) {
      _localCheckedId = id;
      unawaited(_syncThisComputer(id));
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
    final gen = ++_hostsGen;
    // 指纹还没对过时不要猜。猜成远端会把已经核对过的本机盖掉。
    final checked = _localCheckedId == id;
    final local = checked ? _gate.thisComputer : null;
    try {
      final hosts = await KnownHostStore.remember(
        peerId: id,
        name: name,
        local: local,
      );
      if (!mounted || gen != _hostsGen) return;
      if (_gate.hostPeerId != id) {
        setState(() => _hosts = hosts);
        return;
      }
      if (local == false) await PhoneHostStore.write(id);
      if (!mounted || gen != _hostsGen) return;
      setState(() => _hosts = hosts);
    } catch (error) {
      LoggerService().warning('remember host failed: $error', tag: 'Gate');
    }
  }

  @override
  void dispose() {
    PouchLoginKeeper.instance.releaseGate();
    _onlineSub?.cancel();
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
          _HostMenu(
            hosts: _hosts,
            currentId: _gate.hostPeerId,
            hostName: hostName.isEmpty ? l10n.appTitle : hostName,
            pouchName: _gate.pouchName,
            pouchNames: _pouchNames,
            onlineIds: _onlineIds,
            status: chosen ? _gate.reach : null,
            thisComputer: _gate.thisComputer,
            offerThisComputer: offerThisComputer(
              isDesktop: isDesktopPlatform,
              hosts: _hosts,
              currentIsThisComputer: _gate.thisComputer,
            ),
            enabled: !_gate.busy,
            onHost: _selectHost,
            onThisComputer: _useThisComputer,
            onConnect: _connectAnother,
            fold: _menuFold,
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

  /// 设密码只会改本机 shepaw。和当前主机对过指纹才给输入框，否则说明要去主机那台电脑。
  Future<void> _forgot() async {
    setState(() => _menuFold++);
    final local = await hostRunsOnThisComputer(_gate.hostPeerId);
    if (!mounted) return;
    if (_gate.thisComputer != local) {
      _gate.thisComputer = local;
      _localCheckedId = _gate.hostPeerId.trim();
      setState(() {});
    }
    await showForgotPassword(
      context,
      localHost: local,
      hostPeerId: _gate.hostPeerId,
    );
  }

  Future<void> _syncThisComputer(String id) async {
    final gen = ++_hostsGen;
    final local = await hostRunsOnThisComputer(id);
    if (!mounted || _gate.hostPeerId.trim() != id) return;
    _gate.thisComputer = local;
    List<KnownHost>? hosts;
    try {
      hosts = await KnownHostStore.remember(
        peerId: id,
        name: _gate.peer?.deviceName ?? '',
        local: local,
        select: false,
      );
    } catch (error) {
      LoggerService().warning('sync host locality failed: $error', tag: 'Gate');
    }
    if (!mounted || _gate.hostPeerId.trim() != id) return;
    final fresh = hosts;
    if (gen != _hostsGen || fresh == null) {
      setState(() {});
      return;
    }
    setState(() => _hosts = fresh);
  }

  /// 主机连不上但本机有缓存：先看东西，连上了自动续期。
  Future<void> _enterOffline() async {
    OfflineEntry.active.value = true;
    if (!mounted) return;
    await Navigator.of(context).pushReplacementNamed('/home');
  }

  Future<void> _selectHost(KnownHost host) async {
    // 再点当前这台只收起列表。名单里的本机标记可能还是旧的，不能拿它盖掉核对结果。
    if (host.peerId.trim().isNotEmpty &&
        host.peerId.trim() == _gate.hostPeerId.trim()) {
      return;
    }
    _userPicked = true;
    _password.clear();
    _entered = false;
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

/// 当前主机。点开后列表跟在选择条下面，和密码框错开，不盖住表单。
class _HostMenu extends StatefulWidget {
  const _HostMenu({
    required this.hosts,
    required this.currentId,
    required this.hostName,
    required this.pouchName,
    required this.pouchNames,
    required this.onlineIds,
    required this.status,
    required this.thisComputer,
    required this.offerThisComputer,
    required this.enabled,
    required this.onHost,
    required this.onThisComputer,
    required this.onConnect,
    required this.fold,
  });

  final List<KnownHost> hosts;
  final String currentId;
  final String hostName;

  /// 当前这台主机的储物袋名。比 [pouchNames] 里的旧记录优先。
  final String pouchName;
  final Map<String, String> pouchNames;
  final Set<String> onlineIds;
  final HostReachability? status;
  final bool thisComputer;
  final bool offerThisComputer;
  final bool enabled;
  final ValueChanged<KnownHost> onHost;
  final VoidCallback onThisComputer;
  final VoidCallback onConnect;
  final int fold;

  @override
  State<_HostMenu> createState() => _HostMenuState();
}

class _HostMenuState extends State<_HostMenu> {
  bool _open = false;

  @override
  void didUpdateWidget(covariant _HostMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.fold != oldWidget.fold) _open = false;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final entries = hostMenuEntries(
      hosts: widget.hosts,
      offerThisComputer: widget.offerThisComputer,
    );
    final reach = widget.status;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _bar(context, l10n, scheme, reach),
        if (_open) ...[
          const SizedBox(height: 12),
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                children: [
                  for (var i = 0; i < entries.length; i++) ...[
                    if (i > 0) const SizedBox(height: 6),
                    if (entries[i].kind == HostMenuKind.connect && i > 0) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                        child: Divider(
                          height: 1,
                          color: scheme.outlineVariant,
                        ),
                      ),
                    ],
                    _row(context, l10n, entries[i]),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _bar(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme scheme,
    HostReachability? reach,
  ) {
    return Material(
      color: scheme.surface.withValues(alpha: 0.92),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: _open
              ? scheme.primary.withValues(alpha: 0.55)
              : scheme.outlineVariant,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: !widget.enabled ? null : () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
          child: Row(
            children: [
              _StatusDot(status: reach),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      reach == null
                          ? l10n.unlock_chooseHost
                          : (_currentPouch().isNotEmpty
                              ? _currentPouch()
                              : widget.hostName),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    if (reach != null && _currentPouch().isNotEmpty)
                      Text(
                        widget.hostName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                  ],
                ),
              ),
              if (reach != null) ...[
                const SizedBox(width: 8),
                Text(
                  _closedMeta(l10n, reach),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: _statusColor(context, reach),
                      ),
                ),
              ],
              const SizedBox(width: 2),
              Icon(
                _open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _currentPouch() {
    final live = widget.pouchName.trim();
    if (live.isNotEmpty) return live;
    return widget.pouchNames[widget.currentId]?.trim() ?? '';
  }

  String _pouchOf(KnownHost host) {
    if (host.peerId == widget.currentId && widget.currentId.isNotEmpty) {
      final live = _currentPouch();
      if (live.isNotEmpty) return live;
    }
    return widget.pouchNames[host.peerId]?.trim() ?? '';
  }

  /// 当前这台用进门探测的结果。其余只在已经连上时标在线，不把没问过的写成离线。
  HostReachability? _reachOf(KnownHost host) {
    if (host.peerId == widget.currentId && widget.currentId.isNotEmpty) {
      return widget.status;
    }
    if (widget.onlineIds.contains(host.peerId)) {
      return HostReachability.online;
    }
    return null;
  }

  String _place(AppLocalizations l10n, bool local) {
    return local ? l10n.unlock_hostLocal : l10n.unlock_hostRemote;
  }

  String _statusLabel(AppLocalizations l10n, HostReachability reach) {
    return switch (reach) {
      HostReachability.online => l10n.hostStatus_online,
      HostReachability.offline => l10n.hostStatus_offline,
      HostReachability.connecting ||
      HostReachability.unknown =>
        l10n.hostStatus_connecting,
    };
  }

  String _closedMeta(AppLocalizations l10n, HostReachability reach) {
    final place = _place(l10n, widget.thisComputer);
    return '$place · ${_statusLabel(l10n, reach)}';
  }

  String _rowMeta(
    AppLocalizations l10n,
    KnownHost host,
    HostReachability? reach,
  ) {
    final place = _place(l10n, _hostIsLocal(host));
    if (reach == null) return place;
    return '$place · ${_statusLabel(l10n, reach)}';
  }

  /// 当前这台以进门判断为准。其余按记下的本机标记。
  bool _hostIsLocal(KnownHost host) {
    if (host.peerId == widget.currentId && widget.currentId.isNotEmpty) {
      return widget.thisComputer;
    }
    return host.local;
  }

  Color _statusColor(BuildContext context, HostReachability reach) {
    final scheme = Theme.of(context).colorScheme;
    return switch (reach) {
      HostReachability.online =>
        AppColors.onlineFor(Theme.of(context).brightness),
      HostReachability.offline => scheme.error,
      HostReachability.connecting ||
      HostReachability.unknown =>
        scheme.onSurfaceVariant,
    };
  }

  Widget _row(
    BuildContext context,
    AppLocalizations l10n,
    HostMenuEntry entry,
  ) {
    final scheme = Theme.of(context).colorScheme;
    switch (entry.kind) {
      case HostMenuKind.host:
        final host = entry.host!;
        final current = host.peerId == widget.currentId;
        final name = host.name.trim().isEmpty ? host.peerId : host.name;
        final pouch = _pouchOf(host);
        final reach = _reachOf(host);
        return _tile(
          context,
          selected: current,
          icon: Icons.computer_outlined,
          title: pouch.isEmpty ? name : pouch,
          subtitle: pouch.isEmpty ? null : name,
          trailing: _rowMeta(l10n, host, reach),
          trailingColor: reach == null ? null : _statusColor(context, reach),
          onPressed: widget.enabled
              ? () {
                  setState(() => _open = false);
                  widget.onHost(host);
                }
              : null,
        );
      case HostMenuKind.thisComputer:
        return _tile(
          context,
          selected: false,
          icon: Icons.computer_outlined,
          title: l10n.welcome_thisComputer,
          onPressed: widget.enabled
              ? () {
                  setState(() => _open = false);
                  widget.onThisComputer();
                }
              : null,
        );
      case HostMenuKind.connect:
        return _tile(
          context,
          selected: false,
          icon: Icons.add_link,
          title: l10n.welcome_goConnect,
          accent: scheme.primary,
          onPressed: widget.enabled
              ? () {
                  setState(() => _open = false);
                  widget.onConnect();
                }
              : null,
        );
    }
  }

  Widget _tile(
    BuildContext context, {
    required bool selected,
    required IconData icon,
    required String title,
    required VoidCallback? onPressed,
    String? subtitle,
    String? trailing,
    Color? trailingColor,
    Color? accent,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tint =
        accent ?? (selected ? scheme.primary : scheme.onSurfaceVariant);
    return Material(
      color: selected ? scheme.primaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected
                      ? scheme.surface
                      : scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: tint),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: accent ?? scheme.onSurface,
                          ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                Text(
                  trailing,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: trailingColor ?? scheme.onSurfaceVariant,
                      ),
                ),
              ],
              if (selected) ...[
                const SizedBox(width: 8),
                Icon(Icons.check, size: 18, color: scheme.primary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.status});

  final HostReachability? status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = switch (status) {
      HostReachability.online =>
        AppColors.onlineFor(Theme.of(context).brightness),
      HostReachability.offline => scheme.error,
      HostReachability.connecting ||
      HostReachability.unknown ||
      null =>
        scheme.outline,
    };
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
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

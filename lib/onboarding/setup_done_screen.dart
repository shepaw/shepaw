import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../peer/services/peer_agent_client_service.dart';
import '../../peer/services/peer_connection.dart'
    show PeerConnectionEvent, PeerConnectionEventType;
import '../../peer/services/peer_connection_manager.dart';
import '../../services/onboarding_service.dart';
import '../../storage/pouch_session.dart';
import 'widgets/join_code_card.dart';

/// 首次设置完成。顺手把手机也带上。
///
/// 这里的加入码是**主机**签发的：手机扫了它，配对之后直接进入，不用输密码。
/// 以前摆的是 App 对等端的配对码，手机扫了登不上主机。
///
/// 「进入惜宝」同时置位首登标记：主界面首帧消费它，把第一次体验落在惜宝
/// 聊天页，而不是一张空的会话列表。选「以后再说」则不置位。
class SetupDoneScreen extends StatefulWidget {
  const SetupDoneScreen({super.key});

  @override
  State<SetupDoneScreen> createState() => _SetupDoneScreenState();
}

class _SetupDoneScreenState extends State<SetupDoneScreen> {
  String? _hostPeerId;
  SheBackendState? _sheBackend;
  StreamSubscription<PeerConnectionEvent>? _connSub;

  @override
  void initState() {
    super.initState();
    _connSub = PeerConnectionManager.instance.events.listen((event) {
      final hostId = _hostPeerId;
      if (hostId == null || hostId.isEmpty) return;
      if (event.peerId == hostId &&
          event.type == PeerConnectionEventType.connected &&
          _sheBackend == null) {
        unawaited(_probeSheBackend(hostId));
      }
    });
    _loadHost();
  }

  @override
  void dispose() {
    _connSub?.cancel();
    super.dispose();
  }

  Future<void> _loadHost() async {
    final session = await PouchSessionStore.readActive();
    if (!mounted) return;
    final hostId = session?.hostPeerId ?? '';
    setState(() => _hostPeerId = hostId);
    if (hostId.isNotEmpty) {
      unawaited(_probeSheBackend(hostId));
    }
  }

  Future<void> _probeSheBackend(String hostId) async {
    try {
      final state =
          await PeerAgentClientService.instance.getSheBackend(peerId: hostId);
      if (!mounted || state == null) return;
      setState(() => _sheBackend = state);
    } catch (_) {
      // best-effort：旧主机不支持时不阻断完成页。
    }
  }

  /// 「进入惜宝」：先把首登标记写下去，再进主界面。
  ///
  /// 主界面首帧的 [_maybeOpenSheFirstRun] 会消费这个标记；不在导航前写完，
  /// 首帧读到的还是旧值，惜宝就不会自动打开。
  Future<void> _enterShe() async {
    await OnboardingService().markFirstEntryPending();
    if (!mounted) return;
    await Navigator.of(context).pushReplacementNamed('/home');
  }

  void _skip() {
    Navigator.of(context).pushReplacementNamed('/home');
  }

  Widget? _buildSheBrainBanner(BuildContext context) {
    final state = _sheBackend;
    if (state == null) return null;
    final isZh = Localizations.localeOf(context).languageCode == 'zh';
    if (state.isEffectiveEngine) {
      final engineName = _engineDisplayName(state);
      return _StatusPill(
        icon: Icons.auto_awesome,
        color: Colors.green.shade700,
        background: Colors.green.shade50,
        text: isZh
            ? '惜宝已自动接入本机 $engineName，无需配置 API Key'
            : 'She is ready via local $engineName — no API key required',
      );
    }
    if (!state.isEffectiveReady) {
      final needsLogin = state.firstNeedsLoginCandidate;
      if (needsLogin != null) {
        return _StatusPill(
          icon: Icons.terminal,
          color: Colors.orange.shade800,
          background: Colors.orange.shade50,
          text: isZh
              ? '检测到本机已装 ${needsLogin.name}，在终端登录一次即可免 API Key 使用惜宝'
              : 'Found ${needsLogin.name} locally — log in once in terminal to use She without an API key',
        );
      }
    }
    return null;
  }

  String _engineDisplayName(SheBackendState state) {
    final id = state.effectiveEngineId ?? '';
    for (final c in state.candidates) {
      if (c.id == id) return c.name;
    }
    return id.isEmpty ? 'CLI' : id;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final host = _hostPeerId;
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  const SizedBox(height: 32),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.check_circle, color: scheme.primary),
                      const SizedBox(width: 8),
                      Text(
                        l10n.done_title,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ],
                  ),
                  if (_buildSheBrainBanner(context) case final banner?) ...[
                    const SizedBox(height: 16),
                    banner,
                  ],
                  const SizedBox(height: 24),
                  Text(
                    l10n.done_phonePrompt,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 16),
                  host == null
                      ? const SizedBox(
                          height: 180,
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : JoinCodeCard(hostPeerId: host),
                  const SizedBox(height: 16),
                  Text(l10n.done_phoneSteps),
                  const SizedBox(height: 32),
                  FilledButton(
                    onPressed: _enterShe,
                    child: Text(l10n.done_enter),
                  ),
                  TextButton(
                    onPressed: _skip,
                    child: Text(l10n.done_later),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.icon,
    required this.color,
    required this.background,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final Color background;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

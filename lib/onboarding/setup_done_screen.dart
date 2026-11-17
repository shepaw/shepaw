import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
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

  @override
  void initState() {
    super.initState();
    _loadHost();
  }

  Future<void> _loadHost() async {
    final session = await PouchSessionStore.readActive();
    if (!mounted) return;
    setState(() => _hostPeerId = session?.hostPeerId ?? '');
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
                  const SizedBox(height: 32),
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

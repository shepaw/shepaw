import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../../services/biometric_service.dart';
import '../../services/cli_host.dart';
import '../../services/cli_pouch.dart';
import '../../services/noise_identity.dart';
import '../../services/logger_service.dart';
import '../peer/pairing_endpoints.dart';
import '../peer/services/peer_storage_service.dart';
import '../storage/pouch_session.dart';
import 'gate_navigator.dart';
import 'widgets/gate_widgets.dart';

/// 正在登录的主机是不是这台电脑上的 shepaw。
///
/// 忘记密码里的设密码只会改本机那份口令。远端主机对不上指纹时，这里改了也不生效。
Future<bool> hostRunsOnThisComputer(String hostPeerId) async {
  if (!CliHost.localCliSupported) return false;
  final CliHostEndpoint? cli;
  try {
    cli = await CliHost.detect();
  } catch (_) {
    return false;
  }
  if (cli == null) return false;
  final id = hostPeerId.trim();
  if (id.isEmpty) return true;
  final peer = await PeerStorageService().getPeerById(id);
  final fingerprint = peer?.fingerprint.trim() ?? '';
  if (fingerprint.isEmpty) return false;
  return sameFingerprint(cli.fingerprint, fingerprint);
}

/// 忘记主机密码。
///
/// 本机主机：先过一次系统认证（Touch ID / 设备密码），再重设，然后自动用新密码
/// 登录一次 —— 重设会吊销所有设备的凭据，不登一次这台电脑自己也被踢在外面。
/// 远端主机：只能在那台电脑上重设，这里给命令；另外提示可以用加入码绕过去。
Future<void> showForgotPassword(
  BuildContext context, {
  required bool localHost,
  required String hostPeerId,
}) async {
  final l10n = AppLocalizations.of(context);
  if (!localHost) {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _ForgotFrame(
        icon: Icons.key_outlined,
        title: l10n.forgot_remoteTitle,
        body: [
          Text(
            l10n.forgot_remoteLead,
            textAlign: TextAlign.center,
            style: Theme.of(dialogContext).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
          ),
          const SizedBox(height: 16),
          const _RemoteSteps(),
        ],
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n.common_confirm),
          ),
        ],
      ),
    );
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (dialogContext) =>
        _ResetDialog(hostPeerId: hostPeerId, l10n: l10n),
  );
}

class _ResetDialog extends StatefulWidget {
  const _ResetDialog({required this.hostPeerId, required this.l10n});

  final String hostPeerId;
  final AppLocalizations l10n;

  @override
  State<_ResetDialog> createState() => _ResetDialogState();
}

class _ResetDialogState extends State<_ResetDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String _error = '';

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = widget.l10n;
    if (_busy) return;
    final password = _password.text;
    if (password.length < 6) {
      setState(() => _error = l10n.password_minLength);
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      // 能改主机密码的人本来就能开终端，这里只是不让用户去敲命令；
      // 系统认证挡住的是「路过的人」。
      final ok = await BiometricService().authenticate(reason: 'verify');
      if (!ok) {
        if (mounted) {
          setState(() {
            _error = l10n.gate_errorGeneric;
            _busy = false;
          });
        }
        return;
      }
      await CliHost.setHostPassword(password);
      // 重设吊销了所有凭据，这台电脑也要重新登录一次，不然自己也被踢在外面。
      final session = await PouchSessionStore.readActive();
      final binary = await CliHost.resolveBinary();
      if (session != null && binary != null) {
        final grant = await CliPouch.login(
          binary: binary,
          name: session.pouchName,
          password: password,
          fingerprint: (await NoiseIdentity.loadOrCreate()).fingerprintHex,
          savedId: session.pouchId,
        );
        await CliPouch.openLocal(grant);
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      unawaited(GateNavigator.go(context));
    } catch (error) {
      LoggerService()
          .error('password reset failed', tag: 'ForgotPassword', error: error);
      if (mounted) {
        setState(() {
          _error = l10n.gate_errorGeneric;
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    final scheme = Theme.of(context).colorScheme;
    return _ForgotFrame(
      icon: Icons.lock_reset,
      title: l10n.forgot_localTitle,
      body: [
        Text(
          l10n.forgot_localBody,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
        ),
        const SizedBox(height: 16),
        PasswordField(
          controller: _password,
          enabled: !_busy,
          onSubmitted: (_) => _submit(),
        ),
        if (_error.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(_error, style: TextStyle(color: scheme.error)),
        ],
      ],
      actions: [
        Row(
          children: [
            Expanded(
              child: TextButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: Text(l10n.common_cancel),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(l10n.common_confirm),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 和登录页同一套圆角、暖色。不用系统默认的标题左对齐、按钮缩在右下角。
class _ForgotFrame extends StatelessWidget {
  const _ForgotFrame({
    required this.icon,
    required this.title,
    required this.body,
    required this.actions,
  });

  final IconData icon;
  final String title;
  final List<Widget> body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Dialog(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Icon(icon, color: scheme.primary, size: 26),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 12),
              ...body,
              const SizedBox(height: 20),
              ...actions,
            ],
          ),
        ),
      ),
    );
  }
}

class _RemoteSteps extends StatelessWidget {
  const _RemoteSteps();

  static const command = 'shepaw password set';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.computer_outlined, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.forgot_remoteApp,
                  style: text.bodyMedium?.copyWith(height: 1.35),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            l10n.forgot_remoteTerminal,
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                    child: Text(
                      command,
                      style: text.bodyMedium?.copyWith(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    Clipboard.setData(const ClipboardData(text: command));
                  },
                  icon: Icon(Icons.copy, size: 16, color: scheme.primary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

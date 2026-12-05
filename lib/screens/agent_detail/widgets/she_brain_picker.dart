import 'dart:async';

import 'package:flutter/material.dart';

import '../../../peer/host_she_turn.dart';
import '../../../peer/services/peer_agent_client_service.dart';
import '../agent_detail_kind.dart';
import '../agent_runtime_controller.dart';

/// 惜宝推理大脑选择器（自动 / 本机引擎 / 直连 API）。
///
/// 仅在主机惜宝（`AgentDetailKind.she`）的运行设置里展示，列出主机上实际可用的
/// 本机 ACP 引擎，让用户可直接选用本机已安装的引擎作为惜宝大脑。
class SheBrainPicker extends StatelessWidget {
  const SheBrainPicker({
    super.key,
    required this.controller,
    required this.onError,
  });

  final AgentRuntimeController controller;
  final void Function(String message) onError;

  @override
  Widget build(BuildContext context) {
    if (controller.kind != AgentDetailKind.she) {
      return const SizedBox.shrink();
    }
    final isZh = Localizations.localeOf(context).languageCode == 'zh';
    final scheme = Theme.of(context).colorScheme;
    final state = controller.sheBackend;
    final busy = controller.sheBackendLoading || controller.sheBackendSwitching;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.psychology_alt_outlined,
                size: 18, color: scheme.primary),
            const SizedBox(width: 8),
            Text(
              isZh ? '惜宝大脑' : 'She Brain',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const Spacer(),
            if (busy)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else if (state != null)
              _EffectiveBadge(state: state, isZh: isZh),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          isZh
              ? '自动模式优先使用已配置的 API Key，未配置时自动复用本机已登录的 CLI 引擎。'
              : 'Auto uses your API key if configured, or falls back to a ready local CLI engine.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
        ),
        if (state != null) ...[
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: [
              ButtonSegment<String>(
                value: 'auto',
                label: Text(isZh ? '自动' : 'Auto'),
                icon: const Icon(Icons.auto_awesome, size: 16),
              ),
              ButtonSegment<String>(
                value: 'engine',
                label: Text(isZh ? '本机引擎' : 'Local Engine'),
                icon: const Icon(Icons.terminal, size: 16),
              ),
              ButtonSegment<String>(
                value: 'api',
                label: Text(isZh ? '直连 API' : 'Direct API'),
                icon: const Icon(Icons.cloud_outlined, size: 16),
              ),
            ],
            selected: {state.mode},
            onSelectionChanged: busy
                ? null
                : (selection) {
                    final nextMode = selection.first;
                    if (nextMode == state.mode) return;
                    if (nextMode == 'engine') {
                      final picked = _pickDefaultEngineId(state);
                      if (picked == null) {
                        onError(isZh
                            ? '当前主机上没有可用的本机引擎，请先在「引擎管理」安装并登录任意引擎'
                            : 'No available local engine found on this host.');
                        return;
                      }
                      unawaited(_apply(mode: 'engine', engineId: picked));
                    } else {
                      unawaited(_apply(mode: nextMode));
                    }
                  },
          ),
          ..._buildCandidateSection(context, state, busy, isZh, scheme),
        ],
      ],
    );
  }

  List<Widget> _buildCandidateSection(
    BuildContext context,
    SheBackendState state,
    bool busy,
    bool isZh,
    ColorScheme scheme,
  ) {
    final availableCandidates = [
      for (final c in state.candidates)
        if (c.available ||
            (state.mode == 'engine' && state.engineId == c.id))
          c,
    ];
    final showSection = state.mode == 'engine' ||
        (state.mode == 'auto' && availableCandidates.isNotEmpty);
    if (!showSection) return const [];
    if (availableCandidates.isEmpty) {
      return [
        const SizedBox(height: 10),
        Text(
          isZh
              ? '当前主机上没有可用的本机引擎，请先在「引擎管理」中安装并登录。'
              : 'No available local engines on this host. Install and sign in via Engine Management.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
        ),
      ];
    }
    return [
      const SizedBox(height: 12),
      ...availableCandidates.map(
        (candidate) => _CandidateTile(
          candidate: candidate,
          selected:
              state.mode == 'engine' && state.engineId == candidate.id,
          effective: state.isEffectiveEngine &&
              state.effectiveEngineId == candidate.id,
          busy: busy,
          isZh: isZh,
          onTap: !candidate.available || busy
              ? null
              : () => unawaited(
                    _apply(mode: 'engine', engineId: candidate.id),
                  ),
        ),
      ),
    ];
  }

  String? _pickDefaultEngineId(SheBackendState state) {
    if (state.engineId != null &&
        state.candidates.any((c) => c.id == state.engineId && c.available)) {
      return state.engineId;
    }
    for (final c in state.candidates) {
      if (c.isReady) return c.id;
    }
    for (final c in state.candidates) {
      if (c.isInstalled) return c.id;
    }
    for (final c in state.candidates) {
      if (c.available) return c.id;
    }
    return null;
  }

  Future<void> _apply({
    required String mode,
    String? engineId,
  }) async {
    final err = await controller.setSheBackend(
      mode: mode,
      engineId: engineId,
    );
    if (err != null) {
      onError(err);
    }
  }
}

class _EffectiveBadge extends StatelessWidget {
  const _EffectiveBadge({required this.state, required this.isZh});

  final SheBackendState state;
  final bool isZh;

  String _effectiveEngineName() {
    final id = state.effectiveEngineId;
    if (id == null || id.isEmpty) {
      return isZh ? '本机引擎' : 'Engine';
    }
    for (final c in state.candidates) {
      if (c.id == id && c.name.isNotEmpty) return c.name;
    }
    return sheEngineDisplayName(id);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (String label, Color bg, Color fg) = switch (state.effectiveKind) {
      'engine' => (
          isZh
              ? '当前：${_effectiveEngineName()}'
              : 'Active: ${_effectiveEngineName()}',
          scheme.primaryContainer,
          scheme.onPrimaryContainer,
        ),
      'api' => (
          isZh ? '当前：直连 API' : 'Active: Direct API',
          scheme.secondaryContainer,
          scheme.onSecondaryContainer,
        ),
      _ => (
          isZh ? '未就绪' : 'Not ready',
          scheme.errorContainer,
          scheme.onErrorContainer,
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}

class _CandidateTile extends StatelessWidget {
  const _CandidateTile({
    required this.candidate,
    required this.selected,
    required this.effective,
    required this.busy,
    required this.isZh,
    required this.onTap,
  });

  final SheBackendCandidate candidate;
  final bool selected;
  final bool effective;
  final bool busy;
  final bool isZh;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (String badge, Color badgeColor) = switch (candidate.readiness) {
      'ready' => (isZh ? '已就绪' : 'Ready', Colors.green.shade700),
      'installed' => (isZh ? '已安装' : 'Installed', scheme.onSurfaceVariant),
      'on_demand' => (isZh ? '按需安装' : 'On demand', scheme.outline),
      'needs_login' => (isZh ? '需登录' : 'Needs login', Colors.orange.shade800),
      'needs_runtime' => (
          isZh ? '缺 Node.js' : 'Needs Node',
          scheme.outline
        ),
      _ => (isZh ? '未安装' : 'Not installed', scheme.outline),
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected || effective
                  ? scheme.primary
                  : scheme.outlineVariant,
              width: selected || effective ? 1.5 : 1,
            ),
            color: selected || effective
                ? scheme.primaryContainer.withValues(alpha: 0.22)
                : null,
          ),
          child: Row(
            children: [
              Icon(
                selected || effective
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 18,
                color: selected || effective
                    ? scheme.primary
                    : (candidate.available
                        ? scheme.onSurfaceVariant
                        : scheme.outline),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      candidate.name,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: candidate.available
                            ? scheme.onSurface
                            : scheme.outline,
                      ),
                    ),
                    if (candidate.readinessReason.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        candidate.readinessReason,
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                badge,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: badgeColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

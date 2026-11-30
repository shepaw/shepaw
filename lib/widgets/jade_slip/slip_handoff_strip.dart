import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/jade_slip.dart';
import 'slip_formatters.dart';
import 'slip_signature_badge.dart';

const Key slipHandoffStripKey = ValueKey<String>('jade-slip-handoff-strip');

typedef SlipSessionOpener = void Function(
  String channelId,
  String agentId,
  String agentName,
);

/// 交接审计：折叠时只占一行，展开后逐条显示 A → B、唤醒状态与事项。
class SlipHandoffStrip extends StatefulWidget {
  const SlipHandoffStrip({
    super.key,
    required this.handoffs,
    required this.items,
    required this.agentNameOf,
    this.onOpenSession,
  });

  final List<JadeSlipHandoff> handoffs;
  final List<JadeSlipItem> items;
  final String Function(String id) agentNameOf;
  final SlipSessionOpener? onOpenSession;

  @override
  State<SlipHandoffStrip> createState() => _SlipHandoffStripState();
}

class _SlipHandoffStripState extends State<SlipHandoffStrip> {
  bool _expanded = false;

  String _actor(String id, AppLocalizations l10n) {
    if (id.isEmpty) return l10n.jadeSlip_unknownActor;
    final resolved = widget.agentNameOf(id);
    return resolved.isEmpty ? id : resolved;
  }

  String _wakeLabel(String status, AppLocalizations l10n) => switch (status) {
        JadeSlipWakeStatus.pending => l10n.jadeSlip_wakePending,
        JadeSlipWakeStatus.sent => l10n.jadeSlip_wakeSent,
        JadeSlipWakeStatus.failed => l10n.jadeSlip_wakeFailed,
        JadeSlipWakeStatus.skipped => l10n.jadeSlip_wakeSkipped,
        _ => l10n.jadeSlip_wakeNone,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    return Material(
      key: slipHandoffStripKey,
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
      borderRadius: BorderRadius.circular(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.swap_horiz, size: 16, color: scheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l10n.jadeSlip_handoffCount(widget.handoffs.length),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.handoffs.isEmpty)
                    Text(l10n.jadeSlip_noHandoffs,
                        style: theme.textTheme.bodySmall),
                  for (final handoff in widget.handoffs)
                    _handoffRow(context, handoff),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _handoffRow(BuildContext context, JadeSlipHandoff handoff) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    JadeSlipItem? item;
    for (final candidate in widget.items) {
      if (candidate.id == handoff.itemId) item = candidate;
    }
    final channelId = handoff.wakeChannelId.isNotEmpty
        ? handoff.wakeChannelId
        : (item?.sessionId ?? '');
    final canOpen = channelId.isNotEmpty && widget.onOpenSession != null;
    final from = _actor(handoff.fromAgent, l10n);
    final to = _actor(handoff.toAgent, l10n);
    final sheProxy = item != null &&
        jadeSlipNeedsHumanConfirmation(item.actedByRole, item.humanConfirmed);
    return InkWell(
      onTap: canOpen
          ? () => widget.onOpenSession!(
                channelId,
                handoff.toAgent,
                to,
              )
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$from → $to',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                if (canOpen)
                  Tooltip(
                    message: l10n.jadeSlip_openHandoffSession,
                    child: Icon(Icons.open_in_new,
                        size: 14, color: scheme.primary),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '${_wakeLabel(handoff.wakeStatus, l10n)} · '
              '${slipFormatStamp(handoff.createdAt)}',
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (handoff.note.isNotEmpty)
              Text(l10n.jadeSlip_handoffNote(handoff.note),
                  style: theme.textTheme.labelSmall),
            if (item != null)
              Text(l10n.jadeSlip_handoffItem(item.text),
                  style: theme.textTheme.labelSmall),
            if (sheProxy)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: SlipSignatureBadge(
                  key: slipSignatureBadgeKeyFor('handoff-${handoff.id}'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/jade_slip.dart';
import 'slip_review_card.dart';
import 'slip_section_label.dart';
import 'slip_signature_badge.dart';

const Key slipReviewSectionKey = ValueKey<String>('jade-slip-review-section');

Key slipReviewPendingAcceptanceKey(String itemId) =>
    ValueKey<String>('jade-slip-pending-acceptance-$itemId');
Key slipReviewSheProxyKey(String itemId) =>
    ValueKey<String>('jade-slip-she-proxy-$itemId');

/// 无事可审时首屏完全不画这块区域；有事可审才占空间。
bool slipHasReviewActions(JadeSlip slip) =>
    slip.submittedCount > 0 ||
    slip.currentConclusion != null ||
    slip.items.any((item) =>
        (item.acceptance != null && !item.acceptance!.isConfirmed) ||
        item.needsHumanConfirmation) ||
    slip.decisions.any((decision) => decision.needsHumanConfirmation) ||
    slip.events.any((event) => event.needsHumanConfirmation);

class SlipReviewSection extends StatelessWidget {
  const SlipReviewSection({
    super.key,
    required this.slip,
    required this.onAccept,
    required this.onReturn,
    required this.onConfirmAcceptance,
    required this.onEditConclusion,
    required this.onOpenEvidence,
  });

  final JadeSlip slip;
  final ValueChanged<JadeSlipItem> onAccept;
  final ValueChanged<JadeSlipItem> onReturn;
  final ValueChanged<JadeSlipItem> onConfirmAcceptance;
  final VoidCallback onEditConclusion;
  final ValueChanged<String> onOpenEvidence;

  @override
  Widget build(BuildContext context) {
    if (!slipHasReviewActions(slip)) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final submitted = slip.items
        .where((item) => item.state == JadeSlipItemState.submitted)
        .toList();
    final otherPending = slip.items
        .where((item) =>
            item.state != JadeSlipItemState.submitted &&
            ((item.acceptance != null && !item.acceptance!.isConfirmed) ||
                item.needsHumanConfirmation))
        .toList();
    return Container(
      key: slipReviewSectionKey,
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SlipSectionLabel(
            label: l10n.jadeSlip_reviewSection,
            trailing: l10n.jadeSlip_reviewCount(submitted.length),
          ),
          const SizedBox(height: 8),
          SlipConclusionCard(
            conclusion: slip.currentConclusion,
            onTap: onEditConclusion,
          ),
          for (final item in submitted)
            SlipReviewCard(
              item: item,
              contractVersion: slip.contractVersion,
              doneWhen: slip.doneWhen,
              onAccept: () => onAccept(item),
              onReturn: () => onReturn(item),
              onConfirmAcceptance: () => onConfirmAcceptance(item),
              onOpenEvidence: onOpenEvidence,
            ),
          for (final item in otherPending)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.needsHumanConfirmation
                          ? l10n.jadeSlip_reviewSheProxy(item.text)
                          : l10n.jadeSlip_reviewPendingAcceptance(item.text),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  if (item.needsHumanConfirmation)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: SlipSignatureBadge(
                        key: slipSignatureBadgeKeyFor('pending-${item.id}'),
                      ),
                    ),
                  if (item.acceptance != null &&
                      !item.acceptance!.isConfirmed)
                    TextButton(
                      key: slipReviewPendingAcceptanceKey(item.id),
                      onPressed: () => onConfirmAcceptance(item),
                      child: Text(l10n.jadeSlip_confirmAcceptance),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

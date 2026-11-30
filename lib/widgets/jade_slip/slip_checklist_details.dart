import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/jade_slip.dart';

/// 清单项上的契约细节。首屏只保留缺口 / 取消原因这类轻量标记；
/// 提交快照的完整对比交给审核卡片。
class SlipContractDetails extends StatelessWidget {
  const SlipContractDetails({
    super.key,
    required this.item,
    this.onOpenChild,
    this.onSplitGap,
    this.showSubmission = true,
  });

  final JadeSlipItem item;
  final ValueChanged<String>? onOpenChild;
  final ValueChanged<JadeSlipGap>? onSplitGap;
  final bool showSubmission;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final acceptance = item.acceptance;
    final submission = item.latestSubmission;
    final pendingAcceptance = acceptance != null && !acceptance.isConfirmed;
    final hasContent = item.gaps.isNotEmpty ||
        item.cancelledReason.isNotEmpty ||
        (showSubmission && (acceptance != null || submission != null)) ||
        (!showSubmission && pendingAcceptance);
    if (!hasContent) return const SizedBox.shrink();
    final small = theme.textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showSubmission &&
              acceptance != null &&
              acceptance.criteria.isNotEmpty)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.rule_outlined, size: 14, color: scheme.primary),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '${l10n.jadeSlip_acceptanceCriteriaLine(acceptance.criteria.join(' · '))}'
                    '${acceptance.isConfirmed ? '' : l10n.jadeSlip_acceptanceUnconfirmed}',
                    style: small?.copyWith(color: scheme.primary),
                  ),
                ),
              ],
            ),
          if (!showSubmission && pendingAcceptance)
            Text(
              l10n.jadeSlip_acceptancePending,
              style: small?.copyWith(color: scheme.primary),
            ),
          if (showSubmission && submission != null) ...[
            const SizedBox(height: 2),
            Text(
              l10n.jadeSlip_submissionLine(submission.rev, submission.summary),
              style: small?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (submission.verify.isNotEmpty)
              Text(l10n.jadeSlip_verifyLine(submission.verify.join(' · ')),
                  style: small?.copyWith(color: scheme.onSurfaceVariant)),
            if (submission.changed.isNotEmpty)
              Text(l10n.jadeSlip_changedLine(submission.changed.join(' · ')),
                  style: small?.copyWith(color: scheme.onSurfaceVariant)),
            if (submission.codeRefs.isNotEmpty)
              Text(l10n.jadeSlip_codeLine(submission.codeRefs.join(' · ')),
                  style: small?.copyWith(color: scheme.onSurfaceVariant)),
            if (submission.gaps.isNotEmpty)
              Text(l10n.jadeSlip_gapsLine(submission.gaps.join(' · ')),
                  style: small?.copyWith(color: scheme.error)),
          ],
          if (item.cancelledReason.isNotEmpty)
            Text(
              l10n.jadeSlip_cancelledReason(item.cancelledReason),
              style: small?.copyWith(color: scheme.error),
            ),
          for (final gap in item.gaps)
            Row(
              children: [
                Icon(Icons.report_problem_outlined,
                    size: 14, color: scheme.error),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(l10n.jadeSlip_gapLine(gap.text),
                      style: small?.copyWith(color: scheme.error)),
                ),
                if (gap.childSlipId.isNotEmpty && onOpenChild != null)
                  TextButton(
                    onPressed: () => onOpenChild!(gap.childSlipId),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    child: Text(l10n.jadeSlip_childShort),
                  ),
                if (gap.childSlipId.isEmpty && onSplitGap != null)
                  TextButton(
                    onPressed: () => onSplitGap!(gap),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    child: Text(l10n.jadeSlip_gapToChild),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

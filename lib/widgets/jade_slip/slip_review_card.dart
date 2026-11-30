import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/jade_slip.dart';
import 'slip_formatters.dart';
import 'slip_section_label.dart';
import 'slip_signature_badge.dart';

Key slipReviewCardKey(String itemId) =>
    ValueKey<String>('jade-slip-review-$itemId');
Key slipExpiredContractKey(String itemId) =>
    ValueKey<String>('jade-slip-expired-contract-$itemId');
Key slipConfirmAcceptanceKey(String itemId) =>
    ValueKey<String>('jade-slip-confirm-acceptance-$itemId');
Key slipReviewRevTabKey(String itemId, int rev) =>
    ValueKey<String>('jade-slip-review-tab-$itemId-r$rev');

const Key slipConclusionCardKey = ValueKey<String>('jade-slip-conclusion-card');

/// 已提交项的验收对比卡：验收标准 vs 某一次提交快照。
///
/// 历史快照用 r1/r2 切换；快照比当前契约旧时高亮提示。
class SlipReviewCard extends StatefulWidget {
  const SlipReviewCard({
    super.key,
    required this.item,
    required this.contractVersion,
    required this.doneWhen,
    required this.onAccept,
    required this.onReturn,
    required this.onOpenEvidence,
    this.onConfirmAcceptance,
  });

  final JadeSlipItem item;
  final int contractVersion;
  final String doneWhen;
  final VoidCallback onAccept;
  final VoidCallback onReturn;
  final ValueChanged<String> onOpenEvidence;
  final VoidCallback? onConfirmAcceptance;

  @override
  State<SlipReviewCard> createState() => _SlipReviewCardState();
}

class _SlipReviewCardState extends State<SlipReviewCard> {
  int? _selectedRev;

  @override
  void initState() {
    super.initState();
    _selectedRev = widget.item.latestSubmission?.rev;
  }

  @override
  void didUpdateWidget(covariant SlipReviewCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final revs = _submissions.map((e) => e.rev).toSet();
    if (oldWidget.item.id != widget.item.id ||
        _selectedRev == null ||
        !revs.contains(_selectedRev)) {
      _selectedRev = widget.item.latestSubmission?.rev;
    }
  }

  List<JadeSlipSubmission> get _submissions {
    final history = widget.item.submissions;
    if (history.isNotEmpty) return history;
    final latest = widget.item.latestSubmission;
    return latest == null ? const <JadeSlipSubmission>[] : [latest];
  }

  JadeSlipSubmission? get _selected {
    for (final submission in _submissions) {
      if (submission.rev == _selectedRev) return submission;
    }
    return widget.item.latestSubmission ??
        (_submissions.isEmpty ? null : _submissions.last);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final acceptance = widget.item.acceptance;
    final submission = _selected;
    final version = submission?.contractVersion;
    final expired = version != null && version < widget.contractVersion;
    final pendingAcceptance = acceptance != null && !acceptance.isConfirmed;
    return Card(
      key: slipReviewCardKey(widget.item.id),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.item.text,
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                if (submission != null)
                  Text(l10n.jadeSlip_rev(submission.rev),
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: scheme.primary)),
              ],
            ),
            if (widget.item.needsHumanConfirmation)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SlipSignatureBadge(
                  key: slipSignatureBadgeKeyFor('review-${widget.item.id}'),
                ),
              ),
            if (expired)
              Container(
                key: slipExpiredContractKey(widget.item.id),
                width: double.infinity,
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  l10n.jadeSlip_expiredContract(
                      version, widget.contractVersion),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: scheme.onErrorContainer),
                ),
              ),
            if (_submissions.length > 1) ...[
              const SizedBox(height: 8),
              Text(l10n.jadeSlip_revTabs, style: theme.textTheme.labelSmall),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                children: [
                  for (final snapshot in _submissions)
                    InkWell(
                      key: slipReviewRevTabKey(
                          widget.item.id, snapshot.rev),
                      onTap: () =>
                          setState(() => _selectedRev = snapshot.rev),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: snapshot.rev == _selectedRev
                              ? scheme.primaryContainer
                              : scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          l10n.jadeSlip_rev(snapshot.rev),
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const Divider(height: 16),
            _criteriaSection(context, acceptance),
            const SizedBox(height: 10),
            _submissionSection(context, submission),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.icon(
                  onPressed: widget.onAccept,
                  icon: const Icon(Icons.check_circle_outline, size: 16),
                  label: Text(l10n.jadeSlip_reviewAccept),
                ),
                TextButton.icon(
                  onPressed: widget.onReturn,
                  icon: const Icon(Icons.undo, size: 16),
                  label: Text(l10n.jadeSlip_reviewReturn),
                ),
                if (pendingAcceptance && widget.onConfirmAcceptance != null)
                  TextButton.icon(
                    key: slipConfirmAcceptanceKey(widget.item.id),
                    onPressed: widget.onConfirmAcceptance!,
                    icon: const Icon(Icons.rule_outlined, size: 16),
                    label: Text(l10n.jadeSlip_confirmAcceptance),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _criteriaSection(
      BuildContext context, JadeSlipAcceptance? acceptance) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SlipSectionLabel(label: l10n.jadeSlip_acceptanceCriteria),
        const SizedBox(height: 4),
        if (acceptance != null)
          for (final criterion in acceptance.criteria)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 2),
              child: Text('• $criterion', style: theme.textTheme.bodySmall),
            ),
        if (widget.doneWhen.trim().isNotEmpty) ...[
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.jadeSlip_doneWhen,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(widget.doneWhen.trim(),
                    style: theme.textTheme.bodySmall),
              ),
            ],
          ),
        ],
        if (acceptance != null && acceptance.verify.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              l10n.jadeSlip_verifyLine(acceptance.verify.join(' · ')),
              style: theme.textTheme.bodySmall,
            ),
          ),
        if ((acceptance == null || acceptance.criteria.isEmpty) &&
            widget.doneWhen.trim().isEmpty)
          Text(l10n.jadeSlip_acceptancePending,
              style: theme.textTheme.bodySmall),
      ],
    );
  }

  Widget _submissionSection(
      BuildContext context, JadeSlipSubmission? submission) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    if (submission == null) {
      return Text(l10n.jadeSlip_noSubmission,
          style: theme.textTheme.bodySmall);
    }
    final version = submission.contractVersion;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SlipSectionLabel(
          label: l10n.jadeSlip_submissionSummary,
          trailing: version == null
              ? l10n.jadeSlip_submissionContractUnknown
              : l10n.jadeSlip_contractVersion(version),
        ),
        const SizedBox(height: 4),
        Text(submission.summary,
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.35)),
        if (submission.changed.isNotEmpty)
          Text(l10n.jadeSlip_changedLine(submission.changed.join(' · ')),
              style: theme.textTheme.bodySmall),
        if (submission.verify.isNotEmpty)
          Text(l10n.jadeSlip_verifyLine(submission.verify.join(' · ')),
              style: theme.textTheme.bodySmall),
        if (submission.gaps.isNotEmpty)
          Text(l10n.jadeSlip_gapsLine(submission.gaps.join(' · ')),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.error)),
        if (submission.codeRefs.isNotEmpty)
          Text(l10n.jadeSlip_codeLine(submission.codeRefs.join(' · ')),
              style: theme.textTheme.bodySmall),
        if (submission.evidence.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(l10n.jadeSlip_submissionEvidence,
              style: theme.textTheme.labelSmall),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final ref in submission.evidence)
                InkWell(
                  onTap: () => widget.onOpenEvidence(ref.uri),
                  child: Text(
                    '${ref.displayName}${ref.versionLabel}',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.primary),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// 当前结论卡片。没有结论时在审核区显示成「添加当前结论」入口。
class SlipConclusionCard extends StatelessWidget {
  const SlipConclusionCard({
    super.key,
    required this.conclusion,
    required this.onTap,
    this.inkKey,
  });

  final JadeSlipConclusion? conclusion;
  final VoidCallback onTap;
  final Key? inkKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final value = conclusion;
    return InkWell(
      key: inkKey ?? slipConclusionCardKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.primaryContainer.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: scheme.primary.withValues(alpha: 0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.flag_outlined, size: 16, color: scheme.primary),
                const SizedBox(width: 6),
                Text(
                  value == null
                      ? l10n.jadeSlip_addConclusion
                      : l10n.jadeSlip_currentConclusion,
                  style: theme.textTheme.labelLarge
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                if (value?.submissionRev != null)
                  Text(l10n.jadeSlip_rev(value!.submissionRev!),
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: scheme.primary)),
              ],
            ),
            if (value != null) ...[
              const SizedBox(height: 6),
              Text(value.text,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.4)),
              if (value.needsHumanConfirmation)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: SlipSignatureBadge(
                    key: slipSignatureBadgeKeyFor('conclusion'),
                  ),
                ),
              if (value.by.isNotEmpty || value.at > 0) ...[
                const SizedBox(height: 6),
                Text(
                  l10n.jadeSlip_conclusionMeta(
                      value.by, slipFormatStamp(value.at)),
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
              if (value.evidence.isNotEmpty)
                Text(
                  l10n.jadeSlip_conclusionEvidence(value.evidence.length),
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

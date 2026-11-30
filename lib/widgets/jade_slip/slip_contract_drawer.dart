import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/jade_slip.dart';
import 'slip_formatters.dart';
import 'slip_handoff_strip.dart';
import 'slip_review_card.dart';
import 'slip_section_label.dart';
import 'slip_signature_badge.dart';

const Key slipContractDrawerKey = ValueKey<String>('jade-slip-contract-drawer');
const Key slipDrawerConclusionCardKey =
    ValueKey<String>('jade-slip-drawer-conclusion-card');
const Key slipGoalFieldKey = ValueKey<String>('jade-slip-goal-field');
const Key slipConstraintsFieldKey =
    ValueKey<String>('jade-slip-constraints-field');
const Key slipDoneWhenFieldKey = ValueKey<String>('jade-slip-done-when-field');
const Key slipAddDecisionKey = ValueKey<String>('jade-slip-add-decision');

/// 外轻内重：折叠时只有一行契约摘要；展开后仍是原来的三个可编辑契约字段，
/// 并且把决定 / 输入 / 产物 / 交接 / 动态 / 附件评论都收进来。
class SlipContractDrawer extends StatefulWidget {
  const SlipContractDrawer({
    super.key,
    required this.slip,
    required this.goalController,
    required this.constraintsController,
    required this.doneWhenController,
    required this.onTextChanged,
    required this.onAddDecision,
    required this.onEditConclusion,
    required this.agentNameOf,
    this.onOpenSession,
    this.detailsBuilder,
  });

  final JadeSlip slip;
  final TextEditingController goalController;
  final TextEditingController constraintsController;
  final TextEditingController doneWhenController;

  /// 直接复用编辑页的防抖保存链，不另起一套 controller / 写盘逻辑。
  final VoidCallback onTextChanged;
  final VoidCallback onAddDecision;
  final VoidCallback onEditConclusion;
  final String Function(String id) agentNameOf;
  final SlipSessionOpener? onOpenSession;
  final WidgetBuilder? detailsBuilder;

  @override
  State<SlipContractDrawer> createState() => _SlipContractDrawerState();
}

class _SlipContractDrawerState extends State<SlipContractDrawer> {
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant SlipContractDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slip.id != widget.slip.id) _expanded = false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final slip = widget.slip;
    return Material(
      key: slipContractDrawerKey,
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
      borderRadius: BorderRadius.circular(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Tooltip(
            message: l10n.jadeSlip_contractDetails,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    Icon(Icons.article_outlined,
                        size: 16, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.jadeSlip_contractSummary(
                          slip.contractVersion,
                          slip.decisions.length,
                          slip.handoffs.length,
                          slip.deliverables.length,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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
          ),
          if (_expanded) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SlipSectionLabel(label: l10n.jadeSlip_currentConclusion),
                  const SizedBox(height: 6),
                  SlipConclusionCard(
                    inkKey: slipDrawerConclusionCardKey,
                    conclusion: slip.currentConclusion,
                    onTap: widget.onEditConclusion,
                  ),
                  const SizedBox(height: 16),
                  _decisionsSection(context),
                  const SizedBox(height: 16),
                  SlipContractField(
                    fieldKey: slipGoalFieldKey,
                    controller: widget.goalController,
                    label: l10n.jadeSlip_goal,
                    hint: l10n.jadeSlip_goalHint,
                    onChanged: widget.onTextChanged,
                  ),
                  const SizedBox(height: 10),
                  SlipContractField(
                    fieldKey: slipConstraintsFieldKey,
                    controller: widget.constraintsController,
                    label: l10n.jadeSlip_constraints,
                    hint: l10n.jadeSlip_constraintsHint,
                    onChanged: widget.onTextChanged,
                  ),
                  const SizedBox(height: 10),
                  SlipContractField(
                    fieldKey: slipDoneWhenFieldKey,
                    controller: widget.doneWhenController,
                    label: l10n.jadeSlip_doneWhen,
                    hint: l10n.jadeSlip_doneWhenHint,
                    onChanged: widget.onTextChanged,
                  ),
                  const SizedBox(height: 16),
                  _inputsSection(context),
                  const SizedBox(height: 16),
                  _deliverablesSection(context),
                  const SizedBox(height: 16),
                  SlipSectionLabel(
                      label: l10n.jadeSlip_handoffs,
                      trailing: '${slip.handoffs.length}'),
                  const SizedBox(height: 6),
                  SlipHandoffStrip(
                    handoffs: slip.handoffs,
                    items: slip.items,
                    agentNameOf: widget.agentNameOf,
                    onOpenSession: widget.onOpenSession,
                  ),
                  const SizedBox(height: 16),
                  SlipSectionLabel(
                      label: l10n.jadeSlip_activity,
                      trailing: '${slip.events.length}'),
                  const SizedBox(height: 6),
                  SlipEventList(
                    events: slip.events,
                    items: slip.items,
                    agentNameOf: widget.agentNameOf,
                    onOpenSession: widget.onOpenSession,
                  ),
                  if (widget.detailsBuilder != null) ...[
                    const SizedBox(height: 16),
                    widget.detailsBuilder!(context),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _decisionsSection(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final slip = widget.slip;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SlipSectionLabel(
          label: l10n.jadeSlip_decisions,
          trailing: l10n.jadeSlip_contractVersion(slip.contractVersion),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: slipAddDecisionKey,
            onPressed: widget.onAddDecision,
            icon: const Icon(Icons.add, size: 16),
            label: Text(l10n.jadeSlip_addDecision),
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          ),
        ),
        if (slip.decisions.isEmpty)
          Text(l10n.jadeSlip_noDecisions, style: theme.textTheme.bodySmall)
        else
          for (final decision in slip.decisions)
            _decisionRow(context, decision),
      ],
    );
  }

  Widget _decisionRow(BuildContext context, JadeSlipDecision decision) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final actor = _actorName(decision.decidedBy, l10n);
    final meta = [
      if (actor.isNotEmpty) actor,
      if (decision.decidedAt > 0) slipFormatStamp(decision.decidedAt),
      if (decision.itemIds.isNotEmpty)
        l10n.jadeSlip_decisionItems(decision.itemIds.length),
    ].join(' · ');
    final canOpenSession = decision.sourceChannelId.isNotEmpty &&
        widget.onOpenSession != null;
    return InkWell(
      onTap: canOpenSession
          ? () => widget.onOpenSession!(
                decision.sourceChannelId,
                decision.decidedBy,
                actor,
              )
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.gavel_outlined, size: 16, color: scheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(decision.text, style: theme.textTheme.bodySmall),
                  if (meta.isNotEmpty)
                    Text(
                      meta,
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  if (decision.needsHumanConfirmation)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: SlipSignatureBadge(
                        key:
                            slipSignatureBadgeKeyFor('decision-${decision.id}'),
                      ),
                    ),
                ],
              ),
            ),
            if (canOpenSession)
              Icon(Icons.open_in_new, size: 14, color: scheme.primary),
          ],
        ),
      ),
    );
  }

  Widget _inputsSection(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final inputs = widget.slip.inputs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SlipSectionLabel(
            label: l10n.jadeSlip_inputs, trailing: '${inputs.length}'),
        const SizedBox(height: 6),
        if (inputs.isEmpty)
          Text(l10n.jadeSlip_noInputs, style: theme.textTheme.bodySmall)
        else
          for (final input in inputs)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.input_outlined, size: 15, color: scheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(input.name, style: theme.textTheme.bodySmall),
                        if (input.isLegacy)
                          Text('${input.legacyRaw}',
                              style: theme.textTheme.labelSmall)
                        else if (input.uri.isNotEmpty)
                          Text(input.uri, style: theme.textTheme.labelSmall),
                        if (input.version != null)
                          Text(l10n.jadeSlip_inputVersion(input.version!),
                              style: theme.textTheme.labelSmall),
                        if (input.fromSlipId != null &&
                            input.fromSlipId!.isNotEmpty)
                          Text(l10n.jadeSlip_inputFrom(input.fromSlipId!),
                              style: theme.textTheme.labelSmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Widget _deliverablesSection(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final deliverables = widget.slip.deliverables;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SlipSectionLabel(
            label: l10n.jadeSlip_deliverables,
            trailing: '${deliverables.length}'),
        const SizedBox(height: 6),
        if (deliverables.isEmpty)
          Text(l10n.jadeSlip_noDeliverables,
              style: theme.textTheme.bodySmall)
        else
          for (final deliverable in deliverables)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Icon(Icons.inventory_2_outlined,
                      size: 15, color: scheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${deliverable.name} · '
                      '${_deliverableKind(deliverable.kind, l10n)}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  if (deliverable.requiredByDefault)
                    Text(l10n.jadeSlip_deliverableRequired,
                        style: theme.textTheme.labelSmall),
                ],
              ),
            ),
      ],
    );
  }

  String _deliverableKind(String? kind, AppLocalizations l10n) =>
      switch (kind) {
        JadeSlipDeliverableKind.doc => l10n.jadeSlip_deliverableDoc,
        JadeSlipDeliverableKind.code => l10n.jadeSlip_deliverableCode,
        JadeSlipDeliverableKind.artifact => l10n.jadeSlip_deliverableArtifact,
        _ => l10n.jadeSlip_deliverableOther,
      };

  String _actorName(String id, AppLocalizations l10n) {
    if (id.isEmpty) return '';
    final resolved = widget.agentNameOf(id);
    return resolved.isEmpty ? l10n.jadeSlip_unknownActor : resolved;
  }
}

class SlipContractField extends StatelessWidget {
  const SlipContractField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.onChanged,
    this.fieldKey,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final VoidCallback onChanged;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return TextField(
      key: fieldKey,
      controller: controller,
      minLines: 1,
      maxLines: 4,
      keyboardType: TextInputType.multiline,
      style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        filled: true,
        fillColor: scheme.surfaceContainerHighest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary.withValues(alpha: 0.4)),
        ),
        contentPadding: const EdgeInsets.all(12),
      ),
      onChanged: (_) => onChanged(),
    );
  }
}

/// 审计动态：同类文案折叠计数；能找到执行会话时才可点开。
class SlipEventList extends StatelessWidget {
  const SlipEventList({
    super.key,
    required this.events,
    required this.items,
    required this.agentNameOf,
    this.onOpenSession,
  });

  final List<JadeSlipEvent> events;
  final List<JadeSlipItem> items;
  final String Function(String id) agentNameOf;
  final SlipSessionOpener? onOpenSession;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    if (events.isEmpty) {
      return Text(l10n.jadeSlip_noEvents, style: theme.textTheme.bodySmall);
    }
    String labelOf(JadeSlipEvent event) {
      if (event.kind != 'evidence') return event.text;
      final parts = event.text.split(' ');
      final uri = parts.length > 1 ? parts.last : event.text;
      final name = slipEvidenceName(uri);
      return name == uri ? event.text : l10n.jadeSlip_eventEvidence(name);
    }

    final groups = slipGroupEvents(events, labelOf);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final group in groups) _eventRow(context, group),
      ],
    );
  }

  Widget _eventRow(BuildContext context, SlipEventGroup group) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final event = group.event;
    JadeSlipItem? item;
    for (final candidate in items) {
      if (candidate.id == event.itemId) item = candidate;
    }
    final channelId = item?.sessionId ?? '';
    final canOpen = channelId.isNotEmpty && onOpenSession != null;
    final actor = event.displayName.isEmpty
        ? ''
        : (agentNameOf(event.actorId).isEmpty
            ? event.displayName
            : agentNameOf(event.actorId));
    final prefix = [
      slipFormatStamp(event.createdAt),
      if (actor.isNotEmpty) actor,
    ].join(' · ');
    final label =
        '$prefix · ${group.label}${group.count > 1 ? ' ×${group.count}' : ''}';
    final sheProxy = jadeSlipNeedsHumanConfirmation(
        event.actedByRole, event.humanConfirmed);
    return InkWell(
      onTap: canOpen
          ? () => onOpenSession!(
                channelId,
                item?.actorId ?? '',
                item?.actorName ?? '',
              )
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
                if (canOpen)
                  Icon(Icons.open_in_new, size: 14, color: scheme.primary),
              ],
            ),
            if (sheProxy)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: SlipSignatureBadge(
                  key: slipSignatureBadgeKeyFor('event-${event.id}'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

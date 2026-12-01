import '../../../l10n/app_localizations.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/jade_slip.dart';
import 'jade_slip_quick_create_seed.dart';
import 'quick_create_strings.dart';
import 'slip_draft.dart';
import 'slip_draft_client.dart';

typedef QuickCreateSlipCreator = Future<JadeSlip> Function(SlipDraft draft);
typedef QuickCreateDispatcher = Future<void> Function(
  JadeSlip slip,
  SlipDraft draft,
);
typedef QuickCreateDetailOpener = void Function(JadeSlip slip);
typedef QuickCreateBlankCreator = Future<void> Function();
typedef QuickCreateDraftResolver = Future<Map<String, dynamic>> Function(
  JadeSlipQuickCreateSeed seed,
);
typedef QuickCreateAttachmentPicker = Future<List<String>> Function();

class JadeSlipQuickCreateResult {
  const JadeSlipQuickCreateResult({
    required this.slip,
    required this.dispatched,
  });

  final JadeSlip slip;
  final bool dispatched;
}

/// Step 1「说意图」→ step 2「5 秒确认发车」.
///
/// Everything outside this widget is injected so the sheet can be tested with a
/// fake service: [onCreate] writes exactly one slip, [onDispatch] uses the
/// collapsed dispatch default, [onOpenDetail] is the caller's navigation. The
/// host draft frame goes through [SlipDraftClient]; any failure degrades to
/// [localSlipDraft] and still allows creating a slip.
Future<JadeSlipQuickCreateResult?> showJadeSlipQuickCreateSheet(
  BuildContext context, {
  JadeSlipQuickCreateSeed seed = const JadeSlipQuickCreateSeed(),
  required QuickCreateSlipCreator onCreate,
  required QuickCreateDispatcher onDispatch,
  QuickCreateDetailOpener? onOpenDetail,
  QuickCreateBlankCreator? onBlankCreate,
  QuickCreateDraftResolver? draftResolver,
  QuickCreateAttachmentPicker? pickAttachments,
  SlipDraftClient? draftClient,
}) {
  return showModalBottomSheet<JadeSlipQuickCreateResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: JadeSlipQuickCreateSheet(
        seed: seed,
        onCreate: onCreate,
        onDispatch: onDispatch,
        onOpenDetail: onOpenDetail,
        onBlankCreate: onBlankCreate,
        draftResolver: draftResolver,
        pickAttachments: pickAttachments,
        draftClient: draftClient,
      ),
    ),
  );
}

class JadeSlipQuickCreateSheet extends StatefulWidget {
  const JadeSlipQuickCreateSheet({
    super.key,
    this.seed = const JadeSlipQuickCreateSeed(),
    required this.onCreate,
    required this.onDispatch,
    this.onOpenDetail,
    this.onBlankCreate,
    this.draftResolver,
    this.pickAttachments,
    this.draftClient,
  });

  final JadeSlipQuickCreateSeed seed;
  final QuickCreateSlipCreator onCreate;
  final QuickCreateDispatcher onDispatch;
  final QuickCreateDetailOpener? onOpenDetail;
  final QuickCreateBlankCreator? onBlankCreate;
  final QuickCreateDraftResolver? draftResolver;
  final QuickCreateAttachmentPicker? pickAttachments;
  final SlipDraftClient? draftClient;

  @override
  State<JadeSlipQuickCreateSheet> createState() =>
      JadeSlipQuickCreateSheetState();
}

class JadeSlipQuickCreateSheetState
    extends State<JadeSlipQuickCreateSheet> {
  AppLocalizations get l10n => qcOf(context);
  late final TextEditingController _input;
  late JadeSlipQuickCreateSeed _seed;
  SlipDraft? _draft;
  bool _loading = false;
  bool _creating = false;
  int _requestSerial = 0;
  String? _hint;

  @override
  void initState() {
    super.initState();
    _seed = widget.seed;
    _input = TextEditingController(text: widget.seed.rawText);
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _resolveDraft(
    JadeSlipQuickCreateSeed seed,
  ) async {
    try {
      final resolver = widget.draftResolver;
      if (resolver != null) return await resolver(seed);
      final client = widget.draftClient ?? SlipDraftClient();
      return await client.draft(seed: seed);
    } catch (e) {
      return <String, dynamic>{'error': '$e'};
    }
  }

  JadeSlipQuickCreateSeed _currentSeed() =>
      _seed.copyWith(rawText: _input.text);

  Future<void> _onAiDraft() async {
    if (_loading || _creating) return;
    final text = _input.text.trim();
    if (text.isEmpty) {
      setState(() => _hint = qc(l10n, 'emptyIntent'));
      return;
    }
    final serial = ++_requestSerial;
    final seed = _currentSeed();
    setState(() {
      _loading = true;
      _hint = null;
    });
    final reply = await _resolveDraft(seed);
    if (!mounted || serial != _requestSerial) return;
    setState(() {
      _loading = false;
      _draft = slipDraftFromReply(reply, seed);
    });
  }

  /// User never waits for the model: skip immediately uses the local rules.
  void _skipDraft() {
    if (_loading != true) return;
    final text = _input.text.trim();
    if (text.isEmpty) {
      setState(() => _hint = qc(l10n, 'emptyIntent'));
      return;
    }
    _requestSerial++;
    final seed = _currentSeed();
    setState(() {
      _loading = false;
      _draft = localSlipDraft(seed);
    });
  }

  Future<void> _pickAttachments() async {
    final picker = widget.pickAttachments;
    if (picker == null) return;
    List<String> picked;
    try {
      picked = await picker();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _seed = _seed.copyWith(
        attachmentUris: <String>{..._seed.attachmentUris, ...picked}.toList(),
      );
    });
  }

  void _onBlankPressed() {
    final blank = widget.onBlankCreate;
    final navigator = Navigator.of(context);
    if (blank != null) {
      // Pop first: the legacy path may push the editor route immediately, and
      // popping afterwards would close that editor instead of the sheet.
      FocusManager.instance.primaryFocus?.unfocus();
      navigator.pop();
      unawaited(blank());
      return;
    }
    // Chat entry points have no legacy screen to hand off to: still create one
    // slip, using the pasted text as body and no structured contract fields.
    final seed = _currentSeed();
    setState(() {
      _draft = SlipDraft(
        seed: seed,
        title: jadeSlipFallbackTitle(seed),
        body: seed.composeBody(),
        degraded: true,
      );
    });
    unawaited(_finish(dispatch: false));
  }

  Future<void> _finish({required bool dispatch}) async {
    final draft = _draft;
    if (_creating || draft == null) return;
    setState(() => _creating = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    try {
      final slip = await widget.onCreate(draft);
      if (!mounted) return;
      // Close the sheet before dispatch / navigation: those may push a new
      // route and a later pop would close the wrong one. Unfocus first so no
      // focus-dependent widget stays attached while the route deactivates.
      FocusManager.instance.primaryFocus?.unfocus();
      navigator.pop(
        JadeSlipQuickCreateResult(slip: slip, dispatched: dispatch),
      );
      if (dispatch) {
        try {
          await widget.onDispatch(slip, draft);
        } catch (e) {
          messenger?.showSnackBar(
            SnackBar(content: Text('${qc(l10n, 'errorPrefix')}：$e')),
          );
        }
      } else {
        final opener = widget.onOpenDetail;
        if (opener != null) {
          opener(slip);
        } else {
          messenger?.showSnackBar(
            SnackBar(content: Text(qc(l10n, 'draftSaved'))),
          );
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _creating = false);
      messenger?.showSnackBar(
        SnackBar(content: Text('${qc(l10n, 'errorPrefix')}：$e')),
      );
    }
  }

  Future<void> _editText({
    required String field,
    required String title,
    required String initial,
    required ValueChanged<String> onSaved,
    int maxLines = 1,
  }) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _QuickCreateEditDialog(
        field: field,
        title: title,
        initial: initial,
        maxLines: maxLines,
      ),
    );
    if (!mounted || result == null) return;
    onSaved(result);
  }

  void _editField(String field, String label, String value) {
    unawaited(_editText(
      field: field,
      title: label,
      initial: value,
      maxLines: field == 'checklist' || field == 'deliverables' ? 5 : 2,
      onSaved: (text) {
        final draft = _draft;
        if (draft == null) return;
        final next = switch (field) {
          'title' => draft.copyWith(title: text.trim().isEmpty ? draft.title : text.trim()),
          'goal' => draft.copyWith(goal: text),
          'constraints' => draft.copyWith(constraints: text),
          'doneWhen' => draft.copyWith(doneWhen: text),
          'checklist' => draft.copyWith(
            items: <String>[
              for (final line in text.split('\n'))
                if (line.trim().isNotEmpty) line.trim(),
            ],
          ),
          'deliverables' => draft.copyWith(
            deliverables: <String>[
              for (final line in text.split('\n'))
                if (line.trim().isNotEmpty) line.trim(),
            ],
          ),
          _ => draft,
        };
        setState(() => _draft = next);
      },
    ));
  }

  void _editExecutor(SlipDraft draft) {
    final current = draft.suggestedExecutor;
    unawaited(_editText(
      field: 'executor',
      title: qc(l10n, 'executorLabel'),
      initial: current?.name ?? '',
      onSaved: (text) {
        final name = text.trim();
        setState(() {
          _draft = draft.copyWith(
            clearExecutor: name.isEmpty,
            suggestedExecutor: name.isEmpty
                ? null
                : SlipSuggestedExecutor(
                    kind: current?.kind ?? 'agent',
                    id: current?.id ?? '',
                    name: name,
                    reason: current?.reason ?? '',
                  ),
          );
        });
      },
    ));
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    draft == null ? qc(l10n, 'intentStep') : qc(l10n, 'confirmStep'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
                if (draft != null)
                  TextButton(
                    onPressed: () => setState(() => _draft = null),
                    child: Text(qc(l10n, 'back')),
                  )
                else
                  TextButton(
                    key: const ValueKey('quick-create-blank-form'),
                    onPressed: _onBlankPressed,
                    child: Text(qc(l10n, 'blankForm')),
                  ),
              ],
            ),
            if (draft == null) _buildIntentStep() else _buildPreview(draft),
          ],
        ),
      ),
    );
  }

  Widget _buildIntentStep() {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('quick-create-input'),
          controller: _input,
          minLines: 3,
          maxLines: 7,
          textInputAction: TextInputAction.newline,
          decoration: InputDecoration(
            hintText: qc(l10n, 'intentHint'),
            alignLabelWithHint: true,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) {
            if (_hint != null) setState(() => _hint = null);
          },
        ),
        if (_hint != null) ...[
          const SizedBox(height: 6),
          Text(_hint!, style: TextStyle(color: scheme.error, fontSize: 12)),
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            if (_seed.attachmentUris.isNotEmpty)
              Text(
                '${qc(l10n, 'attachmentCount')} ${_seed.attachmentUris.length}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const Spacer(),
            if (widget.pickAttachments != null)
              TextButton.icon(
                key: const ValueKey('quick-create-pick-attachments'),
                onPressed: () => unawaited(_pickAttachments()),
                icon: const Icon(Icons.attach_file, size: 16),
                label: Text(qc(l10n, 'pickFromPouch')),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (_loading)
          OutlinedButton(
            key: const ValueKey('quick-create-skip'),
            onPressed: _skipDraft,
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 8),
                Text('…'),
              ],
            ),
          ),
        FilledButton(
          key: const ValueKey('quick-create-ai'),
          onPressed: _loading || _creating ? null : () => unawaited(_onAiDraft()),
          child: Text(_loading ? '${qc(l10n, 'aiDraft')}…' : qc(l10n, 'aiDraft')),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const ValueKey('quick-create-blank'),
          onPressed: _creating ? null : _onBlankPressed,
          child: Text(qc(l10n, 'blankSlip')),
        ),
      ],
    );
  }

  Widget _buildPreview(SlipDraft draft) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final executor = draft.suggestedExecutor;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (draft.degraded) ...[
          Container(
            key: const ValueKey('quick-create-degraded'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              qc(l10n, 'degradedNotice'),
              style: theme.textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 10),
        ],
        Card(
          key: const ValueKey('quick-create-preview'),
          margin: EdgeInsets.zero,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _previewRow(
                field: 'title',
                label: qc(l10n, 'titleLabel'),
                value: draft.title,
                onTap: () => _editField('title', qc(l10n, 'titleLabel'), draft.title),
              ),
              _previewRow(
                field: 'goal',
                label: qc(l10n, 'goalLabel'),
                value: draft.goal,
                onTap: () => _editField('goal', qc(l10n, 'goalLabel'), draft.goal),
              ),
              _previewRow(
                field: 'constraints',
                label: qc(l10n, 'constraintsLabel'),
                value: draft.constraints,
                onTap: () => _editField(
                  'constraints',
                  qc(l10n, 'constraintsLabel'),
                  draft.constraints,
                ),
              ),
              _previewRow(
                field: 'doneWhen',
                label: qc(l10n, 'doneWhenLabel'),
                value: draft.doneWhen,
                onTap: () =>
                    _editField('doneWhen', qc(l10n, 'doneWhenLabel'), draft.doneWhen),
              ),
              _previewRow(
                field: 'checklist',
                label: qc(l10n, 'checklistLabel'),
                value: draft.items.join('\n'),
                onTap: () => _editField(
                  'checklist',
                  qc(l10n, 'checklistLabel'),
                  draft.items.join('\n'),
                ),
              ),
              _previewRow(
                field: 'deliverables',
                label: qc(l10n, 'deliverablesLabel'),
                value: draft.deliverables.join('\n'),
                onTap: () => _editField(
                  'deliverables',
                  qc(l10n, 'deliverablesLabel'),
                  draft.deliverables.join('\n'),
                ),
              ),
              _previewRow(
                field: 'executor',
                label: qc(l10n, 'executorLabel'),
                value: executor?.display ?? '',
                onTap: () => _editExecutor(draft),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        FilledButton(
          key: const ValueKey('quick-create-dispatch'),
          onPressed: _creating ? null : () => unawaited(_finish(dispatch: true)),
          child: Text(qc(l10n, 'createAndDispatch')),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const ValueKey('quick-create-save'),
          onPressed: _creating ? null : () => unawaited(_finish(dispatch: false)),
          child: Text(qc(l10n, 'saveDraftOnly')),
        ),
      ],
    );
  }

  Widget _previewRow({
    required String field,
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return InkWell(
      key: ValueKey('quick-create-$field'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value.trim().isEmpty ? qc(l10n, 'none') : value,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

/// Inline light-edit dialog. It owns its [TextEditingController] so the
/// controller is disposed together with the dialog route — disposing it from
/// the caller right after `Navigator.pop` leaves the TextField alive during the
/// pop animation and throws "used after being disposed".
class _QuickCreateEditDialog extends StatefulWidget {
  const _QuickCreateEditDialog({
    required this.field,
    required this.title,
    required this.initial,
    required this.maxLines,
  });

  final String field;
  final String title;
  final String initial;
  final int maxLines;

  @override
  State<_QuickCreateEditDialog> createState() => _QuickCreateEditDialogState();
}

class _QuickCreateEditDialogState extends State<_QuickCreateEditDialog> {
  AppLocalizations get l10n => qcOf(context);
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          key: ValueKey('quick-create-edit-${widget.field}'),
          controller: _controller,
          autofocus: true,
          maxLines: widget.maxLines,
          decoration: InputDecoration(hintText: qc(l10n, 'editDialogHint')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(qc(l10n, 'cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _controller.text),
            child: Text(qc(l10n, 'save')),
          ),
        ],
      );
}

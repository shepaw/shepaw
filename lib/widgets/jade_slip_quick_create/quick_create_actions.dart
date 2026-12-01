import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/jade_slip.dart';
import '../../models/store_attachment_ref.dart';
import '../../screens/jade_slip_dispatch.dart';
import '../../screens/jade_slip_editor_screen.dart';
import '../../services/jade_slip_service.dart';
import '../../widgets/chat/storage_file_picker_screen.dart';
import 'jade_slip_quick_create_seed.dart';
import 'jade_slip_quick_create_sheet.dart';
import 'quick_create_strings.dart';
import 'slip_draft.dart';
import 'slip_draft_client.dart';

/// Production wiring for the quick-create sheet. Kept out of the sheet itself
/// so widget tests can inject fakes without dragging in storage / navigation.
class JadeSlipQuickCreateActions {
  const JadeSlipQuickCreateActions._();

  /// Create exactly one slip. `create` writes the structured contract; a
  /// follow-up `update` (same slip id) only adds fields `create` has no
  /// parameter for: source channel, pouch inputs and deliverables.
  static Future<JadeSlip> createSlip(SlipDraft draft) async {
  final l10n = qcFallbackL10n();
    final service = JadeSlipService.instance;
    final executor = draft.suggestedExecutor;
    final agent = executor != null &&
        (executor.kind.isEmpty || executor.kind == 'agent');
    final slip = await service.create(
      title: draft.title.trim().isEmpty ? qc(l10n, 'newSlipTitle') : draft.title,
      body: draft.body,
      goal: draft.goal,
      constraints: draft.constraints,
      doneWhen: draft.doneWhen,
      items: <JadeSlipItem>[
        for (final text in draft.items)
          JadeSlipItem(id: JadeSlipItem.newId(), text: text),
      ],
      // 清单已在第 2 步预览卡里被用户改过，不能再从原始粘贴正文里
      // 重新解析 `- [ ]` 把删掉的项加回来。
      parseMarkdownItems: false,
      assigneeAgentId: agent ? executor.id : '',
      assigneeAgentName: agent ? executor.name : '',
    );
    final inputs = <JadeSlipInput>[
      for (final uri in draft.seed.attachmentUris)
        if (uri.trim().isNotEmpty) JadeSlipInput(uri: uri.trim()),
    ];
    final deliverables = <JadeSlipDeliverable>[
      for (final name in draft.deliverables)
        if (name.trim().isNotEmpty) JadeSlipDeliverable(name: name.trim()),
    ];
    final channelId = draft.seed.sourceChannelId.trim();
    if (channelId.isEmpty && inputs.isEmpty && deliverables.isEmpty) {
      return slip;
    }
    return service.update(slip.copyWith(
      sourceChannelId: channelId,
      inputs: inputs,
      deliverables: deliverables,
    ));
  }

  /// One-step dispatch: reuse the default session target, no second dialog.
  static Future<void> dispatchSlip(BuildContext context, JadeSlip slip) =>
      dispatchJadeSlipWithDefaultSession(context, slip);

  /// 「仅保存草稿」→ open the detail page.
  static Future<void> openDetail(BuildContext context, JadeSlip slip) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => JadeSlipEditorScreen(
            slipId: slip.id,
            initialSlip: slip,
          ),
        ),
      );

  /// Legacy blank-slip escape hatch for entry points without their own screen.
  static Future<void> createBlankSlip(BuildContext context) async {
    final title = AppLocalizations.of(context).jadeSlip_untitled;
    final slip = await JadeSlipService.instance.create(title: title);
    if (!context.mounted) return;
    await openDetail(context, slip);
  }

  /// Pouch file picker (chat / slip attachments already use it). Local OS file
  /// picking is intentionally NOT wired here: it needs the slip-scope upload
  /// path, which is owned by the editor. Chat entry points prefill
  /// `attachmentUris` from message metadata instead.
  static Future<List<String>> pickAttachmentUris(BuildContext context) async {
    final refs = await Navigator.of(context).push<List<StoreAttachmentRef>>(
      MaterialPageRoute<List<StoreAttachmentRef>>(
        builder: (_) => const StorageFilePickerScreen(maxSelection: 9),
      ),
    );
    if (refs == null) return const <String>[];
    return <String>[
      for (final ref in refs)
        if (ref.storeUri.startsWith('pouch://')) ref.storeUri,
    ];
  }
}

/// Default entry point used by the chat menu, the chat drawer and the + button.
/// Every callback can be overridden (tests, or a screen with its own detail
/// navigation / blank-create path).
Future<JadeSlipQuickCreateResult?> showJadeSlipQuickCreate(
  BuildContext context, {
  JadeSlipQuickCreateSeed seed = const JadeSlipQuickCreateSeed(),
  QuickCreateSlipCreator? onCreate,
  QuickCreateDispatcher? onDispatch,
  QuickCreateDetailOpener? onOpenDetail,
  QuickCreateBlankCreator? onBlankCreate,
  QuickCreateDraftResolver? draftResolver,
  QuickCreateAttachmentPicker? pickAttachments,
  SlipDraftClient? draftClient,
}) {
  return showJadeSlipQuickCreateSheet(
    context,
    seed: seed,
    onCreate: onCreate ?? JadeSlipQuickCreateActions.createSlip,
    onDispatch: onDispatch ??
        (slip, _) => JadeSlipQuickCreateActions.dispatchSlip(context, slip),
    onOpenDetail: onOpenDetail ??
        (slip) =>
            unawaited(JadeSlipQuickCreateActions.openDetail(context, slip)),
    onBlankCreate: onBlankCreate ??
        () => JadeSlipQuickCreateActions.createBlankSlip(context),
    draftResolver: draftResolver,
    pickAttachments: pickAttachments ??
        () => JadeSlipQuickCreateActions.pickAttachmentUris(context),
    draftClient: draftClient,
  );
}

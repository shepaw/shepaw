import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';

import '../../../l10n/app_localizations.dart';

/// 纯函数（离线草稿 / 创建动作）拿不到 BuildContext 时的兜底：按系统 locale
/// 取对应文案。跟随系统语言是绝大多数用户的行为；在 App 内手动切换语言时，
/// 有 context 的调用方会把自己的 AppLocalizations 传进来覆盖它。
AppLocalizations qcFallbackL10n() =>
    lookupAppLocalizations(PlatformDispatcher.instance.locale);

/// widget 里安全取 l10n：某些测试脚手架 / 嵌入式宿主没挂 localizationsDelegates
/// 时，`AppLocalizations.of` 会抛空断言；这里退回系统 locale，不让整页崩掉。
AppLocalizations qcOf(BuildContext context) =>
    Localizations.of<AppLocalizations>(context, AppLocalizations) ??
    qcFallbackL10n();

/// 轻量化发起 / 聊天转玉简 / 列表徽标用到的文案，全部走 arb + AppLocalizations。
///
/// 这些字符串曾经集中在一个 const Map 里，英文 locale 下仍显示中文；现在统一
/// 由 `app_zh.arb` / `app_en.arb` 生成 getter。`qc` 只做 key → getter 的分派，
/// 不持有任何文案，避免再出现第二套真值来源。
String qc(AppLocalizations l10n, String key) => switch (key) {
      'intentStep' => l10n.quickCreateIntentStep,
      'confirmStep' => l10n.quickCreateConfirmStep,
      'intentHint' => l10n.quickCreateIntentHint,
      'aiDraft' => l10n.quickCreateAiDraft,
      'blankSlip' => l10n.quickCreateBlankSlip,
      'blankForm' => l10n.quickCreateBlankForm,
      'pickFromPouch' => l10n.quickCreatePickFromPouch,
      'attachmentCount' => l10n.quickCreateAttachmentCount,
      'skipDraft' => l10n.quickCreateSkipDraft,
      'degradedNotice' => l10n.quickCreateDegradedNotice,
      'emptyIntent' => l10n.quickCreateEmptyIntent,
      'createAndDispatch' => l10n.quickCreateCreateAndDispatch,
      'saveDraftOnly' => l10n.quickCreateSaveDraftOnly,
      'titleLabel' => l10n.quickCreateTitleLabel,
      'goalLabel' => l10n.quickCreateGoalLabel,
      'constraintsLabel' => l10n.quickCreateConstraintsLabel,
      'doneWhenLabel' => l10n.quickCreateDoneWhenLabel,
      'checklistLabel' => l10n.quickCreateChecklistLabel,
      'deliverablesLabel' => l10n.quickCreateDeliverablesLabel,
      'executorLabel' => l10n.quickCreateExecutorLabel,
      'none' => l10n.quickCreateNone,
      'editDialogTitle' => l10n.quickCreateEditDialogTitle,
      'editDialogHint' => l10n.quickCreateEditDialogHint,
      'save' => l10n.quickCreateSave,
      'cancel' => l10n.quickCreateCancel,
      'back' => l10n.quickCreateBack,
      'errorPrefix' => l10n.quickCreateErrorPrefix,
      'convertToSlip' => l10n.quickCreateConvertToSlip,
      'convertDiscussion' => l10n.quickCreateConvertDiscussion,
      'reviewFilter' => l10n.quickCreateReviewFilter,
      'agentFilter' => l10n.quickCreateAgentFilter,
      'agentFilterAll' => l10n.quickCreateAgentFilterAll,
      'agentFilterUnassigned' => l10n.quickCreateAgentFilterUnassigned,
      'badgeReview' => l10n.quickCreateBadgeReview,
      'badgeBlocked' => l10n.quickCreateBadgeBlocked,
      'badgeGaps' => l10n.quickCreateBadgeGaps,
      'changeSession' => l10n.quickCreateChangeSession,
      'sessionReuse' => l10n.quickCreateSessionReuse,
      'sessionFresh' => l10n.quickCreateSessionFresh,
      'draftSaved' => l10n.quickCreateDraftSaved,
      'newSlipTitle' => l10n.quickCreateNewSlipTitle,
      'discussionPrefix' => l10n.quickCreateDiscussionPrefix,
      'attachmentsPrefix' => l10n.quickCreateAttachmentsPrefix,
      'degradedSuffix' => l10n.quickCreateDegradedSuffix,
      _ => key,
    };

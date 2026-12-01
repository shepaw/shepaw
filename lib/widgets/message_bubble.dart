import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:markdown/markdown.dart' as md;
import '../l10n/app_localizations.dart';
import '../models/client_device_info.dart';
import '../models/instruction_message.dart';
import '../models/llm_token_usage.dart';
import '../models/message.dart';
import '../screens/instruction_set_editor_screen.dart';
import '../services/instruction_set_service.dart';
import '../controllers/chat_message_window.dart';
import '../theme/app_theme.dart';
import '../utils/progress_content_utils.dart';
import '../utils/session_utils.dart';
import 'copyable_code_block.dart';
import 'markdown_link_opener.dart';
import 'store_uri_link_syntax.dart';
import 'voice_message_bubble.dart';
import 'image_message_bubble.dart';
import 'image_grid_bubble.dart';
import 'attachment_refs_bubble.dart';
import '../services/messaging/host_attachment_sync.dart';
import 'file_message_bubble.dart';
import 'action_confirmation_buttons.dart';
import 'single_select_bubble.dart';
import 'multi_select_bubble.dart';
import 'file_upload_bubble.dart';
import 'form_bubble.dart';
import 'form_field_shape.dart';
import '../models/progress_step.dart';
import 'collapsible_message_bubble.dart';
import 'progress_steps_view.dart';
import 'permission_audit_bubble.dart';
import 'chat/plan_approval_card.dart';
import '../services/approval/cli_audit_fold.dart';
import 'chat/cli_approval_card.dart';
import 'chat/pending_form_dock.dart'
    show DockedInteractionPlaceholder, pendingQuestionKind;
import 'chat/dispatch_card.dart';
import 'chat/relay_approval_card.dart';
import 'miniapp/miniapp_chat_card.dart';
import 'avatar_image.dart';
import 'chat/sticky_in_view_header.dart';
import '../services/she_service.dart';
import '../services/messaging/message_implicit_prompt.dart';
import '../services/group/group_task_status.dart';

class MessageBubble extends StatelessWidget {
  static const double avatarSize = 32;
  static const double avatarGap = 8;

  final Message message;
  final bool isMyMessage;
  final bool isStreaming;
  final VoidCallback? onStop;
  final void Function(String confirmationId, String actionId, String actionLabel)? onActionSelected;
  final void Function(String selectId, String optionId, String optionLabel)? onSingleSelectSubmitted;
  final void Function(String selectId, List<String> optionIds, String summary)? onMultiSelectSubmitted;
  final void Function(String uploadId, List<Map<String, dynamic>> files, String summary)? onFileUploadSubmitted;
  final void Function(String formId, Map<String, dynamic> values, String summary)? onFormSubmitted;
  /// deferred 表单的「不回答」：只关卡，不开新回合。
  final void Function(String formId)? onFormDeclined;
  final void Function(bool approved, {String? feedback, List<String>? skippedTaskIds})? onPlanApprovalResponded;
  final Message? quotedMessage;
  final VoidCallback? onQuoteTap;
  final bool showQuote;
  final List<Message> allImageMessages;
  final int imageIndex;
  final List<Message>? groupedImageMessages;
  final Map<String, int> imageIndexMap;
  final VoidCallback? onAvatarTap;

  /// 发送者的自定义头像（emoji / 本地文件路径 / URL）。
  /// 非空时优先用于渲染头像，覆盖从 [message.from.name] 提取的 emoji 逻辑。
  final String? senderAvatar;

  /// When `true`, the action-confirmation card (if rendered) shows an
  /// "offline — will reconnect on tap" hint. Pass the negation of whatever
  /// `isAgentOnline` signal the screen has. Default `false` keeps the
  /// legacy look when the caller doesn't plumb the value through.
  final bool isAgentOffline;

  /// 这条消息上的待处理审批卡停靠在输入框上方；气泡里只留占位。
  final bool interactionDocked;

  /// When `true`, message text can be selected (long-press flow).
  final bool textSelectionEnabled;

  /// Key for the [SelectionArea] wrapping message text.
  final GlobalKey<SelectionAreaState>? selectionAreaKey;

  /// Focus node for the [SelectionArea] selection handles.
  final FocusNode? selectionFocusNode;

  /// When `true`, the context menu is open on this message.
  final bool isContextMenuActive;

  /// Called with the current [SelectedContent] whenever the text selection
  /// inside the [SelectionArea] changes (e.g. handles dragged to narrow the
  /// long-press select-all). Lets the caller copy the user's actual selection.
  final ValueChanged<SelectedContent?>? onSelectionChanged;

  /// Whether to show the sender name above the bubble (group chats only).
  final bool showSenderName;

  /// Whether to show the avatar widget.
  final bool showAvatar;

  /// When avatar is hidden in group consecutive mode, keep a spacer so
  /// bubbles stay indented. Ignored when [showAvatar] is true.
  final bool reserveAvatarSpace;

  /// When `true`, author chrome (avatar + name) sticks to the top of this
  /// message's visible area while scrolling.
  final bool stickySenderName;

  /// Store workspace roots used to resolve relative markdown links
  /// like `[docs/good.md](docs/good.md)`.
  final List<String> workspaceUris;

  /// Group-chat: hide the bubble body (user preference).
  final bool bodyCollapsed;

  /// 是否是会话里最新的一条消息。
  ///
  /// 长回答只在「已经翻过去的历史」里折叠；刚结束的这条保持展开，否则
  /// 流式结束的那一刻正文会突然换成一行「详情」，看起来就像输出丢了。
  final bool isLatestMessage;

  /// Group-chat: tap handler for the author-bar collapse control.
  final VoidCallback? onToggleBodyCollapse;

  /// Extra listenables (e.g. item positions) that trigger sticky recalculation.
  final List<Listenable> stickyScrollListenables;

  /// List viewport key for sticky Y measurement.
  final GlobalKey? stickyViewportKey;

  const MessageBubble({
    Key? key,
    required this.message,
    required this.isMyMessage,
    this.isStreaming = false,
    this.onStop,
    this.onActionSelected,
    this.onSingleSelectSubmitted,
    this.onMultiSelectSubmitted,
    this.onFileUploadSubmitted,
    this.onFormSubmitted,
    this.onFormDeclined,
    this.onPlanApprovalResponded,
    this.quotedMessage,
    this.onQuoteTap,
    this.showQuote = true,
    this.allImageMessages = const [],
    this.imageIndex = 0,
    this.groupedImageMessages,
    this.imageIndexMap = const {},
    this.onAvatarTap,
    this.senderAvatar,
    this.isAgentOffline = false,
    this.interactionDocked = false,
    this.textSelectionEnabled = false,
    this.selectionAreaKey,
    this.selectionFocusNode,
    this.onSelectionChanged,
    this.isContextMenuActive = false,
    this.showSenderName = true,
    this.showAvatar = true,
    this.reserveAvatarSpace = false,
    this.stickySenderName = false,
    this.workspaceUris = const [],
    this.bodyCollapsed = false,
    this.isLatestMessage = false,
    this.onToggleBodyCollapse,
    this.stickyScrollListenables = const [],
    this.stickyViewportKey,
  }) : super(key: key);

  static MarkdownStyleSheet? _cachedMyStyleSheet;
  static MarkdownStyleSheet? _cachedOtherStyleSheet;
  static Color? _cachedPrimaryColor;
  static Brightness? _cachedBrightness;
  // Bump when other-message typography/colors change so hot reload refreshes.
  static const int _styleSheetVersion = 3;
  static int? _cachedStyleSheetVersion;

  static MarkdownStyleSheet _getStyleSheet(
    bool isMyMessage,
    ColorScheme colorScheme,
  ) {
    if (_cachedPrimaryColor != colorScheme.primary ||
        _cachedBrightness != colorScheme.brightness ||
        _cachedStyleSheetVersion != _styleSheetVersion) {
      _cachedMyStyleSheet = null;
      _cachedOtherStyleSheet = null;
      _cachedPrimaryColor = colorScheme.primary;
      _cachedBrightness = colorScheme.brightness;
      _cachedStyleSheetVersion = _styleSheetVersion;
    }
    if (isMyMessage) {
      return _cachedMyStyleSheet ??= _buildStyleSheet(true, colorScheme);
    } else {
      return _cachedOtherStyleSheet ??= _buildStyleSheet(false, colorScheme);
    }
  }

  static MarkdownStyleSheet _buildStyleSheet(
    bool isMyMessage,
    ColorScheme colorScheme,
  ) {
    final textColor =
        isMyMessage ? Colors.white : colorScheme.onSurface;
    return MarkdownStyleSheet(
      p: TextStyle(color: textColor, fontSize: 15, height: 1.5),
      h1: TextStyle(color: textColor, fontSize: 22, fontWeight: FontWeight.bold),
      h2: TextStyle(color: textColor, fontSize: 20, fontWeight: FontWeight.bold),
      h3: TextStyle(color: textColor, fontSize: 18, fontWeight: FontWeight.bold),
      h4: TextStyle(color: textColor, fontSize: 16, fontWeight: FontWeight.bold),
      h5: TextStyle(color: textColor, fontSize: 15, fontWeight: FontWeight.bold),
      h6: TextStyle(color: textColor, fontSize: 14, fontWeight: FontWeight.bold),
      em: TextStyle(color: textColor, fontStyle: FontStyle.italic),
      strong: TextStyle(color: textColor, fontWeight: FontWeight.bold),
      a: TextStyle(color: isMyMessage ? Colors.lightBlueAccent : Colors.blue, decoration: TextDecoration.underline),
      code: TextStyle(
        color: isMyMessage ? Colors.white : colorScheme.onSurface,
        backgroundColor: isMyMessage
            ? Colors.white24
            : colorScheme.outline.withValues(alpha: 0.45),
        fontFamily: 'monospace',
        fontSize: 13,
      ),
      codeblockDecoration: BoxDecoration(
        color: isMyMessage ? Colors.white12 : colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
      ),
      codeblockPadding: const EdgeInsets.all(10),
      blockquoteDecoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            color: isMyMessage ? Colors.white54 : colorScheme.outline,
            width: 3,
          ),
        ),
      ),
      blockquotePadding: const EdgeInsets.only(left: 10, top: 4, bottom: 4),
      listBullet: TextStyle(color: textColor, fontSize: 15),
      tableHead: TextStyle(color: textColor, fontWeight: FontWeight.bold),
      tableBody: TextStyle(color: textColor),
      tableBorder: TableBorder.all(
        color: isMyMessage ? Colors.white38 : colorScheme.outline,
        width: 1,
      ),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: isMyMessage ? Colors.white38 : colorScheme.outline,
            width: 1,
          ),
        ),
      ),
    );
  }

  /// Old host rows may still carry a sender-side `[implicit]` hint in
  /// `content`; hide it at render time without rewriting storage.
  ///
  /// 引擎内置标记（`<local-command-caveat>` 等）同理：那是引擎加的包装，不是
  /// 用户说的话，只留里面的内容。存库那头已经剥过（见
  /// [SessionUtils.visibleMessageContent]），这里兜住旧数据和流式过来的。
  String get _displayContent {
    final text = SessionUtils.stripEngineMarkup(
      MessageImplicitPrompt.stripImplicitBlocks(message.content),
    );
    // 带结构化附件的消息：正文里发送端拼的「📷 Image: …」和指向它自己
    // store 的 pouch:// 链接都别再显示，附件由下面的气泡画。
    if (hostAttachmentRefs(message.metadata?['attachments']).isNotEmpty) {
      return stripAttachmentCaption(text);
    }
    return text;
  }

  /// 主机回传、且本机没有画成乐观气泡的附件引用。
  /// 发送端自己的两条图片气泡还在时，这里返回空，避免同一张图画两遍。
  List<Map<String, dynamic>> get _attachmentRefs =>
      hostAttachmentRefsNotShownLocally(
        message.metadata?['attachments'],
        allImageMessages,
      );

  /// 卡片自己已经画了标题或提问。消息正文如果只是同一句，再画一遍就是
  /// 气泡里两个一样的标题。正文还有别的话时照常显示。
  bool _bodyRepeatsCardHeading(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    final metadata = message.metadata;
    if (metadata == null) return false;
    bool same(Object? raw, {required bool titleFirst}) {
      final card = FormFieldShape.stringKeyMap(raw);
      if (card == null) return false;
      final title = FormFieldShape.asString(card['title'])?.trim() ?? '';
      final prompt = FormFieldShape.asString(card['prompt'])?.trim() ?? '';
      final heading = titleFirst
          ? (title.isNotEmpty ? title : prompt)
          : (prompt.isNotEmpty ? prompt : title);
      return heading.isNotEmpty && heading == trimmed;
    }

    return same(metadata['form'], titleFirst: true) ||
        same(metadata['single_select'], titleFirst: false) ||
        same(metadata['multi_select'], titleFirst: false) ||
        same(metadata['file_upload'], titleFirst: false) ||
        same(metadata['action_confirmation'], titleFirst: false);
  }

  @override
  Widget build(BuildContext context) {
    // 审核消息卡片 - 全宽居中显示
    if (message.type == MessageType.permissionAudit) {
      return PermissionAuditBubble(message: message);
    }

    // 系统消息
    if (message.isSystemMessage) {
      // She 派发卡片：以系统消息落库，按 metadata 渲染为卡片
      final dispatchMeta = message.metadata;
      if (dispatchMeta?['dispatch_status'] == true) {
        return DispatchStatusCard(message: message);
      }
      if (dispatchMeta?['dispatch_confirm'] != null) {
        return DispatchConfirmCard(message: message);
      }
      if (dispatchMeta?['group_approval_bridge'] != null) {
        return GroupApprovalBridgeCard(message: message);
      }
      if (dispatchMeta?['relay_approval'] != null) {
        return RelayApprovalCard(message: message);
      }
      if (dispatchMeta?['group_session_action'] != null ||
          dispatchMeta?['session_action'] != null) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Center(child: GroupSessionSwitchCard(message: message)),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _displayContent,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    // 普通消息
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: _buildNormalMessage(context),
    );
  }

  Widget _buildNormalMessage(BuildContext context) {
    // Group non-my: sticky header carries avatar + name above the bubble
    // (no left indent under the chrome; bubble width follows content).
    if (stickySenderName) {
      // Collapsed: conversation-list style row; tap anywhere to expand.
      if (bodyCollapsed) {
        return _buildCollapsedListTile(context);
      }

      final canToggle = onToggleBodyCollapse != null;
      final showFullChrome = showSenderName || showAvatar;
      final showChromeInFlow = showFullChrome || canToggle;
      return StickyInViewHeader(
        enabled: true,
        showHeaderInFlow: showChromeInFlow,
        stuckBackground: Theme.of(context).scaffoldBackgroundColor,
        scrollListenables: stickyScrollListenables,
        viewportKey: stickyViewportKey,
        bubbleTopRadius: 16,
        header: showFullChrome
            ? _buildStickyAuthorChrome(context)
            : _buildCollapseOnlyChrome(context),
        child: _buildBubbleBody(context),
      );
    }

    // DM / my messages / group without sticky: classic row layout.
    // DM: no avatar. Group my-messages may still show trailing avatar.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment:
          isMyMessage ? MainAxisAlignment.end : MainAxisAlignment.start,
      children: [
        if (!isMyMessage && (showAvatar || reserveAvatarSpace)) ...[
          _buildLeadingAvatarSlot(context),
          const SizedBox(width: avatarGap),
        ],
        Flexible(child: _buildBubbleBody(context)),
        if (isMyMessage && showAvatar) ...[
          const SizedBox(width: avatarGap),
          _buildTrailingAvatarSlot(context),
        ],
      ],
    );
  }

  String _senderDisplayName(BuildContext context) {
    if (message.from.id == SheService.sheId) {
      return SheService.resolveDisplayName(
        message.from.name,
        AppLocalizations.of(context).she_name,
      );
    }
    return message.from.name;
  }

  Widget? _buildTaskStatusChip(BuildContext context) {
    if (isMyMessage || !message.from.isAgent) return null;
    final info = GroupTaskStatusParser.displayInfo(
      content: _displayContent,
      metadata: message.metadata,
    );
    if (info == null) return null;

    final l10n = AppLocalizations.of(context);
    final (label, color) = switch (info.status) {
      GroupMemberTaskStatus.done => (
          l10n.group_taskStatusDone,
          Colors.green,
        ),
      GroupMemberTaskStatus.pending => (
          l10n.group_taskStatusPending,
          Colors.orange,
        ),
      GroupMemberTaskStatus.missing => (
          l10n.group_taskStatusUnmarked,
          Colors.grey,
        ),
    };
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color is MaterialColor ? color[800] : color,
        ),
      ),
    );
    final reason = info.reason;
    if (reason == null || reason.isEmpty) return chip;
    return Tooltip(message: reason, child: chip);
  }

  /// Collapsed body: home conversation-list style; tap row to expand.
  Widget _buildCollapsedListTile(BuildContext context) {
    final onToggle = onToggleBodyCollapse;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              _buildLeadingAvatarSlot(context, forceVisible: true),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  _senderDisplayName(context),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (_buildTaskStatusChip(context)
                                  case final chip?) ...[
                                const SizedBox(width: 6),
                                chip,
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        _buildTimestampLabel(
                          fontSize: 12,
                          color: Colors.grey[500],
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _collapsedPreviewText(context),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey[500],
                      ),
                    ),
                  ],
                ),
              ),
              if (onToggle != null) ...[
                const SizedBox(width: 4),
                Icon(
                  Icons.expand_more,
                  size: 20,
                  color: Colors.grey[600],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _collapsedPreviewText(BuildContext context) {
    switch (message.type) {
      case MessageType.image:
        final name = message.metadata?['name'] as String?;
        return (name != null && name.isNotEmpty) ? name : '🖼';
      case MessageType.file:
        final name = message.metadata?['name'] as String?;
        return (name != null && name.isNotEmpty)
            ? name
            : AppLocalizations.of(context).chat_file;
      case MessageType.audio:
        return '🎤';
      default:
        final text = GroupTaskStatusParser.strip(_displayContent)
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        return text.isEmpty ? '…' : text;
    }
  }

  /// Compact left-side collapse control for consecutive messages without
  /// full author chrome (expanded state only).
  Widget _buildCollapseOnlyChrome(BuildContext context) {
    final onToggle = onToggleBodyCollapse;
    if (onToggle == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Align(
        alignment: Alignment.centerLeft,
        child: IconButton(
          icon: Icon(
            Icons.expand_less,
            size: 20,
            color: Colors.grey[600],
          ),
          tooltip: l10n.widget_collapseMessage,
          onPressed: onToggle,
          splashRadius: 16,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
          visualDensity: VisualDensity.compact,
        ),
      ),
    );
  }

  /// Avatar + name row used as the sticky / in-flow author chrome.
  Widget _buildStickyAuthorChrome(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final canToggle = onToggleBodyCollapse != null;

    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _buildLeadingAvatarSlot(context, forceVisible: true),
        const SizedBox(width: avatarGap),
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  _senderDisplayName(context),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey,
                  ),
                ),
              ),
              if (_buildTaskStatusChip(context) case final chip?) ...[
                const SizedBox(width: 6),
                chip,
              ],
              if (isStreaming) ...[
                const SizedBox(width: 4),
                Text(
                  l10n.widget_typing,
                  style: const TextStyle(
                    fontSize: 10,
                    color: AppColors.primary,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        _buildTimestampLabel(
          fontSize: 12,
          color: Colors.grey[500],
        ),
        if (canToggle) ...[
          const SizedBox(width: 4),
          Icon(
            Icons.expand_less,
            size: 20,
            color: Colors.grey[600],
          ),
        ],
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: canToggle
          ? Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onToggleBodyCollapse,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  // Keep hit target comfortable without shifting layout much.
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: row,
                ),
              ),
            )
          : row,
    );
  }

  Widget _buildLeadingAvatarSlot(BuildContext context,
      {bool forceVisible = false}) {
    final visible = forceVisible || showAvatar;
    if (!visible) {
      return const SizedBox(width: avatarSize, height: avatarSize);
    }
    return GestureDetector(
      onTap: onAvatarTap,
      child: Container(
        width: avatarSize,
        height: avatarSize,
        decoration: BoxDecoration(
          color: isStreaming
              ? Theme.of(context).colorScheme.primaryContainer
              : null,
          borderRadius: BorderRadius.circular(8),
        ),
        alignment: Alignment.center,
        child: isStreaming
            ? SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    Theme.of(context).primaryColor,
                  ),
                ),
              )
            : _buildAvatarWidget(),
      ),
    );
  }

  Widget _buildTrailingAvatarSlot(BuildContext context) {
    if (!showAvatar) {
      return const SizedBox(width: avatarSize, height: avatarSize);
    }
    return Container(
      width: avatarSize,
      height: avatarSize,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.center,
      child: _buildAvatarWidget(),
    );
  }

  Widget _buildBubbleBody(BuildContext context) {
    // 每次 build 只算一次：附件去重会遍历整段会话里的图片消息。
    final attachmentRefs = _attachmentRefs;
    final attachmentOnly =
        attachmentRefs.isNotEmpty && _displayContent.trim().isEmpty;
    return Align(
      alignment: isMyMessage ? Alignment.centerRight : Alignment.centerLeft,
      child: Column(
        crossAxisAlignment:
            isMyMessage ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                // Width follows content (capped by parent Align/Flexible).
                // Do not force full row width — short messages stay compact.
                padding: message.type == MessageType.image
                    ? const EdgeInsets.all(4)
                    : const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                decoration: BoxDecoration(
                  color: isMyMessage
                      ? Theme.of(context).primaryColor
                      : (isStreaming
                          ? Theme.of(context).colorScheme.primaryContainer
                          : Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest),
                  borderRadius: BorderRadius.circular(16),
                  border: isStreaming
                      ? Border.all(
                          color: AppColors.primaryLight,
                          width: 1,
                        )
                      : null,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showQuote && quotedMessage != null)
                      _buildQuoteBlock(context)
                    else if (showQuote && message.replyTo != null)
                      _buildDeletedQuoteBlock(context),
                    if (!attachmentOnly) _buildMessageContent(context),
                    if (attachmentRefs.isNotEmpty) ...[
                      if (!attachmentOnly) const SizedBox(height: 8),
                      AttachmentRefsBubble(
                        attachments: attachmentRefs,
                        isMyMessage: isMyMessage,
                      ),
                    ],
                  ],
                ),
              ),
              if (isContextMenuActive)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: isMyMessage
                            ? Colors.black.withValues(alpha: 0.18)
                            : Theme.of(context)
                                .primaryColor
                                .withValues(alpha: 0.2),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (isStreaming && onStop != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: GestureDetector(
                onTap: onStop,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.red[300]!, width: 1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.stop, size: 14, color: Colors.red[400]),
                      const SizedBox(width: 4),
                      Text(
                        AppLocalizations.of(context).widget_stop,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.red[400],
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: _buildTimestampLabel(
              fontSize: 10,
              color: Colors.grey,
            ),
          ),
        ],
      ),
    );
  }

  /// Time label under a bubble.
  ///
  /// Agent messages append compact token usage after the time. User messages
  /// put the sending device before the time, so the clock stays at the right
  /// edge of the right-aligned bubble.
  Widget _buildTimestampLabel({required double fontSize, Color? color}) {
    final style = TextStyle(fontSize: fontSize, color: color);
    final usageLabel = message.from.isAgent
        ? LlmTokenUsage.fromMetadata(message.metadata)?.compactLabel
        : null;
    final clientDevice = isMyMessage
        ? (ClientDeviceInfo.fromMetadata(message.metadata) ??
            ClientDeviceInfo.currentSync())
        : null;
    if (usageLabel == null && clientDevice == null) {
      return Text(message.timeString, style: style);
    }
    final secondaryColor = color?.withValues(alpha: 0.85) ?? Colors.grey;
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          if (clientDevice != null) ...[
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Icon(
                clientDevice.isMobile ? Icons.smartphone : Icons.computer,
                size: fontSize + 2,
                color: secondaryColor,
              ),
            ),
            if (clientDevice.deviceName.isNotEmpty)
              TextSpan(
                text: ' ${clientDevice.deviceName}',
                style: TextStyle(
                  fontSize: fontSize,
                  color: secondaryColor,
                ),
              ),
            const TextSpan(text: '  '),
          ],
          TextSpan(text: message.timeString),
          if (usageLabel != null)
            TextSpan(
              text: '  $usageLabel',
              style: TextStyle(
                fontSize: fontSize,
                color: secondaryColor,
              ),
            ),
        ],
      ),
    );
  }

  Widget _wrapWithTextSelection(Widget child, {bool useSharedSelectionKey = true}) {
    // 空闲时不包 SelectionArea：其横向拖拽识别器在 |dx|>18px 抢先接受竞技场
    //（eagerVictoryOnDrag），会抢走聊天页抽屉打开手势 —— 而空闲时文本本就不
    // 可选中（原实现用 SelectionContainer.disabled，选区内无 Selectable 注册，
    // 拖选是 no-op），包上 SelectionArea 只会让抽屉在气泡上起手失灵。
    // 长按选中（MessageLongPressHandler 把 textSelectionEnabled 置 true）后
    // 才挂载 SelectionArea，此时选区内拖拽/手柄优先，抽屉让位。
    if (!textSelectionEnabled) return child;
    return SelectionArea(
      key: useSharedSelectionKey ? selectionAreaKey : null,
      focusNode: useSharedSelectionKey ? selectionFocusNode : null,
      onSelectionChanged: onSelectionChanged,
      contextMenuBuilder: (context, selectableRegionState) {
        return const SizedBox.shrink();
      },
      child: child,
    );
  }

  /// Replace cc-only mention tokens with an annotated form.
  /// For mentions with notify:false, appends "(cc)" so readers can
  /// tell at a glance that the mentioned agent was not triggered.
  /// Open pouch:// files (preview) or folders (storage browser), workspace
  /// relative links, or external URLs (toast when they can't be opened).
  Future<void> _handleTapLink(BuildContext context, String href) =>
      openMarkdownLink(context, href, workspaceUris: workspaceUris);

  /// Annotate mention tokens in [content] from persisted mention metadata:
  /// `@名字` is bolded for readability; cc-only mentions (notify: false) get
  /// an explicit "(cc)" suffix so readers can tell the target was not
  /// activated. Boundary-aware: "@Tommy" is never treated as a mention of
  /// member "Tom".
  /// One-entry memo for [_processContentWithMentions]: streaming rebuilds the
  /// bubble every chunk with the same metadata but a growing content, and the
  /// regex sweep runs over the full accumulated text each time. Keyed on
  /// (content, metadata identity) — metadata only changes on structural
  /// updates, not on streaming chunks.
  static String? _mentionMemoContent;
  static Map<String, dynamic>? _mentionMemoMetadata;
  static String? _mentionMemoResult;

  String _processContentWithMentions(String content, Map<String, dynamic>? metadata) {
    final memoHits = identical(_mentionMemoContent, content) &&
        identical(_mentionMemoMetadata, metadata) &&
        _mentionMemoResult != null;
    if (memoHits) return _mentionMemoResult!;
    String cacheAndReturn(String result) {
      _mentionMemoContent = content;
      _mentionMemoMetadata = metadata;
      _mentionMemoResult = result;
      return result;
    }

    final mentionsRaw = metadata?['mentions'];
    if (mentionsRaw is! List || mentionsRaw.isEmpty) {
      return cacheAndReturn(content);
    }

    final notifyByName = <String, bool>{};
    final names = <String>[];
    for (final raw in mentionsRaw) {
      final m = FormFieldShape.stringKeyMap(raw);
      if (m == null) continue;
      final name = FormFieldShape.asString(m['name']) ?? '';
      if (name.isEmpty) continue;
      notifyByName[name] = m['notify'] == false ? false : true;
      if (!names.contains(name)) names.add(name);
    }
    if (names.isEmpty) return cacheAndReturn(content);

    final pattern = RegExp(
      '@(${names.map(RegExp.escape).join('|')})(?![\\p{L}\\p{N}·-])',
      unicode: true,
    );
    return cacheAndReturn(content.replaceAllMapped(pattern, (match) {
      final name = match.group(1)!;
      final notify = notifyByName[name] ?? true;
      return notify ? '**@$name**' : '**@$name(cc)**';
    }));
  }

  /// 折叠态露出的正文开头。只做一次空白压平并截断到固定长度，避免为了预览
  /// 去解析整篇 Markdown；真正的省略号交给 Text(maxLines: 3) 处理。
  /// 截断边界要避开代理对，否则 emoji / 扩展区汉字会被切成孤立半个字符。
  static final RegExp _previewWhitespace = RegExp(r'\s+');

  static String collapsedPreviewOf(String text) {
    if (text.isEmpty) return '';
    const scanChars = 320;
    var end = text.length > scanChars ? scanChars : text.length;
    if (end > 0 && end < text.length) {
      final unit = text.codeUnitAt(end);
      if (unit >= 0xDC00 && unit <= 0xDFFF) end--;
    }
    return text.substring(0, end).replaceAll(_previewWhitespace, ' ').trim();
  }

  Widget _buildMessageContent(BuildContext context) {
    switch (message.type) {
      case MessageType.audio:
        return VoiceMessageBubble(
          message: message,
          isMyMessage: isMyMessage,
        );
      case MessageType.image:
        if (groupedImageMessages != null && groupedImageMessages!.length > 1) {
          return ImageGridBubble(
            imageMessages: groupedImageMessages!,
            isMyMessage: isMyMessage,
            allImageMessages: allImageMessages,
            imageIndexMap: imageIndexMap,
          );
        }
        return ImageMessageBubble(
          message: message,
          isMyMessage: isMyMessage,
          allImageMessages: allImageMessages,
          imageIndex: imageIndex,
        );
      case MessageType.file:
        return FileMessageBubble(
          message: message,
          isMyMessage: isMyMessage,
        );
      default:
        // 指令集消息：旧格式只有标题；新格式是可展开的结构化正文快照。
        final instruction =
            AttachedInstruction.parseMetadata(message.metadata?['instruction']);
        if (instruction != null) {
          // 旧 String metadata 只显示标题；新结构化 legacy 胶囊没有正文快照，
          // 折叠态要把 message.content（用户补充说明 / 实际下发内容）一起显示。
          final structuredLegacy =
              message.metadata?['instruction'] is Map && instruction.legacy;
          return _buildInstructionBubble(
            context,
            instruction,
            fallbackText: structuredLegacy ? message.content : '',
          );
        }
        final displayText = GroupTaskStatusParser.strip(_displayContent);
        final rawContent = displayText.isEmpty && _displayContent.isEmpty
            ? '...'
            : displayText;
        final hasAnswer = displayText.trim().isNotEmpty &&
            !_bodyRepeatsCardHeading(displayText);
        // 最新一条不折：回合刚结束时把正文换成折叠头，用户会以为回复没出来。
        // 历史里的长回答仍然折叠，避免每次整列重建都布局几千字 Markdown。
        final collapseLongBody = !isStreaming &&
            !isLatestMessage &&
            _displayContent.length >= ChatMessageWindow.longContentChars;
        final styleSheet =
            _getStyleSheet(isMyMessage, Theme.of(context).colorScheme);
        // 用户发出的原文按纯文本展示，不做 Markdown 预览。
        final bodyWidget = isMyMessage
            ? _wrapWithTextSelection(_plainOutgoingText(rawContent))
            : _wrapWithTextSelection(
                StableMarkdownBody(
                  data: _processContentWithMentions(
                    rawContent,
                    message.metadata,
                  ),
                  styleSheet: styleSheet,
                  isStreaming: isStreaming,
                  onTapLink: (text, href, title) async {
                    if (href == null) return;
                    await _handleTapLink(context, href);
                  },
                ),
              );

        final progressSection = _buildProgressCollapsibleSection(
          context,
          styleSheet: styleSheet,
          hasAnswer: hasAnswer,
        );
        final interactiveFooter = _buildInteractiveFooter(context);

        if (progressSection != null || interactiveFooter != null) {
          // Long finished replies collapse too, even when a progress section
          // or interactive footer is present: otherwise multi-KB markdown is
          // laid out on every rebuild and scrolling janks.
          final shouldCollapseBody = collapseLongBody;
          final answerWidget = shouldCollapseBody
              ? CollapsibleMessageBubble(
                  title: AppLocalizations.of(context).widget_details,
                  collapsedLabel:
                      AppLocalizations.of(context).widget_expandFullMessage(
                    displayText.runes.length,
                  ),
                  collapsedPreview: collapsedPreviewOf(displayText),
                  initiallyCollapsed: true,
                  autoCollapseOnComplete: false,
                  isStreaming: false,
                  isMyMessage: isMyMessage,
                  child: bodyWidget,
                )
              : bodyWidget;
          final children = <Widget>[];
          if (progressSection != null) {
            children.add(progressSection);
            if (hasAnswer) {
              children.add(const SizedBox(height: 8));
              children.add(answerWidget);
              final liveSteps =
                  ProgressStep.parseList(message.metadata?['progress_steps']);
              final interleavedRunning = isStreaming &&
                  liveSteps.isNotEmpty &&
                  (message.metadata?['collapsible'] == true ||
                      liveSteps.any((s) => s.isRunning));
              if (interleavedRunning) {
                children.add(
                  ProgressLiveActivityPill(
                    steps: liveSteps,
                    isMyMessage: isMyMessage,
                  ),
                );
              }
            }
          } else if (hasAnswer) {
            children.add(answerWidget);
          }
          if (interactiveFooter != null) {
            if (children.isNotEmpty) {
              children.add(const SizedBox(height: 10));
            }
            children.add(interactiveFooter);
          }
          if (children.length == 1) return children.first;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          );
        }

        // Check for collapsible config (whole-message collapse, legacy)
        final isCollapsible = message.metadata?['collapsible'] == true;
        if (isCollapsible) {
          final collapsibleTitle = message.metadata?['collapsible_title'] as String?;
          final autoCollapse = message.metadata?['auto_collapse'] == true;
          return CollapsibleMessageBubble(
            title: collapsibleTitle ?? AppLocalizations.of(context).widget_details,
            initiallyCollapsed: !isStreaming && autoCollapse,
            autoCollapseOnComplete: autoCollapse,
            isStreaming: isStreaming,
            isMyMessage: isMyMessage,
            child: bodyWidget,
          );
        }

        // Long finished replies: collapse by default to bound layout cost.
        if (collapseLongBody) {
          return CollapsibleMessageBubble(
            title: AppLocalizations.of(context).widget_details,
            collapsedLabel:
                AppLocalizations.of(context).widget_expandFullMessage(
              displayText.runes.length,
            ),
            collapsedPreview: collapsedPreviewOf(displayText),
            initiallyCollapsed: true,
            autoCollapseOnComplete: false,
            isStreaming: false,
            isMyMessage: isMyMessage,
            child: bodyWidget,
          );
        }

        return bodyWidget;
    }
  }

  /// 用户发出的原文：按原始字符串展示，不走 Markdown 预览。
  Widget _plainOutgoingText(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 15,
        height: 1.5,
      ),
    );
  }

  /// 指令集消息气泡：折叠态展示标题 + 补充说明；展开态展示本次实际投递的正文。
  Widget _buildInstructionBubble(
    BuildContext context,
    AttachedInstruction instruction, {
    String fallbackText = '',
  }) =>
      _InstructionBubbleBody(
        instruction: instruction,
        isMyMessage: isMyMessage,
        fallbackText: fallbackText,
      );

  /// Collapsible progress/thinking block from [metadata.progress_content],
  /// or a live header indicator while streaming when a tool/thinking title is
  /// present (`collapsible_title`) even before progress text arrives.
  Widget? _buildProgressCollapsibleSection(
    BuildContext context, {
    required MarkdownStyleSheet styleSheet,
    required bool hasAnswer,
  }) {
    // 旧数据里可能有几百 KB 的 thinking；展开时才解析，先裁到可承受的长度。
    final steps = ProgressStep.parseList(message.metadata?['progress_steps']);
    if (steps.isNotEmpty) {
      final running = isStreaming &&
          (!hasAnswer || message.metadata?['collapsible'] == true);
      final rawReqId = message.metadata?['request_id'];
      final stateKey = rawReqId is String && rawReqId.isNotEmpty
          ? rawReqId
          : message.id;
      return ProgressStepsView(
        stateKey: stateKey,
        steps: steps,
        isStreaming: running,
        hasAnswer: hasAnswer,
        autoCollapse: message.metadata?['auto_collapse'] != false,
        isMyMessage: isMyMessage,
        bodyBuilder: (ctx, body, streaming) => _wrapWithTextSelection(
          StableMarkdownBody(
            data: capProgressContent(body),
            styleSheet: styleSheet,
            isStreaming: streaming,
            onTapLink: (text, href, title) async {
              if (href == null) return;
              await _handleTapLink(ctx, href);
            },
          ),
          useSharedSelectionKey: false,
        ),
      );
    }
    final rawProgressContent = message.metadata?['progress_content'] as String?;
    final progressContent = rawProgressContent == null
        ? null
        : capProgressContent(rawProgressContent);
    final progressTitle = message.metadata?['collapsible_title'] as String?;
    final hasProgressText =
        progressContent != null && progressContent.isNotEmpty;
    final hasLiveStepTitle = isStreaming &&
        message.metadata?['collapsible'] != false &&
        progressTitle != null &&
        progressTitle.isNotEmpty;
    if (!hasProgressText && !hasLiveStepTitle) {
      return null;
    }

    final autoCollapse = message.metadata?['auto_collapse'] != false;
    final activelyRunningProgress =
        isStreaming && (!hasAnswer || message.metadata?['collapsible'] == true);
    final Widget progressChild;
    if (hasProgressText) {
      final progressBody = StableMarkdownBody(
        data: progressContent,
        styleSheet: styleSheet,
        isStreaming: activelyRunningProgress,
        onTapLink: (text, href, title) async {
          if (href == null) return;
          await _handleTapLink(context, href);
        },
      );
      progressChild = _wrapWithTextSelection(
        progressBody,
        useSharedSelectionKey: !hasAnswer,
      );
    } else {
      progressChild = const SizedBox.shrink();
    }
    return CollapsibleMessageBubble(
      title: progressTitle ?? AppLocalizations.of(context).widget_details,
      initiallyCollapsed:
          !hasProgressText || hasAnswer || (!isStreaming && autoCollapse),
      autoCollapseOnComplete: autoCollapse && hasAnswer,
      isStreaming: activelyRunningProgress,
      isMyMessage: isMyMessage,
      child: progressChild,
    );
  }

  /// Interactive cards/buttons appended below message text (approval, forms, etc.).
  Widget? _buildInteractiveFooter(BuildContext context) {
    // 惜宝发出的应用卡片：只给入口，点开走全屏预览；聊天里不内嵌页面树。
    final miniAppCard = MiniAppCardPayload.fromMetadata(
      message.metadata?['miniapp'],
    );
    if (miniAppCard != null) {
      return MiniAppChatCard(payload: miniAppCard);
    }

    if (message.metadata?['group_session_action'] != null ||
        message.metadata?['session_action'] != null) {
      return GroupSessionSwitchCard(message: message);
    }

    final planApproval =
        FormFieldShape.stringKeyMap(message.metadata?['plan_approval']);
    if (planApproval != null && onPlanApprovalResponded != null) {
      final planResponded = FormFieldShape.stringKeyMap(
        message.metadata?['plan_approval_responded'],
      );
      final isPlanResponded =
          planResponded != null || planApproval['_approved'] != null;
      return PlanApprovalCard(
        planData: planApproval,
        isResponded: isPlanResponded,
        onRespond: onPlanApprovalResponded!,
      );
    }

    final actionConfirmation = FormFieldShape.stringKeyMap(
      message.metadata?['action_confirmation'],
    );
    if (actionConfirmation != null &&
        actionConfirmation['_workflowPeerApproval'] == true &&
        actionConfirmation['selected_action_id'] == null) {
      return _workflowPeerApprovalHint(context);
    }

    final auditEntries = CliAuditFold.read(message.metadata);
    final acIsCli = actionConfirmation != null &&
        actionConfirmation['confirmation_context'] == 'cli';
    if (interactionDocked &&
        actionConfirmation != null &&
        actionConfirmation['selected_action_id'] == null) {
      final placeholder =
          DockedInteractionPlaceholder.approval(context, actionConfirmation);
      if (!acIsCli || auditEntries.isEmpty) return placeholder;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CliToolAuditView(entries: auditEntries),
          placeholder,
        ],
      );
    }
    if (acIsCli || auditEntries.isNotEmpty) {
      return CliToolAuditView(
        entries: _cliAuditEntries(actionConfirmation, auditEntries),
        pending: acIsCli && actionConfirmation['selected_action_id'] == null
            ? actionConfirmation
            : null,
        onActionSelected: onActionSelected,
      );
    }

    if (actionConfirmation != null) {
      return ActionConfirmationButtons(
        actionData: actionConfirmation,
        onActionSelected: onActionSelected,
        isAgentOffline: isAgentOffline,
      );
    }

    // 停靠在输入框上方的提问卡：这里只留一行占位，回复正文照常显示。
    if (interactionDocked) {
      final kind = pendingQuestionKind(message);
      final card = kind == null ? null : message.metadata?[kind.metadataKey];
      if (card is Map<String, dynamic>) {
        return DockedInteractionPlaceholder.question(context, card);
      }
    }

    final singleSelect =
        FormFieldShape.stringKeyMap(message.metadata?['single_select']);
    if (singleSelect != null) {
      return SingleSelectBubble(
        selectData: singleSelect,
        onSelectSubmitted: onSingleSelectSubmitted,
      );
    }

    final multiSelect =
        FormFieldShape.stringKeyMap(message.metadata?['multi_select']);
    if (multiSelect != null) {
      return MultiSelectBubble(
        selectData: multiSelect,
        onSelectSubmitted: onMultiSelectSubmitted,
      );
    }

    final fileUpload =
        FormFieldShape.stringKeyMap(message.metadata?['file_upload']);
    if (fileUpload != null) {
      return FileUploadBubble(
        uploadData: fileUpload,
        onUploadSubmitted: onFileUploadSubmitted,
      );
    }

    final formData = FormFieldShape.stringKeyMap(message.metadata?['form']);
    if (formData != null) {
      return FormBubble(
        formData: formData,
        onFormSubmitted: onFormSubmitted,
        onFormDeclined: onFormDeclined,
      );
    }

    return null;
  }

  List<Map<String, dynamic>> _cliAuditEntries(
    Map<String, dynamic>? actionConfirmation,
    List<Map<String, dynamic>> audit,
  ) {
    final entries = List<Map<String, dynamic>>.from(audit);
    if (actionConfirmation == null ||
        actionConfirmation['confirmation_context'] != 'cli' ||
        actionConfirmation['selected_action_id'] == null) {
      return entries;
    }
    final entry = CliAuditFold.entryFrom(
      actionConfirmation,
      CliAuditFold.decisionOf(actionConfirmation),
    );
    final id = entry['confirmation_id'];
    final already = id is String &&
        id.isNotEmpty &&
        entries.any((e) => e['confirmation_id'] == id);
    if (!already) entries.add(entry);
    return entries;
  }

  Widget _buildQuoteBlock(BuildContext context) {
    final quoted = quotedMessage!;
    final accentColor = isMyMessage ? Colors.white70 : Theme.of(context).primaryColor;
    final nameColor = isMyMessage ? Colors.white : Theme.of(context).primaryColor;
    final contentColor = isMyMessage
        ? Colors.white70
        : Theme.of(context).colorScheme.onSurfaceVariant;
    final bgColor = isMyMessage ? Colors.white.withOpacity(0.15) : Theme.of(context).primaryColor.withOpacity(0.08);

    // 引用回复优先展示选中的部分文字，未选中时退回整条消息内容。
    final quoteText = message.replyQuoteText ?? quoted.content;
    final previewText = quoteText.length > 60
        ? '${quoteText.substring(0, 60)}...'
        : quoteText;

    return GestureDetector(
      onTap: onQuoteTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: bgColor,
          border: Border(
            left: BorderSide(color: accentColor, width: 3),
          ),
          borderRadius: const BorderRadius.only(
            topRight: Radius.circular(4),
            bottomRight: Radius.circular(4),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              quoted.from.id == SheService.sheId
                  ? SheService.resolveDisplayName(
                      quoted.from.name,
                      AppLocalizations.of(context).she_name,
                    )
                  : quoted.from.name,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: nameColor,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              previewText,
              style: TextStyle(
                fontSize: 12,
                color: contentColor,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDeletedQuoteBlock(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accentColor = isMyMessage ? Colors.white38 : scheme.outline;
    final textColor = isMyMessage ? Colors.white54 : scheme.onSurfaceVariant;
    final bgColor = isMyMessage
        ? Colors.white.withOpacity(0.08)
        : scheme.onSurface.withOpacity(0.08);

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(
          left: BorderSide(color: accentColor, width: 3),
        ),
        borderRadius: const BorderRadius.only(
          topRight: Radius.circular(4),
          bottomRight: Radius.circular(4),
        ),
      ),
      child: Text(
        AppLocalizations.of(context).widget_originalMessageUnavailable,
        style: TextStyle(
          fontSize: 12,
          fontStyle: FontStyle.italic,
          color: textColor,
        ),
      ),
    );
  }

  Widget _workflowPeerApprovalHint(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.deepOrange.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.deepOrange.shade200),
      ),
      child: Row(
        children: [
          Icon(Icons.touch_app_outlined,
              size: 18, color: Colors.deepOrange.shade700),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.chat_toolPendingInPanel,
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurface.withOpacity(0.85),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _getAvatar() {
    // She 专属头像（灵宠形象，由 _buildAvatarWidget 渲染为图片）
    if (message.from.id == SheService.sheId) {
      return '🐱';
    }

    // senderAvatar 有值时：若是纯 emoji，直接返回；图片路径交由 _buildAvatarWidget
    if (senderAvatar != null && senderAvatar!.isNotEmpty) {
      final isImagePath = AvatarImage.isLocalFile(senderAvatar!) ||
          AvatarImage.isNetworkUrl(senderAvatar!) ||
          AvatarImage.isAsset(senderAvatar!);
      if (!isImagePath) return senderAvatar!;
      // 图片路径/URL 交由 _buildAvatarWidget 处理，此处返回 fallback
      return message.from.isAgent ? '🤖' : '👤';
    }

    // 尝试从 from.name 中提取 emoji
    if (message.from.name.isNotEmpty) {
      final firstChar = message.from.name.runes.first;
      if (firstChar >= 0x1F300 && firstChar <= 0x1F9FF) {
        return String.fromCharCode(firstChar);
      }
    }

    // 默认头像
    return message.from.isAgent ? '🤖' : '👤';
  }

  /// 根据 [senderAvatar] 决定渲染图片还是 emoji 文字。
  Widget _buildAvatarWidget() {
    // She 专属头像：橘猫灵宠形象
    if (message.from.id == SheService.sheId) {
      return AvatarImage(
        avatar: SheService.sheAvatar,
        size: 32,
        borderRadius: 8,
        fallback: const Text('🐱', style: TextStyle(fontSize: 24)),
      );
    }

    if (senderAvatar != null && senderAvatar!.isNotEmpty) {
      final isImage = AvatarImage.isLocalFile(senderAvatar!) ||
          AvatarImage.isNetworkUrl(senderAvatar!) ||
          AvatarImage.isAsset(senderAvatar!);

      if (isImage) {
        final fallback = Text(
          message.from.isAgent ? '🤖' : '👤',
          style: const TextStyle(fontSize: 24),
        );

        return AvatarImage(
          avatar: senderAvatar!,
          size: 32,
          borderRadius: 8,
          fallback: fallback,
        );
      }
      // 纯 emoji 或普通字符串
      return AvatarImage(
        avatar: senderAvatar!,
        size: 32,
        borderRadius: 8,
        fallback: Text(
          message.from.isAgent ? '🤖' : '👤',
          style: const TextStyle(fontSize: 24),
        ),
      );
    }

    return AvatarImage(
      avatar: _getAvatar(),
      size: 32,
      borderRadius: 8,
      fallback: Text(
        message.from.isAgent ? '🤖' : '👤',
        style: const TextStyle(fontSize: 24),
      ),
    );
  }
}

/// 指令气泡的折叠 / 展开局部状态。
///
/// 旧 String metadata 没有正文快照，只显示标题；新结构化 metadata 展开后
/// 展示当时实际投递给 Agent 的 `content_snapshot`，即使原指令后来被改删。
class _InstructionBubbleBody extends StatefulWidget {
  const _InstructionBubbleBody({
    required this.instruction,
    required this.isMyMessage,
    this.fallbackText = '',
  });

  final AttachedInstruction instruction;
  final bool isMyMessage;

  /// 结构化 legacy 胶囊没有正文快照时，用来展示用户补充说明。
  final String fallbackText;

  @override
  State<_InstructionBubbleBody> createState() => _InstructionBubbleBodyState();
}

class _InstructionBubbleBodyState extends State<_InstructionBubbleBody> {
  bool _expanded = false;

  bool get _canExpand =>
      !widget.instruction.legacy &&
      widget.instruction.contentSnapshot.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textColor = widget.isMyMessage
        ? Colors.white
        : Theme.of(context).colorScheme.onSurface;
    final instruction = widget.instruction;
    final note = instruction.userNote.trim();
    final fallback = widget.fallbackText.trim();
    final showFallback = instruction.legacy &&
        fallback.isNotEmpty &&
        fallback != note &&
        fallback != instruction.name;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: _canExpand
              ? () => setState(() => _expanded = !_expanded)
              : null,
          borderRadius: BorderRadius.circular(6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('📌', style: TextStyle(fontSize: 14)),
              const SizedBox(width: 4),
              Icon(
                Icons.playlist_add_check_outlined,
                size: 16,
                color: textColor.withValues(alpha: 0.85),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      instruction.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                    if (note.isNotEmpty)
                      Text(
                        note,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: textColor.withValues(alpha: 0.8),
                          fontSize: 12,
                          height: 1.3,
                        ),
                      ),
                    if (showFallback)
                      Text(
                        fallback,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: textColor.withValues(alpha: 0.8),
                          fontSize: 12,
                          height: 1.3,
                        ),
                      ),
                  ],
                ),
              ),
              if (_canExpand)
                Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  size: 18,
                  color: textColor.withValues(alpha: 0.8),
                ),
            ],
          ),
        ),
        if (_expanded && _canExpand) ...[
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: textColor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(6),
              ),
              child: SingleChildScrollView(
                child: MarkdownBody(
                  data: instruction.contentSnapshot,
                  styleSheet: MessageBubble._getStyleSheet(
                    widget.isMyMessage,
                    Theme.of(context).colorScheme,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Wrap(
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: instruction.contentSnapshot),
                  );
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.chat_copiedToClipboard)),
                  );
                },
                icon: const Icon(Icons.copy, size: 14),
                label: Text(l10n.instructionSet_copyContent),
                style: TextButton.styleFrom(foregroundColor: textColor),
              ),
              TextButton.icon(
                onPressed: () => unawaited(_editOriginal(context, l10n)),
                icon: const Icon(Icons.edit_outlined, size: 14),
                label: Text(l10n.instructionSet_editOriginal),
                style: TextButton.styleFrom(foregroundColor: textColor),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _editOriginal(
    BuildContext context,
    AppLocalizations l10n,
  ) async {
    final id = widget.instruction.id.trim();
    if (id.isEmpty) {
      _showFailure(context, l10n);
      return;
    }
    try {
      final item = await InstructionSetService.instance.getById(id);
      if (!context.mounted) return;
      if (item == null) {
        _showFailure(context, l10n);
        return;
      }
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => InstructionSetEditorScreen(item: item),
        ),
      );
    } catch (_) {
      if (context.mounted) _showFailure(context, l10n);
    }
  }

  void _showFailure(BuildContext context, AppLocalizations l10n) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.chat_instructionLoadFailed)),
    );
  }
}

/// Reuse the same [MarkdownBody] instance when the source text is unchanged.
///
/// ChatScreen rebuilds the whole list on streaming chunks / status ticks.
/// flutter_markdown re-parses on every build; skipping that for settled
/// bubbles keeps scrolling responsive in long sessions.
///
/// While streaming, [data] changes every chunk — re-parsing the whole
/// accumulated text on each chunk makes the turn get slower as it grows.
/// Updates are therefore throttled: at most one re-parse per
/// [streamMarkdownParseInterval]; the final content is always flushed
/// immediately once [isStreaming] turns off.
///
/// Public only so the throttle state machine can be driven by a widget test
/// (`message_bubble_markdown_throttle_test.dart`); it is internal to the
/// bubbles in this file.
class StableMarkdownBody extends StatefulWidget {
  final String data;
  final MarkdownStyleSheet styleSheet;
  final void Function(String text, String? href, String? title)? onTapLink;

  /// Set to `false` on settled bubbles so their parse is never deferred.
  final bool isStreaming;

  const StableMarkdownBody({
    super.key,
    required this.data,
    required this.styleSheet,
    this.onTapLink,
    this.isStreaming = false,
  });

  @override
  State<StableMarkdownBody> createState() => StableMarkdownBodyState();
}

/// Pure decision helper for [StableMarkdownBodyState], unit-testable.
///
/// Returns true when a (re)parse should happen right now.
@visibleForTesting
bool shouldParseMarkdownNow({
  required bool isStreaming,
  required bool dataChanged,
  required bool pendingData,
  required bool timerActive,
}) {
  if (!dataChanged && !pendingData) return false;
  if (!isStreaming) return true;
  // Streaming: parse immediately only while no throttle window is open —
  // i.e. the first chunk, or the first chunk after an idle gap closed one.
  return !timerActive;
}

class StableMarkdownBodyState extends State<StableMarkdownBody> {
  static const streamMarkdownParseInterval = Duration(milliseconds: 120);

  Widget? _cached;
  String? _cachedData;
  MarkdownStyleSheet? _cachedStyle;
  Timer? _throttleTimer;
  String? _pendingData;

  @override
  void initState() {
    super.initState();
    // First build parses immediately (either settled or first chunk).
    _cachedData = null;
  }

  @override
  void didUpdateWidget(covariant StableMarkdownBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isStreaming) {
      // Turn finished (or settled bubble): drop any pending work; build()
      // below renders the latest data synchronously.
      _cancelThrottle();
      return;
    }
    if (widget.data == _cachedData && _pendingData == null) return;

    if (shouldParseMarkdownNow(
      isStreaming: true,
      dataChanged: widget.data != _cachedData,
      pendingData: _pendingData != null,
      timerActive: _throttleTimer != null,
    )) {
      // Parse now — build() below does it — and hold the window shut so the
      // chunks that follow defer instead of each re-parsing the whole text.
      // (Not opening the window here is what let the throttle never engage:
      // timerActive stayed false forever, so every chunk re-parsed.)
      _openThrottleWindow();
    } else {
      // Defer the re-parse: remember the newest text, let the trailing timer
      // flush it. Cheapest possible path for the hot streaming loop.
      _pendingData = widget.data;
      // No-op when the window is already open (the only reachable state here);
      // kept so deferred text can never be left without a timer to render it.
      _openThrottleWindow();
    }
  }

  /// Starts the throttle window if one is not already open.
  void _openThrottleWindow() {
    _throttleTimer ??= Timer(streamMarkdownParseInterval, _flushPending);
  }

  void _flushPending() {
    _throttleTimer = null;
    if (!mounted) return;
    final next = _pendingData;
    _pendingData = null;
    if (next == null) return;
    if (next != _cachedData) {
      // build() re-parses the newest text. Deferred updates always carry the
      // latest `widget.data`, so this renders everything received so far.
      setState(() {});
    }
    // Hold the window shut for one more interval: chunks arriving right after
    // a flush belong to the next batch, not to a fresh leading edge.
    if (widget.isStreaming) _openThrottleWindow();
  }

  void _cancelThrottle() {
    _throttleTimer?.cancel();
    _throttleTimer = null;
    _pendingData = null;
  }

  @override
  void dispose() {
    _cancelThrottle();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Text deferred by the throttle window must not be parsed here either:
    // `didUpdateWidget` only schedules the flush, so rendering the PREVIOUS
    // parse until it fires is what makes the throttle actually throttle.
    // Without this, every chunk re-parsed the whole accumulated reply.
    final deferred = _pendingData != null && _pendingData != _cachedData;
    if (_cached != null &&
        (_cachedData == widget.data || deferred) &&
        identical(_cachedStyle, widget.styleSheet)) {
      return _cached!;
    }
    _cachedData = widget.data;
    _cachedStyle = widget.styleSheet;
    _cached = MarkdownBody(
      data: widget.data,
      selectable: false,
      extensionSet: md.ExtensionSet.gitHubWeb,
      inlineSyntaxes: [StoreUriLinkSyntax()],
      // builder 与 MarkdownBody 在同一个 cache-miss 分支里一起重建，且只读
      // styleSheet（_getStyleSheet 按 (isMyMessage, colorScheme) 缓存，identity
      // 稳定）；缓存命中时整棵树原样复用，不存在 stale builder。
      builders: {'pre': CopyableCodeBlockBuilder(styleSheet: widget.styleSheet)},
      onTapLink: (text, href, title) =>
          widget.onTapLink?.call(text, href, title),
      styleSheet: widget.styleSheet,
    );
    return _cached!;
  }
}

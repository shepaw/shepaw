import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/jade_slip.dart';
import '../../screens/storage_shared.dart';
import '../../services/local_user_identity.dart';
import '../../widgets/discard_changes_scope.dart';
import 'slip_formatters.dart';
import 'slip_section_label.dart';
import 'slip_signature_badge.dart';

const Key slipDetailsPanelKey = ValueKey<String>('jade-slip-details-panel');

/// 展开契约抽屉后才出现的附属区域：父子简、附件、来源、评论。
class SlipDetailsPanel extends StatelessWidget {
  const SlipDetailsPanel({
    super.key,
    required this.slip,
    required this.parent,
    required this.children,
    required this.commentInput,
    required this.enabled,
    required this.onOpenAttachment,
    required this.onRemoveAttachment,
    required this.onAddLocalAttachments,
    required this.onAddStoreAttachments,
    required this.onOpenSourceSession,
    required this.onRemoveComment,
    required this.onOpenSlip,
  });

  final JadeSlip slip;
  final JadeSlip? parent;
  final List<JadeSlip> children;
  final Widget commentInput;
  final bool enabled;
  final ValueChanged<JadeSlipAttachment> onOpenAttachment;
  final ValueChanged<String> onRemoveAttachment;
  final VoidCallback onAddLocalAttachments;
  final VoidCallback onAddStoreAttachments;
  final VoidCallback onOpenSourceSession;
  final ValueChanged<String> onRemoveComment;
  final ValueChanged<String> onOpenSlip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final visibleComments =
        slip.comments.where((c) => c.supersedes.isEmpty).toList();
    return Column(
      key: slipDetailsPanelKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (parent != null || children.isNotEmpty) ...[
          if (parent != null)
            SlipFamilyLink(
              label: l10n.jadeSlip_parent,
              title: parent!.title,
              onTap: () => onOpenSlip(parent!.id),
            ),
          for (final child in children)
            SlipFamilyLink(
              label: l10n.jadeSlip_child,
              title: child.title,
              onTap: () => onOpenSlip(child.id),
            ),
          const SizedBox(height: 12),
        ],
        SlipSectionLabel(
          label: l10n.jadeSlip_attachments,
          trailing: slip.attachments.isEmpty
              ? null
              : l10n.jadeSlip_attachmentCount(slip.attachments.length),
        ),
        const SizedBox(height: 6),
        for (final attachment in slip.attachments)
          SlipAttachmentRow(
            attachment: attachment,
            onOpen: () => onOpenAttachment(attachment),
            onDelete: () => onRemoveAttachment(attachment.id),
          ),
        SlipAddAttachmentRow(
          hint: l10n.jadeSlip_addAttachment,
          localLabel: l10n.jadeSlip_attachLocal,
          storeLabel: l10n.jadeSlip_attachStore,
          enabled: enabled,
          onLocal: onAddLocalAttachments,
          onStore: onAddStoreAttachments,
        ),
        if (slip.sourceInstructionId.isNotEmpty ||
            slip.sourceChannelId.isNotEmpty) ...[
          const SizedBox(height: 12),
          if (slip.sourceInstructionId.isNotEmpty)
            Text(
              l10n.jadeSlip_sourceInstruction(slip.sourceInstructionId),
              style: theme.textTheme.bodySmall,
            ),
          if (slip.sourceChannelId.isNotEmpty)
            TextButton(
              onPressed: onOpenSourceSession,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
              ),
              child: Text(l10n.jadeSlip_sourceSession),
            ),
        ],
        const SizedBox(height: 16),
        SlipSectionLabel(
          label: l10n.jadeSlip_comments,
          trailing: slip.comments.isEmpty
              ? null
              : '${visibleComments.length}'
                  '${slip.comments.any((c) => c.supersedes.isNotEmpty) ? ' / ${slip.comments.length}' : ''}',
        ),
        const SizedBox(height: 6),
        if (visibleComments.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              l10n.jadeSlip_commentEmpty,
              style: theme.textTheme.bodyMedium,
            ),
          )
        else
          for (final comment in visibleComments)
            SlipCommentRow(
              comment: comment,
              itemLabel: _commentItemLabel(slip, comment, l10n),
              onDelete: comment.authorId == LocalUserIdentity.id
                  ? () => onRemoveComment(comment.id)
                  : null,
            ),
        commentInput,
      ],
    );
  }

  String _commentItemLabel(
      JadeSlip slip, JadeSlipComment comment, AppLocalizations l10n) {
    if (comment.itemIds.length > 1) {
      return l10n.jadeSlip_commentItems(comment.itemIds.length);
    }
    final id = comment.itemId;
    if (id.isEmpty) return '';
    for (final item in slip.items) {
      if (item.id == id) {
        final text = item.text.trim();
        return text.length > 18 ? '${text.substring(0, 18)}…' : text;
      }
    }
    return '';
  }
}

class SlipFamilyLink extends StatelessWidget {
  const SlipFamilyLink({
    super.key,
    required this.label,
    required this.title,
    required this.onTap,
  });

  final String label;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
        ),
        child: Text(
          '$label · $title',
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: scheme.primary),
        ),
      ),
    );
  }
}

class SlipAttachmentRow extends StatelessWidget {
  const SlipAttachmentRow({
    super.key,
    required this.attachment,
    required this.onOpen,
    required this.onDelete,
  });

  final JadeSlipAttachment attachment;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final size =
        attachment.sizeBytes > 0 ? fmtStorageBytes(attachment.sizeBytes) : null;
    return Dismissible(
      key: ValueKey('att-${attachment.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => showConfirmDialog(
        context,
        title: l10n.jadeSlip_deleteAttachmentTitle,
        message: l10n.jadeSlip_deleteAttachmentBody,
        confirmLabel: l10n.common_delete,
      ),
      onDismissed: (_) => onDelete(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
      ),
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Icon(Icons.attach_file, size: 20, color: scheme.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      attachment.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge,
                    ),
                    if (size != null)
                      Text(size, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              IconButton(
                tooltip: l10n.common_delete,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                onPressed: onDelete,
                icon: Icon(Icons.close, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SlipAddAttachmentRow extends StatelessWidget {
  const SlipAddAttachmentRow({
    super.key,
    required this.hint,
    required this.localLabel,
    required this.storeLabel,
    required this.enabled,
    required this.onLocal,
    required this.onStore,
  });

  final String hint;
  final String localLabel;
  final String storeLabel;
  final bool enabled;
  final VoidCallback onLocal;
  final VoidCallback onStore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return PopupMenuButton<String>(
      enabled: enabled,
      tooltip: hint,
      onSelected: (v) {
        if (v == 'local') onLocal();
        if (v == 'store') onStore();
      },
      itemBuilder: (ctx) => [
        PopupMenuItem(value: 'local', child: Text(localLabel)),
        PopupMenuItem(value: 'store', child: Text(storeLabel)),
      ],
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: [
            Icon(Icons.add, size: 20, color: scheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                hint,
                style: theme.textTheme.bodyLarge
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SlipCommentRow extends StatelessWidget {
  const SlipCommentRow({
    super.key,
    required this.comment,
    this.itemLabel,
    this.onDelete,
  });

  final JadeSlipComment comment;
  final String? itemLabel;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.comment_outlined,
              size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (itemLabel != null && itemLabel!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      itemLabel!,
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: scheme.primary),
                    ),
                  ),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        comment.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (comment.createdAt > 0) ...[
                      const SizedBox(width: 6),
                      Text(
                        slipFormatStamp(comment.createdAt),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(comment.text,
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.4)),
                if (comment.needsHumanConfirmation)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: SlipSignatureBadge(
                      key: slipSignatureBadgeKeyFor('comment-${comment.id}'),
                    ),
                  ),
              ],
            ),
          ),
          if (onDelete != null)
            IconButton(
              tooltip: l10n.common_delete,
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              onPressed: onDelete,
              icon: Icon(Icons.close, color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

import '../../models/message.dart';
import 'pending_approval_item.dart';

/// Decides whether a [PendingApprovalItem] still needs reachability UI.
///
/// 只看聊天消息里的卡片状态；旧工作流的数据库中转已删除，审批提醒不再
/// 依赖本地 workflow 表。
class PendingApprovalReconciler {
  PendingApprovalReconciler._();

  static bool isPlanMessageResolved(Message msg) {
    final plan = msg.metadata?['plan_approval'] as Map<String, dynamic>?;
    if (plan == null) return false;
    final responded =
        msg.metadata?['plan_approval_responded'] as Map<String, dynamic>?;
    return responded != null || plan['_approved'] != null;
  }

  static bool isActionMessageResolved(Message msg) {
    final ac = msg.metadata?['action_confirmation'] as Map<String, dynamic>?;
    if (ac == null) return false;
    if (ac['selected_action_id'] != null) return true;
    final responded =
        msg.metadata?['action_confirmation_responded'] as Map<String, dynamic>?;
    return responded != null;
  }

  static bool? planApprovalDecision(Message msg) {
    if (!isPlanMessageResolved(msg)) return null;
    final responded =
        msg.metadata?['plan_approval_responded'] as Map<String, dynamic>?;
    if (responded != null) {
      return responded['approved'] as bool?;
    }
    final plan = msg.metadata?['plan_approval'] as Map<String, dynamic>?;
    return plan?['_approved'] as bool?;
  }

  static String? actionSelectedId(Message msg) {
    final ac = msg.metadata?['action_confirmation'] as Map<String, dynamic>?;
    if (ac != null) {
      final selected = ac['selected_action_id'] as String?;
      if (selected != null && selected.isNotEmpty) return selected;
    }
    final responded =
        msg.metadata?['action_confirmation_responded'] as Map<String, dynamic>?;
    final fromResponded = responded?['action_id'] as String?;
    if (fromResponded != null && fromResponded.isNotEmpty) return fromResponded;
    return null;
  }

  /// First chat message that shows this hub item as already answered.
  static Message? findResolvedMessage(
    PendingApprovalItem item,
    Iterable<Message> messages,
  ) {
    if (item.messageId != null) {
      for (final msg in messages) {
        if (msg.id != item.messageId) continue;
        final resolved = switch (item.kind) {
          PendingApprovalKind.plan => isPlanMessageResolved(msg),
          PendingApprovalKind.action => isActionMessageResolved(msg),
        };
        if (resolved) return msg;
      }
    }

    final parsed = _parseHubId(item);
    for (final msg in messages) {
      switch (item.kind) {
        case PendingApprovalKind.plan:
          final plan = msg.metadata?['plan_approval'] as Map<String, dynamic>?;
          if (plan == null) continue;
          if (parsed.workflowId != null &&
              plan['_workflowId'] == parsed.workflowId &&
              isPlanMessageResolved(msg)) {
            return msg;
          }
        case PendingApprovalKind.action:
          final ac = msg.metadata?['action_confirmation'] as Map<String, dynamic>?;
          if (ac == null) continue;
          if (parsed.confirmationId != null &&
              ac['confirmation_id'] == parsed.confirmationId &&
              isActionMessageResolved(msg)) {
            return msg;
          }
      }
    }
    return null;
  }

  static bool isResolvedInMessages(
    PendingApprovalItem item,
    Iterable<Message> messages,
  ) =>
      findResolvedMessage(item, messages) != null;

  /// Returns true when the banner / badge should still remind the user.
  static Future<bool> isStillPending({
    required PendingApprovalItem item,
    required Iterable<Message> messages,
  }) async {
    if (isResolvedInMessages(item, messages)) return false;
    return switch (item.kind) {
      PendingApprovalKind.plan => _hasUnansweredPlanMatch(item, messages),
      PendingApprovalKind.action => _hasUnansweredActionMatch(item, messages),
    };
  }

  static bool _hasUnansweredPlanMatch(
    PendingApprovalItem item,
    Iterable<Message> messages,
  ) {
    final parsed = _parseHubId(item);
    for (final msg in messages) {
      final plan = msg.metadata?['plan_approval'] as Map<String, dynamic>?;
      if (plan == null || isPlanMessageResolved(msg)) continue;
      if (item.messageId != null && msg.id == item.messageId) return true;
      if (parsed.workflowId != null &&
          plan['_workflowId'] == parsed.workflowId) {
        return true;
      }
    }
    return false;
  }

  static bool _hasUnansweredActionMatch(
    PendingApprovalItem item,
    Iterable<Message> messages,
  ) {
    final parsed = _parseHubId(item);
    for (final msg in messages) {
      final ac = msg.metadata?['action_confirmation'] as Map<String, dynamic>?;
      if (ac == null || isActionMessageResolved(msg)) continue;
      if (item.messageId != null && msg.id == item.messageId) return true;
      if (parsed.confirmationId != null &&
          ac['confirmation_id'] == parsed.confirmationId) {
        return true;
      }
    }
    return false;
  }

  static _ParsedHubId _parseHubId(PendingApprovalItem item) {
    final prefix = item.kind == PendingApprovalKind.plan ? 'plan:' : 'action:';
    if (!item.id.startsWith(prefix)) {
      return const _ParsedHubId();
    }
    final rest = item.id.substring(prefix.length);
    if (!rest.contains(':')) {
      return item.kind == PendingApprovalKind.plan
          ? _ParsedHubId(workflowId: rest)
          : _ParsedHubId(confirmationId: rest);
    }
    return const _ParsedHubId();
  }
}

class _ParsedHubId {
  final String? workflowId;
  final String? confirmationId;

  const _ParsedHubId({this.workflowId, this.confirmationId});
}

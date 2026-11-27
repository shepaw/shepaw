import 'dart:async';

import '../../models/message.dart';
import '../local_database_service.dart';
import '../logger_service.dart';
import 'pending_approval_item.dart';
import 'pending_approval_reconciler.dart';

/// Global aggregator of high-priority pending approvals for reachability UI.
///
/// Approval cards still live in chat messages; this hub only tracks reminders
/// for list badges, in-app banner, and system notifications.
class PendingApprovalHub {
  PendingApprovalHub._();
  static final PendingApprovalHub instance = PendingApprovalHub._();

  static const _tag = 'PendingApprovalHub';

  final Map<String, PendingApprovalItem> _items = {};
  final Set<String> _dismissedIds = {};
  final _controller = StreamController<List<PendingApprovalItem>>.broadcast();


  List<PendingApprovalItem> get all {
    final list = _items.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  Stream<List<PendingApprovalItem>> get stream async* {
    yield all;
    yield* _controller.stream;
  }

  List<PendingApprovalItem> itemsForChannel(String channelId) =>
      all.where((i) => i.channelId == channelId).toList();

  int countForChannel(String channelId) =>
      _items.values.where((i) => i.channelId == channelId).length;

  /// 是否存在满足 [test] 的待审批项。
  ///
  /// 语义同 `all.any(...)` 但不排序：会话列表每行 build 都要判断一次，
  /// 走 [all] 会为每行复制并排序整个列表。
  bool any(bool Function(PendingApprovalItem item) test) =>
      _items.values.any(test);

  PendingApprovalItem? get latest => all.isEmpty ? null : all.first;

  void upsert(PendingApprovalItem item) {
    if (_dismissedIds.contains(item.id)) return;
    final existing = _items[item.id];
    if (existing != null) {
      final merged = existing.copyWith(
        channelId: item.channelId.isNotEmpty ? item.channelId : null,
        messageId: item.messageId ?? existing.messageId,
        agentName:
            item.agentName.isNotEmpty ? item.agentName : existing.agentName,
        isForm: existing.isForm || item.isForm,
      );
      // Skip no-op updates so reachability UI / notifications are not churned.
      if (merged.messageId == existing.messageId &&
          merged.agentName == existing.agentName &&
          merged.channelId == existing.channelId &&
          merged.agentId == existing.agentId &&
          merged.kind == existing.kind &&
          merged.isForm == existing.isForm) {
        return;
      }
      _items[item.id] = merged;
    } else {
      _items[item.id] = item;
    }
    _emit();
  }

  /// Insert without emitting; used by [hydrate] to batch one stream event.
  void _upsertSilent(PendingApprovalItem item) {
    if (_dismissedIds.contains(item.id)) return;
    final existing = _items[item.id];
    if (existing != null) {
      _items[item.id] = existing.copyWith(
        channelId: item.channelId.isNotEmpty ? item.channelId : null,
        messageId: item.messageId ?? existing.messageId,
        agentName:
            item.agentName.isNotEmpty ? item.agentName : existing.agentName,
        isForm: existing.isForm || item.isForm,
      );
    } else {
      _items[item.id] = item;
    }
  }

  void resolve(String id) {
    _dismissedIds.remove(id);
    if (_items.remove(id) != null) {
      _emit();
    }
  }

  /// User dismissed the reachability banner; keep the in-chat approval card.
  void dismiss(String id) {
    _dismissedIds.add(id);
    if (_items.remove(id) != null) {
      _emit();
      LoggerService().info('Dismissed approval reminder $id', tag: _tag);
    }
  }

  void resolveByConfirmationId(String confirmationId) =>
      resolve(PendingApprovalItem.actionId(confirmationId));

  void resolveChannel(String channelId) {
    final ids = _items.values
        .where((i) => i.channelId == channelId)
        .map((i) => i.id)
        .toList();
    if (ids.isEmpty) return;
    for (final id in ids) {
      _items.remove(id);
    }
    _emit();
  }

  /// Drop hub reminders that no longer match message / DB state.
  ///
  /// Called after [loadMessages] so a resolved in-chat card cannot keep
  /// reviving the global approval banner when the user leaves the channel.
  Future<void> reconcileForChannel(
    String channelId,
    Iterable<Message> messages,
  ) async {
    final channelItems =
        _items.values.where((i) => i.channelId == channelId).toList();
    if (channelItems.isEmpty) return;

    var changed = false;
    for (final item in channelItems) {
      final stillPending = await PendingApprovalReconciler.isStillPending(
        item: item,
        messages: messages,
      );
      if (stillPending) continue;

      if (_items.remove(item.id) != null) {
        changed = true;
      }
    }
    if (changed) {
      _emit();
      LoggerService().info(
        'Reconciled stale approval reminder(s) for $channelId',
        tag: _tag,
      );
    }
  }

  void resetForPouchSwitch() => resetForTest();

  /// Test helper: clear in-memory state.
  void resetForTest() {
    _items.clear();
    _dismissedIds.clear();
    _emit();
  }

  void _emit() {
    if (!_controller.isClosed) {
      _controller.add(all);
    }
  }

}

import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../services/app_lifecycle_service.dart';
import '../../services/approval/pending_approval_hub.dart';
import '../../services/approval/pending_approval_item.dart';
import '../../services/chat_navigation_service.dart';
import '../../services/route_gate.dart';
import '../../storage/pouch_session.dart';

/// Persistent top banner while there are pending approvals outside the
/// currently viewed channel.
class PendingApprovalBanner extends StatefulWidget {
  final Widget child;

  const PendingApprovalBanner({super.key, required this.child});

  @override
  State<PendingApprovalBanner> createState() => _PendingApprovalBannerState();
}

class _PendingApprovalBannerState extends State<PendingApprovalBanner> {
  StreamSubscription<List<PendingApprovalItem>>? _hubSub;
  StreamSubscription<String?>? _channelSub;

  /// 审核条显隐只重建顶上那一格。child 的父节点不能跟着变：
  /// 退出登录会把登录态打成 false，如果这时从多层 builder 改回直接返回
  /// child，Navigator 会整棵重挂。桌面主页的 PlatformMenuBar 还锁着旧
  /// context，新的一 initState 就断言失败。
  final ValueNotifier<List<PendingApprovalItem>> _items =
      ValueNotifier<List<PendingApprovalItem>>(const []);

  /// activeChannel 变化不改 _items 内容，用独立 tick 通知可见集重算。
  final ValueNotifier<int> _visibleTick = ValueNotifier<int>(0);

  late final Listenable _headerListenable = Listenable.merge([
    RouteGateObserver.onGate,
    PouchSessionStore.loggedIn,
    _visibleTick,
    _items,
  ]);

  @override
  void initState() {
    super.initState();
    _items.value = PendingApprovalHub.instance.all;
    _hubSub = PendingApprovalHub.instance.stream.listen((items) {
      _items.value = items;
    });
    _channelSub = AppLifecycleService().onActiveChannelChanged.listen((_) {
      // activeChannel 只影响可见集（不改 _items），用独立 tick 通知。
      _visibleTick.value++;
    });
  }

  @override
  void dispose() {
    _hubSub?.cancel();
    _channelSub?.cancel();
    _items.dispose();
    _visibleTick.dispose();
    super.dispose();
  }

  List<PendingApprovalItem> _visibleOf(List<PendingApprovalItem> items) {
    final active = AppLifecycleService().activeChannelId;
    if (active == null) return items;
    return items.where((i) => i.channelId != active).toList();
  }

  void _openReview(PendingApprovalItem item) {
    ChatNavigationService.instance.openChannel(
      channelId: item.channelId,
      messageId: item.messageId,
      agentId: item.agentId.isEmpty ? null : item.agentId,
      agentName: item.agentName,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListenableBuilder(
          listenable: _headerListenable,
          builder: (context, _) {
            if (RouteGateObserver.onGate.value) return const SizedBox.shrink();
            if (!PouchSessionStore.loggedIn.value) {
              return const SizedBox.shrink();
            }
            final visible = _visibleOf(_items.value);
            if (visible.isEmpty) return const SizedBox.shrink();
            return _BannerBar(visible: visible, onOpenReview: _openReview);
          },
        ),
        Expanded(child: widget.child),
      ],
    );
  }
}

class _BannerBar extends StatelessWidget {
  final List<PendingApprovalItem> visible;
  final void Function(PendingApprovalItem) onOpenReview;

  const _BannerBar({required this.visible, required this.onOpenReview});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final latest = visible.first;
    final more = visible.length - 1;
    final kindLabel = latest.kind == PendingApprovalKind.plan
        ? l10n.approval_kindPlan
        : l10n.approval_kindAction;
    final title = l10n.approval_bannerTitle(latest.agentName, kindLabel);
    final subtitle = more > 0 ? l10n.approval_morePending(more) : null;
    final colorScheme = Theme.of(context).colorScheme;

    return Dismissible(
      key: ValueKey('approval_banner_${latest.id}'),
      direction: DismissDirection.horizontal,
      background: _DismissBackground(
        label: l10n.approval_dismissReminder,
        align: Alignment.centerLeft,
        color: colorScheme.surfaceContainerHighest,
        foreground: colorScheme.onSurfaceVariant,
        icon: Icons.close,
      ),
      secondaryBackground: _DismissBackground(
        label: l10n.approval_dismissReminder,
        align: Alignment.centerRight,
        color: colorScheme.surfaceContainerHighest,
        foreground: colorScheme.onSurfaceVariant,
        icon: Icons.close,
      ),
      confirmDismiss: (_) async {
        PendingApprovalHub.instance.dismiss(latest.id);
        return true;
      },
      child: Material(
        color: colorScheme.primaryContainer,
        elevation: 1,
        child: SafeArea(
          bottom: false,
          child: InkWell(
            onTap: () => onOpenReview(latest),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.rate_review_outlined,
                    size: 20,
                    color: colorScheme.onPrimaryContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onPrimaryContainer,
                          ),
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: colorScheme.onPrimaryContainer.withValues(
                                alpha: 0.8,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => onOpenReview(latest),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: colorScheme.onPrimaryContainer,
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: Text(l10n.approval_goReview),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DismissBackground extends StatelessWidget {
  final String label;
  final Alignment align;
  final Color color;
  final Color foreground;
  final IconData icon;

  const _DismissBackground({
    required this.label,
    required this.align,
    required this.color,
    required this.foreground,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final labelStyle = Theme.of(context).textTheme.labelMedium?.copyWith(
          color: foreground,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          height: 1.2,
        );

    final trailing = align == Alignment.centerRight;

    return Material(
      color: color,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Align(
            alignment: align,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (trailing) ...[
                  Text(label, style: labelStyle),
                  const SizedBox(width: 6),
                  Icon(icon, color: foreground, size: 18),
                ] else ...[
                  Icon(icon, color: foreground, size: 18),
                  const SizedBox(width: 6),
                  Text(label, style: labelStyle),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

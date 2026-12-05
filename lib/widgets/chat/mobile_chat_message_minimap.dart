import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show LongPressGestureRecognizer;
import 'package:flutter/material.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../../widgets/drawer_swipe_detector.dart';
import 'chat_message_minimap.dart' show ChatMinimapPainter;
import 'chat_nav_entry.dart';

/// Stable keys for the overlay's Stack children and for widget tests.
///
/// They are owned by this widget, not injected by ChatScreen: adding the rail
/// and preview to the Stack during a long press must not reuse the edge strip's
/// Element (and dispose its in-flight [LongPressGestureRecognizer]).
const Key chatMobileMinimapEdgeKey =
    ValueKey<String>('chat_mobile_minimap_edge');
const Key chatMobileMinimapRailKey =
    ValueKey<String>('chat_mobile_minimap_rail');

const Key _chatMobileMinimapPreviewSlotKey =
    ValueKey<String>('chat_mobile_minimap_preview_slot');

const double _edgeWidth = 18.0;
const double _edgeRightInset = 2.0;

/// Touch-first phase-two minimap for mobile chat.
///
/// There is no hover state: a thin right-side rail is painted while the list is
/// scrolling or while the user is scrubbing, and a long press on the edge strip
/// pins it in place. The rail and the preview are [IgnorePointer] — only the
/// edge strip is interactive.
///
/// The edge strip uses a translucent [LongPressGestureRecognizer] instead of an
/// opaque raw pointer listener: until the long press wins the gesture arena,
/// vertical drags still go to the message list, horizontal swipes still go to
/// [DrawerSwipeDetector], and taps/wheel events still reach the list below.
/// Once the recognizer wins, the list and drawer recognizers are rejected and
/// the vertical drag becomes a scrub. The strip starts just outside the system
/// gesture inset so iOS/Android back gestures are not contested; the same
/// resolver as the drawer detector is used to keep both in sync.
///
/// [reservedRightPadding] is the list's right padding ChatScreen must use when
/// this widget is mounted, so message bubbles (and their own long-press menu
/// recognizers) never sit under the strip.
class MobileChatMessageMinimap extends StatefulWidget {
  final ChatNavIndex navIndex;
  final ItemPositionsListener itemPositionsListener;
  final bool Function(Iterable<ItemPosition>) isAtBottom;

  /// True from [ScrollStartNotification] to [ScrollEndNotification].
  final ValueListenable<bool> scrollActive;
  final ValueListenable<bool> hasMoreOlderMessages;
  final ValueListenable<bool> olderMessagesLoading;
  final int metadataRevision;
  final void Function(ChatNavEntry entry) onSelectEntry;
  final void Function(ChatNavEntry entry) onScrubEntry;
  final VoidCallback onEngageUserScrolledUp;
  final VoidCallback onLoadOlder;

  const MobileChatMessageMinimap({
    super.key,
    required this.navIndex,
    required this.itemPositionsListener,
    required this.isAtBottom,
    required this.scrollActive,
    required this.hasMoreOlderMessages,
    required this.olderMessagesLoading,
    required this.metadataRevision,
    required this.onSelectEntry,
    required this.onScrubEntry,
    required this.onEngageUserScrolledUp,
    required this.onLoadOlder,
  });

  /// Right padding ChatScreen must reserve on the message list so bubbles and
  /// their long-press menus never overlap the interactive edge strip.
  static double reservedRightPadding(BuildContext context) =>
      DrawerSwipeDetector.resolveTrailingEdgeBlockWidth(context) +
      _edgeRightInset +
      _edgeWidth +
      2.0;

  @override
  State<MobileChatMessageMinimap> createState() =>
      _MobileChatMessageMinimapState();
}

class _MobileChatMessageMinimapState
    extends State<MobileChatMessageMinimap> {
  static const double _railWidth = 14.0;
  static const double _olderHintHeight = 14.0;
  static const double _newerHintHeight = 14.0;
  static const Duration _longPressDelay = Duration(milliseconds: 320);
  static const Duration _scrubThrottle = Duration(milliseconds: 50);

  bool _interacting = false;
  bool _didDrag = false;
  bool _olderHintActive = false;
  bool _hasMoreOlder = false;
  double _olderHintHitHeight = 0;
  double _viewportHeight = 0;
  double _trackHeight = 0;
  double _contentTop = 0;
  double _pitch = chatNavMinPitch;
  double _trackTop = 0;
  List<ChatNavEntry> _visibleEntries = const <ChatNavEntry>[];
  ChatNavEntry? _activeEntry;
  int? _activeEntryIndex;

  /// Active-centered compression window is frozen while scrubbing, so list
  /// jumps cannot slide the entries under a stationary finger (desktop does
  /// the same). -1 outside an interaction.
  int _frozenActiveFullIndex = -1;

  Timer? _scrubTimer;
  ChatNavEntry? _pendingScrubEntry;

  @override
  void dispose() {
    _scrubTimer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant MobileChatMessageMinimap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.navIndex.structuralKey != widget.navIndex.structuralKey) {
      // The compressed entries changed under the pointer: drop the stale
      // target (it could otherwise commit a jump to a removed message) and
      // never let a trailing scrub use the old nav revision.
      _clearActiveTarget();
      _scrubTimer?.cancel();
      _scrubTimer = null;
      _pendingScrubEntry = null;
      _frozenActiveFullIndex = _interacting
          ? _frozenActiveFullIndex.clamp(-1, widget.navIndex.entries.length - 1).toInt()
          : -1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final trailingBlock =
        DrawerSwipeDetector.resolveTrailingEdgeBlockWidth(context);
    final edgeRight = trailingBlock + _edgeRightInset;
    final railRight = trailingBlock + _edgeWidth + 6;

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportHeight = constraints.maxHeight;
        if (!viewportHeight.isFinite || viewportHeight <= 0) {
          return const SizedBox.shrink();
        }
        _viewportHeight = viewportHeight;
        final trackHeight = math.min(
          (viewportHeight - 88.0).clamp(120.0, 720.0).toDouble(),
          math.max(0.0, viewportHeight - 8.0),
        );
        _trackTop = math.max(0.0, (viewportHeight - trackHeight) / 2);
        _trackHeight = trackHeight;
        return ValueListenableBuilder<bool>(
          valueListenable: widget.scrollActive,
          builder: (context, scrolling, _) {
            return ValueListenableBuilder<bool>(
              valueListenable: widget.hasMoreOlderMessages,
              builder: (context, hasMoreOlder, _) {
                _hasMoreOlder = hasMoreOlder;
                final mayShowDots = hasMoreOlder ||
                    widget.navIndex.entries.length >
                        chatNavMaxSlots(trackHeight);
                final slotHeight = math.max(
                  1.0,
                  trackHeight -
                      (mayShowDots
                          ? _olderHintHeight + _newerHintHeight
                          : 0.0),
                );
                final maxSlots = chatNavMaxSlots(slotHeight);
                return ValueListenableBuilder<Iterable<ItemPosition>>(
                  valueListenable: widget.itemPositionsListener.itemPositions,
                  builder: (context, positions, _) {
                    final activeFullIndex = _interacting
                        ? _frozenActiveFullIndex
                        : resolveActiveNavIndex(
                            positions,
                            widget.navIndex.entries,
                            isAtBottom: widget.isAtBottom(positions),
                          );
                    if (!_interacting) {
                      _frozenActiveFullIndex = activeFullIndex;
                    }
                    final compression = compressNavEntries(
                      widget.navIndex.entries,
                      maxSlots: maxSlots,
                      activeIndex: activeFullIndex,
                    );
                    final entries = compression.entries;
                    if (entries.length < 3) {
                      _visibleEntries = const <ChatNavEntry>[];
                      _olderHintHitHeight = 0;
                      _clearActiveTarget();
                      return Stack(children: [_edgeStrip(edgeRight)]);
                    }
                    final showOlderDots =
                        hasMoreOlder || compression.hasOlderTruncation;
                    final showNewerDots = compression.hasNewerTruncation;
                    final olderPad =
                        showOlderDots ? _olderHintHeight : 0.0;
                    final newerPad =
                        showNewerDots ? _newerHintHeight : 0.0;
                    final availableHeight =
                        math.max(1.0, trackHeight - olderPad - newerPad);
                    final pitch =
                        chatNavPitch(availableHeight, entries.length);
                    final drawnHeight =
                        math.min(availableHeight, pitch * entries.length);
                    _contentTop =
                        olderPad + (availableHeight - drawnHeight) / 2;
                    _pitch = pitch;
                    _visibleEntries = entries;
                    _olderHintHitHeight = olderPad;
                    // History can be exhausted mid-interaction; the dots then
                    // mean local truncation, not a remote page to load.
                    if (!_hasMoreOlder) _olderHintActive = false;
                    final activeIndex = _activeEntryIndex;
                    final activeEntry = _activeEntry;
                    final previewTargetY = activeIndex != null
                        ? _trackTop +
                            _contentTop +
                            (activeIndex + 0.5) * pitch
                        : _trackTop + _olderHintHeight / 2;

                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        if (scrolling || _interacting)
                          Positioned(
                            key: chatMobileMinimapRailKey,
                            right: railRight,
                            top: _trackTop,
                            width: _railWidth,
                            height: trackHeight,
                            child: IgnorePointer(
                              child: CustomPaint(
                                key: const Key(
                                  'chat_mobile_minimap_painter',
                                ),
                                painter: ChatMinimapPainter(
                                  entries: entries,
                                  activeIndex: compression.activeIndex,
                                  pointerIndex: -1,
                                  hoverProgress: 0,
                                  contentTop: _contentTop,
                                  pitch: pitch,
                                  trackHeight: trackHeight,
                                  showOlderDots: showOlderDots,
                                  showNewerDots: showNewerDots,
                                  olderDotsHovered: false,
                                  isDark: isDark,
                                ),
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ),
                        _edgeStrip(edgeRight),
                        if (_interacting &&
                            (_olderHintActive || activeEntry != null))
                          _buildPreview(
                            l10n,
                            isDark: isDark,
                            right: railRight + _railWidth + 8,
                            targetY: previewTargetY,
                            olderHint: _olderHintActive,
                            entry: activeEntry,
                          ),
                      ],
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  /// A translucent long-press recognizer joins the gesture arena without
  /// blocking the message list or the drawer detector's hit-test path. Before
  /// the 320ms deadline, moving past the recognizer's touch slop rejects it,
  /// so ordinary scrolls and swipes win as they did before this widget existed.
  Widget _edgeStrip(double edgeRight) {
    return Positioned(
      key: chatMobileMinimapEdgeKey,
      right: edgeRight,
      top: 0,
      bottom: 0,
      width: _edgeWidth,
      child: RawGestureDetector(
        behavior: HitTestBehavior.translucent,
        gestures: <Type, GestureRecognizerFactory>{
          LongPressGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<
                  LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(duration: _longPressDelay),
            (instance) {
              instance.onLongPressStart = (details) =>
                  _activateInteraction(_trackLocalY(details.localPosition.dy));
              instance.onLongPressMoveUpdate = (details) {
                _didDrag = true;
                _updatePointer(
                  _trackLocalY(details.localPosition.dy),
                  scrub: true,
                );
              };
              instance.onLongPressEnd = (details) {
                _updatePointer(_trackLocalY(details.localPosition.dy));
                _finishInteraction(select: true);
              };
              instance.onLongPressCancel = () =>
                  _finishInteraction(select: false);
            },
          ),
        },
        child: const SizedBox.expand(),
      ),
    );
  }

  Widget _buildPreview(
    AppLocalizations l10n, {
    required bool isDark,
    required double right,
    required double targetY,
    required bool olderHint,
    required ChatNavEntry? entry,
  }) {
    final secondary = isDark
        ? AppColors.darkTextSecondary
        : AppColors.textSecondary;
    final top = math.max(
      8.0,
      math.min(targetY - 28, _viewportHeight - 76),
    );
    return Positioned(
      key: _chatMobileMinimapPreviewSlotKey,
      right: right,
      top: top,
      child: IgnorePointer(
        child: ValueListenableBuilder<bool>(
          valueListenable: widget.olderMessagesLoading,
          builder: (context, loading, _) {
            final String body;
            if (olderHint) {
              body = loading
                  ? l10n.chat_minimapLoadingOlder
                  : l10n.chat_minimapLoadOlder;
            } else {
              body = extractMessagePreview(
                entry!.sourceMessage,
                l10n: l10n,
                imageCount: entry.kind == ChatNavEntryKind.imageGroup
                    ? entry.groupedCount
                    : 1,
                metadataRevision: widget.metadataRevision,
              );
            }
            final sender = entry == null
                ? ''
                : entry.kind == ChatNavEntryKind.collapsedReplies
                    ? l10n.chat_minimapRepliesCount(
                        entry.groupedCount.toString(),
                      )
                    : entry.isMyMessage
                        ? l10n.chat_minimapMe
                        : entry.senderName.isNotEmpty
                            ? entry.senderName
                            : l10n.chat_minimapSystemMessage;
            final longLabel = entry != null && entry.isLongMessage
                ? ' · ${l10n.chat_minimapCharCount(
                    (entry.charCount / 1000).toStringAsFixed(1),
                  )}'
                : '';
            return Container(
              key: const Key('chat_mobile_minimap_preview'),
              width: 210,
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 7,
              ),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkSurface : AppColors.surface,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: isDark ? AppColors.darkOutline : AppColors.outline,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!olderHint && entry != null)
                    Text(
                      '$sender · ${entry.sourceMessage.timeString}'
                      '  ${entry.ordinal}/${entry.totalVisibleCount}'
                      '$longLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: secondary),
                    ),
                  if (!olderHint && entry != null) const SizedBox(height: 3),
                  Text(
                    body,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark
                          ? AppColors.darkTextPrimary
                          : AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  int _resolveActiveIndex() {
    final positions = widget.itemPositionsListener.itemPositions.value;
    return resolveActiveNavIndex(
      positions,
      widget.navIndex.entries,
      isAtBottom: widget.isAtBottom(positions),
    );
  }

  /// The edge strip spans the whole viewport; clamp its pointer to the track
  /// so scrubbing above/below the rail cannot produce out-of-range geometry.
  double _trackLocalY(double edgeLocalDy) =>
      (edgeLocalDy - _trackTop).clamp(0.0, _trackHeight);

  void _clearActiveTarget() {
    _activeEntry = null;
    _activeEntryIndex = null;
    _olderHintActive = false;
  }

  void _activateInteraction(double localDy) {
    if (_interacting || _visibleEntries.length < 3) return;
    _didDrag = false;
    _interacting = true;
    _frozenActiveFullIndex = _resolveActiveIndex();
    widget.onEngageUserScrolledUp();
    if (mounted) setState(() {});
    // Merely summoning the rail must not move the list: only an actual drag
    // emits scrub jumps.
    _updatePointer(localDy);
  }

  void _finishInteraction({required bool select}) {
    if (!_interacting) return;
    final entry = _activeEntry;
    final olderHint = _olderHintActive;
    final didDrag = _didDrag;
    _interacting = false;
    _didDrag = false;
    _frozenActiveFullIndex = -1;
    _clearActiveTarget();
    _scrubTimer?.cancel();
    _scrubTimer = null;
    _pendingScrubEntry = null;
    if (select) {
      if (olderHint) {
        if (_hasMoreOlder) {
          widget.onLoadOlder();
        } else if (_visibleEntries.isNotEmpty) {
          // Local truncation dots have no remote page to load.
          widget.onSelectEntry(_visibleEntries.first);
        }
      } else if (entry != null && didDrag) {
        // A stationary long press only summons the rail; releasing it must
        // not jump the list (or disable streaming follow) for no reason.
        widget.onSelectEntry(entry);
      }
    }
    if (mounted) setState(() {});
  }

  void _updatePointer(double localDy, {bool scrub = false}) {
    final entries = _visibleEntries;
    if (entries.isEmpty) return;
    if (_hasMoreOlder &&
        _olderHintHitHeight > 0 &&
        localDy < _olderHintHitHeight) {
      final changed = !_olderHintActive || _activeEntry != null;
      _activeEntry = null;
      _activeEntryIndex = null;
      _olderHintActive = true;
      // A trailing scrub must not fire after entering the dots: it would move
      // the list and change the anchor used by the load-older request.
      _scrubTimer?.cancel();
      _scrubTimer = null;
      _pendingScrubEntry = null;
      if (changed && mounted) setState(() {});
      return;
    }
    final index = ((localDy - _contentTop) / _pitch - 0.5)
        .clamp(0.0, entries.length - 1.0);
    final hovered = index.round().clamp(0, entries.length - 1).toInt();
    final entry = entries[hovered];
    final changed = _activeEntry?.messageId != entry.messageId ||
        _olderHintActive ||
        _activeEntryIndex != hovered;
    _activeEntry = entry;
    _activeEntryIndex = hovered;
    _olderHintActive = false;
    if (changed && mounted) setState(() {});
    if (scrub) _emitScrub(entry);
  }

  void _emitScrub(ChatNavEntry entry) {
    _pendingScrubEntry = entry;
    if (_scrubTimer != null) return;
    widget.onScrubEntry(entry);
    _scrubTimer = Timer(_scrubThrottle, () {
      _scrubTimer = null;
      final pending = _pendingScrubEntry;
      _pendingScrubEntry = null;
      if (pending != null && _interacting && mounted) {
        widget.onScrubEntry(pending);
      }
    });
  }
}

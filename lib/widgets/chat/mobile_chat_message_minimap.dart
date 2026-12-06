import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart'
    show GestureDisposition, OneSequenceGestureRecognizer, kTouchSlop;
import 'package:flutter/material.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import 'chat_message_minimap.dart' show ChatMinimapPainter, chatMinimapRailLinger;
import 'chat_nav_entry.dart';

/// Stable keys for the overlay's Stack children and for widget tests.
///
/// They are owned by this widget, not injected by ChatScreen: adding the rail
/// and preview to the Stack during a touch must not reuse the edge strip's
/// Element.
const Key chatMobileMinimapEdgeKey =
    ValueKey<String>('chat_mobile_minimap_edge');
const Key chatMobileMinimapRailKey =
    ValueKey<String>('chat_mobile_minimap_rail');

const Key _chatMobileMinimapPreviewSlotKey =
    ValueKey<String>('chat_mobile_minimap_preview_slot');

const double _edgeWidth = 44.0;

/// Touch-first phase-two minimap for mobile chat.
///
/// A manual scroll of the message list reveals the left rail. Touching the
/// rail cancels the hide countdown immediately; lifting the finger starts a
/// fresh linger, so a tap does not dismiss it. A vertical drag on the rail
/// lengthens the active tick the same way desktop hover does.
///
/// The rail sits within the message list's default 16px left padding (ticks
/// span x=2..14), so ChatScreen does not shift bubbles or reserve extra margin
/// for the minimap.
///
/// The edge strip is only mounted while the rail is visible, and joins the
/// gesture arena through [_MobileMinimapGestureRecognizer]: touching the rail
/// gives immediate feedback while vertical scrubbing claims the arena early
/// enough to reject iOS's left-edge interactive pop gesture
/// (`_CupertinoBackGestureDetector`) before thumb drift reaches horizontal
/// slop. Clear horizontal swipes still win for the right drawer or intentional
/// edge back-swipe and cleanly dismiss the preview.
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
    required this.onEngageUserScrolledUp,
    required this.onLoadOlder,
  });

  @override
  State<MobileChatMessageMinimap> createState() =>
      _MobileChatMessageMinimapState();
}

class _MobileChatMessageMinimapState
    extends State<MobileChatMessageMinimap> {
  static const double _railWidth = 14.0;
  /// Wide enough for the same hover peaks the desktop rail draws.
  static const double _expandedRailWidth = 28.0;
  static const double _olderHintHeight = 14.0;
  static const double _newerHintHeight = 14.0;

  /// Brief delay before showing expanded ticks / preview on touchdown so a
  /// left-edge system back-swipe or right-drawer swipe never flashes the rail
  /// preview before horizontal movement rejects it. Vertical scrubbing opens
  /// immediately without waiting for this timer.
  static const Duration _pressFeedbackDelay = Duration(milliseconds: 80);

  bool _interacting = false;
  bool _olderHintActive = false;
  bool _hasMoreOlder = false;
  double _olderHintHitHeight = 0;
  double _viewportWidth = 0;
  double _viewportHeight = 0;
  double _trackHeight = 0;
  double _contentTop = 0;
  double _pitch = chatNavMinPitch;
  double _trackTop = 0;
  List<ChatNavEntry> _visibleEntries = const <ChatNavEntry>[];
  ChatNavEntry? _activeEntry;
  int? _activeEntryIndex;

  /// Current active tick index while scrolling; updated only when the focus
  /// line crosses into a different entry so scrolling within one bubble does
  /// not rebuild or repaint the minimap.
  int _activeFullIndex = -1;

  /// Active-centered compression window is frozen while scrubbing, so list
  /// jumps cannot slide the entries under a stationary finger (desktop does
  /// the same). -1 outside an interaction.
  int _frozenActiveFullIndex = -1;

  ChatNavCompressionResult? _cachedCompression;
  String _cachedCompressionNavKey = '';
  int _cachedCompressionMaxSlots = -1;
  int _cachedCompressionActiveIndex = -2;

  ItemPositionsListener? _attachedPositionsListener;
  ValueListenable<bool>? _attachedScrollActive;
  ValueListenable<bool>? _attachedHasMoreOlder;

  /// Rail stays after [scrollActive] drops, until [chatMinimapRailLinger]
  /// passes with no finger on it and no further scrolling.
  bool _shown = false;
  Timer? _hideTimer;
  Timer? _pressFeedbackTimer;
  double? _pendingTouchY;
  bool _engaged = false;

  @override
  void initState() {
    super.initState();
    _hasMoreOlder = widget.hasMoreOlderMessages.value;
    _shown = widget.scrollActive.value;
    _attachScrollActive();
    _attachHasMoreOlder();
    _attachPositionsListener();
    if (widget.scrollActive.value) {
      _activeFullIndex = _resolveActiveIndex();
    }
  }

  @override
  void dispose() {
    _attachedScrollActive?.removeListener(_onScrollActiveChanged);
    _attachedHasMoreOlder?.removeListener(_onHasMoreOlderChanged);
    _attachedPositionsListener?.itemPositions
        .removeListener(_onPositionsChanged);
    _hideTimer?.cancel();
    _pressFeedbackTimer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant MobileChatMessageMinimap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollActive != widget.scrollActive) {
      _attachScrollActive();
    }
    if (oldWidget.hasMoreOlderMessages != widget.hasMoreOlderMessages) {
      _hasMoreOlder = widget.hasMoreOlderMessages.value;
      _attachHasMoreOlder();
    }
    if (oldWidget.itemPositionsListener != widget.itemPositionsListener) {
      _attachPositionsListener();
    }
    if (oldWidget.navIndex.structuralKey != widget.navIndex.structuralKey) {
      // The compressed entries changed under the pointer: drop the stale
      // target so release cannot jump to a message that no longer exists.
      _invalidateCompressionCache();
      _clearActiveTarget();
      if (_interacting) {
        _frozenActiveFullIndex = _frozenActiveFullIndex
            .clamp(-1, widget.navIndex.entries.length - 1)
            .toInt();
      } else {
        _frozenActiveFullIndex = -1;
        if (widget.scrollActive.value) {
          _activeFullIndex = _resolveActiveIndex();
        }
      }
    }
  }

  void _attachScrollActive() {
    _attachedScrollActive?.removeListener(_onScrollActiveChanged);
    _attachedScrollActive = widget.scrollActive;
    widget.scrollActive.addListener(_onScrollActiveChanged);
  }

  void _attachHasMoreOlder() {
    _attachedHasMoreOlder?.removeListener(_onHasMoreOlderChanged);
    _attachedHasMoreOlder = widget.hasMoreOlderMessages;
    widget.hasMoreOlderMessages.addListener(_onHasMoreOlderChanged);
  }

  void _attachPositionsListener() {
    _attachedPositionsListener?.itemPositions
        .removeListener(_onPositionsChanged);
    _attachedPositionsListener = widget.itemPositionsListener;
    widget.itemPositionsListener.itemPositions
        .addListener(_onPositionsChanged);
  }

  void _onScrollActiveChanged() {
    if (!mounted) return;
    if (widget.scrollActive.value) {
      _hideTimer?.cancel();
      if (!_shown) {
        if (!_interacting) _activeFullIndex = _resolveActiveIndex();
        setState(() => _shown = true);
      } else if (!_interacting) {
        _activeFullIndex = _resolveActiveIndex();
      }
      return;
    }
    _scheduleHide();
  }

  void _scheduleHide() {
    if (_interacting || widget.scrollActive.value) {
      _hideTimer?.cancel();
      return;
    }
    _hideTimer?.cancel();
    _hideTimer = Timer(chatMinimapRailLinger, () {
      if (!mounted || _interacting || widget.scrollActive.value) return;
      setState(() => _shown = false);
    });
  }

  void _onHasMoreOlderChanged() {
    final next = widget.hasMoreOlderMessages.value;
    if (_hasMoreOlder == next) return;
    _hasMoreOlder = next;
    // History can be exhausted mid-interaction; the dots then mean local
    // truncation, not a remote page to load.
    if (!_hasMoreOlder) _olderHintActive = false;
    if (mounted && (widget.scrollActive.value || _interacting)) {
      setState(() {});
    }
  }

  void _onPositionsChanged() {
    // Do zero work when the rail is hidden (idle / streaming) or frozen during
    // an active scrub. Keep updating while the rail lingers after a minimap
    // jump so the active tick moves to the newly landed message.
    if (!mounted || _interacting || !(_shown || widget.scrollActive.value)) {
      return;
    }
    final next = _resolveActiveIndex();
    if (next == _activeFullIndex) return;
    _activeFullIndex = next;
    setState(() {});
  }

  void _invalidateCompressionCache() {
    _cachedCompression = null;
    _cachedCompressionNavKey = '';
    _cachedCompressionMaxSlots = -1;
    _cachedCompressionActiveIndex = -2;
  }

  ChatNavCompressionResult _resolveCompression({
    required int maxSlots,
    required int activeFullIndex,
  }) {
    final navKey = widget.navIndex.structuralKey;
    final cached = _cachedCompression;
    if (cached != null &&
        _cachedCompressionNavKey == navKey &&
        _cachedCompressionMaxSlots == maxSlots &&
        _cachedCompressionActiveIndex == activeFullIndex) {
      return cached;
    }
    final result = compressNavEntries(
      widget.navIndex.entries,
      maxSlots: maxSlots,
      activeIndex: activeFullIndex,
    );
    _cachedCompression = result;
    _cachedCompressionNavKey = navKey;
    _cachedCompressionMaxSlots = maxSlots;
    _cachedCompressionActiveIndex = activeFullIndex;
    return result;
  }

  _TrackLayout? _computeTrackLayout({
    required bool hasMoreOlder,
    required int activeFullIndex,
  }) {
    final trackHeight = _trackHeight;
    if (trackHeight <= 0 || widget.navIndex.entries.length < 3) {
      _visibleEntries = const <ChatNavEntry>[];
      _olderHintHitHeight = 0;
      return null;
    }
    final mayShowDots = hasMoreOlder ||
        widget.navIndex.entries.length > chatNavMaxSlots(trackHeight);
    final slotHeight = math.max(
      1.0,
      trackHeight -
          (mayShowDots ? _olderHintHeight + _newerHintHeight : 0.0),
    );
    final maxSlots = chatNavMaxSlots(slotHeight);
    final compression = _resolveCompression(
      maxSlots: maxSlots,
      activeFullIndex: activeFullIndex,
    );
    final entries = compression.entries;
    if (entries.length < 3) {
      _visibleEntries = const <ChatNavEntry>[];
      _olderHintHitHeight = 0;
      return null;
    }
    final showOlderDots = hasMoreOlder || compression.hasOlderTruncation;
    final showNewerDots = compression.hasNewerTruncation;
    final olderPad = showOlderDots ? _olderHintHeight : 0.0;
    final newerPad = showNewerDots ? _newerHintHeight : 0.0;
    final availableHeight =
        math.max(1.0, trackHeight - olderPad - newerPad);
    final pitch = chatNavPitch(availableHeight, entries.length);
    final drawnHeight = math.min(availableHeight, pitch * entries.length);
    final contentTop = olderPad + (availableHeight - drawnHeight) / 2;

    _contentTop = contentTop;
    _pitch = pitch;
    _visibleEntries = entries;
    _olderHintHitHeight = olderPad;

    return _TrackLayout(
      compression: compression,
      contentTop: contentTop,
      pitch: pitch,
      showOlderDots: showOlderDots,
      showNewerDots: showNewerDots,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final leftInset = MediaQuery.paddingOf(context).left;
    final edgeLeft = leftInset;
    final railLeft = leftInset;

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportWidth = constraints.maxWidth;
        final viewportHeight = constraints.maxHeight;
        if (!viewportHeight.isFinite || viewportHeight <= 0) {
          return const SizedBox.shrink();
        }
        _viewportWidth = viewportWidth.isFinite ? viewportWidth : 0;
        _viewportHeight = viewportHeight;
        final trackHeight = math.min(
          (viewportHeight - 88.0).clamp(120.0, 720.0).toDouble(),
          math.max(0.0, viewportHeight - 8.0),
        );
        _trackTop = math.max(0.0, (viewportHeight - trackHeight) / 2);
        _trackHeight = trackHeight;

        // Shown while the list is being dragged and for a short linger after,
        // and the whole time a finger is on the rail.
        final showRail = _shown || _interacting;
        final _TrackLayout? layout;
        if (showRail) {
          final hasMoreOlder = widget.hasMoreOlderMessages.value;
          _hasMoreOlder = hasMoreOlder;
          final activeFullIndex = _interacting
              ? _frozenActiveFullIndex
              : _activeFullIndex;
          layout = _computeTrackLayout(
            hasMoreOlder: hasMoreOlder,
            activeFullIndex: activeFullIndex,
          );
          if (layout == null) {
            _clearActiveTarget();
          } else if (!_hasMoreOlder) {
            // History can be exhausted mid-interaction; the dots then mean
            // local truncation, not a remote page to load.
            _olderHintActive = false;
          }
        } else {
          layout = null;
        }

        final activeIndex = _activeEntryIndex;
        final activeEntry = _activeEntry;
        final railWidth =
            _interacting ? _expandedRailWidth : _railWidth;
        final pointerIndex = _interacting && activeIndex != null
            ? activeIndex.toDouble()
            : -1.0;
        final previewTargetY = layout != null && activeIndex != null
            ? _trackTop +
                layout.contentTop +
                (activeIndex + 0.5) * layout.pitch
            : _trackTop + _olderHintHeight / 2;

        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (layout != null)
              Positioned(
                key: chatMobileMinimapRailKey,
                left: railLeft,
                top: _trackTop,
                width: railWidth,
                height: trackHeight,
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      key: const Key('chat_mobile_minimap_painter'),
                      painter: ChatMinimapPainter(
                        entries: layout.compression.entries,
                        activeIndex: layout.compression.activeIndex,
                        pointerIndex: pointerIndex,
                        hoverProgress: _interacting ? 1 : 0,
                        emphasizeActive: _interacting,
                        contentTop: layout.contentTop,
                        pitch: layout.pitch,
                        trackHeight: trackHeight,
                        showOlderDots: layout.showOlderDots,
                        showNewerDots: layout.showNewerDots,
                        olderDotsHovered: false,
                        isDark: isDark,
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            if (layout != null) _edgeStrip(edgeLeft),
            if (layout != null &&
                _interacting &&
                (_olderHintActive || activeEntry != null))
              _buildPreview(
                l10n,
                isDark: isDark,
                left: railLeft + railWidth + 8,
                targetY: previewTargetY,
                olderHint: _olderHintActive,
                entry: activeEntry,
              ),
          ],
        );
      },
    );
  }

  /// Wide enough to grab with a thumb once the rail is visible. Joins the
  /// gesture arena so vertical scrubbing rejects iOS left-edge swipe-back
  /// (`_CupertinoBackGestureDetector`) while clear horizontal swipes still
  /// reach the right drawer or intentional back-swipe.
  Widget _edgeStrip(double edgeLeft) {
    return Positioned(
      key: chatMobileMinimapEdgeKey,
      left: edgeLeft,
      top: 0,
      bottom: 0,
      width: _edgeWidth,
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: <Type, GestureRecognizerFactory>{
          _MobileMinimapGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<
                  _MobileMinimapGestureRecognizer>(
            () => _MobileMinimapGestureRecognizer(debugOwner: this),
            (_MobileMinimapGestureRecognizer instance) {
              instance
                ..onTouchStart = _onTouchStart
                ..onVerticalClaim = _onVerticalClaim
                ..onHorizontalBias = _onHorizontalBias
                ..onTouchMove = _onTouchMove
                ..onTouchEnd = _onTouchEnd
                ..onTouchCancel = _onTouchCancel;
            },
          ),
        },
        child: const SizedBox.expand(),
      ),
    );
  }

  void _onTouchStart(Offset localPosition) {
    _hideTimer?.cancel();
    _pressFeedbackTimer?.cancel();
    final localY = _trackLocalY(localPosition.dy);
    _pendingTouchY = localY;
    _pressFeedbackTimer = Timer(_pressFeedbackDelay, () {
      _pressFeedbackTimer = null;
      if (!mounted || _interacting) return;
      final pendingY = _pendingTouchY;
      if (pendingY == null) return;
      _beginTouch(pendingY);
    });
  }

  void _onVerticalClaim(Offset localPosition) {
    _pressFeedbackTimer?.cancel();
    _pressFeedbackTimer = null;
    if (!_interacting) {
      _beginTouch(_trackLocalY(localPosition.dy));
    }
  }

  void _onHorizontalBias() {
    _pressFeedbackTimer?.cancel();
    _pressFeedbackTimer = null;
  }

  void _onTouchMove(Offset localPosition, bool exceededTouchSlop) {
    final localY = _trackLocalY(localPosition.dy);
    _pendingTouchY = localY;
    if (exceededTouchSlop) {
      _engageIfNeeded();
    }
    if (_interacting) {
      _updatePointer(localY);
    }
  }

  void _onTouchEnd(Offset localPosition) {
    _pressFeedbackTimer?.cancel();
    _pressFeedbackTimer = null;
    _pendingTouchY = null;
    final localY = _trackLocalY(localPosition.dy);
    if (!_interacting) {
      _beginTouch(localY);
    }
    if (_interacting) {
      _engageIfNeeded();
      _updatePointer(localY);
      _finishInteraction(select: true);
    } else {
      _scheduleHide();
    }
  }

  void _onTouchCancel() {
    _pressFeedbackTimer?.cancel();
    _pressFeedbackTimer = null;
    _pendingTouchY = null;
    if (_interacting) {
      _finishInteraction(select: false);
    } else {
      _scheduleHide();
    }
  }

  Widget _buildPreview(
    AppLocalizations l10n, {
    required bool isDark,
    required double left,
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
    final previewWidth = _viewportWidth > 0
        ? math.min(210.0, math.max(120.0, _viewportWidth - left - 12.0))
        : 210.0;
    return Positioned(
      key: _chatMobileMinimapPreviewSlotKey,
      left: left,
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
              width: previewWidth,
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
      entryIndexByRawDisplayIndex: widget.navIndex.entryIndexByRawDisplayIndex,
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

  void _beginTouch(double localDy) {
    if (_interacting || widget.navIndex.entries.length < 3) return;
    final activeFullIndex = _resolveActiveIndex();
    _hasMoreOlder = widget.hasMoreOlderMessages.value;
    final layout = _computeTrackLayout(
      hasMoreOlder: _hasMoreOlder,
      activeFullIndex: activeFullIndex,
    );
    if (layout == null || _visibleEntries.length < 3) return;
    _engaged = false;
    _interacting = true;
    _frozenActiveFullIndex = activeFullIndex;
    _hideTimer?.cancel();
    if (mounted) setState(() {});
    _updatePointer(localDy);
  }

  void _engageIfNeeded() {
    if (_engaged) return;
    _engaged = true;
    widget.onEngageUserScrolledUp();
  }

  void _finishInteraction({required bool select}) {
    if (!_interacting) return;
    final entry = _activeEntry;
    final olderHint = _olderHintActive;
    _interacting = false;
    _engaged = false;
    _frozenActiveFullIndex = -1;
    _clearActiveTarget();
    if (select) {
      if (olderHint) {
        if (_hasMoreOlder) {
          widget.onLoadOlder();
        } else if (_visibleEntries.isNotEmpty) {
          // Local truncation dots have no remote page to load.
          widget.onSelectEntry(_visibleEntries.first);
        }
      } else if (entry != null) {
        // A tap and the end of a drag both jump here. The linger timer is
        // restarted below, so lifting the finger does not dismiss the rail.
        widget.onSelectEntry(entry);
      }
    }
    if (widget.scrollActive.value) {
      _activeFullIndex = _resolveActiveIndex();
    }
    _scheduleHide();
    if (mounted) setState(() {});
  }

  void _updatePointer(double localDy) {
    final entries = _visibleEntries;
    if (entries.isEmpty) return;
    if (_hasMoreOlder &&
        _olderHintHitHeight > 0 &&
        localDy < _olderHintHitHeight) {
      final changed = !_olderHintActive || _activeEntry != null;
      _activeEntry = null;
      _activeEntryIndex = null;
      _olderHintActive = true;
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
  }
}

class _TrackLayout {
  final ChatNavCompressionResult compression;
  final double contentTop;
  final double pitch;
  final bool showOlderDots;
  final bool showNewerDots;

  const _TrackLayout({
    required this.compression,
    required this.contentTop,
    required this.pitch,
    required this.showOlderDots,
    required this.showNewerDots,
  });
}

/// Single-pointer gesture recognizer for [MobileChatMessageMinimap]'s edge strip.
///
/// Participates in the gesture arena so vertical scrubbing on the left rail
/// rejects iOS's `_CupertinoBackGestureDetector` (`HorizontalDragGestureRecognizer`
/// on the left 20px) before natural rightward thumb drift reaches `kTouchSlop`,
/// while still yielding to clear horizontal swipes (such as opening the right
/// drawer or an intentional horizontal edge back-swipe).
class _MobileMinimapGestureRecognizer extends OneSequenceGestureRecognizer {
  _MobileMinimapGestureRecognizer({super.debugOwner});

  /// Vertical movement at which the rail claims the arena — below `kTouchSlop`
  /// (18px) so genuine vertical scrubbing beats `_CupertinoBackGestureDetector`
  /// before thumb drift reaches 18px horizontally, while requiring vertical
  /// dominance so natural left-edge back swipes are never hijacked.
  static const double _verticalClaimSlop = 10.0;
  static const double _horizontalBiasSlop = 6.0;
  static const double _verticalDominanceRatio = 1.2;

  void Function(Offset localPosition)? onTouchStart;
  void Function(Offset localPosition)? onVerticalClaim;
  VoidCallback? onHorizontalBias;
  void Function(Offset localPosition, bool exceededTouchSlop)? onTouchMove;
  void Function(Offset localPosition)? onTouchEnd;
  VoidCallback? onTouchCancel;

  int? _activePointer;
  Offset? _origin;
  bool _resolved = false;
  bool _accepted = false;

  @override
  String get debugDescription => 'mobile minimap rail';

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_activePointer != null) return;
    _activePointer = event.pointer;
    _origin = event.localPosition;
    _resolved = false;
    _accepted = false;
    startTrackingPointer(event.pointer, event.transform);
    onTouchStart?.call(event.localPosition);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _activePointer) return;
    final origin = _origin;
    if (origin == null) return;

    if (event is PointerMoveEvent) {
      final delta = event.localPosition - origin;
      final absDx = delta.dx.abs();
      final absDy = delta.dy.abs();

      if (!_resolved) {
        if (absDy >= _verticalClaimSlop &&
            absDy > absDx * _verticalDominanceRatio) {
          _resolved = true;
          _accepted = true;
          resolvePointer(event.pointer, GestureDisposition.accepted);
          if (_activePointer != event.pointer) return;
          onVerticalClaim?.call(event.localPosition);
        } else if (absDx > kTouchSlop && absDx > absDy) {
          final pointer = event.pointer;
          _reset();
          stopTrackingPointer(pointer);
          resolvePointer(pointer, GestureDisposition.rejected);
          onTouchCancel?.call();
          return;
        } else if (absDx >= _horizontalBiasSlop && absDx > absDy) {
          onHorizontalBias?.call();
        }
      }

      if (_activePointer != event.pointer) return;
      onTouchMove?.call(event.localPosition, absDy > kTouchSlop);
      return;
    }

    if (event is PointerUpEvent) {
      final pointer = event.pointer;
      final localPosition = event.localPosition;
      if (!_resolved) {
        _resolved = true;
        _accepted = true;
        resolvePointer(pointer, GestureDisposition.accepted);
      }
      if (_activePointer != pointer) return;
      final accepted = _accepted;
      stopTrackingPointer(pointer);
      _reset();
      if (accepted) {
        onTouchEnd?.call(localPosition);
      } else {
        onTouchCancel?.call();
      }
      return;
    }

    if (event is PointerCancelEvent) {
      final pointer = event.pointer;
      final wasUnresolved = !_resolved;
      _reset();
      stopTrackingPointer(pointer);
      if (wasUnresolved) {
        resolvePointer(pointer, GestureDisposition.rejected);
      }
      onTouchCancel?.call();
    }
  }

  @override
  void acceptGesture(int pointer) {
    if (pointer != _activePointer) return;
    _resolved = true;
    _accepted = true;
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer != _activePointer) return;
    _reset();
    stopTrackingPointer(pointer);
    onTouchCancel?.call();
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  void _reset() {
    _activePointer = null;
    _origin = null;
    _resolved = false;
    _accepted = false;
  }
}

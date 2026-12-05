import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show Listenable, ValueListenable;
import 'package:flutter/gestures.dart'
    show
        PointerPanZoomStartEvent,
        TapGestureRecognizer,
        VerticalDragGestureRecognizer;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../controllers/chat_message_window.dart';
import '../../l10n/app_localizations.dart';
import '../../models/message.dart';
import '../../theme/app_theme.dart';
import 'chat_nav_entry.dart';

/// How long the rail stays after a manual scroll or a pointer leaves it.
const Duration chatMinimapRailLinger = Duration(milliseconds: 1200);

typedef ChatNavEntryCallback = void Function(ChatNavEntry entry);
typedef ChatNavBottomResolver = bool Function(Iterable<ItemPosition> positions);

/// Desktop chat-message minimap.
///
/// This widget owns its hover/scrub state and listens to the chat controller's
/// `contentListenable` and item positions itself. None of its state changes call
/// `ChatScreen.setState`.
class ChatMessageMinimap extends StatefulWidget {
  final List<Message> messages;
  final Map<String, Message> messageById;
  final Set<String> streamingIds;
  final Listenable contentListenable;
  final Listenable streamingListenable;
  final ItemPositionsListener itemPositionsListener;
  final ValueListenable<bool> olderMessagesLoading;
  final ValueListenable<bool> hasMoreOlderMessages;
  final String? channelId;
  final ChatNavIndexMemo displayIndexMemo;
  final ChatNavIndex? navIndex;
  final int metadataRevision;

  /// Reserved for the forward-order PeerChatScreen in phase two.
  final bool reverse;

  final ChatNavEntryCallback onSelectEntry;
  final ChatNavEntryCallback onScrubEntry;
  final VoidCallback onEngageUserScrolledUp;
  final VoidCallback onLoadOlder;
  final ChatNavBottomResolver isAtBottom;

  /// User-driven list scrolling. Null keeps the rail visible (tests). When
  /// set, the rail appears while this is true and lingers briefly after.
  final ValueListenable<bool>? scrollActive;

  const ChatMessageMinimap({
    super.key,
    required this.messages,
    required this.messageById,
    required this.streamingIds,
    required this.contentListenable,
    required this.streamingListenable,
    required this.itemPositionsListener,
    required this.olderMessagesLoading,
    required this.hasMoreOlderMessages,
    required this.displayIndexMemo,
    required this.metadataRevision,
    this.navIndex,
    required this.onSelectEntry,
    required this.onScrubEntry,
    required this.onEngageUserScrolledUp,
    required this.onLoadOlder,
    required this.isAtBottom,
    this.scrollActive,
    this.channelId,
    this.reverse = true,
  });

  @override
  State<ChatMessageMinimap> createState() => _ChatMessageMinimapState();
}

class _ChatMessageMinimapState extends State<ChatMessageMinimap>
    with TickerProviderStateMixin {
  static const Duration _hoverDuration = Duration(milliseconds: 150);
  static const Duration _previewHideDelay = Duration(milliseconds: 120);
  static const Duration _scrubThrottle = Duration(milliseconds: 50);
  static const double _hotZoneWidth = 28.0;
  static const double _restHitZoneWidth = 16.0;
  static const double _activeHitZoneWidth = 28.0;

  /// Ticks start on the chat pane's left edge.
  static const double _tickOriginX = 0.0;
  static const double _olderHintHeight = 14.0;
  static const double _newerHintHeight = 14.0;

  late final AnimationController _hoverController;
  Ticker? _pointerTicker;
  Duration? _lastTickElapsed;
  final ValueNotifier<int> _paintTick = ValueNotifier<int>(0);

  Timer? _previewHideTimer;
  Timer? _scrubThrottleTimer;
  ChatNavEntry? _pendingScrubEntry;
  bool _isHovering = false;
  bool _scrubbing = false;
  bool _showPreview = false;
  bool _hoveredOlderHint = false;
  int? _hoveredIndex;
  ChatNavEntry? _hoveredEntry;

  String _navKey = '';
  List<ChatNavEntry> _fullEntries = const <ChatNavEntry>[];
  Map<int, int> _entryIndexByRawDisplayIndex = const <int, int>{};
  final Map<String, int> _fullEntryIndexById = <String, int>{};
  final Map<String, int> _visibleEntryIndexById = <String, int>{};
  final Map<String, String> _previewCache = <String, String>{};

  // Geometry of the most recent build, used by pointer callbacks.
  List<ChatNavEntry> _visibleEntries = const <ChatNavEntry>[];
  double _contentTop = 0;
  double _pitch = chatNavMinPitch;
  double _olderHintHitHeight = 0;
  bool _olderHintActive = false;
  double _targetPointerIndex = -1;
  double _currentPointerIndex = -1;
  int _activeFullIndex = -1;
  ItemPositionsListener? _attachedPositionsListener;
  ValueListenable<bool>? _attachedScrollActive;
  bool _railShown = true;
  Timer? _railHideTimer;

  @override
  void initState() {
    super.initState();
    _hoverController = AnimationController(
      vsync: this,
      duration: _hoverDuration,
      lowerBound: 0,
      upperBound: 1,
      value: 0,
    )
      ..addListener(_notifyPaint)
      ..addStatusListener(_onHoverStatusChanged);
    _pointerTicker = createTicker(_onPointerTick);
    widget.contentListenable.addListener(_onContentChanged);
    widget.streamingListenable.addListener(_onStreamingChanged);
    if (widget.scrollActive != null) {
      _railShown = widget.scrollActive!.value;
      _attachScrollActive();
    }
    _syncEntries();
    _activeFullIndex = _resolveActiveIndex();
    _attachPositionsListener();
  }

  @override
  void didUpdateWidget(covariant ChatMessageMinimap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.contentListenable != widget.contentListenable) {
      oldWidget.contentListenable.removeListener(_onContentChanged);
      widget.contentListenable.addListener(_onContentChanged);
    }
    if (oldWidget.streamingListenable != widget.streamingListenable) {
      oldWidget.streamingListenable.removeListener(_onStreamingChanged);
      widget.streamingListenable.addListener(_onStreamingChanged);
    }
    if (oldWidget.displayIndexMemo != widget.displayIndexMemo) {
      // A fresh memo owns a fresh snapshot even if its first structural key
      // happens to match; force _syncEntries to consume it.
      _navKey = '';
    }
    if (oldWidget.itemPositionsListener != widget.itemPositionsListener) {
      _attachPositionsListener();
    }
    if (oldWidget.scrollActive != widget.scrollActive) {
      if (widget.scrollActive == null) {
        _railHideTimer?.cancel();
        _railShown = true;
      }
      _attachScrollActive();
    }
    if (oldWidget.channelId != widget.channelId ||
        oldWidget.reverse != widget.reverse) {
      _resetForChannel();
      _syncEntries();
      _activeFullIndex = _resolveActiveIndex();
    }
  }

  @override
  void dispose() {
    widget.contentListenable.removeListener(_onContentChanged);
    widget.streamingListenable.removeListener(_onStreamingChanged);
    _attachedPositionsListener?.itemPositions
        .removeListener(_onPositionsChanged);
    _attachedScrollActive?.removeListener(_onRailScrollActive);
    _railHideTimer?.cancel();
    _previewHideTimer?.cancel();
    _scrubThrottleTimer?.cancel();
    _pointerTicker?.dispose();
    _hoverController.dispose();
    _paintTick.dispose();
    super.dispose();
  }

  void _attachPositionsListener() {
    _attachedPositionsListener?.itemPositions
        .removeListener(_onPositionsChanged);
    _attachedPositionsListener = widget.itemPositionsListener;
    widget.itemPositionsListener.itemPositions
        .addListener(_onPositionsChanged);
  }

  void _attachScrollActive() {
    _attachedScrollActive?.removeListener(_onRailScrollActive);
    _attachedScrollActive = widget.scrollActive;
    widget.scrollActive?.addListener(_onRailScrollActive);
  }

  void _onRailScrollActive() {
    final active = widget.scrollActive?.value ?? true;
    if (active) {
      _railHideTimer?.cancel();
      if (!_railShown && mounted) setState(() => _railShown = true);
      return;
    }
    _scheduleRailHide();
  }

  /// Keep the rail up while the pointer is on it. Otherwise hide shortly
  /// after the list stops.
  void _scheduleRailHide() {
    if (widget.scrollActive == null) return;
    if (_isHovering || _scrubbing || (widget.scrollActive?.value ?? false)) {
      _railHideTimer?.cancel();
      return;
    }
    _railHideTimer?.cancel();
    _railHideTimer = Timer(chatMinimapRailLinger, () {
      if (!mounted) return;
      if (_isHovering ||
          _scrubbing ||
          (widget.scrollActive?.value ?? false)) {
        return;
      }
      setState(() => _railShown = false);
    });
  }

  int _resolveActiveIndex() {
    final positions = widget.itemPositionsListener.itemPositions.value;
    return resolveActiveNavIndex(
      positions,
      _fullEntries,
      isAtBottom: widget.isAtBottom(positions),
      reverse: widget.reverse,
      entryIndexByRawDisplayIndex: _entryIndexByRawDisplayIndex,
    );
  }

  void _onPositionsChanged() {
    // Freeze the active-centered compression window while the user is dragging;
    // otherwise each list jump shifts the entries under a stationary pointer.
    if (!mounted || _scrubbing) return;
    final next = _resolveActiveIndex();
    if (next == _activeFullIndex) return;
    _activeFullIndex = next;
    setState(() {});
  }

  void _resetForChannel() {
    _navKey = '';
    _fullEntries = <ChatNavEntry>[];
    _entryIndexByRawDisplayIndex = const <int, int>{};
    _visibleEntries = <ChatNavEntry>[];
    _fullEntryIndexById.clear();
    _visibleEntryIndexById.clear();
    _previewCache.clear();
    _previewHideTimer?.cancel();
    _scrubThrottleTimer?.cancel();
    _scrubThrottleTimer = null;
    _pendingScrubEntry = null;
    _resetHoverVisuals();
    _showPreview = false;
    _hoveredOlderHint = false;
    _hoveredIndex = null;
    _hoveredEntry = null;
    _isHovering = false;
    _scrubbing = false;
    _activeFullIndex = -1;
  }

  void _onContentChanged() {
    // In ChatScreen the outer AnimatedBuilder already rebuilds this widget
    // with the fresh shared snapshot; standalone usages still self-refresh.
    if (mounted && widget.navIndex == null) setState(() {});
  }

  void _onStreamingChanged() {
    // Streaming chunks only replace content of live message objects. Use the
    // id indexes to patch those ticks in place; no list scans, full index
    // rebuild, hover reset or whole-screen rebuild per chunk.
    if (!mounted || widget.streamingIds.isEmpty || _fullEntries.isEmpty) {
      return;
    }
    var changed = false;
    for (final id in widget.streamingIds) {
      final live = widget.messageById[id];
      if (live == null) continue;
      final fullIndex = _fullEntryIndexById[id];
      final visibleIndex = _visibleEntryIndexById[id];
      if (fullIndex == null && visibleIndex == null) continue;
      final base = fullIndex != null
          ? _fullEntries[fullIndex]
          : _visibleEntries[visibleIndex!];
      final patched = _patchedStreamingEntry(base, live);
      if (fullIndex != null) _fullEntries[fullIndex] = patched;
      if (visibleIndex != null) _visibleEntries[visibleIndex] = patched;
      if (_hoveredEntry?.messageId == id) {
        _hoveredIndex = visibleIndex ?? fullIndex;
        _hoveredEntry = patched;
      }
      changed = true;
    }
    // Repaint the painter and live preview only; LayoutBuilder/compression and
    // the surrounding Stack are not rebuilt for a content chunk.
    if (changed) _notifyPaint();
  }

  Map<String, int> _entryIndexById(List<ChatNavEntry> entries) =>
      <String, int>{
        for (var i = 0; i < entries.length; i++) entries[i].messageId: i,
      };

  ChatNavEntry _patchedStreamingEntry(ChatNavEntry entry, Message live) {
    final charCount = live.type == MessageType.text
        ? chatNavDisplayCharCount(
            live,
            metadataRevision: widget.metadataRevision,
          )
        : live.content.length;
    return entry.copyWith(
      sourceMessage: live,
      charCount: charCount,
      isLongMessage: charCount >= ChatMessageWindow.longContentChars,
      isStreaming: true,
    );
  }

  void _syncEntries() {
    final index = widget.navIndex ??
        widget.displayIndexMemo.apply(
          messages: widget.messages,
          streamingIds: widget.streamingIds,
          metadataRevision: widget.metadataRevision,
          channelId: widget.channelId,
          reverse: widget.reverse,
        );
    if (index.structuralKey == _navKey) return;
    final previousHoveredId = _hoveredEntry?.messageId;
    final previousOlderHint = _hoveredOlderHint;
    final previousShowPreview = _showPreview;
    _navKey = index.structuralKey;
    _fullEntries = List<ChatNavEntry>.from(index.entries);
    _entryIndexByRawDisplayIndex = index.entryIndexByRawDisplayIndex;
    _fullEntryIndexById
      ..clear()
      ..addAll(_entryIndexById(_fullEntries));
    _previewCache.clear();
    _previewHideTimer?.cancel();

    // Preserve hover/scrub state across structural refreshes whenever the
    // target id still exists; otherwise reset visuals consistently.
    if (previousHoveredId != null) {
      final hoveredIndex = _fullEntryIndexById[previousHoveredId];
      if (hoveredIndex != null) {
        _hoveredIndex = hoveredIndex;
        _hoveredEntry = _fullEntries[hoveredIndex];
        _showPreview = previousShowPreview;
        _hoveredOlderHint = false;
      } else {
        _hoveredIndex = null;
        _hoveredEntry = null;
        _showPreview = false;
        _hoveredOlderHint = false;
        _resetHoverVisuals();
      }
    } else if (previousOlderHint && previousShowPreview) {
      _hoveredOlderHint = true;
      _showPreview = true;
    } else {
      _hoveredIndex = null;
      _hoveredEntry = null;
      _showPreview = false;
      _hoveredOlderHint = false;
      _resetHoverVisuals();
    }
    if (!_scrubbing) _activeFullIndex = _resolveActiveIndex();
  }

  void _notifyPaint() {
    if (mounted) _paintTick.value++;
  }

  void _onHoverStatusChanged(AnimationStatus status) {
    // Keep the last pointer index alive throughout the 150ms reverse fade;
    // clearing it immediately would make the fisheye collapse in one frame.
    if (status == AnimationStatus.dismissed &&
        !_isHovering &&
        !_scrubbing) {
      _resetPointerState();
    }
  }

  void _resetPointerState() {
    _pointerTicker?.stop();
    _lastTickElapsed = null;
    _targetPointerIndex = -1;
    _currentPointerIndex = -1;
    _notifyPaint();
  }

  void _resetHoverVisuals() {
    _resetPointerState();
    _hoverController.value = 0;
  }

  void _onPointerTick(Duration elapsed) {
    final previous = _lastTickElapsed ?? elapsed;
    _lastTickElapsed = elapsed;
    final deltaMs = (elapsed - previous).inMicroseconds / 1000.0;
    if (deltaMs <= 0) return;
    // Exponential damping with a ~45ms time constant; frame-rate independent.
    final alpha = 1.0 - math.exp(-deltaMs / 45.0);
    _currentPointerIndex +=
        (_targetPointerIndex - _currentPointerIndex) * alpha;
    if ((_targetPointerIndex - _currentPointerIndex).abs() < 0.01) {
      _currentPointerIndex = _targetPointerIndex;
      _pointerTicker?.stop();
      _lastTickElapsed = null;
    }
    _notifyPaint();
  }

  void _setSmoothedPointerIndex(double index) {
    _targetPointerIndex = index;
    if (_currentPointerIndex < 0) _currentPointerIndex = index;
    final ticker = _pointerTicker;
    if (ticker == null) return;
    // Do not reset elapsed time on every hover event: an active ticker needs
    // its previous timestamp to integrate damping while the mouse moves.
    if (!ticker.isActive) {
      _lastTickElapsed = null;
      ticker.start();
    }
  }

  @override
  Widget build(BuildContext context) {
    _syncEntries();
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ValueListenableBuilder<bool>(
      valueListenable: widget.hasMoreOlderMessages,
      builder: (context, hasMoreOlder, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final viewportHeight = constraints.maxHeight;
            if (!viewportHeight.isFinite ||
                viewportHeight <= 0 ||
                _fullEntries.length < 3) {
              return const SizedBox.shrink();
            }

            final trackHeight = _trackHeight(viewportHeight);
            if (trackHeight <= 0) return const SizedBox.shrink();
            final trackTop =
                math.max(0.0, (viewportHeight - trackHeight) / 2);
            final baseMaxSlots = chatNavMaxSlots(trackHeight);
            // Dots consume vertical space before ticks are laid out. Reserve
            // that space up front; otherwise a full rail paints its newest
            // ticks below the hot zone and they cannot be hovered or tapped.
            final mayShowTruncationDots =
                hasMoreOlder || _fullEntries.length > baseMaxSlots;
            final slotHeight = math.max(
              1.0,
              trackHeight -
                  (mayShowTruncationDots
                      ? _olderHintHeight + _newerHintHeight
                      : 0.0),
            );
            final maxSlots = chatNavMaxSlots(slotHeight);

            // Position changes only update _activeFullIndex via a listener,
            // and are frozen while scrubbing. Compression therefore does not
            // slide under a stationary pointer on every scroll frame.
            final compression = compressNavEntries(
              _fullEntries,
              maxSlots: maxSlots,
              activeIndex: _activeFullIndex,
            );
            final entries = compression.entries;
            if (entries.length < 3) return const SizedBox.shrink();
            if (!_railShown) return const SizedBox.shrink();

            final showOlderDots =
                hasMoreOlder || compression.hasOlderTruncation;
            final showNewerDots = compression.hasNewerTruncation;
            final olderPad = showOlderDots ? _olderHintHeight : 0.0;
            final newerPad = showNewerDots ? _newerHintHeight : 0.0;
            final availableHeight =
                math.max(1.0, trackHeight - olderPad - newerPad);
            final pitch = chatNavPitch(availableHeight, entries.length);
            final drawnHeight =
                math.min(availableHeight, pitch * entries.length);
            final contentTop =
                olderPad + (availableHeight - drawnHeight) / 2;

            _visibleEntries = List<ChatNavEntry>.from(entries);
            _visibleEntryIndexById
              ..clear()
              ..addAll(_entryIndexById(_visibleEntries));
            _contentTop = contentTop;
            _pitch = pitch;
            _olderHintHitHeight = showOlderDots ? _olderHintHeight : 0.0;
            _olderHintActive = hasMoreOlder;

            final hoveredIndex = _hoveredEntry == null
                ? -1
                : entries.indexWhere(
                    (entry) => entry.messageId == _hoveredEntry!.messageId,
                  );
            final previewEntry =
                hoveredIndex >= 0 ? entries[hoveredIndex] : null;
            final showOlderHint =
                _showPreview && _hoveredOlderHint && _olderHintActive;
            final showMessagePreview =
                _showPreview && !_hoveredOlderHint && previewEntry != null;
            final previewLocalY = showOlderHint
                ? _olderHintHeight / 2
                : hoveredIndex >= 0
                    ? contentTop + (hoveredIndex + 0.5) * pitch
                    : 0.0;
            final previewTargetY = trackTop + previewLocalY;

            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 0,
                  top: trackTop,
                  width: _hotZoneWidth,
                  height: trackHeight,
                  child: _buildTrack(
                    entries: entries,
                    compression: compression,
                    trackHeight: trackHeight,
                    contentTop: contentTop,
                    pitch: pitch,
                    showOlderDots: showOlderDots,
                    showNewerDots: showNewerDots,
                    isDark: isDark,
                  ),
                ),
                if (showOlderHint || showMessagePreview)
                  Positioned.fill(
                    child: _buildPreviewOverlay(
                      context,
                      l10n,
                      isDark: isDark,
                      targetY: previewTargetY,
                      entry: showMessagePreview ? previewEntry : null,
                      olderHint: showOlderHint,
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildTrack({
    required List<ChatNavEntry> entries,
    required ChatNavCompressionResult compression,
    required double trackHeight,
    required double contentTop,
    required double pitch,
    required bool showOlderDots,
    required bool showNewerDots,
    required bool isDark,
  }) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Painting may extend to x=26 for hover peaks, but it must never absorb
        // list gestures. Only the narrow left strip below is hit-testable.
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: ValueListenableBuilder<int>(
                valueListenable: _paintTick,
                builder: (context, _, __) {
                  // Streaming chunks patch _visibleEntries in place; only this
                  // painter needs the updated sourceMessage/isLongMessage state.
                  final liveEntries = _visibleEntries.isNotEmpty
                      ? _visibleEntries
                      : entries;
                  final livePointerIndex = _currentPointerIndex < 0
                      ? -1.0
                      : _currentPointerIndex
                          .clamp(0.0, liveEntries.length - 1.0);
                  return CustomPaint(
                    key: const Key('chat_minimap_painter'),
                    painter: ChatMinimapPainter(
                      entries: liveEntries,
                      activeIndex: compression.activeIndex,
                      pointerIndex: livePointerIndex,
                      hoverProgress: _hoverController.value,
                      contentTop: contentTop,
                      pitch: pitch,
                      trackHeight: trackHeight,
                      showOlderDots: showOlderDots,
                      showNewerDots: showNewerDots,
                      olderDotsHovered: _hoveredOlderHint,
                      isDark: isDark,
                      tickOriginX: _tickOriginX,
                    ),
                    child: const SizedBox.expand(),
                  );
                },
              ),
            ),
          ),
        ),
        // At rest, keep the hit zone strictly inside the default 16px list
        // padding so bubbles and avatars at x>=16 are never blocked. Once
        // hovering or scrubbing, expand to cover the fisheye peak.
        //
        // Hit-testing stays translucent and the drag recognizer rejects
        // trackpad pan-zoom events (matching Flutter's Scrollbar), so mouse
        // wheel and trackpad two-finger scrolling over the rail reach the
        // message list behind it in the same direction as over bubbles, while
        // clicks and pointer drags still win the arena for minimap scrubbing.
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: (_isHovering || _scrubbing || _showPreview)
              ? _activeHitZoneWidth
              : _restHitZoneWidth,
          child: MouseRegion(
            key: const Key('chat_minimap_hot_zone'),
            cursor: SystemMouseCursors.click,
            opaque: false,
            hitTestBehavior: HitTestBehavior.translucent,
            onEnter: (event) {
              final wasHovering = _isHovering;
              _isHovering = true;
              _railHideTimer?.cancel();
              _previewHideTimer?.cancel();
              _updatePointer(event.localPosition.dy);
              if (!wasHovering && mounted) setState(() {});
            },
            onHover: (event) {
              _isHovering = true;
              _previewHideTimer?.cancel();
              _updatePointer(event.localPosition.dy);
            },
            onExit: (_) {
              _isHovering = false;
              _schedulePreviewHide();
              _scheduleRailHide();
              if (!_showPreview && !_scrubbing && mounted) setState(() {});
            },
            child: RawGestureDetector(
              behavior: HitTestBehavior.translucent,
              gestures: <Type, GestureRecognizerFactory>{
                TapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  () => TapGestureRecognizer(debugOwner: this),
                  (TapGestureRecognizer instance) {
                    instance
                      ..onTapUp = _handleTapUp
                      ..gestureSettings =
                          MediaQuery.maybeGestureSettingsOf(context);
                  },
                ),
                _MinimapVerticalDragGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                        _MinimapVerticalDragGestureRecognizer>(
                  () => _MinimapVerticalDragGestureRecognizer(debugOwner: this),
                  (_MinimapVerticalDragGestureRecognizer instance) {
                    instance
                      ..onStart = _handleDragStart
                      ..onUpdate = _handleDragUpdate
                      ..onEnd = _handleDragEnd
                      ..onCancel = _cancelScrub
                      ..gestureSettings =
                          MediaQuery.maybeGestureSettingsOf(context);
                  },
                ),
              },
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewOverlay(
    BuildContext context,
    AppLocalizations l10n, {
    required bool isDark,
    required double targetY,
    required ChatNavEntry? entry,
    required bool olderHint,
  }) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.olderMessagesLoading,
      builder: (context, loading, _) {
        return IgnorePointer(
          child: CustomSingleChildLayout(
            delegate: _PreviewLayoutDelegate(targetY: targetY),
            child: ValueListenableBuilder<int>(
              valueListenable: _paintTick,
              builder: (context, _, __) {
                if (olderHint) {
                  return _buildOlderHintPreview(l10n, isDark, loading);
                }
                final liveEntry = _hoveredEntry ?? entry;
                if (liveEntry == null) return const SizedBox.shrink();
                return _buildMessagePreview(
                  context,
                  l10n,
                  isDark,
                  liveEntry,
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildOlderHintPreview(
    AppLocalizations l10n,
    bool isDark,
    bool loading,
  ) {
    return Container(
      key: const Key('chat_minimap_preview'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: _previewDecoration(isDark),
      child: Text(
        loading
            ? l10n.chat_minimapLoadingOlder
            : l10n.chat_minimapLoadOlder,
        style: TextStyle(
          fontSize: 11.5,
          color: isDark
              ? AppColors.darkTextSecondary
              : AppColors.textSecondary,
        ),
      ),
    );
  }

  Widget _buildMessagePreview(
    BuildContext context,
    AppLocalizations l10n,
    bool isDark,
    ChatNavEntry entry,
  ) {
    final sender = entry.kind == ChatNavEntryKind.collapsedReplies
        ? l10n.chat_minimapRepliesCount(entry.groupedCount.toString())
        : entry.isMyMessage
            ? l10n.chat_minimapMe
            : entry.senderName.isNotEmpty
                ? entry.senderName
                : l10n.chat_minimapSystemMessage;
    final position = '${entry.ordinal}/${entry.totalVisibleCount}';
    final longLabel = entry.isLongMessage
        ? ' · ${l10n.chat_minimapCharCount(
            (entry.charCount / 1000).toStringAsFixed(1),
          )}'
        : '';
    final localeKey = Localizations.localeOf(context).toString();
    final body = _previewText(entry, l10n, localeKey);
    final secondary = isDark
        ? AppColors.darkTextSecondary
        : AppColors.textSecondary;

    return Container(
      key: const Key('chat_minimap_preview'),
      width: 260,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: _previewDecoration(isDark),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$sender · ${entry.sourceMessage.timeString}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: secondary),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$position$longLabel',
                style: TextStyle(fontSize: 11, color: secondary),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            body,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.3,
              color: isDark
                  ? AppColors.darkTextPrimary
                  : AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  BoxDecoration _previewDecoration(bool isDark) {
    return BoxDecoration(
      color: isDark ? AppColors.darkSurface : AppColors.surface,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: isDark ? AppColors.darkOutline : AppColors.outline,
        width: 1,
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x1A000000),
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ],
    );
  }

  String _previewText(
    ChatNavEntry entry,
    AppLocalizations l10n,
    String localeKey,
  ) {
    final imageCount = entry.kind == ChatNavEntryKind.imageGroup
        ? entry.groupedCount
        : 1;
    final key = '$localeKey|${widget.metadataRevision}|${entry.messageId}'
        '|${entry.sourceMessage.content.hashCode}|${entry.groupedCount}'
        '|${entry.kind.index}|$imageCount'
        '|${identityHashCode(entry.sourceMessage.metadata)}';
    final cached = _previewCache[key];
    if (cached != null) return cached;
    final preview = extractMessagePreview(
      entry.sourceMessage,
      l10n: l10n,
      imageCount: imageCount,
      metadataRevision: widget.metadataRevision,
    );
    if (_previewCache.length >= 128) {
      _previewCache.remove(_previewCache.keys.first);
    }
    _previewCache[key] = preview;
    return preview;
  }

  void _updatePointer(double localDy, {bool scrub = false}) {
    final entries = _visibleEntries;
    if (entries.isEmpty) return;
    _previewHideTimer?.cancel();

    final olderHintHit = _olderHintActive &&
        _olderHintHitHeight > 0 &&
        localDy < _olderHintHitHeight;
    if (olderHintHit) {
      final changed = !_showPreview || !_hoveredOlderHint;
      // Preserve the last tick target during a scrub. Releasing inside the
      // older-hint strip must still perform the final precise selection.
      if (_hoveredEntry == null && entries.isNotEmpty) {
        _hoveredIndex = 0;
        _hoveredEntry = entries.first;
      }
      _showPreview = true;
      _hoveredOlderHint = true;
      _hoverController.forward();
      if (changed && mounted) setState(() {});
      _notifyPaint();
      return;
    }

    // Tick i is centered at contentTop + (i + 0.5) * pitch, so subtract the
    // half-slot before rounding; otherwise a click on its center selects i + 1.
    final pointerIndex = ((localDy - _contentTop) / _pitch - 0.5)
        .clamp(0.0, entries.length - 1.0);
    final hoveredIndex = pointerIndex
        .round()
        .clamp(0, entries.length - 1)
        .toInt();
    final entry = entries[hoveredIndex];
    _setSmoothedPointerIndex(pointerIndex);
    final changed = !_showPreview ||
        _hoveredOlderHint ||
        _hoveredIndex != hoveredIndex ||
        _hoveredEntry?.messageId != entry.messageId;
    _showPreview = true;
    _hoveredOlderHint = false;
    _hoveredIndex = hoveredIndex;
    _hoveredEntry = entry;
    _hoverController.forward();
    if (changed && mounted) setState(() {});
    _notifyPaint();
    if (scrub) _emitScrub(entry);
  }

  void _handleTapUp(TapUpDetails details) {
    _previewHideTimer?.cancel();
    _updatePointer(details.localPosition.dy);
    if (_hoveredOlderHint) {
      if (_olderHintActive) {
        widget.onLoadOlder();
      } else {
        // Local-window truncation dots have no remote page to load; jump to the
        // oldest currently visible tick instead of presenting an inert button.
        final entry = _hoveredEntry ??
            (_visibleEntries.isNotEmpty ? _visibleEntries.first : null);
        if (entry != null) widget.onSelectEntry(entry);
      }
    } else {
      final entry = _hoveredEntry;
      if (entry != null) widget.onSelectEntry(entry);
    }
    // Touch pointers do not emit MouseRegion.onExit; schedule the same delayed
    // hide explicitly so a tap cannot leave the preview overlay stuck.
    if (!_isHovering) _schedulePreviewHide();
  }

  void _handleDragStart(DragStartDetails details) {
    _previewHideTimer?.cancel();
    _railHideTimer?.cancel();
    _scrubbing = true;
    _scrubThrottleTimer?.cancel();
    _scrubThrottleTimer = null;
    _pendingScrubEntry = null;
    widget.onEngageUserScrolledUp();
    _updatePointer(details.localPosition.dy, scrub: true);
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!_scrubbing) return;
    _updatePointer(details.localPosition.dy, scrub: true);
  }

  void _handleDragEnd(DragEndDetails _) => _finishScrub();

  void _finishScrub() => _endScrub(select: true);

  void _cancelScrub() => _endScrub(select: false);

  void _endScrub({required bool select}) {
    if (!_scrubbing) return;
    _scrubbing = false;
    _scrubThrottleTimer?.cancel();
    _scrubThrottleTimer = null;
    _pendingScrubEntry = null;
    final entry = _hoveredEntry;
    // A canceled drag must not jump/highlight a message the user never chose.
    if (select && entry != null) widget.onSelectEntry(entry);
    _hoveredOlderHint = false;
    if (!_isHovering) {
      _schedulePreviewHide();
      _scheduleRailHide();
    }
    // Re-enable active tracking only after the final selection is dispatched.
    if (mounted) _onPositionsChanged();
  }

  void _emitScrub(ChatNavEntry entry) {
    _pendingScrubEntry = entry;
    if (_scrubThrottleTimer != null) return;
    _flushScrub();
  }

  void _flushScrub() {
    final entry = _pendingScrubEntry;
    if (entry == null) return;
    _pendingScrubEntry = null;
    widget.onScrubEntry(entry);
    // Timer-based leading + trailing throttle: the first move jumps right away,
    // rapid moves are coalesced, and the latest move is emitted after 50ms.
    _scrubThrottleTimer = Timer(_scrubThrottle, () {
      _scrubThrottleTimer = null;
      if (mounted && _pendingScrubEntry != null) _flushScrub();
    });
  }

  void _schedulePreviewHide() {
    _previewHideTimer?.cancel();
    _previewHideTimer = Timer(_previewHideDelay, () {
      if (!mounted || _scrubbing || _isHovering) return;
      setState(() {
        _showPreview = false;
        _hoveredOlderHint = false;
        _hoveredIndex = null;
        _hoveredEntry = null;
      });
      // If reverse() was already dismissed, the status listener will not fire.
      if (_hoverController.status == AnimationStatus.dismissed) {
        _resetPointerState();
      }
    });
    // Keep the pointer index during the reverse animation; _onHoverStatusChanged
    // clears it only after the 150ms fisheye fade completes.
    _hoverController.reverse();
  }

  double _trackHeight(double viewportHeight) {
    final proposed = (viewportHeight - 88.0)
        .clamp(120.0, 720.0)
        .toDouble();
    return math.min(proposed, math.max(0.0, viewportHeight - 8.0));
  }
}

/// Custom painter for the low-interference rail and hover fisheye.
class ChatMinimapPainter extends CustomPainter {
  static const double _sigma = 1.6;

  final List<ChatNavEntry> entries;
  final int activeIndex;
  final double pointerIndex;
  final double hoverProgress;
  final double contentTop;
  final double pitch;
  final double trackHeight;
  final bool showOlderDots;
  final bool showNewerDots;
  final bool olderDotsHovered;
  final bool isDark;

  /// Left edge of every tick. Desktop insets this so the rail sits off the
  /// pane border; mobile keeps the ticks inside its narrower rail.
  final double tickOriginX;

  /// While set, the active tick uses its peak length even when the pointer
  /// is on a different tick. Mobile turns this on during a scrub.
  final bool emphasizeActive;

  const ChatMinimapPainter({
    required this.entries,
    required this.activeIndex,
    required this.pointerIndex,
    required this.hoverProgress,
    required this.contentTop,
    required this.pitch,
    required this.trackHeight,
    required this.showOlderDots,
    required this.showNewerDots,
    required this.olderDotsHovered,
    required this.isDark,
    this.tickOriginX = 2.0,
    this.emphasizeActive = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final isActive = i == activeIndex;
      final style = _styleFor(entry, isActive);
      final delta = pointerIndex < 0 ? 100.0 : i - pointerIndex;
      final weight = pointerIndex < 0
          ? 0.0
          : math.exp(-(delta * delta) / (2 * _sigma * _sigma));
      var effect = weight * hoverProgress.clamp(0.0, 1.0);
      if (emphasizeActive && isActive) {
        effect = math.max(effect, hoverProgress.clamp(0.0, 1.0));
      }
      final width = _lerp(style.width, style.peakWidth, effect);
      final height = _lerp(style.height, style.peakHeight, effect);
      final y = contentTop + (i + 0.5) * pitch;
      final color = _colorFor(entry, isActive, effect);
      final paint = Paint()..color = color;
      final radius = Radius.circular(height / 2);
      final x = tickOriginX;

      if (entry.kind == ChatNavEntryKind.collapsedReplies) {
        final segmentWidth = math.max(1.0, (width - 2.0) / 2);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y - height / 2, segmentWidth, height),
            radius,
          ),
          paint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              x + segmentWidth + 2,
              y - height / 2,
              segmentWidth,
              height,
            ),
            radius,
          ),
          paint,
        );
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y - height / 2, width, height),
            radius,
          ),
          paint,
        );
      }
    }

    final dotColor = (isDark
            ? AppColors.darkTextSecondary
            : AppColors.textSecondary)
        .withValues(alpha: 0.50);
    if (showOlderDots) {
      _drawDots(canvas, 4.0, dotColor, olderDotsHovered);
    }
    if (showNewerDots) {
      _drawDots(canvas, trackHeight - 4.0, dotColor, false);
    }
  }

  void _drawDots(Canvas canvas, double y, Color color, bool hovered) {
    final diameter = hovered ? 2.5 : 2.0;
    final paint = Paint()..color = color;
    for (var i = 0; i < 3; i++) {
      canvas.drawCircle(
        Offset(tickOriginX + i * 3.0, y),
        diameter / 2,
        paint,
      );
    }
  }

  _TickStyle _styleFor(ChatNavEntry entry, bool isActive) {
    // Resting ticks stay inside the 16px gutter (origin 0, longest width 8).
    // Hover peaks may extend through the track; the hit zone grows to cover
    // them only while the pointer is on the rail.
    if (isActive) {
      return const _TickStyle(
        width: 8,
        height: 3,
        peakWidth: 22,
        peakHeight: 3.5,
      );
    }
    if (entry.isStreaming) {
      return const _TickStyle(
        width: 8,
        height: 2.5,
        peakWidth: 20,
        peakHeight: 3,
      );
    }
    if (entry.kind == ChatNavEntryKind.collapsedReplies) {
      return const _TickStyle(
        width: 6,
        height: 2,
        peakWidth: 16,
        peakHeight: 3,
      );
    }
    if (entry.kind == ChatNavEntryKind.system) {
      return const _TickStyle(
        width: 4,
        height: 1.5,
        peakWidth: 12,
        peakHeight: 2,
      );
    }
    if (entry.isMyMessage) {
      return const _TickStyle(
        width: 8,
        height: 2.5,
        peakWidth: 20,
        peakHeight: 3,
      );
    }
    return const _TickStyle(
      width: 5,
      height: 2,
      peakWidth: 16,
      peakHeight: 3,
    );
  }

  Color _colorFor(ChatNavEntry entry, bool isActive, double effect) {
    final Color base;
    double alpha = 1.0;
    if (isActive) {
      base = AppColors.primary;
    } else if (entry.isStreaming) {
      base = AppColors.primaryLight;
    } else if (entry.kind == ChatNavEntryKind.collapsedReplies) {
      base = isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
      alpha = isDark ? 0.30 : 0.26;
    } else if (entry.kind == ChatNavEntryKind.system) {
      base =
          isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;
      alpha = 0.30;
    } else if (entry.isMyMessage) {
      base = isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
      alpha = isDark ? 0.42 : 0.36;
    } else {
      base = isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
      alpha = isDark ? 0.22 : 0.18;
    }
    final opacityScale = 0.82 + 0.18 * effect.clamp(0.0, 1.0);
    return base.withValues(alpha: alpha * opacityScale);
  }

  static double _lerp(double from, double to, double t) =>
      from + (to - from) * t.clamp(0.0, 1.0);

  @override
  bool shouldRepaint(covariant ChatMinimapPainter oldDelegate) {
    return !identical(oldDelegate.entries, entries) ||
        oldDelegate.activeIndex != activeIndex ||
        oldDelegate.pointerIndex != pointerIndex ||
        oldDelegate.hoverProgress != hoverProgress ||
        oldDelegate.contentTop != contentTop ||
        oldDelegate.pitch != pitch ||
        oldDelegate.trackHeight != trackHeight ||
        oldDelegate.showOlderDots != showOlderDots ||
        oldDelegate.showNewerDots != showNewerDots ||
        oldDelegate.olderDotsHovered != olderDotsHovered ||
        oldDelegate.isDark != isDark ||
        oldDelegate.tickOriginX != tickOriginX ||
        oldDelegate.emphasizeActive != emphasizeActive;
  }
}

class _TickStyle {
  final double width;
  final double height;
  final double peakWidth;
  final double peakHeight;

  const _TickStyle({
    required this.width,
    required this.height,
    required this.peakWidth,
    required this.peakHeight,
  });
}

class _PreviewLayoutDelegate extends SingleChildLayoutDelegate {
  final double targetY;

  const _PreviewLayoutDelegate({required this.targetY});

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Size getSize(BoxConstraints constraints) => constraints.biggest;

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    const left = 32.0;
    final maxTop = math.max(8.0, size.height - childSize.height - 8.0);
    final top = (targetY - childSize.height / 2)
        .clamp(8.0, maxTop)
        .toDouble();
    return Offset(left, top);
  }

  @override
  bool shouldRelayout(covariant _PreviewLayoutDelegate oldDelegate) =>
      oldDelegate.targetY != targetY;
}

/// Vertical drag recognizer for minimap scrubbing that ignores trackpad
/// pan-zoom gestures (two-finger scrolling).
///
/// Trackpad scrolling delivers [PointerPanZoomStartEvent] /
/// [PointerPanZoomUpdateEvent] whose pan delta represents content movement,
/// opposite to thumb scrubbing. Rejecting pan-zoom matches Flutter's
/// `Scrollbar` thumb recognizer and lets the message list behind the rail
/// handle trackpad scrolling in the same direction as over message bubbles.
class _MinimapVerticalDragGestureRecognizer
    extends VerticalDragGestureRecognizer {
  _MinimapVerticalDragGestureRecognizer({super.debugOwner});

  @override
  bool isPointerPanZoomAllowed(PointerPanZoomStartEvent event) => false;
}

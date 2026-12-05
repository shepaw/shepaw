import 'dart:math' as math;

import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../controllers/chat_message_window.dart';
import '../../l10n/app_localizations.dart';
import '../../models/message.dart';
import '../../services/group/group_task_status.dart';
import '../../services/messaging/chat_history_content.dart';
import '../../services/she_service.dart';
import '../../utils/message_utils.dart';
import '../../utils/session_utils.dart' show SessionUtils;
import 'pending_form_dock.dart'
    show
        isDockablePendingApproval,
        isStandaloneFormCard,
        pendingQuestionKind;

/// Minimum vertical distance between two minimap ticks.
const double chatNavMinPitch = 6.0;

/// Maximum pitch: short conversations stay gathered in the middle of the rail.
const double chatNavMaxPitch = 14.0;

/// Reading focus line in the reverse list's `ItemPosition` coordinates.
const double chatNavFocusLine = 0.70;

final Map<String, String> _chatNavDisplayContentCache = <String, String>{};
final Map<String, int> _chatNavDisplayCharCountCache = <String, int>{};

String _chatNavContentCacheKey(Message message, int metadataRevision) {
  final metadata = message.metadata;
  return '${message.id}|${message.content.length}'
      '|${message.content.hashCode}|$metadataRevision'
      '|${identityHashCode(metadata)}|${metadata?.length ?? -1}';
}

/// Bubble-visible body with task-status annotations removed for previews.
/// The body-cleaning pipeline itself is shared with MessageBubble.
String chatNavDisplayContent(
  Message message, {
  int metadataRevision = 0,
}) {
  final key = _chatNavContentCacheKey(message, metadataRevision);
  final cached = _chatNavDisplayContentCache.remove(key);
  if (cached != null) {
    // Re-insert at the tail for LRU eviction.
    _chatNavDisplayContentCache[key] = cached;
    return cached;
  }

  final result = GroupTaskStatusParser.strip(
    SessionUtils.visibleBubbleContent(message),
  );
  if (_chatNavDisplayContentCache.length >= 128) {
    _chatNavDisplayContentCache.remove(
      _chatNavDisplayContentCache.keys.first,
    );
  }
  _chatNavDisplayContentCache[key] = result;
  _putCharCountCache(key, result.length);
  return result;
}

/// Lightweight length-only lookup used while building the full nav index.
///
/// Storing only `int` lengths with a large LRU bound avoids both retaining
/// megabytes of cleaned bodies and FIFO cache thrashing in >256-message chats.
int chatNavDisplayCharCount(
  Message message, {
  int metadataRevision = 0,
}) {
  final key = _chatNavContentCacheKey(message, metadataRevision);
  final cachedLength = _chatNavDisplayCharCountCache.remove(key);
  if (cachedLength != null) {
    _chatNavDisplayCharCountCache[key] = cachedLength;
    return cachedLength;
  }
  final cachedBody = _chatNavDisplayContentCache[key];
  if (cachedBody != null) {
    _putCharCountCache(key, cachedBody.length);
    return cachedBody.length;
  }
  final length = GroupTaskStatusParser.strip(
    SessionUtils.visibleBubbleContent(message),
  ).length;
  _putCharCountCache(key, length);
  return length;
}

void _putCharCountCache(String key, int length) {
  if (_chatNavDisplayCharCountCache.length >= 4096) {
    _chatNavDisplayCharCountCache.remove(
      _chatNavDisplayCharCountCache.keys.first,
    );
  }
  _chatNavDisplayCharCountCache[key] = length;
}

/// Kind of a chat minimap tick.
enum ChatNavEntryKind {
  userText,
  agentText,
  imageGroup,
  file,
  audio,
  interactionCard,
  system,
  collapsedReplies,
}

/// One navigable tick in the chat minimap.
///
/// Entries are ordered chronologically (oldest first, visually top to bottom).
/// [displayReversedIndex] is the exact `ScrollablePositionedList` index for the
/// current list direction, including hidden `SizedBox.shrink()` rows; that is
/// the index the screen's `ItemScrollController` must receive.
class ChatNavEntry {
  final String messageId;
  final int displayReversedIndex;
  final int ordinal;
  final int totalVisibleCount;
  final int totalOrderedCount;
  final ChatNavEntryKind kind;
  final bool isMyMessage;
  final bool isStreaming;
  final bool isLongMessage;
  final int charCount;
  final String senderName;
  final int timestampMs;
  final int groupedCount;
  final Message sourceMessage;
  final String navIndexRevision;

  /// Every raw list index represented by this tick: hidden rows folded into a
  /// visible neighbor, and merged image tails folded into their group head.
  final List<int> coveredDisplayIndices;

  const ChatNavEntry({
    required this.messageId,
    required this.displayReversedIndex,
    required this.ordinal,
    required this.totalVisibleCount,
    required this.totalOrderedCount,
    required this.kind,
    required this.isMyMessage,
    required this.isStreaming,
    required this.isLongMessage,
    required this.charCount,
    required this.senderName,
    required this.timestampMs,
    required this.groupedCount,
    required this.sourceMessage,
    this.coveredDisplayIndices = const <int>[],
    this.navIndexRevision = '',
  });

  ChatNavEntry copyWith({
    String? messageId,
    int? displayReversedIndex,
    int? ordinal,
    int? totalVisibleCount,
    int? totalOrderedCount,
    ChatNavEntryKind? kind,
    bool? isMyMessage,
    bool? isStreaming,
    bool? isLongMessage,
    int? charCount,
    String? senderName,
    int? timestampMs,
    int? groupedCount,
    Message? sourceMessage,
    List<int>? coveredDisplayIndices,
    String? navIndexRevision,
  }) {
    return ChatNavEntry(
      messageId: messageId ?? this.messageId,
      displayReversedIndex:
          displayReversedIndex ?? this.displayReversedIndex,
      ordinal: ordinal ?? this.ordinal,
      totalVisibleCount: totalVisibleCount ?? this.totalVisibleCount,
      totalOrderedCount: totalOrderedCount ?? this.totalOrderedCount,
      kind: kind ?? this.kind,
      isMyMessage: isMyMessage ?? this.isMyMessage,
      isStreaming: isStreaming ?? this.isStreaming,
      isLongMessage: isLongMessage ?? this.isLongMessage,
      charCount: charCount ?? this.charCount,
      senderName: senderName ?? this.senderName,
      timestampMs: timestampMs ?? this.timestampMs,
      groupedCount: groupedCount ?? this.groupedCount,
      sourceMessage: sourceMessage ?? this.sourceMessage,
      coveredDisplayIndices:
          coveredDisplayIndices ?? this.coveredDisplayIndices,
      navIndexRevision: navIndexRevision ?? this.navIndexRevision,
    );
  }
}

/// Result of [buildChatImageGrouping].
///
/// This is the single source of truth for consecutive-image grouping. The chat
/// list uses the image/grid indexes, while the minimap uses group heads and
/// merged indexes to keep tick -> list-index mapping exact.
class ChatImageGrouping {
  final List<Message> allImageMessages;
  final Map<String, int> imageIndexMap;
  final Map<int, List<Message>> groupByStartIndex;
  final Set<int> mergedIndices;

  const ChatImageGrouping({
    required this.allImageMessages,
    required this.imageIndexMap,
    required this.groupByStartIndex,
    required this.mergedIndices,
  });
}

/// Pre-compute consecutive image groups from the same sender.
ChatImageGrouping buildChatImageGrouping(List<Message> messages) {
  final allImageMessages = <Message>[];
  final imageIndexMap = <String, int>{};
  for (final msg in messages) {
    if (msg.type == MessageType.image) {
      imageIndexMap[msg.id] = allImageMessages.length;
      allImageMessages.add(msg);
    }
  }

  final groupByStartIndex = <int, List<Message>>{};
  final mergedIndices = <int>{};
  var i = 0;
  while (i < messages.length) {
    final msg = messages[i];
    if (msg.type == MessageType.image) {
      final group = <Message>[msg];
      var j = i + 1;
      while (j < messages.length &&
          messages[j].type == MessageType.image &&
          messages[j].from.id == msg.from.id) {
        group.add(messages[j]);
        j++;
      }
      if (group.length > 1) {
        groupByStartIndex[i] = group;
        for (var k = i + 1; k < j; k++) {
          mergedIndices.add(k);
        }
      }
      i = j;
    } else {
      i++;
    }
  }

  return ChatImageGrouping(
    allImageMessages: List.unmodifiable(allImageMessages),
    imageIndexMap: Map.unmodifiable(imageIndexMap),
    groupByStartIndex: Map.unmodifiable(groupByStartIndex),
    mergedIndices: Set.unmodifiable(mergedIndices),
  );
}

/// Build one tick per visible chat row, using the exact same display order and
/// image merge rules as [ChatMessageList].
List<ChatNavEntry> buildChatNavEntries(
  List<Message> messages, {
  Set<String> streamingIds = const <String>{},
  bool reverse = true,
}) {
  final ordered = MessageUtils.orderForDisplay(
    messages,
    streamingIds: streamingIds,
  );
  return buildChatNavEntriesFromOrdered(
    ordered,
    buildChatImageGrouping(ordered),
    streamingIds: streamingIds,
    reverse: reverse,
  );
}

/// One display-order/index snapshot shared by the message list and minimap.
class ChatNavIndex {
  final String structuralKey;
  final List<Message> orderedMessages;
  final ChatImageGrouping imageGrouping;
  final List<ChatNavEntry> entries;

  /// Precomputed O(1) lookup from raw `ScrollablePositionedList` index to its
  /// owning index in [entries], avoiding per-scroll-frame map allocations.
  final Map<int, int> entryIndexByRawDisplayIndex;

  const ChatNavIndex({
    required this.structuralKey,
    required this.orderedMessages,
    required this.imageGrouping,
    required this.entries,
    this.entryIndexByRawDisplayIndex = const <int, int>{},
  });
}

/// Build the raw list index -> [entries] index lookup table once per revision.
Map<int, int> buildEntryIndexByRawDisplayIndex(List<ChatNavEntry> entries) {
  final map = <int, int>{};
  for (var entryIndex = 0; entryIndex < entries.length; entryIndex++) {
    for (final rawIndex in entries[entryIndex].coveredDisplayIndices) {
      map.putIfAbsent(rawIndex, () => entryIndex);
    }
  }
  return Map<int, int>.unmodifiable(map);
}

/// Structural cache shared by [ChatMessageList] and [ChatMessageMinimap].
///
/// The outer builder passes the resulting [ChatNavIndex] to both widgets, so
/// the structure is computed once per content notification. Display order is
/// delegated to the existing [DisplayOrderMemo]; in-place metadata changes are
/// tracked by the controller's content revision, not by a second field-level
/// cache or a large serialized key.
class ChatNavIndexMemo {
  static int _nextVersion = 0;

  final DisplayOrderMemo _displayOrderMemo = DisplayOrderMemo();
  ChatNavIndex? _cached;
  List<Message>? _sourceMessages;
  List<String> _streamingIds = const <String>[];
  String? _channelId;
  bool _reverse = true;
  int _metadataRevision = -1;

  ChatNavIndex apply({
    required List<Message> messages,
    required Set<String> streamingIds,
    required int metadataRevision,
    required String? channelId,
    bool reverse = true,
  }) {
    final ids = streamingIds.toList()..sort();
    final cached = _cached;
    if (cached != null &&
        metadataRevision == _metadataRevision &&
        identical(_sourceMessages, messages) &&
        channelId == _channelId &&
        reverse == _reverse &&
        _sameIds(ids)) {
      return cached;
    }

    final ordered = _displayOrderMemo.apply(
      messages,
      streamingIds: streamingIds,
    );
    final imageGrouping = buildChatImageGrouping(ordered);
    final revision = '${++_nextVersion}';
    final entries = buildChatNavEntriesFromOrdered(
      ordered,
      imageGrouping,
      streamingIds: streamingIds,
      reverse: reverse,
      metadataRevision: metadataRevision,
      navIndexRevision: revision,
    );
    final result = ChatNavIndex(
      // Static counter avoids collisions if a parent replaces the memo instance.
      structuralKey: revision,
      orderedMessages: ordered,
      imageGrouping: imageGrouping,
      entries: entries,
      entryIndexByRawDisplayIndex: buildEntryIndexByRawDisplayIndex(entries),
    );
    _cached = result;
    _sourceMessages = messages;
    _streamingIds = ids;
    _channelId = channelId;
    _reverse = reverse;
    _metadataRevision = metadataRevision;
    return result;
  }

  bool _sameIds(List<String> ids) {
    if (ids.length != _streamingIds.length) return false;
    for (var i = 0; i < ids.length; i++) {
      if (ids[i] != _streamingIds[i]) return false;
    }
    return true;
  }
}

/// Build ticks from a precomputed display order and image grouping.
///
/// Hidden rows still occupy an index in `ScrollablePositionedList`; they are not
/// omitted from [ChatNavEntry.displayReversedIndex] calculations. Their raw
/// indexes are assigned to the nearest visible neighbor for active tracking.
List<ChatNavEntry> buildChatNavEntriesFromOrdered(
  List<Message> ordered,
  ChatImageGrouping grouping, {
  Set<String> streamingIds = const <String>{},
  bool reverse = true,
  int metadataRevision = 0,
  String navIndexRevision = '',
}) {
  final totalOrderedCount = ordered.length;
  final entries = <ChatNavEntry>[];
  final pendingCoveredIndices = <int>[];

  for (var chronoIndex = 0;
      chronoIndex < totalOrderedCount;
      chronoIndex++) {
    final message = ordered[chronoIndex];
    final displayIndex = reverse
        ? totalOrderedCount - 1 - chronoIndex
        : chronoIndex;

    if (!ChatHistoryContent.shouldDisplayInChat(message)) {
      pendingCoveredIndices.add(displayIndex);
      continue;
    }
    // The group head already owns all of these raw list indexes.
    if (grouping.mergedIndices.contains(chronoIndex)) continue;

    final imageGroup = grouping.groupByStartIndex[chronoIndex];
    final covered = <int>[displayIndex, ...pendingCoveredIndices];
    pendingCoveredIndices.clear();
    if (imageGroup != null && imageGroup.length > 1) {
      for (var offset = 1; offset < imageGroup.length; offset++) {
        final mergedChronoIndex = chronoIndex + offset;
        final mergedDisplayIndex = reverse
            ? totalOrderedCount - 1 - mergedChronoIndex
            : mergedChronoIndex;
        covered.add(mergedDisplayIndex);
      }
    }

    final isMyMessage = message.from.type == 'user' &&
        message.from.id != SheService.sheId;
    final isSystem = message.isSystemMessage ||
        message.type == MessageType.system ||
        message.type == MessageType.permissionAudit;
    final hasInteraction = pendingQuestionKind(message) != null ||
        isStandaloneFormCard(message) ||
        isDockablePendingApproval(message);
    final charCount = message.type == MessageType.text
        ? chatNavDisplayCharCount(
            message,
            metadataRevision: metadataRevision,
          )
        : message.content.length;

    final kind = isSystem
        ? ChatNavEntryKind.system
        : imageGroup != null && imageGroup.length > 1
            ? ChatNavEntryKind.imageGroup
            : switch (message.type) {
                MessageType.image => ChatNavEntryKind.imageGroup,
                MessageType.file => ChatNavEntryKind.file,
                MessageType.audio => ChatNavEntryKind.audio,
                MessageType.text => hasInteraction
                    ? ChatNavEntryKind.interactionCard
                    : isMyMessage
                        ? ChatNavEntryKind.userText
                        : ChatNavEntryKind.agentText,
                MessageType.system => ChatNavEntryKind.system,
                MessageType.permissionAudit => ChatNavEntryKind.system,
              };

    entries.add(ChatNavEntry(
      messageId: message.id,
      displayReversedIndex: displayIndex,
      ordinal: entries.length + 1,
      totalVisibleCount: 0, // filled in after the full pass
      totalOrderedCount: totalOrderedCount,
      kind: kind,
      isMyMessage: isMyMessage,
      isStreaming: streamingIds.contains(message.id),
      isLongMessage: charCount >= ChatMessageWindow.longContentChars,
      charCount: charCount,
      senderName: message.from.name,
      timestampMs: message.timestampMs,
      groupedCount: imageGroup?.length ?? 1,
      sourceMessage: message,
      coveredDisplayIndices: List.unmodifiable(covered),
      navIndexRevision: navIndexRevision,
    ));
  }

  final totalVisibleCount = entries.length;
  if (totalVisibleCount == 0) return const <ChatNavEntry>[];

  final result = <ChatNavEntry>[
    for (final entry in entries)
      entry.copyWith(totalVisibleCount: totalVisibleCount),
  ];

  // Hidden rows after the last visible bubble map to the last tick.
  if (pendingCoveredIndices.isNotEmpty) {
    final last = result.last;
    result[result.length - 1] = last.copyWith(
      coveredDisplayIndices: List.unmodifiable(<int>[
        ...last.coveredDisplayIndices,
        ...pendingCoveredIndices,
      ]),
    );
  }
  return result;
}

/// Maximum ticks that can fit a rail of [trackHeight] logical pixels.
int chatNavMaxSlots(double trackHeight) =>
    math.max(1, (trackHeight / chatNavMinPitch).floor());

/// Step distance for [count] ticks. Short conversations stay centered.
double chatNavPitch(double trackHeight, int count) {
  if (count <= 0) return chatNavMinPitch;
  return (trackHeight / count)
      .clamp(chatNavMinPitch, chatNavMaxPitch)
      .toDouble();
}

/// Positive relative scroll offset needed to bring a tall reverse-list
/// bubble's opening (its trailing/top edge) to [targetTrailingEdge].
///
/// `itemTrailingEdge` is measured in viewport heights from the visual bottom.
/// A value above 1 means the opening is still above the viewport; scrolling
/// toward older messages by this many pixels lowers it back into view.
double chatNavOpeningScrollDelta(
  ItemPosition position,
  double viewportHeight, {
  double targetTrailingEdge = 0.92,
}) {
  if (viewportHeight <= 0) return 0;
  return math.max(
    0.0,
    (position.itemTrailingEdge - targetTrailingEdge) * viewportHeight,
  );
}

/// Density-compressed view of the minimap.
class ChatNavCompressionResult {
  final List<ChatNavEntry> entries;
  final int activeIndex;

  /// Older entries are hidden above the local window (top `···`).
  final bool hasOlderTruncation;

  /// Newer entries are hidden below the local window (bottom `···`).
  final bool hasNewerTruncation;

  /// Offset of the local window in the fully compressed list.
  final int windowStart;

  const ChatNavCompressionResult({
    required this.entries,
    required this.activeIndex,
    this.hasOlderTruncation = false,
    this.hasNewerTruncation = false,
    this.windowStart = 0,
  });
}

/// Three-stage density policy: 1:1, turn-anchor compression, then an active
/// centered local window as a final guard.
ChatNavCompressionResult compressNavEntries(
  List<ChatNavEntry> entries, {
  required int maxSlots,
  int activeIndex = -1,
}) {
  final slots = math.max(1, maxSlots);
  final normalizedActive = activeIndex.clamp(-1, entries.length - 1).toInt();
  if (entries.length <= slots) {
    return ChatNavCompressionResult(
      entries: entries,
      activeIndex: normalizedActive < 0 ? entries.length - 1 : normalizedActive,
    );
  }

  bool isAnchor(int index, ChatNavEntry entry) {
    return index == 0 ||
        index == entries.length - 1 ||
        index == normalizedActive ||
        entry.isMyMessage ||
        entry.isStreaming ||
        entry.isLongMessage ||
        entry.kind == ChatNavEntryKind.interactionCard;
  }

  final compressed = <ChatNavEntry>[];
  final pending = <ChatNavEntry>[];

  void flushPending() {
    if (pending.isEmpty) return;
    if (pending.length == 1) {
      compressed.add(pending.first);
    } else {
      compressed.add(_collapseRun(pending));
    }
    pending.clear();
  }

  for (var i = 0; i < entries.length; i++) {
    final entry = entries[i];
    if (isAnchor(i, entry)) {
      flushPending();
      compressed.add(entry);
    } else {
      pending.add(entry);
    }
  }
  flushPending();

  final activeId = normalizedActive >= 0
      ? entries[normalizedActive].messageId
      : null;
  var compressedActive =
      compressed.indexWhere((entry) => entry.messageId == activeId);
  if (compressedActive < 0) compressedActive = compressed.length - 1;

  if (compressed.length <= slots) {
    return ChatNavCompressionResult(
      entries: compressed,
      activeIndex: compressedActive,
    );
  }

  final start = (compressedActive - slots ~/ 2)
      .clamp(0, compressed.length - slots)
      .toInt();
  final end = start + slots;
  return ChatNavCompressionResult(
    entries: compressed.sublist(start, end),
    activeIndex: (compressedActive - start).clamp(0, slots - 1).toInt(),
    hasOlderTruncation: start > 0,
    hasNewerTruncation: end < compressed.length,
    windowStart: start,
  );
}

ChatNavEntry _collapseRun(List<ChatNavEntry> run) {
  final first = run.first;
  final covered = <int>[];
  for (final entry in run) {
    covered.addAll(entry.coveredDisplayIndices);
  }
  return first.copyWith(
    kind: ChatNavEntryKind.collapsedReplies,
    isMyMessage: false,
    isStreaming: false,
    isLongMessage: false,
    charCount: 0,
    senderName: '',
    groupedCount: run.length,
    coveredDisplayIndices: List.unmodifiable(covered),
  );
}

/// Resolve the tick covering the reading focus line.
///
/// A tall bubble that spans several screens keeps covering the focus line, so
/// the active tick does not flicker while scrolling through that one message.
/// Hidden / merged raw list indexes are mapped through
/// [ChatNavEntry.coveredDisplayIndices].
int resolveActiveNavIndex(
  Iterable<ItemPosition> positions,
  List<ChatNavEntry> entries, {
  bool isAtBottom = false,
  bool reverse = true,
  Map<int, int>? entryIndexByRawDisplayIndex,
}) {
  if (entries.isEmpty) return -1;
  if (isAtBottom) return entries.length - 1;

  final focusLine = reverse ? chatNavFocusLine : 1.0 - chatNavFocusLine;

  ItemPosition? covering;
  ItemPosition? nearest;
  var nearestDistance = double.infinity;
  for (final position in positions) {
    if (position.itemLeadingEdge <= focusLine &&
        position.itemTrailingEdge >= focusLine) {
      covering = position;
      break;
    }
    final distance = position.itemLeadingEdge > focusLine
        ? position.itemLeadingEdge - focusLine
        : focusLine - position.itemTrailingEdge;
    if (distance < nearestDistance) {
      nearestDistance = distance;
      nearest = position;
    }
  }

  final target = covering ?? nearest;
  if (target == null) return -1;
  final exact =
      entryIndexByRawDisplayIndex != null &&
              entryIndexByRawDisplayIndex.isNotEmpty
          ? entryIndexByRawDisplayIndex[target.index]
          : _findCoveringEntryIndex(entries, target.index);
  if (exact != null) return exact;
  return _nearestEntryIndex(entries, target.index);
}

int? _findCoveringEntryIndex(List<ChatNavEntry> entries, int rawDisplayIndex) {
  for (var entryIndex = 0; entryIndex < entries.length; entryIndex++) {
    if (entries[entryIndex].coveredDisplayIndices.contains(rawDisplayIndex)) {
      return entryIndex;
    }
  }
  return null;
}

int _nearestEntryIndex(List<ChatNavEntry> entries, int displayIndex) {
  var bestIndex = 0;
  var bestDistance =
      (entries.first.displayReversedIndex - displayIndex).abs();
  for (var i = 1; i < entries.length; i++) {
    final distance =
        (entries[i].displayReversedIndex - displayIndex).abs();
    // On a tie, keep the older (visually higher) entry.
    if (distance < bestDistance) {
      bestIndex = i;
      bestDistance = distance;
    }
  }
  return bestIndex;
}

/// Strip common Markdown syntax and keep a compact first paragraph for the
/// hover preview. This runs only for one hovered message at a time.
String extractMessagePreview(
  Message message, {
  required AppLocalizations l10n,
  int imageCount = 1,
  int maxLength = 240,
  int metadataRevision = 0,
}) {
  if (pendingQuestionKind(message) != null ||
      isStandaloneFormCard(message)) {
    return l10n.chat_minimapWaitingAnswer;
  }
  if (isDockablePendingApproval(message)) {
    return l10n.chat_minimapWaitingConfirmation;
  }

  switch (message.type) {
    case MessageType.image:
      return imageCount > 1
          ? l10n.chat_minimapImageCount(imageCount.toString())
          : l10n.chat_minimapImage;
    case MessageType.file:
      return l10n.chat_minimapFile(_fileNameOf(message, l10n));
    case MessageType.audio:
      return l10n.chat_minimapVoice;
    case MessageType.permissionAudit:
      return l10n.chat_minimapPermissionRecord;
    case MessageType.system:
    case MessageType.text:
      final cleaned = cleanChatNavPreviewText(
        chatNavDisplayContent(
          message,
          metadataRevision: metadataRevision,
        ),
        maxLength: maxLength,
      );
      if (cleaned.isNotEmpty) return cleaned;
      return message.isSystemMessage || message.type == MessageType.system
          ? l10n.chat_minimapSystemMessage
          : '…';
  }
}

String cleanChatNavPreviewText(String content, {int maxLength = 240}) {
  var text = GroupTaskStatusParser.strip(content)
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
  // Fenced code blocks are syntax/content noise for a two-line preview: drop
  // the whole block, not just its ``` markers. A dangling fence still loses
  // only its marker line.
  text = text.replaceAll(
    RegExp(r'^[ \t]*```[\s\S]*?^[ \t]*```[ \t]*$', multiLine: true),
    '\n',
  );
  text = text.replaceAll(RegExp(r'^[ \t]*```.*$', multiLine: true), '\n');
  text = text.replaceAllMapped(
    RegExp(r'!\[([^\]]*)\]\([^)]*\)'),
    (match) => match.group(1) ?? '',
  );
  text = text.replaceAllMapped(
    RegExp(r'\[([^\]]+)\]\([^)]*\)'),
    (match) => match.group(1) ?? '',
  );
  text = text
      .replaceAll(RegExp(r'^\s{0,3}#{1,6}\s*', multiLine: true), '')
      .replaceAll(RegExp(r'^\s{0,3}>\s?', multiLine: true), '')
      .replaceAll(
        RegExp(r'^\s{0,3}(?:[-*+]\s+|\d+\.\s+)', multiLine: true),
        '',
      )
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll(RegExp(r'[*_~`]'), '');

  final paragraphs = text.split(RegExp(r'\n\s*\n'));
  final paragraph = paragraphs.firstWhere(
    (candidate) => candidate.trim().isNotEmpty,
    orElse: () => text,
  );
  final collapsed = paragraph.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (collapsed.length <= maxLength) return collapsed;
  var end = maxLength;
  // Dart strings are UTF-16: never cut between a high and low surrogate.
  if (end > 0 && end < collapsed.length) {
    final last = collapsed.codeUnitAt(end - 1);
    if (last >= 0xD800 && last <= 0xDBFF) end--;
  }
  return '${collapsed.substring(0, end)}…';
}

String _fileNameOf(Message message, AppLocalizations l10n) {
  final metadata = message.metadata;
  final candidate =
      metadata?['name'] ?? metadata?['file_name'] ?? metadata?['fileName'];
  if (candidate is String && candidate.trim().isNotEmpty) {
    return candidate.trim();
  }
  var content = message.content.trim();
  if (content.isEmpty) return l10n.chat_file;
  final query = content.indexOf('?');
  if (query > 0) content = content.substring(0, query);
  final parts = content.replaceAll('\\', '/').split('/');
  for (final part in parts.reversed) {
    if (part.trim().isNotEmpty) return part.trim();
  }
  return l10n.chat_file;
}

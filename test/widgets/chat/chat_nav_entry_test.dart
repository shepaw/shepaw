import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/utils/message_utils.dart';
import 'package:shepaw/widgets/chat/chat_nav_entry.dart';

final DateTime _baseTime = DateTime.fromMillisecondsSinceEpoch(1700000000000);

Message _message(
  String id, {
  String senderId = 'agent-1',
  String senderName = '小助手',
  String senderType = 'agent',
  MessageType type = MessageType.text,
  String content = '正文',
  int minute = 0,
  String? replyToId,
  Map<String, dynamic>? metadata,
}) {
  return Message.simple(
    id: id,
    channelId: 'channel-1',
    senderId: senderId,
    senderName: senderName,
    senderType: senderType,
    content: content,
    timestamp: _baseTime.add(Duration(minutes: minute)),
    type: type,
    replyToId: replyToId,
    metadata: metadata,
  );
}

ChatNavEntry _navEntry(
  int index, {
  bool isMyMessage = false,
  bool isStreaming = false,
  bool isLongMessage = false,
  ChatNavEntryKind kind = ChatNavEntryKind.agentText,
  int total = 200,
}) {
  return ChatNavEntry(
    messageId: 'm$index',
    displayReversedIndex: total - 1 - index,
    ordinal: index + 1,
    totalVisibleCount: total,
    totalOrderedCount: total,
    kind: isMyMessage ? ChatNavEntryKind.userText : kind,
    isMyMessage: isMyMessage,
    isStreaming: isStreaming,
    isLongMessage: isLongMessage,
    charCount: isLongMessage ? 3000 : 12,
    senderName: isMyMessage ? '我' : '小助手',
    timestampMs: _baseTime.millisecondsSinceEpoch + index,
    groupedCount: 1,
    sourceMessage: _message(
      'm$index',
      senderType: isMyMessage ? 'user' : 'agent',
      minute: index,
    ),
    coveredDisplayIndices: <int>[total - 1 - index],
  );
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('zh'));

  group('ChatNavIndexMemo', () {
    test('同一列表与内容 revision 复用共享快照', () {
      final messages = <Message>[
        _message('u1', senderId: 'local-user', senderType: 'user',
            content: '提问', minute: 0),
        _message('i1', type: MessageType.image, minute: 1),
        _message('i2', type: MessageType.image, minute: 2),
      ];
      final memo = ChatNavIndexMemo();
      ChatNavIndex apply(int revision) => memo.apply(
            messages: messages,
            streamingIds: const <String>{},
            metadataRevision: revision,
            channelId: 'channel-1',
          );

      final first = apply(0);
      final cached = apply(0);
      expect(identical(first, cached), isTrue);
      expect(first.orderedMessages.length, 3);
      expect(first.imageGrouping.groupByStartIndex[1]?.length, 2);
      expect(first.entries.map((e) => e.messageId), <String>['u1', 'i1']);

      final refreshed = apply(1);
      expect(identical(refreshed, first), isFalse);
    });

    test('内容 revision、列表实例、频道、流式 id 与方向变化都触发重建', () {
      final base = _message('m1', content: '正文甲');
      bool rebuilds({
        Message? candidate,
        List<Message>? replacement,
        int revision = 0,
        Set<String> streamingIds = const <String>{},
        String channelId = 'channel-1',
        bool reverse = true,
      }) {
        final memo = ChatNavIndexMemo();
        final first = memo.apply(
          messages: <Message>[base],
          streamingIds: const <String>{},
          metadataRevision: 0,
          channelId: 'channel-1',
        );
        final second = memo.apply(
          messages: replacement ?? <Message>[candidate ?? base],
          streamingIds: streamingIds,
          metadataRevision: revision,
          channelId: channelId,
          reverse: reverse,
        );
        return !identical(first, second);
      }

      expect(rebuilds(revision: 1), isTrue);
      expect(rebuilds(replacement: <Message>[base]), isTrue);
      expect(
        rebuilds(
          candidate: _message('m1', content: '正文乙'),
          revision: 1,
        ),
        isTrue,
      );
      expect(
        rebuilds(
          candidate: _message('m1', content: '正文甲', senderName: '新名字'),
          revision: 1,
        ),
        isTrue,
      );
      expect(
        rebuilds(
          candidate: _message(
            'm1',
            content: '正文甲',
            metadata: const {'ui_hidden': true},
          ),
          revision: 1,
        ),
        isTrue,
      );
      expect(rebuilds(streamingIds: const <String>{'m1'}), isTrue);
      expect(rebuilds(channelId: 'channel-2'), isTrue);
      expect(rebuilds(reverse: false), isTrue);

      // Large / non-JSON metadata does not require serialization in the cache.
      final opaque = _message(
        'm1',
        content: '正文甲',
        metadata: <String, dynamic>{'blob': Object()},
      );
      expect(
        () => rebuilds(candidate: opaque, revision: 1),
        returnsNormally,
      );
    });
  });

  group('chatNavDisplayContent', () {
    test('隐式提示块不计入长消息，也不泄漏到预览', () {
      final hiddenBody = 'x' * 2600;
      final message = _message(
        'hidden-long',
        content: '[implicit]\n$hiddenBody\n[/implicit]\n\n可见正文',
      );
      final entries = buildChatNavEntries(<Message>[message]);

      expect(entries.single.isLongMessage, isFalse);
      expect(entries.single.charCount, lessThan(20));
      expect(extractMessagePreview(message, l10n: l10n), '可见正文');
    });

    test('[implicit] 提示块不出现在预览', () {
      final message = _message(
        'implicit',
        content: '[implicit]\n内部提示\n[/implicit]\n\n可见摘要',
      );
      expect(extractMessagePreview(message, l10n: l10n), '可见摘要');
    });
  });

  group('buildChatNavEntries', () {
    test('隐藏行和内部 artifact 被过滤；连续三图合并且索引对齐列表', () {
      final messages = <Message>[
        _message('user', senderId: 'local-user', senderType: 'user',
            senderName: '我', content: '提问', minute: 0),
        _message('hidden', content: '隐藏行', minute: 1,
            metadata: const {'ui_hidden': true}),
        _message('internal', content: '<command-name>/model</command-name>',
            minute: 2),
        _message('image1', type: MessageType.image, content: 'img1',
            minute: 3),
        _message('image2', type: MessageType.image, content: 'img2',
            minute: 4),
        _message('image3', type: MessageType.image, content: 'img3',
            minute: 5),
        _message('reply', content: '回复', minute: 6),
        _message('system', senderId: 'system', senderType: 'system',
            senderName: '系统', type: MessageType.system, minute: 7),
      ];

      final entries = buildChatNavEntries(messages);

      expect(entries.map((e) => e.messageId), <String>[
        'user',
        'image1',
        'reply',
        'system',
      ]);
      expect(entries.first.totalOrderedCount, messages.length);
      expect(entries.first.totalVisibleCount, 4);
      expect(entries.map((e) => e.ordinal), <int>[1, 2, 3, 4]);

      final imageGroup = entries[1];
      expect(imageGroup.kind, ChatNavEntryKind.imageGroup);
      expect(imageGroup.groupedCount, 3);
      expect(imageGroup.displayReversedIndex,
          MessageUtils.displayIndexOf(messages, 'image1'));
      // The raw list still renders the hidden/internal rows and the two merged
      // image tails as separate indexes; active tracking must map them here.
      expect(
        imageGroup.coveredDisplayIndices,
        containsAll(<int>[6, 5, 3, 2]),
      );
      expect(entries.last.kind, ChatNavEntryKind.system);
    });

    test('因果重排与流式置底后，刻度下标等于 displayIndexOf', () {
      final question = _message(
        'question',
        senderId: 'local-user',
        senderType: 'user',
        content: '先有提问',
        minute: 20,
      );
      final answer = _message(
        'answer',
        content: '后到但时间戳倒挂',
        minute: 10,
        replyToId: 'question',
      );
      // Sorted by raw timestamp, the reply would incorrectly come first.
      final messages = <Message>[answer, question];
      const streamingIds = <String>{'answer'};

      final entries = buildChatNavEntries(
        messages,
        streamingIds: streamingIds,
      );

      expect(entries.map((e) => e.messageId), <String>['question', 'answer']);
      for (final entry in entries) {
        expect(
          entry.displayReversedIndex,
          MessageUtils.displayIndexOf(
            messages,
            entry.messageId,
            streamingIds: streamingIds,
          ),
        );
      }
      expect(entries.last.isStreaming, isTrue);
      expect(entries.last.displayReversedIndex, 0);
    });
  });

  group('resolveActiveNavIndex', () {
    test('短消息命中 0.70 阅读线；长气泡跨多屏保持稳定', () {
      final entries = <ChatNavEntry>[
        for (var i = 0; i < 4; i++)
          _navEntry(i, total: 4, isMyMessage: i.isEven),
      ];

      final short = resolveActiveNavIndex(
        <ItemPosition>[
          const ItemPosition(
            index: 1,
            itemLeadingEdge: 0.5,
            itemTrailingEdge: 0.9,
          ),
          const ItemPosition(
            index: 0,
            itemLeadingEdge: 0.1,
            itemTrailingEdge: 0.45,
          ),
        ],
        entries,
      );
      expect(short, 2); // displayReversedIndex 1, third chronological entry

      final longBubble = resolveActiveNavIndex(
        <ItemPosition>[
          const ItemPosition(
            index: 2,
            itemLeadingEdge: -0.8,
            itemTrailingEdge: 1.6,
          ),
        ],
        entries,
      );
      expect(longBubble, 1); // displayReversedIndex 2
    });

    test('合并图片的尾部下标回落到组首；底部锁定最新消息', () {
      final entries = buildChatNavEntries(<Message>[
        _message('user', senderId: 'local-user', senderType: 'user',
            minute: 0),
        _message('i1', type: MessageType.image, minute: 1),
        _message('i2', type: MessageType.image, minute: 2),
        _message('i3', type: MessageType.image, minute: 3),
        _message('latest', minute: 4),
      ]);
      final groupIndex = entries.indexWhere(
        (entry) => entry.kind == ChatNavEntryKind.imageGroup,
      );
      expect(groupIndex, 1);

      final tailIndex = resolveActiveNavIndex(
        <ItemPosition>[
          const ItemPosition(
            index: 1,
            itemLeadingEdge: 0.62,
            itemTrailingEdge: 0.76,
          ),
        ],
        entries,
      );
      expect(tailIndex, groupIndex);
      expect(
        resolveActiveNavIndex(
          const <ItemPosition>[],
          entries,
          isAtBottom: true,
        ),
        entries.length - 1,
      );
    });
  });

  group('compressNavEntries', () {
    test('条目少时 1:1 展示，不复制列表', () {
      final entries = List<ChatNavEntry>.generate(10, _navEntry);
      final result = compressNavEntries(
        entries,
        maxSlots: 80,
        activeIndex: 4,
      );
      expect(identical(result.entries, entries), isTrue);
      expect(result.activeIndex, 4);
      expect(result.hasOlderTruncation, isFalse);
      expect(result.hasNewerTruncation, isFalse);
    });

    test('200 条时保留用户/Active/流式/超长锚点并折叠连续短回复', () {
      final entries = <ChatNavEntry>[
        for (var i = 0; i < 200; i++)
          _navEntry(
            i,
            isMyMessage: i % 20 == 0,
            isStreaming: i == 101,
            isLongMessage: i == 151,
          ),
      ];
      final result = compressNavEntries(
        entries,
        maxSlots: 80,
        activeIndex: 90,
      );
      final ids = result.entries.map((e) => e.messageId).toSet();

      for (var i = 0; i < 200; i += 20) {
        expect(ids, contains('m$i'));
      }
      expect(ids, containsAll(<String>['m90', 'm101', 'm151', 'm199']));
      expect(
        result.entries
            .where((e) => e.kind == ChatNavEntryKind.collapsedReplies),
        isNotEmpty,
      );
      expect(
        result.entries
            .any((e) => e.kind == ChatNavEntryKind.collapsedReplies &&
                e.groupedCount > 1),
        isTrue,
      );
      expect(result.entries.length, lessThanOrEqualTo(80));
      expect(result.hasOlderTruncation, isFalse);
      expect(result.hasNewerTruncation, isFalse);
    });

    test('压缩后仍超槽位时围绕 Active 滑动窗口并标记两端截断', () {
      final entries = <ChatNavEntry>[
        for (var i = 0; i < 200; i++)
          _navEntry(i, isMyMessage: i.isEven),
      ];
      final result = compressNavEntries(
        entries,
        maxSlots: 80,
        activeIndex: 100,
      );

      expect(result.entries.length, 80);
      expect(result.activeIndex, 40);
      expect(result.hasOlderTruncation, isTrue);
      expect(result.hasNewerTruncation, isTrue);
      expect(result.windowStart, 60);
      expect(result.entries.first.messageId, 'm60');
      expect(result.entries.last.messageId, 'm139');
    });
  });

  group('chatNavOpeningScrollDelta', () {
    test('超长气泡按顶部超出量计算正向相对滚动', () {
      const tall = ItemPosition(
        index: 0,
        itemLeadingEdge: -0.8,
        itemTrailingEdge: 2.5,
      );
      expect(chatNavOpeningScrollDelta(tall, 400), closeTo(632, 0.001));

      const openingVisible = ItemPosition(
        index: 0,
        itemLeadingEdge: -0.1,
        itemTrailingEdge: 0.9,
      );
      expect(chatNavOpeningScrollDelta(openingVisible, 400), 0);
      expect(chatNavOpeningScrollDelta(tall, 0), 0);
    });
  });

  group('extractMessagePreview', () {
    test('Markdown 围栏、标题、链接与强调语法被去噪，首段可截断', () {
      final cleaned = cleanChatNavPreviewText(
        '# 标题\n\n[链接](https://example.com) 与 **加粗**\n\n'
        '```dart\nconst x = 1;\n```',
      );
      expect(cleaned, '标题');
      expect(cleanChatNavPreviewText('[文档](https://example.com/a) **重点**'),
          '文档 重点');
      expect(cleanChatNavPreviewText('```js\ncode\n```\n\n正文'), '正文');

      final truncated = cleanChatNavPreviewText('x' * 300, maxLength: 40);
      expect(truncated.length, 41);
      expect(truncated.endsWith('…'), isTrue);

      // An odd UTF-16 boundary must not split an emoji surrogate pair.
      final emoji = cleanChatNavPreviewText('😀' * 130, maxLength: 241);
      final lastPreviewUnit = emoji.codeUnitAt(emoji.length - 2);
      expect(lastPreviewUnit, greaterThanOrEqualTo(0xDC00));
      expect(lastPreviewUnit, lessThanOrEqualTo(0xDFFF));
    });

    test('图片/文件/语音/权限记录与待处理卡片返回预期文案', () {
      expect(
        extractMessagePreview(
          _message('image', type: MessageType.image),
          l10n: l10n,
          imageCount: 3,
        ),
        '[图片 ×3]',
      );
      expect(
        extractMessagePreview(
          _message(
            'file',
            type: MessageType.file,
            metadata: const {'name': 'report.pdf'},
          ),
          l10n: l10n,
        ),
        '[文件] report.pdf',
      );
      expect(
        extractMessagePreview(
          _message('audio', type: MessageType.audio),
          l10n: l10n,
        ),
        '[语音]',
      );
      expect(
        extractMessagePreview(
          _message('audit', type: MessageType.permissionAudit),
          l10n: l10n,
        ),
        '[权限记录]',
      );
      expect(
        extractMessagePreview(
          _message(
            'form',
            metadata: const {
              'form': {'peer_form': <String, dynamic>{}},
            },
          ),
          l10n: l10n,
        ),
        '[等待回答]',
      );
      expect(
        extractMessagePreview(
          _message(
            'approval',
            metadata: const {
              'action_confirmation': {
                'actions': [
                  {'id': 'allow'},
                ],
              },
            },
          ),
          l10n: l10n,
        ),
        '[等待确认]',
      );
    });
  });

  group('性能索引与长度缓存', () {
    test('ChatNavIndex 预建 raw->entry 映射与无表回退结果一致', () {
      final messages = <Message>[
        _message('u1', minute: 0, senderType: 'user', senderId: 'u'),
        _message('img1', minute: 1, type: MessageType.image),
        _message('img2', minute: 2, type: MessageType.image),
        _message('a1', minute: 3, content: '回复'),
      ];
      final navIndex = ChatNavIndexMemo().apply(
        messages: messages,
        streamingIds: const <String>{},
        metadataRevision: 0,
        channelId: 'c1',
      );
      // Merged tail image (chrono 2 -> reverse index 1) maps to image group head (entry 1).
      const positions = <ItemPosition>[
        ItemPosition(index: 1, itemLeadingEdge: 0.5, itemTrailingEdge: 0.8),
      ];
      final fast = resolveActiveNavIndex(
        positions,
        navIndex.entries,
        entryIndexByRawDisplayIndex: navIndex.entryIndexByRawDisplayIndex,
      );
      final fallback = resolveActiveNavIndex(positions, navIndex.entries);
      expect(fast, 1);
      expect(fast, fallback);
    });

    test('chatNavDisplayCharCount 与 chatNavDisplayContent.length 一致且支持超 256 条', () {
      final messages = List<Message>.generate(
        300,
        (i) => _message(
          'len-$i',
          minute: i,
          content: '消息正文 $i',
        ),
      );
      for (final m in messages) {
        expect(
          chatNavDisplayCharCount(m),
          chatNavDisplayContent(m).length,
        );
      }
      // Second pass should remain consistent after >256 entries.
      for (final m in messages) {
        expect(chatNavDisplayCharCount(m), '消息正文 ${m.id.substring(4)}'.length);
      }
    });
  });
}

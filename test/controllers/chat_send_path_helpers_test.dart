import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/controllers/chat_attachment_coordinator.dart';
import 'package:shepaw/controllers/chat_send_planner.dart';
import 'package:shepaw/controllers/chat_streaming_text.dart';
import 'package:shepaw/controllers/dm_send_turn_planner.dart';
import 'package:shepaw/controllers/inbound_file_message_parser.dart';
import 'package:shepaw/controllers/streaming_action_confirmation.dart';
import 'package:shepaw/models/attachment_data.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/peer/services/session_runtime_mirror.dart';
import 'package:shepaw/services/messaging/host_attachment_sync.dart'
    show hostAttachmentRefs;

Message _agent(String id,
    {Map<String, dynamic>? metadata, String content = ''}) {
  return Message(
    id: id,
    content: content,
    timestampMs: 1,
    from: MessageFrom(id: 'a', type: 'agent', name: 'A'),
    to: MessageFrom(id: 'u', type: 'user', name: 'U'),
    type: MessageType.text,
    metadata: metadata,
  );
}

Message _bubble(String id, {String content = 'hello'}) => Message(
      id: id,
      content: content,
      timestampMs: 1,
      from: MessageFrom(id: 'u', type: 'user', name: 'U'),
      type: MessageType.text,
    );

void main() {
  group('ChatSendPlanner', () {
    test('empty / noAgent / attachmentsOnly / 一律交主机 / routes', () {
      expect(
        ChatSendPlanner.decide(
          content: '',
          hasAttachments: false,
          isGroupMode: false,
          hasAgent: true,
        ),
        ChatSendDisposition.empty,
      );
      expect(
        ChatSendPlanner.decide(
          content: 'hi',
          hasAttachments: false,
          isGroupMode: false,
          hasAgent: false,
        ),
        ChatSendDisposition.noAgent,
      );
      expect(
        ChatSendPlanner.decide(
          content: '',
          hasAttachments: true,
          isGroupMode: false,
          hasAgent: true,
        ),
        ChatSendDisposition.attachmentsOnly,
      );
      // 本地以为「上一轮还在跑」也一律交给主机裁决：App 不再排队、不再猜。
      expect(
        ChatSendPlanner.decide(
          content: 'hi',
          hasAttachments: true,
          isGroupMode: false,
          hasAgent: true,
        ),
        ChatSendDisposition.sendDm,
      );
      expect(
        ChatSendPlanner.decide(
          content: 'hi',
          hasAttachments: false,
          isGroupMode: true,
          hasAgent: false,
        ),
        ChatSendDisposition.sendGroup,
      );
      expect(
        ChatSendPlanner.decide(
          content: 'hi',
          hasAttachments: false,
          isGroupMode: false,
          hasAgent: true,
        ),
        ChatSendDisposition.sendDm,
      );
    });
  });

  group('ChatSendPlanner.deferTurnUi', () {
    bool defer({
      bool hostRunning = false,
      bool localProcessing = false,
      bool localStreaming = false,
      bool hasInflightTurn = false,
      bool hostQueueNonEmpty = false,
    }) =>
        ChatSendPlanner.deferTurnUi(
          hostRunning: hostRunning,
          localProcessing: localProcessing,
          localStreaming: localStreaming,
          hasInflightTurn: hasInflightTurn,
          hostQueueNonEmpty: hostQueueNonEmpty,
        );

    test('会话空闲 → 立即接管 UI，保持原来的乐观流式气泡', () {
      expect(defer(), isFalse);
    });

    test('四个信号任一为真 → 延迟接管，避免与在途回合抢共用状态', () {
      expect(defer(hostRunning: true), isTrue);
      expect(defer(localProcessing: true), isTrue);
      expect(defer(localStreaming: true), isTrue);
      expect(defer(hasInflightTurn: true), isTrue);
    });

    test('主机镜像权威：本地状态已清但主机还在跑，仍然延迟', () {
      expect(
        defer(
          hostRunning: true,
          localProcessing: false,
          localStreaming: false,
          hasInflightTurn: false,
        ),
        isTrue,
      );
    });

    test('主机队列非空（running 快照未到）也必须延迟：排队期零气泡', () {
      expect(
        defer(
          hostRunning: false,
          localProcessing: false,
          localStreaming: false,
          hasInflightTurn: false,
          hostQueueNonEmpty: true,
        ),
        isTrue,
      );
    });

    test('新参数可选：旧调用方四个信号不变', () {
      expect(defer(), isFalse);
      expect(defer(hasInflightTurn: true), isTrue);
      expect(
        ChatSendPlanner.deferTurnUi(
          hostRunning: false,
          localProcessing: false,
          localStreaming: false,
          hasInflightTurn: false,
        ),
        isFalse,
      );
    });

    test('只决定 UI 接管时机，不改变发送裁决', () {
      // 无论是否延迟，消息一律 sendDm，交给主机 SessionRuntime 判 started/queued。
      expect(
        ChatSendPlanner.decide(
          content: '再补一句',
          hasAttachments: false,
          isGroupMode: false,
          hasAgent: true,
        ),
        ChatSendDisposition.sendDm,
      );
    });
  });

  group('StreamingActionConfirmation', () {
    test('resolveHostMessageId prefers preferred then latest agent', () {
      final messages = [
        Message(
          id: 'u1',
          content: 'q',
          timestampMs: 1,
          from: MessageFrom(id: 'u', type: 'user', name: 'U'),
          type: MessageType.text,
        ),
        _agent('a1'),
        _agent('a2'),
      ];
      final map = {for (final m in messages) m.id: m};
      expect(
        StreamingActionConfirmation.resolveHostMessageId(
          preferredId: 'a1',
          messageIdMap: map,
          messages: messages,
        ),
        'a1',
      );
      expect(
        StreamingActionConfirmation.resolveHostMessageId(
          preferredId: 'missing',
          messageIdMap: map,
          messages: messages,
        ),
        'a2',
      );
    });

    test('attachToHost bumps approval_seq and replaces card', () {
      final host = _agent(
        'a1',
        content: 'partial',
        metadata: {
          'action_confirmation': {'confirmation_id': 'old'},
          'approval_seq': 1,
        },
      );
      expect(
        StreamingActionConfirmation.replacesPrior(
          existingMetadata: host.metadata,
          confirmationId: 'new',
        ),
        isTrue,
      );
      final updated = StreamingActionConfirmation.attachToHost(
        host: host,
        actionData: {'confirmation_id': 'new', 'prompt': 'ok?'},
        contentOverride: 'partial+',
      );
      expect(updated.content, 'partial+');
      expect(updated.metadata?['approval_seq'], 2);
      expect(
        (updated.metadata?['action_confirmation'] as Map)['confirmation_id'],
        'new',
      );
    });

    test('promptContent falls back and buildFallbackBubble sets metadata', () {
      expect(
        StreamingActionConfirmation.promptContent({}),
        StreamingActionConfirmation.fallbackPrompt,
      );
      final bubble = StreamingActionConfirmation.buildFallbackBubble(
        id: 'peer_approval_a_1',
        agentId: 'a',
        agentName: 'A',
        userId: 'u',
        userName: 'U',
        actionData: {'confirmation_id': 'c1', 'prompt': ' Allow? '},
        timestampMs: 9,
      );
      expect(bubble.content, 'Allow?');
      expect(bubble.timestampMs, 9);
      expect(
        (bubble.metadata?['action_confirmation'] as Map)['confirmation_id'],
        'c1',
      );
    });
  });

  group('DmSendTurnPlanner 撤回 / 流式锚点 / 编辑正文', () {
    test('占位被外部 reload 顶掉时仍撤回用户气泡与 messageIdMap', () {
      final messages = <Message>[
        _bubble('user-1'),
        _bubble('att-1', content: '[File]'),
        // 没有 streaming-1：外部刷新把空占位整体移除了。
      ];
      final map = <String, Message>{for (final m in messages) m.id: m};

      expect(
        DmSendTurnPlanner.inspectStreamingPlaceholder(
          messages: messages,
          streamingId: 'streaming-1',
        ),
        StreamingPlaceholderState.absent,
      );
      final withdrawn = DmSendTurnPlanner.withdrawQueuedOnHostAck(
        messages: messages,
        messageIdMap: map,
        userMessageId: 'user-1',
        streamingId: 'streaming-1',
        attachmentMessageIds: const <String>['att-1'],
      );

      expect(withdrawn, <String>['user-1', 'att-1']);
      expect(messages, isEmpty);
      expect(map, isEmpty);
    });

    test('占位三态：absent / empty / hasContent', () {
      expect(
        DmSendTurnPlanner.inspectStreamingPlaceholder(
          messages: <Message>[],
          streamingId: 's',
        ),
        StreamingPlaceholderState.absent,
      );
      expect(
        DmSendTurnPlanner.inspectStreamingPlaceholder(
          messages: <Message>[_bubble('s', content: '  ')],
          streamingId: 's',
        ),
        StreamingPlaceholderState.empty,
      );
      expect(
        DmSendTurnPlanner.inspectStreamingPlaceholder(
          messages: <Message>[_bubble('s', content: '正在回答')],
          streamingId: 's',
        ),
        StreamingPlaceholderState.hasContent,
      );
    });

    test('撤回时把流式锚点原样交还上一轮，没有上一轮就清空', () {
      final streaming = ChatStreamingSession();
      streaming.begin('streaming-P', fromId: 'a1');
      streaming.append('上半段');
      final previous = DmSendTurnPlanner.snapshotStreamingAnchor(streaming);
      expect(previous?.content, '上半段');

      streaming.begin('streaming-Q', fromId: 'a1');
      DmSendTurnPlanner.restoreStreamingAnchor(
        streaming,
        previous: previous,
        replacedId: 'streaming-Q',
      );
      expect(streaming.messageId, 'streaming-P');
      expect(streaming.fromId, 'a1');
      expect(streaming.content, '上半段');
      expect(streaming.beganAtMs, previous?.beganAtMs);

      // 已经回到 P 的锚点时不能再写一次旧 content（P 可能又收到了 chunk）。
      streaming.append('+新');
      DmSendTurnPlanner.restoreStreamingAnchor(
        streaming,
        previous: previous,
        replacedId: 'streaming-Q',
      );
      expect(streaming.content, '上半段+新');

      // 没有上一轮：撤回的回合不能留下幽灵「...」锚点。
      final alone = ChatStreamingSession();
      alone.begin('streaming-Q', fromId: 'a1');
      DmSendTurnPlanner.restoreStreamingAnchor(
        alone,
        previous: null,
        replacedId: 'streaming-Q',
      );
      expect(alone.isActive, isFalse);
    });

    test('latestQueuedContent 按 user_message_id 取编辑后正文（含裸 id）', () {
      final queue = <QueuedItem>[
        const QueuedItem(
          requestId: 'other',
          position: 1,
          preview: '别的',
          content: '别的全文',
          userMessageId: 'other-id',
        ),
        const QueuedItem(
          requestId: 'q1',
          position: 2,
          preview: '编辑后…',
          content: '编辑后的完整正文',
          userMessageId: 'u1',
        ),
      ];
      expect(
        DmSendTurnPlanner.latestQueuedContent(
          queue: queue,
          userMessageId: 'peerhist_u1',
          bareId: 'u1',
        ),
        '编辑后的完整正文',
      );
      expect(
        DmSendTurnPlanner.latestQueuedContent(
          queue: queue,
          userMessageId: 'peerhist_missing',
          bareId: 'missing',
        ),
        isNull,
      );
    });
  });

  group('activatedBubbleAttachmentRefs', () {
    test('只收 pouch:// 引用并输出主机兼容形状', () {
      final refs = activatedBubbleAttachmentRefs(
        attachments: <AttachmentData>[
          AttachmentData(
            fileName: 'report.pdf',
            mimeType: 'application/pdf',
            sizeBytes: 42,
            bytes: Uint8List(0),
            semanticType: 'document',
            extraMetadata: <String, dynamic>{
              'pouch_uri': 'pouch://files/report.pdf',
            },
          ),
          AttachmentData(
            fileName: 'local.tmp',
            mimeType: 'text/plain',
            sizeBytes: 1,
            bytes: Uint8List(0),
            semanticType: 'file',
            extraMetadata: <String, dynamic>{
              'pouch_uri': '/tmp/local.tmp',
            },
          ),
        ],
      );
      expect(refs.length, 1);
      expect(refs.single['pouch_uri'], 'pouch://files/report.pdf');
      expect(refs.single['file_name'], 'report.pdf');
      expect(refs.single['mime_type'], 'application/pdf');
      expect(refs.single['size'], 42);
      expect(refs.single['type'], 'document');
      expect(
        hostAttachmentRefs(refs).length,
        1,
        reason: '主机侧的 hostAttachmentRefs 必须能直接读到这批引用',
      );
    });
  });

  group('InboundFileMessageParser', () {
    test('fileIdFromUrl extracts /files/{id}', () {
      expect(
        InboundFileMessageParser.fileIdFromUrl(
          'https://host/v1/files/abc-123?x=1',
        ),
        'abc-123',
      );
      expect(InboundFileMessageParser.fileIdFromUrl('/local/path'), isNull);
    });

    test('parse returns null without url or file_id', () {
      expect(InboundFileMessageParser.parse({}), isNull);
    });

    test('parse builds image draft from mime + file_id', () {
      final draft = InboundFileMessageParser.parse({
        'file_id': 'f1',
        'filename': 'pic.png',
        'mime_type': 'image/png',
        'size': 12,
        'thumbnail_base64': 'abc',
      });
      expect(draft, isNotNull);
      expect(draft!.isImage, isTrue);
      expect(draft.content, '[Image: pic.png]');
      expect(draft.metadata['file_id'], 'f1');
      expect(draft.metadata['thumbnail_base64'], 'abc');
      expect(draft.metadata['download_status'], 'pending');
    });

    test('needsLocalSizeProbe only for local paths with missing size', () {
      expect(
        InboundFileMessageParser.needsLocalSizeProbe('/tmp/a.bin', null),
        isTrue,
      );
      expect(
        InboundFileMessageParser.needsLocalSizeProbe('https://x/a', null),
        isFalse,
      );
      expect(
        InboundFileMessageParser.needsLocalSizeProbe('/tmp/a.bin', 10),
        isFalse,
      );
    });
  });
}

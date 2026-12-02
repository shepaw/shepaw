import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/attachment_data.dart';
import '../models/message.dart';
import '../models/pending_attachment.dart';
import '../models/store_attachment_ref.dart';
import '../services/attachment_service.dart';

/// Result of persisting UI-pending attachments into the channel DB.
class PersistedAttachments {
  final List<Message> messages;
  final List<AttachmentData> data;

  /// 排队期上传/构建失败的附件数：气泡与 SQLite 行都已保留，只是没进帧。
  final int rejectedCount;

  const PersistedAttachments({
    required this.messages,
    required this.data,
    this.rejectedCount = 0,
  });

  bool get isEmpty => messages.isEmpty && data.isEmpty && rejectedCount == 0;
  bool get isNotEmpty => !isEmpty;
}

/// Build a host-compatible `attachments` metadata list from local uploads.
///
/// 排队期只上传拿 `pouch_uri`，没有任何附件气泡；出队激活时要把这些引用
/// 挂到补建的用户气泡 metadata 上，形状必须与主机 `message.created` 的
/// `metadata.attachments` 一致（`hostAttachmentRefs` 只认 `pouch://` 开头）。
List<Map<String, dynamic>> activatedBubbleAttachmentRefs({
  Iterable<AttachmentData>? attachments,
  Iterable<Message>? attachmentMessages,
}) {
  final refs = <Map<String, dynamic>>[];
  void add(Map<String, dynamic> ref) {
    final uri = ref['pouch_uri'];
    if (uri is! String || !uri.startsWith('pouch://')) return;
    if (refs.length >= 8) return;
    if (refs.any((existing) => existing['pouch_uri'] == uri)) return;
    refs.add(ref);
  }

  for (final att in attachments ?? const <AttachmentData>[]) {
    final extra = att.extraMetadata ?? const <String, dynamic>{};
    final uri = extra['pouch_uri'] ?? extra['pouch_uri_scoped'];
    add(<String, dynamic>{
      'pouch_uri': uri,
      'file_name': att.fileName,
      'mime_type': att.mimeType,
      'size': att.sizeBytes,
      'type': att.semanticType,
      if (att.fileId != null && att.fileId!.isNotEmpty) 'file_id': att.fileId,
    });
  }
  // 非 deferChatInsert 路径：附件已经画成独立气泡，正文气泡也要带上引用，
  // 主机回放 / 重载后不会只剩一半。
  if (refs.isEmpty) {
    for (final message in attachmentMessages ?? const <Message>[]) {
      final meta = message.metadata ?? const <String, dynamic>{};
      final uri = meta['pouch_uri'] ?? meta['pouch_uri_scoped'];
      add(<String, dynamic>{
        'pouch_uri': uri,
        'file_name': meta['file_name'] ?? meta['name'] ?? '',
        'mime_type': meta['mime_type'] ?? '',
        'size': meta['size'] ?? 0,
        'type': meta['type'] ?? 'file',
      });
    }
  }
  return refs;
}

/// In-memory queue of attachments staged in the chat composer.
///
/// Owns capacity checks and clipboard temp-file cleanup; Flutter `setState`
/// stays in the Screen.
class PendingAttachmentQueue {
  PendingAttachmentQueue({this.maxItems = defaultMaxItems});

  static const int defaultMaxItems = 9;

  final int maxItems;
  final List<PendingAttachment> items = [];

  bool get isEmpty => items.isEmpty;
  bool get isNotEmpty => items.isNotEmpty;
  bool get isFull => items.length >= maxItems;
  int get length => items.length;

  /// Stage a file into the queue. Returns false when the queue is full.
  Future<bool> addFromFile(
    File file, {
    bool isFromClipboard = false,
  }) async {
    if (isFull) return false;
    final attachment = await PendingAttachment.fromFile(
      file,
      isFromClipboard: isFromClipboard,
    );
    items.add(attachment);
    return true;
  }

  /// Stage a store reference (no file copy). Returns false when full or missing.
  Future<bool> addFromStoreRef(StoreAttachmentRef ref) async {
    if (isFull) return false;
    final attachment = await PendingAttachment.fromStoreRef(ref);
    if (attachment == null) return false;
    items.add(attachment);
    return true;
  }

  /// Remove a staged attachment and delete clipboard temp files.
  void remove(PendingAttachment att) {
    items.remove(att);
    ChatAttachmentCoordinator.deleteClipboardTempIfNeeded(att);
  }

  void clear({bool deleteClipboardTemps = false}) {
    if (deleteClipboardTemps) {
      for (final att in List<PendingAttachment>.from(items)) {
        ChatAttachmentCoordinator.deleteClipboardTempIfNeeded(att);
      }
    }
    items.clear();
  }
}

/// Saves pending chat attachments via [AttachmentService].
///
/// UI list updates stay on the caller through [onMessageSaved].
class ChatAttachmentCoordinator {
  ChatAttachmentCoordinator(this._attachmentService);

  AttachmentService _attachmentService;

  /// 测试 seam：替换底层附件服务，不碰 controller 的 late final 字段。
  @visibleForTesting
  set debugAttachmentServiceForTest(AttachmentService service) =>
      _attachmentService = service;

  /// Persist each pending file and build sendable [AttachmentData] entries.
  ///
  /// Clipboard temp files are deleted after a successful save attempt.
  /// Oversized attachments are saved as messages but omitted from [data].
  ///
  /// [deferChatInsert]（排队期零气泡）：附件仍要上传 / 拿 `pouch_uri`，但**不**
  /// 通过 [onMessageSaved] 插进聊天流，也不把 `saveAttachment` 刚写的临时
  /// SQLite 行留在本地；调用方拿返回的 [PersistedAttachments.data] 随回合
  /// 帧交给主机，出队时由主机 `message.created` / activate*Ui 渲染。
  /// [deleteSavedMessage] 由调用方接到真正的聊天删除路径，保持这一层不依赖
  /// service locator。
  Future<PersistedAttachments> persistPending({
    required List<PendingAttachment> pending,
    required String channelId,
    required String userId,
    required String userName,
    required String agentId,
    String? channelType,
    String? parentGroupId,
    void Function(Message message)? onMessageSaved,
    bool deferChatInsert = false,
    Future<void> Function(String messageId)? deleteSavedMessage,

    /// 排队期构建失败 / 超限的附件：DB 行和气泡都还给用户，同时通知调用方
    /// 弹一次提示，不能静默丢掉上传结果。
    void Function(String reason)? onAttachmentRejected,
  }) async {
    if (pending.isEmpty) {
      return const PersistedAttachments(messages: [], data: []);
    }

    final savedMessages = <Message>[];
    final attachmentDataList = <AttachmentData>[];
    var rejectedCount = 0;

    for (final att in pending) {
      final message = await _attachmentService.saveAttachment(
        file: att.file,
        storeUri: att.storeRef?.storeUri,
        displayName: att.storeRef?.displayName ?? att.fileName,
        channelId: channelId,
        userId: userId,
        userName: userName,
        agentId: agentId,
        channelType: channelType,
        parentGroupId: parentGroupId,
      );
      if (att.isFromClipboard) {
        deleteClipboardTempIfNeeded(att);
      }
      if (message == null) continue;

      // 所有保存下来的 Message 都要交给调用方：排队回合用它们的描述串出
      // 非空正文、出队时用 metadata 上的 pouch:// 引用补渲染。非排队模式
      // 才立刻把附件气泡插进聊天流。
      savedMessages.add(message);
      if (!deferChatInsert) onMessageSaved?.call(message);

      final attData = await _attachmentService.buildAttachmentData(message);
      if (attData == null || attData.exceedsSizeLimit) {
        if (deferChatInsert) {
          // 上传结果拿不到 / 超大：保留刚写的临时 DB 行并补上气泡，绝不
          // 让「零气泡」把附件吞成一条文本回合。
          rejectedCount++;
          onMessageSaved?.call(message);
          onAttachmentRejected
              ?.call(attData == null ? 'build_failed' : 'oversize');
        }
        continue;
      }
      attachmentDataList.add(attData);
      if (deferChatInsert && deleteSavedMessage != null) {
        try {
          await deleteSavedMessage(message.id);
        } catch (_) {
          // 删不掉也不能把上传结果丢掉：主机仍持有 pouch 引用。
        }
      }
    }

    return PersistedAttachments(
      messages: savedMessages,
      data: attachmentDataList,
      rejectedCount: rejectedCount,
    );
  }

  /// Best-effort delete of a clipboard temp file (exposed for tests / callers).
  static void deleteClipboardTempIfNeeded(PendingAttachment att) {
    if (!att.isFromClipboard) return;
    try {
      if (att.file.existsSync()) {
        att.file.deleteSync();
      }
    } catch (_) {}
  }
}

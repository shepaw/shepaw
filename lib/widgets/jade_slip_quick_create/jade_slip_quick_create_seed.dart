import 'quick_create_strings.dart';

/// What a chat entry point already knows before the quick-create sheet opens.
///
/// [rawText] is the user's intent (selected text or the pasted sentence);
/// [contextMessages] is background only (last ~12 messages of a discussion);
/// [attachmentUris] are `pouch://` references taken from chat metadata;
/// [sourceChannelId] is the conversation the slip came from.
class JadeSlipQuickCreateSeed {
  const JadeSlipQuickCreateSeed({
    this.rawText = '',
    this.contextMessages = const <String>[],
    this.attachmentUris = const <String>[],
    this.sourceChannelId = '',
  });

  final String rawText;
  final List<String> contextMessages;
  final List<String> attachmentUris;
  final String sourceChannelId;

  bool get hasText => rawText.trim().isNotEmpty;

  JadeSlipQuickCreateSeed copyWith({
    String? rawText,
    List<String>? contextMessages,
    List<String>? attachmentUris,
    String? sourceChannelId,
  }) =>
      JadeSlipQuickCreateSeed(
        rawText: rawText ?? this.rawText,
        contextMessages: contextMessages ?? this.contextMessages,
        attachmentUris: attachmentUris ?? this.attachmentUris,
        sourceChannelId: sourceChannelId ?? this.sourceChannelId,
      );

  /// Body written into the slip. The host draft may rewrite title/goal/items,
  /// but the original words and the discussion context must never be lost.
  String composeBody() {
    final buf = StringBuffer(rawText.trimRight());
    final context = <String>[
      for (final line in contextMessages)
        if (line.trim().isNotEmpty) line.trim(),
    ];
    if (context.isNotEmpty) {
      if (buf.isNotEmpty) buf.writeln();
      if (buf.isNotEmpty) buf.writeln();
      buf.writeln('讨论片段：');
      for (final line in context) {
        buf.writeln(line);
      }
    }
    final uris = <String>{
      for (final uri in attachmentUris)
        if (uri.trim().isNotEmpty) uri.trim(),
    };
    if (uris.isNotEmpty) {
      if (buf.isNotEmpty) buf.writeln();
      buf.writeln('附件：');
      for (final uri in uris) {
        buf.writeln('- $uri');
      }
    }
    return buf.toString().trim();
  }

  Map<String, dynamic> toHostPayload() => <String, dynamic>{
        'raw_text': rawText,
        'context_messages': contextMessages,
        'attachment_uris': attachmentUris,
        'source_channel_id': sourceChannelId,
      };
}

/// The context menu hands a prefilled seed to its caller.
typedef JadeSlipConvertRequest = void Function(JadeSlipQuickCreateSeed seed);

/// Pull pouch URIs out of chat message metadata: v2 `pouch_uri` /
/// `pouch_uri_scoped`, old `source_url`, and the host-signed
/// `attachments[].pouch_uri` list. Non-pouch values (http, base64, local
/// paths) are deliberately ignored — they are not readable by the Agent.
List<String> jadeSlipAttachmentUrisFromMetadata(Map<String, dynamic>? metadata) {
  if (metadata == null) return const <String>[];
  final seen = <String>{};
  final out = <String>[];
  void add(Object? raw) {
    if (raw is! String) return;
    final uri = raw.trim();
    if (!uri.startsWith('pouch://') || !seen.add(uri)) return;
    out.add(uri);
  }

  add(metadata['pouch_uri']);
  add(metadata['pouch_uri_scoped']);
  add(metadata['source_url']);
  final refs = metadata['attachments'];
  if (refs is List) {
    for (final ref in refs) {
      if (ref is Map) {
        add(ref['pouch_uri']);
        add(ref['uri']);
        add(ref['store_uri']);
      } else {
        add(ref);
      }
    }
  }
  return out;
}

String jadeSlipFallbackTitle(JadeSlipQuickCreateSeed seed) {
  final l10n = qcFallbackL10n();
  for (final line in seed.rawText.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isNotEmpty) {
      return trimmed.length > 60 ? trimmed.substring(0, 60) : trimmed;
    }
  }
  for (final line in seed.contextMessages) {
    final trimmed = line.trim();
    if (trimmed.isNotEmpty) {
      return trimmed.length > 60 ? trimmed.substring(0, 60) : trimmed;
    }
  }
  return qc(l10n, 'newSlipTitle');
}

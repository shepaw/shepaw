import '../models/message.dart';
import '../utils/session_utils.dart';
import 'diagnostic_event.dart';
import 'diagnostic_identity.dart';

/// 用户点名的「哪个对话 / 哪条消息」。
///
/// 默认**不含聊天正文**：只带 ID 与时间窗，Agent 凭 ID 去捞时序。
/// 用户显式勾选时才附一段截断并脱敏的预览。
class DiagnosticContext {
  final String? channelId;
  final String? sessionId;
  final String? messageId;
  final String? requestId;
  final String? traceId;
  final DateTime? atUtc;
  final String? note;
  final String? textPreview;

  const DiagnosticContext({
    this.channelId,
    this.sessionId,
    this.messageId,
    this.requestId,
    this.traceId,
    this.atUtc,
    this.note,
    this.textPreview,
  });

  bool get isEmpty =>
      channelId == null &&
      sessionId == null &&
      messageId == null &&
      requestId == null &&
      traceId == null &&
      note == null;

  factory DiagnosticContext.fromMessage(
    Message message, {
    String? channelId,
    bool includeTextPreview = false,
    String? note,
  }) {
    final meta = message.metadata ?? const <String, dynamic>{};
    String? s(String key) {
      final v = meta[key];
      return v is String && v.trim().isNotEmpty ? v.trim() : null;
    }

    final channel = channelId ??
        message.channelId ??
        s('channel_id') ??
        s('card_channel_id');
    final session = s('peer_session_id') ??
        s('session_id') ??
        (channel != null ? SessionUtils.sessionIdFromChannelId(channel) : null);

    return DiagnosticContext(
      channelId: channel,
      sessionId: session,
      messageId: message.id,
      // 主机 turns.json 用 request_id 当 key，它同时就是 turn_id。
      requestId: s('request_id') ?? s('turn_id'),
      traceId: s('trace_id'),
      atUtc: DateTime.fromMillisecondsSinceEpoch(
        message.timestampMs,
        isUtc: true,
      ),
      note: note,
      textPreview: includeTextPreview
          ? DiagnosticRedactor.clip(
              DiagnosticRedactor.redact(message.content.replaceAll('\n', ' ')),
              200,
            )
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    final out = <String, dynamic>{
      'schema': 'shepaw-diag-context-v1',
      'generated_at_utc': diagnosticUtcStamp(),
    };
    void put(String key, Object? value) {
      if (value != null) out[key] = value;
    }

    put('channel_id', channelId);
    put('session_id', sessionId);
    put('message_id', messageId);
    put('request_id_turn_id', requestId);
    put('trace_id', traceId);
    put('message_at_utc',
        atUtc == null ? null : diagnosticUtcStamp(atUtc));
    put('note', note);
    put('text_preview', textPreview);
    if (requestId == null && messageId != null) {
      out['join_hint'] =
          'no request_id on this row; look up by user_message_id + time window, '
          'or read request_id from the following agent reply in the same channel';
    }
    return out;
  }

  /// 长按消息 →「更多」→「复制诊断信息」得到的一段自包含文本。
  String toCopyText(DiagnosticIdentity identity) {
    final local = (atUtc ?? DateTime.now()).toLocal();
    final lines = <String>[
      'ShePaw diagnostics',
      'ts_utc: ${diagnosticUtcStamp(atUtc)}',
      'local_time: ${_localStamp(local)} ${identity.utcOffset}',
      'app: ${identity.appVersion}+${identity.buildNumber} (${identity.platform})',
      'build_id: ${identity.buildId}',
      if (identity.deviceId.isNotEmpty) 'device_id: ${identity.deviceId}',
      if (channelId != null) 'channel_id: $channelId',
      if (sessionId != null) 'session_id: $sessionId',
      if (messageId != null) 'message_id: $messageId',
      if (requestId != null) 'request_id(turn_id): $requestId',
      if (traceId != null) 'trace_id: $traceId',
      if (note != null && note!.isNotEmpty) 'note: $note',
      'chat_content: excluded',
      'hint: 把这段贴给 Agent，或用设置里的「打包日志」出 zip',
    ];
    return lines.join('\n');
  }

  static String _localStamp(DateTime t) {
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${pad(t.month)}-${pad(t.day)} '
        '${pad(t.hour)}:${pad(t.minute)}:${pad(t.second)}';
  }
}

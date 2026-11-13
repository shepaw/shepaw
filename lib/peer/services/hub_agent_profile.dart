import 'dart:async';

import 'package:uuid/uuid.dart';

import 'peer_connection_manager.dart';

/// 成员画像的一条（主机 `agent_profile_resp`）。
class AgentProfileEntry {
  const AgentProfileEntry({
    required this.id,
    required this.tag,
    required this.text,
    required this.source,
    required this.locked,
    this.evidence = const [],
    this.updatedMs,
  });

  final String id;
  final String tag;
  final String text;

  /// `user` / `self` / `she`。合并顺序也是这个优先级。
  final String source;
  final bool locked;
  final List<String> evidence;
  final int? updatedMs;

  static AgentProfileEntry? fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    if (id == null || id.isEmpty) return null;
    return AgentProfileEntry(
      id: id,
      tag: (json['tag'] as String?) ?? '',
      text: (json['text'] as String?) ?? '',
      source: (json['source'] as String?) ?? '',
      locked: json['locked'] == true,
      evidence: [
        for (final item in (json['evidence'] as List?) ?? const [])
          if (item is String) item,
      ],
      updatedMs: (json['updated_ms'] as num?)?.toInt(),
    );
  }
}

/// 成员画像的读写（`agent_profile_get_req` / `agent_profile_set_req`）。
///
/// 用户写入的条目优先级最高，可以锁定；锁定后惜宝不能再改。简历（source
/// `self`）是只读映射，主机不保存它。
class HubAgentProfile {
  HubAgentProfile({
    this.send,
    Stream<PeerControlEvent>? events,
    this.sendTimeout = const Duration(seconds: 8),
  }) : events = events ?? PeerConnectionManager.instance.controlEvents;

  final Future<bool> Function(String peerId, Map<String, dynamic> frame)? send;
  final Stream<PeerControlEvent> events;
  final Duration sendTimeout;
  final _uuid = const Uuid();

  static HubAgentProfile instance = HubAgentProfile();

  static Map<String, dynamic> getFrame(String agentId, {String? requestId}) =>
      {
        'type': 'agent_profile_get_req',
        if (requestId != null) 'request_id': requestId,
        'agent_id': agentId,
      };

  static Map<String, dynamic> setFrame({
    required String agentId,
    required String op,
    String entryId = '',
    String tag = '',
    String text = '',
    bool? locked,
    String? requestId,
  }) =>
      {
        'type': 'agent_profile_set_req',
        if (requestId != null) 'request_id': requestId,
        'agent_id': agentId,
        'op': op,
        if (entryId.isNotEmpty) 'entry_id': entryId,
        if (tag.isNotEmpty) 'tag': tag,
        if (text.isNotEmpty) 'text': text,
        if (locked != null) 'locked': locked,
      };

  Future<List<AgentProfileEntry>?> load(String peerId, String agentId) async {
    final response = await _request(
      peerId,
      getFrame(agentId),
      responseType: 'agent_profile_resp',
    );
    final raw = response?['profile'];
    if (raw is! List) return null;
    return [
      for (final item in raw)
        if (item is Map<String, dynamic>)
          if (AgentProfileEntry.fromJson(item) case final entry?) entry,
    ];
  }

  /// 返回新的画像；失败返回 null。
  Future<List<AgentProfileEntry>?> set(
    String peerId, {
    required String agentId,
    required String op,
    String entryId = '',
    String tag = '',
    String text = '',
    bool? locked,
  }) async {
    final response = await _request(
      peerId,
      setFrame(
        agentId: agentId,
        op: op,
        entryId: entryId,
        tag: tag,
        text: text,
        locked: locked,
      ),
      responseType: 'agent_profile_set_resp',
    );
    if (response == null || response['ok'] != true) return null;
    final raw = response['profile'];
    if (raw is! List) return null;
    return [
      for (final item in raw)
        if (item is Map<String, dynamic>)
          if (AgentProfileEntry.fromJson(item) case final entry?) entry,
    ];
  }

  Future<Map<String, dynamic>?> _request(
    String peerId,
    Map<String, dynamic> frame, {
    required String responseType,
  }) async {
    final requestId = frame['request_id'] as String? ?? _uuid.v4();
    frame['request_id'] = requestId;
    final done = Completer<Map<String, dynamic>?>();
    void giveUp() {
      if (!done.isCompleted) done.complete(null);
    }

    final sub = events.listen((event) {
      if (done.isCompleted) return;
      if (event.peerId != peerId || event.type != responseType) return;
      if (event.data['request_id'] != requestId) return;
      done.complete(event.data);
    });
    Timer? timer;
    try {
      final sent = await _send(peerId, frame).timeout(
        sendTimeout,
        onTimeout: () => false,
      );
      if (!sent) return null;
      if (done.isCompleted) return await done.future;
      timer = Timer(const Duration(seconds: 10), giveUp);
      return await done.future;
    } catch (_) {
      return null;
    } finally {
      timer?.cancel();
      unawaited(sub.cancel());
    }
  }

  Future<bool> _send(String peerId, Map<String, dynamic> frame) {
    final send = this.send;
    if (send != null) return send(peerId, frame);
    return PeerConnectionManager.instance.sendControl(peerId, frame);
  }
}

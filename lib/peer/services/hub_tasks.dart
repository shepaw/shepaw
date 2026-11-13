import 'dart:async';

import 'package:uuid/uuid.dart';

import '../../storage/pouch_session.dart';
import 'peer_connection_manager.dart';

/// 委派账本的一条（主机 `task_list_resp` / `task_get_resp`）。
class HubTask {
  const HubTask({
    required this.id,
    required this.brief,
    required this.status,
    this.channelId,
    this.originKind,
    this.starterPeer,
    this.executorKind,
    this.executorId,
    this.executorName,
    this.runId,
    this.summary,
    this.resultRef,
    this.parentTask,
    this.createdMs,
    this.doneMs,
  });

  final String id;
  final String brief;
  final String status;
  final String? channelId;
  final String? originKind;
  final String? starterPeer;
  final String? executorKind;
  final String? executorId;
  final String? executorName;
  final String? runId;
  final String? summary;
  final String? resultRef;
  final String? parentTask;
  final int? createdMs;
  final int? doneMs;

  bool get running => status == 'running' || status == 'waiting_user';

  static HubTask? fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    if (id == null || id.isEmpty) return null;
    final origin = json['origin'];
    final executor = json['executor'];
    final result = json['result'];
    String? field(Object? value, String key) {
      if (value is! Map) return null;
      final raw = value[key];
      return raw is String && raw.isNotEmpty ? raw : null;
    }

    return HubTask(
      id: id,
      brief: (json['brief'] as String?) ?? '',
      status: (json['status'] as String?) ?? '',
      channelId: field(origin, 'channel_id'),
      originKind: field(origin, 'kind'),
      starterPeer: field(origin, 'starter_peer'),
      executorKind: field(executor, 'kind'),
      executorId: field(executor, 'id'),
      executorName: field(executor, 'name'),
      runId: field(executor, 'run_id'),
      summary: field(result, 'summary'),
      resultRef: field(result, 'ref'),
      parentTask: json['parent_task'] as String?,
      createdMs: (json['created_ms'] as num?)?.toInt(),
      doneMs: (json['done_ms'] as num?)?.toInt(),
    );
  }

  static List<HubTask> listFromResponse(Map<String, dynamic> response) {
    final raw = response['tasks'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map<String, dynamic>)
          if (fromJson(item) case final task?) task,
    ];
  }
}

/// 惜宝交出去的活的看板数据源（`task_*` 帧）。
///
/// 主机按账号返回全部记录，不按设备过滤；两台设备看到同一批。
class HubTasks {
  HubTasks({
    this.send,
    Stream<PeerControlEvent>? events,
    this.sendTimeout = const Duration(seconds: 8),
  }) : events = events ?? PeerConnectionManager.instance.controlEvents;

  final Future<bool> Function(String peerId, Map<String, dynamic> frame)? send;
  final Stream<PeerControlEvent> events;
  final Duration sendTimeout;
  final _uuid = const Uuid();

  static HubTasks instance = HubTasks();

  static Map<String, dynamic> listFrame({
    String status = '',
    int limit = 20,
    String? before,
    String? requestId,
  }) =>
      {
        'type': 'task_list_req',
        if (requestId != null) 'request_id': requestId,
        if (status.isNotEmpty) 'status': status,
        'limit': limit,
        if (before != null && before.isNotEmpty) 'before': before,
      };

  static Map<String, dynamic> getFrame(String taskId, {String? requestId}) => {
        'type': 'task_get_req',
        if (requestId != null) 'request_id': requestId,
        'task_id': taskId,
      };

  static Map<String, dynamic> cancelFrame(String taskId, {String? requestId}) =>
      {
        'type': 'task_cancel_req',
        if (requestId != null) 'request_id': requestId,
        'task_id': taskId,
      };

  Future<String> activeHost() async {
    final session = await PouchSessionStore.readActive();
    return session?.hostPeerId ?? '';
  }

  /// 一页记录；主机没回或回了失败时返回 null，由页面显示错误。
  Future<({List<HubTask> tasks, String? nextBefore})?> list(
    String peerId, {
    String status = '',
    int limit = 20,
    String? before,
  }) async {
    final response = await _request(
      peerId,
      listFrame(status: status, limit: limit, before: before),
      responseType: 'task_list_resp',
    );
    if (response == null) return null;
    return (
      tasks: HubTask.listFromResponse(response),
      nextBefore: response['next_before'] as String?,
    );
  }

  Future<HubTask?> get(String peerId, String taskId) async {
    final response = await _request(
      peerId,
      getFrame(taskId),
      responseType: 'task_get_resp',
    );
    final task = response?['task'];
    return task is Map<String, dynamic> ? HubTask.fromJson(task) : null;
  }

  Future<bool> cancel(String peerId, String taskId) async {
    final response = await _request(
      peerId,
      cancelFrame(taskId),
      responseType: 'task_cancel_resp',
    );
    return response?['ok'] == true;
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

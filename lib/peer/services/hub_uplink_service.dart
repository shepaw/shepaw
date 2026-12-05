import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../storage/pouch_session.dart';
import '../models/uplink.dart';
import 'peer_connection_manager.dart';

/// 一次 `uplink_*` 写操作的结果。
///
/// 写响应都带一份全量 `uplinks`，失败则带 `error`；页面不再自己拼一份
/// 乐观状态，直接用回包或随后的 `uplink_status_changed` 收敛。
class UplinkCommandResult {
  const UplinkCommandResult({
    required this.ok,
    this.error,
    this.hostFingerprint = '',
    this.uplinks = const <Uplink>[],
  });

  final bool ok;
  final String? error;
  final String hostFingerprint;
  final List<Uplink> uplinks;

  factory UplinkCommandResult.failure(String error) =>
      UplinkCommandResult(ok: false, error: error);
}

/// App ↔ 本机 Hub 的 uplink 管理帧客户端（设计 §E.2 / §B.3 第 2 行）。
///
/// 这些帧只在本机控制面出现；请求按 `request_id` 认领回包，主机另外推
/// `uplink_status_changed` 全量状态。[uplinks] 是页面订阅的 ValueNotifier，
/// [changes] 是同一份状态的广播流，方便非 widget 侧监听。
class HubUplinkService {
  HubUplinkService({
    this.send,
    Stream<PeerControlEvent>? events,
    this.hostId,
    this.sendTimeout = const Duration(seconds: 8),
    this.responseTimeout = const Duration(seconds: 20),
  }) : events = events ?? PeerConnectionManager.instance.controlEvents {
    _sub = this.events.listen(_onEvent);
  }

  static const listRequestType = 'uplink_list_req';
  static const listResponseType = 'uplink_list_resp';
  static const joinRequestType = 'uplink_join_req';
  static const joinResponseType = 'uplink_join_resp';
  static const updateRequestType = 'uplink_update_req';
  static const updateResponseType = 'uplink_update_resp';
  static const removeRequestType = 'uplink_remove_req';
  static const removeResponseType = 'uplink_remove_resp';
  static const statusChangedType = 'uplink_status_changed';

  final Future<bool> Function(String peerId, Map<String, dynamic> frame)? send;
  final Stream<PeerControlEvent> events;

  /// 测试注入当前主机 peerId；线上读 [PouchSessionStore.readActive]。
  final Future<String> Function()? hostId;
  final Duration sendTimeout;
  final Duration responseTimeout;

  final _uuid = const Uuid();
  final ValueNotifier<List<Uplink>> uplinks =
      ValueNotifier<List<Uplink>>(const <Uplink>[]);
  final _changes = StreamController<List<Uplink>>.broadcast();
  StreamSubscription<PeerControlEvent>? _sub;
  String _lastHost = '';
  String? _lastError;

  /// 最近一次请求失败的原因；成功时清空。
  String? get lastError => _lastError;

  Stream<List<Uplink>> get changes => _changes.stream;

  static Map<String, dynamic> listFrame({String? requestId}) => {
        'type': listRequestType,
        if (requestId != null) 'request_id': requestId,
      };

  static Map<String, dynamic> joinFrame({
    required String link,
    String mode = Uplink.shareMode,
    List<String> sharedAgents = const <String>[],
    bool shareAllAgents = false,
    int maxConcurrency = 0,
    String? hostName,
    String? requestId,
  }) =>
      {
        'type': joinRequestType,
        if (requestId != null) 'request_id': requestId,
        'link': link,
        'mode': mode,
        'shared_agents': sharedAgents,
        'share_all_agents': shareAllAgents,
        'max_concurrency': maxConcurrency,
        if (hostName != null && hostName.trim().isNotEmpty)
          'host_name': hostName.trim(),
      };

  static Map<String, dynamic> updateFrame({
    required String hostFingerprint,
    bool? enabled,
    String? mode,
    List<String>? capabilities,
    bool? shareAllAgents,
    List<String>? sharedAgents,
    bool? shareResume,
    bool? shareSoul,
    bool? archiveExternal,
    int? maxConcurrency,
    String? requestId,
  }) =>
      {
        'type': updateRequestType,
        if (requestId != null) 'request_id': requestId,
        'host_fingerprint': hostFingerprint,
        if (enabled != null) 'enabled': enabled,
        if (mode != null) 'mode': mode,
        if (capabilities != null) 'capabilities': capabilities,
        if (shareAllAgents != null) 'share_all_agents': shareAllAgents,
        if (sharedAgents != null) 'shared_agents': sharedAgents,
        if (shareResume != null) 'share_resume': shareResume,
        if (shareSoul != null) 'share_soul': shareSoul,
        if (archiveExternal != null) 'archive_external': archiveExternal,
        if (maxConcurrency != null) 'max_concurrency': maxConcurrency,
      };

  static Map<String, dynamic> removeFrame(
    String hostFingerprint, {
    String? requestId,
  }) =>
      {
        'type': removeRequestType,
        if (requestId != null) 'request_id': requestId,
        'host_fingerprint': hostFingerprint,
      };

  Future<String> activeHost() async {
    if (hostId != null) return await hostId!();
    final session = await PouchSessionStore.readActive();
    return session?.hostPeerId ?? '';
  }

  /// 拉全量名单。没拿到可信回包时保留上一份状态，页面不会闪成空列表。
  Future<List<Uplink>> list() async {
    final peerId = await activeHost();
    if (peerId.isEmpty) {
      _lastError = '没有连上主机';
      return uplinks.value;
    }
    final response = await _request(
      peerId,
      listFrame(),
      responseType: listResponseType,
    );
    if (response == null || response['ok'] == false) {
      _lastError = response?['error']?.toString() ?? '主机没有回应';
      return uplinks.value;
    }
    _lastError = null;
    // 老主机或异常回包没有 uplinks 时不把已有状态清空。
    if (response['uplinks'] is! List) return uplinks.value;
    return _apply(response);
  }

  Future<UplinkCommandResult> join({
    required String link,
    String mode = Uplink.shareMode,
    List<String> sharedAgents = const <String>[],
    bool shareAllAgents = false,
    int maxConcurrency = 0,
    String? hostName,
  }) =>
      _command(
        joinFrame(
          link: link,
          mode: mode,
          sharedAgents: sharedAgents,
          shareAllAgents: shareAllAgents,
          maxConcurrency: maxConcurrency,
          hostName: hostName,
        ),
        joinResponseType,
      );

  Future<UplinkCommandResult> update(
    String hostFingerprint, {
    bool? enabled,
    String? mode,
    List<String>? capabilities,
    bool? shareAllAgents,
    List<String>? sharedAgents,
    bool? shareResume,
    bool? shareSoul,
    bool? archiveExternal,
    int? maxConcurrency,
  }) =>
      _command(
        updateFrame(
          hostFingerprint: hostFingerprint,
          enabled: enabled,
          mode: mode,
          capabilities: capabilities,
          shareAllAgents: shareAllAgents,
          sharedAgents: sharedAgents,
          shareResume: shareResume,
          shareSoul: shareSoul,
          archiveExternal: archiveExternal,
          maxConcurrency: maxConcurrency,
        ),
        updateResponseType,
      );

  Future<UplinkCommandResult> remove(String hostFingerprint) => _command(
        removeFrame(hostFingerprint),
        removeResponseType,
      );

  Future<UplinkCommandResult> _command(
    Map<String, dynamic> frame,
    String responseType,
  ) async {
    final peerId = await activeHost();
    if (peerId.isEmpty) return UplinkCommandResult.failure('没有连上主机');
    final response = await _request(peerId, frame, responseType: responseType);
    if (response == null) {
      return UplinkCommandResult.failure('主机没有回应');
    }
    if (response['ok'] != true) {
      return UplinkCommandResult.failure(
        response['error']?.toString() ?? '操作失败',
      );
    }
    final list = response['uplinks'] is List ? _apply(response) : uplinks.value;
    return UplinkCommandResult(
      ok: true,
      hostFingerprint: response['host_fingerprint']?.toString() ?? '',
      uplinks: list,
    );
  }

  List<Uplink> _apply(Map<String, dynamic> frame) {
    final list = Uplink.listFromResponse(frame);
    uplinks.value = list;
    if (!_changes.isClosed) _changes.add(list);
    return list;
  }

  void _onEvent(PeerControlEvent event) {
    if (event.type != statusChangedType) return;
    // 只认当前主机推来的全量状态，别把别的连接上的帧混进这份名单。
    if (_lastHost.isNotEmpty && event.peerId != _lastHost) return;
    if (event.data['uplinks'] is List) _apply(event.data);
  }

  Future<Map<String, dynamic>?> _request(
    String peerId,
    Map<String, dynamic> frame, {
    required String responseType,
  }) async {
    final requestId = frame['request_id'] as String? ?? _uuid.v4();
    frame['request_id'] = requestId;
    _lastHost = peerId;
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
      timer = Timer(responseTimeout, giveUp);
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

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    await _changes.close();
    uplinks.dispose();
  }
}

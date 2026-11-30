import 'dart:async';

import 'package:uuid/uuid.dart';

import '../../../peer/services/peer_connection_manager.dart';
import '../../../storage/pouch_session.dart';
import 'jade_slip_quick_create_seed.dart';

/// App ↔ Hub `slip_draft_req` / `slip_draft_resp` round-trip.
///
/// The host frame is read-only: it returns a structured draft and never writes
/// a slip. This client deliberately returns the raw reply map (or an `error`
/// map) so the caller can degrade to [localSlipDraft] on *any* failure —
/// offline host, timeout, `data == null`, bad JSON. The model is never allowed
/// to block creation.
///
/// Mirrors `HubSessionCreate.create`: `request_id` pairs the broadcast control
/// response, and tests inject `send` / `events` / `peerId` to avoid a real hub.
class SlipDraftClient {
  SlipDraftClient({
    this.send,
    this.readActive,
    this.peerId,
    Stream<PeerControlEvent>? events,
    this.timeout = const Duration(seconds: 12),
  }) : events = events ?? PeerConnectionManager.instance.controlEvents;

  final Future<bool> Function(String peerId, Map<String, dynamic> frame)? send;
  final Future<PouchSession?> Function()? readActive;

  /// Test injection: skip reading the login session.
  final String? peerId;
  final Stream<PeerControlEvent> events;
  final Duration timeout;
  final _uuid = const Uuid();

  Future<Map<String, dynamic>> draft({
    required JadeSlipQuickCreateSeed seed,
  }) async {
    PouchSession? active;
    if (peerId == null) {
      try {
        active = await (readActive?.call() ?? PouchSessionStore.readActive());
      } catch (_) {
        return <String, dynamic>{'error': '读取主机登录态失败'};
      }
    }
    final host = (peerId ?? active?.hostPeerId ?? '').trim();
    if (host.isEmpty) {
      return <String, dynamic>{'error': '没有连接主机'};
    }
    final requestId = _uuid.v4();
    final payload = <String, dynamic>{
      'type': 'slip_draft_req',
      'request_id': requestId,
      ...seed.toHostPayload(),
    };
    final done = Completer<Map<String, dynamic>?>();
    final sub = events.listen(
      (event) {
        if (done.isCompleted) return;
        if (event.peerId != host || event.type != 'slip_draft_resp') return;
        if (event.data['request_id'] != requestId) return;
        done.complete(event.data);
      },
      onError: (Object _) {
        if (!done.isCompleted) done.complete(null);
      },
    );
    try {
      final sent = send != null
          ? await send!(host, payload)
          : await PeerConnectionManager.instance.sendControl(host, payload);
      if (!sent) {
        return <String, dynamic>{'error': '发送失败：主机未连接'};
      }
      final reply = await done.future.timeout(timeout);
      return reply ?? <String, dynamic>{'error': '主机没有回复'};
    } catch (_) {
      return <String, dynamic>{'error': '等待主机回复超时'};
    } finally {
      await sub.cancel();
    }
  }
}

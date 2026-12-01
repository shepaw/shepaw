import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../storage/pouch_login.dart';
import '../peer/models/paired_peer.dart' show PeerConnectionState;
import '../peer/services/peer_connection_manager.dart'
    show PeerConnectionManager;

/// Command Bus 在线不可用时抛出。调用方据此回落本地 SQLite。
class InstructionCommandUnavailable implements Exception {
  InstructionCommandUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Hub 回的 `ok:false` 业务错误。
class InstructionCommandException implements Exception {
  InstructionCommandException({
    required this.code,
    required this.message,
    this.retryable = false,
  });

  final String code;
  final String message;
  final bool retryable;

  @override
  String toString() => '$code: $message';
}

/// App→Hub 的 `cmd.call` / `cmd.result` 请求应答客户端。
///
/// 只给 `instructions.*` 用。Hub 是 schema / ACL / revision 的唯一 writer，
/// App 在线态不再直写 Pouch 的 record / revision / access_rules。
class InstructionCommandClient {
  InstructionCommandClient._();

  static final InstructionCommandClient instance = InstructionCommandClient._();

  static const Duration defaultTimeout = Duration(seconds: 30);
  static const Uuid _uuid = Uuid();

  final Map<String, _PendingCall> _pending = <String, _PendingCall>{};

  int get pendingCount => _pending.length;

  /// 测试 seam：绕开真实登录态与 socket，只测 pending / 超时 / 错误帧。
  @visibleForTesting
  static String? debugHostPeerIdOverride;

  @visibleForTesting
  static bool? debugConnectedOverride;

  @visibleForTesting
  static Future<bool> Function(String peerId, Map<String, dynamic> frame)?
      debugSendControlOverride;

  @visibleForTesting
  static bool debugUuidSequential = false;
  @visibleForTesting
  static int debugUuidSeq = 0;

  @visibleForTesting
  static void debugReset() {
    for (final call in instance._pending.values.toList()) {
      call.timer?.cancel();
      if (!call.completer.isCompleted) {
        call.completer.completeError(
          InstructionCommandUnavailable('command client reset'),
        );
      }
    }
    instance._pending.clear();
    debugHostPeerIdOverride = null;
    debugConnectedOverride = null;
    debugSendControlOverride = null;
    debugUuidSequential = false;
    debugUuidSeq = 0;
  }

  /// 已配对且 Hub 连接可用时才走 Command Bus；否则调用方回落 SQLite。
  Future<bool> get available async => (await _activePeerId()) != null;

  Future<String?> _activePeerId() async {
    final override = debugHostPeerIdOverride;
    String peerId;
    if (override != null) {
      peerId = override;
    } else {
      // `cmd.call` 必须经登录态密封：Hub 在 LoginBook::admit 之后才处理，
      // 没有 PouchChannel.active 时不能发明文帧，宁可回落 SQLite。
      final active = PouchChannel.active;
      if (active == null ||
          !active.session.isLoggedIn(DateTime.now().millisecondsSinceEpoch)) {
        return null;
      }
      peerId = active.session.hostPeerId.trim();
    }
    if (peerId.isEmpty) return null;
    final connected = debugConnectedOverride ??
        (PeerConnectionManager.instance.getPeerState(peerId) ==
            PeerConnectionState.connected);
    if (!connected) return null;
    return peerId;
  }

  /// 发一条 `cmd.call`，等同一个 `call_id` 的 `cmd.result`。
  Future<Map<String, dynamic>> call(
    String command, {
    Map<String, dynamic> args = const <String, dynamic>{},
    Duration timeout = defaultTimeout,
  }) async {
    final peerId = await _activePeerId();
    if (peerId == null) {
      throw InstructionCommandUnavailable('Hub Command Bus 不在线');
    }
    final callId = debugUuidSequential
        ? 'call-${++debugUuidSeq}'
        : _uuid.v4();
    final completer = Completer<Map<String, dynamic>>();
    final pending = _PendingCall(completer);
    _pending[callId] = pending;
    pending.timer = Timer(timeout, () {
      if (_pending.remove(callId) == null) return;
      if (!completer.isCompleted) {
        completer.completeError(
          InstructionCommandUnavailable('$command 超时，未收到 cmd.result'),
        );
      }
    });

    final frame = <String, dynamic>{
      'type': 'cmd.call',
      'call_id': callId,
      'command': command,
      'args': Map<String, dynamic>.from(args),
    };
    try {
      final send = debugSendControlOverride ??
          PeerConnectionManager.instance.sendControl;
      final sent = await send(peerId, frame);
      if (!sent) {
        throw InstructionCommandUnavailable('cmd.call 未送达主机');
      }
    } catch (error) {
      _fail(callId, error);
    }
    return completer.future;
  }

  /// `PeerAgentClientService._onControl` 收到 `cmd.result` 时调用。
  void handleResult(Map<String, dynamic> frame) {
    final callId = frame['call_id']?.toString() ?? '';
    if (callId.isEmpty) return;
    final pending = _pending.remove(callId);
    if (pending == null || pending.completer.isCompleted) return;
    pending.timer?.cancel();
    if (frame['ok'] == true) {
      final data = frame['data'];
      pending.completer.complete(
        data is Map
            ? Map<String, dynamic>.from(data)
            : <String, dynamic>{},
      );
      return;
    }
    final error = frame['error'];
    final map = error is Map ? Map<String, dynamic>.from(error) : const {};
    pending.completer.completeError(
      InstructionCommandException(
        code: map['code']?.toString() ?? 'command_failed',
        message: map['message']?.toString() ?? '指令集命令执行失败',
        retryable: map['retryable'] == true,
      ),
    );
  }

  void _fail(String callId, Object error) {
    final pending = _pending.remove(callId);
    if (pending == null || pending.completer.isCompleted) return;
    pending.timer?.cancel();
    pending.completer.completeError(error);
  }
}

class _PendingCall {
  _PendingCall(this.completer);
  final Completer<Map<String, dynamic>> completer;
  Timer? timer;
}

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

import 'pouch_session.dart';

/// 设备锁解开之后去哪。手机和电脑同一条：登录态还在就进主页，否则去登录袋子。
enum AppStart { home, pouchLogin }

AppStart afterDeviceUnlock(PouchSession? session, {required int nowMs}) {
  if (session != null && session.isLoggedIn(nowMs)) return AppStart.home;
  return AppStart.pouchLogin;
}

/// 与 Hub `login_clear_allowed` 同一份规则：名单之外的业务帧都要密封。
///
/// 明文只留给心跳、登录、建袋子、拆封，以及 Hub 在进业务处理之前就要对上的回包。
bool loginSealRequired(String kind, {String? op}) {
  if (kind.isEmpty) return false;
  const clear = <String>{
    'ping',
    'pong',
    'pouch_login',
    'pouch_list',
    'pouch_create',
    'pouch_create_resp',
    'pouch_sealed',
    'pouch_password_status',
    'pouch_password_set',
    'cli_execute_resp',
    'session_create_resp',
  };
  if (clear.contains(kind)) return false;
  if (kind == 'pouch' && (op == 'result' || op == 'error')) return false;
  return true;
}

/// 当前登录态对应的通道密钥。业务帧经它密封后再进 Noise。
class PouchChannel {
  PouchChannel(this.session);

  static PouchChannel? active;

  /// 通道装上之后发一次。不重放，错过的一方看 [active]。
  static final _installed = StreamController<PouchSession>.broadcast();
  static Stream<PouchSession> get installed => _installed.stream;

  final PouchSession session;
  final _aes = AesGcm.with256bits();

  /// 取消、审批作答、续传等高优先级控制帧：在加密外层标 `prio: true`（噪声信道内），
  /// Hub 收到后走独立快车道，不被慢历史同步/文件读写队头阻塞。
  static const Set<String> _priorityControlTypes = {
    'agent_cancel',
    'pouch_session_queue',
    'agent_approval_resp',
    'agent_form_resp',
    'pouch_interaction_resp',
    'approval.resp',
    'agent_turn_resume_req',
    'turn_attach_req',
    'agent_card_status_req',
    'flow_gate_resp',
    'flow_run_cancel_req',
  };

  static void install(PouchSession session) {
    if (!session.isLoggedIn(DateTime.now().millisecondsSinceEpoch)) {
      active = null;
      return;
    }
    final current = active?.session;
    final sameSession = current != null &&
        current.sessionId == session.sessionId &&
        current.pouchId == session.pouchId &&
        current.hostPeerId == session.hostPeerId &&
        current.token == session.token;
    active = PouchChannel(session);
    if (!sameSession && !_installed.isClosed) {
      _installed.add(session);
    }
  }

  static void clear() {
    active = null;
  }

  static Future<Map<String, dynamic>> sealIfNeeded(
    Map<String, dynamic> json,
  ) async {
    final channel = active;
    final type = json['type'];
    final op = json['op'];
    if (channel == null ||
        type is! String ||
        !loginSealRequired(type, op: op is String ? op : null)) {
      return json;
    }
    return channel.seal(json);
  }

  static Future<Map<String, dynamic>> openIfSealed(
    Map<String, dynamic> json,
  ) async {
    if (json['type'] != 'pouch_sealed') return json;
    final channel = active;
    if (channel == null) {
      throw StateError('收到密封帧，但本机没有登录态');
    }
    return channel.open(json);
  }

  Future<Map<String, dynamic>> seal(
    Map<String, dynamic> json, {
    Uint8List? nonce,
  }) async {
    final box = await _aes.encrypt(
      utf8.encode(jsonEncode(json)),
      secretKey: await _key(),
      nonce: nonce ?? _aes.newNonce(),
      aad: utf8.encode(session.pouchId),
    );
    final reqId = json['request_id'];
    final type = json['type'];
    final isPriorityControl =
        type is String && _priorityControlTypes.contains(type);
    return <String, dynamic>{
      'type': 'pouch_sealed',
      'sid': session.sessionId,
      'pouch_id': session.pouchId,
      if (reqId is String && reqId.isNotEmpty) 'request_id': reqId,
      if (isPriorityControl) 'prio': true,
      'n': _b64(box.nonce),
      'c': _b64(<int>[...box.cipherText, ...box.mac.bytes]),
    };
  }

  Future<Map<String, dynamic>> open(Map<String, dynamic> frame) async {
    if (frame['sid'] != session.sessionId ||
        frame['pouch_id'] != session.pouchId) {
      throw StateError('密封帧不属于这次登录');
    }
    final combined = _b64d(frame['c'] as String);
    if (combined.length < 16) throw StateError('密封帧太短');
    final tag = combined.sublist(combined.length - 16);
    final body = combined.sublist(0, combined.length - 16);
    final plain = await _aes.decrypt(
      SecretBox(
        body,
        nonce: _b64d(frame['n'] as String),
        mac: Mac(tag),
      ),
      secretKey: await _key(),
      aad: utf8.encode(session.pouchId),
    );
    final decoded = jsonDecode(utf8.decode(plain));
    if (decoded is! Map) throw StateError('密封帧不是对象');
    return decoded.cast<String, dynamic>();
  }

  Future<SecretKey> _key() async {
    final digest = crypto.sha256.convert(utf8.encode(session.token)).bytes;
    return SecretKey(digest);
  }

  static String _b64(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static Uint8List _b64d(String input) {
    var padded = input;
    final mod = padded.length % 4;
    if (mod == 2) padded += '==';
    if (mod == 3) padded += '=';
    return base64Url.decode(padded);
  }
}

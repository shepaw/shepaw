import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/storage/pouch_scope.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/store_protocol.dart';

/// 按帧回包的假主机：记录所有入站帧，可以指定某一步回 error。
class _StubPeer {
  final controller = StreamController<PeerControlEvent>.broadcast();
  final frames = <Map<String, dynamic>>[];
  String failOp = '';
  String failCode = 'internal';
  String abortCode = '';
  bool abortSendFails = false;

  Future<bool> send(String peerId, Map<String, dynamic> frame) async {
    frames.add(frame);
    final op = frame['op'] as String;
    if (op == PouchV4Op.uploadAbort && abortSendFails) return false;
    final errorCode = op == failOp
        ? failCode
        : (op == PouchV4Op.uploadAbort ? abortCode : '');
    final reply = <String, dynamic>{
      'type': 'pouch',
      'op': errorCode.isEmpty ? 'result' : 'error',
      'v': 4,
      'req_id': frame['req_id'],
    };
    if (errorCode.isNotEmpty) {
      reply['code'] = errorCode;
      reply['message'] = 'boom';
    } else {
      reply['data'] = op == PouchV4Op.uploadBegin
          ? <String, dynamic>{'upload_id': 'u1'}
          : <String, dynamic>{'ok': true};
    }
    scheduleMicrotask(() {
      if (!controller.isClosed) {
        controller.add(PeerControlEvent(peerId: peerId, data: reply));
      }
    });
    return true;
  }

  Future<void> close() => controller.close();
}

void main() {
  test('pouch v4 帧同时带 req_id、request_id 与 v=4', () {
    final frame = pouchRequestFrame(
      op: PouchV4Op.uploadAbort,
      reqId: 'r-1',
      pouchId: 'p1',
      scope: PouchScope.files,
      fields: const <String, dynamic>{'upload_id': 'u1'},
    );
    expect(frame['type'], 'pouch');
    expect(frame['v'], 4);
    expect(frame['req_id'], 'r-1');
    expect(frame['request_id'], 'r-1');
    expect(frame['pouch_id'], 'p1');
    expect(frame['scope'], 'files');
    expect(frame['upload_id'], 'u1');
  });

  for (final failingOp in [PouchV4Op.uploadChunk, PouchV4Op.uploadCommit]) {
    test('配对通道：$failingOp 失败会补发 upload.abort 归还槽位', () async {
      final hub = _StubPeer()..failOp = failingOp;
      final transport = HubPouchScopeTransport(
        peerId: 'peer-1',
        send: hub.send,
        events: hub.controller.stream,
      );

      await expectLater(
        transport.write(
          pouchId: 'pouch-1',
          scope: PouchScope.files,
          path: 'note.md',
          bytes: Uint8List.fromList([1, 2, 3]),
        ),
        throwsA(isA<StoreException>()
            .having((e) => e.code, 'code', 'internal')),
      );

      expect(
        hub.frames.map((frame) => frame['op']).toList(),
        [
          PouchV4Op.uploadBegin,
          PouchV4Op.uploadChunk,
          if (failingOp == PouchV4Op.uploadCommit) PouchV4Op.uploadCommit,
          PouchV4Op.uploadAbort,
        ],
      );
      expect(hub.frames.last['upload_id'], 'u1');
      expect(hub.frames.last['scope'], 'files');
      expect(hub.frames.last['pouch_id'], 'pouch-1');
      expect(hub.frames.last['req_id'], isA<String>());
      expect(hub.frames.last['request_id'], hub.frames.last['req_id']);
      await hub.close();
    });
  }

  test('配对通道：写入成功不补发 upload.abort', () async {
    final hub = _StubPeer();
    final transport = HubPouchScopeTransport(
      peerId: 'peer-1',
      send: hub.send,
      events: hub.controller.stream,
    );
    await transport.write(
      pouchId: 'pouch-1',
      scope: PouchScope.files,
      path: 'note.md',
      bytes: Uint8List.fromList([1, 2, 3]),
    );
    expect(hub.frames.map((frame) => frame['op']).toList(), [
      PouchV4Op.uploadBegin,
      PouchV4Op.uploadChunk,
      PouchV4Op.uploadCommit,
    ]);
    await hub.close();
  });

  test('配对通道：abort 回 bad_op 也要保留原始失败原因', () async {
    final hub = _StubPeer()
      ..failOp = PouchV4Op.uploadCommit
      ..abortCode = 'bad_op';
    final transport = HubPouchScopeTransport(
      peerId: 'peer-1',
      send: hub.send,
      events: hub.controller.stream,
    );
    await expectLater(
      transport.write(
        pouchId: 'pouch-1',
        scope: PouchScope.files,
        path: 'note.md',
        bytes: Uint8List.fromList([1, 2, 3]),
      ),
      throwsA(isA<StoreException>()
          .having((e) => e.code, 'code', 'internal')),
    );
    expect(hub.frames.last['op'], PouchV4Op.uploadAbort);
    await hub.close();
  });

  test('配对通道：version_conflict 原样抛出，重试判断不会被 abort 改写', () async {
    final hub = _StubPeer()
      ..failOp = PouchV4Op.uploadCommit
      ..failCode = 'version_conflict';
    final transport = HubPouchScopeTransport(
      peerId: 'peer-1',
      send: hub.send,
      events: hub.controller.stream,
    );
    await expectLater(
      transport.write(
        pouchId: 'pouch-1',
        scope: PouchScope.files,
        path: 'note.md',
        bytes: Uint8List.fromList([1, 2, 3]),
      ),
      throwsA(isA<StoreException>()
          .having((e) => e.code, 'code', 'version_conflict')),
    );
    expect(hub.frames.last['op'], PouchV4Op.uploadAbort);
    await hub.close();
  });

  test('配对通道：撤帧发送失败也要保留原始写入异常', () async {
    final hub = _StubPeer()
      ..failOp = PouchV4Op.uploadCommit
      ..abortSendFails = true;
    final transport = HubPouchScopeTransport(
      peerId: 'peer-1',
      send: hub.send,
      events: hub.controller.stream,
    );
    await expectLater(
      transport.write(
        pouchId: 'pouch-1',
        scope: PouchScope.files,
        path: 'note.md',
        bytes: Uint8List.fromList([1, 2, 3]),
      ),
      throwsA(isA<StoreException>()
          .having((e) => e.code, 'code', 'internal')),
    );
    expect(hub.frames.last['op'], PouchV4Op.uploadAbort);
    await hub.close();
  });

  test('配对通道：request_id 不匹配的 busy 回执不打断在途读', () async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    final sentDone = Completer<void>();
    Map<String, dynamic>? sent;
    final transport = HubPouchScopeTransport(
      peerId: 'peer-1',
      send: (peerId, frame) async {
        sent = frame;
        if (!sentDone.isCompleted) sentDone.complete();
        return true;
      },
      events: controller.stream,
      timeout: const Duration(seconds: 5),
    );
    final pending = transport.list(
      pouchId: 'pouch-1',
      scope: PouchScope.files,
    );
    await sentDone.future;
    expect(sent!['request_id'], sent!['req_id']);
    controller.add(PeerControlEvent(
      peerId: 'peer-1',
      data: <String, dynamic>{
        'type': 'peer_busy',
        'request_id': 'another-frame',
        'code': 'host_busy',
        'message': '主机正忙',
      },
    ));
    controller.add(PeerControlEvent(
      peerId: 'peer-1',
      data: <String, dynamic>{
        'type': 'pouch',
        'op': 'result',
        'v': 4,
        'req_id': sent!['req_id'],
        'data': <String, dynamic>{
          'entries': <dynamic>[],
          'next_cursor': null,
        },
      },
    ));
    expect((await pending).entries, isEmpty);
    await controller.close();
  });
}

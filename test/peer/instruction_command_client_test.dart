import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/services/peer_connection.dart';
import 'package:shepaw/services/instruction_command_client.dart';

void main() {
  setUp(() {
    InstructionCommandClient.debugReset();
    InstructionCommandClient.debugHostPeerIdOverride = 'peer-1';
    InstructionCommandClient.debugConnectedOverride = true;
    InstructionCommandClient.debugUuidSequential = true;
  });

  tearDown(() {
    InstructionCommandClient.debugReset();
  });

  Future<String> startCall(
    Future<Map<String, dynamic>> Function() start,
    List<Map<String, dynamic>> sent,
  ) async {
    InstructionCommandClient.debugSendControlOverride = (peerId, frame) async {
      sent.add(frame);
      return true;
    };
    unawaited(start());
    await Future<void>.delayed(Duration.zero);
    expect(sent, hasLength(1));
    expect(sent.single['type'], 'cmd.call');
    expect(sent.single['peerId'], isNull);
    return sent.single['call_id'] as String;
  }

  test('default timeout matches the Hub 30s command deadline', () {
    expect(
      InstructionCommandClient.defaultTimeout,
      const Duration(seconds: 30),
    );
  });

  test('cmd.call allowlist admits cmd.result (and request type)', () {
    expect(PeerConnection.isControlFrameType('cmd.result'), isTrue);
    expect(PeerConnection.isControlFrameType('cmd.call'), isTrue);
  });

  test('pending future completes on matching cmd.result', () async {
    final sent = <Map<String, dynamic>>[];
    final client = InstructionCommandClient.instance;
    late Future<Map<String, dynamic>> future;
    final callId = await startCall(() {
      future = client.call(
        'instructions.list',
        args: const {'owner': 'agent-a'},
      );
      return future;
    }, sent);

    expect(client.pendingCount, 1);
    expect(sent.single['command'], 'instructions.list');
    expect(sent.single['args'], {'owner': 'agent-a'});
    client.handleResult({
      'type': 'cmd.result',
      'call_id': callId,
      'ok': true,
      'data': {
        'ok': true,
        'count': 0,
        'instructions': [],
      },
    });
    final data = await future;
    expect(data['count'], 0);
    expect(client.pendingCount, 0);
  });

  test('outer ok:false error frame completes pending future with an error',
      () async {
    final sent = <Map<String, dynamic>>[];
    final client = InstructionCommandClient.instance;
    late Future<Map<String, dynamic>> future;
    final callId = await startCall(() {
      future = client.call('instructions.get');
      return future;
    }, sent);

    client.handleResult({
      'type': 'cmd.result',
      'call_id': callId,
      'ok': false,
      'data': null,
      'error': {
        'code': 'instructions_error',
        'message': '没有这条指令: x',
        'retryable': false,
      },
    });
    await expectLater(
      future,
      throwsA(
        isA<InstructionCommandException>()
            .having((e) => e.code, 'code', 'instructions_error')
            .having((e) => e.message, 'message', contains('没有这条指令')),
      ),
    );
    expect(client.pendingCount, 0);
  });

  test('Hub business error codes reach the caller unchanged', () async {
    for (final code in <String>['not_found', 'already_exists', 'retryable']) {
      final sent = <Map<String, dynamic>>[];
      final client = InstructionCommandClient.instance;
      late Future<Map<String, dynamic>> future;
      final callId = await startCall(() {
        future = client.call('instructions.save');
        return future;
      }, sent);
      client.handleResult({
        'type': 'cmd.result',
        'call_id': callId,
        'ok': false,
        'error': {
          'code': code,
          'message': 'hub $code',
          'retryable': code == 'retryable',
        },
      });
      await expectLater(
        future,
        throwsA(
          isA<InstructionCommandException>()
              .having((e) => e.code, 'code', code)
              .having((e) => e.retryable, 'retryable', code == 'retryable'),
        ),
      );
      InstructionCommandClient.debugUuidSeq = 0;
    }
  });

  test('late or unknown cmd.result is ignored', () async {
    final sent = <Map<String, dynamic>>[];
    final client = InstructionCommandClient.instance;
    late Future<Map<String, dynamic>> future;
    final callId = await startCall(() {
      future = client.call('instructions.list');
      return future;
    }, sent);

    client.handleResult({
      'type': 'cmd.result',
      'call_id': 'other-call',
      'ok': true,
      'data': {'ok': true},
    });
    expect(client.pendingCount, 1);
    client.handleResult({
      'type': 'cmd.result',
      'call_id': callId,
      'ok': true,
      'data': {'ok': true},
    });
    await future;
    client.handleResult({
      'type': 'cmd.result',
      'call_id': callId,
      'ok': true,
      'data': {'ok': true},
    });
    expect(client.pendingCount, 0);
  });

  test('pending call times out when Hub never replies', () async {
    final sent = <Map<String, dynamic>>[];
    InstructionCommandClient.debugSendControlOverride = (peerId, frame) async {
      sent.add(frame);
      return true;
    };
    final client = InstructionCommandClient.instance;
    final future = client.call(
      'instructions.list',
      timeout: const Duration(milliseconds: 10),
    );
    await expectLater(
      future,
      throwsA(isA<InstructionCommandUnavailable>()),
    );
    expect(client.pendingCount, 0);
  });

  test('no active host peer falls back to unavailable', () async {
    InstructionCommandClient.debugHostPeerIdOverride = '';
    await expectLater(
      InstructionCommandClient.instance.call('instructions.list'),
      throwsA(isA<InstructionCommandUnavailable>()),
    );
    expect(InstructionCommandClient.instance.pendingCount, 0);
  });
}

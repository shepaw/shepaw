import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/services/peer_agent_client_service.dart';

void main() {
  final svc = PeerAgentClientService.instance;

  tearDown(() {
    svc.debugSendControlOverride = null;
  });

  test('both diag snapshot frames are on the control-frame allowlist', () {
    final source =
        File('lib/peer/services/peer_connection.dart').readAsStringSync();
    expect(source, contains("'diag_snapshot_req'"));
    expect(source, contains("'diag_snapshot_resp'"));
  });

  test('sends diag_snapshot_req and resolves on the matching resp', () async {
    Map<String, dynamic>? sent;
    svc.debugSendControlOverride = (peerId, json) async {
      sent = Map<String, dynamic>.from(json);
      Future.microtask(() {
        svc.debugInjectControlForTest(
          'diag_snapshot_resp',
          {
            'request_id': json['request_id'],
            'ok': true,
            'parts': {
              'hub_log.txt': '2026-11-18T00:00:00.000Z INFO ok',
              'turns_index.json': '{}',
            },
          },
          peerId: peerId,
        );
      });
      return true;
    };

    final parts = await svc.requestDiagnosticSnapshot(
      peerId: 'peer-test',
      channelId: 'ch-1',
      sinceMins: 60,
    );

    expect(sent, isNotNull);
    expect(sent!['type'], 'diag_snapshot_req');
    expect(sent!['channel_id'], 'ch-1');
    expect(sent!['since_mins'], 60);
    expect(sent!['max_bytes'], 262144);
    expect(sent!['request_id'], isA<String>());
    expect(parts, isNotNull);
    expect(parts!['hub_log.txt'], contains('INFO ok'));
  });

  test('old host that never answers times out cleanly to null', () async {
    svc.debugSendControlOverride = (_, __) async => true;
    final parts = await svc.requestDiagnosticSnapshot(
      peerId: 'peer-test',
      timeout: const Duration(milliseconds: 60),
    );
    expect(parts, isNull);
  });

  test('send failure and mismatched response leave no pending waiter',
      () async {
    // 发送直接失败
    svc.debugSendControlOverride = (_, __) async => false;
    expect(await svc.requestDiagnosticSnapshot(peerId: 'peer-test'), isNull);
    expect(svc.diagSnapshotWaiterCountForTest, 0);

    // 发送抛异常也必须返回 null，不能把异常/等待位漏给出包流程
    svc.debugSendControlOverride = (_, __) async => throw StateError('socket');
    expect(await svc.requestDiagnosticSnapshot(peerId: 'peer-test'), isNull);
    expect(svc.diagSnapshotWaiterCountForTest, 0);

    // 迟到的、request_id 对不上的回包不能完成等待位
    svc.debugSendControlOverride = (_, __) async {
      Future.microtask(() {
        svc.debugInjectControlForTest('diag_snapshot_resp', {
          'request_id': 'some-other-id',
          'ok': true,
          'parts': {'hub_log.txt': 'stale'},
        });
      });
      return true;
    };
    expect(
      await svc.requestDiagnosticSnapshot(
        peerId: 'peer-test',
        timeout: const Duration(milliseconds: 80),
      ),
      isNull,
    );
    expect(svc.diagSnapshotWaiterCountForTest, 0);
  });

  test('ok:false or missing parts resolves to null', () async {
    svc.debugSendControlOverride = (peerId, json) async {
      Future.microtask(() {
        svc.debugInjectControlForTest(
          'diag_snapshot_resp',
          {
            'request_id': json['request_id'],
            'ok': false,
            'reason': 'artifacts unavailable',
          },
          peerId: peerId,
        );
      });
      return true;
    };
    expect(await svc.requestDiagnosticSnapshot(peerId: 'peer-test'), isNull);
  });
}

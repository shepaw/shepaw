import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/services/hub_uplink_service.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';

Map<String, dynamic> _summary(String fp) => {
      'id': 'up_$fp',
      'host_fingerprint': fp,
      'host_name': '主机 $fp',
      'enabled': true,
      'online': true,
      'transport': fp == 'fpB' ? 'channel' : 'local',
      'active_turns': fp == 'fpB' ? 2 : 0,
      'mode': fp == 'fpB' ? 'managed' : 'share',
      'capabilities': ['agents'],
      'share_all_agents': false,
      'shared_agents': ['a1'],
      'share_resume': true,
      'share_soul': false,
      'archive_external': false,
      'max_concurrency': 2,
      'joined_at_ms': 1764900000000,
    };

void main() {
  test('frame builders only carry the fields the host reads', () {
    expect(HubUplinkService.listFrame(requestId: 'r0'), {
      'type': 'uplink_list_req',
      'request_id': 'r0',
    });
    expect(
      HubUplinkService.joinFrame(
        link: 'shepaw://peer?...',
        sharedAgents: const ['a1'],
        maxConcurrency: 4,
        hostName: '  公司主力机  ',
        requestId: 'r1',
      ),
      {
        'type': 'uplink_join_req',
        'request_id': 'r1',
        'link': 'shepaw://peer?...',
        'mode': 'share',
        'shared_agents': ['a1'],
        'share_all_agents': false,
        'max_concurrency': 4,
        'host_name': '公司主力机',
      },
    );
    expect(
      HubUplinkService.updateFrame(
        hostFingerprint: 'fpB',
        enabled: false,
        shareSoul: true,
      ),
      {
        'type': 'uplink_update_req',
        'host_fingerprint': 'fpB',
        'enabled': false,
        'share_soul': true,
      },
    );
    expect(HubUplinkService.removeFrame('fpB'), {
      'type': 'uplink_remove_req',
      'host_fingerprint': 'fpB',
    });
    expect(HubUplinkService.joinFrame(link: '', hostName: '   ')['host_name'],
        isNull);
  });

  test('list correlates request_id and publishes a new status', () async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    final sent = <Map<String, dynamic>>[];
    final pushed = <List<String>>[];
    final service = HubUplinkService(
      events: bus.stream,
      hostId: () async => 'hostA',
      send: (peerId, frame) async {
        sent.add(frame);
        // 别的请求的回包先到，不能被误认领。
        bus.add(PeerControlEvent(
          peerId: peerId,
          data: {
            'type': HubUplinkService.listResponseType,
            'request_id': 'someone-else',
            'ok': true,
            'uplinks': [_summary('wrong')],
          },
        ));
        bus.add(PeerControlEvent(
          peerId: peerId,
          data: {
            'type': HubUplinkService.listResponseType,
            'request_id': frame['request_id'],
            'ok': true,
            'uplinks': [_summary('fpA'), _summary('fpB')],
          },
        ));
        return true;
      },
    );
    final sub = service.changes.listen(
      (list) => pushed.add(list.map((u) => u.hostFingerprint).toList()),
    );
    final list = await service.list();
    expect(sent.single['type'], 'uplink_list_req');
    expect(sent.single['request_id'], isA<String>());
    expect(list.map((u) => u.hostFingerprint), ['fpA', 'fpB']);
    expect(service.uplinks.value.map((u) => u.transportLabel),
        ['局域网', '隧道']);
    expect(service.uplinks.value.last.isManaged, isTrue);
    expect(service.lastError, isNull);
    await pumpEventQueue();
    expect(pushed, [
      ['fpA', 'fpB']
    ]);
    await sub.cancel();
    await service.dispose();
    await bus.close();
  });

  test('join/update/remove send the right frames and take the response list',
      () async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    final sent = <Map<String, dynamic>>[];
    final service = HubUplinkService(
      events: bus.stream,
      hostId: () async => 'hostA',
      send: (peerId, frame) async {
        sent.add(frame);
        bus.add(PeerControlEvent(
          peerId: peerId,
          data: {
            'type': frame['type'].toString().replaceFirst('_req', '_resp'),
            'request_id': frame['request_id'],
            'ok': true,
            'host_fingerprint': frame['host_fingerprint'] ?? 'fpNew',
            'uplinks': [_summary('fpNew')],
          },
        ));
        return true;
      },
    );

    final joined = await service.join(
      link: 'shepaw://peer?...',
      mode: 'managed',
      shareAllAgents: true,
      maxConcurrency: 3,
    );
    expect(joined.ok, isTrue);
    expect(joined.hostFingerprint, 'fpNew');
    expect(joined.uplinks.single.hostFingerprint, 'fpNew');
    expect(sent.last['type'], 'uplink_join_req');
    expect(sent.last['mode'], 'managed');
    expect(sent.last['share_all_agents'], isTrue);
    expect(sent.last['max_concurrency'], 3);

    final updated =
        await service.update('fpNew', archiveExternal: true, shareSoul: false);
    expect(updated.ok, isTrue);
    expect(sent.last['type'], 'uplink_update_req');
    expect(sent.last['host_fingerprint'], 'fpNew');
    expect(sent.last['archive_external'], isTrue);
    expect(sent.last['share_soul'], isFalse);

    final removed = await service.remove('fpNew');
    expect(removed.ok, isTrue);
    expect(sent.last['type'], 'uplink_remove_req');
    expect(sent.map((f) => f['type']), [
      'uplink_join_req',
      'uplink_update_req',
      'uplink_remove_req',
    ]);
    await service.dispose();
    await bus.close();
  });

  test('failed responses and missing hosts are not silent successes', () async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    final service = HubUplinkService(
      events: bus.stream,
      hostId: () async => 'hostA',
      responseTimeout: const Duration(milliseconds: 20),
      send: (peerId, frame) async {
        if (frame['type'] == 'uplink_join_req') {
          bus.add(PeerControlEvent(
            peerId: peerId,
            data: {
              'type': 'uplink_join_resp',
              'request_id': frame['request_id'],
              'ok': false,
              'error': 'cannot mount a host onto itself',
            },
          ));
          return true;
        }
        return false; // 模拟发不出去
      },
    );
    final joined = await service.join(link: 'x');
    expect(joined.ok, isFalse);
    expect(joined.error, 'cannot mount a host onto itself');
    expect((await service.update('fp', enabled: false)).error, '主机没有回应');
    expect((await service.remove('fp')).ok, isFalse);
    expect(service.uplinks.value, isEmpty);

    final offline = HubUplinkService(
      events: bus.stream,
      hostId: () async => '',
      send: (peerId, frame) async => true,
    );
    expect(await offline.list(), isEmpty);
    expect(offline.lastError, '没有连上主机');
    expect((await offline.join(link: 'x')).error, '没有连上主机');
    await service.dispose();
    await offline.dispose();
    await bus.close();
  });

  test('a status push replaces the list; the first response is not lost',
      () async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    final service = HubUplinkService(
      events: bus.stream,
      hostId: () async => 'hostA',
      send: (peerId, frame) async {
        bus.add(PeerControlEvent(
          peerId: peerId,
          data: {
            'type': 'uplink_list_resp',
            'request_id': frame['request_id'],
            'ok': true,
            'uplinks': [_summary('fpA')],
          },
        ));
        return true;
      },
    );
    expect((await service.list()).single.hostFingerprint, 'fpA');
    bus.add(PeerControlEvent(
      peerId: 'hostA',
      data: {
        'type': 'uplink_status_changed',
        'uplinks': [
          _summary('fpA'),
          {
            ..._summary('fpB'),
            'online': false,
            'transport': 'offline',
            'active_turns': 0,
          },
        ],
      },
    ));
    await pumpEventQueue();
    expect(service.uplinks.value.map((u) => u.hostFingerprint),
        ['fpA', 'fpB']);
    expect(service.uplinks.value.last.transportLabel, '离线');
    // 别的连接来的同名推送不进这份名单。
    bus.add(PeerControlEvent(
      peerId: 'otherHost',
      data: {
        'type': 'uplink_status_changed',
        'uplinks': [],
      },
    ));
    await pumpEventQueue();
    expect(service.uplinks.value, hasLength(2));
    await service.dispose();
    await bus.close();
  });
}

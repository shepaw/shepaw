import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/add_agent_instance_logic.dart';
import 'package:shepaw/peer/models/paired_peer.dart';
import 'package:shepaw/peer/screens/add_agent_instance_screen.dart';
import 'package:shepaw/peer/screens/peer_settings_screen.dart';

void main() {
  group('worker_policy_set_req', () {
    test('帧字段按协议约定发给本机主机', () {
      final frame = buildWorkerPolicySetRequest(
        requestId: 'req-1',
        nodeId: 'fp-1',
        pouchAccess: WorkerPouchAccess.scoped,
      );
      expect(frame, {
        'type': 'worker_policy_set_req',
        'request_id': 'req-1',
        'node_id': 'fp-1',
        'pouch_access': 'scoped',
      });
    });

    test('未知策略退回默认，不把脏值发给主机', () {
      final frame = buildWorkerPolicySetRequest(
        requestId: 'req-1',
        nodeId: 'fp-1',
        pouchAccess: 'everything',
      );
      expect(frame['pouch_access'], WorkerPouchAccess.standard);
    });

    test('三个选项就是协议里的三种取值', () {
      expect(
        [for (final option in kWorkerPouchAccessOptions) option.value],
        WorkerPouchAccess.values,
      );
    });

    test('策略改成功后刷通讯录快照，没注册或刷失败都不影响已生效的策略', () async {
      var refreshes = 0;
      await refreshDirectoryAfterPolicyChange(
        registered: true,
        refresh: () async => refreshes++,
      );
      expect(refreshes, 1);

      await refreshDirectoryAfterPolicyChange(
        registered: false,
        refresh: () async => refreshes++,
      );
      expect(refreshes, 1, reason: '没注册时不该调刷新');

      await refreshDirectoryAfterPolicyChange(
        registered: true,
        refresh: () async => throw StateError('刷新失败'),
      );
    });

    test('只认对应连接、对应 request_id 的回包', () {
      const base = <String, dynamic>{
        'type': 'worker_policy_set_resp',
        'request_id': 'req-1',
        'ok': true,
        'node_id': 'fp-1',
        'pouch_access': 'none',
      };
      bool matches({
        Map<String, dynamic> frame = base,
        String peerId = 'host-1',
        String hostPeerId = 'host-1',
        String requestId = 'req-1',
      }) =>
          matchesWorkerPolicySetResponse(
            frame: frame,
            peerId: peerId,
            hostPeerId: hostPeerId,
            requestId: requestId,
          );
      expect(matches(), isTrue);
      expect(matches(peerId: 'other-host'), isFalse);
      expect(matches(requestId: 'req-2'), isFalse);
      expect(matches(frame: {...base, 'type': 'uplink_list_resp'}), isFalse);
      expect(matches(frame: {...base, 'ok': false}), isTrue); // 失败回包也要收口
    });
  });

  group('新建 Agent 的节点名单', () {
    AgentTarget target(String key, {String? nodeId, bool online = true}) =>
        AgentTarget(
          peerId: 'host-1',
          nodeId: nodeId,
          name: key,
          online: online,
        );

    test('主机行保留、已有节点按新名单刷新、新节点追加', () {
      final host = target('host');
      final merged = mergeWorkerTargets(
        [host, target('old', nodeId: 'fp-1')],
        [
          target('fresh', nodeId: 'fp-1', online: false),
          target('new', nodeId: 'fp-2'),
        ],
      );
      expect([for (final item in merged) item.key],
          ['host-1', 'host-1@fp-1', 'host-1@fp-2']);
      expect(merged[1].name, 'fresh');
      expect(merged[1].online, isFalse);
      expect(merged[2].name, 'new');
    });

    test('能力位被撤掉 / 节点消失时不再出现在选项里', () {
      final merged = mergeWorkerTargets(
        [target('host'), target('gone', nodeId: 'fp-1')],
        const <AgentTarget>[],
      );
      expect([for (final item in merged) item.key], ['host-1']);
    });
  });
}

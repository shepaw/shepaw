import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/agent_node.dart';
import 'package:shepaw/peer/models/paired_peer.dart';
import 'package:shepaw/peer/models/pairing_payload.dart';
import 'package:shepaw/services/device_node/device_hello.dart';

PairedPeer _peer({
  String? role,
  String? form,
  String? platform,
  PeerPairingRole? pairing,
  List<String>? capabilities,
  String? pouchAccess,
  String? hostMode,
}) =>
    PairedPeer(
      id: 'p1',
      deviceName: 'box',
      deviceId: 'd1',
      publicKey: Uint8List(32),
      fingerprint: 'abcd',
      pairedAt: 1,
      pairingRole: pairing,
      nodeRole: role,
      form: form,
      platform: platform,
      capabilities: capabilities ?? const [],
      pouchAccess: pouchAccess ?? WorkerPouchAccess.standard,
      hostMode: hostMode,
    );

void main() {
  group('PairedPeer 身份', () {
    test('旧数据当作客户端，形态按平台推断', () {
      expect(_peer().effectiveRole, NodeRole.client);
      expect(_peer().effectiveForm, DeviceForm.desktop);
      expect(_peer(platform: 'android').effectiveForm, DeviceForm.mobile);
      expect(_peer(platform: 'iOS').effectiveForm, DeviceForm.mobile);
    });

    test('工作节点默认是服务器形态', () {
      final peer = _peer(role: NodeRole.worker, platform: 'linux');
      expect(peer.effectiveRole, NodeRole.worker);
      expect(peer.effectiveForm, DeviceForm.server);
    });

    test('不认识的取值退回推断', () {
      final peer = _peer(role: 'boss', form: 'tablet', platform: 'ios');
      expect(peer.effectiveRole, NodeRole.client);
      expect(peer.effectiveForm, DeviceForm.mobile);
    });

    test('主机名单里的 role/form/platform 能读回来', () {
      final json = _peer(role: NodeRole.host, form: 'server', platform: 'linux')
          .toJson();
      expect(json['role'], 'host');
      final back = PairedPeer.fromJson(json);
      expect(back.effectiveRole, NodeRole.host);
      expect(back.effectiveForm, DeviceForm.server);
      expect(back.platform, 'linux');
    });

    test('只有主机能登录储物袋，工作节点和客户端都不算', () {
      expect(_peer(role: NodeRole.host).isHost, isTrue);
      expect(
        _peer(role: NodeRole.worker, pairing: PeerPairingRole.initiator).isHost,
        isFalse,
      );
      expect(
        _peer(role: NodeRole.client, pairing: PeerPairingRole.initiator).isHost,
        isFalse,
      );
      expect(_peer(pairing: PeerPairingRole.initiator).isHost, isTrue);
      expect(_peer(pairing: PeerPairingRole.responder).isHost, isFalse);
      expect(_peer().isHost, isFalse);
    });

    test('空字符串当作没给', () {
      final json = _peer().toJson()..['role'] = ' ';
      expect(PairedPeer.fromJson(json).nodeRole, isNull);
    });
  });

  group('能力与储物袋策略', () {
    test('老工作节点（没有 capabilities）按全托管兜底', () {
      final peer = _peer(role: NodeRole.worker);
      expect(peer.capabilities, isEmpty);
      expect(peer.effectiveCapabilities, NodeCapabilities.legacyDefaults);
      expect(peer.canHostAgents, isTrue);
      expect(peer.canManageAgents, isTrue);
      expect(peer.canBrowseFs, isTrue);
      expect(peer.canControlEngine, isTrue);
      expect(peer.canExecCmd, isTrue);
      expect(peer.pouchAccess, WorkerPouchAccess.standard);
      expect(peer.hostMode, isNull);
    });

    test('老主机 / 老配对数据也按全托管兜底', () {
      expect(_peer(role: NodeRole.host).canManageAgents, isTrue);
      expect(_peer(pairing: PeerPairingRole.initiator).canManageAgents, isTrue);
    });

    test('客户端没有能力位就是没有能力位', () {
      final peer = _peer(role: NodeRole.client);
      expect(peer.effectiveCapabilities, isEmpty);
      expect(peer.canHostAgents, isFalse);
      expect(peer.canManageAgents, isFalse);
      expect(peer.canBrowseFs, isFalse);
      expect(peer.canControlEngine, isFalse);
      expect(peer.canExecCmd, isFalse);
    });

    test('只共享 Agent 的工作节点逐项关闭入口', () {
      final peer = _peer(
        role: NodeRole.worker,
        capabilities: const [NodeCapabilities.agents],
      );
      expect(peer.canHostAgents, isTrue);
      expect(peer.canManageAgents, isFalse);
      expect(peer.canBrowseFs, isFalse);
      expect(peer.canControlEngine, isFalse);
      expect(peer.canExecCmd, isFalse);
    });

    test('名册帧里的新字段（数组）能读回来', () {
      final json = _peer(role: NodeRole.worker).toJson()
        ..addAll({
          'capabilities': <dynamic>[
            NodeCapabilities.agents,
            NodeCapabilities.manage,
            42,
            '  ',
          ],
          'pouch_access': WorkerPouchAccess.scoped,
          'host_mode': 'lite',
          'state': 'connected',
        });
      final back = PairedPeer.fromJson(json);
      expect(back.capabilities, [
        NodeCapabilities.agents,
        NodeCapabilities.manage,
      ]);
      expect(back.pouchAccess, WorkerPouchAccess.scoped);
      expect(back.hostMode, 'lite');
      expect(back.canManageAgents, isTrue);
      expect(back.canControlEngine, isFalse);
    });

    test('缺字段 / 脏字段退回安全默认值', () {
      final json = _peer(role: NodeRole.worker).toJson()
        ..addAll({
          'capabilities': 'not json',
          'pouch_access': 'superuser',
          'host_mode': 'bogus',
        });
      final back = PairedPeer.fromJson(json);
      expect(back.capabilities, isEmpty);
      expect(back.pouchAccess, WorkerPouchAccess.standard);
      expect(back.hostMode, isNull);
      expect(back.canManageAgents, isTrue);
    });

    test('toJson / copyWith 保留新字段，DB 行的 JSON 字符串也读得回来', () {
      final peer = _peer(
        role: NodeRole.worker,
        capabilities: const [
          NodeCapabilities.agents,
          NodeCapabilities.fsBrowse
        ],
        pouchAccess: WorkerPouchAccess.none,
        hostMode: 'full',
      );
      final json = peer.toJson();
      expect(json['capabilities'], '["agents","fs_browse"]');
      expect(json['pouch_access'], WorkerPouchAccess.none);
      expect(json['host_mode'], 'full');
      final back = PairedPeer.fromJson(json);
      expect(back.capabilities, peer.capabilities);
      expect(back.pouchAccess, peer.pouchAccess);
      expect(back.hostMode, peer.hostMode);
      expect(back.canBrowseFs, isTrue);
      expect(back.canManageAgents, isFalse);

      final changed = peer.copyWith(
        capabilities: const [NodeCapabilities.manage],
        pouchAccess: WorkerPouchAccess.scoped,
        hostMode: 'lite',
      );
      expect(changed.capabilities, [NodeCapabilities.manage]);
      expect(changed.pouchAccess, WorkerPouchAccess.scoped);
      expect(changed.hostMode, 'lite');
      expect(peer.capabilities,
          [NodeCapabilities.agents, NodeCapabilities.fsBrowse]);
      expect(peer.copyWith().pouchAccess, WorkerPouchAccess.none);
    });

    test('默认字段不进 toJson，老 DB 表没有新列也能落盘', () {
      final json = _peer().toJson();
      expect(json.containsKey('capabilities'), isFalse);
      expect(json.containsKey('pouch_access'), isFalse);
      expect(json.containsKey('host_mode'), isFalse);
    });

    test('策略取值白名单', () {
      expect(WorkerPouchAccess.normalize(null), WorkerPouchAccess.standard);
      expect(WorkerPouchAccess.normalize(' scoped '), WorkerPouchAccess.scoped);
      expect(WorkerPouchAccess.normalize(7), WorkerPouchAccess.standard);
      expect(WorkerPouchAccess.values, [
        WorkerPouchAccess.standard,
        WorkerPouchAccess.scoped,
        WorkerPouchAccess.none,
      ]);
    });
  });

  group('配对载荷', () {
    test('请求带上客户端身份', () {
      final request = PairingRequest(
        pairingCode: 'ABCD2345',
        deviceName: 'phone',
        deviceId: 'dev',
        timestamp: 1,
        role: NodeRole.client,
        form: DeviceForm.mobile,
        platform: 'android',
      );
      final back = PairingRequest.fromBytes(request.toBytes());
      expect(back.role, 'client');
      expect(back.form, 'mobile');
      expect(back.platform, 'android');
    });

    test('主机回包里的 role 能读到，旧回包没有', () {
      final response = PairingResponse.fromJson({
        'accepted': true,
        'device_name': 'hub',
        'device_id': 'fp',
        'peer_id': 'p',
        'role': 'host',
        'platform': 'macos',
      });
      expect(response.role, 'host');
      expect(response.platform, 'macos');
      final old = PairingResponse.fromJson({
        'accepted': true,
        'device_name': 'hub',
        'device_id': 'fp',
        'peer_id': 'p',
      });
      expect(old.role, isNull);
      expect(old.toJson().containsKey('role'), isFalse);
    });
  });

  group('device.hello', () {
    test('只报本平台有执行器的命令', () {
      final frame = DeviceHello.frame(
        deviceId: 'dev',
        name: 'Mac',
        platform: 'macos',
        platformTools: {'system_info', 'shell_exec', 'not_a_command'},
      );
      expect(frame['type'], 'device.hello');
      expect(frame['role'], 'client');
      expect(frame['form'], 'desktop');
      expect(frame['capabilities'], ['os.command.exec', 'os.command.sysinfo']);
    });

    test('手机报移动形态', () {
      final frame = DeviceHello.frame(
        deviceId: 'dev',
        name: 'Phone',
        platform: 'ios',
        platformTools: const {},
      );
      expect(frame['form'], 'mobile');
      expect(frame['capabilities'], isEmpty);
    });
  });

  group('AgentNodeInfo', () {
    test('工作节点 Agent 带节点信息', () {
      final node = AgentNodeInfo.fromAgentListEntry({
        'node_id': 'fc57',
        'node_name': 'gpu-box',
        'node_role': 'worker',
        'online': false,
      });
      expect(node.onWorker, isTrue);
      expect(node.online, isFalse);
      expect(node.toMetadata(), {
        'node_id': 'fc57',
        'node_name': 'gpu-box',
        'node_role': 'worker',
        'online': false,
      });
      expect(AgentNodeInfo.fromMetadata(node.toMetadata()).nodeId, 'fc57');
    });

    test('没有节点字段时是主机上的在线 Agent', () {
      final node = AgentNodeInfo.fromAgentListEntry({'id': 'a'});
      expect(node.onWorker, isFalse);
      expect(node.online, isTrue);
      expect(AgentNodeInfo.fromMetadata(null).online, isTrue);
    });
  });
}

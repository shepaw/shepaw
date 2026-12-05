import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/uplink.dart';

Map<String, dynamic> _summary({
  String id = 'up_01',
  String fp = 'a1b2c3d4e5f67890',
  Map<String, dynamic>? extra,
}) =>
    {
      'id': id,
      'host_fingerprint': fp,
      'host_name': '公司主力机',
      'enabled': true,
      'online': true,
      'transport': 'local',
      'active_turns': 3,
      'mode': 'share',
      'capabilities': ['agents'],
      'share_all_agents': false,
      'shared_agents': ['claude-ios', 'codex-qa'],
      'share_resume': true,
      'share_soul': false,
      'archive_external': false,
      'max_concurrency': 2,
      'local_endpoint': 'ws://192.168.1.10:18793/peer/ws',
      'channel_endpoint': 'wss://channel.example.com/peer/ws',
      'joined_at_ms': 1764900000000,
      ...?extra,
    };

void main() {
  test('a full summary round-trips through fromJson/toJson', () {
    final uplink = Uplink.fromJson(_summary());
    expect(uplink.id, 'up_01');
    expect(uplink.hostFingerprint, 'a1b2c3d4e5f67890');
    expect(uplink.hostName, '公司主力机');
    expect(uplink.enabled, isTrue);
    expect(uplink.online, isTrue);
    expect(uplink.transport, 'local');
    expect(uplink.activeTurns, 3);
    expect(uplink.mode, 'share');
    expect(uplink.capabilities, ['agents']);
    expect(uplink.shareAllAgents, isFalse);
    expect(uplink.sharedAgents, ['claude-ios', 'codex-qa']);
    expect(uplink.shareResume, isTrue);
    expect(uplink.shareSoul, isFalse);
    expect(uplink.archiveExternal, isFalse);
    expect(uplink.maxConcurrency, 2);
    expect(uplink.localEndpoint, 'ws://192.168.1.10:18793/peer/ws');
    expect(uplink.channelEndpoint, 'wss://channel.example.com/peer/ws');
    expect(uplink.joinedAtMs, 1764900000000);
    expect(Uplink.fromJson(uplink.toJson()).toJson(), uplink.toJson());
  });

  test('old hosts and junk fields fall back to safe defaults', () {
    final uplink = Uplink.fromJson(const {
      'id': 'up_1',
      'host_fingerprint': 'fp',
      'enabled': 'yes',
      'online': 1,
      'active_turns': '4',
      'capabilities': ['agents', 7, '  ', null],
      'shared_agents': 'not a list',
      'share_resume': null,
      'share_soul': 1,
      'max_concurrency': 2.9,
      'local_endpoint': '  ',
      'joined_at_ms': 'soon',
    });
    expect(uplink.enabled, isTrue);
    expect(uplink.online, isFalse);
    expect(uplink.transport, 'offline');
    expect(uplink.activeTurns, 0);
    expect(uplink.capabilities, ['agents']);
    expect(uplink.sharedAgents, isEmpty);
    expect(uplink.shareResume, isTrue);
    expect(uplink.shareSoul, isFalse);
    expect(uplink.maxConcurrency, 2);
    expect(uplink.localEndpoint, isNull);
    expect(uplink.channelEndpoint, isNull);
    expect(uplink.joinedAtMs, isNull);
    expect(uplink.mode, 'share');
    expect(uplink.transportLabel, '离线');

    expect(Uplink.tryParse(null), isNull);
    expect(Uplink.tryParse(17), isNull);
    expect(Uplink.tryParse(const {}), isNull);
    expect(Uplink.tryParse(const {'id': 'up_2'}), isNotNull);
    expect(Uplink.listFromJson('not a list'), isEmpty);
    expect(Uplink.listFromResponse(null), isEmpty);
    expect(Uplink.listFromResponse(const {'uplinks': 'bad'}), isEmpty);
    expect(Uplink.listFromResponse(
      const {
        'uplinks': [
          null,
          {},
          {'unknown': true},
        ],
      },
    ), isEmpty);
  });

  test('list parsing keeps valid items and skips unusable ones', () {
    final list = Uplink.listFromResponse({
      'uplinks': [_summary(), {'host_fingerprint': 'fpB'}, 42, null],
    });
    expect(list, hasLength(2));
    expect(list.last.hostFingerprint, 'fpB');
    expect(list.last.id, '');
    expect(list.last.displayName, 'fpB');
  });

  test('getters and copyWith cover mode, capability and nullable fields', () {
    final uplink = Uplink.fromJson(_summary());
    expect(uplink.isManaged, isFalse);
    expect(uplink.canManage, isFalse);
    expect(uplink.hasCapability('agents'), isTrue);
    expect(uplink.hasCapability('manage'), isFalse);
    expect(uplink.transportLabel, '局域网');
    expect(uplink.modeLabel, '仅共享 Agent');
    expect(uplink.exportsAgent('claude-ios'), isTrue);
    expect(uplink.exportsAgent('other'), isFalse);

    final managed = uplink.copyWith(
      mode: Uplink.managedMode,
      capabilities: const ['agents', 'manage'],
      shareAllAgents: true,
      transport: 'channel',
      localEndpoint: null,
      joinedAtMs: null,
    );
    expect(managed.isManaged, isTrue);
    expect(managed.canManage, isTrue);
    expect(managed.transportLabel, '隧道');
    expect(managed.exportsAgent('anything'), isTrue);
    expect(managed.localEndpoint, isNull);
    expect(managed.joinedAtMs, isNull);
    expect(managed.channelEndpoint, uplink.channelEndpoint);
    // 原对象不变（capabilities / sharedAgents 也不可变）。
    expect(uplink.isManaged, isFalse);
    expect(uplink.localEndpoint, isNotNull);

    final offline = managed.copyWith(enabled: false, online: false);
    expect(offline.enabled, isFalse);
    expect(offline.transportLabel, '隧道');
    expect(offline.modeLabel, '全托管模式');
  });
}

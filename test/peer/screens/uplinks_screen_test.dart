import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/remote_agent.dart';
import 'package:shepaw/peer/screens/peer_connect_tab.dart';
import 'package:shepaw/peer/screens/uplinks_screen.dart';
import 'package:shepaw/peer/services/hub_uplink_service.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/service_locator.dart' show getIt;
import 'package:shepaw/services/she_service.dart';

Map<String, dynamic> _summary() => {
      'id': 'up_1',
      'host_fingerprint': 'a1b2c3d4e5f67890',
      'host_name': '公司主力机',
      'enabled': true,
      'online': true,
      'transport': 'local',
      'active_turns': 3,
      'mode': 'share',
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
  TestWidgetsFlutterBinding.ensureInitialized();

  group('可共享的本机 Agent', () {
    RemoteAgent agent(
      String id, {
      String host = 'hostA',
      ProtocolType protocol = ProtocolType.peer,
      Map<String, dynamic> extra = const {},
    }) =>
        RemoteAgent(
          id: id,
          name: id,
          token: '',
          endpoint: '',
          protocol: protocol,
          connectionType: ConnectionType.websocket,
          status: AgentStatus.online,
          capabilities: const [],
          metadata: {'source_peer_id': host, ...extra},
          createdAt: 0,
          updatedAt: 0,
        );

    test('惜宝、借来的节点 Agent、别的主机 / 旧协议条目都不进勾选列表', () {
      final candidates = [
        agent('a1'),
        agent('a2'),
        agent(SheService.sheId),
        agent('she-renamed', extra: {'is_she': true}),
        agent('proxy', extra: {'remote_agent_id': SheService.sheId}),
        agent('node-a', extra: {'node_id': 'fp-1'}),
        agent('other-host', host: 'hostB'),
        agent('legacy', protocol: ProtocolType.acp),
      ];
      expect(
        shareableLocalAgents(candidates, 'hostA')
            .map((item) => item.id)
            .toList(),
        ['a1', 'a2'],
      );
    });
  });

  testWidgets('the device pairing tab opens the uplink management page',
      (tester) async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    final service = HubUplinkService(
      events: bus.stream,
      hostId: () async => 'hostA',
      send: (peerId, frame) async {
        bus.add(PeerControlEvent(
          peerId: peerId,
          data: {
            'type': HubUplinkService.listResponseType,
            'request_id': frame['request_id'],
            'ok': true,
            'uplinks': [_summary()],
          },
        ));
        return true;
      },
    );
    getIt.registerSingleton<HubUplinkService>(service);
    addTearDown(() async {
      await service.dispose();
      await bus.close();
      await getIt.reset();
    });

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: PeerConnectTab(onPaired: (_) {}),
    ));
    await tester.pumpAndSettle();
    expect(find.text('加入其他主机'), findsOneWidget);
    await tester.tap(find.text('加入其他主机'));
    await tester.pumpAndSettle();

    // 列表由主机的全量回包渲染，页面不做乐观更新。
    expect(find.text('公司主力机'), findsOneWidget);
    expect(find.text('局域网'), findsOneWidget);
    expect(find.text('活跃回合 3'), findsOneWidget);
    expect(find.text('仅共享 Agent'), findsWidgets);
    expect(find.text('全托管模式'), findsOneWidget);
    expect(find.text('暂停'), findsOneWidget);
    expect(find.text('移除'), findsOneWidget);
    expect(find.text('扫码加入'), findsOneWidget);
    expect(find.text('粘贴加入码'), findsOneWidget);
  });
}

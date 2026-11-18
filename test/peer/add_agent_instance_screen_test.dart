import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/peer/models/paired_peer.dart';
import 'package:shepaw/peer/screens/add_agent_instance_screen.dart';
import 'package:shepaw/peer/services/peer_connection.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/storage/pouch_session.dart';

PairedPeer _host(String name) => PairedPeer(
      id: 'host-1',
      deviceName: name,
      deviceId: 'dev-1',
      publicKey: Uint8List(32),
      fingerprint: 'abcd',
      pairedAt: 1,
      nodeRole: NodeRole.host,
    );

void main() {
  setUp(() {
    AddAgentInstanceScreen.debugSkipConnect = true;
    AddAgentInstanceScreen.debugReadSessionOverride = () async => null;
    AddAgentInstanceScreen.debugLoadPeersOverride = () async => const [];
  });

  tearDown(() {
    AddAgentInstanceScreen.debugSkipConnect = false;
    AddAgentInstanceScreen.debugReadSessionOverride = null;
    AddAgentInstanceScreen.debugLoadPeersOverride = null;
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const AddAgentInstanceScreen(),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('没有主机时给出重试和去配对', (tester) async {
    await pump(tester);
    expect(find.text('还没有可用的主机'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.byKey(const ValueKey('add-agent-pair')), findsOneWidget);
    expect(find.text('连不上这台主机'), findsNothing);
  });

  testWidgets('已配对但离线时文案带主机名，并能点连接', (tester) async {
    AddAgentInstanceScreen.debugReadSessionOverride =
        () async => const PouchSession(
              hubUrl: 'http://hub',
              pouchId: 'p1',
              pouchName: '袋',
              hostPeerId: 'host-1',
            );
    AddAgentInstanceScreen.debugLoadPeersOverride = () async => [_host('书房电脑')];
    await pump(tester);
    expect(find.textContaining('书房电脑'), findsWidgets);
    expect(find.text('连接主机'), findsOneWidget);
    expect(find.text('还没有可用的主机'), findsNothing);
  });

  testWidgets('主机恢复后自动刷新名单', (tester) async {
    await pump(tester);
    expect(find.text('还没有可用的主机'), findsOneWidget);

    AddAgentInstanceScreen.debugReadSessionOverride =
        () async => const PouchSession(
              hubUrl: 'http://hub',
              pouchId: 'p1',
              pouchName: '袋',
              hostPeerId: 'host-1',
            );
    AddAgentInstanceScreen.debugLoadPeersOverride = () async => [_host('书房电脑')];
    PeerConnectionManager.instance.debugEmitEvent(PeerConnectionEvent(
      peerId: 'host-1',
      type: PeerConnectionEventType.connected,
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('书房电脑'), findsWidgets);
    expect(find.text('还没有可用的主机'), findsNothing);
  });
}

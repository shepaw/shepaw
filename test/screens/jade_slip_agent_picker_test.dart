import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/remote_agent.dart';
import 'package:shepaw/screens/jade_slip_agent_picker.dart';

void main() {
  testWidgets('选 Agent 是下拉菜单，不画设备名', (tester) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final agent = RemoteAgent(
      id: 'cli',
      name: 'p-shepaw-claude',
      token: 't',
      endpoint: '',
      protocol: ProtocolType.peer,
      connectionType: ConnectionType.http,
      createdAt: now,
      updatedAt: now,
      metadata: const {
        'source_peer_id': 'host',
        'source_peer_name': 'EDENZOU-MB2',
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => Align(
              alignment: Alignment.topRight,
              child: TextButton(
                onPressed: () => showJadeSlipAgentPicker(
                  context,
                  agents: [agent],
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('p-shepaw-claude'), findsOneWidget);
    expect(find.text('EDENZOU-MB2'), findsNothing);
    expect(find.text('本机'), findsNothing);
  });
}

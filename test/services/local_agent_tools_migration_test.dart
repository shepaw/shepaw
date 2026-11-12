import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shepaw/services/local_agent_tools_migration.dart';
import 'package:shepaw/storage/local_store.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/store_protocol.dart';

import '../storage/memory_scope_transport.dart';

void main() {
  test('moves this device tools/agents files into the agent scope', () async {
    final root = await Directory.systemTemp.createTemp('agent-tools-move');
    addTearDown(() => root.delete(recursive: true));
    const device = 'aaaaaaaaaaaaaaaa';
    final source = File(p.join(
      root.path,
      device,
      StoreSpace.tools,
      'agents',
      'agent_1',
      'skills',
      'review.md',
    ));
    await source.parent.create(recursive: true);
    await source.writeAsString('skill body');

    final transport = MemoryScopeTransport();
    final scoped = PouchScopeStore(transport: transport, pouchId: 'pouch');
    final moved = await LocalAgentToolsMigration.moveAgentTools(
      local: LocalStore(root: root),
      scoped: scoped,
      deviceId: device,
    );

    expect(moved, 1);
    expect(source.existsSync(), isFalse);
    final saved = transport.files['agent:agent_1/tools/skills/review.md'];
    expect(saved, Uint8List.fromList('skill body'.codeUnits));
  });
}

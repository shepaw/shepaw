import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/services/device_peers_database.dart';
import 'package:shepaw/services/app_paths.dart';
import 'package:shepaw/storage/pouch_isolation_migration.dart';
import 'package:shepaw/storage/pouch_sqlite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory root;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    root = await Directory.systemTemp.createTemp('pouch_isolation_');
    AppPaths.setRootForTesting(root);
    PouchSqlite.setActivePouchId(null);
    await DevicePeersDatabase.instance.close();
  });

  tearDown(() async {
    PouchSqlite.setActivePouchId(null);
    await DevicePeersDatabase.instance.close();
    AppPaths.setRootForTesting(null);
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('未登录时库还在旧路径，登录后切到袋子目录', () async {
    final unscoped = await PouchSqlite.openPath(PouchSqlite.mainDb);
    expect(unscoped, contains('${Platform.pathSeparator}pouch${Platform.pathSeparator}'));
    expect(unscoped, isNot(contains('${Platform.pathSeparator}pouches${Platform.pathSeparator}')));

    PouchSqlite.setActivePouchId('pouch-a');
    final scoped = await PouchSqlite.openPath(PouchSqlite.mainDb);
    expect(
      scoped,
      endsWith(
        'pouches${Platform.pathSeparator}pouch-a${Platform.pathSeparator}sqlite${Platform.pathSeparator}shepaw.db',
      ),
    );
    expect(() => PouchSqlite.setActivePouchId('../etc'), throwsArgumentError);
  });

  test('旧库的配对进设备库，异主机 agent 不进当前袋子', () async {
    final legacyDir = await PouchSqlite.legacySqliteDirectory();
    final legacy = File('${legacyDir.path}/shepaw.db');
    final db = await openDatabase(legacy.path, version: 1);
    await db.execute('''
      CREATE TABLE paired_peers (
        id TEXT PRIMARY KEY,
        device_name TEXT NOT NULL,
        device_id TEXT NOT NULL,
        public_key TEXT NOT NULL,
        fingerprint TEXT NOT NULL,
        paired_at INTEGER NOT NULL,
        trust_level TEXT NOT NULL DEFAULT 'owner'
      )
    ''');
    await db.insert('paired_peers', {
      'id': 'host-a',
      'device_name': 'A',
      'device_id': 'dev-a',
      'public_key': 'pk',
      'fingerprint': 'fp',
      'paired_at': 1,
    });
    await db.execute(
      'CREATE TABLE agents (id TEXT PRIMARY KEY, metadata TEXT)',
    );
    await db.insert('agents', {
      'id': 'she-builtin-agent-001',
      'metadata': '{"source_peer_id":"host-a"}',
    });
    await db.insert('agents', {
      'id': 'from-b',
      'metadata': '{"source_peer_id":"host-b"}',
    });
    await db.close();

    await PouchIsolationMigration.adopt(pouchId: 'pouch-a', hostPeerId: 'host-a');

    final device = await DevicePeersDatabase.instance.database;
    final peers = await device.query('paired_peers');
    expect(peers.map((row) => row['id']), ['host-a']);
    // 两台主机的 agent 混在一份旧库里，分不开，不承接给任何一边。
    expect(
      await File('${root.path}/shepaw/pouches/pouch-a/sqlite/shepaw.db').exists(),
      isFalse,
    );

    final before = await File(
      '${root.path}/shepaw/pouches/pouch-b/sqlite/shepaw.db',
    ).exists();
    await PouchIsolationMigration.adopt(pouchId: 'pouch-b', hostPeerId: 'host-b');
    expect(before, isFalse);
    expect(
      await File('${root.path}/shepaw/pouches/pouch-b/sqlite/shepaw.db').exists(),
      isFalse,
    );
  });

  test('旧库能认出主机时，不会承接给另一台', () async {
    final legacyDir = await PouchSqlite.legacySqliteDirectory();
    final legacy = File('${legacyDir.path}/shepaw.db');
    final db = await openDatabase(legacy.path, version: 1);
    await db.execute(
      'CREATE TABLE agents (id TEXT PRIMARY KEY, metadata TEXT)',
    );
    await db.execute('''
      CREATE TABLE channels (
        id TEXT PRIMARY KEY,
        type TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE channel_members (
        channel_id TEXT NOT NULL,
        agent_id TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE messages (
        id TEXT PRIMARY KEY,
        channel_id TEXT NOT NULL
      )
    ''');
    await db.insert('agents', {
      'id': 'from-a',
      'metadata': '{"source_peer_id":"host-a"}',
    });
    await db.insert('channels', {'id': 'dm-a', 'type': 'dm'});
    await db.insert('channel_members', {
      'channel_id': 'dm-a',
      'agent_id': 'from-a',
    });
    await db.insert('messages', {'id': 'm1', 'channel_id': 'dm-a'});
    await db.close();

    await PouchIsolationMigration.adopt(
      pouchId: 'pouch-b',
      hostPeerId: 'host-b',
    );
    expect(
      await File('${root.path}/shepaw/pouches/pouch-b/sqlite/shepaw.db').exists(),
      isFalse,
    );

    await PouchIsolationMigration.adopt(
      pouchId: 'pouch-a',
      hostPeerId: 'host-a',
    );
    final scoped = await openDatabase(
      '${root.path}/shepaw/pouches/pouch-a/sqlite/shepaw.db',
    );
    final agents = await scoped.query('agents');
    expect(agents.map((row) => row['id']), ['from-a']);
    final messages = await scoped.query('messages');
    expect(messages.map((row) => row['id']), ['m1']);
    final channels = await scoped.query('channels');
    expect(channels.map((row) => row['id']), ['dm-a']);
    await scoped.close();
  });

  test('设备库并发打开只建一次', () async {
    final first = DevicePeersDatabase.instance.database;
    final second = DevicePeersDatabase.instance.database;
    final opened = await Future.wait([first, second]);
    expect(identical(opened[0], opened[1]), isTrue);
    final peers = await opened[0].query('paired_peers');
    expect(peers, isEmpty);
  });
}

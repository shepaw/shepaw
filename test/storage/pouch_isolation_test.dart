import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shepaw/models/remote_agent.dart';
import 'package:shepaw/peer/models/paired_peer.dart';
import 'package:shepaw/peer/services/device_peers_database.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/peer/services/peer_inflight_turn.dart';
import 'package:shepaw/peer/services/peer_storage_service.dart';
import 'package:shepaw/services/app_paths.dart';
import 'package:shepaw/services/composer_draft_service.dart';
import 'package:shepaw/services/local_database_service.dart';
import 'package:shepaw/services/local_file_storage_service.dart';
import 'package:shepaw/services/session/last_activated_session_store.dart';
import 'package:shepaw/storage/pouch_context_switcher.dart';
import 'package:shepaw/storage/pouch_isolation_migration.dart';
import 'package:shepaw/storage/pouch_login.dart';
import 'package:shepaw/storage/pouch_session.dart';
import 'package:shepaw/storage/pouch_sqlite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory root;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    root = await Directory.systemTemp.createTemp('pouch_isolation_');
    AppPaths.setRootForTesting(root);
    await LocalDatabaseService().close();
    PouchSqlite.setActivePouchId(null);
    PouchChannel.clear();
    PouchContextSwitcher.debugResetForTest();
    PeerConnectionManager.instance.debugResetHostScope();
    PeerStorageService().resetPouchTables();
    await DevicePeersDatabase.instance.close();
  });

  tearDown(() async {
    await LocalDatabaseService().close();
    PouchSqlite.setActivePouchId(null);
    PouchChannel.clear();
    PouchContextSwitcher.debugResetForTest();
    PeerConnectionManager.instance.debugResetHostScope();
    PeerStorageService().resetPouchTables();
    await DevicePeersDatabase.instance.close();
    AppPaths.setRootForTesting(null);
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  PouchSession makeSession({
    required String pouchId,
    required String hostPeerId,
    required String token,
  }) =>
      PouchSession(
        hubUrl: 'ws://127.0.0.1:9999',
        pouchId: pouchId,
        pouchName: pouchId,
        hostPeerId: hostPeerId,
        token: token,
        sessionId: 'sid-$pouchId',
        expiresAtMs: DateTime.now().millisecondsSinceEpoch + 3600000,
      );

  test('未登录时库还在旧路径，登录后切到袋子目录', () async {
    final unscoped = await PouchSqlite.openPath(PouchSqlite.mainDb);
    expect(
      unscoped,
      contains('${Platform.pathSeparator}pouch${Platform.pathSeparator}'),
    );
    expect(
      unscoped,
      isNot(contains(
        '${Platform.pathSeparator}pouches${Platform.pathSeparator}',
      )),
    );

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

  test('旧库混了多台主机时，只拆配对名单进设备库，不承接给任何一边', () async {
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
    expect(
      await File('${root.path}/shepaw/pouches/pouch-a/sqlite/shepaw.db').exists(),
      isFalse,
    );

    await PouchIsolationMigration.adopt(pouchId: 'pouch-b', hostPeerId: 'host-b');
    expect(
      await File('${root.path}/shepaw/pouches/pouch-b/sqlite/shepaw.db').exists(),
      isFalse,
    );
  });

  test('旧库只属于单一主机时，拒绝承接给别的主机、承接给原主机', () async {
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

  test('A -> B -> A 切换隔离业务库、草稿、激活会话与在途回合，且保留配对主机', () async {
    final peerStorage = PeerStorageService();
    await peerStorage.savePeer(PairedPeer(
      id: 'host-a',
      deviceName: 'Host A',
      deviceId: 'dev-a',
      publicKey: Uint8List.fromList(List<int>.filled(32, 1)),
      fingerprint: 'fp-a',
      pairedAt: 100,
    ));
    await peerStorage.savePeer(PairedPeer(
      id: 'host-b',
      deviceName: 'Host B',
      deviceId: 'dev-b',
      publicKey: Uint8List.fromList(List<int>.filled(32, 2)),
      fingerprint: 'fp-b',
      pairedAt: 200,
    ));

    final sessionA = makeSession(
      pouchId: 'pouch-a',
      hostPeerId: 'host-a',
      token: 'tok-a',
    );
    final sessionB = makeSession(
      pouchId: 'pouch-b',
      hostPeerId: 'host-b',
      token: 'tok-b',
    );

    final db = LocalDatabaseService();
    final drafts = ComposerDraftService();
    final activated = LastActivatedSessionStore();

    // 1. 登录主机 A，写入同主键惜宝、草稿、激活会话和在途回合。
    await PouchContextSwitcher.install(sessionA);
    expect(PouchChannel.active?.session.pouchId, 'pouch-a');
    expect(PeerConnectionManager.instance.activeHostPeerId, 'host-a');

    await db.createRemoteAgent(RemoteAgent(
      id: 'she-builtin-agent-001',
      name: '惜宝 A',
      token: '',
      endpoint: 'peer://host-a/she-builtin-agent-001',
      protocol: ProtocolType.peer,
      connectionType: ConnectionType.websocket,
      metadata: const {'source_peer_id': 'host-a'},
      createdAt: 1,
      updatedAt: 1,
    ));
    drafts.setDraft('dm-shared', 'A 的草稿');
    await drafts.flush();
    await activated.remember(
      LastActivatedSessionStore.agentKey('she-builtin-agent-001'),
      'dm-a-1',
    );
    await peerStorage.upsertInflightTurn(const PeerInflightTurnRecord(
      requestId: 'req-a',
      peerId: 'host-a',
      remoteAgentId: 'she-builtin-agent-001',
      localAgentId: 'she-builtin-agent-001',
      channelId: 'dm-a-1',
      sessionId: 'dm-a-1',
      userMessageId: 'u-a',
      userId: 'user',
      userName: 'Me',
      agentName: '惜宝 A',
      receivedLength: 3,
      accumulatedContent: 'hi',
      promptContent: 'hello',
      allowRecovery: false,
      partialMessageId: null,
      lastToolStatus: '',
      startedAtMs: 1,
      updatedAtMs: 1,
    ));

    // 2. 切到主机 B：由切换器自己关库与切域，验证 A 数据不可见、配对名单仍在。
    await PouchContextSwitcher.install(sessionB);
    await drafts.reloadForActivePouch();
    activated.resetVolatile();

    expect(PouchChannel.active?.session.pouchId, 'pouch-b');
    expect(PeerConnectionManager.instance.activeHostPeerId, 'host-b');
    expect((await peerStorage.loadAllPeers()).map((p) => p.id).toSet(), {
      'host-a',
      'host-b',
    });
    expect(await db.getAllRemoteAgents(), isEmpty);
    expect(drafts.getDraft('dm-shared'), isEmpty);
    expect(
      await activated.read(
        LastActivatedSessionStore.agentKey('she-builtin-agent-001'),
      ),
      isNull,
    );
    expect(await peerStorage.loadAllInflightTurns(), isEmpty);

    // 在 B 写入同主键惜宝和同名草稿，确认不会覆写 A。
    await db.createRemoteAgent(RemoteAgent(
      id: 'she-builtin-agent-001',
      name: '惜宝 B',
      token: '',
      endpoint: 'peer://host-b/she-builtin-agent-001',
      protocol: ProtocolType.peer,
      connectionType: ConnectionType.websocket,
      metadata: const {'source_peer_id': 'host-b'},
      createdAt: 2,
      updatedAt: 2,
    ));
    drafts.setDraft('dm-shared', 'B 的草稿');
    await drafts.flush();

    // 3. 切回主机 A：A 原先的惜宝、草稿、激活会话、在途回合全部完好无损。
    await PouchContextSwitcher.install(sessionA);
    await drafts.reloadForActivePouch();
    activated.resetVolatile();

    final restoredAgents = await db.getAllRemoteAgents();
    expect(restoredAgents.map((a) => a.name).toList(), ['惜宝 A']);
    expect(drafts.getDraft('dm-shared'), 'A 的草稿');
    expect(
      await activated.read(
        LastActivatedSessionStore.agentKey('she-builtin-agent-001'),
      ),
      'dm-a-1',
    );
    final restoredTurns = await peerStorage.loadAllInflightTurns();
    expect(restoredTurns.map((t) => t.requestId).toList(), ['req-a']);
  });

  test('未登录时清理资源文件不会误删设备库和其他袋子目录', () async {
    final deviceFile = File('${root.path}/shepaw/device/device_peers.db');
    await deviceFile.parent.create(recursive: true);
    await deviceFile.writeAsString('peers');

    final pouchDb = File('${root.path}/shepaw/pouches/pouch-a/sqlite/shepaw.db');
    await pouchDb.parent.create(recursive: true);
    await pouchDb.writeAsString('db');

    final avatar = File('${root.path}/shepaw/avatars/a.png');
    await avatar.parent.create(recursive: true);
    await avatar.writeAsString('img');

    PouchSqlite.setActivePouchId(null);
    await LocalFileStorageService().clearAllResources();

    expect(await deviceFile.exists(), isTrue);
    expect(await pouchDb.exists(), isTrue);
    expect(await avatar.exists(), isFalse);
  });
}

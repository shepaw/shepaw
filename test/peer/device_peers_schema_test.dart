import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shepaw/peer/models/paired_peer.dart';
import 'package:shepaw/peer/services/device_peers_database.dart';
import 'package:shepaw/peer/services/peer_storage_service.dart';
import 'package:shepaw/services/app_paths.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 名册同步下来的 PairedPeer 带 capabilities / pouch_access / host_mode，
/// toJson() 会写进设备级 SQLite；缺列时 savePeer 直接 DatabaseException。
void main() {
  late Directory root;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    root = await Directory.systemTemp.createTemp('device_peers_schema_');
    AppPaths.setRootForTesting(root);
    await DevicePeersDatabase.instance.close();
  });

  tearDown(() async {
    await DevicePeersDatabase.instance.close();
    AppPaths.setRootForTesting(null);
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  String dbPath() => p.join(root.path, 'shepaw', 'device', 'device_peers.db');

  PairedPeer enriched() => PairedPeer(
        id: 'pair-1',
        deviceName: 'worker-box',
        deviceId: 'dev-1',
        publicKey: Uint8List(32),
        fingerprint: 'aabbccddeeff0011',
        pairedAt: 1700000000000,
        nodeRole: NodeRole.worker,
        form: DeviceForm.server,
        platform: 'linux',
        capabilities: const [NodeCapabilities.agents, NodeCapabilities.manage],
        pouchAccess: WorkerPouchAccess.scoped,
        hostMode: 'lite',
      );

  Future<Set<String>> columns() async {
    final db = await DevicePeersDatabase.instance.database;
    final rows = await db.rawQuery('PRAGMA table_info(paired_peers)');
    return rows.map((row) => row['name'] as String).toSet();
  }

  test('新库的 paired_peers 有三列，带策略的 peer 能存能读', () async {
    final names = await columns();
    expect(
        names.containsAll(const ['capabilities', 'pouch_access', 'host_mode']),
        isTrue);

    final storage = PeerStorageService();
    await storage.savePeer(enriched());
    final peers = await storage.loadAllPeers();
    expect(peers.length, 1);
    final peer = peers.single;
    expect(
        peer.capabilities, [NodeCapabilities.agents, NodeCapabilities.manage]);
    expect(peer.pouchAccess, WorkerPouchAccess.scoped);
    expect(peer.hostMode, 'lite');
    expect(peer.nodeRole, NodeRole.worker);
  });

  test('旧库 ALTER TABLE 补列后，覆盖写不再抛 no column', () async {
    final path = dbPath();
    Directory(p.dirname(path)).createSync(recursive: true);
    final legacy = await databaseFactory.openDatabase(path);
    await legacy.execute('''
      CREATE TABLE IF NOT EXISTS paired_peers (
        id TEXT PRIMARY KEY,
        device_name TEXT NOT NULL,
        device_id TEXT NOT NULL,
        public_key TEXT NOT NULL,
        fingerprint TEXT NOT NULL,
        channel_endpoint TEXT,
        local_endpoint TEXT,
        paired_at INTEGER NOT NULL,
        last_seen INTEGER,
        is_blocked INTEGER DEFAULT 0,
        pairing_role TEXT,
        trust_level TEXT NOT NULL DEFAULT 'owner',
        role TEXT,
        form TEXT,
        platform TEXT
      )
    ''');
    await legacy.insert('paired_peers', {
      'id': 'pair-1',
      'device_name': 'old-worker',
      'device_id': 'dev-1',
      'public_key': '[]',
      'fingerprint': 'aabbccddeeff0011',
      'paired_at': 1700000000000,
      'trust_level': 'owner',
    });
    await legacy.close();

    final names = await columns();
    expect(
        names.containsAll(const ['capabilities', 'pouch_access', 'host_mode']),
        isTrue,
        reason: '存量库必须自动补列');

    final storage = PeerStorageService();
    await storage.savePeer(enriched());
    final peer = await storage.getPeerById('pair-1');
    expect(peer, isNotNull);
    expect(peer!.deviceName, 'worker-box');
    expect(
        peer.capabilities, [NodeCapabilities.agents, NodeCapabilities.manage]);
    expect(peer.pouchAccess, WorkerPouchAccess.scoped);
    expect(peer.hostMode, 'lite');
  });
}

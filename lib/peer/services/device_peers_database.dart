import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../services/app_paths.dart';
import '../../storage/store_protocol.dart' show StoreSpace, TrustLevel;

/// 配对名单是这台设备的，不是某一只袋子的。
///
/// 业务库按 pouchId 分目录之后，登录页在还没选袋子时也要能列出主机。
class DevicePeersDatabase {
  DevicePeersDatabase._();
  static final DevicePeersDatabase instance = DevicePeersDatabase._();

  Database? _db;
  String? _openedPath;
  Future<Database>? _opening;
  String? _openingPath;

  Future<String> _path() async {
    final docs = await AppPaths.documents();
    final dir = Directory(p.join(docs.path, 'shepaw', 'device'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return p.join(dir.path, 'device_peers.db');
  }

  Future<Database> get database async {
    final path = await _path();
    final current = _db;
    if (current != null && _openedPath == path && current.isOpen) {
      return current;
    }
    if (_opening != null && _openingPath == path) return _opening!;
    final flight = _open(path);
    _opening = flight;
    _openingPath = path;
    try {
      return await flight;
    } finally {
      if (identical(_opening, flight)) {
        _opening = null;
        _openingPath = null;
      }
    }
  }

  Future<Database> _open(String path) async {
    final current = _db;
    if (current != null && current.isOpen) await current.close();
    final opened = await openDatabase(path);
    await _ensureSchema(opened);
    _db = opened;
    _openedPath = path;
    return opened;
  }

  Future<void> close() async {
    final opening = _opening;
    final current = _db;
    _db = null;
    _openedPath = null;
    _opening = null;
    _openingPath = null;
    if (opening != null) {
      try {
        final opened = await opening;
        if (opened.isOpen) await opened.close();
      } catch (_) {}
      return;
    }
    if (current != null && current.isOpen) await current.close();
  }

  Future<void> _ensureSchema(Database db) async {
    await db.execute('''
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
        platform TEXT,
        capabilities TEXT,
        pouch_access TEXT,
        host_mode TEXT
      )
    ''');
    final columns = await db.rawQuery('PRAGMA table_info(paired_peers)');
    final columnNames = columns.map((r) => r['name'] as String).toSet();
    if (!columnNames.contains('pairing_role')) {
      await db.execute('ALTER TABLE paired_peers ADD COLUMN pairing_role TEXT');
    }
    if (!columnNames.contains('trust_level')) {
      await db.execute(
        "ALTER TABLE paired_peers ADD COLUMN trust_level TEXT NOT NULL DEFAULT 'owner'",
      );
    }
    // 名册同步下来的能力位 / 储物袋策略 / 主机形态也要落本地缓存，
    // 否则 PairedPeer.toJson() 带上这三个键时 INSERT OR REPLACE 会直接抛
    // "table paired_peers has no column named ..."。
    for (final column in const [
      'role',
      'form',
      'platform',
      'capabilities',
      'pouch_access',
      'host_mode',
    ]) {
      if (!columnNames.contains(column)) {
        await db.execute('ALTER TABLE paired_peers ADD COLUMN $column TEXT');
      }
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS peer_messages (
        id TEXT PRIMARY KEY,
        peer_id TEXT NOT NULL,
        sender_id TEXT NOT NULL,
        type TEXT NOT NULL DEFAULT 'text',
        content TEXT NOT NULL,
        timestamp INTEGER NOT NULL,
        delivery TEXT NOT NULL DEFAULT 'pending',
        FOREIGN KEY (peer_id) REFERENCES paired_peers (id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_peer_messages_peer ON peer_messages(peer_id, timestamp DESC)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS peer_agent_shares (
        peer_id TEXT NOT NULL,
        agent_id TEXT NOT NULL,
        shared INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (peer_id, agent_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS peer_store_shares (
        peer_id TEXT NOT NULL,
        space TEXT NOT NULL,
        path TEXT NOT NULL DEFAULT '',
        shared INTEGER NOT NULL DEFAULT 1,
        updated_at INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (peer_id, space, path)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS peer_store_shares_inbound (
        peer_id TEXT NOT NULL,
        device_id TEXT NOT NULL,
        space TEXT NOT NULL,
        path TEXT NOT NULL DEFAULT '',
        updated_at INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (peer_id, space, path)
      )
    ''');
    await _seedOwnerShares(db);
  }

  /// 存量 owner 且无出站分享记录 → 写入 sharedReadable 整区。
  Future<void> _seedOwnerShares(Database db) async {
    final peers = await db.query(
      'paired_peers',
      columns: ['id', 'trust_level'],
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final row in peers) {
      final peerId = row['id'] as String;
      final trust = row['trust_level'] as String? ?? TrustLevel.owner;
      if (trust != TrustLevel.owner) continue;
      final existing = await db.query(
        'peer_store_shares',
        where: 'peer_id = ?',
        whereArgs: [peerId],
        limit: 1,
      );
      if (existing.isNotEmpty) continue;
      final batch = db.batch();
      for (final space in StoreSpace.sharedReadable) {
        batch.insert(
          'peer_store_shares',
          {
            'peer_id': peerId,
            'space': space,
            'path': '',
            'shared': 1,
            'updated_at': now,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      await batch.commit(noResult: true);
    }
  }
}

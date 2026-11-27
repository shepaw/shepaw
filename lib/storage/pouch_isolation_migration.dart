import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../peer/services/device_peers_database.dart';
import '../services/app_paths.dart';
import 'pouch_sqlite.dart';

/// 把升级前那一份共用库拆开：配对表进设备库，业务库归到当前这只袋子。
///
/// 只承接一次。已经混进别的主机的 peer agent 行会从承接过来的库里删掉，
/// 会话以主机重新同步为准。
class PouchIsolationMigration {
  static const _markerName = '.pouch_isolation_adopted';
  static const _deviceTables = <String>[
    'paired_peers',
    'peer_messages',
    'peer_agent_shares',
    'peer_store_shares',
    'peer_store_shares_inbound',
  ];
  static const _fileDirs = <String>[
    'avatars',
    'images',
    'documents',
    'thumbnails',
    'audio',
    'temp',
    'peer_inbound',
  ];

  /// 登录前也要把旧库里的配对名单拆出来，否则登录页看不到主机。
  static Future<void> copyDevicePeers() async {
    final legacyDir = await PouchSqlite.legacySqliteDirectory();
    final legacyDb = File(p.join(legacyDir.path, PouchSqlite.mainDb));
    if (!await legacyDb.exists()) return;
    await _copyDeviceTables(legacyDb);
  }

  static Future<void> adopt({
    required String pouchId,
    required String hostPeerId,
  }) async {
    final legacyDir = await PouchSqlite.legacySqliteDirectory();
    final legacyDb = File(p.join(legacyDir.path, PouchSqlite.mainDb));
    if (!await legacyDb.exists()) return;

    await _copyDeviceTables(legacyDb);
    final marker = File(p.join(legacyDir.path, _markerName));
    if (await marker.exists()) return;

    final docs = await AppPaths.documents();
    final scopedDir = Directory(p.join(
      docs.path,
      'shepaw',
      'pouches',
      pouchId,
      PouchSqlite.sqliteDir,
    ));
    final scopedDb = File(p.join(scopedDir.path, PouchSqlite.mainDb));
    if (!await scopedDb.exists()) {
      await _checkpoint(legacyDb);
      await _copySqlite(legacyDir, scopedDir);
      await _copyLooseFiles(docs, pouchId);
      final host = hostPeerId.trim();
      if (host.isNotEmpty) await _stripForeignAgents(scopedDb, host);
    }
    await marker.parent.create(recursive: true);
    await marker.writeAsString(pouchId);
  }

  static Future<void> _checkpoint(File dbFile) async {
    final db = await openDatabase(dbFile.path, readOnly: true);
    try {
      await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
    } catch (_) {
      // 只读库 checkpoint 失败时仍复制主文件，WAL 里没刷盘的少量写入下次打开会补上。
    } finally {
      await db.close();
    }
  }

  static Future<void> _copySqlite(Directory from, Directory to) async {
    if (!await to.exists()) await to.create(recursive: true);
    await for (final entity in from.list()) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (name == _markerName) continue;
      if (!name.endsWith('.db') &&
          !name.endsWith('.db-wal') &&
          !name.endsWith('.db-shm')) {
        continue;
      }
      final dest = File(p.join(to.path, name));
      if (await dest.exists()) continue;
      await entity.copy(dest.path);
    }
  }

  static Future<void> _copyDeviceTables(File legacyDb) async {
    Database? legacy;
    try {
      legacy = await openDatabase(legacyDb.path, readOnly: true);
      final device = await DevicePeersDatabase.instance.database;
      for (final table in _deviceTables) {
        final present = await legacy.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
          [table],
        );
        if (present.isEmpty) continue;
        final rows = await legacy.query(table);
        final batch = device.batch();
        for (final row in rows) {
          batch.insert(
            table,
            row,
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
        await batch.commit(noResult: true);
      }
    } catch (_) {
      // 旧库打不开就留在原处，不阻塞登录。
    } finally {
      await legacy?.close();
    }
  }

  static Future<void> _stripForeignAgents(File dbFile, String hostPeerId) async {
    if (!await dbFile.exists()) return;
    final db = await openDatabase(
      dbFile.path,
      version: 40,
      onCreate: (_, __) async {},
      onUpgrade: (_, __, ___) async {},
    );
    try {
      await db.delete(
        'agents',
        where: "json_extract(metadata, '\$.source_peer_id') IS NOT NULL "
            "AND trim(json_extract(metadata, '\$.source_peer_id')) != '' "
            "AND json_extract(metadata, '\$.source_peer_id') != ?",
        whereArgs: [hostPeerId],
      );
    } catch (_) {
      // 还没有 agents 表时跳过。
    } finally {
      await db.close();
    }
  }

  static Future<void> _copyLooseFiles(Directory docs, String pouchId) async {
    final legacyApp = Directory(p.join(docs.path, 'shepaw'));
    final filesRoot = Directory(
      p.join(docs.path, 'shepaw', 'pouches', pouchId, 'files'),
    );
    for (final name in _fileDirs) {
      final from = Directory(p.join(legacyApp.path, name));
      if (!await from.exists()) continue;
      await _copyTree(from, Directory(p.join(filesRoot.path, name)));
    }
  }

  static Future<void> _copyTree(Directory from, Directory to) async {
    if (!await to.exists()) await to.create(recursive: true);
    await for (final entity in from.list(recursive: true)) {
      final rel = p.relative(entity.path, from: from.path);
      final destPath = p.join(to.path, rel);
      if (entity is Directory) {
        await Directory(destPath).create(recursive: true);
      } else if (entity is File) {
        final dest = File(destPath);
        if (await dest.exists()) continue;
        await dest.parent.create(recursive: true);
        await entity.copy(dest.path);
      }
    }
  }
}

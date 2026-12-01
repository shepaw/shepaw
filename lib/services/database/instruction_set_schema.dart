import 'package:sqflite/sqflite.dart';

/// 指令集建表 SQL（供 `_onCreate` / v33 迁移 / 测试复用）。
///
/// `owner_agent_id` 从 `visibility_version = 2` 起表示可见范围：
/// 空 = 公共，非空 = 只有该 Agent 可见。更早的旧表只有「生成者」语义。
Future<void> createInstructionSetTable(Database db) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS instruction_sets (
      id              TEXT PRIMARY KEY,
      name            TEXT NOT NULL UNIQUE,
      description     TEXT,
      content         TEXT NOT NULL,
      owner_agent_id  TEXT NOT NULL,
      owner_agent_name TEXT NOT NULL DEFAULT '',
      visibility_version INTEGER NOT NULL DEFAULT 0,
      pending_sync     INTEGER NOT NULL DEFAULT 0,
      metadata_json    TEXT NOT NULL DEFAULT '{}',
      created_at      INTEGER NOT NULL,
      updated_at      INTEGER NOT NULL
    )
  ''');
  await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_instruction_sets_owner '
      'ON instruction_sets(owner_agent_id)');
  await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_instruction_sets_updated '
      'ON instruction_sets(updated_at DESC)');
}

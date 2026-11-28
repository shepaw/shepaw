import 'dart:typed_data';

import 'pouch_scope.dart';
import 'pouch_scope_store.dart';
import 'pouch_types.dart';
import 'store_service.dart';

/// 群共享文件（Pouch v4）：`group:<gid>` 下的 `shared/files/<rel>`。
///
/// 与 Rust `v4/conventions.rs` 对齐：群共享面直接拍平在 `group:<gid>` 下，
/// 不再创建冗余子 Scope `group:<gid>:shared`。
class GroupSharedFiles {
  GroupSharedFiles({required PouchScopeStore scopes}) : _scopes = scopes;

  final PouchScopeStore _scopes;

  /// scope 里共享文件所在的子目录前缀。
  static const filesDir = 'shared/files';

  /// 取当前袋子的写入口；没有袋子时抛未配对错误。
  static Future<GroupSharedFiles> resolve() async => GroupSharedFiles(
        scopes: await StoreService.instance.scopeStore(),
      );

  /// 群共享面所在的 scope（`group:<gid>`）。
  static PouchScope scopeOf(String groupId) => PouchScope.group(groupId);

  /// 列一层：[path] 相对 `shared/files/`，空串是共享根。
  ///
  /// 返回的条目路径已去掉 `shared/files/` 前缀（`docs/a.md`）。
  Future<List<StoreEntry>> list(String groupId, {String path = ''}) async {
    final rel = _rel(path);
    final scope = scopeOf(groupId);
    final full = rel.isEmpty ? filesDir : '$filesDir/$rel';
    final entries = await _scopes.listChildren(scope, path: full);
    return <StoreEntry>[
      for (final entry in entries)
        StoreEntry(
          path: _stripFiles(entry.path),
          size: entry.size,
          sha256: entry.sha256,
          mtimeMs: entry.mtimeMs,
          kind: entry.kind,
        ),
    ];
  }

  /// 读一份共享文件；不存在返回 null。
  Future<Uint8List?> read(String groupId, String path) async {
    final rel = _rel(path);
    return _scopes.read(scopeOf(groupId), '$filesDir/$rel');
  }

  /// 写一份共享文件，返回它的 v4 地址（`pouch://<id>/group:<gid>/shared/files/...`）。
  Future<String> write(String groupId, String path, Uint8List bytes) async {
    final rel = _rel(path);
    final scope = scopeOf(groupId);
    final target = '$filesDir/$rel';
    final current = await _scopes.meta(scope, target);
    return _scopes.write(
      scope,
      target,
      bytes,
      expectedVersion: current?.version ?? 0,
    );
  }

  Future<void> delete(String groupId, String path) async {
    final rel = _rel(path);
    await _scopes.delete(scopeOf(groupId), '$filesDir/$rel');
  }

  /// 一份共享文件的地址。
  Future<String> uri(String groupId, String path) async {
    final rel = _rel(path);
    return _scopes.uriFor(scopeOf(groupId), '$filesDir/$rel').format();
  }

  static String _rel(String path) {
    var rel = path.trim().replaceFirst(RegExp(r'^/+'), '');
    if (rel == filesDir) return '';
    if (rel.startsWith('$filesDir/')) {
      rel = rel.substring(filesDir.length + 1);
    } else if (rel == 'files') {
      return '';
    } else if (rel.startsWith('files/')) {
      rel = rel.substring('files/'.length);
    }
    return rel.replaceAll(RegExp(r'/+$'), '');
  }

  static String _stripFiles(String path) {
    final value = path.replaceFirst(RegExp(r'^/+'), '');
    if (value == filesDir) return '';
    if (value.startsWith('$filesDir/')) {
      return value.substring(filesDir.length + 1);
    }
    if (value == 'files') return '';
    if (value.startsWith('files/')) {
      return value.substring('files/'.length);
    }
    return value;
  }
}

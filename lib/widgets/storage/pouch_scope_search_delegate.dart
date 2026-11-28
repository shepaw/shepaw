import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../storage/local_store.dart';

/// v3 scope 内的文件搜索：输入防抖后交给 [search]，点结果回传文件条目。
///
/// 和旧版 space 搜索的区别是只搜当前 scope，不跨 space/设备；真正的查询由
/// 调用方注入，通常走 [PouchScopeStore.search] 的主机索引，老 host 才回落
/// 到 `list`。这里只负责输入防抖和结果展示。
class PouchScopeSearchDelegate extends SearchDelegate<StoreEntry?> {
  PouchScopeSearchDelegate({
    required String hint,
    required this.search,
    required this.nameOf,
  }) : super(searchFieldLabel: hint);

  final Future<List<StoreEntry>> Function(String query) search;

  /// 列表里显示的名字（聊天附件用消息里的原名，其余用文件名）。
  final String Function(StoreEntry entry) nameOf;

  String? _issuedQuery;
  Future<List<StoreEntry>>? _issued;

  Future<List<StoreEntry>> _futureFor(String query) {
    final trimmed = query.trim();
    if (trimmed == _issuedQuery && _issued != null) return _issued!;
    _issuedQuery = trimmed;
    _issued = _run(trimmed);
    return _issued!;
  }

  Future<List<StoreEntry>> _run(String query) async {
    final captured = query;
    await Future<void>.delayed(const Duration(milliseconds: 280));
    if (captured != _issuedQuery) return const <StoreEntry>[];
    return search(query);
  }

  @override
  List<Widget>? buildActions(BuildContext context) {
    if (query.isEmpty) return null;
    return [
      IconButton(
        icon: const Icon(Icons.clear),
        onPressed: () => query = '',
      ),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () => close(context, null),
    );
  }

  @override
  Widget buildResults(BuildContext context) => _buildBody(context);

  @override
  Widget buildSuggestions(BuildContext context) => _buildBody(context);

  Widget _buildBody(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return Center(child: Text(l10n.storage_browserSearchHint));
    }
    return FutureBuilder<List<StoreEntry>>(
      future: _futureFor(trimmed),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                l10n.storage_browserSearchFailed('${snap.error}'),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        final entries = snap.data ?? const <StoreEntry>[];
        if (entries.isEmpty) {
          return Center(child: Text(l10n.storage_browserSearchEmpty));
        }
        return ListView.builder(
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final entry = entries[index];
            return ListTile(
              key: ValueKey<String>('pouch-search-${entry.path}'),
              title: Text(
                nameOf(entry),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                entry.path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text(
                _formatSize(entry.size),
                style: Theme.of(context).textTheme.labelSmall,
              ),
              onTap: () => close(context, entry),
            );
          },
        );
      },
    );
  }
}

String _formatSize(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}

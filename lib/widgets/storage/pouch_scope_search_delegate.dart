import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../storage/pouch_scope.dart';
import '../../storage/pouch_types.dart';

/// 搜索结果封装：既可返回当前 Scope 的文件条目，也可返回跨 Scope 召回命中。
class PouchSearchSelection {
  const PouchSearchSelection.entry(this.entry) : recallHit = null;
  const PouchSearchSelection.recall(this.recallHit) : entry = null;

  final StoreEntry? entry;
  final PouchRecallHit? recallHit;
}

/// Pouch v4 文件与跨 Scope 召回搜索：
///
/// - 默认在当前 Scope 内检索（兼容原有 [search] 回调）；
/// - 当注入 [globalRecall] 时，支持顶部一键切换「当前空间 / 全袋召回」，
///   直接调用 Rust Hub 的 `recall.search`（或离线 `mirror.sqlite` 兜底）展示
///   来源 Scope 徽章与 L0 摘要。
class PouchScopeSearchDelegate extends SearchDelegate<PouchSearchSelection?> {
  PouchScopeSearchDelegate({
    required String hint,
    required this.search,
    required this.nameOf,
    this.globalRecall,
    this.scopeLabel,
    this.scopeLabelOf,
    bool initialGlobal = false,
  })  : _globalMode = initialGlobal && globalRecall != null,
        super(searchFieldLabel: hint);

  final Future<List<StoreEntry>> Function(String query) search;

  /// 可选的跨 Scope 全局召回回调（走 `PouchScopeStore.recallSearch`）。
  final Future<List<PouchRecallHit>> Function(String query)? globalRecall;

  /// 当前 Scope 的可读名称，用于切换条展示。
  final String? scopeLabel;

  /// 全局召回命中行的 scope 名称；没有时回落到 scope 种类名。
  final String Function(String scopeId)? scopeLabelOf;

  /// 列表里显示的名字（聊天附件用消息里的原名，其余用文件名）。
  final String Function(StoreEntry entry) nameOf;

  bool _globalMode;
  String? _issuedKey;
  Future<({List<StoreEntry> entries, List<PouchRecallHit> hits})>? _issued;

  Future<({List<StoreEntry> entries, List<PouchRecallHit> hits})> _futureFor(
    String query,
  ) {
    final trimmed = query.trim();
    final key = '${_globalMode ? 'G' : 'S'}|$trimmed';
    if (key == _issuedKey && _issued != null) return _issued!;
    _issuedKey = key;
    _issued = _run(trimmed, key);
    return _issued!;
  }

  Future<({List<StoreEntry> entries, List<PouchRecallHit> hits})> _run(
    String query,
    String key,
  ) async {
    await Future<void>.delayed(const Duration(milliseconds: 240));
    if (key != _issuedKey) {
      return (
        entries: const <StoreEntry>[],
        hits: const <PouchRecallHit>[],
      );
    }
    if (_globalMode && globalRecall != null) {
      final hits = await globalRecall!(query);
      return (entries: const <StoreEntry>[], hits: hits);
    }
    final entries = await search(query);
    return (entries: entries, hits: const <PouchRecallHit>[]);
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
    return StatefulBuilder(
      builder: (context, setInnerState) {
        return Column(
          children: [
            if (globalRecall != null)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    ChoiceChip(
                      key: const ValueKey('pouch-search-mode-scope'),
                      label: Text(scopeLabel ?? '当前空间'),
                      selected: !_globalMode,
                      onSelected: (selected) {
                        if (!selected || !_globalMode) return;
                        setInnerState(() {
                          _globalMode = false;
                          _issuedKey = null;
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      key: const ValueKey('pouch-search-mode-global'),
                      label: const Text('全袋召回'),
                      selected: _globalMode,
                      onSelected: (selected) {
                        if (!selected || _globalMode) return;
                        setInnerState(() {
                          _globalMode = true;
                          _issuedKey = null;
                        });
                      },
                    ),
                  ],
                ),
              ),
            Expanded(
              child: trimmed.isEmpty
                  ? Center(child: Text(l10n.storage_browserSearchHint))
                  : FutureBuilder<
                      ({
                        List<StoreEntry> entries,
                        List<PouchRecallHit> hits,
                      })>(
                      future: _futureFor(trimmed),
                      builder: (context, snap) {
                        if (snap.connectionState != ConnectionState.done) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (snap.hasError) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                l10n.storage_browserSearchFailed(
                                  '${snap.error}',
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          );
                        }
                        final data = snap.data;
                        if (_globalMode) {
                          final hits = data?.hits ?? const <PouchRecallHit>[];
                          if (hits.isEmpty) {
                            return Center(
                              child: Text(l10n.storage_browserSearchEmpty),
                            );
                          }
                          return ListView.builder(
                            itemCount: hits.length,
                            itemBuilder: (context, index) {
                              final hit = hits[index];
                              final scopeText = scopeLabelOf?.call(hit.scope) ??
                                  PouchScope.tryParse(hit.scope)
                                      ?.family
                                      .label ??
                                  hit.scope;
                              return ListTile(
                                key: ValueKey<String>(
                                  'pouch-recall-${hit.uri}',
                                ),
                                leading: Icon(
                                  hit.isRecord
                                      ? Icons.article_outlined
                                      : Icons.insert_drive_file_outlined,
                                ),
                                title: Text(
                                  hit.title.isNotEmpty
                                      ? hit.title
                                      : hit.pathOrKey,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  hit.snippet.isNotEmpty
                                      ? '$scopeText · ${hit.snippet}'
                                      : '$scopeText · ${hit.pathOrKey}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () => close(
                                  context,
                                  PouchSearchSelection.recall(hit),
                                ),
                              );
                            },
                          );
                        }
                        final entries = data?.entries ?? const <StoreEntry>[];
                        if (entries.isEmpty) {
                          return Center(
                            child: Text(l10n.storage_browserSearchEmpty),
                          );
                        }
                        return ListView.builder(
                          itemCount: entries.length,
                          itemBuilder: (context, index) {
                            final entry = entries[index];
                            return ListTile(
                              key: ValueKey<String>(
                                'pouch-search-${entry.path}',
                              ),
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
                              onTap: () => close(
                                context,
                                PouchSearchSelection.entry(entry),
                              ),
                            );
                          },
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

String _formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}

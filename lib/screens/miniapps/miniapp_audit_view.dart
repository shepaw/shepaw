/// P2-E1-5 `app_audit` 查询视图。
///
/// 只消费主机 `get` 已回的 `MiniAppInstalledApp.audit`（本地过滤 / 倒序 /
/// 计数），不新增 management op、不偷偷分页。样式沿用
/// `miniapp_dev_panel.dart::_BridgeLogView` 的紧凑 monospace 日志行。
library;

import 'package:flutter/material.dart';

import '../../services/miniapp/miniapp_install_models.dart';

typedef MiniAppAuditLoadMore = Future<void> Function(int before);

const List<String> kMiniAppAuditOutcomes = <String>[
  'all',
  'allowed',
  'denied',
  'missing',
  'privileged',
  'other',
];

String miniAppAuditOutcomeLabel(String outcome) {
  switch (outcome) {
    case 'all':
      return '全部';
    case 'allowed':
      return '允许';
    case 'denied':
      return '拒绝';
    case 'missing':
      return '缺失';
    case 'privileged':
      return '特权';
    default:
      return '其他';
  }
}

class MiniAppAuditView extends StatefulWidget {
  const MiniAppAuditView({
    super.key,
    required this.app,
    this.entries,
    this.title,
    this.onLoadMore,
  });

  /// 提供 appId / name / installedVersion 与分页元数据作为兜底来源。
  final MiniAppInstalledApp app;

  /// 多个应用合并查看时由调用方给出全部行；null 表示只看 [app].audit。
  final List<Map<String, Object?>>? entries;
  final String? title;

  /// 主机回 `audit_has_more` / `audit_before` 后由外层接分页；本视图不造帧。
  final MiniAppAuditLoadMore? onLoadMore;

  @override
  State<MiniAppAuditView> createState() => _MiniAppAuditViewState();
}

class _MiniAppAuditViewState extends State<MiniAppAuditView> {
  String _query = '';
  String _outcome = 'all';
  bool _loadingMore = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rows = (widget.entries ?? widget.app.audit)
        .map((row) => MiniAppAuditEntry.fromJson(
              row,
              fallbackAppId: widget.app.appId,
              fallbackVersion: widget.app.installedVersion,
            ))
        .toList();
    final indexed = rows.asMap().entries.toList()
      ..sort((a, b) {
        final byTime = b.value.createdAt.compareTo(a.value.createdAt);
        return byTime != 0 ? byTime : a.key.compareTo(b.key);
      });
    final sorted = indexed.map((entry) => entry.value).toList();
    final counts = <String, int>{
      for (final outcome in kMiniAppAuditOutcomes)
        if (outcome != 'all') outcome: 0,
    };
    for (final row in sorted) {
      final key = counts.containsKey(row.normalizedOutcome)
          ? row.normalizedOutcome
          : 'other';
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final query = _query.toLowerCase();
    final filtered = sorted.where((row) {
      if (_outcome != 'all') {
        final normalized = counts.containsKey(row.normalizedOutcome)
            ? row.normalizedOutcome
            : 'other';
        if (normalized != _outcome) return false;
      }
      if (query.isEmpty) return true;
      return row.capability.toLowerCase().contains(query) ||
          row.appId.toLowerCase().contains(query) ||
          row.appVersion.toLowerCase().contains(query);
    }).toList(growable: false);

    final hasMore = widget.app.auditHasMore ||
        (widget.app.auditTotal != null &&
            widget.app.auditTotal! > sorted.length);
    final totalHint = widget.app.auditTotal != null
        ? '主机共 ${widget.app.auditTotal} 条，已加载 ${sorted.length} 条'
        : '主机还有更多历史记录（当前只加载到最近 ${sorted.length} 条）';

    return Scaffold(
      key: const Key('miniapp-audit-view'),
      appBar: AppBar(
        title: Text(
          widget.title ??
              '能力调用审计${widget.app.name.isEmpty ? '' : ' · ${widget.app.name}'}',
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              key: const Key('miniapp-audit-search'),
              decoration: const InputDecoration(
                isDense: true,
                hintText: '搜索 capability / 应用 / 版本',
                prefixIcon: Icon(Icons.search, size: 18),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: 6,
              children: <Widget>[
                for (final outcome in kMiniAppAuditOutcomes)
                  FilterChip(
                    key: Key('miniapp-audit-outcome-$outcome'),
                    label: Text(
                      miniAppAuditOutcomeLabel(outcome),
                      style: const TextStyle(fontSize: 11),
                    ),
                    visualDensity: VisualDensity.compact,
                    selected: _outcome == outcome,
                    onSelected: (_) => setState(() => _outcome = outcome),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  key: const Key('miniapp-audit-summary'),
                  '共 ${sorted.length} 条 · 允许 ${counts['allowed']} · '
                  '拒绝 ${counts['denied']} · 缺失 ${counts['missing']} · '
                  '特权 ${counts['privileged']} · 当前显示 ${filtered.length} 条',
                  style: TextStyle(fontSize: 11, color: scheme.outline),
                ),
                if (hasMore)
                  Text(
                    key: const Key('miniapp-audit-more-hint'),
                    totalHint,
                    style: TextStyle(fontSize: 11, color: scheme.outline),
                  ),
                if (hasMore && widget.onLoadMore != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const Key('miniapp-audit-load-more'),
                      onPressed: _loadingMore ? null : _loadMore,
                      child: Text(_loadingMore ? '加载中…' : '加载更早记录'),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: sorted.isEmpty
                ? const Center(
                    key: Key('miniapp-audit-empty'),
                    child: Text('暂无能力调用记录'),
                  )
                : filtered.isEmpty
                    ? const Center(
                        key: Key('miniapp-audit-filtered-empty'),
                        child: Text('没有匹配的能力调用记录'),
                      )
                    : ListView.separated(
                        key: const Key('miniapp-audit-list'),
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final row = filtered[index];
                          final rowKey = row.id.isEmpty ? '$index' : row.id;
                          final Color color;
                          switch (row.normalizedOutcome) {
                            case 'denied':
                            case 'missing':
                              color = scheme.error;
                              break;
                            case 'allowed':
                              color = scheme.primary;
                              break;
                            default:
                              color = scheme.onSurface;
                          }
                          return Container(
                            key: Key('miniapp-audit-row-$rowKey'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '${row.timeLabel} · ${row.capability} · '
                                  '${row.outcomeLabel}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontFamily: 'monospace',
                                    color: color,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '版本 ${row.appVersion} · 摘要 ${row.shortDigest}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontFamily: 'monospace',
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  '来源 ${row.sourceLabel}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontFamily: 'monospace',
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Future<void> _loadMore() async {
    final callback = widget.onLoadMore;
    if (callback == null) return;
    setState(() => _loadingMore = true);
    try {
      final rows = widget.entries ?? widget.app.audit;
      final before = widget.app.auditBefore ??
          (rows.isEmpty
              ? 0
              : (rows
                  .map((row) => MiniAppAuditEntry.fromJson(row).createdAt)
                  .reduce((a, b) => a < b ? a : b)));
      await callback(before);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('加载更早审计记录失败：$error')),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }
}

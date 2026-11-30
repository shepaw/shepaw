/// P1-3 开发者模式面板：错误诊断、Bridge 日志（帧 / 耗时 / 错误）、应用存储。
///
/// 只在预览页里点开开发者模式时出现；数据来自 [MiniAppDevTools] 与当前
/// [MiniAppSession]，不引入新的状态管理框架。
library;

import 'package:flutter/material.dart';

import '../../services/miniapp/miniapp_dev_tools.dart';
import '../../services/miniapp/miniapp_session.dart';

class MiniAppDevPanel extends StatefulWidget {
  const MiniAppDevPanel({
    super.key,
    required this.devTools,
    required this.session,
  });

  final MiniAppDevTools devTools;
  final MiniAppSession session;

  @override
  State<MiniAppDevPanel> createState() => _MiniAppDevPanelState();
}

class _MiniAppDevPanelState extends State<MiniAppDevPanel> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 令牌由 Bridge 内部换取，launch 上不一定有；refreshStorage 自己会
      // 处理「没有 token」的情况，所以总是尝试一次。
      if (mounted) widget.devTools.refreshStorage();
    });
  }

  @override
  Widget build(BuildContext context) {
    final tools = widget.devTools;
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const Key('miniapp-dev-panel'),
      color: scheme.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: DefaultTabController(
          length: 3,
          child: SizedBox(
            height: 250,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
                  child: Row(
                    children: [
                      const Icon(Icons.bug_report_outlined, size: 16),
                      const SizedBox(width: 6),
                      const Text(
                        '开发者模式',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '热更新 ${tools.hotReloadCount} 次 · '
                          '解析 ${tools.lastHotReloadLatencyMs ?? '-'} ms · '
                          '到可见 ${tools.visibleLatencyMs ?? '-'} ms',
                          key: const Key('miniapp-dev-latency'),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: scheme.outline),
                        ),
                      ),
                      IconButton(
                        key: const Key('miniapp-dev-close'),
                        icon: const Icon(Icons.close, size: 18),
                        tooltip: '关闭开发者模式',
                        onPressed: () => tools.setDevMode(false),
                      ),
                    ],
                  ),
                ),
                TabBar(
                  labelColor: scheme.primary,
                  unselectedLabelColor: scheme.onSurfaceVariant,
                  tabs: const [
                    Tab(key: Key('miniapp-dev-tab-errors'), text: '诊断'),
                    Tab(key: Key('miniapp-dev-tab-bridge'), text: 'Bridge 日志'),
                    Tab(key: Key('miniapp-dev-tab-storage'), text: '存储'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _DiagnosticsView(tools: tools, session: widget.session),
                      _BridgeLogView(tools: tools),
                      _StorageView(tools: tools, session: widget.session),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DiagnosticsView extends StatelessWidget {
  const _DiagnosticsView({required this.tools, required this.session});

  final MiniAppDevTools tools;
  final MiniAppSession session;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 错误浮层已经展示 session.issue；这里优先用事件诊断，避免同一条
    // 诊断在浮层和面板里重复出现。
    final entries = <String>[
      if (tools.diagnostics.isNotEmpty)
        for (final diagnostic in tools.diagnostics)
          '${diagnostic['code'] ?? 'E_VALIDATION_FAILED'} '
              '${diagnostic['path'] ?? ''}'
              '${diagnostic['line'] == null ? '' : ':${diagnostic['line']}'} '
              '${diagnostic['message'] ?? ''}'
      else
        for (final issue in session.issues)
          '${issue.code} ${issue.location.isEmpty ? '' : '(${issue.location})'} '
              '${issue.message ?? ''}${issue.hint == null ? '' : '\n提示: ${issue.hint}'}',
      if (tools.lastGoodRevision != null)
        '上一棵可用树 revision: ${tools.lastGoodRevision}',
    ];
    return Container(
      key: const Key('miniapp-dev-diagnostics'),
      alignment: Alignment.topLeft,
      padding: const EdgeInsets.all(12),
      child: entries.isEmpty
          ? Text(
              '暂无诊断，草稿校验通过',
              style: TextStyle(color: scheme.outline, fontSize: 12),
            )
          : ListView.separated(
              itemCount: entries.length,
              separatorBuilder: (_, __) => const Divider(height: 8),
              itemBuilder: (context, index) => Text(
                entries[index],
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onSurface,
                  fontFamily: 'monospace',
                ),
              ),
            ),
    );
  }
}

class _BridgeLogView extends StatelessWidget {
  const _BridgeLogView({required this.tools});

  final MiniAppDevTools tools;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final entries = tools.log.reversed.toList(growable: false);
    return Container(
      key: const Key('miniapp-dev-bridge-log'),
      alignment: Alignment.topLeft,
      padding: const EdgeInsets.all(12),
      child: entries.isEmpty
          ? Text(
              '暂无 Bridge 帧',
              style: TextStyle(color: scheme.outline, fontSize: 12),
            )
          : ListView.builder(
              itemCount: entries.length,
              itemBuilder: (context, index) {
                final entry = entries[index];
                final latency =
                    entry.latencyMs == null ? '' : ' · ${entry.latencyMs} ms';
                final error = entry.error == null ? '' : ' · ${entry.error}';
                final detail = entry.detail == null ? '' : ' · ${entry.detail}';
                return Text(
                  '${entry.timeLabel} ${entry.direction} '
                  '${entry.type} ${entry.op} '
                  '${entry.requestId.isEmpty ? '' : '${entry.requestId} '}'
                  '$latency$error$detail',
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    color:
                        entry.error == null ? scheme.onSurface : scheme.error,
                  ),
                );
              },
            ),
    );
  }
}

class _StorageView extends StatelessWidget {
  const _StorageView({required this.tools, required this.session});

  final MiniAppDevTools tools;
  final MiniAppSession session;

  @override
  Widget build(BuildContext context) {
    final snapshot = session.snapshot;
    final rows = <MapEntry<String, Object?>>[
      for (final entry in snapshot.state.entries)
        MapEntry('state.${entry.key}', entry.value),
      for (final entry in snapshot.derived.entries)
        MapEntry('derived.${entry.key}', entry.value),
      for (final entry in tools.storage.entries)
        MapEntry('storage.${entry.key}', entry.value),
    ];
    return Container(
      key: const Key('miniapp-dev-storage'),
      alignment: Alignment.topLeft,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '${rows.length} 项 · keys ${tools.storageKeys.length}',
                style: const TextStyle(fontSize: 11),
              ),
              const Spacer(),
              TextButton(
                key: const Key('miniapp-dev-storage-refresh'),
                onPressed: tools.refreshStorage,
                child: const Text('刷新'),
              ),
            ],
          ),
          if (tools.storageError != null)
            Text(
              tools.storageError!,
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          Expanded(
            child: rows.isEmpty
                ? const Text('暂无数据', style: TextStyle(fontSize: 12))
                : ListView.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, index) {
                      final row = rows[index];
                      return Text(
                        '${row.key} = ${_short(row.value)}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  static String _short(Object? value) {
    final text = '$value';
    return text.length > 120 ? '${text.substring(0, 120)}…' : text;
  }
}

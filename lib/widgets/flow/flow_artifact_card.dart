import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../peer/models/flow_models.dart';
import '../../services/store_open_service.dart';

/// 产物所属的两层 scope。老主机没有 `instance_scope` 时 UI 会隐藏切换。
enum FlowArtifactScope { run, instance }

/// 删除运行 / 实例 / 产物目录时共用的一段明确警告。
String flowArtifactDeletionWarning(BuildContext context) {
  return AppLocalizations.of(context).flowArtifact_deleteWarning;
}

/// 运行页的产物卡：按 `artifact_id` 分组，每个 `v<n>` 可展开看元数据；
/// 点版本行走既有的 [StoreOpenService.openStoreUri] 预览 / 打开路径。
///
/// 列表数据由宿主页面的 Service + setState 拉取，这里只管展开、切换这类的
/// UI 局部状态，不引入全局状态管理。
class FlowArtifactCard extends StatefulWidget {
  const FlowArtifactCard({
    super.key,
    this.artifacts = const <FlowArtifact>[],
    this.instanceArtifacts = const <FlowArtifact>[],
    this.instanceScopeAvailable = false,
    this.loading = false,
    this.failed = false,
    this.onRetry,
    this.onScopeChanged,
    this.onOpenUri,
  });

  /// 本次运行 scope 下的产物。
  final List<FlowArtifact> artifacts;

  /// 提升到实例 scope 的产物。
  final List<FlowArtifact> instanceArtifacts;

  /// 老主机没有实例坐标时隐藏「本实例」切换。
  final bool instanceScopeAvailable;
  final bool loading;

  /// 拉取失败（超时 / 主机报错）。失败时保留已有列表并给重试入口，
  /// 不把一次抖动渲染成「还没有产物」。
  final bool failed;
  final VoidCallback? onRetry;
  final ValueChanged<FlowArtifactScope>? onScopeChanged;

  /// 测试注入；生产缺省走 [StoreOpenService.instance.openStoreUri]。
  final Future<void> Function(BuildContext context, String uri)? onOpenUri;

  @override
  State<FlowArtifactCard> createState() => _FlowArtifactCardState();
}

class _FlowArtifactCardState extends State<FlowArtifactCard> {
  FlowArtifactScope _scope = FlowArtifactScope.run;
  final Set<String> _expanded = <String>{};

  @override
  void didUpdateWidget(FlowArtifactCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.instanceScopeAvailable &&
        _scope == FlowArtifactScope.instance) {
      _scope = FlowArtifactScope.run;
    }
  }

  List<FlowArtifact> get _visible {
    final source = _scope == FlowArtifactScope.run
        ? widget.artifacts
        : widget.instanceArtifacts;
    return FlowArtifact.groupByArtifactId(source);
  }

  void _select(FlowArtifactScope scope) {
    if (_scope == scope) return;
    setState(() => _scope = scope);
    widget.onScopeChanged?.call(scope);
  }

  void _toggle(String key) {
    setState(() {
      if (!_expanded.add(key)) _expanded.remove(key);
    });
  }

  void _open(String uri) {
    if (uri.isEmpty) return;
    final opener = widget.onOpenUri ?? StoreOpenService.instance.openStoreUri;
    final context = this.context;
    unawaited(() async {
      try {
        await opener(context, uri);
      } catch (_) {
        // StoreOpenService 已负责提示；产物卡不把后台失败变成整页错误。
      }
    }());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final artifacts = _visible;
    return Card(
      key: const ValueKey('flow-artifact-card'),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.folder_copy_outlined, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(l10n.flowArtifact_title,
                      style: theme.textTheme.titleSmall),
                ),
                if (artifacts.isNotEmpty)
                  Text('${artifacts.length}',
                      style: theme.textTheme.labelMedium),
              ],
            ),
            if (widget.instanceScopeAvailable) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    key: const ValueKey('flow-artifact-tab-run'),
                    label: Text(l10n.flowArtifact_thisRun),
                    selected: _scope == FlowArtifactScope.run,
                    onSelected: (_) => _select(FlowArtifactScope.run),
                  ),
                  ChoiceChip(
                    key: const ValueKey('flow-artifact-tab-instance'),
                    label: Text(l10n.flowArtifact_thisInstance),
                    selected: _scope == FlowArtifactScope.instance,
                    onSelected: (_) => _select(FlowArtifactScope.instance),
                  ),
                ],
              ),
            ],
            if (widget.loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            // 失败提示和已有产物并存：重载抖动不该把卡片内容抹掉。
            if (widget.failed)
              Padding(
                key: const ValueKey('flow-artifact-failed'),
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, size: 16),
                    const SizedBox(width: 8),
                    Expanded(child: Text(l10n.flowArtifact_loadFailed)),
                    if (widget.onRetry != null)
                      TextButton(
                        key: const ValueKey('flow-artifact-retry'),
                        onPressed: widget.onRetry,
                        child: Text(l10n.common_retry),
                      ),
                  ],
                ),
              ),
            if (artifacts.isEmpty && !widget.loading && !widget.failed)
              Padding(
                key: const ValueKey('flow-artifact-empty'),
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    const Icon(Icons.inbox_outlined, size: 16),
                    const SizedBox(width: 8),
                    Expanded(child: Text(l10n.flowArtifact_empty)),
                  ],
                ),
              ),
            if (artifacts.isNotEmpty)
              for (final artifact in artifacts) ..._artifactRows(artifact),
          ],
        ),
      ),
    );
  }

  List<Widget> _artifactRows(FlowArtifact artifact) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final title =
        artifact.title.isNotEmpty ? artifact.title : artifact.artifactId;
    final subtitle = <String>[
      if (artifact.kind.isNotEmpty) artifact.kind,
      l10n.flowArtifact_latest('${artifact.latestVersion}'),
      if (artifact.scope.isNotEmpty) artifact.scope,
    ].join(' · ');
    return [
      const Divider(height: 12),
      Text(title, style: theme.textTheme.bodyMedium),
      if (subtitle.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      for (final version in artifact.versions)
        ..._versionRows(artifact, version),
    ];
  }

  List<Widget> _versionRows(
    FlowArtifact artifact,
    FlowArtifactVersion version,
  ) {
    final l10n = AppLocalizations.of(context);
    final key = '${artifact.artifactId}|${version.version}|${version.filename}';
    final expanded = _expanded.contains(key);
    final created = _createdLabel(version.createdMs);
    final subtitle = <String>[
      if (version.filename.isNotEmpty)
        version.filename
      else
        l10n.flowArtifact_unnamed,
      StoreOpenService.formatBytes(version.size),
      created,
    ].join(' · ');
    return [
      ListTile(
        key: ValueKey('flow-artifact-version-$key'),
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text('v${version.version}'),
        subtitle: Text(subtitle),
        trailing: IconButton(
          key: ValueKey('flow-artifact-toggle-$key'),
          tooltip:
              expanded ? l10n.flowArtifact_collapse : l10n.flowArtifact_expand,
          icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
          onPressed: () => _toggle(key),
        ),
        onTap: version.uri.isEmpty ? null : () => _open(version.uri),
      ),
      if (expanded)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.flowArtifact_versionLine(
                '${version.version}',
                StoreOpenService.formatBytes(version.size),
                created,
              )),
              if (version.filename.isNotEmpty)
                Text(l10n.flowArtifact_filename(version.filename)),
              if (version.hash.isNotEmpty)
                Text(l10n.flowArtifact_sha(version.hash)),
              if (version.note.isNotEmpty)
                Text(l10n.flowArtifact_note(version.note)),
              if (version.uri.isNotEmpty)
                SelectableText(l10n.flowArtifact_uri(version.uri),
                    style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
    ];
  }

  String _createdLabel(int createdMs) {
    if (createdMs <= 0) {
      return AppLocalizations.of(context).flowArtifact_timeUnknown;
    }
    final time = DateTime.fromMillisecondsSinceEpoch(createdMs).toLocal();
    final localizations = MaterialLocalizations.of(context);
    return '${localizations.formatShortDate(time)} '
        '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(time))}';
  }
}

/// 最小的「我的应用」列表（P1-2）。
///
/// 安装态来自主机的 `op: "list"`；打开应用先走 `op: "open"` 换取
/// `install_session_token`，再由 `MiniAppInstalledSessions.open` 用
/// `render` 结果装配镜像会话。这里不缓存授权结论；分享入口只跳到
/// E1-1 已发布版本列表，self 本机自装条目本身不生成分享载荷。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../../screens/jade_slip_editor_screen.dart';
import '../../services/miniapp/miniapp_install_models.dart';
import '../../services/miniapp/miniapp_install_service.dart';
import '../../services/miniapp/miniapp_installed_executor.dart';
import '../../services/miniapp/miniapp_runtime_types.dart';
import '../../services/miniapp/miniapp_session.dart';
import '../../services/miniapp/miniapp_share_service.dart';
import 'miniapp_audit_page.dart';
import 'miniapp_host_screen.dart';
import 'miniapp_lifecycle_sheet.dart';
import 'miniapp_permission_editor.dart';
import 'miniapp_published_versions_screen.dart';
import 'miniapp_share_open_screen.dart';

class MiniAppInstalledAppsScreen extends StatefulWidget {
  const MiniAppInstalledAppsScreen({
    super.key,
    required this.service,
    this.initialApps,
    this.sessionOpener,
    this.groupNameResolver,
  });

  final MiniAppInstallService service;

  /// 测试注入：给了初始名单就不在 initState 里发 list 帧。
  final List<MiniAppInstalledApp>? initialApps;

  /// 测试注入：替换「open + render → 会话」这一段。
  final Future<MiniAppSession> Function(String appId)? sessionOpener;

  /// 测试注入：群共享 scope 的群名查询；生产走 LocalApiService / ChannelDao。
  final MiniAppGroupNameResolver? groupNameResolver;

  @override
  State<MiniAppInstalledAppsScreen> createState() =>
      _MiniAppInstalledAppsScreenState();
}

class _MiniAppInstalledAppsScreenState
    extends State<MiniAppInstalledAppsScreen> {
  late List<MiniAppInstalledApp> _apps;
  late bool _loading;
  String? _error;
  String? _openingAppId;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialApps;
    _apps = initial ?? const <MiniAppInstalledApp>[];
    _loading = initial == null;
    if (initial == null) {
      // 第一帧之后再发帧，避免 initState 里的异步请求卡住首帧构建。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_refresh());
      });
    }
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final apps = await widget.service.list();
      if (!mounted) return;
      setState(() {
        _apps = apps;
      });
    } catch (error) {
      if (!mounted) return;
      final code = error is MiniAppInstallException ? error.code : 'E_OFFLINE';
      final message =
          error is MiniAppInstallException ? error.message : '$error';
      setState(() => _error = '$code: $message');
    } finally {
      // 任何异常都不能把列表永久卡在 loading。
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  void _executeEffect(MiniAppRuntimeEffect effect) {
    final args = effect.args;
    switch (effect.call) {
      case 'clipboard.write':
        final text = args['text'];
        if (text is String) Clipboard.setData(ClipboardData(text: text));
        break;
      case 'ui.openSlip':
        // 从「我的应用」启动的已安装应用不经过 MiniAppHostScreen 的 factory，
        // 必须在这里自己接住跳转，否则看板点玉简会静默无反应。
        if (!mounted) return;
        final raw = args['slipId'];
        final slipId = raw is String ? raw.trim() : '';
        if (slipId.isEmpty) return;
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => JadeSlipEditorScreen(slipId: slipId),
          ),
        );
        break;
      case 'ui.modal':
        final title = args['title'];
        final content = args['content'];
        final confirm = args['confirmText'];
        if (!mounted) return;
        showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(title is String ? title : ''),
            content: content is String ? Text(content) : null,
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(confirm is String ? confirm : '确定'),
              ),
            ],
          ),
        );
        break;
    }
  }

  Future<void> _open(MiniAppInstalledApp app) async {
    if (_openingAppId != null) return;
    setState(() => _openingAppId = app.appId);
    final l10n = AppLocalizations.of(context);
    try {
      final opener = widget.sessionOpener;
      late final MiniAppSession session;
      if (opener != null) {
        session = await opener(app.appId);
        // 注入的会话不会经过 MiniAppHostScreen 的 factory，宿主侧要自己
        // 接上 effect / 关闭回调，否则 ui.openSlip、ui.toast、ui.back 全丢。
        session.onEffect = _executeEffect;
        session.onCloseRequested = () {
          if (mounted) Navigator.of(context).maybePop();
        };
      } else {
        session = await MiniAppInstalledSessions.open(
          service: widget.service,
          appId: app.appId,
          onEffect: _executeEffect,
          onCloseRequested: () {
            if (mounted) Navigator.of(context).maybePop();
          },
        );
      }
      if (!mounted) {
        session.dispose();
        return;
      }
      try {
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => MiniAppHostScreen(
              launch: session.launch,
              session: session,
            ),
          ),
        );
      } finally {
        // 宿主壳不拥有注入的会话；弹出 / 抛错都要在这里回收。
        session.dispose();
      }
    } catch (error) {
      if (!mounted) return;
      final code = error is MiniAppInstallException ? error.code : 'E_OFFLINE';
      final message =
          error is MiniAppInstallException ? error.message : '$error';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('${l10n.miniapp_installFailed}: $code $message')),
      );
    } finally {
      if (mounted) setState(() => _openingAppId = null);
    }
  }

  Future<void> _editPermissions(MiniAppInstalledApp app) async {
    try {
      // 授权边界在主机：detail() 的 get 回包带主机签发的 approval_token，
      // 编辑器只把逐项 decision 交回 permission op，UI 不生成令牌。
      final detail = await widget.service.detail(app.appId);
      if (!mounted) return;
      final saved = await showDialog<bool>(
        context: context,
        builder: (_) => MiniAppPermissionEditor(
          detail: detail,
          groupNameResolver: widget.groupNameResolver,
          onSave: (grants) async {
            try {
              await widget.service.setPermissions(
                appId: app.appId,
                approvalToken: detail.approvalToken,
                grants: grants,
              );
              return null;
            } on MiniAppInstallException catch (error) {
              // E_SCOPE_NOT_GRANTABLE 要留在对话框里点名 capability/scope，
              // 不能吞掉后当成保存成功。
              return formatMiniAppPermissionError(error, grants);
            } catch (error) {
              return '保存授权失败：$error';
            }
          },
        ),
      );
      if (saved != true || !mounted) return;
      await _refresh();
    } on MiniAppInstallException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${error.code}: ${error.message}')),
      );
    }
  }

  /// 审计入口：用既有 op `get` 拉最新 app_audit 行（不新增管理 op）。
  /// 多应用入口合并各行；主机或 list 任一处给了行都可查。
  Future<void> _openAudit(List<MiniAppInstalledApp> apps) async {
    if (apps.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('还没有安装应用')),
        );
      }
      return;
    }
    try {
      final details = await Future.wait(
        apps.map((app) => widget.service.detail(app.appId)).toList(),
      );
      if (!mounted) return;
      // 老主机 / list 回包可能才是唯一的审计行来源：get 没给行时退回
      // list 里带的那一份，但分页元数据仍以主机 get 为准。
      final withRows = <MiniAppInstalledApp>[];
      for (var index = 0; index < details.length; index++) {
        final detail = details[index];
        final fallback = index < apps.length
            ? apps[index].audit
            : const <Map<String, Object?>>[];
        withRows.add(detail.audit.isEmpty && fallback.isNotEmpty
            ? detail.withAuditPage(
                rows: fallback,
                hasMore: detail.auditHasMore,
                total: detail.auditTotal,
                before: detail.auditBefore,
              )
            : detail);
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          // 分页由 MiniAppAuditPage 接：主机 audit_has_more 为真时，用 get
          // 的 audit_before 游标继续翻更早记录，而不是只停在最近 50 条。
          builder: (_) => MiniAppAuditPage(
            service: widget.service,
            details: withRows,
            title: apps.length > 1 ? '全部应用 · 能力调用审计' : null,
          ),
        ),
      );
    } on MiniAppInstallException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${error.code}: ${error.message}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      key: const Key('miniapp-installed-apps'),
      appBar: AppBar(
        title: Text(l10n.miniapp_myApps),
        actions: [
          IconButton(
            key: const Key('miniapp-audit-open'),
            icon: const Icon(Icons.history_outlined),
            tooltip: '能力调用审计（全部应用）',
            onPressed: () => _openAudit(_apps),
          ),
          IconButton(
            key: const Key('miniapp-installed-published'),
            icon: const Icon(Icons.share_outlined),
            tooltip: '已发布版本 / 分享',
            onPressed: () async {
              final shareService = MiniAppShareService();
              try {
                await Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => MiniAppPublishedVersionsScreen(
                      service: shareService,
                    ),
                  ),
                );
              } finally {
                shareService.dispose();
              }
            },
          ),
          IconButton(
            key: const Key('miniapp-installed-open-share'),
            icon: const Icon(Icons.qr_code_scanner),
            tooltip: '扫描 / 打开分享',
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => const MiniAppShareOpenScreen(),
              ),
            ),
          ),
          IconButton(
            key: const Key('miniapp-installed-refresh'),
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _refresh,
          ),
        ],
      ),
      body: _buildBody(l10n),
    );
  }

  Widget _buildBody(AppLocalizations l10n) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(child: Text(_error!));
    }
    if (_apps.isEmpty) {
      return Center(
        key: const Key('miniapp-installed-empty'),
        child: Text(l10n.miniapp_empty),
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        itemCount: _apps.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final app = _apps[index];
          return ListTile(
            key: Key('miniapp-installed-${app.appId}'),
            leading: const Icon(Icons.apps_outlined),
            title: Text(app.name.isEmpty ? app.appId : app.name),
            subtitle: Text(
              '${l10n.miniapp_version} ${app.installedVersion}'
              ' · ${app.source} / ${app.trustTier}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: Key('miniapp-audit-open-${app.appId}'),
                  icon: const Icon(Icons.history_outlined),
                  tooltip: '能力调用审计',
                  onPressed: () => _openAudit(<MiniAppInstalledApp>[app]),
                ),
                IconButton(
                  key: Key('miniapp-lifecycle-open-${app.appId}'),
                  icon: const Icon(Icons.system_update_alt_outlined),
                  tooltip: '检查更新 / 卸载 / 回滚',
                  onPressed: () => unawaited(
                    showMiniAppLifecycleSheet(
                      context: context,
                      service: widget.service,
                      app: app,
                      // draftId 由面板从 get/生命周期信息里取；list 行没有草稿 id，
                      // 不在这里伪造。主机不给 draft_id 时升级按钮应禁用。
                      onChanged: () {
                        if (mounted) unawaited(_refresh());
                      },
                    ),
                  ),
                ),
                IconButton(
                  key: Key('miniapp-grants-${app.appId}'),
                  icon: const Icon(Icons.security_outlined),
                  tooltip: l10n.miniapp_installPermissions,
                  onPressed: () => _editPermissions(app),
                ),
                TextButton(
                  key: Key('miniapp-open-${app.appId}'),
                  onPressed: _openingAppId != null ? null : () => _open(app),
                  child: Text(l10n.miniapp_open),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

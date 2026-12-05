import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../../models/agent_node.dart';
import '../../models/remote_agent.dart';
import '../../service_locator.dart' show getIt;
import '../../services/local_database_service.dart';
import '../../services/she_service.dart';
import '../../storage/pouch_session.dart';
import '../../utils/platform_utils.dart';
import '../../widgets/qr_scanner_view.dart';
import '../models/pairing_payload.dart';
import '../models/uplink.dart';
import '../services/hub_uplink_service.dart';
import '../widgets/peer_pairing_confirm_card.dart';

/// 「加入其他主机」可勾选的本机 Agent：只认本机 Hub 的 peer 条目、不带节点
/// 归属，且排除惜宝——她不在 agents.json 里，勾了也不会出现在 A 侧名册。
List<RemoteAgent> shareableLocalAgents(
  Iterable<RemoteAgent> all,
  String hostId,
) =>
    [
      for (final agent in all)
        if (agent.protocol == ProtocolType.peer &&
            agent.sourcePeerId == hostId &&
            AgentNodeInfo.of(agent).nodeId == null &&
            !SheService.isSheIdentity(agent.id, agent.metadata) &&
            !SheService.isSheIdentity(agent.remoteAgentId))
          agent,
    ];

/// 提供方 A 的「加入其他主机」管理页（设计 §E.2）。
///
/// 状态来自 [HubUplinkService]：进页面拉一次全量，之后靠写操作回包和
/// `uplink_status_changed` 推送收敛。这里不做乐观更新，主机是唯一真相源。
class UplinksScreen extends StatefulWidget {
  const UplinksScreen({super.key, this.service});

  /// 测试可注入；线上取 `getIt<HubUplinkService>()`。
  final HubUplinkService? service;

  static Future<void> show(BuildContext context) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const UplinksScreen()),
    );
  }

  @override
  State<UplinksScreen> createState() => _UplinksScreenState();
}

class _UplinksScreenState extends State<UplinksScreen> {
  late final HubUplinkService _service;
  StreamSubscription<List<Uplink>>? _sub;
  List<Uplink> _uplinks = const <Uplink>[];
  List<_LocalAgent> _localAgents = const <_LocalAgent>[];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? getIt<HubUplinkService>();
    _uplinks = _service.uplinks.value;
    _sub = _service.changes.listen((list) {
      if (!mounted) return;
      setState(() {
        _uplinks = list;
        _loading = false;
        _error = null;
      });
    });
    unawaited(_load());
    unawaited(_loadLocalAgents());
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  Future<void> _load() async {
    final list = await _service.list();
    if (!mounted) return;
    setState(() {
      _uplinks = list;
      _loading = false;
      _error = _service.lastError;
    });
  }

  Future<void> _loadLocalAgents() async {
    final agents = await _UplinkJoinPage.loadLocalAgents();
    if (!mounted) return;
    setState(() => _localAgents = agents);
  }

  Future<UplinkCommandResult> _run(
    Future<UplinkCommandResult> Function() action,
  ) async {
    if (_busy) return UplinkCommandResult.failure('正在等待主机回应');
    setState(() => _busy = true);
    try {
      final result = await action();
      if (!mounted) return result;
      setState(() => _error = result.ok ? null : result.error);
      if (!result.ok && result.error != null) _toast(result.error!);
      return result;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _startJoin(_JoinSource source) async {
    String? link;
    if (source == _JoinSource.scan) {
      if (isDesktopPlatform) {
        _toast('桌面端请用「粘贴加入码」');
        return;
      }
      link = await Navigator.of(context).push<String>(
        MaterialPageRoute<String>(builder: (_) => const _UplinkScanPage()),
      );
    } else {
      link = await showDialog<String>(
        context: context,
        builder: (_) => const _JoinCodeDialog(),
      );
    }
    if (link == null || !mounted) return;
    final joined = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => _UplinkJoinPage(link: link!, service: _service),
        fullscreenDialog: true,
      ),
    );
    if (joined == true && mounted) {
      unawaited(_load());
      unawaited(_loadLocalAgents());
    }
  }

  Future<void> _remove(Uplink uplink) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('移除这台主机？'),
        content: Text(
          '将断开与 ${uplink.displayName} 的连接并清理远端令牌，'
          '本机 Agent 不再共享给对方。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(AppLocalizations.of(context).common_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(AppLocalizations.of(context).common_delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(() => _service.remove(uplink.hostFingerprint));
  }

  Future<void> _changeMode(Uplink uplink, bool managed) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(managed ? '切换到全托管模式？' : '切换到仅共享 Agent？'),
        content: Text(
          managed
              ? '上游主机将获得管理、目录浏览、引擎控制与命令执行能力，'
                  '并默认共享全部本机 Agent。'
              : '上游主机只能调用你勾选的本机 Agent，'
                  '能力位与共享范围会按仅共享档重置。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(AppLocalizations.of(context).common_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(AppLocalizations.of(context).common_confirm),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(() => _service.update(
          uplink.hostFingerprint,
          mode: managed ? Uplink.managedMode : Uplink.shareMode,
        ));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('加入其他主机'),
        actions: [
          IconButton(
            tooltip: AppLocalizations.of(context).common_refresh,
            icon: const Icon(Icons.refresh),
            onPressed: _busy ? null : () => unawaited(_load()),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
          children: [
            _buildJoinCard(context),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _error!,
                  style: TextStyle(color: colorScheme.onErrorContainer),
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (_loading && _uplinks.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_uplinks.isEmpty)
              _buildEmpty(context)
            else
              for (final uplink in _uplinks)
                _UplinkCard(
                  key: ValueKey<String>(uplink.hostFingerprint),
                  uplink: uplink,
                  localAgents: _localAgents,
                  service: _service,
                  busy: _busy,
                  run: _run,
                  onChangeMode: (managed) => _changeMode(uplink, managed),
                  onRemove: () => _remove(uplink),
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildJoinCard(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Text(
              '把本机 Agent 共享给其他主机',
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          ListTile(
            leading: Icon(Icons.qr_code_scanner, color: colorScheme.primary),
            title: const Text('扫码加入'),
            subtitle: const Text('扫描对方主机的加入码'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _busy ? null : () => unawaited(_startJoin(_JoinSource.scan)),
          ),
          ListTile(
            leading: Icon(Icons.link, color: colorScheme.primary),
            title: const Text('粘贴加入码'),
            subtitle: const Text('粘贴 shepaw://peer 链接'),
            trailing: const Icon(Icons.chevron_right),
            onTap:
                _busy ? null : () => unawaited(_startJoin(_JoinSource.paste)),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Icon(Icons.hub_outlined, size: 48, color: colorScheme.outline),
          const SizedBox(height: 12),
          Text('还没有加入其他主机', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          Text(
            '扫码或粘贴加入码后，选择要导出的本机 Agent。',
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

enum _JoinSource { scan, paste }

/// 从二维码原文取加入码，顺手挡掉 Rust `parse_peer_qr` 不认的格式
/// （主机要求 `local` 端点，App 的通用解析器比它宽）。
PeerPairingInfo? _joinInfo(String raw) {
  final info = PeerPairingInfo.tryParse(raw.trim());
  if (info == null || info.localEndpoint == null) return null;
  return info;
}

/// 复用配对扫码壳：这里只认码，配对握手由主机的 `uplink_join_req` 完成。
class _UplinkScanPage extends StatelessWidget {
  const _UplinkScanPage();

  @override
  Widget build(BuildContext context) {
    return QrScannerView(
      title: '扫描加入码',
      hint: '扫描对方主机出示的 shepaw://peer 加入码',
      unsupportedBody: const Text('桌面端没有摄像头，请改用「粘贴加入码」'),
      onPayload: (raw) async {
        if (_joinInfo(raw) == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('不是可用的主机加入码')),
          );
          return QrScannerOutcome.retry;
        }
        Navigator.of(context).pop(raw.trim());
        return QrScannerOutcome.consumed;
      },
    );
  }
}

class _JoinCodeDialog extends StatefulWidget {
  const _JoinCodeDialog();

  @override
  State<_JoinCodeDialog> createState() => _JoinCodeDialogState();
}

class _JoinCodeDialogState extends State<_JoinCodeDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) return;
    _controller.text = text;
    if (mounted) setState(() => _error = null);
  }

  void _submit() {
    final raw = _controller.text.trim();
    if (_joinInfo(raw) == null) {
      setState(() => _error = '加入码无效，请粘贴完整的 shepaw://peer 链接');
      return;
    }
    Navigator.of(context).pop(raw);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: const Text('粘贴加入码'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _controller,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'shepaw://peer?...',
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.content_paste, size: 18),
              label: const Text('从剪贴板粘贴'),
              onPressed: () => unawaited(_paste()),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_cancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(l10n.common_next),
        ),
      ],
    );
  }
}

/// 加入流程第二步：模式 → 勾选本机 Agent → `uplink_join_req`。
class _UplinkJoinPage extends StatefulWidget {
  const _UplinkJoinPage({required this.link, required this.service});

  final String link;
  final HubUplinkService service;

  /// 本机 Hub 直接管理的 Agent（不含其他工作节点通过名册同步过来的）。
  static Future<List<_LocalAgent>> loadLocalAgents() async {
    try {
      final session = await PouchSessionStore.readActive();
      final hostId = session?.hostPeerId ?? '';
      if (hostId.isEmpty || !getIt.isRegistered<LocalDatabaseService>()) {
        return const <_LocalAgent>[];
      }
      final all = await getIt<LocalDatabaseService>().getAllRemoteAgents();
      final agents = <_LocalAgent>[
        for (final agent in shareableLocalAgents(all, hostId))
          _LocalAgent(
            id: (agent.remoteAgentId?.trim().isNotEmpty ?? false)
                ? agent.remoteAgentId!.trim()
                : agent.id,
            name: agent.name,
          ),
      ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return agents;
    } catch (_) {
      return const <_LocalAgent>[];
    }
  }

  @override
  State<_UplinkJoinPage> createState() => _UplinkJoinPageState();
}

class _UplinkJoinPageState extends State<_UplinkJoinPage> {
  bool _confirmed = false;
  String _mode = Uplink.shareMode;
  bool _shareAll = false;
  int _maxConcurrency = 0;
  final Set<String> _selected = <String>{};
  final _nameController = TextEditingController();
  List<_LocalAgent> _agents = const <_LocalAgent>[];
  bool _submitting = false;
  String? _error;

  PeerPairingInfo? get info => _joinInfo(widget.link);

  @override
  void initState() {
    super.initState();
    _nameController.text = info?.displayName ?? '';
    unawaited(_loadAgents());
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _loadAgents() async {
    final agents = await _UplinkJoinPage.loadLocalAgents();
    if (!mounted) return;
    setState(() => _agents = agents);
  }

  void _selectMode(String mode) {
    if (_mode == mode) return;
    setState(() {
      _mode = mode;
      // 跟主机的 `UplinkMode::default_share_all_agents` 对齐：
      // 全托管默认共享全部，仅共享默认按勾选名单导出。
      _shareAll = mode == Uplink.managedMode;
    });
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final result = await widget.service.join(
        link: widget.link.trim(),
        mode: _mode,
        sharedAgents: _selected.toList()..sort(),
        shareAllAgents: _shareAll,
        maxConcurrency: _maxConcurrency,
        hostName: _nameController.text.trim().isEmpty
            ? null
            : _nameController.text.trim(),
      );
      if (!mounted) return;
      if (!result.ok) {
        setState(() => _error = result.error ?? '加入失败');
        return;
      }
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final parsed = info;
    if (parsed == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('加入其他主机')),
        body: const Center(child: Text('加入码无效')),
      );
    }
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('加入其他主机'),
        automaticallyImplyLeading: _confirmed,
      ),
      body: !_confirmed
          ? PeerPairingConfirmCard(
              info: parsed,
              confirmLabel: l10n.common_next,
              onConfirm: () => setState(() => _confirmed = true),
              onCancel: () => Navigator.of(context).pop(false),
              warnings: const [
                Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: Text('下一步只选择要共享的本机 Agent，不会立刻连上对方。'),
                ),
              ],
            )
          : _buildForm(context, parsed),
    );
  }

  Widget _buildForm(BuildContext context, PeerPairingInfo parsed) {
    final colorScheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('加入 ${parsed.displayName ?? parsed.fingerprint}',
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          formatPairingFingerprint(parsed.fingerprint),
          style: TextStyle(
            fontFamily: 'monospace',
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _nameController,
          decoration: const InputDecoration(
            labelText: '备注名（可选）',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        Text('共享模式', style: Theme.of(context).textTheme.titleSmall),
        RadioGroup<String>(
          groupValue: _mode,
          onChanged: (value) => _selectMode(value ?? Uplink.shareMode),
          child: const Column(
            children: [
              RadioListTile<String>(
                title: Text('仅共享 Agent'),
                subtitle: Text('对方只能调用你勾选的本机 Agent'),
                value: Uplink.shareMode,
              ),
              RadioListTile<String>(
                title: Text('全托管模式'),
                subtitle: Text('开放管理、目录浏览、引擎控制与命令执行能力'),
                value: Uplink.managedMode,
              ),
            ],
          ),
        ),
        SwitchListTile(
          title: const Text('共享全部本机 Agent'),
          value: _shareAll,
          onChanged: (value) => setState(() => _shareAll = value),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text('要导出的本机 Agent',
              style: Theme.of(context).textTheme.titleSmall),
        ),
        if (_agents.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              '没有读到本机 Agent；仍可加入，之后再在列表里调整。',
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
          )
        else
          for (final agent in _agents)
            CheckboxListTile(
              value: _shareAll || _selected.contains(agent.id),
              title: Text(agent.name),
              subtitle: Text(agent.id, style: const TextStyle(fontSize: 11)),
              onChanged: _shareAll
                  ? null
                  : (value) {
                      setState(() {
                        if (value == true) {
                          _selected.add(agent.id);
                        } else {
                          _selected.remove(agent.id);
                        }
                      });
                    },
            ),
        const Divider(height: 1),
        Row(
          children: [
            const Expanded(child: Text('最大并发（0 = 跟随整机上限）')),
            DropdownButton<int>(
              value: _maxConcurrency,
              items: const [
                DropdownMenuItem<int>(value: 0, child: Text('自动')),
                DropdownMenuItem<int>(value: 1, child: Text('1')),
                DropdownMenuItem<int>(value: 2, child: Text('2')),
                DropdownMenuItem<int>(value: 4, child: Text('4')),
                DropdownMenuItem<int>(value: 8, child: Text('8')),
              ],
              onChanged: (value) =>
                  setState(() => _maxConcurrency = value ?? 0),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: colorScheme.error)),
        ],
        const SizedBox(height: 20),
        FilledButton.icon(
          icon: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.link),
          label: Text(_submitting ? '正在加入…' : '加入并共享'),
          onPressed: _submitting ? null : () => unawaited(_submit()),
        ),
      ],
    );
  }
}

/// 一条 uplinks 记录的展示与写操作。
///
/// 所有开关都发 `uplink_update_req`，成功后由主机回包统一刷新，避免
/// 本地乐观状态与主机校验（例如「最多一条 manage」）打架。
class _UplinkCard extends StatelessWidget {
  const _UplinkCard({
    super.key,
    required this.uplink,
    required this.localAgents,
    required this.service,
    required this.busy,
    required this.run,
    required this.onChangeMode,
    required this.onRemove,
  });

  final Uplink uplink;
  final List<_LocalAgent> localAgents;
  final HubUplinkService service;
  final bool busy;
  final Future<UplinkCommandResult> Function(
    Future<UplinkCommandResult> Function() action,
  ) run;
  final void Function(bool managed) onChangeMode;
  final VoidCallback onRemove;

  void _update(String fp, Map<String, dynamic> Function() frame) {
    // 统一走页面的 _run：失败要出 toast，进行中要禁用重复点击。
    unawaited(run(() => _apply(fp, frame())));
  }

  Future<UplinkCommandResult> _apply(
    String fp,
    Map<String, dynamic> fields,
  ) {
    // fields 与 updateFrame 同构，这里再组装一次是为了让调用点只写字段。
    return service.update(
      fp,
      enabled: fields['enabled'] as bool?,
      mode: fields['mode'] as String?,
      capabilities: (fields['capabilities'] as List?)?.cast<String>(),
      shareAllAgents: fields['share_all_agents'] as bool?,
      sharedAgents: (fields['shared_agents'] as List?)?.cast<String>(),
      shareResume: fields['share_resume'] as bool?,
      shareSoul: fields['share_soul'] as bool?,
      archiveExternal: fields['archive_external'] as bool?,
      maxConcurrency: fields['max_concurrency'] as int?,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final fp = uplink.hostFingerprint;
    final status = !uplink.enabled
        ? '已暂停'
        : (!uplink.online ? '离线' : uplink.transportLabel);
    final statusColor = !uplink.enabled || !uplink.online
        ? colorScheme.outline
        : colorScheme.primary;
    final agents = _agentRows();

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: Icon(Icons.hub_outlined, color: statusColor),
            title: Text(uplink.displayName),
            subtitle: Text(formatPairingFingerprint(fp)),
            trailing: Chip(
              label: Text(status),
              labelStyle: TextStyle(color: statusColor),
              visualDensity: VisualDensity.compact,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                _InfoChip(
                  icon: Icons.bolt_outlined,
                  label: '活跃回合 ${uplink.activeTurns}',
                ),
                _InfoChip(
                    icon: Icons.security_outlined, label: uplink.modeLabel),
                if (uplink.capabilities.isNotEmpty)
                  _InfoChip(
                    icon: Icons.extension_outlined,
                    label: uplink.capabilities.join(' / '),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            title: const Text('全托管模式'),
            subtitle: const Text('切换会按模式重置能力位与共享范围'),
            value: uplink.isManaged,
            onChanged: busy ? null : (value) => onChangeMode(value),
          ),
          SwitchListTile(
            title: const Text('共享全部本机 Agent'),
            value: uplink.shareAllAgents,
            onChanged: busy
                ? null
                : (value) => _update(fp, () => {'share_all_agents': value}),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text('已共享 Agent',
                style: Theme.of(context).textTheme.titleSmall),
          ),
          if (agents.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Text('还没有共享任何本机 Agent'),
            )
          else
            for (final agent in agents)
              CheckboxListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                title: Text(agent.name),
                subtitle: Text(agent.id, style: const TextStyle(fontSize: 11)),
                value: uplink.shareAllAgents ||
                    uplink.sharedAgents.contains(agent.id),
                onChanged: busy || uplink.shareAllAgents
                    ? null
                    : (value) {
                        final next = <String>{...uplink.sharedAgents};
                        if (value == true) {
                          next.add(agent.id);
                        } else {
                          next.remove(agent.id);
                        }
                        _update(fp, () => {'shared_agents': next.toList()});
                      },
              ),
          ExpansionTile(
            title: const Text('高级设置'),
            childrenPadding: const EdgeInsets.only(bottom: 8),
            children: [
              SwitchListTile(
                title: const Text('归档外部会话'),
                subtitle: const Text('archive_external'),
                value: uplink.archiveExternal,
                onChanged: busy
                    ? null
                    : (value) => _update(fp, () => {'archive_external': value}),
              ),
              SwitchListTile(
                title: const Text('共享 Soul'),
                subtitle: const Text('share_soul'),
                value: uplink.shareSoul,
                onChanged: busy
                    ? null
                    : (value) => _update(fp, () => {'share_soul': value}),
              ),
              SwitchListTile(
                title: const Text('共享会话简历'),
                value: uplink.shareResume,
                onChanged: busy
                    ? null
                    : (value) => _update(fp, () => {'share_resume': value}),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    const Expanded(child: Text('最大并发（0 = 跟随整机上限）')),
                    DropdownButton<int>(
                      value: uplink.maxConcurrency,
                      items: [
                        const DropdownMenuItem<int>(
                            value: 0, child: Text('自动')),
                        for (final value in {
                          1,
                          2,
                          4,
                          8,
                          if (uplink.maxConcurrency > 0) uplink.maxConcurrency,
                        })
                          DropdownMenuItem<int>(
                            value: value,
                            child: Text('$value'),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (value) => _update(
                                fp,
                                () => {'max_concurrency': value ?? 0},
                              ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  icon: Icon(uplink.enabled
                      ? Icons.pause_circle_outline
                      : Icons.play_circle_outline),
                  label: Text(uplink.enabled ? '暂停' : '恢复'),
                  onPressed: busy
                      ? null
                      : () => _update(fp, () => {'enabled': !uplink.enabled}),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  icon: Icon(Icons.delete_outline, color: colorScheme.error),
                  label: Text('移除', style: TextStyle(color: colorScheme.error)),
                  onPressed: busy ? null : onRemove,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 本机 Agent + 配置里残留但本机已不存在的 id，都列出来供取消勾选。
  List<_LocalAgent> _agentRows() {
    final rows = <_LocalAgent>[...localAgents];
    final known = <String>{for (final agent in rows) agent.id};
    for (final id in uplink.sharedAgents) {
      if (known.add(id)) rows.add(_LocalAgent(id: id, name: id));
    }
    return rows;
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Chip(
      avatar: Icon(icon, size: 16),
      label: Text(label),
      visualDensity: VisualDensity.compact,
    );
  }
}

class _LocalAgent {
  const _LocalAgent({required this.id, required this.name});

  final String id;
  final String name;
}

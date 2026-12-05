import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../config/product_features.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../../service_locator.dart' show getIt;
import '../../services/contacts_directory.dart';
import '../../storage/store_service.dart';
import '../models/paired_peer.dart';
import '../peer_detail_sections.dart';
import '../peer_device_actions.dart';
import '../services/peer_connection_manager.dart';
import '../widgets/peer_agent_manage_panel.dart';
import 'peer_chat_screen.dart';
import 'engine_management_screen.dart';
import '../widgets/peer_device_icon.dart';

/// 宿主方 B 对工作节点的储物袋访问策略帧（设计 B.3 / E.1）。
const String kWorkerPolicySetReq = 'worker_policy_set_req';
const String kWorkerPolicySetResp = 'worker_policy_set_resp';

/// 「储物袋访问权限」三个选项。
/// TODO(l10n): 这几个新文案还没有 .arb 键，先统一用中文纯字符串，
/// 等 l10n 生成后再换成 AppLocalizations。
const List<({String value, String label, String hint})>
    kWorkerPouchAccessOptions = [
  (
    value: WorkerPouchAccess.standard,
    label: '标准',
    hint: '按标准储物袋权限读取公共与所属空间',
  ),
  (
    value: WorkerPouchAccess.scoped,
    label: '仅当前任务',
    hint: '只放行本次任务或工作流绑定的空间',
  ),
  (
    value: WorkerPouchAccess.none,
    label: '完全隔离',
    hint: '派活时不签发令牌，远程 Agent 接触不到储物袋',
  ),
];

/// 策略改成功后刷新通讯录快照。主机推来的 `agent_list_resp` 只更新名单本身，
/// [ContactsDirectory] 的旧快照还会让退出重进设置页读回修改前的 pouch_access。
/// 刷新失败也不能把已经生效的策略报成操作失败，所以异常就地吞掉。
Future<void> refreshDirectoryAfterPolicyChange({
  required bool registered,
  required Future<void> Function() refresh,
}) async {
  if (!registered) return;
  try {
    await refresh();
  } catch (_) {}
}

/// 策略帧固定发往本机已登录的主机；`node_id` 是工作节点指纹。
Map<String, dynamic> buildWorkerPolicySetRequest({
  required String requestId,
  required String nodeId,
  required String pouchAccess,
}) =>
    <String, dynamic>{
      'type': kWorkerPolicySetReq,
      'request_id': requestId,
      'node_id': nodeId,
      'pouch_access': WorkerPouchAccess.normalize(pouchAccess),
    };

/// 只认本机主机这条连接上、与本次 `request_id` 对应的回包。
bool matchesWorkerPolicySetResponse({
  required Map<String, dynamic> frame,
  required String peerId,
  required String hostPeerId,
  required String requestId,
}) =>
    peerId == hostPeerId &&
    frame['type'] == kWorkerPolicySetResp &&
    frame['request_id'] == requestId;

/// P2P 设备设置页面
///
/// 可修改备注名称、查看设备信息、删除配对等。
class PeerSettingsScreen extends StatefulWidget {
  final PairedPeer peer;

  /// 通讯录里那一行的快照。
  ///
  /// 主机名单里的设备用的是主机侧的 id，本机 `paired_peers` 表里没有它：
  /// 在线状态、Agent 归属都只能靠通讯录算好的结果，不能拿 peer.id 去查本机。
  /// 从会话页进来时没有这一行，退回按 peer 自己判断。
  final ContactDevice? device;

  /// 嵌在桌面右栏时没有可弹出的路由。删除成功后由外层收起面板。
  final VoidCallback? onDeleted;

  /// 嵌在桌面右栏时，新建 Agent 由外层铺在右栏，不再推进嵌套 Navigator。
  final ValueChanged<String?>? onAddAgent;

  const PeerSettingsScreen({
    super.key,
    required this.peer,
    this.device,
    this.onDeleted,
    this.onAddAgent,
  });

  /// 返回 true 表示 peer 被删除了
  static Future<bool?> show(
    BuildContext context,
    PairedPeer peer, {
    ContactDevice? device,
  }) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PeerSettingsScreen(peer: peer, device: device),
      ),
    );
  }

  @override
  State<PeerSettingsScreen> createState() => _PeerSettingsScreenState();
}

class _PeerSettingsScreenState extends State<PeerSettingsScreen> {
  /// 通讯录里这一行的快照。没有显式传入时按指纹从最新快照里找一行。
  late ContactDevice? _device;
  late String _deviceName;
  late bool _isConnected;
  late String _pouchAccess;
  bool _isMaster = false;
  bool _reconnecting = false;
  bool _policyBusy = false;
  bool _policyTouched = false;
  StreamSubscription<void>? _peerListSub;
  StreamSubscription<ContactsView>? _directorySub;
  final Uuid _uuid = const Uuid();

  @override
  void initState() {
    super.initState();
    _device = widget.device ?? _lookupDevice();
    _deviceName = widget.peer.deviceName;
    _isConnected = _onlineFrom(_device);
    _pouchAccess = _device?.peer.pouchAccess ?? widget.peer.pouchAccess;
    _peerListSub = PeerConnectionManager.instance.peerListChanged.listen((_) {
      _refreshConnectionState();
    });
    // 桌面右栏是按 peer.id 建 key 挂载的，列表里改名后右栏不会重建，
    // 只能靠通讯录的快照自己跟上。
    if (getIt.isRegistered<ContactsDirectory>()) {
      _directorySub = getIt<ContactsDirectory>().snapshots.listen((view) {
        if (!mounted) return;
        final fresh = _device == null
            ? null
            : view.devices
                .where((item) => item.rowKey == _device!.rowKey)
                .firstOrNull;
        if (fresh == null) return;
        setState(() {
          _device = fresh;
          _deviceName = fresh.peer.deviceName;
          _isConnected = _onlineFrom(fresh);
          // 主机名册的策略是真相源；用户刚在本地改过就别用旧快照回卷。
          if (!_policyTouched && !_policyBusy) {
            _pouchAccess = fresh.peer.pouchAccess;
          }
        });
      });
    }
    _loadMaster();
  }

  /// 从会话页、桌面右栏进来时拿不到通讯录那一行，按指纹自己找。
  ContactDevice? _lookupDevice() {
    if (!getIt.isRegistered<ContactsDirectory>()) return null;
    final fingerprint = widget.peer.fingerprint.trim().toLowerCase();
    if (fingerprint.isEmpty) return null;
    return getIt<ContactsDirectory>()
        .latest
        ?.devices
        .where(
            (item) => item.peer.fingerprint.trim().toLowerCase() == fingerprint)
        .firstOrNull;
  }

  /// 名单还没同步回来、由 Agent 名单补出来的节点行。它没有真正的配对记录，
  /// 配对时间、发起方、删除配对这些都不成立。
  bool get _isUnlistedNode =>
      _device != null && _device!.peer.id.startsWith('node:');

  /// 管理 / 查询请求要发往的主机。名单设备的 id 是主机侧的，直接发没人认。
  String get _hostPeerId {
    if (_device == null) return widget.peer.id;
    final host = getIt.isRegistered<ContactsDirectory>()
        ? getIt<ContactsDirectory>().latest?.host?.id
        : null;
    return host ?? widget.peer.id;
  }

  /// 储物袋策略帧只由宿主方 B 处理，哪怕从会话页进来没带通讯录那一行，
  /// 也要发给当前登录的主机，不能发给工作节点自己的 id。
  String get _policyHostPeerId {
    final host = getIt.isRegistered<ContactsDirectory>()
        ? getIt<ContactsDirectory>().latest?.host?.id
        : null;
    return host ?? _hostPeerId;
  }

  /// 名单设备的在线状态由通讯录算好；本机配对过的才能查连接管理器。
  bool _onlineFrom(ContactDevice? device) {
    if (device != null) return device.online;
    return PeerConnectionManager.instance.getPeerState(widget.peer.id) ==
        PeerConnectionState.connected;
  }

  Future<void> _loadMaster() async {
    final master = await StoreService.instance.masterDeviceId();
    if (!mounted) return;
    setState(() => _isMaster = master == widget.peer.fingerprint);
  }

  @override
  void dispose() {
    _peerListSub?.cancel();
    _directorySub?.cancel();
    super.dispose();
  }

  void _refreshConnectionState() {
    // 名单设备的在线状态只有通讯录知道，连接管理器里查不到它的 id。
    if (_device != null) return;
    final connected =
        PeerConnectionManager.instance.getPeerState(widget.peer.id) ==
            PeerConnectionState.connected;
    if (mounted && connected != _isConnected) {
      setState(() => _isConnected = connected);
    }
  }

  Future<void> _editName() async {
    final newName = await PeerDeviceActions.rename(context, widget.peer);
    if (newName == null || !mounted) return;
    setState(() => _deviceName = newName);
  }

  void _startChat() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PeerChatScreen(peer: widget.peer),
      ),
    );
  }

  Future<void> _openEngineManagement() {
    return EngineManagementScreen.show(context, peerId: widget.peer.id);
  }

  /// 修改宿主方 B 对这个工作节点的储物袋访问策略。
  ///
  /// 请求走已登录主机的控制连接（`worker_policy_set_req`），按 request_id
  /// 等 `worker_policy_set_resp`；只有收到 ok 才改本地选中态。
  Future<void> _setPouchAccess(String value) async {
    if (_policyBusy || value == _pouchAccess) return;
    final nodeId = (_device?.peer ?? widget.peer).fingerprint.trim();
    final hostPeerId = _policyHostPeerId;
    if (nodeId.isEmpty) return;
    final requestId = _uuid.v4();
    final frame = buildWorkerPolicySetRequest(
      requestId: requestId,
      nodeId: nodeId,
      pouchAccess: value,
    );
    setState(() => _policyBusy = true);
    final done = Completer<Map<String, dynamic>>();
    final sub = PeerConnectionManager.instance.controlEvents.listen(
      (event) {
        if (!mounted || done.isCompleted) return;
        if (matchesWorkerPolicySetResponse(
          frame: event.data,
          peerId: event.peerId,
          hostPeerId: hostPeerId,
          requestId: requestId,
        )) {
          done.complete(event.data);
          return;
        }
        // 没登录时主机不回 worker_policy_set_resp，直接弹重新登录，别苦等超时。
        if (event.peerId == hostPeerId &&
            event.type == 'pouch_login_required') {
          done.completeError(
            StateError(AppLocalizations.of(context).pouch_reloginTitle),
          );
        }
      },
      onError: (Object error) {
        if (!done.isCompleted) done.completeError(error);
      },
      onDone: () {
        if (!done.isCompleted) done.completeError(StateError('控制帧通道已关闭'));
      },
    );
    try {
      final sent = await PeerConnectionManager.instance.sendControl(
        hostPeerId,
        frame,
      );
      if (!sent) throw StateError('主机未连接');
      final reply = await done.future.timeout(const Duration(seconds: 8));
      if (reply['ok'] != true) {
        throw StateError(reply['error'] as String? ??
            reply['code'] as String? ??
            '主机拒绝了策略修改');
      }
      if (!mounted) return;
      // 老主机回包可能不带 pouch_access，这时以本次请求的取值为准。
      final confirmed = reply['pouch_access'];
      setState(() {
        _pouchAccess = WorkerPouchAccess.values.contains(confirmed)
            ? confirmed as String
            : value;
        _policyTouched = true;
        _policyBusy = false;
      });
      // 不 await：别让通讯录刷新拖住控制帧订阅的收尾。
      unawaited(refreshDirectoryAfterPolicyChange(
        registered: getIt.isRegistered<ContactsDirectory>(),
        refresh: () => getIt<ContactsDirectory>().refresh(),
      ));
    } catch (error) {
      if (!mounted) return;
      setState(() => _policyBusy = false);
      // TODO(l10n): 超时文案也待补 .arb 键。
      final message = error is TimeoutException ? '等待主机回复超时，请稍后重试' : '$error';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).peerSettings_agentOpFailed(message),
          ),
        ),
      );
    } finally {
      await sub.cancel();
    }
  }

  Future<void> _deletePeer() async {
    final confirm = await PeerDeviceActions.confirmDelete(
      context,
      widget.peer,
      isHost: _device?.isHost ?? widget.peer.isHost,
      isThisDevice: _device?.isThisDevice ?? false,
    );
    if (!confirm || !mounted) return;

    final removed = await PeerDeviceActions.delete(context, widget.peer);
    if (!removed || !mounted) return;
    final onDeleted = widget.onDeleted;
    if (onDeleted != null) {
      onDeleted();
    } else {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final device = _device;
    final isHost = device?.isHost ?? widget.peer.isHost;
    final section = device?.section ??
        (widget.peer.effectiveRole == NodeRole.worker
            ? ContactSection.worker
            : ContactSection.pcClient);
    // 只有开了对应能力位的工作节点会跑 Agent / 引擎；客户端上这些区块没有意义。
    final peer = device?.peer ?? widget.peer;
    final sections = PeerDetailSections.of(
      isHost: isHost,
      section: section,
      unlistedNode: _isUnlistedNode,
      hasAgents: device?.agents.isNotEmpty ?? false,
      capabilities: peer.effectiveCapabilities,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.peerSettings_title),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const SizedBox(height: 24),
          _buildHeader(l10n),
          if (_buildQuickActions(l10n) case final actions?) ...[
            const SizedBox(height: 16),
            actions,
          ],
          if (sections.showAgents) ...[
            const SizedBox(height: 8),
            PeerAgentManagePanel(
              // 管理请求走主机：名单里的工作节点用的是主机侧 id，直接发没人认。
              peerId: _hostPeerId,
              // 面板自己没有「可管理」开关：没有 manage 能力位就按离线只读
              // 渲染（只列本机缓存，不出现新建/删除/启停入口）。
              isPeerConnected: _isConnected && sections.showManageAgents,
              nodeId: device?.nodeId,
              agentIds: device?.agents.map((a) => a.id).toSet(),
              // 桌面右栏的「新建 Agent」入口同样受 manage 能力位约束。
              onAddAgent: sections.showManageAgents ? widget.onAddAgent : null,
            ),
          ],

          // 只有本机主机和含 engine_control 能力位的工作节点能管引擎。
          if (sections.showEngine) ...[
            const SizedBox(height: 16),
            _buildSection(context, l10n.peerSettings_engineLabel, [
              ListTile(
                leading: const Icon(Icons.memory),
                title: Text(l10n.engineManagement_title),
                subtitle: Text(_isConnected
                    ? l10n.engineManagement_entryHint
                    : l10n.peerSettings_engineOfflineHint),
                trailing: const Icon(Icons.chevron_right),
                enabled: _isConnected,
                onTap: _isConnected
                    ? () => unawaited(_openEngineManagement())
                    : null,
              ),
            ]),
          ],

          if (section == ContactSection.worker && !isHost) ...[
            const SizedBox(height: 16),
            _buildPouchAccessSection(),
          ],

          const SizedBox(height: 8),
          _buildAboutSection(l10n),

          const SizedBox(height: 24),

          // 危险操作。名单还没同步回来的节点行没有真正的配对记录，删了没意义。
          if (sections.showDelete)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: OutlinedButton.icon(
                onPressed: _deletePeer,
                icon: Icon(Icons.delete_forever, color: colorScheme.error),
                label: Text(l10n.peerSettings_deletePairing,
                    style: TextStyle(color: colorScheme.error)),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: colorScheme.error),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _reconnect() async {
    if (_reconnecting) return;
    setState(() => _reconnecting = true);
    final ok = _device?.isHost ?? widget.peer.isHost
        ? await _reconnectHost()
        : await _reconnectPeer();
    if (!mounted) return;
    setState(() => _reconnecting = false);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).contacts_reconnectFailed),
        ),
      );
    }
  }

  Future<bool> _reconnectHost() async {
    if (!getIt.isRegistered<ContactsDirectory>()) return false;
    return getIt<ContactsDirectory>().reconnectHost();
  }

  Future<bool> _reconnectPeer() async {
    try {
      await PeerConnectionManager.instance.connectToPeer(widget.peer);
    } catch (_) {
      return false;
    }
    await _refreshFromDirectory();
    return PeerConnectionManager.instance.getPeerState(widget.peer.id) ==
        PeerConnectionState.connected;
  }

  Future<void> _refreshFromDirectory() async {
    if (!getIt.isRegistered<ContactsDirectory>()) return;
    await getIt<ContactsDirectory>().refresh();
  }

  Widget _buildHeader(AppLocalizations l10n) {
    final colorScheme = Theme.of(context).colorScheme;
    final onlineColor = AppColors.onlineFor(Theme.of(context).brightness);
    final device = _device;
    final isHost = device?.isHost ?? widget.peer.isHost;
    final section = device?.section ??
        (widget.peer.effectiveRole == NodeRole.worker
            ? ContactSection.worker
            : ContactSection.pcClient);

    return Center(
      child: Column(
        children: [
          PeerDeviceIcon(peer: widget.peer, size: 80, borderRadius: 20),
          const SizedBox(height: 12),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  _deviceName,
                  style: Theme.of(context).textTheme.titleLarge,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.edit, size: 18),
                tooltip: l10n.peerSettings_editAliasTitle,
                onPressed: _editName,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.circle,
                size: 10,
                color: _isConnected ? onlineColor : Colors.grey,
              ),
              const SizedBox(width: 6),
              Text(
                _isConnected
                    ? l10n.peerSettings_online
                    : l10n.peerSettings_offline,
                style: TextStyle(
                  color: _isConnected ? onlineColor : Colors.grey,
                ),
              ),
              // 离线时这里就是重连入口，不用再去翻列表。
              if (!_isConnected) ...[
                const SizedBox(width: 8),
                _reconnecting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : TextButton(
                        onPressed: _reconnect,
                        child: Text(l10n.peerSettings_reconnect),
                      ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [
              if (isHost)
                _tag(l10n.contacts_host, colorScheme.tertiaryContainer,
                    colorScheme.onTertiaryContainer),
              if (device?.isThisDevice == true)
                _tag(l10n.contacts_thisDevice, colorScheme.primaryContainer,
                    colorScheme.onPrimaryContainer),
              if (section == ContactSection.worker && !isHost)
                _tag(l10n.contacts_workerNodes, colorScheme.secondaryContainer,
                    colorScheme.onSecondaryContainer),
              if (_isMaster)
                _tag(l10n.storage_masterBadge, colorScheme.primaryContainer,
                    colorScheme.onPrimaryContainer),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tag(String label, Color background, Color foreground) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: foreground,
          ),
        ),
      );

  /// 快捷操作只放「发消息」。设备聊天开关关着时这一行整个不出现。
  Widget? _buildQuickActions(AppLocalizations l10n) {
    if (!ProductFeatures.deviceChatUiEnabled) return null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: [
          OutlinedButton.icon(
            onPressed: _startChat,
            icon: const Icon(Icons.chat_bubble_outline, size: 18),
            label: Text(l10n.peerSettings_startChat),
          ),
        ],
      ),
    );
  }

  /// 不常看的信息收进折叠区，指纹可以复制。
  Widget _buildAboutSection(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ExpansionTile(
        title: Text(l10n.peerSettings_sectionAbout),
        children: [
          ListTile(
            leading: const Icon(Icons.fingerprint),
            title: Text(l10n.peerSettings_fingerprint),
            subtitle: Text(_formatFingerprint(widget.peer.fingerprint)),
            trailing: IconButton(
              icon: const Icon(Icons.copy, size: 18),
              tooltip: l10n.common_copy,
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: widget.peer.fingerprint),
                );
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(l10n.peerSettings_copied)),
                );
              },
            ),
          ),
          if (!_isUnlistedNode)
            ListTile(
              leading: const Icon(Icons.calendar_today),
              title: Text(l10n.peerSettings_pairedAt),
              subtitle: Text(_formatDate(widget.peer.pairedAt)),
            ),
          if (widget.peer.pairingRole != null && !_isUnlistedNode)
            ListTile(
              leading: Icon(
                widget.peer.pairingRole == PeerPairingRole.initiator
                    ? Icons.call_made
                    : Icons.call_received,
              ),
              title: Text(l10n.peerSettings_connectionInitiator),
              subtitle: Text(
                '${widget.peer.pairingRoleShortLabel(l10n)} · ${widget.peer.pairingRoleDescription(l10n)}',
              ),
            ),
          if (widget.peer.localEndpoint != null)
            ListTile(
              leading: const Icon(Icons.wifi),
              title: Text(l10n.peerSettings_localAddress),
              subtitle: Text(widget.peer.localEndpoint!),
            ),
          if (widget.peer.channelEndpoint != null)
            ListTile(
              leading: const Icon(Icons.cloud),
              title: Text(l10n.peerSettings_relayAddress),
              subtitle: Text(widget.peer.channelEndpoint!),
            ),
          ListTile(
            leading: const Icon(Icons.lock),
            title: Text(l10n.peerSettings_encryption),
            subtitle: Text(l10n.peerSettings_encryptionValue),
          ),
        ],
      ),
    );
  }

  /// 宿主方 B 决定派活时给这个工作节点签发什么储物袋令牌（设计 A.3）。
  Widget _buildPouchAccessSection() {
    return _buildSection(context, '储物袋访问权限', [
      RadioGroup<String>(
        groupValue: _pouchAccess,
        onChanged: (value) {
          if (_policyBusy || value == null) return;
          unawaited(_setPouchAccess(value));
        },
        child: AbsorbPointer(
          absorbing: _policyBusy,
          child: Column(
            children: [
              for (final option in kWorkerPouchAccessOptions)
                RadioListTile<String>(
                  value: option.value,
                  title: Text(option.label),
                  subtitle: Text(option.hint),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                ),
            ],
          ),
        ),
      ),
      if (_policyBusy)
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      // 新区块标题/选项待补 .arb 键；操作失败沿用已有 l10n 文案。
    ]);
  }

  Widget _buildSection(
      BuildContext context, String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            title,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ),
        ...children,
      ],
    );
  }

  String _formatFingerprint(String fp) {
    final buffer = StringBuffer();
    for (var i = 0; i < fp.length; i++) {
      if (i > 0 && i % 4 == 0) buffer.write(' ');
      buffer.write(fp[i]);
    }
    return buffer.toString();
  }

  String _formatDate(int timestamp) {
    final dt = DateTime.fromMillisecondsSinceEpoch(timestamp);
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
}

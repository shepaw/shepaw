import 'dart:async';
import 'package:flutter/material.dart';
import '../models/channel.dart';
import '../models/conversation_selection.dart';
import '../models/remote_agent.dart';
import '../l10n/app_localizations.dart';
import '../config/product_features.dart';
import '../peer/models/paired_peer.dart';
import '../peer/screens/add_agent_instance_screen.dart';
import '../peer/screens/peer_chat_screen.dart';
import '../peer/screens/peer_pairing_screen.dart';
import '../peer/screens/peer_settings_screen.dart';
import '../peer/services/peer_connection.dart';
import '../peer/pouch_pair.dart';
import '../peer/services/peer_connection_manager.dart';
import 'home_screen.dart';
import 'chat_screen.dart';
import 'channel_trace_screen.dart';
import 'group_task_list_screen.dart';
import 'create_group_screen.dart';
import 'group_detail_screen.dart';
import 'agent_detail/agent_detail_screen.dart';
import 'settings/settings_model.dart';
import 'flow_workspace_screen.dart';
import 'instruction_set_screen.dart';
import 'settings/settings_sections.dart';
import 'user_profile_settings_screen.dart';
import 'model_management_screen.dart';
import 'skill_management_screen.dart';
import 'cli_config_management_screen.dart';
import 'event_management/event_management_screen.dart';
import '../task/screens/scheduled_tasks_management_screen.dart';
import 'contacts_screen.dart';
import 'storage_space_manage_screen.dart';
import 'storage_shared.dart';
import 'jade_slip_screen.dart';
import '../storage/store_protocol.dart';
import '../utils/layout_utils.dart';
import '../services/logger_service.dart';
import '../services/native_window_service.dart';
import '../services/chat_navigation_service.dart';
import '../services/local_database_service.dart';
import '../onboarding/widgets/join_code_card.dart';
import '../services/onboarding_service.dart';
import '../storage/pouch_session.dart';
import '../services/she_service.dart';
import '../services/update_service.dart';
import '../service_locator.dart' show getIt;
import '../widgets/update_settings_badge.dart';
import '../widgets/window_title_sync.dart';
import '../widgets/add_entry_menu.dart';
import '../widgets/desktop/desktop_shortcuts.dart';
import '../widgets/desktop/mine_list_panel.dart';
import 'inference_log_screen.dart';
import 'log_viewer_screen.dart';
import '../widgets/desktop/settings_category_panel.dart';

/// Desktop split-panel layout similar to WeChat desktop.
/// Left: icon sidebar + conversation / contacts list (jade / files fill the right pane).
/// Right: chat / contact detail / jade / files / settings.
class DesktopHomeScreen extends StatefulWidget {
  const DesktopHomeScreen({Key? key}) : super(key: key);

  @override
  State<DesktopHomeScreen> createState() => _DesktopHomeScreenState();
}

/// Middle column content (WeChat-style).
///
/// 玉简、工作流和文件自带「列表 + 详情」两栏，所以不占中间栏，右栏铺满。
enum _LeftPanelMode {
  conversations,
  contacts,
  flows,
  jade,
  files,
  mine,
  settings,
}

/// Tracks what the right panel is currently displaying.
enum _RightPanelView {
  empty,
  chat,
  createGroup,
  pairDevice,
  contactAgent,
  contactGroup,
  contactPeer,
  traces,
  groupTasks,
  jadeSlips,
  files,
  flows,
  mineProfile,
  mineModels,
  mineInstructions,
  mineSkills,
  mineCli,
  mineEvents,
  mineScheduledTasks,
  settingsCategory,
  addAgentInstance,
}

/// 中栏有列表的模式。玉简、工作流和文件自带两栏，不占中栏。
const List<_LeftPanelMode> _middleColumnModes = [
  _LeftPanelMode.conversations,
  _LeftPanelMode.contacts,
  _LeftPanelMode.mine,
  _LeftPanelMode.settings,
];

/// 某个主菜单（消息 / 玉简 / 工作流 / 通讯录 / 文件 / 我的 / 设置）自己的右栏状态。
///
/// 每个菜单各留一份，切走时不拆掉对应 Navigator，再回来还是上次的页面。
class _DeskSlot {
  _DeskSlot({
    required this.mode,
    required this.rightPanel,
    this.minePage,
    this.settingsCategory,
  }) {
    routeArgs = _RouteArgs.fromSlot(this);
  }

  final _LeftPanelMode mode;
  _RightPanelView rightPanel;
  ConversationSelection? selected;
  ConversationSelection? lastConversation;
  RemoteAgent? contactAgent;
  Channel? contactGroup;
  PairedPeer? contactPeer;
  String? tracesChannelId;
  String? taskChannelId;
  String? taskChannelName;
  String? taskGroupId;
  MinePage? minePage;
  SettingsCategory? settingsCategory;
  _RightPanelView? previousPanel;
  int navGeneration = 0;
  late _RouteArgs routeArgs;
}

/// 右栏 Navigator 初次生成路由时用的快照。之后不再跟着别的菜单变。
class _RouteArgs {
  _RouteArgs({
    required this.mode,
    required this.panel,
    this.selected,
    this.contactAgent,
    this.contactGroup,
    this.contactPeer,
    this.tracesChannelId,
    this.taskChannelId,
    this.taskChannelName,
    this.taskGroupId,
    this.minePage,
    this.settingsCategory,
    this.showChatBack = false,
  });

  factory _RouteArgs.fromSlot(_DeskSlot slot) {
    return _RouteArgs(
      mode: slot.mode,
      panel: slot.rightPanel,
      selected: slot.selected,
      contactAgent: slot.contactAgent,
      contactGroup: slot.contactGroup,
      contactPeer: slot.contactPeer,
      tracesChannelId: slot.tracesChannelId,
      taskChannelId: slot.taskChannelId,
      taskChannelName: slot.taskChannelName,
      taskGroupId: slot.taskGroupId,
      minePage: slot.minePage,
      settingsCategory: slot.settingsCategory,
      showChatBack: slot.previousPanel != null,
    );
  }

  final _LeftPanelMode mode;
  final _RightPanelView panel;
  final ConversationSelection? selected;
  final RemoteAgent? contactAgent;
  final Channel? contactGroup;
  final PairedPeer? contactPeer;
  final String? tracesChannelId;
  final String? taskChannelId;
  final String? taskChannelName;
  final String? taskGroupId;
  final MinePage? minePage;
  final SettingsCategory? settingsCategory;
  final bool showChatBack;
}

/// Describes one item in the icon sidebar.
class _SidebarItemDef {
  final IconData icon;
  final String tooltip;
  final Color Function(BuildContext) colorBuilder;
  final VoidCallback onTap;
  final bool showUpdateBadge;

  const _SidebarItemDef({
    required this.icon,
    required this.tooltip,
    required this.colorBuilder,
    required this.onTap,
    this.showUpdateBadge = false,
  });
}

class _DesktopHomeScreenState extends State<DesktopHomeScreen> {
  StreamSubscription? _peerEventSub;
  StreamSubscription? _peerListChangedSub;
  late final Map<_LeftPanelMode, _RightPanelNavigatorObserver> _navObservers;

  /// 当前登录的主机。还没读到 / 没有登录态时为 null。
  String? _hostId;

  Future<void> _loadHostId() async {
    final session = await PouchSessionStore.readActive();
    final id = session?.hostPeerId.trim() ?? '';
    if (!mounted) return;
    setState(() => _hostId = id.isEmpty ? null : id);
  }

  @override
  void initState() {
    super.initState();
    _navObservers = {
      for (final mode in _LeftPanelMode.values)
        mode: _RightPanelNavigatorObserver(() => _onRightPanelRootPopped(mode)),
    };
    ChatNavigationService.instance.setDesktopHandler(_onConversationSelected);
    unawaited(_loadHostId());
    // 监听 peer 事件，删除 peer 后右面板切回空
    _peerEventSub = PeerConnectionManager.instance.events.listen((event) {
      final selected = _slots[_LeftPanelMode.conversations]!.selected;
      if (event.type == PeerConnectionEventType.disconnected &&
          selected?.peerId == event.peerId) {
        _resetIfSelectedPeerRemoved(event.peerId);
      }
    });

    // 监听设备列表变化（删除配对后），若当前选中的 peer 已不存在则清空右面板
    _peerListChangedSub =
        PeerConnectionManager.instance.peerListChanged.listen((_) {
      _resetIfSelectedPeerRemoved(
        _slots[_LeftPanelMode.conversations]!.selected?.peerId,
      );
      _resetIfContactPeerRemoved();
    });

    // 首次设密登录后：首帧自动打开惜宝聊天页引导配置 AI 模型（一次性标记）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(() async {
        LoggerService().info('DesktopHome postFrame start', tag: 'HomeBoot');
        try {
          await _maybeOpenSheFirstRun();
          LoggerService().info('_maybeOpenSheFirstRun done', tag: 'HomeBoot');
        } catch (e, stack) {
          LoggerService().error(
            'DesktopHome postFrame failed',
            tag: 'HomeBoot',
            error: e,
            stackTrace: stack,
          );
        }
      }());
    });
  }

  /// 首次设密后的首登：若 She 尚无 LLM 主模型，自动打开惜宝聊天页展示配置引导。
  /// 标记无论是否命中都清除（一次性），已配好模型的老用户不弹开，行为不变。
  Future<void> _maybeOpenSheFirstRun() async {
    if (!mounted) return;
    final pending = await OnboardingService().consumeFirstEntryPending();
    if (!pending || !mounted) return;
    final db = getIt<LocalDatabaseService>();
    final agent = await db.getRemoteAgentById(SheService.sheId);
    if (!mounted) return;
    // 已配好主模型（非新装/重复触发）→ 落回常规主界面。
    if (agent != null && agent.isLocal) return;
    _openSheChat();
  }

  /// 若指定 peerId 正是当前选中的会话且已从存储中删除，则把右面板切回空，
  /// 避免 FutureBuilder 因找不到 peer 而一直转圈。
  void _resetIfSelectedPeerRemoved(String? peerId) {
    final slot = _slots[_LeftPanelMode.conversations]!;
    if (peerId == null || slot.selected?.peerId != peerId) return;
    PouchPairing.visiblePeers().then((peers) {
      if (mounted &&
          slot.selected?.peerId == peerId &&
          !peers.any((p) => p.id == peerId)) {
        setState(() {
          slot.selected = null;
          if (slot.lastConversation?.peerId == peerId) {
            slot.lastConversation = null;
          }
          slot.rightPanel = _RightPanelView.empty;
          _publishRoute(slot);
        });
      }
    });
  }

  void _resetIfContactPeerRemoved() {
    final slot = _slots[_LeftPanelMode.contacts]!;
    final peerId = slot.contactPeer?.id;
    if (peerId == null || slot.rightPanel != _RightPanelView.contactPeer) {
      return;
    }
    PouchPairing.visiblePeers().then((peers) {
      if (mounted &&
          slot.contactPeer?.id == peerId &&
          !peers.any((p) => p.id == peerId)) {
        _clearContactDetail(reloadList: true);
      }
    });
  }

  @override
  void dispose() {
    ChatNavigationService.instance.setDesktopHandler(null);
    _peerEventSub?.cancel();
    _peerListChangedSub?.cancel();
    FloatingPanelManager.instance.closeAll();
    NativeWindowService.instance.closeAll();
    super.dispose();
  }

  double _leftPanelWidth = 320;
  final GlobalKey<HomeScreenState> _homeKey = GlobalKey<HomeScreenState>();
  final GlobalKey<ContactsScreenState> _contactsKey =
      GlobalKey<ContactsScreenState>();

  _LeftPanelMode _leftMode = _LeftPanelMode.conversations;

  /// 右栏添加 Agent 实例页预选的工作节点，主机为 null。
  String? _addAgentNodeId;

  /// 桌面菜单栏「新建玉简」的一次性标记，读完后立刻清掉。
  bool _jadeStartCreating = false;

  /// 桌面菜单栏「新建指令」的一次性标记：只切右栏，不再叠一层全屏页。
  bool _instructionStartCreating = false;

  /// 每个主菜单一份右栏。切菜单只改 [_leftMode]，不重建另外两个 Navigator。
  final Map<_LeftPanelMode, _DeskSlot> _slots = {
    _LeftPanelMode.conversations: _DeskSlot(
      mode: _LeftPanelMode.conversations,
      rightPanel: _RightPanelView.empty,
    ),
    _LeftPanelMode.contacts: _DeskSlot(
      mode: _LeftPanelMode.contacts,
      rightPanel: _RightPanelView.empty,
    ),
    // 工作流从「我的」里提出来，侧栏排在玉简和通讯录中间；和玉简一样自带
    // 列表 + 详情两栏，右栏铺满。
    _LeftPanelMode.flows: _DeskSlot(
      mode: _LeftPanelMode.flows,
      rightPanel: _RightPanelView.flows,
    ),
    _LeftPanelMode.jade: _DeskSlot(
      mode: _LeftPanelMode.jade,
      rightPanel: _RightPanelView.jadeSlips,
    ),
    _LeftPanelMode.files: _DeskSlot(
      mode: _LeftPanelMode.files,
      rightPanel: _RightPanelView.files,
    ),
    _LeftPanelMode.mine: _DeskSlot(
      mode: _LeftPanelMode.mine,
      rightPanel: _RightPanelView.mineProfile,
      minePage: MinePage.profile,
    ),
    _LeftPanelMode.settings: _DeskSlot(
      mode: _LeftPanelMode.settings,
      rightPanel: _RightPanelView.settingsCategory,
      settingsCategory: SettingsCategory.general,
    ),
  };

  static const double _minLeftPanelWidth = 240;
  static const double _maxLeftPanelWidth = 480;

  /// 红绿灯：左缘 4，三颗按钮各 14，间距 4。左右边距要一样，所以是
  /// 4 + 14×3 + 4×2 + 4。
  static const double _sidebarWidth = 58;

  _DeskSlot get _active => _slots[_leftMode]!;

  String? _contactIdOf(_DeskSlot slot) {
    switch (slot.rightPanel) {
      case _RightPanelView.contactAgent:
        return slot.contactAgent?.id;
      case _RightPanelView.contactGroup:
        return slot.contactGroup?.id;
      case _RightPanelView.contactPeer:
        return slot.contactPeer?.id;
      default:
        return null;
    }
  }

  /// 玉简、工作流、文件的右栏根页被关掉后，按原样重新铺一页。
  bool _isFullPane(_DeskSlot slot) =>
      slot.rightPanel == _RightPanelView.jadeSlips ||
      slot.rightPanel == _RightPanelView.files ||
      slot.rightPanel == _RightPanelView.flows;

  bool get _hasMiddleColumn => _middleColumnModes.contains(_leftMode);

  /// 中栏 IndexedStack 的下标：只有中栏模式参与。
  int get _middleColumnIndex {
    final index = _middleColumnModes.indexOf(_leftMode);
    return index < 0 ? 0 : index;
  }

  bool _isContactDetail(_DeskSlot slot) =>
      slot.rightPanel == _RightPanelView.contactAgent ||
      slot.rightPanel == _RightPanelView.contactGroup ||
      slot.rightPanel == _RightPanelView.contactPeer;

  /// 同一菜单里换页面时换掉 Navigator。`onGenerateRoute` 只在新建时走一次。
  void _publishRoute(_DeskSlot slot) {
    slot.navGeneration++;
    slot.routeArgs = _RouteArgs.fromSlot(slot);
  }

  void _showMode(_LeftPanelMode mode) {
    if (_leftMode == mode) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _leftMode = mode);
  }

  void _onConversationSelected(ConversationSelection selection) {
    if (_leftMode != _LeftPanelMode.conversations) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    setState(() {
      _leftMode = _LeftPanelMode.conversations;
      final slot = _slots[_LeftPanelMode.conversations]!;
      slot.previousPanel = null;
      slot.selected = selection;
      slot.lastConversation = selection;
      slot.rightPanel = _RightPanelView.chat;
      _publishRoute(slot);
    });
  }

  void _onChatClose() {
    setState(() {
      final slot = _slots[_LeftPanelMode.conversations]!;
      slot.selected = null;
      slot.lastConversation = null;
      // Return to the previous panel (e.g. search) if there was one,
      // otherwise go to empty.
      slot.rightPanel = slot.previousPanel ?? _RightPanelView.empty;
      slot.previousPanel = null;
      _publishRoute(slot);
    });
    _reloadAgents();
  }

  void _onShowTraces(String? channelId) {
    setState(() {
      final slot = _slots[_LeftPanelMode.conversations]!;
      slot.previousPanel = _RightPanelView.chat;
      slot.tracesChannelId = channelId;
      slot.rightPanel = _RightPanelView.traces;
      _publishRoute(slot);
    });
  }

  void _onTracesBack() {
    setState(() {
      final slot = _slots[_LeftPanelMode.conversations]!;
      slot.rightPanel = _RightPanelView.chat;
      slot.previousPanel = null;
      slot.tracesChannelId = null;
      _publishRoute(slot);
    });
  }

  void _onShowGroupTasks(
    String channelId,
    String channelName,
    String groupId,
  ) {
    setState(() {
      final slot = _slots[_LeftPanelMode.conversations]!;
      slot.previousPanel = _RightPanelView.chat;
      slot.taskChannelId = channelId;
      slot.taskChannelName = channelName;
      slot.taskGroupId = groupId;
      slot.rightPanel = _RightPanelView.groupTasks;
      _publishRoute(slot);
    });
  }

  void _onGroupTasksBack() {
    setState(() {
      final slot = _slots[_LeftPanelMode.conversations]!;
      slot.rightPanel = _RightPanelView.chat;
      slot.previousPanel = null;
      slot.taskChannelId = null;
      slot.taskChannelName = null;
      slot.taskGroupId = null;
      _publishRoute(slot);
    });
  }

  void _onSwitchChannel(
    String channelId, {
    String? highlightMessageId,
    bool inPlace = false,
  }) {
    final slot = _slots[_LeftPanelMode.conversations]!;
    final selected = slot.selected;
    if (selected == null) return;
    final agentId = selected.agentId;
    final groupFamilyId = selected.groupFamilyId;
    if (agentId != null) {
      _homeKey.currentState?.rememberAgentChannel(agentId, channelId);
    }
    if (groupFamilyId != null) {
      _homeKey.currentState?.rememberGroupChannel(groupFamilyId, channelId);
    }
    final next = ConversationSelection(
      agentId: selected.agentId,
      agentName: selected.agentName,
      agentAvatar: selected.agentAvatar,
      channelId: channelId,
      groupFamilyId: selected.groupFamilyId,
      highlightMessageId: highlightMessageId,
    );
    // 停靠面板已在当前聊天页里换好频道。只记下频道，不换导航 key，
    // 否则整页重建会把会话列表和预览缓存一起丢掉。
    if (inPlace) {
      slot.selected = next;
      slot.lastConversation = next;
      slot.routeArgs = _RouteArgs.fromSlot(slot);
      return;
    }
    setState(() {
      slot.selected = next;
      slot.lastConversation = next;
      _publishRoute(slot);
    });
  }

  void _reloadAgents() {
    _homeKey.currentState?.reloadAgents();
  }

  void _reloadContacts() {
    _contactsKey.currentState?.reload();
  }

  void _clearContactDetail({bool reloadList = false}) {
    setState(() {
      final slot = _slots[_LeftPanelMode.contacts]!;
      slot.contactAgent = null;
      slot.contactGroup = null;
      slot.contactPeer = null;
      slot.rightPanel = _RightPanelView.empty;
      _publishRoute(slot);
    });
    if (reloadList) _reloadContacts();
  }

  void _onRightPanelRootPopped(_LeftPanelMode mode) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _leftMode != mode) return;
      final slot = _slots[mode]!;
      if (_isContactDetail(slot)) {
        _clearContactDetail(reloadList: true);
        return;
      }
      if (_isFullPane(slot)) {
        // 根路由被关掉时，按当前菜单重新铺一页。
        setState(() => _publishRoute(slot));
      }
    });
  }

  void _showConversations() => _showMode(_LeftPanelMode.conversations);

  /// 侧栏打开惜宝。频道和已读交给聊天页加载，这里不等数据库。
  void _openSheChat() {
    final l10n = AppLocalizations.of(context);
    final home = _homeKey.currentState;
    String? name;
    String? avatar;
    final agents = home?.agents;
    if (agents != null) {
      for (final agent in agents) {
        if (agent.id == SheService.sheId) {
          name = agent.name;
          avatar = agent.avatar;
          break;
        }
      }
    }
    _onConversationSelected(ConversationSelection(
      agentId: SheService.sheId,
      agentName: name != null
          ? SheService.resolveDisplayName(name, l10n.she_name)
          : l10n.she_name,
      agentAvatar: avatar ?? SheService.sheAvatar,
      channelId: home?.cachedAgentChannelId(SheService.sheId),
    ));
  }

  void _showContacts() => _showMode(_LeftPanelMode.contacts);

  void _showFlows() => _showMode(_LeftPanelMode.flows);

  void _showJade() => _showMode(_LeftPanelMode.jade);

  void _showMine() => _showMode(_LeftPanelMode.mine);

  void _showSettings() {
    UpdateService().dismissSettingsIconBadge();
    _showMode(_LeftPanelMode.settings);
  }

  void _onMinePageSelected(MinePage page) {
    setState(() {
      final slot = _slots[_LeftPanelMode.mine]!;
      slot.minePage = page;
      slot.rightPanel = switch (page) {
        MinePage.profile => _RightPanelView.mineProfile,
        MinePage.models => _RightPanelView.mineModels,
        MinePage.instructions => _RightPanelView.mineInstructions,
        MinePage.skills => _RightPanelView.mineSkills,
        MinePage.cli => _RightPanelView.mineCli,
        MinePage.events => _RightPanelView.mineEvents,
        MinePage.scheduledTasks => _RightPanelView.mineScheduledTasks,
      };
      _publishRoute(slot);
    });
  }

  void _onSettingsCategorySelected(SettingsCategory category) {
    setState(() {
      final slot = _slots[_LeftPanelMode.settings]!;
      slot.settingsCategory = category;
      slot.rightPanel = _RightPanelView.settingsCategory;
      _publishRoute(slot);
    });
  }

  Future<void> _confirmLogout() async {
    final confirmed = await confirmLogout(context);
    if (confirmed != true) return;
    await SettingsModel.logoutToGate();
  }

  void _showFiles() => _showMode(_LeftPanelMode.files);

  void _showPanel(_RightPanelView panel) {
    final slot = _active;
    if (slot.rightPanel == panel) return;
    setState(() {
      slot.rightPanel = panel;
      if (panel != _RightPanelView.chat) {
        slot.selected = null;
      }
      if (!_isContactDetail(slot)) {
        slot.contactAgent = null;
        slot.contactGroup = null;
        slot.contactPeer = null;
      }
      _publishRoute(slot);
    });
  }

  void _onContactAgentSelected(RemoteAgent agent) {
    setState(() {
      final slot = _slots[_LeftPanelMode.contacts]!;
      slot.contactAgent = agent;
      slot.contactGroup = null;
      slot.contactPeer = null;
      slot.selected = null;
      slot.rightPanel = _RightPanelView.contactAgent;
      _publishRoute(slot);
    });
  }

  void _onContactGroupSelected(Channel group) {
    setState(() {
      final slot = _slots[_LeftPanelMode.contacts]!;
      slot.contactGroup = group;
      slot.contactAgent = null;
      slot.contactPeer = null;
      slot.selected = null;
      slot.rightPanel = _RightPanelView.contactGroup;
      _publishRoute(slot);
    });
  }

  void _onContactPeerSelected(PairedPeer peer) {
    setState(() {
      final slot = _slots[_LeftPanelMode.contacts]!;
      slot.contactPeer = peer;
      slot.contactAgent = null;
      slot.contactGroup = null;
      slot.selected = null;
      slot.rightPanel = _RightPanelView.contactPeer;
      _publishRoute(slot);
    });
  }

  void _onDevicePaired(PairedPeer peer) {
    _reloadAgents();
    _reloadContacts();
    if (_leftMode == _LeftPanelMode.contacts ||
        !ProductFeatures.deviceChatUiEnabled) {
      _onContactPeerSelected(peer);
      return;
    }
    _onConversationSelected(ConversationSelection(peerId: peer.id));
  }

  void _openLogPanel(String key) {
    final l10n = AppLocalizations.of(context);
    final isInference = key == 'inference_log';
    LayoutUtils.openFloatingPanel(
      context: context,
      key: key,
      title: isInference ? l10n.settings_inferenceLog : l10n.settings_systemLog,
      builder: (context) => isInference
          ? const InferenceLogScreen(embedded: true)
          : const LogViewerScreen(embedded: true),
    );
  }

  /// Cmd+K: switch to the conversation module, then focus its search field.
  void _focusConversationSearch() {
    if (_leftMode != _LeftPanelMode.conversations) {
      setState(() => _leftMode = _LeftPanelMode.conversations);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _homeKey.currentState?.focusSearch();
    });
  }

  /// Cmd+N / menu bar "New session": same path as the "+" menu.
  void _newSession() {
    if (_leftMode != _LeftPanelMode.conversations) {
      setState(() => _leftMode = _LeftPanelMode.conversations);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AddEntryMenu.run(
        context,
        AddEntryAction.agent,
        embedded: false,
      );
    });
  }

  /// Menu bar "New jade slip": switch to the module and start one.
  void _newJadeSlip() {
    setState(() {
      _leftMode = _LeftPanelMode.jade;
      _jadeStartCreating = true;
      final slot = _slots[_LeftPanelMode.jade]!;
      slot.rightPanel = _RightPanelView.jadeSlips;
      // 换 navGeneration 让右栏根页重建，startCreating 才会被读到。
      _publishRoute(slot);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _jadeStartCreating = false);
    });
  }

  /// Menu bar "New instruction": switch the right panel and open a new draft.
  void _newInstruction() {
    setState(() {
      _leftMode = _LeftPanelMode.mine;
      _instructionStartCreating = true;
      final slot = _slots[_LeftPanelMode.mine]!;
      slot.minePage = MinePage.instructions;
      slot.rightPanel = _RightPanelView.mineInstructions;
      _publishRoute(slot);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _instructionStartCreating = false);
    });
  }

  Future<void> _showAboutFromMenu() async {
    final l10n = AppLocalizations.of(context);
    await SettingsSections.showAbout(context, l10n);
  }

  @override
  Widget build(BuildContext context) {
    final body = Scaffold(
      body: Row(
        children: [
          // WeChat-style icon sidebar
          _buildSidebar(),

          // 中栏模式（消息 / 通讯录 / 我的 / 设置）的列表都留在树上，切走
          // 再回来不用重头渲染。切到玉简 / 文件时只是藏起来，不拆状态。
          Offstage(
            offstage: !_hasMiddleColumn,
            child: SizedBox(
              width: _leftPanelWidth,
              child: Stack(
                children: [
                  IndexedStack(
                index: _middleColumnIndex,
                sizing: StackFit.expand,
                children: [
                  HomeScreen(
                    key: _homeKey,
                    embedded: true,
                    selectedConversation:
                        _slots[_LeftPanelMode.conversations]!.selected,
                    onConversationSelected: _onConversationSelected,
                    onCreateGroup: () =>
                        _showPanel(_RightPanelView.createGroup),
                    onPairDevice: () => _showPanel(_RightPanelView.pairDevice),
                    onAddAgentInstance: () {
                      _addAgentNodeId = null;
                      _showPanel(_RightPanelView.addAgentInstance);
                    },
                  ),
                  ContactsScreen(
                    key: _contactsKey,
                    embedded: true,
                    selectedContactId:
                        _contactIdOf(_slots[_LeftPanelMode.contacts]!),
                    onAgentSelected: _onContactAgentSelected,
                    onGroupSelected: _onContactGroupSelected,
                    onPeerSelected: _onContactPeerSelected,
                    onCreateGroup: () =>
                        _showPanel(_RightPanelView.createGroup),
                    onPairDevice: () => _showPanel(_RightPanelView.pairDevice),
                    onAddAgentInstance: (nodeId) {
                      _addAgentNodeId = nodeId;
                      _showPanel(_RightPanelView.addAgentInstance);
                    },
                  ),
                  MineListPanel(
                    selected: _slots[_LeftPanelMode.mine]!.minePage,
                    onSelected: _onMinePageSelected,
                    onLogout: _confirmLogout,
                  ),
                  SettingsCategoryPanel(
                    selected:
                        _slots[_LeftPanelMode.settings]!.settingsCategory ??
                            SettingsCategory.general,
                    onSelected: _onSettingsCategorySelected,
                  ),
                ],
              ),
                  // 分隔线贴住列表右缘。拖动手柄留在列表内侧，不再向聊天区
                  // 占 12px，导航条才能贴到这条线上。
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right: 0,
                    width: 12,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onHorizontalDragUpdate: (details) {
                        setState(() {
                          _leftPanelWidth = (_leftPanelWidth + details.delta.dx)
                              .clamp(_minLeftPanelWidth, _maxLeftPanelWidth);
                        });
                      },
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeColumn,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Container(
                            width: 1,
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 每个主菜单一个 Navigator。菜单内换页才换 key；切到别的主菜单再回来，
          // 已打开的页面（含 push 上去的子页）还在。
          Expanded(
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  IndexedStack(
                    index: _leftMode.index,
                    sizing: StackFit.expand,
                    children: [
                      for (final mode in _LeftPanelMode.values)
                        _modeNavigator(mode),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    final shortcuts = DesktopShortcuts(
      onSelectModule: (index) {
        switch (index) {
          case 0:
            _showMode(_LeftPanelMode.conversations);
          case 1:
            _showMode(_LeftPanelMode.jade);
          case 2:
            _showMode(_LeftPanelMode.flows);
          case 3:
            _showMode(_LeftPanelMode.contacts);
          case 4:
            _showMode(_LeftPanelMode.files);
        }
      },
      onOpenSettings: _showSettings,
      onFocusSearch: _focusConversationSearch,
      onNewSession: _newSession,
      onNewJadeSlip: _newJadeSlip,
      onNewInstruction: _newInstruction,
      onOpenLog: _openLogPanel,
      child: body,
    );
    return DesktopShortcuts.menuBar(
      context: context,
      onAbout: _showAboutFromMenu,
      onOpenSettings: _showSettings,
      onNewSession: _newSession,
      onNewJadeSlip: _newJadeSlip,
      onNewInstruction: _newInstruction,
      onOpenLog: _openLogPanel,
      child: shortcuts,
    );
  }

  Widget _modeNavigator(_LeftPanelMode mode) {
    final slot = _slots[mode]!;
    final args = slot.routeArgs;
    return Navigator(
      key: ValueKey('desk_nav_${mode.name}_${slot.navGeneration}'),
      observers: [_navObservers[mode]!],
      onGenerateRoute: (_) {
        return MaterialPageRoute<void>(
          builder: (_) => _buildRightPanel(args),
        );
      },
    );
  }

  /// The root widget of one main-menu navigator.
  Widget _buildRightPanel(_RouteArgs args) {
    switch (args.panel) {
      case _RightPanelView.chat:
        final selected = args.selected;
        if (selected != null) {
          // P2P 设备聊天
          if (selected.peerId != null) {
            if (!ProductFeatures.deviceChatUiEnabled) {
              return _buildEmptyState(args.mode);
            }
            return FutureBuilder<PairedPeer?>(
              key: ValueKey('peer_${selected.peerId}'),
              future: PouchPairing.visiblePeers().then(
                (peers) =>
                    peers.where((p) => p.id == selected.peerId).firstOrNull,
              ),
              builder: (context, snapshot) {
                // 仅在加载中显示转圈
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                // 加载完成但 peer 不存在（已被删除）→ 回到空状态，避免一直白屏转圈
                final peer = snapshot.data;
                if (peer == null) {
                  return _buildEmptyState(args.mode);
                }
                return PeerChatScreen(
                  key: ValueKey(selected.key),
                  peer: peer,
                  embedded: true,
                  highlightMessageId: selected.highlightMessageId,
                  onAgentSelected: (agent) {
                    _onConversationSelected(ConversationSelection(
                      agentId: agent.id,
                      agentName: agent.name,
                      agentAvatar: agent.avatar,
                    ));
                  },
                );
              },
            );
          }
          // 普通 Agent/Group 聊天
          return ChatScreen(
            key: ValueKey(selected.key),
            agentId: selected.agentId,
            agentName: selected.agentName,
            agentAvatar: selected.agentAvatar,
            channelId: selected.channelId,
            highlightMessageId: selected.highlightMessageId,
            embedded: true,
            showBackButton: args.showChatBack,
            onClose: _onChatClose,
            onSwitchChannel: _onSwitchChannel,
            onShowTraces: _onShowTraces,
            onShowGroupTasks: _onShowGroupTasks,
          );
        }
        return _buildEmptyState(args.mode);

      case _RightPanelView.createGroup:
        return CreateGroupScreen(
          onGroupCreated: (channelId) {
            _reloadAgents();
            _reloadContacts();
            if (_leftMode == _LeftPanelMode.contacts) {
              _showPanel(_RightPanelView.empty);
              return;
            }
            // After creating a group, switch to the group chat.
            _onConversationSelected(ConversationSelection(
              channelId: channelId,
              groupFamilyId: channelId,
            ));
          },
        );

      case _RightPanelView.pairDevice:
        final hostId = _hostId;
        if (hostId == null) {
          return PeerPairingScreen(
            // 还没登录：没有可以签发加入码的主机，退回老的配对页。
            initialTab: PeerPairingTab.beConnected,
            onPaired: _onDevicePaired,
          );
        }
        // 登录过了就出示主机的加入码：手机扫完直接进，不用输密码。
        // 以前这里摆的是 App 对等端的码，主机在别的电脑上时手机扫了登不上。
        return _AddDevicePanel(hostPeerId: hostId);

      case _RightPanelView.contactAgent:
        final agent = args.contactAgent;
        if (agent == null) return _buildEmptyState(args.mode);
        return AgentDetailScreen(
          key: ValueKey('contact_agent_${agent.id}'),
          agent: agent,
        );

      case _RightPanelView.contactGroup:
        final group = args.contactGroup;
        if (group == null) return _buildEmptyState(args.mode);
        return GroupDetailScreen(
          key: ValueKey('contact_group_${group.id}'),
          channel: group,
        );

      case _RightPanelView.contactPeer:
        final peer = args.contactPeer;
        if (peer == null) return _buildEmptyState(args.mode);
        return PeerSettingsScreen(
          key: ValueKey('contact_peer_${peer.id}'),
          peer: peer,
          onDeleted: () {
            _showPanel(_RightPanelView.empty);
            _reloadContacts();
          },
          onAddAgent: (nodeId) {
            _addAgentNodeId = nodeId;
            _showPanel(_RightPanelView.addAgentInstance);
          },
        );

      case _RightPanelView.traces:
        return ChannelTraceScreen(
          channelId: args.tracesChannelId,
          channelName: args.selected?.agentName,
          onBack: _onTracesBack,
        );

      case _RightPanelView.groupTasks:
        return GroupTaskListScreen(
          groupId: args.taskGroupId ?? args.taskChannelId ?? '',
          channelId: args.taskChannelId ?? '',
          channelName: args.taskChannelName ?? '',
          onBack: _onGroupTasksBack,
        );

      case _RightPanelView.jadeSlips:
        return JadeSlipScreen(
          embedded: true,
          startCreating: _jadeStartCreating,
        );

      case _RightPanelView.files:
        return const StorageSpaceManageScreen(initialSpace: StoreSpace.files);

      case _RightPanelView.flows:
        return const FlowWorkspaceScreen(embedded: true);

      case _RightPanelView.mineProfile:
        return const UserProfileSettingsScreen();

      case _RightPanelView.mineModels:
        return const ModelManagementScreen();

      case _RightPanelView.mineInstructions:
        return InstructionSetScreen(
          embedded: true,
          startCreating: _instructionStartCreating,
        );

      case _RightPanelView.mineSkills:
        return const SkillManagementScreen();

      case _RightPanelView.mineCli:
        return const CliConfigManagementScreen();

      case _RightPanelView.mineEvents:
        return const EventManagementScreen();

      case _RightPanelView.mineScheduledTasks:
        return const ScheduledTasksManagementScreen();

      case _RightPanelView.settingsCategory:
        return SettingsCategoryPane(
          category: args.settingsCategory ?? SettingsCategory.general,
        );

      case _RightPanelView.addAgentInstance:
        return AddAgentInstanceScreen(
          key: ValueKey('add-agent:${_addAgentNodeId ?? ''}'),
          embedded: true,
          presetNodeId: _addAgentNodeId,
          onClose: () => _showPanel(_RightPanelView.empty),
          onCreated: (agent) {
            _onConversationSelected(ConversationSelection(
              agentId: agent.id,
              agentName: agent.name,
              agentAvatar: agent.avatar,
            ));
            _reloadAgents();
            _reloadContacts();
          },
        );

      case _RightPanelView.empty:
        return _buildEmptyState(args.mode);
    }
  }

  /// WeChat-style narrow icon sidebar on the far left.
  Widget _buildSidebar() {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final sidebarBg = colorScheme.surfaceContainerHighest;
    // 比 onSurfaceVariant 略深，避免侧栏图标发灰难以辨认。
    final iconColor = Color.lerp(
      colorScheme.onSurfaceVariant,
      colorScheme.onSurface,
      0.4,
    )!;
    final activeColor = colorScheme.primary;

    // Top section items (always visible, never collapsed)
    final topItems = [
      _SidebarItemDef(
        icon: Icons.chat_bubble,
        tooltip: l10n.nav_chats,
        colorBuilder: (_) =>
            _leftMode == _LeftPanelMode.conversations ? activeColor : iconColor,
        onTap: _showConversations,
      ),
      _SidebarItemDef(
        icon: Icons.auto_stories_outlined,
        tooltip: l10n.jadeSlip_title,
        colorBuilder: (_) =>
            _leftMode == _LeftPanelMode.jade ? activeColor : iconColor,
        onTap: _showJade,
      ),
      _SidebarItemDef(
        icon: Icons.account_tree_outlined,
        tooltip: l10n.nav_flows,
        colorBuilder: (_) =>
            _leftMode == _LeftPanelMode.flows ? activeColor : iconColor,
        onTap: _showFlows,
      ),
      _SidebarItemDef(
        icon: Icons.contacts_outlined,
        tooltip: l10n.drawer_contacts,
        colorBuilder: (_) =>
            _leftMode == _LeftPanelMode.contacts ? activeColor : iconColor,
        onTap: _showContacts,
      ),
      _SidebarItemDef(
        icon: Icons.folder_outlined,
        tooltip: storageSpaceLabel(l10n, StoreSpace.files),
        colorBuilder: (_) =>
            _leftMode == _LeftPanelMode.files ? activeColor : iconColor,
        onTap: _showFiles,
      ),
    ];

    // Bottom section: divider + settings
    final bottomItems = [
      _SidebarItemDef(
        icon: Icons.horizontal_rule, // sentinel → rendered as Divider
        tooltip: '',
        colorBuilder: (_) => Colors.transparent,
        onTap: () {},
      ),
      _SidebarItemDef(
        icon: Icons.person_outline,
        tooltip: l10n.nav_mine,
        colorBuilder: (_) =>
            _leftMode == _LeftPanelMode.mine ? activeColor : iconColor,
        onTap: _showMine,
      ),
      _SidebarItemDef(
        icon: Icons.settings_outlined,
        tooltip: l10n.drawer_settings,
        colorBuilder: (_) =>
            _leftMode == _LeftPanelMode.settings ? activeColor : iconColor,
        onTap: _showSettings,
        showUpdateBadge: true,
      ),
    ];

    return WindowDragStrip(
      child: Container(
        width: _sidebarWidth,
        color: sidebarBg,
        child: LayoutBuilder(
          builder: (context, constraints) {
            Widget buildItem(_SidebarItemDef item) {
              final icon = _SidebarIcon(
                icon: item.icon,
                tooltip: item.tooltip,
                color: item.colorBuilder(context),
                onTap: item.onTap,
              );
              if (item.showUpdateBadge) {
                return SettingsUpdateBadge(child: icon);
              }
              return icon;
            }

            return Column(
              children: [
                const MacSidebarDragSpacer(),
                Tooltip(
                  message: l10n.she_name,
                  preferBelow: false,
                  waitDuration: const Duration(milliseconds: 400),
                  child: InkWell(
                    onTap: _openSheChat,
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.asset(
                          'assets/images/shepaw_icon.png',
                          width: 36,
                          height: 36,
                        ),
                      ),
                    ),
                  ),
                ),
                ...topItems.map(buildItem),
                // 用 Spacer 撑开，别手算高度：条目增减时算错会把底部挤出侧栏。
                const Spacer(),
                for (final item in bottomItems)
                  if (item.icon == Icons.horizontal_rule)
                    const Divider(indent: 12, endIndent: 12, height: 17)
                  else
                    buildItem(item),
                const SizedBox(height: 12),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildEmptyState(_LeftPanelMode mode) {
    final l10n = AppLocalizations.of(context);
    final IconData icon;
    final String label;
    switch (mode) {
      case _LeftPanelMode.contacts:
        icon = Icons.contacts_outlined;
        label = l10n.contacts_title;
      case _LeftPanelMode.flows:
        icon = Icons.account_tree_outlined;
        label = l10n.nav_flows;
      case _LeftPanelMode.jade:
        icon = Icons.auto_stories_outlined;
        label = l10n.jadeSlip_title;
      case _LeftPanelMode.files:
        icon = Icons.folder_outlined;
        label = storageSpaceLabel(l10n, StoreSpace.files);
      case _LeftPanelMode.mine:
        icon = Icons.person_outline;
        label = l10n.nav_mine;
      case _LeftPanelMode.settings:
        icon = Icons.settings_outlined;
        label = l10n.settings_title;
      case _LeftPanelMode.conversations:
        icon = Icons.chat_bubble_outline;
        label = l10n.home_noMessages;
    }
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 64, color: Colors.grey[300]),
          const SizedBox(height: 16),
          Text(
            label,
            style: TextStyle(
              fontSize: 16,
              color: Colors.grey[400],
            ),
          ),
        ],
      ),
    );
  }
}

/// Observes the right-panel Navigator so that when a detail page pops itself
/// (e.g. after delete), we can reset to the empty contacts state.
class _RightPanelNavigatorObserver extends NavigatorObserver {
  final VoidCallback onRootPopped;

  _RightPanelNavigatorObserver(this.onRootPopped);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute == null) {
      onRootPopped();
    }
  }
}

/// A single icon button in the sidebar.
class _SidebarIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  const _SidebarIcon({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      preferBelow: false,
      waitDuration: const Duration(milliseconds: 400),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Icon(icon, size: 22, color: color),
        ),
      ),
    );
  }
}

/// 右面板里的「添加设备」：直接出示主机的加入码。
class _AddDevicePanel extends StatelessWidget {
  const _AddDevicePanel({required this.hostPeerId});

  final String hostPeerId;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 16),
        Text(
          l10n.joinCode_title,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(l10n.joinCode_body),
        const SizedBox(height: 20),
        JoinCodeCard(hostPeerId: hostPeerId),
      ],
    );
  }
}

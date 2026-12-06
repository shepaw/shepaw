import 'dart:async';
import 'dart:io';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderBox, ScrollDirection;
import 'package:flutter/services.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path_provider/path_provider.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import '../services/local_user_identity.dart';
import '../models/channel.dart';
import '../models/instruction_set.dart';
import '../models/message.dart';
import '../models/attachment_data.dart';
import '../models/pending_attachment.dart';
import '../models/remote_agent.dart';
import '../models/model_routing_config.dart';
import '../services/audio_recording_service.dart';
import '../services/composer_draft_service.dart';
import '../services/desktop_window_auto_size.dart';
import '../services/local_database_service.dart';

import '../utils/layout_utils.dart';
import '../utils/message_utils.dart';
import '../widgets/discard_changes_scope.dart';
import '../widgets/drawer_swipe_detector.dart';
import '../widgets/right_drawer_route.dart';
import '../l10n/app_localizations.dart';
import '../controllers/chat_controller.dart';
import '../controllers/chat_load_channel_planner.dart';
import 'chat_screen_outer_snapshot.dart';
import '../controllers/chat_attachment_coordinator.dart';
import '../theme/app_theme.dart';
import '../widgets/chat/chat_app_bar.dart';
import '../models/store_attachment_ref.dart';
import '../storage/host_pouch_target.dart';
import '../storage/store_protocol.dart';
import '../widgets/chat/storage_file_picker_screen.dart';
import '../widgets/chat/chat_more_drawer.dart';
import '../widgets/chat/chat_panel_scope.dart';
import '../widgets/chat/chat_input_area.dart';
import '../widgets/chat/chat_message_list.dart';
import '../widgets/chat/chat_message_minimap.dart';
import '../widgets/chat/mobile_chat_message_minimap.dart';
import '../widgets/chat/chat_nav_entry.dart'
    show
        ChatNavEntry,
        ChatNavIndex,
        ChatNavIndexMemo,
        chatNavOpeningScrollDelta;
import '../widgets/chat/flow_session_banner.dart';
import '../widgets/chat/streaming_scroll_anchor.dart';
import '../widgets/chat/chat_reply_preview.dart';
import '../widgets/chat/chat_queue_panel.dart';
import '../widgets/chat/pending_form_dock.dart';
import '../widgets/chat/session_list_panel.dart';
import '../widgets/chat/group_session_list_panel.dart';
import '../widgets/chat/session_list_header_menu.dart';
import '../widgets/chat/session_preview_entry.dart';
import '../widgets/chat/session_search_results.dart';
import '../widgets/chat/session_unread_badge.dart';
import '../widgets/chat/group_members_panel.dart';
import '../widgets/chat/add_group_member_panel.dart';
import '../widgets/chat/copy_to_agent_picker.dart';
import '../widgets/avatar_image.dart';
import '../widgets/voice_record_overlay.dart';
import '../widgets/jade_slip_quick_create/quick_create_actions.dart';
import '../widgets/jade_slip_quick_create/jade_slip_quick_create_seed.dart';
import '../widgets/jade_slip_quick_create/quick_create_strings.dart';
import 'agent_detail/agent_detail_screen.dart';
import 'agent_detail/agent_edit_screen.dart';
import 'group_detail_screen.dart';
import 'group_member_detail_screen.dart';
import 'storage_directory_opener.dart';
import '../models/instruction_message.dart';
import '../services/logger_service.dart';
import '../services/session/activated_session_recorder.dart';
import '../services/error_handler_service.dart';
import '../services/she_service.dart';
import 'channel_trace_screen.dart';
import 'group_task_list_screen.dart';
import 'instruction_set_editor_screen.dart';
import 'instruction_set_screen.dart';
import '../services/instruction_set_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../peer/services/peer_connection.dart' show PeerConnectionEventType;
import '../peer/services/peer_connection_manager.dart';
import '../peer/services/peer_agent_client_service.dart';
import '../peer/services/peer_turn_recovery.dart';
import '../peer/host_she_turn.dart'
    show
        hostSheTurnAgentId,
        relaysHostSheTurn,
        sheBackendLabel,
        sheHasMainModel;
import '../storage/chat_storage_open.dart';
import '../peer/services/hub_group_registry.dart';
import '../service_locator.dart' show getIt;

/// 聊天页抽屉打开手势的触发阈值（px）：左滑位移达到该距离才判定为打开
/// 手势，抽屉开始跟随手指。必须明显大于 SelectionArea 的 18px touchSlop，
/// 否则上下滚动时手指带出的轻微横向漂移（旧配置 8px 在 dy/dx<1 的起手
/// 瞬间即接受）会误开抽屉 —— 滚动中 dy 早在 18px 就交给消息列表（见
/// verticalScrollSlop），抽屉根本等不到 8px 阈值以下的机会。
/// 气泡上的左滑也能打开抽屉：气泡文本在空闲时不包 SelectionArea（见
/// message_bubble.dart 的 _wrapWithTextSelection），选区的横向拖拽识别器
/// 不参与竞技场，抽屉以同样 30px 阈值在气泡上起手（与普通区域一致）。
const double _chatDrawerOpenSwipeThreshold = 30;

class ChatScreen extends StatefulWidget {
  final String? agentId;
  final String? agentName;
  final String? agentAvatar;
  final String? channelId;
  final bool embedded;
  final VoidCallback? onClose;
  final void Function(
    String channelId, {
    String? highlightMessageId,
    bool inPlace,
  })? onSwitchChannel;
  final ValueChanged<String?>? onShowTraces;
  final void Function(String channelId, String channelName, String groupId)?
      onShowGroupTasks;

  /// When set, scroll to and highlight this message after loading.
  final String? highlightMessageId;

  /// When true, show a back arrow in the app bar (e.g. returning to search).
  final bool showBackButton;

  const ChatScreen({
    Key? key,
    this.agentId,
    this.agentName,
    this.agentAvatar,
    this.channelId,
    this.embedded = false,
    this.onClose,
    this.onSwitchChannel,
    this.onShowTraces,
    this.onShowGroupTasks,
    this.highlightMessageId,
    this.showBackButton = false,
  }) : super(key: key);

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final ChatController _controller;

  /// 右侧会话抽屉共用的动画控制器：同时驱动抽屉路由（RightDrawerRoute 的
  /// sharedController，不自行销毁）与页面联动平移（RightDrawerLinkedPage），
  /// 保证抽屉与聊天页动画、手势拖动逐帧同源。
  late final AnimationController _drawerController;
  StreamSubscription<ChatEvent>? _eventSubscription;

  /// 断连失败的 peer turn 在重连后的历史 reconcile 通知订阅。
  StreamSubscription<String>? _reconcileSubscription;
  StreamSubscription<void>? _shePeerListSubscription;

  static const String _kReconnectToastOwner = 'chat-reconnect';

  /// 恢复票据的瞬时状态：只驱动顶部提示，不写聊天历史。
  StreamSubscription<PeerTurnRecoveryEvent>? _recoverySubscription;

  /// 当前页挂着的恢复提示 owner（一条票据一个），按 owner 精确收起，
  /// 不误关复制成功 / 重连 / 普通错误等其它 toast。
  final Set<String> _recoveryToastRequestIds = <String>{};

  /// 回前台后的恢复任务。合并同一次恢复里的重复事件，避免同时跑两条同步链。
  Timer? _resumeRecoveryTimer;
  bool _resumeSyncInFlight = false;
  bool _resumeSyncPending = false;

  /// True while pulling this synced session's transcript from the remote,
  /// so the app bar can show a "同步远端…" indicator.
  bool _syncingPeerHistory = false;

  /// 流程来源横幅的扫描缓存：消息列表没变时不再全量扫一遍。
  final _flowOriginCache = FlowSessionOriginCache();

  // UI-only state (bound to widget tree)
  final _messageController = TextEditingController();
  final _itemScrollController = ItemScrollController();
  final _scrollOffsetController = ScrollOffsetController();
  final _chatNavIndexMemo = ChatNavIndexMemo();
  ChatNavIndex? _latestNavIndex;
  final _itemPositionsListener = ItemPositionsListener.create();
  final _messageStackKey = GlobalKey();
  final _textFieldFocusNode = FocusNode();
  final _chatInputKey = GlobalKey<ChatInputAreaState>();

  /// 当前会话的指令胶囊。真值在 [ComposerDraftService]，这里只驱动 UI。
  AttachedInstruction? _attachedInstruction;

  // Voice recording (UI-bound)
  late AudioRecordingService _audioRecordingService;
  StreamSubscription<RecordingState>? _recordingSubscription;
  bool _isRecording = false;
  bool _isCancelZone = false;

  // Pending attachments (UI-bound)
  List<PendingAttachment> get _pendingAttachments => _pendingQueue.items;
  final PendingAttachmentQueue _pendingQueue = PendingAttachmentQueue();

  // Emoji picker (UI-bound)
  bool _showEmojiPicker = false;

  // WeChat-style attachment panel (mobile "＋" grid: emoji / album / camera /
  // file / storage bag / instruction). Shares the bottom slot with the emoji
  // picker — only one can be open at a time.
  bool _showAttachmentPanel = false;

  // Scroll state (UI-bound)
  bool _isUserScrolledUp = false;
  final ValueNotifier<({bool visible, int unread})> _scrollToBottomState =
      ValueNotifier<({bool visible, int unread})>((visible: false, unread: 0));
  final _streamingScrollAnchor = StreamingScrollAnchor();

  /// True while the user has an active pointer (finger or mouse button) down on
  /// the message list area (including scrollbar thumb dragging). User pointer
  /// interaction always overrides programmatic scroll guards.
  bool _isPointerDown = false;
  ScrollDirection _lastUserScrollDirection = ScrollDirection.idle;

  /// 列表正在滚动（含惯性）。同步落库后的 reload 遇到它会挂起到滚动结束，
  /// 否则新内容的首帧光栅化会砸在滑动过程中。
  bool _isScrollActive = false;
  bool _pendingHistoryReload = false;

  /// Last item index passed to [_itemScrollController] `jumpTo`/`scrollTo`.
  /// When `0`, the reverse viewport's center sliver is `index 0`, which stays
  /// pinned to `0.0` at the bottom without needing per-chunk `jumpTo` calls.
  int _currentAnchorIndex = 0;

  /// Keeps rapid minimap jumps from letting an older 2s timer clear a newer
  /// message highlight.
  Timer? _highlightTimer;

  /// Serializes smooth scroll requests; a newer request invalidates older
  /// highlight/opening-correction work.
  int _navScrollGeneration = 0;
  bool _navScrollAnimationInFlight = false;
  bool _navControllerDisposed = false;

  /// True while the user is dragging or wheeling the message list. Both rails
  /// listen and linger briefly after this drops, without rebuilding the screen.
  final ValueNotifier<bool> _mobileMinimapScrollActive =
      ValueNotifier<bool>(false);
  Timer? _minimapWheelIdle;

  void _setMobileMinimapScrollActive(bool active) {
    if (!mounted) return;
    if (_mobileMinimapScrollActive.value == active) return;
    _mobileMinimapScrollActive.value = active;
  }

  /// True while we drive scroll via jumpTo/scrollTo. Programmatic motion can
  /// emit [UserScrollNotification] and falsely set [_isUserScrolledUp].
  /// Cleared after newest item is visible again (or a hard timeout) — long
  /// lists settle slower than a single frame / short fixed delay.
  bool _isProgrammaticScrolling = false;
  int _programmaticScrollGeneration = 0;
  Timer? _programmaticScrollClearTimer;

  /// After send/reattach, keep following the stream until the user scrolls
  /// away from the bottom.
  bool _liveFollowStreaming = false;
  int _unreadMessageCount = 0;

  /// Whether sessions other than the one being viewed have unread messages.
  /// Only the "more" button badge listens to this; using a notifier keeps
  /// background channel activity from rebuilding the whole screen.
  final ValueNotifier<bool> _hasOtherSessionsUnread = ValueNotifier(false);
  bool _otherSessionsUnreadQueryInFlight = false;
  bool _otherSessionsUnreadQueryPending = false;
  int _trackedMessageCount = 0;
  StreamSubscription<String>? _channelActivitySubscription;
  Timer? _otherSessionsUnreadDebounce;

  /// 防止会话抽屉重复打开（会话加载是异步的，连点会叠出两个抽屉）。
  bool _isChatDrawerOpen = false;

  /// 抽屉打开手势（触屏左滑）的实时位移（px，左滑为正），手势被接受的那
  /// 一帧换算为抽屉初始进度（见 [_openSessionDrawer]）。
  double _drawerGestureOpenDx = 0;

  /// 上一次抽屉装载到的会话列表（按会话键缓存，见 [_openSessionDrawer]）。
  ///
  /// 抽屉「先弹后填」后首帧先用它渲染：同一会话里再划开时列表即时可见，
  /// 查询结果回来再原地替换。
  String? _drawerSessionsCacheKey;
  List<Channel> _drawerSessionsCache = const [];

  /// 当前抽屉的会话 notifier 与重拉闭包：在只读来源里「分叉到私聊」成功后，
  /// 用它把新私聊立刻补进抽屉的平铺名单（否则要关掉重开才看得到）。
  /// [_drawerSessionsLive] 标记 notifier 还没 dispose，避免异步重拉撞上
  /// 抽屉已关闭的窗口。
  ValueNotifier<List<Channel>>? _drawerSessionsNotifier;
  Future<List<Channel>> Function()? _drawerReloadSessions;
  bool _drawerSessionsLive = false;

  /// 抽屉会话查询的序号：初始装载与分叉后重拉可能同时在飞，只认最后一次。
  int _drawerLoadGeneration = 0;

  /// 行预览（标题 / 最新消息 / 未读）跨抽屉路由存活。
  ///
  /// 列表面板的 State 随抽屉路由 dispose，这份 map 留在页面上：再划开时
  /// 首帧就能画出旧预览，后台标过期重查，避免每次都从会话名占位闪过去。
  final Map<String, SessionPreviewEntry> _drawerPreviewCache = {};

  /// 抽屉列表的滚动位置（[PageStorageKey] 写进这个 bucket）。
  /// 路由自带的 bucket 随抽屉销毁，必须提到页面级才能记住滑到哪。
  PageStorageBucket _drawerPageStorage = PageStorageBucket();

  /// 跟手模式下打开的抽屉句柄；null 表示当前抽屉为按钮打开或未打开。
  RightDrawerHandle? _drawerHandle;

  /// 当前抽屉路由（按钮 / 手势两种打开方式都有）。
  ///
  /// 注意：pop 只会让 `popped` future 完成，路由要等退场动画结束才
  /// dispose。本字段在路由销毁后才清空（见 [_showSessionList]），这样
  /// 退场动画期间再次切换会话（`_openDrawerSession`）仍能拿到
  /// `dismissed`，保证切换前一定等抽屉彻底关闭。
  RightDrawerRoute? _drawerRoute;

  // ── 桌面端「固定面板」：会话菜单固定为右侧停靠面板（不再浮动弹出）──
  // 与抽屉共用同一份面板内容（[ChatMoreDrawer] 及其子面板），但常驻页面
  // 内（Scaffold 右侧），宽度可拖拽，状态持久化到 SharedPreferences。

  static const String _prefsKeyPanelPinned = 'chat_session_panel_pinned';
  static const String _prefsKeyPanelWidth = 'chat_session_panel_width';

  /// 会话菜单是否已固定为右侧停靠面板（仅桌面布局生效）。
  bool _panelPinned = false;

  /// build 时根据布局宽度与 [_panelPinned] 求值：true 表示面板当前正在
  /// 渲染为停靠形态。抽屉入口（_showSessionList 等）据此放行 —— 窗口
  /// 缩到非桌面布局时即使固定状态保留，抽屉仍应可打开。
  bool _showPinnedPanel = false;

  /// 停靠面板宽度（px），拖拽左缘分割线调整，范围与主页左栏一致。
  double _pinnedPanelWidth = 360;
  static const double _minPinnedPanelWidth = 240;
  static const double _maxPinnedPanelWidth = 480;

  /// 面板占用总宽：面板 + 分割线，窗口自适应宽度按这个值增减。
  double get _pinnedPanelTotalWidth => _pinnedPanelWidth + 1;

  /// 停靠面板的会话列表（固定期间由 controller 变化驱动刷新）。
  List<Channel> _pinnedPanelSessions = const [];
  bool _pinnedPanelLoading = false;

  /// 上次装载面板列表时的会话键（dm:agentId / group:groupFamilyId）、
  /// 消息数和当前频道。键或同频道消息数变化才重拉列表；纯切换频道
  /// 只核对成员是否被删，不把每一行预览标过期。
  String? _pinnedPanelDataKey;
  int _pinnedPanelDataCount = -1;
  String? _pinnedPanelSeenChannelId;

  /// 停靠面板常驻，不能像抽屉那样每次打开临时建 notifier（随路由关闭
  /// dispose 会让面板子树的监听失效），改为页面级持有、随页面销毁。
  final ValueNotifier<int> _pinnedPanelRefreshTick = ValueNotifier<int>(0);
  final ValueNotifier<int> _pinnedPanelSelectionModeRequest =
      ValueNotifier<int>(0);

  /// 批量选择时抽屉要隐藏搜索 / 新建工具条：面板层写入，[ChatMoreDrawer]
  /// 监听；与上面两个 notifier 一样随页面存活。
  final ValueNotifier<bool> _pinnedPanelSelectionMode =
      ValueNotifier<bool>(false);

  /// 面板真正关心的只有"会话切换 / 消息数变化"这类结构性变化。流式
  /// chunk 只改消息内容，不计数、不换会话，用这个 tick 把面板与流式
  /// rebuild 解耦（_onControllerChanged 里按需自增）。
  final ValueNotifier<int> _pinnedPanelStructTick = ValueNotifier<int>(0);
  int _pinnedPanelLastMessageCount = -1;
  String? _pinnedPanelLastChannelId;

  /// 外层结构快照门控（见 _onControllerChanged）：快照相等就不整页
  /// setState。init 后首帧前置为 null，保证首次通知一定触发 rebuild。
  OuterStructuralSnapshot? _lastOuterSnapshot;

  /// 清空会话等不可关闭 overlay 是否仍在栈上。Dismiss 必须对上这次 show，
  /// 否则会 pop 掉聊天页或抽屉。
  bool _clearingOverlayOpen = false;

  // Pending highlight from search navigation
  String? _pendingHighlightMessageId;

  // Whether She agent needs LLM model configuration
  bool _sheNeedsConfig = false;
  RemoteAgent? _sheAgent;

  // Whether the current agent's LLM supports audio/voice input
  bool _agentSupportsAudio = false;

  // Whether the current agent supports image input routing
  bool _agentSupportsImage = false;

  /// Last draft key used for migrate-from-agent → channel.
  String? _lastDraftKey;

  /// 原位切换会话（停靠面板）进行中：抑制草稿持久化与迁移，防止旧频道的
  /// 输入文本被写进新频道的草稿 key（清空输入框、controller 通知都会触发
  /// 相应回调，见 [_onTextChanged] / [_maybeMigrateComposerDraftKey]）。
  bool _switchingChannelDraft = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _drawerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );

    _controller = ChatController(
      agentId: widget.agentId,
      initialAgentName: widget.agentName,
      initialAgentAvatar: widget.agentAvatar,
      initialChannelId: widget.channelId,
      embedded: widget.embedded,
      onClose: widget.onClose,
      onSwitchChannel: widget.onSwitchChannel,
      getUserId: () => LocalUserIdentity.id,
      getUserName: () => LocalUserIdentity.displayName,
    );

    _controller.addListener(_onControllerChanged);
    _eventSubscription = _controller.events.listen(_handleControllerEvent);

    _audioRecordingService = AudioRecordingService();
    // 振幅/计时的高频采样（~15Hz）由 overlay 内部 ValueListenableBuilder
    // 消费，这里只跟 isRecording 翻转，避免录音期间整页 rebuild。
    var wasRecording = false;
    _recordingSubscription = _audioRecordingService.stateStream.listen((state) {
      if (mounted && state.isRecording != wasRecording) {
        wasRecording = state.isRecording;
        setState(() {
          _isRecording = state.isRecording;
          if (!state.isRecording) _isCancelZone = false;
        });
      }
    });

    _restoreComposerDraft();
    _messageController.addListener(_onTextChanged);
    _textFieldFocusNode.addListener(_onFocusChanged);
    _itemPositionsListener.itemPositions.addListener(_onItemPositionsChanged);

    if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
      HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    }

    // 本地记录先上屏，再做 agent 级会话同步。两者并行时同步会占住数据库，
    // 首次进入要等整次同步结束才看得到聊天。
    unawaited(_openChatThenSyncPeerAgent());
    _audioRecordingService.requestPermission();
    _pendingHighlightMessageId = widget.highlightMessageId;
    _checkSheNeedsConfig();
    _checkAgentAudioSupport();
    _checkAgentImageSupport();
    _ensurePeerSlashCommands();
    _restorePinnedPanelState();
    // 断连期间被判死的 turn，其结果可能仍留在远端 —— 重连后 service 会发
    // reconcile 通知，这里对当前 agent 做一次增量历史同步把结果补回。
    _reconcileSubscription =
        PeerAgentClientService.instance.reconcileRequests.listen((key) {
      unawaited(_onPeerReconcileRequest(key));
    });
    if (widget.agentId == SheService.sheId) {
      _shePeerListSubscription =
          PeerConnectionManager.instance.peerListChanged.listen((_) {
        if (!mounted) return;
        unawaited(_checkSheNeedsConfig());
      });
    }
    // 恢复票据状态：顶部瞬时提示 + 补回后刷新列表。broadcast 流不回放，
    // 所以刚进页时主动取一次当前状态（例如票据在别处判死、页面刚打开）。
    _recoverySubscription =
        PeerAgentClientService.instance.recoveryEvents.listen((event) {
      if (!mounted) return;
      unawaited(_onPeerRecoveryEvent(event));
    });
    // broadcast 流不回放历史状态；进页回放放在 _openChatThenSyncPeerAgent
    // 里、等 _controller.init() 解析出真正的 channelId 之后再做。
    _channelActivitySubscription = _controller
        .localDatabaseService.channelActivityStream
        .listen((changedChannelId) {
      _otherSessionsUnreadDebounce?.cancel();
      _otherSessionsUnreadDebounce =
          Timer(const Duration(milliseconds: 120), () {
        _otherSessionsUnreadDebounce = null;
        if (!mounted) return;
        unawaited(_refreshOtherSessionsUnread());
        // 别的会话被主机补进来或清掉时，停靠的列表要跟着变。
        // 当前会话自己的消息仍走消息数那条刷新，避免流式输出整表重查。
        final current = _controller.currentChannelId;
        if (_panelPinned &&
            (changedChannelId.isEmpty || changedChannelId != current)) {
          unawaited(_refreshPinnedPanelSessions(force: true));
        }
      });
    });
  }

  @override
  void didUpdateWidget(covariant ChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.highlightMessageId != null &&
        widget.highlightMessageId != oldWidget.highlightMessageId) {
      _pendingHighlightMessageId = widget.highlightMessageId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _pendingHighlightMessageId == null) return;
        final mid = _pendingHighlightMessageId!;
        _pendingHighlightMessageId = null;
        _scrollToMessage(mid);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
      HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    }
    // Capture text before tearing down; publish after this frame so the
    // conversation list can reorder once navigation has settled.
    final draftText = _messageController.text;
    final draftKey = _composerDraftKey();
    final agentId = widget.agentId;
    final groupFamilyId = _composerGroupFamilyId();
    if (draftKey != null) {
      getIt<ComposerDraftService>().setDraft(
        draftKey,
        draftText,
        agentId: agentId,
        groupFamilyId: groupFamilyId,
      );
    }
    unawaited(getIt<ComposerDraftService>().flush());
    final draftService = getIt<ComposerDraftService>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      draftService.publish();
    });

    _eventSubscription?.cancel();
    _reconcileSubscription?.cancel();
    _shePeerListSubscription?.cancel();
    _recoverySubscription?.cancel();
    for (final requestId in _recoveryToastRequestIds) {
      hideTopToast(owner: _recoveryToastOwner(requestId));
    }
    _recoveryToastRequestIds.clear();
    _channelActivitySubscription?.cancel();
    _otherSessionsUnreadDebounce?.cancel();
    _hasOtherSessionsUnread.dispose();
    _scrollToBottomState.dispose();
    _mobileMinimapScrollActive.dispose();
    _minimapWheelIdle?.cancel();
    _controller.removeListener(_onControllerChanged);
    _navControllerDisposed = true;
    _controller.dispose();
    _recordingSubscription?.cancel();
    _itemPositionsListener.itemPositions
        .removeListener(_onItemPositionsChanged);
    _programmaticScrollClearTimer?.cancel();
    _highlightTimer?.cancel();
    _resumeRecoveryTimer?.cancel();
    // 去抖中的已读标记在离开页面前落库，避免丢已读。
    _flushPendingMarkRead();
    _audioRecordingService.dispose();
    _messageController.dispose();
    _textFieldFocusNode.dispose();
    _pinnedPanelRefreshTick.dispose();
    _pinnedPanelStructTick.dispose();
    _pinnedPanelSelectionModeRequest.dispose();
    _pinnedPanelSelectionMode.dispose();
    // 抽屉挂在 root Navigator 上、动画控制器却由本页持有。任何未先
    // await dismissed 的拆页（工作流、通知跳转、CloseScreen）都会把
    // 退场卡死，遮罩冻在全屏。dispose 时立刻卸路由，不能再播退场。
    _forceRemoveDrawerRoute();
    // 先停再释放：mixin 的 ticker 在 super.dispose() 里才释放，直接 dispose
    // 仍处于 active 状态的控制器会触发 ticker 断言。
    _drawerController.stop();
    _drawerController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _controller.onAppLifecycleChanged(state == AppLifecycleState.resumed);

    if (state == AppLifecycleState.resumed) {
      // 息屏期间被判死的 peer turn，结果可能只留在远端 transcript。
      // 重连现在通常 1~3s 内完成，_maybeSyncPeerAgent 内部会等 connected，
      // 不需要先睡 2s；500ms 只用来合并同一次恢复里的重复事件。
      _resumeRecoveryTimer?.cancel();
      _resumeRecoveryTimer = Timer(const Duration(milliseconds: 500), () {
        if (mounted) unawaited(_recoverPeerTurnOnResume());
      });
    }

    // If the app loses focus while recording (e.g. Samsung edge panel, app
    // switch, incoming call), stop the recording so it doesn't run forever.
    if (state != AppLifecycleState.resumed) {
      unawaited(getIt<ComposerDraftService>().flush());
    }
    if (state != AppLifecycleState.resumed &&
        _audioRecordingService.currentState.isRecording) {
      _audioRecordingService.cancelRecording();
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    _maybeMigrateComposerDraftKey();
    final messageCount = _controller.messages.length;
    final channelId = _controller.currentChannelId;
    if (messageCount != _trackedMessageCount ||
        channelId != _pinnedPanelLastChannelId) {
      _trackedMessageCount = messageCount;
      unawaited(_refreshOtherSessionsUnread());
    }
    // 停靠面板只跟随结构性变化：会话切换 / 消息数增减。流式 chunk 只改
    // 内容，不触发面板 rebuild。
    if (messageCount != _pinnedPanelLastMessageCount ||
        channelId != _pinnedPanelLastChannelId) {
      _pinnedPanelLastMessageCount = messageCount;
      _pinnedPanelLastChannelId = channelId;
      _pinnedPanelStructTick.value++;
    }
    final isStreaming = _controller.streamingMessageId != null ||
        _controller.groupStreamingMessageIds.isNotEmpty;
    if (!isStreaming) {
      _liveFollowStreaming = false;
    }
    // 结构快照门控：外层 build 消费的字段都没变就不 setState。流式
    // chunk 只改正在输出的气泡（streamingListenable）。交互卡等非逐字
    // 内容变化才由 contentListenable 重建整列。外层 Scaffold/AppBar/
    // 输入区/面板对 chunk 无动于衷。此前"流式期间无条件整页 rebuild"
    // 是长会话掉帧的主因。快照字段清单见 OuterStructuralSnapshot 注释，
    // 外层新增消费字段必须同步进去。
    final snapshot = OuterStructuralSnapshot.of(_controller);
    if (snapshot == _lastOuterSnapshot) return;
    _lastOuterSnapshot = snapshot;
    setState(() {});
  }

  // ---------------------------------------------------------------------------
  // Event handling
  // ---------------------------------------------------------------------------

  void _handleControllerEvent(ChatEvent event) {
    if (!mounted) return;

    switch (event) {
      case ShowSnackBarEvent(:final message):
        _showLocalizedSnackBar(message);
      case ShowErrorSnackBarEvent(:final message):
        _showLocalizedSnackBar(message, isError: true);
      case ShowRetrySnackBarEvent(:final interruptedInfo):
        final l10n = AppLocalizations.of(context);
        showTopToast(
          context,
          l10n.chat_connectionInterrupted,
          icon: Icons.wifi_off,
          color: Colors.orange,
          duration: const Duration(seconds: 8),
          actionLabel: l10n.chat_connectionInterruptedRetry,
          onAction: () => _controller.retryLastUserMessage(interruptedInfo),
        );
      case ShowReconnectingSnackBarEvent(:final attempt, :final total):
        final l10n = AppLocalizations.of(context);
        // 带上 owner，收尾时只收自己的提示，不误关恢复票据的持久提示。
        showTopToast(
          context,
          l10n.chat_reconnectingAttempt(attempt, total),
          icon: Icons.wifi_tethering,
          color: Colors.orange,
          owner: _kReconnectToastOwner,
          duration: const Duration(seconds: 30),
        );
      case HideReconnectingSnackBarEvent():
        hideTopToast(owner: _kReconnectToastOwner);
      case NavigateToSessionEvent(
          :final channelId,
          :final agentId,
          :final agentName,
          :final agentAvatar,
          :final embedded,
          :final manualActivation
        ):
        // 新建/切换会话（createNewSession 等）会导航替换当前页：必须先关抽屉
        // 并等它彻底销毁，否则共享动画控制器随本页 dispose，抽屉冻结在屏幕
        // 上（见 _closeDrawerAndWait 注释）。_handleNavigateToSession 内部
        // 先 await 再导航，这里异步调度。
        unawaited(_handleNavigateToSession(
          channelId: channelId,
          agentId: agentId,
          agentName: agentName,
          agentAvatar: agentAvatar,
          embedded: embedded,
          manualActivation: manualActivation,
        ));
      case ShowLoadingOverlayEvent(:final message):
        _showClearingOverlay(
          _resolveSnackBarMessage(AppLocalizations.of(context), message),
        );
      case DismissOverlayEvent():
        _dismissClearingOverlay();
      case ResubmitLostFormAnswerEvent(
          :final message,
          :final approvalId,
          :final values,
        ):
        unawaited(_controller.resubmitLostFormAnswer(
          message,
          approvalId,
          values,
          instructionName: AppLocalizations.of(context).widget_formSubmitted,
        ));
      case RequestScrollToBottomEvent(:final force):
        if (_pendingHighlightMessageId != null) {
          final mid = _pendingHighlightMessageId!;
          _pendingHighlightMessageId = null;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _scrollToMessage(mid);
          });
        } else {
          // Force (new send / reattach) always resumes live follow — otherwise a
          // stuck scrolled-up flag from a prior turn keeps skipping rebuilds /
          // follow-scrolls (worse with long message lists).
          if (force) {
            _liveFollowStreaming = true;
            if (_isUserScrolledUp) {
              _clearScrolledUpState(notify: false);
            }
          }
          _scrollToBottom(force: force);
        }
      case ShowHistoryRequestDialogEvent(:final reason, :final result):
        _showHistoryRequestDialog(reason).then((approved) {
          if (!result.isCompleted) result.complete(approved);
        });
      case CloseScreenEvent():
        unawaited(_closeDrawerThenLeave());
      case AgentInfoUpdatedEvent():
        // Already handled via notifyListeners
        break;
      case RestoreQueueToComposerEvent(:final content, :final attachments):
        // 发送失败：队列内容倒回输入框，聚焦让用户重新编辑；
        // 附件按 pouch_uri 引用重建（不复制），无 pouch_uri 时写临时文件兜底。
        _messageController.value = TextEditingValue(
          text: content,
          selection: TextSelection.collapsed(offset: content.length),
        );
        _textFieldFocusNode.requestFocus();
        if (attachments.isNotEmpty) {
          unawaited(_restorePendingAttachments(attachments));
        }
      case GroupInteractionRequestEvent():
        // User is already in this chat — the approval/interaction card is in
        // the message list. Only scroll into view; do not also toast.
        _scrollToBottom(force: true);
    }
  }

  /// 发送失败倒回输入框后，重建待发送附件。
  ///
  /// 优先用附件持久化时写入的 `pouch_uri` 重建 [StoreAttachmentRef] 引用
  ///（发送时 `saveAttachment` 直接引用储物袋文件，不复制）；无 pouch_uri
  ///（异常中间态）时把字节写临时文件兜底。
  Future<void> _restorePendingAttachments(
    List<AttachmentData> attachments,
  ) async {
    for (var i = 0; i < attachments.length; i++) {
      if (_pendingQueue.isFull) break;
      final att = attachments[i];
      final added = await _tryRestoreStoreRefAttachment(att);
      if (added) continue;
      // 撤回回填的引用只有 pouch_uri + 名字，没有文件字节：储物袋 ACL /
      // 主机离线导致引用重建失败时绝不能落一个 0 字节的假附件。
      if (att.bytes.isEmpty) {
        LoggerService().warning(
          '_restorePendingAttachments: no bytes and store ref restore failed, '
          'skipping ${att.fileName}',
          tag: 'ChatScreen',
        );
        continue;
      }
      try {
        final dir = await getTemporaryDirectory();
        final file = File(
          '${dir.path}/${AttachmentData.safeFileName(att.fileName)}_$i',
        );
        await file.writeAsBytes(att.bytes, flush: true);
        await _pendingQueue.addFromFile(file, isFromClipboard: true);
      } catch (e) {
        LoggerService().error(
          '_restorePendingAttachments temp file error',
          tag: 'ChatScreen',
          error: e,
        );
      }
    }
    if (mounted) setState(() {});
  }

  /// 尝试用 [AttachmentData] 的 `pouch_uri` 引用方式重建附件；失败返回 false。
  Future<bool> _tryRestoreStoreRefAttachment(AttachmentData att) async {
    final storeUri = att.extraMetadata?['pouch_uri'] as String?;
    if (storeUri == null || storeUri.isEmpty) return false;
    try {
      final scoped = PouchV2Uri.tryParse(storeUri);
      if (scoped != null) {
        return await _pendingQueue.addFromStoreRef(StoreAttachmentRef.scoped(
          pouchId: scoped.pouchId,
          scope: scoped.scope,
          path: scoped.path,
          displayName: att.fileName,
          sizeBytes: att.sizeBytes,
        ));
      }
      final parsed = parseStoreUri(storeUri);
      if (!parsed.ref.isLatest) return false;
      final ref = StoreAttachmentRef(
        deviceId: await resolveStoreDevice(parsed.space),
        space: parsed.space,
        path: parsed.path,
        displayName: att.fileName,
        sizeBytes: att.sizeBytes,
      );
      return await _pendingQueue.addFromStoreRef(ref);
    } catch (_) {
      return false;
    }
  }

  void _showLocalizedSnackBar(String key, {bool isError = false}) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    final text = _resolveSnackBarMessage(l10n, key);
    showTopToast(
      context,
      text,
      icon: isError ? Icons.error_outline : Icons.info_outline,
      color: isError ? Colors.red.shade400 : Colors.blueGrey,
    );
  }

  /// 将 controller 发出的 SnackBar key 解析为本地化字符串。
  /// 支持格式：
  /// - 纯 key：'chat_sessionCleared' → l10n.chat_sessionCleared
  /// - 带参数 key：'chat_batchDeleteSuccess:3' → l10n.chat_batchDeleteSuccess(3)
  /// - 未匹配的 key → 按冒号分割取后半部分（兼容错误信息透传）
  String _resolveSnackBarMessage(AppLocalizations l10n, String key) {
    // 解析 key 和参数
    final colonIdx = key.indexOf(':');
    final name = colonIdx >= 0 ? key.substring(0, colonIdx) : key;
    final param = colonIdx >= 0 ? key.substring(colonIdx + 1) : '';

    switch (name) {
      case 'chat_sessionCleared':
        return l10n.chat_sessionCleared;
      case 'chat_allSessionsCleared':
        return l10n.chat_allSessionsCleared;
      case 'chat_groupSessionCleared':
        return l10n.chat_groupSessionCleared;
      case 'chat_allGroupSessionsCleared':
        return l10n.chat_allGroupSessionsCleared;
      case 'chat_noAgentSelected':
        return l10n.chat_noAgentSelected;
      case 'chat_groupBoundInputDisabled':
        return l10n.chat_groupBoundInputDisabled;
      case 'chat_batchDeleteSuccess':
        return l10n.chat_batchDeleteSuccess(int.tryParse(param) ?? 0);
      case 'chat_clearingSession':
        return l10n.chat_clearingSession;
      case 'chat_clearingAllSessions':
        return l10n.chat_clearingAllSessions;
      case 'chat_clearingGroupSession':
        return l10n.chat_clearingGroupSession;
      case 'chat_clearingAllGroupSessions':
        return l10n.chat_clearingAllGroupSessions;
      case 'chat_forkingSession':
        return l10n.chat_forkingSession;
      case 'chat_copyingSession':
        return l10n.chat_copyingSession;
      case 'chat_sessionDeleteFailed':
        return l10n.chat_sessionDeleteFailed;
      case 'chat_clearSessionFailed':
        return l10n.chat_clearSessionFailed(param);
      case 'chat_copySessionFailed':
        return l10n.chat_copySessionFailed(param);
      case 'chat_loadFailed':
        return l10n.chat_loadFailed(param);
      case 'chat_searchError':
        return l10n.chat_searchError(param);
      case 'chat_groupChatError':
        return l10n.chat_groupChatError(param);
      case 'chat_fileMessageFailed':
        return l10n.chat_fileMessageFailed(param);
      case 'chat_reconnectFailed':
        return l10n.chat_reconnectFailed;
      case 'chat_responseError':
        return l10n.chat_responseError(param);
      case 'chat_peerTurnStillRunning':
        return l10n.chat_peerTurnStillRunning;
      case 'chat_answerAfterReply':
        return l10n.chat_answerAfterReply;
      // 队列控制面 ACK：控制器用语义化 key 发 Toast，避免把原始 key 显示给用户。
      case 'chat_queueAlreadyStarted':
        return l10n.chat_queueAlreadyStarted;
      case 'chat_queuePersistWarning':
        return l10n.chat_queuePersistWarning;
      case 'chat_queueDeleteFailed':
        return l10n.chat_queueDeleteFailed;
      case 'chat_queueEditFailed':
        return l10n.chat_queueEditFailed;
      case 'chat_queueReorderFailed':
        return l10n.chat_queueReorderFailed;
      case 'chat_queueFull':
        return l10n.chat_queueFull;
      // 排队期附件被拒收：控制器按 reason 发语义化 key，中文 UI 不再显示
      // 硬编码英文，超限与构建失败也分开说明。
      case 'chat_queueAttachmentTooLarge':
        return l10n.chat_queueAttachmentTooLarge;
      case 'chat_queueAttachmentBuildFailed':
        return l10n.chat_queueAttachmentBuildFailed;
      // 0ms 乐观排队条还没拿到主机 request_id：此时任何队列改动都会
      // not_found，用现成的「请稍候」词条轻提示，等权威快照自动收口。
      case 'chat_queueStillSubmitting':
        return l10n.pouch_busy;
      case 'osTool_approvalExpired':
        return l10n.osTool_approvalExpired;
      case 'chat_historyLoadFailed':
        return l10n.chat_historyLoadFailed(param);
      case 'chat_modalityNotSupported':
        switch (param) {
          case 'audio':
            return l10n.chat_modalityNotSupported_audio;
          case 'video':
            return l10n.chat_modalityNotSupported_video;
          case 'image':
          default:
            return l10n.chat_modalityNotSupported_image;
        }
      default:
        // 未知 key：若含冒号则取后半部分（错误详情），否则原样返回
        return colonIdx >= 0 ? param : key;
    }
  }

  // ---------------------------------------------------------------------------
  // Text / scroll / focus callbacks
  // ---------------------------------------------------------------------------

  void _onTextChanged() {
    // 原位切换会话中清空输入框触发：不能把空文本覆写刚保存的旧频道草稿。
    if (_switchingChannelDraft) return;
    // Mention detection is handled inside ChatInputArea
    _persistComposerDraft();
  }

  String? _composerDraftKey() {
    return ComposerDraftService.keyFor(
      channelId: _controller.currentChannelId ?? widget.channelId,
      agentId: widget.agentId,
    );
  }

  String? _composerGroupFamilyId() {
    return _controller.groupChannel?.groupFamilyId;
  }

  void _restoreComposerDraft() {
    final key = _composerDraftKey();
    if (key == null) return;
    _lastDraftKey = key;
    final service = getIt<ComposerDraftService>();
    _attachedInstruction = service.attachedInstruction(key);
    var draft = service.getDraft(key);
    // Channel may not have been resolved on the previous leave; fall back to
    // the agent-scoped draft / instruction pill and migrate it forward.
    final agentId = widget.agentId;
    if ((draft.isEmpty || _attachedInstruction == null) &&
        agentId != null &&
        agentId.isNotEmpty &&
        key != ComposerDraftService.agentListKey(agentId)) {
      final agentKey = ComposerDraftService.agentListKey(agentId);
      // 别名已经挂在另一条会话上时，那是没发出去的草稿，不能灌进当前会话。
      if (!service.listAliasMirrorsAnotherChannel(agentKey, channelId: key)) {
        draft = service.getDraft(agentKey);
        final aliasPill = service.attachedInstruction(agentKey);
        if (draft.isNotEmpty || aliasPill != null) {
          // 只搬草稿文本：别名上「另一条会话尚未落频道」的胶囊不能被这次
          // 恢复抢进当前频道，胶囊归 _maybeMigrateComposerDraftKey 处理。
          service.migrate(fromKey: agentKey, toKey: key, carryPill: false);
          _attachedInstruction = service.attachedInstruction(key);
          // Keep list alias so the conversation list can still find it.
          if (draft.isNotEmpty) {
            service.setDraft(
              key,
              draft,
              agentId: agentId,
              groupFamilyId: _composerGroupFamilyId(),
            );
          }
        }
      }
    }
    if (draft.isEmpty) return;
    _messageController.value = TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
    );
  }

  /// 离开当前会话前，把输入框里还没发出去的文字落成这条会话的草稿。
  ///
  /// 输入框是空的时什么都不写：空写入会连带清掉 agent / 群的列表别名，
  /// 把另一条会话的未发送内容从列表上抹掉。
  void _persistUnsentComposerBeforeLeave() {
    if (_messageController.text.trimRight().isEmpty) return;
    _persistComposerDraft();
  }

  void _persistComposerDraft({bool notify = false}) {
    final key = _composerDraftKey();
    if (key == null) return;
    _lastDraftKey = key;
    getIt<ComposerDraftService>().setDraft(
      key,
      _messageController.text,
      agentId: widget.agentId,
      groupFamilyId: _composerGroupFamilyId(),
      notify: notify,
    );
  }

  void _clearComposerDraft() {
    final key = _composerDraftKey();
    if (key == null) return;
    getIt<ComposerDraftService>().clearDraft(
      key,
      agentId: widget.agentId,
      groupFamilyId: _composerGroupFamilyId(),
    );
  }

  /// When channelId resolves after load, migrate drafts and write list aliases.
  void _maybeMigrateComposerDraftKey() {
    // 原位切换会话中：草稿已按旧 key 保存、新草稿由切换助手恢复，这里的
    // 迁移/回填逻辑会互相踩踏（详见 _switchPinnedSessionInPlace）。
    if (_switchingChannelDraft) return;
    final channelId = _controller.currentChannelId;
    if (channelId == null || channelId.isEmpty) return;

    final service = getIt<ComposerDraftService>();
    final agentId = widget.agentId;
    final groupFamilyId = _composerGroupFamilyId();

    if (_lastDraftKey != channelId) {
      if (agentId != null && agentId.isNotEmpty) {
        service.migrate(
          fromKey: ComposerDraftService.agentListKey(agentId),
          toKey: channelId,
        );
      }
      final nextPill = service.attachedInstruction(channelId);
      if (!identical(nextPill, _attachedInstruction)) {
        _attachedInstruction = nextPill;
        if (mounted) setState(() {});
      }
      if (_messageController.text.isEmpty) {
        final draft = service.getDraft(channelId);
        if (draft.isNotEmpty) {
          _messageController.value = TextEditingValue(
            text: draft,
            selection: TextSelection.collapsed(offset: draft.length),
          );
        }
      }
      _lastDraftKey = channelId;
      if (_messageController.text.trimRight().isNotEmpty) {
        _persistComposerDraft();
      }
      return;
    }

    // Channel already known — sync group list alias once it becomes available.
    if (groupFamilyId != null &&
        _messageController.text.trimRight().isNotEmpty &&
        !service.hasDraft(ComposerDraftService.groupListKey(groupFamilyId))) {
      _persistComposerDraft();
    }
  }

  void _onFocusChanged() {
    if (_textFieldFocusNode.hasFocus &&
        (_showEmojiPicker || _showAttachmentPanel)) {
      setState(() {
        _showEmojiPicker = false;
        _showAttachmentPanel = false;
      });
    }
  }

  /// Reverse list: index 0 is the newest message at the visual bottom.
  /// Checks whether index 0's bottom edge (`itemLeadingEdge`) is actually at
  /// the visual bottom of the viewport, rather than merely having any pixel of
  /// a tall streaming message visible on screen.
  bool _isAtBottom() {
    return _streamingScrollAnchor.isAtBottom(
      _itemPositionsListener.itemPositions.value,
    );
  }

  /// Height of the chat message Stack itself. ScrollNotification metrics can
  /// come from nested scrollers inside a bubble, so they are not authoritative
  /// for the reverse chat viewport.
  double? _measureMessageViewportHeight() {
    final renderObject = _messageStackKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;
    final height = renderObject.size.height;
    return height.isFinite && height > 0 ? height : null;
  }

  /// Stop a superseded smooth scroll animation without moving the viewport.
  /// `ItemScrollController` has no cancel API, but `jumpTo` calls the package's
  /// internal `_stopScroll`; using the first visible item's leading edge makes
  /// that stop effectively position-preserving.
  ///
  /// Returns `true` when an in-flight animation was actually stopped via
  /// `jumpTo`, so callers that immediately follow up with `scrollTo` can wait
  /// one frame for `PositionedList` to lay out its updated anchor.
  bool _cancelInFlightScrollAnimation() {
    if (!_navScrollAnimationInFlight || !_itemScrollController.isAttached) {
      return false;
    }
    final positions = _itemPositionsListener.itemPositions.value;
    if (positions.isEmpty) return false;
    // Use an item whose leading edge is actually inside the viewport; clamping
    // a negative edge to 0 would move the list, and positions.first is not
    // guaranteed to be that item.
    ItemPosition? anchor;
    for (final position in positions) {
      if (position.itemLeadingEdge < 0 || position.itemLeadingEdge > 1) {
        continue;
      }
      if (anchor == null ||
          position.itemLeadingEdge < anchor.itemLeadingEdge) {
        anchor = position;
      }
    }
    if (anchor == null) return false;
    try {
      _lastUserScrollDirection = ScrollDirection.idle;
      _currentAnchorIndex = anchor.index;
      _beginProgrammaticScroll();
      _itemScrollController.jumpTo(
        index: anchor.index,
        alignment: anchor.itemLeadingEdge,
      );
      return true;
    } catch (_) {
      // The positioned list may be transitioning; the new navigation retries.
      return false;
    }
  }

  void _syncScrollToBottomButton() {
    if (!mounted) return;
    final next = (visible: _isUserScrolledUp, unread: _unreadMessageCount);
    if (_scrollToBottomState.value != next) {
      _scrollToBottomState.value = next;
    }
  }

  void _engageUserScrolledUp() {
    _liveFollowStreaming = false;
    _isProgrammaticScrolling = false;
    _programmaticScrollClearTimer?.cancel();
    _streamingScrollAnchor.isUserScrolledUp = true;
    if (!_isUserScrolledUp) {
      // Update synchronously before notifying the button so controller
      // callbacks in the same frame observe the updated state immediately,
      // without rebuilding the whole ChatScreen during the first scroll frame.
      _isUserScrolledUp = true;
      _controller.isUserScrolledUp = true;
      _syncScrollToBottomButton();
    }
  }

  void _clearScrolledUpState({bool notify = true}) {
    // 值没变就不通知：itemPositions 在惯性滚动中高频触发。
    final unchanged = !_isUserScrolledUp && _unreadMessageCount == 0;
    _isUserScrolledUp = false;
    _unreadMessageCount = 0;
    _controller.isUserScrolledUp = false;
    _streamingScrollAnchor.isUserScrolledUp = false;
    _streamingScrollAnchor.clearPendingDelta();
    if (notify && !unchanged) _syncScrollToBottomButton();
  }

  void _jumpToIndex(int index, {double alignment = 0.0}) {
    _currentAnchorIndex = index;
    _beginProgrammaticScroll();
    _itemScrollController.jumpTo(index: index, alignment: alignment);
  }

  /// 已读标记去抖：itemPositions / 滚动结束回调在惯性滚动中高频触发，
  /// 每次都写库会把滚动路径拖出 IO 抖动。250ms 尾随合并，停止滚动后
  /// 落一次库；dispose 前 flush 防丢已读。
  Timer? _markReadDebounceTimer;

  void _scheduleMarkMessagesAsRead() {
    _markReadDebounceTimer?.cancel();
    _markReadDebounceTimer = Timer(const Duration(milliseconds: 250), () {
      _markReadDebounceTimer = null;
      if (!mounted) return;
      _controller.markMessagesAsReadIfAtBottom();
      unawaited(_refreshOtherSessionsUnread());
    });
  }

  void _flushPendingMarkRead() {
    // 只在有挂起的去抖时才落库：dispose 里无条件调用会给每次退页都
    // 塞一次多余 DB 写。
    if (_markReadDebounceTimer == null) return;
    _markReadDebounceTimer?.cancel();
    _markReadDebounceTimer = null;
    if (!mounted) return;
    _controller.markMessagesAsReadIfAtBottom();
    unawaited(_refreshOtherSessionsUnread());
  }

  void _beginProgrammaticScroll() {
    _isProgrammaticScrolling = true;
    final generation = ++_programmaticScrollGeneration;
    _programmaticScrollClearTimer?.cancel();

    // Long lists may take several frames before jumpTo lands and before
    // ItemPositionsListener reports index 0. Keep the guard until then,
    // with a hard ceiling so a failed jump cannot stick forever.
    final startedAt = DateTime.now();
    const maxWait = Duration(milliseconds: 800);

    void settle() {
      if (!mounted || generation != _programmaticScrollGeneration) return;
      final settledAtBottom = _currentAnchorIndex == 0 &&
          !_navScrollAnimationInFlight &&
          _isAtBottom();
      if (settledAtBottom || DateTime.now().difference(startedAt) >= maxWait) {
        _isProgrammaticScrolling = false;
        return;
      }
      _programmaticScrollClearTimer =
          Timer(const Duration(milliseconds: 50), settle);
    }

    _programmaticScrollClearTimer =
        Timer(const Duration(milliseconds: 50), settle);
  }

  void _onItemPositionsChanged() {
    if (!mounted || _isProgrammaticScrolling) return;
    if (_isUserScrolledUp &&
        !_isPointerDown &&
        _lastUserScrollDirection != ScrollDirection.forward &&
        _isAtBottom()) {
      _clearScrolledUpState();
      _scheduleMarkMessagesAsRead();
    }
    if (_controller.hasMoreOlderMessages &&
        !_controller.isLoadingOlderMessages &&
        !_liveFollowStreaming) {
      unawaited(_maybeLoadOlderMessages());
    }
  }

  /// When the user scrolls near the oldest loaded edge, prepend the next page
  /// and re-anchor so the viewport does not jump.
  Future<void> _maybeLoadOlderMessages({bool force = false}) async {
    final c = _controller;
    // An explicit minimap "load older" also cancels any in-flight smooth jump;
    // prepending rows would otherwise race with that navigation.
    if (force) {
      ++_navScrollGeneration;
      _cancelInFlightScrollAnimation();
    }
    if (!c.hasMoreOlderMessages || c.isLoadingOlderMessages) return;
    if (c.messages.isEmpty) return;
    // Stay out of the way of live follow / automatic programmatic scrolling.
    // An explicit minimap click overrides the transient programmatic guard.
    if (_liveFollowStreaming || (!force && _isProgrammaticScrolling)) return;

    final positions = _itemPositionsListener.itemPositions.value;
    if (positions.isEmpty) return;

    final itemCount = c.messages.length;
    var maxIndex = 0;
    ItemPosition? topMost;
    for (final p in positions) {
      if (p.index >= maxIndex) {
        maxIndex = p.index;
        topMost = p;
      }
    }
    // Reverse list: high index == older. Auto-paging triggers near the oldest
    // edge; the minimap's explicit "load older" affordance skips that gate.
    if (!force && maxIndex < itemCount - 4) return;
    if (topMost == null) return;

    final anchorIndex = topMost.index;
    final anchorAlignment = topMost.itemLeadingEdge;
    // 反向列表把 index 0 钉在最新一条。更早的消息插在时间轴开头后，
    // 已有消息的展示下标不变；按 added 去 jumpTo 会把视口整页掀走。
    final anchorId = MessageUtils.messageIdAtDisplayIndex(
      c.messages,
      anchorIndex,
      streamingIds: _streamingIdsOf(c),
    );

    final added = await c.loadOlderMessages();
    if (!mounted || added <= 0 || anchorId == null) return;
    if (!_itemScrollController.isAttached) return;

    final newIndex = MessageUtils.displayIndexOf(
      _controller.messages,
      anchorId,
      streamingIds: _streamingIdsOf(_controller),
    );
    if (newIndex < 0 || newIndex == anchorIndex) return;

    _beginProgrammaticScroll();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_itemScrollController.isAttached) return;
      if (newIndex < 0 || newIndex >= _controller.messages.length) return;
      _jumpToIndex(
        newIndex,
        alignment: anchorAlignment,
      );
    });
  }

  Set<String> _streamingIdsOf(ChatController controller) => {
        if (controller.streamingMessageId != null)
          controller.streamingMessageId!,
        ...controller.groupStreamingMessageIds,
      };

  void _onUserScroll(ScrollDirection direction) {
    if (_isProgrammaticScrolling && !_isPointerDown) {
      return;
    }
    _lastUserScrollDirection = direction;
    // In a reverse list, ScrollDirection.forward means scrolling toward older
    // messages (upward visually), and ScrollDirection.reverse means scrolling
    // toward newer messages (downward visually).
    if (direction == ScrollDirection.forward) {
      // Immediately disengage live-follow on upward user scroll — even if the
      // current streaming message (index 0) is still partially visible in the
      // viewport.
      _engageUserScrolledUp();
    } else if (direction == ScrollDirection.reverse) {
      // User is scrolling toward the bottom — handled in _onScrollEnd /
      // item position listener once the bottom edge is reached.
    }
  }

  void _onScrollUpdate(ScrollUpdateNotification notification) {
    if (_isProgrammaticScrolling && !_isPointerDown) return;
    final delta = notification.scrollDelta;
    if (delta == null) return;
    // In a reverse list, positive scrollDelta means moving upward (away from
    // the bottom). This catches desktop scrollbar thumb drags and trackpad /
    // wheel updates that may not emit UserScrollNotification(forward).
    if (delta > 0.5) {
      if (notification.dragDetails != null ||
          _isPointerDown ||
          !_isAtBottom()) {
        _lastUserScrollDirection = ScrollDirection.forward;
        _engageUserScrolledUp();
      }
    } else if (delta < -0.5) {
      _lastUserScrollDirection = ScrollDirection.reverse;
    }
  }

  void _onScrollEnd(ScrollMetrics metrics) {
    // Capture whether this end-of-scroll belongs to a user gesture before the
    // direction is reset; a programmatic jump must not cancel itself or snap
    // back to index 0 when navigating away from the bottom.
    final wasUserScrolling = _isPointerDown ||
        _lastUserScrollDirection != ScrollDirection.idle;
    _lastUserScrollDirection = ScrollDirection.idle;
    if (_isProgrammaticScrolling && !_isPointerDown) {
      return;
    }
    // When the user finishes scrolling and the list is at the very bottom
    // (pixels within tolerance of minScrollExtent and index 0's bottom edge
    // visible), clear the scrolled-up state.
    final atBottomEdge =
        (metrics.atEdge && metrics.pixels == metrics.minScrollExtent) ||
            (metrics.pixels <=
                    metrics.minScrollExtent +
                        StreamingScrollAnchor.bottomPixelTolerance &&
                _isAtBottom());
    if (atBottomEdge) {
      // Bottom landing always settles the read state, whether it came from a
      // user gesture or a programmatic force jump.
      if (_isUserScrolledUp) {
        _clearScrolledUpState();
        _scheduleMarkMessagesAsRead();
      }
      // Only a user-driven bottom landing cancels an in-flight navigation;
      // a programmatic jump to index 0 must not invalidate itself.
      if (wasUserScrolling) {
        ++_navScrollGeneration;
        _cancelInFlightScrollAnimation();
      }
      if (_currentAnchorIndex != 0 &&
          !_isPointerDown &&
          _itemScrollController.isAttached &&
          _controller.messages.isNotEmpty) {
        _jumpToIndex(0, alignment: 0.0);
      }
    }
  }

  bool _streamingFollowQueued = false;

  /// 流式气泡长高之后按需对齐到底部。
  ///
  /// 反向列表锚定在 `index 0` 且已在底部时，视口天然把 `index 0` 的底边钉在
  /// `0.0`，无需每个 chunk 调 `jumpTo`（`jumpTo` 会触发 `ScrollPosition.goIdle`
  /// 直接打断用户的滚动/拖拽手势）。仅在锚点不在 `0` 或未贴齐底边时补一次对齐。
  void _scheduleStreamingFollow() {
    if (_streamingFollowQueued) return;
    final streaming = _controller.streamingMessageId != null ||
        _controller.groupStreamingMessageIds.isNotEmpty;
    if (!streaming) return;
    if (_isUserScrolledUp || _isPointerDown) return;
    if (_currentAnchorIndex == 0 && _isAtBottom()) return;
    _streamingFollowQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _streamingFollowQueued = false;
      if (!mounted || _controller.messages.isEmpty) return;
      if (!_itemScrollController.isAttached) return;
      if (_isUserScrolledUp || _isPointerDown) return;
      if (_currentAnchorIndex == 0 && _isAtBottom()) return;
      final stillStreaming = _controller.streamingMessageId != null ||
          _controller.groupStreamingMessageIds.isNotEmpty;
      if (!stillStreaming) return;
      _jumpToIndex(0, alignment: 0.0);
    });
  }

  void _scrollToBottom({bool force = false, bool isNewMessage = false}) {
    if (_controller.messages.isEmpty) return;
    if (!force && (_isUserScrolledUp || _isPointerDown)) {
      if (isNewMessage) {
        _unreadMessageCount++;
        _syncScrollToBottomButton();
      }
      return;
    }
    if (isNewMessage) {
      _controller.markMessagesAsReadIfAtBottom();
    }
    // In reverse mode, index 0 is the newest (bottom) message.
    // During streaming, jump instantly: a 300ms scrollTo per chunk races with
    // UserScrollNotification and can stick [_isUserScrolledUp], freezing UI.
    final streamingFollow = _liveFollowStreaming ||
        _controller.streamingMessageId != null ||
        _controller.groupStreamingMessageIds.isNotEmpty;
    // A real bottom jump invalidates any in-flight minimap/search navigation.
    final generation = ++_navScrollGeneration;
    _cancelInFlightScrollAnimation();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _navScrollGeneration) return;
      if (_controller.messages.isEmpty) return;
      if (!_itemScrollController.isAttached) return;
      if (!force && (_isUserScrolledUp || _isPointerDown)) return;
      if (force || streamingFollow) {
        _jumpToIndex(0, alignment: 0.0);
      } else {
        _currentAnchorIndex = 0;
        _beginProgrammaticScroll();
        _itemScrollController
            .scrollTo(
          index: 0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        )
            .whenComplete(() {
          if (!mounted) return;
          // Extend guard past animation so trailing notifications are ignored.
          _beginProgrammaticScroll();
        });
      }
    });
  }

  Future<void> _refreshOtherSessionsUnread() async {
    // Bulk history sync notifies per channel, so these queries can pile up.
    // Collapse overlapping requests into one trailing refresh.
    if (_otherSessionsUnreadQueryInFlight) {
      _otherSessionsUnreadQueryPending = true;
      return;
    }
    _otherSessionsUnreadQueryInFlight = true;
    try {
      final channelId = _controller.currentChannelId;
      if (channelId == null) {
        _hasOtherSessionsUnread.value = false;
        return;
      }

      var count = 0;
      try {
        if (_controller.isGroupMode) {
          final group = _controller.groupChannel;
          if (group != null) {
            count = await _controller.localDatabaseService
                .getUnreadCountForGroupFamilyExcludingChannel(
              group.groupFamilyId,
              channelId,
            );
          }
        } else {
          var agentId = widget.agentId ?? _controller.agentId;
          if (agentId == null || agentId.isEmpty) {
            final ch = await _controller.localDatabaseService
                .getChannelById(channelId);
            agentId = ch == null
                ? null
                : ChatLoadChannelPlanner.firstAgentMemberId(ch);
          }
          if (agentId != null && agentId.isNotEmpty) {
            count = await _controller.localDatabaseService
                .getUnreadCountForAgentExcludingChannel(
              agentId,
              channelId,
            );
          }
        }
      } catch (_) {}

      if (!mounted) return;
      _hasOtherSessionsUnread.value = count > 0;
    } finally {
      _otherSessionsUnreadQueryInFlight = false;
      if (_otherSessionsUnreadQueryPending && mounted) {
        _otherSessionsUnreadQueryPending = false;
        unawaited(_refreshOtherSessionsUnread());
      }
    }
  }

  void _jumpToBottom() {
    ++_navScrollGeneration;
    final isStreaming = _controller.streamingMessageId != null ||
        _controller.groupStreamingMessageIds.isNotEmpty;
    if (isStreaming) {
      _liveFollowStreaming = true;
    }
    _clearScrolledUpState();
    _controller.markMessagesAsReadIfAtBottom();
    unawaited(_refreshOtherSessionsUnread());
    if (_controller.messages.isNotEmpty && _itemScrollController.isAttached) {
      // In reverse mode, index 0 is the newest (bottom) message.
      _jumpToIndex(0, alignment: 0.0);
    }
  }

  bool _isCurrentNavScroll(int? generation) =>
      mounted &&
      (generation == null || generation == _navScrollGeneration);

  Future<void> _scrollToMessage(String messageId) async {
    final generation = ++_navScrollGeneration;
    _lastUserScrollDirection = ScrollDirection.idle;
    final stopped = _cancelInFlightScrollAnimation();
    if (stopped) {
      await WidgetsBinding.instance.endOfFrame;
      if (!_isCurrentNavScroll(generation)) return;
    }
    final messagesBefore = _controller.messages;
    final lengthBefore = messagesBefore.length;
    final loaded = await _controller.ensureMessageLoaded(messageId);
    if (!loaded || !_isCurrentNavScroll(generation)) return;
    // Only an actual list expansion/replacement needs the deferred rebuild.
    final listChanged = !identical(messagesBefore, _controller.messages) ||
        lengthBefore != _controller.messages.length;
    if (listChanged) {
      await _waitForPendingListRefresh();
      if (!_isCurrentNavScroll(generation)) return;
    }

    // Use the same causal display order as ChatMessageList. A raw
    // messages.indexWhere() can be off by one or more after recovery/peer
    // history rows are reordered.
    final reversedIdx = MessageUtils.displayIndexOf(
      _controller.messages,
      messageId,
      streamingIds: _streamingIdsOf(_controller),
    );
    if (reversedIdx == -1) return;

    await _scrollToReversedIndex(
      reversedIdx,
      generation: generation,
    );
    if (!_isCurrentNavScroll(generation)) return;
    _highlightMessage(messageId);
  }

  int _currentNavDisplayIndex(ChatNavEntry entry) {
    final latest = _latestNavIndex;
    // Scrub events can arrive at 20Hz; reuse the shared snapshot's exact index
    // whenever the tick was built from the current nav revision.
    if (latest != null &&
        entry.navIndexRevision.isNotEmpty &&
        latest.structuralKey == entry.navIndexRevision) {
      return entry.displayReversedIndex;
    }
    return MessageUtils.displayIndexOf(
      _controller.messages,
      entry.messageId,
      streamingIds: _streamingIdsOf(_controller),
    );
  }

  Future<void> _scrollToNavEntry(ChatNavEntry entry) async {
    final generation = ++_navScrollGeneration;
    _lastUserScrollDirection = ScrollDirection.idle;
    final stopped = _cancelInFlightScrollAnimation();
    if (stopped) {
      await WidgetsBinding.instance.endOfFrame;
      if (!_isCurrentNavScroll(generation)) return;
    }
    final currentIndex = _currentNavDisplayIndex(entry);
    if (currentIndex < 0) return;
    await _scrollToReversedIndex(
      currentIndex,
      generation: generation,
    );
    if (!_isCurrentNavScroll(generation)) return;
    _highlightMessage(entry.messageId);
  }

  /// Immediate list movement used while scrubbing the minimap. The final drag
  /// release goes through [_scrollToNavEntry] for precise opening alignment.
  void _jumpToNavEntry(ChatNavEntry entry) {
    // Scrubbing cancels any in-flight smooth scroll. It must not restore live
    // follow until the drag actually ends.
    ++_navScrollGeneration;
    _cancelInFlightScrollAnimation();
    if (!_itemScrollController.isAttached) return;
    final currentIndex = _currentNavDisplayIndex(entry);
    if (currentIndex < 0 || currentIndex >= _controller.messages.length) {
      return;
    }
    _engageUserScrolledUp();
    _jumpToIndex(
      currentIndex,
      alignment: currentIndex == 0 ? 0.0 : 0.35,
    );
  }

  void _restoreBottomForNav() {
    final isStreaming = _controller.streamingMessageId != null ||
        _controller.groupStreamingMessageIds.isNotEmpty;
    if (isStreaming) _liveFollowStreaming = true;
    _clearScrolledUpState();
    // Same read-watermark side effects as the explicit "back to bottom" button.
    _controller.markMessagesAsReadIfAtBottom();
    unawaited(_refreshOtherSessionsUnread());
  }

  void _highlightMessage(String messageId) {
    _highlightTimer?.cancel();
    setState(() {
      _controller.highlightedMessageId = messageId;
    });
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() {
        _controller.highlightedMessageId = null;
      });
    });
  }

  /// Scroll to an exact reversed-list index, then correct the opening alignment
  /// for a bubble taller than the viewport.
  Future<void> _scrollToReversedIndex(
    int reversedIdx, {
    int? generation,
  }) async {
    final restoresBottom = reversedIdx == 0;
    // Keep the scrolled-up guard engaged until the navigation actually lands;
    // restoring bottom/read state only on success avoids marking history read
    // when every scroll attempt fails.
    _engageUserScrolledUp();
    final initialIndex = reversedIdx;
    final initialAlignment = restoresBottom ? 0.0 : 0.35;
    // Measure the chat Stack before any await; nested bubble scrollers can
    // overwrite _streamingScrollAnchor.lastMetrics with their own dimensions.
    final viewportHeight =
        _measureMessageViewportHeight() ?? MediaQuery.sizeOf(context).height;

    for (var attempt = 0; attempt < 5; attempt++) {
      if (!_isCurrentNavScroll(generation)) return;
      if (attempt > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 80));
        if (!_isCurrentNavScroll(generation)) return;
      }
      if (!_itemScrollController.isAttached) {
        await WidgetsBinding.instance.endOfFrame;
        continue;
      }
      _beginProgrammaticScroll();
      final moved = await _animateScrollTo(
        initialIndex,
        initialAlignment,
        const Duration(milliseconds: 260),
      );
      if (!moved) {
        // A transient scrollTo failure usually means the positioned list was
        // still swapping itemCount; retry after the deferred list refresh.
        await _waitForPendingListRefresh();
        if (!_isCurrentNavScroll(generation)) return;
        continue;
      }
      if (!_isCurrentNavScroll(generation)) return;

      // ItemPositionsListener publishes from a post-frame callback that can be
      // later than scrollTo's completion. Wait for the target position; if the
      // target never appears, the list itemCount was still stale and the whole
      // scroll is retried after a deferred content rebuild.
      final position = await _waitForItemPosition(
        reversedIdx,
        generation: generation,
      );
      if (!_isCurrentNavScroll(generation)) return;
      if (position == null) {
        await _waitForPendingListRefresh();
        if (!_isCurrentNavScroll(generation)) return;
        continue;
      }
      // Index 0 is the live bottom anchor: never scroll away from its tail to
      // chase the opening of a tall streaming bubble.
      if (!restoresBottom && position.itemTrailingEdge > 1.02) {
        final corrected = await _animateOpeningOffset(
          chatNavOpeningScrollDelta(position, viewportHeight),
          generation: generation,
        );
        if (!corrected && _isCurrentNavScroll(generation)) {
          await _waitForPendingListRefresh();
          if (!_isCurrentNavScroll(generation)) return;
          continue;
        }
      }
      if (restoresBottom && _isCurrentNavScroll(generation)) {
        _restoreBottomForNav();
      }
      return;
    }
  }

  Future<ItemPosition?> _waitForItemPosition(
    int index, {
    int? generation,
  }) async {
    for (var frame = 0; frame < 6; frame++) {
      if (!_isCurrentNavScroll(generation)) return null;
      WidgetsBinding.instance.ensureVisualUpdate();
      await WidgetsBinding.instance.endOfFrame;
      final position = _itemPositionFor(index);
      if (position != null) return position;
    }
    return _itemPositionFor(index);
  }

  /// Wait for the controller's deferred `contentListenable` rebuild, with a
  /// one-frame fallback when the notification already happened before this call.
  Future<void> _waitForPendingListRefresh() async {
    if (!mounted || _navControllerDisposed) return;
    final completer = Completer<void>();
    void onContent() {
      if (!completer.isCompleted) completer.complete();
    }

    _controller.contentListenable.addListener(onContent);
    WidgetsBinding.instance.ensureVisualUpdate();
    // The controller's refresh listener fires from a post-frame callback. If
    // it already fired before this call, one frame is enough to proceed; no
    // arbitrary 80ms timeout is needed.
    final frame = WidgetsBinding.instance.endOfFrame;
    try {
      await Future.any<void>(<Future<void>>[completer.future, frame]);
    } finally {
      // The frame fallback must not leave a pending Completer/listener behind.
      if (!completer.isCompleted) completer.complete();
      if (!_navControllerDisposed) {
        _controller.contentListenable.removeListener(onContent);
      }
    }
    if (!mounted || _navControllerDisposed) return;
    WidgetsBinding.instance.ensureVisualUpdate();
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<bool> _animateOpeningOffset(
    double offset, {
    int? generation,
  }) async {
    if (!_isCurrentNavScroll(generation)) return false;
    if (offset <= 1) return true;
    _navScrollAnimationInFlight = true;
    try {
      _beginProgrammaticScroll();
      await _scrollOffsetController.animateScroll(
        offset: offset,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
      return _isCurrentNavScroll(generation);
    } catch (_) {
      await WidgetsBinding.instance.endOfFrame;
      return false;
    } finally {
      _navScrollAnimationInFlight = false;
    }
  }

  Future<bool> _animateScrollTo(
    int index,
    double alignment,
    Duration duration,
  ) async {
    _navScrollAnimationInFlight = true;
    try {
      _currentAnchorIndex = index;
      await _itemScrollController.scrollTo(
        index: index,
        duration: duration,
        curve: Curves.easeOut,
        alignment: alignment,
      );
      return true;
    } catch (_) {
      await WidgetsBinding.instance.endOfFrame;
      return false;
    } finally {
      _navScrollAnimationInFlight = false;
    }
  }

  ItemPosition? _itemPositionFor(int index) {
    for (final position in _itemPositionsListener.itemPositions.value) {
      if (position.index == index) return position;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Emoji
  // ---------------------------------------------------------------------------

  void _toggleEmojiPicker() {
    if (_showEmojiPicker) {
      setState(() {
        _showEmojiPicker = false;
      });
      _textFieldFocusNode.requestFocus();
    } else {
      _textFieldFocusNode.unfocus();
      setState(() {
        _showEmojiPicker = true;
        _showAttachmentPanel = false;
      });
    }
  }

  /// WeChat-style "＋" panel toggle (mobile). Opening it closes the emoji
  /// picker and dismisses the keyboard so the grid has room; closing returns
  /// focus to the composer.
  void _toggleAttachmentPanel() {
    if (_showAttachmentPanel) {
      setState(() {
        _showAttachmentPanel = false;
      });
      _textFieldFocusNode.requestFocus();
    } else {
      _textFieldFocusNode.unfocus();
      setState(() {
        _showAttachmentPanel = true;
        _showEmojiPicker = false;
      });
    }
  }

  void _onEmojiSelected(Category? category, Emoji emoji) {
    final text = _messageController.text;
    final selection = _messageController.selection;
    final cursorPos = selection.baseOffset;
    if (cursorPos < 0) {
      _messageController.text = text + emoji.emoji;
      _messageController.selection =
          TextSelection.collapsed(offset: _messageController.text.length);
    } else {
      final newText = text.substring(0, cursorPos) +
          emoji.emoji +
          text.substring(cursorPos);
      _messageController.text = newText;
      _messageController.selection =
          TextSelection.collapsed(offset: cursorPos + emoji.emoji.length);
    }
  }

  void _onBackspacePressed() {
    final text = _messageController.text;
    final selection = _messageController.selection;
    final cursorPos = selection.baseOffset;
    if (cursorPos > 0 && text.isNotEmpty) {
      final newText =
          text.substring(0, cursorPos - 1) + text.substring(cursorPos);
      _messageController.text = newText;
      _messageController.selection =
          TextSelection.collapsed(offset: cursorPos - 1);
    }
  }

  // ---------------------------------------------------------------------------
  // Clipboard paste (desktop)
  // ---------------------------------------------------------------------------

  bool _handleHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (!_textFieldFocusNode.hasFocus) return false;
    // Paste is handled via PasteTextIntent in ChatInputArea (Actions widget).
    // Do not handle it here to avoid double invocation.
    return false;
  }

  Future<bool> _handleDesktopPaste() async {
    try {
      // First, check for files (e.g. from Finder copy).
      // Files take priority because Finder also puts a thumbnail image on the
      // clipboard alongside the file path, which would cause the image branch
      // to fire incorrectly if we checked images first.
      final pastedFiles = await Pasteboard.files();
      if (pastedFiles.isNotEmpty) {
        for (final filePath in pastedFiles) {
          final file = File(filePath);
          if (await file.exists()) {
            await _addPendingAttachment(file, isFromClipboard: false);
          }
        }
        return true;
      }
      // No files — try image bytes (e.g. screenshot or copy image from browser)
      final imageBytes = await Pasteboard.image;
      if (imageBytes != null && imageBytes.isNotEmpty) {
        final tempDir = await getTemporaryDirectory();
        final tempFile = File(
            '${tempDir.path}/paste_${DateTime.now().millisecondsSinceEpoch}.png');
        await tempFile.writeAsBytes(imageBytes);
        await _addPendingAttachment(tempFile, isFromClipboard: true);
        return true;
      }
    } catch (e) {
      LoggerService()
          .error('Error handling clipboard paste', tag: 'ChatScreen', error: e);
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // Attachments
  // ---------------------------------------------------------------------------

  Future<void> _addPendingAttachment(File file,
      {bool isFromClipboard = false}) async {
    if (_pendingQueue.isFull) {
      if (mounted) {
        showTopToast(
          context,
          AppLocalizations.of(context)
              .chat_maxAttachments(_pendingQueue.maxItems),
          icon: Icons.attachment,
          color: Colors.orange,
        );
      }
      return;
    }
    try {
      final added = await _pendingQueue.addFromFile(
        file,
        isFromClipboard: isFromClipboard,
      );
      if (added && mounted) {
        setState(() {});
      }
    } catch (e) {
      LoggerService()
          .error('Error staging attachment', tag: 'ChatScreen', error: e);
    }
  }

  void _removePendingAttachment(PendingAttachment att) {
    setState(() {
      _pendingQueue.remove(att);
    });
  }

  /// WeChat-style mobile attachment panel: a grid of icon actions sharing the
  /// same bottom slot as the emoji picker. Items: 表情 / 相册 / 相机 / 文件 /
  /// 储物袋 / 文件.
  Widget _buildAttachmentPanel() {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final labelColor = colorScheme.onSurfaceVariant;

    // Close the panel before launching any system picker / navigation.
    void closePanel() => setState(() => _showAttachmentPanel = false);

    final actions = <Widget>[
      _buildAttachmentAction(
        icon: Icons.emoji_emotions_outlined,
        iconColor: Colors.orange.shade600,
        label: l10n.chat_emoji,
        labelColor: labelColor,
        onTap: () {
          closePanel();
          _toggleEmojiPicker();
        },
      ),
      _buildAttachmentAction(
        icon: Icons.photo_library_outlined,
        iconColor: Colors.green.shade600,
        label: l10n.chat_photoLibrary,
        labelColor: labelColor,
        onTap: () {
          closePanel();
          _pickAndStageImage();
        },
      ),
      _buildAttachmentAction(
        icon: Icons.photo_camera_outlined,
        iconColor: Colors.blue.shade600,
        label: l10n.chat_camera,
        labelColor: labelColor,
        onTap: () {
          closePanel();
          _pickAndStageCamera();
        },
      ),
      _buildAttachmentAction(
        icon: Icons.insert_drive_file_outlined,
        iconColor: Colors.purple.shade400,
        label: l10n.chat_file,
        labelColor: labelColor,
        onTap: () {
          closePanel();
          _pickAndStageFile();
        },
      ),
      _buildAttachmentAction(
        icon: Icons.inventory_2_outlined,
        iconColor: Colors.teal.shade600,
        label: l10n.chat_storageBag,
        labelColor: labelColor,
        onTap: () {
          closePanel();
          _pickFromStorageBag();
        },
      ),
    ];

    return Container(
      height: 250,
      color: colorScheme.surfaceContainerLow,
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
      child: GridView.count(
        key: const Key('chat_attachment_panel'),
        crossAxisCount: 4,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        physics: const NeverScrollableScrollPhysics(),
        childAspectRatio: 0.9,
        children: actions,
      ),
    );
  }

  Widget _buildAttachmentAction({
    required IconData icon,
    required Color iconColor,
    required String label,
    required Color labelColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Icon(icon, size: 28, color: iconColor),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: labelColor,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickAndStageCamera() async {
    if (widget.agentId != null && !_agentSupportsImage) {
      if (mounted) {
        showTopToast(
          context,
          AppLocalizations.of(context).chat_modalityNotSupported_image,
          icon: Icons.image_not_supported_outlined,
          color: Colors.orange,
        );
      }
      return;
    }
    try {
      final image = await _controller.attachmentService
          .pickImage(source: ImageSource.camera);
      if (image == null) return;
      await _addPendingAttachment(image);
    } catch (e) {
      LoggerService()
          .error('_pickAndStageCamera error', tag: 'ChatScreen', error: e);
      if (mounted) {
        showTopToast(
          context,
          AppLocalizations.of(context).chat_attachImageFailed,
          icon: Icons.error_outline,
          color: Colors.red.shade400,
        );
      }
    }
  }

  /// 输入框里选中一条指令：普通指令挂胶囊；`send_on_select=true` 才点选即发。
  /// 两种情况都不覆盖已有草稿 / 附件 / 引用回复。
  void _onInstructionPicked(InstructionSet item) {
    final pill = _attachedFromInstruction(item);
    if (item.shouldSendOnSelect && pill.missingVariables.isEmpty) {
      _sendInstructionImmediately(pill);
    } else {
      _attachInstruction(item, pill: pill);
    }
  }

  AttachedInstruction _attachedFromInstruction(InstructionSet item) =>
      AttachedInstruction(
        id: item.id,
        name: item.name,
        contentSnapshot: item.content,
        revision: item.current,
        builtinId: item.builtinId,
        sendOnSelect: item.shouldSendOnSelect,
        variables: InstructionVariable.initialValues(item.content),
      );

  void _attachInstruction(
    InstructionSet item, {
    AttachedInstruction? pill,
  }) {
    final key = _composerDraftKey();
    if (key == null) return;
    final attached = pill ?? _attachedFromInstruction(item);
    getIt<ComposerDraftService>().attachInstruction(
      key,
      attached,
      agentId: widget.agentId,
      groupFamilyId: _composerGroupFamilyId(),
    );
    if (mounted) setState(() => _attachedInstruction = attached);
  }

  void _removeAttachedInstruction() {
    final key = _composerDraftKey();
    if (key == null) return;
    getIt<ComposerDraftService>().removeAttachedInstruction(
      key,
      agentId: widget.agentId,
      groupFamilyId: _composerGroupFamilyId(),
    );
    if (mounted) setState(() => _attachedInstruction = null);
  }

  void _updateAttachedInstructionVariables(Map<String, String> variables) {
    final key = _composerDraftKey();
    if (key == null) return;
    final service = getIt<ComposerDraftService>();
    service.updateInstructionVariables(
      key,
      variables,
      agentId: widget.agentId,
      groupFamilyId: _composerGroupFamilyId(),
    );
    if (mounted) {
      setState(() => _attachedInstruction = service.attachedInstruction(key));
    }
  }

  void _sendInstructionImmediately(AttachedInstruction pill) {
    final content = InstructionSetService.runPromptForContent(
      pill.renderContent(),
      isBuiltin: pill.isDistill,
    );
    _controller.sendMessage(
      content: content,
      instructionName: pill.toMessageMetadata(
        userNote: '',
        deliveredContent: pill.legacy ? '' : content,
      ),
      pendingAttachments: <PendingAttachment>[],
      clearMessageController: () {},
      mentions: const [],
      preserveReplyState: true,
    );
  }

  String _instructionSendContent(AttachedInstruction pill, String note) {
    if (pill.legacy || pill.contentSnapshot.trim().isEmpty) return note;
    final prompt = InstructionSetService.runPromptForContent(
      pill.renderContent(),
      isBuiltin: pill.isDistill,
    );
    return note.isEmpty ? prompt : '$prompt\n\n补充说明：\n$note';
  }

  /// legacy 胶囊也写结构化 metadata：`id` / `content_snapshot` 可以为空，
  /// `user_note` 保留用户补充说明；气泡会把 message.content 一起渲染出来。
  Object? _instructionSendMetadata(
    AttachedInstruction? pill,
    String note,
    String deliveredContent,
  ) {
    if (pill == null) return null;
    return pill.toMessageMetadata(
      userNote: note,
      deliveredContent: pill.legacy ? '' : deliveredContent,
    );
  }

  /// 顶部菜单：触发内置沉淀指令（保留 tombstone 解耦后的稳定 ID 路由）。
  Future<void> _triggerDistillInstruction() async {
    try {
      final items = await InstructionSetService.instance.list();
      if (!mounted) return;
      InstructionSet? builtin;
      for (final item in items) {
        if (item.isDistill) {
          builtin = item;
          break;
        }
      }
      if (builtin == null) {
        showTopToast(
          context,
          AppLocalizations.of(context).chat_instructionLoadFailed,
          icon: Icons.error_outline,
          color: Colors.red.shade400,
        );
        return;
      }
      final full = await InstructionSetService.instance.getById(builtin.id);
      if (!mounted) return;
      final picked = full ?? builtin;
      if (picked.content.trim().isEmpty) {
        showTopToast(
          context,
          picked.cached
              ? AppLocalizations.of(context).chat_instructionBodyNotCached
              : AppLocalizations.of(context).chat_instructionLoadFailed,
          icon: Icons.error_outline,
          color: Colors.red.shade400,
        );
        return;
      }
      _onInstructionPicked(picked);
    } catch (_) {
      if (!mounted) return;
      showTopToast(
        context,
        AppLocalizations.of(context).chat_instructionLoadFailed,
        icon: Icons.error_outline,
        color: Colors.red.shade400,
      );
    }
  }

  /// 消息长按：直接把这条长消息带进新建指令页，省一次大模型往返。
  Future<void> _openDistillEditor(String content) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return;
    final firstLine = trimmed.split('\n').first.trim();
    final name = firstLine.isEmpty
        ? AppLocalizations.of(context).instructionSet_create
        : (firstLine.length > 40 ? firstLine.substring(0, 40) : firstLine);
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => InstructionSetEditorScreen(
          initialName: name,
          initialContent: trimmed,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openInstructionSet({bool startCreating = false}) async {
    final c = _controller;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => InstructionSetScreen(
          // 携带当前聊天上下文：从聊天内执行指令时，预填当前会话并使用
          // 当前聊天的 agent / 群会话，而不是跳转到指令所属 agent。
          channelId: c.currentChannelId,
          agentId: c.isGroupMode ? null : widget.agentId,
          groupFamilyId: c.isGroupMode ? (c.groupChannel?.groupFamilyId) : null,
          startCreating: startCreating,
        ),
      ),
    );
    // 指令可能预填到了当前会话的草稿，返回后刷新输入框。
    if (mounted) {
      _restoreComposerDraft();
      setState(() {});
    }
  }

  Future<void> _pickFromStorageBag() async {
    final remaining = _pendingQueue.maxItems - _pendingQueue.length;
    if (remaining <= 0) {
      if (mounted) {
        showTopToast(
          context,
          AppLocalizations.of(context)
              .chat_maxAttachments(_pendingQueue.maxItems),
          icon: Icons.attachment,
          color: Colors.orange,
        );
      }
      return;
    }
    try {
      final refs = await Navigator.push<List<StoreAttachmentRef>>(
        context,
        MaterialPageRoute(
          builder: (_) => StorageFilePickerScreen(maxSelection: remaining),
        ),
      );
      if (refs == null || refs.isEmpty) return;
      for (final ref in refs) {
        if (_pendingQueue.isFull) break;
        final added = await _pendingQueue.addFromStoreRef(ref);
        if (added && mounted) {
          setState(() {});
        }
      }
    } catch (e) {
      LoggerService()
          .error('_pickFromStorageBag error', tag: 'ChatScreen', error: e);
      if (mounted) {
        showTopToast(
          context,
          AppLocalizations.of(context).chat_attachFileFailed,
          icon: Icons.error_outline,
          color: Colors.red.shade400,
        );
      }
    }
  }

  Future<void> _pickAndStageFile() async {
    LoggerService().debug('_pickAndStageFile called', tag: 'ChatScreen');
    if (_pendingQueue.isFull) {
      if (mounted) {
        showTopToast(
          context,
          AppLocalizations.of(context)
              .chat_maxAttachments(_pendingQueue.maxItems),
          icon: Icons.attachment,
          color: Colors.orange,
        );
      }
      return;
    }
    try {
      final files = await _controller.attachmentService.pickFiles();
      LoggerService()
          .debug('pickFiles returned: ${files.length}', tag: 'ChatScreen');
      if (!mounted || files.isEmpty) return;
      var overflow = false;
      var addedCount = 0;
      var failed = false;
      for (final file in files) {
        if (!mounted) return;
        if (_pendingQueue.isFull) {
          overflow = true;
          break;
        }
        final before = _pendingQueue.length;
        await _addPendingAttachment(file);
        if (!mounted) return;
        if (_pendingQueue.length > before) {
          addedCount++;
        } else if (_pendingQueue.isFull) {
          // 队列在加入过程中被塞满时，_addPendingAttachment 已经提示过上限。
          break;
        } else {
          failed = true;
        }
      }
      if (!mounted) return;
      if (overflow) {
        showTopToast(
          context,
          AppLocalizations.of(context)
              .chat_maxAttachments(_pendingQueue.maxItems),
          icon: Icons.attachment,
          color: Colors.orange,
        );
      } else if (failed) {
        showTopToast(
          context,
          addedCount == 0
              ? AppLocalizations.of(context).chat_attachFileFailed
              : AppLocalizations.of(context).chat_attachFilesPartialFailed,
          icon: Icons.error_outline,
          color: Colors.red.shade400,
        );
      }
    } catch (e) {
      LoggerService()
          .error('_pickAndStageFile error', tag: 'ChatScreen', error: e);
      if (mounted) {
        showTopToast(
          context,
          AppLocalizations.of(context).chat_attachFileFailed,
          icon: Icons.error_outline,
          color: Colors.red.shade400,
        );
      }
    }
  }

  Future<void> _pickAndStageImage() async {
    if (widget.agentId != null && !_agentSupportsImage) {
      if (mounted) {
        showTopToast(
          context,
          AppLocalizations.of(context).chat_modalityNotSupported_image,
          icon: Icons.image_not_supported_outlined,
          color: Colors.orange,
        );
      }
      return;
    }
    try {
      final image = await _controller.attachmentService.pickImage();
      if (image == null) return;
      await _addPendingAttachment(image);
    } catch (e) {
      LoggerService()
          .error('_pickAndStageImage error', tag: 'ChatScreen', error: e);
      if (mounted) {
        showTopToast(
          context,
          AppLocalizations.of(context).chat_attachImageFailed,
          icon: Icons.error_outline,
          color: Colors.red.shade400,
        );
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Voice recording
  // ---------------------------------------------------------------------------

  Future<void> _sendVoiceMessage() async {
    if (widget.agentId != null && !_agentSupportsAudio) {
      showTopToast(
        context,
        AppLocalizations.of(context).chat_modalityNotSupported_audio,
        icon: Icons.mic_off,
        color: Colors.orange,
      );
      return;
    }

    final result = await _audioRecordingService.stopRecording();
    if (result == null) return;

    if (result.durationMs < 1000) {
      showTopToast(
        context,
        AppLocalizations.of(context).chat_voiceTooShort,
        icon: Icons.mic_off,
        color: Colors.orange,
      );
      try {
        await File(result.filePath).delete();
      } catch (_) {}
      return;
    }

    final userId = _controller.getUserId();
    final userName = _controller.getUserName();

    final message = await _controller.attachmentService.saveVoiceMessage(
      filePath: result.filePath,
      durationMs: result.durationMs,
      waveform: result.waveform,
      channelId: _controller.currentChannelId ?? '',
      userId: userId,
      userName: userName,
      agentId: widget.agentId ?? '',
      channelType: _controller.isGroupMode ? 'group' : null,
      parentGroupId: _controller.isGroupMode
          ? (_controller.groupChannel?.groupFamilyId ??
              _controller.currentChannelId)
          : null,
    );

    if (message != null) {
      _controller.addLocalMessage(message);
      _scrollToBottom(force: true);
      _controller.sendAttachmentToAgent(message);
    }
  }

  // ---------------------------------------------------------------------------
  // Send message
  // ---------------------------------------------------------------------------

  void _sendMessage() {
    final note = _messageController.text.trim();
    final mentions = _chatInputKey.currentState?.currentMentions ?? const [];
    final draftKey = _composerDraftKey() ?? '';
    final draftService = getIt<ComposerDraftService>();
    final pill = draftService.attachedInstruction(draftKey);
    if (pill != null && pill.missingVariables.isNotEmpty) {
      showTopToast(
        context,
        AppLocalizations.of(context).chat_instructionVariablesRequired,
        icon: Icons.error_outline,
        color: Colors.orange,
      );
      return;
    }
    // 结构化 metadata 保存本次实际投递的全文（含前缀与补充说明）；
    // 兼容读仍支持旧 String 标题，但新发送一律写结构化对象。
    final content = pill == null ? note : _instructionSendContent(pill, note);
    _controller.sendMessage(
      content: content,
      instructionName: _instructionSendMetadata(pill, note, content),
      pendingAttachments: _pendingAttachments,
      clearMessageController: () {
        _messageController.clear();
        _clearComposerDraft();
        setState(() {
          _attachedInstruction = null;
          _pendingQueue.clear();
        });
      },
      replyToId: _controller.replyingToMessage?.id,
      replyQuoteText: _controller.replyQuoteText,
      mentions: mentions,
    );
  }

  // ---------------------------------------------------------------------------
  // Navigation
  // ---------------------------------------------------------------------------

  Future<void> _navigateToAgentDetail() async {
    if (widget.agentId == null) return;
    await _navigateToAgentDetailById(widget.agentId!);
  }

  /// 直接打开编辑页，不用先经过详情页
  Future<void> _navigateToAgentDetailForEdit(
      {AgentEditSection? section}) async {
    if (widget.agentId == null) return;
    final remoteAgent = await _controller.localDatabaseService
        .getRemoteAgentById(widget.agentId!);
    if (remoteAgent != null && mounted) {
      final result = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => AgentEditScreen(
            agent: remoteAgent,
            initialSection: section,
          ),
        ),
      );
      if (result == 'deleted' && mounted) {
        if (widget.embedded) {
          widget.onClose?.call();
        } else {
          Navigator.pop(context);
        }
      } else if (mounted) {
        final updated = await _controller.localDatabaseService
            .getRemoteAgentById(widget.agentId!);
        if (updated != null) {
          _controller.updateAgentInfo(updated.name, updated.avatar);
        }
        _checkAgentAudioSupport();
        _checkAgentImageSupport();
      }
    }
  }

  Future<void> _navigateToAgentDetailById(String agentId) async {
    final remoteAgent =
        await _controller.localDatabaseService.getRemoteAgentById(agentId);
    if (remoteAgent != null && mounted) {
      final result = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => AgentDetailScreen(agent: remoteAgent),
        ),
      );
      if (result == 'deleted' && mounted) {
        if (_controller.isGroupMode) {
          await _controller.refreshGroupMembers();
        } else {
          if (widget.embedded) {
            widget.onClose?.call();
          } else {
            Navigator.pop(context);
          }
        }
      } else if (mounted) {
        final updated =
            await _controller.localDatabaseService.getRemoteAgentById(agentId);
        if (updated != null) {
          _controller.updateAgentInfo(updated.name, updated.avatar);
        }
        if (agentId == widget.agentId) {
          _checkAgentAudioSupport();
          _checkAgentImageSupport();
        }
      }
    }
  }

  Future<void> _navigateToGroupDetail() async {
    final channel = _controller.groupChannel;
    if (channel == null) return;
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => GroupDetailScreen(channel: channel),
      ),
    );
    if (result == true && mounted) {
      // Group was deleted
      if (widget.embedded) {
        widget.onClose?.call();
      } else {
        Navigator.pop(context);
      }
    }
  }

  Future<void> _navigateToStorageSpace() async {
    await _closeDrawerAndWait();
    if (!mounted) return;
    final c = _controller;
    if (c.isGroupMode) {
      final channel = c.groupChannel;
      if (channel == null) return;
      if (!mounted) return;
      await openChatStorageSpace(
        context,
        group: true,
        channelId: c.currentChannelId ?? channel.id,
        title: channel.name,
      );
      return;
    }

    final agentId = widget.agentId;
    if (agentId == null) return;
    final stored = await c.localDatabaseService.getRemoteAgentById(agentId);
    if (!mounted) return;
    final hostShe = stored != null && relaysHostSheTurn(stored);
    final identity = resolveChatStorageIdentity(
      agentId: stored?.id ?? agentId,
      channelId: c.currentChannelId ?? '',
      hostTurn: stored == null || stored.isLocal || hostShe,
      hostShe: hostShe,
      remoteAgentId: stored?.remoteAgentId,
      hostSheAgentId: stored == null ? null : hostSheTurnAgentId(stored),
    );
    await openChatStorageSpace(
      context,
      group: false,
      agentId: identity.agentId,
      channelId: identity.channelId,
      title: c.agentName,
    );
  }

  // ---------------------------------------------------------------------------
  // Session list
  // ---------------------------------------------------------------------------

  // ── 桌面端固定面板（pin）：会话菜单固定为右侧停靠面板 ──
  // 面板内容与抽屉共用（见 _buildSessionPanelContent），状态持久化，
  // 宽度可拖拽（复刻主页左栏分割线交互，见 _buildPinnedPanelDivider）。

  Future<void> _restorePinnedPanelState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _panelPinned = prefs.getBool(_prefsKeyPanelPinned) ?? false;
        _pinnedPanelWidth = (prefs.getDouble(_prefsKeyPanelWidth) ?? 360)
            .clamp(_minPinnedPanelWidth, _maxPinnedPanelWidth);
      });
      if (_panelPinned) {
        // 启动即固定：窗口保证能容纳「最小聊天区 + 面板」，最小宽度同步
        // 抬高，避免启动后聊天区被面板挤压（非桌面布局 / 插件不可用时
        // 内部短路）。
        await DesktopWindowAutoSize.ensurePanelSpace(_pinnedPanelTotalWidth);
        await _refreshPinnedPanelSessions();
      }
    } catch (_) {
      // 测试环境无 shared_preferences 插件：保持默认（不固定）即可。
    }
  }

  Future<void> _setPanelPinned(bool pinned) async {
    setState(() => _panelPinned = pinned);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsKeyPanelPinned, pinned);
  }

  /// 抽屉 header 钉住按钮 → 关抽屉后固定为停靠面板。
  ///
  /// 必须先等抽屉彻底销毁再固定：固定会立刻重建页面布局（本页 Scaffold
  /// 外多出面板子树），而抽屉路由仍持有本页的共享动画控制器，退场未完成
  /// 就拆页会让路由冻结在屏幕上（见 [_closeDrawerAndWait]）。
  Future<void> _pinPanelFromDrawer() async {
    await _closeDrawerAndWait();
    if (!mounted) return;
    await _setPanelPinned(true);
    // 窗口拉宽以容纳面板，聊天区保持原宽度（非桌面布局 / 插件不可用时
    // 内部短路，面板照旧内嵌挤压聊天区）。
    await DesktopWindowAutoSize.growForPanel(_pinnedPanelTotalWidth);
    await _refreshPinnedPanelSessions();
  }

  Future<void> _unpinPanel() async {
    await _setPanelPinned(false);
    await DesktopWindowAutoSize.shrinkForPanel(_pinnedPanelTotalWidth);
  }

  /// 当前会话集合的装载键：dm 用 agentId，群聊用 groupFamilyId。
  String? get _pinnedPanelKey {
    final c = _controller;
    return c.isGroupMode
        ? 'group:${c.groupChannel?.groupFamilyId ?? c.currentChannelId}'
        : (widget.agentId != null ? 'dm:${widget.agentId}' : null);
  }

  /// 重新拉取停靠面板的会话列表（键或同频道消息数变化时才整表重查）。
  Future<void> _refreshPinnedPanelSessions({bool force = false}) async {
    final key = _pinnedPanelKey;
    if (key == null) return;
    final count = _controller.messages.length;
    final channelId = _controller.currentChannelId;
    final keyChanged = key != _pinnedPanelDataKey;
    final countChanged = count != _pinnedPanelDataCount;
    final channelChanged = channelId != _pinnedPanelSeenChannelId;
    if (!force && !keyChanged && !countChanged && !channelChanged) {
      return;
    }
    // 同一面板里换频道：成员列表通常不变（空会话被删时才会少一行）。
    // 不先把面板打成加载态，也不 bump 全量预览 tick。
    final switchOnly = !force && !keyChanged && channelChanged;
    _pinnedPanelDataKey = key;
    _pinnedPanelDataCount = count;
    _pinnedPanelSeenChannelId = channelId;
    final c = _controller;
    final parentGroupId = c.groupChannel?.groupFamilyId;
    if (c.isGroupMode && parentGroupId == null) return;
    if (!c.isGroupMode && widget.agentId == null) return;
    // 已有列表时不先切到加载态，避免换频道或新消息时整表闪一下。
    if (!switchOnly && _pinnedPanelSessions.isEmpty) {
      setState(() => _pinnedPanelLoading = true);
    }
    try {
      final sessions = c.isGroupMode
          ? await c.chatService.getGroupSessions(parentGroupId: parentGroupId!)
          : await c.chatService.getAgentSessions(agentId: widget.agentId!);
      if (!mounted) return;
      final sorted = await _sortSessionsByLatestMessage(
        sessions,
        hostOrder: !c.isGroupMode && await _peerAgentHostOrdersSessions(),
      );
      if (!mounted) return;
      final sameIds = _sameSessionIds(_pinnedPanelSessions, sorted);
      // 同频道新消息只让当前行预览过期。换频道时离开/进入的两行由列表
      // didUpdateWidget 处理，这里不再整表 bump。
      final currentPreviewDirty = countChanged && !channelChanged;
      if (currentPreviewDirty && channelId != null) {
        _drawerPreviewCache[channelId]?.stale = true;
      }
      if (!sameIds || _pinnedPanelLoading || currentPreviewDirty) {
        setState(() {
          _pinnedPanelSessions = sorted;
          _pinnedPanelLoading = false;
        });
      }
      if (force || keyChanged) {
        _pinnedPanelRefreshTick.value++;
      }
    } catch (_) {
      if (mounted) setState(() => _pinnedPanelLoading = false);
    }
  }

  /// 停靠面板主体：复用抽屉同一份面板内容，外包 [ChatPanelScope]
  /// （条目点击保留面板）与 ValueListenableBuilder（只跟随结构 tick，
  /// 流式 chunk 不再重建面板；会话切换 / 消息数变化时刷新高亮与列表）。
  Widget _buildPinnedPanel(AppLocalizations l10n) {
    return ChatPanelScope(
      popRouteIfAny: () {},
      // 面板不关，删掉的会话行不会自己消失：显式重查一次列表。
      onSessionDeleted: () =>
          unawaited(_refreshPinnedPanelSessions(force: true)),
      child: ValueListenableBuilder<int>(
        valueListenable: _pinnedPanelStructTick,
        builder: (context, _, __) {
          // 结构变化后懒重拉：键（切换会话/群）或消息数（新消息
          // 未读角标）变了才查库，纯 setState（滚动、输入）不触发。
          // deferToNextFrame：重拉内部有 setState，不能在 build 期间同步
          // 调用（否则 "setState() called during build"）。
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_refreshPinnedPanelSessions());
          });
          return _pinnedPanelLoading && _pinnedPanelSessions.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _buildSessionPanelContent(
                  sessions: _pinnedPanelSessions,
                  l10n: l10n,
                  refreshTick: _pinnedPanelRefreshTick,
                  selectionModeRequest: _pinnedPanelSelectionModeRequest,
                  selectionMode: _pinnedPanelSelectionMode,
                  pinned: true,
                  onPinToggle: _unpinPanel,
                  onClose: _unpinPanel,
                );
        },
      ),
    );
  }

  /// 停靠面板左缘的可拖拽分割线：交互与主页左栏分割线一致
  /// （desktop_home_screen），宽度 clamp 后持久化。
  Widget _buildPinnedPanelDivider() {
    return GestureDetector(
      onHorizontalDragUpdate: (details) {
        setState(() {
          final old = _pinnedPanelWidth;
          _pinnedPanelWidth = (_pinnedPanelWidth - details.delta.dx)
              .clamp(_minPinnedPanelWidth, _maxPinnedPanelWidth);
          if (_pinnedPanelWidth != old) {
            // 窗口随面板宽度同步增减（聊天区宽度保持不变），并把最小宽度
            // 同步为 800 + 面板宽。
            unawaited(DesktopWindowAutoSize.adjustWidthForPanel(
                old - _pinnedPanelWidth, _pinnedPanelTotalWidth));
          }
        });
      },
      onHorizontalDragEnd: (_) async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setDouble(_prefsKeyPanelWidth, _pinnedPanelWidth);
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        child: Container(
          width: 1,
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
        ),
      ),
    );
  }

  // ── 抽屉打开手势（触屏左滑，跟手模式）──
  // 打开手势与抽屉内右滑关闭手势共用同一个 RightDrawerHandle：手势被识别
  // 接受的那一帧就建好 handle 并推路由（见 [_openSessionDrawer]），中途没有
  // 「等会话数据」的空窗。
  //
  // 但 push 会立刻取消在途指针（`NavigatorState._cancelActivePointers`），
  // 所以 start 之后通常直接收到 end（velocity=0、位移=接受帧），中间的
  // update 只在「识别器已接受但 push 尚未发生」的极窄窗口里可能到达。

  void _onOpenGestureStart(double openDx) {
    // 唯一读取点：_openSessionDrawer 用它在 push 前算初始进度。
    _drawerGestureOpenDx = openDx;
    _startOpenDrawer(gestureDx: openDx);
  }

  void _onOpenGestureUpdate(double openDx) {
    final handle = _drawerHandle;
    if (handle != null) {
      handle.setProgress(openDx / handle.width);
    }
  }

  void _onOpenGestureEnd(double velocityDx, double openDx) {
    // handle 在手势被接受那一帧就已建好并随路由 attach（见
    // [_openSessionDrawer]）：抬手（含 push 触发的 PointerCancel）必定落在
    // 其之后，直接收尾即可。
    _drawerHandle?.settle(velocityDx: velocityDx, openDx: openDx);
  }

  Future<void> _startOpenDrawer({required double gestureDx}) async {
    if (_controller.isGroupMode) {
      await _showGroupSessionList(gestureDx: gestureDx);
    } else {
      await _showSessionList(gestureDx: gestureDx);
    }
  }

  /// 查看指定会话的 Trace。桌面端走 [widget.onShowTraces] 面板切换，
  /// 其余平台直接推 [ChannelTraceScreen] 路由。
  void _showSessionTraces(String channelId, String channelName) {
    if (widget.onShowTraces != null) {
      widget.onShowTraces!(channelId);
      return;
    }
    Navigator.of(context, rootNavigator: widget.embedded).push(
      MaterialPageRoute(
        builder: (_) => ChannelTraceScreen(
          channelId: channelId,
          channelName: channelName,
        ),
      ),
    );
  }

  Future<void> _showGroupTasks() async {
    await _closeDrawerAndWait();
    if (!mounted) return;
    final channelId = _controller.currentChannelId;
    if (channelId == null) return;
    final l10n = AppLocalizations.of(context);
    final c = _controller;
    final channelName = c.groupChannel?.name ??
        (SheService.isSheIdentity(c.agentId)
            ? SheService.resolveDisplayName(c.agentName, l10n.she_name)
            : (c.agentName ?? ''));
    final groupId = c.groupChannel?.groupFamilyId ?? channelId;
    if (widget.onShowGroupTasks != null) {
      widget.onShowGroupTasks!(channelId, channelName, groupId);
      return;
    }
    Navigator.of(context, rootNavigator: widget.embedded).push(
      MaterialPageRoute(
        builder: (_) => GroupTaskListScreen(
          groupId: groupId,
          channelId: channelId,
          channelName: channelName,
        ),
      ),
    );
  }

  /// 抽屉底部「将当前讨论转为玉简」：最近 ~12 条消息只作背景资料，附件
  /// 与来源会话原样带进快速发起弹层。不新建看板、不额外请求主机。
  void _convertCurrentDiscussionToJadeSlip() {
    final all = _controller.messages;
    final recent = all.length > 12 ? all.sublist(all.length - 12) : all;
    final contextMessages = <String>[
      for (final m in recent)
        if (m.content.trim().isNotEmpty)
          '${m.from.name.trim().isEmpty ? m.from.id : m.from.name.trim()}：${m.content.trim()}',
    ];
    final attachmentUris = <String>{
      for (final m in recent)
        ...jadeSlipAttachmentUrisFromMetadata(m.metadata),
    }.toList();
    var rawText = '';
    for (final m in recent.reversed) {
      if (m.from.isUser && m.content.trim().isNotEmpty) {
        rawText = m.content.trim();
        break;
      }
    }
    if (rawText.isEmpty && contextMessages.isNotEmpty) {
      rawText = contextMessages.last;
    }
    unawaited(showJadeSlipQuickCreate(
      context,
      seed: JadeSlipQuickCreateSeed(
        rawText: rawText,
        contextMessages: contextMessages,
        attachmentUris: attachmentUris,
        sourceChannelId:
            _controller.currentChannelId ?? widget.channelId ?? '',
      ),
    ));
  }

  /// 只读来源「分叉到私聊」成功：主机名单由 AgentSessionFolders 对齐，这里把
  /// 本机平铺名单也重拉一次，切回「私聊」胶囊就能看到刚分叉出来的会话。
  Future<void> _refreshDrawerSessionsAfterFork() async {
    if (_showPinnedPanel) {
      await _refreshPinnedPanelSessions(force: true);
      return;
    }
    final reload = _drawerReloadSessions;
    final notifier = _drawerSessionsNotifier;
    if (!_drawerSessionsLive || reload == null || notifier == null) return;
    final generation = ++_drawerLoadGeneration;
    try {
      final loaded = await reload();
      if (!mounted ||
          !_drawerSessionsLive ||
          generation != _drawerLoadGeneration) {
        return;
      }
      _drawerSessionsCache = loaded;
      _drawerSessionsCacheKey = _pinnedPanelKey;
      // 结构没变就只换缓存引用，别把搜索框焦点和列表 element 一起重建。
      if (!_sameSessionIds(notifier.value, loaded)) {
        notifier.value = loaded;
      }
    } catch (_) {
      // 重拉失败不打断分叉成功提示；下次打开抽屉会重新查。
    }
  }

  /// 构造会话菜单面板内容（抽屉与固定面板共用）。
  ///
  /// [sessions] 由调用方装载（抽屉先给缓存、再由 [_openSessionDrawer] 拉到的
  /// 结果原地替换；固定面板由 [_refreshPinnedPanelSessions] 维护）。
  /// [refreshTick] / [selectionModeRequest] 在抽屉形态随路由关闭 dispose，
  /// 固定面板则用页面级 notifier。
  Widget _buildSessionPanelContent({
    required List<Channel> sessions,
    required AppLocalizations l10n,
    required ValueNotifier<int> refreshTick,
    required ValueNotifier<int> selectionModeRequest,
    required ValueNotifier<bool> selectionMode,
    bool pinned = false,
    VoidCallback? onPinToggle,
    VoidCallback? onClose,
  }) {
    final c = _controller;
    final groupMode = c.isGroupMode;
    final convertLabel = qc(l10n, 'convertDiscussion');
    // 「新建会话」与「列表管理」都进搜索工具条，列表里不再占独立一行。
    final onNewSession = groupMode
        ? () {
            _persistUnsentComposerBeforeLeave();
            c.createNewGroupSession();
          }
        : () {
            _persistUnsentComposerBeforeLeave();
            c.createNewSession();
          };
    final listMoreButton = SessionListHeaderMoreButton(
      sessions: sessions,
      currentChannelId: c.currentChannelId,
      databaseService: c.localDatabaseService,
      refreshTick: refreshTick,
      onMarkAll: () => _markAllDrawerSessionsRead(sessions, refreshTick),
      onEnterSelectionMode:
          sessions.length > 1 ? () => selectionModeRequest.value++ : null,
    );
    // 储物袋 / 群成员做直达图标，其余空间与管理动作收进 Header 的 ⋯ 菜单；
    // 底部常驻 Footer 清空（设计稿 §3.2）。
    final headerIconActions = groupMode
        ? [
            ChatDrawerAction(
              icon: Icons.group_outlined,
              label: l10n.chat_groupMembers,
              onTap: _showGroupMembersPanel,
            ),
          ]
        : [
            ChatDrawerAction(
              icon: Icons.inventory_2_outlined,
              label: l10n.chat_storageSpace,
              onTap: _navigateToStorageSpace,
            ),
          ];
    final headerMenuActions = groupMode
        ? [
            ChatDrawerAction(
              icon: Icons.inventory_2_outlined,
              label: l10n.chat_storageSpace,
              onTap: _navigateToStorageSpace,
            ),
            ChatDrawerAction(
              icon: Icons.assignment_outlined,
              label: l10n.chat_tasks,
              onTap: _showGroupTasks,
            ),
            ChatDrawerAction(
              icon: Icons.edit_outlined,
              label: l10n.chat_editGroupInfo,
              onTap: _editGroupInfo,
            ),
            ChatDrawerAction(
              icon: Icons.assignment_turned_in_outlined,
              label: convertLabel,
              onTap: _convertCurrentDiscussionToJadeSlip,
            ),
          ]
        : [
            ChatDrawerAction(
              icon: Icons.edit_outlined,
              label: l10n.chat_editAgent,
              onTap: _navigateToAgentDetailForEdit,
            ),
            ChatDrawerAction(
              icon: Icons.assignment_turned_in_outlined,
              label: convertLabel,
              onTap: _convertCurrentDiscussionToJadeSlip,
            ),
          ];
    return ChatMoreDrawer(
      header: groupMode
          ? _buildGroupDrawerHeader(l10n)
          : _buildDmDrawerHeader(l10n),
      headerOnTap:
          groupMode ? _navigateToGroupDetail : _navigateToAgentDetail,
      headerIconActions: headerIconActions,
      headerMenuActions: headerMenuActions,
      searchHint: l10n.chat_searchSessions,
      onNewSession: onNewSession,
      listMoreButton: listMoreButton,
      toolbarHidden: selectionMode,
      bodyBuilder: (context, query) => groupMode
          ? _buildGroupPanelBody(
              context,
              query,
              sessions: sessions,
              l10n: l10n,
              refreshTick: refreshTick,
              selectionModeRequest: selectionModeRequest,
              selectionMode: selectionMode,
            )
          : _buildDmPanelBody(
              context,
              query,
              sessions: sessions,
              l10n: l10n,
              refreshTick: refreshTick,
              selectionModeRequest: selectionModeRequest,
              selectionMode: selectionMode,
            ),
      pinned: pinned,
      onPinToggle: onPinToggle,
      onClose: onClose,
    );
  }

  Widget _buildDmPanelBody(
    BuildContext context,
    String query, {
    required List<Channel> sessions,
    required AppLocalizations l10n,
    required ValueNotifier<int> refreshTick,
    required ValueNotifier<int> selectionModeRequest,
    required ValueNotifier<bool> selectionMode,
  }) {
    final c = _controller;
    if (query.trim().isNotEmpty) {
      return SessionSearchResults(
        query: query.trim(),
        sessions: sessions,
        searchService: c.searchService,
        onSwitchSession: _openDrawerSession,
        onLocateMessage: _locateSearchMessage,
        // 折叠组（群聊 / 工作流 / 引擎客户端 / 终端）里的会话本机没有副本，
        // 搜索时另外问一次主机。
        agentId: c.agentId,
      );
    }
    return SessionListPanel(
      sessions: sessions,
      currentChannelId: c.currentChannelId,
      controller: c,
      previewCache: _drawerPreviewCache,
      agentId: c.agentId,
      onSwitchSession: _openDrawerSession,
      onBatchDelete: (ids) => c.batchDeleteSessions(ids, isGroup: false),
      listRefreshTick: refreshTick,
      selectionModeRequest: selectionModeRequest,
      selectionMode: selectionMode,
      onForked: (_) => unawaited(_refreshDrawerSessionsAfterFork()),
      onViewTrace: (channelId, channelName) async {
        await _closeDrawerAndWait();
        if (!mounted) return;
        _showSessionTraces(channelId, channelName);
      },
      onForkSession: (session) => _forkDrawerSession(session, isGroup: false),
      onCopyToAgent: (session) => _copySessionToAgent(context, session),
      onResetSession: () => _resetDrawerSession(isGroup: false),
    );
  }

  Widget _buildGroupPanelBody(
    BuildContext context,
    String query, {
    required List<Channel> sessions,
    required AppLocalizations l10n,
    required ValueNotifier<int> refreshTick,
    required ValueNotifier<int> selectionModeRequest,
    required ValueNotifier<bool> selectionMode,
  }) {
    final c = _controller;
    if (query.trim().isNotEmpty) {
      return SessionSearchResults(
        query: query.trim(),
        sessions: sessions,
        searchService: c.searchService,
        groupChannel: c.groupChannel,
        onSwitchSession: _openDrawerSession,
        onLocateMessage: _locateSearchMessage,
      );
    }
    return GroupSessionListPanel(
      sessions: sessions,
      currentChannelId: c.currentChannelId,
      controller: c,
      previewCache: _drawerPreviewCache,
      onSwitchSession: _openDrawerSession,
      onBatchDelete: (ids) => c.batchDeleteSessions(ids, isGroup: true),
      listRefreshTick: refreshTick,
      selectionModeRequest: selectionModeRequest,
      selectionMode: selectionMode,
      onViewTrace: (channelId, channelName) async {
        await _closeDrawerAndWait();
        if (!mounted) return;
        _showSessionTraces(channelId, channelName);
      },
      onForkSession: (session) => _forkDrawerSession(session, isGroup: true),
      onResetSession: () => _resetDrawerSession(isGroup: true),
    );
  }

  /// 打开会话抽屉（DM / 群聊共用）。
  ///
  /// **先弹后填**：手势被接受的那一帧同步建 handle、推路由，抽屉立刻带
  /// 初始进度出现；面板内容先用上次的缓存（[_drawerSessionsCache]，同一会话
  /// 里再划开时列表即时可见）渲染，[loadSessions] 的结果回来后再原地替换。
  ///
  /// 旧实现是「先 await 会话查询、再推路由」：查询期间 [_drawerHandle] 还是
  /// null，[_onOpenGestureUpdate] 上报的位移无处可去（手指在动、屏幕不动），
  /// 数据到了才在那一帧整棵建完面板并一次性弹出，紧接着 push 又触发
  /// `Navigator._cancelActivePointers` 补一段自滑动画 ——「空转 → 猛弹 →
  /// 自滑」这个接缝就是首滑的顿挫感，先弹后填把它抹掉了。
  ///
  /// 注意 push 与指针互斥：`NavigatorState.push` 结尾的 `_cancelActivePointers`
  /// 会取消在途手指，识别器随即以 `velocity = 0`、`openDx = 接受帧位移`
  /// 上报 [_onOpenGestureEnd]（见 drawer_swipe_detector.dart），抽屉不真正
  /// 跟手 —— 它从接受帧的进度滑到全开。要跟手得让抽屉不走路由。
  ///
  /// [loadFailedMessage] 只在装载失败时调用：抽屉照常可用，用户可以关掉重试。
  Future<void> _openSessionDrawer({
    required String? cacheKey,
    required Future<List<Channel>> Function() loadSessions,
    required String Function(Object error) loadFailedMessage,
    double? gestureDx,
  }) async {
    // 固定模式下面板常驻，无需弹出（非桌面布局时面板不渲染，抽屉照常）。
    if (_showPinnedPanel) return;
    final gestureMode = gestureDx != null;
    if (_isChatDrawerOpen) return;
    _isChatDrawerOpen = true;

    final l10n = AppLocalizations.of(context);
    final refreshTick = ValueNotifier<int>(0);
    final selectionModeRequest = ValueNotifier<int>(0);
    final selectionMode = ValueNotifier<bool>(false);
    final cacheHit = cacheKey != null && cacheKey == _drawerSessionsCacheKey;
    // 换了 agent / 群：旧预览和滚动位置都属于上一份列表，立刻丢掉。
    if (!cacheHit) {
      _drawerPreviewCache.clear();
      _drawerPageStorage = PageStorageBucket();
    }
    final sessions = ValueNotifier<List<Channel>>(
      cacheHit ? _drawerSessionsCache : const <Channel>[],
    );
    _drawerSessionsNotifier = sessions;
    _drawerReloadSessions = loadSessions;
    _drawerSessionsLive = true;
    try {
      final width = _chatDrawerWidth(context);
      final handle = gestureMode
          ? RightDrawerHandle(
              width: width, openThreshold: _chatDrawerOpenSwipeThreshold)
          : null;
      _drawerHandle = handle;
      final route = LayoutUtils.showRightDrawer(
        context: context,
        builder: (_) => PageStorage(
          bucket: _drawerPageStorage,
          child: ValueListenableBuilder<List<Channel>>(
            valueListenable: sessions,
            builder: (context, list, _) => _buildSessionPanelContent(
              sessions: list,
              l10n: l10n,
              refreshTick: refreshTick,
              selectionModeRequest: selectionModeRequest,
              selectionMode: selectionMode,
              // 桌面端抽屉 header 提供钉住按钮：转固定停靠面板。
              onPinToggle: LayoutUtils.isDesktopLayout(context)
                  ? _pinPanelFromDrawer
                  : null,
            ),
          ),
        ),
        width: width,
        handle: handle,
        initialProgress:
            gestureMode ? (_drawerGestureOpenDx / width).clamp(0.0, 1.0) : 0,
        sharedController: _drawerController,
      );
      // 路由销毁（退场动画结束）后再清引用：pop 只完成 popped future，
      // 退场期间 _openDrawerSession 仍要拿 dismissed（见该处注释）。
      _drawerRoute = route;
      unawaited(route.dismissed.then((_) {
        if (_drawerRoute == route) _drawerRoute = null;
      }));

      // 会话查询排在 push 之后：抽屉此刻已经跟手，这里只负责把内容填进去。
      // generation 与分叉后的重拉共用：先发出的旧查询不能覆盖更新的结果。
      final loadGeneration = ++_drawerLoadGeneration;
      try {
        final loaded = await loadSessions();
        if (mounted &&
            _drawerSessionsNotifier == sessions &&
            loadGeneration == _drawerLoadGeneration) {
          // 同一份 id/顺序再赋新 List 会让 ValueListenableBuilder 整棵重
          // 建 ChatMoreDrawer（搜索框焦点、列表 element 都重建）。缓存命
          // 中时列表已经在画，结构没变就只更新缓存引用。
          if (!_sameSessionIds(sessions.value, loaded)) {
            sessions.value = loaded;
          }
          if (cacheKey != null) {
            _drawerSessionsCacheKey = cacheKey;
            _drawerSessionsCache = loaded;
          }
        }
      } catch (e) {
        if (mounted && loadGeneration == _drawerLoadGeneration) {
          showTopToast(
            context,
            loadFailedMessage(e),
            icon: Icons.error_outline,
            color: Colors.red.shade400,
          );
        }
      }

      await route.popped;

      // 抽屉子树在退场动画期间仍存活（overlay 条目要等路由销毁才移除）：
      // 若在 popped（pop 瞬间）就 dispose，退场期间新挂载的子组件会对已
      // 销毁的 notifier addListener —— 移动端短滑跟手关闭时（抬手早于内容
      // 装载完成，handle.settle 在 push 后同步 pop）面板首帧才挂载，必现
      // "A ValueNotifier<int> was used after being disposed"。
      // 必须等路由彻底销毁再 dispose。
      await route.dismissed;
    } finally {
      _drawerHandle = null;
      _isChatDrawerOpen = false;
      _drawerSessionsNotifier = null;
      _drawerReloadSessions = null;
      _drawerSessionsLive = false;
      // 钉住按钮会先关抽屉再固定，此时面板子树可能仍在退场（路由未
      // 销毁）：notifier 的 dispose 延后到路由彻底销毁（与上面注释同理，
      // 避免 "used after being disposed"）。
      final list = sessions;
      final drawerRoute = _drawerRoute;
      if (drawerRoute != null) {
        unawaited(drawerRoute.dismissed.then((_) {
          refreshTick.dispose();
          selectionModeRequest.dispose();
          selectionMode.dispose();
          list.dispose();
        }));
      } else {
        refreshTick.dispose();
        selectionModeRequest.dispose();
        selectionMode.dispose();
        list.dispose();
      }
    }
  }

  /// 抽屉打开会话菜单（按钮 / 手势两种入口）。
  ///
  /// 会话键与停靠面板共用（[_pinnedPanelKey]：dm:agentId / group:groupFamilyId）,
  /// 抽屉的会话缓存据此复用。
  Future<void> _showSessionList({double? gestureDx}) async {
    final agentId = widget.agentId;
    if (agentId == null) return;
    final l10n = AppLocalizations.of(context);
    await _openSessionDrawer(
      cacheKey: _pinnedPanelKey,
      loadSessions: () async => _sortSessionsByLatestMessage(
        await _controller.chatService.getAgentSessions(agentId: agentId),
        hostOrder: await _peerAgentHostOrdersSessions(),
      ),
      loadFailedMessage: (e) {
        LoggerService().error(
          'load sessions failed',
          tag: 'ChatScreen',
          error: e,
        );
        return l10n.chat_sessionsLoadFailed;
      },
      gestureDx: gestureDx,
    );
  }

  /// 群聊抽屉 header：群图标 + 群名 + 成员数。
  Widget _buildGroupDrawerHeader(AppLocalizations l10n) {
    final c = _controller;
    final groupName = c.groupChannel?.name ?? 'Group';
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.primaryContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: const Icon(Icons.group, size: 22, color: AppColors.primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                groupName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                l10n.chat_groupMembersCount(c.groupAgents.length),
                style: TextStyle(fontSize: 12, color: Colors.grey[500]),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 抽屉打开会话菜单（群聊；按钮 / 手势两种入口）。见 [_openSessionDrawer]。
  Future<void> _showGroupSessionList({double? gestureDx}) async {
    final groupChannel = _controller.groupChannel;
    if (groupChannel == null) return;
    final parentGroupId = groupChannel.groupFamilyId;
    final l10n = AppLocalizations.of(context);
    await _openSessionDrawer(
      cacheKey: _pinnedPanelKey,
      loadSessions: () async => _sortSessionsByLatestMessage(
        await _controller.chatService
            .getGroupSessions(parentGroupId: parentGroupId),
      ),
      loadFailedMessage: (e) {
        LoggerService().error(
          'load group sessions failed',
          tag: 'ChatScreen',
          error: e,
        );
        return l10n.chat_groupSessionsLoadFailed;
      },
      gestureDx: gestureDx,
    );
  }

  // ---------------------------------------------------------------------------
  // Session drawer search
  // ---------------------------------------------------------------------------

  /// 按最新消息时间排序会话（无消息时回退到会话创建时间）。
  ///
  /// 点击进入会刷新 updated_at（供主页「最近打开」恢复会话用），但列表排序
  /// 不依赖它，因此进入会话不会改变列表位置——顺序只随消息活跃变化。
  /// 连着同一台主机的客户端，私聊列表按主机写下的活跃时间排，不按本机浏览记录。
  Future<bool> _peerAgentHostOrdersSessions() async {
    final agentId = widget.agentId;
    if (agentId == null) return false;
    final agent =
        await _controller.localDatabaseService.getRemoteAgentById(agentId);
    return agent?.isPeerAgent == true;
  }

  Future<List<Channel>> _sortSessionsByLatestMessage(
    List<Channel> sessions, {
    bool hostOrder = false,
  }) async {
    final ids = sessions.map((s) => s.id).toList();
    // 单次查询取全部会话的最新消息时间，替代逐条查询的 N 次往返。
    final times = await _controller.localDatabaseService
        .getLatestMessageTimesByChannels(ids);
    final updated = hostOrder
        ? await _controller.localDatabaseService.getChannelUpdatedAts(ids)
        : const <String, DateTime>{};
    final sorted = [...sessions];
    sorted.sort((a, b) {
      final ta = _sessionSortTime(a, times, updated, hostOrder: hostOrder);
      final tb = _sessionSortTime(b, times, updated, hostOrder: hostOrder);
      return tb.compareTo(ta);
    });
    return sorted;
  }

  DateTime _sessionSortTime(
    Channel session,
    Map<String, DateTime> messageTimes,
    Map<String, DateTime> updatedAts, {
    required bool hostOrder,
  }) {
    if (hostOrder) {
      final hostAt = updatedAts[session.id];
      if (hostAt != null) return hostAt;
    }
    return messageTimes[session.id] ??
        DateTime.fromMillisecondsSinceEpoch(session.createdAt);
  }

  /// 会话列表结构是否相同（id + 顺序）。用于避免抽屉二次装载整棵重建。
  static bool _sameSessionIds(List<Channel> a, List<Channel> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  /// 关闭右侧抽屉并等待其彻底销毁（退场动画结束、路由 dispose）。
  ///
  /// 任何会销毁当前 ChatScreen 的导航（切换/新建会话）前都必须等待：导航
  /// 会 dispose 本页持有的抽屉共享动画控制器（见 dispose()），若抽屉还在
  /// 退场动画中，退场永远无法完成，抽屉路由永不销毁 —— 冻结在屏幕上并挡
  /// 住一切点击。与 `popped`（pop 瞬间完成）不同，这里必须等 `dismissed`。
  Future<void> _closeDrawerAndWait() async {
    final drawerRoute = _drawerRoute;
    if (drawerRoute == null) return;
    if (drawerRoute.isCurrent) {
      // 防御：入口若未先关抽屉（理论上入口都已 pop），这里兜底关闭。
      Navigator.of(context, rootNavigator: true).pop();
    }
    await drawerRoute.dismissed;
  }

  /// 不等退场、立刻从 root Navigator 卸掉抽屉。dispose / 拆页兜底用。
  void _forceRemoveDrawerRoute() {
    final drawer = _drawerRoute;
    _drawerRoute = null;
    final nav = drawer?.navigator;
    if (drawer == null || nav == null) return;
    try {
      nav.removeRoute(drawer);
    } catch (_) {}
  }

  Future<void> _closeDrawerThenLeave() async {
    await _closeDrawerAndWait();
    if (!mounted) return;
    if (widget.embedded) {
      widget.onClose?.call();
    } else {
      Navigator.pop(context);
    }
  }

  /// 记下「用户亲手点开的是哪条会话」，供对话入口恢复。
  ///
  /// 只在明确的会话点选（抽屉行 / 新建 / 分叉 / 复制 / 搜索命中）时调用。从
  /// 对话列表点进来不算：那只是打开这个 agent，用户并没有挑过会话，记下来会
  /// 把当时兜底解析出的频道永久钉住。
  ///
  /// 群会话 / 群成员中转 / She 中转都不是会话列表里 agent 行的落点，由
  /// [rememberActivatedDmChannel] 校验后拒绝；只用 channelId 打开的页面
  /// （widget.agentId 为空）也由它从频道成员里解析出 agent。
  void _rememberActivatedSession(String channelId, {String? agentId}) {
    if (channelId.isEmpty) return;
    unawaited(rememberActivatedDmChannel(channelId, agentId: agentId));
  }

  /// [NavigateToSessionEvent] 处理器：先关抽屉并等它彻底销毁，再原地替换
  /// 聊天页。停靠面板且同 family 时原位换频道（含桌面嵌入）；否则嵌入模式
  /// 走 [onSwitchChannel] 重建右栏。避免共享动画控制器被 dispose 导致抽屉
  /// 冻结（见 [_closeDrawerAndWait]）。
  Future<void> _handleNavigateToSession({
    required String channelId,
    String? agentId,
    String? agentName,
    String? agentAvatar,
    bool embedded = false,
    bool manualActivation = true,
  }) async {
    // 新建 / 分叉 / 复制带来的会话点选：对话入口要回到这里。清空 / 删除后
    // 算出来的兜底频道不是人工点选，不写指针。
    if (manualActivation) {
      _rememberActivatedSession(channelId, agentId: agentId);
    }
    await _closeDrawerAndWait();
    if (!mounted) return;
    // 固定面板：新建会话 / 分叉 / 重置等（createNewSession 等发出本事件）
    // 也原位切换，面板不重建。跨 agent 目标（agentId 非空且不同）页面级
    // 参数会变，回退整页替换。嵌入模式同样先试原位，避免右栏 Navigator
    // 换 key 把会话列表拆掉。
    final crossAgent =
        agentId != null && widget.agentId != null && agentId != widget.agentId;
    if (!crossAgent && await _switchPinnedSessionInPlace(channelId)) {
      return;
    }
    if (!mounted) return;
    if ((embedded || widget.embedded) && widget.onSwitchChannel != null) {
      widget.onSwitchChannel!(channelId);
      return;
    }
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) => ChatScreen(
          agentId: agentId ?? widget.agentId,
          agentName: agentName ?? _controller.agentName,
          agentAvatar: agentAvatar ?? _controller.agentAvatar,
          channelId: channelId,
          embedded: widget.embedded,
          onClose: widget.onClose,
          onSwitchChannel: widget.onSwitchChannel,
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.0, 0.05),
                end: Offset.zero,
              ).animate(
                  CurvedAnimation(parent: animation, curve: Curves.easeOut)),
              child: child,
            ),
          );
        },
        transitionDuration: const Duration(milliseconds: 350),
      ),
    );
  }

  /// 停靠面板内切换会话：优先原位换频道（面板子树保持挂载，不闪列表），
  /// 不满足条件时返回 false 由调用方回退整页替换。
  ///
  /// 条件：固定面板正在渲染，且目标会话与当前会话同属一个面板 family
  /// （[ChatLoadChannelPlanner.sessionPanelKey] 相同 —— 面板只列同一
  /// agent / 同一 group family 的会话，widget.agentId 等页面级参数因此不变）。
  /// 桌面嵌入同样走这里：成功后用 [onSwitchChannel] 的 `inPlace` 只同步
  /// 外层当前频道，不重建右栏 Navigator。
  Future<bool> _switchPinnedSessionInPlace(
    String channelId, {
    String? highlightMessageId,
  }) async {
    if (!_showPinnedPanel) return false;
    if (channelId == _controller.currentChannelId) {
      if (highlightMessageId != null) {
        await _scrollToMessage(highlightMessageId);
      }
      _rememberEmbeddedChannel(channelId,
          highlightMessageId: highlightMessageId);
      return true;
    }
    if (!await _canSwitchPinnedInPlace(channelId)) return false;

    // 先用旧 key 保存旧频道草稿（必须在 currentChannelId 变化前）。
    final oldKey = _composerDraftKey();
    if (oldKey != null) {
      getIt<ComposerDraftService>().setDraft(
        oldKey,
        _messageController.text,
        agentId: widget.agentId,
        groupFamilyId: _composerGroupFamilyId(),
      );
    }
    if (_audioRecordingService.currentState.isRecording) {
      await _audioRecordingService.cancelRecording();
    }
    _switchingChannelDraft = true;
    _messageController.clear();
    _pendingHighlightMessageId = highlightMessageId;
    try {
      await _controller.switchChannel(channelId);
    } finally {
      _switchingChannelDraft = false;
    }
    if (!mounted) return true;
    // 按新 currentChannelId 取回新频道草稿并复位 _lastDraftKey。
    _restoreComposerDraft();
    // 原位切频道不会重建 ChatScreen：switchChannel 的 notify 早于这里，
    // 必须再刷一次，否则上一会话挂的指令胶囊会留在新会话输入框上方。
    // 胶囊真值按频道存在 ComposerDraftService，这里只把 UI 对齐过去。
    if (mounted) setState(() {});
    _rememberEmbeddedChannel(channelId, highlightMessageId: highlightMessageId);
    return true;
  }

  /// 嵌入模式原位换频道后，让桌面外层记下当前频道，但不换导航。
  void _rememberEmbeddedChannel(
    String channelId, {
    String? highlightMessageId,
  }) {
    if (!widget.embedded) return;
    widget.onSwitchChannel?.call(
      channelId,
      highlightMessageId: highlightMessageId,
      inPlace: true,
    );
  }

  /// 目标会话是否与当前会话同属一个面板 family（原位切换前提）。
  Future<bool> _canSwitchPinnedInPlace(String channelId) async {
    final target =
        await _controller.localDatabaseService.getChannelById(channelId);
    if (target == null) return false;
    final currentKey = _pinnedPanelKey;
    final targetKey = ChatLoadChannelPlanner.sessionPanelKey(
      target,
      agentId: widget.agentId,
    );
    return currentKey != null && targetKey != null && currentKey == targetKey;
  }

  /// 抽屉或停靠面板内切换会话：touch updated_at（主页恢复最近打开用）。
  /// 停靠面板且同 family 时原位换频道（面板不重建）；否则嵌入模式走
  /// [onSwitchChannel] 重建右栏，非嵌入模式 pushReplacement。
  ///
  /// 整页替换前必须等抽屉彻底销毁：替换会销毁当前 ChatScreen，其持有的
  /// 抽屉共享动画控制器随之 dispose。若抽屉还在退场动画中就切换，退场
  /// 永远无法完成，抽屉路由永不销毁 —— 冻结在屏幕上并挡住一切点击。
  Future<void> _openDrawerSession(
    String channelId, {
    String? highlightMessageId,
  }) async {
    // 抽屉行 / 搜索命中：用户亲手挑了这条会话。
    _rememberActivatedSession(channelId);
    // 离开当前会话：若它是「新建会话」留下的空会话，自动删除。输入框里
    // 还有没发出去的内容时，草稿先落盘，清理逻辑会把这条会话留下。
    _persistUnsentComposerBeforeLeave();
    await _controller.pruneEmptySessionBeforeSwitch(nextChannelId: channelId);
    // 主机上的会话按主机活跃时间排。本机点开一条不再把它抬到列表最前，
    // 否则另一台客户端的顺序对不上。
    if (!await _peerAgentHostOrdersSessions()) {
      await _controller.localDatabaseService.touchChannelUpdatedAt(channelId);
    }
    if (!mounted) return;
    await _closeDrawerAndWait();
    if (!mounted) return;
    if (await _switchPinnedSessionInPlace(
      channelId,
      highlightMessageId: highlightMessageId,
    )) {
      return;
    }
    if (widget.embedded) {
      widget.onSwitchChannel?.call(
        channelId,
        highlightMessageId: highlightMessageId,
      );
    } else {
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => _controller.isGroupMode
              ? ChatScreen(
                  channelId: channelId,
                  highlightMessageId: highlightMessageId,
                  showBackButton: highlightMessageId != null,
                )
              : ChatScreen(
                  agentId: widget.agentId,
                  agentName: _controller.agentName,
                  agentAvatar: _controller.agentAvatar,
                  channelId: channelId,
                  highlightMessageId: highlightMessageId,
                  showBackButton: highlightMessageId != null,
                ),
        ),
      );
    }
  }

  /// 抽屉内「分叉」：等抽屉彻底销毁后再执行分叉并跳转，避免共享动画
  /// 控制器随本页 dispose 导致抽屉冻结（与切换会话同理）。
  Future<void> _forkDrawerSession(Channel session,
      {required bool isGroup}) async {
    _persistUnsentComposerBeforeLeave();
    await _closeDrawerAndWait();
    if (!mounted) return;
    unawaited(_controller.forkSession(session, isGroup: isGroup));
  }

  /// 抽屉内「复制到」：先在抽屉内选目标 agent，等抽屉彻底销毁后再复制
  /// 会话并跳转（与分叉同理，避免共享动画控制器随本页 dispose 冻结抽屉）。
  Future<void> _copySessionToAgent(
    BuildContext panelContext,
    Channel session,
  ) async {
    _persistUnsentComposerBeforeLeave();
    final l10n = AppLocalizations.of(context);
    final allAgents =
        await _controller.localDatabaseService.getAllRemoteAgents();
    // 复制到同一 agent 等于分叉，这里只列出其他 agent。
    final available =
        allAgents.where((a) => a.id != _controller.agentId).toList();
    if (!mounted) return;
    if (available.isEmpty) {
      showTopToast(
        context,
        l10n.chat_noMoreAgents,
        icon: Icons.group_off,
        color: Colors.blueGrey,
      );
      return;
    }

    final target = await _showCopyToAgentPicker(available, panelContext);
    if (target == null || !mounted) return;
    await _closeDrawerAndWait();
    if (!mounted) return;
    unawaited(_controller.copySessionToAgent(session, target));
  }

  Future<RemoteAgent?> _showCopyToAgentPicker(
    List<RemoteAgent> available,
    BuildContext navigationContext,
  ) async {
    if (LayoutUtils.isDesktopLayout(navigationContext)) {
      return LayoutUtils.showRightDrawer<RemoteAgent>(
        context: navigationContext,
        builder: (_) => CopyToAgentPicker(availableAgents: available),
      ).popped;
    }

    return Navigator.push<RemoteAgent>(
      navigationContext,
      MaterialPageRoute(
        builder: (context) => CopyToAgentPicker(
          availableAgents: available,
          wrappedInScaffold: true,
        ),
      ),
    );
  }

  /// 抽屉内「重置会话」：等抽屉销毁后对当前会话执行重置。

  Future<void> _resetDrawerSession({required bool isGroup}) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showConfirmDialog(
      context,
      title: l10n.chat_resetSession,
      message: isGroup ? l10n.chat_resetGroupConfirm : l10n.chat_resetDmConfirm,
    );
    if (!confirmed || !mounted) return;
    await _closeDrawerAndWait();
    if (!mounted) return;
    if (isGroup) {
      _controller.clearGroupSessionHistory();
    } else {
      _messageController.text = '/reset';
      _sendMessage();
    }
  }

  /// 抽屉内搜索点击消息结果 → 定位：同会话滚动到该消息；
  /// 跨会话则切换会话并高亮该消息。
  void _locateSearchMessage(Message message, String? channelId) {
    if (channelId == null || channelId == _controller.currentChannelId) {
      _scrollToMessage(message.id);
      return;
    }
    _openDrawerSession(channelId, highlightMessageId: message.id);
  }

  /// 抽屉内「全部已读」：标记后自增 [refreshTick] 刷新列表未读角标，
  /// 并同步主页会话列表与当前聊天的未读状态。
  Future<void> _markAllDrawerSessionsRead(
    List<Channel> sessions,
    ValueNotifier<int> refreshTick,
  ) async {
    for (final s in sessions) {
      await _controller.localDatabaseService.markChannelMessagesAsRead(s.id);
    }
    if (!_controller.isGroupMode) {
      var agentId = widget.agentId ?? _controller.agentId;
      if ((agentId == null || agentId.isEmpty) && sessions.isNotEmpty) {
        agentId = ChatLoadChannelPlanner.firstAgentMemberId(sessions.first);
      }
      if (agentId != null && agentId.isNotEmpty) {
        await _controller.localDatabaseService.markAllAgentChannelsAsRead(
          agentId,
        );
      }
    }
    refreshTick.value++;
    if (!mounted) return;
    unawaited(_refreshOtherSessionsUnread());
    unawaited(_controller.markMessagesAsReadIfAtBottom());
  }

  // ---------------------------------------------------------------------------
  // Group management (UI-bound dialogs)
  // ---------------------------------------------------------------------------

  /// 编辑群信息：两端都走 [GroupDetailScreen] 的编辑态。
  ///
  /// 以前桌面另写了一份右抽屉表单，字段和移动端不一样。桌面 push 出来的
  /// 页面落在当前模式的右栏里，位置是对的。
  Future<void> _editGroupInfo() async {
    final channel = _controller.groupChannel;
    if (channel == null) return;
    final result = await Navigator.push<Channel>(
      context,
      MaterialPageRoute(
        builder: (context) => GroupDetailScreen(
          channel: channel,
          startInEditMode: true,
        ),
      ),
    );
    if (result is Channel && mounted) {
      _controller.updateGroupChannelInfo(result);
    }
  }

  Future<void> _showGroupMembersPanel() async {
    final l10n = AppLocalizations.of(context);
    final content = GroupMembersPanel(
      groupAgents: _controller.groupAgents,
      channelId: _controller.currentChannelId!,
      adminAgentId: _controller.groupAdminAgentId,
      channelMembers: _controller.groupChannel?.members ?? [],
      onAddMember: _addGroupMemberFromPanel,
      onBatchRemoveMembers: _batchRemoveGroupMembersFromPanel,
      onSaveGroupBio: (agent, bio) =>
          _controller.saveMemberGroupBio(agent, bio),
      onChangeAdmin: (agent) async {
        if (agent.id == _controller.groupAdminAgentId) return;
        final registry = getIt<HubGroupRegistry>();
        final parentGroupId = _controller.groupChannel?.groupFamilyId ??
            _controller.currentChannelId!;
        final sessions = await _controller.localDatabaseService
            .getGroupSessions(parentGroupId);
        for (final session in sessions) {
          await registry.commit('set_role', {
            'group_id': session.id,
            'agent_id': agent.id,
            'role': 'admin',
          });
        }
        await _controller.refreshGroupMembers();
        if (mounted) {
          showTopToast(
            context,
            AppLocalizations.of(context).chat_adminChanged(agent.name),
            icon: Icons.admin_panel_settings,
            color: Colors.green,
          );
        }
      },
      onMentionAgent: (agent) {
        Navigator.of(context).pop();
        _chatInputKey.currentState?.insertMentionForAgent(agent);
      },
      onOpenMemberDetail: (agent) => _openGroupMemberDetail(agent),
    );

    if (LayoutUtils.isDesktopLayout(context)) {
      await LayoutUtils.showRightDrawer(
          context: context, builder: (_) => content).popped;
    } else {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => Scaffold(
            appBar: AppBar(
              title: Text(l10n.chat_groupMembers),
              elevation: 1,
            ),
            body: content,
          ),
        ),
      );
    }
  }

  /// 打开群成员详情。先关闭成员面板（面板持有成员快照，返回后再打开会重新加载），
  /// 返回后刷新成员列表，保证群职责 / 管理员变更立即生效。
  Future<void> _openGroupMemberDetail(RemoteAgent agent) async {
    final channel = _controller.groupChannel;
    if (channel == null) return;

    if (mounted) Navigator.of(context).pop();

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => GroupMemberDetailScreen(
          agent: agent,
          groupChannel: channel,
          onMentionAgent: (target) {
            _chatInputKey.currentState?.insertMentionForAgent(target);
          },
        ),
      ),
    );

    if (mounted) await _controller.refreshGroupMembers();
  }

  Future<GroupMembersPanelSnapshot?> _addGroupMemberFromPanel(
    BuildContext panelContext,
  ) async {
    final added = await _addGroupMember(panelContext: panelContext);
    if (!added || !mounted) return null;
    return GroupMembersPanelSnapshot(
      groupAgents: _controller.groupAgents,
      channelMembers: _controller.groupChannel?.members ?? const [],
      adminAgentId: _controller.groupAdminAgentId,
    );
  }

  Future<List<RemoteAgent>?> _showAddGroupMemberPicker(
    List<RemoteAgent> available,
    BuildContext navigationContext,
  ) async {
    final isDesktop = LayoutUtils.isDesktopLayout(navigationContext);

    if (isDesktop) {
      return LayoutUtils.showRightDrawer<List<RemoteAgent>>(
        context: navigationContext,
        builder: (_) => AddGroupMemberPicker(availableAgents: available),
      ).popped;
    }

    return Navigator.push<List<RemoteAgent>>(
      navigationContext,
      MaterialPageRoute(
        builder: (context) => AddGroupMemberPicker(
          availableAgents: available,
          wrappedInScaffold: true,
        ),
      ),
    );
  }

  Future<bool> _addGroupMember({required BuildContext panelContext}) async {
    final l10n = AppLocalizations.of(context);
    final allAgents =
        await _controller.localDatabaseService.getAllRemoteAgents();
    final currentIds = _controller.groupAgents.map((a) => a.id).toSet();
    final available =
        allAgents.where((a) => !currentIds.contains(a.id)).toList();

    if (!mounted) return false;
    if (available.isEmpty) {
      showTopToast(
        context,
        l10n.chat_noMoreAgents,
        icon: Icons.group_off,
        color: Colors.blueGrey,
      );
      return false;
    }

    final selected = await _showAddGroupMemberPicker(available, panelContext);
    if (selected == null || selected.isEmpty || !mounted) return false;

    for (final agent in selected) {
      await _controller.addGroupMember(agent);
    }
    return true;
  }

  Future<GroupMembersPanelSnapshot?> _batchRemoveGroupMembersFromPanel(
    List<RemoteAgent> agents,
  ) async {
    if (agents.isEmpty || !mounted) return null;

    final l10n = AppLocalizations.of(context);
    if (_controller.groupAgents.length - agents.length < 1) {
      showTopToast(
        context,
        l10n.chat_cannotRemoveLast,
        icon: Icons.warning_amber,
        color: Colors.orange,
      );
      return null;
    }

    for (final agent in agents) {
      await _controller.removeGroupMember(agent);
    }

    if (!mounted) return null;
    return GroupMembersPanelSnapshot(
      groupAgents: _controller.groupAgents,
      channelMembers: _controller.groupChannel?.members ?? const [],
      adminAgentId: _controller.groupAdminAgentId,
    );
  }

  // ---------------------------------------------------------------------------
  // Dialogs
  // ---------------------------------------------------------------------------

  Future<bool> _showHistoryRequestDialog(String reason) async {
    final l10n = AppLocalizations.of(context);
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.chat_historyRequestTitle),
        content: Text(reason),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.chat_historyIgnore)),
          ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.chat_historyApprove)),
        ],
      ),
    );
    return result ?? false;
  }

  void _showClearingOverlay(String message) {
    if (_clearingOverlayOpen) return;
    _clearingOverlayOpen = true;
    showDialog(
      context: context,
      barrierDismissible: false,
      useRootNavigator: false,
      builder: (context) => PopScope(
        canPop: false,
        child: Center(
          child: Card(
            margin: const EdgeInsets.all(32),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(message, style: const TextStyle(fontSize: 14)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _dismissClearingOverlay() {
    if (!_clearingOverlayOpen) return;
    _clearingOverlayOpen = false;
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  /// 抽屉在移动端的宽度：近全宽（92%），clamp 到 [240, 360]；桌面固定 360。
  double _chatDrawerWidth(BuildContext context) {
    if (LayoutUtils.isDesktopLayout(context)) return 360;
    return (MediaQuery.sizeOf(context).width * 0.92).clamp(240.0, 360.0);
  }

  /// 单聊抽屉 header：头像 + 名称 + 在线/离线状态。
  Widget _buildDmDrawerHeader(AppLocalizations l10n) {
    final c = _controller;
    final displayName = c.agentName == null
        ? null
        : SheService.resolveDisplayName(c.agentName, l10n.she_name);
    final avatar = c.agentAvatar != null && c.agentAvatar!.length > 2
        ? AvatarImage(
            avatar: c.agentAvatar!,
            size: 40,
            borderRadius: 10,
            fallback: Text(
              displayName?.isNotEmpty == true ? displayName![0] : 'A',
              style: const TextStyle(
                fontSize: 18,
                color: AppColors.onAvatarPlate,
              ),
            ),
          )
        : Text(
            c.agentAvatar ??
                (displayName?.isNotEmpty == true ? displayName![0] : 'A'),
            style: const TextStyle(
              fontSize: 18,
              color: AppColors.onAvatarPlate,
            ),
          );

    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.avatarPlateFor(Theme.of(context).brightness),
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          clipBehavior: Clip.antiAlias,
          child: avatar,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                displayName ??
                    AppLocalizations.of(context).chat_agentFallbackName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                c.isAgentOnline ? l10n.status_online : l10n.status_offline,
                style: TextStyle(
                  fontSize: 12,
                  color:
                      c.isAgentOnline ? const Color(0xFF34C759) : Colors.grey,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 单聊 / 群聊顶栏统一的「当前讨论转化」菜单：转玉简 + 沉淀为指令。
  /// 两项文案句式对称（都是「将当前讨论…」），也不与单条消息「存为指令」
  /// 混淆；不再强迫用户先滑开会话抽屉再滑到底部。
  Widget _buildDiscussionToolsButton(AppLocalizations l10n) {
    return PopupMenuButton<String>(
      key: const Key('chat_discussion_actions_menu'),
      tooltip: l10n.chat_discussionTools,
      icon: const Icon(Icons.auto_awesome_outlined),
      onSelected: (value) {
        switch (value) {
          case 'jade':
            _convertCurrentDiscussionToJadeSlip();
          case 'distill':
            unawaited(_triggerDistillInstruction());
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          value: 'jade',
          child: Row(
            children: [
              const Icon(Icons.assignment_turned_in_outlined, size: 18),
              const SizedBox(width: 8),
              Text(qc(l10n, 'convertDiscussion')),
            ],
          ),
        ),
        PopupMenuItem<String>(
          value: 'distill',
          child: Row(
            children: [
              const Icon(Icons.playlist_add_check_outlined, size: 18),
              const SizedBox(width: 8),
              Text(l10n.chat_distillDiscussion),
            ],
          ),
        ),
      ],
    );
  }

  /// 「更多」按钮：点击从右侧滑出抽屉，抽屉主体即会话列表。
  /// 未读角标全平台显示（其他会话有未读消息时）。
  Widget _buildChatMoreButton(AppLocalizations l10n) {
    final isDesktop = LayoutUtils.isDesktopLayout(context);
    return IconButton(
      tooltip: l10n.chat_moreActions,
      icon: SizedBox(
        width: 22,
        height: 22,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            const Center(child: Icon(Icons.more_vert)),
            ValueListenableBuilder<bool>(
              valueListenable: _hasOtherSessionsUnread,
              builder: (context, hasUnread, _) {
                if (!hasUnread) return const SizedBox.shrink();
                return const Positioned(
                  right: -3,
                  top: -3,
                  child: SessionUnreadDot(),
                );
              },
            ),
          ],
        ),
      ),
      iconSize: 22,
      padding: EdgeInsets.zero,
      constraints:
          BoxConstraints.tightFor(width: isDesktop ? 36.0 : 40.0, height: 40),
      onPressed:
          _controller.isGroupMode ? _showGroupSessionList : _showSessionList,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = _controller;
    final isDesktop = LayoutUtils.isDesktopLayout(context);
    // 抽屉打开期间整个聊天页随抽屉联动左移（含动画与手指拖动），
    // 形成抽屉与聊天页连为一体的效果。animation 与抽屉路由共享同一控制器
    // （showRightDrawer 传的 sharedController），进度严格同源。
    // 桌面固定模式：聊天区右侧常驻会话面板（与主页左栏同款的可拖拽
    // 分割线），面板在 Scaffold 之外全高展示。窗口缩到非桌面布局时
    // 面板不渲染（固定状态保留），抽屉恢复为唯一形态。
    _showPinnedPanel = isDesktop && _panelPinned;
    return RightDrawerLinkedPage(
      width: _chatDrawerWidth(context),
      animation: _drawerController,
      child: _showPinnedPanel
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _buildChatScaffold(l10n, c, isDesktop)),
                _buildPinnedPanelDivider(),
                SizedBox(
                  width: _pinnedPanelWidth,
                  child: Material(
                    color: Theme.of(context).colorScheme.surface,
                    child: _buildPinnedPanel(l10n),
                  ),
                ),
              ],
            )
          : _buildChatScaffold(l10n, c, isDesktop),
    );
  }

  Widget _buildChatScaffold(
    AppLocalizations l10n,
    ChatController c,
    bool isDesktop,
  ) {
    final hasCustomLeading = widget.showBackButton && widget.onClose != null;
    final hasLeading = hasCustomLeading ||
        (!widget.embedded && Navigator.of(context).canPop());
    // 桌面中栏和聊天区之间原先有 12px 空隙。收掉后导航条和输入框贴到分隔线，
    // 标题补回 12px。气泡左右都用列表默认的 16px。
    final paneInset = isDesktop && widget.embedded ? 12.0 : 0.0;
    Widget inset(Widget child) {
      if (paneInset == 0) return child;
      return Padding(
        padding: EdgeInsets.only(left: paneInset),
        child: child,
      );
    }

    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: Padding(
          padding: EdgeInsets.only(left: paneInset),
          child: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0.5,
        automaticallyImplyLeading: !widget.embedded,
        centerTitle: false,
        leadingWidth: hasLeading && !isDesktop ? 48 : null,
        // 有返回键时贴齐箭头；桌面嵌入无 leading 时留 16px，避免头像贴分割线。
        titleSpacing: hasLeading ? 0 : 16,
        leading: hasCustomLeading
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: widget.onClose,
              )
            : null,
        title: SizedBox(
          width: double.infinity,
          child: c.isGroupMode
              ? ChatGroupAppBarTitle(
                  groupChannel: c.groupChannel,
                  groupAgents: c.groupAgents,
                  isProcessing: c.isProcessing,
                  respondingAgentNames: c.respondingAgentNames,
                  mentionOnlyMode: c.mentionOnlyMode,
                  onAvatarTap: _navigateToGroupDetail,
                  onStopGenerating:
                      c.isProcessing ? () => c.stopGroupStreaming() : null,
                )
              : ChatDMAppBarTitle(
                  agentName: c.agentName,
                  agentAvatar: c.agentAvatar,
                  isProcessing: c.isProcessing,
                  isCheckingHealth: c.isCheckingHealth,
                  isAgentOnline: c.isAgentOnline,
                  agentId: c.agentId,
                  syncingRemote: _syncingPeerHistory,
                  onAvatarTap: _navigateToAgentDetail,
                  onStopGenerating: c.isProcessing && !c.mirrorsRemoteTurn
                      ? () => c.stopStreaming()
                      : null,
                ),
        ),
        actionsPadding: const EdgeInsets.only(right: 8),
        // 固定模式下会话面板常驻右侧，「更多」按钮不再需要
        // （未读信息在面板列表本身可见）。窗口缩到非桌面布局时面板
        // 不渲染，按钮要回来，否则没有入口打开抽屉。
        actions: [
          _buildDiscussionToolsButton(l10n),
          if (!_showPinnedPanel) _buildChatMoreButton(l10n),
        ],
      ),
        ),
      ),
      // 触屏设备全区域左滑（向右边缘滑）打开右侧抽屉，跟手模式：识别成功
      // 后抽屉与聊天页同步跟随手指（见 _onOpenGesture*）；垂直主导的滑动
      // 让位给消息列表滚动，不影响上下滑动（与主页左侧抽屉同款手势逻辑）。
      // 桌面端保留按钮入口，避免鼠标拖选文本误触；emoji 面板打开时禁用，
      // 防止横向滑分类误开抽屉。
      body: DrawerSwipeDetector(
        enabled: !LayoutUtils.isDesktopLayout(context) &&
            !_showEmojiPicker &&
            !_showAttachmentPanel,
        // Android 手势返回 = 右边缘向左滑，与右抽屉打开手势同方向：把
        // 右边缘系统手势区（systemGestureInsets.right，通常 ~34px）让给
        // 系统返回，避免抢事件 —— 用户滑返回时抽屉被误打开。主页左侧
        // 抽屉对应的左边缘由 blockLeadingEdgeDrawerGesture 处理。
        blockTrailingEdgeDrawerGesture: true,
        // 触发阈值 = 30px 的真实横向滑动距离（见
        // _chatDrawerOpenSwipeThreshold）：上下滚动时手指带出的轻微横向
        // 漂移在到达 30px 之前，列表已在 dy ≥ 18px（verticalScrollSlop）
        // 接管竞技场，滚动正常、抽屉不触发；只有刻意左滑超过 30px 才
        // 开始打开（跟手：抽屉只出来手指拖过的距离）。
        // 气泡共存：气泡文本在空闲时不包 SelectionArea（message_bubble.dart
        // 的 _wrapWithTextSelection），选区的横向拖拽识别器（|dx|>18 抢先
        // 接受）不参与竞技场 —— 气泡上的左滑与普通区域一样 30px 打开，
        // 不再被选区抢走；长按选中时 SelectionArea 才挂载（此时选区内拖拽
        // 优先，抽屉让位）。verticalDominance 2.0 保留纵向让位（dy > 2×dx
        // 即拒，约 63° 以上的真实滚动瞬间让给列表）；45°~63° 斜向滑动保持
        // wait，自然输给列表。horizontalDominance 1.0（45° 锥）：真实手指/
        // 模拟器拖动几乎不可能完全水平，旧值 1.5（33.7° 锥）会把 dy/dx
        // 略大的打开手势全部误杀。横向滚动/输入框被识别器在 down 时让位
        //（见 drawer_swipe_detector.dart 的 _hasOwnedHorizontalGestureAt）。
        touchSlop: 8,
        minOpenDistance: _chatDrawerOpenSwipeThreshold,
        horizontalDominance: 1.0,
        verticalDominance: 2.0,
        direction: DrawerSwipeDirection.rightToLeft,
        onOpenGestureStart: _onOpenGestureStart,
        onOpenGestureUpdate: _onOpenGestureUpdate,
        onOpenGestureEnd: _onOpenGestureEnd,
        child: Column(
          children: [
            // 流程来源横幅只依赖消息 metadata；放在局部 AnimatedBuilder 里，
            // 不必让 metadata revision 触发整个 Scaffold 重建。
            inset(AnimatedBuilder(
              animation: c.contentListenable,
              builder: (context, _) {
                final origin = c.isGroupMode
                    ? null
                    : _flowOriginCache.resolve(
                        c.messages,
                        scope: c.currentChannelId ?? '',
                        metadataRevision: c.messageMetadataRevision,
                        // A7-7：带上本会话的 agent 行 id。
                        agentRowId: c.agentId ?? '',
                      );
                return origin == null
                    ? const SizedBox.shrink()
                    : FlowSessionBanner(origin: origin);
              },
            )),
            // She config banner — shown when She has no LLM model configured
            if (_sheNeedsConfig) inset(_buildSheConfigBanner()),

            // Message list
            Expanded(
              child: AnimatedBuilder(
                animation: c.contentListenable,
                builder: (context, _) {
                  // One fresh index snapshot drives both the rendered list and
                  // the rail, including same-count list-instance replacements.
                  final navIndex = _chatNavIndexMemo.apply(
                    messages: c.messages,
                    streamingIds: _streamingIdsOf(c),
                    metadataRevision: c.messageMetadataRevision,
                    channelId: c.currentChannelId,
                  );
                  _latestNavIndex = navIndex;
                  final docked = dockedPendingInteraction(
                    c.messages,
                    approvalIsLive: c.isApprovalCardLive,
                    channelId: c.currentChannelId,
                  );
                  final showMinimap =
                      LayoutUtils.isDesktopLayout(context) &&
                          navIndex.entries.length >= 3;
                  final showMobileMinimap =
                      !isDesktop && navIndex.entries.length >= 3;
                  return Stack(
                    key: _messageStackKey,
                    children: [
                  // 主机那一页还在路上时先别下「还没有消息」的结论——只有
                  // 消息区等内容，输入框不受影响（见 awaitingHostHistory）。
                  c.messages.isEmpty && !c.isLoading && !c.awaitingHostHistory
                      ? (_sheNeedsConfig
                          ? _buildSheWelcomeState()
                          : _buildEmptyState())
                      : Listener(
                          onPointerDown: (_) {
                            _isPointerDown = true;
                            if (_isProgrammaticScrolling) {
                              _isProgrammaticScrolling = false;
                              _programmaticScrollClearTimer?.cancel();
                            }
                          },
                          onPointerUp: (_) => _isPointerDown = false,
                          onPointerCancel: (_) => _isPointerDown = false,
                          onPointerSignal: (event) {
                            if (event is PointerScrollEvent &&
                                event.scrollDelta.dy.abs() > 0.5) {
                              _setMobileMinimapScrollActive(true);
                              _minimapWheelIdle?.cancel();
                              _minimapWheelIdle = Timer(
                                const Duration(milliseconds: 180),
                                () {
                                  if (!mounted || _isScrollActive) return;
                                  _setMobileMinimapScrollActive(false);
                                },
                              );
                              // Wheel / trackpad scrolling upward visually: dy < 0.
                              if (event.scrollDelta.dy < -0.5) {
                                _lastUserScrollDirection =
                                    ScrollDirection.forward;
                                _engageUserScrolledUp();
                              } else if (event.scrollDelta.dy > 0.5) {
                                _lastUserScrollDirection =
                                    ScrollDirection.reverse;
                              }
                            }
                          },
                          child: NotificationListener<ScrollNotification>(
                            onNotification: (notification) {
                              _streamingScrollAnchor.lastMetrics =
                                  notification.metrics;
                              if (notification is ScrollStartNotification) {
                                _isScrollActive = true;
                                // 手指、滚动条拖动，或非程序触发的滚轮，才唤出导航条。
                                if (notification.dragDetails != null ||
                                    !_isProgrammaticScrolling) {
                                  _setMobileMinimapScrollActive(true);
                                }
                                if (notification.dragDetails != null &&
                                    _isProgrammaticScrolling) {
                                  _isProgrammaticScrolling = false;
                                  _programmaticScrollClearTimer?.cancel();
                                }
                              } else if (notification
                                  is UserScrollNotification) {
                                _onUserScroll(notification.direction);
                              } else if (notification
                                  is ScrollUpdateNotification) {
                                _onScrollUpdate(notification);
                              } else if (notification
                                  is ScrollEndNotification) {
                                _onScrollEnd(notification.metrics);
                                _isScrollActive = false;
                                _setMobileMinimapScrollActive(false);
                                if (_pendingHistoryReload) {
                                  _pendingHistoryReload = false;
                                  unawaited(
                                    _controller.reloadMessagesFromDB(),
                                  );
                                }
                              }
                              return false;
                            },
                            child: NotificationListener<
                                SizeChangedLayoutNotification>(
                              onNotification: (_) {
                                _scheduleStreamingFollow();
                                return false;
                              },
                              child: ChatMessageList(
                                messages: c.messages,
                                dockedInteraction: docked,
                                messageIdMap: c.messageIdMap,
                                  streamingMessageId: c.streamingMessageId,
                                  groupStreamingMessageIds:
                                      c.groupStreamingMessageIds,
                                  isGroupMode: c.isGroupMode,
                                  channelId: c.currentChannelId,
                                  itemScrollController: _itemScrollController,
                                  itemPositionsListener: _itemPositionsListener,
                                  onStopStreaming: (messageId) => c.isGroupMode
                                      ? c.stopGroupAgentMessage(messageId)
                                      : c.stopCurrentMessageOnly(),
                                  onActionSelected: (msg, cid, aid, alabel,
                                      {confirmationContext}) {
                                    c.handleActionSelected(
                                        msg, cid, aid, alabel,
                                        confirmationContext:
                                            confirmationContext);
                                  },
                                  onSingleSelectSubmitted:
                                      (msg, sid, oid, olabel) {
                                    c.handleSingleSelectSubmitted(
                                        msg, sid, oid, olabel);
                                  },
                                  onMultiSelectSubmitted:
                                      (msg, sid, oids, summary) {
                                    c.handleMultiSelectSubmitted(
                                        msg, sid, oids, summary);
                                  },
                                  onFileUploadSubmitted:
                                      (msg, uid, files, summary) {
                                    c.handleFileUploadSubmitted(
                                        msg, uid, files, summary);
                                  },
                                  onFormSubmitted: (msg, fid, values, summary) {
                                    c.handleFormSubmitted(
                                      msg,
                                      fid,
                                      values,
                                      summary,
                                      instructionName:
                                          AppLocalizations.of(context)
                                              .widget_formSubmitted,
                                    );
                                  },
                                  onFormDeclined: (msg, fid) {
                                    c.handleFormDeclined(msg, fid);
                                  },
                                  onPlanApprovalResponded: (msg, approved,
                                          {feedback, skippedTaskIds}) =>
                                      c.handlePlanApprovalResponded(
                                          msg, approved,
                                          feedback: feedback,
                                          skippedTaskIds: skippedTaskIds),
                                  onReply: (msg, selectedText) => c.startReply(
                                      msg,
                                      selectedText: selectedText),
                                  onAgentAvatarTap: _navigateToAgentDetailById,
                                  onScrollToMessage: _scrollToMessage,
                                  highlightedMessageId: c.highlightedMessageId,
                                  onViewTrace: (message) {
                                    final traceId = message
                                        .metadata?['trace_id'] as String?;
                                    if (traceId != null) {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => TraceDetailScreen(
                                              traceId: traceId),
                                        ),
                                      );
                                    }
                                  },
                                  onDistillInstruction: (text) =>
                                      unawaited(_openDistillEditor(text)),
                                  agentAvatarMap: c.isGroupMode
                                      ? {
                                          for (final a in c.groupAgents)
                                            if (a.avatar.isNotEmpty)
                                              a.id: a.avatar,
                                        }
                                      : (c.agentId != null &&
                                              c.agentAvatar != null &&
                                              c.agentAvatar!.isNotEmpty
                                          ? {c.agentId!: c.agentAvatar!}
                                          : const {}),
                                  isAgentOffline: !c.isAgentOnline,
                                  defaultWorkspaceUris: c.defaultWorkspaceUris,
                                  workspaceUrisByAgentId:
                                      c.workspaceUrisByAgentId,
                                  streamingListenable: c.streamingListenable,
                                  streamingScrollAnchor: _streamingScrollAnchor,
                                  scrollOffsetController:
                                      _scrollOffsetController,
                                  navIndex: navIndex,
                                ),
                            ),
                          ),
                        ),
                  if (showMinimap)
                    Positioned.fill(
                      child: ChatMessageMinimap(
                        messages: c.messages,
                        messageById: c.messageIdMap,
                        streamingIds: _streamingIdsOf(c),
                        contentListenable: c.contentListenable,
                        streamingListenable: c.streamingListenable,
                        itemPositionsListener: _itemPositionsListener,
                        olderMessagesLoading: c.olderMessagesLoading,
                        hasMoreOlderMessages:
                            c.hasMoreOlderMessagesNotifier,
                        displayIndexMemo: _chatNavIndexMemo,
                        navIndex: navIndex,
                        metadataRevision: c.messageMetadataRevision,
                        channelId: c.currentChannelId,
                        scrollActive: _mobileMinimapScrollActive,
                        onSelectEntry: (entry) =>
                            unawaited(_scrollToNavEntry(entry)),
                        onScrubEntry: _jumpToNavEntry,
                        onEngageUserScrolledUp: _engageUserScrolledUp,
                        onLoadOlder: () {
                          _engageUserScrolledUp();
                          unawaited(_maybeLoadOlderMessages(force: true));
                        },
                        isAtBottom: _streamingScrollAnchor.isAtBottom,
                      ),
                    ),
                  if (showMobileMinimap)
                    Positioned.fill(
                      child: MobileChatMessageMinimap(
                        navIndex: navIndex,
                        itemPositionsListener: _itemPositionsListener,
                        isAtBottom: _streamingScrollAnchor.isAtBottom,
                        scrollActive: _mobileMinimapScrollActive,
                        hasMoreOlderMessages:
                            c.hasMoreOlderMessagesNotifier,
                        olderMessagesLoading: c.olderMessagesLoading,
                        metadataRevision: c.messageMetadataRevision,
                        onSelectEntry: (entry) =>
                            unawaited(_scrollToNavEntry(entry)),
                        onEngageUserScrolledUp: _engageUserScrolledUp,
                        onLoadOlder: () {
                          _engageUserScrolledUp();
                          unawaited(_maybeLoadOlderMessages(force: true));
                        },
                      ),
                    ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 12,
                    child: ValueListenableBuilder<({bool visible, int unread})>(
                      valueListenable: _scrollToBottomState,
                      builder: (context, state, _) {
                        if (!state.visible) return const SizedBox.shrink();
                        return Align(
                          alignment: Alignment.bottomCenter,
                          child: _buildScrollToBottomButton(
                            unreadCount: state.unread,
                          ),
                        );
                      },
                    ),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: _controller.olderMessagesLoading,
                    builder: (context, loading, child) =>
                        loading ? child! : const SizedBox.shrink(),
                    child: const Positioned(
                      top: 8,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    ),
                  ),
                    ],
                  );
                },
              ),
            ),

            // Voice record overlay
            if (_isRecording)
              VoiceRecordOverlay(
                audioRecordingService: _audioRecordingService,
                isCancelZone: _isCancelZone,
              ),

            // 主机在等用户处理的提问 / 审批卡：停靠在输入框上方，处理完才收起。
            // 卡片状态在消息 metadata 里，外层结构快照不跟它，跟列表一样
            // 订阅 contentListenable。
            AnimatedBuilder(
              animation: _controller.contentListenable,
              builder: (context, _) {
                final docked = dockedPendingInteraction(
                  c.messages,
                  approvalIsLive: c.isApprovalCardLive,
                  channelId: c.currentChannelId,
                );
                if (docked == null) return const SizedBox.shrink();
                return PendingInteractionDock(
                  key: ValueKey(docked.message.id),
                  interaction: docked,
                  isAgentOffline: !c.isAgentOnline,
                  onActionSelected: (msg, cid, aid, alabel) {
                    final card = msg.metadata?['action_confirmation'];
                    c.handleActionSelected(
                      msg,
                      cid,
                      aid,
                      alabel,
                      confirmationContext: card is Map
                          ? card['confirmation_context'] as String?
                          : null,
                    );
                  },
                  onFormSubmitted: (msg, fid, values, summary) =>
                      c.handleFormSubmitted(
                    msg,
                    fid,
                    values,
                    summary,
                    instructionName:
                        AppLocalizations.of(context).widget_formSubmitted,
                  ),
                  onFormDeclined: (msg, fid) => c.handleFormDeclined(msg, fid),
                  onSingleSelectSubmitted: (msg, sid, oid, olabel) =>
                      c.handleSingleSelectSubmitted(msg, sid, oid, olabel),
                  onMultiSelectSubmitted: (msg, sid, oids, summary) =>
                      c.handleMultiSelectSubmitted(msg, sid, oids, summary),
                  onFileUploadSubmitted: (msg, uid, files, summary) =>
                      c.handleFileUploadSubmitted(msg, uid, files, summary),
                );
              },
            ),

            // Reply preview bar
            if (c.replyingToMessage != null &&
                !c.isViewingGroupBoundMemberSession &&
                !c.isViewingSheBoundSession)
              ChatReplyPreview(
                replyingTo: c.replyingToMessage!,
                quoteText: c.replyQuoteText,
                onCancel: () => c.cancelReply(),
              ),

            // 唯一的主机会话队列面板：只读提示与可编辑队列已合并。
            // 它自己订阅 SessionRuntimeMirror，状态一变同帧重画。
            // ValueKey 按会话区分：切换频道时展开态不串到下一个会话。
            if (!c.isViewingGroupBoundMemberSession &&
                !c.isViewingSheBoundSession)
              AnimatedBuilder(
                // 审批 / 提问停靠卡由 contentListenable 驱动，不在外层结构
                // 快照里。这里同口径重算可见性：卡片出现时强制队列面板保持
                // 单行折叠，避免三重停靠挤压消息视口。
                animation: c.contentListenable,
                builder: (context, _) {
                  final hasPendingInteraction = dockedPendingInteraction(
                        c.messages,
                        approvalIsLive: c.isApprovalCardLive,
                        channelId: c.currentChannelId,
                      ) !=
                      null;
                  return ChatQueuePanel(
                    key: ValueKey('queue_${c.currentChannelId}'),
                    items: c.messageQueue,
                    state: c.sessionState,
                    optimisticIds: c.optimisticQueueIds,
                    compactOnly: hasPendingInteraction,
                    onEdit: (id, newContent) =>
                        c.editQueuedMessage(id, newContent),
                    // 等主机 queue_ack 成功再关编辑层 / 回填输入框。
                    onEditAsync: (id, newContent) =>
                        c.editQueuedMessageAsync(id, newContent),
                    onDelete: (id) => c.removeQueuedMessage(id),
                    onMove: (id, delta) => c.moveQueuedMessage(id, delta),
                    onClearAll: () => c.clearQueuedMessages(),
                    onReorder: (id, targetIndex) =>
                        c.reorderQueuedMessage(id, targetIndex),
                    onWithdraw: (id) => c.withdrawQueuedMessage(id),
                    onWithdrawAsync: (id) => c.withdrawQueuedMessageAsync(id),
                  );
                },
              ),

            // Bound sessions (group member / She relay): input disabled +
            // jump to the linked source conversation.
            if (c.isViewingGroupBoundMemberSession)
              _buildGroupBoundSessionBar(c)
            else if (c.isViewingSheBoundSession)
              _buildSheBoundSessionBar(c)
            else
              ChatInputArea(
                key: _chatInputKey,
                messageController: _messageController,
                textFieldFocusNode: _textFieldFocusNode,
                isLoading: c.isLoading,
                isGroupMode: c.isGroupMode,
                pendingAttachments: _pendingAttachments,
                groupAgents: c.groupAgents,
                audioRecordingService: _audioRecordingService,
                isRecording: _isRecording,
                isCancelZone: _isCancelZone,
                onCancelZoneChanged: (cancel) {
                  if (!mounted || _isCancelZone == cancel) return;
                  setState(() => _isCancelZone = cancel);
                },
                onSend: _sendMessage,
                onToggleAttachmentPanel: _toggleAttachmentPanel,
                showAttachmentPanel: _showAttachmentPanel,
                onPickFile: _pickAndStageFile,
                onPickFromStorageBag: _pickFromStorageBag,
                onCreateInstruction: () =>
                    _openInstructionSet(startCreating: true),
                onManageInstructions: () => _openInstructionSet(),
                onInstructionPicked: _onInstructionPicked,
                attachedInstruction: _attachedInstruction,
                onInstructionRemoved: _removeAttachedInstruction,
                onInstructionVariablesChanged:
                    _updateAttachedInstructionVariables,
                onSendVoice: _sendVoiceMessage,
                onRemoveAttachment: _removePendingAttachment,
                onMentionPickerChanged: () {
                  if (mounted) setState(() {});
                },
                onDesktopPaste: _handleDesktopPaste,
                hasAudioModel: _agentSupportsAudio,
                // 会话模式（Peer agent 原生 mode / 规划模式）入口：会话级，
                // 换会话时输入框自行重拉（见 chat_input_area）。
                agentId: c.agentId,
                channelId: c.currentChannelId,
                onMainModelChanged: _checkSheNeedsConfig,
                slashCommands: c.agentId == null
                    ? const []
                    : c.chatService.getSlashCommandsSnapshot(c.agentId!),
                slashCommandsStream: c.agentId == null
                    ? null
                    : PeerAgentClientService.instance
                        .slashCommandsStream(c.agentId!),
                // Live resolver: read the current snapshot on every keystroke.
                // Falls back to the process-wide snapshot cache (populated by
                // any past ACP connection — including the short-lived
                // health-check connection) when no persistent connection is
                // active yet. This is what lets the "/" palette work before
                // the user has sent their first message.
                slashCommandsResolver: () {
                  if (c.agentId == null) return const [];
                  final snap =
                      c.chatService.getSlashCommandsSnapshot(c.agentId!);
                  if (snap.isNotEmpty) return snap;
                  // 进程内快照为空时退回 PeerAgentClientService 的预取缓存。
                  return PeerAgentClientService.instance
                      .getSlashCommands(c.agentId!);
                },
              ),

            // Mobile emoji picker panel (desktop uses a floating popover
            // anchored to the emoji button inside ChatInputArea).
            if (_showEmojiPicker &&
                !LayoutUtils.isDesktopLayout(context) &&
                !c.isViewingGroupBoundMemberSession &&
                !c.isViewingSheBoundSession)
              SizedBox(
                height: 250,
                child: EmojiPicker(
                  onEmojiSelected: _onEmojiSelected,
                  onBackspacePressed: _onBackspacePressed,
                  config: Config(
                    height: 250,
                    emojiViewConfig: EmojiViewConfig(
                      emojiSizeMax: 28 * (Platform.isIOS ? 1.30 : 1.0),
                      backgroundColor: Theme.of(context).colorScheme.surface,
                    ),
                    categoryViewConfig: CategoryViewConfig(
                      indicatorColor: Theme.of(context).primaryColor,
                      iconColorSelected: Theme.of(context).primaryColor,
                      backgroundColor: Theme.of(context).colorScheme.surface,
                    ),
                    searchViewConfig: const SearchViewConfig(),
                    bottomActionBarConfig:
                        const BottomActionBarConfig(enabled: false),
                  ),
                ),
              ),

            // Mobile WeChat-style "＋" attachment panel — same bottom slot
            // as the emoji picker (only one open at a time).
            if (_showAttachmentPanel &&
                !LayoutUtils.isDesktopLayout(context) &&
                !c.isViewingGroupBoundMemberSession &&
                !c.isViewingSheBoundSession)
              _buildAttachmentPanel(),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // She config helpers
  // ---------------------------------------------------------------------------

  Widget _buildGroupBoundSessionBar(ChatController c) {
    final l10n = AppLocalizations.of(context);
    final groupName = c.sourceGroupName?.trim();
    final openLabel = (groupName != null && groupName.isNotEmpty)
        ? l10n.chat_openLinkedGroupNamed(groupName)
        : l10n.chat_openLinkedGroup;

    return Material(
      color: Colors.teal.shade50,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Icon(Icons.groups_outlined,
                  size: 22, color: Colors.teal.shade700),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.chat_groupBoundInputDisabled,
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.teal.shade900,
                    height: 1.3,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => _openLinkedGroupChat(c),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.teal.shade800,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(openLabel,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(width: 2),
                    const Icon(Icons.arrow_forward, size: 16),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openLinkedGroupChat(ChatController c) async {
    final groupChannelId = c.sourceGroupChannelId;
    if (groupChannelId == null || groupChannelId.isEmpty) return;

    // sourceGroupChannelId is the exact group session this member DM is bound to.
    await c.localDatabaseService.touchChannelUpdatedAt(groupChannelId);
    if (!mounted) return;
    await _closeDrawerAndWait();
    if (!mounted) return;

    if (widget.embedded) {
      widget.onSwitchChannel?.call(groupChannelId);
      return;
    }

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => ChatScreen(channelId: groupChannelId),
      ),
    );
  }

  /// She 绑定会话的只读提示条：标识来自 She，提供跳转回 She 会话入口。
  Widget _buildSheBoundSessionBar(ChatController c) {
    final l10n = AppLocalizations.of(context);
    return Material(
      color: Colors.orange.shade50,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Icon(Icons.pets_outlined,
                  size: 22, color: Colors.orange.shade700),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.chat_sheBoundInputDisabled,
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.orange.shade900,
                    height: 1.3,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => _openLinkedSheChat(c),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.orange.shade800,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l10n.chat_openLinkedShe,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(width: 2),
                    const Icon(Icons.arrow_forward, size: 16),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openLinkedSheChat(ChatController c) async {
    final sheChannelId = c.sourceSheChannelId;
    if (sheChannelId == null || sheChannelId.isEmpty) return;

    // sourceSheChannelId 是本中转会话绑定的 She↔用户 会话。
    await c.localDatabaseService.touchChannelUpdatedAt(sheChannelId);
    if (!mounted) return;
    await _closeDrawerAndWait();
    if (!mounted) return;

    if (widget.embedded) {
      widget.onSwitchChannel?.call(sheChannelId);
      return;
    }

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => ChatScreen(channelId: sheChannelId),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // She config helpers
  // ---------------------------------------------------------------------------

  /// Check if She agent exists but has no LLM model configured yet.
  Future<void> _checkSheNeedsConfig() async {
    final agentId = widget.agentId;
    if (agentId == null || agentId != SheService.sheId) return;
    final agent =
        await _controller.localDatabaseService.getRemoteAgentById(agentId);
    if (!mounted) return;
    final needsConfig = agent != null && !sheHasMainModel(agent);
    final nextBadge = sheBackendLabel(agent, isZh: true);
    final prevBadge = sheBackendLabel(_sheAgent, isZh: true);
    final nextModel = (agent?.metadata['she_model'] as String?) ?? '';
    final prevModel = (_sheAgent?.metadata['she_model'] as String?) ?? '';
    if (needsConfig != _sheNeedsConfig ||
        nextBadge != prevBadge ||
        nextModel != prevModel) {
      setState(() {
        _sheNeedsConfig = needsConfig;
        _sheAgent = agent;
      });
    }
  }

  Future<void> _checkAgentImageSupport() async {
    final agentId = widget.agentId;
    if (agentId == null) return;
    final agent =
        await _controller.localDatabaseService.getRemoteAgentById(agentId);
    if (!mounted) return;
    final supportsImage =
        agent != null && agent.supportsModality(ModalityType.image);
    if (supportsImage != _agentSupportsImage) {
      setState(() => _agentSupportsImage = supportsImage);
    }
  }

  /// Check whether the current agent's LLM configuration supports audio input.
  Future<void> _checkAgentAudioSupport() async {
    final agentId = widget.agentId;
    if (agentId == null) return;
    final agent =
        await _controller.localDatabaseService.getRemoteAgentById(agentId);
    if (!mounted) return;
    final supportsAudio =
        agent != null && agent.supportsModality(ModalityType.audio);
    if (supportsAudio != _agentSupportsAudio) {
      setState(() => _agentSupportsAudio = supportsAudio);
    }
  }

  String _recoveryToastOwner(String requestId) =>
      'peer-turn-recovery::$requestId';

  void _replayRecoveryState() {
    if (!mounted) return;
    final channel = _controller.currentChannelId ?? widget.channelId ?? '';
    if (channel.isEmpty) return;
    for (final event
        in PeerAgentClientService.instance.recoveryStatesFor(channel)) {
      // failed 要给「回填原文」入口，recovering 让冷启动 hydrate 出来的
      // 票据也有一次提示；重放去重由服务层的 claimRecoveryToast 负责，
      // 不会每次开关页面都重弹「正在从历史记录补回」。
      if (!peerRecoveryReplayOnEnter(event.phase)) continue;
      unawaited(_onPeerRecoveryEvent(event));
    }
  }

  /// 恢复票据状态只驱动顶部瞬时提示，不往聊天历史写任何东西。
  /// 票据本身由 service 持久化并按退避周期补回，页面关掉也不受影响。
  Future<void> _onPeerRecoveryEvent(PeerTurnRecoveryEvent event) async {
    if (!mounted) return;
    final currentChannel = _controller.currentChannelId ?? widget.channelId;
    if (event.channelId.isEmpty ||
        currentChannel == null ||
        !localChannelBindsRemoteSession(
          currentChannel,
          remoteSessionIdFromChannelId(event.channelId) ?? event.channelId,
        )) {
      return;
    }
    final owner = _recoveryToastOwner(event.requestId);
    switch (event.phase) {
      case PeerTurnRecoveryPhase.recovering:
        _recoveryToastRequestIds.add(event.requestId);
        // 每张票据每进程只提示一次：票据创建、进页回放、驱动低频重放都走
        // 这里，claim 失败就直接收手，绝不「每次打开会话都弹一遍」。
        if (!PeerAgentClientService.instance
            .claimRecoveryToast(event.requestId)) {
          return;
        }
        // 期间可能有别的 toast 顶掉这条；恢复驱动会周期性重发 recovering，
        // 只有当前不再由本 owner 持有才重显，避免每次尝试都闪一下。
        if (isTopToastOwner(owner)) return;
        showTopToast(
          context,
          '连接中断，正在从历史记录补回回复…',
          icon: Icons.cloud_sync,
          color: Colors.orange,
          owner: owner,
          sticky: true,
          duration: const Duration(minutes: 1),
        );
      case PeerTurnRecoveryPhase.recovered:
        _hideRecoveryToast(event.requestId);
        await _controller.reloadMessagesFromDB();
      case PeerTurnRecoveryPhase.cancelled:
        _hideRecoveryToast(event.requestId);
      case PeerTurnRecoveryPhase.failed:
        // 冷启动只回放 failed（不会先走 recovering 去登记 owner），
        // 这里也要登记，dispose / 点回填才能按 owner 精确收起。
        _recoveryToastRequestIds.add(event.requestId);
        // 失败提示仍属于这条票据，保留 owner 跟踪。
        hideTopToast(owner: owner);
        await _controller.reloadMessagesFromDB();
        if (!mounted) return;
        showTopToast(
          context,
          peerRecoveryFailedMessage(event.reason),
          icon: Icons.wifi_off,
          color: Colors.orange,
          owner: owner,
          sticky: true,
          actionLabel: '回填原文',
          onAction: () {
            if (!mounted) return;
            // _TopToastWidget 在 onAction 返回后会自己 dismiss() 并调
            // entry.remove()；这里不能再 hideTopToast()，否则 OverlayEntry
            // 被 remove 两次会断言。只撤掉 owner 跟踪即可。
            _recoveryToastRequestIds.remove(event.requestId);
            _controller.restoreRecoveryDraft(
              event.promptContent,
              event.requestId,
              event.channelId,
            );
          },
        );
    }
  }

  void _hideRecoveryToast(String requestId) {
    if (!_recoveryToastRequestIds.remove(requestId)) return;
    hideTopToast(owner: _recoveryToastOwner(requestId));
  }

  /// 断连期间被判死的 turn 可能已在远端跑完 —— service 重连后发来的
  /// reconcile 通知（'peerId::remoteAgentId'）。匹配当前 agent 时把结果补回
  /// 对话。ShePaw 会话始终增量同步；客户端会话是否一并拉取由编辑页开关决定。
  Future<void> _onPeerReconcileRequest(String key) async {
    final agentId = widget.agentId;
    if (agentId == null) return;
    final sep = key.indexOf('::');
    if (sep <= 0) return;
    final peerId = key.substring(0, sep);
    final remoteAgentId = key.substring(sep + 2);
    final agent =
        await _controller.localDatabaseService.getRemoteAgentById(agentId);
    if (agent == null || !agent.isPeerAgent) return;
    if (agent.sourcePeerId != peerId || agent.remoteAgentId != remoteAgentId) {
      return;
    }
    if (!mounted) return;
    await _maybeSyncPeerAgent();
  }

  /// 回前台后的统一恢复入口。
  ///
  /// 先无条件做一次增量同步：本地 turn 可能已在后台被判死（或 attach 帧
  /// 没收到），但远端 transcript 已有完整回复。增量同步有游标，没变化时
  /// 不会 reload；仍在转圈但已不出字的回合再走 stranded 收尾。
  Future<void> _recoverPeerTurnOnResume() async {
    if (_resumeSyncInFlight) {
      // 当前恢复可能还卡在等重连（最长 20s）。后一次回前台不能直接丢掉，
      // 否则重连发生在两次恢复之间时，结果要等下一次触发才补上。
      _resumeSyncPending = true;
      return;
    }
    _resumeSyncInFlight = true;
    try {
      do {
        _resumeSyncPending = false;
        await _syncAndRecoverPeerTurn();
        if (!mounted) return;
      } while (_resumeSyncPending);
    } finally {
      _resumeSyncInFlight = false;
    }
  }

  Future<void> _syncAndRecoverPeerTurn() async {
    // 回前台时重放一次恢复状态：后台期间可能有别的 toast 顶掉持久提示。
    _replayRecoveryState();
    try {
      await _maybeSyncPeerAgent();
    } catch (e) {
      // 调用方是 unawaited 的生命周期回调；异常往上抛会变成未捕获异步错误。
      LoggerService().warning('resume peer sync failed: $e', tag: 'ChatScreen');
    }
    if (!mounted) return;
    if (_controller.streaming.isActive || _controller.isProcessing) {
      try {
        await _recoverStrandedPeerTurn();
      } catch (e) {
        LoggerService().warning(
          'resume peer recovery failed: $e',
          tag: 'ChatScreen',
        );
      }
    }
  }

  /// 息屏 / 断连期间被判死的 peer turn，结果可能只留在远端 transcript：
  /// 把当前会话的远端 transcript 拉回本地并刷新列表。
  ///
  /// `syncHistory` 内部会用远端 transcript 收尾仍在挂起的本地 turn
  /// （`_completeInflightTurnsFromRemoteHistory`），因此「本地 turn 仍在途、
  /// 只是 agent_done 丢了」也能自愈。
  Future<void> _recoverStrandedPeerTurn() async {
    final agentId = widget.agentId;
    final channelId = _controller.currentChannelId ?? widget.channelId;
    if (agentId == null || channelId == null || channelId.isEmpty) return;

    // 只救「页面还在转圈但已经不出字」的回合；仍在正常出字 / 思考的回合
    // 由 resume / 续传自己收尾，不能被这里的 transcript 覆盖抢跑。
    final busy = _controller.streaming.isActive || _controller.isProcessing;
    if (!busy) return;
    if (_controller.streaming.isActive &&
        _controller.streaming.activeWithin(const Duration(seconds: 20))) {
      return;
    }

    final agent =
        await _controller.localDatabaseService.getRemoteAgentById(agentId);
    if (!mounted || agent == null || !agent.isPeerAgent) return;
    final peerId = agent.sourcePeerId;
    final remoteAgentId = agent.remoteAgentId;
    if (peerId == null || remoteAgentId == null) return;
    if (!PeerConnectionManager.instance.connectedPeerIds.contains(peerId)) {
      return;
    }

    try {
      await PeerAgentClientService.instance.syncHistory(
        peerId: peerId,
        remoteAgentId: remoteAgentId,
        localAgentId: agent.id,
        agentName: _controller.agentName ?? agent.name,
        channelId: channelId,
        userId: _controller.getUserId(),
        userName: _controller.getUserName(),
      );
    } catch (e) {
      LoggerService()
          .warning('peer turn recovery failed: $e', tag: 'ChatScreen');
      return;
    }
    if (!mounted) return;
    await _controller.reloadMessagesFromDB();
  }

  /// 进页：先完成本地加载并画出一帧，再同步远端。同步不挡当前会话打开。
  Future<void> _openChatThenSyncPeerAgent() async {
    await _controller.init();
    if (!mounted) return;
    // init() 之后 currentChannelId 才解析出来，这时回放恢复票据状态才不会
    // 因为「只传了 agentId、没传 channelId」而查到空频道。
    _replayRecoveryState();
    _trackedMessageCount = _controller.messages.length;
    _refreshOtherSessionsUnread();
    // 先登记帧末回调再 scheduleFrame，避免当前没有待绘制帧时一直等不到。
    final painted = WidgetsBinding.instance.endOfFrame;
    WidgetsBinding.instance.scheduleFrame();
    await painted;
    if (!mounted) return;
    await _maybeSyncPeerAgent();
  }

  /// 进页后增量同步。ShePaw 会话始终同步；这个 agent 自己的官方终端或 IDE
  /// 会话是否同步由编辑页开关决定。
  Future<void> _maybeSyncPeerAgent() async {
    final agentId = widget.agentId;
    if (agentId == null) return;
    final agent =
        await _controller.localDatabaseService.getRemoteAgentById(agentId);
    if (agent == null || !agent.isPeerAgent) return;
    final peerId = agent.sourcePeerId;
    final remoteAgentId = agent.remoteAgentId;
    if (peerId == null || remoteAgentId == null) return;

    // Opening right after resume races the reconnect; returning here left the
    // session empty until the user reopened it.
    if (!await _waitForPeerConnected(peerId)) return;
    if (!mounted) return;

    await _runPeerAgentIncrementalSync(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      localAgentId: agentId,
      agentName: agent.name,
    );
  }

  Future<bool> _waitForPeerConnected(String peerId) async {
    final manager = PeerConnectionManager.instance;
    if (manager.connectedPeerIds.contains(peerId)) return true;
    try {
      await manager.events
          .firstWhere((event) =>
              event.peerId == peerId &&
              event.type == PeerConnectionEventType.connected)
          .timeout(const Duration(seconds: 20));
      return true;
    } catch (_) {
      return manager.connectedPeerIds.contains(peerId);
    }
  }

  /// Run agent-wide incremental sync; spinner only covers the open channel.
  Future<void> _runPeerAgentIncrementalSync({
    required String peerId,
    required String remoteAgentId,
    required String localAgentId,
    required String agentName,
  }) async {
    // init 之后 currentChannelId 才是真正打开的会话（列表没带 channelId 时
    // 也会解析到最近一条）。用它优先同步，而不是只看构造参数。
    final channelId = _controller.currentChannelId ?? widget.channelId;
    // 本地已经有记录时不再转「同步远端」：聊天已经打开，其余会话在后台补。
    final waitingOnRemote = channelId != null && _controller.messages.isEmpty;
    if (waitingOnRemote && mounted) {
      setState(() => _syncingPeerHistory = true);
    }

    try {
      await PeerAgentClientService.instance.syncAgentIncremental(
        peerId: peerId,
        remoteAgentId: remoteAgentId,
        localAgentId: localAgentId,
        agentName: agentName,
        userId: _controller.getUserId(),
        userName: _controller.getUserName(),
        prioritizeChannelId: channelId,
        onPrioritizedChannelDone: (written) async {
          if (mounted) setState(() => _syncingPeerHistory = false);
          if (written > 0 &&
              mounted &&
              channelId != null &&
              _controller.currentChannelId == channelId) {
            await _reloadMessagesAfterSync();
          }
        },
      );
    } finally {
      if (mounted && _syncingPeerHistory) {
        setState(() => _syncingPeerHistory = false);
      }
    }
  }

  /// 同步落库后的列表刷新。用户正在滑动时先挂起，等
  /// [ScrollEndNotification] 再刷——避免新内容的一次性光栅化卡在滑动中。
  Future<void> _reloadMessagesAfterSync() async {
    if (_isScrollActive) {
      _pendingHistoryReload = true;
      return;
    }
    await _controller.reloadMessagesFromDB();
  }

  /// Prefetch slash commands when opening a peer agent chat. The connect-time
  /// prefetch can time out on a cold agent-bridge (ensureCommandsWarm takes a
  /// few seconds), leaving the "/" palette empty until we retry here.
  Future<void> _ensurePeerSlashCommands() async {
    final agentId = widget.agentId;
    if (agentId == null) return;
    final agent =
        await _controller.localDatabaseService.getRemoteAgentById(agentId);
    if (agent == null || !agent.isPeerAgent) return;
    await PeerAgentClientService.instance.ensureCommandsForLocalAgent(agentId);
  }

  /// 直接打开惜宝的编辑页并滚到「运行设置」，让用户选主模型 —— 比先过一遍
  /// 详情页少点几次。
  Future<void> _openSheConfig() async {
    await _navigateToAgentDetailForEdit(section: AgentEditSection.runtime);
    // Re-check after returning from edit screen
    _checkSheNeedsConfig();
    _checkAgentAudioSupport();
    _checkAgentImageSupport();
  }

  Widget _buildSheConfigBanner() {
    final l10n = AppLocalizations.of(context);
    return Material(
      color: Colors.amber.shade50,
      child: InkWell(
        onTap: _openSheConfig,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              const Icon(Icons.settings_suggest_outlined,
                  size: 20, color: Colors.orange),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.chat_sheNoModel,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.orange.shade800,
                      ),
                    ),
                    Text(
                      l10n.chat_sheNoModelTapSettings,
                      style: TextStyle(
                          fontSize: 12, color: Colors.orange.shade700),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right,
                  size: 20, color: Colors.orange.shade600),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSheWelcomeState() {
    final l10n = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 100,
                          height: 100,
                          decoration: BoxDecoration(
                            color: Colors.orange.shade100,
                            borderRadius: BorderRadius.circular(28),
                          ),
                          child: AvatarImage(
                            avatar: (_controller.agentAvatar != null &&
                                    _controller.agentAvatar!.isNotEmpty)
                                ? _controller.agentAvatar!
                                : SheService.sheAvatar,
                            size: 100,
                            borderRadius: 28,
                            // 外层橘色容器即底板。
                            showPlate: false,
                            fallback: Text(
                              _controller.agentName?.isNotEmpty == true
                                  ? _controller.agentName![0]
                                  : '惜',
                              style: const TextStyle(fontSize: 56),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        AppLocalizations.of(context).she_name,
                        style: const TextStyle(
                            fontSize: 24, fontWeight: FontWeight.bold),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.chat_sheTagline,
                        style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 32),
                      FilledButton.icon(
                        onPressed: _openSheConfig,
                        icon: const Icon(Icons.settings_suggest_outlined),
                        label: Text(AppLocalizations.of(context)
                            .chat_sheConfigModelCta),
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.pink.shade400,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 12),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        AppLocalizations.of(context).chat_sheNeedModelHint,
                        style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _sendQuickPrompt(String prompt) {
    _messageController.text = prompt;
    _sendMessage();
  }

  Widget _buildEmptyState() {
    final isShe = widget.agentId == SheService.sheId;
    final isZh = Localizations.localeOf(context).languageCode == 'zh';
    final scheme = Theme.of(context).colorScheme;
    final badge = isShe ? sheBackendLabel(_sheAgent, isZh: isZh) : null;
    final quickPrompts = isShe && !_sheNeedsConfig
        ? (isZh
            ? const [
                '帮我做一个「每日待办」手机轻应用，支持添加和勾选',
                '看看我这台电脑上有哪些可用的 Agent 引擎',
                '帮我把今天的待办清单整理并存进储物袋',
              ]
            : const [
                'Build a daily todo mini-app I can preview on my phone',
                'Check which local agent engines are ready on my host',
                'Organize my tasks for today and save them to my pouch',
              ])
        : const <String>[];

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: AppColors.avatarPlateFor(Theme.of(context).brightness),
                  borderRadius: BorderRadius.circular(20),
                ),
                alignment: Alignment.center,
                child: _controller.agentAvatar != null &&
                        _controller.agentAvatar!.length > 2
                    ? AvatarImage(
                        avatar: _controller.agentAvatar!,
                        size: 80,
                        borderRadius: 20,
                        fallback: Text(
                          _controller.agentName?.isNotEmpty == true
                              ? _controller.agentName![0]
                              : 'A',
                          style: const TextStyle(fontSize: 56),
                        ),
                      )
                    : Text(
                        _controller.agentAvatar ??
                            (_controller.agentName?.isNotEmpty == true
                                ? _controller.agentName![0]
                                : 'A'),
                        style: const TextStyle(fontSize: 56),
                      ),
              ),
              const SizedBox(height: 16),
              Text(
                _controller.agentName ??
                    AppLocalizations.of(context).chat_agentFallbackName,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              if (badge != null) ...[
                const SizedBox(height: 8),
                InkWell(
                  onTap: _openSheConfig,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.auto_awesome,
                            size: 14, color: scheme.onPrimaryContainer),
                        const SizedBox(width: 6),
                        Text(
                          badge,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.tune,
                            size: 13, color: scheme.onPrimaryContainer),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                AppLocalizations.of(context).chat_emptyStart,
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              if (quickPrompts.isNotEmpty) ...[
                const SizedBox(height: 20),
                ...quickPrompts.map(
                  (prompt) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () => _sendQuickPrompt(prompt),
                        style: OutlinedButton.styleFrom(
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.bolt_outlined,
                                size: 16, color: scheme.primary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                prompt,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                            Icon(Icons.arrow_forward_ios,
                                size: 12, color: scheme.outline),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScrollToBottomButton({required int unreadCount}) {
    final isStreaming = _controller.streamingMessageId != null ||
        _controller.groupStreamingMessageIds.isNotEmpty;
    return GestureDetector(
      onTap: _jumpToBottom,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.15),
                blurRadius: 8,
                offset: const Offset(0, 2)),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isStreaming) ...[
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(width: 6),
            ],
            if (unreadCount > 0) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                    color: Theme.of(context).primaryColor,
                    borderRadius: BorderRadius.circular(10)),
                child: Text(
                  unreadCount > 99 ? '99+' : '$unreadCount',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 4),
            ],
            Icon(Icons.keyboard_arrow_down,
                size: 20,
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

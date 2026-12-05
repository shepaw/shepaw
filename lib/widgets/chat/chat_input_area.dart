import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/acp_protocol.dart';
import '../../models/instruction_message.dart';
import '../../models/instruction_set.dart';
import '../../models/mention_entry.dart';
import '../../models/agent_scenario_models.dart';
import '../../models/model_definition.dart';
import '../../models/pending_attachment.dart';
import '../../models/remote_agent.dart';
import '../../peer/host_she_turn.dart';
import '../../storage/pouch_login_keeper.dart';
import '../../peer/engine_session_modes.dart';
import '../../peer/services/peer_agent_client_service.dart';
import 'cursor_model_panel.dart';
import '../../peer/services/peer_connection.dart'
    show PeerConnectionEvent, PeerConnectionEventType;
import '../../peer/services/peer_connection_manager.dart';
import '../../screens/image_viewer_screen.dart';
import '../../screens/model_management_screen.dart';
import '../../services/agent_metadata_builder.dart';
import '../../services/audio_recording_service.dart';
import '../../services/instruction_set_service.dart';
import '../../services/local_database_service.dart';
import '../../services/model_registry.dart';
import '../../services/remote_agent_service.dart';
import '../../services/session/session_slash_commands.dart';
import '../../service_locator.dart' show getIt;
import '../../utils/layout_utils.dart';
import '../../l10n/app_localizations.dart';
import '../../services/error_handler_service.dart';
import '../../theme/app_theme.dart';
import '../model_icon.dart';
import 'slash_command_picker.dart';

/// 模型 / 会话模式弹出列表的尺寸：保留 Material 默认宽度，限制高度以便长列表滚动。
const _kComposerChoiceMenuConstraints = BoxConstraints(
  minWidth: 2.0 * 56.0,
  maxWidth: 5.0 * 56.0,
  maxHeight: 280,
);

/// 从待发送附件里抽出图片，并给出 [tappedId] 在这组图片中的下标。
///
/// 非图片不占下标。点到的不是图片，或列表里没有这张图时返回 null。
({List<ImageGalleryItem> images, int index})? pendingImageGallery(
  List<PendingAttachment> attachments,
  String tappedId,
) {
  final images = <ImageGalleryItem>[];
  var index = -1;
  for (final item in attachments) {
    if (item.type != PendingAttachmentType.image) continue;
    if (item.id == tappedId) index = images.length;
    images.add(ImageGalleryItem(file: item.file, title: item.fileName));
  }
  if (index < 0) return null;
  return (images: images, index: index);
}

/// 设备连上或断开时重拉模式和模型。第一次加载完成前 [loadedPeerId] 还是 null，
/// 这时的事件直接忽略，加载流程自己会读当前连接状态。
bool chatInputShouldReloadPeerControls({
  required String? loadedPeerId,
  required String eventPeerId,
  required PeerConnectionEventType type,
}) {
  if (loadedPeerId == null || loadedPeerId != eventPeerId) return false;
  return type == PeerConnectionEventType.connected ||
      type == PeerConnectionEventType.disconnected;
}

/// The chat input area widget (supports both desktop and mobile layouts).
///
/// Handles:
/// - Text input with desktop/mobile layouts
/// - Voice recording (mobile: hold to talk)
/// - Pending attachment previews
/// - @mention picker for group mode
/// - Emoji picker toggle
/// - Enter key handling (send / mention confirm)
class ChatInputArea extends StatefulWidget {
  final TextEditingController messageController;
  final FocusNode textFieldFocusNode;
  final bool isLoading;
  final bool isGroupMode;
  final List<PendingAttachment> pendingAttachments;
  final List<RemoteAgent> groupAgents;
  final AudioRecordingService audioRecordingService;
  final bool isRecording;
  final bool isCancelZone;

  /// Finger moved far enough up during hold-to-talk to cancel on release.
  final ValueChanged<bool>? onCancelZoneChanged;
  final VoidCallback onSend;

  /// Mobile: toggles the WeChat-style attachment panel (grid of emoji /
  /// album / camera / file / storage-bag / instruction actions).
  final VoidCallback onToggleAttachmentPanel;

  /// Whether the mobile attachment panel is currently open. Drives the
  /// "+" button icon — shown as a keyboard icon while the panel is open.
  final bool showAttachmentPanel;

  /// Desktop attachment popover actions (mobile uses the attachment panel
  /// rendered by the parent screen).
  final VoidCallback onPickFile;
  final VoidCallback onPickFromStorageBag;
  final VoidCallback? onSendVoice;
  final ValueChanged<PendingAttachment> onRemoveAttachment;
  final VoidCallback? onMentionPickerChanged;

  /// Desktop-only: called when user pastes from clipboard and it contains
  /// image bytes or file paths. Return true if the paste was handled
  /// (so TextField's default paste is suppressed).
  final Future<bool> Function()? onDesktopPaste;

  /// Whether the configured LLM supports audio/voice input.
  /// When false, the voice mode toggle button is hidden.
  final bool hasAudioModel;

  /// Available slash commands for the "/" palette. When empty, the palette
  /// never appears. Combined with [slashCommandsStream] — the stream fires
  /// whenever the agent pushes `agent.commands.changed` so the list can
  /// update without a reconnect.
  final List<SlashCommandInfo> slashCommands;
  final Stream<List<SlashCommandInfo>>? slashCommandsStream;

  /// On-demand resolver for the live slash-command list. If set, this is
  /// called every time the user types `/`, so the palette sees the current
  /// snapshot even if the parent widget's build didn't happen to coincide
  /// with the agent's `agent.commands.changed` notification. This is the
  /// robust path for the "first launch" race where the ACP connection is
  /// created lazily after screen entry and the parent doesn't immediately
  /// rebuild when it becomes available.
  final List<SlashCommandInfo> Function()? slashCommandsResolver;

  /// 当前会话所属 agent（单聊）。用于按会话读取 / 切换上游会话模式
  /// （Peer agent 的原生 mode，如 Claude Code 的 plan）——真值在上游引擎，
  /// 本地不落库（见 docs/group_mode_control_decision.md §5.1.3b）。
  final String? agentId;

  /// 当前会话 id：切模式时按会话下发（sessionId = psess_ 解码值 ?? 本身）。
  final String? channelId;

  /// 输入框里换了主模型（或新加一条并选中）之后调用。
  final VoidCallback? onMainModelChanged;

  /// 指令下拉里点「新增指令」时调用，由父级跳到指令管理页（新建态）。
  /// 为空则不显示指令入口。
  final VoidCallback? onCreateInstruction;

  /// 「管理全部指令」入口；为空则不显示。
  final VoidCallback? onManageInstructions;

  /// 指令下拉 / `/` 面板选中一条时调用。父级默认挂胶囊，
  /// `send_on_select=true` 的内置沉淀指令才直接发送。
  final ValueChanged<InstructionSet>? onInstructionPicked;

  /// 当前挂在输入框上方的指令胶囊（由父级按会话草稿持有）。
  final AttachedInstruction? attachedInstruction;

  /// 点胶囊 `×`。
  final VoidCallback? onInstructionRemoved;

  /// 内联变量表单改动：父级写回草稿胶囊，发送时再展开正文快照。
  final ValueChanged<Map<String, String>>? onInstructionVariablesChanged;

  const ChatInputArea({
    super.key,
    required this.messageController,
    required this.textFieldFocusNode,
    required this.isLoading,
    required this.isGroupMode,
    required this.pendingAttachments,
    required this.groupAgents,
    required this.audioRecordingService,
    required this.isRecording,
    required this.isCancelZone,
    this.onCancelZoneChanged,
    required this.onSend,
    required this.onToggleAttachmentPanel,
    required this.showAttachmentPanel,
    required this.onPickFile,
    required this.onPickFromStorageBag,
    this.onSendVoice,
    required this.onRemoveAttachment,
    this.onMentionPickerChanged,
    this.onDesktopPaste,
    this.hasAudioModel = false,
    this.slashCommands = const [],
    this.slashCommandsStream,
    this.slashCommandsResolver,
    this.agentId,
    this.channelId,
    this.onMainModelChanged,
    this.onCreateInstruction,
    this.onManageInstructions,
    this.onInstructionPicked,
    this.attachedInstruction,
    this.onInstructionRemoved,
    this.onInstructionVariablesChanged,
  });

  @override
  State<ChatInputArea> createState() => ChatInputAreaState();
}

class ChatInputAreaState extends State<ChatInputArea> {
  bool _isVoiceMode = false;
  bool _hasText = false;

  // Mention picker state
  bool _showMentionPicker = false;
  String _mentionQuery = '';
  int _mentionTriggerOffset = -1;
  int _mentionSelectedIndex = 0;
  // Sub-menu state: null = first-level, non-null = showing sub-menu for that index
  int? _mentionSubMenuIndex;
  int _mentionSubMenuSelectedIndex = 0; // 0 = Notify, 1 = CC Only
  final ScrollController _mentionScrollController = ScrollController();
  // Guard to suppress _detectMentionTrigger while inserting mention text
  bool _insertingMention = false;

  // Structured mention state
  final List<MentionEntry> _pendingMentions = [];
  List<MentionEntry> get currentMentions => List.unmodifiable(_pendingMentions);

  bool get showMentionPicker => _showMentionPicker;

  // Slash command palette state (mirrors the mention picker).
  bool _showSlashPicker = false;
  String _slashQuery = '';
  int _slashTriggerOffset = -1;
  int _slashSelectedIndex = 0;
  final ScrollController _slashScrollController = ScrollController();
  late List<SlashCommandInfo> _slashCommands;
  StreamSubscription<List<SlashCommandInfo>>? _slashCommandsSub;
  StreamSubscription<PeerConnectionEvent>? _peerConnSub;
  StreamSubscription<({String agentId, String kind})>? _metaSub;
  StreamSubscription<void>? _reloginSub;
  StreamSubscription<void>? _peerListSub;

  List<SlashCommandInfo> get _effectiveSlashCommands =>
      ShepawSessionSlashCommands.merge(
        _slashCommands,
        isGroup: widget.isGroupMode,
      );

  // Desktop WeChat-style floating emoji / attachment popovers.
  // Anchored via the toolbar button's global rect on the root Overlay so the
  // panel isn't clipped / buried by the desktop conversation list (the chat
  // lives inside a nested Navigator Overlay on the right panel).
  final GlobalKey _emojiButtonKey = GlobalKey();
  final Object _emojiTapGroup = Object();
  OverlayEntry? _emojiOverlay;
  bool _desktopEmojiOpen = false;

  final GlobalKey _attachmentButtonKey = GlobalKey();
  final Object _attachmentTapGroup = Object();
  OverlayEntry? _attachmentOverlay;
  bool _desktopAttachmentOpen = false;

  // ── 会话模式（Peer agent 的原生 mode）──
  // 只有 Peer 接入的 agent 有上游 mode 可切，本地 agent / 群聊整个入口不
  // 出现。列表与当前值先读本地缓存（没有则退回引擎目录），在线时再刷新。
  // 切换走 setMode —— agent 级，存在主机（主机的 set_mode 不读 session_id）。
  final GlobalKey _modeChipKey = GlobalKey();
  List<PeerAgentMode> _sessionModes = const [];
  String? _currentSessionMode;
  String? _peerId;
  String? _remoteAgentId;

  /// 进入规划模式前的档位，Shift+Tab 再按一次时用它切回。
  String? _modeBeforePlan;
  bool _sessionModeSetting = false;

  /// 会话切换时作废在途的拉取（fetchModes 最长 15s），避免旧会话的结果
  /// 覆盖新会话的 chip。
  int _controlsToken = 0;

  /// 对端不在线：模式 / 模型 chip 仍显示缓存，但不能切换。
  bool _peerControlsOffline = false;

  bool get _sessionModeAvailable => _sessionModes.isNotEmpty;

  bool get _planModeActive =>
      (_currentSessionMode ?? '').toLowerCase() == 'plan';

  // ── 模型（§5.1.6 / §6 #8）──
  // 两类 agent 的数据来源不同：
  // - 本地 agent → `metadata['main_model_id']` + ModelRegistry（可「添加模型」）
  // - Peer agent → 上游 `fetchModels` / `setModel`。先显示缓存；
  //   switchable == false 时只展示当前模型。
  final GlobalKey _mainModelChipKey = GlobalKey();
  final GlobalKey _instructionChipKey = GlobalKey();
  ModelDefinition? _mainModelDef;
  bool _mainModelAvailable = false;

  /// 主机惜宝：菜单由主机返回（直连 API 时为储物袋名单，启用本机引擎时为该引擎可用模型）。
  bool _hostSheModel = false;

  /// 主机惜宝当前是否启用了本机第三方引擎（true 时模型切换走 `agent_models_set_req`，不显示添加 API 模型入口）。
  bool _hostSheEngineModel = false;

  /// 电脑把储物袋里的模型名补上时，避免同一次打开补两遍。
  bool _sheCatalogMigrating = false;
  List<PeerAgentModel> _peerModels = const [];
  String? _currentPeerModel;

  /// 对端声明模型在电脑上配置，App 不能切换。缺省可切换。
  bool _peerModelsSwitchable = true;
  bool _modelSetting = false;

  /// Agent 级模型参数覆盖，例如 `fast: false`。空表示跟随模型默认值。
  Map<String, String> _peerModelOptionValues = const {};
  bool _fastSetting = false;
  CursorModelPanelHandle? _modelPanel;

  /// 本地 agent 未配置模型、或 Peer agent 上游没给列表 → 入口都不出现。
  bool get _modelEntryAvailable =>
      _mainModelAvailable || _peerModels.isNotEmpty;

  /// 主模型菜单里的「添加模型」哨兵值。
  static const _addModelSentinel = '__add_model__';
  static const _addInstructionSentinel = '__add_instruction__';
  static const _manageInstructionSentinel = '__manage_instructions__';

  /// 指令集摘要缓存。点开菜单时先用它出菜单，再后台刷新，
  /// 避免每次点击都现扫储物袋导致明显卡顿。
  List<InstructionSet>? _instructionSummaries;
  String? _instructionCacheKey;
  int _instructionCacheRevision = -1;
  Future<List<InstructionSet>>? _instructionPrefetch;
  int _instructionLoadSeq = 0;
  bool _handlingInstructionServiceChange = false;

  /// 纯 SQLite 读缓存的「零网络」菜单快照。点按路径只读这份内存列表，
  /// 绝不 await `instructions.list`（坏网络下它可能 30s 才超时）。
  /// 权威名单仍由 [_loadInstructionSummaries] 后台刷新进 [_instructionSummaries]。
  List<InstructionSet> _localInstructionSummaries = const <InstructionSet>[];
  Future<void>? _instructionPrimeTask;
  int _instructionPrimeSeq = 0;

  /// 当前 Agent 的 Hub 侧 id：菜单分组 / 取正文都用同一份，预热时算好，
  /// 点开菜单不再为它 await 数据库。
  String? _instructionViewerAgentId;

  /// 摘要加载在飞时又收到 changed：记一次 missed wakeup，load 的
  /// `whenComplete` 后立刻再跑一次 `force:true`，绝不把旧名单当成最新。
  bool _pendingInstructionRefresh = false;

  @visibleForTesting
  List<InstructionSet>? get debugInstructionSummaries => _instructionSummaries;

  @visibleForTesting
  List<InstructionSet> get debugLocalInstructionSummaries =>
      _localInstructionSummaries;

  @visibleForTesting
  Future<void> get debugInstructionPrime =>
      _instructionPrimeTask ?? Future<void>.value();

  @visibleForTesting
  int get debugInstructionCacheRevision => _instructionCacheRevision;

  @visibleForTesting
  String? get debugInstructionCacheKey => _instructionCacheKey;

  @visibleForTesting
  bool get debugPendingInstructionRefresh => _pendingInstructionRefresh;

  /// 指令胶囊里的变量输入框。用户填完前不会展开进 content_snapshot。
  final Map<String, TextEditingController> _instructionVariableControllers = {};

  /// 当前指令视图作用域：单聊按 Agent 过滤，群聊只看公共指令。
  ///
  /// 带上数据版本：别的页面 / CLI 改过指令后，旧缓存立即失效。
  String get _instructionScopeKey {
    return widget.isGroupMode ? 'group' : 'dm:${widget.agentId ?? ''}';
  }

  String get _instructionViewerKey =>
      '$_instructionScopeKey@${InstructionSetService.instance.revision}';

  String? get _effectiveFast => PeerModelsList(
        models: _peerModels,
        current: _currentPeerModel,
        optionValues: _peerModelOptionValues,
      ).effectiveOption('fast');

  @override
  void initState() {
    super.initState();
    _hasText = widget.messageController.text.isNotEmpty;
    widget.messageController.addListener(_onTextChanged);
    _slashCommands = widget.slashCommands;
    _slashCommandsSub = widget.slashCommandsStream?.listen((next) {
      if (!mounted) return;
      final wasEmpty = _slashCommands.isEmpty;
      setState(() {
        _slashCommands = next;
      });
      // First-launch race fix: if the user already typed "/" before the
      // agent's command list arrived, `_detectSlashTrigger` bailed out on
      // an empty list and left the picker dismissed. Re-run it now so
      // the palette opens against the text the user already has in the
      // input, instead of forcing them to type another key.
      if (wasEmpty && next.isNotEmpty && !_showSlashPicker) {
        _detectSlashTrigger();
      }
    });
    unawaited(_loadAgentControls());
    _syncInstructionVariableControllers(widget.attachedInstruction);
    if (_instructionEntryAvailable) {
      // 本地快照先上屏（纯 SQLite），Hub 名单后台对齐；两者互不阻塞。
      _primeInstructionSnapshot();
      unawaited(_loadInstructionSummaries());
    }
    InstructionSetService.instance.addListener(_onInstructionServiceChanged);
    _peerConnSub =
        PeerConnectionManager.instance.events.listen(_onPeerConnectionEvent);
    _metaSub =
        PeerAgentClientService.instance.metaChanged.listen(_onPeerMetaChanged);
    // 主机重启后旧登录作废。模型请求被丢掉时，登录恢复后要再要一次。
    _reloginSub = PouchLoginKeeper.instance.relogged.listen((_) {
      if (!mounted) return;
      unawaited(_loadAgentControls());
      // 重新登录后储物袋里的指令才是权威，SQLite 快照不能再拿来出菜单。
      _instructionSummaries = null;
      _instructionCacheKey = null;
      _instructionCacheRevision = -1;
      _instructionPrefetch = null;
      if (_instructionEntryAvailable) {
        // 换袋子后重读新库的本地快照，避免把上一只袋子的指令留在菜单里。
        _localInstructionSummaries = const <InstructionSet>[];
        _primeInstructionSnapshot();
        unawaited(_loadInstructionSummaries());
      }
    });
    // 手机刚登录时，惜宝还是本机那一行，模型注册表是空的。主机名单写回来
    // 之后她才变成主机惜宝，这里再要一次储物袋里的模型。
    _peerListSub = PeerConnectionManager.instance.peerListChanged.listen((_) {
      if (!mounted || _hostSheModel || _modelSetting) return;
      unawaited(_loadAgentControls());
    });
  }

  @override
  void dispose() {
    _modelPanel?.close();
    _removeDesktopEmojiOverlay(updateState: false);
    _removeDesktopAttachmentOverlay(updateState: false);
    widget.messageController.removeListener(_onTextChanged);
    _mentionScrollController.dispose();
    _slashScrollController.dispose();
    for (final controller in _instructionVariableControllers.values) {
      controller.dispose();
    }
    _instructionVariableControllers.clear();
    InstructionSetService.instance.removeListener(_onInstructionServiceChanged);
    _slashCommandsSub?.cancel();
    _peerConnSub?.cancel();
    _metaSub?.cancel();
    _reloginSub?.cancel();
    _peerListSub?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(ChatInputArea oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.attachedInstruction, widget.attachedInstruction)) {
      _syncInstructionVariableControllers(widget.attachedInstruction);
    }
    // If audio support was removed, exit voice mode automatically.
    if (!widget.hasAudioModel && _isVoiceMode) {
      setState(() => _isVoiceMode = false);
    }
    if (!identical(oldWidget.slashCommands, widget.slashCommands)) {
      final wasEmpty = _slashCommands.isEmpty;
      _slashCommands = widget.slashCommands;
      if (wasEmpty && _slashCommands.isNotEmpty && !_showSlashPicker) {
        _detectSlashTrigger();
      }
    }
    if (!identical(oldWidget.slashCommandsStream, widget.slashCommandsStream)) {
      _slashCommandsSub?.cancel();
      _slashCommandsSub = widget.slashCommandsStream?.listen((next) {
        if (!mounted) return;
        final wasEmpty = _slashCommands.isEmpty;
        setState(() {
          _slashCommands = next;
        });
        if (wasEmpty && next.isNotEmpty && !_showSlashPicker) {
          _detectSlashTrigger();
        }
      });
    }
    if (oldWidget.agentId != widget.agentId) {
      // 换了 agent：旧 agent 的模式与模型不再适用，清空后重拉。
      _sessionModes = const [];
      _currentSessionMode = null;
      _modeBeforePlan = null;
      _peerId = null;
      _remoteAgentId = null;
      _mainModelDef = null;
      _mainModelAvailable = false;
      _hostSheModel = false;
      _hostSheEngineModel = false;
      _peerModels = const [];
      _currentPeerModel = null;
      _peerModelsSwitchable = true;
      _peerModelOptionValues = const {};
      _fastSetting = false;
      _modelPanel?.close();
      _peerControlsOffline = false;
      unawaited(_loadAgentControls());
    } else if (oldWidget.channelId != widget.channelId) {
      // 同一 agent 内新建或切换会话：模型与模式目录均为 agent 级（scope: agent），
      // 保留内存里已就绪的列表和选中项以实现 0ms 瞬时可用，后台静默校验更新。
      _modeBeforePlan = null;
      _modelPanel?.close();
      unawaited(_loadAgentControls());
    }
    if (oldWidget.isGroupMode != widget.isGroupMode ||
        oldWidget.agentId != widget.agentId) {
      // 可见范围变了，旧摘要不再适用。
      _instructionSummaries = null;
      _instructionCacheKey = null;
      _instructionCacheRevision = -1;
      _instructionPrefetch = null;
      _instructionViewerAgentId = null;
      // 旧 Agent 的私有指令绝不能出现在新作用域的菜单里。
      _localInstructionSummaries = const <InstructionSet>[];
      if (_instructionEntryAvailable) {
        _primeInstructionSnapshot();
        unawaited(_loadInstructionSummaries());
      }
    }
  }

  void _onTextChanged() {
    final newHasText = widget.messageController.text.isNotEmpty;
    if (newHasText != _hasText) {
      setState(() {
        _hasText = newHasText;
      });
    }
    if (!newHasText) {
      _pendingMentions.clear();
    } else {
      _syncMentionsWithText();
    }
    if (widget.isGroupMode && !_insertingMention) {
      _detectMentionTrigger();
    }
    if (!_insertingMention) {
      _detectSlashTrigger();
    }
  }

  void _syncMentionsWithText() {
    final text = widget.messageController.text;
    _pendingMentions.removeWhere((m) =>
        m.id == 'all' ? !text.contains('@all') : !text.contains('@${m.name}'));
  }

  bool get _canSend =>
      _hasText ||
      widget.pendingAttachments.isNotEmpty ||
      widget.attachedInstruction != null;

  String _composerHint(AppLocalizations l10n) =>
      widget.attachedInstruction != null
          ? l10n.chat_instructionPillHint
          : (_planModeActive ? l10n.chat_planModeHint : l10n.chat_messageHint);

  /// `_detectSlashTrigger` 可能在首帧前被 stream 回调触发，不能依赖
  /// `AppLocalizations.of(context)` 的 InheritedWidget 已挂载。
  AppLocalizations _localized() {
    final code = Localizations.maybeLocaleOf(context)?.languageCode;
    return lookupAppLocalizations(Locale(code == 'en' ? 'en' : 'zh'));
  }

  String get _instructionGroupLabel => _localized().chat_instructionGroup;

  // ---------------------------------------------------------------------------
  // Session mode（Peer agent 的原生 mode / 规划模式）
  // ---------------------------------------------------------------------------

  /// 本会话对应的上游 sessionId：已同步的远端会话用 `psess_` 前缀解码，
  /// 其余会话直接把 channelId 当 sessionId —— 与发送时的取法一致
  /// （agent_messaging_service）。
  String? get _sessionIdForMode {
    final cid = widget.channelId;
    if (cid == null || cid.isEmpty) return null;
    return remoteSessionIdFromChannelId(cid) ?? cid;
  }

  /// 拉取输入框两个入口的数据：Peer agent → 会话模式；本地 agent → 主模型
  /// （§5.1.6）。群聊两个入口都不显示（作用于谁未定，§6 #4）。
  Future<void> _loadAgentControls() async {
    final agentId = widget.agentId;
    if (widget.isGroupMode || agentId == null || agentId.isEmpty) return;
    if (!getIt.isRegistered<LocalDatabaseService>()) return;
    final token = ++_controlsToken;
    RemoteAgent? agent;
    try {
      agent = await getIt<LocalDatabaseService>().getRemoteAgentById(agentId);
    } catch (_) {
      return;
    }
    if (!mounted || token != _controlsToken || agent == null) return;
    if (relaysHostSheTurn(agent)) {
      await _loadHostSheModels(agent, token);
      if (!mounted || token != _controlsToken) return;
      // 主机惜宝的确认模式（只规划 / 稳妥 / 默认 / 放手）也走同一个模式入口。
      await _refreshHostSheSessionModes(agent, token);
      return;
    }
    if (chatUsesRegistryMainModel(agent)) {
      _readMainModel(agent);
      return;
    }
    if (agent.isPeerAgent) {
      await _showCachedPeerControls(agent, token);
      if (!mounted || token != _controlsToken) return;
      final peerId = agent.sourcePeerId;
      final remoteAgentId = agent.remoteAgentId;
      if (peerId == null || remoteAgentId == null) return;
      if (!PeerConnectionManager.instance.connectedPeerIds.contains(peerId)) {
        return;
      }
      await Future.wait([
        _refreshSessionModes(agent, token),
        _refreshPeerModels(agent, token),
      ]);
    }
  }

  void _onPeerConnectionEvent(PeerConnectionEvent event) {
    if (!mounted) return;
    if (!chatInputShouldReloadPeerControls(
      loadedPeerId: _peerId,
      eventPeerId: event.peerId,
      type: event.type,
    )) {
      return;
    }
    unawaited(_loadAgentControls());
  }

  void _onPeerMetaChanged(({String agentId, String kind}) event) {
    if (!mounted) return;
    final localId = widget.agentId;
    if (localId == null || localId.isEmpty) return;
    if (event.agentId != localId && event.agentId != _remoteAgentId) return;
    if (event.kind != PeerAgentMetaKind.models &&
        event.kind != PeerAgentMetaKind.modes) {
      return;
    }
    if (_modelSetting || _sessionModeSetting || _fastSetting) return;
    unawaited(_reloadPeerControlsFromCache());
  }

  /// 别的设备改了模式或模型。只重读缓存，并用 [_controlsToken] 丢掉过期结果。
  Future<void> _reloadPeerControlsFromCache() async {
    final token = _controlsToken;
    final agentId = widget.agentId;
    if (agentId == null || agentId.isEmpty) return;
    if (!getIt.isRegistered<LocalDatabaseService>()) return;
    RemoteAgent? agent;
    try {
      agent = await getIt<LocalDatabaseService>().getRemoteAgentById(agentId);
    } catch (_) {
      return;
    }
    if (!mounted || token != _controlsToken || agent == null) return;
    if (relaysHostSheTurn(agent)) {
      final agentUsesEngine = sheUsesLocalEngine(agent);
      PeerModelsList? cached;
      try {
        cached =
            await PeerAgentClientService.instance.cachedModels(agent.id);
      } catch (_) {}
      if (!mounted || token != _controlsToken) return;
      if (cached != null) {
        final models = cached;
        setState(() {
          _hostSheModel = true;
          _hostSheEngineModel = models.backendKind != null
              ? models.isEngineBackend
              : agentUsesEngine;
          _mainModelAvailable = true;
          _peerModels = models.models;
          _currentPeerModel = models.current;
          _peerModelsSwitchable = models.switchable;
          _peerModelOptionValues = models.optionValues;
        });
        return;
      }
      await _refreshPeerModels(agent, token);
      return;
    }
    if (chatUsesRegistryMainModel(agent)) {
      _readMainModel(agent);
      return;
    }
    if (!agent.isPeerAgent) return;
    await _showCachedPeerControls(agent, token);
  }

  /// 先把上次的模式和模型画出来。模型没有缓存（或缓存是空列表）时不显示入口。
  /// 离线时两个入口都保留上次的值，但不能切换。
  Future<void> _showCachedPeerControls(RemoteAgent agent, int token) async {
    final peerId = agent.sourcePeerId;
    final remoteAgentId = agent.remoteAgentId;
    if (peerId == null || remoteAgentId == null) return;
    final catalog = catalogModesList(agent.metadata['engine'] as String?);
    PeerModesList? cachedModes;
    PeerModelsList? cachedModels;
    try {
      final client = PeerAgentClientService.instance;
      cachedModes = await client.cachedModes(agent.id);
      cachedModels = await client.cachedModels(agent.id);
    } catch (_) {}
    if (!mounted || token != _controlsToken) return;
    final connected =
        PeerConnectionManager.instance.connectedPeerIds.contains(peerId);
    final modes = (cachedModes != null && cachedModes.modes.isNotEmpty)
        ? cachedModes
        : catalog;
    setState(() {
      _peerId = peerId;
      _remoteAgentId = remoteAgentId;
      _peerControlsOffline = !connected;
      _sessionModes = modes.modes;
      _currentSessionMode = modes.current ?? catalog.current;
      if (cachedModels != null && cachedModels.models.isNotEmpty) {
        _peerModels = cachedModels.models;
        _currentPeerModel = cachedModels.current;
        _peerModelsSwitchable = cachedModels.switchable;
        _peerModelOptionValues = cachedModels.optionValues;
      } else if (_peerModels.isEmpty) {
        _peerModels = const [];
        _currentPeerModel = null;
        _peerModelsSwitchable = true;
        _peerModelOptionValues = const {};
      }
    });
  }

  /// 拉到了返回 true。超时或没发出时不改当前显示。
  Future<bool> _refreshPeerModels(RemoteAgent agent, int token) async {
    final peerId = agent.sourcePeerId;
    final remoteAgentId = relaysHostSheTurn(agent)
        ? hostSheTurnAgentId(agent)
        : agent.remoteAgentId;
    if (peerId == null || remoteAgentId == null || remoteAgentId.isEmpty) {
      return false;
    }
    final outcome = await PeerAgentClientService.instance.fetchModelsResult(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      sessionId: _sessionIdForMode,
    );
    if (!mounted || token != _controlsToken) return false;
    if (!outcome.completed) return false;
    setState(() {
      _peerModels = outcome.list.models;
      _currentPeerModel = outcome.list.current;
      _peerModelsSwitchable = outcome.list.switchable;
      _peerModelOptionValues = outcome.list.optionValues;
      if (_hostSheModel) {
        _hostSheEngineModel = outcome.list.backendKind != null
            ? outcome.list.isEngineBackend
            : sheUsesLocalEngine(agent);
      }
    });
    return true;
  }

  Future<void> _refreshSessionModes(RemoteAgent agent, int token) async {
    final peerId = agent.sourcePeerId;
    final remoteAgentId = agent.remoteAgentId;
    if (peerId == null || remoteAgentId == null) return;
    final catalog = catalogModesList(agent.metadata['engine'] as String?);
    final outcome = await PeerAgentClientService.instance.fetchModesResult(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      sessionId: _sessionIdForMode,
    );
    if (!mounted || token != _controlsToken) return;
    if (!outcome.completed) return;
    final live = outcome.list.modes.isNotEmpty ? outcome.list : catalog;
    setState(() {
      _sessionModes = live.modes;
      _currentSessionMode = live.current ?? catalog.current;
    });
  }

  /// 主机惜宝的模式：用 `agent_modes_req`，`session_id` 就是当前频道。
  Future<void> _refreshHostSheSessionModes(RemoteAgent agent, int token) async {
    final peerId = agent.sourcePeerId;
    final remoteAgentId = hostSheTurnAgentId(agent);
    if (peerId == null ||
        peerId.isEmpty ||
        !PeerConnectionManager.instance.connectedPeerIds.contains(peerId)) {
      return;
    }
    final outcome = await PeerAgentClientService.instance.fetchModesResult(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      sessionId: _sessionIdForMode,
    );
    if (!mounted || token != _controlsToken) return;
    if (!outcome.completed || outcome.list.modes.isEmpty) return;
    setState(() {
      _sessionModes = outcome.list.modes;
      _currentSessionMode = outcome.list.current;
    });
  }

  void _toastPeerOffline() {
    showTopToast(
      context,
      AppLocalizations.of(context).chat_peerDeviceOffline,
      icon: Icons.cloud_off_outlined,
      color: Colors.blueGrey,
    );
  }

  void _toastModelConfiguredOnComputer() {
    showTopToast(
      context,
      AppLocalizations.of(context).chat_modelConfiguredOnComputer,
      icon: Icons.info_outline,
      color: Colors.blueGrey,
    );
  }

  /// 模型 chip 点不开菜单时的原因。不可切换优先于离线。
  bool _blockPeerModelSwitch() {
    if ((_hostSheModel && !_hostSheEngineModel) || _peerModels.isEmpty) {
      return false;
    }
    if (!_peerModelsSwitchable) {
      _toastModelConfiguredOnComputer();
      return true;
    }
    if (_peerControlsOffline) {
      _toastPeerOffline();
      return true;
    }
    return false;
  }

  Future<void> _setSessionMode(String mode) async {
    if (_peerControlsOffline) {
      _toastPeerOffline();
      return;
    }
    final peerId = _peerId;
    final remoteAgentId = _remoteAgentId;
    if (peerId == null || remoteAgentId == null) return;
    if (_sessionModeSetting || mode == _currentSessionMode) return;
    final previous = _currentSessionMode;
    setState(() {
      _sessionModeSetting = true;
      _currentSessionMode = mode;
    });
    final ok = await PeerAgentClientService.instance.setMode(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      mode: mode,
      sessionId: _sessionIdForMode,
    );
    if (!mounted) return;
    setState(() => _sessionModeSetting = false);
    if (ok) return;
    // 上游拒绝：回退本地显示，不要停留在一个实际没生效的档位上。
    setState(() => _currentSessionMode = previous);
    showTopToast(
      context,
      AppLocalizations.of(context).chat_sessionModeSwitchFailed,
      icon: Icons.error_outline,
      color: Colors.red.shade400,
    );
  }

  // ---------------------------------------------------------------------------
  // Main model（§5.1.6 / §6 #8）
  // ---------------------------------------------------------------------------

  /// 本机 agent 的主模型：`metadata['main_model_id']` 指向本机注册表里的一条。
  void _readMainModel(RemoteAgent agent) {
    final id = agent.metadata['main_model_id'] as String?;
    final def = id == null ? null : ModelRegistry.instance.getById(id);
    setState(() {
      _hostSheModel = false;
      _hostSheEngineModel = false;
      _mainModelAvailable = true;
      _mainModelDef = def;
    });
  }

  /// 写 `metadata['main_model_id']` —— 与 Agent 设置页 / `shepaw models
  /// agent-main` 同一个字段，经 `buildLlmMetadata` 保证悬空时不剥掉配置。
  Future<void> _setMainModel(String id) async {
    final agentId = widget.agentId;
    if (agentId == null || !getIt.isRegistered<LocalDatabaseService>()) return;
    final db = getIt<LocalDatabaseService>();
    RemoteAgent? agent;
    try {
      agent = await db.getRemoteAgentById(agentId);
    } catch (_) {
      return;
    }
    if (!mounted || agent == null) return;
    if (!agent.isLocal && !relaysHostSheTurn(agent)) return;
    if (relaysHostSheTurn(agent)) {
      final def = ModelRegistry.instance.getById(id);
      final peerId = agent.metadata['source_peer_id'] as String? ?? '';
      if (def == null || peerId.isEmpty) {
        showTopToast(
          context,
          AppLocalizations.of(context).chat_mainModelSwitchFailed,
          icon: Icons.error_outline,
          color: Colors.red.shade400,
        );
        return;
      }
      final config = AgentScenarioModels.configFromDefinition(def);
      final ok = await PeerAgentClientService.instance.setSheModel(
        peerId: peerId,
        model: config.model,
        baseUrl: config.apiBase,
        apiKey: config.apiKey,
      );
      if (!mounted) return;
      if (!ok) {
        showTopToast(
          context,
          AppLocalizations.of(context).chat_mainModelSwitchFailed,
          icon: Icons.error_outline,
          color: Colors.red.shade400,
        );
        return;
      }
      setState(() => _mainModelDef = def);
      widget.onMainModelChanged?.call();
      return;
    }
    final metadata = Map<String, dynamic>.from(agent.metadata);
    final result = buildLlmMetadata(metadata, selectedMainModelId: id);
    if (result.state != MainModelState.resolved) {
      showTopToast(
        context,
        AppLocalizations.of(context).chat_mainModelSwitchFailed,
        icon: Icons.error_outline,
        color: Colors.red.shade400,
      );
      return;
    }
    await getIt<RemoteAgentService>().updateAgent(
      agent.copyWith(
        metadata: metadata,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    if (!mounted) return;
    setState(() => _mainModelDef = ModelRegistry.instance.getById(id));
    widget.onMainModelChanged?.call();
  }

  List<SheCatalogEntry> _sheCatalogEntries() => [
        for (final model in _peerModels)
          SheCatalogEntry(
            model: model.description,
            baseUrl: model.baseUrl,
            hasApiKey: model.hasApiKey,
          ),
      ];

  /// 新模型写进储物袋名单，并设成惜宝当前的主模型。
  ///
  /// 主机惜宝不走本机 `ModelRegistry`——名单是各端共用的那一份，
  /// 从这台设备添的也应该出现在别的设备上。
  Future<void> _addSheModel() async {
    final result = await Navigator.push<ModelDefinition>(
      context,
      MaterialPageRoute(
        builder: (_) => ModelEditScreen(
          catalog: _hostSheModel ? _sheCatalogEntries() : const [],
        ),
      ),
    );
    if (!mounted || result == null) return;
    final peerId = _peerId;
    if (!_hostSheModel || peerId == null || peerId.isEmpty) {
      final created = await ModelRegistry.instance.add(
        displayName: result.displayName,
        description: result.description,
        route: result.route,
        modelTypes: result.modelTypes,
      );
      if (!mounted) return;
      await _setMainModel(created.id);
      return;
    }
    final ok = await PeerAgentClientService.instance.putSheCatalog(
      peerId: peerId,
      displayName: result.displayName,
      model: result.route.model ?? '',
      baseUrl: result.route.apiBase ?? '',
      apiKey: result.route.apiKey ?? '',
      select: true,
    );
    if (!mounted) return;
    if (!ok) {
      showTopToast(
        context,
        AppLocalizations.of(context).chat_mainModelSwitchFailed,
        icon: Icons.error_outline,
        color: Colors.red.shade400,
      );
      return;
    }
    final agentId = widget.agentId;
    if (agentId == null) return;
    final agent =
        await getIt<LocalDatabaseService>().getRemoteAgentById(agentId);
    if (!mounted || agent == null) return;
    await _refreshPeerModels(agent, _controlsToken);
  }

  Future<void> _openModelManagement() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ModelManagementScreen()),
    );
    if (!mounted) return;
    // 定义可能被改名 / 删除，回来后按 registry 重新解析 chip。
    unawaited(_loadAgentControls());
  }

  bool get _instructionEntryAvailable => widget.onCreateInstruction != null;

  /// Hub / CLI 改完指令后 `instructions.changed` 会让 service 通知，
  /// 这里立即作废权威摘要并后台重拉；本地快照保留到最后一次成功名单，
  /// 坏网络下菜单不会因此变空。若上一次摘要还在飞，就记一次 missed
  /// wakeup，等它完成后强制再拉，绝不把 E2 之后的 revision 打在 E2 之前的
  /// 名单上。
  void _onInstructionServiceChanged() {
    if (!mounted) return;
    if (_handlingInstructionServiceChange) {
      _pendingInstructionRefresh = true;
      return;
    }
    _invalidateInstructionSummaries();
    if (!_instructionEntryAvailable) return;
    // 本地离线写也会 bump revision：坏网络下 Hub 名单拉不回来时，
    // 本地 SQLite 快照仍要跟上，菜单不能停留在旧名单。
    _primeInstructionSnapshot();
    unawaited(_runInstructionSummaryRefresh());
  }

  void _invalidateInstructionSummaries() {
    _instructionSummaries = null;
    _instructionCacheKey = null;
    _instructionCacheRevision = -1;
    _instructionPrefetch = null;
  }

  Future<void> _runInstructionSummaryRefresh() async {
    _handlingInstructionServiceChange = true;
    try {
      // 有界循环：changed 在 load 期间到达就再跑一次 force，正常情况一轮结束。
      for (var attempt = 0; attempt < 4 && mounted; attempt++) {
        _pendingInstructionRefresh = false;
        final revisionAtStart = InstructionSetService.instance.revision;
        await _loadInstructionSummaries(force: true);
        if (!mounted) return;
        final missed = _pendingInstructionRefresh ||
            InstructionSetService.instance.revision != revisionAtStart;
        if (!missed) return;
        _invalidateInstructionSummaries();
      }
    } finally {
      _handlingInstructionServiceChange = false;
      if (mounted && _pendingInstructionRefresh) {
        _pendingInstructionRefresh = false;
        unawaited(_runInstructionSummaryRefresh());
      }
    }
  }

  void _syncInstructionVariableControllers(AttachedInstruction? attached) {
    final List<InstructionVariable> variables = attached == null
        ? const <InstructionVariable>[]
        : attached.variablesInContent;
    final names = <String>{for (final variable in variables) variable.name};
    for (final entry in _instructionVariableControllers.entries.toList()) {
      if (names.contains(entry.key)) continue;
      entry.value.dispose();
      _instructionVariableControllers.remove(entry.key);
    }
    for (final variable in variables) {
      if (_instructionVariableControllers.containsKey(variable.name)) continue;
      final initial = attached?.variables[variable.name] ??
          variable.defaultValue;
      _instructionVariableControllers[variable.name] =
          TextEditingController(text: initial);
    }
  }

  Map<String, String> _instructionVariableValues() {
    final attached = widget.attachedInstruction;
    if (attached == null) return const <String, String>{};
    return <String, String>{
      for (final variable in attached.variablesInContent)
        variable.name:
            _instructionVariableControllers[variable.name]?.text.trim() ??
                attached.variables[variable.name] ??
                variable.defaultValue,
    };
  }

  Widget _buildInstructionPill() {
    final attached = widget.attachedInstruction;
    if (attached == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final variables = attached.variablesInContent;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
        decoration: BoxDecoration(
          color: scheme.primaryContainer.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: scheme.outlineVariant, width: 0.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Text('📌', style: TextStyle(fontSize: 14)),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    attached.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                if (attached.isDistill || attached.builtinId.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      l10n.instructionSet_builtin,
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: l10n.common_delete,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: widget.onInstructionRemoved,
                ),
              ],
            ),
            if (variables.isNotEmpty) _buildInstructionVariableForm(variables),
            Padding(
              padding: const EdgeInsets.only(left: 22, top: 2),
              child: Text(
                l10n.chat_instructionPillHint,
                style: TextStyle(
                  fontSize: 11,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInstructionVariableForm(List<InstructionVariable> variables) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 4, 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final variable in variables)
            SizedBox(
              width: 160,
              child: TextField(
                controller: _instructionVariableControllers[variable.name],
                decoration: InputDecoration(
                  isDense: true,
                  labelText: variable.name,
                  hintText: variable.hasDefault
                      ? variable.defaultValue
                      : null,
                  border: const OutlineInputBorder(),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                ),
                style: const TextStyle(fontSize: 12),
                onChanged: (_) => widget.onInstructionVariablesChanged
                    ?.call(_instructionVariableValues()),
              ),
            ),
        ],
      ),
    );
  }

  void _requestSend() {
    final attached = widget.attachedInstruction;
    if (attached != null && attached.missingVariables.isNotEmpty) {
      showTopToast(
        context,
        AppLocalizations.of(context).chat_instructionVariablesRequired,
        icon: Icons.error_outline,
        color: Colors.orange,
      );
      return;
    }
    widget.onSend();
  }

  /// `/` 面板当前实际可见的条目：引擎命令在前，指令分组在后。
  List<SlashPaletteEntry> get _visibleSlashEntries {
    return SlashPaletteEntry.filter(
      SlashPaletteEntry.build(
        commands: _effectiveSlashCommands,
        instructions: _instructionSummaries ?? const <InstructionSet>[],
        instructionGroupLabel: _instructionGroupLabel,
      ),
      _slashQuery,
    );
  }

  String _instructionLoadMessage(
    AppLocalizations l10n,
    InstructionSet? item,
  ) =>
      item?.cached == true
          ? l10n.chat_instructionBodyNotCached
          : l10n.chat_instructionLoadFailed;

  void _showInstructionStatusIfNeeded(AppLocalizations l10n) {
    final service = InstructionSetService.instance;
    final drainError = service.lastDrainError;
    if (!service.readOnly && drainError == null) return;
    final message = <String>[
      if (service.readOnly) l10n.instructionSet_permissionDenied,
      if (drainError != null)
        l10n.instructionSet_syncFailed(drainError.toString()),
    ].join('\n');
    showTopToast(
      context,
      message,
      icon: Icons.warning_amber_outlined,
      color: Colors.orange,
    );
  }

  Future<void> _applySlashEntry(SlashPaletteEntry entry) async {
    if (entry.isHeader) return;
    final command = entry.command;
    if (command != null) {
      _applySlashCommand(command);
      return;
    }
    final summary = entry.instruction;
    if (summary == null) return;
    _clearSlashTrigger();
    final rawAgentId = widget.agentId?.trim() ?? '';
    final publicOnly = widget.isGroupMode || rawAgentId.isEmpty;
    final viewerAgentId = publicOnly
        ? null
        : await InstructionSetService.instance.canonicalAgentId(rawAgentId);
    try {
      final full = await InstructionSetService.instance.getById(
        summary.id,
        viewerAgentId: viewerAgentId,
      );
      if (!mounted) return;
      if (full == null || full.content.trim().isEmpty) {
        showTopToast(
          context,
          _instructionLoadMessage(AppLocalizations.of(context), full),
          icon: Icons.error_outline,
          color: Colors.red.shade400,
        );
        return;
      }
      widget.onInstructionPicked?.call(full);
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

  void _clearSlashTrigger() {
    final start = _slashTriggerOffset;
    final text = widget.messageController.text;
    final cursor = widget.messageController.selection.baseOffset;
    if (start >= 0 && cursor >= start && cursor <= text.length) {
      _insertingMention = true;
      widget.messageController.value = TextEditingValue(
        text: text.substring(0, start) + text.substring(cursor),
        selection: TextSelection.collapsed(offset: start),
      );
      _insertingMention = false;
    }
    setState(() {
      _showSlashPicker = false;
      _slashTriggerOffset = -1;
      _slashQuery = '';
      _slashSelectedIndex = 0;
    });
    widget.textFieldFocusNode.requestFocus();
  }

  Widget _buildInstructionChip() {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final fg = colorScheme.onSurfaceVariant;
    return InkWell(
      key: _instructionChipKey,
      onTap: _showInstructionMenu,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colorScheme.outline, width: 0.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.playlist_add_check_outlined, size: 14, color: fg),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                l10n.instructionSet_title,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.arrow_drop_down, size: 16, color: fg),
          ],
        ),
      ),
    );
  }

  /// 拉取当前视图可见的指令摘要（不含正文）。
  ///
  /// 菜单只依赖名称 / 描述 / 归属，正文留到选中时再按 id 取，一次点击
  /// 不再需要为每条指令读一遍储物袋文件。
  Future<List<InstructionSet>> _loadInstructionSummaries({
    bool force = false,
  }) async {
    final key = _instructionViewerKey;
    final scope = _instructionScopeKey;
    // 只 stamp 开始加载时的 revision：加载期间 changed 到达时，旧名单绝不能
    // 冒充最新版本，否则 `/` 面板看到 `_instructionSummaries != null` 就不再
    // 强制刷新。missed wakeup 由 `_pendingInstructionRefresh` 补一次 force。
    final revisionAtStart = InstructionSetService.instance.revision;
    if (_instructionCacheKey != key) {
      _instructionSummaries = null;
      _instructionCacheRevision = -1;
      _instructionPrefetch = null;
    }
    if (!force) {
      final cached = _instructionSummaries;
      if (cached != null) return cached;
      final pending = _instructionPrefetch;
      if (pending != null) return pending;
    }
    final seq = ++_instructionLoadSeq;
    Future<List<InstructionSet>>? future;
    try {
      final agentId = widget.agentId?.trim() ?? '';
      // 群聊、以及 Agent 还没解析出来的单聊：只给公共指令，绝不把空 viewer
      // 当成「管理员视角」把所有 Agent 的私有指令都列出来。
      final publicOnly = widget.isGroupMode || agentId.isEmpty;
      final viewerAgentId = publicOnly
          ? null
          : await InstructionSetService.instance.canonicalAgentId(agentId);
      if (mounted && _instructionScopeKey == scope) {
        _instructionViewerAgentId = viewerAgentId;
      }
      future = InstructionSetService.instance.listSummaries(
        viewerAgentId: viewerAgentId,
        publicOnly: publicOnly,
      );
      _instructionPrefetch = future;
      final list = await future;
      if (mounted &&
          seq == _instructionLoadSeq &&
          _instructionScopeKey == scope) {
        setState(() {
          _instructionSummaries = list;
          _instructionCacheKey = key;
          _instructionCacheRevision = revisionAtStart;
          // 权威名单顺手刷新本地快照：下次点开菜单不用等 SQLite。
          _localInstructionSummaries = list;
        });
      }
      return list;
    } catch (_) {
      return _instructionSummaries ?? const [];
    } finally {
      if (identical(_instructionPrefetch, future)) {
        _instructionPrefetch = null;
      }
    }
  }

  /// 用本地 SQLite 快照预热下拉菜单。整条路径只做本地 DB 读，
  /// 不触碰 Command Bus / Pouch，坏网络或冷启动也能在一帧内出菜单。
  /// 用 seq 保证只有最后一次（换 Agent / 换袋子后）的快照能上屏。
  void _primeInstructionSnapshot() {
    final scope = _instructionScopeKey;
    final seq = ++_instructionPrimeSeq;
    final task = _readInstructionSnapshot(scope, seq);
    _instructionPrimeTask = task;
    unawaited(task.whenComplete(() {
      if (identical(_instructionPrimeTask, task)) {
        _instructionPrimeTask = null;
      }
    }));
  }

  Future<void> _readInstructionSnapshot(String scope, int seq) async {
    try {
      final rawAgentId = widget.agentId?.trim() ?? '';
      final publicOnly = widget.isGroupMode || rawAgentId.isEmpty;
      final viewerAgentId = publicOnly
          ? null
          : await InstructionSetService.instance.canonicalAgentId(rawAgentId);
      if (!mounted || seq != _instructionPrimeSeq) return;
      _instructionViewerAgentId = viewerAgentId;
      final items = await InstructionSetService.instance.cachedSummaries(
        viewerAgentId: viewerAgentId,
        publicOnly: publicOnly,
      );
      if (!mounted ||
          seq != _instructionPrimeSeq ||
          _instructionScopeKey != scope) {
        return;
      }
      setState(() => _localInstructionSummaries = items);
    } catch (_) {
      // 本地快照读失败只影响首帧菜单，权威名单仍由后台刷新兜底。
    }
  }

  /// 后台对齐 Hub 名单：结果只用于刷新缓存，绝不参与弹层的显示等待。
  /// 已有 load 在飞、或 changed 事件的重拉流程正在跑时直接复用，避免
  /// 连点菜单用更高的 load seq 抢掉那条流程的结果（`/` 面板会空掉）。
  Future<List<InstructionSet>> _refreshInstructionMenuSummaries() {
    final pending = _instructionPrefetch;
    if (pending != null) return pending;
    if (_handlingInstructionServiceChange) {
      return Future<List<InstructionSet>>.value(
        _instructionSummaries ?? _localInstructionSummaries,
      );
    }
    return _loadInstructionSummaries(force: true);
  }

  /// 列出当前 Agent 可见的指令：公共指令 + 指定给当前 Agent 的私有指令。
  /// 群聊里只列公共指令。普通指令挂胶囊；`send_on_select=true` 才直接触发。
  Future<void> _showInstructionMenu() async {
    try {
      await _showInstructionMenuInner();
    } catch (_) {
      // canonicalAgentId / getById 都可能成为未处理异步错误；这里统一
      // 降级成可见 toast。菜单本身已在出错前出过，不会连带消失。
      if (!mounted) return;
      showTopToast(
        context,
        AppLocalizations.of(context).chat_instructionLoadFailed,
        icon: Icons.error_outline,
        color: Colors.red.shade400,
      );
    }
  }

  Future<void> _showInstructionMenuInner() async {
    // 点按路径上绝不 await Host / Command Bus：`instructions.list` 在坏网络
    // 下最长 30s 才超时，先前的 currentRevision + force 拉取会让整个弹层
    // 陪着卡住。菜单只吃内存里的本地快照，权威名单后台静默对齐，
    // 下次打开（或 `/` 面板）即时生效。
    _showInstructionStatusIfNeeded(AppLocalizations.of(context));
    final items = _instructionSummaries ?? _localInstructionSummaries;
    unawaited(_refreshInstructionMenuSummaries());
    final overlayBox =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlayBox == null) return;
    final chipBox =
        _instructionChipKey.currentContext?.findRenderObject() as RenderBox?;
    final rect = chipBox != null
        ? overlayBox.globalToLocal(chipBox.localToGlobal(Offset.zero)) &
            chipBox.size
        : Rect.fromLTWH(24, overlayBox.size.height - 240, 200, 0);
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final rawAgentId = widget.agentId?.trim() ?? '';
    // 指令里存的是 Hub id；peer agent 的本地行 id 可能和 Hub id 不同，
    // 分组和取正文都先换成同一个 id，否则「我的指令」分不出来。
    // 预热算好就直接用；还没预热完时补一次纯本地 DB 读（不走网络）。
    var agentId = _instructionViewerAgentId;
    if (!widget.isGroupMode &&
        rawAgentId.isNotEmpty &&
        (agentId == null || agentId.isEmpty)) {
      agentId = await InstructionSetService.instance.canonicalAgentId(rawAgentId);
    }
    if (!mounted) return;
    final mine = [
      for (final i in items)
        if (agentId != null && i.ownerAgentId == agentId) i,
    ];
    final publicItems = [
      for (final i in items)
        if (i.isPublic) i,
    ];

    PopupMenuItem<String> header(String text) => PopupMenuItem<String>(
          enabled: false,
          height: 28,
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        );

    PopupMenuItem<String> row(InstructionSet i) => PopupMenuItem<String>(
          value: 'inst:${i.id}',
          child: _ModelMenuItem(
            title: i.name,
            subtitle: i.description?.isNotEmpty == true
                ? i.description!
                : i.isPublic
                    ? l10n.instructionSet_public
                    : i.ownerAgentName,
            selected: false,
            colorScheme: colorScheme,
          ),
        );

    final picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromSize(rect, overlayBox.size),
      constraints: _kComposerChoiceMenuConstraints,
      // 冷启动 / 换袋子后本地快照还没落地时不放假的「正在加载」占位：
      // showMenu 的 items 是快照，后台刷新无法改写已经打开的弹层。菜单
      // 照常瞬时弹出（两个入口可用），对齐好的名单在下次打开时呈现。
      items: [
        if (mine.isNotEmpty) ...[
          header(l10n.chat_instructionCurrentAgent),
          for (final i in mine) row(i),
        ],
        if (publicItems.isNotEmpty) ...[
          header(l10n.chat_instructionPublic),
          for (final i in publicItems) row(i),
        ],
        if (items.isNotEmpty) const PopupMenuDivider(),
        PopupMenuItem<String>(
          value: _addInstructionSentinel,
          child: Row(
            children: [
              Icon(Icons.add, size: 18, color: colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                l10n.chat_instructionAdd,
                style: TextStyle(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        if (widget.onManageInstructions != null)
          PopupMenuItem<String>(
            value: _manageInstructionSentinel,
            child: Row(
              children: [
                Icon(Icons.playlist_add_check_outlined,
                    size: 18, color: colorScheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Text(l10n.chat_instructionManage),
              ],
            ),
          ),
      ],
    );
    if (!mounted || picked == null) return;
    if (picked == _addInstructionSentinel ||
        picked == _manageInstructionSentinel) {
      // 新建/管理后内容可能变了，下次打开重新拉。
      _instructionSummaries = null;
      _instructionCacheKey = null;
      _instructionCacheRevision = -1;
      _instructionPrefetch = null;
      if (picked == _addInstructionSentinel) {
        widget.onCreateInstruction?.call();
      } else {
        widget.onManageInstructions?.call();
      }
      return;
    }
    final id = picked.substring('inst:'.length);
    final chosen = items.where((i) => i.id == id).firstOrNull;
    if (chosen == null) return;
    // 摘要里没有正文，选中后再按 id 取一次。取不到或正文为空时绝不能
    // 把空内容交给发送路径（那会静默什么都不发）。
    final publicOnly = widget.isGroupMode || agentId == null;
    final viewerAgentId = publicOnly ? null : agentId;
    final full = await InstructionSetService.instance.getById(
      chosen.id,
      viewerAgentId: viewerAgentId,
    );
    if (!mounted) return;
    if (full == null ||
        full.content.trim().isEmpty ||
        (publicOnly && !full.isPublic)) {
      // 菜单打开后指令被删 / 改成私有 / 读取失败：刷新缓存并提示。
      _instructionSummaries = null;
      _instructionCacheKey = null;
      _instructionCacheRevision = -1;
      _instructionPrefetch = null;
      showTopToast(
        context,
        _instructionLoadMessage(l10n, full),
        icon: Icons.error_outline,
        color: Colors.red.shade400,
      );
      return;
    }
    widget.onInstructionPicked?.call(full);
  }

  Widget _buildMainModelChip() {
    if (!_modelEntryAvailable) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final def = _mainModelDef;
    final registryModel = composerUsesRegistryMenu(
      hostShe: _hostSheModel,
      hasPeerModels: _peerModels.isNotEmpty,
    );
    final missingRegistryModel = registryModel && def == null;
    final unset = registryModel
        ? missingRegistryModel
        : (_currentPeerModel ?? '').isEmpty;
    final fg = missingRegistryModel
        ? colorScheme.primary
        : (unset ? colorScheme.error : colorScheme.onSurfaceVariant);
    return InkWell(
      key: _mainModelChipKey,
      onTap: _showMainModelMenu,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colorScheme.outline, width: 0.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ModelIcon(size: 14, color: fg),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                registryModel
                    ? (def?.displayName ?? l10n.toolModel_addTitle)
                    : _peerModelChipLabel(l10n),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
            if (_effectiveFast == 'true') ...[
              const SizedBox(width: 2),
              Icon(Icons.bolt, size: 12, color: fg),
            ],
            const SizedBox(width: 2),
            Icon(Icons.arrow_drop_down, size: 16, color: fg),
          ],
        ),
      ),
    );
  }

  String _peerModelChipLabel(AppLocalizations l10n) {
    final current = _currentPeerModel ?? '';
    final model = _findPeerModel(current);
    final name = model?.displayName ??
        (current.isNotEmpty ? current : l10n.chat_mainModelUnset);
    final effort = PeerModelsList(
      models: _peerModels,
      current: _currentPeerModel,
      optionValues: _peerModelOptionValues,
    ).effectiveOptionLabel('reasoning_effort');
    if (effort == null || effort.isEmpty) return name;
    return '$name $effort';
  }

  PeerAgentModel? _findPeerModel(String value) {
    for (final m in _peerModels) {
      if (m.value == value) return m;
    }
    return null;
  }

  /// 惜宝的可选模型由主机决定：直连 API 模式返回储物袋名单，启用本机引擎时返回该引擎可用模型。
  ///
  /// 直连 API 模式下，电脑上如果给同一条模型起过名字，补进储物袋，手机就能看到这个名字。
  Future<void> _loadHostSheModels(RemoteAgent agent, int token) async {
    final peerId = agent.sourcePeerId;
    final remoteAgentId = hostSheTurnAgentId(agent);
    final agentUsesEngine = sheUsesLocalEngine(agent);
    final connected = peerId != null &&
        peerId.isNotEmpty &&
        PeerConnectionManager.instance.connectedPeerIds.contains(peerId);
    PeerModelsList? cachedModels;
    if (_peerModels.isEmpty) {
      try {
        cachedModels =
            await PeerAgentClientService.instance.cachedModels(agent.id);
      } catch (_) {}
    }
    if (!mounted || token != _controlsToken) return;
    setState(() {
      _hostSheModel = true;
      _hostSheEngineModel = cachedModels?.backendKind != null
          ? cachedModels!.isEngineBackend
          : agentUsesEngine;
      _mainModelAvailable = true;
      _mainModelDef = null;
      _peerId = peerId;
      _remoteAgentId = remoteAgentId;
      _peerControlsOffline = !connected;
      if (cachedModels != null && cachedModels.models.isNotEmpty) {
        _peerModels = cachedModels.models;
        _currentPeerModel = cachedModels.current;
        _peerModelsSwitchable = cachedModels.switchable;
        _peerModelOptionValues = cachedModels.optionValues;
      } else if (_peerModels.isEmpty) {
        final fallbackModel =
            (agent.metadata['she_model'] as String?)?.trim() ?? '';
        final fallbackBase =
            (agent.metadata['she_base_url'] as String?)?.trim() ?? '';
        if (fallbackModel.isNotEmpty) {
          _peerModels = [
            PeerAgentModel(
              value: fallbackModel,
              displayName: fallbackModel,
              description: _hostSheEngineModel ? '' : fallbackModel,
              baseUrl: _hostSheEngineModel ? '' : fallbackBase,
              hasApiKey: !_hostSheEngineModel,
            ),
          ];
          _currentPeerModel = fallbackModel;
          _peerModelsSwitchable = true;
        }
      }
    });
    if (peerId == null || remoteAgentId.isEmpty || peerId.isEmpty) return;
    final fetched = await _refreshPeerModels(agent, token);
    if (!mounted || token != _controlsToken) return;
    if (!fetched) {
      final seen = PouchLoginKeeper.instance.reloginGeneration;
      try {
        await PouchLoginKeeper.instance.waitForRelogin(seenGeneration: seen);
      } on TimeoutException {
        return;
      }
      if (!mounted || token != _controlsToken) return;
      final again = await _refreshPeerModels(agent, token);
      if (!mounted || token != _controlsToken || !again) return;
    }
    if (!_hostSheEngineModel) {
      await _applyLocalNamesToCatalog(agent, peerId, token);
    }
  }

  bool get _isPhoneClient => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// 储物袋里这条还只有模型 id 时，用电脑上起过的名字覆盖。不新增别的模型。
  Future<void> _applyLocalNamesToCatalog(
    RemoteAgent agent,
    String peerId,
    int token,
  ) async {
    if (_sheCatalogMigrating) return;
    if (!sheCatalogMigratesLocalRegistry(phone: _isPhoneClient)) return;
    final names = sheCatalogNamesFromDevice(
      local: [
        for (final def in ModelRegistry.instance.definitions)
          (
            displayName: def.displayName,
            model: def.route.model ?? '',
            baseUrl: def.route.apiBase ?? '',
            apiKey: def.route.apiKey ?? '',
          ),
      ],
      remote: [
        for (final model in _peerModels)
          (
            displayName: model.displayName,
            model: model.description,
            baseUrl: model.baseUrl,
          ),
      ],
    );
    if (names.isEmpty) return;
    _sheCatalogMigrating = true;
    var updated = false;
    try {
      for (final item in names) {
        if (!mounted || token != _controlsToken) return;
        final ok = await PeerAgentClientService.instance.putSheCatalog(
          peerId: peerId,
          displayName: item.displayName,
          model: item.model,
          baseUrl: item.baseUrl,
          apiKey: item.apiKey,
        );
        if (ok) updated = true;
      }
    } finally {
      _sheCatalogMigrating = false;
    }
    if (!mounted || token != _controlsToken || !updated) return;
    await _refreshPeerModels(agent, token);
  }

  Future<void> _selectSheCatalog(String catalogId) async {
    final peerId = _peerId;
    if (peerId == null || peerId.isEmpty || _modelSetting) return;
    if (catalogId == _currentPeerModel) return;
    final previous = _currentPeerModel;
    setState(() {
      _modelSetting = true;
      _currentPeerModel = catalogId;
    });
    final ok = await PeerAgentClientService.instance.setSheModel(
      peerId: peerId,
      catalogId: catalogId,
    );
    if (!mounted) return;
    setState(() => _modelSetting = false);
    if (ok) return;
    setState(() => _currentPeerModel = previous);
    showTopToast(
      context,
      AppLocalizations.of(context).chat_mainModelSwitchFailed,
      icon: Icons.error_outline,
      color: Colors.red.shade400,
    );
  }

  /// 切上游模型：与会话模式一样按会话下发（sessionId），失败回退显示。
  /// 惜宝在直连 API 模式下走储物袋目录（`she_model_set_req`），使用本机引擎时走通用 `agent_models_set_req`。
  Future<void> _setPeerModel(String value) async {
    if (_hostSheModel && !_hostSheEngineModel) {
      await _selectSheCatalog(value);
      return;
    }
    if (_blockPeerModelSwitch()) return;
    final peerId = _peerId;
    final remoteAgentId = _remoteAgentId;
    if (peerId == null || remoteAgentId == null) return;
    if (_modelSetting || value == _currentPeerModel) return;
    final previous = _currentPeerModel;
    setState(() {
      _modelSetting = true;
      _currentPeerModel = value;
    });
    final result = await PeerAgentClientService.instance.setModelResult(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      model: value,
      sessionId: _sessionIdForMode,
    );
    if (!mounted) return;
    setState(() => _modelSetting = false);
    if (result.ok) {
      _modelPanel?.refresh();
      return;
    }
    setState(() => _currentPeerModel = previous);
    _modelPanel?.refresh();
    if (result.error == 'not_switchable') {
      setState(() => _peerModelsSwitchable = false);
      _toastModelConfiguredOnComputer();
      return;
    }
    showTopToast(
      context,
      AppLocalizations.of(context).chat_mainModelSwitchFailed,
      icon: Icons.error_outline,
      color: Colors.red.shade400,
    );
  }

  Future<void> _setPeerOption(String option, String value) async {
    if (_blockPeerModelSwitch()) return;
    final peerId = _peerId;
    final remoteAgentId = _remoteAgentId;
    if (peerId == null || remoteAgentId == null || _fastSetting) return;
    final current = PeerModelsList(
      models: _peerModels,
      current: _currentPeerModel,
      optionValues: _peerModelOptionValues,
    ).effectiveOption(option);
    if (value == current) return;
    final previous = Map<String, String>.from(_peerModelOptionValues);
    setState(() {
      _fastSetting = true;
      _peerModelOptionValues = {
        ..._peerModelOptionValues,
        option: value,
      };
    });
    _modelPanel?.refresh();
    final result = await PeerAgentClientService.instance.setModelOptionResult(
      peerId: peerId,
      remoteAgentId: remoteAgentId,
      option: option,
      value: value,
      sessionId: _sessionIdForMode,
    );
    if (!mounted) return;
    setState(() => _fastSetting = false);
    if (!result.ok) {
      setState(() => _peerModelOptionValues = previous);
    }
    _modelPanel?.refresh();
    if (result.ok) return;
    if (result.error == 'not_switchable') {
      _toastModelConfiguredOnComputer();
      return;
    }
    showTopToast(
      context,
      AppLocalizations.of(context).chat_peerOptionSwitchFailed,
      icon: Icons.error_outline,
      color: Colors.red.shade400,
    );
  }

  void _openCursorModelPanel(AppLocalizations l10n) {
    _modelPanel?.close();
    _modelPanel = showCursorModelPanel(
      context: context,
      anchorKey: _mainModelChipKey,
      panel: (_, submenuOpen) => CursorModelSettings(
        submenuOpen: submenuOpen,
        models: _peerModels,
        currentModel: _currentPeerModel,
        optionValues: _peerModelOptionValues,
        modelLabel: l10n.agentDetail_model,
        enabled: !_modelSetting &&
            !_fastSetting &&
            _peerModelsSwitchable &&
            !_peerControlsOffline,
        onFastChanged: (enabled) =>
            unawaited(_setPeerOption('fast', enabled ? 'true' : 'false')),
        onOptionChanged: (option, value) =>
            unawaited(_setPeerOption(option, value)),
        onModelChanged: (value) => unawaited(_setPeerModel(value)),
      ),
    );
  }

  /// 主机惜宝 → 储物袋名单；别的 peer agent → 上游模型列表；
  /// 本地 agent → 与 Agent 设置页同一套候选（`ModelRegistry` 的全局定义），
  /// 末尾带「添加模型」（§6 #8 要求能顺手添加）。
  Future<void> _showMainModelMenu() async {
    if (_blockPeerModelSwitch()) return;
    final useRegistry = composerUsesRegistryMenu(
      hostShe: _hostSheModel,
      hasPeerModels: _peerModels.isNotEmpty,
    );
    if (!useRegistry && _peerModels.isEmpty && _hostSheEngineModel) {
      if (_peerControlsOffline) {
        _toastPeerOffline();
      } else {
        _toastModelConfiguredOnComputer();
      }
      return;
    }
    final defs = ModelRegistry.instance.definitions;
    if (useRegistry && defs.isEmpty) {
      if (_hostSheModel) {
        await _addSheModel();
      } else {
        await _openModelManagement();
      }
      return;
    }
    final overlayBox =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlayBox == null) return;
    final chipBox =
        _mainModelChipKey.currentContext?.findRenderObject() as RenderBox?;
    final rect = chipBox != null
        ? overlayBox.globalToLocal(chipBox.localToGlobal(Offset.zero)) &
            chipBox.size
        : Rect.fromLTWH(24, overlayBox.size.height - 240, 200, 0);
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    if (composerOpensCursorModelPanel(
      useRegistry: useRegistry,
      hasModelOptions: _peerModels.any((model) => model.options.isNotEmpty),
    )) {
      _openCursorModelPanel(l10n);
      return;
    }
    final picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromSize(rect, overlayBox.size),
      constraints: _kComposerChoiceMenuConstraints,
      initialValue: useRegistry ? _mainModelDef?.id : _currentPeerModel,
      items: [
        if (!useRegistry) ...[
          for (final m in _peerModels)
            PopupMenuItem<String>(
              value: m.value,
              child: _ModelMenuItem(
                title: m.displayName,
                subtitle: m.description,
                selected: m.value == _currentPeerModel,
                colorScheme: colorScheme,
              ),
            ),
          if (_hostSheModel && !_hostSheEngineModel)
            PopupMenuItem<String>(
              value: _addModelSentinel,
              child: Row(
                children: [
                  Icon(Icons.add, size: 18, color: colorScheme.primary),
                  const SizedBox(width: 8),
                  Text(
                    l10n.toolModel_addTitle,
                    style: TextStyle(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
        ] else ...[
          for (final def in defs)
            PopupMenuItem<String>(
              value: def.id,
              child: _ModelMenuItem(
                title: def.displayName,
                subtitle: def.route.model,
                selected: def.id == _mainModelDef?.id,
                colorScheme: colorScheme,
              ),
            ),
          PopupMenuItem<String>(
            value: _addModelSentinel,
            child: Row(
              children: [
                Icon(Icons.add, size: 18, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  l10n.toolModel_addTitle,
                  style: TextStyle(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
    if (!mounted || picked == null) return;
    if (!useRegistry) {
      if (picked == _addModelSentinel) {
        await _addSheModel();
        return;
      }
      await _setPeerModel(picked);
      return;
    }
    if (picked == _addModelSentinel) {
      if (_hostSheModel) {
        await _addSheModel();
      } else {
        await _openModelManagement();
      }
      return;
    }
    await _setMainModel(picked);
  }

  PeerAgentMode? _findMode(String value) {
    final target = value.toLowerCase();
    for (final m in _sessionModes) {
      if (m.value.toLowerCase() == target) return m;
    }
    return null;
  }

  /// Shift+Tab 的快捷切换：切到 plan 档，再切一次回原档位。
  Future<void> _togglePlanMode() async {
    if (!_sessionModeAvailable) return;
    final plan = _findMode('plan');
    if (plan == null) {
      // 引擎没有原生 plan 档（codex 只有审批档位）：说清楚而不是静默。
      showTopToast(
        context,
        AppLocalizations.of(context).chat_planModeUnsupported,
        icon: Icons.info_outline,
        color: Colors.blueGrey,
      );
      return;
    }
    if (_planModeActive) {
      final fallback = _sessionModes.firstWhere(
        (m) => m.value.toLowerCase() != 'plan',
        orElse: () => plan,
      );
      await _setSessionMode(_modeBeforePlan ?? fallback.value);
      return;
    }
    _modeBeforePlan = _currentSessionMode;
    await _setSessionMode(plan.value);
  }

  /// 常驻 chip：桌面在底部工具条，移动端在输入框上方一条。
  /// 规划档高亮为「规划中」——必须一眼可见，否则用户会以为 agent 卡住
  /// 不动（§5.1.5）。
  Widget _buildSessionModeChip() {
    if (!_sessionModeAvailable) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final planning = _planModeActive;
    final current = _findMode(_currentSessionMode ?? '');
    final label = planning
        ? l10n.chat_planModeOn
        : (current?.displayName ?? l10n.chat_sessionMode);
    final fg = planning ? colorScheme.primary : colorScheme.onSurfaceVariant;
    return InkWell(
      key: _modeChipKey,
      onTap: _sessionModeSetting ? null : _showSessionModeMenu,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: planning
              ? colorScheme.primaryContainer.withValues(alpha: 0.6)
              : colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: planning ? colorScheme.primary : colorScheme.outline,
            width: planning ? 1 : 0.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              planning ? Icons.assignment_outlined : Icons.tune_outlined,
              size: 14,
              color: fg,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.arrow_drop_down, size: 16, color: fg),
          ],
        ),
      ),
    );
  }

  /// 全部档位菜单（带描述），当前档位打勾；plan 档另有 Shift+Tab 快捷入口。
  Future<void> _showSessionModeMenu() async {
    if (_peerControlsOffline) {
      _toastPeerOffline();
      return;
    }
    final modes = _sessionModes;
    if (modes.isEmpty) return;
    final overlayBox =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlayBox == null) return;
    final chipBox =
        _modeChipKey.currentContext?.findRenderObject() as RenderBox?;
    final rect = chipBox != null
        ? overlayBox.globalToLocal(chipBox.localToGlobal(Offset.zero)) &
            chipBox.size
        : Rect.fromLTWH(24, overlayBox.size.height - 240, 200, 0);
    final colorScheme = Theme.of(context).colorScheme;
    final picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromSize(rect, overlayBox.size),
      constraints: _kComposerChoiceMenuConstraints,
      initialValue: _currentSessionMode,
      items: [
        for (final m in modes)
          PopupMenuItem<String>(
            value: m.value,
            child: Row(
              children: [
                Icon(
                  Icons.check,
                  size: 16,
                  color: m.value == _currentSessionMode
                      ? colorScheme.primary
                      : Colors.transparent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(m.displayName, style: const TextStyle(fontSize: 14)),
                      if (m.description.isNotEmpty)
                        Text(
                          m.description,
                          style: TextStyle(
                            fontSize: 11,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    if (!mounted || picked == null) return;
    await _setSessionMode(picked);
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = LayoutUtils.isDesktopLayout(context);
    final inputArea =
        isDesktop ? _buildDesktopInputArea() : _buildMobileInputArea();
    final showMention = widget.isGroupMode && _showMentionPicker;
    final showSlash = _showSlashPicker;
    // Always wrap in a Column so toggling picker visibility doesn't
    // re-parent the input area — re-parenting would tear down the
    // TextField's internal state and drop the keyboard focus.
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.attachedInstruction != null) _buildInstructionPill(),
        if (showMention) _buildMentionPickerWidget(),
        if (showSlash) _buildSlashPickerWidget(),
        inputArea,
      ],
    );
  }

  Widget _buildSlashPickerWidget() {
    return SlashCommandPicker(
      commands: _effectiveSlashCommands,
      entries: SlashPaletteEntry.build(
        commands: _effectiveSlashCommands,
        instructions: _instructionSummaries ?? const <InstructionSet>[],
        instructionGroupLabel: _instructionGroupLabel,
      ),
      query: _slashQuery,
      selectedIndex: _slashSelectedIndex,
      scrollController: _slashScrollController,
      onHover: (index) {
        if (index != _slashSelectedIndex) {
          setState(() => _slashSelectedIndex = index);
        }
      },
      onSelect: _applySlashCommand,
      onSelectEntry: (entry) => unawaited(_applySlashEntry(entry)),
    );
  }

  /// Build the mention picker overlay widget (called from external parent for backward compat).
  Widget buildMentionPicker() => _buildMentionPickerWidget();

  Widget _buildMentionPickerWidget() {
    final showAll = _mentionAllMatches(_mentionQuery.toLowerCase());
    final filtered = _getFilteredMentionAgents();
    final totalCount = (showAll ? 1 : 0) + filtered.length;

    // Each item is ~52px tall (dense ListTile); sub-menu row adds ~40px
    const itemHeight = 52.0;
    const subMenuHeight = 40.0;
    final extraHeight = _mentionSubMenuIndex != null ? subMenuHeight : 0.0;
    final maxHeight = (totalCount * itemHeight + extraHeight).clamp(0.0, 220.0);

    return FocusScope(
      canRequestFocus: false,
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight),
        margin: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.1),
              blurRadius: 8,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: ListView.builder(
          controller: _mentionScrollController,
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          itemCount: totalCount,
          itemBuilder: (context, index) {
            final isSelected = index == _mentionSelectedIndex;
            final showSubMenu = _mentionSubMenuIndex == index;

            Widget itemTile;
            if (showAll && index == 0) {
              itemTile = _buildMentionAllTile(isSelected, showSubMenu);
            } else {
              final agentIndex = showAll ? index - 1 : index;
              final agent = filtered[agentIndex];
              itemTile =
                  _buildMentionAgentTile(agent, isSelected, showSubMenu, index);
            }

            if (showSubMenu) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  itemTile,
                  _buildInlineSubMenu(),
                ],
              );
            }
            return itemTile;
          },
        ),
      ),
    );
  }

  Widget _buildMentionAllTile(bool isSelected, bool showSubMenu) {
    return InkWell(
      canRequestFocus: false,
      onTap: () {
        setState(() {
          _mentionSelectedIndex = 0;
          _mentionSubMenuIndex = 0;
          _mentionSubMenuSelectedIndex = 0;
        });
        widget.textFieldFocusNode.requestFocus();
      },
      child: Container(
        color: isSelected ? AppColors.primary.withOpacity(0.08) : null,
        child: ListTile(
          dense: true,
          leading: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: isSelected ? Colors.orange[200] : Colors.orange[100],
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: Icon(Icons.group, size: 16, color: Colors.orange[800]),
          ),
          title: Text(
            AppLocalizations.of(context).chat_mentionAll,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          ),
          subtitle: Text(
            AppLocalizations.of(context)
                .chat_mentionAllSub(widget.groupAgents.length),
            style: TextStyle(fontSize: 12, color: Colors.grey[500]),
          ),
          trailing: isSelected
              ? const Icon(Icons.chevron_right,
                  size: 16, color: AppColors.primary)
              : null,
        ),
      ),
    );
  }

  Widget _buildMentionAgentTile(
    dynamic agent,
    bool isSelected,
    bool showSubMenu,
    int index,
  ) {
    return InkWell(
      canRequestFocus: false,
      onTap: () {
        setState(() {
          _mentionSelectedIndex = index;
          _mentionSubMenuIndex = index;
          _mentionSubMenuSelectedIndex = 0;
        });
        widget.textFieldFocusNode.requestFocus();
      },
      child: Container(
        color: isSelected ? AppColors.primary.withOpacity(0.08) : null,
        child: ListTile(
          dense: true,
          leading: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.primaryLight
                  : Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: Text(
              agent.name.isNotEmpty ? agent.name[0].toUpperCase() : '?',
              style: const TextStyle(
                color: AppColors.primaryDark,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ),
          title: Text(
            agent.name,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          ),
          trailing: isSelected
              ? const Icon(Icons.chevron_right,
                  size: 16, color: AppColors.primary)
              : null,
        ),
      ),
    );
  }

  Widget _buildInlineSubMenu() {
    final notifySelected = _mentionSubMenuSelectedIndex == 0;
    final ccSelected = _mentionSubMenuSelectedIndex == 1;
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: Colors.grey[50],
        border: Border(
          top: BorderSide(color: Colors.grey[200]!, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              canRequestFocus: false,
              onTap: () => _confirmSubMenuSelection(0),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: notifySelected
                      ? Theme.of(context).primaryColor.withOpacity(0.12)
                      : null,
                  borderRadius: const BorderRadius.only(
                    bottomLeft: Radius.circular(12),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.notifications_active_outlined,
                      size: 14,
                      color: notifySelected
                          ? Theme.of(context).primaryColor
                          : Colors.grey[600],
                    ),
                    const SizedBox(width: 4),
                    Text(
                      AppLocalizations.of(context).chat_mentionNotify,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: notifySelected
                            ? FontWeight.w600
                            : FontWeight.normal,
                        color: notifySelected
                            ? Theme.of(context).primaryColor
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Container(width: 0.5, color: Colors.grey[300]),
          Expanded(
            child: InkWell(
              canRequestFocus: false,
              onTap: () => _confirmSubMenuSelection(1),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: ccSelected ? Colors.orange.withOpacity(0.12) : null,
                  borderRadius: const BorderRadius.only(
                    bottomRight: Radius.circular(12),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.push_pin_outlined,
                      size: 14,
                      color: ccSelected ? Colors.orange[700] : Colors.grey[600],
                    ),
                    const SizedBox(width: 4),
                    Text(
                      AppLocalizations.of(context).chat_mentionCcOnly,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            ccSelected ? FontWeight.w600 : FontWeight.normal,
                        color: ccSelected
                            ? Colors.orange[700]
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _confirmSubMenuSelection(int subIndex) {
    final subMenuIdx = _mentionSubMenuIndex;
    if (subMenuIdx == null) return;
    final notify = subIndex == 0;

    final showAll = _mentionAllMatches(_mentionQuery.toLowerCase());
    if (showAll && subMenuIdx == 0) {
      _insertMentionAllDirect(notify);
    } else {
      final filtered = _getFilteredMentionAgents();
      final agentIndex = showAll ? subMenuIdx - 1 : subMenuIdx;
      if (agentIndex >= 0 && agentIndex < filtered.length) {
        _insertMentionDirect(filtered[agentIndex], notify);
      }
    }
    // Ensure focus returns to text field after mention insertion
    _refocusTextField();
  }

  void _scrollToSelectedItem() {
    if (!_mentionScrollController.hasClients) return;
    const itemHeight = 52.0;
    const subMenuHeight = 40.0;
    final index = _mentionSelectedIndex;
    final subMenuIdx = _mentionSubMenuIndex;
    // Calculate offset including sub-menu expansion
    double offset = 0;
    for (int i = 0; i < index; i++) {
      offset += itemHeight;
      if (subMenuIdx != null && subMenuIdx == i) offset += subMenuHeight;
    }
    final viewportHeight = _mentionScrollController.position.viewportDimension;
    final currentOffset = _mentionScrollController.offset;
    final itemBottom = offset + itemHeight;
    if (offset < currentOffset) {
      _mentionScrollController.animateTo(
        offset,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
    } else if (itemBottom > currentOffset + viewportHeight) {
      _mentionScrollController.animateTo(
        itemBottom - viewportHeight,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Desktop input area
  // ---------------------------------------------------------------------------

  Widget _buildDesktopInputArea() {
    // WeChat-style desktop composer:
    // text area on top; attachment icons + Send share one bottom toolbar.
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final iconColor = colorScheme.onSurfaceVariant;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        border: Border(
          top: BorderSide(color: colorScheme.outline, width: 1),
        ),
      ),
      child: TapRegion(
        groupId: _emojiTapGroup,
        child: TapRegion(
          groupId: _attachmentTapGroup,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildPendingAttachmentsPreview(),
              // Multi-line text area
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                // 容器常驻、只换装饰：条件包裹会让 TextField 换父节点，
                // 切换规划模式时会掉焦点。
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: _planModeActive
                        ? colorScheme.primaryContainer.withValues(alpha: 0.25)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _planModeActive
                          ? colorScheme.primary
                          : Colors.transparent,
                      width: 1,
                    ),
                  ),
                  child: Actions(
                    actions: widget.onDesktopPaste != null
                        ? {
                            PasteTextIntent: CallbackAction<PasteTextIntent>(
                              onInvoke: (intent) async {
                                final handled = await widget.onDesktopPaste!();
                                if (!handled) {
                                  // Not a file/image — paste plain text into the controller
                                  final data = await Clipboard.getData(
                                      Clipboard.kTextPlain);
                                  final text = data?.text;
                                  if (text != null && text.isNotEmpty) {
                                    final ctrl = widget.messageController;
                                    final sel = ctrl.selection;
                                    final newText = ctrl.text.replaceRange(
                                      sel.start < 0
                                          ? ctrl.text.length
                                          : sel.start,
                                      sel.end < 0 ? ctrl.text.length : sel.end,
                                      text,
                                    );
                                    final newOffset = (sel.start < 0
                                            ? ctrl.text.length
                                            : sel.start) +
                                        text.length;
                                    ctrl.value = ctrl.value.copyWith(
                                      text: newText,
                                      selection: TextSelection.collapsed(
                                          offset: newOffset),
                                    );
                                  }
                                }
                                return null;
                              },
                            ),
                          }
                        : const {},
                    child: Focus(
                      onKeyEvent: _handleInputKeyEvent,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: 100,
                          maxHeight: 220,
                        ),
                        child: TextField(
                          controller: widget.messageController,
                          focusNode: widget.textFieldFocusNode,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.5,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                          decoration: InputDecoration(
                            hintText: _composerHint(l10n),
                            hintStyle: TextStyle(
                              fontSize: 14,
                              color: Colors.grey[400],
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 8),
                          ),
                          maxLines: null,
                          textInputAction: TextInputAction.newline,
                          enabled: !widget.isLoading,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // Bottom toolbar: icons left, Send right
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 2, 8, 6),
                child: Row(
                  children: [
                    _buildDesktopToolbarIcon(
                      key: _emojiButtonKey,
                      icon: Icons.sentiment_satisfied_alt_outlined,
                      color: iconColor,
                      tooltip: l10n.chat_emojiPanel,
                      onPressed: _toggleDesktopEmojiPopover,
                    ),
                    _buildDesktopToolbarIcon(
                      key: _attachmentButtonKey,
                      icon: Icons.folder_open_outlined,
                      color: iconColor,
                      tooltip: l10n.chat_attachments,
                      onPressed: _toggleDesktopAttachmentPopover,
                    ),
                    if (widget.hasAudioModel && widget.onSendVoice != null)
                      _buildDesktopHoldToTalk(iconColor, l10n),
                    // 芯片单独占中间弹性区。若和 Spacer 一起当 flex 子节点，
                    // 宽松 flex 没用完的份额会堆在行尾，把发送按钮顶离右缘。
                    Expanded(
                      child: Row(
                        children: [
                          if (_sessionModeAvailable) ...[
                            const SizedBox(width: 4),
                            Flexible(
                              fit: FlexFit.loose,
                              child: _buildSessionModeChip(),
                            ),
                          ],
                          if (_modelEntryAvailable) ...[
                            const SizedBox(width: 4),
                            Flexible(
                              fit: FlexFit.loose,
                              child: _buildMainModelChip(),
                            ),
                          ],
                          if (_instructionEntryAvailable) ...[
                            const SizedBox(width: 4),
                            Flexible(
                              fit: FlexFit.loose,
                              child: _buildInstructionChip(),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (widget.isLoading)
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Theme.of(context).primaryColor,
                        ),
                      )
                    else
                      _buildDesktopSendButton(l10n.chat_send),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopToolbarIcon({
    Key? key,
    required IconData icon,
    required Color color,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return IconButton(
      key: key,
      icon: Icon(icon, size: 22),
      color: color,
      onPressed: onPressed,
      tooltip: tooltip,
      splashRadius: 18,
      padding: const EdgeInsets.all(8),
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _buildDesktopSendButton(String label) {
    final enabled = _canSend;
    final primary = Theme.of(context).primaryColor;
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface,
      borderRadius: BorderRadius.circular(4),
      child: InkWell(
        onTap: enabled
            ? () {
                _removeDesktopEmojiOverlay();
                _removeDesktopAttachmentOverlay();
                _requestSend();
              }
            : null,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          constraints: const BoxConstraints(minWidth: 72),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: colorScheme.outline,
              width: 1,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              height: 1.2,
              color: enabled ? primary : Colors.grey[400],
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }

  void _toggleDesktopEmojiPopover() {
    if (_desktopEmojiOpen) {
      _removeDesktopEmojiOverlay();
      return;
    }
    _removeDesktopAttachmentOverlay();
    _showDesktopEmojiOverlay();
  }

  void _showDesktopEmojiOverlay() {
    _removeDesktopEmojiOverlay(updateState: false);

    final overlay = Overlay.of(context, rootOverlay: true);
    final buttonBox =
        _emojiButtonKey.currentContext?.findRenderObject() as RenderBox?;
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    if (buttonBox == null || overlayBox == null || !buttonBox.hasSize) {
      return;
    }

    const popoverWidth = 360.0;
    const popoverHeight = 320.0;
    const caretSize = Size(14, 8);
    const gap = 6.0;
    const edgePadding = 8.0;

    final buttonTopLeft =
        overlayBox.globalToLocal(buttonBox.localToGlobal(Offset.zero));
    final buttonCenterX = buttonTopLeft.dx + buttonBox.size.width / 2;
    final buttonTop = buttonTopLeft.dy;

    var left = buttonCenterX - popoverWidth / 2;
    left = left.clamp(
      edgePadding,
      math.max(edgePadding, overlayBox.size.width - popoverWidth - edgePadding),
    );
    final panelHeight = popoverHeight + caretSize.height;
    var top = buttonTop - gap - panelHeight;
    top = top.clamp(
      edgePadding,
      math.max(edgePadding, overlayBox.size.height - panelHeight - edgePadding),
    );
    // Keep the caret aimed at the emoji button even when the panel is
    // shifted horizontally to stay on-screen.
    final caretLeft = (buttonCenterX - left - caretSize.width / 2)
        .clamp(8.0, popoverWidth - 22.0);

    final primary = Theme.of(context).primaryColor;
    final surface = Theme.of(context).colorScheme.surface;
    final outline = Theme.of(context).colorScheme.outline;

    _emojiOverlay = OverlayEntry(
      builder: (context) {
        return Positioned(
          left: left,
          top: top,
          width: popoverWidth,
          child: TapRegion(
            groupId: _emojiTapGroup,
            onTapOutside: (_) => _removeDesktopEmojiOverlay(),
            child: Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: popoverWidth,
                    height: popoverHeight,
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: EmojiPicker(
                      onEmojiSelected: (_, emoji) =>
                          _insertDesktopEmoji(emoji.emoji),
                      onBackspacePressed: _desktopEmojiBackspace,
                      config: Config(
                        height: popoverHeight,
                        checkPlatformCompatibility: true,
                        emojiViewConfig: EmojiViewConfig(
                          emojiSizeMax: 28,
                          backgroundColor: surface,
                          columns: 8,
                        ),
                        categoryViewConfig: CategoryViewConfig(
                          indicatorColor: primary,
                          iconColorSelected: primary,
                          backgroundColor: surface,
                          dividerColor: outline,
                        ),
                        bottomActionBarConfig: const BottomActionBarConfig(
                          enabled: false,
                        ),
                        searchViewConfig: SearchViewConfig(
                          backgroundColor: surface,
                        ),
                      ),
                    ),
                  ),
                  // Caret pointing down to the emoji button
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.only(left: caretLeft),
                      child: CustomPaint(
                        size: caretSize,
                        painter: _PopoverCaretPainter(color: surface),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    overlay.insert(_emojiOverlay!);
    setState(() => _desktopEmojiOpen = true);
  }

  void _removeDesktopEmojiOverlay({bool updateState = true}) {
    _emojiOverlay?.remove();
    _emojiOverlay = null;
    if (_desktopEmojiOpen) {
      _desktopEmojiOpen = false;
      if (updateState && mounted) setState(() {});
    }
  }

  void _insertDesktopEmoji(String emoji) {
    final ctrl = widget.messageController;
    final text = ctrl.text;
    final selection = ctrl.selection;
    final start = selection.start >= 0 ? selection.start : text.length;
    final end = selection.end >= 0 ? selection.end : text.length;
    final newText = text.replaceRange(start, end, emoji);
    final newOffset = start + emoji.length;
    ctrl.value = ctrl.value.copyWith(
      text: newText,
      selection: TextSelection.collapsed(offset: newOffset),
    );
    _removeDesktopEmojiOverlay();
    // Keep focus in the composer so the user can keep typing.
    widget.textFieldFocusNode.requestFocus();
  }

  void _desktopEmojiBackspace() {
    final ctrl = widget.messageController;
    final text = ctrl.text;
    final selection = ctrl.selection;
    final cursorPos = selection.baseOffset;
    if (cursorPos > 0 && text.isNotEmpty) {
      final newText =
          text.substring(0, cursorPos - 1) + text.substring(cursorPos);
      ctrl.value = ctrl.value.copyWith(
        text: newText,
        selection: TextSelection.collapsed(offset: cursorPos - 1),
      );
    }
    widget.textFieldFocusNode.requestFocus();
  }

  void _toggleDesktopAttachmentPopover() {
    if (_desktopAttachmentOpen) {
      _removeDesktopAttachmentOverlay();
      return;
    }
    _removeDesktopEmojiOverlay();
    _showDesktopAttachmentOverlay();
  }

  void _showDesktopAttachmentOverlay() {
    _removeDesktopAttachmentOverlay(updateState: false);

    final overlay = Overlay.of(context, rootOverlay: true);
    final buttonBox =
        _attachmentButtonKey.currentContext?.findRenderObject() as RenderBox?;
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    if (buttonBox == null || overlayBox == null || !buttonBox.hasSize) {
      return;
    }

    const popoverWidth = 200.0;
    const caretSize = Size(14, 8);
    const gap = 6.0;
    const edgePadding = 8.0;

    final buttonTopLeft =
        overlayBox.globalToLocal(buttonBox.localToGlobal(Offset.zero));
    final buttonCenterX = buttonTopLeft.dx + buttonBox.size.width / 2;
    final buttonTop = buttonTopLeft.dy;

    var left = buttonCenterX - popoverWidth / 2;
    left = left.clamp(
      edgePadding,
      math.max(edgePadding, overlayBox.size.width - popoverWidth - edgePadding),
    );

    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final iconColor = colorScheme.onSurfaceVariant;
    final surface = colorScheme.surface;

    // Fixed height matching two menu rows (+ padding).
    const itemHeight = 44.0;
    const verticalPadding = 8.0;
    const itemCount = 2;
    const popoverHeight = itemCount * itemHeight + verticalPadding * 2;
    final panelHeight = popoverHeight + caretSize.height;
    var top = buttonTop - gap - panelHeight;
    top = top.clamp(
      edgePadding,
      math.max(edgePadding, overlayBox.size.height - panelHeight - edgePadding),
    );
    final caretLeft = (buttonCenterX - left - caretSize.width / 2)
        .clamp(8.0, popoverWidth - 22.0);

    void select(VoidCallback action) {
      _removeDesktopAttachmentOverlay();
      action();
    }

    _attachmentOverlay = OverlayEntry(
      builder: (context) {
        return Positioned(
          left: left,
          top: top,
          width: popoverWidth,
          child: TapRegion(
            groupId: _attachmentTapGroup,
            onTapOutside: (_) => _removeDesktopAttachmentOverlay(),
            child: Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: popoverWidth,
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding:
                          const EdgeInsets.symmetric(vertical: verticalPadding),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildDesktopAttachmentMenuItem(
                            icon: Icons.insert_drive_file_outlined,
                            iconColor: iconColor,
                            label: l10n.chat_file,
                            onTap: () => select(widget.onPickFile),
                          ),
                          _buildDesktopAttachmentMenuItem(
                            icon: Icons.inventory_2_outlined,
                            iconColor: iconColor,
                            label: l10n.chat_storageBag,
                            onTap: () => select(widget.onPickFromStorageBag),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.only(left: caretLeft),
                      child: CustomPaint(
                        size: caretSize,
                        painter: _PopoverCaretPainter(color: surface),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    overlay.insert(_attachmentOverlay!);
    setState(() => _desktopAttachmentOpen = true);
  }

  Widget _buildDesktopAttachmentMenuItem({
    required IconData icon,
    required Color iconColor,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 44,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Icon(icon, size: 20, color: iconColor),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _removeDesktopAttachmentOverlay({bool updateState = true}) {
    _attachmentOverlay?.remove();
    _attachmentOverlay = null;
    if (_desktopAttachmentOpen) {
      _desktopAttachmentOpen = false;
      if (updateState && mounted) setState(() {});
    }
  }

  // ---------------------------------------------------------------------------
  // Mobile input area
  // ---------------------------------------------------------------------------

  Widget _buildMobileInputArea() {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 4,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildPendingAttachmentsPreview(),
            // 输入框上方一条：那一行已塞了 语音 / + / 输入框 / 发送，再塞
            // 图标会挤（§5.1.5），两个 chip 单独占一条。
            if (_sessionModeAvailable ||
                _modelEntryAvailable ||
                _instructionEntryAvailable)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                child: Row(
                  children: [
                    if (_sessionModeAvailable)
                      Flexible(
                        fit: FlexFit.loose,
                        child: _buildSessionModeChip(),
                      ),
                    if (_sessionModeAvailable && _modelEntryAvailable)
                      const SizedBox(width: 6),
                    if (_modelEntryAvailable)
                      Flexible(
                        fit: FlexFit.loose,
                        child: _buildMainModelChip(),
                      ),
                    if (_instructionEntryAvailable) ...[
                      if (_sessionModeAvailable || _modelEntryAvailable)
                        const SizedBox(width: 6),
                      Flexible(
                        fit: FlexFit.loose,
                        child: _buildInstructionChip(),
                      ),
                    ],
                  ],
                ),
              ),
            Row(
              children: [
                if (widget.hasAudioModel)
                  IconButton(
                    icon: Icon(
                      _isVoiceMode
                          ? Icons.keyboard_alt_outlined
                          : Icons.mic_none,
                    ),
                    color: Colors.grey[600],
                    onPressed: () {
                      setState(() {
                        _isVoiceMode = !_isVoiceMode;
                      });
                      if (!_isVoiceMode) {
                        widget.textFieldFocusNode.requestFocus();
                      }
                    },
                  ),
                IconButton(
                  icon: Icon(
                    widget.showAttachmentPanel
                        ? Icons.keyboard_alt_outlined
                        : Icons.add_circle_outline,
                  ),
                  color: Colors.grey[600],
                  onPressed: widget.onToggleAttachmentPanel,
                ),
                Expanded(
                  child: _isVoiceMode
                      ? _buildHoldToTalkButton()
                      : Container(
                          decoration: BoxDecoration(
                            color: _planModeActive
                                ? colorScheme.primaryContainer
                                    .withValues(alpha: 0.3)
                                : colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: _planModeActive
                                  ? colorScheme.primary
                                  : Colors.transparent,
                              width: 1,
                            ),
                          ),
                          child: Focus(
                            onKeyEvent: _handleInputKeyEvent,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 150),
                              child: TextField(
                                controller: widget.messageController,
                                focusNode: widget.textFieldFocusNode,
                                decoration: InputDecoration(
                                  hintText: _composerHint(l10n),
                                  border: InputBorder.none,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                ),
                                maxLines: null,
                                textInputAction: TextInputAction.newline,
                                enabled: !widget.isLoading,
                              ),
                            ),
                          ),
                        ),
                ),
                const SizedBox(width: 8),
                if (!_isVoiceMode)
                  widget.isLoading
                      ? Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Theme.of(context).primaryColor,
                            ),
                          ),
                        )
                      : _canSend
                          ? IconButton(
                              icon: const Icon(Icons.send),
                              color: Theme.of(context).primaryColor,
                              onPressed: _requestSend,
                            )
                          : const SizedBox.shrink(),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Hold to talk button
  // ---------------------------------------------------------------------------

  static const double _voiceCancelDistance = 48;

  void _startVoiceHold() {
    widget.audioRecordingService.startRecording().then((success) {
      if (!success && mounted) {
        showTopToast(
          context,
          AppLocalizations.of(context).chat_micNotAvailable,
          icon: Icons.mic_off,
          color: Colors.orange,
        );
      }
    });
  }

  void _updateVoiceCancelZone(LongPressMoveUpdateDetails details) {
    final cancel = details.offsetFromOrigin.dy < -_voiceCancelDistance;
    if (cancel != widget.isCancelZone) {
      widget.onCancelZoneChanged?.call(cancel);
    }
  }

  Future<void> _endVoiceHold() async {
    final cancel = widget.isCancelZone;
    widget.onCancelZoneChanged?.call(false);
    if (cancel) {
      await widget.audioRecordingService.cancelRecording();
    } else {
      widget.onSendVoice?.call();
    }
  }

  Future<void> _cancelVoiceHold() async {
    widget.onCancelZoneChanged?.call(false);
    // On Samsung devices, edge panel gestures can steal focus and cancel
    // the long press without triggering onLongPressEnd. Stop/cancel the
    // recording so it doesn't keep running in the background.
    if (widget.audioRecordingService.currentState.isRecording) {
      await widget.audioRecordingService.cancelRecording();
    }
  }

  Widget _buildDesktopHoldToTalk(Color iconColor, AppLocalizations l10n) {
    final recording = widget.isRecording;
    return GestureDetector(
      onLongPressStart: (_) => _startVoiceHold(),
      onLongPressMoveUpdate: _updateVoiceCancelZone,
      onLongPressEnd: (_) => _endVoiceHold(),
      onLongPressCancel: _cancelVoiceHold,
      child: Tooltip(
        message: l10n.chat_voiceHoldToTalk,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(
            recording ? Icons.mic : Icons.mic_none,
            size: 22,
            color: recording ? Theme.of(context).colorScheme.error : iconColor,
          ),
        ),
      ),
    );
  }

  Widget _buildHoldToTalkButton() {
    return GestureDetector(
      onLongPressStart: (_) => _startVoiceHold(),
      onLongPressMoveUpdate: _updateVoiceCancelZone,
      onLongPressEnd: (_) => _endVoiceHold(),
      onLongPressCancel: _cancelVoiceHold,
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: widget.isRecording
              ? Theme.of(context).colorScheme.surfaceContainerHigh
              : Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: Theme.of(context).colorScheme.outline,
            width: 0.5,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          widget.isRecording
              ? (widget.isCancelZone
                  ? AppLocalizations.of(context).chat_releaseToCancel
                  : AppLocalizations.of(context).chat_releaseToSend)
              : AppLocalizations.of(context).chat_holdToTalk,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Pending attachments preview
  // ---------------------------------------------------------------------------

  Widget _buildPendingAttachmentsPreview() {
    if (widget.pendingAttachments.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).colorScheme.outline,
            width: 0.5,
          ),
        ),
      ),
      child: SizedBox(
        height: 88,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: widget.pendingAttachments.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (context, index) {
            final att = widget.pendingAttachments[index];
            if (att.type == PendingAttachmentType.image) {
              return _buildImagePreviewItem(att);
            } else {
              return _buildFilePreviewItem(att);
            }
          },
        ),
      ),
    );
  }

  bool _pendingImageOpen = false;

  Future<void> _openPendingImage(PendingAttachment att) async {
    if (_pendingImageOpen) return;
    final gallery = pendingImageGallery(widget.pendingAttachments, att.id);
    if (gallery == null) return;
    _pendingImageOpen = true;
    // 输入框通常还占着键盘，不收起的话全图下半截会被挡住。
    widget.textFieldFocusNode.unfocus();
    try {
      await Navigator.of(context).push(
        PageRouteBuilder(
          opaque: false,
          pageBuilder: (context, animation, secondaryAnimation) {
            return ImageViewerScreen(
              images: gallery.images,
              initialIndex: gallery.index,
            );
          },
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(opacity: animation, child: child);
          },
        ),
      );
    } finally {
      _pendingImageOpen = false;
    }
  }

  Widget _buildImagePreviewItem(PendingAttachment att) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onTap: () => unawaited(_openPendingImage(att)),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.file(
                att.file,
                width: 80,
                height: 80,
                fit: BoxFit.cover,
                // 按 80×80 的显示尺寸解码，避免整份原图进显存。
                cacheWidth:
                    (80 * MediaQuery.devicePixelRatioOf(context)).round(),
                errorBuilder: (context, error, stackTrace) {
                  return Container(
                    width: 80,
                    height: 80,
                    color: Colors.grey[200],
                    child: const Icon(Icons.image, color: Colors.grey),
                  );
                },
              ),
            ),
          ),
        ),
        Positioned(
          top: -6,
          right: -6,
          child: GestureDetector(
            onTap: () => widget.onRemoveAttachment(att),
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.5),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.close, size: 14, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFilePreviewItem(PendingAttachment att) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 160,
          height: 80,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Theme.of(context).colorScheme.outline),
          ),
          child: Row(
            children: [
              const Icon(Icons.insert_drive_file,
                  size: 32, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      att.fileName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      PendingAttachment.formatFileSize(att.fileSize),
                      style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Positioned(
          top: -6,
          right: -6,
          child: GestureDetector(
            onTap: () => widget.onRemoveAttachment(att),
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.5),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.close, size: 14, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Key event handling
  // ---------------------------------------------------------------------------

  KeyEventResult _handleInputKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    // Shift+Tab：切换规划模式（与 Claude Code 一致，肌肉记忆可迁移）。
    // 必须排在 slash 面板之前——面板里 Tab 是「补全命令」。
    if (event.logicalKey == LogicalKeyboardKey.tab &&
        HardwareKeyboard.instance.isShiftPressed &&
        _sessionModeAvailable) {
      unawaited(_togglePlanMode());
      return KeyEventResult.handled;
    }

    // Slash palette takes precedence over mention picker when active: if
    // the user just typed "/", they want slash-command completion, not
    // message send or @mention submenus.
    if (_showSlashPicker) {
      final filtered = _visibleSlashEntries;
      final selectableCount =
          filtered.where((entry) => entry.isSelectable).length;
      if (selectableCount > 0) {
        var selected = _slashSelectedIndex;
        if (selected < 0 ||
            selected >= filtered.length ||
            !filtered[selected].isSelectable) {
          selected = SlashPaletteEntry.firstSelectable(filtered);
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          setState(() {
            _slashSelectedIndex = SlashPaletteEntry.nextSelectable(
              filtered,
              selected,
              1,
            );
          });
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          setState(() {
            _slashSelectedIndex = SlashPaletteEntry.nextSelectable(
              filtered,
              selected,
              -1,
            );
          });
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter) {
          // 选中普通 Slash 命令只插入；选中指令挂胶囊，都不盲发。
          if (widget.messageController.value.composing == TextRange.empty &&
              !HardwareKeyboard.instance.isShiftPressed) {
            unawaited(_applySlashEntry(filtered[selected]));
            return KeyEventResult.handled;
          }
        }
        if (event.logicalKey == LogicalKeyboardKey.tab) {
          unawaited(_applySlashEntry(filtered[selected]));
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          setState(() {
            _showSlashPicker = false;
            _slashTriggerOffset = -1;
            _slashQuery = '';
          });
          return KeyEventResult.handled;
        }
      }
    }

    if (event.logicalKey == LogicalKeyboardKey.enter) {
      if (widget.messageController.value.composing != TextRange.empty) {
        return KeyEventResult.ignored;
      }
      if (HardwareKeyboard.instance.isShiftPressed) {
        return KeyEventResult.ignored;
      }
      if (_showMentionPicker) {
        if (_mentionSubMenuIndex != null) {
          // Confirm sub-menu selection with Enter
          _confirmSubMenuSelection(_mentionSubMenuSelectedIndex);
        } else {
          // Open sub-menu for the selected item
          setState(() {
            _mentionSubMenuIndex = _mentionSelectedIndex;
            _mentionSubMenuSelectedIndex = 0;
          });
          _refocusTextField();
        }
        return KeyEventResult.handled;
      }
      _requestSend();
      _removeDesktopEmojiOverlay();
      _removeDesktopAttachmentOverlay();
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.escape &&
        (_desktopEmojiOpen || _desktopAttachmentOpen)) {
      _removeDesktopEmojiOverlay();
      _removeDesktopAttachmentOverlay();
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.escape && _showMentionPicker) {
      if (_mentionSubMenuIndex != null) {
        setState(() {
          _mentionSubMenuIndex = null;
        });
      } else {
        setState(() {
          _showMentionPicker = false;
        });
        widget.onMentionPickerChanged?.call();
      }
      return KeyEventResult.handled;
    }

    // Left/Right switch sub-menu option when sub-menu is open
    if (_showMentionPicker && _mentionSubMenuIndex != null) {
      if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
        setState(() {
          _mentionSubMenuSelectedIndex = 0;
        });
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
        setState(() {
          _mentionSubMenuSelectedIndex = 1;
        });
        return KeyEventResult.handled;
      }
    }

    // Up/Down always move through members (sub-menu follows the selected item)
    if (event.logicalKey == LogicalKeyboardKey.arrowUp && _showMentionPicker) {
      final totalCount = _getMentionPickerItemCount(_mentionQuery);
      if (totalCount > 0) {
        final newIndex = (_mentionSelectedIndex - 1).clamp(0, totalCount - 1);
        setState(() {
          _mentionSelectedIndex = newIndex;
          // Keep sub-menu open and follow the new selected item
          if (_mentionSubMenuIndex != null) {
            _mentionSubMenuIndex = newIndex;
          }
        });
        WidgetsBinding.instance
            .addPostFrameCallback((_) => _scrollToSelectedItem());
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
        _showMentionPicker) {
      final totalCount = _getMentionPickerItemCount(_mentionQuery);
      if (totalCount > 0) {
        final newIndex = (_mentionSelectedIndex + 1).clamp(0, totalCount - 1);
        setState(() {
          _mentionSelectedIndex = newIndex;
          // Keep sub-menu open and follow the new selected item
          if (_mentionSubMenuIndex != null) {
            _mentionSubMenuIndex = newIndex;
          }
        });
        WidgetsBinding.instance
            .addPostFrameCallback((_) => _scrollToSelectedItem());
      }
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  // ---------------------------------------------------------------------------
  // Mention picker logic
  // ---------------------------------------------------------------------------

  void _detectMentionTrigger() {
    final text = widget.messageController.text;
    final selection = widget.messageController.selection;
    final cursorPos = selection.baseOffset;

    if (cursorPos < 0 || cursorPos > text.length) {
      if (_showMentionPicker) {
        setState(() {
          _showMentionPicker = false;
        });
        widget.onMentionPickerChanged?.call();
      }
      return;
    }

    int atPos = -1;
    for (int i = cursorPos - 1; i >= 0; i--) {
      final char = text[i];
      if (char == '@') {
        if (i == 0 || text[i - 1] == ' ' || text[i - 1] == '\n') {
          atPos = i;
        }
        break;
      }
      if (char == ' ' || char == '\n') break;
    }

    if (atPos >= 0) {
      final query = text.substring(atPos + 1, cursorPos).toLowerCase();
      final totalCount = _getMentionPickerItemCount(query);

      if (totalCount > 0) {
        final wasShowing = _showMentionPicker;
        final queryChanged = query != _mentionQuery;
        setState(() {
          _showMentionPicker = true;
          _mentionQuery = query;
          _mentionTriggerOffset = atPos;
          if (queryChanged) {
            _mentionSelectedIndex = 0;
            _mentionSubMenuIndex = null;
          }
          if (_mentionSelectedIndex >= totalCount) {
            _mentionSelectedIndex = totalCount - 1;
            _mentionSubMenuIndex = null;
          }
        });
        if (!wasShowing) {
          widget.onMentionPickerChanged?.call();
        }
        return;
      }
    }

    if (_showMentionPicker) {
      setState(() {
        _showMentionPicker = false;
      });
      widget.onMentionPickerChanged?.call();
    }
  }

  /// Detect a `/` trigger at a word boundary (line start or preceded by
  /// whitespace), populate the slash palette query from the text between
  /// `/` and the caret. Mirrors [_detectMentionTrigger].
  void _detectSlashTrigger() {
    // Live-resolve the current command list on every call. This sidesteps
    // the race between ACP connection creation and widget subscription:
    // even if [slashCommandsStream] was null when this widget first
    // mounted, the resolver reads directly from the connection on each
    // keystroke, so the palette fires as soon as the agent has pushed or
    // responded with the command list.
    // 只在当前为空时才向连接实时取一次：resolver 的用途是补「挂载时 stream
    // 还没建立」的首启竞态，拿到非空列表后由 stream 订阅负责更新。逐字符
    // 解析会让每次按键都走 getACPConnection → getSlashCommandsSnapshot。
    if (widget.slashCommandsResolver != null && _slashCommands.isEmpty) {
      _slashCommands = widget.slashCommandsResolver!();
    }
    if (_instructionSummaries == null && _instructionEntryAvailable) {
      // changed 事件的重拉正在跑时别用新的 load seq 抢掉它的结果：
      // 否则这次 `/` 面板读失败会让指令分组一直空到下一次按键。
      if (!_handlingInstructionServiceChange && _instructionPrefetch == null) {
        unawaited(_loadInstructionSummaries());
      }
    }
    final entries = SlashPaletteEntry.build(
      commands: _effectiveSlashCommands,
      instructions: _instructionSummaries ?? const <InstructionSet>[],
      instructionGroupLabel: _instructionGroupLabel,
    );
    if (entries.every((entry) => !entry.isSelectable)) {
      if (_showSlashPicker) {
        setState(() {
          _showSlashPicker = false;
          _slashTriggerOffset = -1;
          _slashQuery = '';
        });
      }
      return;
    }

    final text = widget.messageController.text;
    final selection = widget.messageController.selection;
    final cursorPos = selection.baseOffset;

    if (cursorPos < 0 || cursorPos > text.length) {
      if (_showSlashPicker) {
        setState(() => _showSlashPicker = false);
      }
      return;
    }

    int slashPos = -1;
    for (int i = cursorPos - 1; i >= 0; i--) {
      final char = text[i];
      if (char == '/' || char == ' ' || char == '\n' || char == '\t') {
        if (char == '/' &&
            (i == 0 ||
                text[i - 1] == ' ' ||
                text[i - 1] == '\n' ||
                text[i - 1] == '\t')) {
          slashPos = i;
        }
        break;
      }
      // 指令名称可以是中文 / 标点；只按空白分词，遇到路径里的第二个 `/` 就退出。
    }

    if (slashPos >= 0) {
      final query = text.substring(slashPos + 1, cursorPos);
      final filtered = SlashPaletteEntry.filter(entries, query);
      if (filtered.any((entry) => entry.isSelectable)) {
        final queryChanged = query != _slashQuery;
        final first = SlashPaletteEntry.firstSelectable(filtered);
        setState(() {
          _showSlashPicker = true;
          _slashQuery = query;
          _slashTriggerOffset = slashPos;
          if (queryChanged) _slashSelectedIndex = first;
          if (_slashSelectedIndex >= filtered.length ||
              !filtered[_slashSelectedIndex].isSelectable) {
            _slashSelectedIndex = first;
          }
        });
        return;
      }
    }

    if (_showSlashPicker) {
      setState(() {
        _showSlashPicker = false;
        _slashTriggerOffset = -1;
        _slashQuery = '';
      });
    }
  }

  /// Replace the `/<query>` range with `/<cmd.name> ` and dismiss the
  /// palette. Guarded by [_insertingMention] so the resulting text-change
  /// doesn't re-trigger detection in a loop.
  void _applySlashCommand(SlashCommandInfo cmd) {
    if (_slashTriggerOffset < 0) return;
    final text = widget.messageController.text;
    final cursorPos = widget.messageController.selection.baseOffset;
    if (cursorPos < _slashTriggerOffset) return;

    final insert = '/${cmd.name} ';
    final newText = text.substring(0, _slashTriggerOffset) +
        insert +
        text.substring(cursorPos);
    final newCursor = _slashTriggerOffset + insert.length;

    _insertingMention = true;
    widget.messageController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newCursor),
    );
    _insertingMention = false;

    setState(() {
      _showSlashPicker = false;
      _slashTriggerOffset = -1;
      _slashQuery = '';
    });

    // Keep focus in the TextField so the user can keep typing arguments
    // (e.g. `/plan <ticket>`) without having to click back in.
    widget.textFieldFocusNode.requestFocus();
  }

  bool get showSlashPicker => _showSlashPicker;

  bool _mentionAllMatches(String query) {
    return 'all'.contains(query);
  }

  int _getMentionPickerItemCount(String query) {
    final q = query.toLowerCase();
    final agentCount = widget.groupAgents
        .where(
          (a) => a.name.toLowerCase().contains(q),
        )
        .length;
    final allCount = _mentionAllMatches(q) ? 1 : 0;
    return allCount + agentCount;
  }

  List<RemoteAgent> _getFilteredMentionAgents() {
    return widget.groupAgents
        .where(
          (a) => a.name.toLowerCase().contains(_mentionQuery.toLowerCase()),
        )
        .toList();
  }

  void _insertMentionAtCursor(RemoteAgent agent) async {
    final notify = await _showMentionNotifyMenu(agent.name);
    if (notify == null) return;
    _insertMentionDirect(agent, notify);
    // showMenu dismiss animation takes time; use a longer delay to ensure focus
    Future.delayed(const Duration(milliseconds: 200), () {
      if (mounted) widget.textFieldFocusNode.requestFocus();
    });
  }

  void _insertMentionDirect(RemoteAgent agent, bool notify) {
    _insertMentionText('@${agent.name} ');
    _pendingMentions.removeWhere((m) => m.id == agent.id);
    _pendingMentions
        .add(MentionEntry(id: agent.id, name: agent.name, notify: notify));
  }

  void _insertMentionAllDirect(bool notify) {
    _insertMentionText('@all ');
    _pendingMentions.removeWhere((m) => m.id == 'all');
    _pendingMentions.add(MentionEntry(id: 'all', name: 'all', notify: notify));
  }

  Future<bool?> _showMentionNotifyMenu(String name) async {
    final RenderBox? overlayBox =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlayBox == null) return true;
    final overlaySize = overlayBox.size;
    // Position menu near bottom-center of the screen
    final rect = Rect.fromLTWH(
      overlaySize.width / 2 - 80,
      overlaySize.height - 200,
      160,
      0,
    );
    return showMenu<bool>(
      context: context,
      position: RelativeRect.fromSize(rect, overlaySize),
      items: [
        PopupMenuItem<bool>(
          value: true,
          child: Row(
            children: [
              const Icon(Icons.notifications_active_outlined, size: 18),
              const SizedBox(width: 8),
              Text(AppLocalizations.of(context).chat_mentionNotify),
            ],
          ),
        ),
        PopupMenuItem<bool>(
          value: false,
          child: Row(
            children: [
              const Icon(Icons.push_pin_outlined, size: 18),
              const SizedBox(width: 8),
              Text(AppLocalizations.of(context).chat_mentionCcOnly),
            ],
          ),
        ),
      ],
    );
  }

  void _insertMentionText(String mentionText) {
    _insertingMention = true;

    final text = widget.messageController.text;
    final selection = widget.messageController.selection;
    final cursorPos = selection.baseOffset;

    if (_mentionTriggerOffset >= 0 && cursorPos >= 0) {
      final newText = text.substring(0, _mentionTriggerOffset) +
          mentionText +
          text.substring(cursorPos);
      final newCursorPos = _mentionTriggerOffset + mentionText.length;
      widget.messageController.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: newCursorPos),
      );
    } else {
      final newText = text + mentionText;
      widget.messageController.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: newText.length),
      );
    }

    setState(() {
      _showMentionPicker = false;
      _mentionTriggerOffset = -1;
      _mentionQuery = '';
      _mentionSelectedIndex = 0;
      _mentionSubMenuIndex = null;
    });
    widget.onMentionPickerChanged?.call();

    _insertingMention = false;
    _refocusTextField();
  }

  void _refocusTextField() {
    widget.textFieldFocusNode.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.textFieldFocusNode.requestFocus();
        // After the next frame (layout fully settled after widget removal)
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.textFieldFocusNode.requestFocus();
        });
      }
    });
    // Fallback for mobile: touch-up or keyboard events can unfocus after frame callbacks
    Future.delayed(const Duration(milliseconds: 100), () {
      if (mounted && !widget.textFieldFocusNode.hasFocus) {
        widget.textFieldFocusNode.requestFocus();
      }
    });
  }

  /// Public method to insert a mention for a specific agent (called from parent).
  void insertMentionForAgent(RemoteAgent agent) {
    _insertMentionAtCursor(agent);
    // Focus will be requested after the async menu completes inside _insertMentionAtCursor
  }
}

/// Downward-pointing caret under desktop toolbar popovers (WeChat style).
class _PopoverCaretPainter extends CustomPainter {
  _PopoverCaretPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    // Soft shadow under caret
    canvas.drawShadow(path, Colors.black.withValues(alpha: 0.18), 2, true);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _PopoverCaretPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// 模型菜单的一行：选中打勾 + 名称 + 副标题（上游描述 / 路由模型名）。
class _ModelMenuItem extends StatelessWidget {
  const _ModelMenuItem({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.colorScheme,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          Icons.check,
          size: 16,
          color: selected ? colorScheme.primary : Colors.transparent,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: const TextStyle(fontSize: 14)),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  style: TextStyle(
                    fontSize: 11,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

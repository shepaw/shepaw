import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/instruction_message.dart';
import '../models/instruction_set.dart';
import '../peer/services/peer_agent_ids.dart';
import '../service_locator.dart';
import '../services/chat_navigation_service.dart';
import '../services/chat_service.dart';
import '../services/composer_draft_service.dart';
import '../services/instruction_set_service.dart';
import '../services/local_database_service.dart';
import '../services/local_user_identity.dart';
import '../services/she_service.dart';
import '../utils/layout_utils.dart';
import '../widgets/discard_changes_scope.dart';
import 'instruction_set_editor_screen.dart';

/// 指令集：查看 / 新建 / 编辑 / 删除 / 一键执行可复用的任务指令。
///
/// 桌面宽面板是左侧列表 + 右侧就地编辑。窄面板和手机点一条后在本页打开
/// 同一张编辑面。从聊天打开时主按钮把指令填入当前会话；从储物袋打开时
/// 执行会打开所属 Agent 的会话并预填正文。
class InstructionSetScreen extends StatefulWidget {
  /// 当前聊天上下文。非空表示从具体聊天内打开，执行指令时预填当前会话。
  final String? channelId;

  /// 当前聊天的 agent（DM 时有效；群聊为 null，走 [groupFamilyId]）。
  final String? agentId;

  /// 当前群聊的 group family id（群聊时有效）。
  final String? groupFamilyId;

  /// 嵌在桌面右栏时不显示外层返回。
  final bool embedded;

  /// 打开时在桌面分栏里选中这条指令。
  final String? initialInstructionId;

  /// 打开即进入新建态，供输入框里的「新增指令」跳转用。
  final bool startCreating;

  const InstructionSetScreen({
    super.key,
    this.channelId,
    this.agentId,
    this.groupFamilyId,
    this.embedded = false,
    this.initialInstructionId,
    this.startCreating = false,
  });

  @override
  State<InstructionSetScreen> createState() => _InstructionSetScreenState();
}

class _InstructionSetScreenState extends State<InstructionSetScreen> {
  final _service = InstructionSetService.instance;
  final _db = LocalDatabaseService();
  final _search = TextEditingController();

  List<InstructionSet>? _items;
  final Map<String, String> _ownerNames = {};
  String? _selectedId;
  bool _creating = false;

  /// 当前聊天 Agent 的 Hub id（指令里存的是 Hub id）。
  String _currentAgentHubId = '';

  /// 同一次打开详情时保持不变，避免首次自动保存把编辑器拆掉。
  int _detailToken = 0;
  int _loadToken = 0;
  String? _hoveredId;
  InstructionSetEditorScreenState? _editor;

  /// 正在补正文的 id（只有这时才转圈）与补正文失败的 id（给错误态 + 重试）。
  final Set<String> _hydratingIds = <String>{};
  final Set<String> _hydrationFailedIds = <String>{};
  final Set<String> _bodyNotCachedIds = <String>{};
  final Map<String, int> _hydrationRequests = <String, int>{};
  String? _lastStatusMessage;

  bool get _fillCurrent {
    final id = widget.channelId;
    return id != null && id.isNotEmpty;
  }

  /// 这条指令能不能直接填进当前会话。
  ///
  /// 公共指令可以；私有指令只有属于当前 Agent 时才可以。别的 Agent 的
  /// 私有指令必须路由回它，不能发给当前会话里的 Agent。
  bool _canFillCurrent(InstructionSet item) {
    if (!_fillCurrent) return false;
    if (item.isPublic) return true;
    final current = _currentAgentHubId.trim();
    return current.isNotEmpty && item.ownerAgentId == current;
  }

  @override
  void initState() {
    super.initState();
    final initial = widget.initialInstructionId;
    if (initial != null && initial.isNotEmpty) _selectedId = initial;
    _creating = widget.startCreating;
    _service.addListener(_onServiceChanged);
    unawaited(_load().catchError((_) {}));
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceChanged);
    _search.dispose();
    super.dispose();
  }

  void _onServiceChanged() {
    if (mounted) unawaited(_load().catchError((_) {}));
  }

  List<String> _statusLines(AppLocalizations l10n) {
    final drainError = _service.lastDrainError;
    final commandError = _service.lastCommandError;
    return <String>[
      if (_service.readOnly) l10n.instructionSet_permissionDenied,
      if (drainError != null)
        l10n.instructionSet_syncFailed(drainError.toString()),
      if (drainError == null &&
          commandError != null &&
          !_service.readOnly)
        l10n.instructionSet_saveFailed(commandError.toString()),
    ];
  }

  void _showServiceStatusIfNeeded() {
    if (!mounted) return;
    final lines = _statusLines(_l10n);
    if (lines.isEmpty) {
      _lastStatusMessage = null;
      return;
    }
    final message = lines.join('\n');
    if (message == _lastStatusMessage) return;
    _lastStatusMessage = message;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _retrySync() async {
    try {
      // 显式重试：清掉权限门 pause 与行级退避，立刻把所有待上送行再试一次。
      await _service.drainPending(force: true);
    } catch (_) {
      // 错误已由服务记进 lastDrainError / lastCommandError，状态条会展示。
    }
    if (!mounted) return;
    await _load().catchError((_) {});
  }

  Widget? _buildStatusBanner(AppLocalizations l10n) {
    final lines = _statusLines(l10n);
    if (lines.isEmpty) return null;
    return Material(
      color: Theme.of(context).colorScheme.errorContainer,
      child: SafeArea(
        bottom: false,
        child: ListTile(
          dense: true,
          leading: const Icon(Icons.warning_amber_outlined),
          title: Text(
            lines.join('\n'),
            style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
          ),
          trailing: const Icon(Icons.refresh),
          onTap: () => unawaited(_retrySync()),
        ),
      ),
    );
  }

  Future<void> _load() async {
    final token = ++_loadToken;
    try {
      final items = await _service.list();
      final agents = await _db.getAllRemoteAgents();
      final currentAgent = widget.agentId?.trim() ?? '';
      final currentHubId = currentAgent.isEmpty
          ? ''
          : await _service.canonicalAgentId(currentAgent);

      final names = <String, String>{};
      for (final agent in agents) {
        names[agent.id] = agent.name;
        // 指令里存 Hub id；名册卡片行 id 与它不是同一个值。
        names[hubAgentIdOf(agent)] = agent.name;
      }
      for (final item in items) {
        if (item.ownerAgentId.trim().isEmpty) continue;
        if (item.ownerAgentName.isNotEmpty) {
          names[item.ownerAgentId] = item.ownerAgentName;
        } else if (!names.containsKey(item.ownerAgentId)) {
          names[item.ownerAgentId] = item.ownerAgentId;
        }
      }

      if (!mounted || token != _loadToken) return;
      setState(() {
        _items = items;
        _currentAgentHubId = currentHubId;
        _ownerNames.addAll(names);
        if (!_creating &&
            _selectedId != null &&
            items.every((s) => s.id != _selectedId)) {
          _selectedId = null;
        }
      });
      _showServiceStatusIfNeeded();
      final selectedId = _selectedId;
      if (!_creating && selectedId != null) {
        final selected =
            items.where((item) => item.id == selectedId).firstOrNull;
        if (selected != null &&
            selected.content.isEmpty &&
            !_hydrationFailedIds.contains(selectedId)) {
          unawaited(_hydrateSelected(selectedId, token: token));
        }
      }
    } catch (error) {
      if (!mounted || token != _loadToken) return;
      final lines = <String>[..._statusLines(_l10n), error.toString()];
      final message = lines.join('\n');
      if (message == _lastStatusMessage) return;
      _lastStatusMessage = message;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(message)),
      );
    }
  }

  /// Hub `instructions.list` 不返回正文；打开详情 / 执行前按 id 单独取一次。
  /// [token] 防止慢回包覆写新列表；失败或正文为空不再无限转圈。
  Future<void> _hydrateSelected(String id, {required int token}) async {
    if (!mounted || token != _loadToken) return;
    final request = (_hydrationRequests[id] ?? 0) + 1;
    _hydrationRequests[id] = request;
    setState(() {
      _hydratingIds.add(id);
      _hydrationFailedIds.remove(id);
      _bodyNotCachedIds.remove(id);
    });
    InstructionSet? full;
    try {
      full = await _service.getById(id);
    } catch (_) {}
    if (!mounted) {
      _hydratingIds.remove(id);
      _hydrationRequests.remove(id);
      return;
    }
    // changed 事件已开启新一轮补水时，旧请求只负责清掉自己的 spinner，
    // 绝不覆写新列表，也绝不永久留在 _hydratingIds 里转圈。
    if (_hydrationRequests[id] != request) return;
    _hydrationRequests.remove(id);
    final stale = token != _loadToken;
    final notCached =
        full != null && full.cached && full.content.trim().isEmpty;
    setState(() {
      _hydratingIds.remove(id);
      if (stale) {
        _hydrationFailedIds.remove(id);
        _bodyNotCachedIds.remove(id);
        return;
      }
      if (full != null && full.content.isNotEmpty) {
        _hydrationFailedIds.remove(id);
        _bodyNotCachedIds.remove(id);
      } else {
        _hydrationFailedIds.add(id);
        if (notCached) {
          _bodyNotCachedIds.add(id);
        } else {
          _bodyNotCachedIds.remove(id);
        }
      }
      _items = _items?.map((item) {
        if (item.id != id) return item;
        if (full != null) return full;
        return item.copyWith(content: item.bodyPreview ?? '');
      }).toList();
    });
  }

  AppLocalizations get _l10n => AppLocalizations.of(context);

  String _ownerLabel(String ownerId) {
    if (ownerId.trim().isEmpty) return _l10n.instructionSet_public;
    if (ownerId == SheService.sheId) return _l10n.she_name;
    return _ownerNames[ownerId] ?? ownerId;
  }

  bool _wideFor(BoxConstraints constraints) =>
      LayoutUtils.isDesktopLayout(context) && constraints.maxWidth >= 720;

  bool _matches(InstructionSet item) {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    // Hub `list` 不返回 content；正文搜索用 body_preview，离线行才退回 content。
    final body = item.bodyPreview?.trim().isNotEmpty == true
        ? item.bodyPreview!
        : item.content;
    return item.name.toLowerCase().contains(q) ||
        (item.description ?? '').toLowerCase().contains(q) ||
        body.toLowerCase().contains(q);
  }

  Future<void> _startCreate() async {
    if (!await _releaseEditor()) return;
    if (!mounted) return;
    setState(() {
      _detailToken++;
      _creating = true;
      _selectedId = null;
    });
  }

  Future<void> _select(InstructionSet item) async {
    if (!_creating && item.id == _selectedId) return;
    if (!await _releaseEditor()) return;
    if (!mounted) return;
    setState(() {
      _detailToken++;
      _creating = false;
      _selectedId = item.id;
      _hydrationFailedIds.remove(item.id);
    });
    if (item.content.isEmpty) {
      unawaited(_hydrateSelected(item.id, token: _loadToken));
    }
  }

  Future<void> _closeDetail() async {
    if (!await _releaseEditor()) return;
    if (!mounted) return;
    setState(() {
      _creating = false;
      _selectedId = null;
    });
  }

  /// 能落盘的先写入。名称或正文还空着、写不进去时，再问要不要放弃。
  Future<bool> _releaseEditor() async {
    final editor = _editor;
    if (editor == null) return true;
    if (editor.hasUnsavedNewDraft) {
      final saved = await editor.flush();
      if (saved != null || !mounted) return mounted;
      final discard = await confirmDiscardChanges(context);
      return discard && mounted;
    }
    await editor.flush();
    return mounted;
  }

  void _setEditor(InstructionSetEditorScreenState state,
      {required bool active}) {
    if (active) {
      _editor = state;
    } else if (identical(_editor, state)) {
      _editor = null;
    }
  }

  void _onPersisted(InstructionSet saved, {required bool created}) {
    setState(() {
      final rest = _items?.where((e) => e.id != saved.id).toList() ?? [];
      _items = [saved, ...rest];
      if (saved.ownerAgentId.trim().isNotEmpty &&
          saved.ownerAgentName.isNotEmpty) {
        _ownerNames[saved.ownerAgentId] = saved.ownerAgentName;
      }
      if (created) {
        _creating = false;
        _selectedId = saved.id;
      }
    });
  }

  Future<void> _onDeleted(InstructionSet item) async {
    setState(() {
      _items = _items?.where((e) => e.id != item.id).toList();
      if (_selectedId == item.id) _selectedId = null;
      _creating = false;
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_l10n.instructionSet_deleted(item.name))),
    );
  }

  Future<void> _showHistory(InstructionSet item) async {
    var latest = item;
    if (_editor != null && item.id == _selectedId) {
      final saved = await _editor!.flush(notify: true);
      if (saved == null || !mounted) return;
      latest = saved;
    }
    await showInstructionHistorySheet(
      context,
      item: latest,
      onRestored: _onRestored,
    );
  }

  void _onRestored(InstructionSet restored) {
    if (!mounted) return;
    setState(() {
      final rest = _items?.where((e) => e.id != restored.id).toList() ?? [];
      _items = [restored, ...rest];
      // 让内嵌编辑器按恢复后的正文重建，避免旧控制器继续显示旧版本。
      _detailToken++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = _l10n;
    final items = _items;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = _wideFor(constraints);
        final selected = _selectedItem(items);
        final showingNarrowDetail = !wide && (_creating || selected != null);
        final hideOuterAppBar = widget.embedded && wide;
        final banner = _buildStatusBanner(l10n);
        final content = items == null
            ? const Center(child: CircularProgressIndicator())
            : wide
                ? Row(
                    children: [
                      SizedBox(
                        width: 300,
                        child: _buildListPane(
                          l10n,
                          items,
                          wide: true,
                          showHeader: hideOuterAppBar,
                        ),
                      ),
                      VerticalDivider(
                        width: 1,
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                      Expanded(child: _buildDetail(l10n, selected)),
                    ],
                  )
                : showingNarrowDetail
                    ? _buildDetail(l10n, selected)
                    : _buildListPane(l10n, items,
                        wide: false, showHeader: false);
        return Scaffold(
          appBar: hideOuterAppBar
              ? null
              : AppBar(
                  title: Text(showingNarrowDetail
                      ? (_creating
                          ? l10n.instructionSet_create
                          : (selected?.name ?? l10n.instructionSet_title))
                      : l10n.instructionSet_title),
                  elevation: widget.embedded ? 0 : null,
                  automaticallyImplyLeading:
                      !widget.embedded && !showingNarrowDetail,
                  leading: showingNarrowDetail
                      ? BackButton(onPressed: () => unawaited(_closeDetail()))
                      : null,
                  actions: [
                    if (selected != null)
                      IconButton(
                        tooltip: l10n.instructionSet_history,
                        icon: const Icon(Icons.history),
                        onPressed: () => unawaited(_showHistory(selected)),
                      ),
                    if (!showingNarrowDetail)
                      IconButton(
                        tooltip: l10n.instructionSet_create,
                        icon: const Icon(Icons.add),
                        onPressed: () => unawaited(_startCreate()),
                      ),
                  ],
                ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (banner != null) banner,
              Expanded(child: content),
            ],
          ),
        );
      },
    );
  }

  InstructionSet? _selectedItem(List<InstructionSet>? items) {
    if (items == null || _selectedId == null) return null;
    for (final item in items) {
      if (item.id == _selectedId) return item;
    }
    return null;
  }

  Widget _buildDetail(AppLocalizations l10n, InstructionSet? selected) {
    final editor = InstructionSetEditorScreen(
      key: ValueKey('instruction-detail-$_detailToken'),
      item: _creating ? null : selected,
      embedded: true,
      fillCurrentChat: _fillCurrent,
      currentAgentId: _currentAgentHubId.isEmpty ? null : _currentAgentHubId,
      onEditorReady: _setEditor,
      onPersisted: _onPersisted,
      onRun: _runInstruction,
      onDeleted: (item) => unawaited(_onDeleted(item)),
    );
    // 失败 / 未缓存态必须先于 spinner：changed 事件期间旧请求早退时，
    // 不能因为 _hydratingIds 残留而永久转圈。
    if (!_creating &&
        selected != null &&
        _hydrationFailedIds.contains(selected.id)) {
      final notCached = _bodyNotCachedIds.contains(selected.id);
      final scheme = Theme.of(context).colorScheme;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: notCached ? scheme.surfaceContainerHighest : scheme.errorContainer,
            child: ListTile(
              dense: true,
              leading: Icon(notCached ? Icons.info_outline : Icons.error_outline),
              title: Text(notCached
                  ? l10n.chat_instructionBodyNotCached
                  : l10n.chat_instructionLoadFailed),
              trailing: IconButton(
                tooltip: l10n.common_retry,
                icon: const Icon(Icons.refresh),
                onPressed: () => unawaited(
                  _hydrateSelected(selected.id, token: _loadToken),
                ),
              ),
            ),
          ),
          Expanded(child: editor),
        ],
      );
    }
    if (!_creating &&
        selected != null &&
        selected.content.isEmpty &&
        _hydratingIds.contains(selected.id)) {
      // Hub `list` 是轻量摘要；只在补正文的请求还在飞的时候转圈。
      return const Center(child: CircularProgressIndicator());
    }
    if (!_creating && selected == null) {
      final scheme = Theme.of(context).colorScheme;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.playlist_add_check_outlined,
                size: 40, color: scheme.outline),
            const SizedBox(height: 12),
            Text(
              l10n.instructionSet_pickHint,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      );
    }
    return editor;
  }

  Widget _buildListPane(
    AppLocalizations l10n,
    List<InstructionSet> items, {
    required bool wide,
    required bool showHeader,
  }) {
    final theme = Theme.of(context);
    final visible = items.where(_matches).toList();
    final groups = <String, List<InstructionSet>>{};
    final owners = <String>[];
    // 公共指令排在最前，其余按指定 Agent 分组。
    final ordered = [
      ...visible.where((item) => item.isPublic),
      ...visible.where((item) => !item.isPublic),
    ];
    for (final item in ordered) {
      groups.putIfAbsent(item.ownerAgentId, () {
        owners.add(item.ownerAgentId);
        return [];
      }).add(item);
    }
    final showHeaders = owners.length > 1;
    final entries = <(String?, InstructionSet?)>[
      for (final owner in owners) ...[
        if (showHeaders) (owner, null),
        for (final item in groups[owner]!) (null, item),
      ],
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader)
          SizedBox(
            height: kToolbarHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.instructionSet_title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.instructionSet_create,
                    icon: const Icon(Icons.add),
                    onPressed: () => unawaited(_startCreate()),
                  ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            controller: _search,
            decoration: InputDecoration(
              hintText: l10n.common_search,
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 18),
              filled: true,
              fillColor: theme.colorScheme.surfaceContainerHighest,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        Expanded(
          child: visible.isEmpty
              ? _buildEmpty(l10n, searching: _search.text.trim().isNotEmpty)
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
                  itemCount: entries.length,
                  itemBuilder: (context, index) {
                    final header = entries[index].$1;
                    if (header != null) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
                        child: Text(
                          _ownerLabel(header),
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      );
                    }
                    final item = entries[index].$2!;
                    return _InstructionRow(
                      item: item,
                      badge: item.isBuiltin ? l10n.instructionSet_builtin : null,
                      subtitle: item.description?.trim().isNotEmpty == true
                          ? item.description!.trim()
                          : null,
                      selected: item.id == _selectedId && !_creating,
                      showRun: wide &&
                          (_hoveredId == item.id || item.id == _selectedId),
                      runLabel: _canFillCurrent(item)
                          ? l10n.instructionSet_fillCurrent
                          : l10n.instructionSet_run,
                      onHover: (hover) => setState(() {
                        _hoveredId = hover ? item.id : null;
                      }),
                      onTap: () => unawaited(_select(item)),
                      onRun: () => unawaited(_runFromRow(item)),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildEmpty(AppLocalizations l10n, {required bool searching}) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              searching ? Icons.search_off : Icons.playlist_add_check_outlined,
              size: 48,
              color: scheme.outline,
            ),
            const SizedBox(height: 12),
            Text(
              searching
                  ? l10n.instructionSet_noMatch
                  : l10n.instructionSet_empty,
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _runFromRow(InstructionSet item) async {
    if (item.id == _selectedId && _editor != null) {
      final latest = await _editor!.flush(notify: true);
      if (latest == null) return;
      await _runInstruction(latest);
      return;
    }
    await _runInstruction(item);
  }

  Future<void> _runInstruction(InstructionSet item) async {
    final l10n = _l10n;
    final chatService = getIt<ChatService>();
    const userId = LocalUserIdentity.id;
    // 公共指令没有指定 Agent：当前会话可直接执行，没有会话时交给惜宝。
    final ownerId = item.isPublic ? SheService.sheId : item.ownerAgentId;
    // Hub `list` 只给摘要；挂胶囊前按 id 取完整正文快照。
    InstructionSet fullItem = item;
    try {
      fullItem = await _service.getById(item.id) ?? item;
    } catch (_) {}
    if (!mounted) return;
    if (fullItem.content.trim().isEmpty) {
      // 离线读到空正文 cached 行时绝不挂空胶囊 / 发空消息。
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(fullItem.cached
              ? l10n.chat_instructionBodyNotCached
              : l10n.chat_instructionLoadFailed),
        ),
      );
      return;
    }
    final pill = _pillFor(fullItem);

    final currentChannelId = widget.channelId;
    // 只有公共指令和「属于当前 Agent 的私有指令」能填进当前会话。
    // 别的 Agent 的私有指令必须路由回它，不能借当前会话发出去。
    if (currentChannelId != null &&
        currentChannelId.isNotEmpty &&
        _canFillCurrent(item)) {
      // 统一挂胶囊：不把长正文灌进输入框，也不覆盖已有草稿 / 附件 / 引用。
      getIt<ComposerDraftService>().attachInstruction(
        currentChannelId,
        pill,
        agentId: widget.agentId,
        groupFamilyId: widget.groupFamilyId,
      );
      if (mounted) Navigator.pop(context);
      return;
    }

    // 指令里存 Hub id；打开会话 / 派发要用本机行 id。
    final localOwnerId = item.isPublic
        ? SheService.sheId
        : await _service.localAgentId(ownerId);
    final channelId =
        await chatService.getLatestActiveChannelId(userId, localOwnerId) ??
            chatService.generateChannelId(userId, localOwnerId);

    var ownerName = item.ownerAgentName;
    String? ownerAvatar;
    if (localOwnerId == SheService.sheId) {
      ownerName = l10n.she_name;
      ownerAvatar = SheService.sheAvatar;
    } else {
      final agent = await _db.getRemoteAgentById(localOwnerId);
      ownerName = (ownerName.isNotEmpty ? ownerName : agent?.name) ?? ownerId;
      ownerAvatar = agent?.avatar;
    }

    getIt<ComposerDraftService>().attachInstruction(
      channelId,
      pill,
      agentId: localOwnerId,
    );

    await ChatNavigationService.instance.openChannel(
      channelId: channelId,
      agentId: localOwnerId,
      agentName: ownerName,
      agentAvatar: ownerAvatar,
    );
  }

  AttachedInstruction _pillFor(InstructionSet item) => AttachedInstruction(
        id: item.id,
        name: item.name,
        contentSnapshot: item.content,
        revision: item.current,
        builtinId: item.builtinId,
        sendOnSelect: item.shouldSendOnSelect,
        variables: InstructionVariable.initialValues(item.content),
      );
}

class _InstructionRow extends StatelessWidget {
  const _InstructionRow({
    required this.item,
    required this.subtitle,
    this.badge,
    required this.selected,
    required this.showRun,
    required this.runLabel,
    required this.onHover,
    required this.onTap,
    required this.onRun,
  });

  final InstructionSet item;
  final String? subtitle;
  final String? badge;
  final bool selected;
  final bool showRun;
  final String runLabel;
  final ValueChanged<bool> onHover;
  final VoidCallback onTap;
  final VoidCallback onRun;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MouseRegion(
      onEnter: (_) => onHover(true),
      onExit: (_) => onHover(false),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Material(
          color: selected
              ? scheme.primary.withValues(alpha: 0.08)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            child: Row(
              children: [
                Container(
                  width: 3,
                  height: 36,
                  margin: const EdgeInsets.only(left: 4),
                  decoration: BoxDecoration(
                    color: selected ? scheme.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                item.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (badge != null) ...[
                              const SizedBox(width: 4),
                              Text(
                                badge!,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: scheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (showRun)
                  IconButton(
                    tooltip: runLabel,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.play_arrow_rounded,
                      color: selected ? scheme.primary : scheme.outline,
                    ),
                    onPressed: onRun,
                  )
                else
                  const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

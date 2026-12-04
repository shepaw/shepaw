import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/instruction_set.dart';
import '../models/remote_agent.dart';
import '../peer/services/peer_agent_ids.dart';
import '../services/instruction_set_service.dart';
import '../services/local_database_service.dart';
import '../services/she_service.dart';
import '../theme/app_theme.dart';
import '../widgets/agent_list_avatar.dart';
import '../widgets/discard_changes_scope.dart';
import '../widgets/form_bottom_bar.dart';
import 'jade_slip_agent_picker.dart';

/// 管理页 / 编辑器共用的「历史版本」抽屉。
///
/// 恢复会写成新 revision，历史链不会被截断；成功后由 [onRestored] 刷新页面。
Future<void> showInstructionHistorySheet(
  BuildContext context, {
  required InstructionSet item,
  required ValueChanged<InstructionSet> onRestored,
}) async {
  final l10n = AppLocalizations.of(context);
  final List<InstructionRevision> revisions;
  try {
    revisions = await InstructionSetService.instance.history(id: item.id);
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.common_operationFailed('$error'))),
      );
    }
    return;
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      return SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  l10n.instructionSet_history,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (revisions.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(child: Text(l10n.instructionSet_historyEmpty)),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: revisions.length,
                    itemBuilder: (context, index) {
                      final revision = revisions[index];
                      return ListTile(
                        leading: CircleAvatar(
                          radius: 16,
                          child: Text(
                            '${revision.revision}',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                        title: Text(
                          '${_formatRevisionTime(revision.updatedAt)} · '
                          '${revision.updatedBy.isEmpty ? '—' : revision.updatedBy}',
                        ),
                        subtitle: Text(
                          revision.preview,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: TextButton(
                          onPressed: () async {
                            try {
                              final restored = await InstructionSetService
                                  .instance
                                  .rollback(
                                id: item.id,
                                revision: revision.revision,
                              );
                              if (!sheetContext.mounted) return;
                              Navigator.pop(sheetContext);
                              onRestored(restored);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content:
                                        Text(l10n.instructionSet_restored),
                                  ),
                                );
                              }
                            } catch (error) {
                              if (sheetContext.mounted) {
                                ScaffoldMessenger.of(sheetContext).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      l10n.common_operationFailed('$error'),
                                    ),
                                  ),
                                );
                              }
                            }
                          },
                          child: Text(l10n.instructionSet_restore),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

String _formatRevisionTime(int millis) {
  if (millis <= 0) return '';
  final local = DateTime.fromMillisecondsSinceEpoch(millis).toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

/// 指令集新建 / 编辑。
///
/// [embedded] 为 true 时就地编辑（桌面主从、窄面板详情）。
/// 已有指令停笔后自动保存；新建草稿要显式点保存，名称和正文都填了才落盘。
/// 为 false 时是独立页：显式保存后 pop 回指令名称（储物袋文件预览）。
class InstructionSetEditorScreen extends StatefulWidget {
  /// 非空表示编辑该指令；为空表示新建。
  final InstructionSet? item;

  final bool embedded;

  /// 从当前对话打开时，主按钮是「填入当前对话」。
  final bool fillCurrentChat;

  /// 当前聊天 Agent 的 Hub id；私有指令只有归它时才能填入当前会话。
  final String? currentAgentId;

  /// 长按消息「更多」→「存为指令」打开新建页时预填的名称 / 正文。
  final String? initialName;
  final String? initialContent;

  /// 编辑态挂载 / 卸载。父级用它在执行前先落盘。
  final void Function(InstructionSetEditorScreenState state,
      {required bool active})? onEditorReady;

  /// 新建或更新已写入数据库。
  final void Function(InstructionSet saved, {required bool created})?
      onPersisted;

  /// 主按钮。为空则不显示（储物袋预览只编辑）。
  final Future<void> Function(InstructionSet item)? onRun;

  final ValueChanged<InstructionSet>? onDeleted;

  const InstructionSetEditorScreen({
    super.key,
    this.item,
    this.embedded = false,
    this.fillCurrentChat = false,
    this.currentAgentId,
    this.initialName,
    this.initialContent,
    this.onEditorReady,
    this.onPersisted,
    this.onRun,
    this.onDeleted,
  });

  @override
  State<InstructionSetEditorScreen> createState() =>
      InstructionSetEditorScreenState();
}

class InstructionSetEditorScreenState
    extends State<InstructionSetEditorScreen> {
  final _service = InstructionSetService.instance;
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  late final TextEditingController _contentController;

  List<RemoteAgent> _agents = const [];
  late String _ownerId;
  String? _pickedName;
  String? _pickedAvatar;
  InstructionSet? _current;
  bool _saving = false;
  bool _queued = false;
  Timer? _debounce;

  /// 正在编辑的本地行 id：离线打开 v41 前的遗留行时，先让服务占位，
  /// 避免首次上线 drain 把编辑前正文上送 / 删行（R4-3）。
  String? _heldInstructionId;

  static const _autosaveDelay = Duration(milliseconds: 500);

  bool get _isEditing => _current != null;

  /// 当前草稿能否直接填入当前会话：公共指令、或归当前 Agent 的私有指令。
  bool get _canFillCurrent {
    if (!widget.fillCurrentChat) return false;
    final owner = _ownerId.trim();
    if (owner.isEmpty) return true;
    return owner == (widget.currentAgentId?.trim() ?? '');
  }

  /// 新建还没落盘，且用户已经改过表单。离开时由父级询问是否放弃。
  bool get hasUnsavedNewDraft =>
      widget.item == null && _current == null && _pageDirty;

  /// 独立页显式保存。内嵌页的新建草稿也显式保存：名称和正文齐了才能落盘，
  /// 不能靠停笔自动保存把半成品写成一条指令。已有指令仍停笔后自动保存。
  bool get _explicitSave => !widget.embedded || widget.item == null;

  /// 已落盘，且当前输入与库里的记录一致。
  bool get _clean {
    final current = _current;
    if (current == null) return false;
    return _nameController.text.trim() == current.name &&
        _descController.text.trim() == (current.description ?? '') &&
        _contentController.text.trim() == current.content &&
        _ownerId == current.ownerAgentId;
  }

  final _discardKey = GlobalKey<DiscardChangesScopeState>();

  bool get _pageDirty {
    final item = widget.item;
    if (item == null) {
      return _nameController.text.trim().isNotEmpty ||
          _descController.text.trim().isNotEmpty ||
          _contentController.text.trim().isNotEmpty ||
          _ownerId.trim().isNotEmpty;
    }
    return _nameController.text != item.name ||
        _descController.text != (item.description ?? '') ||
        _contentController.text != item.content ||
        _ownerId != item.ownerAgentId;
  }

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    _current = item;
    if (item != null) {
      _heldInstructionId = item.id;
      _service.beginInstructionEdit(item.id);
    }
    _nameController = TextEditingController(
      text: item?.name ?? widget.initialName ?? '',
    );
    _descController = TextEditingController(text: item?.description ?? '');
    _contentController = TextEditingController(
      text: item?.content ?? widget.initialContent ?? '',
    );
    // 默认不指定 Agent：公共指令，所有 Agent 可见。
    _ownerId = item?.ownerAgentId ?? '';
    unawaited(_loadAgents());
    widget.onEditorReady?.call(this, active: true);
  }

  Future<void> _loadAgents() async {
    final agents = await LocalDatabaseService().getAllRemoteAgents();
    if (!mounted) return;
    setState(() => _agents = agents);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    widget.onEditorReady?.call(this, active: false);
    if (_heldInstructionId != null) {
      _service.releaseInstructionEdit(_heldInstructionId!);
      _heldInstructionId = null;
    }
    _nameController.dispose();
    _descController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  void _onEdited() {
    // 新建草稿等用户点保存；已落盘的指令继续停笔自动保存。
    if (widget.embedded && _current != null) _schedule();
    setState(() {});
  }

  @override
  void didUpdateWidget(InstructionSetEditorScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.item;
    final current = _current;
    if (next != null && current != null && next.id == current.id) {
      _current = next;
    }
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(_autosaveDelay, () {
      unawaited(flush());
    });
  }

  /// 把当前输入写入数据库。名称或正文为空时不写。
  /// [newRevision] 只由显式「保存新版本」触发；停笔自动保存保持 false，
  /// 让 Hub 按同一编辑会话合并 revision。
  Future<InstructionSet?> flush({
    bool notify = false,
    bool newRevision = false,
  }) async {
    _debounce?.cancel();
    if (_saving) {
      _queued = true;
      return _current;
    }
    final name = _nameController.text.trim();
    final content = _contentController.text.trim();
    if (name.isEmpty || content.isEmpty) {
      if (notify && mounted) {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(name.isEmpty
                ? l10n.instructionSet_nameRequired
                : l10n.instructionSet_contentRequired),
          ),
        );
      }
      return null;
    }
    final desc = _descController.text.trim();
    final current = _current;
    if (current != null &&
        !newRevision &&
        current.name == name &&
        (current.description ?? '') == desc &&
        current.content == content &&
        current.ownerAgentId == _ownerId) {
      return current;
    }
    if (current != null) {
      _heldInstructionId = current.id;
      _service.beginInstructionEdit(current.id);
    }
    return _persist(
      name: name,
      content: content,
      newRevision: newRevision,
    );
  }

  Future<InstructionSet?> _persist({
    required String name,
    required String content,
    bool newRevision = false,
  }) async {
    final l10n = AppLocalizations.of(context);
    setState(() => _saving = true);
    final created = _current == null;
    try {
      final ownerName = _ownerId.trim().isEmpty ? '' : _ownerName(l10n);
      final saved = created
          ? await _service.create(
              name: name,
              description: _descController.text,
              content: content,
              ownerAgentId: _ownerId,
              ownerAgentName: ownerName,
            )
          : await _service.update(
              id: _current!.id,
              name: name,
              description: _descController.text,
              content: content,
              ownerAgentId: _ownerId,
              ownerAgentName: ownerName,
              newRevision: newRevision,
            );
      widget.onPersisted?.call(saved, created: created);
      if (!mounted) return saved;
      setState(() {
        _current = saved;
        _saving = false;
      });
      return saved;
    } catch (e) {
      if (!mounted) return null;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.instructionSet_saveFailed('$e'))),
      );
      return null;
    } finally {
      // flush 已把用户当前正文落盘：释放编辑占位，让服务按新正文排程上送。
      // 释放前不 drain，编辑器就绝不会拿到旧快照被删后的 `not_found`。
      final heldId = _heldInstructionId;
      if (heldId != null) {
        unawaited(_service.endInstructionEdit(heldId));
      }
      if (_queued) {
        _queued = false;
        if (mounted && widget.embedded && _current != null) _schedule();
      }
    }
  }

  /// 指令里存的是 Hub agent id；本机行 id 只在选择器里用。
  ///
  /// 对端 Agent 在本机可能是名册卡片 UUID，而主机侧只认 Hub id，必须转换，
  /// 否则「指定给这个 Agent」在主机上看不到这条指令。
  String _hubIdOf(String localId) {
    final id = localId.trim();
    if (id.isEmpty || id == SheService.sheId) return id;
    for (final agent in _agents) {
      if (agent.id == id) return hubAgentIdOf(agent);
    }
    return hubAgentIdFromRaw(id);
  }

  String _localIdOf(String hubId) {
    final id = hubId.trim();
    if (id.isEmpty || id == SheService.sheId) return id;
    for (final agent in _agents) {
      if (agent.id == id || hubAgentIdOf(agent) == id) return agent.id;
    }
    return id;
  }

  String _ownerName(AppLocalizations l10n) {
    if (_ownerId.trim().isEmpty) return l10n.instructionSet_public;
    final picked = _pickedName;
    if (picked != null && picked.isNotEmpty) return picked;
    if (_ownerId == SheService.sheId) return l10n.she_name;
    for (final agent in _agents) {
      if (agent.id == _ownerId || hubAgentIdOf(agent) == _ownerId) {
        return agent.name;
      }
    }
    final snap = _current?.ownerAgentName ?? '';
    return snap.isNotEmpty ? snap : _ownerId;
  }

  String get _ownerAvatar {
    if (_ownerId.trim().isEmpty) return '';
    final picked = _pickedAvatar;
    if (picked != null) return picked;
    if (_ownerId == SheService.sheId) return SheService.sheAvatar;
    for (final agent in _agents) {
      if (agent.id == _ownerId || hubAgentIdOf(agent) == _ownerId) {
        return agent.avatar;
      }
    }
    return '';
  }

  Future<void> _pickOwner() async {
    if (_agents.isEmpty) await _loadAgents();
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    final picked = await showJadeSlipAgentPicker(
      context,
      agents: _agents,
      currentAgentId: _localIdOf(_ownerId),
      title: l10n.instructionSet_ownerLabel,
      includePublic: true,
    );
    if (picked == null || !mounted) return;
    final hubId = _hubIdOf(picked.id);
    setState(() {
      _ownerId = hubId;
      _pickedName = hubId.isEmpty ? null : picked.name;
      _pickedAvatar = hubId.isEmpty ? null : picked.avatar;
    });
    if (widget.embedded && _current != null) _schedule();
  }

  String _formatDateTime(int millis) {
    final local = DateTime.fromMillisecondsSinceEpoch(millis).toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')} $hh:$mm';
  }

  Future<void> _saveExplicit() async {
    if (!_formKey.currentState!.validate()) return;
    final name = _nameController.text.trim();
    final saved = await _persist(
      name: name,
      content: _contentController.text.trim(),
    );
    if (saved != null && mounted && !widget.embedded) {
      await _discardKey.currentState?.allowPop();
      if (!mounted) return;
      Navigator.pop(context, saved.name);
    }
  }

  /// 显式写一个新 revision；普通停笔自动保存不递增版本号。
  Future<void> _saveNewVersion() async {
    if (!_formKey.currentState!.validate()) return;
    // 统一走 flush：取消停笔 debounce、复用 _saving 并发守卫。
    final saved = await flush(notify: true, newRevision: true);
    if (saved != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).common_savedStatus),
        ),
      );
    }
  }

  Future<void> _showHistory() async {
    final saved = await flush(notify: true);
    if (saved == null || !mounted) return;
    await showInstructionHistorySheet(
      context,
      item: saved,
      onRestored: _applyRestored,
    );
  }

  void _applyRestored(InstructionSet restored) {
    if (!mounted) return;
    setState(() {
      _current = restored;
      _nameController.text = restored.name;
      _descController.text = restored.description ?? '';
      _contentController.text = restored.content;
      _ownerId = restored.ownerAgentId;
    });
    widget.onPersisted?.call(restored, created: false);
  }

  Future<void> _run() async {
    final saved = await flush(notify: true);
    if (saved == null || !mounted) return;
    await widget.onRun?.call(saved);
  }

  Future<void> _confirmDelete() async {
    final current = _current;
    if (current == null) return;
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.instructionSet_deleteTitle),
        content: Text(l10n.instructionSet_deleteBody(current.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(l10n.common_cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(l10n.common_delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _debounce?.cancel();
    try {
      await _service.delete(current.id);
    } catch (e) {
      // 袋子写不进去时条目还在，别装作删掉了。
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.common_operationFailed('$e'))),
      );
      return;
    }
    if (!mounted) return;
    widget.onDeleted?.call(current);
    if (!widget.embedded) {
      await _discardKey.currentState?.allowPop();
      if (!mounted) return;
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _buildEmbedded(context);
    return _buildPage(context);
  }

  Widget _buildPage(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return DiscardChangesScope(
      key: _discardKey,
      dirty: _pageDirty,
      child: Scaffold(
        appBar: AppBar(
          title:
              Text(_isEditing ? l10n.common_edit : l10n.instructionSet_create),
          actions: [
            if (_isEditing && _current!.isBuiltin)
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    l10n.instructionSet_builtin,
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            if (_isEditing)
              IconButton(
                tooltip: l10n.instructionSet_history,
                icon: const Icon(Icons.history),
                onPressed: () => unawaited(_showHistory()),
              ),
            if (_isEditing)
              IconButton(
                tooltip: l10n.instructionSet_saveNewVersion,
                icon: const Icon(Icons.save_as_outlined),
                onPressed: () => unawaited(_saveNewVersion()),
              ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _nameField(l10n, validate: true),
                      const SizedBox(height: 16),
                      _descField(l10n),
                      const SizedBox(height: 16),
                      _contentField(l10n, validate: true),
                      const SizedBox(height: 16),
                      _ownerField(l10n),
                      if (!_isEditing) ...[
                        const SizedBox(height: 8),
                        Text(
                          l10n.instructionSet_createHint,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            _saveBar(l10n),
          ],
        ),
      ),
    );
  }

  Widget _buildEmbedded(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final ready = _nameController.text.trim().isNotEmpty &&
        _contentController.text.trim().isNotEmpty;
    final owner = _ownerName(l10n);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (_saving)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else if (_clean)
                      Text(
                        l10n.common_savedStatus,
                        style:
                            theme.textTheme.bodySmall?.copyWith(color: muted),
                      ),
                    if (_isEditing && _current!.isBuiltin)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Text(
                          l10n.instructionSet_builtin,
                          style: TextStyle(
                            fontSize: 10,
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    const Spacer(),
                    if (_isEditing) ...[
                      IconButton(
                        tooltip: l10n.instructionSet_history,
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.history,
                            size: 18, color: scheme.onSurfaceVariant),
                        onPressed: () => unawaited(_showHistory()),
                      ),
                      IconButton(
                        tooltip: l10n.instructionSet_saveNewVersion,
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.save_as_outlined,
                            size: 18, color: scheme.onSurfaceVariant),
                        onPressed: () => unawaited(_saveNewVersion()),
                      ),
                    ],
                    if (widget.onRun != null)
                      FilledButton.icon(
                        onPressed: (!ready || _saving)
                            ? null
                            : () => unawaited(_run()),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.play_arrow_rounded, size: 20),
                        label: Text(_canFillCurrent
                            ? l10n.instructionSet_fillCurrent
                            : l10n.instructionSet_run),
                      ),
                    if (_isEditing) ...[
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: l10n.common_delete,
                        icon: Icon(Icons.delete_outline,
                            color: scheme.onSurfaceVariant),
                        onPressed: () => unawaited(_confirmDelete()),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: SingleChildScrollView(
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _titleField(l10n, theme, validate: _explicitSave),
                          if (_isEditing) ...[
                            const SizedBox(height: 4),
                            Text(
                              [
                                if (_current!.createdAt > 0)
                                  l10n.jadeSlip_createdAt(
                                      _formatDateTime(_current!.createdAt)),
                                if (_current!.updatedAt > 0)
                                  l10n.jadeSlip_updatedAt(
                                      _formatDateTime(_current!.updatedAt)),
                              ].join(' · '),
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(color: muted),
                            ),
                          ],
                          const SizedBox(height: 12),
                          _descField(l10n),
                          const SizedBox(height: 12),
                          _ownerField(l10n),
                          if (widget.fillCurrentChat || !_isEditing) ...[
                            const SizedBox(height: 8),
                            Text(
                              widget.fillCurrentChat
                                  ? (_canFillCurrent
                                      ? (_ownerId.trim().isEmpty
                                          ? l10n
                                              .instructionSet_fillCurrentPublicHint
                                          : l10n.instructionSet_fillCurrentHint(
                                              owner))
                                      : l10n.instructionSet_runHint)
                                  : l10n.instructionSet_createHint,
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(color: muted),
                            ),
                          ],
                          const SizedBox(height: 12),
                          _contentField(l10n, validate: _explicitSave),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_explicitSave) _saveBar(l10n),
      ],
    );
  }

  Widget _saveBar(AppLocalizations l10n) {
    return FormBottomBar(
      child: FormPrimaryButton(
        key: const ValueKey('instruction-save'),
        onPressed: _saving ? null : _saveExplicit,
        isLoading: _saving,
        icon: Icons.save,
        label: l10n.common_save,
      ),
    );
  }

  Widget _titleField(AppLocalizations l10n, ThemeData theme,
      {required bool validate}) {
    return TextFormField(
      key: const ValueKey('instruction-name'),
      controller: _nameController,
      maxLines: null,
      keyboardType: TextInputType.multiline,
      style: theme.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        height: 1.25,
      ),
      decoration: InputDecoration(
        hintText: l10n.instructionSet_nameLabel,
        border: InputBorder.none,
        isDense: true,
        contentPadding: EdgeInsets.zero,
      ),
      validator: validate
          ? (v) => (v == null || v.trim().isEmpty)
              ? l10n.instructionSet_nameRequired
              : null
          : null,
      onChanged: (_) => _onEdited(),
    );
  }

  Widget _nameField(AppLocalizations l10n, {required bool validate}) {
    return TextFormField(
      key: const ValueKey('instruction-name'),
      controller: _nameController,
      decoration: InputDecoration(
        labelText: l10n.instructionSet_nameLabel,
        border: const OutlineInputBorder(),
      ),
      validator: validate
          ? (v) => (v == null || v.trim().isEmpty)
              ? l10n.instructionSet_nameRequired
              : null
          : null,
      onChanged: (_) => _onEdited(),
    );
  }

  Widget _descField(AppLocalizations l10n) {
    return TextFormField(
      key: const ValueKey('instruction-desc'),
      controller: _descController,
      decoration: InputDecoration(
        labelText: l10n.instructionSet_descLabel,
        border: const OutlineInputBorder(),
        alignLabelWithHint: true,
      ),
      maxLines: 3,
      minLines: 2,
      onChanged: (_) => _onEdited(),
    );
  }

  Widget _contentField(AppLocalizations l10n, {required bool validate}) {
    return TextFormField(
      key: const ValueKey('instruction-content'),
      controller: _contentController,
      decoration: InputDecoration(
        labelText: l10n.instructionSet_contentLabel,
        border: const OutlineInputBorder(),
        alignLabelWithHint: true,
      ),
      maxLines: widget.embedded ? 16 : 12,
      minLines: widget.embedded ? 10 : 8,
      validator: validate
          ? (v) => (v == null || v.trim().isEmpty)
              ? l10n.instructionSet_contentRequired
              : null
          : null,
      onChanged: (_) => _onEdited(),
    );
  }

  Widget _ownerField(AppLocalizations l10n) {
    final name = _ownerName(l10n);
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: l10n.instructionSet_ownerLabel,
      child: InkWell(
        key: const ValueKey('instruction-owner'),
        onTap: () => unawaited(_pickOwner()),
        borderRadius: BorderRadius.circular(4),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: l10n.instructionSet_ownerLabel,
            helperText: l10n.instructionSet_ownerHint,
            helperMaxLines: 2,
            border: const OutlineInputBorder(),
          ),
          child: Row(
            children: [
              AgentListAvatar(avatar: _ownerAvatar, name: name, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(Icons.expand_more, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

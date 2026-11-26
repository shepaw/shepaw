import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/jade_slip.dart';
import '../peer/services/hub_flow.dart';
import '../services/jade_slip_service.dart';
import '../storage/host_pouch_documents.dart';
import '../theme/app_theme.dart';
import '../utils/layout_utils.dart';
import 'flow_run_screen.dart';
import 'jade_slip_editor_screen.dart';

/// 搜索词是否命中玉简标题、正文或清单。与 [JadeSlipService.list] 的过滤一致。
bool jadeSlipMatchesQuery(JadeSlip slip, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  if (slip.title.toLowerCase().contains(q)) return true;
  if (slip.body.toLowerCase().contains(q)) return true;
  return slip.items.any((item) => item.text.toLowerCase().contains(q));
}

/// 当前打开的玉简已不符合筛选时，仍插回列表原位置。
///
/// 勾选清单会推导状态（已完成 ↔ 进行中）。立刻按筛选丢掉它，桌面分栏右侧
/// 正在编辑的页面会一起消失。留到用户主动切换筛选再严格过滤。
List<JadeSlip> insertRetainedJadeSlip({
  required List<JadeSlip> items,
  required JadeSlip retained,
  required int anchorIndex,
}) {
  if (retained.status == JadeSlipStatus.archived) return items;
  if (items.any((slip) => slip.id == retained.id)) return items;
  final next = List<JadeSlip>.of(items);
  var index = anchorIndex;
  if (index < 0) index = 0;
  if (index > next.length) index = next.length;
  next.insert(index, retained);
  return next;
}

/// 储物袋「玉简」：待办笔记本。桌面嵌在右侧面板，移动端独立页。
class JadeSlipScreen extends StatefulWidget {
  final bool embedded;

  /// 打开即新建一条，供桌面菜单栏「新建玉简」用。
  final bool startCreating;

  const JadeSlipScreen({
    super.key,
    this.embedded = false,
    this.startCreating = false,
  });

  @override
  State<JadeSlipScreen> createState() => _JadeSlipScreenState();
}

enum JadeSlipListFilter { open, doing, review, done, all }

/// 列表筛选。未完成是还没验收通过的；进行中是已经动过、还没验收的。
bool jadeSlipMatchesListFilter(
    JadeSlipStatus status, JadeSlipListFilter filter) {
  switch (filter) {
    case JadeSlipListFilter.open:
      return status == JadeSlipStatus.open ||
          status == JadeSlipStatus.inProgress ||
          status == JadeSlipStatus.needsReview ||
          status == JadeSlipStatus.blocked;
    case JadeSlipListFilter.doing:
      return status == JadeSlipStatus.inProgress ||
          status == JadeSlipStatus.needsReview ||
          status == JadeSlipStatus.blocked;
    case JadeSlipListFilter.review:
      return status == JadeSlipStatus.needsReview;
    case JadeSlipListFilter.done:
      return status == JadeSlipStatus.done;
    case JadeSlipListFilter.all:
      return true;
  }
}

class _JadeSlipScreenState extends State<JadeSlipScreen> {
  final _service = JadeSlipService.instance;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  List<JadeSlip>? _items;

  /// 上一次列目录没连上主机。列表可能因此是空的，要说清原因。
  bool _hostOffline = false;
  JadeSlipListFilter _filter = JadeSlipListFilter.all;
  String? _selectedId;
  String? _focusChecklistId;
  String? _focusTitleId;
  bool _searchOpen = false;
  bool _filterOpen = true;
  bool _creating = false;
  bool _selecting = false;
  final Set<String> _checked = <String>{};
  bool _lastWide = false;
  StreamSubscription<void>? _sub;
  int _loadSerial = 0;

  /// 打开中的玉简在当前筛选列表里的位置，状态变了也留在原处。
  int _anchorIndex = 0;
  double _listPaneWidth = 280;

  static const double _minListPaneWidth = 220;
  static const double _maxListPaneWidth = 480;
  static const double _minDetailPaneWidth = 360;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    if (widget.startCreating) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onCreatePressed());
    }
    _sub = _service.changes.listen((_) {
      if (mounted) _syncFromSnapshotOrLoad();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// 本进程内写操作完成后，`JadeSlipService` 内存快照已是最新，
  /// 直接同步刷新左侧列表（进度、标题、状态零延迟更新），不再重跑整表网络 IO。
  void _syncFromSnapshotOrLoad({bool strict = false}) {
    final includeArchived = _filter == JadeSlipListFilter.all;
    final peeked = _service.peekList(
      query: _search.text,
      includeArchived: includeArchived,
    );
    if (peeked == null) {
      unawaited(_load(strict: strict));
      return;
    }
    _loadSerial++; // 作废此前仍在途的旧 _load 回包，防止把刚改完的状态冲回旧值
    var items = peeked;
    if (_filter != JadeSlipListFilter.all) {
      items = [
        for (final slip in items)
          if (jadeSlipMatchesListFilter(slip.status, _filter)) slip,
      ];
    }
    final selectedId = _selectedId;
    var nextSelected = selectedId;
    if (selectedId != null && items.every((s) => s.id != selectedId)) {
      final kept = strict ? null : _service.peekById(selectedId);
      if (kept != null &&
          kept.status != JadeSlipStatus.archived &&
          jadeSlipMatchesQuery(kept, _search.text)) {
        items = insertRetainedJadeSlip(
          items: items,
          retained: kept,
          anchorIndex: _anchorIndex,
        );
      } else {
        nextSelected = null;
      }
    }
    if (nextSelected != null) {
      final index = items.indexWhere((s) => s.id == nextSelected);
      if (index >= 0) _anchorIndex = index;
    }
    setState(() {
      _items = items;
      _selectedId = nextSelected;
      _hostOffline = false;
    });
  }

  Future<void> _load({bool strict = false}) async {
    final serial = ++_loadSerial;
    final includeArchived = _filter == JadeSlipListFilter.all;
    final selectedId = _selectedId;
    final List<JadeSlip> raw;
    try {
      raw = await _service.list(
        query: _search.text,
        includeArchived: includeArchived,
      );
    } on HostOfflineException {
      // 权威在主机，而且列目录没有本地索引：离线时不能把空列表说成「没有玉简」。
      if (!mounted || serial != _loadSerial) return;
      setState(() {
        _hostOffline = true;
        _items ??= const <JadeSlip>[];
      });
      return;
    }
    var items = raw;
    if (_filter != JadeSlipListFilter.all) {
      items = [
        for (final slip in items)
          if (jadeSlipMatchesListFilter(slip.status, _filter)) slip,
      ];
    }
    if (!mounted || serial != _loadSerial) return;
    var nextSelected = selectedId;
    if (selectedId != null && items.every((s) => s.id != selectedId)) {
      JadeSlip? kept;
      if (!strict) {
        kept = await _service.getById(selectedId);
        if (!mounted || serial != _loadSerial) return;
      }
      if (kept != null &&
          kept.status != JadeSlipStatus.archived &&
          jadeSlipMatchesQuery(kept, _search.text)) {
        items = insertRetainedJadeSlip(
          items: items,
          retained: kept,
          anchorIndex: _anchorIndex,
        );
      } else {
        nextSelected = null;
      }
    }
    if (nextSelected != null) {
      final index = items.indexWhere((s) => s.id == nextSelected);
      if (index >= 0) _anchorIndex = index;
    }
    setState(() {
      _items = items;
      _selectedId = nextSelected;
      _hostOffline = false;
    });
  }

  AppLocalizations get _l10n => AppLocalizations.of(context);

  bool _wideFor(BoxConstraints constraints) =>
      LayoutUtils.isDesktopLayout(context) && constraints.maxWidth >= 720;

  Future<void> _openEditor(JadeSlip slip) async {
    final items = _items;
    if (items != null) {
      final index = items.indexWhere((s) => s.id == slip.id);
      if (index >= 0) _anchorIndex = index;
    }
    setState(() {
      _selectedId = slip.id;
      if (_focusChecklistId != slip.id) _focusChecklistId = null;
      if (_focusTitleId != slip.id) _focusTitleId = null;
    });
    if (_lastWide) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => JadeSlipEditorScreen(
          slipId: slip.id,
          initialSlip: slip,
          onOpenSlip: _openRelated,
          onDeleted: _forgetSlip,
        ),
      ),
    );
    if (mounted) unawaited(_load());
  }

  void _openRelated(String slipId) {
    final items = _items;
    JadeSlip? slip;
    if (items != null) {
      for (final item in items) {
        if (item.id == slipId) slip = item;
      }
    }
    if (slip != null) {
      unawaited(_openEditor(slip));
      return;
    }
    unawaited(() async {
      final loaded = await _service.getById(slipId);
      if (!mounted) return;
      if (loaded == null) {
        _forgetSlip(slipId);
        return;
      }
      await _openEditor(loaded);
    }());
  }

  void _toggleSearch() {
    setState(() {
      _searchOpen = !_searchOpen;
      if (!_searchOpen) _search.clear();
    });
    if (_searchOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _searchOpen) _searchFocus.requestFocus();
      });
    } else {
      unawaited(_load());
    }
  }

  /// 新建：桌面在右侧打开并改标题，手机直接进入编辑页。
  Future<void> _onCreatePressed() async {
    if (_creating) return;
    _creating = true;
    try {
      final slip = await _service.create(title: _l10n.jadeSlip_untitled);
      if (!mounted) return;
      final query = _search.text.trim();
      final wide = _lastWide;
      setState(() {
        _selectedId = slip.id;
        _focusTitleId = slip.id;
        _focusChecklistId = null;
        if (query.isNotEmpty && !jadeSlipMatchesQuery(slip, query)) {
          _search.clear();
          _searchOpen = false;
        }
      });
      await _load();
      if (!mounted || wide) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => JadeSlipEditorScreen(
            slipId: slip.id,
            initialSlip: slip,
            focusTitle: true,
            onDeleted: _forgetSlip,
          ),
        ),
      );
      if (!mounted) return;
      setState(() {
        if (_focusTitleId == slip.id) _focusTitleId = null;
      });
      unawaited(_load());
    } finally {
      _creating = false;
    }
  }

  /// 删除已经成功。先从当前列表拿掉，不等下一次整表刷新。
  void _forgetSlip(String id) {
    _checked.remove(id);
    final items = _items;
    setState(() {
      if (items != null) {
        _items = [
          for (final slip in items)
            if (slip.id != id) slip
        ];
      }
      if (_selectedId == id) {
        _selectedId = null;
        _focusChecklistId = null;
        _focusTitleId = null;
      }
      if (_checked.isEmpty) _selecting = false;
    });
  }

  void _toggleChecked(String id) {
    setState(() {
      if (!_checked.remove(id)) _checked.add(id);
    });
  }

  void _toggleSelectAll() {
    final items = _items ?? const <JadeSlip>[];
    setState(() {
      if (_checked.length == items.length && items.isNotEmpty) {
        _checked.clear();
      } else {
        _checked
          ..clear()
          ..addAll(items.map((slip) => slip.id));
      }
    });
  }

  String _titleOf(String id) {
    for (final slip in _items ?? const <JadeSlip>[]) {
      if (slip.id == id) return slip.title;
    }
    return '';
  }

  Future<void> _deleteChecked() async {
    final ids = List<String>.of(_checked);
    if (ids.isEmpty || !mounted) return;
    final l10n = _l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.jadeSlip_deleteTitle),
        content: Text(
          ids.length == 1
              ? l10n.jadeSlip_deleteBody(_titleOf(ids.single))
              : l10n.jadeSlip_deleteManyBody(ids.length),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.common_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.common_delete),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final gone = <String>[];
    Object? error;
    for (final id in ids) {
      try {
        await _service.delete(id);
        gone.add(id);
      } catch (e) {
        error = e;
        break;
      }
    }
    if (!mounted) return;
    setState(() {
      _checked.removeAll(gone);
      final items = _items;
      if (items != null) {
        final drop = gone.toSet();
        _items = [
          for (final slip in items)
            if (!drop.contains(slip.id)) slip
        ];
      }
      if (_selectedId != null && gone.contains(_selectedId)) {
        _selectedId = null;
        _focusChecklistId = null;
        _focusTitleId = null;
      }
      if (_checked.isEmpty) _selecting = false;
    });
    if (error != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
    }
  }

  String _headerTitle(AppLocalizations l10n) => _selecting
      ? l10n.storage_selectedCount(_checked.length)
      : l10n.jadeSlip_title;

  List<Widget> _titleActions(AppLocalizations l10n) {
    if (_selecting) {
      final error = Theme.of(context).colorScheme.error;
      final count = _checked.length;
      return [
        IconButton(
          tooltip: l10n.common_selectAll,
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.select_all),
          onPressed: _toggleSelectAll,
        ),
        IconButton(
          tooltip: l10n.common_delete,
          visualDensity: VisualDensity.compact,
          onPressed: count == 0 ? null : () => unawaited(_deleteChecked()),
          icon: Icon(Icons.delete_outline, color: count == 0 ? null : error),
        ),
        IconButton(
          tooltip: l10n.common_cancel,
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.close),
          onPressed: () => setState(() {
            _selecting = false;
            _checked.clear();
          }),
        ),
      ];
    }
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    Color tint(bool on) => on ? AppColors.primary : muted;
    final filterOn = _filterOpen || _filter != JadeSlipListFilter.all;
    return [
      IconButton(
        tooltip: l10n.storage_batchActions,
        visualDensity: VisualDensity.compact,
        icon: Icon(Icons.checklist_outlined, color: muted),
        onPressed: () => setState(() => _selecting = true),
      ),
      IconButton(
        tooltip: l10n.common_search,
        visualDensity: VisualDensity.compact,
        icon: Icon(
          Icons.search,
          color: tint(_searchOpen || _search.text.isNotEmpty),
        ),
        onPressed: _toggleSearch,
      ),
      IconButton(
        tooltip: l10n.jadeSlip_filter,
        visualDensity: VisualDensity.compact,
        icon: Icon(Icons.filter_list, color: tint(filterOn)),
        onPressed: () => setState(() => _filterOpen = !_filterOpen),
      ),
      IconButton(
        tooltip: l10n.jadeSlip_create,
        visualDensity: VisualDensity.compact,
        icon: Icon(
          Icons.add,
          color: tint(_focusTitleId != null),
        ),
        onPressed: () => unawaited(_onCreatePressed()),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = _l10n;
    final items = _items;
    JadeSlip? selected;
    if (items != null) {
      for (final s in items) {
        if (s.id == _selectedId) {
          selected = s;
          break;
        }
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = _wideFor(constraints);
        _lastWide = wide;
        final hideOuterAppBar = widget.embedded && wide;
        return Scaffold(
          appBar: hideOuterAppBar
              ? null
              : AppBar(
                  title: Text(_headerTitle(l10n)),
                  elevation: widget.embedded ? 0 : null,
                  automaticallyImplyLeading: !widget.embedded,
                  actions: _titleActions(l10n),
                ),
          body: items == null
              ? const Center(child: CircularProgressIndicator())
              : wide
                  ? Row(
                      children: [
                        SizedBox(
                          width: _listPaneWidth,
                          child: _buildListPane(
                            l10n,
                            items,
                            showHeader: hideOuterAppBar,
                          ),
                        ),
                        _buildPaneSplitter(constraints.maxWidth),
                        Expanded(
                          child: selected == null
                              ? _buildEmptyEditorHint(l10n)
                              : JadeSlipEditorScreen(
                                  key: ValueKey(selected.id),
                                  slipId: selected.id,
                                  initialSlip: selected,
                                  embedded: true,
                                  focusChecklist:
                                      selected.id == _focusChecklistId,
                                  focusTitle: selected.id == _focusTitleId,
                                  onChanged: _syncFromSnapshotOrLoad,
                                  onOpenSlip: _openRelated,
                                  onDeleted: _forgetSlip,
                                ),
                        ),
                      ],
                    )
                  : _buildListPane(l10n, items, showHeader: false),
        );
      },
    );
  }

  void _resizeListPane(double delta, double maxWidth) {
    final room = maxWidth - _minDetailPaneWidth;
    final maxList = room < _minListPaneWidth
        ? _minListPaneWidth
        : (room > _maxListPaneWidth ? _maxListPaneWidth : room);
    final next = _listPaneWidth + delta;
    setState(() {
      _listPaneWidth = next < _minListPaneWidth
          ? _minListPaneWidth
          : (next > maxList ? maxList : next);
    });
  }

  Widget _buildPaneSplitter(double maxWidth) {
    final line = Theme.of(context).colorScheme.outline;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (details) =>
          _resizeListPane(details.delta.dx, maxWidth),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        child: SizedBox(
          width: 12,
          child: Center(
            child: Container(width: 1, color: line),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyEditorHint(AppLocalizations l10n) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.auto_stories_outlined, size: 40, color: scheme.outline),
          const SizedBox(height: 12),
          Text(
            l10n.jadeSlip_pickHint,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildListPane(
    AppLocalizations l10n,
    List<JadeSlip> items, {
    required bool showHeader,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
                      _headerTitle(l10n),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  ..._titleActions(l10n),
                ],
              ),
            ),
          ),
        if (_searchOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: TextField(
              controller: _search,
              focusNode: _searchFocus,
              decoration: _quietField(
                context,
                hint: l10n.common_search,
                prefix: Icon(
                  Icons.search,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              onChanged: (_) => _syncFromSnapshotOrLoad(),
            ),
          ),
        if (_filterOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in JadeSlipListFilter.values)
                  _FilterTag(
                    label: _filterLabel(l10n, f),
                    selected: _filter == f,
                    onTap: () {
                      setState(() => _filter = f);
                      _syncFromSnapshotOrLoad(strict: true);
                      unawaited(_load(strict: true));
                    },
                  ),
              ],
            ),
          ),
        Expanded(
          child: items.isEmpty
              ? _buildEmpty(l10n)
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 24),
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final slip = items[i];
                    return _SlipRow(
                      slip: slip,
                      selected: slip.id == _selectedId,
                      selecting: _selecting,
                      checked: _checked.contains(slip.id),
                      onLongPress: () => setState(() {
                        _selecting = true;
                        _checked.add(slip.id);
                      }),
                      onTap: () {
                        if (_selecting) {
                          _toggleChecked(slip.id);
                          return;
                        }
                        unawaited(_openEditor(slip));
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  String _filterLabel(AppLocalizations l10n, JadeSlipListFilter f) =>
      switch (f) {
        JadeSlipListFilter.open => l10n.jadeSlip_filterOpen,
        JadeSlipListFilter.doing => l10n.jadeSlip_filterDoing,
        JadeSlipListFilter.review => l10n.jadeSlip_itemSubmitted,
        JadeSlipListFilter.done => l10n.jadeSlip_filterDone,
        JadeSlipListFilter.all => l10n.jadeSlip_filterAll,
      };

  Widget _buildEmpty(AppLocalizations l10n) {
    final scheme = Theme.of(context).colorScheme;
    final offline = _hostOffline;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              offline ? Icons.cloud_off_outlined : Icons.auto_stories_outlined,
              size: 48,
              color: scheme.outline,
            ),
            const SizedBox(height: 12),
            Text(
              offline ? l10n.pouch_hostOffline : l10n.jadeSlip_empty,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
            if (offline) ...[
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => unawaited(_load(strict: true)),
                child: Text(l10n.common_retry),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

InputDecoration _quietField(
  BuildContext context, {
  required String hint,
  Widget? prefix,
  Widget? suffix,
}) {
  final scheme = Theme.of(context).colorScheme;
  final radius = BorderRadius.circular(10);
  return InputDecoration(
    hintText: hint,
    prefixIcon: prefix,
    suffixIcon: suffix,
    isDense: true,
    filled: true,
    fillColor: scheme.surfaceContainerHighest,
    hintStyle: TextStyle(color: scheme.onSurfaceVariant, fontSize: 14),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    border:
        OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
    enabledBorder:
        OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
    focusedBorder: OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: scheme.primary.withValues(alpha: 0.45)),
    ),
  );
}

class _FilterTag extends StatelessWidget {
  const _FilterTag({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: selected
          ? AppColors.primary.withValues(alpha: 0.14)
          : scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? AppColors.primary : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _SlipRow extends StatelessWidget {
  const _SlipRow({
    required this.slip,
    required this.selected,
    required this.onTap,
    this.onLongPress,
    this.selecting = false,
    this.checked = false,
  });

  final JadeSlip slip;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selecting;
  final bool checked;

  /// 点工作流徽标：有最近运行直接进运行页，还没有就回编辑页选模板。
  Future<void> _openFlowTarget(BuildContext context) async {
    if (selecting) {
      onTap();
      return;
    }
    final latest = slip.latestFlowRun;
    if (latest == null) {
      onTap();
      return;
    }
    var host = latest.hostId;
    if (host.isEmpty) {
      try {
        host = await HubFlow().activeHost();
      } catch (_) {
        host = '';
      }
    }
    if (!context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => FlowRunScreen(
        peerId: host,
        runId: latest.runId,
        title: slip.title,
        sourceSlipId: slip.id,
        sourceSlipTitle: slip.title,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final done = slip.status == JadeSlipStatus.done;
    final untitled = slip.title == l10n.jadeSlip_untitled;
    final meta = <String>[];
    if (slip.assigneeAgentName.isNotEmpty) meta.add(slip.assigneeAgentName);
    if (slip.dueAtMs != null) meta.add(_fmtDay(slip.dueAtMs!));
    if (slip.itemCount > 0) {
      meta.add(l10n.jadeSlip_progress(slip.acceptedCount, slip.itemCount));
      if (slip.submittedCount > 0) {
        meta.add('${l10n.jadeSlip_itemSubmitted} ${slip.submittedCount}');
      }
      if (slip.cancelledCount > 0) {
        meta.add('取消 ${slip.cancelledCount} 项');
      }
    }
    if (slip.maxSubmissionRev > 0) meta.add('r${slip.maxSubmissionRev}');
    if (slip.attachments.isNotEmpty) {
      meta.add(l10n.jadeSlip_attachmentCount(slip.attachments.length));
    }
    final latestRun = slip.latestFlowRun;
    if (latestRun != null) {
      meta.add(l10n.jadeSlip_flowRunStatus(latestRun.status));
    }
    final flowBinding = slip.isFlowExecutor ? slip.flowBinding : null;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: (selecting ? checked : selected)
            ? AppColors.primary.withValues(alpha: 0.08)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(10),
          child: Row(
            children: [
              Container(
                width: 3,
                height: 44,
                margin: const EdgeInsets.only(left: 4),
                decoration: BoxDecoration(
                  color: (selecting ? checked : selected)
                      ? AppColors.primary
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              if (selecting)
                IgnorePointer(
                  child: Checkbox(
                    value: checked,
                    visualDensity: VisualDensity.compact,
                    onChanged: (_) {},
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 10, 4, 10),
                child: Icon(
                  done ? Icons.check_circle : Icons.auto_stories_outlined,
                  size: 20,
                  color: done ? AppColors.primary : scheme.onSurfaceVariant,
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 10, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        slip.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: untitled
                              ? scheme.onSurfaceVariant
                              : scheme.onSurface,
                          decoration: done ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      if (flowBinding != null) ...[
                        const SizedBox(height: 4),
                        GestureDetector(
                          key: const ValueKey('slip-flow-badge'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => unawaited(_openFlowTarget(context)),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.account_tree_outlined,
                                    size: 13, color: AppColors.primary),
                                const SizedBox(width: 4),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 180),
                                  child: Text(
                                    '${l10n.jadeSlip_flowBadge} · ${flowBinding.name}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall
                                        ?.copyWith(color: AppColors.primary),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          meta.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ] else if (slip.goal.trim().isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          slip.goal.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ] else if (slip.body.trim().isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          slip.body.trim(),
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
            ],
          ),
        ),
      ),
    );
  }
}

String _fmtDay(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

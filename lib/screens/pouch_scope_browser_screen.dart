import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../l10n/app_localizations.dart';
import '../models/store_attachment_ref.dart';
import '../services/local_database_service.dart';
import '../utils/layout_utils.dart';
import '../services/store_open_service.dart';
import '../widgets/storage/store_file_list_avatar.dart';
import '../storage/group_shared_files.dart';
import '../storage/pouch_attachment_names.dart';
import '../storage/pouch_scope.dart';
import '../storage/pouch_scope_label.dart';
import '../storage/pouch_scope_store.dart';
import '../storage/store_file_visual.dart';
import '../storage/store_protocol.dart';
import '../storage/store_service.dart';
import '../storage/storage_folder_label.dart';
import '../widgets/flow/flow_artifact_card.dart';
import '../widgets/storage/pouch_scope_search_delegate.dart';
import 'storage_shared.dart';
import 'storage_snapshots_screen.dart';
import 'storage_space_settings_screen.dart';

/// 最小可用的 scope 浏览器（G4 / B 4.5）。
///
/// 第一层列 [PouchScope.fixed]（pouch/system/public/files）+ 调用方给的
/// agent/group/skill/slip scope；进到某个 scope 后按文件夹逐层列下一级。
/// 文件可以点开（预览/系统打开）、上传到当前目录、删除；不做拖拽/搜索。
/// 群共享面的写操作统一走 [GroupSharedFiles]。
class PouchScopeBrowserScreen extends StatefulWidget {
  const PouchScopeBrowserScreen({
    super.key,
    this.extraScopes = const <PouchScope>[],
    this.scopeLoader,
    this.scopeLabelResolver,
    this.folderLabelResolver,
    this.attachmentNames = const <String, String>{},
    this.store,
    this.title,
    this.initialScope,
    this.lockToInitialScope = false,
    this.initialPath = '',
    this.sharedFiles,
    this.scopeFilter,
    this.pickForAttachment = false,
    this.maxPickCount = 9,
  });

  /// 固定四个之外的 scope（群、助手、技能、玉简…）。
  final List<PouchScope> extraScopes;

  /// 进页面时补一批 scope（群列表之类）；失败忽略，不影响固定分区。
  final Future<List<PouchScope>> Function()? scopeLoader;

  /// 测试注入：scope 的可读名称；null 时读本地库。
  final Future<PouchScopeLabel?> Function(PouchScope scope)? scopeLabelResolver;

  /// 测试注入：文件夹名的可读名称；null 时读本地库。
  final Future<StorageFolderLabel> Function(String name)? folderLabelResolver;

  /// 已知的聊天附件原名（sha256 → 文件名）；测试注入，生产从本地消息库读。
  final Map<String, String> attachmentNames;

  /// 测试注入；null 时用 [StoreService.instance]。
  final PouchScopeStore? store;

  final String? title;

  /// 进来直接打开这个 scope（群会话的「文件」入口用它）；null 时停在顶层。
  final PouchScope? initialScope;

  /// 左栏只列 [initialScope] 这一个，不给切到别的空间。
  ///
  /// 一级「文件」入口用它：文件是用户自己的空间，不该从里面翻到群或
  /// 智能体的空间。为 false 时左栏列出全部 scope。
  final bool lockToInitialScope;

  /// 配合 [initialScope] 的起始路径。
  final String initialPath;

  /// 群共享面的写入口；null 时用 [GroupSharedFiles.resolve]。
  ///
  /// 共享文件的读写都走它（`files/` 前缀、版本号在那里统一处理），
  /// 浏览器不另开一条直接写 scope 的通路。
  final GroupSharedFiles? sharedFiles;

  /// 左栏只列这个谓词放行的 scope。
  ///
  /// 聊天页按「谁的储物袋」进来时用：agent 页只列 `agent:<aid>…`，群页只列
  /// `group:<gid>…`，不把固定分区和别家的空间混进同一个入口。
  final bool Function(PouchScope scope)? scopeFilter;

  /// 选附件模式：点文件勾上，右上角确认后 pop [StoreAttachmentRef] 列表。
  final bool pickForAttachment;

  /// [pickForAttachment] 时最多可选几条。
  final int maxPickCount;

  /// 上传落点：进了子目录就传当前目录；在 scope 根按 v3 布局选约定目录
  /// （玉简 `files/`、会话 `attachments/`、助手 `files/attachments/`），
  /// 免得往 scope 根丢散文件。群共享的 `files/` 前缀由 [GroupSharedFiles]
  /// 自己加，这里保持根路径。
  static String uploadDirFor(PouchScope scope, String currentPath) {
    final path = currentPath.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    if (path.isNotEmpty) return path;
    if (scope.isSession) return 'attachments';
    if (scope.isAgent) return 'files/attachments';
    if (scope.isGroup) return GroupSharedFiles.filesDir;
    return '';
  }

  @override
  State<PouchScopeBrowserScreen> createState() =>
      _PouchScopeBrowserScreenState();
}

/// 锁定模式（一级「文件」入口）下左栏选中的那一项。
enum _FilesNav {
  /// 当前 scope 的目录列表。
  all,

  /// 这个 scope 里最近改过的文件。
  recent,
}

/// 右栏目录的排序方式。
enum _EntrySort { name, modified, size }

class _PouchScopeBrowserScreenState extends State<PouchScopeBrowserScreen> {
  final _scopes = <PouchScope>[];
  bool _loadingScopes = true;

  /// 顶层列 scope 失败的原因（带错误码）；固定四个分区照常显示。
  String? _scopesError;

  /// scope id → 可读名称（群名 / 会话标题 / 助手名）。
  ///
  /// 本地库能查到的才进这张表；查不到时列表回落到种类名，绝不把
  /// `group_...` 这类原始 id 摆给用户。
  final Map<String, PouchScopeLabel> _scopeLabels = {};

  /// 文件夹名 → 可读名称（群 / 助手目录的 id 解析结果）。
  final Map<String, StorageFolderLabel> _folderLabels = {};

  /// 聊天附件 sha256 → 原始文件名（来自本地消息 metadata）。
  final Map<String, Map<String, String>> _attachmentNamesByScope = {};

  /// 测试注入 / 旧调用方给的无 scope 映射；生产数据只写按 scope 分层的表。
  final Map<String, String> _attachmentNames = {};
  bool _loadingAttachmentNames = false;
  bool _attachmentNamesLoaded = false;

  /// 正在解析的 id，避免同一批列表重建时重复查库。
  final Set<String> _pendingScopeLabels = {};
  final Set<String> _pendingFolderLabels = {};

  /// 当前登录袋子的 id：缩略图物化和选附件引用都要拼三段式地址。
  String? _pouchId;
  PouchScopeStore? _storeCache;

  PouchScope? _scope;

  /// 宽屏左栏宽度（可拖拽），和玉简页保持一致。
  double _listPaneWidth = 280;
  static const double _minListPaneWidth = 220;
  static const double _maxListPaneWidth = 480;
  static const double _minDetailPaneWidth = 360;

  /// 窄屏根目录上那一节「最近」显示几条。
  static const int _recentStripCount = 5;

  /// 「最近」视图最多列几条。
  static const int _recentLimit = 50;

  String _path = '';
  List<StoreEntry> _entries = const <StoreEntry>[];
  bool _loadingEntries = false;

  /// 锁定模式左栏选中的那一项。
  _FilesNav _nav = _FilesNav.all;

  /// 右栏目录的排序方式；只影响展示，不改存储顺序。
  _EntrySort _sort = _EntrySort.name;

  /// 这个 scope 里最近改过的文件（新→旧）。
  List<StoreEntry> _recentFiles = const <StoreEntry>[];
  bool _loadingRecent = false;
  String? _recentError;

  /// 批量操作模式：列表项前面出现复选框，标题栏换成取消 / 删除。
  bool _batchMode = false;

  /// 选附件模式勾上的文件（完整 v3 引用）。
  final List<StoreAttachmentRef> _picked = <StoreAttachmentRef>[];

  /// 勾选期间的防重入：两次快速点击不能同时改 _picked。
  bool _picking = false;

  /// 批量模式下勾上的文件（完整路径）。
  final Set<String> _selected = <String>{};

  /// 上传/删除进行中：挡住重复操作。
  bool _busy = false;
  String? _error;

  /// 左栏是「最近 / 全部文件 / 文件夹」导航，而不是 scope 名单。
  ///
  /// 只在锁定到一个 scope 时成立：储物袋、群会话这些入口仍然要能在
  /// scope 之间切，行为不变。
  bool get _lockedNav => widget.lockToInitialScope;

  bool get _showRecent => _lockedNav && _nav == _FilesNav.recent;

  /// 还在子目录里：系统返回先往上走一级，不直接关掉整页。
  bool get _inSubfolder => _scope != null && _path.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (widget.attachmentNames.isNotEmpty) {
      _attachmentNames.addAll(widget.attachmentNames);
      _attachmentNamesLoaded = true;
    }
    _loadScopes();
    // 附件原名只从本机消息库来，和 scope 加载并行，不挡首屏。
    unawaited(_loadAttachmentNames());
  }

  /// 读最近的聊天附件引用，把 sha256 路径映射回原始文件名。
  ///
  /// 只取最近一批消息；老附件仍回落到「聊天图片 · 短 hash」，不会因为
  /// 查不到就挡住文件列表。
  Future<void> _loadAttachmentNames() async {
    if (_loadingAttachmentNames || _attachmentNamesLoaded) return;
    _loadingAttachmentNames = true;
    try {
      final rows = await LocalDatabaseService()
          .getRecentPouchAttachmentMessages(limit: 2000);
      final names = pouchAttachmentNames(rows);
      if (!mounted) return;
      _attachmentNamesLoaded = true;
      if (names.isEmpty) return;
      setState(() {
        for (final entry in names.entries) {
          _attachmentNamesByScope
              .putIfAbsent(entry.key, () => <String, String>{})
              .addAll(entry.value);
        }
      });
    } catch (_) {
      // 数据库还没起来 / 测试环境没有 sqflite：保留短 hash 兜底，下次进来再试。
    } finally {
      _loadingAttachmentNames = false;
    }
  }

  Future<void> _loadScopes() async {
    final found = <PouchScope>[...PouchScope.fixed, ...widget.extraScopes];
    // 入口指定的 scope 必须留在左栏：hub 的 scopes('') 可能还没返回它
    // （新 scope、名单读失败），否则从这一层退回去就再也点不回来了。
    final initial = widget.initialScope;
    if (initial != null) found.add(initial);
    String? failure;
    String? activePouchId;
    try {
      final store = await _store();
      activePouchId = store.pouchId;
      // 联网时后台消费 changes.pull 追平本地只读镜像，不阻塞首屏。
      unawaited(store.syncMirror().catchError(
            (_) => (appliedRows: 0, headSeq: 0, epochReset: false),
          ));
      final ids = await store.scopes('');
      for (final id in ids) {
        final parsed = PouchScope.tryParse(id);
        if (parsed == null || !_listedAtTop(parsed)) continue;
        found.add(parsed);
      }
    } catch (e) {
      // 读不到（未配对 / 连不上 / 没权限）不是「空」：把错误码显示出来。
      failure = _messageFor(e);
    }
    try {
      final extra = await widget.scopeLoader?.call();
      if (extra != null) found.addAll(extra);
    } catch (_) {
      // 名单拿不到就只显示上面那批。
    }
    var visible = {for (final scope in found) scope.id: scope}.values.toList();
    final filter = widget.scopeFilter;
    if (filter != null) visible = visible.where(filter).toList();
    if (!mounted) return;
    setState(() {
      _scopes
        ..clear()
        ..addAll(visible);
      _pouchId = activePouchId;
      _scopesError = failure;
      _loadingScopes = false;
    });
    // 名单先出来，群名 / 会话标题随后补上，不挡首屏。
    unawaited(_resolveScopeLabels(visible));
    if (initial != null) {
      await _openScope(initial, path: widget.initialPath);
    }
  }

  /// 顶层只列一级根 scope（固定分区 + agent 根 + 群根 + 工作流实例 + 应用沙箱）；
  /// 会话等二级子 scope 由各自业务入口进入，避免顶层被海量会话淹没。
  bool _listedAtTop(PouchScope scope) => !scope.isSubScope;

  Future<PouchScopeStore> _store() async {
    final injected = widget.store;
    if (injected != null) return injected;
    final cached = _storeCache;
    if (cached != null) return cached;
    final store = await StoreService.instance.scopeStore();
    _storeCache = store;
    return store;
  }

  /// 把 scope 解析成群名 / 会话标题 / 助手名。
  ///
  /// 解析失败不写缓存，下次打开或刷新名单时可以再试；成功的结果留在
  /// [_scopeLabels] 里，列表重建不会反复查库。
  Future<void> _resolveScopeLabels(Iterable<PouchScope> scopes) async {
    final resolver = widget.scopeLabelResolver ?? resolvePouchScopeLabel;
    final missing = <PouchScope>[];
    for (final scope in scopes) {
      if (_scopeLabels.containsKey(scope.id) ||
          !_pendingScopeLabels.add(scope.id)) {
        continue;
      }
      missing.add(scope);
    }
    if (missing.isEmpty) return;
    final resolved = <String, PouchScopeLabel>{};
    await Future.wait(missing.map((scope) async {
      try {
        final label = await resolver(scope);
        if (label != null && label.title.trim().isNotEmpty) {
          resolved[scope.id] = label;
        }
      } catch (_) {
        // 本地库暂时读不到：保留种类名兜底，不打断浏览。
      }
    }));
    for (final scope in missing) {
      _pendingScopeLabels.remove(scope.id);
    }
    if (!mounted || resolved.isEmpty) return;
    setState(() => _scopeLabels.addAll(resolved));
  }

  /// 目录名像 id（`group_xxx`、`agent_xxx`、uuid）时才查库解析。
  static final _idLikeName = RegExp(
    r'^(group_|psess_|agent_|sess_|member_)[A-Za-z0-9_.-]+$|'
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$|'
    r'^[0-9a-f]{32}$',
  );

  bool _resolvableFolderName(String name) => _idLikeName.hasMatch(name);

  /// 把像 id 的文件夹名解析成群名 / 助手名，结果供面包屑和行标题共用。
  Future<void> _resolveFolderLabels(Iterable<String> names) async {
    final resolver = widget.folderLabelResolver ?? resolveStorageNameLabel;
    final missing = <String>[];
    for (final name in names) {
      if (!_resolvableFolderName(name)) continue;
      if (_folderLabels.containsKey(name) || !_pendingFolderLabels.add(name)) {
        continue;
      }
      missing.add(name);
    }
    if (missing.isEmpty) return;
    final resolved = <String, StorageFolderLabel>{};
    await Future.wait(missing.map((name) async {
      try {
        final label = await resolver(name);
        if (label.resolved && label.label.trim().isNotEmpty) {
          resolved[name] = label;
        }
      } catch (_) {}
    }));
    for (final name in missing) {
      _pendingFolderLabels.remove(name);
    }
    if (!mounted || resolved.isEmpty) return;
    setState(() => _folderLabels.addAll(resolved));
  }

  Future<void> _openScope(PouchScope scope, {String path = ''}) async {
    // 换了一层目录，原来勾上的那些路径就不在这一层了。
    final clearsSelection = _batchMode && path != _path;
    setState(() {
      _scope = scope;
      _path = path;
      _entries = const [];
      _error = null;
      _loadingEntries = true;
      if (clearsSelection) _selected.clear();
    });
    unawaited(_loadAttachmentNames());
    unawaited(_resolveScopeLabels(<PouchScope>[scope]));
    unawaited(_resolveFolderLabels(path.split('/')));
    try {
      final store = await _store();
      final entries = await store.listChildren(scope, path: path);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loadingEntries = false;
      });
      unawaited(_resolveFolderLabels(
        entries
            .where((entry) => entry.isDir)
            .map((entry) => p.basename(entry.path)),
      ));
      // 回到根目录时顺手刷新「最近」：刚传上来、刚删掉的文件要体现出来。
      if (_lockedNav && path.isEmpty) unawaited(_loadRecent(scope));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _messageFor(e);
        _loadingEntries = false;
      });
    }
  }

  /// 这个 scope 里最近改过的文件（按 mtime，v3 里没有访问记录）。
  Future<void> _loadRecent(PouchScope scope) async {
    setState(() {
      _loadingRecent = true;
      _recentError = null;
    });
    try {
      final store = await _store();
      final files = await store.recentFiles(scope, limit: _recentLimit);
      if (!mounted) return;
      setState(() {
        _recentFiles = files;
        _loadingRecent = false;
      });
      unawaited(_resolveFolderLabels(
        files.map((entry) => p.basename(p.dirname(entry.path))),
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _recentError = _messageFor(e);
        _loadingRecent = false;
      });
    }
  }

  /// 左栏选「最近」或「全部文件」。
  void _selectNav(_FilesNav nav) {
    final scope = _scope;
    if (scope == null) return;
    // 切到「最近」或切回目录都是换了一批列表，勾上的先清掉。
    setState(() {
      _nav = nav;
      _selected.clear();
    });
    if (nav == _FilesNav.recent) {
      unawaited(_loadRecent(scope));
    } else if (_path.isNotEmpty) {
      unawaited(_openScope(scope));
    }
  }

  /// 读失败时给人的话 + 错误码。空列表和读不到必须能分开：前者是数据状态，
  /// 后者要让用户看见是哪一类失败（未配对 / 离线 / 无权限…）。
  String _messageFor(Object error) {
    if (error is StoreException) {
      final hint = switch (error.code) {
        StoreError.notPaired => '还没有登录袋子',
        StoreError.masterOffline => '连不上这台主机',
        StoreError.notFound => '这个位置不存在',
        StoreError.crossPouchDenied => '这个地址属于另一只袋子',
        StoreError.aclDenied => '没有权限看这里',
        StoreError.versionConflict => '内容已经被别人改过',
        StoreError.badScope => 'scope 不合法',
        _ => '读取失败',
      };
      final code = error.code.trim();
      return code.isEmpty ? hint : '$hint（$code）';
    }
    return '读取失败：$error';
  }

  void _backToTop() {
    setState(() {
      _scope = null;
      _path = '';
      _entries = const [];
      _error = null;
    });
  }

  void _enterDirectory(StoreEntry entry) {
    final scope = _scope;
    if (scope == null) return;
    _openScope(scope, path: entry.path);
  }

  void _upOneLevel() {
    final scope = _scope;
    if (scope == null) return;
    if (_path.isEmpty) {
      // 锁在 files 上时根目录就是底：退出交给路由返回，不再退到 scope 名单
      // （那份名单只有一个 files，退过去等于原地打转）。
      if (_lockedNav) {
        unawaited(Navigator.maybePop(context));
      } else {
        _backToTop();
      }
      return;
    }
    final slash = _path.lastIndexOf('/');
    _openScope(scope, path: slash < 0 ? '' : _path.substring(0, slash));
  }

  Future<GroupSharedFiles> _shared() async =>
      widget.sharedFiles ?? await GroupSharedFiles.resolve();

  /// 点文件：交给 [StoreOpenService]（图片/文本直接预览，其余物化后系统打开）。
  Future<void> _openFile(PouchScope scope, StoreEntry entry) async {
    final store = await _store();
    // 召回命中可能带自己的 uri；优先用它，避免把子 scope 的文件当父 scope 打开。
    final uri = entry.uri.isNotEmpty
        ? entry.uri
        : store.uriFor(scope, entry.path).format();
    if (!mounted) return;
    await StoreOpenService.instance.openStoreUri(context, uri);
  }

  /// 往当前目录传文件；重名自动加 ` (1)`，不覆盖已有文件。
  Future<void> _uploadFiles() async {
    final scope = _scope;
    if (scope == null || _busy) return;
    final picked = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (picked == null || picked.files.isEmpty) return;
    if (!mounted) return;
    setState(() => _busy = true);
    final failures = <String>[];
    final dir = PouchScopeBrowserScreen.uploadDirFor(scope, _path);
    var uploaded = 0;
    try {
      final taken = {for (final entry in _entries) entry.path.split('/').last};
      for (final item in picked.files) {
        final localPath = item.path;
        if (localPath == null) continue;
        final file = File(localPath);
        if (!await file.exists()) continue;
        final name = _uniqueName(p.basename(localPath), taken);
        taken.add(name);
        final path = dir.isEmpty ? name : '$dir/$name';
        try {
          await _writeBytes(scope, path, await file.readAsBytes());
          uploaded++;
        } catch (e) {
          failures.add('$name：${_messageFor(e)}');
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (failures.isEmpty) {
      _toast('已上传 $uploaded 个文件');
    } else {
      _toast('上传失败——${failures.join('；')}');
    }
    if (uploaded > 0) (await _store()).clearSearchCache();
    await _openScope(scope, path: _path);
  }

  bool _isGroupSharedPath(PouchScope scope, String path) {
    if (!scope.isGroup || scope.isSubScope) return false;
    final norm = path.trim().replaceAll(RegExp(r'^/+'), '');
    return norm == GroupSharedFiles.filesDir ||
        norm.startsWith('${GroupSharedFiles.filesDir}/');
  }

  /// 写一份文件：群共享目录走 [GroupSharedFiles]，其余直接写 scope。
  Future<void> _writeBytes(
    PouchScope scope,
    String path,
    Uint8List bytes,
  ) async {
    if (_isGroupSharedPath(scope, path)) {
      await (await _shared()).write(scope.ownerId, path, bytes);
      return;
    }
    await (await _store()).write(scope, path, bytes);
  }

  /// 删工作流 scope 里的 `artifacts/**` 时把「产物会一起删」说清楚；不是
  /// 新增删除动作，只是沿用已有文件 / 批量删除的确认框。
  bool _isArtifactPath(String path) {
    final normalized = path.replaceAll(RegExp(r'^/+'), '');
    return normalized == 'artifacts' || normalized.startsWith('artifacts/');
  }

  String _deleteMessage(PouchScope scope, List<String> paths, String base) {
    if (scope.family != PouchScopeFamily.flow || !paths.any(_isArtifactPath)) {
      return base;
    }
    return '$base\n\n${flowArtifactDeletionWarning(context)}';
  }

  /// 删除一份文件（操作菜单里的「删除」）；确认框先过一道。
  Future<void> _deleteEntry(PouchScope scope, StoreEntry entry) async {
    final l10n = AppLocalizations.of(context);
    final name = entry.path.split('/').last;
    final confirmed = await _confirmDelete(
      title: l10n.storage_deleteFileTitle,
      message: _deleteMessage(
          scope, [entry.path], l10n.storage_deleteFileConfirm(name)),
    );
    if (confirmed != true) return;
    await _deletePaths(scope, [entry.path], deletedMessage: '已删除 $name');
  }

  /// 批量删除：确认一次，逐个删，失败的带上原因。
  Future<void> _deleteSelected(PouchScope scope) async {
    final l10n = AppLocalizations.of(context);
    final paths = _selected.toList()..sort();
    if (paths.isEmpty) return;
    final confirmed = await _confirmDelete(
      title: l10n.storage_deleteFileTitle,
      message: _deleteMessage(
          scope, paths, l10n.storage_deleteManyConfirm(paths.length)),
    );
    if (confirmed != true) return;
    await _deletePaths(scope, paths);
    if (!mounted) return;
    setState(() {
      _batchMode = false;
      _selected.clear();
    });
  }

  Future<bool?> _confirmDelete({
    required String title,
    required String message,
  }) {
    final l10n = AppLocalizations.of(context);
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.common_cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.common_delete),
          ),
        ],
      ),
    );
  }

  /// 真删：[paths] 里每一条都走各自 scope 的写入口（群共享面只有
  /// [GroupSharedFiles] 一个入口）。删完刷列表，锁定时连「最近」一起刷。
  Future<void> _deletePaths(
    PouchScope scope,
    List<String> paths, {
    String? deletedMessage,
  }) async {
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    final failures = <String>[];
    var deleted = 0;
    try {
      for (final path in paths) {
        try {
          if (_isGroupSharedPath(scope, path)) {
            await (await _shared()).delete(scope.ownerId, path);
          } else {
            await (await _store()).delete(scope, path);
          }
          deleted++;
        } catch (e) {
          failures.add('${path.split('/').last}：${_messageFor(e)}');
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (failures.isEmpty) {
      _toast(deletedMessage ?? '已删除 $deleted 个文件');
    } else {
      _toast('删除失败——${failures.join('；')}');
    }
    if (deleted > 0) (await _store()).clearSearchCache();
    await _openScope(scope, path: _path);
    // 从「最近」里删的时候当前目录不一定刷得到那一条，单独再取一次。
    if (_lockedNav && (_showRecent || _path.isEmpty)) {
      await _loadRecent(scope);
    }
  }

  /// 单条文件的操作菜单：桌面右键 / 长按，移动端长按。
  ///
  /// [position] 是右键的那一点；长按没有位置，退回到整行居中
  /// （和主会话行的菜单一个做法）。
  Future<void> _showEntryMenu(
    PouchScope scope,
    StoreEntry entry, {
    required BuildContext rowContext,
    Offset? position,
  }) async {
    final l10n = AppLocalizations.of(context);
    final box = rowContext.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;
    final anchor = position ??
        box.localToGlobal(box.size.center(Offset.zero), ancestor: overlay);
    final rect = RelativeRect.fromLTRB(
      anchor.dx,
      anchor.dy,
      overlay.size.width - anchor.dx,
      overlay.size.height - anchor.dy,
    );
    final action = await showMenu<String>(
      context: context,
      position: rect,
      items: [
        PopupMenuItem<String>(
          value: 'open',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.open_in_new_outlined, size: 20),
              const SizedBox(width: 12),
              Text(l10n.storage_entryOpen),
            ],
          ),
        ),
        // 目录删不掉：hub 的 delete 只对文件有意义。
        if (!entry.isDir)
          PopupMenuItem<String>(
            value: 'delete',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.delete_outline,
                  size: 20,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 12),
                Text(
                  l10n.common_delete,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ),
          ),
      ],
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'open':
        if (entry.isDir) {
          _enterDirectory(entry);
        } else {
          await _openFile(scope, entry);
        }
      case 'delete':
        await _deleteEntry(scope, entry);
    }
  }

  /// 批量模式下勾掉/勾上一项。目录不给勾（删不掉）。
  void _toggleSelected(StoreEntry entry) {
    setState(() {
      if (!_selected.remove(entry.path)) _selected.add(entry.path);
    });
  }

  void _exitBatchMode() {
    setState(() {
      _batchMode = false;
      _selected.clear();
    });
  }

  /// 同目录重名时依次试 `name (1).ext`、`name (2).ext`…
  static String _uniqueName(String name, Set<String> taken) {
    if (!taken.contains(name)) return name;
    final ext = p.extension(name);
    final base =
        ext.isEmpty ? name : name.substring(0, name.length - ext.length);
    for (var i = 1;; i++) {
      final candidate = '$base ($i)$ext';
      if (!taken.contains(candidate)) return candidate;
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// 袋子级入口：用量、回收站、快照与恢复。和旧数据浏览页同一组页面。
  void _openBagMenu(String id) {
    final Widget screen = switch (id) {
      StorageBagMenu.recycle => const StorageSpaceSettingsScreen(
          section: StorageSpaceSettingsSection.recycle,
        ),
      StorageBagMenu.snapshots => const StorageSnapshotsScreen(),
      _ => const StorageSpaceSettingsScreen(
          section: StorageSpaceSettingsSection.usage,
        ),
    };
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => screen),
    );
  }

  List<Widget> _bagMenuButton(AppLocalizations l10n) {
    if (widget.pickForAttachment) return const [];
    return [
      PopupMenuButton<String>(
        key: const ValueKey('pouch-bag-menu'),
        tooltip: l10n.storage_categoryManage,
        icon: const Icon(Icons.more_horiz),
        onSelected: _openBagMenu,
        itemBuilder: (context) => [
          PopupMenuItem(
            value: StorageBagMenu.usage,
            child: Text(l10n.storage_usageTitle),
          ),
          PopupMenuItem(
            value: StorageBagMenu.recycle,
            child: Text(l10n.storage_recycleSection),
          ),
          PopupMenuItem(
            value: StorageBagMenu.snapshots,
            child: Text(l10n.storage_entrySnapshots),
          ),
        ],
      ),
    ];
  }

  Widget _searchButton(AppLocalizations l10n, PouchScope scope) => IconButton(
        key: const ValueKey('pouch-search'),
        icon: const Icon(Icons.search),
        tooltip: l10n.storage_searchFiles,
        onPressed: () => _openSearch(scope),
      );

  /// 在当前 scope 内搜索或切换「全袋召回」（Rust Hub `recall.search` + 离线镜像兜底）。
  Future<void> _openSearch(PouchScope scope) async {
    final l10n = AppLocalizations.of(context);
    final store = await _store();
    if (!mounted) return;
    final selection = await showSearch<PouchSearchSelection?>(
      context: context,
      delegate: PouchScopeSearchDelegate(
        hint: l10n.storage_browserSearchHint,
        scopeLabel: _scopeTitle(scope),
        scopeLabelOf: _scopeLabelForId,
        nameOf: (entry) => _fileName(l10n, scope, entry),
        search: (query) => _searchScope(scope, query),
        globalRecall: widget.lockToInitialScope
            ? null
            : (query) => store.recallSearch(
                  PouchRecallQuery(query: query, limit: 50),
                ),
      ),
    );
    if (!mounted || selection == null) return;
    final picked = selection.entry;
    if (picked != null) {
      if (widget.pickForAttachment) {
        await _togglePicked(scope, picked);
      } else {
        await _openFile(scope, picked);
      }
      return;
    }
    final hit = selection.recallHit;
    if (hit == null) return;
    if (hit.isRecord) {
      await _showRecallRecordDialog(store, hit);
      return;
    }
    final targetScope = PouchScope.tryParse(hit.scope) ?? scope;
    final entry = StoreEntry(
      path: hit.pathOrKey,
      size: 0,
      sha256: '',
      mtimeMs: hit.mtimeMs,
      title: hit.title,
      uri: hit.uri,
    );
    if (widget.pickForAttachment) {
      await _togglePicked(targetScope, entry);
    } else {
      await _openFile(targetScope, entry);
    }
  }

  Future<void> _showRecallRecordDialog(
    PouchScopeStore store,
    PouchRecallHit hit,
  ) async {
    String body = hit.summary ?? hit.snippet;
    try {
      final summary = await store.recallSummary(hit.uri);
      if (summary.summary.isNotEmpty) {
        body = summary.summary;
      }
    } catch (_) {}
    if (!mounted) return;
    final scopeTitle = _scopeLabelForId(hit.scope);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(hit.title.isNotEmpty ? hit.title : hit.pathOrKey),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$scopeTitle · ${hit.pathOrKey}',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              SelectableText(body.isNotEmpty ? body : hit.uri),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  /// 全局召回结果里的 scope 名称：优先用已解析的标签，缺失时只显示种类名。
  String _scopeLabelForId(String id) {
    final scope = PouchScope.tryParse(id);
    if (scope == null) return id;
    final known = _scopeLabels[scope.id]?.title.trim();
    if (known != null && known.isNotEmpty) return known;
    return _scopeTitle(scope);
  }

  Future<List<StoreEntry>> _searchScope(
    PouchScope scope,
    String query,
  ) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const <StoreEntry>[];
    final store = await _store();
    final results = <StoreEntry>[];
    final seen = <String>{};
    void addAll(Iterable<StoreEntry> entries) {
      for (final entry in entries) {
        if (seen.add(entry.path)) results.add(entry);
      }
    }

    // 主机在 index.db 里过滤并排序，只回命中项。
    addAll(await store.search(scope, query: q));
    if (!mounted) return const <StoreEntry>[];
    final tokens = q
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .take(8)
        .toList();

    // 附件在索引里只有 sha256；本地消息里拿到原名命中的 hash 后，再按 hash
    // 查一次索引，避免为了原名把整个 scope 的清单拉回来。路径已经命中很多
    // 时不再补这一轮，避免普通搜索额外打一串网络请求。
    if (results.length < 20) {
      final hashes = <String>{};
      final scoped =
          _attachmentNamesByScope[scope.id] ?? const <String, String>{};
      for (final entry in <MapEntry<String, String>>[
        ...scoped.entries,
        ..._attachmentNames.entries,
      ]) {
        final name = entry.value.toLowerCase();
        if (tokens.every(name.contains)) hashes.add(entry.key);
      }
      for (final hash in hashes.take(8)) {
        addAll(await store.search(scope, query: hash, limit: 200));
        if (results.length >= 200 || !mounted) break;
      }
    }
    return results.take(200).toList();
  }

  List<Widget> _manageEntries(AppLocalizations l10n) {
    if (widget.pickForAttachment) return const [];
    return [
      const Divider(height: 24),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: Text(
          l10n.storage_categoryManage,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.primary,
              ),
        ),
      ),
      ListTile(
        key: const ValueKey('pouch-menu-usage'),
        leading: const Icon(Icons.pie_chart_outline),
        title: Text(l10n.storage_usageTitle),
        onTap: () => _openBagMenu(StorageBagMenu.usage),
      ),
      ListTile(
        key: const ValueKey('pouch-menu-recycle'),
        leading: const Icon(Icons.restore_from_trash_outlined),
        title: Text(l10n.storage_recycleSection),
        onTap: () => _openBagMenu(StorageBagMenu.recycle),
      ),
      ListTile(
        key: const ValueKey('pouch-menu-snapshots'),
        leading: const Icon(Icons.backup_outlined),
        title: Text(l10n.storage_entrySnapshots),
        subtitle: Text(l10n.storage_entrySnapshotsSub),
        onTap: () => _openBagMenu(StorageBagMenu.snapshots),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scope = _scope;
    final title = _titleFor(l10n, scope);
    return PopScope<Object?>(
      // 还在子目录里时，系统返回先往上走一级，不直接关掉整页。
      canPop: !_inSubfolder,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _upOneLevel();
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = _wideFor(context, constraints);
          // 宽屏文件页把当前位置交给内容区工具栏，标题只留页面名，
          // 避免同一段路径在标题栏和面包屑里各出现一次。
          final pageTitle = wide && _lockedNav && !_batchMode && scope != null
              ? _scopeTitle(scope)
              : title;
          // 宽屏两栏：左边常驻列表，右边是当前 scope 的内容，和玉简页
          // 一个布局。窄屏仍是「顶层列表 → 点进 scope」的两级导航。
          return Scaffold(
            appBar: AppBar(
              elevation: 0,
              scrolledUnderElevation: 0,
              title: Text(pageTitle),
              leading: (wide || scope == null)
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.arrow_back),
                      tooltip:
                          MaterialLocalizations.of(context).backButtonTooltip,
                      onPressed: _upOneLevel,
                    ),
              actions: widget.pickForAttachment
                  ? <Widget>[
                      if (scope != null) _searchButton(l10n, scope),
                      // 退回到 scope 列表时也要留着确认入口：_picked 还在，
                      // 否则一次系统返回就把已选文件静默丢掉。
                      TextButton(
                        onPressed: _picked.isEmpty ? null : _finishPick,
                        child: Text(
                          '${l10n.common_confirm} (${_picked.length})',
                        ),
                      ),
                    ]
                  : <Widget>[
                      ..._bagMenuButton(l10n),
                      if (scope != null && !_batchMode)
                        _searchButton(l10n, scope),
                      if (scope != null)
                        ...(_batchMode
                            ? _buildBatchActions(l10n, scope)
                            : <Widget>[
                                IconButton(
                                  icon: const Icon(Icons.checklist_outlined),
                                  tooltip: l10n.storage_batchActions,
                                  onPressed: () =>
                                      setState(() => _batchMode = true),
                                ),
                              ]),
                    ],
            ),
            body: wide
                ? Row(
                    children: [
                      SizedBox(
                        width: _listPaneWidth,
                        child: _lockedNav
                            ? _buildFilesNavPane(l10n)
                            : _buildScopeListPane(),
                      ),
                      _buildPaneSplitter(constraints.maxWidth),
                      Expanded(
                        child: scope == null
                            ? _buildPickScopeHint(l10n)
                            : _buildContent(l10n, scope, wide: true),
                      ),
                    ],
                  )
                : (scope == null
                    ? _buildScopeListPane()
                    : _buildContent(l10n, scope, wide: false)),
            floatingActionButton: scope == null ||
                    _showRecent ||
                    _batchMode ||
                    widget.pickForAttachment ||
                    (_lockedNav && wide)
                ? null
                : FloatingActionButton.small(
                    tooltip: l10n.storage_upload,
                    onPressed: _busy ? null : _uploadFiles,
                    child: const Icon(Icons.file_upload_outlined),
                  ),
          );
        },
      ),
    );
  }

  /// 右栏：子目录（或「最近」）上面一条路径栏，下面是目录列表。
  Widget _buildContent(
    AppLocalizations l10n,
    PouchScope scope, {
    required bool wide,
  }) {
    // 从私聊/群聊直接进某个 scope 时根目录上会叠两层导航条：标题栏已经是
    // `scope.displayName`，下面路径栏又只有同一个名字和一个禁用的返回箭头。
    // 根目录不画这第二层；进了子目录（面包屑要能回上级）、或「最近」视图
    // （根那一段是回「全部文件」的入口）才保留。
    final showPathBar = _path.isNotEmpty || _showRecent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_lockedNav && wide)
          _buildFilesToolbar(l10n, scope)
        else if (showPathBar)
          _buildPathBar(l10n, scope),
        Expanded(
          child: _showRecent
              ? _buildRecentView(l10n, scope)
              : _buildEntries(l10n, scope, wide: wide),
        ),
      ],
    );
  }

  /// 路径栏：返回按钮 + 可点的路径（`文件 / 项目资料 / 2026`）。
  ///
  /// 进了子目录以后这是主要的回退入口——宽屏没有标题栏返回键，只点左栏的
  /// scope 名也只能回到根。
  Widget _buildPathBar(AppLocalizations l10n, PouchScope scope) {
    final segments = <({String label, VoidCallback? onTap})>[
      (
        label: _scopeTitle(scope),
        // 在「最近」视图里，根这一段就是回到全部文件的入口。
        onTap: _showRecent
            ? () => _selectNav(_FilesNav.all)
            : (_path.isEmpty ? null : () => _openScope(scope)),
      ),
    ];
    final parts = _path.split('/').where((part) => part.isNotEmpty).toList();
    var acc = '';
    for (var i = 0; i < parts.length; i++) {
      acc = acc.isEmpty ? parts[i] : '$acc/${parts[i]}';
      final target = acc;
      segments.add((
        label: _folderDisplayName(l10n, parts[i]),
        onTap: i == parts.length - 1
            ? null
            : () => _openScope(scope, path: target),
      ));
    }
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLowest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back, size: 18),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: _path.isEmpty ? null : _upOneLevel,
            ),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < segments.length; i++) ...[
                      if (i > 0)
                        Text(
                          ' / ',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: muted),
                        ),
                      InkWell(
                        onTap: segments[i].onTap,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 6),
                          child: Text(
                            segments[i].label,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  fontWeight: segments[i].onTap == null
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                  color: segments[i].onTap == null
                                      ? Theme.of(context).colorScheme.primary
                                      : null,
                                ),
                          ),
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
    );
  }

  bool _wideFor(BuildContext context, BoxConstraints constraints) =>
      LayoutUtils.isDesktopLayout(context) && constraints.maxWidth >= 720;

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
          width: 8,
          child: Center(
            child: Container(width: 1, color: line),
          ),
        ),
      ),
    );
  }

  /// 宽屏左边还没选 scope 时的提示。
  Widget _buildPickScopeHint(AppLocalizations l10n) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.folder_open_outlined,
            size: 48,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            l10n.storage_pickScopeHint,
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  /// 标题栏右侧：批量模式下的「取消 / 删除 N 项」。
  ///
  /// 退出批量模式的入口就在这里，和「批量操作」按钮同一个位置，
  /// 免得宽屏、窄屏各有一套说法。
  List<Widget> _buildBatchActions(AppLocalizations l10n, PouchScope scope) {
    final error = Theme.of(context).colorScheme.error;
    final count = _selected.length;
    return <Widget>[
      TextButton(
        onPressed: _exitBatchMode,
        child: Text(l10n.common_cancel),
      ),
      TextButton.icon(
        onPressed: count == 0 || _busy ? null : () => _deleteSelected(scope),
        icon: Icon(Icons.delete_outline, size: 18, color: error),
        label: Text(
          count == 0 ? l10n.common_delete : '${l10n.common_delete} $count',
          style: TextStyle(color: count == 0 ? null : error),
        ),
      ),
      const SizedBox(width: 8),
    ];
  }

  String _titleFor(AppLocalizations l10n, PouchScope? scope) {
    if (_batchMode) return l10n.storage_selectedCount(_selected.length);
    if (scope == null) return widget.title ?? l10n.storage_scopeTitle;
    if (_showRecent) return l10n.storage_recentTitle;
    final name = _path.isEmpty
        ? ''
        : ' / ${_folderDisplayName(l10n, _path.split('/').last)}';
    return '${_scopeTitle(scope)}$name';
  }

  /// scope 的展示名：优先用本地库解析出的群名 / 会话标题 / 助手名。
  ///
  /// 解析不到时只给种类名（「群」「会话」…），不回落到带原始 id 的
  /// `PouchScope.displayName`。
  String _scopeTitle(PouchScope scope) {
    final title = _scopeLabels[scope.id]?.title.trim();
    if (title != null && title.isNotEmpty) return title;
    if (scope.isSystem || scope.isFiles || scope.isApp) {
      return scope.displayName;
    }
    if (scope.isSession) return '会话';
    return switch (scope.rootDomain) {
      'group' => '群',
      'agent' => '助手',
      'flow' => '工作流',
      _ => scope.displayName,
    };
  }

  /// scope 的副标题：名称已解析时是父级 / 种类，未解析时提示名称没同步。
  String? _scopeSubtitle(AppLocalizations l10n, PouchScope scope) {
    final subtitle = _scopeLabels[scope.id]?.subtitle?.trim();
    if (subtitle != null && subtitle.isNotEmpty) return subtitle;
    if (_pendingScopeLabels.contains(scope.id)) return null;
    if (scope.isSystem || scope.isFiles || scope.isApp) {
      return null;
    }
    return l10n.storage_scopeNameUnknown;
  }

  Widget? _scopeSubtitleText(AppLocalizations l10n, PouchScope scope) {
    final subtitle = _scopeSubtitle(l10n, scope);
    return subtitle == null ? null : Text(subtitle);
  }

  /// 锁定模式（一级「文件」入口）的左栏：最近 / 全部文件 / 管理。
  ///
  /// 根目录的文件夹只在右栏内容区出现，左栏不再重复一份；锁在 files 上时
  /// scope 名单只有一项，也不再列。
  Widget _buildFilesNavPane(AppLocalizations l10n) {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        ListTile(
          leading: const Icon(Icons.history_outlined),
          title: Text(l10n.storage_spaceRecent),
          selected: _nav == _FilesNav.recent,
          onTap: () => _selectNav(_FilesNav.recent),
        ),
        ListTile(
          leading: const Icon(Icons.folder_outlined),
          title: Text(l10n.storage_filesAllFiles),
          // 进子目录时也保持选中：左栏是「位置」，不该因为往下走一层就丢高亮。
          selected: _nav == _FilesNav.all,
          onTap: () => _selectNav(_FilesNav.all),
        ),
        ..._manageEntries(l10n),
      ],
    );
  }

  /// 系统目录名 → 用户能看懂的标签；不认识的目录保留原名。
  String _folderDisplayName(AppLocalizations l10n, String raw) {
    final system = switch (raw.toLowerCase()) {
      'chat' => l10n.storage_folderChat,
      'general' => l10n.storage_folderGeneral,
      'imported' => l10n.storage_folderImported,
      'imported-artifacts' => l10n.storage_folderImportedArtifacts,
      'imported-attachments' => l10n.storage_folderImportedAttachments,
      'uploads' => l10n.storage_folderUploads,
      'attachments' => l10n.storage_runtimeAttachments,
      'artifacts' => l10n.storage_spaceArtifacts,
      'files' => l10n.storage_spaceFiles,
      _ => null,
    };
    if (system != null) return system;
    // 群 / 助手目录名是 id，解析到名称才替换；用户自建目录原样保留。
    final resolved = _folderLabels[raw]?.label.trim();
    if (resolved != null && resolved.isNotEmpty) return resolved;
    return raw;
  }

  /// 文件展示名：聊天附件优先用本地消息里记下的原始文件名。
  String _fileName(AppLocalizations l10n, PouchScope scope, StoreEntry entry) {
    final leaf = p.basename(entry.path);
    if (StoreFileVisual.isChatAttachmentPath(entry.path)) {
      final named = (_attachmentNamesByScope[scope.id]?[leaf.toLowerCase()] ??
              _attachmentNames[leaf.toLowerCase()])
          ?.trim();
      if (named != null && named.isNotEmpty) return named;
    }
    return StoreFileVisual.displayFriendlyName(l10n, scope.id, entry.path);
  }

  /// 按当前排序方式复制一份列表；目录始终排在文件前面。
  ///
  /// 排序用展示名而不是原始路径：聊天附件显示的是消息里的原名，按 hash
  /// 排会让同一目录里的文件看起来毫无顺序。
  List<StoreEntry> _sortedEntries(
    AppLocalizations l10n,
    PouchScope scope,
  ) {
    final displayNames = <String, String>{
      for (final entry in _entries)
        entry.path: (entry.isDir
                ? _folderDisplayName(l10n, p.basename(entry.path))
                : _fileName(l10n, scope, entry))
            .toLowerCase(),
    };
    int byName(StoreEntry a, StoreEntry b) => (displayNames[a.path] ?? a.path)
        .compareTo(displayNames[b.path] ?? b.path);
    final list = List<StoreEntry>.of(_entries);
    list.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      final order = switch (_sort) {
        _EntrySort.name => 0,
        _EntrySort.modified => b.mtimeMs.compareTo(a.mtimeMs),
        _EntrySort.size => b.size.compareTo(a.size),
      };
      return order != 0 ? order : byName(a, b);
    });
    return list;
  }

  /// 宽屏文件页内容区顶部：常驻面包屑 + 数量摘要 + 排序 + 上传。
  Widget _buildFilesToolbar(AppLocalizations l10n, PouchScope scope) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final folderCount = _entries.where((entry) => entry.isDir).length;
    final fileCount = _entries.length - folderCount;
    final crumbs = <({String label, VoidCallback? onTap})>[
      (
        label: l10n.storage_filesAllFiles,
        onTap: _showRecent || _path.isNotEmpty
            ? () => _selectNav(_FilesNav.all)
            : null,
      ),
    ];
    if (_showRecent) {
      crumbs.add((label: l10n.storage_recentTitle, onTap: null));
    } else if (_path.isNotEmpty) {
      final parts = _path.split('/').where((part) => part.isNotEmpty).toList();
      var acc = '';
      for (var i = 0; i < parts.length; i++) {
        acc = acc.isEmpty ? parts[i] : '$acc/${parts[i]}';
        final target = acc;
        crumbs.add((
          label: _folderDisplayName(l10n, parts[i]),
          onTap: i == parts.length - 1
              ? null
              : () => _openScope(scope, path: target),
        ));
      }
    }

    return Material(
      key: const ValueKey('files-toolbar'),
      color: scheme.surfaceContainerLowest,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 560;
          final showActions = !_showRecent && !_batchMode;
          return Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
            child: Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.arrow_back, size: 18),
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: _path.isEmpty && !_showRecent
                      ? null
                      : _showRecent
                          ? () => _selectNav(_FilesNav.all)
                          : _upOneLevel,
                ),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < crumbs.length; i++) ...[
                          if (i > 0)
                            Text(
                              ' / ',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: muted),
                            ),
                          InkWell(
                            onTap: crumbs[i].onTap,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 6),
                              child: Text(
                                crumbs[i].label,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      fontWeight: crumbs[i].onTap == null
                                          ? FontWeight.w600
                                          : FontWeight.normal,
                                      color: crumbs[i].onTap == null
                                          ? scheme.primary
                                          : null,
                                    ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (showActions &&
                    !_loadingEntries &&
                    _error == null &&
                    !compact) ...[
                  const SizedBox(width: 8),
                  Text(
                    l10n.storage_filesSummary(folderCount, fileCount),
                    style: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(color: muted),
                  ),
                ],
                if (showActions) ...[
                  PopupMenuButton<_EntrySort>(
                    tooltip: l10n.storage_sortBy,
                    icon: const Icon(Icons.sort, size: 20),
                    initialValue: _sort,
                    onSelected: (value) => setState(() => _sort = value),
                    itemBuilder: (context) => [
                      CheckedPopupMenuItem(
                        value: _EntrySort.name,
                        checked: _sort == _EntrySort.name,
                        child: Text(l10n.storage_sortName),
                      ),
                      CheckedPopupMenuItem(
                        value: _EntrySort.modified,
                        checked: _sort == _EntrySort.modified,
                        child: Text(l10n.storage_sortModified),
                      ),
                      CheckedPopupMenuItem(
                        value: _EntrySort.size,
                        checked: _sort == _EntrySort.size,
                        child: Text(l10n.storage_sortSize),
                      ),
                    ],
                  ),
                  if (compact)
                    IconButton.filledTonal(
                      tooltip: l10n.storage_upload,
                      onPressed: _busy ? null : _uploadFiles,
                      icon: const Icon(Icons.file_upload_outlined, size: 18),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: FilledButton.tonalIcon(
                        onPressed: _busy ? null : _uploadFiles,
                        icon: const Icon(Icons.file_upload_outlined, size: 18),
                        label: Text(l10n.storage_upload),
                      ),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildScopeListPane() {
    final l10n = AppLocalizations.of(context);
    if (_loadingScopes) {
      return const Center(child: CircularProgressIndicator());
    }
    final locked = widget.lockToInitialScope ? widget.initialScope : null;
    final visible = locked == null
        ? _scopes
        : _scopes.where((scope) => scope.id == locked.id).toList();
    final groups = groupPouchScopes(visible);
    // 已经进到某个 scope 时，名单读不到不再占左栏顶部报错——用户看的是
    // 右边内容，那里的错误才是主信息（宽屏两栏下免得同一句报两遍）。
    final scopesError = _scope == null ? _scopesError : null;
    return ListView(
      children: [
        if (scopesError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 18,
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      scopesError,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _loadingScopes ? null : _reloadScopes,
                    child: Text(l10n.common_retry),
                  ),
                ],
              ),
            ),
          ),
        for (final group in groups) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              group.label,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              group.subtitle,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
          for (final scope in group.scopes)
            Padding(
              padding: EdgeInsets.only(
                left: scope.isSubScope ? 16.0 : 0,
              ),
              child: ListTile(
                selected: _scope?.id == scope.id,
                leading: Icon(_iconFor(scope)),
                title: Text(_scopeTitle(scope)),
                subtitle: _scopeSubtitleText(l10n, scope),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openScope(scope),
              ),
            ),
        ],
        ..._manageEntries(l10n),
      ],
    );
  }

  void _reloadScopes() {
    setState(() {
      _loadingScopes = true;
      _scopesError = null;
    });
    _loadScopes();
  }

  /// 目录列表。窄屏且停在根目录时，上面带一节「最近」。
  Widget _buildEntries(
    AppLocalizations l10n,
    PouchScope scope, {
    required bool wide,
  }) {
    if (_loadingEntries) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(error, textAlign: TextAlign.center),
        ),
      );
    }
    // 宽屏的「最近」在左栏有入口，不在这里再摆一遍。
    final strip = (_lockedNav && _path.isEmpty && !wide)
        ? _buildRecentStrip(l10n, scope)
        : null;
    final entries = _sortedEntries(l10n, scope);
    if (entries.isEmpty) {
      // 空态：这一层确实没有条目（读失败走上面的 error 分支，带错误码）。
      final empty = Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.folder_open_outlined,
                size: 40,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 8),
              Text(
                '这个位置还没有文件',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
      if (strip == null) return empty;
      return Column(
        children: [strip, Expanded(child: empty)],
      );
    }
    final offset = strip == null ? 0 : 1;
    return ListView.builder(
      itemCount: entries.length + offset,
      itemBuilder: (context, index) {
        if (strip != null && index == 0) return strip;
        return _buildEntryTile(l10n, scope, entries[index - offset]);
      },
    );
  }

  /// 目录里的一行。
  ///
  /// 删除不再挂在行尾（原来那个垃圾桶图标）：桌面右键或长按、移动端长按
  /// 出操作菜单，删除在菜单里。批量模式下行首换成复选框，点一下就勾上。
  Widget _buildEntryTile(
    AppLocalizations l10n,
    PouchScope scope,
    StoreEntry entry,
  ) {
    final rawName = entry.path.split('/').last;
    final name = entry.isDir
        ? _folderDisplayName(l10n, rawName)
        : _fileName(l10n, scope, entry);
    final stamp = _formatStamp(entry.mtimeMs);
    final selected = _selected.contains(entry.path);
    final picking = widget.pickForAttachment;
    final pickedUri = _entryUri(scope, entry);
    final isPicked =
        pickedUri != null && _picked.any((ref) => ref.storeUri == pickedUri);
    final tile = ListTile(
      selected: selected || (picking && isPicked),
      leading: entry.isDir
          ? const Icon(Icons.folder_outlined)
          : _batchMode
              ? Checkbox(
                  value: selected,
                  onChanged: (_) => _toggleSelected(entry),
                )
              : picking
                  ? Checkbox(
                      value: isPicked,
                      onChanged: (_) => unawaited(_togglePicked(scope, entry)),
                    )
                  : _scopedAvatar(scope, entry),
      title: name != rawName
          ? Tooltip(message: rawName, child: Text(name))
          : Text(name),
      subtitle: entry.isDir
          ? (stamp.isEmpty
              ? null
              : Text(l10n.storage_browserLastModified(stamp)))
          : Text([
              _formatSize(entry.size),
              if (stamp.isNotEmpty) stamp,
            ].join(' · ')),
      onTap: entry.isDir
          ? () => _enterDirectory(entry)
          : _batchMode
              ? () => _toggleSelected(entry)
              : picking
                  ? () => unawaited(_togglePicked(scope, entry))
                  : () => _openFile(scope, entry),
    );
    if (_batchMode || picking) return tile;
    return Builder(
      builder: (rowContext) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: () => _showEntryMenu(scope, entry, rowContext: rowContext),
        onSecondaryTapUp: (details) => _showEntryMenu(
          scope,
          entry,
          rowContext: rowContext,
          position: details.globalPosition,
        ),
        child: tile,
      ),
    );
  }

  /// 三段式地址：缩略图物化和选附件引用共用，避免各拼一套。
  String? _entryUri(PouchScope scope, StoreEntry entry) {
    final id = _pouchId;
    if (id == null || id.isEmpty) return null;
    return PouchV2Uri(pouchId: id, scope: scope.id, path: entry.path).format();
  }

  /// 只有图片才为缩略图拉一份袋子里的字节；其它文件画类型图标，免得打开
  /// 一个装满 PDF 的目录就发几十次全量读。缓存目录用 pouchId + scope 分开，
  /// 换袋子或分区不同不会互相串。
  Widget _scopedAvatar(PouchScope scope, StoreEntry entry) {
    if (StoreFileVisual.resolveKind(path: entry.path) !=
        StoreFileVisualKind.image) {
      return const Icon(Icons.description_outlined);
    }
    final uri = _entryUri(scope, entry);
    final id = _pouchId;
    if (uri == null || id == null || id.isEmpty) {
      return const Icon(Icons.description_outlined);
    }
    return StoreFileListAvatar(
      deviceId: id,
      space: scope.id,
      path: entry.path,
      sizeBytes: entry.size,
      storeUri: uri,
    );
  }

  Future<void> _togglePicked(PouchScope scope, StoreEntry entry) async {
    if (_picking) return;
    _picking = true;
    try {
      final store = await _store();
      final pouchId = store.pouchId;
      // 与 _entryUri / isPicked 用同一个 id，勾选状态才不会和引用对不上。
      if (!mounted) return;
      if (_pouchId != pouchId) setState(() => _pouchId = pouchId);
      final ref = StoreAttachmentRef.scoped(
        pouchId: pouchId,
        scope: scope.id,
        path: entry.path,
        displayName: _fileName(
          AppLocalizations.of(context),
          scope,
          entry,
        ),
        sizeBytes: entry.size,
      );
      final index = _picked.indexWhere((item) => item.storeUri == ref.storeUri);
      final atLimit = index < 0 && _picked.length >= widget.maxPickCount;
      setState(() {
        if (index >= 0) {
          _picked.removeAt(index);
        } else if (!atLimit) {
          _picked.add(ref);
        }
      });
      if (atLimit && mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)
                .chat_maxAttachments(widget.maxPickCount)),
          ),
        );
      }
    } catch (_) {
      // 袋子暂时读不到：不抛未捕获异常，勾选保持原样。
    } finally {
      _picking = false;
    }
  }

  void _finishPick() {
    Navigator.of(context).pop(List<StoreAttachmentRef>.from(_picked));
  }

  /// 窄屏根目录顶部那一节「最近」。
  Widget _buildRecentStrip(AppLocalizations l10n, PouchScope scope) {
    final items = _recentFiles.take(_recentStripCount).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
          child: Row(
            children: [
              Icon(
                Icons.history_outlined,
                size: 16,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Text(
                l10n.storage_spaceRecent,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => _selectNav(_FilesNav.recent),
                child: Text(l10n.storage_recentViewAll),
              ),
            ],
          ),
        ),
        if (_loadingRecent && items.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
                child: SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))),
          ),
        if (!_loadingRecent && items.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              l10n.storage_recentEmpty,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        for (final item in items) _buildRecentTile(l10n, scope, item),
        const Divider(height: 16),
      ],
    );
  }

  /// 整个 scope 里最近改过的文件（宽屏左栏「最近」、窄屏「查看全部」）。
  Widget _buildRecentView(AppLocalizations l10n, PouchScope scope) {
    if (_loadingRecent) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _recentError;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(error, textAlign: TextAlign.center),
        ),
      );
    }
    if (_recentFiles.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.history_toggle_off_outlined,
              size: 40,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 8),
            Text(
              l10n.storage_recentEmpty,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }
    return ListView(
      children: [
        for (final item in _recentFiles) _buildRecentTile(l10n, scope, item),
      ],
    );
  }

  /// 「最近」里的文件：文件名 + 所在文件夹 + 时间。
  Widget _buildRecentTile(
    AppLocalizations l10n,
    PouchScope scope,
    StoreEntry entry,
  ) {
    final rawName = entry.path.split('/').last;
    final name = _fileName(l10n, scope, entry);
    final dir = p.dirname(entry.path);
    final parts = <String>[
      dir.isEmpty
          ? _scopeTitle(scope)
          : _folderDisplayName(
              AppLocalizations.of(context), dir.split('/').last)
    ];
    final stamp = _formatStamp(entry.mtimeMs);
    if (stamp.isNotEmpty) parts.add(stamp);
    final selected = _selected.contains(entry.path);
    final tile = ListTile(
      selected: selected,
      leading: _batchMode
          ? Checkbox(value: selected, onChanged: (_) => _toggleSelected(entry))
          : const Icon(Icons.description_outlined),
      title: name != rawName
          ? Tooltip(message: rawName, child: Text(name))
          : Text(name),
      subtitle: Text(parts.join(' · ')),
      onTap: _batchMode
          ? () => _toggleSelected(entry)
          : () => _openFile(scope, entry),
    );
    if (_batchMode) return tile;
    return Builder(
      builder: (rowContext) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: () => _showEntryMenu(scope, entry, rowContext: rowContext),
        onSecondaryTapUp: (details) => _showEntryMenu(
          scope,
          entry,
          rowContext: rowContext,
          position: details.globalPosition,
        ),
        child: tile,
      ),
    );
  }

  /// `10月30日 14:05` / `10/30 14:05`；mtime 为 0（hub 没给）时留空。
  String _formatStamp(int mtimeMs) {
    if (mtimeMs <= 0) return '';
    final t = DateTime.fromMillisecondsSinceEpoch(mtimeMs).toLocal();
    final time =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    if (Localizations.localeOf(context).languageCode == 'zh') {
      return '${t.month}月${t.day}日 $time';
    }
    return '${t.month}/${t.day} $time';
  }

  IconData _iconFor(PouchScope scope) {
    if (scope.isSystem) return Icons.settings_outlined;
    if (scope.isFiles) return Icons.folder_outlined;
    if (scope.isSession) return Icons.forum_outlined;
    if (scope.isApp) {
      return switch (scope.ownerId) {
        'com.shepaw.slip' => Icons.sticky_note_2_outlined,
        'com.shepaw.instruction' => Icons.playlist_add_check_outlined,
        'com.shepaw.skill' => Icons.auto_awesome_outlined,
        'com.shepaw.flow' => Icons.account_tree_outlined,
        _ => Icons.apps_outlined,
      };
    }
    return switch (scope.rootDomain) {
      'group' => Icons.groups_outlined,
      'agent' => Icons.smart_toy_outlined,
      'flow' => Icons.account_tree_outlined,
      _ => Icons.inventory_2_outlined,
    };
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../controllers/flow/flow_executor.dart';
import '../controllers/flow/flow_host_caps.dart';
import '../l10n/app_localizations.dart';
import '../models/jade_slip.dart';
import '../models/jade_slip_copy.dart';
import '../models/remote_agent.dart';
import '../models/store_attachment_ref.dart';
import '../peer/services/hub_flow.dart';
import '../peer/services/peer_agent_ids.dart';
import '../services/chat_navigation_service.dart';
import '../services/jade_slip_service.dart';
import '../services/jade_slip_wake.dart';
import '../services/local_database_service.dart';
import '../services/local_user_identity.dart';
import '../services/she_service.dart';
import '../services/store_open_service.dart';
import '../storage/host_pouch_documents.dart';
import '../storage/local_store.dart';
import '../storage/store_protocol.dart';
import '../storage/store_uri_reader.dart';
import '../theme/app_theme.dart';
import '../widgets/agent_list_avatar.dart';
import '../widgets/chat/storage_file_picker_screen.dart';
import '../widgets/discard_changes_scope.dart';
import '../widgets/jade_slip_flow_binding.dart';
import 'flow_run_screen.dart';
import 'jade_slip_agent_picker.dart';
import 'jade_slip_dispatch.dart';
import 'jade_slip_dispatch_dialog.dart';
import 'jade_slip_flow_dispatch.dart';
import 'storage_shared.dart';

/// 模板选择器的测试替身：编辑页只负责把选中的绑定存下来，选择器本身由派发页
/// 实现（会连主机拉模板列表）。测试注入假的，不用连主机。
@visibleForTesting
typedef JadeSlipFlowTemplatePicker = Future<JadeSlipFlowBinding?> Function(
  BuildContext context, {
  required JadeSlip slip,
  JadeSlipFlowBinding? current,
});

@visibleForTesting
JadeSlipFlowTemplatePicker debugJadeSlipTemplatePicker =
    showJadeSlipFlowTemplatePicker;

/// 读绑定模板定义的测试替身。不连主机。
@visibleForTesting
Future<({int revision, String yaml, List<String>? requiredRoles})?> Function(
  JadeSlipFlowBinding binding,
)? debugJadeSlipFlowSpecLoader;

/// 玉简编辑：标题、清单勾选、备注、负责人、截止日期。
class JadeSlipEditorScreen extends StatefulWidget {
  final String slipId;
  final JadeSlip? initialSlip;
  final bool embedded;
  final bool focusChecklist;
  final bool focusTitle;
  final VoidCallback? onChanged;
  final ValueChanged<String>? onOpenSlip;

  /// 这条玉简已经从主机上删掉。列表要用它把那一行立刻拿掉。
  final ValueChanged<String>? onDeleted;

  const JadeSlipEditorScreen({
    super.key,
    required this.slipId,
    this.initialSlip,
    this.embedded = false,
    this.focusChecklist = false,
    this.focusTitle = false,
    this.onChanged,
    this.onOpenSlip,
    this.onDeleted,
  });

  @override
  State<JadeSlipEditorScreen> createState() => _JadeSlipEditorScreenState();
}

class _JadeSlipEditorScreenState extends State<JadeSlipEditorScreen> {
  final _service = JadeSlipService.instance;
  final _title = TextEditingController();
  final _titleFocus = FocusNode();
  final _goal = TextEditingController();
  final _constraints = TextEditingController();
  final _doneWhen = TextEditingController();
  final _body = TextEditingController();
  final _item = TextEditingController();
  final _itemFocus = FocusNode();
  final _comment = TextEditingController();

  JadeSlip? _slip;
  JadeSlip? _parent;
  List<JadeSlip> _children = const [];
  List<RemoteAgent> _agents = const [];
  bool _saving = false;
  bool _dirty = false;
  bool _closed = false;
  bool _allowPop = false;
  bool _didFocusChecklist = false;
  bool _didFocusTitle = false;
  bool _contractOpen = false;

  /// 主机没自报 `flow_origin`：运行终态不会回写玉简，编辑页给个轻提示。
  bool _flowHostOld = false;
  int _capsGen = 0;

  /// 连续点两次复制时，只有最后一次允许写剪贴板（旧的那次还在取地址 /
  /// 运行详情，回来晚了不能把新内容盖掉）。
  static int _copySeq = 0;

  /// 剪贴板是全局平台服务：桌面右栏和推出来的整页编辑页可能同时挂着，
  /// 序号和写入链必须是全局的，否则「最后一次点击」会算错。串成一条链
  /// 保证先发起的写入先落地，最后那次点击的内容留在剪贴板上。
  static Future<void> _copyWrite = Future<void>.value();

  /// 有没有拿到过一次明确的 `flow_schema_resp`（null / 抛错都不算）。
  /// 没拿到且主机后来连上了，靠玉简变更事件补探一次。
  bool _capsResolved = false;
  bool _capsInFlight = false;

  /// 绑定模板声明的输入 / 角色名，给预设表单画输入框。按 scope+name+revision
  /// 取一次；取不到（离线 / 模板已删）就只显示绑定里已有的键，并允许稍后重试。
  String _flowSpecKey = '';
  String _flowSpecFailedKey = '';
  int _flowSpecGen = 0;
  DateTime? _flowSpecRetryAfter;
  List<String> _flowInputNames = const [];
  List<String> _flowRoles = const [];

  /// 已经从模板定义里确认过「节点实际用到的角色」。没确认前表单仍用已保存的
  /// 绑定键兜底；确认后空名单就不再画角色行。
  bool _flowRolesResolved = false;

  /// 最近一次成功画出来的模板。同一份「最新版」重新拉取时不要先把角色行清掉。
  String _flowSpecShownKey = '';

  /// 玉简页是否正在显示。桌面端切到工作流再回来时页面还在，要重新读定义。
  bool _flowSpecVisible = false;
  String _untitledLabel = '';

  /// 一次附件导入里给临时文件编号，避免同名互相覆盖。
  int _tempSeq = 0;

  /// 本地编辑版本号，防止旧的 `_load` / `_reloadSilent` 回包覆盖刚勾选或改过的状态。
  int _localEditSeq = 0;
  Timer? _textDebounce;
  StreamSubscription<void>? _sub;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialSlip ?? _service.peekById(widget.slipId);
    if (initial != null) {
      _applySlipFields(initial);
      _slip = initial;
      _contractOpen = initial.goal.trim().isNotEmpty ||
          initial.constraints.trim().isNotEmpty ||
          initial.doneWhen.trim().isNotEmpty;
      if (initial.parentId.isNotEmpty) {
        _parent = _service.peekById(initial.parentId);
      }
      _children = _service.peekChildrenOf(initial.id) ?? const [];
      _maybeFocusTitle();
      _maybeFocusChecklist();
    }
    unawaited(_load());
    unawaited(_loadAgents());
    unawaited(_loadFlowCaps());
    _sub = _service.changes.listen((_) {
      if (!_dirty) unawaited(_reloadSilent());
    });
  }

  void _applySlipFields(JadeSlip slip) {
    if (_title.text != slip.title) _title.text = slip.title;
    if (_goal.text != slip.goal) _goal.text = slip.goal;
    if (_constraints.text != slip.constraints) {
      _constraints.text = slip.constraints;
    }
    if (_doneWhen.text != slip.doneWhen) _doneWhen.text = slip.doneWhen;
    if (_body.text != slip.body) _body.text = slip.body;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _untitledLabel = AppLocalizations.of(context).jadeSlip_untitled;
    // IndexedStack 用 Visibility 关掉没选中的主菜单，TickerMode 跟着变。
    // 从工作流切回玉简时定义可能已经改过（节点刚启用了角色），要重读。
    final visible = TickerMode.valuesOf(context).enabled;
    final shownAgain = visible && !_flowSpecVisible;
    _flowSpecVisible = visible;
    if (shownAgain) _invalidateLatestFlowSpec();
  }

  /// 「取最新」的绑定不钉版本，库里的定义会变。钉住的那一版内容不变，不用重读。
  void _invalidateLatestFlowSpec() {
    final binding = _slip?.flowBinding;
    if (binding == null || binding.revision != null) return;
    _flowSpecKey = '';
    _flowSpecRetryAfter = null;
  }

  /// 磁盘上仍是空白草稿，且输入框也没填：离开时删除，等同后悔新建。
  bool _shouldDiscardBlankDraft(JadeSlip slip) {
    if (_untitledLabel.isEmpty) return false;
    if (!slip.isBlankDraft(untitledTitle: _untitledLabel)) return false;
    final title = _title.text.trim();
    if (title.isNotEmpty && title != _untitledLabel.trim()) return false;
    if (_goal.text.trim().isNotEmpty) return false;
    if (_constraints.text.trim().isNotEmpty) return false;
    if (_doneWhen.text.trim().isNotEmpty) return false;
    if (_body.text.trim().isNotEmpty) return false;
    return true;
  }

  Future<void> _discardBlankDraft(JadeSlip slip) async {
    _closed = true;
    _dirty = false;
    await _service.delete(slip.id);
    widget.onChanged?.call();
  }

  @override
  void dispose() {
    _textDebounce?.cancel();
    final slip = _slip;
    if (!_closed && slip != null) {
      // 走主机写，离线时会失败；这里已经无 UI 可提示，吞掉别变成未捕获异常。
      if (_shouldDiscardBlankDraft(slip)) {
        unawaited(_service.delete(slip.id).then((_) {
          widget.onChanged?.call();
        }).catchError((_) {}));
      } else if (_dirty) {
        final title = _title.text.trim();
        if (title.isNotEmpty) {
          final latest = _service.peekById(slip.id) ?? slip;
          unawaited(_service
              .update(latest.copyWith(
                title: title,
                goal: _goal.text,
                constraints: _constraints.text,
                doneWhen: _doneWhen.text,
                body: _body.text,
              ))
              .catchError((_) => latest));
        }
      }
    }
    _sub?.cancel();
    _title.dispose();
    _titleFocus.dispose();
    _goal.dispose();
    _constraints.dispose();
    _doneWhen.dispose();
    _body.dispose();
    _item.dispose();
    _itemFocus.dispose();
    _comment.dispose();
    super.dispose();
  }

  Future<void> _loadAgents() async {
    final agents = await LocalDatabaseService().getAllRemoteAgents();
    if (mounted) setState(() => _agents = agents);
  }

  /// 问一次主机能力。旧主机 `flow_schema_resp` 不带 `caps`，绑定工作流的玉简
  /// 要提醒「运行终态不会回写玉简」。整段是尽力而为：没配对、离线、超时都
  /// 不阻塞 build，也不弹错误。
  Future<void> _loadFlowCaps() async {
    if (_capsInFlight) return;
    _capsInFlight = true;
    final gen = ++_capsGen;
    try {
      final hub = HubFlow(sendTimeout: const Duration(seconds: 2));
      final host = await hub.activeHost();
      // 没登录主机时不下「旧主机」结论，也省掉一次必然超时的请求。
      if (host.isEmpty) return;
      final schema = await hub.schema(host);
      if (!mounted || gen != _capsGen) return;
      // 拿不到 schema（超时 / 离线）不等于旧主机：不下结论，下次再探。
      if (schema == null) return;
      _capsResolved = true;
      final old = !FlowHostCaps.of(schema, const []).canWriteBackToSlip;
      if (_flowHostOld != old) setState(() => _flowHostOld = old);
    } catch (_) {
      // 连不上就维持「没提示」；编辑本身不该因为能力探测失败。
    } finally {
      _capsInFlight = false;
    }
  }

  /// 切换执行者只改 `executorKind`：Agent 指派和模板绑定都留着，方便来回切。
  Future<void> _setExecutorKind(
    JadeSlip slip,
    JadeSlipExecutorKind kind,
  ) async {
    if (slip.executorKind == kind) return;
    final base = _service.peekById(slip.id) ?? slip;
    await _persist(base.copyWith(executorKind: kind));
  }

  Future<void> _pickFlowTemplate(JadeSlip slip) async {
    final base = _service.peekById(slip.id) ?? slip;
    final picked = await debugJadeSlipTemplatePicker(
      context,
      slip: base,
      current: base.flowBinding,
    );
    if (picked == null || !mounted) return;
    final current = _service.peekById(slip.id) ?? _slip ?? base;
    await _persist(current.copyWith(
      executorKind: JadeSlipExecutorKind.flow,
      flowBinding: picked,
    ));
    // 刚才可能连不上主机，选模板时顺手再探一次能力。
    unawaited(_loadFlowCaps());
  }

  /// 取绑定模板的输入 / 角色名。尽力而为，失败只是少画几个输入框，并留一个
  /// 退避窗口：主机连回来后（下一次玉简变更 / 重开编辑页）会再试，不会把
  /// 失败的 key 钉死。
  void _ensureFlowSpec(JadeSlipFlowBinding binding) {
    final key = '${binding.scope}|${binding.name}|${binding.revision}';
    if (binding.name.isEmpty || key == _flowSpecKey) return;
    final now = DateTime.now();
    // 退避只针对刚才失败的那个模板；换模板（或钉的版本变了）要立刻重取。
    if (_flowSpecRetryAfter != null &&
        key == _flowSpecFailedKey &&
        now.isBefore(_flowSpecRetryAfter!)) {
      return;
    }
    _flowSpecRetryAfter = null;
    final gen = ++_flowSpecGen;
    _flowSpecKey = key;
    // 换了另一份模板才清掉旧名字。同一份最新版重读时先留着，避免角色行闪一下。
    final switching = _flowSpecShownKey.isNotEmpty && _flowSpecShownKey != key;
    if (switching) {
      _flowInputNames = const [];
      _flowRoles = const [];
      _flowRolesResolved = false;
      _flowSpecShownKey = '';
    }
    unawaited(() async {
      try {
        final loader = debugJadeSlipFlowSpecLoader;
        final fetched = loader != null
            ? await loader(binding)
            : await _loadFlowSpecFromHost(binding);
        if (fetched == null || fetched.yaml.trim().isEmpty) {
          throw StateError('template not available');
        }
        final form = FlowRunFormData.parse(
          fetched.yaml,
          requiredRoles: fetched.requiredRoles,
        );
        final used = slipBindingRoles(
          fetched.yaml,
          requiredRoles: fetched.requiredRoles,
        );
        // 期间又换了模板：结果作废，由新那次请求负责。
        if (!mounted || gen != _flowSpecGen) return;
        setState(() {
          _flowSpecShownKey = key;
          _flowInputNames = [
            for (final spec in form.inputs)
              if (spec.name.trim().isNotEmpty) spec.name.trim(),
          ];
          // 群库流程由主机按群成员角色自动绑定，不需要在这里预设。
          // used 只含节点实际引用的角色；声明了但没人用的不画。
          _flowRolesResolved = true;
          _flowRoles = binding.scope.startsWith('group:')
              ? const []
              : [
                  for (final role in used)
                    if (role.trim().isNotEmpty) role.trim(),
                ];
        });
        _flowSpecRetryAfter = null;
      } catch (_) {
        // 离线 / 模板已删 / yaml 坏：维持只显示已有键，稍后重试。
        if (gen == _flowSpecGen) {
          _flowSpecKey = '';
          _flowSpecFailedKey = key;
          _flowSpecRetryAfter = DateTime.now().add(const Duration(seconds: 10));
        }
      }
    }());
  }

  Future<({int revision, String yaml, List<String>? requiredRoles})?>
      _loadFlowSpecFromHost(JadeSlipFlowBinding binding) async {
    final hub = HubFlow(sendTimeout: const Duration(seconds: 3));
    final host = await hub.activeHost();
    if (host.isEmpty) throw StateError('no active host');
    return hub.get(
      host,
      binding.name,
      scope: binding.scope,
      revision: binding.revision,
    );
  }

  /// 绑定里存的是 Hub id（老行要先从 `peeragent_` 剥出来）。选择器高亮用本机行 id。
  String? _localAgentId(String? stored) {
    final id = stored?.trim() ?? '';
    if (id.isEmpty) return null;
    for (final agent in _agents) {
      if (agent.id == id || hubAgentIdOf(agent) == id) return agent.id;
    }
    return id;
  }

  String _bindingAgentId(String pickedId) {
    final id = pickedId.trim();
    if (id.isEmpty || id == SheService.sheId) return id;
    for (final agent in _agents) {
      if (agent.id == id) return hubAgentIdOf(agent);
    }
    return id;
  }

  JadeSlipFlowAgentFace _flowRoleFace(String agentId) {
    if (agentId == SheService.sheId) {
      return JadeSlipFlowAgentFace(
        name: AppLocalizations.of(context).she_name,
        avatar: SheService.sheAvatar,
      );
    }
    for (final agent in _agents) {
      if (agent.id == agentId || hubAgentIdOf(agent) == agentId) {
        final name = agent.name.trim();
        return JadeSlipFlowAgentFace(
          name: name.isEmpty ? agentId : name,
          avatar: agent.avatar,
        );
      }
    }
    return JadeSlipFlowAgentFace(name: agentId);
  }

  Future<String?> _pickFlowRole(String role, String? current) async {
    final l10n = AppLocalizations.of(context);
    final picked = await showJadeSlipAgentPicker(
      context,
      agents: _agents,
      currentAgentId: _localAgentId(current),
      title: '${l10n.jadeSlip_flowRole} · $role',
    );
    if (picked == null) return null;
    return _bindingAgentId(picked.id);
  }

  Future<void> _persistFlowBinding(
    JadeSlip slip,
    JadeSlipFlowBinding binding,
  ) async {
    // 表单每次给的是完整绑定，基准取最新快照，避免连打时旧快照盖掉清单改动。
    final base = _service.peekById(slip.id) ?? _slip ?? slip;
    await _persist(base.copyWith(flowBinding: binding));
  }

  Future<void> _openFlowRun(JadeSlip slip, JadeSlipFlowRun run) async {
    var host = run.hostId;
    if (host.isEmpty) {
      try {
        host = await HubFlow().activeHost();
      } catch (_) {
        host = '';
      }
    }
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => FlowRunScreen(
        peerId: host,
        runId: run.runId,
        title: slip.title,
        sourceSlipId: slip.id,
        sourceSlipTitle: slip.title,
        // 本来就在编辑页：头部「回到玉简」直接退掉运行页即可。
        onOpenSlip: () {
          if (context.mounted) Navigator.of(context).pop();
        },
      ),
    ));
  }

  /// 人工复制玉简信息。贴给 Agent 排查报错、贴给 Agent 按清单执行，共用
  /// 同一份自包含快照。
  ///
  /// 刻意不在这里写盘、读主机运行详情：编辑页本来就有 500ms 防抖保存，
  /// 而离线 / 半开连接时这些 IO 会等几十秒，复制不该被拖死。输入框里还没
  /// 落盘的内容直接叠进快照，文本头部固定说明「这是屏幕快照」。
  Future<void> _copySlipInfo(JadeSlip slip, String mode) async {
    final seq = ++_copySeq;
    final onScreen = slip.copyWith(
      title: _title.text,
      goal: _goal.text,
      constraints: _constraints.text,
      doneWhen: _doneWhen.text,
      body: _body.text,
    );
    try {
      final String text;
      if (mode == 'json') {
        text = buildJadeSlipCopyJson(onScreen);
      } else {
        final uris = await _resolveCopyUris(onScreen, seq);
        // 期间用户又选了另一个菜单项：旧的这次别再写剪贴板。
        if (seq != _copySeq) return;
        text = buildJadeSlipCopyText(
          onScreen,
          recordUri: uris.recordUri,
          attachmentUris: uris.attachmentUris,
        );
      }
      if (seq != _copySeq) return;
      // 剪贴板是全局平台服务：用户点完就切到另一条玉简，这次复制也要写完。
      // 只有提示条依赖 context，所以 mounted 只守 SnackBar。
      final write = _copyWrite.then((_) async {
        if (seq != _copySeq) return;
        await Clipboard.setData(ClipboardData(text: text));
      });
      // 链本身永远成功收尾：一次卡住的平台调用不能把后续复制全堵死，
      // 也不会把上一次的异常带给下一次。
      _copyWrite = write.catchError((Object _) {});
      await write;
      if (seq != _copySeq || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).jadeSlip_copied)),
      );
    } catch (e) {
      if (seq != _copySeq || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).jadeSlip_copyFailed('$e')),
        ),
      );
    }
  }

  /// 记录地址 + 附件地址一次解析读写面；取不到就留空，不拖住复制。
  /// 这里只有本机 IO（钥匙串 / 数据库 / scopeStore），不设超时：冷启动慢
  /// 一点就超时会把 v3 地址统统降级成主机不认的 v2 形式，比多等一会儿糟。
  Future<({String recordUri, Map<String, String> attachmentUris})>
      _resolveCopyUris(JadeSlip slip, int seq) async {
    if (seq != _copySeq) {
      return (recordUri: '', attachmentUris: const <String, String>{});
    }
    try {
      final resolved = await _service.copyUris(slip);
      return (
        recordUri: resolved.recordUri,
        attachmentUris: resolved.attachmentUris,
      );
    } catch (_) {
      // 地址拼不出来（离线 / 没配对）不影响复制。
      return (recordUri: '', attachmentUris: const <String, String>{});
    }
  }

  /// 「执行者」切换。塞进原有 pill 的同一个 [Wrap]：纯 Agent 玉简的纵向布局
  /// 一寸不移（清单行、备注输入框的位置都不动），只有右边多出两个 chip。
  Widget _executorSwitch(BuildContext context, JadeSlip slip) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    Widget chip({
      required String key,
      required String label,
      required IconData icon,
      required JadeSlipExecutorKind kind,
    }) =>
        ChoiceChip(
          key: ValueKey(key),
          avatar: Icon(icon, size: 16),
          label: Text(label),
          selected: slip.executorKind == kind,
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onSelected: (_) => unawaited(_setExecutorKind(slip, kind)),
        );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          l10n.jadeSlip_executorKind,
          style: theme.textTheme.labelMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 6),
        chip(
          key: 'slip-executor-agent',
          label: l10n.jadeSlip_executorAgent,
          icon: Icons.smart_toy_outlined,
          kind: JadeSlipExecutorKind.agent,
        ),
        const SizedBox(width: 6),
        chip(
          key: 'slip-executor-flow',
          label: l10n.jadeSlip_executorFlow,
          icon: Icons.account_tree_outlined,
          kind: JadeSlipExecutorKind.flow,
        ),
      ],
    );
  }

  /// 工作流模式才展开的模板区：模板、预设输入、最近运行、旧主机提示。
  List<Widget> _flowEditorSection(BuildContext context, JadeSlip slip) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final binding = slip.flowBinding;
    if (binding != null) _ensureFlowSpec(binding);
    final latest = slip.latestFlowRun;
    final caption = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    if (slip.executorKind != JadeSlipExecutorKind.flow) return const [];

    return [
      const SizedBox(height: 10),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(Icons.account_tree_outlined,
                    size: 16, color: scheme.onSurfaceVariant),
                Text(
                  binding == null || binding.name.isEmpty
                      ? l10n.jadeSlip_flowNone
                      : binding.name,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (binding != null && binding.scope.isNotEmpty)
                  Text(binding.scope, style: caption),
                if (binding != null)
                  Text(
                    binding.revision == null
                        ? l10n.jadeSlip_flowRevisionLatest
                        : l10n.jadeSlip_flowVersion(binding.revision!),
                    style: caption,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('slip-flow-pick'),
                  onPressed: () => unawaited(_pickFlowTemplate(slip)),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.tune_outlined, size: 18),
                  label: Text(l10n.jadeSlip_flowPick),
                ),
                if (latest != null)
                  TextButton.icon(
                    key: const ValueKey('slip-flow-view-run'),
                    onPressed: () => unawaited(_openFlowRun(slip, latest)),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: Text(l10n.jadeSlip_flowViewRun),
                  ),
              ],
            ),
            if (latest != null) ...[
              const SizedBox(height: 6),
              Text(l10n.jadeSlip_flowRunStatus(latest.status), style: caption),
            ],
            if (binding != null) ...[
              const SizedBox(height: 12),
              JadeSlipFlowBindingForm(
                binding: binding,
                inputNames: _flowInputNames,
                roles: _flowRoles,
                rolesResolved: _flowRolesResolved,
                agentFace: _flowRoleFace,
                onPickRole: _pickFlowRole,
                onChanged: (updated) =>
                    unawaited(_persistFlowBinding(slip, updated)),
              ),
            ],
          ],
        ),
      ),
      if (_flowHostOld) ...[
        const SizedBox(height: 6),
        Text(
          l10n.jadeSlip_flowOldHost,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    ];
  }

  Future<void> _load() async {
    final editSeq = _localEditSeq;
    JadeSlip? slip;
    try {
      slip = await _service.getById(widget.slipId);
    } on HostOfflineException catch (e) {
      // 主机连不上：保留已在屏幕上的那份，只提示。
      _showError(e);
      return;
    }
    if (!mounted || editSeq != _localEditSeq) return;
    if (slip == null) {
      widget.onDeleted?.call(widget.slipId);
      if (!widget.embedded) Navigator.pop(context);
      return;
    }
    final loaded = slip;
    final current = _slip;
    if (current != null && current.updatedAt > loaded.updatedAt) {
      return;
    }
    setState(() {
      if (!_dirty) {
        _applySlipFields(loaded);
        _dirty = false;
      }
      _slip = loaded;
      _contractOpen = _contractOpen ||
          loaded.goal.trim().isNotEmpty ||
          loaded.constraints.trim().isNotEmpty ||
          loaded.doneWhen.trim().isNotEmpty;
    });
    _maybeFocusTitle();
    _maybeFocusChecklist();
    unawaited(_loadFamily(loaded));
  }

  Future<void> _loadFamily(JadeSlip slip) async {
    JadeSlip? parent;
    var children = const <JadeSlip>[];
    try {
      parent = slip.parentId.isEmpty
          ? null
          : (_service.peekById(slip.parentId) ??
              await _service.getById(slip.parentId));
      children = await _service.childrenOf(slip.id);
    } on HostOfflineException {
      // 父简/子简都要额外读一次主机；读不到就先只显示这一条。
      return;
    }
    if (!mounted || _slip?.id != slip.id) return;
    setState(() {
      _parent = parent;
      _children = children;
    });
  }

  @override
  void didUpdateWidget(JadeSlipEditorScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusTitle && !oldWidget.focusTitle) {
      _didFocusTitle = false;
    }
    if (widget.focusChecklist && !oldWidget.focusChecklist) {
      _didFocusChecklist = false;
    }
    _maybeFocusTitle();
    _maybeFocusChecklist();
  }

  void _maybeFocusTitle() {
    if (_didFocusTitle || !widget.focusTitle || _slip == null) return;
    _didFocusTitle = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _titleFocus.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_titleFocus.hasFocus) return;
        final text = _title.text;
        _title.selection = TextSelection(
          baseOffset: 0,
          extentOffset: text.length,
        );
      });
    });
  }

  void _maybeFocusChecklist() {
    if (_didFocusChecklist || !widget.focusChecklist) return;
    _didFocusChecklist = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _itemFocus.requestFocus();
    });
  }

  void _onTextChanged() {
    setState(() => _dirty = true);
    _textDebounce?.cancel();
    _textDebounce = Timer(const Duration(milliseconds: 500), () {
      unawaited(_flush(notifyIfEmpty: false));
    });
  }

  Future<void> _reloadSilent() async {
    final editSeq = _localEditSeq;
    final slip = _service.peekById(widget.slipId) ??
        await _service.getById(widget.slipId);
    if (!mounted || slip == null || _dirty || editSeq != _localEditSeq) return;
    final current = _slip;
    if (current != null && current.updatedAt > slip.updatedAt) return;
    _applySlipFields(slip);
    setState(() => _slip = slip);
    // 打开编辑页时主机离线、能力探测没拿到结果：玉简有变更说明主机已经
    // 连回来了，补探一次（_loadFlowCaps 自带在途去重）。
    if (!_capsResolved) unawaited(_loadFlowCaps());
  }

  /// 主机连不上时给专用文案：权威在主机，写不进去就是没保存。
  ///
  /// 其余错误保持原来的「保存失败（原因）」。
  String _errorText(Object e) {
    final l10n = AppLocalizations.of(context);
    if (e is HostOfflineException) return l10n.pouch_hostOffline;
    if (e is StoreException &&
        (e.code == StoreError.masterOffline ||
            e.code == StoreError.notPaired)) {
      return l10n.pouch_hostOffline;
    }
    return l10n.jadeSlip_saveFailed('$e');
  }

  void _showError(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(_errorText(e))));
  }

  /// 兜住没有 try/catch 的编辑动作，并把写回后的结果带出来。
  ///
  /// 这些动作以前只在本地写盘，失败面很小；现在每次写都要经主机，离线时必须
  /// 有提示，不能变成未捕获的异步错误。
  Future<T?> _guardValue<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (e) {
      _showError(e);
      return null;
    }
  }

  Future<bool> _persist(JadeSlip next) async {
    _localEditSeq++;
    setState(() => _saving = true);
    try {
      final saved = await _service.update(next);
      if (!mounted) return false;
      setState(() {
        _slip = saved;
        _dirty = false;
        _saving = false;
      });
      widget.onChanged?.call();
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() => _saving = false);
      _showError(e);
      return false;
    }
  }

  Future<bool> _flush({bool notifyIfEmpty = true}) async {
    _textDebounce?.cancel();
    final slip = _slip;
    if (slip == null) return true;
    final title = _title.text.trim();
    if (title.isEmpty) {
      if (notifyIfEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content:
                  Text(AppLocalizations.of(context).jadeSlip_titleRequired)),
        );
      }
      return false;
    }
    if (!_dirty &&
        title == slip.title &&
        _goal.text == slip.goal &&
        _constraints.text == slip.constraints &&
        _doneWhen.text == slip.doneWhen &&
        _body.text == slip.body) {
      return true;
    }
    // 始终基于最新 `_slip`（可能刚勾选了清单项）合并输入框文本，防止旧快照冲掉勾选结果。
    final base = _service.peekById(slip.id) ?? _slip ?? slip;
    return _persist(base.copyWith(
      title: title,
      goal: _goal.text,
      constraints: _constraints.text,
      doneWhen: _doneWhen.text,
      body: _body.text,
    ));
  }

  Future<void> _addItem() async {
    final text = _item.text.trim();
    if (text.isEmpty || _slip == null) return;
    _localEditSeq++;
    _item.clear();
    await _flush();
    final updated = await _guardValue(
      () => _service.addItem(id: widget.slipId, text: text),
    );
    if (updated != null && mounted) {
      setState(() => _slip = updated);
    }
    widget.onChanged?.call();
    if (!mounted) return;
    // 列表插入新行、父页面随后刷新都会重建子树。拉住焦点，才能连续添加。
    _holdAddItemFocus();
  }

  void _holdAddItemFocus() {
    final until = DateTime.now().add(const Duration(milliseconds: 600));
    void pump() {
      if (!mounted || DateTime.now().isAfter(until)) return;
      if (_itemFocus.canRequestFocus && !_itemFocus.hasFocus) {
        _itemFocus.requestFocus();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) => pump());
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => pump());
  }

  Future<void> _addComment() async {
    final text = _comment.text.trim();
    if (text.isEmpty || _slip == null) return;
    _localEditSeq++;
    final l10n = AppLocalizations.of(context);
    _comment.clear();
    await _flush();
    final updated = await _guardValue(
      () => _service.addComment(
        id: widget.slipId,
        text: text,
        authorId: LocalUserIdentity.id,
        authorName: l10n.jadeSlip_commentMine,
      ),
    );
    if (updated != null && mounted) {
      setState(() => _slip = updated);
    }
    widget.onChanged?.call();
  }

  Future<void> _removeComment(String commentId) async {
    final slip = _slip;
    if (slip == null) return;
    _localEditSeq++;
    await _flush();
    final updated = await _guardValue(
      () => _service.removeComment(id: widget.slipId, commentId: commentId),
    );
    if (updated == null || !mounted) return;
    // 写成了才改本地视图，否则会留下一条其实还在主机上的评论。
    setState(() => _slip = updated);
    widget.onChanged?.call();
  }

  Future<void> _renameItem(String itemId, String text) async {
    if (_slip == null) return;
    _localEditSeq++;
    await _flush();
    final latest = _slip;
    if (latest == null) return;
    setState(() {
      _slip = latest.copyWith(
        items: [
          for (final item in latest.items)
            if (item.id == itemId) item.copyWith(text: text) else item,
        ],
      );
    });
    final updated = await _guardValue(
      () => _service.updateItemText(
          id: widget.slipId, itemId: itemId, text: text),
    );
    if (updated != null && mounted) setState(() => _slip = updated);
    widget.onChanged?.call();
  }

  Future<void> _removeItem(String itemId) async {
    if (_slip == null) return;
    _localEditSeq++;
    await _flush();
    final latest = _slip;
    if (latest == null) return;
    setState(() {
      _slip = latest.copyWith(
        items: [
          for (final item in latest.items)
            if (item.id != itemId) item
        ],
      );
    });
    final updated = await _guardValue(
      () => _service.removeItem(id: widget.slipId, itemId: itemId),
    );
    if (updated != null && mounted) setState(() => _slip = updated);
    widget.onChanged?.call();
  }

  /// 打开附件：地址由服务按当前权威（v3 scope / 过渡期 v2）算，
  /// 不在模型上拼（模型不知道袋子 id，拼不出三段式地址）。
  Future<void> _openAttachment(
    JadeSlip slip,
    JadeSlipAttachment attachment,
  ) async {
    final uri = await _guardValue(
      () => _service.attachmentUri(slip, attachment),
    );
    if (uri == null || !mounted) return;
    await StoreOpenService.instance.openStoreUri(context, uri);
  }

  Future<void> _removeAttachment(String attachmentId) async {
    if (_slip == null) return;
    _localEditSeq++;
    await _flush();
    final latest = _slip;
    if (latest == null) return;
    setState(() {
      _slip = latest.copyWith(
        attachments: [
          for (final a in latest.attachments)
            if (a.id != attachmentId) a,
        ],
      );
    });
    final updated = await _guardValue(
      () => _service.removeAttachment(
          id: widget.slipId, attachmentId: attachmentId),
    );
    if (updated != null && mounted) setState(() => _slip = updated);
    widget.onChanged?.call();
  }

  Future<void> _addLocalAttachments() async {
    final picked = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (picked == null || picked.files.isEmpty || !mounted) return;
    await _flush();
    setState(() => _saving = true);
    try {
      JadeSlip? updated;
      for (final item in picked.files) {
        final localPath = item.path;
        if (localPath == null) continue;
        final file = File(localPath);
        if (!await file.exists()) continue;
        updated = await _service.addAttachment(
          id: widget.slipId,
          file: file,
          displayName: p.basename(localPath),
        );
      }
      if (updated != null && mounted) {
        setState(() => _slip = updated);
      }
      widget.onChanged?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).jadeSlip_attachmentFailed('$e'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addStoreAttachments() async {
    final refs = await Navigator.of(context).push<List<StoreAttachmentRef>>(
      MaterialPageRoute(
        builder: (_) => const StorageFilePickerScreen(maxSelection: 20),
      ),
    );
    if (refs == null || refs.isEmpty || !mounted) return;
    await _flush();
    setState(() => _saving = true);
    Directory? tmp;
    try {
      // 被选中的文件在储物袋里，客户端本机没有；按 URI 取内容落到临时文件，
      // 再由助手写进主机。`resolveLocalFile()` 只认本地 device 布局，客户端
      // 上永远返回 null（选了文件却什么都没附上）。
      JadeSlip? updated;
      for (final ref in refs) {
        final dir =
            tmp ??= await Directory.systemTemp.createTemp('shepaw_slip_att');
        final dest = File(p.join(dir.path, _tempName(ref)));
        await StoreUriReader.instance.copyTo(ref.storeUri, dest);
        updated = await _service.addAttachment(
          id: widget.slipId,
          file: dest,
          displayName: ref.displayName,
        );
      }
      if (updated != null && mounted) {
        setState(() => _slip = updated);
      }
      widget.onChanged?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).jadeSlip_attachmentFailed('$e'),
          ),
        ),
      );
    } finally {
      if (tmp != null) {
        unawaited(tmp.delete(recursive: true).catchError((_) => tmp!));
      }
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 临时文件名：同名文件互相覆盖，加序号区分。
  String _tempName(StoreAttachmentRef ref) {
    final base = _safeName(ref.displayName);
    final n = _tempSeq++;
    return n == 0 ? base : '$n-$base';
  }

  static String _safeName(String name) {
    final base = p.basename(name.trim());
    final cleaned = base.replaceAll(RegExp(r'[\\/:\0]+'), '_');
    return cleaned.isEmpty ? 'file' : cleaned;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final slip = _slip;
    if (slip == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isFlow = slip.executorKind == JadeSlipExecutorKind.flow;

    final body = Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (_saving)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else if (!_dirty)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text(
                        l10n.common_savedStatus,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  // 四个入口挤不进窄屏（手机 / 桌面窄右栏）时折到第二行，
                  // 别让 Row 直接溢出。宽屏仍是一行、右对齐，视觉不变。
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        FilledButton.icon(
                          onPressed: () => unawaited(_handOff(slip)),
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.play_arrow_rounded, size: 20),
                          label: Text(l10n.jadeSlip_run),
                        ),
                        // 清单早已收完又跑了一次工作流：没有待验收项，但运行结果
                        // 仍要人确认（acceptWhole 会放开状态锁）。还有未完成清单项
                        // 时不显示，避免按「全部验收」却只悄悄把状态锁清掉。
                        if (slip.submittedCount > 0 ||
                            (slip.flowStatus == 'needs_review' &&
                                !slip.hasOpenItems))
                          FilledButton.icon(
                            onPressed: () => unawaited(_acceptAll()),
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              backgroundColor: scheme.primary,
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.check_circle_outline,
                                size: 20),
                            label: Text(
                                '${l10n.jadeSlip_acceptItem} ${slip.submittedCount}'),
                          ),
                        // 人工复制：贴给 Agent 排查报错、或让它按清单执行，都要能
                        // 拿到玉简全文。桌面右栏的编辑页是 embedded，没有 AppBar，
                        // 所以入口必须放在 body 里，两种布局都看得见。
                        PopupMenuButton<String>(
                          key: const ValueKey('jade-slip-copy-menu'),
                          padding: EdgeInsets.zero,
                          tooltip: l10n.jadeSlip_copyInfo,
                          icon: Icon(Icons.copy_all,
                              size: 20, color: scheme.onSurfaceVariant),
                          onSelected: (value) =>
                              unawaited(_copySlipInfo(slip, value)),
                          itemBuilder: (_) => <PopupMenuEntry<String>>[
                            PopupMenuItem<String>(
                              value: 'info',
                              child: Text(l10n.jadeSlip_copyFullInfo),
                            ),
                            PopupMenuItem<String>(
                              value: 'json',
                              child: Text(l10n.jadeSlip_copyRawJson),
                            ),
                          ],
                        ),
                        IconButton(
                          tooltip: l10n.common_delete,
                          icon: Icon(Icons.delete_outline,
                              color: scheme.onSurfaceVariant),
                          onPressed: () => unawaited(_confirmDelete(slip)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _title,
                focusNode: _titleFocus,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
                decoration: InputDecoration(
                  hintText: l10n.jadeSlip_titleHint,
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
                onChanged: (_) => _onTextChanged(),
              ),
              if (slip.createdAt > 0 || slip.updatedAt > 0) ...[
                const SizedBox(height: 4),
                Text(
                  [
                    if (slip.createdAt > 0)
                      l10n.jadeSlip_createdAt(_fmtDateTime(slip.createdAt)),
                    if (slip.updatedAt > 0)
                      l10n.jadeSlip_updatedAt(_fmtDateTime(slip.updatedAt)),
                  ].join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _PriorityPill(
                    value: slip.priority,
                    label: _priorityLabel(l10n, slip.priority),
                    onChanged: (v) =>
                        unawaited(_persist(slip.copyWith(priority: v))),
                    labelOf: (p) => _priorityLabel(l10n, p),
                  ),
                  _MetaPill(
                    icon: Icons.event_outlined,
                    label: slip.dueAtMs == null
                        ? l10n.jadeSlip_dueNone
                        : _fmtDay(slip.dueAtMs!),
                    active: slip.dueAtMs != null,
                    onTap: () => unawaited(_pickDue(slip)),
                    onClear: slip.dueAtMs == null
                        ? null
                        : () =>
                            unawaited(_persist(slip.copyWith(clearDue: true))),
                  ),
                  if (!isFlow)
                    _AssigneePill(
                      label: slip.assigneeAgentName.isEmpty
                          ? l10n.jadeSlip_assigneeNone
                          : slip.assigneeAgentName,
                      active: slip.assigneeAgentName.isNotEmpty,
                      agents: _agents,
                      currentAgentId: slip.assigneeAgentId,
                      onSelected: (id, name) {
                        // 选人弹层开着的时候，防抖写 / 清单操作可能已经把玉简
                        // 往前推了一版。别拿 build 时那份旧快照整份写回，
                        // 否则刚保存的正文会被这一下覆盖掉。
                        final base = _service.peekById(slip.id) ?? slip;
                        unawaited(_persist(base.copyWith(
                          assigneeAgentId: id,
                          assigneeAgentName: name,
                        )));
                      },
                    ),
                  _executorSwitch(context, slip),
                ],
              ),
              ..._flowEditorSection(context, slip),
              const SizedBox(height: 28),
              _SectionLabel(
                label: l10n.jadeSlip_checklist,
                trailing: slip.itemCount == 0
                    ? null
                    : l10n.jadeSlip_progress(slip.doneCount, slip.itemCount),
              ),
              const SizedBox(height: 6),
              for (final item in slip.items)
                _ChecklistRow(
                  key: ValueKey(item.id),
                  item: item,
                  onChanged: item.state == JadeSlipItemState.submitted ||
                          item.state == JadeSlipItemState.accepted
                      ? null
                      : (v) => unawaited(_toggleItem(slip, item, v ?? false)),
                  onDelete: () => unawaited(_removeItem(item.id)),
                  onRename: (text) => unawaited(_renameItem(item.id, text)),
                  onHandOff: () => unawaited(_handOffItem(slip, item)),
                  onAssign: () => unawaited(_assignItem(item)),
                  onUnassign: item.assigneeAgentId.isEmpty
                      ? null
                      : () => unawaited(_assignItem(item, clear: true)),
                  onAccept: item.state == JadeSlipItemState.submitted
                      ? () => unawaited(_acceptItem(slip, item))
                      : null,
                  onEvidence: () => unawaited(_addEvidence(item)),
                  onReturn: item.state == JadeSlipItemState.submitted
                      ? () => unawaited(_returnItem(item))
                      : null,
                  onSplit: () => unawaited(_splitItem(item)),
                  onGap: (gap) => unawaited(_splitGap(item, gap)),
                  onSplitChild: (childId) => _openSlip(childId),
                  onEditComplete: () {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _itemFocus.requestFocus();
                    });
                  },
                ),
              _AddItemRow(
                key: const ValueKey('jade-slip-add-item-row'),
                controller: _item,
                focusNode: _itemFocus,
                fieldKey: jadeSlipAddItemFieldKey,
                hint: l10n.jadeSlip_itemHint,
                onSubmit: () => unawaited(_addItem()),
              ),
              if (_parent != null || _children.isNotEmpty) ...[
                const SizedBox(height: 16),
                if (_parent != null)
                  _FamilyLink(
                    label: l10n.jadeSlip_parent,
                    title: _parent!.title,
                    onTap: () => _openSlip(_parent!.id),
                  ),
                for (final child in _children)
                  _FamilyLink(
                    label: l10n.jadeSlip_child,
                    title: child.title,
                    onTap: () => _openSlip(child.id),
                  ),
              ],
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerLeft,
                child: Tooltip(
                  message: l10n.jadeSlip_contractHint,
                  child: TextButton.icon(
                    onPressed: () =>
                        setState(() => _contractOpen = !_contractOpen),
                    icon: Icon(
                      _contractOpen ? Icons.expand_less : Icons.expand_more,
                      size: 18,
                    ),
                    label: Text(l10n.jadeSlip_contract),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: scheme.onSurfaceVariant,
                      padding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ),
              if (_contractOpen) ...[
                const SizedBox(height: 8),
                _ContractField(
                  controller: _goal,
                  hint: l10n.jadeSlip_goalHint,
                  label: l10n.jadeSlip_goal,
                  onChanged: _onTextChanged,
                ),
                const SizedBox(height: 12),
                _ContractField(
                  controller: _constraints,
                  hint: l10n.jadeSlip_constraintsHint,
                  label: l10n.jadeSlip_constraints,
                  onChanged: _onTextChanged,
                ),
                const SizedBox(height: 12),
                _ContractField(
                  controller: _doneWhen,
                  hint: l10n.jadeSlip_doneWhenHint,
                  label: l10n.jadeSlip_doneWhen,
                  onChanged: _onTextChanged,
                ),
              ],
              const SizedBox(height: 28),
              _SectionLabel(label: l10n.jadeSlip_notes),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: 120,
                  maxHeight: MediaQuery.sizeOf(context).height * 0.85,
                ),
                child: TextField(
                  controller: _body,
                  minLines: 3,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                  textAlignVertical: TextAlignVertical.top,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
                  decoration: InputDecoration(
                    hintText: l10n.jadeSlip_notesHint,
                    filled: true,
                    fillColor: scheme.surfaceContainerHighest,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                          color: scheme.primary.withValues(alpha: 0.4)),
                    ),
                    contentPadding: const EdgeInsets.all(14),
                  ),
                  onChanged: (_) => _onTextChanged(),
                ),
              ),
              const SizedBox(height: 28),
              _SectionLabel(
                label: l10n.jadeSlip_attachments,
                trailing: slip.attachments.isEmpty
                    ? null
                    : l10n.jadeSlip_attachmentCount(slip.attachments.length),
              ),
              const SizedBox(height: 6),
              for (final att in slip.attachments)
                _AttachmentRow(
                  attachment: att,
                  onOpen: () => unawaited(_openAttachment(slip, att)),
                  onDelete: () => unawaited(_removeAttachment(att.id)),
                ),
              _AddAttachmentRow(
                hint: l10n.jadeSlip_addAttachment,
                localLabel: l10n.jadeSlip_attachLocal,
                storeLabel: l10n.jadeSlip_attachStore,
                enabled: !_saving,
                onLocal: () => unawaited(_addLocalAttachments()),
                onStore: () => unawaited(_addStoreAttachments()),
              ),
              if (slip.sourceInstructionId.isNotEmpty ||
                  slip.sourceChannelId.isNotEmpty) ...[
                const SizedBox(height: 16),
                if (slip.sourceInstructionId.isNotEmpty)
                  Text(
                    l10n.jadeSlip_sourceInstruction(slip.sourceInstructionId),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                if (slip.sourceChannelId.isNotEmpty)
                  GestureDetector(
                    onTap: () => ChatNavigationService.instance.openChannel(
                      channelId: slip.sourceChannelId,
                      agentId: slip.assigneeAgentId,
                      agentName: slip.assigneeAgentName,
                    ),
                    child: Text(
                      l10n.jadeSlip_sourceSession,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.primary,
                      ),
                    ),
                  ),
              ],
              if (slip.currentConclusion != null) ...[
                const SizedBox(height: 20),
                _ConclusionCard(conclusion: slip.currentConclusion!),
              ],
              if (slip.decisions.isNotEmpty) ...[
                const SizedBox(height: 20),
                _SectionLabel(
                  label: '决定',
                  trailing: 'v${slip.contractVersion}',
                ),
                const SizedBox(height: 6),
                for (final decision in slip.decisions)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.gavel_outlined,
                            size: 16, color: scheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                decision.text,
                                style: theme.textTheme.bodySmall,
                              ),
                              if (decision.decidedBy.isNotEmpty ||
                                  decision.decidedAt > 0)
                                Text(
                                  '${decision.decidedBy} · ${_fmtStamp(decision.decidedAt)}'
                                  '${decision.itemIds.isEmpty ? '' : ' · ${decision.itemIds.length} 项'}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              if (slip.events.isNotEmpty) ...[
                const SizedBox(height: 28),
                _SectionLabel(
                  label: l10n.jadeSlip_activity,
                  trailing: '${slip.events.length}',
                ),
                const SizedBox(height: 6),
                for (final group in _groupEvents(slip.events))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text(
                      '${_fmtStamp(group.event.createdAt)} '
                      '${group.event.displayName.isEmpty ? '' : '${group.event.displayName} · '}'
                      '${group.label}${group.count > 1 ? ' ×${group.count}' : ''}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 28),
              _SectionLabel(
                label: l10n.jadeSlip_comments,
                trailing: slip.comments.isEmpty
                    ? null
                    : '${slip.comments.where((c) => c.supersedes.isEmpty).length}'
                        '${slip.comments.any((c) => c.supersedes.isNotEmpty) ? ' / ${slip.comments.length}' : ''}',
              ),
              const SizedBox(height: 6),
              if (slip.comments.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    l10n.jadeSlip_commentEmpty,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                for (final comment in slip.comments)
                  if (comment.supersedes.isEmpty)
                    _CommentRow(
                      comment: comment,
                      itemLabel: _commentItemLabel(slip, comment),
                      onDelete: comment.authorId == LocalUserIdentity.id
                          ? () => unawaited(_removeComment(comment.id))
                          : null,
                    ),
              _AddItemRow(
                controller: _comment,
                focusNode: null,
                hint: l10n.jadeSlip_commentHint,
                onSubmit: () => unawaited(_addComment()),
              ),
            ],
          ),
        ),
      ],
    );

    if (widget.embedded) return body;

    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        // 删除已经落盘。这里再 flush 会把刚删的记录写回去。
        if (_closed) {
          setState(() => _allowPop = true);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) Navigator.of(context).pop();
          });
          return;
        }
        final slip = _slip;
        if (slip != null && _shouldDiscardBlankDraft(slip)) {
          await _discardBlankDraft(slip);
          if (!context.mounted) return;
          setState(() => _allowPop = true);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) Navigator.of(context).pop();
          });
          return;
        }
        final saved = await _flush(notifyIfEmpty: false);
        if (!context.mounted) return;
        if (!saved) {
          final discard = await confirmDiscardChanges(context);
          if (!discard || !context.mounted) return;
          _closed = true;
          _dirty = false;
        }
        setState(() => _allowPop = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) Navigator.of(context).pop();
        });
      },
      child: Scaffold(
        appBar: AppBar(
          // 标题栏跟随玉简标题实时变化。用 ValueListenableBuilder 只重建
          // title 一个节点，不整页 setState——页面里有 ListView 和多个
          // Dismissible，整页重建代价明显。
          title: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _title,
            builder: (context, value, _) {
              final title = value.text.trim();
              return Text(
                title.isEmpty ? l10n.jadeSlip_untitled : title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              );
            },
          ),
        ),
        body: body,
      ),
    );
  }

  Future<void> _confirmDelete(JadeSlip slip) async {
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.jadeSlip_deleteTitle),
        content: Text(l10n.jadeSlip_deleteBody(slip.title)),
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
    if (ok != true) return;
    _textDebounce?.cancel();
    _closed = true;
    _dirty = false;
    await _service.delete(slip.id);
    widget.onDeleted?.call(slip.id);
    widget.onChanged?.call();
    if (mounted && !widget.embedded) Navigator.pop(context);
  }

  /// 顶栏「交给 Agent」：只把**待办项**交给 Agent，先确认目标与会话。
  Future<void> _handOff(JadeSlip slip) => _dispatch(slip);

  /// 清单项右侧菜单「交给 Agent」：只派发这一项。
  Future<void> _handOffItem(JadeSlip slip, JadeSlipItem item) =>
      _dispatch(slip, focusItem: item);

  /// 整简一次验收所有已提交项，不逐项唤醒 Agent。
  Future<void> _acceptAll() async {
    if (!await _flush()) return;
    final updated = await _guardValue(
      () => _service.acceptWhole(
        id: widget.slipId,
        actorId: LocalUserIdentity.id,
        actorName: LocalUserIdentity.displayName,
      ),
    );
    if (updated == null || !mounted) return;
    setState(() => _slip = updated);
    widget.onChanged?.call();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).jadeSlip_acceptItem)),
    );
  }

  Future<void> _toggleItem(JadeSlip slip, JadeSlipItem item, bool done) async {
    _localEditSeq++;
    await _flush();
    final prev = _slip ?? slip;
    final now = DateTime.now().millisecondsSinceEpoch;
    setState(() {
      _slip = prev.copyWith(
        items: [
          for (final e in prev.items)
            if (e.id == item.id)
              e.copyWith(
                state:
                    done ? JadeSlipItemState.submitted : JadeSlipItemState.open,
                blockedReason: '',
                actorId: LocalUserIdentity.id,
                actorName: LocalUserIdentity.displayName,
                updatedAt: now,
              )
            else
              e,
        ],
      ).withDerivedStatus();
    });
    final updated = await _guardValue(
      () => _service.setItemDone(
        id: slip.id,
        itemId: item.id,
        done: done,
        actorId: LocalUserIdentity.id,
        actorName: LocalUserIdentity.displayName,
      ),
    );
    if (!mounted) return;
    if (updated == null) {
      setState(() => _slip = prev);
      return;
    }
    setState(() => _slip = updated);
    widget.onChanged?.call();
  }

  Future<void> _acceptItem(JadeSlip slip, JadeSlipItem item) async {
    _localEditSeq++;
    await _flush();
    final prev = _slip ?? slip;
    final now = DateTime.now().millisecondsSinceEpoch;
    setState(() {
      _slip = prev.copyWith(
        items: [
          for (final e in prev.items)
            if (e.id == item.id)
              e.copyWith(
                state: JadeSlipItemState.accepted,
                actorId: LocalUserIdentity.id,
                actorName: LocalUserIdentity.displayName,
                blockedReason: '',
                updatedAt: now,
              )
            else
              e,
        ],
      ).withDerivedStatus();
    });
    final updated = await _guardValue(
      () => _service.acceptItem(
        id: slip.id,
        itemId: item.id,
        actorId: LocalUserIdentity.id,
        actorName: LocalUserIdentity.displayName,
      ),
    );
    if (!mounted) return;
    if (updated == null) {
      setState(() => _slip = prev);
      return;
    }
    setState(() => _slip = updated);
    widget.onChanged?.call();
  }

  Future<void> _addEvidence(JadeSlipItem item) async {
    final l10n = AppLocalizations.of(context);
    final uri = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.jadeSlip_addEvidence),
        content: TextField(
          controller: uri,
          autofocus: true,
          decoration: InputDecoration(hintText: l10n.jadeSlip_evidenceHint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.common_cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.common_save),
          ),
        ],
      ),
    );
    final ref = uri.text.trim();
    uri.dispose();
    if (ok != true || ref.isEmpty) return;
    final updated = await _guardValue(
      () => _service.addEvidence(id: widget.slipId, itemId: item.id, uri: ref),
    );
    if (updated != null && mounted) {
      setState(() => _slip = updated);
    }
    widget.onChanged?.call();
  }

  /// 把这一项记到另一个 Agent 名下，不另开一轮对话。对方下次读玉简就能领走。
  Future<void> _assignItem(JadeSlipItem item, {bool clear = false}) async {
    if (clear) {
      final updated = await _guardValue(
        () => _service.assignItem(
          id: widget.slipId,
          itemId: item.id,
          assigneeAgentId: '',
        ),
      );
      if (updated != null && mounted) {
        setState(() => _slip = updated);
      }
      widget.onChanged?.call();
      return;
    }
    if (!mounted) return;
    final picked = await showJadeSlipAgentPicker(
      context,
      agents: _agents,
      currentAgentId: item.assigneeAgentId,
    );
    if (picked == null || picked.id.isEmpty) return;
    final updated = await _guardValue(
      () => _service.assignItem(
        id: widget.slipId,
        itemId: item.id,
        assigneeAgentId: picked.id,
        assigneeAgentName: picked.name,
      ),
    );
    if (updated != null && mounted) {
      setState(() => _slip = updated);
    }
    widget.onChanged?.call();
    if (updated == null) return;
    JadeSlipItem? assigned;
    for (final e in updated.items) {
      if (e.id == item.id) assigned = e;
    }
    await JadeSlipWake.notify(updated, '已把一项交给 ${picked.name}', item: assigned);
  }

  Future<void> _returnItem(JadeSlipItem item) async {
    final l10n = AppLocalizations.of(context);
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.jadeSlip_returnItem),
        content: TextField(
          controller: reason,
          autofocus: true,
          decoration: InputDecoration(hintText: l10n.jadeSlip_returnItem),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.common_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.common_save),
          ),
        ],
      ),
    );
    final text = reason.text.trim();
    reason.dispose();
    if (ok != true || text.isEmpty) return;
    final updated = await _guardValue(
      () => _service.returnItem(
        id: widget.slipId,
        itemId: item.id,
        reason: text,
        actorId: LocalUserIdentity.id,
        actorName: LocalUserIdentity.displayName,
      ),
    );
    if (updated != null && mounted) {
      setState(() => _slip = updated);
    }
    widget.onChanged?.call();
    if (updated == null) return;
    JadeSlipItem? returned;
    for (final e in updated.items) {
      if (e.id == item.id) returned = e;
    }
    await JadeSlipWake.notify(updated, '有一项被退回', item: returned);
  }

  Future<void> _splitItem(JadeSlipItem item) async {
    if (item.childSlipId.isNotEmpty) {
      _openSlip(item.childSlipId);
      return;
    }
    final child = await _guardValue(
      () => _service.splitItem(id: widget.slipId, itemId: item.id),
    );
    widget.onChanged?.call();
    if (child == null) return; // 没拆成就别把用户带进一条不存在的简
    _openSlip(child.id);
  }

  /// 把一条 gap 拆成子简，并回到父简刷新。
  Future<void> _splitGap(JadeSlipItem item, JadeSlipGap gap) async {
    final updated = await _guardValue(
      () => _service.splitGap(
        id: widget.slipId,
        itemId: item.id,
        title: gap.text,
      ),
    );
    if (updated == null || !mounted) return;
    setState(() => _slip = updated);
    widget.onChanged?.call();
    for (final candidate in updated.items) {
      if (candidate.id != item.id) continue;
      for (final entry in candidate.gaps) {
        if (entry.childSlipId.isNotEmpty && entry.text == gap.text) {
          _openSlip(entry.childSlipId);
          return;
        }
      }
    }
  }

  void _openSlip(String slipId) {
    final open = widget.onOpenSlip;
    if (open != null) {
      open(slipId);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => JadeSlipEditorScreen(slipId: slipId),
      ),
    );
  }

  Future<void> _dispatch(JadeSlip slip, {JadeSlipItem? focusItem}) async {
    // 保存没成功就别往下派发：_persist 已经弹过「保存失败」，这里不再重复
    // 提示，只确保不会拿着一份没落盘的玉简去发任务。
    if (!await _flush()) return;
    final latest = await _service.getById(widget.slipId);
    if (latest == null || !mounted) return;

    final JadeSlipItem? target;
    if (focusItem == null) {
      target = null;
      // 顶栏入口只交待办。待办为空就没有可交给 Agent 的活——清单为空
      // 是另一回事，那条玉简只有备注，仍然可以派发。工作流执行者不受清单
      // 限制：模板可以被反复重跑，派发入口要一直能打开。按 executorKind 判断，
      // 跟派发页一致——刚切到「工作流」还没选模板也不能掉回 Agent 分支。
      if (latest.executorKind != JadeSlipExecutorKind.flow &&
          latest.items.isNotEmpty &&
          latest.openItems.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).jadeSlip_noOpenItems),
          ),
        );
        return;
      }
    } else {
      // 单项派发时该项可能已被删掉，重新按 id 取一次。
      JadeSlipItem? found;
      for (final item in latest.items) {
        if (item.id == focusItem.id) {
          found = item;
          break;
        }
      }
      if (found == null) return;
      target = found;
    }

    final choice = await showJadeSlipDispatchDialog(
      context,
      slip: latest,
      agents: _agents,
      focusItem: target,
    );
    if (choice == null || !mounted) return;
    try {
      await dispatchJadeSlip(
        context,
        latest,
        preferredAgentId: choice.agentId,
        focusItem: target,
        // 单项入口由 focusItem 收窄；顶栏入口只交待办。
        onlyOpenItems: target == null,
        sessionTarget: choice.sessionTarget,
        channelId: choice.channelId,
      );
    } catch (e) {
      // 派发里的两次玉简写回 / 会话创建都可能抛（主机离线、
      // version_conflict…）。不兜住就是未捕获异步错误，界面上一点反应都没有。
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).common_operationFailed('$e'),
          ),
        ),
      );
    }
  }

  Future<void> _pickDue(JadeSlip slip) async {
    final initial = slip.dueAtMs == null
        ? DateTime.now()
        : DateTime.fromMillisecondsSinceEpoch(slip.dueAtMs!);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    await _persist(slip.copyWith(
      dueAtMs: DateTime(picked.year, picked.month, picked.day, 18)
          .millisecondsSinceEpoch,
    ));
  }

  String _priorityLabel(AppLocalizations l10n, JadeSlipPriority p) =>
      switch (p) {
        JadeSlipPriority.none => l10n.jadeSlip_priorityNone,
        JadeSlipPriority.low => l10n.jadeSlip_priorityLow,
        JadeSlipPriority.medium => l10n.jadeSlip_priorityMedium,
        JadeSlipPriority.high => l10n.jadeSlip_priorityHigh,
      };
}

class _FamilyLink extends StatelessWidget {
  const _FamilyLink({
    required this.label,
    required this.title,
    required this.onTap,
  });

  final String label;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
        ),
        child: Text(
          '$label · $title',
          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.primary),
        ),
      ),
    );
  }
}

class _ContractField extends StatelessWidget {
  const _ContractField({
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.label,
  });

  final TextEditingController controller;
  final String hint;
  final String? label;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return TextField(
      controller: controller,
      minLines: 1,
      maxLines: 4,
      keyboardType: TextInputType.multiline,
      style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        filled: true,
        fillColor: scheme.surfaceContainerHighest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary.withValues(alpha: 0.4)),
        ),
        contentPadding: const EdgeInsets.all(14),
      ),
      onChanged: (_) => onChanged(),
    );
  }
}

/// 覆盖式「当前结论」卡片。
class _ConclusionCard extends StatelessWidget {
  const _ConclusionCard({required this.conclusion});

  final JadeSlipConclusion conclusion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.flag_outlined, size: 16, color: scheme.primary),
              const SizedBox(width: 6),
              Text(
                '当前结论',
                style: theme.textTheme.labelLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              if (conclusion.submissionRev != null)
                Text(
                  'r${conclusion.submissionRev}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.primary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            conclusion.text,
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
          ),
          if (conclusion.by.isNotEmpty || conclusion.at > 0) ...[
            const SizedBox(height: 6),
            Text(
              '${conclusion.by} · ${_fmtStamp(conclusion.at)}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 清单项上的契约细节：验收标准 / 本次提交 / 未做项 / 取消原因。
class _ContractDetails extends StatelessWidget {
  const _ContractDetails({
    required this.item,
    this.onOpenChild,
    this.onSplitGap,
  });

  final JadeSlipItem item;
  final ValueChanged<String>? onOpenChild;
  final ValueChanged<JadeSlipGap>? onSplitGap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final acceptance = item.acceptance;
    final submission = item.submission;
    final hasContent = acceptance != null ||
        submission != null ||
        item.gaps.isNotEmpty ||
        item.cancelledReason.isNotEmpty;
    if (!hasContent) return const SizedBox.shrink();
    final small = theme.textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (acceptance != null && acceptance.criteria.isNotEmpty)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.rule_outlined, size: 14, color: scheme.primary),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '验收标准：${acceptance.criteria.join('；')}'
                    '${acceptance.isConfirmed ? '' : '（待确认）'}',
                    style: small?.copyWith(color: scheme.primary),
                  ),
                ),
              ],
            ),
          if (submission != null) ...[
            const SizedBox(height: 2),
            Text(
              '${item.state == JadeSlipItemState.submitted ? '本次提交' : '提交'} '
              'r${submission.rev}：${submission.summary}',
              style: small?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (submission.verify.isNotEmpty)
              Text('验证：${submission.verify.join('；')}',
                  style: small?.copyWith(color: scheme.onSurfaceVariant)),
            if (submission.changed.isNotEmpty)
              Text('改动：${submission.changed.join('、')}',
                  style: small?.copyWith(color: scheme.onSurfaceVariant)),
            if (submission.codeRefs.isNotEmpty)
              Text('代码：${submission.codeRefs.join('、')}',
                  style: small?.copyWith(color: scheme.onSurfaceVariant)),
          ],
          if (item.cancelledReason.isNotEmpty)
            Text(
              '已取消：${item.cancelledReason}',
              style: small?.copyWith(color: scheme.error),
            ),
          for (final gap in item.gaps)
            Row(
              children: [
                Icon(Icons.report_problem_outlined,
                    size: 14, color: scheme.error),
                const SizedBox(width: 4),
                Expanded(
                  child: Text('未做：${gap.text}',
                      style: small?.copyWith(color: scheme.error)),
                ),
                if (gap.childSlipId.isNotEmpty && onOpenChild != null)
                  TextButton(
                    onPressed: () => onOpenChild!(gap.childSlipId),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    child: const Text('子简'),
                  ),
                if (gap.childSlipId.isEmpty && onSplitGap != null)
                  TextButton(
                    onPressed: () => onSplitGap!(gap),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    child: const Text('转子简'),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label, this.trailing});

  final String label;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      children: [
        Text(
          label,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant,
            letterSpacing: 0.2,
          ),
        ),
        if (trailing != null) ...[
          const Spacer(),
          Text(
            trailing!,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.onClear,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = active ? scheme.onSurface : scheme.onSurfaceVariant;
    return Material(
      color: active
          ? AppColors.primary.withValues(alpha: 0.08)
          : scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: active ? AppColors.primary : fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              if (onClear != null)
                InkWell(
                  onTap: onClear,
                  customBorder: const CircleBorder(),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Icon(Icons.close,
                        size: 14, color: scheme.onSurfaceVariant),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: Icon(Icons.expand_more,
                      size: 16, color: scheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AssigneePill extends StatelessWidget {
  const _AssigneePill({
    required this.label,
    required this.active,
    required this.agents,
    required this.onSelected,
    this.currentAgentId,
  });

  final String label;
  final bool active;
  final List<RemoteAgent> agents;
  final String? currentAgentId;
  final void Function(String id, String name) onSelected;

  /// 已选 Agent 的头像。未选择时返回 null，沿用占位图标。
  String? get _avatar {
    final id = currentAgentId;
    if (id == null || id.isEmpty) return null;
    if (id == SheService.sheId) return SheService.sheAvatar;
    for (final agent in agents) {
      if (agent.id == id) return agent.avatar;
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = active ? scheme.onSurface : scheme.onSurfaceVariant;
    return Material(
      color: active
          ? AppColors.primary.withValues(alpha: 0.08)
          : scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () async {
          final picked = await showJadeSlipAgentPicker(
            context,
            agents: agents,
            currentAgentId: currentAgentId,
          );
          if (picked == null || picked.id.isEmpty) return;
          onSelected(picked.id, picked.name);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_avatar == null)
                Icon(
                  Icons.smart_toy_outlined,
                  size: 16,
                  color: active ? AppColors.primary : fg,
                )
              else
                AgentListAvatar(avatar: _avatar!, name: label, size: 18),
              const SizedBox(width: 6),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              Icon(Icons.expand_more, size: 16, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _PriorityPill extends StatelessWidget {
  const _PriorityPill({
    required this.value,
    required this.label,
    required this.onChanged,
    required this.labelOf,
  });

  final JadeSlipPriority value;
  final String label;
  final ValueChanged<JadeSlipPriority> onChanged;
  final String Function(JadeSlipPriority) labelOf;

  Color _color() => switch (value) {
        JadeSlipPriority.high => const Color(0xFFE24C4C),
        JadeSlipPriority.medium => AppColors.primary,
        JadeSlipPriority.low => const Color(0xFF5B8DEF),
        JadeSlipPriority.none => AppColors.textSecondary,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = _color();
    final active = value != JadeSlipPriority.none;
    return PopupMenuButton<JadeSlipPriority>(
      tooltip: label,
      onSelected: onChanged,
      itemBuilder: (ctx) => [
        for (final p in JadeSlipPriority.values)
          PopupMenuItem(
            value: p,
            child: Text(labelOf(p)),
          ),
      ],
      child: Material(
        color: active
            ? color.withValues(alpha: 0.12)
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.flag_outlined, size: 16, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: active ? color : scheme.onSurfaceVariant,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              Icon(Icons.expand_more, size: 16, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// 清单项：勾选、行内改字、更多操作（交给 Agent / 编辑 / 删除）。
class _ChecklistRow extends StatefulWidget {
  const _ChecklistRow({
    super.key,
    required this.item,
    required this.onChanged,
    required this.onDelete,
    required this.onRename,
    required this.onHandOff,
    this.onAssign,
    this.onUnassign,
    this.onAccept,
    this.onReturn,
    this.onEvidence,
    this.onSplit,
    this.onSplitChild,
    this.onGap,
    this.onEditComplete,
  });

  final JadeSlipItem item;
  final ValueChanged<bool?>? onChanged;
  final VoidCallback onDelete;
  final ValueChanged<String> onRename;

  /// 只把这一项交给 Agent 执行。
  final VoidCallback onHandOff;

  /// 把这一项记到另一个 Agent 名下，不发送对话。
  final VoidCallback? onAssign;
  final VoidCallback? onUnassign;
  final VoidCallback? onAccept;
  final VoidCallback? onReturn;
  final VoidCallback? onEvidence;
  final VoidCallback? onSplit;

  /// 打开 gap 拆出来的子简。
  final ValueChanged<String>? onSplitChild;

  /// 把尚无子简的 gap 拆成子简。
  final ValueChanged<JadeSlipGap>? onGap;

  /// 回车保存后回调（用于把焦点移到「添加一项」）。
  final VoidCallback? onEditComplete;

  @override
  State<_ChecklistRow> createState() => _ChecklistRowState();
}

class _ChecklistRowState extends State<_ChecklistRow> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  bool _editing = false;
  bool _submitting = false;
  bool _pendingFocusAdd = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChange);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (!_focus.hasFocus && _editing) {
      _submit();
    }
  }

  void _beginEdit() {
    _controller.text = widget.item.text;
    _pendingFocusAdd = false;
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _submit({bool fromEnter = false}) {
    if (!_editing || _submitting) return;
    _submitting = true;
    if (fromEnter) _pendingFocusAdd = true;
    final focusAdd = _pendingFocusAdd;
    _pendingFocusAdd = false;
    final text = _controller.text.trim();
    if (text.isNotEmpty && text != widget.item.text) {
      widget.onRename(text);
    }
    if (mounted) setState(() => _editing = false);
    _submitting = false;
    if (focusAdd) widget.onEditComplete?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final item = widget.item;
    return Dismissible(
      key: ValueKey('item-${item.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => showConfirmDialog(
        context,
        title: l10n.jadeSlip_deleteItemTitle,
        message: l10n.jadeSlip_deleteItemBody,
        confirmLabel: l10n.common_delete,
      ),
      onDismissed: (_) => widget.onDelete(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: Checkbox(
                value: item.state == JadeSlipItemState.accepted ||
                    item.state == JadeSlipItemState.submitted,
                onChanged: widget.onChanged,
                visualDensity: VisualDensity.compact,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4),
                ),
                side: BorderSide(color: scheme.outline, width: 1.4),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _editing
                  ? _SubmitOnEnter(
                      onSubmit: () => _submit(fromEnter: true),
                      child: TextField(
                        controller: _controller,
                        focusNode: _focus,
                        minLines: 1,
                        maxLines: 6,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        style: theme.textTheme.bodyLarge,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(vertical: 8),
                        ),
                      ),
                    )
                  : GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _beginEdit,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.text,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                decoration: item.done
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: item.done
                                    ? scheme.onSurfaceVariant
                                    : scheme.onSurface,
                              ),
                            ),
                            if (item.assigneeAgentName.isNotEmpty)
                              Text(
                                l10n.jadeSlip_itemAssignee(
                                    item.assigneeAgentName),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.primary,
                                ),
                              ),
                            if (item.sessionId.isNotEmpty)
                              GestureDetector(
                                onTap: () =>
                                    ChatNavigationService.instance.openChannel(
                                  channelId: item.sessionId,
                                  agentId: item.actorId.isNotEmpty
                                      ? item.actorId
                                      : item.assigneeAgentId,
                                  agentName: item.actorName.isNotEmpty
                                      ? item.actorName
                                      : item.assigneeAgentName,
                                ),
                                child: Text(
                                  l10n.jadeSlip_itemSession,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.primary,
                                  ),
                                ),
                              ),
                            if (item.state == JadeSlipItemState.submitted)
                              Text(
                                l10n.jadeSlip_itemSubmitted,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.primary,
                                ),
                              ),
                            if (item.blockedReason.isNotEmpty)
                              Text(
                                l10n.jadeSlip_itemBlocked(item.blockedReason),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.error,
                                ),
                              ),
                            if (item.returnReason.isNotEmpty)
                              Text(
                                '${l10n.jadeSlip_returnItem}：${item.returnReason}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.error,
                                ),
                              ),
                            _ContractDetails(
                              item: item,
                              onOpenChild: widget.onSplitChild,
                              onSplitGap: widget.onGap,
                            ),
                            for (final ref in item.evidence)
                              GestureDetector(
                                onTap: () => StoreOpenService.instance
                                    .openStoreUri(context, ref.uri),
                                child: Text(
                                  '${ref.displayName}${ref.versionLabel}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.primary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
            ),
            if (_editing)
              IconButton(
                tooltip: l10n.common_save,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                onPressed: () => _submit(),
                icon: Icon(Icons.check, color: scheme.primary),
              )
            else
              PopupMenuButton<String>(
                tooltip: l10n.common_more,
                padding: EdgeInsets.zero,
                iconSize: 18,
                icon: Icon(Icons.more_vert, color: scheme.onSurfaceVariant),
                onSelected: (v) {
                  if (v == 'agent') widget.onHandOff();
                  if (v == 'assign') widget.onAssign?.call();
                  if (v == 'unassign') widget.onUnassign?.call();
                  if (v == 'accept') widget.onAccept?.call();
                  if (v == 'return') widget.onReturn?.call();
                  if (v == 'evidence') widget.onEvidence?.call();
                  if (v == 'split') widget.onSplit?.call();
                  if (v == 'edit') _beginEdit();
                  if (v == 'delete') widget.onDelete();
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'agent',
                    child: Text(l10n.jadeSlip_run),
                  ),
                  if (item.state == JadeSlipItemState.submitted)
                    PopupMenuItem(
                      value: 'accept',
                      child: Text(l10n.jadeSlip_acceptItem),
                    ),
                  if (item.state == JadeSlipItemState.submitted)
                    PopupMenuItem(
                      value: 'return',
                      child: Text(l10n.jadeSlip_returnItem),
                    ),
                  PopupMenuItem(
                    value: 'evidence',
                    child: Text(l10n.jadeSlip_addEvidence),
                  ),
                  PopupMenuItem(
                    value: 'split',
                    child: Text(
                      item.childSlipId.isEmpty
                          ? l10n.jadeSlip_splitItem
                          : l10n.jadeSlip_openChild,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'assign',
                    child: Text(l10n.jadeSlip_assignItem),
                  ),
                  if (widget.onUnassign != null)
                    PopupMenuItem(
                      value: 'unassign',
                      child: Text(l10n.jadeSlip_unassignItem),
                    ),
                  PopupMenuItem(
                    value: 'edit',
                    child: Text(l10n.common_edit),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(l10n.common_delete),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// 「添加清单项」输入框的稳定 key（同一页还有评论输入框，测试靠它区分）。
const jadeSlipAddItemFieldKey = ValueKey('jade-slip-add-item');

/// 无修饰键回车 = 提交，Shift+Enter = 换行。
///
/// key 事件先走 focus 链、再走 `Shortcuts`，父节点返回 handled 就能抢在
/// `EditableText` 的 newline action 之前，回车不会被插入成换行。
class _SubmitOnEnter extends StatelessWidget {
  const _SubmitOnEnter({required this.onSubmit, required this.child});

  final VoidCallback onSubmit;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Focus(
      // 自身不参与焦点与遍历，只当 key 事件冒泡链上的一环。
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        if (event.logicalKey != LogicalKeyboardKey.enter &&
            event.logicalKey != LogicalKeyboardKey.numpadEnter) {
          return KeyEventResult.ignored;
        }
        if (event is KeyDownEvent) {
          // Shift+Enter 换行，交给 EditableText 处理。
          if (HardwareKeyboard.instance.isShiftPressed) {
            return KeyEventResult.ignored;
          }
          onSubmit();
          return KeyEventResult.handled;
        }
        // 长按回车的重复事件吞掉，避免连续提交或塞进换行。
        return event is KeyRepeatEvent
            ? KeyEventResult.handled
            : KeyEventResult.ignored;
      },
      child: child,
    );
  }
}

class _AddItemRow extends StatelessWidget {
  const _AddItemRow({
    super.key,
    required this.controller,
    required this.hint,
    required this.onSubmit,
    this.focusNode,
    this.fieldKey,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String hint;
  final VoidCallback onSubmit;

  /// 供测试稳定定位输入框（同一页面里还有一个评论输入框）。
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Icon(Icons.add, size: 20, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _SubmitOnEnter(
              onSubmit: onSubmit,
              child: TextField(
                key: fieldKey,
                controller: controller,
                focusNode: focusNode,
                minLines: 1,
                // 6 行封顶后内部滚动，避免长文本把页面顶穿。
                maxLines: 6,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                style: theme.textTheme.bodyLarge,
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: TextStyle(color: scheme.onSurfaceVariant),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                ),
              ),
            ),
          ),
          // 移动端软键盘没有 Shift+Enter，提交必须有非键盘入口。
          IconButton(
            tooltip: l10n.jadeSlip_itemAdd,
            visualDensity: VisualDensity.compact,
            iconSize: 20,
            onPressed: onSubmit,
            icon: Icon(Icons.add_circle_outline, color: scheme.primary),
          ),
        ],
      ),
    );
  }
}

class _CommentRow extends StatelessWidget {
  const _CommentRow({required this.comment, this.itemLabel, this.onDelete});

  final JadeSlipComment comment;
  final String? itemLabel;

  /// 只允许删自己写的评论，避免误删 Agent 的过程记录。
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.comment_outlined,
              size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (itemLabel != null && itemLabel!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      itemLabel!,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.primary,
                      ),
                    ),
                  ),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        comment.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (comment.createdAt > 0) ...[
                      const SizedBox(width: 6),
                      Text(
                        _fmtStamp(comment.createdAt),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  comment.text,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
                ),
              ],
            ),
          ),
          if (onDelete != null)
            IconButton(
              tooltip: l10n.common_delete,
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              onPressed: onDelete,
              icon: Icon(Icons.close, color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

class _AttachmentRow extends StatelessWidget {
  const _AttachmentRow({
    required this.attachment,
    required this.onOpen,
    required this.onDelete,
  });

  final JadeSlipAttachment attachment;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final size =
        attachment.sizeBytes > 0 ? fmtStorageBytes(attachment.sizeBytes) : null;
    return Dismissible(
      key: ValueKey('att-${attachment.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => showConfirmDialog(
        context,
        title: l10n.jadeSlip_deleteAttachmentTitle,
        message: l10n.jadeSlip_deleteAttachmentBody,
        confirmLabel: l10n.common_delete,
      ),
      onDismissed: (_) => onDelete(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
      ),
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Icon(Icons.attach_file, size: 20, color: scheme.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      attachment.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge,
                    ),
                    if (size != null)
                      Text(
                        size,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: l10n.common_delete,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                onPressed: onDelete,
                icon: Icon(Icons.close, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddAttachmentRow extends StatelessWidget {
  const _AddAttachmentRow({
    required this.hint,
    required this.localLabel,
    required this.storeLabel,
    required this.enabled,
    required this.onLocal,
    required this.onStore,
  });

  final String hint;
  final String localLabel;
  final String storeLabel;
  final bool enabled;
  final VoidCallback onLocal;
  final VoidCallback onStore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return PopupMenuButton<String>(
      enabled: enabled,
      tooltip: hint,
      onSelected: (v) {
        if (v == 'local') onLocal();
        if (v == 'store') onStore();
      },
      itemBuilder: (ctx) => [
        PopupMenuItem(value: 'local', child: Text(localLabel)),
        PopupMenuItem(value: 'store', child: Text(storeLabel)),
      ],
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: [
            Icon(Icons.add, size: 20, color: scheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                hint,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _fmtDateTime(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')} $hh:$mm';
}

class _EventGroup {
  _EventGroup(this.event, this.label);
  final JadeSlipEvent event;
  final String label;
  int count = 1;
}

/// 按 (kind, 文案) 全局合并，不要求相邻：同一份证据挂到 6 项上会留 6 条
/// 相同事件，中间夹着别的 item 的事件，只合并相邻是折不掉它们的。
List<_EventGroup> _groupEvents(List<JadeSlipEvent> events) {
  final groups = <_EventGroup>[];
  final byKey = <String, _EventGroup>{};
  for (final event in events) {
    final label = _eventLabel(event);
    final key = '${event.kind}\u0000$label';
    final existing = byKey[key];
    if (existing != null) {
      existing.count++;
    } else {
      final group = _EventGroup(event, label);
      byKey[key] = group;
      groups.add(group);
    }
  }
  return groups;
}

String _eventLabel(JadeSlipEvent event) {
  if (event.kind != 'evidence') return event.text;
  final uri = event.text.replaceFirst('附上证据 ', '').trim();
  if (uri.isEmpty) return event.text;
  final name = _evidenceName(uri);
  return name == uri ? event.text : '附上证据 $name';
}

String _evidenceName(String ref) {
  try {
    return Uri.decodeComponent(Uri.parse(ref).pathSegments.last);
  } catch (_) {
    return ref;
  }
}

String _commentItemLabel(JadeSlip slip, JadeSlipComment comment) {
  if (comment.itemIds.length > 1) return '${comment.itemIds.length} 项';
  final id = comment.itemId;
  if (id.isEmpty) return '';
  for (final item in slip.items) {
    if (item.id == id) {
      final text = item.text.trim();
      return text.length > 18 ? '${text.substring(0, 18)}…' : text;
    }
  }
  return '';
}

String _fmtDay(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

String _fmtStamp(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} $hh:$mm';
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/jade_slip.dart';
import 'agent_list_avatar.dart';

/// 角色绑定上要展示的 Agent：名字和头像一起给，选中后不是只写名字。
class JadeSlipFlowAgentFace {
  const JadeSlipFlowAgentFace({required this.name, this.avatar = ''});

  final String name;
  final String avatar;
}

/// 玉简绑定工作流的编辑表单：预设输入 + 角色绑定。
///
/// 模板自身的 `inputs` / 节点实际用到的 `roles` 由调用方给（派发页拿得到定义）；
/// 定义还没取到时，用绑定里已有的键兜底，保证至少能改已经预填过的值。
/// [rolesResolved] 为 true 表示名单已经是「节点用到的角色」：空名单就整段不画，
/// 也不再把没人用的旧绑定键补回来。
///
/// 表单自己保存一份 `_draft`：连续输入时每次都是基于「上一版的完整绑定」改，
/// 不依赖父页面异步保存回来得够快，也不会被保存途中的旧快照抢回去。
class JadeSlipFlowBindingForm extends StatefulWidget {
  const JadeSlipFlowBindingForm({
    super.key,
    required this.binding,
    required this.onChanged,
    this.inputNames = const [],
    this.roles = const [],
    this.rolesResolved = false,
    this.onPickRole,
    this.agentLabel,
    this.agentFace,
  });

  final JadeSlipFlowBinding binding;
  final List<String> inputNames;

  /// 要画出来的角色。调用方应只给节点真正引用的角色。
  final List<String> roles;

  /// 见类注释。[roles] 为空且此值为 true 时，不显示角色绑定。
  final bool rolesResolved;

  /// 点角色行时选 Agent。返回 null 表示取消，返回空串表示清空。
  final Future<String?> Function(String role, String? currentAgentId)?
      onPickRole;

  /// 把绑定里的 agent id 显示成名字。没有对应名字时表单退回显示 id。
  /// 有 [agentFace] 时以它为准（名字 + 头像）。
  final String Function(String agentId)? agentLabel;

  /// 选中角色后要画出的头像和名称。
  final JadeSlipFlowAgentFace? Function(String agentId)? agentFace;

  final ValueChanged<JadeSlipFlowBinding> onChanged;

  @override
  State<JadeSlipFlowBindingForm> createState() =>
      _JadeSlipFlowBindingFormState();
}

class _JadeSlipFlowBindingFormState extends State<JadeSlipFlowBindingForm> {
  late JadeSlipFlowBinding _draft;

  /// 还没被父页面确认的「回显」签名：编辑前的那一版和自己发出去的每一版。
  /// 父页面保存期间会用旧 binding 重建一次，这里要认出它是回显而不是外部
  /// 换模板，否则正在输入的值会被抢回去。父页面一旦用当前草稿重建（确认
  /// 收到），集合清空：之后再来任何不同的绑定（包括退回到以前见过的某一版，
  /// 比如另一台设备或主机回写）都按外部改动采纳。
  final Set<String> _pending = <String>{};
  final Map<String, TextEditingController> _controllers = {};

  static const _inputPrefix = 'i:';

  @override
  void initState() {
    super.initState();
    _adopt(widget.binding);
  }

  @override
  void didUpdateWidget(covariant JadeSlipFlowBindingForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    final incoming = _signature(widget.binding);
    if (incoming == _signature(_draft)) {
      _pending.clear();
    } else if (!_pending.contains(incoming)) {
      _adopt(widget.binding);
    }
    // 模板的 input 名字变了时补齐控制器；didUpdateWidget 之后本来就会
    // 重建，不需要 setState。角色行不走控制器。
    _syncControllers();
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _controllers.clear();
    super.dispose();
  }

  void _adopt(JadeSlipFlowBinding binding) {
    _draft = binding;
    _pending.clear();
    _syncControllers();
  }

  static Map<String, String> _sorted(Map<String, String> source) => {
        for (final key in source.keys.toList()..sort()) key: source[key]!,
      };

  static String _signature(JadeSlipFlowBinding binding) => jsonEncode([
        binding.scope,
        binding.name,
        binding.revision,
        _sorted(binding.inputs),
        _sorted(binding.bindings),
        _sorted(binding.inputFrom),
      ]);

  /// 调用方给的名字在前，绑定里已有的键补在后面（模板删掉的旧值也要能清掉）。
  List<String> _names(List<String> declared, Iterable<String> stored) {
    final result = <String>[];
    for (final raw in [...declared, ...stored]) {
      final name = raw.trim();
      if (name.isNotEmpty && !result.contains(name)) result.add(name);
    }
    return result;
  }

  /// 节点没用到的角色不画。定义还没取到时才用已保存的绑定键兜底。
  List<String> _roleNames(JadeSlipFlowBinding binding) {
    if (widget.rolesResolved) return _names(widget.roles, const <String>[]);
    return _names(widget.roles, binding.bindings.keys);
  }

  JadeSlipFlowAgentFace _roleFace(String agentId) {
    final face = widget.agentFace?.call(agentId);
    final faced = face?.name.trim() ?? '';
    if (face != null && faced.isNotEmpty) {
      return JadeSlipFlowAgentFace(name: faced, avatar: face.avatar);
    }
    final named = widget.agentLabel?.call(agentId).trim() ?? '';
    return JadeSlipFlowAgentFace(name: named.isEmpty ? agentId : named);
  }

  void _syncControllers() {
    final needed = <String, String>{
      for (final name in _names(widget.inputNames, _draft.inputs.keys))
        '$_inputPrefix$name': _draft.inputs[name] ?? '',
    };
    for (final key in _controllers.keys.toList()) {
      if (needed.containsKey(key)) continue;
      _controllers.remove(key)?.dispose();
    }
    needed.forEach((key, value) {
      final controller = _controllers.putIfAbsent(
        key,
        () => TextEditingController(text: value),
      );
      if (controller.text != value) controller.text = value;
    });
  }

  TextEditingController _controller(String key) => _controllers.putIfAbsent(
        key,
        () => TextEditingController(),
      );

  void _editInput(String name, String value) {
    final inputs = Map<String, String>.of(_draft.inputs);
    final inputFrom = Map<String, String>.of(_draft.inputFrom);
    if (value.isEmpty) {
      // 清空 = 交回自动映射；只留一个 manual 标记会让自动映射永远失效。
      inputs.remove(name);
      inputFrom.remove(name);
    } else {
      inputs[name] = value;
      // 手填的值不许开跑时的玉简字段自动映射覆盖掉。
      inputFrom[name] = 'manual';
    }
    _emit(_draft.copyWith(inputs: inputs, inputFrom: inputFrom));
  }

  void _editRole(String role, String value) {
    final bindings = Map<String, String>.of(_draft.bindings);
    if (value.isEmpty) {
      bindings.remove(role);
    } else {
      bindings[role] = value;
    }
    _emit(_draft.copyWith(bindings: bindings));
  }

  Future<void> _pickRole(String role) async {
    final pick = widget.onPickRole;
    if (pick == null) return;
    final next = await pick(role, _draft.bindings[role]);
    if (!mounted || next == null) return;
    _editRole(role, next.trim());
  }

  void _emit(JadeSlipFlowBinding next) {
    _pending
      ..add(_signature(_draft))
      ..add(_signature(next));
    _draft = next;
    // revision / scope / name 一律由 copyWith 原样带着走。
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final binding = _draft;
    final labelStyle = theme.textTheme.labelLarge?.copyWith(
      fontWeight: FontWeight.w600,
      color: scheme.onSurfaceVariant,
    );
    final inputNames = _names(widget.inputNames, binding.inputs.keys);
    final roles = _roleNames(binding);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (inputNames.isNotEmpty) ...[
          Text(l10n.jadeSlip_flowPresetInputs, style: labelStyle),
          const SizedBox(height: 6),
          for (final name in inputNames)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: TextField(
                key: ValueKey('slip-flow-input-$name'),
                controller: _controller('$_inputPrefix$name'),
                style: theme.textTheme.bodyMedium,
                decoration: _fieldDecoration(
                  context,
                  '${l10n.jadeSlip_flowInput} · $name',
                ),
                onChanged: (value) => _editInput(name, value),
              ),
            ),
        ],
        if (roles.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(l10n.jadeSlip_flowRoleBindings, style: labelStyle),
          const SizedBox(height: 6),
          for (final role in roles) _roleField(context, role),
        ],
      ],
    );
  }

  /// 角色行是 Agent 选择，不是文本框：点整行打开选择器，已选时可以清掉。
  Widget _roleField(BuildContext context, String role) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final agentId = (_draft.bindings[role] ?? '').trim();
    final hasAgent = agentId.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        key: ValueKey('slip-flow-role-$role'),
        borderRadius: BorderRadius.circular(10),
        onTap:
            widget.onPickRole == null ? null : () => unawaited(_pickRole(role)),
        child: InputDecorator(
          decoration: _fieldDecoration(
            context,
            '${l10n.jadeSlip_flowRole} · $role',
          ).copyWith(
            suffixIcon: hasAgent
                ? IconButton(
                    key: ValueKey('slip-flow-role-clear-$role'),
                    tooltip: l10n.common_clear,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _editRole(role, ''),
                    icon: Icon(Icons.close,
                        size: 16, color: scheme.onSurfaceVariant),
                  )
                : Icon(Icons.expand_more,
                    size: 18, color: scheme.onSurfaceVariant),
            suffixIconConstraints:
                const BoxConstraints(minWidth: 36, minHeight: 36),
          ),
          isEmpty: !hasAgent,
          child: hasAgent
              ? _roleFaceRow(context, role, agentId)
              : const SizedBox.shrink(),
        ),
      ),
    );
  }

  Widget _roleFaceRow(BuildContext context, String role, String agentId) {
    final theme = Theme.of(context);
    final face = _roleFace(agentId);
    return Row(
      children: [
        AgentListAvatar(
          key: ValueKey('slip-flow-role-avatar-$role'),
          avatar: face.avatar,
          name: face.name,
          size: 22,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            face.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }

  InputDecoration _fieldDecoration(BuildContext context, String label) {
    final scheme = Theme.of(context).colorScheme;
    return InputDecoration(
      isDense: true,
      labelText: label,
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: scheme.primary.withValues(alpha: 0.5)),
      ),
    );
  }
}

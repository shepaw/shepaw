/// `input` 组件：默认非受控，`value` 只用于初始化和程序化重置。
///
/// 渲染器必须保留光标和输入法组合态（D6 第 7 条）：只有外部值真的变了
/// （用户输入 → state 更新回读是同一个值）才改 controller。
library;

import 'package:flutter/material.dart';

import 'miniapp_scope.dart';

class MiniAppInputWidget extends StatefulWidget {
  const MiniAppInputWidget({
    super.key,
    required this.node,
    required this.scope,
  });

  final Map<String, dynamic> node;
  final MiniAppNodeScope scope;

  @override
  State<MiniAppInputWidget> createState() => _MiniAppInputWidgetState();
}

class _MiniAppInputWidgetState extends State<MiniAppInputWidget> {
  late final TextEditingController _controller;
  // 只记「外部绑定值」上次是多少。用户输入的文本不能写进这个变量，
  // 否则热更新重建时 next != _lastValue 会把用户已输入的内容清空。
  late String _lastExternalValue;

  @override
  void initState() {
    super.initState();
    _lastExternalValue = _externalValue();
    // 热更新若因结构变化重建了 widget，从会话里按稳定 key 还原文本。
    final key = _inputKey();
    final restored = key == null ? null : widget.scope.session.inputValue(key);
    _controller = TextEditingController(text: restored ?? _lastExternalValue);
  }

  /// 页面 + 列表项 key + node id：列表里多行共用同一模板 id 时不能串字，
  /// 不同页面复用同名 id 也不能串字。
  String? _inputKey() {
    final nodeId = widget.scope.nodeId;
    if (nodeId == null) return null;
    final page = widget.scope.session.snapshot.page ?? '';
    final item = widget.scope.item;
    final itemKey =
        item == null ? '' : (item['key'] ?? item['id'] ?? '').toString();
    return '$page:$itemKey:$nodeId';
  }

  @override
  void didUpdateWidget(covariant MiniAppInputWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _externalValue();
    if (next != _lastExternalValue) {
      _lastExternalValue = next;
      // 程序化重置（value 绑定变了）要清掉缓存的用户文本，别让旧字复活。
      final key = _inputKey();
      if (key != null) widget.scope.session.clearInputValue(key);
      if (next != _controller.text) {
        _controller.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: next.length),
        );
      }
    }
  }

  String _externalValue() {
    try {
      final raw = widget.node.containsKey('value')
          ? widget.node['value']
          : widget.node['defaultValue'];
      return widget.scope.resolveString(raw) ?? '';
    } catch (_) {
      return '';
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    final key = _inputKey();
    if (key != null) {
      widget.scope.session.setInputValue(key, text);
    }
    final handler = widget.node['onInput'];
    if (handler != null) {
      widget.scope.dispatch(
        handler,
        eventName: 'onInput',
        event: {'text': text, 'value': text},
      );
    }
  }

  void _onSubmitted(String text) {
    final handler = widget.node['onConfirm'];
    if (handler != null) {
      widget.scope.dispatch(
        handler,
        eventName: 'onConfirm',
        event: {'text': text, 'value': text},
      );
    }
  }

  TextInputType _keyboardType() {
    return switch (widget.node['keyboard']) {
      'number' => TextInputType.number,
      'decimal' => const TextInputType.numberWithOptions(decimal: true),
      'email' => TextInputType.emailAddress,
      'phone' => TextInputType.phone,
      'url' => TextInputType.url,
      _ => TextInputType.text,
    };
  }

  @override
  Widget build(BuildContext context) {
    final multiline = widget.node['multiline'] == true;
    final disabled = widget.node['disabled'] == null
        ? false
        : widget.scope.resolveBool(widget.node['disabled'], fallback: false);
    final placeholder = widget.node['placeholder'];
    return TextField(
      controller: _controller,
      enabled: !disabled,
      keyboardType: multiline ? TextInputType.multiline : _keyboardType(),
      minLines: multiline ? 3 : 1,
      maxLines: multiline ? null : 1,
      textInputAction:
          multiline ? TextInputAction.newline : TextInputAction.done,
      onChanged: _onChanged,
      onSubmitted: multiline ? null : _onSubmitted,
      decoration: InputDecoration(
        hintText: placeholder is String ? placeholder : null,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 12,
        ),
      ),
    );
  }
}

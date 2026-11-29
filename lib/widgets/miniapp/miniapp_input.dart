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
  late String _lastValue;

  @override
  void initState() {
    super.initState();
    _lastValue = _externalValue();
    _controller = TextEditingController(text: _lastValue);
  }

  @override
  void didUpdateWidget(covariant MiniAppInputWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _externalValue();
    if (next != _lastValue) {
      _lastValue = next;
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
    _lastValue = text;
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

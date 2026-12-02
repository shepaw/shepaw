/// 第二用户侧：扫描或粘贴分享链接，然后进入落地页解析载荷。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/miniapp/miniapp_launch.dart';
import '../../services/miniapp/miniapp_share_service.dart';
import 'miniapp_preview_route.dart';
import 'miniapp_share_scan_screen.dart';

class MiniAppShareOpenScreen extends StatefulWidget {
  const MiniAppShareOpenScreen({super.key, this.service});

  final MiniAppShareService? service;

  @override
  State<MiniAppShareOpenScreen> createState() => _MiniAppShareOpenScreenState();
}

class _MiniAppShareOpenScreenState extends State<MiniAppShareOpenScreen> {
  late final MiniAppShareService _service;
  late final bool _ownsService;
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _ownsService = widget.service == null;
    _service = widget.service ?? MiniAppShareService();
  }

  @override
  void dispose() {
    _controller.dispose();
    if (_ownsService) _service.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const MiniAppShareScanScreen(),
      ),
    );
    if (raw != null) {
      _controller.text = raw;
      setState(() => _error = null);
    }
  }

  Future<void> _open() async {
    final raw = _controller.text.trim();
    final parsed = MiniAppShareDeepLink.parse(raw);
    if (parsed == null) {
      setState(() => _error = '分享链接格式不对，或来源不是 group/link');
      return;
    }
    setState(() => _error = null);
    await MiniAppPreviewRoute.openUri(
      context,
      raw,
      shareService: _service,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('miniapp-share-open-screen'),
      appBar: AppBar(
        title: const Text('扫描 / 打开分享'),
        actions: [
          IconButton(
            key: const Key('miniapp-share-scan'),
            icon: const Icon(Icons.qr_code_scanner),
            tooltip: '扫描二维码',
            onPressed: _scan,
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('把作者给的二维码或链接交给第二个用户。self 本机自装不可分享。'),
            const SizedBox(height: 12),
            TextField(
              key: const Key('miniapp-share-link-field'),
              controller: _controller,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'shepaw://app/<id>/share?source=group|link&p=...',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                key: const Key('miniapp-share-open-error'),
                style: const TextStyle(color: Colors.red),
              ),
            ],
            const SizedBox(height: 12),
            ElevatedButton.icon(
              key: const Key('miniapp-share-open'),
              onPressed: _open,
              icon: const Icon(Icons.open_in_new),
              label: const Text('打开落地页'),
            ),
            const SizedBox(height: 12),
            const Text('落地页解析载荷、展示来源 / keyId / 权限差异 / TOFU，并提供「安装到本机」入口；安装需二次确认。'),
          ],
        ),
      ),
    );
  }
}

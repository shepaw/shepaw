/// App 侧 Phase 0 调试入口：分别在局域网直连和经 channel 中继两条链路上
/// 各跑 200 次 `op: "echo"`，显示 p50 / p95 / p99（D24 第 8 条）。
///
/// 这是只在设置里挂一个入口的调试页，不含任何业务 op；链路由用户填的
/// endpoint 决定（默认取配对设备记录的 `local_endpoint` / `channel_endpoint`）。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../models/app_frames.dart';
import '../models/paired_peer.dart';
import '../services/app_frame_echo_probe.dart';
import '../services/peer_connection.dart';
import '../services/peer_storage_service.dart';

typedef AppEchoPeersLoader = Future<List<PairedPeer>> Function();
typedef AppEchoConnectionFactory = PeerConnection Function(PairedPeer peer);

class AppFrameEchoScreen extends StatefulWidget {
  const AppFrameEchoScreen({
    super.key,
    this.peersLoader,
    this.connectionFactory,
    this.count = 200,
  });

  /// 单测注入，避免拉起 sqflite。
  final AppEchoPeersLoader? peersLoader;
  final AppEchoConnectionFactory? connectionFactory;
  final int count;

  @override
  State<AppFrameEchoScreen> createState() => _AppFrameEchoScreenState();
}

class _AppFrameEchoScreenState extends State<AppFrameEchoScreen> {
  final _lanEndpoint = TextEditingController();
  final _relayEndpoint = TextEditingController();
  PairedPeer? _peer;
  bool _running = false;
  String? _error;
  String _status = '';
  AppEchoReport? _lanReport;
  AppEchoReport? _relayReport;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPeer());
  }

  Future<void> _loadPeer() async {
    try {
      final loader = widget.peersLoader;
      final peers = loader != null
          ? await loader()
          : await PeerStorageService().loadAllPeers();
      if (!mounted) return;
      if (peers.isEmpty) {
        setState(() => _error = '没有已配对的主机');
        return;
      }
      setState(() {
        _peer = peers.first;
        _lanEndpoint.text = peers.first.localEndpoint ?? '';
        _relayEndpoint.text = peers.first.channelEndpoint ?? '';
      });
    } catch (err) {
      if (mounted) setState(() => _error = '读取配对设备失败: $err');
    }
  }

  Future<void> _run(AppEchoRoute route) async {
    final endpoint =
        (route == AppEchoRoute.lan ? _lanEndpoint.text : _relayEndpoint.text).trim();
    if (endpoint.isEmpty) {
      setState(() => _error = '${route.label} endpoint 为空');
      return;
    }
    final peer = _peer;
    if (peer == null) {
      setState(() => _error = '还没有配对主机');
      return;
    }
    setState(() {
      _running = true;
      _error = null;
      _status = '${route.label}：连接 $endpoint …';
    });
    PeerConnection? connection;
    try {
      connection = widget.connectionFactory != null
          ? widget.connectionFactory!(peer)
          : PeerConnection(peer: peer);
      await connection.connectViaWebSocket(endpoint);
      setState(() => _status = '${route.label}：跑 ${widget.count} 次 echo …');
      final probe = AppFrameEchoProbe(
        send: (frame) async {
          await connection!.sendControl(frame);
          return true;
        },
        control: connection.control,
      );
      final report = await probe.run(route: route, count: widget.count);
      if (!mounted) return;
      setState(() {
        if (route == AppEchoRoute.lan) {
          _lanReport = report;
        } else {
          _relayReport = report;
        }
        _status = '${route.label} 完成';
      });
    } catch (err) {
      if (mounted) {
        setState(() {
          _error = '$err';
          _status = '${route.label} 失败';
        });
      }
    } finally {
      await connection?.close();
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  void dispose() {
    _lanEndpoint.dispose();
    _relayEndpoint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('App 帧 echo 延迟（调试）')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Phase 0 链路 spike：只发 app/echo 帧，不调用任何业务 op。'
            '目标 p95：局域网 < 300 ms，经中继 < 800 ms（D24 第 8 条）。',
          ),
          const SizedBox(height: 12),
          Text('主机：${_peer?.deviceName ?? '加载中…'}'),
          const SizedBox(height: 8),
          TextField(
            controller: _lanEndpoint,
            decoration: const InputDecoration(
              labelText: '局域网 /peer/ws 地址',
              hintText: 'ws://192.168.x.x:18793/peer/ws',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _relayEndpoint,
            decoration: const InputDecoration(
              labelText: 'channel 中继 /peer/ws 地址',
              hintText: 'wss://.../proxy/<channel_id>/peer/ws',
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _running ? null : () => _run(AppEchoRoute.lan),
                  icon: const Icon(Icons.lan),
                  label: Text('局域网 ${widget.count} 次'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _running ? null : () => _run(AppEchoRoute.relay),
                  icon: const Icon(Icons.cloud),
                  label: Text('经中继 ${widget.count} 次'),
                ),
              ),
            ],
          ),
          if (_status.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(_status),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
          const SizedBox(height: 16),
          _reportCard('局域网', _lanReport, 300),
          _reportCard('经中继', _relayReport, 800),
          const SizedBox(height: 12),
          Text(
            '测量口径：串行单次往返（发出 app → 收到 app_result），'
            'App→Host 帧上限 ${kAppFrameMaxBytes ~/ 1024} KiB。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _reportCard(String title, AppEchoReport? report, int budgetMs) {
    final text = report?.summary() ?? '尚未测量';
    final met = report != null &&
        report.hasSamples &&
        !report.p95.isNaN &&
        report.p95 < budgetMs;
    return Card(
      child: ListTile(
        title: Text('$title · p95 预算 < $budgetMs ms'),
        subtitle: SelectableText(text),
        trailing: report == null
            ? null
            : Icon(
                met ? Icons.check_circle : Icons.warning,
                color: met ? Colors.green : Colors.orange,
              ),
      ),
    );
  }
}

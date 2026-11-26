/// App 侧 Phase 0 调试入口：分别在局域网直连和经 channel 中继两条链路上
/// 各跑 200 次 `op: "echo"`，显示 p50 / p95 / p99（D24 第 8 条）。
///
/// 这是只在设置里挂一个入口的调试页，不含任何业务 op；链路由用户填的
/// endpoint 决定（默认取配对设备记录的 `local_endpoint` / `channel_endpoint`）。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../storage/pouch_login.dart';
import '../models/app_frames.dart';
import '../models/paired_peer.dart';
import '../models/pairing_payload.dart';
import '../services/app_frame_echo_probe.dart';
import '../services/peer_connection.dart';
import '../services/peer_connection_manager.dart';
import '../services/peer_storage_service.dart';

typedef AppEchoPeersLoader = Future<List<PairedPeer>> Function();
typedef AppEchoConnectionFactory = PeerConnection Function(PairedPeer peer);

/// 单测注入：避免调试用例触碰全局连接管理器的真实重连 / 拨号。
typedef AppEchoPauseReconnect = void Function(String peerId);
typedef AppEchoResumeReconnect = Future<void> Function(
  String peerId,
  PairedPeer peer,
);

/// 单测注入：用假探针决定报告的完成度，不必在 widget 测试里跑真探针的异步链。
typedef AppEchoProbeFactory = AppFrameEchoProbe Function(
  AppFrameSender send,
  Stream<Map<String, dynamic>> control,
);

class AppFrameEchoScreen extends StatefulWidget {
  const AppFrameEchoScreen({
    super.key,
    this.peersLoader,
    this.connectionFactory,
    this.pauseReconnect,
    this.resumeReconnect,
    this.probeFactory,
    this.count = 200,
  });

  /// 单测注入，避免拉起 sqflite。
  final AppEchoPeersLoader? peersLoader;
  final AppEchoConnectionFactory? connectionFactory;
  final AppEchoPauseReconnect? pauseReconnect;
  final AppEchoResumeReconnect? resumeReconnect;
  final AppEchoProbeFactory? probeFactory;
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

  /// 本轮用的独立连接 / 探针，dispose 与「停止」都要关掉、取消。
  PeerConnection? _connection;
  AppFrameEchoProbe? _probe;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPeer());
  }

  void _setState(void Function() body) {
    if (!mounted) return;
    setState(body);
  }

  Future<void> _loadPeer() async {
    try {
      final loader = widget.peersLoader;
      final peers = loader != null
          ? await loader()
          : await PeerStorageService().loadAllPeers();
      if (!mounted) return;
      if (peers.isEmpty) {
        _setState(() => _error = '没有已配对的主机');
        return;
      }
      // 优先用当前登录袋子的主机，其次才是未屏蔽的 host 记录；
      // 绝不拿 peers.first（列表里第一个可能是手机 / 已删除的旧主机）。
      final activeHost = PouchChannel.active?.session.hostPeerId;
      PairedPeer? selected;
      if (activeHost != null) {
        for (final peer in peers) {
          if (peer.id == activeHost && !peer.isBlocked) {
            selected = peer;
            break;
          }
        }
      }
      if (selected == null) {
        for (final peer in peers) {
          if (peer.isHost && !peer.isBlocked) {
            selected = peer;
            break;
          }
        }
      }
      if (selected == null) {
        _setState(() => _error =
            '没有可用的主机：请先登录袋子，或确认已配对主机未被屏蔽');
        return;
      }
      final peer = selected;
      final relay = peer.channelEndpoint;
      _setState(() {
        _peer = peer;
        _lanEndpoint.text = peer.localEndpoint ?? '';
        _relayEndpoint.text = relay == null ? '' : dialableChannelUrl(relay);
        if (relay == null || relay.isEmpty) {
          _error = '本机 CLI 没有中继链路（channel endpoint 为空），只能跑局域网测量';
        }
      });
    } catch (err) {
      _setState(() => _error = '读取配对设备失败: $err');
    }
  }

  Future<void> _run(AppEchoRoute route) async {
    if (_running) return;
    final peer = _peer;
    if (peer == null) {
      _setState(() => _error = '还没有配对主机');
      return;
    }
    // 没登录 / 登录的不是这台主机，开跑只会在密封层被主机拒掉，
    // 白等 200 × 8s。先给明确提示，连连接都不要开。
    final session = PouchChannel.active?.session;
    if (session == null) {
      _setState(() => _error = '请先登录袋子再测量');
      return;
    }
    if (!session.isLoggedIn(DateTime.now().millisecondsSinceEpoch)) {
      _setState(() => _error = '登录会话已过期，请重新登录袋子再测量');
      return;
    }
    if (session.hostPeerId != peer.id) {
      _setState(() =>
          _error = '登录会话与所选主机不一致，请先登录所选主机对应的袋子');
      return;
    }
    final rawEndpoint = (route == AppEchoRoute.lan
            ? _lanEndpoint.text
            : _relayEndpoint.text)
        .trim();
    if (rawEndpoint.isEmpty) {
      _setState(() => _error = route == AppEchoRoute.lan
          ? '局域网 endpoint 为空'
          : '本机 CLI 没有中继链路：所选主机没有 channel endpoint，无法经中继测量');
      return;
    }
    final endpoint = route == AppEchoRoute.relay
        ? dialableChannelUrl(rawEndpoint)
        : rawEndpoint;
    _setState(() {
      _running = true;
      _error = null;
      _status = '${route.label}：连接 $endpoint …';
    });
    final pause = widget.pauseReconnect ??
        PeerConnectionManager.instance.pauseAutoReconnect;
    final resume = widget.resumeReconnect ??
        PeerConnectionManager.instance.resumeAutoReconnect;
    try {
      // 独占一条连接：暂停该主机的后台自动重连，避免第二条连接与 manager 互踢。
      pause(peer.id);
      final connection = widget.connectionFactory != null
          ? widget.connectionFactory!(peer)
          : PeerConnection(peer: peer);
      _connection = connection;
      await connection.connectViaWebSocket(endpoint);
      if (!mounted) return;
      _setState(() => _status = '${route.label}：跑 ${widget.count} 次 echo …');
      Future<bool> sendFrame(Map<String, dynamic> frame) async {
        await connection.sendControl(frame);
        return true;
      }

      final factory = widget.probeFactory;
      final probe = factory != null
          ? factory(sendFrame, connection.control)
          : AppFrameEchoProbe(send: sendFrame, control: connection.control);
      _probe = probe;
      final report = await probe.run(route: route, count: widget.count);
      if (!mounted) return;
      _setState(() {
        if (route == AppEchoRoute.lan) {
          _lanReport = report;
        } else {
          _relayReport = report;
        }
        _status = report.complete
            ? '${route.label} 完成'
            : '${route.label} 未跑满，结果未达标';
      });
      // 真机测量结果带回来的唯一通道：复制按钮 + 这一行日志。
      debugPrint('APP_ECHO_REPORT ${jsonEncode(report.toJson())}');
    } catch (err) {
      _setState(() {
        _error = '$err';
        _status = '${route.label} 失败';
      });
    } finally {
      // 异常安全：close() 抛错也不能跳过 resume（否则该 host 永久留在暂停
      // 集合里，主连接再也不自动重连）；resume 抛错也不能让按钮永久禁用。
      try {
        final connection = _connection;
        _connection = null;
        _probe = null;
        if (connection != null) {
          await connection.close();
        }
      } finally {
        try {
          await resume(peer.id, peer);
        } finally {
          _setState(() => _running = false);
        }
      }
    }
  }

  void _stop() {
    _probe?.cancel();
    final connection = _connection;
    if (connection != null) unawaited(connection.close());
    _setState(() => _status = '已请求停止，正在收尾…');
  }

  @override
  void dispose() {
    _probe?.cancel();
    _probe = null;
    final connection = _connection;
    _connection = null;
    if (connection != null) unawaited(connection.close());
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
          const SizedBox(height: 8),
          const Text(
            '测量期间与该主机的主连接会暂时中断，结束后自动恢复。',
            style: TextStyle(color: Colors.orange),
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
          if (_running) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _stop,
                icon: const Icon(Icons.stop),
                label: const Text('停止'),
              ),
            ),
          ],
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
    // 达标必须整轮跑满且零失败；199 次超时 + 1 次成功不能显示绿色。
    final met = report != null &&
        report.complete &&
        !report.p95.isNaN &&
        report.p95 < budgetMs;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('$title · p95 预算 < $budgetMs ms')),
                if (report != null)
                  Icon(
                    met ? Icons.check_circle : Icons.warning,
                    color: met ? Colors.green : Colors.orange,
                  ),
              ],
            ),
            if (report != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  met ? '达标' : '未达标',
                  style: TextStyle(
                    color: met ? Colors.green : Colors.orange,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            SelectableText(text),
            if (report != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => Clipboard.setData(
                    ClipboardData(text: jsonEncode(report.toJson())),
                  ),
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('复制结果'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

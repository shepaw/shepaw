import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../l10n/app_localizations.dart';
import '../../services/channel_tunnel_service.dart';
import '../../services/cli_host.dart';
import '../../utils/platform_utils.dart';
import '../models/paired_peer.dart';
import '../services/peer_pairing_service.dart';
import 'peer_pairing_confirm_screen.dart';

/// 超过这个长度就认为 payload 里带了设备名（或别的长字段），二维码需要放大。
///
/// 实测（`QrErrorCorrectLevel.M`）：不带名字 143 字节 → 49×49 模块；
/// 带 32 runes 的 CJK 名 437 字节 → 81×81。160 字节的普通名字仍是 53×53，
/// 与 240px 下的基线密度接近，不需要放大。
const int _longQrPayloadBytes = 200;

/// QR 的基准边长，也是短 payload 的固定边长（改动前就是这个值）。
const double _qrBaseSide = 240.0;

/// 长 payload 时允许放到的最大边长。
///
/// 取 400 是为了让最坏情况（32 runes 名字 → 最长 89×89 模块）的模块尺寸回到
/// 不带名字时的基线（240/49 ≈ 4.9 px）。320 只能恢复到 ~3.6 px，仍明显更密。
/// 窄屏上会被可用宽度压回去 —— 那是屏幕宽度的硬限，放大解决不了。
const double _qrMaxSide = 400.0;

/// Container 的左右内边距之和 —— 可用宽度要扣掉它才是 QR 能占的宽度。
const double _qrContainerPadding = 32.0;

/// 按 payload 字节数与可用宽度算出二维码边长。
///
/// 抽成纯函数是为了能单测：`PeerQrDisplayScreen` 的 initState 会直接调用真实
/// 单例服务，不适合在 widget test 里渲染。
double qrSideFor({required int payloadBytes, required double availableWidth}) {
  if (payloadBytes <= _longQrPayloadBytes) return _qrBaseSide;
  final available = availableWidth - _qrContainerPadding;
  if (available < _qrBaseSide) return _qrBaseSide; // 窄屏保持旧行为
  return available < _qrMaxSide ? available : _qrMaxSide;
}

/// 展示自己的配对 QR 码（Responder 侧）
class PeerQrDisplayScreen extends StatefulWidget {
  final void Function(PairedPeer peer)? onPaired;

  const PeerQrDisplayScreen({super.key, this.onPaired});

  @override
  State<PeerQrDisplayScreen> createState() => _PeerQrDisplayScreenState();
}

class _PeerQrDisplayScreenState extends State<PeerQrDisplayScreen> {
  String? _qrData;
  String? _pairingCode;
  String? _error;
  bool _loading = true;

  /// 桌面端展示的是 Hub 的配对链接，本进程没有 Responder 会话。
  bool _hubLink = false;
  StreamSubscription? _requestSub;

  // ── Channel 外网配置相关 ──────────────────────────────────────────────
  bool _channelEnabled = false;
  ChannelTunnelConfig? _channelConfig;
  TunnelStatus _tunnelStatus = TunnelStatus.idle;
  bool _showConfigForm = false;
  StreamSubscription? _tunnelStatusSub;

  // 配置表单
  final _serverUrlController = TextEditingController();
  final _channelIdController = TextEditingController();
  final _secretController = TextEditingController();
  String? _configError;

  @override
  void initState() {
    super.initState();
    _initChannelState();
    _startPairing();
  }

  @override
  void dispose() {
    _requestSub?.cancel();
    _tunnelStatusSub?.cancel();
    _serverUrlController.dispose();
    _channelIdController.dispose();
    _secretController.dispose();
    // 离开「它连我」就作废这个配对码。
    //
    // 代价：TabView 切走会触发 dispose，切回来 `initState` 重新 `_startPairing()`
    // —— 也就是「切走再切回 = 换一个新码」。原本就是 5 分钟 TTL，这个代价可以接受；
    // 换来的是不再把 Responder 会话留在后台：`PeerPairingService` 是单会话的，
    // 残存的 Responder 会被随后在「我连它」发起的 `requestPairing` 直接冲掉，
    // 留着一个已经不响应的码比换一个码更糟。
    // Hub 链接没有本进程会话，cancel 会把别的配对流程一起清掉。
    if (!_hubLink) {
      PeerPairingService.instance.cancelPairing();
    }
    super.dispose();
  }

  /// 初始化 Channel 状态
  Future<void> _initChannelState() async {
    final tunnelService = ChannelTunnelService.instance;
    final config = await tunnelService.loadConfig();
    final status = tunnelService.currentStatus;

    if (mounted) {
      setState(() {
        _channelConfig = config;
        _tunnelStatus = status;
        // 如果 tunnel 已连接，默认开启开关
        _channelEnabled = status == TunnelStatus.connected;
      });
    }

    // 监听 tunnel 状态变化
    _tunnelStatusSub = tunnelService.statusStream.listen((status) {
      if (!mounted) return;
      final wasConnected = _tunnelStatus == TunnelStatus.connected;
      setState(() => _tunnelStatus = status);

      // 当状态从非 connected 变为 connected 时，重新生成 QR
      if (!wasConnected &&
          status == TunnelStatus.connected &&
          _channelEnabled) {
        _startPairing();
      }
    });
  }

  /// 切换 Channel 开关
  Future<void> _toggleChannel(bool enabled) async {
    setState(() => _channelEnabled = enabled);

    final tunnelService = ChannelTunnelService.instance;

    if (enabled) {
      if (_channelConfig != null) {
        // 已有配置，直接启动
        await tunnelService.startWithConfig(_channelConfig!);
        // 连接成功后 statusStream 会触发 QR 刷新
      } else {
        // 无配置，展开表单
        setState(() => _showConfigForm = true);
      }
    } else {
      // 关闭 Channel
      setState(() => _showConfigForm = false);
      await tunnelService.stop();
      // 重新生成仅含内网地址的 QR
      _startPairing();
    }
  }

  /// 展开配置表单，预填已有配置
  void _editConfig() {
    if (_channelConfig != null) {
      _serverUrlController.text = _channelConfig!.serverUrl;
      _channelIdController.text = _channelConfig!.channelId;
      _secretController.text = _channelConfig!.secret;
    }
    setState(() {
      _showConfigForm = true;
      _configError = null;
    });
  }

  /// 提交 Channel 配置
  Future<void> _submitConfig() async {
    final l10n = AppLocalizations.of(context);
    final serverUrl = _serverUrlController.text.trim();
    final channelId = _channelIdController.text.trim();
    final secret = _secretController.text.trim();

    if (serverUrl.isEmpty || channelId.isEmpty || secret.isEmpty) {
      setState(() => _configError = l10n.peerQr_fillAllFields);
      return;
    }

    setState(() => _configError = null);

    final config = ChannelTunnelConfig(
      serverUrl: serverUrl,
      channelId: channelId,
      secret: secret,
      autoConnect: true,
    );

    final tunnelService = ChannelTunnelService.instance;

    // 如果旧 tunnel 正在运行，先停止
    if (tunnelService.isRunning) {
      await tunnelService.stop();
    }

    await tunnelService.saveConfig(config);

    setState(() {
      _channelConfig = config;
      _showConfigForm = false;
    });

    await tunnelService.startWithConfig(config);
    // 连接成功后 statusStream 会触发 QR 刷新
  }

  /// 桌面端「它连我」展示 Hub 的配对链接。手机贴上后直接和主机握手。
  Future<void> _showHubLink(CliHostEndpoint cli) async {
    try {
      final link = await CliHost.mintShareLink(cli);
      final code = Uri.parse(link).queryParameters['code'] ?? '';
      if (!mounted) return;
      setState(() {
        _hubLink = true;
        _qrData = link;
        _pairingCode = code;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _hubLink = false;
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _startPairing() async {
    // 取消旧的监听，避免重复订阅导致多次弹窗
    _requestSub?.cancel();
    _requestSub = null;

    setState(() {
      _loading = true;
      _error = null;
    });

    if (isDesktopPlatform) {
      final cli = await CliHost.detect();
      if (cli != null) {
        await _showHubLink(cli);
        return;
      }
    }

    try {
      _hubLink = false;
      final qrData = await PeerPairingService.instance.startPairing();

      // 提取配对码（从 QR 数据中解析）
      final uri = Uri.parse(qrData);
      final code = uri.queryParameters['code'] ?? '';

      if (mounted) {
        setState(() {
          _qrData = qrData;
          _pairingCode = code;
          _loading = false;
        });
      }

      // 监听配对请求（仅一个订阅）
      _requestSub = PeerPairingService.instance.incomingPairingRequests.listen(
        (request) async {
          if (!mounted) return;
          // 弹出确认对话框
          final peer = await PeerPairingConfirmScreen.show(context, request);
          if (peer != null) {
            widget.onPaired?.call(peer);
          } else {
            // 被拒绝或取消，重新开始配对
            _startPairing();
          }
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 48, color: colorScheme.error),
              const SizedBox(height: 16),
              Text(
                l10n.peerQr_cannotStart,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _startPairing,
                icon: const Icon(Icons.refresh),
                label: Text(l10n.common_retry),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          const SizedBox(height: 16),
          Text(
            l10n.peerQr_scanHint,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 24),

          // QR 码
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.1),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            // 带设备名的 payload 会明显变长：CJK 在 query 里每个字占 9 个 ASCII
            // 字节，32 runes 的中文名把总长从 ~143 推到 ~437，ECC M 下二维码从
            // 49×49 涨到 81×81 模块。固定 240 时模块只有 ~2.96 px（emoji 名 2.70），
            // 明显比不带名字时的 4.90 难扫，所以长 payload 时按可用宽度放大。
            // 短 payload 保持 240，渲染结果与改动前逐像素一致。
            child: LayoutBuilder(
              builder: (context, constraints) => QrImageView(
                data: _qrData!,
                version: QrVersions.auto,
                size: qrSideFor(
                  payloadBytes: _qrData!.length,
                  availableWidth: constraints.maxWidth,
                ),
                backgroundColor: Colors.white,
                errorCorrectionLevel: QrErrorCorrectLevel.M,
              ),
            ),
          ),

          const SizedBox(height: 24),

          // 配对码
          if (_pairingCode != null) ...[
            Text(
              l10n.peerQr_codeLabel,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 8),
            GestureDetector(
              onTap: () {
                Clipboard.setData(ClipboardData(text: _pairingCode!));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(l10n.peerQr_codeCopied)),
                );
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _pairingCode!,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontFamily: 'monospace',
                        letterSpacing: 4,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onPrimaryContainer,
                      ),
                ),
              ),
            ),
          ],

          const SizedBox(height: 12),

          // 复制配对链接（供对方在「我连它 → 粘贴链接或 Hub 地址」里手动粘贴）
          TextButton.icon(
            onPressed: () {
              final l10n = AppLocalizations.of(context);
              Clipboard.setData(ClipboardData(text: _qrData!));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(l10n.peerPairing_linkCopied)),
              );
            },
            icon: const Icon(Icons.link, size: 18),
            label: Text(AppLocalizations.of(context).peerPairing_copyLink),
          ),

          const SizedBox(height: 12),

          // ── Channel 外网配置卡片 ─────────────────────────────────────
          _buildChannelCard(context, colorScheme),

          const SizedBox(height: 24),

          // 状态提示
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                l10n.peerQr_waitingScan,
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),

          const SizedBox(height: 16),
          Text(
            l10n.peerQr_validFiveMin,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }

  // ── Channel 外网配置卡片 ────────────────────────────────────────────────

  Widget _buildChannelCard(BuildContext context, ColorScheme colorScheme) {
    final l10n = AppLocalizations.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _channelEnabled && _tunnelStatus == TunnelStatus.connected
              ? Colors.green.withValues(alpha: 0.5)
              : colorScheme.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 标题行 + 开关
          Row(
            children: [
              Icon(
                Icons.language,
                size: 20,
                color: _channelEnabled
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.peerQr_wanConnect,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
              Switch(
                value: _channelEnabled,
                onChanged: _toggleChannel,
              ),
            ],
          ),

          // 内容区域
          if (!_channelEnabled) ...[
            // 关闭状态：提示文案
            const SizedBox(height: 4),
            Text(
              l10n.peerQr_wanConnectHint,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
            ),
          ] else ...[
            // 开启状态：根据情况显示不同内容
            const SizedBox(height: 8),
            _buildChannelStatus(context, colorScheme, l10n),
          ],
        ],
      ),
    );
  }

  Widget _buildChannelStatus(
    BuildContext context,
    ColorScheme colorScheme,
    AppLocalizations l10n,
  ) {
    // 如果需要显示配置表单
    if (_showConfigForm) {
      return _buildConfigForm(context, colorScheme, l10n);
    }

    // 根据 tunnel 状态显示
    switch (_tunnelStatus) {
      case TunnelStatus.connected:
        // 获取当前 channel 端点用于展示
        String? endpoint;
        if (_channelConfig != null) {
          endpoint =
              ChannelTunnelService.instance.getPublicEndpoint(_channelConfig!);
          endpoint = endpoint?.replaceFirst('/acp/ws', '/peer/ws');
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.check_circle, size: 16, color: Colors.green[600]),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l10n.peerQr_channelConnected,
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.green[700],
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                // 编辑配置按钮
                GestureDetector(
                  onTap: _editConfig,
                  child: Icon(
                    Icons.edit_outlined,
                    size: 16,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (endpoint != null) ...[
              const SizedBox(height: 4),
              Text(
                endpoint,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 11,
                    ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        );

      case TunnelStatus.connecting:
        return Row(
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.orange[600],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              l10n.peerQr_channelConnecting,
              style: TextStyle(fontSize: 13, color: Colors.orange[700]),
            ),
          ],
        );

      case TunnelStatus.disconnected:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.cloud_off, size: 16, color: Colors.grey[500]),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l10n.peerQr_channelReconnecting,
                    style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                  ),
                ),
                GestureDetector(
                  onTap: _editConfig,
                  child: Text(
                    l10n.peerQr_editConfig,
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        );

      case TunnelStatus.error:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.error_outline, size: 16, color: Colors.red[600]),
                const SizedBox(width: 6),
                Text(
                  l10n.peerQr_connectFailed,
                  style: TextStyle(fontSize: 13, color: Colors.red[700]),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      if (_channelConfig != null) {
                        await ChannelTunnelService.instance
                            .startWithConfig(_channelConfig!);
                      }
                    },
                    icon: const Icon(Icons.refresh, size: 16),
                    label: Text(l10n.common_retry),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _editConfig,
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: Text(l10n.peerQr_editConfig),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
              ],
            ),
          ],
        );

      case TunnelStatus.idle:
        // 已开启但状态为 idle，说明正在启动中
        if (_channelConfig != null) {
          return Row(
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.orange[600],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                l10n.peerQr_starting,
                style: TextStyle(fontSize: 13, color: Colors.orange[700]),
              ),
            ],
          );
        }
        // 无配置，不应该到这里（应该显示表单）
        return const SizedBox.shrink();
    }
  }

  Widget _buildConfigForm(
    BuildContext context,
    ColorScheme colorScheme,
    AppLocalizations l10n,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.peerQr_configureChannel,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _serverUrlController,
          decoration: InputDecoration(
            labelText: l10n.peerQr_serverUrl,
            hintText: 'https://channel.example.com',
            border: const OutlineInputBorder(),
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
          style: const TextStyle(fontSize: 14),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _channelIdController,
          decoration: InputDecoration(
            labelText: l10n.peerQr_channelId,
            hintText: l10n.peerQr_channelIdHint,
            border: const OutlineInputBorder(),
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
          style: const TextStyle(fontSize: 14),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _secretController,
          decoration: InputDecoration(
            labelText: l10n.peerQr_secret,
            hintText: l10n.peerQr_signingKeyHint,
            border: const OutlineInputBorder(),
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
          obscureText: true,
          style: const TextStyle(fontSize: 14),
        ),
        if (_configError != null) ...[
          const SizedBox(height: 8),
          Text(
            _configError!,
            style: TextStyle(fontSize: 12, color: colorScheme.error),
          ),
        ],
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _submitConfig,
            icon: const Icon(Icons.cloud_done, size: 18),
            label: Text(l10n.common_connect),
          ),
        ),
      ],
    );
  }
}

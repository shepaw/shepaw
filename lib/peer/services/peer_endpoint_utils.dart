/// Peer 本地端点比较 / 学习的纯函数工具。
///
/// 桌面 App 与本机 Nexuspouch 常共享同一局域网 IP、但端口不同。
/// 防自连必须按「本机监听的 host:port」判断，不能 ban 整个本机 IP。
library;

/// 桌面 App 自己的 Peer 口。Hub 避开它，默认用 [kHubPeerDefaultPort]。
const int kAppPeerDefaultPort = 18792;

/// Hub 默认 Peer 端口（与 agent-hub `DEFAULT_PEER_PORT` 对齐）。
const int kHubPeerDefaultPort = 18793;

/// Hub 默认口被占后顺延的扫描上限（含）。再往后几乎只是异常堆积。
const int kHubPeerScanPortEnd = 18799;

/// 把局域网 host 写成 `ws://` 可用的形式（IPv6 加方括号）。
String formatLanWsHost(String host) {
  if (host.contains(':') && !host.startsWith('[')) return '[$host]';
  return host;
}

/// 从 `ws://host:port/path` 取出端口；解析失败返回 null。
int? peerEndpointPort(String? endpoint) {
  if (endpoint == null || endpoint.isEmpty) return null;
  try {
    final uri = Uri.parse(endpoint);
    if (uri.hasPort) return uri.port;
    if (uri.scheme == 'wss' || uri.scheme == 'https') return 443;
    if (uri.scheme == 'ws' || uri.scheme == 'http') return 80;
    return null;
  } catch (_) {
    return null;
  }
}

/// 同一局域网 IP 上 Hub 可能迁到的 Peer URL（已试端口跳过）。
///
/// Hub 默认 18793，被占后 18794…。18792 由 App 先单独试，不放进这里。
List<String> lanPeerScanEndpoints({
  required String lanHost,
  Set<int> skipPorts = const {},
  int startPort = kHubPeerDefaultPort,
  int endPort = kHubPeerScanPortEnd,
  String path = '/peer/ws',
}) {
  if (lanHost.isEmpty || endPort < startPort) return const [];
  final host = formatLanWsHost(lanHost);
  final normalizedPath = path.startsWith('/') ? path : '/$path';
  final urls = <String>[];
  for (var port = startPort; port <= endPort; port++) {
    if (skipPorts.contains(port)) continue;
    urls.add('ws://$host:$port$normalizedPath');
  }
  return urls;
}

/// 两个 IPv4 是否同属一个 /24（家用 Wi-Fi 的默认网段）。
bool isSameIpv4Slash24(String a, String b) {
  final pa = parseIpv4Octets(a);
  final pb = parseIpv4Octets(b);
  if (pa == null || pb == null) return false;
  return pa[0] == pb[0] && pa[1] == pb[1] && pa[2] == pb[2];
}

/// 解析点分 IPv4；IPv6 / 主机名返回 null。
List<int>? parseIpv4Octets(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return null;
  final out = <int>[];
  for (final part in parts) {
    final n = int.tryParse(part, radix: 10);
    if (n == null || n < 0 || n > 255) return null;
    if (part.length > 1 && part.startsWith('0')) return null;
    out.add(n);
  }
  return out;
}

/// 本机是否像在对端局域网里：任一本地 IPv4 与对端同 /24（或就是同一地址）。
///
/// 蜂窝 / 其它 Wi-Fi 上本地是 10.x、100.64.x 或另一段 192.168.x，
/// 对端仍是家里的 192.168.31.x → 返回 false，应跳过 LAN 直连去走 Channel。
bool canReachLanPeer({
  required String? peerLanHost,
  required Iterable<String> localIpv4s,
}) {
  if (peerLanHost == null || peerLanHost.isEmpty) return false;
  for (final local in localIpv4s) {
    if (local == peerLanHost || isSameIpv4Slash24(local, peerLanHost)) {
      return true;
    }
  }
  return false;
}

/// `ws://` 地址里的 host。解析不了就返回 null。
String? endpointHost(String? endpoint) {
  if (endpoint == null || endpoint.trim().isEmpty) return null;
  try {
    final host = Uri.parse(endpoint.trim()).host.trim();
    return host.isEmpty ? null : host;
  } catch (_) {
    return null;
  }
}

/// 这个 host 只有在同一局域网里才拨得通。
///
/// 私网、运营商级 NAT、链路本地和回环都算。公网 IPv4 和普通域名不算：
/// 云主机的公网地址不在本机网卡上，但外网可以直接连，不需要隧道。
bool isLanOnlyHost(String host) {
  final lower = host.trim().toLowerCase();
  if (lower.isEmpty || lower == 'localhost') return true;
  final v4 = parseIpv4Octets(lower);
  if (v4 != null) {
    final a = v4[0];
    final b = v4[1];
    if (a == 0 || a == 10 || a == 127) return true;
    if (a == 100 && b >= 64 && b <= 127) return true;
    if (a == 169 && b == 254) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 192 && b == 168) return true;
    if (a >= 224) return true;
    return false;
  }
  if (lower.contains(':')) {
    if (lower == '::1') return true;
    final first = int.tryParse(lower.split(':').first, radix: 16);
    if (first == null) return false;
    if (first >= 0xfe80 && first <= 0xfebf) return true;
    if (first >= 0xfc00 && first <= 0xfdff) return true;
    return false;
  }
  return false;
}

/// 已保存的直连地址现在该不该拨。
///
/// 私网地址只在本机和它同一段时才拨，免得每个 192.168 空等再去试隧道。
/// 公网地址不看网段：云主机就是这条路，没有隧道也要拨。
bool shouldDialStoredDirect(String? endpoint, {required bool onPeerLan}) {
  if (endpoint == null || endpoint.trim().isEmpty) return false;
  if (onPeerLan) return true;
  final host = endpointHost(endpoint);
  if (host == null) return false;
  if (host == '127.0.0.1' || host == 'localhost' || host == '::1') return true;
  return !isLanOnlyHost(host);
}

/// 配对成功后要记住的直连地址。
///
/// 刚连上的公网地址、加入链接里的公网地址，优先于 Hub 报回来的网卡内网地址。
/// 三边都是内网时，仍用 Hub 报的那个（同一局域网里的客户端靠它）。
String? directEndpointToRemember({
  String? dialedDirect,
  String? hubAdvertised,
  String? linkDirect,
}) {
  String? clean(String? value) {
    final text = value?.trim() ?? '';
    return text.isEmpty ? null : text;
  }

  bool routable(String? endpoint) {
    final host = endpointHost(endpoint);
    return host != null && !isLanOnlyHost(host);
  }

  final dialed = clean(dialedDirect);
  final link = clean(linkDirect);
  final advertised = clean(hubAdvertised);
  if (routable(dialed)) return dialed;
  if (routable(link)) return link;
  if (routable(advertised)) return advertised;
  return advertised ?? dialed ?? link;
}

/// 学到的新地址能不能盖掉已经记下的直连地址。
///
/// 公网地址不被 Hub 随后报来的内网地址盖掉，否则云主机下次重连又会走丢。
bool shouldReplaceLocalEndpoint(String? existing, String? learned) {
  final next = learned?.trim() ?? '';
  if (next.isEmpty) return false;
  final current = existing?.trim() ?? '';
  if (current.isEmpty) return true;
  if (current == next) return false;
  final currentHost = endpointHost(current);
  final nextHost = endpointHost(next);
  if (currentHost != null &&
      nextHost != null &&
      !isLanOnlyHost(currentHost) &&
      isLanOnlyHost(nextHost)) {
    return false;
  }
  return true;
}

/// 判断 [endpoint] 是否指向本机当前 PeerLocalServer 监听地址。
///
/// [ownHost]/[ownPort] 为 `PeerLocalServer.address` / `.port`。
/// 同 IP 不同端口（本机 Nexuspouch）返回 false。
bool isOwnLocalEndpoint(
  String? endpoint, {
  required String? ownHost,
  required int? ownPort,
}) {
  if (endpoint == null || endpoint.isEmpty) return false;
  if (ownHost == null || ownHost.isEmpty || ownPort == null) return false;
  try {
    final uri = Uri.parse(endpoint);
    final host = uri.host;
    if (host.isEmpty) return false;
    final port = uri.hasPort ? uri.port : 80;
    if (port != ownPort) return false;
    if (host == ownHost) return true;
    // 本机 loopback 打到自己的监听端口也算自连
    if (host == '127.0.0.1' || host == 'localhost' || host == '::1') {
      return true;
    }
    return false;
  } catch (_) {
    return false;
  }
}

/// 根据入站 TCP 来源 IP 推导应写入的 localEndpoint。
///
/// - 已有 endpoint：只刷新 host，保留 port / path（避免把 Nexuspouch 端口盖成 18792）
/// - 无 endpoint：退回 `ws://ip:defaultPort/peer/ws`
/// - 结果若等于本机监听端点则返回 null（不学习）
String? learnLocalEndpointFromRemoteAddress({
  required String remoteAddress,
  String? existingLocalEndpoint,
  required int defaultPort,
  String? ownHost,
  int? ownPort,
}) {
  if (remoteAddress.isEmpty) return null;

  final host = remoteAddress.contains(':') && !remoteAddress.startsWith('[')
      ? '[$remoteAddress]'
      : remoteAddress;

  String candidate;
  final existing = existingLocalEndpoint;
  if (existing != null && existing.isNotEmpty) {
    try {
      final uri = Uri.parse(existing);
      final port = uri.hasPort ? uri.port : defaultPort;
      final path = uri.path.isEmpty ? '/peer/ws' : uri.path;
      candidate = 'ws://$host:$port$path';
    } catch (_) {
      candidate = 'ws://$host:$defaultPort/peer/ws';
    }
  } else {
    candidate = 'ws://$host:$defaultPort/peer/ws';
  }

  if (isOwnLocalEndpoint(candidate, ownHost: ownHost, ownPort: ownPort)) {
    return null;
  }
  if (candidate == existingLocalEndpoint) return null;
  return candidate;
}

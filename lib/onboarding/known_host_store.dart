import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 这台设备连过的主机。登录页的下拉用这份名单，不靠当前这一次会话。
class KnownHost {
  const KnownHost({
    required this.peerId,
    required this.name,
    required this.local,
    required this.usedAtMs,
  });

  final String peerId;
  final String name;

  /// 主机就是这台电脑。
  final bool local;

  final int usedAtMs;

  KnownHost copyWith({
    String? name,
    bool? local,
    int? usedAtMs,
  }) {
    return KnownHost(
      peerId: peerId,
      name: name ?? this.name,
      local: local ?? this.local,
      usedAtMs: usedAtMs ?? this.usedAtMs,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': peerId,
        'name': name,
        'local': local,
        'used': usedAtMs,
      };

  static KnownHost? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = (raw['id'] as String?)?.trim() ?? '';
    if (id.isEmpty) return null;
    final used = raw['used'];
    return KnownHost(
      peerId: id,
      name: (raw['name'] as String?)?.trim() ?? '',
      local: raw['local'] == true,
      usedAtMs: used is int ? used : 0,
    );
  }
}

class KnownHostStore {
  static const key = 'known_hosts';

  static Future<List<KnownHost>> read() async {
    final prefs = await SharedPreferences.getInstance();
    return decode(prefs.getString(key));
  }

  /// 最近用过的排在前面。坏数据当成空名单。
  static List<KnownHost> decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final hosts = <KnownHost>[];
      for (final item in decoded) {
        final host = KnownHost.fromJson(item);
        if (host != null) hosts.add(host);
      }
      hosts.sort((a, b) => b.usedAtMs.compareTo(a.usedAtMs));
      return hosts;
    } catch (_) {
      return const [];
    }
  }

  /// 记下或更新一台主机，并把它放到名单最前。空名字不覆盖已有名字。
  ///
  /// 一旦标成本机，之后不会被一次远端记录抹掉。
  static Future<List<KnownHost>> remember({
    required String peerId,
    required String name,
    required bool local,
    int? usedAtMs,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final id = peerId.trim();
    final current = decode(prefs.getString(key));
    if (id.isEmpty) return current;
    final now = usedAtMs ?? DateTime.now().millisecondsSinceEpoch;
    final next = <KnownHost>[];
    var found = false;
    for (final host in current) {
      if (host.peerId != id) {
        next.add(host);
        continue;
      }
      found = true;
      final trimmed = name.trim();
      next.add(
        host.copyWith(
          name: trimmed.isEmpty ? host.name : trimmed,
          local: host.local || local,
          usedAtMs: now,
        ),
      );
    }
    if (!found) {
      next.add(
        KnownHost(
          peerId: id,
          name: name.trim(),
          local: local,
          usedAtMs: now,
        ),
      );
    }
    next.sort((a, b) => b.usedAtMs.compareTo(a.usedAtMs));
    await prefs.setString(
      key,
      jsonEncode(next.map((host) => host.toJson()).toList()),
    );
    return next;
  }

  /// 最近一次选中的主机。没有名单时返回 null。
  static Future<String?> lastSelectedId() async {
    final hosts = await read();
    if (hosts.isEmpty) return null;
    return hosts.first.peerId;
  }
}

enum HostMenuKind { host, thisComputer, connect }

/// 登录页下拉里的一行。
class HostMenuEntry {
  const HostMenuEntry.host(this.host) : kind = HostMenuKind.host;

  const HostMenuEntry.thisComputer()
      : kind = HostMenuKind.thisComputer,
        host = null;

  const HostMenuEntry.connect()
      : kind = HostMenuKind.connect,
        host = null;

  final HostMenuKind kind;
  final KnownHost? host;
}

/// 记过的主机，再加上「去连接」。桌面还没把本机当过主机时，补一行「这台电脑」。
List<HostMenuEntry> hostMenuEntries({
  required List<KnownHost> hosts,
  required bool offerThisComputer,
}) {
  return <HostMenuEntry>[
    for (final host in hosts) HostMenuEntry.host(host),
    if (offerThisComputer) const HostMenuEntry.thisComputer(),
    const HostMenuEntry.connect(),
  ];
}

bool offerThisComputer({
  required bool isDesktop,
  required List<KnownHost> hosts,
}) {
  return isDesktop && !hosts.any((host) => host.local);
}

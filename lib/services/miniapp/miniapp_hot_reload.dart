/// P1-3 草稿热更新：`app_event: draft_changed` / `diagnostics` 的解析。
///
/// 帧里带的是主机编译好的全量树（`pages` / `actions` 与 `render` 结果同形），
/// 手机不再发一次 `render` 往返；`sent_at_ms` 让开发者模式能量出
/// 「作者写入 → 事件到达手机」这一段耗时（§10.2 的延迟预算）。
library;

import '../../peer/models/app_frames.dart';
import 'miniapp_runtime_types.dart';

enum MiniAppHotReloadKind { draftChanged, diagnostics }

class MiniAppHotReloadEvent {
  const MiniAppHotReloadEvent({
    required this.kind,
    required this.appId,
    required this.draftId,
    required this.payload,
    required this.receivedAtMs,
    this.draftRevision,
    this.lastGoodRevision,
    this.snapshotId,
    this.sentAtMs,
  });

  final MiniAppHotReloadKind kind;
  final String appId;
  final String draftId;
  final Map<String, Object?> payload;
  final int receivedAtMs;
  final int? draftRevision;
  final int? lastGoodRevision;
  final String? snapshotId;
  final int? sentAtMs;

  /// 主机→手机的链路耗时。两端时钟可能不完全同步，负数按 0 处理。
  int? get latencyMs {
    final sent = sentAtMs;
    if (sent == null) return null;
    final diff = receivedAtMs - sent;
    // 两端时钟不同步时不能显示一个看似真实的巨大延迟。
    if (diff < 0 || diff > 60000) return null;
    return diff;
  }

  bool get isDraftChanged => kind == MiniAppHotReloadKind.draftChanged;

  Map<String, MiniAppPageDef> get pages =>
      parseHotReloadPages(payload['pages']);

  Map<String, MiniAppActionDef> get actions =>
      parseHotReloadActions(payload['actions']);

  List<Map<String, Object?>> get diagnostics =>
      parseHotReloadDiagnostics(payload['diagnostics']);
}

/// 不是本应用 / 本草稿的事件一律忽略；形状不对的帧不抛异常，避免一条
/// 坏帧把整个预览页搞崩。
MiniAppHotReloadEvent? parseMiniAppHotReloadEvent(
  Object? raw, {
  String? appId,
  String? draftId,
}) {
  if (raw is! Map) return null;
  final frame = Map<String, Object?>.from(raw);
  if (frame['type'] != AppFrameType.appEvent.wireName) return null;
  final event = frame['event'];
  if (event != kAppEventDraftChanged && event != kAppEventDiagnostics) {
    return null;
  }
  // 严格匹配：缺标识 / 空标识 / 别的草稿一律不认，避免别的设备或伪造
  // 广播帧把任意页面树塞进当前预览。
  if (appId == null || appId.isEmpty || draftId == null || draftId.isEmpty) {
    return null;
  }
  final frameAppId = frame['app_id'];
  if (frameAppId is! String || frameAppId.isEmpty || frameAppId != appId) {
    return null;
  }
  final payload = frame['payload'];
  if (payload is! Map) return null;
  final body = asObjectMap(payload);
  final frameDraftId = body['draft_id'];
  if (frameDraftId is! String ||
      frameDraftId.isEmpty ||
      frameDraftId != draftId) {
    return null;
  }
  final now = DateTime.now().millisecondsSinceEpoch;
  return MiniAppHotReloadEvent(
    kind: event == kAppEventDraftChanged
        ? MiniAppHotReloadKind.draftChanged
        : MiniAppHotReloadKind.diagnostics,
    appId: frameAppId,
    draftId: frameDraftId,
    payload: body,
    receivedAtMs: now,
    draftRevision: asInt(body['draft_revision']),
    lastGoodRevision: asInt(body['last_good_revision']),
    snapshotId:
        body['snapshot_id'] is String ? body['snapshot_id']! as String : null,
    sentAtMs: asInt(body['sent_at_ms']),
  );
}

Map<String, MiniAppPageDef> parseHotReloadPages(Object? raw) {
  if (raw is! Map) return <String, MiniAppPageDef>{};
  final out = <String, MiniAppPageDef>{};
  raw.forEach((key, value) {
    if (value is Map) {
      out[key.toString()] = MiniAppPageDef.fromJson(asObjectMap(value));
    }
  });
  return out;
}

Map<String, MiniAppActionDef> parseHotReloadActions(Object? raw) {
  if (raw is! Map) return <String, MiniAppActionDef>{};
  final out = <String, MiniAppActionDef>{};
  raw.forEach((key, value) {
    if (value is Map) {
      out[key.toString()] = MiniAppActionDef.fromJson(asObjectMap(value));
    }
  });
  return out;
}

List<Map<String, Object?>> parseHotReloadDiagnostics(Object? raw) {
  if (raw is! List) return <Map<String, Object?>>[];
  return raw.whereType<Map>().map(asObjectMap).toList(growable: false);
}

Map<String, Object?> asObjectMap(Object? value) {
  if (value is! Map) return <String, Object?>{};
  return value.map<String, Object?>(
    (key, item) => MapEntry(key.toString(), item),
  );
}

int? asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return null;
}

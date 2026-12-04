/// P1-3 草稿热更新：`app_event: draft_changed` / `diagnostics` 的解析。
///
/// 帧里带的是主机编译好的全量树（`pages` / `actions` 与 `render` 结果同形），
/// 手机不再发一次 `render` 往返；`sent_at_ms` 让开发者模式能量出
/// 「作者写入 → 事件到达手机」这一段耗时（§10.2 的延迟预算）。
/// A4 又补了「到可见」一档：终点是应用新树并 paint 完成，见 [paintedAtMs]。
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
    this.paintedAtMs,
  });

  final MiniAppHotReloadKind kind;
  final String appId;
  final String draftId;
  final Map<String, Object?> payload;

  /// 帧解析时刻（主机→手机的 [latencyMs] 终点），不是 paint 完成时刻。
  final int receivedAtMs;

  /// 主机构造 `draft_changed` payload 的时刻；不是 WS 真正 send 的时刻，
  /// 主机侧目前仍有这一段口径差，真机复测时要把两端时钟对齐。
  final int? sentAtMs;

  /// 应用新树并 `notifyListeners()` 后，下一帧 `addPostFrameCallback`
  /// 里取到的 paint 完成时刻（epoch ms）。只在 `draft_changed` 成功应用后
  /// 由消费方通过 [copyWith] 补上；`diagnostics` 不换树，永远不填。
  ///
  /// 测量窗口：起点 = [sentAtMs]，终点 = [paintedAtMs]；包含帧解析、
  /// 树应用、`requires_render` 额外一次 `render` RTT 和一次 paint。
  /// 排除：应用失败、诊断事件、与本次新树无关的后续帧。
  final int? paintedAtMs;
  final int? draftRevision;
  final int? lastGoodRevision;
  final String? snapshotId;

  /// 主机→手机的链路耗时（帧解析终点）。两端时钟可能不完全同步，
  /// 负数或超过 60s 一律不可信；不要拿它冒充「到可见」延迟。
  int? get latencyMs => _trustedElapsed(sentAtMs, receivedAtMs);

  /// 端到端可见延迟：paint 完成 − 主机 payload 构造。帧解析/树应用/
  /// `requires_render` 的 RTT 都在这个窗口里。沿用 [latencyMs] 的
  /// 负数与 >60000 保护；缺 `sent_at_ms` 或还没 paint 时返回 null。
  int? get visibleLatencyMs => _trustedElapsed(sentAtMs, paintedAtMs);

  bool get isDraftChanged => kind == MiniAppHotReloadKind.draftChanged;

  /// 保留 const 构造与既有字段：paint 时间戳由 post-frame 回调补写，
  /// 不改动原事件，也不会让旧调用方多传一个必填参数。
  MiniAppHotReloadEvent copyWith({int? paintedAtMs}) {
    return MiniAppHotReloadEvent(
      kind: kind,
      appId: appId,
      draftId: draftId,
      payload: payload,
      receivedAtMs: receivedAtMs,
      draftRevision: draftRevision,
      lastGoodRevision: lastGoodRevision,
      snapshotId: snapshotId,
      sentAtMs: sentAtMs,
      paintedAtMs: paintedAtMs ?? this.paintedAtMs,
    );
  }

  Map<String, MiniAppPageDef> get pages =>
      parseHotReloadPages(payload['pages']);

  Map<String, MiniAppActionDef> get actions =>
      parseHotReloadActions(payload['actions']);

  List<Map<String, Object?>> get diagnostics =>
      parseHotReloadDiagnostics(payload['diagnostics']);
}

/// 两端时钟不同步 / 事件滞留过久时不显示看似真实的巨大延迟。
int? _trustedElapsed(int? startMs, int? endMs) {
  if (startMs == null || endMs == null) return null;
  final diff = endMs - startMs;
  if (diff < 0 || diff > 60000) return null;
  return diff;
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
  // 复审 5：入站控制帧没有走 parseAppFrame，热更新帧同样要拒绝顶层
  // 凭据类键（只查对象 + 顶层 denylist，不加键白名单 / 16 KiB 上限）。
  if (validateAppEventPayload(payload) != null) return null;
  final body = asObjectMap(payload);
  final frameDraftId = body['draft_id'];
  if (frameDraftId is! String ||
      frameDraftId.isEmpty ||
      frameDraftId != draftId) {
    return null;
  }
  // 主机每条 draft_changed / diagnostics 都带 draft_revision；P15-1 工作区
  // 校验失败的 diagnostics 例外，只带 workspace_revision（单调计数器）。
  // 缺字段 / 浮点 / 类型不对的帧一律不认：否则一条迟到的旧树帧可以绕过
  // 单调递增校验，把已经显示的新树悄悄换回旧版本。
  final rawRevision = event == kAppEventDiagnostics &&
          body['draft_revision'] == null &&
          body['workspace_revision'] is int
      ? body['workspace_revision']
      : body['draft_revision'];
  final draftRevision = rawRevision is int ? rawRevision : null;
  if (draftRevision == null || draftRevision < 0) return null;
  // receivedAtMs 只是帧解析时刻；paint 完成时刻要等应用新树后的
  // addPostFrameCallback，由预览页补进事件副本（见 MiniAppHostScreen）。
  final now = DateTime.now().millisecondsSinceEpoch;
  return MiniAppHotReloadEvent(
    kind: event == kAppEventDraftChanged
        ? MiniAppHotReloadKind.draftChanged
        : MiniAppHotReloadKind.diagnostics,
    appId: frameAppId,
    draftId: frameDraftId,
    payload: body,
    receivedAtMs: now,
    draftRevision: draftRevision,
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

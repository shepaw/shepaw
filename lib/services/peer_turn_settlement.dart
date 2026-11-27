/// 主机终态 → 本机 DM 在途任务收口的纯逻辑。
///
/// 背景：主机 `session.state idle` 是 durable 的（`events_sync` 回放 /
/// `session_snapshot_resp` 全量对账都会送到），但 `agent_done` /
/// `pouch_turn_event kind=done` 只走 live 总线。断线时 live 终态帧丢了，
/// App 里那条等 `sendChat` / `forwardDm` Future 返回的 `ActiveTask` 就永远
/// 不会 complete：抽屉/主页一直显示「对方正在输入...」，前台服务的引用计数
/// 也归不了零，Android 状态栏图标不消失，只有杀进程才清掉。
///
/// **判据只认主机明确宣告的终态，不猜时间。** 主机 `session_runtime.rs` 每次
/// `finish_epoch` 都会 `publish_session_state` 一帧 `session.state`，帧里的
/// `last_terminal.turn_id` 就是刚结束那一轮的 `request_id`（App 发出
/// `agent_chat` 时写进 `ActiveTask.metadata['request_id']` 的那个 id）。
/// 用「信号到达本机时刻 − 任务创建时刻」当门槛有两个致命漏洞：
/// - 回放 6 小时前的旧 idle 时，用户刚发的下一轮也会被当成陈旧任务收掉，
///   随后 chunk 失去 ActiveTask 承载，气泡不出字；
/// - 主机还没受理（大附件上传 / 离线发送）时本地就已经建了任务，任何晚到的
///   idle 都会把它摘掉。
/// 按 turn_id 认领则与回放顺序、跨设备时钟、回合时长、任务年龄全部无关。
library;

import '../peer/services/peer_agent_client_service.dart'
    show kSyncedPeerSessionPrefix, samePeerRecoveryChannel;
import '../peer/services/peer_turn_recovery.dart' show PeerTurnRecoveryPhase;
import '../peer/services/session_runtime_mirror.dart' show HostIdleSignal;
import 'task/task_models.dart';

/// 跨设备时钟余量。只用于「主机时钟快到未来时整批作废」；不参与任何
/// 「任务是不是陈旧」的判定。
const int kHostClockSkewMs = 15 * 1000;

/// 复位兜底要求的静默期：任务创建后、以及最近一次入站帧之后都必须超过它。
/// 全部用本机时钟，不与主机 `at` 比较（跨设备偏差不可控）。
const int kHostIdleQuietMs = 10 * 1000;

/// 孤儿兜底的静默期。主机没给任何会话状态时，只收「已经长时间没有任何
/// 入站帧」的残留任务：5 分钟远大于附件上传 / 重连等待，又远小于原 bug
/// 那种永久挂死。仅用在追平边界（onCaughtUp），不是逐帧判断。
const int kOrphanDmTaskQuietMs = 5 * 60 * 1000;


/// 拆 `agent:<agentId>:<sessionId>`。
///
/// 必须按 **agentId 之后的第一个**冒号切：主机 `session_queue.rs::split_agent_key`
/// 用 `strip_prefix("agent:")?.split_once(':')`，sessionId 本身允许带冒号
/// （例如 `group:g1:s1`）。用 `lastIndexOf(':')` 会把 sid 截成最后一段，
/// 整批会话匹配不上。不带 `agent:` 前缀时原样返回，agentId 为空。
({String agentId, String sessionId}) splitAgentSessionKey(String raw) {
  final text = raw.trim();
  if (!text.startsWith('agent:')) return (agentId: '', sessionId: text);
  final sep = text.indexOf(':', 'agent:'.length);
  if (sep < 0) return (agentId: '', sessionId: text);
  return (
    agentId: text.substring('agent:'.length, sep),
    sessionId: text.substring(sep + 1),
  );
}

/// 把主机会话键和本机频道都归一成裸远端 session id。
///
/// 主机侧三种写法：`agent:<agentId>:<...>`（session.state 的 session_key）、
/// `psess_<...>`（push 回合的 channel_id）、裸 sessionId；本机侧是
/// `psess_<...>` 同步壳或裸 id legacy 频道。
String barePeerSessionId(String raw) {
  final text = splitAgentSessionKey(raw).sessionId;
  if (text.startsWith(kSyncedPeerSessionPrefix)) {
    return text.substring(kSyncedPeerSessionPrefix.length);
  }
  return text;
}

/// [sessionKey] 与 [channelId] 是不是同一个主机会话。
///
/// 复用恢复票据那套口径（`samePeerRecoveryChannel`），避免再维护一份
/// `psess_` 剥离规则。裸 session id 可以是任意远端 id（`dm_…`、`sess-9`、
/// `group:g1:s1`），**不能**用 `dm_`/`flow_` 前缀白名单过滤——主机名单里的
/// 官方终端 / IDE 会话就是原样上送的。
///
/// 刻意**不**拿 `agent:<id>:` 里的 agentId 与 `ActiveTask.agentId` 核对：
/// 前者是上行 `agent_chat` 的 `remoteAgentId`，后者是本机 agent 行 id
/// （旧库是 `peeragent_<peer>_<remote>`、名册卡还可能是绑定行 id），
/// 两套 id 并不相等，直接比会把整批真实会话判成不匹配。sessionId 由主机
/// 分配、全局唯一，跨 agent 同名 sid 只存在于理论构造；这也与
/// `SessionRuntimeMirror.notifierForChannel` 按完整 sid 后缀匹配的口径一致。
bool hostSessionMatchesChannel(String sessionKey, String channelId) {
  final split = splitAgentSessionKey(sessionKey);
  if (split.sessionId.isEmpty) return false;
  return samePeerRecoveryChannel(barePeerSessionId(split.sessionId), channelId);
}

/// 取这条任务在主机侧的 request id。
///
/// live DM 由 `onRequestStarted` 经 `publishMetadata` 写入，冷启动 hydration
/// 由 `_prepareRestoredPeerTurn` 写 `rec.requestId`。两者都是主机
/// `session_queue::request_id(&message)` 认得的那个 id，也就是
/// `session.state.last_terminal.turn_id` 的取值域。
///
/// 没有这个字段就说明主机从未受理过这一轮（或根本不是主机回合，例如本地
/// ACP / 本地 LLM）。这种任务绝不能被主机 idle 收口：live 终态帧丢了也不该
/// 由 App 猜它结束。
String hostRequestIdOf(ActiveTask task) {
  final rid = task.metadata?['request_id'];
  return rid is String ? rid.trim() : '';
}

/// 主机 idle 信号能不能收掉这条在途任务。
///
/// 主路径是**精确认领**：`signal.terminalTurnIds` 里含本任务的 request id，
/// 说明主机明确宣告过这一轮已终态。与回放顺序、到达时刻、跨设备时钟、
/// 回合时长（<3 秒的短回合也照样能收）全部无关。
///
/// 唯一的兜底是 `signal.fromReset`（换 hub / 全量快照里没有该会话）：此时
/// 主机已经彻底不认识这个会话，可能拿不到逐帧终态帧。兜底要求
/// (1) 主机曾在 running/queue 里登记过这个 request id，排除「控制帧还没
/// 发出去」的本地任务；(2) 任务创建与最近一次入站帧都已静默超过
/// [kHostIdleQuietMs]，排除换 hub 瞬间刚发出的下一轮和仍在收 chunk 的回合。
/// 两段都是本机时钟，不与主机 `at` 比较。没有 request id 的任务一律不收。
bool hostIdleSettlesDmTask({
  required String channelId,
  required ActiveTask task,
  required HostIdleSignal signal,
  required int nowMs,
}) {
  if (!hostSessionMatchesChannel(signal.sessionKey, channelId)) return false;
  final requestId = hostRequestIdOf(task);
  if (requestId.isEmpty) return false;
  // 主机时钟快到未来（配置错误 / 跨设备偏差过大）时整批信号作废，避免把
  // 明显异常的一代状态当成权威。
  if (signal.atMs > 0 && signal.atMs > nowMs + kHostClockSkewMs) return false;
  if (signal.terminalTurnIds.contains(requestId)) return true;
  if (!signal.fromReset) return false;
  if (!signal.seenTurnIds.contains(requestId)) return false;
  return nowMs - task.startedAtMs >= kHostIdleQuietMs &&
      nowMs - task.lastActivityAtMs >= kHostIdleQuietMs;
}

/// 恢复票据只在「本地已经放弃这一轮」的相位收口；`recovering` 期间主机可能
/// 还在跑，收掉会让流式气泡提前断掉。
bool shouldSettleRecoveryPhase(PeerTurnRecoveryPhase phase) =>
    phase == PeerTurnRecoveryPhase.recovered ||
    phase == PeerTurnRecoveryPhase.failed ||
    phase == PeerTurnRecoveryPhase.cancelled;

/// 收口所有满足 `shouldSettle` 的 1:1 在途任务，返回**尝试收口**的条数。
///
/// 先收集再摘表，避免遍历过程中改 map；`release` 由组合根实现，必须同时
/// 刷 `typingAgentIds/typingChannelIds` 并释放前台服务引用计数。返回值只表示
/// 调用了多少次 `release`，不校验摘表结果（异常隔离在组合根那层）。
int settleTrackedDmTasks({
  required Map<String, ActiveTask> activeTasks,
  required bool Function(String channelId, ActiveTask task) shouldSettle,
  required void Function(String channelId, ActiveTask task) release,
}) {
  final keys = <String>[];
  for (final entry in activeTasks.entries) {
    final task = entry.value;
    if (task.isComplete) continue;
    if (shouldSettle(entry.key, task)) keys.add(entry.key);
  }
  var settled = 0;
  for (final channelId in keys) {
    final task = activeTasks[channelId];
    // release 可能已被别的路径抢先收掉，再判一次避免重复 release。
    if (task == null || task.isComplete) continue;
    release(channelId, task);
    settled++;
  }
  return settled;
}

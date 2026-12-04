# 诊断数据契约 v1（App / 主机共用）

目标：用户一键打包日志 → Agent 凭包内 ID 直接定位；日志不成为性能负担；有有效期与自动清理。

## 1. 结构化诊断事件（JSONL，一行一条）

两端都写同一种形状，落盘为 `diag_yyyy-MM-dd.jsonl`（UTF-8、追加写、批量刷盘）：

```json
{
  "v": 1,
  "ts": "2026-11-18T14:03:22.123Z",
  "level": "warn",
  "component": "app",
  "tag": "Flutter",
  "event": "flutter.framework_error",
  "message": "The paint transform cannot be reliably computed ...",
  "trace_id": "...",
  "request_id": "...",
  "channel_id": "...",
  "session_id": "...",
  "message_id": "...",
  "device_id": "...",
  "build_id": "app/1.2.3+45",
  "error": "...",
  "stack": "..."
}
```

字段约定：

| 字段 | 必填 | 说明 |
|---|---|---|
| `v` | 是 | 契约版本，固定 1 |
| `ts` | 是 | **UTC** ISO8601 毫秒，带 `Z`；禁止本地时间裸串 |
| `level` | 是 | `debug` / `info` / `warn` / `error` |
| `component` | 是 | `app` / `hub` / `engine` / `flow` / `peer` |
| `tag` | 否 | 原日志 tag |
| `event` | 是 | 稳定的点分事件名，用于按签名聚类（不含变量值） |
| `message` | 是 | 单行文本，最长 2 KiB；换行折叠为 `\n` |
| `trace_id` | 否 | App 侧已有（消息 metadata）；主机侧可空 |
| `request_id` | 否 | **= 主机 `turn_id` = `turns.json` 的 key**；最重要的 join key |
| `channel_id` / `session_id` / `message_id` | 否 | 定位用户可见的对话 |
| `device_id` / `build_id` | 否 | `build_id` 形如 `app/1.2.3+45` 或 `cli/0.x+<hash>`；用于判断修复是否生效 |
| `error` / `stack` | 否 | 截断到 4 KiB / 8 KiB |

**脱敏**（写入前、出包前各做一次）：匹配 `api_key|token|password|secret|credential|authorization|bearer|call_token` 的 key/value 一律替换为 `<redacted>`；`sk-`、`ghp_`、长十六进制串同样替换。任何 ID 字段不脱敏。
**不写聊天正文**：`event`/`message` 只描述现象与状态，默认不含用户消息内容；出包时由用户显式勾选才附上下文预览。

## 2. 只记有价值的事件

- `warn` / `error` 全记（App 框架异常、Zone 异常、连接失败、HTTP 非 2xx）。
- 生命周期关键点记 `info`：`app.start`、`turn.started`、`turn.finished`、`turn.error`、`peer.connected`、`peer.disconnected`、`flow.run.terminal`。
- `debug` 不进结构化流（release 本来也丢）。
- 高频重复事件按 `(event, 60s)` 窗口合并，只记首条 + `repeat` 计数，避免刷屏与 I/O 放大。

## 3. 性能约束（硬要求）

- 调用方一律 `void record(...)`，**不 await**、不做文件 I/O、不做 JSON 编码（编码在 flush 时）。
- 内存队列有界（512 条）；溢出丢最旧并累计 `dropped`，下次 flush 写一条 `diag.queue_overflow`。
- 单定时器批量刷盘：间隔 2 秒，或队列达 64 条；每次 flush 只做 **一次** `writeAsString(mode: append)`。
- 普通文本日志同样改批量写：不再每条一次 open/append/close；读取/导出/出包前先 `flush()`。
- 清理（`cleanup`）只在服务初始化时跑一次 + 之后每 24 小时最多一次，绝不在写路径上扫目录。
- App 启动时只做一次 `PackageInfo` / 设备信息读取，结果缓存在单例里，不每条日志读。

## 4. 有效期与清理

| 数据 | 保留 | 上限 |
|---|---|---|
| App 文本日志 `logs/app_*.log`、轮转 `.old` | 14 天 | 目录总量 64 MiB |
| App/主机结构化事件 `diag/*.jsonl` | `error`/`warn` 90 天，`info` 14 天 | 目录总量 32 MiB |
| 出包临时产物 `diag_bundle_*.zip` | 7 天，且只留最近 3 个 | — |
| 主机 `hub.log*` / `turns.json` | 由主机既有策略管理，出包时只做快照副本 | — |

按文件名日期 + `stat.modified` 双重判定；超过总量上限时从最旧文件开始删；当前正在写的当天文件永不删。删除动作本身写一条 `diag.retention` 事件（不递归触发）。
所有天数与上限集中在 `DiagnosticConfig`（App）/ `DiagConfig`（主机）常量里，可配置，不散落在代码里。

## 5. 一键出包格式

`shepaw-diag-<UTC时间戳>-<device短号>.zip`：

```
manifest.json          # v1、生成时间、时区偏移、app/host 版本、build_id、
                       # device_id/form、平台、时间窗、保留配置、parts 清单、
                       # 脱敏说明、host_part 是否可用及原因
context.json           # 用户点名的问题：channel_id / session_id / message_id /
                       # request_id / trace_id / 时间窗；默认不含聊天正文
app/logs/*.log         # 有效期内，按体积裁剪，超出时优先保留最近与 ERROR 段
app/events/*.jsonl     # 有效期内结构化事件
host/hub.log*          # 快照副本（仅本机有 CLI / hub 时）
host/turns.json        # 快照副本
host/state/*.json      # session-runtime / session-queue 快照
host/events/*.jsonl    # 主机结构化事件
README.txt             # 给 Agent 的说明：先看 manifest/context，再看 events，
                       # 时间戳一律 UTC；hub.log 是 UTC；本机时区偏移见 manifest
```

出包是**一次性、用户触发**的操作：全过程在后台 isolate/异步执行，体积上限 16 MiB，超时 15 秒可中断；不常驻、不轮询、不自动上传。生成后用系统分享面板由用户决定发给谁。

## 6. 「复制诊断信息」文本

长按消息 →「更多」→「复制诊断信息」可复制一段自包含文本（不含聊天正文）：

```
ShePaw diagnostics
ts_utc: 2026-11-18T14:03:22.123Z
local_time: 2026-11-18 22:03:22 +0800
app: 1.2.3+45 (macos)
device_id: ab13d1ef...
channel_id: psess_dm_...
session_id: dm_...
message_id: peerhist_...
request_id(turn_id): <uuid>        # 若该行 metadata 带得出来
trace_id: <uuid>
hint: 把这段贴给 Agent，或直接用设置里的「打包日志」出 zip
```

`request_id` 从消息 metadata 读取；用户消息没有时，回退为 `message_id` + 时间窗，并在文本里注明需按 `user_message_id` 反查（主机 chat log 补 `request_id` 后即可闭环）。

## 7. 第 2 期补充

- **诊断事件增加三种回合事件**：`turn.started`（发送时，带 `request_id +
  user_message_id + channel_id + session_id + trace_id`）、`turn.finished` /
  `turn.error` / `turn.deferred`（收尾时）。`turn.no_terminal` 检查器靠这配对。
- **巡检产物**：`diag/baseline.json`（7 天滚动签名计数）、
  `diag/known_issues.json`（ack 账本，默认 90 天）、
  `diag/findings_YYYY-MM-DD.json`（当天排序后的候选，保留 30 天）。
  finding 字段：`signature / severity / count / first_seen_utc /
  suggested_next_step / evidence`。
- **出包新增部件**：`findings.json`、`SOP.txt`、`host/remote/*`（手机端向配对
  主机索取的 ≤256 KiB 脱敏快照）；manifest 增加 `findings_count`。
- **`diag_snapshot_req / diag_snapshot_resp` control 帧**：手机端请求、主机回一份
  字符串 parts（`hub_log.txt` / `turns_index.json` / `session_runtime.json` /
  `session_queue.json` / `events.jsonl` / `findings.json`），绝不含聊天正文；
  `ok:false` 也要回帧让 App 立刻结束等待。老主机不发这条帧，属纯新增、向后兼容。
- **巡检读盘上限**：单次最多 8 MiB 事件 + 8 MiB 文本日志，优先读最新文件；
  巡检本身不常驻、不轮询、不开后台定时器。

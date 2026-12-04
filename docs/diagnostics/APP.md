# App 侧诊断体系（v1 + 第 2 期落地说明）

配套契约：`docs/diagnostics/CONTRACT.md`。主机侧见 `shepaw-cli/docs/diagnostics/HOST.md`
与 `SOP.md`。

## 用户怎么用

1. **长按有问题的那条消息 → 「更多」→「打包日志并分享」**（推荐）：直接出包，
   `context.json` 自动带上该消息的 `channel_id / session_id / message_id /
   request_id / trace_id`，用户不用再描述是哪个对话。
   **或 设置 → 开发者工具 → 「打包日志并分享」**：不指定会话的通用出包。
   两者都一次性生成 `shepaw-diag-<UTC时间戳>-<设备短号>.zip`，拉起系统分享面板，
   由用户决定发给谁。包内 `README.txt` 写给分析者看，`manifest.json` 是机器可读的
   清单（版本、时区、保留期、各部分体积、脱敏说明、host 侧是否可用）。
2. **长按任意消息 → 「更多」→「复制诊断信息」**：得到一段可粘贴给 Agent 的文本，含
   `channel_id / session_id / message_id / request_id(=turn_id) / trace_id / build_id /
   设备 / 本地时区偏移`，**不含聊天正文**。

Agent 拿到包后的顺序：`manifest.json` → `context.json` → `app/events/*.jsonl` →
`app/logs/*.log` → `host/*`；在配对主机上用 `shepaw diag trace <request_id>` 补齐
hub/engine 侧时序。

## 第 2 期：主动巡检 + 手机端现场

- **设置 → 开发者工具 → 「运行诊断巡检」**：一次性扫描（不常驻、不轮询），
  弹出排序后的候选清单。五个检查器：`signature.new`（新错误签名）、
  `signature.spike`（较 7 天基线 ≥3 倍且 ≥5 样本）、`turn.no_terminal`
  （`turn.started` 后 5 分钟没有终态）、`flutter.error_cluster`（Zone/Flutter
  异常聚集）、`peer.reconnect_storm`（10 分钟内 ≥6 次重连/隧道事件）。
- 基线 `diag/baseline.json`（只留最近 7 天）、静默账本
  `diag/known_issues.json`（`ack` 默认 90 天）、当天结论
  `diag/findings_YYYY-MM-DD.json` 都受第 1 期保留期管理；`ack` / `unack`
  由 `DiagnosticScanService` 提供。
- 出包时自动 `scanIfDue()`（24 小时最多一次），包里多两个文件：
  `findings.json`（巡检结论）与 `SOP.txt`（给 Agent 的排查步骤 + 已知误报表，
  不依赖外部文档）。`manifest.json` 增加 `findings_count`。
- **手机端现场**：出包时向配对主机发 `diag_snapshot_req`，主机回一份 ≤256 KiB
  的脱敏快照（`hub_log.txt` / `turns_index.json` / `session_runtime.json` /
  `session_queue.json` / `events.jsonl` / `findings.json`），落在
  `host/remote/*`。老主机不支持这条帧时 4 秒超时回退，manifest 标
  `host_part: unavailable` 并提示在主机上跑 `shepaw diag bundle`。
  路径白名单校验（`..` 一律拒收）+ 二次脱敏 + 体积上限。

## 数据落点

| 数据 | 路径 | 保留 | 上限 |
|---|---|---|---|
| 文本日志 | `<documents>/logs/app_*.log`（含轮转 `.old`） | 14 天 | 目录 64 MiB |
| 结构化问题事件 | `<documents>/diag/diag_<date>.jsonl` | 90 天 | 目录 32 MiB |
| 结构化 info 事件 | `<documents>/diag/diag_info_<date>.jsonl` | 14 天 | 同上 |
| 出包临时产物 | `<temp>/shepaw-diag-*.zip` | 7 天 + 只留最近 3 个 | 单包 16 MiB |

所有天数与上限集中在 `lib/services/diagnostic_config.dart`，改一处即可。

## 性能保证

- `LoggerService` 不再每条日志 `writeAsString(append)`：改为内存队列 + 2 秒（或满 64 条）
  批量刷盘，一次 flush 每个文件只 append 一次；`readPersistedLogs` / `exportLogs` /
  `clearAllLogs` / 出包前都会先 `flush()`，不会读到半截。
- `DiagnosticLogService.record()` 是同步 `void`，不做 I/O、不 await、不编码 JSON
  （编码在 flush 时）；队列上限 512，溢出丢最旧并写一条 `diag.queue_overflow`。
- 同一 `(event, message)` 60 秒内的重复只写首条 + 一条 `diag.event_repeat` 计数，
  避免刷屏把 I/O 放大（App 单个日志文件实测有 649 条重复 WARNING）。
- 清理只在 `LoggerService.initialize` / `DiagnosticLogService.initialize` /
  用户主动出包时跑，`cleanupIfDue()` 保证 24 小时内最多一次；写路径上不扫目录、不 stat。
- `PackageInfo` / 设备信息只在启动时解析一次，缓存在 `DiagnosticIdentity` 单例里。
- release 构建仍然丢弃 `debug` 级文本日志；`debug` 也从不进结构化流。
- widget test 环境（`FLUTTER_TEST=true`）不注册 2 秒定时器、也不额外排微任务：
  Flutter 测试框架会断言测试结束后没有 pending Timer，额外的异步 I/O 还会改变
  既有用例时序；测试里事件只留在内存队列，需要落盘时显式 `flush()`。
  生产环境一直是定时器批量写。

## 隐私

- 结构化事件与出包都过 `DiagnosticRedactor`：`api_key` / `token` / `password` /
  `secret` / `credential` / `authorization` / `Bearer` / `sk-*` / `ghp_*` / 64 位以上
  十六进制会被替换成 `<redacted>`；**所有 ID 字段不脱敏**，否则就没法定位了。
- 默认**不含聊天正文**；`context.json` 只有 ID 与时间窗；主机 `turns.json` 只投影
  `status / error / end_reason / terminal_at_ms`，`text` / `content` / `metadata` 全部剥掉。
- 需要正文时由调用方显式传 `DiagnosticContext.fromMessage(..., includeTextPreview: true)`
  （截断 200 字并脱敏），v1 的 UI 入口没有打开这个开关。
- 包不自动上传，走系统分享面板，由用户决定收件人。

## 评审后修正（第 2 轮）

- **脱敏改成 JSON 结构化 + 文本行两条路径**：早期单条正则会把带空格的密钥值只遮一个词、把 `{"token": null}` 改成非法 JSON、吃掉 64 位 `build_id` 哈希；现在敏感 key 的整个值被替换，ID 字段与 build 哈希保留，JSON/JSONL 输出始终合法。
- **桌面端 `session-queue.json` 只投影 ID 字段**：之前整份复制会把排队消息的聊天正文放进分享包；现在与 `turns.json`、主机侧快照一致。
- **回合事件不参与 60 秒去重**，且去重键带上 `request_id/message_id/channel_id`；异常/离线发送补 `turn.error` 终态，避免正常回合被 `turn.no_terminal` 误报。
- **批量刷盘并发安全**：写盘期间的新事件会在 `finally` 重排定时器，写失败整批回队重试；`clearAllLogs` 用代次防止把新行误删。切后台 / 退出时由 `AppLifecycleService` 主动 flush。
- **诊断初始化不再挡启动**（try/catch），设备身份改走异步 `current()`，避免冷启动 `device_id` 永久为空。
- **巡检读盘**：问题级文件优先、文本行按 `windowMins` 过滤、UTF-8 容错；`scan()` 并发调用共用同一个 future。
- **出包**：主机文件有界读盘（取尾部、JSON 超限时给标记而非半截 JSON）、关键部件预留 256 KiB 预算、字节裁剪迭代复核、双击/超时后不再并发跑两份。
- **保留期**按整天比对，恰好第 N 天的文件不再被提前最多 24 小时删掉；`known_issues.json` 在 ack 时清理过期项并限制条目数。
- 手机端 `diag_snapshot_req` 的 `send` 抛异常 / 返回 false / 回包 request_id 不匹配都会立即返回 null 并清掉等待位。

## 第 3–5 轮评审追加修正

- **出包完整性**：JSON/JSONL 部件永不裁剪（放不下就整个跳过）、关键部件预留 256 KiB、事件文件「问题级优先于 info」、有界读盘取尾部、UTF-8 容错、按上下文分别去重并给每个包加序号避免同毫秒覆盖；超时后不再写半个 zip / 跑清理 / 留下孤儿包。
- **脱敏**：改成 JSON 结构化 + 文本行两条路径；ID 值仍跑密钥规则（只是跳过 64-hex 掩码），敏感 key 的整个值被替换，构建哈希与 ID 形态的 64-hex 保留，`Bearer` 的 `+/=` 完整吞掉。
- **并发与生命周期**：`flush()` 是真正的同步点（并发共用 in-flight future），写失败整批回队，`clearAllLogs` 用代次防误删；切后台主动 flush。
- **保留期**：全部按 UTC 整天比对（文件名与 mtime 都是），恰好第 N 天的文件不再被提前删；`known_issues.json` 在 ack 时清理过期项并限条目数。
- 每个修复都配了能复现旧 bug 的回归用例（包括 4 个原本"空断言"的测试）。

## 已知边界（第 2 期之后仍待做）

1. **主机快照帧需要主机侧支持**：App 侧已实现并有超时回退；主机 handler 在
   `worktree-diag-host` 分支实现（`diag_snapshot_req/resp`）。老主机/未升级
   主机仍只会给出 App 侧数据。
2. **`request_id` 仍未直接写进用户消息行**：靠发送时的 `turn.started` 事件补
   `user_message_id → request_id`；relay 仍会重写 `request_id`，需要主机记录
   原→新映射。
3. **文本日志本身仍是明文**（沿用既有行为），只在出包时脱敏；结构化事件在
   写入时就已脱敏。
4. **巡检是用户触发/出包触发的一次性命令**，没有每日定时调度；要每天跑可用
   hub 现有 `schedule.add` 或系统 cron 调 `shepaw diag scan`。
5. **桌面多引擎子窗口**与主窗口共用 `diag/*.jsonl` 和 `logs/*.log`，没有跨进程
   文件锁；小 append 通常原子，但极端并发下可能出现行交错或轮转竞争。
6. **没有修复后验证**：`build_id` 已进每条事件和 manifest，但「同签名是否
   复发」的比对、replay harness、post-fix 自动门禁属于第 3 期。
7. 设置页支持逐条「静默该签名」（写入 `known_issues.json`），但没有批量管理 /
   取消静默的 UI；取消静默要调 `DiagnosticScanService.unack()`。
8. **时间口径**：结构化事件 / manifest / context 一律 UTC（`...Z`），文本日志仍是
   本地时间；manifest 的 `utc_offset` 用于把用户看到的时间换算成 UTC 再对时。

## 验证

最终验收（5 轮独立评审 + 逐轮返修后）：
- `flutter analyze` **0 error**；5 个诊断测试文件 **37 例全绿**；
  `flutter test --exclude-tags=needs-plugins` **4290 通过 / 3 跳过 / 0 失败**。
- 主机：`cargo check -p shepaw-cli` 0 error/0 warning；
  `cargo test -p shepaw-cli` **129 通过 / 0 失败**；
  `cargo test -p shepaw-hub -p shepaw-api -p shepaw-protocol` **805 通过 / 0 失败**；
  `cargo test --workspace --no-fail-fast` **1682 通过 / 0 失败 / 1 ignored / EXIT=0**（返修后完整复跑）。
- 并发负载下 `jade_slip_dispatch_session_test.dart` 与 `shepaw_engines` 的
  `different_sessions_on_one_instance_run_together` 偶发时序 flake，单跑均全绿。

```bash
flutter analyze
flutter test test/services/diagnostic_event_test.dart \
             test/services/diagnostic_retention_test.dart \
             test/services/diagnostic_bundle_test.dart \
             test/services/diagnostic_scan_test.dart \
             test/peer/diag_snapshot_request_test.dart
flutter test --exclude-tags=needs-plugins
```

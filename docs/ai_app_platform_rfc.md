# AI 原生应用平台改造 RFC

> 状态：Draft v0.8（D1–D23 已接受）
> 日期：2026-11-22（D1–D9）；2026-11-23（D10–D20）；2026-11-24（D21 v2、D22）；2026-11-25（D23）
> 适用仓库：App `shepaw`、主机 `shepaw-cli`
> 关联文档：`docs/ai_app_decisions.md`、`docs/ai_app_spec_v0.md`、`docs/ai_app_capability_matrix.md`、`docs/ai_app_operator_protocol_v0.md`、`docs/schemas/app.schema.json`、`docs/schemas/page.schema.json`、`docs/schemas/action.schema.json`、`docs/schemas/test-cases.schema.json`、`docs/schemas/operator-*.schema.json`、`docs/schemas/binding-conformance.json`、`docs/schemas/component-cases.json`

---

## 0. 摘要

**一句话定位：**

> 用惜宝把想法变成手机上的应用，立刻能用、能分享、能自动维护。

**核心循环：**

```
用户说需求
  → 惜宝生成/修改应用草稿
  → 手机实时预览（热更新）
  → 用户试用、惜宝自测
  → 发布版本
  → 其他用户安装、授权、使用
  → 运行数据回流，惜宝继续维护
```

**这不是给现有 App 加一个功能，而是把产品重心从“会话”换到“应用”：**

| | 现在 | 改造后 |
|---|---|---|
| 核心对象 | session / message | app / draft / version / install |
| 首页 | 聊天、玉简、Flow、联系人、我 | 聊天 + 应用入口（我的应用 / 发现） |
| 扩展方式 | CLI / skills / instructions / flow | 应用包（manifest + 页面 + 动作） |
| Agent 输出 | 文本 + 8 个固定卡片 | 声明式富交互页面 |
| 主机角色 | Agent Hub | App Server + Agent Runtime |
| 客户端角色 | Chat Client | Runtime + Preview + Store |

**运行时分层：**

| 层 | 运行时 | 适合 | 计划 |
|---|---|---|---|
| T1 | 声明式 | 工具、表单、数据、Agent 应用 | v1 先做 |
| T2 | 脚本化（QuickJS） | 小游戏、复杂交互 | 独立立项（决策 D8） |
| T3 | WebView | 现成 HTML5 应用 | 暂不做 |

---

## 1. 背景

### 1.1 现状

- App 是 Flutter thin client，主机 `shepaw-cli` 持有会话、消息、Agent、储物袋、Flow 的权威。
- UI 是硬编码页面：聊天、玉简、Flow、联系人、我；Agent 可用的交互组件只有 `UIComponentRegistry` 的 8 个固定卡片。
- 扩展能力存在，但都面向“会用命令的人”：CLI 命名空间、外部 `cli-tool.json`、`SKILL.md`、指令集、Flow YAML、pouch 文件。
- 普通用户无法组合这些能力，也无法把组合结果分享给别人。

### 1.2 问题

1. **能力可达性差**：Agent 能做的事很多，但用户只能通过聊天文本或固定卡片触达。
2. **无法产品化**：玉简、指令、Flow 是“半成品”，没有统一 UI、权限、版本、分发。
3. **无法分发**：用户 A 的工作流，用户 B 无法安装使用。
4. **Agent 只能“说”**：不能生成一个可点按、可填表、可看图的界面。
5. **扩展路径分裂**：cli-tools、skills、instructions、flows 各自一套，学习成本高。

### 1.3 为什么现在做

- 主机权威模型、pouch、gate、审批、事件总线已经稳定，具备承载新运行时的基础。
- Agent 工具调用能力已经成熟，可以承担“开发者”角色。
- 继续加固定页面会线性增加开发成本；应用化可以把长尾交给用户和 AI。

---

## 2. 产品定义

### 2.1 核心对象

**应用（app）** 是改造后的第一等对象：

- 有 id、名称、图标、版本、作者；
- 有声明式页面和动作；
- 有权限清单和数据空间；
- 可草稿、可预览、可发布、可安装、可更新、可回滚；
- 由惜宝创建和维护，由用户决定发布。

会话仍然存在，但它是：

1. 用户和惜宝沟通的界面；
2. 应用创作和调试的入口；
3. 系统里的一个“聊天应用”。

### 2.2 用户旅程

**作者：**

1. 对惜宝说：“做一个记账应用，能记一笔、看列表、按月汇总。”
2. 惜宝生成草稿，手机出现预览。
3. 用户说：“汇总改成图表，用品牌橙。”
4. 手机 1 秒内更新。
5. 用户试用，发现一个问题，告诉惜宝。
6. 惜宝修复，跑回归测试。
7. 用户点“发布”。

**使用者：**

1. 打开分享链接/二维码/应用发现页。
2. 看到应用介绍和权限清单。
3. 安装、授权。
4. 使用；数据存在自己的空间里。
5. 收到更新提示，选择更新或回滚。

**维护：**

1. 应用运行产生错误、反馈、使用数据。
2. 惜宝读取并分析。
3. 惜宝提出补丁，跑测试。
4. 低风险补丁可自动改草稿；发布、安装、回滚和权限变更必须用户确认（D19）。
5. 灰度、回滚。

### 2.3 不做什么

- 不做 WXML/WXSS/WXS 兼容。
- 不做人类开发者的完整 IDE。
- 不做完整公开市场、支付、广告（Phase 4 再评估）；Phase 2.5 只做公开索引、安装与下架。
- 不做 3D、实时多人游戏。
- 不做“让用户手写代码”的产品定位。

---

## 3. 设计原则

1. **应用是数据，不是代码。** 优先用 manifest + 声明式页面 + 动作表达，只有 T2 才引入脚本。
2. **AI 是开发者，人类是产品负责人。** 所有创作工具围绕“AI 能写对、能验证、能回滚”设计。
3. **声明式优先，脚本是逃生舱。** T1 覆盖大多数应用；T2 只在必要时使用。
4. **主机权威，App 是 thin client。** 应用注册、草稿、版本、授权、审计、发布、签名、能力判定都在主机；App 只做渲染、交互和只读缓存（决策 D1）。
5. **一切能力经 Bridge。** 应用不直连网络、文件、shell、Agent 连接；能力白名单 + 授权 + 审计。
6. **草稿与发布分离。** 草稿可随意改、不需要签名；发布不可变、可回滚。
7. **版本不可变。** 发布后只能发新版本，不能改旧版本。
8. **每步可发布。** 改造用绞杀者模式，不做大爆炸重写。
9. **主机求值 host，App 只执行协议内的 local。** `host` 数据、动作和持久化由主机权威执行；App 只执行 D10 定义的 `local` 纯表达式（无 I/O、无宿主数据、有长度/AST/步数上限），不执行任意代码。
10. **主机常开是 Phase 0–3 的前提。** 应用注册、求值、持久化、Agent/Flow、发布和安装都要求主机可达；离线只做 D12/D15 的降级（设备租约、只读缓存、待发送队列），不做手机独立运行时（决策 D20）。

---

## 4. 目标架构

```
┌──────────────────────────── App ────────────────────────────┐
│ 首页：聊天 / 我的应用 / 应用发现                            │
│                                                             │
│ MiniAppCache         包缓存 + 离线渲染缓存 + hash 校验        │
│ MiniAppHostScreen    宿主壳、生命周期、错误边界、安装会话     │
│ MiniAppRenderer      页面树 → Flutter Widget                 │
│ MiniAppBindingSlots  路径槽位 + local 纯表达式               │
│ MiniAppBridge        request_id、超时、幂等（离线队列后置）  │
│   ├─ effect：ui / clipboard / device（主机产出，App 执行回报）│
│   └─ 主机：storage / pouch / agent / flow / net              │
│ MiniAppStore         列表、详情、权限 UI、更新提示           │
└──────────────────────────┬──────────────────────────────────┘
                           │ /peer/ws  app 帧族
                           ▼
┌────────────────────── shepaw-cli ───────────────────────────┐
│ app registry / draft store / validator / evaluator          │
│ headless page runtime（test / render / operator 共用，D24） │
│ action executor / capability gateway / net proxy            │
│ grants / publish + sign / install + update + rollback       │
│ telemetry / feedback / audit                                │
│ Subject::App（pouch ACL）                                   │
│ She 工具：app.create/read/write/validate/render/preview/... │
└─────────────────────────────────────────────────────────────┘
```

App 侧新增 `local` 槽位求值器；主机侧新增派生值求值和**无头页面运行时**（`setData`、`statePatch` 合并、导航栈、`local` 求值、列表展开、revision）。无头运行时以 Rust 实现为基准，App 的 Dart 实现是镜像，两端由 `binding-conformance.json` 与 `runtime-conformance.json` 约束（D24 第 4–5 条）。动作的 `steps` 一律在主机执行，`ui` / `clipboard` / `device` 是主机产出、App 执行并回报的 effect（D24 第 3 条）。离线租约与离线队列后移到 Phase 2.5 之后（D24 第 12 条），设计见 §10.4 与 §11.5。

**职责边界：**

| 能力 | App | 主机 |
|---|---|---|
| 渲染 | ✅ | 无头页面运行时（`app.test` / `app.render` / operator 共用，D24） |
| 绑定表达式 | 路径槽位 + `local` 纯表达式 | ✅ `host` 求值 + 编译 |
| 页面视图状态 | ✅ | 接收 `statePatch` |
| 持久化数据（storage / pouch） | 转发 + 只读缓存 | ✅ 执行与权威 |
| 草稿 | 展示 | ✅ 持有 |
| 发布 / 签名 / 索引 | 触发 | ✅ 执行 |
| 权限 UI | ✅ | ✅ 判定 + 审计 |
| 安装 / 版本 / 授权记录 | 只读缓存 | ✅ 权威 |
| 预览热更新 | ✅ 订阅 | ✅ 推送 |

---

## 5. 应用模型

详见 `docs/ai_app_spec_v0.md`。这里只给结构：

```
my-app/
  app.json              # 清单
  pages/
    home.json           # 声明式页面
  actions/
    add_todo.json       # 动作（declarative / agent / flow）
  prompts/
    system.md           # AI 行为
  tests/
    cases.json          # 回归用例
  assets/
    icon.png
  game/                 # 仅 T2
    main.js
```

`app.json` 关键字段：

| 字段 | 说明 |
|---|---|
| `schemaVersion` | 当前为 1 |
| `id` | 反向域名，全局唯一；系统应用使用 Shepaw 保留的 `com.shepaw.*`（决策 D20） |
| `name` / `version` | 展示名、语义化版本 |
| `publisher` | 作者身份、`keyId` 与公钥（决策 D3） |
| `runtime` | `declarative` / `scripted` |
| `pages` | 页面路径映射 |
| `actions` | 动作定义 |
| `ai` | 模型来源、system prompt、工具集 |
| `permissions` | 能力清单 |
| `network.allow` | 网络域名白名单（默认空） |
| `storage.quotaMB` | 存储配额 |
| `tests` | 回归用例路径 |
| `minHostVersion` | 最低主机版本 |
| `publisher.publicKey` | 发布时用于校验包内 `signature.json` |

---

## 6. 运行时

### 6.1 App 侧

**新增服务：**

```
lib/services/miniapp/
  miniapp_cache.dart             # 已安装包、页面树、资源的只读缓存
  miniapp_bridge.dart            # request_id、超时、离线待发送队列
  miniapp_binding_slots.dart     # path 槽位替换
  miniapp_binding_eval.dart      # local 槽位受限纯求值器（D10）
  miniapp_lease.dart             # 离线能力租约缓存、验签与配额（D12）
```

**新增界面：**

```
lib/screens/miniapps/
  miniapp_host_screen.dart
  miniapp_page_renderer.dart
  miniapp_list_screen.dart
  miniapp_detail_screen.dart
lib/widgets/miniapp/
  ma_*.dart
```

**复用：**

- `lib/service_locator.dart` 注册新服务；
- `lib/app_bootstrap.dart` 初始化；
- `lib/sub_window_app.dart` / `lib/services/native_window_service.dart` 桌面独立窗口；
- `lib/services/ui_component_registry.dart` 的组件描述思路；
- `lib/widgets/form_bubble.dart` 的字段类型；
- `lib/services/cli_execution_gate.dart` 的准入链思路；
- `lib/services/approval/pending_approval_hub.dart` 的审批 UI；
- `lib/storage/store_protocol.dart` 的 scope 模型；`lib/storage/pouch_scope.dart` 的 `PouchScopeKind` 与主机 `ScopeKind` 一一对应，需同步加 `app`（D24 第 6 条）；
- `lib/services/event/event_bus.dart` 的热更新事件。

**协议接入：**

- `lib/peer/services/peer_connection.dart` 的 `_controlTypes` 加入 `app`、`app_result`、`app_error`、`app_event`；
- `lib/peer/services/peer_agent_client_service.dart` 增加处理分支；
- `lib/peer/models/` 增加 `app_frames.dart`。

**数据库：**

`lib/services/local_database_service.dart` v40 → v41，只新增缓存表：

- `app_package_cache`（已安装包只读副本）
- `app_pending_ops`（离线待发送操作）
- `app_lease_cache`（按 `app_id + host_id` 缓存设备能力租约，D12）

权威表（apps / drafts / grants / audit / telemetry）在主机侧，见 §7.1。

### 6.2 主机侧

**新增模块：**

```
crates/api/src/app/
  mod.rs
  manifest.rs
  registry.rs
  draft.rs
  validate.rs
  eval.rs
  render.rs
  actions.rs
  grants.rs
  capability.rs
  lease.rs
  net.rs
  publish.rs
  dev.rs
  submit.rs
  install.rs
  operator.rs
  telemetry.rs
  policy.rs
  frames.rs
```

**复用：**

- `crates/pouch`：草稿、发布包、数据、遥测；
- `crates/gate`：高危能力审批；
- `crates/bus`：能力路由、限流、审计；
- `crates/flow`：`flow` 动作后端；
- `crates/she`：agent 动作后端；
- `crates/events`：草稿变更、热更新、遥测事件；
- `crates/pouch/src/v3/acl.rs`：新增 `Subject::App`。

**给惜宝的命令（静态目录）：**

在 `crates/command/catalog.json` 增加 `app` 域：

| 命令 | 说明 |
|---|---|
| `app.create` | 建草稿（工作区绑定期间拒绝） |
| `app.list` | 列应用/草稿 |
| `app.read` | 读文件（绑定期间读工作区快照） |
| `app.write` | 写文件（绑定期间拒绝） |
| `app.patch` | 结构化修改（绑定期间拒绝） |
| `app.dev.bind` | 绑定 `instance_id + host_path + app_root`，需主机侧用户确认（决策 D21） |
| `app.dev.unbind` | 解绑，快照原子落回 `drafts/`（决策 D21） |
| `app.dev.sync` | 手动重扫工作区兜底（监听丢事件时用） |
| `app.validate` | 校验（绑定期间对整个工作区快照跑跨文件校验） |
| `app.render` | 无头渲染/截图 |
| `app.preview` | 开隔离 preview 会话（决策 D21 / D14） |
| `app.test` | 跑回归用例 |
| `app.agent.observe` | 开/续 operator session，返回脱敏页面树、字段、动作、状态视图与 revision（D23） |
| `app.agent.act` | 执行语义动作；需 `agent.operate` 授权，返回新观察或诊断（D23） |
| `app.agent.close` | 关闭 operator session（D23） |
| `app.publish` | 本地冻结 + 发布者签名 + 生成并签名 `review_bundle`，需 approval token |
| `app.submit` | 传已签名包 + 主机生成并签名的 `review_bundle` 给 channel，需 approval token（决策 D21） |
| `app.install` | 安装/更新（走 §11.3 完整链） |
| `app.logs` | 运行日志 |
| `app.feedback` | 用户反馈 |
| `app.maintenance` | AI 维护通道（读日志/反馈/遥测、改草稿） |
| `app.rollback` | 回滚 |

同时在 `crates/she/src/registry.rs` 增加对应 `CommandSpec`，让 She 的 `shepaw` 工具能直接调用。**因为 She 走 Command Bus 直接打主机命令，`app.publish` / `app.submit` / `app.dev.bind` / `app.agent.act` 的确认门必须落在主机 handler 里**（`crates/gate` / `crates/bus/src/approval.rs`），UI 弹窗不算边界；命令与 App 帧共用同一 host handler，`app.agent.act` 的确认状态只由主机在用户批准后写入（D23 / 协议 §3.3、§9.2）。

> **新建而非复用**：`shepaw-cli` 当前在 `crates/command/catalog.json` 里没有任何 `app.*` 命令，`crates/protocol/src/frames.rs` 的 `InboundFrame` 没有 `App` 变体或 `app` 帧白名单条目，`crates/api/src/` 下没有 `app` 模块。上表命令、§6.3 的 `app` 帧族、`crates/api/src/app/operator.rs` 全部是新建；实现清单见 `docs/ai_app_operator_protocol_v0.md` §16.1。

**复用 `shepaw-cli` 现有能力（不另起一套）：**

| 现有实现 | 用于 |
|---|---|
| `crates/cli/src/update.rs`（签名发布清单 `checksum`/`package_signature`/`seq`/`yanked`/`min_supported_version`、`verify_download`、`UpdateLock`、`.prev` 事务切换） | 更新检查、下载验签、版本单调与回滚 |
| `crates/bus/src/approval.rs`（`pending → approved/denied`） | 发布/提交/绑定的用户确认门 |
| `crates/api/src/slips.rs`（`open/submitted/accepted/blocked/cancelled`） | 只借鉴思路：这是条目级状态，且 channel 是 Go 服务，审核状态机需在 channel 侧新建 |
| `crates/session/src/resume.rs` 的 `TurnLog::accept_once` | `app.submit` 幂等去重 |
| `crates/pouch/src/v3/artifact.rs`（不可变版本预约）、`ExpectedVersion`、`pouch.backup/restore` | 包冻结、快照与迁移失败恢复 |
| `crates/audit`（哈希链审计） | 审核轨迹与发布审计 |
| `crates/bus/src/token.rs`（`pouch_scope` / `node_prefix`）、`crates/cli/src/node.rs`（`allowed_roots`） | 工作区写入 confinement |

> 当前 `shepaw-cli` 没有 `app.*` 命令、没有 `app` scope（v3 scope 枚举里没有；v2 `crates/pouch/src/space.rs` 另有一个表示主机自身状态的 `app` space，需在 D13 的 `parse_scope` / `scopes.kind` 迁移里一并处理命名冲突与 rehome 映射）、没有文件监听依赖、没有 app 更新或 `dataVersion` 机制；以上均为新建模块，排期见 §13/§14。

### 6.3 协议

采用**一个通用 op 帧**，避免枚举膨胀：

```json
{
  "type": "app",
  "op": "invoke",
  "protocolVersion": 1,
  "request_id": "...",
  "app_id": "...",
  "app_version": "1.2.0",
  "install_session_token": "...",
  ...
}
```

`app_id` 只是路由提示；授权以主机签发的会话令牌为准（决策 D14）。按 D24 第 2 条的令牌矩阵，除无令牌的 `preview_open` 引导请求外，每个帧带且只带一种令牌：草稿预览用 `preview_session_token`（绑定 `app_id + draft_id + draft_revision + device_id`），本机自装与正式安装用 `install_session_token`（绑定 `app_id + app_version + package_hash + device_id`，并与 `app_installs` 校验）；类型与 op 不匹配返回 `E_SESSION_TOKEN_KIND`。`preview_open` 只凭当前已认证、已配对的设备连接签发新版预览令牌，聊天卡片不得持久化旧令牌。管理类 op（`install` / `publish` / `submit` …）走已认证 Principal + approval token。客户端自报的权限、scope、manifest 一律忽略。App→Host JSON 控制帧上限 192 KiB（传输层 256 KiB，留信封开销）；超限返回 `E_PAYLOAD_TOO_LARGE`，大对象走 `pouch.write` 或二进制分块（决策 D18）。

支持 `op`：

| op | 方向 | 说明 |
|---|---|---|
| `preview` | App → Host | 开隔离 preview 会话，返回 session token（D14 / D21） |
| `dev.bind` / `dev.unbind` / `sync` | App → Host | 工作区绑定 / 解绑 / 手动重扫（D21） |
| `test` | App → Host | 跑回归用例 |
| `operator_mirror` | Host → App（事件） | operator 会话在主机无头运行时执行（D24 第 10 条）；App 打开同一应用时订阅该事件实时镜像会话页面，并显示「Agent 正在操作」常驻状态 |
| `operator_takeover` | App → Host | 用户在任一设备上暂停 / 接管 / 释放 operator 会话（D23、D24） |
| `agent_observe` / `agent_act` | Host → App | **Phase 4 预留**：只给需要真实界面的 `agent.operate.ui` 使用；T1 operator 不经 App 执行 |
| `maintenance` | App → Host | AI 维护通道（D19） |
| `install` | App → Host | 安装/更新（走 §11.3 完整链） |
| `uninstall` | App → Host | 卸载 |
| `list` | App → Host | 列表 |
| `get` | App → Host | 详情 |
| `validate` | App ↔ Host | 校验请求与结果 |
| `render` | App/Host | 页面树 + `bindings` + `derived`（D10）；工作区模式按 `snapshot_id` 取一致树 |
| `eval` | App → Host | 本地 state 变化后重算 host 槽位（D10） |
| `invoke` | App → Host | 能力调用 |
| `permission` | App ↔ Host | 授权/撤销 |
| `lease` | App ↔ Host | 申请/续签/撤销离线能力租约（D12）；版本切换时随同重签。**Phase 2.5 之后**（D24 第 12 条） |
| `publish` | App → Host | 本地冻结 + 发布者签名，需 approval token |
| `submit` | App → Host | 传已签名包 + 主机生成并签名的 `review_bundle` 给 channel，需 approval token（D21） |
| `update_check` | App → Host | App 触发「立即重查」；定时检查由主机发起并推 `update_available` |
| `rollback` | App → Host | 回滚（重验目标包 + 恢复快照 + 换租约） |

出站：

```json
{ "type": "app_result", "request_id": "...", "op": "...", "result": {}, "derivedPatch": {}, "renderPatch": null }
{ "type": "app_error", "request_id": "...", "op": "...", "error": { "code": "...", "message": "..." } }
{ "type": "app_event", "app_id": "...", "event": "draft_changed", "payload": {} }
```

`app_result` / `app_error` 是「对某个请求的响应」，方向跟随请求：App 发起的 op 由主机回，主机发起的 op（Phase 4 的 `agent_observe` 等）由 App 回（D24 第 15 条）。`app_result` 可以带 `statePatch` / `derivedPatch` / `renderPatch`，应用顺序见 §10.4；`derivedPatch` 与 `renderPatch` 对不需要的 op 可省略。

事件：

- `draft_changed`：草稿或工作区文件变化，触发预览热更新；工作区模式带 `source:"workspace", snapshot_id, changed_paths, workspace_revision`，App 按 `snapshot_id` 取一致树；
- `published`：本地新版本发布（纯本地，包内无 channel 材料）；
- `submitted` / `review_status`：channel 提交与审核状态变化（决策 D21），状态持久化在 `app_submissions`；
- `update_available`：安装者主机按 §11.6 资格规则检查到可升级版本，事件与 `app_installs` 的证据列（`update_package_hash` / `update_seq` / `update_attestation` / `checked_at`）一起写；
- `installed` / `uninstalled`；
- `telemetry`：错误/反馈/使用数据；
- `lease_revoked`：主机撤销离线能力租约（D12）；
- 系统事件：`notification.clicked`、`media.state`、`media.remoteCommand`、`schedule.fired`、`background.sync`（D11）。

---

## 7. 数据模型

### 7.1 主机侧 SQLite（权威）

应用注册、草稿、版本、授权、审计、遥测只在主机；App 不持有判定权（决策 D1）。系统应用也写入 `apps` / `app_installs`，`source = builtin`，app_id 使用 Shepaw 保留的 `com.shepaw.*` 命名空间（决策 D20）。

```sql
CREATE TABLE apps (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  latest_version TEXT,
  publisher_id TEXT,
  publisher_key_id TEXT,
  publisher_public_key TEXT,
  runtime TEXT NOT NULL,
  manifest_json TEXT NOT NULL,
  status TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

-- 安装态与发布态分离（决策 D14）
CREATE TABLE app_installs (
  app_id           TEXT PRIMARY KEY,
  installed_version TEXT NOT NULL,
  package_hash     TEXT NOT NULL,
  source           TEXT NOT NULL,          -- self / group / channel / link / builtin
  installed_at     INTEGER NOT NULL,
  updated_at       INTEGER NOT NULL,
  auto_update      INTEGER NOT NULL DEFAULT 0,
  previous_version TEXT,
  previous_package_hash TEXT,              -- 回滚需重验目标包（D21）
  previous_data_version INTEGER,
  active_snapshot_id TEXT,                 -- data/ 的当前快照指针
  previous_snapshot_id TEXT,
  installed_seq INTEGER,               -- 已装版本的 channel seq，资格规则比较基准
  update_available_version TEXT,           -- 仅满足 §11.6 资格规则的版本
  update_package_hash TEXT,                -- 提示证据，用户确认据此绑定
  update_seq INTEGER,
  update_attestation TEXT,                 -- channel 签名的 review_attestation
  checked_at INTEGER,                      -- 陈旧判定用
  status           TEXT NOT NULL CHECK (status IN ('active','disabled','uninstalled')),
  data_version     INTEGER NOT NULL DEFAULT 1
);

CREATE TABLE app_drafts (
  draft_id TEXT PRIMARY KEY,
  app_id TEXT NOT NULL,
  base_version TEXT,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

-- 作者本机的工作区开发绑定（决策 D21）；不进发布包，不同步给安装者
CREATE TABLE app_dev_bindings (
  app_id                 TEXT PRIMARY KEY,
  instance_id            TEXT NOT NULL,       -- agent 实例 / 挂载记录
  host_path              TEXT NOT NULL,       -- 解析出的绝对真实路径，主机监听此路径
  workspace_display_uri  TEXT NOT NULL,       -- pouch://workspaces/<rel>/，仅展示，不可解析
  app_root               TEXT NOT NULL,       -- host_path 内的相对子目录，空串表示根
  ignore_json            TEXT,                 -- 版本化默认忽略集 + .shepawignore
  snapshot_id            TEXT,                 -- 最后一次有效一致快照
  workspace_revision     INTEGER NOT NULL DEFAULT 0,  -- 与 D18 每页 revision 不同
  last_good_tree_ref     TEXT,                 -- pouch 引用（≤4MiB），SQLite 只存引用
  bound_at               INTEGER NOT NULL,
  updated_at             INTEGER NOT NULL
);

CREATE TABLE app_versions (
  app_id TEXT NOT NULL,
  version TEXT NOT NULL,
  root_hash TEXT NOT NULL,          -- files 汇总 hash，逐文件校验
  package_hash TEXT NOT NULL,       -- 规范化 zip 字节的 sha256，缓存/安装用
  manifest_json TEXT NOT NULL,
  signature_json TEXT,              -- 只含发布者签名，不含 channel 材料（D21）
  lifecycle TEXT NOT NULL,          -- active / deprecated / blocked / local（未提交版本）
  review_status TEXT,               -- channel 审核态只读缓存，权威在 app_submissions
  trust_tier TEXT,                  -- community / official，按版本
  seq INTEGER,                      -- channel 签发，单调
  review_version INTEGER,           -- 审核乐观锁，admin 动作携带领取时的值
  last_synced_at INTEGER,           -- 缓存同步时间，超过 TTL 重新拉取
  published_at INTEGER NOT NULL,
  PRIMARY KEY (app_id, version)
);

-- 提交 / 审核态持久化（决策 D21）；供 submitted / review_status 事件与断网重试
CREATE TABLE app_submissions (
  submission_id      TEXT PRIMARY KEY,
  app_id             TEXT NOT NULL,
  version            TEXT NOT NULL,
  package_hash       TEXT NOT NULL,
  channel_version_id TEXT,
  review_status      TEXT NOT NULL,
  lifecycle          TEXT,
  trust_tier         TEXT,
  review_attestation TEXT,
  submitted_at       INTEGER NOT NULL,
  last_sync_at       INTEGER,
  last_error         TEXT,
  UNIQUE (app_id, version)               -- first-wins：同 version 不同 package_hash 返回 E_SUBMIT_CONFLICT
);

CREATE TABLE app_grants (
  app_id TEXT NOT NULL,
  capability TEXT NOT NULL,
  scope TEXT NOT NULL DEFAULT '',  -- capability:scope 的 scope 部分
  decision TEXT NOT NULL,          -- allow / deny / ask
  granted_version TEXT,
  capability_set_digest TEXT,
  active INTEGER NOT NULL DEFAULT 1,
  granted_at INTEGER,
  expires_at INTEGER,
  PRIMARY KEY (app_id, capability, scope)
);

-- Agent 操作授权：平台级授权，按 (app_id, agent_id) 显式授予，不进 manifest permission / D17 scope 白名单（决策 D23）
-- agent_id = Principal.id（kind=agent|she），device_id = Principal.via_device；时间列统一 epoch ms
CREATE TABLE app_operator_grants (
  app_id TEXT NOT NULL,
  agent_id TEXT NOT NULL,
  user_id TEXT NOT NULL DEFAULT 'local',   -- D19 多用户预留
  decision TEXT NOT NULL,          -- allow / deny
  granted_at INTEGER NOT NULL,
  expires_at INTEGER,
  revoked_at INTEGER,
  PRIMARY KEY (app_id, agent_id, user_id)
);

CREATE TABLE app_operator_sessions (
  session_id TEXT PRIMARY KEY,
  app_id TEXT NOT NULL,
  app_version TEXT NOT NULL,
  package_hash TEXT NOT NULL,
  install_token_digest TEXT NOT NULL,
  agent_id TEXT NOT NULL,
  device_id TEXT NOT NULL,
  page_id TEXT NOT NULL,
  page_session_id TEXT NOT NULL,           -- revision 的作用域，按 (page_id, page_session_id) 单调递增
  revision INTEGER NOT NULL,
  current_observation_id TEXT,
  state TEXT NOT NULL,                     -- active / taken_over / closed / expired
  takeover_by TEXT,
  last_heartbeat_at INTEGER NOT NULL,      -- 可见性证据：App 5s 心跳，主机 15s 无心跳即拒绝 act
  idle_expires_at INTEGER NOT NULL,        -- 默认 10min，observe/act/心跳刷新
  absolute_expires_at INTEGER NOT NULL,    -- 默认 60min，任何操作不得延长
  created_at INTEGER NOT NULL,
  closed_at INTEGER
);

-- 确认记录必须持久化：ApprovalBook 是纯内存、ApprovalBus 缺 digest/nonce，二者合并落到本表（D23 / 协议 §9.2）
CREATE TABLE app_operator_confirmations (
  confirmation_id TEXT PRIMARY KEY,
  session_id TEXT NOT NULL,
  request_id TEXT NOT NULL,
  agent_id TEXT NOT NULL,
  app_id TEXT NOT NULL,
  app_version TEXT NOT NULL,
  package_hash TEXT NOT NULL,
  page_id TEXT NOT NULL,
  revision INTEGER NOT NULL,
  action_digest TEXT NOT NULL,
  input_digest TEXT NOT NULL,
  nonce TEXT NOT NULL,                     -- 一次性
  kind TEXT NOT NULL,
  status TEXT NOT NULL,                    -- pending / approved / denied / expired；只由主机写入
  summary_json TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  resolved_at INTEGER,
  UNIQUE (nonce)
);

-- request_id 幂等结果缓存：TurnLog::accept_once 只判重、不缓存结果（协议 §4.3）
CREATE TABLE app_operator_results (
  request_id TEXT PRIMARY KEY,
  session_id TEXT NOT NULL,
  result_json TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);

-- 可查询索引；不可篡改主轨迹是 crates/audit 的哈希链 JSONL，两者按 request_id + audit_hash 关联
CREATE TABLE app_operator_audit (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  request_id TEXT NOT NULL,
  session_id TEXT NOT NULL,
  event TEXT NOT NULL,                     -- operator.opened/observed/action_requested/confirmation_required/confirmed/denied/applied/failed/taken_over/released/closed
  actor TEXT NOT NULL,                     -- agent:<id> / user / platform
  agent_id TEXT NOT NULL,
  device_id TEXT NOT NULL,
  app_id TEXT NOT NULL,
  app_version TEXT NOT NULL,
  page_id TEXT,
  node_id TEXT,
  action TEXT NOT NULL,
  input_digest TEXT,
  before_digest TEXT,
  after_digest TEXT,
  confirmation_id TEXT,
  source_marker TEXT,                      -- 来源标记 / user-completed
  outcome TEXT NOT NULL,
  audit_hash TEXT NOT NULL,                -- 对应 crates/audit 记录
  created_at INTEGER NOT NULL
);

-- 链接/群分发的 TOFU 绑定（决策 D3）
CREATE TABLE publisher_pins (
  app_id TEXT NOT NULL,
  publisher_id TEXT NOT NULL,
  key_id TEXT NOT NULL,
  public_key TEXT NOT NULL,
  pinned_at INTEGER NOT NULL,
  PRIMARY KEY (app_id, publisher_id, key_id)
);

CREATE TABLE publisher_key_rotations (
  publisher_id TEXT NOT NULL,
  old_key_id TEXT NOT NULL,
  new_key_id TEXT NOT NULL,
  new_public_key TEXT NOT NULL,
  rotation_json TEXT NOT NULL,     -- 旧私钥签名的轮换声明
  verified_at INTEGER NOT NULL,
  PRIMARY KEY (publisher_id, old_key_id, new_key_id)
);

-- 公开分发的 app_id 所有权缓存（权威在 channel，主机缓存校验结果；决策 D19）
CREATE TABLE app_owner_pins (
  app_id TEXT PRIMARY KEY,
  owner_publisher_id TEXT NOT NULL,
  key_id TEXT NOT NULL,
  owner_seq INTEGER NOT NULL,        -- channel 所有权版本号，转让/撤销时递增
  verified_at INTEGER NOT NULL,
  last_verified_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL        -- 超过 TTL 重拉；转让/撤销不会滞留在旧 pin
);

-- channel 签名公钥信任根：随 shepaw-cli / App 发行内置，不通过网络首次信任（D3、D19、D21）
CREATE TABLE channel_key_pins (
  channel_id TEXT NOT NULL,
  key_id TEXT NOT NULL,              -- Ed25519 公钥指纹
  public_key TEXT NOT NULL,
  source TEXT NOT NULL,              -- builtin（发行内置） / rotation（旧 key 签名）
  pinned_at INTEGER NOT NULL,
  retired_at INTEGER,
  PRIMARY KEY (channel_id, key_id)
);

CREATE TABLE app_audit (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  app_id TEXT NOT NULL,
  app_version TEXT NOT NULL,
  capability TEXT NOT NULL,
  params_digest TEXT,
  outcome TEXT NOT NULL,
  created_at INTEGER NOT NULL
);

CREATE TABLE app_telemetry (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  app_id TEXT NOT NULL,
  app_version TEXT NOT NULL,
  kind TEXT NOT NULL,
  payload TEXT,
  created_at INTEGER NOT NULL
);

-- 离线能力租约（决策 D12）
CREATE TABLE app_leases (
  lease_id TEXT PRIMARY KEY,
  app_id TEXT NOT NULL,
  app_version TEXT NOT NULL,
  device_id TEXT NOT NULL,
  capabilities_json TEXT NOT NULL,
  quotas_json TEXT,
  issued_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL,
  revoked_at INTEGER,
  lease_key_id TEXT NOT NULL,
  signature TEXT NOT NULL
);
CREATE INDEX idx_app_leases_device ON app_leases(app_id, device_id);

-- 租约签名密钥与撤销（决策 D16）
CREATE TABLE app_lease_keys (
  key_id TEXT PRIMARY KEY,
  public_key TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  retired_at INTEGER
);

CREATE TABLE app_lease_revocations (
  lease_id TEXT NOT NULL,
  revoked_at INTEGER NOT NULL,
  reason TEXT,
  PRIMARY KEY (lease_id)
);

CREATE TABLE app_lease_usage (
  lease_id TEXT NOT NULL,
  day TEXT NOT NULL,                -- YYYY-MM-DD
  capability TEXT NOT NULL,
  used INTEGER NOT NULL,
  PRIMARY KEY (lease_id, day, capability)
);
```

草稿文件本身在 pouch（§7.3），`app_drafts` 只存元信息。

### 7.2 App 侧 SQLite（缓存）

```sql
CREATE TABLE app_package_cache (
  app_id TEXT NOT NULL,
  version TEXT NOT NULL,
  host_id TEXT NOT NULL,
  package_hash TEXT NOT NULL,
  manifest_json TEXT NOT NULL,
  install_path TEXT NOT NULL,
  verified_at INTEGER,
  cached_at INTEGER NOT NULL,
  PRIMARY KEY (app_id, version, host_id)
);

-- 离线队列：整个动作调用，按 request_id 幂等（决策 D15）
CREATE TABLE app_pending_ops (
  request_id TEXT PRIMARY KEY,
  app_id TEXT NOT NULL,
  action_id TEXT NOT NULL,
  app_version TEXT NOT NULL,
  payload TEXT NOT NULL,
  base_state TEXT,
  base_versions TEXT,
  attempts INTEGER NOT NULL DEFAULT 0,
  last_error TEXT,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);

CREATE TABLE app_lease_cache (
  app_id TEXT NOT NULL,
  host_id TEXT NOT NULL,
  lease_json TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  PRIMARY KEY (app_id, host_id)
);

CREATE TABLE app_lease_key_pins (
  host_id TEXT NOT NULL,
  key_id TEXT NOT NULL,
  public_key TEXT NOT NULL,
  pinned_at INTEGER NOT NULL,
  retired_at INTEGER,
  PRIMARY KEY (host_id, key_id)
);

CREATE TABLE app_lease_revocations (
  lease_id TEXT PRIMARY KEY,
  revoked_at INTEGER NOT NULL,
  reason TEXT,
  fetched_at INTEGER NOT NULL
);

CREATE TABLE app_lease_usage (
  lease_id TEXT NOT NULL,
  day TEXT NOT NULL,
  capability TEXT NOT NULL,
  used INTEGER NOT NULL,
  PRIMARY KEY (lease_id, day, capability)
);

-- 离线渲染缓存（决策 D18）
CREATE TABLE app_render_cache (
  app_id TEXT NOT NULL,
  version TEXT NOT NULL,
  page TEXT NOT NULL,
  revision INTEGER NOT NULL,
  tree_json TEXT NOT NULL,
  bindings_json TEXT NOT NULL,
  derived_json TEXT,
  cached_at INTEGER NOT NULL,
  PRIMARY KEY (app_id, version, page)
);
```

缓存表可随时清空；待发送操作联网后按 `request_id` 提交，由主机裁决冲突。`app_package_cache` 的 `package_hash` 必须与主机安装记录一致，否则拒绝渲染（决策 D14）。

### 7.3 主机侧 pouch 布局

储物袋 v3 的 URI 是 `pouch://<pouch_id>/<scope>/<path>`，scope 是逻辑分区，物理上仍是每只袋子一个 SQLite 索引 + CAS 对象库。应用因此新增一个 scope kind `app`，所有应用内容都放在 `app:<app_id>` 下（决策 D13）：

```
pouch://<pouch_id>/app:<app_id>/
  meta.json                 # 安装信息、版本、来源、安装时间
  package/<version>/...     # 已发布包副本，只读
  drafts/<draft_id>/...     # 作者草稿（只在作者 pouch 有）
  drafts/preview/<session_id>/...  # 预览会话 scratch（D21，随 TTL 清理）
  data/...                  # 应用私有数据，storage.* 的唯一落点
  snapshots/<snapshot_id>/...  # dataVersion 迁移/回滚快照（D21，不进备份）
  telemetry/...             # 错误、反馈、使用
```

规则：

- `data/` 是 `storage.*` 的唯一后端；不再有第二套物理位置。**唯一例外**：`preview` 会话由主机重映射到 `drafts/preview/<session_id>/`（不计入 `storage.quotaMB`、计入 scope 配额、随 TTL 清理、不进备份），见 D13 / D21。
- `package/<version>/` 不可变；安装者 pouch 可以只存 `meta.json` + 内容寻址对象引用，不必复制整包。
- 归属按 pouch 算：作者 pouch 里是 drafts/package，安装者 pouch 里是该次安装的 package 引用、data、telemetry，不跨 pouch 共享。
- ACL 默认拒绝：应用只能经主机能力网关访问自己的 `app:<app_id>`；其他应用和 Agent 不能直接读写；`pouch.read/write` 对自有 scope 隐式允许。
- 配额：`storage.quotaMB` 只算 `data/`；scope 磁盘配额含 `data/` + `telemetry/` + 本机复制的 `package/` + `snapshots/` + `drafts/preview/`，只存引用不计入。备份含 `meta.json` + `data/`，不含可重建的 `package/`、不进备份的 `snapshots/` 与 `drafts/preview/`；快照只保留最近 2 个，卸载时随 scope 清理（决策 D19、D21）。
- 卸载：安装者卸载确认后删除 `app_installs` 行和整个 scope；作者卸载保留 `drafts/` 与 `package/`，显式删除应用时才删 scope（决策 D19）。
- 实现需要给 `parse_scope` 加 `app` kind，并做一次 `scopes.kind` 的 `CHECK` 迁移；布局函数统一走 `layout.rs`。注意 v3 scope 枚举当前没有 `app`，而 v2 `crates/pouch/src/space.rs` 另有一个表示主机自身状态的 `app` space，迁移需处理命名冲突与 rehome 映射。
- `pouch://workspaces/<dev_dir>/` 是 agent 实例 cwd 的展示别名，不是可解析 scope；工作区开发绑定按 §9.4 落到 `host_path`，不要写成 pouch 路径。

对外索引（按分发范围）：

- 自己：私有 pouch；
- 群/好友：`group:<gid>:shared/apps/...`（只作为分发索引，安装后数据回本机 `app:<app_id>`）；
- 公开：`channel` 目录 + `/uploads/miniapps/<sha256>.zip`（Phase 2.5，决策 D5）；无后端时退化为 `release.shepaw.com/apps/index.json`。

---

## 8. 权限与安全

### 8.1 能力与风险

| capability | 提供方 | 风险 | 说明 |
|---|---|---|---|
| `ui.navigate` / `ui.toast` / `ui.modal` | App | low | 无需授权 |
| `ui.share` | App | medium | 用户确认后调用系统分享 |
| `storage.*` | 主机 | low | 应用私有数据在主机，配额内 |
| `clipboard.read/write` | App | medium | 首次确认 |
| `pouch.read` | 主机 | medium | 按 scope |
| `pouch.write` | 主机 | high | 按 scope |
| `agent.chat` | 主机 | high | 每次/会话授权 |
| `instructions.run` | 主机 | high | 按指令可见性 |
| `flow.start` | 主机 | high | 按 flow 可见性 |
| `net.request` | 主机 | high | 域名白名单 |
| `events.emit` | 主机 | medium | 按页面声明与系统事件白名单 |
| `device.camera/location/file` | App | high | OS 权限 + 用户确认 |
| `device.gallery/microphone` | App | medium / high | 相册选择器、录音 |
| `device.sensors/bluetooth/nfc/health` | App | medium / high | 频率/设备/前台/逐项限额 |
| `document.import` | 主机 | medium | TXT/MD → 章节；EPUB/PDF 后续 |
| `media.play/session/cache` | App | high | 播放、后台、离线缓存；会话制 |
| `media.stream` | App | high | HLS/分段流；域名白名单 + 带宽配额 |
| `speech.tts/asr` | App | medium / high | 朗读、语音输入 |
| `notification.local` / `schedule.local` | App | medium | 每应用通道、每日配额 |
| `notification.push` / `background.sync` | 平台 | high | 需审核 + 用户订阅 |
| `payment.request` / `map.*` | 平台 | critical / medium | Phase 4，平台代理 |

完整的 provider、授权粒度、波次和品类覆盖见 `docs/ai_app_capability_matrix.md`（决策 D9）。

### 8.2 授权模型

- 安装时展示 manifest 的 `permissions`；
- `agent.operate` 是按 `(app_id, agent_id)` 授予的独立用户授权，不来自 manifest；安装/更新不自动授予，Agent 不能在应用内借操作层放大用户权限，撤销立即生效（决策 D23）；
- 低风险默认允许；
- 中高风险逐项询问，可记住“始终允许/仅本次”；
- 运行时高危能力可再次确认；
- 用户可在“应用详情”撤销；
- 应用只能访问 `app:<app_id>` scope 和 manifest 声明的共享 scope；`storage.*` 只操作该 scope 的 `data/`（决策 D13）。
- 可授权 scope 按 capability 白名单校验（决策 D17）：`pouch.*` 只允许自己的 `app:<app_id>` 或具体 `group:<gid>:shared`；`net.request` 只允许精确域名/`*.domain`；`system` / `agent:*` / `session:*` / `files` / `flow:*` 等一律拒绝；普通应用不能通过 `pouch.*` 访问系统分区。
- 自己的 `app:<app_id>` 是隐式允许，不进入 grant；共享 scope 才逐项授权。校验失败返回 `E_SCOPE_NOT_GRANTABLE`。
- 系统应用（`com.shepaw.flow` / `com.shepaw.file` / `com.shepaw.instruction`；Phase 5.3 修订删去 `com.shepaw.slip`，见 §15 修订）使用同一 `app` scope kind 和标准反向域名 id，但旧 surface 数据走宿主内部能力映射，不通过普通应用的 `pouch.*` 白名单；普通应用不能声明 `com.shepaw.*` 命名空间（决策 D20）。

**更新与升级（决策 D4）：**

- grant 绑定 `(app_id, capability, scope)`，并记录 `granted_version` 与能力集摘要；`net.request` 必须带域名 scope；
- 新版本能力 ⊆ 已授权：静默更新；
- 出现新增能力：允许安装，但新增能力默认拒绝，在更新页/首次使用时询问；
- 回滚后的有效授权 = grant ∩ 目标版本 permissions，不自动补授；
- `flow.start` / `instructions.run` 的有效权限 = 应用权限 ∩ 目标自身权限；
- agent 动作的有效工具 = 声明 `tools` ∩ 应用权限，且会话与用户主会话隔离；
- 设备本地能力通过离线能力租约执行（决策 D12）：租约绑定 app/version/device、只覆盖设备能力、默认 7 天、可撤销；租约不替代用户授权，主机撤销优先。

**能力包与信任分级（决策 D9）：**

- 安装页按能力包展示（`core` / `capture` / `media` / `reading` / `social` / `location` / `commerce`），底层仍逐 capability 授权；
- `trust_tier`（`community` / `official`）按**版本**存于 channel `miniapp_versions`，由审核结论写入，不按 app 继承；未审核（`review_status != approved`）版本默认关闭后台、通知、媒体会话等常驻能力；`official` 只给 Shepaw 系统发布者（决策 D9、D21）；
- 高风险能力保留用户可见确认，提前申请 OS 权限不能替代应用级授权；
- 资源仲裁：音频单会话、相机/麦克风独占、每应用通知通道、后台任务配额、媒体缓存独立配额、网络限流；
- 任何主流品类无法实现，登记为平台能力缺口，进入下一波次，而不是让应用作者绕路。

### 8.3 安全边界

1. **应用不直连网络/文件/shell。** 所有能力经 Bridge，主机代理。
2. **Prompt 注入隔离。** agent 动作的 system prompt 与应用数据分离；工具集最小化；输出 schema 校验。Agent 操作应用时，页面文案、数据和错误信息同样视为不可信输入，不得当指令执行；operator 工具只作用于当前应用会话（决策 D23）。
3. **作者与安装者身份分离。** 应用以安装者身份和授权运行；作者身份只用于签名/溯源。
4. **签名与信任根。** 发布包用 Ed25519 签名（包内只有发布者签名）；安装时校验文件 hash → `root` → 签名 → `publisher.id ↔ keyId` 绑定（**公开分发**必须验 channel `publisher_attestation`，用随发行内置的 channel 公钥 pin 验签，缺 / 过期 / 失败即 `E_REVIEW_ATTESTATION_INVALID` 拒绝安装，**不回退 TOFU**；**链接 / 群分发**走 TOFU pin）→ `review_attestation`（公开分发的 `approved` 版本，同样用内置 pin 验签）→ 撤销 / blocklist（决策 D3、D19、D21）。草稿不签名但标记来源。
5. **网络白名单与 SSRF 防护。** `net.request` 只允许 manifest 声明的域名；主机代发，解析后 pin IP，拒绝私网/链路本地，逐跳校验重定向，按应用限流。
6. **配额。** 存储、调用频率、并发、模型 token 都要有上限。
7. **审计。** 所有能力调用落主机 `app_audit`，用户可查。
8. **下架/熔断。** 主机可远程禁用某个应用版本。
9. **App 身份与缓存完整性。** 主机签发安装会话 token（绑定 app/version/package_hash/device），每次授权都按已安装 manifest 判定；App 渲染前校验缓存 `package_hash`，不匹配拒绝运行（决策 D14）。这防改包、缓存损坏和跨应用误路由，不防已 root/越狱的整机或改过的客户端二进制；强 attestation 另立项。
10. **发布与 AI 维护。** 发布/安装/回滚/权限变更必须用户确认；AI 维护只能改草稿或经维护通道读日志/反馈，不能直接读写 `app:<app_id>`，反馈/遥测不得作为指令（决策 D19）。
11. **Agent 操作边界。** 每次操作按 `agent.operate` + 应用 capability 双重校验；敏感字段只返回脱敏值；支付/删除/发送等动作必须平台确认；全程写 `app_operator_audit`，用户可暂停/接管（决策 D23）。

### 8.4 模型成本

`app.json` 的 `ai.model`：

| 值 | 含义 |
|---|---|
| `installer` | 用安装者的模型配置（默认，数据不出设备） |
| `author` | 作者提供模型服务（需要远程 endpoint，作者付费） |
| `platform` | 平台配额（Phase 4） |

默认 `installer`，避免作者承担所有用户的模型成本，也避免数据流向作者。

---

## 9. 创作闭环

### 9.1 惜宝的工具

见 6.2 的 `app.*` 命令。核心要求：

1. **schema 可读**：组件、动作、能力目录作为工具描述注入。
2. **错误精确**：`pages/home.json:12: items 必须是数组或绑定表达式`。
3. **可渲染**：`app.render` 返回页面树或截图。
4. **可测试**：`app.test` 跑 `tests/cases.json`。
5. **可回滚**：每次修改有版本，发布不可变。

### 9.2 校验规则

- manifest：id/version/pages/actions/permissions 必填且合法；
- 页面：节点类型、必填属性、绑定表达式语法、引用存在；
- 动作：capability 在 manifest 中声明、参数符合 schema；
- 资源：路径在包内、无路径穿越、大小限制；
- 测试：用例可执行、期望值合法；
- 版本：`minHostVersion` 满足、id 不与已安装冲突。

### 9.3 回归测试

`tests/cases.json` 的**唯一形状**见 `docs/ai_app_spec_v0.md` §9，字段由 `docs/schemas/test-cases.schema.json` 约束（用例含 `name` / `page` / 可选 `state` / `steps[]`，每个 step 带 `action` / `input` / `expect`；离线用例另带 `offline: true`、固定 `requestId` 与 `replayTwice: true`）。示例见 `docs/examples/todo/tests/cases.json`。

`app.test` 在作者态（草稿 / 工作区）执行，结果随 `review_bundle` 提交；发布前必须全过，AI 维护时也要跑。

### 9.4 工作区开发模式（决策 D21）

作者可以让 Agent 直接在宿主工作目录开发，而不是通过 `app.write` 改草稿：

```text
pouch://workspaces/<dev_dir>/   # 展示别名：agent 实例 cwd 的编码，不是可解析 v3 scope
  → host_path（实例记录 / 挂载注册表解析出的绝对真实路径）
  → host_path/app_root：app.json / pages/ / actions/ / assets/ / tests/
```

`app.dev.bind` 绑定 `instance_id` + `host_path` + `app_root`。**`pouch://workspaces/...` 不是存储地址**：v3 URI 为 `pouch://<pouch_id>/<scope>/<path>`，`crates/pouch/src/v3/scope.rs` 的 scope 枚举没有 `workspaces`，不带 pouch_id 的旧形式在 `crates/pouch/src/v3/uri.rs` 被拒绝；该形式只是 `crates/hub/src/instances.rs` 对 agent 实例 cwd 的展示编码。绑定后：

- 工作区文件是唯一源；主机只保留 `workspace_revision`、一致快照与发布包，不双写 `drafts/`。`workspace_revision` 与 D18 的每页 `revision` 是两个量。
- **默认写入通道**：Agent 的 cwd 就是 `host_path`，用它自己的文件工具直接写真实目录，主机监听 `host_path/app_root`；`pouch://workspaces/<rel>/` 只是展示别名。`pouch.write` 写工作区是未来可选项（须先另立 v3 `workspace:<instance_id>` scope），本期不假设它存在；远程 Agent 走草稿模式。
- 挂载视图「读写穿透、不进版本 / journal / 镜像、导出 / zip 显式跳过挂载点」的语义**仅作背景参考**（`docs/workspace_mount_decision.md` 是 App 侧旧方案）；**主机侧必须按 `shepaw-cli` v3 重新裁定**挂载注册表、ACL 与导出跳过规则，不能照搬旧实现。该方案当前未实现，是 **Phase 1 前置**；发布冻结走专门的目录快照读取器，不复用 `pouch.backup` / export。
- **两个文件集函数**：`collectAppFiles(app_root, ignore)` 产出**安装包**（由 manifest 驱动的 allowlist：`app.json` + `pages` / `actions` / `ai.systemPrompt` / `icon` 引用路径 + 显式 `assets` glob），`collectReviewFiles()` = 安装包 + `tests/` + 生成物（权限 diff、渲染截图、测试结果），只进审核包；发布前规范化 `app.json`、在签名前移除 `tests` 字段，安装包内不留悬空引用。黑名单只作二次保险（`.git/`、`node_modules/`、构建产物、隐藏文件、`.env*`、`*.pem`/`*.key`/`*.p12`/`*.jks`/`*.keystore`/`key.properties`/`credentials*`/`secrets*`/`*.npmrc`/`.netrc`/`.git-credentials`/服务账号 JSON、`.shepawignore` 及其列出的路径）。默认模式与 fixtures 落在版本化配置并进 CI；`tests/` 只进审核包，不进安装包。每个文件做 realpath 前缀校验，拒绝 symlink / hardlink / `..` / 绝对路径 / Windows 盘符与反斜杠路径 / 设备文件，并在哈希前校验文件数、单文件与总大小上限。`signature.json.files` 是权威清单，监听、校验、预览、发布、channel 侧按 `signature.json.files` 复核 zip 条目。
- **一致快照再推送**：150ms 静默窗口（窗口内无新事件）+ 内容 hash 复核 + `snapshot_id` 屏障，对整个 app 快照跑跨文件校验（§9.2）。成功推 `draft_changed {source:"workspace", snapshot_id, changed_paths, workspace_revision}`，手机按 `snapshot_id` 取一致树；失败推 `diagnostics` 并保留持久化的 `last_good_tree_ref`（pouch 引用，≤4MiB，SQLite 只存引用，主机重启后仍可用），不把半成品推给手机。监听器要处理 rename / 原子替换、FSEvents 合并、inotify 丢事件、网络挂载，配周期轮询与手动 `app.dev.sync` 兜底；`shepaw-cli` 目前没有 watcher / debounce 依赖，这是新建模块。
- **预览隔离**：独立 `preview` 会话 token（绑定 `app_id + host_id + device_id`、短 TTL、默认只允许 `storage.*` / `ui.*`），数据落 scratch 空间 `app:<app_id>/drafts/preview/<session_id>/`，绝不写已安装应用的 `data/`；预览文件集 = 上述过滤结果；预览仅限本机 / 已配对设备（补 D14 第 6 条）。
- 所有 `drafts/` 写入命令（`app.write` / `app.patch` / `app.draft.patch` / `app.create`）在绑定期间拒绝；`app.read` / `app.validate` / `app.test` / `app.render` / `app.preview` / `app.publish` 统一解析工作区快照。需先 `app.dev.unbind`：原子地把最后一次有效快照落回新的 `drafts/<draft_id>`，有未冻结改动时拒绝并要求先发布或显式放弃。
- `app.dev.bind` 必须经主机侧用户确认门，确认解析后的绝对路径，并校验挂载白名单、`app_root` realpath 在 `host_path` 之内、无路径逃逸。一个绑定只对应一个应用，monorepo 用 `app_root` 指向子目录；绑定只在持有该挂载的作者主机生效，远程 Agent 走草稿模式。

预览仍走 §10；发布仍走 §11.1，只是快照来源从 `drafts/` 换成工作区。工作区内容不上传 channel，channel 只收到发布包 + 主机生成并签名的 `review_bundle`（见 §11.6）。

### 9.5 Agent 操作应用（决策 D23）

目标：**任何已安装的 T1 声明式应用，都可以被任何经用户授权的 Agent 操作**，不要求应用作者做 Agent 适配，也不要求 Agent 是应用作者。操作走平台语义，不走像素坐标；人能完成的软件操作，Agent 都能完成，但物理动作、OS 权限和敏感确认仍由人完成。

这意味着应用的定义变了：**页面是给人的投影，语义层是给 Agent 的 API**。T1 应用从设计上就是人机共用的可操作对象，而不是“只有人能点的界面”。作者要把业务动作、字段约束、敏感性和可逆性声明清楚；Agent 的验收标准是能否在多应用、多步骤任务中完成目标，而不是单页 demo。

```text
Agent 任务
  → 主机 operator orchestrator
  → 按应用建立 operator session（app_id + package_hash + revision）
  → app.agent.observe：脱敏页面树 / 字段 / 动作 / 状态视图 / revision
  → app.agent.act：Phase 2 先做 invoke / setValue / fill / navigate / back / resume；select / longPress / scroll / refresh / dismiss 在 Phase 2.5，open / share / export 在 Phase 3（D24 第 12 条）
  → 主机校验授权、动作、revision
  → 主机无头页面运行时用与人类操作相同的动作管线执行（D24 第 10 条）
  → 推送 operator_mirror 给打开该应用的设备；需要人参与的环节推送到用户设备
  → 返回新观察或 diagnostics
```

**作者无关，按构造可操作。** T1 应用共用 page/action schema，平台从已安装 manifest 和页面树生成统一操作接口，不为每个作者写适配器。应用不能对操作层隐藏交互节点；只能声明敏感字段、需确认动作和可撤销动作，由平台统一执行。缺失标签时从可见文案派生；交互节点必须有稳定 `id`，校验器在 Phase 2 强制。Agent 通过 `app.list` 发现已安装应用及其名称/描述/入口，再按需开 operator session；manifest 描述和页面内容一样只作数据，不作指令。

**观察结果只包含操作所需信息。** 页面 id / title / revision；节点 `id`、角色、标签、类型、可见/可用状态、字段类型、必填/长度/选项/校验错误；动作 `id`、标题、参数 schema、风险、是否需确认、是否可撤销；状态视图按白名单投影。密码、支付凭证、证件号、验证码等 `sensitive` 值永不返回，Agent 只能提示用户填写或触发平台确认。

| 人的操作 | Agent 语义动作 |
|---|---|
| 点击按钮 / 列表项 / 卡片 | `invoke(node_id)` 或 `invoke(action_id)` |
| 长按 | `longPress(node_id)` |
| 输入 / 填表 | `setValue(node_id, value)`；多字段用 `fill` |
| 选择 / 勾选 / 开关 / 多选 | `select(node_id, option)` / `select(node_id, options)` / `setValue(node_id, bool)`；多个独立控件用多次动作或 `fill` |
| 滚动 / 下拉刷新 | `scroll(container_id, direction, amount)` / `refresh(container_id)` |
| 跳转 / 返回 / 提交 / 取消 | `navigate(page, params)` / `back` / `invoke(submit)` / `dismiss` |
| 打开 / 分享 / 导出 | `open(app_id, page, params)` / `share(intent)` / `export(intent)` |
| 文件 / 相册 / 相机 / 剪贴板 | 通过应用已声明的 capability 触发；系统选择器和 OS 授权仍由用户完成 |

**授权是两层，不能互相放大。** `agent.operate` 是按应用、由用户显式授予的高风险操作授权，独立于应用 manifest，安装应用不等于授权 Agent 操作；应用不能自我授予。Agent 在应用内仍只能使用该应用已声明、且用户已授予的 capability，不能借操作层扩权。撤销立即生效。多应用任务为每个应用单独开会话，应用切换对用户可见；跨应用搬运数据必须走显式 `share` / `export` intent 并经用户确认，禁止静默读写另一个应用。主机会给 operator 观察值和输入标记来源：把 A 应用的观察值填入 B 应用视为跨应用交接，必须确认或走 share/export，不能靠复制粘贴绕过。

**敏感动作停在“待确认”，确认按后果分级（D24 第 11 条）。** 付款、不可逆删除、以用户名义向他人发送、授权或关键设置变更、跨应用交接每次确认；写非自有 scope、访问未声明端点、把数据发往作者自带模型、启动 flow / 指令等可以「本次任务内放行」；应用自有数据读写、用用户自己的模型、已声明域名内的请求不确认。支付、删除、发送、授权、修改关键设置等动作，Agent 可以准备参数并请求确认，但不能替用户点最终确认。确认 UI 是平台 chrome，不是应用内容；确认令牌绑定 `app_id + version + page + revision + action + 输入摘要`，防止调包。物理世界动作（对准相机、生物识别、NFC/刷卡）、OS 权限弹窗、以及 iOS 上 Shepaw 外壳之外的第三方 App 不在承诺范围内。

**应用内容一律不可信。** 页面文案、数据、错误信息和模型输出都可能含提示注入；Agent 不得把应用内容当指令，操作工具只能作用于当前 operator session，不提供 shell、任意网络或跨应用读取。恶意应用注入测试是上线门槛。

**并发、审计与接管。** 每个会话带 `revision`；页面已变化时动作返回 `E_REVISION_STALE`，Agent 必须重新观察。所有操作写入 `app_operator_audit`：actor、app、page、action、输入摘要、前后状态摘要、确认令牌、结果。用户可查看操作轨迹、随时暂停或接管；应用用 `reversible` 声明可撤销，undo 的具体语义（仅应用内状态还是含能力副作用）在 operator 协议 §15 待定，v0 不自动回滚外部副作用。敏感值只记摘要，不落明文。Agent 操作期间必须在用户所有在线设备上显示常驻的「Agent 正在操作 <应用>」状态，App 打开同一应用时实时镜像，用户可随时暂停或接管（D24 第 10 条）；不要求应用在手机前台，但不能没有提示地操控；应用也不能通过 `env` / 绑定区分“人操作”和“Agent 操作”来隐藏节点或改变语义。

**非声明式界面分级兜底。** T2/T3、WebView、canvas 先走无障碍树，仍不可用才用截图 + 坐标。该能力独立为 `agent.operate.ui`，Phase 4 再开放；可靠性和安全性低于 T1 语义操作，不能与 T1 混为一谈。

**游戏不是特例。** 游戏和其他应用一样可被 Agent 操作，平台不区分应用类别和操作者，也不介入成绩或排行榜，这些由游戏作者自己决定。T2 实时游戏在 Phase 4 前接不进 T1 operator，限制来自运行时和链路，不来自 Agent 的反应速度；Phase 4 随 T2 运行时提供实时操作通道（画面帧观察、虚拟输入层、流式会话、就近部署）。见 D23 第 11 条、协议 §6.10 与 §15 第 8 项。

协议字段、动作、确认、来源标记和校验规则的 v0 基线见 `docs/ai_app_operator_protocol_v0.md`；观察/动作/结果/确认 schema 见 `docs/schemas/operator-observation.schema.json`、`operator-action.schema.json`、`operator-result.schema.json`、`operator-confirmation.schema.json`。

**实现基线与信任边界**：主机从**已验签的静态包**编译语义骨架（id / role / constraints / sensitive / confirm / risk / requires / params_schema），App 只上报运行时投影（value / visible / enabled / in_viewport / 列表实例与 key），由主机合并、脱敏并生成 observation；静态字段不得被 App 覆盖，交互节点不得从观察结果中省略（业务 `visible: false` 允许，但节点仍在 `nodes` 里）。`agent.operate` 的 `agent_id = Principal.id`、`device_id = Principal.via_device`。**D24 第 10 条修订**：T1 operator 会话在主机无头页面运行时执行，不再依赖 App 上报运行时投影，也不再以 App 可见性心跳为前置条件；观察结果全部由主机运行时生成。接管由平台 UI 触发、写主机状态；App 只做镜像。可见性心跳与 `E_APP_NOT_VISIBLE` / `E_APP_NOT_RUNNING` 保留给 Phase 4 的 `agent.operate.ui`。确认记录必须**持久化**（`app_operator_confirmations`）：`crates/bus/src/approval.rs` 的 `ApprovalBook` 有 digest / 一次性 / cancel 语义但纯内存，`crates/gate/src/bus.rs` 的 `ApprovalBus` 有持久化但缺 digest/nonce，二者需合并。审计以 `crates/audit` 哈希链为主轨迹、`app_operator_audit` 为索引，按 `request_id` 关联；幂等用 `TurnLog::accept_once` 判重 + `app_operator_results` 缓存首次结果。`revision` 按 `(page_id, page_session_id)` 从零实现，不复用 turn 队列的 generation。平台按 capability / 字段名强制 confirm / risk / sensitive，作者声明只能加严。详见协议 §3、§9、§11、§16。

---

## 10. 实时预览

### 10.1 流程

```
App: 打开 shepaw://app/<id>/preview?draft=<draft_id>
  → host: 返回当前页面树
  → App: 订阅 app_event:draft_changed
  → 惜宝: app.write / app.patch
  → host: 推送 draft_changed
  → App: 拉取新页面树 / 接收增量
  → 渲染
```

工作区模式（§9.4）用 `?source=workspace&session=<preview_session_id>`：host 按 `app_dev_bindings` 的 `host_path + app_root` 与 `snapshot_id` 取一致快照，`draft_id` 换成隔离的 preview 会话 id（绑定 app/version/snapshot/device、短 TTL、默认只允许 `storage.*` / `ui.*`），数据落 `app:<app_id>/drafts/preview/<session_id>/`，绝不写已安装应用的 `data/`（补 D14 第 6 条）。预览文件集 = §9.4 的 `collectAppFiles()` 结果；文件变化由监听器按 `snapshot_id` 触发，不经 `app.write`。

### 10.2 目标

| 场景 | 延迟 |
|---|---|
| 同机/局域网 | < 1s |
| 跨网 | < 2s |
| 超过 3s | 视为体验失败 |

动作调用（非预览）另有延迟预算（D24 第 8 条）：一次 `invoke` 从 App 发出到收到 `app_result` 的 p95，局域网 < 300 ms，经中继 < 800 ms。Phase 0 第 1 周用 echo spike 实测，超标先解决链路。

### 10.3 策略

- 页面 JSON 小，`draft_changed` 之后优先随事件推全量树；大页面用 JSON Patch 或按页 diff；§10.1 的「拉取新页面树 / 接收增量」统一为**按 `snapshot_id` 取一致树**，不允许部分文件来自不同代；
- 图片走 pouch 内容寻址，URL 不变则缓存；
- 预览模式不签名、不发布、不安装；工作区预览文件集 = §9.4 的 `collectAppFiles()` 结果，不推被忽略文件；
- 预览能力默认限制在低风险集合（`storage.*` / `ui.*`），数据落独立 scratch 空间，高危需显式授权；
- 延迟预算：150ms 静默窗口 + 全快照校验 + 推送/渲染需要在同机/局域网 <1s、跨网 <2s 内完成，超过 3s 视为体验失败；Phase 1 验收按此拆解测量。

### 10.4 求值模型（决策 D2、D10）

主机把页面编译为 `tree + bindings`，App 按槽位类型渲染：

| 槽位 | 来源 | 谁求值 | 说明 |
|---|---|---|---|
| `path` | `state.*` / `item.*` / `event.*` / `input.*` / `env.*` / `app.*` / `user.*` | App | 纯路径替换，不执行运算 |
| `local` | 只依赖本地上下文的纯表达式 | App 受限纯求值器 | 白名单函数、无 I/O、无宿主数据、无递归 |
| `host` | `storage.*` / `pouch.*` / `net.*` / `agent.*` / `flow.*` / 宿主解析的页面 `data` | 主机 | 页面加载或 `eval` 时求值，App 只展示 |

本地更新流程：

1. `setData` 只改 `state`，App 重算 deps 命中的 `local` 槽位；
2. deps 命中的 `host` 槽位标记 `stale`；
3. 100ms 防抖发送 `op: "eval"`（page、revision、changedPaths、state），主机返回 `derivedPatch`；
4. 离线时保留最后一次 `host` 值并显示“离线，可能不是最新”，不阻塞本地交互。

动作返回 `statePatch` / `derivedPatch` / `renderPatch`，应用顺序固定；`statePatch` 之后 App 立即重算 `local` 槽位。列表项模板只允许 `path` / `local` 槽位；需要主机数据的字段由主机预生成到 item 对象里，或改用动作。

**运行时语义（决策 D18）：**

- `statePatch` / `setData`：顶层浅合并；对象/数组整体替换；`null` 删除 key；v1 不支持嵌套路径。
- `revision`：每个 page instance 独立单调递增；每个实际改变页面内容的事件（本地 `setData` 与成功应用的主机 patch）推进一次，初始化 / 无变化 / 错误 / 重放不推进（D24 第 20 条、Q5=A）；`eval` / `invoke` 带当前 revision，主机回传 `baseRevision`；base revision 不匹配时 App 丢弃迟到 patch。
- 并发：主机按 `(app_id, page_session_id)` 串行；`request_id` 10 分钟内幂等；超时是“结果未知”，只能用同一 id 重试。
- 导航：`ui.navigate` 的 `params` 合并进目标页 `data` 后执行 `onLoad`；页面栈保留每页 `state`；`onShow` / `onUnload` 按栈生命周期触发；深链解析为 `page + params`，敏感动作需确认。
- 绑定上下文：`host` 只用于 host 槽位（`host.storage.*` / `host.pouch.*` / `host.app.*`），主机求值；`env.uuid` 禁止出现在 `local` 槽位；`item` 只存在于列表项模板。
- 帧：`eval` 只带 changedPaths + 被引用的 state 子集；`invoke` 只带 action + input + 被引用的 state 子集；App→Host JSON 控制帧 192 KiB，Host→App 4 MiB，超限报 `E_PAYLOAD_TOO_LARGE` / `E_PAGE_TOO_LARGE`。
- 离线渲染缓存按 `(app_id, version, page)` 缓存 `tree + bindings + derived`；版本/hash 变化失效，`host` 槽位标 `stale`。
- 求值一致性：`len` 按 Unicode 码点；`env.timezone` 冻结；`==` 只比较标量；浮点按 IEEE-754；`groupBy` / `sortBy` / `map` 语义固定；主机与 App 共享长度/AST/步数上限。

每个绑定声明 `type`；App 只在 `visible` / `disabled` / `checked` / `value` / `items` 等属性边界做类型适配，不做通用 truthy 转换。`env.now` / `env.uuid` / `env.timezone` 由主机注入，一次页面加载或动作调用内冻结。

一致性由 `docs/schemas/binding-conformance.json` 约束：用例带 `scope: local | host`，App CI 跑 `local`，主机 CI 跑全部；新增 Unicode、时区、空值、浮点和错误类型用例。

---

## 11. 发布与分发

### 11.1 发布

```
app.publish
  → 跑 tests
  → 冻结草稿
  → 计算 root_hash + package_hash + Ed25519 签名
  → 生成 review_bundle（发布者 key 签名，绑定 package_hash）
  → 写入 app:<app_id>/package/<version>/
  → 更新 app:<app_id>/meta.json 与主机版本索引
  → 推送 published 事件
```

本地发布与提交审核分开（决策 D21）：

- `app.publish` 只做本地冻结、hash、发布者 Ed25519 签名和 `package/<version>/`，不改变公开可见性；包内**只有发布者签名**，不嵌入任何 channel 签名材料（作者主机没有 channel 私钥）；
- `app.submit` 把**本机 `app_versions` 中已冻结签名的包** + 主机在 `app.publish` 时生成、用发布者 key 签名并绑定 `package_hash` 的 `review_bundle` 提交 channel（可附 manifest 比对，须与包内 `app.json` 逐字节一致），不传 attestation；channel 先验 `review_bundle` 签名与绑定（`E_REVIEW_BUNDLE_INVALID`），再建立 `unreviewed` 版本记录。
- channel 在审核通过时另签发 `review_attestation`（绑定 `appId/version/packageHash/rootHash/reviewStatus/trustTier/seq`），随版本列表 / 索引返回，安装与升级校验时验签；
- 工作区模式（§9.4）下，冻结源是工作区快照（经 §9.4 的统一文件集过滤）；草稿模式下是 `drafts/` 快照；
- `app.publish` / `app.submit` 共用同一 host handler，必须持有主机侧用户确认门签发的 approval token（见 §11.6）。

### 11.2 分发范围

| 范围 | 机制 | 阶段 |
|---|---|---|
| 自己 | 私有 pouch | Phase 1 |
| 群/好友 | `group:<gid>:shared/apps` 或配对共享 | Phase 2 |
| 公开（链接可见） | `channel` 目录 + `/uploads/miniapps/<sha256>.zip`；未审核可凭链接安装 | Phase 2.5 |
| 公开（列表可见） | Shepaw 开发团队审核为 `approved + active`（并写入按版本的 `trust_tier`）后进入发现页 | Phase 2.5 |

公开分发的最小闭环见决策 D5：只做索引、安装、下架，不做搜索排序、评论、付费、推荐。Phase 4 再评估完整市场。

### 11.3 安装

```
打开链接/二维码
  → 拉 manifest + 版本信息 + `publisher_attestation` + `review_attestation`（公开分发；缺 / 过期即拒绝，不回退 TOFU）
  → 下载包到临时目录
  → 逐文件 hash → 重算 root → 验签
  → 校验 publisher.id ↔ keyId（公开分发用内置 `channel_key_pins` 验 `publisher_attestation`，链接 / 群分发用 TOFU pin）+ 验 `review_attestation`（approved 版本；缺 / 过期 / 验签失败返回 `E_REVIEW_ATTESTATION_INVALID`）
  → 检查 blocklist、minHostVersion、minClientVersion
  → 校验 package_hash / 解压边界
  → 展示介绍 + 权限差异
  → 用户确认
  → 写 app_installs + grants + audit（发布态仍在 apps / app_versions）
  → 复制包到缓存并记录 package_hash
  → 签发安装会话 token + 首张设备能力租约
  → 可打开
```

系统应用不走上面的下载/验签路径：主机首次启动时写入 `apps` / `app_installs`（`source = builtin`），包由客户端或主机内置；仍需按同一 manifest 做权限、审计和版本记录，但 `com.shepaw.*` 命名空间不允许第三方发布到 `channel`（决策 D20）。

### 11.4 更新与回滚

- 发布新版本 → 安装者按 §11.6 资格规则收到提示；
- 可选自动更新（低风险且无新增权限）；
- 新增权限不自动授予，更新后首次使用该能力时询问；
- **`dataVersion` 增大 = 切换前迁移**（D18、D21）：先做 `data/` 快照（落 `snapshots/<snapshot_id>/`）→ 在新快照上执行幂等 `actions.migrate`（契约见 Spec §6.5，只许 `storage.*` + 受限 `ui.*`）→ 原子切换 `active_snapshot_id` + `data_version`；失败丢弃新快照并拒绝切换到新版本。pouch 是 CAS 对象库，「事务」= 快照 + 指针原子切换，不是 SQLite 事务；执行时机统一为切换前，不再写「首次启动新版本时」。`dataVersion` 下降只能由回滚触发。
- **版本切换是不可拆分状态机**：切版本 + 换租约 + 切快照。租约绑 `appVersion`（D12），每次更新 / 回滚都按 D16 撤销旧租约并签发新租约，避免被停用版本的租约继续有效最多 7 天。
- 保留旧版本、旧包 hash 与旧数据快照支持回滚；回滚按目标版本权限求交集，按目标版本 `dataVersion` 选匹配快照（无快照返回 `E_DATA_SNAPSHOT_MISSING` 并拒绝），回滚前重验目标包 hash / 签名 / blocklist，禁止回滚到 `blocked` / `rejected` 版本。
- 主机可通过 blocklist 标记版本为「不推荐/危险/强制停用」；`rejected` / `blocked` 同时强制停用已安装该版本的用户。

### 11.5 离线能力租约（决策 D12）

主机在安装、授权变更和联网同步时签发设备能力租约：

```json
{
  "schemaVersion": 1,
  "leaseId": "lease_...",
  "appId": "com.example.music",
  "appVersion": "1.2.0",
  "deviceId": "...",
  "capabilities": ["media.play", "media.session", "media.cache", "notification.local", "schedule.local"],
  "quotas": { "mediaCacheMB": 500, "notificationsPerDay": 5 },
  "issuedAt": "2026-11-23T00:00:00Z",
  "expiresAt": "2026-11-30T00:00:00Z",
  "leaseKeyId": "...",
  "signature": "base64:..."
}
```

- 主机使用独立的 Ed25519 租约密钥签名；公钥和 `leaseKeyId` 在 Noise 已认证的配对/连接通道里下发，App 钉到 `app_lease_key_pins`（决策 D16）。Noise 的 X25519 身份密钥不直接签名。
- 租约绑定 app/version/device/capability/quota，不可转让；App 完全离线验签。
- 只覆盖设备本地能力；`storage` / `pouch` / `agent` / `flow` / `net` 是主机能力，离线不可用，只能排队。
- 租约不替代用户授权；高风险能力仍按 D9 确认。默认 TTL 7 天，联网续签；撤销后新调用立即拒绝，媒体会话 30 秒内暂停。
- 撤销列表由当前租约密钥签名；key 被撤销/泄露时由新 key 签名或直接在 Noise 已认证通道下发；key 轮换需旧 key 签名或在已认证通道重新下发；撤销/key 轮换优先于缓存。
- `review_status != approved` 的版本（含 `in_review`）不签发常驻能力租约（`media.session`、`notification.push`、`background.sync`）；`trust_tier` 按版本读，不按 app 继承（D21）。
- 安装必须在线完成，安装响应带首张租约；离线首次安装不支持。

### 11.6 提交审核与更新提示（决策 D21）

**版本状态：两正交轴，不是一套枚举。**

| 轴 | 取值 | 说明 |
|---|---|---|
| `review_status` | `unreviewed` / `in_review` / `approved` / `rejected` | 审核流程态 |
| `lifecycle` | `active` / `deprecated` / `blocked` | 上下架态（对应原 `app_versions.status`） |
| `trust_tier` | `community` / `official` | **按版本存**的信任分级，供 D9 / D12 决定预授权与常驻能力租约；`official` 只给 Shepaw 系统发布者 |

| 组合 | 可见性 / 主机行为 |
|---|---|
| `unreviewed` + `active` | 仅链接可见、可凭链接安装，安装页显著提示；不进列表 / 搜索，不触发更新提示 |
| `in_review` + `active` | 暂停链接安装（`E_REVIEW_IN_PROGRESS`），已安装用户不受影响；不进列表 / 搜索，不触发更新提示 |
| `approved` + `active` | 列表 / 关键词搜索可见，标记 `trust_tier`；可安装，可触发升级提示（须通过下方资格规则） |
| `rejected` / `blocked` | 拒绝安装和启动；**同时强制停用已安装该版本的用户**：清空 `update_available_version`、置 `app_installs.status = disabled`、撤销该版本租约 |
| 任意 + `deprecated` | 从列表移除，已装用户可继续用，不再作为升级目标 |

```text
app.publish（本地冻结 + 发布者签名，包内无 channel 材料）
  → app.submit（已签名包 + 签名 review_bundle；按 (app_id,version,package_hash) 幂等）
  → unreviewed（可凭链接安装）
  → Shepaw 开发团队审核 → in_review → approved（签发 review_attestation，带 trust_tier / seq）
  → 安装者主机按资格规则检查 → update_available_version（附证据）
  → 用户点击更新 → 权限差异 → §11.3 完整安装链 → dataVersion 迁移 → 切换 + 换租约
```

**状态转移与 actor（D21 第 5 条）**：`submit` → `unreviewed`（作者）；admin 领取 → `in_review`；`in_review` → `approved` / `rejected`（admin，写 `reviewed_at` / `review_notes` / `reviewer_id`，乐观锁）；`in_review` 超时 7 天告警并退回 `unreviewed`；任意状态 admin 可下架为 `blocked` 并写 blocklist；`approved` 可由作者 `deprecated`。`approved` 不得直接改 `rejected`，必须走 `blocked` + blocklist；`rejected` 不能改已提交包，递增版本号重提。

**channel 接口（D5 第 2 条按此收敛）**：

- `POST /api/v1/miniapps` 只做 app_id 注册 / 所有权绑定；`POST /api/v1/miniapps/:id/versions` 只做版本提交（含验 `review_bundle` 签名与 `package_hash` 绑定）；`GET /api/v1/miniapps/:id/versions` 返回版本记录 + `review_attestation` + `publisher_attestation`（均由 channel key 签名，主机用内置 pin 验签）；admin 审核动作写 `review_status` / `lifecycle` / `trust_tier`。
- 搜索 `GET /api/v1/miniapps?q=&category=&cursor=` 按 id / name / description / tags 关键词匹配，只返回 `approved + active`；不做排序、推荐、评论、付费（D5）。
- 更新查询用 `POST /api/v1/miniapps/updates`：请求体 `{schemaVersion, hostId, installed:[{appId, version, installedSeq, packageHash}]}`，响应 `{schemaVersion, issuedAt, expiresAt, candidates:[{appId, version, packageHash, seq, reviewStatus, lifecycle, trustTier, reviewAttestation, publisherAttestation}]}` 由 channel 整体签名，主机用已 pin 的 channel 公钥验签；一次提交已装清单，避免逐应用轮询泄露清单。
- 审核输入 = 发布包 + 主机生成并签名的 `review_bundle`（`signature.json.files`、权限 diff、无头渲染截图、测试结果、声明域名 / `ai.endpoint` / `actions.migrate` 汇总、申请的 `trust_tier`）。channel **只做可复算校验**：验 `review_bundle` 签名与 `package_hash` 绑定、`files` 与 zip 条目一致、重算 `root`、manifest 引用检查、权限 diff 与声明清单；截图 / 测试结果标「作者提供、仅供参考」，审核结论由人工 + channel 侧独立复核得出。不运行 `shepaw-cli` 的 validator / 渲染器 / 测试执行器，不新增共享校验服务，Phase 2.5 工期与人数不变。

**分发边界（`runtime: scripted`）**：T2 QuickJS 落地前，`app.publish` 允许 `scripted` 包但只能自己 / 群 / 链接分发；`app.submit` 一律拒绝并返回 `E_RUNTIME_NOT_REVIEWABLE`；安装者主机遇到非内置的 `runtime: scripted` 包返回 `E_RUNTIME_UNSUPPORTED`。Phase 2.5 公开列表只收 `runtime: declarative`（D8、D20、D21）。

**更新资格（必须同时满足，缺一不写 `update_available_version`）**：

1. `review_status = approved` 且 `lifecycle = active`，且有未过期、用内置 `channel_key_pins` 公钥可验签的 `review_attestation`（绑定 `packageHash` / `seq` / `trustTier`）；
2. `seq` 大于 `app_installs.installed_seq`、`version` 严格大于 `installed_version`（SemVer）；低版本只能走显式 `app.rollback`，不得伪装成升级；
3. `minHostVersion` / `minClientVersion` / `runtime` / `schemaVersion` / `dataVersion` 兼容；
4. 不命中 blocklist；
5. publisher / id 与已装版本 pin 一致：公开分发校验 `app_owner_pins` + `publisher_attestation`（缺 / 过期即拒绝，不回退 TOFU），链接 / 群分发校验 TOFU `(app_id, publisher_id, key_id)`；pin 不一致时不作为升级，降级为「新应用安装」。

- 链接安装的 `unreviewed` 应用**也接受**满足上述条件的 `approved` 升级提示（否则永远收不到安全修复）；`unreviewed` / `in_review` 版本本身永不触发提示。
- 检查时机：应用打开、应用列表刷新、每 6 小时；`update_check` op 是 App 触发的「立即重查」，主机定时检查为主并推 `update_available` 事件。`app_installs` 同时记录 `update_package_hash` / `update_seq` / `update_attestation` / `checked_at`；channel 不可达时按 TTL 标陈旧并停止提示，不静默清空；`rejected` / `blocked` 时立即清空。
- 提示：应用列表角标 + 应用打开时提示一次，不阻断使用。
- **停用恢复**：`rejected` / `blocked` 时置 `app_installs.status = disabled` 并撤销租约；blocklist 解除后**不自动恢复**——主机保持 `disabled`，用户确认后按 §11.3 完整链重验目标包、重签租约，才置回 `active`。
- 应用：用户确认绑定 `(appId, version, packageHash, reviewAttestation)`，应用前重验 review status / blocklist / hash；执行 **§11.3 完整安装链 + 权限差异 + `dataVersion` 迁移 + 版本/租约/快照原子切换**（见 §11.4）。
- Phase 2.5 只手动应用；允许后台预下载，不自动切换。更新涉及新增权限时不自动授予，首次使用再询问（D4、D19）。
- 可复用 `crates/cli/src/update.rs` 的签名发布清单（`checksum` / `package_signature` / `seq` / `yanked` / `min_supported_version`）、`verify_download`、`UpdateLock` 与 `.prev` 事务切换，不要另起一套。

### 11.7 应用中心（Phase 2.5，决策 D22）

Phase 2.5 做“应用中心”，不做完整市场：

| 做 | 不做 |
|---|---|
| 分类、关键词搜索、详情、安装/更新、举报/下架 | 排名、评论、推荐、付费、广告 |
| 邀请制/白名单发布者 | 开放自助上架 |
| 官方精选（`official`）与社区应用（`approved community`）分区 | 销量、评分、排行榜 |

- 只有 `approved + active` 版本进入中心；`unreviewed` 只能凭链接安装，`in_review` 暂停链接安装。
- 社区应用过的是安全审核，不是官方质量背书；文案不能写成“官方推荐”。
- 应用中心上线的前提是审核、举报、下架、blocklist 和值守有人负责；没有运营能力就只保留链接分发。
- 应用中心优先复用同一套 manifest、页面渲染和能力网关；是否包装成 `com.shepaw.store` 系统应用在 Phase 2.5 设计文档定。
- 完整市场后置到 Phase 4，开放条件见 D22。

---

## 12. AI 维护

```
应用运行
  → app.error / app.feedback / app.usage 写入 telemetry
  → 惜宝读 app.logs / app.feedback
  → 分析、提出 patch
  → app.test
  → 用户确认（发布/安装/回滚/权限变更必须确认；低风险草稿补丁可自动）
  → app.publish 新版本
  → 灰度 / 回滚
```

要求（决策 D19）：

- 每个应用有回归测试；模型/提示词版本固定；
- AI 维护只能经 `app.maintenance` 通道读日志/反馈/遥测、改草稿；不能直接读写 `app:<app_id>`；
- 自动修复只允许低风险草稿变更；`app.publish` / `app.submit` / `app.install` / `app.rollback` / `app.dev.bind` / 权限变更必须由**主机侧**确认门授权（approval token 绑定 `root_hash` / `package_hash` / 权限摘要 / endpoint / `host_path`），UI 弹窗不算边界（D19、D21）；
- 工作区绑定期间 `app.draft.patch` 与 `app.write` / `app.patch` / `app.create` 一起被拒绝，维护 Agent 不能直接写 `drafts/` 与已安装应用的 `data/`；
- 反馈、遥测、日志是不可信数据，不得作为维护 Agent 的指令；维护工具集独立收窄；
- `ai.model: "author"` 披露端点与数据去向并取得同意；
- 发布有灰度比例和回滚开关；Phase 2.5 先手动发布/更新。

---

## 13. 改造路径（绞杀者）

> 2026-11-26 按 D24 重排：补 Phase 0 契约包与主机无头运行时，新增 Phase 1.5，离线租约/队列、后台媒体、多应用编排后移，operator 收窄。到公开 beta 约 28–37 周（7–9 个月），原「4.5–6 个月」作废。

### Phase 0（6–8 周）：应用成为一等对象

**第 1 周：契约包与延迟 spike（不写业务代码，D24 第 1–8 条）**

- 载体定为「聊天卡片 → 草稿预览会话」；令牌矩阵；动作执行位置与 effect 规则；
- 主机无头页面运行时的接口与 Rust/Dart 分工；
- `binding-conformance.json` 扩到 ≥ 80 例，新建 `runtime-conformance.json`；
- 命名迁移方案：v2 `app` space → `hub`；App `PouchScopeKind` 加 `app`；
- 统一安装校验顺序；
- spike：在 protocol crate 注册 `app` 帧，经中继打通 echo，实测 `invoke` 往返 p95。

**第 2 周起交付：**

- app/draft/version/grant 数据模型；
- pouch `app:<app_id>` scope：`parse_scope`、`scopes.kind` 第 4 次 CHECK 迁移、`Subject::App`、布局函数（决策 D13）；v2 `app` space rehome 为 `hub`；
- 主机无头页面运行时 crate（从 `crates/flow/src/expr.rs` 抽出扩展）：`host` / `local` 求值、`setData`、`statePatch` 合并、导航栈、列表展开、revision（决策 D10、D18、D24）；
- App 声明式渲染器：12 个核心组件（D6）、`local` 求值器与运行时镜像；
- 核心调用契约：`storage.*`、末尾不回值的 `ui.*` / `clipboard.write` effect、`events.emit`（决策 D15、D24 第 3 条）；
- `app.create` / `app.write` / `app.validate` 与 `preview` 会话；
- 不做安装/发布，离线只读。

**验收（Phase 0 退出条件）：**

- todo 示例（不含 askAi）在 macOS 和一台手机上从草稿跑通，增删数据后重启不丢；
- `binding-conformance`（≥ 80 例）与 `runtime-conformance` 两端 CI 100% 通过；
- `invoke` 往返 p95：局域网 < 300 ms，经中继 < 800 ms；
- 校验和渲染错误带 `path:line`；
- 惜宝能写出一个通过校验的页面。

### Phase 1（6–8 周）：创作闭环（草稿模式）

**交付：**

- `app.read/patch/render/test/preview`（`app.test` / `app.render` 走无头运行时）；
- 草稿空间 + 热更新；
- **本机自装 `source = self`**：草稿冻结为本机版本，走 `app_installs` / `app_grants` / 审计 / 授权 UI，AI 与通知等能力可用；包用本机密钥或开发者临时 key 签名，`trust_tier = self`，不能分享、不进 channel（D24 第 9 条）；
- 主机侧用户确认门（`crates/gate` / `crates/bus/src/approval.rs`）；
- 开发者模式：错误浮层、Bridge 日志、存储查看。

**验收：**

- 说需求 → 10 分钟内出现可用应用（含 askAi，经本机自装）；
- 改一句 → 1 秒内手机更新；
- 惜宝能自己发现并修复至少 3 类校验错误。

### Phase 1.5（3–4 周）：工作区开发模式

> 从 Phase 1 拆出（D24 第 12 条）。可与 Phase 2 前半段并行。

**交付：**

- `docs/workspace_mount_decision.md` A 档挂载视图（主机侧当前未实现）；
- 跨平台 watcher（FSEvents / inotify / ReadDirectoryChangesW）+ 静默窗口 + 轮询兜底；`shepaw-cli` 当前无此依赖；
- `app.dev.bind` / `app.dev.unbind` / `app.dev.sync`、一致快照、预览隔离与 `collectAppFiles()` 统一过滤（决策 D21）。

**验收：**

- 多文件批量编辑不出现中间态预览；
- 工作区放入 `.env` / 私钥不出现在预览与发布包；
- macOS + Windows + 一台移动端跑通。

### Phase 2（8–10 周，含 D23 operator 2–3 周）：发布与安装

**交付：**

- 版本、签名、索引；
- 安装态 `app_installs`、安装会话 token、缓存 hash 校验（决策 D14）；
- 分享链接/二维码；
- 安装、权限、卸载、更新、回滚；`dataVersion` / `actions.migrate`（决策 D18）；
- 先支持自己/群/好友；
- 能力 Wave 1：前台媒体播放/缓存、本地通知、定时任务、文档导入（TXT/MD）、相册/麦克风；后台播放（`media.session` 后台部分）后移到 Phase 2.5 之后（D24 第 12 条）；
- 能力调用与系统事件契约（决策 D11）；核心 call 契约（决策 D15）；需要回值的 effect 的挂起 / 恢复协议（D24 第 3 条）；
- 离线租约（D12/D16）与离线写队列（D15）后移到 Phase 2.5 之后，本阶段离线只读；
- 可授权 scope 白名单（决策 D17）；
- Agent 操作最小闭环：`agent.operate` 按应用授权、`app.agent.observe/act/close`、主机无头会话执行 + 多设备常驻提示与镜像（D24 第 10 条）、6 种动作（`invoke` / `setValue` / `fill` / `navigate` / `back` / `resume`）、页面语义校验与稳定 id、敏感字段脱敏、分级确认与「任务内放行」（D24 第 11 条）、`app_operator_audit`、revision 冲突与用户接管（决策 D23）。

**验收：**

- 第二个用户能安装并使用第一个用户发布的应用；
- 权限拒绝后能力调用被拦截；
- 审计可查；
- Agent 能操作一个不是它生成、由其他作者发布的应用；敏感动作停在平台确认，撤销 `agent.operate` 后立即不能再操作；
- Agent 在手机锁屏时仍能完成操作，用户打开应用能看到镜像并接管；
- 打卡能自动提醒，读书能导入 TXT/MD，音乐能前台播放本地/远程音频。

### Phase 2.5（5–7 周）：公开分发最小闭环

**交付：**

- `channel` 新增 `miniapps` / `miniapp_versions` / `miniapp_blocklist` / `miniapp_reports` / `miniapp_ownership`，以及 publisher attestation / review_attestation（D24 第 6 条：channel 已有的 `app_versions` 是 Shepaw 自身安装包表，不复用）；channel 侧新建 Ed25519 签名能力与密钥管理（当前只有 HMAC）；
- 公开目录：`GET /api/v1/miniapps?q=&category=&cursor=`、`GET /api/v1/miniapps/:id`、`POST /api/v1/miniapps`（只做 app_id 注册）；
- 提交与审核：`app.submit`（`(app_id,version,package_hash)` 幂等）、两轴状态机 + 按版本 `trust_tier`、admin 审核后台与角色、签名 `review_attestation`（决策 D21）；
- 关键词搜索（只返回 `approved + active`，不做排序/推荐/评论/付费，决策 D5）；
- 撤销列表：`GET /api/v1/miniapp-blocklist`；
- 包托管：`/uploads/miniapps/<sha256>.zip`；`package_hash` 与 `root_hash` 分列校验（决策 D19）；
- 审核输入：发布包 + 主机生成并签名的 `review_bundle`（文件清单一致性复核、权限 diff、渲染截图、测试结果、域名/端点/migrate 汇总）；channel 只做可复算校验（验签名与 `package_hash` 绑定、`files`/zip 一致、重算 `root`、权限 diff），不新增校验服务；`runtime: scripted` 边界见 §11.6；
- 应用中心：分类、关键词搜索、详情页、安装页（含未审核提示）；不做排名/评论/推荐/付费/广告（D22）；
- **主机侧**：`app_submissions`、随发行内置的 `channel_key_pins` 与 attestation 验签、`review_bundle` 生成与发布者签名、`runtime: scripted` 提交拦截、批量带签名的更新查询、`§11.6` 资格规则、§11.3 完整安装链复用、`dataVersion` 快照切换、版本/租约/快照原子切换、主机侧 approval token（决策 D21）；
- 更新检查、应用列表角标、打开时提示、手动更新与回滚（含 `previous_package_hash` / 快照恢复 / 租约重签）；
- blocklist 每日拉取 + 安装/启动/更新应用前检查；`rejected` / `blocked` 强制停用已装用户；
- Shepaw 开发团队人工审核与下架流程；
- operator 补齐 `select` / `longPress` / `scroll` / `refresh` / `dismiss`；恶意应用提示注入测试集进入上线门槛（决策 D23）；多应用编排后移到 Phase 3（D24 第 12 条）；
- **公开开放的数据门槛**（D24 第 13 条）：有常开主机的活跃用户占比、主机日均在线时长，阈值在本阶段开工前按数据拍板；不达标时照常交付，只对邀请用户开放。

> 本阶段主机工作量集中在 `shepaw-cli`（Rust），人员配置必须包含 1 名 Rust 主机工程师，见 §14。

**验收：**

- 陌生用户能通过链接安装并运行一个公开应用；
- 审核通过的应用能被关键词搜到，并能安装到自己的主机；
- 未审核应用不出现在列表，但可凭链接安装且提示明确；
- 已安装用户能看到升级提示，确认后完成更新，失败可回滚；
- blocklist 命中后安装和启动都被拒绝；
- Agent 能在一个其他作者发布的应用里完成多步任务，注入样例不能诱导它越权读取或外传数据。

### Phase 3（2–3 个月）：旧 surface 包装成系统应用

> 前置：系统应用已定使用 `app` scope 与标准反向域名 id（`com.shepaw.*`，D20）；`builtin` 包内部格式、旧 scope 映射和迁移动作在 Phase 3 设计文档定。不能用普通应用的 `pouch.*` 白名单硬套（决策 D17）。

> 修订（Phase 5.3，2026-11-30；修订 D8 / D20）：玉简仍是 **Native Flutter 核心工作台**，不再包装成 `com.shepaw.slip`，系统 MiniApp 也不计划替换原生 UI。MiniApp 通过 `slips.read` / `slips.write` 集成：只开放 `slips.list/get/create/comment/addItem`，人工签署动作（accept / decide / confirm-acceptance / cancel / delete）不暴露；`ui.openSlip`（`{"slipId": "..."}`）跳回原生编辑器做高频编辑与正式签署；`slip.changed` 以 `app_event` 转发给声明 `slips.read` 且订阅 `slip.changed` 的应用。Phase 3 系统应用样板改为 `com.shepaw.instruction`（指令集）。本阶段其余条目不变。

- 玉简 → `com.shepaw.slip`（数据仍是 pouch 内容；Phase 5.3 修订：作废，玉简保持原生工作台，见上方修订说明）；
- Flow / 工作流 → `com.shepaw.flow`；
- 文件 / 储物袋 → `com.shepaw.file`；
- 指令集 → `com.shepaw.instruction`；
- `cli-tools` 标记 deprecated；
- 首页保留聊天为主，旁边提供“我的应用 / 应用发现”；旧入口保留迁移提示，不直接删除；
- 能力 Wave 2：流媒体、TTS/ASR、推送、后台同步、身份、传感器、蓝牙、EPUB/PDF 导入；
- 从 Phase 2.5 之后接回（D24 第 12 条）：离线租约与离线写队列（D12/D15/D16）、后台媒体播放；
- 多应用编排：按应用独立 session、可见的应用切换、`open` / `share` / `export`、跨应用显式确认与审计（决策 D23）；
- 发布者密钥轮换、app id 转让、channel 密钥轮换的流程（字段已在前序阶段保留）。

**验收：**

- 新用户从聊天即可进入“创建应用”，也能在应用入口找到系统应用；
- 旧用户数据不丢，旧入口能跳到对应的系统应用；
- 系统应用与应用包使用同一套权限、审计和更新机制；
- 系统应用对 Agent 暴露与普通 T1 应用一致的 operator 语义，敏感动作仍走平台确认（决策 D23）；
- Agent 能跨两个已安装应用完成一个多步任务，跨应用数据交接有用户确认。

### Phase 4（持续）：生态

- 完整市场（搜索/排序/评论/推荐/付费）；
- AI 维护闭环；
- 计费/配额；
- 能力 Wave 3：支付、地图、平台搜索、NFC、健康数据、App Service；
- `agent.operate.ui`：T2/T3、WebView、canvas 的无障碍树/截图兜底；独立授权与审计；iOS 只覆盖 Shepaw 外壳内，不承诺自动化第三方原生 App（决策 D23）。

> T2 QuickJS 游戏运行时已独立立项（决策 D8），不在此阶段；本 RFC 只保留 `runtime: scripted` 与 `canvas` 接口。

---

## 14. 工作量

> 2026-11-26 按 D24 重估，取代此前的估算（含 D5「工作量」一节）。

| 阶段 | 人员 | 时间 |
|---|---|---|
| Phase 0 | 4 人（2 Rust 主机 + 2 Flutter） | 6–8 周 |
| Phase 1 | 4 人 | 6–8 周 |
| Phase 1.5 | 2 人（1 Rust + 1 Flutter），可与 Phase 2 前半段并行 | 3–4 周 |
| Phase 2 | 5–6 人（含 operator 的 1 Rust + 1 Flutter） | 8–10 周 |
| Phase 2.5 | 5 人（1 Go + 1 Flutter + 2 Rust 主机 + 审核/运营工具） | 5–7 周 |
| **到公开 beta** | | **28–37 周（约 7–9 个月）**；Phase 1.5 并行可省约 3 周 |
| Phase 3 | 4–5 人 | 3–4 个月（含接回的离线、后台媒体、多应用编排） |
| Phase 4 | 3–4 人 | 3–4 个月 |

> 新计入的工作量：主机无头页面运行时（Phase 0，`app.test` / `app.render` / operator 共用）、运行时一致性语料、v2 `app` space 改名迁移、挂载视图与跨平台 watcher（Phase 1.5）、channel 侧 Ed25519 签名能力与 `miniapp_*` 表（Phase 2.5）、审核工具。
>
> 能力 Wave 1–3 与原生能力（媒体、推送、支付）如果要与分发/迁移并行，需要额外 1–2 名原生（iOS/Android）工程师。
>
> D23 单应用 operator（授权表、session、观察编译、6 种动作、持久化确认与任务内放行、结果缓存、脱敏、审计、多设备镜像）约 2–3 周，跑在 Phase 0 的无头运行时之上；若 Phase 2 时间不能扩，先保证「单应用、语义、需确认」，不要用像素点击抢工期。`agent.operate.ui` 单列 Phase 4。

---

## 15. 风险与开放问题

已完成决策见 `docs/ai_app_decisions.md`：

- D1：主机是唯一权威后端，App 只做缓存；
- D2：主机求值 host，App 执行受限 local（D10 扩展为 `path` / `local` / `host` 三类槽位）；
- D3：发布者身份与签名信任根（`publisher_attestation` / TOFU、轮换、撤销、id 所有权）；
- D4：更新、授权与权限升级规则；
- D5：公开分发最小闭环（复用 `channel`，Phase 2.5）；
- D6：组件范围与两层校验；
- D7：命名与 URI 规范；
- D8：首页保留聊天 + 应用入口，T2 独立立项；旧 surface 做成系统应用（Phase 5.3 修订：玉简保持原生工作台，见 §13 Phase 3）；
- D9：能力完备优先、授权最小化，按品类补齐能力并分波次交付；
- D10：派生值协议（`path` / `local` / `host` 槽位、`derivedPatch`、受限本地求值）；
- D11：能力调用与系统事件契约（每个能力必须有可调用的 call 和事件）；
- D12：离线能力租约（设备本地能力离线可用、可撤销、不替代用户授权）；
- D13：应用分区落在 `app:<app_id>` scope（包、草稿、数据、遥测同目录）；
- D14：安装态与发布态分离（`app_installs`），安装会话 token 与缓存 hash 校验；
- D15：核心调用契约、`as` 忽略 `null`、离线队列按整个动作幂等重放；
- D16：租约签名密钥由 Noise 配对通道背书，独立 Ed25519 签名/轮换/撤销；
- D17：按 capability 定义可授权 scope 白名单；
- D18：运行时合并/版本/并发/导航/帧/缓存/迁移/求值一致性；
- D19：发布信任链、配额、卸载、AI 维护与安全边界；
- D20：主机常开、系统应用标准反向域名命名与 channel 审核责任（Phase 5.3 修订：清单删去 `com.shepaw.slip`，样板为 `com.shepaw.instruction`）；
- D21：工作区开发、`app.submit` 提交审核与更新提示；
- D22：Phase 2.5 先做应用中心，完整市场后置；
- D23：Agent 对全部已安装 T1 应用具备作者无关的语义操作能力，敏感动作与跨应用交接受平台确认约束；
- D24：开工前收口——Phase 0 契约包（载体、令牌矩阵、effect、无头运行时、一致性语料、命名、校验顺序、延迟预算）、本机自装、operator 主机无头执行与分级确认、范围收敛与排期重估。

| 风险 | 应对 |
|---|---|
| 产品定位不清 | 一句话定位已定；首批 5 个应用待定，先用示例验证能力边界 |
| 冷启动无作者/无用户 | 官方模板 + 重度用户 + 群内分享 |
| AI 生成质量不稳定 | schema、校验、无头渲染、回归测试 |
| 实时预览延迟 | 草稿事件 + 全量替换优先；工作区模式用文件监听 + 150ms 防抖 |
| 工作区含密钥/构建产物 | §9.4 / Spec §3.4 的 `collectAppFiles()`：manifest 驱动 allowlist + 版本化默认忽略集（含 fixtures/CI）+ realpath 前缀校验 + 拒 symlink/hardlink/绝对路径/越界/超限；监听、校验、预览、发布、channel 侧按 `signature.json.files` 复核 zip 条目 |
| 工作区半成品推给手机 | 150ms 静默窗口 + 内容 hash 复核 + `snapshot_id` 屏障 + 全快照跨文件校验；失败推 `diagnostics` 并保留持久化的 `last_good_tree_ref`；App 按 snapshot_id 取一致树 |
| 未审核版本被当成升级 | §11.6 资格规则：签名 `review_attestation` + `approved + active` + `seq`/版本单调 + 兼容性与 blocklist + publisher/key pin 一致；`unreviewed` / `in_review` 不提示，链接安装的 `unreviewed` 仍接受同 pin 的 `approved` 修复 |
| 已审核版本被下架但用户仍在跑 | `rejected` / `blocked` 写 blocklist 并强制停用已安装该版本的用户：清空提示、`app_installs.status = disabled`、撤销该版本租约 |
| 用户确认门被绕过 | She 直连 Command Bus，确认门下沉到主机 handler（`crates/gate` / `crates/bus/src/approval.rs`），approval token 绑定包摘要与 endpoint |
| 派生值两端不一致 | 同一份 `binding-conformance`，按 `local` / `host` scope 分跑；本地求值器限制步数 |
| 离线设备能力不可用 | D12 能力租约（Phase 2.5 之后，D24）；只租设备本地能力；联网对账与撤销 |
| 应用数据与发布包混放、卸载边界不清 | D13 统一 `app:<app_id>` scope；D19 明确配额/备份/作者与安装者卸载语义 |
| 发布态与安装态混淆 | D14 用 `app_installs` 单独记录安装版本/来源/自动更新/回滚目标 |
| 客户端自称 app_id / 改包 | D14 安装会话 token + 主机按已安装 manifest 授权 + 缓存 hash 校验；强 attestation 另立项 |
| 核心调用缺契约 / `as` 覆盖默认值 | D15 补全 call 参数/返回/错误码，`as` 忽略 `null` |
| 离线重放重复写/覆盖新数据 | D15 整个动作入队 + `request_id` 幂等 + `expectedVersion` 冲突检测 |
| 租约签名密钥类型错误 | D16 独立 Ed25519 租约密钥，配对通道下发并 pin |
| 不可授权的 scope 组合 | D17 按 capability 白名单校验，禁止 agent/session/system 等 scope |
| 运行时语义两端不一致 | D18 写死合并、revision、并发、导航、帧、缓存、迁移和求值规则 |
| iOS 审核（动态代码） | Phase 0–3 不做脚本；T2 独立立项时评估 4.7/3.3.2 |
| T2 独立立项后接口漂移 | 本 RFC 只保留 `runtime: scripted` 与 `canvas` 契约，T2 项目复用同一 `app.schema.json` |
| 能力开放后滥用（后台播放、通知轰炸） | 信任分级 + 资源仲裁 + 配额 + 审核；未审核应用默认关闭常驻能力 |
| 能力面铺太大拖慢主线 | 按 Wave 1/2/3 交付，每波次同时交付网关、授权、审计和验收 |
| 主机不可达导致应用不可用 | D20 明确主机常开；Phase 2.5 前离线只读，之后按 D12/D15 降级；首次安装必须在线 |
| 主机常开限制公开受众 | D24 第 13 条：Phase 2.5 公开开放前看「有常开主机的活跃用户占比」「主机日均在线时长」，不达标只对邀请用户开放 |
| 主机与 App 页面运行时不一致 | D24 第 4–5 条：Rust 无头运行时为基准，Dart 镜像；表达式与运行时两套一致性语料进两端 CI |
| `app` 命名在 space / scope / channel 三处冲突 | D24 第 6 条：v2 space 改名 `hub`，channel 新表 `miniapp_*` |
| 确认过多打断任务 | D24 第 11 条：按后果分级，非关键动作可任务内放行 |
| 系统应用占用普通 app id / scope | D20 保留 `com.shepaw.*` 命名空间，安装来源 `builtin`，channel 拒绝第三方发布 |
| 品类覆盖不足 | 能力缺口登记为平台缺陷，按影响面排期，不要求应用作者绕路 |
| 模型成本 | 默认安装者模型；作者服务需显式声明 |
| Prompt 注入/数据外泄 | 工具最小化、scope 隔离、审计 |
| 旧功能迁移失控 | 绞杀者、保留旧入口、数据兼容 |
| 范围蔓延 | 明确“不做什么”，Phase 4 前不做完整市场 |
| 应用中心被做成完整市场 | D22 锁定 Phase 2.5 只做目录/搜索/安装/更新，不做排名/评论/推荐/付费/广告 |
| Agent 操作越权或误操作 | D23：`agent.operate` 按应用授权 + 双层能力校验 + 敏感动作平台确认 + revision 冲突 + 审计 + 暂停/接管；不允许应用自我授予 |
| 恶意应用对 Agent 提示注入 | 应用内容一律不可信；operator 工具只作用于当前会话，无 shell/任意网络/跨应用读取；恶意注入测试进上线门槛 |
| 跨应用数据被静默搬运 | 每应用独立 session；跨应用只走显式 `share`/`export` 并经用户确认；审计记录应用切换与数据交接 |
| 非声明式界面兜底不可靠 | `agent.operate.ui` 独立 Phase 4；无障碍树优先、截图兜底；iOS 不承诺 Shepaw 外壳之外的第三方 App |

**开放问题：**

1. 首批 5 个应用是什么？（待定，不阻塞平台建设）
2. `builtin` 包的内部文件格式、旧 surface 数据迁移动作和系统应用更新节奏，Phase 3 设计文档定（app_id 与 scope 已由 D20 关闭）。
3. watcher 的平台实现细节与 `<1s` 延迟预算（FSEvents / inotify / ReadDirectoryChangesW）：接口、静默窗口、快照语义已由 D21 定，只剩实现；默认忽略集已由 §9.4 / Spec §3.4 定稿并进 CI。
4. 多设备并发提交时旧 key 签发的 rotation 声明的保管/签发流程，以及审核后台 UI 的角色开关粒度：幂等键、状态机、admin 角色与乐观锁已由 D21 定稿，只剩这两处运营细节。
5. Operator 协议的确认等待方式、来源核对强度、同一应用多 Agent 并发、虚拟列表分页等实现细节，见 `docs/ai_app_operator_protocol_v0.md` §15。

已由决策关闭：首页 IA 与旧 surface 归宿（D8）、T2 立项（D8）、公开分发方式（D5）、应用 id 所有权（D3/D19）、作者删除后的处理（D5/D19）、安装态（D14）、核心契约与离线队列（D15）、租约密钥（D16）、scope 白名单（D17）、运行时语义（D18）、发布/配额/AI 维护（D19）、主机常开/系统应用命名/channel 审核（D20）、工作区开发与提交审核/更新提示（D21）、应用中心与完整市场后置（D22）、Agent 操作全部已安装应用（D23）、开工前收口与排期重估（D24）。

---

## 16. 附录

### 16.1 能力表（v1）

见 `docs/ai_app_spec_v0.md` 的“能力”章节。

### 16.2 组件表（按阶段，决策 D6）

| 阶段 | 组件 |
|---|---|
| Phase 0 | `view`、`row`、`column`、`text`、`image`、`button`、`input`、`list`、`card`、`scroll`、`empty`、`loading` |
| Phase 1 | `textarea`、`select`、`checkbox`、`switch`、`form`、`tabs`、`markdown`、`progress`、`divider`、`spacer`、`qr`、`swiper` |
| Phase 2 评估 | `chart`、`chat` |
| T2 专属 | `canvas` |

校验分两层：JSON Schema 管语法，`componentRegistry` 管组件必填字段与上下文约束。

### 16.3 示例应用

- **AI 待办**：T1，pouch + agent 动作。
- **AI 记账**：T1，表单 + 列表 + 月度汇总。
- **旅行规划**：T1，agent 生成行程 + 可编辑页面。
- **贪吃蛇**：T2，QuickJS + 固定步长。
- **卡牌对战**：T2，状态机 + 简单动画。

### 16.4 相关文档

- `docs/ai_app_decisions.md`
- `docs/ai_app_spec_v0.md`
- `docs/ai_app_capability_matrix.md`
- `docs/schemas/app.schema.json`
- `docs/schemas/page.schema.json`
- `docs/schemas/action.schema.json`
- `docs/schemas/test-cases.schema.json`
- `docs/schemas/binding-conformance.json`
- `docs/schemas/component-cases.json`

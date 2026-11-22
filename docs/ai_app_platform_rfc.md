# AI 原生应用平台改造 RFC

> 状态：Draft v0.2（D1–D9 已接受）
> 日期：2026-11-22
> 适用仓库：App `shepaw`、主机 `shepaw-cli`
> 关联文档：`docs/ai_app_decisions.md`、`docs/ai_app_spec_v0.md`、`docs/ai_app_capability_matrix.md`、`docs/schemas/app.schema.json`、`docs/schemas/page.schema.json`、`docs/schemas/action.schema.json`、`docs/schemas/binding-conformance.json`、`docs/schemas/component-cases.json`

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
4. 低风险自动发布，高风险等用户确认。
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
9. **主机求值，App 只替换本地路径。** 绑定表达式由主机解析求值；App 不执行函数与运算（决策 D2）。

---

## 4. 目标架构

```
┌──────────────────────────── App ────────────────────────────┐
│ 首页：聊天 / 我的应用 / 应用发现                            │
│                                                             │
│ MiniAppCache         已安装包只读缓存、离线读缓存            │
│ MiniAppHostScreen    宿主壳、生命周期、错误边界              │
│ MiniAppRenderer      页面树 → Flutter Widget                 │
│ MiniAppBindingSlots  仅替换 state/item/event/input 路径      │
│ MiniAppBridge        request_id、超时、离线待发送队列        │
│   ├─ 本地：ui / clipboard / device（结果上报主机审计）       │
│   └─ 主机：storage / pouch / agent / flow / net              │
│ MiniAppStore         列表、详情、权限 UI、更新提示           │
└──────────────────────────┬──────────────────────────────────┘
                           │ /peer/ws  app 帧族
                           ▼
┌────────────────────── shepaw-cli ───────────────────────────┐
│ app registry / draft store / validator / evaluator          │
│ action executor / capability gateway / net proxy            │
│ grants / publish + sign / install + update + rollback       │
│ telemetry / feedback / audit                                │
│ Subject::App（pouch ACL）                                   │
│ She 工具：app.create/read/write/validate/render/preview/... │
└─────────────────────────────────────────────────────────────┘
```

**职责边界：**

| 能力 | App | 主机 |
|---|---|---|
| 渲染 | ✅ | 无头渲染（给 AI 看） |
| 绑定表达式 | 只替换本地路径槽位 | ✅ 解析 + 求值 |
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
| `id` | 反向域名，全局唯一 |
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
  miniapp_binding_slots.dart     # 只替换 state / item / event / input 路径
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
- `lib/storage/store_protocol.dart` 的 scope 模型；
- `lib/services/event/event_bus.dart` 的热更新事件。

**协议接入：**

- `lib/peer/services/peer_connection.dart` 的 `_controlTypes` 加入 `app`、`app_result`、`app_error`、`app_event`；
- `lib/peer/services/peer_agent_client_service.dart` 增加处理分支；
- `lib/peer/models/` 增加 `app_frames.dart`。

**数据库：**

`lib/services/local_database_service.dart` v40 → v41，只新增缓存表：

- `app_package_cache`（已安装包只读副本）
- `app_pending_ops`（离线待发送操作）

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
  net.rs
  publish.rs
  install.rs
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
| `app.create` | 建草稿 |
| `app.list` | 列应用/草稿 |
| `app.read` | 读文件 |
| `app.write` | 写文件 |
| `app.patch` | 结构化修改 |
| `app.validate` | 校验 |
| `app.render` | 无头渲染/截图 |
| `app.preview` | 开预览会话 |
| `app.test` | 跑回归用例 |
| `app.publish` | 发布 |
| `app.install` | 安装/更新 |
| `app.logs` | 运行日志 |
| `app.feedback` | 用户反馈 |
| `app.rollback` | 回滚 |

同时在 `crates/she/src/registry.rs` 增加对应 `CommandSpec`，让 She 的 `shepaw` 工具能直接调用。

### 6.3 协议

采用**一个通用 op 帧**，避免枚举膨胀：

```json
{ "type": "app", "op": "invoke", "request_id": "...", "app_id": "...", ... }
```

支持 `op`：

| op | 方向 | 说明 |
|---|---|---|
| `install` | App → Host | 安装/更新 |
| `uninstall` | App → Host | 卸载 |
| `list` | App → Host | 列表 |
| `get` | App → Host | 详情 |
| `validate` | Host → App | 校验结果 |
| `render` | App/Host | 页面树 |
| `invoke` | App → Host | 能力调用 |
| `permission` | App ↔ Host | 授权/撤销 |
| `publish` | App → Host | 发布 |
| `rollback` | App → Host | 回滚 |

出站：

```json
{ "type": "app_result", "request_id": "...", "op": "...", "result": {} }
{ "type": "app_error", "request_id": "...", "op": "...", "error": { "code": "...", "message": "..." } }
{ "type": "app_event", "app_id": "...", "event": "draft_changed", "payload": {} }
```

事件：

- `draft_changed`：草稿文件变化，触发预览热更新；
- `published`：新版本发布；
- `installed` / `uninstalled`；
- `telemetry`：错误/反馈/使用数据。

---

## 7. 数据模型

### 7.1 主机侧 SQLite（权威）

应用注册、草稿、版本、授权、审计、遥测只在主机；App 不持有判定权（决策 D1）。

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

CREATE TABLE app_drafts (
  draft_id TEXT PRIMARY KEY,
  app_id TEXT NOT NULL,
  base_version TEXT,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

CREATE TABLE app_versions (
  app_id TEXT NOT NULL,
  version TEXT NOT NULL,
  root_hash TEXT NOT NULL,
  package_hash TEXT NOT NULL,
  manifest_json TEXT NOT NULL,
  signature_json TEXT,
  status TEXT NOT NULL,            -- published / deprecated / blocked
  published_at INTEGER NOT NULL,
  PRIMARY KEY (app_id, version)
);

CREATE TABLE app_grants (
  app_id TEXT NOT NULL,
  capability TEXT NOT NULL,
  decision TEXT NOT NULL,          -- allow / deny / ask
  granted_version TEXT,
  capability_set_digest TEXT,
  active INTEGER NOT NULL DEFAULT 1,
  granted_at INTEGER,
  expires_at INTEGER,
  PRIMARY KEY (app_id, capability)
);

-- 链接/群分发的 TOFU 绑定（决策 D3）
CREATE TABLE publisher_pins (
  publisher_id TEXT NOT NULL,
  key_id TEXT NOT NULL,
  public_key TEXT NOT NULL,
  pinned_at INTEGER NOT NULL,
  PRIMARY KEY (publisher_id, key_id)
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
```

草稿文件本身在 pouch（§7.3），`app_drafts` 只存元信息。

### 7.2 App 侧 SQLite（缓存）

```sql
CREATE TABLE app_package_cache (
  app_id TEXT NOT NULL,
  version TEXT NOT NULL,
  manifest_json TEXT NOT NULL,
  install_path TEXT NOT NULL,
  cached_at INTEGER NOT NULL,
  PRIMARY KEY (app_id, version)
);

CREATE TABLE app_pending_ops (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  app_id TEXT NOT NULL,
  op TEXT NOT NULL,
  payload TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
```

缓存表可随时清空；待发送操作联网后提交，由主机裁决冲突。

### 7.3 主机侧 pouch 布局

```
pouch://<pouch_id>/apps/<app_id>/
  drafts/<draft_id>/
    app.json
    pages/...
    actions/...
    prompts/...
    tests/...
  published/<version>/
    app.json
    pages/...
    actions/...
    prompts/...
    tests/...
    assets/...
  data/                 # 应用私有数据
  telemetry/            # 错误、反馈、使用
  index.json            # 版本与元信息
```

对外索引（按分发范围）：

- 自己：私有 pouch；
- 群/好友：`group:<gid>:shared/apps/...`；
- 公开：`channel` 目录 + `/uploads/apps/<sha256>.zip`（Phase 2.5，决策 D5）；无后端时退化为 `release.shepaw.com/apps/index.json`。

---

## 8. 权限与安全

### 8.1 能力与风险

| capability | 提供方 | 风险 | 说明 |
|---|---|---|---|
| `ui.navigate` / `ui.toast` / `ui.modal` | App | low | 无需授权 |
| `storage.*` | 主机 | low | 应用私有数据在主机，配额内 |
| `clipboard.read/write` | App | medium | 首次确认 |
| `pouch.read` | 主机 | medium | 按 scope |
| `pouch.write` | 主机 | high | 按 scope |
| `agent.chat` | 主机 | high | 每次/会话授权 |
| `instructions.run` | 主机 | high | 按指令可见性 |
| `flow.start` | 主机 | high | 按 flow 可见性 |
| `net.request` | 主机 | high | 域名白名单 |
| `events.subscribe` | 主机 | medium | 按命名空间 |
| `device.camera/location/file` | App | high | OS 权限 + 用户确认 |
| `device.gallery/microphone` | App | medium / high | 相册选择器、录音 |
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
- 低风险默认允许；
- 中高风险逐项询问，可记住“始终允许/仅本次”；
- 运行时高危能力可再次确认；
- 用户可在“应用详情”撤销；
- 应用只能访问 `app:<app_id>` scope 和 manifest 声明的共享 scope。

**更新与升级（决策 D4）：**

- grant 绑定 `(app_id, capability)`，并记录 `granted_version` 与能力集摘要；
- 新版本能力 ⊆ 已授权：静默更新；
- 出现新增能力：允许安装，但新增能力默认拒绝，在更新页/首次使用时询问；
- 回滚后的有效授权 = grant ∩ 目标版本 permissions，不自动补授；
- `flow.start` / `instructions.run` 的有效权限 = 应用权限 ∩ 目标自身权限；
- agent 动作的有效工具 = 声明 `tools` ∩ 应用权限，且会话与用户主会话隔离。

**能力包与信任分级（决策 D9）：**

- 安装页按能力包展示（`core` / `capture` / `media` / `reading` / `social` / `location` / `commerce`），底层仍逐 capability 授权；
- `official` / `community` / `unreviewed` 三级信任：未审核应用默认关闭后台、通知、媒体会话等常驻能力；
- 高风险能力保留用户可见确认，提前申请 OS 权限不能替代应用级授权；
- 资源仲裁：音频单会话、相机/麦克风独占、每应用通知通道、后台任务配额、媒体缓存独立配额、网络限流；
- 任何主流品类无法实现，登记为平台能力缺口，进入下一波次，而不是让应用作者绕路。

### 8.3 安全边界

1. **应用不直连网络/文件/shell。** 所有能力经 Bridge，主机代理。
2. **Prompt 注入隔离。** agent 动作的 system prompt 与应用数据分离；工具集最小化；输出 schema 校验。
3. **作者与安装者身份分离。** 应用以安装者身份和授权运行；作者身份只用于签名/溯源。
4. **签名与信任根。** 发布包用 Ed25519 签名；安装时校验文件 hash → `root` → 签名 → `publisher.id ↔ keyId` 绑定（公开分发用 channel attestation，链接/群分发用 TOFU 钉住）→ 撤销列表（决策 D3）。草稿不签名但标记来源。
5. **网络白名单与 SSRF 防护。** `net.request` 只允许 manifest 声明的域名；主机代发，解析后 pin IP，拒绝私网/链路本地，逐跳校验重定向，按应用限流。
6. **配额。** 存储、调用频率、并发、模型 token 都要有上限。
7. **审计。** 所有能力调用落主机 `app_audit`，用户可查。
8. **下架/熔断。** 主机可远程禁用某个应用版本。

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

`tests/cases.json`：

```json
{
  "cases": [
    {
      "name": "新增待办",
      "page": "home",
      "actions": [
        { "action": "addTodo", "input": { "text": "买牛奶" } }
      ],
      "expect": {
        "state": { "todos": [{ "text": "买牛奶" }] }
      }
    }
  ]
}
```

发布前必须全过；AI 维护时也要跑。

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

### 10.2 目标

| 场景 | 延迟 |
|---|---|
| 同机/局域网 | < 1s |
| 跨网 | < 2s |
| 超过 3s | 视为体验失败 |

### 10.3 策略

- 页面 JSON 小，优先全量替换；
- 大页面用 JSON Patch 或按页 diff；
- 图片走 pouch 内容寻址，URL 不变则缓存；
- 预览模式不签名、不发布、不安装；
- 预览能力默认限制在低风险集合，高危需显式授权。

### 10.4 求值模型（决策 D2）

- 主机解析并求值全部绑定表达式，下发“函数与运算已算好、只留本地路径槽位”的渲染树；
- App 只替换 `state.*` / `item.*` / `event.*` / `input.*`，不做函数和运算；
- 用户输入只更新本地 `state`，立即重渲染，不需要往返；
- 动作在主机执行，返回 `statePatch` / `effects`，App 合并后重渲染；
- `env.now` / `env.uuid` 由主机注入，一次动作调用内冻结；
- 一致性由 `docs/schemas/binding-conformance.json` 约束，两端 CI 都跑。

---

## 11. 发布与分发

### 11.1 发布

```
app.publish
  → 跑 tests
  → 冻结草稿
  → 计算 hash + Ed25519 签名
  → 写入 apps/<id>/published/<version>/
  → 更新 index.json
  → 推送 published 事件
```

### 11.2 分发范围

| 范围 | 机制 | 阶段 |
|---|---|---|
| 自己 | 私有 pouch | Phase 1 |
| 群/好友 | `group:<gid>:shared/apps` 或配对共享 | Phase 2 |
| 公开（链接可见） | `channel` 目录 + `/uploads/apps/<sha256>.zip`；未审核可凭链接安装 | Phase 2.5 |
| 公开（列表可见） | `channel` 审核为 `community` / `official` 后进入发现页 | Phase 2.5 |

公开分发的最小闭环见决策 D5：只做索引、安装、下架，不做搜索排序、评论、付费、推荐。Phase 4 再评估完整市场。

### 11.3 安装

```
打开链接/二维码
  → 拉 manifest + 版本信息 + attestation（公开分发）
  → 下载包到临时目录
  → 逐文件 hash → 重算 root → 验签
  → 校验 publisher.id ↔ keyId（attestation / TOFU）
  → 检查 blocklist、minHostVersion
  → 展示介绍 + 权限差异
  → 用户确认
  → 复制包到缓存，写 installs/grants/audit
  → 可打开
```

### 11.4 更新与回滚

- 发布新版本 → 安装者收到提示；
- 可选自动更新（低风险且无新增权限）；
- 新增权限不自动授予，更新后首次使用该能力时询问；
- 保留旧版本，支持回滚；回滚按目标版本权限求交集；
- 主机可通过 blocklist 标记版本为“不推荐/危险/强制停用”。

---

## 12. AI 维护

```
应用运行
  → app.error / app.feedback / app.usage 写入 telemetry
  → 惜宝读 app.logs / app.feedback
  → 分析、提出 patch
  → app.test
  → 用户确认（低风险可自动）
  → app.publish 新版本
  → 灰度 / 回滚
```

要求：

- 每个应用有回归测试；
- 模型/提示词版本固定；
- 自动修复只允许低风险变更；
- 涉及权限、数据、网络必须人工确认；
- 发布有灰度比例和回滚开关。

---

## 13. 改造路径（绞杀者）

### Phase 0（4–6 周）：应用成为一等对象

**交付：**

- app/draft/version/grant 数据模型；
- 声明式渲染器（首期 10–12 个核心组件，后续按需扩到规范全集）；
- 聊天里能渲染 Agent 生成的页面；
- 不做安装/发布。

**验收：**

- 惜宝生成页面，用户能点、能提交；
- 页面渲染错误有明确提示；
- macOS + 一台移动端跑通。

### Phase 1（6–8 周）：创作闭环

**交付：**

- `app.create/read/write/patch/validate/render/preview`；
- 草稿空间 + 热更新；
- 开发者模式：错误浮层、Bridge 日志、存储查看；
- 应用只给自己用。

**验收：**

- 说需求 → 10 分钟内出现可用应用；
- 改一句 → 1 秒内手机更新；
- 惜宝能自己发现并修复至少 3 类校验错误。

### Phase 2（6–8 周）：发布与安装

**交付：**

- 版本、签名、索引；
- 分享链接/二维码；
- 安装、权限、卸载、更新、回滚；
- 先支持自己/群/好友；
- 能力 Wave 1：媒体播放/后台/缓存、本地通知、定时任务、文档导入（TXT/MD）、相册/麦克风。

**验收：**

- 第二个用户能安装并使用第一个用户发布的应用；
- 权限拒绝后能力调用被拦截；
- 审计可查；
- 打卡能自动提醒，读书能导入 TXT/MD，音乐能后台播放本地/远程音频。

### Phase 2.5（2–3 周）：公开分发最小闭环

**交付：**

- `channel` 新增 apps / app_versions / blocklist / publisher attestation；
- 公开目录：`GET /api/v1/apps`、`GET /api/v1/apps/:id`、`POST /api/v1/apps`；
- 撤销列表：`GET /api/v1/app-blocklist`；
- 包托管：`/uploads/apps/<sha256>.zip`；
- App 发现页、详情页、安装页（含未审核提示）；
- blocklist 每日拉取 + 安装/启动时检查；
- 人工审核与下架流程。

**验收：**

- 陌生用户能通过链接安装并运行一个公开应用；
- 未审核应用不出现在列表，但可凭链接安装且提示明确；
- blocklist 命中后安装和启动都被拒绝。

### Phase 3（2–3 个月）：旧 surface 包装成系统应用

- 玉简 → 玉简系统应用（数据仍是 pouch 内容）；
- Flow / 工作流 → 工作流系统应用；
- 文件 / 储物袋 → 文件系统应用；
- 指令集 → 指令集系统应用；
- `cli-tools` 标记 deprecated；
- 首页保留聊天为主，旁边提供“我的应用 / 应用发现”；旧入口保留迁移提示，不直接删除；
- 能力 Wave 2：流媒体、TTS/ASR、推送、后台同步、身份、传感器、蓝牙、EPUB/PDF 导入。

**验收：**

- 新用户从聊天即可进入“创建应用”，也能在应用入口找到系统应用；
- 旧用户数据不丢，旧入口能跳到对应的系统应用；
- 系统应用与应用包使用同一套权限、审计和更新机制。

### Phase 4（持续）：生态

- 完整市场（搜索/排序/评论/推荐/付费）；
- AI 维护闭环；
- 计费/配额；
- 能力 Wave 3：支付、地图、平台搜索、NFC、健康数据、App Service。

> T2 QuickJS 游戏运行时已独立立项（决策 D8），不在此阶段；本 RFC 只保留 `runtime: scripted` 与 `canvas` 接口。

---

## 14. 工作量

| 阶段 | 人员 | 时间 |
|---|---|---|
| Phase 0 | 3–4 人 | 4–6 周 |
| Phase 1 | 4–5 人 | 6–8 周 |
| Phase 2 | 4–5 人 | 6–8 周 |
| Phase 2.5 | 2 人（1 Go + 1 Flutter） | 2–3 周 |
| Phase 3 | 3–4 人 | 2–3 个月 |
| Phase 4 | 3–4 人 | 3–4 个月 |
| 完整平台（不含 T2） | 6–10 人 | 12–18 个月 |

> 能力 Wave 1–3 的工作量已计入对应阶段；如果要与分发/迁移并行推进，需要额外 1–2 名原生（iOS/Android）与平台服务工程师。媒体、推送、支付这类能力不能只算前端工作量。

---

## 15. 风险与开放问题

已完成决策见 `docs/ai_app_decisions.md`：

- D1：主机是唯一权威后端，App 只做缓存；
- D2：主机求值，App 只做本地路径替换；
- D3：发布者身份与签名信任根（attestation / TOFU、轮换、撤销、id 所有权）；
- D4：更新、授权与权限升级规则；
- D5：公开分发最小闭环（复用 `channel`，Phase 2.5）；
- D6：组件范围与两层校验；
- D7：命名与 URI 规范；
- D8：首页保留聊天 + 应用入口，旧 surface 做成系统应用，T2 独立立项；
- D9：能力完备优先、授权最小化，按品类补齐能力并分波次交付。

| 风险 | 应对 |
|---|---|
| 产品定位不清 | 一句话定位已定；首批 5 个应用待定，先用示例验证能力边界 |
| 冷启动无作者/无用户 | 官方模板 + 重度用户 + 群内分享 |
| AI 生成质量不稳定 | schema、校验、无头渲染、回归测试 |
| 实时预览延迟 | 草稿事件 + 全量替换优先 |
| iOS 审核（动态代码） | Phase 0–3 不做脚本；T2 独立立项时评估 4.7/3.3.2 |
| T2 独立立项后接口漂移 | 本 RFC 只保留 `runtime: scripted` 与 `canvas` 契约，T2 项目复用同一 `app.schema.json` |
| 能力开放后滥用（后台播放、通知轰炸） | 信任分级 + 资源仲裁 + 配额 + 审核；未审核应用默认关闭常驻能力 |
| 能力面铺太大拖慢主线 | 按 Wave 1/2/3 交付，每波次同时交付网关、授权、审计和验收 |
| 品类覆盖不足 | 能力缺口登记为平台缺陷，按影响面排期，不要求应用作者绕路 |
| 模型成本 | 默认安装者模型；作者服务需显式声明 |
| Prompt 注入/数据外泄 | 工具最小化、scope 隔离、审计 |
| 旧功能迁移失控 | 绞杀者、保留旧入口、数据兼容 |
| 范围蔓延 | 明确“不做什么”，Phase 4 前不做完整市场 |

**开放问题：**

1. 首批 5 个应用是什么？（待定，不阻塞平台建设）

已由决策关闭：首页 IA 与旧 surface 归宿（D8）、T2 立项（D8）、公开分发方式（D5）、应用 id 所有权（D3）、作者删除后的处理（D5）。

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
- `docs/schemas/binding-conformance.json`
- `docs/schemas/component-cases.json`

# AI 应用平台决策记录

> 日期：2026-11-22（D1–D9）；2026-11-23（D10–D20）；2026-11-24（D21 v2、D22）；2026-11-25（D23）；2026-11-26（D24）
> 状态：D1–D24 已接受（Accepted）
> 关联：`docs/ai_app_platform_rfc.md`、`docs/ai_app_spec_v0.md`
> 说明：本文件记录已经拍板、会约束代码与 schema 的决策；未决项仍留在 RFC §15。

---

## D1：主机是唯一权威后端，App 只做缓存

**状态：Accepted**
**影响：RFC §4、§6、§7；App 数据库；安装 / 授权 / 发布链路**

### 决策

1. `shepaw-cli` 同时是 Shepaw 客户端和所有 AI 应用的**唯一权威后端**。
2. Phase 0–3 **不为单个应用提供后端服务**（进程、容器、独立数据库、域名）。
3. 以下数据和判定只在主机：应用注册表、草稿、版本、授权决策、审计、遥测、发布状态、签名、能力判定。
4. 包内容、应用数据、资源放 `pouch`，按内容寻址。
5. App 只保留：已安装包的只读缓存、页面视图状态、本地输入状态、离线待发送队列。
6. App **不得**自行授权、签名、发布；离线时读缓存、写操作排队，冲突由主机裁决。
7. Phase 4 如出现真实公网服务需求，以可选的 **App Service** 提供：manifest 显式声明、默认关闭、单独授权、平台代理。

### 数据归属

| 数据 / 判定 | 位置 | 说明 |
|---|---|---|
| apps / drafts / versions / installs | 主机 SQLite | 唯一权威；安装态见 D14 |
| grants（授权） | 主机 SQLite | 安全判定，不能放 App |
| audit / telemetry | 主机 SQLite | 保留期与脱敏由主机执行 |
| 包内容、资源 | pouch | 内容寻址，不可变 |
| 应用私有数据 | pouch（`app:<app_id>`） | 按 scope 隔离 |
| 已安装包副本 | App 本地缓存 | 只读，可随时丢弃 |
| 页面 `state` / 输入框内容 | App 内存 | 视图状态，需要时作为动作 `input` 传给主机 |
| 离线写操作 | App 队列 | 联网后提交，主机裁决 |

### 后果

- RFC §7.1 的应用注册/发布/授权/审计/租约等表从 App 迁到主机；App 只保留包缓存、离线队列、租约缓存和渲染缓存。
- App 侧删除 `MiniAppRegistry`、`MiniAppInstaller`、`MiniAppPermissionService`、`MiniAppAuditService`、`MiniAppPackageSigner` 的**判定职责**，只保留调用与展示。
- 多设备场景：每台设备配对到主机，主机是唯一事实源；主机离线时应用进入只读模式。
- 如果未来要支持“没有主机也能用”，那是独立的离线运行时项目，不在本 RFC 范围内。

---

## D2：主机求值 host，App 执行受限 local

**状态：Accepted**
**影响：Spec §1、§6；主机 evaluator；App renderer；conformance CI**

> 修订（D24 第 3 条）：`steps` 一律在主机执行；`ui.*` / `clipboard.*` / `device.*` 是主机产出、App 执行并回报的 effect。Phase 0–1 只允许不回值的 effect 出现在动作末尾，需要回值的挂起/恢复协议在 Phase 2 前定。

> 修订（D10）：App 不再“只做路径替换”，而是额外执行协议定义的 `local` 纯表达式；主机仍然独占 `host` 数据与动作执行。本节其余内容继续有效。

### 决策

1. `host` 绑定表达式（`${...}`）由**主机**解析和求值；App 只解析 `path` / `local` 槽位。
2. App 处理本地路径槽位（`state.*`、`item.*`、`event.*`、`input.*`）和 D10 定义的 `local` 纯表达式；不执行任意代码、不访问主机数据。
3. 所有动作的 `steps` 在主机执行；主机返回 `statePatch` 和 `effects`，App 应用结果并执行 `ui.*` / `clipboard.*` / `device.*` effect，执行结果回报主机审计（D24 第 3 条）。
4. 表达式语言保持纯函数；`now()` / `uuid()` 从函数白名单移除，改为 `env.now` / `env.uuid`，由主机注入，并在一次动作调用内冻结。
5. 主机与 App 的求值一致性由 `docs/schemas/binding-conformance.json` 约束，两端 CI 都必须跑通。

### 求值流程

```
页面加载
  App → 主机: get page
  主机: 解析页面 JSON，计算所有函数 / 运算 / 主机数据
  主机 → App: 渲染树（函数与运算已算好，只留本地路径槽位）
  App: 用 state 替换槽位，渲染

用户输入
  App: 只更新本地 state，替换 ${state.*} 槽位 → 立即重渲染（无往返）

点击动作
  App → 主机: invoke(action, input, stateSnapshot)
  主机: 执行动作，返回 { ok, data, statePatch, effects }
  App: 合并 statePatch，执行 effects，重渲染
```

### 槽位规则

- `path` 槽位只能是路径，例如 `${state.draft}`、`${item.text}`；`local` 槽位可以是只依赖本地上下文的纯表达式，例如 `${len(state.todos)}`，按 D10 的受限求值器执行。
- 引用主机数据的表达式归为 `host` 槽位，由主机在页面加载 / `eval` / 动作返回时算好。
- 本地路径找不到时求值为 `undefined`；跨进程传输规范化为 `null`；渲染为空字符串。
- `path` 槽位不参与布尔判断、不参与运算；需要运算时声明为 `local` 或 `host`，避免出现第二套表达式语义。

### 非确定性

- `env.now`：ISO-8601 字符串，页面加载或动作调用开始时由主机冻结。
- `env.uuid`：一次动作调用内固定的 UUID，用于创建一条新记录。
- 回归测试可注入固定的 `env`，保证可复现。

### 演进

D10 已经把受限本地求值器纳入协议（`local` 槽位，路径 + 有限运算符 + 白名单函数，有长度/AST/步数上限）。后续扩展也必须先通过同一份 conformance corpus；不要为了性能把完整表达式引擎或任意代码复制到 App。

---

## D3：发布者身份与签名信任根

**状态：Accepted**
**影响：Spec §3.3、§10.2；主机 publish / install；channel 目录**

> 修订（D24 第 7、12 条）：第 8 条的安装校验顺序改为先校验 `package_hash` 再解压，完整顺序见 D24 第 7 条；第 5 条密钥轮换与第 9 条 id 转让只保留字段，流程后移到 Phase 3。

### 决策

1. 发布者身份是 `publisher.id` + `publisher.keyId`；`keyId` 是 Ed25519 公钥指纹（`sha256` 前 8 字节的 hex，16 个字符）。
2. 签名不再“自带公钥即可信”。安装时必须把 `publisher.id` 与公钥绑定，分两种模式：
   - **公开分发**：由 `channel` 账号签发 `publisher_attestation`（`{schemaVersion,appId,publisherId,keyId,publicKey,issuedAt,expiresAt,signature}`）背书 `publisher.id ↔ publicKey`，索引 / 版本接口返回；主机用内置 pin 的 channel 公钥在**安装与更新**时验签，缺 / 过期 / 失败即拒绝，不回退 TOFU。它只证明发布者身份，不证明审核结论；审核结论另由 D21 的 `review_attestation`（绑定 `packageHash` / `rootHash` / `reviewStatus` / `trustTier` / `seq`）承担，由 channel 在审核通过时签发。作者主机没有 channel 私钥，`app.publish` 不得生成或嵌入任何 channel 签名材料。
   - **链接 / 群分发**：TOFU。首次安装把 `(app_id, publisher.id, keyId)` 钉到主机；后续版本 key 必须一致。按应用钉，不按全局 publisher 钉（D19）。
3. 签名载荷是规范化 JSON（RFC 8785 / JCS）：
   `{ "schemaVersion", "id", "version", "publisher": { "id", "keyId", "publicKey" }, "permissions", "root" }`。
4. `signature.json` 字段：`algorithm`、`keyId`、`publicKey`、`root`、`files`、`signedAt`、`signature`（D21 修订：不再有 `attestation?`；channel 签发的 `publisher_attestation` / `review_attestation` 由索引 / 版本接口单独返回，不进包）。
5. 密钥轮换：新公钥 + 由旧私钥签名的 rotation 声明；主机在旧 key 已钉住 / 已背书时接受。旧私钥丢失则只能以新身份重新发布，TOFU 安装会提示重新确认。
6. 撤销：blocklist 可按 `publisherId` / `keyId` 撤销；命中后拒绝安装、拒绝启动。
7. 私钥只存在作者主机的系统钥匙串；不进 pouch、不发给 App、不进日志。
8. 安装校验顺序（D24 第 7 条）：`package_hash` → 解压边界 → 逐文件 hash → 重算 `root` → 验签 → **按分发来源分支**：公开分发必须校验 `publisher_attestation` + `review_attestation`（缺 / 过期 / 验签失败返回 `E_REVIEW_ATTESTATION_INVALID`），链接 / 群分发走 TOFU pin；不许从公开分发回退 TOFU → 撤销 / blocklist 检查 → `minHostVersion` / `minClientVersion` → 权限。
9. `app.id` 所有权：公开分发下由 channel 账号首次发布时绑定；id 不可转让，除非旧所有者用已绑定密钥签署转让声明。

### 后果

- `app.json` 的 `publisher` 增加 `keyId`；`publicKey` 仍保留用于展示与一致性校验。
- 主机新增 `publisher_pins`、`publisher_key_rotations` 两张表。
- `app.publish` 在未配置密钥时拒绝发布；开发者模式可生成临时 key，但标记为 `unattested`。`app.json.publisher.keyId` / `publicKey` 在**作者态可省略**：`app.publish` 时主机从作者 OS keychain 取密钥，把 `keyId` / `publicKey` 写入 `signature.json`（不回写 manifest）；公开分发时由 `publisher_attestation` 二次绑定。

---

## D4：更新、授权与权限升级

**状态：Accepted**
**影响：Spec §6.2、§6.3、§7；主机 grants；安装 / 更新流程**

### 决策

1. grant 以 `(app_id, capability, scope)` 为主键，记录 `granted_version` 和 `capability_set_digest`。
   - manifest 中的 `capability:scope` 在第一个 `:` 处拆分；scope 自身可以含 `:`（如 `pouch.read:app:com.example.todo` 拆成 `pouch.read` + `app:com.example.todo`）。
   - 无作用域的能力用空串 `''`；`net.request` 必须带域名 scope，否则不可授权。
   - `capability_set_digest` 是排序后的 `capability + '\x1f' + scope` 行的 SHA-256。
   - `pouch.read/write` 对应用自己的 `app:<app_id>` 是隐式允许，不需要 grant；共享 scope 才进入 grant。
2. 更新时：
   - 新版本要求的能力 ⊆ 已授权集合：不重新询问；
   - 出现新增能力：允许安装，但新增能力默认拒绝，在首次使用或更新页询问；
   - 新版本移除的能力：标记为 inactive，不删除，供回滚使用。
3. 回滚：有效授权 = 当前 grant ∩ 目标版本 manifest 的 permissions；不回滚授予，也不自动补授。
4. `flow.start` / `instructions.run`：有效权限 = **应用权限 ∩ 目标 Flow / 指令的权限**，绝不继承目标的全部权限。
5. `agent` 动作：有效工具 = 声明的 `tools` ∩ 应用权限；Agent 会话与用户主会话隔离，不携带主会话历史、默认工具和记忆。
6. `net.request`：允许域名 = `network.allow` ∩ 用户授权；主机代发，解析后 pin IP，拒绝私网 / 链路本地，逐跳校验重定向，按应用限流。
7. 撤销授权立即生效；正在执行的能力调用允许完成，后续调用拒绝。

### 后果

- `app_grants` 主键改为 `(app_id, capability, scope)`，并增加 `granted_version`、`capability_set_digest`、`active`。
- 授权 UI 按 capability 聚合、按 scope 展开；撤销可以按单项 scope 执行。
- 更新 UI 必须展示“新增权限”差异。
- 发布检查要求 `permissions` 只能增不能悄悄改语义；能力语义变化按新能力处理。

---

## D5：公开分发最小闭环（Phase 2.5）

**状态：Accepted**
**影响：RFC §11、§13、§14；channel 服务；App 发现页**

> 修订（D24 第 6、12 条与排期重估）：channel 侧表名统一用 `miniapp_` 前缀、HTTP 路径用 `/api/v1/miniapps*`；Phase 2.5 工作量以 D24 排期表（5–7 周）为准，本节「工作量」作废。

### 决策

1. Phase 2.5 新增“公开可见”，不等同于完整商店：只做**索引、安装、下架**，不做搜索排序、评论、付费、推荐。
2. 复用 `channel` 服务（已有 Gin + DB + admin + `/uploads` + 公开目录模式），新增：
   - 表：`apps`、`app_versions`（字段见 D21 第 5 条）、`app_blocklist`、`publisher_keys`、`publisher_attestations`、`review_attestations`；
   - 路由：`GET /api/v1/miniapps?q=&category=&cursor=`（只返回 `approved + active`）、`GET /api/v1/miniapps/:id`、`POST /api/v1/miniapps`（只做 app_id 注册 / 所有权绑定）、`POST` / `GET /api/v1/miniapps/:id/versions`（提交 / 版本列表 + 签名结论）、`POST /api/v1/miniapps/updates`（批量更新查询）、`GET /api/v1/miniapp-blocklist`（避免与 `:id` 路由冲突）；
   - 包：`GET /uploads/miniapps/<sha256>.zip`（`sha256` = `package_hash`）。
3. 无后端时的退路：`release.shepaw.com/apps/index.json` + `packages/<sha256>.zip`；索引只是推荐清单，不构成信任。
4. **审核状态以 D21 第 5 条为准**：`review_status`（`unreviewed` / `in_review` / `approved` / `rejected`）× `lifecycle`（`active` / `deprecated` / `blocked`）× 按版本的 `trust_tier`（`community` / `official`）。本节原先的 `unreviewed` / `community` / `official` / `blocked` 是「可见性 / 信任」混合写法，已废弃：
   - 公开列表只展示 `approved + active`；
   - `unreviewed` 可凭链接安装，但安装页显著提示；`in_review` 暂停链接安装（`E_REVIEW_IN_PROGRESS`），已安装用户不受影响；
   - `rejected` / `blocked` 拒绝安装和启动，并强制停用已安装该版本的用户；
   - `trust_tier` 只由审核结论按版本写入，不按 app 继承；`official` 只给 Shepaw 系统发布者。
5. `blocklist` 条目：`appId`、`version?`、`publisherId?`、`keyId?`、`severity`（`warn` / `disable`）、`reason`、`updatedAt`。App 每天和每次安装时拉取。
6. 举报入口最小实现：`POST /api/v1/miniapps/:id/reports`，进入 admin 队列；Phase 2.5 允许纯人工处理。
7. 内容责任：公开列表即平台责任；发布到 `channel` 的版本由 Shepaw 开发团队审核，下架流程、举报队列和值守人由该团队承担（D20）。
8. 作者删除 / 下架：`deprecated` 从公开列表移除但已安装用户可继续用；`blocked` 强制停用；不回收已安装包，数据保留。

### 工作量

1 名 Go + 1 名 Flutter，2–3 周（含审核页、发现页、blocklist 拉取与熔断）；D21 增加版本提交、审核状态机、签名审核结论和更新提示后，按 3–4 周计，且**必须配 1 名 Rust 主机工程师**：`app.submit`、更新检查、验签、迁移、回滚、租约重签与 `app_submissions` 都在 `shepaw-cli`，不是 Go/Flutter 工作量。

---

## D6：组件范围与校验方式

**状态：Accepted**
**影响：Spec §4.4；page.schema.json；渲染器；校验器**

### 决策

1. Phase 0 组件（12 个）：`view`、`row`、`column`、`text`、`image`、`button`、`input`、`list`、`card`、`scroll`、`empty`、`loading`。
2. Phase 1 追加：`textarea`、`select`、`checkbox`、`switch`、`form`、`tabs`、`markdown`、`progress`、`divider`、`spacer`、`qr`、`swiper`。
3. Phase 2 再评估：`chart`、`chat`。`canvas` 只属于 T2。
4. **校验分两层**：
   - JSON Schema 负责语法：类型、枚举、长度、路径、绑定格式；
   - 组件注册表负责语义：每个组件的必填字段、允许字段、上下文约束（如 `list` 必须有 `items` + `item`，`button` 必须有 `text` 或 `icon`）。
5. 不在 JSON Schema 里用 27 个 `oneOf` 硬表达组件约束；用 `componentRegistry` 在主机和 App 各实现一次，并由同一份 `docs/schemas/component-cases.json` 约束。
6. 新增 `key` 字段：列表项模板必须用 `key`（绑定 `item.id`）做稳定 diff。
7. 输入组件默认非受控：`value` 只用于初始化和程序化重置；渲染器必须保留光标和输入法组合态。
8. RFC §16.2 与 Spec §4.4 的组件表以本节为准。

### 后果

- `page.schema.json` 增补 `key`、`defaultValue`，保持扁平 `node`；
- 主机 `validate.rs` 和 App renderer 共享 `componentRegistry` 语义；
- 组件表按 Phase 标注，AI 的提示词只注入当前 Phase 可用的组件。

---

## D7：命名与 URI 规范

**状态：Accepted**
**影响：DB、协议、pouch、命令、Flutter 类名、深链**

| 层 | 规范 | 示例 |
|---|---|---|
| 领域对象 / 数据库 / pouch / 协议 / 命令 | `app` | `apps`、`app_versions`、`type: "app"`、`app.publish`、`app:<app_id>/` |
| Flutter 文件 / 类 | `miniapp_*` / `MiniApp*` | `miniapp_cache.dart`、`MiniAppRenderer` |
| 用户可见中文 | AI 应用 | “我的应用” |
| 深链 | `shepaw://app/<id>` | 预览：`shepaw://app/<id>/preview?draft=<draft_id>` |

不再使用 `miniapp` 作为数据库表名、协议字段名或命令前缀；也不再使用 `shepaw://miniapp/...`。

---

## D8：产品形态与旧 surface 归宿

**状态：Accepted**
**影响：RFC §2、§4、§13、§15；首页 IA；Phase 3 迁移**

> 修订（Phase 5.3，2026-11-30；修订本节第 2 条 / D20）：玉简保留为 **Native Flutter 核心工作台**，`com.shepaw.slip` 不再是计划中的系统应用，也不计划用它替换原生 UI；「旧 surface 全部包装成系统应用」对玉简作废。MiniApp 改走能力集成：`slips.read` / `slips.write` 只开放 `slips.list/get/create/comment/addItem`，人工签署动作（accept / decide / confirm-acceptance / cancel / delete）不暴露；`ui.openSlip`（`{"slipId": "..."}`）跳回原生编辑器做高频编辑与正式签署。主机把 `slip.changed` 以 `app_event` 转发给声明 `slips.read` 且订阅 `slip.changed` 的应用。Phase 3 系统应用样板改为 `com.shepaw.instruction`（指令集）。本节其余条目继续有效。

### 决策

1. **首页保留聊天为主 + 应用入口。** 不做纯应用网格：聊天仍是默认入口，旁边提供“我的应用 / 应用发现”入口。
2. **旧 surface 全部做成系统应用：**
   - 玉简 → `com.shepaw.slip`（Phase 5.3 修订：作废，见本节修订说明）；
   - Flow / 工作流 → `com.shepaw.flow`；
   - 文件 / 储物袋 → `com.shepaw.file`；
   - 指令集 → `com.shepaw.instruction`。
   系统应用与普通应用同属 `app` scope kind，并使用标准反向域名 id；`com.shepaw.*` 是 Shepaw 系统应用保留命名空间，发布校验拒绝普通发布者占用（D20）。旧入口保留迁移提示，不直接删除。
3. **T2 QuickJS 独立立项。** 不阻塞 Phase 0–3；本 RFC 只保留接口（`runtime: scripted`、`canvas` 组件），不在平台主线内实现游戏运行时。
4. **首批 5 个应用名单待定。** 不阻塞平台建设；Phase 0–1 先用 §16.3 的示例验证能力边界，名单确定后再做发布与冷启动运营。

### 后果

- Phase 3 的交付从“迁移旧 surface”明确为“把旧 surface 包装成系统应用”，不再讨论是否保留为数据类型。
- 首页导航结构确定，Phase 0 不需要为“应用网格 vs 聊天”做 A/B。
- T2 的项目计划、人力与发布节奏不进入本 RFC 的工作量统计。
- 风险表里的“首批 5 个应用”仍是产品待办，但不是技术前置条件。

---

## D9：能力完备优先，授权最小化

**状态：Accepted**
**影响：RFC §8、§13、§16；Spec §7；能力网关；能力矩阵**

### 目标

平台能力面目标是对齐原生 App 的主流品类。任何“这个品类做不了”都视为平台缺陷，而不是让应用作者绕路或降低产品目标。

“完整”不等于“无限制”：所有能力必须经过能力网关，具备授权、审计、配额、资源仲裁和撤销；不把设备句柄、网络连接或长期令牌直接交给小程序。

### 决策

1. 能力分三层：设备能力（App 原生提供）、主机能力（storage / pouch / Agent / Flow / 网络）、平台服务（身份、推送、支付、地图、搜索、CDN、定时任务）。
2. 每个能力必须声明：provider、风险等级、授权粒度、可撤销性、审计事件、配额、生命周期。
3. 能力包只用于安装页聚合展示和预授权；底层仍按 capability 逐项授权。
4. 信任分级：`official` / `community` / `unreviewed`。未审核应用默认关闭后台、通知、媒体会话等常驻能力，审核后开放。**D21 修订**：`official` / `community` 是 channel `miniapp_versions` 上**按版本**的 `trust_tier`，由审核结论写入，不按 app 继承；`unreviewed` 对应 `review_status != approved`，是审核态而非独立 trust_tier。`official` 只给 Shepaw 系统发布者。租约签发（D12 / D16）与安装页预授权（能力矩阵 §4）都读该版本的 `trust_tier`。
5. 高风险能力保留用户可见确认；中风险可记住选择；低风险默认允许。提前申请 OS 权限不能替代应用级授权。
6. 资源仲裁：音频单会话、相机/麦克风独占、每应用通知通道、后台任务配额、媒体缓存独立配额、网络限流。
7. 平台服务优先于每应用自建后端；Phase 4 的 App Service 只作为例外。
8. 能力缺口流程：任何主流品类无法实现，登记为平台缺陷并排入下一波次。

### 交付波次

| 波次 | 能力 |
|---|---|
| Wave 1 | `media.play/session/cache`、`notification.local`、`schedule.local`、`document.import`（TXT/MD）、`device.gallery`、`device.microphone`、`analytics.app` |
| Wave 2 | `media.stream`、`speech.tts/asr`、`notification.push`、`background.sync`、`identity.current`、`device.sensors`、`device.bluetooth`、`document.import`（EPUB/PDF） |
| Wave 3 | `payment.request`、`map.*`、`search.platform`、`device.nfc`、`device.health`、App Service |

完整清单、能力包、信任分级、资源仲裁和品类覆盖见 `docs/ai_app_capability_matrix.md`。

### 后果

- 能力表从“够用就好”改为“按品类覆盖”，缺口有登记和排期流程。
- 安装页按能力包展示，但授权记录仍是逐 capability 的。
- 音频、通知、后台任务必须先有仲裁和审计，才允许开放给应用。
- 平台服务的建设进入主线，不再假设每个应用自己解决登录、推送、支付。

---

## D10：派生值协议（D2 的补充）

**状态：Accepted**
**影响：D2；Spec §1.3、§1.5、§1.6、§6.4；RFC §10.4；渲染树协议；`binding-conformance.json`**

### 问题

D2 要求主机求值、App 只替换路径，但有三类场景没有闭合：

1. 列表项模板里的函数/运算，例如 `${item.done ? '✓' : ''}`：页面加载时主机不知道 `item`，App 又不许算。
2. 本地 `state` 变化后，主机算好的值不会更新，例如 `${len(state.todos)}`、`visible: ${state.show}`。
3. `binding-conformance.json` 要求 App CI 跑完整表达式，和“App 不做函数运算”冲突。

### 决策

1. 页面编译为**渲染树 + 绑定表**：
   - `tree`：把表达式替换为 `{"$slot":"s1"}` 槽位引用；
   - `bindings`：每个槽位的 `kind`、`expr`、`deps`、`type`；`host` 槽位带 `value`。
2. 绑定分三类：
   - `path`：纯路径（`state.*` / `item.*` / `event.*` / `input.*` / `env.*` / `app.*` / `user.*`），App 直接替换；
   - `local`：叶子只来自上述本地上下文、只用纯函数白名单的表达式，App 用**受限纯求值器**计算；
   - `host`：引用主机数据（`storage.*` / `pouch.*` / `net.*` / `agent.*` / `flow.*` / 页面 `data` 的宿主解析结果）的表达式，只能由主机求值。
3. App 的 `local` 求值器是协议的一部分，不是通用表达式引擎：无 I/O、无宿主数据、无递归、无用户函数；表达式长度 ≤4KB、AST 节点 ≤256、求值步数 ≤10k。
4. 本地更新：
   - `setData` 只改 `state`；App 重算 deps 命中变更路径的 `local` 槽位；
   - deps 命中的 `host` 槽位标记 `stale`；
   - 100ms 防抖发送 `op: "eval"`（带 page、revision、changedPaths、state），主机返回 `derivedPatch`；
   - 离线时保留最后一次 `host` 值并显示“离线，可能不是最新”，不阻塞本地交互。
5. 动作返回新增 `derivedPatch`；如果有结构变化，再带 `renderPatch`。应用顺序：`statePatch` → `derivedPatch` → `renderPatch`；本地槽位在 `statePatch` 后立即重算。
6. 列表项模板只允许 `path` / `local` 槽位；需要主机数据的字段由主机预先生成到 item 对象里，或改用动作。校验器拒绝 item 模板中的 `host` 槽位。
7. 每个绑定声明 `type`（`string` / `number` / `boolean` / `array` / `object` / `any`）。App 只在已知属性边界做类型适配（`visible` / `disabled` / `checked` / `value` / `items`），不做通用 truthy 转换。
8. `binding-conformance.json` 的每条用例增加 `scope: local | host`；App CI 只跑 `local`，主机 CI 跑全部。新增 item 作用域和布尔槽位用例。
9. `env.now` / `env.uuid` / `env.timezone` 仍是主机注入的冻结值；`local` 表达式可以读取 `env.now` / `env.timezone`，但 `env.uuid` 禁止出现在 `local` 槽位（D18），需要唯一 id 时在动作里生成并写回。

### 后果

- D2 的“App 不执行函数和运算”修正为“App 不执行任意代码、不访问主机数据；只执行协议定义的 `local` 纯表达式”。
- 渲染协议多一层编译产物；App 和主机共享同一份 `binding-conformance.json`，但按 scope 分跑。
- 主机需要为每个页面维护 revision，拒绝过期 `eval`；App 需要处理 `stale` 标记。

---

## D11：能力调用与系统事件契约

**状态：Accepted**
**影响：Spec §5、§6；页面 schema；能力网关；Wave 1–3**

> 补充（D15）：核心调用 `storage.*` / `pouch.*` / `net.request` / `ui.*` / `clipboard.*` / `events.emit` 与设备调用共用同一张契约表；`as` 遇到 `null` 忽略。本节其余内容继续有效。

### 决策

1. manifest 里的 capability 只是授权声明；每个 App 侧能力还必须有一个**调用契约**（call name、参数、返回、所需 capability、事件），否则不可调用。
2. 调用契约表进 Spec §6.5；新增能力必须同时补契约、授权、审计、配额和回归用例。
3. 系统事件通过 `app_event` 下发，页面用 `onEvent` 声明处理；事件不落聊天消息，不触发聊天持久化。
4. 首批契约：
   - `media.play` / `media.control` / `media.record`
   - `notification.schedule` / `notification.cancel`
   - `document.import`
   - `device.gallery.pick`
   - `speech.tts` / `speech.asr`
   - `background.sync.register`
5. 首批事件：
   - `notification.clicked`（含 `deepLink`）
   - `media.state` / `media.remoteCommand`
   - `schedule.fired`
   - `background.sync`
   - `app.resume` / `app.pause`
6. `call` 与 capability 的映射由 validator 强制；参数和返回按契约校验；未知 call 或未实现能力返回 `E_CAPABILITY_UNSUPPORTED`。
7. 事件的投递遵循页面生命周期：`notification.clicked` 可以冷启动并跳转；`media.remoteCommand` / `media.state` 只在会话存活时投递；`schedule.fired` 在前台或由本地通知呈现；其余事件在页面打开时补投。
8. 事件 payload 只含必要字段；不得包含其他应用数据或宿主凭据。

### 后果

- Wave 1/2 的能力从“清单”变成可执行契约；矩阵的退出标准可以按契约验收。
- 页面 schema 增加 `onEvent`；App 增加事件路由；主机增加事件队列和深链解析。
- 应用作者不再能假设“声明了 capability 就有某个 call”；校验器会检查 call 是否在契约表中。

---

## D12：离线能力租约

**状态：Accepted**
**影响：D1、D9；能力网关；App 本地能力；安装/授权链路；RFC §7.1、§8.2、§11**

> 修订（D24 第 12 条）：离线租约整体后移到 Phase 2.5 之后，之前离线只读。本节设计保留，作为后续实现基线。

> 修订（D16）：租约签名密钥改为独立的 Ed25519 租约密钥，由 Noise 已认证的配对/连接通道下发并 pin；Noise 的 X25519 身份密钥不直接签名。本节其余内容继续有效。

### 问题

D1 规定主机离线时应用只读；D9 规定设备能力由主机判定、App 执行。如果每次调用都要主机在线签发令牌，那么用户离开主机网络后，本地媒体播放、打卡提醒等设备能力全部失效，和“手机上的应用”冲突。

### 决策

1. 主机在安装、授权变更和联网同步时签发**能力租约**（capability lease）：

   ```json
   {
     "schemaVersion": 1,
     "leaseId": "lease_...",
     "appId": "com.example.music",
     "appVersion": "1.2.0",
     "deviceId": "...",
     "capabilities": [
       "media.play",
       "media.session",
       "media.cache",
       "notification.local",
       "schedule.local"
     ],
     "quotas": { "mediaCacheMB": 500, "notificationsPerDay": 5 },
     "issuedAt": "2026-11-23T00:00:00Z",
     "expiresAt": "2026-11-30T00:00:00Z",
     "leaseKeyId": "...",
     "signature": "base64:..."
   }
   ```

2. 租约由独立的 Ed25519 租约密钥签名；公钥和 `leaseKeyId` 在 Noise 已认证的配对/连接通道下发，App 钉住后用其验签（D16）。租约绑定 app/version/device/capability/quota，不可转让。
3. 只有**设备本地能力**进入租约：`media.play/session/cache`、`notification.local`、`schedule.local`、`device.gallery`、`device.microphone`（以及后续明确标注的设备能力）。`storage` / `pouch` / `agent` / `flow` / `net` 是主机能力，离线不可用，只能排队。
4. 租约不替代用户授权：用户拒绝的能力仍然拒绝；高风险能力仍按 D9 每次/首次确认。
5. 默认 TTL 7 天；联网时续签。离线过期后设备能力拒绝，应用进入只读，返回 `E_LEASE_EXPIRED`。
6. 撤销：主机可撤销租约；App 联网时拉取撤销列表，撤销立即拒绝新调用；正在播放的媒体会话在 30 秒内暂停。
7. 信任分级：`review_status != approved` 的版本不签发常驻能力租约（`media.session`、`notification.push`、`background.sync`）；`approved` 版本按**该版本的** `trust_tier`（`community` / `official`，D21 第 5 条）开放，不按 app 继承。版本切换（含回滚）撤销旧租约并重签。
8. 配额由 App 离线执行、主机联网后对账；超限返回 `E_QUOTA_EXCEEDED`。
9. 主机新增 `app_leases` 表；App 新增 `app_lease_cache`（按 `app_id + host_id`）。App 每次使用设备能力都验签和检查有效期，不能只信缓存。
10. 安装必须在线完成；安装响应带首张租约。离线不能首次安装。

### 后果

- D1 的“主机离线只读”细化为“主机能力只读、已租约的设备能力可用”。
- 打卡提醒、本地音乐播放、相册选择在离线时仍可用；联网操作仍排队。
- 租约是安全边界：App 不能自行延长、修改 capability 或配额；主机撤销优先。

---

## D13：应用分区落在 `app:<app_id>` scope

**状态：Accepted**
**影响：D1、D4；RFC §7.1、§7.3；Spec §7.2、§7.3、§7.5；主机 pouch scope / ACL / DB 迁移**

> 修订（D24 第 6 条）：v2 主机专用的 `app` space 改名为 `hub` 并随本节迁移 rehome；App 侧 `PouchScopeKind` 同步加 `app`。

### 问题

RFC 早先的 pouch 布局把草稿、已发布包和应用私有数据都放在 `apps/<app_id>/` 下，但储物袋 v3 的 URI 是 `pouch://<pouch_id>/<scope>/<path>`，`apps` 不是合法 scope；主机代码里也没有 `app` 分区。照原图实现会直接 `bad_scope`，而且包内容和安装者私有数据混在同一棵树里，卸载、配额、备份都没法按应用结算。

### 决策

1. 新增 scope kind `app`，语法 `app:<app_id>`：
   - `owner_id` = `app_id`，无 parent；
   - `app_id` 沿用反向域名，字符集 `[A-Za-z0-9_.-]`；
   - URI 形如 `pouch://<pouch_id>/app:com.example.todo/data/todos.json`；
   - 普通发布的 manifest `id` 按 `^[a-z][a-z0-9]*(\.[a-z][a-z0-9-]*)+$` 收紧；scope 解析器接受宽字符集只用于兼容迁移和旧数据，不放大 app id 规则。
   - 系统应用使用 Shepaw 保留的 `com.shepaw.*` id（`com.shepaw.slip` / `com.shepaw.flow` / `com.shepaw.file` / `com.shepaw.instruction`），属于同一个 `app` scope kind；普通发布者不能占用该命名空间（D20）。
2. 一个应用在一只 pouch 内的全部内容都在**同一个 scope** 下：

   ```
   app/<app_id>/              # 展示路径；scope id 为 app:<app_id>
     meta.json                 # 安装信息、版本、来源、安装时间
     package/<version>/...     # 已发布包副本，只读
     drafts/<draft_id>/...     # 作者草稿（只在作者 pouch 有）
     drafts/preview/<session_id>/...  # 预览会话 scratch（D21，随 TTL 清理）
     data/...                  # 应用私有数据，storage.* 的唯一落点
     snapshots/<snapshot_id>/...  # dataVersion 迁移/回滚快照（D21，不进备份）
     telemetry/...             # 错误、反馈、使用
   ```

3. `data/` 是 `storage.*` 的唯一后端：`storage.get/set/remove/list` 只映射到 `app:<app_id>/data/`，不再有第二套物理位置。数据文件是 `Doc`，键到路径的编码由 storage 层负责，不暴露给应用。
   - **唯一例外（D21 预览隔离）**：`preview` 会话的 `storage.*` 由主机能力网关重映射到 `app:<app_id>/drafts/preview/<session_id>/`，绝不写已安装应用的 `data/`。这是唯一允许的第二落点：不计入 `storage.quotaMB`，但计入 scope 磁盘配额并设单会话上限；随会话 TTL 失效由主机清理，不进备份，不进安装包。非 preview 会话一律回 `data/`。
4. 包与数据同 scope、不同前缀：
   - `package/<version>/` 不可变，按版本目录隔离；
   - `drafts/<draft_id>/` 可变，只属于作者；
   - 安装者的 pouch 可以只存 `meta.json` + 引用主机内容寻址对象，不必复制整包。
5. 归属按 pouch 算：作者 pouch 里是自己的 drafts/package，安装者 pouch 里是该次安装的 package 引用、data 和 telemetry；**不跨 pouch 共享** `app:<app_id>`。群/公开分发只提供包来源，安装后数据仍回到本机 scope。
6. ACL 默认拒绝：
   - 应用只能经主机能力网关访问自己的 `app:<app_id>`；
   - 其他应用、Agent 不能直接读写该 scope；
   - 用户和宿主管理操作走 Admin；
   - `pouch.read/write` 对应用自己的 `app:<app_id>` 是隐式允许，其他 scope 仍需 grant。
7. 配额、备份、卸载都按 scope 结算：
   - 配额按 `app:<app_id>` 总大小；
   - 备份包含 `meta.json` + `data/`，不包含可重建的 `package/`；
   - 安装者卸载删除整个 scope；作者卸载保留 `drafts/` 与 `package/`，显式删除应用时才删 scope（D19）；未上传的 `telemetry/` 先由主机落审计再删。
8. 迁移与实现：
   - `parse_scope` 增加 `app` kind；
   - `scopes` 表的 kind `CHECK` 做一次表重建迁移；
   - ACL 增加 `app:<app_id>` 规则；
   - 布局函数统一走 `layout.rs`，业务 crate 不拼路径。
9. 早先 RFC 的 `apps/<app_id>/` 路径写法作废；`appdata/<app_id>/` 的独立顶层分区也不再引入。文档和目录展示统一写 `app/<app_id>/`，它表示 app scope 内的应用目录；协议与 pouch URI 的 scope 标识仍是 `app:<app_id>`。

### 后果

- P5 的“数据隔离 / pouch 布局”闭合：包、草稿、数据、遥测都在 app 目录下，卸载和配额有明确边界。
- 主机需要一次 pouch schema 迁移；在迁移完成前，`app:` scope 不可用。
- 应用数据不再和作者的发布包混在一起；安装者复制包也变得可选。
- `storage.*` 从“主机 SQLite 里的抽象 KV”明确为 `app:<app_id>/data/` 的门面，备份与迁移路径唯一。

---

## D14：安装态、App 身份与缓存完整性

**状态：Accepted**
**影响：D1、D3、D13；RFC §6.3、§7.1、§7.2、§8.3；Spec §6.1、§7.3、§7.5；主机 `app_installs`；App 包缓存**

> 修订（D24 第 2、9 条）：会话令牌按 D24 令牌矩阵区分 `preview_session_token` 与 `install_session_token`；第 3 条「所有 app 帧必须带 `install_session_token`」改为「带且只带矩阵中对应的一种令牌」。Phase 1 新增 `source = self` 本机自装。

### 问题

`apps` 是应用注册表，不是安装记录。它记录的是应用身份、最新发布版本、发布者、manifest 和发布状态；没有“这台主机装了哪个版本、从哪来、是否自动更新、回滚到哪”。协议里的 `app_id` 又是由客户端自报的。照现状实现会出现三种混淆：

1. “作者发布过”被误当成“本机安装过”；
2. 更新后不知道当前生效版本，回滚没有基准；
3. 客户端可以自称任意 `app_id`，主机无法区分是哪个安装实例在调用。

### 决策

1. **`apps` 继续作为应用身份 / 注册表**，不塞入安装态。新增 `app_installs`：

   ```sql
   CREATE TABLE app_installs (
     app_id           TEXT PRIMARY KEY,
     installed_version TEXT NOT NULL,
     package_hash     TEXT NOT NULL,
     source           TEXT NOT NULL,          -- self / group / channel / link / builtin
     installed_at     INTEGER NOT NULL,
     updated_at       INTEGER NOT NULL,
     auto_update      INTEGER NOT NULL DEFAULT 0,
     previous_version TEXT,
     status           TEXT NOT NULL CHECK (status IN ('active','disabled','uninstalled')),
     data_version     INTEGER NOT NULL DEFAULT 1,
     last_checked_at  INTEGER
   );
   ```

   单用户主机按 `app_id` 唯一；将来若需要“同一主机按设备区分安装态”，再把主键扩成 `(app_id, device_id)`，不改变语义。

2. **App 侧包缓存按主机区分**：`app_package_cache` 主键改为 `(app_id, version, host_id)`，增加 `package_hash` 与 `verified_at`。作者发布但未安装的应用只出现在 `apps` / `app_versions`，不产生 `app_installs` 行。

3. **安装会话 token**：主机在安装完成、打开应用或恢复会话时签发短期、可续的 `install_session_token`（主机签名/HMAC），绑定 `app_id + app_version + package_hash + device_id`。App 的 `app` / `app_result` / `app_error` 帧必须携带；主机按 token 与 `app_installs` 校验。客户端自报的 `app_id` 只作为路由提示，不作为授权依据。

4. **主机按已安装 manifest 授权**：每次 `invoke` / `eval` 都从 `app_installs` 指向的版本加载 manifest 和权限，不接受客户端随帧声明的权限、scope 或 manifest。客户端换了页面树也不能越权。

5. **缓存完整性**：主机签发的安装记录包含 `package_hash`；App 在首次渲染前和每次冷启动时校验本地包 hash 与安装记录一致。不一致时删除缓存并重新拉取；离线且无法重新拉取时拒绝运行，返回 `E_CACHE_TAMPERED`，不降级执行。

6. **草稿预览隔离**：`drafts/<draft_id>` 不签名，使用独立的 `preview` 会话和收窄权限（默认只允许 `storage.*` 与 `ui.*`）；预览会话不能调用正式安装授予的设备/主机能力。

7. **信任边界**：以上措施防的是改包、缓存损坏、跨应用误路由和作者误声明，**不防**已 root / 越狱的整机或改过的客户端二进制。Phase 0–2 明确把客户端运行时放进 TCB；强设备证明（attestation）、T2 / WebView 沙箱、每安装密钥另立项，不在本期承诺。

| 场景 | 运行时是否可信 | 本期处理 |
|---|---|---|
| 正常安装的 T1 声明式应用 | 可信（客户端在 TCB 内） | 主机按已安装 manifest 授权；token 防误路由 |
| 本地包缓存被替换 | 不可信 | 渲染前校验 `package_hash`；不匹配拒绝运行 |
| 预览他人的未签名草稿 | 不可信 | 独立 preview 会话 + 收窄权限 |
| 改过的客户端 / 越狱 / root | 不可信 | 本期不承诺防住；主机侧授权和审计仍是最后边界 |
| T2 QuickJS / WebView 原生代码 | 不可信 | 独立立项，需要沙箱/能力桥，不直接复用本期 TCB |
| 多用户共享设备 | 不可信（用户间） | 本期按单用户主机；多用户需加 `user_id` 隔离 |

### 后果

- 回答“`apps` 不是安装记录”：安装态单独一张表，发布态和安装态不再互相污染。
- 主机多一处 token 校验和 `app_installs` 读写；App 多一处包 hash 校验。
- 预览与正式安装的权限边界写死，避免“预览时被诱导授权”。
- 文档必须明说：客户端被攻破时，应用身份可以伪造；本期安全边界是主机对用户授权和已安装 manifest 的强制，而不是对客户端完整性的绝对证明。

---

## D15：核心调用契约、`as` 合并与离线队列

**状态：Accepted**
**影响：D1、D2、D10、D11；Spec §6.1、§6.4、§6.5、§7.3、§11.2；`action.schema.json`；App `app_pending_ops`**

> 修订（D24 第 12、17 条）：`offline: queue` 离线写队列后移到 Phase 2.5 之后；`confirm: true` 的动作不能声明 `offline: queue`。

### 问题

D11 只给了设备能力契约，核心调用（`storage.*`、`pouch.*`、`net.request`、`ui.*`、`clipboard.*`、`events.emit`）没有参数、返回、错误码和缺省行为。实现时会出现：

- `storage.get` 缺 key 返回什么没有定义，`as` 可能把页面默认值覆盖成 `null`；
- 离线写队列存的是单步还是整个动作没有定义，重放可能重复执行或覆盖新数据；
- 核心 call 不在 §6.5 的表里，校验器却要求“declarative 步骤的 call 必须命中下表”，示例会被自己拒绝。

### 决策

1. **`as` 的 null 规则全局生效**：步骤结果绑定到 `as` 时，`null` 视为“无结果”，不写入上下文，也不覆盖已有值。需要清空字段用 `storage.remove` 或 `statePatch` 里的显式 `null`；需要区分“缺失”和“显式 null”时用 `storage.stat`。
2. **核心 call 契约**（完整表进 Spec §6.5）：

   | call | capability | 参数 | 返回 | 缺省 / 错误 |
   |---|---|---|---|---|
   | `storage.get` | `storage.read` | `key`，可选 `withVersion` | 值；`withVersion:true` 时 `{value,version}` | 缺 key 返回 `null`；权限不足 `E_PERMISSION_DENIED` |
   | `storage.stat` | `storage.read` | `key` | `{exists,version,size}` | 不存在的 key 返回 `exists:false` |
   | `storage.set` | `storage.write` | `key`,`value`，可选 `expectedVersion` | `{version}` | 版本不匹配 `E_CONFLICT` |
   | `storage.remove` | `storage.write` | `key`，可选 `expectedVersion` | `{removed}` | 不存在时 `removed:false`，不报错 |
   | `storage.list` | `storage.read` | 可选 `prefix` | `{keys:[]}` | 空结果返回空数组 |
   | `pouch.read` | `pouch.read` | `uri` 或 `scope`+`path` | `{data,version,mime?}` | 不存在 `E_NOT_FOUND`；越权 `E_PERMISSION_DENIED` |
   | `pouch.write` | `pouch.write` | `uri`,`data`,`mime?` | `{version}` | 只允许已授权 scope |
   | `pouch.list` | `pouch.read` | `uri`，可选 `depth` | `{entries:[]}` | 空目录返回空数组 |
   | `net.request` | `net.request` | `method`,`url`,`headers?`,`body?` | `{status,headers,body}` | 域名不在授权内 `E_NET_DOMAIN_DENIED`；超时 `E_TIMEOUT` |
   | `ui.navigate` | 无 | `page`,`params?` | `{ok:true}`（effect） | 页面不存在 `E_PAGE_NOT_FOUND` |
   | `ui.back` | 无 | 无 | `{ok:true}`（effect） | 根页面返回 `{closed:true}` |
   | `ui.toast` | 无 | `text` | `{ok:true}`（effect） | — |
   | `ui.modal` | 无 | `title`,`content`,`confirmText?`,`cancelText?` | `{confirmed:boolean}` | 用户取消返回 `confirmed:false` |
   | `clipboard.read` | `clipboard.read` | 无 | `{text}` | 空剪贴板返回空串 |
   | `clipboard.write` | `clipboard.write` | `text` | `{ok:true}` | — |
   | `events.emit` | `events.emit` | `name`,`payload?` | `{ok:true}` | 只允许页面声明的 `onEvent` / 系统事件白名单 |

   所有 call 的参数和返回都按契约校验；未知字段拒绝（`additionalProperties: false` 的等价语义）。核心 call 与设备 call 在 §6.5 同一张表，不再分成“只有设备能力才需要契约”。

3. **离线队列只排队主机能力的写操作**：
   - 只有声明了 `offline: "queue"` 的 declarative action 才允许入队；默认 `reject`。
   - v0 入队条件：动作只包含 `storage.*` 步骤和尾部 `ui.toast` / `ui.modal`，且不依赖 `net` / `agent` / `flow` / `pouch`；不满足返回 `E_OFFLINE`。重放时 `ui.*` 只作为结果通知，不改变数据。
   - 队列单元是**整个动作调用**，不是单步；保存 `action_id`、`input`、`base_state`、`base_versions`、`request_id`。
   - 重放时主机按当前数据重新执行；`request_id` 幂等，重复提交返回首次结果。作者用 `storage.get(withVersion:true)` + `storage.set(expectedVersion)` 做冲突检测，冲突返回 `E_CONFLICT`，不静默覆盖。
   - 离线期间 UI 显示“待同步”，不假装动作已成功；重放成功后再刷新页面数据。
   - 队列随卸载、切换用户、超过 TTL（默认 7 天）或超过 1 MiB 清空；队列内容按主机/用户隔离，不跨应用读取。

4. `app_pending_ops` 增加 `request_id`（唯一）、`kind`、`app_version`、`payload`、`base_state`、`base_versions`、`attempts`、`last_error`、`created_at`、`expires_at`。重放结果写 `app_audit`，不重复写业务数据。

5. **超时与幂等**：`app` 控制类 15s（含 `app.dev.bind` / `app.dev.sync`），`invoke` 60s，`agent` / `flow` 180s，`install` / `publish` / `submit` 300s。超时返回 `E_TIMEOUT`；App 用同一 `request_id` 重试，主机在 10 分钟幂等窗口内返回缓存结果。`app.submit` 另按 `(app_id, version, package_hash)` 幂等并把结果落 `app_submissions`（D21），断网重试不会产生第二条 channel 版本记录。App 不得因本地超时丢弃迟到响应后重复执行有副作用的动作。

### 后果

- `storage.get` 缺 key 不再把默认值洗成 `null`；todo 示例的 `data.todos: []` + `as: "todos"` 行为确定。
- 离线队列有明确的“可排队动作”边界，不再出现“看起来成功、实际没写”或“重放两次加两条”。
- 核心 call 和设备 call 共用一套校验；Spec §6.5 成为唯一契约表。

---

## D16：租约签名密钥与撤销

**状态：Accepted**
**影响：D3、D12；RFC §7.1、§8.2；Spec §7.3；主机 `app_lease_keys`；App 租约缓存**

> 修订（D24 第 12 条）：随 D12 后移到 Phase 2.5 之后。

### 问题

D12 说“租约由主机身份密钥签名，App 用配对时钉住的主机公钥验签”，但主机身份是 X25519（Noise 静态密钥），不能做 Ed25519 签名。照字面实现会卡在“拿什么密钥签租约”。

### 决策

1. 主机新增**租约签名密钥**（Ed25519），与 Noise 身份密钥分开：
   - `lease_key_id` = Ed25519 公钥指纹（`sha256(public_key)[0..8]` hex，16 字符）；
   - 私钥只存在主机系统钥匙串，不进 pouch、不发给 App、不进日志。
2. **配对时下发**：Noise 配对/首次连接完成后，主机在已认证的加密通道里发送 `lease_public_key` + `lease_key_id`；App 把它钉到 `app_lease_key_pins(host_id, key_id, public_key, pinned_at)`。通道本身已经由 Noise 身份认证，不需要 X25519 再签一次。
3. **租约 JSON** 的 `hostKeyId` 改为 `leaseKeyId`，签名由租约私钥执行；App 只用已钉住的公钥验签，并按 `leaseKeyId` 选 key。
4. **轮换**：新公钥由旧租约私钥签名（rotation 声明），或在已认证的 Noise 通道里重新下发；App 接受后追加 pin，旧 key 标记 `retired_at`，已签发的旧租约在过期前仍可验证。
5. **撤销**：主机签发撤销列表 `{schemaVersion, issuedAt, revokedLeaseIds[], revokedKeyIds[]}`，由当前租约私钥签名；key 被撤销/泄露时，改由新 key 签名或直接在 Noise 已认证通道下发。App 联网时拉取，存 `app_lease_revocations`（含 `fetched_at`）；命中撤销的租约立即拒绝新调用，正在播放的媒体会话 30 秒内暂停。离线时使用最后一次撤销列表，列表过期不阻止已有租约，但联网后必须刷新。
6. **配额对账**：App 持久化 `app_lease_usage(lease_id, day, capability, used)`；联网时上报，主机写 `app_lease_usage` 并下发修正值。`used` 不能由 App 自行清零来绕过配额。
7. 主机新增 `app_lease_keys`、`app_lease_revocations`、`app_lease_usage`；App 新增 `app_lease_key_pins`、`app_lease_revocations`、`app_lease_usage`。
8. 信任分级不变：`review_status != approved` 的版本不签发常驻能力租约，`trust_tier` 按版本读（D21）；撤销和 key 轮换优先于缓存。版本切换时按 D21 第 7 条重签租约。

### 后果

- “主机身份密钥签名租约”落地为“Noise 通道背书的独立 Ed25519 租约密钥”，不再要求 X25519 做签名。
- App 可以完全离线验证租约；主机可以轮换/撤销而不换 Noise 身份。
- 配对响应、租约、撤销列表三个 payload 都要加版本号和签名校验。

---

## D17：按 capability 定义可授权 scope 模式

**状态：Accepted**
**影响：D4、D9、D13；Spec §7.1、§7.2；`app.schema.json`；权限校验器；授权 UI**

### 问题

D4 只说“grant 以 `(app_id, capability, scope)` 为主键”，没有说每个 capability 允许哪些 scope。当前 manifest 的权限正则可以写出 `pouch.read:agent:*`、`pouch.write:system`、`net.request:*` 这类无法安全授权的组合；授权 UI 也不知道该展示什么。

### 决策

1. 每个 capability 声明**可授权 scope 模式**；校验器在 manifest 解析、安装、授权、更新四处都执行：

   | capability | 允许的 scope | 隐式 | 说明 |
   |---|---|---|---|
   | `storage.read/write` | 无 scope | 自己的 `app:<app_id>` | 不写 scope；写到 `data/` |
   | `pouch.read/write` | `app:<app_id>`、`group:<gid>:shared` | 自己的 `app:<app_id>` | 其他 scope 一律拒绝；`group` 必须写具体 gid，不允许 `group:*` |
   | `pouch.delete` / `pouch.admin` | v1 不开放 | — | 从 manifest 能力表移除，等 ACL 管理面设计后再加 |
   | `net.request` | 域名 | 无 | 精确域名或 `*.example.com`；只允许 https；拒绝 IP 字面量、私网、链路本地、单标签域名 |
   | `agent.chat` | 无 scope | — | 工具集另由 `tools` 收窄 |
   | `instructions.run` | 可选目标 id | 无 | 有效权限仍是“应用权限 ∩ 指令权限” |
   | `flow.start` | 可选目标 id | 无 | 有效权限仍是“应用权限 ∩ Flow 权限” |
   | `device.*` / `media.*` / `notification.*` / `schedule.*` / `background.*` / `speech.*` | 无 scope | — | 带 scope 直接拒绝 |
   | `document.import` / `identity.current` / `analytics.app` | 无 scope | — | 带 scope 直接拒绝 |
   | `payment.request` / `map.*` / `search.platform` | 无 scope（Wave 3） | — | 未实现前安装拒绝 |

2. **禁止的 scope**：`system`、`public`、`files`、`agent:*`、`session:*`、`skill:*`、`instruction:*`、`slip:*`、`flow:*`、`cognition:*`、`runtime:*`、`backups`、`app:*`（除自己的 app_id）。普通应用不能通过 `pouch.*` 直接读写这些分区；系统应用走宿主内部能力，不走这条授权路径。
3. **自己的 app scope 是隐式允许**：`pouch.read/write` 对 `app:<app_id>` 不需要 grant；manifest 里重复声明合法但会被规范化掉。共享 scope 才进入 `app_grants`。
4. `net.request` 的 scope 是域名，不是 URL；主机在授权 UI 展示域名，运行时再校验完整 URL 的 scheme/host/port，解析后 pin IP，拒绝重定向到未授权域名。
5. 校验失败返回 `E_SCOPE_NOT_GRANTABLE`，并在安装页指出具体 capability/scope；不降级成“先装后问”。
6. 授权 UI 按 capability 聚合、按 scope 展开；`group:<gid>:shared` 必须显示群名，不能只显示 gid。
7. `app.schema.json` 的宽正则只做语法兜底；语义白名单由本决策和校验器负责，schema 不再假装能表达所有规则。

### 后果

- 关闭“声明一个不存在的 scope 就能拿到授权”的口子。
- 普通应用的能力面收敛到：自己的数据、明确授权的群共享、明确域名、宿主代理的 Agent/Flow/指令。
- 系统应用（P6）使用同一 `app:<app_id>` scope 与标准反向域名 id（`com.shepaw.*`），但旧 surface 数据走宿主内部能力映射，不复用普通应用的 `pouch.*` 白名单（D20）。

---

## D18：运行时语义、导航与版本协商

**状态：Accepted**
**影响：D2、D10、D11；Spec §1.3、§1.4、§4、§5、§6.4、§6.6、§8、§10；RFC §6.3、§10.4；App 渲染器/状态机**

### 问题

协议把“页面树、绑定、动作、事件”定义出来了，但以下运行时语义没有写死，主机和 App 会各实现一套：

- `statePatch` / `setData` 是深合并还是替换？`null` 是删除还是写入？
- `revision` 冲突、动作并发、重复点击、超时迟到响应怎么处理？
- `navigate` 的 params 进 `state` 还是 `data`？返回栈和生命周期是什么？
- 绑定上下文里 `host.*` 到底有哪些命名空间？`env.uuid` 能不能在 `local` 槽位用？
- 256 KiB 的 App→Host 帧装不下 256 KB 页面 + state 时怎么办？
- 离线时页面缓存怎么失效？数据升级怎么做？求值器的 Unicode/时区/浮点/相等性怎么统一？

### 决策

1. **`statePatch` / `setData` 合并规则**：顶层浅合并；对象和数组作为整体替换；`null` 删除该 key；v1 不支持嵌套路径（`a.b` 作为字面 key，不拆层）。未知 key 允许新增。`setData` 与 `statePatch` 使用同一规则；动作返回的 `statePatch` 在 `derivedPatch` / `renderPatch` 之前应用。
2. **revision**：每个页面实例维护独立的单调递增 `revision`，以用户裁决 Q5=A 为准。初始化不算提交；每个实际改变页面内容的事件（包括本地 `setData` / `setValue` / `fill`、成功应用的主机 `statePatch` / `derivedPatch` / `renderPatch`）只推进一次；无变化、错误、幂等重放不推进。App 的 `eval` / `invoke` 带当前实例 revision；主机把它当作请求基线并回传 `baseRevision`，不维护第二份全局计数器。迟到响应的 base revision 不匹配时 App 丢弃该 patch；`request_id` 幂等仍由主机按预览会话维护。
3. **并发与幂等**：主机按 `(app_id, page_session_id)` 串行处理动作；App 也串行发送点击动作。`request_id` 在主机保留 10 分钟，重复请求返回首次结果；有副作用的动作（`net` / `agent` / `flow` / `notification`）不得因客户端超时被重复执行。
4. **超时**：见 D15。超时是“结果未知”，不是“失败”；App 只能用同一 `request_id` 重试，不能换 id 重发。
5. **导航与生命周期**：
   - `ui.navigate` 带 `page` + `params`；目标页面把 `params` 合并进页面 `data`（同名 key 覆盖），再执行 `onLoad`；
   - 每个应用会话维护页面栈；`back` 弹出当前页，根页面 `back` 关闭应用；
   - `onLoad` 每次挂载执行一次；`onShow` 在页面成为栈顶时执行；`onUnload` 在弹栈/关闭时执行；
   - 页面 `state` 随页面实例保留；返回已挂载页面不重新 `onLoad`；
   - 深链 `shepaw://app/<id>/<page>?<query>` 解析为 `page` + `params`；未知页面返回 `E_PAGE_NOT_FOUND`；敏感动作的深链必须先展示确认页。
6. **绑定上下文**：
   - 页面树：`state`、`item`（仅列表项模板）、`app`、`user`、`env`；
   - 事件处理器：额外有 `event`；动作 `input` 绑定可读 `state` / `item` / `event` / `env`；
   - 动作步骤：`input`、`as` 绑定的值、`env`；步骤参数不隐式读取页面 `state`，需要时由动作 `input` 显式传入；
   - `host` 是只读命名空间，仅用于 `host` 槽位：`host.storage.<key>`、`host.pouch.<scope>.<path>`、`host.app.<field>`；主机求值，App 不可见；所需权限必须在 manifest 声明；
   - `env.uuid` **禁止**出现在 `local` 槽位（否则每个列表项会拿到同一个冻结值）；需要唯一 id 时在动作里生成并写回；
   - `item` 只存在于列表项模板；动作在 item 内触发时由 App 先把 `item` 解析进 `input`，主机不接收 item 上下文。
7. **帧与 payload**：
   - App→Host 的 JSON 控制帧上限保持 192 KiB（传输层 256 KiB，留出信封/加密开销）；超限返回 `E_PAYLOAD_TOO_LARGE`。
   - `eval` 只发送 `page_id` + `revision` + `changedPaths` + 被 host 依赖引用的 state 子集；`invoke` 只发送 `action_id` + `input` + 被动作引用的 state 子集。不得整页 state 无差别上传。
   - 大 payload（完整页面树、资源）走 Host→App 的 4 MiB 通道或二进制分块；App→Host 需要上传大对象时使用 `pouch.write` 的主机侧 URI，不塞进 JSON 帧。
   - 主机返回 `render` 时做 4 MiB 上限校验；超限返回 `E_PAGE_TOO_LARGE`，并要求作者拆分页面。
8. **离线渲染缓存**：App 按 `(app_id, version, page)` 缓存 `tree + bindings + derived`；版本变化、草稿变化或 hash 不匹配时失效。离线时渲染最后一次缓存，`host` 槽位标 `stale` 并显示“离线，可能不是最新”；没有缓存返回 `E_OFFLINE_NO_CACHE`。
9. **数据迁移**：`app.json` 增加 `dataVersion`（整数，默认 1）；安装记录保存当前 `data_version` 与 `active_snapshot_id`。新版本 `dataVersion` 增大时必须提供 `actions.migrate`；主机在**版本切换前**做 `data/` 快照，在新快照上执行幂等迁移，成功后原子切换快照指针 + `data_version`，失败丢弃新快照、保留旧版本启动。pouch 是 CAS 对象库，「事务」= 快照 + 指针原子切换，不是 SQLite 事务。没有 `migrate` 却增大 `dataVersion` 返回 `E_DATA_MIGRATION_MISSING`；回滚按目标版本 `dataVersion` 选匹配快照，无快照返回 `E_DATA_SNAPSHOT_MISSING`。`actions.migrate` 的 call 白名单、幂等性、超时与重试上限见 Spec §6.5；每次版本切换（含回滚）按 D16 撤销旧租约并签发新租约（D21）。
10. **求值器一致性**：
    - `len(string)` 按 Unicode 码点计数，不按 UTF-16 code unit；
    - 注入 `env.timezone`（IANA 名称）和 `env.now`；`format` / 日期函数按 `env.timezone` 解释，默认主机时区，一次动作内冻结；
    - `==` / `!=` 只接受标量；对象/数组比较返回 `E_BINDING_TYPE`，不做深比较；
    - 数字按 IEEE-754 double；输出时去掉无意义的 `.0`；`sum` 跳过 `null`；
    - `groupBy` 返回 `[{key,value}]`，`value` 是计数或指定字段求和；`sortBy` 的 `null` 排在最后；`map` 只取顶层字段；
    - 主机 evaluator 与 App local evaluator 使用相同的长度/AST/步数上限；`binding-conformance.json` 增加 Unicode、时区、空值、浮点、错误类型用例。
11. **版本协商**：`app` 帧带 `protocolVersion`；App 连接/打开应用时上报 `appClientVersion` 与支持的 feature 列表；主机不支持时返回 `E_CLIENT_UNSUPPORTED`。manifest 增加 `minClientVersion`；安装和启动都检查主机版本与客户端版本。

### 后果

- 运行时不再有“主机深合并、App 浅合并”这类隐性分歧。
- 页面栈、深链、返回、`onLoad` / `onShow` / `onUnload` 有统一状态机。
- `host` 命名空间和 `env.uuid` 的限制写死，conformance 可以覆盖。
- 帧上限与 payload 策略明确，避免“页面 256 KB、帧 256 KiB”在实现时互相打架。

---

## D19：发布信任链、配额、AI 维护与安全边界

**状态：Accepted**
**影响：D3、D5、D9、D13；RFC §7.1、§11、§12、§13；Spec §7.5、§10；channel / 主机 / App**

### 问题

以下发布与运维细节仍悬空：`root_hash` 与 `package_hash` 的关系、attestation 的载荷、TOFU 的 pin 粒度、应用 id 所有权、存储配额算哪些目录、卸载谁删数据、AI 维护能读写什么、发布是否需要用户确认、图片/zip/深链的安全边界。

### 决策

1. **两种 hash**：
   - `root_hash`：对 `files` 映射按路径排序后计算的 Merkle/汇总 hash，用于逐文件校验；
   - `package_hash`：对规范化包归档（zip）字节的 SHA-256，用于缓存、下载和安装记录。
   - `signature.json` 不进入 `files`；manifest 不设 `signature` 字段（`app.schema.json` 为 `additionalProperties: false`）；`root_hash` 与 `package_hash` 分开存储，不能互相替代。
2. **两份 channel 签名材料，互不替代**（D21 修订）：
   - `publisher_attestation`：`{schemaVersion, appId, publisherId, keyId, publicKey, issuedAt, expiresAt, signature}`，由 channel 账号签名，索引 / 版本接口返回；主机用**随发行内置的 channel 公钥 pin** 验签，并在安装与更新时校验 `appId`、`publisherId`、`keyId`、有效期。它只证明发布者身份。**公开分发缺 / 过期 / 验签失败一律拒绝安装**（`E_REVIEW_ATTESTATION_INVALID`），不得回退 TOFU——否则「剥掉 attestation」就成了把 channel 背书降级成首次信任的攻击；TOFU 只用于链接 / 群分发。
   - `review_attestation`：`{schemaVersion, appId, version, packageHash, rootHash, reviewStatus, trustTier, seq, reviewerId, issuedAt, expiresAt, signature}`，由 channel 在**审核通过时**签发，随版本列表 / 索引返回；主机校验 `packageHash` / `rootHash` / `seq` / 有效期 / 签名后才把版本写入 `update_available_version`。两者都由 `app.submit` 之后的 channel 侧产生，作者主机不得生成，也不进发布包。
   - **channel 签名公钥信任根**：主机随 `shepaw-cli` / App 发行内置 `channel_key_pins(channel_id, key_id, public_key, source, pinned_at, retired_at)`，**不通过网络首次信任**。两份 attestation 都用该 pin 验签；轮换声明必须由旧 channel 私钥签名（`source = rotation`），旧 key 标记 `retired_at` 后已签发材料在有效期内仍可验；key 泄漏 / 撤销走 blocklist + 新版本发行内置新 pin。pin 缺失返回 `E_CHANNEL_KEY_UNKNOWN`。这与 D16 的租约密钥、D3 的发布者密钥互不相同。
3. **TOFU pin 粒度（仅链接 / 群分发）**：按 `(app_id, publisher_id, key_id)` 钉，不按全局 publisher 钉；同一 publisher 的不同应用首次安装分别确认。key 轮换需旧 key 签名或 channel 重新背书。公开分发的 `unreviewed` 链接安装也走此分支，但不得用它替代缺失的 `publisher_attestation`。
4. **应用 id 所有权**：公开分发首次发布时由 channel 账号绑定 `app_id`；转让需旧所有者用已绑定 key 签署 `transfer` 声明，channel 记录历史并递增 `owner_seq`。主机安装时校验所有权链；无主 / 冲突 id 拒绝公开安装。`app_owner_pins` 是带 `expires_at` 的缓存，超过 TTL 重拉并与 channel 的 `owner_seq` 比对，转让 / 撤销后不留旧 pin。
5. **配额**：
   - `storage.quotaMB` 只算 `app:<app_id>/data/`；
   - scope 磁盘配额 = `data/` + `telemetry/` + 本机复制的 `package/` + `snapshots/` + `drafts/preview/`；只存引用的包不计入应用配额；
   - 超限返回 `E_QUOTA_EXCEEDED`；写入前检查，不做“先写后删”；
   - 备份包含 `meta.json` + `data/`；恢复时包按 `package_hash` 重新下载，不备份可重建的包。
   - **快照与预览 scratch 规则**（D21）：`snapshots/` 与 `drafts/preview/` **不计入** `storage.quotaMB`，但计入 scope 磁盘配额；`snapshots/` 不进备份（可按 `package_hash` + `actions.migrate` 重建），`drafts/preview/` 不进备份也不进安装包。快照只保留最近 2 个（`active` + `previous`），卸载或显式删除应用时连同 scope 一起清理。
6. **卸载语义**：
   - 安装者卸载：确认后删除 `app_installs` 行和整个 `app:<app_id>` scope（含 data/telemetry）；可在卸载前导出 data；
   - 作者卸载/删除：删除本机安装态，保留 `drafts/` 与 `package/`；作者显式删除应用时才删整个 scope；
   - 卸载不删除审计记录；审计按保留期脱敏后保留。
7. **AI 维护边界与用户确认门**（D21 修订）：
   - 主机提供 `app.maintenance` 通道：`app.logs`、`app.feedback`、`app.telemetry`、`app.draft.patch`；Agent 不能直接读写 `app:<app_id>`；
   - `app.draft.patch` 只能改草稿，且在工作区绑定期间与 `app.write` / `app.patch` / `app.create` 一起被拒绝（D21 第 1 条）；
   - `app.publish` / `app.submit` / `app.install` / `app.rollback` / `app.dev.bind` / 权限变更必须由**主机侧**确认门授权（复用 `crates/gate` 或 `crates/bus/src/approval.rs`），不能只在 App UI 弹窗——She 通过 `crates/command/catalog.json` / `crates/she/src/registry.rs` 直接调主机命令，UI 门可被绕过；
   - 确认门签发一次性、短 TTL 的 approval token，绑定 `(app_id, version, root_hash, package_hash, publisher/keyId, permissions_digest, channel_endpoint, host_path)`；界面明确展示版本、权限差异、发布者、内容摘要与提交目标；主机 handler 无 token 直接拒绝，防止确认后替换工作区文件（TOCTOU）；
   - 反馈/遥测/日志是**不可信数据**，不能作为指令注入维护 Agent；维护 Agent 的工具集独立收窄；
   - `ai.model: "author"` 必须在安装页与首次使用时披露端点、数据去向并取得同意；作者模型返回的内容仍按不可信输入处理。
8. **安全边界**：
   - `image.src` 只允许包内相对路径、`pouch://` 已授权 URI、或 `https` 且域名在白名单；拒绝 `http`、`file`、`data`、`javascript`；
   - 包解压拒绝 `..`、绝对路径、符号链接、超出文件数/单文件/总大小限制的归档；先校验 `package_hash` 再解压；
   - 深链触发支付、删除、授权、发布等敏感动作时必须二次确认，不能仅凭 URL 执行；
   - App 缓存 hash 不匹配按 D14 拒绝运行；主机 evaluator 保持 D10 的长度/AST/步数上限。
9. **发布节奏**：Phase 2.5 只做手动发布 + 手动更新；自动更新、灰度、回滚目标在 `app_installs.auto_update` / `previous_version` 上预留，不承诺自动灰度。
10. **多用户主机**：本期按单用户主机设计；若未来支持多用户，`app_installs`、`app_grants`、`app_pending_ops`、`app_lease_*` 都要加 `user_id`，不能靠设备隔离假装多用户。

### 后果

- 发布链路的 hash、attestation、TOFU、所有权、配额、卸载、AI 维护都有可执行规则。
- 公开分发与链接分发共用一套校验顺序，只在“发布者绑定”一步分叉。
- AI 维护被限制在草稿和用户确认门内，不能借“自动修复”直接发布或读取其他应用数据。

---

## D20：主机常开、系统应用命名与 channel 审核

**状态：Accepted**
**影响：D1、D3、D5、D8、D13、D14、D17；RFC §3、§7.1、§11.2、§11.3、§13、§15；Spec §1.2、§7.2、§7.5、§10.2、§15；`app.schema.json`；channel**

> 修订（Phase 5.3，2026-11-30；修订本节第 2–3 条）：系统应用清单删去 `com.shepaw.slip`（详见 D8 修订）；玉简仍是原生工作台，通过受限能力 + `ui.openSlip` 供 MiniApp 集成，Phase 3 系统应用样板为 `com.shepaw.instruction`。主机常开与 channel 审核责任不变。

### 问题

三件事仍未拍板：Phase 0–3 是否接受“主机常开”；旧 surface 包装成系统应用后放在哪个 scope、用什么 id；公开到 `channel` 的版本由谁审核、谁负责下架。

### 决策

1. **主机常开是 Phase 0–3 的部署前提。** 应用注册、求值、持久化、Agent/Flow、发布与安装都以主机可达为前提。主机不可达时按 D12/D15 降级：设备能力走租约，主机能力只读缓存或排队，首次安装必须在线。手机独立运行应用不在本 RFC 范围，另立本地运行时项目。

2. **系统应用与普通应用同属 `app` scope kind，并使用相同的反向域名 id 格式。** 系统应用使用 Shepaw 保留的 `com.shepaw.*` 命名空间；当前清单：
   - ~~`com.shepaw.slip`：玉简~~（Phase 5.3 修订：删去，玉简保持原生工作台，见本节修订说明）；
   - `com.shepaw.flow`：Flow / 工作流；
   - `com.shepaw.file`：文件 / 储物袋；
   - `com.shepaw.instruction`：指令集。

   逻辑 scope 仍是 `app:<app_id>`（例如 `app:com.shepaw.flow`）；`app/<app_id>/` 是文档和目录展示写法，不引入第二个 scope 语法。`com.shepaw.*` 只能由 Shepaw 系统发布者创建/更新，安装来源记为 `source = builtin`；普通发布者不能占用该命名空间，系统应用也不能发布到 `channel`。

3. **系统应用走宿主内部能力。** 旧 surface 数据通过宿主内部 capability 映射访问（玉简 / Flow / 文件 / 指令），不复用普通应用的 `pouch.*` 白名单，也不把旧 scope 暴露给第三方应用。系统应用仍需遵守能力授权、资源仲裁和审计；官方身份可预授权低/中风险能力，高风险能力保留用户可见确认。

4. **公开列表由 Shepaw 开发团队审核。** 所有进入 `approved + active` 列表的版本由 Shepaw 开发团队人工审核；`unreviewed` 仍可凭链接安装但显著提示；举报、下架、blocklist 和值守由同一团队负责。审核至少覆盖：包完整性与签名、**`signature.json.files` 与 zip 条目一致性复核**、权限声明与用途及相对上一版本的 diff、常驻能力、内容合规、可下架性，以及 D21 补充的四项高危面：`prompts/system.md`（注入安装者模型）、`ai.endpoint`（`author` 模型的数据去向）、`network.allow`（外传域名）、`actions.migrate`（更新时由主机执行）。channel 只做可复算校验（`files`/zip 一致性、重算 `root`、manifest 引用、权限 diff、声明清单），不运行主机 validator；审核结论落成带 `packageHash` 的签名 `review_attestation`；`runtime: scripted` 包在 T2 落地前只能自己 / 群 / 链接分发，`app.submit` 返回 `E_RUNTIME_NOT_REVIEWABLE`（详见 D21 第 5 条）。

### 后果

- 主机常开不再是开放问题；离线体验按 D12/D15 实现，不再讨论 Phase 0–3 的手机独立运行时。
- 系统应用有固定 id、标准 manifest 和安装来源，Phase 3 不再为“放哪个 scope”返工；`builtin` 包的内部格式和旧数据迁移动作仍在 Phase 3 设计文档定。
- 公开分发有明确审核责任方；`unreviewed` 链接安装与 `community` / `official` 列表的边界不变。

---

## D21：工作区开发、channel 提交审核与更新提示

**状态：Accepted（v2，2026-11-24 修订）**
**影响：D3、D4、D5、D12、D13、D14、D16、D18、D19、D20；RFC §6.2、§6.3、§7.1、§7.3、§9.4、§10、§11、§13、§15；Spec §3.3、§6.5、§7.3、§9、§10；主机 `app_dev_bindings` / `app_submissions` / `app_installs`；channel `miniapp_versions`**

> 修订（D24 第 12 条）：工作区开发模式（第 1–3 条）移到新增的 Phase 1.5，与挂载视图、跨平台 watcher 一起交付；Phase 1 只做草稿模式。channel 侧表名与路径按 D24 第 6 条改用 `miniapp_` 前缀。

> 修订说明：v1 把 `pouch://workspaces/<dev_dir>/` 当成可解析存储路径、把 channel attestation 当成随提交上传的材料、并与 D5 并存两套状态词汇，三处都无法落地。v2 收敛为：真实路径绑定 + 包内只有发布者签名 + 两轴状态机 + 签名审核结论 + 可判定更新资格。以 `shepaw-cli` 为准：v3 URI 是 `pouch://<pouch_id>/<scope>/<path>`，`crates/pouch/src/v3/scope.rs` 的 scope 枚举没有 `workspaces`，`pouch://workspaces/<rel>/` 只是 `crates/hub/src/instances.rs` 对 agent 实例 cwd 的展示编码。

### 问题

Agent 直接在宿主工作目录开发应用时，草稿、预览、发布、审核、搜索和更新提示之间缺少一条明确链路：工作区是不是权威源、主机按什么路径监听、文件变化如何触发手机预览、本地发布与提交审核是不是同一步、attestation 由谁在何时签发、审核通过的版本如何进入搜索和升级提示。

### 决策

1. **两种作者模式，工作区模式以文件为权威；绑定的是真实路径，不是 pouch URI。**
   - `draft`：沿用 `app.create` / `app.write` / `app.patch`，草稿在 `app:<app_id>/drafts/`。
   - `workspace`：`app.dev.bind` 绑定 `instance_id` + `host_path` + `app_root`；`workspace_display_uri = pouch://workspaces/<rel>/` 只作展示别名，不写进任何 `pouch.read/write` 调用。主机从实例记录 / 挂载注册表解析出 `host_path`（绝对真实路径），监听 `host_path/app_root`。
   - **默认写入通道**：Agent 的 cwd 就是 `host_path`，用它自己的文件工具（Write / Edit）直接写真实目录，主机 watcher 监听 `host_path/app_root`；`pouch://workspaces/<rel>/` 只是给人和模型看的展示别名，不是写入目标。用 `pouch.write` 写工作区属于未来可选项（须先另立 v3 `workspace:<instance_id>` scope kind + 挂载记录），本期不假设它存在；不在作者主机上的远程 Agent 一律走 `draft` 模式。
   - 挂载视图「读写穿透、不进版本 / journal / 镜像、导出 / zip 显式跳过挂载点」的语义仅作**背景参考**（`docs/workspace_mount_decision.md` 描述的是 App 侧旧方案）；**主机侧必须按 `shepaw-cli` v3 重新裁定**挂载注册表字段、ACL、导出跳过规则与 `workspace` scope 的取舍，不能照搬旧实现。该方案当前未实现，列为 **Phase 1 前置**。发布冻结走专门的目录快照读取器，不复用 `pouch.backup` / export。
   - `app.dev.bind` 必须由用户确认解析后的绝对路径，并校验：挂载白名单、`app_root` 的 realpath 在 `host_path` 之内、无 `..` / 绝对路径 / 符号链接逃逸。一个绑定只对应一个应用；monorepo 用 `app_root` 指向子目录；绑定只在持有该挂载的作者主机生效，远程 Agent 一律走 `draft` 模式。
   - 绑定期间工作区文件是唯一源，主机只保留 `workspace_revision`、快照与发布包，不双写 `drafts/`。所有 `drafts/` 写入命令（`app.write` / `app.patch` / `app.draft.patch` / `app.create`）一律拒绝；`app.read` / `app.validate` / `app.test` / `app.render` / `app.preview` / `app.publish` 统一解析到最后一次有效工作区快照。`workspace_revision` 与 D18 的每页 `revision` 是两个量，不得复用。
   - `app.dev.unbind` 原子地把最后一次有效快照落回新的 `drafts/<draft_id>`；存在未冻结改动时拒绝并要求先 `app.publish` 或显式放弃。unbind 后失效预览会话并重置 `workspace_revision`。

2. **文件集与发布过滤：安装包 / 审核包分离，作者态唯一入口。**
   - **两个函数，输出不同**：`collectAppFiles(app_root, ignore)` 产出**安装包**文件集（由 manifest 驱动：`app.json` + `pages` / `actions` / `ai.systemPrompt` / `icon` 引用的路径 + 显式 `assets` glob），`collectReviewFiles(app_root, ignore)` = 安装包文件集 + `tests/` + 生成物（权限 diff、渲染截图、测试结果），只进审核包。黑名单只作二次保险，具体模式与 fixtures 落在版本化配置（建议 `docs/schemas/publish-ignore.json`）并进 CI。
   - 发布前**规范化 manifest**：`app.json` 的 `tests` 字段在签名前被移除（`tests` 是作者态字段，安装态允许缺失），因此安装包内不存在指向包外文件的引用；`app.test` 在作者态（草稿 / 工作区）执行，结果随 `review_bundle` 提交。
   - **`review_bundle` 由主机在 `app.publish` 时生成**，用发布者 Ed25519 key 签名并绑定 `package_hash`：可复算部分 = `signature.json.files`、相对上一版本的权限 diff、声明域名 / `ai.endpoint` / `actions.migrate` 汇总、申请的 `trust_tier`；作者提供部分 = 无头渲染截图、`app.test` 结果（**仅供参考，不作审核依据**）。`app.submit` 随包一起上传；channel 先验发布者签名与 `package_hash` 绑定，格式 / 绑定错误返回 `E_REVIEW_BUNDLE_INVALID`。**不新增 channel 侧校验服务**：channel 只做可复算校验（`files` 与 zip 条目逐项一致、重算 `root`、manifest 引用检查、权限 diff、声明清单），不运行 `shepaw-cli` 的 validator / 渲染器 / 测试执行器；审核结论由人工 + channel 侧独立复核，Phase 2.5 的 3–4 周与 3–4 人不变。
   - 默认排除：`.git/`、依赖目录（`node_modules/` 等）、构建产物、隐藏文件、`.env*`、`*.pem` / `*.key` / `*.p12` / `*.jks` / `*.keystore` / `key.properties` / `credentials*` / `secrets*` / `*.npmrc` / `.netrc` / `.git-credentials` / 服务账号 JSON、`.shepawignore` 自身及其列出的路径。`tests/` 只由 `collectReviewFiles()` 收进审核包，不进安装包（review_bundle 见第 5 条与 RFC §11.6）。
   - 每个候选文件做 realpath 前缀校验；拒绝符号链接、硬链接、`..`、绝对路径、Windows 盘符 / 反斜杠路径、设备文件；按 Spec §2 的文件数 / 单文件 / 总大小上限在哈希前校验。
   - `signature.json.files` 是包内文件的权威清单；监听、校验、预览、发布都消费 `collectAppFiles()` 的同一份结果。channel 侧**没有工作区**，只能做「`files` 与 zip 条目逐项一致 + manifest 引用全部在 `files` 内 + 重算 `root`」的复核，不一致即拒收；不写「重新执行 `collectAppFiles()`」。工作区内容不上传 channel。
   - 同步修正 `docs/schemas/app.schema.json` 的 `packagePath` 正则（拦 Windows 绝对路径）与 `network.allow` 正则（允许 `*.example.com`，与 D17 的 scope 匹配规则统一）。

3. **主机监听与预览：一致快照 + 隔离会话。**
   - 事件先做 150ms 静默窗口（窗口内无新事件才继续）+ 内容 hash 复核 + `snapshot_id` 屏障；对**整个 app 快照**跑跨文件校验（RFC §9.2），通过才推送。
   - 成功推 `draft_changed {source:"workspace", snapshot_id, changed_paths, workspace_revision}`；App 按 `snapshot_id` 取一致树，不允许把 N 代页面与 N+1 代动作混用。失败推 `diagnostics`，保留持久化的 `last_good_tree_ref`（`app_dev_bindings.last_good_tree_ref`，指向 pouch 中的渲染树，≤4MiB，SQLite 只存引用），主机重启后仍可用。
   - 监听器必须处理 rename / 原子替换、FSEvents 合并、inotify 丢事件与网络挂载：周期轮询 + 手动 `app.dev.sync` 兜底；跨平台实现（FSEvents / inotify / ReadDirectoryChangesW）与 `<1s` 延迟预算列入 Phase 1 验收。`shepaw-cli` 当前没有 watcher / debounce 依赖，这一项是新建模块，不是配置开关。
   - 预览使用独立 `preview` 会话 token（绑定 `app_id + host_id + device_id`、短 TTL、默认只允许 `storage.*` / `ui.*`），数据落在 scratch 空间 `app:<app_id>/drafts/preview/<session_id>/`，绝不写已安装应用的 `data/`（补 D14 第 6 条）。预览文件集 = 第 2 条的过滤结果；预览仅限本机 / 已配对设备；`app.dev.bind` 与预览会话创建都要用户确认。

4. **本地发布与提交审核分开（必要），attestation 由 channel 在审核时签发。**
   - 分离的理由：`app.publish` 是本地不可变冻结（跑测试、`root_hash` / `package_hash`、发布者 Ed25519 签名、写 `app:<app_id>/package/<version>/`），不改变公开可见性，也可直接用于自己 / 群 / 链接分发；`app.submit` 才是对外动作。审核阶段不得重签或改包，否则 `package_hash` 与「版本不可变」同时失效。
   - **包内只有发布者签名**。删去 `signature.json.attestation?`；Spec §10.2 的「发布时获得 channel attestation」检查移到 `app.submit` / 安装时的「取得并校验 review_attestation」。
   - `app.submit` 提交**已签名包 + 随包生成的签名 `review_bundle`**（可附 manifest 比对，必须与包内 `app.json` 逐字节一致，否则拒收）；不得提交任何声称由 channel 签名的材料。主机拒绝提交本机 `app_versions` 中不存在的 `package_hash`。channel 验 `review_bundle` 的发布者签名与 `package_hash` 绑定后才建立 `unreviewed` 版本记录。
   - channel 在**审核通过时**签发独立 `review_attestation`（channel 账号签名）：`{schemaVersion, appId, version, packageHash, rootHash, reviewStatus, trustTier, seq, reviewerId, issuedAt, expiresAt, signature}`，随 `GET /api/v1/miniapps/:id/versions` 与索引返回；公开分发缺 / 过期 / 验签失败拒绝安装（`E_REVIEW_ATTESTATION_INVALID`），升级检查则「视为无结论，不提示升级」。公开分发仍按 D3 / D19 用 `publisher_attestation`（`{schemaVersion,appId,publisherId,keyId,publicKey,issuedAt,expiresAt,signature}`）绑定 `publisher.id ↔ keyId`，两者不互相替代。
   - 提交按 `(app_id, version, package_hash)` 幂等 + `(app_id, version)` 唯一（first-wins，重复返回同一记录；不同 hash 撞同一版本号返回 409）。`rejected` 不能改已提交包，必须递增版本号重提。
   - 主机新增 `app_submissions(submission_id, app_id, version, package_hash, channel_version_id, review_status, submitted_at, last_sync_at, last_error)` 持久化提交与审核态，供 `submitted` / `review_status` 事件与断网重试用；去重复用 `crates/session/src/resume.rs` 的 `TurnLog::accept_once`。`app.submit` / `app.dev.bind` 加入 D15 超时表（300s / 15s）。
   - 一个 `app_id` 只有一个指定签发 key；多设备要么由同一作者主机代签，要么用旧 key 签名的 rotation 声明（D3 第 5 条）衔接，否则安装者 TOFU pin 会失配。
   - **admin 审核角色本轮定稿**（不再推迟）：

     | 角色 | 权限 |
     |---|---|
     | `submitter`（作者） | 提交版本、撤回自己的 `unreviewed` 版本、把 `approved` 标记 `deprecated`；不能改审核结论 |
     | `reviewer` | 领取 `in_review`、写 `review_notes`、提出 `approved` / `rejected` 建议；不能下架 |
     | `admin` | 终审 `approved` / `rejected`、设置 `trust_tier`（`official` 仅 Shepaw 系统发布者）、任意状态下架为 `blocked` 并写 blocklist、管理角色与举报队列 |

     并发审核用乐观锁：`app_versions` 带 `review_version`，admin 动作携带领取时的 `review_version`，不匹配返回 `E_REVIEW_CONFLICT`；状态变更同时写 `reviewer_id` / `reviewed_at` 与审计哈希链（`crates/audit`）。

5. **状态机：两正交轴 + 按版本的信任分级。**
   - `review_status`：`unreviewed | in_review | approved | rejected`；`lifecycle`：`active | deprecated | blocked`；`trust_tier`：`community | official`（**按版本存**）。D5 的 `unreviewed / community / official / blocked` 是「可见性 / 信任」混合写法，以本条为准；RFC §7.1 主机 `app_versions.status` 改用 `lifecycle`；D9 / D12 / 能力矩阵的信任分级映射到 `trust_tier`。
   - 合法转移及 actor：`submit` → `unreviewed`（作者）；admin 领取 → `in_review`；`in_review` → `approved` 或 `rejected`（admin，带 `reviewed_at` / `review_notes` / 乐观锁）；`in_review` 超时（默认 7 天）告警并退回 `unreviewed`；任意状态可被 admin 下架为 `blocked`（同时写 blocklist）；`approved` 可由作者 `deprecated`（从列表移除，已装用户可继续用，不再作为升级目标）。`approved` 不能直接改成 `rejected`，必须走 `blocked` + blocklist。
   - 可见性：`approved + active` 才进列表 / 关键词搜索；`unreviewed` 仅可凭链接安装且安装页显著提示，`in_review` 暂停链接安装（`E_REVIEW_IN_PROGRESS`）；`rejected` / `blocked` 拒绝安装和启动，并**同时强制停用已安装该版本的用户**（清空 `update_available_version`、置 `app_installs.status = disabled`、撤销该版本租约）；blocklist 解除后不自动恢复，需用户确认 + 完整安装链重验 + 重签租约才置回 `active`。
   - channel `miniapp_versions` 字段：`review_status`、`lifecycle`、`trust_tier`、`package_hash`、`root_hash`、`seq`（单调）、`review_version`（审核乐观锁）、`reviewed_at`、`review_notes`、`reviewer_id`、`blocked_at`。`GET /api/v1/miniapps?q=&category=&cursor=` 只返回 `approved + active`；`POST /api/v1/miniapps` 只做 app_id 注册 / 所有权绑定，`POST /api/v1/miniapps/:id/versions` 只做版本提交（D5 第 2 条按此收敛）。
   - 审核输入（channel 收到的材料）：发布包 + 主机生成并签名的 `review_bundle`（`signature.json.files`、文件清单一致性复核结果、相对上一版本的权限 diff、无头渲染截图、`app.test` 结果、声明域名 / `ai.endpoint` / `actions.migrate` 汇总、申请 `trust_tier`）。channel **只做可复算校验**：验 `review_bundle` 签名与 `package_hash` 绑定、`files` 与 zip 条目一致、重算 `root`、manifest 引用检查、权限 diff 与声明清单；截图 / 测试结果标「作者提供、仅供参考」。不运行主机 validator / 渲染器 / 测试执行器，不新增共享校验服务。D20 第 4 条的审核清单补上 `prompts/system.md`（注入安装者模型）、`ai.endpoint`（`author` 模型数据去向）、`network.allow`（外传域名）、`actions.migrate`（更新时执行）。
   - **`runtime: scripted` 分发边界**：T2 QuickJS 落地前，`app.publish` 允许 `scripted` 包但**只能自己 / 群 / 链接分发**；`app.submit` 一律拒绝并返回 `E_RUNTIME_NOT_REVIEWABLE`；安装者主机遇到非内置的 `runtime: scripted` 包返回 `E_RUNTIME_UNSUPPORTED`。Phase 2.5 公开列表只收 `runtime: declarative`（D8、D20、D21）。

6. **更新资格是一条可判定规则，不是 `review_status = approved` 一个条件。**
   - 主机在应用打开、应用列表刷新和每 6 小时调用 `POST /api/v1/miniapps/updates`（批量、带签名的更新查询端点，格式见 RFC §11.6，避免逐应用泄露已装清单）；候选版本必须**同时**满足：
     1. `review_status = approved` 且 `lifecycle = active`，并有未过期、用内置 `channel_key_pins` 公钥可验签的 `review_attestation`（绑定 `packageHash` / `seq` / `trustTier`）；
     2. `seq` 大于 `app_installs.installed_seq`、`version` 严格大于 `installed_version`（SemVer；禁止把低版本当升级，回滚只能走显式 `app.rollback`）；
     3. `minHostVersion` / `minClientVersion` / `runtime` / `schemaVersion` / `dataVersion` 兼容；
     4. 不命中 blocklist；
     5. publisher / id 与已装版本 pin 一致：公开分发校验 `app_owner_pins` + `publisher_attestation`，链接 / 群分发校验 D3 / D19 的 TOFU `(app_id, publisher_id, key_id)` pin；**pin 不一致时不作为升级，降级成「新应用安装」流程**。
   - 链接安装的 `unreviewed` 应用**也接受**满足上述条件的 `approved` 升级提示（否则永远收不到安全修复）；`unreviewed` / `in_review` 版本本身永不触发提示。
   - `app_installs.update_available_version` 同时记录证据（`update_package_hash`、`update_seq`、`update_attestation`、`checked_at`）；用户确认绑定 `(appId, version, packageHash, reviewAttestation)`，应用前重新校验 review status / blocklist / hash；channel 不可达时按 `checked_at` TTL 标记陈旧并停止提示，不静默清空。
   - 更新执行 = RFC §11.3 完整安装链（逐文件 hash → 重算 `root` → 验签 → publisher 绑定 → blocklist → `minHostVersion` / `minClientVersion` → `package_hash` / 解压边界 → 权限差异 → 用户确认），不是「下载验签」四字；再加 `dataVersion` 迁移与切换。`update_check` op 定义为 App 触发的「立即重查」，主机定时检查仍为主并推 `update_available` 事件。
   - Phase 2.5 只做手动应用；允许后台预下载，不自动切换。可复用 `crates/cli/src/update.rs` 的签名发布清单（`checksum` / `package_signature` / `seq` / `yanked` / `min_supported_version`）、`verify_download`、`UpdateLock` 与 `.prev` 事务切换。

7. **迁移、回滚与租约随版本切换一起走。**
   - `dataVersion` 增大：先做 `data/` 快照（落 `app:<app_id>/snapshots/<snapshot_id>/`）→ 在新快照上执行幂等 `actions.migrate`（只许 `storage.*` + 受限 `ui.*`，禁 `net` / `agent` / `flow` / `pouch.write`，有超时与重试上限，契约补进 Spec §6.5）→ 原子切换 `active_snapshot_id` + `data_version`；失败丢弃新快照、保留旧版本启动。pouch 是 CAS 对象库，「事务」定义为快照 + 指针原子切换，不是 SQLite 事务；执行时机统一为**切换前**，不再写「首次启动新版本时」。`dataVersion` 下降只能由回滚触发。
   - `app_installs` 增 `previous_package_hash`、`previous_data_version`、`active_snapshot_id`、`previous_snapshot_id`；`previous_version` 单独不足以恢复数据。回滚按目标版本 `dataVersion` 选匹配快照，无快照则拒绝；回滚前重验目标包 hash / 签名 / blocklist，禁止回滚到 `blocked` / `rejected` 版本。
   - 每次版本切换（含回滚）按 D16 撤销旧租约并签发新租约（租约绑 `appVersion`），把「切版本 + 换租约 + 切快照 + **失效该应用的 operator session 并写 `operator.closed` 审计**」写成不可拆分状态机，避免被停用版本的租约继续有效最多 7 天，也避免 Agent 在旧 `package_hash` 的 session 上继续操作（D23）。

8. **发布必须经主机侧用户确认门。**
   - Agent 可以准备包和提交材料，但 `app.publish` / `app.submit` / `app.dev.bind` 必须由**主机侧**确认门授权（复用 RFC §6.2 已列的 `crates/gate`，或 `crates/bus/src/approval.rs`），不能只在 App UI 弹窗——She 通过 `crates/command/catalog.json` / `crates/she/src/registry.rs` 直接调主机命令，UI 门可被绕过。
   - 确认门签发一次性、短 TTL 的 approval token，绑定 `(app_id, version, root_hash, package_hash, publisher/keyId, permissions_digest, channel_endpoint, host_path)`，界面明确展示版本、权限差异、发布者、内容摘要与提交目标；主机 handler 无 token 直接拒绝，防止确认后替换工作区文件（TOCTOU）。
   - 私钥只在作者 OS keychain，工作区不存放私钥，发布包也不包含私钥；`app.publish` 命令与 App 帧 `op: publish` 共用同一 host handler，不实现两套。

9. **数据落点。**
   - `app_dev_bindings(app_id, instance_id, host_path, workspace_display_uri, app_root, ignore_json, snapshot_id, workspace_revision, last_good_tree_ref, bound_at, updated_at)`；绑定是作者本机态，不进包、不同步给安装者。
   - `app_installs` 增 `installed_seq`、`update_available_version`、`update_package_hash`、`update_seq`、`update_attestation`、`checked_at`、`previous_package_hash`、`previous_data_version`、`active_snapshot_id`、`previous_snapshot_id`。`installed_seq` 是更新资格规则里 `seq` 单调的比较基准。
   - **审核态唯一权威**：`app_submissions` 记录提交 / 断网重试状态，`app_versions` 的 `review_status` / `lifecycle` / `trust_tier` / `seq` 只是 channel 的只读缓存（带 `last_synced_at`，超过 TTL 重新拉取）；仅本地发布、从未提交的版本取 `lifecycle = 'local'`、`review_status = NULL`。不得在两处各自写入互相冲突的审核结论。
   - 主机新增 `app_submissions`；channel `miniapp_versions` 增第 5 条所列字段。

### 后果

- Agent 可以像普通编码一样在宿主目录开发，手机仍能秒级预览；工作区和 pouch 草稿不会互相覆盖，绑定 / 解绑语义闭合。
- 包内签名与 channel 审核结论分离：`app.publish` 纯本地、不可变，`app.submit` 传「已签名包 + 主机生成并签名的 `review_bundle`」，审核通过才签发带 `packageHash` 的签名结论。
- 公开版本有「本地发布 / 提交审核 / 列表可见」三段状态；状态词汇与 D5、信任分级与 D9 / D12、主机 `app_versions` 全部统一。
- 升级提示由主机签名证据驱动，未审核版本不会被自动更新，链接安装的应用也能收到同 pin 的 approved 修复；版本切换连带租约与数据快照，不留失效租约。
- 更新提示是主机 UI 行为，不依赖应用自己实现；应用只声明版本和迁移动作。

---

## D22：Phase 2.5 先做应用中心，完整市场后置

**状态：Accepted**
**影响：D5、D9、D19、D20、D21；RFC §11.2、§11.7、§13、§14、§15；channel；App 应用中心**

### 问题

公开分发需要一个发现入口，但“应用中心”和“应用市场”不是一回事：前者是官方 curated 目录 + 搜索 + 安装/更新；后者还包含开放自助上架、排名、评论、推荐、付费和广告。Phase 2.5 如果直接做完整市场，供给质量、审核能力和安全治理都撑不住。

### 决策

1. **Phase 2.5 只做“Shepaw 应用中心”，不做完整市场。** 范围锁定为：分类、关键词搜索、应用详情、安装/更新、举报/下架。不做排名、评论、推荐、付费、广告。
2. **供给先收紧。** 首批采用邀请制/白名单发布者；发布者必须完成身份验证和 app_id 所有权绑定：身份验证指 channel 在 `POST /api/v1/miniapps` 注册时核验发布者账号，并把结果写入 `publisher_attestation`（`publisher.id ↔ keyId`）；未通过则不签发 attestation、不建立 `app_owner_pins` 所有权记录，公开安装按 D21 缺 attestation 直接拒绝（`E_REVIEW_ATTESTATION_INVALID`），不回退 TOFU。**只有 `unreviewed + active` 版本**不进入中心、可凭链接安装；`in_review` 按 D21 暂停链接安装（`E_REVIEW_IN_PROGRESS`），不算「可凭链接安装的未审核版本」。
3. **中心内分两个分区：**
   - **官方精选**：`trust_tier = official`，只给 Shepaw 系统发布者；
   - **社区应用**：`approved` 的 `community` 版本，过安全审核，但不代表官方质量背书。
4. **审核与运营绑定。** 应用中心上线的前提是有人负责审核队列、举报、下架、blocklist 和值守；没有运营能力就只保留链接分发，不开放公开列表。
5. **名称和预期。** 产品文案统一叫“应用中心”，不叫“市场”；不展示销量、评分、排行榜，避免用户把它理解成交易市场。
6. **完整市场后置到 Phase 4。** 开放条件：提交量持续超过审核消化能力、搜索无结果率明显上升、开发者主动要求上架/分成/主页、安装更新回滚链路稳定且滥用可控、平台能承担内容合规与支付对账。
7. **应用中心本身优先复用平台能力。** 作为 App 内入口或系统应用实现，复用同一套 manifest、页面渲染和能力网关；是否包装成 `com.shepaw.store` 系统应用在 Phase 2.5 设计文档定。

### 后果

- Phase 2.5 的产品边界被写死：有目录、搜索、审核、安装、更新，没有市场化的排名/评论/付费/广告。
- “官方精选”和“社区应用”分开，避免把“审过安全”误读成“官方推荐”。
- 应用中心成为公开分发的唯一列表入口；链接分发仍然保留，但不再是主要发现路径。
- 完整市场的讨论推迟到 Phase 4，不阻塞当前发布链路。

## D23：Agent 对全部已安装应用具备人类等价操作能力

**状态：Accepted**
**影响：D1、D2、D4、D9、D10、D14、D17、D19、D21、D22；RFC §6.3、§8.2、§9.5、§10、§13、§14、§15；App operator；host operator service；page/action schema**

> 修订（D24 第 10–12 条）：operator 默认跑在主机无头会话，不依赖手机前台；确认按后果分级；多应用编排（第 3 条）移到 Phase 3，Phase 2 先做 6 种动作。
**协议基线：`docs/ai_app_operator_protocol_v0.md`；观察/动作/结果/确认 schema 在 `docs/schemas/operator-*.schema.json`**

### 问题

如果 Agent 只能操作自己生成的页面，它只是一个“开发预览工具”，不是用户的应用操作代理。用户要求：Agent 不只要操作自己生成的应用，还要能操作用户安装的、由其他 Agent 生成的应用；人能完成的软件操作，Agent 都要能完成。

这不能靠每个应用作者单独对接 Agent 来实现，否则覆盖率取决于作者意愿，且行为不一致。平台必须提供作者无关的统一操作层。

### 决策

1. **作者无关，按构造可操作。** 所有 T1 声明式应用共用同一套 page/action 语义，平台据此向 Agent 暴露统一操作接口，不需要应用作者写 Agent 适配器。任何已安装 T1 应用，在用户授权后都可被任何 Agent 操作。应用不能对操作层隐藏交互节点；只能声明敏感字段、需确认动作和可撤销动作，由平台统一执行。
2. **语义操作优先，不做像素点击。** 人的点击映射为 `invoke(node_id/action_id)`，填表映射为 `setValue/fill`，跳转映射为 `navigate`，滚动、选择、返回同理。节点和动作必须有稳定 id、角色、标签、字段类型与约束；缺失时平台从可见文案派生，校验器对交互节点要求最低语义。坐标点击只作为非声明式界面的最后兜底。
3. **按应用建立操作会话，不做跨应用常驻权限。** 宿主为每个应用创建独立 operator session；`app.agent.observe` 返回脱敏后的页面树、字段、动作、状态与 revision，`app.agent.act` 执行动作并返回新观察或诊断。多应用任务由编排层串行/并行开启多个会话，应用切换对用户可见；跨应用传数据必须走显式 share/export intent 并经用户确认，禁止 Agent 把 A 应用数据静默写入 B 应用。宿主对观察值和输入标记来源，跨 session 填入需确认，不能靠复制粘贴绕过。
4. **新增 `agent.operate` 用户授权，独立于应用 manifest 能力。** 这是高风险、按 `(app_id, agent_id)` 授予的权限，应用不能自我授予，Agent 也不能用自己的 grant 放大用户权限。Agent 在某个应用内只能使用该应用 manifest 已声明、且用户已授予的能力。撤销立即生效。
5. **人类等价的操作范围要写清楚。** Agent 能完成应用内的全部软件操作：浏览、点击、填写、选择、滚动、提交、取消、返回、打开、分享。以下仍由人完成或确认：物理世界动作（对准相机、生物识别、NFC/刷卡）、操作系统权限弹窗、以及支付/删除/发送/授权等敏感或不可逆动作的最终确认。Agent 可以准备到“待确认”，不能替用户点最终确认；“完成”包含用户确认这一步。
6. **敏感数据默认不可读。** 密码、支付凭证、证件号、验证码等字段不进入 Agent 观察结果；Agent 只能提示用户填写或触发平台确认。确认 UI 是平台 chrome，不是应用内容；确认令牌绑定应用、版本、页面、revision 和输入摘要，防止调包。
7. **应用内容一律视为不可信。** 页面文案、数据、错误信息都可能包含提示注入；Agent 不得把应用内容当指令执行，操作工具只能作用于当前应用会话，不提供 shell、任意网络或跨应用读取。上线前必须有恶意应用注入测试集。
8. **全程审计、可暂停、可接管。** 每次操作记录 actor、应用、页面、动作、输入摘要、前后状态摘要、确认令牌和结果；用户可查看 Agent 操作轨迹，可随时暂停或接管。revision 不一致返回 `E_REVISION_STALE`，由 Agent 重新观察；可逆动作由应用用 `reversible` 声明，统一 undo 动作的语义待 operator 协议 §15 定，v0 先用于确认 UI 和审计。
9. **非声明式界面分级兜底。** T2/T3、WebView、canvas 等没有结构化语义的界面，先走无障碍树，仍不可用才用截图 + 坐标，且作为独立能力与独立阶段开放。iOS 上不能自动化 Shepaw 外壳之外的任意第三方原生应用；这条边界不在本期承诺内。
10. **测试按“非本 Agent 生成的应用”验收。** 操作层的一致性测试必须覆盖其他作者的应用、系统应用和对抗性应用；验收指标是任务完成率、注入抵抗率和误操作率，不是单应用 demo。
11. **游戏不是特例。** 游戏和其他应用一样，人能操作的 Agent 都能操作，平台不区分应用类别，也不区分操作者。平台不介入成绩、排行榜或“代打”判定；应用读不到操作者是人还是 Agent（第 8 条），这类规则由游戏作者自己决定。唯一的差别在运行时：T1 回合制游戏走语义操作；T2 实时游戏（`runtime: scripted` + `canvas`）在 Phase 4 前不在 T1 operator 内，限制来自运行时和链路：canvas 没有页面树可观察，没有逐帧的输入通道，手机与主机的往返延迟也没有为逐帧操作设计。平台协议不预设 Agent 的反应速度；补齐方式是 T2 实时操作通道（画面帧观察、虚拟输入层、流式会话、就近部署），随 T2 运行时在 Phase 4 落地，见协议 §15 第 8 项。

### 边界

“人能操作的，Agent 都能完成”限定在 **Shepaw 迷你应用界面内**。Agent 不能绕过 OS 权限、用户确认、生物识别、物理动作和平台安全策略，也不能在 iOS 上操作 Shepaw 之外的任意 App。敏感动作的最终确认权始终在用户手里。

### 后果

- 所有 T1 应用天然可被任意已授权 Agent 操作，覆盖率不再取决于应用作者是否做 Agent 集成。
- 应用的定义从“人能点的界面”变成“人机共用的可操作对象”：页面是给人的投影，语义层是给 Agent 的 API；作者必须声明动作、字段约束、敏感性和可逆性。
- 操作能力成为平台能力，不是单个应用的功能；应用只提供语义、敏感标记和可撤销声明。
- 按应用授权、敏感确认、审计和注入防护是硬边界，不能为了“像人一样”而取消。
- 跨应用任务需要编排层、可见的应用切换和显式数据交接，复杂度和责任边界都上升。
- 非声明式界面的兜底可靠性和安全性明显更低，必须分阶段开放，不能与 T1 语义操作混为一谈。
- 需要新增页面语义校验、operator 协议、授权模型、审计存储和跨作者验收套件。
- **实现基线（以 `shepaw-cli` 为准）**：主机当前没有 `app.*` 命令（`crates/command/catalog.json`）、没有 `app` 帧族（`crates/protocol/src/frames.rs` 的 `InboundFrame` 无 `App` 变体）、没有 `crates/api/src/app/` 模块、没有页面级 `revision`（`crates/api/src/session_runtime.rs` 的 `revision` 是 turn 队列代际，不可复用）、没有可复用的运行时脱敏服务（`crates/cli/src/diag.rs` 的 `redact_value` 是 `pub(crate)` 的诊断导出工具）。这些与确认持久化（`ApprovalBook` 纯内存 / `ApprovalBus` 缺 digest）、结果缓存（`TurnLog::accept_once` 只判重不缓存结果）、可见性证据（主机无 App 前台状态机）共同构成 D23 的新建工作量，见 `docs/ai_app_operator_protocol_v0.md` §16.1 与 RFC §14。
- 观察结果由主机从已验签静态包编译语义骨架、合并 App 上报的运行时投影后生成；静态字段不得被 App 覆盖。确认状态只由主机写入；`agent_id = Principal.id`、`device_id = Principal.via_device`；平台按 capability / 字段名强制 confirm / risk / sensitive，作者声明只能加严。

---

## D24：开工前收口——Phase 0 契约包、范围收敛与排期重估

**状态：Accepted（2026-11-26）**
**影响：D2、D3、D5、D12、D13、D14、D15、D16、D21、D23；RFC §4、§6.3、§9.5、§13、§14、§15；Spec §1、§3、§6、§9；operator 协议 §1、§3、§4、§9、§13；能力矩阵；`app.schema.json`；示例**

### 背景

2026-11-26 的开工评审（文档一致性 + 代码现状核对）结论是：Phase 0 可以按限定切片开工，但 Phase 0–2.5 不能按原排期整体承诺。主要问题有三类：Phase 0 的载体、令牌和动作执行位置没闭合；主机实际需要一套无头页面运行时却没计入；范围和排期偏乐观。本决策一次性收口，后文与其他文档冲突时以本条为准。

### 决策

#### A. Phase 0 契约包（开工第 1 周补齐，阻塞编码）

1. **Phase 0 的载体是草稿预览会话，不是「聊天内嵌页面」。** 惜宝在聊天里给出应用卡片，用户点开后进入 `preview` 会话（D14 第 6 条）全屏渲染草稿。聊天消息里不内嵌可交互页面树，也不持久化会话令牌；卡片只保存 `app_id` / `draft_id` / `page` / `name`，点开时由当前设备通过已认证连接发 `preview_open` 动态申请绑定本设备的令牌。
2. **令牌矩阵。** 每个 `app` 帧带且只带一种会话令牌，主机按下表授权：

   | 会话 | 令牌 | 签发时机 | 可用能力 | 引入阶段 |
   |---|---|---|---|---|
   | 草稿预览 | `preview_session_token`，绑定 `app_id + draft_id + draft_revision + device_id` | 当前设备点开卡片时用无令牌 `preview_open` 申请 | `storage.*`（重映射到 `preview/<session_id>/`，见 Spec §7.5）、`ui.*`、`clipboard.*`、`events.emit` | Phase 0 |
   | 本机自装 | `install_session_token`，`source = self` | 自装完成、打开应用 | manifest 声明且用户已授予的全部能力 | Phase 1 |
   | 正式安装 | `install_session_token`，`source = link / group / channel` | 安装完成、打开应用 | 同上 | Phase 2 |
   | Agent 操作 | `operator_session_id`（不是 capability token，见协议 §3.2） | 首次 observe | 继承对应安装的授权 | Phase 2 |

   `install`、`publish`、`submit` 等管理 op 走 App 与主机已认证连接的 Principal + approval token，不使用应用会话令牌。

3. **动作执行位置。** D2 第 3 条修订为：动作的 `steps` 一律在主机执行；`ui.*` / `clipboard.*` / `device.*` 由主机产出为 `effects`，App 执行后把结果回报主机审计。Phase 0–1 中 `ui.*` 只能出现在动作末尾，作为不返回值的 effect（`toast`、`navigate`、`back`、`copy`）。需要回值的 effect（`ui.modal` 的 `{confirmed}`、`clipboard.read`、设备能力）要求主机挂起动作、等 App 回结果再继续，这套挂起/恢复协议（`request_id`、超时、断线恢复、幂等）在 Phase 2 开工前定；在此之前，校验器拒绝把它们写在 `steps` 中间。
4. **主机无头页面运行时是核心，App 是镜像。** `app.test`、`app.render`、operator 都需要主机自己跑页面：`setData`、`statePatch` 合并、导航栈、`local` 求值、列表展开、revision。这套运行时以 Rust 实现为准（从 `crates/flow/src/expr.rs` 抽出独立 crate 扩展），App 侧 Dart 实现是镜像。一致性测试从「表达式」扩展到「运行时语义」：同一组输入事件序列在两端产生相同的 state、渲染树和 revision。
5. **一致性语料是 Phase 0 退出条件。** `binding-conformance.json` 在 Phase 0 结束前至少 80 例，覆盖全部白名单函数、空值与类型边界、字符串插值里数字/布尔/null 转字符串的规则；另起 `runtime-conformance.json` 覆盖第 4 条的事件序列。两端 CI 必须 100% 通过。Spec §1「Phase 1 前补齐」改为 Phase 0。
6. **命名冲突。**
   - 主机 v2 `crates/pouch/src/space.rs` 里主机专用的 `app` space 改名为 `hub`，随 D13 的 scope 迁移一起 rehome（旧路径只读兼容一个版本）；`app:<app_id>` scope 保持不变。
   - App 侧 `lib/storage/pouch_scope.dart` 的 `PouchScopeKind` 同步加 `app`。
   - channel 已有的 `app_versions` 表存的是 Shepaw 自身安装包，不动；mini app 相关新表统一用 `miniapp_` 前缀：`miniapps`、`miniapp_versions`、`miniapp_blocklist`、`miniapp_reports`、`miniapp_ownership`。HTTP 路径同样改为 `/api/v1/miniapps*`，避免与 `/admin/api/app-versions` 混淆。主机侧表名（`apps`、`app_versions`、`app_installs` …）在主机库内不冲突，保持不变。
7. **安装校验顺序统一。** 先校验整包再解压：`package_hash` → 解压边界（路径穿越、条目数、总大小）→ 逐文件 hash → 重算 `root` → 验签 → 按来源校验 attestation / TOFU → 撤销 / blocklist → `minHostVersion` / `minClientVersion` → 权限。D3 第 8 条、Spec §3 与 §9 按此改写。
8. **调用延迟预算。** 一次 `invoke` 往返（App 发出到收到 `app_result`）的 p95：局域网 < 300 ms，经中继 < 800 ms。Phase 0 第 1 周用 echo spike 实测，超标则先解决链路再写业务。

#### B. 进入后续阶段前已拍板的事项

9. **Phase 1 增加本机自装（`source = self`）。** 作者可以把当前草稿冻结成一个本机版本并安装到自己的主机：走正常的 `app_installs`、`app_grants`、审计和授权 UI，因此 AI、通知等能力都能用。约束：
   - 只能装在作者自己的主机，不能分享、不进 channel；包用作者本机密钥签名，未配置密钥时用开发者临时 key，`trust_tier = self`；
   - 常驻能力（`media.session`、`notification.push`、`background.sync`）对 `self` 来源不需要审核（作者就是用户本人），由用户在授权 UI 里显式开启；
   - 草稿继续编辑不影响已装版本；再次自装即升级，走同一套 `dataVersion` 迁移。
   D14 第 6 条的「预览只放行 storage / ui」继续有效，预览和自装是两条路径。
10. **Agent 操作默认跑在主机无头会话，不依赖手机前台。** operator session 在主机的无头页面运行时里执行（第 4 条），手机锁屏、用户不在、App 没打开时都能操作。「静默操控」的防线从「App 必须在前台可见」改为：
    - 会话期间在用户所有在线设备上显示常驻的「Agent 正在操作 <应用>」状态，App 打开同一应用时实时镜像该会话，用户可随时暂停或接管；
    - 全程审计不变；
    - 需要人参与的环节（平台确认、敏感输入、OS/设备能力）推送到用户设备，动作返回 `pending` / `confirmation_required`，没有可达设备就一直等待到过期，不降级执行。
    协议里的可见性心跳和 `E_APP_NOT_VISIBLE` / `E_APP_NOT_RUNNING` 不再作为 T1 act 的前置条件，保留给 Phase 4 需要真实界面的 `agent.operate.ui`。
11. **确认按实际后果分级，不按调用名一刀切。**
    - **每次确认（critical）**：付款、不可逆删除、以用户名义向他人发送内容（消息、邮件、发帖）、授权或关键设置变更、跨应用数据交接。
    - **任务内可放行（high）**：写非自有 pouch scope、`net.request` 访问 manifest 声明之外首次出现的端点、`agent.chat` / `ai` 调用把应用数据发往作者自带模型（`ai.model: author`）、`flow.start` / `instructions.run`。用户可在一次任务里选择「本次任务内不再询问」，放行记录绑定 operator session，会话结束即失效。
    - **不确认（low / medium）**：应用自有数据的读写、使用用户自己的模型的 `agent.chat`、manifest 已声明域名内的 `net.request`、导航和填值。
    - 字段名启发式（`password|code|phone|email` …）只用于**敏感输入脱敏**，不再触发动作确认。
    作者仍只能加严、不能放宽。
12. **范围收敛。**
    - 离线租约（D12、D16）和离线写队列（D15 的 `offline: queue`）后移到 Phase 2.5 之后；之前离线只读：已缓存页面可看，写操作直接返回 `E_OFFLINE`。schema 保留字段。
    - 工作区开发模式（D21 第 1–3 条）从 Phase 1 移到新增的 **Phase 1.5**，与挂载视图、跨平台 watcher 一起交付；Phase 1 只做草稿模式。
    - 多应用编排（D23 第 3 条、协议 §8.1、`open`、跨应用 `share`/`export`）从 Phase 2.5 移到 Phase 3；Phase 2.5 只保证单应用 Agent 操作。
    - 后台媒体播放（`media.session` 后台部分）从 Wave 1 移到 Phase 2.5 之后；Phase 2 只做前台播放。
    - operator 在 Phase 2 先做 6 种动作：`observe`（命令）、`invoke`、`setValue`/`fill`、`navigate`、`back`、`resume`（确认后恢复）；其余（`select`、`longPress`、`scroll`、`refresh`、`dismiss`、`open`、`share`、`export`）在 Phase 2.5 / Phase 3 补齐。观察结果的结构一次定全，不随动作分批变化。
    - 发布者密钥轮换（D3 第 5 条）、app id 转让（D3 第 9 条）、channel 密钥轮换：数据字段和表结构保留，流程后移到 Phase 3；首批是白名单发布者，人工处理。
13. **Phase 2.5 公开开放的数据门槛。** 开放陌生用户凭链接安装和应用中心公开列表之前，必须先看两项数据：有常开主机的活跃用户占比、主机日均在线时长。阈值在 Phase 2.5 开工前按实际数据拍板；不达标时 Phase 2.5 照常交付，但只对邀请用户开放。

#### C. 文档一致性修正（随本决策一并改）

14. 更新只做手动：Spec §9 里「低风险可自动更新」删除，与 D19、D21 一致。
15. `app_result` 只是「对某个请求的响应」，方向跟随请求：App 发起的 op（`invoke`、`render` …）由主机回 `app_result`；主机发起的 op（Phase 4 的 `agent_observe` 等）由 App 回 `app_result`。
16. `call` 与权限：`steps[].call` 只有映射到 capability 的才必须在 `permissions` 中声明；`ui.*`、`events.emit`、`state.*` 不需要声明。
17. `confirm: true` 的动作不能声明 `offline: queue`（离线队列后移后此字段暂不生效，校验器仍拒绝这种组合）。
18. `app.json` 新增可选 `assets: string[]`（包内 glob），工作区发布只收 `app.json` 引用到的文件和 `assets` 命中的文件。
19. 能力矩阵中标为「已有」的 camera / location / file 改为「底层已有、缺调用契约」，在补齐 D11 契约前不可调用；`device.health` 统一为 `critical`。
20. **revision 由 App 的 page instance 推进（Q5 收口 = A）。** 本地 `setData` / `setValue` / `fill` 与成功应用的主机 patch 都按同一规则提交：每个实际改变页面内容的事件推进一次，初始化、无变化、错误和幂等重放不推进；不同页面实例各自从 0 计数。主机不维护与 App 冲突的 `page_revision` 计数器，只校验请求形状并回传 `baseRevision` 供客户端丢弃迟到 patch。由此：
    - `observe` 的幂等约束仍落在 `observation_id` 上——同一 `observation_id` 内容一致；Agent 以 `(observation_id, revision)` 共同判断新鲜度；
    - 待确认令牌与分页游标绑定的 `revision` 不会因填值失效，输入是否被改动由 `input_digest` 校验；
    - `app.render` / `app.test` 与两端运行时 CI 都以 `runtime-conformance.json` 的 page-instance 事件计数为准。

### 排期重估

| 阶段 | 内容变化 | 时间 |
|---|---|---|
| Phase 0 | +主机无头运行时核心、运行时一致性语料、命名迁移、延迟 spike | 6–8 周 |
| Phase 1 | −工作区模式，+本机自装 | 6–8 周 |
| Phase 1.5 | 工作区模式 + 挂载视图 + 跨平台 watcher | 3–4 周 |
| Phase 2 | −离线租约/队列、−后台媒体，operator 收窄到 6 种动作 | 8–10 周 |
| Phase 2.5 | −多应用编排，+channel Ed25519 签名能力、`miniapp_*` 表与审核工具 | 5–7 周 |
| **到公开 beta** | | **28–37 周（约 7–9 个月）** |

Phase 1.5 可与 Phase 2 前半段并行，乐观情况下能省 3 周。原先「4.5–6 个月到公开 beta」作废。

### 后果

- Phase 0 第 1 周不写业务代码，先交付契约包（第 1–8 条）和延迟 spike。
- 主机多出一个独立的页面运行时 crate，成为 `app.test` / `app.render` / operator 的共同底座，也是两端一致性的基准实现。
- Agent 操作不再要求用户把手机拿在手上，更接近「人能做的 Agent 都能做」；代价是必须做好多设备的常驻状态提示、镜像和接管。
- 确认次数明显减少，但「任务内放行」引入了新的状态（绑定 session 的放行记录），需要审计。
- 公开 beta 时间从约 5 个月推迟到约 7–9 个月；被后移的离线、工作区、多应用编排、后台媒体都保留了数据结构，不需要返工。

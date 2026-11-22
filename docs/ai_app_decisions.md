# AI 应用平台决策记录

> 日期：2026-11-22
> 状态：D1–D9 已接受（Accepted）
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
| apps / drafts / versions | 主机 SQLite | 唯一权威 |
| grants（授权） | 主机 SQLite | 安全判定，不能放 App |
| audit / telemetry | 主机 SQLite | 保留期与脱敏由主机执行 |
| 包内容、资源 | pouch | 内容寻址，不可变 |
| 应用私有数据 | pouch（`app:<app_id>`） | 按 scope 隔离 |
| 已安装包副本 | App 本地缓存 | 只读，可随时丢弃 |
| 页面 `state` / 输入框内容 | App 内存 | 视图状态，需要时作为动作 `input` 传给主机 |
| 离线写操作 | App 队列 | 联网后提交，主机裁决 |

### 后果

- RFC §7.1 的 6 张表从 App 迁到主机；App 只保留 `app_package_cache` 和 `app_pending_ops`。
- App 侧删除 `MiniAppRegistry`、`MiniAppInstaller`、`MiniAppPermissionService`、`MiniAppAuditService`、`MiniAppPackageSigner` 的**判定职责**，只保留调用与展示。
- 多设备场景：每台设备配对到主机，主机是唯一事实源；主机离线时应用进入只读模式。
- 如果未来要支持“没有主机也能用”，那是独立的离线运行时项目，不在本 RFC 范围内。

---

## D2：主机求值，App 只做本地路径替换

**状态：Accepted**
**影响：Spec §1、§6；主机 evaluator；App renderer；conformance CI**

### 决策

1. 所有绑定表达式（`${...}`）由**主机**解析和求值。
2. App 只替换本地路径槽位：`state.*`、`item.*`、`event.*`、`input.*`；不执行函数、不做运算。
3. 所有动作在主机执行；主机返回 `statePatch` 和 `effects`，App 只应用结果。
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

- 槽位只能是路径，例如 `${state.draft}`、`${item.text}`；不允许 `${len(state.todos)}`。
- 需要函数或运算的地方，由主机在页面加载 / 动作返回时算好。
- 本地路径找不到时求值为 `undefined`；跨进程传输规范化为 `null`；渲染为空字符串。
- 槽位不参与布尔判断、不参与运算，避免出现第二套表达式语义。

### 非确定性

- `env.now`：ISO-8601 字符串，页面加载或动作调用开始时由主机冻结。
- `env.uuid`：一次动作调用内固定的 UUID，用于创建一条新记录。
- 回归测试可注入固定的 `env`，保证可复现。

### 演进

如果 Phase 2 之后出现大量“必须本地实时计算”的场景，再给 App 增加受限求值器（路径 + 运算符），但必须先通过同一份 conformance corpus。不要为了性能提前把完整表达式引擎复制到 App。

---

## D3：发布者身份与签名信任根

**状态：Accepted**
**影响：Spec §3.3、§10.2；主机 publish / install；channel 目录**

### 决策

1. 发布者身份是 `publisher.id` + `publisher.keyId`；`keyId` 是 Ed25519 公钥指纹（`sha256` 前 8 字节的 hex，16 个字符）。
2. 签名不再“自带公钥即可信”。安装时必须把 `publisher.id` 与公钥绑定，分两种模式：
   - **公开分发**：由 `channel` 账号在发布时背书 `publisher.id ↔ publicKey`，索引返回带签名的 attestation；主机校验 attestation。
   - **链接 / 群分发**：TOFU。首次安装把 `publisher.id + keyId` 钉到主机；后续版本 key 必须一致。
3. 签名载荷是规范化 JSON（RFC 8785 / JCS）：
   `{ "schemaVersion", "id", "version", "publisher": { "id", "keyId", "publicKey" }, "permissions", "root" }`。
4. `signature.json` 字段：`algorithm`、`keyId`、`publicKey`、`root`、`files`、`signedAt`、`signature`、`attestation?`。
5. 密钥轮换：新公钥 + 由旧私钥签名的 rotation 声明；主机在旧 key 已钉住 / 已背书时接受。旧私钥丢失则只能以新身份重新发布，TOFU 安装会提示重新确认。
6. 撤销：blocklist 可按 `publisherId` / `keyId` 撤销；命中后拒绝安装、拒绝启动。
7. 私钥只存在作者主机的系统钥匙串；不进 pouch、不发给 App、不进日志。
8. 安装校验顺序：逐文件 hash → 重算 `root` → 验签 → 校验发布者绑定（attestation / TOFU）→ 撤销检查 → `minHostVersion` → 权限。
9. `app.id` 所有权：公开分发下由 channel 账号首次发布时绑定；id 不可转让，除非旧所有者用已绑定密钥签署转让声明。

### 后果

- `app.json` 的 `publisher` 增加 `keyId`；`publicKey` 仍保留用于展示与一致性校验。
- 主机新增 `publisher_pins`、`publisher_key_rotations` 两张表。
- `app.publish` 在未配置密钥时拒绝发布；开发者模式可生成临时 key，但标记为 `unattested`。

---

## D4：更新、授权与权限升级

**状态：Accepted**
**影响：Spec §6.2、§6.3、§7；主机 grants；安装 / 更新流程**

### 决策

1. grant 以 `(app_id, capability)` 为主键，记录 `granted_version` 和 `capability_set_digest`。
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

- `app_grants` 增加 `granted_version`、`capability_set_digest`、`active`。
- 更新 UI 必须展示“新增权限”差异。
- 发布检查要求 `permissions` 只能增不能悄悄改语义；能力语义变化按新能力处理。

---

## D5：公开分发最小闭环（Phase 2.5）

**状态：Accepted**
**影响：RFC §11、§13、§14；channel 服务；App 发现页**

### 决策

1. Phase 2.5 新增“公开可见”，不等同于完整商店：只做**索引、安装、下架**，不做搜索排序、评论、付费、推荐。
2. 复用 `channel` 服务（已有 Gin + DB + admin + `/uploads` + 公开目录模式），新增：
   - 表：`apps`、`app_versions`、`app_blocklist`、`publisher_keys`、`publisher_attestations`；
   - 路由：`GET /api/v1/apps?q=&category=&cursor=`、`GET /api/v1/apps/:id`、`POST /api/v1/apps`、`GET /api/v1/app-blocklist`（避免与 `:id` 路由冲突）；
   - 包：`GET /uploads/apps/<sha256>.zip`。
3. 无后端时的退路：`release.shepaw.com/apps/index.json` + `packages/<sha256>.zip`；索引只是推荐清单，不构成信任。
4. 审核状态：`unreviewed` / `community` / `official` / `blocked`。
   - 公开列表只展示 `community` / `official`；
   - `unreviewed` 可凭链接安装，但安装页显著提示；
   - `blocked` 拒绝安装和启动。
5. `blocklist` 条目：`appId`、`version?`、`publisherId?`、`keyId?`、`severity`（`warn` / `disable`）、`reason`、`updatedAt`。App 每天和每次安装时拉取。
6. 举报入口最小实现：`POST /api/v1/apps/:id/reports`，进入 admin 队列；Phase 2.5 允许纯人工处理。
7. 内容责任：公开列表即平台责任；Phase 2.5 上线前必须有下架流程和值守人。
8. 作者删除 / 下架：`deprecated` 从公开列表移除但已安装用户可继续用；`blocked` 强制停用；不回收已安装包，数据保留。

### 工作量

1 名 Go + 1 名 Flutter，2–3 周（含审核页、发现页、blocklist 拉取与熔断）。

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
| 领域对象 / 数据库 / pouch / 协议 / 命令 | `app` | `apps`、`app_versions`、`type: "app"`、`app.publish`、`apps/<id>/` |
| Flutter 文件 / 类 | `miniapp_*` / `MiniApp*` | `miniapp_cache.dart`、`MiniAppRenderer` |
| 用户可见中文 | AI 应用 | “我的应用” |
| 深链 | `shepaw://app/<id>` | 预览：`shepaw://app/<id>/preview?draft=<draft_id>` |

不再使用 `miniapp` 作为数据库表名、协议字段名或命令前缀；也不再使用 `shepaw://miniapp/...`。

---

## D8：产品形态与旧 surface 归宿

**状态：Accepted**
**影响：RFC §2、§4、§13、§15；首页 IA；Phase 3 迁移**

### 决策

1. **首页保留聊天为主 + 应用入口。** 不做纯应用网格：聊天仍是默认入口，旁边提供“我的应用 / 应用发现”入口。
2. **旧 surface 全部做成系统应用：**
   - 玉简 → 玉简应用（数据仍是 pouch 内容）；
   - Flow / 工作流 → 工作流应用；
   - 文件 / 储物袋 → 文件应用；
   - 指令集 → 指令集应用。
   旧入口保留迁移提示，不直接删除。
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
4. 信任分级：`official` / `community` / `unreviewed`。未审核应用默认关闭后台、通知、媒体会话等常驻能力，审核后开放。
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

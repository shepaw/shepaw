# AI 应用平台决策记录

> 日期：2026-11-22
> 状态：D1、D2 已接受（Accepted）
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
| 应用私有数据 | pouch（`miniapp:<app_id>`） | 按 scope 隔离 |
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

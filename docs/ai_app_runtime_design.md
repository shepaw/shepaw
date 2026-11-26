# AI 应用页面运行时设计（P0-2 · 已确认）

> **状态：已确认（2026-11-26，用户问题卡 `53abecdf-a93b-4ee0-a3ca-bed153e9bdde` 四问全部答复）。P0-6（Rust 基准）与 P0-8（Dart 镜像）可开工，按本文与 v2 语料实现**（玉简 `8e5fa846-1c79-42ce-91bc-c27030a9ed84` 第 3 项）。
>
> **裁决**：Q5「以种子语料为准（每事件一次提交）」、Q1「正式加入 `onHide`，只在 push 触发」、Q3「effects 统一 `{call,args}`」三项均按本文 v0 约定 A 定稿，见 §12.0。其余 §12 条目沿用本文 v0 约定作为实现基线（未逐条裁决；若后续改判须先同步改语料），上游方案文档的矛盾按 §12.2 报告，**本文不改方案文档**。
>
> ⚠️ **并发冲突**：2026-11-26 20:28 有并行提交把 Q5 的**被否决选项 D** 写进了 `main` 的方案文档与 v1 种子，与上述 Q5 裁决直接冲突。P0-6 / P0-8 一律以本裁决为准；冲突详情与需维护者处理的事项见 **§12.3**。
>
> **依据**：`ai_app_decisions.md` D24 第 3–5 条、D18、D10、D2 / D15 / D6；`ai_app_spec_v0.md` §1.3–1.6 / §4 / §5.1 / §6 / §9 / §11.2；`ai_app_platform_rfc.md` §4 / §6.1–6.3 / §10.4 / §13 Phase 0。**优先级**：用户 2026-11-26 对 Q1 / Q3 / Q5 的裁决 > 本设计 > 方案文档；方案文档之间互相冲突时**以 D24 为准**。**例外**：D24 第 20 条，以及随 `fad64e5f` / `fff2ddf8` 改写的 D18 第 2 条、Spec §1.6、RFC §10.4、operator 协议 l.202，采用的是被用户否决的 Q5 选项 D；**operator 协议 §6.2（l.391）在 `305b415a` 时就已是选项 D，属既有矛盾而非本次改写**。上述口径一律**不适用于本设计与 P0-6 / P0-8**；完整清单见 §12.3。
>
> **引用基准**：本文引用的方案文档章节 / 行号默认以参考提交 `305b415a` 为准；`main` 的 `fff2ddf8` 已改写其中数处，详见 §12.3。P0-6 / P0-8 不要照 `main` 上现有的 revision 口径实现。
>
> **范围**：只定接口、语义与一致性语料，**不写运行时实现代码**。本文不修改 `worktree-ai-app-platform-rfc` 分支上的任何方案文档；发现的文档空白 / 冲突全部列在 §12，2026-11-26 已由用户确认本设计并裁决 Q1 / Q3 / Q5，其余仍按 §12.2 报告给方案文档维护者，不自行改方案。
>
> **基准与镜像**：主机 Rust 运行时是**唯一基准实现**；App 的 Dart 运行时是**镜像**，语义逐条对齐，不得自行扩展。两者对同一 `initial + events + mockResults` 必须给出逐字段相同的输出。
>
> **交付物**：本文 `docs/ai_app_runtime_design.md`、语料 `docs/schemas/runtime-conformance.json`、格式 schema `docs/schemas/runtime-conformance.schema.json`（均在 App 仓库 `docs/`）。

---

## 0. 术语与不变量

| 术语 | 含义 |
|---|---|
| **页面会话 / page instance** | 导航栈里的一个页面实例，用 `(page_id, page_session_id)` 标识。每个实例有自己的 `state`、`derived`、编译树、`revision`、列表展开结果。**同名页面被 push 两次是两个实例。** |
| **app session** | 一次应用打开（预览 / 安装 / operator）。持有一个页面栈、一份 `requestLog`、一份冻结的 `env`。 |
| **commit** | 一个事件在某页面实例上产生了 `state` / `derived` / 编译树的结构性变化。每个 commit 使该实例的 `revision` **+1**。无变化的事件不产生 commit。 |
| **compiled tree** | D10 的编译产物：`tree`（含 `{"$slot":"sN"}` 占位）+ `bindings`（`path` / `local` / `host`）+ `derived`（host 槽位值）。 |
| **RuntimeEffect** | 主机产出、App 执行的 UI / 剪贴板动作。运行时的语料形状统一为 `{"call":"...","args":{...}}`。 |
| **HostOutcome** | 注入的 `HostExecutor` 对一次 `invoke` / `eval` 的返回：`statePatch` / `derivedPatch` / `renderPatch` / `effects` / `data` / `error` / `baseRevision`。 |
| **MockExecutor** | 语料 runner 的 executor 实现，按 `requestId` 从 `mockResults` 取 `HostOutcome`，**不访问真实主机能力**。 |

**四条不变量（两端都必须成立）**

1. **确定性**：给定 `(config, initial, events, env, executor 响应序列)`，输出完全确定；禁止时钟、随机、IO、平台差异参与求值。
2. **单一真相**：`state` 的写入只有三条路径 —— `setData`、`HostOutcome.statePatch`（或缺省时的 `data`）、页面 `data` + 导航 `params` 初始化。三者共用同一套浅合并规则。
3. **一次事件一次提交**：一个事件最多让栈顶实例 `revision` +1；一个 `HostOutcome` 内的多个 patch 属于**同一次提交**。
4. **被拒绝的事件不产生状态变化**：任何诊断 / 错误 / 幂等重放 / 过期请求都不改变 `state` / `derived` / 栈 / `revision`。**唯一例外**见 §4.2：一个已被 executor 返回的 `HostOutcome` 若只是 `derivedPatch` / `renderPatch` 因 `baseRevision` 不匹配被丢弃，其 `statePatch` 仍照常应用并照常计一次提交 —— 这是「主机权威」，不是「事件被拒绝」。

---

## 1. crate 命名与边界（纯计算，能力走注入的 executor trait）

### 1.1 主机侧（Rust，`shepaw-cli` workspace）

| crate | package | 归属 | 职责 |
|---|---|---|---|
| `crates/app-expr` | `shepaw-app-expr` | **P0-5** | 从 `crates/flow/src/expr.rs` 抽出的纯表达式求值器：`path` / `local` / `host` 求值、白名单函数、长度 ≤4KB / AST ≤256 / 步数 ≤10k 上限、Unicode / 时区 / 浮点 / 相等性规则（D18 第 10 条）。 |
| `crates/app-runtime` | `shepaw-app-runtime` | **P0-6** | 本文的无头页面运行时：`setData`、`statePatch` 合并、导航栈与生命周期、列表展开与 `key` 稳定、`revision`、`request_id` 幂等、effect 末尾校验、编译树渲染。 |

- **依赖方向（只向下）**：`app-runtime → app-expr → serde/serde_json`；`crates/api/src/app/* → app-runtime`。运行时**不反向依赖** `api` / `bus` / `pouch` / `peer`。
- 允许依赖：`serde`、`serde_json`、`shepaw-app-expr`、纯集合 / 字符串工具。
- **禁止**：`std::fs`、`std::net`、`tokio`、`std::time::Instant/SystemTime`、`rand`、`chrono::Utc::now()`、任何环境变量读取、任何全局可变状态。时间 / UUID 只能来自注入的 `RuntimeEnv`。
- **能力通过 trait 注入**：运行时不执行 `storage.*` / `net.*` / `agent.*` / `flow.*` / `pouch.*` / 设备调用。它把请求交给 `HostExecutor`，由 `crates/api/src/app/` 的实现去走能力网关、鉴权、pouch、审计。D24 第 3 条的「动作 steps 一律在主机执行」在架构上落到 executor 实现，而不是落进纯运行时。
- **被复用者**：`app.test`、`app.render`、Phase 2 operator 无头会话、Phase 0 双端 CI runner、预览热更新的树计算。这五处**共用同一个 `Runtime` 类型**，不允许各写一套状态机。
- **命名注意**：D24 第 6 条把 pouch v2 的 `app` space 改名为 `hub`；crate 名 `app-*` 是 Rust package 命名，不参与 pouch space / scope、DB 表名或 HTTP 路径，**不构成命名冲突**。若 P0-5 已为表达式 crate 另定名，以 P0-5 为准（Q13）。
- 帧适配：`/peer/ws` 的 `app` 帧是 `#[serde(tag = "type")]`；帧信封字段（`request_id` 等）用 snake_case，但 `statePatch` / `derivedPatch` / `renderPatch` 等补丁字段按 D18 / 语料保持 camelCase（见 `docs/schemas/app-frame.schema.json`，2026-11-26 22:59 已随 `45d7d0de` 合入 main）。Rust 结构体字段按语言习惯用 snake_case（§1.4 的 `state_patch`），但 `#[serde(rename_all = "camelCase")]` 使 JSON 键与语料一致（`requestId` / `statePatch`）；帧信封层（§1.1）才用 `request_id` 等 snake_case。两者转换集中在 `crates/api/src/app/frames.rs`，**运行时不认识帧信封字段**。

### 1.2 App 侧（Dart 镜像，`shepaw`）

按 D7 的命名规范（Flutter 文件 `miniapp_*` / 类 `MiniApp*`，领域与协议字段用 `app`）：

```
lib/services/miniapp/miniapp_runtime.dart          # MiniAppRuntime：状态机、applyEvent、snapshot
lib/services/miniapp/miniapp_runtime_types.dart    # 事件 / 输出 / 页面实例 / 快照 / 诊断的数据类型
lib/services/miniapp/miniapp_host_executor.dart    # abstract class MiniAppHostExecutor（生产实现由 MiniAppBridge 提供）
lib/services/miniapp/miniapp_binding_eval.dart     # P0-8 的 local 求值器（已有规划，运行时调用它）
test/services/miniapp/mock_host_executor.dart      # 语料 runner 的 MockExecutor（只在测试里）
```

- **纯 Dart**：只用 `dart:convert` / `dart:collection` / 纯集合；禁止 `dart:io`、平台通道、`DateTime.now()`、`Random`、Isolate IO。按 `CLAUDE.md`：不引入新状态管理框架，服务在 `lib/service_locator.dart` 注册，纯逻辑单测放 `test/services/`（P0-8 第 3 项）。
- 镜像不是「简化版」：事件枚举、合并算法、生命周期顺序、`revision` 规则、幂等账本、key→node_id 算法、诊断码必须与 §4–§10 逐条一致。
- 生产侧 `MiniAppHostExecutor` 的实现把 `invoke` / `eval` 转成 `app` 帧并等待 `app_result`（RFC §6.3）；语料 runner 换成 `MockExecutor`。**运行时代码不因 executor 不同而分叉。**
- 数值一致性：JSON 数字按 IEEE-754 double；`0` 与 `0.0` 视为同一值（比较时结构化，不比字节）；`undefined` 一律规范化为 `null`；对象键顺序不参与比较。

### 1.3 「纯计算」的可检验定义

`Runtime::apply_event` 是纯函数式的状态转移：

```
(config, session_before, event, env, executor_response) -> (session_after, StepOutput)
```

- 同一输入重复调用得到同一结果；executor 响应序列由调用方按事件顺序给定。
- 运行时**不发起** IO；`HostExecutor` 由调用方注入，且对相同 `requestId` 必须可重放（§8）。
- 无头：不产出 Flutter Widget、不截图、不写日志到文件；输出是 JSON 可序列化的结构化数据。
- 方法形态（两端一致）：`Runtime::apply_event(&mut self, event) -> StepOutput` / `StepOutput applyEvent(RuntimeEvent event)`；`config` / `env` / `executor` 在构造时注入，`session_before` / `session_after` 就是 `self` 的前后状态，上式的函数写法只是它的纯函数展开，不是另一套 API。
- **构造也纳入纯计算契约**：`Runtime::new(config, env, executor)` 返回 `(Runtime, StepOutput)`，第二个元素是初始化输出 `initOutput`（§2.3 / §3 / §11.2）。同样输入必须给出同样 `initOutput`；它不算 commit、不推进 revision，两端必须逐字段一致。

### 1.4 executor trait（Rust 形状，Dart 一一对应）

```rust
pub trait HostExecutor {
    /// 动作 steps、能力网关、storage/pouch/net/agent/flow 都在这里执行。
    /// 运行时只负责：构造请求、应用返回的 patch、校验 effect 末尾性。
    fn invoke(&self, req: HostInvoke) -> HostOutcome;
    fn eval(&self, req: HostEval) -> HostOutcome;
}

pub struct HostInvoke<'a> {
    pub app_id: &'a str,
    pub app_session_id: &'a str,
    pub page_id: &'a str,
    pub page_session_id: &'a str,
    pub instance_id: &'a str,
    pub action_id: &'a str,
    pub request_id: &'a str,
    pub input: serde_json::Value,       // 已由 App 解析好的 item/event 上下文
    pub state_subset: serde_json::Value, // D18 第 7 条：只带被动作引用的 state 子集
    pub revision: u64,
    pub env: &'a RuntimeEnv,
}

pub struct HostEval<'a> { /* app/page/instance/request_id/changed_paths/state_subset/revision/env */ }

#[serde(rename_all = "camelCase", default)]   // 语料 / 线协议的键全部可选，见 §2.4
pub struct HostOutcome {
    pub ok: bool,                                 // 缺省 true
    pub data: serde_json::Map<String, Value>,     // 缺省 {}；动作 output，必须是对象（§4.4 浅合并）
    pub state_patch: Option<serde_json::Map<String, Value>>,   // 缺省 None
    pub derived_patch: Option<serde_json::Map<String, Value>>, // 缺省 None
    pub render_patch: Option<RenderPatch>,        // 缺省 None；{ baseRevision, nodes }（JSON 键 camelCase）
    pub effects: Vec<RuntimeEffect>,              // 缺省 []；{ call, args } 两者都必填（Q3）
    pub error: Option<RuntimeError>,              // 缺省 None
    pub base_revision: Option<u64>,               // 缺省 None；derivedPatch / renderPatch 的基准
}

impl Default for HostOutcome {
    fn default() -> Self {
        Self { ok: true, data: Default::default(), state_patch: None,
               derived_patch: None, render_patch: None, effects: vec![],
               error: None, base_revision: None }
    }
}

impl Runtime {
    pub fn new(config: RuntimeConfig, env: RuntimeEnv,
               executor: impl HostExecutor) -> (Runtime, StepOutput); // initOutput（§1.3）
}

pub struct RuntimeEffect {
    pub call: String,
    pub args: serde_json::Map<String, Value>,     // 无参调用写 {}，不允许缺省（Q3）
}
```

Dart 对应：

```dart
abstract class MiniAppHostExecutor {
  HostOutcome invoke(HostInvoke req);
  HostOutcome eval(HostEval req);
}

class MiniAppRuntime {
  MiniAppRuntime({required MiniAppRuntimeConfig config, required MiniAppHostExecutor executor, required RuntimeEnv env});
  factory MiniAppRuntime.fromSnapshot(RuntimeSnapshot snapshot, /* ... */);

  StepOutput get initOutput;                       // 构造时产出的初始化 StepOutput（§1.3 / §2.3 / §11.2）
  StepOutput applyEvent(RuntimeEvent event);       // 与 Rust 的 apply_event 一一对应
  RuntimeSnapshot get snapshot;                    // 可序列化，供 operator / 预览 / CI 比较
  void gcRequests(int nowMs);                      // §8，纯运行时不自己读时钟
}
```

`MiniAppBridge`（`lib/peer/`）负责线协议、`request_id`、超时与 `app_result` 派发；`MiniAppHostScreen` 负责把 `RuntimeSnapshot.tree` 变成 Widget。**两者都不是运行时语义的一部分。**

---

## 2. 接口：输入、输出、状态模型

### 2.1 类型清单（Rust / Dart / JSON 对照）

| Rust | Dart | JSON（语料） | 说明 |
|---|---|---|---|
| `RuntimeConfig` | `MiniAppRuntimeConfig` | `initial` + 包内 `pages/*.json` / `actions/*.json` | `appId`、`pages: Map<pageId, PageDef>`、`actions: Map<actionId, ActionDef>`、`env` |
| `RuntimeEnv` | `RuntimeEnv` | `initial.env` | `now` / `timezone` / `uuid` / `platform` / `locale` / `theme`；**一次页面加载或动作调用内冻结**（D2、D18） |
| `PageDef` | `PageDef` | `initial.pages.<name>` | `data`、`tree`、`bindings`、`derived`、`list`、`onLoad`/`onShow`/`onHide`/`onUnload`、`onEvent` |
| `PageInstance` | `PageInstance` | — | `instanceId`、`pageId`、`state`、`derived`、`tree`、`revision`、`params`、`staleSlots`、列表展开结果 |
| `RuntimeSession` | `MiniAppRuntime` 内部 | — | `stack: Vec<PageInstance>`、`requestLog`、`closed`、`env` |
| `RuntimeEvent` | `RuntimeEvent`（sealed） | `events[]` | §2.2 |
| `RuntimeEffect` | `RuntimeEffect` | `{call,args}` | §9 |
| `LifecycleEvent` | `LifecycleEvent` | `"<page>.<hook>"` | §6 |
| `Diagnostic` | `Diagnostic` | `expect.errors[]` | `{index, code, message?}` |
| `StepOutput` | `StepOutput` | — | §2.3 |
| `RuntimeSnapshot` | `RuntimeSnapshot` | `expect` 的字段集 | §2.3 |
| `ActionDef` | `ActionDef` | `initial.actions.<name>` | `type` + `steps[]`（用于末尾性校验） |

### 2.2 输入：页面 JSON、state、事件

**(a) 页面 JSON（编译后）**：`PageDef.tree` + `bindings` + `derived`。作者写 `${...}`，主机在渲染前编译为 `{"$slot":"sN"}`；`binding = {kind, expr, deps, type}`（D10 / Spec §1.6）。列表项模板只允许 `path` / `local`，`host` 槽位被校验器拒绝。

**(b) state**：`initial.state` 是根页面实例的初始视图状态。页面 `data` 初始化 state，其中的表达式由主机求值后下发；`navigate.params` 在 `onLoad` 之前浅合并进 `data`（D18 第 5 条）。持久化数据一律走 executor，不进 `state`。

**(c) 事件（v0 语料词汇，schema 逐项约束）**：

| `type` | 字段 | 语义 |
|---|---|---|
| `setData` | `patch: object` | 本地输入，栈顶实例浅合并 |
| `invoke` | `action`, `requestId`, `input?`, `revision?` | 动作调用；可选 `revision` 用于模拟过期请求 |
| `eval` | `requestId`, `changedPaths?`, `revision?` | 本地变更后的 host 槽位重算（D10 第 4 条） |
| `navigate` | `page`, `params?` | push 新实例 |
| `back` | — | pop |
| `appEvent` | `name`, `payload?` | 系统事件（Spec §5.1 / D11） |
| `unknown` | `name`, `payload?` | **语料专用**：代表任何不在上表里的事件类型，用于诊断路径 |

`invoke` / `eval` 带当前 `revision`（D18 第 2 条）；语料里 `revision` 可省略，省略表示「与当前一致」。`requestId` 字段与线协议 `request_id` 的映射在帧适配层，运行时内部统一 camelCase。

### 2.3 输出：state、渲染树、derived、revision、effects、lifecycle

```rust
pub struct StepOutput {
    pub snapshot: RuntimeSnapshot,      // 事件后的完整快照
    pub effects: Vec<RuntimeEffect>,    // 本事件**新发出**的 effect
    pub lifecycle: Vec<LifecycleEvent>, // 本事件**新发出**的生命周期事件
    pub diagnostics: Vec<Diagnostic>,   // 本事件的错误 / 诊断
    pub committed: bool,                // 是否产生了一次 revision 提交
    pub replayed: bool,                 // 是否为幂等重放（§8）
}

pub struct RuntimeSnapshot {
    pub page: Option<String>,           // 栈顶 page_id；closed 后为 None
    pub stack: Vec<String>,             // 自底向上的 page_id
    pub state: Map<String, Value>,      // 栈顶实例 state
    pub states: Map<String, Map<..>>,   // 按 page_id 的实例 state（同名页面重复时不用）
    pub derived: Map<String, Value>,    // host 槽位值
    pub tree: RenderTree,               // 所有 $slot 已解析的树
    pub revision: u64,                  // 栈顶实例 revision
    pub revisions: Map<String, u64>,
    pub keys: Vec<String>,              // 列表项解析后的 key（有序）
    pub node_ids: Vec<String>,          // 列表项实例 id（有序，与 keys 对齐）
    pub stale: Vec<String>,             // 因本地变更而 stale 的 host 槽位
    pub closed: bool,
}
```

语料 runner 比较的不是 `RuntimeSnapshot` 本身，而是 `ConformanceResult`：

```
pub struct ConformanceResult {
    pub snapshot: RuntimeSnapshot,        // 事件序列跑完后的最终快照
    pub effects: Vec<RuntimeEffect>,      // 初始化 StepOutput + 所有事件 StepOutput.effects 累计
    pub lifecycle: Vec<LifecycleEvent>,   // 初始化 StepOutput + 所有事件 StepOutput.lifecycle 累计
    pub errors: Vec<Diagnostic>,          // 初始化 StepOutput + 所有事件 StepOutput.diagnostics 累计
}
```

`expect` 是**子集精确断言**：出现的字段按结构化深比较逐字段相等；未出现的字段不检查（见 §11.2）。`effects` / `lifecycle` / `errors` 对应上面三个累计序列（幂等重放不重复计入），其余字段对应 `snapshot`。

**初始化输出 `initOutput`**：`Runtime::new` / `MiniAppRuntime` 构造时产出一个 `StepOutput`（§3 第 4 步；诊断由第 3 步的列表展开产生）——`lifecycle = [<page>.onLoad, <page>.onShow]`、`diagnostics` = 列表展开失败等初始化诊断（`index = -1`，§10）、`effects = []`、`committed = false`、`replayed = false`、`snapshot` = 初始快照。runner **必须先把它计入三个累计序列，再进入事件循环**（§11.2）。语料里 16 个断言 `home.onLoad` 的用例与 2 个 `events: []` 的初始化诊断用例都依赖这一步；否则两端会各自发挥。

**关闭态默认值**：`closed = true` 时 `page = None`、`stack = []`、`state = {}`、`derived = {}`、`tree` 为空、`revision = 0`、`revisions = {}`、`keys` / `nodeIds` = `[]`、`stale` = `[]`。`back-on-root-closes-app` 断言的 `revision: 0` 就是这个默认值，不代表还存在栈顶实例。

### 2.4 语料 MockExecutor

`mockResults` 是以 `requestId` 为键的 `HostOutcome` 表：

```json
"mockResults": {
  "req-rt-1": {
    "statePatch": { "draft": "", "todos": [...] },
    "derivedPatch": { "s4": 12 },
    "renderPatch": { "baseRevision": 0, "nodes": {} },
    "effects": [ { "call": "ui.toast", "args": { "text": "已添加" } } ],
    "data": { ... },
    "error": { "code": "E_TIMEOUT" },
    "baseRevision": 0
  }
}
```

- **`HostOutcome` 的所有键在语料 / 线协议里都是可选的**（schema `hostOutcome` 没有 `required`）。省略时按 §1.4 的 `Default` 取值：`ok = true`、`data = {}`、三个 patch 与 `error` / `baseRevision` = `None`、`effects = []`。两端反序列化必须用同一套缺省，否则 37 个省略 `ok` / `data` 的 mock 结果会在两端分叉。
- 生命周期 `onLoad` 若声明了 `resultRequestId`，运行时也用同一张表取它的 `statePatch`（作为初始化的一部分，不计入 revision）。
- 每个 `invoke` / `eval` 的 `requestId` 必须在 `mockResults` 里有对应项（校验器拒绝缺失；见 §11.3 的 lint 规则）。
- 两端都不访问真实主机能力：`app.test` / `app.render` / operator 用真实 executor，**CI 语料用 MockExecutor**，但走的是同一个 `Runtime::apply_event`。

---

## 3. 编译与初始化

1. 主机把页面 JSON 编译为 `tree + bindings`，host 槽位由 executor 求值得到 `derived`（D10）。语料的 `initial.tree` / `bindings` / `derived` 就是这份编译产物。
2. 创建根页面实例：
   - `state = shallow_merge(PageDef.data, navigate.params)`（无导航时为空）；语料的 `initial.state` 若给出则它就是**已经初始化完**的 state，直接采用。
   - 若 `PageDef.onLoad.resultRequestId` 存在，取对应 `mockResults` 的 `statePatch` 合并进 `state`（Spec §4.2：生命周期步骤的 `as` 结果由主机合并进 `statePatch` 下发）。
   - `derived`、`tree` 就位；`revision = 0`；`staleSlots = []`。
3. 列表按 §7 展开，得到 `keys` / `nodeIds`；**展开失败（重复 / 缺失 `key`、非数组）的诊断在这一步产生**，`index = -1`（§10）。
4. 发出 `<page>.onLoad`、`<page>.onShow` 两条生命周期事件（**无论页面是否声明了处理器，运行时都发出事件**；是否执行 handler 由 executor / 适配层决定），并把「第 3 步的诊断 + 本步的生命周期事件」汇总为**初始化 `StepOutput`（`initOutput`）**返回给 runner（§2.3 / §11.2）。`initOutput` 在全部初始化动作完成后才产生，因此 `index = -1` 的诊断有明确生产者。
5. 初始化（data + params + onLoad 结果 + 首帧渲染 + `initOutput`）**整体不算 commit**，revision 保持 0（Q5 已裁决「以种子语料为准，每事件一次提交」，见 §12.0）。

> 语料允许 `initial.revision` 显式设定根页面初始 revision（默认 0），只用于 stale 场景，不代表真实运行时的初始化会产生非零 revision。

---

## 4. 状态合并：`setData` 浅合并、`statePatch` 与本地输入的先后

### 4.1 唯一合并算法

```
apply_patch(map, patch):
  for (k, v) in patch:            # 顶层逐键，k 原样保留，不拆 "a.b"
    if v == null: map.remove(k)  # null 删除该 key
    else:         map[k] = v     # 对象 / 数组作为整体替换，不递归、不深合并
```

- **顶层浅合并**；对象和数组整体替换；`null` 删除 key；v1 不支持嵌套路径，`"a.b"` 是字面 key；未知 key 允许新增（D18 第 1 条）。
- `setData`、`statePatch`、`derivedPatch`、导航 `params`、动作 `output` 缺省合并**共用这一个算法**。
- 数字 `0`、布尔 `false`、空串 `""`、空数组 / 空对象**都不是 null**，一律写入，不触发 `??`（D18 / Spec §1.3）。
- 缺失路径求值 `undefined` → 跨进程规范化为 `null`（D2）。**`snapshot.tree` 保留结构化 `null`**，语料断言的也是 `null`（如 `eval-derivedPatch-null-deletes-slot` 的 `expect.tree.text: null`）；把 `null` 显示为空字符串是 §1.2 `MiniAppHostScreen` 的 Widget 渲染层行为，纯运行时不改写 `tree`，两端比较的是 `snapshot.tree` 而不是 Widget 文本。

### 4.2 一个 HostOutcome 内的应用顺序

```
statePatch（或缺省时的 data → state）
   ↓ 立即重算 deps 命中的 local 槽位；命中的 host 槽位标 stale（D10 第 4/5 条）
derivedPatch   → 更新 host 槽位，清 stale
renderPatch    → 按 base_revision + 节点 id / $slot 定位替换子树
effects        → 按数组顺序交给 App（§9）
```

- 顺序固定为 `statePatch → derivedPatch → renderPatch`（Spec §6.4、D10 第 5 条、RFC §10.4）。
- `derivedPatch` / `renderPatch` 的 `baseRevision`：取 `HostOutcome.baseRevision`，缺省时取 `renderPatch.baseRevision`，两者都缺省则不检查。与**应用该 `HostOutcome` 之前**的页面 revision 不符则丢弃这两项、发 `E_REVISION_STALE`、请求全量 `render`，但 `statePatch` 仍照常应用并照常计一次提交（D18 第 2 条、§0 不变量 4 的唯一例外）。Spec / RFC 目前没有定义 `baseRevision` 字段，见 Q11 / Q17。
  - **两个方向不要混**：D18 说的「主机每次下发 `render` / `derivedPatch` / `renderPatch` 都带 `revision`」指的是**提交后**的新 revision；`baseRevision` 是**提交前**的基准值，只用于丢弃判定。v0 语料只在 `HostOutcome` 上写 `baseRevision`，提交后的 revision 由运行时按 §5 自行递增得出，不需要 executor 下发。
- 上述所有 patch 属于**同一次提交**：最多 `revision + 1`。
- `renderPatch` 的节点定位结构在 Spec 只有一句描述、没有 schema，列为 Q11。

### 4.3 `statePatch` 与本地输入的先后（竞态）

本地 `setData` 可能发生在一次 `invoke` 在途期间。v0 语料采用：

> **响应到达时，把 `HostOutcome` 应用到当时的当前 state（逐键 last-write-wins）；`statePatch` 涉及的 key 以主机为准覆盖本地输入，未涉及的本地改动保留。**

即「主机权威、按 key 覆盖」，不按请求发出时的 `base_state` 做 rebase，也不整块替换 state。这样既符合 D1（主机权威）与 D18（浅合并），又不丢掉用户在同一页面其它字段上的输入。**D18 / Spec 对此没有明文**（Q4）。设计已整体确认（§12.0），Q4 按上面的 v0 约定「主机按 key 覆盖」执行；若后续改判，须同步改本文 §4.3 与 `statepatch-race` 用例并重新通过 schema 校验。

### 4.4 动作 `output` 的缺省合并（Spec §6.4）

- 页面事件**直接引用动作**（语料的 `invoke` 带 `action`）时：若 `HostOutcome` 没有 `statePatch`，把 `data`（动作 output）浅合并进 state；**若有 `statePatch`，则只应用 `statePatch`，忽略 `data` 对 state 的影响**。
- `data` 仍然是动作返回值，供 `app.test` / 调用方使用。
- operator 用 `invoke(action_id)` 直接调用动作时是否同样合并，Spec 未写，列为 Q15。

---

## 5. `revision` 递增规则

- **作用域**：每个页面实例（`(page_id, page_session_id)`）一个单调递增计数器（D18 第 2 条、Spec §11.2）。不是 app session 全局计数器。
- **起点**：实例创建时 `0`（含初始化阶段的 onLoad patch，见 §3）。
- **+1 的条件**：事件在该实例上产生了一次 commit（该实例**自己**的 `state` / `derived` / 编译树发生结构性变化）。切换栈顶（导航 / 返回）不改动任何实例自己的数据，不算 commit。
  - `setData` 有效 → +1；`invoke` / `eval` 的 patch 有效 → +1；一个含 `statePatch + derivedPatch + renderPatch` 的结果只 +1。
  - 空 patch、写入与当前值相同、`{}` patch → **无 commit，不 +1**。
  - 导航 / 返回 / 生命周期本身 → 不改变任何实例的 revision；新实例从 0 开始；返回已挂载实例保留其 revision。
  - 诊断 / 错误 / 过期请求 / 幂等重放 / 被忽略的系统事件 → **不 +1**（§4.2 的 `baseRevision` 例外按其 `statePatch` 是否有效照常判定）。
  - 只有 effects、没有任何 patch 的结果 → 不 +1（effect 不是 state 提交）。
- **携带**：主机每次下发 `render` / `derivedPatch` / `renderPatch` 都带新的 revision；App 的 `eval` / `invoke` 带当前 revision（D18 第 2 条）。
- **过期**：事件自带 `revision` 且与当前栈顶实例 revision 不符 → `E_REVISION_STALE`，不调用 executor、不改变状态；App 重新 `render` 后再试。
- **语料断言**：`expect.revision` = 栈顶实例的 revision；`expect.revisions` / `expect.states` 是**当前栈内实例**（pop 后不再包含被卸载的实例）按 `page_id` 索引的映射，只在栈内页面名唯一时使用。

> D18（`305b415a` 版本）只写了「单调递增」与「主机每次下发都带 revision」，没有定义「什么算一次递增」。**用户 2026-11-26 裁决 Q5 = A「以种子语料为准（每事件一次提交）」**：上面的 v0 约定即为定稿语义；operator 协议 §6.2「主机只在下发 `derivedPatch` / `renderPatch` 时推进 revision」与本裁决相反，须由该文档维护者修订，本文不改。**`main` 的 `fff2ddf8` 已把该相反口径写进 D18 第 2 条、D24 第 20 条、Spec §1.6、RFC §10.4 与 operator 协议（含 observe 幂等段落），并把 v1 种子 `revision` 改成 0**；逐项清单见 §12.3，**不改变本裁决**。

---

## 6. 导航栈与 `onLoad` / `onShow` / `onHide` / `onUnload`

### 6.1 栈

- `stack: Vec<PageInstance>`，自底向上；`expect.stack` 是 page_id 列表。
- **语料里 `initial.pages` 可选**：未声明时页面注册表视为开放（任何 page 名都合法、`data = {}`），4 条种子与纯状态合并用例如此；声明了才做存在性检查。真实主机交付时 `pages` 必填，由 `app.validate` 保证。与 §9.2 的 `initial.actions` 可选规则对称。
- `navigate(page, params)`：声明了 `pages` 且 `page` 不在其中（也不是初始页）→ `E_PAGE_NOT_FOUND`，栈与生命周期不变。否则 push 一个新实例；`params` 先浅合并进新页 `data`，再执行 `onLoad`（D18 第 5 条）。
- `back()`：栈深 > 1 → pop；栈深 = 1 → 关闭应用（`closed = true`，`stack = []`）。
- 每个实例保留自己的 `state`；返回已挂载页面**不重新 `onLoad`**（D18 第 5 条）。
- 深链 `shepaw://app/<id>/<page>?<query>` 解析为 `page + params`；未知页 `E_PAGE_NOT_FOUND`；`notification.clicked` 未声明处理器时按 `payload.deepLink` 打开（Spec §5.1）。v0 语料的 query 用简单 `k=v` 拆分，不做 URL 解码 / 类型转换；重复入栈同名页面、栈深上限与重新导航到已挂载页面的 params 处理见 Q21。

### 6.2 生命周期事件顺序（与 4 条种子用例一致）

| 时机 | 依次发出 |
|---|---|
| 会话打开根页 | `P.onLoad` → `P.onShow` |
| push 新页 | `top.onHide` → `new.onLoad` → `new.onShow` |
| pop（栈深 > 1） | `popped.onUnload` → `newTop.onShow` |
| 根页 back / 关闭 | `root.onUnload`（`closed = true`） |

- **`onHide` 只在「页面仍在栈中但失去栈顶」时发出**（push）；pop / 关闭时 `onUnload` 已表达卸载，不再发 `onHide`。这正是种子用例 `navigate-and-back` 的 `home.onHide` 与 `detail.onUnload` 的含义。**Q1 已裁决 = A「正式加入 `onHide`，只在 push 触发」，本表即定稿语义。**
- `onLoad` 每次挂载执行一次；`onShow` 在页面成为栈顶时执行；`onUnload` 在弹栈 / 关闭时执行（D18 第 5 条）。
- 运行时**无条件发出**生命周期事件；页面是否声明处理器、处理器执行什么，由 executor / 适配层决定。语料里 `initial.pages.<name>.onLoad.resultRequestId` 用 `mockResults` 注入其 `statePatch`。
- 生命周期字符串格式：`<page>.<hook>`；同名页面多次入栈时可带 `#<instanceId>` 后缀（语料 v0 不在这些用例里断言 lifecycle）。

> **上游待同步（Q1 已裁决）**：`page.schema.json` 的顶层字段只有 `onLoad` / `onShow` / `onUnload`，Spec §4.2 与 D18 第 5 条同样没有 `onHide`，但种子用例要求 `home.onHide`。用户裁决「正式加入 `onHide`，只在 push 触发」，因此 **P0-6 / P0-8 按本文 §6.2 实现**；`page.schema.json` / Spec §4.2 / D18 第 5 条 需由方案文档维护者补 `onHide` 字段（§12.2 已报告），本文不改动那三处文档。

### 6.3 `ui.navigate` / `ui.back` effect 与栈

v0 语料约定：**所有** effect 都进入 `StepOutput.effects`（包括 `ui.navigate` / `ui.back`），语料的累计 `expect.effects` 因此也包含它们；其中 `ui.navigate` / `ui.back` **额外**由运行时按 effect 顺序应用到自己的导航栈（连带产生生命周期事件），`ui.toast` / `clipboard.write` 只透传给 App、不改运行时状态。生产实现若规定「只有 App 改栈」，需要同步改语料，见 Q6。

---

## 7. 列表展开与 `key` 稳定

- 列表项根节点必须有 `key`（绑定 `item.id`），做稳定 diff（D6 第 6 条、Spec §4.3 / §4.5）。语料把编译后的列表描述为：

```json
"list": { "nodeId": "todoItem", "itemsPath": "todos", "keyPath": "id" }
```

  `itemsPath` 是顶层 state key，`keyPath` 是顶层 item 字段（v0 语料的简化；真实协议是 `items: "${state.todos}"` + `key: "${item.id}"`）。

- 展开：对 `state[itemsPath]` 的每一项，`key = stringify(item[keyPath])`；数字按十进制、去掉无意义的 `.0`（D18 第 10 条）；`null` / 缺失 → `E_PAGE_NODE_INVALID`。
- `key` 在同一列表内必须唯一；重复 / 缺失 → `E_PAGE_NODE_INVALID`，展开失败（`keys` / `nodeIds` 为空）。
- **实例 id 的 v0 算法**（让两端可比较）：`instanceKey = base64(utf8(key))`（RFC 4648 标准字母表），去掉尾部 `=`；`nodeId = "<list.nodeId>@" + instanceKey`。这与 Spec §4.5（l.499）/ operator 协议 §5.2（l.268）给的 `removeButton@dG9kbzox`（`base64("todo:1")`）一致。
- **稳定性**：同一 `key` 跨重排 / 插入始终得到同一 `nodeId`；新 key 得到新 `nodeId`；被删的 key 的 `nodeId` 消失。两端 `keys` / `nodeIds` 必须逐个相等。
- 列表项模板里的 `path` / `local` 槽位在每次 state 变化后重算；`host` 槽位被校验器拒绝（D10 第 6 条）。
- 语料 `expect.keys` / `expect.nodeIds` 断言展开的**身份部分**；槽位解析由 `expect.tree` 的用例覆盖。完整展开树的结构（`item` 模板逐项复制）沿用 Q9 / Q11 的 v0 约定，随设计整体确认生效；改判须同步改用例（§12.1）。

> Spec §4.5 / operator 协议 §5.2 说实例 id 是「主机生成的不透明 id，Agent 不能自行拼」。两端一致性又要求确定性算法。v0 把算法写死用于 conformance，是否写进正式协议见 **Q9**。

---

## 8. `request_id` 幂等

- `RuntimeSession.requestLog: Map<requestId, RequestRecord>`，**app session 作用域**，记录首次的 `HostOutcome` 与事件序号。
- `invoke` / `eval` 命中已有 `requestId`：**不调用 executor、不再应用任何 patch、不重复发 effect / 生命周期 / 诊断、不 +1 revision**。该事件产出的 `StepOutput` 置 `replayed = true`、`committed = false`，且 **`effects` / `lifecycle` / `diagnostics` 三个向量必须为空**；首次结果由 `requestLog` 缓存，经适配层交给 App，**运行时不重新发出**（D18 第 3 条「重复请求返回首次结果」、D15 第 5 条「超时只能用同一 id 重试」）。§11.2 的累计序列因此不会翻倍。
- 语料 `expect.effects` / `lifecycle` / `errors` 是**累计发出的**序列，因此重放不会让它们翻倍。
- 相同 `requestId` 但 `action` / `input` 不同：仍返回首次结果、不重新执行（v0 约定，不额外报错）；Spec 未定义，见 Q8。
- 10 分钟窗口（D18 第 3 条 / D15 第 5 条）由调用方通过 `gcRequests(nowMs)` 驱动；纯运行时不读时钟。语料不覆盖窗口过期，列为 Q8。
- 超时是「结果未知」不是「失败」：App 换 id 重发会导致有副作用的动作重复执行，因此**只能用同一 `requestId` 重试**（D18 第 4 条）。

---

## 9. effect 只能出现在动作末尾（`E_EFFECT_NOT_TERMINAL`）

### 9.1 分类（D24 第 3 条、Spec §6.1 / §6.5）

| 类别 | call | Phase 0–1 |
|---|---|---|
| **不回值的末尾 effect** | `ui.toast`、`ui.navigate`、`ui.back`、`clipboard.write` | 允许，且必须构成 `steps` 末尾的连续一段（可连续多个，按序执行） |
| **需要回值的调用** | `ui.modal`、`ui.share`、`clipboard.read`、设备类（`device.*` / `media.*` / `document.*` / `speech.*` …） | **禁止出现在 `steps` 的任何位置**，挂起 / 恢复协议在 Phase 2 前定（D24 第 3 条） |
| 主机能力步骤 | `storage.*`、`pouch.*`、`net.*`、`events.emit` … | 由 executor 执行，不是 effect |

**分类按 `call` 名硬编码**（就是上面这张表），不是按「后续步骤是否真的消费了返回值」动态推断：`ui.modal` 即使放在末尾、后面没有任何步骤，仍属「需回值调用」被拒绝；`storage.get` 返回结果但属于「主机能力步骤」，不参与末尾性校验。「不回值」只是说后续步骤不消费它的结果，**不是**说调用没有返回对象 —— Spec §6.5 给这些调用都定义了 `{ok:true}`。D24 第 3 条把它们写成「toast / navigate / back / copy」，`copy` 不是契约表里的 call 名，`ui.share` 未进回值清单、`events.emit` 未分类，见 Q18。`ui.modal` 被 D15 / Spec §6.5 当作「尾部可选通知」保留，又被 Spec §6.1 全面禁止，本文按 §6.1 从严拒绝（Q2 / Q18）。

### 9.2 运行时侧校验（纯计算，executor 之前）

```
invoke(action_id) 时：
  0) 语料未声明 initial.actions     -> 动作视为不透明，跳过 1)–2)，直接 3)
     语料声明了 initial.actions 但 action_id 不在其中 -> E_ACTION_NOT_FOUND
  1) declarative 的 steps 里出现「需回值调用」-> E_EFFECT_NOT_TERMINAL（不论位置）
  2) 设 i = 第一个「不回值 effect」的下标；i 之后任一步不是「不回值 effect」
                                        -> E_EFFECT_NOT_TERMINAL
     （即：所有不回值 effect 必须构成 steps 末尾的连续一段）
  3) 通过 -> 调用 HostExecutor.invoke(...)
```

- **语料里 `initial.actions` 是可选的**：不声明时运行时把动作视为不透明、结果全部由 `mockResults` 注入（4 条种子用例和大部分状态合并用例如此）；声明了才做存在性与末尾性校验。真实主机交付时 `actions` 必填，由 `app.validate` 保证。
- 校验失败：不调用 executor、不应用任何 patch、不发出 effect、不改变 revision，只发一条诊断。
- `agent` / `flow` 类型动作没有 `steps`，不做末尾性校验。
- 一条动作以多个连续的不回值 effect 结尾（如 `toast` + `navigate`）v0 允许，按数组顺序执行；Spec 只写「末尾」，是否只允许一个见 Q2 / Q18。
- `HostOutcome.effects` 是本事件**新发出**的 effect，按数组顺序追加到 `StepOutput.effects`；effect 本身不构成 commit。
- **错误码名与语义**：Spec §11.2 把「需要回值的 effect 写在 steps 中」也归到 `E_EFFECT_NOT_TERMINAL`，但字面上只说「非末尾」。语料按 Spec 的定义用这一个码，是否拆成两个码见 Q2。
- **effect 形状（Q3 已裁决 = A）**：语料 / 运行时内部 / 线协议统一 `{"call":"ui.toast","args":{...}}`（与 steps 的 `call`/`args`、4 条种子一致）。Spec §6.4 的 `{"type":"toast","text":"..."}` 示例须由方案文档维护者修订（§12.2 已报告），本文不改。

---

## 10. 诊断与错误

- `Diagnostic { index, code, message? }`：`index` 是 0-based 事件序号；**初始化 `initOutput`（§2.3 / §3）里的诊断用 `-1`，且只能来自初始化**。语料 `expect.errors` 是「initOutput + 各事件」按发生顺序累计的序列。
- **错误不产生状态变化**：栈、state、derived、revision 全部保持；后续事件继续正常处理（不中断整条序列）。
- 使用的错误码全部来自 Spec §11.2，语料**不新造协议错误码**：

| 场景 | code |
|---|---|
| 事件类型不在 §2.2 词汇表 | `E_INPUT_INVALID`（v0 约定，Spec 无 `E_EVENT_*`，见 Q10） |
| 动作不存在 | `E_ACTION_NOT_FOUND` |
| 页面不存在 | `E_PAGE_NOT_FOUND` |
| `eval` / `invoke` 的 revision 过期 | `E_REVISION_STALE` |
| `derivedPatch` / `renderPatch` 的 `baseRevision` 不匹配 | `E_REVISION_STALE`（丢弃这两项，请求全量 render） |
| 需回值 effect / effect 不在末尾 | `E_EFFECT_NOT_TERMINAL` |
| 列表 key 重复 / 缺失 / 非数组 | `E_PAGE_NODE_INVALID` |
| `HostOutcome.error` | 原样透传其 code |

- **未声明处理器的已知系统事件被静默忽略**（Spec §5.1，l.605），不产生诊断；未知**事件类型**才产生诊断。D11 第 7 条讲的是事件投递时机，不是忽略规则。
- 根页面 `back`：运行时只置 `closed = true` 并卸载，**不返回错误**；operator 协议在协议层把根页 back 映射为 `E_PAGE_ROOT`（`ai_app_operator_protocol_v0.md:445`），两者不冲突，按 v0 约定随设计整体确认生效（Q7）。
- 错误文本与 `path:line`（P0-11 第 4 项）属于校验器 / 帧适配层，不在纯运行时内拼装。

---

## 11. 一致性语料

### 11.1 三份文件

| 文件 | 作用 |
|---|---|
| `docs/schemas/runtime-conformance.json` | v2 语料：`version: 2`、`description`、`status`、`decisions`、`cases[]`（78 例，含 4 条 `305b415a` 种子：规范化 JSON 后逐字段一致）；合入 main 时取代同路径的 v1 文件 |
| `docs/schemas/runtime-conformance.schema.json` | draft-07 格式 schema，`cases.minItems = 40`，约束事件词汇、`initial` / `mockResults` / `expect` 的全部字段 |
| `docs/ai_app_runtime_design.md` | 本文：语义、API、Q 清单、覆盖矩阵 |

与兄弟语料的分工：`binding-conformance.json` 约束表达式求值（P0-3，≥80 例）；`component-cases.json` 约束组件注册表；`test-cases.schema.json` 约束作者态 `tests/cases.json`。**本语料只约束运行时语义**，不重复测表达式函数。

### 11.2 双端执行协议（P0-6 / P0-8 / P0-10 共用）

```
for case in cases:
  (rt, init) = Runtime::new(config = case.initial, env = case.initial.env ?? frozen,
                            executor = MockExecutor(case.mockResults))
  # Dart 对应：rt = MiniAppRuntime(config=..., env=..., executor=...); init = rt.initOutput
  # init 是初始化 StepOutput（§2.3 / §3 第 4 步）：lifecycle = [P.onLoad, P.onShow]，
  # diagnostics 的 index = -1，effects = []，committed = false。
  # 必须先计入累计序列，否则 lifecycle / index=-1 的用例无法实现。
  acc_effects, acc_lifecycle, acc_errors = [], [], []
  acc_effects   += init.effects
  acc_lifecycle += init.lifecycle
  acc_errors    += init.diagnostics
  for (i, ev) in case.events.enumerate():
      out = rt.applyEvent(ev)
      if out.replayed:            # §8：重放事件不重新发出任何东西
          continue
      acc_effects   += out.effects
      acc_lifecycle += out.lifecycle
      acc_errors    += out.diagnostics
  result = ConformanceResult(
      snapshot = rt.snapshot(),
      effects = acc_effects, lifecycle = acc_lifecycle, errors = acc_errors)
  # expect 里出现的每个字段按结构化深比较；未出现的不检查
  assert result == case.expect (逐字段)
```

- 构造只执行一次，`init` 只累计一次；`init` 不算 commit、不推进 revision、不产生 effect。`events: []` 的用例（列表 key 展开 / 初始化诊断）只断言 `init` 的结果。幂等重放（§8）的 `StepOutput` 三个向量为空，runner 直接跳过，因此 `invoke-replay-does-not-reemit-effects` 只累计一次 toast。

- `ConformanceResult` 的定义见 §2.3：不要把「本事件的 `StepOutput.effects`」和「累计的 `expect.effects`」混为一谈；也不要漏掉初始化 `StepOutput`。

- 两端用**同一份文件**（P0-10 校验副本 hash），不允许「Rust 版语料」和「Dart 版语料」。
- 深比较规则：对象键无序；数字按 IEEE-754 double（`1` == `1.0`）；`undefined` → `null`；数组有序；字符串按 Unicode 码点。
- CI 校验命令示例（任一端）：

```sh
python3 -c 'import json,jsonschema; s=json.load(open("docs/schemas/runtime-conformance.schema.json")); d=json.load(open("docs/schemas/runtime-conformance.json")); jsonschema.Draft7Validator(s).validate(d); print(len(d["cases"]), "cases OK")'
```

### 11.3 语料自检（lint，JSON Schema 无法表达的部分）

1. `name` 唯一；`cases.length ≥ 40`；`cases[]` 全部通过 `runtime-conformance.schema.json`（draft-07）。
2. 每个 `invoke` / `eval` 的 `requestId` 在 `mockResults` 里有对应项；未被任何事件引用的 mock 项允许存在（用于证明「未消费」）。`initial.actions` / `initial.pages` 未声明时跳过动作 / 页面存在性检查。
3. `initial.tree` 里出现的每个 `$slot` 都在 `bindings` 里；`host` 槽位在 `derived` 里有初值；`renderPatch.nodes` 的每个键能在 `initial.tree` 里定位到节点 id / `$slot`。
4. `expect.errors[].index` ∈ `[-1, events.length)` 且按序递增；`-1` 只允许来自初始化 `initOutput`，上界 `events.length` 由本 lint 保证（schema 只能约束 `≥ -1`）。
5. 相邻事件不得依赖未注入的 `env.now` / `env.uuid`（语料 env 固定）。
6. `expect.keys` 与 `expect.nodeIds` 必须等长、各自无重复、逐个对应；`expect.lifecycle` 必须以 `<rootPage>.onLoad` / `<rootPage>.onShow` 开头（来自 `initOutput`）。
7. `expect.revisions` / `expect.states` 的键必须都是当前 `expect.stack` 内页面；pop 后不得含被卸载实例。
8. `expect.effects[]` 的每个 `call` 必须能溯源到对应 `mockResults.*.effects` 或 `initial.actions.*.steps`。
9. `decisionRefs` 必须存在于顶层 `decisions[].id`，且与同一用例的 `openQuestions` 不相交；`openQuestions` 不得含已裁决的 Q1 / Q3 / Q5。
10. 纯 `setData` 用例的 `expect.state` / `expect.revision` 必须能按 §4.1 浅合并 + §5「每事件一次提交」机械复算得到（当前 13 例全部一致）。

> 第 6–10 条是 JSON Schema 无法表达的跨字段 / 跨对象约束，**P0-10 的 CI 必须实现**；本任务已用同一份脚本跑过，0 问题。

### 11.4 覆盖矩阵（任务要求的全部规则 → 本文 → 语料）

| 规则 | 本文 | 语料标签 / 代表用例 |
|---|---|---|
| crate 命名与边界、executor trait | §1.1、§1.3、§1.4 | 整份语料都走注入 executor；代表用例 `invoke-statePatch-then-terminal-effect`（种子） |
| 输入（页面 JSON / state / 事件）、输出（state / 树 / derived / revision / effects / lifecycle） | §2、§3 | `render-tree`、`derived`、`revision`、`effects`、`lifecycle` |
| `setData` 浅合并 | §4.1 | `setData-*`：`setData-shallow-merge`（种子）、`setData-null-deletes-key`、`setData-dotted-key-is-literal` |
| `statePatch` 与本地输入的先后 | §4.3、§4.4 | `statepatch-race`：`statePatch-vs-local-input-same-key`、`statePatch-vs-local-input-other-key`、`invoke-output-*` |
| `revision` 递增 | §5 | `revision`：`invoke-statePatch-then-terminal-effect`（种子）、`revision-per-page-instance`、`revision-not-increased-by-errors-and-stale-request` |
| 导航栈 + `onLoad` / `onShow` / `onHide` / `onUnload` | §6 | `lifecycle`：`navigate-and-back`（种子）、`back-on-root-closes-app`、`navigate-twice-then-back-twice`、`onLoad-runs-once-per-mount` |
| 列表 `key` 稳定 | §7 | `list-key`：`list-reorder-keeps-node-ids`、`list-duplicate-key-rejected`、`list-numeric-key-stringified` |
| `request_id` 幂等 | §8 | `idempotency`：`invoke-replay-same-request-id`（种子）、`invoke-replay-does-not-reemit-effects`、`eval-replay-same-request-id` |
| effect 只能在末尾 / `E_EFFECT_NOT_TERMINAL` | §9 | `effect-terminality`：`effect-not-terminal-rejected`、`effect-value-returning-at-tail-still-rejected`、`effect-terminal-toast-allowed` |
| **Dart 镜像的对应 API**（`MiniAppRuntime` / `MiniAppHostExecutor` / `RuntimeSnapshot`） | §1.2、§1.4、§2.1、§11.2 | 整份语料即双端执行协议；代表用例 `setData-shallow-merge`（种子）、`invoke-statePatch-then-terminal-effect`（种子） |
| 未知事件诊断（附加覆盖） | §10 | `diagnostics`：`unknown-event-type-diagnostic`、`diagnostics-accumulate-in-event-order` |

> 表中除末行「未知事件诊断」为附加覆盖外，其余 10 行逐条对应玉简列出的规则；Dart 镜像 API 一行是本轮全局评审补入的（上一版遗漏）。

> 4 条种子以参考提交 `305b415a` 为准保留原名与结构化内容（规范化 JSON 后逐字段完全相同；v2 统一 2 空格缩进排版，**非逐字节原文**），语义不变，含 `setData-shallow-merge` 的 `revision: 2`；`main` 上后来的 v1 种子已被并行提交改成 0，本 v2 文件取代之，见 §12.3。4 条种子不带 `tags` / `openQuestions` / `decisionRefs`；新增用例全部带 `tags`，涉及**尚未裁决**语义的带 `openQuestions`，原 `openQuestions` 里的已裁决 Q 改带 `decisionRefs`（迁移标记，非全量依赖清单；改判时按 §11.3 lint 全局重算）。裁决记录见语料顶层 `decisions` 与本文 §12.0。

---

## 12. 语义裁决与未定 / 矛盾清单（设计已于 2026-11-26 确认）

### 12.0 用户裁决记录（2026-11-26）

问题卡 `53abecdf-a93b-4ee0-a3ca-bed153e9bdde` 的四问答复逐字记录如下；本设计与 v2 语料据此定稿：

| 问题 | 用户答复 | 对应 Q | 落定语义 |
|---|---|---|---|
| 是否确认设计并放行 P0-6 / P0-8 | 「确认，P0-6 / P0-8 可开工」 | — | 本文与 v2 语料是 P0-6（Rust 基准）/ P0-8（Dart 镜像）的实现基线；玉简第 3 项前置满足 |
| revision 口径 | 「以种子语料为准（每事件一次提交）」 | **Q5 = A** | 每事件一次 commit、无变化 / 重放 / 错误不 +1、per page instance、初始化不算 commit；本地 `setData` 照常推进 revision（§3 / §5） |
| `onHide` | 「正式加入 onHide（只在 push 触发）」 | **Q1 = A** | `onHide` 正式成为第四个生命周期钩子，仅 push 时发；pop / 关闭只发 `onUnload`（§6.2） |
| `effects` 形状 | 「{call,args}（与 steps、种子一致）」 | **Q3 = A** | `RuntimeEffect` 统一 `{call,args}`，与 `steps`、4 条种子一致（§0 / §2.1 / §9.2 / schema `effect`） |

三项裁决均采纳本文原有的 v0 约定 A，**裁决本身不要求任何用例期望值改动**；语料仅把 Q1 / Q3 / Q5 从 `openQuestions` 移入 `decisionRefs`，并在顶层 `decisions` / `status` 记录裁决与确认。本轮独立评审另为 1 例（`renderPatch-base-revision-mismatch-discarded`）在初始树与 `expect.tree` 补了 `id: n1` 以钉住「过期 patch 必须丢弃」，属评审修订、非裁决变更；详见 §11.3。裁决同时要求上游方案文档同步（Q5 → operator 协议 §6.2；Q1 → `page.schema.json` / Spec §4.2 / D18 第 5 条；Q3 → Spec §6.4 示例），**由方案文档维护者处理，本文不改**，已在玉简 report 中登记。**注意**：Q5 的同步尚未完成，且 `main` 上出现了方向相反的并发变更，见 §12.3。

### 12.1 语义表（Q1 / Q3 / Q5 已裁决，其余为实现基线）

> 下列条目**不自行拍板**。用户 2026-11-26 已确认本设计整体并放行 P0-6 / P0-8，因此各行的「v0 语料约定」即为实现基线；语料为可执行，在相关用例上标了 `openQuestions`（Q16–Q21 是跨文档 / 跨切面的矛盾，与用例的对应见每行末的「影响的用例标签」列）。后续若某条被改判，必须先同步改本文 §4–§10 与对应用例、重新通过 schema 校验，再调整实现。

| # | 依据 | 空白 / 冲突 | 选项 | v0 语料约定 | 影响的用例标签 |
|---|---|---|---|---|---|
| **Q1** | `page.schema.json:22-30`、Spec §4.2、D18 第 5 条 只有 `onLoad/onShow/onUnload`；`runtime-conformance.json` 种子要 `home.onHide` | `onHide` 未进 page schema / 规范；且 pop / 关闭时是否发 `onHide` 没写 | A 正式加入 `onHide` 并规定只在 push 发；B 删掉种子里的 `home.onHide`；C 改为前后台事件 `app.pause` | ✅ **已裁决 A**：push 发 `onHide`，pop / 关闭只发 `onUnload`；上游三处文档待补字段（§12.2） | `lifecycle` |
| **Q2** | D24 第 3 条「写在 `steps` 中间」、Spec §6.1「写在 `steps` 中」、Spec §11.2、D15 / Spec §6.5 仍把 `ui.modal` 列为「尾部可选通知」；Spec §12.2 示例 `ui.back` 后还跟 `ui.toast` | `E_EFFECT_NOT_TERMINAL` 的码名说「非末尾」，描述却把「回值 effect 写在任意位置」也归进去；「中间」vs「任意位置」矛盾；末尾是否只允许一个 effect、多个 effect 的顺序未定 | A 一个码覆盖两种 + 允许末尾连续多个；B 拆两个码；C 末尾只允许单个 effect | A | `effect-terminality` |
| **Q3** | Spec §6.4 示例 `{"type":"toast","text":...}` vs 种子语料 `{"call":"ui.toast","args":{...}}` | `effects` 的线协议形状未统一 | A 统一 `{call,args}`；B 统一 `{type,...}` | ✅ **已裁决 A**（与 steps、种子一致）；Spec §6.4 示例待修订 | `effects` |
| **Q4** | D1 / D18 第 1 条 / Spec §6.4 | `statePatch` 到达时与在途本地 `setData` 谁赢；是否按请求发出时的 `base_state` rebase | A 主机按 key 覆盖（不丢其它本地字段）；B 本地输入优先；C rebase 到 base_state | A | `statepatch-race` |
| **Q5** | D18 第 2 条（`305b415a` 版本）只说「单调递增」；Spec §11.2 / §1.6 示例 `revision: 7`；**operator 协议 §6.2（约 l.391）明确写「主机只在下发 `derivedPatch` / `renderPatch` 时推进 revision」，与种子语料「两次本地 `setData` → revision 2」直接冲突** | 什么算一次递增；无变化事件 / 幂等重放是否 +1；初始化 / onLoad 是否算；per page instance 还是 per app session；本地 setData 到底推不推进主机 revision | A 每事件一次 commit、无变化不 +1、per instance；B 每个 patch 字段 +1；C per app session；D 只有主机下发 patch 才推进 | ✅ **已裁决 A**：以种子语料为准，每事件一次提交；需同步修订 operator 协议 §6.2（§12.2） | `revision` |
| **Q6** | D24 第 3 条「导航栈属主机无头运行时」、Spec §6.5 / §12.2、operator 协议 §6.5 `navigate` 等价用户跳转 | 导航类 effect 由运行时改栈还是只交给 App；effect 与 statePatch 的先后；连续多个 effect 是否原子 | A 运行时按顺序改栈；B 只透传，App 改栈并回 `app_result` | A | `effects`、`lifecycle` |
| **Q7** | D18 第 5 条「根页 back 关闭应用」、Spec §11.2 `E_PAGE_ROOT`、operator 协议 `:445` | 关闭时 lifecycle 是 `onUnload` 还是 `onHide+onUnload`；是否返回 `E_PAGE_ROOT` 错误 | A 运行时只置 `closed`、发 `onUnload`，协议层映射 `E_PAGE_ROOT`；B 运行时直接报错 | A | `lifecycle` |
| **Q8** | D18 第 3–4 条、D15 第 5 条 | 幂等账本放运行时纯状态还是主机 executor；作用域 app session / page session；10 分钟窗口由谁计时；相同 id 不同参数怎么处理 | A 运行时 app session 账本 + 调用方 `gcRequests(now)`；B 全放主机 | A，且冲突重放静默返回首次结果 | `idempotency` |
| **Q9** | Spec §4.5（l.499）/ operator 协议 §5.2（l.268）「主机生成不透明 id，Agent 不能自行拼」；同处「由 `key` 派生」；**`page.schema.json:214` 的 `key` 是可选字段，而 D6 第 6 条（l.207）/ Spec §4.5（l.498）要求列表项根节点必须有 `key`，Spec §4.1 示例却没写** | node_id 是否需要确定性共享算法；`key` 是否必填；嵌套列表 / 冲突 / 完整展开树是否进 conformance | A 写死 `base64(key)` 用于 conformance，协议仍视为不透明，`key` 必填；B 主机下发 id，Dart 只比对 | A（并需把 `key` 改为必填） | `list-key` |
| **Q10** | Spec §11.2 无 `E_EVENT_*` | 未知事件类型用什么错误码；未声明的已知系统事件是否该静默 | A 复用 `E_INPUT_INVALID`；B 新增 `E_EVENT_UNKNOWN`；C 静默忽略 | A + 已知系统事件静默忽略 | `diagnostics` |
| **Q11** | Spec §6.4 只有一句「按 revision 与节点 id / `$slot` 定位」；RFC §6.3 `app_result` 示例只带 `result` / `derivedPatch` / `renderPatch`；任何文档都没有 `baseRevision` 字段 | `renderPatch` 的 JSON 结构没有 schema；`derivedPatch` / `renderPatch` 的 base revision 由谁校验、字段叫什么 | A 本文定义 `{baseRevision, nodes}` + `HostOutcome.baseRevision`，运行时校验；B 另起 schema 并只由 executor 校验 | A | `render-tree`、`derived` |
| **Q12** | Spec §1.3（l.45）/ D18 第 6 条（l.736）禁用 `env.uuid` 于 `local` 槽位；D2 第 4 条 / D10 第 9 条定义 `env` 注入与冻结；示例 `add_todo.json` 在 step 与 output 里都用 `env.uuid` | `env.now` / `env.uuid` 由谁注入纯运行时；冻结边界（页面加载 / onLoad / eval / 动作 / output）在哪；一次动作内冻结一个 UUID 时如何生成多条记录的 id | A 构造时注入冻结 `RuntimeEnv`，语料固定；B 每事件注入；C 允许每步生成新 uuid | A（语料不涉及 uuid 生成） | `render-tree` |
| **Q13** | D24 第 4 条「从 `crates/flow/src/expr.rs` 抽出独立 crate」 | P0-5 的表达式 crate 名字未定，本文暂用 `shepaw-app-expr` / `shepaw-app-runtime` | 以 P0-5 最终定名为准 | 暂用本文命名 | 无（不影响语料） |
| **Q14** | D18 第 2 条「过期 App 重新 render 后再试」 vs D15「超时只能用同一 `requestId` 重试」 | stale 之后重试是否复用同一 `requestId`（会命中幂等缓存拿到旧结果） | A stale 不记入账本，重试换新 id；B 复用 id 并先清账本 | A（stale 事件不进 `requestLog`） | `revision`、`diagnostics` |
| **Q15** | Spec §6.4「动作 `output` 默认合并到页面 `state`」；Spec §6.2 说 `output` 是 JSON Schema，而 `add_todo.json` 的 `output` 是表达式映射；`action.schema.json` 没有动作结果 / `statePatch` 的定义 | `output` 一词被复用（schema 与表达式映射）；operator 的 `invoke(action_id)` 是否同样把 `output` 合并进 state；agent / flow 输出的合并规则 | A 只有页面事件引用时合并；B 所有 invoke 都合并；C 结果对象与动作定义拆名 | A | `statepatch-race` |
| **Q16** | RFC §6.3 / D18 / D15 用 `request_id`，Spec §9 / 语料 / `examples/todo/tests/cases.json` 用 `requestId`；RFC §7.1 只有 `app_operator_results` 表，没有通用 `invoke` 幂等账本 | 内部与线协议字段名分裂；账本落哪张表 / 哪个 scope；10 分钟 TTL 从「首次收到」还是「执行完成」起算；过期后行为 | A 内部 camelCase + 线协议 snake_case（§1.1 的适配层），账本在运行时纯状态；B 全用 snake_case；C 账本落 SQLite | A | `idempotency` |
| **Q17** | Spec §6.4 结果 `{ok,data,statePatch,derivedPatch,effects}`（无 revision）；RFC §6.3 `app_result` 只有 `result` / `derivedPatch` / `renderPatch`（正文又说可带 `statePatch`）；D18 要求每次下发都带 revision | 三份结果信封互相不一致；没有动作结果 / effect 的 JSON Schema；`statePatch` 是否算 `result` 的一部分 | A 统一 Spec §6.4 信封并补 `revision` / `baseRevision` + 起一份 result schema；B 统一 RFC §6.3 | A（语料 `HostOutcome` 即 A 的投影） | `statepatch`、`derived`、`effects` |
| **Q18** | D24 第 3 条称 toast/navigate/back/**copy**「不返回值」，Spec §6.5 却给这些都定义了 `{ok:true}`；`copy` 不是契约表里的 call；`ui.share` 有 capability 但没进 D24 回值清单；`events.emit` 未分类；D24 第 16 条与 Spec §6.5 契约表（l.782 / l.785）/ §7.1 能力矩阵（l.827–839）的 capability 声明要求冲突；Spec §6.1（l.661）反而已采纳 D24 第 16 条 | 「不回值」到底指什么；effect 白名单以哪张表为准；哪些 call 免声明 capability | A 按「是否需要 App 回结构化结果给后续步骤」重新分两类并修订 §6.5 / §7.1；B 按 call 名硬编码白名单 | 本文 §9.1 的清单（从严） | `effect-terminality`、`effects` |
| **Q19** | D18 第 1 条「`null` 删除该 key」；D15 第 1 条 / Spec §6.4「显式 `statePatch: null`」用来清空字段 | 顶层 `statePatch` 本身为 `null` 时是「删所有 key」「非法」还是「空 patch」；与 patch 内某 key 为 `null` 的语义冲突 | A 顶层 null 视为空 patch / 非法（语料 schema 只允许 object）；B 视为删除全部 key | A（语料不出现顶层 null） | `statepatch` |
| **Q20** | D24 第 12 / 17 条把离线队列后移、Spec §6 说 `offline` 字段不生效，但 `add_todo.json` 仍是 `offline:"queue"`、`tests/cases.json` 仍在跑离线重放；D24 第 16 条与 Spec §6.5 / §7.1 的 capability 清单冲突（§6.1 已采纳该条） | 示例与回归用例要不要随范围收敛一起改；`state.*` 调用在 §6.5 契约表里根本不存在 | 交方案文档维护者处理，本设计不涉及离线 / 授权 | 不覆盖离线与授权语义 | 无 |
| **Q21** | D18 第 5 条「params 合并进 `data`」+ Spec §1.4「`data` 初始化 `state`」，但没有 `data → state` 的转换规则；D2 求值流程发完整 `stateSnapshot`，D18 第 7 条只发被引用的 state 子集；D18 第 5 条没有栈深上限 / 重复入栈规则 | params 覆盖已挂载页面时怎么处理；栈深上限；`invoke` 到底上传多少 state | A 新实例从 `data` + params 初始化，返回已挂载页不改；`invoke` 发引用子集；栈深不设硬上限（Phase 0）；B 复用已挂载实例并覆盖 params | A | `lifecycle`、`navigation` |

### 12.2 需要报告、但不需要在本文拍板的其它不一致

以下都是方案文档（已在 `main` 的 `fff2ddf8`）内**文档与文档 / 文档与示例**的不一致，按玉简约定「先在本玉简里报告，不要自行改方案」，已在玉简 `8e5fa846` 的三轮 report（含 2026-11-26 21:06 本轮）中登记：

1. **revision 口径（Q5 已裁决 = 以种子语料为准）**：`305b415a` 的种子语料（本地 `setData` 推进 revision）与 operator 协议 §6.2（只有 `derivedPatch` / `renderPatch` 推进）直接矛盾。**裁决后 P0-6 / P0-8 按本文 §5 实现**；operator 协议 §6.2（及 l.555 对 `applied` 的复述）需由方案文档维护者修订 —— 见 §12.0 / §12.3。
2. **`onHide`（Q1 已裁决 = 正式加入、只在 push 触发）**：种子语料要求，但 `page.schema.json` / Spec §4.2 / D18 第 5 条都没有。**裁决后 P0-6 / P0-8 按本文 §6.2 实现**；三处方案文档需补 `onHide` 字段 —— 见 §12.0。
3. **`effects` 形状（Q3 已裁决 = `{call,args}`）**：Spec §6.4 `{type,text}` vs 种子语料 `{call,args}`。**裁决后按本文 §9.2 与 schema `effect` 实现**；Spec §6.4 示例需修订 —— 见 §12.0。
4. **`key` 可选 vs 必填**：`page.schema.json` 可选，D6 第 6 条 / Spec §4.5 必填，Spec §4.1 示例没写 —— 见 Q9。
5. **根页 `back`**：Spec §6.5 / D15 返回 `{closed:true}`，Spec §11.2 `E_PAGE_ROOT` 与 operator 协议 §6.5 说是错误 —— 见 Q7。
6. **`ui.modal`**：D15 / Spec §6.5 允许作尾部通知，Spec §6.1 / §11.2 全面禁止 —— 见 Q2 / Q18。
7. **动作结果信封**：Spec §6.4、RFC §6.3、D18 三处字段不一致，且都没有 `baseRevision` —— 见 Q11 / Q17。
8. **`requestId` / `request_id`**：跨文档命名分裂 —— 见 Q16。
9. **离线示例**：范围已后移，示例与回归用例仍在跑 —— 见 Q20。
10. **`ui.*` / `events.emit` / `state.*` 权限声明**：D24 第 16 条与 Spec §6.5 契约表 / §7.1 能力矩阵冲突（Spec §6.1 l.661 已采纳该条）—— 见 Q18 / Q20。

**另外两类需要用户知晓、但不是语义拍板的事：**

- **分支坐标**：本任务基于 App `main` 的 `23e70d7e` 开 worktree（与 P0-1 一致），4 条种子取自当时的 `worktree-ai-app-platform-rfc` 分支 `305b415a`。**2026-11-26 20:28 并行提交 `fff2ddf8` 已把整套方案文档（含 v1 种子 `docs/schemas/runtime-conformance.json`）合入 main；22:59 的 `45d7d0de` 又合入 P0-1 的 `app-frame.schema.json`（此后 main 继续前进，本文不绑定某个具体 HEAD，冲突判定以文件路径与 §12.3 的语义清单为准）**。两分支合流时 `runtime-conformance.json` 必然撞车，**须以本任务的 v2 文件为准**（详见 §12.3）。本文未动那些分支。
- **范围**：本文只做设计 + 语料；`app-runtime` crate、Dart 镜像、CI 接入分别是 P0-6 / P0-8 / P0-10 的工作。

### 12.3 并发上游变更登记（2026-11-26 20:28 起，**与 Q5 裁决冲突，待方案文档维护者处理**）

本任务裁决作出后，另一个 agent 在共用 App 仓库并行提交了两笔与本裁决方向相反的改动（**本任务未参与、未修改**）：

| 提交 | 时间（+08） | 分支 | 内容 |
|---|---|---|---|
| `fad64e5f` | 20:27:57 | `worktree-ai-app-platform-rfc` | `docs: Q5 收口——revision 只由主机 patch 递增，observe 幂等改按 observation_id` |
| `fff2ddf8` | 20:28:34 | `main` | `docs: 合入 AI 应用平台方案文档（D1–D24、RFC、Spec、operator 协议、schema 与示例）` |
| `45d7d0de` | 22:59:01 | `main` | `Merge branch 'worktree-p0-1-app-frames-app' into main`（合入 `app-frame.schema.json`，与本任务无文件冲突；此后 main 继续前进，不影响本节结论） |

具体冲突点（`fad64e5f` 共改 5 个文件，逐项列出）：

1. `ai_app_decisions.md` 新增 **D24 第 20 条**「revision 的唯一推进方是主机（Q5 收口）」，明确「以 operator 协议 §6.2 为准」，即 Q5 的**选项 D**；而用户 2026-11-26 的裁决是 **选项 A**「以种子语料为准（每事件一次提交）」。D24 第 20 条还要求「任何按本地输入递增 revision 的既有派生用例须同步修正期望值」，与本文 §5 / 78 例语料整体相反。
2. `ai_app_decisions.md` **改写 D18 第 2 条**（l.722）：从「主机每次下发 patch 都带 revision」改成「只有主机会递增它；App 本地 `setData` / `setValue` / `fill` 只改 `state`，不递增」。
3. `ai_app_spec_v0.md` **§1.6（l.148）**（不是 §1.5）改为「`revision` 只由主机下发 patch 时递增，本地 `setData` 不递增」，并把依据改为「D18 / D24 第 20 条」；`305b415a` 版本此处无该句。
4. `ai_app_platform_rfc.md` §10.4（l.1106）加入「仅主机下发 `render` / `derivedPatch` / `renderPatch` 时递增，本地 `setData` 不递增（D24 第 20 条）」；`ai_app_operator_protocol_v0.md` **只改了 l.202**：把 `observe` 幂等改按 `observation_id`，并复述「同一 revision 允许内容不同的新观察」。**§6.2（l.391）与 l.555 在 `305b415a` 时就已写「主机只在下发 derivedPatch / renderPatch 时推进 revision」，本次提交未改动**，属既有矛盾。
5. `docs/schemas/runtime-conformance.json`（v1 种子）的 `setData-shallow-merge.expect.revision` 由 **2 改为 0**，`description` 加入「revision 初值为 0，且只有主机下发 render / derivedPatch / renderPatch（含动作结果的 statePatch）时才递增；本地 setData / setValue / fill 只改 state，不递增 revision」。

**合入 main 后的优先级声明（给 P0-6 / P0-8）**：`main` 上的 D24 第 20 条 / D18 第 2 条 / Spec §1.6 / RFC §10.4 / operator 协议 §6.2 与 l.202 在方案文档维护者同步之前，对 **Q1 / Q3 / Q5 三项用户裁决**一律**非规范性文本**；本文 §1–§11 与 `runtime-conformance.json` v2 是唯一实现基线。另需维护者补两处登记：Spec 头部（l.6–8）的 JSON Schema 清单应加入 `runtime-conformance.schema.json`，一致性用例清单应加入扩充后的 `runtime-conformance.json`；`docs/schemas/app-frame.schema.json` 已于 22:59 随 `45d7d0de` 合入 main，其上 `request_id` / `statePatch` 的命名与 §1.1 的适配规则一致。

**处理原则（不在本文自行拍板）**：

- **P0-6（Rust 基准）/ P0-8（Dart 镜像）以用户的 Q5 裁决 A 为准**，即本文 §3 / §5 与 `docs/schemas/runtime-conformance.json` v2 的 78 例；用户是本玉简的验收人，其裁决优先于并行提交的方案文档。
- 本任务按玉简约定「文档和代码不一致时先报告，不要自行改方案」，**不改** `main` / `worktree-ai-app-platform-rfc` 上的任何方案文档，也不**反向**修改 v2 语料去迁就选项 D。
- 需要用户 / 方案文档维护者决定如何消除该分叉：要么把 `main` 上的 D24 第 20 条 / D18 第 2 条 / Spec §1.6 / RFC §10.4 / operator 协议 / v1 种子改回选项 A，要么明确撤销用户裁决（若撤销，须同时改本文 §3 / §5、78 例语料并重跑 schema 校验）。已在玉简 `8e5fa846` 的本轮 report 中登记。
- **合流提醒**：`main` 现在也有 `docs/schemas/runtime-conformance.json`（v1、4 例、`revision: 0`）。本分支同名文件是 v2、78 例。合入 main 时**必须以本分支的 v2 文件为准**，否则语料会被回退成 4 例且 revision 口径与裁决相反。

---

## 13. 验收映射

| 玉简 checklist | 交付物 | 自检 |
|---|---|---|
| `1e68a7e5` 设计文档覆盖全部规则 | §1–§10 + §11.4 覆盖矩阵（含 Dart 镜像 API 行） | 10 条要求规则逐条有章节与用例标签，另有 1 条附加覆盖 |
| `50564a04` runtime-conformance ≥40 例且通过自己的 schema | `runtime-conformance.json`（≥40 例，含 4 条种子）+ `runtime-conformance.schema.json`（`minItems: 40`） | `jsonschema.Draft7Validator` 全量校验 + §11.3 lint |
| `86f46a23` 用户 / 评审确认后 P0-6 / P0-8 才能开工 | §12.0 裁决记录 + 本设计 | ✅ **2026-11-26 用户已确认**（问题卡四问）；前置满足，P0-6 / P0-8 可开工；Agent 不代为确认，仅登记用户答复 |

**P0-6 / P0-8 开工前置已满足**（2026-11-26 用户确认；Q1 / Q3 / Q5 已裁决 A；其余 §12.1 的 v0 约定为实现基线）。实现以本文 §1–§11 与 `runtime-conformance.json` v2（78 例）为准；后续若任一 v0 约定被改判，必须先同步修改 `runtime-conformance.json` 的相应用例并重新通过 schema 校验，再调整实现。**开工前请先看 §12.3**：`main` 上的并行方案文档当前写的是 Q5 的相反口径，不要照那份文档实现 revision。

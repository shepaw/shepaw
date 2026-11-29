# Shepaw AI 应用规范 v0

> 状态：Draft v0.8（对齐决策 D1–D23）
> 日期：2026-11-25
> 配套：`docs/ai_app_platform_rfc.md`、`docs/ai_app_decisions.md`、`docs/ai_app_capability_matrix.md`
> JSON Schema：`docs/schemas/app.schema.json`、`docs/schemas/page.schema.json`、`docs/schemas/action.schema.json`、`docs/schemas/test-cases.schema.json`
> 操作协议：`docs/ai_app_operator_protocol_v0.md`；观察/动作/结果/确认 schema 见 `docs/schemas/operator-*.schema.json`
> 一致性用例：`docs/schemas/binding-conformance.json`、`docs/schemas/component-cases.json`

本规范定义“惜宝能写、手机能跑”的应用包。目标是让 AI 用少量结构化文件表达绝大多数应用，并由主机做校验、渲染、测试、发布。

---

## 1. 约定

### 1.1 文件格式

- 所有结构化文件为 UTF-8 JSON，不允许注释、尾逗号。
- 文本内容用 Markdown（`prompts/system.md`）。
- 图片、字体等二进制放 `assets/`。

### 1.2 命名

- 应用 id：所有应用统一使用反向域名，`^[a-z][a-z0-9]*(\.[a-z][a-z0-9-]*)+$`，发布后不可变；公开分发下由首次发布的 channel 账号持有，转让需旧密钥签署声明（决策 D3）。系统应用使用 Shepaw 保留的 `com.shepaw.*` 命名空间（如 `com.shepaw.flow`），不能发布到 channel（决策 D20）。
- 页面/动作名：`^[a-z][a-zA-Z0-9_]*$`。
- 文件路径：包内相对路径，禁止 `..`、绝对路径（含 Windows 盘符 / 反斜杠）、符号链接与硬链接；发布时按 §3.4 做 realpath 前缀校验。

### 1.3 绑定表达式

页面和动作里用 `${...}` 读取数据：

```json
{ "type": "text", "text": "共 ${len(state.todos)} 项" }
```

`len(state.todos)` 只依赖本地 `state`，是一个 `local` 槽位，由 App 的受限纯求值器计算；如果表达式引用了主机数据（`storage.*`、`pouch.*` 等），则是 `host` 槽位，只能由主机算好并在 `derived` / `derivedPatch` 中下发。

- 只支持路径、字面量、有限运算符和纯函数。
- 不执行任意代码。
- **求值模型（决策 D2、D10）**：主机把页面编译为 `tree + bindings`。`path` 槽位由 App 直接替换；`local` 槽位是只依赖本地上下文的纯表达式，由 App 的受限求值器计算；`host` 槽位由主机求值并在 `derivedPatch` 中下发。App 不执行任意代码、不访问主机数据。
- **派生值**：页面加载返回 `tree` + `bindings` + `derived`；动作返回 `statePatch` / `derivedPatch` / `renderPatch`。本地 `setData` 后，App 重算 deps 命中的 `local` 槽位，并把命中的 `host` 槽位标记为 stale，防抖发送 `op: eval`。
- 事件对象通过 `event` 访问（如 `${event.text}`）。
- 动作入参通过 `input` 访问。
- 非确定性值由主机以 `env` 注入：`env.now`（ISO-8601）、`env.uuid`、`env.timezone`（IANA 名称）；一次页面加载或动作调用内冻结。函数白名单里不再有 `now()` / `uuid()`。
- `env.uuid` **禁止**出现在 `local` 槽位（列表项会共享同一个冻结值）；需要在动作里生成并写回。`env.now` / `env.timezone` 可在 `local` 槽位读取。
- `len(string)` 按 Unicode 码点计数；`==` / `!=` 只接受标量，对象/数组比较返回 `E_BINDING_TYPE`。

**支持的语法：**

| 类别 | 示例 |
|---|---|
| 路径 | `${state.user.name}`、`${input.text}` |
| 字面量 | `${true}`、`${42}`、`${'hi'}` |
| 运算 | `${a + b}`、`${a > 0}`、`${!done}`、`${a && b}` |
| 三元 | `${done ? '已完成' : '进行中'}` |
| 空值合并 | `${state.name ?? '未命名'}` |
| 数组/对象 | `${[1, 2]}`、`${{ done: false }}` |
| 数组展开 | `${[...items, newItem]}` |
| 函数 | `${len(items)}`、`${sum(items, 'amount')}`、`${format(state.createdAt, 'YYYY-MM')}` |

**纯函数白名单：**

`len` `count` `sum` `avg` `min` `max` `join` `split` `upper` `lower` `trim` `format` `date` `groupBy` `sortBy` `filter` `map` `without` `concat` `default` `coalesce` `round` `abs`

> `map` / `filter` / `without` 的回调用受限形式：`${map(items, 'name')}`、`${filter(items, 'done', false)}`、`${without(items, 'id', input.id)}`，不引入 lambda。

**运算规则（消除歧义）：**

| 规则 | 说明 |
|---|---|
| `+ - * /` | 仅数字；任一操作数不是数字 → `E_BINDING_TYPE` |
| 字符串拼接 | 用 `concat(a, b, ...)`，不用 `+`；数字按十进制转字符串 |
| `== !=` | 严格相等，不做类型转换；只接受标量，对象/数组返回 `E_BINDING_TYPE` |
| `< > <= >=` | 同类型（数字或字符串）比较 |
| `&& \|\| !` | 仅布尔；不做 truthy 转换 |
| `??` | 只对 `null` / `undefined` 生效；空字符串、0、false 不触发 |
| 缺失路径 | 求值为 `undefined`；传输时规范化为 `null`；渲染为空字符串 |

**函数签名（v0）：**

| 函数 | 签名 | 说明 |
|---|---|---|
| `len` / `count` | `len(array\|string)` | 长度；字符串按 Unicode 码点 |
| `sum` / `avg` / `min` / `max` | `f(array, field?)` | 只处理数字；`null` / `undefined` 跳过，其他类型报 `E_BINDING_TYPE` |
| `join` | `join(array, sep)` | 字符串数组拼接 |
| `split` | `split(string, sep)` | |
| `upper` / `lower` / `trim` | `f(string)` | |
| `format` | `format(isoString\|ms, pattern)` | 支持 `YYYY MM DD HH mm ss`；按 `env.timezone` 解释 |
| `date` | `date(isoString)` | 返回毫秒时间戳 |
| `groupBy` | `groupBy(array, field, valueField?)` | 按 `field` 分组，返回 `[{key,value}]`；给 `valueField` 时求和，否则计数 |
| `sortBy` | `sortBy(array, field, 'asc'\|'desc')` | 稳定排序；`null` 排最后 |
| `filter` | `filter(array, field, value)` | 严格相等 |
| `map` | `map(array, field)` | 取字段 |
| `without` | `without(array, field, value)` | 移除匹配项 |
| `concat` | `concat(a, b, ...)` | 字符串拼接；数字转十进制字符串；数组拼接 |
| `default` / `coalesce` | `f(value, fallback)` / `f(a, b, ...)` | `default` 只处理 `undefined`，`coalesce` 处理 `null` / `undefined` |
| `round` / `abs` | `f(number, digits?)` / `f(number)` | |

**字符串插值与字符串化（P0-3 补齐；D24 第 5 条）：**

字符串类型的属性（如 `text`）可以写带槽位的模板（`"共 ${len(state.todos)} 项"`），一个模板可含多个 `${...}`，也可以整条只有一个槽位。编译 / 求值时把模板拆成字面文本与槽位，逐槽位求值后按下表转成字符串，再按出现顺序与字面文本拼接；整条模板的结果类型恒为 `string`。作为**值**使用的单个 `${...}`（例如 `visible: ${state.show}`、`items: ${state.todos}`）一律保留原类型，不做字符串化；是否有槽位之外的字面文本，决定它是模板还是值。`concat(...)` 的标量参数使用同一套字符串化规则，数组参数仍按函数签名表做数组拼接。

| 槽位求值结果 | 转字符串 |
|---|---|
| 字符串 | 原样，不转义、不裁剪 |
| 数字 | 最短往返十进制文本；去掉无意义的 `.0`（`42.0` → `"42"`）；不使用科学计数法 |
| 布尔 | `true` → `"true"`，`false` → `"false"`（小写） |
| `null` / `undefined`（含缺失路径） | 空字符串 `""`（与「渲染为空字符串」一致） |
| 数组 / 对象 | `E_BINDING_TYPE`；不做 JSON 序列化、不做 truthy 转换 |

- 转换发生在槽内求值之后：`${state.a + state.b}`、`${len(state.items)}`、`${state.name ?? '未命名'}` 都先求值再转换；`0.1 + 0.2` 插值得到 `"0.30000000000000004"`（IEEE-754 double，D18 第 10 条）。
- `Infinity` / `NaN` 不是合法 JSON 数字，按下面的「边界与错误」返回 `E_BINDING_TYPE`。
- 模板不允许嵌套 `${...}`；含字面 `${` 的模板不在 v0 支持范围，校验器报 `E_BINDING_INVALID`。
- 语料表示：`template: true` 的用例按「字符串类型属性」求值（即走上面的字符串化规则，`expect` 必须是字符串或 `expectError`）；其余用例是作为值使用的单个 `${...}`，`expect` 保留原类型。

**边界与错误（P0-3 补齐）：**

| 场景 | 结果 |
|---|---|
| 非数字（含 `null` / 布尔 / 字符串 / 数组 / 对象）参与 `+ - * /` | `E_BINDING_TYPE` |
| `/` 的除数为 0，或算术结果非有限数（`±Infinity` / `NaN`） | `E_BINDING_TYPE`（JSON 数字不能表示无穷 / NaN） |
| `&&` / `\|\|` / `!` 的操作数不是布尔；`==` / `!=` 比较对象 / 数组；`< > <= >=` 两侧类型不同 | `E_BINDING_TYPE` |
| 字符串函数（`upper` / `lower` / `trim` / `split` / `join` / `len`）的实参不是签名允许的类型；`join` 数组含非字符串；`sum` / `avg` / `min` / `max` 遇非数字字段 | `E_BINDING_TYPE` |
| 函数实参超出值域：`round` 的 `digits` 不是 0–100 的整数、`sortBy` 的方向不是 `asc` / `desc`、`date` / `format` 的时间或 pattern 不合法 | `E_BINDING_TYPE` |
| 未知函数（含已从白名单移除的 `now()` / `uuid()`）、参数个数不符、语法错误、未知根变量 | `E_BINDING_INVALID` |
| `local` 槽位引用 `host.*`，或读取 `env.uuid`（D10 第 9 条） | `E_BINDING_INVALID`（作用域越界） |
| 超过任一求值上限（表达式 >4KB / AST >256 节点 / 求值步数 >10k） | `E_BINDING_INVALID` |
| 缺失对象字段 / 路径不存在（根变量合法） | `undefined` → 规范化 `null`（渲染时为空字符串），不报错 |

- 合法根变量：`state` / `item` / `event` / `input` / `env` / `app` / `user`；`host.*` 只允许 `host` 槽位。
- `len(null)` / `len(undefined)`、`upper(null)` 等一律 `E_BINDING_TYPE`，**不**沿用旧 flow 求值器的 `len(null) = 0` / null 当 0 的宽松语义（D24 第 4 条要抽出 `crates/flow/src/expr.rs`，但新 `local` / `host` 求值器按本规范实现）。
- 求值步数 = AST 节点求值次数 + 函数 / 数组展开遍历或产出的元素数（每元素 1 步）。语料可选 `limits: {maxSteps, maxAstNodes, maxExprBytes}` 在单条用例上收紧上限，以便不构造巨型表达式就能测上限；求值器的默认上限（10k / 256 / 4096）不变。`maxAstNodes` 按编译出的 AST 节点数计，`maxExprBytes` 按 `expr` 字符串的 UTF-8 字节数计（含 `${}` 与模板字面文本）。
- 错误码完整清单见 §11.2；`expectError` 只断言错误码，不断言 message / path。

**函数补充规则（P0-3 补齐）：**

- `round(x, digits?)`：`digits` 缺省 0，必须是 0–100 的整数；按 half-away-from-zero 四舍五入（`round(-1.5) = -2`），结果仍是数字。
- `date(iso)` 返回 UTC 毫秒时间戳；`format` 接受 ISO 串或毫秒时间戳，按 `env.timezone` 解释，缺省按 `UTC`（v3 的 `env-now` 只取年月，不受时区影响）；涉及时分秒的语料用例显式给 `env.timezone`。
- `groupBy` 的分组按 `key` 首次出现顺序；`sortBy` 的 `null` 在 `asc` / `desc` 下都排最后；`map` 取不到字段时该项为 `null`；`filter` / `without` 用严格相等，不做类型转换。
- `default` 只对 `undefined` 生效、`coalesce` 对 `null` / `undefined` 生效；`0` / `false` / `""` 都不触发，与 `??` 一致。

### 1.4 状态

- `state`：页面级视图状态，页面 `data` 初始化（其中的表达式由主机求值后下发），只保存在 App；动作需要时作为 `input` 传入。
- 持久化数据走 `storage` / `pouch`，由主机执行；动作返回 `statePatch` 更新 `state`。
- `app`：应用级只读信息（`id`、`name`、`version`）。
- `user`：当前用户展示信息（`id`、`name`），不含敏感字段。
- `env`：`platform`、`locale`、`theme`、`timezone`、`now`、`uuid`；后三者由主机注入，一次页面加载/动作调用内冻结。
- `host`：仅用于 `host` 槽位的只读命名空间（`host.storage.*` / `host.pouch.*` / `host.app.*`），由主机求值，App 不可见；所需权限必须在 manifest 声明。
- `item`：只存在于列表项模板；动作在 item 内触发时由 App 先解析进 `input`，主机不接收 item 上下文。

### 1.5 一致性契约

主机与 App 的求值一致性由 `docs/schemas/binding-conformance.json` 约束：每条用例包含表达式、上下文、期望值和 `scope`（`local` / `host`），用例形状由 `docs/schemas/binding-conformance.schema.json` 校验（≥80 例、`template` 文本模板用例、`limits` 上限用例）。App CI 跑 `local`，主机 CI 跑全部。**Phase 0 退出条件**（D24 第 5 条）：至少 80 例，覆盖全部白名单函数、空值与类型边界、字符串插值里数字 / 布尔 / `null` 转字符串的规则（规则明文见 §1.3）。另有 `docs/schemas/runtime-conformance.json` 约束页面运行时语义（同一事件序列在两端产生相同的 state、渲染树和 revision），以主机 Rust 运行时为基准实现（D24 第 4 条）。

组件语义校验由 `docs/schemas/component-cases.json` 约束：主机 `componentRegistry` 与 App renderer 对同一节点必须给出相同的接受/拒绝结果。

### 1.6 渲染树与派生值（决策 D10）

页面加载时，主机把作者写的 `${...}` 编译成运行时渲染树：

```json
{
  "page": "home",
  "revision": 7,
  "tree": {
    "type": "column",
    "children": [
      { "type": "text", "text": { "$slot": "s1" } },
      { "type": "list", "items": { "$slot": "s2" }, "item": { "type": "text", "text": { "$slot": "s3" } } }
    ]
  },
  "bindings": {
    "s1": { "kind": "local", "expr": "concat('共 ', len(state.todos), ' 项')", "deps": ["state.todos"], "type": "string" },
    "s2": { "kind": "path", "expr": "state.todos", "deps": ["state.todos"], "type": "array" },
    "s3": { "kind": "local", "expr": "item.done ? '完成' : '待办'", "deps": ["item.done"], "type": "string" },
    "s4": { "kind": "host", "expr": "sum(host.storage.todos, 'amount')", "deps": ["host.storage.todos"], "type": "number" }
  },
  "derived": { "s4": 42 }
}
```

规则：

- `tree` 中的 `{"$slot":"sN"}` 由 App 用绑定结果替换；作者仍写普通 `${...}`。
- `kind: path` 直接取路径；`kind: local` 用受限纯求值器；`kind: host` 只使用主机下发的 `value` / `derivedPatch`。
- 每个绑定声明 `type`；App 只在 `visible` / `disabled` / `checked` / `value` / `items` 等属性边界做类型适配，不做通用 truthy 转换。
- 列表项模板只允许 `path` / `local`；`host` 槽位在 item 模板中由校验器拒绝。
- 本地 `setData` 后 App 重算受影响的 `local` 槽位，把受影响的 `host` 槽位标记 stale，并防抖发送 `op: "eval"`；主机返回 `derivedPatch`。
- `local` 求值器无 I/O、无宿主数据、无递归、无用户函数；表达式 ≤4KB、AST 节点 ≤256、求值步数 ≤10k。主机 evaluator 使用相同上限。
- 运行时语义（决策 D18 / D24 第 20 条）：`statePatch` / `setData` 顶层浅合并，对象/数组整体替换，`null` 删除 key；`revision` 按 page instance 维护，每个实际改变页面内容的事件推进一次（包括本地 `setData`），初始化 / 无变化 / 错误 / 重放不推进；`eval` / `invoke` 带当前 `revision`，主机回传 `baseRevision` 供 App 丢弃迟到 patch；动作按页面会话串行，`request_id` 幂等；导航 `params` 合并进目标页 `data`，页面栈保留各自 `state`。

---

## 2. 包结构

```
my-app/
  app.json
  pages/
    home.json
    detail.json
  actions/
    add_todo.json
    ask_ai.json
  prompts/
    system.md
  tests/
    cases.json
  assets/
    icon.png
  game/                 # runtime = scripted 时
    main.js
  signature.json        # 发布时由主机生成，不手写
```

**大小限制（v0）：**

| 项 | 上限 |
|---|---|
| 单包 | 5 MB |
| 单页 JSON | 256 KB |
| 动作数 | 200 |
| 页面数 | 100 |
| 资源单文件 | 2 MB |

---

## 3. `app.json`

```json
{
  "schemaVersion": 1,
  "id": "com.example.todo",
  "name": "AI 待办",
  "version": "0.1.0",
  "description": "用一句话添加待办，自动归类。",
  "icon": "assets/icon.png",
  "publisher": {
    "id": "user_123",
    "name": "小惜",
    "keyId": "9f2c41d8a6b73e05",
    "publicKey": "ed25519:..."
  },
  "runtime": "declarative",
  "entry": "home",
  "pages": {
    "home": "pages/home.json",
    "detail": "pages/detail.json"
  },
  "actions": {
    "addTodo": "actions/add_todo.json",
    "askAi": "actions/ask_ai.json"
  },
  "ai": {
    "model": "installer",
    "systemPrompt": "prompts/system.md",
    "defaultTools": ["pouch.read", "pouch.write"]
  },
  "permissions": [
    "storage.read",
    "storage.write",
    "agent.chat"
  ],
  "network": {
    "allow": []
  },
  "storage": {
    "quotaMB": 20
  },
  "dataVersion": 1,
  "tests": "tests/cases.json",
  "minHostVersion": "0.2.0",
  "minClientVersion": "0.2.0",
  "homepage": "https://example.com/todo",
  "license": "MIT",
  "metadata": {
    "tags": ["效率", "待办"],
    "locale": ["zh-CN"]
  }
}
```

### 3.1 字段

| 字段 | 必填 | 说明 |
|---|---|---|
| `schemaVersion` | ✅ | 固定 `1` |
| `id` | ✅ | 反向域名，全局唯一；系统应用使用 `com.shepaw.*`（决策 D20） |
| `name` | ✅ | 1–64 字符 |
| `version` | ✅ | SemVer |
| `description` | | ≤500 字符 |
| `icon` | | 包内路径，PNG/SVG，≤512KB |
| `publisher` | ✅ | `id` 必填；`name` 可选；作者态可省略 `keyId` / `publicKey`，`app.publish` 时主机从 OS keychain 取密钥写入 `signature.json`（D3、D21） |
| `runtime` | ✅ | `declarative` / `scripted` |
| `entry` | ✅ | 入口页面名 |
| `pages` | ✅ | 页面名 → 路径，至少 1 个 |
| `actions` | | 动作名 → 路径 |
| `ai` | | 模型策略、system prompt、默认工具 |
| `permissions` | ✅ | 能力清单，可为空数组 |
| `network.allow` | | 域名白名单，默认空 |
| `storage.quotaMB` | | 1–200，默认 20；只算 `data/` |
| `dataVersion` | | 整数，默认 1；增大时必须提供 `actions.migrate`（决策 D18） |
| `tests` | | 作者态回归用例路径；`app.publish` 规范化 manifest 时在签名前移除，安装态允许缺失（D21） |
| `minHostVersion` | | SemVer 下限 |
| `minClientVersion` | | App 客户端 SemVer 下限（决策 D18） |
| `homepage` / `license` | | 展示信息 |
| `assets` | | 包内 glob 数组（如 `assets/**/*.png`），命中的文件进入安装包；未被引用又未命中的文件不进包（D24 第 18 条） |
| `metadata` | | 标签、语言等 |

### 3.2 `ai`

| 字段 | 说明 |
|---|---|
| `model` | `installer`（默认）/ `author` / `platform` |
| `systemPrompt` | 包内 Markdown 路径 |
| `defaultTools` | 默认 Agent 工具，必须被 `permissions` 覆盖；实际生效 = 此处 ∩ 应用权限（决策 D4） |
| `endpoint` | 仅 `model = author` 时使用，必须 HTTPS |
| `maxTokensPerCall` | 单次上限，默认 4096 |
| `maxCallsPerDay` | 每日上限，默认 200 |

### 3.3 发布时生成

`signature.json` 由主机在 `app.publish` 时生成：

```json
{
  "algorithm": "ed25519",
  "keyId": "9f2c41d8a6b73e05",
  "publicKey": "ed25519:...",
  "root": "sha256:...",
  "files": {
    "app.json": "sha256:...",
    "pages/home.json": "sha256:..."
  },
  "signedAt": "2026-11-22T10:00:00Z",
  "signature": "base64:..."
}
```

`signature.json` 只承载**发布者**签名。channel 签发的材料一律不在包内：

- `publisher_attestation`（`{schemaVersion,appId,publisherId,keyId,publicKey,issuedAt,expiresAt,signature}`）：绑定 `publisher.id ↔ keyId`，公开分发时随索引 / 版本接口返回（D3、D19）；
- `review_attestation`（`{schemaVersion,appId,version,packageHash,rootHash,reviewStatus,trustTier,seq,reviewerId,issuedAt,expiresAt,signature}`）：channel 在审核通过时签发，随版本列表 / 索引返回，安装与升级校验时验签（D21）。两者都不进 `files`，也都不能由作者主机生成。
- **channel 签名公钥信任根**：两份 attestation 都由 channel 账号签名，主机用**随 `shepaw-cli` / App 发行内置的 `channel_key_pins`** 验签，不通过网络首次信任；轮换声明需旧 channel 私钥签名，pin 缺失返回 `E_CHANNEL_KEY_UNKNOWN`，key 撤销走 blocklist + 新版本发行。公开分发缺 / 过期 / 验签失败返回 `E_REVIEW_ATTESTATION_INVALID` 并**拒绝安装**，不回退 TOFU；TOFU 只用于链接 / 群分发（D3、D19、D21）。
- `root` 是对 `files` 按路径排序后的规范化 JSON 的 SHA-256；`package_hash` 是对规范化 zip 字节的 SHA-256，两者不能互相替代（决策 D19）。
- 签名载荷是规范化 JSON（RFC 8785 / JCS）：
  `{ schemaVersion, id, version, publisher: { id, keyId, publicKey }, permissions, root }`。
- `keyId` 是公钥指纹（`sha256` 前 8 字节 hex，16 个字符）。两份 channel 签名材料都在包外（§3.3）：`publisher_attestation` 绑定发布者身份，`review_attestation` 绑定审核结论与 `packageHash`。
- 安装校验顺序（D24 第 7 条）：`package_hash` → 解压边界 → 逐文件 hash → 重算 `root` → 验签 → **按分发来源分支**：公开分发必须校验 `publisher_attestation` + `review_attestation`（用内置 channel pin 验签；缺 / 过期 / 验签失败 / `packageHash` 不匹配返回 `E_REVIEW_ATTESTATION_INVALID` 并拒绝安装，不回退 TOFU），链接 / 群分发走 TOFU pin → `app_owner_pins` 所有权 → blocklist（命中 `in_review` / `rejected` / `blocked` 拒绝安装）→ `minHostVersion` / `minClientVersion` → 权限（决策 D3、D19、D21、D24）。
- 密钥轮换用旧私钥签署 rotation 声明；撤销按 `publisherId` / `keyId` 生效。
- `signature.json` 的 `keyId` / `publicKey` 由主机在 `app.publish` 时从作者 OS keychain 读取并写入，manifest 不需要预置；校验时用 `publisher_attestation`（公开分发）或 TOFU pin（链接 / 群分发）把 `publisher.id` 与 `keyId` 绑定。
- 工作区开发模式下，发布包只含 `collectAppFiles()` 的结果（见 §3.4）；`signature.json` 本身不进入 `files`（决策 D21）。

### 3.4 文件集与发布过滤（决策 D21）

工作区可能含密钥、依赖目录和构建产物，发布包过滤是「工作区唯一源」模式下唯一的内容边界，因此必须是 **allowlist 优先、可复现、安装包与审核包分离**，而不是模糊黑名单。

- **作者态唯一入口** `collectAppFiles(app_root, ignore)`：输入 `app_root`（真实绝对路径下的子目录）与版本化忽略配置，输出「路径 → 内容 hash」清单。监听（RFC §9.4）、校验、预览、发布都消费同一份输出；channel 侧**没有工作区**，只能按 `signature.json.files` 校验 zip 条目逐项一致、manifest 引用全部在 `files` 内并重算 `root`，不一致即拒收。
- **安装包文件集** `collectAppFiles()`：`app.json` + `pages` / `actions` / `ai.systemPrompt` / `icon` 引用的路径 + `app.json.assets` 命中的文件；黑名单只作二次保险。
- **审核包文件集** `collectReviewFiles()` = 安装包 + `tests/` + 生成物（权限 diff、渲染截图、测试结果）。发布前规范化 `app.json`，在签名前移除 `tests` 字段；`app.test` 在作者态执行，结果随 `review_bundle` 提交——`review_bundle` 由主机在 `app.publish` 时生成、用发布者 Ed25519 key 签名并绑定 `package_hash`，`app.submit` 随包上传，channel 验签与绑定（错误返回 `E_REVIEW_BUNDLE_INVALID`）；其中截图 / 测试结果只作参考，channel 只做可复算校验、不运行主机 validator。安装包内不存在指向包外文件的引用。
- **黑名单（二次保险，具体模式与 fixtures 落在版本化配置并进 CI）**：`.git/`、`node_modules/` 等依赖目录、构建产物、隐藏文件、`.env*`、`*.pem` / `*.key` / `*.p12` / `*.jks` / `*.keystore` / `key.properties` / `credentials*` / `secrets*` / `*.npmrc` / `.netrc` / `.git-credentials` / 服务账号 JSON、`.shepawignore` 自身及其列出的路径。
- **路径与大小校验**：逐文件 realpath 前缀必须落在 `app_root` 内；拒绝符号链接、硬链接、`..`、绝对路径、Windows 盘符 / 反斜杠路径、设备文件；哈希前按 §2 校验文件数、单文件（2 MB）与单包（5 MB）上限。`packagePath`（`app.schema.json`）也要拦 Windows 绝对路径。
- **权威清单**：`signature.json.files` 是包内文件的唯一权威列表，manifest 不设 `signature` 字段（`app.schema.json` 为 `additionalProperties: false`）。发布检查见 §10.2 第 8 条。

---

## 4. 页面

### 4.1 结构

```json
{
  "type": "page",
  "title": "待办",
  "data": {
    "todos": [],
    "draft": ""
  },
  "onLoad": { "call": "storage.get", "args": { "key": "todos" }, "as": "todos" },
  "body": {
    "type": "column",
    "padding": 16,
    "gap": 12,
    "children": [
      {
        "type": "row",
        "gap": 8,
        "children": [
          {
            "type": "input",
            "flex": 1,
            "value": "${state.draft}",
            "placeholder": "要做什么？",
            "onInput": { "setData": { "draft": "${event.text}" } }
          },
          {
            "type": "button",
            "text": "添加",
            "onTap": {
              "action": "addTodo",
              "input": { "text": "${state.draft}" }
            }
          }
        ]
      },
      {
        "type": "list",
        "items": "${state.todos}",
        "item": {
          "type": "card",
          "children": [
            { "type": "text", "text": "${item.text}" },
            {
              "type": "button",
              "text": "删除",
              "variant": "text",
              "onTap": {
                "action": "removeTodo",
                "input": { "id": "${item.id}" }
              }
            }
          ]
        },
        "empty": {
          "type": "empty",
          "text": "还没有待办"
        }
      }
    ]
  }
}
```

### 4.2 顶层字段

| 字段 | 说明 |
|---|---|
| `type` | 固定 `page` |
| `title` | 导航栏标题，支持绑定 |
| `data` | 初始状态 |
| `agent` | 页面级操作语义：`summary` / `entryHint` / `exposeState`（决策 D23） |
| `onLoad` / `onShow` / `onUnload` | 生命周期动作或步骤 |
| `onEvent` | 系统事件处理，见 §5 |
| `body` | 根节点 |
| `style` | 页面级样式（背景、padding） |

生命周期步骤（`onLoad` / `onShow` / `onUnload`）在主机执行；`as` 绑定的结果由主机合并进 `statePatch` 下发。动作内部的 `as` 只进入动作局部上下文，不回写页面状态。

导航与生命周期（决策 D18）：`navigate` 的 `params` 合并进目标页 `data` 后执行 `onLoad`；每个页面实例保留自己的 `state`；`onShow` 在页面成为栈顶时执行，`onUnload` 在弹栈/关闭时执行；`back` 在根页面关闭应用；深链 `shepaw://app/<id>/<page>?<query>` 解析为 `page + params`，未知页面返回 `E_PAGE_NOT_FOUND`。

### 4.3 节点通用字段

| 字段 | 说明 |
|---|---|
| `type` | 组件类型 |
| `children` | 子节点数组 |
| `visible` | 布尔或绑定，false 不渲染 |
| `flex` | 弹性比例 |
| `width` / `height` | 数字（逻辑像素）或 `'auto'` / `'100%'` |
| `padding` / `margin` | 数字或四元组 |
| `gap` | 子节点间距 |
| `align` | `start` / `center` / `end` / `stretch` |
| `justify` | `start` / `center` / `end` / `between` / `around` |
| `style` | 背景、圆角、边框、阴影、透明度 |
| `onTap` / `onLongPress` | 事件 |
| `id` | 交互节点的稳定标识；`^[A-Za-z][A-Za-z0-9_-]{0,63}$`，页面模板内唯一（决策 D23） |
| `agent` | 操作语义元数据：`label` / `description` / `sensitive` / `confirm` / `reversible`（决策 D23） |
| `key` | 列表项稳定标识，绑定 `item.id`（决策 D6） |
| `defaultValue` | 输入类组件的初始值；`value` 只用于初始化与程序化重置 |

### 4.4 组件（按阶段，决策 D6）

**Phase 0：**

| type | 主要属性 | 说明 |
|---|---|---|
| `view` | `children`, `style` | 通用容器 |
| `row` | `children`, `gap`, `align`, `justify` | 横向 |
| `column` | `children`, `gap`, `align`, `justify` | 纵向 |
| `text` | `text`, `size`, `weight`, `color`, `align`, `maxLines` | 文本 |
| `image` | `src`, `mode`, `radius` | 包内或 pouch 资源 |
| `button` | `text`, `variant`, `icon`, `disabled`, `onTap` | `primary` / `secondary` / `text` / `danger` |
| `input` | `value`, `defaultValue`, `placeholder`, `keyboard`, `multiline`, `onInput`, `onConfirm` | 默认非受控；`value` 只用于初始化与重置 |
| `list` | `items`, `item`, `empty`, `onRefresh`, `onEndReached` | 虚拟列表；`item` 根节点必须有 `key` |
| `card` | `title`, `subtitle`, `children`, `onTap` | 卡片 |
| `scroll` | `children`, `direction` | 滚动容器 |
| `empty` | `text`, `icon` | 空状态 |
| `loading` | `text` | 加载态 |

**Phase 1：**

| type | 主要属性 | 说明 |
|---|---|---|
| `textarea` | 同 `input`，默认多行 | 长文本 |
| `form` | `children` | 表单容器，提交流程用动作 |
| `select` | `options`, `value`, `onChange` | `[{label, value}]` |
| `checkbox` | `checked`, `label`, `onChange` | |
| `switch` | `checked`, `label`, `onChange` | |
| `tabs` | `tabs`, `active`, `onChange` | 顶部分段 |
| `markdown` | `text` | 只读 Markdown |
| `progress` | `value`, `max`, `label` | 进度 |
| `divider` | `color`, `thickness` | 分隔线 |
| `spacer` | `size` | 空白 |
| `qr` | `value`, `size` | 二维码 |
| `swiper` | `items`, `item`, `autoplay`, `interval` | 轮播 |

**Phase 2 再评估：** `chart`（`kind` / `data` / `x` / `y`）、`chat`（`agentId` / `sessionId` / `placeholder`）。
**T2 专属：** `canvas`（`width` / `height`），声明式运行时不可用。

> 组件只做“展示 + 事件”，不做业务逻辑。业务逻辑放动作。
> 校验分两层：JSON Schema 管语法；`componentRegistry` 管组件必填字段与上下文约束（如 `list` 必须有 `items` + `item`，`button` 必须有 `text` 或 `icon`）。

### 4.5 操作语义（决策 D23）

所有交互节点必须能被平台操作层稳定识别，不依赖坐标或截图。协议见 `docs/ai_app_operator_protocol_v0.md`。

页面级语义：

```json
{
  "type": "page",
  "title": "AI 待办",
  "agent": {
    "summary": "待办列表：输入待办、添加、AI 建议分类、删除。",
    "entryHint": "从输入框开始",
    "exposeState": ["draft", "category"]
  }
}
```

| 字段 | 说明 |
|---|---|
| `summary` | 页面用途，给 Agent 选页/规划；不替代可操作 id |
| `entryHint` | 推荐入口或操作顺序 |
| `exposeState` | 允许进入观察结果 `state_view` 的 `data` key；未声明则状态视图为空 |

节点级语义：

- `id` 用于交互节点定位；匹配 `^[A-Za-z][A-Za-z0-9_-]{0,63}$`，同一页面模板内唯一；列表项模板内部唯一，跨列表项可重复。`@` / `#` / `/` 保留给主机实例 id。
- 列表项根节点必须有 `key`；同一列表内 `key` 解析后必须唯一。
- 观察结果里的 `node_id` 是主机生成的**实例 id**。非列表项默认等于 `id`；列表项内由主机生成不透明 id（如 `removeButton@dG9kbzox`）。Agent 不能自行拼实例 id。
- 可读标签按 `agent.label` → `label` → `text` → `title` → `placeholder` 的顺序派生；仍为空则校验告警。
- 可选 `agent` 元数据只描述语义，不是 ACL，应用不能用它隐藏交互节点：

```json
{
  "type": "button",
  "id": "submit_order",
  "text": "提交订单",
  "agent": {
    "label": "提交订单",
    "description": "创建订单并扣款",
    "sensitive": false,
    "confirm": true,
    "reversible": false
  }
}
```

| 字段 | 说明 |
|---|---|
| `label` / `description` | 给 Agent 的操作说明；缺失时从可见文案派生 |
| `sensitive` | 值为敏感数据，观察结果只返回脱敏/占位，不返回明文 |
| `confirm` | 即使 Agent 有 `agent.operate`，也必须经平台确认才能执行 |
| `reversible` | 应用声明该动作可撤销；不代表平台能自动回滚外部副作用，v0 不定义统一 undo 动作 |

动作文件也可以声明 `agent` 元数据（`title` / `description` / `risk` / `confirm` / `sensitive` / `reversible`），用于直接 `invoke(action_id)` 或动作未绑定节点的情况；节点级声明优先于动作级。

校验规则：

- Phase 2 起，`button` / `input` / `textarea` / `select` / `checkbox` / `switch`、任意带 `onTap` / `onLongPress` 的节点、列表项模板根节点缺少合法 `id` 时返回 `E_OPERATOR_SEMANTICS`；Phase 0/1 先记 warning。
- `agent.sensitive` 只能加在输入/选择/文本类节点；`agent.confirm` / `agent.reversible` 只能加在带动作的节点；否则校验失败。
- `agent.exposeState` 的 key 必须存在于页面 `data`，不能指向敏感字段；最多 32 个。
- `sensitive` 覆盖密码、支付凭证、证件号、验证码等字段；Agent 只能提示用户填写或触发平台确认。
- `confirm` 由平台执行，应用不能通过页面文案或动作参数取消；确认令牌绑定应用、版本、页面、revision、动作和输入摘要。
- `visible: false` 或 `disabled: true` 的节点不可被 Agent 操作；应用不能用“只对 Agent 隐藏”的分支绕过。
- 页面/绑定不能使用 `env.operator` 等保留信号检测 Agent；校验器拒绝。
- 操作层仍走 §6 的动作与能力校验；`agent.operate` 只授予“操作界面”，不授予应用未声明或用户未授予的 capability。
- **平台强制规则优先**：`confirm` / `risk` / `sensitive` 在 `app.validate` / `app.publish` / observation 编译时按 operator 协议 §9.1 复算（capability 白名单、字段名/键盘类型推断），作者声明只能加严；`visible: false` 的节点仍须出现在观察结果中，不得省略。对抗用例进 `component-cases.json`。
- T2/T3/canvas 不在本节语义范围内，走 D23 的无障碍/截图兜底。

### 4.6 样式

```json
{
  "background": "#FFF7ED",
  "radius": 12,
  "border": { "width": 1, "color": "#E5E7EB" },
  "shadow": { "color": "#00000014", "blur": 12, "y": 4 },
  "opacity": 0.9
}
```

- 颜色：`#RGB` / `#RRGGBB` / `#RRGGBBAA`，或主题 token：`$brand`、`$bg`、`$text`、`$muted`、`$danger`、`$success`。
- 字号：数字，逻辑像素。
- 不支持绝对定位、transform、自定义绘制。

---

## 5. 事件

节点上的事件字段：

| 事件 | 触发 |
|---|---|
| `onTap` | 点击 |
| `onLongPress` | 长按 |
| `onInput` | 输入变化，`event.text` |
| `onChange` | 值变化，`event.value` |
| `onConfirm` | 键盘确认 |
| `onRefresh` | 下拉刷新 |
| `onEndReached` | 列表到底 |

事件值可以是：

1. **内联步骤**：`{ "call": "...", "args": {...}, "as": "..." }`
2. **步骤数组**：`[{...}, {...}]`
3. **动作引用**：`{ "action": "addTodo", "input": {...} }`
4. **UI 快捷**：`{ "setData": {...} }`、`{ "navigate": "detail", "params": {...} }`、`{ "toast": "..." }`、`{ "back": true }`

### 5.1 系统事件（决策 D11）

系统事件由主机通过 `app_event` 帧下发，页面在 `onEvent` 中声明处理：

```json
{
  "onEvent": {
    "notification.clicked": { "navigate": "detail", "params": { "id": "${event.payload.id}" } },
    "media.remoteCommand": { "action": "onRemoteCommand", "input": { "command": "${event.command}" } },
    "schedule.fired": [{ "call": "storage.get", "args": { "key": "habits" }, "as": "habits" }]
  }
}
```

| 事件 | payload | 说明 |
|---|---|---|
| `notification.clicked` | `notificationId`, `deepLink`, `payload` | 可冷启动应用并跳转 |
| `media.state` | `sessionId`, `state`, `positionMs` | 会话存活时投递 |
| `media.remoteCommand` | `sessionId`, `command` | 锁屏/耳机控制；会话存活时投递 |
| `schedule.fired` | `scheduleId`, `firedAt` | 前台直接投递；后台由本地通知呈现 |
| `background.sync` | `reason`, `quotaRemaining` | 后台同步窗口 |
| `app.resume` / `app.pause` | `reason` | 前后台切换 |

- 事件处理器的值与节点事件相同：内联步骤、步骤数组、动作引用、UI 快捷。
- 事件不落聊天消息，不触发聊天持久化。
- 事件 payload 只含必要字段，不含其他应用数据或宿主凭据。
- 未声明处理器的系统事件被忽略；`notification.clicked` 未声明时按 `deepLink` 打开对应页面。
- 页面 revision 过期或页面未打开时，除 `notification.clicked` 外的事件不投递；需要补投的事件在页面打开时由主机队列补发。

---

## 6. 动作

动作是“可复用的能力编排”。三种类型：

```json
{ "type": "declarative", "input": {...}, "steps": [...], "output": {...} }
{ "type": "agent", "prompt": "...", "input": {...}, "output": {...}, "tools": [...] }
{ "type": "flow", "flow": "flow_id_or_name", "input": {...} }
```

> 动作文件按 `action.schema.json#/definitions/action` 校验；页面事件按同文件的 `#/definitions/handler` 校验。**离线写队列后移到 Phase 2.5 之后（D24 第 12 条）**，在此之前离线写一律返回 `E_OFFLINE`，`offline` 字段保留但不生效；`confirm: true` 的动作不能声明 `offline: "queue"`（D24 第 17 条）。落地后的语义：declarative 动作可声明 `offline: "queue"`：仅当步骤只含 `storage.*` 且不含 `net` / `agent` / `flow` / `pouch` 时，主机离线可整动作入队，联网后按 `request_id` 幂等重放（决策 D15）。尾部 `ui.toast` / `ui.modal` 是可选通知，不是入队必要条件。

### 6.1 declarative

线性步骤，可带 `when`：

```json
{
  "type": "declarative",
  "offline": "queue",
  "input": {
    "text": { "type": "string", "minLength": 1 }
  },
  "steps": [
    {
      "call": "storage.get",
      "args": { "key": "todos" },
      "as": "todos"
    },
    {
      "call": "storage.set",
      "args": {
        "key": "todos",
        "value": "${[...(todos ?? []), { id: env.uuid, text: input.text, done: false }]}"
      }
    },
    {
      "call": "ui.toast",
      "args": { "text": "已添加" }
    }
  ],
  "output": {
    "todos": "${[...(todos ?? []), { id: env.uuid, text: input.text, done: false }]}"
  }
}
```

**步骤字段：**

| 字段 | 说明 |
|---|---|
| `call` | 调用名，必须命中 §6.5 契约表；表中「所需 capability」不为「无」的调用，其 capability 必须在 `permissions` 中声明。`ui.navigate` / `ui.back` / `ui.toast` / `ui.modal` / `events.emit` 不需要声明（D24 第 16 条） |
| `args` | 参数，支持绑定 |
| `as` | 结果绑定到上下文变量；结果为 `null` 时忽略，不覆盖已有值 |

**effect 的位置（D24 第 3 条）：** `steps` 在主机执行；`ui.*` / `clipboard.*` / 设备调用由主机产出为 effect，App 执行后回报主机审计。Phase 0–1 只允许不回值的 effect（`ui.navigate` / `ui.back` / `ui.toast` / `clipboard.write`）出现在动作**末尾**；需要回值的调用（`ui.modal`、`ui.share`、`clipboard.read`、设备调用）要求主机挂起动作等待 App 回结果，挂起 / 恢复协议在 Phase 2 前定，在此之前校验器拒绝把它们写在 `steps` 中，返回 `E_EFFECT_NOT_TERMINAL`。
| `when` | 条件，false 跳过 |
| `onError` | `fail`（默认）/ `continue` / `{ "message": "..." }`（失败时提示） |

**v0 允许的 declarative 能力：**

| 能力 | 说明 |
|---|---|
| `storage.get` / `storage.stat` / `storage.set` / `storage.remove` / `storage.list` | 应用私有 KV/文档 |
| `ui.navigate` / `ui.back` / `ui.toast` / `ui.modal` / `ui.share` | 界面 |
| `net.request` | 白名单 HTTP |
| `clipboard.read` / `clipboard.write` | 剪贴板 |
| `pouch.read` / `pouch.write` | 主机储物袋，按 scope |
| `events.emit` | 应用内事件 |
| `media.play` / `media.control` / `media.record` | 播放、控制、录音会话 |
| `notification.schedule` / `notification.cancel` | 本地通知 |
| `document.import` | 导入 TXT/MD（后续 EPUB/PDF） |
| `device.gallery.pick` | 相册选择器 |
| `speech.tts` / `speech.asr` | 语音合成与识别 |
| `background.sync.register` | 注册后台同步 |

每个 call 的参数、返回、所需 capability 和触发事件见 §6.5；未在契约表中的 call 由校验器拒绝。`agent.chat`、`instructions.run`、`flow.start` 不放在 declarative 里，分别用 `agent` / `flow` 动作类型，便于授权和审计。

### 6.2 agent

```json
{
  "type": "agent",
  "prompt": "根据用户输入归类待办，返回 JSON。",
  "input": {
    "text": { "type": "string" }
  },
  "system": "prompts/classify.md",
  "tools": ["pouch.read"],
  "output": {
    "type": "object",
    "required": ["category"],
    "properties": {
      "category": { "type": "string", "enum": ["工作", "生活", "学习"] }
    }
  },
  "model": "installer"
}
```

规则：

- `prompt` 必填，≤8000 字符。
- `output` 是 JSON Schema；主机会校验模型输出，不合规重试一次，再失败报错。
- `tools` 必须被 `permissions` 覆盖；实际可用工具 = 声明 `tools` ∩ 应用权限（决策 D4）。
- Agent 会话与用户主会话隔离：不携带主会话历史、默认工具和记忆。
- 不支持在 agent 动作里执行 shell / 任意代码。
- 默认不携带应用数据；需要时显式放在 `input`。

### 6.3 flow

```json
{
  "type": "flow",
  "flow": "expense_monthly_report",
  "input": {
    "month": { "type": "string" }
  },
  "output": {
    "type": "object"
  }
}
```

- `flow` 必须是当前用户可见的 Flow。
- 输入/输出做 schema 校验。
- 有效权限 = 应用权限 ∩ 目标 Flow 的权限，不继承 Flow 的全部权限（决策 D4）。
- Flow 内的 Agent 调用再按 Flow 自己的权限与工具集执行。

### 6.4 动作返回

```json
{
  "ok": true,
  "data": { "todos": [] },
  "statePatch": { "todos": [] },
  "derivedPatch": { "s4": 12 },
  "effects": [
    { "type": "toast", "text": "已添加" }
  ]
}
```

- `statePatch` 由 App 顶层浅合并到页面 `state`：对象/数组整体替换，`null` 删除 key；v1 不支持嵌套路径（决策 D18）。
- 步骤结果绑定到 `as` 时，`null` 视为“无结果”，不写入上下文、不覆盖已有值（决策 D15）；需要清空用 `storage.remove` 或显式 `statePatch: null`。
- `data` 是动作返回值，供调用方和测试使用。
- `derivedPatch` 更新 `host` 槽位的值，由主机在 `statePatch` 之后计算；App 先合并 `statePatch` 并立即重算受影响的 `local` 槽位，再应用 `derivedPatch`。
- `renderPatch` 在结构变化（新增节点、替换子树）时返回，按 `revision` 与节点 `id` / `$slot` 定位；应用顺序是 `statePatch` → `derivedPatch` → `renderPatch`。
- 页面事件直接引用动作时，动作的 `output` 默认合并到页面 `state`；如果返回了 `statePatch`，只应用 `statePatch`，不再合并 `output`。
- 离线或主机不可达时，App 保留最后一次 `host` 槽位值并标记为 stale，不阻塞本地交互；联网后由 `op: "eval"` 补齐。
- `effects` 由主机返回，App 执行 UI 效果；避免动作直接操纵渲染树。
- 出错：`{ "ok": false, "error": { "code": "...", "message": "..." } }`。

### 6.5 能力调用契约（决策 D11）

manifest 中的 capability 只表示授权；declarative 步骤里的 `call` 必须命中下表，参数和返回按契约校验（决策 D11、D15）。核心 call 和设备 call 在同一张表。

| call | 所需 capability | 参数 | 返回 | 事件 / 备注 |
|---|---|---|---|---|
| `storage.get` | `storage.read` | `key`，可选 `withVersion` | 值；`withVersion:true` 时 `{value,version}` | 缺 key 返回 `null`；`as` 忽略 `null` |
| `storage.stat` | `storage.read` | `key` | `{exists,version,size}` | 不存在返回 `exists:false` |
| `storage.set` | `storage.write` | `key`,`value`，可选 `expectedVersion` | `{version}` | 版本不匹配 `E_CONFLICT` |
| `storage.remove` | `storage.write` | `key`，可选 `expectedVersion` | `{removed}` | 不存在返回 `removed:false` |
| `storage.list` | `storage.read` | 可选 `prefix` | `{keys:[]}` | 空结果返回空数组 |
| `pouch.read` | `pouch.read` | `uri` 或 `scope`+`path` | `{data,version,mime?}` | 不存在 `E_NOT_FOUND` |
| `pouch.write` | `pouch.write` | `uri`,`data`,`mime?` | `{version}` | 只允许已授权 scope |
| `pouch.list` | `pouch.read` | `uri`，可选 `depth` | `{entries:[]}` | 空目录返回空数组 |
| `net.request` | `net.request` | `method`,`url`,`headers?`,`body?` | `{status,headers,body}` | 域名不在授权内 `E_NET_DOMAIN_DENIED` |
| `ui.navigate` | 无 | `page`,`params?` | `{ok:true}`（effect） | 页面不存在 `E_PAGE_NOT_FOUND` |
| `ui.back` | 无 | 无 | `{ok:true}`（effect） | 根页面返回 `{closed:true}` |
| `ui.toast` | 无 | `text` | `{ok:true}`（effect） | — |
| `ui.modal` | 无 | `title`,`content`,`confirmText?`,`cancelText?` | `{confirmed:boolean}` | 用户取消返回 `confirmed:false` |
| `ui.share` | `ui.share` | `text?`,`uri?` | `{shared:boolean}` | 用户取消返回 `shared:false` |
| `clipboard.read` | `clipboard.read` | 无 | `{text}` | 空剪贴板返回空串 |
| `clipboard.write` | `clipboard.write` | `text` | `{ok:true}` | — |
| `events.emit` | `events.emit` | `name`,`payload?` | `{ok:true}` | 只允许页面声明/系统事件白名单 |
| `media.play` | `media.play` | `source`（`uri` / `kind`）、`title?`、`loop?`、`volume?` | `sessionId`、`durationMs`、`state` | `media.state` |
| `media.control` | `media.play` | `sessionId`、`op`（`play` / `pause` / `seek` / `stop` / `setVolume`）、`positionMs?`、`volume?` | `state`、`positionMs` | `media.state` |
| `media.record` | `device.microphone` | `format`、`maxDurationMs` | `fileRef`、`durationMs` | — |
| `notification.schedule` | `notification.local` | `id`、`title`、`body`、`fireAt`、`deepLink?` | `notificationId`、`scheduledAt` | `schedule.fired` / `notification.clicked` |
| `notification.cancel` | `notification.local` | `notificationId` | `cancelled` | — |
| `document.import` | `document.import` | `pick`、`mimeTypes?` | `docId`、`title`、`sections[]` | — |
| `document.export` | `document.export` | `format`（`json`/`csv`/`txt`/`md`）、`data?` 或 `pouch_uri?`（源引用）、`filename?` | `{exported:true, ref}`（ref 为主机写入已授权 scope 后的内容寻址引用） | 只能导出 observe 值或动作输出；`pouch_uri` 是源引用不是写入目标，目标由主机能力网关解析；跨应用导出需平台确认（D23 / operator 协议 §6.7） |
| `device.gallery.pick` | `device.gallery` | `multiple?`、`mediaType?` | `files[]`（`ref` / `mimeType` / `width?` / `height?`） | — |
| `speech.tts` | `speech.tts` | `text`、`voice?`、`rate?` | `utteranceId` | — |
| `speech.asr` | `speech.asr` | `locale?`、`maxDurationMs` | `text`、`confidence` | — |
| `background.sync.register` | `background.sync` | `tags`、`minIntervalSec` | `registrationId` | `background.sync` |

规则：

- 未知 call 或主机未实现 → `E_CAPABILITY_UNSUPPORTED`；未知/非法参数或返回不符合契约 → `E_INPUT_INVALID`。
- 能力未声明 → `E_PERMISSION_MISSING`；用户拒绝 → `E_PERMISSION_DENIED`。
- 资源被占用 → `E_RESOURCE_BUSY`；配额超限 → `E_QUOTA_EXCEEDED`。
- 设备能力离线时只走租约（§7.3）；租约未覆盖或已过期 → `E_OFFLINE` / `E_LEASE_EXPIRED`。
- 异步任务立即返回 `handle`，完成或失败以同名事件或后续 `media.state` 通知；同一 `sessionId` / `notificationId` 在事件与返回中保持一致。
- 参数和返回中的文件一律用 pouch 引用或主机句柄，不传绝对路径、不传凭据。
- `storage.get` 缺 key 返回 `null`；`as` 遇到 `null` 不写入上下文、不覆盖默认值。需要冲突检测时用 `storage.get(withVersion:true)` + `storage.set(expectedVersion)`，冲突返回 `E_CONFLICT`。
- 核心 call 与设备 call 都按本表校验；未列出的 call 返回 `E_CAPABILITY_UNSUPPORTED`。
- 离线时只有 `offline: "queue"` 的 declarative 动作可排队；队列按整个动作保存，联网后按 `request_id` 幂等重放（决策 D15）。尾部 `ui.toast` / `ui.modal` 是**可选**的通知，不是入队必要条件；入队条件只看「步骤仅含 `storage.*`，且不含 `net` / `agent` / `flow` / `pouch`」。

**迁移动作 `actions.migrate`（D18、D21）：**

- `dataVersion` 增大时 `app.json.actions.migrate` 必须指向一个 declarative 动作；动作签名固定：无 `input`，只允许 `storage.*` 步骤，外加末尾可选的 `ui.toast`（进度提示，无界面时丢弃）；其他任何 call（`net.*` / `agent` / `flow` / `pouch.*` / 设备 / 其余 `ui.*`）一律拒绝。
- 必须是幂等的（可重跑），有超时（60s）与重试上限；输出不回写页面 `state`，只作用于目标快照的 `data/`。
- 执行时机在**版本切换前**：主机先做 `data/` 快照（落 `snapshots/<snapshot_id>/`），在新快照上执行 migrate，成功才原子切换 `active_snapshot_id` + `data_version`；失败丢弃新快照、保留旧版本启动。pouch 是 CAS 对象库，这里的「事务」= 快照 + 指针原子切换，不是 SQLite 事务。
- 缺 `migrate` 却增大 `dataVersion` 返回 `E_DATA_MIGRATION_MISSING`；回滚按目标版本 `dataVersion` 选匹配快照，无快照返回 `E_DATA_SNAPSHOT_MISSING` 并拒绝回滚；`dataVersion` 下降只能由回滚触发。

---

## 7. 能力与权限

### 7.1 能力表

| capability | 风险 | 说明 |
|---|---|---|
| `storage.read` | low | 读应用私有存储 |
| `storage.write` | low | 写应用私有存储 |
| `ui.navigate` | low | 页面跳转 |
| `ui.toast` | low | 提示 |
| `ui.modal` | low | 弹窗 |
| `ui.share` | medium | 分享链接/文本 |
| `clipboard.read` | medium | 读剪贴板 |
| `clipboard.write` | low | 写剪贴板 |
| `pouch.read` | medium | 读储物袋，按 scope |
| `pouch.write` | high | 写储物袋，按 scope |
| `agent.chat` | high | 调用 Agent |
| `instructions.run` | high | 执行指令 |
| `flow.start` | high | 启动 Flow |
| `net.request` | high | 网络请求，域名白名单 |
| `events.emit` | low | 应用内事件 |
| `device.camera` | high | 相机 |
| `device.location` | high | 定位 |
| `device.file` | high | 文件选择 |
| `device.gallery` | medium | 相册选择器 |
| `device.microphone` | high | 麦克风/录音 |
| `device.sensors` | medium | 加速度/陀螺仪等，按频率与时长限额 |
| `device.bluetooth` | high | 蓝牙扫描/连接，按设备白名单 |
| `device.nfc` | high | NFC 读写，前台限定 |
| `device.health` | critical | 健康数据，逐项授权 + 审核（与能力矩阵一致，D24 第 19 条） |
| `media.play` | high | 播放本地/远程音频，返回 `session_id` |
| `media.session` | high | 后台播放、锁屏控制、音频焦点 |
| `media.stream` | high | HLS/分段流；域名白名单 + 带宽配额 |
| `media.cache` | medium | 媒体离线缓存，独立配额 |
| `speech.tts` | medium | 文本转语音 |
| `speech.asr` | high | 语音转文字 |
| `notification.local` | medium | 本地通知，每应用独立通道 |
| `notification.push` | high | 平台推送，需用户订阅 |
| `schedule.local` | medium | 本地定时任务，受 OS 限制 |
| `background.sync` | high | 后台同步，有每日配额 |
| `document.import` | medium | TXT/MD → 章节；EPUB/PDF 后续 |
| `document.export` | high | 导出 observe 值 / 动作输出到已授权 scope；跨应用导出需平台确认（D23） |
| `identity.current` | low | 当前用户/设备标识，不含凭据 |
| `payment.request` | critical | 平台支付，不接触支付凭据 |
| `map.open` / `map.route` | medium | 打开地图、路线规划 |
| `search.platform` | low | 平台内搜索 |
| `analytics.app` | low | 应用自有埋点，用户可关闭 |

完整能力矩阵、授权粒度和交付波次见 `docs/ai_app_capability_matrix.md`。

### 7.2 声明方式

```json
"permissions": [
  "storage.read",
  "storage.write",
  "pouch.read:app:com.example.todo",
  "net.request:api.example.com"
]
```

- `scope` 在第一个 `:` 处与 capability 拆分；scope 自身可以含 `:`，例如 `pouch.read:app:com.example.todo` → `pouch.read` + `app:com.example.todo`。
- 无作用域的能力用空串 `''`；`net.request` 必须带域名 scope，否则校验失败、不可授权。
- `net.request` 的 scope 与 `app.json` 的 `network.allow` 都允许精确域名或 `*.example.com`（单层子域），有效域名 = 两者交集；主机运行时再校验完整 URL 的 scheme/host/port、解析后 pin IP、拒绝 IP 字面量 / 私网 / 链路本地 / 单标签域名并逐跳校验重定向。`app.schema.json` 的 `network.allow` 正则须同步放开通配写法（D17、D21）。
- `pouch.read` / `pouch.write` 对应用自己的 `app:<app_id>` 是隐式允许；访问其他 scope 才需要声明和授权。
- `storage.*` 的键值和文档只落在 `app:<app_id>/data/`（决策 D13），不再有第二套物理位置。
- `app:<app_id>` 只能经主机能力网关访问；其他应用和 Agent 不能直接读写该 scope。
- grant 主键是 `(app_id, capability, scope)`；授权 UI 按 capability 聚合、按 scope 展开（决策 D4）。
- 未声明的能力调用直接拒绝，返回 `E_PERMISSION_MISSING`；已声明但用户拒绝返回 `E_PERMISSION_DENIED`。
- 声明了也要经过用户授权（中高风险）。

**可授权 scope 白名单（决策 D17）：**

| capability | 允许的 scope | 说明 |
|---|---|---|
| `storage.read/write` | 无 | 自己的 `app:<app_id>` 隐式允许，落 `data/` |
| `pouch.read/write` | `app:<app_id>`、`group:<gid>:shared` | 具体 gid；不允许 `group:*` |
| `net.request` | 域名 | 精确域名或 `*.example.com`；https；拒绝 IP/私网/单标签 |
| `agent.chat` | 无 | 工具集另由 `tools` 收窄 |
| `instructions.run` / `flow.start` | 可选目标 id | 有效权限 = 应用 ∩ 目标 |
| 设备/媒体/通知/定时/语音/文档 | 无 | 带 scope 直接拒绝 |

禁止 `system`、`public`、`files`、`agent:*`、`session:*`、`skill:*`、`instruction:*`、`slip:*`、`flow:*`、`cognition:*`、`runtime:*`、`backups` 及其他应用的 `app:*`。校验失败返回 `E_SCOPE_NOT_GRANTABLE`。`pouch.delete` / `pouch.admin` v1 不开放。

系统应用（`com.shepaw.slip` / `com.shepaw.flow` / `com.shepaw.file` / `com.shepaw.instruction`）与普通应用同属 `app` scope kind 和标准反向域名 id，但旧 surface 数据走宿主内部能力映射，不通过普通应用的 `pouch.*` 白名单；普通应用也不能声明 `com.shepaw.*` 命名空间（决策 D20）。

**能力包与信任分级（决策 D9）：**

- 安装页按 `core` / `capture` / `media` / `reading` / `social` / `location` / `commerce` 聚合展示，底层仍逐 capability 授权；
- `trust_tier`（`community` / `official`）按**版本**存于 channel `miniapp_versions`，由审核结论写入、不按 app 继承；`official` 只给 Shepaw 系统发布者；`review_status != approved` 的版本默认关闭 `media.session`、`notification.push`、`background.sync` 等常驻能力（决策 D9、D21）；
- 高风险能力保留用户可见确认；提前申请 OS 权限不替代应用级授权。

### 7.3 默认拒绝与离线租约

- 无 `network.allow` → 所有网络调用拒绝。
- 无 `pouch.*` → 只能访问 `app:<app_id>` 自己的空间。
- 无 `agent.chat` → agent 动作不可用。
- 无 `media.play` → 所有播放调用拒绝。
- 无 `notification.local` → 通知调用拒绝，应用仍可打开。
- 安装时展示权限，用户可逐项拒绝；拒绝后应用仍可打开，但相关功能报错。

**离线与能力租约（决策 D12）：**

> D24 第 12 条：离线租约与离线写队列后移到 Phase 2.5 之后。在此之前离线只读：已缓存页面可看，主机能力与写操作返回 `E_OFFLINE`，设备能力离线不可用。下面是落地后的语义。

- 主机能力（`storage` / `pouch` / `agent` / `flow` / `net`）离线不可用，调用返回 `E_OFFLINE`；只有声明 `offline: "queue"` 且只含 `storage.*` + 尾部 `ui.toast` / `ui.modal` 的动作进入待发送队列，联网后由主机重放（决策 D15）。
- 队列单元是整个动作调用；保存 `request_id`、`input`、`base_state`、`base_versions`，重放按 `request_id` 幂等。`storage.get(withVersion:true)` + `storage.set(expectedVersion)` 可检测冲突，冲突返回 `E_CONFLICT`，不静默覆盖。
- 离线期间 UI 显示“待同步”，不假装成功；队列随卸载、切换用户、超过 TTL（默认 7 天）或超过 1 MiB 清空。
- 设备本地能力（`media.play` / `media.session` / `media.cache`、`notification.local`、`schedule.local`、`device.gallery`、`device.microphone`）由主机签发的租约覆盖，离线时可用。
- 租约绑定 `appId` / `appVersion` / `deviceId` / capability / quota，默认 TTL 7 天；每次调用都验签并检查有效期，不只看缓存。
- 租约由独立的 Ed25519 租约密钥签名；公钥和 `leaseKeyId` 在 Noise 已认证的配对/连接通道下发并 pin（决策 D16）。Noise 的 X25519 身份密钥不直接签名。
- 租约不替代用户授权；用户拒绝的能力仍然拒绝。租约过期返回 `E_LEASE_EXPIRED`，主机撤销或 key 轮换立即生效。
- 租约绑 `appVersion`：每次安装、更新、回滚都按 D16 撤销旧租约并签发新租约，把「切版本 + 换租约 + 切数据快照」写成不可拆分状态机；`rejected` / `blocked` 版本强制停用时同步撤销其租约，避免离线设备能力仍有效最多 7 天（D21）。
- 安装必须在线完成，安装响应带首张租约。离线首次安装不支持。`unreviewed` / `in_review` 应用不签发常驻能力租约；`trust_tier` 按版本存（D21），不按 app 继承。

### 7.4 资源仲裁

| 资源 | 规则 |
|---|---|
| 音频焦点 | 同一时间一个前台会话；切换时 pause/duck；锁屏归因到应用 |
| 相机 / 麦克风 | 独占；进入后台立即释放 |
| 通知 | 每应用独立通道，默认每天 5 条上限 |
| 后台任务 | 每应用每日配额；受 OS 限制，不承诺实时 |
| 媒体缓存 | 独立配额，默认 500MB，用户可清理 |
| 网络 | 每应用带宽/频率配额；流媒体单独计量 |
| 存储 | 默认 20MB，可配置到 200MB |

资源仲裁由主机策略下发、App 执行；拒绝时返回 `E_RESOURCE_BUSY` 或 `E_QUOTA_EXCEEDED`。

### 7.5 应用数据落点（决策 D13）

应用在一个 pouch 内的全部内容都在 `app:<app_id>` scope 下：

```
pouch://<pouch_id>/app:<app_id>/   # 协议 scope URI；文档展示为 app/<app_id>/
  meta.json                 # 安装信息、版本、来源
  package/<version>/...     # 已发布包副本，只读
  drafts/<draft_id>/...     # 作者草稿
  drafts/preview/<session_id>/...  # 预览会话 scratch（D21，随 TTL 清理）
  data/...                  # storage.* 的唯一落点
  snapshots/<snapshot_id>/...  # dataVersion 迁移/回滚快照（D21，不进备份）
  telemetry/...             # 错误、反馈、使用
```

- `storage.get/set/remove/list` 只映射到 `data/`；应用不直接拼 pouch 路径。**唯一例外**：`preview` 会话由主机重映射到 `drafts/preview/<session_id>/`（D13、D21），不计入 `storage.quotaMB`、计入 scope 配额、随会话 TTL 清理、不进备份。
- 配额：`storage.quotaMB` 只算 `data/`；scope 磁盘配额含 `data/` + `telemetry/` + 本机复制的 `package/` + `snapshots/` + `drafts/preview/`，只存引用不计入；备份含 `meta.json` + `data/`，不含可重建的 `package/`，也不含 `snapshots/` / `drafts/preview/`（可按 `package_hash` + `actions.migrate` 重建）；快照只保留最近 2 个，卸载时随 scope 清理（决策 D19、D21）。
- 安装者卸载确认后删除 `app_installs` 行和整个 scope；作者卸载保留 `drafts/` 与 `package/`，显式删除应用时才删 scope；未上传的 `telemetry/` 先由主机落审计再删。
- 作者草稿只出现在作者的 pouch；安装者 pouch 里是该次安装的包引用和数据，不跨 pouch 共享。
- 工作区开发模式（决策 D21）下，工作区只作为作者本机的构建源：`pouch://workspaces/<rel>/` 是展示别名，主机按 `app_dev_bindings.host_path + app_root` 监听真实目录；发布时经 §3.4 的 `collectAppFiles()` 过滤后冻结为 `package/<version>/`，安装者看不到也不依赖原工作区；预览数据落 `drafts/preview/<session_id>/`，不写 `data/`。
- 系统应用同样落 `app:<app_id>`，例如 `app:com.shepaw.flow`；文档展示为 `app/com.shepaw.flow/`，不引入第二套 scope 语法（决策 D20）。

---

## 8. AI 行为

`prompts/system.md` 是应用自带的系统提示，注入到该应用的 agent 动作：

```markdown
你是「AI 待办」的助手。

规则：
- 只输出 JSON，不要解释。
- 分类只能是：工作、生活、学习。
- 不确定时归为「生活」。

输出格式：
{"category": "工作|生活|学习", "reason": "一句话"}
```

约束：

- system prompt 与应用数据分开传输。
- 不允许 prompt 覆盖主机安全策略。
- 不允许在 prompt 里要求模型输出可执行代码并直接执行。
- 模型来源由 `ai.model` 决定。

---

## 9. 回归测试

`tests/cases.json`：

```json
{
  "version": 1,
  "cases": [
    {
      "name": "添加待办",
      "page": "home",
      "state": { "todos": [] },
      "steps": [
        {
          "action": "addTodo",
          "input": { "text": "买牛奶" },
          "expect": {
            "ok": true,
            "state": {
              "todos": [{ "text": "买牛奶", "done": false }]
            }
          }
        }
      ]
    },
    {
      "name": "空输入被拒绝",
      "page": "home",
      "steps": [
        {
          "action": "addTodo",
          "input": { "text": "" },
          "expect": { "ok": false, "error": { "code": "E_INPUT_INVALID" } }
        }
      ]
    }
  ]
}
```

规则：

- 用例形状由 `docs/schemas/test-cases.schema.json` 约束：`version` + `cases[]`，每个用例含 `name` / `page` / 可选 `state` / `steps[]`，每个 step 含 `action` / `input` / `expect`；离线用例另带 `offline: true`、固定 `requestId` 与 `replayTwice: true`。
- 每个用例在隔离的临时存储里跑。
- 动作在主机执行；`state` 断言按子集匹配，比较的是动作返回的 `statePatch` 合并后的页面状态。
- Agent 动作在测试里用固定响应（`mocks`），不真实调用模型。
- `env.now` / `env.timezone` / `env.uuid` 由测试固定注入；同一用例内冻结（决策 D18）。
- 声明 `offline: "queue"` 的动作必须有「离线入队 → 联网重放」的用例，并验证 `request_id` 幂等；有 `expectedVersion` 的动作还要有冲突用例（决策 D15）。此类用例带 `offline: true`、固定 `requestId` 与 `replayTwice: true`，主机断言同一 `requestId` 重放两次后业务数据只写一次；`docs/examples/todo/tests/cases.json` 按此形状给出基线用例。
- 发布前必须全过。
- `app.test` 返回失败用例、差异、错误码。

---

## 10. 版本与发布

### 10.1 版本

- SemVer：`MAJOR.MINOR.PATCH`；`version` 只能递增，同一 `(id, version)` 不可重用（不同 `package_hash` 撞同一版本号返回 `E_SUBMIT_CONFLICT`）。
- 草稿有 `draftId`，可覆盖；发布版本不可变。审核阶段不得重签或改包。
- `minHostVersion` 不满足时拒绝安装；`minClientVersion` 不满足时拒绝启动（决策 D18）。
- `dataVersion` 增大时必须提供 `actions.migrate`（契约见 §6.5）；主机在**版本切换前**做快照、在新快照上执行幂等迁移、原子切换快照指针；失败保留旧版本启动。pouch 是 CAS 对象库，这里的「事务」不是 SQLite 事务（D21）。
- 升级候选必须 `version` 严格大于 `installed_version` 且 channel `seq` 单调；低版本只能走显式 `app.rollback`，不得伪装成升级。

### 10.2 发布检查

1. manifest schema 合法；
2. 所有页面/动作/资源存在；
3. 动作引用的能力都在 `permissions`；
4. 绑定表达式合法；
5. 测试全过；
6. 包大小、数量限制满足；
7. 发布密钥已配置，包签名与 `review_bundle` 签名（绑定 `package_hash`）均生成成功；包内只有发布者签名，不含任何 channel 签名材料（D21）；
8. **`collectAppFiles()` 过滤通过**：所有文件在 `app_root` 内、无 symlink / hardlink / `..` / 绝对路径 / 越界 realpath / 设备文件，未命中默认忽略集；`signature.json.files` 与唯一过滤结果一致；`app.json.tests` 已在签名前移除，`tests/` 与生成物只由 `collectReviewFiles()` 收进审核包（D21）；
9. 权限相对于上一版本的变化已记录（新增能力不会自动授权）；
10. `package_hash` 与 `root_hash` 分别生成并写入 `app_versions`；`dataVersion` 变化时有契约齐备的 `actions.migrate`；
11. 所有应用 id 必须匹配反向域名格式；`com.shepaw.*` 是 Shepaw 系统应用保留命名空间，普通发布者不能占用；系统应用不能发布到 `channel`（决策 D20）；
12. `version` 严格大于该 `id` 已发布的最大版本；同一 `(app_id, version)` 不可重用。

> 以下检查**不属于 `app.publish`**（它是纯本地冻结），改在 `app.submit` / 安装时执行：channel `publisher_attestation` 与 `app_id` 所有权无冲突（D19）、`review_attestation` 验签、D20 的人工审核、`app_id` 所有权链校验、`review_bundle` 签名与 `package_hash` 绑定校验、以及 `runtime: scripted` 的提交拦截（D21）。

### 10.3 更新

- 安装者按 RFC §11.6 的资格规则收到新版本提示；`unreviewed` / `in_review` 版本本身不提示，链接安装的 `unreviewed` 应用仍接受满足全部条件的 `approved` 升级；
- 只做手动更新：主机可以后台预下载并校验，但切换版本必须由用户确认（D19、D21、D24 第 14 条）；
- 新增权限不自动授予，首次使用时询问（决策 D4）；
- 更新执行 = §10.2 之外的**完整安装链**（`package_hash` → 解压边界 → 逐文件 hash → `root` → 验签 → `publisher_attestation` / `review_attestation` → `app_owner_pins` 或 TOFU pin 一致性 → blocklist → `minHostVersion` / `minClientVersion` → 权限差异 → 用户确认），再加 `dataVersion` 迁移与版本/租约/快照原子切换；
- 旧版本保留，支持回滚；回滚后的有效授权 = grant ∩ 目标版本 permissions；按目标版本 `dataVersion` 选匹配数据快照，无快照拒绝回滚；回滚前重验目标包 hash / 签名 / blocklist；
- 主机可标记版本 `deprecated` / `blocked`；`rejected` / `blocked` 同时强制停用已安装该版本的用户并撤销其租约。

---

## 11. 校验与错误码

### 11.1 错误格式

```json
{
  "ok": false,
  "error": {
    "code": "E_PAGE_NODE_INVALID",
    "message": "pages/home.json:12 未知组件类型 'grid'",
    "path": "pages/home.json",
    "line": 12,
    "hint": "可用组件见规范 4.4"
  }
}
```

### 11.2 错误码

| code | 说明 |
|---|---|
| `E_MANIFEST_INVALID` | manifest 不合法 |
| `E_ID_INVALID` | id 格式/冲突，或普通应用占用了 `com.shepaw.*` 保留命名空间（D20） |
| `E_VERSION_INVALID` | 版本不合法 |
| `E_PAGE_NOT_FOUND` | 页面缺失 |
| `E_PAGE_NODE_INVALID` | 组件/属性不合法 |
| `E_BINDING_INVALID` | 绑定表达式不合法（语法 / 未知函数 / 未知变量） |
| `E_BINDING_TYPE` | 绑定表达式类型不匹配（如非数字做算术、非布尔做逻辑） |
| `E_ACTION_NOT_FOUND` | 动作缺失 |
| `E_ACTION_INVALID` | 动作定义不合法 |
| `E_PERMISSION_MISSING` | 能力未声明 |
| `E_PERMISSION_DENIED` | 用户拒绝/策略拒绝 |
| `E_SCOPE_NOT_GRANTABLE` | capability/scope 组合不在可授权白名单（D17） |
| `E_CAPABILITY_UNSUPPORTED` | 当前主机版本不支持该能力，或 call 不在契约表中 |
| `E_LEASE_EXPIRED` | 能力租约过期或已撤销，设备能力离线不可用 |
| `E_LEASE_KEY_UNKNOWN` | 租约 `leaseKeyId` 没有已 pin 的公钥（D16） |
| `E_OFFLINE` | 主机不可达，调用了主机能力 |
| `E_OFFLINE_NO_CACHE` | 离线且没有可用的渲染缓存（D18） |
| `E_REVISION_STALE` | `eval` / `invoke` 的页面 revision 过期；revision 按 `(page_id, page_session_id)` 维护，与 turn 队列 generation 无关（D18/D23） |
| `E_OPERATE_NOT_GRANTED` | 该应用未授予此 Agent 的 `agent.operate`，或已撤销（D23） |
| `E_OPERATE_SESSION_EXPIRED` | operator session 过期/已关闭，需重新 observe（D23） |
| `E_OPERATOR_CONFIRM_REQUIRED` | 动作标记 `confirm` 或属于敏感动作，必须经平台确认（D23） |
| `E_OPERATOR_SEMANTICS` | 交互节点缺少稳定 id/可派生标签，无法语义操作（D23） |
| `E_OPERATOR_BUSY` | 同一应用/Agent/设备已有活跃 operator session（D23） |
| `E_OPERATOR_TAKEN_OVER` | 用户接管，Agent 操作暂停（D23） |
| `E_OPERATOR_UNSUPPORTED` | 应用/主机版本不支持 operator 协议（D23） |
| `E_OBSERVATION_TOO_LARGE` | 观察结果超过上限，需要 cursor 分页（D23） |
| `E_NODE_NOT_FOUND` | 引用的 `node_id` 不存在（D23） |
| `E_NODE_UNAVAILABLE` | 节点不可见/禁用/不在视口，不能操作（D23） |
| `E_ACTION_AMBIGUOUS` | 节点有多个动作但未指定 `action_id`（D23） |
| `E_OPTION_NOT_FOUND` | `select` 的值不在观察到的 options 中（D23） |
| `E_SENSITIVE_INPUT_REQUIRED` | 敏感字段必须由用户在平台 UI 输入（D23） |
| `E_CROSS_APP_TAINT` | 输入被判为跨应用数据且未确认（D23） |
| `E_CONFIRMATION_EXPIRED` | 确认记录过期/已用/绑定失效（D23） |
| `E_CONFIRMATION_DENIED` | 用户拒绝确认（D23） |
| `E_MULTI_APP_UNSUPPORTED` | Phase 2 单应用闭环不支持 `open` 跨应用（D23） |
| `E_APP_NOT_RUNNING` | （Phase 4 `agent.operate.ui`）应用未运行且无法在可见模式启动；T1 会话在主机无头运行时执行，不返回此错误（D23、D24） |
| `E_APP_NOT_VISIBLE` | （Phase 4 `agent.operate.ui`）App 带 session id 的可见性心跳超过主机 TTL（默认 15s）；T1 会话不使用（D23、D24） |
| `E_ACTION_UNSUPPORTED` | operator 动作在当前阶段尚未实现（D24 第 12 条） |
| `E_PAGE_ROOT` | 已在根页面，无法继续 `back`；按平台约定等价于退出应用（D23） |
| `E_CONFLICT` | `expectedVersion` 不匹配或离线重放冲突（D15） |
| `E_PAYLOAD_TOO_LARGE` | App→Host 控制帧超过 192 KiB（D18） |
| `E_PAGE_TOO_LARGE` | 渲染树超过 Host→App 4 MiB 上限（D18） |
| `E_CACHE_TAMPERED` | 本地包缓存 hash 与安装记录不一致（D14） |
| `E_CLIENT_UNSUPPORTED` | 客户端版本/协议版本不被主机支持（D18） |
| `E_DATA_MIGRATION_MISSING` | `dataVersion` 增大但没有 `actions.migrate`（D18） |
| `E_DATA_SNAPSHOT_MISSING` | 回滚目标版本没有匹配 `dataVersion` 的数据快照（D21） |
| `E_REVIEW_ATTESTATION_INVALID` | channel attestation（`publisher_attestation` / `review_attestation`）缺失 / 过期 / 验签失败 / `packageHash` 不匹配；公开分发直接拒绝安装，不回退 TOFU（D21） |
| `E_REVIEW_BUNDLE_INVALID` | `review_bundle` 缺发布者签名、签名无效或 `package_hash` 绑定不匹配（D21） |
| `E_CHANNEL_KEY_UNKNOWN` | 主机没有该 `channel_id/key_id` 的内置公钥 pin（D3、D19、D21） |
| `E_SUBMIT_CONFLICT` | `(app_id, version)` 已被不同 `package_hash` 占用（D21） |
| `E_SUBMIT_NOT_PUBLISHED` | 提交的 `package_hash` 不在本机 `app_versions`（D21） |
| `E_REVIEW_IN_PROGRESS` | 版本处于 `in_review`，暂停链接安装（D21） |
| `E_REVIEW_CONFLICT` | admin 审核动作携带的 `review_version` 与当前值不匹配（D21） |
| `E_PUBLISH_FILTER_REJECTED` | 文件命中默认忽略集 / symlink / 路径越界 / 超限（D21） |
| `E_WORKSPACE_BOUND` | 工作区绑定期间调用了被禁的 `drafts/` 写入命令（D21） |
| `E_APPROVAL_REQUIRED` | 缺主机侧确认门 token，或 token 与包摘要 / endpoint 不匹配（D19/D21） |
| `E_PACKAGE_IMMUTABLE` | 试图覆盖已发布版本，或在审核阶段重签 / 改包（D21） |
| `E_RESOURCE_BUSY` | 音频/相机/麦克风被占用 |
| `E_MEDIA_SOURCE_INVALID` | 媒体 URI/格式不受支持或域名不在白名单 |
| `E_NOTIFICATION_DENIED` | 通知权限被拒绝或通道被禁用 |
| `E_PICKER_CANCELLED` | 用户取消相册/文件选择 |
| `E_DOCUMENT_UNSUPPORTED` | 文档格式不支持或解析失败 |
| `E_NETWORK_DENIED` / `E_NET_DOMAIN_DENIED` | 域名不在白名单/授权范围 |
| `E_QUOTA_EXCEEDED` | 存储/调用配额超限 |
| `E_TEST_FAILED` | 回归测试失败 |
| `E_SIGNATURE_INVALID` | 签名/校验失败 |
| `E_RUNTIME_UNSUPPORTED` | 主机不支持该 runtime；非内置的 `runtime: scripted` 包在安装者主机一律拒绝（D21） |
| `E_RUNTIME_NOT_REVIEWABLE` | `runtime: scripted` 包在 T2 落地前不能提交 channel（`app.submit` 拒绝）；只能自己 / 群 / 链接分发（D8、D21） |
| `E_EFFECT_NOT_TERMINAL` | 需要回值的 effect（`ui.modal` / `ui.share` / `clipboard.read` / 设备调用）写在 `steps` 中；挂起 / 恢复协议落地前只允许不回值的 effect 出现在动作末尾（D24 第 3 条） |
| `E_SESSION_TOKEN_KIND` | 帧携带的会话令牌类型与 op 不匹配（例如用 `preview_session_token` 调用已安装应用的能力，D24 第 2 条） |
| `E_INPUT_INVALID` | 动作入参不符合 schema |
| `E_AGENT_OUTPUT_INVALID` | Agent 输出不符合 schema |
| `E_TIMEOUT` | 超时 |

---

## 12. 示例

### 12.1 最小待办（T1）

`app.json` 见第 3 节。`pages/home.json` 见 4.1。`actions/add_todo.json` 见 6.1。

`actions/remove_todo.json`：

```json
{
  "type": "declarative",
  "input": { "id": { "type": "string" } },
  "steps": [
    { "call": "storage.get", "args": { "key": "todos" }, "as": "todos" },
    {
      "call": "storage.set",
      "args": {
        "key": "todos",
        "value": "${without(todos ?? [], 'id', input.id)}"
      }
    }
  ]
}
```

`tests/cases.json` 见第 9 节。

### 12.2 记账（T1）

`pages/home.json` 关键部分：

```json
{
  "type": "page",
  "title": "记账",
  "data": { "entries": [], "month": "${format(env.now, 'YYYY-MM')}" },
  "onLoad": { "call": "storage.get", "args": { "key": "entries" }, "as": "entries" },
  "body": {
    "type": "column",
    "padding": 16,
    "gap": 16,
    "children": [
      {
        "type": "card",
        "title": "本月支出",
        "children": [
          {
            "type": "text",
            "text": "¥ ${sum(filter(entries, 'month', state.month), 'amount')}",
            "size": 32,
            "weight": 700
          },
          {
            "type": "chart",
            "kind": "bar",
            "data": "${groupBy(entries, 'category', 'amount')}"
          }
        ]
      },
      {
        "type": "list",
        "items": "${filter(entries, 'month', state.month)}",
        "item": {
          "type": "row",
          "justify": "between",
          "children": [
            { "type": "text", "text": "${item.category}" },
            { "type": "text", "text": "¥ ${item.amount}" }
          ]
        }
      },
      {
        "type": "button",
        "text": "记一笔",
        "onTap": { "navigate": "add" }
      }
    ]
  }
}
```

`actions/add_entry.json`：

```json
{
  "type": "declarative",
  "input": {
    "amount": { "type": "number", "minimum": 0.01 },
    "category": { "type": "string" },
    "note": { "type": "string" }
  },
  "steps": [
    { "call": "storage.get", "args": { "key": "entries" }, "as": "entries" },
    {
      "call": "storage.set",
      "args": {
        "key": "entries",
        "value": "${[...(entries ?? []), { id: env.uuid, amount: input.amount, category: input.category, note: input.note, month: format(env.now, 'YYYY-MM'), at: env.now }]}"
      }
    },
    { "call": "ui.back" },
    { "call": "ui.toast", "args": { "text": "已记录" } }
  ]
}
```

### 12.3 贪吃蛇（T2，`runtime = scripted`）

> T2 已独立立项（决策 D8）。本节只保留包结构与接口草案，作为两个项目的对齐契约，不在平台主线内实现。**分发边界（D21）**：T2 落地前 `runtime: scripted` 的包只能由 `app.publish` 冻结后自己 / 群 / 链接使用，`app.submit` 返回 `E_RUNTIME_NOT_REVIEWABLE`，安装者主机返回 `E_RUNTIME_UNSUPPORTED`；Phase 2.5 公开列表只收 `runtime: declarative`。

`app.json` 片段：

```json
{
  "runtime": "scripted",
  "entry": "game",
  "pages": { "game": "pages/game.json" },
  "game": {
    "engine": "shepaw.loop",
    "script": "game/main.js",
    "tickMs": 16,
    "width": 360,
    "height": 640
  },
  "permissions": ["storage.read", "storage.write"]
}
```

`pages/game.json`：

```json
{
  "type": "page",
  "title": "贪吃蛇",
  "body": { "type": "canvas", "id": "game", "width": 360, "height": 640 }
}
```

`game/main.js` 使用受限 API：

```js
const W = 20, H = 30, CELL = 18;
let snake = [{x: 10, y: 15}];
let dir = {x: 1, y: 0};
let food = {x: 15, y: 15};
let score = 0;

function tick() {
  const head = {x: snake[0].x + dir.x, y: snake[0].y + dir.y};
  if (head.x < 0 || head.y < 0 || head.x >= W || head.y >= H) return game.over(score);
  if (snake.some(s => s.x === head.x && s.y === head.y)) return game.over(score);
  snake.unshift(head);
  if (head.x === food.x && head.y === food.y) {
    score += 10;
    food = {x: Math.floor(Math.random() * W), y: Math.floor(Math.random() * H)};
  } else {
    snake.pop();
  }
}

function draw() {
  canvas.clear('#111');
  canvas.rect(food.x * CELL, food.y * CELL, CELL, CELL, '#f97316');
  for (const s of snake) {
    canvas.rect(s.x * CELL, s.y * CELL, CELL - 1, CELL - 1, '#22c55e');
  }
}

function onInput(e) {
  if (e.key === 'up' && dir.y === 0) dir = {x: 0, y: -1};
  if (e.key === 'down' && dir.y === 0) dir = {x: 0, y: 1};
  if (e.key === 'left' && dir.x === 0) dir = {x: -1, y: 0};
  if (e.key === 'right' && dir.x === 0) dir = {x: 1, y: 0};
}

game.setTick(tick, 120);
game.setDraw(draw);
game.onInput(onInput);
game.onStart(() => { snake = [{x: 10, y: 15}]; dir = {x: 1, y: 0}; score = 0; });
```

T2 的 API 边界（草案）：

| 对象 | 方法 |
|---|---|
| `canvas` | `clear` `rect` `circle` `text` `image` `line` `path` |
| `game` | `setTick` `setDraw` `onInput` `onStart` `over` `pause` `resume` |
| `storage` | `get` `set`（异步） |
| `sound` | `play`（可选） |
| `haptic` | `light` `medium` `heavy`（可选） |

禁止：DOM、`fetch`、`eval`、`require`、计时器外的线程、直接文件/网络访问。

---

## 13. AI 如何写应用

惜宝的工作流：

1. `app.create` 建草稿，选择模板（`blank` / `todo` / `form` / `list` / `game`）。
2. `app.write` 写 `app.json` 和首个页面。
3. `app.validate`，按错误码修。
4. `app.render` 拿到页面树/截图，自检布局。
5. `app.preview` 打开预览，用户实时看。
6. 用户提修改 → `app.patch`（工作区绑定期间一律拒绝 `drafts/` 写入，改由 Agent 直接改工作区文件）；
7. `app.test` 跑回归；
8. `app.publish` / `app.submit` 必须持主机侧 approval token（绑定 `root_hash` / `package_hash` / 权限摘要 / endpoint）；工作区模式下冻结源是 `collectAppFiles()` 过滤后的快照。

**给模型的最小上下文：**

- 本规范（4.4 组件表、6 动作、7 能力）；
- 当前包的文件清单；
- 最近一次校验/渲染错误；
- 目标页面树。

**约束：**

- 不生成规范外的组件/能力。
- 不把业务逻辑塞进绑定表达式（超过 3 层嵌套应抽成动作）。
- 每个应用至少 1 个回归用例。
- 修改权限、网络、数据范围必须显式提示用户。

---

## 14. 兼容与演进

- `schemaVersion` 递增时，旧运行时拒绝新包，新运行时兼容旧包。
- 组件/能力只增不删；废弃先标记 `deprecated`，至少保留两个版本。
- 新增字段必须可选；必填字段只能在大版本引入。
- T2 脚本 API 单独版本化（`game.apiVersion`）。

---

## 15. 待定

1. `chart` 的具体配置（轴、颜色、堆叠）。
2. `chat` 组件与现有会话系统的映射。
3. 多语言（`i18n/`）是否进 v0。
4. 主题 token 的完整集合。
5. 应用间调用（A 应用调用 B 应用）是否允许。
6. 系统应用（P6）的 `builtin` 包内部格式、旧数据迁移动作与更新节奏；app_id 和 scope 已定（`com.shepaw.*` + `app:<app_id>`，决策 D20）。
7. 主机常开已确认（决策 D20）；移动端离线时的具体降级 UI、缓存 TTL 和冲突提示仍属实现细节。
8. `builtin` 系统应用更新时是否走 channel 审核（D20 规定系统应用不发布到 channel，其更新节奏与签名信任根需另定）。

> D21 已关闭：工作区地址模型与文件集过滤、`app.publish`/`app.submit` 分离与 attestation 归属、状态机与签名审核结论、更新资格规则、`app.submit` 幂等键与 admin 审核角色、`dataVersion` 快照切换与租约重签、主机侧用户确认门。剩余实现细节见 RFC §15 开放问题 3/4 的收窄版。

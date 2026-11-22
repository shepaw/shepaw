# Shepaw AI 应用规范 v0

> 状态：Draft v0.2（对齐决策 D1–D9）
> 日期：2026-11-22
> 配套：`docs/ai_app_platform_rfc.md`、`docs/ai_app_decisions.md`、`docs/ai_app_capability_matrix.md`
> JSON Schema：`docs/schemas/app.schema.json`、`docs/schemas/page.schema.json`、`docs/schemas/action.schema.json`
> 一致性用例：`docs/schemas/binding-conformance.json`、`docs/schemas/component-cases.json`

本规范定义“惜宝能写、手机能跑”的应用包。目标是让 AI 用少量结构化文件表达绝大多数应用，并由主机做校验、渲染、测试、发布。

---

## 1. 约定

### 1.1 文件格式

- 所有结构化文件为 UTF-8 JSON，不允许注释、尾逗号。
- 文本内容用 Markdown（`prompts/system.md`）。
- 图片、字体等二进制放 `assets/`。

### 1.2 命名

- 应用 id：反向域名，`^[a-z][a-z0-9]*(\.[a-z][a-z0-9-]*)+$`，发布后不可变；公开分发下由首次发布的 channel 账号持有，转让需旧密钥签署声明（决策 D3）。
- 页面/动作名：`^[a-z][a-zA-Z0-9_]*$`。
- 文件路径：包内相对路径，禁止 `..`、绝对路径、符号链接。

### 1.3 绑定表达式

页面和动作里用 `${...}` 读取数据：

```json
{ "type": "text", "text": "共 ${len(state.todos)} 项" }
```

上面这个 `len(...)` 由主机在页面加载 / 动作返回时算好；App 只接收结果和本地路径槽位，不会自己执行 `len`。

- 只支持路径、字面量、有限运算符和纯函数。
- 不执行任意代码。
- **求值模型（决策 D2）**：主机解析并计算全部表达式；App 只替换 `state` / `item` / `event` / `input` 的本地路径槽位，不执行函数和运算。
- 事件对象通过 `event` 访问（如 `${event.text}`）。
- 动作入参通过 `input` 访问。
- 非确定性值由主机以 `env` 注入：`env.now`（ISO-8601）、`env.uuid`；一次动作调用内冻结。函数白名单里不再有 `now()` / `uuid()`。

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
| 字符串拼接 | 用 `concat(a, b, ...)`，不用 `+` |
| `== !=` | 严格相等，不做类型转换 |
| `< > <= >=` | 同类型（数字或字符串）比较 |
| `&& \|\| !` | 仅布尔；不做 truthy 转换 |
| `??` | 只对 `null` / `undefined` 生效；空字符串、0、false 不触发 |
| 缺失路径 | 求值为 `undefined`；传输时规范化为 `null`；渲染为空字符串 |

**函数签名（v0）：**

| 函数 | 签名 | 说明 |
|---|---|---|
| `len` / `count` | `len(array\|string)` | 长度 |
| `sum` / `avg` / `min` / `max` | `f(array, field?)` | 只处理数字；`null` / `undefined` 跳过，其他类型报 `E_BINDING_TYPE` |
| `join` | `join(array, sep)` | 字符串数组拼接 |
| `split` | `split(string, sep)` | |
| `upper` / `lower` / `trim` | `f(string)` | |
| `format` | `format(isoString\|ms, pattern)` | 支持 `YYYY MM DD HH mm ss` |
| `date` | `date(isoString)` | 返回毫秒时间戳 |
| `groupBy` | `groupBy(array, field, valueField?)` | 按 `field` 分组；给 `valueField` 时求和 |
| `sortBy` | `sortBy(array, field, 'asc'\|'desc')` | 稳定排序 |
| `filter` | `filter(array, field, value)` | 严格相等 |
| `map` | `map(array, field)` | 取字段 |
| `without` | `without(array, field, value)` | 移除匹配项 |
| `concat` | `concat(a, b, ...)` | 字符串或数组 |
| `default` / `coalesce` | `f(value, fallback)` / `f(a, b, ...)` | `default` 只处理 `undefined`，`coalesce` 处理 `null` / `undefined` |
| `round` / `abs` | `f(number, digits?)` / `f(number)` | |

### 1.4 状态

- `state`：页面级视图状态，页面 `data` 初始化（其中的表达式由主机求值后下发），只保存在 App；动作需要时作为 `input` 传入。
- 持久化数据走 `storage` / `pouch`，由主机执行；动作返回 `statePatch` 更新 `state`。
- `app`：应用级只读信息（`id`、`name`、`version`）。
- `user`：当前用户展示信息（`id`、`name`），不含敏感字段。
- `env`：`platform`、`locale`、`theme`、`now`、`uuid`；后两者由主机注入，一次动作调用内冻结。

### 1.5 一致性契约

主机与 App 的求值一致性由 `docs/schemas/binding-conformance.json` 约束：每条用例包含表达式、上下文、期望值。两端的 CI 都必须跑通；Phase 1 前扩展到覆盖全部白名单函数。

组件语义校验由 `docs/schemas/component-cases.json` 约束：主机 `componentRegistry` 与 App renderer 对同一节点必须给出相同的接受/拒绝结果。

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
  "tests": "tests/cases.json",
  "minHostVersion": "0.9.0",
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
| `id` | ✅ | 反向域名，全局唯一 |
| `name` | ✅ | 1–64 字符 |
| `version` | ✅ | SemVer |
| `description` | | ≤500 字符 |
| `icon` | | 包内路径，PNG/SVG，≤512KB |
| `publisher` | ✅ | `id` 必填；`name` 可选；公开分发时 `keyId`、`publicKey` 必填 |
| `runtime` | ✅ | `declarative` / `scripted` |
| `entry` | ✅ | 入口页面名 |
| `pages` | ✅ | 页面名 → 路径，至少 1 个 |
| `actions` | | 动作名 → 路径 |
| `ai` | | 模型策略、system prompt、默认工具 |
| `permissions` | ✅ | 能力清单，可为空数组 |
| `network.allow` | | 域名白名单，默认空 |
| `storage.quotaMB` | | 1–200，默认 20 |
| `tests` | | 回归用例路径 |
| `minHostVersion` | | SemVer 下限 |
| `homepage` / `license` | | 展示信息 |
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
  "signature": "base64:...",
  "attestation": { "publisherId": "user_123", "keyId": "9f2c41d8a6b73e05", "issuedBy": "channel", "signature": "base64:..." }
}
```

- `root` 是对 `files` 按路径排序后的规范化 JSON 的 SHA-256。
- 签名载荷是规范化 JSON（RFC 8785 / JCS）：
  `{ schemaVersion, id, version, publisher: { id, keyId, publicKey }, permissions, root }`。
- `keyId` 是公钥指纹（`sha256` 前 8 字节 hex，16 个字符）；`attestation` 仅在公开分发时存在。
- 安装校验顺序：逐文件 hash → 重算 `root` → 验签 → 校验 `publisher.id ↔ keyId`（attestation / TOFU）→ blocklist → `minHostVersion` → 权限（决策 D3）。
- 密钥轮换用旧私钥签署 rotation 声明；撤销按 `publisherId` / `keyId` 生效。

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
| `onLoad` / `onShow` / `onUnload` | 生命周期动作或步骤 |
| `body` | 根节点 |
| `style` | 页面级样式（背景、padding） |

生命周期步骤（`onLoad` / `onShow`）在主机执行；`as` 绑定的结果由主机合并进 `statePatch` 下发。动作内部的 `as` 只进入动作局部上下文，不回写页面状态。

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
| `id` | 调试/测试定位用 |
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

### 4.5 样式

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

---

## 6. 动作

动作是“可复用的能力编排”。三种类型：

```json
{ "type": "declarative", "input": {...}, "steps": [...], "output": {...} }
{ "type": "agent", "prompt": "...", "input": {...}, "output": {...}, "tools": [...] }
{ "type": "flow", "flow": "flow_id_or_name", "input": {...} }
```

> 动作文件按 `action.schema.json#/definitions/action` 校验；页面事件按同文件的 `#/definitions/handler` 校验。

### 6.1 declarative

线性步骤，可带 `when`：

```json
{
  "type": "declarative",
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
| `call` | 能力名，必须在 `permissions` 中声明 |
| `args` | 参数，支持绑定 |
| `as` | 结果绑定到上下文变量 |
| `when` | 条件，false 跳过 |
| `onError` | `fail`（默认）/ `continue` / 指定提示 |

**v0 允许的 declarative 能力：**

| 能力 | 说明 |
|---|---|
| `storage.get` / `storage.set` / `storage.remove` / `storage.list` | 应用私有 KV/文档 |
| `ui.navigate` / `ui.back` / `ui.toast` / `ui.modal` / `ui.share` | 界面 |
| `net.request` | 白名单 HTTP |
| `clipboard.read` / `clipboard.write` | 剪贴板 |
| `pouch.read` / `pouch.write` | 主机储物袋，按 scope |
| `events.emit` | 应用内事件 |

`agent.chat`、`instructions.run`、`flow.start` 不放在 declarative 里，分别用 `agent` / `flow` 动作类型，便于授权和审计。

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
  "effects": [
    { "type": "toast", "text": "已添加" }
  ]
}
```

- `statePatch` 由 App 合并到页面 `state`；`data` 是动作返回值，供调用方和测试使用。
- 页面事件直接引用动作时，动作的 `output` 默认合并到页面 `state`；如果返回了 `statePatch`，只应用 `statePatch`，不再合并 `output`。
- `effects` 由主机返回，App 执行 UI 效果；避免动作直接操纵渲染树。
- 出错：`{ "ok": false, "error": { "code": "...", "message": "..." } }`。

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

- `scope` 用 `:` 追加。
- 未声明的能力调用直接拒绝，返回 `E_PERMISSION_DENIED`。
- 声明了也要经过用户授权（中高风险）。

**能力包与信任分级（决策 D9）：**

- 安装页按 `core` / `capture` / `media` / `reading` / `social` / `location` / `commerce` 聚合展示，底层仍逐 capability 授权；
- `official` / `community` / `unreviewed` 三级信任：未审核应用默认关闭 `media.session`、`notification.push`、`background.sync` 等常驻能力；
- 高风险能力保留用户可见确认；提前申请 OS 权限不替代应用级授权。

### 7.3 默认拒绝

- 无 `network.allow` → 所有网络调用拒绝。
- 无 `pouch.*` → 只能访问 `app:<app_id>` 自己的空间。
- 无 `agent.chat` → agent 动作不可用。
- 无 `media.play` → 所有播放调用拒绝。
- 无 `notification.local` → 通知调用拒绝，应用仍可打开。
- 安装时展示权限，用户可逐项拒绝；拒绝后应用仍可打开，但相关功能报错。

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

- 每个用例在隔离的临时存储里跑。
- 动作在主机执行；`state` 断言按子集匹配，比较的是动作返回的 `statePatch` 合并后的页面状态。
- Agent 动作在测试里用固定响应（`mocks`），不真实调用模型。
- 发布前必须全过。
- `app.test` 返回失败用例、差异、错误码。

---

## 10. 版本与发布

### 10.1 版本

- SemVer：`MAJOR.MINOR.PATCH`。
- 草稿有 `draftId`，可覆盖；发布版本不可变。
- 同一 `id` 的版本号只能递增。
- `minHostVersion` 不满足时拒绝安装。

### 10.2 发布检查

1. manifest schema 合法；
2. 所有页面/动作/资源存在；
3. 动作引用的能力都在 `permissions`；
4. 绑定表达式合法；
5. 测试全过；
6. 包大小、数量限制满足；
7. 发布密钥已配置，签名生成成功；
8. 公开分发时 `publisher.id ↔ keyId` 获得 channel attestation；
9. 权限相对于上一版本的变化已记录（新增能力不会自动授权）。

### 10.3 更新

- 安装者收到新版本提示；
- 低风险且无新增权限时可自动更新（用户设置）；
- 新增权限不自动授予，首次使用时询问（决策 D4）；
- 旧版本保留，支持回滚；回滚后的有效授权 = grant ∩ 目标版本 permissions；
- 主机可标记版本 `deprecated` / `blocked`。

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
| `E_ID_INVALID` | id 格式/冲突 |
| `E_VERSION_INVALID` | 版本不合法 |
| `E_PAGE_NOT_FOUND` | 页面缺失 |
| `E_PAGE_NODE_INVALID` | 组件/属性不合法 |
| `E_BINDING_INVALID` | 绑定表达式不合法（语法 / 未知函数 / 未知变量） |
| `E_BINDING_TYPE` | 绑定表达式类型不匹配（如非数字做算术、非布尔做逻辑） |
| `E_ACTION_NOT_FOUND` | 动作缺失 |
| `E_ACTION_INVALID` | 动作定义不合法 |
| `E_PERMISSION_MISSING` | 能力未声明 |
| `E_PERMISSION_DENIED` | 用户拒绝/策略拒绝 |
| `E_CAPABILITY_UNSUPPORTED` | 当前主机版本不支持该能力 |
| `E_RESOURCE_BUSY` | 音频/相机/麦克风被占用 |
| `E_NETWORK_DENIED` | 域名不在白名单 |
| `E_QUOTA_EXCEEDED` | 存储/调用配额超限 |
| `E_TEST_FAILED` | 回归测试失败 |
| `E_SIGNATURE_INVALID` | 签名/校验失败 |
| `E_RUNTIME_UNSUPPORTED` | 主机不支持该 runtime |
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

> T2 已独立立项（决策 D8）。本节只保留包结构与接口草案，作为两个项目的对齐契约，不在平台主线内实现。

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
6. 用户提修改 → `app.patch`。
7. `app.test` 跑回归。
8. `app.publish` 发布。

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
3. `filter` / `map` 的完整函数签名。
4. 多语言（`i18n/`）是否进 v0。
5. 主题 token 的完整集合。
6. 应用间调用（A 应用调用 B 应用）是否允许。

# 聊天页气泡长按菜单与指令入口体验优化方案

> 本文件是**已落地的实施记录**（保留在 `docs/proposals/` 便于按原路径追溯），
> 不是现役实现依据。§三 方案 3 已撤回，§四 文件清单 / §五 验收计划含历史文字，
> **一律以 §六「实现说明」为准**。

状态：方案 1 / 2 已实现（待真机验收）；方案 3 由 main `df92980b` 的会话抽屉重构接管，见 §六.5
范围：App（`shepaw/lib`、`shepaw/lib/l10n`、`shepaw/test` 及诊断文档 `shepaw/docs/diagnostics/`）。仅调整交互、菜单分层与入口布局，不改动协议、存储或主机侧逻辑。

---

## 一、背景与现状痛点

围绕聊天页消息气泡长按菜单与指令入口的排查发现三个明确痛点：

### 1. 气泡过大时难以取消菜单，且菜单位置偏远

- **取消受阻**：`lib/widgets/chat/message_long_press_handler.dart:139-163` 的 `_handleGlobalPointer` 为防止拖动选区手柄时误关菜单，将整块气泡 `_anchorRect().inflate(28)` 全部划为免关闭区。当 AI 回复占满整屏甚至超出一屏时，可视区域内几乎找不到气泡外的空白处可点。
- **缺少常规关闭途径**：当前仅响应气泡/菜单外的 `PointerDownEvent`，未处理**气泡内轻点**、**列表滚动**、**系统返回键**和桌面 **`Esc` 键**。
- **菜单飘远**：`lib/widgets/chat/message_context_menu.dart:270-288` 基于整块气泡 `anchorRect` 的顶边/底边定位；气泡超出一屏时，菜单会被 `clamp` 到屏幕最顶或最底，远离手指长按或鼠标右键的位置。

### 2. 长按菜单平铺堆砌，低频功能挤占高频操作

- `lib/widgets/chat/message_context_menu.dart:132-190` 对一条带 `trace_id` 的 Agent 消息一次性平铺 **7 个一级动作**：
  - 高频：`复制`、`回复`
  - 中低频：`转为玉简`、`沉淀为指令`
  - 极低频排障工具（占 3 个一级坑位）：`查看 Trace`、`复制诊断信息`、`打包日志并分享`
- `message_context_menu.dart:262-268` 在横排总宽超出屏幕时退化为竖排列表。手机端 7 项几乎必然溢出，退化成高达 `7 × 44 = 308px` 的长竖条，遮挡阅读并降低高频操作效率。

### 3. 右上角「沉淀指令」操作啰嗦，且页面内「指令」入口分散、同名异义

当前单个聊天页中与「指令」相关的入口出现了 **4 处**：

| 位置 | 当前形态 | 问题 |
|---|---|---|
| AppBar 右上角（`chat_screen.dart:3873, 4029`） | `PopupMenuButton` + `playlist_add_check_outlined` 图标 | 下拉菜单里**只有 1 个选项**（「沉淀为指令」），平白多一次点击；图标与底栏「指令集」完全相同；会话级低频动作占用宝贵的顶部一级栏位 |
| 输入区芯片条（`chat_input_area.dart:1343`） | 「指令集 ▾」Chip（含内置「沉淀指令」、新增、管理） | 合理的指令使用/管理主入口 |
| 输入框 `/` 面板（`chat_input_area.dart:2300`） | 键盘快捷唤起指令列表 | 合理的快捷方式，不占常驻视觉位 |
| 气泡长按菜单（`message_context_menu.dart:179`） | 「沉淀为指令」（打开新建指令页预填该条文本） | 与右上角**完全同名但行为不同**（右上角发内置提示词让 AI 总结对话，长按直接把单条消息填进编辑器） |

---

## 二、目标与非目标

目标：

- **大屏气泡一键可取消**：保留「长按即进入选区」的同时，支持气泡内轻点取消、列表滚动自动收起、系统返回键与桌面 `Esc` 键关闭；超大气泡就近锚定触点。
- **高频横排、低频收拢**：长按菜单一级横排控制在 3–4 项（移动端稳定单行横排），排障与单条存指令收进「更多」二级菜单且切换时不丢失当前选区。
- **指令入口唯一心智**：移除 AppBar 冗余图标，将「将当前讨论沉淀为指令」迁入右侧「更多」抽屉底部与「将当前讨论转为玉简」并列，并消除单条存指令与会话沉淀的命名歧义。

非目标（本次不做）：

- 不改动 `InstructionSetService` 内置沉淀指令的生成/执行协议与 tombstone 逻辑。
- 不改动输入区「指令集 ▾」Chip 与 `/` 快捷面板的功能与数据结构。
- 不削减任何排障能力（「查看 Trace」「复制诊断信息」「打包日志并分享」仍保留单条消息级上下文，仅调整菜单层级）。

---

## 三、详细设计

### 方案 1：长按菜单取消机制与就近锚点

#### 1.1 区分「气泡内轻点」与「拖拽选区手柄」

在 `MessageLongPressHandler` 中引入触点追踪状态，避免整块气泡锁死关闭：

- **长按触发手指隔离**：将 `LongPressGestureRecognizer` 由 `onLongPress` 改为 `onLongPressStart: (details)`，记录触发触点坐标 `_lastTriggerPosition` 与打开时间戳 `_menuShownAt`（桌面右键同理记录 `event.position`）。长按结束松手产生的 `PointerUpEvent` 不应触发关闭。
- **指针分发规则**（`_handleGlobalPointer` 扩展处理 `PointerDownEvent` / `PointerMoveEvent` / `PointerUpEvent` / `PointerCancelEvent`）：
  1. 若打开菜单后仍处于 `200ms` 宽限期，或 `_menuPanelRect` 尚未回传，忽略。
  2. `PointerDownEvent`：
     - 命中菜单区域 `_menuPanelRect!.inflate(12)`：放行给菜单自身按钮，清除待定轻点状态。
     - 位于菜单外 **且** 位于气泡外（`!onMessage`）：保持原有行为，**立即**调用 `_dismissActiveMenu()`。
     - 位于气泡内（`onMessage && !onMenu`）：不立即关闭（允许用户拖动选区手柄微调范围），记下 `_pendingBubbleTapPointer = event.pointer` 与 `_pendingBubbleTapDown = event.position`。
  3. `PointerMoveEvent`：
     - 若为 `_pendingBubbleTapPointer` 且 `(event.position - _pendingBubbleTapDown!).distance > kTouchSlop`（`18.0`），判定为拖拽选区手柄或滑动，清空 `_pendingBubbleTapPointer`。
  4. `PointerUpEvent`：
     - 若为 `_pendingBubbleTapPointer`（未超过位移阈值，即纯轻点气泡），清空状态并调用 `_dismissActiveMenu()`。
  5. `PointerCancelEvent`：
     - 若为 `_pendingBubbleTapPointer`，清空状态。

结果：无论气泡有多大，用户轻点气泡任意位置都能立刻收起菜单并取消高亮/选区；按住并拖动选区手柄调整文字范围的行为不受影响。

#### 1.2 列表滚动自动收起

- 在 `_showMenu` 成功挂载浮层时，通过 `Scrollable.maybeOf(context)?.position` 获取所属消息列表的 `ScrollPosition`（`ScrollablePositionedList` 内部亦提供标准 `ScrollPosition`）。
- 记录初始偏移 `_menuScrollOrigin = position.pixels`，注册监听 `_onScrollChanged`：
  - 当 `(position.pixels - _menuScrollOrigin!).abs() > 6.0` 时，调用 `_dismissActiveMenu()`。
  - 保留 `6.0px` 容差，防止长按后挂载 `SelectionArea` / `requestFocus` 引起的微小布局抖动误关菜单。
- `_onMenuDismissed` 与 `dispose` 时必须成对 `removeListener` 并置空引用，避免泄漏。

#### 1.3 返回键与桌面 `Esc` 键关闭

- **移动端系统返回键（Android Back / 侧滑返回）**：
  - 在 `MessageLongPressHandler.build` 中包裹：
    ```dart
    PopScope<Object?>(
      canPop: !_menuActive,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _menuActive) {
          _dismissActiveMenu();
        }
      },
      child: ...,
    )
    ```
  - 仅在 `_menuActive == true` 时拦截返回，按一次返回先收起长按菜单，再按才退出聊天页；菜单未打开时 `canPop: true`，零副作用。
- **桌面 `Esc` 键**：
  - 菜单打开时通过 `HardwareKeyboard.instance.addHandler(_handleKeyEvent)` 注册监听；收到 `KeyDownEvent` 且 `event.logicalKey == LogicalKeyboardKey.escape` 时调用 `_dismissActiveMenu()` 并返回 `true`（消费事件，不误触发页面级其他快捷键）。
  - 菜单关闭及 `dispose` 时成对移除 handler。

#### 1.4 超大气泡就近锚点定位

`showMessageContextMenu` 新增可选参数 `Offset? anchorTapPosition`（由 `onLongPressStart` 的 `details.globalPosition` 或右键 `event.position` 传入）：

- 计算安全可视区高度 `usableHeight = screenSize.height - padding.top - padding.bottom`。
- 判断是否启用「就近触点锚定」：
  - 条件：`anchorTapPosition != null && (anchorRect.height > usableHeight * 0.45 || anchorRect.top < padding.top || anchorRect.bottom > screenSize.height - padding.bottom)`。
  - 满足时，用触点构造紧凑虚拟锚点矩形：
    ```dart
    final effectiveAnchor = Rect.fromCenter(
      center: anchorTapPosition!,
      width: 24,
      height: 32,
    );
    ```
  - 否则（普通中小气泡），沿用原整块 `anchorRect`，菜单仍贴在气泡上方或下方，不遮挡气泡内容。
- 垂直方向判定：
  - `showAbove = effectiveAnchor.center.dy > padding.top + usableHeight * 0.4`（优先上方；若触点接近顶部则翻至下方），最终在安全区内 `clamp`。
- 箭头水平位置 `arrowLeft` 基于 `effectiveAnchor.center.dx` 计算，指向触点或气泡中心。

---

### 方案 2：长按菜单分层设计

#### 2.1 一级与二级条目划分

将 `showMessageContextMenu` 内部动作拆分为 `primaryActions` 与 `secondaryGroups`（业务组 + 诊断组）：

| 层级 | 分组 | 条目 | 显示条件 | 说明 |
|---|---|---|---|---|
| **一级横排** | 核心高频 | `复制` | 始终显示 | 优先复制当前选区，无选区时复制整条 |
| **一级横排** | 核心高频 | `回复` | `!message.from.isUser \|\| isGroupMode` | 优先引用当前选区，无选区时引用整条 |
| **一级横排** | 核心高频 | `转为玉简` | `onConvertToJadeSlip != null` | 保留现有一级入口与单测契约 |
| **一级横排** | 折叠入口 | `更多` | 二级动作非空 | 点击原地切换至二级面板 |
| **二级（更多）** | 业务沉淀 | `存为指令` | `onDistillInstruction != null` | 原「沉淀为指令」，改名消歧；带当前选区/整条进编辑器 |
| **二级（更多）** | 诊断排障 | `查看 Trace` | `onViewTrace != null` | 仅带 `trace_id` 的 Agent 消息显示 |
| **二级（更多）** | 诊断排障 | `复制诊断信息` | 始终显示 | 复制带 `channel_id / message_id / trace_id` 的自包含诊断文本 |
| **二级（更多）** | 诊断排障 | `打包日志并分享` | 始终显示 | 以当前消息为上下文打包日志并拉起系统分享 |

一级横排宽度核算（中文 `14px`，单按钮左右 padding `12px`）：
- 最多 4 项：`复制` (~52) + `回复` (~52) + `转为玉简` (~80) + `更多` (~52) + 分隔线与余量 ≈ `246px`。
- 即使在 `320px` 极窄手机屏（`maxMenuWidth = 296px`）也能稳定保持**单行横排**，不再退化成巨长竖条。
- 极端长文案语言（如超过 `maxMenuWidth`）仍保留原有自动降级竖排兜底，确保永不溢出。

#### 2.2 「更多」交互形态：同浮层原地切换（非 BottomSheet）

**关键设计决策**：点击「更多」后，在**同一个 `_MessageFloatingMenuOverlay` 浮层内原地切换为二级面板**，而不是关闭菜单后拉起 `showModalBottomSheet`。

原因：
1. **保持选区不断裂**：用户先划选局部文本，再点「更多 → 存为指令」时，浮层不销毁、`SelectionArea` 不失焦，选区内容能完整传给 `onDistillInstruction`（若关闭浮层弹 Sheet 会先触发 `_onMenuDismissed` 清掉选区）。
2. **操作距离最短**：二级面板仍在同一锚点附近弹出，视线与手指不必移至屏幕底部。
3. **可回退**：二级面板顶部提供紧凑的 `‹ 返回` 头部，误点「更多」可退回一级横排。

二级面板布局与边界处理：
- 视觉沿用深色浮层（`Color(0xFF4C4C4C)`，圆角 `8px`，带指示箭头），宽度按最长项自适应（`clamp(176.0, maxMenuWidth)`）。
- 顶部为 `‹ 返回`（高度 `38px`，弱化前景色 + 细分隔线）；下方依次渲染业务组与诊断组（两组均有条目时中间加 `0.5px` 细分隔线，避免视觉拥挤）。
- 切换至二级面板后，由于高度增大：
  1. 根据新 `panelHeight` 重新计算 `top` 并做安全区 `clamp`，保证整个二级面板完整落在屏幕内；
  2. 在 `addPostFrameCallback` 中重新调用 `_reportBounds()`，及时更新 `MessageLongPressHandler._menuPanelRect`，避免点击二级菜单下半部分时被 `_handleGlobalPointer` 误判为「外部点击」。

---

### 方案 3：聊天页指令入口收口与语义消歧

> **本节已被后续基线漂移部分取代，落地结论见 §六.5。** 以下为写方案时
> （`ddb20251`）的设计；真正合入时 main 已推进到 `df92980b`，由该提交自行
> 收口顶栏入口。仅「单条 / 会话命名消歧」保留，见 §六.4。

#### 3.1 收口前后对比

| 场景 / 用户意图 | 现状入口 | 优化后唯一入口 |
|---|---|---|
| 使用已有指令 / 新建 / 管理指令 | 输入区「指令集 ▾」Chip + `/` 面板 | **不变**：输入区「指令集 ▾」Chip + `/` 快捷唤起 |
| 把**当前整段讨论**沉淀成一条指令（让 AI 总结） | AppBar 右上角单选项 `PopupMenuButton`（与底栏图标撞车） | **迁入右侧「更多」抽屉底部 `footerActions`**，紧邻「将当前讨论转为玉简」 |
| 把**单条消息/选中片段**直接存为指令（直达编辑器） | 气泡长按一级菜单「沉淀为指令」（与右上角同名异义） | **收进气泡长按 → 「更多」→ 「存为指令」** |
| AppBar 右上角 | 「沉淀指令」图标 + 「更多」抽屉图标 | **仅保留「更多」抽屉图标**（桌面固定面板时自动隐藏） |

#### 3.2 具体改动点

1. **移除 AppBar 沉淀按钮**：
   - 删除 `lib/screens/chat_screen.dart` 中的 `_buildDistillMenuButton`（3873–3891 行）及 AppBar `actions` 中对它的引用（4029 行）。
2. **右侧抽屉底部新增会话级沉淀入口**：
   - 在 `chat_screen.dart` 构造 `ChatMoreDrawer` 的 `footerActions` 中（群聊 2714 行附近、单聊 2745 行附近），紧跟在「将当前讨论转为玉简」之后新增一项：
     - 图标：`Icons.auto_awesome_outlined`（与底部「指令集」的 `playlist_add_check_outlined` 区分，呼应 AI 总结沉淀语义）
     - 文案：新增独立 l10n key `chat_distillDiscussion`（中文「将当前讨论沉淀为指令」，英文 `"Distill discussion to instruction"`），与 `quickCreateConvertDiscussion`（「将当前讨论转为玉简」 / `"Convert discussion to slip"`）句式严格对称。
     - 回调：`() => unawaited(_triggerDistillInstruction())`（`ChatMoreDrawer` 自动处理抽屉关闭或桌面停靠面板保持；单聊/群聊、抽屉/桌面停靠面板共用同一构造方法，全平台自动一致）。
3. **单条消息转指令文案消歧**：
   - 新增独立 l10n key `chat_saveAsInstruction`（中文「存为指令」，英文 `"Save as instruction"`），用于气泡长按 → 更多中的单条消息直达编辑器动作；保留 `instructionSet_distill` 给指令集内置项等既有引用，避免牵连其他页面。

---

## 四、受影响文件清单（历史，以 §六 为准）

| 文件 | 改动摘要 |
|---|---|
| `shepaw/lib/widgets/chat/message_long_press_handler.dart` | 改用 `onLongPressStart` 记录触点；区分气泡内轻点与拖拽；监听 `ScrollPosition` 滚动收起；集成 `PopScope` 返回拦截与 `HardwareKeyboard` `Esc` 处理 |
| `shepaw/lib/widgets/chat/message_context_menu.dart` | 支持 `anchorTapPosition` 超大气泡就近锚定；拆分一级横排与「更多」二级面板并实现同浮层原地切换 + `onPanelBoundsChanged` 重报；二级按业务/诊断分组 |
| ~~`shepaw/lib/screens/chat_screen.dart`~~ | **已撤回**：main `df92980b` 重写了会话抽屉并自行收口顶栏入口，本方案 3 不再改动该文件（详见 §六.5） |
| `shepaw/lib/l10n/app_zh.arb` & `app_en.arb`（+ 三个生成文件） | 只新增 `chat_saveAsInstruction`（单条消息/选区直达编辑器）；复用 `common_more` / `common_back` 作「更多」「返回」文案。`chat_distillDiscussion` 已随方案 3 撤回删除 |
| `shepaw/docs/diagnostics/APP.md` & `CONTRACT.md` | 更新排障路径说明：由「长按消息 → 打包日志并分享 / 复制诊断信息」更新为「长按消息 → 更多 → 打包日志并分享 / 复制诊断信息」 |
| `shepaw/test/widgets/message_bubble_selection_test.dart` | 补充轻点气泡取消、拖动选区不取消、滚动取消、Esc / 返回键取消、超大气泡锚点测试 |
| `shepaw/test/screens/jade_slip_quick_create/message_context_menu_test.dart` | 验证「转为玉简」仍在一级菜单；补充「更多」展开、选区保留传给「存为指令」、诊断三项在二级菜单可触发等用例 |

---

## 五、测试与验收计划（历史，以 §六 为准）

### 自动化测试

1. **取消与手势回归（`message_bubble_selection_test.dart`）**：
   - 空闲气泡无 `SelectionArea`（回归抽屉手势不冲突）。
   - 长按弹出菜单后，在气泡内轻点（down → up 无位移）可关闭菜单并卸载 `SelectionArea`。
   - 长按弹出菜单后，在气泡内拖动超过 `kTouchSlop` 不会关闭菜单（保护选区手柄操作）。
   - 触发长按的手指抬起瞬间不会误关菜单。
   - 外层 `ListView` / `Scrollable` 滚动位移超过 `6px` 时自动关闭菜单。
   - 按 `Esc` 键关闭菜单并在焦点树之前截断（不让页面级 Shortcuts 同时触发）；系统返回（`maybePop`）优先关闭菜单而不是 pop 路由。
2. **菜单分层与选区延续（`message_context_menu_test.dart` 及新增用例）**：
   - Agent 带 `trace_id` 消息长按后，一级菜单仅展示 `复制 / 回复 / 转为玉简 / 更多`（单行横排），不直接平铺诊断项。
   - 点「更多」原地切至二级菜单，展示 `存为指令` 及分隔线下的 `查看 Trace / 复制诊断信息 / 打包日志并分享`；点 `‹ 返回` 可退回一级。座标边界 `onPanelBoundsChanged` 在切换后必须重报更高的矩形。
   - `查看 Trace` 回调有断言；`复制诊断信息` / `打包日志并分享` 的副作用涉及剪贴板 / 系统分享面板等平台通道，在 widget test 里只验证入口可见与层级，实际出包内容留真机 Checklist。
   - 已有局部选区时，点「更多 → 存为指令」仍能拿到选区片段而非整条消息（选区用可变 holder，若浮层被销毁 `onDismiss` 会清空它）。
   - 超大气泡（如高度 `1200px`，可视区 `800px`）传入 `anchorTapPosition` 时，浮层定位在触点附近而非飘到屏幕最顶/最底。
3. **入口收口验证 —— 转由 main 自带用例覆盖**：见 §六.5，`ChatScreen` 顶栏
   现在是两项的「当前讨论转化」菜单，`test/widgets/chat_screen_discussion_menu_test.dart`
   验证转玉简 + 沉淀指令同处一个菜单；本次新增的
   `chat_screen_distill_entry_test.dart` 因基线漂移已删除。
4. **门禁（按本轮约定只跑改动模块）**：
   - `flutter analyze` **0 error**；既有 info/warning 不新增（仓库基线约 654 条）。
   - 只跑 `test/widgets/message_bubble_selection_test.dart` 与
     `test/screens/jade_slip_quick_create/message_context_menu_test.dart`，全绿。
   - 若跑 `flutter test --exclude-tags=needs-plugins`，判定口径是「相对 pristine
     main **无新增失败**」而非绝对全绿：main 上 3 个陈旧用例仍红，见 §六.7。

### 手工验收 Checklist

- [ ] 移动端长文本 AI 回复（超过 2 屏）：在中间段落长按，菜单出现在手指附近；轻点文字直接取消；上下滑动列表自动取消；按系统返回键先关菜单不退页面。
- [ ] 移动端划选局部文字：拖动蓝点手柄调整范围时菜单不关闭；点「更多 → 存为指令」编辑器预填的是所选片段。
- [ ] 桌面端右键与长按：一级菜单单行清爽，按 `Esc` 立即关闭；顶栏「当前讨论转化」菜单可直接点「将当前讨论沉淀为指令」。
- [ ] 排障验证：长按任意消息 → 更多 → 「复制诊断信息」与「打包日志并分享」均携带正确的 `channel_id / message_id / trace_id`。

---

## 六、实现说明（相对方案的偏差）

1. **取消 200ms 墙钟宽限期，也不做 pointer-id 黑名单**：`DateTime.now()` 在
   widget test 里不走 FakeAsync，墙钟宽限期会让「气泡内轻点取消」永远测不到；
   慢抬手时也会误吞紧接着的一次轻点。更重要的是这段宽限期本来就多余：
   触发长按/右键的那次 `PointerDownEvent` 发生在浮层挂载之前，全局路由没收到，
   不会写入待定轻点记录，所以它后来的 move/up 天然不会触发收起。复审中一度
   引入的 `_triggerPointer` 黑名单反而有风险（Android 复用 pointer id、且该
   分支无法在 widget test 里构造），最终整体移除，改为「按 pointer 分账的
   待定轻点 + 最大位移 ≤6px 才算轻点」，同时覆盖多点触控与选区手柄微调。
2. **浮层加了测试锚点** `messageContextMenuPanelKey`（`message_context_menu.dart`
   的 `ValueKey`），用于判断菜单是否存在、取定位矩形，避免测试依赖文案/locale。
3. **复审补强（第 2 轮）**：
   - Esc 改用 `FocusManager.addEarlyKeyEventHandler` 返回 `KeyEventResult.handled`，
     真正截断焦点树；原先用 `HardwareKeyboard.addHandler` 返回 true 只能报告
     「已处理」，页面级 Shortcuts / 输入框 Esc 仍会同时触发。
   - Web 上点「更多」会被 `SelectableRegion` 的 `TapRegion.onTapOutside` 判成
     外部点击而清空选区；浮层包进同一个 `TapRegion(groupId: SelectableRegion)`。
   - 每次 `build` 后重报 `onPanelBoundsChanged`（窗口缩放 / 旋转 / 键盘会让
     left/top/width 重排，缓存矩形会过期）。
   - `TextPainter` 测量带 `MediaQuery.textScaler`；按钮文案加 `ellipsis`；
     安全区下边界计入 `viewInsets.bottom`；短视口先选能容纳面板的一侧、按
     clamp 后的实际落位决定箭头方向与是否隐藏。
   - 动作闭包通过 `getMessage()` 取点击时的 `Message`，不复制长按那一刻的
     流式半截文本；`closeMenu` 改为先摘浮层再执行回调，避免重复 `remove()`。
   - 二级分组先过滤空组，让 `barHeight` 与实际渲染的分隔线数量严格一致。
4. **英文文案消歧**：`chat_saveAsInstruction` 英文定为 `"Save message as instruction"`，
   与顶栏会话级 `chat_distillDiscussion`（`"Distill discussion to instruction"`）
   不同名；中文为「存为指令」vs「将当前讨论沉淀为指令」，单条 / 会话两种语义
   不再混淆。会话级文案与 `quickCreateConvertDiscussion`（「将当前讨论转为玉简」）
   句式对称，见 §六.8。
5. **方案 3 被 main 基线漂移接管（重要）**：本方案写于 `ddb20251`，实现期间 main
   被 `df92980b`「会话抽屉重构为横向来源胶囊 + 操作入口归位」推进。该提交：
   - 废弃了 `ChatMoreDrawer.footerActions`（仅留兼容参数、不再传入），操作入口改到
     `headerIconActions` / `headerMenuActions`；
   - 把原来「只有 1 个选项、图标撞车」的顶栏沉淀按钮重写成**两项**的「当前讨论转化」
     菜单（转玉简 + 沉淀为指令），图标换成 `auto_awesome_outlined`，并自带
     `test/widgets/chat_screen_discussion_menu_test.dart`；
   - 新增 11 个 `folder_*` / `chat_discussionTools` l10n key。

   若继续按本方案删掉顶栏按钮、把沉淀塞回抽屉，等于回退刚合入的设计、让 main 自带
   用例失败，并制造「顶栏 + 抽屉」两处重复入口，反而违背「入口唯一心智」。因此
   **撤回本方案 3 的 `chat_screen.dart` 改动**（该文件与 main 完全一致）、删除
   `chat_distillDiscussion` 词条与 `chat_screen_distill_entry_test.dart`；方案 3 的
   剩余目标「消除单条存指令与会话沉淀的命名歧义」由 §六.4 的单条改名达成。
   （后续复审又把 `chat_distillDiscussion` 作为顶栏第二项文案恢复，见 §六.8；
   迁移抽屉入口的部分仍然撤回。）
6. **已知基线失败**（与本次改动无关，在 pristine `main` 上同样复现）：
   `jade_slip_flow_dispatch_test.dart` / `jade_slip_handoff_test.dart` 的
   「修改」断言，与 `instruction_set_screen_test.dart` 的
   `full journey` 断言；系 `ddb20251`「玉简选人改为下拉」后用例未跟进。
   本轮按约定只跑改动模块用例，不修别人的陈旧用例。
7. **已知边界（不阻塞合入，需真机确认）**：
   - `PopScope(canPop:false)` 会让 `ModalRoute.popGestureEnabled` 变 false，
     菜单打开期间 iOS 侧滑返回手势被禁用；滚动只收浮层后的「选区态」同样
     `canPop:false`，没有可见菜单时侧滑也无效，手感需真机重点体验。要恢复
     iOS 侧滑需把拦截上移到 `ChatScreen` 单点，属另一次改动；Android 返回键、
     气泡内轻点、Esc 等其它关闭途径均可用。
   - 流式消息持续重建时，动作闭包已改为取点击时的 `Message`；一级条目的
     可见性（回复 / 查看 Trace）仍按菜单打开那一刻决定。
   - 「轻点」阈值取 6px（不是 `kTouchSlop` 18px），因为选区手柄微调常只有
     5–15px；代价是 7–18px 抖动的轻点会被当成拖拽而不收起，此时可点气泡外
     或再点一次。需真机按手感校准。
   - 浮层边界在首帧 post-frame 回调里回报；若用户在那一帧之前就完成一次
     气泡内轻点，down 会被忽略、up 无 pending，需要再点一次。真机几乎不可
     能命中，且不影响其它取消途径。
8. **复审修复（第 3 轮，P1/P2 + 文案对齐）**：
   - 系统大字号：横排 / 竖排 / 二级返回栏高度按 `_labelLineHeight`（实测量
     包含 `MediaQuery.textScaler` 与中文 fallback 字体 metrics）反推，横排按钮
     改为 `Align` 居中、占满横栏，不再用固定 `vertical: 11` 撑高度；返回栏
     文案补 `Flexible` + `ellipsis`。
   - `deactivate()` 补清 `_menuClosing` / `_graceCheckPending` /
     `_visibilityCheckPending` / `_lastTriggerPosition` 并 bump
     `_graceGeneration`，停用即回到干净初始态。
   - 气泡免关区从四边 `inflate(28)` 改成左右 / 顶部 28、底部 48
     （`_dismissGuardRect`），给末行文字下方的选区水滴手柄留落点；widget
     test 覆盖「底边外 36px 起手拖手柄不误关菜单」。
   - 顶栏 ✨ 两项菜单保留（`_buildDiscussionToolsButton`），第二项改用恢复的
     `chat_distillDiscussion`（中「将当前讨论沉淀为指令」/ 英
     `"Distill discussion to instruction"`），与 `quickCreateConvertDiscussion`
     句式对称；`instructionSet_distill` 留给指令集内置项，不再承担会话级文案。

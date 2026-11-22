# AI 应用能力矩阵

> 状态：Draft v0.1（决策 D9）
> 日期：2026-11-22
> 关联：`docs/ai_app_platform_rfc.md`、`docs/ai_app_spec_v0.md`、`docs/ai_app_decisions.md`

**目标：主流品类都能用声明式应用实现；任何“品类做不了”都登记为平台缺陷，而不是让应用作者自己绕。**

“完整”指能力面覆盖主流 App 的功能，不指绕过 OS 沙箱、应用商店审核和用户授权。所有能力都经能力网关，具备授权、审计、配额和撤销。

---

## 1. 能力分层

| 层 | 提供方 | 例子 | 授权方 |
|---|---|---|---|
| 设备能力 | App 原生模块 | 相机、麦克风、定位、相册、媒体播放、通知 | 主机判定，App 执行 |
| 主机能力 | `shepaw-cli` | storage、pouch、Agent、Flow、网络代理、文档解析 | 主机 |
| 平台服务 | 主机 / `channel` | 身份、推送、支付、地图、搜索、CDN、定时任务 | 主机 / 平台 |

小程序不直接持有设备句柄、网络连接或长期令牌。每次调用由主机签发短期能力令牌，App 校验后执行，并回传审计事件（决策 D4、D9）。

---

## 2. 能力清单

### 2.1 设备能力

| capability | 风险 | 授权粒度 | 阶段 | 说明 |
|---|---|---|---|---|
| `device.camera` | high | 每次会话 | 已有 | 拍照/录像；释放后不可继续采集 |
| `device.location` | high | 每次会话 | 已有 | 前台定位；后台定位暂不开放 |
| `device.file` | high | 每次选择 | 已有 | 系统文件选择器；只返回用户选中的文件 |
| `device.gallery` | medium | 每应用 | Wave 1 | 相册选择器；不做全库扫描 |
| `device.microphone` | high | 每次会话 | Wave 1 | 录音；与 `media.record` 共用 |
| `device.sensors` | medium | 每应用 | Wave 2 | 加速度/陀螺仪；前台使用 |
| `device.bluetooth` | high | 每次会话 | Wave 2 | 外设连接；需要单独说明用途 |
| `device.nfc` | high | 每次会话 | Wave 3 | 读卡/碰一碰；平台审核 |
| `device.health` | critical | 每次 + 审核 | Wave 3 | HealthKit / Health Connect；单独合规评估 |

### 2.2 媒体与通知

| capability | 风险 | 授权粒度 | 阶段 | 说明 |
|---|---|---|---|---|
| `media.play` | high | 每应用 | Wave 1 | 播放本地/远程音频，返回 `session_id` |
| `media.session` | high | 每应用 + 审核 | Wave 1 | 后台播放、锁屏控制、音频焦点 |
| `media.stream` | high | 每应用 | Wave 2 | HLS/分段流；域名白名单 + 带宽配额 |
| `media.cache` | medium | 每应用 | Wave 1 | 媒体离线缓存；独立配额，默认 500MB |
| `media.record` | high | 每次会话 | Wave 1 | 录音/录像；与 `device.microphone` 二选一 |
| `speech.tts` | medium | 每应用 | Wave 2 | 文本转语音；有声书、朗读 |
| `speech.asr` | high | 每次会话 | Wave 2 | 语音转文字；麦克风权限叠加 |
| `notification.local` | medium | 每应用 | Wave 1 | 本地通知；每应用独立通道 |
| `notification.push` | high | 每应用 | Wave 2 | 平台推送；需要用户显式订阅 |
| `schedule.local` | medium | 每应用 | Wave 1 | 本地定时任务；受 OS 后台限制，尽力而为 |
| `background.sync` | high | 每应用 + 审核 | Wave 2 | 后台同步；有每日配额和系统限制 |

### 2.3 主机能力

| capability | 风险 | 阶段 | 说明 |
|---|---|---|---|
| `storage.read` / `storage.write` | low | 已有 | 应用私有 KV/文档，默认 20MB，可配置到 200MB |
| `pouch.read` | medium | 已有 | 按 scope 读 |
| `pouch.write` | high | 已有 | 按 scope 写 |
| `agent.chat` | high | 已有 | Agent 动作；会话隔离 |
| `instructions.run` | high | 已有 | 执行指令；权限求交 |
| `flow.start` | high | 已有 | 启动 Flow；权限求交 |
| `net.request` | high | 已有 | 白名单域名请求；主机代理 |
| `events.emit` | low | 已有 | 应用内事件 |
| `document.import` | medium | Wave 1 | TXT/Markdown 解析为章节；EPUB/PDF 在 Wave 2 |
| `identity.current` | low | Wave 2 | 读取当前用户/设备标识，不暴露凭据 |
| `search.platform` | low | Wave 3 | 平台内搜索（应用、内容） |
| `payment.request` | critical | Wave 3 | 平台支付；不接触支付凭据 |
| `map.open` / `map.route` | medium | Wave 3 | 打开地图、路线规划；平台组件 |
| `analytics.app` | low | Wave 1 | 应用自有埋点，用户可关闭 |

### 2.4 平台服务

这些不是单个 capability，而是共享后端能力。小程序调用平台服务，不自建后端（决策 D1）。

| 服务 | 内容 | 阶段 |
|---|---|---|
| 身份 | 用户、设备、应用安装身份 | Wave 2 |
| 推送 | APNs / FCM / 厂商通道，按应用分通道 | Wave 2 |
| 文件与 CDN | 大文件、媒体、图片托管与分发 | Wave 2 |
| 定时任务 | 服务端定时触发，补本地调度的不足 | Wave 2 |
| 支付 | 订单、支付、退款、对账 | Wave 3 |
| 地图 | 地点搜索、路线、静态图 | Wave 3 |
| 搜索 | 应用与内容索引 | Wave 3 |
| AI 网关 | 模型路由、配额、审计 | 已有（主机） |
| App Service | 例外：应用自带公网服务，显式声明、单独授权、平台代理 | Phase 4 |

---

## 3. 能力包

安装页不逐条列几十个能力，而是按包展示；底层仍逐 capability 授权。

| 包 | 包含 | 典型应用 |
|---|---|---|
| `core` | storage、ui、events | 所有应用 |
| `capture` | camera、gallery、file、microphone | 拍照、扫描、打卡 |
| `media` | play、session、stream、cache、notification.local | 音乐、播客、有声书 |
| `reading` | document.import、storage、media.play（可选） | 读书、文档 |
| `social` | identity、push、background.sync、gallery | 社区、消息 |
| `location` | location、map | 出行、门店、打卡 |
| `commerce` | payment、map、search、notification | 电商、票务 |

能力包只是展示与预授权单位，不是新的权限模型。

---

## 4. 信任分级与预授权

| 审核状态 | 低风险 | 中风险 | 高风险 | 常驻能力 |
|---|---|---|---|---|
| `official` | 自动 | 预授权 | 首次使用确认 | 审核后开放 |
| `community` | 自动 | 安装时确认 | 首次使用确认 | 审核后开放 |
| `unreviewed` | 自动 | 首次使用确认 | 每次使用确认 | 默认关闭（后台、通知、媒体会话） |

规则：

- 高风险能力永远保留用户可见的确认，不因“提前申请”而消失。
- 常驻能力（`media.session`、`notification.push`、`background.sync`）必须经过审核，避免未审核应用长期占用系统资源。
- 用户撤销后立即生效；正在执行的会话允许自然结束。
- 官方模板和系统应用可以走更宽的预授权，但仍受资源仲裁和审计约束。

---

## 5. 资源仲裁

| 资源 | 规则 |
|---|---|
| 音频焦点 | 同一时间一个前台会话；切换时 pause/duck；锁屏 Now Playing 归因到应用 |
| 相机 / 麦克风 | 独占；应用进入后台立即释放 |
| 通知 | 每应用独立通道；按应用限流，默认每天 5 条 |
| 后台任务 | 每应用每日配额；受 OS 限制，不承诺实时 |
| 媒体缓存 | 独立配额，默认 500MB；用户可清理 |
| 网络 | 每应用带宽/请求频率配额；流媒体单独计量 |
| 存储 | 默认 20MB，可配置到 200MB；超限拒绝写入 |

---

## 6. 分阶段交付

| 波次 | 阶段 | 能力 | 退出标准 |
|---|---|---|---|
| Wave 1 | 随 Phase 2 | media.play/session/cache、notification.local、schedule.local、document.import（TXT/MD）、device.gallery、device.microphone、analytics.app | 打卡能自动提醒；读书能导入 TXT/MD；音乐能后台播放本地/远程音频 |
| Wave 2 | 随 Phase 3 | media.stream、speech.tts/asr、notification.push、background.sync、identity.current、device.sensors、device.bluetooth、document.import（EPUB/PDF） | 有声书、社交动态、消息推送、可穿戴外设可用 |
| Wave 3 | 随 Phase 4 | payment、map、search.platform、device.nfc、device.health、App Service | 电商、出行、票务、健康类应用可用 |

每个波次都必须同时交付：能力网关、授权 UI、审计、配额、资源仲裁、回归用例。只加 API 不加治理，不算交付。

---

## 7. 品类覆盖

| 品类 | Wave 1 后 | Wave 2 后 | Wave 3 后 |
|---|---|---|---|
| 打卡/习惯 | ✅ 完整（含提醒） | — | — |
| 待办/记账/工具 | ✅ 完整 | — | — |
| 读书 | ✅ TXT/MD | ✅ EPUB/PDF、TTS | — |
| 音乐/播客 | ✅ 本地/远程播放、后台 | ✅ 流媒体、缓存策略 | — |
| 拍摄/扫描 | ✅ 相机、相册、文件 | ✅ 图像处理扩展 | — |
| 社交/消息 | 部分 | ✅ 身份、推送、后台同步 | — |
| 电商/票务 | 部分 | 部分 | ✅ 支付、地图、搜索 |
| 游戏 | T2 独立立项 | — | — |

---

## 8. 能力缺口流程

1. 应用作者或惜宝在 `app.validate` 中收到 `E_CAPABILITY_UNSUPPORTED`。
2. 主机记录缺口：品类、场景、需要的能力、临时替代方案。
3. 平台按“影响品类数 × 使用频率”排序，进入下一波次。
4. 新能力必须先定义 provider、风险、授权、审计、配额，再实现。
5. 能用平台服务解决的，不新增设备能力；能用组合能力解决的，不新增底层 API。

---

## 9. 验收

平台能力完备性用“能否做出完整应用”验收，而不是用 API 数量：

- 打卡应用：创建任务、每日提醒、连续天数、拍照/定位打卡、统计。
- 读书应用：导入 TXT/MD、章节目录、阅读进度、书签、字号主题。
- 音乐应用：本地/远程播放、播放列表、后台播放、锁屏控制、离线缓存。
- 社交应用：身份、发帖、图片、评论、推送、后台同步。

任一品类在目标波次后仍无法实现，视为平台缺陷，而不是应用限制。

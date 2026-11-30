## 4. 基础设施层（`shepaw-cli` 主机 Hub 与 Channel 隧道）

用户不一定关心这一层，但当他们问「外部 Agent 怎么接入」「电脑端 Hub 是什么」「外网怎么连回家里电脑」「Channel 是什么」时，用这节解释。

### 4.1 `shepaw-cli`（Rust 本机 Hub）

**定位**：跑在用户电脑上的**唯一在役本机 Hub**（老的 TypeScript `agent-bridge` / `shepaw-hub` 已废弃）。手机和桌面 App 通过 `/peer/ws` 连入 Hub，由 Hub 在本机承载身份、Pouch v4 储物袋、惜宝（She）、群与工作流引擎以及第三方编码 Agent。

**两种协议（不要混用）：**

| 协议 | 用途 |
|------|------|
| **Shepaw ACP v2.1** | App ⇄ `shepaw-cli` 主机的 wire 协议（WebSocket `/peer/ws` + `Noise_IK_25519_ChaChaPoly_BLAKE2b` 加密）。按设备公钥白名单授权，无共享 Token；配对二维码含指纹与一次性配对码。 |
| **业界 ACP** | `shepaw-cli` ⇄ 上游编码 Agent 子进程（Claude Code、Codex、Cursor、OpenCode、DeepSeek Harness、Gemini、Qwen 等）的本机 stdio JSON-RPC 协议。 |

**常用命令（给用户的操作指引）：**

- 启动/停止后台 Hub：`shepaw start` / `shepaw stop`（默认监听 `0.0.0.0:18793`，端口被占时自动顺延）。
- 生成配对二维码：`shepaw pair`，手机 App 扫码即可配对并发现主机上的惜宝与所有 Agent 实例。
- 工作节点接入：其他电脑可用 `shepaw join` 配对后运行 `shepaw node run`，把该机器上的 Agent 挂到主 Hub 下统一调度。
- 诊断排查：`shepaw diag sop` / `shepaw diag scan`。

**桌面版 App**：启动后会自动检测本机是否已安装/运行 `shepaw-cli` 主机，引导启动或接入已有储物袋主机；配对成功后主机上的 Agent 自动出现在通讯录。

### 4.2 Channel 服务

**定位**：`shepaw`（App）与 `shepaw-cli`（本机 Hub）之间的 **NAT 隧道传输层** + **官方模型目录服务**，不是代理身份，也不是对话参与方。

| 能力 | 说明 |
|------|------|
| **NAT 隧道（主）** | `WS /tunnel/connect` 长连接与 `/proxy/<channelId>/*` 转发，让位于 NAT 后的本机 Hub 在外网保持可达。服务端只透传 Noise 加密流量，看不到明文。 |
| **模型目录** | 提供 `/api/v1/models` 公开目录，供 App 一键导入官方模型列表。 |

- **隧道不是身份**：设备身份始终由 Noise 公钥白名单决定，隧道仅负责跨网传输。
- **用户侧开关不在系统设置**：配对页 → **我的二维码** →「外网连接」（见 [2.6](02-user-operations.md#26-设备配对与-p2p--she-网络)）。
- **断线恢复机制**：会话记录由 `shepaw-cli` 主机权威持有。手机断线重连后会自动按游标增量拉取历史并续传未完成回合（早期云端收件箱/mailbox 已下线）。

**部署要点**：Go 服务，默认端口 8080，SQLite（或 Postgres），支持 `--no-login` 本机免登录快速体验与 Docker Compose 部署。

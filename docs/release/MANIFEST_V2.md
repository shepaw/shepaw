# ShePaw 更新清单 v2（唯一契约）

本文件是 App（Dart）、主机 CLI（Rust）、发布脚本（Python/OpenSSL）三方共同遵守的规范。
改动任一处逻辑，必须同步另外两处与本文档。

## 1. 字段

| 字段 | 类型 | 必填 | 说明 |
|---|---|---|---|
| `schemaVersion` | int | 是 | 固定 `2`；`1`/缺失一律拒绝 |
| `channel` | string | 是 | `stable` / `beta` |
| `platform` | string | 是 | `macos` / `android` / `ios` / `windows` / `linux` |
| `arch` | string | 是 | `universal` / `arm64` / `x86_64` / `aarch64`；macOS App 固定 `universal` |
| `version` | string | 是 | `x.y.z`，严格三段数字。**App 清单**取 `pubspec.yaml`；**CLI 清单**取 CLI 二进制 `--version`（或显式版本声明），绝不取 App 版本 |
| `buildNumber` | string | 是 | 十进制字符串 |
| `seq` | int | 是 | 单调递增序号，客户端持久化「已见最大 seq」，拒绝重放与降级；同一批发布的所有清单必须相同 |
| `releaseDate` | string | 是 | ISO8601 UTC |
| `expiry` | string | 否 | ISO8601 UTC；过期清单直接拒绝 |
| `downloadUrl` | string | 是 | 仅 HTTPS + 下载 host 白名单；**iOS store 清单例外**：写商店地址，走 §2.2 独立白名单 |
| `fileSize` | int | 是 | 实际字节数，下载后强比对；iOS store 清单用 `1` 占位（不下载、不实算） |
| `checksum` | string | 是 | `sha256:<64 hex>`；iOS store 清单用 `sha256:<64 个 0>` 占位（不下载、不实算） |
| `signature` | string | 是 | `ed25519:<base64>`，覆盖下方规范载荷（清单签名） |
| `packageSignature` | string | CLI 清单必填 | `ed25519:<base64>`，覆盖**下载到的二进制字节**；与 `signature` 不是同一对象，但**使用同一把密钥**签发 |
| `isMandatory` | bool | 是 | 强制更新 |
| `rollout` | int | 是 | 0–100，按安装 ID 哈希确定性分桶（算法见 §3.1，三端必须一致） |
| `yanked` | bool | 是 | 撤回：停止提示、清理 pending |
| `minSupportedVersion` | string | 否 | 严格 `^\d+\.\d+\.\d+$`；低于此版本的客户端必须强制升级；禁止空白/前后空格 |
| `minCliVersion` | string | 否 | 严格 `^\d+\.\d+\.\d+$`；App 校验内置/已安装 CLI 的兼容性；禁止空白/前后空格 |
| `minMacOSVersion` / `minAndroidSdk` | string/int | 否 | 从构建配置读取，不再硬编码 |
| `description` | string | 是 | 展示文案 |

`buildNumber`、`seq`、`expiry`、`yanked`、`rollout`、`minSupportedVersion`、
`minCliVersion` 都必须进入签名载荷，否则清单可被篡改以绕过版本决策。

**不在载荷内的字段一律不得用于任何安全/版本决策**：
`description` 纯文本展示（不得解析链接、不得当作指令）、
`minMacOSVersion` / `minAndroidSdk` 仅展示构建配置、
`packageSignature` 由客户端独立对二进制字节验签（自引用故不入载荷）。
若将来某个字段要参与决策，必须先进载荷并同步三端实现，否则视为缺陷。
签名载荷由 18 行固定行序构成（见 §2），新增字段需同步 Python / Dart / Rust
三处 `PAYLOAD_FIELDS` / `kManifestPayloadFields` / `canonical_payload`，
并重新签发全部在服清单与 `test/fixtures/manifest_v2_sample.json`。

**整数上界**：`schemaVersion` / `seq` / `fileSize` / `rollout` 以及
`version`、`buildNumber`、两个可选版本字段的每一段，都必须是 `0..2^53-1`
的十进制整数。三端各自实现：Python `MAX_JSON_INT`、Rust `MAX_MANIFEST_INT`、
Dart `kMaxManifestInt`。发布门禁先验后签，客户端也各自拒绝越界值；否则
`seq=2^60` 会把「已见最大 seq」顶死、`rollout=2^60` 会饱和成全量放量。

**URL 归一化**：三端统一「整串拒控制字符（含 DEL）/空白/反斜杠」，
`@` / `%` 只在 authority 里拒（path/query 的百分号编码合法，GitHub Release
签名跳转常带 `%2F`），显式端口只接受字面 `:443`。见 §2.1、§2.2。

## 2. 规范载荷（canonical payload）

签名对象是下面这个字符串的 UTF-8 字节，**行序固定、无尾随换行**：

```
shepaw-update-manifest-v2
{schemaVersion}
{channel}
{platform}
{arch}
{version}
{buildNumber}
{seq}
{releaseDate}
{expiry}
{downloadUrl}
{fileSize}
{checksum}
{isMandatory}
{rollout}
{yanked}
{minSupportedVersion}
{minCliVersion}
```

规则：

- 用 `\n` 连接，第一行为固定前缀，最后一行之后**不加**换行。
- int 用十进制；bool 用 `true` / `false`；可选字段缺失时填空字符串 `""`。
- 字段值原样使用（URL、hex、日期），不做 URL 编码、不做大小写归一化。
- `minSupportedVersion` / `minCliVersion` 若出现必须严格匹配 `^\d+\.\d+\.\d+$`；
  三端都**不做 trim**（Python `canonical_payload()` / Dart / Rust 均原样写值），
  带首尾空格或纯空白的非法值在签发/校验阶段直接拒绝。

签名 = `base64( Ed25519.sign( UTF8(payload), privateKey ) )`，写入 `signature` 字段时加前缀 `ed25519:`。

公钥（32 字节 hex）：`3054fa4d95c9caeaefbac350cbe994968b2fb3c366eb1c81404421bdced55163`
对应私钥在 `data/update_signing_key.pem`（`data/**` 已 gitignore，绝不入库）。
**全系统只用这一把密钥**：App 清单签名、CLI 清单签名、CLI 二进制包签名（原 `RELEASE_UPDATE_PUBLIC_KEY` 一并替换为该公钥）。
轮换密钥需同时更新：Dart `lib/services/update_signature.dart`、Rust `crates/cli/src/update.rs`、
`tool/update_public_key.hex`，并重新签发全部在服清单与 CLI 包。

## 2.1 下载 URL 白名单（三端一致）

只允许 `https://`、host 属于上表、且**不带非 443 显式端口**：

```
release.shepaw.com
github.com
objects.githubusercontent.com
release-assets.githubusercontent.com
```

App 的清单检查地址、App/CLI 的 `downloadUrl`、**非 iOS** 的发布门禁 `verify_release.sh`
用同一份白名单；
重定向必须逐跳重新校验（GitHub Release 资产会跳转到 `objects`/`release-assets` 域名），
并额外核对 `%{url_effective}` 的最终 host；禁止 `curl -L` 盲跟随到白名单外主机。

## 2.2 iOS 商店 URL 白名单（capability=store）

`platform == "ios"` 的清单不下载：`downloadUrl` 直接写商店地址，客户端
（`isAllowedStoreUrl`）与发布端（`manifest_sign.py validate_store_url`）必须同口径：

```
scheme : https（可带 :443） 或 itms-apps（不允许端口）
host   : apps.apple.com / testflight.apple.com / itunes.apple.com
拒绝   : userinfo、控制字符/空白、其它 scheme/host/端口
```

商店地址不走 §2.1 的下载 host 白名单，也不受下载文件扩展名白名单约束。
`fileSize=1`、`checksum=sha256:<64 个 0>` 是**签名载荷里的占位值**，不代表真实文件；
`verify_release.sh` 对 iOS 清单仍校验 schema / 签名 / expiry / seq / 商店 URL 白名单，
但跳过本地同名产物与 size/sha256 实算比对，`--online` 也跳过下载物比对。

## 3. 客户端决策顺序（拒绝优先）

1. `schemaVersion == 2`，JSON 字段类型合法，必填字段齐全。
2. 验签（公钥内置），失败即拒绝并清缓存。
3. `platform` / `arch` 与本机匹配；`downloadUrl` 为 HTTPS 且在 host 白名单内。
4. `expiry` 未过期；`seq > 本机已见最大 seq`（否则视为重放，拒绝）。
5. `yanked == true` → 清 pending/缓存/提示撤回，不安装。
6. `rollout` 分桶：`bucket = u32_be(sha256(UTF8(installId))[0..4]) % 100`；`bucket < rollout` 才继续。算法细则见 §3.1。
7. `minSupportedVersion` → 本机低于它则视为强制更新。
8. `version + buildNumber` 严格高于本机才有更新；同版本不同 build 也算更新。
9. `checksum` 必填且为 `sha256:`；下载后同时比对 `fileSize` 与 sha256。
10. 安装/打开前重新验一次文件；只有确认成功才清 pending。

## 3.1 rollout 分桶算法（R3#11，三端写死）

```
digest = sha256(UTF8(installId))          # installId 不做大小写/空白归一化
n      = (digest[0] << 24) | (digest[1] << 16) | (digest[2] << 8) | digest[3]
bucket = n % 100                          # 前 4 字节按大端 u32，不是 u64、不是小端
```

- 命中条件恒为 `bucket < rollout`（`rollout=100` 全量、`rollout=0` 全不命中）。
- **App（Dart）`UpdateService.rolloutBucket`、主机 CLI（Rust）`crates/cli/src/update.rs`、
  Python 发布门禁/夹具三者必须采用同一口径**：`sha256(installId)` 前 **4** 字节、
  **大端** u32、`% 100`。Rust 侧原先用前 8 字节 u64，必须改为本口径。
- 跨端夹具（同一 installId 必须在三端得到同一个 bucket）：

  | installId | digest[0..4] | u32 大端 | bucket |
  |---|---|---|---|
  | `""` | `e3b0c442` | 3820012610 | 10 |
  | `device-1` | `03204de9` | 52448745 | 45 |
  | `shepaw-install-id` | `cfbef820` | 3485399072 | 72 |
  | `0000` | `9af15b33` | 2599508787 | 87 |
  | `0001` | `888b19a4` | 2290817444 | 44 |

  `installId` 为空串也按 `UTF8("")` 的正常 sha256 计算，不得改成随机分桶。

## 4. 平台能力表

| 平台 | 能力 | 行为 |
|---|---|---|
| Android | `install` | 下载 APK → 校验 → `OpenFile.open` 交系统安装器 → 版本变化后清 pending |
| macOS | `guide` | 下载 `.tar.gz` → 校验 → Finder 中显示 → 明确「解压并替换 ShePaw.app」指引，**不声称自动安装** |
| iOS | `store` | 不下载，直接 `launchUrl` 商店地址（持久化 storeUrl）。生成方式：`tool/write_update_manifest.sh --platforms ios --store-url https://apps.apple.com/app/id...`；不要求本地产物，`fileSize`/`checksum` 用 §2.2 占位值 |
| Windows / Linux | `download` | 下载并校验，给出下载页链接；**不执行下载物**、不 `exit(0)` |

## 5. 发布流程

```
build_all.sh → tool/write_update_manifest.sh（精确匹配产物 + 签名；只清本次平台清单）
            → tool/write_cli_manifests.sh（CLI 二进制 --version 定版 + 字节签名；可选）
            → tool/verify_release.sh --min-seq <上次seq>（本地/线上校验）
            → tool/publish_release.sh --min-seq <上次seq>（上传资产与 JSON，可插拔命令）
            → tool/verify_release.sh --online（上传后冒烟）
            → 灰度 rollout → 全量
```

发布门禁：tag、`pubspec.yaml`、产物文件名、产物内版本、清单字段六者一致；
每个 `downloadUrl` 必须 HEAD/GET 200 且 size/sha256 与清单一致；签名必须由私钥签发。

补充硬门禁（R2/R3）：

- **版本权威分离**：App 清单 `version` = `pubspec.yaml` 的 App 版本；CLI 清单 `version` =
  CLI 二进制 `--version` 的 `x.y.z`。CLI 清单不得使用 App 版本，否则
  `minSupportedVersion` 的强制更新比较恒真。`--version` / `--cli-version` 覆盖必须与
  可运行二进制的 `--version` 输出一致；CI 禁用覆盖；无版本信息的文件不得签名。
- **清单矩阵完整**：`verify_release.sh` / `publish_release.sh` 默认要求
  `--platforms` 声明的每份 `latest-<platform>.json` 与四份
  `latest-cli-<os>-<arch>.json` 同时存在；缺任一、或目录里有非本次期望的遗留清单，
  一律拒绝。只发 App 时须显式 `--no-expect-cli` 并清理残留的 CLI 清单。
- **防重放**：`manifest_sign.py validate_manifest` 只保证 `seq > 0`；发布门禁另用
  `--min-seq <上次发布 seq>`（CI 变量 `LAST_RELEASE_SEQ`）要求每份 `seq > min-seq`，
  且同一批清单的 `seq` 必须完全一致。生成器清理输出目录时只删本次 App 平台清单，
  绝不删 `latest-cli-*.json`。
- **线上冒烟**：`--online` 不盲跟随重定向；`--max-redirs 0` 逐跳重验
  `Location` 的协议/host/端口白名单，并用 `%{url_effective}` 再校验最终 URL，
  HEAD/GET 都 2xx 且下载物 size/sha256（CLI 还有 packageSignature）一致才算通过。
  iOS store 清单是例外：没有下载物，`--online` 跳过下载比对，只做 §2.2 商店白名单校验。
- **iOS store 清单**：`--platforms` 含 `ios` 时生成器必须拿到 `--store-url`；非法商店地址
  直接失败；`publish_release.sh` 只上传 JSON，不找本地产物。

## 6. 内置 CLI 与 `shepaw update` 的版本权威（`build_id` 语义）

App 内置 CLI 与用户 `shepaw update` 装到 `~/.shepaw/bin/shepaw` 的二进制由两条独立
链路写入，因此 App 决定是否覆盖时**绝不能降级**用户手动更新的版本：

- 两侧共用 `~/.shepaw/bin/.update.lock` 的 OS advisory 独占锁（Rust `File::lock()` =
  Dart `RandomAccessFile.lock(FileLock.exclusive)` 非阻塞 + 3s 有界退避，
  Rust `std::fs::File::lock()` 阻塞；同一文件上仍互斥，App 启动不会被慢网下载永久卡住），
- 备份名**固定** `shepaw.<pid>.<hex>.{tmp,prev,failed}`（**不随可执行文件名变化**：
  Windows 上 exe 是 `shepaw.exe`，两端仍统一用 `shepaw.` 前缀，否则互相认不出对方的
  崩溃残留）；target 缺失时只从最新 `.prev` 恢复，绝不从半成品 `.tmp` 恢复。
  锁目录取「即将被替换的二进制所在目录」（Windows = `%LOCALAPPDATA%\Shepaw\bin`），
  两端由同一求值口径得到，不能各自拼 `home_dir()`。
- `shepaw version --json` 输出单行四字段 `version` / `build_id` / `arch` / `universal`。
  **`version` 是唯一可靠的排序主键**；`build_id` 默认是与版本/平台绑定的可重复 sha256
  摘要（或注入的 `GIT_SHA`），是**不透明身份串，不是单调构建号**。
- 三端约定：两个 `build_id` 相等 → 同一构建；都是纯十进制数字串 → 按整数比较；
  其余情况（sha、单侧缺失）→ **无法判断**，一律保守 `keep`，绝不判成「内置更旧」，
  也绝不因为「摘要不同」就替换。
- 因此 **CLI 代码有变更时必须提升 `Cargo.toml` 版本**，或由构建流水线注入单调递增的
  数字 `SHEPAW_BUILD_ID`（同时覆盖 App 内置 CLI 与独立 CLI 发布构建）。否则同版本
  不同构建一律不替换，这是有意的安全取舍，不是缺陷。
- `shepaw update` 的重启校验范围是「**pid 已变 + daemon 版本不低于清单 version**」。
  `ServiceState` 不携带 build_id，因此同版本换 build 时**无法在重启阶段比对二进制身份**；
  `verify_started_outcome` 的 `diagnostic_build_id` 形参只用于错误文案，不参与判定。
  要让重启阶段也覆盖 build 身份，需给 `ServiceState` 增字段并让 daemon 写入
  `version --json` 的 `build_id`——属后续迭代，不属 v2 契约承诺。

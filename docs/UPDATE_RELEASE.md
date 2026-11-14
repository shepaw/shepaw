# 更新清单 v2 发布手册（macOS / Android / 独立 CLI）

**唯一契约**：[`docs/release/MANIFEST_V2.md`](release/MANIFEST_V2.md)。App（Dart）、主机 CLI（Rust）、
发布脚本（Python/OpenSSL）三方必须完全一致；改任一处都要同步另外两处与本文档。
v1 / 缺 `schemaVersion` / 缺签名的清单一律拒绝。

## 1. 托管位置与 URL 白名单

客户端请求 `https://release.shepaw.com/api/v1/latest-{platform}.json`（用户可在设置里改域名，
路径固定）。清单托管在任意 HTTPS 静态站即可，不需要更新后端。

`downloadUrl` **只允许 HTTPS 且 host 必须在白名单内**（iOS store 清单例外，见 §2.2：
走 Apple 商店地址，不下载产物）：

| 允许 host | 用途 |
|---|---|
| `release.shepaw.com` | 自有下载源 |
| `github.com` | GitHub Releases 下载页 |
| `objects.githubusercontent.com` | GitHub Releases 重定向目标 |
| `release-assets.githubusercontent.com` | GitHub Releases 资产直链 / 重定向目标（与 Dart `kUpdateAllowedHosts`、Rust 一致） |

带 userinfo、非 443 端口、其它 host、HTTP 一律拒绝（包括本地测试用的 `http://127.0.0.1`；
本地闭环请用 `tool/verify_release.sh` 的离线模式，不要改客户端白名单）。

最小布局：

```text
release.shepaw.com
  /api/v1/latest-macos.json
  /api/v1/latest-android.json
  /api/v1/latest-cli-macos-aarch64.json   # 独立 CLI，见 §7
  /download/shepaw-1.0.23-macos-release.tar.gz
  /download/shepaw-1.0.23-android-release.apk
  /download/shepaw-cli-0.1.2-macos-aarch64   # CLI 资产名用 CLI 版本，不是 1.0.23
```

传 GitHub Releases 时：`--download-base https://github.com/OWNER/REPO/releases/download/1.0.23`，
再反代 `/api/v1/latest-*.json` 到 Release 资产或静态站。

## 2. 签名与密钥

- 算法：Ed25519（PureEdDSA，`openssl pkeyutl -sign -rawin`），签名写成 `ed25519:<base64>`。
- 内置公钥（32 字节 hex）：`3054fa4d95c9caeaefbac350cbe994968b2fb3c366eb1c81404421bdced55163`
  （`tool/update_public_key.hex`）。验证时补 DER 前缀 `302a300506032b6570032100` + 32 字节，
  用 `openssl pkey -pubin -inform DER` 载入再 `pkeyutl -verify -rawin`。
- 私钥：`data/update_signing_key.pem`（`data/**` 已 gitignore，**绝不入库**），或 CI secret
  `UPDATE_SIGNING_KEY`（PEM 文本，优先级更高）。私钥缺失/与内置公钥不符时
  `write_update_manifest.sh` 直接失败，**绝不生成无签名清单**。
- 工具链要求：`openssl` 必须支持 **ED25519 + `pkeyutl -rawin`**（OpenSSL 3.x）。
  `setup_update_signing.sh` 会先跑一次签名/验签探针；macOS 自带 LibreSSL 3.3.6
  不支持 `-rawin`，此时明确报错，请改用 `brew install openssl@3` 并把它放到 PATH 最前。
- 首次配置 / 轮换严格区分（**首次配置绝不随机生成新密钥**，否则必然与内置公钥不符）：

```bash
tool/setup_update_signing.sh --import /path/to/existing_key.pem   # 首次导入既有私钥（校验公钥一致）
tool/setup_update_signing.sh --check                             # 只核对现有私钥，不写文件
tool/setup_update_signing.sh --force --confirm-rotation           # 轮换：生成全新密钥
```

`--import` 是首次导入已存在的在服私钥；`--force` 只用于轮换，且必须配
`--confirm-rotation`（或 `SHEPAW_CONFIRM_KEY_ROTATION=1`）。轮换必须同步四处：
`tool/update_public_key.hex`、Dart `lib/services/update_signature.dart`、
shepaw-cli 的 `crates/cli/src/update.rs`、CI secret `UPDATE_SIGNING_KEY`，并重签**全部**
在服 App/CLI 清单与 CLI 包（所有 channel / 平台，App 与 CLI 用同一个更大的 `seq`）。

### 规范载荷（canonical payload）

签名对象是下面这个字符串的 **UTF-8 字节**，行序固定、无尾随换行：

```text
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

规则：`\n` 连接；int 十进制；bool 用 `true`/`false`；可选字段缺失填空串 `""`；
值原样使用（URL / hex / 日期），不做 URL 编码或大小写归一化。`description`、
`minMacOSVersion`、`minAndroidSdk`、`packageSignature`、`signature` 本身**不进入**载荷。
实现见 `tool/manifest_sign.py canonical_payload()`；可自检：

```bash
python3 -I tool/manifest_sign.py canonical --file dist/update/latest-macos.json
python3 -I tool/manifest_sign.py verify \
  --file <(python3 -I tool/manifest_sign.py canonical --file dist/update/latest-macos.json) \
  --signature "$(python3 -c 'import json;print(json.load(open("dist/update/latest-macos.json"))["signature"])')"
```

`packageSignature`（仅独立 CLI 清单）覆盖的是**下载到的二进制原始字节**，不是规范载荷；
两个签名不能互相替代，客户端必须都验。

**同一把密钥、两个签名对象**：App/CLI 清单的 `signature`、CLI 二进制的
`packageSignature` 全部由 `data/update_signing_key.pem`（或 `UPDATE_SIGNING_KEY`）这**同一把**
Ed25519 私钥签发，客户端用**同一个内置公钥**分别验证两个对象：

| 签名 | 对象 | 生成函数 |
|---|---|---|
| `signature` | 规范载荷文本（清单字段） | `manifest_sign.py sign()` / `sign-manifest` |
| `packageSignature` | 下载到的二进制原始字节 | `manifest_sign.py sign_bytes()`（`sign-bytes`） |

两者都是 `ed25519:<base64>`（标准 base64，非空），但字节内容不同，绝不能复用或互相顶替。

## 3. 字段与决策顺序

完整字段表见契约 §1。要点：`version` 严格 `x.y.z`；`buildNumber` 为十进制字符串；
`seq` 为正整数且客户端持久化「已见最大 seq」；`expiry` 过期直接拒绝；`checksum` 必须是
`sha256:<64 hex>`；`yanked` 撤回时清 pending。`minSupportedVersion` / `minCliVersion`
必须是严格 `^\d+\.\d+\.\d+$`，禁止空白和前后空格；规范载荷**原样**写值（三端都不 trim）。

`rollout` 分桶按契约 §3.1 写死：`bucket = u32_be(sha256(UTF8(installId))[0..4]) % 100`，
`bucket < rollout` 才命中。Dart / Rust / Python 三端必须都是「前 4 字节、大端 u32、%100」；
契约 §3.1 附有 5 组夹具值。

**版本权威（R3#7）**：App 清单 `version` 取 `pubspec.yaml` 的 App 版本；CLI 清单
`version` 取 CLI 二进制自身 `--version` 的 `x.y.z`（或显式版本声明），**绝不取 App 版本**。
否则 `minSupportedVersion` 与 CLI 版本的比较恒真，会跳过确认直接强制安装。

客户端拒绝优先顺序（契约 §3）：schema/字段 → 验签 → platform/arch + URL 白名单 →
expiry/seq → yanked → rollout → minSupportedVersion → version+buildNumber →
下载后 size+sha256 → 安装前再验一次文件。

## 4. 平台能力表

| 平台 | 能力 | 行为 |
|---|---|---|
| Android | `install` | 下载 APK → 校验 → `OpenFile.open` 交系统安装器 → 版本变化后清 pending |
| macOS | `guide` | 下载 `.tar.gz` → 校验 → Finder 中显示 → 明确「解压并替换 ShePaw.app」指引，**不声称自动安装** |
| iOS | `store` | 不下载，直接 `launchUrl` 商店地址（持久化 storeUrl）。生成方式：`--platforms ios --store-url https://apps.apple.com/app/id...`；`downloadUrl` 即商店地址，`fileSize=1`、`checksum=sha256:<64 个 0>` 是签名占位值，不代表实际文件 |
| Windows / Linux | `download` | 下载并校验，给出下载页链接；**不执行下载物**、不 `exit(0)` |

App 产物固定 `arch: universal`：macOS 是 `lipo` 合成的 universal 包，Android 当前未按 abi 拆分。
独立 CLI 清单的 `arch` 为 `aarch64` / `x86_64`（见 §7）。

**iOS store URL 白名单**（与 Dart `isAllowedStoreUrl` 同口径，由
`tool/manifest_sign.py check-store-url` / `validate_manifest` 校验）：
只允许 `https`（可带 `:443`）或 `itms-apps`（不允许端口），host 必须是
`apps.apple.com` / `testflight.apple.com` / `itunes.apple.com`；拒绝 userinfo、
控制字符、其它 host/端口。商店地址不走下载 host/扩展名白名单，也不要求本地产物。

## 5. 发布流程

```text
./build_all.sh android-apk macos
  → tool/write_update_manifest.sh   （精确匹配产物 + 签名；只清本次平台 App 清单）
  → tool/write_cli_manifests.sh     （可选；CLI 二进制 --version 定版 + 四目标清单 + 字节签名）
  → tool/verify_release.sh --min-seq N
                                    （离线全量：矩阵 / seq / 版本 / 签名 / 产物）
  → tool/publish_release.sh --min-seq N
                                    （上传资产与 JSON，上传前强制再校验）
  → tool/verify_release.sh --min-seq N --online
                                    （上传后逐跳白名单 + HEAD/GET + size/sha256 冒烟）
  → 灰度 rollout → 全量
```

```bash
# 1) 版本号对齐：pubspec.yaml version: 1.0.23+1，产物名含 1.0.23
./build_all.sh android-apk macos

# 2) 生成 App 清单（seq 必须比上一次大；缺任一声明平台即失败）
tool/write_update_manifest.sh --seq 24 \
  --platforms android,macos \
  --channel stable --rollout 10 \
  --expiry 2027-11-14T00:00:00Z \
  --min-supported-version 1.0.18 --min-cli-version 0.1.1 \
  --download-base https://github.com/OWNER/REPO/releases/download/1.0.23 \
  --notes "修复更新安装；macOS 请手动替换 ShePaw.app"

# 3) 生成 CLI 清单：--seq 必须与 App 清单相同；CLI 版本由二进制 --version 决定（见 §7）
export SHEPAW_CLI_BIN_MACOS_AARCH64=/path/to/shepaw-aarch64
export SHEPAW_CLI_BIN_MACOS_X86_64=/path/to/shepaw-x86_64
export SHEPAW_CLI_BIN_WINDOWS_X86_64=/path/to/shepaw.exe
export SHEPAW_CLI_BIN_LINUX_X86_64=/path/to/shepaw-linux
tool/write_cli_manifests.sh --seq 24 \
  --cli-version-file dist/cli-version.txt \
  --download-base https://release.shepaw.com/download \
  --notes "CLI 0.1.2"

# 4) 本地门禁（默认要求 App --platforms + 四份 CLI 清单；只发 App 用 --no-expect-cli）
tool/verify_release.sh --dist dist --min-seq 23 --platforms android,macos

# 5) 上传（默认 gh release upload，可用 SHEPAW_RELEASE_UPLOAD_CMD 覆盖）
GH_TOKEN=... tool/publish_release.sh --tag 1.0.23 --dist dist --min-seq 23

# 6) 上传后线上冒烟（HEAD/GET 200 + 逐跳白名单 + 下载物 size/sha256 一致）
tool/verify_release.sh --dist dist --min-seq 23 --online
```

iOS store 清单单独发（也可把 `ios` 加进上面的 `--platforms` 并同时给 `--store-url`）：

```bash
tool/write_update_manifest.sh --seq 24 --platforms ios \
  --store-url 'https://apps.apple.com/app/id123456789' \
  --notes "iOS 商店版本"
tool/verify_release.sh --dist dist --platforms ios --no-expect-cli --min-seq 23
tool/publish_release.sh --tag 1.0.23 --dist dist --platforms ios --no-expect-cli --min-seq 23
```

`--online` 对 `platform=ios` 的清单跳过下载物比对（签名 / schema / expiry / seq /
商店 URL 白名单仍校验）；`publish_release.sh` 只上传 JSON，不找本地产物。

`write_update_manifest.sh` 的关键约束：

- 只认 `shepaw-$VERSION-android-release.apk` / `shepaw-$VERSION-macos-release.tar.gz`
  等带版本号的产物；dist 里同平台出现多个版本候选直接报错，找不到即失败，
  **不会静默跳过**。**例外**：`ios` 是 store 能力，不要求本地产物，但必须给
  `--store-url`；其 `fileSize=1` 与 `sha256:<64 个 0>` 是签名占位值，不代表实际文件，
  App 不下载、只跳商店。
- `minMacOSVersion` 读 `macos/Podfile` 的 `MACOSX_DEPLOYMENT_TARGET`（当前 10.15）；
  `minAndroidSdk` 优先读 `android/app/build.gradle`，读到 `flutter.minSdkVersion` 这种非数值时
  取 `--min-android-sdk`（默认 21）。不硬编码。
- 整个 JSON 由 `python3` 序列化（`json.dumps(..., ensure_ascii=False, indent=2)`），
  `description` 等文本走 argv，杜绝手工拼 JSON 的转义漏洞。
- App 清单生成前**只删本次 `--platforms` 对应的 `latest-<platform>.json`**，绝不删
  `latest-cli-*.json`；检测到已有 CLI 清单时会警告「必须用同一个 `--seq` 重新生成」。
  输出文件名 `latest-<platform>.json`。`verify_release.sh` 会拒收同批 `seq` 不一致的清单。
- `verify_release.sh` / `publish_release.sh` 默认要求完整矩阵：`--platforms` 声明的每个
  App 清单 + 四份 `latest-cli-*.json`，缺任一或存在遗留清单都非 0。只发 App 时显式
  `--no-expect-cli`，并先清掉 `dist/update/` 里残留的 CLI 清单（否则仍会被判为遗留清单）；
  `--min-seq` 取上次发布 seq（CI 变量 `LAST_RELEASE_SEQ`），
  每份清单必须 `seq > min-seq` 且同批一致。

GitHub Actions `.github/workflows/release.yml` 在 tag（`v*` / `[0-9]+.*`）推送时：
先下载 `shepaw-release` artifact（缺失直接失败），**之后**才校验 tag / `pubspec.yaml` /
App 清单 version（CLI 清单版本由二进制 `--version` 门禁校验，不与 App tag 比较）；
`dist/update/` 无签名清单直接 `exit 1`，不再只上传裸产物。随后跑
`verify_release.sh --min-seq`、创建 Release、`publish_release.sh --min-seq` 上传，
最后强制跑一次 `verify_release.sh --online` 冒烟（M3）。CI 变量：
`LAST_RELEASE_SEQ`（上次 seq）、`RELEASE_PLATFORMS`（默认 `android,macos`）、
`RELEASE_EXPECT_CLI`（默认 `true`，置 `false` 时不要求 CLI 清单）。交叉编译二进制
无法在 ubuntu runner 执行 `--version` 时，构建流水线应在 artifact 里附
`dist/cli-version.txt`（格式见 §7），CI 会自动把它设为 `SHEPAW_CLI_VERSION_FILE`。

## 6. 灰度、撤回与回滚

- **灰度**：先 `--rollout 10` 发布，观察后再发 `--rollout 100`。注意 `seq` 必须单调递增，
  提高 rollout 也要换更大的 `seq`（客户端会拒绝 `seq <= 已见最大 seq` 的重放），
  发布门禁还会用 `--min-seq <上次seq>` 复核。也可用 `--channel beta` 单独灰度。
- **强制 / 过期**：`--mandatory true`、`--min-supported-version`、`--expiry` 都进签名载荷，
  不能被中间人篡改。`--min-supported-version` / `--min-cli-version` 必须严格 `x.y.z`
  （Python `validate_manifest` 会拒绝空白/前后空格/非法值，规范载荷原样写值、不 trim）。
  `--min-cli-version` 用于 App 校验内置/已安装 CLI 兼容性。
- **撤回**：用更大的 `seq` 重新签发 `yanked: true` 的清单并覆盖上传；客户端清 pending / 缓存 /
  提示撤回，不安装。**不要只删文件**（404 不会清 pending）。
- **回滚**：因防重放不能把旧清单直接放回去。保留旧产物在线，用更大的 `seq` 重新签发一份指向
  旧产物（size/sha256 用旧文件实算）的清单；或先 `yanked` 再修。回滚清单同样必须验签、
  走 `verify_release.sh` 与线上冒烟。

## 7. 独立 CLI 清单（M3 统一发布流水线）

**版本权威**：CLI 清单的 `version` 是 CLI 二进制自身 `--version` 输出的 `x.y.z`，
**不是** `pubspec.yaml` 的 App 版本。生成器不再读 pubspec；可运行二进制必须能报出
`x.y.z`，`--version` / `--cli-version` 覆盖必须与二进制输出强比对，CI 禁用覆盖，
无版本信息的文件一律不签名。版本来源（多来源必须完全一致）：

| 来源 | 适用 | 说明 |
|---|---|---|
| `SHEPAW_CLI_BIN_<TARGET> --version` | 本机可执行二进制 | 执行 `<bin> --version`，解析唯一 `x.y.z`；`TARGET` 如 `MACOS_AARCH64` |
| `SHEPAW_CLI_VERSION_FILE` / `--cli-version-file FILE` | 交叉编译二进制 | 版本文件：纯 `0.1.2`，或每行 `macos-aarch64=0.1.2`；`version=0.1.2` 作全目标缺省值 |
| `SHEPAW_CLI_VERSION_<TARGET>` | 单目标声明 | 例如 `SHEPAW_CLI_VERSION_WINDOWS_X86_64=0.1.2` |
| `--cli-version V` / `--version V` | 本地显式覆盖 | 仍必须与可运行二进制 `--version` 一致；`CI`/`GITHUB_ACTIONS` 下禁用 |

`dist/cli-version.txt` 示例（CI artifact 里附一份，供不能执行 `--version` 的二进制使用）：

```text
# 同一批四个目标必须是同一个 CLI 版本
version=0.1.2
# 也可逐目标写：macos-aarch64=0.1.2 ...
```

```bash
# 方式 A：显式给出四个二进制（交叉编译的 .exe 用版本文件声明版本）
export SHEPAW_CLI_BIN_MACOS_AARCH64=/path/to/shepaw-aarch64
export SHEPAW_CLI_BIN_MACOS_X86_64=/path/to/shepaw-x86_64
export SHEPAW_CLI_BIN_WINDOWS_X86_64=/path/to/shepaw.exe
export SHEPAW_CLI_BIN_LINUX_X86_64=/path/to/shepaw-linux
tool/write_cli_manifests.sh --seq 24 \
  --cli-version-file dist/cli-version.txt \
  --download-base https://release.shepaw.com/download \
  --notes "CLI 0.1.2"

# 方式 B：构建流水线按版本名放好产物，并用版本文件声明版本
SHEPAW_CLI_ARTIFACTS_DIR=/path/to/cli/artifacts \
SHEPAW_CLI_VERSION_FILE=dist/cli-version.txt \
  tool/write_cli_manifests.sh --seq 24 --notes "CLI 0.1.2"
```

- 固定四个目标：`macos-aarch64`、`macos-x86_64`、`windows-x86_64`、`linux-x86_64`；
  输出 `latest-cli-<os>-<arch>.json`（与 App 清单同在 `dist/update/`）。
- `find_binary()` 只认显式 `SHEPAW_CLI_BIN_<TARGET>` 或带**本次 CLI 版本号**的资产名
  `shepaw-cli-<cliVersion>-<os>-<arch>[.exe]`；**不接受不带版本名的回退候选**
  （会用旧二进制冒充新版本）。找不到某个架构只警告并跳过，四个全缺则失败。
- 找到的二进制复制到 `dist/`（保留执行位），文件名
  `shepaw-cli-<cliVersion>-<os>-<arch>[.exe]`，以便 `publish_release.sh` 一起上传。
  App 与 CLI 清单必须用**同一个 `--seq`**，否则 `verify_release.sh` 的同批 seq 门禁会拒绝。
- **与 App 清单共用同一把 Ed25519 私钥、同一个 `canonical_payload()`、同一套字段校验和
  `verify_release.sh`**；只是 `platform`/`arch` 换成对应目标，并额外带 `packageSignature`。
- 同一密钥签两个对象：`signature` = 规范载荷（清单字段）的签名，
  `packageSignature` = `openssl pkeyutl -sign -rawin` 直接签二进制字节（`sign_bytes()`），
  两者都加 `ed25519:` 前缀且都是标准 base64，但**不是同一份签名**。
- `signature` 覆盖规范载荷（清单字段），`packageSignature` 覆盖**二进制原始字节**。
  客户端先验清单签名，下载后验 size/sha256，再用同一公钥验 `packageSignature`，
  三者都通过才允许替换/执行 CLI；只对其中一个验签视为未验证。
- 生成后自动调用 `verify_release.sh --pattern 'latest-cli-*.json' --no-expect-matrix`：
  含 `packageSignature` 校验、**清单 `version` == CLI 二进制 `--version`** 门禁与同批 seq
  校验；失败即退出非 0。非本机可执行的交叉编译二进制允许用显式版本声明过关，但会打印
  警告；既不能执行又没有声明时**失败**，不会静默通过（可加 `--require-cli-binary`
  强制要求可执行二进制）。

## 8. 发布门禁（缺一不可）

1. tag、`pubspec.yaml`、产物文件名、产物内版本、**App 清单**字段一致；CLI 清单的
   `version` 单独与 CLI 二进制 `--version` 一致（见 §7），不参与 App tag 比较。
   gh workflow 在下载 artifact **之后**才校验版本；`dist/update/` 无签名清单直接 `exit 1`。
2. 期望清单矩阵完整：`--platforms` 声明的每个 `latest-<platform>.json` + 四份
   `latest-cli-*.json`（只发 App 用 `--no-expect-cli`）；缺任一、目录里有遗留清单、
   或 `write_update_manifest.sh` 把 CLI 清单清掉，都必须非 0。
3. 每个**非 iOS** `downloadUrl` 为 HTTPS + 下载 host 白名单；`--online` 不盲跟随重定向，
   逐跳重验 `Location` 与 `%{url_effective}`，HEAD/GET 200，且下载物 `fileSize` + `sha256`
   （CLI 还有 `packageSignature`）与清单一致。iOS 用独立商店 URL 白名单，
   不下载、无本地产物，`--online` 跳过下载物比对（占位 `fileSize`/`checksum` 不实算）。
4. `signature` 必须由 `UPDATE_SIGNING_KEY` / `data/update_signing_key.pem` 签发，且能被内置公钥
   验证；私钥缺失直接失败，禁止无签名清单。
5. `tool/verify_release.sh --min-seq <上次seq>` 离线全绿（每份 `seq > min-seq` 且同批一致）
   + 上传后 `--online` 冒烟绿；CI 在上传后强制跑同一条冒烟命令。
6. 用**旧版本** App 走一遍：设置 → 检查更新看到新版本；macOS 只给解压指引；Android 覆盖安装
   须同一签名；CLI 更新须验 `packageSignature`。
7. `expiry` 未过期；`minSupportedVersion` / `minCliVersion` 严格 `x.y.z`；灰度/撤回按 §6 操作。

## 9. 模板与旧客户端

完整 v2 示例：[macOS](release/latest-macos.json.example)、[Android](release/latest-android.json.example)。
示例里的 `fileSize`/`checksum` 是占位值（签名是按这些占位值算的真实签名，方便验证载荷格式），
**不能直接发布**，正式清单一律由 `tool/write_update_manifest.sh` 生成。

已装旧版仍请求 `GET /api/v1/check-update?platform=macos&currentVersion=...`，可用 nginx 薄反代：

```nginx
location = /api/v1/check-update {
  if ($arg_platform = macos)   { rewrite ^ /api/v1/latest-macos.json last; }
  if ($arg_platform = android) { rewrite ^ /api/v1/latest-android.json last; }
  return 404;
}
```

没有这层反代时，旧版用户需手动装一次带新检查路径的版本。

## 10. 不要用这条路径的情况

- **iOS**：系统不允许应用自己换 IPA；`downloadUrl` 只能指向 TestFlight / App Store。
- **Google Play 上架包**：不要再用自建 APK 覆盖，走 Play 应用内更新。
- **改过 Android 签名的包**：不能覆盖安装，用户只能卸了重装，本地数据会丢。
- **Windows / Linux**：客户端只下载 + 校验 + 给下载页，不执行下载物。

## 相关文件

- 契约：`docs/release/MANIFEST_V2.md`
- 发布工具：`tool/manifest_sign.py`、`tool/write_update_manifest.sh`、`tool/write_cli_manifests.sh`、
  `tool/verify_release.sh`、`tool/publish_release.sh`、`tool/setup_update_signing.sh`、
  `tool/update_public_key.hex`
- 流水线：`.github/workflows/release.yml`；上架门禁：`docs/STORE_RELEASE_CHECKLIST.md`
- 客户端：Dart `lib/services/update_service.dart` / `update_signature.dart` /
  `update_checksum.dart` / `update_notification_service.dart`；Rust `crates/cli/src/update.rs`
- 构建：`BUILD_GUIDE.md`

# ShePaw - 多平台构建指南

用仓库根目录的 `build_all.sh` 按平台打 release / debug 包，产物默认进 `dist/`。

## 快速开始

```bash
chmod +x build_all.sh

# 本机可构建的全部平台
./build_all.sh

# 指定平台（可多选）
./build_all.sh android
./build_all.sh macos
./build_all.sh ios --debug
./build_all.sh android-apk --clean --out releases
```

查看全部参数：

```bash
./build_all.sh --help
```

## 支持的平台

| 参数 | 产物 | 说明 |
|------|------|------|
| `android` | APK +（有签名时）AAB | 等价于 `android-apk` + `android-aab` |
| `android-apk` | `shepaw-<ver>-android-*.apk` | debug / release |
| `android-aab` | `shepaw-<ver>-android-release.aab` | 需要 `android/key.properties` |
| `ios` | `shepaw-<ver>-ios-*.tar.gz` | 仅 macOS；`--no-codesign`，真机需 Xcode 签名 |
| `macos` | `.tar.gz` + 解压后的 `ShePaw.app` | 仅 macOS |
| `all` | android + ios + macos | 默认；本机不支持的会跳过 |
| `windows` | 见下方 | **请用 `build_windows.ps1`，不要依赖 `build_all.sh`** |

### 关于 Windows

Flutter **不支持**从 macOS / Linux 交叉编译 Windows 桌面包。请在 **Windows** 上使用专用脚本：

```powershell
# 首次：生成 windows/ 工程
.\build_windows.ps1 -Init

# 正式包
.\build_windows.ps1

# 调试包 / 清理后构建
.\build_windows.ps1 -Mode debug
.\build_windows.ps1 -Clean -Out releases
```

或用 cmd 包装器：`build_windows.bat`

要求：Flutter 在 PATH 中；Visual Studio 安装「使用 C++ 的桌面开发」工作负载。

产物示例：`dist/shepaw-<ver>-windows-release.zip` 与解压目录 `dist/ShePaw/`。

日常在 Mac 上发包继续用 `./build_all.sh`（`macos` / `android` / `ios`）即可。

版本号从 `pubspec.yaml` 的 `version:` 自动读取。

打好 macOS / Android 旁加载包之后，用静态 JSON 发布更新清单，见 [`docs/UPDATE_RELEASE.md`](docs/UPDATE_RELEASE.md)。

## 发布更新（v2 清单）

构建完成后不要手工拼 JSON；清单必须带 Ed25519 签名并通过发布门禁：

```bash
# 0) CLI 版本声明文件：四个目标都必须是同一个严格 x.y.z（来自 CLI 二进制 --version）。
#    版本权威是 CLI 自己的 --version，绝不取 pubspec.yaml 的 App 版本。
cat > dist/cli-version.txt <<'EOF'
0.1.2
EOF

# 1) App 清单：精确匹配 dist/shepaw-<version>-*-release.*，缺任一声明平台即失败
tool/write_update_manifest.sh --seq 24 --platforms android,macos \
  --min-supported-version 1.0.18 --notes "修复更新安装"

# 2) 独立 CLI 四目标清单：显式给出四个二进制（缺任一目标即失败）
SHEPAW_CLI_BIN_MACOS_AARCH64=/path/to/aarch64-apple-darwin/release/shepaw \
SHEPAW_CLI_BIN_MACOS_X86_64=/path/to/x86_64-apple-darwin/release/shepaw \
SHEPAW_CLI_BIN_WINDOWS_X86_64=/path/to/x86_64-pc-windows-msvc/release/shepaw.exe \
SHEPAW_CLI_BIN_LINUX_X86_64=/path/to/x86_64-unknown-linux-gnu/release/shepaw \
  tool/write_cli_manifests.sh --seq 24 --dist dist \
    --cli-version-file dist/cli-version.txt

# 3) 离线门禁：默认要求 App(--platforms) + 4 份 CLI 清单齐全、同批 seq 一致且递增
tool/verify_release.sh --dist dist --min-seq 23 \
  --cli-version-file dist/cli-version.txt

# 只发 App、本次不发 CLI 时，必须显式声明（且 dist/update 里不能残留旧 CLI 清单）
# tool/verify_release.sh --dist dist --min-seq 23 --no-expect-cli

# 4) 上传（内部强制复跑校验）/ 上传后线上冒烟
tool/publish_release.sh --tag 1.0.23 --dist dist --min-seq 23 \
  --cli-version-file dist/cli-version.txt
tool/verify_release.sh --dist dist --min-seq 23 \
  --cli-version-file dist/cli-version.txt --online
```

`seq` 必须大于上一次发布（客户端持久化「已见最大 seq」），提高灰度比例也要换更大的
seq。**声明 iOS 时**，`--platforms` 的完整取值必须同时传给生成器、verify、publish 和
`--online` 四步（否则门禁会把 `latest-ios.json` 判为遗留清单），并加
`--store-url https://apps.apple.com/...`；iOS store 清单不下载产物。
私钥放在 `data/update_signing_key.pem`（不入库）或 CI secret `UPDATE_SIGNING_KEY`；
`tool/setup_update_signing.sh` 必须显式选 `--import <既有私钥>` 或
`--force --confirm-rotation`（轮换会让所有在服清单立即失效）。字段契约见
[`docs/release/MANIFEST_V2.md`](docs/release/MANIFEST_V2.md)，完整流程见
[`docs/UPDATE_RELEASE.md`](docs/UPDATE_RELEASE.md)。

## 常用选项

| 选项 | 含义 |
|------|------|
| `--release` | 正式包（默认） |
| `--debug` | 调试包 |
| `--clean` | 构建前 `flutter clean` |
| `--skip-pub-get` | 跳过 `flutter pub get` |
| `--skip-cli-build` | macOS：不重新编译 Rust CLI，复用已有二进制 |
| `--out <dir>` | 产物目录（默认 `dist`） |

## macOS 架构（Intel / Apple Silicon）

macOS release 产物是 **universal（x86_64 + arm64）单个包**：Flutter Release 走 Xcode `ARCHS_STANDARD` 产出双架构，更新清单也只发一份 tar.gz，所有 Mac 用同一个包。Rosetta 2 只能让 Apple Silicon 跑 x86_64，反过来不行，arm64-only 包在 Intel Mac 上完全无法运行。

`./build_all.sh macos`（release）会：

1. 从自动定位到的 `shepaw-cli` 源码重新编译两个 target：`cargo build --release --target aarch64-apple-darwin` 和 `--target x86_64-apple-darwin`；
2. `lipo -create` 合成 universal CLI，交给 `tool/bundle_cli.sh` 塞进 `ShePaw.app/Contents/Resources/shepaw` 并重签名；
3. 打包后用 `lipo -info` 校验 App 主二进制和内置 CLI 都含两种架构，缺任一片直接让该 target 失败，结果写进 `build-report-*.txt` 的 `macos arch:` 行。

`--debug` 的 Debug 配置有 `ONLY_ACTIVE_ARCH=YES`，只编本机架构，仅用于本地调试，不要分发。

复用已有二进制 / 换构建目录：

```bash
rustup target add aarch64-apple-darwin x86_64-apple-darwin   # 首次
./build_all.sh macos --skip-cli-build   # 要求 <cli>/target/ 下两个 target 二进制都在
SHEPAW_CLI_BIN=/path/to/universal/shepaw ./build_all.sh macos
SHEPAW_CLI_DIR=/path/to/shepaw-cli SHEPAW_CLI_TARGET_DIR=/tmp/cli-target ./build_all.sh macos
```

## Android 签名

**推荐**：把密钥放在 `data/`（不进 git），用本地脚本发包：

```bash
cp data/key.properties.example data/key.properties   # 已有可跳过
# 编辑 data/key.properties，并把 .jks 放到 data/
./data/build.sh android
```

详见 [data/README.md](data/README.md)。

兼容旧路径：`android/key.properties`（已 gitignore）。Gradle **优先**读 `data/key.properties`。

### 必须：轮换曾泄露的签名密码

`android/key.properties` 曾进入 git 历史，其中的 keystore 密码**视为已泄露**。正式发包前请：

1. 用新密码重新生成 / 更换 release keystore（或至少改 `storePassword` / `keyPassword`，若工具链支持）
2. 仅在本机 `data/key.properties`（或已 gitignore 的路径）填写新密码，**勿**再提交
3. 若仓库已公开或即将公开，用 `git filter-repo` / BFG 清理历史中的密钥文件（需团队同意后再 force-push）

未完成轮换前，不要用旧 keystore 向商店或公开渠道分发。

## 环境要求

- 全局：Flutter SDK（`flutter doctor` 通过）
- Android：Android SDK
- iOS / macOS：macOS + Xcode；release 的 macOS 包还需要 Rust 工具链与两个 target（`rustup target add aarch64-apple-darwin x86_64-apple-darwin`）
- Windows：在 Windows 上跑 `build_windows.ps1`（可加 `-Init` 生成 `windows/`）

## 产物示例

```
dist/
  shepaw-1.0.17-android-release.apk
  shepaw-1.0.17-android-release.aab
  shepaw-1.0.17-macos-release.tar.gz
  ShePaw.app/
  build-report-YYYYMMDD-HHMMSS.txt
```

## 故障排除

1. **Flutter 找不到** — 把 Flutter 加入 PATH，再跑 `flutter doctor`
2. **Android 签名失败** — 检查 `android/key.properties` 与 `.jks` 路径
3. **iOS/macOS 跳过** — 必须在 macOS 上跑；确认已装 Xcode
4. **Windows 失败** — 在 Windows 上用 `.\build_windows.ps1`；缺 `windows/` 时加 `-Init`；确认 Visual Studio C++ 桌面工作负载
5. **macOS 报缺 x86_64 / arm64 slice** — 确认 `rustup target list --installed` 含两个 darwin target，`../shepaw-cli` 存在且可编译；`--skip-cli-build` 时确认 `<cli>/target/{aarch64,x86_64}-apple-darwin/release/shepaw` 都在且是最新源码编出来的

## 与旧脚本的关系

- `build_all.sh`：macOS/Linux 上构建 android / ios / macos
- `build_windows.ps1` / `build_windows.bat`：仅 Windows 桌面包
- `build_test.sh`：快速冒烟（Android debug + macOS），不替代正式发包

## 许可证

构建脚本与本文档随项目采用 MIT 许可证。

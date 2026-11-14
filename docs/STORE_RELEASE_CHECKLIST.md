# Store / 上架发布清单

面向 App Store / Google Play / 桌面分发前的材料与合规核对。

## Apple（iOS / macOS）

- [x] `ios/Runner/PrivacyInfo.xcprivacy`（Required Reason API 声明；无 tracking）
- [x] `macos/Runner/PrivacyInfo.xcprivacy`
- [x] URL Scheme `shepaw://`（`Info.plist` → `CFBundleURLTypes`）
- [ ] App Privacy Questionnaire（与应用内隐私政策一致：本地优先；第三方 LLM / Channel 由用户配置）
- [ ] 截图素材（建议尺寸）：
  - iPhone 6.7"：1290×2796
  - iPhone 6.5"：1284×2778
  - iPad 12.9"：2048×2732
  - macOS：1280×800 或 1440×900
- [ ] 应用图标：已由 `flutter_launcher_icons` 生成；上架前用真机核对圆角裁切
- [ ] 审核备注：说明本地优先、无强制账号、Agent / Hub 为用户自托管

## Google Play（Android）

- [x] Deep link：`AndroidManifest` 注册 `shepaw` scheme
- [ ] Data safety 表单（与隐私政策对齐：无出售数据；可选第三方端点由用户配置）
- [ ] 功能图 / 截图：手机 + 平板（如声明）
- [ ] 签名：使用**轮换后**的 release keystore（见 `BUILD_GUIDE.md` / `data/README.md`）
- [ ] targetSdk 满足商店最低要求（随 AGP / Flutter 升级）

## 素材目录建议（未进仓）

本地准备、勿提交密钥：

```
store_assets/          # 可加入 .gitignore
  ios/
  android/
  macos/
  copy/
    short_description_en.txt
    short_description_zh.txt
    full_description_en.txt
    full_description_zh.txt
```

## 文案要点

- 品牌：ShePaw / 惜宝
- 一句话：本地优先的多 Agent 协作与对话中枢
- 勿声称「聊天库全盘加密」——当前 SQLite 默认明文；凭证走 Secure Storage（见应用内隐私政策）

## 更新清单 / 资产一致性 + 签名 + 线上冒烟（发布门禁）

旁加载（macOS / Android / 独立 CLI）发版前逐项打勾，详见
[`docs/UPDATE_RELEASE.md`](UPDATE_RELEASE.md) 与契约 `docs/release/MANIFEST_V2.md`。

- [ ] tag、`pubspec.yaml` 的 `version`、产物文件名、产物内版本、**App 清单**
      `version`/`buildNumber` 一致；**CLI 清单** `version` 与 CLI 二进制 `--version` 一致
      （CLI 版本不是 App 版本，见 `docs/UPDATE_RELEASE.md` §7）
- [ ] `seq` 严格大于上一次发布：`tool/verify_release.sh --min-seq <上次seq>` /
      `tool/publish_release.sh --min-seq <上次seq>`，且**同批 App+CLI 清单 seq 完全一致**
- [ ] 每份清单 `schemaVersion=2`、必填字段齐全、`checksum` 为 `sha256:<64 hex>`、`expiry` 未过期；
      `minSupportedVersion` / `minCliVersion` 为严格 `x.y.z`（无空白/前后空格）
- [ ] `signature` 由 `UPDATE_SIGNING_KEY` / `data/update_signing_key.pem` 签发，且能被
      `tool/update_public_key.hex` / App / CLI 内置公钥验证；**私钥绝不入库**
- [ ] 期望矩阵完整：`--platforms` 声明的每个 `latest-<platform>.json` + 四份
      `latest-cli-<os>-<arch>.json`，缺任一即失败；只发 App 时显式 `--no-expect-cli`
- [ ] 独立 CLI 清单额外带 `packageSignature`（二进制原始字节签名），且验签通过；
      CLI 生成器只认带版本号的资产名 / 显式 `SHEPAW_CLI_BIN_<TARGET>`，不用无版本回退
- [ ] `downloadUrl` 为 HTTPS 且 host 在 4 个白名单内（`release.shepaw.com` /
      `github.com` / `objects.githubusercontent.com` /
      `release-assets.githubusercontent.com`）；`--online` 逐跳重验重定向与最终 URL
      （iOS store 清单是例外，用下一项的商店白名单）
- [ ] iOS store 清单（若 `--platforms` 含 `ios`）：`--store-url` 在商店白名单内
      （`apps.apple.com` / `testflight.apple.com` / `itunes.apple.com`），
      `fileSize=1` / `checksum=sha256:<64 个 0>` 仅作签名占位、不下载，
      `--online` 跳过下载物比对
- [ ] 清单/资产一致性：本地同名产物存在，`fileSize` + sha256 与清单一致；
      `dist/update/` 里没有遗留的旧版本清单
- [ ] `tool/verify_release.sh --dist dist --min-seq <上次seq>` 离线全绿
      （缺任一平台 / CLI 清单、seq 回退、签名无效、版本错配即失败）
- [ ] `tool/publish_release.sh --tag <tag> --dist dist --min-seq <上次seq>` 上传前已自动复跑校验
- [ ] 上传后线上冒烟：`tool/verify_release.sh --dist dist --min-seq <上次seq> --online`，
      HEAD/GET 200 且下载物 size/sha256（CLI 还有 packageSignature）与清单一致；
      CI `.github/workflows/release.yml` 上传后也会强制跑这一步
- [ ] 密钥首次配置用 `tool/setup_update_signing.sh --import <既有私钥>`；轮换才用
      `--force --confirm-rotation`，且同步四处常量 + 重签全部在服清单；
      `openssl` 已通过 ED25519 + `-rawin` 能力探针（不是 macOS 自带 LibreSSL）
- [ ] 灰度 `--rollout 10` → 观察 → 更大 `seq` 的 `--rollout 100`；撤回用更大 `seq` 的
      `--yanked true` 覆盖清单，不要只删文件
- [ ] 旧版 App 真机验证：能看到更新、macOS 只给解压指引、Android 同签名覆盖安装、
      Windows/Linux 不执行下载物

## 相关文件

- 隐私政策：`lib/l10n/app_*.arb` → `privacy_content`
- 构建：`BUILD_GUIDE.md`
- 开发约定：`DEVELOPMENT.md`

#!/usr/bin/env bash
# 生成 ShePaw 更新清单 v2（精确匹配产物 + Ed25519 签名）。只写文件，不上传。
# 契约：docs/release/MANIFEST_V2.md。私钥缺失/不匹配时直接失败，绝不写无签名清单。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIGN_PY="$ROOT/tool/manifest_sign.py"
PUBSPEC="$ROOT/pubspec.yaml"
PODFILE="$ROOT/macos/Podfile"
GRADLE="$ROOT/android/app/build.gradle"
GRADLE_PROPS="$ROOT/android/gradle.properties"
LOCAL_PROPS="$ROOT/android/local.properties"
DIST="$ROOT/dist"
OUT=""
DOWNLOAD_BASE="https://release.shepaw.com/download"
CHANNEL="stable"
SEQ=""
ROLLOUT="100"
EXPIRY=""
MANDATORY="false"
YANKED="false"
MIN_SUPPORTED_VERSION=""
MIN_CLI_VERSION=""
MIN_MACOS_OVERRIDE=""
MIN_ANDROID_SDK="21"
NOTES=""
PLATFORMS="android,macos"
KEY=""
STORE_URL=""
RELEASE_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

usage() {
  cat <<'EOF'
用法:
  tool/write_update_manifest.sh --seq N [选项]

必需:
  --seq N                 单调递增的正整数序号（客户端持久化「已见最大 seq」）

选项:
  --dist DIR              产物目录（默认 dist/）
  --out DIR               清单输出目录（默认 <dist>/update；只清本次 --platforms
                          对应的 latest-<platform>.json，绝不删 latest-cli-*.json）
  --download-base URL     https 前缀，文件名拼在后面
                          （默认 https://release.shepaw.com/download）
  --platforms LIST        显式平台矩阵，逗号分隔（默认 android,macos）
                          支持 android,macos,ios,windows,linux；缺任一声明平台即失败
  --store-url URL         iOS store 清单必填（别名 --ios-store-url）：商店地址
                          仅 apps.apple.com / testflight.apple.com / itunes.apple.com
                          的 https(:443) 或 itms-apps；不下载、不要求本地产物
  --channel NAME          stable / beta（默认 stable）
  --rollout N             0–100 灰度百分比（默认 100）
  --expiry ISO8601        UTC 过期时间，如 2026-12-31T00:00:00Z（默认不过期）
  --mandatory [true|false] 强制更新（默认 false）
  --yanked [true|false]   撤回本次发布（默认 false）
  --min-supported-version V  低于此版本的客户端必须强制升级
  --min-cli-version V        内置/已安装 CLI 的最低兼容版本
  --min-android-sdk N     android/app/build.gradle 读不到时的兜底（默认 21）
  --min-macos-version V   覆盖 macos/Podfile 的 MACOSX_DEPLOYMENT_TARGET
  --notes TEXT            更新说明（写入 description）
  --description TEXT      同 --notes
  --notes-file FILE       从文件读取更新说明
  --release-date ISO8601  覆盖发布时间（默认当前 UTC）
  --pubspec FILE          覆盖 pubspec.yaml 路径（自检用）
  --podfile FILE          覆盖 macos/Podfile 路径（自检用）
  --gradle FILE           覆盖 android/app/build.gradle 路径（自检用）
  --key PATH              指定 Ed25519 私钥（默认 UPDATE_SIGNING_KEY 或
                          data/update_signing_key.pem）
  -h, --help              显示帮助

示例:
  ./build_all.sh android-apk macos
  tool/write_update_manifest.sh --seq 24 \
    --download-base https://github.com/OWNER/REPO/releases/download/1.0.23 \
    --notes "修复更新安装" --rollout 10
  tool/verify_release.sh --dist dist
EOF
}

fail() { echo "错误: $*" >&2; exit 1; }
warn() { echo "警告: $*" >&2; }

validate_utc() {
  python3 -I -c '
import datetime as dt, re, sys
s = sys.argv[1]
if not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]+)?Z", s):
    sys.exit("必须是 ISO8601 UTC，如 2026-12-31T00:00:00Z")
dt.datetime.fromisoformat(s.replace("Z", "+00:00"))
' "$1"
}

validate_url() {
  python3 -I -c '
import sys, urllib.parse as u
p = u.urlsplit(sys.argv[1])
if p.scheme != "https" or not p.hostname:
    sys.exit("--download-base 必须是 https:// 且带 host")
if p.username or p.password:
    sys.exit("--download-base 不允许携带 userinfo")
' "$1"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dist) [[ $# -ge 2 ]] || fail "--dist 缺少值"; DIST="$2"; shift 2 ;;
    --out) [[ $# -ge 2 ]] || fail "--out 缺少值"; OUT="$2"; shift 2 ;;
    --download-base) [[ $# -ge 2 ]] || fail "--download-base 缺少值"; DOWNLOAD_BASE="$2"; shift 2 ;;
    --platforms) [[ $# -ge 2 ]] || fail "--platforms 缺少值"; PLATFORMS="$2"; shift 2 ;;
    --store-url|--ios-store-url) [[ $# -ge 2 ]] || fail "$1 缺少值"; STORE_URL="$2"; shift 2 ;;
    --channel) [[ $# -ge 2 ]] || fail "--channel 缺少值"; CHANNEL="$2"; shift 2 ;;
    --seq) [[ $# -ge 2 ]] || fail "--seq 缺少值"; SEQ="$2"; shift 2 ;;
    --rollout) [[ $# -ge 2 ]] || fail "--rollout 缺少值"; ROLLOUT="$2"; shift 2 ;;
    --expiry) [[ $# -ge 2 ]] || fail "--expiry 缺少值"; EXPIRY="$2"; shift 2 ;;
    --min-supported-version) [[ $# -ge 2 ]] || fail "--min-supported-version 缺少值"; MIN_SUPPORTED_VERSION="$2"; shift 2 ;;
    --min-cli-version) [[ $# -ge 2 ]] || fail "--min-cli-version 缺少值"; MIN_CLI_VERSION="$2"; shift 2 ;;
    --min-android-sdk) [[ $# -ge 2 ]] || fail "--min-android-sdk 缺少值"; MIN_ANDROID_SDK="$2"; shift 2 ;;
    --min-macos-version) [[ $# -ge 2 ]] || fail "--min-macos-version 缺少值"; MIN_MACOS_OVERRIDE="$2"; shift 2 ;;
    --notes|--description) [[ $# -ge 2 ]] || fail "$1 缺少值"; NOTES="$2"; shift 2 ;;
    --notes-file)
      [[ $# -ge 2 ]] || fail "--notes-file 缺少值"
      [[ -f "$2" ]] || fail "找不到 --notes-file: $2"
      NOTES="$(cat "$2")"; shift 2 ;;
    --release-date) [[ $# -ge 2 ]] || fail "--release-date 缺少值"; RELEASE_DATE="$2"; shift 2 ;;
    --pubspec) [[ $# -ge 2 ]] || fail "--pubspec 缺少值"; PUBSPEC="$2"; shift 2 ;;
    --podfile) [[ $# -ge 2 ]] || fail "--podfile 缺少值"; PODFILE="$2"; shift 2 ;;
    --gradle) [[ $# -ge 2 ]] || fail "--gradle 缺少值"; GRADLE="$2"; shift 2 ;;
    --key) [[ $# -ge 2 ]] || fail "--key 缺少值"; KEY="$2"; shift 2 ;;
    --mandatory)
      if [[ $# -ge 2 && ( "$2" == "true" || "$2" == "false" ) ]]; then MANDATORY="$2"; shift 2
      else MANDATORY="true"; shift; fi ;;
    --yanked)
      if [[ $# -ge 2 && ( "$2" == "true" || "$2" == "false" ) ]]; then YANKED="$2"; shift 2
      else YANKED="true"; shift; fi ;;
    -h|--help) usage; exit 0 ;;
    *) fail "未知参数: $1（用 --help 查看用法）" ;;
  esac
done

[[ -f "$SIGN_PY" ]] || fail "找不到签名工具 $SIGN_PY"
[[ -f "$PUBSPEC" ]] || fail "找不到 pubspec.yaml: $PUBSPEC"
[[ -n "$SEQ" ]] || fail "必须提供 --seq（单调递增正整数，防止重放/降级）"
[[ "$SEQ" =~ ^[1-9][0-9]*$ ]] || fail "--seq 必须是正整数: $SEQ"
[[ "$ROLLOUT" =~ ^[0-9]+$ ]] || fail "--rollout 必须是 0–100 的整数: $ROLLOUT"
(( 10#$ROLLOUT <= 100 )) || fail "--rollout 必须在 0–100: $ROLLOUT"
ROLLOUT="$((10#$ROLLOUT))"
[[ "$CHANNEL" == "stable" || "$CHANNEL" == "beta" ]] || fail "--channel 只能是 stable / beta: $CHANNEL"
[[ "$MIN_ANDROID_SDK" =~ ^[0-9]+$ ]] || fail "--min-android-sdk 必须是整数: $MIN_ANDROID_SDK"
DOWNLOAD_BASE="${DOWNLOAD_BASE%/}"
validate_url "$DOWNLOAD_BASE" || fail "--download-base 不是合法的 https URL: $DOWNLOAD_BASE"
validate_utc "$RELEASE_DATE" || fail "--release-date 格式非法: $RELEASE_DATE"
if [[ -n "$EXPIRY" ]]; then
  validate_utc "$EXPIRY" || fail "--expiry 格式非法: $EXPIRY"
fi
# R3#5：可选版本字段严格 x.y.z，禁止空白/前后空格/非法版本（canonical payload 原样写值）。
for value in "$MIN_SUPPORTED_VERSION" "$MIN_CLI_VERSION"; do
  if [[ -n "$value" ]]; then
    [[ "$value" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
      || fail "min 版本必须是严格 x.y.z（禁止空白/前后空格）: '$value'"
  fi
done

# 客户端 host 白名单（verify_release.sh 会硬性校验），这里提前提示，避免生成后必被拒。
DL_HOST="$(python3 -I -c 'import sys,urllib.parse as u; print(u.urlsplit(sys.argv[1]).hostname or "")' "$DOWNLOAD_BASE")"
case "$DL_HOST" in
  release.shepaw.com|github.com|objects.githubusercontent.com|release-assets.githubusercontent.com) ;;
  *) warn "downloadUrl host '$DL_HOST' 不在客户端白名单（release.shepaw.com / github.com / objects.githubusercontent.com / release-assets.githubusercontent.com），verify_release.sh 将拒绝此清单" ;;
esac

# 版本：version: x.y.z+build；build 号兜底统一为 1。
VERSION_LINE="$(python3 -I -c '
import re, sys
for line in open(sys.argv[1], encoding="utf-8"):
    m = re.match(r"^version:\s*([^\s#]+)", line)
    if m:
        print(m.group(1).strip("\"\x27"))
        break
' "$PUBSPEC")"
VERSION="${VERSION_LINE%%+*}"
if [[ "$VERSION_LINE" == *"+"* ]]; then BUILD="${VERSION_LINE#*+}"; else BUILD="1"; fi
[[ -n "$BUILD" ]] || BUILD="1"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "pubspec.yaml 的 version 不是 x.y.z: $VERSION_LINE"
[[ "$BUILD" =~ ^[0-9]+$ ]] || fail "pubspec.yaml 的 buildNumber 不是十进制: $VERSION_LINE"

# minMacOSVersion：从 Podfile 的 MACOSX_DEPLOYMENT_TARGET 读，不硬编码。
if [[ -n "$MIN_MACOS_OVERRIDE" ]]; then
  MIN_MACOS="$MIN_MACOS_OVERRIDE"
else
  [[ -f "$PODFILE" ]] || fail "找不到 ${PODFILE}，无法读取 MACOSX_DEPLOYMENT_TARGET（可用 --min-macos-version 指定）"
  MIN_MACOS="$(sed -nE "s/.*MACOSX_DEPLOYMENT_TARGET[^=]*=[[:space:]]*['\"]?([0-9]+([.][0-9]+)*).*/\1/p" "$PODFILE" | head -n1)"
fi
[[ "$MIN_MACOS" =~ ^[0-9]+([.][0-9]+)*$ ]] || fail "minMacOSVersion 读取失败或格式非法: ${MIN_MACOS:-<空>}"

# minAndroidSdk：优先取 build.gradle 中的数值；flutter.minSdkVersion 读不到数值时用参数兜底。
GRADLE_MIN=""
if [[ -f "$GRADLE" ]]; then
  GRADLE_MIN="$(sed -nE 's/^[[:space:]]*minSdk(Version)?[[:space:]]+([0-9]+).*/\2/p' "$GRADLE" | head -n1)"
fi
if [[ -z "$GRADLE_MIN" ]]; then
  for props in "$GRADLE_PROPS" "$LOCAL_PROPS"; do
    [[ -f "$props" ]] || continue
    candidate="$(sed -nE 's/^[[:space:]]*flutter[.]minSdkVersion[[:space:]]*=[[:space:]]*([0-9]+).*/\1/p' "$props" | head -n1)"
    if [[ -n "$candidate" ]]; then GRADLE_MIN="$candidate"; break; fi
  done
fi
if [[ -n "$GRADLE_MIN" ]]; then
  MIN_ANDROID_SDK="$GRADLE_MIN"
  echo "minAndroidSdk=${MIN_ANDROID_SDK}（来自 Gradle 配置）"
else
  echo "minAndroidSdk=${MIN_ANDROID_SDK}（Gradle 用 flutter.minSdkVersion，取 --min-android-sdk 兜底）"
fi

# 平台矩阵：显式声明；除 iOS store 外，缺任一平台产物即失败。
IFS=',' read -r -a PLATFORM_LIST <<< "$PLATFORMS"
[[ ${#PLATFORM_LIST[@]} -gt 0 ]] || fail "--platforms 不能为空"
declare -a WANTED=()
for platform in "${PLATFORM_LIST[@]}"; do
  platform="${platform//[[:space:]]/}"
  case "$platform" in
    android|macos|ios|windows|linux) WANTED+=("$platform") ;;
    *) fail "--platforms 含不支持的平台: $platform" ;;
  esac
done

# iOS（capability=store）：不下载，downloadUrl 直接写商店地址。
# 必须显式给 --store-url，并由 manifest_sign.py 按 Dart isAllowedStoreUrl 同口径校验。
HAS_IOS=0
for platform in "${WANTED[@]}"; do
  if [[ "$platform" == "ios" ]]; then HAS_IOS=1; fi
done
if (( HAS_IOS == 1 )); then
  [[ -n "$STORE_URL" ]] \
    || fail "声明 ios 时必须提供 --store-url（apps.apple.com / testflight.apple.com / itunes.apple.com 的商店地址）"
  python3 -I "$SIGN_PY" check-store-url --url "$STORE_URL" \
    || fail "--store-url 不是白名单内的 iOS 商店地址: $STORE_URL"
else
  [[ -z "$STORE_URL" ]] || fail "--store-url 只在 --platforms 含 ios 时可用"
fi

[[ -d "$DIST" ]] || fail "产物目录不存在: $DIST"
DIST="$(cd "$DIST" && pwd)"
if [[ -z "$OUT" ]]; then OUT="$DIST/update"; fi
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
[[ "$OUT" != "/" && "$OUT" != "$ROOT" && "$OUT" != "$DIST" ]] || fail "拒绝清空不安全的输出目录: $OUT"

# 私钥门禁：必须在清空输出目录之前确认，私钥缺失/与内置公钥不符直接失败。
if [[ -n "$KEY" ]]; then
  python3 -I "$SIGN_PY" check-key --key "$KEY" || fail "私钥不可用"
else
  python3 -I "$SIGN_PY" check-key || fail "私钥不可用"
fi

sign_manifest() {
  local dest="$1"
  if [[ -n "$KEY" ]]; then
    python3 -I "$SIGN_PY" sign-manifest --out "$dest" --key "$KEY"
  else
    python3 -I "$SIGN_PY" sign-manifest --out "$dest"
  fi
}

sha256_hex() {
  python3 -I -c '
import hashlib, sys
h = hashlib.sha256()
with open(sys.argv[1], "rb") as f:
    for chunk in iter(lambda: f.read(1 << 20), b""):
        h.update(chunk)
print(h.hexdigest())
' "$1"
}

# 整个 JSON 对象由 python3 序列化（值全部走 argv，杜绝手工拼 JSON 的转义漏洞）。
emit_manifest_json() {
  python3 -I - "$@" <<'PY'
import json, sys
args = sys.argv[1:]
if len(args) % 3 != 0:
    raise SystemExit("内部错误: 字段参数必须成组 (kind, name, value)")
obj = {}
for kind, name, value in zip(args[0::3], args[1::3], args[2::3]):
    if kind == "str":
        obj[name] = value
    elif kind in ("int", "optint"):
        if kind == "optint" and value == "":
            continue
        obj[name] = int(value)
    elif kind == "bool":
        if value not in ("true", "false"):
            raise SystemExit(f"内部错误: {name} 不是 bool: {value}")
        obj[name] = value == "true"
    elif kind == "opt":
        if value == "":
            continue
        obj[name] = value
    else:
        raise SystemExit(f"内部错误: 未知字段类型 {kind}")
print(json.dumps(obj, ensure_ascii=False, indent=2))
PY
}

# 按 $VERSION 精确匹配产物；同平台出现多个版本候选直接报错，绝不静默取第一个。
resolve_artifact() {
  local platform="$1" suffix="$2" expected candidates
  expected="shepaw-$VERSION-$platform-release.$suffix"
  shopt -s nullglob
  candidates=("$DIST"/shepaw-*-"$platform"-release."$suffix")
  shopt -u nullglob
  if [[ ${#candidates[@]} -gt 1 ]]; then
    echo "错误: $DIST 中 $platform 产物出现多个候选，要求按 $VERSION 精确匹配：" >&2
    printf '  %s\n' "${candidates[@]##*/}" >&2
    echo "请清理旧版本产物，或用 --dist 指向只含本次版本的目录" >&2
    return 1
  fi
  if [[ ${#candidates[@]} -eq 0 ]]; then
    echo "错误: 找不到 $DIST/${expected}（--platforms 声明的每个平台都必须有产物）" >&2
    return 1
  fi
  if [[ "${candidates[0]##*/}" != "$expected" ]]; then
    echo "错误: 产物版本与 pubspec.yaml 的 $VERSION 不一致：" >&2
    echo "  期望 ${expected}，实际 ${candidates[0]##*/}" >&2
    return 1
  fi
  [[ -f "${candidates[0]}" ]] || { echo "错误: 产物不是普通文件: ${candidates[0]}" >&2; return 1; }
  ARTIFACT="${candidates[0]}"
}

# 预检所有「有下载物」平台的产物：缺任一、多候选、版本不符都直接失败，且不清空输出目录。
# iOS 是 capability=store，不下载，跳过本地产物检查。
declare -a ARTIFACT_PATHS=()
ARTIFACT_INDEX=0
for platform in "${WANTED[@]}"; do
  if [[ "$platform" == "ios" ]]; then
    ARTIFACT_PATHS[$ARTIFACT_INDEX]=""
    ARTIFACT_INDEX=$((ARTIFACT_INDEX + 1))
    continue
  fi
  case "$platform" in
    android) suffix="apk" ;;
    macos|linux) suffix="tar.gz" ;;
    windows) suffix="zip" ;;
  esac
  resolve_artifact "$platform" "$suffix"
  ARTIFACT_PATHS[$ARTIFACT_INDEX]="$ARTIFACT"
  ARTIFACT_INDEX=$((ARTIFACT_INDEX + 1))
done

# H2：只删本次 WANTED 平台对应的 App 清单，绝不删 latest-cli-*.json
# （CLI 清单由 write_cli_manifests.sh 负责，清空整个 $OUT 会让 2 份 App 清单冒充全量发布）。
shopt -s nullglob
CLI_MANIFESTS=("$OUT"/latest-cli-*.json)
shopt -u nullglob
if (( ${#CLI_MANIFESTS[@]} > 0 )); then
  warn "检测到 ${#CLI_MANIFESTS[@]} 份 latest-cli-*.json，已保留；必须用同一个 --seq 重新运行 tool/write_cli_manifests.sh，否则 verify_release.sh 会因同批 seq 不一致拒绝发布"
fi
REMOVED=0
for platform in "${WANTED[@]}"; do
  stale="$OUT/latest-$platform.json"
  if [[ -e "$stale" ]]; then
    rm -f -- "$stale"
    REMOVED=$((REMOVED + 1))
  fi
done

echo "version=$VERSION+$BUILD  seq=$SEQ  channel=$CHANNEL  rollout=$ROLLOUT"
echo "dist=$DIST"
echo "out=$OUT  (只清理本次平台清单 ${WANTED[*]}：${REMOVED} 份；CLI 清单保留)"
echo

ARTIFACT_INDEX=0
for platform in "${WANTED[@]}"; do
  ARTIFACT="${ARTIFACT_PATHS[$ARTIFACT_INDEX]}"
  ARTIFACT_INDEX=$((ARTIFACT_INDEX + 1))
  if [[ "$platform" == "ios" ]]; then
    # iOS 不下载：App 只要求 fileSize>0 与 sha256:<64hex> 通过类型校验，
    # 这两个是签名载荷里的合法占位值，不代表任何真实文件。
    name="(iOS store，无下载物)"
    size="1"
    checksum="sha256:0000000000000000000000000000000000000000000000000000000000000000"
    url="$STORE_URL"
  else
    name="$(basename "$ARTIFACT")"
    size="$(wc -c < "$ARTIFACT" | tr -d '[:space:]')"
    checksum="sha256:$(sha256_hex "$ARTIFACT")"
    url="$DOWNLOAD_BASE/$name"
  fi
  macos_min="" android_min=""
  case "$platform" in
    macos) macos_min="$MIN_MACOS" ;;
    android) android_min="$MIN_ANDROID_SDK" ;;
  esac
  dest="$OUT/latest-$platform.json"

  emit_manifest_json \
    int schemaVersion 2 \
    str channel "$CHANNEL" \
    str platform "$platform" \
    str arch universal \
    str version "$VERSION" \
    str buildNumber "$BUILD" \
    int seq "$SEQ" \
    str releaseDate "$RELEASE_DATE" \
    opt expiry "$EXPIRY" \
    str downloadUrl "$url" \
    int fileSize "$size" \
    str checksum "$checksum" \
    bool isMandatory "$MANDATORY" \
    int rollout "$ROLLOUT" \
    bool yanked "$YANKED" \
    opt minSupportedVersion "$MIN_SUPPORTED_VERSION" \
    opt minCliVersion "$MIN_CLI_VERSION" \
    opt minMacOSVersion "$macos_min" \
    optint minAndroidSdk "$android_min" \
    str description "$NOTES" \
    | sign_manifest "$dest"

  echo "已写入 $dest"
  if [[ "$platform" == "ios" ]]; then
    echo "  store:    ${url}（商店白名单已校验；iOS 不下载）"
    echo "  fileSize/checksum: 占位值（不代表实际文件）"
  else
    echo "  artifact: $name ($size bytes)"
    echo "  sha256:   ${checksum#sha256:}"
    echo "  url:      $url"
  fi
done

echo
echo "下一步：tool/verify_release.sh --dist $DIST --out $OUT"

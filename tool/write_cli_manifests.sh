#!/usr/bin/env bash
# 为独立 CLI 二进制生成 v2 清单（四个 target），与 App 清单共用同一把 Ed25519 私钥。
#   signature         规范载荷（MANIFEST_V2.md §2）的清单签名
#   packageSignature  下载到的二进制原始字节的签名（与 signature 不是同一对象）
#
# 版本权威（R3#7）：CLI 清单 version 来自 CLI 二进制自身 --version，绝不取 pubspec.yaml
# 的 App 版本。来源优先级：--cli-version/--version（显式覆盖，CI 禁用）
# > SHEPAW_CLI_VERSION_<TARGET> / --cli-version-file > SHEPAW_CLI_BIN_<TARGET> --version。
# 所有来源必须一致；可运行的二进制必须能报出 x.y.z，禁止在无版本信息的文件上签名。
# 二进制来源：显式 SHEPAW_CLI_BIN_<TARGET>，或 CLI 目录里带版本号的发布资产名。
# 生成后调用 verify_release.sh（含 version == CLI --version 门禁）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIGN_PY="$ROOT/tool/manifest_sign.py"
VERIFY="$ROOT/tool/verify_release.sh"
DIST="$ROOT/dist"
OUT=""
CLI_DIR="${SHEPAW_CLI_ARTIFACTS_DIR:-}"
if [[ -z "$CLI_DIR" && -n "${SHEPAW_CLI_DIR:-}" ]]; then CLI_DIR="$SHEPAW_CLI_DIR/target"; fi
DOWNLOAD_BASE="https://release.shepaw.com/download"
CHANNEL="stable"
SEQ=""
ROLLOUT="100"
EXPIRY=""
MANDATORY="false"
YANKED="false"
MIN_SUPPORTED_VERSION=""
MIN_CLI_VERSION=""
NOTES=""
KEY=""
VERSION_OVERRIDE=""
CLI_VERSION_OVERRIDE=""
CLI_VERSION_FILE="${SHEPAW_CLI_VERSION_FILE:-}"
BUILD_OVERRIDE=""
BUILD_DEFAULT="${SHEPAW_CLI_BUILD_NUMBER:-1}"
RELEASE_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

usage() {
  cat <<'EOF'
用法:
  tool/write_cli_manifests.sh --seq N [选项]

必需:
  --seq N                   单调递增的正整数序号

CLI 版本权威（至少提供一种；多来源必须完全一致）:
  SHEPAW_CLI_BIN_<TARGET> --version   显式二进制路径，执行 --version 取版本
  SHEPAW_CLI_VERSION_FILE FILE        版本文件（纯 x.y.z 或 target=x.y.z 映射）
  SHEPAW_CLI_VERSION_<TARGET> V       单个目标的显式版本声明
  --cli-version-file FILE / --cli-version V / --version V
                                     显式版本/版本文件；仍须与可运行二进制 --version 一致
  说明: TARGET 大写下划线，如 MACOS_AARCH64 / WINDOWS_X86_64
        --version 是 --cli-version 的兼容别名；CI（CI/GITHUB_ACTIONS）禁用显式覆盖
        不再读取 pubspec.yaml；CLI 清单用 CLI 版本，App 清单才用 App 版本

选项:
  --cli-artifacts-dir DIR   CLI 二进制来源（覆盖 SHEPAW_CLI_ARTIFACTS_DIR）
                             只接受 shepaw-cli-<cliVersion>-<os>-<arch>[.exe]
  --dist DIR                产物 / 清单目录（默认 dist/，找到的二进制会复制到这里）
  --out DIR                 清单输出目录（默认 <dist>/update，与 App 清单同目录）
  --download-base URL       https 前缀（默认 https://release.shepaw.com/download）
  --channel NAME            stable / beta
  --rollout N               0–100
  --expiry ISO8601           UTC 过期时间
  --mandatory [true|false]   强制更新
  --yanked [true|false]      撤回
  --min-supported-version V 严格 x.y.z
  --min-cli-version V        严格 x.y.z；CLI 最低兼容版本
  --notes TEXT / --description TEXT / --notes-file FILE
  --build-number N           CLI 清单 buildNumber（默认 1 / SHEPAW_CLI_BUILD_NUMBER）
  --release-date ISO8601
  --key PATH                指定私钥（默认 UPDATE_SIGNING_KEY / data/update_signing_key.pem）
  -h, --help                显示帮助

目标矩阵（固定）:
  macos-aarch64  macos-x86_64  windows-x86_64  linux-x86_64
输出: latest-cli-<os>-<arch>.json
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

while [[ $# -gt 0 ]]; do
  case "$1" in
    --cli-artifacts-dir) [[ $# -ge 2 ]] || fail "$1 缺少值"; CLI_DIR="$2"; shift 2 ;;
    --dist) [[ $# -ge 2 ]] || fail "--dist 缺少值"; DIST="$2"; shift 2 ;;
    --out) [[ $# -ge 2 ]] || fail "--out 缺少值"; OUT="$2"; shift 2 ;;
    --download-base) [[ $# -ge 2 ]] || fail "--download-base 缺少值"; DOWNLOAD_BASE="$2"; shift 2 ;;
    --channel) [[ $# -ge 2 ]] || fail "--channel 缺少值"; CHANNEL="$2"; shift 2 ;;
    --seq) [[ $# -ge 2 ]] || fail "--seq 缺少值"; SEQ="$2"; shift 2 ;;
    --rollout) [[ $# -ge 2 ]] || fail "--rollout 缺少值"; ROLLOUT="$2"; shift 2 ;;
    --expiry) [[ $# -ge 2 ]] || fail "--expiry 缺少值"; EXPIRY="$2"; shift 2 ;;
    --min-supported-version) [[ $# -ge 2 ]] || fail "$1 缺少值"; MIN_SUPPORTED_VERSION="$2"; shift 2 ;;
    --min-cli-version) [[ $# -ge 2 ]] || fail "$1 缺少值"; MIN_CLI_VERSION="$2"; shift 2 ;;
    --notes|--description) [[ $# -ge 2 ]] || fail "$1 缺少值"; NOTES="$2"; shift 2 ;;
    --notes-file)
      [[ $# -ge 2 ]] || fail "--notes-file 缺少值"
      [[ -f "$2" ]] || fail "找不到 --notes-file: $2"
      NOTES="$(cat "$2")"; shift 2 ;;
    --cli-version) [[ $# -ge 2 ]] || fail "--cli-version 缺少值"; CLI_VERSION_OVERRIDE="$2"; shift 2 ;;
    --version) [[ $# -ge 2 ]] || fail "--version 缺少值"; VERSION_OVERRIDE="$2"; shift 2 ;;
    --cli-version-file) [[ $# -ge 2 ]] || fail "--cli-version-file 缺少值"; CLI_VERSION_FILE="$2"; shift 2 ;;
    --build-number) [[ $# -ge 2 ]] || fail "--build-number 缺少值"; BUILD_OVERRIDE="$2"; shift 2 ;;
    --release-date) [[ $# -ge 2 ]] || fail "--release-date 缺少值"; RELEASE_DATE="$2"; shift 2 ;;
    --key) [[ $# -ge 2 ]] || fail "--key 缺少值"; KEY="$2"; shift 2 ;;
    --pubspec)
      fail "CLI 清单不再读取 pubspec.yaml（App 版本号会让 CLI 强制更新恒真）；请用 --cli-version-file / SHEPAW_CLI_VERSION_FILE / SHEPAW_CLI_BIN_<TARGET> --version" ;;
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

[[ -f "$SIGN_PY" && -f "$VERIFY" ]] || fail "缺少 manifest_sign.py / verify_release.sh"
[[ -n "$SEQ" ]] || fail "必须提供 --seq（单调递增正整数）"
[[ "$SEQ" =~ ^[1-9][0-9]*$ ]] || fail "--seq 必须是正整数: $SEQ"
[[ "$ROLLOUT" =~ ^[0-9]+$ ]] || fail "--rollout 必须是 0–100 的整数: $ROLLOUT"
(( 10#$ROLLOUT <= 100 )) || fail "--rollout 必须在 0–100: $ROLLOUT"
ROLLOUT="$((10#$ROLLOUT))"
[[ "$CHANNEL" == "stable" || "$CHANNEL" == "beta" ]] || fail "--channel 只能是 stable / beta"
DOWNLOAD_BASE="${DOWNLOAD_BASE%/}"
python3 -I -c '
import sys, urllib.parse as u
p = u.urlsplit(sys.argv[1])
if p.scheme != "https" or not p.hostname:
    sys.exit("--download-base 必须是带 host 的 https URL")
' "$DOWNLOAD_BASE" || fail "--download-base 不是合法的 https URL: $DOWNLOAD_BASE"
validate_utc "$RELEASE_DATE" || fail "--release-date 格式非法"
if [[ -n "$EXPIRY" ]]; then validate_utc "$EXPIRY" || fail "--expiry 格式非法"; fi
for value in "$MIN_SUPPORTED_VERSION" "$MIN_CLI_VERSION"; do
  if [[ -n "$value" ]]; then
    [[ "$value" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
      || fail "min 版本必须是严格 x.y.z（禁止空白/前后空格）: '$value'"
  fi
done
BUILD="${BUILD_OVERRIDE:-$BUILD_DEFAULT}"
[[ "$BUILD" =~ ^[0-9]+$ ]] || fail "buildNumber 不是十进制: $BUILD"

# H1：CI 禁用 --version / --cli-version 覆盖；本地使用也必须与二进制 --version 强比对。
if [[ -n "${CI:-}" || -n "${GITHUB_ACTIONS:-}" ]]; then
  if [[ -n "$VERSION_OVERRIDE" || -n "$CLI_VERSION_OVERRIDE" ]]; then
    fail "CI 禁用 --version/--cli-version 覆盖；请用 SHEPAW_CLI_BIN_<TARGET> --version 或 SHEPAW_CLI_VERSION_FILE"
  fi
fi
if [[ -n "$VERSION_OVERRIDE" && -n "$CLI_VERSION_OVERRIDE" && "$VERSION_OVERRIDE" != "$CLI_VERSION_OVERRIDE" ]]; then
  fail "--version 与 --cli-version 给出不同版本: $VERSION_OVERRIDE / $CLI_VERSION_OVERRIDE"
fi
EXPLICIT_VERSION="${CLI_VERSION_OVERRIDE:-$VERSION_OVERRIDE}"
EXPLICIT_VERSION="${EXPLICIT_VERSION:-${SHEPAW_CLI_VERSION:-}}"
if [[ -n "$EXPLICIT_VERSION" ]]; then
  [[ "$EXPLICIT_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
    || fail "显式 CLI 版本必须是严格 x.y.z: $EXPLICIT_VERSION"
fi
if [[ -n "$CLI_VERSION_FILE" ]]; then
  [[ -f "$CLI_VERSION_FILE" ]] || fail "找不到 CLI 版本文件: $CLI_VERSION_FILE"
  python3 -I "$SIGN_PY" cli-version --file "$CLI_VERSION_FILE" >/dev/null \
    || fail "CLI 版本文件不是合法/一致的版本声明: $CLI_VERSION_FILE"
fi

# 私钥门禁：与 App 清单用同一把钥匙，且与 tool/update_public_key.hex 一致。
if [[ -n "$KEY" ]]; then
  python3 -I "$SIGN_PY" check-key --key "$KEY" || fail "私钥不可用"
else
  python3 -I "$SIGN_PY" check-key || fail "私钥不可用"
fi

sign_manifest() {
  local dest="$1"
  if [[ -n "$KEY" ]]; then
    python3 -I "$SIGN_PY" sign-manifest --out "$dest" --key "$KEY" --require-package-signature
  else
    python3 -I "$SIGN_PY" sign-manifest --out "$dest" --require-package-signature
  fi
}

# 同一把私钥、两个签名对象：signature 由 sign-manifest 签规范载荷，
# packageSignature 由 sign_bytes 签下载到的二进制原始字节。
sign_package_bytes() {
  local file="$1"
  if [[ -n "$KEY" ]]; then
    python3 -I "$SIGN_PY" sign-bytes --key "$KEY" < "$file"
  else
    python3 -I "$SIGN_PY" sign-bytes < "$file"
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

[[ -d "$DIST" ]] || mkdir -p "$DIST"
DIST="$(cd "$DIST" && pwd)"
if [[ -z "$OUT" ]]; then OUT="$DIST/update"; fi
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
[[ "$OUT" != "/" && "$OUT" != "$ROOT" && "$OUT" != "$DIST" ]] || fail "拒绝清空不安全的输出目录: $OUT"

TARGETS=(macos-aarch64 macos-x86_64 windows-x86_64 linux-x86_64)
declare -a EXPLICIT_BIN=()
declare -a DECLARED=()
declare -a ACTUAL=()
declare -a NONRUN=()
declare -a BIN_PATHS=()
declare -a ASSET_NAMES=()

# 阶段 1：收集所有版本来源。二进制 --version 是权威；显式覆盖/版本文件是声明，
# 二者任一不一致都直接失败（H1 硬门槛）。
for i in "${!TARGETS[@]}"; do
  target="${TARGETS[$i]}"
  upper="$(printf '%s' "$target" | tr '[:lower:]-' '[:upper:]_')"
  EXPLICIT_BIN[$i]="$(printenv "SHEPAW_CLI_BIN_$upper" 2>/dev/null || true)"
  if [[ -n "${EXPLICIT_BIN[$i]}" && ! -f "${EXPLICIT_BIN[$i]}" ]]; then
    fail "SHEPAW_CLI_BIN_$upper 指向的文件不存在: ${EXPLICIT_BIN[$i]}"
  fi
  DECLARED[$i]="$EXPLICIT_VERSION"
  if [[ -n "$CLI_VERSION_FILE" ]]; then
    from_file="$(python3 -I "$SIGN_PY" cli-version --file "$CLI_VERSION_FILE" --target "$target")" \
      || fail "CLI 版本文件无法解析 $target 的版本"
    if [[ -n "${DECLARED[$i]}" && "${DECLARED[$i]}" != "$from_file" ]]; then
      fail "$target 版本来源冲突：显式 ${DECLARED[$i]} vs 版本文件 $from_file"
    fi
    DECLARED[$i]="$from_file"
  fi
  from_env="$(printenv "SHEPAW_CLI_VERSION_$upper" 2>/dev/null || true)"
  if [[ -n "$from_env" ]]; then
    [[ "$from_env" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
      || fail "SHEPAW_CLI_VERSION_$upper 不是严格 x.y.z: $from_env"
    if [[ -n "${DECLARED[$i]}" && "${DECLARED[$i]}" != "$from_env" ]]; then
      fail "$target 版本来源冲突：显式 ${DECLARED[$i]} vs 环境变量 $from_env"
    fi
    DECLARED[$i]="$from_env"
  fi
  if [[ -n "${EXPLICIT_BIN[$i]}" ]]; then
    if version_out="$(python3 -I "$SIGN_PY" cli-version --bin "${EXPLICIT_BIN[$i]}" 2>&1)"; then
      ACTUAL[$i]="$version_out"
    else
      rc=$?
      if (( rc == 1 )); then
        fail "禁止在无版本信息的文件上签名（SHEPAW_CLI_BIN_${upper}）：$version_out"
      fi
      NONRUN[$i]=1
    fi
  fi
done

VERSION=""
for i in "${!TARGETS[@]}"; do
  if [[ -n "${ACTUAL[$i]:-}" ]]; then VERSION="${ACTUAL[$i]}"; break; fi
done
if [[ -z "$VERSION" ]]; then
  for i in "${!TARGETS[@]}"; do
    if [[ -n "${DECLARED[$i]:-}" ]]; then VERSION="${DECLARED[$i]}"; break; fi
  done
fi
[[ -n "$VERSION" ]] || fail "无法取得 CLI 版本：请提供 SHEPAW_CLI_BIN_<TARGET>（支持 --version）、SHEPAW_CLI_VERSION_FILE、SHEPAW_CLI_VERSION_<TARGET> 或 --cli-version；CLI 清单绝不回退到 pubspec.yaml 的 App 版本"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "CLI 版本不是严格 x.y.z: $VERSION"
for i in "${!TARGETS[@]}"; do
  for value in "${ACTUAL[$i]:-}" "${DECLARED[$i]:-}"; do
    if [[ -n "$value" && "$value" != "$VERSION" ]]; then
      fail "${TARGETS[$i]} 的 CLI 版本与本次 $VERSION 不一致：${value}（--version 覆盖/版本声明/二进制输出必须全部一致）"
    fi
  done
done

if [[ -z "$CLI_DIR" ]]; then
  CLI_DIR="$DIST/cli"
  warn "未设置 SHEPAW_CLI_ARTIFACTS_DIR，改用 $CLI_DIR"
fi
if [[ ! -d "$CLI_DIR" ]]; then
  warn "CLI 二进制来源目录不存在: ${CLI_DIR}（可用 SHEPAW_CLI_BIN_<TARGET> 显式指定）"
fi

# H1：只认显式路径或带本次 CLI 版本号的发布资产名；删掉所有不带版本名的回退候选
# （旧二进制会冒充新版本）。无 --version 信息的文件一律不签名。
find_binary() {
  local os="$1" arch="$2" ext="$3" explicit="$4" candidate
  if [[ -n "$explicit" ]]; then
    [[ -f "$explicit" && -s "$explicit" ]] || fail "CLI 二进制不是非空普通文件: $explicit"
    FOUND="$explicit"
    return 0
  fi
  candidate="$CLI_DIR/shepaw-cli-$VERSION-$os-$arch$ext"
  if [[ -f "$candidate" && -s "$candidate" ]]; then
    FOUND="$candidate"
    return 0
  fi
  FOUND=""
  return 1
}

# 阶段 2：预检四个 target。全缺直接失败；缺个别只警告并跳过。
# 每个找到的二进制都必须过版本硬门槛，且不清空已有 App 清单。
FOUND_COUNT=0
for i in "${!TARGETS[@]}"; do
  target="${TARGETS[$i]}"
  os="${target%%-*}"
  arch="${target#*-}"
  ext=""
  if [[ "$os" == "windows" ]]; then ext=".exe"; fi
  if find_binary "$os" "$arch" "$ext" "${EXPLICIT_BIN[$i]:-}"; then
    path="$FOUND"
    if [[ -z "${ACTUAL[$i]:-}" ]]; then
      if version_out="$(python3 -I "$SIGN_PY" cli-version --bin "$path" 2>&1)"; then
        ACTUAL[$i]="$version_out"
      else
        rc=$?
        if (( rc == 1 )); then
          fail "禁止在无版本信息的文件上签名：$version_out"
        fi
        NONRUN[$i]=1
      fi
    fi
    if [[ -n "${ACTUAL[$i]:-}" ]]; then
      [[ "${ACTUAL[$i]}" == "$VERSION" ]] \
        || fail "版本硬门槛失败：$path --version=${ACTUAL[$i]}，本次声明 ${VERSION}（禁止用旧二进制冒充新版本）"
    else
      [[ -n "${DECLARED[$i]:-}" ]] \
        || fail "禁止在无版本信息的文件上签名：$path 无法在本机执行 --version，且没有 SHEPAW_CLI_VERSION_FILE / SHEPAW_CLI_VERSION_<TARGET> / --cli-version 声明"
      [[ "${DECLARED[$i]}" == "$VERSION" ]] \
        || fail "版本硬门槛失败：$path 版本声明 ${DECLARED[$i]} != $VERSION"
      warn "$target 的 $path 无法在本机执行 --version；采用显式版本声明 ${VERSION}（发布门禁会打印同一警告）"
    fi
    ASSET_NAMES[$i]="shepaw-cli-$VERSION-$os-$arch$ext"
    BIN_PATHS[$i]="$path"
    FOUND_COUNT=$((FOUND_COUNT + 1))
  else
    upper="$(printf '%s' "$target" | tr '[:lower:]-' '[:upper:]_')"
    warn "跳过 ${target}：找不到 CLI 二进制（只认 SHEPAW_CLI_BIN_$upper 或 $CLI_DIR/shepaw-cli-$VERSION-$target${ext}）"
    BIN_PATHS[$i]=""
    ASSET_NAMES[$i]=""
  fi
done
if (( FOUND_COUNT == 0 )); then
  fail "四个 target 的 CLI 二进制全部缺失（${CLI_DIR}），没有生成任何清单"
fi

# 只清理本脚本负责的 CLI 清单，绝不碰 App 的 latest-<platform>.json。
shopt -s nullglob
STALE=("$OUT"/latest-cli-*.json)
shopt -u nullglob
if (( ${#STALE[@]} > 0 )); then
  rm -f -- "${STALE[@]}"
  echo "已清理 ${#STALE[@]} 份旧的 latest-cli-*.json"
fi

echo "cli version=$VERSION  build=$BUILD  seq=$SEQ  channel=$CHANNEL"
echo "版本来源: 二进制 --version / 显式声明（绝不取 pubspec.yaml）"
echo "cli artifacts: $CLI_DIR"
echo "dist=$DIST  out=$OUT"
echo

WROTE=0
for i in "${!TARGETS[@]}"; do
  source_binary="${BIN_PATHS[$i]}"
  if [[ -z "$source_binary" ]]; then continue; fi
  asset_name="${ASSET_NAMES[$i]}"
  asset="$DIST/$asset_name"
  if [[ "$source_binary" != "$asset" ]]; then
    cp -p "$source_binary" "$asset"
  fi
  size="$(wc -c < "$asset" | tr -d '[:space:]')"
  checksum="sha256:$(sha256_hex "$asset")"
  package_signature="$(sign_package_bytes "$asset")"
  url="$DOWNLOAD_BASE/$asset_name"
  target="${TARGETS[$i]}"
  os="${target%%-*}"
  arch="${target#*-}"
  dest="$OUT/latest-cli-$os-$arch.json"

  emit_manifest_json \
    int schemaVersion 2 \
    str channel "$CHANNEL" \
    str platform "$os" \
    str arch "$arch" \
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
    str packageSignature "$package_signature" \
    str description "$NOTES" \
    | sign_manifest "$dest"

  WROTE=$((WROTE + 1))
  echo "已写入 $dest"
  echo "  binary: $asset_name ($size bytes, 来源 $source_binary)"
  echo "  sha256: ${checksum#sha256:}"
  echo "  packageSignature: 覆盖二进制原始字节"
done

# 自检（H1）：把每个目标的已核实版本显式传给 verify_release.sh；非本机可执行的
# 交叉编译二进制可用声明过关，但版本错配 / seq 回退 / 缺 packageSignature 仍必须失败。
for i in "${!TARGETS[@]}"; do
  if [[ -n "${BIN_PATHS[$i]}" ]]; then
    upper="$(printf '%s' "${TARGETS[$i]}" | tr '[:lower:]-' '[:upper:]_')"
    # 优先传二进制实际 --version，自检再独立比对一次（不是简单回写声明值）。
    export "SHEPAW_CLI_VERSION_$upper=${ACTUAL[$i]:-${DECLARED[$i]:-$VERSION}}"
  fi
done
if [[ -n "$CLI_VERSION_FILE" ]]; then
  export SHEPAW_CLI_VERSION_FILE="$CLI_VERSION_FILE"
fi

echo
echo "== 生成后校验 =="
bash "$VERIFY" --dist "$DIST" --out "$OUT" --pattern 'latest-cli-*.json' --no-expect-matrix

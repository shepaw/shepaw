#!/usr/bin/env bash
# 发布门禁：逐份校验 dist/update/*.json 的 v2 清单（字段、签名、产物、URL、过期）。
# --online 额外用 curl HEAD/GET 校验每个 downloadUrl 可达且下载物 size/sha256 一致。
# 重定向不盲跟随：--max-redirs 0 逐跳解析 Location，每跳重跑 host 白名单。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIGN_PY="$ROOT/tool/manifest_sign.py"
PUBKEY_FILE="$ROOT/tool/update_public_key.hex"
DIST="$ROOT/dist"
OUT=""
PATTERN="*.json"
ONLINE=0
PUBKEY_HEX=""
PLATFORMS="${SHEPAW_RELEASE_PLATFORMS:-android,macos}"
MIN_SEQ="${SHEPAW_RELEASE_MIN_SEQ:-${RELEASE_MIN_SEQ:-0}}"
CLI_VERSION_FILE="${SHEPAW_CLI_VERSION_FILE:-}"
CLI_VERSION_EXPECT="${SHEPAW_CLI_VERSION:-}"
REQUIRE_CLI_BINARY=0
NO_EXPECT_CLI=0
NO_EXPECT_MATRIX=0
EXPECT_MANIFESTS=""
declare -a ARTIFACT_DIRS=()
declare -a SEARCH_DIRS=()
declare -a EXPECTED=()
CLI_TARGETS=(macos-aarch64 macos-x86_64 windows-x86_64 linux-x86_64)

usage() {
  cat <<'EOF'
用法:
  tool/verify_release.sh [选项]

选项:
  --dist DIR            本地产物目录（默认 dist/）
  --out DIR             清单目录（默认 <dist>/update；也可用 --update-dir）
  --artifact-dir DIR    附加产物查找目录，可重复（CLI 二进制常在别处）
  --pattern GLOB        清单文件名匹配（默认 *.json；窄化时跳过默认矩阵校验）
  --platforms LIST      App 平台矩阵（默认 android,macos；来自 write_update_manifest.sh）
  --no-expect-cli       本次只发 App，不要求四份 CLI 清单（OUT 里残留的 CLI 清单仍会被判为遗留而失败，需先清理）
  --expect-manifests L  显式期望清单文件名列表（逗号分隔，覆盖推导列表）
  --no-expect-matrix    跳过期望清单矩阵（生成器自检等局部校验用）
  --min-seq N           上次发布的 seq；每份清单必须 seq > N，且同批 seq 一致
  --cli-version V       期望的 CLI 版本（只校验 latest-cli-*.json）
  --cli-version-file F  CLI 版本声明文件（纯 x.y.z 或 target=x.y.z 映射）
  --require-cli-binary  禁止仅凭版本声明通过，必须能执行二进制 --version
  --online              curl HEAD/GET 校验 URL 可达，并比对下载物 size/sha256
  --pubkey-hex HEX      覆盖内置公钥（默认读 tool/update_public_key.hex）
  -h, --help            显示帮助

环境变量:
  SHEPAW_RELEASE_MIN_SEQ / RELEASE_MIN_SEQ   --min-seq 的缺省值（CI 变量）
  SHEPAW_RELEASE_PLATFORMS                  --platforms 的缺省值
  SHEPAW_CLI_VERSION_FILE / SHEPAW_CLI_VERSION_<TARGET> / SHEPAW_CLI_BIN_<TARGET>
                                            CLI 版本权威来源（见 docs/UPDATE_RELEASE.md §7）

校验项（任一失败退出非 0 并打印具体原因）:
  schemaVersion=2、必填字段与类型、seq>0（manifest_sign.py）、expiry 未过期、
  Ed25519 清单签名、packageSignature（若有）、downloadUrl 仅 https + host 白名单、
  本地同名产物存在且 fileSize/sha256 与清单一致；
  另外：期望清单矩阵完整、seq > --min-seq 且同批一致、
  CLI 清单 version == CLI 二进制 --version（缺二进制需显式版本声明，否则失败）。
  iOS store 清单（platform=ios）校验签名/schema/expiry/seq/商店 URL 白名单，
  跳过本地产物 size/sha256 比对，--online 也跳过下载物比对（不下载）。

host 白名单（4 个，与 Dart / Rust 客户端一致）：
  release.shepaw.com、github.com、objects.githubusercontent.com、
  release-assets.githubusercontent.com
EOF
}

fail() { echo "错误: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dist) [[ $# -ge 2 ]] || fail "--dist 缺少值"; DIST="$2"; shift 2 ;;
    --out|--update-dir) [[ $# -ge 2 ]] || fail "$1 缺少值"; OUT="$2"; shift 2 ;;
    --artifact-dir) [[ $# -ge 2 ]] || fail "--artifact-dir 缺少值"; ARTIFACT_DIRS+=("$2"); shift 2 ;;
    --pattern) [[ $# -ge 2 ]] || fail "--pattern 缺少值"; PATTERN="$2"; shift 2 ;;
    --platforms) [[ $# -ge 2 ]] || fail "--platforms 缺少值"; PLATFORMS="$2"; shift 2 ;;
    --min-seq) [[ $# -ge 2 ]] || fail "--min-seq 缺少值"; MIN_SEQ="$2"; shift 2 ;;
    --cli-version) [[ $# -ge 2 ]] || fail "--cli-version 缺少值"; CLI_VERSION_EXPECT="$2"; shift 2 ;;
    --cli-version-file) [[ $# -ge 2 ]] || fail "--cli-version-file 缺少值"; CLI_VERSION_FILE="$2"; shift 2 ;;
    --expect-manifests) [[ $# -ge 2 ]] || fail "--expect-manifests 缺少值"; EXPECT_MANIFESTS="$2"; shift 2 ;;
    --require-cli-binary) REQUIRE_CLI_BINARY=1; shift ;;
    --no-expect-cli) NO_EXPECT_CLI=1; shift ;;
    --no-expect-matrix) NO_EXPECT_MATRIX=1; shift ;;
    --pubkey-hex) [[ $# -ge 2 ]] || fail "--pubkey-hex 缺少值"; PUBKEY_HEX="$2"; shift 2 ;;
    --online) ONLINE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) fail "未知参数: $1（用 --help 查看用法）" ;;
  esac
done

[[ -f "$SIGN_PY" ]] || fail "找不到签名工具 $SIGN_PY"
[[ -d "$DIST" ]] || fail "产物目录不存在: $DIST"
DIST="$(cd "$DIST" && pwd)"
if [[ -z "$OUT" ]]; then OUT="$DIST/update"; fi
[[ -d "$OUT" ]] || fail "清单目录不存在: $OUT"
OUT="$(cd "$OUT" && pwd)"
if [[ -z "$PUBKEY_HEX" ]]; then
  [[ -f "$PUBKEY_FILE" ]] || fail "找不到内置公钥 $PUBKEY_FILE"
  PUBKEY_HEX="$(tr -d '[:space:]' < "$PUBKEY_FILE")"
fi
python3 -I -c 'import re,sys; sys.exit(0 if re.fullmatch(r"[0-9a-fA-F]{64}", sys.argv[1]) else 1)' "$PUBKEY_HEX" \
  || fail "公钥 hex 必须是 64 位: $PUBKEY_HEX"
[[ "$MIN_SEQ" =~ ^[0-9]+$ ]] || fail "--min-seq 必须是非负整数: $MIN_SEQ"
if [[ -n "$CLI_VERSION_EXPECT" ]]; then
  [[ "$CLI_VERSION_EXPECT" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
    || fail "--cli-version 必须是严格 x.y.z: $CLI_VERSION_EXPECT"
fi
if [[ -n "$CLI_VERSION_FILE" ]]; then
  [[ -f "$CLI_VERSION_FILE" ]] || fail "找不到 --cli-version-file: $CLI_VERSION_FILE"
  python3 -I "$SIGN_PY" cli-version --file "$CLI_VERSION_FILE" >/dev/null \
    || fail "--cli-version-file 不是合法/一致的 CLI 版本声明: $CLI_VERSION_FILE"
fi
if [[ "$ONLINE" -eq 1 ]]; then
  command -v curl >/dev/null 2>&1 || fail "--online 需要 curl，但 PATH 中找不到"
fi

declare -a PLATFORM_LIST=()
IFS=',' read -r -a PLATFORM_LIST <<< "$PLATFORMS"
for platform in "${PLATFORM_LIST[@]}"; do
  platform="${platform//[[:space:]]/}"
  case "$platform" in
    android|macos|ios|windows|linux) ;;
    *) fail "--platforms 含不支持的平台: $platform" ;;
  esac
done
(( ${#PLATFORM_LIST[@]} > 0 )) || fail "--platforms 不能为空"

declare -a EXTRA=()
SEARCH_DIRS=("$DIST")
for d in ${ARTIFACT_DIRS[@]+"${ARTIFACT_DIRS[@]}"}; do
  [[ -d "$d" ]] || fail "--artifact-dir 不存在: $d"
  EXTRA+=(--artifact-dir "$d")
  SEARCH_DIRS+=("$d")
done

contains_expected() {
  local needle="$1" item
  for item in ${EXPECTED[@]+"${EXPECTED[@]}"}; do
    [[ "$item" == "$needle" ]] && return 0
  done
  return 1
}

# M2：默认要求「App --platforms + CLI 四目标」完整矩阵，缺任一即失败。
if (( NO_EXPECT_MATRIX == 0 )) && { [[ "$PATTERN" == '*.json' ]] || [[ -n "$EXPECT_MANIFESTS" ]]; }; then
  if [[ -n "$EXPECT_MANIFESTS" ]]; then
    IFS=',' read -r -a EXPECTED <<< "$EXPECT_MANIFESTS"
    for i in "${!EXPECTED[@]}"; do
      EXPECTED[$i]="${EXPECTED[$i]//[[:space:]]/}"
      [[ "${EXPECTED[$i]}" =~ ^latest-[A-Za-z0-9_.-]+\.json$ ]] \
        || fail "--expect-manifests 含非法文件名: ${EXPECTED[$i]}"
    done
  else
    for platform in "${PLATFORM_LIST[@]}"; do
      EXPECTED+=("latest-$platform.json")
    done
    if (( NO_EXPECT_CLI == 0 )); then
      for target in "${CLI_TARGETS[@]}"; do
        EXPECTED+=("latest-cli-$target.json")
      done
    fi
  fi
  for name in "${EXPECTED[@]}"; do
    [[ -f "$OUT/$name" ]] || fail "缺少必须清单 $OUT/${name}（期望矩阵：${EXPECTED[*]}）"
  done
fi

shopt -s nullglob
FILES=("$OUT"/$PATTERN)
shopt -u nullglob
if (( ${#FILES[@]} == 0 )); then
  fail "$OUT 中没有匹配 $PATTERN 的清单；没有签名清单不能发布"
fi
if (( ${#EXPECTED[@]} > 0 )); then
  for file in "${FILES[@]}"; do
    contains_expected "$(basename "$file")" \
      || fail "$OUT 存在非本次期望/遗留的清单 $(basename "$file")（期望矩阵：${EXPECTED[*]}）；请用正确 --platforms 重新生成，不要留旧清单"
  done
fi

echo "校验目录: ${OUT}（${PATTERN}，${#FILES[@]} 份）"
echo "产物目录: $DIST"
if (( ${#EXTRA[@]} > 0 )); then echo "附加目录: ${EXTRA[*]}"; fi
echo "公钥:     $PUBKEY_HEX"
if (( ${#EXPECTED[@]} > 0 )); then echo "期望矩阵: ${EXPECTED[*]}"; fi
echo "min-seq:  ${MIN_SEQ}（每份 seq 必须 > min-seq 且同批一致）"
echo

# H3：manifest_sign.py validate_manifest 仍只保证 seq>0；发布门禁另加
# 「大于上次发布」与「同批一致」，防止旧签名清单重放/混批。
declare -a SEQ_VALUES=()
for file in "${FILES[@]}"; do
  seq="$(python3 -I "$SIGN_PY" field --file "$file" --key seq)" \
    || fail "无法读取 $(basename "$file") 的 seq"
  [[ "$seq" =~ ^[1-9][0-9]*$ ]] || fail "$(basename "$file") 的 seq 不是正整数: $seq"
  python3 -I -c 'import sys; sys.exit(0 if int(sys.argv[1]) > int(sys.argv[2]) else 1)' "$seq" "$MIN_SEQ" \
    || fail "$(basename "$file") seq=$seq 未大于 --min-seq=${MIN_SEQ}（seq 回退/旧清单重放）"
  SEQ_VALUES+=("$seq")
done
FIRST_SEQ="${SEQ_VALUES[0]}"
for seq in "${SEQ_VALUES[@]}"; do
  [[ "$seq" == "$FIRST_SEQ" ]] \
    || fail "同一批清单 seq 不一致: ${SEQ_VALUES[*]}（必须全部用同一个 --seq 重新生成）"
done

verify_one() {
  local file="$1" base
  local -a args=(--file "$file" --dist "$DIST" ${EXTRA[@]+"${EXTRA[@]}"} --pubkey-hex "$PUBKEY_HEX")
  base="$(basename "$file")"
  # 契约 §1：packageSignature 是 CLI 清单必填字段。
  if [[ "$base" == latest-cli-*.json ]]; then
    args+=(--require-package-signature)
  fi
  python3 -I "$SIGN_PY" verify-manifest "${args[@]}"
}

# R3#7：CLI 清单 version 必须等于 CLI 二进制 --version（不是 App/pubspec 版本）。
# 优先用已签名的本地产物本身；交叉编译二进制不能执行时，必须有显式版本声明，
# 且打印警告（缺失声明/无版本信息一律失败，绝不静默通过）。
cli_version_gate() {
  local file="$1" base target upper manifest_version declared="" bin_env bin_path="" asset="" out rc primary=""
  base="$(basename "$file")"
  case "$base" in latest-cli-*.json) ;; *) return 0 ;; esac
  target="${base#latest-cli-}"
  target="${target%.json}"
  upper="$(printf '%s' "$target" | tr '[:lower:]-' '[:upper:]_')"
  manifest_version="$(python3 -I "$SIGN_PY" field --file "$file" --key version)" || {
    echo "  - CLI 版本门禁失败：无法读取 $base 的 version" >&2
    return 1
  }
  if [[ -n "$CLI_VERSION_EXPECT" && "$manifest_version" != "$CLI_VERSION_EXPECT" ]]; then
    echo "  - CLI 版本门禁失败：$base version=${manifest_version}，--cli-version=$CLI_VERSION_EXPECT" >&2
    return 1
  fi
  declared="$(printenv "SHEPAW_CLI_VERSION_$upper" 2>/dev/null || true)"
  if [[ -z "$declared" && -n "$CLI_VERSION_FILE" ]]; then
    declared="$(python3 -I "$SIGN_PY" cli-version --file "$CLI_VERSION_FILE" --target "$target")" || {
      echo "  - CLI 版本门禁失败：版本文件缺少 $target 的声明" >&2
      return 1
    }
  fi
  if [[ -n "$declared" ]]; then
    [[ "$declared" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
      echo "  - CLI 版本门禁失败：SHEPAW_CLI_VERSION_$upper 不是 x.y.z: $declared" >&2
      return 1
    }
    [[ "$declared" == "$manifest_version" ]] || {
      echo "  - CLI 版本门禁失败：$base version=${manifest_version}，版本声明=$declared" >&2
      return 1
    }
  fi

  asset="$(python3 -I "$SIGN_PY" asset-name --file "$file")" || {
    echo "  - CLI 版本门禁失败：无法从 $base 的 downloadUrl 取产物名" >&2
    return 1
  }
  for d in "${SEARCH_DIRS[@]}"; do
    if [[ -f "$d/$asset" ]]; then primary="$d/$asset"; break; fi
  done
  bin_env="SHEPAW_CLI_BIN_$upper"
  bin_path="$(printenv "$bin_env" 2>/dev/null || true)"

  if [[ -n "$primary" ]]; then
    if out="$(python3 -I "$SIGN_PY" cli-version --bin "$primary" 2>&1)"; then
      [[ "$out" == "$manifest_version" ]] || {
        echo "  - CLI 版本门禁失败：$base version=${manifest_version}，但 $primary --version=$out" >&2
        return 1
      }
      echo "  CLI 二进制 --version=$out 与清单 version 一致 ($primary)"
      return 0
    else
      rc=$?
      if (( rc == 1 )); then
        echo "  - CLI 版本门禁失败：已签名产物没有有效版本信息，禁止发布：$out" >&2
        return 1
      fi
      echo "  警告: 已签名产物无法在本机执行 --version：$out" >&2
    fi
  else
    echo "  警告: 找不到已签名 CLI 产物 ${asset}（已找 ${SEARCH_DIRS[*]}）" >&2
  fi

  # 显式指定的可运行二进制只能作为替代证据，不能替代已签名产物的硬门禁。
  if [[ -n "$bin_path" && -f "$bin_path" ]]; then
    if out="$(python3 -I "$SIGN_PY" cli-version --bin "$bin_path" 2>&1)"; then
      [[ "$out" == "$manifest_version" ]] || {
        echo "  - CLI 版本门禁失败：$base version=${manifest_version}，但 $bin_env --version=$out" >&2
        return 1
      }
      echo "  警告: 用 $bin_env --version=$out 代替无法执行的已签名产物；请人工确认二者同源" >&2
      return 0
    fi
  fi
  if (( REQUIRE_CLI_BINARY == 1 )); then
    echo "  - CLI 版本门禁失败：--require-cli-binary 要求能执行 --version，本机没有可运行的 CLI 二进制" >&2
    return 1
  fi
  if [[ -z "$declared" ]]; then
    echo "  - CLI 版本门禁失败：无法执行 --version 且缺少版本声明（SHEPAW_CLI_VERSION_FILE / SHEPAW_CLI_VERSION_$upper / --cli-version），不能静默通过" >&2
    return 1
  fi
  echo "  警告: 以显式版本声明 $declared 代替二进制 --version（清单 version=${manifest_version}）" >&2
  return 0
}

is_ios_store_manifest() {
  local file="$1" platform=""
  platform="$(python3 -I "$SIGN_PY" field --file "$file" --key platform 2>/dev/null || true)"
  [[ "$platform" == "ios" ]]
}

url_check() {
  if ! python3 -I "$SIGN_PY" check-url --url "$1" >/dev/null; then
    echo "  - 线上校验失败：URL/重定向目标不在 https + host 白名单内: $1" >&2
    return 1
  fi
  return 0
}

# L1：不盲跟随。--max-redirs 0 自己逐跳解析 Location，每跳重跑白名单，
# 并用 -w '%{url_effective}' 再核对最终 URL；GET 重新独立走一遍跳转链。
online_check() (
  local file="$1" url="" current="" code="" redirect="" effective="" meta="" head_code="" get_code=""
  local tmpdir="" hop=0 max_hops=5
  if ! url="$(python3 -I "$SIGN_PY" field --file "$file" --key downloadUrl)"; then
    echo "  - 线上校验失败：无法从 $file 读取 downloadUrl" >&2
    return 1
  fi
  tmpdir="$(mktemp -d /tmp/shepaw-verify-online.XXXXXX)" || return 1
  trap 'rm -rf -- "$tmpdir"' EXIT

  current="$url"
  for ((hop = 0; hop <= max_hops; hop++)); do
    url_check "$current" || return 1
    meta="$(curl -sS -I --proto '=https' --proto-redir '=https' --max-redirs 0 \
      -o /dev/null -w '%{http_code}|%{redirect_url}|%{url_effective}' \
      --max-time 30 "$current" 2>"$tmpdir/head.err" || true)"
    IFS='|' read -r code redirect effective <<< "$meta"
    if [[ "$code" == 3* && -n "$redirect" ]]; then
      current="$redirect"
      continue
    fi
    if [[ "$code" != 2* ]]; then
      echo "  - 线上校验失败：HEAD $current 返回 ${code}（$(tr '\n' ' ' < "$tmpdir/head.err")）" >&2
      return 1
    fi
    url_check "$effective" || return 1
    head_code="$code"
    break
  done
  if [[ -z "$head_code" ]]; then
    echo "  - 线上校验失败：HEAD 重定向超过 $max_hops 跳" >&2
    return 1
  fi

  current="$url"
  for ((hop = 0; hop <= max_hops; hop++)); do
    url_check "$current" || return 1
    meta="$(curl -sS --proto '=https' --proto-redir '=https' --max-redirs 0 \
      -o "$tmpdir/download.bin" -w '%{http_code}|%{redirect_url}|%{url_effective}' \
      --max-time 600 "$current" 2>"$tmpdir/get.err" || true)"
    IFS='|' read -r code redirect effective <<< "$meta"
    if [[ "$code" == 3* && -n "$redirect" ]]; then
      current="$redirect"
      continue
    fi
    if [[ "$code" != 2* ]]; then
      echo "  - 线上校验失败：GET $current 返回 ${code}（$(tr '\n' ' ' < "$tmpdir/get.err")）" >&2
      return 1
    fi
    url_check "$effective" || return 1
    get_code="$code"
    break
  done
  if [[ -z "$get_code" ]]; then
    echo "  - 线上校验失败：GET 重定向超过 $max_hops 跳" >&2
    return 1
  fi
  if ! python3 -I "$SIGN_PY" verify-artifact \
      --file "$file" --artifact "$tmpdir/download.bin" --pubkey-hex "$PUBKEY_HEX"; then
    echo "  - 线上校验失败：$url 下载物与清单的 size/sha256/packageSignature 不一致" >&2
    return 1
  fi
  echo "  online OK (HEAD $head_code / GET $get_code, 逐跳白名单 + url_effective 校验) $url"
  return 0
)

FAILED=0
for file in "${FILES[@]}"; do
  echo "[$(basename "$file")]"
  if ! verify_one "$file"; then
    FAILED=$((FAILED + 1))
    continue
  fi
  if ! cli_version_gate "$file"; then
    FAILED=$((FAILED + 1))
    continue
  fi
  if [[ "$ONLINE" -eq 1 ]]; then
    if is_ios_store_manifest "$file"; then
      echo "  iOS store 清单：跳过下载物/线上冒烟（无本地产物，商店 URL 已过白名单）"
    elif ! online_check "$file"; then
      FAILED=$((FAILED + 1))
    fi
  fi
  echo
done

if (( FAILED > 0 )); then
  echo "校验失败：$FAILED/${#FILES[@]} 份清单未通过，禁止发布" >&2
  exit 1
fi
echo "校验通过：${#FILES[@]} 份清单全部有效"

#!/usr/bin/env bash
# 上传 release 产物 + v2 清单。上传前强制跑 verify_release.sh，失败绝不上传。
# 上传命令可插拔：SHEPAW_RELEASE_UPLOAD_CMD（bash 片段，$1=tag，$2..=文件，
# 还可用环境变量 SHEPAW_RELEASE_TAG / SHEPAW_RELEASE_FILES）。
# 默认：gh release upload <tag> <files...> --clobber
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIGN_PY="$ROOT/tool/manifest_sign.py"
VERIFY="$ROOT/tool/verify_release.sh"
DIST="$ROOT/dist"
OUT=""
TAG="${SHEPAW_RELEASE_TAG:-}"
ONLINE=0
DRY_RUN=0
PATTERN="*.json"
PLATFORMS="${SHEPAW_RELEASE_PLATFORMS:-android,macos}"
MIN_SEQ="${SHEPAW_RELEASE_MIN_SEQ:-${RELEASE_MIN_SEQ:-0}}"
CLI_VERSION_FILE="${SHEPAW_CLI_VERSION_FILE:-}"
CLI_VERSION_EXPECT="${SHEPAW_CLI_VERSION:-}"
REQUIRE_CLI_BINARY=0
NO_EXPECT_CLI=0
NO_EXPECT_MATRIX=0
EXPECT_MANIFESTS=""
declare -a ARTIFACT_DIRS=()
declare -a EXPECTED=()
CLI_TARGETS=(macos-aarch64 macos-x86_64 windows-x86_64 linux-x86_64)

usage() {
  cat <<'EOF'
用法:
  tool/publish_release.sh --tag <tag> [选项]

选项:
  --tag TAG              Release tag（如 1.0.23 / v1.0.23）；也可用 SHEPAW_RELEASE_TAG
  --dist DIR             产物目录（默认 dist/）
  --out DIR              清单目录（默认 <dist>/update）
  --artifact-dir DIR     附加产物查找目录，可重复
  --pattern GLOB         清单文件名匹配（默认 *.json）
  --platforms LIST       App 平台矩阵（默认 android,macos）
  --no-expect-cli        本次只发 App，不要求四份 CLI 清单
  --expect-manifests L   显式期望清单文件名列表（逗号分隔）
  --no-expect-matrix     跳过期望清单矩阵
  --min-seq N            上次发布 seq；转发给 verify_release.sh
  --cli-version V        期望 CLI 版本（转发给 verify_release.sh）
  --cli-version-file F   CLI 版本声明文件（转发给 verify_release.sh）
  --require-cli-binary   禁止仅凭版本声明通过 CLI 版本门禁
  --online              上传前额外做线上 GET 冒烟（要求 URL 已可达，慎用）
  --dry-run              只做校验并打印上传命令，不真正上传
  -h, --help             显示帮助

说明: App 清单 version 必须等于 tag/pubspec 版本；CLI 清单 version 是 CLI 自身
      --version（通常不同），由 verify_release.sh 的 CLI 版本门禁校验，不与 tag 比较。
      iOS store 清单没有本地下载物，只上传 JSON（fileSize/checksum 为签名占位值）。

上传命令覆盖:
  SHEPAW_RELEASE_UPLOAD_CMD='my-uploader "$1" "${@:2}"'
  $1 是 tag，$2.. 是文件；也可用 $SHEPAW_RELEASE_TAG 和
  换行分隔的 $SHEPAW_RELEASE_FILES。默认使用 gh release upload --clobber。
EOF
}

fail() { echo "错误: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tag) [[ $# -ge 2 ]] || fail "--tag 缺少值"; TAG="$2"; shift 2 ;;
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
    --online) ONLINE=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) fail "未知参数: $1（用 --help 查看用法）" ;;
  esac
done

[[ -f "$VERIFY" ]] || fail "找不到 $VERIFY"
[[ -f "$SIGN_PY" ]] || fail "找不到 $SIGN_PY"
[[ -n "$TAG" ]] || fail "必须提供 --tag 或 SHEPAW_RELEASE_TAG（例如 1.0.23）"
TAG_VERSION="${TAG#v}"
TAG_VERSION="${TAG_VERSION%%+*}"
[[ "$TAG_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+ ]] || fail "tag 版本格式非法: $TAG"
[[ "$MIN_SEQ" =~ ^[0-9]+$ ]] || fail "--min-seq 必须是非负整数: $MIN_SEQ"
[[ -d "$DIST" ]] || fail "产物目录不存在: $DIST"
DIST="$(cd "$DIST" && pwd)"
if [[ -z "$OUT" ]]; then OUT="$DIST/update"; fi
[[ -d "$OUT" ]] || fail "清单目录不存在: $OUT"
OUT="$(cd "$OUT" && pwd)"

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

contains_expected() {
  local needle="$1" item
  for item in ${EXPECTED[@]+"${EXPECTED[@]}"}; do
    [[ "$item" == "$needle" ]] && return 0
  done
  return 1
}

# M2：发布前自己再核一遍完整矩阵（App --platforms + CLI 四目标）。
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
    [[ -f "$OUT/$name" ]] || fail "缺少必须清单 $OUT/${name}（期望矩阵：${EXPECTED[*]}），拒绝只上传部分平台"
  done
fi

shopt -s nullglob
FILES=("$OUT"/$PATTERN)
shopt -u nullglob
(( ${#FILES[@]} > 0 )) || fail "$OUT 中没有匹配 $PATTERN 的清单，拒绝上传未签名产物"
if (( ${#EXPECTED[@]} > 0 )); then
  for file in "${FILES[@]}"; do
    contains_expected "$(basename "$file")" \
      || fail "$OUT 存在非本次期望/遗留的清单 $(basename "$file")（期望矩阵：${EXPECTED[*]}）"
  done
fi

declare -a VERIFY_ARGS=(--dist "$DIST" --out "$OUT" --pattern "$PATTERN" \
  --platforms "$PLATFORMS" --min-seq "$MIN_SEQ")
if (( NO_EXPECT_CLI == 1 )); then VERIFY_ARGS+=(--no-expect-cli); fi
if (( NO_EXPECT_MATRIX == 1 )); then VERIFY_ARGS+=(--no-expect-matrix); fi
if [[ -n "$EXPECT_MANIFESTS" ]]; then VERIFY_ARGS+=(--expect-manifests "$EXPECT_MANIFESTS"); fi
if [[ -n "$CLI_VERSION_FILE" ]]; then VERIFY_ARGS+=(--cli-version-file "$CLI_VERSION_FILE"); fi
if [[ -n "$CLI_VERSION_EXPECT" ]]; then VERIFY_ARGS+=(--cli-version "$CLI_VERSION_EXPECT"); fi
if (( REQUIRE_CLI_BINARY == 1 )); then VERIFY_ARGS+=(--require-cli-binary); fi
for d in ${ARTIFACT_DIRS[@]+"${ARTIFACT_DIRS[@]}"}; do
  [[ -d "$d" ]] || fail "--artifact-dir 不存在: $d"
  VERIFY_ARGS+=(--artifact-dir "$d")
done
if [[ "$ONLINE" -eq 1 ]]; then VERIFY_ARGS+=(--online); fi

echo "== 发布前校验 =="
if ! bash "$VERIFY" "${VERIFY_ARGS[@]}"; then
  fail "发布中止：verify_release.sh 未通过。清单/产物/签名有错，不允许上传任何文件"
fi
echo

# 汇总待上传文件：清单 JSON + 每份清单 downloadUrl 指向的本地产物，去重。
declare -a UPLOAD_FILES=()
contains_file() {
  local needle="$1" item
  for item in ${UPLOAD_FILES[@]+"${UPLOAD_FILES[@]}"}; do
    [[ "$item" == "$needle" ]] && return 0
  done
  return 1
}

for manifest in "${FILES[@]}"; do
  base="$(basename "$manifest")"
  if [[ "$base" != latest-cli-*.json ]]; then
    version="$(python3 -I "$SIGN_PY" field --file "$manifest" --key version)" \
      || fail "无法读取 $manifest 的 version"
    [[ "$version" == "$TAG_VERSION" ]] \
      || fail "tag/$OUT 版本不一致：tag=${TAG_VERSION}，$(basename "$manifest") version=$version"
  fi
  platform="$(python3 -I "$SIGN_PY" field --file "$manifest" --key platform)" \
    || fail "无法读取 $manifest 的 platform"
  if [[ "$platform" == "ios" ]]; then
    # iOS store 清单没有本地下载物：只上传 JSON，商店 URL 已由 verify 校验。
    if ! contains_file "$manifest"; then UPLOAD_FILES+=("$manifest"); fi
    continue
  fi
  name="$(python3 -I "$SIGN_PY" asset-name --file "$manifest")"
  asset=""
  for d in "$DIST" ${ARTIFACT_DIRS[@]+"${ARTIFACT_DIRS[@]}"}; do
    if [[ -f "$d/$name" ]]; then asset="$d/$name"; break; fi
  done
  [[ -n "$asset" ]] || fail "找不到清单 $manifest 对应的本地产物 ${name}（已找 $DIST 及附加目录）"
  if ! contains_file "$asset"; then UPLOAD_FILES+=("$asset"); fi
  if ! contains_file "$manifest"; then UPLOAD_FILES+=("$manifest"); fi
done

if (( ${#UPLOAD_FILES[@]} == 0 )); then
  fail "没有可上传的文件"
fi

SHEPAW_RELEASE_FILES="$(printf '%s\n' "${UPLOAD_FILES[@]}")"
export SHEPAW_RELEASE_TAG="$TAG" SHEPAW_RELEASE_FILES

echo "== 待上传 ${#UPLOAD_FILES[@]} 个文件（tag=${TAG}）=="
printf '  %s\n' "${UPLOAD_FILES[@]}"
echo

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "dry-run：校验已通过，未执行上传"
  exit 0
fi

if [[ -n "${SHEPAW_RELEASE_UPLOAD_CMD:-}" ]]; then
  echo "使用 SHEPAW_RELEASE_UPLOAD_CMD 上传"
  if ! bash -c "$SHEPAW_RELEASE_UPLOAD_CMD" shepaw-release-upload "$TAG" "${UPLOAD_FILES[@]}"; then
    fail "上传失败：SHEPAW_RELEASE_UPLOAD_CMD 返回非 0（检查 tag、凭据、目标路径与文件权限）"
  fi
else
  command -v gh >/dev/null 2>&1 \
    || fail "上传失败：PATH 中找不到 gh；安装 GitHub CLI 或设置 SHEPAW_RELEASE_UPLOAD_CMD"
  if ! gh release upload "$TAG" "${UPLOAD_FILES[@]}" --clobber; then
    fail "上传失败：gh release upload $TAG 返回非 0（检查 GH_TOKEN、Release 是否存在、资产名冲突）"
  fi
fi

echo
echo "上传完成。务必做线上冒烟：tool/verify_release.sh --dist $DIST --out $OUT --platforms $PLATFORMS --min-seq $MIN_SEQ --online"

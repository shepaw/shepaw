#!/usr/bin/env bash
# 首次导入 / 轮换 Ed25519 更新签名密钥。
# 私钥写到 data/update_signing_key.pem（data/** 已 gitignore，绝不入库）。
#
# 两种模式严格区分（L2）：
#   --import <既有私钥>   首次配置：导入与内置公钥一致的在服私钥，不生成新密钥
#   --force --confirm-rotation
#                         轮换：生成全新密钥，必须同步四处常量并重签全部在服清单
# 没有显式模式时直接报错；绝不在「首次配置」时随机生成一把必然验签失败的密钥。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIGN_PY="$ROOT/tool/manifest_sign.py"
PUBKEY_FILE="$ROOT/tool/update_public_key.hex"
KEY="$ROOT/data/update_signing_key.pem"
IMPORT=""
FORCE=0
CONFIRM_ROTATION=0
CHECK_ONLY=0

usage() {
  cat <<'EOF'
用法:
  tool/setup_update_signing.sh --import <既有私钥> [--key PATH]
  tool/setup_update_signing.sh --force --confirm-rotation [--key PATH]
  tool/setup_update_signing.sh --check [--key PATH]

  --import PATH       首次配置：导入已有 Ed25519 私钥（默认目标 data/update_signing_key.pem）
                      导入前先校验与 tool/update_public_key.hex 一致，不一致直接拒绝
  --force             轮换：生成全新密钥（会立即使全部在服清单验签失败）
  --confirm-rotation  与 --force 配套，确认已了解四处常量同步 + 全量重签
                      也可用环境变量 SHEPAW_CONFIRM_KEY_ROTATION=1
  --check             只验证目标私钥与内置公钥一致，不写任何文件
  --key PATH          目标私钥路径（默认 data/update_signing_key.pem，权限 600）

轮换必须同步四处常量并重签全部在服清单：
  1. tool/update_public_key.hex
  2. Dart lib/services/update_signature.dart 内置公钥
  3. 主机 shepaw-cli 仓库 crates/cli/src/update.rs 内置公钥
  4. CI secret UPDATE_SIGNING_KEY
EOF
}

fail() { echo "错误: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --key) [[ $# -ge 2 ]] || fail "--key 缺少值"; KEY="$2"; shift 2 ;;
    --import) [[ $# -ge 2 ]] || fail "--import 缺少值"; IMPORT="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
    --confirm-rotation) CONFIRM_ROTATION=1; shift ;;
    --check) CHECK_ONLY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) fail "未知参数: $1（用 --help 查看用法）" ;;
  esac
done

[[ -f "$SIGN_PY" ]] || fail "找不到 $SIGN_PY"
[[ -f "$PUBKEY_FILE" ]] || fail "找不到内置公钥 $PUBKEY_FILE"
command -v python3 >/dev/null 2>&1 || fail "找不到 python3（manifest_sign.py 需要）"
command -v openssl >/dev/null 2>&1 \
  || fail "找不到 openssl：签名/验签需要支持 ED25519 + 'pkeyutl -rawin' 的 OpenSSL 3.x"

OPENSSL_VERSION="$(openssl version 2>&1 || true)"

# L2：能力探针。macOS 自带 LibreSSL 3.3.6 不支持 pkeyutl -rawin；
# 若等签清单时才失败，报错会非常含糊，这里给出明确指引。
probe_openssl() {
  local tmpdir=""
  tmpdir="$(mktemp -d /tmp/shepaw-openssl-probe.XXXXXX)" || return 1
  trap 'rm -rf -- "$tmpdir"' RETURN
  if ! openssl genpkey -algorithm ED25519 -out "$tmpdir/key.pem" >/dev/null 2>"$tmpdir/err"; then
    echo "原因: openssl genpkey -algorithm ED25519 失败：$(tr '\n' ' ' < "$tmpdir/err")" >&2
    return 1
  fi
  if ! openssl pkey -in "$tmpdir/key.pem" -pubout -out "$tmpdir/pub.pem" >/dev/null 2>"$tmpdir/err"; then
    echo "原因: openssl pkey -pubout 失败：$(tr '\n' ' ' < "$tmpdir/err")" >&2
    return 1
  fi
  printf 'shepaw-rawin-probe' > "$tmpdir/msg"
  if ! openssl pkeyutl -sign -rawin -inkey "$tmpdir/key.pem" \
      -in "$tmpdir/msg" -out "$tmpdir/sig" >/dev/null 2>"$tmpdir/err"; then
    echo "原因: openssl pkeyutl -sign -rawin 失败：$(tr '\n' ' ' < "$tmpdir/err")" >&2
    return 1
  fi
  if ! openssl pkeyutl -verify -rawin -pubin -inkey "$tmpdir/pub.pem" \
      -sigfile "$tmpdir/sig" -in "$tmpdir/msg" >/dev/null 2>"$tmpdir/err"; then
    echo "原因: openssl pkeyutl -verify -rawin -pubin 失败：$(tr '\n' ' ' < "$tmpdir/err")" >&2
    return 1
  fi
  rm -rf -- "$tmpdir"
  trap - RETURN
  return 0
}

if ! probe_openssl; then
  fail "当前 openssl「${OPENSSL_VERSION}」不支持 ED25519 + 'pkeyutl -rawin'；manifest_sign.py 无法签发/验证清单。请安装 OpenSSL 3.x 并把它放到 PATH 最前（macOS: brew install openssl@3，export PATH=\"\$(brew --prefix)/opt/openssl@3/bin:\$PATH\"），不要把系统 LibreSSL 当作 OpenSSL 3"
fi
echo "openssl 能力检查通过：${OPENSSL_VERSION}（ED25519 + pkeyutl -rawin 可签名/验签）"

CURRENT_PUBKEY="$(tr -d '[:space:]' < "$PUBKEY_FILE" 2>/dev/null || echo '<缺失>')"
echo "内置公钥: $CURRENT_PUBKEY"

if [[ "$CHECK_ONLY" -eq 1 ]]; then
  [[ -f "$KEY" ]] || fail "私钥不存在: ${KEY}（首次配置请用 --import <既有私钥>）"
  python3 -I "$SIGN_PY" check-key --key "$KEY" || fail "私钥与内置公钥不一致: $KEY"
  exit 0
fi

MODE=""
if [[ -f "$KEY" ]]; then
  if [[ -n "$IMPORT" ]]; then
    fail "目标私钥已存在: ${KEY}；--import 只用于首次配置。先 --check 核对现有私钥；确需换钥用 --force --confirm-rotation"
  fi
  if [[ "$FORCE" -eq 0 ]]; then
    fail "私钥已存在: ${KEY}。首次配置随机生成新密钥会与内置公钥不符、check-key 立刻失败；请改用 --import <既有私钥> 或 --check。确属轮换用 --force --confirm-rotation"
  fi
  MODE=rotate
else
  if [[ -n "$IMPORT" && "$FORCE" -eq 1 ]]; then
    fail "--import（首次导入）与 --force（轮换）互斥"
  fi
  if [[ -n "$IMPORT" ]]; then
    MODE=import
  elif [[ "$FORCE" -eq 1 ]]; then
    MODE=rotate
  else
    fail "首次配置必须显式选择模式：--import <既有私钥>（导入与内置公钥一致的在服私钥），或 --force --confirm-rotation（生成新密钥=轮换）。默认不会随机生成密钥"
  fi
fi

if [[ "$MODE" == "rotate" ]]; then
  if [[ "$CONFIRM_ROTATION" -eq 0 && "${SHEPAW_CONFIRM_KEY_ROTATION:-}" != "1" ]]; then
    fail "轮换需 --confirm-rotation（或 SHEPAW_CONFIRM_KEY_ROTATION=1）：新密钥会让所有在服清单/CLI 包立即验签失败"
  fi
  echo
  echo "== 轮换前必读：四处常量必须同步，并重签全部在服清单 ==" >&2
  echo "  1. tool/update_public_key.hex" >&2
  echo "  2. Dart lib/services/update_signature.dart 内置公钥" >&2
  echo "  3. 主机 shepaw-cli 仓库 crates/cli/src/update.rs 内置公钥" >&2
  echo "  4. CI secret UPDATE_SIGNING_KEY" >&2
  echo "  旧客户端只认旧公钥：未完成 1–3 前不要发布新清单；4 未完成 CI 会用错私钥。" >&2
  echo >&2
fi

mkdir -p "$(dirname "$KEY")"
umask 077

if [[ "$MODE" == "import" ]]; then
  [[ -f "$IMPORT" ]] || fail "找不到待导入私钥: $IMPORT"
  # 先校验源密钥再落盘：与内置公钥不符时绝不覆盖目标文件。
  python3 -I "$SIGN_PY" check-key --key "$IMPORT" \
    || fail "待导入私钥与内置公钥不一致（${IMPORT}）。若确需换钥，这是轮换：必须同步四处常量并重签全部在服清单，不能按「首次导入」处理"
  tmp="$KEY.import.$$"
  cp "$IMPORT" "$tmp"
  chmod 600 "$tmp"
  mv -f "$tmp" "$KEY"
  python3 -I "$SIGN_PY" check-key --key "$KEY" || fail "导入后自检失败: $KEY"
  echo "已导入既有 Ed25519 私钥: ${KEY}（权限 600，公钥与内置常量一致，无需轮换）"
  echo "CI 侧请把同一份 PEM 配成 secret UPDATE_SIGNING_KEY；不需要改动任何内置公钥。"
  exit 0
fi

# MODE=rotate
tmp="$KEY.rotate.$$"
if ! openssl genpkey -algorithm ED25519 -out "$tmp" >/dev/null 2>&1; then
  rm -f -- "$tmp"
  fail "openssl genpkey -algorithm ED25519 失败（${OPENSSL_VERSION}）"
fi
chmod 600 "$tmp"
mv -f "$tmp" "$KEY"
NEW_PUBKEY="$(python3 -I "$SIGN_PY" pubkey --key "$KEY")"

echo "已生成全新 Ed25519 私钥: ${KEY}（权限 600）"
echo "新公钥（32 字节 hex）: $NEW_PUBKEY"
echo "当前 tool/update_public_key.hex: $CURRENT_PUBKEY"
echo
echo "这是轮换，必须立即完成以下五项，否则客户端/CI 会拒绝全部新清单："
echo "  1. 把 tool/update_public_key.hex 改成上面这行 hex"
echo "  2. App Dart lib/services/update_signature.dart 里的内置公钥常量"
echo "  3. 主机 CLI（shepaw-cli 仓库）crates/cli/src/update.rs 里的内置公钥常量"
echo "  4. CI secret UPDATE_SIGNING_KEY，同步为新私钥 PEM"
echo "  5. 用新私钥重签全部仍在服务的 App/CLI 清单与 CLI 包（所有 channel / 平台）"
echo
echo "重签与门禁（--seq 必须大于上次发布，App/CLI 用同一个 seq）："
echo "  tool/write_update_manifest.sh --seq <N> --platforms android,macos ..."
echo "  tool/write_cli_manifests.sh --seq <N> ..."
echo "  tool/verify_release.sh --dist dist --min-seq <上次seq>"
echo "  tool/publish_release.sh --tag <tag> --dist dist --min-seq <上次seq>"
echo "  tool/verify_release.sh --dist dist --online --min-seq <上次seq>"

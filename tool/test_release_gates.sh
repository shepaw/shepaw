#!/usr/bin/env bash
# 发布门禁验收：在 /tmp 造全套假产物，跑通正常发布链路 + 反向用例。
# 不联网（--online 用本地 fake curl），不改仓库 tracked 文件，不碰 data/ 里的真私钥内容。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIGN_PY="$ROOT/tool/manifest_sign.py"
KEY="$ROOT/data/update_signing_key.pem"
TMP="$(mktemp -d /tmp/shepaw-release-gates.XXXXXX)"
trap 'rm -rf -- "$TMP"' EXIT
DIST="$TMP/dist"
LOG="$TMP/last.log"
APP_VERSION="1.0.23"
CLI_VERSION="0.1.2"
SEQ=24
MIN_SEQ=23

echo "ROOT=$ROOT"
echo "TMP=$TMP"
echo

expect_ok() {
  local label="$1"
  shift
  if "$@" >"$LOG" 2>&1; then
    echo "PASS [ok]   $label"
    tail -n 2 "$LOG" | sed 's/^/           /'
  else
    echo "FAIL [ok]   $label (期望 0，实际非 0)"
    cat "$LOG"
    exit 1
  fi
}

expect_fail() {
  local label="$1" first="" rc=0
  shift
  if "$@" >"$LOG" 2>&1; then
    echo "FAIL [fail] $label (期望非 0，实际 0)"
    cat "$LOG"
    exit 1
  else
    rc=$?
    first="$(grep -m1 -E '错误|失败|Error|::error' "$LOG" || true)"
    if [[ -z "$first" ]]; then first="$(grep -m1 -E '.' "$LOG" || true)"; fi
    echo "PASS [fail] $label"
    echo "           rc=$rc | ${first:-<无错误信息>}"
  fi
}

# --------------------------------------------------------------------------- #
# 夹具
# --------------------------------------------------------------------------- #
mkdir -p "$DIST/update" "$TMP/cli" "$TMP/fakebin" "$TMP/dist_wrong" "$TMP/dist_nov" "$TMP/dist_empty/update" \
  "$TMP/dist_ci" "$TMP/dist_nofallback/cli" "$TMP/dist_versioned/cli" \
  "$TMP/dist_ios" "$TMP/dist_ios_bad" "$TMP/dist_ios_nourl"
printf 'fake android apk\n' > "$DIST/shepaw-$APP_VERSION-android-release.apk"
printf 'fake macos tar.gz\n' > "$DIST/shepaw-$APP_VERSION-macos-release.tar.gz"
printf 'version=%s\n' "$CLI_VERSION" > "$TMP/cli-version.txt"

for target in macos-aarch64 macos-x86_64 windows-x86_64 linux-x86_64; do
  bin="$TMP/cli/fake-cli-$target"
  cat > "$bin" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "--version" ]]; then
  echo "shepaw $CLI_VERSION"
  exit 0
fi
echo "fake cli binary"
EOF
  chmod +x "$bin"
  versioned="$TMP/dist_versioned/cli/shepaw-cli-$CLI_VERSION-$target"
  if [[ "$target" == windows-x86_64 ]]; then versioned="$versioned.exe"; fi
  cp -p "$bin" "$versioned"
done
# 故意放一个不带版本名的旧式候选：生成器必须忽略它。
cp -p "$TMP/cli/fake-cli-macos-aarch64" \
  "$TMP/dist_nofallback/cli/shepaw-cli-macos-aarch64"
cat > "$TMP/cli/no-version" <<'EOF'
#!/usr/bin/env bash
echo "this binary has no version"
EOF
chmod +x "$TMP/cli/no-version"

# --online 用本地 fake curl 模拟 GitHub Release 的 302 / 200，绝不出网。
cat > "$TMP/fakebin/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
mode=get
out=/dev/null
url=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -I) mode=head; shift ;;
    -o) out="$2"; shift 2 ;;
    -w|--max-time|--max-redirs|--proto|--proto-redir) shift 2 ;;
    -sS|-s|-S) shift ;;
    *) url="$1"; shift ;;
  esac
done
if [[ "${FAKE_CURL_MODE:-}" == "evil" && "$mode" == "head" ]]; then
  printf '302|https://evil.example.com/steal|%s\n' "$url"
  exit 0
fi
if [[ "$mode" == "get" ]]; then
  name="${url##*/}"
  cp "$FAKE_CURL_DIST/$name" "$out"
fi
printf '200||%s\n' "$url"
EOF
chmod +x "$TMP/fakebin/curl"

CLI_ENV=(
  "SHEPAW_CLI_BIN_MACOS_AARCH64=$TMP/cli/fake-cli-macos-aarch64"
  "SHEPAW_CLI_BIN_MACOS_X86_64=$TMP/cli/fake-cli-macos-x86_64"
  "SHEPAW_CLI_BIN_WINDOWS_X86_64=$TMP/cli/fake-cli-windows-x86_64"
  "SHEPAW_CLI_BIN_LINUX_X86_64=$TMP/cli/fake-cli-linux-x86_64"
)

echo "== 语法 / YAML =="
expect_ok "bash -n tool/*.sh" bash -c "cd '$ROOT' && bash -n tool/*.sh"
expect_ok "python3 -I -m py_compile tool/manifest_sign.py" bash -c "cd '$ROOT' && python3 -I -m py_compile tool/manifest_sign.py"
expect_ok "release.yml YAML 可解析" ruby -e "require 'yaml'; YAML.load_file('$ROOT/.github/workflows/release.yml')"
echo

echo "== 正常发布链路（手册 §5）=="
expect_ok "生成 App 清单" bash "$ROOT/tool/write_update_manifest.sh" \
  --dist "$DIST" --seq "$SEQ" --platforms android,macos \
  --min-supported-version 1.0.18 --min-cli-version "$CLI_VERSION" \
  --notes "fake release"
expect_ok "生成 CLI 清单（4 目标，二进制 --version + 版本文件）" \
  env "${CLI_ENV[@]}" bash "$ROOT/tool/write_cli_manifests.sh" \
  --dist "$DIST" --seq "$SEQ" --cli-version-file "$TMP/cli-version.txt" \
  --notes "fake CLI"
expect_ok "离线全量门禁 --min-seq $MIN_SEQ" bash "$ROOT/tool/verify_release.sh" \
  --dist "$DIST" --min-seq "$MIN_SEQ" --cli-version-file "$TMP/cli-version.txt"
expect_ok "publish_release.sh --dry-run" bash "$ROOT/tool/publish_release.sh" \
  --tag "$APP_VERSION" --dist "$DIST" --min-seq "$MIN_SEQ" \
  --cli-version-file "$TMP/cli-version.txt" --dry-run
expect_ok "上传后 --online 冒烟（本地 fake curl）" \
  env PATH="$TMP/fakebin:$PATH" FAKE_CURL_DIST="$DIST" \
  bash "$ROOT/tool/verify_release.sh" --dist "$DIST" --min-seq "$MIN_SEQ" \
  --cli-version-file "$TMP/cli-version.txt" --online
expect_ok "R3#7 版本文件 + 带版本号资产名（无 SHEPAW_CLI_BIN_*）" \
  env SHEPAW_CLI_ARTIFACTS_DIR="$TMP/dist_versioned/cli" \
  SHEPAW_CLI_VERSION_FILE="$TMP/cli-version.txt" \
  bash "$ROOT/tool/write_cli_manifests.sh" --dist "$TMP/dist_versioned" \
  --seq "$SEQ" --notes "versioned assets"
echo

echo "== H2：App 生成器不得删 CLI 清单 =="
expect_ok "同 seq 重跑 App 生成器" bash "$ROOT/tool/write_update_manifest.sh" \
  --dist "$DIST" --seq "$SEQ" --platforms android,macos \
  --min-supported-version 1.0.18 --min-cli-version "$CLI_VERSION" \
  --notes "fake release (rerun)"
cli_count="$(find "$DIST/update" -name 'latest-cli-*.json' | wc -l | tr -d '[:space:]')"
if [[ "$cli_count" == "4" ]]; then
  echo "PASS [ok]   重跑后仍有 4 份 CLI 清单"
else
  echo "FAIL [ok]   重跑后只剩 $cli_count 份 CLI 清单"
  exit 1
fi
expect_ok "重跑后全量门禁仍绿" bash "$ROOT/tool/verify_release.sh" \
  --dist "$DIST" --min-seq "$MIN_SEQ" --cli-version-file "$TMP/cli-version.txt"
echo

echo "== iOS store 清单（capability=store，无本地产物）=="
expect_ok "生成 iOS store 清单" bash "$ROOT/tool/write_update_manifest.sh" \
  --dist "$TMP/dist_ios" --seq "$SEQ" --platforms ios \
  --store-url "https://apps.apple.com/app/id123456789" --notes "iOS store"
expect_ok "iOS store 离线门禁（跳过本地产物）" bash "$ROOT/tool/verify_release.sh" \
  --dist "$TMP/dist_ios" --platforms ios --no-expect-cli --min-seq "$MIN_SEQ"
expect_ok "iOS store publish --dry-run（只上传 JSON）" bash "$ROOT/tool/publish_release.sh" \
  --tag "$APP_VERSION" --dist "$TMP/dist_ios" --platforms ios --no-expect-cli \
  --min-seq "$MIN_SEQ" --dry-run
expect_ok "iOS store --online 跳过下载物比对" \
  env PATH="$TMP/fakebin:$PATH" FAKE_CURL_DIST="$TMP/dist_ios" \
  bash "$ROOT/tool/verify_release.sh" --dist "$TMP/dist_ios" \
  --platforms ios --no-expect-cli --min-seq "$MIN_SEQ" --online
expect_ok "itms-apps 商店地址格式合法" \
  python3 -I "$SIGN_PY" check-store-url --url "itms-apps://apps.apple.com/app/id123"
expect_fail "iOS 声明缺 --store-url 被拒" bash "$ROOT/tool/write_update_manifest.sh" \
  --dist "$TMP/dist_ios_nourl" --seq "$SEQ" --platforms ios --notes "no store"
expect_fail "iOS 非白名单商店地址被拒" bash "$ROOT/tool/write_update_manifest.sh" \
  --dist "$TMP/dist_ios_bad" --seq "$SEQ" --platforms ios \
  --store-url "https://evil.example.com/app" --notes "bad store"
expect_fail "iOS 商店地址带非 443 端口被拒" bash "$ROOT/tool/write_update_manifest.sh" \
  --dist "$TMP/dist_ios_bad" --seq "$SEQ" --platforms ios \
  --store-url "https://apps.apple.com:8443/app/id1" --notes "bad port"
echo

echo "== 反向用例 =="
expect_fail "H1 --version 9.9.9 与二进制 0.1.2 不一致（生成器硬门槛）" \
  env "${CLI_ENV[@]}" bash "$ROOT/tool/write_cli_manifests.sh" \
  --dist "$TMP/dist_wrong" --seq "$SEQ" --version 9.9.9
expect_fail "H1 CI 环境禁用 --version 覆盖" \
  env CI=1 "${CLI_ENV[@]}" bash "$ROOT/tool/write_cli_manifests.sh" \
  --dist "$TMP/dist_ci" --seq "$SEQ" --version 9.9.9
expect_fail "H1 无版本信息的二进制禁止签名" \
  env SHEPAW_CLI_BIN_MACOS_AARCH64="$TMP/cli/no-version" \
  bash "$ROOT/tool/write_cli_manifests.sh" --dist "$TMP/dist_nov" --seq "$SEQ"
expect_fail "H1 不带版本名的回退候选不再被接受" \
  env SHEPAW_CLI_VERSION_FILE="$TMP/cli-version.txt" \
  bash "$ROOT/tool/write_cli_manifests.sh" --dist "$TMP/dist_nofallback" --seq "$SEQ"

cp -R "$DIST" "$TMP/dist_ver"
python3 -I - "$DIST/update/latest-cli-macos-aarch64.json" "$TMP/ver.json" <<'PY'
import json, sys
obj = json.load(open(sys.argv[1], encoding="utf-8"))
obj["version"] = "9.9.9"
json.dump(obj, open(sys.argv[2], "w", encoding="utf-8"), ensure_ascii=False, indent=2)
PY
expect_ok "重签错版本清单（让签名有效，只测版本门禁）" \
  python3 -I "$SIGN_PY" sign-manifest --file "$TMP/ver.json" \
  --out "$TMP/dist_ver/update/latest-cli-macos-aarch64.json" \
  --key "$KEY" --require-package-signature
expect_fail "R3#7 清单 version != CLI 二进制 --version" \
  bash "$ROOT/tool/verify_release.sh" --dist "$TMP/dist_ver" \
  --min-seq "$MIN_SEQ" --cli-version-file "$TMP/cli-version.txt"
expect_fail "H1 生成器末尾自检（窄化 pattern）也能拦住错版本" \
  bash "$ROOT/tool/verify_release.sh" --dist "$TMP/dist_ver" \
  --out "$TMP/dist_ver/update" --pattern 'latest-cli-*.json' \
  --no-expect-matrix --cli-version-file "$TMP/cli-version.txt"

expect_fail "H3 seq 回退（--min-seq 24，实际 seq=24）" \
  bash "$ROOT/tool/verify_release.sh" --dist "$DIST" --min-seq "$SEQ" \
  --cli-version-file "$TMP/cli-version.txt"
cp -R "$DIST" "$TMP/dist_mixed"
expect_ok "构造同批 seq 不一致：App 用 seq 25 重签" \
  bash "$ROOT/tool/write_update_manifest.sh" --dist "$TMP/dist_mixed" --seq 25 \
  --platforms android,macos --min-supported-version 1.0.18 \
  --min-cli-version "$CLI_VERSION" --notes "mixed seq"
expect_fail "H3 同批清单 seq 不一致" \
  bash "$ROOT/tool/verify_release.sh" --dist "$TMP/dist_mixed" \
  --min-seq "$MIN_SEQ" --cli-version-file "$TMP/cli-version.txt"

cp -R "$DIST" "$TMP/dist_missing"
rm -f "$TMP/dist_missing/update/latest-cli-linux-x86_64.json"
expect_fail "M2 缺一份 CLI 清单（verify）" \
  bash "$ROOT/tool/verify_release.sh" --dist "$TMP/dist_missing" \
  --min-seq "$MIN_SEQ" --cli-version-file "$TMP/cli-version.txt"
expect_fail "M2 缺一份 CLI 清单（publish --dry-run）" \
  bash "$ROOT/tool/publish_release.sh" --tag "$APP_VERSION" \
  --dist "$TMP/dist_missing" --min-seq "$MIN_SEQ" \
  --cli-version-file "$TMP/cli-version.txt" --dry-run
expect_fail "M1 空清单目录（CI 空跑等价）" \
  bash "$ROOT/tool/verify_release.sh" --dist "$TMP/dist_empty"

cp -R "$DIST" "$TMP/dist_tamper"
printf 'tampered\n' >> "$TMP/dist_tamper/shepaw-$APP_VERSION-android-release.apk"
expect_fail "篡改 App 产物（fileSize/sha256 不一致）" \
  bash "$ROOT/tool/verify_release.sh" --dist "$TMP/dist_tamper" \
  --min-seq "$MIN_SEQ" --cli-version-file "$TMP/cli-version.txt"
cp -R "$DIST" "$TMP/dist_tamper_cli"
printf 'tampered\n' >> "$TMP/dist_tamper_cli/shepaw-cli-$CLI_VERSION-linux-x86_64"
expect_fail "篡改 CLI 二进制（sha256/packageSignature 不一致）" \
  bash "$ROOT/tool/verify_release.sh" --dist "$TMP/dist_tamper_cli" \
  --min-seq "$MIN_SEQ" --cli-version-file "$TMP/cli-version.txt"

expect_fail "L1 --online 重定向到非白名单 host" \
  env PATH="$TMP/fakebin:$PATH" FAKE_CURL_DIST="$DIST" FAKE_CURL_MODE=evil \
  bash "$ROOT/tool/verify_release.sh" --dist "$DIST" --min-seq "$MIN_SEQ" \
  --cli-version-file "$TMP/cli-version.txt" --online
echo

echo "== R3#5：可选版本字段严格 x.y.z =="
for bad in " 1.0.18" "1.0.18 " " " "1.0" "v1.0.18"; do
  python3 -I - "$DIST/update/latest-macos.json" "$TMP/bad-min.json" "$bad" <<'PY'
import json, sys
obj = json.load(open(sys.argv[1], encoding="utf-8"))
obj["minSupportedVersion"] = sys.argv[3]
obj.pop("signature", None)
json.dump(obj, open(sys.argv[2], "w", encoding="utf-8"), ensure_ascii=False, indent=2)
PY
  expect_fail "minSupportedVersion=$(printf '%q' "$bad") 被签收前拒绝" \
    python3 -I "$SIGN_PY" sign-manifest --file "$TMP/bad-min.json" \
    --out "$TMP/bad-min-signed.json" --key "$KEY"
done
echo

echo "== L2：首次导入 / 轮换区分 + openssl 能力探针 =="
expect_ok "setup_update_signing.sh --check（不写文件）" \
  bash "$ROOT/tool/setup_update_signing.sh" --check
expect_ok "首次导入既有私钥到 /tmp（与内置公钥一致）" \
  bash "$ROOT/tool/setup_update_signing.sh" --key "$TMP/imported.pem" --import "$KEY"
expect_fail "首次配置不显式选模式被拒" \
  bash "$ROOT/tool/setup_update_signing.sh" --key "$TMP/none.pem"
expect_fail "轮换缺 --confirm-rotation 被拒（不生成密钥）" \
  bash "$ROOT/tool/setup_update_signing.sh" --key "$TMP/rotate.pem" --force
echo
echo "== S2/S5/S6：URL 归一化与三端安全整数上界 =="
# 直接跑 manifest_sign.py 的纯函数，覆盖「签发前拒绝」而不是「客户端事后拒绝」。
expect_ok "URL 归一化与发布端安全整数上界（签发前拒绝）" \
  python3 -I - "$SIGN_PY" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("ms", sys.argv[1])
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
bad_urls = [
    "https://github.com/a\nb", "https://github.com/a\tb",
    "https://github.com\\@evil.com/x", "https://github%2Ecom/x",
    "https://@github.com/x", "https://github.com:0443/x",
    "https://github.com:/x", "https://github.com:8443/x",
]
# 商店地址与下载 URL 同口径：0x7f / 反斜杠 / 非字面 443 一律拒。
bad_store_urls = [
    "https://apps.apple.com:0443/app/id1",
    "https://apps.apple.com/app/id\x7f1",
    "https://apps.apple.com\\@evil.com/x",
    "https://apps%2Eapple.com/x",
    "itms-apps://apps.apple.com:443/x",
]
for url in bad_urls:
    if not m.validate_download_url(url):
        sys.exit("应拒绝却放行: %r" % url)
for url in ["https://github.com/x", "https://github.com:443/x"]:
    if m.validate_download_url(url):
        sys.exit("应放行却拒绝: %r" % url)
for url in bad_store_urls:
    if not m.validate_store_url(url):
        sys.exit("商店地址应拒绝却放行: %r" % url)
for url in ["https://apps.apple.com/app/id1", "itms-apps://apps.apple.com/app/id1"]:
    if m.validate_store_url(url):
        sys.exit("商店地址应放行却拒绝: %r" % url)
base = dict(
    schemaVersion=2, channel="stable", platform="macos", arch="universal",
    version="1.0.23", buildNumber="1", seq=1,
    releaseDate="2026-11-14T00:00:00Z",
    downloadUrl="https://github.com/x", fileSize=100,
    checksum="sha256:" + "a" * 64, signature="ed25519:" + "A" * 88,
    isMandatory=False, rollout=100, yanked=False, description="",
)
for name, patch in [
    ("seq 2^63", {"seq": 2**63}),
    ("fileSize 2^60", {"fileSize": 2**60}),
    ("version 超长段", {"version": "1.0." + str(2**63)}),
    ("buildNumber 超长", {"buildNumber": str(2**60)}),
    ("seq 字符串", {"seq": "1"}),
    ("isMandatory 字符串", {"isMandatory": "false"}),
]:
    d = dict(base); d.update(patch)
    if not m.validate_manifest(d, require_signature=True):
        sys.exit("应拒绝却放行: " + name)
print("URL/整数边界 OK")
PY
echo

echo "ALL GATES PASSED"

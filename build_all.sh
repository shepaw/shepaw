#!/usr/bin/env bash
# ShePaw — multi-platform build script
#
# Usage:
#   ./build_all.sh                  # build all platforms available on this host
#   ./build_all.sh android          # APK (release) + AAB if signed
#   ./build_all.sh android-apk
#   ./build_all.sh android-aab
#   ./build_all.sh ios
#   ./build_all.sh macos
#   ./build_all.sh android macos
#   ./build_all.sh all --debug
#
# Options:
#   --release | --debug     Build mode (default: --release)
#   --clean                 flutter clean before build
#   --skip-pub-get          Skip flutter pub get
#   --skip-cli-build        Skip rebuilding the Rust CLI for macOS
#   --out <dir>             Output directory (default: dist)
#   -h | --help             Show help
#
# Note: Windows desktop cannot be cross-compiled. Build on a Windows host
# (with Visual Studio) after `flutter create --platforms=windows .`.
#
# macOS release artifacts are universal (x86_64 + arm64): both the Flutter app
# and the bundled shepaw CLI. Release builds rebuild both Rust targets, merge
# them with lipo, and fail if either slice is missing.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

# ── colors ──────────────────────────────────────────────────────────
if [[ -t 1 ]]; then
  RED=$'\033[0;31m'; GREEN=$'\033[0;32m'; YELLOW=$'\033[1;33m'
  BLUE=$'\033[0;34m'; NC=$'\033[0m'
else
  RED= GREEN= YELLOW= BLUE= NC=
fi

info()    { printf '%s[INFO]%s %s\n' "$BLUE" "$NC" "$*"; }
success() { printf '%s[OK]%s %s\n' "$GREEN" "$NC" "$*"; }
warn()    { printf '%s[WARN]%s %s\n' "$YELLOW" "$NC" "$*"; }
error()   { printf '%s[ERROR]%s %s\n' "$RED" "$NC" "$*" >&2; }

die() { error "$*"; exit 1; }

usage() {
  cat <<'EOF'
ShePaw multi-platform build

Usage:
  ./build_all.sh [platforms...] [options]

Platforms:
  android       Release APK (+ AAB when android/key.properties exists)
  android-apk   APK only
  android-aab   App Bundle only (requires signing)
  ios           iOS (macOS + Xcode; --no-codesign)
  macos         macOS .app archive
  all           android + ios + macos (host-supported only)

  windows       Prefer build_windows.ps1 on a Windows host (kept for discovery).
                This bash target only errors on non-Windows machines.

Options:
  --release | --debug     Build mode (default: --release)
  --clean                 flutter clean before build
  --skip-pub-get          Skip flutter pub get
  --skip-cli-build        macOS: reuse existing shepaw CLI binaries (no cargo build)
  --out <dir>             Output directory (default: dist)
  -h | --help             Show help

macOS CLI env overrides:
  SHEPAW_CLI_DIR=<dir>          shepaw-cli checkout (auto-detected otherwise)
  SHEPAW_CLI_TARGET_DIR=<dir>   cargo target dir (default: <cli>/target)
  SHEPAW_CLI_BIN=<file>         prebuilt universal CLI; skips the cargo build

Examples:
  ./build_all.sh macos
  ./build_all.sh android --debug
  ./build_all.sh all --clean --out releases
  ./build_all.sh macos --skip-cli-build
EOF
}

# ── defaults / args ─────────────────────────────────────────────────
BUILD_MODE="release"
DO_CLEAN=0
SKIP_PUB_GET=0
SKIP_CLI_BUILD=0
OUTPUT_DIR="dist"
RAW_TARGETS=""
MACOS_ARCH_SUMMARY=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --release) BUILD_MODE="release"; shift ;;
    --debug)   BUILD_MODE="debug"; shift ;;
    --clean)   DO_CLEAN=1; shift ;;
    --skip-pub-get) SKIP_PUB_GET=1; shift ;;
    --skip-cli-build) SKIP_CLI_BUILD=1; shift ;;
    --out)
      [[ $# -ge 2 ]] || die "--out requires a directory"
      OUTPUT_DIR="$2"
      shift 2
      ;;
    all|android|android-apk|android-aab|ios|macos|windows)
      RAW_TARGETS="${RAW_TARGETS} $1"
      shift
      ;;
    -*)
      die "Unknown option: $1 (try --help)"
      ;;
    *)
      die "Unknown platform: $1 (try --help)"
      ;;
  esac
done

if [[ -z "${RAW_TARGETS// }" ]]; then
  RAW_TARGETS="all"
fi

# Expand aliases and de-dupe (bash 3.2 compatible — no mapfile)
TARGETS=""
for t in $RAW_TARGETS; do
  case "$t" in
    # Windows is intentionally excluded from `all`: Flutter cannot cross-compile
    # Windows desktop from macOS/Linux.
    all)     expand="android-apk android-aab ios macos" ;;
    android) expand="android-apk android-aab" ;;
    *)       expand="$t" ;;
  esac
  for e in $expand; do
    case " $TARGETS " in
      *" $e "*) ;;
      *) TARGETS="${TARGETS} $e" ;;
    esac
  done
done
TARGETS="$(echo "$TARGETS" | xargs)"

# ── helpers ─────────────────────────────────────────────────────────
require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Command not found: $1"
}

is_macos()  { [[ "$(uname -s)" == "Darwin" ]]; }
is_windows() {
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*|Windows_NT) return 0 ;;
    *) return 1 ;;
  esac
}

read_version() {
  local line
  line="$(grep -E '^version:' pubspec.yaml | head -1 | awk '{print $2}')"
  echo "${line:-0.0.0+0}"
}

VERSION="$(read_version)"
VERSION_NAME="${VERSION%%+*}"
BUILD_NUMBER="${VERSION##*+}"
[[ "$BUILD_NUMBER" == "$VERSION" ]] && BUILD_NUMBER="1"

ARTIFACT_PREFIX="shepaw-${VERSION_NAME}"
STAMP="$(date +%Y%m%d-%H%M%S)"

has_android_signing() {
  local props=""
  if [[ -f data/key.properties ]]; then
    props="data/key.properties"
  elif [[ -f android/key.properties ]]; then
    props="android/key.properties"
  else
    return 1
  fi
  if grep -q 'storePassword=<your-store-password>' "$props" 2>/dev/null; then
    return 1
  fi
  if grep -qE '^storePassword=\s*$' "$props" 2>/dev/null; then
    return 1
  fi
  return 0
}

copy_artifact() {
  local src="$1" dest_name="$2"
  [[ -e "$src" ]] || die "Build artifact missing: $src"
  mkdir -p "$OUTPUT_DIR"
  if [[ -d "$src" ]]; then
    rm -rf "$OUTPUT_DIR/$dest_name"
    cp -R "$src" "$OUTPUT_DIR/$dest_name"
  else
    cp "$src" "$OUTPUT_DIR/$dest_name"
  fi
  success "→ $OUTPUT_DIR/$dest_name"
}

archive_dir() {
  local src_dir="$1" archive_name="$2" inner_name="${3:-}"
  [[ -e "$src_dir" ]] || die "Cannot archive missing path: $src_dir"
  mkdir -p "$OUTPUT_DIR"
  local parent base
  parent="$(dirname "$src_dir")"
  base="$(basename "$src_dir")"
  if [[ -n "$inner_name" && "$base" != "$inner_name" ]]; then
    local tmp
    tmp="$(mktemp -d "${TMPDIR:-/tmp}/shepaw-build.XXXXXX")"
    cp -R "$src_dir" "$tmp/$inner_name"
    tar -czf "$OUTPUT_DIR/$archive_name" -C "$tmp" "$inner_name" \
      || die "tar failed for $archive_name"
    rm -rf "$tmp"
  else
    tar -czf "$OUTPUT_DIR/$archive_name" -C "$parent" "$base" \
      || die "tar failed for $archive_name"
  fi
  success "→ $OUTPUT_DIR/$archive_name"
}

find_macos_app() {
  local release_dir="build/macos/Build/Products/Release"
  if [[ -d "$release_dir/ShePaw.app" ]]; then
    echo "$release_dir/ShePaw.app"
    return 0
  fi
  if [[ -d "$release_dir/shepaw.app" ]]; then
    echo "$release_dir/shepaw.app"
    return 0
  fi
  local app
  app="$(find "$release_dir" -maxdepth 1 -type d -name '*.app' 2>/dev/null | head -1 || true)"
  [[ -n "$app" ]] || return 1
  echo "$app"
}

# Locate the shepaw-cli (Rust host) checkout. Works from the main App tree and
# from .claude/worktrees/<name>/ checkouts, where ../shepaw-cli is not a sibling.
find_cli_repo() {
  if [[ -n "${SHEPAW_CLI_DIR:-}" && -f "$SHEPAW_CLI_DIR/Cargo.toml" ]]; then
    printf '%s' "$SHEPAW_CLI_DIR"
    return 0
  fi
  local d="$ROOT_DIR" i
  for i in 1 2 3 4 5; do
    d="$(dirname "$d")"
    if [[ -f "$d/shepaw-cli/Cargo.toml" ]]; then
      printf '%s' "$d/shepaw-cli"
      return 0
    fi
  done
  return 1
}

# Release macOS artifacts are universal (Xcode ARCHS_STANDARD = x86_64 + arm64),
# and the update manifest ships a single tar.gz to every Mac. The bundled Rust
# CLI must have both slices too, otherwise Intel Macs cannot exec the host.
# Build both targets here instead of relying on stale/manual binaries.
CLI_TMP_BIN=""
cleanup_cli_tmp() {
  if [[ -n "$CLI_TMP_BIN" && -f "$CLI_TMP_BIN" ]]; then
    rm -f "$CLI_TMP_BIN"
  fi
}
trap cleanup_cli_tmp EXIT

prepare_macos_cli() {
  # Xcode Debug sets ONLY_ACTIVE_ARCH=YES, so debug builds are single-arch.
  [[ "$BUILD_MODE" == "release" ]] || return 0

  if [[ -n "${SHEPAW_CLI_BIN:-}" && -f "$SHEPAW_CLI_BIN" ]]; then
    info "Using SHEPAW_CLI_BIN=$SHEPAW_CLI_BIN (skip CLI rebuild)"
    return 0
  fi
  if [[ "$SKIP_CLI_BUILD" -eq 1 ]]; then
    info "Skipping shepaw CLI rebuild (--skip-cli-build; bundle_cli.sh uses existing binaries)"
    return 0
  fi

  require_cmd cargo
  require_cmd lipo
  if command -v rustup >/dev/null 2>&1; then
    local installed
    installed="$(rustup target list --installed 2>/dev/null || true)"
    for target in aarch64-apple-darwin x86_64-apple-darwin; do
      if ! echo "$installed" | grep -qx "$target"; then
        error "Rust target $target is not installed. Run: rustup target add $target"
        return 1
      fi
    done
  fi

  local cli_repo
  if ! cli_repo="$(find_cli_repo)"; then
    error "shepaw-cli checkout not found. Set SHEPAW_CLI_DIR=/path/to/shepaw-cli"
    return 1
  fi
  local target_dir="${SHEPAW_CLI_TARGET_DIR:-$cli_repo/target}"
  info "Building shepaw CLI for aarch64 + x86_64 in $cli_repo (target dir: $target_dir)..."
  if ! (
    cd "$cli_repo"
    export CARGO_TARGET_DIR="$target_dir"
    cargo build --release --target aarch64-apple-darwin
    cargo build --release --target x86_64-apple-darwin
  ); then
    error "cargo build failed for one of the macOS targets"
    return 1
  fi

  local arm="$target_dir/aarch64-apple-darwin/release/shepaw"
  local x64="$target_dir/x86_64-apple-darwin/release/shepaw"
  [[ -f "$arm" && -f "$x64" ]] || {
    error "Rust CLI binaries missing after cargo build ($arm / $x64)"
    return 1
  }
  lipo -info "$arm" 2>/dev/null | grep -q 'arm64' || {
    error "$arm has no arm64 slice"; return 1
  }
  lipo -info "$x64" 2>/dev/null | grep -q 'x86_64' || {
    error "$x64 has no x86_64 slice"; return 1
  }

  CLI_TMP_BIN="$(mktemp "${TMPDIR:-/tmp}/shepaw-universal.XXXXXX")"
  lipo -create -output "$CLI_TMP_BIN" "$arm" "$x64" || {
    error "lipo -create failed"; return 1
  }
  export SHEPAW_CLI_BIN="$CLI_TMP_BIN"
  info "Universal CLI ready: $(lipo -info "$CLI_TMP_BIN")"
}

# Fail the release build instead of shipping an app whose Intel slice cannot
# exec the bundled host CLI (Rosetta 2 translates x86_64 -> arm64, not back).
verify_macos_arch() {
  local app="$1" main_bin cli
  main_bin="$(find "$app/Contents/MacOS" -maxdepth 1 -type f 2>/dev/null | head -1 || true)"
  cli="$app/Contents/Resources/shepaw"
  [[ -f "$main_bin" ]] || { error "Cannot find executable under $app/Contents/MacOS"; return 1; }
  if [[ ! -f "$cli" ]]; then
    if [[ "$BUILD_MODE" == "release" ]]; then
      error "Bundled CLI missing: $cli"
      return 1
    fi
    warn "Bundled CLI missing (debug build); skipping arch verification."
    return 0
  fi

  local main_arch cli_arch
  main_arch="$(lipo -info "$main_bin" 2>/dev/null || echo unknown)"
  cli_arch="$(lipo -info "$cli" 2>/dev/null || echo unknown)"
  MACOS_ARCH_SUMMARY="app=[$main_arch] cli=[$cli_arch]"
  info "macOS slices — $MACOS_ARCH_SUMMARY"

  if [[ "$BUILD_MODE" == "release" ]]; then
    echo "$main_arch" | grep -q 'x86_64' || { error "Release macOS app is missing x86_64 (Intel): $main_arch"; return 1; }
    echo "$main_arch" | grep -q 'arm64'  || { error "Release macOS app is missing arm64: $main_arch"; return 1; }
    echo "$cli_arch"  | grep -q 'x86_64' || { error "Bundled CLI is missing x86_64 (Intel): $cli_arch"; return 1; }
    echo "$cli_arch"  | grep -q 'arm64'  || { error "Bundled CLI is missing arm64: $cli_arch"; return 1; }
    success "Universal macOS artifact verified (x86_64 + arm64)"
  else
    warn "Debug macOS build is single-arch by ONLY_ACTIVE_ARCH=YES; not for distribution."
  fi
}

read_apple_prop() {
  local key="$1" def="${2:-}"
  local file="$ROOT_DIR/data/apple.properties"
  [[ -f "$file" ]] || { echo "$def"; return 0; }
  local val
  val="$(grep -E "^${key}=" "$file" | head -1 | cut -d= -f2- | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  echo "${val:-$def}"
}

# Developer ID + notarytool. No-ops when the keychain profile is missing.
notarize_macos_app() {
  local app="$1"
  [[ "$BUILD_MODE" == "release" ]] || return 0
  [[ -d "$app" ]] || die "Cannot notarize missing app: $app"

  local profile
  profile="$(read_apple_prop NOTARY_PROFILE shepaw)"
  profile="${NOTARY_PROFILE:-$profile}"

  local hist
  if ! hist="$(xcrun notarytool history --keychain-profile "$profile" 2>&1)"; then
    if echo "$hist" | grep -q "No Keychain password item"; then
      warn "Skip notarization: no notarytool profile '$profile'."
      warn "Create an App Store Connect API key, then run: ./data/setup_notarytool.sh"
      return 0
    fi
    die "notarytool history failed: $hist"
  fi

  local zip="${app%.app}.notarize.zip"
  rm -f "$zip"
  info "Zipping $app for notarization..."
  ditto -c -k --keepParent "$app" "$zip"
  info "Submitting to Apple notary service (profile=$profile)..."
  xcrun notarytool submit "$zip" --keychain-profile "$profile" --wait
  info "Stapling ticket..."
  xcrun stapler staple "$app"
  rm -f "$zip"
  if spctl --assess --type execute --verbose "$app" 2>&1; then
    success "Notarized and stapled: $app"
  else
    warn "stapler succeeded but spctl still rejected $app (Gatekeeper cache?)"
  fi
}

# ── prepare ─────────────────────────────────────────────────────────
prepare() {
  require_cmd flutter
  require_cmd tar

  info "ShePaw build  version=$VERSION  mode=$BUILD_MODE  out=$OUTPUT_DIR"
  info "Targets: $TARGETS"
  info "Flutter: $(flutter --version 2>/dev/null | head -1)"

  mkdir -p "$OUTPUT_DIR"

  if [[ "$DO_CLEAN" -eq 1 ]]; then
    info "flutter clean..."
    flutter clean
  fi

  if [[ "$SKIP_PUB_GET" -eq 0 ]]; then
    info "flutter pub get..."
    flutter pub get
  fi
}

# ── platform builders ───────────────────────────────────────────────
build_android_apk() {
  info "Building Android APK ($BUILD_MODE)..."
  if [[ "$BUILD_MODE" == "release" ]]; then
    if ! has_android_signing; then
      warn "android/key.properties missing or still a placeholder — release signing may fail."
      warn "Copy android/key.properties.example → android/key.properties and fill real values."
    fi
    flutter build apk --release
    copy_artifact \
      "build/app/outputs/flutter-apk/app-release.apk" \
      "${ARTIFACT_PREFIX}-android-release.apk"
  else
    flutter build apk --debug
    copy_artifact \
      "build/app/outputs/flutter-apk/app-debug.apk" \
      "${ARTIFACT_PREFIX}-android-debug.apk"
  fi
}

build_android_aab() {
  info "Building Android App Bundle..."
  if [[ "$BUILD_MODE" != "release" ]]; then
    warn "AAB is release-only; forcing --release for android-aab"
  fi
  if ! has_android_signing; then
    warn "Skip AAB: need a real android/key.properties (see key.properties.example)"
    return 0
  fi
  flutter build appbundle --release
  copy_artifact \
    "build/app/outputs/bundle/release/app-release.aab" \
    "${ARTIFACT_PREFIX}-android-release.aab"
}

build_ios() {
  if ! is_macos; then
    warn "Skip iOS: requires macOS + Xcode"
    return 0
  fi
  if ! command -v xcodebuild >/dev/null 2>&1; then
    warn "Skip iOS: xcodebuild not found"
    return 0
  fi

  local config="Release"
  local sdk="iphoneos"
  local mode_flag="--release"
  if [[ "$BUILD_MODE" != "release" ]]; then
    config="Debug"
    mode_flag="--debug"
  fi

  local team=""
  if [[ -f data/apple.properties ]]; then
    team="$(grep -E '^DEVELOPMENT_TEAM=' data/apple.properties | head -1 | cut -d= -f2- | tr -d '\r' | xargs || true)"
  fi
  team="${DEVELOPMENT_TEAM:-$team}"

  # Prepare Flutter/ios generated files. Prefer unsigned path when no team is set:
  # plain `flutter build ios --no-codesign` still fails without a Development Team
  # on current Flutter/Xcode versions.
  info "Preparing iOS Flutter project ($BUILD_MODE)..."
  flutter build ios --config-only $mode_flag --no-codesign

  local app_dir=""
  if [[ -n "$team" ]]; then
    info "Building iOS with DEVELOPMENT_TEAM=$team ..."
    printf 'DEVELOPMENT_TEAM=%s\nCODE_SIGN_STYLE=Automatic\n' "$team" \
      > ios/Flutter/Signing.local.xcconfig
    flutter build ios $mode_flag
    app_dir="build/ios/${config}-iphoneos/Runner.app"
  else
    info "Building iOS unsigned (no DEVELOPMENT_TEAM). Set data/apple.properties for device install / App Store."
    rm -f ios/Flutter/Signing.local.xcconfig
    local dd_path="$ROOT_DIR/build/ios/DerivedData"
    local products_dir="$dd_path/Build/Products/${config}-iphoneos"
    rm -rf "$dd_path"
    mkdir -p "$dd_path"
    (
      cd ios
      xcodebuild -workspace Runner.xcworkspace -scheme Runner \
        -configuration "$config" \
        -sdk "$sdk" \
        -destination 'generic/platform=iOS' \
        -derivedDataPath "$dd_path" \
        CODE_SIGN_IDENTITY="" \
        CODE_SIGNING_REQUIRED=NO \
        CODE_SIGNING_ALLOWED=NO \
        ONLY_ACTIVE_ARCH=NO \
        build
    )
    app_dir="$products_dir/Runner.app"
  fi

  if [[ ! -d "$app_dir" ]]; then
    app_dir="$(find build/ios -path "*/${config}-iphoneos/Runner.app" -type d 2>/dev/null | head -1 || true)"
  fi
  [[ -d "$app_dir" ]] || die "iOS Runner.app not found (looked under build/ios/**/${config}-iphoneos)"

  # Reject empty / stub apps (e.g. leftover Frameworks-only dirs)
  local app_bytes
  app_bytes="$(du -sk "$app_dir" 2>/dev/null | awk '{print $1}')"
  if [[ -z "$app_bytes" || "$app_bytes" -lt 1000 ]]; then
    die "iOS Runner.app looks empty (${app_bytes:-0} KB): $app_dir"
  fi

  archive_dir "$app_dir" "${ARTIFACT_PREFIX}-ios-${BUILD_MODE}.tar.gz" "Runner.app"
  if [[ -z "$team" ]]; then
    warn "iOS artifact is unsigned — open ios/Runner.xcworkspace to sign before device/TestFlight."
  fi
}

build_macos() {
  if ! is_macos; then
    warn "Skip macOS: requires macOS"
    return 0
  fi
  info "Building macOS ($BUILD_MODE)..."

  # Stale Xcode build DB locks are common after interrupted / concurrent builds.
  rm -rf build/macos/Build/Intermediates.noindex/XCBuildData 2>/dev/null || true

  local team=""
  if [[ -f data/apple.properties ]]; then
    team="$(grep -E '^DEVELOPMENT_TEAM=' data/apple.properties | head -1 | cut -d= -f2- | tr -d '\r' | xargs || true)"
  fi
  team="${DEVELOPMENT_TEAM:-$team}"

  if [[ -n "$team" ]]; then
    info "Building macOS with DEVELOPMENT_TEAM=$team (Developer ID)..."
    cat > macos/Flutter/Signing.local.xcconfig <<EOF
DEVELOPMENT_TEAM = $team
CODE_SIGN_STYLE = Manual
CODE_SIGN_IDENTITY = Developer ID Application
ENABLE_HARDENED_RUNTIME = YES
OTHER_CODE_SIGN_FLAGS = --timestamp
EOF
    export DEVELOPMENT_TEAM="$team"
  else
    rm -f macos/Flutter/Signing.local.xcconfig
    info "Building macOS unsigned / ad-hoc (no DEVELOPMENT_TEAM). Set data/apple.properties for Developer ID."
  fi

  prepare_macos_cli || return 1

  flutter build macos "--${BUILD_MODE}"

  local app
  if ! app="$(find_macos_app)"; then
    die "macOS .app not found under build/macos/Build/Products/Release"
  fi
  "$ROOT_DIR/tool/bundle_cli.sh" --mode "$BUILD_MODE" "$app" \
    || { error "Failed to bundle shepaw CLI into $app"; return 1; }
  verify_macos_arch "$app" || return 1
  local app_name
  app_name="$(basename "$app")"
  if [[ -n "$team" ]]; then
    notarize_macos_app "$app"
  fi
  archive_dir "$app" "${ARTIFACT_PREFIX}-macos-${BUILD_MODE}.tar.gz" "$app_name"
  copy_artifact "$app" "$app_name"
}

build_windows() {
  # Flutter desktop Windows builds require a Windows host + MSVC toolchain.
  # Prefer the dedicated PowerShell script on Windows.
  if ! is_windows; then
    error "Windows builds must run on Windows."
    error "On a Windows machine use:  .\\build_windows.ps1   (or build_windows.bat)"
    error "Optional first-time setup:  .\\build_windows.ps1 -Init"
    return 1
  fi
  if [[ ! -d windows ]]; then
    error "No windows/ folder. Run: .\\build_windows.ps1 -Init"
    return 1
  fi
  info "Building Windows ($BUILD_MODE) via flutter..."
  info "Tip: prefer .\\build_windows.ps1 for zip packaging on Windows."
  flutter build windows "--${BUILD_MODE}"
  local win_dir="build/windows/x64/runner/Release"
  if [[ ! -d "$win_dir" ]]; then
    win_dir="build/windows/runner/Release"
  fi
  [[ -d "$win_dir" ]] || die "Windows Release folder not found"
  archive_dir "$win_dir" "${ARTIFACT_PREFIX}-windows-${BUILD_MODE}.tar.gz" "ShePaw"
}

write_report() {
  local report="$OUTPUT_DIR/build-report-${STAMP}.txt"
  {
    echo "ShePaw build report"
    echo "time:     $(date)"
    echo "version:  $VERSION (name=$VERSION_NAME build=$BUILD_NUMBER)"
    echo "mode:     $BUILD_MODE"
    echo "targets:  $TARGETS"
    echo "host:     $(uname -a)"
    echo "flutter:  $(flutter --version 2>/dev/null | head -1)"
    if [[ -n "$MACOS_ARCH_SUMMARY" ]]; then
      echo "macos arch: $MACOS_ARCH_SUMMARY"
    fi
    echo ""
    echo "artifacts:"
    ls -lh "$OUTPUT_DIR" 2>/dev/null || true
  } > "$report"
  success "Report: $report"
}

# ── main ────────────────────────────────────────────────────────────
FAILED=0
SUCCEEDED=""

run_target() {
  local t="$1"
  case "$t" in
    android-apk) build_android_apk ;;
    android-aab) build_android_aab ;;
    ios)         build_ios ;;
    macos)       build_macos ;;
    windows)     build_windows ;;
    *) die "Internal error: unknown target $t" ;;
  esac
}

prepare

for t in $TARGETS; do
  echo
  info "======== $t ========"
  # Don't wrap in `if` — that disables set -e inside the build function on bash.
  set +e
  run_target "$t"
  status=$?
  set -e
  if [[ $status -eq 0 ]]; then
    SUCCEEDED="${SUCCEEDED} $t"
  else
    error "Target failed: $t (exit $status)"
    FAILED=1
  fi
done

echo
write_report
info "Done. Succeeded:${SUCCEEDED:- none}"
info "Artifacts in: $OUTPUT_DIR/"
ls -lh "$OUTPUT_DIR" || true

exit "$FAILED"

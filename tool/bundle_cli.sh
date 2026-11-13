#!/usr/bin/env bash
# Copy the shepaw CLI into a macOS .app and re-sign so notarization still covers it.
#
# The binary lands at Contents/Resources/shepaw. The app copies it to
# ~/.shepaw/bin on launch (see lib/services/cli_bundle.dart).
#
# Source, first match:
#   $SHEPAW_CLI_BIN
#   $SHEPAW_CLI_TARGET_DIR (or <cli>/target)/{aarch64,x86_64}-apple-darwin/release/shepaw
#       — merged with lipo when both exist
#   $SHEPAW_CLI_TARGET_DIR (or <cli>/target)/release/shepaw
#
# Release builds refuse to ship an app slice that the bundled CLI cannot run on
# (e.g. universal ShePaw.app + arm64-only shepaw CLI breaks Intel Macs).
#
# Usage:
#   tool/bundle_cli.sh [--mode release|debug] /path/to/ShePaw.app

set -euo pipefail

MODE="release"
APP=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode)
      MODE="${2:-}"
      shift 2
      ;;
    -h|--help)
      sed -n '2,16p' "$0"
      exit 0
      ;;
    *)
      APP="$1"
      shift
      ;;
  esac
done

if [[ -z "$APP" || ! -d "$APP" ]]; then
  echo "usage: tool/bundle_cli.sh [--mode release|debug] ShePaw.app" >&2
  exit 2
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Also works when this script runs from a .claude/worktrees/<name>/ checkout:
# ../shepaw-cli is not a sibling there, so walk up until we find it.
CLI_REPO=""
if [[ -n "${SHEPAW_CLI_DIR:-}" && -f "$SHEPAW_CLI_DIR/Cargo.toml" ]]; then
  CLI_REPO="$SHEPAW_CLI_DIR"
else
  d="$ROOT"
  for i in 1 2 3 4 5; do
    d="$(dirname "$d")"
    if [[ -f "$d/shepaw-cli/Cargo.toml" ]]; then
      CLI_REPO="$d/shepaw-cli"
      break
    fi
  done
fi

info() { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }

find_cli() {
  if [[ -n "${SHEPAW_CLI_BIN:-}" && -f "$SHEPAW_CLI_BIN" ]]; then
    printf '%s' "$SHEPAW_CLI_BIN"
    return 0
  fi
  [[ -n "$CLI_REPO" ]] || return 1
  local target_dir="${SHEPAW_CLI_TARGET_DIR:-$CLI_REPO/target}"
  local arm="$target_dir/aarch64-apple-darwin/release/shepaw"
  local x64="$target_dir/x86_64-apple-darwin/release/shepaw"
  local host="$target_dir/release/shepaw"
  if [[ -f "$arm" && -f "$x64" ]]; then
    local uni
    uni="$(mktemp)"
    lipo -create -output "$uni" "$arm" "$x64"
    printf '%s' "$uni"
    return 0
  fi
  if [[ -f "$host" ]]; then
    printf '%s' "$host"
    return 0
  fi
  return 1
}

SRC=""
if ! SRC="$(find_cli)"; then
  if [[ "$MODE" == "release" ]]; then
    echo "shepaw CLI binary not found. Run ./build_all.sh macos (builds both Rust targets) or set SHEPAW_CLI_BIN." >&2
    exit 1
  fi
  warn "shepaw CLI not bundled ($MODE build, binary missing)."
  exit 0
fi

DEST="$APP/Contents/Resources/shepaw"
mkdir -p "$(dirname "$DEST")"

# Read the signature before the bundle changes, so re-sign can keep entitlements.
ENT="$(mktemp)"
cleanup() {
  rm -f "$ENT"
  if [[ -n "${SHEPAW_CLI_BIN:-}" ]]; then
    return 0
  fi
  case "$SRC" in
    /var/folders/*|/tmp/*) rm -f "$SRC" ;;
  esac
}
trap cleanup EXIT

codesign -d --entitlements :- "$APP" > "$ENT" 2>/dev/null || : > "$ENT"

# Authority= only shows up at -vvv. The first one is the signing identity.
# `head` closes the pipe early; `|| true` keeps pipefail from aborting the build.
SIGN_ID="$(codesign -dvvv "$APP" 2>&1 | sed -n 's/^Authority=//p' | head -1 || true)"
if [[ -z "$SIGN_ID" ]]; then
  SIGN_ID="-"
fi

# Check slices before copying: a universal ShePaw.app with a single-arch CLI
# installs fine but the host CLI fails to exec on the other Mac architecture.
APP_BIN="$(find "$APP/Contents/MacOS" -maxdepth 1 -type f 2>/dev/null | head -1 || true)"
if [[ -f "$APP_BIN" ]]; then
  app_slices="$(lipo -info "$APP_BIN" 2>/dev/null || true)"
  cli_slices="$(lipo -info "$SRC" 2>/dev/null || true)"
  missing=""
  for arch in x86_64 arm64; do
    if echo "$app_slices" | grep -q "$arch" && ! echo "$cli_slices" | grep -q "$arch"; then
      missing="$missing $arch"
    fi
  done
  if [[ -n "$missing" ]]; then
    msg="Bundled CLI is missing slice(s) that ShePaw.app has:$missing. Those Macs cannot run the host CLI."
    if [[ "$MODE" == "release" ]]; then
      echo "[ERROR] $msg Rebuild both Rust targets (./build_all.sh macos) or pass a universal SHEPAW_CLI_BIN." >&2
      exit 1
    fi
    warn "$msg"
  fi
  info "Bundled CLI slices: $cli_slices"
fi

cp "$SRC" "$DEST"
chmod 755 "$DEST"

sign_args=(--force --sign "$SIGN_ID")
if [[ "$SIGN_ID" != "-" ]]; then
  sign_args+=(--options runtime --timestamp)
fi

info "Signing bundled CLI as: $SIGN_ID"
codesign "${sign_args[@]}" "$DEST"
if grep -q '<dict>' "$ENT"; then
  codesign "${sign_args[@]}" --entitlements "$ENT" "$APP"
else
  codesign "${sign_args[@]}" "$APP"
fi
codesign --verify --strict --verbose=2 "$APP"
info "Bundled CLI → $DEST"

#!/usr/bin/env bash
# 一致性语料的单一来源是本仓库 docs/schemas/。改完语料后跑本脚本：
#   tool/sync_conformance.sh [主机仓库路径]
# 它会重写 docs/schemas/conformance.sha256；给了主机路径就把语料和清单一并拷过去
# （主机落点：spec/conformance/）。两端 CI 都会校验这份清单。
set -euo pipefail
cd "$(dirname "$0")/.."
FILES=(binding-conformance.json binding-conformance.schema.json runtime-conformance.json runtime-conformance.schema.json component-cases.json)
(cd docs/schemas && shasum -a 256 "${FILES[@]}" > conformance.sha256)
echo "已更新 docs/schemas/conformance.sha256"
if [[ $# -ge 1 ]]; then
  dest="$1/spec/conformance"
  mkdir -p "$dest"
  for f in "${FILES[@]}" conformance.sha256; do cp "docs/schemas/$f" "$dest/$f"; done
  echo "已同步到 $dest"
fi

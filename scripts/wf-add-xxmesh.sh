#!/bin/bash
# 可选：注入 xxxpush/xxmesh（zmesh 主控端 + LuCI + 中文语言包）
# 与 xcc360/PT1570-R10-Actions 同源；默认 zmesh.config 中 enabled=0，
# 不接管预置 WiFi / SSID，仅提供 Mesh 能力，由用户在 LuCI 自行启用。
# 用法：bash scripts/wf-add-xxmesh.sh /mnt/build_wrt [ref|40位SHA]
set -euo pipefail
ROOT="${1:-/mnt/build_wrt}"
REF="${2:-main}"
[ -n "$REF" ] || REF='main'
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "STEP: fetch xxxpush/xxmesh @$REF"
git init -q "$TMP/xxmesh"
git -C "$TMP/xxmesh" remote add origin https://github.com/xxxpush/xxmesh.git
git -C "$TMP/xxmesh" fetch -q --depth 1 origin "$REF" \
  || { echo "::error::xxmesh fetch 失败: $REF" >&2; exit 1; }
git -C "$TMP/xxmesh" checkout -q FETCH_HEAD
HASH=$(git -C "$TMP/xxmesh" rev-parse HEAD)
[ "${#HASH}" -eq 40 ] || { echo "::error::XXMESH_HASH invalid" >&2; exit 1; }

grep -q "option enabled '0'" "$TMP/xxmesh/zmesh/files/zmesh.config" \
  || { echo "::error::xxmesh zmesh.config 默认 enabled 非 0，会接管预置 WiFi" >&2; exit 1; }
[ -s "$TMP/xxmesh/luci-app-zmesh/po/zh_Hans/zmesh.po" ] \
  || { echo "::error::xxmesh 缺简体中文 PO" >&2; exit 1; }

rm -rf "$ROOT/package/zmesh" "$ROOT/package/luci-app-zmesh"
cp -a "$TMP/xxmesh/zmesh" "$ROOT/package/zmesh"
cp -a "$TMP/xxmesh/luci-app-zmesh" "$ROOT/package/luci-app-zmesh"
echo "XXMESH_HASH=$HASH" >> "${GITHUB_ENV:-/dev/null}"
echo "  OK   xxmesh $HASH -> package/zmesh + package/luci-app-zmesh (enabled=0)"

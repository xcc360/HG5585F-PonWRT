#!/bin/bash
# P3TERX DIY part 2：feeds 安装后资产注入
#   1. 注入 AN7581 NPU LuCI 状态页（package/custom）
#   2. 可选注入 xxxpush/xxmesh（默认 enabled=0）
#   3. 应用系统基线（时区/NTP/LAN/apk keys/国内源/uci-defaults）
# 用法：bash "$GITHUB_WORKSPACE/scripts/diy-part2.sh" /mnt/build_wrt
set -euo pipefail
ROOT="${1:-/mnt/build_wrt}"
WS="${GITHUB_WORKSPACE:-$(cd "$(dirname "$0")/.." && pwd)}"

cd "$ROOT"

echo "STEP: inject AN7581 NPU status page (package/custom)"
bash "$WS/scripts/wf-add-custom-packages.sh" "$ROOT"

if [ "${ENABLE_XXMESH:-true}" = 'true' ]; then
  echo "STEP: inject xxmesh (ref=${XXMESH_REF_INPUT:-main})"
  bash "$WS/scripts/wf-add-xxmesh.sh" "$ROOT" "${XXMESH_REF_INPUT:-main}"
else
  echo "STEP: xxmesh disabled by workflow input"
fi

echo "STEP: apply HG5585F-CT system baseline"
bash "$WS/scripts/apply-system.sh" "$ROOT"

echo "DIY_PART2_OK=True"

#!/bin/bash
# P3TERX "Load custom feeds" 阶段：先运行 diy-part1.sh，再 ./scripts/feeds update -a
# 用法：cd /mnt/build_wrt && bash scripts/wf-feeds-update.sh [diy-part1.sh]
set -e
WS="${GITHUB_WORKSPACE:-$(cd "$(dirname "$0")/.." && pwd)}"
LOG="$WS/step-feeds-update.log"
: > "$LOG"
exec > >(tee -a "$LOG") 2>&1
trap '
  rc=$?
  if [ "$rc" -ne 0 ]; then
    sleep 1
    echo "::group::FEEDS UPDATE FAILED (exit $rc) - last 80 lines"
    tail -n 80 "$LOG"
    echo "::endgroup::"
    grep -E "fatal:|error:|Error [0-9]|ERROR|No such file|not found|Failed|denied|timed out" "$LOG" \
      | grep -v "::error::" | tail -n 6 | while IFS= read -r l; do
          echo "::error::${l//%/%25}"
        done
  fi
' EXIT

P1_SH="${1:-${DIY_P1_SH:-$WS/scripts/diy-part1.sh}}"
echo "STEP: diy-part1.sh (feeds.conf.default before update)"
bash "$P1_SH"
echo "STEP: feeds update -a"
./scripts/feeds update -a

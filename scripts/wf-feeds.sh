#!/bin/bash
# feeds install 与权限/CRLF 归一化（feeds update 之后、diy-part2 之前）
# 用法：cd /mnt/build_wrt && bash scripts/wf-feeds.sh
set -e
WS="${GITHUB_WORKSPACE:-$(cd "$(dirname "$0")/.." && pwd)}"
LOG="$WS/step-feeds.log"
: > "$LOG"
exec > >(tee -a "$LOG") 2>&1
trap '
  rc=$?
  if [ "$rc" -ne 0 ]; then
    sleep 1
    echo "::group::FEEDS STEP FAILED (exit $rc) - last 80 lines"
    tail -n 80 "$LOG"
    echo "::endgroup::"
    grep -E "fatal:|error:|Error [0-9]|ERROR|No such file|not found|Failed|denied|timed out" "$LOG" \
      | grep -v "::error::" | tail -n 6 | while IFS= read -r l; do
          echo "::error::${l//%/%25}"
        done
  fi
' EXIT

echo "STEP: feeds install -a"
./scripts/feeds install -a

echo "STEP: verify required feed packages"
for p in luci-theme-argon luci-app-iptv luci-app-rtp2httpd tailscale; do
  found=0
  for mk in feeds/*/*/"$p"/Makefile feeds/*/"$p"/Makefile; do
    [ -f "$mk" ] && { found=1; break; }
  done
  [ "$found" -eq 1 ] || { echo "::error::feed 中找不到包 $p" >&2; exit 1; }
  echo "  OK   $p found in feeds"
done

echo "STEP: normalize feed file permissions"
chmod -R go-w feeds/luci feeds/packages 2>/dev/null || true
find feeds/luci -path '*/root/usr/share/rpcd/ucode/*' -type f -exec chmod 0755 {} + 2>/dev/null || true
find feeds/luci -path '*/root/usr/share/rpcd/acl.d/*.json' -type f -exec chmod 0644 {} + 2>/dev/null || true
find feeds -path '*/root/usr/libexec/rpcd/*' -type f -print 2>/dev/null | while IFS= read -r f; do
  [ "$(head -c 2 "$f" 2>/dev/null)" = '#!' ] || continue
  tr -d '\r' < "$f" > "$f.lf" && cat "$f.lf" > "$f" && rm -f "$f.lf"
  chmod 0755 "$f"
done || true
echo "FEEDS_OK=True"

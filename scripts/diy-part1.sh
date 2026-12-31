#!/bin/bash
# P3TERX DIY part 1：./scripts/feeds update -a 之前执行
# 只维护 feeds.conf.default；上游 pbs05/ponwrt 已带 pon_drivers/pon_userspace，
# 本脚本保证它们存在且不锁死 SHA（跟随上游滚动 HEAD）。
# 用法：cd /mnt/build_wrt && bash "$GITHUB_WORKSPACE/scripts/diy-part1.sh"
set -e

ensure_feed() {
  local name="$1" url="$2"
  if grep -q "^src-git ${name} " feeds.conf.default; then
    sed -i "s#\(^src-git ${name} [^ ]*\)\^.*\$#\1#" feeds.conf.default
    echo "  OK   feed $name -> rolling HEAD"
  else
    echo "src-git ${name} ${url}" >> feeds.conf.default
    echo "  OK   added feed $name -> $url"
  fi
}

echo "STEP: ensure PON feeds (before feeds update -a)"
ensure_feed pon_drivers https://github.com/pbs05/openwrt-pon-drivers.git
ensure_feed pon_userspace https://github.com/pbs05/openwrt-pon-userspace.git
grep -v '^#' feeds.conf.default | grep -v '^$'

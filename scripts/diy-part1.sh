#!/bin/bash
# P3TERX DIY part 1：./scripts/feeds update -a 之前执行
# 保证上游 pbs05/ponwrt 的 pon_drivers / pon_userspace 存在且跟随滚动 HEAD。
# 注：immortalwrt/packages 移除 lang/rust 的兼容层在 diy-part2.sh 中注入，
# 此处不锁死 packages feed，以免丢失 rtp2httpd 等后续新增包。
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

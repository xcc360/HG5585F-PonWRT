#!/bin/bash
# P3TERX DIY part 1：./scripts/feeds update -a 之前执行
# 1) 锁定 packages feed 到 rust 工具链移除前的提交（见下）
# 2) 保证上游 pbs05/ponwrt 的 pon_drivers / pon_userspace 存在且跟随滚动 HEAD
# 用法：cd /mnt/build_wrt && bash "$GITHUB_WORKSPACE/scripts/diy-part1.sh"
set -e

# immortalwrt/packages@3a9f8b5d ("rust: remove the Rust toolchain") 删除了
# lang/rust/rust-package.mk 与 rust/host，而 pbs05/openwrt-pon-userspace 的
# airoha-pon-daemons 硬 include 它并声明 PKG_BUILD_DEPENDS:=rust/host。
# 锁到删除前的父提交，保证 PON 守护进程可编译。
PACKAGES_REV=54a8cd9fc5496dc330ee8c080c486e6cb498d229
sed -i "s#^src-git packages .*#src-git packages https://github.com/immortalwrt/packages.git^${PACKAGES_REV}#" feeds.conf.default
grep -q "^src-git packages .*\^${PACKAGES_REV}\$" feeds.conf.default \
  || { echo "::error::锁定 packages feed 失败" >&2; exit 1; }
echo "  OK   feed packages -> ${PACKAGES_REV:0:12} (rust/host 兼容)"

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

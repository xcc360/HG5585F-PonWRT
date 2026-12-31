#!/bin/bash
# P3TERX DIY part 2：feeds 更新安装、板级资产注入、系统基线（一处集中，便于阅读）
#   1. diy-part1 + feeds update/install + 权限归一化
#   2. AN7581 NPU LuCI 状态页（luanmuc/luci-app-airoha-npu）
#   3. 可选 xxxpush/xxmesh（zmesh 默认 enabled=0，不接管预置 WiFi）
#   4. 时区/NTP/LAN/apk 公钥/国内源/uci-defaults
# 用法：bash "$GITHUB_WORKSPACE/scripts/diy-part2.sh" /mnt/build_wrt
set -euo pipefail
ROOT="${1:-/mnt/build_wrt}"
WS="${GITHUB_WORKSPACE:-$(cd "$(dirname "$0")/.." && pwd)}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

echo "=== 1/4 feeds update & install ==="
bash "$WS/scripts/diy-part1.sh"
./scripts/feeds update -a

# immortalwrt/packages@3a9f8b5d ("rust: remove the Rust toolchain") 删除了
# lang/rust/，而 pbs05/openwrt-pon-userspace 的 airoha-pon-daemons 硬 include
# feeds/packages/lang/rust/rust-package.mk 并依赖 rust/host。仅补回该目录的
# 7 个兼容文件，不锁定整个 packages feed（否则会丢 rtp2httpd 等包）。
RUST_COMPAT_REV=54a8cd9fc5496dc330ee8c080c486e6cb498d229
git init -q "$TMP/rust-compat"
git -C "$TMP/rust-compat" remote add origin https://github.com/immortalwrt/packages.git
git -C "$TMP/rust-compat" fetch -q --depth 1 origin "$RUST_COMPAT_REV"
git -C "$TMP/rust-compat" checkout -q FETCH_HEAD
[ -f "$TMP/rust-compat/lang/rust/rust-package.mk" ] \
  || { echo "::error::rust 兼容层拉取失败" >&2; exit 1; }
rm -rf feeds/packages/lang/rust
cp -a "$TMP/rust-compat/lang/rust" feeds/packages/lang/rust
echo "  OK   lang/rust compat from ${RUST_COMPAT_REV:0:12}"

./scripts/feeds install -a
[ -f feeds/packages/lang/rust/rust-package.mk ] \
  || { echo "::error::缺 rust-package.mk，airoha-pon-daemons 无法编译" >&2; exit 1; }
for p in luci-theme-argon luci-app-iptv luci-app-rtp2httpd tailscale; do
  found=0
  for mk in feeds/*/*/"$p"/Makefile feeds/*/"$p"/Makefile; do
    [ -f "$mk" ] && { found=1; break; }
  done
  [ "$found" -eq 1 ] || { echo "::error::feed 中找不到包 $p" >&2; exit 1; }
done
chmod -R go-w feeds/luci feeds/packages 2>/dev/null || true
find feeds/luci -path '*/root/usr/share/rpcd/ucode/*' -type f -exec chmod 0755 {} + 2>/dev/null || true
find feeds/luci -path '*/root/usr/share/rpcd/acl.d/*.json' -type f -exec chmod 0644 {} + 2>/dev/null || true
find feeds -path '*/root/usr/libexec/rpcd/*' -type f -print 2>/dev/null | while IFS= read -r f; do
  [ "$(head -c 2 "$f" 2>/dev/null)" = '#!' ] || continue
  tr -d '\r' < "$f" > "$f.lf" && cat "$f.lf" > "$f" && rm -f "$f.lf"
  chmod 0755 "$f"
done || true
echo "  OK   feeds ready"

echo "=== 2/4 inject luci-app-airoha-npu ==="
git clone -q --depth 1 -b main https://github.com/luanmuc/luci-app-airoha-npu.git "$TMP/npu"
[ -f "$TMP/npu/Makefile" ] || { echo "::error::luci-app-airoha-npu 缺 Makefile" >&2; exit 1; }
NPU_HASH=$(git -C "$TMP/npu" rev-parse HEAD)
echo "NPU_HASH=$NPU_HASH" >> "${GITHUB_ENV:-/dev/null}"
PODIR="$TMP/npu/po"
if [ -f "$PODIR/zh_Hans/luci-app-airoha-npu.po" ]; then
  grep -q '^"Language:' "$PODIR/zh_Hans/luci-app-airoha-npu.po" || \
    sed -i 's/^msgstr ""$/msgstr ""\n"Language: zh_Hans\\n"/' "$PODIR/zh_Hans/luci-app-airoha-npu.po"
  mv "$PODIR/zh_Hans/luci-app-airoha-npu.po" "$PODIR/zh_Hans/airoha-npu.po"
fi
mkdir -p package/custom
rm -rf package/custom/luci-app-airoha-npu
cp -a "$TMP/npu" package/custom/luci-app-airoha-npu
echo "  OK   package/custom/luci-app-airoha-npu"

echo "=== 3/4 inject xxmesh (enable_xxmesh=${ENABLE_XXMESH:-true}) ==="
if [ "${ENABLE_XXMESH:-true}" = 'true' ]; then
  REF="${XXMESH_REF_INPUT:-main}"
  git init -q "$TMP/xxmesh"
  git -C "$TMP/xxmesh" remote add origin https://github.com/xxxpush/xxmesh.git
  git -C "$TMP/xxmesh" fetch -q --depth 1 origin "$REF" \
    || { echo "::error::xxmesh fetch 失败: $REF" >&2; exit 1; }
  git -C "$TMP/xxmesh" checkout -q FETCH_HEAD
  HASH=$(git -C "$TMP/xxmesh" rev-parse HEAD)
  [ "${#HASH}" -eq 40 ] || { echo "::error::XXMESH_HASH invalid" >&2; exit 1; }
  grep -q "option enabled '0'" "$TMP/xxmesh/zmesh/files/zmesh.config" \
    || { echo "::error::xxmesh 默认 enabled 非 0，会接管预置 WiFi" >&2; exit 1; }
  [ -s "$TMP/xxmesh/luci-app-zmesh/po/zh_Hans/zmesh.po" ] \
    || { echo "::error::xxmesh 缺简体中文 PO" >&2; exit 1; }
  rm -rf package/zmesh package/luci-app-zmesh
  cp -a "$TMP/xxmesh/zmesh" package/zmesh
  cp -a "$TMP/xxmesh/luci-app-zmesh" package/luci-app-zmesh
  echo "XXMESH_HASH=$HASH" >> "${GITHUB_ENV:-/dev/null}"
  echo "  OK   xxmesh $HASH (enabled=0)"
else
  echo "  SKIP disabled by workflow input"
fi

echo "=== 4/4 apply system baseline ==="
CFG="package/base-files/files/bin/config_generate"
[ -f "$CFG" ] || { echo "::error::找不到 $CFG" >&2; exit 1; }
sed -i "s|timezone='[^']*'|timezone='<+08>-8'|; s|zonename='[^']*'|zonename='Asia/Shanghai'|" "$CFG"
sed -i "/^[[:space:]]*add_list system\.ntp\.server=/d" "$CFG"
python3 - "$CFG" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text(encoding='utf-8')
marker = "set system.ntp.enable_server='0'"
if marker not in s: raise SystemExit('ERROR: config_generate 缺 NTP 标记')
if 'cn.ntp.org.cn' not in s:
    s = s.replace(marker, marker + "\n\t\tadd_list system.ntp.server='cn.ntp.org.cn'\n\t\tadd_list system.ntp.server='ntp.fudan.edu.cn'", 1)
    p.write_text(s, encoding='utf-8', newline='\n')
PY
grep -qF 'lan) ipad=${ipaddr:-"192.168.1.1"} ;;' "$CFG" \
  || { echo "::error::上游默认 LAN IP 不是 192.168.1.1" >&2; exit 1; }

ARCH="aarch64_cortex-a53"
mkdir -p files/etc/apk/keys files/etc/apk/repositories.d files/etc/uci-defaults
for k in openwrt-snapshots.pem immortalwrt-25.12.pem openwrt-25.12.pem; do
  [ -s "$WS/scripts/apk-keys/$k" ] || { echo "::error::公钥缺失: $k" >&2; exit 1; }
  cp -f "$WS/scripts/apk-keys/$k" "files/etc/apk/keys/$k"
done
{
  echo '# 国内双镜像源（仅用户态包；kmod-* 请用同批固件内 packages）'
  for f in base luci packages routing telephony; do
    echo "https://mirrors.pku.edu.cn/immortalwrt/releases/25.12-SNAPSHOT/packages/$ARCH/$f/packages.adb"
  done
  for f in base luci packages routing telephony; do
    echo "https://mirrors.tuna.tsinghua.edu.cn/openwrt/releases/25.12.0/packages/$ARCH/$f/packages.adb"
  done
} > files/etc/apk/repositories.d/distfeeds.list
for s in 98-hg5585f-ct-lan-dhcp 99-hg5585f-ct-usb-automount 96-hg5585f-ct-wifi-5g-cn; do
  [ -s "$WS/files/etc/uci-defaults/$s" ] || { echo "::error::缺 uci-defaults: $s" >&2; exit 1; }
  cp -f "$WS/files/etc/uci-defaults/$s" "files/etc/uci-defaults/$s"
  chmod 0755 "files/etc/uci-defaults/$s"
done
echo "  OK   timezone/NTP/LAN/apk keys/distfeeds/uci-defaults"
echo "DIY_PART2_OK=True"

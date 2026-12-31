#!/bin/bash
# HG5585F-CT 单机型系统基线注入（参考 xcc360/PT1570-R10-Actions 的 apply-common-system.sh）
#   1. 时区 Asia/Shanghai (CST-8) + NTP cn.ntp.org.cn / ntp.fudan.edu.cn
#   2. 默认 LAN 192.168.1.1/24（断言上游默认）
#   3. apk 公钥三件套 + 国内双镜像源（用户态包；kmod-* 必须用同批固件）
#   4. 首启 uci-defaults：LAN/DHCPv4、USB 自动挂载、5G WiFi CN/HE160
# 用法：bash scripts/apply-system.sh /mnt/build_wrt
set -euo pipefail
ROOT="${1:-$(pwd)}"
HERE="$(cd "$(dirname "$0")" && pwd)"
WS="$(cd "$HERE/.." && pwd)"
CFG="$ROOT/package/base-files/files/bin/config_generate"
ARCH="aarch64_cortex-a53"
FEEDS="base luci packages routing telephony"
NTP1="cn.ntp.org.cn"
NTP2="ntp.fudan.edu.cn"

[ -f "$CFG" ] || { echo "::error::找不到 $CFG" >&2; exit 1; }
echo "=== apply-system.sh: root=$ROOT ==="

# ---- 1. 时区与 NTP ----
sed -i "s|timezone='[^']*'|timezone='<+08>-8'|" "$CFG"
sed -i "s|zonename='[^']*'|zonename='Asia/Shanghai'|" "$CFG"
sed -i "/^[[:space:]]*add_list system\.ntp\.server=/d" "$CFG"
python3 - "$CFG" "$NTP1" "$NTP2" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
s = p.read_text(encoding='utf-8')
marker = "set system.ntp.enable_server='0'"
if marker not in s:
    raise SystemExit('ERROR: config_generate 缺 system.ntp.enable_server 标记')
if sys.argv[2] not in s:
    block = marker + "\n\t\tadd_list system.ntp.server='%s'\n\t\tadd_list system.ntp.server='%s'" % (sys.argv[2], sys.argv[3])
    s = s.replace(marker, block, 1)
    p.write_text(s, encoding='utf-8', newline='\n')
PY
grep -q "zonename='Asia/Shanghai'" "$CFG"
grep -q "add_list system.ntp.server='$NTP1'" "$CFG"
echo "  OK   timezone=Asia/Shanghai, NTP=$NTP1 + $NTP2"

# ---- 2. 默认 LAN 地址 ----
grep -qF 'lan) ipad=${ipaddr:-"192.168.1.1"} ;;' "$CFG" \
  || { echo "::error::config_generate 默认 LAN IP 不是 192.168.1.1" >&2; exit 1; }
echo "  OK   默认 LAN=192.168.1.1/24"

# ---- 3. apk 公钥 ----
mkdir -p "$ROOT/files/etc/apk/keys"
for k in openwrt-snapshots.pem immortalwrt-25.12.pem openwrt-25.12.pem; do
  [ -s "$HERE/apk-keys/$k" ] || { echo "::error::公钥资产缺失: $k" >&2; exit 1; }
  cp -f "$HERE/apk-keys/$k" "$ROOT/files/etc/apk/keys/$k"
  head -1 "$ROOT/files/etc/apk/keys/$k" | grep -q 'BEGIN PUBLIC KEY' \
    || { echo "::error::公钥 $k 非 PEM 格式" >&2; exit 1; }
done
echo "  OK   三公钥已注入"

# ---- 4. 国内双镜像源 ----
# 注意：kmod-* 与内核 ABI 绑定，只能从同批固件源安装，勿从镜像源装 kmod。
mkdir -p "$ROOT/files/etc/apk/repositories.d"
{
  echo '# 由 scripts/apply-system.sh 生成：国内双镜像源（仅用户态包）'
  echo '# kmod-* 请勿从镜像安装（内核 ABI 不同），使用同批固件内 packages'
  echo '# 源 A：北大 ImmortalWrt 25.12-SNAPSHOT'
  for f in $FEEDS; do
    echo "https://mirrors.pku.edu.cn/immortalwrt/releases/25.12-SNAPSHOT/packages/$ARCH/$f/packages.adb"
  done
  echo '# 源 B：清华 OpenWrt 25.12.0 正式版'
  for f in $FEEDS; do
    echo "https://mirrors.tuna.tsinghua.edu.cn/openwrt/releases/25.12.0/packages/$ARCH/$f/packages.adb"
  done
} > "$ROOT/files/etc/apk/repositories.d/distfeeds.list"
echo "  OK   distfeeds：北大 ImmortalWrt ×5 + 清华 OpenWrt 25.12.0 ×5"

# ---- 5. 首启 uci-defaults ----
mkdir -p "$ROOT/files/etc/uci-defaults"
for s in 98-hg5585f-ct-lan-dhcp 99-hg5585f-ct-usb-automount 96-hg5585f-ct-wifi-5g-cn; do
  [ -s "$WS/files/etc/uci-defaults/$s" ] || { echo "::error::缺 uci-defaults: $s" >&2; exit 1; }
  cp -f "$WS/files/etc/uci-defaults/$s" "$ROOT/files/etc/uci-defaults/$s"
  chmod 0755 "$ROOT/files/etc/uci-defaults/$s"
  echo "  OK   uci-defaults/$s"
done

echo "APPLY_SYSTEM_OK=True"

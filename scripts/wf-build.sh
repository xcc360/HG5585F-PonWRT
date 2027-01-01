#!/bin/bash
# 编译完整固件、整理 sysupgrade.itb 产物并执行镜像负载断言
# 用法：bash "$GITHUB_WORKSPACE/scripts/wf-build.sh" /mnt/build_wrt
set -o pipefail
ROOT="${1:-/mnt/build_wrt}"
WS="${GITHUB_WORKSPACE:-$(cd "$(dirname "$0")/.." && pwd)}"
cd "$ROOT"

LOG="$WS/build.log"
mkdir -p "$WS/artifact"
: > "$LOG"
JOBS="${JOBS:-$(nproc)}"

echo "building HG5585F-CT firmware with -j$JOBS"
if make -j"$JOBS" 2>&1 | tee -a "$LOG"; then
  echo "PARALLEL_BUILD_OK=True"
else
  echo "::warning::parallel build failed, retrying with -j1 V=s"
  if ! make -j1 V=s 2>&1 | tee -a "$LOG"; then
    echo "::group::BUILD FAILED - last 150 lines"
    tail -n 150 "$LOG"
    echo "::endgroup::"
    exit 1
  fi
fi

echo "=== bin/targets/airoha/an7581/ ==="
ls -lah bin/targets/airoha/an7581/ 2>&1 || true
ITB=$(ls bin/targets/airoha/an7581/*fiberhome_hg5585f-ct*squashfs-sysupgrade.itb 2>/dev/null | head -1)
[ -n "$ITB" ] || { echo "::error::未生成 fiberhome_hg5585f-ct sysupgrade.itb" >&2; exit 1; }

BUILD_TS="${BUILD_TS:-$(python3 -c 'from datetime import datetime, timezone, timedelta; print(datetime.now(timezone(timedelta(hours=8))).strftime("%Y%m%d-%H%M"))')}"
FW_NAME="ponwrt-airoha-an7581-fiberhome_hg5585f-ct-squashfs-sysupgrade-${BUILD_TS}.itb"
FW_STEM="${FW_NAME%.itb}"
cp "$ITB" "$WS/artifact/$FW_NAME"

# ---- 镜像负载断言（对解包后的 rootfs 目录）----
ROOTFS=$(ls -d build_dir/target-*/root-airoha* 2>/dev/null | head -1)
[ -n "$ROOTFS" ] && [ -d "$ROOTFS" ] \
  || { echo "::error::找不到 rootfs 目录用于镜像校验" >&2; exit 1; }
echo "=== verify rootfs: $ROOTFS ==="

for fw in en7581_npu_rv32.bin en7581_npu_data.bin en7581_MT7916_npu_rv32.bin en7581_MT7916_npu_data.bin; do
  [ -s "$ROOTFS/lib/firmware/airoha/$fw" ] \
    || { echo "::error::镜像缺 NPU/WiFi 加速固件 $fw" >&2; exit 1; }
  echo "  OK   firmware: $fw"
done
# NPU 固件 v6：256 KiB 且 0x3f53c 处为 TRY1 标记（retry-dedup）
python3 - "$ROOTFS/lib/firmware/airoha/en7581_MT7916_npu_rv32.bin" <<'PY' \
  || { echo "::error::MT7916 NPU 固件不是 v6（尺寸或 TRY1 标记不符）" >&2; exit 1; }
import sys
d = open(sys.argv[1], 'rb').read()
if len(d) != 0x40000 or d[0x3f53c:0x3f540] != b'TRY1':
    raise SystemExit(1)
PY
echo "  OK   MT7916 NPU firmware v6 (TRY1 retry-dedup)"

for k in openwrt-snapshots.pem immortalwrt-25.12.pem openwrt-25.12.pem; do
  [ -s "$ROOTFS/etc/apk/keys/$k" ] \
    || { echo "::error::镜像缺 apk 公钥 $k" >&2; exit 1; }
done
echo "  OK   apk keys"

DF="$ROOTFS/etc/apk/repositories.d/distfeeds.list"
grep -q 'mirrors.pku.edu.cn/immortalwrt' "$DF" \
  && grep -q 'mirrors.tuna.tsinghua.edu.cn/openwrt/releases/25.12.0' "$DF" \
  || { echo "::error::镜像缺国内双镜像源" >&2; exit 1; }
echo "  OK   国内双镜像源"

CG="$ROOTFS/bin/config_generate"
grep -q "zonename='Asia/Shanghai'" "$CG" \
  && grep -q "system.ntp.server='cn.ntp.org.cn'" "$CG" \
  || { echo "::error::镜像时区/NTP 基线缺失" >&2; exit 1; }
echo "  OK   时区 + 国内 NTP"

[ -d "$ROOTFS/www/luci-static/argon" ] \
  || { echo "::error::镜像缺 Argon 主题静态目录" >&2; exit 1; }
echo "  OK   Argon 主题"

[ -s "$ROOTFS/etc/uci-defaults/98-hg5585f-ct-lan-dhcp" ] \
  || { echo "::error::镜像缺 LAN/DHCPv4 首启脚本" >&2; exit 1; }
echo "  OK   LAN/DHCPv4 首启脚本"

# fitblk 由上游 CONFIG_MODULE_DEFAULT_fitblk=y 以 =m 编成 apk 模块（不直接烘进 rootfs）。
# apk 产物命名为 fitblk-<version>.apk，位于 bin/targets/.../packages 或 bin/packages 下。
FITBLK_APK=$(find bin -name 'fitblk*.apk' 2>/dev/null | head -1)
if [ -x "$ROOTFS/usr/sbin/fitblk" ]; then
  echo "  OK   fitblk (rootfs)"
elif [ -n "$FITBLK_APK" ]; then
  echo "  OK   fitblk apk: ${FITBLK_APK##*/}"
else
  echo "::error::未找到 FIT 升级工具 fitblk（rootfs 与 apk 产物均缺失）" >&2
  exit 1
fi

FW_SHA256=$(sha256sum "$WS/artifact/$FW_NAME" | cut -d' ' -f1)
{
  echo "FW_NAME=$FW_NAME"
  echo "FW_STEM=$FW_STEM"
  echo "FW_SHA256=$FW_SHA256"
} >> "$GITHUB_ENV"

echo "===== artifact ====="
ls -lh "$WS/artifact"
echo "SHA256=$FW_SHA256"

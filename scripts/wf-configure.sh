#!/bin/bash
# defconfig + 单机型裁剪 + 强制包/WiFi 加速硬断言；输出 Config-final.txt
# 用法：cd /mnt/build_wrt && bash "$GITHUB_WORKSPACE/scripts/wf-configure.sh" /mnt/build_wrt
set -euo pipefail
ROOT="${1:-/mnt/build_wrt}"
WS="${GITHUB_WORKSPACE:-$(cd "$(dirname "$0")/.." && pwd)}"
PROFILE="${PROFILE:-fiberhome_hg5585f-ct}"
cd "$ROOT"

# 缓存恢复后把源码 mtime 调旧、stamp 调新，让缓存里的工具链/包产物真正被复用
bash "$WS/scripts/wf-cache.sh" prepare "$ROOT"

[ -s configs/an7581.config ] \
  || { echo "::error::上游 configs/an7581.config 不存在" >&2; exit 1; }
[ -s "$WS/configs/hg5585f-ct.config" ] \
  || { echo "::error::本仓 configs/hg5585f-ct.config 不存在" >&2; exit 1; }

apply_config_sources() {
  cp configs/an7581.config .config
  # 裁剪为唯一设备：关闭上游全量配置中的所有 an7581 设备，再只打开目标板
  sed -i -E "s/^CONFIG_TARGET_DEVICE_airoha_an7581_DEVICE_([^=]+)=y\$/# CONFIG_TARGET_DEVICE_airoha_an7581_DEVICE_\1 is not set/" .config
  echo "CONFIG_TARGET_DEVICE_airoha_an7581_DEVICE_${PROFILE}=y" >> .config
  cat "$WS/configs/hg5585f-ct.config" >> .config
}

echo "STEP: defconfig"
apply_config_sources
make defconfig

echo "STEP: re-assert required packages"
PKGS=()
while IFS= read -r sym; do
  sym="${sym%%#*}"
  [ -n "$sym" ] && PKGS+=("$sym")
done < "$WS/packages-required.txt"
if [ "${ENABLE_XXMESH:-true}" = 'true' ]; then
  for sym in zmeshd zmeshd-ir zmesh-ctl \
             zmesh-mod-aimesh zmesh-mod-easymesh zmesh-mod-owrt-ubus \
             zmesh-mod-tplink-tpds zmesh-mod-xxeasymesh zmesh-mod-zmesh-ext \
             zmesh-mod-zml2 zmesh-mod-zte-oem \
             luci-app-zmesh luci-i18n-zmesh-zh-cn; do
    PKGS+=("$sym")
  done
fi
for sym in "${PKGS[@]}"; do
  if ! grep -q "^CONFIG_PACKAGE_${sym}=y$" .config; then
    sed -i "/^# CONFIG_PACKAGE_${sym} is not set$/d; /^CONFIG_PACKAGE_${sym}=/d" .config
    echo "CONFIG_PACKAGE_${sym}=y" >> .config
    echo "  re-asserted $sym"
  fi
done
make defconfig

echo "STEP: assert single device profile"
grep -q "^CONFIG_TARGET_DEVICE_airoha_an7581_DEVICE_${PROFILE}=y$" .config \
  || { echo "::error::profile $PROFILE 未启用" >&2; exit 1; }
DEV_COUNT=$(grep -c '^CONFIG_TARGET_DEVICE_airoha_an7581_DEVICE_.*=y$' .config || true)
[ "$DEV_COUNT" -eq 1 ] \
  || { echo "::error::单机型构建只允许 1 个设备，实际 $DEV_COUNT 个" >&2; exit 1; }
echo "  OK   single profile: $PROFILE"

echo "STEP: assert required packages"
for sym in "${PKGS[@]}"; do
  grep -q "^CONFIG_PACKAGE_${sym}=y$" .config \
    || { echo "::error::defconfig 后丢失强制包 $sym（检查 feeds 或注入是否成功）" >&2; exit 1; }
done
echo "  OK   ${#PKGS[@]} required packages enabled"

echo "STEP: assert WiFi offload and conflict guards"
grep -q '^CONFIG_PACKAGE_airoha-en7581-mt7916-npu-firmware=y$' .config \
  || { echo "::error::MT7916 NPU 固件未启用（WiFi 加速缺失）" >&2; exit 1; }
for opt in AIROHA_MT7916_TDMA_LENGTH_GUARD AIROHA_MT7916_PIPELINE_ORDER \
           AIROHA_MT7916_TDMA_ENQUEUE_LOCK AIROHA_MT7916_TDMA_RETRY_DEDUP; do
  grep -q "^CONFIG_${opt}=y$" .config \
    || { echo "::error::${opt} 未启用（MT7916 NPU 固件 v6 需要）" >&2; exit 1; }
done
grep -q '^CONFIG_PACKAGE_airoha-en7581-npu-firmware=y$' .config \
  || { echo "::error::EN7581 NPU 固件未启用" >&2; exit 1; }
! grep -q '^CONFIG_PACKAGE_airoha-en7581-mt7996-npu-firmware=y$' .config \
  || { echo "::error::MT7996 NPU 固件与 MT7916 冲突" >&2; exit 1; }
! grep -q '^CONFIG_PACKAGE_kmod-airoha-en7572=y$' .config \
  || { echo "::error::HG5585F-CT 使用分页式 BOSA，不应启用 en7572" >&2; exit 1; }
grep -q "zonename='Asia/Shanghai'" package/base-files/files/bin/config_generate \
  || { echo "::error::时区未设为 Asia/Shanghai" >&2; exit 1; }
echo "  OK   WED/MT7916 NPU offload + 冲突守卫 + 时区通过"

cp .config "$WS/Config-final.txt"
echo "  OK   Config-final.txt 已生成"

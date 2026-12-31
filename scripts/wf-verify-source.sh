#!/bin/bash
# 源码静态护栏：确认上游包含 HG5585F-CT 板级定义及 WED / MT7916 NPU WiFi 加速
# 用法：cd /mnt/build_wrt && bash scripts/wf-verify-source.sh /mnt/build_wrt
set -euo pipefail
ROOT="${1:-$(pwd)}"
cd "$ROOT"

echo "STEP: verify HG5585F-CT board definition and WiFi offload baseline"

must_file() {
  [ -s "$1" ] || { echo "::error::上游缺少必需文件: $1" >&2; exit 1; }
  echo "  OK   $1"
}

must_grep() {
  grep -qF "$2" "$1" || { echo "::error::$1 缺少关键内容: $2" >&2; exit 1; }
  echo "  OK   $1 <- $2"
}

must_file target/linux/airoha/dts/an7581-fiberhome-hg5585f-ct.dts
must_file target/linux/airoha/dts/an7581-fiberhome-hg5585f-ct-common.dtsi
must_file target/linux/airoha/dts/an7581-mt7916-npu.dtsi
must_file package/firmware/airoha-en7581-mt7916-npu-firmware/Makefile
must_grep target/linux/airoha/image/an7581.mk 'define Device/fiberhome_hg5585f-ct'
must_grep target/linux/airoha/dts/an7581-mt7916-npu.dtsi 'airoha,npu-mt7916-rx'
must_grep target/linux/airoha/dts/an7581-mt7916-npu.dtsi 'airoha,wed = <&wed0>, <&wed1>'
must_grep target/linux/airoha/an7581/config-6.18 'CONFIG_NET_AIROHA_SOC_WED=y'

# 上游 commit 181100b182 (#140) 引入的 WED / MT7916 NPU / intra-BSS PPE 补丁
for p in \
  990-01-net-ethernet-share-mtk-wed-ops-and-private-header.patch \
  990-02-net-airoha-add-AN7581-WED-support.patch \
  992-net-airoha-wed-fix-6.18.60-adaptations.patch \
  993-net-airoha-npu-wlan-offload-compat.patch \
  994-net-airoha-npu-mt7916-98k-rx-compat.patch \
  996-net-airoha-fix-an7581-wlan-rx-ppe-fastpath-and-qdma-cngst.patch \
  998-10-net-airoha-add-direct-intra-bss-ppe-offload.patch; do
  must_file "target/linux/airoha/patches-6.18/$p"
done

must_grep feeds.conf.default 'src-git pon_drivers '
must_grep feeds.conf.default 'src-git pon_userspace '
echo "SOURCE_BASELINE_OK=True"

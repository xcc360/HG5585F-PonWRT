#!/bin/bash
# 拉取上游 pbs05/ponwrt 源码到 $BUILD_ROOT（支持分支名或 40 位 SHA）
# 用法：bash scripts/wf-clone-source.sh /mnt/build_wrt [ref|40位SHA]
set -euo pipefail
ROOT="${1:-/mnt/build_wrt}"
REF="${2:-}"
REPO_URL="${UPSTREAM_REPO:-https://github.com/pbs05/ponwrt.git}"

mkdir -p "$ROOT"
cd "$ROOT"

if [ -n "$REF" ] && [[ "$REF" =~ ^[0-9a-fA-F]{40}$ ]]; then
  echo "STEP: fetch upstream commit $REF"
  if [ ! -d .git ]; then
    git init -q
    git remote add origin "$REPO_URL"
  fi
  git fetch -q --depth 1 origin "$REF"
  git checkout -q FETCH_HEAD
else
  echo "STEP: clone upstream ${REF:-rolling HEAD}"
  # 缓存恢复在 clone 之后，此时 ROOT 应为空目录；先清理任何残留以保证 clone 成功
  find "$ROOT" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
  if [ -n "$REF" ]; then
    git clone -q --depth 1 -b "$REF" "$REPO_URL" "$ROOT"
  else
    git clone -q --depth 1 "$REPO_URL" "$ROOT"
  fi
  cd "$ROOT"
fi

HASH=$(git rev-parse HEAD)
[ "${#HASH}" -eq 40 ] || { echo "::error::SOURCE_HASH invalid" >&2; exit 1; }
echo "SOURCE_HASH=$HASH" >> "${GITHUB_ENV:-/dev/null}"
echo "  OK   upstream pbs05/ponwrt @$HASH"

# 源码护栏：确认上游保留 HG5585F-CT 板级定义与 WED/MT7916 NPU WiFi 加速
echo "STEP: verify board definition & WiFi offload baseline"
for f in \
  target/linux/airoha/dts/an7581-fiberhome-hg5585f-ct.dts \
  target/linux/airoha/dts/an7581-fiberhome-hg5585f-ct-common.dtsi \
  target/linux/airoha/dts/an7581-mt7916-npu.dtsi \
  package/firmware/airoha-en7581-mt7916-npu-firmware/Makefile \
  target/linux/airoha/patches-6.18/990-02-net-airoha-add-AN7581-WED-support.patch \
  target/linux/airoha/patches-6.18/994-net-airoha-npu-mt7916-98k-rx-compat.patch \
  target/linux/airoha/patches-6.18/998-10-net-airoha-add-direct-intra-bss-ppe-offload.patch; do
  [ -s "$f" ] || { echo "::error::上游缺少必需文件: $f" >&2; exit 1; }
done
grep -qF 'define Device/fiberhome_hg5585f-ct' target/linux/airoha/image/an7581.mk \
  || { echo "::error::上游缺 fiberhome_hg5585f-ct 板级定义" >&2; exit 1; }
grep -qF 'airoha,wed = <&wed0>, <&wed1>' target/linux/airoha/dts/an7581-mt7916-npu.dtsi \
  || { echo "::error::上游缺 WED0/WED1 定义" >&2; exit 1; }
echo "  OK   WED/MT7916 NPU offload baseline"

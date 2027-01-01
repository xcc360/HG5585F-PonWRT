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

# 叠加 MT7916 RX 重传修复（NPU 固件 v6 / TRY1）：固定 Enceka wifi/pbs05-retry-fixes 的 5 个提交
# 依次为：内核补丁 999-05（暴露 TRY1 generation 表）、mt76 补丁 144/146/147 + patches-airoha、
#        NPU 固件 v6（tdma_retry 去重过滤器，编译期需 riscv64-unknown-elf 工具链）
echo "STEP: apply MT7916 retry fixes (NPU firmware v6)"
for sha in \
  4e41b0a05192236d7dcc825b0d75186864e6b74e \
  57bd0b4cb1be5f95c0cbba590a3cba7afc2dee5e \
  5cbd910040f503cddb7f039f7c6bf1daf268967a \
  5ffe2160e85c0e352afd78edfc58e2749cf6019e \
  297db83b4a7f85728a8100dd54cf4d7afb52a9e5; do
  curl -fsSL --retry 3 --max-time 120 \
    "https://github.com/Enceka/ponwrt/commit/${sha}.patch" -o "/tmp/retry-${sha}.patch"
  git apply --whitespace=nowarn \
    --exclude=README.md --exclude=README_zh.md --exclude=.github/workflows/release.yml \
    "/tmp/retry-${sha}.patch"
done
# 上游已有 999-04（QDMA TX irq marker），本提交顺延为 999-05 避免重号
mv target/linux/airoha/patches-6.18/999-04-net-airoha-expose-mt7916-retry-generations.patch \
   target/linux/airoha/patches-6.18/999-05-net-airoha-expose-mt7916-retry-generations.patch
grep -q '^PKG_RELEASE:=6$' package/firmware/airoha-en7581-mt7916-npu-firmware/Makefile \
  && [ -s package/firmware/airoha-en7581-mt7916-npu-firmware/tools/tdma_retry.py ] \
  && [ -s target/linux/airoha/patches-6.18/999-05-net-airoha-expose-mt7916-retry-generations.patch ] \
  || { echo "::error::MT7916 retry-fix / NPU 固件 v6 叠加不完整" >&2; exit 1; }
command -v riscv64-unknown-elf-gcc >/dev/null \
  || { echo "::error::缺少 riscv64-unknown-elf-gcc（NPU 固件 v6 编译需要）" >&2; exit 1; }
# 叠加层内容哈希：供 wf-cache.sh 纳入 pkg 缓存键，避免复用未叠加的旧 target 缓存
OVERLAY_HASH=$( { git diff HEAD; git ls-files --others --exclude-standard -z | xargs -0 -r sha256sum; } | sha256sum | awk '{print $1}' )
echo "OVERLAY_HASH=$OVERLAY_HASH" >> "${GITHUB_ENV:-/dev/null}"
echo "  OK   retry fixes applied (NPU firmware v6, overlay ${OVERLAY_HASH:0:12})"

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

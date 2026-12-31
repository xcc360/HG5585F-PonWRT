#!/bin/bash
# 生成 Release 正文（含 SHA256、上游 commit、WiFi 加速与刷机提醒）
# 用法：bash scripts/wf-release-body.sh release.txt
set -euo pipefail
OUT="${1:-release.txt}"
{
  echo "## FiberHome HG5585F-CT PonWrt（单机型自用）"
  echo
  echo "- 源码上游：\`pbs05/ponwrt\` @ \`${SOURCE_HASH:-HEAD}\`"
  echo "- 目标设备：\`fiberhome_hg5585f-ct\`（AN7581 / aarch64_cortex-a53）"
  echo "- 固件文件：\`${FW_NAME:-}\`"
  echo "- SHA256：\`${FW_SHA256:-}\`"
  echo "- 构建时间：$(TZ=Asia/Shanghai date '+%Y-%m-%d %H:%M CST')"
  echo
  echo "### WiFi 加速"
  echo "上游 WED + MT7916 98K RX-only NPU 硬件卸载与 intra-BSS PPE offload，"
  echo "内置 \`airoha-en7581-mt7916-npu-firmware\` / \`airoha-en7581-npu-firmware\`，"
  echo "启动后 \`dmesg | grep -iE 'wed|npu|mt7916'\` 可确认。"
  echo
  echo "### 刷机提醒"
  echo "- 仅适用于 HG5585F-CT；刷写前备份原厂 \`factory\` 分区（校准/身份数据）。"
  echo "- 若 \`xxxpush/xxmesh\` 已集成，其默认 \`enabled=0\`，不接管预置 WiFi。"
  echo "- 国内镜像源只提供用户态包；\`kmod-*\` 必须与同批固件一致。"
} > "$OUT"
echo "  OK   release body -> $OUT"

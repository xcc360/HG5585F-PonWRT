#!/bin/bash
# 注入 HG5585F-CT 专属的 AN7581 NPU LuCI 状态页（package/custom）
# 来源：luanmuc/luci-app-airoha-npu（Enceka 编译模板采用，自带 zh_Hans 翻译）
# 同时提供 luci-i18n-airoha-npu-zh-cn；po 需改名以匹配 LUCI_BASENAME=airoha-npu。
# 用法：bash scripts/wf-add-custom-packages.sh /mnt/build_wrt
set -euo pipefail
ROOT="${1:-/mnt/build_wrt}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "STEP: clone luanmuc/luci-app-airoha-npu"
git clone -q --depth 1 -b main https://github.com/luanmuc/luci-app-airoha-npu.git "$TMP/luci-app-airoha-npu" \
  || { echo "::error::luci-app-airoha-npu clone 失败" >&2; exit 1; }
[ -f "$TMP/luci-app-airoha-npu/Makefile" ] \
  || { echo "::error::luci-app-airoha-npu 缺 Makefile" >&2; exit 1; }

PODIR="$TMP/luci-app-airoha-npu/po"
if [ -f "$PODIR/zh_Hans/luci-app-airoha-npu.po" ]; then
  grep -q '^"Language:' "$PODIR/zh_Hans/luci-app-airoha-npu.po" || \
    sed -i 's/^msgstr ""$/msgstr ""\n"Language: zh_Hans\\n"/' "$PODIR/zh_Hans/luci-app-airoha-npu.po"
  mv "$PODIR/zh_Hans/luci-app-airoha-npu.po" "$PODIR/zh_Hans/airoha-npu.po"
  echo "  OK   po 改名: luci-app-airoha-npu.po -> airoha-npu.po"
fi

mkdir -p "$ROOT/package/custom"
rm -rf "$ROOT/package/custom/luci-app-airoha-npu"
cp -a "$TMP/luci-app-airoha-npu" "$ROOT/package/custom/luci-app-airoha-npu"
[ -f "$ROOT/package/custom/luci-app-airoha-npu/Makefile" ] \
  || { echo "::error::注入 package/custom/luci-app-airoha-npu 失败" >&2; exit 1; }
echo "  OK   package/custom/luci-app-airoha-npu 就绪"

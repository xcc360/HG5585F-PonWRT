# HG5585F-CT PonWrt 云编译（单机型自用）

本仓库只存放 **GitHub Actions 编译资产与 workflow**，不存 OpenWrt 源码。构建时拉取上游源码，并在编译期注入本仓的板级配置、个性化脚本与首启文件。

- **目标设备**：烽火 FiberHome HG5585F-CT（AN7581 / `aarch64_cortex-a53` / `fiberhome_hg5585f-ct`），仅此一个机型。
- **源码上游**：[pbs05/ponwrt](https://github.com/pbs05/ponwrt)（ImmortalWrt + Airoha AN758x PON，滚动 HEAD，可按 ref/SHA 复现）。
- **CI 结构参考**：[P3TERX/Actions-OpenWrt](https://github.com/P3TERX/Actions-OpenWrt)、[xcc360/PT1570-R10-Actions](https://github.com/xcc360/PT1570-R10-Actions)（集中 env + `diy-part1.sh` / `diy-part2.sh` 两段钩子 + 配置/包清单/断言分离）。
- **板级配置与 5G 默认值参考**：[Enceka/Actions-OpenWrt-AN758X](https://github.com/Enceka/Actions-OpenWrt-AN758X)（`configs/fiberhome_hg5585f-ct.config`、`96-wifi-5g-cn`）。

## WiFi 加速（与在用固件一致）

上游 `pbs05/ponwrt` 已包含 commit `181100b182`（#140）引入的完整 MT7916D 卸载链：
- 内核 6.18 WED 补丁 `990-01/02`、`992`、`993`、`994`、`996`；
- `998-10/11/12` intra-BSS PPE offload（IPv4/IPv6/UDP）；
- `target/linux/airoha/dts/an7581-mt7916-npu.dtsi`（WED0/WED1、MT7916 98K RX-only NPU）；
- `package/firmware/airoha-en7581-mt7916-npu-firmware`。

本仓在 `configs/hg5585f-ct.config` 中额外打开 `airoha-en7581-mt7916-npu-firmware=y`（上游全量配置默认未选），并配合 `airoha-en7581-npu-firmware`、`kmod-mt7915e`、`wpad-openssl`、`kmod-nft-offload` 等。开机后可用 `dmesg | grep -iE 'wed|npu|mt7916'` 验证 WED 与 NPU 初始化。

## 构建方式

1. 打开 Actions → **Build HG5585F-CT PonWrt** → `Run workflow`。
2. 建议先以默认 `test_only=true` 跑一次，检查源码护栏、资产注入与 defconfig，并下载 `Config-final.txt`。
3. 确认无误后把 `test_only` 置 `false` 正式出包；需要自动发布则同时打开 `create_release`。

| 输入 | 说明 |
|---|---|
| `source_ref` | 留空拉 `pbs05/ponwrt` 滚动 HEAD；填分支名或 40 位 SHA 用于复现/回退 |
| `enable_xxmesh` | 是否集成 `xxxpush/xxmesh`（默认 `true`；zmesh 默认 `enabled=0`，不接管预置 WiFi） |
| `xxmesh_ref` | 留空拉 `xxxpush/xxmesh@main` HEAD；可填 ref 或 SHA |
| `test_only` | 默认 `true`，只做注入与配置校验，不编译 |
| `create_release` | 正式出包后发布 GitHub Release |

产物：`ponwrt-airoha-an7581-fiberhome_hg5585f-ct-squashfs-sysupgrade-<YYYYMMDD-HHMM>.itb`，Release 正文附 SHA256。

## 目录结构

```
.github/workflows/build-hg5585f-ct.yml   唯一构建入口
configs/hg5585f-ct.config                单机型差异配置（叠加在上游 configs/an7581.config 之上）
packages-required.txt                    强制包清单（defconfig 后逐项断言）
scripts/
  diy-part1.sh                           feeds 更新前钩子
  diy-part2.sh                           feeds 安装后资产注入
  apply-system.sh                        时区/NTP/LAN/apk 公钥/国内源/uci-defaults
  wf-add-custom-packages.sh              注入 luanmuc/luci-app-airoha-npu（含 zh-cn PO 改名）
  wf-add-xxmesh.sh                       可选注入 xxxpush/xxmesh
  wf-install-deps.sh                     编译依赖（apt 失败自动切清华源）
  wf-clone-source.sh                     拉取上游（支持分支或 SHA）
  wf-verify-source.sh                    源码护栏（WED/NPU 补丁、DTS、profile）
  wf-feeds-update.sh / wf-feeds.sh       feeds update/install + 权限归一化
  wf-configure.sh                        单机型裁剪 + defconfig + 强制包断言
  wf-build.sh                            make + 镜像负载断言 + SHA256
  wf-cache.sh                            缓存键/增量准备/过期缓存清理
  wf-release-body.sh                     Release 正文
  apk-keys/                              apk 公钥（单一副本）
files/etc/uci-defaults/                  首启 LAN/DHCPv4、USB 自动挂载、5G CN/HE160
```

## 修改速查

| 想改什么 | 改哪里 |
|---|---|
| 预装软件包 / 内核选项 | `configs/hg5585f-ct.config` + `packages-required.txt` |
| 首启默认配置（LAN/DHCP/USB/WiFi） | `files/etc/uci-defaults/` |
| 时区/NTP/apk 公钥/软件源 | `scripts/apply-system.sh` + `scripts/apk-keys/` |
| 额外第三方包 | `scripts/wf-add-custom-packages.sh` |
| 缓存键与并行度 | `scripts/wf-cache.sh` |

## 刷机与软件源提醒

- 仅适配 **HG5585F-CT**。刷写前务必备份原厂 `factory` 分区（校准与身份数据）；PonWrt 的 UBI 布局与 Web 恢复依赖 [AN758x U-Boot](https://github.com/pbs05/uboot-an758x)。
- 固件内置国内双镜像源（北大 ImmortalWrt 25.12-SNAPSHOT + 清华 OpenWrt 25.12.0），仅用于安装用户态包；`kmod-*` 与内核 ABI 绑定，必须使用同批固件内 packages。
- 在用固件中的 `airoha-npu-audit`、`luci-app-airoha-npu` 等来自 Enceka 自定义包；本仓默认集成 `luci-app-airoha-npu`，`airoha-npu-audit` 可在刷机后按需单独安装 apk。

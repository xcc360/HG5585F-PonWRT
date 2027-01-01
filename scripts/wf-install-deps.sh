#!/bin/bash
# 安装 OpenWrt/ImmortalWrt 编译依赖（apt 偶发 503 时自动切清华源重试）
set -e

PKGS="asciidoc autoconf automake autopoint binutils bison build-essential \
  bzip2 ccache clang cmake cpio curl device-tree-compiler flex gawk \
  gettext git gcc-riscv64-unknown-elf binutils-riscv64-unknown-elf g++-multilib gcc-multilib gperf help2man intltool \
  libelf-dev libglib2.0-dev libgmp3-dev libltdl-dev libmpc-dev \
  libmpfr-dev libncurses-dev libpython3-dev libreadline-dev libssl-dev \
  libtool libyaml-dev lld llvm ninja-build p7zip-full patch pkgconf \
  python3 python3-docutils python3-pip python3-ply python3-pyelftools \
  qemu-utils re2c rsync scons squashfs-tools subversion swig texinfo \
  uglifyjs unzip wget xmlto xxd zlib1g-dev zstd"

APT_OPTS="-o Acquire::Retries=5 -o Acquire::http::Timeout=30 -o Acquire::https::Timeout=30"

install_once() {
  sudo apt-get update -yqq || return 1
  sudo apt-get install -y --no-install-recommends $APT_OPTS $PKGS
}

if ! install_once; then
  echo "::warning::默认 apt 源失败，切换清华镜像重试"
  for f in /etc/apt/sources.list /etc/apt/sources.list.d/ubuntu.sources; do
    [ -f "$f" ] || continue
    sudo sed -i \
      -e 's|http://archive.ubuntu.com/ubuntu|https://mirrors.tuna.tsinghua.edu.cn/ubuntu|g' \
      -e 's|http://security.ubuntu.com/ubuntu|https://mirrors.tuna.tsinghua.edu.cn/ubuntu|g' \
      -e 's|http://us-west-2.ec2.archive.ubuntu.com/ubuntu|https://mirrors.tuna.tsinghua.edu.cn/ubuntu|g' \
      -e 's|https://security.ubuntu.com/ubuntu|https://mirrors.tuna.tsinghua.edu.cn/ubuntu|g' \
      "$f"
  done
  install_once
fi
# airoha-ponctl / airoha-pon-daemons 由 runner 自带 rustup stable 工具链编译，
# 必须补上 aarch64-unknown-linux-musl 标准库，否则 cargo 报 E0463 (can't find crate for `core`)。
command -v rustup >/dev/null || { echo "::error::runner 缺少 rustup" >&2; exit 1; }
rustup target add aarch64-unknown-linux-musl
rustup target list --installed | grep -qx aarch64-unknown-linux-musl \
  || { echo "::error::rust target aarch64-unknown-linux-musl 安装失败" >&2; exit 1; }

# MT7916 NPU 固件 v6 的 TDMA 重传过滤器在编译期用 RV32 裸机工具链生成代码
for t in riscv64-unknown-elf-gcc riscv64-unknown-elf-nm riscv64-unknown-elf-objcopy; do
  command -v "$t" >/dev/null || { echo "::error::缺少 $t（NPU 固件 v6 编译需要）" >&2; exit 1; }
done

echo "  OK   编译依赖安装完成（含 rust aarch64 musl target 与 riscv64 裸机工具链）"

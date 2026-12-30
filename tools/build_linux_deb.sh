#!/usr/bin/env bash
# Linux (Ubuntu 22.04/24.04) 交叉编译 KZSA rootless deb 的一键脚本。
# 用法：THEOS=/path/to/theos bash tools/build_linux_deb.sh
#
# 工具链组合（arm64 + arm64e 双架构）：
#   - Theos 官方 Linux iOS toolchain 新版：clang-19.0.0git + Apple ld64-956.6 + ldid
#   - tools/linux_clang_wrapper.sh：关闭 modules、强制 ld64 + chained fixups
#   - tools/patch_arm64e_deb.py：补齐 arm64e ObjC PAC 认证指针并重签、重打包
# 不使用 LLVM ld64.lld / llvm-strip（bind info 不兼容 iOS dyld）；
# 不使用旧版 clang-11（旧 arm64e ABI，iOS 15+ 拒绝）。
# macOS/Xcode 环境无需本脚本，直接 make package FINALPACKAGE=1 即可。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
THEOS="${THEOS:-$HOME/theos}"
SDK_NAME="iPhoneOS16.5.sdk"
SCRATCH="${KZSA_BUILD_SCRATCH:-$ROOT/.linux-toolchain}"
ARCH="$(uname -m)"
TC_TAG="main-update_3-eabca92"
TOOLCHAIN_URL="https://github.com/L1ghtmann/llvm-project/releases/download/${TC_TAG}/iOSToolchain-${ARCH}.tar.xz"

mkdir -p "$SCRATCH"
cd "$ROOT"

echo "[1/7] 安装依赖"
sudo apt-get update -qq
sudo apt-get install -y -qq build-essential rsync curl git python3 libplist-utils

echo "[2/7] 准备 Theos"
if [ ! -f "$THEOS/makefiles/common.mk" ]; then
    git clone --depth 1 --recursive https://github.com/theos/theos.git "$THEOS"
fi

echo "[3/7] 安装官方 Linux iOS toolchain（clang-19 + Apple ld64-956.6）"
TB="$THEOS/toolchain/linux/iphone"
if [ ! -x "$TB/bin/ld" ] || ! "$TB/bin/ld" -v 2>&1 | grep -q 'ld64-956'; then
    [ -f "$SCRATCH/iOSToolchain-956.tar.xz" ] || curl -sSL --max-time 300 -o "$SCRATCH/iOSToolchain-956.tar.xz" "$TOOLCHAIN_URL"
    rm -rf "$SCRATCH/tc956"
    mkdir -p "$SCRATCH/tc956"
    tar -xJf "$SCRATCH/iOSToolchain-956.tar.xz" -C "$SCRATCH/tc956"
    rm -rf "$TB"
    mkdir -p "$THEOS/toolchain/linux"
    cp -R "$SCRATCH/tc956/linux/iphone" "$TB"
fi
"$TB/bin/clang" --version | head -1
"$TB/bin/ld" -v 2>&1 | head -2

echo "[4/7] 准备 iOS SDK ($SDK_NAME)"
if [ ! -d "$THEOS/sdks/$SDK_NAME" ]; then
    mkdir -p "$THEOS/sdks"
    if [ ! -d "$SCRATCH/sdks/$SDK_NAME" ]; then
        git clone --depth 1 --filter=blob:none --sparse https://github.com/theos/sdks.git "$SCRATCH/sdks"
        (cd "$SCRATCH/sdks" && git sparse-checkout set "$SDK_NAME")
    fi
    ln -sfn "$SCRATCH/sdks/$SDK_NAME" "$THEOS/sdks/$SDK_NAME"
fi

echo "[5/7] 补齐 libc++ __config_site（SDK 16.5 版本较旧，缺 hardening 宏）"
SITE="$THEOS/sdks/$SDK_NAME/usr/include/c++/v1/__config_site"
DST="$TB/include/c++/v1/__config_site"
if grep -q '_LIBCPP_HARDENING_MODE_DEFAULT' "$SITE"; then
    cp "$SITE" "$DST"
else
    cp "$SITE" "$DST"
    printf '\n#define _LIBCPP_HARDENING_MODE_DEFAULT 2\n' >> "$DST"
fi

echo "[6/7] 安装 clang 包装器（保留 clang-19 / clang++-19 本体）"
for c in clang clang++; do
    if [ ! -e "$TB/bin/$c-19" ]; then
        echo "missing $TB/bin/$c-19" >&2
        exit 1
    fi
    rm -f "$TB/bin/$c"
    cp "$ROOT/tools/linux_clang_wrapper.sh" "$TB/bin/$c"
    chmod 755 "$TB/bin/$c"
done

echo "[7/7] 编译打包 deb（arm64 + arm64e）并补齐 arm64e PAC"
chmod 755 layout/DEBIAN/postinst
export THEOS
export PATH="$TB/bin:$PATH"
make clean package FINALPACKAGE=1
DEB=$(ls packages/*.deb)
python3 tools/patch_arm64e_deb.py "$DEB"
echo "完成：$(ls -lh "$DEB")"

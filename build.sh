#!/bin/sh
# build.sh —— 本机/CI 一条命令出 deb
# 用法：THEOS=~/theos ./build.sh
#   需要：theos（含 iPhoneOS SDK）、ldid、dpkg-deb（rootless 打包用）
set -e

cd "$(dirname "$0")"

if [ -z "$THEOS" ]; then
    echo "✗ 请先指定 THEOS 环境变量，例如：THEOS=~/theos ./build.sh" >&2
    exit 1
fi

VER=$(head -n1 VERSION.txt | tr -d ' \r\n')
if [ -z "$VER" ]; then
    echo "✗ 读不到 VERSION.txt" >&2
    exit 1
fi
echo "== 编译 KZSA $VER =="

# 版本一致性（和 CI Validate 同一套规则，本地先挡一道）
set -f
cv=$(sed -n 's/^Version: //p' control | tr -d ' \r\n')
set +f
if [ "$cv" != "$VER" ]; then
    echo "✗ control 的 Version($cv) 和 VERSION.txt($VER) 不一致" >&2
    exit 1
fi
if ! grep -q "#define KZ_VER \"$VER\"" src/Common/KZTweakCommon.h; then
    echo "✗ KZTweakCommon.h 的 KZ_VER 不是 $VER" >&2
    exit 1
fi

python3 tests/check_prefs.py

make clean
make package FINALPACKAGE=1 DEBUG=0

DEB=$(ls -t packages/*.deb 2>/dev/null | head -n1)
if [ -z "$DEB" ]; then
    echo "✗ 没找到 packages/*.deb" >&2
    exit 1
fi
echo "== 产物：$DEB =="
md5sum "$DEB"

#!/bin/sh
# release.sh —— 打发布包（源码 zip + deb + 说明 → 一个总包）
# 用法：./release.sh packages/KZSA-2.9.11.deb [描述词]
#   描述词会出现在 deb 文件名里（例：KZSA-2.9.11-优化.deb）
set -e

# 2.9.11：先记住「调用时所在目录」和「脚本所在目录」。
# 旧写法在第 7 行 cd 之后才用 $1（相对路径已失效），第 36 行又用 $OLDPWD，
# 从别的目录执行 `sh /path/to/release.sh …` 时输出会跑到调用目录甚至不存在的路径，直接失败。
ORIG_PWD=$(pwd)
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
cd "$SCRIPT_DIR"

DEB="$1"
TAG="${2:-}"
# 参数是相对路径时，按「调用时所在目录」解析（不是脚本目录）
if [ -n "$DEB" ] && [ ! -f "$DEB" ] && [ -f "$ORIG_PWD/$DEB" ]; then
    DEB="$ORIG_PWD/$DEB"
fi
if [ -z "$DEB" ] || [ ! -f "$DEB" ]; then
    echo "用法：./release.sh <deb 路径> [描述词]" >&2
    exit 1
fi

VER=$(head -n1 VERSION.txt | tr -d ' \r\n')
OUT="$SCRIPT_DIR/release/KZSA-$VER"
rm -rf "$OUT"
mkdir -p "$OUT"

# 1) deb（改个好认的名字）
if [ -n "$TAG" ]; then
    deb_name="KZSA-$VER-$TAG.deb"
else
    deb_name="KZSA-$VER.deb"
fi
cp "$DEB" "$OUT/$deb_name"

# 2) 源码 zip（顶层目录 KZSA-<ver>，排除构建产物）
tmp=$(mktemp -d)
mkdir -p "$tmp/KZSA-$VER"
(cd "$SCRIPT_DIR" && tar -cf - \
    --exclude='./release' --exclude='./packages' --exclude='./.theos' \
    --exclude='./obj' --exclude='*.deb' --exclude='__pycache__' \
    --exclude='.git' .) | (cd "$tmp/KZSA-$VER" && tar -xf -)
(cd "$tmp" && zip -qr "$OUT/KZSA-$VER-源码.zip" "KZSA-$VER")
rm -rf "$tmp"

# 3) 说明
if [ -f "README-$VER.md" ]; then cp "README-$VER.md" "$OUT/"; fi

# 4) 总包
(cd "$OUT" && md5sum *.deb *.zip > md5.txt 2>/dev/null || md5sum * > md5.txt)
(cd "$SCRIPT_DIR/release" && zip -qr "KZSA-$VER-包.zip" "KZSA-$VER")

echo "== 完成 =="
ls -lh "$OUT"
md5sum "$SCRIPT_DIR/release/KZSA-$VER-包.zip"

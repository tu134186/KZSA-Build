#!/bin/sh
# 打 2.9.10 发布包：/var/minis/shared/kzsa/KZSA-2.9.10/
set -e
VER=2.9.10
SRC=/tmp/kz2910
OUT=/var/minis/shared/kzsa/KZSA-$VER
ART="$1"   # 下载下来的 artifact 目录

rm -rf "$OUT"; mkdir -p "$OUT"

# deb 改名
cp "$ART/$VER-KZSA.deb" "$OUT/KZSA-$VER-清理.deb"

# 源码 zip（顶层 KZSA-2.9.10）
TMP=$(mktemp -d)
mkdir -p "$TMP/KZSA-$VER"
(cd "$SRC" && tar -cf - --exclude='__pycache__' .) | (cd "$TMP/KZSA-$VER" && tar -xf -)
(cd "$TMP" && zip -qr "$OUT/KZSA-$VER-源码.zip" "KZSA-$VER")
rm -rf "$TMP"

cp "$SRC/README-$VER.md" "$OUT/"

# 校验 + 总包
(cd "$OUT" && md5sum *.deb *.zip > md5.txt && sha256sum *.deb *.zip > SHA256SUMS.txt)
(cd /var/minis/shared/kzsa && rm -f "KZSA-$VER-包.zip" && zip -qr "KZSA-$VER-包.zip" "KZSA-$VER")
cp "$ART/BUILD-VERIFICATION.txt" "$OUT/" 2>/dev/null || true
echo "== 完成 =="
ls -lh "$OUT"
md5sum "/var/minis/shared/kzsa/KZSA-$VER-包.zip"

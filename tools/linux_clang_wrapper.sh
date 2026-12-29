#!/usr/bin/env bash
# Linux 交叉编译 clang 包装器（安装为 $THEOS/toolchain/linux/iphone/bin/clang 与 clang++）。
#
# 工具链：Theos 官方 Linux iOS toolchain 新版（clang-19 + Apple ld64-956.6）。
# clang-19 原生生成 iOS arm64e 用户态 ABI v0 标记 (0x80000002)，无需手工补丁；
# 但开源 clang 生成的 __cfstring isa、__objc_data 类指针与全局 block isa 缺少 PAC 认证，
# 需在打包后运行 tools/patch_arm64e_deb.py 补齐（见 build_linux_deb.sh）。
#
# 本包装器只做三件事：
#   1) 关闭 clang modules（避免 SDK 与 toolchain libc++ 头混用冲突）
#   2) 链接时显式指向 Apple ld64-956.6 并允许 Substrate 运行时符号
#   3) 强制 -Wl,-fixup_chains，让 ld64 输出 LC_DYLD_CHAINED_FIXUPS（供 PAC 补丁处理）
set -euo pipefail

TB="$(cd "$(dirname "$0")" && pwd)"
REAL="$TB/$(basename "$0")-19"
is_compile=0
for a in "$@"; do [ "$a" = "-c" ] && is_compile=1; done

if [ "$is_compile" -eq 1 ]; then
    exec "$REAL" "$@" -fno-modules
else
    exec "$REAL" "$@" -fno-modules --ld-path="$TB/ld" -undefined dynamic_lookup -Wl,-fixup_chains
fi

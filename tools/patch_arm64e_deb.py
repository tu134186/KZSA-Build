#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""对 Theos 产出的 rootless deb 做 arm64e ObjC PAC 后处理并重签。

clang-19 / Apple ld64-956 生成的 arm64e slice 里，以下 ObjC 类指针缺少 PAC 认证：
__cfstring 的 isa、__DATA,__objc_data 中 class_t 的 isa/superclass/ro、
__DATA_CONST,__const 中 __NSConcreteGlobalBlock 的全局 block isa，本脚本以 Xcode 官方产物为基准对 deb 内所有 Mach-O 二进制补齐认证指针，
随后用 ldid 重签并重打包。

用法：python3 tools/patch_arm64e_deb.py <输入.deb> [输出.deb]
"""
import os
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import patch_arm64e


def find_bins(root):
    out = []
    for dirpath, _dirs, files in os.walk(root):
        for fn in files:
            if fn.endswith(".dylib") or fn == "KZPrefs":
                out.append(os.path.join(dirpath, fn))
    return sorted(out)


def main():
    if len(sys.argv) < 2:
        print("usage: patch_arm64e_deb.py <input.deb> [output.deb]")
        return 2
    src = os.path.abspath(sys.argv[1])
    dst = os.path.abspath(sys.argv[2]) if len(sys.argv) > 2 else src
    ldid = os.environ.get("LDID") or shutil.which("ldid")
    if not ldid:
        theos = os.environ.get("THEOS", os.path.expanduser("~/theos"))
        cand = os.path.join(theos, "toolchain/linux/iphone/bin/ldid")
        if os.path.isfile(cand):
            ldid = cand
    if not ldid:
        raise RuntimeError("ldid not found; set THEOS or LDID")

    with tempfile.TemporaryDirectory(prefix="kzsa_pac_") as td:
        root = os.path.join(td, "root")
        subprocess.run(["dpkg-deb", "-x", src, root], check=True)
        debian = os.path.join(root, "DEBIAN")
        os.makedirs(debian, exist_ok=True)
        ctrl = os.path.join(td, "control.tar")
        with open(ctrl, "wb") as f:
            subprocess.run(["dpkg-deb", "--ctrl-tarfile", src], stdout=f, check=True)
        subprocess.run(["tar", "-xf", ctrl, "-C", debian], check=True)
        postinst = os.path.join(debian, "postinst")
        if os.path.exists(postinst):
            os.chmod(postinst, 0o755)

        for path in find_bins(root):
            print("[PAC]", os.path.basename(path))
            patch_arm64e.main(path)
            os.chmod(path, 0o755)
            subprocess.run([ldid, "-S", path], check=True)

        if os.path.exists(dst):
            os.remove(dst)
        subprocess.run(["dpkg-deb", "-b", "--root-owner-group", root, dst], check=True)
    print("[OK]", dst)
    return 0


if __name__ == "__main__":
    sys.exit(main())

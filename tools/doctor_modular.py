#!/usr/bin/env python3
"""KZSA 模块化工程只读体检（Python 3.8+ 标准库；不编译、不安装、不修改文件）。

适配自 axs-ios-tweaks/scripts/doctor.py：
  保留前缀/本地 import/plist/命名空间/版本一致性/工具链环境检查风格；
  新增 KZSA 模块化契约检查（注册表五件套、独立偏好域、tag 区间、设置页与 CI）。
"""
import argparse
import os
import plistlib
import re
import shutil
import sys
from pathlib import Path

TOKEN = re.compile(r"__[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)*__")
MOD_TAG_BASE = 0x4B70
RESERVED_TAGS = (0x4B5A, 0x4B5D, 0x4B60)
POLLUTING_DOMAIN = "com.abgg332.driftisland"
API_FUNCS = ("Install", "Tick", "Reapply", "Uninstall", "Enabled")


def check_project(project):
    project = Path(project)
    out = []

    def report(level, msg):
        out.append((level, msg))

    if any(c.isspace() for c in str(project.resolve())):
        report("ERROR", "Theos project path contains whitespace")

    required = [
        "Makefile", "control", "VERSION.txt", "KZSA.plist",
        "src/Common/KZTweakCommon.h", "src/Common/KZCommon.mm",
        "src/Core/Tweak.xm", "src/Core/KZModuleRegistry.h", "src/Core/KZModuleRegistry.mm",
        "KZPrefs/Makefile", "KZPrefs/UI/KZSubPage.mm", "KZPrefs/Resources/Root.plist",
        "KZPrefs/Resources/Info.plist", "layout/DEBIAN/postinst",
        "tests/check_prefs.py", ".github/workflows/build-deb.yml",
    ]
    for rel in required:
        if not (project / rel).is_file():
            report("ERROR", "Missing " + rel)

    # 版本三处一致（沿用 Axs doctor 的版本核对思路，替换成 KZSA 的 CI 规则）
    control = {}
    for line in (project / "control").read_text(encoding="utf-8").splitlines():
        if line and not line[0].isspace() and ":" in line:
            k, v = line.split(":", 1)
            control[k] = v.strip()
    ver = control.get("Version", "")
    txt_ver = (project / "VERSION.txt").read_text(encoding="utf-8").strip()
    common = (project / "src/Common/KZTweakCommon.h").read_text(encoding="utf-8")
    info = plistlib.loads((project / "KZPrefs/Resources/Info.plist").read_bytes())
    if ver != txt_ver:
        report("ERROR", "control Version differs from VERSION.txt")
    if '#define KZ_VER "{}"'.format(ver) not in common:
        report("ERROR", "KZTweakCommon.h KZ_VER differs from control")
    if info.get("CFBundleIdentifier") != "com.minis.kzsa":
        report("ERROR", "KZPrefs CFBundleIdentifier must be com.minis.kzsa")
    for k in ("CFBundleShortVersionString", "CFBundleVersion"):
        if info.get(k) != ver:
            report("ERROR", "KZPrefs Info.plist {} differs from control".format(k))

    # 全局扫描：UTF-8 / BOM / 模板占位符 / plist 合法性 / 本地 import
    plists = {}
    for path in project.rglob("*"):
        if not path.is_file() or any(p in {".theos", "packages", ".git"} for p in path.relative_to(project).parts):
            continue
        rel = path.relative_to(project).as_posix()
        if path.suffix not in {".m", ".mm", ".h", ".xm", ".plist", ".mk", ".sh", ".json", ".yml", ".yaml"} \
                and path.name not in {"Makefile", "control"}:
            continue
        raw = path.read_bytes()
        if raw.startswith(b"\xef\xbb\xbf"):
            report("ERROR", rel + ": UTF-8 BOM")
        try:
            text = raw.decode("utf-8")
        except UnicodeError as e:
            report("ERROR", rel + ": " + str(e))
            continue
        if TOKEN.search(text) and not rel.startswith("src/Vendor/DriftIsland/"):
            # 逐字原码（DriftIsland Tweak.mm）里本来就带 __VA_ARGS__ 之类，不是模板残留
            report("ERROR", rel + ": unresolved template token")
        if path.suffix == ".sh" and b"\r\n" in raw:
            report("ERROR", rel + ": shell script requires LF line endings")
        if path.suffix == ".plist":
            # Theos 过滤器 plist 允许 OpenStep 旧格式（{ Filter = { ... }; }）
            if not text.lstrip().startswith("{"):
                try:
                    plists[rel] = plistlib.loads(raw)
                except Exception as e:
                    report("ERROR", rel + ": invalid plist: " + str(e))
        if path.suffix not in {".m", ".mm", ".h", ".xm"}:
            continue
        for inc in re.findall(r'^\s*#import\s+"([^"]+)"', text, re.M):
            cands = [path.parent / inc, project / "src" / inc, project / "src/Common" / inc,
                     project / "KZPrefs/Common" / inc, project / "KZPrefs/Zip" / inc,
                     project / "KZPrefs/UI" / inc, project / "KZPrefs/Lists" / inc,
                     project / "KZPrefs/Diag" / inc]
            if not any(c.is_file() for c in cands):
                report("ERROR", rel + ": missing local import " + inc)

    # 注册表与模块契约
    reg = (project / "src/Core/KZModuleRegistry.mm").read_text(encoding="utf-8")
    table = reg.split("kKZModules[] = {", 1)[-1].split("};", 1)[0] if "kKZModules[] = {" in reg else ""
    rows = re.findall(r'\{\s*"([A-Za-z0-9]+)",\s*([^}]+)\}', table)
    if not rows:
        report("ERROR", "KZModuleRegistry: no modules registered")
    for mod_name, row in rows:
        api = "KZ" + mod_name
        mod_dir = project / "src" / "Modules" / api
        api_h = mod_dir / (api + "API.h")
        if not api_h.is_file():
            report("ERROR", "{}: missing {}".format(mod_name, api_h.relative_to(project)))
            continue
        api_text = api_h.read_text(encoding="utf-8")
        for fn in API_FUNCS:
            if (api + fn) not in api_text:
                report("ERROR", "{}: API.h missing {}{}".format(mod_name, api, fn))
            if (api + fn) not in row:
                report("ERROR", "{}: registry row missing {} {}".format(mod_name, api, fn))
        # 五件套必须在模块目录中实现
        impl = "\n".join(
            p.read_text(encoding="utf-8") for p in mod_dir.glob("*.m*") if p.is_file())
        for fn in API_FUNCS:
            if not re.search(r"\b" + api + fn + r"\s*\(", impl):
                report("ERROR", "{}: no implementation of {} {}".format(mod_name, api, fn))
        # 独立域与实现隔离
        if POLLUTING_DOMAIN in impl:
            report("ERROR", "{}: uses DriftIsland preference domain".format(mod_name))
        for call in re.finditer(r'KZModPref(?:Bool|Num|Str|Raw|Set|Reload)\s*\(\s*@"([^"]+)"', impl):
            if call.group(1) != mod_name:
                report("ERROR", "{}: module pref name mismatch: {}".format(mod_name, call.group(1)))
        page = project / "KZPrefs" / "Resources" / (mod_name + ".plist")
        if not page.is_file():
            report("ERROR", "{}: missing settings plist {}".format(mod_name, page.relative_to(project)))
        else:
            keys = [it.get("key") for it in plists.get(page.relative_to(project).as_posix(), {}).get("items", [])
                    if isinstance(it, dict) and "key" in it]
            if "enabled" not in keys:
                report("WARN", "{}: settings page has no 'enabled' switch".format(mod_name))

    # 视图 tag 区间
    for path in (project / "src" / "Modules").rglob("*"):
        if not path.is_file() or path.suffix not in {".m", ".mm", ".h", ".xm"}:
            continue
        for m in re.finditer(r"\bKZ_MOD_TAG_BASE\s*\+\s*(\d+)|0x(4B[0-9A-Fa-f]{2})\b",
                             path.read_text(encoding="utf-8")):
            val = int(m.group(1)) + MOD_TAG_BASE if m.group(1) else int(m.group(2), 16)
            if val in RESERVED_TAGS or val < MOD_TAG_BASE:
                report("ERROR", "{}: tag 0x{:X} conflicts with KZSA core tags".format(
                    path.relative_to(project), val))

    # 主页入口与设置页一致
    root_items = plists.get("KZPrefs/Resources/Root.plist", {}).get("items", [])
    linked = set()
    for it in root_items:
        if not isinstance(it, dict):
            continue
        if "kzModule" in it:
            m = it["kzModule"]
            linked.add(m)
            detail = it.get("detail")
            if detail not in {"KZModulePageController", "KZSubPageController"}:
                report("ERROR", "Root.plist: {} has unknown detail {}".format(m, detail))
            if it.get("kzPlist") != m:
                report("WARN", "Root.plist: {}: kzPlist != kzModule".format(m))
    for mod_name, _ in rows:
        if mod_name not in linked:
            report("WARN", "{}: registered but no Root.plist entry".format(mod_name))

    # Makefile 通配与 CI 校验
    mk = (project / "Makefile").read_text(encoding="utf-8")
    if "src/Modules/*" not in mk:
        report("ERROR", "Makefile does not include src/Modules/* sources")
    if "KZModuleRegistry.mm" not in mk:
        report("ERROR", "Makefile does not include KZModuleRegistry.mm")

    if not any(level == "ERROR" for level, _ in out):
        report("OK", "Structure, namespaces, module contract, plists, pref domains and version consistency")
    report("NOTE", "Static checks only; not a Theos compile or on-device test")
    return out


def check_environment(scheme):
    out = []
    theos = os.environ.get("THEOS")
    if not theos:
        out.append(("WARN", "THEOS is not set (needed only for building)"))
    else:
        root = Path(theos).expanduser()
        for name in ("makefiles/common.mk", "makefiles/tweak.mk", "makefiles/bundle.mk"):
            if not (root / name).is_file():
                out.append(("ERROR", "Missing toolchain file: " + name))
        header = "roothide.h" if scheme == "roothide" else "rootless.h"
        if not any((r / header).is_file() for r in (root / "include", root / "vendor/include")):
            out.append(("ERROR", "Missing toolchain header: " + header))
    for cmd in ("make", "perl", "clang", "dpkg-deb"):
        found = shutil.which(cmd)
        out.append(("OK" if found else "WARN", cmd + (": " + found if found else " not on PATH")))
    out.append(("NOTE", "Environment checks do not establish on-device compatibility"))
    return out


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("project", nargs="?")
    p.add_argument("--environment", action="store_true")
    p.add_argument("--scheme", choices=("rootful", "rootless", "roothide"), default="rootless")
    args = p.parse_args()
    if not args.project and not args.environment:
        p.error("provide a project directory or --environment")
    res = check_project(args.project) if args.project else []
    if args.environment:
        res += check_environment(args.scheme)
    for level, msg in res:
        print("[{}] {}".format(level, msg))
    return 1 if any(level == "ERROR" for level, _ in res) else 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""在 KZSA 模块化工程中增量生成一个新模块骨架（Python 3.8+ 标准库，只读检查+写增量）。

适配自 axs-ios-tweaks/scripts/create.py：
  - 沿用命名空间前缀、参数校验、模板替换、UTF-8/LF、拒绝覆盖已有目录的纪律；
  - 把「新建独立 Theos 工程」改为「向已有 KZSA 工程增量插入一个模块」；
  - 生成后只追加 3 处清单（注册表、Root.plist、postinst），不改 Core 业务代码。
"""
import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
IDENT = re.compile(r"[A-Z][A-Za-z0-9]*\Z")
SLUG = re.compile(r"[a-z][a-z0-9]*\Z")

API_TPL = '''#ifndef KZ_{NAME}_API_H
#define KZ_{NAME}_API_H

#import <Foundation/Foundation.h>

// 模块五件套：Core 只通过本头访问，不依赖模块内部实现。
void KZ{NAME}Install(void);
void KZ{NAME}Tick(void);
void KZ{NAME}Reapply(void);
void KZ{NAME}Uninstall(void);
BOOL KZ{NAME}Enabled(void);

#endif
'''

XM_TPL = '''// KZ{NAME}.xm —— 原码照抄区
// 把漂流岛对应实现逐字拷入本文件，不改核心逻辑；
// 偏好读取、开关门控、hook 幂等、清理统一放在 KZ{NAME}Glue.mm。
'''

GLUE_TPL = '''#import "KZ{NAME}API.h"
#import "../../Common/KZTweakCommon.h"

// 薄适配层：独立偏好域 com.minis.kzsa.{NAME} + KZSA 总开关 + 录屏态避让。
static NSString *const kMod = @"{NAME}";
static BOOL gInstalled = NO;

BOOL KZ{NAME}Enabled(void) {{
    return KZPrefBool(kKZKeyEnabled, YES)
        && KZModPrefBool(kMod, @"enabled", NO)
        && !KZRecordingActive();
}}

void KZ{NAME}Install(void) {{
    if (gInstalled) return;   // 幂等：避免 MSHookMessageEx 重复叠加
    gInstalled = YES;
}}

void KZ{NAME}Tick(void) {{
    if (!KZ{NAME}Enabled()) return;
    // 重活放模块自己的低频定时器或后台队列，不要塞进 0.12s / 0.02s 的 KZTick
}}

void KZ{NAME}Reapply(void) {{ }}

void KZ{NAME}Uninstall(void) {{
    // 视图 tag 使用 KZ_MOD_TAG_BASE 起递增，避开 KZ_EYE_TAG/KZ_DANCE_TAG/KZ_BG_TAG
}}
'''

PAGE_TPL = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>items</key>
	<array>
		<dict>
			<key>cell</key>
			<string>PSSwitchCell</string>
			<key>default</key>
			<false/>
			<key>key</key>
			<string>enabled</string>
			<key>label</key>
			<string>启用{DISPLAY}</string>
		</dict>
	</array>
	<key>title</key>
	<string>{DISPLAY}</string>
</dict>
</plist>
'''

ENTRY_TPL = '''		<dict>
			<key>cell</key>
			<string>PSLinkCell</string>
			<key>cellClass</key>
			<string>KZIconLinkCell</string>
			<key>detail</key>
			<string>KZModulePageController</string>
			<key>height</key>
			<integer>58</integer>
			<key>kzColor</key>
			<string>{COLOR}</string>
			<key>kzIcon</key>
			<string>{ICON}</string>
			<key>kzModule</key>
			<string>{NAME}</string>
			<key>kzPlist</key>
			<string>{NAME}</string>
			<key>kzSubtitle</key>
			<string>独立偏好域 com.minis.kzsa.{NAME}</string>
			<key>label</key>
			<string>{DISPLAY}</string>
		</dict>
'''

POSTINST_TPL = '''
# 模块 {NAME} 素材目录
mkdir -p /var/mobile/DynamicIsland/{slug} 2>/dev/null
chown mobile:wheel /var/mobile/DynamicIsland/{slug} 2>/dev/null
chmod 777 /var/mobile/DynamicIsland/{slug} 2>/dev/null
'''


def write_lf(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as f:
        f.write(text)


def insert_before(path, anchor, fragment, already):
    text = path.read_text(encoding="utf-8")
    if already in text:
        return False
    idx = text.rfind(anchor)
    if idx < 0:
        raise ValueError("anchor not found in " + str(path))
    write_lf(path, text[:idx] + fragment + text[idx:])
    return True


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--name", required=True, help="ASCII PascalCase module name, e.g. Star")
    p.add_argument("--display", required=True, help="用户可见名称，可用中文")
    p.add_argument("--icon", default="sparkles")
    p.add_argument("--color", default="#3B5BDB")
    args = p.parse_args()

    name = args.name
    if not IDENT.fullmatch(name):
        raise ValueError("--name must be ASCII PascalCase, e.g. Star")
    if any(c in args.display for c in "\r\n\0"):
        raise ValueError("--display must be a single line")
    if any(ch.isspace() for ch in str(ROOT)):
        raise ValueError("Theos project path must not contain whitespace")

    mod_dir = ROOT / "src" / "Modules" / ("KZ" + name)
    if mod_dir.exists():
        raise ValueError("module already exists: " + str(mod_dir))

    write_lf(mod_dir / ("KZ" + name + "API.h"), API_TPL.format(NAME=name))
    write_lf(mod_dir / ("KZ" + name + ".xm"), XM_TPL.format(NAME=name))
    write_lf(mod_dir / ("KZ" + name + "Glue.mm"), GLUE_TPL.format(NAME=name))
    write_lf(mod_dir / "Vendor" / ".gitkeep", "")
    write_lf(ROOT / "KZPrefs" / "Resources" / (name + ".plist"),
             PAGE_TPL.format(DISPLAY=args.display))

    reg = ROOT / "src" / "Core" / "KZModuleRegistry.mm"
    imp = '#import "../Modules/KZ{}/KZ{}API.h"\n'.format(name, name)
    insert_before(reg, "\nstatic const KZModule kKZModules[]", imp, imp.strip())
    row = ('    {{ "{name}", KZ{name}Install, KZ{name}Tick, KZ{name}Reapply, '
           'KZ{name}Uninstall, KZ{name}Enabled }},\n').format(name=name)
    insert_before(reg, "};\nstatic const NSUInteger kKZModuleCount", row, '"' + name + '"')

    root_plist = ROOT / "KZPrefs" / "Resources" / "Root.plist"
    entry = ENTRY_TPL.format(NAME=name, DISPLAY=args.display, ICON=args.icon, COLOR=args.color)
    insert_before(root_plist, "\t</array>", entry, "<string>" + name + "</string>")

    post = ROOT / "layout" / "DEBIAN" / "postinst"
    seg = POSTINST_TPL.format(NAME=name, slug=name.lower())
    insert_before(post, "exit 0", seg, "/var/mobile/DynamicIsland/" + name.lower())

    print("Added module KZ{} -> {}".format(name, mod_dir))
    print("Next: python3 tools/doctor_modular.py .")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, OSError) as e:
        print("ERROR: " + str(e), file=sys.stderr)
        sys.exit(1)

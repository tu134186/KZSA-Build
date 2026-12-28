#!/usr/bin/env python3
# 检查设置页 plist 与源码是否漂移：
#   ① com.minis.kzsa 域：Root / KZEye / KZDance 三个 plist 的键必须都在 kKZKey* 常量里，
#      默认值必须和代码里的 KZPrefBool/KZPrefNum 默认值一致
#   ② xc.lzsxcl.dynamic.prefs 域：KZLyric.plist 的 12 个键必须都被
#      DILyricScatter373.inc 里的 diLSRawPref(@"…") 读到（歌词模块是照抄的，键名不能改）
import pathlib, plistlib, re, sys

P = pathlib.Path


def walk(d):
    out = {}
    for it in d.get('items', []):
        if 'items' in it:
            out.update(walk(it))
        elif 'key' in it:
            out[it['key']] = it.get('default', None)
    return out


def load(name):
    return walk(plistlib.loads(P(f'KZPrefs/Resources/{name}.plist').read_bytes()))


# ---------- ① 主域 com.minis.kzsa ----------
prefs = {}
for name in ('Root', 'KZEye', 'KZDance'):
    prefs.update(load(name))

const_src = (P('src/Common/KZCommon.mm').read_text() + '\n' +
             P('KZPrefs/Common/KZPrefsState.mm').read_text())
const_pairs = re.findall(r'(kKZKey\w+)\s*=\s*@"([^"]+)"', const_src)
by_name = dict(const_pairs)
names = set(by_name.values())
assert len(names) >= 19, f'kKZKey 常量数量异常: {len(names)}'

missing = [k for k in prefs if k not in names]
assert not missing, f'设置页里有源码没有的偏好键: {missing}'

tweak = '\n'.join(P(f).read_text() for f in [
    'src/Common/KZCommon.mm', 'src/Core/Tweak.xm', 'src/Eye/KZEye.xm', 'src/Dance/KZDance.xm'])
code_bool, code_num = {}, {}

for suffix, val in re.findall(r'KZPrefBool\(kKZKey(\w+),\s*(YES|NO)\)', tweak):
    key = by_name.get('kKZKey' + suffix)
    if not key:
        continue
    b = (val == 'YES')
    assert code_bool.get(key, b) == b, f'{key} 的布尔默认值在源码里前后不一致'
    code_bool[key] = b

for suffix, val in re.findall(r'KZPrefNum\(kKZKey(\w+),\s*(-?[0-9.]+)\)', tweak):
    key = by_name.get('kKZKey' + suffix)
    if not key:
        continue
    f = float(val)
    assert abs(code_num.get(key, f) - f) < 1e-9, f'{key} 的数值默认值在源码里前后不一致'
    code_num[key] = f

for key, d in prefs.items():
    if d is None:
        continue
    if isinstance(d, bool):
        if key in code_bool:
            assert code_bool[key] == d, f'设置页 {key}: 默认 {d} 与代码默认 {code_bool[key]} 不一致'
    elif isinstance(d, (int, float)):
        if key in code_num:
            assert abs(code_num[key] - float(d)) < 1e-9, f'设置页 {key}: 默认 {d} 与代码默认 {code_num[key]} 不一致'

# ---------- ② 歌词域 xc.lzsxcl.dynamic.prefs ----------
lyric = load('KZLyric')
inc = P('src/Vendor/LyricScatter/DILyricScatter373.inc').read_text()
read_keys = set(re.findall(r'diLSRawPref\(@"([^"]+)"\)', inc))

assert len(lyric) == 12, f'KZLyric.plist 应有 12 项，实际 {len(lyric)}'
orphan = [k for k in lyric if k not in read_keys]
assert not orphan, f'KZLyric.plist 里有模块不读的键（改了不会生效）: {orphan}'
unused = sorted(k for k in read_keys if k not in lyric)
assert not unused, f'歌词模块读了但设置页没有的键: {unused}'

# 歌词页不许出现在主域常量里（它是另一个域，混进来就会写错地方）
leak = [k for k in lyric if k in names]
assert not leak, f'歌词键不应出现在 com.minis.kzsa 的 kKZKey 常量里: {leak}'

# 偏好域必须和设置包的 CFBundleIdentifier 一致（否则「开关拨了不生效」）
info = plistlib.loads(P('KZPrefs/Resources/Info.plist').read_bytes())
assert info.get('CFBundleIdentifier') == 'com.minis.kzsa', \
    'Info.plist 的 CFBundleIdentifier 必须是 com.minis.kzsa（设置页默认写域靠它）'

print(f'check_prefs ok: 主域 {len(prefs)} 键（bool {len(code_bool)} / num {len(code_num)}），'
      f'歌词域 {len(lyric)} 键，bundle id={info.get("CFBundleIdentifier")}')

# ---------- ③ 运行时读的键必须都在偏好快照白名单里 ----------
# 2.9.11：Tweak 侧读偏好走 KZPrefSnapKeys 白名单（0.5s 快照）。新增了键却忘了加进白名单，
# 表现就是「设置页能调，插件永远读到默认值」，很难查。这里直接自动比对，防止再踩。
snap_src = P('src/Common/KZCommon.mm').read_text()
m = re.search(r'keys = @\[(.*?)\];', snap_src, re.S)
assert m, 'KZCommon.mm 里找不到 KZPrefSnapKeys 的白名单数组'
snap = set(re.findall(r'kKZKey\w+', m.group(1)))
used = set(re.findall(r'kKZKey\w+', tweak))
missing_snap = sorted(used - snap)
assert not missing_snap, f'源码读了但没进偏好快照白名单（读了永远拿默认值）: {missing_snap}'
print(f'快照白名单覆盖 {len(snap)} 键，源码用到 {len(used)} 键，无遗漏')

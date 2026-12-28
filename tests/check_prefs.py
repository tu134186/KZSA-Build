#!/usr/bin/env python3
# 检查 Root.plist 里的偏好键与默认值，和源码里的 kKZKey* 常量、Tweak.xm 默认值一致（防漂移）。
import pathlib, plistlib, re

root = plistlib.loads(pathlib.Path('KZPrefs/Resources/Root.plist').read_bytes())
prefs = {}

def walk(items):
    for it in items:
        if 'items' in it:
            walk(it['items'])
        elif 'key' in it:
            prefs[it['key']] = it.get('default', None)

walk(root.get('items', []))

const_src = (pathlib.Path('src/Common/KZCommon.mm').read_text() + '\n' +
             pathlib.Path('KZPrefs/Common/KZPrefsState.mm').read_text())
const_pairs = re.findall(r'(kKZKey\w+)\s*=\s*@"([^"]+)"', const_src)
by_name = dict(const_pairs)
names = set(by_name.values())
assert len(names) >= 19, f'kKZKey 常量数量异常: {len(names)}'

missing = [k for k in prefs if k not in names]
assert not missing, f'Root.plist 里有源码没有的偏好键: {missing}'

tweak = '\n'.join(pathlib.Path(f).read_text() for f in ['src/Common/KZCommon.mm', 'src/Core/Tweak.xm', 'src/Eye/KZEye.xm', 'src/Dance/KZDance.xm'])
code_bool, code_num = {}, {}

for suffix, val in re.findall(r'KZPrefBool\(kKZKey(\w+),\s*(YES|NO)\)', tweak):
    key = by_name.get('kKZKey' + suffix)
    if not key:
        continue
    b = (val == 'YES')
    assert code_bool.get(key, b) == b, f'{key} 的布尔默认值在 Tweak.xm 里前后不一致'
    code_bool[key] = b

for suffix, val in re.findall(r'KZPrefNum\(kKZKey(\w+),\s*(-?[0-9.]+)\)', tweak):
    key = by_name.get('kKZKey' + suffix)
    if not key:
        continue
    f = float(val)
    assert abs(code_num.get(key, f) - f) < 1e-9, f'{key} 的数值默认值在 Tweak.xm 里前后不一致'
    code_num[key] = f

for key, d in prefs.items():
    if d is None:
        continue
    if isinstance(d, bool):
        if key in code_bool:
            assert code_bool[key] == d, f'{key}: Root.plist 默认 {d} 与 Tweak.xm 默认 {code_bool[key]} 不一致'
    elif isinstance(d, (int, float)):
        if key in code_num:
            assert abs(code_num[key] - float(d)) < 1e-9, f'{key}: Root.plist 默认 {d} 与 Tweak.xm 默认 {code_num[key]} 不一致'

print(f'check_prefs ok: {len(prefs)} plist keys, {len(code_bool)} bool defaults, {len(code_num)} num defaults')

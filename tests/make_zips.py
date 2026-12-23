#!/usr/bin/env python3
# 生成 zip 测试样本 + manifest.json（给 tests/ziptest.m 用）
import hashlib, json, pathlib, sys, zipfile

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else '/tmp/kzsa-zips')
out.mkdir(parents=True, exist_ok=True)
for f in out.iterdir():
    if f.is_file():
        f.unlink()

cases = []

def sha(b):
    return hashlib.sha256(b).hexdigest()

def add_ok(name, files, compression):
    p = out / name
    with zipfile.ZipFile(p, 'w', compression=compression) as z:
        for fn, data in files:
            zi = zipfile.ZipInfo(fn, date_time=(2026, 1, 1, 0, 0, 0))
            zi.compress_type = compression
            zi.external_attr = 0o600 << 16
            z.writestr(zi, data)
    entries = []
    with zipfile.ZipFile(p) as z:
        for zi in z.infolist():
            if zi.is_dir():
                continue
            if zi.filename.startswith('__MACOSX/'):
                continue
            base = zi.filename.split('/')[-1]
            if base.startswith('._') or base == '.DS_Store':
                continue
            entries.append({'name': zi.filename, 'sha256': sha(z.read(zi))})
    cases.append({'file': name, 'kind': 'ok', 'entries': entries})

# 1. 不压缩（method=0）
add_ok('ok_store.zip', [('a.txt', b'hello zip'), ('b.bin', bytes(range(256)) * 4)], zipfile.ZIP_STORED)

# 2. 压缩（method=8）+ 中文名 + 子目录 + 需要跳过的垃圾条目
add_ok('ok_deflate.zip', [
    ('dir/', b''),
    ('dir/图片一.png', b'\x89PNG\r\n\x1a\n' + b'frame1' * 500),
    ('图片二.png', b'\x89PNG\r\n\x1a\n' + b'frame2' * 800),
    ('__MACOSX/._图片二.png', b'junk'),
    ('.DS_Store', b'junk'),
    ('dir/._hidden.png', b'junk'),
    ('readme.txt', ('压缩包说明' * 100).encode('utf-8')),
], zipfile.ZIP_DEFLATED)

# 3. 混合：一个 store 一个 deflate（手工用 ZipInfo.compress_type 区分）
p = out / 'ok_mixed.zip'
with zipfile.ZipFile(p, 'w') as z:
    zi = zipfile.ZipInfo('s.txt', date_time=(2026, 1, 1, 0, 0, 0)); zi.compress_type = zipfile.ZIP_STORED
    z.writestr(zi, b'stored-data-12345')
    zi = zipfile.ZipInfo('d.txt', date_time=(2026, 1, 1, 0, 0, 0)); zi.compress_type = zipfile.ZIP_DEFLATED
    z.writestr(zi, b'deflated-data-' * 200)
cases.append({'file': 'ok_mixed.zip', 'kind': 'ok', 'entries': [
    {'name': 's.txt', 'sha256': sha(b'stored-data-12345')},
    {'name': 'd.txt', 'sha256': sha(b'deflated-data-' * 200)},
]})

# 4. 只有需要跳过的条目：返回空数组但不算错
p = out / 'ok_skiponly.zip'
with zipfile.ZipFile(p, 'w') as z:
    z.writestr('__MACOSX/._a.png', b'x')
    z.writestr('.DS_Store', b'y')
    z.writestr('dir/', b'')
cases.append({'file': 'ok_skiponly.zip', 'kind': 'ok', 'entries': []})

# 单条目小包（专用于损坏/加密/zip64 用例，保证整包只剩一个坏条目）
p1 = out / 'one_store.zip'
with zipfile.ZipFile(p1, 'w') as z:
    zi = zipfile.ZipInfo('only.txt', date_time=(2026, 1, 1, 0, 0, 0)); zi.compress_type = zipfile.ZIP_STORED
    z.writestr(zi, b'only-one-entry-1234567890')
p2 = out / 'one_deflate.zip'
with zipfile.ZipFile(p2, 'w', compression=zipfile.ZIP_DEFLATED) as z:
    zi = zipfile.ZipInfo('only.txt', date_time=(2026, 1, 1, 0, 0, 0)); zi.compress_type = zipfile.ZIP_DEFLATED
    z.writestr(zi, b'deflate-only-entry-' * 400)

# 5. 内容被改坏（store 条目改一个字节 → CRC 不符）
src = (out / 'one_store.zip').read_bytes()
b = bytearray(src)
nl = b[26] | (b[27] << 8); el = b[28] | (b[29] << 8)
data_start = 30 + nl + el
b[data_start] ^= 0xFF
(out / 'bad_crc.zip').write_bytes(bytes(b))
cases.append({'file': 'bad_crc.zip', 'kind': 'error'})

# 6. deflate 数据整段破坏（解压失败）
src = (out / 'one_deflate.zip').read_bytes()
b = bytearray(src)
nl = b[26] | (b[27] << 8); el = b[28] | (b[29] << 8)
data_start = 30 + nl + el
for i in range(data_start, min(data_start + 20, len(b))):
    b[i] ^= 0x5A
(out / 'bad_deflate.zip').write_bytes(bytes(b))
cases.append({'file': 'bad_deflate.zip', 'kind': 'error'})

# 7. 不是 zip
(out / 'notzip.zip').write_bytes(b'this is definitely not a zip file ' * 20)
cases.append({'file': 'notzip.zip', 'kind': 'error'})

# 8. 截断（没有 EOCD）
src = (out / 'ok_deflate.zip').read_bytes()
(out / 'truncated.zip').write_bytes(src[: len(src) // 2])
cases.append({'file': 'truncated.zip', 'kind': 'error'})

# 9. 加密标记：把中央目录 flags bit0 和本地头 flags bit0 置 1
src = (out / 'one_store.zip').read_bytes()
b = bytearray(src)
b[6] |= 1  # local header general purpose flags
cd = b.find(b'PK\x01\x02')
assert cd > 0
b[cd + 8] |= 1
(out / 'encrypted.zip').write_bytes(bytes(b))
cases.append({'file': 'encrypted.zip', 'kind': 'error'})

# 10. zip64 标记：把中央目录 compSize 字段改成 0xFFFFFFFF
src = (out / 'one_store.zip').read_bytes()
b = bytearray(src)
cd = b.find(b'PK\x01\x02')
b[cd + 20: cd + 24] = b'\xff\xff\xff\xff'
(out / 'zip64_flag.zip').write_bytes(bytes(b))
cases.append({'file': 'zip64_flag.zip', 'kind': 'error'})

# 11. 压缩比异常：1MB 全零 deflate 后约 1KB，比例 > 500:1
p = out / 'bomb_ratio.zip'
with zipfile.ZipFile(p, 'w') as z:
    zi = zipfile.ZipInfo('bomb.png', date_time=(2026, 1, 1, 0, 0, 0)); zi.compress_type = zipfile.ZIP_DEFLATED
    z.writestr(zi, b'\x00' * (1024 * 1024))
cases.append({'file': 'bomb_ratio.zip', 'kind': 'error'})

# 12. 单条超过 16MB：20MB 全零 deflate（uncompSize=20MB > 16MB）
p = out / 'bomb_entry_big.zip'
with zipfile.ZipFile(p, 'w') as z:
    zi = zipfile.ZipInfo('big.png', date_time=(2026, 1, 1, 0, 0, 0)); zi.compress_type = zipfile.ZIP_DEFLATED
    z.writestr(zi, b'\x00' * (20 * 1024 * 1024))
cases.append({'file': 'bomb_entry_big.zip', 'kind': 'error'})

# 13. 条目数超过 2000：2001 个小条目
p = out / 'bomb_many.zip'
with zipfile.ZipFile(p, 'w') as z:
    for i in range(2001):
        zi = zipfile.ZipInfo('f%04d.txt' % i, date_time=(2026, 1, 1, 0, 0, 0)); zi.compress_type = zipfile.ZIP_STORED
        z.writestr(zi, b'x')
cases.append({'file': 'bomb_many.zip', 'kind': 'error'})

# 14. 整包解压超过 64MB：5 × 13MB stored 全零（每条约 13MB <16MB，合计 65MB）
p = out / 'bomb_total.zip'
big = b'\x00' * (13 * 1024 * 1024)
with zipfile.ZipFile(p, 'w') as z:
    for i in range(5):
        zi = zipfile.ZipInfo('big%d.bin' % i, date_time=(2026, 1, 1, 0, 0, 0)); zi.compress_type = zipfile.ZIP_STORED
        z.writestr(zi, big)
cases.append({'file': 'bomb_total.zip', 'kind': 'error'})

(out / 'manifest.json').write_text(json.dumps({'cases': cases}, ensure_ascii=False, indent=1))
print('made', len(cases), 'cases in', out)

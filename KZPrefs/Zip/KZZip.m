#import "KZZip.h"
#import <zlib.h>
#import <string.h>

// 2.0.25：ZIP 解压安全限额（正常素材 zip 远小于这些值）
#define KZZIP_MAX_ENTRY_BYTES (16u * 1024u * 1024u)   // 单条解压后上限 16MB
#define KZZIP_MAX_TOTAL_BYTES (64u * 1024u * 1024u)   // 整包解压后总量上限 64MB
#define KZZIP_MAX_ENTRIES 2000                         // 中央目录条目数上限
#define KZZIP_MAX_RATIO 500                            // deflate 条目压缩比上限（解压后/压缩后 > 500 判异常）

static uint16_t KZLe16(const uint8_t *p) { return (uint16_t)(p[0] | ((uint16_t)p[1] << 8)); }
static uint32_t KZLe32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

// 纯 deflate 解压（zip 里 method=8 的条目）
static NSData *KZInflateRaw(NSData *in, NSUInteger hint, BOOL *overLimit) {
    if (overLimit) *overLimit = NO;
    if (!in.length) return nil;
    z_stream zs;
    memset(&zs, 0, sizeof(zs));
    if (inflateInit2(&zs, -MAX_WBITS) != Z_OK) return nil;
    NSUInteger cap = hint > 256 ? hint : 256;
    if (cap > KZZIP_MAX_ENTRY_BYTES) cap = KZZIP_MAX_ENTRY_BYTES;
    NSMutableData *out = [NSMutableData dataWithLength:cap];
    zs.next_in = (Bytef *)in.bytes;
    zs.avail_in = (uInt)in.length;
    zs.next_out = (Bytef *)out.mutableBytes;
    zs.avail_out = (uInt)out.length;
    for (;;) {
        int rc = inflate(&zs, Z_NO_FLUSH);
        if (rc == Z_STREAM_END) break;
        if (rc != Z_OK) { inflateEnd(&zs); return nil; }
        if (zs.avail_out == 0) {
            NSUInteger old = out.length;
            // 2.0.25：旧写法 old > 64MB 才拒，会在 64MB 时又 +64MB 临时扩到 128MB；改为到顶即拒
            if (old >= KZZIP_MAX_ENTRY_BYTES) {
                if (overLimit) *overLimit = YES;
                inflateEnd(&zs);
                return nil;
            }
            NSUInteger grow = old > 4096 ? old : 4096;
            if (grow > KZZIP_MAX_ENTRY_BYTES - old) grow = KZZIP_MAX_ENTRY_BYTES - old;
            [out increaseLengthBy:grow];
            zs.next_out = (Bytef *)out.mutableBytes + old;
            zs.avail_out = (uInt)grow;
        }
    }
    NSUInteger produced = zs.total_out;
    inflateEnd(&zs);
    [out setLength:produced];
    return out;
}

static void KZZipSetErr(NSString **outError, NSString *msg) {
    if (outError && !*outError) *outError = msg;
}

NSArray<NSDictionary *> *KZUnzipDataWithError(NSData *data, NSString **outError) {
    if (outError) *outError = nil;
    NSMutableArray *out = [NSMutableArray array];
    const uint8_t *b = (const uint8_t *)data.bytes;
    NSUInteger len = data.length;
    if (!b || len < 22) {
        KZZipSetErr(outError, @"这不是 zip 文件，或者文件已经损坏了");
        return out;
    }

    NSInteger eocd = -1;
    NSUInteger scanStart = len > 65557 ? len - 65557 : 0;
    for (NSInteger i = (NSInteger)len - 22; i >= (NSInteger)scanStart; i--) {
        if (b[i] == 0x50 && b[i + 1] == 0x4b && b[i + 2] == 0x05 && b[i + 3] == 0x06) { eocd = i; break; }
    }
    if (eocd < 0) {
        KZZipSetErr(outError, @"这不是 zip 文件，或者文件已经损坏了");
        return out;
    }
    uint16_t diskNo = KZLe16(b + eocd + 4);
    uint16_t cdDisk = KZLe16(b + eocd + 6);
    uint16_t count = KZLe16(b + eocd + 10);
    uint32_t cdOff = KZLe32(b + eocd + 16);
    // 2.0.20：分卷 / zip64 明确提示（旧实现会静默返回空）
    if (diskNo != 0 || cdDisk != 0) {
        KZZipSetErr(outError, @"这个 zip 是分卷压缩包，不支持导入，重新压缩成一个 zip 再试");
        return out;
    }
    if (count == 0xFFFF || cdOff == 0xFFFFFFFF) {
        KZZipSetErr(outError, @"这个 zip 用了 zip64 格式，不支持导入，重新压缩一次再试");
        return out;
    }
    if (count > KZZIP_MAX_ENTRIES) {
        KZZipSetErr(outError, @"zip 里文件太多（超过 2000 个），不支持导入");
        return [NSMutableArray array];
    }
    NSUInteger p = cdOff;

    NSInteger corruptCount = 0;
    NSUInteger totalOut = 0;
    BOOL encrypted = NO;
    for (uint16_t i = 0; i < count; i++) {
        if (p + 46 > len) { corruptCount++; break; }
        if (!(b[p] == 0x50 && b[p + 1] == 0x4b && b[p + 2] == 0x01 && b[p + 3] == 0x02)) { corruptCount++; break; }
        uint16_t flags = KZLe16(b + p + 8);
        uint16_t method = KZLe16(b + p + 10);
        uint32_t crcWant = KZLe32(b + p + 16);
        uint32_t compSize = KZLe32(b + p + 20);
        uint32_t uncompSize = KZLe32(b + p + 24);
        uint16_t nameLen = KZLe16(b + p + 28);
        uint16_t extraLen = KZLe16(b + p + 30);
        uint16_t commentLen = KZLe16(b + p + 32);
        uint32_t localOff = KZLe32(b + p + 42);
        if (flags & 0x0001) { encrypted = YES; break; }
        if (compSize == 0xFFFFFFFF || uncompSize == 0xFFFFFFFF || localOff == 0xFFFFFFFF) {
            KZZipSetErr(outError, @"这个 zip 用了 zip64 格式，不支持导入，重新压缩一次再试");
            return out;
        }
        if (p + 46 + nameLen > len) { corruptCount++; break; }
        NSData *nameData = [data subdataWithRange:NSMakeRange(p + 46, nameLen)];
        NSString *name = [[NSString alloc] initWithData:nameData encoding:NSUTF8StringEncoding];
        if (!name) name = [[NSString alloc] initWithData:nameData encoding:NSISOLatin1StringEncoding];
        p += 46 + nameLen + extraLen + commentLen;
        if (!name.length) continue;
        if ([name hasSuffix:@"/"]) continue;
        if ([name hasPrefix:@"__MACOSX/"]) continue;
        NSString *base = [name lastPathComponent];
        if ([base hasPrefix:@"._"]) continue;
        if ([base isEqualToString:@".DS_Store"]) continue;

        // 2.0.25：单条体积 / 压缩比 / 整包总量限额（放在真正解压前）
        if (method == 8 && compSize == 0 && uncompSize > 0) {
            KZZipSetErr(outError, @"zip 里有文件压缩比异常（可能损坏），不支持导入");
            return [NSMutableArray array];
        }
        if ((uint64_t)uncompSize > (uint64_t)KZZIP_MAX_ENTRY_BYTES ||
            (method == 0 && (uint64_t)compSize > (uint64_t)KZZIP_MAX_ENTRY_BYTES)) {
            KZZipSetErr(outError, @"zip 里有文件太大（解压后超过 16MB），不支持导入");
            return [NSMutableArray array];
        }
        if (method == 8 && compSize > 0 &&
            (uint64_t)uncompSize > (uint64_t)compSize * (uint64_t)KZZIP_MAX_RATIO) {
            KZZipSetErr(outError, @"zip 里有文件压缩比异常（可能损坏），不支持导入");
            return [NSMutableArray array];
        }
        NSUInteger need = (method == 8) ? (NSUInteger)uncompSize : (NSUInteger)compSize;
        if (need > 0 && totalOut + need > KZZIP_MAX_TOTAL_BYTES) {
            KZZipSetErr(outError, @"zip 解压后总大小超过 64MB，不支持导入");
            return [NSMutableArray array];
        }

        if ((NSUInteger)localOff + 30 > len) { corruptCount++; continue; }
        if (!(b[localOff] == 0x50 && b[localOff + 1] == 0x4b && b[localOff + 2] == 0x03 && b[localOff + 3] == 0x04)) { corruptCount++; continue; }
        uint16_t lNameLen = KZLe16(b + localOff + 26);
        uint16_t lExtraLen = KZLe16(b + localOff + 28);
        NSUInteger dataStart = (NSUInteger)localOff + 30 + lNameLen + lExtraLen;
        if (dataStart + compSize > len) { corruptCount++; continue; }
        NSData *raw = [data subdataWithRange:NSMakeRange(dataStart, compSize)];
        NSData *payload = nil;
        BOOL overLimit = NO;
        if (method == 0) payload = raw;
        else if (method == 8) payload = KZInflateRaw(raw, uncompSize, &overLimit);
        if (overLimit) {
            KZZipSetErr(outError, @"zip 里有文件解压后太大（超过 16MB），不支持导入");
            return [NSMutableArray array];
        }
        if (method == 8 && !payload.length) { corruptCount++; continue; }
        if (!payload.length) continue;
        totalOut += payload.length;
        if (totalOut > KZZIP_MAX_TOTAL_BYTES) {
            KZZipSetErr(outError, @"zip 解压后总大小超过 64MB，不支持导入");
            return [NSMutableArray array];
        }
        // 2.0.20：校验 CRC32（坏包不再把坏数据当图片导进去）
        uLong crcGot = crc32(0L, payload.bytes, (uInt)payload.length);
        if ((uint32_t)crcGot != crcWant) { corruptCount++; continue; }
        [out addObject:@{@"name": name, @"data": payload}];
    }
    if (encrypted) {
        KZZipSetErr(outError, @"这个 zip 有密码保护，不支持导入，请换成没密码的 zip");
        return [NSMutableArray array];
    }
    if (out.count == 0 && corruptCount > 0) {
        KZZipSetErr(outError, @"zip 里的文件校验不通过，可能在传输时损坏了，重新传一次再试");
        return out;
    }
    return out;
}

NSArray<NSDictionary *> *KZUnzipData(NSData *data) {
    return KZUnzipDataWithError(data, NULL);
}

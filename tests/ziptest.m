// zip 解析自动测试：在 macOS 上用 clang 直接编译运行（不依赖 UIKit / Theos）。
// 用法：ziptest <make_zips.py 生成的目录>
#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <zlib.h>
#import <string.h>
#import "KZZip.h"

#pragma mark - 旧实现（2.0.19 时的 KZPrefs.mm 原样搬过来，用于对拍）

static uint16_t KZOldLe16(const uint8_t *p) { return (uint16_t)(p[0] | ((uint16_t)p[1] << 8)); }
static uint32_t KZOldLe32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}
static NSData *KZOldInflateRaw(NSData *in, NSUInteger hint) {
    if (!in.length) return nil;
    z_stream zs;
    memset(&zs, 0, sizeof(zs));
    if (inflateInit2(&zs, -MAX_WBITS) != Z_OK) return nil;
    NSUInteger cap = hint > 256 ? hint : 256;
    if (cap > 64 * 1024 * 1024) cap = 64 * 1024 * 1024;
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
            if (old > 64 * 1024 * 1024) { inflateEnd(&zs); return nil; }
            NSUInteger grow = old > 256 ? old : 256;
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
static NSArray<NSDictionary *> *KZOldUnzipData(NSData *data) {
    NSMutableArray *out = [NSMutableArray array];
    const uint8_t *b = (const uint8_t *)data.bytes;
    NSUInteger len = data.length;
    if (!b || len < 22) return out;

    NSInteger eocd = -1;
    NSUInteger scanStart = len > 65557 ? len - 65557 : 0;
    for (NSInteger i = (NSInteger)len - 22; i >= (NSInteger)scanStart; i--) {
        if (b[i] == 0x50 && b[i + 1] == 0x4b && b[i + 2] == 0x05 && b[i + 3] == 0x06) { eocd = i; break; }
    }
    if (eocd < 0) return out;
    uint16_t count = KZOldLe16(b + eocd + 10);
    uint32_t cdOff = KZOldLe32(b + eocd + 16);
    NSUInteger p = cdOff;

    for (uint16_t i = 0; i < count; i++) {
        if (p + 46 > len) break;
        if (!(b[p] == 0x50 && b[p + 1] == 0x4b && b[p + 2] == 0x01 && b[p + 3] == 0x02)) break;
        uint16_t method = KZOldLe16(b + p + 10);
        uint32_t compSize = KZOldLe32(b + p + 20);
        uint32_t uncompSize = KZOldLe32(b + p + 24);
        uint16_t nameLen = KZOldLe16(b + p + 28);
        uint16_t extraLen = KZOldLe16(b + p + 30);
        uint16_t commentLen = KZOldLe16(b + p + 32);
        uint32_t localOff = KZOldLe32(b + p + 42);
        if (p + 46 + nameLen > len) break;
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

        if ((NSUInteger)localOff + 30 > len) continue;
        if (!(b[localOff] == 0x50 && b[localOff + 1] == 0x4b && b[localOff + 2] == 0x03 && b[localOff + 3] == 0x04)) continue;
        uint16_t lNameLen = KZOldLe16(b + localOff + 26);
        uint16_t lExtraLen = KZOldLe16(b + localOff + 28);
        NSUInteger dataStart = (NSUInteger)localOff + 30 + lNameLen + lExtraLen;
        if (dataStart + compSize > len) continue;
        NSData *raw = [data subdataWithRange:NSMakeRange(dataStart, compSize)];
        NSData *payload = nil;
        if (method == 0) payload = raw;
        else if (method == 8) payload = KZOldInflateRaw(raw, uncompSize);
        if (!payload.length) continue;
        [out addObject:@{@"name": name, @"data": payload}];
    }
    return out;
}

#pragma mark - 测试主程序

static NSString *KZSHA256(NSData *d) {
    unsigned char md[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(d.bytes, (CC_LONG)d.length, md);
    NSMutableString *s = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [s appendFormat:@"%02x", md[i]];
    return s;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2) { printf("usage: ziptest <dir>\n"); return 2; }
        NSString *dir = [NSString stringWithUTF8String:argv[1]];
        NSData *mj = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"manifest.json"]];
        if (!mj) { printf("manifest.json missing in %s\n", argv[1]); return 2; }
        NSError *jerr = nil;
        NSDictionary *manifest = [NSJSONSerialization JSONObjectWithData:mj options:0 error:&jerr];
        if (![manifest isKindOfClass:[NSDictionary class]]) { printf("bad manifest\n"); return 2; }

        int total = 0, fails = 0;
        for (NSDictionary *c in manifest[@"cases"]) {
            total++;
            NSString *file = c[@"file"];
            NSString *kind = c[@"kind"];
            NSData *zip = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:file]];
            NSString *err = nil;
            NSArray *got = KZUnzipDataWithError(zip, &err);

            if ([kind isEqualToString:@"ok"]) {
                NSArray *old = KZOldUnzipData(zip);
                NSArray *want = c[@"entries"];
                BOOL ok = (err == nil) && (got.count == want.count) && (old.count == want.count);
                NSString *why = @"";
                if (err != nil) { ok = NO; why = @"unexpected error"; }
                else if (got.count != want.count) { ok = NO; why = @"count mismatch"; }
                else if (old.count != want.count) { ok = NO; why = @"old count mismatch"; }
                for (NSUInteger i = 0; ok && i < want.count; i++) {
                    NSString *gn = got[i][@"name"];
                    NSData *gd = got[i][@"data"];
                    if (![gn isEqualToString:want[i][@"name"]]) { ok = NO; why = @"name mismatch"; break; }
                    if (![KZSHA256(gd) isEqualToString:want[i][@"sha256"]]) { ok = NO; why = @"sha mismatch (new)"; break; }
                    if (![old[i][@"name"] isEqualToString:gn] || ![old[i][@"data"] isEqual:gd]) {
                        ok = NO; why = @"old/new differ"; break;
                    }
                }
                if (ok) printf("PASS  ok     %-18s (%lu entries, old==new)\n", file.UTF8String, (unsigned long)got.count);
                else { fails++; printf("FAIL  ok     %-18s %s (got=%lu old=%lu want=%lu err=%s)\n",
                                       file.UTF8String, why.UTF8String,
                                       (unsigned long)got.count, (unsigned long)old.count,
                                       (unsigned long)want.count, err.UTF8String ?: "-"); }
            } else {
                BOOL ok = (err.length > 0) && (got.count == 0);
                if (ok) printf("PASS  error  %-18s → %s\n", file.UTF8String, err.UTF8String);
                else { fails++; printf("FAIL  error  %-18s err=%s got=%lu\n", file.UTF8String,
                                       err.UTF8String ?: "(nil)", (unsigned long)got.count); }
            }
        }
        printf("==== %d cases, %d failed ====\n", total, fails);
        return fails ? 1 : 0;
    }
}

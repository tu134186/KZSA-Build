#import "KZPickListController.h"
#import "../Common/KZPrefsCommon.h"
#import "../Zip/KZZip.h"

#pragma mark - 左岛素材列表

@interface KZPresetListController : KZPickListController
@end

@implementation KZPresetListController

- (NSString *)kzGroupTitle { return @"点一下即可切换（左岛 / 分离独立岛共用）"; }
- (void)kzPrepare { KZEyeMigrateLegacy(); }
- (NSString *)kzBuiltinName { return KZ_EYE_BUILTIN; }
- (NSString *)kzSelectionKey { return kKZKeyEyeSet; }

- (NSString *)kzCurrentName {
    NSString *cur = KZEyeSelName();
    if (![cur isEqualToString:KZ_EYE_BUILTIN] && ![KZEyeFileNames() containsObject:cur]) cur = KZ_EYE_BUILTIN;
    return cur;
}

- (NSArray<NSString *> *)kzCustomNames { return KZEyeFileNames(); }

- (void)kzDeleteCustomName:(NSString *)name {
    NSString *path = KZEyeFilePath(name);
    if (path.length) [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
    KZEyeOrderRemove(name);
}

- (void)kzImport {
    NSMutableArray *types = [NSMutableArray array];
    [types addObjectsFromArray:KZImagePickTypes()];
    [types addObjectsFromArray:KZZipPickTypes()];
    UIDocumentPickerViewController *d = KZMakeDocPicker(types);
    if (!d) {
        KZShowAlert(self, @"这个系统版本不支持从文件导入", nil);
        return;
    }
    d.delegate = self;
    d.allowsMultipleSelection = YES;
    [self presentViewController:d animated:YES completion:nil];
}

- (BOOL)kzSaveEyeImage:(UIImage *)img name:(NSString *)name root:(NSString *)root {
    if (!img || !name.length || !root.length) return NO;
    UIImage *out = KZNormalizeEye(img);
    NSData *png = out ? UIImagePNGRepresentation(out) : nil;
    if (!png.length) return NO;
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *ext in @[@"jpg", @"jpeg"]) {
        NSString *op = [root stringByAppendingPathComponent:[name stringByAppendingPathExtension:ext]];
        if ([fm fileExistsAtPath:op]) [fm removeItemAtPath:op error:nil];
    }
    NSString *path = [root stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"png"]];
    if (![png writeToFile:path atomically:YES]) return NO;
    KZEyeOrderAdd(name);
    return YES;
}

- (void)kzHandlePickedURLs:(NSArray<NSURL *> *)urls {
    if (!urls.count) return;
    NSString *root = KZEyeRootEnsure();
    if (!root.length) {
        KZShowAlert(self, @"没有可以写入的目录", @"导入失败，把手机重启后再试一次");
        return;
    }

    KZPresetListController *ss = self;
    // 2.0.22：选文件 / 解码图片 / 写文件放后台线程，导入大量帧时不卡设置界面
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSInteger ok = 0, ow = 0;
        NSString *lastName = nil;
        NSString *firstZipErr = nil;
        for (NSURL *u in urls) {
            @autoreleasepool {
                BOOL access = [u startAccessingSecurityScopedResource];
                // 2.9.11：先看文件大小再读（整个文件要先进内存）
                NSNumber *fsz = nil;
                [u getResourceValue:&fsz forKey:NSURLFileSizeKey error:nil];
                if (fsz.unsignedLongLongValue > 64ull * 1024 * 1024) {
                    if (access) [u stopAccessingSecurityScopedResource];
                    continue;
                }
                NSData *data = [NSData dataWithContentsOfURL:u];
                if (access) [u stopAccessingSecurityScopedResource];
                if (data.length < 100) continue;

                if ([u.pathExtension.lowercaseString isEqualToString:@"zip"]) {
                    NSString *zipErr = nil;
                    NSArray<NSDictionary *> *entries = KZUnzipDataWithError(data, &zipErr);
                    if (entries.count == 0 && zipErr.length) {
                        if (!firstZipErr) firstZipErr = zipErr;
                        continue;
                    }
                    NSMutableArray<NSDictionary *> *imgs = [NSMutableArray array];
                    for (NSDictionary *e in entries) {
                        NSString *en = e[@"name"];
                        if (![en isKindOfClass:[NSString class]]) continue;
                        if (!KZIsImageExt(en)) continue;
                        if (imgs.count >= 200) break;
                        [imgs addObject:e];
                    }
                    [imgs sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
                        return [a[@"name"] compare:b[@"name"] options:NSNumericSearch | NSCaseInsensitiveSearch];
                    }];
                    for (NSDictionary *e in imgs) {
                        @autoreleasepool {
                            NSData *ed = e[@"data"];
                            if (![ed isKindOfClass:[NSData class]] || ed.length < 100) continue;
                            UIImage *img = [UIImage imageWithData:ed];
                            if (!img) continue;
                            NSString *en = e[@"name"];
                            NSString *nm = [[en lastPathComponent] stringByDeletingPathExtension];
                            nm = [nm stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                            if (!nm.length) continue;
                            if (nm.length > 24) nm = [nm substringToIndex:24];
                            if ([nm isEqualToString:KZ_EYE_BUILTIN]) continue;   // 内置名字不能用，跳过
                            if (KZEyeFilePath(nm).length) ow++;
                            if ([ss kzSaveEyeImage:img name:nm root:root]) { ok++; lastName = nm; }
                        }
                    }
                } else {
                    UIImage *img = [UIImage imageWithData:data];
                    if (!img) continue;
                    NSString *nm = [[u.lastPathComponent stringByDeletingPathExtension]
                                    stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                    if (!nm.length) nm = @"素材";
                    if (nm.length > 24) nm = [nm substringToIndex:24];
                    if ([nm isEqualToString:KZ_EYE_BUILTIN]) continue;
                    if (KZEyeFilePath(nm).length) ow++;
                    if ([ss kzSaveEyeImage:img name:nm root:root]) { ok++; lastName = nm; }
                }
            }
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok == 0) {
                KZShowAlert(ss, @"没导进来", firstZipErr.length ? firstZipErr : @"文件读不出图片（要 png / jpg 的图片；zip 里也要是图片），换一个试试");
                return;
            }
            if (ok == 1 && lastName.length) KZPrefSet(kKZKeyEyeSet, lastName);   // 单张导入：自动选中它
            KZPost();
            KZPostMat();   // 2.9.11：素材变了，强制插件重读眼睛图
            [ss kzReloadList];
            NSString *msg = [NSString stringWithFormat:@"导入了 %ld 个素材", (long)ok];
            if (ow > 0) msg = [msg stringByAppendingFormat:@"（同名覆盖 %ld 个）", (long)ow];
            KZShowAlert(ss, @"导入成功", msg);
        });
    });
}
@end


#import "KZPickListController.h"
#import "../Common/KZPrefsCommon.h"
#import "../Zip/KZZip.h"
#import "../Gif/KZGif.h"

#pragma mark - 跳舞素材列表

@interface KZDanceListController : KZPickListController
@end

@implementation KZDanceListController

- (NSString *)kzGroupTitle { return @"点一下即可切换"; }
- (NSString *)kzBuiltinName { return KZ_DANCE_BUILTIN; }
- (NSString *)kzSelectionKey { return kKZKeyDanceSet; }

- (NSString *)kzCurrentName {
    NSString *cur = KZPrefStr(kKZKeyDanceSet);
    if (![cur isKindOfClass:[NSString class]] || cur.length == 0) cur = KZ_DANCE_BUILTIN;
    return cur;
}

- (NSArray<NSString *> *)kzCustomNames { return KZDanceSetNames(); }

- (void)kzDeleteCustomName:(NSString *)name {
    NSString *root = KZPrefStr(kKZKeyDanceRoot);
    if (root.length && name.length) {
        NSString *dir = [root stringByAppendingPathComponent:name];
        [[NSFileManager defaultManager] removeItemAtPath:dir error:nil];
    }
}

#pragma mark 导入跳舞素材（zip / 多选图片）

static NSString *KZDanceNameFromImageURLs(NSArray<NSURL *> *urls) {
    NSURL *first = urls.firstObject;
    NSString *nm = [[first.lastPathComponent stringByDeletingPathExtension]
                    stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (urls.count > 1) {
        while (nm.length > 0) {
            unichar c = [nm characterAtIndex:nm.length - 1];
            BOOL isDigit = (c >= '0' && c <= '9');
            BOOL isSep = (c == ' ' || c == '-' || c == '_' || c == '.');
            if (!isDigit && !isSep) break;
            nm = [nm substringToIndex:nm.length - 1];
        }
    }
    if (!nm.length) nm = @"跳舞素材";
    return nm;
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

- (void)kzHandlePickedURLs:(NSArray<NSURL *> *)urls {
    if (!urls.count) return;
    NSURL *first = urls.firstObject;
    BOOL isZip = (urls.count == 1 && [[first.pathExtension lowercaseString] isEqualToString:@"zip"]);
    NSString *name = nil;
    if (isZip) {
        name = [[first.lastPathComponent stringByDeletingPathExtension]
                stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (name.length == 0) {
            KZShowAlert(self, @"读不到文件名", @"把压缩包改个名字再导入");
            return;
        }
        if (name.length > 40) name = [name substringToIndex:40];
        if ([name isEqualToString:KZ_DANCE_BUILTIN]) {
            KZShowAlert(self, @"这个名字不能用", @"「小狗跳舞」是内置素材的名字，\n把 zip 重命名成别的再导入吧");
            return;
        }
    } else {
        // 2.0.26：直接多选图片（按文件名数字排序成帧）；名字取第一张（多张时去掉末尾数字）
        name = KZDanceNameFromImageURLs(urls);
        if ([name isEqualToString:KZ_DANCE_BUILTIN]) name = [name stringByAppendingString:@"2"];
        if (name.length > 40) name = [name substringToIndex:40];
    }
    if ([KZDanceSetNames() containsObject:name]) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:
                                [NSString stringWithFormat:@"已经有「%@」了", name]
                                                                   message:@"要覆盖它吗？"
                                                            preferredStyle:UIAlertControllerStyleAlert];
        __weak KZDanceListController *ws = self;
        [a addAction:[UIAlertAction actionWithTitle:@"覆盖" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
            [ws kzDoImportDanceURLs:urls name:name];
        }]];
        [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }
    [self kzDoImportDanceURLs:urls name:name];
}

- (void)kzDoImportDanceURLs:(NSArray<NSURL *> *)urls name:(NSString *)name {
    if (!urls.count) return;
    KZDanceListController *ss = self;
    // 2.0.22：解压/解码/写帧放后台线程；2.0.26 支持 zip 或多选图片
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL isZip = (urls.count == 1 && [[urls.firstObject.pathExtension lowercaseString] isEqualToString:@"zip"]);
        NSMutableArray<NSDictionary *> *imgs = [NSMutableArray array];
        if (isZip) {
            NSURL *u = urls.firstObject;
            BOOL access = [u startAccessingSecurityScopedResource];
            NSData *zip = [NSData dataWithContentsOfURL:u];
            if (access) [u stopAccessingSecurityScopedResource];
            if (zip.length < 100) {
                KZShowAlert(ss, @"读不到这个 zip", @"文件可能是空的，或者还没下载到手机上，重试一次");
                return;
            }
            NSString *zipErr = nil;
            NSArray<NSDictionary *> *entries = KZUnzipDataWithError(zip, &zipErr);
            if (entries.count == 0 && zipErr.length) {
                KZShowAlert(ss, @"读不出这个 zip", zipErr);
                return;
            }
            for (NSDictionary *e in entries) {
                NSString *en = e[@"name"];
                if (![en isKindOfClass:[NSString class]]) continue;
                if (!KZIsImageExt(en)) continue;
                if (imgs.count >= 200) break;
                [imgs addObject:e];
            }
            if (imgs.count == 0) {
                KZShowAlert(ss, @"zip 里没有图片", @"把帧图片（replay1.png、replay2.png…）放进 zip 再导入");
                return;
            }
        } else if (urls.count == 1 && [[urls.firstObject.pathExtension lowercaseString] isEqualToString:@"gif"]) {
            // 2.0.27：单个 GIF → 自动拆帧成跳舞素材
            NSURL *u = urls.firstObject;
            BOOL access = [u startAccessingSecurityScopedResource];
            NSData *data = [NSData dataWithContentsOfURL:u];
            if (access) [u stopAccessingSecurityScopedResource];
            NSArray<UIImage *> *gframes = KZGifImagesFromData(data, 200);
            for (NSUInteger i = 0; i < gframes.count; i++) {
                NSData *png = UIImagePNGRepresentation(gframes[i]);
                if (!png.length) continue;
                [imgs addObject:@{@"name": [NSString stringWithFormat:@"gif%04lu.gif", (unsigned long)i], @"data": png}];
            }
            if (imgs.count == 0) {
                KZShowAlert(ss, @"GIF 读不出来", @"换一个 gif 文件试试");
                return;
            }
        } else {
            NSArray<NSURL *> *sorted = [urls sortedArrayUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
                return [a.lastPathComponent compare:b.lastPathComponent options:NSNumericSearch | NSCaseInsensitiveSearch];
            }];
            for (NSURL *u in sorted) {
                if (imgs.count >= 200) break;
                if (!KZIsImageExt(u.lastPathComponent)) continue;
                @autoreleasepool {
                    BOOL access = [u startAccessingSecurityScopedResource];
                    NSData *data = [NSData dataWithContentsOfURL:u];
                    if (access) [u stopAccessingSecurityScopedResource];
                    if (data.length < 100) continue;
                    [imgs addObject:@{@"name": u.lastPathComponent ?: @"", @"data": data}];
                }
            }
            if (imgs.count == 0) {
                KZShowAlert(ss, @"图片读不出来", @"选几张 png / jpg 图片再导入，或者换一个 zip 试试");
                return;
            }
        }
        [imgs sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"name"] compare:b[@"name"] options:NSNumericSearch | NSCaseInsensitiveSearch];
        }];

        NSString *root = KZDanceRootEnsure();
        if (!root.length) {
            KZShowAlert(ss, @"没有可以写入的目录", @"导入失败，把手机重启后再试一次");
            return;
        }
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *dir = [root stringByAppendingPathComponent:name];
        if ([fm fileExistsAtPath:dir]) [fm removeItemAtPath:dir error:nil];
        if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil]) {
            KZShowAlert(ss, @"导入失败", @"建不了素材文件夹，换个名字试试");
            return;
        }
        NSInteger wrote = 0;
        for (NSDictionary *e in imgs) {
            @autoreleasepool {
                NSData *d = e[@"data"];
                UIImage *img = ([d isKindOfClass:[NSData class]] && d.length > 100) ? [UIImage imageWithData:d] : nil;
                if (!img) continue;
                UIImage *norm = KZNormalizeFrame(img);
                NSData *png = norm ? UIImagePNGRepresentation(norm) : nil;
                if (!png.length) continue;
                NSString *f = [dir stringByAppendingPathComponent:
                               [NSString stringWithFormat:@"replay%ld.png", (long)(wrote + 1)]];
                if (![png writeToFile:f atomically:YES]) continue;
                wrote++;
            }
        }
        if (wrote == 0) {
            [fm removeItemAtPath:dir error:nil];
            KZShowAlert(ss, @"导入失败", @"图片都读不出来，换一个素材试试");
            return;
        }
        KZPrefSet(kKZKeyDanceRoot, root);
        KZPrefSet(kKZKeyDanceSet, name);
        KZPost();
        dispatch_async(dispatch_get_main_queue(), ^{
            [ss kzReloadList];
            NSString *msg = [NSString stringWithFormat:@"「%@」共 %ld 帧，\n已自动切换到这个素材", name, (long)wrote];
            if (wrote > 60) msg = [msg stringByAppendingString:@"\n帧数较多（超过 60 帧），可能占用内存"];
            KZShowAlert(ss, @"导入成功", msg);
        });
    });
}
@end

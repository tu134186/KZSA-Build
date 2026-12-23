#import "KZPickListController.h"
#import "../Common/KZPrefsCommon.h"
#import "../Zip/KZZip.h"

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

#pragma mark 导入跳舞素材（zip）

- (void)kzImport {
    UIDocumentPickerViewController *d = KZMakeDocPicker(KZZipPickTypes());
    if (!d) {
        KZShowAlert(self, @"这个系统版本不支持从文件导入", nil);
        return;
    }
    d.delegate = self;
    d.allowsMultipleSelection = NO;
    [self presentViewController:d animated:YES completion:nil];
}

- (void)kzHandlePickedURLs:(NSArray<NSURL *> *)urls {
    NSURL *u = urls.firstObject;
    if (!u) return;
    NSString *name = [[u.lastPathComponent stringByDeletingPathExtension]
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
    if ([KZDanceSetNames() containsObject:name]) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:
                                [NSString stringWithFormat:@"已经有「%@」了", name]
                                                                   message:@"要覆盖它吗？"
                                                            preferredStyle:UIAlertControllerStyleAlert];
        __weak KZDanceListController *ws = self;
        [a addAction:[UIAlertAction actionWithTitle:@"覆盖" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
            [ws kzDoImportDance:u name:name];
        }]];
        [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }
    [self kzDoImportDance:u name:name];
}

- (void)kzDoImportDance:(NSURL *)u name:(NSString *)name {
    if (!u) return;
    KZDanceListController *ss = self;
    // 2.0.22：解压 / 解码 / 写帧放后台线程，不卡设置界面
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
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
        NSMutableArray<NSDictionary *> *imgs = [NSMutableArray array];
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
            KZShowAlert(ss, @"导入失败", @"zip 里的图片都读不出来，换一个 zip 试试");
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


#import "KZPrefsCommon.h"
#import "KZZip.h"
#import <objc/message.h>

#pragma mark - 素材列表公共基类（左岛素材 / 跳舞素材共用）

// 两个列表页的操作完全一样（点一下切换 / 长按编辑 / 红减号删除 / 导入素材），
// 这里只保留一份；子类只提供「名字从哪来、选中哪个键、删除怎么删、怎么导入」。
@interface KZPickListController : PSListController <UIDocumentPickerDelegate> {
    BOOL _kzEditMode;
    BOOL _kzLongPressed;
}
- (NSString *)kzGroupTitle;
- (void)kzPrepare;
- (NSString *)kzBuiltinName;
- (NSString *)kzSelectionKey;
- (NSString *)kzCurrentName;
- (NSArray<NSString *> *)kzCustomNames;
- (void)kzDeleteCustomName:(NSString *)name;
- (void)kzImport;
- (void)kzHandlePickedURLs:(NSArray<NSURL *> *)urls;
- (void)kzReloadList;
@end

@implementation KZPickListController

- (NSString *)kzGroupTitle { return @""; }
- (void)kzPrepare {}
- (NSString *)kzBuiltinName { return @""; }
- (NSString *)kzSelectionKey { return @""; }
- (NSString *)kzCurrentName { return [self kzBuiltinName]; }
- (NSArray<NSString *> *)kzCustomNames { return @[]; }
- (void)kzDeleteCustomName:(NSString *)name { (void)name; }
- (void)kzImport {}
- (void)kzHandlePickedURLs:(NSArray<NSURL *> *)urls { (void)urls; }

- (id)specifiers {
    if (_specifiers == nil) {
        [self kzPrepare];
        NSMutableArray *arr = [NSMutableArray array];
        [arr addObject:[PSSpecifier groupSpecifierWithName:[self kzGroupTitle]]];

        NSArray<NSString *> *names = [self kzCustomNames];
        NSString *cur = [self kzCurrentName];

        NSMutableArray<NSString *> *all = [NSMutableArray arrayWithObject:[self kzBuiltinName]];
        [all addObjectsFromArray:names];

        for (NSInteger i = 0; i < (NSInteger)all.count; i++) {
            NSString *name = all[i];
            NSString *title = [name isEqualToString:cur] ? [@"✓  " stringByAppendingString:name] : name;
            PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:title
                                                            target:self set:nil get:nil detail:nil
                                                              cell:PSButtonCell edit:nil];
            [s setButtonAction:@selector(kzPickCell:)];
            [s setProperty:@(i) forKey:@"kzIndex"];
            [s setProperty:name forKey:@"kzName"];
            [arr addObject:s];
        }

        PSSpecifier *imp = [PSSpecifier preferenceSpecifierNamed:@"导入素材"
                                                          target:self set:nil get:nil detail:nil
                                                            cell:PSButtonCell edit:nil];
        [imp setButtonAction:@selector(kzImport)];
        [arr addObject:imp];

        _specifiers = arr;
    }
    if (!_kzLongPressed) {
        _kzLongPressed = YES;
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(kzLongPress:)];
        lp.minimumPressDuration = 0.6;
        [self.table addGestureRecognizer:lp];
    }
    return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _specifiers = nil;
    [self reloadSpecifiers];
}

// 2.0.22：导入完成回到主线程刷新列表
- (void)kzReloadList {
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)kzPickCell:(id)sender {
    NSString *name = nil;
    @try {
        if ([sender respondsToSelector:@selector(propertyForKey:)]) name = [sender propertyForKey:@"kzName"];
        if (![name isKindOfClass:[NSString class]] && [sender isKindOfClass:[UITableViewCell class]]) {
            id sp = nil;
            @try { sp = [(UITableViewCell *)sender valueForKey:@"specifier"]; } @catch (...) {}
            if ([sp respondsToSelector:@selector(propertyForKey:)]) name = [sp propertyForKey:@"kzName"];
        }
    } @catch (...) {}
    if (![name isKindOfClass:[NSString class]] || name.length == 0) return;

    if ([name isEqualToString:[self kzBuiltinName]]) KZPrefClear([self kzSelectionKey]);
    else KZPrefSet([self kzSelectionKey], name);
    KZPost();
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)kzLongPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    CGPoint pt = [g locationInView:self.table];
    NSIndexPath *ip = [self.table indexPathForRowAtPoint:pt];
    if (!ip) return;
    NSArray<NSString *> *names = [self kzCustomNames];
    if (ip.row <= 0) return;                          // row 0 = 内置素材，不能删
    if (ip.row > (NSInteger)names.count) return;      // 最后一行是「导入素材」
    _kzEditMode = YES;
    _specifiers = nil;
    [self reloadSpecifiers];
    if (!self.navigationItem.rightBarButtonItem) {
        self.navigationItem.rightBarButtonItem =
            [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                          target:self
                                                          action:@selector(kzExitEdit)];
    }
}

- (void)kzExitEdit {
    _kzEditMode = NO;
    self.navigationItem.rightBarButtonItem = nil;
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)tableView:(UITableView *)tv willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)ip {
    if (!_kzEditMode) { cell.accessoryView = nil; return; }
    NSArray<NSString *> *names = [self kzCustomNames];
    if (ip.row <= 0) { cell.accessoryView = nil; return; }
    if (ip.row > (NSInteger)names.count) { cell.accessoryView = nil; return; }
    UIButton *minus = [UIButton buttonWithType:UIButtonTypeCustom];
    minus.frame = CGRectMake(0, 0, 26, 26);
    minus.backgroundColor = [UIColor colorWithRed:1.0 green:0.23 blue:0.19 alpha:1.0];
    minus.layer.cornerRadius = 13;
    minus.clipsToBounds = YES;
    [minus setTitle:@"\u2212" forState:UIControlStateNormal];
    [minus setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    minus.titleLabel.font = [UIFont boldSystemFontOfSize:20];
    minus.tag = 9000 + ip.row;
    [minus addTarget:self action:@selector(kzDeleteRow:) forControlEvents:UIControlEventTouchUpInside];
    cell.accessoryView = minus;
}

- (void)kzDeleteRow:(UIButton *)b {
    NSInteger row = b.tag - 9000;
    NSArray<NSString *> *names = [self kzCustomNames];
    NSInteger ci = row - 1;
    if (ci < 0 || ci >= (NSInteger)names.count) return;
    NSString *name = names[ci];
    [self kzDeleteCustomName:name];
    if ([[self kzCurrentName] isEqualToString:name]) KZPrefClear([self kzSelectionKey]);
    KZPost();
    _specifiers = nil;
    [self reloadSpecifiers];
    if ([self kzCustomNames].count == 0) [self kzExitEdit];
}

- (void)documentPicker:(UIDocumentPickerViewController *)c didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    [self kzHandlePickedURLs:urls];
}

@end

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
            [ss kzReloadList];
            NSString *msg = [NSString stringWithFormat:@"导入了 %ld 个素材", (long)ok];
            if (ow > 0) msg = [msg stringByAppendingFormat:@"（同名覆盖 %ld 个）", (long)ow];
            KZShowAlert(ss, @"导入成功", msg);
        });
    });
}
@end

#pragma mark - 跳舞素材（zip 导入 + 目录切换）

// 找/建一个能写的目录放跳舞素材：优先 /var/mobile/DynamicIsland/dance_sets，
// 不行就退到设置 App 自己的 Documents/kzsa_dance_sets（并记住到 danceRoot）
NSString *KZDanceRootEnsure(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *cands = [NSMutableArray array];
    NSString *saved = KZPrefStr(kKZKeyDanceRoot);
    if ([saved isKindOfClass:[NSString class]] && saved.length) [cands addObject:saved];
    [cands addObject:@"/var/mobile/DynamicIsland/dance_sets"];
    [cands addObject:@"/var/jb/var/mobile/DynamicIsland/dance_sets"];
    NSArray *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    if (docs.count) [cands addObject:[docs[0] stringByAppendingPathComponent:@"kzsa_dance_sets"]];

    for (NSString *c in cands) {
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:c isDirectory:&isDir]) {
            [fm createDirectoryAtPath:c withIntermediateDirectories:YES attributes:nil error:nil];
        }
        if (KZDirWritable(c)) {
            if (!saved || ![c isEqualToString:saved]) KZPrefSet(kKZKeyDanceRoot, c);
            return c;
        }
    }
    return nil;
}

NSArray<NSString *> *KZDanceSetNames(void) {
    NSString *root = KZPrefStr(kKZKeyDanceRoot);
    if (![root isKindOfClass:[NSString class]] || root.length == 0) return @[];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *items = [fm contentsOfDirectoryAtPath:root error:nil];
    NSMutableArray *a = [NSMutableArray array];
    for (NSString *n in items) {
        if ([n hasPrefix:@"."]) continue;
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:[root stringByAppendingPathComponent:n] isDirectory:&isDir] && isDir) [a addObject:n];
    }
    return [a sortedArrayUsingSelector:@selector(compare:)];
}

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


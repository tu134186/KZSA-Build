#import "KZPrefsCommon.h"
#import <objc/message.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <sys/sysctl.h>

id KZPrefRaw(NSString *key) {
    CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)KZ_DOMAIN);
    return v ? (__bridge_transfer id)v : nil;
}
NSString *KZPrefStr(NSString *key) {
    id v = KZPrefRaw(key);
    if (!v) return nil;
    if ([v isKindOfClass:[NSString class]]) return v;
    return [NSString stringWithFormat:@"%@", v];
}
void KZPrefSet(NSString *key, id value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, (__bridge CFStringRef)KZ_DOMAIN);
    CFPreferencesAppSynchronize((__bridge CFStringRef)KZ_DOMAIN);
}
void KZPrefClear(NSString *key) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, NULL, (__bridge CFStringRef)KZ_DOMAIN);
    CFPreferencesAppSynchronize((__bridge CFStringRef)KZ_DOMAIN);
}
void KZPost(void) { notify_post(KZ_NOTIFY); }

// 偏好键名集中管理（字符串值与原代码逐字一致）
NSString *const kKZKeyEnabled = @"enabled";
NSString *const kKZKeyHideDot = @"hideDot";
NSString *const kKZKeyBreathe = @"breathe";
NSString *const kKZKeyBreatheDur = @"breatheDur";
NSString *const kKZKeyBreatheMin = @"breatheMin";
NSString *const kKZKeyScale = @"scale";
NSString *const kKZKeyOffX = @"offX";
NSString *const kKZKeyOffY = @"offY";
NSString *const kKZKeyDuration = @"duration";
NSString *const kKZKeyEyeRoot = @"eyeRoot";
NSString *const kKZKeyEyeSet = @"eyeSet";
NSString *const kKZKeyEyeCustomItems = @"eyeCustomItems";
NSString *const kKZKeyEyeOrder = @"eyeOrder";
NSString *const kKZKeyEyePreset = @"eyePreset";
NSString *const kKZKeyDanceRoot = @"danceRoot";
NSString *const kKZKeyDanceSet = @"danceSet";
NSString *const kKZKeyDanceSpeed = @"danceSpeed";
NSString *const kKZKeyDanceOn = @"danceOn";
NSString *const kKZKeyStretchOn = @"stretchOn";
NSString *const kKZKeyReverseSpin = @"reverseSpin";
NSString *const kKZKeyDanceScale = @"danceScale";
NSString *const kKZKeyDanceOffX = @"danceOffX";
NSString *const kKZKeyDanceOffY = @"danceOffY";
NSString *const kKZKeyDiagMode = @"diagMode";
NSString *const kKZKeyRandomEye = @"randomEye";
NSString *const kKZKeyRandomDance = @"randomDance";
NSString *const kKZKeyRecVibrate = @"recVibrate";
NSString *const kKZKeyMusicEye = @"musicEye";


void KZShowAlert(UIViewController *vc, NSString *title, NSString *msg) {
    if (!vc) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIAlertController *a = [UIAlertController alertControllerWithTitle:title
                                                                   message:msg
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [vc presentViewController:a animated:YES completion:nil];
    });
}

#pragma mark - 文件选择 / 图片处理

NSArray *KZImagePickTypes(void) {
    NSMutableArray *types = [NSMutableArray array];
    Class UTTypeCls = NSClassFromString(@"UTType");
    if (UTTypeCls && [UTTypeCls respondsToSelector:@selector(typeWithIdentifier:)]) {
        for (NSString *ident in @[@"public.png", @"public.jpeg", @"public.heic", @"public.image"]) {
            id t = ((id (*)(id, SEL, id))objc_msgSend)(UTTypeCls, @selector(typeWithIdentifier:), ident);
            if (t) [types addObject:t];
        }
    }
    return types;
}

NSArray *KZZipPickTypes(void) {
    NSMutableArray *types = [NSMutableArray array];
    Class UTTypeCls = NSClassFromString(@"UTType");
    if (UTTypeCls && [UTTypeCls respondsToSelector:@selector(typeWithIdentifier:)]) {
        for (NSString *ident in @[@"public.zip-archive", @"com.pkware.zip-archive", @"public.archive"]) {
            id t = ((id (*)(id, SEL, id))objc_msgSend)(UTTypeCls, @selector(typeWithIdentifier:), ident);
            if (t) [types addObject:t];
        }
    }
    return types;
}

UIDocumentPickerViewController *KZMakeDocPicker(NSArray *types) {
    if (!types.count) return nil;
    UIDocumentPickerViewController *d = nil;
    if ([UIDocumentPickerViewController instancesRespondToSelector:@selector(initForOpeningContentTypes:asCopy:)]) {
        d = ((id (*)(id, SEL, id, BOOL))objc_msgSend)([UIDocumentPickerViewController alloc],
                                                      @selector(initForOpeningContentTypes:asCopy:), types, YES);
    } else if ([UIDocumentPickerViewController instancesRespondToSelector:@selector(initForOpeningContentTypes:)]) {
        d = ((id (*)(id, SEL, id))objc_msgSend)([UIDocumentPickerViewController alloc],
                                                @selector(initForOpeningContentTypes:), types);
    }
    return d;
}

// 跳舞素材：保留透明通道，最长边缩到 256（不放大）
UIImage *KZNormalizeFrame(UIImage *img) {
    if (!img || !img.CGImage) return nil;
    CGFloat w = img.size.width, h = img.size.height;
    if (w <= 0 || h <= 0) return nil;
    CGFloat sc = MIN(1.0, 256.0 / MAX(w, h));
    CGSize outSize = CGSizeMake(floor(w * sc), floor(h * sc));
    if (outSize.width < 1) outSize.width = 1;
    if (outSize.height < 1) outSize.height = 1;
    UIImage *norm = img;
    if (img.imageOrientation != UIImageOrientationUp) {
        UIGraphicsBeginImageContextWithOptions(img.size, NO, 1.0);
        [img drawInRect:CGRectMake(0, 0, img.size.width, img.size.height)];
        norm = UIGraphicsGetImageFromCurrentImageContext() ?: img;
        UIGraphicsEndImageContext();
    }
    UIGraphicsBeginImageContextWithOptions(outSize, NO, 1.0);
    [norm drawInRect:CGRectMake(0, 0, outSize.width, outSize.height)];
    UIImage *res = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return res ?: norm;
}

#pragma mark - 图片扩展名 / 目录可写判断

BOOL KZIsImageExt(NSString *name) {
    static NSSet *exts = nil;
    if (!exts) exts = [NSSet setWithArray:@[@"png", @"jpg", @"jpeg", @"heic", @"heif", @"gif", @"bmp", @"tif", @"tiff"]];
    return [exts containsObject:[name pathExtension].lowercaseString];
}

BOOL KZDirWritable(NSString *dir) {
    if (!dir.length) return NO;
    NSString *p = [dir stringByAppendingPathComponent:@".kzwrite"];
    BOOL ok = [[NSData data] writeToFile:p atomically:YES];
    if (ok) [[NSFileManager defaultManager] removeItemAtPath:p error:nil];
    return ok;
}


#pragma mark - 左岛素材（内置「鼬」+ eye_sets 文件式素材）


NSString *KZEyeRootExisting(void) {
    NSString *saved = KZPrefStr(kKZKeyEyeRoot);
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    if ([saved isKindOfClass:[NSString class]] && saved.length &&
        [fm fileExistsAtPath:saved isDirectory:&isDir] && isDir) return saved;
    NSArray *cands = @[ @"/var/mobile/DynamicIsland/eye_sets",
                        @"/var/jb/var/mobile/DynamicIsland/eye_sets" ];
    for (NSString *p in cands) {
        if ([fm fileExistsAtPath:p isDirectory:&isDir] && isDir) return p;
    }
    return nil;
}

NSString *KZEyeRootEnsure(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *cands = [NSMutableArray array];
    NSString *saved = KZPrefStr(kKZKeyEyeRoot);
    if ([saved isKindOfClass:[NSString class]] && saved.length) [cands addObject:saved];
    [cands addObject:@"/var/mobile/DynamicIsland/eye_sets"];
    [cands addObject:@"/var/jb/var/mobile/DynamicIsland/eye_sets"];
    NSArray *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    if (docs.count) [cands addObject:[docs[0] stringByAppendingPathComponent:@"kzsa_eye_sets"]];
    for (NSString *c in cands) {
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:c isDirectory:&isDir]) {
            [fm createDirectoryAtPath:c withIntermediateDirectories:YES attributes:nil error:nil];
        }
        if (KZDirWritable(c)) {
            if (!saved || ![c isEqualToString:saved]) KZPrefSet(kKZKeyEyeRoot, c);
            return c;
        }
    }
    return nil;
}

static BOOL KZEyeIsImageFile(NSString *f) {
    NSString *ext = [f pathExtension].lowercaseString;
    return [ext isEqualToString:@"png"] || [ext isEqualToString:@"jpg"] || [ext isEqualToString:@"jpeg"];
}

// eye_sets 里的素材名（不含内置「鼬」）：按 eyeOrder 的先后，其余按名字排
NSArray<NSString *> *KZEyeFileNames(void) {
    NSString *root = KZEyeRootExisting();
    if (!root) return @[];
    NSArray *items = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:root error:nil];
    NSMutableArray *names = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *f in items) {
        if ([f hasPrefix:@"."]) continue;
        NSString *full = [root stringByAppendingPathComponent:f];
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:full isDirectory:&isDir]) continue;
        if (isDir) {
            // 2.0.27：动态写轮眼素材目录 <名字>/frame1.png ...
            if ([fm fileExistsAtPath:[full stringByAppendingPathComponent:@"frame1.png"]] && ![names containsObject:f]) [names addObject:f];
            continue;
        }
        if (!KZEyeIsImageFile(f)) continue;
        NSString *nm = [f stringByDeletingPathExtension];
        if (!nm.length || [nm isEqualToString:KZ_EYE_BUILTIN]) continue;
        if (![names containsObject:nm]) [names addObject:nm];
    }
    id order = KZPrefRaw(kKZKeyEyeOrder);
    if ([order isKindOfClass:[NSArray class]]) {
        NSMutableArray *sorted = [NSMutableArray array];
        for (id o in (NSArray *)order) {
            if ([o isKindOfClass:[NSString class]] && [names containsObject:o]) {
                [sorted addObject:o];
                [names removeObject:o];
            }
        }
        [names sortUsingSelector:@selector(localizedStandardCompare:)];
        [sorted addObjectsFromArray:names];
        return sorted;
    }
    return [names sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

NSString *KZEyeSelName(void) {
    NSString *n = KZPrefStr(kKZKeyEyeSet);
    if (![n isKindOfClass:[NSString class]] || n.length == 0) return KZ_EYE_BUILTIN;
    return n;
}

void KZEyeOrderAdd(NSString *name) {
    if (!name.length || [name isEqualToString:KZ_EYE_BUILTIN]) return;
    NSMutableArray *ord = [NSMutableArray array];
    id cur = KZPrefRaw(kKZKeyEyeOrder);
    if ([cur isKindOfClass:[NSArray class]]) [ord addObjectsFromArray:(NSArray *)cur];
    if (![ord containsObject:name]) {
        [ord addObject:name];
        KZPrefSet(kKZKeyEyeOrder, ord);
    }
}

void KZEyeOrderRemove(NSString *name) {
    id cur = KZPrefRaw(kKZKeyEyeOrder);
    if (![cur isKindOfClass:[NSArray class]] || !name.length) return;
    NSMutableArray *o2 = [cur mutableCopy];
    [o2 removeObject:name];
    KZPrefSet(kKZKeyEyeOrder, o2);
}

// 写轮眼图片：保留透明底，最长边超过 320 就缩到 320，统一存 PNG
UIImage *KZNormalizeEye(UIImage *img) {
    if (!img || !img.CGImage) return nil;
    CGSize sz = img.size;
    if (sz.width <= 0 || sz.height <= 0) return nil;
    CGFloat maxSide = MAX(sz.width, sz.height);
    CGFloat sc = maxSide > 320.0 ? 320.0 / maxSide : 1.0;
    CGSize outSz = CGSizeMake(floor(sz.width * sc), floor(sz.height * sc));
    if (outSz.width < 1) outSz.width = 1;
    if (outSz.height < 1) outSz.height = 1;
    UIGraphicsBeginImageContextWithOptions(outSz, NO, 1.0);
    [img drawInRect:CGRectMake(0, 0, outSz.width, outSz.height)];
    UIImage *res = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return res ?: img;
}

NSString *KZEyeFilePath(NSString *name) {
    if (!name.length) return nil;
    NSString *root = KZEyeRootExisting();
    if (!root) return nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *ext in @[@"png", @"jpg", @"jpeg"]) {
        NSString *p = [root stringByAppendingPathComponent:[name stringByAppendingPathExtension:ext]];
        if ([fm fileExistsAtPath:p]) return p;
    }
    return nil;
}

void KZEyeMigrateLegacy(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;

    static NSArray *oldNames = nil;
    if (!oldNames) oldNames = @[@"单勾玉", @"双勾玉", @"鼬", @"佐助", @"带土", @"止水", @"泉奈", @"斑"];

    id items = KZPrefRaw(kKZKeyEyeCustomItems);
    NSMutableArray *namesByIdx = [NSMutableArray array];
    if ([items isKindOfClass:[NSArray class]] && [(NSArray *)items count]) {
        NSString *root = KZEyeRootEnsure();
        if (root) {
            for (id it in (NSArray *)items) {
                if (![it isKindOfClass:[NSDictionary class]]) continue;
                NSString *nm = ((NSDictionary *)it)[@"name"];
                NSString *b64 = ((NSDictionary *)it)[@"b64"];
                if (![nm isKindOfClass:[NSString class]] || !nm.length) {
                    nm = [NSString stringWithFormat:@"素材 %ld", (long)(namesByIdx.count + 1)];
                }
                if ([nm isEqualToString:KZ_EYE_BUILTIN]) nm = [nm stringByAppendingString:@"2"];
                [namesByIdx addObject:nm];
                if (![b64 isKindOfClass:[NSString class]] || b64.length < 200) continue;
                NSData *d = [[NSData alloc] initWithBase64EncodedString:b64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
                UIImage *u = d.length > 200 ? [UIImage imageWithData:d] : nil;
                if (!u) continue;
                UIImage *out = KZNormalizeEye(u);
                NSData *png = out ? UIImagePNGRepresentation(out) : nil;
                if (!png.length) continue;
                NSString *path = [root stringByAppendingPathComponent:[nm stringByAppendingPathExtension:@"png"]];
                if ([png writeToFile:path atomically:YES]) KZEyeOrderAdd(nm);
            }
            KZPrefClear(kKZKeyEyeCustomItems);
        }
    }

    id ep = KZPrefRaw(kKZKeyEyePreset);
    if (ep) {
        NSInteger idx = [ep integerValue];
        NSString *nm = nil;
        if (idx >= 0 && idx < 8) nm = oldNames[idx];
        else if (idx >= 8 && (idx - 8) < (NSInteger)namesByIdx.count) nm = namesByIdx[idx - 8];
        if ([nm isKindOfClass:[NSString class]] && nm.length) {
            if ([nm isEqualToString:KZ_EYE_BUILTIN]) KZPrefClear(kKZKeyEyeSet);
            else KZPrefSet(kKZKeyEyeSet, nm);
        }
        KZPrefClear(kKZKeyEyePreset);
    }
}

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

#pragma mark - 诊断信息（2.0.26）

NSString *KZDiagValue(NSString *key) {
    CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)KZ_DIAG_DOMAIN);
    if (!v) return nil;
    id o = (__bridge_transfer id)v;
    if ([o isKindOfClass:[NSString class]]) return o;
    return [NSString stringWithFormat:@"%@", o];
}

static NSInteger KZDiagFrameCount(NSString *dname) {
    NSString *dir = nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([dname isEqualToString:KZ_DANCE_BUILTIN]) {
        for (NSString *p in @[ @"/var/mobile/DynamicIsland/dance",
                               @"/var/jb/var/mobile/DynamicIsland/dance",
                               @"/var/jb/Library/DynamicIsland/dance" ]) {
            BOOL isDir = NO;
            if ([fm fileExistsAtPath:p isDirectory:&isDir] && isDir) { dir = p; break; }
        }
    } else {
        NSString *root = KZPrefStr(kKZKeyDanceRoot);
        if ([root isKindOfClass:[NSString class]] && root.length) dir = [root stringByAppendingPathComponent:dname];
    }
    if (!dir.length) return 0;
    NSArray *items = [fm contentsOfDirectoryAtPath:dir error:nil];
    NSInteger n = 0;
    for (NSString *f in items) {
        if ([f hasPrefix:@"replay"] && [[f pathExtension].lowercaseString isEqualToString:@"png"]) n++;
    }
    return n;
}

NSString *KZDiagSummaryText(void) {
    NSString *ver = KZDiagValue(@"ver");
    if (!ver.length) ver = @"未知";
    char mach[256] = {0};
    size_t sz = sizeof(mach);
    NSString *model = nil;
    if (sysctlbyname("hw.machine", mach, &sz, NULL, 0) == 0 && mach[0]) model = [NSString stringWithUTF8String:mach];
    if (!model.length) model = [UIDevice currentDevice].model ?: @"iPhone";
    NSString *sysver = [UIDevice currentDevice].systemVersion ?: @"?";
    CGFloat sw = 0;
    @try { sw = CGRectGetWidth([UIScreen mainScreen].bounds); } @catch (id e) {}
    NSString *eye = KZEyeSelName();
    NSString *dname = KZPrefStr(kKZKeyDanceSet);
    if (![dname isKindOfClass:[NSString class]] || !dname.length) dname = KZ_DANCE_BUILTIN;
    NSInteger frames = KZDiagFrameCount(dname);
    NSString *caught = KZDiagValue(@"caught");
    if (!caught.length) caught = @"caught n=0 last=-";
    NSString *lastRec = KZDiagValue(@"lastRec");
    if (!lastRec.length) lastRec = @"-";
    return [NSString stringWithFormat:@"版本      %@\n机型      %@ · iOS %@\n屏幕宽    %.0f pt\n当前左岛  %@\n当前右岛  %@（%ld 帧）\n异常计数  %@\n上次录屏  %@",
            ver, model, sysver, sw, eye, dname, (long)frames, caught, lastRec];
}

NSString *KZDiagLogText(void) {
    NSString *cvlog = KZDiagValue(@"cvlog") ?: @"";
    NSString *dump = KZDiagValue(@"dump") ?: @"";
    NSMutableString *all = [NSMutableString string];
    if (dump.length) [all appendString:dump];
    if (cvlog.length) [all appendString:cvlog];
    if (!all.length) return @"（暂无日志）\n打开「诊断模式」后会记录注入 / 拉伸 / 跳舞过程；异常计数始终记录。";
    NSString *out = all;
    if (out.length > 2000) out = [out substringFromIndex:out.length - 2000];
    return out;
}

void KZDiagClearLogs(void) {
    CFPreferencesSetAppValue(CFSTR("cvlog"), NULL, (__bridge CFStringRef)KZ_DIAG_DOMAIN);
    CFPreferencesSetAppValue(CFSTR("dump"), NULL, (__bridge CFStringRef)KZ_DIAG_DOMAIN);
    CFPreferencesSetAppValue(CFSTR("caught"), NULL, (__bridge CFStringRef)KZ_DIAG_DOMAIN);
    CFPreferencesSetAppValue(CFSTR("lastRec"), NULL, (__bridge CFStringRef)KZ_DIAG_DOMAIN);
    CFPreferencesAppSynchronize((__bridge CFStringRef)KZ_DIAG_DOMAIN);
    @try {
        [[NSFileManager defaultManager] removeItemAtPath:@"/var/mobile/DynamicIsland/cvlog.txt" error:nil];
    } @catch (id e) {}
}

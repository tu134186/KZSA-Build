#import <UIKit/UIKit.h>
#import "WaveColor/MRWRWaveformSettingsController.h"
#import "DISaoqiangPatch.h"
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <PhotosUI/PhotosUI.h>
#import <spawn.h>
#include <dlfcn.h>
#include <sys/sysctl.h>
#include <signal.h>
#include <string.h>
#include <notify.h>
#include "../DIVersion.h"   /* 3.0.28: 版本号唯一来源(与 Tweak.mm 共用) */

/* 2.2.25: 字体颜色相关页面统一背景 —— 之前色块页/预览卡/调色页各用各的灰白,
   视觉上"分裂"。现在统一: 页面 = 分组灰底, 卡片 = 白底圆角, 输入框 = 浅灰。 */
#define DI_PAGE_BG   [UIColor systemGroupedBackgroundColor]
#define DI_CARD_BG   [UIColor secondarySystemGroupedBackgroundColor]
#define DI_FIELD_BG  [UIColor tertiarySystemGroupedBackgroundColor]

static NSString *const kDomain = @"com.abgg332.driftisland";


/* 2.6.25: 设置页底部显示的版本号 —— 3.0.28 起统一取 DIVersion.h, 不再单独写死 */
static NSString *const DI_VERSION_STR = DI_VERSION;
/* 2.6.10: 专辑光晕遮罩 —— 与 Tweak 侧 DIAlbumMask.h 保持一致 */
static NSString *const kDIAlbumMaskKey = @"diAlbumMaskAsset";
/* 3.0.40: 控制中心播放器的遮罩 —— 与岛上那颗**分开的两套键**, 互不影响。
   PlayerMaskOn/PlayerMaskAsset 与 maskOn/diAlbumMaskAsset 是独立的两组。 */
static NSString *const kDIPlayerMaskKey = @"PlayerMaskAsset";
static NSString *const kDIPlayerMaskOnKey = @"PlayerMaskOn";
static NSString *const kDIMaskRoot = @"/var/mobile/灵动岛/遮罩素材";
/* 2.7.0: 壁纸素材目录 —— png/jpg/mp4, 浅色深色各选一个 */
static NSString *const kDIWallpaperRoot = @"/var/mobile/灵动岛/壁纸素材";

/* 2.6.11: 通用字符串排序 —— 不用 sortedArrayUsingSelector:@selector(localizedCompare),
   它在部分系统上会对 __NSCFString 抛 unrecognized selector("点遮罩素材闪退"的根因)。 */
static NSArray<NSString *> *diSortStrs(NSArray *arr);

/* 偏好字符串读写 */
static NSString *readPrefString(NSString *key) {
    if (!key.length) return nil;
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
    return [v isKindOfClass:NSString.class] ? (NSString *)v : nil;
}
__attribute__((unused)) static BOOL readPrefBool(NSString *key, BOOL def) {   /* 2.7.32 */
    if (!key.length) return def;
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
    if ([v isKindOfClass:NSNumber.class]) return [(NSNumber *)v boolValue];
    if ([v isKindOfClass:NSString.class]) return [(NSString *)v boolValue];
    return def;
}
__attribute__((unused)) static NSInteger readPrefInt(NSString *key, NSInteger def) {   /* 2.8.0 */
    if (!key.length) return def;
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
    if ([v isKindOfClass:NSNumber.class]) return [(NSNumber *)v integerValue];
    if ([v isKindOfClass:NSString.class]) return [(NSString *)v integerValue];
    return def;
}
static void writePrefString(NSString *value, NSString *key) {
    if (!key.length) return;
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)(value ?: @""),
                             (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
}
static NSString *const kNotifyStr = @"com.abgg332.driftisland.reload";
static NSString *const kMaterialDir = @"/var/mobile/灵动岛";
static NSString *const kFrameDir = @"/var/mobile/灵动岛/帧率素材";
static NSString *const kMaskDir = @"/var/mobile/灵动岛/遮罩素材"; // 2.6.4: 遮罩素材(图片)

/* 现场日志: 不受日志开关控制, 设置页崩溃时也要留痕(与 Tweak.mm 的 DI_STEP 同一格式)
   3.0.18: 与主 tweak 同一套性能修复 —— 旧实现每行新建 NSDateFormatter(毫秒级开销)
   + 每行开/关一次文件句柄。设置页一次构建要写 30+ 行, 快速操作时每秒上千行,
   同步落盘直接把设置页和整个系统日志文件写路径拖死。现在:
   formatter 全局一个、句柄常驻、每秒限 25 行(溢出补一条汇总)。 */
static void diStep(NSString *fmt, ...) NS_FORMAT_FUNCTION(1,2);
static void diStep(NSString *fmt, ...) {
    va_list args; va_start(args, fmt);
    NSString *line = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);
    static NSDateFormatter *df = nil;
    static dispatch_once_t fonce;
    dispatch_once(&fonce, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath:kMaterialDir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions: @0777} error:NULL];
        df = [NSDateFormatter new];
        df.dateFormat = @"yyyy-MM-dd HH:mm:ss";
        df.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    });
    static int n = 0; static int dropped = 0; static CFAbsoluteTime sec = 0;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    NSString *dropNote = nil;
    if (now - sec >= 1.0) {
        if (dropped > 0) dropNote = [NSString stringWithFormat:@"(上一秒省略 %d 行)", dropped];
        dropped = 0; sec = now; n = 0;
    }
    if (n >= 25) { dropped++; return; }
    n++;
    NSString *path = [kMaterialDir stringByAppendingPathComponent:@"driftisland.log"];
    NSString *out = [NSString stringWithFormat:@"[%@] [现场] %@%@\n", [df stringFromDate:[NSDate date]], line,
                     dropNote ?: @""];
    NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!h) { [out writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL]; return; }
    @try { [h seekToEndOfFile]; [h writeData:[out dataUsingEncoding:NSUTF8StringEncoding]]; } @catch (__unused NSException *e) {}
    [h closeFile];
}

/* 2.2.50: 通用视频扫描(小岛/展开用主目录, 录屏用录屏目录) */
/* 2.7.1: 壁纸素材枚举 —— png / jpg / jpeg / mp4, 最多往下钻 3 层(和 Tweak 侧 diWallpaperList 一致) */
static NSArray<NSString *> *diWallpaperFilesIn(NSString *base, NSInteger maxDepth) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:base isDirectory:&isDir] || !isDir) return out;
    NSMutableArray<NSString *> *queue = [NSMutableArray arrayWithObject:@""];
    int guard = 0;
    while (queue.count && guard++ < 200) {
        NSString *rel = queue.firstObject;
        [queue removeObjectAtIndex:0];
        NSInteger depth = rel.length ? ([rel componentsSeparatedByString:@"/"].count) : 0;
        NSString *full = rel.length ? [base stringByAppendingPathComponent:rel] : base;
        for (NSString *name in diSortStrs([fm contentsOfDirectoryAtPath:full error:NULL])) {
            if (![name isKindOfClass:NSString.class] || [name hasPrefix:@"."]) continue;
            NSString *childRel = rel.length ? [rel stringByAppendingPathComponent:name] : name;
            NSString *childFull = [base stringByAppendingPathComponent:childRel];
            BOOL d = NO;
            if (![fm fileExistsAtPath:childFull isDirectory:&d]) continue;
            if (!d) {
                NSString *e = name.pathExtension.lowercaseString;
                if ([e isEqualToString:@"png"] || [e isEqualToString:@"jpg"] ||
                    [e isEqualToString:@"jpeg"] || [e isEqualToString:@"mp4"]) [out addObject:childRel];
            } else if (depth < 3) {
                [queue addObject:childRel];
            }
        }
    }
    return out;
}

static NSArray<NSString *> *diWallpaperFiles(void) { return diWallpaperFilesIn(kDIWallpaperRoot, 3); }

/* 2.7.32: 壁纸深浅合并成一套, 素材一律放总目录 /var/mobile/灵动岛/壁纸素材,
   扫描用 diWallpaperFiles()(含历史 浅色/ 深色/ 子目录里的老素材)。 */
static BOOL diWallpaperIsVideoName(NSString *n) {
    return [n.pathExtension.lowercaseString isEqualToString:@"mp4"];
}

static NSArray<NSString *> *videoFilesIn(NSString *dir) {
    NSArray *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL] ?: @[];
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *f in files) {
        NSString *ext = f.pathExtension.lowercaseString;
        if ([ext isEqualToString:@"mp4"] || [ext isEqualToString:@"mov"] || [ext isEqualToString:@"m4v"])
            [out addObject:f];
    }
    /* 2.6.11: 不用 sortUsingSelector:localizedCompare: —— 对 __NSCFString 会抛
       unrecognized selector(点素材列表闪退的根因), 统一走 diSortStrs */
    return diSortStrs(out);
}
static NSArray<NSString *> *videoFiles(void) { return videoFilesIn(kMaterialDir); }

/* 2.6.11: 排序用 block 比较器 —— sortedArrayUsingSelector:@selector(localizedCompare)
   在部分系统上会对 __NSCFString 抛 unrecognized selector, 是"点遮罩素材闪退"的根因。
   定义放在所有使用者之前。 */
static NSArray<NSString *> *diSortStrs(NSArray *arr) {
    if (![arr isKindOfClass:NSArray.class]) return @[];
    return [arr sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        NSString *sa = [a isKindOfClass:NSString.class] ? (NSString *)a : @"";
        NSString *sb = [b isKindOfClass:NSString.class] ? (NSString *)b : @"";
        return [sa compare:sb options:NSCaseInsensitiveSearch | NSNumericSearch];
    }];
}

/* 2.6.10: 扫描遮罩素材目录, 返回相对路径("文件夹/子文件夹/文件名")
   2.6.13: 之前只递归一层, 用户把 png 放在两层文件夹里就选不到 → 改成通用递归(最多 4 层) */
static NSArray<NSString *> *DIMaskListAssets(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:kDIMaskRoot isDirectory:&isDir] || !isDir) return out;

    NSMutableArray<NSString *> *queue = [NSMutableArray arrayWithObject:@""];
    int depthGuard = 0;
    while (queue.count && depthGuard++ < 200) {
        NSString *rel = queue.firstObject;
        [queue removeObjectAtIndex:0];
        NSInteger depth = rel.length ? ([rel componentsSeparatedByString:@"/"].count) : 0;
        NSString *full = rel.length ? [kDIMaskRoot stringByAppendingPathComponent:rel] : kDIMaskRoot;
        NSArray<NSString *> *items = diSortStrs([fm contentsOfDirectoryAtPath:full error:NULL]);
        for (NSString *name in items) {
            if (![name isKindOfClass:NSString.class]) continue;
            if ([name hasPrefix:@"."]) continue;
            NSString *childRel = rel.length ? [rel stringByAppendingPathComponent:name] : name;
            NSString *childFull = [kDIMaskRoot stringByAppendingPathComponent:childRel];
            BOOL d = NO;
            if (![fm fileExistsAtPath:childFull isDirectory:&d]) continue;
            if (!d) {
                NSString *ext = name.pathExtension.lowercaseString;
                if ([ext isEqualToString:@"png"] || [ext isEqualToString:@"jpg"] ||
                    [ext isEqualToString:@"jpeg"]) [out addObject:childRel];
            } else if (depth < 3) {
                [queue addObject:childRel];
            }
        }
    }
    return out;
}


/* matMode: 0=小岛素材 1=展开素材 */
static NSInteger indexForKey(NSString *key) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
    if (v) return [v integerValue];
    if (![key isEqualToString:@"videoIndex"]) { /* 兼容旧版单素材键 */ }
    id legacy = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("videoIndex"), (__bridge CFStringRef)kDomain));
    NSInteger idx = legacy ? [legacy integerValue] : 0;
    NSInteger cnt = (NSInteger)videoFiles().count;
    if (cnt == 0) return -1;
    if (idx < 0 || idx >= cnt) return 0;
    return idx;
}

static void diOpenHomeBarPanelWindow(void);   /* 2.5.10 横条颜色面板 */
static void diOpenHomeBarPickWindow(void);    /* 2.5.12 横条配色预设面板 */
static void diCloseBarWindow(void);           /* 2.7.35: 前置声明(安全收掉横条颜色窗口) */
static void diPushPanel(UIViewController *panel, NSString *title, UIWindow **legacyWin);  /* 2.8.36: 前置声明 */
/* 2.8.93: 通知合并(尾部去抖) —— 拖滑杆时每秒几十次写盘+通知, SpringBoard 那边
   每条都跑一遍全量刷新, 主线程被堆满, 看门狗直接把 SpringBoard 干掉(表现为
   "一拖左右就进安全模式")。这里 0.15s 内只放行第一条, 后续合并成"停下来再发一次",
   保证松手后的最终值一定送达。 */
static void diPostReloadRaw(void) {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge CFStringRef)kNotifyStr, NULL, NULL, YES);
}
/* 3.0.56: 特效类键(律动/粒子/频谱条/时间条位移) —— 这些键只影响灵动岛里的
   实时绘制, 不需要重排壁纸/视频/锁屏卡片。给它们一条独立的轻量通知,
   避免拖滑杆时每次都触发 SpringBoard 的全量刷新(那样会直接卡死)。 */
static BOOL diIsFxKey(NSString *key) {
    if (![key isKindOfClass:NSString.class] || !key.length) return NO;
    static NSArray<NSString *> *pfx;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pfx = @[@"Album", @"Rhythm", @"Particle", @"Spectrum", @"Ring", @"ArtworkProgress", @"ArtworkRing", @"ProgressRing"];
    });
    for (NSString *p in pfx) if ([key hasPrefix:p]) return YES;
    return NO;
}
static void diPostFxTune(void) {
    notify_post("com.abgg332.driftisland.fxtune");
}

/* ===== 3.0.66: 特效参数按播放器尺寸独立保存 =====
   实际键 = 原键@当前尺寸(如 AlbumBeatScale@3x2)。当前尺寸与 diNPCurrentSize() 同源
   (PlayerGridVariant 优先, 3x2b 档就存 3x2b; 否则 ModuleSizes; 最后 Size)。
   写: 只写尺寸键; 读: 尺寸键没写过回落原键(老设置继续生效)。 */
static NSString *diNPCurrentSize(void);   /* 定义在播放器入口页段(下方) */
static NSString *diFxSizedKey(NSString *base) {
    if (![base isKindOfClass:NSString.class] || base.length < 1 || [base containsString:@"@"])
        return base;
    return [NSString stringWithFormat:@"%@@%@", base, diNPCurrentSize()];
}
/* 读一个"可能是尺寸键"的键: 先读原样, 没有再回落 @ 前面的原键 */
static id diFxReadSized(NSString *key) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                      (__bridge CFStringRef)kDomain));
    if (v) return v;
    NSRange at = [key rangeOfString:@"@" options:NSBackwardsSearch];
    if (at.location != NSNotFound && at.location > 0) {
        NSString *base = [key substringToIndex:at.location];
        v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)base,
                                                       (__bridge CFStringRef)kDomain));
    }
    return v;
}

static void postReload(void) {
    static CFAbsoluteTime last; static BOOL queued;
    if (!NSThread.isMainThread) { diPostReloadRaw(); return; }
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (!queued && now - last >= 0.15) { last = now; diPostReloadRaw(); return; }
    if (queued) return;
    queued = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.16 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        queued = NO; last = CFAbsoluteTimeGetCurrent(); diPostReloadRaw();
    });
}
/* 2.2.11: 颜色变更通知(取色页/面板共用) —— Tweak 收到后 0.5s 内实时重绘, 主页刷新渐变条 */
static void diColorChangedNotify(void) {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR("com.abgg332.driftisland.colorchanged"), NULL, NULL, YES);
}

/* ===== 2.2.21: 带左右 −/+ 按钮的数值滑杆(歌词岛同款手法) =====
   继承 PSSliderCell, 保留系统滑块与数值显示; 左右各叠一个可点按钮,
   点一下 = 滑块值 ±1 步, 立即写偏好并 reload(实时生效)。 */
/* ===== 2.2.21: 带左右 −/+ 的数值滑杆(歌词岛同款) =====
   Preferences 头文件里 PSSliderCell 不完整, 用运行时动态子类,
   只重写 layoutSubviews + 加两个按钮, 其余完全走系统实现。 */

static void diStepSliderSyncLabel(UITableViewCell *cell);
static void diStepSliderApply(UITableViewCell *cell, double d);
static void diStepSliderDrag(UITableViewCell *cell);

/* 2.2.44: 控件直接挂在 cell 上(回到 2.2.39 的稳定做法), 不再有 diStepBox 中间层。
   之前 2.2.43 引入的自建 box + 跨对象 target 就是"点一下就闪退"的根源:
   UILabel 上加 tap 手势却把 target 设成 cell, 而方法只装在 PSSliderCell 上,
   UILabel 不是那个类 → unrecognized selector, 直接崩。 */
static inline UISlider *diStepBoxSlider(UITableViewCell *cell) {
    return objc_getAssociatedObject(cell, "di_step_slider");
}
static inline id diStepBoxValue(UITableViewCell *cell) {
    return objc_getAssociatedObject(cell, "di_step_val");   /* 可能是 UIButton 也可能是 UILabel */
}

/* 2.2.36: 直接注入参数(帧率组不走 PSSpecifier 的 key/defaults, 由行号自绘) */
static void diStepSeedCache(UITableViewCell *cell, NSString *key, NSString *domain,
                            NSNumber *mn, NSNumber *mx, NSNumber *def, NSString *label);

/* ===== 2.2.35 关键: 不再依赖 [cell specifier] =====

   点 ± 闪退的根因: 我们一直靠 `[cell specifier]` 拿 key/domain,
   但 PSSliderCell 上这个方法在不同 iOS 上行为不一致(有的是别的返回类型),
   通过 objc_msgSend 强转成 PSSpecifier* 就可能拿到脏指针 → 一取属性就崩。
   即使套 @try 也没用, 因为那是野指针访问(EXC_BAD_ACCESS), 不是 ObjC 异常。

   新方案: 布局时把 key/domain/min/max/default 直接存到 cell 上(关联对象),
   ± 按钮只读这些存好的值, 一个 objc_msgSend 都不打 → 不可能崩。 */

/* 3.0.60: 前置声明 —— diStepCacheSpec 里要按 key 兜底步进, 定义在下面 */
static double diStepForKeyOverride(NSString *key);

/* 把 specifier 的关键信息缓存到 cell 上(布局时调用一次) */
static void diStepCacheSpec(UITableViewCell *cell) {
    if (!cell) return;
    /* 3.0.60: **不能**只看"有没有缓存"就早退。
       cell 是复用的 —— 上一行(例如"粒子数量" step=1)被滚出屏幕后,
       同一个 cell 可能拿来显示"粒子大小", 但 di_k_key 还停在旧 key 上,
       于是 diStepOf() 永远拿不到 AlbumParticleSize 的 0.1, 按 + 就是 1 的步进
       (显示上 1 → 2, 用户看到的就是"怎么改都不是 0.1")。
       现在每次都对比 specifier 当前的 key, 变了就整包重写。 */
    PSSpecifier *sp = nil;
    @try {
        if ([cell respondsToSelector:NSSelectorFromString(@"specifier")]) {
            NSMethodSignature *ms = [cell methodSignatureForSelector:NSSelectorFromString(@"specifier")];
            if (ms && ms.numberOfArguments == 2 && ms.methodReturnLength == sizeof(void *)) {
                sp = ((PSSpecifier *(*)(id, SEL))objc_msgSend)(cell, NSSelectorFromString(@"specifier"));
            }
        }
    } @catch (__unused NSException *e) { sp = nil; }
    if (!sp) return;
    @try {
        NSString *k = [sp propertyForKey:@"key"];
        NSString *d = [sp propertyForKey:@"defaults"];
        if (!k.length || !d.length) return;
        NSString *cached = objc_getAssociatedObject(cell, "di_k_key");
        NSNumber *newStep = [sp propertyForKey:@"diStep"];
        id cachedStep = objc_getAssociatedObject(cell, "di_k_step");
        if ([k isEqualToString:cached] && (cachedStep || !newStep)) return;   /* 同一行且 step 没丢 */
        objc_setAssociatedObject(cell, "di_k_key", k, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(cell, "di_k_dom", d, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(cell, "di_k_min", [sp propertyForKey:@"min"], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(cell, "di_k_max", [sp propertyForKey:@"max"], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(cell, "di_k_def", [sp propertyForKey:@"default"], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(cell, "di_k_name", [sp name], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        /* 3.0.60: 按 key 兜底 —— 就算 specifier 上的 diStep 没传下来, 这几行也强制小数步进 */
        double ov = diStepForKeyOverride(k);
        id stp = (ov > 0.0) ? @(ov) : newStep;
        objc_setAssociatedObject(cell, "di_k_step", stp, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (__unused NSException *e) {}
}

/* 2.2.36: 外部直接灌参数(帧率组用)。写完后 diStepCacheSpec 会因为 di_k_key 已存在而早退,
   正好保证不被 [cell specifier] 覆盖。 */
__attribute__((unused))
static void diStepSeedCache(UITableViewCell *cell, NSString *key, NSString *domain,
                            NSNumber *mn, NSNumber *mx, NSNumber *def, NSString *label) {
    if (!cell || !key.length || !domain.length) return;
    objc_setAssociatedObject(cell, "di_k_key", key, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, "di_k_dom", domain, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, "di_k_min", mn, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, "di_k_max", mx, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, "di_k_def", def, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, "di_k_name", label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, "di_k_step", @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

/* 从缓存读当前值 */
static double diStepReadValue(UITableViewCell *cell) {
    NSString *k = objc_getAssociatedObject(cell, "di_k_key");
    NSString *d = objc_getAssociatedObject(cell, "di_k_dom");
    NSNumber *def = objc_getAssociatedObject(cell, "di_k_def");
    if (!k.length || !d.length) return 0;
    CFPreferencesAppSynchronize((__bridge CFStringRef)d);
    id cur = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)k, (__bridge CFStringRef)d));
    if (cur) return [cur doubleValue];
    return def ? [def doubleValue] : 0;
}

/* 3.0.67: 尺寸键(AlbumParticleSize@4x2)剥掉 @尺寸 后缀 —— 步进/展示按原键匹配,
   3.0.66 按尺寸存参数后键全带了 @后缀, 这两个函数还在用 isEqualToString 精确比,
   匹配不上就回落 0.5 —— 用户"0.1 步进怎么又变 0.5 了"就是这里。 */
static NSString *diFxBaseKey(NSString *key) {
    if (![key isKindOfClass:NSString.class] || key.length < 1) return key;
    NSRange at = [key rangeOfString:@"@" options:NSBackwardsSearch];
    if (at.location != NSNotFound && at.location > 0)
        return [key substringToIndex:at.location];
    return key;
}

/* 3.0.57: 按 key 兜底的步进。
   用户反馈"粒子大小 1 之后按一下就变 1.5" —— 说明那一行拿到的步进是 0.5(不是 0.1),
   不管 specifier 上的 diStep 有没有正确落到 cell 上, 这几个键一律强制按小数走。 */
static double diStepForKeyOverride(NSString *key) {
    if (![key isKindOfClass:NSString.class] || !key.length) return 0.0;
    key = diFxBaseKey(key);   /* 3.0.67: 剥 @尺寸 后缀再比 */
    if ([key isEqualToString:@"AlbumParticleSize"]) return 0.1;
    if ([key isEqualToString:@"AlbumParticleStrength"]) return 0.1;
    if ([key isEqualToString:@"AlbumBeatScale"]) return 0.05;
    if ([key isEqualToString:@"RhythmParticleAlpha"]) return 0.05;
    /* 3.0.89: 岛特效 —— 和播放器那几行同一套步进, 不再被系统量化成 0.5 一档
       3.0.90: 幅度/透明也统一成 0.1(用户: "每次增加减少 0.1, 跟播放器的粒子一样") */
    if ([key isEqualToString:@"IslandDotSize"]) return 0.1;
    if ([key isEqualToString:@"IslandDotStrength"]) return 0.1;
    if ([key isEqualToString:@"IslandBeatScale"]) return 0.1;
    if ([key isEqualToString:@"IslandDotAlpha"]) return 0.1;
    return 0.0;
}

/* 3.0.56: 步进值(0.1 这类)。以前这里硬编码 round(v) —— 小数全被抹成整数,
   所以"粒子大小"怎么调都是 0.5 一档。现在按 specifier 的 diStep 走。 */
static double diStepOf(UITableViewCell *cell) {
    NSString *k = objc_getAssociatedObject(cell, "di_k_key");
    double ov = diStepForKeyOverride(k);
    if (ov > 0.0) return ov;
    id st = objc_getAssociatedObject(cell, "di_k_step");
    if ([st isKindOfClass:NSNumber.class]) {
        double d = [st doubleValue];
        if (d > 0.0 && d < 1.0) return d;      /* 0.1 = 小数步进 */
    }
    return 1.0;
}

static NSString *diStepFormat(double v, double step) {
    if (step < 1.0) {
        if (fabs(v - round(v)) < 0.001) return [NSString stringWithFormat:@"%.0f", v];
        return [NSString stringWithFormat:@"%.1f", v];
    }
    return [NSString stringWithFormat:@"%.0f", round(v)];
}

/* 写值 + 限位, 返回最终值 */
static double diStepWriteValue(UITableViewCell *cell, double v) {
    NSString *k = objc_getAssociatedObject(cell, "di_k_key");
    NSString *d = objc_getAssociatedObject(cell, "di_k_dom");
    NSNumber *mn = objc_getAssociatedObject(cell, "di_k_min");
    NSNumber *mx = objc_getAssociatedObject(cell, "di_k_max");
    if (!k.length || !d.length) return v;
    double step = diStepOf(cell);
    if (step < 1.0) v = round(v / step) * step;
    else v = round(v);
    if (mn && v < [mn doubleValue]) v = [mn doubleValue];
    if (mx && v > [mx doubleValue]) v = [mx doubleValue];
    /* 小数步进会有 0.30000000000000004 这种, 收敛到 3 位 */
    v = round(v * 1000.0) / 1000.0;
    CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)@(v),
                             (__bridge CFStringRef)d);
    CFPreferencesAppSynchronize((__bridge CFStringRef)d);
    return v;
}

/* 拖动滑杆: 写偏好 + 刷新数字

   2.2.39 修闪退: 拖动时 ValueChanged 每秒触发几十次, 每次都
   CFPreferencesSetAppValue + CFPreferencesAppSynchronize + postReload(达尔文通知)。
   Preferences 进程和 SpringBoard 会同时抢同一个偏好域 → 写盘互锁, 拖快就崩。
   改法:
     · 拖动过程只更新界面数字, 不写盘
     · 松手(TouchUpInside/Outside)才写入一次, 并只发一次通知
     · 用 CA 事务关掉隐式动画, 避免拖动时布局抖动 */

static void diStepSliderCommit(UITableViewCell *cell) {
    if (!cell) return;
    @try {
        UISlider *slider = diStepBoxSlider(cell);
        if (!slider) return;
        NSNumber *last = objc_getAssociatedObject(cell, "di_drag_last");
        double v = last ? last.doubleValue : slider.value;
        diStepWriteValue(cell, v);
        NSString *k = objc_getAssociatedObject(cell, "di_k_key");
        if (diIsFxKey(k)) diPostFxTune(); else postReload();
        diStepSliderSyncLabel(cell);
    } @catch (__unused NSException *e) {}
}

static void diStepSliderDrag(UITableViewCell *cell) {
    if (!cell) return;
    @try {
        UISlider *slider = diStepBoxSlider(cell);
        if (!slider) return;
        /* 只在界面层显示, 不写盘 —— 松手时由 diStepSliderCommit 落盘 */
        double step = diStepOf(cell);
        double v = slider.value;
        if (step < 1.0) v = round(v / step) * step;
        else v = round(v);
        objc_setAssociatedObject(cell, "di_drag_last", @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        id val = diStepBoxValue(cell);
        NSString *t = diStepFormat(v, step);
        if ([val isKindOfClass:[UIButton class]]) {
            [(UIButton *)val setTitle:t forState:UIControlStateNormal];
        } else if ([val isKindOfClass:[UILabel class]]) {
            [(UILabel *)val setText:t];
        }
    } @catch (__unused NSException *e) {}
}
static void diStepSliderLayout(UITableViewCell *cell) {
    UIView *cv = cell.contentView;
    CGFloat H = cv.bounds.size.height, W = cv.bounds.size.width;
    if (W < 100 || H < 20) return;

    /* 3.0.61: 这一行已经由 DIMiniBaseController 的「单行盒子」(标题 − 滑杆 + 数值)
       渲染了, 别再画第二套(两行版会跟盒子叠在一起, 出现两条滑杆/两个 + 号)。 */
    if (objc_getAssociatedObject(cell, "diMiniBox")) return;

    diStepCacheSpec(cell);
    if (![objc_getAssociatedObject(cell, "di_k_step") boolValue]) return;

    /* ===== 2.2.44 锁屏通知组: 按真截图逐像素量的「四段并列」 =====

       之前 2.2.39/2.2.40 布局不对, 2.2.43 更是理解错了结构(以为"整行长杠 + 标题压在杠上"),
       结果界面变成一团。这次直接从用户截图(1226px 宽)扫蓝色像素, 拿到真实坐标:

         左侧短蓝条   78 → 242      0.064 ~ 0.197   ← 独立的装饰短条, 不是轨道
         标题「宽度」 250 → 460      0.204 ~ 0.375
         滑杆轨道    471 → 890      0.384 ~ 0.726
         + 号        976 → 1003     0.796 ~ 0.818
         数值        1092 → 1137    0.891 ~ 0.927

       换算成 405pt 宽 contentView(除以 3.027):
         短条   x=26  w=54
         标题   x=83  w=69
         轨道   x=156 w=139
         +      x=322 w=30
         数值   x=361 w=52

       四段彼此不重叠、不压盖, 所以不需要 box、不需要白底遮断、不需要层级调整。
       这也回到了 2.2.39 那套"直接在 cell 上摆控件"的稳定做法 ——
       cell 上摆的控件归属明确, 拖动时不涉及任何跨对象调用, 不会崩。 */

    /* 2.2.46: 废弃上一版的逐像素坐标(四段并列), 改回两行结构。
       下面这几个常量只给控件尺寸用, 横向位置全部在摆位处按 W 现算。 */
    CGFloat btnW    = 30.0;
    CGFloat valW    = 52.0;

    UILabel *title  = objc_getAssociatedObject(cell, "di_step_title");
    UIButton *minus = objc_getAssociatedObject(cell, "di_step_minus");
    UIButton *plus  = objc_getAssociatedObject(cell, "di_step_plus");
    UIButton *val   = objc_getAssociatedObject(cell, "di_step_val");
    UIView *bar     = objc_getAssociatedObject(cell, "di_step_bar");
    UISlider *slider = objc_getAssociatedObject(cell, "di_step_slider");

    if (!minus) {
        /* ---- 左侧装饰短蓝条(截图最左那段独立蓝线) ---- */
        bar = [[UIView alloc] initWithFrame:CGRectZero];
        bar.backgroundColor = [UIColor systemBlueColor];
        bar.layer.cornerRadius = 2.0;
        bar.userInteractionEnabled = NO;
        [cv addSubview:bar];
        objc_setAssociatedObject(cell, "di_step_bar", bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        /* ---- 标题: 左对齐, 字号 17 加粗(截图里字重明显偏重) ---- */
        title = [[UILabel alloc] init];
        title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        if (@available(iOS 13.0, *)) title.textColor = [UIColor labelColor];
        title.numberOfLines = 1;
        title.textAlignment = NSTextAlignmentLeft;
        title.adjustsFontSizeToFitWidth = YES;
        title.minimumScaleFactor = 0.7;
        [cv addSubview:title];
        objc_setAssociatedObject(cell, "di_step_title", title, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        /* ---- − (截图无, 保留但隐藏) ---- */
        minus = [UIButton buttonWithType:UIButtonTypeSystem];
        [minus setTitle:@"−" forState:UIControlStateNormal];
        [minus setTitleColor:[UIColor systemBlueColor] forState:UIControlStateNormal];
        minus.titleLabel.font = [UIFont boldSystemFontOfSize:22];
        {
            __weak UITableViewCell *wc = cell;
            [minus addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
                UITableViewCell *c = wc;
                if (!c) return;
                diStepSliderApply(c, -diStepOf(c));
            }] forControlEvents:UIControlEventTouchUpInside];
        }
        minus.hidden = YES;
        [cv addSubview:minus];
        objc_setAssociatedObject(cell, "di_step_minus", minus, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        /* ---- + ---- */
        plus = [UIButton buttonWithType:UIButtonTypeSystem];
        [plus setTitle:@"+" forState:UIControlStateNormal];
        [plus setTitleColor:[UIColor systemBlueColor] forState:UIControlStateNormal];
        plus.titleLabel.font = [UIFont boldSystemFontOfSize:24];
        /* 3.0.60: 直接挂 block, 不再走 class_addMethod 注册的 diStepUp。
           473 日志里点 + 一条 [滑杆] 都没有 —— 说明 action 根本没进我们的方法
           (selector 注册在 PSSliderCell 上, 实际 cell 是别的类时不响应)。 */
        {
            __weak UITableViewCell *wc = cell;
            [plus addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
                UITableViewCell *c = wc;
                if (!c) return;
                diStepSliderApply(c, diStepOf(c));
            }] forControlEvents:UIControlEventTouchUpInside];
        }
        [cv addSubview:plus];
        objc_setAssociatedObject(cell, "di_step_plus", plus, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        /* ---- 数值: 蓝色、右对齐、可点输入 ---- */
        val = [UIButton buttonWithType:UIButtonTypeSystem];
        val.titleLabel.font = [UIFont monospacedDigitSystemFontOfSize:17 weight:UIFontWeightSemibold];
        val.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
        [val setTitleColor:[UIColor systemBlueColor] forState:UIControlStateNormal];
        [val addTarget:cell action:NSSelectorFromString(@"diStepEdit") forControlEvents:UIControlEventTouchUpInside];
        [cv addSubview:val];
        objc_setAssociatedObject(cell, "di_step_val", val, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    /* ---- 滑杆: 接管 cell 里那个原生 UISlider, 没有就自己造 ---- */
    if (!slider) {
        for (UIView *v in cv.subviews) {
            if ([v isKindOfClass:[UISlider class]]) { slider = (UISlider *)v; break; }
        }
        if (!slider) {
            slider = [[UISlider alloc] init];
            [cv addSubview:slider];
        }
        slider.minimumTrackTintColor = [UIColor systemBlueColor];
        NSNumber *mnN = objc_getAssociatedObject(cell, "di_k_min");
        NSNumber *mxN = objc_getAssociatedObject(cell, "di_k_max");
        slider.minimumValue = mnN ? mnN.floatValue : 0;
        slider.maximumValue = mxN ? mxN.floatValue : 100;
        slider.value = (float)diStepReadValue(cell);
        [slider addTarget:cell action:NSSelectorFromString(@"diStepSliderChanged")
            forControlEvents:UIControlEventValueChanged];
        [slider addTarget:cell action:NSSelectorFromString(@"diStepSliderCommit")
            forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        objc_setAssociatedObject(cell, "di_step_slider", slider, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    slider.hidden = NO;
    /* 系统原滑杆可能还压在我们上面, 全部藏掉(包括 cell 层) */
    for (UIView *v in cell.subviews)
        if ([v isKindOfClass:[UISlider class]] && v != slider) v.hidden = YES;

    /* ---- 摆位 2.2.46: 回到最早那版「标题一行 + 滑杆一行」的两行结构 ----
       前几版一直想把标题和滑杆挤在同一行(四段并列), 但标题文字宽度不可控,
       一旦标签变长就直接压到滑杆轨道上 —— 用户截图里"宽度"两个字糊在蓝条上就是这个原因。
       两行结构天生不重叠, 也最贴近 iOS 原生 PSSliderCell 的排法, 最稳。

         第一行(上): 标题 左对齐                +  数值 右对齐
         第二行(下): 滑杆 从左边铺到 + 前面为止

       左侧那条短蓝条(装饰)去掉 —— 截图里它其实是滑杆轨道的填充部分, 不是独立装饰。 */
    CGFloat padX   = 16.0;
    CGFloat rowH   = 22.0;                 /* 每行高度 */
    CGFloat topY   = (H - rowH * 2) / 2.0; /* 两行整体垂直居中 */
    if (topY < 2) topY = 2;

    if (bar) { bar.hidden = YES; }         /* 装饰短条不再需要 */
    title.frame  = CGRectMake(padX, topY, W - padX * 2 - btnW - valW - 8, rowH);
    plus.frame   = CGRectMake(W - padX - valW - btnW, topY, btnW, rowH);
    val.frame    = CGRectMake(W - padX - valW, topY, valW, rowH);
    slider.frame = CGRectMake(padX, topY + rowH, W - padX - (btnW + 6.0) - padX, rowH);

    if (title) {
        NSString *name = objc_getAssociatedObject(cell, "di_k_name");
        if (name.length) title.text = name;
    }

    diStepSliderSyncLabel(cell);
}

/* 数值 ±1 步: 写偏好 + 通知刷新
   2.2.33 修闪退: 
     1) 原来 setValue: 用 float 传参 —— PSSliderCell 声明是 -(void)setValue:(double),
        ARM64 上浮点实参走 d0, 按 float 传会让 d0 高 32 位是脏值, 滑块拿到天文数字/NaN
        → 内部 [slider setValue:] 断言崩。改成 double。
     2) [cell specifier] 在 cell 已出队/复用后可能返回 nil → 全部判空。
     3) diTarget 用弱引用校验, 对象没了就不发消息。
     4) 整个函数包 @try, 偏好已写成功就不因为界面刷新失败而崩。 */
static void diStepSliderApply(UITableViewCell *cell, double d) {
    if (!cell) return;
    diStepCacheSpec(cell);                    /* 首次调用补缓存 */
    NSString *key = objc_getAssociatedObject(cell, "di_k_key");
    if (!key.length) return;
    double v = [@(diStepReadValue(cell) + d) doubleValue];
    v = diStepWriteValue(cell, v);
    NSString *nm = objc_getAssociatedObject(cell, "di_k_name") ?: key;
    diStep(@"滑杆[%@]: %@ → %@", nm, d > 0 ? @"+" : @"−", diStepFormat(v, diStepOf(cell)));
    if (diIsFxKey(key)) diPostFxTune(); else postReload();
    /* 同步滑块位置(只碰我们自己的 UISlider, 不打 setValue:) */
    UISlider *sl = diStepBoxSlider(cell);
    if (sl) sl.value = (float)v;
    diStepSliderSyncLabel(cell);
}

/* 把当前值写到右侧数字按钮上(只用缓存, 不碰 specifier) */
static void diStepSliderSyncLabel(UITableViewCell *cell) {
    if (!cell) return;
    id val = diStepBoxValue(cell);
    if (!val) return;
    NSString *key = objc_getAssociatedObject(cell, "di_k_key");
    if (!key.length) return;
    double v = diStepReadValue(cell);
    NSString *t = diStepFormat(v, diStepOf(cell));
    /* 2.2.44: 兼容两种载体 —— UIButton 用 setTitle, UILabel 用 text。
       之前无脑 cast 成 UILabel 再点 .text, 对象其实是 UIButton → 崩。 */
    if ([val isKindOfClass:[UIButton class]]) {
        [(UIButton *)val setTitle:t forState:UIControlStateNormal];
    } else if ([val isKindOfClass:[UILabel class]]) {
        [(UILabel *)val setText:t];
    }
}

/* 点数字 → 输入框(2.2.35: 全部改用缓存, 不打 specifier, 不崩) */
static void diStepSliderEdit(UITableViewCell *cell) {
    if (!cell) return;
    diStepCacheSpec(cell);
    NSString *key = objc_getAssociatedObject(cell, "di_k_key");
    if (!key.length) return;
    double v = diStepReadValue(cell);
    NSString *nm = objc_getAssociatedObject(cell, "di_k_name") ?: key;
    NSNumber *mn = objc_getAssociatedObject(cell, "di_k_min");
    NSNumber *mx = objc_getAssociatedObject(cell, "di_k_max");

    UIAlertController *ac = [UIAlertController alertControllerWithTitle:nm
                                                              message:@"输入数值"
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.keyboardType = UIKeyboardTypeDecimalPad;
        tf.text = diStepFormat(v, diStepOf(cell));
        tf.textAlignment = NSTextAlignmentCenter;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        /* 弹窗关闭时 cell 可能已被复用 → 用 weak 校验 */
        UITableViewCell *c = cell;
        if (!c) return;
        double nv = [ac.textFields.firstObject.text doubleValue];
        nv = diStepWriteValue(c, nv);
        diStep(@"滑杆[%@]: 输入 %@", nm, diStepFormat(nv, diStepOf(c)));
        NSString *k2 = objc_getAssociatedObject(c, "di_k_key");
        if (diIsFxKey(k2)) diPostFxTune(); else postReload();
        UISlider *sl = diStepBoxSlider(c);
        if (sl) sl.value = (float)nv;
        diStepSliderSyncLabel(c);
    }]];
    (void)mn; (void)mx;

    /* 找宿主 VC: 沿响应链上溯 */
    UIViewController *vc = nil;
    for (UIResponder *r = cell.nextResponder; r; r = r.nextResponder) {
        if ([r isKindOfClass:[UIViewController class]]) { vc = (UIViewController *)r; break; }
    }
    if (!vc) {
        for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
            if (![sc isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in ((UIWindowScene *)sc).windows) {
                if (w.isKeyWindow) { vc = w.rootViewController; break; }
            }
            if (vc) break;
        }
    }
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if (vc) [vc presentViewController:ac animated:YES completion:nil];
}


/* ===== 2.2.30 滑杆布局: 直接装进 PSSliderCell 本身 =====

   上一版用 objc_allocateClassPair 造子类 + specifier.cellClass 指定,
   但 Preferences 对 cellClass 只认已注册的类名, 动态注册的类经常被忽略,
   于是 layoutSubviews 里的排版根本没跑 —— 这就是"横杠还是那么长"的原因。
   现在改成: 直接给 PSSliderCell 装方法(hook), 全设置页的滑杆行统一生效。 */

__attribute__((unused)) static char kDiStepInited;

/* 原 layoutSubviews 备份(按类存) */
static NSMutableDictionary<NSString *, NSValue *> *diOrigLayoutIMPs(void) {
    static NSMutableDictionary *d;
    if (!d) d = [NSMutableDictionary dictionary];
    return d;
}
static void diStepSliderLayoutHook(id slf);

/* 2.2.32: 用交换 + 转发的方式 hook, 并对所有当前已加载的 PSSliderCell 子类都装一遍。
   之前只装了 PSSliderCell 本体, 而 iOS 16 设置里实际用的是 PSSliderCell 的子类
   (如 PSControlTableCell/PSSliderTableCell 之类), 子类自己实现了 layoutSubviews
   就会把父类的 hook 完全绕过 → 排版一次都没跑过。 */
/* 2.2.34: 完全接管布局 —— 不再调用 PSSliderCell 的原 layoutSubviews。
   之前"每次先调原实现再改"是错的: 原实现会把 UISlider 摆成"标题下方、整行满宽",
   我们再改, 导致 track 视觉上仍是长横杠, 且我们的按钮被压在它上面重叠。
   现在只做一件事: 把我们自己的布局跑一遍(标题/滑块/±/数字 全部自己摆)。 */
__attribute__((unused))
static void diHookSliderClass(Class c) {
    if (!c) return;
    NSString *name = NSStringFromClass(c);
    if (diOrigLayoutIMPs()[name]) return;            /* 已装 */
    Method m = class_getInstanceMethod(c, @selector(layoutSubviews));
    if (!m) return;
    IMP orig = method_getImplementation(m);
    if (orig == (IMP)diStepSliderLayoutHook) return; /* 已经是我们的转发器 */
    diOrigLayoutIMPs()[name] = [NSValue valueWithPointer:(void *)orig];

    IMP origIMP = orig;
    IMP fwd = imp_implementationWithBlock(^(id slf) {
        /* 2.2.44: 先建缓存, 否则 layoutSubviews 早于 willDisplayCell 时
           di_k_step 还是 nil, 会误判成"不是我的行"而整段跳过。 */
        @try { diStepCacheSpec((UITableViewCell *)slf); } @catch (__unused NSException *e) {}

        BOOL mine = [objc_getAssociatedObject(slf, "di_k_step") boolValue];
        if (mine) {
            /* 锁屏通知组: 由我们全权接管(系统原布局会把滑杆铺满整行) */
            diStepSliderLayoutHook(slf);
        } else {
            /* 其它行(帧率组等): 原样跑系统实现。
               直接调捕获下来的 origIMP, 不再查字典 —— 避免拿到别的类的 IMP 造成递归。 */
            if (origIMP) ((void (*)(id, SEL))origIMP)(slf, @selector(layoutSubviews));
        }
    });
    method_setImplementation(m, fwd);
}

static void diStepSliderLayoutHook(id slf) {
    /* 2.2.43: 这个 hook 只为"锁屏通知组"服务。其它滑动行(包括帧率组)
       一律不动它们的分支 —— 帧率组有自己的 diBox 自绘, 绝不能在这里被接管。 */
    @try {
        UITableViewCell *cell = (UITableViewCell *)slf;
        diStepCacheSpec(cell);
        BOOL mine = [objc_getAssociatedObject(cell, "di_k_step") boolValue];
        if (!mine) return;                 /* 不是锁屏组: 直接放行, 什么都不做 */
        diStepSliderLayout(cell);
    } @catch (__unused NSException *e) {}
}

static void diInstallStepSliderOnPSSliderCell(void) {
    Class base = NSClassFromString(@"PSSliderCell");
    if (!base) return;

    /* 动作方法(可重复调用, 已存在就跳过) */
    if (!class_getInstanceMethod(base, NSSelectorFromString(@"diStepDown"))) {
        class_addMethod(base, NSSelectorFromString(@"diStepDown"),
            imp_implementationWithBlock(^(id slf) { diStepSliderApply(slf, -diStepOf(slf)); }), "v@:");
        class_addMethod(base, NSSelectorFromString(@"diStepUp"),
            imp_implementationWithBlock(^(id slf) { diStepSliderApply(slf, diStepOf(slf)); }), "v@:");
        class_addMethod(base, NSSelectorFromString(@"diStepEdit"),
            imp_implementationWithBlock(^(id slf) { diStepSliderEdit(slf); }), "v@:");
        /* 2.2.34: 拖动滑杆 → 立即写偏好 + 刷新右侧数字 */
        class_addMethod(base, NSSelectorFromString(@"diStepSliderChanged"),
            imp_implementationWithBlock(^(id slf) { diStepSliderDrag(slf); }), "v@:");
        class_addMethod(base, NSSelectorFromString(@"diStepSliderCommit"),
            imp_implementationWithBlock(^(id slf) { diStepSliderCommit(slf); }), "v@:");
    }

    /* 2.2.45: 不再全局替换 layoutSubviews！
       入口闪退的根源排查: 入口阶段唯一的全局高危操作就是这里对所有 PSSliderCell
       子类做 method_setImplementation —— Preferences 进程里任何别的滑杆行
       (包括其它插件的)都会跑到我们的转发 block。
       而它本来就是多余的: willDisplayCell 已经在每次上屏时调 diStepSliderLayout
       并 0/0.2/0.6s 补排三次, 排版从不依赖这个 hook。
       现在只保留 class_addMethod 给按钮 target 用的动作方法, 不动任何系统方法。 */
    (void)base;
}

/* 兼容旧调用点: 确保已安装, 返回 PSSliderCell */
static Class diStepSliderClass(void) {
    diInstallStepSliderOnPSSliderCell();
    return NSClassFromString(@"PSSliderCell");
}

/* 3.2.58: 按用户要求去掉标题全部动态 ——
   只保留连笔花体英文(系统内置 Snell Roundhand Bold), 纯黑色、静态;
   去掉横向流光渐变与外发光, 也去掉 3D 摆动。
   点击仍由上方透明按钮接收。 */
@interface DI3DTitleView : UIView
- (instancetype)initWithText:(NSString *)text fontSize:(CGFloat)size maxWidth:(CGFloat)maxW;
@end

@implementation DI3DTitleView

static UIFont *DI3DTitleFont(CGFloat size) {
    /* 与参考图同类的连笔花体 —— 系统内置 Snell Roundhand(粗), 依次回退 */
    NSArray<NSString *> *names = @[@"SnellRoundhand-Bold", @"SnellRoundhand", @"SavoyeLETPlain", @"Zapfino"];
    for (NSString *n in names) {
        UIFont *f = [UIFont fontWithName:n size:size];
        if (f) return f;
    }
    return [UIFont italicSystemFontOfSize:size];
}

- (instancetype)initWithText:(NSString *)text fontSize:(CGFloat)size maxWidth:(CGFloat)maxW {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.backgroundColor = [UIColor clearColor];
    self.userInteractionEnabled = NO;
    self.clipsToBounds = NO;

    UIFont *font = DI3DTitleFont(size);
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.alignment = NSTextAlignmentCenter;
    NSDictionary *attrs = @{NSFontAttributeName: font, NSParagraphStyleAttributeName: ps};
    CGSize sz = [text sizeWithAttributes:attrs];
    while (ceil(sz.width) + 30.0 > maxW && size > 13.0) {
        size -= 1.0;
        font = DI3DTitleFont(size);
        attrs = @{NSFontAttributeName: font, NSParagraphStyleAttributeName: ps};
        sz = [text sizeWithAttributes:attrs];
    }
    CGFloat w = MIN(maxW, ceil(sz.width) + 30.0);
    CGFloat h = ceil(sz.height) + 16.0;
    self.frame = CGRectMake(0, 0, w, h);

    UILabel *lab = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, w, h)];
    lab.text = text;
    lab.font = font;
    lab.textAlignment = NSTextAlignmentCenter;
    lab.backgroundColor = [UIColor clearColor];
    lab.userInteractionEnabled = NO;
    lab.textColor = [UIColor colorWithRed:0.07 green:0.07 blue:0.08 alpha:1.0];   /* 近纯黑 */
    lab.layer.allowsEdgeAntialiasing = YES;
    [self addSubview:lab];
    return self;
}

@end

@interface DIMaterialsController : PSListController
- (NSInteger)matMode; /* 0=小岛 1=展开 2=录屏(2.9.13) */
@end

@interface DIMaterialsSmall : DIMaterialsController @end
@interface DIMaterialsExpand : DIMaterialsController @end
@interface DIFrameFolders : PSListController @end

@interface DIPrefsController : PSListController {
    NSInteger _smallRow; /* 小岛素材选择 行号 */
    NSInteger _expandRow; /* 展开素材选择 行号 */
}
- (void)toast:(NSString *)msg;
@end
/* 3.1.88: 灵动背景子页 —— 星空背景/小岛素材/展开素材/录屏岛素材各自独立成组(图二样式)。
   继承 DIPrefsController 以复用星空款式按钮(onStarStyle*)、素材网格(open*Grid)、
   素材名定位(靠组名)与 stepSlider 全部逻辑; 只 override specifiers 返回这四组。 */
@interface DILingdongBackgroundPage : DIPrefsController @end

@interface DIMiniBaseController : PSListController
- (NSArray *)buildSpecifiers;
- (PSSpecifier *)groupSpec:(NSString *)header footer:(NSString *)footer;
- (PSSpecifier *)switchSpec:(NSString *)name key:(NSString *)key def:(id)def;
- (PSSpecifier *)numSlider:(NSString *)label key:(NSString *)key def:(int)def mn:(int)mn mx:(int)mx;
- (id)readPreferenceValue:(PSSpecifier *)spec;
- (PSSpecifier *)buttonSpec:(NSString *)name action:(SEL)sel;
- (PSSpecifier *)linkSpec:(NSString *)name detail:(Class)cls;
@end
/* 2.6.28: 锁屏设置页 —— 完全照歌词岛的做法(DIMiniBaseController + linkSpec),
   这是唯一一个从来没闪退过的二级页形态 */
@interface DILockScreenPage : DIMiniBaseController @end
/* 2.6.29: 文字颜色页(原"文字样式"组的内容, 整体搬进来, 键值零改动) */
@interface DITextStylePage : DIMiniBaseController @end
/* 2.8.12: 歌词岛合并页回归(2.8.4/2.8.5 下架后恢复) ——
   上半=左侧专辑帧率, 下半=右侧音频帧率, 下面=专辑遮罩设置(2.2.24 原版形态) */
@interface DILyricsIslandSettings : DIMiniBaseController <UIColorPickerViewControllerDelegate> @end
/* 2.8.41: 控制中心页回归(单素材=浅色键 wpLightAsset, 无深浅色分组) */
@interface DICCSettings : DIMiniBaseController @end
/* 2.8.87: 展开定义 —— 遮罩素材下面的二级页(位置/大小/颜色) */
@interface DIExpandDefinePage : DIMiniBaseController @end
/* 2.9.19: 组件隐藏(移植 RemoveWidgetBackground 1.7) */
@interface DIWidgetHidePage : DIMiniBaseController @end
@interface DIWidgetAppsPage : DIMiniBaseController @end
/* 3.0: 播放器入口 —— 组件隐藏下面同级, 开关写 com.local.playerexact(内置原生播放器域) */
/* The embedded Touch-Viz page must never be registered as the bundle root.
   Legacy top-level names below render the original home directly. */
#include "DIRecordEyeXEntry.inc"

@interface DIRecordingTrailEmbeddedPage314 : PSListController @end
@implementation DIRecordingTrailEmbeddedPage314
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"录屏轨迹";
    diStep(@"[设置] 录屏轨迹页 viewDidLoad (导航栈=%lu)",
           (unsigned long)self.navigationController.viewControllers.count);
    NSString *root=[[NSBundle bundleForClass:self.class].bundlePath stringByDeletingLastPathComponent];
    NSArray<NSString *> *paths=@[[root stringByAppendingPathComponent:@"TVZPrefs.bundle"],
        @"/var/jb/Library/PreferenceBundles/TVZPrefs.bundle",
        @"/.jbroot/var/jb/Library/PreferenceBundles/TVZPrefs.bundle",
        @"/Library/PreferenceBundles/TVZPrefs.bundle"];
    NSBundle *bundle=nil; NSError *error=nil;
    for(NSString *path in paths){
        NSBundle *candidate=[NSBundle bundleWithPath:path];
        if(candidate && [candidate loadAndReturnError:&error]){bundle=candidate;break;}
    }
    if(!bundle){
        UILabel *label=[[UILabel alloc]initWithFrame:self.view.bounds];
        label.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        label.numberOfLines=0;label.textAlignment=NSTextAlignmentCenter;
        label.text=[NSString stringWithFormat:@"录屏轨迹设置加载失败：%@",error.localizedDescription?:@"找不到 TVZPrefs.bundle"];
        [self.view addSubview:label];return;
    }
    Class cls=NSClassFromString(@"DIRecordingTrailSettings314");
    if(!cls){
        UILabel *label=[[UILabel alloc]initWithFrame:self.view.bounds];label.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        label.text=@"录屏轨迹设置加载失败：控制器类未注册";label.textAlignment=NSTextAlignmentCenter;label.numberOfLines=0;[self.view addSubview:label];return;
    }
    UIViewController *page=[[cls alloc]init];
    if(![page isKindOfClass:UIViewController.class])return;
    [self addChildViewController:page];
    page.view.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:page.view];
    [NSLayoutConstraint activateConstraints:@[[page.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [page.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [page.view.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [page.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]]];
    [page didMoveToParentViewController:self];
}
@end

/* Preserve legacy class names used by PreferenceLoader caches, but make every
   former top-level page render the real home without replacing navigation stacks. */
@interface DIRecordingTrailPage : DIPrefsController @end
@implementation DIRecordingTrailPage
@end
@interface DITVZPrefsPage : DIPrefsController @end
@implementation DITVZPrefsPage
@end
@interface DIPlayerEntryPage : DIMiniBaseController @end
/* 3.2.26: 全局开关 —— 移植自苏苏开关的日月星云动画开关控件(独立页面) */
@interface DIGlobalSwitchPage : PSListController @end
/* 3.0.45: 律动特效页 —— 总开关/封面律动/环/粒子/参数/渐变色全在这一页 */
@interface DIFxPage : DIMiniBaseController
/* 3.0.57: 颜色行用系统取色盘; 这几个方法在 @implementation 内部前后互相调用, 先声明一遍 */
- (void)diPickFxColor:(PSSpecifier *)sp;
- (void)diOpenFxPickerKeyA:(NSString *)a keyB:(NSString *)b title:(NSString *)t;
- (double)diFXStepForKey:(NSString *)key;
- (NSArray<NSArray<PSSpecifier *> *> *)diFXSections;
- (PSSpecifier *)diFXSpecifier:(NSIndexPath *)ip;
- (PSSpecifier *)diFXHeader:(NSInteger)section;
- (void)diFXWrite:(id)value specifier:(PSSpecifier *)sp;
- (void)diFXDrag:(UISlider *)slider;
- (void)diFXCommit:(UISlider *)slider;
@end
/* 3.0.1: 尺寸选择页自建 —— 不再走系统的 PSListItemsController(点进去闪退) */
@interface DIPlayerSizePage : DIMiniBaseController @end
@interface DIFrameFoldersMask : DIFrameFolders @end /* 2.6.3: 遮罩素材选择(键 maskAnimFolder) */
@interface DIFrameFoldersMini : DIFrameFolders @end  /* 左侧(mini)帧率素材选择(键 smallAnimFolder) */
@interface DIFrameFoldersAudio : DIFrameFolders @end /* 右侧音频素材(键 miniAudioFolder) */
@interface DIPrefsController (ZoneLinkFwd)
- (PSSpecifier *)linkSpec:(NSString *)name detail:(Class)cls;
- (PSSpecifier *)pageSpec:(NSString *)name cls:(Class)cls;   /* 3.1.88: 灵动背景入口 */
- (void)diOpenPage:(PSSpecifier *)spec;
/* 3.4: 灵动上岛(通知特效) —— 内嵌原版 bundle, load 后 push 原控制器 */
- (BOOL)diLoadNotifyFXBundle;
- (PSSpecifier *)notifyFXSpec:(NSString *)name;
/* 3.2.29: 全局开关 —— 内嵌骚强开关原版设置页 bundle, load 后 push 原控制器(完整界面) */
- (BOOL)diLoadSaoqiangPrefsBundle;
- (PSSpecifier *)saoqiangSwitchSpec:(NSString *)name;
/* 3.1.89: 主页九宫格布局切换 */
- (void)diToggleGridMode:(id)sender;
- (void)diApplyGridMode;
- (void)diInstallListHeader;
- (void)diInstallIconTitle;
- (void)diRebuildGrid;
- (void)diEditWelcomeTapped:(id)sender;
- (void)diGridCardTap:(UIButton *)btn;
/* 3.2.5: 九宫格改版 —— 顶部渐变卡片(左图标欢迎语/右总开关+日志呼吸按钮)、工具列表 */
- (UIView *)diMakeGridBannerWidth:(CGFloat)w;
- (void)diBannerToggleTap:(UIButton *)btn;
- (void)diBannerApply:(UIButton *)btn on:(BOOL)on;
- (void)diBannerPressDown:(UIButton *)btn;
- (void)diBannerPressUp:(UIButton *)btn;
- (void)diToolRowTap:(UIButton *)btn;
@end

static BOOL diGridPicked = NO; // 网格选中标记: 主页据此刷新按钮标题
@class DIPreviewGrid;
/* 2.2.22: 字体颜色面板走独立窗口(定义在文件末尾), 这里先声明 */
static void diOpenGradientPanelWindow(void);
/* 2.2.67: 流光风格面板(定义在文件后部) */
static NSArray *diStyleDefs(void);
static void diOpenStylePanelWindow(void);

/* 2.7.20: **整段删除信号处理器**。
   二进制符号对比给出了铁证 —— 2.7.13(能正常打开) 与 2.7.20(点入口闪退) 的
   DriftIslandPrefs 只差这 11 个外部符号:
     _backtrace  _backtrace_symbols_fd  _open  _close  _write  _snprintf
     _sigaction  _signal  _raise
     _OBJC_CLASS_$_UIActivityViewController  _OBJC_CLASS_$_UIDevice
   全是 2.7.16/2.7.20 新加的"崩溃抓栈/日志导出"。设置 App 是系统进程(Preferences),
   它自己会用 SIGSEGV 等信号做运行时断言/libffi 探测;我们一旦 sigaction 抢走这些信号,
   系统判定进程异常,直接 kill —— 表现就是"点一下就回桌面,日志一行都不写"。
   2.7.20 只摘掉 SIGTRAP 不够,根治办法是**一个信号都不碰**,退回 2.7.13 的干净状态。 */


static void diPrefsReloadCB(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    BOOL isColor = (name && CFStringCompare(name, CFSTR("com.abgg332.driftisland.colorchanged"), 0) == kCFCompareEqualTo);
    if (!diGridPicked && !isColor) return; // 颜色变更始终刷新(更新渐变预览条)
    diGridPicked = NO;
    id self_ = (__bridge id)observer;
    dispatch_async(dispatch_get_main_queue(), ^{
        /* 2.7.36: 横条颜色点色闪退根因 —— 这里是 async 块, tapCard 的 @try 根本罩不住:
           点色 → colorchanged → 对"被 DIHomeBarPick 盖住的列表页"reloadSpecifiers,
           PSListController 在有二级页压顶时重建列表会抛未捕获异常 → 设置页直接闪退,
           且日志里只看得到"已应用"看不到任何异常行(和 264 日志完全吻合)。
           三重防御: ① 类型校验; ② 不在导航栈顶/视图不在窗口上就不刷(反正看不见);
           ③ 整段 @try, 异常只进日志。 */
        @try {
            if (![self_ isKindOfClass:[UIViewController class]]) return;
            UIViewController *vc = (UIViewController *)self_;
            UINavigationController *nav = vc.navigationController;
            if (nav && nav.topViewController != vc) return;   /* 有面板压顶, 刷新毫无意义还危险 */
            if (!vc.isViewLoaded || !vc.view.window) return;
            if (![vc respondsToSelector:@selector(reloadSpecifiers)]) return;
            [(id)vc reloadSpecifiers]; // 刷新按钮标题/渐变条
        } @catch (NSException *e) {
            diStep(@"偏好刷新: reload 异常 %@ - %@", e.name, e.reason ?: @"(未知)");
        }
    });
}

@implementation DIPrefsController

/* 2.7.20: +load 保持极简, 只写一行日志 —— 与 2.7.13 一致(那版无 +load) */
+ (void)load {
    /* 3.1.8: 带上版本与包路径 —— 用来确认设备上真正生效的设置包是哪一份 */
    diStep(@"漂流岛设置 %@ bundle 已加载, DIPrefsController 已注册, 包=%@", DI_VERSION_STR,
           [[NSBundle bundleForClass:self] bundlePath] ?: @"(未知)");
}

/* 3.1.8: 根页诊断 —— 进入设置先打一行日志, 区分"根列表没构建"和"根本不是这个类" */
- (void)viewDidLoad {
    diStep(@"[设置] DIPrefsController viewDidLoad (类=%@)", NSStringFromClass(self.class));
    [super viewDidLoad];
    if (!self.title.length) self.title = @"漂流岛";
    /* 3.2.54: 导航栏恢复显示文字「漂流岛」 */
    [self diInstallIconTitle];
    /* 3.1.90: 右上角不再放切换按钮 —— 布局切换改为点击页头「Custom made」文字（与参考视频一致）。 */
}

/* 3.2.54: 导航栏恢复文字「漂流岛」(3.2.53 的图标效果不好看, 撤回) */
- (void)diInstallIconTitle {
    if (![self isMemberOfClass:[DIPrefsController class]]) return;
    self.navigationItem.titleView = nil;
    self.navigationItem.title = @"漂流岛";
    self.title = @"漂流岛";
}

/* 3.1.90: 根主页布局切换 —— 原版列表 / 九宫格卡片。返回主页时保持当前样式。 */
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (![self isMemberOfClass:[DIPrefsController class]]) return;
    [self diInstallIconTitle];
    [self diApplyGridMode];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (![self isMemberOfClass:[DIPrefsController class]]) return;
    UIScrollView *sv = objc_getAssociatedObject(self, "diGridScroll");
    if (sv && !sv.hidden) {
        if (!CGRectEqualToRect(sv.frame, self.view.bounds)) sv.frame = self.view.bounds;
        CGFloat w = sv.bounds.size.width;
        NSNumber *lw = objc_getAssociatedObject(self, "diGridBuiltW");
        if (lw && fabs(lw.doubleValue - w) > 0.5) {
            objc_setAssociatedObject(self, "diGridBuiltW", @(w), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [self diRebuildGrid];
        }
    } else {
        /* 原版列表: 页头宽度变化时重建 tableHeaderView */
        CGFloat w = self.view.bounds.size.width;
        NSNumber *lw = objc_getAssociatedObject(self, "diHeaderBuiltW");
        if (w > 10 && lw && fabs(lw.doubleValue - w) > 0.5) {
            [self diInstallListHeader];
        }
    }
}

- (instancetype)init {
    if ((self = [super init])) {
        diStep(@"DIPrefsController init 成功 (2.7.22)");   /* 确认入口页真的创建出来了 */
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge const void *)self,
            diPrefsReloadCB, (__bridge CFStringRef)kNotifyStr, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        /* 2.2.8: 取色页改了颜色 → 回主页面时刷新渐变预览条 */
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge const void *)self,
            diPrefsReloadCB, CFSTR("com.abgg332.driftisland.colorchanged"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    }
    return self;
}
- (void)dealloc {
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge const void *)self);
}

- (id)readPreferenceValue:(PSSpecifier *)spec {
    NSString *key = [spec propertyForKey:@"key"];
    if (!key) return nil;
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
    return v ?: [spec propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)spec {
    NSString *key = [spec propertyForKey:@"key"];
    if (!key.length) return;
    NSDictionary *range = [spec propertyForKey:@"range"];
    if (range) { // 数值键: 取整+clamp
        double v = [value doubleValue];
        double mn = [range[@"min"] doubleValue], mx = [range[@"max"] doubleValue];
        if (v < mn) v = mn; if (v > mx) v = mx;
        value = @(round(v));
    }
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    postReload();
    /* 开关切换: 立即增删下方参数行 */
    if ([key isEqualToString:@"spectrumOn"] || [key isEqualToString:@"materialOn"]
        || [key isEqualToString:@"notifyFlowOn"] || [key isEqualToString:@"notifyColorOn"]
        || [key isEqualToString:@"notifyBgOff"] || [key isEqualToString:@"lockWOn"] || [key isEqualToString:@"homeBarOn"]
        || [key isEqualToString:@"homeBarHideOn"] || [key isEqualToString:@"homeBarMode"]) {
        _specifiers = nil;
        [self reloadSpecifiers];
    } else if ([key isEqualToString:@"diNotifColors"] || [key isEqualToString:@"notifyColorHex"]) {
        [self scheduleSync]; // 2.2.11: 颜色改动后刷新主页渐变预览条
    } else if (range) {
        [self scheduleSync]; // 数值改动: 稍后刷新标题里的数字
    }
}

/* 2.5.6: 底栏横条颜色模式 —— 单色 / 多色渐变 / 流光 */
- (NSString *)homeBarModeValue {
    NSString *m = (__bridge_transfer NSString *)CFPreferencesCopyAppValue(CFSTR("homeBarMode"),
                                                                    (__bridge CFStringRef)kDomain);
    if (![m isKindOfClass:[NSString class]] || !m.length) return @"single";
    return m;
}
- (NSString *)homeBarModeTitle {
    NSString *m = [self homeBarModeValue];
    if ([m isEqualToString:@"gradient"]) return @"颜色模式: 多色渐变";
    if ([m isEqualToString:@"flow"]) return @"颜色模式: 流光";
    return @"颜色模式: 单色";
}
/* 2.5.7: 隐藏模式 —— 完全隐藏 / 渐变隐藏 */
- (NSString *)homeBarHideModeValue {
    NSString *m = (__bridge_transfer NSString *)CFPreferencesCopyAppValue(CFSTR("homeBarHideMode"),
                                                                   (__bridge CFStringRef)kDomain);
    if (![m isKindOfClass:[NSString class]] || !m.length) return @"full";
    return m;
}
/* 2.5.26: 流光方向选择 —— 0 左→右 / 1 右→左 / 2 中间向两边散开 / 3 两边向中间收紧 */
- (void)diPickHomeBarFlowDir:(PSSpecifier *)spec {
    NSInteger cur = [(__bridge NSNumber *)CFPreferencesCopyAppValue(CFSTR("homeBarFlowDir"), (__bridge CFStringRef)kDomain) integerValue];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"流光方向"
        message:@"横条流光颜色的流动方式(需先开启流光动态)" preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *names = @[@"左→右", @"右→左", @"中间向两边散开", @"两边向中间收紧"];
    for (NSUInteger i = 0; i < names.count; i++) {
        UIAlertAction *act = [UIAlertAction actionWithTitle:[names[i] stringByAppendingString:
            (i == (NSUInteger)cur ? @" ✓" : @"")]
            style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            CFPreferencesSetAppValue(CFSTR("homeBarFlowDir"), (__bridge CFPropertyListRef)(@((NSInteger)i)), (__bridge CFStringRef)kDomain);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            postReload();
            _specifiers = nil; [self reloadSpecifiers];
            [self toast:[NSString stringWithFormat:@"流光方向: %@", names[i]]];
        }];
        [a addAction:act];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = self.view;
    a.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}

/* 3.2.87: 灵动岛边框流光款式 0=经典流光 1=断点跑马灯 2=双尾追光 3=双色断块 4=往返断点 */
static NSArray *diBorderFlowStyleNames(void) {
    return @[@"经典流光", @"断点跑马灯", @"双尾追光", @"双色断块", @"往返断点"];
}
- (NSInteger)borderFlowStyleValue {
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("diEnhBorderFlowStyle"), (__bridge CFStringRef)kDomain));
    NSInteger i = [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : 0;
    if (i < 0 || i > 4) i = 0;
    return i;
}
- (NSString *)borderFlowStyleTitle {
    NSArray *n = diBorderFlowStyleNames();
    NSInteger i = [self borderFlowStyleValue];
    return [NSString stringWithFormat:@"流光款式（当前：%@）", i < (NSInteger)n.count ? n[i] : n[0]];
}
- (void)diPickBorderFlowStyle:(PSSpecifier *)spec {
    NSInteger cur = [self borderFlowStyleValue];
    NSArray *names = diBorderFlowStyleNames();
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"流光款式"
        message:@"灵动岛边框流光的流动方式（需先开启「边框流光」）" preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSUInteger i = 0; i < names.count; i++) {
        UIAlertAction *act = [UIAlertAction actionWithTitle:[names[i] stringByAppendingString:
            (i == (NSUInteger)cur ? @" ✓" : @"")]
            style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            CFPreferencesSetAppValue(CFSTR("diEnhBorderFlowStyle"), (__bridge CFPropertyListRef)(@((NSInteger)i)), (__bridge CFStringRef)kDomain);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            postReload();
            _specifiers = nil; [self reloadSpecifiers];
            [self toast:[NSString stringWithFormat:@"流光款式: %@", names[i]]];
        }];
        [a addAction:act];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = self.view;
    a.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}

- (NSString *)homeBarHideModeTitle {
    return [[self homeBarHideModeValue] isEqualToString:@"fade"] ? @"渐变隐藏" : @"完全隐藏";
}
- (void)diPickHomeBarHideMode:(PSSpecifier *)spec {
    NSString *cur = [self homeBarHideModeValue];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"隐藏模式"
        message:@"完全隐藏=横条彻底不可见; 渐变隐藏=横条周期性渐隐渐显(隐约可见)"
        preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *modes = @[@"full", @"fade"];
    NSArray *names = @[@"完全隐藏", @"渐变隐藏"];
    for (NSUInteger i = 0; i < modes.count; i++) {
        UIAlertAction *act = [UIAlertAction actionWithTitle:[names[i] stringByAppendingString:
            [modes[i] isEqualToString:cur] ? @" ✓" : @""]
            style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            CFPreferencesSetAppValue(CFSTR("homeBarHideMode"), (__bridge CFPropertyListRef)modes[i],
                                     (__bridge CFStringRef)kDomain);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            postReload();
            _specifiers = nil; [self reloadSpecifiers];
            [self toast:[NSString stringWithFormat:@"隐藏模式: %@", names[i]]];
        }];
        [a addAction:act];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = self.view;
    a.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}

- (void)diPickHomeBarMode:(PSSpecifier *)spec {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"颜色模式"
        message:@"单色=纯色横条; 多色渐变=多种颜色横向渐变; 流光=渐变色带持续流动"
        preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *modes = @[@"single", @"gradient", @"flow"];
    NSArray *names = @[@"单色", @"多色渐变", @"流光"];
    for (NSUInteger i = 0; i < modes.count; i++) {
        [a addAction:[UIAlertAction actionWithTitle:names[i] style:UIAlertActionStyleDefault
                                           handler:^(UIAlertAction *x) {
            CFPreferencesSetAppValue(CFSTR("homeBarMode"), (__bridge CFPropertyListRef)modes[i],
                                     (__bridge CFStringRef)kDomain);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            postReload();
            _specifiers = nil; [self reloadSpecifiers];
            [self toast:[NSString stringWithFormat:@"颜色模式: %@", names[i]]];
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = self.view;
    a.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}

/* 2.5.6: 多色 —— 逗号分隔的 HEX 列表, 最多 8 色 */
- (void)diPickHomeBarColors:(PSSpecifier *)spec {
    NSString *cur = (__bridge_transfer NSString *)CFPreferencesCopyAppValue(CFSTR("homeBarHexes"),
                                                                     (__bridge CFStringRef)kDomain);
    if (!cur.length) {
        cur = (__bridge_transfer NSString *)CFPreferencesCopyAppValue(CFSTR("homeBarHex"),
                                                                 (__bridge CFStringRef)kDomain);
    }
    NSArray *presets = @[
        @[@"彩虹", @"FF3B30,FF9500,FFCC00,34C759,32ADE6,AF52DE"],
        @[@"蓝紫", @"32ADE6,007AFF,AF52DE"],
        @[@"橙红", @"FFCC00,FF9500,FF3B30"],
        @[@"青绿", @"32ADE6,34C759"],
        @[@"粉紫", @"FF2D55,AF52DE"],
        @[@"金白", @"FFFFFF,FFCC00"],
    ];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"横条颜色(多色)"
        message:@"用英文逗号分隔多个 6 位 HEX，最多 8 色\n例如: FF3B30,FF9500,FFCC00,34C759"
        preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSArray *pr in presets) {
        [a addAction:[UIAlertAction actionWithTitle:pr[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            [self saveHomeBarHexes:pr[1]];
        }]];
    }
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"FF3B30,FF9500,FFCC00";
        tf.text = cur.length ? cur : @"";
        tf.keyboardType = UIKeyboardTypeASCIICapable;
        tf.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"确定自定义" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *txt = a.textFields.firstObject.text ?: @"";
        NSMutableArray *ok = [NSMutableArray array];
        NSCharacterSet *hexSet = [NSCharacterSet characterSetWithCharactersInString:@"0123456789ABCDEFabcdef"];
        for (NSString *h in [txt componentsSeparatedByString:@","]) {
            NSString *s = [[h stringByReplacingOccurrencesOfString:@"#" withString:@""]
                stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]].uppercaseString;
            if (s.length == 6 && [s rangeOfCharacterFromSet:hexSet.invertedSet].location == NSNotFound)
                [ok addObject:s];
            if (ok.count >= 8) break;
        }
        if (!ok.count) { [self toast:@"格式不对(要 6 位 HEX, 逗号分隔)"]; return; }
        [self saveHomeBarHexes:[ok componentsJoinedByString:@","]];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = self.view;
    a.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}

- (void)saveHomeBarHexes:(NSString *)hexes {
    CFPreferencesSetAppValue(CFSTR("homeBarHexes"), (__bridge CFPropertyListRef)hexes,
                             (__bridge CFStringRef)kDomain);
    /* 单色模式也同步到首色, 两个模式切换时不丢色 */
    NSArray *parts = [hexes componentsSeparatedByString:@","];
    if (parts.count) {
        CFPreferencesSetAppValue(CFSTR("homeBarHex"), (__bridge CFPropertyListRef)parts[0],
                                 (__bridge CFStringRef)kDomain);
    }
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    postReload();
    [self toast:[NSString stringWithFormat:@"横条颜色: %@", hexes]];
}

/* 2.5.12: 横条配色预设面板入口 */
- (void)diOpenHomeBarPick:(PSSpecifier *)spec {
    diStep(@"点[横条配色选择]: 开始");
    diOpenHomeBarPickWindow();
}

/* 2.5.10: 横条颜色 —— 打开独立面板(仿"字体颜色"的可用做法) */
- (void)diOpenHomeBarColorPanel:(PSSpecifier *)spec {
    diStep(@"点[横条颜色]: 开始");
    diOpenHomeBarPanelWindow();
}

/* 2.2.19: 锁屏通知背景视频 —— 从本地素材目录(/var/mobile/灵动岛)选, 也可从相册导入 */
/* 2.5.0: 底栏横条颜色 —— 预设色 + 自定义 HEX 输入 */
- (void)diPickHomeBarColor:(PSSpecifier *)spec {
    void (^save)(NSString *) = ^(NSString *hex) {
        CFPreferencesSetAppValue(CFSTR("homeBarHex"), (__bridge CFPropertyListRef)hex, (__bridge CFStringRef)kDomain);
        CFPreferencesSetAppValue(CFSTR("homeBarHexes"), (__bridge CFPropertyListRef)hex, (__bridge CFStringRef)kDomain);
        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
        postReload();
        [self toast:[NSString stringWithFormat:@"横条颜色: %@", hex]];
    };
    NSArray *presets = @[
        @[@"白色", @"FFFFFF"], @[@"黑色", @"000000"], @[@"红色", @"FF3B30"],
        @[@"橙色", @"FF9500"], @[@"黄色", @"FFCC00"], @[@"绿色", @"34C759"],
        @[@"青色", @"32ADE6"], @[@"蓝色", @"007AFF"], @[@"紫色", @"AF52DE"],
        @[@"粉色", @"FF2D55"],
    ];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"横条颜色"
        message:@"选预设或输入 HEX(如 1A9EFF)" preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSArray *pr in presets) {
        [a addAction:[UIAlertAction actionWithTitle:pr[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            save(pr[1]);
        }]];
    }
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"自定义 HEX, 如 1A9EFF";
        tf.text = @"";
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"确定自定义" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *hex = [a.textFields.firstObject.text stringByReplacingOccurrencesOfString:@"#" withString:@""].uppercaseString;
        NSCharacterSet *ok = [NSCharacterSet characterSetWithCharactersInString:@"0123456789ABCDEF"];
        if (hex.length == 6 && [hex rangeOfCharacterFromSet:ok.invertedSet].location == NSNotFound) save(hex);
        else [self toast:@"HEX 格式不对(要 6 位十六进制)"];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = self.view;
    a.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}

- (void)pickLockBgVideo:(PSSpecifier *)spec {
    NSArray *files = videoFiles();
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"背景视频"
        message:[NSString stringWithFormat:@"素材目录: %@\n共 %lu 个视频", kMaterialDir, (unsigned long)files.count]
        preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *f in files) {
        [a addAction:[UIAlertAction actionWithTitle:f style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            CFPreferencesSetAppValue(CFSTR("lkBgVideo"), (__bridge CFPropertyListRef)f, (__bridge CFStringRef)kDomain);
            CFPreferencesSetAppValue(CFSTR("lkBgOn"), (__bridge CFPropertyListRef)@YES, (__bridge CFStringRef)kDomain);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            postReload();
            _specifiers = nil; [self reloadSpecifiers];
            diStep(@"锁屏背景视频: 选了 %@", f);
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"从相册导入视频" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [self importForLockBg];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"不用视频(清除)" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        CFPreferencesSetAppValue(CFSTR("lkBgVideo"), (__bridge CFPropertyListRef)@"", (__bridge CFStringRef)kDomain);
        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
        postReload(); _specifiers = nil; [self reloadSpecifiers];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    /* iPad 上 ActionSheet 需要 popover 锚点 */
    a.popoverPresentationController.sourceView = self.view;
    a.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}

- (void)importForLockBg {
    Class phpPicker = NSClassFromString(@"PHPickerViewController");
    Class phpCfg = NSClassFromString(@"PHPickerConfiguration");
    if (!phpPicker || !phpCfg) { [self toast:@"当前系统不可用(PHPicker 需要 iOS 14+)"]; return; }
    id cfg = [[phpCfg alloc] init];
    Class f = NSClassFromString(@"PHPickerFilter");
    if ([cfg respondsToSelector:@selector(setFilter:)] && [f respondsToSelector:@selector(videosFilter)])
        [cfg performSelector:@selector(setFilter:) withObject:((id (*)(id, SEL))objc_msgSend)(f, @selector(videosFilter))];
    if ([cfg respondsToSelector:@selector(setSelectionLimit:)])
        [cfg performSelector:@selector(setSelectionLimit:) withObject:@1];
    id p = [[phpPicker alloc] initWithConfiguration:cfg];
    if ([p respondsToSelector:@selector(setDelegate:)]) [p performSelector:@selector(setDelegate:) withObject:self];
    [self presentViewController:p animated:YES completion:nil];
}
- (void)picker:(id)picker didFinishPicking:(NSArray *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!results.count) return;
    id r = results.firstObject;
    id provider = [r valueForKey:@"itemProvider"];
    NSString *sugg = [provider respondsToSelector:@selector(suggestedName)] ? [provider performSelector:@selector(suggestedName)] : nil;
    [provider loadFileRepresentationForTypeIdentifier:@"public.movie" completionHandler:^(NSURL *url, NSError *err) {
        if (!url) { dispatch_async(dispatch_get_main_queue(), ^{ [self toast:@"导入失败"]; }); return; }
        NSString *ext = url.pathExtension.length ? url.pathExtension : @"mov";
        NSString *base = @"锁屏背景";
        if (sugg.length) {
            base = sugg.pathExtension.length ? sugg.stringByDeletingPathExtension : sugg;
            base = [base stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
        }
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath:kMaterialDir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *name = [NSString stringWithFormat:@"%@.%@", base, ext];
        NSString *dst = [kMaterialDir stringByAppendingPathComponent:name];
        NSInteger n = 1;
        while ([fm fileExistsAtPath:dst]) {
            name = [NSString stringWithFormat:@"%@_%ld.%@", base, (long)n++, ext];
            dst = [kMaterialDir stringByAppendingPathComponent:name];
        }
        if ([fm copyItemAtURL:url toURL:[NSURL fileURLWithPath:dst] error:NULL]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                CFPreferencesSetAppValue(CFSTR("lkBgVideo"), (__bridge CFPropertyListRef)name, (__bridge CFStringRef)kDomain);
                CFPreferencesSetAppValue(CFSTR("lkBgOn"), (__bridge CFPropertyListRef)@YES, (__bridge CFStringRef)kDomain);
                CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
                postReload();
                _specifiers = nil; [self reloadSpecifiers];
                diStep(@"锁屏背景视频: 相册导入 %@", name);
            });
        }
    }];
}

/* 素材选择行右侧显示的当前素材名 */
- (NSString *)nameForMode:(NSInteger)mode {
    /* 2.9.14: 录屏素材(mode 2)用同名主目录的顶层视频列表, 与 Tweak 侧 cachedRecMaterials 一致 */
    NSArray *files = (mode == 2) ? videoFilesIn(kMaterialDir) : videoFiles();
    NSString *key = (mode == 0) ? @"smallIndex" : (mode == 2 ? @"recIndex" : @"expandIndex");
    NSInteger idx = indexForKey(key);
    if (idx < 0 || idx >= (NSInteger)files.count) return @"无素材";
    return files[idx];
}

/* 频谱行右侧: 当前素材文件夹名 */
- (NSString *)frameStatusName {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("animFolder"), (__bridge CFStringRef)kDomain));
    if ([v isKindOfClass:NSString.class] && [(NSString *)v length]) return v;
    return @"默认(全部帧)";
}

- (id)readSmallVideoName:(PSSpecifier *)spec { return [self nameForMode:0]; }
- (id)readExpandVideoName:(PSSpecifier *)spec { return [self nameForMode:1]; }
- (id)readSpectrumName:(PSSpecifier *)spec { return [self frameStatusName]; }

- (PSSpecifier *)switchSpec:(NSString *)name key:(NSString *)key def:(id)def {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self
        set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:)
        detail:nil cell:PSSwitchCell edit:nil];
    [s setProperty:key forKey:@"key"];
    [s setProperty:kDomain forKey:@"defaults"];
    [s setProperty:def forKey:@"default"];
    return s;
}

/* 2.5.8: 分段控件行(截图同款: 两/三段并排, 直接点击切换) */
- (PSSpecifier *)segmentedSpec:(NSString *)name key:(NSString *)key
                         titles:(NSArray *)titles values:(NSArray *)vals def:(NSString *)def {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self
        set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:)
        detail:nil cell:PSSegmentCell edit:nil];
    [s setProperty:key forKey:@"key"];
    [s setProperty:kDomain forKey:@"defaults"];
    [s setProperty:def forKey:@"default"];
    [s setProperty:titles forKey:@"titlesValues"];
    [s setProperty:vals forKey:@"values"];
    return s;
}

/* 3.1.77: 星空背景款式切换 —— PSSegmentCell 在用户设备上两次渲染空白, 彻底弃用。
   改用两个 PSButtonCell(项目里 buttonSpec 到处在用, 确定能显示): 点哪个按钮就选中哪个款式,
   当前款式标题带 ✓ 标记, 切换后刷新列表更新标记。 */
- (NSInteger)starStyleValue {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("starBgStyle"), (__bridge CFStringRef)kDomain));
    NSInteger s = [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : 1;
    /* 3.1.82: 删掉月球(原4)/流星雨(原5)/樱花(原7); 只在第一次读到旧数据时迁移一次
       3.2.55: 删掉粒子款式 9~15(图一那七款素材), 旧值落到 6(黑色星空), 范围 1~8 */
    id ver = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("starBgStyleV"), (__bridge CFStringRef)kDomain));
    NSInteger mv = ver ? [ver integerValue] : 0;
    if (mv < 3) {
        if (mv < 2) {
            if (s == 6) s = 4;        /* 原萤火 -> 现4 */
            else if (s == 8) s = 5;   /* 原光尘 -> 现5 */
            else if (s == 4 || s == 5 || s == 7) s = 3;  /* 删掉的款 -> 星空闪烁 */
        }
        if (s > 8) s = 6;
        if (s < 1) s = 1;
        CFPreferencesSetAppValue(CFSTR("starBgStyle"), (__bridge CFPropertyListRef)@(s), (__bridge CFStringRef)kDomain);
        CFPreferencesSetAppValue(CFSTR("starBgStyleV"), (__bridge CFPropertyListRef)@3, (__bridge CFStringRef)kDomain);
        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    }
    return (s >= 1 && s <= 8) ? s : 1;
}
- (void)applyStarStyle:(NSInteger)style {
    CFPreferencesSetAppValue(CFSTR("starBgStyle"), (__bridge CFPropertyListRef)@(style), (__bridge CFStringRef)kDomain);
    CFPreferencesSetAppValue(CFSTR("starBgStyleV"), (__bridge CFPropertyListRef)@3, (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    postReload();
    _specifiers = nil;
    [self reloadSpecifiers];
}
- (void)onStarStyleOne:(PSSpecifier *)s { [self applyStarStyle:1]; }
- (void)onStarStyleTwo:(PSSpecifier *)s { [self applyStarStyle:2]; }
- (void)onStarStyleThree:(PSSpecifier *)s { [self applyStarStyle:3]; }
- (void)onStarStyleFour:(PSSpecifier *)s { [self applyStarStyle:4]; }
- (void)onStarStyleFive:(PSSpecifier *)s { [self applyStarStyle:5]; }
/* 3.2.54: 款式 6~8 粒子背景(3.2.55 起只保留三款) */
- (void)onParticleStyle:(PSSpecifier *)s {
    NSInteger st = [[s propertyForKey:@"diParticleStyle"] integerValue];
    if (st >= 6 && st <= 8) [self applyStarStyle:st];
}

- (PSSpecifier *)groupSpec:(NSString *)header footer:(NSString *)footer {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:header target:nil
        set:NULL get:NULL detail:nil cell:PSGroupCell edit:nil];
    if (footer) [s setProperty:footer forKey:@"footerText"];
    return s;
}

/* 2.2.17: 文本输入行(HEX 颜色 / 视频文件名等) */
/* 2.2.24: 多色颜色行 —— 支持 "FF0000,00FF00,..." 逗号分隔;
   行右侧用「边框颜色」那种小方块展示当前色(多色时并排显示), 点行进批量输入页。 */
- (PSSpecifier *)multiColorSpec:(NSString *)name key:(NSString *)key def:(NSString *)def {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self
        set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:)
        detail:nil cell:PSEditTextCell edit:nil];
    [s setProperty:key forKey:@"key"];
    [s setProperty:kDomain forKey:@"defaults"];
    [s setProperty:def ?: @"" forKey:@"default"];
    [s setProperty:@"可填 1~4 个, 用逗号分隔 如 FF0000,00FF00" forKey:@"placeholder"];
    [s setProperty:@YES forKey:@"diMultiColor"];
    return s;
}

- (PSSpecifier *)textSpec:(NSString *)name key:(NSString *)key def:(NSString *)def ph:(NSString *)ph {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self
        set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:)
        detail:nil cell:PSEditTextCell edit:nil];
    [s setProperty:key forKey:@"key"];
    [s setProperty:kDomain forKey:@"defaults"];
    [s setProperty:def ?: @"" forKey:@"default"];
    if (ph) [s setProperty:ph forKey:@"placeholder"];
    return s;
}

/* 2.2.8: 颜色工具 —— HEX/RGB 互转, 多色数组读写 */
static NSString *diHexFromColor(UIColor *c) {
    CGFloat r = 1, g = 1, b = 1, a = 1;
    if (![c getRed:&r green:&g blue:&b alpha:&a]) return @"FFFFFF";
    return [NSString stringWithFormat:@"%02X%02X%02X", (int)lround(r * 255), (int)lround(g * 255), (int)lround(b * 255)];
}
static UIColor *diColorFromHexStr(NSString *hex, UIColor *def) {
    if (!hex.length) return def;
    NSMutableString *s = [NSMutableString stringWithString:hex];
    [s replaceOccurrencesOfString:@"#" withString:@"" options:0 range:NSMakeRange(0, s.length)];
    if (s.length != 6 && s.length != 8) return def;
    unsigned long long v = 0;
    if (![[NSScanner scannerWithString:s] scanHexLongLong:&v]) return def;
    CGFloat alpha=1.0;
    if(s.length==8){alpha=(v&255)/255.0;v>>=8;}
    return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0 green:((v >> 8) & 0xFF) / 255.0 blue:(v & 0xFF) / 255.0 alpha:alpha];
}
/* 默认渐变(白→浅黄→浅粉→浅蓝): 与图二风格一致的柔和色 */
static NSArray<NSString *> *diDefaultGradient(void) { return @[@"FFEFEA", @"FF9EA8", @"C9E8F7", @"FFF0B1"]; }

/* 多色数组: 存成逗号分隔 HEX 字符串(diNotifColors) */
static NSArray<NSString *> *diReadColors(void) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("diNotifColors"), (__bridge CFStringRef)kDomain));
    NSMutableArray *out = [NSMutableArray array];
    if ([v isKindOfClass:NSString.class] && [(NSString *)v length]) {
        for (NSString *h in [(NSString *)v componentsSeparatedByString:@","])
            if (h.length >= 6) [out addObject:h.uppercaseString];
    }
    if (!out.count) [out addObjectsFromArray:diDefaultGradient()];
    return out;
}
static void diWriteColors(NSArray<NSString *> *colors) {
    NSString *joined = [colors componentsJoinedByString:@","];
    CFPreferencesSetAppValue(CFSTR("diNotifColors"), (__bridge CFPropertyListRef)joined, (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    postReload();
}

/* 多色面板入口: 图二式色块横排 + 批量输入 + 增删
   2.2.22: 不再 push 进 Preferences 导航栈(会被反复重排 → 加减色点击丢失),
   改为独立窗口弹出(和预览浮层同一套手法)。 */
- (void)diOpenStylePanel:(PSSpecifier *)spec {
    diOpenStylePanelWindow();
}

- (void)diOpenGradientPanel:(PSSpecifier *)spec {
    diStep(@"点[字体颜色]: 开始");
    diOpenGradientPanelWindow();
    diStep(@"点[字体颜色]: 已请求打开独立面板窗口");
}

/* 2.2.16: 预览 —— 交给独立小 App(DriftIslandPreview)去投递。
   必须用真实 bundle 身份: SpringBoard 自己调 UNUserNotificationCenter 会
   "返回成功但通知被系统丢弃"(日志实证), 所以走 helper 进程。 */
- (void)diPreviewTapped:(PSSpecifier *)spec {
    /* 2.2.21: 按用户要求去掉"预览通知已发送"弹窗, 直接弹 3 秒小窗 */
    diStep(@"点[预览]: 开始(不弹窗)");
    postReload();
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR("com.abgg332.driftisland.preview"), NULL, NULL, YES);
}

/* 数值行: 标题=文字+当前整数(如"帧率速度 60"), 滑杆改动后刷新标题; 保存取整并clamp */
/* 数值行: 标题=文字+当前整数(如"帧率速度 60"), 滑杆改动后刷新标题; 保存取整并clamp */
- (int)numValue:(NSString *)key def:(int)def {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
    return v ? (int)round([v doubleValue]) : def;
}

- (PSSpecifier *)numSlider:(NSString *)label key:(NSString *)key def:(int)def mn:(int)mn mx:(int)mx {
    return [self numSlider:label key:key def:def mn:mn mx:mx fmt:nil];
}

- (NSString *)strValue:(NSString *)key def:(NSString *)def {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
    return [v isKindOfClass:[NSString class]] ? v : def;
}

/* 2.2.19: 带自定义格式(如 "%@  %.0f%%" / "%@  %.1f")的数值行
   2.2.34: 标题不再带数值 —— 数值统一由右侧数字按钮显示,
   否则会出现 "54 54" 这种原生值 + 我们按钮 双份重复。 */
- (PSSpecifier *)numSlider:(NSString *)label key:(NSString *)key def:(int)def mn:(int)mn mx:(int)mx fmt:(NSString *)fmt {
    int v = [self numValue:key def:def];
    if (v < mn) v = mn; if (v > mx) v = mx;
    (void)fmt;
    (void)v;
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:label
        target:self set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:)
        detail:nil cell:PSSliderCell edit:nil];
    Class sc = diStepSliderClass();
    if (sc) [s setProperty:[sc description] forKey:@"cellClass"];
    [s setProperty:self forKey:@"diTarget"];
    [s setProperty:label forKey:@"diLabel"];      /* 给自定义 cell 画标题用 */
    [s setProperty:key forKey:@"key"];
    [s setProperty:kDomain forKey:@"defaults"];
    [s setProperty:@(def) forKey:@"default"];
    [s setProperty:@(mn) forKey:@"min"];
    [s setProperty:@(mx) forKey:@"max"];
    [s setProperty:@{ @"min": @(mn), @"max": @(mx), @"label": label } forKey:@"range"];
    return s;
}

/* 2.2.36: 带 −/+ 与数字按钮的单行滑杆(锁屏通知组 + 帧率组共用)。
   布局在 diStepSliderLayout 里, 一行搞定: [标题][−][短滑杆][+][数值]。 */
- (PSSpecifier *)stepSlider:(NSString *)label key:(NSString *)key def:(int)def mn:(int)mn mx:(int)mx {
    PSSpecifier *s = [self numSlider:label key:key def:def mn:mn mx:mx fmt:nil];
    [s setProperty:@(44) forKey:@"height"];      /* 单行行高, 与截图一致 */
    [s setProperty:@YES forKey:@"diStep"];       /* 打标记: 用自定义 cell 布局 */
    return s;
}

- (void)scheduleSync {
    static NSTimer *t = nil;
    [t invalidate];
    t = [NSTimer scheduledTimerWithTimeInterval:0.6 target:self selector:@selector(doSync)
        userInfo:nil repeats:NO];
    [[NSRunLoop mainRunLoop] addTimer:t forMode:NSRunLoopCommonModes];
}

- (void)doSync {
    [self reloadSpecifiers]; // 重建后标题带上最新数值
}

- (PSSpecifier *)buttonSpec:(NSString *)name action:(SEL)sel {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self
        set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
    [s setButtonAction:sel];
    return s;
}

/* 2.6.24: 主页排版(第四版, 用户指定) ——
   [总开关]
   [灵动岛]   小岛设置 / 展开设置 / 录屏设置
   [附加功能] 锁屏设置
   [工具]     跳转素材目录 / 跳转帧率目录
   [日志开关] 下面中间加问候语 + 版本号
   子页面用手动 push(pageSpec:)打开, 不再让 Preferences 自动实例化(2.6.23 点进页闪退的根因)。 */
- (NSArray *)specifiers {
    /* 2.7.16: 入口页一闪退, 必须先分清崩在哪个阶段:
         init 成功但这里没日志  → 崩在 PSListController 内部构造视图时
         这里也有日志但没有"完成" → 崩在下面某一条 spec 的创建里
       两条标记之间就是崩溃发生的位置。 */
    diStep(@"specifiers 开始构建");
    @try {
    if (!_specifiers) {
        NSMutableArray *specs = [NSMutableArray array];
        /* 2.7.16: 每加一条就更新一个"最后成功的条目"标记 ——
           下次崩溃时日志最后一条就是崩溃前最后一条成功的 spec, 精确到行。 */
        #define DI_ADD(x) do { id _o = (x); if (_o) { [specs addObject:_o]; diStep(@"  spec[%lu] OK", (unsigned long)specs.count); } } while (0)

        /* ===== 2.6.27: 回到 2.6.21 的单页排版 =====
           2.6.22~2.6.26 那套"子页面"改法让横条组名定位失效(素材名不显示)+
           横条显示异常, 本版全部退回单页: 各区组名与顺序严格保持 2.6.21,
           因为 willDisplayCell 靠组名("小岛素材/展开素材/录屏素材/帧率")定位滑杆与素材名。
           唯一新增: 锁屏区改成一行"锁屏设置"进页, 页内是 2.6.21 原有的全部锁屏项。 */

        /* 3.1.92: 按反馈去掉「开启灵动岛定制」这段说明文字，并压紧顶部间距 */
        {
            PSSpecifier *topG = [self groupSpec:@"" footer:nil];
            [topG setProperty:@6 forKey:@"height"];
            DI_ADD(topG);
        }
        DI_ADD([self switchSpec:@"总开关" key:@"enabled" def:@NO]);
        /* 3.1.88: 「隐藏小岛」开关按要求去除; Tweak 侧读取逻辑保留(默认 NO, 不影响功能)。 */

        /* 3.1.88: 星空背景/小岛素材/展开素材/录屏岛素材 四项已整合进「灵动背景」子页
           (入口见下方「附加功能」组第一项)。键/action 全部原样保留在子页里。 */

        /* ---- 2.6.29: 附加功能 —— 文字颜色 / 锁屏通知 / 专辑遮罩 统一进页 ---- */
        DI_ADD([self groupSpec:@"附加功能" footer:nil]);
        /* 3.2.53: 功能入口按下述顺序重排(功能本身/子页/键值均未改动):
           灵动背景 → 灵动通知 → 锁屏通知 → 专辑遮罩 → 频谱颜色 → 文字颜色 →
           原生播放 → 控制中心 → 全局开关 → 组件隐藏 → 录屏功能 → 录屏轨迹 */
        DI_ADD([self pageSpec:@"灵动背景" cls:[DILingdongBackgroundPage class]]);   /* 3.1.88: DIPrefsController 子类走手动 push, 避免 linkSpec 自动实例化闪退 */
        DI_ADD([self notifyFXSpec:@"灵动通知"]);   /* 3.4: 通知特效 —— 内嵌原版 bundle, 气泡/倒计时/火焰/写轮眼 */
        DI_ADD([self linkSpec:@"锁屏通知" detail:[DILockScreenPage class]]);
        /* 2.8.22: "歌词岛"更名"专辑遮罩"(左侧专辑帧率 + 右侧音频帧率 + 专辑遮罩) */
        DI_ADD([self linkSpec:@"专辑遮罩" detail:[DILyricsIslandSettings class]]);
        DI_ADD([self linkSpec:@"频谱颜色" detail:[MRWRWaveformSettingsController class]]);
        DI_ADD([self linkSpec:@"文字颜色" detail:[DITextStylePage class]]);
        /* 2.9.75: 播放器入口 —— 内置原生播放器(控制中心播放器增强) */
        DI_ADD([self linkSpec:@"原生播放" detail:[DIPlayerEntryPage class]]);
        /* 2.8.41: 控制中心入口 */
        DI_ADD([self linkSpec:@"控制中心" detail:[DICCSettings class]]);
        /* 3.2.29: 全局开关 —— 内嵌骚强原版设置页 bundle, 点进去即原版完整界面 */
        DI_ADD([self saoqiangSwitchSpec:@"全局开关"]);
        /* 2.9.19: 组件隐藏 */
        DI_ADD([self linkSpec:@"组件隐藏" detail:[DIWidgetHidePage class]]);
        DI_ADD([self linkSpec:@"录屏功能" detail:[DIRecordEyeXPage class]]);
        /* 3.2.48: 删除原「歌词位置」独立入口 —— 其功能已整段搬到「专辑遮罩」页下面 */
        DI_ADD([self linkSpec:@"录屏轨迹" detail:[DIRecordingTrailEmbeddedPage314 class]]);

        DI_ADD([self groupSpec:@"工具" footer:@"视频素材目录: /var/mobile/灵动岛\n频谱帧率素材目录: /var/mobile/灵动岛/帧率素材"]);
        DI_ADD([self buttonSpec:@"跳转素材目录" action:@selector(openMaterialDir)]);
        DI_ADD([self buttonSpec:@"跳转帧率目录" action:@selector(openFrameDir)]);

        DI_ADD([self groupSpec:nil footer:nil]);
        DI_ADD([self switchSpec:@"日志开关" key:@"logging" def:@NO]);

        /* ---- 2.6.28: 版本号单独一组, 放在整页最底部(与日志分开) ---- */
        DI_ADD([self groupSpec:nil footer:nil]);
        {
            PSSpecifier *ver = [PSSpecifier preferenceSpecifierNamed:@"" target:nil
                set:NULL get:NULL detail:nil cell:PSStaticTextCell edit:nil];
            PSSpecifier *quote=[PSSpecifier preferenceSpecifierNamed:@"" target:nil set:NULL get:NULL detail:nil cell:PSStaticTextCell edit:nil];
            [quote setProperty:@"diVersion" forKey:@"diKind"];
            [quote setProperty:@"敬过往，爱当下，向未来。--By独白" forKey:@"diVerText"];
            [quote setProperty:@YES forKey:@"diAuthorQuote"];
            DI_ADD(quote);
            [ver setProperty:@"diVersion" forKey:@"diKind"];
            [ver setProperty:[NSString stringWithFormat:@"漂流岛  v%@", DI_VERSION_STR] forKey:@"diVerText"];
            DI_ADD(ver);
        }

        _specifiers = specs;
    }
    } @catch (NSException *e) {
        /* 2.7.16: 任何一条 spec 创建失败都不许拖垮设置 App ——
           退回"最简可用"列表: 总开关 + 跳目录 + 导出日志。
           用户至少能进页面, 而我们能拿到异常原因。 */
        diStep(@"!!! specifiers 构建异常: %@ — %@\n%@", e.name, e.reason, e.callStackSymbols);
        _specifiers = [[self diFallbackSpecifiers] mutableCopy];
    }
    diStep(@"specifiers 构建完成 (%lu 条)", (unsigned long)_specifiers.count);
    return _specifiers;
}

/* 2.7.16: 兜底列表 —— 保证入口页一定能打开 */
- (NSArray *)diFallbackSpecifiers {
    NSMutableArray *a = [NSMutableArray array];
    @try {
        [a addObject:[self groupSpec:@"开启灵动岛定制" footer:@"页面加载异常, 已切换为最简模式"]];
        [a addObject:[self switchSpec:@"总开关" key:@"enabled" def:@NO]];
        [a addObject:[self buttonSpec:@"跳转素材目录" action:@selector(openMaterialDir)]];
        [a addObject:[self buttonSpec:@"导出日志报告" action:@selector(exportLogReport)]];
    } @catch (__unused NSException *e) {}
    if (!a.count) {
        PSSpecifier *g = [PSSpecifier groupSpecifierWithName:@"漂流岛"];
        if (g) [a addObject:g];
    }
    return a;
}

/* 3.1.91: 列表行图标 —— 与九宫格卡片同一套图标/配色（顺序与 diGridItems 一致） */
static NSDictionary *diHomeRowIconInfo(NSString *name) {
    static NSArray *titles = nil, *icons = nil, *colors = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        /* 3.2.53: 顺序同步为首页新排序(总开关置顶, 其余按 灵动背景…录屏轨迹),
           title/icon/color 三者下标仍一一对应 */
        titles = @[@"总开关", @"灵动背景", @"灵动通知", @"锁屏通知", @"专辑遮罩",
                   @"频谱颜色", @"文字颜色", @"原生播放", @"控制中心", @"全局开关",
                   @"组件隐藏", @"录屏功能", @"录屏轨迹", @"跳转素材目录", @"跳转帧率目录", @"日志开关"];
        icons  = @[@"power", @"sparkles", @"bell.badge.fill", @"bell.fill", @"music.note",
                   @"waveform", @"textformat", @"play.circle.fill", @"switch.2", @"switch.2",
                   @"square.grid.2x2", @"record.circle", @"scribble.variable", @"folder.fill",
                   @"folder.badge.gearshape", @"doc.text.fill"];
        colors = @[[UIColor systemBlueColor], [UIColor systemBlueColor], [UIColor systemPinkColor], [UIColor systemPinkColor],
                   [UIColor systemPurpleColor], [UIColor systemOrangeColor], [UIColor systemIndigoColor],
                   [UIColor systemPurpleColor], [UIColor systemBlueColor], [UIColor systemYellowColor],
                   [UIColor systemPinkColor], [UIColor systemGreenColor], [UIColor systemOrangeColor],
                   [UIColor systemGreenColor], [UIColor systemOrangeColor], [UIColor systemTealColor]];
    });
    if (![name isKindOfClass:NSString.class]) return nil;
    NSUInteger idx = [titles indexOfObject:name];
    if (idx == NSNotFound) return nil;
    return @{@"icon": icons[idx], @"color": colors[idx]};
}

/* 强制在箭头位置显示当前素材名（valueLabel / detailTextLabel 双保险） */
- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    /* This method belongs to DIPrefsController. Start super lookup from its
       lexical superclass, not the runtime receiver's superclass: the legacy
       DIRecordingTrailPage alias inherits this implementation and would otherwise
       redispatch to this same method until the stack overflows. */
    Class homeSuper = class_getSuperclass([DIPrefsController class]);
    SEL callback = @selector(tableView:willDisplayCell:forRowAtIndexPath:);
    if ([homeSuper instancesRespondToSelector:callback]) {
        struct objc_super parent = { .receiver = self, .super_class = homeSuper };
        ((void (*)(struct objc_super *, SEL, UITableView *, UITableViewCell *, NSIndexPath *))objc_msgSendSuper)(
            &parent, callback, tableView, cell, indexPath);
    }
    /* 注意: PSGroupCell 是 section header 不占行, indexPath.row 是组内行号:
       section1(通知样式): 开关/色块/流光开关/(起始色/结束色)/背景开关 —— 行数随流光开关变化, 故按 specifier 判定;
       section2(小岛) / section3(展开) / section4(帧率) 结构固定 */
    /* 渐变行: 右侧一条渐变预览条 + 颜色数(图二风格) */
    PSSpecifier *sp = [self specifierAtIndexPath:indexPath];

    /* 3.1.91: 主页列表 —— 附加功能各行文字前加图标（与九宫格同一套图标/配色），
       灵动背景（diPageCls）同时保持可点击 + 与下方一致的黑/白标题 + 灰色箭头。 */
    if ([self isMemberOfClass:[DIPrefsController class]]) {
        NSDictionary *ii = diHomeRowIconInfo(sp.name);
        UIView *rowIco = objc_getAssociatedObject(cell, "diRowIconBox");
        UILabel *rowLb = objc_getAssociatedObject(cell, "diRowTitleLabel");
        if (ii) {
            if (!rowIco) {
                rowIco = [[UIView alloc] init];
                rowIco.translatesAutoresizingMaskIntoConstraints = NO;
                rowIco.layer.cornerRadius = 8;
                rowIco.layer.cornerCurve = kCACornerCurveContinuous;
                rowIco.userInteractionEnabled = NO;
                UIImageView *iv = [[UIImageView alloc] init];
                iv.translatesAutoresizingMaskIntoConstraints = NO;
                iv.tag = 501;
                iv.contentMode = UIViewContentModeScaleAspectFit;
                [rowIco addSubview:iv];
                [cell.contentView addSubview:rowIco];
                rowLb = [UILabel new];
                rowLb.translatesAutoresizingMaskIntoConstraints = NO;
                rowLb.font = [UIFont systemFontOfSize:17];
                rowLb.userInteractionEnabled = NO;
                [cell.contentView addSubview:rowLb];
                [NSLayoutConstraint activateConstraints:@[
                    [rowIco.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:16],
                    [rowIco.centerYAnchor constraintEqualToAnchor:cell.contentView.centerYAnchor],
                    [rowIco.widthAnchor constraintEqualToConstant:28],
                    [rowIco.heightAnchor constraintEqualToConstant:28],
                    [iv.centerXAnchor constraintEqualToAnchor:rowIco.centerXAnchor],
                    [iv.centerYAnchor constraintEqualToAnchor:rowIco.centerYAnchor],
                    [iv.widthAnchor constraintEqualToConstant:16],
                    [iv.heightAnchor constraintEqualToConstant:16],
                    [rowLb.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:54],
                    [rowLb.centerYAnchor constraintEqualToAnchor:cell.contentView.centerYAnchor],
                ]];
                objc_setAssociatedObject(cell, "diRowIconBox", rowIco, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(cell, "diRowTitleLabel", rowLb, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            UIColor *c = ii[@"color"];
            rowIco.hidden = NO;
            rowIco.backgroundColor = [c colorWithAlphaComponent:0.16];
            UIImageView *iv = (UIImageView *)[rowIco viewWithTag:501];
            UIImage *img = [UIImage systemImageNamed:ii[@"icon"]] ?: [UIImage systemImageNamed:@"square.grid.2x2.fill"];
            iv.image = img;
            iv.tintColor = c;
            rowLb.hidden = NO;
            rowLb.text = sp.name;
            rowLb.textColor = [UIColor labelColor];
            cell.textLabel.hidden = YES;
        } else {
            if (rowIco) {
                rowIco.hidden = YES;
                rowLb.hidden = YES;
                cell.textLabel.hidden = NO;
            }
        }
        if ([sp propertyForKey:@"diPageCls"]) {
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.userInteractionEnabled = YES;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.tintColor = [UIColor tertiaryLabelColor];
            cell.textLabel.textColor = [UIColor labelColor];
        }
    }

    /* 2.6.25: 底部"漂流岛"横幅 —— 居中大字号 + 渐变彩色 + 右侧箭头(点箭头进关于页) */
    /* 2.6.27: 底部版本号 —— 纯文本, 居中, 不可点, 无箭头 */
    if ([[sp propertyForKey:@"diKind"] isEqualToString:@"diVersion"]) {
        NSString *txt = [sp propertyForKey:@"diVerText"] ?: @"";
        cell.textLabel.text = nil;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.userInteractionEnabled = NO;
        /* 2.6.30: 去掉白色卡片底色 —— 让整行透明, 文字直接落在分组灰底上 */
        cell.backgroundColor = [UIColor clearColor];
        cell.contentView.backgroundColor = [UIColor clearColor];
        cell.backgroundView = nil;
        cell.backgroundView.backgroundColor = [UIColor clearColor];
        UILabel *lb = objc_getAssociatedObject(cell, "diVerLabel");
        if (!lb) {
            lb = [UILabel new];
            lb.textAlignment = NSTextAlignmentCenter;
            lb.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
            lb.textColor = [UIColor secondaryLabelColor];
            [cell.contentView addSubview:lb];
            objc_setAssociatedObject(cell, "diVerLabel", lb, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        CGFloat cw = cell.contentView.bounds.size.width, ch = cell.contentView.bounds.size.height;
        BOOL quote=[[sp propertyForKey:@"diAuthorQuote"] boolValue];
        lb.numberOfLines=quote?2:1;
        lb.font=[UIFont systemFontOfSize:quote?13:15 weight:UIFontWeightMedium];
        lb.text = txt;
        lb.frame = CGRectMake(12, (ch - (quote?40:20)) / 2, cw-24, quote?40:20);
        return;
    }

    /* 2.2.47: 先把 specifier 信息缓存到 cell 上(di_k_step 等)。
       2.2.45 卸掉了全局 layoutSubviews hook 之后, 建缓存的责任就落在这里 ——
       否则下面判断 di_k_step 永远是 nil, 锁屏组会退化成系统原始样式。 */
    @try { diStepCacheSpec(cell); } @catch (__unused NSException *e) {}

    /* 2.2.47: 锁屏组滑杆 —— 完全照搬帧率组那套 diBox 写法(用户指定的"很完美"那版)。

       之前几版的失败路径:
         · 2.2.43 自建 box + 跨对象 target → 闪退
         · 2.2.44 四段并列逐像素坐标 → 标题压到滑杆上
         · 2.2.46 两行结构 → 标题和滑杆仍然各说各话
       帧率组之所以稳, 是因为它只做三件事:
         1) 标题交给系统自己的 cell.textLabel 渲染(字体/位置都不用我们操心)
         2) 隐藏系统滑杆, 用一个 diBox 容器装"滑杆 + 数值"两件东西
         3) 全部按 cw/ch 的比例算坐标, 不写死像素
       这里逐行照抄, 只把 key/范围换成锁屏组的。帧率组那段一个字都没动。 */
    BOOL isStepRow = [objc_getAssociatedObject(cell, "di_k_step") boolValue];
    if (isStepRow) {
        NSString *skey = objc_getAssociatedObject(cell, "di_k_key");
        NSString *slabel = objc_getAssociatedObject(cell, "di_k_name") ?: skey;
        if (skey.length) {
            double smn = [objc_getAssociatedObject(cell, "di_k_min") doubleValue];
            double smx = [objc_getAssociatedObject(cell, "di_k_max") doubleValue];
            double sdef = [objc_getAssociatedObject(cell, "di_k_def") doubleValue];
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            id cur = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)skey,
                                                                (__bridge CFStringRef)kDomain));
            double v = cur ? [cur doubleValue] : sdef;
            v = round(v);
            if (v < smn) v = smn; if (v > smx) v = smx;

            /* 标题交给系统 */
            cell.textLabel.text = slabel;
            cell.textLabel.font = [UIFont systemFontOfSize:15];

            /* 隐藏系统滑杆 */
            UIView *sroot = cell.contentView.subviews.count ? cell.contentView : cell;
            for (UIView *sv in sroot.subviews) if ([sv isKindOfClass:UISlider.class]) sv.hidden = YES;
            for (UIView *sv in cell.subviews) if ([sv isKindOfClass:UISlider.class]) sv.hidden = YES;

            CGFloat scw = cell.contentView.bounds.size.width, sch = cell.contentView.bounds.size.height;
            UIView *sbox = objc_getAssociatedObject(cell, "diStepBoxV");
            if (!sbox) {
                sbox = [[UIView alloc] initWithFrame:CGRectMake(0, 0, scw, sch)];
                sbox.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                UISlider *sl = [UISlider new];
                sl.minimumTrackTintColor = [UIColor systemBlueColor];
                [sl addTarget:self action:@selector(diSliderChanged:) forControlEvents:UIControlEventValueChanged];
                UILabel *vl = [UILabel new];
                vl.font = [UIFont monospacedDigitSystemFontOfSize:16 weight:UIFontWeightRegular];
                vl.textAlignment = NSTextAlignmentRight;
                vl.userInteractionEnabled = YES;
                vl.textColor = [UIColor systemBlueColor];
                [vl addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(diTapValue:)]];
                [sbox addSubview:sl];
                [sbox addSubview:vl];
                [cell.contentView addSubview:sbox];
                objc_setAssociatedObject(cell, "diStepBoxV", sbox, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(sbox, "slider", sl, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(sbox, "valLabel", vl, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            /* 复用帧率组的 key/label/mn/mx 关联键, 动作方法无需改动 */
            objc_setAssociatedObject(sbox, "key", skey, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(sbox, "label", slabel, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(sbox, "mn", @(smn), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(sbox, "mx", @(smx), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            sbox.frame = CGRectMake(0, 0, scw, sch);
            UISlider *ssl = objc_getAssociatedObject(sbox, "slider");
            UILabel *svl = objc_getAssociatedObject(sbox, "valLabel");
            /* 与帧率组同一套坐标: 滑杆 30%~68%, 数值 70%~88% */
            ssl.frame = CGRectMake(scw * 0.30, (sch - 31) / 2, scw * 0.38, 31);
            ssl.minimumValue = smn; ssl.maximumValue = smx;
            if ((int)round(ssl.value) != (int)v) ssl.value = v;
            svl.text = [NSString stringWithFormat:@"%d", (int)v];
            svl.frame = CGRectMake(scw * 0.70, (sch - 24) / 2, scw * 0.18, 24);
            sbox.hidden = NO;
        }
        /* 锁屏组已由 diBox 接管, 不再走下面那个 diStepSliderLayout(那是旧的两行方案) */
        return;
    }

    /* 2.2.32: 滑杆行排版 —— willDisplayCell 每次上屏都重排(不等任何 hook 时机),
       并在 0.2/0.6 秒后再补两次: Preferences 会在这两个时间点做二次布局,
       会把我们摆好的 frame 冲掉, 补排才能压住它(之前"改了跟没改一样"就是被冲掉了)。 */
    BOOL isSliderCell = [cell isKindOfClass:NSClassFromString(@"PSSliderCell")];
    if (!isSliderCell) {
        for (UIView *sub in cell.contentView.subviews)
            if ([sub isKindOfClass:NSClassFromString(@"UISlider")]) { isSliderCell = YES; break; }
    }
    if (isSliderCell) {
        diStepSliderLayout(cell);
        __weak UITableViewCell *wc = cell;
        double delays[3] = {0.0, 0.2, 0.6};
        for (int di = 0; di < 3; di++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[di] * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ if (wc) diStepSliderLayout(wc); });
        }
    }

    if ([[sp propertyForKey:@"diKind"] isEqualToString:@"gradient"]) {
        UIView *bar = objc_getAssociatedObject(cell, "diGradBar");
        if (!bar) {
            bar = [[UIView alloc] initWithFrame:CGRectZero];
            bar.userInteractionEnabled = NO;
            bar.layer.cornerRadius = 10;
            bar.layer.masksToBounds = YES;
            bar.layer.borderWidth = 1;
            bar.layer.borderColor = [UIColor separatorColor].CGColor;
            CAGradientLayer *gl = [CAGradientLayer layer];
            gl.startPoint = CGPointMake(0, 0.5);
            gl.endPoint = CGPointMake(1, 0.5);
            [bar.layer addSublayer:gl];
            objc_setAssociatedObject(bar, "gl", gl, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [cell.contentView addSubview:bar];
            objc_setAssociatedObject(cell, "diGradBar", bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        CGFloat cw = cell.contentView.bounds.size.width, ch = cell.contentView.bounds.size.height;
        CGFloat bw = MIN(150.0, cw * 0.42);
        bar.frame = CGRectMake(cw - bw - 22, (ch - 24) / 2, bw, 24);
        CAGradientLayer *gl = objc_getAssociatedObject(bar, "gl");
        gl.frame = bar.bounds;
        NSArray *cs = diReadColors();
        NSMutableArray *cols = [NSMutableArray array];
        for (NSString *h in cs) [cols addObject:(id)diColorFromHexStr(h, [UIColor whiteColor]).CGColor];
        if (cols.count == 1) [cols addObject:cols.firstObject];
        gl.colors = cols;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    }
    /* 2.2.52: 动态定位组 section —— 之前硬编码 indexPath.section == 2/3/4,
       一旦插入/移动"录屏素材"组, 帧率/素材名的 section 全部错位(2.2.51 的教训)。
       现在按组名(PSGroupCell 的 name)实时算 section, 组顺序怎么调都不失效。 */
    NSInteger secSmall = -1, secExpand = -1, secRec = -1, secFrame = -1;
    {
        NSInteger sec = -1;
        for (PSSpecifier *gs in self.specifiers) {
            if (gs.cellType != PSGroupCell) continue;
            sec++;
            NSString *gnm = gs.name ?: @"";
            if ([gnm isEqualToString:@"小岛素材"]) secSmall = sec;
            else if ([gnm isEqualToString:@"展开素材"]) secExpand = sec;
            else if ([gnm isEqualToString:@"录屏素材"]) secRec = sec;
            else if ([gnm isEqualToString:@"帧率"]) secFrame = sec;
        }
    }

    /* 帧率参数滑杆行(帧率组 row2~5): 文字(左) + 滑杆(中) + 数值(右), 自绘布局
       —— 2.2.38: 原样恢复, 这是用户要求的"帧率保持以前的", 不要动。 */
    if (indexPath.section == secFrame && secFrame >= 0 && indexPath.row >= 2 && indexPath.row <= 5) {
        NSArray *labels = @[@"帧率速度", @"素材大小", @"左右偏移", @"上下偏移"];
        NSArray *keys   = @[@"animFPS", @"animScaleAdj", @"animOffsetX3", @"animOffsetY3"];
        NSArray *defs   = @[@50, @0, @0, @0];
        NSArray *mins   = @[@10, @-20, @-50, @-50];
        NSArray *maxs   = @[@200, @20, @50, @50];
        NSInteger i = indexPath.row - 2;
        int v = [self numValue:keys[i] def:[defs[i] intValue]];
        if (v < [mins[i] intValue]) v = [mins[i] intValue];
        if (v > [maxs[i] intValue]) v = [maxs[i] intValue];

        cell.textLabel.text = labels[i];
        cell.textLabel.font = [UIFont systemFontOfSize:15];

        /* 隐藏系统滑杆(它不渲染标题且铺满整行) */
        UIView *root = cell.contentView.subviews.count ? cell.contentView : cell;
        for (UIView *sv in root.subviews) if ([sv isKindOfClass:UISlider.class]) sv.hidden = YES;
        for (UIView *sv in cell.subviews) if ([sv isKindOfClass:UISlider.class]) sv.hidden = YES;

        CGFloat cw = cell.contentView.bounds.size.width, ch = cell.contentView.bounds.size.height;
        UIView *box = objc_getAssociatedObject(cell, "diBox");
        if (!box) {
            box = [[UIView alloc] initWithFrame:CGRectMake(0, 0, cw, ch)];
            box.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            UISlider *sl = [UISlider new];
            sl.minimumTrackTintColor = [UIColor systemBlueColor];
            [sl addTarget:self action:@selector(diSliderChanged:) forControlEvents:UIControlEventValueChanged];
            UILabel *vl = [UILabel new];
            vl.font = [UIFont monospacedDigitSystemFontOfSize:16 weight:UIFontWeightRegular];
            vl.textAlignment = NSTextAlignmentRight;
            vl.userInteractionEnabled = YES;
            vl.textColor = [UIColor systemBlueColor]; // 提示可点击输入
            [vl addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(diTapValue:)]];
            [box addSubview:sl];
            [box addSubview:vl];
            [cell.contentView addSubview:box];
            objc_setAssociatedObject(cell, "diBox", box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(box, "slider", sl, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(box, "valLabel", vl, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        objc_setAssociatedObject(box, "key", keys[i], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(box, "label", labels[i], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(box, "mn", mins[i], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(box, "mx", maxs[i], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        box.frame = CGRectMake(0, 0, cw, ch);
        UISlider *sl = objc_getAssociatedObject(box, "slider");
        UILabel *vl = objc_getAssociatedObject(box, "valLabel");
        sl.frame = CGRectMake(cw * 0.30, (ch - 31) / 2, cw * 0.38, 31);
        sl.minimumValue = [mins[i] intValue]; sl.maximumValue = [maxs[i] intValue];
        if ((int)round(sl.value) != v) sl.value = v; // 不在拖动中才校准
        vl.text = [NSString stringWithFormat:@"%d", v];
        vl.frame = CGRectMake(cw * 0.70, (ch - 24) / 2, cw * 0.18, 24);
        box.hidden = NO;
    }
    NSString *name = nil;
    if (indexPath.section == secSmall && secSmall >= 0 && indexPath.row == 1) name = [self nameForMode:0];
    if (indexPath.section == secExpand && secExpand >= 0 && indexPath.row == 1) name = [self nameForMode:1];
    if (indexPath.section == secRec && secRec >= 0 && indexPath.row == 1) name = [self nameForMode:2];   /* 2.9.14: 录屏素材行右侧显示当前文件名 */
    if (indexPath.section == secFrame && secFrame >= 0 && indexPath.row == 6) name = [self frameStatusName];
    if (name) {
        if ([cell respondsToSelector:@selector(setValue:)])
            ((void (*)(id, SEL, id))objc_msgSend)(cell, @selector(setValue:), name);
        if ([cell respondsToSelector:@selector(valueLabel)]) {
            UILabel *vl = ((id (*)(id, SEL))objc_msgSend)(cell, @selector(valueLabel));
            if (vl) { vl.text = name; vl.textColor = [UIColor secondaryLabelColor]; }
        }
        if (cell.detailTextLabel) cell.detailTextLabel.text = name;
    }
}

/* Filza 官方 URL 格式: filza://view/路径 或 filza://路径（见 tigisoftware 官方指南），中文路径严格百分号编码 */
- (void)openDirWithConfirm:(NSString *)dir title:(NSString *)title {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
        message:nil // 只留标题一行, 不放路径文字
        preferredStyle:UIAlertControllerStyleAlert]; // 二次确认防误触
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"跳转" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self openDir:dir]; }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)toast:(NSString *)msg {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

/* 2.2.38: 恢复帧率组的自绘滑杆回调(2.2.36 误删, 那时把帧率改成共用布局了)。
   自绘滑杆拖动: 实时保存(取整+clamp) + 实时刷新数值 */
- (void)diSliderChanged:(UISlider *)sl {
    UIView *box = sl.superview;
    NSString *key = objc_getAssociatedObject(box, "key");
    double v = round(sl.value);
    double mn = [objc_getAssociatedObject(box, "mn") doubleValue];
    double mx = [objc_getAssociatedObject(box, "mx") doubleValue];
    if (v < mn) v = mn; if (v > mx) v = mx;
    if (sl.value != v) sl.value = v;
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)@(v), (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    postReload();
    UILabel *vl = objc_getAssociatedObject(box, "valLabel");
    vl.text = [NSString stringWithFormat:@"%d", (int)v];
}

/* 点击右侧数值: 弹框手动输入精确值(取整+clamp) */
- (void)diTapValue:(UITapGestureRecognizer *)tap {
    UIView *box = tap.view.superview;
    NSString *key = objc_getAssociatedObject(box, "key");
    NSString *label = objc_getAssociatedObject(box, "label");
    double mn = [objc_getAssociatedObject(box, "mn") doubleValue];
    double mx = [objc_getAssociatedObject(box, "mx") doubleValue];
    UILabel *vl = objc_getAssociatedObject(box, "valLabel");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:label
        message:[NSString stringWithFormat:@"范围 %.0f ~ %.0f", mn, mx]
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = vl.text;
        tf.keyboardType = UIKeyboardTypeNumberPad;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        double v = round([alert.textFields.firstObject.text doubleValue]);
        if (v < mn) v = mn; if (v > mx) v = mx;
        CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)@(v), (__bridge CFStringRef)kDomain);
        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
        postReload();
        vl.text = [NSString stringWithFormat:@"%d", (int)v];
        UISlider *sl = objc_getAssociatedObject(box, "slider");
        if (sl && (int)round(sl.value) != (int)v) sl.value = v; // 滑杆同步
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)openMaterialDir {
    [self openDirWithConfirm:kMaterialDir title:@"跳转素材目录"];
}

/* 2.7.16: Root.plist 里有一条 "导出日志报告" 的 PSButtonCell 指向 exportLogReport,
   但这个方法从来没实现过 —— Preferences 框架按 action 名字调 selector 时
   抛 unrecognized selector, 设置 App 当场退出。
   这就是**点插件入口就闪退**的真正原因, 而且崩在框架内部,
   我们自己的 diUncaught/信号处理器都来不及介入, 所以日志里一条记录都没有。
   现在补上实现: 收集日志 + 运行环境信息, 写成一份可分享的文本。 */
- (void)exportLogReport {
    @try {
        NSMutableString *rep = [NSMutableString string];
        [rep appendString:@"===== 漂流岛 日志报告 =====\n"];
        [rep appendFormat:@"版本: %@\n", DI_VERSION_STR];
        [rep appendFormat:@"系统: %@ %@\n", UIDevice.currentDevice.systemName, UIDevice.currentDevice.systemVersion];
        [rep appendFormat:@"机型: %@\n", UIDevice.currentDevice.model];
        [rep appendFormat:@"时间: %@\n", [NSDate date]];
        [rep appendFormat:@"素材目录: %@\n", kMaterialDir];

        NSArray *files = @[
            [kMaterialDir stringByAppendingPathComponent:@"driftisland.log"],
            @"/var/mobile/灵动岛/driftisland_crash.log",
        ];
        for (NSString *f in files) {
            [rep appendFormat:@"\n----- %@ -----\n", f.lastPathComponent];
            NSString *txt = [NSString stringWithContentsOfFile:f encoding:NSUTF8StringEncoding error:NULL];
            [rep appendString:txt.length ? txt : @"(空或不存在)"];
            [rep appendString:@"\n"];
        }

        NSString *outPath = [kMaterialDir stringByAppendingPathComponent:@"日志报告.txt"];
        [rep writeToFile:outPath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        diStep(@"导出日志报告: %@", outPath);

        UIActivityViewController *av = [[UIActivityViewController alloc]
            initWithActivityItems:@[[NSURL fileURLWithPath:outPath]] applicationActivities:nil];
        /* iPad 上必须给 sourceView, 否则 present 会崩 */
        if (av.popoverPresentationController) {
            av.popoverPresentationController.sourceView = self.view;
            av.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, 120, 1, 1);
        }
        [self presentViewController:av animated:YES completion:nil];
    } @catch (NSException *e) {
        diStep(@"导出日志报告异常: %@ — %@", e.name, e.reason);
        [self toast:[NSString stringWithFormat:@"导出失败: %@", e.reason ?: e.name]];
    }
}

- (void)openFrameDir {
    [self openDirWithConfirm:kFrameDir title:@"跳转帧率目录"];
}

- (void)openDir:(NSString *)dir {
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/"];
    NSString *enc = [dir stringByAddingPercentEncodingWithAllowedCharacters:allowed];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"filza://view%@", enc]];
    if (!url) url = [NSURL URLWithString:[NSString stringWithFormat:@"filza://%@", enc]];
    if (url) [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
}

@end

@implementation DIMaterialsController
- (NSInteger)matMode { return 0; }
@end

@implementation DIMaterialsSmall
- (NSInteger)matMode { return 0; }
@end

@implementation DIMaterialsExpand
- (NSInteger)matMode { return 1; }
@end

@implementation DIFrameFolders

/* 偏好键: 基类=展开岛音频动画素材(animFolder), 子类=歌词岛左侧(smallAnimFolder)/右侧(miniAudioFolder) */
- (NSString *)prefKey { return @"animFolder"; }

- (void)saveFolder:(NSString *)name {
    CFPreferencesSetAppValue((__bridge CFStringRef)[self prefKey], (__bridge CFPropertyListRef)name, (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge CFStringRef)kNotifyStr, NULL, NULL, YES);
}

/* 2.6.4: 素材根目录 —— 默认帧率素材; 遮罩素材选择页覆写为遮罩素材目录 */
- (NSString *)rootDir { return kFrameDir; }

- (NSArray<NSString *> *)folders {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *out = [NSMutableArray array];
    BOOL hasDirectFrame = NO;
    for (NSString *n in [fm contentsOfDirectoryAtPath:[self rootDir] error:NULL]) {
        NSString *p = [[self rootDir] stringByAppendingPathComponent:n];
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:p isDirectory:&isDir]) continue;
        if (isDir) [out addObject:n];
        else {
            NSString *ext = n.pathExtension.lowercaseString;
            if ([ext isEqualToString:@"png"] || [ext isEqualToString:@"jpg"] || [ext isEqualToString:@"jpeg"]) hasDirectFrame = YES;
        }
    }
    /* 2.6.11: 同上, 避开 __NSCFString 抛 selector */
    out = [diSortStrs(out) mutableCopy];
    if (hasDirectFrame || out.count == 0) [out insertObject:@"默认(全部帧)" atIndex:0];
    return out;
}

- (NSArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *specs = [NSMutableArray array];
        PSSpecifier *g = [PSSpecifier preferenceSpecifierNamed:@"选择素材" target:nil
            set:NULL get:NULL detail:nil cell:PSGroupCell edit:nil];
        [g setProperty:[NSString stringWithFormat:@"点击选择素材文件夹。素材目录: %@", [self rootDir]] forKey:@"footerText"];
        [specs addObject:g];
        NSString *cur = nil;
        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
        id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)[self prefKey], (__bridge CFStringRef)kDomain));
        if ([v isKindOfClass:NSString.class]) cur = v;
        for (NSString *f in [self folders]) {
            BOOL isCur = cur ? [f isEqualToString:cur] : [f isEqualToString:@"默认(全部帧)"];
            NSString *label = isCur ? [NSString stringWithFormat:@"✓ %@", f] : f;
            PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:label target:self
                set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
            [s setButtonAction:@selector(pick:)];
            [s setProperty:f forKey:@"folder"];
            [specs addObject:s];
        }
        _specifiers = specs;
    }
    return _specifiers;
}

- (void)pick:(PSSpecifier *)spec {
    NSString *f = [spec propertyForKey:@"folder"];
    [self saveFolder:[f isEqualToString:@"默认(全部帧)"] ? nil : f];
    NSArray *vcs = self.navigationController.viewControllers;
    UIViewController *parent = (vcs.count >= 2) ? vcs[vcs.count - 2] : nil;
    [self.navigationController popViewControllerAnimated:YES];
    if ([parent respondsToSelector:@selector(reloadSpecifiers)])
        [(id)parent performSelector:@selector(reloadSpecifiers)];
}

- (void)reloadSpecifiers {
    _specifiers = nil;
    [super reloadSpecifiers];
}

@end

#pragma mark - 素材预览网格

static NSCache *diThumbCache(void) {
    static NSCache *c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [NSCache new]; c.countLimit = 60; });
    return c;
}

@interface DIPreviewCell : UICollectionViewCell
@property (nonatomic, strong) UIImageView *iv;
@property (nonatomic, strong) UILabel *lb;
@end
@implementation DIPreviewCell
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _iv = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, frame.size.width, frame.size.height - 20)];
        _iv.contentMode = UIViewContentModeScaleAspectFill;
        _iv.clipsToBounds = YES;
        _iv.layer.cornerRadius = 12;
        _iv.backgroundColor = [UIColor tertiarySystemFillColor];
        _iv.translatesAutoresizingMaskIntoConstraints = NO;
        _lb = [[UILabel alloc] initWithFrame:CGRectZero];
        _lb.font = [UIFont systemFontOfSize:11];
        _lb.textAlignment = NSTextAlignmentCenter;
        _lb.textColor = [UIColor secondaryLabelColor];
        _lb.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_iv];
        [self.contentView addSubview:_lb];
        [NSLayoutConstraint activateConstraints:@[
            [_iv.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
            [_iv.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
            [_iv.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
            [_iv.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-20],
            [_lb.topAnchor constraintEqualToAnchor:_iv.bottomAnchor constant:2],
            [_lb.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
            [_lb.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
        ]];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.layer.cornerRadius = 0;
    if (self.highlighted) self.contentView.alpha = 0.6; else self.contentView.alpha = 1;
}
@end

@interface DIPreviewGrid : UICollectionViewController
@property (nonatomic, assign) NSInteger matMode; /* 0=小岛 1=展开 2=录屏(2.9.13) 3=壁纸更换 */
+ (void)diRefreshHostingList;   /* 2.2.58: 选完素材后让主页那一行立刻刷新 */
/* 2.7.1: 分类 Import 里要用到这些, 先声明一次 */
- (BOOL)isWallpaperMode;
- (NSString *)dirForMode;
- (NSString *)keyForMode;
- (NSArray<NSString *> *)filesForMode;
@end

@implementation DIPreviewGrid
/* 素材目录与偏好键按模式取 —— 小岛/展开/录屏共用主目录(2.9.13: 录屏恢复) */
- (BOOL)isWallpaperMode { return (self.matMode == 3); }   /* 2.7.32: 深色(mode 4)已删除 */
- (NSString *)dirForMode {
    if (self.isWallpaperMode) return kDIWallpaperRoot;
    return kMaterialDir;
}
- (NSString *)keyForMode {
    if (self.matMode == 0) return @"smallIndex";
    if (self.matMode == 2) return @"recIndex";        /* 2.9.13: 录屏素材独立序号 */
    if (self.matMode == 3) return @"wpLightAsset";   /* 2.7.1: 壁纸存的是相对路径字符串, 不是序号 */
    return @"expandIndex";
}
- (NSArray<NSString *> *)filesForMode {
    if (self.isWallpaperMode) return diWallpaperFiles();
    return videoFilesIn([self dirForMode]);
}
- (instancetype)init {
    UICollectionViewFlowLayout *fl = [UICollectionViewFlowLayout new];
    CGFloat w = [UIScreen mainScreen].bounds.size.width - 32;
    fl.itemSize = CGSizeMake((w - 12) / 3, (w - 12) / 3 * 0.72 + 22);
    fl.minimumInteritemSpacing = 6;
    fl.minimumLineSpacing = 14;
    fl.sectionInset = UIEdgeInsetsMake(12, 16, 24, 16);
    return [super initWithCollectionViewLayout:fl];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    /* 2.2.30: 确保滑杆排版已装进 PSSliderCell(尽早装, 免得第一屏还是旧样式) */
    diInstallStepSliderOnPSSliderCell();
    /* 2.7.32: 深浅两套合并, mode 4(深色背景)整体删除 */
    self.title = (self.matMode == 0) ? @"小岛素材"
               : (self.matMode == 2 ? @"录屏素材"
               : (self.matMode == 3 ? @"壁纸更换" : @"展开素材"));
    self.collectionView.backgroundColor = DI_PAGE_BG;
    [self.collectionView registerClass:[DIPreviewCell class] forCellWithReuseIdentifier:@"cell"];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"相册导入" style:UIBarButtonItemStylePlain target:self action:NSSelectorFromString(@"diImportFromAlbumWP")]; // 右上角相册导入(支持图片, 实现在分类里)
    /* 2.7.31: 左侧不再设按钮 —— push 二进页自带系统"‹"返回箭头 + 左滑返回。
       上一版这里设了"关闭"(dismiss), 会盖掉系统返回箭头, push 后就回不去了。 */
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPressDelete:)]; // 长按删除素材
    [self.collectionView addGestureRecognizer:lp];
}
/* 长按视频缩略图 → 确认后删除该素材文件; 若删的是当前选中项, 选中归零并通知岛重载 */
- (void)longPressDelete:(UILongPressGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateBegan) return;
    CGPoint p = [gr locationInView:self.collectionView];
    NSIndexPath *ip = [self.collectionView indexPathForItemAtPoint:p];
    if (!ip || ip.item >= (NSInteger)[self filesForMode].count) return;
    NSString *name = [self filesForMode][ip.item];
    NSString *path = [[self dirForMode] stringByAppendingPathComponent:name];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"删除素材"
        message:[NSString stringWithFormat:@"确定删除 \"%@\" 吗?\n此操作不可恢复", name]
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *act) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
        NSString *key = [self keyForMode];
        id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
        BOOL hitCur = self.isWallpaperMode ? ([v isKindOfClass:NSString.class] && [v isEqualToString:name])
                                           : (v && [v integerValue] == (NSInteger)ip.item);
        if (hitCur) { // 删的是当前选中项 → 归零并刷新
            CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)@0, (__bridge CFStringRef)kDomain);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            postReload();
        }
        [self.collectionView reloadData];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)close {   /* 2.7.31: push 页用 pop 返回(兼容万一被 present 的场合) */
    if (self.navigationController && self.navigationController.viewControllers.count > 1)
        [self.navigationController popViewControllerAnimated:YES];
    else
        [self dismissViewControllerAnimated:YES completion:nil];
}
- (NSInteger)currentIndex {
    if (self.isWallpaperMode) return -1;   /* 壁纸按字符串匹配, 不用序号 */
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)[self keyForMode], (__bridge CFStringRef)kDomain));
    return v ? [v integerValue] : 0;
}

/* 2.7.1: 壁纸模式 —— 判断某一项是不是当前选中 */
- (BOOL)isSelectedName:(NSString *)name atIndex:(NSInteger)idx {
    if (!self.isWallpaperMode) return (idx == [self currentIndex]);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)[self keyForMode], (__bridge CFStringRef)kDomain));
    return [v isKindOfClass:NSString.class] && [v isEqualToString:name];
}
- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)section {
    return (NSInteger)[self filesForMode].count;
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    DIPreviewCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"cell" forIndexPath:ip];
    if (ip.item >= (NSInteger)[self filesForMode].count) return cell;
    NSString *name = [self filesForMode][ip.item];
    BOOL sel = [self isSelectedName:name atIndex:ip.item];
    cell.lb.text = name;
    cell.lb.textColor = sel ? [UIColor systemBlueColor] : [UIColor secondaryLabelColor];
    cell.iv.layer.borderWidth = sel ? 2 : 0;
    cell.iv.layer.borderColor = [UIColor systemBlueColor].CGColor;
    NSString *absPath = [[self dirForMode] stringByAppendingPathComponent:name];
    UIImage *thumb = [diThumbCache() objectForKey:absPath];
    if (thumb) { cell.iv.image = thumb; }
    else if (self.isWallpaperMode && !diWallpaperIsVideoName(name)) {
        /* 2.7.1: 壁纸图片 —— 直接按缩略尺寸解码, 别整张读进内存 */
        cell.iv.image = nil;
        __weak DIPreviewCell *wc = cell;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            UIImage *ui = nil;
            CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:absPath], NULL);
            if (src) {
                NSDictionary *opts = @{(__bridge id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                                       (__bridge id)kCGImageSourceThumbnailMaxPixelSize: @360,
                                       (__bridge id)kCGImageSourceCreateThumbnailWithTransform: @YES};
                CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
                if (cg) { ui = [UIImage imageWithCGImage:cg]; CGImageRelease(cg); }
                CFRelease(src);
            }
            if (ui) [diThumbCache() setObject:ui forKey:absPath];
            dispatch_async(dispatch_get_main_queue(), ^{
                if ([wc.lb.text isEqualToString:name]) wc.iv.image = ui;
            });
        });
    }
    else {
        cell.iv.image = nil;
        __weak DIPreviewCell *wc = cell;
        __weak UICollectionView *wcv = cv;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:[[self dirForMode] stringByAppendingPathComponent:name]] options:nil];
            AVAssetImageGenerator *gen = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
            gen.appliesPreferredTrackTransform = YES;
            gen.maximumSize = CGSizeMake(360, 360);
            NSError *err = nil;
            CGImageRef img = [gen copyCGImageAtTime:CMTimeMake(5, 10) actualTime:NULL error:&err];
            if (img) {
                UIImage *ui = [UIImage imageWithCGImage:img];
                CGImageRelease(img);
                [diThumbCache() setObject:ui forKey:absPath];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if ([wc.lb.text isEqualToString:name]) wc.iv.image = ui;
                    [wcv reloadItemsAtIndexPaths:@[ip]];
                });
            }
        });
    }
    return cell;
}
- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    NSString *key = [self keyForMode];
    if (self.isWallpaperMode) {
        /* 2.7.1: 壁纸存相对路径字符串; 选中即铺满, 没有其它参数 */
        NSString *name = [self filesForMode][ip.item];
        CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)name, (__bridge CFStringRef)kDomain);
        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
            CFSTR("com.abgg332.driftisland/prefsChanged"), NULL, NULL, YES);
        [cv reloadData];
        [self close];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [DIPreviewGrid diRefreshHostingList]; });
        return;
    }
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)@(ip.item), (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    diGridPicked = YES;
    postReload();
    /* 2.2.58: 选完要让"素材选择"那一行**立刻**显示新素材名。
       原来只置 diGridPicked 就 close —— 但网格是 PageSheet 模态,
       主页 cell 不会重新走 willDisplayCell, 只有等返回/重进才刷新(用户 141 反馈)。
       这里关掉弹窗后主动找到主页并 reloadSpecifiers + 重绘可见 cell。 */
    __weak typeof(self) weakSelf = self;
    [self close];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        (void)weakSelf;
        [DIPreviewGrid diRefreshHostingList];
    });
}

/* 2.2.58: 找到当前屏幕上的主页 PSListController, 强制它重建 specifier 并重绘表格,
   这样"素材选择"行右侧的名字会在选完立即可见(不用退出再进)。 */
+ (void)diRefreshHostingList {
    /* 从所有 scene 的窗口根控制器出发, 广度找第一个非素材页的 PSListController。
       用 KVC/selector 取窗口, 绕开 keyWindow/windows 的弃用告警 */
    NSMutableArray<UIViewController *> *queue = [NSMutableArray array];
    id app = (id)UIApplication.sharedApplication;
    NSArray *scenes = [app respondsToSelector:@selector(connectedScenes)]
                    ? ((NSArray *(*)(id, SEL))objc_msgSend)(app, @selector(connectedScenes)) : nil;
    for (id sc in scenes) {
        if (![sc respondsToSelector:@selector(windows)]) continue;
        NSArray *wins = ((NSArray *(*)(id, SEL))objc_msgSend)(sc, @selector(windows));
        for (id w in wins) {
            id root = ((id (*)(id, SEL))objc_msgSend)(w, @selector(rootViewController));
            if (root) [queue addObject:root];
        }
    }
    PSListController *target = nil;
    NSInteger guard = 0;
    while (queue.count && guard++ < 200) {
        UIViewController *vc = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if ([vc isKindOfClass:NSClassFromString(@"PSListController")]
            && ![vc isKindOfClass:[DIMaterialsController class]]) {
            target = (PSListController *)vc;
            break;
        }
        [queue addObjectsFromArray:vc.childViewControllers];
        if (vc.presentedViewController) [queue addObject:vc.presentedViewController];
    }
    if (!target) return;
    [target reloadSpecifiers];
    /* reloadSpecifiers 只重建数据, 屏幕上的 cell 要再刷一次才会显示新文字 */
    UITableView *tv = [target valueForKey:@"table"];
    if (![tv isKindOfClass:UITableView.class]) {
        for (UIView *sv in target.view.subviews) {
            if ([sv isKindOfClass:UITableView.class]) { tv = (UITableView *)sv; break; }
        }
    }
    if (tv) [tv reloadData];
}
@end

@implementation DIMaterialsController (Internal)

- (NSArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *specs = [NSMutableArray array];
        NSInteger cnt = (NSInteger)videoFiles().count;
        (void)cnt;
        NSString *title = (self.matMode == 0) ? @"小岛素材" : @"展开素材";
        [specs addObject:[self groupSpec:title footer:@"进入本页会自动弹出预览网格; 点选封面即生效。素材目录: /var/mobile/灵动岛"]];
        PSSpecifier *btn = [PSSpecifier preferenceSpecifierNamed:@"重新打开预览" target:self
            set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
        [btn setButtonAction:@selector(openGrid:)];
        [specs addObject:btn];
        _specifiers = specs;
    }
    return _specifiers;
}

- (PSSpecifier *)groupSpec:(NSString *)header footer:(NSString *)footer {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:header target:nil
        set:NULL get:NULL detail:nil cell:PSGroupCell edit:nil];
    if (footer) [s setProperty:footer forKey:@"footerText"];
    return s;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    objc_setAssociatedObject(self, "diShown", @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC); // 每次进入重置, 自动弹出预览
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if ([objc_getAssociatedObject(self, "diShown") boolValue]) return;
    objc_setAssociatedObject(self, "diShown", @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DIPreviewGrid *g = [[DIPreviewGrid alloc] init];
    g.matMode = self.matMode;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:g];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:nav animated:YES completion:nil]; // 进入页面立即弹出平铺预览(模态弹窗不动 PSListController 视图结构, 不会闪退)
}

- (void)reloadSpecifiers {
    _specifiers = nil;
    [super reloadSpecifiers];
}

@end



/* 点击"素材选择"直接弹出平铺预览网格(不进二级页) */
/* ===== 2.6.23: 四个子页面(纯排版迁移, 键值与行为零改动) ===== */

/* 小岛设置: 原有开关+素材选择, 文字样式, 隐藏小岛(通知背景之后), 歌词岛(最后) */
/* 锁屏设置: 锁屏通知全部功能(键值零改动) */
/* ===== 2.6.30: 底栏横条页 =====
   从"锁屏通知"里抽出来单独成页(用户: 直接叫底栏横条, 不用自定义)。
   键值全部沿用: homeBarOn / homeBarLen / homeBarHexes / homeBarMode / homeBarFlowOn /
   homeBarFlowDir / homeBarHideOn / homeBarHideFade。功能一个没少。 */
/* ===== 2.6.29: 文字颜色页 =====
   原主页"文字样式"组的全部内容原样搬进来: 文字颜色开关 / 字体颜色 / 流光动态 /
   预览文字效果 / 通知背景。键值完全不变(notifyColorOn / notifyFlowOn / notifyBgOff)。 */
@implementation DITextStylePage
- (NSArray *)buildSpecifiers {
    NSMutableArray *specs = [NSMutableArray array];
    [specs addObject:[self groupSpec:@"文字样式" footer:nil]];
    [specs addObject:[self switchSpec:@"文字颜色" key:@"notifyColorOn" def:@NO]];
    {
        PSSpecifier *gradRow = [self buttonSpec:@"字体颜色" action:@selector(diOpenGradientPanel:)];
        [gradRow setProperty:@"gradient" forKey:@"diKind"];
        [specs addObject:gradRow];
    }
    [specs addObject:[self switchSpec:@"流光动态" key:@"notifyFlowOn" def:@NO]];
    {
        PSSpecifier *prev = [PSSpecifier preferenceSpecifierNamed:@"预览文字效果" target:self
            set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
        [prev setButtonAction:@selector(diPreviewTapped:)];
        [specs addObject:prev];
    }
    /* 3.3.0: 用户要求删除「通知背景」(没什么效果), 下方增加「展开颜色」
       —— 控制放歌时展开岛歌词文字颜色, 颜色跟随上面「字体颜色」的色表 */
    [specs addObject:[self switchSpec:@"展开颜色" key:@"expandColorOn" def:@NO]];
    return specs;
}
/* 字体颜色走独立窗口面板(定义在文件后部), 与主页原来的入口完全一致 */
- (void)diOpenGradientPanel:(PSSpecifier *)spec { diOpenGradientPanelWindow(); }
/* 预览: 通过 Darwin 通知让 SpringBoard 弹示范岛(与主页同一机制) */
- (void)diPreviewTapped:(PSSpecifier *)spec {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR("com.abgg332.driftisland.preview"), NULL, NULL, true);
}
@end

@implementation DILockScreenPage
/* 2.6.28: 与歌词岛同一形态 —— buildSpecifiers + 自己的工具方法, 键值零改动。
   之前闪退是因为继承 DIPrefsController(rootController + Darwin 通知), 换成
   DIMiniBaseController(纯 PSListController)后与歌词岛完全同构。 */
- (NSArray *)buildSpecifiers {
    NSMutableArray *specs = [NSMutableArray array];
    /* 2.8.12: 整页统一为一个"锁屏通知"组 —— 原"通知/播放器发光"整组并入,
       开关改名"背景发光", 所有功能排在锁屏定义之下, 显示统一 */
    [specs addObject:[self groupSpec:@"锁屏通知" footer:nil]];
    /* 2.9.71: 用户要求"每个功能直接全部显示, 不要折叠" —— 去掉所有
       "开关打开才插入子项"的条件。开关只控制功能生效与否, 不再控制这一行的
       显隐; 排列顺序/键值/默认值全部不变, 也不影响其它页面。 */
    [specs addObject:[self switchSpec:@"锁屏定义" key:@"lockWOn" def:@NO]];
    [specs addObject:[self numSlider:@"宽度" key:@"lockWPercent" def:100 mn:50 mx:100]];
    /* 2.8.12: 背景发光(原 2.8.8"通知/播放器发光", 整组并入锁屏通知组) */
    [specs addObject:[self switchSpec:@"背景发光" key:@"lkGlowOn" def:@NO]];
    [specs addObject:[self numSlider:@"发光半径" key:@"lkGlowR" def:8 mn:0 mx:24]];
    {
        PSSpecifier *btn = [PSSpecifier preferenceSpecifierNamed:@"发光颜色" target:self
            set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
        [btn setButtonAction:@selector(diOpenGlowPick:)];
        [specs addObject:btn];
    }
    /* 2.8.35: 背景边框(锁屏所有通知加一圈边框, 宽度/颜色自定义) */
    [specs addObject:[self switchSpec:@"背景边框" key:@"lkFrameOn" def:@NO]];
    [specs addObject:[self numSlider:@"边框宽度" key:@"lkFrameW" def:3 mn:0 mx:12]];
    {
        PSSpecifier *btn = [PSSpecifier preferenceSpecifierNamed:@"边框颜色" target:self
            set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
        [btn setButtonAction:@selector(diOpenFramePick:)];
        [specs addObject:btn];
    }
    /* 2.6.31: 底栏横条全部功能回归锁屏通知页(用户要求: 不要单独一页) */
    [specs addObject:[self switchSpec:@"底栏横条" key:@"homeBarOn" def:@NO]];
    [specs addObject:[self numSlider:@"横条长短" key:@"homeBarLen" def:100 mn:10 mx:200]];
    {
        PSSpecifier *btn = [PSSpecifier preferenceSpecifierNamed:@"横条颜色" target:self
            set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
        [btn setButtonAction:@selector(diOpenHomeBarPick:)];
        [specs addObject:btn];
    }
    [specs addObject:[self switchSpec:@"流光动态" key:@"homeBarFlowOn" def:@NO]];
    {
        PSSpecifier *btn = [PSSpecifier preferenceSpecifierNamed:@"流光方向" target:self
            set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
        [btn setButtonAction:@selector(diPickHomeBarFlowDir:)];
        [specs addObject:btn];
    }
    [specs addObject:[self switchSpec:@"隐藏底部横条" key:@"homeBarHideOn" def:@NO]];
    [specs addObject:[self switchSpec:@"渐变隐藏" key:@"homeBarHideFade" def:@NO]];
    [specs addObject:[self switchSpec:@"启用手势保护" key:@"gestureProtectOn" def:@NO]];
    {
        PSSpecifier *last = specs.lastObject;
        NSString *old = [last propertyForKey:@"footerText"];
        [last setProperty:[NSString stringWithFormat:@"%@\n启用手势保护: ① 上滑需二次确认才退出; ② 横屏静置 2 秒后横条自动彻底隐藏, 随意滑动一下即可重新显示。", old ?: @""]
                   forKey:@"footerText"];
    }

    /* 2.9.26: 强制外观 —— 页面最底部单独分组 */
    [specs addObject:[self groupSpec:@"启动功能" footer:nil]];
    [specs addObject:[self switchSpec:@"启动功能" key:@"themeMasterOn" def:@NO]];
    [specs addObject:[self switchSpec:@"强制深色" key:@"themeForceDark" def:@NO]];
    return specs;
}
/* 横条配色 / 流光方向: 两个都是独立窗口, 直接开(与 HOME 面板同一入口) */
- (void)diOpenHomeBarPick:(PSSpecifier *)spec { diOpenHomeBarPickWindow(); }
- (void)diPickHomeBarFlowDir:(PSSpecifier *)spec {
    NSInteger cur = 0;
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id cv = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("homeBarFlowDir"), (__bridge CFStringRef)kDomain));
    if (cv) cur = [cv integerValue];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"流光方向"
        message:@"横条流光颜色的流动方式(需先开启流光动态)" preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *names = @[@"左→右", @"右→左", @"中间向两边散开", @"两边向中间收紧"];
    for (NSUInteger i = 0; i < names.count; i++) {
        [a addAction:[UIAlertAction actionWithTitle:[names[i] stringByAppendingString:(i == (NSUInteger)cur ? @" ✓" : @"")]
            style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            CFPreferencesSetAppValue(CFSTR("homeBarFlowDir"), (__bridge CFPropertyListRef)(@((NSInteger)i)), (__bridge CFStringRef)kDomain);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            postReload();
            _specifiers = nil; [self reloadSpecifiers];
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = self.view;
    a.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}
/* 2.8.36: 发光/边框颜色统一走 DIColorPick 预设面板(内置多彩 + 自定义) */
- (void)diOpenGlowPick:(PSSpecifier *)spec {
    [self diOpenColorPickForKey:@"lkGlowHex" title:@"发光颜色"];
}
- (void)diOpenFramePick:(PSSpecifier *)spec {
    [self diOpenColorPickForKey:@"lkFrameHex" title:@"边框颜色"];
}
/* DIColorPick 实现在文件后部, 这里走运行时查找 + KVC 设键, 不依赖类型可见性 */
- (void)diOpenColorPickForKey:(NSString *)key title:(NSString *)title {
    @try {
        Class cls = NSClassFromString(@"DIColorPick");
        if (!cls) { diStep(@"配色: 类缺失"); return; }
        UIViewController *vc = [[cls alloc] initWithNibName:nil bundle:nil];
        [vc setValue:key forKey:@"prefKey"];
        diPushPanel(vc, title, nil);
    } @catch (NSException *e) {
        diStep(@"配色: 打开失败 %@", e.reason ?: @"(未知)");
    }
}
/* 发光颜色: 预设 + 自定义(多色逗号分隔, 呼吸轮换) */
- (void)diPickGlowColor:(PSSpecifier *)spec {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    NSString *cur = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("lkGlowHex"), (__bridge CFStringRef)kDomain)) ?: @"";
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"发光颜色"
        message:@"选预设, 或自定义输入十六进制色值;\n多个色值用逗号分隔(如 00AEFF,B570E3)即为多色呼吸" preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *names = @[@"天蓝", @"紫", @"金", @"青绿", @"白", @"粉", @"多彩呼吸", @"自定义…"];
    NSArray *hexes = @[@"00AEFF", @"B570E3", @"FFD700", @"00FF87", @"FFFFFF", @"FF5FA2",
                       @"00AEFF,B570E3,FFD700,00FF87", @""];
    for (NSUInteger i = 0; i < names.count; i++) {
        BOOL isCur = ((NSString *)hexes[i]).length && [((NSString *)hexes[i]) isEqualToString:cur.uppercaseString];
        [a addAction:[UIAlertAction actionWithTitle:[names[i] stringByAppendingString:(isCur ? @" ✓" : @"")]
            style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            if (i == names.count - 1) { [self diPickGlowCustom]; return; }
            CFPreferencesSetAppValue(CFSTR("lkGlowHex"), (__bridge CFPropertyListRef)hexes[i], (__bridge CFStringRef)kDomain);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            postReload();
            _specifiers = nil; [self reloadSpecifiers];
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = self.view;
    a.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}
/* 自定义发光色: 输入框收十六进制(支持 # 前缀与多色逗号) */
- (void)diPickGlowCustom {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"自定义发光颜色"
        message:@"填十六进制色值, 如 00AEFF;\n多个色值用逗号分隔即为多色呼吸" preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
        NSString *cur = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("lkGlowHex"), (__bridge CFStringRef)kDomain));
        tf.text = cur ?: @"00AEFF";
        tf.placeholder = @"00AEFF";
        tf.keyboardType = UIKeyboardTypeASCIICapable;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *hex = a.textFields.firstObject.text ?: @"";
        hex = [hex stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (hex.length) {
            CFPreferencesSetAppValue(CFSTR("lkGlowHex"), (__bridge CFPropertyListRef)hex.uppercaseString, (__bridge CFStringRef)kDomain);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            postReload();
        }
        _specifiers = nil; [self reloadSpecifiers];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
/* 2.8.35: 边框颜色: 预设 + 自定义(与发光颜色同一套交互, 键改 lkFrameHex) */
- (void)diPickFrameColor:(PSSpecifier *)spec {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    NSString *cur = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("lkFrameHex"), (__bridge CFStringRef)kDomain)) ?: @"";
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"边框颜色"
        message:@"选预设, 或自定义输入十六进制色值;\n多个色值用逗号分隔(如 00AEFF,B570E3)即为多色呼吸" preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *names = @[@"天蓝", @"紫", @"金", @"青绿", @"白", @"粉", @"多彩呼吸", @"自定义…"];
    NSArray *hexes = @[@"00AEFF", @"B570E3", @"FFD700", @"00FF87", @"FFFFFF", @"FF5FA2",
                       @"00AEFF,B570E3,FFD700,00FF87", @""];
    for (NSUInteger i = 0; i < names.count; i++) {
        BOOL isCur = ((NSString *)hexes[i]).length && [((NSString *)hexes[i]) isEqualToString:cur.uppercaseString];
        [a addAction:[UIAlertAction actionWithTitle:[names[i] stringByAppendingString:(isCur ? @" ✓" : @"")]
            style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            if (i == names.count - 1) { [self diPickFrameCustom]; return; }
            CFPreferencesSetAppValue(CFSTR("lkFrameHex"), (__bridge CFPropertyListRef)hexes[i], (__bridge CFStringRef)kDomain);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            postReload();
            _specifiers = nil; [self reloadSpecifiers];
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = self.view;
    a.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}
/* 自定义边框色: 输入框收十六进制(支持 # 前缀与多色逗号) */
- (void)diPickFrameCustom {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"自定义边框颜色"
        message:@"填十六进制色值, 如 00AEFF;\n多个色值用逗号分隔即为多色呼吸" preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
        NSString *cur = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("lkFrameHex"), (__bridge CFStringRef)kDomain));
        tf.text = cur ?: @"00AEFF";
        tf.placeholder = @"00AEFF";
        tf.keyboardType = UIKeyboardTypeASCIICapable;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *hex = a.textFields.firstObject.text ?: @"";
        hex = [hex stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (hex.length) {
            CFPreferencesSetAppValue(CFSTR("lkFrameHex"), (__bridge CFPropertyListRef)hex.uppercaseString, (__bridge CFStringRef)kDomain);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            postReload();
        }
        _specifiers = nil; [self reloadSpecifiers];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
@end



@implementation DIPrefsController (Grid)
- (void)presentGridMode:(NSInteger)mode {
    DIPreviewGrid *g = [[DIPreviewGrid alloc] init];
    g.matMode = mode;
    /* 2.7.30: 从 pageSheet 模态改成 **push 二进页面** —— 和"浅色/深色背景"选择页
       同一形态: 左上角自动是系统"‹"返回, 支持左滑返回, 不再盖在页面上。 */
    g.navigationItem.leftBarButtonItem = nil;   /* 左侧交给系统返回箭头 */
    [self.navigationController pushViewController:g animated:YES];
}
- (void)openSmallGrid:(PSSpecifier *)s { [self presentGridMode:0]; }
- (void)openExpandGrid:(PSSpecifier *)s { [self presentGridMode:1]; }
- (void)openRecGrid:(PSSpecifier *)s { [self presentGridMode:2]; }   /* 2.9.13: 录屏素材 */
/* 相册素材导入: PHPicker(系统相册选择器, 无需相册权限)选视频, 拷入素材目录 */
- (void)importFromAlbum {
    Class phpPicker = NSClassFromString(@"PHPickerViewController");
    Class phpCfg = NSClassFromString(@"PHPickerConfiguration");
    if (!phpPicker || !phpCfg) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"相册导入" message:@"当前系统不可用(PHPicker 需要 iOS 14+)" preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }
    id cfg = [[phpCfg alloc] init];
    Class f = NSClassFromString(@"PHPickerFilter");
    if ([cfg respondsToSelector:@selector(setFilter:)] && [f respondsToSelector:@selector(videosFilter)])
        [cfg performSelector:@selector(setFilter:) withObject:((id (*)(id, SEL))objc_msgSend)(f, @selector(videosFilter))]; // 只显示视频
    if ([cfg respondsToSelector:@selector(setSelectionLimit:)])
        [cfg performSelector:@selector(setSelectionLimit:) withObject:@0]; // 0=不限制, 多选多导
    id p = [[phpPicker alloc] initWithConfiguration:cfg];
    if ([p respondsToSelector:@selector(setDelegate:)]) [p performSelector:@selector(setDelegate:) withObject:self];
    [self presentViewController:p animated:YES completion:nil];
}

- (void)picker:(id)picker didFinishPicking:(NSArray *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!results.count) return;
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:kMaterialDir withIntermediateDirectories:YES attributes:nil error:nil];
    __block NSInteger okCnt = 0, failCnt = 0;
    __block NSString *firstNew = nil;
    dispatch_group_t grp = dispatch_group_create();
    for (id r in results) {
        id provider = [r valueForKey:@"itemProvider"];
        NSString *sugg = [provider respondsToSelector:@selector(suggestedName)] ? [provider performSelector:@selector(suggestedName)] : nil;
        dispatch_group_enter(grp);
        [provider loadFileRepresentationForTypeIdentifier:@"public.movie" completionHandler:^(NSURL *url, NSError *err) {
            if (url) {
                NSString *ext = url.pathExtension.length ? url.pathExtension : @"mov";
                NSString *base = @"相册导入";
                if (sugg.length) {
                    base = sugg.pathExtension.length ? sugg.stringByDeletingPathExtension : sugg;
                    base = [base stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
                }
                NSString *name = [NSString stringWithFormat:@"%@.%@", base, ext];
                NSString *dst = [kMaterialDir stringByAppendingPathComponent:name];
                NSInteger n = 1;
                while ([fm fileExistsAtPath:dst]) { // 重名自动加序号
                    name = [NSString stringWithFormat:@"%@_%ld.%@", base, (long)n++, ext];
                    dst = [kMaterialDir stringByAppendingPathComponent:name];
                }
                NSError *cpErr = nil;
                if ([fm copyItemAtURL:url toURL:[NSURL fileURLWithPath:dst] error:&cpErr]) {
                    okCnt++;
                    if (!firstNew) firstNew = name;
                } else failCnt++;
            } else failCnt++;
            dispatch_group_leave(grp);
        }];
    }
    dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
        NSString *msg;
        if (failCnt > 0) msg = [NSString stringWithFormat:@"成功 %ld 个, 失败 %ld 个", (long)okCnt, (long)failCnt];
        else if (okCnt == 1) msg = [NSString stringWithFormat:@"已导入: %@", firstNew];
        else msg = [NSString stringWithFormat:@"已导入 %ld 个素材", (long)okCnt];
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"相册素材导入" message:msg preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
    });
}
@end

/* 素材预览网格页(小岛/展开)的相册导入: 同一套 PHPicker 逻辑, 导入完成后自动刷新网格 */
/* 2.7.1: 壁纸/素材的相册导入 delegate —— 单独一个对象。
   为什么不用 DIPreviewGrid 自己当 delegate:
   同一个文件里 DIPrefsController(Grid) 已经实现过 picker:didFinishPicking:,
   两个分类同名方法会被 linker 当成"覆盖", 运行时到底走哪份不确定(会静默导到错目录)。
   用独立类各自持有自己的实现, 彻底隔离。 */
@interface DIAlbumImporter : NSObject
@property (nonatomic, strong) UICollectionView *grid;   /* 导入完刷这个网格 */
@property (nonatomic, copy) NSString *dir;              /* 落盘目录 */
@property (nonatomic, assign) BOOL allowImage;          /* YES = 图片和视频都收(壁纸) */
@property (nonatomic, assign) BOOL wallpaperMode;       /* 壁纸: 选中写的键是字符串 */
@property (nonatomic, copy) NSString *prefKey;
- (void)finishImportWithResults:(NSArray *)results;
@end

@implementation DIAlbumImporter

- (void)openPickerFrom:(UIViewController *)vc {
    Class phpPicker = NSClassFromString(@"PHPickerViewController");
    Class phpCfg = NSClassFromString(@"PHPickerConfiguration");
    if (!phpPicker || !phpCfg) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"相册导入"
            message:@"当前系统不可用(PHPicker 需要 iOS 14+)" preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [vc presentViewController:a animated:YES completion:nil];
        return;
    }
    id cfg = [[phpCfg alloc] init];
    Class f = NSClassFromString(@"PHPickerFilter");
    if ([cfg respondsToSelector:@selector(setFilter:)] && f) {
        id filter = nil;
        if (self.allowImage && [f respondsToSelector:@selector(anyFilter)]) {
            filter = ((id (*)(id, SEL))objc_msgSend)(f, @selector(anyFilter));      /* 图片+视频 */
        } else if ([f respondsToSelector:@selector(videosFilter)]) {
            filter = ((id (*)(id, SEL))objc_msgSend)(f, @selector(videosFilter));   /* 只有视频 */
        }
        if (filter) [cfg performSelector:@selector(setFilter:) withObject:filter];
    }
    if ([cfg respondsToSelector:@selector(setSelectionLimit:)])
        [cfg performSelector:@selector(setSelectionLimit:) withObject:@0];          /* 0=多选 */
    id p = [[phpPicker alloc] initWithConfiguration:cfg];
    if ([p respondsToSelector:@selector(setDelegate:)]) [p performSelector:@selector(setDelegate:) withObject:self];
    /* picker 自己会持有 delegate(weak?) —— 用关联对象挂在 vc 上, 保证活到回调结束 */
    objc_setAssociatedObject(vc, "diAlbumImporter", self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [vc presentViewController:p animated:YES completion:nil];
}

/* 单个 provider → 落地文件名; 失败回调 nil */
- (void)copyProvider:(id)provider suggested:(NSString *)sugg isImage:(BOOL)isImage
                done:(void (^)(NSString *saved))done {
    NSFileManager *fm = [NSFileManager defaultManager];
    /* 2.7.30: 目录权限显式 0777 —— 之前 attributes:nil 建出来的目录可能没有写权限,
       拷贝文件静默失败, 表现就是"选完确定, 素材没进来"(用户本次报的导入失效)。 */
    [fm createDirectoryAtPath:self.dir withIntermediateDirectories:YES
                   attributes:@{NSFilePosixPermissions: @0777} error:NULL];
    void (^finish)(NSString *) = ^(NSString *saved) {
        dispatch_async(dispatch_get_main_queue(), ^{
            diStep(@"[相册导入] 落地%@: %@ (目录 %@)", saved ? @"成功" : @"失败", saved ?: @"nil", self.dir);
            if (done) done(saved);
        });
    };
    NSString *typeId = isImage ? @"public.image" : @"public.movie";
    diStep(@"[相册导入] 开始取文件: %@ 类型=%@ 建议=%@", self.dir.lastPathComponent, typeId, sugg ?: @"(无)");
    [provider loadFileRepresentationForTypeIdentifier:typeId completionHandler:^(NSURL *url, NSError *err) {
        if (!url) {
            diStep(@"[相册导入] 系统没给出文件(loadFileRepresentation 失败): %@", err.localizedDescription ?: @"(无错误信息)");
            finish(nil);
            return;
        }
        NSString *ext = url.pathExtension.length ? url.pathExtension.lowercaseString : (isImage ? @"png" : @"mov");
        BOOL needConv = isImage && !([ext isEqualToString:@"png"] || [ext isEqualToString:@"jpg"] ||
                                     [ext isEqualToString:@"jpeg"]);
        NSString *base = sugg.length ? sugg.stringByDeletingPathExtension : @"相册导入";
        base = [base stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
        if (base.length > 60) base = [base substringToIndex:60];
        if (needConv) {
            /* 相册里多数是 HEIC —— 统一转码。JPEG 优先(兼容好/体积小), 转不动再试 PNG,
               都不行就原样落盘(至少文件在, 用户能看到为什么没出现在网格里)。 */
            NSData *d = [NSData dataWithContentsOfURL:url];
            UIImage *im = d ? [UIImage imageWithData:d] : nil;
            NSData *out = nil;
            NSString *oext = @"jpg";
            if (im) {
                out = UIImageJPEGRepresentation(im, 0.92);
                if (!out) { out = UIImagePNGRepresentation(im); oext = @"png"; }
            }
            if (out) {
                NSString *name = [NSString stringWithFormat:@"%@.%@", base, oext];
                NSString *dst = [self.dir stringByAppendingPathComponent:name];
                NSInteger n = 1;
                while ([fm fileExistsAtPath:dst])
                    name = [NSString stringWithFormat:@"%@_%ld.%@", base, (long)n++, oext],
                    dst = [self.dir stringByAppendingPathComponent:name];
                finish([out writeToFile:dst atomically:YES] ? name : nil);
                return;
            }
            /* 转码失败: 直接把原文件拷进去(HEIC 网格不认, 但总比静默丢掉好, 日志里有交待) */
            diStep(@"[相册导入] 图片转码失败, 原样拷贝: %@", url.lastPathComponent);
        }
        NSString *name = [NSString stringWithFormat:@"%@.%@", base, ext];
        NSString *dst = [self.dir stringByAppendingPathComponent:name];
        NSInteger n = 1;
        while ([fm fileExistsAtPath:dst]) {
            name = [NSString stringWithFormat:@"%@_%ld.%@", base, (long)n++, ext];
            dst = [self.dir stringByAppendingPathComponent:name];
        }
        BOOL ok = [fm copyItemAtURL:url toURL:[NSURL fileURLWithPath:dst] error:NULL];
        if (!ok) {
            /* 同一进程里 PHPicker 的临时文件只读且只允许读一次 —— 拷不动就改读内容再写 */
            NSData *raw = [NSData dataWithContentsOfURL:url];
            ok = raw.length ? [raw writeToFile:dst atomically:YES] : NO;
        }
        finish(ok ? name : nil);
    }];
}

- (void)picker:(id)picker didFinishPicking:(NSArray *)results {
    /* 2.7.5 修"点相册导入→取消 会卡死":
       旧写法先 dismissViewControllerAnimated:YES 再立刻弹结果 alert; 取消时 results.count==0
       直接 return —— 但 PHPicker 的 delegate 方法返回后 picker 自己还会做一次收尾,
       两次 dismiss 抢同一层 presentation, 结果设置页卡在"正在关闭"状态, 表现为整页卡死。
       现在: 先把结果拷出来, dismiss 完成后(completion 里)再处理, 并且无论成功/取消都保证回调。 */
    NSArray *picked = [results copy];
    __weak typeof(self) weakSelf = self;
    [picker dismissViewControllerAnimated:YES completion:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf finishImportWithResults:picked];
        });
    }];
}

- (void)finishImportWithResults:(NSArray *)results {
    if (!results.count) {
        /* 取消: 什么都不弹, 只刷新一下网格, 保证界面回到可用状态 */
        [self.grid reloadData];
        return;
    }
    __block NSInteger okCnt = 0, failCnt = 0;
    __block NSString *firstNew = nil;
    dispatch_group_t grp = dispatch_group_create();
    for (id r in results) {
        id provider = [r valueForKey:@"itemProvider"];
        NSString *sugg = [provider respondsToSelector:@selector(suggestedName)] ? [provider performSelector:@selector(suggestedName)] : nil;
        BOOL isImage = NO;
        if (self.allowImage) {
            /* 2.7.30: 先判视频再判图片。之前的顺序在"两个类型都判不出来"时会把
               扩展名不认识的视频当成图片 → 走图片转码 → 必然失败 → 静默丢素材。 */
            Class ut = NSClassFromString(@"UTType");
            BOOL img = NO, mov = NO;
            if (ut && [provider respondsToSelector:@selector(hasItemConformingToTypeIdentifier:)]) {
                if ([ut respondsToSelector:@selector(imageType)])
                    img = ((BOOL (*)(id, SEL, id))objc_msgSend)(provider, @selector(hasItemConformingToTypeIdentifier:),
                            ((id (*)(id, SEL))objc_msgSend)(ut, @selector(imageType)));
                if ([ut respondsToSelector:@selector(movieType)])
                    mov = ((BOOL (*)(id, SEL, id))objc_msgSend)(provider, @selector(hasItemConformingToTypeIdentifier:),
                            ((id (*)(id, SEL))objc_msgSend)(ut, @selector(movieType)));
            }
            if (mov && !img) isImage = NO;
            else if (img && !mov) isImage = YES;
            else {
                /* 都判不出来 → 按扩展名: 认识的视频扩展名才算视频, 其余一律当图片 */
                NSString *e = sugg.pathExtension.lowercaseString;
                isImage = !([e isEqualToString:@"mp4"] || [e isEqualToString:@"mov"] ||
                            [e isEqualToString:@"m4v"] || [e isEqualToString:@"avi"]);
            }
        } else {
            isImage = NO;   /* 只收视频的模式 */
        }
        dispatch_group_enter(grp);
        [self copyProvider:provider suggested:sugg isImage:isImage done:^(NSString *saved) {
            if (saved) { okCnt++; if (!firstNew) firstNew = saved; } else failCnt++;
            dispatch_group_leave(grp);
        }];
    }
    __weak typeof(self) weakSelf2 = self;
    dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
        DIAlbumImporter *me = weakSelf2;
        if (!me) return;
        NSString *msg;
        if (failCnt > 0) msg = [NSString stringWithFormat:@"成功 %ld 个, 失败 %ld 个", (long)okCnt, (long)failCnt];
        else if (okCnt == 1) msg = [NSString stringWithFormat:@"已导入: %@", firstNew];
        else msg = [NSString stringWithFormat:@"已导入 %ld 个素材", (long)okCnt];
        [me.grid reloadData];
        /* 2.7.5: 不再自己找"最顶上的 presentedViewController"乱弹 —— 上面已经有系统 picker 的
           关闭动画在跑, 抢着 present 就会卡住。改成延迟到 picker 完全关闭之后再弹。 */
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            UIViewController *presenter = me.grid.window.rootViewController;
            while (presenter.presentedViewController) presenter = presenter.presentedViewController;
            if (!presenter) return;
            UIAlertController *a = [UIAlertController alertControllerWithTitle:@"相册素材导入"
                message:msg preferredStyle:UIAlertControllerStyleAlert];
            [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
            [presenter presentViewController:a animated:YES completion:nil];
        });
    });
}
@end

/* DIPreviewGrid 的导入入口: 建 importer → 弹选择器。
   方法名带 di 前缀, 避免与 DIPrefsController(Grid) 的 importFromAlbum 冲突。 */
@implementation DIPreviewGrid (Import)
- (void)diImportFromAlbumWP {
    DIAlbumImporter *imp = [DIAlbumImporter new];
    imp.grid = self.collectionView;
    imp.dir = [self dirForMode];
    imp.allowImage = self.isWallpaperMode;      /* 壁纸: 图片+视频; 岛素材: 只视频 */
    imp.wallpaperMode = self.isWallpaperMode;
    imp.prefKey = [self keyForMode];
    [imp openPickerFrom:self];
}
@end

#pragma mark - 2.2.8 自定义取色页(图三式: 大预览 + HEX + RGB 三滑杆) 与 多色列表面板(图二式)

/* 单个颜色的精细编辑页 */
@interface DIColorEditor : UIViewController <UITextFieldDelegate>
@property (nonatomic, assign) NSInteger colorIndex;
@property (nonatomic, strong) UIColor *curColor;
- (instancetype)initWithIndex:(NSInteger)idx;
@end

@implementation DIColorEditor {
    UIView *_preview;
    UITextField *_hexField;
    UISlider *_rs, *_gs, *_bs;
    UILabel *_rv, *_gv, *_bv;
    UILabel *_tmpValueLabel;
}

- (instancetype)initWithIndex:(NSInteger)idx {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _colorIndex = idx;
        /* 2.7.15: 读色失败不能拖垮 init —— 给白色兜底 */
        UIColor *c = nil;
        @try {
            NSArray *cs = diReadColors();
            NSString *hex = (idx >= 0 && idx < (NSInteger)cs.count) ? cs[idx] : @"FFFFFF";
            c = diColorFromHexStr(hex, [UIColor whiteColor]);
        } @catch (NSException *e) {
            diStep(@"调色页: init 读色异常: %@ — %@", e.name, e.reason);
        }
        _curColor = c ?: [UIColor whiteColor];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = DI_PAGE_BG;
    self.title = [NSString stringWithFormat:@"第 %ld 个颜色", (long)(_colorIndex + 1)];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"取消" style:UIBarButtonItemStylePlain target:self action:@selector(diCancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"完成" style:UIBarButtonItemStyleDone target:self action:@selector(diDone)];

    CGFloat W = self.view.bounds.size.width;
    if (W < 100) W = [UIScreen mainScreen].bounds.size.width;
    CGFloat pad = 20;

    /* 大预览块 */
    _preview = [[UIView alloc] initWithFrame:CGRectMake(pad, 90, W - pad * 2, 110)];
    _preview.layer.cornerRadius = 18;
    _preview.layer.masksToBounds = YES;
    [self.view addSubview:_preview];

    /* HEX 输入框 */
    _hexField = [[UITextField alloc] initWithFrame:CGRectMake(pad, 220, W - pad * 2, 54)];
    _hexField.backgroundColor = DI_CARD_BG;
    _hexField.layer.cornerRadius = 12;
    _hexField.textAlignment = NSTextAlignmentCenter;
    _hexField.font = [UIFont boldSystemFontOfSize:22];
    _hexField.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    _hexField.autocorrectionType = UITextAutocorrectionTypeNo;
    _hexField.returnKeyType = UIReturnKeyDone;
    _hexField.delegate = self;
    _hexField.textColor = [UIColor labelColor];
    [_hexField addTarget:self action:@selector(hexChanged) forControlEvents:UIControlEventEditingChanged];
    /* 2.2.24: 结束编辑(点完成/收起键盘)时也写一次, 避免只输入不触发 EditingChanged 的情况 */
    [_hexField addTarget:self action:@selector(hexCommit) forControlEvents:UIControlEventEditingDidEnd];
    [self.view addSubview:_hexField];

    /* RGB 三滑杆 */
    _rs = [self makeSlider:300 label:@"红 R" red:YES]; _rv = [self lastSliderValueLabel];
    _gs = [self makeSlider:360 label:@"绿 G" red:NO];  _gv = [self lastSliderValueLabel];
    _bs = [self makeSlider:420 label:@"蓝 B" red:NO];  _bv = [self lastSliderValueLabel];
    [self syncFromColor];
}

- (UILabel *)lastSliderValueLabel { return _tmpValueLabel; }
- (UISlider *)makeSlider:(CGFloat)y label:(NSString *)title red:(BOOL)red {
    CGFloat W = self.view.bounds.size.width;
    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(20, y, 60, 30)];
    t.text = title;
    t.font = [UIFont boldSystemFontOfSize:17];
    [self.view addSubview:t];

    UISlider *s = [[UISlider alloc] initWithFrame:CGRectMake(80, y, W - 80 - 90, 30)];
    s.minimumValue = 0; s.maximumValue = 255;
    [s addTarget:self action:@selector(sliderChanged) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:s];

    UILabel *v = [[UILabel alloc] initWithFrame:CGRectMake(W - 85, y - 4, 65, 38)];
    v.backgroundColor = DI_FIELD_BG;
    v.layer.cornerRadius = 10;
    v.layer.masksToBounds = YES;
    v.textAlignment = NSTextAlignmentCenter;
    v.font = [UIFont boldSystemFontOfSize:19];
    [self.view addSubview:v];
    _tmpValueLabel = v;
    if (red) s.minimumTrackTintColor = [UIColor systemRedColor];
    return s;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    /* 颜色条颜色由 syncFromColor 设置; 这里只补滑杆轨道颜色 */
    if (_gs) _gs.minimumTrackTintColor = [UIColor systemGreenColor];
    if (_bs) _bs.minimumTrackTintColor = [UIColor systemBlueColor];
}

- (void)syncFromColor {
    /* 2.7.15: 全部空值兜底 —— 点色块闪退最可能就崩在这里:
       _curColor 为 nil 时 [_curColor getRed:...] 在 arm64e 上是野指针调用,
       _gs/_bs 还没建好时直接赋值 value 也可能出问题。 */
    if (!_curColor) _curColor = [UIColor whiteColor];
    CGFloat r = 1, g = 1, b = 1, a = 1;
    @try { [_curColor getRed:&r green:&g blue:&b alpha:&a]; }
    @catch (__unused NSException *e) { r = g = b = 1; }
    _preview.backgroundColor = _curColor;
    if (_rv) _rv.text = [NSString stringWithFormat:@"%d", (int)lround(r * 255)];
    if (_gv) _gv.text = [NSString stringWithFormat:@"%d", (int)lround(g * 255)];
    if (_bv) _bv.text = [NSString stringWithFormat:@"%d", (int)lround(b * 255)];
    if (_rs && _gs && _bs) {
        _rs.value = r * 255; _gs.value = g * 255; _bs.value = b * 255;
    }
    if (_hexField && !_hexField.isFirstResponder) _hexField.text = diHexFromColor(_curColor);
}

- (void)sliderChanged {
    _curColor = [UIColor colorWithRed:_rs.value / 255.0 green:_gs.value / 255.0 blue:_bs.value / 255.0 alpha:1.0];
    [self syncFromColor];
    [self diSaveNow];
}

- (void)hexChanged {
    NSString *h = _hexField.text;
    if (h.length != 6) return;
    _curColor = diColorFromHexStr(h, _curColor);
    [self syncFromColor];
    [self diSaveNow];
}

- (BOOL)textFieldShouldReturn:(UITextField *)tf { [tf resignFirstResponder]; [self hexCommit]; return YES; }

/* 2.2.24: 失焦时兜底写一次 —— 用户输入 6 位后直接点"完成"也能生效 */
- (void)hexCommit {
    NSString *h = [_hexField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    h = [h stringByReplacingOccurrencesOfString:@"#" withString:@""];
    if (h.length < 6) return;
    UIColor *c = diColorFromHexStr(h, nil);
    if (!c) return;
    _curColor = c;
    [self syncFromColor];
    [self diSaveNow];
    diStep(@"调色页: HEX 提交 %@", h.uppercaseString);
}

- (void)diSaveNow {
    NSMutableArray *cs = [diReadColors() mutableCopy];
    if (_colorIndex < 0 || _colorIndex >= (NSInteger)cs.count) return;
    cs[_colorIndex] = diHexFromColor(_curColor);
    diWriteColors(cs);
    diColorChangedNotify(); // 2.2.11: 拖动滑杆即刻生效, 不用点完成
    static CFAbsoluteTime lastLog;
    CFAbsoluteTime t = CFAbsoluteTimeGetCurrent();
    if (t - lastLog > 0.5) {
        lastLog = t;
        diStep(@"调色页: 第 %ld 色 → %@", (long)(_colorIndex + 1), diHexFromColor(_curColor));
    }
}
/* 2.2.23: 本页既可能被 push(旧路径) 也可能被 present(面板里), 两种都要能关;
   否则被 present 时 popViewController 对 modal 栈无效 → "点完成没反应" */
- (void)diCloseSelf {
    if (self.presentingViewController && self.navigationController.viewControllers.firstObject == self) {
        [self dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    if (self.navigationController.viewControllers.count > 1) {
        [self.navigationController popViewControllerAnimated:YES];
        return;
    }
    [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)diCancel {
    [self diCloseSelf];
}
- (void)diDone {
    [self diSaveNow];
    diStep(@"调色页: 点了完成, 已写入第 %ld 个颜色 = %@", (long)(_colorIndex + 1), diHexFromColor(_curColor));
    [self diCloseSelf];
}
@end

#pragma mark - 多色面板 2.2.22: 独立窗口实现(彻底绕开设置页重排)

/* 2.2.22 复盘: 面板做成 push 进 PSListController 的 UIViewController 时,
   Preferences 会持续重排/重建视图树 —— 日志里"色块已刷新"在 0.3 秒内刷了 40 多次,
   点击落在被重建掉的旧按钮上 → 加减色永远没反应(2.2.20/2.2.21 两版都栽在这)。
   现在改用独立 UIWindow(和预览浮层同一套手法), 完全脱离 Preferences 的视图树:
   建一次、不重建、不发通知自刷新 → 点哪儿就是哪儿。 */

static UIWindow *gPanelWin;

/* 2.7.9: 面板被 push 进设置页导航栈后, 系统导航栏已经显示了标题, 面板自绘的那条
   「‹ 返回 + 标题」就会和系统导航栏标题**上下叠字**(用户截图里的"横条颜色/横条颜色")。
   这里统一处理: 在导航栈里 → 整条自绘栏隐藏 + 内容整体上移到安全区顶部;
   退回独立窗口 → 自绘栏照常显示(此时没有系统导航栏, 必须有返回键)。 */
/* 2.7.10: 面板顶部这层"自制导航条"彻底不用了 —— 一律隐藏。
   原因: 进栈后系统导航栏已经占了一条, 再留一条就是双层占位, 页面被往下推、第一行内容被压住。
   独立窗口那条退路也一并隐藏(它本来就没有场景会走到, 留着只会意外露出来压住内容)。
   内容起始位置交给页面自己算: 进栈时页面坐标 = 导航栏正下方, 值很小; 不在栈里就留足状态栏。 */
static void diStyleOwnBar(UIViewController *vc, UIView *bar, CGFloat *topPadPtr) {
    if (!vc || !bar) return;
    BOOL pushed = (vc.navigationController != nil);
    bar.hidden = YES;
    /* 2.7.11: 进栈时留 28 —— 240 版给 4 还是贴边(用户说"有点遮挡"),
       系统导航栏下沿到第一行内容之间需要一段肉眼可见的呼吸距离。 */
    if (topPadPtr) *topPadPtr = pushed ? 28 : 58;
}

@interface DIGradientPanel : UIViewController
@end

/* 事件入口: 面板每次回到前台都强制重画色块(调色页确定后回来就靠这条) */
static void diPanelReRefresh(CFNotificationCenterRef c, void *obs, CFStringRef name,
                             const void *obj, CFDictionaryRef info);

@implementation DIGradientPanel {
    UIButton *_addBtn, *_delBtn, *_batchBtn, *_doneBtn;
    UIScrollView *_scroll;
    NSMutableArray *_swatches;
    UIView *_previewCard;      /* 2.2.23: 恢复预览 —— 用户第一次就要的那块 */
    UILabel *_previewLabel;
    CAGradientLayer *_previewGrad;
}

/* 一次性搭好, 之后只 refresh(改色块颜色/显隐), 从不删视图 */
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = DI_PAGE_BG;
    diStep(@"面板: viewDidLoad 进入 (独立窗口版)");

    CGFloat W = self.view.bounds.size.width;
    if (W < 100) W = [UIScreen mainScreen].bounds.size.width;

    /* 顶部导航条: 深色底, 关闭键放左上, 整体下移不贴状态栏 */
    /* 2.7.11: 58 → 78。进栈后页面坐标原点就在系统导航栏下方, 58 只留了一点点,
       第一行内容(字体页是"批量输入", 横条页是胶囊预览)仍贴着导航栏底边。 */
    CGFloat topPad = 78, barH = 52;
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, topPad, W, barH)];
    bar.backgroundColor = DI_PAGE_BG; /* 与页面底色全局统一, 不再分块 */
    /* 2.7.9: push 进导航栈时用系统的返回+标题, 自绘整条隐藏(否则上下叠字) */
    diStyleOwnBar(self, bar, &topPad);
    [self.view addSubview:bar];

    _doneBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _doneBtn.frame = CGRectMake(8, 4, 76, barH - 8);
    [_doneBtn setTitle:@"‹ 返回" forState:UIControlStateNormal];
    _doneBtn.titleLabel.font = [UIFont systemFontOfSize:17];
    _doneBtn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [_doneBtn addTarget:self action:@selector(diClose) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:_doneBtn];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(W / 2 - 70, 4, 140, barH - 8)];
    title.text = @"字体颜色";
    title.textAlignment = NSTextAlignmentCenter;
    title.font = [UIFont boldSystemFontOfSize:17];
    [bar addSubview:title];

    /* 第二行: 批量输入(左) + −(右倒数) + +(最右), 按钮各自独立、互不叠压、触控区 44 */
    CGFloat y = topPad + barH + 14;
    _batchBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _batchBtn.frame = CGRectMake(16, y, 100, 44);
    [_batchBtn setTitle:@"批量输入" forState:UIControlStateNormal];
    _batchBtn.titleLabel.font = [UIFont systemFontOfSize:16];
    _batchBtn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [_batchBtn addTarget:self action:@selector(batchInput) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_batchBtn];

    _delBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _delBtn.frame = CGRectMake(W - 104, y, 44, 44);
    [_delBtn setTitle:@"−" forState:UIControlStateNormal];
    _delBtn.titleLabel.font = [UIFont boldSystemFontOfSize:28];
    [_delBtn addTarget:self action:@selector(delColor) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_delBtn];

    _addBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _addBtn.frame = CGRectMake(W - 56, y, 44, 44);
    [_addBtn setTitle:@"+" forState:UIControlStateNormal];
    _addBtn.titleLabel.font = [UIFont boldSystemFontOfSize:28];
    [_addBtn addTarget:self action:@selector(addColor) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_addBtn];

    /* 色块横排: 每个色块 68 + 4 号字嵌在色块内(色块本身是 button, 点它进调色页) */
    CGFloat sw = 68, sy = y + 56;
    _scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, sy, W, sw + 10)];
    _scroll.showsHorizontalScrollIndicator = NO;
    _scroll.alwaysBounceHorizontal = YES;
    [self.view addSubview:_scroll];
    _swatches = [NSMutableArray array];

    /* 2.2.23: 恢复预览块(用户要的) —— 立在色块下面, 实时显示渐变文字效果 */
    CGFloat py = sy + sw + 20;
    _previewCard = [[UIView alloc] initWithFrame:CGRectMake(16, py, W - 32, 96)];
    _previewCard.backgroundColor = DI_CARD_BG;
    _previewCard.layer.cornerRadius = 18;
    _previewCard.layer.masksToBounds = YES;
    [self.view addSubview:_previewCard];

    UILabel *cap = [[UILabel alloc] initWithFrame:CGRectMake(14, 8, 160, 16)];
    cap.text = @"效果预览";
    cap.font = [UIFont systemFontOfSize:11];
    cap.textColor = [UIColor secondaryLabelColor];
    [_previewCard addSubview:cap];

    _previewLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 28, W - 32 - 28, 56)];
    _previewLabel.text = @"漂流岛 · 字体颜色示例";
    _previewLabel.font = [UIFont boldSystemFontOfSize:22];
    _previewLabel.numberOfLines = 1;
    _previewLabel.adjustsFontSizeToFitWidth = YES;
    _previewLabel.minimumScaleFactor = 0.6;
    [_previewCard addSubview:_previewLabel];

    CGFloat hy = py + 96 + 16;
    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(16, hy, W - 32, 46)];
    hint.text = @"点色块可精细调色; 关闭「流光」= 取第 1 个颜色固定显示, 打开 = 颜色沿文字从左到右流动。";
    hint.font = [UIFont systemFontOfSize:12];
    hint.textColor = [UIColor secondaryLabelColor];
    hint.numberOfLines = 0;
    [self.view addSubview:hint];

    [self refresh];

    /* 2.2.24: 订阅颜色变更 —— 调色页确定 / 批量输入都会发这条, 面板据此立刻重画色块。
       刷新走 dispatch_after 节流, 不会像 2.2.21 那样把自己刷爆。 */
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge const void *)self,
        diPanelReRefresh, CFSTR("com.abgg332.driftisland.colorchanged"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    diStep(@"面板: viewDidLoad 完成");
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    /* 从调色页返回时, 面板一定重新 appear → 在这里补一次刷新, 保证色块是最新色 */
    [self refresh];
}

/* 颜色变更 → 节流刷新(0.15s 内多次只刷一次), 避免自激 */
static void diPanelReRefresh(CFNotificationCenterRef c, void *obs, CFStringRef name,
                             const void *obj, CFDictionaryRef info) {
    DIGradientPanel *p = (__bridge DIGradientPanel *)obs;
    if (!p) return;
    static CFAbsoluteTime last;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - last < 0.15) return;
    last = now;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @try { [p refresh]; }   /* 2.7.36: 同 diPrefsReloadCB 的防御 */
        @catch (NSException *e) { diStep(@"面板刷新异常 %@ - %@", e.name, e.reason ?: @"(未知)"); }
    });
}

- (void)diClose {
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge const void *)self);
    diColorChangedNotify();      /* 关面板时让岛立即吃到最新颜色 */
    diStep(@"面板: 点了 ‹ 返回, 关闭");
    UIWindow *w = gPanelWin;
    gPanelWin = nil;
    [w setHidden:YES];
    w.hidden = YES;
    w.rootViewController = nil;
}

- (void)refresh {
    NSArray *cs = diReadColors();
    CGFloat sw = 68, gap = 12, x = 16;
    while (_swatches.count < cs.count) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.layer.cornerRadius = 16;
        b.layer.borderWidth = 1;
        b.layer.borderColor = [UIColor separatorColor].CGColor;
        [b addTarget:self action:@selector(tapSwatch:) forControlEvents:UIControlEventTouchUpInside];
        UILabel *n = [[UILabel alloc] initWithFrame:CGRectMake(0, sw - 20, sw, 16)];
        n.font = [UIFont systemFontOfSize:11];
        n.textColor = [UIColor whiteColor];
        n.textAlignment = NSTextAlignmentCenter;
        n.userInteractionEnabled = NO;              /* 别让 label 吃掉点击 */
        [b addSubview:n];
        [_scroll addSubview:b];
        [_swatches addObject:b];
    }
    for (NSInteger i = 0; i < (NSInteger)_swatches.count; i++) {
        UIButton *b = _swatches[i];
        b.hidden = (i >= (NSInteger)cs.count);
        if (b.hidden) continue;
        b.frame = CGRectMake(x + i * (sw + gap), 0, sw, sw);
        b.backgroundColor = diColorFromHexStr(cs[i], [UIColor whiteColor]);
        b.tag = 100 + i;
        UILabel *n = b.subviews.firstObject;
        n.text = [NSString stringWithFormat:@"%ld", (long)(i + 1)];
    }
    _scroll.contentSize = CGSizeMake(x + cs.count * (sw + gap) + 16, sw);
    /* 按钮可点状态跟着数量走, 一眼能看出边界 */
    _addBtn.enabled = (cs.count < 8);
    _delBtn.enabled = (cs.count > 1);
    _addBtn.alpha = _addBtn.enabled ? 1.0 : 0.3;
    _delBtn.alpha = _delBtn.enabled ? 1.0 : 0.3;
    [self diRefreshPreviewWithColors:cs];
    diStep(@"面板: 色块已刷新 (%lu 个)", (unsigned long)cs.count);
}

/* 预览: 单色 = 纯色文字; 多色 = 横向渐变(与岛上流光同一份色表) */
- (void)diRefreshPreviewWithColors:(NSArray<NSString *> *)cs {
    if (!_previewLabel) return;
    NSMutableArray *cols = [NSMutableArray array];
    for (NSString *h in cs) [cols addObject:(id)diColorFromHexStr(h, [UIColor whiteColor]).CGColor];
    if (cols.count == 1) {
        _previewLabel.textColor = diColorFromHexStr(cs.firstObject, [UIColor whiteColor]);
        [_previewGrad removeFromSuperlayer];
        _previewGrad = nil;
        return;
    }
    CGSize sz = _previewLabel.bounds.size;
    if (sz.width < 10) sz = CGSizeMake(300, 30);
    if (!_previewGrad) {
        _previewGrad = [CAGradientLayer layer];
        _previewGrad.startPoint = CGPointMake(0, 0.5);
        _previewGrad.endPoint = CGPointMake(1, 0.5);
        [_previewLabel.layer insertSublayer:_previewGrad atIndex:0];
    }
    _previewGrad.frame = CGRectMake(0, 0, sz.width, sz.height);
    _previewGrad.colors = cols;
    _previewGrad.locations = nil;
    if (_previewLabel.textColor != [UIColor clearColor]) _previewLabel.textColor = [UIColor clearColor];
}

/* 兼容旧调用名 */
- (void)rebuild { [self refresh]; }

- (void)tapSwatch:(UIButton *)b {
    /* 2.7.15: 这里原来完全没有 @try —— 248 日志里点色块闪退却一条记录都没有,
       就是因为在 alloc/initWithIndex: 里抛了异常(或 present 失败)直接崩掉。
       现在每一步单独兜底, 任何失败都只弹提示, 绝不闪退。 */
    NSInteger idx = b.tag - 100;
    diStep(@"面板: 点了色块 %ld", (long)(idx + 1));
    @try {
        Class ec = NSClassFromString(@"DIColorEditor");
        if (!ec) { [self toast:@"调色页不可用"]; return; }
        if (![ec instancesRespondToSelector:@selector(initWithIndex:)]) {
            diStep(@"面板: DIColorEditor 没有 initWithIndex:, 改用 init");
            UIViewController *vc = [[ec alloc] init];
            if (!vc) { [self toast:@"调色页创建失败"]; return; }
            [self presentViewController:vc animated:YES completion:nil];
            return;
        }
        UIViewController *vc = nil;
        @try {
            vc = ((UIViewController *(*)(id, SEL, NSInteger))objc_msgSend)(
                ((id (*)(id, SEL))objc_msgSend)(ec, @selector(alloc)), @selector(initWithIndex:), idx);
        } @catch (NSException *e) {
            diStep(@"面板: 调色页 init 异常: %@ — %@", e.name, e.reason);
            vc = nil;
        }
        if (!vc) { [self toast:@"调色页创建失败"]; return; }
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
        nav.modalPresentationStyle = UIModalPresentationPageSheet;
        @try { [self presentViewController:nav animated:YES completion:nil]; }
        @catch (NSException *e) { diStep(@"面板: present 调色页异常: %@ — %@", e.name, e.reason); }
    } @catch (NSException *e) {
        diStep(@"面板: 点色块异常: %@ — %@\n%@", e.name, e.reason, e.callStackSymbols);
    }
}

- (void)addColor {
    diStep(@"面板: 点了 + 增加颜色");
    NSMutableArray *cs = [diReadColors() mutableCopy];
    if (cs.count >= 8) { [self toast:@"最多 8 个颜色"]; return; }
    [cs addObject:cs.lastObject ?: @"FFFFFF"];   /* 复制最后一个, 方便微调 */
    diWriteColors(cs);
    diColorChangedNotify();
    [self refresh];
    diStep(@"面板: 增加后共 %lu 个", (unsigned long)cs.count);
}

- (void)delColor {
    diStep(@"面板: 点了 − 删除颜色");
    NSMutableArray *cs = [diReadColors() mutableCopy];
    if (cs.count <= 1) { [self toast:@"至少保留 1 个颜色"]; return; }
    [cs removeLastObject];
    diWriteColors(cs);
    diColorChangedNotify();
    [self refresh];
    diStep(@"面板: 删除后共 %lu 个", (unsigned long)cs.count);
}

- (void)batchInput {
    diStep(@"面板: 点了 批量输入");
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"批量输入"
        message:@"每行一个 HEX, 或用逗号分隔\n例: FFEFEA,FF9EA8,C9E8F7"
        preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = [diReadColors() componentsJoinedByString:@","];
        tf.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *raw = a.textFields.firstObject.text ?: @"";
        raw = [raw stringByReplacingOccurrencesOfString:@"\n" withString:@","];
        NSMutableArray *out = [NSMutableArray array];
        for (NSString *p in [raw componentsSeparatedByString:@","]) {
            NSString *h = [[p stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
                           stringByReplacingOccurrencesOfString:@"#" withString:@""];
            if (h.length >= 6) [out addObject:h.uppercaseString];
        }
        if (!out.count) { [self toast:@"没有识别到有效颜色"]; return; }
        diStep(@"面板: 批量输入写入 %lu 个颜色", (unsigned long)out.count);
        diWriteColors(out);
        diColorChangedNotify();
        [self refresh];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)toast:(NSString *)msg {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:msg
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
@end

/* ===== 2.2.67: 流光风格选择面板 =====

   6 张卡片, 每张画一个胶囊 + 该风格的真实配色 + 跑动光点标记,
   点一下立刻写入 smallEdgeStyle 并 post 通知让 SpringBoard 重读。
   卡片本身用 CAGradientLayer 沿胶囊描边渲染, 所见即所得。 */

@interface DIStylePanel : UIViewController
@end

static UIWindow *gStyleWin = nil;

/* 与 Tweak 中 diStyleColors 保持同一份配色表 */
static NSArray *diStyleDefs(void) {
    return @[
        @{@"name": @"霓虹跑马灯", @"c": @[@"FFC71A", @"FF299E", @"33F25A", @"1A9EFF", @"A833FF", @"1AF2F2"]},
        @{@"name": @"幻彩流沙",   @"c": @[@"FF8CC7", @"D98CFF", @"8CBFFF", @"A6FFE6"]},
        @{@"name": @"电光青蓝",   @"c": @[@"1AF2FF", @"268CFF", @"8CF2FF"]},
        @{@"name": @"烈焰红橙",   @"c": @[@"FF331A", @"FF731A", @"FFCC33"]},
        @{@"name": @"极光绿紫",   @"c": @[@"33FF8C", @"7333FF", @"33D9FF"]},
        @{@"name": @"白金星轨",   @"c": @[@"FFFFFF", @"D9E6FF", @"FFF2D9"]},
    ];
}

static UIColor *diHexColor(NSString *hex) {
    unsigned int v = 0;
    NSScanner *sc = [NSScanner scannerWithString:hex];
    [sc scanHexInt:&v];
    return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0
                           green:((v >> 8) & 0xFF) / 255.0
                            blue:(v & 0xFF) / 255.0 alpha:1.0];
}

@implementation DIStylePanel {
    int _cur;
    NSMutableArray *_cards;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = DI_PAGE_BG;
    _cards = [NSMutableArray array];

    id saved = [[NSUserDefaults standardUserDefaults] objectForKey:@"smallEdgeStyle"];
    _cur = saved ? [saved intValue] : 0;

    CGFloat W = self.view.bounds.size.width;
    if (W < 100) W = UIScreen.mainScreen.bounds.size.width;
    /* 2.7.11: 58 → 78。进栈后页面坐标原点就在系统导航栏下方, 58 只留了一点点,
       第一行内容(字体页是"批量输入", 横条页是胶囊预览)仍贴着导航栏底边。 */
    CGFloat topPad = 78, barH = 52;

    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, topPad, W, barH)];
    bar.backgroundColor = DI_PAGE_BG;
    diStyleOwnBar(self, bar, &topPad);   /* 2.7.9: 在导航栈里就隐藏自绘栏, 只留系统导航 */
    [self.view addSubview:bar];

    UIButton *back = [UIButton buttonWithType:UIButtonTypeSystem];
    back.frame = CGRectMake(8, 4, 76, barH - 8);
    [back setTitle:@"‹ 返回" forState:UIControlStateNormal];
    back.titleLabel.font = [UIFont systemFontOfSize:17];
    back.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [back addTarget:self action:@selector(diClose) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:back];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(W / 2 - 80, 4, 160, barH - 8)];
    title.text = @"流光风格";
    title.textColor = UIColor.whiteColor;
    title.font = [UIFont boldSystemFontOfSize:17];
    title.textAlignment = NSTextAlignmentCenter;
    [bar addSubview:title];

    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(20, topPad + barH + 4, W - 40, 20)];
    hint.text = @"点一下即应用 · 只在播放歌曲的灵动岛上显示";
    hint.textColor = [UIColor colorWithWhite:1.0 alpha:0.55];
    hint.font = [UIFont systemFontOfSize:12];
    [self.view addSubview:hint];

    NSArray *defs = diStyleDefs();
    CGFloat y0 = topPad + barH + 34;
    CGFloat gap = 12, padX = 18;
    CGFloat cw = (W - padX * 2 - gap) / 2.0;
    CGFloat ch = 86;
    for (int i = 0; i < (int)defs.count; i++) {
        int col = i % 2, row = i / 2;
        CGFloat x = padX + col * (cw + gap);
        CGFloat y = y0 + row * (ch + gap);
        UIControl *card = [[UIControl alloc] initWithFrame:CGRectMake(x, y, cw, ch)];
        card.tag = 100 + i;
        card.layer.cornerRadius = 16;
        card.layer.masksToBounds = YES;
        card.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
        card.layer.borderWidth = 1.0;
        card.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.10].CGColor;
        [card addTarget:self action:@selector(diPick:) forControlEvents:UIControlEventTouchUpInside];

        /* 胶囊预览: 用渐变层铺满一条胶囊, 再叠一圈描边模拟灯管 */
        NSArray *hexs = defs[i][@"c"];
        CGFloat pw = cw - 36, ph = 26;
        UIView *pill = [[UIView alloc] initWithFrame:CGRectMake(18, 16, pw, ph)];
        pill.userInteractionEnabled = NO;
        pill.backgroundColor = UIColor.clearColor;
        pill.layer.cornerRadius = ph / 2.0;
        pill.layer.borderWidth = 2.5;
        pill.layer.borderColor = diHexColor(hexs.firstObject).CGColor;
        pill.layer.shadowColor = diHexColor(hexs.firstObject).CGColor;
        pill.layer.shadowOpacity = 0.9;
        pill.layer.shadowRadius = 4;
        pill.layer.shadowOffset = CGSizeZero;

        CAGradientLayer *gl = [CAGradientLayer layer];
        gl.frame = pill.bounds;
        gl.startPoint = CGPointMake(0, 0.5);
        gl.endPoint = CGPointMake(1, 0.5);
        NSMutableArray *cg = [NSMutableArray array];
        for (NSString *hx in hexs) [cg addObject:(__bridge id)diHexColor(hx).CGColor];
        gl.colors = cg;
        gl.cornerRadius = ph / 2.0;
        gl.opacity = 0.85;
        [pill.layer addSublayer:gl];
        [card addSubview:pill];

        UILabel *nm = [[UILabel alloc] initWithFrame:CGRectMake(14, ch - 34, cw - 28, 20)];
        nm.text = defs[i][@"name"];
        nm.textColor = UIColor.whiteColor;
        nm.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        [card addSubview:nm];

        [self.view addSubview:card];
        [_cards addObject:card];
        [self diMarkSelected];
    }
}

/* 选中态: 白边加粗 + 右侧小勾 */
- (void)diMarkSelected {
    for (UIControl *c in _cards) {
        int i = (int)c.tag - 100;
        BOOL on = (i == _cur);
        c.layer.borderWidth = on ? 2.0 : 1.0;
        c.layer.borderColor = on ? [UIColor colorWithWhite:1.0 alpha:0.85].CGColor
                                 : [UIColor colorWithWhite:1.0 alpha:0.10].CGColor;
        c.backgroundColor = on ? [UIColor colorWithWhite:1.0 alpha:0.13]
                               : [UIColor colorWithWhite:1.0 alpha:0.06];
        UILabel *ck = (UILabel *)[c viewWithTag:900];
        if (on && !ck) {
            ck = [[UILabel alloc] initWithFrame:CGRectMake(c.bounds.size.width - 30, 8, 22, 20)];
            ck.tag = 900;
            ck.text = @"✓";
            ck.font = [UIFont boldSystemFontOfSize:15];
            ck.textColor = UIColor.whiteColor;
            ck.textAlignment = NSTextAlignmentRight;
            [c addSubview:ck];
        } else if (!on && ck) {
            [ck removeFromSuperview];
        }
    }
}

- (void)diPick:(UIControl *)sender {
    int i = (int)sender.tag - 100;
    _cur = i;
    [[NSUserDefaults standardUserDefaults] setObject:@(i) forKey:@"smallEdgeStyle"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR("com.abgg332.driftisland.reload"), NULL, NULL, true);
    [self diMarkSelected];
    NSArray *defs = diStyleDefs();
    UILabel *t = (UILabel *)[self.view viewWithTag:7777];
    if (!t) {
        t = [[UILabel alloc] initWithFrame:CGRectMake(20, self.view.bounds.size.height - 80,
                                                      self.view.bounds.size.width - 40, 24)];
        t.tag = 7777;
        t.textAlignment = NSTextAlignmentCenter;
        t.textColor = UIColor.whiteColor;
        t.font = [UIFont systemFontOfSize:14];
        [self.view addSubview:t];
    }
    t.text = [NSString stringWithFormat:@"已应用：%@", defs[i][@"name"]];
}

- (void)diClose {
    [self dismissViewControllerAnimated:YES completion:nil];
    gStyleWin.hidden = YES;
    gStyleWin = nil;
}
@end

/* ===== 2.7.8: 把面板做成"真正的系统二级页" =====
   2.7.7 的做法是新建一个窗口 + nav, 里面放"空壳根页 + 面板页"。
   结果按返回后 pop 到底 = 那个空壳页(只有一行标题), 而且这个窗口盖在最上面,
   看起来就是"返回到一个白板然后卡住"(用户截图)。
   2.7.8 改法: **不新建窗口**, 直接借用设置页自己的 UINavigationController:
       · 找到当前最上层的 PSListController 的 navigationController
       · 把面板页 push 进去
   这样面板页就是设置页里真正的二级页: 顶部系统返回按钮显示"‹ 上一级标题",
   左滑返回同样是系统原生行为, 返回后回到的也是真实存在的设置页, 不会再卡死。
   面板页本来就是自绘 UIView, 放进导航栈完全没问题; 它的"关闭/返回"逻辑照旧。 */
static UINavigationController *diFindPrefsNav(void) {
    NSMutableArray<UINavigationController *> *navs = [NSMutableArray array];
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) {
            UIViewController *r = w.rootViewController;
            /* 只从"设置页所在的那套窗口"里找: 跳过我们自己开的 Alert 级窗口 */
            if (w.windowLevel >= UIWindowLevelAlert) continue;
            NSMutableArray<UIViewController *> *q = [NSMutableArray array];
            if (r) [q addObject:r];
            NSInteger guard = 0;
            while (q.count && guard++ < 200) {
                UIViewController *vc = q.firstObject;
                [q removeObjectAtIndex:0];
                if ([vc isKindOfClass:[UINavigationController class]]) {
                    UINavigationController *n = (UINavigationController *)vc;
                    for (UIViewController *c in n.viewControllers)
                        if ([c isKindOfClass:NSClassFromString(@"PSListController")]) { [navs addObject:n]; break; }
                }
                for (UIViewController *c in vc.childViewControllers) [q addObject:c];
                if (vc.presentedViewController) [q addObject:vc.presentedViewController];
            }
        }
    }
    return navs.firstObject;
}

/* 通用: 把面板 push 成设置页的二级页; 失败则退回"独立窗口 + 自带返回按钮" */
static void diPushPanel(UIViewController *panel, NSString *title, UIWindow **legacyWin) {
    if (!panel) return;
    if (title.length) panel.title = title;
    UINavigationController *nav = diFindPrefsNav();
    if (nav && nav.topViewController && nav.topViewController != panel) {
        nav.navigationBar.hidden = NO;
        /* 2.7.10: 系统导航栏标题选"内联"模式。
           默认的大标题模式会把 contentView 往下推一截, 结果 push 上来的页面里
           最上面那行内容(横条页是胶囊预览, 字体页是"批量输入"那排按钮)被导航栏压住一半。
           内联模式高度固定 44, 页面从导航栏正下方开始, 不再互相遮挡。 */
        panel.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
        [nav pushViewController:panel animated:YES];
        diStep(@"面板: 已 push 为设置页二级页 (%@)", title ?: @"");
        return;
    }
    /* 退路: 设置页导航栈拿不到 → 老办法, 独立窗口(此时只能靠面板内自制返回) */
    UIWindowScene *scene = nil;
    for (UIScene *s2 in UIApplication.sharedApplication.connectedScenes)
        if ([s2 isKindOfClass:[UIWindowScene class]]) { scene = (UIWindowScene *)s2; break; }
    if (!scene) return;
    UIWindow *w = [[UIWindow alloc] initWithWindowScene:scene];
    w.frame = scene.coordinateSpace.bounds;
    w.windowLevel = UIWindowLevelAlert + 1;
    w.rootViewController = panel;
    w.backgroundColor = DI_PAGE_BG;
    w.hidden = NO;
    if (legacyWin) *legacyWin = w;
    diStep(@"面板: 退路(独立窗口), 未接入设置页导航栈");
}

static void diOpenStylePanelWindow(void) {
    if (gStyleWin && !gStyleWin.hidden) return;
    DIStylePanel *vc = [[DIStylePanel alloc] initWithNibName:nil bundle:nil];
    UIWindow *w = nil;
    diPushPanel(vc, @"流光风格", &w);
    gStyleWin = w;
}

/* 打开面板: 独立窗口, 与设置页视图树无关 */
static void diOpenGradientPanelWindow(void) {
    if (gPanelWin && !gPanelWin.hidden) return;
    DIGradientPanel *vc = [[DIGradientPanel alloc] initWithNibName:nil bundle:nil];
    /* 2.7.8: 直接 push 进设置页的导航栈 → 系统返回按钮 + 系统左滑返回, 返回即回到设置页 */
    UIWindow *w = nil;
    diPushPanel(vc, @"字体颜色", &w);
    gPanelWin = w;
}

/* ===== 2.5.10: 横条颜色独立面板 =====
   PSListController 内的 ActionSheet 点击无效、分段控件不渲染(实测),
   唯一可靠的是"字体颜色"那种独立窗口 —— 这里照搬该做法。 */
static UIWindow *gBarWin = nil;
static void diOpenHomeBarPanelWindow(void);

@interface DIHomeBarPanel : UIViewController
@end

@implementation DIHomeBarPanel
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = DI_PAGE_BG;
    CGFloat W = UIScreen.mainScreen.bounds.size.width;

    /* 2.7.9: 这个面板是独立窗口(没有系统导航栏), 自绘的 26pt 大标题就留着;
       但它的 y 是 60 —— 若哪天被塞进导航栈会和系统标题叠字, 这里同样按情况处理。 */
    BOOL inNav = (self.navigationController != nil);
    CGFloat topY = inNav ? 28 : 60;   /* 2.7.11: 进栈后下移, 与其它两个面板对齐 */

    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(20, topY, W - 40, 34)];
    t.text = @"横条颜色";
    t.font = [UIFont boldSystemFontOfSize:inNav ? 17 : 26];
    t.hidden = inNav;   /* 有系统导航栏时, 标题由导航栏负责 */
    [self.view addSubview:t];

    /* 2.7.10: 整页各块统一从 topY 往下排 —— 之前在导航栈里还留着 60/110/162 这套"独立窗口"坐标,
       结果分段控件被导航栏压住一半。现在进栈时全部贴到导航栏正下方。 */
    CGFloat yTop = inNav ? (topY + 42) : 110;

    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"单色", @"多色渐变", @"流光"]];
    seg.frame = CGRectMake(20, yTop, W - 40, 40);
    NSString *m = (__bridge_transfer NSString *)CFPreferencesCopyAppValue(CFSTR("homeBarMode"), (__bridge CFStringRef)kDomain);
    seg.selectedSegmentIndex = [m isEqualToString:@"gradient"] ? 1 : ([m isEqualToString:@"flow"] ? 2 : 0);
    [seg addTarget:self action:@selector(diSegChanged:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:seg];

    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(20, yTop + 52, W - 40, 40)];
    hint.text = @"多个颜色用英文逗号分隔(最多 8 色), 例: FF3B30,FF9500,FFCC00";
    hint.numberOfLines = 2;
    hint.font = [UIFont systemFontOfSize:13];
    hint.textColor = UIColor.secondaryLabelColor;
    [self.view addSubview:hint];

    NSString *cur = (__bridge_transfer NSString *)CFPreferencesCopyAppValue(CFSTR("homeBarHexes"), (__bridge CFStringRef)kDomain);
    UITextField *tf = [[UITextField alloc] initWithFrame:CGRectMake(20, yTop + 102, W - 40, 44)];
    tf.borderStyle = UITextBorderStyleRoundedRect;
    tf.text = cur.length ? cur : @"FFFFFF";
    tf.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    tf.autocorrectionType = UITextAutocorrectionTypeNo;
    tf.tag = 1001;
    tf.font = [UIFont monospacedSystemFontOfSize:15 weight:UIFontWeightRegular];
    [self.view addSubview:tf];

    UIView *pv = [[UIView alloc] initWithFrame:CGRectMake(20, yTop + 158, W - 40, 34)];
    pv.layer.cornerRadius = 17; pv.layer.masksToBounds = YES;
    pv.tag = 1002;
    pv.backgroundColor = UIColor.systemGray5Color;
    [self.view addSubview:pv];

    NSArray *presets = @[@"FFFFFF", @"000000", @"FF3B30", @"FF9500", @"FFCC00", @"34C759",
                         @"32ADE6", @"007AFF", @"AF52DE", @"FF2D55"];
    CGFloat bw = (W - 40 - 9 * 8) / 10.0, x = 20;
    CGFloat ySw = yTop + 158 + 34 + 16;   /* 2.7.10: 跟着 yTop 走, 不再写死 316 */
    for (NSString *hx in presets) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(x, ySw, bw, bw);
        b.backgroundColor = diColorFromHexStr(hx, UIColor.whiteColor);
        b.layer.cornerRadius = bw / 2;
        b.layer.borderWidth = 1;
        b.layer.borderColor = [UIColor separatorColor].CGColor;
        b.accessibilityIdentifier = hx;
        [b addTarget:self action:@selector(diPickPreset:) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:b];
        x += bw + 8;
    }

    UIButton *ok = [UIButton buttonWithType:UIButtonTypeSystem];
    ok.frame = CGRectMake(20, ySw + bw + 24, W - 40, 48);
    [ok setTitle:@"保存并应用" forState:UIControlStateNormal];
    ok.titleLabel.font = [UIFont boldSystemFontOfSize:17];
    ok.backgroundColor = UIColor.systemBlueColor;
    ok.layer.cornerRadius = 12; ok.layer.masksToBounds = YES;
    [ok setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [ok addTarget:self action:@selector(diSave) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:ok];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(diDismissKb)];
    tap.cancelsTouchesInView = NO;
    [self.view addGestureRecognizer:tap];
    [self diRefreshPreview];
}
- (void)diDismissKb { [self.view endEditing:YES]; }

- (void)diSegChanged:(UISegmentedControl *)sg {
    NSArray *vals = @[@"single", @"gradient", @"flow"];
    CFPreferencesSetAppValue(CFSTR("homeBarMode"), (__bridge CFPropertyListRef)vals[sg.selectedSegmentIndex],
                             (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    postReload();
    diStep(@"横条颜色: 模式 → %@", vals[sg.selectedSegmentIndex]);
}

- (void)diPickPreset:(UIButton *)b {
    UITextField *tf = (UITextField *)[self.view viewWithTag:1001];
    tf.text = b.accessibilityIdentifier;
    [self diRefreshPreview];
}

- (void)diRefreshPreview {
    UITextField *tf = (UITextField *)[self.view viewWithTag:1001];
    UIView *pv = (UIView *)[self.view viewWithTag:1002];
    NSArray *cols = [tf.text componentsSeparatedByString:@","];
    CAGradientLayer *old = nil;
    for (CALayer *l in pv.layer.sublayers) if ([l isKindOfClass:[CAGradientLayer class]]) old = (CAGradientLayer *)l;
    if (cols.count <= 1) {
        if (old) [old removeFromSuperlayer];
        pv.backgroundColor = diColorFromHexStr(
            [cols.firstObject stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]],
            UIColor.systemGray5Color);
    } else {
        pv.backgroundColor = [UIColor clearColor];
        CAGradientLayer *g = old ?: [CAGradientLayer layer];
        if (!old) { g.startPoint = CGPointMake(0, 0.5); g.endPoint = CGPointMake(1, 0.5); [pv.layer addSublayer:g]; }
        g.frame = pv.bounds;
        NSMutableArray *cs = [NSMutableArray array];
        for (NSString *h in cols) [cs addObject:(id)diColorFromHexStr(
            [h stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]], UIColor.grayColor).CGColor];
        g.colors = cs;
    }
}

- (void)diSave {
    UITextField *tf = (UITextField *)[self.view viewWithTag:1001];
    NSMutableArray *ok = [NSMutableArray array];
    NSCharacterSet *hexSet = [NSCharacterSet characterSetWithCharactersInString:@"0123456789ABCDEFabcdef"];
    for (NSString *h in [tf.text componentsSeparatedByString:@","]) {
        NSString *sg = [[h stringByReplacingOccurrencesOfString:@"#" withString:@""]
            stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]].uppercaseString;
        if (sg.length == 6 && [sg rangeOfCharacterFromSet:hexSet.invertedSet].location == NSNotFound)
            [ok addObject:sg];
        if (ok.count >= 8) break;
    }
    if (!ok.count) { diStep(@"横条颜色: 格式不对"); return; }
    NSString *joined = [ok componentsJoinedByString:@","];
    CFPreferencesSetAppValue(CFSTR("homeBarHexes"), (__bridge CFPropertyListRef)joined, (__bridge CFStringRef)kDomain);
    CFPreferencesSetAppValue(CFSTR("homeBarHex"), (__bridge CFPropertyListRef)ok.firstObject, (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    postReload();
    diStep(@"横条颜色: 已保存 %@", joined);
    [self diClose];
}

- (void)diClose { gBarWin.hidden = YES; gBarWin = nil; }
@end

static void diOpenHomeBarPanelWindow(void) {
    if (gBarWin && !gBarWin.hidden) return;
    UIWindowScene *scene = nil;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes)
        if ([sc isKindOfClass:[UIWindowScene class]]) { scene = (UIWindowScene *)sc; break; }
    if (!scene) { diStep(@"横条颜色: 找不到场景"); return; }
    UIWindow *w = [[UIWindow alloc] initWithWindowScene:scene];
    w.frame = scene.coordinateSpace.bounds;
    w.windowLevel = UIWindowLevelAlert + 1;
    w.rootViewController = [[DIHomeBarPanel alloc] initWithNibName:nil bundle:nil];
    w.backgroundColor = DI_PAGE_BG;
    w.hidden = NO;
    gBarWin = w;
    diStep(@"横条颜色: 面板已打开");
}

/* ===== 2.5.12: 横条配色预设面板(独立窗口, 照搬"字体颜色"可靠做法) =====
   卡片即所选: 每张卡片画一个胶囊 + 该配色的真实渐变, 点一下立刻写入 homeBarHexes。 */
static NSArray *diHomeBarPresets(void) {
    return @[
        @{@"name": @"系统默认",   @"c": @[@"FFFFFF"]},
        @{@"name": @"霓虹跑马灯", @"c": @[@"FFC71A", @"FF299E", @"33F25A", @"1A9EFF", @"A833FF", @"1AF2F2"]},
        @{@"name": @"幻彩流沙",   @"c": @[@"FF8CC7", @"D98CFF", @"8CBFFF", @"A6FFE6"]},
        @{@"name": @"电光青蓝",   @"c": @[@"1AF2FF", @"268CFF", @"8CF2FF"]},
        @{@"name": @"烈焰红橙",   @"c": @[@"FF331A", @"FF731A", @"FFCC33"]},
        @{@"name": @"极光绿紫",   @"c": @[@"33FF8C", @"7333FF", @"33D9FF"]},
        @{@"name": @"白金星轨",   @"c": @[@"FFFFFF", @"D9E6FF", @"FFF2D9"]},
        @{@"name": @"纯黑",       @"c": @[@"000000"]},
        @{@"name": @"樱花粉",     @"c": @[@"FFB6C1", @"FF8FAB", @"FFD9E3"]},
        @{@"name": @"落日金",     @"c": @[@"FF9500", @"FFCC00", @"FF6A00"]},
        /* 2.6.1: 新增 6 组配色 */
        @{@"name": @"星云紫粉",   @"c": @[@"C86CFF", @"FF6CD9", @"8C5CFF", @"FF9CE8"]},
        @{@"name": @"冰蓝极光",   @"c": @[@"6CFFE0", @"4CA8FF", @"A8F2FF", @"5C7CFF"]},
        @{@"name": @"熔岩流火",   @"c": @[@"FF4C1A", @"FF9A00", @"FFE04C", @"FF1A5C"]},
        @{@"name": @"翡翠鎏金",   @"c": @[@"1AFF8C", @"B8FF4C", @"FFD94C", @"0CE8B8"]},
        @{@"name": @"蜜桃奶昔",   @"c": @[@"FFB89C", @"FFD9B8", @"FF9CB8", @"FFE8CC"]},
        @{@"name": @"深海蓝银",   @"c": @[@"0C6CE8", @"4CD9FF", @"D9E8FF", @"334CFF"]},
    ];
}

/* 3.2.86: 极光天空配色 —— 仅彩色岛颜色面板追加, 不影响发光/边框取色盘。
   极光典型色: 翠绿/青蓝/紫罗兰/品红, 三色柔和过渡。 */
static NSArray *diAuroraPresets(void) {
    return @[
        @{@"name": @"极光翠绿",   @"c": @[@"4AFFB0", @"2EE6C8", @"1AA8FF"]},
        @{@"name": @"极光紫夜",   @"c": @[@"B06CFF", @"7B5CFF", @"4A8CFF"]},
        @{@"name": @"极光粉绿",   @"c": @[@"FF7BD5", @"9B6CFF", @"4AFFD0"]},
        @{@"name": @"极光青穹",   @"c": @[@"3CFFD8", @"3CA8FF", @"7B5CFF"]},
        @{@"name": @"极光经典",   @"c": @[@"00FFA3", @"3FD9FF", @"A46CFF"]},
        @{@"name": @"极光暮光",   @"c": @[@"FF6FB5", @"8A6CFF", @"3CFFE0"]},
    ];
}

/* ===== 2.8.37: 通用配色面板(发光颜色/边框颜色共用) =====
   306 实证: 2.8.36 版"点预设只改输入框文字、不即时应用、无预览",
   用户感知就是"切换无效"; 自定义框在顶部也被忽略。本版重做交互:
     ① 顶部大预览条 —— 当前色的真实渐变/纯色, 点预设/输文字都即时刷新;
     ② 预设网格(16 组) —— 点卡片**即时保存并应用**, 不用再按保存;
     ③ 自定义区放**最后面** —— 输入框监听 EditingChanged,
        "输入几个色值显示几个"(1 个纯色, 2+ 个渐变, 最多 6 个, 最少 1 个),
        按「应用自定义」才写键。
   prefKey 决定写哪个键: lkGlowHex / lkFrameHex。 */
@interface DIColorPick : UIViewController
@property (nonatomic, copy) NSString *prefKey;
/* 3.0.56: 渐变色的第二个键(起始/结束)。填了就按"两色"处理, 只填一个色时两键同色。 */
@property (nonatomic, copy) NSString *prefKeyB;
/* 3.0.56: 该颜色属于哪个"模式"键。应用自定义色时如果模式还是"跟随专辑",
   自动切到"固定颜色" —— 否则自定义色写了也看不见(用户说的"自定义没用")。 */
@property (nonatomic, copy) NSString *modeKey;
/* 3.2.86: 彩色岛颜色面板标记 —— 为真时在预设网格前追加极光天空配色 */
@property (nonatomic, assign) BOOL isColorIsland;
@end
@implementation DIColorPick {
    UIScrollView *_scroll;
    UITextField *_hexField;
    UIView *_preview;
    UILabel *_curLabel;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = DI_PAGE_BG;
    CGFloat W = self.view.bounds.size.width;
    if (W < 100) W = UIScreen.mainScreen.bounds.size.width;
    CGFloat topPad = 78;

    _scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, topPad, W, self.view.bounds.size.height - topPad)];
    _scroll.alwaysBounceVertical = YES;
    [self.view addSubview:_scroll];

    /* ① 预览条: 当前选中/输入的色的真实渲染 */
    _preview = [[UIView alloc] initWithFrame:CGRectMake(20, 12, W - 40, 44)];
    _preview.layer.cornerRadius = 10;
    _preview.layer.masksToBounds = YES;
    _preview.layer.borderWidth = 0.5;
    _preview.layer.borderColor = UIColor.separatorColor.CGColor;
    [_scroll addSubview:_preview];

    _curLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 60, W - 40, 16)];
    _curLabel.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    _curLabel.textColor = UIColor.secondaryLabelColor;
    _curLabel.adjustsFontSizeToFitWidth = YES;
    [_scroll addSubview:_curLabel];

    /* ② 预设网格: 三列卡片, 点一下即时保存并应用 */
    NSArray *presets = diHomeBarPresets();
    /* 3.2.86: 彩色岛面板在前面追加极光天空配色 */
    if (self.isColorIsland) {
        NSMutableArray *merged = [NSMutableArray arrayWithArray:diAuroraPresets()];
        [merged addObjectsFromArray:presets];
        presets = merged;
    }
    CGFloat bw = (W - 40 - 8 * 2) / 3.0;
    CGFloat cardH = bw * 0.72 + 8 + 30;
    CGFloat y = 84;
    for (NSUInteger i = 0; i < presets.count; i++) {
        NSDictionary *p = presets[i];
        NSUInteger col = i % 3, row = i / 3;
        UIView *card = [[UIView alloc] initWithFrame:CGRectMake(20 + col * (bw + 8), y + row * (cardH + 8), bw, cardH)];
        card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        card.layer.cornerRadius = 12; card.layer.masksToBounds = YES;
        NSArray *cs = p[@"c"];
        UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(6, 6, bw - 12, bw * 0.72)];
        bar.layer.cornerRadius = 8; bar.layer.masksToBounds = YES;
        if (cs.count <= 1) {
            bar.backgroundColor = diColorFromHexStr(cs.firstObject, UIColor.systemGray5Color);
        } else {
            CAGradientLayer *g = [CAGradientLayer layer];
            g.frame = bar.bounds;
            g.startPoint = CGPointMake(0, 0.5); g.endPoint = CGPointMake(1, 0.5);
            NSMutableArray *cc = [NSMutableArray array];
            for (NSString *h in cs) [cc addObject:(id)diColorFromHexStr(h, UIColor.grayColor).CGColor];
            g.colors = cc;
            [bar.layer addSublayer:g];
        }
        [card addSubview:bar];
        UILabel *lb = [[UILabel alloc] initWithFrame:CGRectMake(4, bw * 0.72 + 8, bw - 8, 18)];
        lb.text = p[@"name"];
        lb.font = [UIFont systemFontOfSize:11];
        lb.textAlignment = NSTextAlignmentCenter;
        lb.adjustsFontSizeToFitWidth = YES;
        [card addSubview:lb];
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame = card.bounds;
        btn.accessibilityIdentifier = [cs componentsJoinedByString:@","];
        [btn addTarget:self action:@selector(diPickPreset:) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:btn];
        [_scroll addSubview:card];
    }
    NSInteger rows = (NSInteger)((presets.count + 2) / 3);

    /* ③ 自定义区: 放在**最后面**。输入几个色值, 预览就显示几个 */
    CGFloat yCustom = y + rows * (cardH + 8) + 16;
    UILabel *lbCustom = [[UILabel alloc] initWithFrame:CGRectMake(20, yCustom, W - 40, 18)];
    lbCustom.text = @"自定义颜色(1~6 个色值, 用逗号分隔, 如 00AEFF,B570E3)";
    lbCustom.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    [_scroll addSubview:lbCustom];

    _hexField = [[UITextField alloc] initWithFrame:CGRectMake(20, yCustom + 24, W - 40, 46)];
    _hexField.borderStyle = UITextBorderStyleRoundedRect;
    _hexField.font = [UIFont monospacedSystemFontOfSize:15 weight:UIFontWeightRegular];
    _hexField.placeholder = @"00AEFF 或 00AEFF,B570E3,FFD700";
    _hexField.autocorrectionType = UITextAutocorrectionTypeNo;
    _hexField.keyboardType = UIKeyboardTypeASCIICapable;
    /* 输入即刷新预览: 几个合法色值就画几条 */
    [_hexField addTarget:self action:@selector(diRefreshPreview) forControlEvents:UIControlEventEditingChanged];
    [_scroll addSubview:_hexField];

    /* 预填当前色值(渐变键: 起始色,结束色) —— 3.0.66: 尺寸键读不到回落原键 */
    NSString *cur = diFxReadSized(self.prefKey) ?: @"";
    if (![cur isKindOfClass:NSString.class]) cur = @"";
    if (self.prefKeyB.length) {
        NSString *b = diFxReadSized(self.prefKeyB) ?: @"";
        if (![b isKindOfClass:NSString.class]) b = @"";
        if (b.length) cur = [NSString stringWithFormat:@"%@,%@", cur, b];
    }
    _hexField.text = cur;

    UIButton *apply = [UIButton buttonWithType:UIButtonTypeSystem];
    apply.frame = CGRectMake(20, yCustom + 78, W - 40, 48);
    [apply setTitle:@"应用自定义" forState:UIControlStateNormal];
    apply.titleLabel.font = [UIFont boldSystemFontOfSize:17];
    apply.backgroundColor = UIColor.systemBlueColor;
    apply.layer.cornerRadius = 12; apply.layer.masksToBounds = YES;
    [apply setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [apply addTarget:self action:@selector(diSaveCustom) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:apply];

    _scroll.contentSize = CGSizeMake(W, yCustom + 78 + 48 + 24);

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(diDismissKb)];
    tap.cancelsTouchesInView = NO;
    [self.view addGestureRecognizer:tap];

    [self diRefreshPreview];
}

- (void)diDismissKb { [self.view endEditing:YES]; }

/* 解析输入框: 合法 hex(6 位, 可带 #), 1~6 个; 一个不合法返回 nil */
- (NSArray *)diParseHex {
    NSMutableArray *ok = [NSMutableArray array];
    NSCharacterSet *hexSet = [NSCharacterSet characterSetWithCharactersInString:@"0123456789ABCDEFabcdef"];
    for (NSString *h in [_hexField.text componentsSeparatedByString:@","]) {
        NSString *sg = [[h stringByReplacingOccurrencesOfString:@"#" withString:@""]
            stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].uppercaseString;
        if (sg.length == 6 && [sg rangeOfCharacterFromSet:hexSet.invertedSet].location == NSNotFound)
            [ok addObject:sg];
        if (ok.count >= 6) break;   /* 2.8.37: 最多 6 个色值 */
    }
    return ok.count ? ok : nil;
}

/* 输入几个色值显示几个: 1 个=纯色, 2+ 个=横向渐变; 空/非法置灰并提示 */
- (void)diRefreshPreview {
    NSArray *cols = [self diParseHex];
    for (CALayer *l in _preview.layer.sublayers) {
        if ([l isKindOfClass:[CAGradientLayer class]]) [l removeFromSuperlayer];
    }
    if (!cols) {
        _preview.backgroundColor = UIColor.systemGray5Color;
        _curLabel.text = @"等待输入 1~6 个色值(逗号分隔)";
        return;
    }
    _preview.backgroundColor = [UIColor clearColor];
    if (cols.count <= 1) {
        _preview.backgroundColor = diColorFromHexStr(cols.firstObject, UIColor.systemGray5Color);
    } else {
        CAGradientLayer *g = [CAGradientLayer layer];
        g.frame = _preview.bounds;
        g.startPoint = CGPointMake(0, 0.5); g.endPoint = CGPointMake(1, 0.5);
        NSMutableArray *cc = [NSMutableArray array];
        for (NSString *h in cols) [cc addObject:(id)diColorFromHexStr(h, UIColor.grayColor).CGColor];
        g.colors = cc;
        [_preview.layer addSublayer:g];
    }
    _curLabel.text = [NSString stringWithFormat:@"当前 %lu 个色值: %@",
                      (unsigned long)cols.count, [cols componentsJoinedByString:@","]];
}

/* 点预设: 即时保存并应用 + 刷预览 + 回填输入框 */
- (void)diPickPreset:(UIButton *)b {
    NSArray *cs = [b.accessibilityIdentifier componentsSeparatedByString:@","];
    if (!cs.count) return;
    _hexField.text = b.accessibilityIdentifier;
    [self diRefreshPreview];
    [self diApplyColors:cs];
}

/* 应用自定义: 校验 1~6 个色值后写键 */
- (void)diSaveCustom {
    NSArray *cols = [self diParseHex];
    if (!cols) { diStep(@"配色: 色值不对(1~6 个, 逗号分隔)"); return; }
    [self diApplyColors:cols];
}

/* 写键 + 发 reload 通知(SpringBoard 侧下个 tick 重读生效) */
- (void)diApplyColors:(NSArray *)cols {
    NSString *joined = [cols componentsJoinedByString:@","];
    BOOL fx = diIsFxKey(self.prefKey) || diIsFxKey(self.prefKeyB);
    if (self.prefKeyB.length) {
        /* 渐变: 第一个色 → 起始键, 第二个色 → 结束键(只有一个色时两键相同) */
        NSString *a = cols.firstObject ?: @"";
        NSString *b = cols.count > 1 ? cols[1] : a;
        CFPreferencesSetAppValue((__bridge CFStringRef)self.prefKey, (__bridge CFPropertyListRef)a, (__bridge CFStringRef)kDomain);
        CFPreferencesSetAppValue((__bridge CFStringRef)self.prefKeyB, (__bridge CFPropertyListRef)b, (__bridge CFStringRef)kDomain);
        diStep(@"配色(%@/%@): %@ → %@", self.prefKey, self.prefKeyB, a, b);
    } else {
        CFPreferencesSetAppValue((__bridge CFStringRef)self.prefKey, (__bridge CFPropertyListRef)joined, (__bridge CFStringRef)kDomain);
        diStep(@"配色(%@): 已应用 %lu 个色值 %@", self.prefKey, (unsigned long)cols.count, joined);
    }
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    /* 3.0.56: 自定义色在"跟随专辑"模式下是看不见的 —— 自动切到"固定颜色" */
    if (self.modeKey.length) {
        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
        id mv = (__bridge_transfer id)CFPreferencesCopyAppValue(
            (__bridge CFStringRef)self.modeKey, (__bridge CFStringRef)kDomain);
        if (!mv || [mv intValue] == 0) {
            CFPreferencesSetAppValue((__bridge CFStringRef)self.modeKey,
                                     (__bridge CFPropertyListRef)@1,
                                     (__bridge CFStringRef)kDomain);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            diStep(@"配色: 模式已切到「固定颜色」");
        }
    }
    /* 3.2.13: 灵动岛增强的边框/发光取色 → 立即通知(colorchanged 无节流),
       以前走 postReload 有 0.15s 合并 + SpringBoard 侧 0.18s 防抖, 改色总慢半拍。 */
    BOOL enh = [self.prefKey containsString:@"Enh"] || [self.prefKeyB containsString:@"Enh"];
    if (fx) diPostFxTune();     /* 特效色: 只让 SpringBoard 重读特效参数 */
    else if (enh) diColorChangedNotify();
    else postReload();
}

- (void)diClose {
    if (self.navigationController) { [self.navigationController popViewControllerAnimated:YES]; return; }
    [self dismissViewControllerAnimated:YES completion:nil];
}
@end

@interface DIHomeBarPick : UIViewController
@end
@implementation DIHomeBarPick {
    UIScrollView *_scroll;
    NSMutableArray *_cards;
    UIView *_previewPill;
    CAGradientLayer *_previewGrad;
    UITextField *_hexField;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = DI_PAGE_BG;
    CGFloat W = self.view.bounds.size.width;
    if (W < 100) W = UIScreen.mainScreen.bounds.size.width;

    /* 2.7.11: 58 → 78。进栈后页面坐标原点就在系统导航栏下方, 58 只留了一点点,
       第一行内容(字体页是"批量输入", 横条页是胶囊预览)仍贴着导航栏底边。 */
    CGFloat topPad = 78, barH = 52;
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, topPad, W, barH)];
    bar.backgroundColor = DI_PAGE_BG;
    diStyleOwnBar(self, bar, &topPad);   /* 2.7.9: 在导航栈里就隐藏自绘栏, 只留系统导航 */
    [self.view addSubview:bar];

    UIButton *back = [UIButton buttonWithType:UIButtonTypeSystem];
    back.frame = CGRectMake(8, 4, 76, barH - 8);
    [back setTitle:@"‹ 返回" forState:UIControlStateNormal];
    back.titleLabel.font = [UIFont systemFontOfSize:17];
    back.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [back addTarget:self action:@selector(diClose) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:back];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(W / 2 - 70, 4, 140, barH - 8)];
    title.text = @"横条颜色";
    title.textAlignment = NSTextAlignmentCenter;
    title.font = [UIFont boldSystemFontOfSize:17];
    [bar addSubview:title];

    /* 当前效果预览胶囊 */
    CGFloat py = topPad + barH + 16;
    UIView *pv = [[UIView alloc] initWithFrame:CGRectMake(16, py, W - 32, 72)];
    pv.backgroundColor = DI_CARD_BG;
    pv.layer.cornerRadius = 18;
    [self.view addSubview:pv];
    UILabel *cap = [[UILabel alloc] initWithFrame:CGRectMake(14, 6, 160, 14)];
    cap.text = @"当前效果";
    cap.font = [UIFont systemFontOfSize:11];
    cap.textColor = [UIColor secondaryLabelColor];
    [pv addSubview:cap];
    _previewPill = [[UIView alloc] initWithFrame:CGRectMake(24, 28, pv.bounds.size.width - 48, 12)];
    _previewPill.layer.cornerRadius = 6;
    _previewPill.layer.masksToBounds = YES;
    [pv addSubview:_previewPill];

    /* 2.5.13: 自定义色值区 —— 输入框 + 应用/添加, 支持 1~8 个逗号分隔 HEX */
    CGFloat cy = py + 88;
    UIView *cu = [[UIView alloc] initWithFrame:CGRectMake(16, cy, W - 32, 84)];
    cu.backgroundColor = DI_CARD_BG;
    cu.layer.cornerRadius = 14;
    [self.view addSubview:cu];

    _hexField = [[UITextField alloc] initWithFrame:CGRectMake(14, 10, cu.bounds.size.width - 28, 34)];
    _hexField.placeholder = @"自定义 HEX, 多个用逗号分隔 如 FF8C00,00C8FF";
    _hexField.font = [UIFont systemFontOfSize:13];
    _hexField.autocorrectionType = UITextAutocorrectionTypeNo;
    _hexField.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    _hexField.returnKeyType = UIReturnKeyDone;
    [_hexField addTarget:self action:@selector(applyCustom:) forControlEvents:UIControlEventEditingDidEndOnExit];
    _hexField.backgroundColor = [UIColor secondarySystemBackgroundColor];
    _hexField.layer.cornerRadius = 8;
    _hexField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 34)];
    _hexField.leftViewMode = UITextFieldViewModeAlways;
    [cu addSubview:_hexField];

    CGFloat by = 48, bw = 120;
    /* 2.5.18: 窄屏(≤375pt)时两个 120pt 按钮 + 间距会超宽, "应用"按钮会被挤出卡片外,
       手指点到卡片外面 → 这就是"自定义输入应用不生效"的原因。改成按卡片宽度自适应。 */
    CGFloat availW = cu.bounds.size.width - 28;
    CGFloat gap = 12;
    bw = (availW - gap) * 0.5;
    if (bw > 140) bw = 140;
    UIButton *applyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    applyBtn.frame = CGRectMake(14, by, bw, 34);
    applyBtn.layer.cornerRadius = 8;
    applyBtn.backgroundColor = [UIColor tertiarySystemBackgroundColor];
    [applyBtn setTitle:@"应用" forState:UIControlStateNormal];
    applyBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [applyBtn addTarget:self action:@selector(applyCustom:) forControlEvents:UIControlEventTouchUpInside];
    [cu addSubview:applyBtn];

    UIButton *addBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    addBtn.frame = CGRectMake(14 + bw + gap, by, bw, 34);
    addBtn.layer.cornerRadius = 8;
    addBtn.backgroundColor = [UIColor tertiarySystemBackgroundColor];
    [addBtn setTitle:@"添加颜色" forState:UIControlStateNormal];
    addBtn.titleLabel.font = [UIFont systemFontOfSize:14];
    [addBtn addTarget:self action:@selector(addCustom:) forControlEvents:UIControlEventTouchUpInside];
    [cu addSubview:addBtn];

    UILabel *hint2 = [[UILabel alloc] initWithFrame:CGRectMake(14, by + 40, availW, 16)];
    hint2.text = @"应用 = 替换全部颜色；添加 = 追加到末尾（最多 8 个）";
    hint2.font = [UIFont systemFontOfSize:10];
    hint2.textColor = [UIColor secondaryLabelColor];
    hint2.userInteractionEnabled = NO;
    [cu addSubview:hint2];

    _scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, cy + 96, W, self.view.bounds.size.height - cy - 108)];
    [self.view addSubview:_scroll];
    _cards = [NSMutableArray array];

    NSArray *presets = diHomeBarPresets();
    CGFloat cw = (W - 16 * 2 - 12) / 2, ch = 84, y = 8;
    for (NSUInteger i = 0; i < presets.count; i++) {
        NSDictionary *p = presets[i];
        if (i % 2 == 0 && i > 0) y += ch + 12;
        CGFloat x = (i % 2 == 0) ? 16 : 16 + cw + 12;
        UIButton *card = [UIButton buttonWithType:UIButtonTypeCustom];
        card.frame = CGRectMake(x, y, cw, ch);
        card.backgroundColor = DI_CARD_BG;
        card.layer.cornerRadius = 14;
        card.layer.borderWidth = 1;
        card.layer.borderColor = [UIColor separatorColor].CGColor;
        card.tag = 200 + i;
        [card addTarget:self action:@selector(tapCard:) forControlEvents:UIControlEventTouchUpInside];

        CAGradientLayer *g = [CAGradientLayer layer];
        g.startPoint = CGPointMake(0, 0.5); g.endPoint = CGPointMake(1, 0.5);
        g.frame = CGRectMake(14, 14, cw - 28, 12);
        g.cornerRadius = 6; g.masksToBounds = YES;
        NSMutableArray *cols = [NSMutableArray array];
        for (NSString *h in p[@"c"]) [cols addObject:(id)diColorFromHexStr(h, [UIColor whiteColor]).CGColor];
        if (cols.count == 1) [cols addObject:cols.firstObject];
        g.colors = cols;
        [card.layer addSublayer:g];

        UILabel *nm = [[UILabel alloc] initWithFrame:CGRectMake(14, 34, cw - 28, 18)];
        nm.text = p[@"name"];
        nm.font = [UIFont systemFontOfSize:14];
        nm.textColor = [UIColor labelColor];
        nm.userInteractionEnabled = NO;
        [card addSubview:nm];

        UILabel *hx = [[UILabel alloc] initWithFrame:CGRectMake(14, 56, cw - 28, 16)];
        hx.text = [p[@"c"] componentsJoinedByString:@","];
        hx.font = [UIFont systemFontOfSize:10];
        hx.textColor = [UIColor secondaryLabelColor];
        hx.userInteractionEnabled = NO;
        [card addSubview:hx];

        [_scroll addSubview:card];
        [_cards addObject:card];
    }
    _scroll.contentSize = CGSizeMake(W, y + ch + 24);
    NSString *curHex = (__bridge NSString *)(CFPreferencesCopyAppValue(CFSTR("homeBarHexes"), (__bridge CFStringRef)kDomain)) ?: @"";
    if ([curHex isKindOfClass:NSString.class]) _hexField.text = curHex;
    [self diRefreshPreview];
}

- (void)diRefreshPreview {
    NSString *hex = (__bridge NSString *)(CFPreferencesCopyAppValue(CFSTR("homeBarHexes"), (__bridge CFStringRef)kDomain))
                    ?: @"FFFFFF";
    if (![hex isKindOfClass:NSString.class]) hex = @"FFFFFF";
    NSMutableArray *cols = [NSMutableArray array];
    for (NSString *h in [hex componentsSeparatedByString:@","]) {
        NSString *t = [h stringByReplacingOccurrencesOfString:@"#" withString:@""];
        if (t.length != 6) continue;
        CGColorRef cg = diColorFromHexStr(t, [UIColor whiteColor]).CGColor;
        if (cg) [cols addObject:(__bridge id)cg];   /* 2.7.35: 绝不往数组里塞 NULL */
    }
    if (!cols.count) cols = [(id)@[ (id)[UIColor whiteColor].CGColor ] mutableCopy];
    if (!_previewGrad) {
        _previewGrad = [CAGradientLayer layer];
        _previewGrad.startPoint = CGPointMake(0, 0.5);
        _previewGrad.endPoint = CGPointMake(1, 0.5);
        [_previewPill.layer addSublayer:_previewGrad];
    }
    _previewGrad.frame = _previewPill.bounds;
    _previewGrad.colors = cols;
}

/* 2.5.13: 解析输入框里的 HEX 列表
   2.5.18: 容错加固 —— 空格/分号/中文逗号/顿号/换行都当分隔符; 支持 3 位简写(自动展开);
   输入框为空时退回预览当前色, 不再直接报"没有有效 HEX"。 */
- (NSMutableArray<NSString *> *)parseHexField {
    NSString *raw = _hexField.text ?: @"";
    diStep(@"横条配色[输入]: '%@' 长度=%lu", raw, (unsigned long)raw.length);
    raw = [raw stringByReplacingOccurrencesOfString:@"#" withString:@""];
    raw = [raw stringByReplacingOccurrencesOfString:@"，" withString:@","];
    raw = [raw stringByReplacingOccurrencesOfString:@"、" withString:@","];
    raw = [raw stringByReplacingOccurrencesOfString:@"；" withString:@","];
    raw = [raw stringByReplacingOccurrencesOfString:@";" withString:@","];
    raw = [raw stringByReplacingOccurrencesOfString:@" " withString:@","];
    raw = [raw stringByReplacingOccurrencesOfString:@"\n" withString:@","];
    raw = [raw stringByReplacingOccurrencesOfString:@"\t" withString:@","];
    NSMutableArray *out = [NSMutableArray array];
    NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    for (NSString *p in [raw componentsSeparatedByString:@","]) {
        NSString *h = [[p stringByTrimmingCharactersInSet:ws] uppercaseString];
        if (h.length == 3) {   /* 简写 F0C → FF00CC */
            h = [NSString stringWithFormat:@"%C%C%C%C%C%C",
                 [h characterAtIndex:0], [h characterAtIndex:0],
                 [h characterAtIndex:1], [h characterAtIndex:1],
                 [h characterAtIndex:2], [h characterAtIndex:2]];
        }
        if (h.length != 6) continue;
        unsigned v = 0;
        NSScanner *sc = [NSScanner scannerWithString:h];
        if ([sc scanHexInt:&v] && sc.isAtEnd && v <= 0xFFFFFF) [out addObject:h];
    }
    return out;
}
- (void)writeHexes:(NSArray<NSString *> *)cs {
    if (!cs.count) return;
    NSString *joined = [cs componentsJoinedByString:@","];
    CFPreferencesSetAppValue(CFSTR("homeBarHexes"), (__bridge CFPropertyListRef)joined,
                             (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    postReload();
    diColorChangedNotify();
    [_hexField resignFirstResponder];
    [self diRefreshPreview];
}
- (void)applyCustom:(UIButton *)b {
    [_hexField resignFirstResponder];
    NSMutableArray *cs = [self parseHexField];
    if (!cs.count) {
        /* 2.5.18: 空输入时提示更明确, 避免用户以为是"按了没反应" */
        if (![[_hexField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] length])
            diStep(@"横条配色: 请先在输入框里填 HEX, 例如 FF8C00");
        else
            diStep(@"横条配色: '%@' 不是有效 HEX(需 6 位, 如 FF8C00)", _hexField.text);
        return;
    }
    [self writeHexes:cs];
    diStep(@"横条配色: 自定义已应用 %@", [cs componentsJoinedByString:@","]);
}
- (void)addCustom:(UIButton *)b {
    NSMutableArray *cs = [self parseHexField];
    if (!cs.count) { diStep(@"横条配色: 自定义输入没有有效 HEX"); return; }
    NSMutableArray *cur = [NSMutableArray array];
    NSString *hex = (__bridge NSString *)(CFPreferencesCopyAppValue(CFSTR("homeBarHexes"), (__bridge CFStringRef)kDomain)) ?: @"";
    if ([hex isKindOfClass:NSString.class]) {
        for (NSString *h in [hex componentsSeparatedByString:@","]) {
            NSString *t = [[h stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] uppercaseString];
            if (t.length == 6) [cur addObject:t];
        }
    }
    for (NSString *h in cs) if (cur.count < 8) [cur addObject:h];
    [self writeHexes:cur];
    diStep(@"横条配色: 自定义已添加, 共 %lu 个", (unsigned long)cur.count);
}

/* 2.7.35: 点卡片切颜色 —— 整段 @try, 并对预设数据做类型校验。
   之前 `presets[i][@"c"]` 一旦拿到的不是数组(或下标越界)就会直接抛异常崩掉设置页,
   现在异常只进日志, 页面照常活着。 */
- (void)tapCard:(UIButton *)b {
    @try {
        NSInteger i = (NSInteger)b.tag - 200;
        NSArray *presets = diHomeBarPresets();
        if (i < 0 || i >= (NSInteger)presets.count) return;
        id item = presets[(NSUInteger)i];
        if (![item isKindOfClass:NSDictionary.class]) return;
        NSDictionary *d = (NSDictionary *)item;
        id cs = d[@"c"];
        if (![cs isKindOfClass:NSArray.class]) return;
        NSArray *cols = (NSArray *)cs;
        NSMutableArray *ok = [NSMutableArray array];
        for (id h in cols) if ([h isKindOfClass:NSString.class] && [(NSString *)h length] == 6) [ok addObject:h];
        if (!ok.count) return;
        NSString *joined = [ok componentsJoinedByString:@","];
        CFPreferencesSetAppValue(CFSTR("homeBarHexes"), (__bridge CFPropertyListRef)joined,
                                 (__bridge CFStringRef)kDomain);
        CFPreferencesSetAppValue(CFSTR("homeBarHex"), (__bridge CFPropertyListRef)ok.firstObject,
                                 (__bridge CFStringRef)kDomain);
        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
        postReload();
        diColorChangedNotify();
        [self diRefreshPreview];
        diStep(@"横条配色: 已应用 %@", [d[@"name"] description] ?: @"");
    } @catch (NSException *e) {
        diStep(@"横条配色: 切换异常 %@", e.reason ?: @"(未知)");
    }
}

- (void)diClose {
    diStep(@"横条配色: 关闭");
    /* 2.7.35: 若是被 push 进设置页导航栈的(绝大多数情况), 走 pop;
       只有独立窗口那条退路才需要关窗口。之前一律关窗口, push 进来时点"‹ 返回"没反应。 */
    if (self.navigationController && self.navigationController.viewControllers.count > 1) {
        [self.navigationController popViewControllerAnimated:YES];
        return;
    }
    diCloseBarWindow();
}
@end

/* 2.7.35: 用户报"锁屏通知 → 横条颜色 → 点切换颜色闪退"。
   这里是入口, 整段包异常保护: ① 先把上一个窗口彻底收干净(旧窗口没清 rootViewController
   就再开新的, 会留下野窗口/重复视图树, 是这类崩溃最常见的来源);
   ② 创建与 push 全程 @try, 任何一步出问题都只是打日志, 不再让设置页直接崩掉。 */
static void diCloseBarWindow(void) {
    UIWindow *w = gBarWin;
    gBarWin = nil;
    if (!w) return;
    @try {
        w.rootViewController = nil;
        w.hidden = YES;
    } @catch (NSException *e) { diStep(@"横条颜色: 关闭旧窗口异常 %@", e.reason); }
}
static void diOpenHomeBarPickWindow(void) {
    @try {
        diCloseBarWindow();
        DIHomeBarPick *vc = [[DIHomeBarPick alloc] initWithNibName:nil bundle:nil];
        UIWindow *w = nil;
        diPushPanel(vc, @"横条颜色", &w);
        gBarWin = w;
    } @catch (NSException *e) {
        diStep(@"横条颜色: 打开失败 %@", e.reason ?: @"(未知)");
    }
}

#pragma mark - 歌词岛(2.5.23-3 从老版 2.2.x 完整迁移, 只保留歌词岛, 录屏岛不用)


@implementation DIPrefsController (ZoneLink)
- (PSSpecifier *)linkSpec:(NSString *)name detail:(Class)cls {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self
        set:NULL get:NULL detail:cls cell:PSLinkCell edit:nil];
    return s;
}

/* 2.6.24: 手动推入子页面 —— 2.6.22/2.6.23 点进页闪退的根因:
   PSLinkCell 的 detail:cls 由 Preferences 框架自己 alloc/init 目标控制器,
   那条路径对 DIPrefsController 子类不成立(它的 init 依赖本 bundle 的上下文),
   一进去就抛异常 → 闪退。改为点一下自己 alloc + push, 并全程 @try 兜住,
   任何异常都只弹提示不崩。 */
/* 2.6.25: 全局异常兜底 —— 点进页若还有未捕获异常, 至少先落盘现场再让系统处理 */
/* 2.7.20: 这个 hook 从来没被调用过, 且引用了已删除的 diUncaught —— 一并清掉,
   保证 prefs 二进制的外部符号与 2.7.13 完全一致(不再多出任何 libexecinfo 符号)。 */
- (PSSpecifier *)pageSpec:(NSString *)name cls:(Class)cls {
    /* 3.1.90: 恢复 PSButtonCell 保证可点击（PSLinkCell + detail:nil 会被系统置灰点不动）；
       标题颜色/箭头由 willDisplayCell 用独立 label 重画成与下方入口一致的黑字 + 箭头。 */
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self
        set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
    [s setButtonAction:@selector(diOpenPage:)];
    [s setProperty:NSStringFromClass(cls) forKey:@"diPageCls"];
    return s;
}
- (void)diOpenPage:(PSSpecifier *)spec {
    /* 2.6.26: 三道保险 —— 类存在性 / 实例化 / 推入全都 @try, 任何一步失败只提示不崩 */
    @try {
        NSString *cn = [spec propertyForKey:@"diPageCls"];
        Class cls = cn.length ? NSClassFromString(cn) : Nil;
        /* 3.4: 灵动上岛走内嵌原版 bundle —— 类在外部 bundle 里, 先 load 再找 */
        if (!cls && [cn isEqualToString:@"o2DynamicRootListController"]) {
            if ([self diLoadNotifyFXBundle]) cls = NSClassFromString(cn);
        }
        /* 3.2.29: 全局开关走内嵌骚强原版设置页 bundle —— 类在外部 bundle 里, 先 load 再找 */
        if ([cn isEqualToString:@"SaoqiangSwitchArtRootListController"] ||
            [cn isEqualToString:@"DISaoqiangGlobalSwitchPage"]) {
            if (!cls) { if ([self diLoadSaoqiangPrefsBundle]) cls = NSClassFromString(cn); }
            /* 3.2.30: 无论类从何而来, 进入前确保定制补丁已安装 */
            if (cls) [DISaoqiangPatch installIfNeeded];
        }
        diStep(@"点进页: %@ → 类=%@ → class=%@ nav=%@",
               spec.name, cn, cls ? @"找到" : @"缺失", self.navigationController ? @"有" : @"无");
        if (!cls) { [self toast:[NSString stringWithFormat:@"页面未找到: %@", cn ?: @"(空)"]]; return; }

        UIViewController *vc = nil;
        @try {
            vc = [[cls alloc] init];
        } @catch (NSException *e) {
            diStep(@"点进页 init 异常: %@ — %@", e.name, e.reason);
            vc = nil;
        }
        if (!vc) { [self toast:[NSString stringWithFormat:@"页面创建失败: %@", cn]]; return; }
        vc.title = spec.name;
        diStep(@"点进页: 实例化成功 %@", NSStringFromClass(vc.class));

        /* 先在自己的导航栈里 push; 没有导航栈(或 push 抛异常)就退回模态 */
        BOOL pushed = NO;
        UINavigationController *nav = self.navigationController;
        if (nav && nav.view.window) {
            @try { [nav pushViewController:vc animated:YES]; pushed = YES; }
            @catch (NSException *e) { diStep(@"点进页 push 异常: %@ — %@", e.name, e.reason); pushed = NO; }
        }
        if (!pushed) {
            UINavigationController *n2 = [[UINavigationController alloc] initWithRootViewController:vc];
            n2.modalPresentationStyle = UIModalPresentationPageSheet;
            [self presentViewController:n2 animated:YES completion:nil];
            diStep(@"点进页: 模态弹出 %@", spec.name);
        } else {
            diStep(@"点进页: 已推入 %@", spec.name);
        }
        /* 3.2.31: 全局开关页外观(浅色背景/删语言按钮/过滤主题菜单)在 push 后直接调用,
           不再 swizzle 原控制器的 viewDidLoad/viewWillAppear (3.2.30 闪退修复)。 */
        if ([cn isEqualToString:@"SaoqiangSwitchArtRootListController"]) {
            [DISaoqiangPatch applyAppearance:vc];
            /* 3.2.32: 菜单可能在页面完全布局后才生成, 多点延迟兜底过滤被删主题 */
            NSArray<NSNumber *> *diDelays = @[@0.08, @0.25, @0.6];
            for (NSNumber *dn in diDelays) {
                double d = dn.doubleValue;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(d * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    [DISaoqiangPatch applyAppearance:vc];
                });
            }
        }
    } @catch (NSException *e) {
        diStep(@"点进页异常: %@ — %@\n%@", e.name, e.reason, e.callStackSymbols);
        [self toast:[NSString stringWithFormat:@"打开失败: %@", e.reason ?: e.name]];
    }
}

/* ===== 3.4: 灵动上岛(通知特效) —— 内嵌原版 xc.lzsxcl.dynamic =====
   用户上传的是作者编译好的二进制 tweak(非源码)。为 100% 保真生效逻辑与设置项:
   - 特效 dylib 由 after-stage 直接装入 DynamicLibraries 注入 SpringBoard, 读它自己的
     偏好域 xc.lzsxcl.dynamic.prefs, hook 逻辑原封不动。
   - 设置页 bundle(xc.lzsxcl.dynamicPrefs.bundle) 也原样装入 PreferenceBundles。
   这里只负责: 找到并 load 那个 bundle, 让 o2DynamicRootListController 可被实例化,
   然后交给 diOpenPage 走既有 push 流程。rootless/roothide 路径都探测。 */
- (BOOL)diLoadNotifyFXBundle {
    static BOOL loaded = NO;
    if (loaded && NSClassFromString(@"o2DynamicRootListController")) return YES;
    NSMutableArray *cands = [NSMutableArray array];
    /* 3.2.1: 从「已经成功加载」的 preference bundle 反推真实 PreferenceBundles 目录。
       roothide 的路径是 /var/containers/Bundle/Application/.jbroot-<hash>/Library/PreferenceBundles,
       hash 前缀无法硬编码 —— 必须动态推导, 否则 bundleWithPath 永远返回 nil, 类无法注册。 */
    for (NSBundle *lb in [NSBundle allBundles]) {
        NSString *bp = [lb bundlePath];
        NSRange r = [bp rangeOfString:@"PreferenceBundles"];
        if (r.location == NSNotFound) continue;
        NSString *dir = [bp substringToIndex:NSMaxRange(r)];
        [cands addObject:[dir stringByAppendingPathComponent:@"xc.lzsxcl.dynamicPrefs.bundle"]];
    }
    [cands addObjectsFromArray:@[
        @"/var/jb/Library/PreferenceBundles/xc.lzsxcl.dynamicPrefs.bundle",          /* rootless */
        @"/Library/PreferenceBundles/xc.lzsxcl.dynamicPrefs.bundle"                  /* rootful 兜底 */
    ]];
    for (NSString *p in cands) {
        NSBundle *b = [NSBundle bundleWithPath:p];
        if (!b) continue;
        NSError *err = nil;
        BOOL ok = [b loadAndReturnError:&err];
        diStep(@"灵动通知 bundle: %@ load=%d err=%@", p, ok, err.localizedDescription);
        /* 3.2.4: 去掉独立插件入口后不再依赖 PreferenceLoader 预先 load。
           NSBundle load 失败时直接 dlopen bundle 可执行文件兜底。 */
        if (!ok) {
            NSString *ep = [b executablePath];
            void *h = ep.length ? dlopen(ep.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL) : NULL;
            const char *de = dlerror();
            diStep(@"灵动通知 dlopen %@ → %p err=%s", ep, h, de ? de : "");
        }
        if (NSClassFromString(@"o2DynamicRootListController")) { loaded = YES; return YES; }
    }
    return NSClassFromString(@"o2DynamicRootListController") != nil;
}

- (PSSpecifier *)notifyFXSpec:(NSString *)name {
    /* 复用 pageSpec 的按钮形态(可点击 + 黑字箭头), 指向外部 bundle 的控制器类名;
       diOpenPage 会在找不到类时自动 load 内嵌 bundle。 */
    PSSpecifier *s = [self pageSpec:name cls:NSClassFromString(@"o2DynamicRootListController") ?: [NSObject class]];
    [s setProperty:@"o2DynamicRootListController" forKey:@"diPageCls"];
    return s;
}

/* ===== 3.2.29: 全局开关 —— 内嵌骚强开关原版设置页 bundle =====
   原版设置页控制器 SaoqiangSwitchArtRootListController 在 SaoqiangSwitchArtPrefs.bundle 里。
   bundle 可执行文件由 after-stage 原样装入 PreferenceBundles(仅 roothide)。
   这里只负责: 找到并 load 那个 bundle, 让控制器类可被实例化, 交给 diOpenPage push。 */
- (BOOL)diLoadSaoqiangPrefsBundle {
    static BOOL loaded = NO;
    if (loaded && NSClassFromString(@"SaoqiangSwitchArtRootListController")) return YES;
    NSMutableArray *cands = [NSMutableArray array];
    for (NSBundle *lb in [NSBundle allBundles]) {
        NSString *bp = [lb bundlePath];
        NSRange r = [bp rangeOfString:@"PreferenceBundles"];
        if (r.location == NSNotFound) continue;
        NSString *dir = [bp substringToIndex:NSMaxRange(r)];
        [cands addObject:[dir stringByAppendingPathComponent:@"SaoqiangSwitchArtPrefs.bundle"]];
    }
    [cands addObjectsFromArray:@[
        @"/var/jb/Library/PreferenceBundles/SaoqiangSwitchArtPrefs.bundle",
        @"/Library/PreferenceBundles/SaoqiangSwitchArtPrefs.bundle"
    ]];
    for (NSString *p in cands) {
        NSBundle *b = [NSBundle bundleWithPath:p];
        if (!b) continue;
        NSError *err = nil;
        BOOL ok = [b loadAndReturnError:&err];
        diStep(@"全局开关 bundle: %@ load=%d err=%@", p, ok, err.localizedDescription);
        if (!ok) {
            NSString *ep = [b executablePath];
            void *h = ep.length ? dlopen(ep.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL) : NULL;
            const char *de = dlerror();
            diStep(@"全局开关 dlopen %@ → %p err=%s", ep, h, de ? de : "");
        }
        if (NSClassFromString(@"SaoqiangSwitchArtRootListController")) {
            loaded = YES;
            /* 3.2.30: 在原控制器类可用后安装定制补丁(浅色背景/删语言按钮/过滤主题) */
            [DISaoqiangPatch installIfNeeded];
            return YES;
        }
    }
    return NSClassFromString(@"SaoqiangSwitchArtRootListController") != nil;
}

- (PSSpecifier *)saoqiangSwitchSpec:(NSString *)name {
    /* 3.2.42: 全局开关改用本 bundle 里的浅色页面(删顶部文案/删自定义素材区)。 */
    PSSpecifier *s = [self pageSpec:name cls:NSClassFromString(@"DISaoqiangGlobalSwitchPage") ?: [NSObject class]];
    [s setProperty:@"DISaoqiangGlobalSwitchPage" forKey:@"diPageCls"];
    return s;
}

@end

/* ===== 3.1.90: 根主页「原版列表 / 九宫格」切换 =====
   参考视频:
   - 页头: 插件图标 + 名字 "Custom made"（点击名字切换布局）+ 换行欢迎语。
   - 原版: 原有 PSListController 列表 + 页头。
   - 九宫格: 仅「附加功能」下的入口（灵动背景…录屏轨迹）变为 3 列卡片网格;
     总开关 / 工具 / 日志开关不放进九宫格。
   选择记忆在 prefsGridMode，返回主页仍保持上次样式。 */
@implementation DIPrefsController (DIGridHome)

- (BOOL)diGridMode {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("prefsGridMode"), (__bridge CFStringRef)kDomain));
    return [v boolValue];
}

- (void)diToggleGridMode:(id)sender {
    BOOL on = ![self diGridMode];
    CFPreferencesSetAppValue(CFSTR("prefsGridMode"), (__bridge CFPropertyListRef)(on ? @YES : @NO),
                             (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    [self diApplyGridMode];
    diStep(@"[布局390] 切换为 %@", on ? @"九宫格" : @"原版列表");
}

/* 3.2.3: 九宫格补齐「总开关 / 跳转 / 日志开关 / 版本号」——与原版列表功能一致。
   kind: page=跳转子页 / switch=开关(key,def) / action=按钮(action 方法名) */
- (NSArray *)diGridItems {
    /* 3.2.53: 按用户指定顺序重排(功能/图标/配色均原样跟着各自功能走):
       灵动背景 → 灵动通知 → 锁屏通知 → 专辑遮罩 → 频谱颜色 → 文字颜色 →
       原生播放 → 控制中心 → 全局开关 → 组件隐藏 → 录屏功能 → 录屏轨迹 */
    NSArray *raw = @[
        @{@"title":@"灵动背景",   @"icon":@"sparkles",          @"kind":@"page", @"value":@"DILingdongBackgroundPage",        @"color":[UIColor systemBlueColor]},
        @{@"title":@"灵动通知",   @"icon":@"bell.badge.fill",    @"kind":@"page", @"value":@"o2DynamicRootListController",      @"color":[UIColor systemIndigoColor]},
        @{@"title":@"锁屏通知",   @"icon":@"bell.fill",         @"kind":@"page", @"value":@"DILockScreenPage",                 @"color":[UIColor systemPurpleColor]},
        @{@"title":@"专辑遮罩",   @"icon":@"music.note",        @"kind":@"page", @"value":@"DILyricsIslandSettings",           @"color":[UIColor systemOrangeColor]},
        @{@"title":@"频谱颜色",   @"icon":@"waveform",          @"kind":@"page", @"value":@"MRWRWaveformSettingsController",   @"color":[UIColor systemGreenColor]},
        @{@"title":@"文字颜色",   @"icon":@"textformat",        @"kind":@"page", @"value":@"DITextStylePage",                  @"color":[UIColor systemPinkColor]},
        @{@"title":@"原生播放",   @"icon":@"play.circle.fill",  @"kind":@"page", @"value":@"DIPlayerEntryPage",                @"color":[UIColor systemPurpleColor]},
        @{@"title":@"控制中心",   @"icon":@"switch.2",          @"kind":@"page", @"value":@"DICCSettings",                     @"color":[UIColor systemBlueColor]},
        @{@"title":@"全局开关",   @"icon":@"switch.2",          @"kind":@"page", @"value":@"DISaoqiangGlobalSwitchPage",      @"color":[UIColor systemOrangeColor]},
        @{@"title":@"组件隐藏",   @"icon":@"square.grid.2x2",   @"kind":@"page", @"value":@"DIWidgetHidePage",                 @"color":[UIColor systemPinkColor]},
        @{@"title":@"录屏功能",   @"icon":@"record.circle",     @"kind":@"page", @"value":@"DIRecordEyeXPage",                 @"color":[UIColor systemTealColor]},
        @{@"title":@"录屏轨迹",   @"icon":@"scribble.variable", @"kind":@"page", @"value":@"DIRecordingTrailEmbeddedPage314",  @"color":[UIColor systemGreenColor]},
    ];
    return raw;
}

/* 3.1.90: 页头 —— 插件图标 + Custom made（点击切换布局）+ 欢迎语 */
- (NSString *)diWelcomeText {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("homeWelcomeText"), (__bridge CFStringRef)kDomain));
    if ([v isKindOfClass:NSString.class] && [(NSString *)v length]) return v;
    return @"好久不见，欢迎回来";
}

- (void)diEditWelcomeTapped:(id)sender {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"修改欢迎语"
        message:@"留空保存可恢复默认文字" preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = [self diWelcomeText];
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *txt = [a.textFields.firstObject.text ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        CFPreferencesSetAppValue(CFSTR("homeWelcomeText"), (__bridge CFPropertyListRef)txt,
                                 (__bridge CFStringRef)kDomain);
        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
        diStep(@"[布局392] 欢迎语已修改: %@", txt);
        if ([self diGridMode]) [self diRebuildGrid]; else [self diInstallListHeader];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (UIView *)diMakeHomeHeaderWidth:(CGFloat)w {
    CGFloat H = 150.0;
    UIView *h = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, H)];
    h.backgroundColor = [UIColor clearColor];
    h.clipsToBounds = NO;

    UIImage *iconImg = nil;
    NSBundle *b = [NSBundle bundleForClass:self.class];
    NSString *p = [b pathForResource:@"icon_hd" ofType:@"png"] ?: [b pathForResource:@"icon" ofType:@"png"];
    if (p) iconImg = [UIImage imageWithContentsOfFile:p];
    UIImageView *icon = [[UIImageView alloc] initWithFrame:CGRectMake((w - 72) / 2.0, 4, 72, 72)];
    icon.image = iconImg;
    icon.contentMode = UIViewContentModeScaleAspectFill;
    icon.layer.cornerRadius = 17;
    icon.layer.cornerCurve = kCACornerCurveContinuous;
    icon.clipsToBounds = YES;
    icon.backgroundColor = [UIColor systemBlueColor];
    [h addSubview:icon];

    UIButton *title = [UIButton buttonWithType:UIButtonTypeCustom];
    title.frame = CGRectMake(16, 82, w - 32, 34);
    [title setTitle:@"Custom made" forState:UIControlStateNormal];
    [title setTitleColor:[UIColor labelColor] forState:UIControlStateNormal];
    title.titleLabel.font = [UIFont systemFontOfSize:24 weight:UIFontWeightBold];
    [title addTarget:self action:@selector(diToggleGridMode:) forControlEvents:UIControlEventTouchUpInside];
    title.accessibilityHint = @"点击切换布局";
    [h addSubview:title];

    UIButton *welcome = [UIButton buttonWithType:UIButtonTypeCustom];
    welcome.frame = CGRectMake(16, 118, w - 32, 20);
    [welcome setTitle:[self diWelcomeText] forState:UIControlStateNormal];
    [welcome setTitleColor:[UIColor secondaryLabelColor] forState:UIControlStateNormal];
    welcome.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    [welcome addTarget:self action:@selector(diEditWelcomeTapped:) forControlEvents:UIControlEventTouchUpInside];
    welcome.accessibilityHint = @"点击修改欢迎语";
    [h addSubview:welcome];
    return h;
}

- (void)diInstallListHeader {
    if (![self isMemberOfClass:[DIPrefsController class]]) return;
    UITableView *tv = self.table;
    if (!tv) return;
    CGFloat w = tv.bounds.size.width;
    if (w < 10) w = self.view.bounds.size.width;
    if (w < 10) w = [UIScreen mainScreen].bounds.size.width;
    UIView *h = [self diMakeHomeHeaderWidth:w];
    objc_setAssociatedObject(self, "diHeaderBuiltW", @(w), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    tv.tableHeaderView = h;
}

- (UIScrollView *)diEnsureGridOverlay {
    UIScrollView *sv = objc_getAssociatedObject(self, "diGridScroll");
    if (sv) return sv;
    sv = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    sv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    sv.backgroundColor = [UIColor systemGroupedBackgroundColor];
    sv.alwaysBounceVertical = YES;
    sv.showsVerticalScrollIndicator = YES;
    [self.view addSubview:sv];
    objc_setAssociatedObject(self, "diGridScroll", sv, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return sv;
}

- (void)diApplyGridMode {
    if (![self isMemberOfClass:[DIPrefsController class]]) return;
    BOOL grid = [self diGridMode];
    UITableView *tv = self.table;
    UIScrollView *sv = grid ? [self diEnsureGridOverlay] : objc_getAssociatedObject(self, "diGridScroll");
    if (grid) {
        [self diRebuildGrid];
        sv.hidden = NO;
        tv.hidden = YES;
        [self.view bringSubviewToFront:sv];
    } else {
        sv.hidden = YES;
        tv.hidden = NO;
        [self diInstallListHeader];
        [tv reloadData];
    }
}

/* 3.2.22: 总开关 / 日志 圆形按钮的转圈流光 —— 与灵动岛边框流光同款:
   conic 渐变(A/高亮/B) + 圆环 mask + endPoint 绕圆心 keyframe 旋转 2.4s 一圈。 */
static void diBannerUpdateFlowRing(UIButton *btn, UIColor *accent, BOOL on) {
    if (!btn) return;
    for (CALayer *l in [btn.layer.sublayers copy]) {
        if ([l.name isEqualToString:@"diBannerFlowRing"]) [l removeFromSuperlayer];
    }
    /* 3.2.23: 关闭状态下不显示流光(之前会画灰色环) */
    if (!on) return;
    CGFloat bw = btn.bounds.size.width;
    if (bw < 12) return;
    CGFloat h = 0, sat = 1, bri = 1, al = 1;
    if (![accent getHue:&h saturation:&sat brightness:&bri alpha:&al]) { h = 0.4; sat = 0.8; bri = 0.8; }
    UIColor *ca = accent;
    UIColor *cb = [UIColor colorWithHue:fmod(h + 0.14, 1.0) saturation:sat brightness:bri alpha:1.0];
    UIColor *hl = [UIColor colorWithHue:h saturation:MAX(0.0, sat * 0.30) brightness:1.0 alpha:1.0];
    CAGradientLayer *g = [CAGradientLayer layer];
    g.name = @"diBannerFlowRing";
    g.frame = btn.bounds;
    g.type = @"conic";
    g.colors = @[(id)ca.CGColor, (id)cb.CGColor, (id)hl.CGColor, (id)cb.CGColor, (id)ca.CGColor];
    g.locations = @[@0.0, @0.28, @0.42, @0.56, @0.84];
    g.startPoint = CGPointMake(0.5, 0.5);
    g.endPoint = CGPointMake(1.0, 0.5);
    CAShapeLayer *mk = [CAShapeLayer layer];
    mk.frame = g.bounds;
    mk.path = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(g.bounds, 1.25, 1.25)].CGPath;
    mk.fillColor = UIColor.clearColor.CGColor;
    mk.strokeColor = UIColor.blackColor.CGColor;
    mk.lineWidth = 2.5;
    g.mask = mk;
    [btn.layer addSublayer:g];
    CAKeyframeAnimation *an = [CAKeyframeAnimation animationWithKeyPath:@"endPoint"];
    an.duration = 2.4;
    an.repeatCount = HUGE_VALF;
    an.calculationMode = kCAAnimationLinear;
    NSMutableArray *vals = [NSMutableArray array];
    for (int i = 0; i <= 36; i++) {
        double a = i * 2.0 * M_PI / 36.0;
        [vals addObject:[NSValue valueWithCGPoint:CGPointMake(0.5 + 0.5 * cos(a), 0.5 + 0.5 * sin(a))]];
    }
    an.values = vals;
    [g addAnimation:an forKey:@"diFlowSpin"];
}

- (void)diBannerApply:(UIButton *)btn on:(BOOL)on {
    if (!btn) return;
    BOOL power = (btn.tag == 9101);
    UIColor *accent = power ? [UIColor colorWithRed:0.08 green:0.78 blue:0.42 alpha:1.0]
                            : [UIColor colorWithRed:0.20 green:0.55 blue:1.00 alpha:1.0];
    UIView *glow = [btn.superview viewWithTag:btn.tag + 100];
    /* 3.3.2: 拟态按钮底盘 —— 不透明浅色实体, 中间透出实体质感 */
    btn.backgroundColor = [UIColor colorWithRed:0.97 green:0.975 blue:0.995 alpha:1.0];
    btn.layer.borderWidth = 1.0;
    btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.90].CGColor;
    btn.layer.shadowColor = [UIColor colorWithRed:0.30 green:0.24 blue:0.46 alpha:1.0].CGColor;
    btn.layer.shadowOpacity = 0.20;
    btn.layer.shadowRadius = 5;
    btn.layer.shadowOffset = CGSizeMake(2, 4);
    for (CALayer *l in btn.layer.sublayers) {
        if ([l isKindOfClass:[CAGradientLayer class]]) l.opacity = on ? 0.40 : 0.55;
    }
    UIView *iconView = btn.imageView;
    [iconView.layer removeAnimationForKey:@"diIconBreath"];
    [glow.layer removeAllAnimations];
    if (on) {
        btn.tintColor = accent;
        btn.layer.borderColor = [accent colorWithAlphaComponent:0.55].CGColor;
        /* 3.3.2: 清晰的贴边背发光 —— glow 是与按钮同尺寸的实心圆, 藏在按钮背后,
           只把自己的阴影(紧贴边缘的饱和光晕)透出来, 像截图那样一圈干净的亮边。 */
        glow.hidden = NO;
        glow.backgroundColor = accent;
        glow.layer.cornerRadius = glow.bounds.size.width / 2.0;
        glow.layer.shadowColor = accent.CGColor;
        glow.layer.shadowOpacity = 1.0;
        glow.layer.shadowRadius = 8.0;
        glow.layer.shadowOffset = CGSizeZero;
        /* 3.3.2: 呼吸更自然、节奏略快: 1.15s 一个来回, 亮度与扩散同步缓慢起伏 */
        CABasicAnimation *sr = [CABasicAnimation animationWithKeyPath:@"shadowRadius"];
        sr.fromValue = @6.0; sr.toValue = @13.0;
        sr.duration = 1.15; sr.autoreverses = YES; sr.repeatCount = HUGE_VALF;
        sr.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [glow.layer addAnimation:sr forKey:@"diGlowRadius"];
        CABasicAnimation *so = [CABasicAnimation animationWithKeyPath:@"shadowOpacity"];
        so.fromValue = @0.62; so.toValue = @1.0;
        so.duration = 1.15; so.autoreverses = YES; so.repeatCount = HUGE_VALF;
        so.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [glow.layer addAnimation:so forKey:@"diGlowBreath"];
        if (iconView) {
            iconView.alpha = 1.0;
            CABasicAnimation *ib = [CABasicAnimation animationWithKeyPath:@"opacity"];
            ib.fromValue = @0.62; ib.toValue = @1.0;
            ib.duration = 1.15; ib.autoreverses = YES; ib.repeatCount = HUGE_VALF;
            ib.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            [iconView.layer addAnimation:ib forKey:@"diIconBreath"];
        }
    } else {
        btn.tintColor = [UIColor colorWithWhite:0.52 alpha:0.90];
        btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.90].CGColor;
        if (iconView) iconView.alpha = 1.0;
        glow.hidden = YES;
        glow.backgroundColor = [UIColor clearColor];
    }
    diBannerUpdateFlowRing(btn, accent, on);
}

- (void)diBannerPressDown:(UIButton *)btn {
    /* 3.2.7: 按压进深 —— 拟态按钮按下时投影变浅、底色压暗 */
    btn.backgroundColor = [UIColor colorWithRed:0.89 green:0.895 blue:0.935 alpha:1.0];
    btn.layer.shadowOpacity = 0.08;
    btn.layer.shadowRadius = 3;
    btn.layer.shadowOffset = CGSizeMake(1, 2);
}

- (void)diBannerPressUp:(UIButton *)btn {
    NSString *key = (btn.tag == 9101) ? @"enabled" : @"logging";
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id pv = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
    [self diBannerApply:btn on:(pv ? [pv boolValue] : NO)];
}

- (void)diBannerToggleTap:(UIButton *)btn {
    NSString *key = (btn.tag == 9101) ? @"enabled" : @"logging";
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id pv = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
    BOOL now = pv ? ![pv boolValue] : YES;
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)@(now), (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    postReload();
    [self diBannerApply:btn on:now];
    [UIView animateWithDuration:0.14 animations:^{
        btn.transform = CGAffineTransformMakeScale(0.92, 0.92);
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.28 animations:^{
            btn.transform = CGAffineTransformIdentity;
        }];
    }];
    diStep(@"[布局325] 顶部按钮 %@=%d", key, now);
}

/* 3.2.5: 顶部渐变功能卡片 —— 左: 插件图标 + Custom made + 欢迎语;
   右: 总开关 / 日志 两个圆形图标按钮, 开启高亮 + 呼吸发光, 关闭灰色。 */
- (UIView *)diMakeGridBannerWidth:(CGFloat)W {
    CGFloat H = 138.0;
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(16, 0, W - 32, H)];
    card.backgroundColor = [UIColor clearColor];
    card.layer.cornerRadius = 22;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.clipsToBounds = YES;

    /* 3.2.58: 按用户要求背景不做动态 —— 恢复为静态渐变(淡蓝 → 淡紫 → 淡粉), 颜色与之前一致 */
    CAGradientLayer *gl = [CAGradientLayer layer];
    gl.frame = card.bounds;
    gl.cornerRadius = 22;
    gl.cornerCurve = kCACornerCurveContinuous;
    gl.startPoint = CGPointMake(0.0, 0.2);
    gl.endPoint = CGPointMake(1.0, 0.85);
    gl.colors = @[
        (id)[UIColor colorWithRed:0.70 green:0.83 blue:0.99 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.81 green:0.77 blue:0.99 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.99 green:0.76 blue:0.89 alpha:1.0].CGColor,
    ];
    [card.layer addSublayer:gl];

    CGFloat cw = card.bounds.size.width;
    CGFloat btnW = 54.0, btnGap = 14.0, rightPad = 14.0;
    CGFloat ctl1X = cw - rightPad - btnW * 2 - btnGap;
    /* 3.2.54: 按用户要求去掉左侧插件图标, 文字放大并居中(在控制按钮左侧的整块区域内居中) */
    CGFloat textX = 14.0;
    CGFloat textW = MAX(100.0, ctl1X - textX - 10.0);

    /* 3.2.58: 标题为静态黑色连笔花体英文(见 DI3DTitleView), 上面盖透明按钮接收点击 */
    CGFloat titleH = 52.0;
    DI3DTitleView *title3D = [[DI3DTitleView alloc] initWithText:@"Custom made" fontSize:31.0 maxWidth:textW - 4.0];
    CGRect t3f = title3D.frame;
    title3D.frame = CGRectMake(textX + (textW - t3f.size.width) / 2.0, 20.0 + (titleH - t3f.size.height) / 2.0,
                               t3f.size.width, t3f.size.height);
    [card addSubview:title3D];

    UIButton *title = [UIButton buttonWithType:UIButtonTypeCustom];
    title.frame = CGRectMake(textX, 20, textW, titleH);
    title.backgroundColor = [UIColor clearColor];
    [title addTarget:self action:@selector(diToggleGridMode:) forControlEvents:UIControlEventTouchUpInside];
    title.accessibilityLabel = @"Custom made";
    title.accessibilityHint = @"点击切换布局";
    [card addSubview:title];

    UIButton *welcome = [UIButton buttonWithType:UIButtonTypeCustom];
    welcome.frame = CGRectMake(textX, 78, textW, 24);
    [welcome setTitle:[self diWelcomeText] forState:UIControlStateNormal];
    [welcome setTitleColor:[UIColor colorWithWhite:0.34 alpha:1.0] forState:UIControlStateNormal];
    welcome.titleLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightRegular];
    welcome.titleLabel.adjustsFontSizeToFitWidth = YES;
    welcome.titleLabel.minimumScaleFactor = 0.75;
    welcome.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
    [welcome addTarget:self action:@selector(diEditWelcomeTapped:) forControlEvents:UIControlEventTouchUpInside];
    welcome.accessibilityHint = @"点击修改欢迎语";
    [card addSubview:welcome];

    NSArray *ctls = @[
        @{@"title":@"总开关", @"icon":@"power",          @"key":@"enabled", @"tag":@9101},
        @{@"title":@"日志",   @"icon":@"doc.text.fill",  @"key":@"logging", @"tag":@9102},
    ];
    CGFloat ctlTop = (H - (16 + 6 + btnW)) / 2.0;
    for (NSUInteger i = 0; i < ctls.count; i++) {
        NSDictionary *c = ctls[i];
        CGFloat cx = cw - rightPad - btnW - (ctls.count - 1 - i) * (btnW + btnGap);
        UILabel *lab = [[UILabel alloc] initWithFrame:CGRectMake(cx - 8, ctlTop, btnW + 16, 16)];
        lab.text = c[@"title"];
        lab.textAlignment = NSTextAlignmentCenter;
        lab.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        lab.textColor = [UIColor colorWithWhite:0.30 alpha:1.0];
        lab.userInteractionEnabled = NO;
        [card addSubview:lab];

        NSInteger tag = [c[@"tag"] integerValue];
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame = CGRectMake(cx, ctlTop + 22, btnW, btnW);
        btn.layer.cornerRadius = btnW / 2.0;
        btn.layer.cornerCurve = kCACornerCurveContinuous;
        btn.layer.borderWidth = 1.0;
        btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.80].CGColor;
        btn.clipsToBounds = NO;
        btn.tag = tag;
        /* 3.2.7: 顶部高光渐变, 让按钮看起来像真实拟态实体 */
        CAGradientLayer *hl = [CAGradientLayer layer];
        hl.frame = btn.bounds;
        hl.cornerRadius = btnW / 2.0;
        hl.colors = @[(id)[UIColor colorWithWhite:1.0 alpha:0.55].CGColor,
                      (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor];
        hl.startPoint = CGPointMake(0.25, 0.0);
        hl.endPoint = CGPointMake(0.75, 1.0);
        [btn.layer insertSublayer:hl atIndex:0];
        UIImage *img = [UIImage systemImageNamed:c[@"icon"]] ?: [UIImage systemImageNamed:@"power"];
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightSemibold];
        img = [img imageByApplyingSymbolConfiguration:cfg];
        [btn setImage:img forState:UIControlStateNormal];
        [btn addTarget:self action:@selector(diBannerToggleTap:) forControlEvents:UIControlEventTouchUpInside];
        [btn addTarget:self action:@selector(diBannerPressDown:) forControlEvents:UIControlEventTouchDown];
        [btn addTarget:self action:@selector(diBannerPressUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        btn.accessibilityLabel = c[@"title"];

        /* 3.3.2: 背发光 —— 与按钮同尺寸的实心圆, 藏在按钮背后, 用自身阴影透出贴边光晕 */
        UIView *glow = [[UIView alloc] initWithFrame:btn.frame];
        glow.tag = tag + 100;
        glow.backgroundColor = [UIColor clearColor];
        glow.layer.cornerCurve = kCACornerCurveContinuous;
        glow.layer.shadowOffset = CGSizeZero;
        glow.userInteractionEnabled = NO;
        glow.hidden = YES;
        [card addSubview:glow];

        [card addSubview:btn];

        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
        id pv = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)((NSString *)c[@"key"]), (__bridge CFStringRef)kDomain));
        BOOL on = pv ? [pv boolValue] : NO;
        [self diBannerApply:btn on:on];
    }
    return card;
}

- (void)diToolRowTap:(UIButton *)btn {
    NSString *act = (btn.tag == 9501) ? @"openMaterialDir" : @"openFrameDir";
    SEL sel = NSSelectorFromString(act);
    if (sel && [self respondsToSelector:sel]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
        [self performSelector:sel];
#pragma clang diagnostic pop
    }
}

- (void)diRebuildGrid {
    UIScrollView *sv = objc_getAssociatedObject(self, "diGridScroll");
    if (!sv) return;
    for (UIView *v in [sv.subviews copy]) [v removeFromSuperview];
    NSArray *items = [self diGridItems];
    objc_setAssociatedObject(self, "diGridItems", items, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CGFloat W = sv.bounds.size.width;
    if (W < 10) W = [UIScreen mainScreen].bounds.size.width;
    objc_setAssociatedObject(self, "diGridBuiltW", @(W), OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    UIView *banner = [self diMakeGridBannerWidth:W];
    [sv addSubview:banner];

    CGFloat margin = 16.0, gap = 12.0, ch = 112.0;
    NSInteger cols = 3;
    CGFloat cw = floor((W - margin * 2 - gap * (cols - 1)) / cols);
    CGFloat top = 152.0;
    for (NSUInteger i = 0; i < items.count; i++) {
        NSDictionary *it = items[i];
        NSInteger r = (NSInteger)(i / cols), c = (NSInteger)(i % cols);
        UIButton *card = [UIButton buttonWithType:UIButtonTypeCustom];
        card.frame = CGRectMake(margin + c * (cw + gap), top + r * (ch + gap), cw, ch);
        card.tag = (NSInteger)i;
        card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        card.layer.cornerRadius = 16;
        card.layer.cornerCurve = kCACornerCurveContinuous;
        card.clipsToBounds = YES;
        [card addTarget:self action:@selector(diGridCardTap:) forControlEvents:UIControlEventTouchUpInside];
        card.accessibilityLabel = it[@"title"];

        UIColor *color = it[@"color"];
        CGFloat side = 42;
        UIView *icoBg = [[UIView alloc] initWithFrame:CGRectMake((cw - side) / 2, 15, side, side)];
        icoBg.backgroundColor = [color colorWithAlphaComponent:0.16];
        icoBg.layer.cornerRadius = 12;
        icoBg.layer.cornerCurve = kCACornerCurveContinuous;
        icoBg.userInteractionEnabled = NO;
        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake((side - 22) / 2, (side - 22) / 2, 22, 22)];
        UIImage *img = [UIImage systemImageNamed:it[@"icon"]];
        if (!img) img = [UIImage systemImageNamed:@"square.grid.2x2.fill"];
        iv.image = img;
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.tintColor = color;
        [icoBg addSubview:iv];
        [card addSubview:icoBg];

        UILabel *lb = [[UILabel alloc] initWithFrame:CGRectMake(4, 15 + side + 9, cw - 8, 19)];
        lb.text = it[@"title"];
        lb.textAlignment = NSTextAlignmentCenter;
        lb.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        lb.textColor = [UIColor labelColor];
        lb.userInteractionEnabled = NO;
        [card addSubview:lb];
        [sv addSubview:card];
    }
    NSInteger rows = (NSInteger)((items.count + cols - 1) / cols);
    CGFloat gridBottom = top + rows * (ch + gap);

    /* 3.2.5: 工具分组 —— 普通列表样式(图三): 白色圆角卡片 2 行 + 底部目录说明 */
    CGFloat toolsTitleTop = gridBottom + 4;
    UILabel *toolsTitle = [[UILabel alloc] initWithFrame:CGRectMake(32, toolsTitleTop, W - 64, 18)];
    toolsTitle.text = @"工具";
    toolsTitle.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    toolsTitle.textColor = [UIColor secondaryLabelColor];
    [sv addSubview:toolsTitle];

    CGFloat rowH = 58.0, toolCardTop = toolsTitleTop + 24;
    UIView *toolCard = [[UIView alloc] initWithFrame:CGRectMake(margin, toolCardTop, W - margin * 2, rowH * 2)];
    toolCard.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    toolCard.layer.cornerRadius = 16;
    toolCard.layer.cornerCurve = kCACornerCurveContinuous;
    toolCard.clipsToBounds = YES;
    [sv addSubview:toolCard];

    NSArray *tools = @[
        @{@"title":@"跳转素材目录", @"icon":@"folder.fill",             @"tint":[UIColor systemGreenColor],  @"tag":@9501},
        @{@"title":@"跳转帧率目录", @"icon":@"folder.badge.gearshape",  @"tint":[UIColor systemOrangeColor], @"tag":@9502},
    ];
    for (NSUInteger i = 0; i < tools.count; i++) {
        NSDictionary *t = tools[i];
        UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
        row.frame = CGRectMake(0, i * rowH, toolCard.bounds.size.width, rowH);
        row.tag = [t[@"tag"] integerValue];
        [row addTarget:self action:@selector(diToolRowTap:) forControlEvents:UIControlEventTouchUpInside];
        UIColor *tint = t[@"tint"];
        UIView *ibg = [[UIView alloc] initWithFrame:CGRectMake(14, (rowH - 36) / 2.0, 36, 36)];
        ibg.backgroundColor = [tint colorWithAlphaComponent:0.16];
        ibg.layer.cornerRadius = 10;
        ibg.layer.cornerCurve = kCACornerCurveContinuous;
        ibg.userInteractionEnabled = NO;
        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake((36 - 20) / 2.0, (36 - 20) / 2.0, 20, 20)];
        iv.image = [UIImage systemImageNamed:t[@"icon"]] ?: [UIImage systemImageNamed:@"folder.fill"];
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.tintColor = tint;
        [ibg addSubview:iv];
        [row addSubview:ibg];
        UILabel *lb = [[UILabel alloc] initWithFrame:CGRectMake(62, 0, row.bounds.size.width - 74, rowH)];
        lb.text = t[@"title"];
        lb.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        lb.textColor = [UIColor labelColor];
        lb.userInteractionEnabled = NO;
        [row addSubview:lb];
        [toolCard addSubview:row];
        if (i > 0) {
            UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(62, i * rowH, toolCard.bounds.size.width - 62, 1.0 / MAX(1.0, [UIScreen mainScreen].scale))];
            sep.backgroundColor = [UIColor separatorColor];
            sep.userInteractionEnabled = NO;
            [toolCard addSubview:sep];
        }
    }

    CGFloat footTop = toolCardTop + rowH * 2 + 8;
    UILabel *dir1 = [[UILabel alloc] initWithFrame:CGRectMake(32, footTop, W - 64, 17)];
    dir1.text = @"视频素材目录：/var/mobile/灵动岛";
    dir1.font = [UIFont systemFontOfSize:10.5];
    dir1.textColor = [UIColor secondaryLabelColor];
    [sv addSubview:dir1];
    UILabel *dir2 = [[UILabel alloc] initWithFrame:CGRectMake(32, footTop + 18, W - 64, 17)];
    dir2.text = @"频谱帧率素材目录：/var/mobile/灵动岛/帧率素材";
    dir2.font = [UIFont systemFontOfSize:10.5];
    dir2.textColor = [UIColor secondaryLabelColor];
    [sv addSubview:dir2];

    /* 3.2.3: 九宫格底部版本号 —— 与原版列表底部一致(引用语 + 版本号) */
    CGFloat vTop = footTop + 18 + 17 + 22;
    UILabel *quote = [[UILabel alloc] initWithFrame:CGRectMake(16, vTop, W - 32, 22)];
    quote.text = @"敬过往，爱当下，向未来。--By独白";
    quote.textAlignment = NSTextAlignmentCenter;
    quote.font = [UIFont systemFontOfSize:12];
    quote.textColor = [UIColor secondaryLabelColor];
    [sv addSubview:quote];
    UILabel *ver = [[UILabel alloc] initWithFrame:CGRectMake(16, vTop + 24, W - 32, 22)];
    ver.text = [NSString stringWithFormat:@"漂流岛  v%@", DI_VERSION_STR];
    ver.textAlignment = NSTextAlignmentCenter;
    ver.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    ver.textColor = [UIColor tertiaryLabelColor];
    [sv addSubview:ver];

    sv.contentSize = CGSizeMake(W, vTop + 24 + 22 + 30);
}

- (void)diGridCardTap:(UIButton *)btn {
    NSArray *items = objc_getAssociatedObject(self, "diGridItems");
    NSInteger i = btn.tag;
    if (i < 0 || i >= (NSInteger)items.count) return;
    NSDictionary *it = items[(NSUInteger)i];
    NSString *kind = it[@"kind"] ?: @"page";
    @try {
        /* 3.2.3: 开关卡片 —— 翻转偏好 + 通知 Tweak + 更新卡片上的小开关 */
        if ([kind isEqualToString:@"switch"]) {
            NSString *key = it[@"key"];
            if (!key.length) return;
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            id pv = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
            BOOL now = pv ? ![pv boolValue] : ![it[@"def"] boolValue];
            CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)@(now), (__bridge CFStringRef)kDomain);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            postReload();
            for (UIView *v in btn.subviews) {
                if ([v isKindOfClass:[UISwitch class]]) ((UISwitch *)v).on = now;
            }
            diStep(@"[布局323] 开关 %@=%d", key, now);
            return;
        }
        /* 3.2.3: 按钮卡片 —— 调原版列表同款 action(跳转目录等) */
        if ([kind isEqualToString:@"action"]) {
            NSString *act = it[@"action"];
            SEL sel = act.length ? NSSelectorFromString(act) : NULL;
            if (sel && [self respondsToSelector:sel]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
                [self performSelector:sel];
#pragma clang diagnostic pop
            }
            return;
        }
        /* page: 跳转子页 */
        PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:it[@"title"] target:self
            set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
        [s setProperty:it[@"value"] forKey:@"diPageCls"];
        [self diOpenPage:s];
    } @catch (NSException *e) {
        diStep(@"[布局390] 卡片点击异常: %@ — %@", e.name, e.reason);
    }
}

@end

/* ===== 3.1.88: 灵动背景子页 =====
   星空背景/小岛素材/展开素材/录屏岛素材 四项各自独立成组(图二样式), 整段从原主页原样搬来:
   组名/键/action/stepSlider 一字未改 —— 继承 DIPrefsController 后 onStarStyle*、open*Grid、
   willDisplayCell 的素材名定位(靠组名)全部自动复用, 老设置照旧生效。 */
@implementation DILingdongBackgroundPage
/* ===== 3.2.11: 灵动岛增强面板入口 —— 必须放在 DILingdongBackgroundPage 里:
   3.6.0 把它们写进了 DILockScreenPage, 而按钮 specifier 的 target 是
   DILingdongBackgroundPage(self), 方法找不到 → 点击完全无反应(日志零输出)。
   现在挪到这里, 并保留全局窗口强引用兜底。 ===== */
static UIWindow *gEnhFxWin = nil;
static UIWindow *gEnhShadowWin = nil;

- (void)diOpenIslandFxColors:(PSSpecifier *)spec {
    @try {
        Class cls = NSClassFromString(@"DIColorPick");
        if (!cls) { diStep(@"边框配色: 组件缺失"); return; }
        UIViewController *vc = [[cls alloc] initWithNibName:nil bundle:nil];
        if ([vc respondsToSelector:@selector(setPrefKey:)])  [vc setValue:@"DIEnhColorA" forKey:@"prefKey"];
        if ([vc respondsToSelector:@selector(setPrefKeyB:)]) [vc setValue:@"DIEnhColorB" forKey:@"prefKeyB"];
        UIWindow *w = nil;
        diPushPanel(vc, @"边框颜色", &w);
        gEnhFxWin = w;
        diStep(@"边框配色: 面板已打开");
    } @catch (NSException *e) {
        diStep(@"边框配色失败: %@", e.reason ?: @"未知");
    }
}

- (void)diOpenEnhShadowColor:(PSSpecifier *)spec {
    @try {
        Class cls = NSClassFromString(@"DIColorPick");
        if (!cls) { diStep(@"发光配色: 组件缺失"); return; }
        UIViewController *vc = [[cls alloc] initWithNibName:nil bundle:nil];
        if ([vc respondsToSelector:@selector(setPrefKey:)])  [vc setValue:@"diEnhShadowHex" forKey:@"prefKey"];
        if ([vc respondsToSelector:@selector(setPrefKeyB:)]) [vc setValue:@"" forKey:@"prefKeyB"];
        UIWindow *w = nil;
        diPushPanel(vc, @"发光颜色", &w);
        gEnhShadowWin = w;
        diStep(@"发光配色: 面板已打开");
    } @catch (NSException *e) {
        diStep(@"发光配色失败: %@", e.reason ?: @"未知");
    }
}

/* 3.2.63: 彩色岛三色渐变取色盘 ——
   prefKey 写单键 colorIslandColors(逗号分隔的 3 个 HEX), prefKeyB 留空走 joined 分支;
   组件自带预设网格(点选即存)和自定义输入(起,中,终), 预览条实时画三色渐变。
   SpringBoard 侧 0.6s 星空巡检会检测签名变化自动重建, 无需注销。 */
static UIWindow *gColorIslandWin = nil;
- (void)diOpenColorIslandColors:(PSSpecifier *)spec {
    @try {
        Class cls = NSClassFromString(@"DIColorPick");
        if (!cls) { diStep(@"彩色岛配色: 组件缺失"); return; }
        UIViewController *vc = [[cls alloc] initWithNibName:nil bundle:nil];
        if ([vc respondsToSelector:@selector(setPrefKey:)])  [vc setValue:@"colorIslandColors" forKey:@"prefKey"];
        if ([vc respondsToSelector:@selector(setPrefKeyB:)]) [vc setValue:@"" forKey:@"prefKeyB"];
        /* 3.2.86: 标记彩色岛面板, 预设网格追加极光天空配色 */
        if ([vc respondsToSelector:@selector(setIsColorIsland:)]) [vc setValue:@YES forKey:@"isColorIsland"];
        UIWindow *w = nil;
        diPushPanel(vc, @"彩色岛颜色", &w);
        gColorIslandWin = w;
        diStep(@"彩色岛配色: 面板已打开");
    } @catch (NSException *e) {
        diStep(@"彩色岛配色失败: %@", e.reason ?: @"未知");
    }
}

- (NSArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *specs = [NSMutableArray array];
        #define DI_SUB(x) do { id _o = (x); if (_o) [specs addObject:_o]; } while (0)

        /* ---- 星空背景 ---- */
        DI_SUB([self groupSpec:@"星空背景" footer:@"点击款式切换，当前款打✓"]);
        DI_SUB([self switchSpec:@"星空背景显示" key:@"starBackgroundOn" def:@NO]);
        {
            NSInteger cur = [self starStyleValue];
            DI_SUB([self buttonSpec:(cur==1 ? @"✓ 吹散星空" : @"吹散星空") action:@selector(onStarStyleOne:)]);
            DI_SUB([self buttonSpec:(cur==2 ? @"✓ 繁星星空" : @"繁星星空") action:@selector(onStarStyleTwo:)]);
            DI_SUB([self buttonSpec:(cur==3 ? @"✓ 星空闪烁" : @"星空闪烁") action:@selector(onStarStyleThree:)]);
            DI_SUB([self buttonSpec:(cur==4 ? @"✓ 萤火微光" : @"萤火微光") action:@selector(onStarStyleFour:)]);
            DI_SUB([self buttonSpec:(cur==5 ? @"✓ 光尘流动" : @"光尘流动") action:@selector(onStarStyleFive:)]);
            /* 3.2.54: 新增粒子背景(移植 Particles); 3.2.55: 按用户要求删除云霞渐变~流星雨七款, 只留三款 */
            NSArray<NSString *> *pNames = @[@"黑色星空", @"星云漫游", @"旋涡星系"];
            for (NSUInteger i = 0; i < pNames.count; i++) {
                NSInteger st = (NSInteger)i + 6;
                PSSpecifier *sp = [self buttonSpec:(cur==st ? [@"✓ " stringByAppendingString:pNames[i]] : pNames[i])
                                            action:@selector(onParticleStyle:)];
                [sp setProperty:@(st) forKey:@"diParticleStyle"];
                DI_SUB(sp);
            }
        }

        /* ---- 3.2.64: 彩色岛(独立组, 与星空背景分开显示) ---- */
        DI_SUB([self groupSpec:@"彩色岛" footer:@"独立于星空背景，可单独开关；展开/收回逐帧跟随灵动岛"]);
        DI_SUB([self switchSpec:@"渐变底色" key:@"colorIslandOn" def:@YES]);
        DI_SUB([self switchSpec:@"流光特效" key:@"colorIslandFlow" def:@YES]);
        DI_SUB([self buttonSpec:@"彩色岛颜色" action:@selector(diOpenColorIslandColors:)]);

        /* ---- 灵动岛增强(3.2.11): 渐变边框 + 边框流光 + 背部发光(仅音乐岛) ---- */
        DI_SUB([self groupSpec:@"灵动颜色" footer:@"边框/背部发光仅作用于灵动岛本体"]);
        DI_SUB([self switchSpec:@"边框" key:@"diEnhOn" def:@NO]);
        DI_SUB([self buttonSpec:@"边框颜色" action:@selector(diOpenIslandFxColors:)]);
        DI_SUB([self stepSlider:@"边框粗细" key:@"diEnhBorderW" def:2 mn:0 mx:8]);
        DI_SUB([self switchSpec:@"边框流光" key:@"diEnhBorderFlow" def:@YES]);
        DI_SUB([self buttonSpec:[self borderFlowStyleTitle] action:@selector(diPickBorderFlowStyle:)]);
        DI_SUB([self switchSpec:@"全局显示" key:@"diEnhBorderGlobal" def:@YES]);
        DI_SUB([self groupSpec:@"背部发光" footer:@"仅在音乐岛出现时于岛背后投出光晕；角度 0°=右 90°=下 180°=左 270°=上；发光流光关闭时使用边框主色"]);
        DI_SUB([self switchSpec:@"背部发光" key:@"diEnhShadowOn" def:@NO]);
        DI_SUB([self stepSlider:@"发光角度" key:@"diEnhShadowAngle" def:90 mn:0 mx:360]);
        DI_SUB([self stepSlider:@"发光距离" key:@"diEnhShadowDist" def:12 mn:0 mx:40]);
        DI_SUB([self stepSlider:@"发光强度" key:@"diEnhShadowPower" def:70 mn:0 mx:100]);
        DI_SUB([self switchSpec:@"发光流光" key:@"diEnhShadowFlow" def:@NO]);
        DI_SUB([self switchSpec:@"呼吸动态" key:@"diEnhShadowBreath" def:@NO]);

        /* ---- 小岛素材 ---- */
        DI_SUB([self groupSpec:@"小岛素材" footer:nil]);
        DI_SUB([self switchSpec:@"小岛显示素材" key:@"smallOn" def:@YES]);
        DI_SUB([self buttonSpec:@"素材选择" action:@selector(openSmallGrid:)]);

        /* ---- 展开素材 ---- */
        DI_SUB([self groupSpec:@"展开素材" footer:nil]);
        DI_SUB([self switchSpec:@"展开显示素材" key:@"expandOn" def:@YES]);
        DI_SUB([self buttonSpec:@"素材选择" action:@selector(openExpandGrid:)]);

        /* ---- 录屏岛素材 ---- */
        DI_SUB([self groupSpec:@"录屏岛素材" footer:@"右侧独立小岛也使用此处选择的素材，不需要开启录屏。"]);
        DI_SUB([self switchSpec:@"启用录屏岛素材" key:@"recOn" def:@NO]);
        DI_SUB([self buttonSpec:@"素材选择" action:@selector(openRecGrid:)]);
        DI_SUB([self stepSlider:@"素材大小" key:@"recScale" def:100 mn:50 mx:200]);

        _specifiers = specs;
    }
    return _specifiers;
}
@end

/* 2.6.1: 歌词岛(2.2.45 原版) —— 合并页 = 上半左侧专辑 + 下半右侧音频 */
@interface DIMiniBaseController (DIWallpaperName)
- (id)readWallpaperName:(PSSpecifier *)sp;
@end
@implementation DIMiniBaseController
/* ===== 2.2.45 原版照搬: 歌词岛合并页自管基类 ===== */
- (NSInteger)diSliderRowForIndexPath:(NSIndexPath *)ip {
    NSArray *specs = self.specifiers;
    NSInteger sec = -1, swRow = -1;
    for (NSUInteger i = 0; i < specs.count; i++) {
        PSSpecifier *sp = specs[i];
        if (sp.cellType == PSGroupCell) { sec++; continue; }
        if (sec == ip.section) {
            if ([sp propertyForKey:@"range"]) {
                if (swRow < 0) return -1;
                NSInteger idx = ip.row - swRow - 1;
                if (idx >= 0 && idx <= 3) return idx;
                return -1;
            }
            if (sp.cellType == PSSwitchCell) swRow = ip.row;
        }
    }
    return -1;
}

- (double)numValueD:(NSString *)key def:(double)def {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
    return v ? [v doubleValue] : def;
}
/* 3.0.61: **这里才是设置页真正的步进**。
   律动特效页(DIFxPage : DIMiniBaseController)的每一行，最终都是本类的
   willDisplayCell: 里那个"单行盒子"(标题 − 滑杆 + 数值)画出来的，
   ± 走 diStep: / diSliderMoved: / diApplyValue:，三个都读 numStepForKey，
   而它以前是 `FPS ? 1.0 : 0.5` —— 所以 3.0.57~3.0.60 里无论怎么改
   diStepOf / diStepForKeyOverride(那套是给另一个两行渲染器用的)，
   "粒子大小"永远还是 0.5 一档。现在按 key 精确给步进。 */
- (double)numStepForKey:(NSString *)key {
    if (![key isKindOfClass:NSString.class] || !key.length) return 0.5;
    key = diFxBaseKey(key);   /* 3.0.67: 尺寸键剥 @后缀再比, 不然 0.1 步进全部回落 0.5 */
    if ([key containsString:@"FPS"]) return 1.0;
    /* 粒子 / 专辑律动：一律 0.1 一档(用户反复强调: 1 为基准, ± 都是 0.1) */
    if ([key isEqualToString:@"AlbumParticleSize"]) return 0.1;
    if ([key isEqualToString:@"AlbumParticleStrength"]) return 0.1;
    if ([key isEqualToString:@"RhythmParticleAlpha"]) return 0.1;
    if ([key isEqualToString:@"AlbumBeatScale"]) return 0.1;
    /* 3.0.91: 岛特效页(专辑律动 / 律动粒子)也是 DIMiniBaseController 画的,
       ± 走的就是本方法 —— 之前没列这几个键, 于是回落 0.5: "1 一按就 1.5"。
       这里补上, 和播放器那几行完全一样(0.1 一档)。 */
    if ([key isEqualToString:@"IslandDotSize"]) return 0.1;
    if ([key isEqualToString:@"IslandDotStrength"]) return 0.1;
    if ([key isEqualToString:@"IslandDotAlpha"]) return 0.1;
    if ([key isEqualToString:@"IslandBeatScale"]) return 0.1;
    /* 计数类给 1，避免出现 30.5 根频谱条 */
    if ([key containsString:@"Count"] || [key isEqualToString:@"AlbumBarsCount"]) return 1.0;
    return 0.5;
}
- (id)readSmallAnimName:(PSSpecifier *)sp { return [self folderNameForKey:@"smallAnimFolder"]; }
- (id)readAudioAnimName:(PSSpecifier *)sp { return [self folderNameForKey:@"miniAudioFolder"]; }
/* 2.6.10: 专辑遮罩素材摘要(独立页选完后主页面显示当前项) */
- (id)readAlbumMaskName:(PSSpecifier *)sp {
    NSString *cur = readPrefString(kDIAlbumMaskKey);
    if ([cur isEqualToString:@"__none__"]) return @"不遮罩";
    NSArray<NSString *> *list = DIMaskListAssets();
    if (!list.count) return @"(目录无 png)";
    if (cur.length && [list containsObject:cur]) return cur;
    return [NSString stringWithFormat:@"%@（默认）", list.firstObject];
}

- (id)readMaskAnimName:(PSSpecifier *)sp {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("maskAnimFolder"), (__bridge CFStringRef)kDomain));
    NSString *name = ([v isKindOfClass:NSString.class] && [(NSString *)v length]) ? v : nil;
    if (name) {
        BOOL isDir = NO;
        NSString *p = [kMaskDir stringByAppendingPathComponent:name];
        if ([[NSFileManager defaultManager] fileExistsAtPath:p isDirectory:&isDir] && isDir) return name;
    }
    return @"未选择";
}
/* 2.6.3: 遮罩/旋转用带小数的滑杆行(range + 自定义渲染已支持 0.5 步进) */
- (PSSpecifier *)numSliderD:(NSString *)label key:(NSString *)key def:(double)def mn:(double)mn mx:(double)mx {
    PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:label
        target:self set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:)
        detail:nil cell:PSSliderCell edit:nil];
    [sp setProperty:key forKey:@"key"];
    [sp setProperty:kDomain forKey:@"defaults"];
    [sp setProperty:@(def) forKey:@"default"];
    [sp setProperty:@(mn) forKey:@"min"];
    [sp setProperty:@(mx) forKey:@"max"];
    [sp setProperty:@{ @"min": @(mn), @"max": @(mx), @"label": label } forKey:@"range"];
    /* 3.0.89: 这批 key 需要小数步进(粒子大小 0.1 / 幅度 0.05)。
       以前只有 npSlider 那条链路带步进, 岛特效走的是本方法 → 系统把它量化成
       0.5 一档(用户: "增加减少 0.1, 你又是 0.5 递增的")。 */
    double stp = diStepForKeyOverride(key);
    if (stp > 0.0) [sp setProperty:@(stp) forKey:@"diStep"];
    return sp;
}
- (NSString *)folderNameForKey:(NSString *)key {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
    NSString *name = ([v isKindOfClass:NSString.class] && [(NSString *)v length]) ? v : nil;
    if (name) {
        BOOL isDir = NO;
        NSString *p = [kFrameDir stringByAppendingPathComponent:name];
        if ([[NSFileManager defaultManager] fileExistsAtPath:p isDirectory:&isDir] && isDir) return name;
    }
    return @"默认(全部帧)";
}
- (NSString *)numFormat:(double)v {
    return (fabs(v - round(v)) < 0.01) ? [NSString stringWithFormat:@"%d", (int)round(v)] : [NSString stringWithFormat:@"%.1f", v];
}
- (id)readPreferenceValue:(PSSpecifier *)spec {
    NSString *key = [spec propertyForKey:@"key"];
    if (!key) return nil;
    /* 3.0.66: 尺寸键(带 @)读不到时回落原键 */
    id v = diFxReadSized(key);
    if (v && ![v isKindOfClass:NSString.class] && ![v isKindOfClass:NSNumber.class]) v = nil;
    return v ?: [spec propertyForKey:@"default"];
}
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)spec {
    NSString *key = [spec propertyForKey:@"key"];
    if (!key.length) return;
    /* 3.0.90: 落盘前按步进吸附。
       以前只在自绘滑杆里吸附, 只要那次拖动走了系统的滑杆路径(或旧值本来就是
       0.5 的整数倍), 存进去的就是 1 / 1.5 —— 用户看到的就是"1 一下跳到 1.5"。
       这里统一按 diStepForKeyOverride 收口: 0.1 的键永远不会存出 1.45 这种值。 */
    {
        double stp = diStepForKeyOverride(key);
        if (stp > 0.0 && [value respondsToSelector:@selector(doubleValue)]) {
            double v = [value doubleValue];
            double mn = [[spec propertyForKey:@"min"] doubleValue];
            double mx = [[spec propertyForKey:@"max"] doubleValue];
            if ([spec propertyForKey:@"min"] && v < mn) v = mn;
            if ([spec propertyForKey:@"max"] && v > mx) v = mx;
            v = round(v / stp) * stp;
            value = @(round(v * 1000.0) / 1000.0);
        }
    }
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, (__bridge CFStringRef)kDomain);
    /* 2.8.93: 拖滑杆时这里每秒被调几十次 —— 以前每次都 synchronize + 直发通知,
       写盘互锁 + SpringBoard 全量刷新叠在一起, 拖快就崩。SetAppValue 本身已经
       递给 cfprefsd, 不需要每条都 fsync; 通知交给 postReload 合并。 */
    postReload();
}
- (PSSpecifier *)groupSpec:(NSString *)header footer:(NSString *)footer {
    PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:header target:nil
        set:NULL get:NULL detail:nil cell:PSGroupCell edit:nil];
    if (footer) [sp setProperty:footer forKey:@"footerText"];
    return sp;
}
- (PSSpecifier *)switchSpec:(NSString *)name key:(NSString *)key def:(id)def {
    PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:name target:self
        set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:)
        detail:nil cell:PSSwitchCell edit:nil];
    [sp setProperty:key forKey:@"key"];
    [sp setProperty:kDomain forKey:@"defaults"];
    [sp setProperty:def forKey:@"default"];
    return sp;
}
- (PSSpecifier *)buttonSpec:(NSString *)name action:(SEL)sel {
    PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:name target:self
        set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
    [sp setButtonAction:sel];
    return sp;
}
/* 2.8.87: 二级页入口(展开定义) —— 与主页那几个入口同一形态 */
- (PSSpecifier *)linkSpec:(NSString *)name detail:(Class)cls {
    return [PSSpecifier preferenceSpecifierNamed:name target:self
        set:NULL get:NULL detail:cls cell:PSLinkCell edit:nil];
}
- (PSSpecifier *)numSlider:(NSString *)label key:(NSString *)key def:(int)def mn:(int)mn mx:(int)mx {
    double v = [self numValueD:key def:def];
    if (v < mn) v = mn; if (v > mx) v = mx;
    PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:label
        target:self set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:)
        detail:nil cell:PSSliderCell edit:nil];
    [sp setProperty:key forKey:@"key"];
    [sp setProperty:kDomain forKey:@"defaults"];
    [sp setProperty:@(def) forKey:@"default"];
    [sp setProperty:@(mn) forKey:@"min"];
    [sp setProperty:@(mx) forKey:@"max"];
    [sp setProperty:@{ @"min": @(mn), @"max": @(mx), @"label": label } forKey:@"range"];
    return sp;
}
- (void)reloadSpecifiers { _specifiers = nil; [super reloadSpecifiers]; }


- (NSArray *)specifiers {
    if (!_specifiers) _specifiers = [[self buildSpecifiers] mutableCopy];
    return _specifiers;
}
- (NSArray *)buildSpecifiers { return @[]; }

- (void)diWrite:(NSString *)key value:(double)v {
    if (!key.length) return;
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)@(v), (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    postReload();
}
- (void)diApplyValue:(double)v forBox:(UIView *)box syncSlider:(BOOL)sync {
    double mn = [objc_getAssociatedObject(box, "mn") doubleValue];
    double mx = [objc_getAssociatedObject(box, "mx") doubleValue];
    NSString *key = objc_getAssociatedObject(box, "key");
    double st = [self numStepForKey:key];
    v = round(v / st) * st;
    v = round(v * 1000.0) / 1000.0;      /* 3.0.61: 0.1 步进会留 1.2000000000000002 */
    if (v < mn) v = mn; if (v > mx) v = mx;
    [self diWrite:key value:v];
    UISlider *sl = objc_getAssociatedObject(box, "slider");
    UILabel *vl = objc_getAssociatedObject(box, "val");
    if (sync && sl && fabs(round(sl.value / st) * st - v) > 0.01) sl.value = v;
    vl.text = [self numFormat:v];
}
- (void)diSliderMoved:(UISlider *)sl {
    UIView *box = sl.superview;
    NSString *key = objc_getAssociatedObject(box, "key");
    double st = [self numStepForKey:key];
    double v = round(sl.value / st) * st;
    sl.value = v;
    [self diApplyValue:v forBox:box syncSlider:NO];
}
- (void)diStep:(UIButton *)btn {
    UIView *box = btn.superview;
    UISlider *sl = objc_getAssociatedObject(box, "slider");
    NSString *key = objc_getAssociatedObject(box, "key");
    double st = [self numStepForKey:key];
    double v = round(sl.value / st) * st + (btn.tag == 1 ? st : -st);
    [self diApplyValue:v forBox:box syncSlider:YES];
}
- (void)diTapValue:(UITapGestureRecognizer *)tap {
    UIView *box = tap.view.superview;
    UILabel *vl = objc_getAssociatedObject(box, "val");
    NSString *label = objc_getAssociatedObject(box, "label");
    int mn = [objc_getAssociatedObject(box, "mn") intValue];
    int mx = [objc_getAssociatedObject(box, "mx") intValue];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:label
        message:[NSString stringWithFormat:@"范围 %d ~ %d", mn, mx]
        preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = vl.text;
        tf.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
        tf.textAlignment = NSTextAlignmentCenter;
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIView *wbox = box;
    __weak UIViewController *wself = self;
    [a addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *act) {
        UIView *bb = wbox; UIViewController *ss = wself;
        if (!bb || !ss) return;
        double v = [a.textFields.firstObject.text doubleValue];
        [(DIMiniBaseController *)ss diApplyValue:v forBox:bb syncSlider:YES];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    @try {
        @try { [super tableView:tableView willDisplayCell:cell forRowAtIndexPath:indexPath]; } @catch (__unused NSException *e) {}
        PSSpecifier *sp = nil;
        SEL selFP = NSSelectorFromString(@"specifierForIndexPath:");
        if ([self respondsToSelector:selFP]) {
            @try {
                id (*fp)(id, SEL, id) = (id (*)(id, SEL, id))objc_msgSend;
                sp = fp(self, selFP, indexPath);
            } @catch (__unused NSException *e) { sp = nil; }
        }
        if (!sp) {
            __block NSInteger cursor = 0; NSInteger target = indexPath.section;
            NSArray *all = self.specifiers;
            NSInteger sec = -1;
            for (NSUInteger i = 0; i < all.count; i++) {
                PSSpecifier *x = all[i];
                if (x.cellType == PSGroupCell) { sec++; cursor = 0; continue; }
                if (sec == target) {
                    if (cursor == indexPath.row) { sp = x; break; }
                    cursor++;
                }
            }
        }
        if (!sp) return;
        /* 2.6.30: 字体颜色行右侧渐变预览条 (子页复用主页同一套画法) */
        if ([[sp propertyForKey:@"diKind"] isEqualToString:@"gradient"]) {
            @try {
                UIView *bar = objc_getAssociatedObject(cell, "diGradBar");
                if (!bar) {
                    bar = [[UIView alloc] initWithFrame:CGRectZero];
                    bar.userInteractionEnabled = NO;
                    bar.layer.cornerRadius = 10;
                    bar.layer.masksToBounds = YES;
                    bar.layer.borderWidth = 1;
                    bar.layer.borderColor = [UIColor separatorColor].CGColor;
                    CAGradientLayer *gl = [CAGradientLayer layer];
                    gl.startPoint = CGPointMake(0, 0.5);
                    gl.endPoint = CGPointMake(1, 0.5);
                    [bar.layer addSublayer:gl];
                    objc_setAssociatedObject(bar, "gl", gl, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    [cell.contentView addSubview:bar];
                    objc_setAssociatedObject(cell, "diGradBar", bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                CGFloat cw = cell.contentView.bounds.size.width;
                CGFloat ch = cell.contentView.bounds.size.height;
                if (cw < 10) cw = 320;
                if (ch < 10) ch = 44;
                CGFloat bw = MIN(150.0, cw * 0.42);
                bar.frame = CGRectMake(cw - bw - 22, (ch - 24) / 2, bw, 24);
                CAGradientLayer *gl = objc_getAssociatedObject(bar, "gl");
                gl.frame = bar.bounds;
                NSArray *cs = diReadColors();
                NSMutableArray *cols = [NSMutableArray array];
                for (NSString *h in cs) {
                    UIColor *c = diColorFromHexStr(h, [UIColor whiteColor]);
                    [cols addObject:(id)c.CGColor];
                }
                if (cols.count == 0) [cols addObject:(id)[UIColor whiteColor].CGColor];
                if (cols.count == 1) [cols addObject:cols.firstObject];
                gl.colors = cols;
                cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            } @catch (__unused NSException *e) {}
            return;
        }
        NSDictionary *range0 = [sp propertyForKey:@"range"];
        if (!range0) {
            /* 素材名称行: 右侧显示当前文件夹名 */
            @try {
                NSString *nk = [sp propertyForKey:@"nameKey"];
                if (nk) {
                    NSString *nm = ([nk isEqualToString:@"wpLightAsset"] || [nk isEqualToString:@"wpDarkAsset"])
                        ? [self readWallpaperName:sp] : [self folderNameForKey:nk];
                    if ([cell respondsToSelector:@selector(setValue:)])
                        ((void (*)(id, SEL, id))objc_msgSend)(cell, @selector(setValue:), nm);
                    if ([cell respondsToSelector:@selector(valueLabel)]) {
                        UILabel *vl2 = ((id (*)(id, SEL))objc_msgSend)(cell, @selector(valueLabel));
                        if (vl2) { vl2.text = nm; vl2.textColor = [UIColor secondaryLabelColor]; }
                    }
                    if (cell.detailTextLabel) cell.detailTextLabel.text = nm;
                }
            } @catch (__unused NSException *e) {}
            return;
        }
        NSDictionary *range = range0;
        NSString *key = [sp propertyForKey:@"key"];
        NSString *label = range[@"label"] ?: sp.name;
        double mn = [range[@"min"] doubleValue], mx = [range[@"max"] doubleValue];
        double v = [self numValueD:key def:[[sp propertyForKey:@"default"] doubleValue]];
        double st = [self numStepForKey:key];
        v = round(v / st) * st;
        if (v < mn) v = mn; if (v > mx) v = mx;

        for (UIView *sv in cell.contentView.subviews) if ([sv isKindOfClass:UISlider.class]) sv.hidden = YES;
        for (UIView *sv in cell.subviews) if ([sv isKindOfClass:UISlider.class]) sv.hidden = YES;
        cell.textLabel.text = @"";
        cell.detailTextLabel.text = @"";

        CGFloat cw = cell.contentView.bounds.size.width, ch = cell.contentView.bounds.size.height;
        if (cw < 10) cw = tableView.bounds.size.width - 20;
        if (ch < 10) ch = 44;
        UIView *box = objc_getAssociatedObject(cell, "diMiniBox");
        if (!box) {
            box = [[UIView alloc] initWithFrame:CGRectMake(0, 0, cw, ch)];
            box.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            box.backgroundColor = [UIColor clearColor];
            UIButton *minus = [UIButton buttonWithType:UIButtonTypeSystem];
            [minus setTitle:@"-" forState:UIControlStateNormal];
            minus.titleLabel.font = [UIFont systemFontOfSize:24 weight:UIFontWeightMedium];
            minus.tag = 0;
            [minus addTarget:self action:@selector(diStep:) forControlEvents:UIControlEventTouchUpInside];
            UISlider *sl = [UISlider new];
            sl.minimumTrackTintColor = [UIColor systemBlueColor];
            [sl addTarget:self action:@selector(diSliderMoved:) forControlEvents:UIControlEventValueChanged];
            UIButton *plus = [UIButton buttonWithType:UIButtonTypeSystem];
            [plus setTitle:@"+" forState:UIControlStateNormal];
            plus.titleLabel.font = [UIFont systemFontOfSize:24 weight:UIFontWeightMedium];
            plus.tag = 1;
            [plus addTarget:self action:@selector(diStep:) forControlEvents:UIControlEventTouchUpInside];
            UILabel *vl = [UILabel new];
            vl.font = [UIFont monospacedDigitSystemFontOfSize:16 weight:UIFontWeightRegular];
            vl.textAlignment = NSTextAlignmentRight;
            vl.textColor = [UIColor systemBlueColor];
            vl.userInteractionEnabled = YES;
            [vl addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(diTapValue:)]];
            UILabel *tl = [UILabel new];
            tl.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
            [box addSubview:tl]; [box addSubview:minus]; [box addSubview:sl]; [box addSubview:plus]; [box addSubview:vl];
            [cell.contentView addSubview:box];
            objc_setAssociatedObject(cell, "diMiniBox", box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(box, "title", tl, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(box, "slider", sl, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(box, "val", vl, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(box, "minus", minus, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(box, "plus", plus, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        objc_setAssociatedObject(box, "key", key, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(box, "label", label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(box, "mn", @(mn), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(box, "mx", @(mx), OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        box.frame = CGRectMake(0, 0, cw, ch);
        UILabel *tl = objc_getAssociatedObject(box, "title");
        UIButton *minus = objc_getAssociatedObject(box, "minus");
        UIButton *plus = objc_getAssociatedObject(box, "plus");
        UISlider *sl = objc_getAssociatedObject(box, "slider");
        UILabel *vl = objc_getAssociatedObject(box, "val");
        CGFloat pad = 12, tw = 88, bw = 30, vw = 46;
        tl.text = label;
        tl.textAlignment = NSTextAlignmentLeft;
        tl.numberOfLines = 1;
        tl.adjustsFontSizeToFitWidth = YES;
        tl.minimumScaleFactor = 0.7;
        tl.frame = CGRectMake(pad, 0, tw, ch);
        minus.frame = CGRectMake(pad + tw - 4, 0, bw, ch);
        plus.frame = CGRectMake(cw - pad - vw - bw, 0, bw, ch);
        sl.frame = CGRectMake(pad + tw + bw - 6, (ch - 31) / 2, cw - (pad + tw + bw - 6) - (pad + vw + bw) + 4, 31);
        vl.frame = CGRectMake(cw - pad - vw, 0, vw, ch);
        sl.minimumValue = mn; sl.maximumValue = mx;
        if (fabs(sl.value - v) > 0.01) sl.value = v;
        vl.text = [self numFormat:v];
        box.hidden = NO;
        return;
    } @catch (__unused NSException *e) {}
}
@end

/* 2.6.10: 专辑遮罩素材选择页 —— 独立 PSListController, 不继承主控制器。
 */
@interface DIMaskPicker : PSListController
- (NSString *)maskKey;       /* 读写的偏好键 */
- (NSString *)pickerTitle;   /* 页面标题 */
@end

/* 2.7.0: 壁纸素材选择页 —— 与遮罩页同构, 只是扫描目录和写入的键不同 */
/* 2.7.4: 用户明确要求"跟小岛素材那样一样的效果" —— 点"浅色/深色"一句话进平铺网格,
   不能再有"外壳页 + 按钮 + 自动 push"的两段式(那样会先进一个列表页再弹一层, 很难用)。
   做法: 把平铺网格直接做进 PSListController 的 tableHeaderView(高度 = 整屏),
   点进来即是一屏网格, 右上角"相册导入", 长按删除, 点一下即选中 —— 与岛素材页操作完全一致。
   仍然继承 PSListController(DI 的素材页都是这个形态, 从未崩过), 只是不渲染任何 specifier。 */
@interface DIWallpaperPicker : PSListController <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
@property (nonatomic, strong) UICollectionView *grid;
@property (nonatomic, copy) NSString *prefKey;
@property (nonatomic, assign) BOOL isDark;
@end
@interface DIWallpaperPickerDark : DIWallpaperPicker @end

@implementation DIMaskPicker
- (NSString *)maskKey { return kDIAlbumMaskKey; }
- (NSString *)pickerTitle { return @"专辑遮罩素材"; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [self pickerTitle];
    /* 进页就保证目录存在, 方便用户直接往里面丢 png(不用先手动建目录) */
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL d = NO;
    if (![fm fileExistsAtPath:kDIMaskRoot isDirectory:&d] || !d) {
        [fm createDirectoryAtPath:kDIMaskRoot withIntermediateDirectories:YES
                       attributes:@{NSFilePosixPermissions: @0777} error:NULL];
    }
}

- (NSArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *specs = [NSMutableArray array];
        NSArray<NSString *> *list = DIMaskListAssets();
        NSString *cur = readPrefString([self maskKey]);

        PSSpecifier *none = [PSSpecifier preferenceSpecifierNamed:@"不遮罩（关闭遮罩）"
                                                           target:self set:nil get:@selector(currentValueForSpecifier:)
                                                           detail:nil cell:PSListItemCell edit:nil];
        [none setProperty:@"__none__" forKey:@"diKey"];
        [none setProperty:[NSNumber numberWithBool:[cur isEqualToString:@"__none__"]] forKey:@"diChecked"];
        [specs addObject:none];

        if (!list.count) {
            PSSpecifier *empty = [PSSpecifier preferenceSpecifierNamed:@"（目录里还没有 png 素材）"
                                                                target:nil set:nil get:nil detail:nil
                                                                cell:PSListItemCell edit:nil];
            [empty setProperty:@"把 png 放进 /var/mobile/灵动岛/遮罩素材 即可, 无需重编译" forKey:@"footerText"];
            [specs addObject:empty];
        } else {
            NSString *eff = cur.length ? cur : list.firstObject;
            for (NSString *rel in list) {
                PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:rel
                                                                 target:self set:nil get:@selector(currentValueForSpecifier:)
                                                                 detail:nil cell:PSListItemCell edit:nil];
                [sp setProperty:rel forKey:@"diKey"];
                [sp setProperty:[NSNumber numberWithBool:[rel isEqualToString:eff]] forKey:@"diChecked"];
                [specs addObject:sp];
            }
        }
        _specifiers = specs;
    }
    return _specifiers;
}

- (id)currentValueForSpecifier:(PSSpecifier *)spec {
    return nil;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    PSSpecifier *sp = [self specifierAtIndexPath:ip];
    NSString *key = [sp propertyForKey:@"diKey"];
    if (key) {
        writePrefString(key, [self maskKey]);
        /* 让悬浮岛立刻刷新 */
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFSTR("com.abgg332.driftisland/prefsChanged"), NULL, NULL, YES);
        [tv deselectRowAtIndexPath:ip animated:YES];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self reloadSpecifiers];
        });
    }
}

/* 选中项打勾 */
- (void)tableView:(UITableView *)tv willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)ip {
    PSSpecifier *sp = [self specifierAtIndexPath:ip];
    BOOL on = [[sp propertyForKey:@"diChecked"] boolValue];
    cell.accessoryType = on ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)section {
    return @"点选即生效（无需重启）";
}
@end

/* 3.0.40: 播放器遮罩的素材选择页 —— 与岛上那个完全同构, 只是写不同的键
   (PlayerMaskAsset), 所以两处各选各的, 互不覆盖。 */
@interface DIPlayerMaskPicker : DIMaskPicker @end
@implementation DIPlayerMaskPicker
- (NSString *)maskKey { return kDIPlayerMaskKey; }
- (NSString *)pickerTitle { return @"播放器遮罩素材"; }
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    PSSpecifier *sp=[self specifierAtIndexPath:ip];NSString *asset=[sp propertyForKey:@"diKey"];
    [super tableView:tv didSelectRowAtIndexPath:ip];
    if(!asset.length)return;
    CFPreferencesSetAppValue(CFSTR("PlayerMaskPreset"),(__bridge CFPropertyListRef)@0,(__bridge CFStringRef)kDomain);
    CFPreferencesSetAppValue((__bridge CFStringRef)kDIPlayerMaskOnKey,[asset isEqualToString:@"__none__"]?kCFBooleanFalse:kCFBooleanTrue,(__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);postReload();diPostFxTune();
    diStep(@"[遮罩319] 自定义素材=%@ 开=%d",asset,![asset isEqualToString:@"__none__"]);
}
@end

/* 2.7.0: 壁纸素材选择页 —— 与遮罩页同构, 只是扫描目录和写入的键不同 */
@implementation DIWallpaperPicker
/* 2.7.4: 选中哪一套由 specifier 的 nameKey 决定(detail: 会把 specifier 传进来) */
/* 2.7.6: 让它真正是一个"系统二级页" —— 系统才给左滑返回、才有"‹ 上一级"的自动返回按钮。
   上一版把导航栏藏了、自己塞了个 UICollectionView 当 tableHeaderView, 看起来像二级页,
   但实际上退出只能点按钮(用户说的"不是正确的二进页")。
   现在: 导航栏正常显示(title = 浅色/深色背景, 左上角自动是"‹ 设置/控制中心"),
   网格照旧铺满, 不再自己造返回按钮。 */
- (void)viewDidLoad {
    [super viewDidLoad];
    self.isDark = [self isKindOfClass:[DIWallpaperPickerDark class]];
    self.prefKey = self.isDark ? @"wpDarkAsset" : @"wpLightAsset";
    self.title = self.isDark ? @"深色素材" : @"浅色素材";
    self.navigationController.navigationBar.hidden = NO;
    self.navigationController.interactivePopGestureRecognizer.enabled = YES;

    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL d = NO;
    if (![fm fileExistsAtPath:kDIWallpaperRoot isDirectory:&d] || !d)
        [fm createDirectoryAtPath:kDIWallpaperRoot withIntermediateDirectories:YES
                       attributes:@{NSFilePosixPermissions: @0777} error:NULL];
    /* 2.7.32: 只建总目录, 不再建 浅色/深色 子目录 */
    d = NO;
    if (![fm fileExistsAtPath:kDIWallpaperRoot isDirectory:&d] || !d)
        [fm createDirectoryAtPath:kDIWallpaperRoot withIntermediateDirectories:YES
                       attributes:@{NSFilePosixPermissions: @0777} error:NULL];

    UICollectionViewFlowLayout *fl = [UICollectionViewFlowLayout new];
    CGFloat w = [UIScreen mainScreen].bounds.size.width;
    CGFloat iw = (w - 16 * 2 - 12) / 3.0;
    fl.itemSize = CGSizeMake(iw, iw * 0.72 + 20);
    fl.minimumInteritemSpacing = 6;
    fl.minimumLineSpacing = 14;
    fl.sectionInset = UIEdgeInsetsMake(14, 16, 24, 16);
    UICollectionView *cv = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, w, 100)
                                               collectionViewLayout:fl];
    cv.backgroundColor = DI_PAGE_BG;
    cv.dataSource = self;
    cv.delegate = self;
    cv.alwaysBounceVertical = YES;
    [cv registerClass:[DIPreviewCell class] forCellWithReuseIdentifier:@"cell"];
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc]
        initWithTarget:self action:@selector(longPressDelete:)];
    [cv addGestureRecognizer:lp];
    self.grid = cv;

    /* 表格只当容器: 网格铺满整个 tableHeaderView, 底下不留空 specifier */
    self.table.tableHeaderView = cv;
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.backgroundColor = DI_PAGE_BG;

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"相册导入" style:UIBarButtonItemStylePlain
        target:self action:@selector(importFromAlbum)];
}

/* 不生成任何行 —— 整个页面就是那一屏网格 */
- (NSArray *)specifiers {
    if (!_specifiers) _specifiers = (NSMutableArray *)[NSArray array];
    return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    CGSize bs = self.table.bounds.size;
    if (bs.height > 1 && !CGSizeEqualToSize(self.grid.frame.size, bs)) {
        self.grid.frame = CGRectMake(0, 0, bs.width, bs.height);
        self.table.tableHeaderView = self.grid;   /* 重新赋值才会重算 header 高度 */
    }
    [self.grid reloadData];
}

- (NSArray<NSString *> *)files { return diWallpaperFiles(); }   /* 2.7.32: 深浅合一套, 列目录下全部素材 */
- (NSString *)curValue { return readPrefString(self.prefKey); }

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)section {
    return (NSInteger)[self files].count;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    DIPreviewCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"cell" forIndexPath:ip];
    NSArray<NSString *> *fs = [self files];
    if (ip.item >= (NSInteger)fs.count) return cell;
    NSString *name = fs[ip.item];
    NSString *cur = [self curValue];
    BOOL sel = ([cur isKindOfClass:NSString.class] && [cur isEqualToString:name]);
    cell.lb.text = name;
    cell.lb.textColor = sel ? [UIColor systemBlueColor] : [UIColor secondaryLabelColor];
    cell.iv.layer.borderWidth = sel ? 2 : 0;
    cell.iv.layer.borderColor = [UIColor systemBlueColor].CGColor;

    NSString *absPath = [kDIWallpaperRoot stringByAppendingPathComponent:name];
    UIImage *thumb = [diThumbCache() objectForKey:absPath];
    if (thumb) { cell.iv.image = thumb; return cell; }
    cell.iv.image = nil;
    __weak DIPreviewCell *wc = cell;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        UIImage *ui = nil;
        if (diWallpaperIsVideoName(name)) {
            AVURLAsset *a = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:absPath] options:nil];
            AVAssetImageGenerator *gen = [AVAssetImageGenerator assetImageGeneratorWithAsset:a];
            gen.appliesPreferredTrackTransform = YES;
            gen.maximumSize = CGSizeMake(360, 360);
            CGImageRef cg = [gen copyCGImageAtTime:CMTimeMake(5, 10) actualTime:NULL error:NULL];
            if (cg) { ui = [UIImage imageWithCGImage:cg]; CGImageRelease(cg); }
        } else {
            CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:absPath], NULL);
            if (src) {
                NSDictionary *opts = @{(__bridge id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                                       (__bridge id)kCGImageSourceThumbnailMaxPixelSize: @360,
                                       (__bridge id)kCGImageSourceCreateThumbnailWithTransform: @YES};
                CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
                if (cg) { ui = [UIImage imageWithCGImage:cg]; CGImageRelease(cg); }
                CFRelease(src);
            }
        }
        if (ui) [diThumbCache() setObject:ui forKey:absPath];
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([wc.lb.text isEqualToString:name]) wc.iv.image = ui;
        });
    });
    return cell;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    NSArray<NSString *> *fs = [self files];
    if (ip.item >= (NSInteger)fs.count) return;
    NSString *name = fs[ip.item];
    CFPreferencesSetAppValue((__bridge CFStringRef)self.prefKey,
                             (__bridge CFPropertyListRef)name, (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR("com.abgg332.driftisland/prefsChanged"), NULL, NULL, YES);
    [cv reloadData];
}

- (void)longPressDelete:(UILongPressGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateBegan) return;
    CGPoint p = [gr locationInView:self.grid];
    NSIndexPath *ip = [self.grid indexPathForItemAtPoint:p];
    NSArray<NSString *> *fs = [self files];
    if (!ip || ip.item >= (NSInteger)fs.count) return;
    NSString *name = fs[ip.item];
    NSString *path = [kDIWallpaperRoot stringByAppendingPathComponent:name];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"删除素材"
        message:[NSString stringWithFormat:@"确定删除 \"%@\" 吗?\n此操作不可恢复", name]
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *act) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
        if ([[self curValue] isEqualToString:name]) {
            CFPreferencesSetAppValue((__bridge CFStringRef)self.prefKey,
                                     (__bridge CFPropertyListRef)@"" , (__bridge CFStringRef)kDomain);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                CFSTR("com.abgg332.driftisland/prefsChanged"), NULL, NULL, YES);
        }
        [self.grid reloadData];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)importFromAlbum {
    DIAlbumImporter *imp = [DIAlbumImporter new];
    imp.grid = self.grid;
    imp.dir = kDIWallpaperRoot;   /* 2.7.32: 导入直接进总目录 */
    imp.allowImage = YES;
    [imp openPickerFrom:self];
}
@end
@implementation DIWallpaperPickerDark @end

/* 小岛素材选择页(键独立, 与主页展开岛素材分开) */
@implementation DIFrameFoldersMini
- (NSString *)prefKey { return @"smallAnimFolder"; }
@end
@implementation DIFrameFoldersAudio
- (NSString *)prefKey { return @"miniAudioFolder"; }
@end
@implementation DIFrameFoldersMask
- (NSString *)prefKey { return @"maskAnimFolder"; }
- (NSString *)rootDir { return kMaskDir; }  /* 2.6.4: 遮罩素材独立目录 */
@end


/* ===== 2.8.12: 歌词岛合并页回归(2.2.24 原版形态, 2.8.4/2.8.5 曾下架) =====
   上半=左侧专辑帧率, 下半=右侧音频帧率, 下面=专辑遮罩设置。
   遮罩素材行 2.8.12 起改链 DIMaskPicker(png 直选, 写 diAlbumMaskAsset) ——
   旧版链的是 DIFrameFoldersMask(文件夹, 写 maskAnimFolder), 与运行时读的键
   对不上, 这就是"遮罩选了却不生效"的根因。 */
@interface DILyricsIslandSettings ()
- (PSSpecifier *)diIslandModeSpec;
- (PSSpecifier *)diIslandColorSpec:(NSString *)title key:(NSString *)key def:(NSString *)def;
- (void)diCycleIslandMode:(PSSpecifier *)sp;
- (void)diPickIslandColor:(PSSpecifier *)sp;
- (int)diIslandColorMode;
- (id)diIslandVal:(NSString *)key;
- (id)readFrameName:(PSSpecifier *)sp;   /* 3.2.49: 展开帧率素材名(animFolder) */
@end

@implementation DILyricsIslandSettings
/* 3.2.49: 展开帧率素材名 —— 与 DIExpandDefinePage 原实现一致, 读 animFolder */
- (id)readFrameName:(PSSpecifier *)sp {
    return [self folderNameForKey:@"animFolder"];
}
- (NSArray *)buildSpecifiers {
    NSMutableArray *specs = [NSMutableArray array];
    /* 左侧专辑 */
    [specs addObject:[self groupSpec:@"左侧专辑" footer:nil]];
    [specs addObject:[self switchSpec:@"启用动画" key:@"miniAnimOn" def:@NO]];
    [specs addObject:[self numSlider:@"帧率速度" key:@"miniFPS" def:50 mn:10 mx:200]];
    [specs addObject:[self numSlider:@"素材大小" key:@"miniScaleAdj" def:0 mn:-20 mx:20]];
    [specs addObject:[self numSlider:@"左右偏移" key:@"miniOffsetX" def:0 mn:-20 mx:20]];
    [specs addObject:[self numSlider:@"上下偏移" key:@"miniOffsetY" def:0 mn:-20 mx:20]];
    PSSpecifier *nameRow = [PSSpecifier preferenceSpecifierNamed:@"素材名称"
        target:self set:NULL get:@selector(readSmallAnimName:) detail:[DIFrameFoldersMini class] cell:PSLinkCell edit:nil];
    [nameRow setProperty:@"smallAnimFolder" forKey:@"nameKey"];
    [specs addObject:nameRow];
    /* 右侧音频 */
    [specs addObject:[self groupSpec:@"右侧音频" footer:nil]];
    [specs addObject:[self switchSpec:@"启用动画" key:@"miniAudioOn" def:@NO]];
    [specs addObject:[self numSlider:@"帧率速度" key:@"miniAudioFPS" def:50 mn:10 mx:200]];
    [specs addObject:[self numSlider:@"素材大小" key:@"miniAudioScaleAdj" def:0 mn:-20 mx:20]];
    [specs addObject:[self numSlider:@"左右偏移" key:@"miniAudioOffsetX" def:0 mn:-20 mx:20]];
    [specs addObject:[self numSlider:@"上下偏移" key:@"miniAudioOffsetY" def:0 mn:-20 mx:20]];
    PSSpecifier *nameRow2 = [PSSpecifier preferenceSpecifierNamed:@"素材名称"
        target:self set:NULL get:@selector(readAudioAnimName:) detail:[DIFrameFoldersAudio class] cell:PSLinkCell edit:nil];
    [nameRow2 setProperty:@"miniAudioFolder" forKey:@"nameKey"];
    [specs addObject:nameRow2];

    /* 2.8.12: 遮罩设置 —— 用自己的 png 抠岛上的专辑头像, 选中即自动生效
       2.8.23: 按用户要求删掉整段 footer 说明文字 */
    [specs addObject:[self groupSpec:@"遮罩设置" footer:nil]];
    [specs addObject:[self switchSpec:@"启用遮罩" key:@"maskOn" def:@NO]];
    PSSpecifier *maskRow = [PSSpecifier preferenceSpecifierNamed:@"遮罩素材"
        target:self set:NULL get:@selector(readAlbumMaskName:) detail:[DIMaskPicker class] cell:PSLinkCell edit:nil];
    [specs addObject:maskRow];
    /* 3.0.24: 删掉这里的「歌词位置」入口 —— 附加功能页已有同名独立入口, 重复了 */
    /* 2.8.16: 遮罩尺寸可调 —— 用户反馈"加遮罩后专辑大了一点点, 边上被裁剪" */
    /* 2.8.41: 遮罩大小新刻度 —— 旧设定 115 为基准 100, 范围 50~150 */
    [specs addObject:[self numSlider:@"遮罩大小" key:@"diAlbumMaskScale2" def:100 mn:50 mx:150]];
    [specs addObject:[self switchSpec:@"启动旋转" key:@"maskRotateOn" def:@NO]];
    [specs addObject:[self switchSpec:@"反向旋转" key:@"maskRotateReverse" def:@NO]];
    [specs addObject:[self numSlider:@"旋转速度" key:@"maskRotateSpeed" def:45 mn:0 mx:360]];
    /* Island beat/particle controls retired in 3.0.108; original mask controls above remain. */

    /* 3.2.49: 恢复「歌词位置」独立页原先在上方的「帧率」组(animFPS 等,
       控制展开素材的帧率加载)。3.2.48 搬歌词位置时只搬了下半组、并删了独立页入口,
       导致这组参数彻底失去入口; 现在并入遮罩专辑页、紧贴歌词位置组上方保留。 */
    [specs addObject:[self groupSpec:@"展开帧率" footer:nil]];
    [specs addObject:[self switchSpec:@"音频开关" key:@"spectrumOn" def:@NO]];
    [specs addObject:[self switchSpec:@"帧率开关" key:@"materialOn" def:@YES]];
    [specs addObject:[self numSlider:@"帧率速度" key:@"animFPS" def:50 mn:10 mx:200]];
    [specs addObject:[self numSlider:@"素材大小" key:@"animScaleAdj" def:0 mn:-20 mx:20]];
    [specs addObject:[self numSlider:@"左右偏移" key:@"animOffsetX3" def:0 mn:-50 mx:50]];
    [specs addObject:[self numSlider:@"上下偏移" key:@"animOffsetY3" def:0 mn:-50 mx:50]];
    PSSpecifier *frameRow = [PSSpecifier preferenceSpecifierNamed:@"素材名称" target:self
        set:NULL get:@selector(readFrameName:) detail:[DIFrameFolders class] cell:PSLinkCell edit:nil];
    [specs addObject:frameRow];

    /* 3.2.48: 歌词位置功能从原「歌词位置」独立页整段搬到这里(遮罩专辑页下面),
       参数键/默认值/范围保持现状不变; 独立页入口已删除, 不再有重复。 */
    [specs addObject:[self groupSpec:@"展开歌词" footer:nil]];
    [specs addObject:[self switchSpec:@"开启位置" key:@"expandTextOn" def:@YES]];
    [specs addObject:[self numSlider:@"左右位置" key:@"expandTextX2" def:0 mn:-200 mx:200]];
    [specs addObject:[self numSlider:@"上下位置" key:@"expandTextY2" def:0 mn:-120 mx:120]];
    [specs addObject:[self numSlider:@"文字大小" key:@"expandTextScale" def:100 mn:50 mx:200]];
    [specs addObject:[self switchSpec:@"隐藏投送" key:@"hideRouteOn" def:@NO]];
    return specs;
}

/* ---- 3.0.86: 颜色来源 / 起止色(岛侧独立键) ---- */
static NSString *gDIIslandColorKey = nil;

- (id)diIslandVal:(NSString *)key {
    if (!key.length) return nil;
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                       (__bridge CFStringRef)kDomain));
}
- (int)diIslandColorMode {
    id v = [self diIslandVal:@"IslandColorMode"];
    return (v && [v intValue] == 1) ? 1 : 0;
}
- (PSSpecifier *)diIslandModeSpec {
    NSString *label = [NSString stringWithFormat:@"颜色来源  ·  %@",
                       ([self diIslandColorMode] == 1) ? @"自定义" : @"跟随封面"];
    PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:label target:self
        set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
    sp.buttonAction = @selector(diCycleIslandMode:);
    return sp;
}
- (void)diCycleIslandMode:(PSSpecifier *)sp {
    int m = ([self diIslandColorMode] + 1) % 2;
    CFPreferencesSetAppValue(CFSTR("IslandColorMode"), (__bridge CFPropertyListRef)@(m),
                             (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    [self reloadSpecifiers];
    diStep(@"颜色来源: %@", m == 1 ? @"自定义" : @"跟随封面");
}
- (PSSpecifier *)diIslandColorSpec:(NSString *)title key:(NSString *)key def:(NSString *)def {
    id v = [self diIslandVal:key];
    NSString *hex = ([v isKindOfClass:NSString.class] && [(NSString *)v length]) ? v : def;
    NSString *upper = [hex uppercaseString];
    if (![upper hasPrefix:@"#"]) upper = [@"#" stringByAppendingString:upper];
    PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:[NSString stringWithFormat:@"%@   %@", title, upper]
                                                     target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
    [sp setProperty:key forKey:@"key"];
    [sp setProperty:upper forKey:@"hex"];
    [sp setProperty:NSClassFromString(@"DIFxColorCell") forKey:@"cellClass"];
    sp.buttonAction = @selector(diPickIslandColor:);
    return sp;
}
- (void)diPickIslandColor:(PSSpecifier *)sp {
    gDIIslandColorKey = [sp propertyForKey:@"key"];
    if (!gDIIslandColorKey.length) return;
    UIColorPickerViewController *p = [[UIColorPickerViewController alloc] init];
    p.selectedColor = diColorFromHexStr([sp propertyForKey:@"hex"] ?: @"#FFFFFF", UIColor.whiteColor);
    p.supportsAlpha = YES;
    p.delegate = self;
    p.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:p animated:YES completion:nil];
}
- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)vc {
    if (!gDIIslandColorKey.length) return;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![vc.selectedColor getRed:&r green:&g blue:&b alpha:&a]) return;
    NSString *hex = [NSString stringWithFormat:@"#%02X%02X%02X%02X",
                     (unsigned)lround(r * 255.0), (unsigned)lround(g * 255.0), (unsigned)lround(b * 255.0), (unsigned)lround(a * 255.0)];
    CFPreferencesSetAppValue((__bridge CFStringRef)gDIIslandColorKey,
                             (__bridge CFPropertyListRef)hex,
                             (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    [self reloadSpecifiers];
}
@end

/* ===== 2.8.41: 控制中心页回归 —— 底包 DICC 实现零改动, 只恢复开关与入口 =====
   单素材(恒 wpLightAsset, 2.7.32 形态), 无深浅色分组 */
@implementation DIMiniBaseController (DIWallpaperName)
- (id)readWallpaperName:(PSSpecifier *)sp {
    NSString *cur = readPrefString([sp propertyForKey:@"nameKey"] ?: @"wpLightAsset");
    if (!cur.length || [cur isEqualToString:@"__none__"]) return @"未选择";
    return [cur.lastPathComponent.stringByDeletingPathExtension copy];
}
@end

/* 2.8.88: 展开定义页 —— 上面是帧率(与主页「帧率」组同一批键), 下面是展开岛文字 */
@implementation DIExpandDefinePage
- (id)readFrameName:(PSSpecifier *)sp {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("animFolder"), (__bridge CFStringRef)kDomain));
    if ([v isKindOfClass:NSString.class] && [(NSString *)v length]) return v;
    return @"默认(全部帧)";
}
- (NSArray *)buildSpecifiers {
    NSMutableArray *specs = [NSMutableArray array];
    /* ---- 上: 展开帧率 ---- */
    [specs addObject:[self groupSpec:@"展开帧率" footer:nil]];
    [specs addObject:[self switchSpec:@"音频开关" key:@"spectrumOn" def:@NO]];
    [specs addObject:[self switchSpec:@"帧率开关" key:@"materialOn" def:@YES]];
    [specs addObject:[self numSlider:@"帧率速度" key:@"animFPS" def:50 mn:10 mx:200]];
    [specs addObject:[self numSlider:@"素材大小" key:@"animScaleAdj" def:0 mn:-20 mx:20]];
    [specs addObject:[self numSlider:@"左右偏移" key:@"animOffsetX3" def:0 mn:-50 mx:50]];
    [specs addObject:[self numSlider:@"上下偏移" key:@"animOffsetY3" def:0 mn:-50 mx:50]];
    PSSpecifier *animSet = [PSSpecifier preferenceSpecifierNamed:@"素材名称" target:self
        set:NULL get:@selector(readFrameName:) detail:[DIFrameFolders class] cell:PSLinkCell edit:nil];
    [specs addObject:animSet];
    /* 3.2.48: 原「歌词位置」整组(开启位置/左右/上下/文字大小/隐藏投送)已搬到
       遮罩专辑页(歌词岛合并页)下面, 这里只保留帧率部分; 独立页入口也已删除。 */
    return specs;
}
@end

@implementation DICCSettings
- (NSArray *)buildSpecifiers {
    NSMutableArray *specs = [NSMutableArray array];
    [specs addObject:[self groupSpec:@"控制中心" footer:@"控制中心播放器背景素材(图片/视频), 素材目录: /var/mobile/灵动岛/壁纸素材"]];
    [specs addObject:[self switchSpec:@"启用背景" key:@"wpOn" def:@NO]];
    PSSpecifier *wpRow = [PSSpecifier preferenceSpecifierNamed:@"浅色素材"
        target:self set:NULL get:@selector(readWallpaperName:) detail:[DIWallpaperPicker class] cell:PSLinkCell edit:nil];
    [wpRow setProperty:@"wpLightAsset" forKey:@"nameKey"];
    [specs addObject:wpRow];
    PSSpecifier *darkRow = [PSSpecifier preferenceSpecifierNamed:@"深色素材"
        target:self set:NULL get:@selector(readWallpaperName:) detail:[DIWallpaperPickerDark class] cell:PSLinkCell edit:nil];
    [darkRow setProperty:@"wpDarkAsset" forKey:@"nameKey"];
    [specs addObject:darkRow];
    [specs addObject:[self switchSpec:@"循环播放" key:@"wpLoopOn" def:@NO]];
    [specs addObject:[self numSlider:@"背景模糊" key:@"wpBlur" def:0 mn:0 mx:100]];
    [specs addObject:[self switchSpec:@"声音" key:@"ccSoundOn" def:@NO]];
    [specs addObject:[self switchSpec:@"长按换素材" key:@"ccLongPressOn" def:@YES]];
    return specs;
}

@end



/* ============================================================
   2.9.19: 组件隐藏 —— 移植 RemoveWidgetBackground 1.7
   设置项与原插件一一对应:
     总开关 / MaterialView 开关 / 系统小组件开关 / 强制深色 /
     最大元素宽高 / 启用应用(多选) / 注销生效
   ============================================================ */
#define DIW_DEFAULT_APPS (@[@"com.growing.topwidgetsplus", @"dk.simonbs.Scriptable", @"wiki.qaq.trapp.LaunchPad"])

static NSArray<NSString *> *diwReadApps(void) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("widgetHideApps"),
                                                       (__bridge CFStringRef)kDomain));
    if ([v isKindOfClass:NSArray.class] && [(NSArray *)v count]) return v;
    return DIW_DEFAULT_APPS;
}

static void diwWriteApps(NSArray *apps) {
    CFPreferencesSetAppValue(CFSTR("widgetHideApps"), (__bridge CFPropertyListRef)apps,
                             (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
}

/* 2.9.20: App 列表扫一遍要枚举全部已装 App, 页面每次重建规格(搜索/勾选)都扫太慢,
   这里进程内缓存一份。 */
static NSArray<NSDictionary *> *diwCachedApps(void);

/* 2.9.20: App 图标。用 UIImage 的私有接口按 bundle id 拿桌面同款圆角图标;
   拿不到(或接口不存在)就返回 nil, cell 里退回占位符号。 */
static UIImage *diwAppIcon(NSString *bid) {
    static NSMutableDictionary *cache;
    static SEL iconSel;
    static BOOL inited = NO;
    if (!inited) {
        inited = YES;
        cache = [NSMutableDictionary dictionary];
        iconSel = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    }
    if (!bid.length) return nil;
    UIImage *hit = cache[bid];
    if (hit) return hit;
    UIImage *img = nil;
    if (iconSel && [UIImage respondsToSelector:iconSel]) {
        UIImage *(*fn)(id, SEL, NSString *, int, CGFloat) = (void *)objc_msgSend;
        @try { img = fn([UIImage class], iconSel, bid, 0, [UIScreen mainScreen].scale); }
        @catch (__unused NSException *e) {}
    }
    if (img) cache[bid] = img;
    return img;
}

/* 列出"带小组件插件"的 App(原插件用 AltList 选 App, 这里用系统 LS 私有接口自取,
   不额外依赖 AltList)。选中项写宿主 App 的 bundle id, 运行时用前缀匹配插件 id。 */
static NSArray<NSDictionary *> *diwInstalledWidgetApps(void) {
    NSMutableArray *out = [NSMutableArray array];
    Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
    id ws = nil;
    id (*msgSendId)(id, SEL) = (id (*)(id, SEL))objc_msgSend;
    if ([wsCls respondsToSelector:NSSelectorFromString(@"defaultWorkspace")])
        ws = msgSendId((id)wsCls, NSSelectorFromString(@"defaultWorkspace"));
    NSArray *all = nil;
    if ([ws respondsToSelector:NSSelectorFromString(@"allInstalledApplications")])
        all = msgSendId(ws, NSSelectorFromString(@"allInstalledApplications"));
    for (id app in all) {
        NSString *bid = nil, *name = nil;
        @try {
            bid = [app valueForKey:@"bundleIdentifier"];
            name = [app valueForKey:@"localizedName"];
        } @catch (__unused NSException *e) {}
        if (![bid isKindOfClass:NSString.class] || !bid.length) continue;
        BOOL hasWidget = NO;
        @try {
            NSArray *plugins = [app valueForKey:@"plugInKitPlugins"];
            for (id p in plugins) {
                NSString *pid = [p valueForKey:@"pluginIdentifier"];
                if (![pid isKindOfClass:NSString.class]) continue;
                if ([pid.lowercaseString containsString:@"widget"]) { hasWidget = YES; break; }
            }
        } @catch (__unused NSException *e) {}
        if (!hasWidget) continue;
        [out addObject:@{@"bid": bid,
                         @"name": ([name isKindOfClass:NSString.class] && name.length) ? name : bid}];
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"name"] compare:b[@"name"] options:NSCaseInsensitiveSearch];
    }];
    return out;
}

static NSArray<NSDictionary *> *diwCachedApps(void) {
    static NSArray<NSDictionary *> *cache = nil;
    if (!cache) cache = [diwInstalledWidgetApps() copy] ?: @[];
    return cache;
}

/* 注销: 原插件在 Preferences 进程里直接给 SpringBoard/chronod 发 SIGTERM。
   同为 mobile 用户, 权限够; 这里只按 p_comm 匹配(SpringBoard/chronod 都在 16 字节内)。 */
static void diwKillByComm(const char *comm) {
    /* 3.0.12: 真要注销 SpringBoard 前先落"人为注销"标记(所有注销入口共用这里),
       启动保险据此区分"人按了注销"和"崩溃后自动 respawn"。 */
    if (comm && strcmp(comm, "SpringBoard") == 0) {
        CFPreferencesSetAppValue(CFSTR("PendingRespringTS"),
                                 (__bridge CFPropertyListRef)@([[NSDate date] timeIntervalSince1970]),
                                 CFSTR("com.abgg332.driftisland"));
        CFPreferencesAppSynchronize(CFSTR("com.abgg332.driftisland"));
    }
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0};
    size_t len = 0;
    if (sysctl(mib, 4, NULL, &len, NULL, 0) < 0 || len == 0) return;
    struct kinfo_proc *procs = malloc(len + sizeof(struct kinfo_proc));
    if (!procs) return;
    if (sysctl(mib, 4, procs, &len, NULL, 0) == 0) {
        int n = (int)(len / sizeof(struct kinfo_proc));
        for (int i = 0; i < n; i++) {
            pid_t pid = procs[i].kp_proc.p_pid;
            if (pid <= 1) continue;
            if (strncmp(procs[i].kp_proc.p_comm, comm, MAXCOMLEN) == 0) kill(pid, SIGTERM);
        }
    }
    free(procs);
}

/* ===== 2.9.20: 「启用应用」页重做 =====
   用户要求: ① 顶部加搜索 ② 勾选圆点放大 ③ 每个 App 名字前加图标。
   PSButtonCell 默认是居中蓝字, 不好控; 这里自定义一个 cell:
   左侧大圆点勾选 → 中间 App 图标 → 右侧名字。数据仍走 PSSpecifier,
   只是通过 cellClass 换成自己的 cell。 */
@interface DIWAppCell : PSTableCell
@property (nonatomic, strong) UIImageView *diwCheck;
@property (nonatomic, strong) UIImageView *diwIcon;
@end

@implementation DIWAppCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier specifier:(PSSpecifier *)specifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier specifier:specifier];
    if (self) {
        /* 2.9.22: 回到"表格原生选中"路径 —— 由 DIWidgetAppsPage 的
           tableView:didSelectRowAtIndexPath: 统一处理, 这里只保留可选中外观。 */
        self.selectionStyle = UITableViewCellSelectionStyleDefault;
        self.accessoryType = UITableViewCellAccessoryNone;
        _diwCheck = [[UIImageView alloc] initWithFrame:CGRectZero];
        _diwCheck.contentMode = UIViewContentModeScaleAspectFit;
        [self.contentView addSubview:_diwCheck];
        _diwIcon = [[UIImageView alloc] initWithFrame:CGRectZero];
        _diwIcon.contentMode = UIViewContentModeScaleAspectFit;
        _diwIcon.layer.cornerRadius = 7.0;
        _diwIcon.layer.cornerCurve = kCACornerCurveContinuous;
        _diwIcon.clipsToBounds = YES;
        [self.contentView addSubview:_diwIcon];
    }
    return self;
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    BOOL on = [[specifier propertyForKey:@"diwSelected"] boolValue];
    UIImageSymbolConfiguration *cfg =
        [UIImageSymbolConfiguration configurationWithPointSize:25 weight:UIImageSymbolWeightSemibold];
    self.diwCheck.image = [UIImage systemImageNamed:(on ? @"checkmark.circle.fill" : @"circle")
                                  withConfiguration:cfg];
    self.diwCheck.tintColor = on ? [UIColor systemBlueColor]
                                 : [UIColor colorWithWhite:0.70 alpha:1.0];
    UIImage *icon = [specifier propertyForKey:@"diwIcon"];
    self.diwIcon.image = icon ?: [UIImage systemImageNamed:@"square.grid.2x2.fill"];
    self.diwIcon.tintColor = [UIColor secondaryLabelColor];
    self.titleLabel.text = specifier.name;
    self.titleLabel.textColor = [UIColor labelColor];
    self.titleLabel.textAlignment = NSTextAlignmentLeft;
    [self setNeedsLayout];
}



- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.contentView.bounds.size.height;
    CGFloat w = self.contentView.bounds.size.width;
    self.diwIcon.frame  = CGRectMake(16.0, (h - 30.0) / 2.0, 30.0, 30.0);
    self.diwCheck.frame = CGRectMake(MAX(0.0, w - 16.0 - 26.0), (h - 26.0) / 2.0, 26.0, 26.0);
    CGFloat textX = 58.0;
    CGFloat textW = MAX(0.0, self.diwCheck.frame.origin.x - 8.0 - textX);
    self.titleLabel.frame = CGRectMake(textX, 0.0, textW, h);
    self.titleLabel.font  = [UIFont systemFontOfSize:17.0];
    self.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
}

@end

@interface DIWidgetAppsPage () <UISearchBarDelegate>
@end

@implementation DIWidgetAppsPage {
    UISearchBar *_diwSearchBar;
    NSString    *_diwQuery;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    if (!_diwSearchBar) {
        _diwSearchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, self.table.bounds.size.width, 52.0)];
        _diwSearchBar.placeholder = @"搜索应用";
        _diwSearchBar.delegate = self;
        _diwSearchBar.searchBarStyle = UISearchBarStyleMinimal;
        _diwSearchBar.autocorrectionType = UITextAutocorrectionTypeNo;
        _diwSearchBar.autocapitalizationType = UITextAutocapitalizationTypeNone;
        _diwSearchBar.returnKeyType = UIReturnKeySearch;
    }
    self.table.tableHeaderView = _diwSearchBar;
    self.table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
}

/* 2.9.22: 点击统一走表格原生选中回调。
   第一版(2.9.19)之所以"点得动", 是因为它用的是原生 PSButtonCell + 框架转发;
   后面换了自定义 cell 类, 框架不认, 手势又和表格抢事件, 就变成"不灵敏"。
   这里直接接管 didSelectRow(不调 super, 避免框架再转发一次导致双触发)。 */
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self.view endEditing:YES];
    PSSpecifier *sp = [self specifierAtIndexPath:indexPath];
    if (!sp) return;
    SEL act = sp.buttonAction;
    id tgt = sp.target;
    if (act && tgt) ((void (*)(id, SEL, id))objc_msgSend)(tgt, act, sp);
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    if (!_diwSearchBar) return;
    if (self.table.tableHeaderView != _diwSearchBar) self.table.tableHeaderView = _diwSearchBar;
    CGRect f = _diwSearchBar.frame;
    f.size.width  = self.table.bounds.size.width;
    f.size.height = 52.0;
    _diwSearchBar.frame = f;
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    _diwQuery = [searchText copy];
    _specifiers = [[self buildSpecifiers] mutableCopy];
    [self reloadSpecifiers];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

- (NSArray *)buildSpecifiers {
    NSMutableArray *specs = [NSMutableArray array];
    [specs addObject:[self groupSpec:nil footer:nil]];
    NSArray *apps = diwCachedApps();
    NSSet *sel = [NSSet setWithArray:diwReadApps()];
    NSString *q = [_diwQuery stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSUInteger shown = 0;
    for (NSDictionary *a in apps) {
        NSString *name = a[@"name"], *bid = a[@"bid"];
        if (q.length) {
            BOOL hit = [name rangeOfString:q options:NSCaseInsensitiveSearch].location != NSNotFound
                    || [bid rangeOfString:q options:NSCaseInsensitiveSearch].location != NSNotFound;
            if (!hit) continue;
        }
        PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:name target:self
            set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
        [sp setButtonAction:@selector(toggleApp:)];
        [sp setProperty:bid forKey:@"diwBid"];
        [sp setProperty:@([sel containsObject:bid]) forKey:@"diwSelected"];
        UIImage *icon = diwAppIcon(bid);
        if (icon) [sp setProperty:icon forKey:@"diwIcon"];
        [sp setProperty:NSClassFromString(@"DIWAppCell") forKey:@"cellClass"];
        [specs addObject:sp];
        shown++;
    }
    if (!shown) {
        [specs addObject:[self groupSpec:(q.length ? @"没有匹配的应用" : @"没有检测到带小组件的 App")
                                  footer:nil]];
    }
    return specs;
}

- (void)toggleApp:(PSSpecifier *)sp {
    NSString *bid = [sp propertyForKey:@"diwBid"];
    if (!bid.length) return;
    BOOL was = [[sp propertyForKey:@"diwSelected"] boolValue];
    NSMutableArray *cur = [diwReadApps() mutableCopy];
    if (was) [cur removeObject:bid]; else if (![cur containsObject:bid]) [cur addObject:bid];
    diwWriteApps(cur);
    /* 2.9.21: 只刷新这一行(整页 rebuild 会让滚动位置跳, 长列表里很难受) */
    [sp setProperty:@(!was) forKey:@"diwSelected"];
    [self reloadSpecifier:sp animated:NO];
}
@end

@implementation DIWidgetHidePage
/* 2.9.21: 从「启用应用」返回时把「已选 N 个」刷新一下 */
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadSpecifiers];
}

- (id)readAppCount:(PSSpecifier *)sp {
    return [NSString stringWithFormat:@"已选 %lu 个", (unsigned long)diwReadApps().count];
}

- (void)doWidgetRespring:(PSSpecifier *)sp {
    /* 2.9.20: 修「点注销后卡在这个界面, 只能划掉后台」——
       原来这里只弹了一个**没有按钮**的 alert(根本关不掉), 而且直接在设置进程里
       kill SpringBoard; rootless 沙盒下 kill 常被拒, 于是弹窗永远留在屏幕上。
       现在: ① 发 Darwin 通知, 由 SpringBoard / chronod 自己退出(不依赖 kill 权限)
             ② 后台再兜底 kill 一次(允许就当加速)
             ③ 弹窗带「好」按钮, 并且 2.5 秒后自动关闭 —— 无论成败都不会卡住界面 */
    /* 3.0.12: 注销前写"人为注销"标记(cfprefs, SpringBoard 侧能读到), 
       否则启动保险会把正常注销误判成崩溃, 把新功能整轮关掉。 */
    CFPreferencesSetAppValue(CFSTR("PendingRespringTS"),
                             (__bridge CFPropertyListRef)@([[NSDate date] timeIntervalSince1970]),
                             (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    notify_post("com.abgg332.driftisland.widget.respring");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)),
                   dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        diwKillByComm("chronod");
        diwKillByComm("SpringBoard");
    });

    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"正在注销"
        message:@"屏幕会短暂黑一下, 等桌面回来即生效。" preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (ac.presentingViewController) [ac dismissViewControllerAnimated:YES completion:nil];
    });
}

- (NSArray *)buildSpecifiers {
    NSMutableArray *specs = [NSMutableArray array];
    [specs addObject:[self groupSpec:@"组件隐藏" footer:nil]];
    [specs addObject:[self switchSpec:@"总开关" key:@"widgetHideOn" def:@NO]];
    [specs addObject:[self switchSpec:@"系统组件" key:@"widgetHideSystemOn" def:@YES]];
    [specs addObject:[self switchSpec:@"强制深色" key:@"widgetHideDarkOn" def:@YES]];

    [specs addObject:[self groupSpec:@"绘制阈值"
                             footer:@"超过这个尺寸的矩形会被当成背景丢弃。默认 150; 调小更激进(可能误伤内容), 调大更保守。"]];
    [specs addObject:[self numSlider:@"最大元素宽" key:@"widgetHideMaxW" def:150 mn:50 mx:300]];
    [specs addObject:[self numSlider:@"最大元素高" key:@"widgetHideMaxH" def:150 mn:50 mx:300]];

    [specs addObject:[self groupSpec:@"应用" footer:nil]];
    PSSpecifier *appsRow = [PSSpecifier preferenceSpecifierNamed:@"启用应用" target:self
        set:NULL get:@selector(readAppCount:) detail:[DIWidgetAppsPage class] cell:PSLinkCell edit:nil];
    [specs addObject:appsRow];

    [specs addObject:[self groupSpec:nil footer:nil]];
    [specs addObject:[self buttonSpec:@"注销生效" action:@selector(doWidgetRespring:)]];
    return specs;
}
@end



/* ================= 3.0: 播放器入口页(完整移植原版「原生播放器调节」) =================
   3.0 内置原生播放器(NativePlayerOriginal 0.3.21 修复版 = 控制中心播放器增强)。
   原版设置面板的全部项在这里 1:1 复刻: 尺寸 8 档、封面背景、专辑图旋转、
   禁止 N95 改图、隐藏投送图标、导入原参数、恢复默认 —— 键名/默认值与原版一致,
   全部写 com.local.playerexact(播放器自己的域), 不写漂流岛的域。 */
static NSString * const kNPDomain = @"com.local.playerexact";

static id diNPRead(NSString *key, NSString *dom) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)dom);
    return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                       (__bridge CFStringRef)dom));
}

static void diNPWrite(NSString *key, id val, NSString *dom) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)val,
                             (__bridge CFStringRef)dom);
    CFPreferencesAppSynchronize((__bridge CFStringRef)dom);
}

/* 尺寸/功能共用的键表 —— 导入与重置都按这张表走(与原版面板同源) */
static NSArray<NSString *> *diNPKeys(void) {
    return @[ @"Size", @"ModuleSizes", @"PlayerGridVariant",
              @"MusicArtworkBackgroundMode", @"MusicArtworkBlurRadius",
              @"MusicArtworkGradientEnabled", @"ArtworkRotationEnabled",
              @"BlockN95Artwork", @"HideRoutingIcon", @"HideNotPlaying",
              @"HideTimeWhenIdle" ];
}

static BOOL diNPReadEnabled(void) {
    id v = diNPRead(@"Enabled", kNPDomain);
    return ([v isKindOfClass:NSNumber.class]) ? [v boolValue] : YES;
}

/* ===== 3.0.5: 尺寸真正生效的写法 =====
   反编译原版面板(NativePlayerOriginalPrefs)的 setPreferenceValue:specifier: 后确认:
   播放器启动时读的**不是** Size 键, 而是
       ModuleSizes 字典里的 "com.apple.mediaremote.controlcenter.nowplaying" 一项;
       另外 3×2 布局 B 这个特殊档, 模块尺寸要写 4x2、把 "3x2b" 写进 PlayerGridVariant。
   只写 Size 时播放器永远读默认值(3x2), 所以之前不管怎么改尺寸都没反应。 */
static NSString * const kNPModuleID = @"com.apple.mediaremote.controlcenter.nowplaying";

static NSString *diNPCurrentSize(void) {
    /* 3.0.113: 3×1 必须先认 Size —— 它的模块占位写的是 4x1(系统只认这几档), 而
       PlayerGridVariant 被清空, 所以按下面原顺序会读到 ModuleSizes 的 "4x1",
       设置页于是把参数写到 AlbumXxx@4x1, 运行时却按 @3x1 读 —— 键对不上,
       用户看到的就是"3×1 下参数设置无效"。这里先拦一道。 */
    {
        id s31 = diNPRead(@"Size", kNPDomain);
        if ([s31 isKindOfClass:NSString.class] && [(NSString *)s31 isEqualToString:@"3x1"])
            return @"3x1";
    }
    id variant = diNPRead(@"PlayerGridVariant", kNPDomain);
    if ([variant isKindOfClass:NSString.class] && [variant length]) return variant;
    id dict = diNPRead(@"ModuleSizes", kNPDomain);
    if ([dict isKindOfClass:NSDictionary.class]) {
        id s = dict[kNPModuleID];
        if ([s isKindOfClass:NSString.class] && [s length]) return s;
    }
    id sz = diNPRead(@"Size", kNPDomain);
    return ([sz isKindOfClass:NSString.class] && [sz length]) ? sz : @"2x2";
}

static void diNPApplySize(NSString *size) {
    if (![size isKindOfClass:NSString.class] || !size.length) return;
    NSMutableDictionary *sizes = [NSMutableDictionary dictionary];
    id cur = diNPRead(@"ModuleSizes", kNPDomain);
    if ([cur isKindOfClass:NSDictionary.class]) [sizes addEntriesFromDictionary:cur];

    NSString *moduleSize = size;
    NSString *variant = nil;
    if ([size isEqualToString:@"3x2b"]) {   /* 布局 B: 模块按 4x2 放, 变体交给 PlayerGridVariant */
        moduleSize = @"4x2";
        variant = @"3x2b";
    } else if ([size isEqualToString:@"3x1"]) {
        /* 3.0.120: bundled renderer uses 4x1 as one-row CONTENT template only.
           Tweak overrides CCUIModuleSettings and collection layout values to 3x1.
           Never equate this template string with the physical module footprint. */
        moduleSize = @"4x1";
        variant = nil;
    }
    sizes[kNPModuleID] = moduleSize;
    diNPWrite(@"ModuleSizes", sizes, kNPDomain);
    diNPWrite(@"PlayerGridVariant", variant, kNPDomain);
    diNPWrite(@"Size", size, kNPDomain);
}

/* 3.0.111: 3×1 档位回来了 —— 原来"把遗留 3x1 改回 4x1"的自愈必须撤掉,
   否则用户刚选完 3×1, 下次进设置页就被这段改回 4×1。
   现在只做一件事: 把历史遗留的**非法模块尺寸** 3x1 修正成 4x1(模块占位永远是 4x1,
   收窄由运行时钩子做), Size 键保持 3x1 不动。 */
static void diNPMigrateRetiredSizes(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;
    id dict = diNPRead(@"ModuleSizes", kNPDomain);
    if (![dict isKindOfClass:NSDictionary.class]) return;
    id v = ((NSDictionary *)dict)[kNPModuleID];
    if (![v isKindOfClass:NSString.class] || ![v isEqualToString:@"3x1"]) return;
    NSMutableDictionary *m = [dict mutableCopy];
    m[kNPModuleID] = @"4x1";
    diNPWrite(@"ModuleSizes", m, kNPDomain);
}

/* 3.0.3: 播放器构造器有两道门槛 —— Enabled 必须是 true, 且 ActivationVersion 必须等于 "0.3.1"。
   只拨开关不写 ActivationVersion, 播放器直接 return, 一个 hook 都不装(表现就是"改了没效果")。
   原版面板拨开关时两个键是一起写的, 这里补上。 */
static NSString * const kNPActivationVer = @"0.3.1";

static void diNPEnsureActivation(void) {
    id en = diNPRead(@"Enabled", kNPDomain);
    BOOL keyExists = [en isKindOfClass:NSNumber.class];
    if (keyExists && ![en boolValue]) return;   /* 用户显式关掉, 不擅自改 */
    NSString *av = diNPRead(@"ActivationVersion", kNPDomain);
    if (keyExists && [av isKindOfClass:NSString.class] && [av isEqualToString:kNPActivationVer]) return;
    diNPWrite(@"Enabled", @YES, kNPDomain);
    diNPWrite(@"ActivationVersion", kNPActivationVer, kNPDomain);
    diNPWrite(@"StartupPendingVersion", nil, kNPDomain);
    diNPWrite(@"StartupPendingToken", nil, kNPDomain);
}

@implementation DIPlayerEntryPage

/* 从尺寸页返回后刷新右侧当前值 */
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    diNPEnsureActivation();       /* 3.0.3: 进页先补齐激活键, 页面显示状态与实际一致 */
    diNPMigrateRetiredSizes();    /* 3.0.39: 已删除的 3×1 档位改回 4×1 */
    [self reloadSpecifiers];
}

/* 本页所有 specifier 都带 defaults=com.local.playerexact, 这里按 specifier 的域读写,
   不沿用基类的 kDomain(漂流岛自己的域) —— 播放器只认它自己的域。 */
- (id)readPreferenceValue:(PSSpecifier *)spec {
    NSString *key = [spec propertyForKey:@"key"];
    NSString *dom = [spec propertyForKey:@"defaults"] ?: kNPDomain;
    if (!key.length) return nil;
    id v = diNPRead(key, dom);
    if (v && ![v isKindOfClass:NSString.class] && ![v isKindOfClass:NSNumber.class]) v = nil;
    return v ?: [spec propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)spec {
    NSString *key = [spec propertyForKey:@"key"];
    NSString *dom = [spec propertyForKey:@"defaults"] ?: kNPDomain;
    if (!key.length) return;
    diNPWrite(key, value, dom);
    /* 播放器监听的刷新通知: 改开关/尺寸后它自己重读, 不用注销 */
    notify_post("com.local.playerexact/artwork-changed");
}

/* 播放器自己的开关(Enabled 默认 YES, 与基类 switchSpec 的 def 语义一致) */
- (id)readNPEnabled:(PSSpecifier *)sp { return @(diNPReadEnabled()); }
- (void)writeNPEnabled:(id)value specifier:(PSSpecifier *)sp {
    BOOL on = [value boolValue];
    diNPWrite(@"Enabled", @(on), kNPDomain);
    if (on) {
        /* 第一次开启时把尺寸落到 ModuleSizes, 否则播放器沿用旧值(常见是 3x2) */
        NSDictionary *sizes = diNPRead(@"ModuleSizes", kNPDomain);
        if (![sizes isKindOfClass:NSDictionary.class] || !sizes[kNPModuleID]) {
            NSString *sz = diNPRead(@"Size", kNPDomain);
            diNPApplySize(([sz isKindOfClass:NSString.class] && [sz length]) ? sz : @"2x2");
        }
        /* 3.0.3: 第二道门槛 —— 拨开开关时同时写激活版本, 否则播放器照样不启动 */
        diNPWrite(@"ActivationVersion", kNPActivationVer, kNPDomain);
        /* pending 键是播放器 30 秒清理标记, 残留会被旧版误判成启动失败, 顺手清掉 */
        diNPWrite(@"StartupPendingVersion", nil, kNPDomain);
        diNPWrite(@"StartupPendingToken", nil, kNPDomain);
    }
    notify_post("com.local.playerexact/artwork-changed");
}

- (void)showMessage:(NSString *)title body:(NSString *)body {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:body
        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

/* 导入原播放器参数: 依次从 EvoCenter / 旧尺寸插件域把存在的键搬进当前域 */
- (void)importPlayerPreferences:(PSSpecifier *)sp {
    NSArray<NSString *> *sources = @[ @"com.jaysuen.evocenter", @"com.local.nativeplayerresize" ];
    NSUInteger n = 0;
    for (NSString *src in sources) {
        for (NSString *key in diNPKeys()) {
            id v = diNPRead(key, src);
            if (!v) continue;
            diNPWrite(key, v, kNPDomain);
            n++;
        }
    }
    notify_post("com.local.playerexact/artwork-changed");
    [self reloadSpecifiers];
    [self showMessage:@"导入完成"
                 body:(n ? [NSString stringWithFormat:@"已导入 %lu 项参数。", (unsigned long)n]
                         : @"没有找到可导入的旧参数(EvoCenter/旧尺寸插件未安装或未设置)。")];
}

/* 恢复默认: 删掉键(播放器内置默认: 2x2、封面背景开、其余关), 保留总开关 */
- (void)resetPlayerPreferences:(PSSpecifier *)sp {
    for (NSString *key in diNPKeys()) diNPWrite(key, nil, kNPDomain);
    notify_post("com.local.playerexact/artwork-changed");
    [self reloadSpecifiers];
    [self showMessage:@"已恢复默认" body:@"尺寸 2 × 2、封面背景开、其余功能关。"];
}

- (void)doRespring:(PSSpecifier *)sp {
    /* 与组件隐藏页同一通道: 只发 Darwin 通知, SpringBoard 自己 exit(0) 由 launchd 拉起。
       另外补一次 killall(有权限就当加速, 没有也无所谓)。 */
    notify_post("com.abgg332.driftisland.widget.respring");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)),
                   dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        diwKillByComm("chronod");
        diwKillByComm("SpringBoard");
    });
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"正在注销"
        message:@"屏幕会短暂黑一下, 桌面回来后尺寸生效。" preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (ac.presentingViewController) [ac dismissViewControllerAnimated:YES completion:nil];
    });
}

/* 播放器域的滑杆/开关(基类 switchSpec 写漂流岛域, 这里必须自建) */
- (PSSpecifier *)npSwitch:(NSString *)name key:(NSString *)key def:(BOOL)def {
    PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:name target:self
        set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:)
        detail:nil cell:PSSwitchCell edit:nil];
    [sp setProperty:key forKey:@"key"];
    [sp setProperty:kNPDomain forKey:@"defaults"];
    [sp setProperty:@(def) forKey:@"default"];
    return sp;
}

/* 3.0.44: 播放器域的滑杆 —— 基类的 setPreferenceValue 会把 range 值 round 成整数,
   律动强度 0.90 / 幅度 0.70 / 环粗 4.2 全会被吃掉, 所以这里自己写一遍(保留两位小数)。 */
- (PSSpecifier *)npSlider:(NSString *)label key:(NSString *)key
                      def:(double)def mn:(double)mn mx:(double)mx {
    PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:label target:self
        set:@selector(npSetValue:specifier:) get:@selector(npReadValue:)
        detail:nil cell:PSSliderCell edit:nil];
    Class sc = diStepSliderClass();
    if (sc) [sp setProperty:[sc description] forKey:@"cellClass"];
    [sp setProperty:self forKey:@"diTarget"];
    [sp setProperty:label forKey:@"diLabel"];
    [sp setProperty:key forKey:@"key"];
    [sp setProperty:kDomain forKey:@"defaults"];
    [sp setProperty:@(def) forKey:@"default"];
    [sp setProperty:@(mn) forKey:@"min"];
    [sp setProperty:@(mx) forKey:@"max"];
    [sp setProperty:@{ @"min": @(mn), @"max": @(mx), @"label": label } forKey:@"range"];
    return sp;
}

- (id)npReadValue:(PSSpecifier *)sp {
    NSString *key = [sp propertyForKey:@"key"];
    if (!key.length) return [sp propertyForKey:@"default"];
    /* 3.0.66: 尺寸键(带 @)读不到时回落原键; 普通键行为不变 */
    id v = diFxReadSized(key);
    return v ?: [sp propertyForKey:@"default"];
}

- (void)npSetValue:(id)value specifier:(PSSpecifier *)sp {
    NSString *key = [sp propertyForKey:@"key"];
    if (!key.length) return;
    double v = [value doubleValue];
    NSDictionary *range = [sp propertyForKey:@"range"];
    if (range) {
        double mn = [range[@"min"] doubleValue], mx = [range[@"max"] doubleValue];
        if (v < mn) v = mn;
        if (v > mx) v = mx;
    }
    /* 3.0.56: 支持 0.1 这类步进(粒子大小); 没设步进就保持两位小数 */
    double step = 0.01;
    NSNumber *st = [sp propertyForKey:@"diStep"];
    if ([st isKindOfClass:NSNumber.class] && st.doubleValue > 0.0) step = st.doubleValue;
    double ov = diStepForKeyOverride(key);       /* 3.0.60: key 兜底, 不依赖 specifier */
    if (ov > 0.0) step = ov;
    v = round(v / step) * step;
    v = round(v * 1000.0) / 1000.0;
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)@(v),
                             (__bridge CFStringRef)kDomain);
    /* 特效键不落盘同步(拖动时每秒几十次 fsync 会卡设置页), 由 cfprefsd 异步落盘 */
    if (diIsFxKey(key)) diPostFxTune();               /* 轻量: 只重读特效参数 */
    else notify_post("com.local.playerexact/artwork-changed");
}

- (PSSpecifier *)npRotateSwitch {
    PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:@"专辑旋转" target:self
        set:@selector(writeRotateEnabled:specifier:) get:@selector(readPreferenceValue:)
        detail:nil cell:PSSwitchCell edit:nil];
    [sp setProperty:@"ArtworkRotationEnabled" forKey:@"key"];
    [sp setProperty:kNPDomain forKey:@"defaults"];
    [sp setProperty:@NO forKey:@"default"];
    return sp;
}

/* 3.0.6: 旋转/蒙版现在由 SpringBoard 侧实时应用, 改完立即生效, 不再弹「已保存」。
   用户统一用页面底部的「注销生效」。 */
- (void)writeRotateEnabled:(id)value specifier:(PSSpecifier *)spec {
    diNPWrite(@"ArtworkRotationEnabled", @([value boolValue]), kNPDomain);
    notify_post("com.local.playerexact/artwork-changed");
}

- (NSArray *)buildSpecifiers {
    NSMutableArray *specs = [NSMutableArray array];

    /* 3.0.24: 分组「播放器入口」→「原生播放」, 开关「启用原生播放器」→「启用播放器」 */
    [specs addObject:[self groupSpec:@"原生播放" footer:nil]];
    PSSpecifier *sw = [PSSpecifier preferenceSpecifierNamed:@"启用播放器" target:self
        set:@selector(writeNPEnabled:specifier:) get:@selector(readNPEnabled:)
        detail:nil cell:PSSwitchCell edit:nil];
    [specs addObject:sw];

    /* ---- 尺寸(原版 8 档, 同一键 Size) ---- */
    [specs addObject:[self groupSpec:@"播放器尺寸" footer:nil]];
    PSSpecifier *size = [PSSpecifier preferenceSpecifierNamed:@"播放器尺寸" target:self
        set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:)
        detail:[DIPlayerSizePage class] cell:PSLinkListCell edit:nil];
    [size setProperty:@"Size" forKey:@"key"];
    [size setProperty:kNPDomain forKey:@"defaults"];
    [size setProperty:@"2x2" forKey:@"default"];
    [size setProperty:@[ @"2x2", @"2x3", @"3x2", @"3x2b", @"4x1", @"3x1", @"4x2", @"4x2b", @"4x3" ]
               forKey:@"validValues"];
    [size setProperty:@[ @"2 × 2", @"2 × 3", @"3 × 2", @"3 × 2（布局 B）",
                         @"4 × 1", @"3 × 1", @"4 × 2", @"4 × 2（布局 B）", @"4 × 3" ]
               forKey:@"validTitles"];
    [specs addObject:size];

    /* ---- 功能(原版 4 个开关) ---- */
    [specs addObject:[self groupSpec:@"功能" footer:nil]];
    [specs addObject:[self npSwitch:@"封面背景" key:@"MusicArtworkGradientEnabled" def:YES]];
    /* 3.1.0: 参考 CCUIPlayer 的 HideNotPlaying —— 打开后隐藏模块里的「未在播放」文字 */
    [specs addObject:[self npSwitch:@"隐藏未在" key:@"HideNotPlaying" def:NO]];
    /* 3.0.58: 「时间条上下移动」已按用户要求删除。 */
    [specs addObject:[self npRotateSwitch]];
    /* 3.0.24: 「禁止 N95 修改专辑图」删除(用不上); 「隐藏投送图标」改名「隐藏投送」。 */
    [specs addObject:[self npSwitch:@"隐藏投送" key:@"HideRoutingIcon" def:NO]];
    /* 3.0.41: 播放器遮罩 —— 按用户要求就地展开, 开关 + 素材直接排在这一页, 不再进二级页 */
    /* 3.0.45: 律动特效 —— 设置全部收进一个入口页(用户要求) */
    [specs addObject:[self linkSpec:@"律动特效" detail:[DIFxPage class]]];

    /* ---- 原版参数管理 ----
       3.0.66: 478 用户要求「原插件参数下的设置项暂时删除(但保留源码配置)」——
       UI 入口收起, importPlayerPreferences:/resetPlayerPreferences: 两个方法原样保留,
       以后要恢复把下面三行注释打开即可。 */
    /* [specs addObject:[self groupSpec:@"原插件参数" footer:nil]];
    [specs addObject:[self buttonSpec:@"导入原播放器参数" action:@selector(importPlayerPreferences:)]];
    [specs addObject:[self buttonSpec:@"恢复默认播放器参数" action:@selector(resetPlayerPreferences:)]]; */

    [specs addObject:[self groupSpec:nil footer:nil]];
    [specs addObject:[self buttonSpec:@"注销生效" action:@selector(doRespring:)]];
    return specs;
}
@end

/* ================= 3.0.1: 播放器尺寸选择页(自建) =================
   3.0 用系统的 PSListItemsController 进页即闪退(Settings 进程崩),
   这里改成自己的 8 行按钮页: 当前项文本前打「✓」, 点一行写 Size 就返回。 */
@implementation DIPlayerSizePage

/* 与播放器入口页同一套注销通道 */
- (void)doRespring:(PSSpecifier *)sp {
    notify_post("com.abgg332.driftisland.widget.respring");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)),
                   dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        diwKillByComm("chronod");
        diwKillByComm("SpringBoard");
    });
}

- (NSArray *)buildSpecifiers {
    diNPMigrateRetiredSizes();
    NSMutableArray *specs = [NSMutableArray array];
    [specs addObject:[self groupSpec:@"播放器尺寸" footer:nil]];

    NSArray<NSString *> *vals = @[ @"2x2", @"2x3", @"3x2", @"3x2b", @"4x1", @"3x1", @"4x2", @"4x2b", @"4x3" ];
    NSArray<NSString *> *titles = @[ @"2 × 2", @"2 × 3", @"3 × 2", @"3 × 2（布局 B）",
                                     @"4 × 1", @"3 × 1（窄岛）", @"4 × 2", @"4 × 2（布局 B）", @"4 × 3" ];
    NSString *cur = diNPCurrentSize();

    for (NSUInteger i = 0; i < vals.count && i < titles.count; i++) {
        BOOL on = [vals[i] isEqualToString:cur];
        NSString *name = on ? [@"✓ " stringByAppendingString:titles[i]] : titles[i];
        PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:name target:self
            set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
        [sp setProperty:vals[i] forKey:@"sizeValue"];
        [sp setButtonAction:@selector(pickSize:)];
        [specs addObject:sp];
    }
    return specs;
}

- (void)pickSize:(PSSpecifier *)sp {
    NSString *v = [sp propertyForKey:@"sizeValue"];
    if ([v isKindOfClass:NSString.class] && v.length) {
        diNPApplySize(v);
        notify_post("com.local.playerexact/artwork-changed");
    }
    /* 3.0.6: 选完直接回上一页, 不弹「已保存/需要注销」——
       用户自己用底部「注销生效」按钮, 不打断连选。 */
    [self.navigationController popViewControllerAnimated:YES];
}
@end


/* ================= 3.0.45: 律动特效页(单入口) =================
   总开关 + 封面律动/环/粒子三个子开关 + 四个参数滑杆 + 渐变色两组预设,
   全部在这一页里, 不再进二级页(上一版颜色页空白, 这里直接内嵌, 复用
   DIPlayerSizePage 已验证的 PSButtonCell 行写法)。 */
static NSArray<NSString *> *diFxHexes(void) {
    return @[ @"#E59971", @"#948FFF", @"#FF8A80", @"#7FD8FF",
              @"#A0FFB0", @"#FFD166", @"#FF7AD9", @"#FFFFFF" ];
}
static NSArray<NSString *> *diFxColorNames(void) {
    return @[ @"暖橙", @"淡紫", @"珊瑚红", @"天蓝", @"薄荷绿", @"鹅黄", @"品红", @"纯白" ];
}


/* 3.0.57: 系统取色盘的 delegate 桥。面板关掉前必须强引用住, 否则回调丢。 */
static id gDIFxColorBridge = nil;

@interface DIFxColorBridge : NSObject <UIColorPickerViewControllerDelegate>
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *modeKey;
@property (nonatomic, weak) PSListController *page;
@end

@implementation DIFxColorBridge {
    NSString *_lastHex;
    CFTimeInterval _lastAt;
}

- (void)writeColor:(UIColor *)c {
    if (!self.key.length || !c) return;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![c getRed:&r green:&g blue:&b alpha:&a]) {
        if (![c getWhite:&r alpha:&a]) return;
        g = b = r;
    }
    NSString *hex = [NSString stringWithFormat:@"#%02X%02X%02X%02X",
                     (unsigned)lround(r * 255.0), (unsigned)lround(g * 255.0), (unsigned)lround(b * 255.0), (unsigned)lround(a * 255.0)];
    if ([hex isEqualToString:_lastHex]) return;
    CFTimeInterval now = CFAbsoluteTimeGetCurrent();
    if (now - _lastAt < 0.05) return;      /* 连续取色时最多 20 次/秒, 别把设置页拖卡 */
    _lastAt = now; _lastHex = hex;
    CFPreferencesSetAppValue((__bridge CFStringRef)self.key,
                             (__bridge CFPropertyListRef)hex,
                             (__bridge CFStringRef)kDomain);
    /* 选完色还用"跟随封面"就等于白选 —— 自动切到自定义 */
    if (self.modeKey.length) {
        id mv = (__bridge_transfer id)CFPreferencesCopyAppValue(
            (__bridge CFStringRef)self.modeKey, (__bridge CFStringRef)kDomain);
        if (!mv || [mv intValue] == 0) {
            CFPreferencesSetAppValue((__bridge CFStringRef)self.modeKey,
                                     (__bridge CFPropertyListRef)@1,
                                     (__bridge CFStringRef)kDomain);
        }
    }
    if(self.modeKey.length){
        NSString *flow=[self.modeKey stringByReplacingOccurrencesOfString:@"ColorMode" withString:@"FlowOn"];
        if(![flow isEqualToString:self.modeKey])CFPreferencesSetAppValue((__bridge CFStringRef)flow,kCFBooleanFalse,(__bridge CFStringRef)kDomain);
    }
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    diPostFxTune();
    diStep(@"配色 %@ = %@", self.key, hex);
}

- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)vc {
    [self writeColor:vc.selectedColor];
}
- (void)colorPickerViewController:(UIColorPickerViewController *)vc
                   didSelectColor:(UIColor *)color
                     continuously:(BOOL)continuously {
    [self writeColor:color];
}
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)vc {
    _lastAt=0; _lastHex=nil;
    [self writeColor:vc.selectedColor];
    gDIFxColorBridge = nil;
    @try { [self.page reloadSpecifiers]; } @catch (__unused NSException *e) {}
}
@end

/* 3.0.58: 颜色行 —— 右边直接显示一个色块。
   用户原话: "把图二的颜色后面显示颜色出来, 不然不知道什么颜色"。
   只写 HEX 根本看不出是什么颜色, 这里在行尾画一个 26pt 的圆角色块。 */
@interface DIFxColorCell : PSTableCell
@property (nonatomic, strong) UIView *diChip;
@end

@implementation DIFxColorCell

/* 注意: PSButtonCell 在 Preferences 里是个 cell 类型常量, 不是可继承的类,
   所以这里继承 PSTableCell, 自己装一个点击手势去调 specifier 的 buttonAction。 */
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier
                    specifier:(PSSpecifier *)specifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier specifier:specifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleDefault;
        _diChip = [[UIView alloc] initWithFrame:CGRectZero];
        _diChip.layer.cornerRadius = 6.0;
        _diChip.layer.cornerCurve = kCACornerCurveContinuous;
        _diChip.layer.borderWidth = 0.5;
        _diChip.layer.borderColor = [UIColor colorWithWhite:0.55 alpha:0.55].CGColor;
        _diChip.userInteractionEnabled = NO;
        [self.contentView addSubview:_diChip];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                                             action:@selector(diTap)];
        [self.contentView addGestureRecognizer:tap];
    }
    return self;
}

- (void)diTap {
    PSSpecifier *sp = self.specifier;
    SEL a = sp.buttonAction;
    id tgt = sp.target;
    if (a && tgt && [tgt respondsToSelector:a]) {
        IMP imp = [tgt methodForSelector:a];
        void (*fn)(id, SEL, id) = (void (*)(id, SEL, id))imp;
        fn(tgt, a, sp);
    }
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    NSString *hex = [specifier propertyForKey:@"diColorHex"];
    if ([hex isKindOfClass:NSString.class] && hex.length)
        _diChip.backgroundColor = diColorFromHexStr(hex, UIColor.whiteColor);
    self.titleLabel.text = specifier.name;
    self.titleLabel.textColor = [UIColor systemBlueColor];
    self.titleLabel.textAlignment = NSTextAlignmentLeft;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.contentView.bounds.size.height;
    CGFloat w = self.contentView.bounds.size.width;
    self.diChip.frame = CGRectMake(MAX(0.0, w - 16.0 - 26.0), (h - 26.0) / 2.0, 26.0, 26.0);
    self.titleLabel.frame = CGRectMake(16.0, 0.0, MAX(0.0, w - 16.0 - 26.0 - 32.0), h);
    self.titleLabel.font = [UIFont systemFontOfSize:17.0];
}

@end

@interface DIReferenceModeCell : PSTableCell
@property(nonatomic,strong) UISegmentedControl *modeControl;
@end
@implementation DIReferenceModeCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier specifier:(PSSpecifier *)specifier {
 self=[super initWithStyle:style reuseIdentifier:identifier specifier:specifier];
 if(self){self.modeControl=[[UISegmentedControl alloc]initWithItems:@[@"自定义",@"跟随",@"渐变"]];
 [self.modeControl addTarget:self action:@selector(modeChanged:) forControlEvents:UIControlEventValueChanged];
 [self.contentView addSubview:self.modeControl];[self refreshCellContentsWithSpecifier:specifier];}return self;
}
- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)sp {
 [super refreshCellContentsWithSpecifier:sp];self.textLabel.text=@"选择模式";
 id value=diFxReadSized([sp propertyForKey:@"key"]);self.modeControl.selectedSegmentIndex=value?MAX(0,MIN(2,[value integerValue])):2;
}
- (void)modeChanged:(UISegmentedControl *)c {
 NSString *key=[self.specifier propertyForKey:@"key"];
 if(!key.length)return;
 CFPreferencesSetAppValue((__bridge CFStringRef)key,(__bridge CFPropertyListRef)@(c.selectedSegmentIndex),(__bridge CFStringRef)kDomain);
 CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);diPostFxTune();
}
- (void)layoutSubviews {
 [super layoutSubviews];CGFloat w=self.contentView.bounds.size.width,h=self.contentView.bounds.size.height;
 CGFloat width=MIN(250,w*.59);self.modeControl.frame=CGRectMake(w-width-16,(h-32)/2,width,32);
 self.textLabel.frame=CGRectMake(16,0,MAX(0,w-width-40),h);
}
@end

@implementation DIFxPage
/* Scoped to DIFxPage: native UIKit controls avoid private PSTableCell subclasses.
   Existing specifiers remain the configuration schema and all keys stay intact. */
- (NSArray<NSArray<PSSpecifier *> *> *)diFXSections {
    NSMutableArray *sections=[NSMutableArray array];
    NSMutableArray *rows=nil;
    for(id obj in self.specifiers){
        if(![obj isKindOfClass:PSSpecifier.class])continue;
        PSSpecifier *sp=obj;
        if(sp.cellType==PSGroupCell){rows=[NSMutableArray array];[sections addObject:rows];}
        else{if(!rows){rows=[NSMutableArray array];[sections addObject:rows];}[rows addObject:sp];}
    }
    return sections;
}
- (PSSpecifier *)diFXSpecifier:(NSIndexPath *)ip {
    NSArray *sections=[self diFXSections];
    if(ip.section>=sections.count)return nil;
    NSArray *rows=sections[ip.section];return ip.row<rows.count?rows[ip.row]:nil;
}
- (PSSpecifier *)diFXHeader:(NSInteger)section {
    NSInteger i=-1;
    for(PSSpecifier *sp in self.specifiers)if(sp.cellType==PSGroupCell && ++i==section)return sp;
    return nil;
}
- (void)viewDidLoad {
    diStep(@"[律动设置315] viewDidLoad begin class=%@",NSStringFromClass(self.class));
    [super viewDidLoad];self.title=@"律动特效";
    diStep(@"[律动设置315] viewDidLoad complete rows=%lu",(unsigned long)self.specifiers.count);
}
- (NSArray *)specifiers {
    if(!_specifiers){
        @try{
            diStep(@"[律动设置315] build begin");
            _specifiers=[[self buildSpecifiers] mutableCopy];
            diStep(@"[律动设置315] build complete rows=%lu",(unsigned long)_specifiers.count);
        }@catch(NSException *e){
            diStep(@"[律动设置315] build exception %@: %@",e.name,e.reason?:@"");
            PSSpecifier *g=[PSSpecifier groupSpecifierWithName:@"律动特效"];
            [g setProperty:[NSString stringWithFormat:@"设置构建失败：%@",e.reason?:e.name] forKey:@"footerText"];
            _specifiers=[NSMutableArray arrayWithObject:g];
        }
    }
    return _specifiers;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv {return [self diFXSections].count;}
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    NSArray *groups=[self diFXSections];return section<groups.count?[groups[section] count]:0;
}
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)section {return [self diFXHeader:section].name;}
- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)section {return [[self diFXHeader:section] propertyForKey:@"footerText"];}
- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip {
    return [[self diFXSpecifier:ip] propertyForKey:@"range"]?62:54;
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    PSSpecifier *sp=[self diFXSpecifier:ip];
    UITableViewCell *cell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    if(!sp)return cell;
    cell.textLabel.text=sp.name;cell.textLabel.textColor=UIColor.labelColor;
    cell.textLabel.font=[UIFont systemFontOfSize:16];cell.selectionStyle=UITableViewCellSelectionStyleNone;
    NSString *key=[sp propertyForKey:@"key"];
    @try{
        if([sp propertyForKey:@"diMode315"]){
            UISegmentedControl *control=[[UISegmentedControl alloc]initWithItems:@[@"自定义",@"跟随",@"渐变"]];
            id value=diFxReadSized(key);NSInteger mode=[value respondsToSelector:@selector(integerValue)]?[value integerValue]:2;
            control.selectedSegmentIndex=MAX(0,MIN(2,mode));
            control.frame=CGRectMake(0,0,MIN(250,tv.bounds.size.width*.57),32);
            objc_setAssociatedObject(control,"diFXSp",sp,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [control addTarget:self action:@selector(diFXMode:) forControlEvents:UIControlEventValueChanged];cell.accessoryView=control;
        }else if(sp.cellType==PSSwitchCell){
            UISwitch *control=[UISwitch new];id value=diFxReadSized(key)?:[sp propertyForKey:@"default"];
            control.on=[value respondsToSelector:@selector(boolValue)]?[value boolValue]:NO;
            objc_setAssociatedObject(control,"diFXSp",sp,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [control addTarget:self action:@selector(diFXSwitch:) forControlEvents:UIControlEventValueChanged];cell.accessoryView=control;
        }else if([sp propertyForKey:@"range"]){
            NSDictionary *range=[sp propertyForKey:@"range"];
            UIView *box=[[UIView alloc]initWithFrame:CGRectMake(0,0,MAX(280,tv.bounds.size.width-40),62)];
            box.autoresizingMask=UIViewAutoresizingFlexibleWidth;
            CGFloat width=box.bounds.size.width;
            UILabel *title=[[UILabel alloc]initWithFrame:CGRectMake(8,0,135,62)];title.font=[UIFont systemFontOfSize:14];title.text=sp.name;
            UISlider *slider=[[UISlider alloc]initWithFrame:CGRectMake(168,12,MAX(40,width-248),38)];slider.tag=1;
            slider.minimumValue=[range[@"min"] floatValue];slider.maximumValue=[range[@"max"] floatValue];
            id value=diFxReadSized(key)?:[sp propertyForKey:@"default"];slider.value=[value respondsToSelector:@selector(floatValue)]?[value floatValue]:slider.minimumValue;
            UILabel *number=[[UILabel alloc]initWithFrame:CGRectMake(width-52,0,48,62)];number.tag=2;number.font=[UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];number.textAlignment=NSTextAlignmentRight;
            double step=[self diFXStepForKey:key];number.text=[NSString stringWithFormat:step>=1?@"%.0f":@"%.2f",slider.value];
            for(NSNumber *sign in @[@(-1),@1]){
                UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];button.tag=sign.integerValue<0?3:4;
                button.frame=CGRectMake(sign.integerValue<0?140:width-78,12,28,38);
                [button setTitle:sign.integerValue<0?@"−":@"+" forState:UIControlStateNormal];button.titleLabel.font=[UIFont systemFontOfSize:23];
                objc_setAssociatedObject(button,"diFXSp",sp,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [button addTarget:self action:@selector(diFXStep:) forControlEvents:UIControlEventTouchUpInside];[box addSubview:button];
            }
            objc_setAssociatedObject(slider,"diFXSp",sp,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [slider addTarget:self action:@selector(diFXDrag:) forControlEvents:UIControlEventValueChanged];
            [slider addTarget:self action:@selector(diFXCommit:) forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];
            [box addSubview:title];[box addSubview:slider];[box addSubview:number];[cell.contentView addSubview:box];cell.textLabel.text=nil;
        }else if([sp propertyForKey:@"diColorKey"]){
            NSString *hex=[sp propertyForKey:@"diColorHex"];UIColor *color=diColorFromHexStr(hex,UIColor.whiteColor);
            UIView *chip=[[UIView alloc]initWithFrame:CGRectMake(0,0,28,28)];chip.backgroundColor=color;chip.layer.cornerRadius=14;chip.layer.borderWidth=.5;chip.layer.borderColor=UIColor.separatorColor.CGColor;cell.accessoryView=chip;
            cell.textLabel.text=[sp propertyForKey:@"diColorTitle315"]?:sp.name;cell.textLabel.textColor=UIColor.systemBlueColor;
            CGFloat a=CGColorGetAlpha(color.CGColor);cell.detailTextLabel.text=[NSString stringWithFormat:@"%@ · %.0f%%",hex?:@"",a*100];cell.detailTextLabel.font=[UIFont systemFontOfSize:12];cell.selectionStyle=UITableViewCellSelectionStyleDefault;
        }else{cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;cell.textLabel.textColor=UIColor.systemBlueColor;cell.selectionStyle=UITableViewCellSelectionStyleDefault;}
    }@catch(NSException *e){diStep(@"[律动设置315] cell exception row=%ld section=%ld %@ %@",(long)ip.row,(long)ip.section,e.name,e.reason?:@"");cell.detailTextLabel.text=@"加载失败";}
    return cell;
}
- (void)tableView:(UITableView *)tv willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)ip {
    // This page uses its own native controls. Do not run the legacy slider-cell renderer.
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    PSSpecifier *sp=[self diFXSpecifier:ip];[tv deselectRowAtIndexPath:ip animated:YES];
    if([sp propertyForKey:@"diColorKey"]){[self diPickFxColor:sp];return;}
    SEL action=sp.buttonAction;
    if(action && [self respondsToSelector:action])((void(*)(id,SEL,id))objc_msgSend)(self,action,sp);
}
- (void)diFXOpenCustomMask:(PSSpecifier *)sp {
    DIPlayerMaskPicker *picker=[DIPlayerMaskPicker new];
    diStep(@"[遮罩319] 打开自定义素材列表");
    [self.navigationController pushViewController:picker animated:YES];
}
- (double)diFXStepForKey:(NSString *)key {
    if([key containsString:@"Count"])return 1;
    if([key hasPrefix:@"RhythmParticleAlpha"])return .01;
    return .05;
}
- (void)diFXWrite:(id)value specifier:(PSSpecifier *)sp {
    NSString *key=[sp propertyForKey:@"key"];if(![key isKindOfClass:NSString.class]||!key.length)return;
    CFPreferencesSetAppValue((__bridge CFStringRef)key,(__bridge CFPropertyListRef)value,(__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    if([key hasPrefix:@"PlayerMask"] || [key isEqualToString:@"LockScreenAvatarOn"])postReload();
    diPostFxTune();
    diStep(@"[律动设置319] 写入 %@=%@",key,value);
}
- (void)diFXSwitch:(UISwitch *)control {[self diFXWrite:@(control.on) specifier:objc_getAssociatedObject(control,"diFXSp")];}
- (void)diFXMode:(UISegmentedControl *)control {[self diFXWrite:@(control.selectedSegmentIndex) specifier:objc_getAssociatedObject(control,"diFXSp")];}
- (void)diFXDrag:(UISlider *)slider {
    PSSpecifier *sp=objc_getAssociatedObject(slider,"diFXSp");double step=[self diFXStepForKey:[sp propertyForKey:@"key"]];
    double value=MAX(slider.minimumValue,MIN(slider.maximumValue,round(slider.value/step)*step));
    ((UILabel *)[slider.superview viewWithTag:2]).text=[NSString stringWithFormat:step>=1?@"%.0f":@"%.2f",value];
}
- (void)diFXCommit:(UISlider *)slider {
    PSSpecifier *sp=objc_getAssociatedObject(slider,"diFXSp");double step=[self diFXStepForKey:[sp propertyForKey:@"key"]];
    double value=MAX(slider.minimumValue,MIN(slider.maximumValue,round(slider.value/step)*step));slider.value=value;
    [self diFXWrite:@(value) specifier:sp];[self diFXDrag:slider];
}
- (void)diFXStep:(UIButton *)button {
    UISlider *slider=[button.superview viewWithTag:1];if(![slider isKindOfClass:UISlider.class])return;
    PSSpecifier *sp=objc_getAssociatedObject(button,"diFXSp");double step=[self diFXStepForKey:[sp propertyForKey:@"key"]];
    slider.value=MAX(slider.minimumValue,MIN(slider.maximumValue,slider.value+(button.tag==3?-step:step)));[self diFXCommit:slider];
}


/* 3.0.57: 颜色不再"三态循环锁死"。
   只有两个来源: 跟随封面 / 自定义颜色; 「流光」是独立开关。
   自定义色用系统取色盘(iOS 14+ 的 UIColorPickerViewController): 色谱、色卡、吸管、
   十六进制全都有, 你想选什么就是什么 —— 不再受八个预设色限制。 */
static NSString *diModeName(int m) {
    return m == 0 ? @"跟随封面" : @"自定义";
}
- (int)diModeValue:(NSString *)key {
    /* 3.0.66: 尺寸键读不到回落原键 */
    id v = diFxReadSized(key);
    int m = v ? [v intValue] : 0;
    if (m < 0) m = 0;
    return m == 0 ? 0 : 1;      /* 旧值 2(流光) 归到"自定义", 流光改由开关控制 */
}
- (PSSpecifier *)modeSpec:(NSString *)title key:(NSString *)key {
    int m = [self diModeValue:key];
    NSString *label = [NSString stringWithFormat:@"%@  ·  %@", title, diModeName(m)];
    PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:label target:self
        set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
    [sp setProperty:key forKey:@"diModeKey"];
    sp.buttonAction = @selector(diCycleMode:);
    return sp;
}
- (void)diCycleMode:(PSSpecifier *)sp {
    NSString *key = [sp propertyForKey:@"diModeKey"];
    int m = ([self diModeValue:key] + 1) % 2;      /* 3.0.57: 两态循环 */
    CFPreferencesSetAppValue((__bridge CFStringRef)key,
                             (__bridge CFPropertyListRef)@(m),
                             (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    if (diIsFxKey(key)) diPostFxTune(); else postReload();
    [self reloadSpecifiers];
    diStep(@"颜色来源: %@", diModeName(m));
}

/* ===== 3.0.83: 频谱条样式 =====
   3.0.115: 共 11 种 —— 原有 柱状/点阵/镜像/峰值/尖刺/斜切 + 萤火/星轨/胶囊/霓虹/双子。
   3.0.114 新增的 声呐/波浪/雨帘 已按用户要求删除, 域里留着也回落柱状。
   3.0.111 里新增的 绸带/山峦/脉冲/阶梯 已按用户要求删除, 域里留着也回落柱状。
   用**不分尺寸的原键** —— 样式对每个播放器尺寸都该一致。 */
static NSString *diBarStyleLabel(int s) {
    switch (s) {
        case 0:  return @"柱状";
        case 1:  return @"点阵";
        case 2:  return @"镜像";
        case 4:  return @"峰值";
        case 5:  return @"尖刺";
        case 6:  return @"斜切";
        case 10: return @"萤火";
        case 14: return @"星轨";
        case 15: return @"胶囊";
        case 16: return @"霓虹";
        case 17: return @"双子";
        default:return @"柱状";
    }
}
static BOOL diBarStyleOK(int s) {
    switch (s) {
        case 0: case 1: case 2: case 4: case 5: case 6:
        case 10: case 14: case 15: case 16: case 17: return YES;
        default: return NO;
    }
}
- (int)diBarStyleIndex {
    id v = diFxReadSized(@"SpectrumStyle");
    int s = v ? [v intValue] : 0;
    if (s < 0) s = 0;
    if (!diBarStyleOK(s)) s = 0;
    return s;
}
- (PSSpecifier *)barStyleSpec {
    NSString *label=[NSString stringWithFormat:@"样式图示 · %@",diBarStyleLabel([self diBarStyleIndex])];
    PSSpecifier *sp=[PSSpecifier preferenceSpecifierNamed:label target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
    sp.buttonAction=@selector(diOpenSpectrumPreview:);return sp;
}
- (void)diOpenSpectrumPreview:(PSSpecifier *)sp {
    (void)sp;Class c=NSClassFromString(@"DISpectrumStaticController");
    if(c)[self.navigationController pushViewController:[[c alloc]init] animated:YES];
}

/* 3.0.57: 当前色值(供行标题显示) */
- (NSString *)fxHexForKey:(NSString *)key def:(NSString *)def {
    if (!key.length) return def;
    /* 3.0.66: 尺寸键读不到回落原键 */
    id v = diFxReadSized(key);
    if ([v isKindOfClass:NSString.class] && [(NSString *)v length]) return v;
    return def;
}

/* 一行 = 一个颜色槽, 点开系统取色盘, 选完立刻生效 */
- (PSSpecifier *)fxColorSpec:(NSString *)title key:(NSString *)key def:(NSString *)def modeKey:(NSString *)mk {
    NSString *hex = [self fxHexForKey:key def:def];
    NSString *upper = [hex uppercaseString];
    if (![upper hasPrefix:@"#"]) upper = [@"#" stringByAppendingString:upper];
    PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:[NSString stringWithFormat:@"%@   %@", title, upper]
                                                     target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
    [sp setProperty:key forKey:@"diColorKey"];
    if ([mk isKindOfClass:NSString.class] && mk.length) [sp setProperty:mk forKey:@"diColorModeKey"];
    [sp setProperty:upper forKey:@"diColorHex"];    /* 3.0.58: 行尾色块用 */
    [sp setProperty:title forKey:@"diColorTitle315"];
    sp.buttonAction = @selector(diPickFxColor:);
    return sp;
}

- (void)diPickFxColor:(PSSpecifier *)sp {
    NSString *key = [sp propertyForKey:@"diColorKey"];
    NSString *mk = [sp propertyForKey:@"diColorModeKey"];
    if (!key.length) return;
    if (@available(iOS 14.0, *)) {
        UIColorPickerViewController *p = [[UIColorPickerViewController alloc] init];
        p.selectedColor = diColorFromHexStr([self fxHexForKey:key def:@"#FFFFFF"], UIColor.whiteColor);
        p.supportsAlpha = YES;
        p.title = key;
        /* delegate 必须强持有到面板关掉为止, 否则回调直接丢 */
        DIFxColorBridge *b = [DIFxColorBridge new];
        b.key = key;
        b.modeKey = mk;
        b.page = self;
        gDIFxColorBridge = b;
        p.delegate = b;
        p.modalPresentationStyle = UIModalPresentationPageSheet;
        [self presentViewController:p animated:YES completion:nil];
    } else {
        [self diOpenFxPickerKeyA:key keyB:nil title:@"颜色"];
    }
}

/* 3.0.57: 流光开关 —— 在"自定义颜色"基础上缓慢转色相。
   走自己的 setter: 只发轻量 fxtune 通知, 不触发 SpringBoard 全量刷新(那样会闪一下)。 */
- (PSSpecifier *)fxFlowSpec:(NSString *)title key:(NSString *)key {
    PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:title target:self
        set:@selector(diSetFxBool:specifier:) get:@selector(readPreferenceValue:)
        detail:nil cell:PSSwitchCell edit:nil];
    [sp setProperty:key forKey:@"key"];
    [sp setProperty:kDomain forKey:@"defaults"];
    [sp setProperty:@NO forKey:@"default"];
    return sp;
}

- (void)diSetFxBool:(id)value specifier:(PSSpecifier *)sp {
    NSString *key = [sp propertyForKey:@"key"];
    if (!key.length) return;
    CFPreferencesSetAppValue((__bridge CFStringRef)key,
                             (__bridge CFPropertyListRef)@([value boolValue]),
                             (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    diPostFxTune();
    diStep(@"%@ = %d", key, [value boolValue] ? 1 : 0);
}

/* 3.0.45: 播放器域滑杆(与 DIPlayerEntryPage 同一套, 保留两位小数) */
- (PSSpecifier *)npSlider:(NSString *)label key:(NSString *)key
                      def:(double)def mn:(double)mn mx:(double)mx {
    PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:label target:self
        set:@selector(npSetValue:specifier:) get:@selector(npReadValue:)
        detail:nil cell:PSSliderCell edit:nil];
    Class sc = Nil;
    (void)sc; // native UIKit controls on this page
    [sp setProperty:self forKey:@"diTarget"];
    [sp setProperty:label forKey:@"diLabel"];
    [sp setProperty:key forKey:@"key"];
    [sp setProperty:kDomain forKey:@"defaults"];
    [sp setProperty:@(def) forKey:@"default"];
    [sp setProperty:@(mn) forKey:@"min"];
    [sp setProperty:@(mx) forKey:@"max"];
    [sp setProperty:@{ @"min": @(mn), @"max": @(mx), @"label": label } forKey:@"range"];
    return sp;
}

- (id)npReadValue:(PSSpecifier *)sp {
    NSString *key = [sp propertyForKey:@"key"];
    if (!key.length) return [sp propertyForKey:@"default"];
    /* 3.0.66: 尺寸键(带 @)读不到时回落原键; 普通键行为不变 */
    id v = diFxReadSized(key);
    return v ?: [sp propertyForKey:@"default"];
}

- (void)npSetValue:(id)value specifier:(PSSpecifier *)sp {
    NSString *key = [sp propertyForKey:@"key"];
    if (!key.length) return;
    double v = [value doubleValue];
    NSDictionary *range = [sp propertyForKey:@"range"];
    if (range) {
        double mn = [range[@"min"] doubleValue], mx = [range[@"max"] doubleValue];
        if (v < mn) v = mn;
        if (v > mx) v = mx;
    }
    /* 3.0.56: 支持 0.1 这类步进(粒子大小); 没设步进就保持两位小数 */
    double step = 0.01;
    NSNumber *st = [sp propertyForKey:@"diStep"];
    if ([st isKindOfClass:NSNumber.class] && st.doubleValue > 0.0) step = st.doubleValue;
    double ov = diStepForKeyOverride(key);       /* 3.0.60: key 兜底, 不依赖 specifier */
    if (ov > 0.0) step = ov;
    v = round(v / step) * step;
    v = round(v * 1000.0) / 1000.0;
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)@(v),
                             (__bridge CFStringRef)kDomain);
    /* 特效键不落盘同步(拖动时每秒几十次 fsync 会卡设置页), 由 cfprefsd 异步落盘 */
    if (diIsFxKey(key)) diPostFxTune();               /* 轻量: 只重读特效参数 */
    else notify_post("com.local.playerexact/artwork-changed");
}



- (NSArray *)colorRows:(NSString *)key {
    NSMutableArray *rows = [NSMutableArray array];
    NSArray<NSString *> *hexes = diFxHexes();
    NSArray<NSString *> *names = diFxColorNames();
    /* 3.0.66: 尺寸键读不到回落原键 */
    NSString *cur = diFxReadSized(key);
    if (![cur isKindOfClass:NSString.class]) cur = nil;
    NSArray<NSString *> *dots = @[@"🟠", @"🟣", @"🔴", @"🔵", @"🟢", @"🟡", @"💗", @"⚪"];
    for (NSUInteger i = 0; i < hexes.count && i < names.count; i++) {
        BOOL on = [cur isEqualToString:hexes[i]];
        /* 3.0.51: 排版收干净 —— 一行只有"色点 名称 选中勾", HEX 不再占半行 */
        NSString *label = [NSString stringWithFormat:@"%@  %@%@",
                           dots.count > i ? dots[i] : @"●", names[i],
                           on ? @"   ✓" : @""];
        PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:label target:self
            set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
        [sp setProperty:hexes[i] forKey:@"hexValue"];
        [sp setProperty:key forKey:@"colorKey"];
        [sp setButtonAction:@selector(pickColor:)];
        [rows addObject:sp];
    }
    return rows;
}

- (void)pickColor:(PSSpecifier *)sp {
    NSString *hex = [sp propertyForKey:@"hexValue"];
    NSString *key = [sp propertyForKey:@"colorKey"];
    if ([hex isKindOfClass:NSString.class] && hex.length && [key isKindOfClass:NSString.class]) {
        CFPreferencesSetAppValue((__bridge CFStringRef)key,
                                 (__bridge CFPropertyListRef)hex,
                                 (__bridge CFStringRef)kDomain);
        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
        notify_post("com.local.playerexact/artwork-changed");
        [self.navigationController popViewControllerAnimated:YES];
        _specifiers = nil;
        [self reloadSpecifiers];   /* 下次进页 ✓ 标记已刷新 */
        return;
    }
    _specifiers = nil;
    [self reloadSpecifiers];
}

/* 3.0.56: 环 / 粒子 / 频谱条的颜色都走"真正的取色面板"(预设色卡 + 渐变预览 +
   自定义色值), 与"文字颜色"同一个 DIColorPick, 不再是八个写死的色点。
   一个面板选两个色 = 渐变起始/结束; 只填一个色 = 纯色。 */
- (void)diOpenFxPickerKeyA:(NSString *)a keyB:(NSString *)b title:(NSString *)t {
    @try {
        Class cls = NSClassFromString(@"DIColorPick");
        if (!cls) { diStep(@"配色: 类缺失"); return; }
        UIViewController *vc = [[cls alloc] initWithNibName:nil bundle:nil];
        [vc setValue:a forKey:@"prefKey"];
        [vc setValue:b forKey:@"prefKeyB"];
        NSString *mk = nil;
        if ([a hasPrefix:@"Particle"]) mk = @"ParticleColorMode";
        else if ([a hasPrefix:@"Spectrum"]) mk = @"SpectrumColorMode";
        else if ([a hasPrefix:@"Album"]) mk = @"RingColorMode";
        if (mk.length) [vc setValue:mk forKey:@"modeKey"];
        diPushPanel(vc, t, nil);
    } @catch (NSException *e) {
        diStep(@"配色: 打开失败 %@", e.reason ?: @"(未知)");
    }
}
- (void)diPickRingColors:(PSSpecifier *)sp {
    [self diOpenFxPickerKeyA:@"AlbumColorA" keyB:@"AlbumColorB" title:@"环颜色"];
}
- (void)diPickParticleColors:(PSSpecifier *)sp {
    [self diOpenFxPickerKeyA:@"ParticleColorA" keyB:@"ParticleColorB" title:@"粒子颜色"];
}
- (void)diPickSpectrumColors:(PSSpecifier *)sp {
    [self diOpenFxPickerKeyA:@"SpectrumColorA" keyB:@"SpectrumColorB" title:@"频谱条颜色"];
}

- (PSSpecifier *)referenceModeSpec:(NSString *)title key:(NSString *)key {
    PSSpecifier *sp=[PSSpecifier preferenceSpecifierNamed:title target:self set:@selector(setRingMode:specifier:) get:@selector(readRingMode:) detail:nil cell:PSStaticTextCell edit:nil];
    [sp setProperty:diFxSizedKey(key) forKey:@"key"];
    [sp setProperty:@YES forKey:@"diMode315"];
    [sp setProperty:@[@0,@1,@2] forKey:@"values"];
    [sp setProperty:@[@"自定义",@"跟随",@"渐变"] forKey:@"titlesValues"];
    return sp;
}
- (id)readRingMode:(PSSpecifier *)sp {
    id v=diFxReadSized([sp propertyForKey:@"key"]);return [v respondsToSelector:@selector(integerValue)]?@(MAX(0,MIN(2,[v integerValue]))):@2;
}
- (void)setRingMode:(id)value specifier:(PSSpecifier *)sp {
    NSString *key=[sp propertyForKey:@"key"];
    CFPreferencesSetAppValue((__bridge CFStringRef)key,(__bridge CFPropertyListRef)value,(__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);diPostFxTune();
}
- (PSSpecifier *)ringModeSpec {
    PSSpecifier *sp=[PSSpecifier preferenceSpecifierNamed:@"选择模式" target:self set:@selector(setRingMode:specifier:) get:@selector(readRingMode:) detail:nil cell:PSSegmentCell edit:nil];
    [sp setProperty:diFxSizedKey(@"AlbumRingDisplayMode") forKey:@"key"];
    [sp setProperty:@[@0,@1,@2] forKey:@"values"];
    [sp setProperty:@[@"自定义",@"跟随",@"渐变"] forKey:@"titlesValues"];
    return sp;
}
- (NSArray *)buildSpecifiers {
    /* 3.0.66: 所有键都按当前播放器尺寸落键(AlbumBeatScale@3x2 这种形态) ——
       "应用那个尺寸设置的就当前尺寸保存"。读端(Tweak)对没写过的尺寸键会回落原键。 */
    NSMutableArray *specs = [NSMutableArray array];
    [specs addObject:[self groupSpec:@"专辑律动" footer:@"专辑律动幅度可自由调节，建议 1.0 左右；与粒子共享同一鼓点缩放，不额外叠加粒子弹跳。"]];
    [specs addObject:[self switchSpec:@"启用律动特效" key:diFxSizedKey(@"AlbumEffectsOn") def:@YES]];
    [specs addObject:[self switchSpec:@"启用律动专辑环" key:diFxSizedKey(@"AlbumRingOn") def:@YES]];
    [specs addObject:[self referenceModeSpec:@"选择模式" key:@"AlbumRingDisplayMode"]];
    [specs addObject:[self npSlider:@"律动强度" key:diFxSizedKey(@"AlbumRhythmStrength") def:0.90 mn:0.3 mx:2.5]];
    [specs addObject:[self fxColorSpec:@"渐变起始色" key:diFxSizedKey(@"AlbumColorA") def:@"#E59971" modeKey:nil]];
    [specs addObject:[self fxColorSpec:@"渐变结束色" key:diFxSizedKey(@"AlbumColorB") def:@"#948FFF" modeKey:nil]];
    [specs addObject:[self switchSpec:@"专辑跟随律动" key:diFxSizedKey(@"AlbumRhythmOn") def:@YES]];
    [specs addObject:[self npSlider:@"专辑律动幅度" key:diFxSizedKey(@"AlbumBeatScale") def:0.70 mn:0.3 mx:2.5]];
    [specs addObject:[self groupSpec:@"律动粒子" footer:@"不建议使用太多粒子，可能会影响流畅度。"]];
    [specs addObject:[self switchSpec:@"启用律动粒子" key:diFxSizedKey(@"AlbumParticlesOn") def:@YES]];
    [specs addObject:[self referenceModeSpec:@"选择模式" key:@"AlbumParticleDisplayMode"]];
    [specs addObject:[self npSlider:@"粒子数量" key:diFxSizedKey(@"AlbumParticleCount2") def:25 mn:4 mx:48]];
    [specs addObject:[self npSlider:@"粒子透明" key:diFxSizedKey(@"RhythmParticleAlpha") def:0.74 mn:0.1 mx:1.0]];
    [specs addObject:[self fxColorSpec:@"渐变起始色" key:diFxSizedKey(@"ParticleColorA") def:@"#FFFFBC" modeKey:nil]];
    [specs addObject:[self fxColorSpec:@"渐变结束色" key:diFxSizedKey(@"ParticleColorB") def:@"#BFCDF8" modeKey:nil]];

    [specs addObject:[self groupSpec:@"专辑头像遮罩" footer:nil]];
    [specs addObject:[self switchSpec:@"启用头像遮罩" key:kDIPlayerMaskOnKey def:@NO]];
    [specs addObject:[self switchSpec:@"启用锁屏头像" key:@"LockScreenAvatarOn" def:@NO]];
    {PSSpecifier *custom=[PSSpecifier preferenceSpecifierNamed:@"自定义遮罩素材" target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
    custom.buttonAction=@selector(diFXOpenCustomMask:);[specs addObject:custom];}
    [specs addObject:[self npSlider:@"头像大小" key:diFxSizedKey(@"AlbumGroupSize") def:1.0 mn:0.65 mx:1.15]];
    [specs addObject:[self groupSpec:@"专辑进度环" footer:@"根据歌曲实际播放进度绘制，暂停保留位置；没有时长的直播不显示。"]];
    [specs addObject:[self switchSpec:@"启用专辑进度环" key:diFxSizedKey(@"ArtworkProgressRingEnabled") def:@NO]];
    [specs addObject:[self npSlider:@"进度环宽度" key:diFxSizedKey(@"ArtworkRingWidth") def:3.0 mn:0.5 mx:10.0]];
    [specs addObject:[self fxColorSpec:@"进度环颜色" key:diFxSizedKey(@"ArtworkRingColor") def:@"#BFCDBA" modeKey:diFxSizedKey(@"ProgressRingColorMode")]];

    [specs addObject:[self groupSpec:@"频谱条" footer:nil]];
    [specs addObject:[self switchSpec:@"启用频谱条" key:diFxSizedKey(@"AlbumBarsOn") def:@YES]];
    /* 3.0.112: 频谱条样式 —— 8 种画法点选(柱状/点阵/镜像/峰值/尖刺/斜切/萤火/星轨) */
    [specs addObject:[self barStyleSpec]];
    [specs addObject:[self npSlider:@"根数" key:diFxSizedKey(@"AlbumBarsCount") def:40 mn:8 mx:64]];
    [specs addObject:[self npSlider:@"频谱条高度" key:diFxSizedKey(@"AlbumBarsHeight") def:13.0 mn:4.0 mx:40.0]];
    [specs addObject:[self npSlider:@"宽度" key:diFxSizedKey(@"AlbumBarsWidth") def:3.0 mn:1.0 mx:8.0]];
    [specs addObject:[self npSlider:@"左右位移" key:diFxSizedKey(@"AlbumBarsOffset") def:0.0 mn:-120.0 mx:120.0]];
    [specs addObject:[self npSlider:@"上下位移" key:diFxSizedKey(@"AlbumBarsOffsetY") def:0.0 mn:-150.0 mx:150.0]];
    [specs addObject:[self modeSpec:@"颜色来源" key:diFxSizedKey(@"SpectrumColorMode")]];
    [specs addObject:[self fxColorSpec:@"起始颜色" key:diFxSizedKey(@"SpectrumColorA") def:@"#9A8AFF" modeKey:diFxSizedKey(@"SpectrumColorMode")]];
    [specs addObject:[self fxColorSpec:@"结束颜色" key:diFxSizedKey(@"SpectrumColorB") def:@"#6BB8FF" modeKey:diFxSizedKey(@"SpectrumColorMode")]];
    [specs addObject:[self fxFlowSpec:@"流光(颜色缓慢流动)" key:diFxSizedKey(@"SpectrumFlowOn")]];
    return specs;
}
@end


/* ===== 3.2.62: 取色盘恢复原生弹窗卡片(不再变成全屏二级页) =====
   3.2.18~3.2.61 为了避开 sheet 弹出时的黑色遮罩/补背景色, 把系统取色盘
   UIColorPickerViewController 强行改成 FullScreen 并包了一层 UINavigationController
   + 右上角「完成」, 结果点颜色行像"进入了一个新的二级页", 和系统/以前的行为不一样。
   现在恢复原生弹窗: 保持 pageSheet/formSheet 的底部卡片, 可下滑关闭, delegate 回调
   colorPickerViewControllerDidFinish: 照常收尾; 为了不回到当年的黑色遮罩, 把
   largestUndimmedDetentIdentifier 设为 Large(面板背后不再铺黑色暗化层, 背景页仍可见),
   并显示顶部抓手提示可下拉关闭。不包裹导航控制器, 也不改任何布局。 */
@interface UIViewController (DIColorPickerSheet)
@end
@implementation UIViewController (DIColorPickerSheet)
+ (void)load {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Method a = class_getInstanceMethod(self, @selector(presentViewController:animated:completion:));
        Method b = class_getInstanceMethod(self, @selector(di_presentViewControllerSheet:animated:completion:));
        if (a && b) method_exchangeImplementations(a, b);
    });
}
- (void)di_presentViewControllerSheet:(UIViewController *)vc animated:(BOOL)animated completion:(void (^)(void))completion {
    if ([vc isKindOfClass:UIColorPickerViewController.class]) {
        id del = ((UIColorPickerViewController *)vc).delegate;
        NSString *dn = del ? NSStringFromClass([del class]) : @"";
        BOOL ours = [dn hasPrefix:@"o2"] || [dn hasPrefix:@"DI"];
        if (!ours) {
            NSString *sn = NSStringFromClass(self.class);
            if ([sn containsString:@"o2"] || [sn hasPrefix:@"DI"] || [sn containsString:@"DriftIsland"]) ours = YES;
        }
        if (ours) {
            if (vc.modalPresentationStyle == UIModalPresentationFullScreen)
                vc.modalPresentationStyle = UIModalPresentationPageSheet;
            if (@available(iOS 15.0, *)) {
                UISheetPresentationController *sh = vc.sheetPresentationController;
                if (sh) {
                    sh.prefersGrabberVisible = YES;
                    sh.largestUndimmedDetentIdentifier = UISheetPresentationControllerDetentIdentifierLarge;
                }
            }
        }
    }
    [self di_presentViewControllerSheet:vc animated:animated completion:completion];
}
@end

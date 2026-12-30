// [Tweak.mm 行 31-31]
static double gDIHuePhase=0.0;

// [Tweak.mm 行 43-43]
static NSString *const kMaterialDir = @"/var/mobile/灵动岛";

// [Tweak.mm 行 49-57]
static NSArray *diSortedStrs(NSArray *arr) {
    if (![arr isKindOfClass:NSArray.class]) return @[];
    return [arr sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        NSString *sa = [a isKindOfClass:NSString.class] ? a : @"";
        NSString *sb = [b isKindOfClass:NSString.class] ? b : @"";
        return [sa compare:sb options:NSCaseInsensitiveSearch | NSNumericSearch];
    }];
}

// [Tweak.mm 行 59-59]
static BOOL logEnabled; // 日志开关

// [Tweak.mm 行 60-60]
static NSInteger gDIPlayRateState=-1;

// [Tweak.mm 行 77-77]
static BOOL gScreenOff328=NO; // independent display-power gate, no polling

// [Tweak.mm 行 78-78]
static BOOL gLocked = NO; // 锁屏状态: 锁屏期间所有岛视频/帧率动画全停(锁屏界面组件也是岛视图, 不停会一直亮屏)

// [Tweak.mm 行 107-107]
static BOOL diParticleExtraBeat=NO;

// [Tweak.mm 行 151-151]
static double diAlbumGroupSize=1.0;          // 专辑律动幅度

// [Tweak.mm 行 156-157]
static UIColor *gDIParticleColA = nil;

// [Tweak.mm 行 158-158]
static UIColor *gDIParticleColB = nil;

// [Tweak.mm 行 163-166]
static const BOOL diIslandEffectsAvailable = YES; // 3.1.33 restores native island beat/particle bridge

// [Tweak.mm 行 213-234]
static NSDateFormatter *diLogDF(void) {
    static NSDateFormatter *df = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        df = [NSDateFormatter new];
        df.dateFormat = @"yyyy-MM-dd HH:mm:ss";
        df.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
        df.timeZone = [NSTimeZone localTimeZone];
    });
    return df;
}

// [Tweak.mm 行 235-245]
static NSString *diLogPath(void) {
    static NSString *path = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath:kMaterialDir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions: @0777} error:NULL];
        path = [kMaterialDir stringByAppendingPathComponent:@"driftisland.log"];
        [fm setAttributes:@{NSFilePosixPermissions: @0666} ofItemAtPath:path error:NULL];
    });
    return path;
}

// [Tweak.mm 行 246-246]
static NSFileHandle *gDILogHandle = nil;   /* 3.0.18: 常驻句柄(截断后置 nil 重开) */

// [Tweak.mm 行 247-252]
static NSFileHandle *diLogHandle(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ gDILogHandle = [NSFileHandle fileHandleForWritingAtPath:diLogPath()]; });
    if (!gDILogHandle) gDILogHandle = [NSFileHandle fileHandleForWritingAtPath:diLogPath()];   /* 文件被删后重开 */
    return gDILogHandle;
}

// [Tweak.mm 行 258-261]
static NSString *gDILogCurFmt = nil;

// [Tweak.mm 行 262-262]
static NSString *gDILogDropFmt = nil;

// [Tweak.mm 行 263-263]
static BOOL gDILogBypass = NO;

// [Tweak.mm 行 264-292]
static BOOL diLogGate(void) {
    static int n = 0; static int dropped = 0;
    static CFAbsoluteTime sec = 0;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - sec >= 1.0) {
        int d = dropped;
        NSString *src = gDILogDropFmt;
        dropped = 0;
        gDILogDropFmt = nil;
        sec = now;
        n = 0;
        if (d > 0) {
            @try {
                NSString *head = src.length > 120 ? [src substringToIndex:120] : src;
                NSString *line = [NSString stringWithFormat:@"[%@] [现场] (上一秒省略 %d 行重复日志, 刷屏源格式串: %@)\n",
                                  [diLogDF() stringFromDate:[NSDate date]], d, head ?: @"<空>"];
                diLogWrite(line);
            } @catch (__unused NSException *e) {}
        }
    }
    if (gDILogBypass) return YES;
    if (n >= 25) {
        if (dropped == 0) gDILogDropFmt = gDILogCurFmt;
        dropped++;
        return NO;
    }
    n++;
    return YES;
}

// [Tweak.mm 行 293-323]
static void diLogWrite(NSString *out) {
    NSFileHandle *h = diLogHandle();
    NSData *d = [out dataUsingEncoding:NSUTF8StringEncoding];
    if (!h) { [out writeToFile:diLogPath() atomically:YES encoding:NSUTF8StringEncoding error:NULL]; return; }
    @try { [h seekToEndOfFile]; [h writeData:d]; } @catch (__unused NSException *e) { gDILogHandle = nil; }
    /* 大小上限: 每 10 秒查一次; 超限保留末尾 200KB(不再用单行覆盖整个文件) */
    static CFAbsoluteTime tCap = 0;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - tCap > 10.0) {
        tCap = now;
        NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:diLogPath() error:NULL];
        unsigned long long sz = attr ? [attr[NSFileSize] unsignedLongLongValue] : 0;
        if (sz > 512 * 1024) {
            unsigned long long keep = 200 * 1024;
            NSFileHandle *rh = [NSFileHandle fileHandleForReadingAtPath:diLogPath()];
            if (rh) {
                @try {
                    [rh seekToFileOffset:sz - keep];
                    NSData *tail = [rh readDataToEndOfFile];
                    [rh closeFile];
                    NSString *mark = @"[日志] 超过 512KB, 已截断保留末尾 200KB\n";
                    NSMutableData *nd = [NSMutableData data];
                    [nd appendData:[mark dataUsingEncoding:NSUTF8StringEncoding]];
                    if (tail) [nd appendData:tail];
                    [nd writeToFile:diLogPath() atomically:YES];
                    gDILogHandle = nil;   /* 旧句柄指向被替换的文件, 置空让下次重开 */
                } @catch (__unused NSException *e) {}
            }
        }
    }
}

// [Tweak.mm 行 327-336]
static void DLog(NSString *fmt, ...) {
    if (!logEnabled) return; // 日志开关关闭时不生成
    gDILogCurFmt = fmt;
    if (!diLogGate()) return;
    va_list args; va_start(args, fmt);
    NSString *line = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);
    NSString *out = [NSString stringWithFormat:@"[%@] %@\n", [diLogDF() stringFromDate:[NSDate date]], line];
    diLogWrite(out);
}

// [Tweak.mm 行 341-349]
static void RLog(NSString *fmt, ...) {
    gDILogCurFmt = fmt;
    if (!diLogGate()) return;
    va_list args; va_start(args, fmt);
    NSString *line = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);
    NSString *out = [NSString stringWithFormat:@"[%@] [现场] %@\n", [diLogDF() stringFromDate:[NSDate date]], line];
    diLogWrite(out);
}

// [Tweak.mm 行 360-360]
static volatile const char *gDIPhase = "启动";

// [Tweak.mm 行 361-361]
static inline void diPhase(const char *p) { gDIPhase = p; }

// [Tweak.mm 行 410-425]
static void diPrefSyncOwn(void) {
    static CFTimeInterval ts = 0;
    static CFAbsoluteTime firstCall = 0;
    CFTimeInterval now = CFAbsoluteTimeGetCurrent();
    /* 3.0.27(iOS17 首装卡死): 441 实锤第一次装上/首次打开设置那一串
       [卡死] 阶段=prefs —— 设置进程首开在疯狂写偏好域, cfprefsd 被占住,
       我们主线程的 Synchronize 全部同步阻塞。注入后 15 秒内不做跨进程同步
       (走缓存默认值), 错开首开的写风暴; 之后恢复正常节流。 */
    if (firstCall == 0) firstCall = now;
    if (now - firstCall < 15.0) return;
    if (now - ts < 0.2) return;
    ts = now;
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
}

// [Tweak.mm 行 426-430]
static BOOL pBool(NSString *key, BOOL def) {
    diPrefSyncOwn();
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
    return v ? [v boolValue] : def;
}

// [Tweak.mm 行 436-440]
static NSString *pString(NSString *key) {
    diPrefSyncOwn();
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
    return [v isKindOfClass:NSString.class] ? v : nil;
}

// [Tweak.mm 行 463-463]
static BOOL enabled, smallOn = YES, expandOn = YES, spectrumOn, materialOn = YES;

// [Tweak.mm 行 465-466]
static BOOL recOn;              /* 录屏素材开关(录屏时替换小岛背景) */

// [Tweak.mm 行 468-468]
static double recScale = 1.0;   /* 录屏素材大小(绕自身中心缩放, 1.0 = 铺满矩形) */

// [Tweak.mm 行 470-470]
static BOOL smallEdgeOn = NO;

// [Tweak.mm 行 471-471]
static CGFloat smallEdgeW = 3.0;       /* 流光带宽度(pt) */

// [Tweak.mm 行 514-514]
static UIColor *gNotifyColor;

// [Tweak.mm 行 566-584]
static UIColor *diColorFromHex(NSString *hex) {
    if (!hex.length) return nil;
    NSMutableString *s = [NSMutableString stringWithString:hex];
    [s replaceOccurrencesOfString:@"#" withString:@"" options:0 range:NSMakeRange(0, s.length)];
    if (s.length < 6) return nil;
    unsigned v = 0;
    NSScanner *sc = [NSScanner scannerWithString:s];
    if (![sc scanHexInt:&v]) return nil;
    CGFloat r = ((v >> 16) & 0xFF) / 255.0;
    CGFloat g = ((v >> 8) & 0xFF) / 255.0;
    CGFloat b = (v & 0xFF) / 255.0;
    CGFloat a = 1.0;
    if (s.length >= 8) {
        unsigned av = 0;
        [[NSScanner scannerWithString:[s substringFromIndex:6]] scanHexInt:&av];
        a = (av & 0xFF) / 255.0;
    }
    return [UIColor colorWithRed:r green:g blue:b alpha:a];
}

// [Tweak.mm 行 614-671]
static CAKeyframeAnimation *diShadowCycle(NSArray<UIColor *> *cols, CGFloat baseDuration) {
    if (cols.count < 2) return nil;
    NSUInteger n = cols.count;
    NSMutableArray *vals = [NSMutableArray array];
    NSMutableArray *kers = [NSMutableArray array];
    NSMutableArray *tfs  = [NSMutableArray array];

    /* 时间轴: n 个颜色平分成 n 片。每片 = 保持(hold, 纯色停留) + 过渡(fade, 滑向下一色)。
       关键帧序列(共 2n+1 个点, keyTimes 等长, timingFunctions 共 2n 个):
         t=0            c0        ← 片0 保持起点
         t=slot*0.45    c0        ← 片0 保持终点
         t=slot*1.0     c1        ← 片0 过渡终点 = 片1 保持起点 (同一个点, 不重复添加)
         ...
         最终回到 c0              ← 无缝循环
       由于"过渡终点"与"下一片保持起点"是同一个关键帧, 所以每片实际只新增
       两个关键帧(保持起点 + 保持终点), 最后一个再补一个回绕点。 */
    CGFloat holdFrac = 0.45;
    CGFloat slot = 1.0 / (CGFloat)n;
    for (NSUInteger i = 0; i < n; i++) {
        UIColor *c = cols[i];
        CGFloat t0 = slot * (CGFloat)i;
        /* 保持起点 */
        [vals addObject:(id)c.CGColor];
        [kers addObject:@(t0)];
        /* 保持终点 */
        [vals addObject:(id)c.CGColor];
        [kers addObject:@(MIN(1.0, t0 + slot * holdFrac))];
    }
    /* 回绕点: 最后一色的过渡终点 = 首色 */
    [vals addObject:(id)((UIColor *)cols.firstObject).CGColor];
    [kers addObject:@1.0];

    /* timingFunctions: 每两个相邻关键帧之间一段 → 共 vals.count - 1 段。
       片段构成: [保持段(linear), 过渡段(ease)] 交替。
       注意最后一色到回绕点是过渡段。 */
    NSUInteger segCount = vals.count - 1;
    for (NSUInteger k = 0; k < segCount; k++) {
        BOOL isHold = (k % 2 == 0);   /* 偶数段 = 保持, 奇数段 = 过渡 */
        [tfs addObject:[CAMediaTimingFunction functionWithName:
            isHold ? kCAMediaTimingFunctionLinear : kCAMediaTimingFunctionEaseInEaseOut]];
    }

    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:@"shadowColor"];
    a.values = vals;
    a.keyTimes = kers;
    a.timingFunctions = tfs;
    a.duration = baseDuration * cols.count * 1.4;   /* 比原来稍慢, 过渡更从容 */
    a.repeatCount = HUGE_VALF;
    a.calculationMode = kCAAnimationLinear;
    return a;
}

// [Tweak.mm 行 673-679]
static NSString *diHexFromUIColor(UIColor *c) {
    if (!c) return @"----";
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![c getRed:&r green:&g blue:&b alpha:&a]) return @"----";
    return [NSString stringWithFormat:@"%02X%02X%02X",
            (int)lround(r * 255), (int)lround(g * 255), (int)lround(b * 255)];
}

// [Tweak.mm 行 682-682]
static const BOOL hideBlackPillOn = YES; // 保留原有 gain/platter 范围与展开态保护

// [Tweak.mm 行 683-683]
void diGainRestoreAll(void);

// [Tweak.mm 行 684-684]
static void diGainInstallHook(void);

// [Tweak.mm 行 685-685]
static void diGainTriggerVisible(void);

// [Tweak.mm 行 686-686]
static void diGainScanAperture(void);

// [Tweak.mm 行 687-687]
static BOOL gDIGainScanForce;   /* 3.0.25: 拨开关的那次扫描强制立即跑(定义在扫描函数前) */

// [Tweak.mm 行 824-824]
static NSHashTable *hostTable = nil;

// [Tweak.mm 行 833-871]
#include "DIRecordEyeXOwnership363.inc"

static BOOL diIsScreenRecording(void) {
    /* 三条来源: UIScreen.isCaptured / SBRecordingIndicatorWindow / 指示器子视图类名。
       SpringBoard 自己就是录屏发起方, 有些系统上它自己的 isCaptured 是 NO。 */
    UIScreen *ms = [UIScreen mainScreen];
    if ([ms respondsToSelector:@selector(isCaptured)] && ms.isCaptured) return YES;
    static CFAbsoluteTime t; static BOOL v;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - t < 0.5) return v;
    t = now; v = NO;
    Class iw = NSClassFromString(@"SBRecordingIndicatorWindow");
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) {
            if (iw && [w isKindOfClass:iw]) {
                if (!w.hidden && w.alpha > 0.05) { v = YES; break; }
                continue;
            }
            for (UIView *sub in w.subviews) {
                NSString *cn = NSStringFromClass(sub.class).lowercaseString;
                if ([cn containsString:@"recordingindicator"] || [cn containsString:@"recordingdot"]
                    || [cn containsString:@"recordingcountdown"] || [cn containsString:@"recordingcapsule"]) {
                    v = YES; break;
                }
            }
            if (v) break;
        }
        if (v) break;
    }
    return v;
}

// [Tweak.mm 行 874-887]
static UIView *diRecIslandHost(void) {
    if (!hostTable) return nil;
    UIView *found = nil, *visibleFound = nil;
    for (UIView *h in hostTable) {
        if (!h || h.isHidden || h.window == nil) continue;
        CGFloat w = h.bounds.size.width, hh = h.bounds.size.height;
        if (w >= 30 && w <= 45 && hh >= 30 && hh <= 45 && fabs(w - hh) < 3) {
            if (!found) found = h;
            CALayer *pl = h.layer.presentationLayer;
            if (pl && h.alpha > 0.05 && !CGRectIsEmpty(pl.bounds)) { visibleFound = h; break; }
        }
    }
    return visibleFound ?: found;
}

// [Tweak.mm 行 890-931]
static CGRect diRecSlotRect(UIView *island, BOOL onRight, UIView **outAcc) {
    if (outAcc) *outAcc = nil;
    if (!island) return CGRectZero;
    NSMutableArray<UIView *> *accs = [NSMutableArray array];
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:island];
    int guard = 0;
    while (stack.count && guard++ < 300) {
        UIView *v = stack.firstObject; [stack removeObjectAtIndex:0];
        if ([NSStringFromClass(v.class) isEqualToString:@"_SAUIProvidedViewContainerView"]) {
            [accs addObject:v];
            continue;
        }
        for (UIView *s in v.subviews) [stack addObject:s];
    }
    [accs sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return a.frame.origin.x < b.frame.origin.x ? NSOrderedAscending : NSOrderedDescending;
    }];
    UIView *target = nil;
    if (accs.count > 1) target = onRight ? accs.lastObject : accs.firstObject;
    else if (accs.count == 1) target = onRight ? nil : accs.firstObject;  // 单个 accessory 视为左侧圆点
    if (outAcc) *outAcc = target;

    CGSize bs = island.bounds.size;
    /* 实测回退几何(2.2.45 dump): 左点 accessory = {8.67, 8.67, 22, 22} */
    CGFloat accH = bs.height * 0.56, accY = bs.height * 0.22;
    CGFloat accLX = bs.width * 0.22, accW = bs.width * 0.56;
    CGFloat rightX = bs.width * 0.5;
    if (target) {
        CGRect tf = [island convertRect:target.frame fromView:target.superview];
        if (onRight) {
            if (tf.origin.x >= 0 && tf.origin.x < bs.width) rightX = tf.origin.x;
            if (tf.size.height >= 1) { accH = tf.size.height; accY = tf.origin.y; }
        } else {
            if (tf.size.width >= 1) { accLX = tf.origin.x; accY = tf.origin.y; accW = tf.size.width; accH = tf.size.height; }
        }
    }
    return onRight
        ? CGRectMake(rightX, accY, MAX(bs.width - rightX, bs.width * 0.2), accH)
        : CGRectMake(accLX, accY, accW, accH);
}

// [Tweak.mm 行 1250-1256]
static NSString *const kDIMasterGateDomain = @"com.abgg332.driftisland.mastergate";

// [Tweak.mm 行 1619-1627]
@interface DIVideoView : UIView
@property (nonatomic, strong) AVQueuePlayer *player;
@property (nonatomic, strong) AVPlayerLooper *looper;
@property (nonatomic, copy) NSString *currentPath;
@property (nonatomic, strong) CADisplayLink *syncLink;
@property (nonatomic, assign) BOOL expandedLayer; // YES=展开层(播展开素材), NO=小岛层
@property (nonatomic, assign) BOOL edgeLayer;   // 2.2.59: 边框流光层(自己管几何, 不参与主同步)
@property (nonatomic, assign) BOOL circleLayer; // 2.9.13: 录屏圆圈层(贴录屏指示岛圆点那一格, 不做整岛同步)
@end

// [Tweak.mm 行 1671-1671]
static BOOL musicPlaying = NO;

// [Tweak.mm 行 1672-1672]
static BOOL mrQueryOK = NO;

// [Tweak.mm 行 1702-1702]
static UIView *diFindPlatter(UIView *v);         // 前向声明: diRefreshContour 用

// [Tweak.mm 行 1703-1703]
static void diStylePlatter(UIView *platter);     // 前向声明: diRefreshContour 用

// [Tweak.mm 行 1704-1704]
static BOOL diInLockScreen(UIView *v);           // 3.0.70: 前向声明 —— 样式只允许落在锁屏

// [Tweak.mm 行 1705-1705]
static void diUnstylePlatter(UIView *platter);   // 3.0.70: 前向声明 —— 非锁屏对象还原

// [Tweak.mm 行 1707-1707]
static void diEdgeGeometry(UIView *edge, UIView *island); // 前向声明: 浮层几何

// [Tweak.mm 行 1709-1709]
static CALayer *diFindAudioLayer(UIView *host); // 前向声明: syncFrameToHost 的"无音乐隐藏"判据使用

// [Tweak.mm 行 1714-1714]
static BOOL diIsVolumeIsland(UIView *host);     // 前向声明: 音量岛识别(独立于 hideNoMusic 开关)

// [Tweak.mm 行 1718-1773]
static BOOL diIsVolumeIsland(UIView *host) {
    if (!host) return NO;
    /* CPU 优化: 结果缓存 + 0.25秒限频重扫(宿主释放后弱读 nil 自动重扫) */
    static __weak UIView *wHost; static BOOL cachedResult; static CFAbsoluteTime tScan;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    __strong UIView *cached = wHost;
    if (cached == host && now - tScan < 0.25) return cachedResult;
    BOOL found = NO;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:host];
    int guard = 0;
    /* 2.6.28: iOS16 音量岛内部视图类名里根本没有 "olume"(219 日志 0 命中, 所以音量条一直
       被视频层盖住缩不回去)。判据改成三条并集:
         ① 类名含 Volume / Slider / HUD  (老系统/其他版本)
         ② 树里出现 UISlider / MPVolumeView / 圆点滑条控件
         ③ 几何特征: 岛内有 ≥2 个"细长横条"(音量/亮度档位), 或者细横条宽度比基线
            缩短了 ≥15%(2.6.30 新增: 缩回过程本身就是要拦的时机)
       2.6.30 关键修正: 219/220 日志里 0 命中说明连"细横条"都没抓到 —— 因为 iOS16 的
       音量档位条宽度会随音量变化, 静态阈值(>=60pt)在低音量时抓不到。现在改成:
       先记一个"最宽细横条"基线, 之后只要出现比基线短 15% 以上的细横条, 就认定
       这是"正在缩回的音量条" → 立刻禁挂。 */
    static CGFloat gThinMaxW = 0;   /* 本宿主历史上见过的最宽细横条 */
    NSInteger thinBars = 0;
    CGFloat thinMaxW = 0, thinMinH = 99;
    while (stack.count && guard++ < 600) { // 深度防御: 节点数上限防异常树
        UIView *v = stack.firstObject; [stack removeObjectAtIndex:0];
        NSString *cn = NSStringFromClass(v.class);
        if ([cn containsString:@"olume"] || [cn containsString:@"Volume"] ||
            [cn containsString:@"Slider"] || [cn containsString:@"HUD"]) { found = YES; break; }
        if ([v isKindOfClass:UISlider.class]) { found = YES; break; }
        if ([cn containsString:@"MPVolume"]) { found = YES; break; }
        CGSize b = v.bounds.size;
        if (b.height >= 1.5 && b.height <= 8.0 && b.width >= 20.0) {
            thinBars++;
            if (b.width > thinMaxW) thinMaxW = b.width;
            if (b.height < thinMinH) thinMinH = b.height;
        }
        for (UIView *s in v.subviews) [stack addObject:s];
    }
    if (!found && thinBars >= 2) found = YES;   /* 多条细横条 = 音量/亮度档位条 */
    /* 2.6.30: 单条细横条 + 宽度明显缩水 → 判定为正在缩回的音量条 */
    if (!found && thinBars >= 1) {
        if (thinMaxW > gThinMaxW) gThinMaxW = thinMaxW;
        if (gThinMaxW > 60.0 && thinMaxW < gThinMaxW * 0.85) {
            found = YES;
            DLog(@"音量岛识别(缩回): 细横条 %.0f→%.0fpt 缩水%.0f%% → 禁挂视频",
                 gThinMaxW, thinMaxW, (1.0 - thinMaxW / gThinMaxW) * 100);
        }
    }
    if (found && !cachedResult) DLog(@"音量岛识别: 宿主%@ %.0fx%.0f 细横条=%ld → 禁挂视频",
                                     NSStringFromClass(host.class), host.bounds.size.width,
                                     host.bounds.size.height, (long)thinBars);
    wHost = host; cachedResult = found; tScan = now;
    return found;
}

// [Tweak.mm 行 1820-2170]
@implementation DIVideoView {
    NSInteger _missCount; // 连续不可见帧计数, 攒够才暂停 displayLink(防瞬时抖动误停)
    NSInteger _idleFrames; // 2.8.4: 几何静止帧计数, 攒够把贴合循环降到 30fps 省电
    NSInteger _stallCount; // 播放器起不来计数: 攒够自动重载素材, 保证无限循环不被打断
    BOOL _bgFiltered; // 2.2.11: 本层被"通知不使用视频背景"过滤(隐藏原因非形态切换)
}

+ (Class)layerClass { return AVPlayerLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _player = [[AVQueuePlayer alloc] init];
        _player.actionAtItemEnd = AVPlayerActionAtItemEndNone;
        _player.muted = YES; // 永远静音
        setupAudioSession(); // 2.3.2: Ambient+MixWithOthers, 只设类别不激活(不抢其他 App 音频)
        if ([_player respondsToSelector:@selector(setPreventsDisplaySleepDuringVideoPlayback:)]) _player.preventsDisplaySleepDuringVideoPlayback = NO; // 不阻止自动息屏
        AVPlayerLayer *l = (AVPlayerLayer *)self.layer;
        l.player = _player;
        l.videoGravity = AVLayerVideoGravityResizeAspectFill;
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = YES;
        // 逐帧同步: 岛收缩/展开是系统动画, 每帧把视频对齐到岛的实时呈现尺寸, 永不露底
        _syncLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(syncFrameToHost)];
        _syncLink.preferredFramesPerSecond = 60; // CPU 优化: ProMotion 120Hz 降到 60(贴合够用, 转码负担减半)
        [_syncLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    return self;
}

// 每帧: 帧贴合始终进行(即使本层非当前形态, 切换瞬间 frame 已就位), 显示/播放只属于本形态层
// 无岛活动时两层连续 20 帧不可见才暂停循环(省电); 岛可见期间循环保持活跃
- (void)syncFrameToHost {
    if(gScreenOff328 || gLocked){self.syncLink.paused=YES;[self.player pause];return;}
    UIView *host = self.superview;
    if (!host || host.window == nil) {
        _syncLink.paused = YES;
        /* 2.8.48: 未挂岛(含解锁预载的待命层)也必须停播 —— 否则 loadVideo 里的
           延迟补播会让播放器空转解码, 白耗电。 */
        if (self.player.timeControlStatus != AVPlayerTimeControlStatusPaused) [self.player pause];
        return;
    }
    /* 2.2.59: 边框流光层 —— 几何完全由 diApplyEdgeGlow 自己算(mask 环 + 缩放),
       绝不能走下面的主同步(那会把 frame 改成宿主 bounds, 并把 mask 顶掉),
       所以这里只做"播放/隐藏"两件事。 */
    if (self.edgeLayer) {
        /* 2.2.62: 独立浮层 —— host 是 window, 岛从关联对象取, 每帧跟踪其位置 */
        UIView *island = objc_getAssociatedObject(self, "diEdgeIsland");
        BOOL show = enabled && smallEdgeOn && island && island.window
                 && island.bounds.size.width > 8 && self.currentPath.length > 0;
        if (self.hidden == show) self.hidden = !show;
        if (show) {
            if (!CATransform3DIsIdentity(self.layer.transform))
                self.layer.transform = CATransform3DIdentity;
            if (self.player.timeControlStatus != AVPlayerTimeControlStatusPlaying) [self.player play];
            diEdgeGeometry(self, island);        /* 每帧贴合岛的位置/尺寸 */
            if (self.superview && self.superview.subviews.lastObject != self)
                [self.superview bringSubviewToFront:self];   /* 永远最顶层 */
        } else if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) {
            [self.player pause];
        }
        return;
    }
    /* 2.9.13: 录屏素材层 —— 挂到**录屏指示岛**(方形 ~39×39)里, 贴左侧圆点 accessory
       的真实矩形。判据: 开关开 + 系统在录屏 + 宿主链上确实存在方形指示岛。 */
    if (self.circleLayer) {
        UIView *island = diRecIslandHost();
        BOOL onRec = NO;
        if (island) {
            for (UIView *p = host; p; p = p.superview) if (p == island) { onRec = YES; break; }
            if (!onRec) {   /* 宿主是胶囊、指示岛在它内部时反向判定 */
                NSMutableArray<UIView *> *st = [NSMutableArray arrayWithObject:host];
                int g0 = 0;
                while (st.count && g0++ < 300) {
                    UIView *v = st.firstObject; [st removeObjectAtIndex:0];
                    if (v == island) { onRec = YES; break; }
                    for (UIView *s in v.subviews) [st addObject:s];
                }
            }
        }
        UIView *acc = nil;
        CGRect slot = (onRec ? diRecSlotRect(island, NO, &acc) : CGRectZero);
        BOOL show = enabled && recOn && !diRecordEyeXOwnsIndicator363() && diIsScreenRecording() && onRec && slot.size.width > 2;
        /* 2.9.16 诊断: 只在 show 翻转时打一条, 用来确认"挂上了但没显示"卡在哪一步 */
        {
            static int sPrevShow = -1; static CFAbsoluteTime sT;
            CFAbsoluteTime n = CFAbsoluteTimeGetCurrent();
            if ((int)show != sPrevShow && n - sT > 0.5) {
                sT = n; sPrevShow = (int)show;
                RLog(@"[录屏] show=%d 岛=%@ slot=%@ acc=%@ 本层=%@ hidden=%d 原生可见=%d 播放器=%ld",
                     (int)show, island ? NSStringFromClass(island.class) : @"无",
                     NSStringFromCGRect(slot),
                     acc ? NSStringFromClass(acc.class) : @"无",
                     NSStringFromCGRect(self.frame), (int)self.hidden,
                     acc.layer ? (int)!acc.layer.isHidden : -1,
                     (long)self.player.timeControlStatus);
            }
        }

        /* 2.9.17: 不再隐藏原生指示层 —— 361 反馈"系统的东西不显示了"。
           素材层只是垫底的背景图层(insertSubview atIndex:0), 原生圆点/倒计时
           照常画在素材上面, 与音乐岛"素材只当背景、不碰原生"同一思路。 */

        if (show) {
            /* 素材大小直接算 frame(不用 layer.transform —— AVPlayerLayer 会在设 frame 时
               重写 transform, 之前那样调完就还原)。绕 slot 中心按 recScale 缩放。 */
            CGFloat s = recScale;
            CGRect sc2 = slot;
            sc2.size.width  = slot.size.width  * s;
            sc2.size.height = slot.size.height * s;
            sc2.origin.x = slot.origin.x + (slot.size.width  - sc2.size.width)  * 0.5;
            sc2.origin.y = slot.origin.y + (slot.size.height - sc2.size.height) * 0.5;
            if (!CGRectEqualToRect(self.frame, sc2)) self.frame = sc2;
            CGFloat cr2 = sc2.size.height * 0.5;
            if (fabs(self.layer.cornerRadius - cr2) > 0.5) self.layer.cornerRadius = cr2;
            if (!CATransform3DIsIdentity(self.layer.transform))
                self.layer.transform = CATransform3DIdentity;
            NSString *want = recVideoPath();
            if (want && ![want isEqualToString:self.currentPath]) {
                [self loadVideo:want];
                DLog(@"录屏素材: 加载 %@ (slot=%@)", want.lastPathComponent, NSStringFromCGRect(slot));
            }
        }
        if (self.hidden == show) self.hidden = !show;
        if (show && self.player.timeControlStatus != AVPlayerTimeControlStatusPlaying
                  && self.player.timeControlStatus != AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate
                  && self.currentPath) [self.player play];
        if (!show && self.player.timeControlStatus != AVPlayerTimeControlStatusPaused) [self.player pause];
        return;
    }
    if (self.expandedLayer == NO) { /* 小岛/展开层通用走主同步 */ }
    CALayer *pl = host.layer.presentationLayer;    // 帧贴合: 对齐宿主实时呈现值(动画插值), 外扩2pt覆盖取整边缘缝隙
    CGRect b = pl ? pl.bounds : host.bounds;
    b = CGRectInset(b, -2, -2);
    /* 2.8.4 功耗: 动态帧率 —— 岛静止 1 秒后贴合循环降到 30fps(省一半 CPU/功耗),
       几何一动(展开/收起/移动/动画中)立即回 60fps, 流畅性不受影响 */
    if (!CGRectEqualToRect(self.frame, b)) {
        self.frame = b;
        _idleFrames = 0;
        if (_syncLink.preferredFramesPerSecond != 60) _syncLink.preferredFramesPerSecond = 60;
    } else if (++_idleFrames > 60 && _syncLink.preferredFramesPerSecond != 30) {
        _syncLink.preferredFramesPerSecond = 30;   /* 60fps 下约 1 秒无几何变化 */
    }
    CGFloat cr = pl ? pl.cornerRadius : host.layer.cornerRadius;
    if (self.layer.cornerRadius != cr) self.layer.cornerRadius = cr;
    /* 视频也响应"素材大小/左右偏移/上下偏移"滑杆(默认 1/0/0 时恒等不作用); 帧率速度映射为播放速率 */
    {
        CGFloat sc = animScale, ox = animOffsetX, oy = animOffsetY;
        CATransform3D t = CATransform3DIdentity;
        if (sc != 1 || ox != 0 || oy != 0) {
            t = CATransform3DMakeScale(sc, sc, 1);
            t = CATransform3DTranslate(t, ox, oy, 0);
        }
        if (!CATransform3DEqualToTransform(self.layer.transform, t)) self.layer.transform = t;
    }
    BOOL hostVisible = enabled && !gLocked && !host.isHidden && host.alpha > 0.05 && host.bounds.size.width > 2;
    /* 僵尸岛防御: 音量岛等临时岛关闭后宿主属性可能仍"可见"但已不在渲染树(presentationLayer 为空),
       我们挂的视频层会冻结在最后一帧卡在屏幕上(音量回落不消失的根因) → 强制隐藏 */
    if (!host.layer.presentationLayer && host.superview) {
        if (!self.hidden) { self.hidden = YES; DLog(@"僵尸岛宿主检测: 强制隐藏视频层(防音量岛回落卡屏)"); }
        if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause];
        return;
    }
    /* 2.2.11: 通知背景过滤(每帧复核 → 开关一改立即生效, 不用注销)。
       胶囊容器/宿主被标记为"通知岛" → 本窗口视频层全部隐藏; 标记由 applyNotifyStyle 写入。 */
    if (notifyBgOff) {
        BOOL notif = [objc_getAssociatedObject(host, &kCapIsNotif) boolValue]
                  || [objc_getAssociatedObject(host, &kHostIsNotif) boolValue];
        if (notif) {
            if (!self.hidden) self.hidden = YES;
            if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause];
            if (!_bgFiltered) { _bgFiltered = YES; DLog(@"通知背景过滤: 视频层隐藏 (宿主=%@)", NSStringFromClass(host.class)); }
            return;
        }
        _bgFiltered = NO;
    } else if (_bgFiltered) {
        _bgFiltered = NO; // 开关刚关: 放开隐藏, 由下面的形态判定接管
    }
    if (!hostVisible) {
        if (!self.hidden) self.hidden = YES;
        if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause];
        if (++_missCount > 10) _syncLink.paused = YES; // 岛彻底消失后很快停循环
        return;
    }
    _missCount = 0;
    /* 2.6.6: 小岛层必须有"音乐岛结构特征"才显示 —— 只看尺寸会在充电/人脸岛弹出动画的
       中间帧误判(闪一下帧率再消失)。这里要求宿主内存在 407x488 级别的跨进程内容层,
       且连续 2 帧成立才显示(去掉 1 帧的过渡误差), 一旦不成立立即隐藏(无延时)。
       2.8.22: needShape 从"本岛是音乐岛 或 窗口里还有别的音乐岛"收紧成
       "本岛就是音乐岛"。旧写法的第二子句会把放歌时后出现的充电/人脸岛一起连坐
       —— 那些岛没有 407x488 内容层, 小岛背景视频被整层毙掉(292 反馈
       "人脸解锁 充电岛背景不显示")。过渡交接的抢占由选主逻辑负责, 不劳这道判官。 */
    if (!self.expandedLayer) {
        static CFAbsoluteTime tMine;
        BOOL musicShape = NO;
        {
            NSMutableArray<CALayer *> *stk = [NSMutableArray arrayWithObject:host.layer];
            int g = 0;
            while (stk.count && g++ < 300) {
                CALayer *l = stk.firstObject; [stk removeObjectAtIndex:0];
                if ([NSStringFromClass(l.class) containsString:@"CALayerHost"] &&
                    l.bounds.size.height >= 200 && l.bounds.size.width >= 150) { musicShape = YES; break; }
                for (CALayer *x in l.sublayers) [stk addObject:x];
            }
        }
        BOOL needShape = (gMiniHost == host);
        if (needShape && !musicShape) {
            tMine = 0;
            if (!self.hidden) { self.hidden = YES; if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause]; }
            return;
        }
        if (needShape) {
            if (tMine == 0) tMine = CFAbsoluteTimeGetCurrent();
            else if (CFAbsoluteTimeGetCurrent() - tMine < 0.03) {   /* 需连续成立约 2 帧 */
                if (!self.hidden) { self.hidden = YES; if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause]; }
                return;
            }
        }
    }
    // 形态判定用呈现层高度: 动画收尾才越过阈值
    // 2.8.6 回退: 2.8.4 把 host.bounds 也纳入判定后, 充电/人脸解锁这类宿主模型
    // 尺寸偏高的岛被误判成"展开", 小岛素材层被隐藏(用户反馈: 充电/人脸/退 app
    // 背景都没了)。恢复只用呈现层高度 —— 切换流畅性的收益不值得这个误判。
    CGFloat ph = pl ? pl.bounds.size.height : host.bounds.size.height;
    BOOL expanded = ph > 60; // 小岛高约36, 展开高 51~223
    BOOL mine = (expanded == self.expandedLayer);
    NSString *want = mine ? materialPathFor(expanded) : nil;
    /* 2.6.28: 音量岛先于形态判定处理 —— 音量岛高度 52~72 会被 "ph>60" 误判成展开岛,
       之前小岛层压根走不到拦截分支(219 日志 "音量拦截" 0 次)。这里前置拦掉。
       2.6.30: 去掉 !diFindAudioLayer(host) 前置条件 —— 音量岛出现时音乐岛层可能
       还挂在树上(系统没拆), 旧的与运算直接把拦截整个短路掉, 这就是"音量条还是不缩回"
       的直接原因。现在无条件判定: 只要几何/类名像音量岛, 一律禁挂。 */
    if (diIsVolumeIsland(host)) {
        if (!self.hidden) { self.hidden = YES; DLog(@"音量岛: 撤掉视频层(本层%@)", self.expandedLayer ? @"展开" : @"小岛"); }
        if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause];
        objc_setAssociatedObject(self, &kVolOnce, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    /* 音量岛特征消失 → 本层立即撤掉并销毁(每层各自记账, 不与他人互清) */
    if ([objc_getAssociatedObject(self, &kVolOnce) boolValue]) {
        objc_setAssociatedObject(self, &kVolOnce, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!self.hidden) self.hidden = YES;
        if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause];
        DLog(@"音量岛回落: 撤掉视频层, 让音量条正常缩回");
        return;
    }
    if (want && !self.expandedLayer) {
        /* 2.6.30: 与开头拦截保持一致, 去掉 !isAudio 短路 */
        if (diIsVolumeIsland(host)) want = nil;
    }
    /* 2.9.12: 音量让位窗口 —— 按了音量键之后 4 秒内, 小岛层无条件让位。
       iOS16 的音量 HUD 是独立 HUD 窗口(挂在 CCUIContentModuleContentContainerView 下),
       diIsVolumeIsland 抓不到它。2.9.11 的让位条件是"宿主没有 CALayerHost 音频层",
       可是放歌时这个条件永远不成立 → 视频一直贴着岛 → 岛一直"有内容" → 音量条收不回。
       现在小岛层不看宿主, 直接退出, 岛恢复成纯系统内容, 系统自己按原生节奏淡出。
       展开层保持原判据(宿主无音频层才让位), 免得大岛按音量键时整块黑掉。
       判据每秒最多算一次(diFindAudioLayer 是 300 节点 BFS, 不能每帧跑)。 */
    {
        CFAbsoluteTime vn = CFAbsoluteTimeGetCurrent();
        if (gVolumeUntil > vn) {
            BOOL mustYield = !self.expandedLayer;
            if (!mustYield) {
                static CFAbsoluteTime tAud;
                static BOOL audOK;
                if (vn - tAud > 0.5) { tAud = vn; audOK = (diFindAudioLayer(host) != nil); }
                mustYield = !audOK;
            }
            if (mustYield) {
                if (!self.hidden) {
                    self.hidden = YES;
                    DLog(@"音量让位: 本层%@ 隐藏, 让音量条缩回", self.expandedLayer ? @"展开" : @"小岛");
                }
                if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause];
                return;
            }
        }
    }
    /* 无音乐隐藏开关: 开启且确认没有媒体活动时, 小岛层不显示视频(退出所有app后岛不再挂着视频)。
       判据: 音乐岛音频层(CALayerHost)存在 或 MediaRemote 报告在播 → 有媒体; 两者皆无 → 隐藏。
       (不依赖 mrQueryOK: 部分系统版本 MediaRemote 回调不可用, 靠音频层兜底) */
    if (want && !self.expandedLayer && hideNoMusic) {
        BOOL mediaActive = (diFindAudioLayer(host) != nil) || (mrQueryOK && musicPlaying);
        /* 2.8.48: 用户要求"解锁即加载, 不需要放歌触发" —— 已解锁即视为有素材活动;
           锁屏/息屏仍全停(gLocked=YES 时这里依旧隐藏), 功耗策略不变。 */
        if (!mediaActive && !gLocked) mediaActive = YES;
        if (!mediaActive) want = nil;
    }
    if (mine && want) {
        if (self.hidden) self.hidden = NO;
        if (self.player.timeControlStatus != AVPlayerTimeControlStatusPlaying) {
            [self.player play];
            float spd = (float)(animFPS / 50.0); if (spd < 0.1) spd = 0.1; if (spd > 4) spd = 4; // 帧率速度滑杆映射为视频播放速率(50=原速)
            if (spd > 0 && fabsf(self.player.rate - spd) > 0.01f) [self.player setRate:spd];
            if (++_stallCount > 120) { _stallCount = 0; [self loadVideo:want]; DLog(@"播放器连续2秒起不来, 重载素材: %@", want); } // 看门狗: 约2秒仍不播则重载
        } else {
            _stallCount = 0;
        }
        if (![want isEqualToString:self.currentPath]) [self loadVideo:want];
    } else {
        // 非本形态层: 隐藏+暂停, 但 frame 已在上面持续贴合 → 切换瞬间无缝显示
        if (!self.hidden) self.hidden = YES;
        if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause];
    }
}

- (void)dealloc {
    [_syncLink invalidate];
}

// 频谱动画视图: 序列帧播放(替代视频), 支持帧率/旋转/反转/旋转速度/缩放/XY偏移, 全部由偏好实时驱动
// 区域沿用频谱标定(展开岛右上角), 用呈现层 bounds 实时计算不跑位; 开关关=隐藏(露出系统频谱)

- (void)loadVideo:(NSString *)path {
    self.currentPath = path;
    self.looper = nil;
    [self.player replaceCurrentItemWithPlayerItem:nil];
    if (!path.length) { self.hidden = YES; DLog(@"素材为空: /var/mobile/灵动岛 下没有 mp4/mov/m4v"); return; }
    /* 音频冲突根治: 用 AVMutableComposition 只保留视频轨(剔除音轨)。
       之前 muted=YES 但音轨仍存在, AVPlayer 播放时在 SpringBoard 激活音频会话,
       rootless iOS16.4.1 上打开视频/音乐类 app 会提示"有其他软件使用音频, 自动暂停播放"。
       无音轨 → 播放器完全不碰音频管道, 不激活任何会话, 顺带省掉音频解码 CPU */
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:@{AVURLAssetPreferPreciseDurationAndTimingKey: @YES}];
    AVPlayerItem *item = nil;
    @try {
        AVAssetTrack *vt = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
        if (vt) {
            AVMutableComposition *comp = [AVMutableComposition composition];
            AVMutableCompositionTrack *cv = (AVMutableCompositionTrack *)[comp addMutableTrackWithMediaType:AVMediaTypeVideo preferredTrackID:kCMPersistentTrackID_Invalid];
            if ([cv insertTimeRange:CMTimeRangeMake(kCMTimeZero, asset.duration) ofTrack:vt atTime:kCMTimeZero error:NULL]) {
                item = [AVPlayerItem playerItemWithAsset:comp];
                DLog(@"素材已剥离音轨(纯视频, 不碰音频会话): %@", path.lastPathComponent);
            }
        }
    } @catch (NSException *e) { item = nil; }
    if (!item) item = [AVPlayerItem playerItemWithURL:[NSURL fileURLWithPath:path]]; // 兜底: 剥离失败用原视频
    DLog(@"加载视频: %@", path);
    self.looper = [AVPlayerLooper playerLooperWithPlayer:self.player templateItem:item];
    // 跟随宿主的圆角
    UIView *host = (UIView *)self.superview;
    self.layer.cornerRadius = host ? host.layer.cornerRadius : 0;
    self.player.muted = YES; // 永远静音
    if ([self.player respondsToSelector:@selector(setPreventsDisplaySleepDuringVideoPlayback:)]) self.player.preventsDisplaySleepDuringVideoPlayback = NO; // 不阻止自动息屏
    if (enabled && !gScreenOff328 && !gLocked) {
        [self.player play];
        float spd0 = (float)(animFPS / 50.0); if (spd0 < 0.1) spd0 = 0.1; if (spd0 > 4) spd0 = 4; // 帧率速度滑杆映射为视频播放速率(50=原速)
        [self.player setRate:spd0];
        dispatch_async(dispatch_get_main_queue(), ^{ if(enabled && !gScreenOff328 && !gLocked)[self.player play]; }); // 下一轮再补一次, 防切换素材后偶发暂停
    }
}

@end

// [Tweak.mm 行 3121-3161]
static CALayer *diFindAudioLayer(UIView *host) {
    if (!host) return nil;
    /* CPU 优化: 结果缓存(弱引用) + 0.25秒限频重扫; 层被释放时弱读 nil 自动重扫 */
    static __weak CALayer *wCache; static CFAbsoluteTime tScan;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    __strong CALayer *cached = wCache;
    if (cached && now - tScan < 0.25) {
        /* 2.8.14: 缓存层必须还在这个宿主的树里才算数 —— 展开动画稳定那一刻系统会
           重建门户层, 旧层已脱落但弱引用还活着, 0.25s 内一直返回失效层 →
           掩码挖在没人看的旧层上, 新层没掩码 → 波形闪一帧(用户报的"展开后显示一帧")。
           发现不在树里立刻作废缓存重扫。 */
        CALayer *up = cached;
        while (up && up != host.layer) up = up.superlayer;
        if (up == host.layer) return cached;
        wCache = nil;
    }
    CALayer *found = nil;
    CGFloat hostArea = host.bounds.size.width * host.bounds.size.height;
    NSMutableArray<CALayer *> *stack = [NSMutableArray arrayWithObject:host.layer];
    while (stack.count) {
        CALayer *l = stack.firstObject; [stack removeObjectAtIndex:0];
        for (CALayer *s in l.sublayers) {
            [stack addObject:s];
            if ([NSStringFromClass(s.class) containsString:@"CALayerHost"] && s.frame.size.height > 300) { found = s; break; }
            /* 2.8.15: 系统默认展开岛(285 日志实测 330x72 / 333x65)没有高>300 的
               CALayerHost, App 内容门户是 CAPortalLayer 314x71.3 —— 旧判据对它全不命中,
               展开岛音频开关等于没开(用户原话"展开岛的音频你没有隐藏")。
               按"大面积门户"认它: 面积≥岛面积35% 且宽≥岛宽45%。
               小岛的门户只有 26x22/22x22(面积≈6%), 天然不命中, 各判定不受影响。 */
            if ([NSStringFromClass(s.class) containsString:@"CAPortalLayer"]) {
                CGRect pr = [host.layer convertRect:s.frame fromLayer:s.superlayer];
                if (pr.size.width * pr.size.height >= hostArea * 0.35
                    && pr.size.width >= host.bounds.size.width * 0.45) { found = s; break; }
            }
        }
        if (found) break;
    }
    if (found) { wCache = found; tScan = now; }
    return found;
}

// [Tweak.mm 行 3423-3423]
static NSInteger gMaskGen = 0;   /* 遮罩素材换代计数, 设置页换素材时自增 */

// [Tweak.mm 行 3426-3474]
static NSArray<NSString *> *diMaskListAssets(void) {
    static NSArray<NSString *> *sCache = nil;
    static CFAbsoluteTime sT = 0;
    static NSInteger sGen = -1;
    if (sCache && CFAbsoluteTimeGetCurrent() - sT < 2.0 && sGen == gMaskGen) return sCache;
    sT = CFAbsoluteTimeGetCurrent();
    sGen = gMaskGen;

    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:kMaskDir isDirectory:&isDir] || !isDir) { sCache = @[]; return sCache; }

    NSMutableArray<NSString *> *queue = [NSMutableArray arrayWithObject:@""];
    int depthGuard = 0;
    while (queue.count && depthGuard++ < 200) {
        NSString *rel = queue.firstObject;
        [queue removeObjectAtIndex:0];
        NSInteger depth = rel.length ? ([rel componentsSeparatedByString:@"/"].count) : 0;
        NSString *full = rel.length ? [kMaskDir stringByAppendingPathComponent:rel] : kMaskDir;
        NSArray *items = [fm contentsOfDirectoryAtPath:full error:NULL];
        if (![items isKindOfClass:NSArray.class]) continue;
        items = [items sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
            NSString *sa = [a isKindOfClass:NSString.class] ? a : @"";
            NSString *sb = [b isKindOfClass:NSString.class] ? b : @"";
            return [sa compare:sb options:NSCaseInsensitiveSearch | NSNumericSearch];
        }];
        for (NSString *n in items) {
            if (![n isKindOfClass:NSString.class]) continue;
            if ([n hasPrefix:@"."]) continue;
            NSString *childRel = rel.length ? [rel stringByAppendingPathComponent:n] : n;
            NSString *childFull = [kMaskDir stringByAppendingPathComponent:childRel];
            BOOL d = NO;
            if (![fm fileExistsAtPath:childFull isDirectory:&d]) continue;
            if (!d) {
                NSString *ext = n.pathExtension.lowercaseString;
                if ([ext isEqualToString:@"png"] || [ext isEqualToString:@"jpg"] ||
                    [ext isEqualToString:@"jpeg"]) [out addObject:childRel];
            } else if (depth < 3) {
                [queue addObject:childRel];
            }
        }
    }
    sCache = [out copy];
    return sCache;
}

// [Tweak.mm 行 3478-3532]
     _SBSystemApertureContainerViewContentView 167x36.67
       UIView 167x36.67                       ← 只在这里兜底
         SAUIElementView 167x36.67
           UIView 167x36.67  (alpha 0)        ← 系统自己的一层占位
             SBUIProudLockIconView 11.33x15   ← 左侧图标(灵动岛左小图标)
               BSUICAPackageView
             UIView {118,-0.33,37,37}         ← ★ 右侧那 37x37 就是专辑封面
               BSUICAPackageView 37x37          (CA 包, 跨进程渲染, 拿不到位图)
           _SAUIProvidedViewContainerView ×3  ← 都是 alpha 0 的占位/门户
       UIImageView {-127,-137,426.67,310.67} alpha 0  ← 全屏残留, 不是封面

   两个关键结论:
     ① 封面是 **BSUICAPackageView**(CA 动画包), 不是 UIImageView, 也没有 CALayerHost。
        旧版 diFindContentLayer 找的是 "类名含 Host" 的层 → 永远找不到 → 只能退封面。
     ② 封面在**岛右侧**, 不是左边; 尺寸约等于岛高(37 vs 36.67)。

   所以本版改成:
     · 按"BSUICAPackageView / 带 CA 包的视图"直接定位封面那块;
     · 按它在宿主里的**真实相对位置**摆玻璃 —— 左就左, 右就右, 不再假设左侧;
     · 玻璃里放遮罩形状(素材) + 真实封面照(MediaRemote), 两层一起做蒙版。
   日志会打出 "遮罩命中: 封面=xxx 宿主=... 位置=(x,y) 边长=h", 一看就知道对不对。 */
/* 2.7.40: 视图(或其子层树)里有没有"可见的 CAPortalLayer"。
   268 日志铁证 —— 本机专辑头像住在
     SBSystemApertureSceneElementAccessoryPortalView {26x22@8}
   里的 CAPortalLayer(跨进程门户) 后面; 旧打分只认 BSUICAPackageView,
   小岛上没有 CA 包 → 全部候选 <100 分门槛 → 遮罩"经常不生效"。
   这里给门户候选开一条直通路。 */
/* 2.8.17: "这一层是被我们自己 alpha=0 藏掉的" 标记 —— 提前声明,
   因为 diViewHasVisiblePortal(2513) 要用它。藏层时存原始 alpha, 还原时清掉。 */
static char kDIMaskOrigAlphaKey;

// [Tweak.mm 行 3550-3568]
static BOOL diViewHasVisiblePortal(UIView *v) {
    if (!v) return NO;
    /* 2.8.17: 被我们藏掉的层仍然算"有门户"。
       287 日志铁证: 玻璃每帧在 (2.85,7.85) 和 (148.18,7.85) 之间横跳 ——
       diHideViewsNear 把左侧专辑层 alpha 置 0 → 下一帧重扫时这一层被判不可见 →
       候选落到右侧音频门户(22x22@155) → 藏右侧 → 再跳回左侧 …… 就是用户报的
       "两边闪"。藏是我们自己干的, 扫描时必须装看不见。 */
    BOOL hiddenByUs = (objc_getAssociatedObject(v, &kDIMaskOrigAlphaKey) != nil);
    NSMutableArray<CALayer *> *st = [NSMutableArray arrayWithObject:v.layer];
    int g2 = 0;
    while (st.count && g2++ < 60) {
        CALayer *l = st.firstObject; [st removeObjectAtIndex:0];
        if ([NSStringFromClass(l.class) containsString:@"CAPortalLayer"]
            && (!l.isHidden || [gDiOurHiddenLayers() containsObject:l])   /* 2.8.21: 我们藏的层仍算可见 */
            && (l.opacity > 0.05 || hiddenByUs) && l.bounds.size.width >= 12) return YES;
        for (CALayer *x in l.sublayers) [st addObject:x];
    }
    return NO;
}

// [Tweak.mm 行 3571-3620]
static BOOL diIsNowPlayingHost(UIView *host) {
    if (!host) return NO;
    BOOL playing = mrQueryOK ? musicPlaying : AVAudioSession.sharedInstance.isOtherAudioPlaying;
    if (!playing) return NO;
    CGSize hs = host.bounds.size;
    if (hs.width < 20 || hs.height < 20) return NO;
    /* 2.8.18: 判据收敛成"一对 accessory 门户"。音乐岛的固定结构是
       左槽专辑门户(26x22) + 右槽音频门户(22x22), 两个都在、都落在 18~40pt 内。
       288 日志铁证: 充电岛 / 展开的通知岛 330x72 里只有一整块
       `_SAUIProvidedViewContainerView(314x71@8,0)` 内容门户 + 一个通知头像
       `UIImageView(28x28@13,22)`, 旧判据(① 任何可见门户 / ② 大面积门户层)
       两条都会命中 —— 于是头像被当成专辑套了遮罩还转起来, 用户原话
       "展开岛 充电岛都会显示小专辑旋转, 那个我不需要"。
       现在必须左右成对: 通知岛/充电岛永远配不出这一对, 一律不碰。
       注意音频门户只判"存在"不判可见 —— 音频开关把它们 hidden 之后,
       音乐岛仍然是音乐岛, 不能因此掉遮罩。 */
    BOOL hasAlbum = NO, hasAudio = NO, hasAlbumAnim = NO;
    NSMutableArray<UIView *> *vs = [NSMutableArray arrayWithObject:host];
    int gv = 0;
    while (vs.count && gv++ < 200) {
        UIView *v = vs.firstObject; [vs removeObjectAtIndex:0];
        CGFloat vw = v.bounds.size.width, vh = v.bounds.size.height;
        NSString *cn = NSStringFromClass(v.class);
        if (vw >= 18 && vw <= 40 && vh >= 14 && vh <= 34
            && [cn containsString:@"ProvidedViewContainer"]) {
            CGRect r = [v convertRect:v.bounds toView:host];
            CGFloat nx = (r.origin.x + r.size.width * 0.5) / MAX(1.0, hs.width);
            CGFloat ar = vw / MAX(1.0, vh);
            if (nx < 0.45) { if (diViewHasVisiblePortal(v)) hasAlbum = YES; }
            else if (nx > 0.55 && ar > 0.75 && ar < 1.35) hasAudio = YES;
        }
        /* 音乐岛的专辑动效层: 系统只在"音乐播放岛"里放 DynamicAnimationView 36x36,
           通知岛(NBXLddClassic3View + 头像)和充电岛都没有这层。 */
        if ([cn containsString:@"DynamicAnimationView"]
            && vw >= 30 && vw <= 44 && vh >= 30 && vh <= 44) hasAlbumAnim = YES;
        for (UIView *c in v.subviews) [vs addObject:c];
    }
    /* 音频门户在某些系统状态(调音量时)会被临时换掉, 那时音乐岛仍然要遮罩,
       所以"左专辑门户 + 专辑动效层"也算成立; 反过来只认动效层不行(必须真有专辑门户)。 */
    return (hasAlbum && (hasAudio || hasAlbumAnim));
}

// [Tweak.mm 行 3623-3642]
static BOOL diIsNowPlayingHostCached(UIView *host) {
    if (!host) return NO;
    static NSMapTable *sCache;   // key=宿主(弱) value=@[time, w, h, result]
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sCache = [NSMapTable weakToStrongObjectsMapTable]; });
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    NSArray *e = [sCache objectForKey:host];
    if (e && now - [e[0] doubleValue] < 0.12
        && fabs(host.bounds.size.width  - [e[1] doubleValue]) < 2.0
        && fabs(host.bounds.size.height - [e[2] doubleValue]) < 2.0) return [e[3] boolValue];
    BOOL result = diIsNowPlayingHost(host);
    if (sCache.count > 8) [sCache removeAllObjects];
    [sCache setObject:@[@(now), @(host.bounds.size.width), @(host.bounds.size.height), @(result)]
               forKey:host];
    return result;
}

// [Tweak.mm 行 3645-3683]
static UIView *diFindAlbumSquareNear(UIView *host, CGRect coverRect, CGRect *outRect) {
    if (!host) return nil;
    CGFloat ccx = coverRect.origin.x + coverRect.size.width * 0.5;
    CGFloat ccy = coverRect.origin.y + coverRect.size.height * 0.5;
    UIView *best = nil;
    CGRect bestRect = CGRectZero;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:host];
    int g = 0;
    while (stack.count && g++ < 300) {
        UIView *v = stack.firstObject; [stack removeObjectAtIndex:0];
        NSString *cn = NSStringFromClass(v.class);
        BOOL ourView = [cn isEqualToString:@"DIMaskView"] || [cn isEqualToString:@"DIAnimView"]
                    || [cn isEqualToString:@"DIVideoView"];
        if (!ourView) { for (UIView *c in v.subviews) [stack addObject:c]; }
        if (v == host || ourView) continue;
        if ([cn containsString:@"ProvidedViewContainer"] || [cn containsString:@"AccessoryPortal"]
            || [cn containsString:@"Portal"]) continue;   /* 门户容器不算, 要的是本地方块 */
        CGRect r = [v convertRect:v.bounds toView:host];
        if (r.size.width < 18 || r.size.height < 18) continue;
        /* 2.8.17: 上限按形态放开 —— 富展开(407x201)的专辑方块比小岛大得多,
           卡 56 会找不到, 玻璃就只能按 26x22 门户画(用户: "展开岛专辑没遮罩/太小")。 */
        CGFloat maxSq = (host.bounds.size.height > 90.0) ? 82.0 : 56.0;
        if (r.size.width > maxSq || r.size.height > maxSq) continue;
        CGFloat sq = 1.0 - MIN(1.0, fabs(r.size.width - r.size.height) / MAX(r.size.width, r.size.height));
        if (sq < 0.85) continue;                          /* 要正方形 */
        CGFloat dx = fabs(r.origin.x + r.size.width * 0.5 - ccx);
        CGFloat dy = fabs(r.origin.y + r.size.height * 0.5 - ccy);
        if (dx > 18.0 || dy > 18.0) continue;             /* 要与封面同心 */
        if (r.size.width * r.size.height > bestRect.size.width * bestRect.size.height) {
            best = v; bestRect = r;
        }
    }
    if (outRect) *outRect = bestRect;
    return best;
}

// [Tweak.mm 行 3685-3811]
static UIImageView *diFindAlbumCoverView(UIView *host, CGRect *outFrame) {
    if (!host) return nil;
    CGSize hs = host.bounds.size;
    /* 2.7.45: 小岛态学到的"专辑在左槽还是右槽"。用户机 268/274 两份日志一致:
       小岛 166x37 / 185x52 时, 专辑门户都是左边 _SAUIProvidedViewContainerView(26x22@8,15),
       右槽 22x22 是音频。展开态 407x202 时两个门户搬到 (28,90) / (355,90), 分值几乎打平。
       把槽位记住, 展开态就不会再选错。 -1 = 还没学到。
       2.8.17: 上面这条"学习槽位"的老做法已废弃 —— 学习本身会被右侧音频门户抢先学走,
       且藏层后重扫会让候选漂移(两边闪)。现在固定"专辑在左半边", 右半边直接 0 分。 */
    UIImageView *best = nil;
    CGRect bestRect = CGRectZero;
    CGFloat bestScore = -1;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:host];
    int g = 0;
    /* 2.7.37: 把所有候选打一次日志(8s 节流) —— 遮罩挂错位置时一眼看出选中了谁 */
    NSMutableString *cand = nil;
    {
        static CFAbsoluteTime sLastCand;
        if (CFAbsoluteTimeGetCurrent() - sLastCand > 8.0) { sLastCand = CFAbsoluteTimeGetCurrent(); cand = [NSMutableString string]; }
    }
    while (stack.count && g++ < 400) {
        UIView *v = stack.firstObject; [stack removeObjectAtIndex:0];
        /* 2.8.14: 我们自己的注入视图(玻璃/帧率/视频)及其子树一律跳过 ——
           284 日志铁证: 展开态实例B把实例A画的玻璃(DIMaskView 28x28@13,22)当成
           "专辑封面"又画了一份 → 两个专辑 + 位置偏移(用户截图里大专辑左下那小方块)。
           不跳子树也不行: 玻璃内层 _artView 也是 18~48pt 方块, 会命中展开态兜底分支。 */
        NSString *cn0 = NSStringFromClass(v.class);
        BOOL ourView = [cn0 isEqualToString:@"DIMaskView"] || [cn0 isEqualToString:@"DIAnimView"]
                    || [cn0 isEqualToString:@"DIVideoView"];
        if (!ourView) { for (UIView *c in v.subviews) [stack addObject:c]; }
        if (v == host || ourView) continue;
        NSString *cn = cn0;
        BOOL isCA = [cn containsString:@"BSUICAPackage"] || [cn containsString:@"CAPackage"]
                 || [cn containsString:@"CAAnimation"];
        /* 2.7.40: 门户候选 —— 专辑头像所在的 accessory 门户(左 26x22) / 音频 accessory(右 22x22) */
        BOOL isPortal = ([cn containsString:@"AccessoryPortalView"] || [cn containsString:@"ProvidedViewContainer"]);
        CGRect r = [v convertRect:v.bounds toView:host];
        if (r.size.width < 8 || r.size.height < 8) continue;

        /* 打分。真机上候选通常是两个 CA 包:
             · 专辑  37x37    正方形, 边长≈岛高     ← 要它
             · 锁图标 12.8x16.9 不是正方形, 边长≈岛高的 1/3 ← 不要
           所以打分必须同时看"正方度"和"贴合岛高", 不能只看面积,
           否则小岛/充电岛上只剩锁图标时会被误当成专辑。
           2.7.37: 再加一条**靠右加分** —— 265 录屏里左侧方块是应用图标, 专辑在右(@123),
           之前左右两块打平按遍历顺序选中了左边 → 用户看到"遮罩在左边遮挡"。 */
        CGFloat side = MIN(r.size.width, r.size.height);
        CGFloat sq = 1.0 - MIN(1.0, fabs(r.size.width - r.size.height) / MAX(r.size.width, r.size.height));
        CGFloat ratio = side / MAX(1.0, hs.height);
        CGFloat fit = 1.0 - MIN(1.0, fabs(1.0 - ratio));
        /* 2.8.17: 靠左加分(原来靠右)。本机实测专辑固定在小岛左槽, 右侧是音频波形;
           旧代码"靠右加分"会去抢波形那一块, 是"两边闪"的帮手之一。 */
        CGFloat leftBias = (1.0 - MIN(1.0, r.origin.x / MAX(1.0, hs.width))) * 60.0;
        CGFloat score = -1;
        if (isPortal) {
            /* 2.7.45: 展开态两个 accessory 门户会打平(实测 26x22@28,90 得 223 / 22x22@355,90 得 222),
               差 1 分靠遍历顺序决定, 展开岛遮罩时有时无就是这么来的。
               现在用**形状记忆**定死: 小岛态专辑在左侧(_SAUIProvidedViewContainerView 26x22@8,15),
               音频/波形在右侧(22x22) —— 记住小岛学到的横向归一化位置, 展开态一律往那边靠。
               而且音频门户固定是 22x22 正方形、专辑门户 26x22 略宽, 宽度比也并入打分。 */
            CGFloat maxSide = MIN(96.0, hs.height * 1.1);
            if (r.size.width >= 16 && r.size.height >= 16
                && r.size.width <= maxSide && r.size.height <= maxSide
                && diViewHasVisiblePortal(v)) {
                CGFloat nx = (r.origin.x + r.size.width * 0.5) / MAX(1.0, hs.width);
                /* 2.8.17: 不再"学习"槽位, 也不再让右槽参与。
                   287 日志铁证: 玻璃每帧在左侧(2.85)和右侧(148.18)之间横跳 ——
                   右侧那个 22x22@(155,15) 是**音频波形门户**, 被当成专辑画了玻璃。
                   用户机小岛 185x52 的专辑门户实测固定在左侧
                   (_SAUIProvidedViewContainerView 26x22@8,15), 右侧永远是音频。
                   所以: 右半边(nx>0.52)的门户直接不给分; 左半边固定加分。
                   这样"关掉右侧音频开关"也不可能再影响专辑那一侧。 */
                if (nx >= 0.52) {
                    score = 0.0;
                } else {
                    CGFloat slotBonus = 30.0;
                    /* 音频门户是正方的 22x22; 专辑门户 26x22 → 宽高比 1.18, 给一点加分 */
                    CGFloat wideBonus = (r.size.width / MAX(1.0, r.size.height) > 1.10) ? 8.0 : 0.0;
                    score = 140.0 + slotBonus + wideBonus
                          + MIN(r.size.width, r.size.height) * 3.0 + sq * 20.0
                          - nx * 5.0;
                }
            } else {
                score = 5.0;
            }
        }
        else if (isCA && sq >= 0.8) score = 100.0 + sq * 40.0 + fit * 30.0 + side * 0.5 + leftBias;
        else if (isCA) score = 30.0 + fit * 10.0;      /* 细长/异形 CA 包: 图标/波形, 不是封面 */
        else if (sq > 0.65 && ratio > 0.5 && ratio < 1.8) score = 20.0 + sq * 10.0 + fit * 10.0;
        /* 2.8.13: 展开态专辑方块兜底 —— 展开岛的专辑画在 App 自己的门户里(远程像素,
           挂 mask 无效), 但系统会在原位放一个 20~44pt 的本地方块层(专辑底座)。
           按"正方形 + 左侧 + 垂直居中"认它, 用它定位我们的自绘玻璃。 */
        if (score < 100.0 && !isCA && sq >= 0.85
            && r.size.width >= 18 && r.size.height >= 18
            /* 2.8.17: 富展开(407x201)的专辑方块比小岛大不少, 上限按形态放开到 82,
               否则 60x60 的方块层进不来, 只能退到 26x22 门户 → 玻璃画得特别小。 */
            && r.size.width <= ((hs.height > 90.0) ? 82.0 : 48.0)
            && r.size.height <= ((hs.height > 90.0) ? 82.0 : 48.0)
            && r.size.width <= hs.width * 0.5
            /* 2.8.17: 只认左半边的方块 —— 右侧 22x22 是音频, 认了就会两边闪 */
            && ((r.origin.x + r.size.width * 0.5) / MAX(1.0, hs.width)) < 0.5) {
            CGFloat cyN = (r.origin.y + r.size.height * 0.5) / MAX(1.0, hs.height);
            CGFloat cxn = (r.origin.x + r.size.width * 0.5) / MAX(1.0, hs.width);
            CGFloat centerV = (1.0 - MIN(1.0, fabs(cyN - 0.5) * 2.0)) * 40.0;  /* 垂直居中加分 */
            CGFloat leftBias = (1.0 - MIN(1.0, cxn)) * 20.0;                   /* 靠左加分 */
            score = 60.0 + sq * 20.0 + MIN(r.size.width, r.size.height) * 0.6
                  + centerV + leftBias;
            /* 2.8.15: 展开态(富展开 407x202 / 系统默认展开 330x72)必须优先选这个
               本地方形专辑层, 而不是 26x22 的门户容器 —— 265 日志铁证: 展开态门户
               (140+30+8+78+18≈274)一直压着专辑方块(≈131), 玻璃按 26x22 画,
               系统那张 36x36 方形专辑四圈全露出来 → 用户看到"还是方的 + 多了一个显示"。
               展开态给方块层加分压过门户(门户最高 ~274), 且只加给左侧的
               (右侧 22x22 波形门户不能抢)。 */
            if (hs.height > 62 && cxn < 0.35) score += 220.0;
        }
        if (cand) [cand appendFormat:@" %@%@(%.0fx%.0f@%.0f,%.0f)分%.0f%@ |",
                       cn, isCA ? @"[CA]" : @"", r.size.width, r.size.height,
                       r.origin.x, r.origin.y, score,
                       (isPortal && score > 5.0) ? ((r.origin.x + r.size.width * 0.5) / MAX(1.0, hs.width) < 0.5 ? @"左槽" : @"右槽") : @""];
        if (score > bestScore) { bestScore = score; best = (UIImageView *)v; bestRect = r; }
    }
    if (cand.length) DLog(@"遮罩候选:%@", cand);
    /* 门槛: 太不像封面(比如只剩锁图标)就不认, 免得把遮罩挂在奇怪的地方 */
    if (bestScore < 100.0) { if (outFrame) *outFrame = CGRectZero; return nil; }
    if (best && outFrame) *outFrame = bestRect;
    return best;
}

// [Tweak.mm 行 4014-4044]
@end

/* 异步拿专辑封面 —— 2.8.13 起供自绘玻璃(旋转/展开态)使用 */
static void diNowPlayingArtworkAsync(void (^cb)(UIImage *, NSString *)) {
    static void (*mrGetInfo)(dispatch_queue_t, void (^)(NSDictionary *)) = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (h) mrGetInfo = (void (*)(dispatch_queue_t, void (^)(NSDictionary *)))dlsym(h, "MRMediaRemoteGetNowPlayingInfo");
        if (!mrGetInfo) DLog(@"遮罩专辑图: MediaRemote.framework %@ / MRMediaRemoteGetNowPlayingInfo %@",
                            h ? @"已加载" : @"打不开", @"取不到");
    });
    if (!mrGetInfo) { if (cb) cb(nil, nil); return; }
    mrGetInfo(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^(NSDictionary *d) {
        UIImage *img = nil;
        NSString *key = nil;
        if ([d isKindOfClass:NSDictionary.class]) {
            NSData *art = d[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
            if (art.length) img = [UIImage imageWithData:art];
            /* 2.8.13: 换歌识别键(标题+图长度) —— 只用长度太糙, 同名不同图会漏换 */
            key = [NSString stringWithFormat:@"%@|%@|%lu",
                   d[@"kMRMediaRemoteNowPlayingInfoTitle"] ?: @"-",
                   d[@"kMRMediaRemoteNowPlayingInfoArtist"] ?: @"-",
                   (unsigned long)art.length];
            static BOOL sTold;   /* 2.7.38: 专辑图为什么拿不到, 打一次就够 */
            if (!sTold) { sTold = YES; DLog(@"遮罩专辑图: NowPlayingInfo 键数=%lu artworkData=%@",
                                             (unsigned long)d.count, art.length ? @"有" : @"无"); }
        }
        dispatch_async(dispatch_get_main_queue(), ^{ if (cb) cb(img, key); });
    });
}

// [Tweak.mm 行 4054-4065]
static UIImage *diDownscaleArt(UIImage *img, CGFloat maxSide) {
    if (!img) return nil;
    CGFloat w = img.size.width, h = img.size.height;
    if (w <= 0 || h <= 0) return nil;
    CGFloat s = MIN(maxSide / w, maxSide / h);
    if (s >= 1.0) return img;
    CGSize sz = CGSizeMake(MAX(1.0, floor(w * s)), MAX(1.0, floor(h * s)));
    UIGraphicsImageRenderer *rd = [[UIGraphicsImageRenderer alloc] initWithSize:sz];
    return [rd imageWithActions:^(UIGraphicsImageRendererContext * _Nonnull c) {
        [img drawInRect:CGRectMake(0, 0, sz.width, sz.height)];
    }];
}

// [Tweak.mm 行 4067-4080]
static void diFetchSharedArt(BOOL force) {
    if (gSharedArtBusy) return;
    if (!force && CFAbsoluteTimeGetCurrent() - gSharedArtT < 3.0) return;
    gSharedArtBusy = YES;
    diNowPlayingArtworkAsync(^(UIImage *img, NSString *key) {
        gSharedArtBusy = NO;
        gSharedArtT = CFAbsoluteTimeGetCurrent();
        if (!img || !key) return;
        if ([key isEqualToString:gSharedArtKey]) return;      /* 没换歌 */
        gSharedArt = diDownscaleArt(img, 192.0);
        gSharedArtKey = [key copy];
        DLog(@"遮罩专辑图: 已更新(%@)", key);
    });
}

// [Tweak.mm 行 4083-4110]
static BOOL diMaskStatOf(NSString *path, double *outMtime, unsigned long long *outSize) {
    static NSString *sPath = nil;
    static double sMtime = 0;
    static unsigned long long sSize = 0;
    static CFAbsoluteTime sT = 0;
    static BOOL sOK = NO;
    if (sPath && [sPath isEqualToString:path] && CFAbsoluteTimeGetCurrent() - sT < 0.5) {
        if (outMtime) *outMtime = sMtime;
        if (outSize) *outSize = sSize;
        return sOK;
    }
    sPath = [path copy];
    sT = CFAbsoluteTimeGetCurrent();
    NSDictionary *at = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
    if (at) {
        sOK = YES;
        NSDate *md = at[NSFileModificationDate];
        sMtime = md ? md.timeIntervalSince1970 : 0;
        sSize = [at[NSFileSize] unsignedLongLongValue];
    } else {
        sOK = NO;
    }
    if (outMtime) *outMtime = sMtime;
    if (outSize) *outSize = sSize;
    return sOK;
}

// [Tweak.mm 行 4113-5845]
@implementation DIMaskView

static NSString *const kDIMaskLayerName = @"DriftIslandAlbumMask";
static char kCoverOrigMaskKey;
/* 2.7.45: 目标层归属谁的探针 —— 防止小岛/展开两个 DIMaskView 互相摘对方的蒙版 */
static char kMaskOwnerKey;
/* 2.8.15: 被藏专辑层的原始 alpha(关联对象 key, 见 diHideViewsNear)
   2.8.17: 定义已前移到 diViewHasVisiblePortal 之前(那里要读它判断"是不是我们自己藏的") */

/* 把 mask 从专辑层上摘掉并还原原值(通常原值就是 nil = 原生无蒙版)。
   必须在开关关闭 / 退出音乐 / 专辑换了 这三种情况下都调,
   否则会留一块永久的形状在系统封面上。 */
/* 2.7.45: 摘蒙版必须在关闭隐式动画的前提下做。
   否则系统那条 0.25s 的 mask 过渡会在我们刚摘掉后把旧 overlay 补回去,
   表现就是"关了开关还挂着, 再开一次就叠了两层" —— 这也是之前换素材看不出变化的原因之一。 */
static void diStripMaskFromCover(UIView *cover) {
    if (!cover) return;
    CALayer *target = cover.layer;
    if (!target || !target.mask) return;
    if ([target.mask.name isEqualToString:kDIMaskLayerName]) {
        CALayer *orig = objc_getAssociatedObject(cover, &kCoverOrigMaskKey);
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        target.mask = orig;                 /* 没记录过就是 nil → 恢复原生 */
        [CATransaction commit];
        objc_setAssociatedObject(cover, &kCoverOrigMaskKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    /* 顺带清掉可能残留的"隐式动画补间"对象, 免得它把旧 mask 又推回来 */
    [target removeAnimationForKey:@"mask"];
}

/* ===== 2.8.85: 残留遮罩兜底清扫 =====
   遮罩是"挂上去就一直留在层上"的, 只要有一次挂到了错误的层(展开/收起动画的中间帧,
   或者用户从 2.8.84 及更早版本升上来时留下的旧层), 它就会一直显示 —— 这正是
   332 反馈"偶尔还是会显示"的来源。这里每 2~5 秒扫一遍窗口树, 把所有
   DriftIslandAlbumMask 的层收掉:
     · 遮罩关闭时 → 全摘;
     · 遮罩开启时 → 只摘 >80pt 的大层(小岛头像那 22~26pt 的保留)。 */
static NSString *diMruSharedDir(void);   /* 实现在下方导出段 */

static BOOL diIsIOS17Up(void);   /* 定义在 2.9.37 段(下方), 这里先用 */

/* ===== 2.9.38: 把小岛真实形态写给 MediaRemoteUI =====
   369~379 的死结: iOS17 上 MRU 里那个头像视图恒 66x66, 它按 bounds 判形态永远得到
   "展开" → ① 它自己在收缩态也铺 66pt 玻璃(被外层裁成一牙 = 用户说的"变形");
   ② 它把 expanded=YES 写进 state.plist, SpringBoard 这边的小岛玻璃(2.8.75 那套)
   看到"展开"就整棵退场 → 小岛专辑只剩 MRU 那块错的。
   宿主真实尺寸只有 SpringBoard 知道(小岛 ~189x37 / 展开 407x202), 这里写给它。 */
/* ===== 2.9.61: 容器可见性 —— 形态播报的准入门槛 =====
   392 日志实锤: MRU 读到的 island.plist 在"小岛 189x37"与"展开 407x197"之间
   每隔 10~20 秒被翻一次面 —— 写"展开"的是那块**离屏残留**的 407x198 NowPlaying
   容器(躺在 alpha=0 的 portal 里), 它也会 layout、也会被 diIsNowPlayingHostCached
   命中。后果: MRU 的展开确认期(连续 1.2 秒说展开)被打断 → 展开遮罩有时生效
   有时不生效; 小岛态被写成"展开" → 大玻璃迟迟不拆。 */
static BOOL diContainerVisiblyShown(UIView *v) {
    if (!v || !v.window || v.isHidden) return NO;
    for (UIView *a = v; a && a != v.window; a = a.superview)
        if (a.isHidden || a.alpha < 0.01) return NO;
    return YES;
}

/* ===== 2.9.68: SpringBoard 玻璃交接标志 =====
   399 日志 + 视频实锤: 展开起手(宿主 209x40 → 240x70 之间)SpringBoard 已经让位
   (它按小岛尺寸判的), 而 MRU 也读到"小岛/过渡"把 66 的大玻璃拆了 —— 两边同时
   放手 → 中间 0.1~0.3 秒岛上没有遮罩, 露出来的就是系统那颗很小的原生专辑;
   长到 240x70 后 MRU 重新铺 66 → 用户看到"小专辑然后变大 / 底闪一下"。
   谁在画谁负责: SpringBoard 正画着小岛玻璃时, MRU 的大玻璃就该让; SpringBoard
   不画了(让位/拆掉), MRU 必须立刻接手, 不能等播报变成"展开"。
   这个标志每帧随岛容器布局一起写, 变化时绕过节流立即落盘。 */
static volatile int gDISBGlassOn = 0;

/* 2.9.69: 交接信号必须零延迟送达 —— 展开起手时宿主 bounds 可能只跳一两帧,
   之后就不再 layout, 单靠 layout hook 写盘的话 MRU 会读到"上一帧的 sb=1",
   于是它一直让位(空窗)。这里把最近一次播报的宿主尺寸记下来, sb 一变就用它
   立刻重写一份, 不依赖宿主是否还在 layout。 */
static CGFloat gDISBPubW = 0, gDISBPubH = 0;
static int gDISBPubM = -1;      /* 1=小岛 2=展开 0=过渡 */

static void diWriteIslandPlist(void) {
    if (gDISBPubW < 1.0 || gDISBPubH < 1.0) return;
    NSString *dir = diMruSharedDir();
    if (!dir.length) return;
    NSDictionary *d = @{@"w": @(gDISBPubW), @"h": @(gDISBPubH),
                        @"mini": @(gDISBPubM == 1 ? 1 : 0),
                        @"expand": @(gDISBPubM == 2 ? 1 : 0),
                        @"sb": @(gDISBGlassOn ? 1 : 0),
                        @"t": @(CFAbsoluteTimeGetCurrent()), @"v": DI_BUILD_VER};
    @try { [d writeToFile:[dir stringByAppendingPathComponent:@"island.plist"] atomically:YES]; }
    @catch (__unused NSException *e) {}
}

static void diPublishIslandState(CGSize hostSize, BOOL mini, BOOL expand) {
    if (hostSize.width < 1.0 || hostSize.height < 1.0) return;
    static CGFloat lw, lh; static CFAbsoluteTime lt; static int lm = -1; static int lsb = -1;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    int m = mini ? 1 : (expand ? 2 : 0);
    int sbNow = gDISBGlassOn ? 1 : 0;
    /* 2.9.68: 交接标志一变就必须立刻落盘 —— 展开起手只有这一瞬间能救 */
    if (lsb != sbNow) { lt = 0; lm = -9; }
    /* 2.9.55: 岛容器布局 hook 每帧都会调进来, 写盘压到 5Hz, 免得展开动画期间狂写
       2.9.65: 形态"卡在中间"(m=0, 展开/收起动画途中)时放宽到 16Hz ——
       MRU 靠这份文件判形态, 过渡帧写慢了它就会读到"上一帧的小岛",
       表现为"展开后专辑先很小再变大"。0.4 秒的动画最多多写 5~6 次, 可忽略。 */
    if (lt > 0 && now - lt < (m == 0 ? 0.06 : 0.2)) return;
    if (fabs(hostSize.width - lw) < 0.5 && fabs(hostSize.height - lh) < 0.5
        && m == lm && now - lt < 2.0) return;
    lw = hostSize.width; lh = hostSize.height; lm = m; lt = now; lsb = sbNow;
    gDISBPubW = hostSize.width; gDISBPubH = hostSize.height; gDISBPubM = m;
    diWriteIslandPlist();
}

/* ===== 2.9.55: 17 专用 —— 岛容器布局即播报真实尺寸 =====
   17 上 SpringBoard 侧遮罩整体让位(2.9.47), 小岛专辑改由 MediaRemoteUI 自绘。
   但 MRU 只看得到头像自己的 bounds: 展开态那颗 66x66 在岛收回后还会被 layout 到,
   它就会以为"还在展开" → 玻璃一直按 66pt 铺 → 用户说的"切换下一首放大就回不去"。
   这里直接在岛容器布局时把真实尺寸写过去, 不依赖小岛视频/遮罩探针是否在跑。
   16 完全不装这个 hook(一个字节都不影响 16)。 */
static void (*gDIHostPubOrig)(id, SEL);
static void diHostPubLayout(id self, SEL _cmd) {
    if (gDIHostPubOrig) gDIHostPubOrig(self, _cmd);
    @try {
        UIView *v = (UIView *)self;
        /* 2.9.61: 离屏残留容器(alpha=0 的 portal 里那块 407x198)不许播报 ——
           它就是 island.plist 每 10~20 秒被翻成"展开"的污染源(392 日志)。 */
        if (!diContainerVisiblyShown(v)) return;
        CGSize s = v.bounds.size;
        if (s.width < 1.0 || s.height < 1.0) return;
        BOOL mini = (s.height >= 24 && s.height <= 62
                     && s.width >= 100 && s.width <= 208
                     && s.width > s.height * 1.55);
        BOOL exp = (s.height >= 120 && s.height <= 300
                    && s.width >= 280 && s.width <= 440);
        diPublishIslandState(s, mini, exp);
    } @catch (__unused NSException *e) {}
}
static void diHostPubInstall(void) {
    if (!diIsIOS17Up()) return;
    static BOOL done;
    if (done) return;
    Class c = NSClassFromString(@"SBSystemApertureContainerView");
    if (!c) return;
    gDIHostPubOrig = NULL;
    MSHookMessageEx(c, @selector(layoutSubviews), (IMP)diHostPubLayout, (IMP *)&gDIHostPubOrig);
    done = YES;
    RLog(@"[形态播报] iOS17 岛容器 layout hook 已装(orig=%@)", gDIHostPubOrig ? @"有" : @"无");
}

/* 2.9.40: 宿主自己写的形态(3 秒内有效) —— SpringBoard 侧判断用 */
static BOOL diIslandStateMini(void) {
    static CFAbsoluteTime lastCheck; static BOOL cached;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - lastCheck < 0.4) return cached;
    lastCheck = now;
    NSString *dir = diMruSharedDir();
    if (!dir.length) { cached = NO; return NO; }
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:
                       [dir stringByAppendingPathComponent:@"island.plist"]];
    if (![d isKindOfClass:NSDictionary.class]) { cached = NO; return NO; }
    if (now - [d[@"t"] doubleValue] > 3.0) { cached = NO; return NO; }
    cached = [d[@"mini"] boolValue] && ![d[@"expand"] boolValue];
    return cached;
}

/* 2.9.64: 播报新鲜(≤1 秒)且明确说"展开"、而宿主尺寸还够着小岛窗口 = 正在展开过渡。
   注意与 diIslandStateMini 的区别: 那个 3 秒新鲜度(暂停时播报过期也返回 NO),
   这个只认 1 秒内的明确 expand —— 暂停时播报过期, 这里返回 NO, 不影响暂停遮罩。 */
static BOOL diIslandFreshExpand(void) {
    static CFAbsoluteTime lastCheck; static BOOL cached;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - lastCheck < 0.3) return cached;
    lastCheck = now;
    NSString *dir = diMruSharedDir();
    if (!dir.length) { cached = NO; return NO; }
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:
                       [dir stringByAppendingPathComponent:@"island.plist"]];
    if (![d isKindOfClass:NSDictionary.class]) { cached = NO; return NO; }
    if (now - [d[@"t"] doubleValue] > 1.0) { cached = NO; return NO; }
    cached = [d[@"expand"] boolValue] && ![d[@"mini"] boolValue];
    return cached;
}

/* ===== 2.8.86: 展开态由 MRU 亲口告诉我们 =====
   332/333 日志的死结: 展开后 SpringBoard 这边宿主的 bounds 一直停在 198x55
   (展开的内容是它内部那块 407x489 的跨进程 scene), 所以 2.8.84 的
   "高>70 或宽>240 就退出" **从来没有触发过** —— 日志里 展开=0 一直是 0,
   小岛那块 25pt 玻璃在展开时继续画, 于是头像旁边多出一个心形。
   现在换个判据: MediaRemoteUI 每帧都知道自己的头像是不是 66x66,
   它把 expanded 写进 state.plist, 这边只读结果, 不再猜尺寸。
   文件超过 4 秒没更新(MRU 没在跑/退出了)即视为非展开, 不会永久压着。 */
static BOOL diMruSaysExpanded(void) {
    static CFAbsoluteTime lastCheck; static BOOL cached;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - lastCheck < 0.15) return cached;   /* 2.8.87: 335 反馈"首次展开会闪", 收窄到 150ms */
    lastCheck = now;
    NSString *dir = diMruSharedDir();
    if (!dir.length) { cached = NO; return NO; }
    NSString *p = [dir stringByAppendingPathComponent:@"state.plist"];
    NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:p error:NULL];
    NSDate *md = attr[NSFileModificationDate];
    if (!md || now - md.timeIntervalSince1970 > 4.0) { cached = NO; return NO; }
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:p];
    /* 2.8.87: 迟滞 —— 展开/收起动画里 MRU 的头像会在 23↔66 之间抖,
       状态文件跟着 0/1 翻, 这边就会"刚收掉又画回去", 表现就是闪好几次。
       见过展开后 1.5 秒内一律按展开处理, 动画期间不会再冒出一块玻璃。 */
    static CFAbsoluteTime lastExpandedAt;
    BOOL raw = [d[@"expanded"] boolValue];
    if (raw) lastExpandedAt = now;
    cached = raw || (lastExpandedAt > 0 && now - lastExpandedAt < 1.5);
    return cached;
}
/* 我们自己玻璃内部的形状层也叫 kDIMaskLayerName, 清扫时必须放过它,
   否则"清残留"会把正在旋转的玻璃削成方形。 */
static BOOL diInsideOwnMaskView(UIView *v) {
    for (UIView *a = v; a; a = a.superview)
        if ([a isKindOfClass:DIMaskView.class]) return YES;
    return NO;
}
static void diSweepMasks(BOOL onlyLarge) {
    NSMutableArray<UIWindow *> *wins = [NSMutableArray array];
    @try {
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
            if ([s isKindOfClass:UIWindowScene.class])
                [wins addObjectsFromArray:((UIWindowScene *)s).windows];
    } @catch (__unused NSException *e) {}
    if (!wins.count) return;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithArray:wins];
    NSUInteger budget = 4000;
    while (stack.count && budget--) {
        UIView *v = stack.lastObject; [stack removeLastObject];
        CALayer *m = v.layer.mask;
        if (m && [m.name isEqualToString:kDIMaskLayerName] && !diInsideOwnMaskView(v)) {
            CGSize sz = v.bounds.size;
            if (!onlyLarge || MAX(sz.width, sz.height) > 80.0) {
                diStripMaskFromCover(v);
                RLog(@"[遮罩清扫] 摘除残留蒙版 %@ %.0fx%.0f (仅大层=%d)",
                     NSStringFromClass(v.class), sz.width, sz.height, onlyLarge);
            }
        }
        for (UIView *c in v.subviews) [stack addObject:c];
    }
}

/* 2.7.26: 挂蒙版要挂哪些层。

   254 号日志铁证 ——
      遮罩挂上: 封面=BSUICAPackageView 37x37@(123,-0) 岛=166x37 素材=Mask.png
   日志说挂上了, 但用户画面**毫无变化**。原因: BSUICAPackageView 是 CA 动画包,
   它的画面由跨进程远程层渲染, 给它自己的 layer 设 mask 会被那层渲染绕过 ——
   mask 在不在树里都能读到, 但就是不参与裁剪。

   所以这里把**父容器**也列为目标: 父容器是普通 UIView, 它的 mask 会连同
   所有子层(含那个 CA 包)一起裁 —— 这条路必然生效。两者都挂, 谁生效都行。
   父容器尺寸不能比封面大太多(大太多说明抓到的是整岛容器, 裁的范围就错了)。 */
static NSArray<UIView *> *diMaskTargetsFor(UIView *cover) {
    if (!cover) return @[];
    /* ===== 2.8.85: 绝对尺寸硬闸门 =====
       332 反馈: 展开岛下方"偶尔还会显示"那块心形模糊底。根因与宿主形态判定无关 ——
       只要某一帧 cover/parent 抓到了展开态的大背景(几百 pt), 它就会被裁成心形。
       这里加一条和形态判定无关的死规则: 遮罩只挂在 ≤80pt 的小方块上,
       超过 80pt 的视图(岛背景/模糊底/整块内容视图)一律不碰。
       小岛专辑位 22~26pt、展开位 36~66pt 都在门内, 背景层全部在门外。 */
    CGSize csz0 = cover.bounds.size;
    if (MAX(csz0.width, csz0.height) > 80.0) return @[];
    NSMutableArray *out = [NSMutableArray array];
    UIView *pv = cover.superview;
    if (pv && pv.bounds.size.width > 6 && pv.bounds.size.height > 6) {
        CGFloat cw = MAX(8, cover.bounds.size.width), ch = MAX(8, cover.bounds.size.height);
        /* 2.7.42: 2.5 倍门槛对小岛够用, 但展开态专辑门户的父层可能是整块内容视图
           (407x202), 一刀切会丢掉父层 —— 而 CA 包恰恰只有挂父层才裁得动。
           所以再放一条: 父层是 *ProvidedViewContainer/Accessory* 这类"专属容器"时,
           即便大一些也收(它们是专辑自己的容器, 不会误伤岛的其他部分)。 */
        NSString *pcn = NSStringFromClass(pv.class);
        BOOL ownContainer = [pcn containsString:@"ProvidedViewContainer"]
                         || [pcn containsString:@"AccessoryView"]
                         || [pcn containsString:@"AccessoryPortalView"];
        /* 2.7.45: 专属容器也不能无限大 —— 展开态 407x202 的 contentView 也叫 *View,
           给它挂 mask 会把歌词/按钮一起裁掉, 用户看到的是"整个岛被挖空"。
           所以再加一条绝对上限: 父层面积不超过封面的 4 倍。 */
        CGFloat pw2 = pv.bounds.size.width, ph2 = pv.bounds.size.height;
        BOOL sizeOK = (pw2 <= cw * 2.5 && ph2 <= ch * 2.5);
        BOOL absOK  = (pw2 <= cw * 3.2 && ph2 <= ch * 3.2);
        /* 2.8.85: 父层同样受 80pt 绝对上限约束 —— 心形底就是从这里漏出去的 */
        BOOL smallOK = (MAX(pw2, ph2) <= 80.0);
        if ((sizeOK || (ownContainer && absOK)) && smallOK) [out addObject:pv];
    }
    [out addObject:cover];
    return out;
}

/* 给专辑层挂上形状蒙版。mask 用 **mask layer 的 alpha 通道**做裁剪,
   所以形状图必须是"实心=不透明 / 其余=透明", diMaskAlphaCached 产出的正是这种图。 */
/* 2.7.42: 蒙版旋转角(°), 由 step 每帧推进, 自绘玻璃的 transform 用它。
   2.8.13: 旋转只由玻璃(专辑图+遮罩同一视图)的 transform 实现 ——
   旧版"给 mask.contents 换旋转位图"的路子已删(真机上会把遮罩整个转没)。 */
static CGFloat gMaskRotDeg = 0;


/* 2.7.45: 旋转角推进(进程级, 两个探针实例共享一个时间基准) */
static CFTimeInterval gRotTS = 0;
static void diAdvanceMaskRotation(CFTimeInterval t) {
    if (t <= 0) return;
    if (gRotTS <= 0 || t < gRotTS) { gRotTS = t; return; }
    double dt = t - gRotTS;
    if (dt < 1.0 / 240.0) return;                 /* 同一帧被两个实例先后调用: 只推一次 */
    if (dt > 0.5) dt = 1.0 / 60.0;                /* 掉帧/后台回来: 不要一口气跳一大截 */
    gRotTS = t;
    gMaskRotDeg += (maskRotateReverse ? -1.0 : 1.0) * maskRotateSpeed * dt;
    if (gMaskRotDeg >= 360.0) gMaskRotDeg -= 360.0;
    if (gMaskRotDeg <= -360.0) gMaskRotDeg += 360.0;
}

static BOOL diApplyMaskToCover(UIView *cover, UIImage *shape) {
    if (!cover || !shape || !shape.CGImage) return NO;
    CALayer *target = cover.layer;
    if (!target) return NO;
    /* 2.8.85: 最后一道闸 —— 超过 80pt 的层绝不挂遮罩; 已挂的立刻摘掉还原。
       防止任何调用路径(旧缓存目标 / 展开动画中间帧)把背景裁成心形。 */
    CGSize tsz = cover.bounds.size;
    if (MAX(tsz.width, tsz.height) > 80.0) {
        diStripMaskFromCover(cover);
        return NO;
    }

    /* 第一次挂之前把系统原来的 mask 存起来, 摘的时候原样还回去 */
    if (!objc_getAssociatedObject(cover, &kCoverOrigMaskKey) && target.mask &&
        ![target.mask.name isEqualToString:kDIMaskLayerName]) {
        objc_setAssociatedObject(cover, &kCoverOrigMaskKey, target.mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    CALayer *ml = target.mask;
    BOOL owned = [ml.name isEqualToString:kDIMaskLayerName];
    if (!owned) {
        ml = [CALayer layer];
        ml.name = kDIMaskLayerName;
    }
    /* 2.7.43: 用**呈现层**尺寸, 且 setFrame 与 transform 分开设置 ——
       CALayer 里设置 frame 会同时改写 position/bounds/transform, 顺序错了
       旋转会被下一次 frame 赋值抹掉(这就是"打开旋转完全没效果"的直接原因)。
       所以: 先定 position/bounds(不碰 frame), 最后再设 transform。
       2.8.13: 修"遮罩不圆" —— 283 日志铁证: 专辑门户是 26x22 的**非方形**容器
       (_SAUIProvidedViewContainerView 26x22@8,15), 而素材是 1100x1100 的方形图,
       kCAGravityResize 把方形直接拉进 26x22 → 圆被压成椭圆(宽高比 1.18)。
       修法: mask 层取被裁层的**中心正方形**(边长=短边), 素材只铺满这个方块 ——
       圆永远是圆的。正方形之外的部分被裁层照常隐藏, 不影响布局。 */
    CALayer *pl2 = target.presentationLayer ?: target;
    CGRect mb = pl2.bounds;
    if (mb.size.width < 4 || mb.size.height < 4) mb = target.bounds;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    ml.contentsScale = UIScreen.mainScreen.scale;
    ml.opaque = NO;
    ml.anchorPoint = CGPointMake(0.5, 0.5);

    /* mask 层的铁律(2.6.x~2.8.12 四版旋转 bug 换来的):
       ① 永远只是一张**平面** contents, 不加子层、不加 transform ——
          iOS 对 CALayer.mask 的处理是"整体 rasterize 到被裁层 bounds 里",
          带子层/transform 的 mask 在真机上会被退化成"整块实心"或"整块消失";
       ② 永远保持挂载状态, 任何分支都不能把它换成空层/空 contents;
       ③ 2.8.13 起旋转整体移出本函数 —— 改由自绘玻璃的 transform 实现,
         这条路只贴静态形状图。 */
    CGSize ms = mb.size;
    CGFloat sq2 = MIN(ms.width, ms.height);          /* 2.8.13: 中心正方形, 保圆 */
    ml.position = CGPointMake(ms.width * 0.5, ms.height * 0.5);
    ml.bounds = CGRectMake(0, 0, sq2, sq2);
    ml.transform = CATransform3DIdentity;
    ml.contentsGravity = kCAGravityResize;
    ml.contentsRect = CGRectMake(0, 0, 1, 1);
    ml.masksToBounds = NO;
    for (CALayer *s in [ml.sublayers copy]) [s removeFromSuperlayer];   /* 清掉旧版残留的子层 */

    /* 2.8.13: 旋转不再走这里 —— 位图旋转(旧方案)在真机上会把遮罩整个转没,
       用户原话"打开素材旋转直接隐藏了"。旋转现在只由自绘玻璃的 transform 实现
       (见 diPaintGlassAt), 系统 mask 这条路永远只贴静态形状图。 */
    CGImageRef use = shape.CGImage;
    /* 2.7.45: 只有 contents 真的换了才赋值 —— CALayer 只要被赋 contents 就会重新生成
       一张纹理, 60fps 无脑赋值会让专辑画面每帧重建, 掉帧/闪烁都由此而来。 */
    if (ml.contents != (__bridge id)use) ml.contents = (__bridge id)use;
    /* 关键: mask 必须**在挂载状态**。历史上"打开旋转 = 取消遮罩"
       是因为旧版在旋转分支里把 mask 换成了空层/空 contents, 系统就当成无蒙版。 */
    if (!owned || target.mask != ml) target.mask = ml;
    [CATransaction commit];
    return YES;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = YES;
        self.layer.anchorPoint = CGPointMake(0.5, 0.5);
        self.hidden = YES;                  /* 探针不画东西 */
        _targets = [NSHashTable weakObjectsHashTable];

        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step)];
        /* 2.8.16: 探针 60 → 30fps。旋转已经交给 CABasicAnimation 在渲染服务器上插值,
           探针这边只剩"看宿主尺寸变没变"这一件事, 30fps 完全够用(响应 33ms),
           CPU 占用直接减半。原先 60fps × 两个实例(岛 + 镜像)是掉帧主因之一。 */
        _link.preferredFramesPerSecond = 30;
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    return self;
}

- (NSInteger)diLiveTargetCount { return (NSInteger)_targets.count; }

- (void)dealloc {
    for (UIView *t in _targets.allObjects) diStripMaskFromCover(t);
    [_link invalidate];
}

/* 关开关 / 不是小岛 / 素材没了 —— 统一从这里撤, 保证一定把系统封面还原 */
- (void)diTeardown {
    for (UIView *t in _targets.allObjects) {
        diStripMaskFromCover(t);
        /* 2.7.45: 一并释放归属, 否则这块专辑会被"已销毁的探针"永久占着,
           另一个探针再也挂不上 (展开岛遮罩不生效的另一半原因)。 */
        DIMaskView *owner = objc_getAssociatedObject(t.layer, &kMaskOwnerKey);
        if (owner == self) objc_setAssociatedObject(t.layer, &kMaskOwnerKey, nil, OBJC_ASSOCIATION_ASSIGN);
    }
    [_targets removeAllObjects];
    _coverV = nil;
    [self diRestorePainted];
    if (!self.hidden) { self.hidden = YES; self.loggedShow = NO; }
    _loggedPaint = NO;
    _lastSide = 0;
    _lastTS = 0;
    _rotDeg = 0;
    /* 2.7.45: 不再把 gMaskRotDeg 归零 —— 这个角度是全局共享的, 小岛实例 teardown
       (比如岛刚收回) 会把展开实例正在用的角度清零, 表现就是"旋转一卡一卡 / 突然不转"。
       角度只在"旋转开关关掉"时由 step 统一归零。 */
    /* 2.8.13: 玻璃模式标志一并清掉, 下次进来重新判定 */
    if (self.glassOn) { gDISBGlassOn = 0; diWriteIslandPlist(); }   /* 2.9.68: 我这边放手了, MRU 该接手 */
    _glassOn = NO;
    _glassMiss = 0;
    _freezeSide = 0;   /* 2.9.65: 边长锁一起清, 下次重新锁 */
    /* 2.8.16: 玻璃拆了就把旋转 CA 动画一起摘掉, 否则视图藏起来动画还在跑(白耗电) */
    if (self.rotInstalled) {
        [_artView.layer removeAnimationForKey:@"diSpin"];
        self.rotInstalled = NO;
    }
    self.cacheCoverV = nil;
    self.cacheSqView = nil;
    self.cacheSqRect = CGRectZero;
}

/* 2.8.15: 把被我们藏起来的系统封面层还原(统一走 hiddenViews 弱表) */
- (void)diRestorePainted {
    [self diRestoreHiddenViews];
}

/* 2.8.15: 藏掉专辑中心附近所有本地方层 —— 小岛态门户底座(26x22)、
   展开态方形专辑层(36x36)、以及任何重复画专辑的本地视图(用户报的"多了一个显示")。
   原始 alpha 用关联对象挂在层上, 弱表记录都藏了谁, teardown 统一还原。
   半径由调用方按玻璃边长给(side/2+6), 尺寸闸门 12~64pt 天然排除了:
     · 展开态的大门户容器(几百 pt, 藏了会连歌词一起没了);
     · 右侧音频门户(22x22, 圆心在岛另一侧, 距专辑中心远大于半径);
     · 歌词/按钮( bounds 超 64pt, 且不在 album 半径内)。
   注意门户视图(26x22)本身要藏 —— 小岛态专辑就画在它里面, 藏它的 alpha
   就是藏远程专辑画面(2.8.13/2.8.14 验证过 safe)。 */
- (void)diHideViewsNear:(CGPoint)center radius:(CGFloat)radius inHost:(UIView *)host glass:(CGRect)glass {
    if (!host) return;
    if (!self.hiddenViews) self.hiddenViews = [NSHashTable weakObjectsHashTable];
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:host];
    int g = 0;
    while (stack.count && g++ < 300) {
        UIView *v = stack.firstObject; [stack removeObjectAtIndex:0];
        NSString *cn = NSStringFromClass(v.class);
        BOOL ourView = [cn isEqualToString:@"DIMaskView"] || [cn isEqualToString:@"DIAnimView"]
                    || [cn isEqualToString:@"DIVideoView"];
        if (!ourView) { for (UIView *c in v.subviews) [stack addObject:c]; }
        if (v == host || ourView) continue;
        CGSize s = v.bounds.size;
        if (s.width < 12 || s.height < 12 || s.width > 64 || s.height > 64) continue;
        /* 半径闸门: 中心距(换算到宿主坐标) */
        CGPoint vc = [v convertPoint:CGPointMake(s.width * 0.5, s.height * 0.5) toView:host];
        CGFloat dx = fabs(vc.x - center.x), dy = fabs(vc.y - center.y);
        if (dx > radius || dy > radius) continue;
        /* 2.8.21: 只藏"像专辑"的层 —— 291 日志实锤: 220x38 形态下专辑旁边那个
           58x17 的标题容器(中心只差 6pt)也被藏了, 用户看到标题没了。
           两条一起判: ① 接近正方形(专辑门户 26x22 / 方块 36x36 都是;
           标题条 58x17 宽高比 3.4, 不是); ② 与玻璃正方形的交叠 ≥ 自身面积 50%
           (玻璃都盖不住大多的, 本来就不是专辑)。 */
        CGRect r = [v convertRect:v.bounds toView:host];
        CGFloat sqv = 1.0 - MIN(1.0, fabs(s.width - s.height) / MAX(s.width, s.height));
        if (sqv < 0.6) continue;
        CGRect inter = CGRectIntersection(r, glass);
        if ((inter.size.width * inter.size.height) < (s.width * s.height) * 0.5) continue;
        /* 已经藏过就跳过(幂等, 别把已藏的 0 再当原始值存一遍) */
        if (objc_getAssociatedObject(v, &kDIMaskOrigAlphaKey)) continue;
        objc_setAssociatedObject(v, &kDIMaskOrigAlphaKey,
                                 @(v.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [self.hiddenViews addObject:v];
        v.alpha = 0.0;
        static CFAbsoluteTime sHideT;
        if (CFAbsoluteTimeGetCurrent() - sHideT > 2.0) {
            sHideT = CFAbsoluteTimeGetCurrent();
            DLog(@"遮罩藏专辑层: %@ %.0fx%.0f 中心距(%.0f,%.0f) (半径%.0f)",
                 cn, s.width, s.height, dx, dy, radius);
        }
    }
}

/* 2.8.15: 还原所有被藏起来的层(alpha 从关联对象读回来) */
- (void)diRestoreHiddenViews {
    for (UIView *v in self.hiddenViews) {
        NSNumber *orig = objc_getAssociatedObject(v, &kDIMaskOrigAlphaKey);
        if (orig) { v.alpha = orig.doubleValue; objc_setAssociatedObject(v, &kDIMaskOrigAlphaKey, nil, OBJC_ASSOCIATION_ASSIGN); }
    }
    [self.hiddenViews removeAllObjects];
}

/* 2.7.29 自绘玻璃(2.8.13 重写为旋转主路径)。

   为什么旋转必须走自绘:
     系统那张专辑是跨进程门户(CAPortalLayer), 我们碰不到它的像素,
     给它挂 mask 已经要绕一大圈, 想让"专辑本身转起来"根本无解。
     所以旋转开启时改成自己画: MediaRemote 拿专辑图 → 放进我们自己的视图 →
     套遮罩形状蒙版 → 整个视图加旋转 transform。内容和蒙版都在同一棵
     我们自己的 layer 树上, 一起转, 圆也由我们自己保证(视图强制正方形)。

   2.8.13 修正 2.7.29 的两个老问题:
     ① 玻璃每帧用 center/bounds 定位(不再直接赋 frame) —— 带 transform 时
        赋 frame 是 undefined, 旋转会被抹掉;
     ② 遮罩层铺满正方形(视图本身就是方的), 素材不再被拉扁。 */
- (void)diPaintGlassAt:(CGRect)rect over:(UIView *)cover art:(UIImage *)art {
    /* 2.8.13: 玻璃强制成正方形并居中在原 rect —— 专辑封面是圆的,
       绝不能被一个 26x22 之类的细长候选压扁(283 日志里就是这么椭的)。
       2.8.16: 边长改成"岛里放得下"的算法 + 用户可调比例。
       286 反馈: "加上遮罩后专辑大了一点点, 边上会被裁剪, 岛显示不了那么大"。
       实测小岛 185x52、系统专辑 36x36 在 y=8..44 刚好; 而按并集算出来的
       44x44 @y=9.4 会顶到岛底(53.4 > 52), 被岛本身裁掉一圈。
       所以: 边长 = min(候选短边, 岛高-10, 46) × 遮罩大小%; 上下各留 5pt 呼吸位。
       比例在设置页「遮罩大小(%)」里 50~115 自己调, 不用等改代码。 */
    CALayer *hpl = self.superview.layer.presentationLayer;
    CGSize hs = hpl ? hpl.bounds.size : self.superview.bounds.size;
    diISRegisterGlass(self);   /* 3.0.84: 让岛特效认识这块玻璃 */
    CGFloat side = MIN(rect.size.width, rect.size.height);
    CGFloat hLimit = hs.height - 10.0;
    if (hLimit < 14.0) hLimit = 14.0;
    if (side > hLimit) side = hLimit;
    /* 2.8.17: 上限按形态分 —— 小岛(高≤84)最多 46, 展开岛最多 72
       (富展开 407x201 的专辑方块比小岛大, 卡 46 会明显偏小)。 */
    CGFloat cap = (hs.height > 90.0) ? 72.0 : 46.0;
    if (side > cap) side = cap;
    if (side < 14.0) side = 14.0;
    side = side * (maskScale / 100.0);
    if (side > 60.0) side = 60.0;
    if (side < 10.0) side = 10.0;
    /* ===== 2.9.65: 过渡帧锁定边长(修"从小岛展开时专辑抖一下") =====
       396 日志实锤: 小岛稳定态下宿主在 127x37 / 137x42 / 191x41 / 193x37 之间
       来回变(展开起手/波形进出), 封面候选跟着从 26x22@(8,7.3) 跳到
       31.2x26.4@(9.6,8.8) → 玻璃边长 25.3 ↔ 30.4 来回跳, 肉眼就是"抖一下"。
       尺寸还在变的那几帧沿用上一次稳定时的边长, 圆心照旧跟随(位置是平滑的,
       不会露出系统方角); 稳定 2 帧后自动解锁校准。
       差 >12pt 说明真的是换了形态(不是过渡抖动), 照常放行。 */
    if (self.freezeSide > 0 && fabs(side - self.freezeSide) < 12.0) side = self.freezeSide;
    CGFloat cx = rect.origin.x + rect.size.width * 0.5;
    CGFloat cy = rect.origin.y + rect.size.height * 0.5;
    CGRect square = CGRectMake(cx - side * 0.5, cy - side * 0.5, side, side);
    static CGRect sLastGlass;
    if (!CGRectEqualToRect(sLastGlass, square)) {
        sLastGlass = square;
        DLog(@"遮罩玻璃: 候选=%@ 岛=%.0fx%.0f 比例=%.0f%% → 正方形=%.1fx%.1f (专辑图%@ 旋转=%@)",
             NSStringFromCGRect(rect), hs.width, hs.height, maskScale, side, side,
             art ? @"有" : @"无", maskRotateOn ? @"开" : @"关");
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    /* 2.8.13: 外层玻璃永远不转, 用 bounds+center 定位。
       2.8.16: 只在真的变了才写 —— 每帧无脑赋值会触发 UIView 布局回调链。 */
    CGRect wantB = CGRectMake(0, 0, side, side);
    CGPoint wantC = CGPointMake(cx, cy);
    if (!CGRectEqualToRect(self.bounds, wantB)) self.bounds = wantB;
    if (!CGPointEqualToPoint(self.center, wantC)) self.center = wantC;
    if (self.hidden) self.hidden = NO;
    if (self.alpha != 1.0) self.alpha = 1.0;
    /* 3.0.84: 以前这里无条件复位成 identity —— 会把「岛专辑律动」每帧抹掉。
       改成"写进 fxScale 的值"(开关关着就是 1.0, 与旧行为完全一致)。 */
    {
        CGFloat fs = (islandBeatOn && self.fxScale > 0.01) ? self.fxScale : 1.0;
        CGAffineTransform want = CGAffineTransformMakeScale(fs, fs);
        if (!CGAffineTransformEqualToTransform(self.transform, want)) self.transform = want;
    }
    if (self.backgroundColor != [UIColor clearColor]) self.backgroundColor = [UIColor clearColor];

    /* 2.8.15: 2.8.14 的黑色盖布整条删除 —— 它本身就是用户看到的"多了一个显示"
       (黑色圆角块贴在专辑旁边), 而且盖布永远比系统专辑小, 该露的方角照样露。
       现在改成"把系统专辑那层直接藏掉": 专辑中心附近、12~64pt 的本地视图
       全部 alpha=0 —— 小岛态门户(26x22, 专辑就画在它里面)、方形专辑层(36x36)、
       以及任何重复画专辑的本地视图("多了一个显示")一并藏掉。
       2.8.16: 藏层是"遍历整棵树 + 改 alpha", 不能每帧做。改成
       边长/中心变化超过 1pt 才重算, 另外每 0.8s 兜底同步一次
       (系统重建专辑层时才会漏, 0.8s 内补上, 肉眼看不到)。 */
    if (!self.hiddenViews) self.hiddenViews = [NSHashTable weakObjectsHashTable];
    {
        static CFAbsoluteTime sHideSync;
        BOOL moved = (fabs(side - self.lastGlassSide) > 1.0
                      || fabs(cx - self.lastGlassCenter.x) > 1.0
                      || fabs(cy - self.lastGlassCenter.y) > 1.0);
        BOOL force = (CFAbsoluteTimeGetCurrent() - sHideSync > 0.8);
        if (moved || force) {
            self.lastGlassSide = side;
            self.lastGlassCenter = CGPointMake(cx, cy);
            if (force) sHideSync = CFAbsoluteTimeGetCurrent();
            [self diHideViewsNear:CGPointMake(cx, cy) radius:side * 0.5 + 5.0 inHost:self.superview
                            glass:CGRectMake(cx - side * 0.5, cy - side * 0.5, side, side)];
        }
    }

    /* 内层: 旋转载体。专辑图 + 遮罩形状都在这一棵我们自己的 layer 树上,
       加旋转 transform 就是"专辑跟遮罩一起 360° 转"; 反转由负角速度实现。 */
    if (!_artView) {
        _artView = [[UIView alloc] initWithFrame:CGRectZero];
        _artView.userInteractionEnabled = NO;
        _artView.backgroundColor = [UIColor clearColor];
        [self addSubview:_artView];
    }
    {
        CGRect artB = CGRectMake(0, 0, side, side);
        if (!CGRectEqualToRect(_artView.bounds, artB)) {
            _artView.bounds = artB;
            _artView.center = CGPointMake(side * 0.5, side * 0.5);
        }
    }
    _artView.layer.masksToBounds = YES;
    if (art && _artView.layer.contents != (__bridge id)art.CGImage) {
        _artView.layer.contents = (__bridge id)art.CGImage;
        _artView.layer.contentsGravity = kCAGravityResizeAspectFill;
    }

    CALayer *ml = _artView.layer.mask;
    if (![ml.name isEqualToString:kDIMaskLayerName]) {
        ml = [CALayer layer];
        ml.name = kDIMaskLayerName;
        _artView.layer.mask = ml;
    }
    /* 2.8.13: 蒙版层铺满正方形 —— 内层视图本身就是方的, 素材不再被拉扁 */
    if (!CGRectEqualToRect(ml.frame, _artView.bounds)) ml.frame = _artView.bounds;
    /* 2.8.13: contents 只在真的换了图时才赋值 —— 每帧无脑赋值会让 CA 重新生成
       纹理, 旋转时表现为闪烁/掉帧 */
    if (ml.contents != (__bridge id)self.maskImg.CGImage) {
        ml.contents = (__bridge id)self.maskImg.CGImage;
        ml.contentsGravity = kCAGravityResize;
        ml.contentsScale = UIScreen.mainScreen.scale;
        ml.opaque = NO;
    }
    /* ===== 2.8.16: 旋转交给 CoreAnimation 无限循环 =====
       286 反馈: "小岛到展开明显掉帧, 一卡一卡"。
       之前是每帧写 `_artView.transform = 角度` —— 60fps 下等于每秒 60 次
       提交渲染事务, 每次都打断 CA 合成, 旋转本身看着还行, 但整机 UI 掉帧。
       现在只装一次 CABasicAnimation(repeatCount=∞), 由渲染服务器按 VSync 插值,
       CPU 侧零开销; 速度/反向/开关变了才重装。 */
    BOOL wantRot = maskRotateOn && fabs(maskRotateSpeed) > 0.01;
    BOOL rotDirty = (wantRot != self.rotInstalled)
        || (wantRot && (fabs(self.rotInstalledSpeed - maskRotateSpeed) > 0.01
                        || self.rotInstalledRev != maskRotateReverse));
    if (rotDirty) {
        [_artView.layer removeAnimationForKey:@"diSpin"];
        self.rotInstalled = NO;
        if (wantRot) {
            CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
            spin.fromValue = @(0.0);
            spin.toValue = @(maskRotateReverse ? -2.0 * M_PI : 2.0 * M_PI);
            spin.duration = 360.0 / fabs(maskRotateSpeed);
            spin.repeatCount = HUGE_VALF;
            spin.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
            spin.removedOnCompletion = NO;
            [_artView.layer addAnimation:spin forKey:@"diSpin"];
            diSpinRegister352(_artView.layer);   /* SB 侧: 复用 352 的播放状态冻结 */
            self.rotInstalled = YES;
            self.rotInstalledSpeed = maskRotateSpeed;
            self.rotInstalledRev = maskRotateReverse;
        }
    }
    if (!CGAffineTransformIsIdentity(_artView.transform))
        _artView.transform = CGAffineTransformIdentity;
    self.paintT = CFAbsoluteTimeGetCurrent();
    [CATransaction commit];
}

- (void)step {
    if(gScreenOff328 || gLocked){[self diTeardown];_link.paused=YES;return;}
    @try {
        UIView *host = self.superview;
        if (!host || host.window == nil) { [self diTeardown]; if (++_miss > 20) _link.paused = YES; return; }

        /* ===== 2.9.40: 形态必须先播报, 而且必须在"展开就退场"之前 =====
           2.9.38 把写 island.plist 放在了所有闸门之后, 结果死锁:
           SpringBoard 一进来就被 diMruSaysExpanded() 挡住退场 → 永远走不到写盘,
           MRU 读不到真实形态 → 继续按 66pt 判成展开 → 又写 expanded=1。
           现在把播报提到最前面, 环就解开了(宿主尺寸只有这边知道)。 */
        /* ===== 2.9.55: 16 完全回原样 —— 播报只给 17 =====
           2.9.54 把播报/否决权也开到了 16, 结果 16 上本来完美的画面被打乱。
           用户明确要求"16 一点都别动", 所以 16 走 2.9.48 原路: 不播报、不否决。 */
        if (diIsIOS17Up()) {
            CGSize hs = host.bounds.size;
            BOOL miniNow = (hs.height >= 24 && hs.height <= 62
                            && hs.width >= 100 && hs.width <= 208
                            && hs.width > hs.height * 1.55);
            BOOL expNow = (hs.height >= 120 && hs.height <= 300
                           && hs.width >= 280 && hs.width <= 440);
            diPublishIslandState(hs, miniNow, expNow);
            /* ===== 2.9.60: 撤掉 2.9.47 的"17 上整棵让位" =====
               用户定案: 2.8.40 只有 SpringBoard 侧的小岛遮罩, 怎么切换都正常;
               后面为了加"展开遮罩"(MRU 自绘)一步步把 SB 侧撤掉(2.8.84 展开退出、
               2.9.47 在 17 上整个退出), 17 的小岛遮罩被迫改由 MRU 画 —— 而 MRU 里
               躺着两颗头像(23 收缩 + 66 展开残留), 分不清收缩/展开, 这才有了
               "没遮罩/变大/错位"轮番出现。现在小岛遮罩恢复走 2.8.40 这条 SB 路
               (下面的 17 兜底放行是 2.9.40 就加好的); 展开态由两道本地闸门
               (>=180x46 / >70 高)加"MRU 确认过的展开信号"交给 MRU。 */
        }

        /* ===== 2.9.41: 展开态一律听 MRU 的 =====
           2.9.40 用"宿主说小岛"去覆盖 MRU 的展开信号 —— 但 17 展开后宿主 bounds
           仍停在 ~198x55(展开内容在内部 407x489 的 scene 里), 于是展开时被误判成小岛,
           SpringBoard 又画了一块玻璃 → 用户截图一里专辑下面那块模糊斑。
           收缩态的误报已经由 MRU 侧修掉(island.plist 判形态 + 让位时写 expanded=NO),
           这里直接恢复 2.8.86 原判据。 */
        /* ===== 2.9.61: 17 上不再读这个标志 —— 彻底分离两通道 =====
           392 日志实锤死法: 展开确认后 MRU 写 expanded=1 → 这边收掉小岛玻璃;
           用户缩回岛后, 那颗 66 大头像不再被 layout, MRU 的 apply 不跑 →
           expanded=1 没人清、心跳还在续期 → 这边被压住 10~20 秒不画玻璃
           (表现就是"展开生效时缩回来就变大; 展开没生效时缩回来正常")。
           17 上本地下闸门已齐: 宿主 ≥180x46(198x55 展开宿主)/高>70/宽>240
           全是本地判定, 不需要跨进程信号。 expanded 标志从此只给 16 用。 */
        if (!diIsIOS17Up() && diMruSaysExpanded()) {
            if (_glassOn || _targets.count || !self.hidden) {
                [self diTeardown];
                static CFAbsoluteTime sExpT;
                if (CFAbsoluteTimeGetCurrent() - sExpT > 2.0) {
                    sExpT = CFAbsoluteTimeGetCurrent();
                    DLog(@"遮罩退出: MRU 报展开态, 收掉小岛玻璃+系统蒙版(构建 %@)", DI_BUILD_VER);
                }
            }
            return;
        }

        /* 2.8.39: 遮罩锁死状态(308 反馈: "切歌变回方形然后才遮罩; 展开岛/切换歌曲
           不要影响, 一直显示遮罩")。播放中 → 记 lastPlayT; 玻璃在 + 30s 内播放过
           → lockMask=YES: 门户重建/指纹变化/判定瞬断/展开过渡一律不拆玻璃,
           只重扫校准位置。真停了 30s 以上或关开关才收(见下面各分支)。 */
        CFAbsoluteTime nowX = CFAbsoluteTimeGetCurrent();
        BOOL playingX = mrQueryOK ? musicPlaying : AVAudioSession.sharedInstance.isOtherAudioPlaying;
        if (playingX) self.lastPlayT = nowX;
        BOOL lockMask = self.glassOn && (nowX - self.lastPlayT < 30.0);
        /* ===== 2.9.42: 17 上取消"锁死玻璃" =====
           401 反馈: 展开时那块多出来的蒙版"偶尔还会出现", 要求彻底删掉。
           锁死(2.8.39)的本意是切歌/展开过渡时别闪一下方形, 但它让玻璃在宿主
           已经变成展开卡片后还要多停 0.3~1 秒 —— 那 0.3 秒就是用户看到的那块。
           17 上一律即时让位: 一旦判定不是小岛/正在形变, 立刻还原 + 收玻璃。
           16 保持原样(用户确认 16 正常, 不动)。 */
        if (diIsIOS17Up()) lockMask = NO;

        CALayer *pl = host.layer.presentationLayer;
        CGSize bs = pl ? pl.bounds.size : host.bounds.size;
        /* ===== 2.9.74.1: 宿主回到小岛原尺寸 = 已经收回来了 =====
           交接宽限(mruHoldT)本来只为"展开起手那一两拍 MRU 自己也会写 NO"而设。
           408 日志: 收回后这个探针宿主先回到 189x37, 这边却还要等 MRU 连说 0.3 秒
           NO 才肯挂玻璃 —— 那 0.3 秒岛上只有 MRU 那颗 23, 交回 SB 时尺寸/位置
           差一两像素, 就是"卡一下、专辑偏一下"。宿主既然已经回到小岛原尺寸,
           宽限立即作废, 当帧就能挂回去。 */
        if (diIsIOS17Up() && self.mruHoldT > 0 && bs.height < 46.0 && bs.width < 210.0) {
            self.mruHoldT = 0;
            self.mruClearT = 0;
        }
        /* ===== 2.9.73: "MRU 已经展开"这一条比宿主尺寸快得多 =====
           403 日志 + 视频逐帧实锤: 展开那一下我们探的这个宿主实例一直是 189x37
           (屏幕上的岛其实已经 407x197 了, 那是另一个容器实例), 它要等 0.5~1 秒后
           自己变成 407x197 才整棵退场。这中间小岛那颗 24.9pt 的玻璃一直画在
           左上角 —— 逐帧量过: 圆心 (17.5,19.5)、边长 18pt, 正好是小岛槽位
           (8,7)/22pt 的位置, 而展开态封面在 (17,26)/66pt。所以"展开时专辑小了
           一下然后变大"里那颗小圆就是它。
           MRU 一旦确认头像变成 66 就会把 expanded 写进 state.plist —— 这是"岛
           真的展开了"最快的信号, 直接照它让位, 不再等宿主尺寸。
           暂停时播放位为 NO, 不走这条(pauseMorph 要继续保住小岛玻璃)。 */
        if (diIsIOS17Up() && playingX && diMruSaysExpanded()) {
            /* 2.9.74: 不再要求 _glassOn —— 让位之后下一个 layout 会把玻璃重新挂上,
               402/404 日志里"立即让位"后面紧跟四十多条"遮罩挂上(玻璃)"就是这么来的。
               这里每次都记 mruHoldT, 交接窗口内挂载守卫一律不放行。 */
            self.mruHoldT = CFAbsoluteTimeGetCurrent();
            self.mruClearT = 0;
            if (_glassOn || _targets.count || !self.hidden) {
                static CFAbsoluteTime sMrueT;
                if (CFAbsoluteTimeGetCurrent() - sMrueT > 1.0) {
                    sMrueT = CFAbsoluteTimeGetCurrent();
                    DLog(@"遮罩[17]: MRU 已确认展开(宿主 %.0fx%.0f 还未跟上) → 立即让位", bs.width, bs.height);
                }
                [self diRestorePainted];
                self.glassOn = NO;
                if (gDISBGlassOn) { gDISBGlassOn = 0; diWriteIslandPlist(); }
                self.loggedShow = NO;
                self.bigT = CFAbsoluteTimeGetCurrent();
                self.stableFrm = 0;
            }
            return;
        }
        /* MRU 说"不是展开"要连续 0.12 秒才算数 —— 展开起手那一两拍它自己也会写 NO,
           单拍采信会把玻璃又挂回去(就是那颗转圈的小专辑)。
           2.9.74.1: 0.3 → 0.12 秒 —— 收回时这 0.3 秒就是小岛玻璃的空白窗口。 */
        if (self.mruHoldT > 0) {
            if (!diMruSaysExpanded()) {
                CFAbsoluteTime nw = CFAbsoluteTimeGetCurrent();
                if (self.mruClearT <= 0) self.mruClearT = nw;
                if (nw - self.mruClearT >= 0.12) { self.mruHoldT = 0; self.mruClearT = 0; }
            } else {
                self.mruClearT = 0;
            }
        }
        /* ===== 2.9.46: 删掉 2.9.42 的"形变中全程让位" =====
           那条判据是"模型层 vs 呈现层差 1pt 就算在形变", 但 17 的小岛**本身**一直在
           做宽度动画: 日志里 127x37 ↔ 179/189x37 每几秒一轮(波形/配件进出), 于是
           玻璃被反复拆掉又挂回 —— 用户看到的就是"要么显示回原来的, 要么就重叠"。
           收起时那块大黑块另用"明显缩小"判据处理(见下面 shrink17, 已限定只从大形态
           回缩才触发), 这里整段删除。 */
        /* ===== 2.9.42: 17 展开态宿主 = 198x55, 小岛 = 166x37 =====
           401 反馈: 展开时那块多出来的蒙版"偶尔还会出现"。17 上展开后宿主 bounds
           停在小岛样的 198x55(展开内容在内部 scene 里), 2.9.41 只靠 MRU 的
           state.plist 判形态, 而 MRU 那边写盘有延迟/被 66pt 判据干扰 —— 于是展开
           的前几百毫秒这边照样画了一块玻璃。
           这里补一条**本地**判据: 17 上宿主高 >=46 且宽 >=180 就是展开宿主
           (实测小岛恒为 166x37~189x37, 展开恒为 198x55), 立即整棵退场。 */
        if (diIsIOS17Up() && bs.height >= 46.0 && bs.width >= 180.0) {
            if (_glassOn || _targets.count || !self.hidden) {
                [self diTeardown];
                static CFAbsoluteTime sExp2T;
                if (CFAbsoluteTimeGetCurrent() - sExp2T > 3.0) {
                    sExp2T = CFAbsoluteTimeGetCurrent();
                    DLog(@"遮罩[17]: 宿主 %.0fx%.0f 判为展开(>=180x46) → 整棵退场", bs.width, bs.height);
                }
            }
            return;
        }
        /* 展开大专辑在跨进程内容中；当前探针只有小门户坐标。
           即使小岛的玻璃被播放锁定，也不能在展开宿主上重显 25pt 的副本。 */
        if (bs.width >= 280.0 && bs.height >= 120.0) {
            if (self.glassOn || !self.hidden) [self diTeardown];
            /* 2.8.86: 不再 pause display link —— pause 之后没有任何地方 resume,
               缩回小岛时这个实例就永远醒不过来(遮罩再也不出现)。 */
            return;
        }

        /* ===== 2.8.20: 宿主内容指纹 —— 来电/充电/通知岛出现瞬间立即收玻璃 =====
           290 反馈: "打电话岛第一时间还是显示那个蒙版, 后面才隐藏"。
           系统换岛时会整体替换宿主的子视图, 而尺寸可能还停在小岛值几帧,
           玻璃贴在原地就闪了出来。指纹=子视图数+首/末视图指针(排除自己),
           只做两次指针比较, 一变立刻还原系统专辑 + 收玻璃 + 重扫。 */
        {
            NSUInteger sc = host.subviews.count;
            UIView *f1 = nil, *f2 = nil;
            for (UIView *v in host.subviews) {
                if (v == self) { sc--; continue; }
                if (!f1) f1 = v;
                f2 = v;
            }
            if (self.fpCount > 0 && (sc != self.fpCount || f1 != self.fpFirst || f2 != self.fpLast)) {
                self.fpCount = sc; self.fpFirst = f1; self.fpLast = f2;
                /* 2.8.39: 锁死时门户重建(切歌/App 重建内容层)不再拆玻璃 ——
                   只重扫校准封面位置, 用户看不到"先方后遮罩"。 */
                if (lockMask) {
                    self.stableFrm = 0;
                    self.scanT = 0;          /* 立即重扫(重新定位封面) */
                    return;
                }
                if (self.glassOn || !self.hidden) {
                    [self diRestorePainted];
                    if (self.glassOn) { gDISBGlassOn = 0; diWriteIslandPlist(); }   /* 2.9.68: 收玻璃也算放手, MRU 该接手 */
                    self.glassOn = NO;
                    if (!self.hidden) self.hidden = YES;
                    self.stableFrm = 0;
                    self.scanT = 0;          /* 立即重扫(重新判定是不是音乐岛) */
                    return;
                }
            } else {
                self.fpCount = sc; self.fpFirst = f1; self.fpLast = f2;
            }
        }

        /* ===== 2.8.18: 过渡帧不再"收玻璃 + 还原系统专辑" =====
           288 反馈: "每次退出岛上的专辑就会先显示方的然后才显示遮罩"。
           根因就是这里 —— 岛尺寸一变(185x52↔197x55↔129x38 来回两三个点),
           旧代码立刻 `diRestorePainted`(系统方形专辑露出来) 并藏起玻璃,
           等尺寸稳定 3 帧后再重画, 于是每一跳都是"方形 → 遮罩"闪一次。
           现在: 过渡帧**保持玻璃、保持系统专辑被藏**, 位置沿用缓存(专辑尺寸
           本来就固定 36x36, 只有原点差 1~3pt), 稳定 1 帧后重扫精确校准。
           视觉上玻璃从头到尾都在, 不会再有中间那一下方形。
           2.8.20 补丁: 但**尺寸在变大**的帧除外 —— 那是展开起手
           (290 日志实锤 201x57 / 207x58 被当成小岛挂了玻璃, 就是用户看到的
           "展开岛偶尔还会显示那个蒙版"), 变大即立即收玻璃, 不等稳定。 */
        BOOL growing = (bs.width - self.lastBW > 2.0) || (bs.height - self.lastBH > 1.5);
        BOOL sizeChanged = (fabs(bs.width - self.lastBW) > 1.2 || fabs(bs.height - self.lastBH) > 1.2);
        /* 2.9.67: 连续变大帧数 —— "刚注销完第一次长按会变小"的判据。
           398 反馈: 重启后第一次长按展开, 小岛会先出现一颗 25pt 的小玻璃再变大。
           根因是 2.9.64 那道"播报说展开就别新挂小玻璃"的闸门依赖 island.plist,
           刚注销时文件还没被写过 → diIslandFreshExpand 返回 NO → 闸门失效,
           展开起手照样挂了一颗小圆。改成同时看物理信号: 连续 2 帧在变大 = 正在展开。 */
        if (growing) self.growStreak++; else self.growStreak = 0;
        /* ===== 2.9.46: 17 上只有"进出展开"才算形变 =====
           小岛自己在 127x37 与 189x37 之间来回(波形/配件进出), 旧判据把这当成
           "变大/明显缩小", 每几秒就拆一次玻璃 → 原图闪现/两份重叠。
           这里用高度 60pt 当分界(小岛 ≤41, 展开 ≥198), 小岛内部变化一律按"原地重画"。 */
        BOOL bigPrev = (self.lastBH >= 60.0);
        BOOL bigNow = (bs.height >= 60.0);
        BOOL bigChange = bigNow || bigPrev;
        /* 2.9.67: 17 上"宽度已经越过小岛上限(208)"也算形变 —— 398 反馈"刚注销完
           第一次长按会变小": 展开起手时小岛里那颗 25pt 小玻璃一直挂到 240 宽才让位,
           于是岛已经在长大, 专辑还是小小一颗。宽度 >212 就按"展开起手"处理, 直接
           让位给原生内容, 等 MRU 的 66 接管。小岛内部(≤208)的波形进出不受影响。 */
        if (diIsIOS17Up() && bs.width > 212.0) {
            /* 暂停/瞬断时不算展开起手 —— 那条路要让 pauseMorph 保住玻璃(见下)。 */
            BOOL playingNow = mrQueryOK ? musicPlaying
                                        : AVAudioSession.sharedInstance.isOtherAudioPlaying;
            /* 2.9.72: 展开变形段(208 < 宽 < 400, 高 < 192)不再一过 212 就让位。
               让位之后 MRU 的 66 要等宿主 407 才铺, 中间半秒多岛上只剩它那颗
               23pt 小头像 —— 402 视频里"先显示小的再变大"。这段由下面的
               morphExpand 接着画, 玻璃边长跟着宿主一起长。 */
            BOOL morphZone = self.glassOn && bs.width < 400.0 && bs.height < 192.0;
            if (playingNow && !morphZone) bigChange = YES;
        }
        /* 17 上"从大形态明显缩小"= 收起起手, 立即让位(小岛内部收缩不算) */
        BOOL shrink17 = diIsIOS17Up() && bigPrev
            && (self.lastBW - bs.width > 8.0 || self.lastBH - bs.height > 8.0);
        /* 2.9.72: 收起变形段(宽 208..400、高 <192)不整块让位 —— 旧代码一检测到
           "从大形态明显缩小"就 diTeardown, 让小岛专辑在半大不小的岛里闪一下原生
           方形再回位(用户: "收回小岛的专辑显示偏移然后才正常")。这段改由下面的
           morphExpand 接着画, 玻璃跟着岛体一起缩回小岛槽位。 */
        if (shrink17 && self.glassOn && bs.width >= 208.0 && bs.width < 400.0
            && bs.height < 192.0) {
            shrink17 = NO;
        }
        self.lastBW = bs.width; self.lastBH = bs.height;
        if (sizeChanged) self.stableFrm = 0;
        else if (self.stableFrm < 2) self.stableFrm++;
        if (shrink17) {
            /* 401 反馈: 收起时会先看到一大块再回原位。收起起手就把玻璃和被藏的
               系统专辑层全部还原, 让系统按它自己的内容做形变。 */
            if (self.glassOn || !self.hidden || self.hiddenViews.count) {
                [self diTeardown];
                static CFAbsoluteTime sShT;
                if (CFAbsoluteTimeGetCurrent() - sShT > 2.0) {
                    sShT = CFAbsoluteTimeGetCurrent();
                    DLog(@"遮罩[17]: 岛在收起(%.0fx%.0f) → 立即让位", bs.width, bs.height);
                }
            }
            return;
        }
        if (growing && (!diIsIOS17Up() || bigChange) && (self.glassOn || !self.hidden)) {
            /* 2.8.39: 锁死时展开起手也不拆 —— 玻璃保持在原位(展开动画结束后
               由展开态挂载路径重定位到展开方块层), 用户看到遮罩从头到尾不断。 */
            if (lockMask) {
                self.stableFrm = 0;
                self.bigT = CFAbsoluteTimeGetCurrent();
                return;
            }
            /* 展开起手: 立即收玻璃 + 还原系统专辑, 并记住"不再参与"直到缩回 */
            [self diRestorePainted];
            if (self.glassOn) { gDISBGlassOn = 0; diWriteIslandPlist(); }   /* 2.9.68: 展开起手放手 → MRU 必须立刻接手 */
            self.glassOn = NO;
            self.loggedShow = NO;
            if (!self.hidden) self.hidden = YES;
            self.bigT = CFAbsoluteTimeGetCurrent();
            self.stableFrm = 0;
            return;
        }

        /* ① 2.8.21: 形态闸门重写(291: "展开岛有时候还会触发显示那个白色蒙版")。
           旧代码两处病根:
             · 2.8.20 的"展开结构闸门"(CALayerHost 高≥150 即大内容)对音乐岛自己也
               恒成立 —— 音乐岛里挂着 407x489 的跨进程 scene 层, isMini 恒为 0,
               主闸门从未通过过, 全靠"找到封面就放行"的兜底在干活;
             · 兜底窗口(20~62 高 × 20~240 宽)太松, 展开/收起动画中间帧
               (201x57 / 204x57 / 206x52 / 220x38 / 233x38)全落在窗口内,
               而"尺寸变大即收玻璃"只抓单帧涨幅, 逐帧小步长大和收起(变小)都漏。
           现在: 窗口收紧到真实小岛形态(compact 126x37 ~ mini 205x56),
           **新挂载必须尺寸稳定 2 帧**(展开/收起动画的帧永远在变, 不可能稳定),
           离开窗口立即收玻璃(保留缓存, 缩回小岛第一帧就能画回去, 不闪方)。 */
        BOOL isMini = (bs.height >= 24 && bs.height <= 62
                       && bs.width >= 100 && bs.width <= 208
                       && bs.width > bs.height * 1.55);
        /* ===== 2.9.72: 展开变形段(小岛 → 展开)由 SB 接着画, 玻璃跟着长大 =====
           402 日志 + 视频逐帧实锤(首次展开, 22:07:43~44):
             · 宿主逐帧 197x37 → 201x38 → 205x38 → **210x39(gate=0)** → 232x42 …
               → 407x198, 整个过程 ~1 秒;
             · isMini 上限 208 → 一过 208 SB 就整块放手; 而 MRU 那边的 66 玻璃要等
               宿主到 407 才铺(它读的是展开态那颗 66 头像);
             · 中间这 0.6~0.9 秒, 岛上显示的是 MRU 里那颗 23pt 的小岛头像 ——
               视频实测直径 ≈24pt, 稳定展开后 0.3 秒才跳成 60pt。
           用户说的"首次展开专辑先显示小的然后变大"就是这一段。
           现在把这段"宽高连续变大"的过渡帧算进小岛形态: SB 继续画, 玻璃边长按宿主
           宽度从 25.3 线性长到 66(与 MRU 展开态的 66 对齐), 到 400 宽再交给 MRU。
           只在"本来就在画小岛玻璃"时接(`glassOn || cacheCoverV`), 冷启动不抢。 */
        BOOL morphExpand = NO;
        if (diIsIOS17Up() && !isMini && enabled && maskOn && !gRecordingActive
            && bs.width > 208.0 && bs.width < 400.0
            && bs.height >= 34.0 && bs.height < 192.0
            && bs.width > bs.height * 1.25
            && (self.glassOn || self.cacheCoverV != nil)) {
            morphExpand = YES;
            isMini = YES;          /* 走同一条小岛绘制路径(封面候选/藏层/绘玻璃) */
        }
        /* ===== 2.9.66: 暂停形变时保住小岛玻璃(修"暂停专辑变大"回归) =====
           397 日志实锤: 暂停瞬间小岛会加宽到 209x40 → 220x45(播放键换成暂停键那一帧),
           越过 isMini 的 208 上限 → gate=0 → shapeOnly 里 lockMask 在 17 上是 NO
           → diRestorePainted + glassOn=NO, SB 玻璃拆掉; 而 MRU 那颗 66 玻璃还在
           (island.plist 停在"展开"没人改), 于是 37pt 的小岛里嵌了一颗 66pt 的专辑
           —— 用户视频里"暂停专辑变大"就是这个。
           这里只在"17 + 已有玻璃 + 当前没在播放(暂停/切歌瞬断)"时放宽宽度上限到 236,
           让 SB 玻璃跟着形变活下来; 播放中的展开起手照旧按 208 收紧(展开仍归 MRU)。 */
        BOOL playingAtGate = mrQueryOK ? musicPlaying
                                       : AVAudioSession.sharedInstance.isOtherAudioPlaying;
        BOOL pauseMorph = diIsIOS17Up() && self.glassOn && !playingAtGate
                          && bs.height >= 24 && bs.height <= 70
                          && bs.width >= 100 && bs.width <= 236
                          && bs.width > bs.height * 1.55;
        /* 2.8.39: 展开态重新参与(308: "展开岛什么的不要影响, 一直显示遮罩")。
           窗口 = 媒体展开宿主实测 407x201 / 330x72 系; 收紧高度下限 120 挡掉
           来电展开(330x72 高 72)和一切过渡中间帧(259x98 / 313x131 都 < 120 或宽超),
           上限 300x440 挡掉 DriftIsland 全屏信息页(430x932)和充电岛(430x360 高 360)。
           充电岛虽然尺寸命中, 但下面音乐岛结构判定(diIsNowPlayingHostCached)会挡住。 */
        BOOL isExpand = (bs.height >= 120 && bs.height <= 300
                         && bs.width >= 280 && bs.width <= 440);
        {
            static CGFloat sLastW, sLastH; static CFAbsoluteTime sSzT;
            if ((fabs(bs.width - sLastW) > 6 || fabs(bs.height - sLastH) > 6)
                && CFAbsoluteTimeGetCurrent() - sSzT > 1.0) {
                sSzT = CFAbsoluteTimeGetCurrent(); sLastW = bs.width; sLastH = bs.height;
                DLog(@"遮罩宿主尺寸: %.0fx%.0f → %@ (小岛=%d 展开=%d 开关=%d)",
                     bs.width, bs.height,
                     (isMini || isExpand) ? @"参与" : @"跳过", isMini, isExpand, maskOn);
            }
        }
        BOOL gate = enabled && maskOn && !gRecordingActive && (isMini || isExpand || pauseMorph);
        if (diIsIOS17Up()) {
            static CFAbsoluteTime sGT; static int sLastGate = -1; static CGFloat sGW, sGH;
            CFAbsoluteTime gn = CFAbsoluteTimeGetCurrent();
            if ((int)gate != sLastGate || fabs(bs.width - sGW) > 3 || fabs(bs.height - sGH) > 3 || gn - sGT > 3.0) {
                sGT = gn; sLastGate = (int)gate; sGW = bs.width; sGH = bs.height;
                DLog(@"遮罩[17]: 宿主=%.0fx%.0f 小岛=%d 展开=%d 开=%d 掩码=%d 录屏=%d gate=%d",
                     bs.width, bs.height, isMini, isExpand, enabled, maskOn, gRecordingActive, gate);
            }
        }
        /* ===== 2.9.74: 已交接给 MRU → 这个实例闭嘴 =====
           展开/收起动画期间 SpringBoard 的小岛容器会被系统淡出并放大, 我们的玻璃
           是它的兄弟视图, 不会跟着淡 —— 留在原地就是"展开大岛里那颗环绕转圈的小专辑"。
           交接窗口内直接返回: 不新挂、不重画、不校准。 */
        if (diIsIOS17Up() && self.mruHoldT > 0) return;
        /* ===== 2.9.65: 过渡帧锁住玻璃边长(修"从小岛展开时专辑抖一下") =====
           396 日志实锤: 展开起手 + 波形进出时宿主会在 127x37 / 137x42 / 191x41 /
           193x37 之间来回跳, 每一跳封面候选都变(边长 25.3 ↔ 30.4, 圆心上下 3pt),
           玻璃跟着跳 = 用户看到的"小岛专辑抖一下"。
           这里在"尺寸还在变"的帧把当前边长锁住(圆心仍跟随, 位置是平滑的),
           稳定 2 帧后解锁, 让下一次校准照常生效。 */
        if (diIsIOS17Up() && isMini && !morphExpand) {
            if (self.glassOn && sizeChanged && self.lastGlassSide > 1.0) {
                if (self.freezeSide <= 0) {
                    self.freezeSide = self.lastGlassSide;
                    static CFAbsoluteTime sFzT;
                    if (CFAbsoluteTimeGetCurrent() - sFzT > 3.0) {
                        sFzT = CFAbsoluteTimeGetCurrent();
                        DLog(@"遮罩[17]: 过渡帧锁边长 %.1fpt (宿主 %.0fx%.0f)", self.freezeSide, bs.width, bs.height);
                    }
                }
            } else if (self.freezeSide > 0 && self.stableFrm >= 2) {
                self.freezeSide = 0;
            }
        } else if (self.freezeSide > 0) {
            self.freezeSide = 0;
        }
        /* ===== 2.8.84: 展开态彻底交给 MediaRemoteUI，SpringBoard 侧全部退出 =====
           331 反馈: 头像下方多出一个心形模糊光斑（用户圈出来的"多出来的蒙版"）。
           根因: 展开后宿主尺寸判定仍停在"小岛"（全部日志里从来没有 展开=1），
           于是这里继续按小岛路径干活；一旦 MediaRemote 取图瞬间为空，就会走下面
           的"系统层 mask 兜底"：diMaskTargetsFor 把封面**父容器**（展开态是更大的
           一块，里面是模糊背景）裁成心形 —— 那块背景就按遮罩形状露出来。
           展开岛的头像遮罩已由 MRU 内的自绘玻璃负责，这里必须彻底退出：
           宿主一旦超过小岛尺寸（高>70 或宽>240），摘 mask + 拆玻璃 + 隐藏探针，
           缩回小岛后再由正常流程重画。 */
        if ((bs.height > 70.0 || bs.width > 240.0) && !morphExpand) {
            if (!self.hidden || _glassOn || _targets.count) {
                static CFAbsoluteTime sBigT;
                if (CFAbsoluteTimeGetCurrent() - sBigT > 3.0) {
                    sBigT = CFAbsoluteTimeGetCurrent();
                    DLog(@"遮罩退出: 宿主 %.0fx%.0f 超出小岛, 展开态由 MRU 负责(不挂系统蒙版)",
                         bs.width, bs.height);
                }
            }
            [self diTeardown];
            return;
        }
        /* 尺寸还在变(展开/收起动画途中) → 不新挂玻璃; 已挂着的由上面 growing /
           下面的离开窗口逻辑收拾, 过渡期间保留(2.8.18: 不再"先方后遮罩")。
           等待期间把探针拨回 30fps —— 稳定态会被降到 8fps, 不拨回来
           "稳定 2 帧"要等 250ms, 挂载慢半拍。 */
        if (gate && !self.glassOn && self.stableFrm < 2) {
            if (_link.preferredFramesPerSecond != 30) _link.preferredFramesPerSecond = 30;
            return;
        }
        /* 2.9.64: 展开过渡期不再新挂小号玻璃 —— 395: 长按展开偶发"专辑很小然后正常":
           过渡中宿主还够着 isMini 窗口, 按 26x22 门户缓存画出一颗 25pt 小圆。
           展开态由 MRU 接管, 播报新鲜且说展开时 SB 别再新挂(已挂的玻璃照旧跟随)。 */
        if (diIsIOS17Up() && isMini && !self.glassOn
            && (diIslandFreshExpand() || self.growStreak >= 2)) return;
        /* 2.8.15: 音乐岛关卡 —— 只有"正在放歌"的岛才继续(通知岛/头像一律不遮)。 */
        if (gate && !diIsNowPlayingHostCached(host)) {
            /* ===== 2.9.40: 17 的结构兜底 =====
               379 日志实锤: 17 上小岛宿主是 SBSystemApertureContainerView 166x37,
               子视图全是 MRUActivity* —— 旧判据要找的 _SAUIProvidedViewContainerView
               一个都没有, 于是"音乐岛=否"恒成立、gate 永远关着,
               2.8.75 那套玻璃在 17 上从来没画过(这才是"改回去也不行"）。
               这里用一个几何兜底: 在播 + 宿主左侧能找到 14~50pt 的专辑封面视图 → 放行。 */
            BOOL ok17 = NO;
            if (diIsIOS17Up()) {
                BOOL playing17 = mrQueryOK ? musicPlaying
                                           : AVAudioSession.sharedInstance.isOtherAudioPlaying;
                if (playing17) {
                    CGRect cr17 = CGRectZero;
                    UIView *cv17 = diFindAlbumCoverView(host, &cr17);
                    CGFloat mn = MIN(cr17.size.width, cr17.size.height);
                    CGFloat mx = MAX(cr17.size.width, cr17.size.height);
                    if (cv17 && mn >= 14.0 && mx <= 50.0) {
                        ok17 = YES;
                        static CFAbsoluteTime sOkT;
                        if (CFAbsoluteTimeGetCurrent() - sOkT > 5.0) {
                            sOkT = CFAbsoluteTimeGetCurrent();
                            DLog(@"[17] 音乐岛兜底放行: 封面=%@ %.0fx%.0f 宿主=%.0fx%.0f",
                                 NSStringFromClass(cv17.class), cr17.size.width, cr17.size.height,
                                 bs.width, bs.height);
                        }
                    }
                } else {
                    /* 2.9.64: 暂停/切歌瞬断保持遮罩 —— 395 实锤: 16:30:11 与 16:30:42
                       暂停时 playing17=NO → 老逻辑 teardown: SB 玻璃拆掉 + 系统门户层
                       还原, 而 MRU 那颗 23 玻璃还挂着 → 两层专辑叠出"暂停变大偏移";
                       切歌瞬间播放态短暂为 NO → "切换先变回原来的"。
                       2.9.66: 放宽到"封面层还在就算音乐岛" —— 397 里暂停时玻璃已经被
                       前一步的形变拆掉过, 单靠 glassOn 救不回来, 小岛就裸着系统专辑。
                       已画着玻璃、或宿主里仍有 12~50pt 的专辑封面层 → 认定是音乐岛
                       (暂停不等于通知岛); 真被通知替换时封面层消失, glassMiss 自然收。 */
                    BOOL keepPause = self.glassOn;
                    if (!keepPause) {
                        CGRect crP = CGRectZero;
                        UIView *cvP = diFindAlbumCoverView(host, &crP);
                        CGFloat mnP = MIN(crP.size.width, crP.size.height);
                        CGFloat mxP = MAX(crP.size.width, crP.size.height);
                        keepPause = (cvP && mnP >= 12.0 && mxP <= 50.0);
                    }
                    if (keepPause) {
                        ok17 = YES;
                        static CFAbsoluteTime sPzT;
                        if (CFAbsoluteTimeGetCurrent() - sPzT > 5.0) {
                            sPzT = CFAbsoluteTimeGetCurrent();
                            DLog(@"[17] 暂停/瞬断: 封面层仍在, 保持遮罩 宿主=%.0fx%.0f 玻璃=%d",
                                 bs.width, bs.height, (int)self.glassOn);
                        }
                    }
                }
            }
            gate = ok17 ? gate : NO;
            if (!ok17) {
            static CFAbsoluteTime sNotT;
            if (CFAbsoluteTimeGetCurrent() - sNotT > 5.0) {
                sNotT = CFAbsoluteTimeGetCurrent();
                DLog(@"遮罩跳过: 宿主 %.0fx%.0f 不是正在播放的音乐岛(通知岛/暂停), 不遮罩",
                     bs.width, bs.height);
            }
            /* 2.8.39: 判定瞬断**永不拆玻璃**(锁死) —— 2.8.21 的"刚画过 1.0s 内保留"
               在切歌时不够: 门户重建经常超过 1s, 用户看到"先显示方的然后才显示遮罩"。
               播放中或 30s 内播放过 → 直接 return 保留玻璃, 等判定恢复自然续上。
               真停了 30s 以上 → 落到下面 diTeardown 正常收。 */
            if (lockMask) return;
            BOOL playing = mrQueryOK ? musicPlaying : AVAudioSession.sharedInstance.isOtherAudioPlaying;
            if (playing && self.glassOn && CFAbsoluteTimeGetCurrent() - self.paintT < 1.0) return;
            }
        }
        if (!gate) {
            /* 2.8.18: 分两种情况下岗 ——
               ①形态不对(展开岛 / 充电岛 / 大岛): 只把玻璃收起来、系统专辑还原,
                 但**保留封面/方块缓存**, 这样缩回小岛的第一帧就能直接按缓存画,
                 中间不会再有"系统方形专辑"露出来;
               ②根本不是音乐岛(暂停 / 通知岛): 才整体 teardown, 探针该歇就歇。
               2.8.39: 锁死(播放中/30s 内播放过 + 玻璃在)时①也不收 ——
               "切换歌曲、展开岛都不要影响, 一直显示遮罩"(308)。 */
            BOOL shapeOnly = (enabled && maskOn && !gRecordingActive
                              && !isMini && !isExpand
                              && (self.glassOn || self.cacheCoverV != nil));
            if (shapeOnly) {
                /* 锁死: 保持玻璃等待(展开态由 isExpand 分支接管, 充电/来电大岛
                   不锁死 —— 它们不是播放中的音乐岛, lockMask 不会为 YES)。 */
                if (lockMask) return;
                if (self.glassOn || !self.hidden) {
                    [self diRestorePainted];
                    if (self.glassOn) { gDISBGlassOn = 0; diWriteIslandPlist(); }   /* 2.9.68: 收玻璃也算放手, MRU 该接手 */
                    self.glassOn = NO;
                    self.loggedShow = NO;
                    self.hidden = YES;
                }
                self.stableFrm = 0;
                return;
            }
            [self diTeardown];
            if (++_miss > 20) _link.paused = YES;
            return;
        }
        _miss = 0;

        /* 2.7.43: 素材路径/列表每 0.4 秒重算一次 —— 之前每帧都递归扫目录 + 同步偏好,
           60fps 下等于每秒 60 次文件系统遍历, 又卡又可能读到中间态。
           gMaskGen 变了(设置页换了素材)就立即重算, 不用等那 0.4 秒。 */
        static NSString *sPathCache; static CFAbsoluteTime sPathT; static NSInteger sGenSeen = -1;
        NSString *path;
        if (CFAbsoluteTimeGetCurrent() - sPathT > 0.4 || !sPathCache || gMaskGen != sGenSeen) {
            sPathT = CFAbsoluteTimeGetCurrent();
            sGenSeen = gMaskGen;
            sPathCache = diMaskCurrentPathV2();
        }
        path = sPathCache;
        if (!path) {
            [self diTeardown];
            if (![self.loadedPath isEqualToString:@"-"]) { self.loadedPath = @"-"; DLog(@"遮罩素材为空: %@", kMaskDir); }
            return;
        }
        /* 2.7.45: 素材指纹 —— 全部挂在实例上(见 fpSel/fpMtime/fpGen)。
           换素材的三个触发源:
             · 路径变了(选了另一个文件)
             · 文件 mtime/大小变了(同名覆盖)
             · gMaskGen 变了(设置页点了选择, 强制重建)
           三条任一命中才重建蒙版; 否则保持现状, 不再每秒重建十几次。 */
        NSString *selNow = pString(@"diAlbumMaskAsset");
        BOOL genChanged = (gMaskGen != self.fpGen); /* 初始 0 是有效代数，首次由 !maskImg 触发 */
        /* 2.7.45: stat 也是共享资源, 但两个探针要的完全是同一份数据, 所以保留 static 缓存;
           只是把它挪到"每个实例都会读"的公共函数里, 见 diMaskStatOf */
        double mtimeVal = 0; unsigned long long sizeVal = 0; BOOL statOK = diMaskStatOf(path, &mtimeVal, &sizeVal);
        BOOL selChanged = !((selNow == self.fpSel) || [selNow isEqualToString:self.fpSel]);
        BOOL mtChanged = statOK && (llround(mtimeVal * 100.0) != llround(self.fpMtime * 100.0));
        BOOL pathChanged = ![self.loadedPath isEqualToString:path];
        BOOL needRebuild = pathChanged || !self.maskImg || selChanged || mtChanged || genChanged;
        {
            static CFAbsoluteTime sDbgT;
            if (CFAbsoluteTimeGetCurrent() - sDbgT > 3.0) {
                sDbgT = CFAbsoluteTimeGetCurrent();
                DLog(@"遮罩选择诊断: 偏好=%@ 解析=%@ 已加载=%@ 选择变=%d 文件变=%d 换代=%d 重建=%d 图=%@ 旋转=%@",
                     selNow ?: @"(空)",
                     [path stringByReplacingOccurrencesOfString:kMaskDir withString:@""],
                     [self.loadedPath stringByReplacingOccurrencesOfString:kMaskDir withString:@""],
                     selChanged, mtChanged, genChanged, needRebuild, self.maskImg ? @"有" : @"无",
                     maskRotateOn ? @"开" : @"关");
            }
        }
        if (needRebuild) {
            self.fpSel = [selNow copy];
            self.fpMtime = mtimeVal;
            self.fpGen = gMaskGen;
            /* 换代时把已挂的蒙版全部摘掉重建 —— 只换 mask.contents 时系统会沿用旧的
               位图引用, 用户看到的就是"换了素材形状没变"。整层重建最干净。 */
            if (genChanged || selChanged) {
                for (UIView *t in _targets.allObjects) diStripMaskFromCover(t);
                [_targets removeAllObjects];
            }
            UIImage *raw = diMaskAlphaCached(path);
            self.loadedPath = path;
            /* 2.7.46: 生成失败也**不能**让遮罩整个消失 —— 退回内置圆形, 并在日志里说清楚
               是哪张图出了问题。上一版这里直接 teardown, 用户看到的就是"连遮罩都没有了"。 */
            if (!raw) {
                raw = diBuiltinMaskImage();
                gDiMaskBuiltin = YES;
                static CFAbsoluteTime sFailT;
                if (CFAbsoluteTimeGetCurrent() - sFailT > 5.0) {
                    sFailT = CFAbsoluteTimeGetCurrent();
                    DLog(@"遮罩素材读取失败: %@ (文件存在=%@) —— 已用内置圆形顶上",
                         path, [[NSFileManager defaultManager] fileExistsAtPath:path] ? @"是" : @"否");
                }
                if (!raw) { [self diTeardown]; return; }
            }
            DLog(@"遮罩素材换图: %@ (mtime=%.0f 选择=%@) 重挂蒙版", path.lastPathComponent, mtimeVal, selNow ?: @"(未选)");
            /* 2.7.44: 把"到底用的哪张、内置还是用户的"直接写进日志 ——
               用户反复问"是内置遮罩还是我路径的素材", 一条日志答清楚。 */
            {
                CGPoint c0 = CGPointZero; CGFloat r0 = diShapeRadiusOf(raw, &c0);
                DLog(@"遮罩来源: %@ 文件=%@ 内置兜底=%@ 形状半径%.1f%%",
                     gDiMaskBuiltin ? @"内置圆形(你的素材被判无效)" : @"你的素材",
                     path.lastPathComponent, gDiMaskBuiltin ? @"是" : @"否", r0 * 100.0);
            }

            /* 2.7.27 自检: 覆盖率说明这张蒙版到底裁不裁得动 */
            double cov = gDiMaskCoverage;
            gDiMaskBuiltin = NO;
            /* 挖空型素材(形状是透明的洞, 四周实心): 反相一次再验 */
            if (gDiMaskHasAlpha && cov > 0.97) {
                UIImage *inv = diInvertMaskImage(raw);
                double ic = inv ? diMaskCoverageOf(inv) : -1;
                if (ic > 0.03 && ic < 0.97) {
                    raw = inv; cov = ic;
                    DLog(@"遮罩素材反相: 原覆盖率 %.1f%% → %.1f%%(挖空型素材)", gDiMaskCoverage * 100.0, ic * 100.0);
                }
            }
            if (cov < 0.03 || cov > 0.97) {
                UIImage *bi = diBuiltinMaskImage();
                if (bi) { raw = bi; gDiMaskBuiltin = YES; }
                DLog(@"遮罩素材无效: %@ 覆盖率 %.1f%%(自带透明=%@ Otsu阈值=%d) "
                     @"—— 已改用内置圆形顶上。请换一张「形状外完全透明」的 PNG, "
                     @"或「纯白背景 + 纯黑形状」的图。",
                     path.lastPathComponent, cov * 100.0,
                     gDiMaskHasAlpha ? @"是" : @"否", gDiMaskThreshold);
            } else {
                DLog(@"遮罩素材: %@ 覆盖率 %.1f%% 自带透明=%@ Otsu阈值=%d 亮部为形状=%@",
                     path.lastPathComponent, cov * 100.0,
                     gDiMaskHasAlpha ? @"是" : @"否", gDiMaskThreshold,
                     gDiMaskBrightIsShape ? @"是" : @"否");
            }
            self.maskImg = raw;

            CGPoint mc = CGPointZero;
            CGFloat mr = diShapeRadiusOf(self.maskImg, &mc);
            DLog(@"遮罩形状: 半径 %.1f%% 圆心(%.2f,%.2f) 素材=%@%@", mr * 100.0, mc.x, mc.y,
                 path.lastPathComponent, gDiMaskBuiltin ? @" (内置圆形兜底)" : @"");
            DLog(@"遮罩蒙版预览(█=保留 ·=裁掉):\n%@", diMaskAscii(self.maskImg));
            /* 2.7.45: 预览图里必须**同时**有 █ 和 (空格/·), 否则这张蒙版根本裁不动。
               历史上"挂上了但没变化"全是这一条不成立, 直接报出来省得再猜。 */
            {
                double c2 = diMaskCoverageOf(self.maskImg);
                DLog(@"遮罩自检: 覆盖率 %.1f%% (实心%.0f%% 透明%.0f%%) → %@",
                     c2 * 100.0, gDiMaskOpaquePct * 100.0, gDiMaskClearPct * 100.0,
                     (c2 < 0.02 || c2 > 0.98) ? @"⚠ 整张实心/全透, 裁不出形状, 请检查素材" : @"正常(会真正裁掉背景)");
            }
        }

        /* ② 找到真封面那层 —— 按视图树定位, 不假设左右。
           2.8.16: 全树打分遍历(几十个视图 + 类名比较)是每帧最贵的一步之一,
           小岛稳定态下结果不会变, 所以按宿主尺寸缓存: 尺寸差 >2pt 才重算,
           另外每 1.5s 强制重算一次(系统重建门户时不会漏)。 */
        CGRect coverRect = CGRectZero;
        UIView *coverV = nil;
        BOOL freshScan = NO;
        CGRect prevCover = self.cacheCoverRect;
        {
            /* 2.8.17: 缓存策略收紧 —— 以前 1.5s 重扫一次, 重扫时如果正好赶上
               我们刚把某层藏掉, 候选就会漂到别处(287 的"两边闪")。
               现在: 只有"缓存的封面失效(离开视图树/宿主尺寸变了)"才重扫,
               平时一律复用; 每 4 秒才做一次校验性重扫, 且优先沿用旧结果。
               scanT 改成实例属性 —— 两个探针实例共用 static 会互相把对方
               判成 stale, 导致扫描频率翻倍。 */
            BOOL cacheSizeDiff = (fabs(bs.width - self.cacheBW) > 2.0 || fabs(bs.height - self.cacheBH) > 2.0);
            BOOL stale = (CFAbsoluteTimeGetCurrent() - self.scanT > 4.0);
            BOOL alive = (self.cacheCoverV.superview != nil && self.cacheCoverV.window != nil);
            /* 2.8.18: 尺寸还在变(过渡帧)时不重扫 —— 过渡期直接沿用缓存画,
               稳定至少 1 帧后才扫一次校准。否则展开/收缩过程中每帧跑一遍
               全树(几十个视图 + 类名比较)就是之前"一卡一卡"的元凶。 */
            BOOL settled = (self.stableFrm >= 1);
            if (!self.cacheCoverV || !alive || stale || (cacheSizeDiff && settled)) {
                self.scanT = CFAbsoluteTimeGetCurrent();
                UIView *fresh = diFindAlbumCoverView(host, &coverRect);
                if (fresh) {
                    self.cacheCoverV = (UIImageView *)fresh;
                    self.cacheCoverRect = coverRect;
                } else if (!alive) {
                    self.cacheCoverV = nil;      /* 旧的真没了才清 */
                }
                self.cacheBW = bs.width;
                self.cacheBH = bs.height;
                self.cacheSqView = nil;          /* 尺寸变了, 方块层缓存一起作废 */
                self.cacheSqRect = CGRectZero;
                freshScan = YES;
            }
            if (!coverV) coverV = self.cacheCoverV;
            if (CGRectIsEmpty(coverRect)) coverRect = self.cacheCoverRect;
        }
        /* 2.9.70: 小岛态几何守卫 —— 修"小岛专辑从别的地方先显示一下再回正常"。
           收缩(展开→小岛)的第一帧, cacheCoverRect 里存的还是展开态那一大块
           (或者展开途中 MRU 的 66 框), 按它取中心画 24pt 小圆, 圆心会落在偏右
           二三十点的地方, 稳定 1~2 帧后才重扫校正 —— 用户看到的就是"小岛专辑
           从其他地方冒出来再跳回原位"。这里只在小岛态做廉价校验:
           短边 10~56、长边 ≤56、圆心在宿主内 → 接受并记为"小岛槽位";
           否则一律沿用上次合法槽位(没有就用左槽默认 8pt 内边距、垂直居中)。
           注意: 不拦 isExpand/过渡帧, 展开态走 MRU, 不受影响。 */
        if (diIsIOS17Up() && isMini && !CGRectIsEmpty(coverRect)) {
            CGFloat mnc = MIN(coverRect.size.width, coverRect.size.height);
            CGFloat mxc = MAX(coverRect.size.width, coverRect.size.height);
            CGPoint cc0 = CGPointMake(CGRectGetMidX(coverRect), CGRectGetMidY(coverRect));
            BOOL sane = (mnc >= 10.0 && mxc <= 56.0
                         && cc0.x >= 2.0 && cc0.y >= 2.0
                         && cc0.x <= bs.width - 2.0 && cc0.y <= bs.height - 2.0);
            /* ===== 2.9.73: 过渡帧"原位不动" =====
               403 视频逐帧实锤(第一次收回, 1.57~1.73 秒): 岛在 407x197 → 189x37 之间
               缩的那几帧里, 这里会按**当前还在半大的宿主高度**重算槽位
               (h=61 时 y=(61-30)/2=15, h=97 时 y=33), 玻璃就被摆到岛的偏下方、
               边长也按 30 取 —— 用户看到的"专辑显示大的在下面, 然后才正常"。
               系统的小岛槽位是固定的(左槽 x=8、垂直居中), 收缩过程中它并不会移动;
               所以尺寸还在变的帧一律沿用上次确认过的槽位, 只有稳定 2 帧后才接受新扫描。 */
            BOOL slotSettled = (!sizeChanged && self.stableFrm >= 2);
            if (sane && slotSettled) {
                self.miniCoverRect = coverRect;
            } else if (!CGRectIsEmpty(self.miniCoverRect)) {
                coverRect = self.miniCoverRect;
                self.cacheCoverRect = coverRect;
            } else {
                CGRect keep = self.miniCoverRect;
                if (CGRectIsEmpty(keep)) {
                    CGFloat d = MIN(bs.height - 10.0, 30.0);
                    if (d < 14.0) d = 14.0;
                    keep = CGRectMake(8.0, (bs.height - d) * 0.5, d, d);
                }
                static CFAbsoluteTime sKeepT;
                if (CFAbsoluteTimeGetCurrent() - sKeepT > 3.0) {
                    sKeepT = CFAbsoluteTimeGetCurrent();
                    DLog(@"遮罩[17]: 小岛候选不合理 %@ 岛=%.0fx%.0f → 沿用槽位 %@",
                         NSStringFromCGRect(coverRect), bs.width, bs.height,
                         NSStringFromCGRect(keep));
                }
                coverRect = keep;
                self.cacheCoverRect = keep;
            }
        }
        /* 2.9.63: 小岛态封面候选漂移守卫 —— 用户报"小岛暂停了会变大偏移"。
           小岛稳定后封面门户位置是固定的(左槽 26x22@8,7); 暂停/系统重建会触发
           重扫, 一旦挑到别的层(尺寸 >34pt 或中心挪了 >10pt), 玻璃就会画大/画偏。
           宿主尺寸没变时一律沿用旧位, 连续 3 次重扫仍漂移才接受新位
           (真换位置不会一直被拒, 假漂移最多错 12 秒)。 */
        if (freshScan && coverV && !CGRectIsEmpty(prevCover) && !CGRectIsEmpty(coverRect)
            && diIsIOS17Up() && isMini
            && fabs(bs.width - self.cacheBW) <= 2.0 && fabs(bs.height - self.cacheBH) <= 2.0) {
            CGPoint nc = CGPointMake(coverRect.origin.x + coverRect.size.width * 0.5,
                                     coverRect.origin.y + coverRect.size.height * 0.5);
            CGPoint oc = CGPointMake(prevCover.origin.x + prevCover.size.width * 0.5,
                                     prevCover.origin.y + prevCover.size.height * 0.5);
            BOOL bigger = (coverRect.size.width > 34.0 || coverRect.size.height > 34.0);
            BOOL moved = (fabs(nc.x - oc.x) > 10.0 || fabs(nc.y - oc.y) > 10.0);
            static int sDriftHits; static CFAbsoluteTime sDriftT;
            if (bigger || moved) {
                sDriftHits++;
                if (sDriftHits < 3) {
                    CGRect driftNew = coverRect;
                    coverRect = prevCover;
                    self.cacheCoverRect = prevCover;
                    if (CFAbsoluteTimeGetCurrent() - sDriftT > 5.0) {
                        sDriftT = CFAbsoluteTimeGetCurrent();
                        DLog(@"遮罩[17]: 小岛封面候选漂移 新%@ 旧%@ → 沿用旧位(连续%d次)",
                             NSStringFromCGRect(driftNew), NSStringFromCGRect(prevCover), sDriftHits);
                    }
                }
            } else {
                sDriftHits = 0;
            }
        }
        /* 2.8.18: 换封面视图**不再**整体 teardown。
           288 日志 16:01:21→16:01:22 就是活证据: 同一首歌唱着, 封面从
           `_SAUIProvidedViewContainerView 26x22` 切到 `UIImageView 36x36`(系统
           在小岛内部换了画专辑的那一层), 旧代码每次切换都拆玻璃 + 还原系统专辑,
           下一帧再盖回来 —— 用户看到的就是"先显示方的, 然后才显示遮罩"。
           现在只更新记录值, 玻璃原地重画(藏层由 diHideViewsNear 统一重算)。 */
        _coverV = coverV;
        if (!coverV) {
            /* 2.8.13: 玻璃模式下给几帧宽限 —— 展开/收起动画中途门户会重建,
               一找不到就还原系统封面会闪一下。10 帧内回来就保持现状。 */
            if (_glassOn && ++_glassMiss < 10) return;
            [self diTeardown];
            /* 2.7.45: 这里以前是静默返回 —— 用户日志里只看到"参与(展开=1)"却永远等不到
               "遮罩挂上", 完全无法判断卡在哪一步。补一条节流日志。 */
            static CFAbsoluteTime sNoT; static CGFloat sNoW, sNoH;
            if (CFAbsoluteTimeGetCurrent() - sNoT > 3.0 || fabs(bs.width - sNoW) > 12 || fabs(bs.height - sNoH) > 12) {
                sNoT = CFAbsoluteTimeGetCurrent(); sNoW = bs.width; sNoH = bs.height;
                DLog(@"遮罩未挂: 宿主 %.0fx%.0f 里没找到专辑封面(候选见上一条 遮罩候选)", bs.width, bs.height);
            }
            return;
        }
        _glassMiss = 0;

        /* 2.8.16: 稳定态零工作 —— 玻璃已经在、这一帧没重新扫描(尺寸没变),
           就什么都不用做直接返回: 旋转交给 CA 动画在渲染服务器上跑,
           探针这一帧唯一的工作本来是"确认没事", 30fps 下纯属浪费。
           每 1.2 秒放行一次做自愈(系统重建专辑层/顺序被顶掉时补上)。
           2.8.18: 尺寸变了必须放行 —— 玻璃要跟着新尺寸重画, 否则停在旧位置
           会露出系统专辑的边角(方块状), 视觉上就是"先方后遮罩"。
           2.8.20 功耗: 稳定态把探针降到 8fps(290 截图 SpringBoard CPU 92%)。
           玻璃已画好、旋转在渲染服务器上跑, 这边只剩"确认没事",
           8fps 完全够用(响应 125ms); 一旦尺寸/内容有变立即回 30fps。 */
        if (self.glassOn && !freshScan && !sizeChanged
            && CFAbsoluteTimeGetCurrent() - self.paintT < 1.2) {
            if (_link.preferredFramesPerSecond != 8) _link.preferredFramesPerSecond = 8;
            return;
        }
        if (_link.preferredFramesPerSecond != 30) _link.preferredFramesPerSecond = 30;

        CGSize cs = coverV.bounds.size;
        /* 2.8.18: 刚换上的封面视图还没布局(bounds 为 0)时不要拆玻璃 ——
           拆了就要还原系统专辑, 下一帧再盖回来, 又是一次"方形闪"。等下一帧即可。 */
        if (cs.width < 6 || cs.height < 6) return;

        /* ③ 2.7.43: 先推进旋转角度, 再挂蒙版 —— 上一版顺序反了,
           diApplyMaskToCover 用的永远是上一帧(首次则 0)角度, 表现就是"打开旋转没反应"。
           2.7.45: 时间基准改成**进程级静态**, 不再用实例的 _lastTS ——
           两个探针实例各推进一次, 后一个拿到 dt=0, 角度增速只有一半, 而且交替推进
           会让角度一顿一顿的。现在统一由 diAdvanceMaskRotation 推进, 谁先调到谁推,
           0.5ms 内重复调用直接返回。 */
        if (maskRotateOn && fabs(maskRotateSpeed) > 0.01) {
            diAdvanceMaskRotation(_link.timestamp);
        } else if (gMaskRotDeg != 0) {
            gMaskRotDeg = 0;
            gRotTS = 0;
        }

        /* ③-a 2.8.13: 专辑图(MediaRemote 共享份)。
           自绘玻璃是**唯一**显示路径(2.8.14 起): 系统那张专辑在两种形态下都搞不定 ——
             · 小岛态: 门户是 26x22 非方形, 本地 mask 只能裁出中间 22pt(用户报"关闭旋转专辑小");
             · 展开态: 专辑画在 App 自己的远程门户里, 本地 mask 完全无效
               (用户报"展开岛还是方形, 没有遮罩也不会旋转")。
           玻璃把「专辑图 + 遮罩形状」放进同一个我们自己的视图: 尺寸取 MAX(宽,高) 的
           正方形(圆永远是圆的), 小岛/展开/旋转开关切来切去都是同一条路、同一个大小,
           不会再出现"重开旋转才正常圆形"。旋转开关只决定加不加旋转 transform。
           只有拿不到专辑图(MediaRemote 无 artworkData)才退回系统 mask 老路兜底。 */
        diFetchSharedArt(genChanged);
        BOOL wantGlass = (gSharedArt != nil);
        if (!gSharedArt) {
            if (!_loggedNoArtTip) {
                _loggedNoArtTip = YES;
                DLog(@"遮罩玻璃: 暂未拿到专辑图(MediaRemote 无 artworkData), 先走系统蒙版");
            }
        } else {
            _loggedNoArtTip = NO;
        }

        /* 2.9.72: 展开/收起变形段拿不到新图时, 保持上一帧的玻璃就好, 绝不退回
           "系统蒙版" —— 那会在半大的岛上裁出一块模糊背景(331 的心形光斑)。 */
        if (morphExpand && !wantGlass) return;
        if (wantGlass) {
            /* 摘掉可能还挂在系统层上的旧蒙版, 玻璃全权接管 */
            if (_targets.count) {
                for (UIView *t in _targets.allObjects) diStripMaskFromCover(t);
                [_targets removeAllObjects];
            }
            /* 2.8.16: 离屏镜像宿主必须拒绝 —— 286 日志铁证同一时刻有两个实例在挂:
               一个封面 @(8,15) 在岛内, 另一个封面 @(187,18) 落在 185 宽的宿主**外面**
               (系统给锁屏/通知中心各准备了一份 185x52 的镜像岛)。镜像那份画上去
               用户看不到, 却照样参与"藏层 + 每帧重排", 既多一个遮罩又拖慢过渡。
               判据: 封面中心必须落在宿主 bounds 内(6pt 容差)。 */
            {
                CGPoint cc = CGPointMake(coverRect.origin.x + coverRect.size.width * 0.5,
                                         coverRect.origin.y + coverRect.size.height * 0.5);
                if (cc.x < -6 || cc.y < -6 || cc.x > bs.width + 6 || cc.y > bs.height + 6) {
                    static CFAbsoluteTime sMirT;
                    if (CFAbsoluteTimeGetCurrent() - sMirT > 4.0) {
                        sMirT = CFAbsoluteTimeGetCurrent();
                        DLog(@"遮罩跳过: 封面中心(%.0f,%.0f) 在宿主 %.0fx%.0f 之外, 判为镜像岛不遮",
                             cc.x, cc.y, bs.width, bs.height);
                    }
                    [self diTeardown];
                    return;
                }
            }
            /* 2.8.15: 找封面旁边的"系统专辑方块层" —— 它才是真正画专辑的那层,
               比门户容器大(展开态 36x36 vs 门户 26x22)。
               玻璃取"门户 ∪ 方块"的并集再放大成正方形: 展开态实测两者不同心
               (330x72 日志: 门户 26x22@(8,16) vs 方块 33.6x33.6@(15.6,26.4),
               中心差 11x16pt), 只按大的画会漏出另一块的边角 —— 那就是用户看到
               的"展开岛还是方的 + 多了一个显示"。并集一次盖全;
               藏层由 diHideViewsNear 统一做, 这里只取尺寸/位置。
               2.8.16: 同样走尺寸缓存, 尺寸没变就不重算(全树遍历很贵)。 */
            CGRect sqRect = self.cacheSqRect;
            UIView *sqView = self.cacheSqView;
            if (freshScan || !sqView) {
                sqRect = CGRectZero;
                sqView = diFindAlbumSquareNear(host, coverRect, &sqRect);
                self.cacheSqRect = sqRect;
                self.cacheSqView = sqView;
            }
            CGRect glassRect = coverRect;
            if (!CGRectIsEmpty(sqRect)) glassRect = CGRectUnion(glassRect, sqRect);
            /* ===== 2.9.41: 17 小岛态把玻璃夹进宿主 =====
               17 上报的封面视图常常是 66pt(跨进程 scene 的尺寸), 直接按它画玻璃会
               在小岛上铺一大块、被岛体裁掉一角 —— 就是截图二里那块粉红模糊斑。
               小岛态强制: 边长 ≤ 岛高(留 5%), 且整块必须落在宿主内。 */
            if (diIsIOS17Up() && isMini) {
                CGFloat maxSide = MIN(bs.width, bs.height) * 0.95;
                if (glassRect.size.width > maxSide || glassRect.size.height > maxSide) {
                    CGFloat side = MIN(MAX(glassRect.size.width, glassRect.size.height), maxSide);
                    CGPoint gc = CGPointMake(CGRectGetMidX(glassRect), CGRectGetMidY(glassRect));
                    glassRect = CGRectMake(gc.x - side * 0.5, gc.y - side * 0.5, side, side);
                    static CFAbsoluteTime sClampT;
                    if (CFAbsoluteTimeGetCurrent() - sClampT > 3.0) {
                        sClampT = CFAbsoluteTimeGetCurrent();
                        DLog(@"遮罩[17]: 玻璃夹紧 %.0fx%.0f → %.0fx%.0f 岛=%.0fx%.0f",
                             coverRect.size.width, coverRect.size.height,
                             glassRect.size.width, glassRect.size.height, bs.width, bs.height);
                    }
                }
                CGFloat minX = 2.0, maxX = bs.width - glassRect.size.width - 2.0;
                CGFloat minY = 2.0, maxY = bs.height - glassRect.size.height - 2.0;
                if (maxX >= minX) glassRect.origin.x = MIN(MAX(glassRect.origin.x, minX), maxX);
                if (maxY >= minY) glassRect.origin.y = MIN(MAX(glassRect.origin.y, minY), maxY);
            }
            /* ===== 2.9.72: 展开变形段按宿主宽度长大 =====
               两端都是实测值: 小岛 25.3pt(26x22 门户按 115% 取正方形) /
               展开 66pt(MRU 展开态那颗 66 头像)。中间按宿主宽度 208→400 线性插值,
               左上角锚定不变(小岛槽位 (8,7) 与展开封面左上角是同一个点)。
               这样展开全程只有一颗圆, 直径 25 → 66 连续变化, 不再"小的跳成大的"。 */
            if (morphExpand) {
                CGFloat prog = (bs.width - 208.0) / (400.0 - 208.0);
                prog = MIN(MAX(prog, 0.0), 1.0);
                CGFloat mside = 25.3 + (66.0 - 25.3) * prog;
                /* 垂直锚点: 小岛槽位 y=7, 展开封面 y≈7~13 —— 都贴岛顶。
                   槽位回退分支会把 y 算成"垂直居中"((h-d)/2), 宿主一变高就跑到
                   中间去, 这里夹到顶部。 */
                CGFloat my = MIN(glassRect.origin.y, 14.0);
                glassRect = CGRectMake(glassRect.origin.x, my, mside, mside);
            }
            [self diPaintGlassAt:glassRect over:coverV art:gSharedArt];
            /* 2.8.15: 系统布局会周期性把岛内容分支 bringSubviewToFront(动画层对抗旧行为),
               玻璃一旦被压到系统专辑下面就成了"遮罩没生效"。
               2.8.16: 改成每 0.5s 最多重申一次 —— 每帧改 subview 顺序会触发系统岛容器
               整棵重排, 是"一卡一卡"的主要来源, 而实际被压住的概率极低。 */
            {
                static CFAbsoluteTime sZTime; static __weak UIView *sZHost;
                if (sZHost != host || CFAbsoluteTimeGetCurrent() - sZTime > 0.5) {
                    sZHost = host; sZTime = CFAbsoluteTimeGetCurrent();
                    /* 2.8.21: 「左侧专辑」帧率素材(side=0)已经在玻璃上面时不抢最顶 ——
                       玻璃是不透明的专辑画, 顶上去就把素材盖住了(见 updateSingleVideo
                       里的 insertSubview:belowSubview:miniAnim, 两边保持一致)。 */
                    BOOL yield = NO;
                    if (miniAnimOn) {
                        for (UIView *sv in host.subviews) {
                            if (sv == self) break;                 /* 只看我上面的视图 */
                            if ([sv isKindOfClass:DIAnimView.class]
                                && ((DIAnimView *)sv).side == 0) { yield = YES; break; }
                        }
                    }
                    if (!yield) [host bringSubviewToFront:self];
                }
            }
            _coverV = coverV;
            _glassOn = YES;
            /* 2.9.68: 告诉 MRU"小岛这块我画着, 你别插手"; 2.9.69: 立即送达 */
            if (!gDISBGlassOn) { gDISBGlassOn = 1; diWriteIslandPlist(); }
            if (!self.loggedShow) {
                self.loggedShow = YES;
                DLog(@"遮罩挂上(玻璃): 封面=%@ %.0fx%.0f@(%.0f,%.0f) 方块=%@ %.0fx%.0f 岛=%.0fx%.0f 素材=%@ 旋转=%@(%.0f°/s 角度%.0f°)",
                     NSStringFromClass(coverV.class), cs.width, cs.height,
                     coverRect.origin.x, coverRect.origin.y,
                     sqView ? NSStringFromClass(sqView.class) : @"无", sqRect.size.width, sqRect.size.height,
                     bs.width, bs.height,
                     path.lastPathComponent,
                     maskRotateOn ? @"开" : @"关", maskRotateSpeed, gMaskRotDeg);
            }
            return;
        }

        /* ===== 2.9.41: 17 上不再走"系统层 mask 兜底" =====
           MediaRemote 取图失败的瞬间, 老路会把封面父容器(展开态是那块模糊背景)
           按遮罩形状裁出来 —— 用户截图一(展开)和截图二(小岛)里那块粉红模糊斑
           就是它。17 上宁可这一帧不画, 也不挂任何系统蒙版。 */
        if (diIsIOS17Up()) {
            if (_glassOn || _targets.count) [self diTeardown];
            static CFAbsoluteTime sNoArtT;
            if (CFAbsoluteTimeGetCurrent() - sNoArtT > 3.0) {
                sNoArtT = CFAbsoluteTimeGetCurrent();
                DLog(@"遮罩[17]: 未拿到专辑图, 不走系统蒙版兜底(让位) 宿主=%d 小岛=%d",
                     (int)diIslandStateMini(), (int)isMini);
            }
            return;
        }

        /* 没拿到专辑图: 退出玻璃模式 —— 还原系统封面, 回到系统层 mask 兜底 */
        if (_glassOn) {
            [self diRestorePainted];
            self.hidden = YES;
            self.transform = CGAffineTransformIdentity;
            _glassOn = NO;
            gDISBGlassOn = 0;          /* 2.9.68: 没图让位 → MRU 接手 */
            diWriteIslandPlist();
            self.loggedShow = NO;      /* 让下面重新打一条系统 mask 的挂上日志 */
        }

        /* ④ 挂蒙版 —— 父容器 + CA 包自己都挂, 见 diMaskTargetsFor 的说明。
           封面尺寸会跟着岛缩放, 所以这里每次都同步一次(纯赋值, 无副作用)。

           2.7.45 —— "只显示一个遮罩"的真正原因就在这里:
           小岛态和展开态是两个 DIMaskView 实例, 但它们抓到的 coverV 可能是**同一个视图**
           (展开动画中间态时, 宿主视图还没换, 只是 bounds 变了)。于是:
             实例A 每帧挂 mask → 实例B 每帧发现 mask 不是自己创建的就 diTeardown 摘掉
             → 再挂 → 再摘 …… 两个实例互抢, 谁先谁后取决于 displayLink 回调顺序,
           表现就是"遮罩时有时无 / 只有一个"。
           修法: 目标层上记住"归属实例", 谁先挂上谁拥有; 另一个实例看到归属不是自己就
           直接放弃这块(不摘!), 等原生视图换掉归属自然失效。 */
        NSArray<UIView *> *tg = diMaskTargetsFor(coverV);
        BOOL any = NO, blocked = NO;
        for (UIView *t in tg) {
            DIMaskView *owner = objc_getAssociatedObject(t.layer, &kMaskOwnerKey);
            if (owner && owner != self && [owner diLiveTargetCount] > 0) { blocked = YES; continue; }
            if (diApplyMaskToCover(t, self.maskImg)) {
                any = YES;
                objc_setAssociatedObject(t.layer, &kMaskOwnerKey, self, OBJC_ASSOCIATION_ASSIGN);
                [_targets addObject:t];
            }
        }
        if (!any) {
            if (blocked) {
                /* 这块专辑已经被另一个探针接管 —— 正常现象(小岛/展开共用), 不要打日志刷屏 */
                return;
            }
            [self diTeardown]; return;
        }
        _coverV = coverV;

        /* ③-b 2.8.14: 能走到这里说明没拿到专辑图, 上面已退出玻璃;
           系统层 mask 只是兜底(小岛态有效, 展开态远程门户无效)。 */

        /* ③-c 回读验证: 挂完立刻读回来, 一眼看出蒙版在不在、系统有没有把它清掉 */
        if (!_loggedPaint) {
            _loggedPaint = YES;
            NSMutableString *rd = [NSMutableString string];
            [rd appendFormat:@"接管系统层=只挂mask(2.8.14 无专辑图兜底)"];
            for (UIView *t in _targets.allObjects) {
                CALayer *tm = t.layer.mask;
                [rd appendFormat:@" | 系统层 %@ 掩码=%@", NSStringFromClass(t.class),
                    tm ? (tm.name.length ? tm.name : @"有(无名)") : @"无(被清掉)"];
            }
            DLog(@"遮罩回读: %@", rd);
        }

        /* ④ 旋转已在上面(挂蒙版之前)统一推进, 这里不再重复 */

        if (!self.loggedShow) {
            self.loggedShow = YES;
            NSMutableString *tn = [NSMutableString string];
            for (UIView *t in _targets.allObjects)
                [tn appendFormat:@"%@(%.0fx%.0f) ", NSStringFromClass(t.class),
                                 t.bounds.size.width, t.bounds.size.height];
            DLog(@"遮罩挂上: 封面=%@ %.0fx%.0f@(%.0f,%.0f) 岛=%.0fx%.0f 目标层=[%@] 素材=%@ 旋转=%@(%.0f°/s 角度%.0f°)",
                 NSStringFromClass(coverV.class), cs.width, cs.height,
                 coverRect.origin.x, coverRect.origin.y, bs.width, bs.height,
                 tn, path.lastPathComponent,
                 maskRotateOn ? @"开" : @"关", maskRotateSpeed, gMaskRotDeg);
        }
    } @catch (NSException *e) { DLog(@"遮罩 step 异常(已忽略): %@", e); }
}
@end

// [Tweak.mm 行 5848-5896]
static unsigned char diOtsuThreshold(const unsigned char *lum, size_t n) {
    if (!lum || n < 64) return 128;
    unsigned int hist[256] = {0};
    for (size_t i = 0; i < n; i++) hist[lum[i]]++;
    double total = (double)n, sumAll = 0;
    for (int i = 0; i < 256; i++) sumAll += (double)i * (double)hist[i];
    double sumB = 0, wB = 0, best = -1.0;
    int thr = 128;
    for (int t = 0; t < 256; t++) {
        wB += (double)hist[t];
        if (wB <= 0) continue;
        double wF = total - wB;
        if (wF <= 0) break;
        sumB += (double)t * (double)hist[t];
        double mB = sumB / wB, mF = (sumAll - sumB) / wF;
        double between = wB * wF * (mB - mF) * (mB - mF);
        if (between > best) { best = between; thr = t; }
    }
    return (unsigned char)thr;
}

// [Tweak.mm 行 5899-5949]
static NSString *diMaskAscii(UIImage *m) {
    if (!m || !m.CGImage) return @"(无蒙版)";
    /* 2.7.46: alpha-only 蒙版直接按 alpha 打点阵, 与真实裁切结果一致 */
    {
        CGImageRef c0 = m.CGImage;
        if (CGImageGetBitsPerComponent(c0) == 8 && CGImageGetBitsPerPixel(c0) == 8) {
            CFDataRef dr = CGDataProviderCopyData(CGImageGetDataProvider(c0));
            if (dr) {
                const UInt8 *b = CFDataGetBytePtr(dr);
                size_t stride = CGImageGetBytesPerRow(c0);
                size_t W0 = CGImageGetWidth(c0), H0 = CGImageGetHeight(c0);
                if (b && W0 > 0 && H0 > 0) {
                    const size_t N2 = 20;
                    NSMutableString *s2 = [NSMutableString string];
                    for (size_t yy = 0; yy < N2; yy++) {
                        for (size_t xx = 0; xx < N2; xx++) {
                            size_t px2 = xx * W0 / N2, py2 = yy * H0 / N2;
                            unsigned char a = b[py2 * stride + px2];
                            [s2 appendString:(a >= 200 ? @"█" : (a >= 90 ? @"▒" : (a >= 25 ? @"·" : @" ")))];
                        }
                        [s2 appendString:@"\n"];
                    }
                    CFRelease(dr);
                    return s2;
                }
                CFRelease(dr);
            }
        }
    }
    size_t N = 20, bpr = N * 4;
    NSMutableData *buf = [NSMutableData dataWithLength:bpr * N];
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(buf.mutableBytes, N, N, 8, bpr, cs,
                                           kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!c) return @"(画不出)";
    CGContextSetBlendMode(c, kCGBlendModeCopy);
    CGContextDrawImage(c, CGRectMake(0, 0, N, N), m.CGImage);
    CGContextRelease(c);
    unsigned char *p = (unsigned char *)buf.mutableBytes;
    NSMutableString *s = [NSMutableString string];
    for (size_t y = 0; y < N; y++) {
        NSMutableString *row = [NSMutableString string];
        for (size_t x = 0; x < N; x++) {
            unsigned char a = p[(y * N + x) * 4 + 3];
            [row appendString:(a >= 200 ? @"█" : (a >= 90 ? @"▒" : (a >= 25 ? @"·" : @" ")))];
        }
        [s appendFormat:@"%@\n", row];
    }
    return s;
}

// [Tweak.mm 行 5952-5970]
static UIImage *diBuiltinMaskImage(void) {
    static UIImage *im = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        size_t S = 256, bpr = S * 4;
        NSMutableData *buf = [NSMutableData dataWithLength:bpr * S];
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef c = CGBitmapContextCreate(buf.mutableBytes, S, S, 8, bpr, cs,
                                               kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(cs);
        if (!c) return;
        CGContextSetFillColorWithColor(c, [UIColor whiteColor].CGColor);
        CGContextFillEllipseInRect(c, CGRectMake(3, 3, S - 6, S - 6));
        CGImageRef ocg = CGBitmapContextCreateImage(c);
        CGContextRelease(c);
        if (ocg) { im = [UIImage imageWithCGImage:ocg]; CGImageRelease(ocg); }
    });
    return im;
}

// [Tweak.mm 行 5973-6011]
static double diMaskCoverageOf(UIImage *m) {
    if (!m || !m.CGImage) return -1;
    /* 2.7.46: 我们的蒙版是 8 位 alpha-only, 直接读像素, 不需要再走一次绘制 */
    CGImageRef cg0 = m.CGImage;
    if (CGImageGetBitsPerComponent(cg0) == 8 && CGImageGetBitsPerPixel(cg0) == 8) {
        CFDataRef dref = CGDataProviderCopyData(CGImageGetDataProvider(cg0));
        if (dref) {
            const UInt8 *b = CFDataGetBytePtr(dref);
            size_t n = CFDataGetLength(dref);
            size_t stride = CGImageGetBytesPerRow(cg0);
            size_t W0 = CGImageGetWidth(cg0), H0 = CGImageGetHeight(cg0);
            if (b && n >= stride * H0 && W0 > 0) {
                NSInteger on = 0, tot = 0;
                size_t sx = MAX((size_t)1, W0 / 128), sy = MAX((size_t)1, H0 / 128);
                for (size_t y = 0; y < H0; y += sy) {
                    const UInt8 *row = b + y * stride;
                    for (size_t x = 0; x < W0; x += sx) { if (row[x] >= 128) on++; tot++; }
                }
                CFRelease(dref);
                if (tot > 0) return (double)on / (double)tot;
            }
            if (dref) CFRelease(dref);
        }
    }
    size_t N = 128, bpr = N * 4;
    NSMutableData *buf = [NSMutableData dataWithLength:bpr * N];
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(buf.mutableBytes, N, N, 8, bpr, cs,
                                           kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!c) return -1;
    CGContextSetBlendMode(c, kCGBlendModeCopy);
    CGContextDrawImage(c, CGRectMake(0, 0, N, N), m.CGImage);
    CGContextRelease(c);
    unsigned char *p = (unsigned char *)buf.mutableBytes;
    NSInteger n = 0;
    for (size_t i = 0; i < N * N; i++) if (p[i * 4 + 3] >= 128) n++;
    return (double)n / (double)(N * N);
}

// [Tweak.mm 行 6015-6039]
static UIImage *diInvertMaskImage(UIImage *m) {
    if (!m || !m.CGImage) return nil;
    size_t w = 256, h = 256, bpr = w * 4;
    NSMutableData *buf = [NSMutableData dataWithLength:bpr * h];
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(buf.mutableBytes, w, h, 8, bpr, cs,
                                           kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!c) return nil;
    CGContextSetBlendMode(c, kCGBlendModeCopy);
    CGContextDrawImage(c, CGRectMake(0, 0, w, h), m.CGImage);
    unsigned char *p = (unsigned char *)buf.mutableBytes;
    for (size_t i = 0; i < w * h; i++) {
        unsigned char a = (unsigned char)(255 - p[i * 4 + 3]);
        p[i * 4 + 3] = a;
        p[i * 4] = p[i * 4 + 1] = p[i * 4 + 2] = a;   /* 预乘: RGB = alpha */
    }
    CGImageRef ocg = CGBitmapContextCreateImage(c);
    CGContextRelease(c);
    if (!ocg) return nil;
    UIImage *r = [UIImage imageWithCGImage:ocg];
    CGImageRelease(ocg);
    return r;
}

// [Tweak.mm 行 6041-6153]
static UIImage *diShapeFromLuma(UIImage *src) {
    if (!src) return nil;
    @autoreleasepool {
        CGImageRef cg = src.CGImage;
        if (!cg) return nil;
        size_t W = CGImageGetWidth(cg), H = CGImageGetHeight(cg);
        if (W < 4 || H < 4 || W > 6000 || H > 6000) return nil;

        /* 降采样到 256 做分析(够判形状, 快) */
        size_t w = 256, h = 256, bpr = w * 4;
        NSMutableData *buf = [NSMutableData dataWithLength:bpr * h];
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(buf.mutableBytes, w, h, 8, bpr, cs,
                                                kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        if (!ctx) { CGColorSpaceRelease(cs); return nil; }
        CGContextSetBlendMode(ctx, kCGBlendModeCopy);
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
        CGContextRelease(ctx);
        CGColorSpaceRelease(cs);

        unsigned char *px = (unsigned char *)buf.mutableBytes;
        size_t total = w * h;

        /* ① 自带透明 */
        NSInteger transparent = 0;
        for (size_t i = 0; i < total; i += 4) if (px[i + 3] < 200) transparent++;
        BOOL hasAlpha = (transparent * 100 > (NSInteger)total * 3);

        /* 2.7.27: 不透明图改用 Otsu 自动阈值, 不再拿"四角亮度"当背景。
           四角法在素材四角恰好落在形状里 / 素材是渐变或照片时会彻底判反,
           255 号日志那张 Mask.png 就是这样被判成"整张都是形状"的。 */
        unsigned char *lumBuf = (unsigned char *)malloc(total);
        if (!lumBuf) return nil;
        for (size_t i = 0; i < total; i++) {
            unsigned char *q = px + i * 4;
            unsigned char a = q[3];
            unsigned int r = q[0], g = q[1], b = q[2];
            if (a > 0 && a < 255) {
                r = MIN(255u, r * 255u / a);
                g = MIN(255u, g * 255u / a);
                b = MIN(255u, b * 255u / a);
            }
            lumBuf[i] = (unsigned char)(0.299 * r + 0.587 * g + 0.114 * b + 0.5);
        }

        /* 两种极性各算一次覆盖率, 取更"像一个形状"的那张:
             · 亮底暗形(白底黑圆) → 暗的那块是形状
             · 暗底亮形(黑底白圆) → 亮的那块是形状
           形状覆盖率通常在 20%~70%, 所以挑离 0.35 最近的那一侧。 */
        unsigned char thr = hasAlpha ? 128 : diOtsuThreshold(lumBuf, total);
        NSInteger cntBright = 0, cntAlpha = 0;
        for (size_t i = 0; i < total; i++) {
            if (lumBuf[i] > thr) cntBright++;
            if (px[i * 4 + 3] >= 128) cntAlpha++;
        }
        double covBright = (double)cntBright / (double)total;
        double covAlpha = (double)cntAlpha / (double)total;
        BOOL brightIsShape;
        if (hasAlpha) {
            brightIsShape = (lumBuf[0] > thr);   /* 有 alpha 时极性只影响日志, 实际用 alpha */
        } else {
            brightIsShape = (fabs(covBright - 0.35) <= fabs((1.0 - covBright) - 0.35));
        }

        /* 生成输出: 形状处 alpha=255(实), 背景处 alpha=0(透) */
        NSInteger solid = 0;
        for (size_t i = 0; i < total; i++) {
            unsigned char *q = px + i * 4;
            unsigned char outA;
            if (hasAlpha) {
                outA = q[3];                               /* ① 原 alpha */
            } else {
                unsigned int d = (unsigned int)labs((int)lumBuf[i] - (int)thr);
                BOOL isShape = brightIsShape ? (lumBuf[i] > thr) : (lumBuf[i] <= thr);
                if (!isShape) outA = 0;
                else if (d >= 20) outA = 255;
                else outA = (unsigned char)(d * 255 / 20);
            }
            if (outA >= 128) solid++;
            /* 2.7.47: 预乘格式的正确写法 —— RGB = alpha × 白 = alpha。
               绝不能写 255(会被 clamp) 也不能保留源像素(预乘后可能 > alpha)。 */
            q[0] = q[1] = q[2] = outA;
            q[3] = outA;
        }
        free(lumBuf);

        gDiMaskCoverage = hasAlpha ? covAlpha : ((double)solid / (double)total);
        gDiMaskHasAlpha = hasAlpha;
        gDiMaskThreshold = thr;
        gDiMaskBrightIsShape = brightIsShape;

        /* ===== 2.7.47: 输出用**预乘 RGBA** + RGB=alpha =====

           历史铁证:
             · 2.7.42~44 输出预乘图 → 用户**看到过形状**(贴上了), 说明这条格式 CA 认;
             · 2.7.45 换成非预乘上下文 → CGBitmapContextCreate 返回 NULL → 遮罩整个没了;
             · 2.7.46 换成 alpha-only 单通道图 → 生成成功、mask 也挂上了, 但 CA 对
               alpha-only contents 不做裁剪(276 日志: 回读 掩码=DriftIslandAlbumMask,
               画面毫无变化) → 还是没有遮罩。
           所以回到"确实显示过形状"的预乘格式, 像素按预乘的正确写法填:
           RGB = alpha × 白 = alpha 本身。分析照旧, 输出不再换格式。 */
        CGColorSpaceRef cs2 = CGColorSpaceCreateDeviceRGB();
        CGContextRef o = CGBitmapContextCreate(px, w, h, 8, bpr, cs2,
                                               kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(cs2);
        CGImageRef ocg = o ? CGBitmapContextCreateImage(o) : NULL;
        if (o) CGContextRelease(o);
        if (!ocg) return nil;
        UIImage *res = [UIImage imageWithCGImage:ocg scale:1.0 orientation:src.imageOrientation];
        CGImageRelease(ocg);
        return res;
    }
}

// [Tweak.mm 行 6156-6187]
static UIImage *diMaskAlphaCached(NSString *path) {
    static NSString *cKey = nil;      /* 2.7.43: 路径+mtime+大小 组合指纹 */
    static UIImage *cImg = nil;
    static NSLock *cLock = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cLock = [NSLock new]; });
    [cLock lock];
    UIImage *res = nil;
    @try {
        NSDictionary *at = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
        NSDate *md = at[NSFileModificationDate];
        unsigned long long sz = [at[NSFileSize] unsignedLongLongValue];
        double stamp = md ? md.timeIntervalSince1970 : 0;
        /* 2.7.43: 只用 mtime 不够 —— 同名文件快速覆盖时秒级 mtime 可能相同,
           用户看到的就是"换素材还是原来那张"。这里把 大小 也并进指纹。 */
        NSString *key = [NSString stringWithFormat:@"%@|%.3f|%llu", path, stamp, sz];
        if (cImg && [cKey isEqualToString:key]) {
            res = cImg;
        } else {
            UIImage *raw = [UIImage imageWithContentsOfFile:path];
            res = diShapeFromLuma(raw);
            cImg = res; cKey = [key copy];
            DLog(@"遮罩转换: %@ %dx%d (%.0f字节) → 蒙版 %@", path.lastPathComponent,
                 (int)raw.size.width, (int)raw.size.height, (double)sz, res ? @"成功" : @"失败");
        }
    } @catch (__unused NSException *e) { res = nil; }
    [cLock unlock];
    return res;
}

// [Tweak.mm 行 6190-6205]
static NSString *diMaskCurrentPathV2(void) {
    NSArray<NSString *> *list = diMaskListAssets();
    if (!list.count) return nil;
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("diAlbumMaskAsset"), (__bridge CFStringRef)kDomain));
    NSString *sel = [v isKindOfClass:NSString.class] ? v : nil;
    if ([sel isEqualToString:@"__none__"]) return nil;
    /* 2.7.42: 选了就必须用选中的那张。旧版在"选中项不在列表里"(文件被改名/删除/
       列表顺序变了) 时静默退回 list.firstObject —— 用户看到的就是"换素材没效果,
       还是显示原来那张"。现在只在真正没选过(sel 为空)时才用第一张。 */
    if (sel.length) {
        if ([list containsObject:sel]) return [kMaskDir stringByAppendingPathComponent:sel];
        return nil;   /* 选中的文件不在了: 不遮罩, 也不偷偷换成别的 */
    }
    return [kMaskDir stringByAppendingPathComponent:list.firstObject];
}

// [Tweak.mm 行 6224-6233]
     ① /var/mobile/Library/Caches/com.abgg332.driftisland/mask.png
     ② 偏好域 com.abgg332.driftisland.mrumask 的 diMruMaskB64 (base64, 小于 512KB 才写)
     ③ 偏好域同上的 diMruActive —— 开关状态, 防止该进程读不到主偏好域时开关恒为关 */
static NSString *diMruCacheDir(void) {
    return @"/var/mobile/Library/Caches/com.abgg332.driftisland";
}

// [Tweak.mm 行 6235-6267]
static NSString *diMruOwnContainer(void) {
    static NSString *path; static BOOL tried;
    if (tried) return path;
    tried = YES;
    @try {
        Class proxyCls = NSClassFromString(@"LSApplicationProxy");
        if ([proxyCls respondsToSelector:@selector(applicationProxyForIdentifier:)]) {
            id proxy = ((id (*)(id, SEL, id))objc_msgSend)(proxyCls, @selector(applicationProxyForIdentifier:),
                                                          @"com.apple.MediaRemoteUI");
            SEL urlSel = NSSelectorFromString(@"dataContainerURL");
            if (proxy && [proxy respondsToSelector:urlSel]) {
                NSURL *url = ((NSURL *(*)(id, SEL))objc_msgSend)(proxy, urlSel);
                if (url.path.length) path = url.path;
            }
        }
    } @catch (__unused NSException *e) {}
    if (!path.length) {
        NSString *root = @"/var/mobile/Containers/Data/Application";
        for (NSString *uuid in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:root error:NULL]) {
            NSString *dir = [root stringByAppendingPathComponent:uuid];
            NSDictionary *meta = [NSDictionary dictionaryWithContentsOfFile:
                [dir stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"]];
            if ([meta[@"MCMMetadataIdentifier"] isEqual:@"com.apple.MediaRemoteUI"]) { path = dir; break; }
        }
    }
    return path;
}

// [Tweak.mm 行 6268-6271]
static NSString *diMruSharedDir(void) {
    NSString *c = diMruOwnContainer();
    return c.length ? [c stringByAppendingPathComponent:@"Library/Caches/com.abgg332.driftisland"] : nil;
}

// [Tweak.mm 行 6420-6452]
static CGFloat diShapeRadiusOf(UIImage *shape, CGPoint *outCenter) {
    if (!shape) return 0;
    CGImageRef cg = shape.CGImage;
    if (!cg) return 0;
    size_t w = 128, h = 128, bpr = w * 4;
    NSMutableData *buf = [NSMutableData dataWithLength:bpr * h];
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(buf.mutableBytes, w, h, 8, bpr, cs,
                                           kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    if (!c) { CGColorSpaceRelease(cs); return 0; }
    CGContextSetBlendMode(c, kCGBlendModeCopy);
    CGContextDrawImage(c, CGRectMake(0, 0, w, h), cg);
    CGContextRelease(c);
    CGColorSpaceRelease(cs);
    unsigned char *px = (unsigned char *)buf.mutableBytes;
    double sx = 0, sy = 0; long n = 0;
    double minX = 1e9, maxX = -1e9, minY = 1e9, maxY = -1e9;
    for (size_t y = 0; y < h; y++) for (size_t x = 0; x < w; x++) {
        if (px[(y * w + x) * 4 + 3] < 128) continue;
        sx += x; sy += y; n++;
        if ((double)x < minX) minX = x;
        if ((double)x > maxX) maxX = x;
        if ((double)y < minY) minY = y;
        if ((double)y > maxY) maxY = y;
    }
    if (n < (long)(w * h * 0.005)) return 0;
    if (outCenter) *outCenter = CGPointMake((sx / n) / w, (sy / n) / h);
    double rArea = sqrt((double)n / M_PI);
    double rBox = MIN(maxX - minX + 1, maxY - minY + 1) * 0.5;
    double r = (fabs(rArea - rBox) / MAX(1.0, rBox) < 0.4) ? rArea : rBox;
    return (CGFloat)(r / (double)MIN(w, h));
}

// [Tweak.mm 行 6705-6705]
static char kLabelFlowMask;    // UILabel 流光渐变图层(CAGradientLayer)

// [Tweak.mm 行 6709-6725]
static UIColor *diColorAt(NSArray<UIColor *> *colors, CGFloat t) {
    NSUInteger n = colors.count;
    if (!n) return [UIColor whiteColor];
    if (n == 1) return colors[0];
    t = t - floor(t);
    CGFloat pos = t * (CGFloat)n;
    NSUInteger i0 = (NSUInteger)pos % n;
    NSUInteger i1 = (i0 + 1) % n;
    CGFloat f = pos - floor(pos);
    CGFloat r0 = 1, g0 = 1, b0 = 1, a0 = 1, r1 = 1, g1 = 1, b1 = 1, a1 = 1;
    [colors[i0] getRed:&r0 green:&g0 blue:&b0 alpha:&a0];
    [colors[i1] getRed:&r1 green:&g1 blue:&b1 alpha:&a1];
    return [UIColor colorWithRed:r0 + (r1 - r0) * f green:g0 + (g1 - g0) * f blue:b0 + (b1 - b0) * f alpha:1.0];
}

// [Tweak.mm 行 6778-6782]
static BOOL applyFlow(UIView *v, CGFloat phase) {
    NSArray<UIColor *> *cs = gNotifyColors;
    if (!cs.count) cs = @[gNotifyColor ?: [UIColor whiteColor]];
    return diApplyFlowColors(v, cs, phase);
}

// [Tweak.mm 行 6897-6900]
static UIUserInterfaceStyle diGLFStyleForMode(NSInteger mode) {
    if (!gThemeOn || mode == 0) return UIUserInterfaceStyleUnspecified;
    return mode == 1 ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
}

// [Tweak.mm 行 8555-8564]
   "黑色遮挡黑块"。
   rbp 不是设 hidden(截图仍会渲染), 而是 hook 该类的 didMoveToWindow /
   layoutSubviews, 在开关打开时把它从视图树**摘除**(removeFromSuperview),
   并用弱引用记下父视图+原位置; 关闭开关时原位插回。系统每次把黑块挂回来
   或重新布局, hook 都会再摘一次 —— 比一次性扫描彻底。
   只作用于 SpringBoard 主线程、且该 view 位于 SBSystemApertureWindow 内。 */
@interface DIGainMapState : NSObject
@property (nonatomic, strong) UIView *view;

// [Tweak.mm 行 8565-8565]
@property (nonatomic, weak)   UIView *parent;

// [Tweak.mm 行 8566-8566]
@property (nonatomic, assign) NSUInteger index;

// [Tweak.mm 行 8567-8585]
@end
@implementation DIGainMapState
@end

/* ===== 3.0.20: 隐藏药丸改成"只改渲染状态"(核心修复) =====
   2.8.x 起一直是 removeFromSuperview 摘除 + 原位插回。3.0.19 的日志(431/432)把
   代价摆得很清楚:
     · 每次摘/插都会让父视图重排一次 → 一次还原里 41 次 MRUTransportButton.setFrame,
       3×2 那条传送栏就"抖一下"(只有这个布局会在同窗里排 5 个按钮 + 标签)。
     · iOS17 上更狠: 摘掉 → 系统重建 → hook 再摘, 循环往复, 主线程 30~60 秒不返回,
       watchdog 直接把 SpringBoard 杀掉 = 用户说的"光卡死然后注销"。
   现在改成只写 hidden(纯渲染属性, 不改视图树、不触发任何重排), 记账用弱引用表,
   关开关时按原值还原。系统把黑块显示回来时, 下一轮扫描/hook 再写一次 hidden=YES 即可,
   幂等、零副作用、不可能递归。 */
static NSMapTable<UIView *, NSNumber *> *gGainHidden(void) {
    static NSMapTable *t; static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSMapTable weakToStrongObjectsMapTable]; });
    return t;
}

// [Tweak.mm 行 8586-8586]
static BOOL gGainBusy = NO;

// [Tweak.mm 行 8587-8587]
static const NSUInteger kGainMax = 64;

// [Tweak.mm 行 8588-8588]
static int gDIGainHitLogs = 0;    /* 3.0.20: "隐藏了哪些 platter" 只记前 8 条, 免得刷屏 */

// [Tweak.mm 行 8590-8592]
static BOOL diGainIsSB(void) {
    return [NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"];
}

// [Tweak.mm 行 8594-8606]
static BOOL diIsGainView(UIView *v) {
    return v && [NSStringFromClass(object_getClass(v)) isEqualToString:@"_SBGainMapView"];
}

// [Tweak.mm 行 8608-8618]
static BOOL diInNowPlayingUI(UIView *v) {
    for (UIView *p = v; p; p = p.superview) {
        NSString *cn = NSStringFromClass(object_getClass(p));
        if ([cn containsString:@"MRU"] || [cn containsString:@"NowPlaying"]
            || [cn containsString:@"MediaControls"] || [cn containsString:@"Transport"]) return YES;
    }
    return NO;
}

// [Tweak.mm 行 8619-8634]
static BOOL diIsPlatter(UIView *v) {
    if (!v) return NO;
    if (diInNowPlayingUI(v)) return NO;
    NSString *cn = NSStringFromClass(object_getClass(v));
    BOOL nameHit = [cn containsString:@"PlatterView"]
                || [cn isEqualToString:@"PLPlatterView"]
                || [cn containsString:@"MediaControlsBackground"]
                || [cn containsString:@"ControlsBackgroundView"]
                || [cn containsString:@"MRUNowPlaying"]
                || [cn containsString:@"MaterialView"];
    if (!nameHit) return NO;
    CGRect f = v.frame;
    if (f.size.width < 60 || f.size.width > 540) return NO;
    if (f.size.height < 20 || f.size.height > 240) return NO;
    return YES;
}

// [Tweak.mm 行 8635-8637]
static BOOL diGainIsExact(UIView *v) {
    return diIsGainView(v) || diIsPlatter(v);
}

// [Tweak.mm 行 8638-8645]
static BOOL diGainInAperture(UIView *v) {
    Class ap = NSClassFromString(@"SBSystemApertureWindow");
    if (!ap || ![ap isSubclassOfClass:[UIWindow class]]) return NO;
    if ([v.window isKindOfClass:ap]) return YES;
    for (UIView *p = v.superview; p; p = p.superview)
        if ([p isKindOfClass:ap]) return YES;
    return NO;
}

// [Tweak.mm 行 8647-8664]
static BOOL diPlatterNearHost(UIView *v) {
    if (diGainInAperture(v)) return YES;
    if (!hostTable || !v.window) return NO;
    CGRect a = v.frame;
    for (UIView *h in hostTable) {
        if (!h.window || h.window != v.window) continue;
        CGRect b = h.frame;
        CGRect in = CGRectIntersection(a, b);
        if (CGRectIsEmpty(in)) continue;
        CGFloat ia = in.size.width * in.size.height;
        CGFloat ma = MIN(a.size.width * a.size.height, b.size.width * b.size.height);
        if (ma > 0 && ia / ma > 0.35) return YES;
    }
    return NO;
}

// [Tweak.mm 行 8666-8674]
static BOOL diInCCModule(UIView *v) {
    for (UIView *p = v.superview; p; p = p.superview) {
        NSString *cn = NSStringFromClass(p.class);
        if ([cn containsString:@"ContentModule"]) return YES;
    }
    return NO;
}

// [Tweak.mm 行 8676-8685]
static void diGainHideOne(UIView *v) {
    if (!v) return;
    NSNumber *orig = [gGainHidden() objectForKey:v];
    if (orig) {
        if (!v.hidden) v.hidden = YES;      /* 系统又把它显示了 → 再压回去 */
        return;
    }
    [gGainHidden() setObject:@(v.hidden) forKey:v];
    v.hidden = YES;
}

// [Tweak.mm 行 8686-8692]
static void diGainUnhide(UIView *v) {
    if (!v) return;
    NSNumber *orig = [gGainHidden() objectForKey:v];
    if (!orig) return;
    v.hidden = orig.boolValue;
    [gGainHidden() removeObjectForKey:v];
}

// [Tweak.mm 行 8694-8701]
static NSMutableArray<DIGainMapState *> *gGainRemoved(void) {
    static NSMutableArray *a; static dispatch_once_t once;
    dispatch_once(&once, ^{ a = [NSMutableArray array]; });
    return a;
}

// [Tweak.mm 行 8702-8712]
static void diGainRemovedRestore(DIGainMapState *s) {
    UIView *v = s.view, *parent = s.parent;
    [gGainRemoved() removeObjectIdenticalTo:s];
    if (!parent || v.superview || parent == v || [parent isDescendantOfView:v]) return;
    NSUInteger idx = MIN(s.index, parent.subviews.count);
    if (idx == 0) {
        UIView *first = parent.subviews.firstObject;
        if (first && first != v && [NSStringFromClass(first.class) hasPrefix:@"DI"]) idx = 1;
    }
    [parent insertSubview:v atIndex:idx];
}

// [Tweak.mm 行 8714-8723]
static void diGainPrune(void) {
    NSMutableArray<UIView *> *gone = [NSMutableArray array];
    for (UIView *k in gGainHidden()) if (!k.window) [gone addObject:k];
    for (UIView *k in gone) diGainUnhide(k);
    for (NSInteger i = (NSInteger)gGainRemoved().count - 1; i >= 0; i--) {
        DIGainMapState *s = gGainRemoved()[(NSUInteger)i];
        if (!s.parent || s.view.superview) [gGainRemoved() removeObjectAtIndex:(NSUInteger)i];
    }
}

// [Tweak.mm 行 8724-8729]
static void diGainUnhideAll(void) {
    NSMutableArray<UIView *> *keys = [NSMutableArray array];
    for (UIView *k in gGainHidden()) [keys addObject:k];
    for (UIView *k in keys) diGainUnhide(k);
    while (gGainRemoved().count) diGainRemovedRestore(gGainRemoved().lastObject);
}

// [Tweak.mm 行 8731-8736]
static void diGainUnhideInWindow(UIWindow *win) {
    if (!win) return;
    NSMutableArray<UIView *> *keys = [NSMutableArray array];
    for (UIView *k in gGainHidden()) if (k.window == win) [keys addObject:k];
    for (UIView *k in keys) diGainUnhide(k);
}

// [Tweak.mm 行 8738-8783]
static BOOL diWindowExpanded(UIWindow *win) {
    if (!win) return NO;
    static NSMapTable *cache; static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMapTable weakToStrongObjectsMapTable]; });
    NSNumber *hit = [cache objectForKey:win];
    if (hit) return hit.boolValue;
    BOOL expanded = NO;
    if (hostTable) {
        CGFloat maxH = 0;
        for (UIView *h in hostTable) {
            if (!h.window || h.window != win) continue;
            if (h.frame.size.height > maxH) maxH = h.frame.size.height;
        }
        if (maxH > 140) expanded = YES;
    }
    if (!expanded) {
        NSMutableArray<UIView *> *stk = [NSMutableArray arrayWithObject:win];
        int g = 0;
        while (stk.count && g++ < 500) {
            UIView *v = stk.firstObject; [stk removeObjectAtIndex:0];
            if (v != win && !v.hidden && v.alpha > 0.01) {
                NSString *cn = NSStringFromClass(v.class);
                CGSize fs = v.frame.size;
                if (fs.width >= 380 && fs.height >= 250 &&
                    (v.frame.origin.x != 0 || v.frame.origin.y != 0)) { expanded = YES; break; }
                if (fs.width >= 380 &&
                    ([cn containsString:@"ScenePresentationView"] ||
                     [cn containsString:@"SceneLayerHostContainerView"] ||
                     [cn containsString:@"ScenePresenterView"])) { expanded = YES; break; }
                if (fs.width >= 300 && fs.height >= 150 &&
                    [cn hasPrefix:@"DI"]) { expanded = YES; break; }
            }
            for (UIView *s2 in v.subviews) [stk addObject:s2];
        }
    }
    [cache setObject:@(expanded) forKey:win];
    return expanded;
}

// [Tweak.mm 行 8785-8791]
static void diPlatterRestoreInWindow(UIWindow *win) {
    if (!win || gGainBusy || ![NSThread isMainThread] || !diGainIsSB()) return;
    gGainBusy = YES;
    @try { diGainPrune(); diGainUnhideInWindow(win); }
    @finally { gGainBusy = NO; }
}

// [Tweak.mm 行 8793-8841]
static void diGainApply(UIView *view) {
    if (![NSThread isMainThread] || gGainBusy || !diGainIsSB()) return;
    if (!(hideBlackPillOn)) return;
    if (!diGainIsExact(view)) return;
    /* ---- ① 增益图: 照旧"记账 + 摘除"(它是被 HDR 链路单独采样的层, hidden 无效) ---- */
    if (diIsGainView(view)) {
        /* 3.1.70: 默认常开只针对灵动岛增益图，不扩大到其它 HDR 宿主。 */
        if (!diGainInAperture(view)) return;
        for (DIGainMapState *s in gGainRemoved()) if (s.view == view) return;
        UIView *parent = view.superview;
        if (!parent || !view.window) return;
        if (gGainRemoved().count >= 8) return;   /* 药丸上的增益图最多几个, 防跑飞 */
        NSUInteger idx = [parent.subviews indexOfObjectIdenticalTo:view];
        if (idx == NSNotFound) return;
        gGainBusy = YES;
        @try {
            DIGainMapState *s = [DIGainMapState new];
            s.view = view; s.parent = parent; s.index = idx;
            [gGainRemoved() addObject:s];
            [view removeFromSuperview];
            DLog(@"隐藏药丸: 摘除 _SBGainMapView (记账%lu)", (unsigned long)gGainRemoved().count);
        } @finally { gGainBusy = NO; }
        return;
    }
    /* ---- ② 内容衬底(platter): 只写 hidden, 一根手指都不碰视图树 ----
       3.0.19 的 now-playing 豁免继续保留: 3×2 / 4×2 卡片里的一切(传送栏、内容衬底、
       封面底座)一律不碰 —— 那是"按钮抖一下"的另一半来源。 */
    if (diInNowPlayingUI(view)) return;
    UIWindow *w = view.window;
    if (!w) return;
    if (diWindowExpanded(w)) return;        /* 展开态全部放过 */
    if (diInCCModule(view)) return;
    if (!diGainInAperture(view) && !diPlatterNearHost(view)) return;
    if (![gGainHidden() objectForKey:view] && gGainHidden().count >= kGainMax) return;
    gGainBusy = YES;
    @try {
        BOOL first = ([gGainHidden() objectForKey:view] == nil);
        diGainHideOne(view);
        if (first && gDIGainHitLogs < 8) {
            gDIGainHitLogs++;
            NSMutableString *chain = [NSMutableString string];
            for (UIView *p = view.superview; p && chain.length < 160; p = p.superview)
                [chain appendFormat:@"← %@", NSStringFromClass(p.class)];
            DLog(@"隐藏药丸: 隐藏 platter %@ %.0fx%.0f 父链%@ (记账%lu)",
                 NSStringFromClass(object_getClass(view)), view.bounds.size.width, view.bounds.size.height,
                 chain, (unsigned long)gGainHidden().count);
        }
    } @finally { gGainBusy = NO; }
}

// [Tweak.mm 行 8842-8847]
void diGainRestoreAll(void) {
    if (![NSThread isMainThread] || gGainBusy || !diGainIsSB()) return;
    gGainBusy = YES;
    @try { diGainPrune(); diGainUnhideAll(); }
    @finally { gGainBusy = NO; }
}

// [Tweak.mm 行 8849-8853]
static void diGainTriggerVisible(void) {
    /* no-op (保留符号: 上层调用点不动) */
}

// [Tweak.mm 行 8856-8881]
static void diDumpApertureTree(UIView *root) {
    if (!root) return;
    static CFAbsoluteTime last;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - last < 9.0) return;
    last = now;
    NSMutableArray<UIView *> *stk = [NSMutableArray arrayWithObject:root];
    NSMutableString *out = [NSMutableString string];
    int n = 0;
    while (stk.count && n < 24) {
        UIView *v = stk.firstObject; [stk removeObjectAtIndex:0];
        if (n && n % 8 == 0) {
            RLog(@"隐藏药丸: 视图树| %@", out);
            out = [NSMutableString string];
        }
        n++;
        [out appendFormat:@"%@ %@ a%.2f%@%@ | ",
         NSStringFromClass(v.class), NSStringFromCGRect(v.frame), (double)v.alpha,
         v.hidden ? @"H" : @"-", v.backgroundColor ? @"B" : @"-"];
        for (UIView *s in v.subviews) [stk addObject:s];
    }
    if (out.length) RLog(@"隐藏药丸: 视图树| %@", out);
}

// [Tweak.mm 行 8884-8943]
static void diGainScanAperture(void) {
    static BOOL scanning=NO;
    if(scanning)return;
    struct DIScanScope {BOOL *flag;DIScanScope(BOOL *f):flag(f){*flag=YES;}~DIScanScope(){*flag=NO;}} scope(&scanning);
    diPhase("scan");
    if (![NSThread isMainThread] || !(hideBlackPillOn)) return;
    /* 3.0.25(iOS17 首开卡死): 439 日志里首开那一串 [卡死] 阶段=scan, 一次扫描
       1205~1287 个节点, 而且同一秒里扫了好几遍(hook 装上一次、容器布局节流到了
       但别的路径还会直接调)。BFS 本身不贵, 但 24 个 platter 的 hidden 写回会逼
       控制中心面板重排 —— 首开那一秒所有初始化活都在主线程上排队, 叠加起来就是
       几秒的停摆。现在全局限频 1.5 秒; 拨开关的调用点置 gDIGainScanForce 立即跑。
       3.0.27: 注入后 10 秒内的非强制扫描直接跳过(441: 首装第一次必卡死注销,
       后面就正常 —— 首开那一波系统自己的初始化最重, 我们的扫描纯添乱),
       代价只是首装后头 10 秒黑药丸隐藏晚一点, 肉眼无感。 */
    {
        static CFAbsoluteTime firstCall = 0;
        CFAbsoluteTime now0 = CFAbsoluteTimeGetCurrent();
        if (firstCall == 0) firstCall = now0;
        if (!gDIGainScanForce && now0 - firstCall < 10.0) return;
    }
    {
        static CFAbsoluteTime lastScan = 0;
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (!gDIGainScanForce && now - lastScan < 1.5) return;
        gDIGainScanForce = NO;
        lastScan = now;
    }
    int gTotal = 0, hitG = 0, hitP = 0;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *win in ((UIWindowScene *)s).windows) {
            /* 2.8.38: 展开态窗口先救活已记账 platter, 再扫描(新层也不会被摘) */
            if (diWindowExpanded(win)) diPlatterRestoreInWindow(win);
            NSMutableArray<UIView *> *stk = [NSMutableArray arrayWithObject:win];
            int g = 0;
            while (stk.count && g++ < 600) {
                UIView *v = stk.firstObject; [stk removeObjectAtIndex:0];
                if (diIsGainView(v)) { diGainApply(v); hitG++; }
                else if (diIsPlatter(v)) { diGainApply(v); hitP++; }
                for (UIView *s2 in v.subviews) [stk addObject:s2];
            }
            gTotal += g;
        }
    }
    if (hitG || hitP) DLog(@"隐藏药丸: 主动扫描 %d 节点, 命中 增益图%d platter%d", gTotal, hitG, hitP);
    /* dump 仍只 dump 灵动岛窗口(紧凑态浅树, 展开态深树都可能被 portal 截断,
       真正的定位信息靠 platter 命中时的父链日志)。 */
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *win in ((UIWindowScene *)s).windows)
            if ([win isKindOfClass:NSClassFromString(@"SBSystemApertureWindow")]) { diDumpApertureTree(win); break; }
    }
}

// [Tweak.mm 行 8946-8946]
static void (*diOrigGainLayout)(id, SEL);

// [Tweak.mm 行 8947-8947]
static void (*diOrigGainDMW)(id, SEL);

// [Tweak.mm 行 8948-8951]
static void diGainLayoutHook(id self, SEL _cmd) {
    if (diOrigGainLayout) diOrigGainLayout(self, _cmd);
    diGainApply((UIView *)self);
}

// [Tweak.mm 行 8952-8955]
static void diGainDMWHook(id self, SEL _cmd) {
    if (diOrigGainDMW) diOrigGainDMW(self, _cmd);
    diGainApply((UIView *)self);
}

// [Tweak.mm 行 8957-8959]
static void (*diOrigPlatterLayout)(id, SEL);

// [Tweak.mm 行 8960-8960]
static void (*diOrigPlatterDMW)(id, SEL);

// [Tweak.mm 行 8961-8964]
static void diPlatterLayoutHook(id self, SEL _cmd) {
    if (diOrigPlatterLayout) diOrigPlatterLayout(self, _cmd);
    diGainApply((UIView *)self);
}

// [Tweak.mm 行 8965-8968]
static void diPlatterDMWHook(id self, SEL _cmd) {
    if (diOrigPlatterDMW) diOrigPlatterDMW(self, _cmd);
    diGainApply((UIView *)self);
}

// [Tweak.mm 行 8970-8973]
static void (*diOrigContLayout)(id, SEL);

// [Tweak.mm 行 8974-8974]
static void (*diOrigContDMW)(id, SEL);

// [Tweak.mm 行 8975-8991]
static void diContMaybeScan(UIView *self) {
    if(!NSThread.isMainThread || !(hideBlackPillOn) || gScreenOff328 || gLocked)return;
    static char pendingKey;
    if([objc_getAssociatedObject(self,&pendingKey) boolValue])return;
    objc_setAssociatedObject(self,&pendingKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.8*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        UIView *host=weak;if(!host)return;
        objc_setAssociatedObject(host,&pendingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if(!hideBlackPillOn || gScreenOff328 || gLocked || !host.window)return;
        CALayer *pl=(CALayer *)host.layer.presentationLayer;
        if(pl && (fabs(pl.bounds.size.width-host.bounds.size.width)>1 || fabs(pl.bounds.size.height-host.bounds.size.height)>1))return;
        static CFAbsoluteTime last=0;CFAbsoluteTime now=CFAbsoluteTimeGetCurrent();
        if(now-last<30)return;last=now;
        if(diWindowExpanded(host.window))diPlatterRestoreInWindow(host.window);else diGainScanAperture();
    });
}

// [Tweak.mm 行 8992-9003]
static void diContLayoutHook(id self, SEL _cmd) {
    if (diOrigContLayout) diOrigContLayout(self, _cmd);
    diContMaybeScan((UIView *)self);
    diDirectBackgroundHost324((UIView *)self);
    UIView *host=(UIView *)self;
    if(diIsIOS17Up() && diContainerVisiblyShown(host) && diIsNowPlayingHostCached(host)){
        CGSize size=host.bounds.size;BOOL playingPub=mrQueryOK?musicPlaying:AVAudioSession.sharedInstance.isOtherAudioPlaying;
        BOOL mini=size.height>=24 && size.height<=62 && size.width>=100 && size.width<=(playingPub?208.0:236.0) && size.width>size.height*1.55;
        BOOL expanded=size.height>=120 && size.height<=300 && size.width>=280 && size.width<=440;
        diPublishIslandState(size,mini,expanded);
    }
}

// [Tweak.mm 行 9004-9008]
static void diContDMWHook(id self, SEL _cmd) {
    if (diOrigContDMW) diOrigContDMW(self, _cmd);
    diContMaybeScan((UIView *)self);
    diDirectBackgroundHost324((UIView *)self);
}

// [Tweak.mm 行 9009-9097]
static void diGainInstallHook(void) {
    /* 2.8.33: 两类黑层各自一个 done 标志 —— 私有类加载有先后, 任一类晚到时
       下次调用继续尝试; 已装过的绝不重复装(重复 MSHookMessageEx 会叠加 hook)。
       2.8.34: 增至三类(增益图 / platter / 灵动岛容器)。 */
    static BOOL doneG = NO, doneP = NO, doneC = NO;
    SEL lay = @selector(layoutSubviews), dmw = @selector(didMoveToWindow);

    if (!doneG) {
        Class c = NSClassFromString(@"_SBGainMapView");
        /* 私有类可能加载较晚: 跳过 gain 继续尝试另两类(installKnownHosts 分阶段重试),
           不能整个 return —— 否则 platter/容器 hook 会被一起卡住。 */
        if (c) {
            IMP oL = NULL, oD = NULL;
            MSHookMessageEx(c, lay, (IMP)diGainLayoutHook, &oL);
        diOrigGainLayout = (void (*)(id, SEL))oL;
        /* didMoveToWindow: 仅本类覆写才 hook, 否则跳过(避免误动 UIView 全局实现);
           未覆写时靠 layoutSubviews + 开关切换的 layoutIfNeeded 兜底, 效果一致。 */
        BOOL own = NO;
        unsigned int cnt = 0;
        Method *list = class_copyMethodList(c, &cnt);
        if (list) {
            for (unsigned int i = 0; i < cnt; i++) if (method_getName(list[i]) == dmw) { own = YES; break; }
            free(list);
        }
        if (own) {
            MSHookMessageEx(c, dmw, (IMP)diGainDMWHook, &oD);
            diOrigGainDMW = (void (*)(id, SEL))oD;
        }
        doneG = YES;
        DLog(@"隐藏药丸: hook 就位 _SBGainMapView (layoutSubviews=%@ didMoveToWindow=%@)",
             oL ? @"是" : @"否", own ? @"是" : @"否(本类未覆写, 跳过)");
        /* 私有类可能到这时才加载(已有岛在屏): 装上立刻补扫一次, 不等下一次布局 */
        if (hideBlackPillOn) diGainScanAperture();
        }
    }

    /* 2.8.33: 再给 platter(MTMaterialView) 装 layoutSubviews/didMoveToWindow。
       展开态中间的暗色圆角背景(302 截图残留的黑圈)不是增益图, 是 MTMaterialView;
       rbp 原版只处理增益图, 这里用同一套"记账摘除"手法扩展到它。
       didMoveToWindow 同样只在本类覆写时才装。 */
    if (!doneP) {
        Class mc = NSClassFromString(@"MTMaterialView");
        if (mc) {
            IMP oL2 = NULL, oD2 = NULL;
            MSHookMessageEx(mc, lay, (IMP)diPlatterLayoutHook, &oL2);
            diOrigPlatterLayout = (void (*)(id, SEL))oL2;
            BOOL own2 = NO;
            unsigned int cnt2 = 0;
            Method *list2 = class_copyMethodList(mc, &cnt2);
            if (list2) {
                for (unsigned int i = 0; i < cnt2; i++) if (method_getName(list2[i]) == dmw) { own2 = YES; break; }
                free(list2);
            }
            if (own2) {
                MSHookMessageEx(mc, dmw, (IMP)diPlatterDMWHook, &oD2);
                diOrigPlatterDMW = (void (*)(id, SEL))oD2;
            }
            doneP = YES;
            DLog(@"隐藏药丸: hook 就位 MTMaterialView (layoutSubviews=%@ didMoveToWindow=%@)",
                 oL2 ? @"是" : @"否", own2 ? @"是" : @"否(本类未覆写, 跳过)");
        }
    }

    /* 2.8.34: 灵动岛容器布局 hook —— 303 实测 platter 不在 window BFS 可达子树,
       也不一定是 MTMaterialView 裸类, 类名清单+全窗口扫描才是可靠定位;
       容器 hook 负责"形态一切换立刻补扫", 周期扫描负责兜底。 */
    if (!doneC) {
        Class cc = NSClassFromString(@"SBSystemApertureContainerView");
        if (cc) {
            IMP oL3 = NULL, oD3 = NULL;
            MSHookMessageEx(cc, lay, (IMP)diContLayoutHook, &oL3);
            diOrigContLayout = (void (*)(id, SEL))oL3;
            BOOL own3 = NO;
            unsigned int cnt3 = 0;
            Method *list3 = class_copyMethodList(cc, &cnt3);
            if (list3) {
                for (unsigned int i = 0; i < cnt3; i++) if (method_getName(list3[i]) == dmw) { own3 = YES; break; }
                free(list3);
            }
            if (own3) {
                MSHookMessageEx(cc, dmw, (IMP)diContDMWHook, &oD3);
                diOrigContDMW = (void (*)(id, SEL))oD3;
            }
            doneC = YES;
            DLog(@"隐藏药丸: hook 就位 SBSystemApertureContainerView (layoutSubviews=%@ didMoveToWindow=%@)",
                 oL3 ? @"是" : @"否", own3 ? @"是" : @"否(本类未覆写, 跳过)");
        }
    }
}

// [Tweak.mm 行 10752-10752]
static void diStylePlatter(UIView *platter);   /* 定义在后面 */

// [Tweak.mm 行 10755-10766]
static BOOL diIsNoticeOrPlayerView(NSString *cn) {
    static NSArray *keys = nil;
    if (!keys) keys = @[@"NCNotificationShortLookView", @"NCNotificationListCell",
                        @"NCNotificationListView", @"NCNotificationSummaryPlatterContainingView",
                        @"SBLockScreenNowPlayingView", @"NCNowPlayingView",
                        @"NPNowPlayingView", @"MTNowPlayingView", @"CSNotificationViewController",
                        @"CSAdjunctItemView"];   /* 2.2.30: 锁屏播放器宿主(Vide 源码确认) */
    for (NSString *k in keys) if ([cn isEqualToString:k]) return YES;
    return [cn containsString:@"NowPlaying"] || [cn containsString:@"AdjunctItem"]
        /* 2.8.10: iOS16+ 媒体控制底板(锁屏播放器背景), 不加它播放器永远吃不到样式 */
        || [cn containsString:@"MediaControlsBackground"] || [cn containsString:@"ControlsBackgroundView"];
}

// [Tweak.mm 行 11865-11881]
static UIView *diFindPlatter(UIView *v) {
    NSString *cn = NSStringFromClass(v.class);
    if ([cn containsString:@"PlatterView"] || [cn isEqualToString:@"PLPlatterView"]
        || [cn isEqualToString:@"backgroundMaterialView"]
        || [cn containsString:@"MediaControlsBackground"]     /* 2.8.10: iOS16+ 播放器底板 */
        || [cn containsString:@"ControlsBackgroundView"]
        || [cn containsString:@"MRUNowPlaying"]) return v;
    for (UIView *sub in v.subviews) {
        UIView *r = diFindPlatter(sub);
        if (r) return r;
    }
    /* 2.8.10: 播放器宿主(CSAdjunctItemView 等)内部没有 Platter 层 ——
       它自己就是视觉卡片, 兜底返回自己, 否则发光/样式在播放器上永远挂不上。 */
    if (([cn containsString:@"AdjunctItem"] || [cn containsString:@"NowPlaying"])
        && v.bounds.size.width > 100 && v.bounds.size.height > 60) return v;
    return nil;
}

// [Tweak.mm 行 11899-11917]
@interface DINeonRing : UIView
@property (nonatomic, strong) CAGradientLayer *grad;

// [Tweak.mm 行 11922-11946]
@end

@implementation DINeonRing
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];
        _grad = [CAGradientLayer layer];
        _grad.startPoint = CGPointMake(0, 0);
        _grad.endPoint = CGPointMake(1, 1);
        _grad.type = kCAGradientLayerAxial;

        _maskOuter = [CAShapeLayer layer];
        _maskOuter.fillColor = [UIColor blackColor].CGColor;
        _maskOuter.fillRule = kCAFillRuleEvenOdd;
        _maskInner = [CAShapeLayer layer];
        _maskInner.fillColor = [UIColor blackColor].CGColor;
        _maskInner.fillRule = kCAFillRuleEvenOdd;
        [_maskOuter addSublayer:_maskInner];
        _grad.mask = _maskOuter;

        [self.layer addSublayer:_grad];
    }
    return self;
}

// [Tweak.mm 行 11979-12016]
@end


/* ===== 2.2.58: 边框 + 阴影统一用「独立轮廓层」—— 照抄 MrShi 的手法 =====

   反汇编 MrShi 的 prefs 二进制, 它的参数是:
       borderwidth   / bordercolor     外框(岛外轮廓) 宽度 / 颜色
       innerwidth    / innercolor      内框(贴卡片)    宽度 / 颜色
       borderscale                     外框相对缩放
       ntshadowwidth / ntshadowcolor   阴影半径 / 颜色
   UI 文案原文:「灵动岛外框」「自定义灵动岛外框」「外框宽度」「外框颜色」
              「灵动岛内框」「增加内框宽度」「内框宽度」「内框颜色」
              「自定通知阴影」「阴影半径」「阴影颜色」

   **关键手法**: 它不往系统视图的 layer 上直接设 border —— 因为
   系统卡片的 geometry 有两套坐标系(platter 275x76 vs 内容层 275x80 @0,26),
   直接设 border 时 borderWidth 用 platter 的 bounds, 圆角却要取内容层的,
   两边对不上 → 边框直角 / 阴影错位(140/141 连续两版的问题就出在这里)。

   MrShi 的做法是: **自己建一个 CAShapeLayer 当"轮廓层"**,
   路径 = 卡片真实 frame 的圆角矩形(自己算, 唯一一套几何),
   然后这个轮廓层同时承担 border 和 shadow。这样:
     · 圆角、位置、尺寸全部来自同一条 path → 不可能错位
     · 阴影用同一个 path 当 shadowPath → 从边框外沿均匀向外散开
     · 轮廓层只画线(fillColor = clear), 不遮挡背景和内容 */

@interface DIContourLayer : CAShapeLayer
@end
@implementation DIContourLayer
- (instancetype)init {
    if ((self = [super init])) {
        self.fillColor = UIColor.clearColor.CGColor;
        self.masksToBounds = NO;
        self.allowsGroupOpacity = NO;
        self.contentsScale = UIScreen.mainScreen.scale;
    }
    return self;
}

// [Tweak.mm 行 12099-12099]
static NSString *diLastCornerSource(void) { return gCornerSrc ?: @"none"; }

// [Tweak.mm 行 12102-12193]
static CGRect diSystemCardRect(UIView *platter, CGFloat *outR) {
    if (!platter) { if (outR) *outR = 0; return CGRectZero; }

    CALayer *bestL = nil;
    CGRect bestRect = CGRectZero;
    CGFloat bestR = 0;
    int bestScore = -1;

    /* BFS 遍历最多 120 层 */
    NSMutableArray<CALayer *> *q = [NSMutableArray arrayWithObject:platter.layer];
    int guard = 0;
    while (q.count && guard++ < 400) {
        CALayer *l = q.firstObject; [q removeObjectAtIndex:0];
        CGRect b = l.bounds;
        CGFloat r = l.cornerRadius;
        /* 2.8.11: transform 等比缩放的层(播放器场景宿主), bounds 是缩放前的原始值,
           圆角/尺寸/面积统一按视觉值算, 否则打分和有效判定都会按 401 宽来 */
        CGFloat vs = l.transform.m11;
        if (vs < 0.01f || vs > 100.0f) vs = 1.0f;
        CGFloat h = b.size.height * vs, w = b.size.width * vs;
        CGFloat maxR = h * 0.5;
        NSString *cn = NSStringFromClass([l class]);
        BOOL isMask = (l.mask != nil);

        /* 圆角层的判定: 必须真的有尺寸、且圆角有效(0 < r <= 半高*1.05) */
        CGFloat effR = r * vs;
        if (isMask && l.mask.cornerRadius * vs > effR) effR = l.mask.cornerRadius * vs;
        BOOL valid = (w > 60 && h > 16 && effR > 0.5 && effR <= maxR * 1.05);

        if (valid) {
            int score = 0;
            /* 1) 系统底板: 圆角就写在这层, 最可信 */
            if ([cn containsString:@"MaterialView"] || [cn containsString:@"BackgroundView"]
                || [cn containsString:@"VisualEffect"]) score = 100;
            /* 2) 带 mask 裁剪的层: mask 圆角 = 视觉圆角 */
            else if (isMask) score = 80;
            /* 3) 普通圆角层: 取圆角最大的那个 */
            else score = 50 + (int)(effR);

            /* 面积越大越接近"整张卡片" */
            if (score >= bestScore) {
                if (score >= 100) gCornerSrc = [NSString stringWithFormat:@"%@", cn];
                else if (isMask) gCornerSrc = @"mask";
                else gCornerSrc = [NSString stringWithFormat:@"r%@", cn];
                /* 同分时取面积大的 */
                if (score > bestScore
                    || (score == bestScore && w * h > bestRect.size.width * bestRect.size.height)) {
                    bestScore = score;
                    bestL = l;
                    bestRect = b;
                    bestR = effR;
                }
            }
        }
        for (CALayer *sub in l.sublayers) [q addObject:sub];
    }

    if (!bestL || bestRect.size.width < 60) {
        gCornerSrc = @"fallback";
        /* 一层都没读到 → 退回旧策略(胶囊), 至少不会越界 */
        UIView *face = diBorderFace(platter);
        if (face) {
            CGRect f = [platter convertRect:face.bounds fromView:face];
            CGFloat maxR = f.size.height * 0.5;
            CGFloat r = face.layer.cornerRadius;
            if (r < 1 || r > maxR) r = maxR;
            if (outR) *outR = r;
            return f;
        }
        CGRect bb = platter.bounds;
        if (outR) *outR = bb.size.height * 0.5;
        return bb;
    }

    /* 把这一层在窗口里的矩形换算回 platter 坐标系:
       用 layer 的绝对位置差算, 避免 convertRect 多层套娃。
       2.8.11: 播放器的场景宿主(_UIScenePresentationView)是 transform 等比缩放来
       适配自定义宽度的, bounds 还是原始的 401 —— 直接拿 bounds 画 shadowPath
       会按 401 散光, 而视觉卡片只有 340, 左右各溢 30pt(截图那种大幅外溢)。
       这里统一乘上 transform 的视觉缩放, 拿到真实视觉矩形。 */
    CGPoint p0 = [bestL convertPoint:CGPointZero toLayer:platter.layer];
    CGFloat vscale = bestL.transform.m11;   /* 均匀缩放时 m11 == m22 */
    if (vscale < 0.01f || vscale > 100.0f) vscale = 1.0f;
    CGRect rect = CGRectMake(p0.x, p0.y, bestRect.size.width * vscale, bestRect.size.height * vscale);

    /* 圆角夹到半高, 绝不超过, 否则 border 内轮廓会分叉出双线 */
    CGFloat maxR2 = rect.size.height * 0.5;
    if (bestR > maxR2) bestR = maxR2;
    if (bestR < 0.5) bestR = maxR2;
    if (outR) *outR = bestR;
    return rect;
}

// [Tweak.mm 行 12197-12214]
@interface DIEdgeOverlay : UIView
@property (nonatomic, strong) CAShapeLayer *glow;

// [Tweak.mm 行 12217-12240]
@end

@implementation DIEdgeOverlay
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = UIColor.clearColor;
        self.clipsToBounds = NO;
        self.layer.masksToBounds = NO;
        _glow = [CAShapeLayer layer];
        _glow.fillColor = UIColor.clearColor.CGColor;
        _glow.lineCap = kCALineCapRound;
        [self.layer addSublayer:_glow];
        _ring = [CAShapeLayer layer];
        _ring.fillColor = UIColor.clearColor.CGColor;
        _ring.lineCap = kCALineCapRound;
        [self.layer addSublayer:_ring];
        _comet = [CAShapeLayer layer];
        _comet.fillColor = UIColor.clearColor.CGColor;
        _comet.lineCap = kCALineCapRound;
        [self.layer addSublayer:_comet];
    }
    return self;
}

// [Tweak.mm 行 12382-12405]
static void diEdgeGeometry(UIView *edge, UIView *island) {
    if (!edge || !island) return;
    UIView *win = island.window;
    if (!win || edge.superview != win) return;
    CGRect rect = [island convertRect:island.bounds toView:win];
    if (rect.size.width < 8 || rect.size.height < 8) return;

    CGFloat pad = MAX(5.0, smallEdgeW * 2.0);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    CGRect box = CGRectInset(rect, -pad, -pad);
    edge.bounds = CGRectMake(0, 0, box.size.width, box.size.height);
    edge.center = CGPointMake(CGRectGetMidX(box), CGRectGetMidY(box));

    DIEdgeOverlay *ov = [edge isKindOfClass:DIEdgeOverlay.class] ? (DIEdgeOverlay *)edge : nil;
    if (ov) {
        CGRect local = CGRectMake(pad, pad, rect.size.width, rect.size.height);
        CGFloat cr = local.size.height * 0.5;   /* 胶囊, 跟随岛高自适应 */
        UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:local cornerRadius:cr];
        CGFloat lw = smallEdgeW;
        if (lw < 1) lw = 1;
        [ov applyWidth:lw path:p.CGPath];
    }
    [CATransaction commit];
}

// [Tweak.mm 行 12503-12509]
static NSString *diColorHex(UIColor *c) {
    if (!c) return @"-";
    CGFloat r, g, b, a;
    if (![c getRed:&r green:&g blue:&b alpha:&a]) return @"-";
    return [NSString stringWithFormat:@"%02X%02X%02X",
            (int)(r * 255 + 0.5), (int)(g * 255 + 0.5), (int)(b * 255 + 0.5)];
}

// [Tweak.mm 行 12512-12522]
static void diAddBdCycleTo(CALayer *l, NSArray<UIColor *> *cols) {
    if (!l || l.borderWidth <= 0 || cols.count < 2) return;
    if ([l animationForKey:@"diBdCycle"]) return;
    CAKeyframeAnimation *a = diShadowCycle(cols, 1.6);
    if (a) { a.keyPath = @"borderColor"; [l addAnimation:a forKey:@"diBdCycle"]; }
}

// [Tweak.mm 行 12524-12547]
static void diEnsureBreathAnim(UIView *platter, UIView *face) {
    if (!platter || !platter.layer) return;
    CALayer *FL = platter.layer;
    CALayer *FLf = (face.layer ?: FL);
    /* 2.9.20: 362 反馈"发光会呼吸了, 边框还是不会"。
       边框实际是画在两层上的(底包 platter.layer + 内衬 face.layer), 之前只补了
       face 那一层, 而真正外露、看得见的那条线常常在 platter.layer 上 —— 系统重建
       卡片时它上面的动画丢了没人补, 就永远停在第一个颜色。
       两层都补: 谁画着边框(borderWidth>0)就给谁挂动画, 同一轮挂相位也对得上。 */
    if (lkBdOn && lkBdW > 0) {
        NSArray<UIColor *> *bcols = lkBdColors.count ? lkBdColors
                                   : (lkBdColor ? @[lkBdColor] : @[]);
        diAddBdCycleTo(FL, bcols);
        if (FLf != FL) diAddBdCycleTo(FLf, bcols);
    }
    if (lkGlowOn && lkGlowR > 0 && lkGlowColors.count >= 2 && ![FL animationForKey:@"diBreathC"]) {
        CAKeyframeAnimation *a = diShadowCycle(lkGlowColors, 1.6);
        if (a) { [FL addAnimation:a forKey:@"diBreathC"]; }
    }
    if (lkShOn && lkShR > 0 && lkShColors.count >= 2 && ![FL animationForKey:@"diBreathC"]) {
        CAKeyframeAnimation *a = diShadowCycle(lkShColors, 1.6);
        if (a) { [FL addAnimation:a forKey:@"diBreathC"]; }
    }
}

// [Tweak.mm 行 12551-12560]
static char kDIStyleMark;   /* 我们染过这个 platter (NSNumber YES) */

// [Tweak.mm 行 12561-12561]
static char kDIStyleOrig;   /* 染色前的层属性快照 (NSDictionary) */

// [Tweak.mm 行 12562-12562]
static char kDIStyleSig;    /* 取代原函数内 static kStyleSig —— 还原时要能作废 */

// [Tweak.mm 行 12563-12563]
static NSHashTable *gDIStyled;   /* 3.0.70: 弱表 —— 只登记"被我们染过"的对象, 供误染巡检 */

// [Tweak.mm 行 12565-12581]
static NSDictionary *diLayerSnap(CALayer *l) {
    if (!l) return @{};
    UIColor *bc = l.borderColor ? [UIColor colorWithCGColor:l.borderColor] : nil;
    UIColor *sc = l.shadowColor ? [UIColor colorWithCGColor:l.shadowColor] : nil;
    return @{
        @"bw": @(l.borderWidth),
        @"bc": bc ?: NSNull.null,
        @"so": @(l.shadowOpacity),
        @"sr": @(l.shadowRadius),
        @"sc": sc ?: NSNull.null,
        @"off": [NSValue valueWithCGSize:l.shadowOffset],
        @"cr": @(l.cornerRadius),
        @"mtb": @(l.masksToBounds),
        @"ago": @(l.allowsGroupOpacity),
        @"sp": @(l.shadowPath != NULL),
    };
}

// [Tweak.mm 行 12583-12599]
static void diLayerRestore(CALayer *l, NSDictionary *d) {
    if (!l || ![d isKindOfClass:NSDictionary.class] || !d.count) return;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    l.borderWidth = [d[@"bw"] doubleValue];
    id bc = d[@"bc"];
    l.borderColor = [bc isKindOfClass:UIColor.class] ? [(UIColor *)bc CGColor] : NULL;
    l.shadowOpacity = [d[@"so"] floatValue];
    l.shadowRadius = [d[@"sr"] doubleValue];
    id sc = d[@"sc"];
    l.shadowColor = [sc isKindOfClass:UIColor.class] ? [(UIColor *)sc CGColor] : NULL;
    l.shadowOffset = [d[@"off"] CGSizeValue];
    l.cornerRadius = [d[@"cr"] doubleValue];
    l.masksToBounds = [d[@"mtb"] boolValue];
    l.allowsGroupOpacity = [d[@"ago"] boolValue];
    if (![d[@"sp"] boolValue]) l.shadowPath = NULL;   /* 原本没有 path 才清, 有就留系统的 */
    [CATransaction commit];
}

// [Tweak.mm 行 12601-12611]
static void diStyleMark(UIView *p) {
    if (!p || objc_getAssociatedObject(p, &kDIStyleMark)) return;
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"pl"] = diLayerSnap(p.layer);
    UIView *face = diBorderFace(p);
    if (face && face != p) d[@"face"] = diLayerSnap(face.layer);
    objc_setAssociatedObject(p, &kDIStyleOrig, d, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(p, &kDIStyleMark, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!gDIStyled) gDIStyled = [NSHashTable weakObjectsHashTable];
    [gDIStyled addObject:p];
}

// [Tweak.mm 行 12613-12633]
static void diUnstylePlatter(UIView *platter) {
    if (!platter || !objc_getAssociatedObject(platter, &kDIStyleMark)) return;
    NSDictionary *d = objc_getAssociatedObject(platter, &kDIStyleOrig);
    CALayer *FL = platter.layer;
    for (NSString *k in @[@"diBdCycle", @"diBreath", @"diBreathC"])
        [FL removeAnimationForKey:k];
    diLayerRestore(FL, d[@"pl"]);
    UIView *face = diBorderFace(platter);
    if (face && face != platter) {
        [face.layer removeAnimationForKey:@"diBdCycle"];
        [face.layer removeAnimationForKey:@"diBreathC"];
        diLayerRestore(face.layer, d[@"face"]);
    }
    objc_setAssociatedObject(platter, &kDIStyleMark, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(platter, &kDIStyleOrig, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(platter, &kDIStyleSig, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(FL, &kBdSig, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(FL, &kGlowSig, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [gDIStyled removeObject:platter];
    DLog(@"样式还原: %@ 不在锁屏, 已清边框/发光", NSStringFromClass(platter.class));
}

// [Tweak.mm 行 12635-12896]
static void diStylePlatter(UIView *platter) {
    if (!platter) return;
    /* 3.0.70: 只锁屏。Dock 背景 / 图标长按菜单 / 桌面卡片一律还原, 一步都不写。 */
    if (!diInLockScreen(platter)) { diUnstylePlatter(platter); return; }
    diStyleMark(platter);
    /* 2.5.3: 2.3.2 的媒体卡跳过已移除(恢复原版 2.3.0)。 */

    [CATransaction begin]; [CATransaction setDisableActions:YES];

    /* 边框矩形 = **视觉卡片(face)** 在 platter 坐标系里的实际矩形;
       圆角 = face 自己的 cornerRadius(夹到半高), 跟随自定义宽高自适应。 */
    CGFloat br = 0;
    CGRect brect = diSystemCardRect(platter, &br);
    /* 2.8.39/2.8.40: 无效卡片帧不画(合并两类"先错后改"):
       ① 新 platter 前几帧子层还没布局好, diSystemCardRect 只能退回
          platter.bounds 猜圆角(来源=fallback) —— 画了等真卡片层量到又要改,
          用户看到"发光闪一下再适应"(308);
       ② 注销后第一次进锁屏, 系统给卡片内部形变层做入场动画, 过渡帧的
          bounds 是缩放前的原始值 —— 309 日志实锤: platter 301x106 时量到
          "卡片 401x167 / 401x142"(比视觉卡片宽 100pt), shadowPath 按它画,
          光晕从卡片两侧外溢一大团, 就是"第一次进锁屏发光外溢"(309 视频)。
       校验: 卡片宽超过 platter 宽 1.2 倍(+4pt 容差)、高超过 1.5 倍(+8pt)、
       或宽度 < 40, 判无效帧 → 跳过本次配置等稳定; 1.5s 兜底放行
       (保证最终一定生效, 不会永远不画)。 */
    {
        CGFloat pw0 = platter.bounds.size.width, ph0 = platter.bounds.size.height;
        BOOL invalidFrame = [diLastCornerSource() isEqualToString:@"fallback"]
            || brect.size.width > pw0 * 1.2 + 4
            || brect.size.height > ph0 * 1.5 + 8
            || brect.size.width < 40;
        static char kFaceWaitT;
        if (invalidFrame) {
            NSNumber *t0 = objc_getAssociatedObject(platter, &kFaceWaitT);
            if (!t0) {
                objc_setAssociatedObject(platter, &kFaceWaitT, @(CFAbsoluteTimeGetCurrent()),
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [CATransaction commit];
                return;
            }
            if (CFAbsoluteTimeGetCurrent() - t0.doubleValue < 1.5) {
                [CATransaction commit];
                return;
            }
        } else {
            objc_setAssociatedObject(platter, &kFaceWaitT, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    /* 2.8.39: 整块配置签名早退 —— 0.5s 自愈 tick 反复重入本函数, 原来每 tick
       都重写 shadow/border/path(层属性反复赋值会触发隐式动画, 观感就是微闪)。
       签名含三个开关 + 色表(含单色, 306 的"颜色切换无效"不能复发) + 边框宽 +
       发光/阴影半径 + 卡片矩形圆角, 全同才跳过。 */
    {
        /* 3.0.70: 签名 key 提到文件作用域(kDIStyleSig) —— 还原函数要能作废它,
           否则 Dock/长按被还原后再进锁屏, 签名相同会一路早退, 样式永远不回来。 */
        NSMutableString *cs = [NSMutableString string];
        for (UIColor *c in lkBdColors)  [cs appendFormat:@"%@,", diColorHex(c)];
        if (lkBdColor)  [cs appendFormat:@"#%@", diColorHex(lkBdColor)];
        [cs appendString:@"|"];
        for (UIColor *c in lkShColors)  [cs appendFormat:@"%@,", diColorHex(c)];
        if (lkShColor)  [cs appendFormat:@"#%@", diColorHex(lkShColor)];
        [cs appendString:@"|"];
        for (UIColor *c in lkGlowColors) [cs appendFormat:@"%@,", diColorHex(c)];
        if (lkGlowColor) [cs appendFormat:@"#%@", diColorHex(lkGlowColor)];
        NSString *sig = [NSString stringWithFormat:@"%d|%d|%d|%.1f|%.1f|%.1f|%.0f,%.0f,%.0f,%.0f r%.0f|%@",
                         lkBdOn, lkShOn, lkGlowOn, lkBdW, lkShR, lkGlowR,
                         brect.origin.x, brect.origin.y, brect.size.width, brect.size.height, br, cs];
        NSString *prev = objc_getAssociatedObject(platter, &kDIStyleSig);
        if ([sig isEqualToString:prev]) {
            diEnsureBreathAnim(platter, diBorderFace(platter));   /* 2.9.19: 动画丢了就补 */
            [CATransaction commit]; return;
        }
        objc_setAssociatedObject(platter, &kDIStyleSig, sig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    static char kLastLog;
    {
        NSString *key = [NSString stringWithFormat:@"%.0fx%.0f@%.0f,%.0f r%.0f",
                         brect.size.width, brect.size.height,
                         brect.origin.x, brect.origin.y, br];
        NSString *prev = objc_getAssociatedObject(platter, &kLastLog);
        if (!prev || ![prev isEqualToString:key]) {
            objc_setAssociatedObject(platter, &kLastLog, key, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            DLog(@"卡片轮廓: platter %.0fx%.0f | 卡片 %.0fx%.0f @%.0f,%.0f 圆角 %.1f (来源:%@)",
                 platter.bounds.size.width, platter.bounds.size.height,
                 brect.size.width, brect.size.height,
                 brect.origin.x, brect.origin.y, br, diLastCornerSource());
        }
    }

    /* ===== 2.2.66: 边框/阴影仍然画在 platter.layer 上(2.2.59 的位置, 阴影正常),
       但矩形和圆角改成跟随**视觉卡片(face)**。

       为什么必须跟 face 而不是 platter.bounds:
         用了自定义宽度后 platter 的高度/位置常和实际卡片不一致
         (151 日志: platter 301x110 / 301x76 与卡片视觉高度对不上),
         拿 platter.bounds 画 → 边框要么套在外面一大圈(显得"大"),
         要么因为半高变大而显得"直角"。以 face 为准才能严丝合缝。 */
    UIView *faceView0 = diBorderFace(platter);
    CALayer *FL = platter.layer;

    if (lkBdOn && lkBdW > 0) {
        /* 2.8.36: 呼吸签名早退 —— 每秒自愈 tick 都会重入本块, 原来无条件
           remove+add 等于不停重启呼吸动画, 观感就是永远停在第一个颜色
           (305 实证"呼吸无效"; 与 2.8.9 发光修的是一模一样的坑)。
           色表没变且动画还在 → 整块跳过(含 remove); 变了/没加过才重画。 */
        NSString *bsig = lkBdColors.count >= 2 ? [lkBdColors componentsJoinedByString:@","] : nil;
        NSString *bsigPrev = objc_getAssociatedObject(FL, &kBdSig);
        if (!(bsig && [bsig isEqualToString:bsigPrev] && [FL animationForKey:@"diBdCycle"])) {
        FL.cornerRadius = br;
        FL.masksToBounds = NO;
        FL.borderWidth = lkBdW;
        NSArray<UIColor *> *bcols = lkBdColors.count ? lkBdColors
                                 : (lkBdColor ? @[lkBdColor] : @[]);
        [FL removeAnimationForKey:@"diBdCycle"];
        if (bcols.count) {
            UIColor *c0 = bcols.firstObject;
            CGFloat rr=0, gg=0, bb=0, aa=1;
            if ([c0 getRed:&rr green:&gg blue:&bb alpha:&aa])
                c0 = [UIColor colorWithRed:rr green:gg blue:bb alpha:1.0];   /* 不透明 */
            FL.borderColor = c0.CGColor;
            if (bcols.count >= 2) {
                CAKeyframeAnimation *bc = diShadowCycle(bcols, 1.6);
                if (bc) { bc.keyPath = @"borderColor"; [FL addAnimation:bc forKey:@"diBdCycle"]; }
            }
        }
        /* 边框如果和 platter.bounds 不完全重合, 必须在 face 上再补一圈内衬,
           否则 platter 比卡片大时边框会悬在卡片外。这里用 face 自身的 border,
           宽度/颜色与主线一致, 这样两层完全重合, 视觉上就一条线。 */
        if (faceView0 && !CGRectEqualToRect(brect, platter.bounds)) {
            CALayer *FLf = faceView0.layer;
            FLf.cornerRadius = br;
            FLf.masksToBounds = NO;
            FLf.borderWidth = lkBdW;
            FLf.borderColor = FL.borderColor;
            [FLf removeAnimationForKey:@"diBdCycle"];
            if (bcols.count >= 2) {
                CAKeyframeAnimation *bc2 = diShadowCycle(bcols, 1.6);
                if (bc2) { bc2.keyPath = @"borderColor"; [FLf addAnimation:bc2 forKey:@"diBdCycle"]; }
            }
        }
        objc_setAssociatedObject(FL, &kBdSig, bsig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }   /* 2.8.36: 签名早退闭合 */
    } else {
        FL.borderWidth = 0;
        [FL removeAnimationForKey:@"diBdCycle"];
        if (faceView0) { faceView0.layer.borderWidth = 0;
                         [faceView0.layer removeAnimationForKey:@"diBdCycle"]; }
    }

    if (lkShOn && lkShR > 0) {
        /* 阴影: opacity 1.0 / offset (0,0) / radius 用户值直传 (2.2.59 的口径),
           shadowPath 用视觉卡片的圆角矩形 —— 这样阴影正好从卡片边缘散出去。 */
        UIColor *sc = lkShColor ?: [UIColor colorWithRed:0.71 green:0.44 blue:0.89 alpha:1.0];
        CGFloat sr=0, sg=0, sb=0, sa=1;
        if ([sc getRed:&sr green:&sg blue:&sb alpha:&sa])
            sc = [UIColor colorWithRed:sr green:sg blue:sb alpha:1.0];
        FL.shadowColor = sc.CGColor;
        FL.shadowRadius = lkShR;
        FL.shadowOpacity = 1.0f;
        FL.shadowOffset = CGSizeZero;
        FL.masksToBounds = NO;
        FL.allowsGroupOpacity = NO;
        FL.shadowPath = [UIBezierPath bezierPathWithRoundedRect:brect cornerRadius:br].CGPath;
        [FL removeAnimationForKey:@"diBreath"];
        [FL removeAnimationForKey:@"diBreathC"];
        if (lkShColors.count >= 2) {
            CAKeyframeAnimation *ca = diShadowCycle(lkShColors, 1.6);
            if (ca) { ca.keyPath = @"shadowColor"; [FL addAnimation:ca forKey:@"diBreathC"]; }
        }
    } else if (lkGlowOn && lkGlowR > 0) {
        /* 2.8.8: 发光。CALayer 的 shadow 机制本身就是"从 shape 边缘向外"的柔和光晕,
           把发光色设成不透明 + offset(0,0) + shadowRadius=用户值, 就是标准外发光;
           shadowPath 用视觉卡片的圆角矩形, 光正好从卡片边缘散出, 不会溢出到整块 platter。
           多色时复用 diShadowCycle(呼吸式: 每色停留一段再缓入缓出过渡, 不生硬)。
           2.8.9 修两个问题:
             ① 外溢 —— shadowPath 无效(face 量不到)时退回 platter.bounds,
                绝不让 shadow 在无 path 状态下沿图层内容轮廓乱扩散;
             ② 呼吸不动 —— 动画只加一次(色表签名没变就不重启),
                否则每秒的自愈 tick 反复 remove+add 等于不停重启呼吸。 */
        UIColor *gc = lkGlowColor ?: [UIColor colorWithRed:0.0 green:0.68 blue:0.96 alpha:1.0];
        CGFloat gr=0, gg=0, gb=0, ga=1;
        if ([gc getRed:&gr green:&gg blue:&gb alpha:&ga])
            gc = [UIColor colorWithRed:gr green:gg blue:gb alpha:1.0];   /* 不透明 */
        CGRect gpathRect = brect;
        if (gpathRect.size.width < 20 || gpathRect.size.height < 20)
            gpathRect = platter.bounds;   /* ①: path 兜底, 防止光晕失控外溢 */
        FL.shadowColor = gc.CGColor;
        FL.shadowRadius = lkGlowR;
        FL.shadowOpacity = 0.92f;         /* ①: 不满不透明, 光晕柔和一点不外溢发闷 */
        FL.shadowOffset = CGSizeZero;
        FL.masksToBounds = NO;
        FL.allowsGroupOpacity = NO;
        FL.shadowPath = [UIBezierPath bezierPathWithRoundedRect:gpathRect cornerRadius:br].CGPath;
        /* ②: 呼吸动画只在"没加过"或"色表变了"时才 add —— 每秒 remove+add 会
           把动画不断重启, 观感就是永远停在第一个颜色。 */
        NSString *gsig = lkGlowColors.count >= 2 ? [lkGlowColors componentsJoinedByString:@","] : nil;
        NSString *gsigPrev = objc_getAssociatedObject(FL, &kGlowSig);
        if (gsig) {
            if (![FL animationForKey:@"diBreathC"] || ![gsig isEqualToString:gsigPrev]) {
                [FL removeAnimationForKey:@"diBreathC"];
                CAKeyframeAnimation *ca = diShadowCycle(lkGlowColors, 1.6);
                if (ca) { ca.keyPath = @"shadowColor"; [FL addAnimation:ca forKey:@"diBreathC"]; }
                objc_setAssociatedObject(FL, &kGlowSig, gsig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        } else {
            [FL removeAnimationForKey:@"diBreathC"];
            objc_setAssociatedObject(FL, &kGlowSig, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    } else {
        FL.shadowOpacity = 0;
        FL.shadowRadius = 0;
        FL.shadowPath = nil;
        [FL removeAnimationForKey:@"diBreath"];
        [FL removeAnimationForKey:@"diBreathC"];
        objc_setAssociatedObject(FL, &kGlowSig, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    /* DIContourLayer 子层不再使用, 清掉 */
    {
        DIContourLayer *oldC = objc_getAssociatedObject(platter, &kDiContour);
        if (oldC) { [oldC removeFromSuperlayer];
                    objc_setAssociatedObject(platter, &kDiContour, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    }

    [CATransaction commit];

    /* 旧背板 / 旧投影层 / 旧自绘环, 一律清掉(它们就是"多出来的一圈") */
    UIView *oldB = objc_getAssociatedObject(platter, &kShadowBacker);
    if (oldB) {
        [oldB removeFromSuperview];
        objc_setAssociatedObject(platter, &kShadowBacker, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIView *oldS = objc_getAssociatedObject(platter, &kDiBoxShadowV);
    if (oldS) {
        [oldS removeFromSuperview];
        objc_setAssociatedObject(platter, &kDiBoxShadowV, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    DINeonRing *ring = objc_getAssociatedObject(platter, &kNeonRing);
    if (ring) {
        [ring.layer removeAllAnimations];
        [ring removeFromSuperview];
        objc_setAssociatedObject(platter, &kNeonRing, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    /* ---- 阴影需要祖先别裁剪(否则左右被切掉, 只剩上下) ---- */
    {
        static char kRestoreClip;
        UIView *p = platter.superview;
        int depth = 0;
        while (p && depth++ < 6) {
            NSNumber *orig = objc_getAssociatedObject(p, &kRestoreClip);
            if (!orig) {
                objc_setAssociatedObject(p, &kRestoreClip,
                    @{@"v" : @(p.clipsToBounds), @"l" : @(p.layer.masksToBounds)},
                    OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (p.clipsToBounds) p.clipsToBounds = NO;
            if (p.layer.masksToBounds) p.layer.masksToBounds = NO;
            p = p.superview;
        }
    }

    [CATransaction commit];
}

// [Tweak.mm 行 12899-12913]
static BOOL diIsLockScreenWindow(UIWindow *w) {
    if (!w) return NO;
    /* 3.0.70: 先按窗口类名做**排除** —— 桌面 / Dock / 图标 / 长按菜单 / 聚光灯 / 状态栏
       这些窗口哪怕类名层级和锁屏有交集, 也一律不认。 */
    NSString *wc = NSStringFromClass(w.class);
    if ([wc containsString:@"HomeScreen"] || [wc containsString:@"IconController"]
        || [wc containsString:@"ContextMenu"] || [wc containsString:@"StatusBar"]
        || [wc containsString:@"ControlCenter"] || [wc containsString:@"Spotlight"]
        || [wc containsString:@"Dock"]) return NO;
    return [w isKindOfClass:NSClassFromString(@"SBCoverSheetWindow")];
}

// [Tweak.mm 行 12916-12932]
static BOOL diViewOnHomeScreenUI(UIView *v) {
    if (!v) return NO;
    UIView *win = v.window;
    int guard = 0;
    for (UIView *p = v; p && guard++ < 40; p = p.superview) {
        NSString *cn = NSStringFromClass(p.class);
        if ([cn containsString:@"SBDock"] || [cn containsString:@"SBIcon"]
            || [cn containsString:@"SBHIcon"] || [cn containsString:@"IconListView"]
            || [cn containsString:@"IconController"] || [cn containsString:@"HomeScreen"]
            || [cn containsString:@"ContextMenu"] || [cn containsString:@"Spotlight"]
            || [cn containsString:@"SBHStack"] || [cn containsString:@"Folder"]) return YES;
        if (p == win) break;
    }
    return NO;
}

// [Tweak.mm 行 12934-12939]
static BOOL diInLockScreen(UIView *v) {
    if (!v) return NO;
    if (!diIsLockScreenWindow(v.window)) return NO;
    if (diViewOnHomeScreenUI(v)) return NO;   /* 3.0.70: 双重保险 */
    return YES;
}

// [Tweak.mm 行 13010-13020]
static void diRestyleWalk(UIView *root) {
    if (!root) return;
    NSString *cn = NSStringFromClass(root.class);
    if (diIsNoticeOrPlayerView(cn)) {
        if (!diInLockScreen(root)) return;   /* 2.8.36: 只锁屏 */
        UIView *pl = diFindPlatter(root);
        if (pl) diStylePlatter(pl);
    }
    for (UIView *sub in root.subviews) diRestyleWalk(sub);
}

// [Tweak.mm 行 13023-13034]
static void diRestyleAllPlatters(UIView *root) {
    if (!root) return;
    NSString *cn = NSStringFromClass(root.class);
    /* 2.8.10: 播放器没有 PlatterView, 把媒体控制底板也纳入, 否则路径 B 也漏它 */
    if (([cn containsString:@"PlatterView"] || [cn isEqualToString:@"PLPlatterView"]
         || [cn containsString:@"MediaControlsBackground"] || [cn containsString:@"ControlsBackgroundView"])
        && root.window && root.bounds.size.width > 120
        && diIsLockScreenWindow(root.window)) {   /* 2.8.36: 只锁屏 */
        diStylePlatter(root);
    }
    for (UIView *sub in root.subviews) diRestyleAllPlatters(sub);
}

// [Tweak.mm 行 13219-13219]
static void diRestyleWalk(UIView *root);

// [Tweak.mm 行 17119-19619]
@implementation DIActivityMaskState @end
static char kDIActivityMaskState;
static NSHashTable<UIView *> *gDIActivityArtworks;
static UIImage *gDIActivityShape;
static BOOL gDIActivityEnabled;
static int gDIActivityHit;   /* 2.8.79: 成功接管次数, 0 说明整条链路没走到 */
static IMP gDIActivityOrigLayout, gDIActivityOrigMove, gDIActivityOrigVisibility, gDIActivityOrigInit;

/* ===== 2.8.78: MediaRemoteUI 进程自证通道 =====
   该进程是独立沙盒: 日志写 /var/mobile/灵动岛 可能失败, 读素材也可能被拒。
   于是给它三条出口, 只要有一条通, SpringBoard 侧就能看到它到底走到哪一步:
     ① 文件: 灵动岛目录 → Library/Caches/com.abgg332.driftisland → tmp 依次试探可写路径;
     ② Darwin 通知: 固定名字打点, SpringBoard 收到写进同一份日志(325 日志里
        该进程 0 条记录, 用这条就能区分"没注入"和"注入但写不了日志")。 */
static NSString *gDiMruLogPath;
/* 2.8.82: MRU 自己的缓存目录(= SpringBoard 写入的同一个路径), 读素材/参数/写日志都在这 */
static NSString *diMruSelfDir(void) {
    static NSString *d;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *c = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
        if (c.length) d = [c stringByAppendingPathComponent:@"com.abgg332.driftisland"];
    });
    return d;
}
/* 2.8.82: 旋转参数 —— 与小岛同一份设置(SpringBoard 每次导出时写好) */
static void diMruRotParams(BOOL *on, BOOL *rev, double *speed) {
    static BOOL cOn; static BOOL cRev; static double cSpeed = 45.0;
    static CFAbsoluteTime last; static NSString *lastSig;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (last == 0 || now - last > 1.0) {
        last = now;
        NSString *p = [diMruSelfDir() stringByAppendingPathComponent:@"params.plist"];
        NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:p error:NULL];
        NSString *sig = [NSString stringWithFormat:@"%@_%@", attr[NSFileModificationDate], attr[NSFileSize]];
        if (![sig isEqual:lastSig]) {
            lastSig = sig;
            NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:p];
            if ([d isKindOfClass:NSDictionary.class]) {
                cOn = [d[@"rot"] boolValue];
                cRev = [d[@"rev"] boolValue];
                double s = [d[@"speed"] doubleValue];
                cSpeed = (s > 1.0) ? MIN(s, 720.0) : 45.0;
            }
        }
    }
    *on = cOn; *rev = cRev; *speed = cSpeed;
}
static void diMruFileLog(NSString *line) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSMutableArray<NSString *> *cands = [NSMutableArray array];
        if (diMruSelfDir().length) [cands addObject:[diMruSelfDir() stringByAppendingPathComponent:@"mru.log"]];
        [cands addObject:[kMaterialDir stringByAppendingPathComponent:@"driftisland.log"]];
        [cands addObject:[diMruCacheDir() stringByAppendingPathComponent:@"mru.log"]];
        [cands addObject:[NSTemporaryDirectory() stringByAppendingPathComponent:@"driftisland-mru.log"]];
        for (NSString *p in cands) {
            [fm createDirectoryAtPath:[p stringByDeletingLastPathComponent]
                withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions: @0777} error:NULL];
            BOOL ok = [fm fileExistsAtPath:p] ? [fm isWritableFileAtPath:p]
                : [fm createFileAtPath:p contents:[NSData data] attributes:@{NSFilePosixPermissions: @0666}];
            if (ok) { gDiMruLogPath = p; break; }
        }
    });
    if (!gDiMruLogPath) return;
    /* 3.0.18: 与主日志同一套修复 —— 缓存 formatter + 常驻句柄 + 每秒 25 行限流。
       这个进程(MediaRemoteUI)也在主线程写日志, 洪峰一样会把它拖死。 */
    static NSDateFormatter *df = nil;
    static dispatch_once_t fonce;
    dispatch_once(&fonce, ^{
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
    NSString *out = [NSString stringWithFormat:@"[%@] [MRU] %@%@\n", [df stringFromDate:[NSDate date]], line,
                     dropNote ?: @""];
    static NSFileHandle *h = nil;
    h = [NSFileHandle fileHandleForWritingAtPath:gDiMruLogPath];   /* 该进程日志路径可能切换, 每次取 */
    if (!h) { [out writeToFile:gDiMruLogPath atomically:YES encoding:NSUTF8StringEncoding error:NULL]; return; }
    @try { [h seekToEndOfFile]; [h writeData:[out dataUsingEncoding:NSUTF8StringEncoding]]; } @catch (__unused NSException *e) {}
    [h closeFile];
}
#include "DIWave17Bg.inc"
static void diMruReport(NSString *tag, NSString *detail) {
    /* 同 tag 3 秒内只报一次 —— 这些函数在每帧布局里被调用, 不能刷屏 */
    static NSMutableDictionary<NSString *, NSNumber *> *lastT;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lastT = [NSMutableDictionary dictionary]; });
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    NSNumber *prev = lastT[tag];
    if (prev && now - prev.doubleValue < 3.0) return;
    lastT[tag] = @(now);
    NSString *name = [@"com.abgg332.driftisland.mru." stringByAppendingString:tag];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge CFStringRef)name, NULL, NULL, true);
    diMruFileLog(detail.length ? [NSString stringWithFormat:@"%@ %@", tag, detail] : tag);
}
/* 2.8.79: MediaRemoteUI 是沙盒进程, CFPreferences 读不到时不报错、只静默返回默认值
   (开关就被当成"关", 于是永不遮罩)。N95 在同一位置是**直接读 plist 文件**并带 /var/jb
   兼容分支, 这里照抄这个思路, 作为第二条通道。 */
static BOOL diMruReadFilePref(NSString *key, BOOL *out) {
    static NSArray<NSString *> *paths;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        paths = @[@"/var/mobile/Library/Preferences/com.abgg332.driftisland.plist",
                  @"/var/jb/var/mobile/Library/Preferences/com.abgg332.driftisland.plist"];
    });
    for (NSString *p in paths) {
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:p];
        id v = d[key];
        if (!v) continue;
        *out = [v respondsToSelector:@selector(boolValue)] ? [v boolValue]
             : ([v isEqual:@"1"] || [v isEqual:@"true"] || [v isEqual:@"YES"]);
        return YES;
    }
    return NO;
}
/* 2.8.79: 带载荷的回传 —— 达林通知名本身可以带字符串, 把"祖先类名/类枚举结果"
   塞进通知名, SpringBoard 侧用 NULL 名观察者收(不需要该进程写得进日志)。
   名字只用 [A-Za-z0-9._-], 超长截断, 避免非法字符。 */
static void diMruPostPayload(NSString *tag, NSString *payload) {
    NSString *safe = payload.length ? payload : @"-";
    if (safe.length > 240) safe = [safe substringToIndex:240];
    NSCharacterSet *bad = [[NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"] invertedSet];
    safe = [[safe componentsSeparatedByCharactersInSet:bad] componentsJoinedByString:@"_"];
    NSString *name = [NSString stringWithFormat:@"com.abgg332.driftisland.mru.%@.%@", tag, safe];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge CFStringRef)name, NULL, NULL, true);
}
/* 2.8.79: 一次都没接管成功时, 把本进程里名字带 Artwork/NowPlaying/Activity 的类回传 ——
   下一轮就不用猜"是不是类名错了", 直接拿到这版系统的真实类名。 */
static void diMruDumpClasses(void) {
    int n = objc_getClassList(NULL, 0);
    if (n <= 0) return;
    Class *buf = (Class *)malloc(sizeof(Class) * n);
    n = objc_getClassList(buf, n);
    NSMutableArray<NSString *> *hits = [NSMutableArray array];
    for (int i = 0; i < n; i++) {
        NSString *cn = NSStringFromClass(buf[i]);
        if ([cn containsString:@"Artwork"] || [cn containsString:@"NowPlaying"] || [cn containsString:@"Activity"]) {
            [hits addObject:cn];
            if (hits.count >= 40) break;
        }
    }
    free(buf);
    if (!hits.count) { diMruPostPayload(@"classes.none", @"-"); return; }
    /* 分批, 每批 6 个, 名字别超过上限 */
    for (NSUInteger i = 0, part = 0; i < hits.count; i += 6, part++) {
        NSArray *slice = [hits subarrayWithRange:NSMakeRange(i, MIN((NSUInteger)6, hits.count - i))];
        diMruPostPayload([NSString stringWithFormat:@"classes%lu", (unsigned long)part],
                         [slice componentsJoinedByString:@","]);
    }
}
/* 开关三态: 主偏好域 → 主偏好 plist 文件 → SpringBoard 导出的 diMruActive */
static BOOL diMruPrefOn(void) {
    CFStringRef dom = (__bridge CFStringRef)kDomain;
    CFPreferencesAppSynchronize(dom);
    Boolean eValid = false, mValid = false;
    Boolean e = CFPreferencesGetAppBooleanValue(CFSTR("enabled"), dom, &eValid);
    Boolean m = CFPreferencesGetAppBooleanValue(CFSTR("maskOn"), dom, &mValid);
    if (eValid && mValid) return e && m;
    BOOL fe = NO, fm = NO;
    BOOL hasE = diMruReadFilePref(@"enabled", &fe);
    BOOL hasM = diMruReadFilePref(@"maskOn", &fm);
    if (hasE && hasM) {
        diMruFileLog([NSString stringWithFormat:@"CFPreferences 不可读, 改读 plist 文件: enabled=%d maskOn=%d", fe, fm]);
        return fe && fm;
    }
    /* ===== 3.0.90: 第四条通道 —— SpringBoard 导出的 params.plist(active) =====
       496 日志: 用户在设置里关掉「启用遮罩」, SpringBoard 侧「遮罩导出 开关=0」
       写得很清楚, 但 MRU 里 reload 依旧是 开关=1 —— 因为 MRU 读不到偏好域,
       前三条通道全空, 于是走到最后"按开启处理", 永远当遮罩开着。
       params.plist 就在 MRU 自己的容器里(旋转参数、pmOn 都从这里读, 一直可读),
       SB 每次导出都会把 active 写进去, 这里优先用它。 */
    {
        NSString *p = [diMruSelfDir() stringByAppendingPathComponent:@"params.plist"];
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:p];
        id av = d[@"active"];
        if (av) {
            BOOL a = [av respondsToSelector:@selector(boolValue)] ? [av boolValue] : NO;
            diMruFileLog([NSString stringWithFormat:@"偏好域不可读, 走 params.plist active=%d", a]);
            return a;
        }
    }
    CFStringRef dom2 = CFSTR("com.abgg332.driftisland.mrumask");
    CFPreferencesAppSynchronize(dom2);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("diMruActive"), dom2));
    if (v) {
        BOOL a = [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : NO;
        diMruFileLog([NSString stringWithFormat:@"主偏好域不可读, 走 diMruActive=%d", a]);
        return a;
    }
    /* 2.8.81: 三条通道全读不到时按"开"处理 —— 用户在 SpringBoard 侧已经开了遮罩并导出了素材,
       这里静默判成"关"就是 2.8.77~80 "什么都不发生" 的第二个成因。 */
    diMruFileLog(@"开关三通道都不可读, 按开启处理");
    return YES;
}
/* 素材多通道: 素材目录 → Caches 导出图(含 /var/jb 前缀) → 偏好 base64 */
static UIImage *diActivityLoadShape(void) {
    NSMutableArray<NSString *> *cands = [NSMutableArray array];
    /* 2.8.82: 第一优先 —— 自己容器里的那份(SpringBoard 直接写进来, 沙盒允许) */
    if (diMruSelfDir().length) [cands addObject:[diMruSelfDir() stringByAppendingPathComponent:@"mask.png"]];
    NSString *path = diMaskCurrentPathV2();
    if (path) [cands addObject:path];
    [cands addObject:[diMruCacheDir() stringByAppendingPathComponent:@"mask.png"]];
    [cands addObject:@"/var/jb/var/mobile/Library/Caches/com.abgg332.driftisland/mask.png"];
    for (NSString *p in cands) {
        UIImage *img = diMaskAlphaCached(p);
        if (img) {
            diMruReport([p isEqualToString:path ?: @""] ? @"shape.material" : @"shape.cache", p);
            return img;
        }
    }
    diMruFileLog([NSString stringWithFormat:@"素材各通道均不可读: %@", [cands componentsJoinedByString:@" | "]]);
    CFStringRef dom = CFSTR("com.abgg332.driftisland.mrumask");
    CFPreferencesAppSynchronize(dom);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("diMruMaskB64"), dom));
    if ([v isKindOfClass:NSString.class] && [v length]) {
        NSData *data = [[NSData alloc] initWithBase64EncodedString:v options:0];
        UIImage *raw = data.length ? [UIImage imageWithData:data] : nil;
        if (raw) {
            UIImage *shape = diShapeFromLuma(raw);
            if (shape) { diMruReport(@"shape.prefs", nil); return shape; }
        }
    }
    diMruReport(@"shape.none", nil);
    return nil;
}
/* 2.8.77: N95 同款上下文校验 —— 祖先 VC 必须是 MRUActivityNowPlayingViewController。
   所有私有访问器都先做 respondsToSelector/类存在性检查, 取不到就返回 NO
   (与 N95 一致: 严格匹配, 时序靠 layout/didMove 反复重入解决)。 */
static UIViewController *diActivityAncestorVC(UIView *view) {
    SEL vcSel = NSSelectorFromString(@"_viewControllerForAncestor");
    if (!vcSel || ![view respondsToSelector:vcSel]) return nil;
    @try {
        return ((UIViewController *(*)(id, SEL))objc_msgSend)(view, vcSel);
    } @catch (__unused NSException *e) { return nil; }
}
static BOOL diActivityInNowPlaying(UIView *view) {
    Class target = NSClassFromString(@"MRUActivityNowPlayingViewController");
    if (!target) return NO;
    UIViewController *vc = diActivityAncestorVC(view);
    return vc && [vc isKindOfClass:target];
}
/* 2.8.82: 取这张专辑视图正在显示的图 —— 优先 artworkImage, 再退 layer.contents */
static UIImage *diActivityArtworkImage(UIView *view) {
    SEL sel = NSSelectorFromString(@"artworkImage");
    if ([view respondsToSelector:sel]) {
        @try {
            id v = ((id (*)(id, SEL))objc_msgSend)(view, sel);
            if ([v isKindOfClass:UIImage.class]) return (UIImage *)v;
        } @catch (__unused NSException *e) {}
    }
    SEL lsel = NSSelectorFromString(@"artworkLayer");
    if ([view respondsToSelector:lsel]) {
        @try {
            id l = ((id (*)(id, SEL))objc_msgSend)(view, lsel);
            if ([l isKindOfClass:CALayer.class]) {
                id c = ((CALayer *)l).contents;
                if (c && CFGetTypeID((__bridge CFTypeRef)c) == CGImageGetTypeID())
                    return [UIImage imageWithCGImage:(__bridge CGImageRef)c];
            }
        } @catch (__unused NSException *e) {}
    }
    return nil;
}
/* ===== 2.9.36: iOS 17 专辑图变形修复(第三版) =====
   377/378 的日志实锤: `hit MRUActivityArtworkView {{0,0},{66,66}}` + `glass 创建
   bounds=66x66` —— 17 上无论收缩还是展开, 这个头像视图的 bounds 永远是 66x66,
   真正把它裁成小圆的是上面某一层容器, 而那一层既没有 clipsToBounds 也没有圆角,
   2.9.34/2.9.35 按"裁剪标志"去找, 一个都没找到(所以 可见区域 那行日志一次没打过)。
   这一版不再看标志, 直接把祖先链每一层的 bounds 换算进头像坐标系求交:
   收缩态自然收敛成那颗小圆所在的窗口(约 26x34), 展开态交出来还是 66x66, 不受影响。
   玻璃按这块窗口铺, 形状图按比例居中缩放(不再拉伸填满), 小圆就不会被压成椭圆。 */
/* 2.9.37: 16 上 2.9.33 的观感是对的, 17 才需要"可见窗口"这套。
   所有新逻辑都挂在这道闸门后面, 16 走原来的 bounds 路径, 一个像素都不改。 */
static BOOL diIsIOS17Up(void) {
    static int major = -1;
    if (major < 0) major = (int)NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
    return major >= 17;
}

static CGRect diAspectFitRect(CGSize src, CGRect box) {
    if (src.width <= 0.5 || src.height <= 0.5 || box.size.width <= 0.5 || box.size.height <= 0.5)
        return box;
    CGFloat k = MIN(box.size.width / src.width, box.size.height / src.height);
    CGFloat w = src.width * k, h = src.height * k;
    return CGRectMake(box.origin.x + (box.size.width - w) * 0.5,
                      box.origin.y + (box.size.height - h) * 0.5, w, h);
}

static CGRect diActivityVisibleRect(UIView *artwork, NSMutableString *diag) {
    if (!artwork) return CGRectZero;
    CGRect rect = artwork.bounds;
    UIView *v = artwork.superview;
    int guard = 0;
    while (v && guard++ < 12) {
        if (v == artwork.window) break;
        CGRect r = [artwork convertRect:v.bounds fromView:v];
        CGRect i = CGRectIntersection(rect, r);
        BOOL ok = !CGRectIsNull(i) && !CGRectIsEmpty(i)
                  && i.size.width > 2 && i.size.height > 2;
        BOOL shrunk = ok && (rect.size.width - i.size.width > 1.0 || rect.size.height - i.size.height > 1.0);
        if (diag) {
            [diag appendFormat:@"%@[%.0fx%.0f%@%@]", NSStringFromClass(v.class),
             v.bounds.size.width, v.bounds.size.height,
             (v.clipsToBounds || v.layer.masksToBounds) ? @"C" : @"",
             v.layer.mask ? @"M" : @""];
            if (shrunk) [diag appendFormat:@"→%.0fx%.0f", i.size.width, i.size.height];
            [diag appendString:@" "];
        }
        if (shrunk) rect = i;
        v = v.superview;
    }
    if (CGRectIsNull(rect) || rect.size.width < 4 || rect.size.height < 4) return artwork.bounds;
    return rect;
}

static void diActivityTeardown(UIView *artwork, DIActivityMaskState *state) {
    if (!state) return;
    [state.glass.layer removeAllAnimations];
    state.glassImage.maskView = nil;
    [state.glass removeFromSuperview];
    state.glass = nil; state.glassImage = nil; state.glassMask = nil;
    if (state.systemLayer) state.systemLayer.hidden = state.systemLayerHidden;
    state.systemLayer = nil;
    if (state.shadow) state.shadow.hidden = state.originalShadowHidden;
    /* 2.8.83: 按原值还原被我们藏起来的系统子视图 / mask / 圆角 */
    for (NSUInteger i = 0; i < state.hiddenViews.count; i++) {
        UIView *v = state.hiddenViews[i];
        NSNumber *h = (i < state.hiddenStates.count) ? state.hiddenStates[i] : nil;
        if (h) v.hidden = h.boolValue;
    }
    state.hiddenViews = nil; state.hiddenStates = nil;
    if (state.maskSaved) {
        artwork.maskView = state.savedMaskView;
        artwork.layer.mask = state.savedLayerMask;
        artwork.clipsToBounds = state.savedClips;
        artwork.layer.cornerRadius = state.savedCorner;
        state.maskSaved = NO;
        state.savedMaskView = nil; state.savedLayerMask = nil;
    }
    if (artwork.maskView == state.mask) artwork.maskView = state.originalMask;
    objc_setAssociatedObject(artwork, &kDIActivityMaskState, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
/* 2.8.83: 藏掉系统那张专辑的一切可见载体。
   顺序要点:
     ① 子视图: 除了我们自己的 glass, 全部 hidden —— 系统原图 UIImageView/packageView
        都属于这一类。日志里 `artworkLayer` 取不到, 只有这条路是可靠的;
     ② maskView / layer.mask: 系统(或旧版残留)的形状蒙版全部摘掉,
        它就是 329 反馈里"下面那个多余的蒙版";
     ③ 圆角 + clipsToBounds: 系统给头像加了圆角裁剪, 不摘掉的话我们旋转的
        玻璃在 45° 时会被这个方框切掉四个角, 看起来像"底下还有一层遮罩"。 */
static void diActivityHideSystem(UIView *artwork, DIActivityMaskState *state) {
    if (!state) return;
    if (!state.hiddenViews) {
        state.hiddenViews = [NSMutableArray array];
        state.hiddenStates = [NSMutableArray array];
    }
    for (UIView *sub in artwork.subviews) {
        if (sub == state.glass) continue;
        if ([state.hiddenViews containsObject:sub]) continue;
        [state.hiddenViews addObject:sub];
        [state.hiddenStates addObject:@(sub.hidden)];
        sub.hidden = YES;
    }
    if (!state.maskSaved) {
        state.maskSaved = YES;
        state.savedMaskView = artwork.maskView;
        state.savedLayerMask = artwork.layer.mask;
        state.savedClips = artwork.clipsToBounds;
        state.savedCorner = artwork.layer.cornerRadius;
    }
    if (artwork.maskView) artwork.maskView = nil;
    if (artwork.layer.mask) artwork.layer.mask = nil;
    if (artwork.clipsToBounds) artwork.clipsToBounds = NO;
    if (artwork.layer.cornerRadius != 0) artwork.layer.cornerRadius = 0;
}
/* 2.8.86: MRU 自己记的形态标志 —— 头像 66pt 即展开 */
static BOOL gDIMruExpandedFlag;
static CGSize gDIMruLastBox;
/* 2.8.86: 把展开/小岛状态回传给 SpringBoard(见 diMruSaysExpanded)。
   判据 = 头像本身的边长: 小岛 22~26pt, 展开 66pt。用 MIN(宽,高)>=38
   避开两侧配件(45x22)和过渡帧。最多 0.8s 写一次, 内容没变不写。 */
static void diMruWriteExpandState(BOOL expanded, CGSize box) {
    static BOOL lastE; static int lastW = -1, lastH = -1; static CFAbsoluteTime lastT;
    gDIMruExpandedFlag = expanded;   /* 文字调整也用它判形态, 比 root 尺寸可靠 */
    if (box.width > 0) gDIMruLastBox = box;
    int w = (int)lround(box.width), h = (int)lround(box.height);
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - lastT < 0.8 && expanded == lastE && w == lastW && h == lastH) return;
    lastT = now; lastE = expanded; lastW = w; lastH = h;
    NSString *dir = diMruSelfDir();
    if (!dir.length) return;
    NSDictionary *d = @{@"expanded": @(expanded), @"w": @(w), @"h": @(h),
                        @"t": @(now), @"v": DI_BUILD_VER};
    @try { [d writeToFile:[dir stringByAppendingPathComponent:@"state.plist"] atomically:YES]; }
    @catch (__unused NSException *e) {}
}
/* ===== 3.0.88: 回传展开态要**先问 SpringBoard** =====
   MRU 里常年躺着两颗头像(小岛 23、展开页 66), 展开页没显示时那颗 66 照样会被
   layout —— 以前它每次 apply 都往 state.plist 写 expanded=1, SpringBoard 读到就
   "遮罩退出: MRU 报展开态", 把小岛玻璃整棵收掉露出系统蒙版; 过一会儿 23 那颗
   又写 0, 玻璃再挂回来。494 日志里"展开一次之后小岛反复冒蒙版"、粒子"一阵一阵"
   都是这条链(它同时把 MRU 侧的 playing 判据也带偏了)。
   现在以 diMruFormFromIsland() 播报的宿主尺寸为准: 1=小岛 → 写 0;
   0=展开 / -1=过渡 → 写 1; 没有播报(-2)才退回头像尺寸兜底(老行为)。
   这样那颗 66 残影再也不能替小岛"抢话"。 */
static void diMruWriteExpandSmart(int formNow, BOOL collapsed, CGSize box) {
    BOOL exp;
    if (formNow == 1) exp = NO;
    else if (formNow == 0 || formNow == -1) exp = YES;
    else exp = !collapsed;
    diMruWriteExpandState(exp, box);
}
/* ===== 2.9.38: 17 上"现在是不是收缩态" =====
   377~379 实锤: iOS17 的 MRUActivityArtworkView 恒 66x66, 收缩态也是这样, 所以
   按 bounds 判形态永远是"展开" → 收缩态也铺 66pt 玻璃 + 告诉 SpringBoard"展开",
   小岛那边于是整棵退场, 只剩这块错的玻璃 → 用户看到的"变形"。
   形态以 SpringBoard 写的 island.plist 为准(宿主真实尺寸: 小岛 ~189x37 / 展开 407x202),
   文件 3 秒没更新(或没写过)才退回祖先链尺寸兜底。 */
static BOOL diMruIslandCompact(UIView *artwork) {
    static CGSize sSize; static BOOL sHave; static CFAbsoluteTime sAt, sChecked;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - sChecked > 0.5) {
        sChecked = now;
        NSString *dir = diMruSelfDir();
        NSDictionary *d = dir.length
            ? [NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"island.plist"]]
            : nil;
        if ([d isKindOfClass:NSDictionary.class]) {
            CGFloat w = [d[@"w"] doubleValue], h = [d[@"h"] doubleValue];
            if (w > 1.0 && h > 1.0) { sSize = CGSizeMake(w, h); sHave = YES; sAt = now; }
        }
    }
    if (sHave && now - sAt < 6.0)
        return (sSize.height < 70.0 || sSize.width < 240.0);
    /* 兜底: 祖先链上先碰到"明显小于展开宿主"的容器 → 收缩态 */
    for (UIView *v = artwork.superview; v && v != artwork.window; v = v.superview) {
        CGSize sz = v.bounds.size;
        if (sz.height >= 120.0 && sz.width >= 240.0) return NO;
        if (sz.height > 0.0 && sz.height < 55.0) return YES;
    }
    return NO;
}

/* ===== 2.9.54: 形态以 SpringBoard 播报的宿主尺寸为准(所有版本通用) =====
   返回 1=小岛 0=展开 -1=过渡帧(文件新鲜但尺寸卡在形态中间) -2=没拿到/已过期。
   386 日志(iOS 16, 宿主 185x52)里 MRU 只看得到 23x23 的头像, 却把"展开"写回给
   SpringBoard, 小岛玻璃刚画上就被整棵收掉。宿主真实尺寸只有 SpringBoard 知道,
   它每 2 秒写一次 island.plist, 3 秒内有效就采信。 */
static CGFloat gDIFormW = 0, gDIFormH = 0;   /* 2.9.67: 播报的宿主尺寸(过渡帧判向用) */
/* 2.9.70: 上一次的播报尺寸 —— 用来判"这一拍是在缩小", 收缩途中立刻让位 */
static CGFloat gDIFormPW = 0, gDIFormPH = 0;
static int gDIFormSB = 0;                    /* 2.9.68: SpringBoard 是否正画着小岛玻璃 */
static int diMruFormFromIsland(void) {
    static int cForm = -2; static CFAbsoluteTime cChecked;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    /* 2.9.64: 读盘缓存 0.5 → 0.15 秒 —— 395: 展开第一帧可能还读到 0.5 秒前的
       "收缩", 白白拆一次玻璃("偶尔先方再圆"的残党)。
       2.9.65: 0.1 秒 —— 播报端过渡帧已经放到 16Hz, 这里跟上。
       2.9.68: 0.05 秒 —— sb 交接标志(SpringBoard 是否还画着)一变就要立刻看到,
       否则展开起手的 0.2 秒窗口会被读盘延迟吃掉。 */
    if (now - cChecked < 0.05) return cForm;
    cChecked = now;
    NSString *dir = diMruSelfDir();
    NSDictionary *d = dir.length
        ? [NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"island.plist"]]
        : nil;
    if (![d isKindOfClass:NSDictionary.class]) { cForm = -2; gDIFormW = gDIFormH = 0; gDIFormSB = 0; return cForm; }
    double t = [d[@"t"] doubleValue];
    CGFloat w = [d[@"w"] doubleValue], h = [d[@"h"] doubleValue];
    if (w < 1.0 || h < 1.0 || fabs(now - t) > 3.0) { cForm = -2; gDIFormW = gDIFormH = 0; gDIFormSB = 0; return cForm; }
    gDIFormPW = gDIFormW; gDIFormPH = gDIFormH;
    gDIFormW = w; gDIFormH = h;
    gDIFormSB = [d[@"sb"] intValue] ? 1 : 0;
    /* ===== 2.9.62: 认播报的形态位, 不再按 w/h 反推 =====
       393 日志实锤: 展开动画中间帧(227x44 之类)按 w/h 反推会被判成"小岛",
       展开确认期被清零 → 玻璃要等动画结束再 +1.2 秒才铺(用户: "展开先显示
       一下方形的, 一会才显示圆的")。播报端本来就写了 mini/expand 两位:
       展开动画中间帧两位都是 0 → 返回 -1(未知), 不清确认期也不确认。
       2.9.65: 再细分一层 —— -2=文件缺失/过期(真没信号), -1=文件是新鲜的、
       但尺寸正好卡在形态中间(展开/收起的动画帧)。两种情况在 MRU 侧处理不同:
       过渡帧要"保留现有玻璃", 没信号才按"拆掉"处理。 */
    int mini = [d[@"mini"] intValue], exp = [d[@"expand"] intValue];
    if (exp == 1 && (h >= 70.0 && w >= 240.0)) { cForm = 0; return cForm; }
    if (mini == 1 && (h < 70.0 || w < 240.0))  { cForm = 1; return cForm; }
    cForm = -1;
    return cForm;
}

/* ===== 2.9.56: 17 收缩态的"活证据" —— 那颗 23x23 的小头像 =====
   388 日志实锤: 岛收起后 MRU 里同时躺着两颗头像 ——
     · MRUActivityAccessoryView[22x22] → MRUActivityNowPlayingView[189x37] → 头像 23x23
     · MRUActivityAccessoryView[66x66] → MRUActivityNowPlayingView[407x198] → 头像 66x66
   后一颗是展开态的残留(离屏), 但系统仍会 layout 它, 我们的扫描器每秒也重新接管一次,
   它会一直申请 66pt 玻璃。展开态只有 66 那颗、没有 23 那颗, 所以"23 那颗在不在"
   是比跨进程文件更硬的形态证据(文件会被多块岛容器反复改写)。 */
static BOOL diMruCompactSiblingExists(UIView *artwork) {
    if (!gDIActivityArtworks) return NO;
    for (UIView *v in gDIActivityArtworks.allObjects) {
        if (v == artwork || ![v isKindOfClass:UIView.class]) continue;
        if (!v.window || v.hidden || v.alpha < 0.05) continue;
        CGSize s = v.bounds.size;
        CGFloat side = MIN(s.width, s.height);
        if (side < 8.0 || side > 30.0) continue;
        BOOL sawHost = NO, hostCompact = NO;
        for (UIView *a = v.superview; a && a != v.window; a = a.superview) {
            if ([NSStringFromClass(a.class) containsString:@"NowPlaying"]) {
                sawHost = YES;
                hostCompact = (a.bounds.size.height < 70.0);
                break;
            }
        }
        /* 找不到 NowPlaying 宿主时也认(头像自己 ≤30 就是收缩那颗) */
        if (!sawHost || hostCompact) return YES;
    }
    return NO;
}
/* ===== 2.9.59: 撤掉 2.9.58 的"现场收缩宿主"判据 =====

   391 日志实锤: 真展开时那块 189x37 收缩宿主并没有被系统撤掉, 判据在展开态也成立,
   于是 66 的展开玻璃被夹成 23 —— 用户: "你怎么把展开的缩小了"。
   而且"文件说展开"和"现场有收缩宿主"在真展开与切歌瞬间两个场景下信号完全相同,
   靠这两个信号永远分不开。唯一稳定的差异是时间: 真展开会一直持续, 切歌瞬间
   island.plist 只被残留容器写成"展开" 1~2 秒(390 日志)。所以改用"展开确认期"。 */

/* 2.9.58: 2.9.56 的 diMruTearDownBigArtworks 已删除 —— 收缩态的大残留头像不再靠
   "拆"来消灭, 而是就地按 23pt 画(见 diActivityApply 里的 box 夹取), 拆了又重画只会闪。 */

/* 2.8.82: 自绘玻璃 —— 图 + 同一张遮罩 + 同速旋转, 系统那张层只藏起来。
   这是小岛 2.8.13 起一直在用、已验证有效的那套观感, 这里在 MediaRemoteUI 内复刻。 */
/* ===== 2.9.74: 宿主(NowPlaying 容器)当前高度 =====
   展开态宿主恒 ≥190 高, 小岛态 ≤45 高; 中间 48~172 只出现在"小岛↔展开"的
   动画途中, 过渡区的淡入淡出全部按这个高度算系数。 */
static CGFloat diActivityHostHeight(UIView *artwork) {
    for (UIView *a = artwork.superview; a && a != artwork.window; a = a.superview) {
        if ([NSStringFromClass(a.class) containsString:@"NowPlaying"]) {
            CALayer *pl = a.layer.presentationLayer;
            return pl ? pl.bounds.size.height : a.bounds.size.height;
        }
    }
    return 0;
}
static void diActivityApply(UIView *artwork) {
    @try { diW17BgEnsure(); } @catch (__unused NSException *e) {}
    if (!NSThread.isMainThread || ![artwork isKindOfClass:UIView.class]) return;
    DIActivityMaskState *state = objc_getAssociatedObject(artwork, &kDIActivityMaskState);
    BOOL sized = artwork.bounds.size.width > 20 && artwork.bounds.size.height > 20;
    BOOL ios17 = diIsIOS17Up();
    /* ===== 2.9.48: 17 上小岛态 MRU 一律不参与 —— 用头像自身尺寸做硬判据 =====
       383 日志实锤: 小岛态 MRUActivityArtworkView 是 23x23(noart 行), 展开态才是 66x66。
       2.9.38 起靠 island.plist 判形态, 但它 6 秒没更新就退回祖先链兜底; 而祖先链里
       永远挂着那块 407x200 的离屏 NowPlayingView → 兜底判成"展开" → 在小岛左侧铺一块
       66pt 玻璃, 被岛体裁成一牙 = 用户看到的横向拉伸模糊图(视频 008/016/033 帧)。
       这里补一条不依赖跨进程文件的物理判据: 头像短边 <36pt 就是收缩态, MRU 立即让位。
       展开态头像恒 66x66, 不受影响。 */
    CGFloat artSide = MIN(artwork.bounds.size.width, artwork.bounds.size.height);
    /* 2.9.55: 形态只用 17 —— 16 走 2.9.48 原路(按宽高 38 判), 一行不改。
       2.9.56: 17 的形态判据改成"只认收缩, 不让文件否认收缩":
         · 头像自己 ≤30pt            → 收缩(这颗就是收缩态显示的那颗);
         · 同窗口里有收缩态小头像存活 → 收缩(见 diMruCompactSiblingExists);
         · island.plist 说收缩       → 收缩。
       以前是 island.plist 优先(-1/0/1 三态), 但 388 日志实锤 SB 侧多块岛容器
       (189x37 / 407x198 / 132x41)各自 layout 各自写盘, 同一秒内反复翻面, MRU 读到
       "展开"就按 66pt 铺玻璃, 读到"收缩"又拆 —— 于是岛收起后大字幕一直闪/留一块
       大玻璃(用户: "缩回去就回不去, 显示比较大")。文件只在"确认收缩"这一个方向上
       采信, 不再用它否决收缩。 */
    /* 3.0.88: 形态播报 16 也要读 —— 16 上回传展开态同样要先问 SpringBoard,
       否则展开页那颗 66 残影会一直替小岛写 expanded=1(见 diMruWriteExpandSmart)。 */
    int formNow = diMruFormFromIsland();
    BOOL smallArt = (artSide <= 30.0);
    /* 2.9.59: 文件明确说展开时, "小头像在不在"不可采信(391: 展开前后 23 那颗仍在
       列表里), 否则展开态的 66 会被 sibling 判成收缩拆掉。 */
    BOOL sibling = (ios17 && !smallArt && formNow != 0) ? diMruCompactSiblingExists(artwork) : NO;
    /* ===== 2.9.70: 过渡帧先判方向, 再决定让不让位 =====
       展开只会变大, 收缩只会变小 —— 用"播报尺寸相对上一拍的变化"判向,
       比任何形态阈值都稳(小岛自己弹一下只有几个点, 不会误判)。 */
    BOOL growingForm = (gDIFormPW > 1.0 && gDIFormPH > 1.0 && gDIFormW > 1.0
                        && (gDIFormW - gDIFormPW > 24.0 || gDIFormH - gDIFormPH > 12.0));
    BOOL shrinkingForm = (gDIFormPW > 1.0 && gDIFormPH > 1.0 && gDIFormW > 1.0
                          && (gDIFormPW - gDIFormW > 24.0 || gDIFormPH - gDIFormH > 12.0));
    BOOL compact = ios17 && (smallArt || sibling || (formNow == 1 && !growingForm)
                             || (formNow < 0 && diMruIslandCompact(artwork)));
    /* ===== 2.9.66: 播报停摆 + 现场收缩 → 按收缩处理(修"暂停专辑变大") =====
       397 日志实锤: 暂停后 SpringBoard 的形态播报停摆(音乐岛结构判定断开,
       没人再写 island.plist), 文件停在最后一次的"展开"; MRU 于是继续按
       66x66 铺大玻璃, 而宿主早就缩回 189x37 —— 用户视频里小岛里嵌了一颗
       66pt 的专辑("暂停专辑变大")。
       现场证据比跨进程文件硬: 头像最近的 NowPlaying 宿主高度 <120 就是小岛
       (展开态恒 407x201)。真展开不会误伤 —— 只有"文件说展开、现场却说小岛"
       这种自相矛盾的情况才改判。 */
    if (ios17 && !smallArt && formNow == 0 && !growingForm) {
        for (UIView *a = artwork.superview; a && a != artwork.window; a = a.superview) {
            if ([NSStringFromClass(a.class) containsString:@"NowPlaying"]) {
                if (a.bounds.size.height > 0.5 && a.bounds.size.height < 120.0) compact = YES;
                break;
            }
        }
    }
    /* ===== 2.9.67: 过渡帧按"播报的宿主尺寸"判方向 =====
       398 日志实锤: 切歌/暂停那一瞬小岛会弹一下(209x40 → 219x45), 播报两位都是 0
       → formNow=-1; 2.9.65 为了修"展开时专辑先很小再变大", 把 -1 一律当成
       "展开动画中" → 按头像自身 66x66 铺玻璃。结果这块 45pt 高的小岛里被塞进
       一颗 66pt 的专辑 —— 用户三次反馈的"暂停专辑变大"。
       真展开在播报里是能看出尺寸的: 文件带着宿主 w/h。过渡帧里只要 w<240 或
       h<70, 岛还停在"小岛尺寸"上, 这颗 66 就不该铺 —— 按收缩处理, 交回小岛那颗
       23 头像 / SpringBoard 玻璃。只有宿主真的长到 ≥240x70(正在变大)才继续保留 66,
       2.9.65 修的"先小后大"不受影响。 */
    /* ===== 2.9.70: 过渡帧按方向决定让不让位 ===== */
    if (ios17 && !smallArt && formNow == -1 && gDIFormW > 1 && gDIFormH > 1
        && gDIFormW < 320.0 && gDIFormH < 90.0 && !growingForm) {
        /* 2.9.70: 240x70 → 320x90。400 日志里收缩中间帧是 268x60, 落在旧阈值外面
           → 66 大玻璃被 keepBig 留住 1.2 秒, 而它挂在展开态那颗残留头像上,
           位置在屏幕中间 —— 用户看到"小岛专辑从其他地方显示一下再回正常"。
           反过来, 正在变大(growingForm)时绝不能让位: 第一次展开时 SpringBoard
           的掩码可能还没加载(maskOn=0, gate 恒 0), 这边一让位就两边都没画,
           露出的就是系统那颗小专辑 —— 用户反复说的"第一次展开显示小专辑"。 */
        compact = YES;
    }
    /* ===== 2.9.68: 与 SpringBoard 的"谁在画"交接 —— 彻底分离, 互不干扰 =====
       399 日志 + 视频实锤: 展开起手那一刻**两边同时放手**——
         · SpringBoard 按小岛尺寸判, 宿主一到 213 宽就撤掉自己的玻璃;
         · MRU 这边播报还写着"小岛/过渡", 2.9.67 的规则把 66 判成收缩拆掉。
       于是 0.1~0.3 秒岛上什么都没有, 露出系统那颗很小的原生专辑, 等宿主长到
       240x70 才重铺 66 —— 用户: "展开又还是会触发小专辑然后变大 / 底闪一下"。
       现在用播报里的 sb 位(SpringBoard 当前是否正画着这块岛的玻璃)来分工:
         · sb=1 → 小岛归 SpringBoard, MRU 的 66 一律让位(不会叠出"变大");
         · sb=0 → SpringBoard 放手了, MRU 必须接手 —— 这时不再因为"宿主还小"
           就拆 66, 只有播报明确说"还停在 189x37 这种小岛原尺寸"才让位。 */
    static CFAbsoluteTime sNoSBSince = 0;
    static CFAbsoluteTime sMiniSince = 0;
    BOOL keepBig = NO;
    /* 2.9.69: 去掉 formNow>=-1 的限制 —— 399 里"展开先空白一下"最容易出现在
       播报还没写过的时刻(刚注销/刚重开屏), 那时 formNow=-2, 2.9.68 的交接逻辑
       整段被跳过, 66 照样被老规则拆掉。现在没播报也照样听 sb 的。 */
    if (ios17 && !smallArt) {
        if (gDIFormSB) {
            sNoSBSince = 0; sMiniSince = 0;
            if (formNow != 0) compact = YES;   /* SpringBoard 在画 → MRU 让位 */
        } else if (formNow != 0) {
            CGFloat fw = gDIFormW, fh = gDIFormH;
            BOOL stillMini = (formNow == 1 && fw > 1 && fh > 1 && fw < 200.0 && fh < 45.0);
            CFAbsoluteTime t68 = CFAbsoluteTimeGetCurrent();
            if (stillMini) {
                /* 2.9.72: 播报已经确认"还停在小岛原尺寸"就不再留 66 —— 只有还在
                   变大(展开起手)的 0.35 秒给一点宽限。旧版给满 1 秒, 暂停那一瞬
                   sb=0 时那颗 66 会在 37pt 的小岛里挂一整秒(用户: 暂停专辑那么大)。 */
                if (!sMiniSince) sMiniSince = t68;
                sNoSBSince = 0;
                if (growingForm && t68 - sMiniSince < 0.35) {
                    keepBig = YES;
                } else {
                    compact = YES;             /* 真还停在小岛原尺寸: 让位 */
                }
            } else {
                sMiniSince = 0;
                if (!sNoSBSince) sNoSBSince = t68;
                /* 兜底: 播报一直说 sb=0 却 1.2 秒都没有展开尺寸 → 别把 66 永挂 */
                keepBig = (t68 - sNoSBSince < 1.2);
            }
        } else { sNoSBSince = 0; sMiniSince = 0; }
    } else { sNoSBSince = 0; sMiniSince = 0; }
    if (keepBig) compact = NO;
    /* ===== 2.9.70: 收缩途中的"让位硬判据" =====
       400 日志实锤: 展开→小岛这段播报按 268x60 → 231x52 → 189x37 递减,
       而 2.9.69 的交接逻辑在 sb=0 时会给 66 最多 1.2 秒宽限, 这颗 66 挂在
       展开态残留头像上、位置在屏幕中间 —— 用户看到的就是"返回小岛时专辑
       先从别的地方显示, 过一下才回到正常位置"。
       判据: 播报尺寸比上一拍明显变小(宽 -24 或 高 -12) 且不是"确认展开" →
       立刻按收缩处理, 不让 keepBig 保留大玻璃。展开动画只会变大, 不会误伤。 */
    if (ios17 && !smallArt && formNow != 0 && shrinkingForm) {
        compact = YES;
        keepBig = NO;
    }
    /* ===== 2.9.71: 过渡途中"这颗大头像就是岛上正在显示的那颗" —— 一律不拆 =====
       401 日志 + 视频实锤(20:53:50 展开 / 20:53:10 收回):
         · 播报停在过渡帧(-1), 宿主只有 158x56 / 132x41(小岛尺寸);
         · MRU 里却有一颗 66x66 的大头像贴在展开位 {{21.67,24},{66,66}};
         · 2.9.70 的"过渡帧按宿主尺寸让位"把它判成收缩 → 拆玻璃。
       拆掉玻璃时系统那几层又被我们藏着, 岛上直接变全黑, 两秒后才重建 ——
       用户看到的"展开从小一下变大""收回小岛专辑偏一下才正常"就是这个空洞。
       现在: 只要是 66 的大头像、又没有可见的小头像(sibling=0), 它就是岛上
       正在显示的那颗, 让它跟着岛体动画走 —— 不拆、不重铺、不换尺寸。
       上限 0.9 秒: 真正的"展开态残留 66"最多多留 0.9 秒, 之后回到原来的规则。 */
    BOOL holdBig74 = NO;
    {
        static CFAbsoluteTime sHoldBigT = 0;
        static __weak UIView *sHoldBigV = nil;
        /* 2.9.72: 只在"播报缺失/过期/过渡帧"(formNow<0)时挂住。formNow==1(取消
           确认停在小岛)时绝不挂 —— 那会在暂停(小岛 189x37)里留一颗 66 的专辑。 */
        BOOL holdBig = (ios17 && compact && !smallArt && !sibling && artSide >= 56.0
                        && formNow < 0);
        if (holdBig) {
            if (sHoldBigV != artwork) { sHoldBigV = artwork; sHoldBigT = CFAbsoluteTimeGetCurrent(); }
            if (CFAbsoluteTimeGetCurrent() - sHoldBigT > 0.9) holdBig = NO;
        } else { sHoldBigV = nil; sHoldBigT = 0; }
        holdBig74 = holdBig;
        if (holdBig) { compact = NO; keepBig = YES; }
    }
    BOOL expConfirmed = (formNow == 0);
    /* ===== 2.9.74: 半途区(小岛 ↔ 展开) —— 只让"一颗圆"淡入淡出 =====
       404 反馈三连: "切回小岛多了一个图层""展开大岛有个小专辑环绕转圈"
       "那个多出来的蒙版又显示出来了"。逐帧看下来都是同一条:
       这段 0.2~0.4 秒里两边的玻璃各画各的 ——
         · 展开: 小岛容器的玻璃不跟着系统淡出, 停在原地转圈(旋转开着);
         · 收回: 66 那颗玻璃被"先别拆"留住, 岛已经缩成小胶囊, 它还挂在里面。
       现在按宿主高度算一个 0→1 的系数: 宿主还在小岛尺寸时圆不可见, 长到展开尺寸
       才完全显现; 收回时反过来。整段不拆、不还原系统层(还原出来的就是那块
       "多出来的蒙版"), 也就不存在"从别处飞过来"。 */
    CGFloat hostH74 = ios17 ? diActivityHostHeight(artwork) : 0;
    BOOL mid74 = (ios17 && !smallArt && hostH74 > 48.0 && hostH74 < 172.0);
    BOOL grow74 = NO;
    {
        static CGFloat sPrevH74 = 0;
        if (mid74) grow74 = (sPrevH74 > 1.0 && hostH74 > sPrevH74 + 4.0);
        sPrevH74 = hostH74;
    }
    /* 小岛那颗(23)也要跟着交班: 宿主在过渡区时它的 alpha 从 1 降到 0 ——
       两颗圆交错淡入淡出, 就不会出现"大岛里还挂着一颗小的在转"。 */
    BOOL midZone74 = (ios17 && hostH74 > 48.0 && hostH74 < 172.0);
    if (mid74) {
        compact = !grow74;      /* 变大半途当展开(写 YES, SB 闭嘴), 变小半途当收缩 */
        keepBig = grow74;
    }
    /* 2.9.74.1: "先别拆"(holdBig)只允许在**展开方向**报展开 —— 它本来就是为了
       展开起手别两边同时放手。收回方向(播报在缩小 / 宿主没在长)时, 这颗 66 只是
       淡出中的残影, 不能继续把 expanded 续成 YES: 408 日志实锤收回后 SB 侧还在
       "MRU 已确认展开 → 立即让位"整整 0.9 秒, 小岛玻璃被压着不画, 画面上就是
       MRU 那颗 23 顶上来再交回 SB —— 用户看到的"收回卡一下、专辑偏一下"。 */
    BOOL expWrite74 = sized && !compact && (expConfirmed || artSide >= 56.0);
    if (holdBig74 && !grow74 && shrinkingForm) expWrite74 = NO;
    else if (holdBig74 && !grow74 && !expConfirmed && hostH74 > 0.5 && hostH74 < 100.0) expWrite74 = NO;
    if (ios17)
        /* 2.9.60: 只有"确认过的展开"才向 SB 报展开 —— 切歌瞬间 66 残留被判
           非收缩但还没过确认期, 这时若报 YES, SB 16 侧刚恢复的小岛玻璃会被
           退场 + 1.5 秒迟滞压住(表现为切歌没遮罩)。17 侧已不读这个标志。 */
        diMruWriteExpandState(expWrite74, artwork.bounds.size);
    else
        /* 3.0.88: 16 也走 "先问 SpringBoard" 那条, 判据仍是老的 "边长 >=38 算展开" */
        diMruWriteExpandSmart(formNow,
                              !(artwork.bounds.size.width >= 38.0 && artwork.bounds.size.height >= 38.0),
                              artwork.bounds.size);
    /* 2.8.78: 判定过程必须可观测 —— 否则"没遮上"到底是没注入、没素材、还是
       上下文校验挡掉, 全靠猜(325 日志已经吃过这个亏)。
       2.8.79: 上下文校验保留退让档(类不存在时放行并把真实祖先打出来)。 */
    BOOL ctx = NO;
    if (gDIActivityEnabled && gDIActivityShape && sized) {
        BOOL strictExists = (NSClassFromString(@"MRUActivityNowPlayingViewController") != nil);
        if (strictExists) {
            ctx = diActivityInNowPlaying(artwork);
        } else {
            UIViewController *vc = diActivityAncestorVC(artwork);
            NSString *cn = vc ? NSStringFromClass(vc.class) : @"";
            ctx = (cn.length == 0) || [cn containsString:@"NowPlaying"] || [cn containsString:@"Activity"];
        }
    }
    BOOL want = gDIActivityEnabled && gDIActivityShape && sized && ctx;
    UIImage *art = (want || state) ? diActivityArtworkImage(artwork) : nil;
    if (want && !art && !state.lastArt) {
        diMruReport(@"noart", [NSString stringWithFormat:@"%@ %@",
            NSStringFromClass(artwork.class), NSStringFromCGRect(artwork.bounds)]);
        diMruPostPayload(@"noart", NSStringFromClass(artwork.class));
        want = NO;
    }
    if (!want) { diActivityTeardown(artwork, state); return; }

    /* ===== 2.9.55: 17 收缩态里有两颗头像, 按尺寸分开处理 =====
       387 日志实锤(17, 宿主 189x37):
         · 11:02:47	MRUActivityAccessoryView[22x22] → artwork 23x23  ← 小岛真正显示的那颗
         · 11:02:49	MRUActivityAccessoryView[66x66] → artwork 66x66  ← 展开态那颗
       岛收回后, 展开那颗(66x66)还会被 layout 到, 玻璃跟着铺 66pt —— 这就是用户说的
       "切换下一首放大就回不去了"。所以: 小岛态只给 23 那颗画, 大的立刻拆掉。
       16 完全不进这条分支(compact 恒 false)。 */
    if (compact) {
        diMruWriteExpandState(NO, artwork.bounds.size);   /* 别让旧 YES 续期 */
        if (!smallArt) {
            /* ===== 2.9.74: 收缩半途 —— 让这颗圆跟着缩、跟着淡 =====
               2.9.73 的"先别拆"是把它整颗 66 留在原地(用户: "多了一个图层/蒙版");
               直接拆又会还原系统层(那块按展开尺寸摆, "大的在下面")。
               现在折中: 不拆、不还原, 只按宿主高度把 alpha 从 1 淡到 0,
               岛缩到小胶囊时这颗大玻璃已经看不见了, 剩下的交给小岛那颗。 */
            if (state && state.glass && ios17 && (mid74 || state.wasMid)) {
                CGFloat t = 0.0;
                if (mid74) t = (hostH74 - 48.0) / (172.0 - 48.0);
                t = MIN(MAX(t, 0.0), 1.0);
                if (fabs(state.glass.alpha - t) > 0.02) state.glass.alpha = t;
                if (state.systemLayer && !state.systemLayer.hidden) state.systemLayer.hidden = YES;
                if (state.shadow && !state.shadow.hidden) state.shadow.hidden = YES;
                if (mid74) state.wasMid = YES;
                return;      /* 不拆、不还原 —— 一还原就是那块"多出来的蒙版" */
            }
            /* 2.9.59: 回到"拆掉"(2.9.58 的"就地画 23"会错位 —— 391 日志
               可见={{21.5,21.5},{23,23}}, 那是 66 残留框的居中点, 不是原生专辑位置)。
               小岛的遮罩由那颗 23 头像负责, 这颗大头像没有确认过的展开证据就还原。 */
            if (state) diActivityTeardown(artwork, state);
            static CFAbsoluteTime sBig17T;
            if (CFAbsoluteTimeGetCurrent() - sBig17T > 5.0) {
                sBig17T = CFAbsoluteTimeGetCurrent();
                CGRect inWin = artwork.window
                    ? [artwork convertRect:artwork.bounds toView:artwork.window] : CGRectZero;
                diMruFileLog([NSString stringWithFormat:
                              @"小岛态: 拆掉展开残留的大头像 头像 %.0fx%.0f 屏幕%@ (文件=%d 小头像=%d)",
                              artwork.bounds.size.width, artwork.bounds.size.height,
                              NSStringFromCGRect(inWin), formNow, (int)sibling]);
            }
            return;
        }
        /* 2.9.58: 不再"拆别人的大玻璃" —— 那颗 66 现在也按 23 画, 拆了又会被重画,
           只会造成一帧闪烁。各自按小岛尺寸画即可。 */
        static CFAbsoluteTime sCmp17T; static CGSize sCmp17Sz;
        if (CFAbsoluteTimeGetCurrent() - sCmp17T > 8.0 || !CGSizeEqualToSize(sCmp17Sz, artwork.bounds.size)) {
            sCmp17T = CFAbsoluteTimeGetCurrent(); sCmp17Sz = artwork.bounds.size;
            diMruFileLog([NSString stringWithFormat:
                          @"小岛态: 给可见头像铺玻璃 头像 %.0fx%.0f (宿主判据=%d)",
                          artwork.bounds.size.width, artwork.bounds.size.height, formNow]);
        }
    }

    /* 2.9.63: 这条分支现在只在"播报缺失/过期"(formNow<0)且大头像无收缩证据时走,
       属于保守让位, 不再发生在真展开的第一帧。 */
    /* ===== 2.9.65: 展开动画的"过渡帧"不再拆玻璃 =====
       396: 展开途中宿主经过 209x40 → 240x70 这一段时, 播报两端都不匹配
       (m=0), MRU 读到"未知" → 走下面这条保守让位 → 把 66 的玻璃拆掉,
       系统原生(很小)那张露出来; 等宿主长到 280x120 才重新铺 66 ——
       用户看到的就是"展开到大的时候专辑很小然后才变大"(396 日志里这段
       最长能拖 0.3~0.5 秒, 所以只是"偶尔")。
       现在: 文件新鲜但尺寸卡在中间(=-1) → 认定是展开/收起的动画帧,
       保留现有玻璃继续走, 玻璃按头像自身 bounds 铺(见下面 box 那段)。
       只有"文件根本没有/已过期"(=-2)才按保守让位拆掉。 */
    if (ios17 && !smallArt && !compact && !expConfirmed && formNow != -1 && !keepBig) {
        if (state) diActivityTeardown(artwork, state);
        static CFAbsoluteTime sHoldT;
        if (CFAbsoluteTimeGetCurrent() - sHoldT > 5.0) {
            sHoldT = CFAbsoluteTimeGetCurrent();
            diMruFileLog([NSString stringWithFormat:
                          @"无播报: 大头像暂不铺玻璃(文件缺/过期) 头像 %.0fx%.0f 文件=%d",
                          artwork.bounds.size.width, artwork.bounds.size.height, formNow]);
        }
        return;
    }

    /* 2.9.36: 算"窗口" —— 祖先链 bounds 求交。收缩态 = 小岛左边那颗小圆的口子,
       展开态 = 头像本身 66x66。玻璃只铺这块窗口, 不会再被外层裁成一牙。 */
    NSMutableString *chain = [NSMutableString string];
    CGRect box = ios17 ? diActivityVisibleRect(artwork, chain) : artwork.bounds;
    if (box.size.width < 4 || box.size.height < 4) box = artwork.bounds;
    /* ===== 2.9.65: 展开途中不再按"可见窗口"收玻璃 =====
       396 日志实锤: 展开动画途中祖先 bounds 还在 189x37 → 407x201 之间长,
       diActivityVisibleRect 求交出来的窗口很小(过渡帧), 玻璃就按小窗口铺;
       动画一结束窗口补满, 玻璃才"变大" —— 用户: "展开到大的时候会触发
       专辑很小然后才变大"。播报为"展开"(0)或"过渡帧"(-1)时,
       直接按头像自己的 bounds 铺(展开态恒 66x66), 玻璃跟岛体一起缩放, 不再重铺。 */
    if (ios17 && (formNow == 0 || formNow == -1 || keepBig)) box = artwork.bounds;
    BOOL collapsed = ios17 && (MIN(box.size.width, box.size.height) < 42);
    /* ===== 2.9.70: 收缩态直接铺头像自己(修"返回小岛时专辑先从别处显示") =====
       400 日志里收缩过渡帧的祖先窗口会在 189x37 ↔ 268x60 之间跳动, 求交出来的
       box 原点是偏的, 玻璃就先画在偏右/偏上的位置, 稳定后才被系统布局拉回原位。
       收缩态真正显示专辑的就是这颗 23pt 头像本身, 它的 bounds 就是最终位置 ——
       直接满铺, 系统怎么动画都跟着走, 不再自己算窗口。 */
    if (ios17 && collapsed
        && artwork.bounds.size.width > 4.0 && artwork.bounds.size.height > 4.0
        && MIN(artwork.bounds.size.width, artwork.bounds.size.height) < 42.0) {
        box = artwork.bounds;
    }
    /* 16 保持 2.9.33 的老判据(按 bounds), 不用窗口 */
    if (ios17) diMruWriteExpandSmart(formNow, collapsed, box.size);
    if (collapsed && MIN(box.size.width, box.size.height) < 12) {
        /* 口子小到没法画(过渡帧) —— 这一帧撤掉, 免得留一条碎边 */
        if (state) diActivityTeardown(artwork, state);
        return;
    }
    static NSString *lastChain; static CGRect lastBox;
    if (ios17 && (!CGRectEqualToRect(lastBox, box) || ![lastChain isEqualToString:chain])) {
        lastBox = box; lastChain = [chain copy];
        diMruFileLog([NSString stringWithFormat:@"窗口 bounds=%@ 可见=%@ 收缩=%d 形=%d sb=%d 保大=%d 宿主=%.0fx%.0f | %@",
                      NSStringFromCGRect(artwork.bounds), NSStringFromCGRect(box),
                      (int)collapsed, formNow, gDIFormSB, (int)keepBig,
                      gDIFormW, gDIFormH, chain.length ? chain : @"(无收缩祖先)"]);
    }

    if (!state) {
        state = [DIActivityMaskState new];
        SEL shadowSel = NSSelectorFromString(@"artworkShadowView");
        if ([artwork respondsToSelector:shadowSel]) {
            id shadow = ((id (*)(id, SEL))objc_msgSend)(artwork, shadowSel);
            if ([shadow isKindOfClass:UIView.class]) {
                state.shadow = shadow;
                state.originalShadowHidden = [(UIView *)shadow isHidden];
            }
        }
        objc_setAssociatedObject(artwork, &kDIActivityMaskState, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIViewController *avc = diActivityAncestorVC(artwork);
        DLog(@"[真实专辑遮罩] 已接管 %@ %@ 祖先=%@",
             NSStringFromClass(artwork.class), NSStringFromCGRect(artwork.bounds),
             avc ? NSStringFromClass(avc.class) : @"(无)");
        diMruReport(@"hit", [NSString stringWithFormat:@"%@ %@ 祖先=%@",
            NSStringFromClass(artwork.class), NSStringFromCGRect(artwork.bounds),
            avc ? NSStringFromClass(avc.class) : @"(无)"]);
        diMruPostPayload(@"hit", [NSString stringWithFormat:@"%@_%@", NSStringFromClass(artwork.class),
            NSStringFromCGRect(artwork.bounds)]);
        diMruFileLog([NSString stringWithFormat:@"hit %@ %@ 祖先=%@",
            NSStringFromClass(artwork.class), NSStringFromCGRect(artwork.bounds),
            avc ? NSStringFromClass(avc.class) : @"(无)"]);
        gDIActivityHit++;
    }
    if (!state.glass) {
        /* 尺寸就是这张专辑视图自己的 bounds(不是 artworkFrame) —— 形状铺满整个头像,
           不会再出现"变小"的观感 */
        UIView *glass = [UIView new];
        glass.userInteractionEnabled = NO;
        glass.backgroundColor = UIColor.clearColor;
        glass.clipsToBounds = YES;
        glass.layer.allowsEdgeAntialiasing = YES;
        /* ===== 2.9.73: 玻璃"粘"在头像上, 跟着头像自己的 bounds 一起长/缩 =====
           403 视频逐帧: 展开时头像(和它的父容器 MRUActivityAccessoryView)是 22 → 66
           连续变大的, 但玻璃 frame 只在我们 0.1 秒一拍的扫描里改 —— 岛已经长满了,
           玻璃还停在 23, 下一拍才跳到 66: 用户看到的"专辑小了一下然后变大"。
           打开 autoresizing 后, 头像 bounds 每一帧变, UIKit 就在**同一次布局**里
           把玻璃一起缩放(和系统自己那些子视图一模一样), 玻璃再也不会慢半拍。 */
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        UIImageView *img = [UIImageView new];
        img.userInteractionEnabled = NO;
        img.contentMode = UIViewContentModeScaleAspectFill;
        img.clipsToBounds = YES;
        img.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        UIImageView *shape = [UIImageView new];
        shape.userInteractionEnabled = NO;
        shape.contentMode = UIViewContentModeScaleToFill;
        shape.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        img.maskView = shape;               /* 遮罩挂在图上: 转玻璃时图与形状一起转 */
        [glass addSubview:img];
        state.glass = glass; state.glassImage = img; state.glassMask = shape;
        SEL lsel = NSSelectorFromString(@"artworkLayer");
        if ([artwork respondsToSelector:lsel]) {
            @try {
                id l = ((id (*)(id, SEL))objc_msgSend)(artwork, lsel);
                if ([l isKindOfClass:CALayer.class]) {
                    state.systemLayer = (CALayer *)l;
                    state.systemLayerHidden = ((CALayer *)l).hidden;
                }
            } @catch (__unused NSException *e) {}
        }
        [artwork addSubview:glass];
        diISRegisterGlass(glass);
        diISMRUApply(artwork, glass);   /* 3.0.85: 这块玻璃交给 MRU 侧岛特效(律动抓它, 粒子插到头像背后) */
        diMruFileLog([NSString stringWithFormat:@"glass 创建 bounds=%@ 系统层=%@",
            NSStringFromCGRect(artwork.bounds), state.systemLayer ? @"已找到" : @"无"]);
    }
    /* 3.0.88: 尺寸改走 bounds + center。
       以前写 frame: transform 非单位矩阵(岛专辑律动)时 frame 是"变换后的外框",
       写回去 UIKit 会反过来改 bounds —— 越写越小, 律动像卡住; 3.0.87 于是让路,
       结果尺寸干脆不跟系统走了(展开时玻璃停在 23pt 又带着放大, 压到 66pt 专辑上,
       就是 494 说的"展开又多一块蒙版")。bounds/center 与 transform 正交, 两边都能写。 */
    CGRect wantB = CGRectMake(0, 0, box.size.width, box.size.height);
    CGPoint wantC = CGPointMake(CGRectGetMidX(box), CGRectGetMidY(box));
    if (!CGSizeEqualToSize(state.glass.bounds.size, wantB.size)
        || !CGPointEqualToPoint(state.glass.center, wantC)) {
        state.glass.bounds = wantB;
        state.glass.center = wantC;
        state.glass.layer.cornerRadius = 0;
        static CGFloat lastW, lastH; static NSString *lastCN;
        NSString *cn = NSStringFromClass(artwork.superview.class);
        if (fabs(lastW - box.size.width) > 0.5 || fabs(lastH - box.size.height) > 0.5 || ![lastCN isEqualToString:cn]) {
            lastW = box.size.width; lastH = box.size.height; lastCN = cn;
            diMruFileLog([NSString stringWithFormat:@"玻璃铺到 bounds=%@ 玻璃=%@ 父=%@",
                          NSStringFromCGRect(artwork.bounds), NSStringFromCGRect(box), cn]);
        }
    }
    if (!CGRectEqualToRect(state.glassImage.frame, state.glass.bounds)) state.glassImage.frame = state.glass.bounds;
    /* 2.9.36: 收缩态窗口是竖长条(约 26x34), 形状按比例居中缩放, 不把圆压成椭圆;
       展开态窗口就是正方形, 维持原来的铺满行为, 不动 16 上已经调好的观感。
       ===== 2.9.74.2: 这条保护对 16 也生效 =====
       16 上 collapsed 恒为 NO(判据带 ios17), 而 16 小岛右侧那颗专辑的窗口实测是
       45x22 / 26x22 —— 形状素材被 ScaleToFill 直接拉到窗口上, 圆就被横向拉成
       椭圆的"扁专辑"(用户 409 反馈, 16 也有)。现在不再看形态标志: 窗口不是正方形
       就取短边做正方形, 素材在其中等比居中(正圆素材 → 正圆, 任何素材都不会变形);
       正方形窗口(展开态)照旧铺满, 观感一点没变。 */
    CGRect mf = state.glassImage.bounds;
    if (collapsed || fabs(mf.size.width - mf.size.height) > 1.0) {
        CGFloat side = MIN(mf.size.width, mf.size.height);
        CGRect sq = CGRectMake(mf.origin.x + (mf.size.width - side) * 0.5,
                               mf.origin.y + (mf.size.height - side) * 0.5, side, side);
        mf = diAspectFitRect(state.glassMask.image ? state.glassMask.image.size : CGSizeZero, sq);
    }
    if (!CGRectEqualToRect(state.glassMask.frame, mf)) {
        static CFAbsoluteTime sShapeT;
        if (CFAbsoluteTimeGetCurrent() - sShapeT > 6.0) {
            sShapeT = CFAbsoluteTimeGetCurrent();
            diMruFileLog([NSString stringWithFormat:@"形状等比: 窗口 %@ → 形状 %@ (不拉扁)",
                          NSStringFromCGRect(state.glassImage.bounds), NSStringFromCGRect(mf)]);
        }
        state.glassMask.frame = mf;
    }
    if (art && state.glassImage.image != art) { state.glassImage.image = art; state.lastArt = art; }
    if (state.glassMask.image != gDIActivityShape) state.glassMask.image = gDIActivityShape;
    if (artwork.subviews.lastObject != state.glass) [artwork bringSubviewToFront:state.glass];
    /* 2.8.83: 彻底藏系统那张 —— 每次 apply 都做(系统会重建子视图), 只在新藏到东西时打日志 */
    {
        NSUInteger before = state.hiddenViews.count;
        BOOL maskBefore = state.maskSaved;
        UIView *sysMask = artwork.maskView;
        diActivityHideSystem(artwork, state);
        if (state.hiddenViews.count != before || (state.maskSaved && !maskBefore)) {
            diMruFileLog([NSString stringWithFormat:@"hide 系统子视图=%lu mask=%@ clips=%d 圆角=%.1f",
                (unsigned long)state.hiddenViews.count,
                sysMask ? NSStringFromClass(sysMask.class) : @"无",
                (int)state.savedClips, state.savedCorner]);
        }
    }
    if (state.systemLayer && !state.systemLayer.hidden) state.systemLayer.hidden = YES;
    if (state.shadow && !state.shadow.hidden) state.shadow.hidden = YES;

    BOOL rotOn = NO, rev = NO; double speed = 45.0;
    diMruRotParams(&rotOn, &rev, &speed);
    if (!rotOn) {
        if ([state.glass.layer animationForKey:@"di.spin"]) [state.glass.layer removeAnimationForKey:@"di.spin"];
        state.spinSpeed = 0;
    } else if (state.spinSpeed != speed || state.spinRev != rev
               || ![state.glass.layer animationForKey:@"di.spin"]) {
        [state.glass.layer removeAnimationForKey:@"di.spin"];
        CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        a.fromValue = @(rev ? 6.283185307179586 : 0.0);
        a.toValue   = @(rev ? 0.0 : 6.283185307179586);
        a.duration = 360.0 / MAX(fabs(speed), 1.0);
        /* 3.0.39: 相位续上 —— 以前每次重挂(玻璃重建 / 拨开关 / 速度重读)都从 0° 开始,
           画面就是"转到一半突然跳回 12 点"。现在按全局时钟取起始相位。 */
        {
            static CFTimeInterval epoch = 0;
            CFTimeInterval tn = CACurrentMediaTime();
            if (epoch <= 0) epoch = tn;
            a.beginTime = tn - fmod(tn - epoch, a.duration);
        }
        a.repeatCount = HUGE_VALF;
        a.removedOnCompletion = NO;
        a.fillMode = kCAFillModeBoth;
        a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
        [state.glass.layer addAnimation:a forKey:@"di.spin"];
        diMruSpinRegister355(state.glass.layer);
        state.spinSpeed = speed; state.spinRev = rev;
        diMruFileLog([NSString stringWithFormat:@"spin 开=%@ 速度=%.0f°/s 反转=%d", rotOn ? @"是" : @"否", speed, rev]);
    }
    /* ===== 2.9.74.1: 半途区按宿主高度淡入, 但**展开方向恒全显** =====
       2.9.74 原来是 66 玻璃 alpha = t(0→1): 展开起手宿主刚过 48 时 alpha≈0,
       66 玻璃几乎透明, 后面那块系统原生模糊图就透出来了 —— 视频逐帧(408 的
       f43~f45)里"先显示空白/模糊专辑、然后才清晰"整段就是这么来的。
       现在: 展开(growing)方向 66 恒 alpha=1, 系统原生从一开始就被盖住;
       只有"确认在缩小"(shrinkingForm)时才按 t 淡出。小岛那颗(23)照旧随岛长大
       淡出, 它的位置本来就会被 66 取代。 */
    if (midZone74) {
        CGFloat t = (hostH74 - 48.0) / (172.0 - 48.0);
        t = MIN(MAX(t, 0.0), 1.0);
        CGFloat a;
        if (smallArt)          a = 1.0 - t;
        else if (shrinkingForm) a = t;
        else if (hostH74 >= 80.0) a = 1.0;   /* 卡片已够大: 66 全显, 原生模糊不透出 */
        else                   a = t;        /* 极小阶段由小岛那颗盖着, 不会空 */
        if (fabs(state.glass.alpha - a) > 0.02) state.glass.alpha = a;
        if (!smallArt) state.wasMid = YES;
    } else {
        if (state.glass.alpha < 0.999) state.glass.alpha = 1.0;
        if (!smallArt) state.wasMid = NO;
    }
    /* 3.0.87: 每次都喂一遍绑定 —— 玻璃创建那一刻 bounds 可能还是 0(还没 layout),
       只在那时绑一次的话小岛永远绑不上, 又是"完全没效果"。 */
    @try { diISMRUApply(artwork, state.glass); } @catch (__unused NSException *e) {}
    diMruReport(@"apply", [NSString stringWithFormat:@"%@ 旋转=%@", NSStringFromCGRect(box),
        rotOn ? [NSString stringWithFormat:@"%.0f°/s", speed] : @"关"]);
}

/* ===== 2.8.85: 展开定义 —— 展开岛的歌词/歌名位置与大小 =====
   为什么在 MRU 进程做: 展开音乐岛(407x202)整块是 MediaRemoteUI 的远程视图,
   SpringBoard 拿到的只有一块门户画面, 里面没有一个可操作的 UILabel。
   参数走 SpringBoard 导出的 params.plist(etOn/etX/etY/etScale), 这里读到后
   把控制器视图里的文字层统一做"整组缩放 + 平移":
     · 以整组文字的并集中心为锚点缩放(字号一起变, 相对位置不变);
     · 平移量就是设置页里的左右/上下偏移;
     · 每层都记录原始 center/transform, 关掉开关立刻还原。 */
typedef struct { BOOL on; CGFloat x, y, scale; BOOL hideRoute; BOOL ecOn; BOOL ecFlow; } DIExpTextParams;
static NSArray<UIColor *> *gExpEcColors;
static void diMruExpandTextParams(DIExpTextParams *p) {
    static BOOL cOn; static CGFloat cX, cY, cScale = 100.0; static BOOL cHide;
    static BOOL cEcOn, cEcFlow; static NSString *cEcRaw;
    static CFAbsoluteTime last; static NSString *lastSig;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (last == 0 || now - last > 1.0) {
        last = now;
        NSString *path = [diMruSelfDir() stringByAppendingPathComponent:@"params.plist"];
        NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
        NSString *sig = [NSString stringWithFormat:@"%@_%@", attr[NSFileModificationDate], attr[NSFileSize]];
        if (![sig isEqual:lastSig]) {
            lastSig = sig;
            NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:path];
            if ([d isKindOfClass:NSDictionary.class]) {
                cOn = [d[@"etOn"] boolValue];
                cX = [d[@"etX"] doubleValue];
                cY = [d[@"etY"] doubleValue];
                cScale = [d[@"etScale"] doubleValue];
                cHide = [d[@"hideRoute"] boolValue];
                cEcOn = [d[@"ecOn"] boolValue];
                cEcFlow = [d[@"ecFlow"] boolValue];
                NSString *raw = [d[@"ecColors"] isKindOfClass:NSString.class] ? d[@"ecColors"] : @"";
                if (![raw isEqualToString:cEcRaw ?: @""]) {
                    cEcRaw = [raw copy];
                    NSMutableArray<UIColor *> *arr = [NSMutableArray array];
                    for (NSString *h in [raw componentsSeparatedByString:@","]) {
                        NSString *t = [h stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                        if (t.length < 6) continue;
                        UIColor *c = diColorFromHex(t);
                        if (c) [arr addObject:c];
                    }
                    gExpEcColors = arr.count ? arr : nil;
                }
                if (cScale < 50) cScale = 50;
                if (cScale > 200) cScale = 200;
            }
        }
    }
    p->on = cOn; p->x = cX; p->y = cY; p->scale = cScale / 100.0;
    p->hideRoute = cHide;
    p->ecOn = cEcOn; p->ecFlow = cEcFlow;
}
/* 2.8.87: 不再记录 center —— 位置改成"以系统布局的左上角为锚点"换算进 transform,
   这样每次布局都从系统原值重算, 不会越积越偏, 也不会因为头部宽度变了而整体漂移。 */
static NSHashTable<UIView *> *gDIActivityTexts;
static char kDIExpBaseCenterKey;
/* 2.8.89: 展开岛文字的固定落点 —— 第一次稳定展开时记下, 之后不再随系统布局变
   2.8.90: 落点落盘到 MRU 自己的容器 —— 软注销会重启这个进程, 只存内存的话
   重启后 anchor 丢失, 又按系统布局重记一次, 用户看到的就是"回原样"。 */
static CGPoint gDIExpAnchor;
static BOOL gDIExpAnchorValid;
static CGSize gDIExpAnchorRoot;
static NSString *diTextAnchorPath(void) {
    NSString *d = diMruSelfDir();
    return d.length ? [d stringByAppendingPathComponent:@"text_anchor.plist"] : nil;
}
static void diTextAnchorLoadOnce(void) {
    static BOOL tried;
    if (tried || gDIExpAnchorValid) return;
    tried = YES;
    NSString *p = diTextAnchorPath();
    NSDictionary *d = p ? [NSDictionary dictionaryWithContentsOfFile:p] : nil;
    if ([d isKindOfClass:NSDictionary.class]) {
        gDIExpAnchor = CGPointMake([d[@"x"] doubleValue], [d[@"y"] doubleValue]);
        gDIExpAnchorValid = YES;
    }
}
/* 时间戳(01:23 / -0:45)不是歌词, 不参与移动 */
static BOOL diTextIsClock(NSString *t) {
    if (!t.length) return NO;
    static NSRegularExpression *re;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        re = [NSRegularExpression regularExpressionWithPattern:@"^\\s*-?\\d{1,2}:\\d{2}\\s*$"
                                                       options:0 error:NULL];
    });
    return [re firstMatchInString:t options:0 range:NSMakeRange(0, t.length)] != nil;
}
static BOOL diTextHasLabelChild(UIView *v, int depth) {
    if (depth < 0) return NO;
    for (UIView *c in v.subviews) {
        if ([c isKindOfClass:UILabel.class]) return YES;
        if (diTextHasLabelChild(c, depth - 1)) return YES;
    }
    return NO;
}
static BOOL diTextIsCandidate(UIView *v, UIView *root) {
    if (!v || v == root || v.hidden || v.alpha < 0.05 || !v.window) return NO;
    CGSize s = v.bounds.size;
    /* 2.8.86: 放宽到 12x6 ~ 90 高 —— 歌词常是 20~40 高的多行容器,
       上一版卡在 60, MRU 里稍微大一点的文字块整块被漏掉。 */
    if (s.width < 12 || s.height < 6 || s.height > 90) return NO;
    NSString *cn = NSStringFromClass(v.class);
    /* 2.8.91: 头部容器整块可能比 root 还宽(338 日志里 root 185 / header 231),
       以前这条"不能超过 root 96%"把它挡掉了, 于是整轮找不到头部, 一条 text 都不出。
       头部容器例外放行, 其余仍限制, 避免把整块背景当成文字。 */
    BOOL headerLike = [cn containsString:@"Header"];
    if (!headerLike && s.width > root.bounds.size.width * 0.96) return NO;
    BOOL isUILabel = [v isKindOfClass:UILabel.class];
    BOOL nameLike = [cn containsString:@"Label"] || [cn containsString:@"Text"]
                 || headerLike || [cn containsString:@"Marquee"];
    if (!isUILabel && !nameLike) return NO;
    /* 自定义容器(标题+歌词的竖排栈)也收 —— 但必须真的装着文字, 否则可能误伤图标容器 */
    if (!isUILabel && ![cn containsString:@"Label"] && !diTextHasLabelChild(v, 3)) return NO;
    if (isUILabel && diTextIsClock(((UILabel *)v).text)) return NO;
    return YES;
}
static void diActivityTextRestore(void) {
    if (!gDIActivityTexts) return;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    for (UIView *v in gDIActivityTexts.allObjects) {
        if (!CGAffineTransformIsIdentity(v.transform)) v.transform = CGAffineTransformIdentity;
        NSDictionary *b = objc_getAssociatedObject(v, &kDIExpBaseCenterKey);
        if ([b isKindOfClass:NSDictionary.class]) {
            id sv = b[@"sv"];
            CGPoint pc = [sv isKindOfClass:NSValue.class] ? [sv CGPointValue] : v.center;
            if (fabs(v.center.x - pc.x) > 0.3 || fabs(v.center.y - pc.y) > 0.3) v.center = pc;
        }
        objc_setAssociatedObject(v, &kDIExpBaseCenterKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction commit];
    [gDIActivityTexts removeAllObjects];
}
/* 3.2.15: 展开文字上色的正确做法 ——
   528 反馈"开了文字颜色歌词锁住不切换 / 切换时位置跳一下又归位"的根因:
   ① 旧 restore 把第一次抓到的 attributedText 整段写回, 系统换了歌词之后一还原就把
      旧歌词盖回去, 于是歌词"锁死";
   ② 每轮布局 + 60ms 流光定时器都无条件重写 attributedText, 触发 UILabel 反复失效/
      重排, 打断系统的歌词转场(看起来像卡住), 还让头部容器每次都被顶一下;
   ③ 位置应用里每次先把 transform 复位再重算, 同样在动画块里制造多余布局。
   现在: 快照按"当前文字"建(文字变了就重拍系统原样), 还原时文字对不上就绝不动它;
   同一文字同一配色签名不重复写; 文字切场动画期间跳过重写, 下一拍补上。 */
static NSHashTable<UILabel *> *gDIExpColored;
static BOOL gDIExpForce = NO;
static BOOL gDIExpInSet = NO;
static char kDIExpTextOrigKey;
static char kDIExpTextSigKey;
static NSDictionary *diExpSnapshotLabel(UILabel *lb) {
    NSString *text = lb.attributedText.length ? lb.attributedText.string : (lb.text ?: @"");
    NSAttributedString *attr = lb.attributedText.length ? [lb.attributedText copy] : nil;
    UIColor *color = lb.textColor ?: [UIColor whiteColor];
    return @{@"text": text ?: @"", @"color": color, @"attr": attr ?: [NSNull null]};
}
static void diExpRestoreOneLabel(UILabel *lb) {
    if (!lb) return;
    NSDictionary *m = objc_getAssociatedObject(lb, &kDIExpTextOrigKey);
    if ([m isKindOfClass:NSDictionary.class]) {
        NSString *cur = lb.attributedText.length ? lb.attributedText.string : (lb.text ?: @"");
        /* 只有当前文字还是我们上色时那一行, 才还原成系统原属性;
           系统已经换了新歌词就绝不能再把旧 attributedText 写回去(歌词锁死根因)。 */
        if ([cur isEqualToString:(m[@"text"] ?: @"")]) {
            id attr = m[@"attr"];
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            if ([attr isKindOfClass:NSAttributedString.class]) {
                lb.attributedText = attr;
            } else {
                if (lb.attributedText.length) lb.text = cur;
                id c = m[@"color"];
                if ([c isKindOfClass:UIColor.class]) lb.textColor = c;
            }
            [CATransaction commit];
        }
    }
    objc_setAssociatedObject(lb, &kDIExpTextOrigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(lb, &kDIExpTextSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void diActivityTextColorRestore(void) {
    if (!gDIExpColored) return;
    for (UILabel *lb in gDIExpColored.allObjects) diExpRestoreOneLabel(lb);
    [gDIExpColored removeAllObjects];
}
static void diExpFlowTimerStart(void);
/* 给一个标签上色。advanceFlow=NO 时只在"文字变了/还没上过色/配置变了"才写,
   防止布局回调里反复重写 attributedText 触发自激布局。 */
static BOOL diExpColorOneLabel(UILabel *lb, NSArray<UIColor *> *cs, CGFloat phase, BOOL advanceFlow) {
    if (!lb) return NO;
    if (gDIExpInSet) return NO;
    if (lb.hidden || lb.alpha < 0.05) return NO;
    if (!lb.window && !lb.superview) return NO;
    NSString *cur = lb.attributedText.length ? lb.attributedText.string : (lb.text ?: @"");
    if (!cur.length) return NO;
    NSMutableDictionary *m = objc_getAssociatedObject(lb, &kDIExpTextOrigKey);
    BOOL fresh = NO;
    if (![m isKindOfClass:NSMutableDictionary.class]) {
        m = [diExpSnapshotLabel(lb) mutableCopy];
        m[@"freshAt"] = @(CFAbsoluteTimeGetCurrent());
        objc_setAssociatedObject(lb, &kDIExpTextOrigKey, m, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        fresh = YES;
    } else if (![m[@"text"] isEqualToString:cur]) {
        NSDictionary *nf = diExpSnapshotLabel(lb);
        [m setDictionary:nf];
        m[@"freshAt"] = @(CFAbsoluteTimeGetCurrent());
        objc_setAssociatedObject(lb, &kDIExpTextSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        fresh = YES;
    }
    /* 歌词刚换行的 0.35s 内如果系统正在做转场动画, 先不打断它(到点会补上;
       只短暂避让, 不会因为标签身上有常驻动画而永远不上色)。 */
    if (!gDIExpForce && fresh && lb.layer.animationKeys.count > 0
        && CFAbsoluteTimeGetCurrent() - [m[@"freshAt"] doubleValue] < 0.35) return NO;
    NSString *oldSig = objc_getAssociatedObject(lb, &kDIExpTextSigKey);
    if (!fresh && !advanceFlow && oldSig.length) return NO;   /* 同一行同配色已上过, 跳过 */
    if (!cs.count) cs = @[gNotifyColor ?: [UIColor whiteColor]];
    NSMutableString *csig = [NSMutableString string];
    for (UIColor *c in cs) [csig appendString:diHexFromUIColor(c) ?: @"-"];
    NSString *sig = [NSString stringWithFormat:@"%@|%@|%.0f", cur, csig, phase * 100.0];
    if ([sig isEqualToString:oldSig ?: @""]) return NO;

    NSAttributedString *base = m[@"attr"];
    NSMutableAttributedString *as;
    if ([base isKindOfClass:NSAttributedString.class] && base.length == cur.length) {
        as = [base mutableCopy];
    } else {
        as = [[NSMutableAttributedString alloc] initWithString:cur];
        if (lb.font) [as addAttribute:NSFontAttributeName value:lb.font range:NSMakeRange(0, cur.length)];
        id oc = m[@"color"];
        if ([oc isKindOfClass:UIColor.class]) [as addAttribute:NSForegroundColorAttributeName value:oc range:NSMakeRange(0, cur.length)];
        if (lb.textAlignment != NSTextAlignmentNatural) {
            NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
            ps.alignment = lb.textAlignment;
            [as addAttribute:NSParagraphStyleAttributeName value:ps range:NSMakeRange(0, cur.length)];
        }
    }
    if (cs.count == 1) {
        [as addAttribute:NSForegroundColorAttributeName value:cs[0] range:NSMakeRange(0, cur.length)];
    } else {
        __block NSUInteger idx = 0;
        NSUInteger total = MAX((NSUInteger)1, cur.length - 1);
        [cur enumerateSubstringsInRange:NSMakeRange(0, cur.length)
                                options:NSStringEnumerationByComposedCharacterSequences
                             usingBlock:^(NSString *sub, NSRange r, NSRange er, BOOL *stop) {
            CGFloat t = (CGFloat)idx / (CGFloat)total + phase;
            [as addAttribute:NSForegroundColorAttributeName value:diColorAt(cs, t) range:r];
            idx += r.length;
        }];
    }
    BOOL prevInSet = gDIExpInSet;
    gDIExpInSet = YES;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    lb.attributedText = as;
    [CATransaction commit];
    gDIExpInSet = prevInSet;
    objc_setAssociatedObject(lb, &kDIExpTextSigKey, sig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(lb, &kLabelFlowMask, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
}
/* 3.3.0/3.2.15: 展开颜色 —— 展开岛(放歌时)文字按「字体颜色」色表上色。
   targets 传入当前头部容器集合; 所有扫到的标签都登记进 gDIExpColored,
   之后由 0.1s 定时器负责歌词变化重拍/流光相位推进。 */
static void diActivityTextColorApply(NSArray<UIView *> *targets, BOOL advanceFlow) {
    if (!gExpEcColors.count) return;
    if (!gDIExpColored) gDIExpColored = [NSHashTable weakObjectsHashTable];
    DIExpTextParams pp; diMruExpandTextParams(&pp);
    if (!pp.ecOn) return;
    CGFloat phase = pp.ecFlow ? (CGFloat)fmod(CFAbsoluteTimeGetCurrent() / 2.5, 1.0) : 0.0;
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    NSMutableArray<UIView *> *stack = [NSMutableArray array];
    for (UIView *t in targets) if (t) [stack addObject:t];
    NSUInteger budget = 600;
    while (stack.count && budget--) {
        UIView *v = stack.lastObject; [stack removeLastObject];
        if ([v isKindOfClass:UILabel.class]) {
            UILabel *lb = (UILabel *)v;
            if (lb.text.length || lb.attributedText.length) [labels addObject:lb];
        }
        for (UIView *c in v.subviews) [stack addObject:c];
    }
    for (UILabel *lb in labels) {
        [gDIExpColored addObject:lb];
        diExpColorOneLabel(lb, gExpEcColors, phase, advanceFlow);
    }
    diExpFlowTimerStart();
}

/* 3.3.1/3.2.15: 定时器(0.1s): 开流光时推进相位; 关流光时只做轻量兜底 ——
   系统换歌词后如果恰好错过布局回调, 这里按"文字变了"补上色, 并且不会重复写。 */
static dispatch_source_t gExpFlowTimer;
static void diExpFlowTimerStart(void) {
    if (gExpFlowTimer) return;
    dispatch_queue_t q = dispatch_get_main_queue();
    gExpFlowTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, q);
    dispatch_source_set_timer(gExpFlowTimer, dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC),
                              100 * NSEC_PER_MSEC, 20 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(gExpFlowTimer, ^{
        @autoreleasepool {
            if (!gExpEcColors.count) return;
            DIExpTextParams pp; diMruExpandTextParams(&pp);
            if (!pp.ecOn) return;
            if (!gDIExpColored || !gDIExpColored.count) return;
            CGFloat phase = pp.ecFlow ? (CGFloat)fmod(CFAbsoluteTimeGetCurrent() / 2.5, 1.0) : 0.0;
            NSArray *arr = [gDIExpColored allObjects];
            for (UILabel *lb in arr) {
                if (!lb.window) continue;
                diExpColorOneLabel(lb, gExpEcColors, phase, pp.ecFlow);
            }
        }
    });
    dispatch_resume(gExpFlowTimer);
}

/* ===== 2.8.93: 隐藏投送(AirPlay / 输出设备)按钮 =====
   用户圈的是展开岛右下角那颗投送按钮。它和歌词一样活在 MediaRemoteUI 的远程内容里,
   SpringBoard 侧只有一块门户画面, 拿不到按钮, 所以在 MRU 进程里做:
   找到那颗按钮直接 hidden —— 它一透明, 底下自绘的视频/背景层就整块露出来,
   视觉上等于给那一块单贴了一层。关掉开关按原状恢复(记着原来是不是已经隐藏过)。 */
static NSHashTable<UIView *> *gDIRouteViews;
static char kDIRouteOrigHidden;
/* 341 日志: 名字先命中了 MPRouteLabel(36x13 的"设备名"小字), 把真正要藏的
   MRUTransportButton(44x44@365,131) 顶掉了 —— 结果那颗按钮还在。
   现在只认"按钮类"视图(UIControl / 类名带 Button / 带手势), 标签一律不算。 */
static BOOL diRouteIsButtonish(UIView *v) {
    if ([v isKindOfClass:UIControl.class]) return YES;
    if ([NSStringFromClass(v.class).lowercaseString containsString:@"button"]) return YES;
    if (v.gestureRecognizers.count > 0) return YES;
    return NO;
}
static BOOL diRouteNameHit(UIView *v) {
    if (!diRouteIsButtonish(v)) return NO;
    NSString *cn = NSStringFromClass(v.class).lowercaseString;
    NSString *lab = v.accessibilityLabel.lowercaseString ?: @"";
    BOOL nameYes = ([cn containsString:@"route"] || [cn containsString:@"airplay"]
                    || [cn containsString:@"airtunes"] || [cn containsString:@"outputdevice"]
                    || [lab containsString:@"airplay"] || [lab containsString:@"route"]
                    || [lab containsString:@"投送"] || [lab containsString:@"输出"]);
    if (!nameYes) return NO;
    CGSize sz = v.bounds.size;
    /* 只认"按钮大小"的 —— 免得把整行容器/标题一起藏了 */
    if (sz.width > 0 && sz.height > 0 && (sz.width > 90 || sz.height > 90)) return NO;
    return YES;
}
/* 3.0.23: 那颗投送按钮底下还有一层独立的"圆底"(半透明灰圆, 436 截图里箭头指的
   就是它)。它跟按钮是兄弟或包一层的轻量容器, 只把按钮 hidden 的话图标没了、圆还在。
   这里按"同中心 + 同量级"把光环一起带上; 判据很窄(中心差 ≤12pt, 边长 0.5~2.2 倍),
   整行容器/整卡不会被误伤。 */
static void diRouteHideHalo(UIView *hit) {
    if (!hit || !hit.superview) return;
    CGSize hs = hit.bounds.size;
    CGFloat side = MAX(hs.width, hs.height);
    if (side < 8.0) side = 44.0;
    CGPoint hcW = [hit convertPoint:CGPointMake(CGRectGetMidX(hit.bounds),
                                               CGRectGetMidY(hit.bounds)) toView:nil];
    NSMutableArray<UIView *> *extra = [NSMutableArray array];
    void (^consider)(UIView *, CGFloat) = ^(UIView *v, CGFloat cap) {
        if (!v || v == hit) return;
        if (!v.window || v.hidden) return;
        CGSize s = v.bounds.size;
        if (s.width < 8.0 || s.height < 8.0) return;
        CGFloat mx = MAX(s.width, s.height), mn = MIN(s.width, s.height);
        if (mx > side * cap) return;          /* 太大: 整行 / 整卡容器 */
        if (mn < side * 0.5) return;          /* 太扁: 分隔线 / 进度条 */
        CGPoint c = [v convertPoint:CGPointMake(CGRectGetMidX(v.bounds),
                                                CGRectGetMidY(v.bounds)) toView:nil];
        if (fabs(c.x - hcW.x) > 12.0 || fabs(c.y - hcW.y) > 12.0) return;
        if (![extra containsObject:v]) [extra addObject:v];
    };
    UIView *p = hit.superview;
    for (int i = 0; p && i < 3; i++, p = p.superview) {
        CGFloat cap = (i == 0) ? 2.2 : 1.6;
        for (UIView *sib in p.subviews) consider(sib, cap);
        consider(p, cap);
    }
    NSMutableString *names = [NSMutableString string];
    for (UIView *v in extra) {
        [names appendFormat:@"%@(%.0fx%.0f) ", NSStringFromClass(v.class),
         v.bounds.size.width, v.bounds.size.height];
        if ([gDIRouteViews containsObject:v]) { if (!v.hidden) v.hidden = YES; continue; }
        objc_setAssociatedObject(v, &kDIRouteOrigHidden, @(v.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [gDIRouteViews addObject:v];
        v.hidden = YES;
    }
    if (names.length) {
        static NSString *lastNames;
        if (![names isEqualToString:lastNames ?: @""]) {
            lastNames = [names copy];
            diMruFileLog([NSString stringWithFormat:@"route 光环一起隐藏: %@", names]);
        }
    }
}

/* 3.0.111: 播放控制键绝不能被当成"投送"藏掉。
   480 之后一直有"点了下一首, 有几率按钮就不见了, 再点一下又出来"的反馈。
   根因: 位置兜底的判据是"右下角(x>73%宽, y>52%高) + 20~80pt 按钮",
   而 4×1 / 3×2 的传送栏里, **下一首正好落在 70%~80% 宽度、下半区**, 完全符合;
   名字判据一旦没命中(布局重排、动画中间帧、label 还没写), 兜底就把下一首
   当投送藏了 —— 还会被 diRouteHideHalo 连带藏掉周围那颗圆底。
   现在两道路障: ① 播放控制语义直接排除; ② 位置阈值收紧到"贴右边"。 */
static BOOL diRouteIsPlaybackControl(UIView *v) {
    if (!v) return NO;
    NSString *cn = NSStringFromClass(v.class).lowercaseString;
    if ([cn containsString:@"transport"]) return YES;
    NSString *lab = v.accessibilityLabel.lowercaseString ?: @"";
    NSString *ident = @"";
    @try {
        id o = [v valueForKey:@"accessibilityIdentifier"];
        if ([o isKindOfClass:NSString.class]) ident = [(NSString *)o lowercaseString];
    } @catch (__unused NSException *e) {}
    NSArray<NSString *> *bad = @[ @"next", @"previous", @"prev", @"play", @"pause",
                                 @"forward", @"backward", @"skip",
                                 @"下一首", @"上一首", @"下一个", @"上一个", @"播放", @"暂停" ];
    for (NSString *w in bad) {
        if ([lab containsString:w] || [ident containsString:w]) return YES;
    }
    return NO;
}

static void diActivityHideRoute(UIView *root) {
    if (!NSThread.isMainThread || !root || !root.window) return;
    DIExpTextParams p; diMruExpandTextParams(&p);
    if (!gDIRouteViews) gDIRouteViews = [NSHashTable weakObjectsHashTable];
    if (!p.hideRoute) {
        if (gDIRouteViews.count) {
            for (UIView *v in gDIRouteViews.allObjects) {
                id o = objc_getAssociatedObject(v, &kDIRouteOrigHidden);
                v.hidden = o ? [o boolValue] : NO;
            }
            [gDIRouteViews removeAllObjects];
            diMruFileLog(@"route 恢复(开关=关)");
        }
        return;
    }
    /* 已经藏好了就别每帧重扫(展开动画里 layout 会连续触发) */
    if (gDIRouteViews.count) {
        BOOL alive = YES;
        for (UIView *v in gDIRouteViews.allObjects) {
            if (!v.window) { alive = NO; break; }
            /* 3.0.111: 系统每次重排都会把 hidden 放出来 —— 以前这里"活着就 return",
               于是按钮闪一下又回来了(用户说的"再点一下又显示")。这里只补写一次
               hidden, 很便宜, 也不会打断系统布局。 */
            if (!v.hidden) v.hidden = YES;
        }
        if (alive) return;
        for (UIView *v in gDIRouteViews.allObjects) v.hidden = NO;
        [gDIRouteViews removeAllObjects];
    }
    CGFloat W = root.bounds.size.width, H = root.bounds.size.height;
    if (W < 200 || H < 90) return;      /* 小岛/展开动画前段不动 */
    UIView *hit = nil;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:root];
    NSUInteger budget = 1200;
    NSMutableString *dump = [NSMutableString string];
    while (stack.count && budget--) {
        UIView *v = stack.lastObject; [stack removeLastObject];
        if (v != root) {
            CGPoint c = [v.superview convertPoint:v.center toView:root];
            CGSize sz = v.bounds.size;
            if (diRouteNameHit(v)) {
                hit = v;
                [dump appendFormat:@"名 %@(%.0fx%.0f@%.0f,%.0f) ", NSStringFromClass(v.class),
                    sz.width, sz.height, c.x, c.y];
                break;
            }
            /* 兜底: 右下角那颗 20~80pt 的按钮。
               3.0.111: 阈值从 73% 收到 80%, 并且必须"贴着右边缘"(离右边 ≤16% 宽);
               播放控制键(上一首/播放/下一首)直接排除 —— 见 diRouteIsPlaybackControl。
               实测投送在 78%~88% 宽度上, 下一首在 ~70%, 收窄后两者彻底分开。 */
            if (!hit && c.x > W * 0.80 && (W - c.x) < W * 0.16
                && c.y > H * 0.52
                && sz.width >= 20 && sz.height >= 20 && sz.width <= 80 && sz.height <= 80
                && diRouteIsButtonish(v) && !diRouteIsPlaybackControl(v)) {
                hit = v;
                [dump appendFormat:@"位 %@(%.0fx%.0f@%.0f,%.0f) ", NSStringFromClass(v.class),
                    sz.width, sz.height, c.x, c.y];
            }
        }
        for (UIView *c in v.subviews) [stack addObject:c];
    }
    static NSString *lastSig; static CFAbsoluteTime lastT;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (!hit) {
        if (now - lastT > 10.0) {
            lastT = now;
            diMruFileLog([NSString stringWithFormat:@"route 未找到按钮 (root %.0fx%.0f)", W, H]);
        }
        return;
    }
    if (![gDIRouteViews containsObject:hit]) {
        objc_setAssociatedObject(hit, &kDIRouteOrigHidden, @(hit.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [gDIRouteViews addObject:hit];
    }
    hit.hidden = YES;
    diRouteHideHalo(hit);
    NSString *sig = [NSString stringWithFormat:@"%p_%@", (__bridge void *)hit, dump];
    if (![sig isEqualToString:lastSig]) {
        lastSig = [sig copy];
        diMruFileLog([NSString stringWithFormat:@"route 隐藏 %@ (root %.0fx%.0f) %@",
            NSStringFromClass(hit.class), W, H, dump]);
    }
}
/* 3.2.16: 歌词切歌瞬间系统会把 attributedText 整体换成原色新词, 下一次定时器/布局
   才轮到我们上色 —— 中间就露出"先变回原色再上色"。这里直接 hook UILabel 的两个
   setter: 系统一写新词, 只要这个标签在我们的上色集合里(或祖先在跟踪集合里),
   立刻同步补上颜色, 同一帧内完成, 不再有原色闪回。 */
static void diExpSyncLabel(UILabel *lb) {
    if (!lb || gDIExpInSet) return;
    DIExpTextParams pp; diMruExpandTextParams(&pp);
    if (!pp.ecOn || !gExpEcColors.count) return;
    BOOL tracked = (objc_getAssociatedObject(lb, &kDIExpTextOrigKey) != nil);
    if (!tracked) {
        UIView *v = lb.superview;
        int guard = 0;
        while (v && guard++ < 12) {
            if ((gDIExpColored && [gDIExpColored containsObject:(id)v])
                || (gDIActivityTexts && [gDIActivityTexts containsObject:v])) { tracked = YES; break; }
            v = v.superview;
        }
    }
    if (!tracked) return;
    if (!gDIExpColored) gDIExpColored = [NSHashTable weakObjectsHashTable];
    [gDIExpColored addObject:lb];
    CGFloat phase = pp.ecFlow ? (CGFloat)fmod(CFAbsoluteTimeGetCurrent() / 2.5, 1.0) : 0.0;
    BOOL prevIn = gDIExpInSet;
    gDIExpForce = YES;
    gDIExpInSet = NO;   /* 允许本次写入, 由 diExpColorOneLabel 内部再置位阻断递归 */
    @try { diExpColorOneLabel(lb, gExpEcColors, phase, pp.ecFlow); }
    @catch (__unused NSException *e) {}
    gDIExpForce = NO;
    gDIExpInSet = prevIn;
}
static IMP gDIExpOrigSetText;
static IMP gDIExpOrigSetAttr;
static void diExpHookSetText(id self, SEL _cmd, NSString *text) {
    if (gDIExpOrigSetText) ((void (*)(id, SEL, NSString *))gDIExpOrigSetText)(self, _cmd, text);
    @try { diExpSyncLabel((UILabel *)self); } @catch (__unused NSException *e) {}
}
static void diExpHookSetAttr(id self, SEL _cmd, NSAttributedString *attr) {
    if (gDIExpOrigSetAttr) ((void (*)(id, SEL, NSAttributedString *))gDIExpOrigSetAttr)(self, _cmd, attr);
    @try { diExpSyncLabel((UILabel *)self); } @catch (__unused NSException *e) {}
}
static void diExpInstallLabelHooks(void) {
    static BOOL hooked;
    if (hooked) return;
    Class uc = UILabel.class;
    if (!uc) return;
    MSHookMessageEx(uc, @selector(setText:), (IMP)diExpHookSetText, &gDIExpOrigSetText);
    MSHookMessageEx(uc, @selector(setAttributedText:), (IMP)diExpHookSetAttr, &gDIExpOrigSetAttr);
    hooked = YES;
    diMruFileLog(@"text 上色同步 hook 已装 (setText/setAttributedText)");
}
static void diActivityTextApply(UIView *root) {
    if (!NSThread.isMainThread) return;
    DIExpTextParams p; diMruExpandTextParams(&p);
    diTextAnchorLoadOnce();
    if (!gDIActivityTexts) gDIActivityTexts = [NSHashTable weakObjectsHashTable];
    static CFAbsoluteTime sSkipT; static NSString *sSkipWhy;
    static CFAbsoluteTime sEmptyT;
    /* 3.2.48: 歌词位置开关(expandTextOn/p.on)只控制"位置", 不再控制"颜色"。
       歌词上色完全由「展开颜色」(ecOn/字体颜色)决定 —— 修复用户反馈的
       "关闭歌词位置功能后歌词就没颜色、歌名却有"的问题。 */
    BOOL posOff = !p.on;
    NSString *why = nil;
    if (!root || !root.window) why = @"root 不在窗口上";
    else if (root.bounds.size.width < 120) why = [NSString stringWithFormat:@"root 太窄 %.0f",
               root.bounds.size.width];
    if (why) {
        /* root 真正不可用: 位置和颜色都还原(此时也收集不到歌词标签) */
        sEmptyT = 0;
        diActivityTextRestore();
        diActivityTextColorRestore();
        @try { diLSWriteLyric(nil, nil); } @catch (__unused NSException *e) {}   /* 3.2.68: 歌词不在屏上, 停粒子 */
        if (![why isEqualToString:sSkipWhy] || CFAbsoluteTimeGetCurrent() - sSkipT > 8.0) {
            sSkipT = CFAbsoluteTimeGetCurrent(); sSkipWhy = [why copy];
            diMruFileLog([NSString stringWithFormat:@"text 跳过 %@", why]);
        }
        return;
    }
    /* 收集文字层(展开岛层级很浅) */
    NSMutableArray<UIView *> *cands = [NSMutableArray array];
    UIView *header = nil;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:root];
    NSUInteger budget = 1200;
    while (stack.count && budget--) {
        UIView *v = stack.lastObject; [stack removeLastObject];
        if (v != root && diTextIsCandidate(v, root)) {
            [cands addObject:v];
            if (!header && [NSStringFromClass(v.class) containsString:@"Header"]) header = v;
        }
        for (UIView *c in v.subviews) [stack addObject:c];
    }
    if (!cands.count) {
        /* 3.2.15: 歌词切换的瞬间系统可能短暂重建/隐藏头部, 不能立刻还原 ——
           否则歌词跳到系统位/上色被清掉, 看起来"变一下又归位/锁住"。持续 0.35s
           都没有头部才认为是真收起。 */
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (sEmptyT == 0) sEmptyT = now;
        if (now - sEmptyT > 0.35) {
            diActivityTextRestore();
            diActivityTextColorRestore();
            @try { diLSWriteLyric(nil, nil); } @catch (__unused NSException *e) {}   /* 3.2.68: 停粒子 */
        }
        if (CFAbsoluteTimeGetCurrent() - sSkipT > 8.0) {
            sSkipT = CFAbsoluteTimeGetCurrent();
            sSkipWhy = @"候选=0";
            diMruFileLog([NSString stringWithFormat:@"text 跳过 候选=0 (root %.0fx%.0f)",
                root.bounds.size.width, root.bounds.size.height]);
        }
        return;
    }
    NSMutableArray<UIView *> *targets = [NSMutableArray array];
    if (header) {
        [targets addObject:header];
    } else {
        for (UIView *v in cands) {
            BOOL covered = NO;
            for (UIView *a = v.superview; a && a != root; a = a.superview) {
                if ([cands containsObject:a]) { covered = YES; break; }
            }
            if (!covered) [targets addObject:v];
        }
    }
    if (!targets.count) return;
    /* 3.2.15: 位置锁死 + 不打断系统布局 ——
       基准中心只在第一次见到该视图时记下(存在视图上), 之后每次布局都用同一个
       基准算目标位置; 再也不会每轮先把 transform 复位(那会触发额外布局/动画),
       也不会因为歌词换行导致头部尺寸/系统位置变化而抖一下。 */
    NSMutableArray<UIView *> *stable = [NSMutableArray array];
    NSMutableString *dump = [NSMutableString string];
    CGRect unionRect = CGRectNull;
    CGRect unionPos = CGRectNull;
    for (UIView *v in targets) {
        if (!v.superview) continue;
        CGSize bs = v.bounds.size;
        if (bs.height < 45.0 || bs.width < 100.0) {
            [dump appendFormat:@"%@(跳过 %.0fx%.0f) ", NSStringFromClass(v.class), bs.width, bs.height];
            continue;
        }
        NSDictionary *bd = objc_getAssociatedObject(v, &kDIExpBaseCenterKey);
        if (![bd isKindOfClass:NSDictionary.class]) {
            CGPoint cRoot = [v.superview convertPoint:v.center toView:root];
            bd = @{@"root": [NSValue valueWithCGPoint:cRoot],
                   @"sv": [NSValue valueWithCGPoint:v.center]};
            objc_setAssociatedObject(v, &kDIExpBaseCenterKey, bd, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        CGPoint c = [bd[@"root"] CGPointValue];
        CGRect r = CGRectMake(c.x - bs.width * 0.5, c.y - bs.height * 0.5, bs.width, bs.height);
        unionRect = CGRectIsNull(unionRect) ? r : CGRectUnion(unionRect, r);
        if (r.origin.y >= 0.0) unionPos = CGRectIsNull(unionPos) ? r : CGRectUnion(unionPos, r);
        [stable addObject:v];
        [dump appendFormat:@"%@(%.0fx%.0f@%.0f,%.0f) ", NSStringFromClass(v.class),
            bs.width, bs.height, r.origin.x, r.origin.y];
    }
    if (!stable.count) {
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (sEmptyT == 0) sEmptyT = now;
        if (now - sEmptyT > 0.35) {
            diActivityTextRestore();
            diActivityTextColorRestore();
            @try { diLSWriteLyric(nil, nil); } @catch (__unused NSException *e) {}   /* 3.2.68: 停粒子 */
        }
        return;
    }
    sEmptyT = 0;
    /* 目标集合变了: 只还原真正离开集合的旧视图(新视图按自己的系统基准走) */
    if (gDIActivityTexts.count) {
        for (UIView *ov in [gDIActivityTexts allObjects]) {
            if ([stable containsObject:ov]) continue;
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            if (!CGAffineTransformIsIdentity(ov.transform)) ov.transform = CGAffineTransformIdentity;
            NSDictionary *bd = objc_getAssociatedObject(ov, &kDIExpBaseCenterKey);
            if ([bd isKindOfClass:NSDictionary.class]) {
                CGPoint pc = [bd[@"sv"] CGPointValue];
                if (fabs(ov.center.x - pc.x) > 0.3 || fabs(ov.center.y - pc.y) > 0.3) ov.center = pc;
            }
            [CATransaction commit];
            objc_setAssociatedObject(ov, &kDIExpBaseCenterKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [gDIActivityTexts removeObject:ov];
        }
    }
    CGPoint sysCenter = CGPointMake(CGRectGetMidX(unionRect), CGRectGetMidY(unionRect));
    CGRect anchorRect = CGRectIsNull(unionPos) ? unionRect : unionPos;
    CGPoint anchorCenter = CGPointMake(CGRectGetMidX(anchorRect), CGRectGetMidY(anchorRect));
    if (!gDIExpAnchorValid) {
        gDIExpAnchor = anchorCenter;
        gDIExpAnchorRoot = root.bounds.size;
        gDIExpAnchorValid = YES;
        NSString *ap = diTextAnchorPath();
        if (ap) [@{@"x": @(anchorCenter.x), @"y": @(anchorCenter.y)} writeToFile:ap atomically:YES];
        diMruFileLog([NSString stringWithFormat:@"text 锁定落点 (%.0f,%.0f) root %.0fx%.0f 落盘=%@",
            anchorCenter.x, anchorCenter.y, root.bounds.size.width, root.bounds.size.height,
            ap ? @"OK" : @"无路径"]);
    }
    /* 3.2.48: target/s 提到分支外, 供下面的日志共用; posOff 时用系统落点锚点(偏移 0)。 */
    CGFloat s = p.scale;
    CGPoint target = CGPointMake(gDIExpAnchor.x + (posOff ? 0 : p.x),
                                 gDIExpAnchor.y + (posOff ? 0 : p.y));
    if (posOff) {
        /* 3.2.48: 歌词位置开关关闭 —— 只把位置还原成系统原位, 颜色不在这里动,
           继续走到下面由 ecOn 独立决定上色, 保证歌词仍跟随字体色。 */
        diActivityTextRestore();
    } else {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        for (UIView *v in stable) {
            UIView *sv = v.superview;
            NSDictionary *bd = objc_getAssociatedObject(v, &kDIExpBaseCenterKey);
            CGPoint c0 = [bd[@"root"] CGPointValue];
            CGPoint nRoot = CGPointMake(target.x + (c0.x - sysCenter.x) * s,
                                        target.y + (c0.y - sysCenter.y) * s);
            CGAffineTransform want = CGAffineTransformMakeScale(s, s);
            CGPoint wantC = [root convertPoint:nRoot toView:sv];
            BOOL sameT = CGAffineTransformEqualToTransform(v.transform, want);
            BOOL sameC = (fabs(v.center.x - wantC.x) < 0.3 && fabs(v.center.y - wantC.y) < 0.3);
            if (!sameT) v.transform = want;
            if (!sameC) v.center = wantC;
            [gDIActivityTexts addObject:v];
        }
        [CATransaction commit];
    }
    /* 3.3.0/3.2.15 + 3.2.48: 上色只看 ecOn(展开颜色/字体颜色), 与歌词位置开关彻底解耦。
       posOff 时 gDIActivityTexts 被还原清空不影响这里 —— stable 是本轮现收集的标签,
       diActivityTextColorApply 用 stable 上色并把标签登记进 gDIExpColored。 */
    if (p.ecOn) diActivityTextColorApply(stable, NO);
    else diActivityTextColorRestore();
    static NSString *lastDump; static CFAbsoluteTime lastLogT;
    NSString *sig = [NSString stringWithFormat:@"%.0f_%.0f_%.0f_%@", p.x, p.y, p.scale * 100, dump];
    if (![sig isEqualToString:lastDump] || CFAbsoluteTimeGetCurrent() - lastLogT > 15.0) {
        lastDump = [sig copy];
        lastLogT = CFAbsoluteTimeGetCurrent();
        diMruFileLog([NSString stringWithFormat:@"text 移动 %lu 层(%@) 偏移(%.0f,%.0f) 缩放 %.0f%% 落点(%.0f,%.0f) [%@]",
            (unsigned long)stable.count, header ? @"头部容器" : @"逐标签",
            p.x, p.y, p.scale * 100, target.x, target.y, dump]);
        diMruReport(@"text", [NSString stringWithFormat:@"n%lu_%.0f_%.0f_%.0f_%@",
            (unsigned long)stable.count, p.x, p.y, p.scale * 100, header ? @"h" : @"l"]);
    }
    /* 3.2.67: 歌词飘散 —— 把当前歌词文字写进跨进程 plist, 供 SpringBoard 侧生成文字粒子 */
    @try { diLSWriteLyric(root, stable); } @catch (__unused NSException *e) {}
}
/* 2.8.85: 控制器每次布局后重新应用一次 —— 系统会重排标签, 只在定时器里改会被覆盖 */
static IMP gDIActivityOrigTextLayout;
static void diActivityTextLayout(id self, SEL cmd) {
    if (gDIActivityOrigTextLayout) ((void (*)(id, SEL))gDIActivityOrigTextLayout)(self, cmd);
    @try {
        if ([self isKindOfClass:UIViewController.class]) {
            UIViewController *vc = (UIViewController *)self;
            if (vc.isViewLoaded) {
                diActivityHideRoute(vc.view);
                diActivityTextApply(vc.view);
            }
        }
    } @catch (__unused NSException *e) {}
}
/* ===== 2.8.86: 文字 hook 独立安装, 可重试 =====
   上一版的死结: `if (installed) return;` 在文字 hook **之前**, 而这个 hook 只在
   diActivityStart 调一次 —— 那时 MRUActivityNowPlayingViewController 往往还没被
   runtime 注册(要等展开过第一次), 于是 textHooked 永远是 NO, 之后再也不会重试。
   333 日志里一条 text 都没有, 就是这个原因。 */
static void diActivityInstallTextHook(void) {
    static BOOL hooked;
    if (hooked) return;
    Class vcCls = NSClassFromString(@"MRUActivityNowPlayingViewController");
    if (!vcCls) return;                 /* 类还没加载, 下一轮心跳再来 */
    SEL sel = @selector(viewDidLayoutSubviews);
    if (!class_getInstanceMethod(vcCls, sel)) return;
    MSHookMessageEx(vcCls, sel, (IMP)diActivityTextLayout, &gDIActivityOrigTextLayout);
    diExpInstallLabelHooks();
    hooked = YES;
    diMruFileLog([NSString stringWithFormat:@"text hook 已装 %@ (orig=%@)",
        NSStringFromClass(vcCls), gDIActivityOrigTextLayout ? @"有" : @"无"]);
}

static void diActivityReload(void) {
    gDIActivityEnabled = diMruPrefOn();
    logEnabled = pBool(@"logging", NO);
    gMaskGen++;
    gDIActivityShape = gDIActivityEnabled ? diActivityLoadShape() : nil;
    diMruReport(@"reload", [NSString stringWithFormat:@"v%@ 开关=%d 形状=%@", DI_BUILD_VER,
        gDIActivityEnabled, gDIActivityShape ? [NSString stringWithFormat:@"%.0fx%.0f",
        gDIActivityShape.size.width, gDIActivityShape.size.height] : @"(无)"]);
    for (UIView *view in gDIActivityArtworks.allObjects) diActivityApply(view);
    diLockScreenRefresh343();
}
static void diActivityNotify(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{
        diActivityReload();
        /* 2.8.78: SpringBoard 的素材导出是异步的, 通知到达时可能还没写完 —— 1.5s 后补一次 */
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ diActivityReload(); });
    });
}
static void diActivityRegister(UIView *view) {
    if (!gDIActivityArtworks) gDIActivityArtworks = [NSHashTable weakObjectsHashTable];
    [gDIActivityArtworks addObject:view];
    diActivityApply(view);
}
static void diActivityLayout(id self, SEL cmd) {
    if (gDIActivityOrigLayout) ((void (*)(id, SEL))gDIActivityOrigLayout)(self, cmd);
    @try { diActivityRegister((UIView *)self); } @catch (NSException *e) { DLog(@"[真实专辑遮罩] 布局异常 %@", e.reason); }
    /* 2.8.86: 展开岛自己每次布局都补一次文字位置 —— 系统重排会把我们改过的
       center/transform 覆盖回去, 只在 1 秒心跳里改会出现"动一下就弹回"。 */
    @try {
        static CFAbsoluteTime tText;
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        DIExpTextParams _pp; diMruExpandTextParams(&_pp);
        CFTimeInterval gap = (_pp.ecOn && _pp.ecFlow) ? 0.06 : 0.3;
        if (now - tText > gap) {
            UIViewController *vc = diActivityAncestorVC((UIView *)self);
            if (vc && vc.isViewLoaded) { tText = now; diActivityTextApply(vc.view); }
        }
    } @catch (__unused NSException *e) {}
}
static void diActivityMove(id self, SEL cmd) {
    if (gDIActivityOrigMove) ((void (*)(id, SEL))gDIActivityOrigMove)(self, cmd);
    @try { diActivityRegister((UIView *)self); } @catch (NSException *e) { DLog(@"[真实专辑遮罩] 挂载异常 %@", e.reason); }
}
static void diActivityVisibility(id self, SEL cmd) {
    if (gDIActivityOrigVisibility) ((void (*)(id, SEL))gDIActivityOrigVisibility)(self, cmd);
    @try { diActivityRegister((UIView *)self); } @catch (NSException *e) { DLog(@"[真实专辑遮罩] 显隐异常 %@", e.reason); }
}
/* 2.8.78: N95 也 hook 了 init(0x14608), 展开时新建的实例在 didMove 之前就能挂上,
   少一次"方形先露出"的窗口。原 init 必须先调用完再挂 mask。 */
static id diActivityInit(id self, SEL cmd) {
    id result = gDIActivityOrigInit ? ((id (*)(id, SEL))gDIActivityOrigInit)(self, cmd) : nil;
    @try { diActivityApply((UIView *)self); } @catch (__unused NSException *e) {}
    return result;
}
static BOOL diActivityVoidMethod(Class cls, SEL sel) {
    Method method = class_getInstanceMethod(cls, sel);
    if (!method || method_getNumberOfArguments(method) != 2) return NO;
    char *type = method_copyReturnType(method);
    BOOL valid = type && !strcmp(type, "v"); free(type); return valid;
}
static BOOL diActivityObjectMethod(Class cls, SEL sel) {
    Method method = class_getInstanceMethod(cls, sel);
    if (!method || method_getNumberOfArguments(method) != 2) return NO;
    char *type = method_copyReturnType(method);
    BOOL valid = type && !strcmp(type, "@"); free(type); return valid;
}
/* 2.8.81: iOS 17/18 的展开岛专辑**不是** MRUActivityArtworkView。
   依据 iOS 18.2 MediaControls 反编译(MRUActivityNowPlayingView.m):
     展开岛根视图 = MRUActivityNowPlayingView, 它的 artworkViews 是
     **两个 MRUFlippingArtworkView**(style=7, dimsWhenPaused=1),
     专辑位图由 MRUFlippingArtworkLayer 绘制;
   而 MRUActivityArtworkView 是 Live Activity 专用 —— 它在 init 里直接把
   artworkImageView / placeholderBackground 从父视图移除, 换成 CCUICAPackageView,
   在音乐展开岛里根本不会出现。
   这就是 2.8.77~2.8.80 "注入了、有 reload、却一条接管记录都没有" 的真正原因:
   hook 的目标类从 iOS 17 起就换人了(N95 只支持到 16.7.7, 所以它那套类名是对的)。 */
static NSArray<NSString *> *diActivityClassNames(void) {
    return @[@"MRUFlippingArtworkView", @"MRUActivityArtworkView", @"MRUArtworkView"];
}
static BOOL diActivityIsArtworkClass(UIView *view) {
    for (NSString *name in diActivityClassNames()) {
        Class c = NSClassFromString(name);
        if (c && [view isKindOfClass:c]) return YES;
    }
    return NO;
}
static IMP gDIActivityOrigSetImage;
static void diActivitySetImage(id self, SEL cmd, id img) {
    if (gDIActivityOrigSetImage) ((void (*)(id, SEL, id))gDIActivityOrigSetImage)(self, cmd, img);
    @try { diActivityApply((UIView *)self); } @catch (__unused NSException *e) {}
}
static void diActivityInstall(void) {
    static BOOL installed;
    diLockControllerInstall349();
    diLockScreenInstall343();
    /* 2.8.86: 文字 hook 放在最前面且可重试(不受 installed 影响) */
    diActivityInstallTextHook();
    if (installed) return;
    /* 2.8.82: 只 hook 一个类(按优先级取第一个存在的)。
       之前把三个类都挂到同一组 IMP 变量上 —— MSHookMessageEx 会覆盖同一个
       *result, 三个类同时存在时 orig 指向最后一个类, 转调就是错的/会递归。
       现在主类 hook(顺带拿到 setArtworkImage: 实时换图), 其余类靠扫描器接管。 */
    Class cls = nil; NSString *hitName = nil;
    for (NSString *name in diActivityClassNames()) {
        Class c = NSClassFromString(name);
        if ([c isSubclassOfClass:UIView.class] && diActivityVoidMethod(c, @selector(layoutSubviews))) { cls = c; hitName = name; break; }
    }
    if (!cls) {
        diMruReport(@"noclass", @"三个候选类都不存在");
        diMruPostPayload(@"install.end", @"hooked0");
        diMruFileLog(@"install 失败: 三个候选类都不存在");
        return;
    }
    MSHookMessageEx(cls, @selector(layoutSubviews), (IMP)diActivityLayout, &gDIActivityOrigLayout);
    SEL move = @selector(didMoveToSuperview);
    if (diActivityVoidMethod(cls, move)) MSHookMessageEx(cls, move, (IMP)diActivityMove, &gDIActivityOrigMove);
    SEL visibility = NSSelectorFromString(@"updateVisibility");
    if (diActivityVoidMethod(cls, visibility)) MSHookMessageEx(cls, visibility, (IMP)diActivityVisibility, &gDIActivityOrigVisibility);
    SEL initSel = @selector(init);
    if (diActivityObjectMethod(cls, initSel)) MSHookMessageEx(cls, initSel, (IMP)diActivityInit, &gDIActivityOrigInit);
    SEL setImg = NSSelectorFromString(@"setArtworkImage:");
    if (class_getInstanceMethod(cls, setImg)) MSHookMessageEx(cls, setImg, (IMP)diActivitySetImage, &gDIActivityOrigSetImage);
    installed = YES;
    RLog(@"[真实专辑遮罩] 已安装 MediaRemoteUI hook: %@ (换图hook=%@)", hitName,
         gDIActivityOrigSetImage ? @"有" : @"无");
    diMruReport(@"install", hitName);
    diMruFileLog([NSString stringWithFormat:@"install %@ layout=%d move=%d vis=%d init=%d setImage=%d",
        hitName, gDIActivityOrigLayout != NULL, gDIActivityOrigMove != NULL,
        gDIActivityOrigVisibility != NULL, gDIActivityOrigInit != NULL, gDIActivityOrigSetImage != NULL]);
    // Register existing artwork views if the framework was already displaying them.
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:window];
            for (NSUInteger n = 0; stack.count && n < 1500; n++) {
                UIView *view = stack.lastObject; [stack removeLastObject];
                if (diActivityIsArtworkClass(view)) diActivityRegister(view);
                for (UIView *child in view.subviews) [stack addObject:child];
            }
        }
    }
}
/* ===== 2.8.80: 不依赖 hook 的兜底通道 =====
   326 日志给出的结论: MediaRemoteUI **确实注入了**(收到了它发来的 reload 回传),
   但既没有 install 回传、也没有任何 apply —— 卡在"装 hook"这一环, 而不是素材/开关。
   于是补一条完全不依赖 hook 的路径: 定时扫本进程的窗口树, 按类名 + 尺寸认专辑视图,
   认到就直接挂 maskView。hook 装得上就更快, 装不上也照样裁。
   顺带把"扫到几个窗口/多少节点/命中几次"回传, 下一次日志能直接看到扫没扫到。 */
static NSTimer *gDIActivityScanTimer;
static void diActivityScanTree(UIView *root, NSUInteger *nodes, NSUInteger *matched) {
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:root];
    NSUInteger budget = 2500;
    while (stack.count && budget--) {
        UIView *view = stack.lastObject; [stack removeLastObject];
        (*nodes)++;
        BOOL match = diActivityIsArtworkClass(view);
        if (!match) {
            /* 三个候选类都不存在时的兜底: 按类名认(只认带 Artwork 的) */
            NSString *cn = NSStringFromClass(view.class);
            match = [cn containsString:@"Artwork"];
        }
        if (match && view.bounds.size.width >= 30 && view.bounds.size.height >= 30) {
            (*matched)++;
            diActivityRegister(view);   /* 里面会再走一遍上下文校验并挂 mask */
        }
        for (UIView *child in view.subviews) [stack addObject:child];
    }
}
static void diActivityScan(void) {
    @try { diLockScreenInstall343(); } @catch (__unused NSException *e) {}
    /* 2.8.86: 心跳里补装文字 hook —— 展开过一次之后类才注册, 必须能重试 */
    @try { diActivityInstallTextHook(); } @catch (__unused NSException *e) {}
    /* 2.8.81: 心跳不再被开关/素材挡在前面 —— 之前"没遮上"和"根本没跑"在日志里长得一模一样 */
    NSMutableArray<UIWindow *> *wins = [NSMutableArray array];
    @try {
        UIApplication *app = UIApplication.sharedApplication;
        for (UIScene *scene in app.connectedScenes) {
            if ([scene isKindOfClass:UIWindowScene.class]) [wins addObjectsFromArray:((UIWindowScene *)scene).windows];
        }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        [wins addObjectsFromArray:app.windows];
#pragma clang diagnostic pop
    } @catch (__unused NSException *e) {}
    NSUInteger nodes = 0, matched = 0;
    if (gDIActivityShape) {
        for (UIWindow *w in wins) diActivityScanTree(w, &nodes, &matched);
    }
    static CFAbsoluteTime lastReport;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    /* 2.8.85: 展开定义兜底 —— layout hook 没装上/漏帧时, 每秒补一次 */
    @try {
        if (gDIActivityArtworks) {
            for (UIView *art in gDIActivityArtworks.allObjects) {
                UIViewController *vc = diActivityAncestorVC(art);
                if (vc && vc.isViewLoaded
                    && [NSStringFromClass(vc.class) containsString:@"NowPlaying"]) {
                    diActivityHideRoute(vc.view);
                    diActivityTextApply(vc.view);
                    break;
                }
            }
        }
    } @catch (__unused NSException *e) {}
    /* ===== 2.9.61: 收缩清理兜底 —— 岛收回后那颗 66 大头像常常不再被 layout,
       它自己的 apply 不会跑, 玻璃就一直留在原地(用户: "缩回来就变大")。
       文件明确说"小岛"(formNow==1, 已经过可见性过滤)时, 由 1 秒一拍的扫描器
       强制拆掉所有大头像上的玻璃。真展开时文件说"展开", 不进这条。 */
    @try {
        if (diIsIOS17Up() && diMruFormFromIsland() == 1 && gDIActivityArtworks) {
            for (UIView *a in gDIActivityArtworks.allObjects) {
                if (![a isKindOfClass:UIView.class] || !a.window) continue;
                CGFloat side = MIN(a.bounds.size.width, a.bounds.size.height);
                if (side <= 30.0) continue;   /* 23 那颗收缩头像的玻璃不动 */
                DIActivityMaskState *st = objc_getAssociatedObject(a, &kDIActivityMaskState);
                if (st) diActivityTeardown(a, st);
            }
        }
    } @catch (__unused NSException *e) {}
    /* 2.8.86: 一个活着的头像都没有(音乐停了/岛收了) → 明确告诉 SpringBoard"非展开",
       否则 state.plist 会一直停在 expanded=1, 小岛回来时那 4 秒没有遮罩。 */
    {
        BOOL anyLive = NO;
        for (UIView *a in gDIActivityArtworks.allObjects) if (a.window) { anyLive = YES; break; }
        if (anyLive) {
            /* 2.9.61: 文件明确说收缩时不再给旧 YES 续期 —— 否则展开标志一直停 1,
               SB 16 侧玻璃被压住(17 侧已不读这个标志)。 */
            if (diIsIOS17Up() && gDIMruExpandedFlag && diMruFormFromIsland() == 1)
                diMruWriteExpandState(NO, CGSizeZero);
            else
                diMruWriteExpandState(gDIMruExpandedFlag, gDIMruLastBox);
        }
        else diMruWriteExpandState(NO, CGSizeZero);
    }
    if (now - lastReport > 5.0) {
        lastReport = now;
        diMruPostPayload(@"hb", [NSString stringWithFormat:@"on%d_shape%d_win%lu_nodes%lu_match%lu_hit%d",
            gDIActivityEnabled, gDIActivityShape != nil, (unsigned long)wins.count,
            (unsigned long)nodes, (unsigned long)matched, gDIActivityHit]);
    }
}
static void diActivityStartScanner(void) {
    static BOOL started;
    if (started) return;
    started = YES;
    gDIActivityScanTimer = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) {
        @try { diActivityScan(); } @catch (__unused NSException *e) {}
        diPlayRatePoll();diSpinSync352();
        @try { diLockBackgroundClientTick351(); } @catch (__unused NSException *e) {}
        @try { diISMRUEnsure(); } @catch (__unused NSException *e) {}   /* 3.0.85: 岛专辑特效起停巡检 */
    }];
    [NSRunLoop.mainRunLoop addTimer:gDIActivityScanTimer forMode:NSRunLoopCommonModes];
}
/* ===== 2.9.70: 形态变化即时触发扫描 =====
   兜底扫描是 1 秒一拍, 而小岛↔展开的动画只有 0.3~0.4 秒 —— 400 日志里
   "第一次展开"从小岛(23 小圆)切到展开(66)整整差了 2 秒, 用户看到的就是
   "展开先显示一下小专辑, 一会儿才变正常"; 收缩方向同理, 小岛头像已经回来了
   但玻璃还在按上一拍的位置画, 看着像"从别的地方显示再回原位"。
   这里加一个 0.1 秒的轻量监听: 只读 island.plist(几百字节, 不做全树遍历),
   形态位翻转或尺寸跳变 >40pt 时才真正跑一次完整扫描(0.08 秒节流)。
   平时零布局遍历, 开销可以忽略。 */
static void diActivityStartFormWatch(void) {
    static BOOL started;
    if (started) return;
    started = YES;
    dispatch_source_t t = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(t, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)),
                              (int64_t)(0.1 * NSEC_PER_SEC), (int64_t)(0.02 * NSEC_PER_SEC));
    dispatch_source_set_event_handler(t, ^{ @autoreleasepool {
        static int lf = -9; static CGFloat lw, lh; static CFAbsoluteTime ls;
        NSString *dir = diMruSelfDir();
        if (!dir.length) return;
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:
                           [dir stringByAppendingPathComponent:@"island.plist"]];
        if (![d isKindOfClass:NSDictionary.class]) return;
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        double ts = [d[@"t"] doubleValue];
        CGFloat w = [d[@"w"] doubleValue], h = [d[@"h"] doubleValue];
        if (w < 1.0 || h < 1.0 || fabs(now - ts) > 3.0) return;
        int f = [d[@"expand"] boolValue] ? 2 : ([d[@"mini"] boolValue] ? 1 : 0);
        BOOL flip = (f != lf && f > 0 && lf > 0);
        BOOL jump = (lw > 1.0 && lh > 1.0
                     && (fabs(w - lw) > 40.0 || fabs(h - lh) > 40.0));
        BOOL fire = ((flip || jump) && now - ls > 0.08);
        lf = f; lw = w; lh = h;
        if (fire) {
            ls = now;
            @try { diActivityScan(); } @catch (__unused NSException *e) {}
        }
    }});
    dispatch_resume(t);
}
static void diActivityStart(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        diLockBackgroundClientStart351();
        diMruPostPayload(@"start", @"enter");
        @try { diActivityReload(); } @catch (__unused NSException *e) {
            diMruPostPayload(@"err.reload", e.reason ?: e.name);
        }
        @try { diActivityInstall(); } @catch (__unused NSException *e) {
            diMruPostPayload(@"err.install", e.reason ?: e.name);
        }
        diActivityStartScanner();
        diActivityStartFormWatch();
        diMruPostPayload(@"start", [NSString stringWithFormat:@"done_hook%d", (int)(gDIActivityOrigLayout != NULL)]);
        for (NSString *notification in @[kNotifyStr, @"com.abgg332.driftisland/prefsChanged"]) {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
                diActivityNotify, (__bridge CFStringRef)notification, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        }
        /* 2.8.79: 拉长重试窗口 —— 目标类可能直到"第一次展开音乐岛"才被 dyld 载入,
           原 60 秒窗口在"锁屏放着音乐很久才展开"的场景会漏装。 */
        for (int seconds : {1, 3, 8, 20, 60, 120, 240, 480}) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)seconds * NSEC_PER_SEC),
                /* 2.8.78: 同时重读素材 —— MediaRemoteUI 启动往往早于 SpringBoard 导出素材,
                   只 install 不 reload 会一直拿着空形状("没遮上"的另一种成因)。 */
                dispatch_get_main_queue(), ^{
                    diActivityReload(); diActivityInstall();
                    /* 2.8.79: 一直没接管成功, 就把本进程真实类名回传(两次机会, 类可能晚加载) */
                    if ((seconds == 20 || seconds == 120) && gDIActivityHit == 0) diMruDumpClasses();
                });
        }
    });
}

/* 2.8.5: 取进程名(版本日志用)。bundleIdentifier 为空时退回进程名。 */
static NSString *diProcName(void) {
    static NSString *n;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        @try {
            NSString *bid = NSBundle.mainBundle.bundleIdentifier;
            if (bid.length) { n = bid; return; }
            NSString *exe = NSProcessInfo.processInfo.processName;
            if (exe.length) { n = exe; return; }
        } @catch (__unused NSException *e) {}
        if (!n) n = @"?";
    });
    return n;
}

/* 2.8.78: MediaRemoteUI 侧打点的接收端 —— 达林通知不支持前缀匹配, 固定名字逐个注册。
   325 日志里 MediaRemoteUI 一条记录都没有, 有了这组回传就能区分:
   有 install → 注入成功; 有 install 没 apply → 卡在素材/上下文; 什么都没有 → 没注入。 */
static void diMruPing(CFNotificationCenterRef c, void *o, CFStringRef name, const void *obj, CFDictionaryRef info) {
    NSString *n = (__bridge NSString *)name;
    NSString *prefix = @"com.abgg332.driftisland.mru.";
    NSString *tag = [n hasPrefix:prefix] ? [n substringFromIndex:prefix.length] : n;
    RLog(@"[MRU回传] %@", tag);
}
/* 2.8.79: 带载荷的回传(名字 = 前缀 + tag + "." + 载荷) */
static void diMruAny(CFNotificationCenterRef c, void *o, CFStringRef name, const void *obj, CFDictionaryRef info) {
    NSString *n = (__bridge NSString *)(name ?: CFSTR(""));
    NSString *prefix = @"com.abgg332.driftisland.mru.";
    if (![n hasPrefix:prefix]) return;
    RLog(@"[MRU回传·载荷] %@", [n substringFromIndex:prefix.length]);
}
static void diMruObserve(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        /* 2.8.79: 载荷通道 —— 名字里带祖先类名/类枚举, 用 NULL 名观察者全收, 只认本插件前缀 */
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, diMruAny,
            NULL, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        NSArray<NSString *> *tags = @[@"install", @"noclass", @"nohook", @"reload",
            @"shape.material", @"shape.cache", @"shape.prefs", @"shape.none",
            @"ctxreject", @"ctxrelaxed", @"hit", @"apply"];
        for (NSString *t in tags) {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, diMruPing,
                (__bridge CFStringRef)[@"com.abgg332.driftisland.mru." stringByAppendingString:t], NULL,
                CFNotificationSuspensionBehaviorDeliverImmediately);
        }
    });
}

/* ===== 2.8.82: MRU 进程日志回读 =====
   MediaRemoteUI 是沙盒进程: 写不进我们的日志, 也读不到我们的文件; 但它能写**自己的容器**,
   SpringBoard 能读它的容器。于是它把日志写到 <自己Caches>/com.abgg332.driftisland/mru.log,
   这里按偏移量把新增行搬进主日志 —— 从此诊断不靠"通知名里塞载荷"这种不可靠通道。 */
/* 3.2.81: 卡死修复 —— 563 日志实锤: 每次 respring 后本进程的 offset 归零, 而 mru.log
   从 11 月起积压了 158209 行历史日志, 第一次 tick 就把整个文件 readDataToEndOfFile
   再逐行 RLog, 一秒刷 15 万行把 SpringBoard 主线程按住 7 秒([卡死] 阶段=启动/scan)。
   对策: ① backlog 超过窗口时只读文件尾部 64KB, 直接跳过中间历史; ② 单次回放行数
   硬上限 120 行, 超出只输出最后 120 行并给一行摘要; ③ 首次装载(offset==0)同样走
   尾部窗口, 绝不从头刷。正常运行时 diMruFileLog 有 25 行/秒限流, 不会触发这些分支。 */
static void diMruTailTick(void) {
    static unsigned long long offset;
    static BOOL initialized = NO;
    NSString *p = [diMruSharedDir() stringByAppendingPathComponent:@"mru.log"];
    if (!p.length) return;
    NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:p error:NULL];
    unsigned long long size = [attr[NSFileSize] unsignedLongLongValue];
    if (!size) return;
    if (size < offset || !initialized) { offset = 0; initialized = YES; }
    if (size == offset) return;
    const unsigned long long kWindow = 64 * 1024;   /* 单次最多读 64KB */
    const NSInteger kMaxLines = 120;                /* 单次最多 RLog 120 行 */
    unsigned long long backlog = size - offset;
    unsigned long long start = offset;
    if (backlog > kWindow) {
        start = size - kWindow;   /* 积压: 跳过中间历史, 只读尾部窗口 */
    }
    NSFileHandle *h = [NSFileHandle fileHandleForReadingAtPath:p];
    if (!h) return;
    @try {
        [h seekToFileOffset:start];
        NSData *d = [h readDataOfLength:(NSUInteger)MIN(kWindow, size - start)];
        offset = start + d.length;
        if (!d.length) return;
        NSString *text = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
        NSArray *lines = [text componentsSeparatedByString:@"\n"];
        NSInteger total = (NSInteger)lines.count;
        if (backlog > kWindow) {
            RLog(@"[MRU] ...跳过 %llu 字节历史积压, 仅回放尾部 %ld 行(3.2.81 防卡死)",
                 backlog - kWindow, (long)total);
        }
        NSInteger from = total > kMaxLines ? total - kMaxLines : 0;
        for (NSInteger i = from; i < total; i++) {
            NSString *line = lines[i];
            if (line.length) RLog(@"[MRU] %@", line);
        }
    } @catch (__unused NSException *e) {} @finally { [h closeFile]; }
}
static void diMruTailInstall(void) {
    static BOOL done;
    if (done) return;
    done = YES;
    /* 3.2.81: 启动时把积压过大的 mru.log 截到尾部 32KB —— 563 日志里这文件从 11 月
       攒到 158209 行, 每次 respring 都险些把主线程刷死。截断只保留最近日志, 诊断够用。
       用 truncate 保留 inode, 避免 MRU 进程持有旧写句柄继续往已删除文件写。 */
    @try {
        NSString *lp = [diMruSharedDir() stringByAppendingPathComponent:@"mru.log"];
        NSDictionary *la = [[NSFileManager defaultManager] attributesOfItemAtPath:lp error:NULL];
        unsigned long long lsz = [la[NSFileSize] unsignedLongLongValue];
        const unsigned long long kKeep = 32 * 1024;
        if (lsz > kKeep) {
            NSFileHandle *lh = [NSFileHandle fileHandleForWritingAtPath:lp];
            if (lh) {
                [lh truncateFileAtOffset:(unsigned long long)(lsz - kKeep)];
                [lh closeFile];
                RLog(@"[MRU] 已截断积压日志 %llu → %llu 字节(3.2.81 防卡死)", lsz, kKeep);
            }
        }
    } @catch (__unused NSException *e) {}
    NSTimer *t = [NSTimer timerWithTimeInterval:2.0 repeats:YES block:^(NSTimer *timer) {
        @try { diMruTailTick(); } @catch (__unused NSException *e) {}
    }];
    [NSRunLoop.mainRunLoop addTimer:t forMode:NSRunLoopCommonModes];
    diMruTailTick();
}
/* ============ 3.0.3: 内置播放器(NativePlayerOriginal)接入自检 ============
   症状: 设置里改尺寸/开关都写进去了, 桌面一点变化都没有, 也不崩。
   根因: 播放器构造函数里有一道硬门槛(反编译 0.3.20 启动段确认):
        Enabled 必须是 NSNumber 且为 true,
        并且 ActivationVersion 必须字符串等于 "0.3.1";
   两道门槛任一不过就直接 return —— 一个 hook 都不装, 所以表现成"设置无效"。
   原版设置面板拨开关时会把这两个键一起写, 我们复刻的面板只写了 Enabled,
   ActivationVersion 从来没写过 → 播放器永远停在门外。
   这里在 SpringBoard 里: ①补写激活键(仅当用户没显式关闭) ②确认 dylib 是否真的注入,
   必要时按本 dylib 所在目录手动 dlopen, 结果全部写进主日志。 */
static NSString *const kNPPlayerDomain = @"com.local.playerexact";
static NSString *const kNPActivationVer = @"0.3.1";

static BOOL diNPImageLoaded(void) {
    uint32_t n = _dyld_image_count();
    for (uint32_t i = 0; i < n; i++) {
        const char *nm = _dyld_get_image_name(i);
        if (nm && strstr(nm, "NativePlayerOriginal")) return YES;
    }
    return NO;
}

static void diNPHealPrefs(void) {
    CFStringRef dom = (__bridge CFStringRef)kNPPlayerDomain;
    {
        /* 3.2.7: 总开关关闭时不要补写激活键, 也不要把 Enabled 拉回 true */
        id mv = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("enabled"), CFSTR("com.abgg332.driftisland")));
        BOOL master = [mv isKindOfClass:NSNumber.class] ? [mv boolValue] : NO;
        if (!master) { RLog(@"[播放器] 漂流岛总开关关闭, 不补写激活键"); return; }
    }
    CFPreferencesAppSynchronize(dom);
    NSNumber *en = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("Enabled"), dom));
    NSString *av = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("ActivationVersion"), dom));
    if (![av isKindOfClass:NSString.class]) av = nil;
    BOOL keyExists = [en isKindOfClass:NSNumber.class];
    BOOL on = keyExists ? en.boolValue : YES;   /* 键缺失=新装, 与设置页默认(开)保持一致 */
    if (!on) {
        RLog(@"[播放器] 总开关是关的(用户手动关过), 不补写激活键");
        return;
    }
    if (!keyExists || ![av isEqualToString:kNPActivationVer]) {
        CFPreferencesSetAppValue(CFSTR("Enabled"), kCFBooleanTrue, dom);
        CFPreferencesSetAppValue(CFSTR("ActivationVersion"), (__bridge CFPropertyListRef)kNPActivationVer, dom);
        CFPreferencesSetAppValue(CFSTR("StartupPendingVersion"), NULL, dom);
        CFPreferencesSetAppValue(CFSTR("StartupPendingToken"), NULL, dom);
        CFPreferencesAppSynchronize(dom);
        RLog(@"[播放器] 已补写激活键: Enabled=true ActivationVersion=%@ (原 Enabled=%@ 原 ActivationVersion=%@)",
             kNPActivationVer, en ?: @"(无)", av ?: @"(无)");
    } else {
        RLog(@"[播放器] 激活键正常: Enabled=true ActivationVersion=%@", av);
    }
}

static void diNPProbe(void) {
    if (diNPImageLoaded()) {
        RLog(@"[播放器] NativePlayerOriginal 已被注入本进程");
        return;
    }
    /* 没注入: 先按本 dylib 所在目录找, 再退回两种常见布局, 手动 dlopen 并把失败原因打出来 */
    NSMutableArray<NSString *> *cands = [NSMutableArray array];
    Dl_info info;
    if (dladdr((void *)&diNPProbe, &info) && info.dli_fname) {
        NSString *self0 = [NSString stringWithUTF8String:info.dli_fname];
        NSString *dir = [self0 stringByDeletingLastPathComponent];
        if (dir.length) [cands addObject:[dir stringByAppendingPathComponent:@"NativePlayerOriginal.dylib"]];
    }
    [cands addObject:@"/var/jb/Library/MobileSubstrate/DynamicLibraries/NativePlayerOriginal.dylib"];
    [cands addObject:@"/Library/MobileSubstrate/DynamicLibraries/NativePlayerOriginal.dylib"];
    for (NSString *p in cands) {
        if (![[NSFileManager defaultManager] fileExistsAtPath:p]) {
            RLog(@"[播放器] 候选路径不存在: %@", p);
            continue;
        }
        void *h = dlopen(p.UTF8String, RTLD_NOW);
        if (h) {
            RLog(@"[播放器] 手动 dlopen 成功: %@", p);
            return;
        }
        const char *err = dlerror();
        RLog(@"[播放器] dlopen 失败: %@ → %s", p, err ? err : "(无错误信息)");
    }
}

/* ============ 3.0.4: 播放器"到底走到哪一步"全链路诊断 ============
   3.0.3 的日志证明: 激活键对、主 dylib 也注入了, 但设置照样无效 —— 说明它卡在
   启动函数的后半段(runtime 校验 / hook 安装)。这几条日志一次把下列事实全部量化:
     ① Runtime/Layout 到底有没有被它 dlopen 上(镜像表);
     ② 我们按它的路径手动 dlopen 时能不能成功, 失败原因是什么;
     ③ 它该 hook 的那几个方法, IMP 现在指向系统镜像还是已被替换(判断 hook 装没装);
     ④ 整个偏好域的内容(看它有没有写 StartupPending, 即启动跑到哪一步)。 */
static NSString *diNPAppSupportDir(void) {
    Dl_info info;
    if (!dladdr((void *)&diNPProbe, &info) || !info.dli_fname) return nil;
    NSString *p = [NSString stringWithUTF8String:info.dli_fname];
    /* <root>/Library/MobileSubstrate/DynamicLibraries/xxx.dylib → 删 4 层回到 <root> */
    for (int i = 0; i < 4; i++) p = [p stringByDeletingLastPathComponent];
    if (!p.length) return nil;
    return [p stringByAppendingPathComponent:@"Library/Application Support/NativePlayerOriginal"];
}

static void diNPImages(void) {
    uint32_t n = _dyld_image_count();
    NSMutableArray *hit = [NSMutableArray array];
    for (uint32_t i = 0; i < n; i++) {
        const char *nm = _dyld_get_image_name(i);
        if (nm && (strstr(nm, "NPROriginal") || strstr(nm, "NativePlayerOriginal")))
            [hit addObject:[NSString stringWithUTF8String:nm]];
    }
    RLog(@"[播放器][诊断] 已加载播放器镜像 %lu 个: %@", (unsigned long)hit.count,
         hit.count ? [hit componentsJoinedByString:@" | "] : @"无");
}

static void diNPProbeRuntime(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = diNPAppSupportDir();
    BOOL exist = dir && [fm fileExistsAtPath:dir];
    RLog(@"[播放器][诊断] 资源目录=%@ 存在=%@", dir ?: @"(nil)", exist ? @"是" : @"否");
    if (!exist) {
        RLog(@"[播放器][诊断] 资源目录不存在, 播放器必定在 dlopen 这一步失败");
        return;
    }
    NSArray *fs = [fm contentsOfDirectoryAtPath:dir error:NULL];
    RLog(@"[播放器][诊断] 目录内容=%@", [fs componentsJoinedByString:@","] ?: @"(空)");
    for (NSString *fn in @[ @"NPROriginalRuntime.dylib", @"NPROriginalRuntime3x2B.dylib",
                            @"NPROriginalLayout.dylib", @"NPROriginalLayout3x2B.dylib" ]) {
        NSString *full = [dir stringByAppendingPathComponent:fn];
        void *h = dlopen(full.UTF8String, RTLD_NOW);
        if (!h) {
            const char *e = dlerror();
            RLog(@"[播放器][诊断] dlopen %@ 失败: %s", fn, e ? e : "(无错误信息)");
            continue;
        }
        void *s1 = dlsym(h, "CCFAllowedSizesForModuleIdentifier");
        void *s2 = dlsym(h, "EVOPref");
        RLog(@"[播放器][诊断] dlopen %@ 成功 CCFAllowedSizes=%p EVOPref=%p", fn, s1, s2);
    }
}

/* 判断它的 hook 装没装: 没装 = IMP 还在系统镜像里; 装了 = IMP 会被换成不在任何镜像里的蹦床。
   返回值 = 已确认被替换的方法数(0 = 播放器一个 hook 都没装上)。 */
static int diNPHookCheck(void) {
    int hooked = 0;
    NSArray *pairs = @[ @[@"MRUNowPlayingViewController", @"layoutSubviews"],
                        @[@"MRUControlCenterViewController", @"layoutSubviews"],
                        @[@"MRUNowPlayingView", @"layoutSubviews"],
                        @[@"CCUIModuleCollectionViewController", @"willOpenExpandedModule:"] ];
    for (NSArray *p in pairs) {
        NSString *cn = p[0], *sn = p[1];
        Class c = NSClassFromString(cn);
        if (!c) { RLog(@"[播放器][hook] 类 %@ 不存在", cn); continue; }
        Method m = class_getInstanceMethod(c, NSSelectorFromString(sn));
        if (!m) { RLog(@"[播放器][hook] %@ 无方法 %@", cn, sn); continue; }
        IMP imp = method_getImplementation(m);
        Dl_info di;
        const char *img = "";
        if (dladdr((void *)imp, &di) && di.dli_fname) img = di.dli_fname;
        BOOL sys = (strstr(img, "/System/") != NULL) || (strstr(img, "SpringBoard.app") != NULL);
        if (!sys) hooked++;
        RLog(@"[播放器][hook] %@ %@ → %s%s", cn, sn, img[0] ? img : "(无镜像)",
             sys ? "" : " [已替换]");
    }
    return hooked;
}

static void diNPDumpDomain(void) {
    CFStringRef dom = CFSTR("com.local.playerexact");
    CFPreferencesAppSynchronize(dom);
    NSArray *keys = CFBridgingRelease(CFPreferencesCopyKeyList(dom, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
    if (!keys.count) { RLog(@"[播放器][域] 空"); return; }
    RLog(@"[播放器][域] 共 %lu 个键", (unsigned long)keys.count);
    for (NSString *k in keys) {
        if (![k isKindOfClass:NSString.class]) continue;
        id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)k, dom));
        RLog(@"[播放器][域] %@ = %@", k, v ?: @"(nil)");
    }
}

/* ================= 3.0.6: 播放器封面「圆角头像」+ 3×2 按钮抖动 =================
   用户给的「音乐旋转」tweak(cn.zqbb.musicrotation) 整包只有 6 个 selector:
       layoutSubviews / bounds / bezierPathWithOvalInRect: / layer / CGPath
       setPath: / setMask: / animationForKey: / animationWithKeyPath: …
   它做的事就两件:
       ① layoutSubviews 里把封面的 layer.mask 换成"内切圆"的 CAShapeLayer;
       ② 同一层加一条 0→2π 的无限旋转动画(setRepeatCount/setFillMode:forwards)。
   这里按同样做法并进本 tweak —— 不再依赖那个 dylib 的 arm64e 架构和加载时机:
       · 目标 = 控制中心播放器 MRUNowPlayingView 里的封面(类名含 Artwork);
       · 开关 = com.local.playerexact / ArtworkRotationEnabled(面板同一个键);
       · 关掉时立刻摘蒙版(旋转由内置播放器按同一个键控制, 不重复加动画)。
   3×2 的按钮抖动: 内置播放器的旋转装配会对播放器子视图逐个挂动画, 3×2 布局下
   上/下一首和播放键的图层也会被带上, 每来一次 layout 就重新从 0 开始 → 看起来
   一抖一抖。这里在播放器 layout 之后把"传送按钮上的循环/自动往返动画"摘掉,
   只动按钮, 不碰封面。 */
@interface DIArtMaskState : NSObject
@property (nonatomic, strong) CAShapeLayer *mask;
@property (nonatomic, strong) CALayer *origMask;   /* 必须强引用: 换掉后系统层没人持有, 弱引用会变 nil 还原不回去 */
@property (nonatomic, assign) CGFloat origRadius;
@property (nonatomic, assign) BOOL origClip;
@property (nonatomic, assign) CATransform3D origTransform;
@property (nonatomic, assign) CGPoint origAnchor;      /* 3.0.19: 原始锚点(不居中会"绕外围转") */
@property (nonatomic, assign) CGSize lastSize;
@property (nonatomic, assign) CFTimeInterval spinTS;   /* 3.0.15: 旋转起始时刻, 重挂时按相位续上 */
@property (nonatomic, assign) BOOL assetOn;                /* 3.0.39: 当前蒙版是"遮罩素材"而不是内切圆 */
@property (nonatomic, weak) UIImage *assetImg;             /* 3.0.39: 上次贴上去的那张素材(换素材要重贴) */
@end

// [Tweak.mm 行 21014-21014]
static UIImage *gDIBgImage = nil;

// [Tweak.mm 行 21015-21015]
static UIImage *diFxArtworkImage=nil;

// [Tweak.mm 行 21103-21103]
static CFStringRef *gMRArtworkKeyPtr = NULL;

// [Tweak.mm 行 21104-21104]
static CFStringRef *gMRRateKeyPtr = NULL;      /* 3.0.17: 播放速率, 判断"暂停/停止" */

// [Tweak.mm 行 21105-21105]
static CFStringRef *gMRTitleKeyPtr = NULL;

// [Tweak.mm 行 21106-21106]
static BOOL gMRTried = NO;

// [Tweak.mm 行 21108-21127]
static void diNPLoadMediaRemote(void) {
    if (gMRTried) return;
    gMRTried = YES;
    void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (!h) h = dlopen(NULL, RTLD_NOW);
    if (!h) return;
    *(void **)&gMRGetNowPlayingInfo = dlsym(h, "MRMediaRemoteGetNowPlayingInfo");
    *(void **)&gMRRegisterNotes = dlsym(h, "MRMediaRemoteRegisterForNowPlayingNotifications");
    gMRArtworkKeyPtr = (CFStringRef *)dlsym(h, "kMRMediaRemoteNowPlayingInfoArtworkData");
    gMRRateKeyPtr = (CFStringRef *)dlsym(h, "kMRMediaRemoteNowPlayingInfoPlaybackRate");
    gMRTitleKeyPtr = (CFStringRef *)dlsym(h, "kMRMediaRemoteNowPlayingInfoTitle");
    /* 3.0.15: 不注册的话 kMRMediaRemoteNowPlayingInfoDidChangeNotification 根本不会
       投递到 Darwin 通知中心 —— 这是"切歌背景不跟着换"的根因之一。 */
    if (gMRRegisterNotes) {
        @try { gMRRegisterNotes(dispatch_get_main_queue()); RLog(@"[背景] 已向 MediaRemote 注册播放通知"); }
        @catch (__unused NSException *e) {}
    }
    if (!gMRGetNowPlayingInfo)
        RLog(@"[背景] MediaRemote 取不到 MRMediaRemoteGetNowPlayingInfo, 背景暂不可用");
}

// [Tweak.mm 行 21759-21759]
static NSString *const di31ModuleID=@"com.apple.mediaremote.controlcenter.nowplaying";

// [Tweak.mm 行 21796-21801]
static id di31Instance(id self,SEL cmd,id metadata,id module,DI31LayoutSize prototype){
    SEL selector=NSSelectorFromString(@"moduleIdentifier");
    id identifier=[metadata respondsToSelector:selector]?((id(*)(id,SEL))objc_msgSend)(metadata,selector):nil;
    if(di31KeyOn() && [identifier isEqual:di31ModuleID])prototype=(DI31LayoutSize){3,1};
    return di31InstanceOrig(self,cmd,metadata,module,prototype);
}

// [Tweak.mm 行 22663-22663]
static __weak UIView *gDIRhythmTarget = nil;

// [Tweak.mm 行 22731-22731]
static float gDIKick = 0.0f;           /* 视觉包络: 3.0.74 起由统一顺滑包络推进(45ms 顶/170ms 落) */

// [Tweak.mm 行 23021-23029]
static UIColor *diRhythmHexColor(NSString *hex, UIColor *def) {
    if(![hex isKindOfClass:NSString.class])return def;
    NSString *v=[hex stringByReplacingOccurrencesOfString:@"#" withString:@""];
    if(v.length!=6 && v.length!=8)return def;
    unsigned long long n=0;if(![[NSScanner scannerWithString:v] scanHexLongLong:&n])return def;
    CGFloat alpha=1;
    if(v.length==8){alpha=(n&255)/255.0;n>>=8;}
    return [UIColor colorWithRed:((n>>16)&255)/255.0 green:((n>>8)&255)/255.0 blue:(n&255)/255.0 alpha:alpha];
}

// [Tweak.mm 行 23055-23055]
static CALayer *gDIDotClipLayer = nil;    /* 3.0.58: 粒子容器(带"挖掉专辑"的遮罩) */

// [Tweak.mm 行 23056-23056]
static CAShapeLayer *gDIDotMaskLayer = nil;

// [Tweak.mm 行 23057-23057]
static float gDICoverScaleNow = 1.0f;     /* 封面当前缩放(遮罩孔跟着走) */

// [Tweak.mm 行 23058-23058]
static int gDIDotCount = 0;

// [Tweak.mm 行 23061-23061]
static float diFxRand01(void) { return (float)arc4random_uniform(10000)/10000.0f; }

// [Tweak.mm 行 23064-23075]
static CGFloat diFxShapeSide(int shape) {
    switch (shape) {
        case 1:  return 8.0f;    /* 菱形: 高 8.0 */
        case 2:  return 4.9f;    /* 圆: ⌀4.9 */
        case 3:  return 9.2f;    /* 四角星: ±4.6 */
        default: return 6.6f;    /* 三角: 高 6.6 */
    }
}

// [Tweak.mm 行 23076-23083]
static CGFloat diFxShapeLine(int shape) {
    switch (shape) {
        case 1:  return 1.10f;
        case 2:  return 0.70f;
        case 3:  return 0.95f;
        default: return 1.15f;
    }
}

// [Tweak.mm 行 23084-23118]
static CGPathRef diFxShapePath(int shape, CGFloat m) {
    CGMutablePathRef p = CGPathCreateMutable();
    if (m < 0.05f) m = 0.05f;
    switch (shape) {
        case 1:   /* 菱形: (0,-4) → (3.1,0) → (0,4) → (-3.1,0) */
            CGPathMoveToPoint(p, NULL, 0.0f, -4.0f * m);
            CGPathAddLineToPoint(p, NULL, 3.1f * m, 0.0f);
            CGPathAddLineToPoint(p, NULL, 0.0f, 4.0f * m);
            CGPathAddLineToPoint(p, NULL, -3.1f * m, 0.0f);
            CGPathCloseSubpath(p);
            break;
        case 2:   /* 实心圆: rect(-2.45,-2.45,4.9,4.9) */
            CGPathAddEllipseInRect(p, NULL,
                CGRectMake(-2.45f * m, -2.45f * m, 4.9f * m, 4.9f * m));
            break;
        case 3:   /* 四角星: 外尖 ±4.6 / 内尖 ±1.15 */
            CGPathMoveToPoint(p, NULL, 0.0f, -4.6f * m);
            CGPathAddLineToPoint(p, NULL, 1.15f * m, -1.15f * m);
            CGPathAddLineToPoint(p, NULL, 4.6f * m, 0.0f);
            CGPathAddLineToPoint(p, NULL, 1.15f * m, 1.15f * m);
            CGPathAddLineToPoint(p, NULL, 0.0f, 4.6f * m);
            CGPathAddLineToPoint(p, NULL, -1.15f * m, 1.15f * m);
            CGPathAddLineToPoint(p, NULL, -4.6f * m, 0.0f);
            CGPathAddLineToPoint(p, NULL, -1.15f * m, -1.15f * m);
            CGPathCloseSubpath(p);
            break;
        default:  /* 三角: (0,-3.8) → (3.3,2.8) → (-3.3,2.8) */
            CGPathMoveToPoint(p, NULL, 0.0f, -3.8f * m);
            CGPathAddLineToPoint(p, NULL, 3.3f * m, 2.8f * m);
            CGPathAddLineToPoint(p, NULL, -3.3f * m, 2.8f * m);
            CGPathCloseSubpath(p);
            break;
    }
    return p;
}

// [Tweak.mm 行 23135-23162]
static void diFxEnsurePool(UIView *host) {
    if (!host) return;
    CALayer *hl = host.layer;
    if (!hl) return;
    if (!gDIDotClipLayer) {
        gDIDotClipLayer = [CALayer layer];
        gDIDotClipLayer.zPosition = 960.0f;
    }
    if (gDIDotClipLayer.superlayer != hl) [hl addSublayer:gDIDotClipLayer];
    /* 3.0.79: 暂停时整个容器被设为透明(彻底隐藏), 恢复播放要还原 */
    if (gDIDotClipLayer.opacity < 0.99f) gDIDotClipLayer.opacity = 1.0f;
    for (int i = 0; i < DI_DOT_CAP; i++) {
        CALayer *l = gDIDotLayer[i];
        if (!l) {
            l = [CAShapeLayer layer];
            l.opacity = 0.0f;
            l.contentsScale = UIScreen.mainScreen.scale;
            gDIDotLayer[i] = l;
        }
        if (l.superlayer != gDIDotClipLayer) [gDIDotClipLayer addSublayer:l];
    }
}

// [Tweak.mm 行 23165-23203]
static void diFxUpdateMask(CGRect cover, float coverScale) {
    if (!gDIDotClipLayer) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CALayer *sup = gDIDotClipLayer.superlayer;
    /* 统一用 (0,0) 原点的坐标: 容器层 bounds 和遮罩 frame 都按这个来,
       免得宿主 bounds.origin 不为 0 时孔偏掉。 */
    CGSize hs = sup ? sup.bounds.size : cover.size;
    CGRect b = CGRectMake(0, 0, hs.width, hs.height);
    if (!CGSizeEqualToSize(gDIDotClipLayer.bounds.size, hs)) {
        gDIDotClipLayer.bounds = b;
        gDIDotClipLayer.position = CGPointMake(hs.width / 2.0, hs.height / 2.0);
    }
    /* 3.0.61: 孔**固定** 1.02R, 绝不跟封面缩放走。
       474 用户: "专辑跟随律动怎么会加到粒子上呢? 我要的是专辑" —— 根就在这一行:
       孔跟着封面一涨一缩, 边缘那圈粒子每一下鼓点被"吃掉"又"吐出来",
       看上去就是粒子在跟着鼓点抽。现在孔不动, 粒子的可见范围就完全由它自己的
       漂移决定; 封面涨到 1.18R 时顶多在边缘盖住几颗粒子(物理上就该被挡住)。 */
    CGFloat r = MAX(4.0, cover.size.width * 0.5 * 1.02 * MAX(0.01f,coverScale));
    CGPoint c = CGPointMake(CGRectGetMidX(cover) - (sup ? sup.bounds.origin.x : 0.0),
                            CGRectGetMidY(cover) - (sup ? sup.bounds.origin.y : 0.0));
    static CGRect lastB; static CGPoint lastC; static CGFloat lastR;
    if (gDIDotMaskLayer && CGRectEqualToRect(lastB, b)
        && fabs(lastC.x - c.x) < 0.5 && fabs(lastC.y - c.y) < 0.5
        && fabs(lastR - r) < 0.4) { [CATransaction commit]; return; }
    lastB = b; lastC = c; lastR = r;
    if (!gDIDotMaskLayer) {
        gDIDotMaskLayer = [CAShapeLayer layer];
        gDIDotMaskLayer.fillRule = kCAFillRuleEvenOdd;
        gDIDotClipLayer.mask = gDIDotMaskLayer;
    }
    gDIDotMaskLayer.frame = b;
    CGMutablePathRef mp = CGPathCreateMutable();
    CGPathAddRect(mp, NULL, b);
    CGPathAddEllipseInRect(mp, NULL, CGRectMake(c.x - r, c.y - r, r * 2, r * 2));
    gDIDotMaskLayer.path = mp;
    CGPathRelease(mp);
    [CATransaction commit];
}

// [Tweak.mm 行 23211-23223]
static UIColor *diFxParticleColorBetween(UIColor *a, UIColor *b, float t) {
    if (!a) a = [UIColor colorWithRed:1.000 green:1.000 blue:0.737 alpha:1.0]; /* #FFFFBC */
    if (!b) b = [UIColor colorWithRed:0.749 green:0.804 blue:0.973 alpha:1.0]; /* #BFCDF8 */
    CGFloat ar = 1, ag = 1, ab = 1, aa = 1, br = 1, bg = 1, bb = 1, ba = 1;
    [a getRed:&ar green:&ag blue:&ab alpha:&aa];
    [b getRed:&br green:&bg blue:&bb alpha:&ba];
    if (t < 0) t = 0;
    if (t > 1) t = 1;
    return [UIColor colorWithRed:ar + (br - ar) * t
                           green:ag + (bg - ag) * t
                            blue:ab + (bb - ab) * t
                           alpha:aa + (ba-aa)*t];
}

// [Tweak.mm 行 23226-23298]
   u1/u2/u3 = arc4random_uniform(10000)/10000:
     angle    = 2π·u1
     radius   = 31.5 + 2.5·u2          (它的布局单位; 这里按封面半径 R/30 等比缩放)
     speed    = 5 + 7·u3 + 4·E          (E = 环能量, 越响初速越快)
     rotation = 2π·u2                   (初始自转角)
     spin     = (u1-0.5)·1.4            (自转速度, rad/s)
     maxLife  = 1.9 + 1.4·u3            (1.9~3.3s)
     style    = rand(4)
   之前那套是"8~14s 寿命 + 摆动 + 鼓点冲量 + 恒定向外 3.5~7px/s", 完全不同。 */
static void diFxSpawnDot(UIView *host, CGRect cover, float energy) {
    if (!host) return;
    diFxEnsurePool(host);
    int slot = -1;
    for (int i = 0; i < DI_DOT_CAP; i++)
        if (gDIDots[i].life <= 0) { slot = i; break; }
    if (slot < 0) return;
    DIDot *d = &gDIDots[slot];

    float E = energy;
    if (E < 0.0f) E = 0.0f;
    if (E > 1.0f) E = 1.0f;
    CGFloat R = cover.size.width * 0.5f;
    if (R < 6.0f) R = 6.0f;
    CGFloat k = R / 30.0f;                 /* 参考实现里环半径≈30pt */

    float u1 = diFxRand01(), u2 = diFxRand01(), u3 = diFxRand01();
    d->ang    = (float)(2.0 * M_PI) * u1;
    d->rad    = (float)((31.5 + 2.5 * u2) * k);
    d->drift  = (float)((5.0 + 7.0 * u3 + 4.0 * E) * k);   /* 径向速度 pt/s */
    d->push   = 0.0f;
    d->sway   = 0.0f;  d->swayAmp = 0.0f;  d->swayPhase = 0.0f;
    d->rot    = (float)(2.0 * M_PI) * u2;
    d->rotSpd = (u1 - 0.5f) * 1.4f;
    d->shape  = (int)arc4random_uniform(4);
    d->maxLife = 1.9f + 1.4f * u3;
    d->life    = d->maxLife;
    d->phase   = 0.0f;
    d->beatGain = 0.0f;
    d->tint    = diFxRand01();
    gDIDotCount++;

    float m = (float)rhythmParticleSize;
    if (m < 0.05f) m = 0.05f;
    CGFloat side = diFxShapeSide(d->shape) * m;
    d->size = (float)side;

    UIColor *pa = nil, *pb = nil;
    diColorPalette(particleColorMode, nil, nil, gDIParticleColA, gDIParticleColB,
                   gDIHuePhase, YES, &pa, &pb);
    UIColor *tint = diFxParticleColorBetween(pa, pb, d->tint);

    CALayer *layer = gDIDotLayer[slot];
    if (!layer) layer = [CAShapeLayer layer];
    CAShapeLayer *sl = (CAShapeLayer *)layer;
    /* bounds 以 0 为中心(负原点): anchorPoint(0.5,0.5) 正好落在 position 上,
       路径画在 0 附近就居中 —— 以前 bounds 从 (0,0) 起, 图形整体偏左上半个身位。 */
    sl.bounds = CGRectMake(-side * 0.5f, -side * 0.5f, side, side);
    CGPathRef path = diFxShapePath(d->shape, m);
    sl.path = path;
    CGPathRelease(path);
    if (d->shape == 2) {                       /* 实心圆 */
        sl.fillColor = tint.CGColor;
        sl.strokeColor = UIColor.clearColor.CGColor;
        sl.lineWidth = 0.0f;
    } else {                                   /* 空心几何: 只描边, 内部必须透明 */
        sl.fillColor = UIColor.clearColor.CGColor;
        sl.strokeColor = tint.CGColor;
        sl.lineWidth = diFxShapeLine(d->shape) * m;
    }
    sl.lineJoin = kCALineJoinRound;
    sl.shadowOpacity = 0.0f;
    sl.opacity = 0.0f;
}

// [Tweak.mm 行 23309-23410]
   life -= dt; radius += speed·dt; rotation += spin·dt;
   progress = 1 - life/max(maxLife,0.16);
   fadeIn   = min(progress/0.001, 1)      (出生即满, 没有 0.8s 淡入)
   fadeOut  = min(life/0.72, 1)           (最后 0.72s 线性淡出)
   opacity  = 粒子透明 · fadeIn · fadeOut
   position = center + radius·(cos angle, sin angle)
   scale    = 0.72 + 0.48·progress        (慢慢变大, 不是鼓点放大)
   transform= rotateZ(rotation) × scale
   angle 一帧都不变 —— 粒子只沿出生方向直线外飘, 不绕圈、不摆动、不吃鼓点。 */
static void diFxUpdateDots(UIView *host, CGRect cover, float dt,
                           float energy, BOOL active) {
    if (!host) return;
    (void)energy;
    if (gDICoverScaleNow <= 0.05f) gDICoverScaleNow = 1.0f;
    diFxUpdateMask(cover,(rhythmOn?gDICoverScaleNow:1.0f)*diAlbumGroupSize);
    if(gDIDotClipLayer){
        [CATransaction begin];[CATransaction setDisableActions:YES];
        gDIDotClipLayer.sublayerTransform=CATransform3DIdentity;
        [CATransaction commit];
    }
    if (gDIDotCount == 0) return;

    CGFloat cx = CGRectGetMidX(cover) - host.bounds.origin.x;
    CGFloat cy = CGRectGetMidY(cover) - host.bounds.origin.y;
    int limit = rhythmParticleCount;
    if (limit < 0) limit = 0;
    if (limit > DI_DOT_CAP) limit = DI_DOT_CAP;
    /* 3.1.62: 接回 16 系统同源的客户端鼓点 gDIKick(45ms 顶/170ms 落的平滑包络)。
       3.0.95~3.1.61 这里被写成 float beat = 0.0f, 于是 pulse/径向增益/
       0.60 缩放/0.22 alpha 全被掐死 → 514 日志「粒子鼓点 两秒峰值=0.000」恒 0,
       粒子只剩出生率+自然漂移, 用户反馈「粒子律动不明显、震动幅度不大」。
       gDIKick 在 17 上由客户端五条件检测驱动(日志 kick峰=1.0000 满幅工作),
       与 16 完全同源; 暂停时包络自然归 0 不会误触发。 */
    float beat = fminf(1.0f, fmaxf(0.0f, gDIKick));
    float strength = fminf(2.0f, fmaxf(0.0f, (float)rhythmParticleStrength));
    float beatTarget = beat * strength;
    float alphaMul = (float)rhythmParticleAlpha;
    if (alphaMul < 0.0f) alphaMul = 0.0f;
    if (alphaMul > 1.6f) alphaMul = 1.6f;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    int alive = 0;
    for (int i = 0; i < DI_DOT_CAP; i++) {
        DIDot *d = &gDIDots[i];
        CALayer *layer = gDIDotLayer[i];
        if (!layer) continue;
        if (d->life <= 0.0f) {                 /* 空槽: 只保证不可见, 不动图层树 */
            if (layer.opacity != 0.0f) layer.opacity = 0.0f;
            continue;
        }
        /* 停用 / 暂停 / 超出「粒子数量」: 直接判死并留在池里等重用(参考实现的做法) */
        if (!active || !rhythmParticlesOn || i >= limit) {
            d->life = 0.0f;
            layer.opacity = 0.0f;
            continue;
        }
        d->life -= dt;
        if (d->life <= 0.0f) {
            d->life = 0.0f;
            layer.opacity = 0.0f;
            continue;
        }
        d->rad += d->drift * dt;
        d->rot += d->rotSpd * dt;

        float progress = 1.0f - d->life / MAX(d->maxLife, 0.16f);
        if (progress < 0.0f) progress = 0.0f;
        if (progress > 1.0f) progress = 1.0f;
        float fadeIn  = MIN(progress / 0.001f, 1.0f);
        float fadeOut = MIN(d->life / 0.72f, 1.0f);
        d->beatGain = beatTarget;
        float pulse = beatTarget;
        float alpha = alphaMul * fadeIn * fadeOut * (1.0f + 0.22f * pulse);
        if (alpha < 0.0f) alpha = 0.0f;
        if (alpha > 1.0f) alpha = 1.0f;

        /* Offset is transient, never accumulated into drift: no speed runaway. */
        float radialPulse = cover.size.width * 0.055f * pulse;
        // Reference artRingContainer scales particle offsets AND glyphs together.
        // Keep the verified visible host; apply the same affine transform numerically.
        float groupScale = (rhythmOn?gDICoverScaleNow:1.0f)*diAlbumGroupSize; // offsets and glyphs, fixed center
        layer.position = CGPointMake(cx + cosf(d->ang) * ((d->rad + radialPulse)*groupScale),
                                     cy + sinf(d->ang) * ((d->rad + radialPulse)*groupScale));
        layer.opacity = alpha;
        float sc = (0.72f + 0.48f * progress) * (1.0f + 0.60f * pulse) * groupScale;
        CATransform3D tr = CATransform3DMakeRotation(d->rot, 0, 0, 1);
        layer.transform = CATransform3DScale(tr, sc, sc, 1.0f);
        alive++;
    }
    gDIDotCount = alive;
    [CATransaction commit];
    static CFTimeInterval particleProbeAt = 0;
    static float particlePeak = 0;
    particlePeak = fmaxf(particlePeak, beatTarget);
    CFTimeInterval probeNow = CACurrentMediaTime();
    if (logEnabled && active && probeNow - particleProbeAt >= 10.0) {
        RLog(@"[粒子鼓点] 存活=%d 强度=%.2f 两秒峰值=%.3f 缩放增益=%.3f 径向增益=%.2fpt 同步组缩放=%.4f 额外弹跳=%d", alive, strength, particlePeak, 0.60f*particlePeak, cover.size.width*0.055f*particlePeak, gDICoverScaleNow, diParticleExtraBeat);
        particleProbeAt = probeNow;
        particlePeak = 0;
    }
}

// [Tweak.mm 行 24324-24331]
static UIColor *diHSB(double h, double sat, double bri) {
    h = fmod(h, 1.0); if (h < 0) h += 1.0;
    return [UIColor colorWithHue:h saturation:sat brightness:bri alpha:1.0];
}

// [Tweak.mm 行 24332-24345]
static void diRGB2HSB(UIColor *c, double *h, double *s, double *b) {
    CGFloat r=0,g=0,bb=0,a=0;
    if (![c getRed:&r green:&g blue:&bb alpha:&a]) { *h=0; *s=0; *b=1; return; }
    double mx = MAX(r, MAX(g, bb)), mn = MIN(r, MIN(g, bb));
    double d = mx - mn;
    double hh = 0;
    if (d > 1e-6) {
        if (mx == r) hh = fmod((g - bb) / d, 6.0);
        else if (mx == g) hh = (bb - r) / d + 2.0;
        else hh = (r - g) / d + 4.0;
        hh /= 6.0; if (hh < 0) hh += 1.0;
    }
    *h = hh; *s = (mx > 1e-6) ? d / mx : 0; *b = mx;
}

// [Tweak.mm 行 24348-24390]
static UIColor *diCoverAverageColor(UIView *cover) {
    if (!cover) return nil;
    UIImage *img = diFxArtworkImage;
    NSMutableArray *st = [NSMutableArray arrayWithObject:cover];
    int budget = 300;
    while (!img && st.count && budget-- > 0) {
        UIView *v = st.lastObject; [st removeLastObject];
        if ([v isKindOfClass:UIImageView.class]) {
            UIImage *im = ((UIImageView *)v).image;
            if (im) { img = im; break; }
        }
        for (UIView *c in v.subviews) [st addObject:c];
    }
    CGImageRef cg = img.CGImage;
    if (!cg) {
        id cont = cover.layer.contents;
        if (cont && CFGetTypeID((__bridge CFTypeRef)cont)==CGImageGetTypeID()) {
            @try { cg = (__bridge CGImageRef)cont; } @catch (__unused NSException *e) { cg = NULL; }
        }
    }
    if (!cg) return nil;
    static UIImage *cachedImage=nil;static UIColor *cachedColor=nil;
    if(img && img==cachedImage && cachedColor)return cachedColor;
    unsigned char px[6 * 6 * 4] = {0};
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(px, 6, 6, 8, 24, cs, kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    if (!ctx) return nil;
    CGContextDrawImage(ctx, CGRectMake(0, 0, 6, 6), cg);
    CGContextRelease(ctx);
    double r = 0, g = 0, b = 0, n = 0;
    for (int i = 0; i < 36; i++) {
        double rr = px[i*4] / 255.0, gg = px[i*4+1] / 255.0, bb = px[i*4+2] / 255.0;
        double alpha=px[i*4+3]/255.0;
        if(alpha<0.05)continue;
        r+=MIN(1.0,rr/alpha);g+=MIN(1.0,gg/alpha);b+=MIN(1.0,bb/alpha);n+=1;
    }
    if (n < 1) return nil;
    UIColor *result=[UIColor colorWithRed:r/n green:g/n blue:b/n alpha:1.0];
    if(img){cachedImage=img;cachedColor=result;}
    return result;
}

// [Tweak.mm 行 24393-24424]
static void diColorPalette(int mode, NSString *hexA, NSString *hexB,
                           UIColor *defA, UIColor *defB,
                           double huePhase, BOOL forParticles,
                           UIColor **outA, UIColor **outB) {
    if (mode == 0) {
        UIColor *base = gDIRhythmTarget ? diCoverAverageColor(gDIRhythmTarget) : nil;
        if(!base && gDIBgImage) {
            UIImageView *fallback=[[UIImageView alloc]initWithImage:gDIBgImage];
            base=diCoverAverageColor(fallback);
        }
        *outA=base ?: defA; *outB=base ?: defA;
        (void)forParticles;
        return;
    }
    if (mode == 2) {
        /* 3.0.56: 流光不再"写死色相转圈"。以用户自定义的 A/B 为基色, 只让色相缓慢偏移 ——
           这样自定义颜色在流光模式下也真正生效(以前流光完全忽略自定义色, 看着就是"锁死")。 */
        UIColor *a = diRhythmHexColor(hexA, defA ?: [UIColor colorWithRed:0.898 green:0.600 blue:0.443 alpha:1.0]);
        UIColor *b = diRhythmHexColor(hexB, defB ?: [UIColor colorWithRed:0.580 green:0.561 blue:1.000 alpha:1.0]);
        double ha = 0, sa = 0, va = 0, hb = 0, sb = 0, vb = 0;
        diRGB2HSB(a, &ha, &sa, &va);
        diRGB2HSB(b, &hb, &sb, &vb);
        /* 3.0.57: 自定义色**原样使用**。以前这里对粒子做 sat≤0.55 / 提亮, 用户选了正红
           出来是淡粉, 那种"改了跟没改一样"的反馈就是从这来的。自定义 = 你选什么就是什么。 */
        *outA = diHSB(ha + huePhase, sa, va);
        *outB = diHSB(hb + huePhase, sb, vb);
        return;
    }
    *outA = diRhythmHexColor(hexA, defA);
    *outB = diRhythmHexColor(hexB, defB);
    if(mode==1)*outB=*outA;
}

// [Tweak.mm 行 24761-24772]
static CFTimeInterval gDIPlayRateAt = 0;

// [Tweak.mm 行 24774-24793]
static void diPlayRatePoll(void) {
    CFTimeInterval now = CACurrentMediaTime();
    if (now - gDIPlayRateAt < 0.40) return;
    gDIPlayRateAt = now;
    if (!gMRGetNowPlayingInfo) {
        diNPLoadMediaRemote();
        if (!gMRGetNowPlayingInfo) return;
    }
    gMRGetNowPlayingInfo(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^(CFDictionaryRef info) {
        /* 取不到信息时保持上一次判断 —— 一次查询失败不该把特效灭掉,
           更不能把旋转永久冻住(3.1.53: 之前这里误写成 0, 控制中心专辑因此停转)。 */
        if (!info) return;
        CFStringRef key = (gMRRateKeyPtr && *gMRRateKeyPtr) ? *gMRRateKeyPtr : NULL;
        if (!key) return;
        id rv = (__bridge id)CFDictionaryGetValue(info, key);
        if (![rv isKindOfClass:NSNumber.class]) return;
        NSInteger st = ([rv doubleValue] > 0.01) ? 1 : 0;
        dispatch_async(dispatch_get_main_queue(), ^{ gDIPlayRateState = st;diSpinSync352(); });
    });
}

// [Tweak.mm 行 24803-24803]
static int gDIISGlassN = 0;

// [Tweak.mm 行 24805-24811]
static void diISRegisterGlass(UIView *g) {
    if (!g) return;
    for (int i = 0; i < gDIISGlassN; i++) if (gDIISGlasses[i] == g) return;
    if (gDIISGlassN < DI_IS_GLASS_MAX) { gDIISGlasses[gDIISGlassN++] = g; return; }
    for (int i = 1; i < DI_IS_GLASS_MAX; i++) gDIISGlasses[i - 1] = gDIISGlasses[i];
    gDIISGlasses[DI_IS_GLASS_MAX - 1] = g;
}

// [Tweak.mm 行 25383-25407]
   ===================================================================== */

static __weak UIView *gDIISMArt = nil;        /* 当前绑定的小岛头像 */

// [Tweak.mm 行 25408-25408]
static __weak UIView *gDIISMArtCand = nil;    /* 候选(等当前这块下台再换) */

// [Tweak.mm 行 25409-25409]
static UIView *gDIISMGlass = nil;             /* 绑定头像里的那块玻璃 */

// [Tweak.mm 行 25410-25410]
static UIView *gDIISMGlassCand = nil;

// [Tweak.mm 行 25411-25411]
static UIView *gDIISMHost = nil;              /* 粒子宿主: 插在头像**背后** */

// [Tweak.mm 行 25413-25413]
static float gDIISSpawnAcc = 0.0f;

// [Tweak.mm 行 25414-25414]
static int gDIISMDotCount = 0;

// [Tweak.mm 行 25417-25417]
static float gDIISMScaleNow = 1.0f;

// [Tweak.mm 行 25419-25419]
static CFAbsoluteTime gDIISMParamsAt = 0;

// [Tweak.mm 行 25423-25423]
static BOOL gDIISMColDirty = YES;

// [Tweak.mm 行 25424-25424]
static UIColor *gDIISMDefA = nil, *gDIISMDefB = nil;

// [Tweak.mm 行 25427-25427]
static BOOL gDIISMOn = NO, gDIISMBeat = NO, gDIISMPart = NO, gDIISMFlow = NO;

// [Tweak.mm 行 25428-25429]
static double gDIISMAmp = 0.70, gDIISMDotN = 25.0, gDIISMDotA = 0.74,
              gDIISMDotS = 1.0, gDIISMDotP = 1.0;

// [Tweak.mm 行 25430-25430]
static int gDIISMMode = 0;

// [Tweak.mm 行 25442-25442]
static id gDIISMTicker = nil;

// [Tweak.mm 行 25443-25443]
static CADisplayLink *gDIISMRL = nil;

// [Tweak.mm 行 25510-25550]
static BOOL diISMRULoadParams(void) {
    /* 3.0.87: 读失败**不清参数** —— SB 用 writeToFile:atomically 落盘(先写临时文件再改名),
       正好撞上那一瞬间会读不到; 以前读不到就当"关掉", 引擎停 1 秒再起, 表现就是
       "显示一阵一阵的"。现在只有第一次就从来没读到过才算失败。 */
    static BOOL sLoaded = NO;
    NSString *dir = diMruSelfDir();
    if (!dir.length) return sLoaded;
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:
                       [dir stringByAppendingPathComponent:@"fx.plist"]];
    if (![d isKindOfClass:NSDictionary.class]) {
        static CFAbsoluteTime sMissT;
        if (CFAbsoluteTimeGetCurrent() - sMissT > 10.0) {
            sMissT = CFAbsoluteTimeGetCurrent();
            diMruFileLog([NSString stringWithFormat:@"岛特效: fx.plist 读不到 (%@)", dir]);
        }
        return sLoaded;
    }
    sLoaded = YES;
    gDIISMOn   = [d[@"on"] boolValue];
    gDIISMBeat = [d[@"beat"] boolValue];
    gDIISMPart = [d[@"pOn"] boolValue];
    gDIISMFlow = [d[@"flow"] boolValue];
    gDIISMAmp  = [d[@"amp"] doubleValue];
    gDIISMDotN = [d[@"count"] doubleValue];
    gDIISMDotA = [d[@"alpha"] doubleValue];
    gDIISMDotS = [d[@"size"] doubleValue];
    gDIISMDotP = [d[@"str"] doubleValue];
    gDIISMMode = [d[@"mode"] intValue];
    if (gDIISMAmp < 0) gDIISMAmp = 0; if (gDIISMAmp > 2.0) gDIISMAmp = 2.0;
    if (gDIISMDotN < 0) gDIISMDotN = 0; if (gDIISMDotN > 40) gDIISMDotN = 40;
    if (gDIISMDotA < 0.1) gDIISMDotA = 0.1; if (gDIISMDotA > 1.5) gDIISMDotA = 1.5;
    if (gDIISMDotS < 0.1) gDIISMDotS = 0.1; if (gDIISMDotS > 2.0) gDIISMDotS = 2.0;
    if (gDIISMDotP < 0.0) gDIISMDotP = 0.0; if (gDIISMDotP > 2.0) gDIISMDotP = 2.0;
    NSString *ca = d[@"colA"], *cb = d[@"colB"];
    gDIISMDefA = diRhythmHexColor([ca isKindOfClass:NSString.class] ? ca : nil,
                                 [UIColor colorWithRed:1.0 green:1.0 blue:0.706 alpha:1.0]);   /* #FFFFB4 */
    gDIISMDefB = diRhythmHexColor([cb isKindOfClass:NSString.class] ? cb : nil,
                                 [UIColor colorWithRed:0.737 green:0.808 blue:0.988 alpha:1.0]); /* #BCCEFC */
    gDIISMColDirty = YES;
    return YES;
}

// [Tweak.mm 行 25691-25700]
static void diISMClearDots(void) {
    for (int i = 0; i < DI_IS_DOT_MAX; i++) {
        gDIISMDots[i].life = 0.0f;
        if (gDIISMDotLayer[i]) gDIISMDotLayer[i].opacity = 0.0f;
    }
    gDIISMDotCount = 0;
    gDIISSpawnAcc = 0.0f;
    [gDIISMHost removeFromSuperview];
    gDIISMHost = nil;
}

// [Tweak.mm 行 25788-25798]
static BOOL diISMIsCompactArt(UIView *v) {
    if (!v || !v.window || v.hidden || v.alpha < 0.02) return NO;
    CGSize sz = v.bounds.size;
    if (sz.width < 12.0 || sz.height < 12.0) return NO;
    if (sz.width > 34.0 || sz.height > 34.0) return NO;
    return YES;
}

// [Tweak.mm 行 25800-25814]
static void diISMRUBind(UIView *art, UIView *glass) {
    /* 3.0.89: glass 允许为 nil —— 关掉"启用遮罩"时 MRU 不建自绘玻璃,
       但粒子/律动照样该工作(粒子现在挂在窗口层, 本来就不依赖玻璃)。 */
    if (!art) return;
    /* 只认小岛头像: 展开 66 / 展开页小头像 45x22 / 播放器 57 / 全屏都一律不接 */
    if (!diISMIsCompactArt(art)) return;
    if (gDIISMArt == art) { gDIISMGlass = glass; return; }
    gDIISMArtCand = art;
    gDIISMGlassCand = glass;
    BOOL curOK = (gDIISMArt != nil && gDIISMArt.window != nil && !gDIISMArt.hidden);
    if (!curOK) {
        gDIISMArt = art;
        gDIISMGlass = glass;
    }
}

// [Tweak.mm 行 25822-25836]
static void diISMRUTeardown(void) {
    diISMClearDots();
    gDIISMScaleNow = 1.0f;
    UIView *g = gDIISMGlass;
    if (g) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        g.layer.transform = CATransform3DIdentity;
        [CATransaction commit];
    }
    gDIISMArt = nil;
    gDIISMGlass = nil;
    gDIISMArtCand = nil;
    gDIISMGlassCand = nil;
}

// [Tweak.mm 行 25839-25858]
static void diISMRUPark(UIView *glass, BOOL keepDots) {
    if (!keepDots && (gDIISMDotCount > 0 || gDIISMHost)) diISMClearDots();
    UIView *g = glass ?: gDIISMGlass;
    if (g) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        g.layer.transform = CATransform3DIdentity;
        [CATransaction commit];
    }
    gDIISMScaleNow = 1.0f;
    gDIISMArt = nil;
    gDIISMGlass = nil;
    gDIISMArtCand = nil;
    gDIISMGlassCand = nil;
}

// [Tweak.mm 行 25860-25863]
static void diISMRUStop(void) {
    if (gDIISMRL) { [gDIISMRL invalidate]; gDIISMRL = nil; }
    diISMRUTeardown();
}

// [Tweak.mm 行 25865-25879]
static void diISMRUApply(UIView *artwork, UIView *glass) {
    if(!diIslandEffectsAvailable){
        if([artwork.layer animationForKey:@"di.isl.beat"]) [artwork.layer removeAnimationForKey:@"di.isl.beat"];
        if(gDIISMRL || gDIISMHost || gDIISMArt)diISMRUStop();
        return;
    }
    /* 3.0.88: 展开(66)/播放器(57)/全屏 —— 只要不是小岛头像就立刻收干净,
       绝不把上一步的缩放/粒子留在展开态上(493 明确说"我不需要展开")。
       3.0.91: 判据换成 diISMIsCompactArt —— 展开页那颗 45x22 的小头像也挡掉。 */
    if (!diISMIsCompactArt(artwork)) {
        if (artwork == gDIISMArt || glass == gDIISMGlass) diISMRUPark(glass, NO);
        return;
    }
    diISMRUBind(artwork, glass);
}

// [Tweak.mm 行 25881-25901]
static void diISMRUEnsure(void) {
    if(!diIslandEffectsAvailable){
        gDIISMOn=NO;gDIISMBeat=NO;gDIISMPart=NO;
        if(gDIISMRL || gDIISMHost || gDIISMArt)diISMRUStop();
        return;
    }
    BOOL has = diISMRULoadParams();
    BOOL need = has && gDIISMOn && (gDIISMBeat || gDIISMPart);
    gDIISMParamsAt = CFAbsoluteTimeGetCurrent();
    if (need && !gDIISMRL) {
        if (!gDIISMTicker) gDIISMTicker = [DIISMRUTicker new];
        gDIISMRL = [CADisplayLink displayLinkWithTarget:gDIISMTicker selector:@selector(onFrame:)];
        gDIISMRL.preferredFramesPerSecond = 60;
        [gDIISMRL addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        diMruFileLog([NSString stringWithFormat:@"岛特效引擎启动 (律动=%d 粒子=%d 幅度=%.2f 数量=%.0f)",
                      (int)gDIISMBeat, (int)gDIISMPart, gDIISMAmp, gDIISMDotN]);
    } else if (!need && gDIISMRL) {
        diMruFileLog(@"岛特效引擎停止");
        diISMRUStop();
    }
}

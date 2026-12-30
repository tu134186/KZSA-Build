// [Tweak.mm 行 43-43]
static NSString *const kMaterialDir = @"/var/mobile/灵动岛";

// [Tweak.mm 行 50-57]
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

// [Tweak.mm 行 77-77]
static BOOL gScreenOff328=NO; // independent display-power gate, no polling

// [Tweak.mm 行 78-78]
static BOOL gLocked = NO; // 锁屏状态: 锁屏期间所有岛视频/帧率动画全停(锁屏界面组件也是岛视图, 不停会一直亮屏)

// [Tweak.mm 行 224-234]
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

// [Tweak.mm 行 256-256]
static void diLogWrite(NSString *out);   /* 下面定义 */

// [Tweak.mm 行 261-261]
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

// [Tweak.mm 行 326-326]
static void DLog(NSString *fmt, ...) NS_FORMAT_FUNCTION(1,2);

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

// [Tweak.mm 行 340-340]
static void RLog(NSString *fmt, ...) NS_FORMAT_FUNCTION(1,2);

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

// [Tweak.mm 行 412-425]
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

// [Tweak.mm 行 431-435]
static NSInteger pInt(NSString *key, NSInteger def) {
    diPrefSyncOwn();
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
    return v ? [v integerValue] : def;
}

// [Tweak.mm 行 436-440]
static NSString *pString(NSString *key) {
    diPrefSyncOwn();
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
    return [v isKindOfClass:NSString.class] ? v : nil;
}

// [Tweak.mm 行 444-454]
static NSArray<NSString *> *materialList(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray<NSString *> *all = [fm contentsOfDirectoryAtPath:kMaterialDir error:NULL] ?: @[];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSString *n in all) {
        NSString *ext = n.pathExtension.lowercaseString;
        if ([ext isEqualToString:@"mp4"] || [ext isEqualToString:@"mov"] || [ext isEqualToString:@"m4v"])
            [out addObject:n];
    }
    return diSortedStrs(out);
}

// [Tweak.mm 行 456-460]
static double pDouble(NSString *key, double def) {
    diPrefSyncOwn();
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
    return v ? [v doubleValue] : def;
}

// [Tweak.mm 行 463-463]
static BOOL enabled, smallOn = YES, expandOn = YES, spectrumOn, materialOn = YES;

// [Tweak.mm 行 466-466]
static BOOL recOn;              /* 录屏素材开关(录屏时替换小岛背景) */

// [Tweak.mm 行 467-467]
static NSInteger recIdx;        /* 录屏素材序号 */

// [Tweak.mm 行 512-512]
static BOOL notifyColorOn, notifyBgOff;

// [Tweak.mm 行 551-551]
static BOOL diEnhBorderOn;

// [Tweak.mm 行 552-552]
static BOOL diEnhBorderFlowOn = YES;   /* 3.2.18: 边框流光开关(默认开) */

// [Tweak.mm 行 554-554]
static int diEnhBorderFlowStyle = 0;

// [Tweak.mm 行 555-555]
static BOOL diEnhShadowFlow = NO;      /* 3.2.20: 发光流光开关(复用边框渐变色) */

// [Tweak.mm 行 556-556]
static BOOL diEnhBorderGlobal = YES;   /* 3.2.24: 边框全局显示开关(关=仅播放歌曲时显示) */

// [Tweak.mm 行 557-557]
static double diEnhBorderW = 2.0;

// [Tweak.mm 行 558-558]
static UIColor *diEnhColorA, *diEnhColorB;

// [Tweak.mm 行 560-560]
static BOOL diEnhShadowOn = NO, diEnhShadowBreath = NO;

// [Tweak.mm 行 561-561]
static double diEnhShadowAngle = 90.0, diEnhShadowDist = 12.0, diEnhShadowPower = 70.0;

// [Tweak.mm 行 562-562]
static UIColor *diEnhShadowColor;

// [Tweak.mm 行 563-563]
static char kDIEnhLayerKey, kDIEnhGradLayerKey, kDIEnhBorderSigKey, kDIEnhShadowLayerKey, kDIEnhShadowSigKey;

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

// [Tweak.mm 行 587-596]
static NSArray<UIColor *> *diColorList(NSString *raw) {
    if (!raw.length) return nil;
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *part in [raw componentsSeparatedByString:@","]) {
        NSString *h = [part stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        UIColor *c = diColorFromHex(h);
        if (c) [out addObject:c];
    }
    return out.count ? out : nil;
}

// [Tweak.mm 行 673-679]
static NSString *diHexFromUIColor(UIColor *c) {
    if (!c) return @"----";
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![c getRed:&r green:&g blue:&b alpha:&a]) return @"----";
    return [NSString stringWithFormat:@"%02X%02X%02X",
            (int)lround(r * 255), (int)lround(g * 255), (int)lround(b * 255)];
}

// [Tweak.mm 行 691-691]
static NSInteger smallIdx, expandIdx;

// [Tweak.mm 行 797-802]
static NSArray<NSString *> *cachedMaterials(void) {
    static NSArray *l; static CFAbsoluteTime t;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (!l || now - t > 2.0) { l = materialList(); t = now; }
    return l;
}

// [Tweak.mm 行 805-820]
static NSArray<NSString *> *cachedRecMaterials(void) {
    static NSArray *l; static CFAbsoluteTime t;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (!l || now - t > 2.0) {
        NSArray *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:kMaterialDir error:NULL] ?: @[];
        NSMutableArray *out = [NSMutableArray array];
        for (NSString *f in files) {
            NSString *ext = f.pathExtension.lowercaseString;
            if ([ext isEqualToString:@"mp4"] || [ext isEqualToString:@"mov"] || [ext isEqualToString:@"m4v"])
                [out addObject:f];
        }
        out = [diSortedStrs(out) mutableCopy];
        l = out; t = now;
    }
    return l;
}

// [Tweak.mm 行 934-942]
static NSString *recVideoPath(void) {
    if (!recOn) return nil;
    NSArray<NSString *> *rlist = cachedRecMaterials();
    if (!rlist.count) return nil;
    NSInteger ridx = recIdx;
    if (ridx < 0) ridx = 0;
    if (ridx >= (NSInteger)rlist.count) ridx = rlist.count - 1;
    return [kMaterialDir stringByAppendingPathComponent:rlist[ridx]];
}

// [Tweak.mm 行 944-952]
static NSString *materialPathFor(BOOL expanded) {
    NSArray<NSString *> *list = cachedMaterials();
    if (!list.count) return nil;
    NSInteger idx = expanded ? expandIdx : smallIdx;
    if (expanded ? !expandOn : !smallOn) return nil; // 对应形态的开关关闭 → 不显示视频
    if (idx < 0) idx = 0;
    if (idx >= (NSInteger)list.count) idx = list.count - 1;
    return [kMaterialDir stringByAppendingPathComponent:list[idx]];
}

// [Tweak.mm 行 1657-1668]
static void setupAudioSession(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSError *err = nil;
        BOOL ok = [[AVAudioSession sharedInstance]
                   setCategory:AVAudioSessionCategoryAmbient
                   withOptions:AVAudioSessionCategoryOptionMixWithOthers
                         error:&err];
        DLog(@"音频会话(Ambient+混音, 仅设类别不激活): %@ %@",
             ok ? @"成功" : @"失败", err ? err.localizedDescription : @"");
    });
}

// [Tweak.mm 行 1671-1671]
static BOOL musicPlaying = NO;

// [Tweak.mm 行 1672-1672]
static BOOL mrQueryOK = NO;

// [Tweak.mm 行 1711-1711]
static char kHostIsNotif;      // 前向声明: 宿主是否判定为通知岛(NSNumber), 视频层逐帧复核用

// [Tweak.mm 行 1713-1713]
static char kCapIsNotif;       // 前向声明: 胶囊容器是否判定为通知岛(NSNumber)

// [Tweak.mm 行 3532-3532]
static char kDIMaskOrigAlphaKey;

// [Tweak.mm 行 3541-3546]
static NSHashTable *gDiOurHiddenLayers(void) {
    static NSHashTable *t;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}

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

// [Tweak.mm 行 3580-3620]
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

// [Tweak.mm 行 3627-3642]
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

// [Tweak.mm 行 6872-6872]
static void diForEachWindow(void (^blk)(UIWindow *w));

// [Tweak.mm 行 7521-7521]
static CGRect diEnhPresentationRect(CALayer *layer, CALayer *ancestor);

// [Tweak.mm 行 7681-7711]
static CGRect diEnhPresentationRect(CALayer *layer, CALayer *ancestor) {
    if (!layer || !ancestor) return CGRectZero;
    NSMutableArray<CALayer *> *chain = [NSMutableArray array];
    CALayer *l = layer;
    while (l && l != ancestor) { [chain addObject:l]; l = l.superlayer; }
    if (l != ancestor) return [layer convertRect:layer.bounds toLayer:ancestor];
    CALayer *p0 = layer.presentationLayer ?: layer;
    CGRect r = CGRectMake(0.0, 0.0, p0.bounds.size.width, p0.bounds.size.height);
    for (CALayer *L in chain) {
        CALayer *pl = L.presentationLayer ?: L;
        CGSize bs = pl.bounds.size;
        CGPoint ap = pl.anchorPoint;
        CGAffineTransform t = CATransform3DGetAffineTransform(pl.transform);
        CGPoint pts[4] = {
            CGPointMake(r.origin.x, r.origin.y),
            CGPointMake(CGRectGetMaxX(r), r.origin.y),
            CGPointMake(r.origin.x, CGRectGetMaxY(r)),
            CGPointMake(CGRectGetMaxX(r), r.origin.y + r.size.height)
        };
        CGFloat minx = CGFLOAT_MAX, miny = CGFLOAT_MAX, maxx = -CGFLOAT_MAX, maxy = -CGFLOAT_MAX;
        for (int i = 0; i < 4; i++) {
            CGPoint q = CGPointMake(pts[i].x - ap.x * bs.width, pts[i].y - ap.y * bs.height);
            q = CGPointApplyAffineTransform(q, t);
            q.x += pl.position.x; q.y += pl.position.y;
            if (q.x < minx) minx = q.x; if (q.x > maxx) maxx = q.x;
            if (q.y < miny) miny = q.y; if (q.y > maxy) maxy = q.y;
        }
        r = CGRectMake(minx, miny, maxx - minx, maxy - miny);
    }
    return r;
}

// [Tweak.mm 行 9730-9730]
static NSString *const kDIStarName = @"StarEmitter";

// [Tweak.mm 行 9731-9731]
static NSString *const kDIMeteorName = @"MeteorSky";

// [Tweak.mm 行 9736-9736]
static CFTimeInterval gDIStarPrefSyncTs = 0;

// [Tweak.mm 行 9737-9742]
static void diStarPrefSync(void) {
    CFTimeInterval now = CACurrentMediaTime();
    if (now - gDIStarPrefSyncTs < 0.5) return;
    gDIStarPrefSyncTs = now;
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
}

// [Tweak.mm 行 9743-9750]
static BOOL diStarOn(void) {
    diStarPrefSync();
    /* 3.2.7: 总开关关闭时星空一并禁用 */
    id m = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("enabled"), (__bridge CFStringRef)kDomain));
    if (!([m isKindOfClass:NSNumber.class] && [m boolValue])) return NO;
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("starBackgroundOn"), (__bridge CFStringRef)kDomain));
    return v ? [v boolValue] : NO;
}

// [Tweak.mm 行 9751-9773]
static NSInteger diStarStyle(void) {
    diStarPrefSync();
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("starBgStyle"), (__bridge CFStringRef)kDomain));
    id ver = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("starBgStyleV"), (__bridge CFStringRef)kDomain));
    NSInteger s = v ? [v integerValue] : 1;
    NSInteger mv = ver ? [ver integerValue] : 0;
    /* 3.1.82: 删掉月球(原4)/流星雨(原5)/樱花(原7), 只在第一次读到旧数据时迁移一次
       3.2.55: 删掉粒子款式 9~15(云霞渐变/青岚晨光/紫绯暮色/雨夜车窗/熔金星雨/暮色星环/流星雨),
       旧值落到 6(黑色星空); 款式上限收紧为 1~8。 */
    if (mv < 3) {
        if (mv < 2) {
            if (s == 6) s = 4;
            else if (s == 8) s = 5;
            else if (s == 4 || s == 5 || s == 7) s = 3;
        }
        if (s > 8) s = 6;
        if (s < 1) s = 1;
        CFPreferencesSetAppValue(CFSTR("starBgStyle"), (__bridge CFPropertyListRef)@(s), (__bridge CFStringRef)kDomain);
        CFPreferencesSetAppValue(CFSTR("starBgStyleV"), (__bridge CFPropertyListRef)@3, (__bridge CFStringRef)kDomain);
        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    }
    return (s >= 1 && s <= 8) ? s : 1;
}

// [Tweak.mm 行 9784-9811]
static BOOL diStarIsQingfengView(UIView *v) {
    if (!v) return NO;
    /* (1) 真实混淆类名(3 个类都是清风岛的, 命一即可) —— 主识别, 开销最小 */
    static Class clsStar = Nil, clsA = Nil, clsB = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        clsStar = objc_getClass("dtjenlDTwtNOsWCf");
        clsA    = objc_getClass("bobVTrWQCdWCwtwg");
        clsB    = objc_getClass("uowqCetEPicDKBsh");
    });
    if ((clsStar && [v isKindOfClass:clsStar]) ||
        (clsA && [v isKindOfClass:clsA]) ||
        (clsB && [v isKindOfClass:clsB])) return YES;
    /* (2) 名字兜底匹配混淆串前缀(廉价) */
    NSString *cn = NSStringFromClass([v class]);
    if ([cn rangeOfString:@"dtjenl"].location != NSNotFound ||
        [cn rangeOfString:@"bobVTr"].location != NSNotFound ||
        [cn rangeOfString:@"uowqCe"].location != NSNotFound) return YES;
    /* (3) 结构兜底: 仅对挂在灵动岛容器子树(含 emitter 的 view)做, 避免全局误伤。
       单个 view 上 >=3 个 CAEmitterLayer 是清风岛 star/snow/emitter 三层特征。 */
    int emitters = 0;
    for (CALayer *sl in v.layer.sublayers) {
        if ([sl isKindOfClass:[CAEmitterLayer class]]) emitters++;
        if (emitters >= 3) break;
    }
    if (emitters >= 3) return YES;
    return NO;
}

// [Tweak.mm 行 9814-9821]
static void diStarQuenchEmitters(CALayer *layer) {
    for (CALayer *sl in layer.sublayers) {
        if ([sl isKindOfClass:[CAEmitterLayer class]]) {
            ((CAEmitterLayer *)sl).emitterCells = nil;
        }
        diStarQuenchEmitters(sl);
    }
}

// [Tweak.mm 行 9823-9823]
static int gDIStarQFGHits = 0;  // 3.1.76 诊断: 本轮识别到的清风岛星空 view 数

// [Tweak.mm 行 9824-9838]
static void diStarQingfengWalk(UIView *root, BOOL show, int depth) {
    if (!root || depth > 22) return;
    if (diStarIsQingfengView(root)) {
        gDIStarQFGHits++;
        if (show) {
            if (root.alpha < 0.5) root.alpha = 1.0;
            if (root.hidden) root.hidden = NO;
        } else {
            if (root.alpha > 0.01) root.alpha = 0.0;
            if (!root.hidden) root.hidden = YES;
            diStarQuenchEmitters(root.layer);  // 熄灭粒子, 双保险
        }
    }
    for (UIView *sub in root.subviews) diStarQingfengWalk(sub, show, depth + 1);
}

// [Tweak.mm 行 9840-9840]
static CGRect diZGDrawRect(UIView *host);   /* 3.1.85 前向声明: 款式2 也要用同一套可见区 */

// [Tweak.mm 行 9843-9849]
static void diStarEmitterRemoveFrom(CALayer *host) {
    for (CALayer *sl in [host.sublayers copy]) {
        if ([[sl name] isEqualToString:kDIStarName]) {
            [sl removeFromSuperlayer];
        }
    }
}

// [Tweak.mm 行 9851-9856]
static void diStarEmitterPurgeLayer(CALayer *layer) {
    for (CALayer *sl in [layer.sublayers copy]) {
        if ([[sl name] isEqualToString:kDIStarName]) [sl removeFromSuperlayer];
        else diStarEmitterPurgeLayer(sl);
    }
}

// [Tweak.mm 行 9857-9859]
static void diStarEmitterPurgeAll(void) {
    diForEachWindow(^(UIWindow *w){ diStarEmitterPurgeLayer(w.layer); });
}

// [Tweak.mm 行 9865-9935]
static void diStarEmitterBuild(UIView *host) {
    CALayer *hl = host.layer;
    CGRect b = diZGDrawRect(host);                 /* 可见胶囊区: 小岛=host, 展开=居中 371x160 */
    if (b.size.height < 45.0 || b.size.width < 60.0) { diStarEmitterRemoveFrom(hl); return; }
    CAEmitterLayer *layer = nil;
    for (CALayer *sl in hl.sublayers) {
        if ([[sl name] isEqualToString:kDIStarName]) { layer = (CAEmitterLayer *)sl; break; }
    }
    if (!layer) {
        /* 4x4 白色圆点 CGImage(原包 UIGraphicsBeginImageContextWithOptions + CGContextFillEllipseInRect) */
        CGImageRef dot = NULL;
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(4, 4), NO, 0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        if (ctx) {
            [[UIColor whiteColor] setFill];
            CGContextFillEllipseInRect(ctx, CGRectMake(0, 0, 4, 4));
            UIImage *dotImg = UIGraphicsGetImageFromCurrentImageContext();
            dot = dotImg.CGImage;
        }
        UIGraphicsEndImageContext();
        if (!dot) return;

        /* 5 色(原包颜色常量): 白 / (0.8,0.9,1) / (1,0.95,0.8) / (0.9,0.9,1) / (0.85,0.95,0.9) */
        NSArray *colors = @[
            [UIColor colorWithRed:1.00 green:1.00 blue:1.00 alpha:1.0],
            [UIColor colorWithRed:0.80 green:0.90 blue:1.00 alpha:1.0],
            [UIColor colorWithRed:1.00 green:0.95 blue:0.80 alpha:1.0],
            [UIColor colorWithRed:0.90 green:0.90 blue:1.00 alpha:1.0],
            [UIColor colorWithRed:0.85 green:0.95 blue:0.90 alpha:1.0]
        ];
        NSMutableArray *cells = [NSMutableArray arrayWithCapacity:5];
        for (UIColor *col in colors) {
            CAEmitterCell *cell = [CAEmitterCell emitterCell];
            cell.contents = (__bridge id)dot;
            cell.birthRate = 10.0;
            cell.lifetime = 10.0;
            cell.velocity  = 0.0;
            cell.scale = 0.1;
            cell.scaleRange = 0.01;
            cell.alphaSpeed = arc4random_uniform(2) ? 0.2 : -0.2;  // 原包: 随机 ±0.2
            cell.alphaRange = 0.4;
            cell.color = col.CGColor;
            cell.emissionRange = 6.283185307179586;  // 2π 全向
            [cells addObject:cell];
        }
        layer = [CAEmitterLayer layer];
        layer.name = kDIStarName;
        layer.emitterShape = @"rectangle";   // = kCAEmitterLayerRectangle
        layer.emitterMode = @"surface";      // = kCAEmitterLayerSurface
        layer.renderMode = @"oldestFirst";   // = kCAEmitterLayerOldestFirst
        layer.emitterCells = cells;
        layer.masksToBounds = YES;
        [hl insertSublayer:layer atIndex:0];  // 原包插到最底, 不挡岛内容
        RLog(@"[星空385] 款式2 新建 画布=%.0f,%.0f %.0fx%.0f host=%.0fx%.0f",
             b.origin.x, b.origin.y, b.size.width, b.size.height, hl.bounds.size.width, hl.bounds.size.height);
    }
    /* 几何随岛走: 展开/收起/中间态都同步, 只改 frame 与发射区, 不重建 cell(粒子继续流动) */
    BOOL need = fabs(layer.bounds.size.width  - b.size.width)  > 0.5 ||
                fabs(layer.bounds.size.height - b.size.height) > 0.5 ||
                fabs(layer.position.x - (b.origin.x + b.size.width  * 0.5)) > 0.5 ||
                fabs(layer.position.y - (b.origin.y + b.size.height * 0.5)) > 0.5;
    if (need) {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        layer.bounds = CGRectMake(0, 0, MAX(1.0, b.size.width), MAX(1.0, b.size.height));
        layer.position = CGPointMake(b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
        layer.cornerRadius = MIN(b.size.height * 0.5, 44.0);
        layer.emitterPosition = CGPointMake(b.size.width * 0.5, b.size.height * 0.5);
        layer.emitterSize = CGSizeMake(MAX(1.0, b.size.width), MAX(1.0, b.size.height));
        [CATransaction commit];
    }
}

// [Tweak.mm 行 9943-9946]
static BOOL diIsZGLayer(CALayer *l) {
    NSString *nm = l.name;
    return nm && [nm hasPrefix:kDIMeteorName];
}

// [Tweak.mm 行 9947-9949]
static void diMeteorRemoveFrom(CALayer *host) {
    for (CALayer *sl in [host.sublayers copy]) if (diIsZGLayer(sl)) [sl removeFromSuperlayer];
}

// [Tweak.mm 行 9950-9955]
static void diMeteorPurgeLayer(CALayer *layer) {
    for (CALayer *sl in [layer.sublayers copy]) {
        if (diIsZGLayer(sl)) [sl removeFromSuperlayer];
        else diMeteorPurgeLayer(sl);
    }
}

// [Tweak.mm 行 9956-9958]
static void diMeteorPurgeAll(void) {
    diForEachWindow(^(UIWindow *w){ diMeteorPurgeLayer(w.layer); });
}

// [Tweak.mm 行 9961-9975]
static CGImageRef diZGShapeDot(void) {
    static CGImageRef img = NULL; if (img) return img;
    CGFloat S = 12;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(S,S), NO, 0);
    CGContextRef c = UIGraphicsGetCurrentContext();
    if (c) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGFloat comps[] = {1,1,1,1, 1,1,1,0}; CGFloat locs[] = {0,1};
        CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 2);
        CGContextDrawRadialGradient(c, g, CGPointMake(S/2,S/2), 0, CGPointMake(S/2,S/2), S/2, 0);
        CGGradientRelease(g); CGColorSpaceRelease(cs);
        img = CGImageRetain(UIGraphicsGetImageFromCurrentImageContext().CGImage);
    }
    UIGraphicsEndImageContext(); return img;
}

// [Tweak.mm 行 9977-9994]
static CGImageRef diZGShapeStar(void) {
    static CGImageRef img = NULL; if (img) return img;
    CGFloat S = 24;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(S,S), NO, 0);
    CGContextRef c = UIGraphicsGetCurrentContext();
    if (c) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGFloat comps[] = {1,1,1,1, 1,1,1,0}; CGFloat locs[] = {0,1};
        CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 2);
        CGContextDrawRadialGradient(c, g, CGPointMake(S/2,S/2), 0, CGPointMake(S/2,S/2), S*0.34, 0);
        CGGradientRelease(g); CGColorSpaceRelease(cs);
        CGContextSetFillColorWithColor(c, [UIColor colorWithWhite:1 alpha:0.92].CGColor);
        CGContextFillRect(c, CGRectMake(S/2-0.7, 1, 1.4, S-2));
        CGContextFillRect(c, CGRectMake(1, S/2-0.7, S-2, 1.4));
        img = CGImageRetain(UIGraphicsGetImageFromCurrentImageContext().CGImage);
    }
    UIGraphicsEndImageContext(); return img;
}

// [Tweak.mm 行 9996-10011]
static CGImageRef diZGShapeMeteor(void) {
    static CGImageRef img = NULL; if (img) return img;
    CGFloat W = 64, H = 6;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(W,H), NO, 0);
    CGContextRef c = UIGraphicsGetCurrentContext();
    if (c) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGFloat comps[] = {1,1,1,0, 1,1,1,0.12, 1,1,1,0.85, 1,1,1,1};
        CGFloat locs[] = {0, 0.42, 0.86, 1};
        CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 4);
        CGContextDrawLinearGradient(c, g, CGPointMake(0,H/2), CGPointMake(W,H/2), 0);
        CGGradientRelease(g); CGColorSpaceRelease(cs);
        img = CGImageRetain(UIGraphicsGetImageFromCurrentImageContext().CGImage);
    }
    UIGraphicsEndImageContext(); return img;
}

// [Tweak.mm 行 10013-10028]
static CGImageRef diZGShapePetal(void) {
    static CGImageRef img = NULL; if (img) return img;
    CGFloat W = 16, H = 20;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(W,H), NO, 0);
    CGContextRef c = UIGraphicsGetCurrentContext();
    if (c) {
        CGContextSetFillColorWithColor(c, [UIColor whiteColor].CGColor);
        UIBezierPath *p = [UIBezierPath bezierPath];
        [p moveToPoint:CGPointMake(W/2, 0)];
        [p addCurveToPoint:CGPointMake(W/2, H) controlPoint1:CGPointMake(W, H*0.28) controlPoint2:CGPointMake(W, H*0.92)];
        [p addCurveToPoint:CGPointMake(W/2, 0) controlPoint1:CGPointMake(0, H*0.92) controlPoint2:CGPointMake(0, H*0.28)];
        [p fill];
        img = CGImageRetain(UIGraphicsGetImageFromCurrentImageContext().CGImage);
    }
    UIGraphicsEndImageContext(); return img;
}

// [Tweak.mm 行 10031-10041]
typedef struct {
    int   shape;                 // 0 dot 1 star 2 meteor 3 petal
    float r, g, b;               // 颜色
    float birth, life, lifeR;    // 产生率/寿命/寿命浮动
    float vel, velR;             // 速度/速度浮动
    float scale, scaleR, scaleS; // 缩放/浮动/缩放速度
    float alphaS, alphaR;        // 透明度变化速度/初始浮动
    float lon, lonR;             // 发射角/角度浮动
    float xAcc, yAcc;            // x/y 加速度(重力/漂移)
    float spin, spinR;           // 自转/自转浮动
} DIZGCellCfg;

// [Tweak.mm 行 10043-10060]
static CAEmitterCell *diZGCell(DIZGCellCfg q) {
    CAEmitterCell *c = [CAEmitterCell emitterCell];
    switch (q.shape) {
        case 1: c.contents = (__bridge id)diZGShapeStar();   break;
        case 2: c.contents = (__bridge id)diZGShapeMeteor(); break;
        case 3: c.contents = (__bridge id)diZGShapePetal();  break;
        default:c.contents = (__bridge id)diZGShapeDot();    break;
    }
    c.color = [UIColor colorWithRed:q.r green:q.g blue:q.b alpha:1].CGColor;
    c.birthRate = q.birth; c.lifetime = q.life; c.lifetimeRange = q.lifeR;
    c.velocity = q.vel; c.velocityRange = q.velR;
    c.scale = q.scale; c.scaleRange = q.scaleR; c.scaleSpeed = q.scaleS;
    c.alphaSpeed = q.alphaS; c.alphaRange = q.alphaR;
    c.emissionLongitude = q.lon; c.emissionRange = q.lonR;
    c.xAcceleration = q.xAcc; c.yAcceleration = q.yAcc;
    c.spin = q.spin; c.spinRange = q.spinR;
    return c;
}

// [Tweak.mm 行 10064-10067]
@interface DIZGGeoLayer : CAEmitterLayer
@property (nonatomic, assign) float gpx, gpy, gpyOff, gsw, gsh;  // 比例 + y 方向像素偏移
@property (nonatomic, assign) int   geshape, gmode;              // 0/1/2 ; 0=volume 1=surface
@end

// [Tweak.mm 行 10068-10069]
@implementation DIZGGeoLayer
@end

// [Tweak.mm 行 10072-10079]
static void diZGApplyGeo(DIZGGeoLayer *L, CGRect b) {
    CGFloat W = MAX(1.0, b.size.width), H = MAX(1.0, b.size.height);
    L.bounds = CGRectMake(0, 0, W, H);
    L.anchorPoint = CGPointMake(0.5, 0.5);
    L.position = CGPointMake(b.origin.x + W * 0.5, b.origin.y + H * 0.5);
    L.emitterPosition = CGPointMake(W * L.gpx, H * L.gpy + L.gpyOff);
    L.emitterSize = CGSizeMake(MAX(0.5, W * L.gsw), MAX(0.5, H * L.gsh));
}

// [Tweak.mm 行 10082-10091]
static CAEmitterLayer *diZGLayer(CGRect b, int shape, float px, float py, float pyOff,
                                 float sw, float sh, NSString *mode) {
    DIZGGeoLayer *L = [DIZGGeoLayer layer];
    L.gpx = px; L.gpy = py; L.gpyOff = pyOff; L.gsw = sw; L.gsh = sh;
    L.geshape = shape; L.gmode = [mode isEqualToString:@"surface"] ? 1 : 0;
    L.emitterShape = shape == 0 ? @"point" : (shape == 1 ? @"line" : @"rectangle");
    L.emitterMode = mode; L.renderMode = @"oldestFirst";
    diZGApplyGeo(L, b);
    return L;
}

// [Tweak.mm 行 10098-10113]
static CGRect diZGDrawRect(UIView *host) {
    CGRect b = host.bounds;
    if (b.size.width < 20 || b.size.height < 12) return b;
    /* 3.2.55: 不再扣底部 20pt —— 实测展开态 host.bounds 就是可见胶囊范围,
       扣掉后粒子/背景只铺到上方, 底部会露出一截黑色(用户反馈"没显示完全")。
       现在直接铺满 host.bounds, 仍由 root 自身 masksToBounds + 圆角收边。 */
    CGFloat h = b.size.height;
    static CFTimeInterval lastF = 0;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - lastF > 2.0) {
        lastF = now;
        RLog(@"[星空385] 画布 host=%.0fx%.0f -> %.0fx%.0f (sub=%lu)",
             b.size.width, b.size.height, b.size.width, h, (unsigned long)host.subviews.count);
    }
    return CGRectMake(0, 0, b.size.width, h);
}

// [Tweak.mm 行 10116-10125]
static CALayer *diZGRootMake(NSString *nm, CGRect b) {
    CALayer *root = [CALayer layer];
    root.name = nm;
    root.bounds = CGRectMake(0, 0, MAX(1.0, b.size.width), MAX(1.0, b.size.height));
    root.position = CGPointMake(b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
    root.masksToBounds = YES;
    /* 3.1.84: 展开岛圆角约 44, 老版固定 30 会让星空四角"方"出去; 小岛仍是胶囊(h/2) */
    root.cornerRadius = MIN(b.size.height * 0.5, 44.0);
    return root;
}

// [Tweak.mm 行 10128-10193]
static void diMeteorBuild(UIView *host, NSInteger style) {
    CALayer *hl = host.layer;
    CGRect b = diZGDrawRect(host);
    if (b.size.width < 20 || b.size.height < 12) return;
    NSString *nm = [NSString stringWithFormat:@"%@382_%ld", kDIMeteorName, (long)style];
    CALayer *root = nil;
    for (CALayer *sl in [hl.sublayers copy]) if ([sl.name isEqualToString:nm]) { root = sl; break; }

    if (root) {
        /* 已有: 绘制区域变了就原地重排(展开/收起/通知弹开都会走到这里) */
        BOOL need = fabs(root.bounds.size.width - b.size.width) > 0.5 ||
                    fabs(root.bounds.size.height - b.size.height) > 0.5 ||
                    fabs(root.position.x - (b.origin.x + b.size.width * 0.5)) > 0.5 ||
                    fabs(root.position.y - (b.origin.y + b.size.height * 0.5)) > 0.5;
        if (need) {
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            root.bounds = CGRectMake(0, 0, MAX(1.0, b.size.width), MAX(1.0, b.size.height));
            root.position = CGPointMake(b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
            root.cornerRadius = MIN(b.size.height * 0.5, 44.0);
            for (CALayer *sl in root.sublayers)
                if ([sl isKindOfClass:[DIZGGeoLayer class]]) diZGApplyGeo((DIZGGeoLayer *)sl, root.bounds);
            [CATransaction commit];
            RLog(@"[星空385] 几何刷新 style=%ld 画布=%.1f,%.1f %.1fx%.1f host=%.1fx%.1f",
                 (long)style, b.origin.x, b.origin.y, b.size.width, b.size.height, hl.bounds.size.width, hl.bounds.size.height);
        }
        return;
    }

    /* 清其它款 + 清旧版残留 */
    for (CALayer *sl in [hl.sublayers copy]) if (diIsZGLayer(sl)) [sl removeFromSuperlayer];
    CALayer *rt = diZGRootMake(nm, b);
    CGRect rb = rt.bounds;

    if (style == 3) {
        /* 星空闪烁: 柔光点铺满, 只做明暗闪烁(不缩), 闪完重生 */
        CAEmitterLayer *L = diZGLayer(rb, 2, 0.5f, 0.5f, 0, 1, 1, @"surface");
        NSMutableArray *cs = [NSMutableArray array];
        DIZGCellCfg q = {0,1,1,1,  16,3.5,1.5,  0,0,  0.16,0.10,0,  -0.55,1.0,  0,6.2832,  0,0,  0,0};
        [cs addObject:diZGCell(q)];
        q.r=0.75;q.g=0.85;q.b=1;   [cs addObject:diZGCell(q)];
        q.r=1;q.g=0.92;q.b=0.75;    [cs addObject:diZGCell(q)];
        q.r=0.85;q.g=1;q.b=0.95;    [cs addObject:diZGCell(q)];
        L.emitterCells = cs; [rt addSublayer:L];
    } else if (style == 4) {
        /* 萤火微光: 黄绿小光点, 四处飘忽, 明灭 */
        CAEmitterLayer *L = diZGLayer(rb, 2, 0.5f, 0.5f, 0, 1, 1, @"surface");
        NSMutableArray *cs = [NSMutableArray array];
        DIZGCellCfg q = {0,1,1,0.5,  16,4.5,2,  10,10,  0.18,0.10,0,  -0.45,1.0,  0,6.2832,  3,-2,  0,0};
        [cs addObject:diZGCell(q)];
        q.r=0.5;q.g=1;q.b=0.6; [cs addObject:diZGCell(q)];
        L.emitterCells = cs; [rt addSublayer:L];
    } else if (style == 5) {
        /* 光尘流动: 细小光粒左右两股横向流动, 低透明度 */
        CAEmitterLayer *L = diZGLayer(rb, 2, 0.5f, 0.5f, 0, 1, 1, @"surface");
        NSMutableArray *cs = [NSMutableArray array];
        DIZGCellCfg q = {0,1,0.95,0.85,  20,6,2,  30,12,  0.09,0.05,0,  -0.22,0.5,  0,0.35,  0,0,  0,0};
        [cs addObject:diZGCell(q)];
        q.r=0.8;q.g=0.9;q.b=1; q.lon=3.14159f; [cs addObject:diZGCell(q)];
        L.emitterCells = cs; [rt addSublayer:L];
    }

    [hl insertSublayer:rt atIndex:0];
    RLog(@"[星空385] 新建 style=%ld 画布=%.1f,%.1f %.1fx%.1f host=%.1fx%.1f sub=%lu",
         (long)style, b.origin.x, b.origin.y, b.size.width, b.size.height,
         hl.bounds.size.width, hl.bounds.size.height, (unsigned long)host.subviews.count);
}

// [Tweak.mm 行 10200-10200]
static NSString *const kDIParticleRootPrefix = @"DIParticleBg";

// [Tweak.mm 行 10201-10201]
static char kDIParticleFxKey;

// [Tweak.mm 行 10202-10202]
static char kDIParticleBuiltSizeKey;

// [Tweak.mm 行 10203-10203]
static char kDIParticleGenKey;

// [Tweak.mm 行 10205-10213]
static NSString *diParticleStyleName(NSInteger style) {
    /* 3.2.55: 只保留 黑色星空/星云漫游/旋涡星系 三款(其余七款素材已删除) */
    switch (style) {
        case 6:  return @"stars";
        case 7:  return @"nebula";
        case 8:  return @"galaxy";
    }
    return nil;
}

// [Tweak.mm 行 10214-10217]
static BOOL diParticleIsRoot(CALayer *l) {
    NSString *nm = l.name;
    return nm && [nm hasPrefix:kDIParticleRootPrefix];
}

// [Tweak.mm 行 10218-10220]
static void diParticleRemoveFrom(CALayer *host) {
    for (CALayer *sl in [host.sublayers copy]) if (diParticleIsRoot(sl)) [sl removeFromSuperlayer];
}

// [Tweak.mm 行 10221-10226]
static void diParticlePurgeLayer(CALayer *layer) {
    for (CALayer *sl in [layer.sublayers copy]) {
        if (diParticleIsRoot(sl)) [sl removeFromSuperlayer];
        else diParticlePurgeLayer(sl);
    }
}

// [Tweak.mm 行 10227-10229]
static void diParticlePurgeAll(void) {
    diForEachWindow(^(UIWindow *w){ diParticlePurgeLayer(w.layer); });
}

// [Tweak.mm 行 10230-10234]
static void diParticleApplyGeo(CALayer *root, CGRect b) {
    root.bounds = CGRectMake(0, 0, MAX(1.0, b.size.width), MAX(1.0, b.size.height));
    root.position = CGPointMake(b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
    root.cornerRadius = MIN(b.size.height * 0.5, 44.0);
}

// [Tweak.mm 行 10235-10250]
static void diParticleCreate(UIView *host, NSInteger style, CGRect b) {
    NSString *styleName = diParticleStyleName(style);
    if (!styleName) return;
    NSString *nm = [NSString stringWithFormat:@"%@_%ld", kDIParticleRootPrefix, (long)style];
    CALayer *root = diZGRootMake(nm, b);
    ParticleEffect *fx = [[ParticleEffect alloc] initWithStyle:styleName size:b.size];
    if (!fx) return;
    fx.canvas.frame = root.bounds;
    [root addSublayer:fx.canvas];
    /* root 被移除时关联对象一起释放 -> ParticleEffect dealloc 自动 stop 停掉全部动画 */
    objc_setAssociatedObject(root, &kDIParticleFxKey, fx, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(root, &kDIParticleBuiltSizeKey, [NSValue valueWithCGSize:b.size], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [host.layer insertSublayer:root atIndex:0];
    RLog(@"[粒子背景354] 新建 style=%ld(%@) 画布=%.0fx%.0f host=%.0fx%.0f",
         (long)style, styleName, b.size.width, b.size.height, host.bounds.size.width, host.bounds.size.height);
}

// [Tweak.mm 行 10251-10289]
static void diParticleBuild(UIView *host, NSInteger style) {
    CALayer *hl = host.layer;
    CGRect b = diZGDrawRect(host);
    if (b.size.width < 20 || b.size.height < 12) { diParticleRemoveFrom(hl); return; }
    NSString *nm = [NSString stringWithFormat:@"%@_%ld", kDIParticleRootPrefix, (long)style];
    CALayer *root = nil;
    for (CALayer *sl in [hl.sublayers copy]) {
        if ([sl.name isEqualToString:nm]) root = sl;
        else if (diParticleIsRoot(sl)) [sl removeFromSuperlayer];
    }
    if (root) {
        NSValue *built = objc_getAssociatedObject(root, &kDIParticleBuiltSizeKey);
        CGSize bs = built ? built.CGSizeValue : CGSizeZero;
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        diParticleApplyGeo(root, b);
        [CATransaction commit];
        if (fabs(bs.width - b.size.width) > 2.0 || fabs(bs.height - b.size.height) > 2.0) {
            NSNumber *gen = @(arc4random());
            objc_setAssociatedObject(root, &kDIParticleGenKey, gen, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            __weak CALayer *wr = root;
            __weak UIView *wh = host;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.22 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                CALayer *r = wr; UIView *h = wh;
                if (!r || !h || r.superlayer != h.layer) return;
                if (![objc_getAssociatedObject(r, &kDIParticleGenKey) isEqual:gen]) return;
                NSValue *cb = objc_getAssociatedObject(r, &kDIParticleBuiltSizeKey);
                CGSize cs = cb ? cb.CGSizeValue : CGSizeZero;
                CGRect nb = diZGDrawRect(h);
                if (fabs(cs.width - nb.size.width) > 2.0 || fabs(cs.height - nb.size.height) > 2.0) {
                    [r removeFromSuperlayer];
                    diParticleCreate(h, style, nb);
                }
            });
        }
        return;
    }
    diParticleRemoveFrom(hl);
    diParticleCreate(host, style, b);
}

// [Tweak.mm 行 10299-10299]
static NSString *const kDIColorIslandName = @"DIColorIslandBg";

// [Tweak.mm 行 10300-10300]
static char kDIColorIslandSigKey;

// [Tweak.mm 行 10301-10301]
static void diStarContentViewsLayout(void);  /* 前向声明: refresh 里要触发一次 layout */

// [Tweak.mm 行 10309-10309]
static NSHashTable *gCIIslandLayers = nil;   // weak: 所有彩色岛渐变 layer

// [Tweak.mm 行 10310-10310]
static NSInteger gCITickIdle = 0;

// [Tweak.mm 行 10311-10311]
static CADisplayLink *gCILink = nil;

// [Tweak.mm 行 10313-10317]
static CGRect diCIBounds(UIView *host) {
    CALayer *pl = host.layer.presentationLayer;   // 动画中读实时插值, 避免跳到目标尺寸
    if (pl && pl.bounds.size.width >= 20 && pl.bounds.size.height >= 12) return pl.bounds;
    return diZGDrawRect(host);
}

// [Tweak.mm 行 10319-10322]
static NSString *diCIPrefStr(CFStringRef key, NSString *def) {
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(key, (__bridge CFStringRef)kDomain));
    return [v isKindOfClass:NSString.class] ? v : def;
}

// [Tweak.mm 行 10323-10326]
static BOOL diCIPrefBool(CFStringRef key, BOOL def) {
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(key, (__bridge CFStringRef)kDomain));
    return [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : def;
}

// [Tweak.mm 行 10328-10334]
static NSString *diColorIslandSig(void) {
    diStarPrefSync();
    return [NSString stringWithFormat:@"%d|%d|%@",
            diCIPrefBool(CFSTR("colorIslandOn"), YES),
            diCIPrefBool(CFSTR("colorIslandFlow"), YES),
            diCIPrefStr(CFSTR("colorIslandColors"), @"B5CCFF,C6A8FF,FFC6DE")];
}

// [Tweak.mm 行 10336-10360]
static void diCITickAll(CADisplayLink *link) {
    if (!gCIIslandLayers || gCIIslandLayers.count == 0) return;
    BOOL changed = NO;
    for (CAGradientLayer *g in [gCIIslandLayers allObjects]) {
        CALayer *sl = g.superlayer;
        if (!sl) continue;
        CALayer *pl = sl.presentationLayer;
        CGRect b = (pl && pl.bounds.size.width >= 20 && pl.bounds.size.height >= 12) ? pl.bounds : sl.bounds;
        CGRect f = g.frame;
        if (fabs(f.origin.x-b.origin.x)>0.3 || fabs(f.origin.y-b.origin.y)>0.3 ||
            fabs(f.size.width-b.size.width)>0.3 || fabs(f.size.height-b.size.height)>0.3) {
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            g.frame = b;
            g.cornerRadius = MIN(b.size.height * 0.5, 44.0);
            [CATransaction commit];
            changed = YES;
        }
    }
    if (changed) {
        gCITickIdle = 0;
        if (link.preferredFramesPerSecond != 60) link.preferredFramesPerSecond = 60;
    } else if (++gCITickIdle > 45 && link.preferredFramesPerSecond != 30) {
        link.preferredFramesPerSecond = 30;   /* 静止降频省电 */
    }
}

// [Tweak.mm 行 10361-10363]
@interface DIColorIslandTicker : NSObject
- (void)onTick:(CADisplayLink *)l;
@end

// [Tweak.mm 行 10364-10366]
@implementation DIColorIslandTicker
- (void)onTick:(CADisplayLink *)l { diCITickAll(l); }
@end

// [Tweak.mm 行 10367-10379]
static void diCIEnsureLink(void) {
    BOOL on = diCIPrefBool(CFSTR("colorIslandOn"), YES);
    BOOL has = gCIIslandLayers && gCIIslandLayers.count > 0;
    if (!on || !has) {
        if (gCILink) { [gCILink invalidate]; gCILink = nil; gCITickIdle = 0; }
        return;
    }
    if (gCILink) return;
    static DIColorIslandTicker *t; if (!t) t = [DIColorIslandTicker new];
    gCILink = [CADisplayLink displayLinkWithTarget:t selector:@selector(onTick:)];
    gCILink.preferredFramesPerSecond = 60;
    [gCILink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

// [Tweak.mm 行 10380-10389]
static void diColorIslandRemoveFrom(CALayer *host) {
    if (!host) return;
    for (CALayer *sl in [host.sublayers copy]) {
        if ([[sl name] isEqualToString:kDIColorIslandName]) {
            if (gCIIslandLayers) [gCIIslandLayers removeObject:sl];
            [sl removeFromSuperlayer];
        }
    }
    diCIEnsureLink();
}

// [Tweak.mm 行 10390-10392]
static void diColorIslandPurgeAll(void) {
    diForEachWindow(^(UIWindow *w){ diColorIslandRemoveFrom(w.layer); });
}

// [Tweak.mm 行 10393-10465]
static void diColorIslandApply(UIView *host) {
    if (!host) return;
    CALayer *hl = host.layer;
    BOOL on = diCIPrefBool(CFSTR("colorIslandOn"), YES);
    if (!on) { diColorIslandRemoveFrom(hl); return; }
    CGRect b = diCIBounds(host);
    if (b.size.width < 20 || b.size.height < 12) return;
    BOOL flow = diCIPrefBool(CFSTR("colorIslandFlow"), YES);
    NSString *raw = diCIPrefStr(CFSTR("colorIslandColors"), @"B5CCFF,C6A8FF,FFC6DE");
    NSString *sig = [NSString stringWithFormat:@"%d|%@", flow, raw];

    CAGradientLayer *g = nil;
    for (CALayer *sl in hl.sublayers)
        if ([[sl name] isEqualToString:kDIColorIslandName] &&
            [sl isKindOfClass:[CAGradientLayer class]]) { g = (CAGradientLayer *)sl; break; }
    if (!g) {
        g = [CAGradientLayer layer];
        g.name = kDIColorIslandName;
        g.masksToBounds = YES;
    }
    if (!gCIIslandLayers) gCIIslandLayers = [NSHashTable weakObjectsHashTable];
    if (![gCIIslandLayers containsObject:g]) [gCIIslandLayers addObject:g];
    diCIEnsureLink();
    /* 几何跟随岛(收起胶囊/展开圆角), 禁止隐式动画避免展开时闪 */
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    g.frame = b;
    g.cornerRadius = MIN(b.size.height * 0.5, 44.0);
    [CATransaction commit];

    /* 颜色与流光只在签名变化时重建(否则每次 layout 都会重置动画) */
    NSString *last = objc_getAssociatedObject(g, &kDIColorIslandSigKey);
    if (!last || ![last isEqualToString:sig]) {
        /* 解析自定义三色; 不足三色用默认柔和色补齐, 超过三色取前三 */
        NSArray<UIColor *> *pal = diColorList(raw);
        UIColor *defA = [UIColor colorWithRed:0.71 green:0.80 blue:1.00 alpha:1.0];
        UIColor *defB = [UIColor colorWithRed:0.78 green:0.66 blue:1.00 alpha:1.0];
        UIColor *defC = [UIColor colorWithRed:1.00 green:0.78 blue:0.87 alpha:1.0];
        UIColor *ca = pal.count > 0 ? pal[0] : defA;
        UIColor *cb = pal.count > 1 ? pal[1] : defB;
        UIColor *cc = pal.count > 2 ? pal[2] : defC;
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        g.colors = @[(id)ca.CGColor, (id)cb.CGColor, (id)cc.CGColor];
        g.locations = @[@0.0, @0.5, @1.0];
        g.startPoint = CGPointMake(0.0, 0.5);
        g.endPoint   = CGPointMake(1.0, 0.5);
        [g removeAnimationForKey:@"diCIFlowS"];
        [g removeAnimationForKey:@"diCIFlowE"];
        if (flow) {
            /* 16 秒一圈的缓慢流光, 24 段线性插值, GPU 合成、主线程零开销 */
            const int N = 24;
            NSMutableArray *sp = [NSMutableArray arrayWithCapacity:N + 1];
            NSMutableArray *ep = [NSMutableArray arrayWithCapacity:N + 1];
            for (int i = 0; i <= N; i++) {
                double th = 2.0 * M_PI * (double)i / (double)N;
                [sp addObject:[NSValue valueWithCGPoint:CGPointMake(0.5 + 0.5*cos(th), 0.5 + 0.5*sin(th))]];
                [ep addObject:[NSValue valueWithCGPoint:CGPointMake(0.5 - 0.5*cos(th), 0.5 - 0.5*sin(th))]];
            }
            CAKeyframeAnimation *a1 = [CAKeyframeAnimation animationWithKeyPath:@"startPoint"];
            a1.values = sp; a1.duration = 16.0; a1.repeatCount = HUGE_VALF;
            CAKeyframeAnimation *a2 = [CAKeyframeAnimation animationWithKeyPath:@"endPoint"];
            a2.values = ep; a2.duration = 16.0; a2.repeatCount = HUGE_VALF;
            [g addAnimation:a1 forKey:@"diCIFlowS"];
            [g addAnimation:a2 forKey:@"diCIFlowE"];
        }
        [CATransaction commit];
        objc_setAssociatedObject(g, &kDIColorIslandSigKey, sig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    /* 永远压在最底: 不是 firstObject 就挪回 index 0(星空粒子在其之上) */
    if (hl.sublayers.firstObject != g) {
        [g removeFromSuperlayer];
        [hl insertSublayer:g atIndex:0];
    }
}

// [Tweak.mm 行 10466-10466]
static NSString *gDIColorIslandSigLast = nil;

// [Tweak.mm 行 10467-10475]
static void diColorIslandRefreshAll(void) {
    /* 由 0.6s 星空巡检调用: 签名变化才强制一次 layout 走 hook 更新颜色/开关 */
    NSString *sig = diColorIslandSig();
    if (![sig isEqualToString:gDIColorIslandSigLast]) {
        gDIColorIslandSigLast = sig;
        if (!diCIPrefBool(CFSTR("colorIslandOn"), YES)) diColorIslandPurgeAll();
        diStarContentViewsLayout();
    }
}

// [Tweak.mm 行 10478-10478]
static IMP gDIStarOrigLayout = NULL;

// [Tweak.mm 行 10479-10479]
static BOOL gDIStarHookInstalled = NO;

// [Tweak.mm 行 10480-10499]
static void diStarHookedLayout(id self, SEL _cmd) {
    if (gDIStarOrigLayout) ((void (*)(id, SEL))gDIStarOrigLayout)(self, _cmd);
    @try {
        UIView *v = (UIView *)self;
        BOOL on = diStarOn();
        NSInteger st = diStarStyle();
        /* 各款互斥: 1清风岛(独立) 2StarEmitter 3~5逐光 6~8粒子背景(Particles) */
        if (on && st == 2) {
            diStarEmitterBuild(v); diMeteorRemoveFrom(v.layer); diParticleRemoveFrom(v.layer);
        } else if (on && st >= 3 && st <= 5) {
            diMeteorBuild(v, st); diStarEmitterRemoveFrom(v.layer); diParticleRemoveFrom(v.layer);
        } else if (on && st >= 6 && st <= 8) {
            diStarEmitterRemoveFrom(v.layer); diMeteorRemoveFrom(v.layer); diParticleBuild(v, st);
        } else {
            diStarEmitterRemoveFrom(v.layer); diMeteorRemoveFrom(v.layer); diParticleRemoveFrom(v.layer);
        }
        /* 3.2.64: 彩色岛与星空独立, 最后处理确保插到 index 0(星空粒子之下) */
        diColorIslandApply(v);
    } @catch (__unused NSException *e) {}
}

// [Tweak.mm 行 10500-10510]
static void diStarHookInstall(void) {
    if (gDIStarHookInstalled) return;
    Class c = objc_getClass("_SBSystemApertureContainerViewContentView");
    if (!c) return;
    Method m = class_getInstanceMethod(c, @selector(layoutSubviews));
    if (!m) return;
    gDIStarOrigLayout = method_getImplementation(m);
    MSHookMessageEx(c, @selector(layoutSubviews), (IMP)diStarHookedLayout, (IMP *)&gDIStarOrigLayout);
    gDIStarHookInstalled = YES;
    RLog(@"[星空380] layout hook 已装(orig=%@)", gDIStarOrigLayout ? @"有" : @"无");
}

// [Tweak.mm 行 10513-10526]
static void diStarContentViewsLayout(void) {
    Class c = objc_getClass("_SBSystemApertureContainerViewContentView");
    if (!c) return;
    diForEachWindow(^(UIWindow *w) {
        NSMutableArray *q = [NSMutableArray arrayWithObject:w];
        int budget = 200;
        while (q.count && budget-- > 0) {
            UIView *node = q.firstObject;
            [q removeObjectAtIndex:0];
            if ([node isKindOfClass:c]) { [node setNeedsLayout]; [node layoutIfNeeded]; }
            for (UIView *s in node.subviews) [q addObject:s];
        }
    });
}

// [Tweak.mm 行 10528-10555]
static void diStarGateApply(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ diStarGateApply(); }); return; }
    BOOL on = diStarOn();
    NSInteger style = diStarStyle();
    diStarHookInstall();
    /* 款式一「吹散星空」: 清风岛星空 —— 开且款式1 显示, 否则 alpha=0 + 熄灭 emitter */
    BOOL showQ = (on && style == 1);
    gDIStarQFGHits = 0;
    diForEachWindow(^(UIWindow *w){ diStarQingfengWalk(w, showQ, 0); });
    int hits = gDIStarQFGHits;
    static BOOL lastOn = YES; static NSInteger lastStyle = 1; static CFTimeInterval lastLog = 0;
    BOOL changed = (on != lastOn || style != lastStyle);
    /* 款式二~五: 由 hook 按当前款式建, 其它款全清。
       3.1.86: 以前每 0.6 秒都调 diStarContentViewsLayout() —— 那是给所有岛容器
       setNeedsLayout+layoutIfNeeded 的强制同步布局, 519 反馈"控制中心律动不实时"
       就是它每 0.6 秒把系统布局钉一次。现在只在开关/款式真的变了时强制一次,
       平时靠系统自己的 layout 触发 hook 重建(视图被换掉也一定会 layout)。 */
    if (on && style >= 2 && style <= 8) { if (changed) diStarContentViewsLayout(); }
    else { diStarEmitterPurgeAll(); diMeteorPurgeAll(); diParticlePurgeAll(); }
    /* 3.2.64: 彩色岛与星空彻底独立 —— 只受 colorIslandOn 控制, 不随星空开关 purge。
       签名变化(颜色/开关/流光)时触发一次 layout 更新。 */
    diColorIslandRefreshAll();
    diCIEnsureLink();
    if (changed || CACurrentMediaTime() - lastLog > 20) {
        RLog(@"[星空385] 星空开关=%d 款式=%ld (1吹散 2繁星 3~5逐光 6~8粒子背景), 命中=%d", on, (long)style, hits);
        lastOn = on; lastStyle = style; lastLog = CACurrentMediaTime();
    }
}

// [Tweak.mm 行 12999-13004]
static void diForEachWindow(void (^blk)(UIWindow *w)) {
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) blk(w);
    }
}

// [Tweak.mm 行 13217-13217]
static void diForEachWindow(void (^blk)(UIWindow *w));

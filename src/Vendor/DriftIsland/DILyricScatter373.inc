/* ===== 3.2.73: 歌词粒子 (Lyric Scatter) =====
   屏幕上正在显示的音乐歌词, 一个字一个字从灵动岛外围随机位置掉落;
   每个字独立图层、独立生命周期 (先落先消失), 落点按「掉落高度」±10% 随机;
   消失效果 4 种: 0 淡出  1 粉碎(碎片炸开)  2 飘散  3 灰烬(原灰飞烟灭)

   3.2.73 改动:
     · 恢复最初三种效果「淡出/粉碎/飘散」, 保留后来的「灰飞烟灭」并改名「灰烬」
       (3.2.72 误把原粉碎顶掉了, 现已恢复并补回第 4 项)。
     · 出生点不再按字序沿岛底边排成一排, 改为围绕灵动岛底部/左右下侧随机出生。
     · 彩色渐变改为 10 种高饱和颜色循环, 不再是一片浅白色。
     · 「掉落高度」说明文字删除。

   3.2.72 改动:
     · 随机消失规则修正: 每个字的掉落距离 = 掉落高度 × (0.90~1.10),
       例如高度 100 → 消失位置在 90~110pt 之间, 不再出现 18% 高度那种
       一闪就没的字; 去掉 110 层上限 (之前会误删还在掉落的字)。
     · 出字后立刻可见 (不再有 0→1 的淡入延迟, 之前会出现"没显示就没了")。
     · 删除「星散」「烟消云散」, 「灰飞烟灭」改名「粉碎」; 旧设置值自动映射。
     · 设置项更名「歌词粒子」, 「歌词旋转」移到总开关下方。
     · 功耗优化: 轮询 0.2s→0.5s (歌词变化靠 Darwin 通知即时触发); 岛矩形每句只算一次;
       文字阴影烘焙进小图 (去掉逐层 shadow 合成); 逐字动画由 4 组合并动画减到 2 个;
       偏好缓存, 不再每 tick 读磁盘; 粒子层数 16→10、重影 5→4; 容器不再每 tick 重挂。

   跨进程架构:
     · MRU 进程 (MediaRemoteUI): diLSWriteLyric() 挑歌词标签, 写进
       <MRU 容器>/Library/Caches/com.abgg332.driftisland/lyricScatter.plist
       并 post Darwin 通知 com.abgg332.driftisland.lyric.changed
     · SpringBoard 进程: 通过 diMruSharedDir() 读同一个文件; 歌词一变 →
       拆单字逐个从岛外沿掉落; 靠 ts 心跳(2.5s)判断是否还在显示。

   偏好域: xc.lzsxcl.dynamic.prefs (noticefx 灵动通知设置页)
   键: LyricScatterOn / LyricScatterRotate / LyricScatterCount /
       LyricScatterSpeed / LyricScatterHeight / LyricScatterSize /
       LyricScatterLife / LyricScatterExit / LyricScatterColorMode /
       LyricScatterColor
   3.2.89: 新增高饱和掉落光粒(圆亮头+渐细尾迹/小光点), 与歌词同屏掉落:
       LyricScatterGlowOn / LyricScatterGlowCount
   ================================================================ */

/* 前方声明: 实现文件后面才定义(MRU 进程内写日志用, 沙盒里写不了 /var/mobile) */
static void diMruFileLog(NSString *line);

static NSString *const kDILSName = @"DILyricScatter373";
static NSString *const kDILSNotify = @"com.abgg332.driftisland.lyric.changed";
static NSString *const kDILSPrefsNotify = @"xc.lzsxcl.dynamic.prefs.changed";

static BOOL diLSInMRU(void) {
    static BOOL in; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *pn = NSProcessInfo.processInfo.processName.lowercaseString;
        in = [pn containsString:@"mediaremoteui"];
    });
    return in;
}
/* 两进程共享目录:
   - MRU 进程: 自己的 Caches/com.abgg332.driftisland (= diMruSelfDir)
   - SpringBoard: MRU 容器下的 Library/Caches/com.abgg332.driftisland (= diMruSharedDir) */
static NSString *diLSDir(void) {
    static NSString *d;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (diLSInMRU()) {
            NSString *c = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
            if (c.length) d = [c stringByAppendingPathComponent:@"com.abgg332.driftisland"];
        }
        if (!d.length) {
            NSString *s = diMruSharedDir();
            if (s.length) d = s;
        }
        if (!d.length) {
            NSString *c = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
            if (c.length) d = [c stringByAppendingPathComponent:@"com.abgg332.driftisland"];
        }
    });
    return d;
}
static NSString *diLSLyricPath(void) {
    NSString *d = diLSDir();
    return d.length ? [d stringByAppendingPathComponent:@"lyricScatter.plist"] : nil;
}

/* ---- noticefx 偏好域 (域 = xc.lzsxcl.dynamic.prefs): 缓存, 变更通知/3s 才重读 ---- */
typedef struct {
    BOOL on;
    BOOL rotateOn;
    double speed;
    double scale;
    double life;
    double height;
    NSInteger count;
    NSInteger exitMode;
    NSInteger colorMode;
    NSString *hex;
    BOOL glowOn;
    NSInteger glowCount;
} DILSParams;
static DILSParams gDILSP;
static CFAbsoluteTime gDILSPT = -1;
static BOOL gDILSPDirty = YES;
static int diLSGlowActive = 0;   /* 3.2.89: 当前在屏光粒数, 防止过多影响流畅度 */

/* 3.2.90: 播放状态硬判据 —— MediaRemote 的 PlaybackRate>0 才算真正在放歌。
   MRU 停止播放后可能仍保留最后一句歌词并刷新 ts 心跳, 只靠歌词心跳会误判成一直在放。
   异步刷新+缓存, 不阻塞主线程。 */
static BOOL diLSPlaying = NO;
static CFAbsoluteTime diLSPlayingCheckAt = -1;
static void diLSRefreshPlaying(void) {
    CFAbsoluteTime now = CACurrentMediaTime();
    if (diLSPlayingCheckAt > 0 && now - diLSPlayingCheckAt < 0.6) return;
    diLSPlayingCheckAt = now;
    static void (*getInfo)(dispatch_queue_t, void (^)(NSDictionary *)) = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (h) getInfo = (void (*)(dispatch_queue_t, void (^)(NSDictionary *)))dlsym(h, "MRMediaRemoteGetNowPlayingInfo");
    });
    if (!getInfo) { diLSPlaying = NO; return; }
    getInfo(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^(NSDictionary *info) {
        BOOL p = NO;
        if ([info isKindOfClass:NSDictionary.class] && info.count) {
            double rate = [info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"] doubleValue];
            p = isfinite(rate) && rate > 0.01;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ diLSPlaying = p; });
    });
}
static BOOL diLSIsPlaying(void) {
    diLSRefreshPlaying();
    return diLSPlaying;
}

static id diLSRawPref(NSString *key) {
    CFStringRef dom = CFSTR("xc.lzsxcl.dynamic.prefs");
    return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, dom));
}
static void diLSPrefsReloadIfNeeded(BOOL force) {
    CFAbsoluteTime now = CACurrentMediaTime();
    if (!force && !gDILSPDirty && gDILSPT > 0 && now - gDILSPT < 3.0) return;
    gDILSPDirty = NO;
    gDILSPT = now;
    CFPreferencesAppSynchronize(CFSTR("xc.lzsxcl.dynamic.prefs"));
    id v;
    v = diLSRawPref(@"LyricScatterOn");         gDILSP.on = v ? [v boolValue] : NO;
    v = diLSRawPref(@"LyricScatterRotate");     gDILSP.rotateOn = v ? [v boolValue] : NO;
    v = diLSRawPref(@"LyricScatterSpeed");      gDILSP.speed = v ? [v doubleValue] : 90.0;
    v = diLSRawPref(@"LyricScatterSize");       gDILSP.scale = v ? [v doubleValue] : 0.55;
    v = diLSRawPref(@"LyricScatterLife");       gDILSP.life = v ? [v doubleValue] : 2.4;
    v = diLSRawPref(@"LyricScatterHeight");     gDILSP.height = v ? [v doubleValue] : 180.0;
    v = diLSRawPref(@"LyricScatterCount");      gDILSP.count = v ? [v integerValue] : 6;
    v = diLSRawPref(@"LyricScatterExit");       gDILSP.exitMode = v ? [v integerValue] : 0;
    v = diLSRawPref(@"LyricScatterColorMode");  gDILSP.colorMode = v ? [v integerValue] : 0;
    v = diLSRawPref(@"LyricScatterColor");
    gDILSP.hex = [v isKindOfClass:NSString.class] ? [v copy] : nil;
    v = diLSRawPref(@"LyricScatterGlowOn");      gDILSP.glowOn = v ? [v boolValue] : YES;
    v = diLSRawPref(@"LyricScatterGlowCount");   gDILSP.glowCount = v ? [v integerValue] : 20;
    if (gDILSP.glowCount < 0) gDILSP.glowCount = 0;
    if (gDILSP.glowCount > 60) gDILSP.glowCount = 60;

    if (gDILSP.count < 1) gDILSP.count = 1; if (gDILSP.count > 12) gDILSP.count = 12;
    if (gDILSP.speed < 20) gDILSP.speed = 20; if (gDILSP.speed > 300) gDILSP.speed = 300;
    if (gDILSP.scale < 0.1) gDILSP.scale = 0.1; if (gDILSP.scale > 1.0) gDILSP.scale = 1.0;
    if (gDILSP.life < 0.6) gDILSP.life = 0.6; if (gDILSP.life > 8.0) gDILSP.life = 8.0;
    if (gDILSP.height < 40) gDILSP.height = 40; if (gDILSP.height > 420) gDILSP.height = 420;
    /* 4 项: 0 淡出 / 1 粉碎(碎片) / 2 飘散 / 3 灰烬(原灰飞烟灭)
       旧值映射: 4(灰飞烟灭)->3, 5(星散)->0 */
    NSInteger em = gDILSP.exitMode;
    if (em == 4) em = 3;
    else if (em < 0 || em > 3) em = 0;
    gDILSP.exitMode = em;
}

/* ================= MRU 侧: 只挑歌词标签, 写跨进程 plist ================= */
static BOOL diLSIsClockText(NSString *t) {
    if (!t.length) return YES;
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"0123456789:-+ "];
    NSString *trimmed = [t stringByTrimmingCharactersInSet:allowed.invertedSet];
    return [trimmed isEqualToString:t] &&
           [t rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]].location != NSNotFound;
}
/* 当前歌曲的歌名/歌手/专辑(拿得到就用来排除标题歌手标签) */
static NSSet<NSString *> *diLSMetaSet(void) {
    static NSSet *set; static CFAbsoluteTime last;
    CFAbsoluteTime now = CACurrentMediaTime();
    if (set && now - last < 3.0) return set;
    last = now;
    NSMutableSet *s = [NSMutableSet set];
    @try {
        Class MP = NSClassFromString(@"MPNowPlayingInfoCenter");
        if (MP) {
            id dc = ((id (*)(id, SEL))objc_msgSend)(MP, sel_registerName("defaultCenter"));
            if (dc && [dc respondsToSelector:NSSelectorFromString(@"nowPlayingInfo")]) {
                NSDictionary *info = ((id (*)(id, SEL))objc_msgSend)(dc, NSSelectorFromString(@"nowPlayingInfo"));
                if ([info isKindOfClass:NSDictionary.class]) {
                    for (NSString *k in @[@"MPMediaItemPropertyTitle", @"MPMediaItemPropertyArtist",
                                          @"MPMediaItemPropertyAlbumTitle"]) {
                        id v = info[k];
                        if ([v isKindOfClass:NSString.class] && [(NSString *)v length])
                            [s addObject:[(NSString *)v stringByTrimmingCharactersInSet:
                                          [NSCharacterSet whitespaceAndNewlineCharacterSet]]];
                    }
                }
            }
        }
    } @catch (__unused NSException *e) {}
    set = s;
    return set;
}
static BOOL diLSIsMetaText(NSString *t) {
    if (!t.length) return YES;
    if (diLSIsClockText(t)) return YES;
    static NSArray<NSString *> *bad;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        bad = @[@"未在播放", @"正在播放", @"播放中", @"已暂停", @"暂停", @"未连接", @"连接中",
                @"未知歌曲", @"未知艺人", @"未知专辑", @"iPhone", @"iPad", @"iPod", @"HomePod",
                @"AirPods", @"Apple TV", @"MacBook", @"此 iPhone", @"无线耳机", @"蓝牙"];
    });
    if ([bad containsObject:t]) return YES;
    /* 设备名(可能带用户自定义后缀) */
    NSString *dev = nil;
    @try { dev = UIDevice.currentDevice.name; } @catch (__unused NSException *e) {}
    if (dev.length && [t isEqualToString:dev]) return YES;
    /* 歌名/歌手/专辑 (精确相等才排, 避免误伤含歌名的歌词) */
    if ([diLSMetaSet() containsObject:t]) return YES;
    /* "歌手 — 歌名 (原唱: xxx)" 这种合并标题行 */
    if ([t containsString:@" — "] || [t containsString:@" · "]) return YES;
    return NO;
}
static void diLSCollectLabels(UIView *v, UIView *root, NSMutableArray *out, int depth) {
    if (!v || depth > 8) return;
    if ([v isKindOfClass:UILabel.class]) {
        UILabel *lb = (UILabel *)v;
        NSString *t = lb.attributedText.length ? lb.attributedText.string : lb.text;
        t = [t stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (t.length) {
            CGRect r = [v convertRect:v.bounds toView:root];
            [out addObject:@{@"text": t,
                             @"y": @(CGRectGetMidY(r)),
                             @"x": @(CGRectGetMidX(r)),
                             @"w": @(r.size.width),
                             @"ptr": [NSValue valueWithPointer:(__bridge void *)lb]}];
        }
    }
    for (UIView *c in v.subviews) diLSCollectLabels(c, root, out, depth + 1);
}
/* 在 diActivityTextApply 末尾调用: stable = 本轮识别到的歌词标签容器。
   拿不到歌词时不写空串覆盖已有歌词 —— SpringBoard 靠 ts 心跳判断是否还在显示。 */
static void diLSWriteLyric(UIView *root, NSArray<UIView *> *stable) {
    NSString *p = diLSLyricPath();
    if (!p.length) return;
    NSMutableArray *recs = [NSMutableArray array];
    for (UIView *v in stable) diLSCollectLabels(v, root ?: v, recs, 0);
    if (!recs.count && root) diLSCollectLabels(root, root, recs, 0);

    /* 记录每个标签上一次的文字: 歌词行切换时, 变了的那个标签就是歌词 */
    static NSMutableDictionary<NSString *, NSString *> *lastByPtr;
    if (!lastByPtr) lastByPtr = [NSMutableDictionary dictionary];
    NSMutableArray *cands = [NSMutableArray array];
    NSMutableSet *changed = [NSMutableSet set];
    for (NSDictionary *r in recs) {
        NSString *text = r[@"text"];
        NSString *key = [NSString stringWithFormat:@"%@", r[@"ptr"]];
        NSString *prev = lastByPtr[key];
        BOOL didChange = (prev.length && ![prev isEqualToString:text]);
        lastByPtr[key] = text;
        if (!diLSIsMetaText(text)) {
            NSMutableDictionary *m = [r mutableCopy];
            if (didChange) [changed addObject:key];
            [cands addObject:m];
        }
    }
    NSDictionary *pick = nil;
    for (NSDictionary *c in cands) {
        NSString *key = [NSString stringWithFormat:@"%@", c[@"ptr"]];
        if (![changed containsObject:key]) continue;
        if (!pick || [c[@"y"] doubleValue] >= [pick[@"y"] doubleValue]) pick = c;
    }
    if (!pick) {
        for (NSDictionary *c in cands) {
            if (!pick) { pick = c; continue; }
            double y1 = [c[@"y"] doubleValue], y0 = [pick[@"y"] doubleValue];
            if (y1 > y0 + 1.0 ||
                (fabs(y1 - y0) <= 1.0 && [c[@"text"] length] > [pick[@"text"] length])) pick = c;
        }
    }
    NSString *joined = pick ? pick[@"text"] : @"";

    /* 本轮没识别到歌词(某条源码路径传了空/无关视图) → 什么都不写 */
    if (!joined.length) return;

    static NSString *lastLyric;
    static CFAbsoluteTime lastWrite;
    CFAbsoluteTime now = CACurrentMediaTime();
    if ([joined isEqualToString:lastLyric ?: @""]) {
        /* 歌词没变也每 2.5s 刷新一次心跳 ts (3.2.72: 放宽以省电) */
        if (now - lastWrite > 2.5) {
            lastWrite = now;
            @try {
                [@{@"text": joined, @"ts": @(now)} writeToFile:p atomically:YES];
            } @catch (__unused NSException *e) {}
        }
        return;
    }
    if (now - lastWrite < 0.04) return;                        /* 节流, 防切歌瞬间抖动 */
    lastLyric = [joined copy];
    lastWrite = now;
    NSString *dir = diLSDir();
    if (dir.length) {
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES
                                  attributes:@{NSFilePosixPermissions: @0777} error:NULL];
    }
    NSDictionary *d = @{@"text": joined, @"ts": @(now)};
    BOOL ok = [d writeToFile:p atomically:YES];
    if (ok) {
        /* 立刻通知 SpringBoard 去读, 不必等轮询 */
        @try {
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                (__bridge CFStringRef)kDILSNotify, NULL, NULL, YES);
        } @catch (__unused NSException *e) {}
    }
    /* 诊断: 把本轮所有标签都列出来, 便于核对歌词挑得对不对 */
    NSMutableString *dump = [NSMutableString string];
    for (NSDictionary *r in recs) {
        if (dump.length) [dump appendString:@" | "];
        [dump appendFormat:@"%@(y=%.0f)", r[@"text"], [r[@"y"] doubleValue]];
    }
    if (dump.length > 160) dump = [[dump substringToIndex:160] mutableCopy];
    diMruFileLog([NSString stringWithFormat:@"[歌词粒子373] MRU写出(%@) 选中=[%@] 候选数=%lu 全部=[%@]",
        ok ? @"OK" : @"FAIL", joined, (unsigned long)cands.count, dump]);
}

/* ================= SpringBoard 侧: 单字掉落 + 消失效果 ================= */
/* 诊断日志: 只在状态变化时打一条, 并绕开限流(避免被 MRU 刷屏挤掉) */
static void diLSDiag(NSString *msg) {
    static NSString *last;
    if (!msg.length || [msg isEqualToString:last ?: @""]) return;
    last = [msg copy];
    BOOL prev = gDILogBypass;
    gDILogBypass = YES;
    RLog(@"[歌词粒子373] %@", msg);
    gDILogBypass = prev;
}

static CGFloat diLSScreenScale(void) {
    static CGFloat s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = UIScreen.mainScreen.scale; });
    return s;
}

/* 单字渲染成透明小图(3.2.72: 阴影直接烘焙进图片, 省掉每个图层的 shadow 合成; 带缓存) */
static NSCache<NSString *, UIImage *> *diLSImgCache;
static UIImage *diLSCharImageUI(NSString *ch, UIFont *font, UIColor *color) {
    if (!ch.length) return nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        diLSImgCache = [[NSCache alloc] init];
        diLSImgCache.countLimit = 160;
    });
    CGFloat cr = 0, cg = 0, cb = 0, ca = 1;
    [color getRed:&cr green:&cg blue:&cb alpha:&ca];
    NSString *key = [NSString stringWithFormat:@"%@|%.1f|%d|%d|%d",
                     ch, font.pointSize, (int)(cr * 255.0), (int)(cg * 255.0), (int)(cb * 255.0)];
    UIImage *hit = [diLSImgCache objectForKey:key];
    if (hit) return hit;
    NSDictionary *attr = @{NSFontAttributeName: font, NSForegroundColorAttributeName: color};
    CGSize sz = [ch sizeWithAttributes:attr];
    if (sz.width < 1 || sz.height < 1) return nil;
    CGFloat pad = 7.0;
    CGSize isz = CGSizeMake(ceil(sz.width) + pad * 2.0, ceil(sz.height) + pad * 2.0);
    UIGraphicsBeginImageContextWithOptions(isz, NO, 0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (ctx) {
        CGContextSetShadowWithColor(ctx, CGSizeMake(0, 0), 2.4,
            [[color colorWithAlphaComponent:0.45] CGColor]);
    }
    [ch drawAtPoint:CGPointMake(pad, pad) withAttributes:attr];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (img) [diLSImgCache setObject:img forKey:key];
    return img;
}

static CALayer *diLSLayerInWindow(UIWindow *win) {
    for (CALayer *sl in win.layer.sublayers)
        if (sl.name == kDILSName || [sl.name isEqualToString:kDILSName]) return sl;
    return nil;
}
static void diLSPurgeAll(void) {
    diLSGlowActive = 0;
    diForEachWindow(^(UIWindow *w) {
        for (CALayer *sl in [w.layer.sublayers copy])
            if ([sl.name isEqualToString:kDILSName]) [sl removeFromSuperlayer];
    });
}

/* 岛的实时矩形(展开/收起/中间态都跟), 每句只算一次; 找不到就退回屏幕顶部中央兜底 */
static CGRect diLSIslandRect(UIWindow *win) {
    CGSize ws = win.bounds.size;
    CGRect fallback = CGRectMake(ws.width * 0.5 - 60.0, 12.0, 120.0, 38.0);
    Class C = NSClassFromString(@"SBSystemApertureContainerView");
    if (!C) return fallback;
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:win];
    int guard = 0;
    CGRect best = CGRectNull;
    CGFloat bestArea = 0;
    while (q.count && guard++ < 500) {
        UIView *v = q.firstObject; [q removeObjectAtIndex:0];
        if (v != win && [v isKindOfClass:C] && !v.hidden && v.alpha > 0.05) {
            CGRect f = [v.superview convertRect:v.frame toView:win];
            CGFloat area = f.size.width * f.size.height;
            if (f.size.width > 40 && f.size.height > 12 && CGRectGetMaxY(f) < ws.height * 0.5
                && area > bestArea) {
                best = f; bestArea = area;
            }
        }
        [q addObjectsFromArray:v.subviews];
    }
    return CGRectIsNull(best) ? fallback : best;
}

/* 选目标窗口: 优先 SBSystemApertureWindow, 没有就退回 keyWindow */
static UIWindow *diLSTargetWindow(void) {
    Class Ap = NSClassFromString(@"SBSystemApertureWindow");
    __block UIWindow *pick = nil;
    diForEachWindow(^(UIWindow *w) {
        if (!pick && Ap && [w isKindOfClass:Ap] && !w.hidden) pick = w;
    });
    if (pick) return pick;
    if (Ap) {
        diForEachWindow(^(UIWindow *w) {
            if (!pick && w.isKeyWindow) pick = w;
        });
    }
    return pick;
}

/* 字层容器: 挂在 SBSystemApertureWindow 最上层, 全屏、不裁剪 */
static CALayer *diLSEnsureContainer(UIWindow *win) {
    CALayer *c = diLSLayerInWindow(win);
    if (c) {
        if (c.superlayer != win.layer) {
            [win.layer addSublayer:c];
        }
        if (!CGRectEqualToRect(c.frame, win.bounds)) c.frame = win.bounds;
        if (c.zPosition < 9999.0) c.zPosition = 10000.0;
        return c;
    }
    /* 新建前把其它窗口上的旧容器清掉 */
    diForEachWindow(^(UIWindow *w) {
        if (w == win) return;
        for (CALayer *sl in [w.layer.sublayers copy])
            if ([sl.name isEqualToString:kDILSName]) [sl removeFromSuperlayer];
    });
    c = [CALayer layer];
    c.name = kDILSName;
    c.frame = win.bounds;
    c.masksToBounds = NO;
    c.backgroundColor = [UIColor clearColor].CGColor;
    c.zPosition = 10000.0;
    [win.layer addSublayer:c];
    return c;
}

static UIColor *diLSAshColor(UIColor *c) {
    CGFloat cr = 0.86, cg = 0.87, cb = 0.90, ca = 1;
    [c getRed:&cr green:&cg blue:&cb alpha:&ca];
    return [UIColor colorWithRed:cr * 0.35 + 0.82 * 0.65
                           green:cg * 0.35 + 0.84 * 0.65
                            blue:cb * 0.35 + 0.88 * 0.65
                           alpha:0.95];
}

/* ---- 消失效果 1: 粉碎 (把字切成 2x3 小碎片向四周炸开) ---- */
static void diLSFragment(CALayer *container, CGPoint cur, CGImageRef img,
                         CGFloat iw, CGFloat ih, double dur) {
    if (!container || !img) return;
    CGFloat imgScale = (CGFloat)CGImageGetWidth(img) / MAX(iw, 1.0);
    if (imgScale <= 0.01) imgScale = 1.0;
    NSInteger cols = iw > 34.0 ? 3 : 2;
    NSInteger rows = 2;
    CGFloat sw = iw / (CGFloat)cols;
    CGFloat sh = ih / (CGFloat)rows;
    CGFloat cw = CGImageGetWidth(img), chh = CGImageGetHeight(img);
    for (NSInteger r = 0; r < rows; r++) {
        for (NSInteger c = 0; c < cols; c++) {
            CGRect pr = CGRectMake(c * sw * imgScale, r * sh * imgScale,
                                   sw * imgScale, sh * imgScale);
            pr = CGRectIntegral(pr);
            pr = CGRectIntersection(pr, CGRectMake(0, 0, cw, chh));
            if (CGRectIsNull(pr) || pr.size.width < 1 || pr.size.height < 1) continue;
            CGImageRef sub = CGImageCreateWithImageInRect(img, pr);
            if (!sub) continue;
            CGFloat r1 = (CGFloat)arc4random_uniform(1000) / 1000.0;
            CGFloat r2 = (CGFloat)arc4random_uniform(1000) / 1000.0;
            CALayer *f = [CALayer layer];
            f.bounds = CGRectMake(0, 0, pr.size.width / imgScale, pr.size.height / imgScale);
            CGPoint start = CGPointMake(cur.x - iw * 0.5 + (c + 0.5) * sw,
                                        cur.y - ih * 0.5 + (r + 0.5) * sh);
            CGFloat dx = ((CGFloat)c + 0.5 - cols * 0.5) * (10.0 + 10.0 * r1) +
                         (r2 - 0.5) * 16.0;
            CGFloat down = 22.0 + 34.0 * r1;
            CGPoint end = CGPointMake(start.x + dx, start.y + down);
            CGFloat rot = ((CGFloat)arc4random_uniform(2000) / 1000.0 - 1.0) * 2.4;

            f.contents = (__bridge id)sub;
            f.contentsScale = diLSScreenScale();
            CGImageRelease(sub);
            f.position = end;
            f.opacity = 0.0f;
            f.transform = CATransform3DMakeRotation(rot, 0, 0, 1);
            [container addSublayer:f];

            UIBezierPath *path = [UIBezierPath bezierPath];
            [path moveToPoint:start];
            CGPoint cp1 = CGPointMake(start.x + dx * 0.18, start.y - 5.0 - 4.0 * r2);
            CGPoint cp2 = CGPointMake(start.x + dx * 0.85, start.y + down * 0.72);
            [path addCurveToPoint:end controlPoint1:cp1 controlPoint2:cp2];
            CAKeyframeAnimation *pos = [CAKeyframeAnimation animationWithKeyPath:@"position"];
            pos.path = path.CGPath;
            pos.duration = dur;
            pos.fillMode = kCAFillModeBackwards;
            pos.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
            [f addAnimation:pos forKey:@"fragPos"];

            CAKeyframeAnimation *op = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
            op.values = @[@1.0, @1.0, @0.0];
            op.keyTimes = @[@0.0, @0.55, @1.0];
            op.duration = dur;
            op.fillMode = kCAFillModeBackwards;
            [f addAnimation:op forKey:@"fragOp"];

            CABasicAnimation *rt = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
            rt.fromValue = @0.0;
            rt.toValue = @(rot);
            rt.duration = dur;
            rt.fillMode = kCAFillModeBackwards;
            [f addAnimation:rt forKey:@"fragRot"];

            __weak CALayer *wf = f;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((dur + 0.10) * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ [wf removeFromSuperlayer]; });
        }
    }
}

/* ---- 消失效果 3: 灰烬 (原灰飞烟灭: 字化成一把灰色微粒被风吹散) ---- */
static void diLSAsh(CALayer *container, CGPoint cur, CGImageRef img,
                    CGFloat iw, CGFloat ih, UIColor *color, double dur) {
    if (!container) return;
    /* 残影快速淡掉, 避免原字瞬间消失 */
    if (img) {
        CALayer *ghost = [CALayer layer];
        ghost.bounds = CGRectMake(0, 0, iw, ih);
        ghost.position = cur;
        ghost.contents = (__bridge id)img;
        ghost.contentsScale = diLSScreenScale();
        [container addSublayer:ghost];
        @try {
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            ghost.opacity = 0.0f;
            CABasicAnimation *gop = [CABasicAnimation animationWithKeyPath:@"opacity"];
            gop.fromValue = @0.75;
            gop.toValue = @0.0;
            gop.duration = dur * 0.24;
            gop.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
            [ghost addAnimation:gop forKey:@"ghost"];
            [CATransaction commit];
        } @catch (__unused NSException *e) {}
        __weak CALayer *wgh = ghost;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((dur * 0.24 + 0.06) * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [wgh removeFromSuperlayer]; });
    }
    UIColor *ash = diLSAshColor(color);
    NSInteger flakes = 10;
    for (NSInteger i = 0; i < flakes; i++) {
        CGFloat r1 = (CGFloat)arc4random_uniform(1000) / 1000.0;
        CGFloat r2 = (CGFloat)arc4random_uniform(1000) / 1000.0;
        CGFloat r3 = (CGFloat)arc4random_uniform(1000) / 1000.0;
        CGFloat sz = 1.8 + 2.4 * r1;
        CALayer *p = [CALayer layer];
        p.bounds = CGRectMake(0, 0, sz, sz);
        p.cornerRadius = sz * 0.3;
        p.backgroundColor = ash.CGColor;
        CGPoint start = CGPointMake(cur.x + (r2 - 0.5) * iw * 0.85,
                                    cur.y + (r3 - 0.5) * ih * 0.85);
        CGFloat ang;
        if (r1 < 0.78) ang = -M_PI * (0.05 + 0.70 * r2);     /* 上/斜上 */
        else           ang =  M_PI * (0.10 + 0.55 * r3);     /* 下方 */
        CGFloat dist = 16.0 + 38.0 * r3;
        CGFloat wind = 10.0 + 24.0 * r1;
        CGPoint end = CGPointMake(start.x + cosf(ang) * dist + wind, start.y + sinf(ang) * dist);
        CGFloat swirl = ((CGFloat)arc4random_uniform(2000) / 1000.0 - 1.0) * 14.0;
        CGFloat spin = ((CGFloat)arc4random_uniform(2000) / 1000.0 - 1.0) * 3.2;
        double d = dur * (0.72 + 0.55 * r3);

        UIBezierPath *path = [UIBezierPath bezierPath];
        [path moveToPoint:start];
        CGPoint cp = CGPointMake((start.x + end.x) * 0.5 + swirl, (start.y + end.y) * 0.5 - 6.0);
        [path addQuadCurveToPoint:end controlPoint:cp];

        p.position = end;
        p.opacity = 0.0f;              /* 模型终点; 动画从 1 淡到 0 */
        p.transform = CATransform3DMakeRotation(spin, 0, 0, 1);
        [container addSublayer:p];

        CAKeyframeAnimation *pos = [CAKeyframeAnimation animationWithKeyPath:@"position"];
        pos.path = path.CGPath;
        pos.duration = d;
        pos.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        pos.fillMode = kCAFillModeBackwards;
        [p addAnimation:pos forKey:@"pos"];

        CABasicAnimation *op = [CABasicAnimation animationWithKeyPath:@"opacity"];
        op.fromValue = @0.95;
        op.toValue = @0.0;
        op.duration = d;
        op.beginTime = CACurrentMediaTime() + d * 0.45;
        op.fillMode = kCAFillModeBackwards;
        op.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
        [p addAnimation:op forKey:@"op"];

        CABasicAnimation *rt = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        rt.fromValue = @0.0;
        rt.toValue = @(spin);
        rt.duration = d;
        [p addAnimation:rt forKey:@"rot"];

        __weak CALayer *wp = p;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((d + 0.08) * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [wp removeFromSuperlayer]; });
    }
}

/* ---- 消失效果 2: 飘散 (几个小重影向上/两侧飘走放大淡出) ---- */
static void diLSScatter(CALayer *container, CGPoint cur, CGImageRef img,
                        CGFloat iw, CGFloat ih, double dur) {
    if (!container || !img) return;
    NSInteger copies = 4;
    for (NSInteger i = 0; i < copies; i++) {
        CALayer *g = [CALayer layer];
        g.bounds = CGRectMake(0, 0, iw, ih);
        g.contents = (__bridge id)img;
        g.contentsScale = diLSScreenScale();
        CGFloat r1 = (CGFloat)arc4random_uniform(1000) / 1000.0;
        CGFloat r2 = (CGFloat)arc4random_uniform(1000) / 1000.0;
        CGFloat ang = -M_PI * (0.12 + 0.76 * r1);
        CGFloat dist = 26.0 + 34.0 * r2;
        CGPoint end = CGPointMake(cur.x + cosf(ang) * dist + (r2 - 0.5) * 14.0,
                                  cur.y + sinf(ang) * dist);
        CGFloat swirl = ((CGFloat)arc4random_uniform(2000) / 1000.0 - 1.0) * 16.0;
        UIBezierPath *path = [UIBezierPath bezierPath];
        [path moveToPoint:cur];
        CGPoint cp = CGPointMake((cur.x + end.x) * 0.5 + swirl, (cur.y + end.y) * 0.5 - 8.0);
        [path addQuadCurveToPoint:end controlPoint:cp];

        g.position = end;
        g.opacity = 0.0f;
        [container addSublayer:g];

        CAKeyframeAnimation *pos = [CAKeyframeAnimation animationWithKeyPath:@"position"];
        pos.path = path.CGPath;
        pos.duration = dur;
        pos.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        pos.fillMode = kCAFillModeBackwards;
        [g addAnimation:pos forKey:@"pos"];

        CABasicAnimation *op = [CABasicAnimation animationWithKeyPath:@"opacity"];
        op.fromValue = @0.75;
        op.toValue = @0.0;
        op.duration = dur * (0.85 + 0.15 * r1);
        op.fillMode = kCAFillModeBackwards;
        op.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
        [g addAnimation:op forKey:@"op"];

        __weak CALayer *wg = g;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((dur + 0.10) * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [wg removeFromSuperlayer]; });
    }
}

/* 在岛外沿生成一个字: 自然下坠 + 独立生命周期 + 落点按设定高度 ±10% 随机 + 退出效果 */
static void diLSSpawnChar(UIWindow *win, CALayer *container, CGRect island, NSString *ch, UIColor *color,
                          UIFont *font, double life, double speed, NSInteger count,
                          NSInteger exitMode, CGFloat heightPt, BOOL rotateOn) {
    if (!ch.length || !win || !container) return;
    CGSize ws = win.bounds.size;
    CGFloat w = island.size.width, h = island.size.height;
    CGFloat midX = CGRectGetMidX(island);
    CGFloat r0 = (CGFloat)arc4random_uniform(1000) / 1000.0;
    CGFloat r1 = (CGFloat)arc4random_uniform(1000) / 1000.0;

    /* 3.2.73: 出生点围绕灵动岛外围随机分布, 不再按字序排成一排:
       底边随机(55%) / 左侧下部(15%) / 右侧下部(15%) / 岛下方近区(15%) */
    CGFloat islandBottom = CGRectGetMaxY(island);
    CGFloat sx, sy, sideDir;
    int zone = arc4random_uniform(100);
    if (zone < 55) {
        sx = island.origin.x - 14.0 + (w + 28.0) * r0;
        sy = islandBottom + 1.0 + 9.0 * r1;
        sideDir = (sx >= midX) ? 1.0 : -1.0;
    } else if (zone < 70) {
        sx = island.origin.x - 2.0 - 16.0 * r0;
        sy = islandBottom - h * 0.45 * r1;
        sideDir = -1.0;
    } else if (zone < 85) {
        sx = CGRectGetMaxX(island) + 2.0 + 16.0 * r0;
        sy = islandBottom - h * 0.45 * r1;
        sideDir = 1.0;
    } else {
        sx = island.origin.x - 16.0 + (w + 32.0) * r0;
        sy = islandBottom + 10.0 + 22.0 * r1;
        sideDir = (sx >= midX) ? 1.0 : -1.0;
    }

    /* 3.2.72: 掉落距离 = 掉落高度 × (0.90~1.10); 例如高度 100 → 落在 90~110pt 之间,
       每个字有几 pt 的高低差(随机消失), 但都在设定距离附近 */
    CGFloat drop = heightPt * (0.90 + 0.20 * r1);
    CGFloat ey = islandBottom + drop;
    if (ey > ws.height - 24.0) ey = ws.height - 24.0;       /* 不出屏 */
    if (ey < sy + 12.0) ey = sy + 12.0;
    CGFloat spread = 0.55 + MIN(1.4, (CGFloat)count / 9.0);
    CGFloat out = sideDir * (10.0 + 26.0 * r0) * spread;
    CGFloat jitter = ((CGFloat)arc4random_uniform(1000) / 1000.0 - 0.5) * 12.0;
    CGFloat ex = sx + out + jitter;

    /* 生命周期(每字独立, 先落先结束) */
    double du = life * 100.0 / MAX(50.0, speed);
    if (du < 0.9) du = 0.9; if (du > 8.0) du = 8.0;
    du *= 0.88 + 0.28 * ((double)arc4random_uniform(1000) / 1000.0);
    double exitDur = du * 0.38;
    if (exitDur < 0.34) exitDur = 0.34;
    if (exitDur > 0.95) exitDur = 0.95;
    if (exitDur > du * 0.6) exitDur = du * 0.6;
    double fallDur = du - exitDur;
    if (fallDur < 0.28) { fallDur = 0.28; du = fallDur + exitDur; }

    UIImage *ui = diLSCharImageUI(ch, font, color);
    if (!ui) return;
    CGFloat iw = ui.size.width, ih = ui.size.height;
    CGFloat sBase = 0.94 + 0.12 * (CGFloat)arc4random_uniform(1000) / 1000.0;
    CALayer *cl = [CALayer layer];
    cl.bounds = CGRectMake(0, 0, iw * sBase, ih * sBase);
    cl.contents = (__bridge id)ui.CGImage;
    cl.contentsScale = diLSScreenScale();
    cl.position = CGPointMake(ex, ey);       /* 模型 = 落点, 动画从出生点落到这里 */
    cl.zPosition = 1.0;
    cl.opacity = 1.0f;                       /* 立刻可见, 不再有淡入延迟 */

    /* 位置: 重力弧线, 时长 = fallDur (到落点才进入消失效果) */
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(sx, sy)];
    CGFloat sway = ((CGFloat)arc4random_uniform(2000) / 1000.0 - 1.0) * 8.0;
    CGPoint c1 = CGPointMake(sx + (ex - sx) * 0.16 + sway, sy + (ey - sy) * 0.38);
    CGPoint c2 = CGPointMake(sx + (ex - sx) * 0.62 - sway * 0.5, sy + (ey - sy) * 0.86);
    [path addCurveToPoint:CGPointMake(ex, ey) controlPoint1:c1 controlPoint2:c2];
    CAKeyframeAnimation *pos = [CAKeyframeAnimation animationWithKeyPath:@"position"];
    pos.path = path.CGPath;
    pos.duration = fallDur;
    pos.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
    pos.fillMode = kCAFillModeBackwards;

    /* 旋转: 打开「歌词旋转」时每个字随机东倒西歪 + 翻滚; 关闭时仅极轻微摆动 */
    CGFloat spinStart, spinEnd;
    if (rotateOn) {
        spinStart = ((CGFloat)arc4random_uniform(2000) / 1000.0 - 1.0) * 1.35;
        spinEnd = spinStart + ((CGFloat)arc4random_uniform(2000) / 1000.0 - 1.0) * 2.6;
    } else {
        spinStart = ((CGFloat)arc4random_uniform(2000) / 1000.0 - 1.0) * 0.10;
        spinEnd = spinStart + ((CGFloat)arc4random_uniform(2000) / 1000.0 - 1.0) * 0.16;
    }
    cl.transform = CATransform3DMakeRotation(spinEnd, 0, 0, 1);
    CABasicAnimation *rot = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    rot.fromValue = @(spinStart);
    rot.toValue = @(spinEnd);
    rot.duration = du;
    rot.fillMode = kCAFillModeBackwards;

    [container addSublayer:cl];
    [cl addAnimation:pos forKey:@"diLSFall"];
    [cl addAnimation:rot forKey:@"diLSRot"];

    __weak CALayer *wcl = cl;
    __weak CALayer *wc = container;
    if (exitMode == 0) {
        /* 淡出: 落到落点后用 exitDur 平滑淡出, 先落先结束 */
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(fallDur * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            CALayer *c = wc; CALayer *l = wcl;
            if (c && l && l.superlayer == c) {
                [CATransaction begin];
                [CATransaction setDisableActions:YES];
                l.opacity = 0.0f;
                CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
                fade.fromValue = @1.0;
                fade.toValue = @0.0;
                fade.duration = exitDur;
                fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
                [l addAnimation:fade forKey:@"diLSFade"];
                [CATransaction commit];
            }
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((du + 0.12) * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [wcl removeFromSuperlayer]; });
    } else {
        /* 粉碎 / 飘散: 到落点时隐藏原字, 用落点位置生成特效 */
        CGImageRef cgHold = CGImageRetain(ui.CGImage);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(fallDur * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            CALayer *c = wc; CALayer *l = wcl;
            if (c && l && l.superlayer == c) {
                @try {
                    CGPoint pt = CGPointMake(ex, ey);
                    if (exitMode == 1)      diLSFragment(c, pt, cgHold, iw, ih, exitDur);
                    else if (exitMode == 2) diLSScatter(c, pt, cgHold, iw, ih, exitDur);
                    else                    diLSAsh(c, pt, cgHold, iw, ih, color, exitDur);
                } @catch (__unused NSException *e) {}
                [l removeFromSuperlayer];
            }
            CGImageRelease(cgHold);
        });
    }
}

/* ================= 3.2.89: 高饱和掉落光粒 (Glow Droplets) =================
   参考视频: 屏幕上方持续掉落彩色发光水滴 —— 圆亮头 + 渐细发光尾迹, 偶尔夹小光点;
   与歌词粒子同容器、同开关联动, 只在有歌词时发射, 数量由 LyricScatterGlowCount 控制。 */

static NSArray<UIColor *> *diLSGlowPalette(void) {
    static NSArray *pal;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pal = @[
            [UIColor colorWithRed:0.08 green:0.92 blue:1.00 alpha:1], /* 电青 */
            [UIColor colorWithRed:0.22 green:0.56 blue:1.00 alpha:1], /* 亮蓝 */
            [UIColor colorWithRed:0.72 green:0.30 blue:1.00 alpha:1], /* 霓虹紫 */
            [UIColor colorWithRed:1.00 green:0.22 blue:0.68 alpha:1], /* 品红 */
            [UIColor colorWithRed:0.18 green:1.00 blue:0.72 alpha:1], /* 薄荷 */
            [UIColor colorWithRed:1.00 green:0.78 blue:0.18 alpha:1], /* 流金 */
            [UIColor colorWithRed:1.00 green:0.32 blue:0.32 alpha:1], /* 珊瑚 */
            [UIColor colorWithRed:0.55 green:0.96 blue:0.24 alpha:1]  /* 荧绿 */
        ];
    });
    return pal;
}

static NSCache<NSString *, UIImage *> *diLSGlowImgCache(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [[NSCache alloc] init];
        cache.countLimit = 32;
    });
    return cache;
}

/* 预渲染单颗光滴(亮头 + 细尾)或小光点, 按颜色缓存; 实际大小靠 layer.bounds 缩放 */
static UIImage *diLSGlowImage(NSInteger idx, BOOL isDot) {
    NSString *key = [NSString stringWithFormat:@"%ld-%d", (long)idx, (int)isDot];
    NSCache *cache = diLSGlowImgCache();
    UIImage *hit = [cache objectForKey:key];
    if (hit) return hit;
    NSArray *pal = diLSGlowPalette();
    UIColor *col = pal[((NSUInteger)idx) % pal.count];
    CGFloat sc = diLSScreenScale();
    CGSize sz = isDot ? CGSizeMake(20.0, 20.0) : CGSizeMake(16.0, 52.0);
    size_t pw = (size_t)ceil(sz.width * sc), ph = (size_t)ceil(sz.height * sc);
    CGColorSpaceRef csp = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, pw, ph, 8, pw * 4, csp,
                                             kCGImageAlphaPremultipliedLast);
    if (!ctx) { CGColorSpaceRelease(csp); return nil; }
    CGContextScaleCTM(ctx, sc, sc);
    CGContextTranslateCTM(ctx, 0.0, sz.height);
    CGContextScaleCTM(ctx, 1.0, -1.0);   /* 转成 UIKit 坐标: 头部在下、尾迹在上 */
    CGFloat cx = sz.width * 0.5;

    if (isDot) {
        CGColorRef c0 = CGColorCreateCopyWithAlpha(col.CGColor, 0.95);
        CGColorRef c1 = CGColorCreateCopyWithAlpha(col.CGColor, 0.55);
        CGColorRef c2 = CGColorCreateCopyWithAlpha(col.CGColor, 0.0);
        CGGradientRef g = CGGradientCreateWithColors(csp, (__bridge CFArrayRef)@[(__bridge id)c0, (__bridge id)c1, (__bridge id)c2], NULL);
        CGContextDrawRadialGradient(ctx, g, CGPointMake(cx, cx), 0.0,
                                    CGPointMake(cx, cx), cx * 0.92, 0);
        CGGradientRelease(g);
        CGColorRelease(c0); CGColorRelease(c1); CGColorRelease(c2);
    } else {
        CGFloat headY = sz.height - 6.0;
        CGFloat headR = 3.0;
        /* 头部柔和光晕 */
        CGColorRef g0 = CGColorCreateCopyWithAlpha(col.CGColor, 0.70);
        CGColorRef g1 = CGColorCreateCopyWithAlpha(col.CGColor, 0.0);
        CGGradientRef hg = CGGradientCreateWithColors(csp, (__bridge CFArrayRef)@[(__bridge id)g0, (__bridge id)g1], NULL);
        CGContextDrawRadialGradient(ctx, hg, CGPointMake(cx, headY), 0.0,
                                    CGPointMake(cx, headY), 8.5, 0);
        CGGradientRelease(hg);
        CGColorRelease(g0); CGColorRelease(g1);

        /* 渐细尾迹: 顶部细、近头部渐宽 */
        CGContextSaveGState(ctx);
        CGContextMoveToPoint(ctx, cx, 1.0);
        CGContextAddQuadCurveToPoint(ctx, cx - 0.4, headY - 14.0, cx - headR, headY);
        CGContextAddLineToPoint(ctx, cx + headR, headY);
        CGContextAddQuadCurveToPoint(ctx, cx + 0.4, headY - 14.0, cx, 1.0);
        CGContextClosePath(ctx);
        CGContextClip(ctx);
        CGColorRef t0 = CGColorCreateCopyWithAlpha(col.CGColor, 0.0);
        CGColorRef t1 = CGColorCreateCopyWithAlpha(col.CGColor, 0.28);
        CGColorRef t2 = CGColorCreateCopyWithAlpha(col.CGColor, 1.0);
        CGFloat locs[3] = {0.0, 0.55, 1.0};
        CGGradientRef tg = CGGradientCreateWithColors(csp,
            (__bridge CFArrayRef)@[(__bridge id)t0, (__bridge id)t1, (__bridge id)t2], locs);
        CGContextDrawLinearGradient(ctx, tg, CGPointMake(cx, 1.0),
                                    CGPointMake(cx, headY + headR), 0);
        CGGradientRelease(tg);
        CGColorRelease(t0); CGColorRelease(t1); CGColorRelease(t2);
        CGContextRestoreGState(ctx);

        /* 圆亮头 */
        CGColorRef hd0 = CGColorCreateCopyWithAlpha(col.CGColor, 1.0);
        CGColorRef hd1 = CGColorCreateCopyWithAlpha(col.CGColor, 0.0);
        CGGradientRef hd = CGGradientCreateWithColors(csp, (__bridge CFArrayRef)@[(__bridge id)hd0, (__bridge id)hd1], NULL);
        CGContextDrawRadialGradient(ctx, hd, CGPointMake(cx, headY), 0.0,
                                    CGPointMake(cx, headY), headR + 0.6, 0);
        CGGradientRelease(hd);
        CGColorRelease(hd0); CGColorRelease(hd1);

        /* 亮头白色高光点, 提高饱和度与通透感 */
        CGColorRef hc0 = CGColorCreateCopyWithAlpha([UIColor whiteColor].CGColor, 0.85);
        CGColorRef hc1 = CGColorCreateCopyWithAlpha([UIColor whiteColor].CGColor, 0.0);
        CGGradientRef hc = CGGradientCreateWithColors(csp, (__bridge CFArrayRef)@[(__bridge id)hc0, (__bridge id)hc1], NULL);
        CGContextDrawRadialGradient(ctx, hc, CGPointMake(cx, headY + 0.5), 0.0,
                                    CGPointMake(cx, headY + 0.5), 1.8, 0);
        CGGradientRelease(hc);
        CGColorRelease(hc0); CGColorRelease(hc1);
    }

    CGImageRef cg = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    CGColorSpaceRelease(csp);
    if (!cg) return nil;
    UIImage *img = [UIImage imageWithCGImage:cg scale:sc orientation:UIImageOrientationUp];
    CGImageRelease(cg);
    if (img) [cache setObject:img forKey:key];
    return img;
}

static void diLSSpawnGlow(UIWindow *win, CALayer *container, CGRect island,
                          NSInteger colorIdx, BOOL isDot) {
    if (!win || !container) return;
    UIImage *img = diLSGlowImage(colorIdx, isDot);
    if (!img) return;
    CGSize ws = win.bounds.size;
    if (ws.width < 10 || ws.height < 10) return;

    CGFloat r0 = (CGFloat)arc4random_uniform(1000) / 1000.0;
    CGFloat r1 = (CGFloat)arc4random_uniform(1000) / 1000.0;
    CGFloat r2 = (CGFloat)arc4random_uniform(1000) / 1000.0;
    CGFloat r3 = (CGFloat)arc4random_uniform(1000) / 1000.0;
    CGFloat s = 0.60 + 0.85 * r0;
    CGFloat w = (isDot ? 9.0 * s : 7.2 * s);
    CGFloat h = (isDot ? 9.0 * s : 23.4 * s);

    CALayer *d = [CALayer layer];
    d.bounds = CGRectMake(0, 0, w, h);
    d.contents = (__bridge id)img.CGImage;
    d.contentsScale = diLSScreenScale();
    d.opacity = 0.0f;

    /* 3.2.90: 只在灵动岛附近出生/掉落, 不从屏幕顶部全宽撒落 */
    CGFloat startX = island.origin.x - 10.0 + (island.size.width + 20.0) * r1;
    CGFloat startY = CGRectGetMaxY(island) - 4.0 + 10.0 * r0;
    CGFloat out = (startX >= CGRectGetMidX(island) ? 1.0 : -1.0) * (6.0 + 24.0 * r2);
    CGFloat endX = startX + out + (r3 - 0.5) * 10.0;
    CGFloat drop = MAX(80.0, gDILSP.height) * (0.70 + 0.55 * r2);
    CGFloat endY = CGRectGetMaxY(island) + drop;
    if (endY > ws.height - 24.0) endY = ws.height - 24.0;
    if (endY < startY + 20.0) endY = startY + 20.0;
    d.position = CGPointMake(endX, endY);   /* 模型终点, 动画从岛边落下 */
    [container addSublayer:d];
    diLSGlowActive++;

    double sp = MAX(40.0, gDILSP.speed);
    double dur = (isDot ? (1.5 + 1.1 * r0) : (1.6 + 1.1 * r0)) * (90.0 / sp);
    if (dur < 0.8) dur = 0.8; if (dur > 4.5) dur = 4.5;

    CABasicAnimation *pos = [CABasicAnimation animationWithKeyPath:@"position"];
    pos.fromValue = [NSValue valueWithCGPoint:CGPointMake(startX, startY - h)];
    pos.toValue = [NSValue valueWithCGPoint:CGPointMake(endX, endY)];
    pos.duration = dur;
    pos.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
    pos.fillMode = kCAFillModeBackwards;
    [d addAnimation:pos forKey:@"diLSGlowFall"];

    CAKeyframeAnimation *op = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    op.values = @[@0.0, @1.0, @1.0, @0.0];
    op.keyTimes = @[@0.0, @0.10, @0.78, @1.0];
    op.duration = dur;
    op.fillMode = kCAFillModeBackwards;
    [d addAnimation:op forKey:@"diLSGlowOp"];
    d.opacity = 0.0f;

    __weak CALayer *wd = d;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((dur + 0.12) * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [wd removeFromSuperlayer];
        if (diLSGlowActive > 0) diLSGlowActive--;
    });
}

static NSInteger diLSEpoch = 0;      /* 仅在关闭开关/强制清空时递增; 换句不作废旧句 */
static NSString *diLSLastText;
static CALayer *diLSCurrentContainer;
static UIWindow *diLSCurrentWindow;

/* 把一句歌词拆成单字, 按节奏一个字一个字从岛外沿丢下来 */
static void diLSLaunchLine(UIWindow *win, CALayer *container, CGRect island, NSString *text) {
    NSMutableArray<NSString *> *chars = [NSMutableArray array];
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length)
                             options:NSStringEnumerationByComposedCharacterSequences
                          usingBlock:^(NSString *sub, NSRange r, NSRange e, BOOL *stop) {
        if (!sub.length) return;
        if ([sub rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location != NSNotFound) return;
        [chars addObject:sub];
        if (chars.count >= 40) *stop = YES;
    }];
    if (!chars.count) return;

    diLSPrefsReloadIfNeeded(NO);
    double speed = gDILSP.speed;
    double scale = gDILSP.scale;
    double life  = gDILSP.life;
    double height = gDILSP.height;
    NSInteger count = gDILSP.count;
    NSInteger mode = gDILSP.colorMode;
    NSInteger exitMode = gDILSP.exitMode;
    BOOL rotateOn = gDILSP.rotateOn;
    UIColor *baseCol = diColorFromHex(gDILSP.hex);
    NSArray<UIColor *> *palette;
    if (mode == 1 && baseCol) {
        palette = @[baseCol];
    } else {
        /* 3.2.73: 彩色渐变改为 10 种高饱和颜色循环, 每个字颜色都明显不同 */
        palette = @[
            [UIColor colorWithRed:1.00 green:0.27 blue:0.30 alpha:1],
            [UIColor colorWithRed:1.00 green:0.58 blue:0.15 alpha:1],
            [UIColor colorWithRed:1.00 green:0.82 blue:0.20 alpha:1],
            [UIColor colorWithRed:0.28 green:0.82 blue:0.42 alpha:1],
            [UIColor colorWithRed:0.13 green:0.80 blue:0.82 alpha:1],
            [UIColor colorWithRed:0.28 green:0.56 blue:1.00 alpha:1],
            [UIColor colorWithRed:0.60 green:0.42 blue:1.00 alpha:1],
            [UIColor colorWithRed:0.95 green:0.38 blue:0.78 alpha:1],
            [UIColor colorWithRed:0.60 green:0.92 blue:0.30 alpha:1],
            [UIColor colorWithRed:1.00 green:0.93 blue:0.88 alpha:1]
        ];
    }
    CGFloat fontSize = MAX(11.0, 30.0 * scale);
    UIFont *font = [UIFont boldSystemFontOfSize:fontSize];

    /* 出字节奏: 速度越大越快; 一句大概率能在 2.5s 内排完 */
    double interval = 0.36 - speed / 900.0;
    if (interval < 0.085) interval = 0.085; if (interval > 0.36) interval = 0.36;
    double budget = MAX(1.1, 2.4 * 90.0 / MAX(45.0, speed));
    double capInt = budget / (double)chars.count;
    if (interval > capInt) interval = capInt;
    if (interval < 0.075) interval = 0.075;

    NSInteger myEpoch = diLSEpoch;
    __weak CALayer *wc = container;
    NSUInteger n = chars.count;
    diLSDiag([NSString stringWithFormat:@"掉落 %lu 字 间隔=%.2fs 大小=%.2f 时长=%.1f 速=%.0f 高=%.0f 效果=%ld 旋转=%d 文本=%@",
        (unsigned long)n, interval, scale, life, speed, height, (long)exitMode, (int)rotateOn,
        text.length > 24 ? [[text substringToIndex:24] stringByAppendingString:@"…"] : text]);
    for (NSUInteger i = 0; i < n; i++) {
        NSString *ch = chars[i];
        UIColor *col = palette[i % palette.count];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * interval * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            if (myEpoch != diLSEpoch) return;             /* 关闭开关后, 旧队列作废 */
            CALayer *c = wc;
            if (!win || !c || c.superlayer == nil) return;
            @try {
                diLSSpawnChar(win, c, island, ch, col, font, life, speed, count, exitMode,
                              (CGFloat)height, rotateOn);
            } @catch (__unused NSException *e) {}
        });
    }
}

static NSInteger diLSState = -1;       /* 0=关闭 1=无歌词 2=超时 3=运行 */
static CFAbsoluteTime diLSLastSeen;    /* 最近一次看到有效歌词的时间 */
static CFAbsoluteTime diLSLastEnsure;  /* 最近一次挂容器/置顶的时间 */

static void diLSTickNow(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ diLSTickNow(); });
        return;
    }
    diLSPrefsReloadIfNeeded(NO);
    BOOL on = gDILSP.on;

    if (!on) {
        if (diLSState != 0) {
            diLSState = 0;
            diLSDiag([NSString stringWithFormat:@"已关闭 路径=%@", diLSLyricPath() ?: @"(无)"]);
        }
        if (diLSLastText.length || diLSCurrentContainer) {
            diLSEpoch++;
            diLSLastText = nil;
            diLSCurrentContainer = nil;
            diLSCurrentWindow = nil;
            diLSPurgeAll();
        }
        return;
    }

    NSString *p = diLSLyricPath();
    NSDictionary *d = p ? [NSDictionary dictionaryWithContentsOfFile:p] : nil;
    NSString *text = [d isKindOfClass:NSDictionary.class] && [d[@"text"] isKindOfClass:NSString.class]
                   ? d[@"text"] : @"";
    text = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    double ts = [d isKindOfClass:NSDictionary.class] && [d[@"ts"] isKindOfClass:NSNumber.class]
              ? [d[@"ts"] doubleValue] : 0;
    CFAbsoluteTime now = CACurrentMediaTime();
    /* 3.2.90: 只有真正在播放歌曲才出歌词粒子, 暂停/停止后不再新增 */
    BOOL fresh = text.length && (ts <= 0 || now - ts < 7.0) && diLSIsPlaying();

    /* 暂时没歌词/心跳过期 → 不清空已掉出的字, 只是不再出新字; 字会先落先消失 */
    if (!fresh) {
        NSInteger state = !text.length ? 1 : 2;
        if (state != diLSState) {
            diLSState = state;
            if (state == 1) diLSDiag([NSString stringWithFormat:@"无歌词(保留已掉字) 路径=%@ 文件=%@", p ?: @"(无)",
                                       p && [[NSFileManager defaultManager] fileExistsAtPath:p] ? @"存在" : @"不存在"]);
            else diLSDiag(@"歌词超时(7秒无心跳), 已停止出新字, 旧字自然落完");
        }
        if (diLSLastSeen > 0 && now - diLSLastSeen > 3.5) diLSLastText = nil;
        return;
    }

    if (diLSState != 3) {
        diLSState = 3;
        diLSDiag([NSString stringWithFormat:@"开始监听 路径=%@ 文本=%@", p ?: @"(无)",
                   text.length > 24 ? [[text substringToIndex:24] stringByAppendingString:@"…"] : text]);
    }
    diLSLastSeen = now;

    /* 容器只在需要时查找/挂载; 每 3s 校准一次置顶与尺寸, 不再每 tick 重挂 */
    BOOL needEnsure = !diLSCurrentContainer || diLSCurrentContainer.superlayer == nil ||
                      now - diLSLastEnsure > 3.0;
    if (needEnsure) {
        UIWindow *win = diLSTargetWindow();
        if (!win) { diLSDiag(@"找不到可挂载的窗口"); return; }
        diLSCurrentWindow = win;
        diLSCurrentContainer = diLSEnsureContainer(win);
        diLSLastEnsure = now;
    }
    if (!diLSCurrentContainer || !diLSCurrentWindow) return;

    if (![text isEqualToString:diLSLastText ?: @""]) {
        diLSLastText = [text copy];
        UIWindow *win = diLSCurrentWindow;
        CGRect island = diLSIslandRect(win);
        diLSLaunchLine(win, diLSCurrentContainer, island, text);
    }
}

static NSTimer *diLSGlowTimer;
static void diLSGlowEmit(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ diLSGlowEmit(); });
        return;
    }
    diLSPrefsReloadIfNeeded(NO);
    if (!gDILSP.on || !gDILSP.glowOn || gDILSP.glowCount <= 0) return;
    /* 3.2.90: 必须真正在播放歌曲, 且歌词心跳有效 */
    if (!diLSIsPlaying()) return;
    if (diLSState != 3 || diLSLastSeen <= 0 || CACurrentMediaTime() - diLSLastSeen > 2.0) return;
    UIWindow *win = diLSCurrentWindow;
    CALayer *c = diLSCurrentContainer;
    if (!win || !c || c.superlayer == nil) return;
    CGRect island = diLSIslandRect(win);
    NSArray *pal = diLSGlowPalette();
    int perTick = (int)ceil((double)gDILSP.glowCount / 8.0);
    if (perTick < 1) perTick = 1;
    for (int i = 0; i < perTick && diLSGlowActive < 90; i++) {
        NSInteger ci = (NSInteger)arc4random_uniform((uint32_t)pal.count);
        BOOL isDot = arc4random_uniform(100) < 22;
        @try { diLSSpawnGlow(win, c, island, ci, isDot); } @catch (__unused NSException *e) {}
    }
}

static NSTimer *diLSTimer;
static void diLSNotify(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef info) {
    if (n && CFEqual(n, CFSTR("xc.lzsxcl.dynamic.prefs.changed"))) gDILSPDirty = YES;
    dispatch_async(dispatch_get_main_queue(), ^{ diLSTickNow(); });
}
/* 在 SpringBoard 构造函数里调用一次(幂等) */
static void diLSInstall(void) {
    if (diLSTimer) return;
    /* 0.5s 轮询只作兜底(判断过期/偏好); 歌词变化由 Darwin 通知即时触发 */
    diLSTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
        @try { diLSTickNow(); } @catch (__unused NSException *e) {}
    }];
    /* 3.2.89: 高饱和掉落光粒持续发射器 */
    diLSGlowTimer = [NSTimer scheduledTimerWithTimeInterval:0.16 repeats:YES block:^(NSTimer *t) {
        @try { diLSGlowEmit(); } @catch (__unused NSException *e) {}
    }];
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, diLSNotify,
                                    (__bridge CFStringRef)kDILSPrefsNotify, NULL,
                                    CFNotificationSuspensionBehaviorCoalesce);
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, diLSNotify,
                                    (__bridge CFStringRef)kDILSNotify, NULL,
                                    CFNotificationSuspensionBehaviorDeliverImmediately);
    diLSPrefsReloadIfNeeded(YES);
    diLSDiag([NSString stringWithFormat:@"已安装 (SpringBoard) 目录=%@ 开关=%d", diLSDir() ?: @"(无)", (int)gDILSP.on]);
}

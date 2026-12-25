#import "../Common/KZTweakCommon.h"
#import "../Eye/KZEyeAPI.h"
#import "KZDanceAPI.h"

#pragma mark - 跳舞式（复刻 DynamicIslandDance）


// 2.0.17：跳舞素材可切换。内置「小狗跳舞」= 老的 /var/mobile/DynamicIsland/dance 目录；
// 导入的素材放在 danceRoot/<名字>/replay1..N.png，danceSet 记当前选中的名字
static NSString *KZDanceBuiltinDir(void) {
    static NSString *cached = nil;
    static BOOL tried = NO;
    if (tried) return cached;
    tried = YES;
    NSArray *cands = @[ @"/var/mobile/DynamicIsland/dance",
                        @"/var/jb/var/mobile/DynamicIsland/dance",
                        @"/var/jb/Library/DynamicIsland/dance" ];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *p in cands) {
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:p isDirectory:&isDir] && isDir) { cached = p; break; }
    }
    return cached;
}

static NSString *KZDanceSelName(void) {
    NSString *n = KZPrefStr(kKZKeyDanceSet);
    if (![n isKindOfClass:[NSString class]] || n.length == 0) return @"小狗跳舞";
    return n;
}

static NSString *KZDanceDirForSet(NSString *name) {
    if (name.length == 0 || [name isEqualToString:@"小狗跳舞"]) return KZDanceBuiltinDir();
    NSString *root = KZPrefStr(kKZKeyDanceRoot);
    if ([root isKindOfClass:[NSString class]] && root.length) {
        NSString *d = [root stringByAppendingPathComponent:name];
        BOOL isDir = NO;
        if ([[NSFileManager defaultManager] fileExistsAtPath:d isDirectory:&isDir] && isDir) return d;
    }
    return KZDanceBuiltinDir();
}

static NSArray<UIImage *> *KZDanceFramesFromDir(NSString *dir) {
    if (!dir) return nil;
    NSMutableArray *arr = [NSMutableArray array];
    for (NSInteger i = 1; i <= 200; i++) {
        NSString *f = [dir stringByAppendingPathComponent:
                       [NSString stringWithFormat:@"replay%ld.png", (long)i]];
        UIImage *img = [UIImage imageWithContentsOfFile:f];
        if (!img) {
            if (arr.count > 0) break;
            continue;
        }
        [arr addObject:img];
    }
    return arr.count ? arr : nil;
}

// 帧缓存：设置改了（notify）就置脏重新读；素材真的换名时 gen+1，让动画视图换帧
static NSArray<UIImage *> *gDanceFrames = nil;
static NSString *gDanceLoadedKey = nil;
static BOOL gDanceDirty = YES;
static NSUInteger gDanceGen = 1;

void KZInvalidateDanceFrames(void) { gDanceDirty = YES; }

// 2.0.25：录屏结束/总开关关闭时真正放掉帧缓存（最多 200 帧 ≈ 50MB），下次用再重读
void KZReleaseDanceFrames(void) {
    gDanceFrames = nil;
    gDanceLoadedKey = nil;
    gDanceDirty = YES;
}

static NSArray<UIImage *> *KZDanceFrames(void) {
    if (!gDanceDirty) return gDanceFrames;
    gDanceDirty = NO;
    NSString *name = KZDanceSelName();
    NSString *root = KZPrefStr(kKZKeyDanceRoot);
    NSString *key = [NSString stringWithFormat:@"%@|%@", name,
                     [root isKindOfClass:[NSString class]] ? root : @""];
    if (![key isEqualToString:gDanceLoadedKey ?: @""]) {
        gDanceLoadedKey = key;
        gDanceGen++;
    }
    NSString *dir = KZDanceDirForSet(name);
    NSArray<UIImage *> *f = KZDanceFramesFromDir(dir);
    if (!f.count && ![name isEqualToString:@"小狗跳舞"]) f = KZDanceFramesFromDir(KZDanceBuiltinDir());
    gDanceFrames = f;
    return f;
}

@interface KZDanceView : UIImageView
@property (nonatomic) NSUInteger gen;
@end
@implementation KZDanceView
@end


// 2.0.9：跳舞只挂岛容器（SBSystemApertureContainerView）右侧。
// 容器每次 setFrame（变形动画的每一帧）和每 tick 都同步位置；
// 容器不够宽（分离/缩小时）就隐藏，避免出现两只狗或跑出岛外。
static __weak UIView *gCVContainer = nil;
static void KZContainerDanceSync(UIView *cont, CGSize size);
static void KZRestoreHiddenContainers(void);
static __weak UIView *gWidePrimary = nil;   // 2.1.5 连体模式主容器（在 KZRemoveAllDance 里清空）

// 2.0.26：右岛跳舞大小独立于左岛写轮眼（danceScale，默认 1.0）
static CGFloat KZDanceSide(void) {
    double sc = KZPrefNum(kKZKeyDanceScale, 1.0);
    if (sc < 0.05) sc = 1.0;
    if (sc > 3.0) sc = 3.0;
    CGFloat side = 24.0 * sc;
    if (side < 8) side = 8;
    if (side > 46) side = 46;
    return side;
}

// 2.0.10：岛在变形（morph 动画）时，系统只改一次 setFrame（model 值），
// 中间过程是 CoreAnimation 在动画 presentation 层 → 狗按 model 尺寸摆位会"跑出岛外"。
// 用 CADisplayLink 每帧读取容器的 presentationLayer 尺寸来摆位，跟手。
@interface KZDanceLinker : NSObject
@end
@implementation KZDanceLinker
- (void)tick:(CADisplayLink *)link {
    @try {
        UIView *c = gCVContainer;
        if (c) KZContainerDanceSync(c, c.bounds.size);
        // 2.0.26.8：诊断模式下每帧也记录左眼状态（host 尺寸/transform、眼睛视觉大小）
        KZEyeDiagFrame();
    } @catch (id e) { KZCaught(@"KZDance.xm:tick", e); }
}
@end

static CADisplayLink *gDanceLink = nil;
static KZDanceLinker *gDanceLinker = nil;
void KZStartDanceLink(void) {
    if (gDanceLink) return;
    gDanceLinker = [[KZDanceLinker alloc] init];
    gDanceLink = [CADisplayLink displayLinkWithTarget:gDanceLinker selector:@selector(tick:)];
    [gDanceLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}
void KZStopDanceLink(void) {
    if (gDanceLink) { [gDanceLink invalidate]; gDanceLink = nil; }
    gDanceLinker = nil;
}

static BOOL KZIsNormalIslandSize(CGSize s) {
    return (s.width >= 188.0 && s.width <= 210.0 && s.height >= 32.0 && s.height <= 50.0);
}

// 2.1.0：连体模式（wideMode）——录屏时把岛拉成一条长横条（宽 ≈ 407，同系统大卡宽度）
// 该模式下跳舞的“允许尺寸”除了普通胶囊 193 之外，也接受长条尺寸
static double gWideAt = 0;
static BOOL gWideOn = NO;
static BOOL KZWideMode(void) {
    double now = CACurrentMediaTime();
    if (gWideAt <= 0 || now - gWideAt > 0.5) {
        gWideAt = now;
        gWideOn = KZPrefBool(kKZKeyWideMode, NO);
    }
    return gWideOn;
}
static BOOL KZIsDanceIslandSize(CGSize s) {
    // 2.2.0：连体模式不再拉长岛身（避免系统变形把素材压扁），允许尺寸只认普通胶囊
    return KZIsNormalIslandSize(s);
}

// 2.0.26.7：诊断模式下每帧记一行（目标尺寸 / 当前 bounds / presentation / 狗状态），用来逐帧看变形过程
static double gFrameLogT0 = 0;
static void KZFrameLog(UIView *cont, CGSize model, CGSize pres, UIView *dv, NSString *tag) {
    if (!KZDiagOn()) return;
    double now = CACurrentMediaTime();
    if (gFrameLogT0 <= 0) gFrameLogT0 = now;
    BOOL hidden = dv ? dv.hidden : YES;
    BOOL paused = KZRecordingPaused();
    BOOL allowed = KZEyeAllowed();
    KZCVLog([NSString stringWithFormat:@"f %6.2f tgt=%.1fx%.1f bd=%.1fx%.1f ps=%.1fx%.1f dog=%@%@%@ %@",
             now - gFrameLogT0, model.width, model.height, cont.bounds.size.width, cont.bounds.size.height,
             pres.width, pres.height, dv ? (hidden ? @"H" : @"S") : @"-",
             paused ? @"P" : @"", allowed ? @"" : @"G",
             tag ?: @""]);
}

static void KZContainerDanceSync(UIView *cont, CGSize passedSize) {
    if (!cont) return;
    // 2.0.27：先看目标尺寸。kzCVSetFrame 在 origCVSetFrame 之前调用本函数，此刻 cont.bounds 还是旧尺寸，
    // 所以必须用传进来的目标尺寸 passedSize（r.size）；没有有效传入（<=1）才退回 cont.bounds。
    // 之前 (void)passedSize 丢掉目标尺寸→切到大岛那一帧仍按旧 193x38 判断“正常”，狗晚一帧才隐藏 = 残影。
    CGSize modelSize = (passedSize.width > 1.0 && passedSize.height > 1.0) ? passedSize : cont.bounds.size;
    KZDanceView *mv = nil;
    for (UIView *s in cont.subviews) {
        if (s.tag == KZ_DANCE_TAG) { mv = (KZDanceView *)s; break; }
    }
    if (!KZIsDanceIslandSize(modelSize)) {
        if (mv && (!mv.hidden || mv.isAnimating)) {
            // 2.0.27：在系统动画块里也要立刻隐藏，不能被一起做成淡出
            [UIView performWithoutAnimation:^{
                mv.hidden = YES;
                [mv stopAnimating];
            }];
        }
        if (KZDiagOn()) KZFrameLog(cont, modelSize, cont.bounds.size, mv, @"tgt-big");
        return;
    }
    // 2.0.14：读容器 presentation layer 的「当前视觉尺寸」——
    // 变形动画中间帧只有 presention 是准的；tick/setFrame 传的 model 尺寸会把狗又拉出岛外。
    CGSize size = modelSize;
    @try {
        CALayer *pl = cont.layer.presentationLayer;
        if (pl) size = pl.bounds.size;
    } @catch (id e) { KZCaught(@"KZDance.xm:KZContainerDanceSync", e); }

    // 配置缓存 0.5s（别在 60fps 的 displaylink 里反复读 CFPreferences）
    static double gPrefAt = 0;
    static BOOL gPrefOn = YES;
    double now = CACurrentMediaTime();
    if (gPrefAt <= 0 || now - gPrefAt > 0.5) {
        gPrefAt = now;
        gPrefOn = KZPrefBool(kKZKeyEnabled, YES) && KZPrefBool(kKZKeyDanceOn, YES);
    }
    // 2.0.15：只在「已经长到最终 193 大小」时才显示（范围收紧），
    // 之前 168 就显示 → 岛还在长，狗的 x 跟着右帽从 150 滑到 174 → 看着像“往右飞奔”。
    BOOL inNormal = KZIsDanceIslandSize(size);
    BOOL ok = inNormal && gPrefOn && KZEyeAllowed() && !KZRecordingPaused();

    KZDanceView *v = mv;
    if (!ok) {
        if (v && (!v.hidden || v.isAnimating)) {
            [UIView performWithoutAnimation:^{ v.hidden = YES; [v stopAnimating]; }];
        }
        if (KZDiagOn()) KZFrameLog(cont, modelSize, size, v, @"notok");
        return;
    }
    NSArray<UIImage *> *frames = KZDanceFrames();
    if (!frames.count) {
        if (v) { [UIView performWithoutAnimation:^{ v.hidden = YES; [v stopAnimating]; }]; }
        if (KZDiagOn()) KZFrameLog(cont, modelSize, size, v, @"noframes");
        return;
    }

    if (!v) {
        v = [[KZDanceView alloc] initWithFrame:CGRectZero];
        v.tag = KZ_DANCE_TAG;
        v.gen = gDanceGen;
        v.userInteractionEnabled = NO;
        v.backgroundColor = [UIColor clearColor];
        v.contentMode = UIViewContentModeScaleAspectFit;
        v.animationImages = frames;
        double per = KZPrefNum(kKZKeyDanceSpeed, 0.10);
        if (per < 0.02) per = 0.02;
        if (per > 0.5) per = 0.5;
        v.animationDuration = frames.count * per;
        v.animationRepeatCount = 0;
        [cont addSubview:v];
        [v startAnimating];
        if (KZDiagOn()) {
            KZCVLog([NSString stringWithFormat:@"cont-dog16 frames=%lu w=%.1f h=%.1f",
                     (unsigned long)frames.count, size.width, size.height]);
        }
    } else if (v.gen != gDanceGen) {
        // 2.0.17：换了跳舞素材（或刚导入）→ 换帧继续跳
        v.gen = gDanceGen;
        v.animationImages = frames;
        double per = KZPrefNum(kKZKeyDanceSpeed, 0.10);
        if (per < 0.02) per = 0.02;
        if (per > 0.5) per = 0.5;
        v.animationDuration = frames.count * per;
        v.animationRepeatCount = 0;
        [v stopAnimating];
        [v startAnimating];
        if (KZDiagOn()) {
            KZCVLog([NSString stringWithFormat:@"cont-dog16 switch frames=%lu", (unsigned long)frames.count]);
        }
    }
    // 2.0.26：跳舞速度滑块实时生效（原来只在新建/换素材时设一次时长）
    double perNow = KZPrefNum(kKZKeyDanceSpeed, 0.10);
    if (perNow < 0.02) perNow = 0.02;
    if (perNow > 0.5) perNow = 0.5;
    NSTimeInterval wantDur = frames.count * perNow;
    if (fabs(v.animationDuration - wantDur) > 0.001) {
        v.animationDuration = wantDur;
        [v stopAnimating];
    }
    CGFloat side = KZDanceSide();
    if (side > size.height - 2.0) side = size.height - 2.0;
    if (side < 6.0) side = 6.0;
    double doffx = KZPrefNum(kKZKeyDanceOffX, 0.0);
    double doffy = KZPrefNum(kKZKeyDanceOffY, 0.0);
    CGFloat cx = size.width - size.height / 2.0 + doffx;   // 右圆帽中心 + 水平微调
    CGRect nf = CGRectMake(cx - side / 2.0, (size.height - side) / 2.0 + doffy, side, side);
    BOOL wasHidden = v.hidden;
    if (!CGRectEqualToRect(v.frame, nf)) v.frame = nf;   // 尺寸没变就不碰 frame（避免每帧触发布局）
    if (wasHidden) {
        [UIView performWithoutAnimation:^{ v.hidden = NO; }];
        [cont bringSubviewToFront:v];
    }
    if (!v.isAnimating) [v startAnimating];
    if (KZDiagOn()) KZFrameLog(cont, modelSize, size, v, @"show");
}
static void KZSweepDance(UIView *v, NSInteger depth) {
    if (!v || depth > 24) return;
    for (UIView *s in [v.subviews copy]) {
        if (s.tag == KZ_DANCE_TAG) { [s removeFromSuperview]; continue; }
        KZSweepDance(s, depth + 1);
    }
}
void KZRemoveAllDance(void) {
    for (UIWindow *w in KZAllWindows()) KZSweepDance(w, 0);
    KZRestoreHiddenContainers();
    gWidePrimary = nil;
}

// 跳舞式核心：直接改灵动岛容器的 frame，把录屏岛拉长（复刻 DynamicIslandDance 的常量）
static double gCVCheckAt = 0;
static BOOL gCVOn = YES;
static BOOL KZStretchEnabled(void) {
    double now = CACurrentMediaTime();
    if (gCVCheckAt <= 0 || now - gCVCheckAt > 0.5) {
        gCVCheckAt = now;
        gCVOn = KZPrefBool(kKZKeyEnabled, YES) && (KZPrefBool(kKZKeyStretchOn, YES) || KZPrefBool(kKZKeyWideMode, NO));
    }
    return gCVOn;
}
static NSInteger KZCountContainers(void) {
    NSInteger n = 0;
    for (UIWindow *w in KZAllWindows()) {
        NSMutableArray *stack = [NSMutableArray arrayWithObject:w];
        NSInteger guard = 0;
        while (stack.count && guard++ < 3000) {
            UIView *v = [stack lastObject]; [stack removeLastObject];
            NSString *cn = NSStringFromClass(v.class);
            if ([cn rangeOfString:@"SBSystemApertureContainerView"].location != NSNotFound) {
                if (CGRectGetWidth(v.bounds) > 1) n++;
            }
            for (UIView *sub in v.subviews) [stack addObject:sub];
        }
    }
    return n;
}

// 2.0.19：容器计数只给诊断日志用，最多 0.5 秒扫一次（不再每帧扫全屏视图树）
static NSInteger gCVCachedCount = 0;
static double gCVCachedAt = 0;
static NSInteger KZCachedContainerCount(void) {
    double now = CACurrentMediaTime();
    if (gCVCachedAt <= 0 || now - gCVCachedAt > 0.5) {
        gCVCachedAt = now;
        gCVCachedCount = KZCountContainers();
    }
    return gCVCachedCount;
}

// 2.0.25：屏宽 0.5 秒刷新一次（方向/窗口变化能跟上；原来 gSW 一辈子只取一次）
static CGFloat gCVScreenW = 0;
static double gCVScreenWAt = 0;
static CGFloat KZCVScreenWidth(void) {
    double now = CACurrentMediaTime();
    if (gCVScreenW > 0 && now - gCVScreenWAt <= 0.5) return gCVScreenW;
    CGFloat w = 0;
    for (UIWindow *win in KZAllWindows()) {
        w = CGRectGetWidth(win.bounds);
        if (w > 0) break;
    }
    if (w <= 0) {
        @try { w = CGRectGetWidth([UIScreen mainScreen].bounds); } @catch (id e) { KZCaught(@"KZDance.xm:KZCVScreenWidth", e); }
    }
    if (w > 0) { gCVScreenW = w; gCVScreenWAt = now; }
    return gCVScreenW > 0 ? gCVScreenW : 393.0;
}

// 2.1.4：连体模式 + 录屏 + 音乐：系统会把岛拆成两个分离的小岛（c=4；宽约 128.7 / 36.7）。
// 做法：把当前这个录屏容器直接拉成整条 wideLen 居中；其余小岛容器暂时藏起来，视觉上合成一条。
static NSHashTable *gWideHidden = nil;
static void KZHideOtherContainers(UIView *keep) {
    if (!gWideHidden) gWideHidden = [NSHashTable weakObjectsHashTable];
    NSInteger hid = 0;
    for (UIWindow *w in KZAllWindows()) {
        NSMutableArray *stack = [NSMutableArray arrayWithObject:w];
        NSInteger guard = 0;
        while (stack.count && guard++ < 3000) {
            UIView *v = [stack lastObject]; [stack removeLastObject];
            NSString *cn = NSStringFromClass(v.class);
            if ([cn rangeOfString:@"SBSystemApertureContainerView"].location != NSNotFound) {
                if (v != keep && v.window && !v.hidden && CGRectGetWidth(v.bounds) > 1.0
                    && ![v isDescendantOfView:keep] && ![keep isDescendantOfView:v]) {
                    v.hidden = YES;
                    [gWideHidden addObject:v];
                    hid++;
                }
            }
            for (UIView *sub in v.subviews) [stack addObject:sub];
        }
    }
    if (hid && KZDiagOn()) KZCVLog([NSString stringWithFormat:@"merge hide=%ld", (long)hid]);
}
static void KZRestoreHiddenContainers(void) {
    if (!gWideHidden) return;
    for (UIView *v in [gWideHidden allObjects]) { if (v) v.hidden = NO; }
    [gWideHidden removeAllObjects];
}
// 2.1.5：连体模式只认一个「主容器」。录屏 + 音乐时系统会给两个容器（38 圆 / 139 胶囊），
// 2.1.4 两个都被拉成 200 并互相隐藏（日志里出现两次 toWideMerge / merge hide=2），
// 结果两个容器都带着狗 → 右边会多出一个素材。现在只留主容器拉长+放狗，其它容器只藏不放。
// 2.2.1：看这个容器里有没有我们的写轮眼（分离时写轮眼在小圆容器里）
static BOOL KZContainerHasEye(UIView *v) {
    if (!v) return NO;
    NSMutableArray *stack = [NSMutableArray arrayWithObject:v];
    NSInteger guard = 0;
    while (stack.count && guard++ < 3000) {
        UIView *x = [stack lastObject]; [stack removeLastObject];
        if (x.tag == KZ_EYE_TAG) return YES;
        for (UIView *s in x.subviews) [stack addObject:s];
    }
    return NO;
}

static void KZHideContainer(UIView *v) {
    if (!v) return;
    if (!gWideHidden) gWideHidden = [NSHashTable weakObjectsHashTable];
    if (!v.hidden) v.hidden = YES;
    [gWideHidden addObject:v];
}

void (*origCVSetFrame)(id, SEL, CGRect);
void kzCVSetFrame(id self, SEL _cmd, CGRect r) {
    @try {
        NSString *aid = nil;
        @try { aid = [self accessibilityIdentifier]; } @catch (id e) { KZCaught(@"KZDance.xm:kzCVSetFrame", e); }
        if ([aid isKindOfClass:[NSString class]] && aid.length > 0) {
            NSString *low = aid.lowercaseString;
            if ([low containsString:@"screenrecording"]) {
                gCVContainer = self;
                if (KZStretchEnabled()) {
                    CGFloat ow = r.size.width, ox = r.origin.x, oh = r.size.height;
                    NSString *act = @"none";
                    // 2.0.4：只保留「宽 170~215 → 193 居中」这一条（小宽度分支会粘住已删）
                    BOOL wide = KZWideMode();
                    if (wide && gWidePrimary && gWidePrimary.window == nil) gWidePrimary = nil;
                    BOOL otherThanPrimary = (wide && gWidePrimary && gWidePrimary != self);
                    if (!wide) gWidePrimary = nil;
                    if (ow >= 170.0 && ow <= 215.0 && !otherThanPrimary) {
                        if (wide) {
                            // 2.2.1 连体模式：完全不改帧（不改宽、也不改 x）——之前改 x 会让系统一直重排、左眼被压成 0 宽
                            gWidePrimary = self;
                            act = @"to193wide";
                            KZHideOtherContainers(self);
                        } else {
                            CGFloat sw = KZCVScreenWidth();
                            r.size.width = 193.0;
                            act = @"to193";
                            if (r.origin.x != sw / 2.0 - r.size.width / 2.0) r.origin.x = sw / 2.0 - r.size.width / 2.0;
                        }
                    } else if (wide && ow > 1.0 && ow <= 160.0) {
                        // 2.2.1 连体模式 + 音乐（分离态 c=4：38 圆 + 128.7 音乐胶囊）
                        // 写轮眼在哪个容器里就保留哪个、藏掉其它（2.2.0 把带眼睛的 38 圆藏了 → 独立岛没素材）
                        if (KZContainerHasEye(self)) {
                            gWidePrimary = self;
                            KZHideOtherContainers(self);
                            act = @"smallEye";
                        } else {
                            KZHideContainer(self);
                            act = @"hideOther";
                        }
                    } else if (otherThanPrimary) {
                        // 非主容器：不拉长、不放狗，只藏起来
                        KZHideContainer(self);
                        act = @"hideOther";
                    }
                    NSString *tail = aid.length > 46 ? [aid substringFromIndex:aid.length - 46] : aid;
                    if (KZDiagOn()) {
                        KZCVLog([NSString stringWithFormat:@"v" KZ_VER " w=%.1f x=%.1f h=%.1f c=%ld %@ | %@",
                                 ow, ox, oh, (long)KZCachedContainerCount(), act, tail]);
                    }
                }
                // 容器级跳舞同步（每次 setFrame 都跟手，变形时不会跑出岛）
                // 2.1.5：连体模式下只有主容器放狗（否则两个容器各放一只 → 右边多出一个素材）
                BOOL skipDance = (KZWideMode() && gWidePrimary && gWidePrimary != self);
                if (!skipDance) KZContainerDanceSync(self, r.size);
            }
        }
    } @catch (id e) { KZCaught(@"KZDance.xm:kzCVSetFrame", e); }
    origCVSetFrame(self, _cmd, r);
}

// 2.0.23：给 Tweak.xm 的 tick 用（原来直接访问 gCVContainer）
void KZDanceTickSync(void) {
    if (!gCVContainer) return;
    UIView *cont = gCVContainer;
    if (cont.window) KZContainerDanceSync(cont, cont.bounds.size);
}

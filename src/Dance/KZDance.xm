#import "../Common/KZTweakCommon.h"
#import <ImageIO/ImageIO.h>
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

// 2.9.11：解码时直接按「实际显示尺寸」出图（最大 46pt，3 倍屏约 138px）。
// 原来每帧都解 256px：200 帧约 52MB；现在约 15MB，解码也更快。
// 用 ImageIO 的缩略图解码，不先解全尺寸再缩，少一次大内存峰值。
static NSUInteger KZDancePixelCap(void) {
    static NSUInteger cap = 0;
    if (cap) return cap;
    CGFloat scale = 3.0;
    @try { CGFloat s = [UIScreen mainScreen].scale; if (s > 0.5) scale = s; } @catch (id e) { }
    double px = 46.0 * scale;
    if (px < 96) px = 96;
    if (px > 256) px = 256;
    cap = (NSUInteger)ceil(px);
    return cap;
}

static UIImage *KZDanceDecodeFrame(NSString *path) {
    UIImage *img = nil;
    @autoreleasepool {
        CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
        if (src) {
            NSDictionary *opts = @{ (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                                    (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
                                    (id)kCGImageSourceThumbnailMaxPixelSize: @(KZDancePixelCap()) };
            CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
            if (cg) { img = [UIImage imageWithCGImage:cg]; CGImageRelease(cg); }
            CFRelease(src);
        }
        if (!img) img = [UIImage imageWithContentsOfFile:path];   // 兜底：ImageIO 不认的图
    }
    return img;
}

static NSArray<UIImage *> *KZDanceFramesFromDir(NSString *dir) {
    if (!dir) return nil;
    NSMutableArray *arr = [NSMutableArray array];
    for (NSInteger i = 1; i <= 200; i++) {
        NSString *f = [dir stringByAppendingPathComponent:
                       [NSString stringWithFormat:@"replay%ld.png", (long)i]];
        UIImage *img = KZDanceDecodeFrame(f);
        if (!img) {
            if (arr.count > 0) break;
            continue;
        }
        [arr addObject:img];
    }
    return arr.count ? arr : nil;
}

// 帧缓存：素材真的换了才重读；读盘和解码全在后台线程，主线程一帧都不等
static NSArray<UIImage *> *gDanceFrames = nil;
static NSString *gDanceLoadedKey = nil;
static BOOL gDanceDirty = YES;
static NSUInteger gDanceGen = 1;
static BOOL gDanceLoading = NO;
static NSUInteger gDanceLoadSerial = 0;   // 换素材/释放缓存时 +1，用来丢弃过期结果

static NSString *KZDanceMaterialKey(void) {
    NSString *name = KZDanceSelName();
    NSString *root = KZPrefStr(kKZKeyDanceRoot);
    return [NSString stringWithFormat:@"%@|%@", name, [root isKindOfClass:[NSString class]] ? root : @""];
}

void KZInvalidateDanceFrames(void) { gDanceDirty = YES; }

// 2.9.11：调大小/速度/位置不算素材变更，不触发重读（以前每次通知都整套重读）
void KZInvalidateDanceFramesIfMaterialChanged(void) {
    if (gDanceLoading) return;
    if (![KZDanceMaterialKey() isEqualToString:gDanceLoadedKey ?: @""]) gDanceDirty = YES;
}

// 2.0.25 / 2.9.11：录屏结束、总开关关闭时真正放掉帧缓存；正在读的那批结果直接作废
void KZReleaseDanceFrames(void) {
    gDanceLoadSerial++;
    gDanceLoading = NO;
    gDanceFrames = nil;
    gDanceLoadedKey = nil;
    gDanceDirty = YES;
}

static void KZDanceStartLoad(void) {
    if (gDanceLoading) return;
    NSString *name = KZDanceSelName();
    NSString *key = KZDanceMaterialKey();
    NSString *dir = KZDanceDirForSet(name);
    NSString *fallback = [name isEqualToString:@"小狗跳舞"] ? nil : KZDanceBuiltinDir();
    gDanceLoading = YES;
    gDanceDirty = NO;
    NSUInteger serial = ++gDanceLoadSerial;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *f = KZDanceFramesFromDir(dir);
        if (!f.count && fallback) f = KZDanceFramesFromDir(fallback);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (serial != gDanceLoadSerial) return;   // 期间释放过 / 又换了素材
            gDanceLoading = NO;
            gDanceFrames = f.count ? f : nil;
            gDanceLoadedKey = key;
            gDanceGen++;                              // 让已存在的动画视图换帧
        });
    });
}

// 主线程调用：录屏开始时提前备帧（此刻还在 2.8 秒倒计时保护里，读完就用得上）
void KZDancePreload(void) {
    if (!gDanceDirty || gDanceLoading) return;
    KZDanceStartLoad();
}

static NSArray<UIImage *> *KZDanceFrames(void) {
    if (gDanceDirty && !gDanceLoading) KZDanceStartLoad();   // 首次显示兜底：异步读，绝不阻塞主线程
    return gDanceFrames;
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
    if (!KZIsNormalIslandSize(modelSize)) {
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
    BOOL inNormal = KZIsNormalIslandSize(size);
    BOOL ok = inNormal && gPrefOn && KZEyeAllowed() && !KZRecordingPaused();

    KZDanceView *v = mv;
    if (!ok) {
        if (v) {
            if (!KZEyeAllowed() || !gPrefOn) {
                // 2.9.12：根本没在录屏（或跳舞开关关了）→ 直接摘掉，别留个隐藏视图在容器里，
                // 系统把容器复用到实时活动时它会重新露出半截。
                [v removeFromSuperview];
            } else if (!v.hidden || v.isAnimating) {
                [UIView performWithoutAnimation:^{ v.hidden = YES; [v stopAnimating]; }];
            }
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
}

// 跳舞式核心：直接改灵动岛容器的 frame，把录屏岛拉长（复刻 DynamicIslandDance 的常量）
static double gCVCheckAt = 0;
static BOOL gCVOn = YES;
static BOOL KZStretchEnabled(void) {
    double now = CACurrentMediaTime();
    if (gCVCheckAt <= 0 || now - gCVCheckAt > 0.5) {
        gCVCheckAt = now;
        gCVOn = KZPrefBool(kKZKeyEnabled, YES) && KZPrefBool(kKZKeyStretchOn, YES);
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
                    if (ow >= 170.0 && ow <= 215.0) {
                        CGFloat sw = KZCVScreenWidth();
                        r.size.width = 193.0;
                        r.origin.x = sw / 2.0 - r.size.width / 2.0;
                        act = @"to193";
                    }
                    NSString *tail = aid.length > 46 ? [aid substringFromIndex:aid.length - 46] : aid;
                    if (KZDiagOn()) {
                        KZCVLog([NSString stringWithFormat:@"v" KZ_VER " w=%.1f x=%.1f h=%.1f c=%ld %@ | %@",
                                 ow, ox, oh, (long)KZCachedContainerCount(), act, tail]);
                    }
                }
                // 容器级跳舞同步（每次 setFrame 都跟手，变形时不会跑出岛）
                KZContainerDanceSync(self, r.size);
            } else if (!gDanceLink) {
                // 2.9.12：这个容器不是录屏用的，当前也没在录屏（逐帧同步没跑）——
                // 把上次录屏可能残留的跳舞视图清掉，免得实时活动让岛变形时闪一下。
                UIView *cv = (UIView *)self;      // hook 的 self 是 id，取属性要先转成 UIView
                for (UIView *s in [cv.subviews copy]) {
                    if (s.tag == KZ_DANCE_TAG) [s removeFromSuperview];
                }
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

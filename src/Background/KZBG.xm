#import "../Common/KZTweakCommon.h"
#import "KZBGAPI.h"
#import <ImageIO/ImageIO.h>
#import <AVFoundation/AVFoundation.h>
#import <AVFoundation/AVAudioSession.h>

// ============================================================================
// KZSA 岛背景（bg）2.7.5 —— 照「漂流岛 DriftIsland」的做法重写
// ----------------------------------------------------------------------------
// 借鉴（并在源码里写明）：漂流岛 DriftIsland v3.2.90，作者 独白
//   GitHub: abgg332/driftisland-pub
// 我们采用了它下面这几个关键做法（细节对应的行号见 README）：
//   1. 素材层用 insertSubview:atIndex:0 垫到「岛容器」最底层，系统图标文字照常画在上面
//   2. **每个岛容器各挂一个自己的素材层**，层自带 CADisplayLink，
//      每帧把 frame 对齐到宿主的 presentationLayer.bounds（外扩 2pt），
//      cornerRadius 跟着宿主 —— 岛变形动画期间也跟手
//   3. 视频层 +layerClass 返回 AVPlayerLayer；AVQueuePlayer + AVPlayerLooper 循环，
//      muted；audio session 只设 Ambient+MixWithOthers、绝不 setActive
//   4. 摘掉系统铺在岛底的 _SBGainMapView（HDR 增益图，黑色遮挡黑块），视频才露得出来
//   5. 几何静止时 displaylink 降到 30fps 省电
// 不再用「一个全局层在岛之间搬来搬去」（2.7.0~2.7.4 的做法，也是卡顿根源）。
// ============================================================================

#define KZ_BG_TAG 0x4B60

static NSString *gBgDiagLast = nil;

#pragma mark - 诊断

void KZBGDiag(NSString *line) {
    if (!KZDiagOn() || !line.length) return;
    if (gBgDiagLast && [gBgDiagLast isEqualToString:line]) return;
    gBgDiagLast = line;
    KZCVLog(line);
}

#pragma mark - 素材路径（缓存 0.5s：这个函数以前被 displaylink 每帧调到）

static NSString *KZBGRoot(void) {
    NSArray *cands = @[ @"/var/mobile/DynamicIsland/bg",
                        @"/var/jb/var/mobile/DynamicIsland/bg" ];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *p in cands) {
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:p isDirectory:&isDir] && isDir) return p;
    }
    return nil;
}

static NSString *gBgPathCache = nil;
static double gBgPathAt = 0;

static NSString *KZBGPath(void) {
    double nowP = CACurrentMediaTime();
    if (gBgPathAt > 0 && nowP - gBgPathAt < 0.5) return gBgPathCache;
    NSString *name = KZPrefStr(kKZKeyBGSet);
    NSString *p = nil;
    if ([name isKindOfClass:[NSString class]] && name.length) {
        NSString *root = KZBGRoot();
        if (root) {
            NSString *cand = [root stringByAppendingPathComponent:name];
            if ([[NSFileManager defaultManager] fileExistsAtPath:cand]) p = cand;
        }
    }
    gBgPathCache = p;
    gBgPathAt = nowP;
    return p;
}

static BOOL KZBGIsVideo(NSString *p) {
    NSString *e = p.pathExtension.lowercaseString;
    return [e isEqualToString:@"mp4"] || [e isEqualToString:@"mov"] || [e isEqualToString:@"m4v"];
}

#pragma mark - GIF 拆帧

static NSArray<UIImage *> *KZBGGifFrames(NSString *path, double *outDur) {
    NSMutableArray<UIImage *> *arr = [NSMutableArray array];
    double total = 0;
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!src) return nil;
    size_t n = CGImageSourceGetCount(src);
    if (n > 300) n = 300;
    for (size_t i = 0; i < n; i++) {
        @autoreleasepool {
            CGImageRef cg = CGImageSourceCreateImageAtIndex(src, i, NULL);
            if (cg) {
                UIImage *img = [UIImage imageWithCGImage:cg];
                CGImageRelease(cg);
                if (img) [arr addObject:img];
            }
            double d = 0.08;
            CFDictionaryRef props = CGImageSourceCopyPropertiesAtIndex(src, i, NULL);
            if (props) {
                CFDictionaryRef gd = (CFDictionaryRef)CFDictionaryGetValue(props, kCGImagePropertyGIFDictionary);
                if (gd) {
                    CFNumberRef num = (CFNumberRef)CFDictionaryGetValue(gd, kCGImagePropertyGIFUnclampedDelayTime);
                    if (!num) num = (CFNumberRef)CFDictionaryGetValue(gd, kCGImagePropertyGIFDelayTime);
                    if (num) {
                        double v = 0;
                        CFNumberGetValue(num, kCFNumberDoubleType, &v);
                        if (v > 0.01) d = v;
                    }
                }
                CFRelease(props);
            }
            total += d;
        }
    }
    CFRelease(src);
    if (outDur) *outDur = total;
    return arr.count ? arr : nil;
}

#pragma mark - 音频会话（DriftIsland 踩过的坑：只设类别，绝不 setActive）

static void KZBGSetupAudioSession(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        @try {
            [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryAmbient
                                             withOptions:AVAudioSessionCategoryOptionMixWithOthers
                                                   error:NULL];
        } @catch (id e) { }
    });
}

#pragma mark - 媒体（全局一份：一个播放器 / 一份 GIF 帧，多个层共用）

static AVQueuePlayer *gBgPlayer = nil;
static AVPlayerLooper *gBgLooper = nil;
static NSArray<UIImage *> *gBgFrames = nil;
static double gBgFrameDur = 0.08;
static NSString *gBgLoadedPath = nil;

static void KZBGTearDownMedia(void) {
    if (gBgPlayer) { [gBgPlayer pause]; [gBgPlayer removeAllItems]; gBgPlayer = nil; }
    gBgLooper = nil;
    gBgFrames = nil;
    gBgLoadedPath = nil;
}

// 【照抄 DriftIsland】DIVideoView -loadVideo:
// 用 AVMutableComposition 只保留视频轨（剔除音轨）。
// 原因（它的注释原文）：muted=YES 但音轨仍存在, AVPlayer 播放时会在 SpringBoard
// 激活音频会话 → 打开视频/音乐类 app 会提示「有其他软件使用音频, 自动暂停播放」。
// 无音轨 → 播放器完全不碰音频管道, 不激活任何会话, 顺带省掉音频解码 CPU。
static AVPlayerItem *KZBGVideoItemForPath(NSString *path) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path]
                                            options:@{AVURLAssetPreferPreciseDurationAndTimingKey: @YES}];
    AVPlayerItem *item = nil;
    @try {
        AVAssetTrack *vt = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
        if (vt) {
            AVMutableComposition *comp = [AVMutableComposition composition];
            AVMutableCompositionTrack *cv = (AVMutableCompositionTrack *)
                [comp addMutableTrackWithMediaType:AVMediaTypeVideo
                                    preferredTrackID:kCMPersistentTrackID_Invalid];
            if ([cv insertTimeRange:CMTimeRangeMake(kCMTimeZero, asset.duration)
                            ofTrack:vt atTime:kCMTimeZero error:NULL]) {
                item = [AVPlayerItem playerItemWithAsset:comp];
                KZBGDiag(@"bg video: 已剥音轨(纯视频)");
            }
        }
    } @catch (NSException *e) { item = nil; }
    if (!item) item = [AVPlayerItem playerItemWithURL:[NSURL fileURLWithPath:path]];
    return item;
}

static BOOL KZBGLoadMedia(NSString *path) {
    if (!path.length) return NO;
    if (gBgLoadedPath && [gBgLoadedPath isEqualToString:path] && (gBgPlayer || gBgFrames)) return YES;
    KZBGTearDownMedia();
    gBgLoadedPath = path;
    if (KZBGIsVideo(path)) {
        @try {
            KZBGSetupAudioSession();
            AVPlayerItem *item = KZBGVideoItemForPath(path);
            AVQueuePlayer *p = [AVQueuePlayer queuePlayerWithItems:@[]];
            p.muted = YES;
            p.actionAtItemEnd = AVPlayerActionAtItemEndNone;
            if ([p respondsToSelector:@selector(setPreventsDisplaySleepDuringVideoPlayback:)])
                p.preventsDisplaySleepDuringVideoPlayback = NO;
            gBgPlayer = p;
            gBgLooper = [AVPlayerLooper playerLooperWithPlayer:p templateItem:item];
            if (gBgLooper) {
                // 照 DriftIsland：起播 + 下一轮 runloop 再补一次（防切素材后偶发暂停）
                [p play];
                __weak AVQueuePlayer *wp = p;
                dispatch_async(dispatch_get_main_queue(), ^{
                    AVQueuePlayer *pp = wp;
                    if (pp && pp.rate == 0.0f) [pp play];
                });
            }
        } @catch (id e) { KZCaught(@"KZBG.xm:video", e); }
        if (!gBgPlayer) { gBgLoadedPath = nil; return NO; }
        return YES;
    }
    double dur = 0;
    gBgFrames = KZBGGifFrames(path, &dur);
    if (gBgFrames.count > 0) gBgFrameDur = dur / (double)gBgFrames.count;
    if (gBgFrameDur < 0.02) gBgFrameDur = 0.02;
    if (gBgFrameDur > 0.5) gBgFrameDur = 0.5;
    if (!gBgFrames.count) { gBgLoadedPath = nil; return NO; }
    return YES;
}

#pragma mark - 每宿主一个素材层（自带 displaylink 逐帧贴合宿主）

@interface KZBGVideoView : UIView
@end
@implementation KZBGVideoView
+ (Class)layerClass { return [AVPlayerLayer class]; }
@end

static NSMapTable *gBgViews = nil;      // host(weak) -> view(strong)
static CADisplayLink *gBgLink = nil;
static id gBgLinkTarget = nil;
static NSInteger gBgIdleFrames = 0;
static NSInteger gBgStallFrames = 0;

static void KZBGGeometryFor(UIView *host, UIView *view) {
    if (!host || !view || view.superview != host) return;
    CALayer *pl = host.layer.presentationLayer ?: host.layer;
    CGRect b = pl ? pl.bounds : host.bounds;
    if (b.size.width < 2 || b.size.height < 2) return;

    // 2.8.4：严格等于宿主 bounds（原来外扩 2pt 是为了盖取整缝隙，
    // 但那需要宿主裁剪才不露边，而裁宿主会把岛剪凹。取整缝隙用圆角对齐即可）
    CGRect f = b;

    double sc = KZPrefNum(kKZKeyBGScale, 1.0);
    if (sc < 0.3) sc = 0.3;
    if (sc > 3.0) sc = 3.0;
    if (sc != 1.0) {
        CGFloat cxm = CGRectGetMidX(f), cym = CGRectGetMidY(f);
        CGFloat w = f.size.width * (CGFloat)sc, h = f.size.height * (CGFloat)sc;
        f = CGRectMake(cxm - w / 2.0, cym - h / 2.0, w, h);
    }
    CGFloat ox = (CGFloat)KZPrefNum(kKZKeyBGOffX, 0.0);
    CGFloat oy = (CGFloat)KZPrefNum(kKZKeyBGOffY, 0.0);
    if (ox != 0.0 || oy != 0.0) f = CGRectOffset(f, ox, oy);

    if (!CGRectEqualToRect(view.frame, f)) {
        view.frame = f;
        gBgIdleFrames = 0;
        if (gBgLink && gBgLink.preferredFramesPerSecond != 60) gBgLink.preferredFramesPerSecond = 60;
    } else if (++gBgIdleFrames > 60 && gBgLink && gBgLink.preferredFramesPerSecond != 30) {
        gBgLink.preferredFramesPerSecond = 30;   // 几何静止约 1 秒 → 降到 30fps 省电
    }
    CGFloat rad = (pl && pl.cornerRadius > 0.5) ? pl.cornerRadius : (b.size.height / 2.0);
    if (view.layer.cornerRadius != rad) view.layer.cornerRadius = rad;
}

@interface KZBGLinkTarget : NSObject
@end
@implementation KZBGLinkTarget
- (void)tick:(CADisplayLink *)link {
    @try {
        if (!gBgViews || gBgViews.count == 0) { link.paused = YES; return; }
        NSArray *hosts = [[gBgViews keyEnumerator] allObjects];
        for (UIView *host in hosts) {
            UIView *v = [gBgViews objectForKey:host];
            if (!v) { [gBgViews removeObjectForKey:host]; continue; }
            if (host.window == nil) { [v removeFromSuperview]; [gBgViews removeObjectForKey:host]; continue; }
            KZBGGeometryFor(host, v);
        }
        // 【照抄 DriftIsland】播放器看门狗：连续约 2 秒起不来 → 重新起播 / 重载
        if (gBgPlayer && gBgViews.count > 0) {
            if (gBgPlayer.timeControlStatus == AVPlayerTimeControlStatusPlaying) {
                gBgStallFrames = 0;
            } else if (++gBgStallFrames > 120) {
                gBgStallFrames = 0;
                [gBgPlayer play];
                KZBGDiag(@"bg player stalled -> replay");
            }
        }
    } @catch (id e) { KZCaught(@"KZBG.xm:tick", e); }
}
@end

static void KZBGEnsureLink(void) {
    if (gBgLink) return;
    gBgLinkTarget = [KZBGLinkTarget new];
    gBgLink = [CADisplayLink displayLinkWithTarget:gBgLinkTarget selector:@selector(tick:)];
    gBgLink.preferredFramesPerSecond = 60;
    [gBgLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

static void KZBGStopLink(void) {
    if (gBgLink) { [gBgLink invalidate]; gBgLink = nil; }
    gBgLinkTarget = nil;
    gBgIdleFrames = 0;
}

static UIView *KZBGViewFor(UIView *host) {
    if (!gBgViews) gBgViews = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality
                                                  valueOptions:NSPointerFunctionsStrongMemory];
    UIView *v = [gBgViews objectForKey:host];
    if (v) return v;

    NSString *path = KZBGPath();
    if (!path.length) return nil;
    BOOL isVideo = KZBGIsVideo(path);

    if (isVideo) {
        KZBGVideoView *vv = [[KZBGVideoView alloc] initWithFrame:host.bounds];
        vv.tag = KZ_BG_TAG;
        vv.userInteractionEnabled = NO;
        vv.backgroundColor = [UIColor clearColor];
        vv.clipsToBounds = YES;
        ((AVPlayerLayer *)vv.layer).videoGravity = AVLayerVideoGravityResizeAspectFill;
        ((AVPlayerLayer *)vv.layer).player = gBgPlayer;
        v = vv;
    } else {
        UIImageView *iv = [[UIImageView alloc] initWithFrame:host.bounds];
        iv.tag = KZ_BG_TAG;
        iv.userInteractionEnabled = NO;
        iv.backgroundColor = [UIColor clearColor];
        iv.contentMode = UIViewContentModeScaleAspectFill;
        iv.clipsToBounds = YES;
        iv.animationImages = gBgFrames;
        iv.animationDuration = gBgFrameDur * (double)gBgFrames.count;
        iv.animationRepeatCount = 0;
        v = iv;
    }
    [gBgViews setObject:v forKey:host];
    return v;
}

static void KZBGAttach(UIView *host) {
    if (!host) return;
    UIView *v = KZBGViewFor(host);
    if (!v) return;
    if (v.superview != host) {
        [v removeFromSuperview];
        [host insertSubview:v atIndex:0];   // 最底层：系统图标文字在上面
        // 【2.8.4 修复】绝对不能改宿主的 clipsToBounds：
        // 系统岛容器里有超出 bounds 的层（黑色胶囊底就靠它画），一裁就变成上下凹口的怪形状。
        // 我们的层现在严格等于宿主 bounds（见 KZBGGeometryFor），所以也不需要宿主来裁。
        gBgIdleFrames = 0;
    } else if (host.subviews.firstObject != v) {
        [host sendSubviewToBack:v];
    }
    v.hidden = NO;
    if ([v isKindOfClass:UIImageView.class]) {
        UIImageView *iv = (UIImageView *)v;
        if (!iv.isAnimating) [iv startAnimating];
    } else if (gBgPlayer && gBgPlayer.rate == 0.0) {
        [gBgPlayer play];
    }
    KZBGEnsureLink();
    if (gBgLink && gBgLink.paused) gBgLink.paused = NO;
    KZBGGeometryFor(host, v);
}

static void KZBGDetachAll(void) {
    if (gBgViews) {
        for (UIView *host in [[gBgViews keyEnumerator] allObjects]) {
            UIView *v = [gBgViews objectForKey:host];
            if (v) [v removeFromSuperview];
        }
        [gBgViews removeAllObjects];
    }
    if (gBgPlayer) [gBgPlayer pause];
    KZBGStopLink();
}

void KZBGRemoveAll(void) {
    KZBGDetachAll();
    KZBGTearDownMedia();
    for (UIWindow *w in KZAllWindows()) {
        NSMutableArray *stack = [NSMutableArray arrayWithObject:w];
        NSInteger guard = 0;
        while (stack.count && guard++ < 4000) {
            UIView *v = [stack lastObject]; [stack removeLastObject];
            for (UIView *s in [v.subviews copy]) {
                if (s.tag == KZ_BG_TAG) { [s removeFromSuperview]; continue; }
                [stack addObject:s];
            }
        }
    }
    KZBGDiag(@"bg removed all");
}

void KZBGInvalidate(void) {
    // 改了设置：清路径缓存；只有「素材真的换了」才销毁重来（否则拖滑块会反复重启播放器）=
    gBgPathAt = 0;
    gBgPathCache = nil;
    NSString *nowPath = KZBGPath();
    if (!nowPath || !gBgLoadedPath || ![nowPath isEqualToString:gBgLoadedPath]) {
        KZBGDetachAll();
        KZBGTearDownMedia();
    }
}

#pragma mark - 藏黑色增益图（_SBGainMapView）

@interface KZBGainRec : NSObject
@property (nonatomic, strong) UIView *view;
@property (nonatomic, weak) UIView *parent;
@property (nonatomic, assign) NSUInteger index;
@end
@implementation KZBGainRec
@end

static NSMutableArray<KZBGainRec *> *gGainRemoved(void) {
    static NSMutableArray *a; static dispatch_once_t once;
    dispatch_once(&once, ^{ a = [NSMutableArray array]; });
    return a;
}
static BOOL gGainBusy = NO;
static BOOL gGainWantHide = NO;

static BOOL KZBGIsGainView(UIView *v) {
    return v && [NSStringFromClass(object_getClass(v)) isEqualToString:@"_SBGainMapView"];
}
static BOOL KZBGInAperture(UIView *v) {
    for (UIView *p = v; p; p = p.superview) {
        NSString *cn = NSStringFromClass(p.class);
        if ([cn containsString:@"SystemAperture"]) return YES;
        if ([p isKindOfClass:UIWindow.class]) break;
    }
    return NO;
}

static void KZBGainRestoreAll(void) {
    if (gGainBusy || ![NSThread isMainThread]) return;
    gGainBusy = YES;
    NSArray<KZBGainRec *> *list = [gGainRemoved() copy];
    for (KZBGainRec *r in list) {
        @try {
            UIView *v = r.view, *parent = r.parent;
            if (v && parent && !v.superview) {
                NSUInteger idx = MIN(r.index, parent.subviews.count);
                [parent insertSubview:v atIndex:idx];
            }
        } @catch (id e) { }
    }
    [gGainRemoved() removeAllObjects];
    gGainBusy = NO;
    KZBGDiag(@"gain restored");
}

// wantHide：开关状态（摘了就一直保持，直到关掉——避免「摘/还」来回抖）
static void KZBGainSweep(BOOL wantHide) {
    if (![NSThread isMainThread] || gGainBusy) return;
    if (wantHide != gGainWantHide) {
        gGainWantHide = wantHide;
        if (!wantHide) {
            if (gGainRemoved().count) KZBGainRestoreAll();
            return;
        }
    }
    if (!wantHide) return;
    BOOL any = NO;
    for (UIWindow *w in KZAllWindows()) {
        NSMutableArray *stack = [NSMutableArray arrayWithObject:w];
        NSInteger guard = 0;
        while (stack.count && guard++ < 4000) {
            UIView *v = [stack lastObject]; [stack removeLastObject];
            if (KZBGIsGainView(v) && KZBGInAperture(v)) {
                BOOL known = NO;
                for (KZBGainRec *r in gGainRemoved()) if (r.view == v) { known = YES; break; }
                if (!known) {
                    UIView *parent = v.superview;
                    if (parent && v.window) {
                        NSUInteger idx = [parent.subviews indexOfObjectIdenticalTo:v];
                        if (idx != NSNotFound) {
                            KZBGainRec *r = [KZBGainRec new];
                            r.view = v; r.parent = parent; r.index = idx;
                            [gGainRemoved() addObject:r];
                            gGainBusy = YES;
                            @try { [v removeFromSuperview]; } @finally { gGainBusy = NO; }
                            any = YES;
                        }
                    }
                }
            }
            for (UIView *s in v.subviews) [stack addObject:s];
        }
    }
    if (any) KZBGDiag([NSString stringWithFormat:@"gain hidden n=%lu", (unsigned long)gGainRemoved().count]);
}

static IMP gOrigGainLayout = NULL;
static void KZBGainLayout(id self, SEL _cmd) {
    if (gOrigGainLayout) ((void (*)(id, SEL))gOrigGainLayout)(self, _cmd);
    if (gGainBusy || ![NSThread isMainThread]) return;
    if (!KZPrefBool(kKZKeyEnabled, YES) || !KZPrefBool(kKZKeyBGOn, NO)) return;
    UIView *v = (UIView *)self;
    if (![v isKindOfClass:UIView.class] || !v.window) return;
    if (!KZBGInAperture(v)) return;
    for (KZBGainRec *r in gGainRemoved()) if (r.view == v) return;
    if (gGainRemoved().count >= 12) return;
    UIView *parent = v.superview;
    if (!parent) return;
    NSUInteger idx = [parent.subviews indexOfObjectIdenticalTo:v];
    if (idx == NSNotFound) return;
    KZBGainRec *r = [KZBGainRec new];
    r.view = v; r.parent = parent; r.index = idx;
    [gGainRemoved() addObject:r];
    gGainBusy = YES;
    @try { [v removeFromSuperview]; } @finally { gGainBusy = NO; }
    KZBGDiag(@"gain hook removed");
}

void KZBGInstallGainHook(void) {
    if (gOrigGainLayout) return;
    Class c = NSClassFromString(@"_SBGainMapView");
    if (!c || ![c isSubclassOfClass:UIView.class]) return;
    SEL sel = @selector(layoutSubviews);
    Method m = class_getInstanceMethod(c, sel);
    if (!m) return;
    const char *enc = method_getTypeEncoding(m);
    if (!enc || enc[0] != 'v' || method_getNumberOfArguments(m) != 2) return;
    Method local = NULL;
    unsigned int cnt = 0;
    Method *list = class_copyMethodList(c, &cnt);
    for (unsigned int i = 0; i < cnt; i++) if (sel_isEqual(method_getName(list[i]), sel)) { local = list[i]; break; }
    free(list);
    if (!local) {
        class_addMethod(c, sel, method_getImplementation(m), enc);
        list = class_copyMethodList(c, &cnt);
        for (unsigned int i = 0; i < cnt; i++) if (sel_isEqual(method_getName(list[i]), sel)) { local = list[i]; break; }
        free(list);
    }
    if (!local) return;
    gOrigGainLayout = method_getImplementation(local);
    method_setImplementation(local, (IMP)KZBGainLayout);
    KZBGDiag(@"gain hook installed");
}

#pragma mark - 扫岛（缓存 0.35s）

static NSArray<UIView *> *KZBGIslandViews(void) {
    static NSArray<UIView *> *cached = nil;
    static double cachedAt = 0;
    double nowT = CACurrentMediaTime();
    if (cached && nowT - cachedAt < 0.35 && nowT >= cachedAt) return cached;
    NSMutableArray<UIView *> *all = [NSMutableArray array];
    for (UIWindow *w in KZAllWindows()) {
        NSMutableArray *stack = [NSMutableArray arrayWithObject:w];
        NSInteger guard = 0;
        while (stack.count && guard++ < 6000) {
            UIView *v = [stack lastObject]; [stack removeLastObject];
            NSString *cn = NSStringFromClass(v.class);
            if ([cn rangeOfString:@"SBSystemApertureContainerView"].location != NSNotFound &&
                [cn rangeOfString:@"ContentView"].location == NSNotFound) {
                if (v.window && !v.hidden && v.alpha > 0.01 && v.bounds.size.width > 2) {
                    // 2.7.7：只收「真的在屏幕上」的岛 —— 系统还有离屏/过渡用的容器，
                    // 给它们也挂素材就会在别处冒出一个「假岛」
                    CGRect wr = [v convertRect:v.bounds toView:v.window];
                    if (!CGRectIsEmpty(wr) && CGRectIntersectsRect(wr, v.window.bounds)) [all addObject:v];
                }
            }
            for (UIView *s in v.subviews) [stack addObject:s];
        }
    }
    NSMutableArray<UIView *> *out = [NSMutableArray array];
    for (UIView *v in all) {
        BOOL nested = NO;
        for (UIView *o in all) {
            if (o == v) continue;
            if ([v isDescendantOfView:o]) { nested = YES; break; }
        }
        if (!nested) [out addObject:v];
    }
    cached = out; cachedAt = nowT;
    return out;
}

#pragma mark - 对外入口

// 录屏岛同步：每帧被 KZDanceLinker 调。这里只负责「确保这个宿主有层」（便宜操作）
void KZContainerBGSync(UIView *cont, CGSize modelSize) {
    (void)modelSize;
    if (!cont) return;
    BOOL on = KZPrefBool(kKZKeyEnabled, YES) && KZPrefBool(kKZKeyBGOn, NO);
    NSString *path = KZBGPath();
    if (!on || !path.length) return;
    if (!KZBGLoadMedia(path)) return;
    KZBGAttach(cont);
}

// 每 tick（0.12s）：扫全屏所有岛，把每个岛都挂上素材层
void KZBGSyncAll(NSInteger mode) {
    BOOL on = KZPrefBool(kKZKeyEnabled, YES) && KZPrefBool(kKZKeyBGOn, NO);
    NSString *path = KZBGPath();
    if (!on || !path.length) {
        if (gBgViews && gBgViews.count) KZBGDetachAll();
        KZBGainSweep(NO);
        return;
    }
    if (!KZBGLoadMedia(path)) return;

    NSArray<UIView *> *islands = KZBGIslandViews();
    if (!islands.count) {
        if (gBgViews && gBgViews.count) KZBGDetachAll();
        return;
    }
    // 先摘掉已经不在列表里的宿主
    if (gBgViews && gBgViews.count) {
        NSArray *hosts = [[gBgViews keyEnumerator] allObjects];
        for (UIView *h in hosts) {
            if (![islands containsObject:h]) {
                UIView *v = [gBgViews objectForKey:h];
                if (v) [v removeFromSuperview];
                [gBgViews removeObjectForKey:h];
            }
        }
    }
    for (UIView *h in islands) {
        CGSize s = h.bounds.size;
        if (s.width < 20 || s.height < 20) continue;
        KZBGAttach(h);
    }
    KZBGainSweep(YES);

    if (KZDiagOn()) {
        static NSString *lastAll = nil;
        NSString *cur = [NSString stringWithFormat:@"bg all n=%lu mode=%ld views=%lu",
                         (unsigned long)islands.count, (long)mode,
                         (unsigned long)(gBgViews ? gBgViews.count : 0)];
        if (![cur isEqualToString:lastAll ?: @""]) { lastAll = cur; KZBGDiag(cur); }
    }
}

#import "../Common/KZTweakCommon.h"
#import "KZBGAPI.h"
#import <ImageIO/ImageIO.h>
#import <AVFoundation/AVFoundation.h>
#import <AVFoundation/AVAudioSession.h>

// 岛背景（bg）2.7.x：把灵动岛里那块黑的地方 → 铺自己选的 GIF / MP4。
// 照 DriftIsland（漂流岛）的做法：
//   · 素材层 insertSubview:atIndex:0 插到「岛容器」最底层，系统图标/文字照常画在上面；
//   · CADisplayLink 每帧读容器 presentationLayer 的 bounds/cornerRadius 贴合（变形动画跟手）。
// 2.7.1：
//   ① 藏掉 _SBGainMapView（系统那层黑色 HDR 增益图 —— 中间发黑不是硬件挖孔，是它！）
//   ② 分开的小岛（圆岛 + 长条岛）也铺背景
//   ③ 音乐岛（播放音乐）和长按后的大卡也铺

#define KZ_BG_TAG 0x4B60

static UIView *gBgView = nil;
static UIImageView *gBgImage = nil;
static UIView *gBgVideo = nil;
static AVQueuePlayer *gBgPlayer = nil;
static AVPlayerLooper *gBgLooper = nil;
static NSString *gBgLoadedPath = nil;
static NSArray<UIImage *> *gBgFrames = nil;
static double gBgFrameDur = 0.08;
static NSString *gBgDiagLast = nil;

#pragma mark - 诊断

void KZBGDiag(NSString *line) {
    if (!KZDiagOn() || !line.length) return;
    if (gBgDiagLast && [gBgDiagLast isEqualToString:line]) return;
    gBgDiagLast = line;
    KZCVLog(line);
}

#pragma mark - 素材路径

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

// 2.7.3 性能：这个函数被 displaylink 每帧（60/s）调用，里面有 fileExistsAtPath（stat 系统调用）
// 和字符串拼接 → 每帧 2 次 stat 的元凶之一。缓存 0.5 秒；KZBGInvalidate 会清缓存。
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

#pragma mark - 视频层

@interface KZBGVideoView : UIView
@end
@implementation KZBGVideoView
+ (Class)layerClass { return [AVPlayerLayer class]; }
@end

// 2.7.2：AVPlayer 即使 muted=YES / 没音轨，也会在 SpringBoard 里激活一个音频会话；
// 如果它停留在默认类别（SoloAmbient），系统就认为"有人占着音频" → 用户放音乐会被系统暂停。
// 解决：只把类别设成 Ambient + MixWithOthers（"别人要放就让别人放"，不独占），
// 且绝不调用 setActive:（那是真正上下线会话、会广播路由变化的动作）。
// 这是 DriftIsland 踩过的坑（它注释里写得很清楚），照它的做法。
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

static void KZBGTearDown(void) {
    if (gBgPlayer) { [gBgPlayer pause]; [gBgPlayer removeAllItems]; gBgPlayer = nil; }
    gBgLooper = nil;
    if (gBgView) { [gBgView removeFromSuperview]; gBgView = nil; }
    gBgImage = nil; gBgVideo = nil;
    gBgFrames = nil;
    gBgLoadedPath = nil;
}

void KZBGInvalidate(void) { gBgLoadedPath = @""; gBgPathAt = 0; gBgPathCache = nil; }

void KZBGRemoveAll(void) {
    KZBGTearDown();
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

#pragma mark - 藏黑色增益图（2.7.1）

// 系统在灵动岛底层铺了一层 _SBGainMapView，把整块岛"打成纯黑"——这才是中间看不到东西的原因
// （不是硬件挖孔没有像素）。照 DriftIsland 的做法：把它 removeFromSuperview，用弱表记账，
// 关掉开关/离开时再原样插回去。只对 SpringBoard 里的 SBSystemAperture 窗口生效。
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

// 2.7.2：只摘不还（除非用户关掉「岛背景」开关或清掉素材）。
// 2.7.1 的日志里 gain hidden n=3 / gain restored 每 0.6 秒来回跳十几次 —— 因为
// KZContainerBGSync 在非 ok 帧调了 KZBGainSweep(NO)，跟 KZBGSyncAll 的 (YES) 互相打架，
// 增益图被插回→下一 tick 又摘 → 画面闪。现在：摘了就一直保持，直到开关关。
static BOOL gGainWantHide = NO;
static void KZBGainRestoreAll(BOOL force) {
    if (gGainBusy || ![NSThread isMainThread]) return;
    gGainBusy = YES;
    NSArray<KZBGainRec *> *list = [gGainRemoved() copy];
    for (KZBGainRec *r in list) {
        @try {
            UIView *v = r.view, *parent = r.parent;
            if (v && parent && !v.superview && !force) {
                NSUInteger idx = MIN(r.index, parent.subviews.count);
                [parent insertSubview:v atIndex:idx];
            }
        } @catch (id e) { }
    }
    [gGainRemoved() removeAllObjects];
    gGainBusy = NO;
    KZBGDiag(@"gain restored");
}

// 扫全部窗口，把灵动岛里的 _SBGainMapView 摘掉（记账）
static void KZBGainSweep(BOOL wantHide) {
    if (![NSThread isMainThread] || gGainBusy) return;
    if (wantHide != gGainWantHide) {
        gGainWantHide = wantHide;
        if (!wantHide) {
            // 只在真正"关掉"时还原一次
            if (gGainRemoved().count) KZBGainRestoreAll(NO);
            return;
        }
    }
    if (!wantHide) return;   // 已经还原过了，别每帧重复
    BOOL any = NO;
    for (UIWindow *w in KZAllWindows()) {
        NSMutableArray *stack = [NSMutableArray arrayWithObject:w];
        NSInteger guard = 0;
        while (stack.count && guard++ < 4000) {
            UIView *v = [stack lastObject]; [stack removeLastObject];
            if (KZBGIsGainView(v) && KZBGInAperture(v)) {
                BOOL already = NO;
                for (KZBGainRec *r in gGainRemoved()) if (r.view == v) { already = YES; break; }
                BOOL seen = NO;
                for (KZBGainRec *r in gGainRemoved()) if (r.view == v) seen = YES;
                if (!already && !seen) {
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

#pragma mark - 通用：把素材层铺到某个岛宿主上

// 返回值：YES = 这个宿主铺上了（或本来就是同一个宿主）
static BOOL KZBGLayoutOn(UIView *host, CGSize size) {
    if (!host) return NO;
    NSString *path = KZBGPath();
    if (!path) return NO;
    BOOL isVideo = KZBGIsVideo(path);

    if (![gBgLoadedPath isEqualToString:path]) {
        KZBGTearDown();
        gBgLoadedPath = path;
        if (isVideo) {
            @try {
                KZBGSetupAudioSession();
                gBgPlayer = [AVQueuePlayer queuePlayerWithItems:@[]];
                gBgPlayer.muted = YES;
                gBgPlayer.actionAtItemEnd = AVPlayerActionAtItemEndNone;
                AVPlayerItem *item = [AVPlayerItem playerItemWithURL:[NSURL fileURLWithPath:path]];
                gBgLooper = [AVPlayerLooper playerLooperWithPlayer:gBgPlayer templateItem:item];
            } @catch (id e) { KZCaught(@"KZBG.xm:video", e); }
            if (!gBgPlayer) return NO;
            gBgVideo = [[KZBGVideoView alloc] initWithFrame:CGRectZero];
            gBgVideo.tag = KZ_BG_TAG;
            gBgVideo.userInteractionEnabled = NO;
            gBgVideo.backgroundColor = [UIColor clearColor];
            gBgVideo.clipsToBounds = YES;
            ((AVPlayerLayer *)gBgVideo.layer).videoGravity = AVLayerVideoGravityResizeAspectFill;
            ((AVPlayerLayer *)gBgVideo.layer).player = gBgPlayer;
            gBgView = gBgVideo;
        } else {
            double dur = 0;
            gBgFrames = KZBGGifFrames(path, &dur);
            if (gBgFrames.count > 0) gBgFrameDur = dur / (double)gBgFrames.count;
            if (gBgFrameDur < 0.02) gBgFrameDur = 0.02;
            if (gBgFrameDur > 0.5) gBgFrameDur = 0.5;
            if (!gBgFrames.count) return NO;
            gBgImage = [[UIImageView alloc] initWithFrame:CGRectZero];
            gBgImage.tag = KZ_BG_TAG;
            gBgImage.userInteractionEnabled = NO;
            gBgImage.backgroundColor = [UIColor clearColor];
            gBgImage.contentMode = UIViewContentModeScaleAspectFill;
            gBgImage.clipsToBounds = YES;
            gBgImage.animationImages = gBgFrames;
            gBgImage.animationDuration = gBgFrameDur * (double)gBgFrames.count;
            gBgImage.animationRepeatCount = 0;
            gBgView = gBgImage;
        }
    }
    if (!gBgView) return NO;

    if (gBgView.superview != host) {
        [gBgView removeFromSuperview];
        [host insertSubview:gBgView atIndex:0];   // 最底层：系统图标文字在上面
    } else if (host.subviews.firstObject != gBgView) {
        [host sendSubviewToBack:gBgView];
    }

    double sc = KZPrefNum(kKZKeyBGScale, 1.0);
    if (sc < 0.3) sc = 0.3;
    if (sc > 3.0) sc = 3.0;
    CGFloat w = size.width * (CGFloat)sc, h = size.height * (CGFloat)sc;
    CGFloat cx = size.width / 2.0 + KZPrefNum(kKZKeyBGOffX, 0.0);
    CGFloat cy = size.height / 2.0 + KZPrefNum(kKZKeyBGOffY, 0.0);
    CGRect f = CGRectMake(cx - w / 2.0, cy - h / 2.0, w, h);
    // 2.7.3 性能：几何没变就别碰 layer（每次写 frame/cornerRadius 都会触发 CA 重排）
    if (!CGRectEqualToRect(gBgView.frame, f)) gBgView.frame = f;
    CGFloat rad = size.height / 2.0;
    if (gBgView.layer.cornerRadius != rad) gBgView.layer.cornerRadius = rad;
    if (gBgView.hidden) [UIView performWithoutAnimation:^{ gBgView.hidden = NO; }];

    if (isVideo) {
        if (gBgPlayer.rate == 0.0) [gBgPlayer play];
    } else {
        if (!gBgImage.isAnimating) [gBgImage startAnimating];
    }
    return YES;
}

#pragma mark - 录屏岛同步（原 2.7.0 入口，保留）

void KZContainerBGSync(UIView *cont, CGSize modelSize) {
    if (!cont) return;
    BOOL on = KZPrefBool(kKZKeyEnabled, YES) && KZPrefBool(kKZKeyBGOn, NO);
    BOOL okSize = (modelSize.width >= 188.0 && modelSize.width <= 210.0 &&
                   modelSize.height >= 32.0 && modelSize.height <= 50.0);
    BOOL gate = KZEyeAllowed();
    BOOL paused = KZRecordingPaused();
    NSString *path = KZBGPath();
    BOOL ok = on && okSize && gate && !paused && path != nil;

    if (!ok) {
        if (gBgView && gBgView.superview) {
            if (!gBgView.hidden) [UIView performWithoutAnimation:^{ gBgView.hidden = YES; }];
            if (gBgPlayer) [gBgPlayer pause];
            if (gBgImage && gBgImage.isAnimating) [gBgImage stopAnimating];
        }
        if (KZDiagOn()) {
            KZBGDiag([NSString stringWithFormat:@"bg on=%d sz=%d(%.0fx%.0f) gate=%d pause=%d path=%d",
                      on, okSize, modelSize.width, modelSize.height, gate, paused, path != nil]);
        }
        return;
    }

    CGSize size = modelSize;
    @try {
        CALayer *pl = cont.layer.presentationLayer;
        if (pl) size = pl.bounds.size;
    } @catch (id e) { KZCaught(@"KZBG.xm:sync", e); }

    if (KZBGLayoutOn(cont, size)) {
        if (KZDiagOn()) KZBGDiag([NSString stringWithFormat:@"bg show rec %.0fx%.0f", size.width, size.height]);
    }
}

#pragma mark - 2.7.1：任意岛宿主（音乐岛 / 小圆岛 / 长条 / 大卡）铺背景

// 扫全屏的「SBSystemApertureContainerView」（去掉互相嵌套，只留最外层）——
// 照 DriftIsland 的 findTopLevelIslands 做法。
// 2.7.3 性能：全屏扫视图树很贵（最多 6000 节点 × 每 0.12 秒），缓存 0.35 秒复用。
// 岛变形/出现由 cadisplaylink 的 KZContainerBGSync（已有实时宿主）负责，这里是兜底找宿主。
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
                if (v.window && !v.hidden && v.alpha > 0.01 && v.bounds.size.width > 2) [all addObject:v];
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

// group: 0 = 录屏岛（193 胶囊）；1 = 音乐岛 / 大卡 / 分开的小圆岛+长条
// （2.7.1：录屏和音乐两种形态都铺；只要开 bgOn 且选了素材就铺，不要求录屏）
void KZBGSyncAll(NSInteger mode) {
    BOOL on = KZPrefBool(kKZKeyEnabled, YES) && KZPrefBool(kKZKeyBGOn, NO);
    NSString *path = KZBGPath();
    if (!on || !path) {
        if (gBgView && gBgView.superview) {
            if (!gBgView.hidden) [UIView performWithoutAnimation:^{ gBgView.hidden = YES; }];
            if (gBgPlayer) [gBgPlayer pause];
            if (gBgImage && gBgImage.isAnimating) [gBgImage stopAnimating];
        }
        return;
    }
    NSArray<UIView *> *islands = KZBGIslandViews();
    if (!islands.count) {
        if (gBgView && gBgView.superview) gBgView.hidden = YES;
        return;
    }
    // 选「最大」的那块作为主宿主（展开大卡 > 长条 > 小圆岛）
    UIView *best = nil; CGFloat bestA = -1;
    for (UIView *v in islands) {
        CGSize s = v.bounds.size;
        if (s.width < 20 || s.height < 20) continue;
        CGFloat a = s.width * s.height;
        if (a > bestA) { bestA = a; best = v; }
    }
    if (!best) best = islands.firstObject;

    // 用 presentation 的实时尺寸
    CGSize size = best.bounds.size;
    @try {
        CALayer *pl = best.layer.presentationLayer;
        if (pl && pl.bounds.size.width > 2) size = pl.bounds.size;
    } @catch (id e) { }

    if (KZBGLayoutOn(best, size)) {
        KZBGainSweep(YES);
    }
    // 2.7.3 性能：这条以前每个 tick（0.12s）都写一次 → 诊断模式开时大量字符串+写盘。
    // 只在数量或尺寸真的变了才打。
    {
        static NSString *lastAll = nil;
        NSString *cur = [NSString stringWithFormat:@"bg all n=%lu mode=%ld %.0fx%.0f",
                         (unsigned long)islands.count, (long)mode, size.width, size.height];
        if (![cur isEqualToString:lastAll ?: @""]) { lastAll = cur; KZBGDiag(cur); }
    }
}

#pragma mark - 2.7.1：_SBGainMapView 挂回来就摘掉（hook layoutSubviews）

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

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <substrate.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdarg.h>
#import <dlfcn.h>
#import "kzpresets_b64.h"

#define KZ_DOMAIN "com.minis.kzprobe"
#define KZ_PREF_DOMAIN "com.minis.kzsa"
#define KZ_NOTIFY "com.minis.kzsa.changed"
#define KZ_EYE_TAG 0x4B5A
#define KZ_VER "1.90"

#pragma mark - 日志

static NSMutableString *gDump = nil;
static void KZFlush(void) {
    if (!gDump) return;
    CFPreferencesSetAppValue(CFSTR("dump"), (__bridge CFStringRef)[gDump copy], CFSTR(KZ_DOMAIN));
    CFPreferencesSetAppValue(CFSTR("ver"), (__bridge CFStringRef)[NSString stringWithUTF8String:KZ_VER], CFSTR(KZ_DOMAIN));
    CFPreferencesAppSynchronize(CFSTR(KZ_DOMAIN));
}
static void PLog(NSString *fmt, ...) {
    if (!gDump) gDump = [NSMutableString string];
    va_list ap; va_start(ap, fmt);
    NSString *body = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    if (gDump.length < 60000) [gDump appendFormat:@"%@\n", body];
    KZFlush();
}
static NSMutableSet *gSeen = nil;
static void KZOnce(NSString *key, NSString *msg) {
    if (!gSeen) gSeen = [NSMutableSet set];
    if ([gSeen containsObject:key]) return;
    [gSeen addObject:key];
    if (msg.length) PLog(@"%@", msg);
}

#pragma mark - 偏好

static id KZPrefRaw(NSString *key) {
    CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key, CFSTR(KZ_PREF_DOMAIN));
    return v ? (__bridge_transfer id)v : nil;
}
static double KZPrefNum(NSString *key, double dflt) {
    id v = KZPrefRaw(key);
    if ([v isKindOfClass:[NSNumber class]]) return [v doubleValue];
    if ([v isKindOfClass:[NSString class]]) return [(NSString *)v doubleValue];
    return dflt;
}
static BOOL KZPrefBool(NSString *key, BOOL dflt) {
    id v = KZPrefRaw(key);
    if ([v isKindOfClass:[NSNumber class]]) return [v boolValue];
    if ([v isKindOfClass:[NSString class]]) return [v boolValue];
    return dflt;
}
static NSString *KZPrefStr(NSString *key) {
    id v = KZPrefRaw(key);
    return [v isKindOfClass:[NSString class]] ? v : nil;
}

#pragma mark - 素材（8 套内置 + 自定义导入）

static UIImage *KZBase64Image(const char *b64) {
    if (!b64) return nil;
    NSData *d = [[NSData alloc] initWithBase64EncodedString:[NSString stringWithUTF8String:b64]
                                                    options:NSDataBase64DecodingIgnoreUnknownCharacters];
    return d.length > 200 ? [UIImage imageWithData:d] : nil;
}

// preset 0..7 = 内置 8 套；8+ = 用户导入的数组下标
static NSArray *KZCustomList(void);

static UIImage *KZImageForPreset(NSInteger preset) {
    static NSMutableArray *cache = nil;
    if (!cache) cache = [NSMutableArray array];
    @synchronized (cache) {
        while ((NSInteger)cache.count < kKZPresetCount) [cache addObject:[NSNull null]];

        NSInteger n = kKZPresetCount;
        if (preset >= 0 && preset < n) {
            id c = cache[preset];
            if (c != [NSNull null]) return c;
            UIImage *img = KZBase64Image(kKZPresetB64[preset]);
            if (img) { cache[preset] = img; return img; }
            return nil;
        }
        // 自定义（数组）
        NSArray *customs = KZCustomList();
        NSInteger ci = preset - kKZPresetCount;
        if (ci >= 0 && ci < (NSInteger)customs.count) {
            NSString *b64 = customs[ci];
            if ([b64 isKindOfClass:[NSString class]] && b64.length > 200) {
                NSData *d = [[NSData alloc] initWithBase64EncodedString:b64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
                UIImage *u = d.length > 200 ? [UIImage imageWithData:d] : nil;
                if (u) return u;
            }
        }
        // 回退第一套
        id c0 = cache.count ? cache[0] : [NSNull null];
        if (c0 != [NSNull null]) return c0;
        UIImage *img = KZBase64Image(kKZPresetB64[0]);
        if (img && cache.count) cache[0] = img;
        return img;
    }
}

static NSArray *KZCustomList(void) {
    CFPropertyListRef v = CFPreferencesCopyAppValue(CFSTR("eyeCustoms"), CFSTR(KZ_PREF_DOMAIN));
    id obj = v ? (__bridge_transfer id)v : nil;
    if ([obj isKindOfClass:[NSArray class]]) return obj;
    // 兼容旧版单张
    NSString *b64 = KZPrefStr(@"eyeImage");
    if (b64.length > 200) return @[b64];
    return @[];
}

static NSInteger KZPreset(void) {
    double p = KZPrefNum(@"eyePreset", 0);
    NSInteger v = (NSInteger)round(p);
    NSInteger max = kKZPresetCount + (NSInteger)KZCustomList().count;
    if (v < 0 || v >= max) v = 0;
    return v;
}

#pragma mark - 录屏状态

static BOOL KZCaptured(void) {
    @try {
        for (UIScreen *s in [UIScreen screens]) if (s.isCaptured) return YES;
    } @catch (...) {}
    return NO;
}

// 暂停时 isCaptured 会短暂变 NO，但录屏其实还在 → 用 RPScreenRecorder.isRecording 兜底
static BOOL KZRecorderRecording(void) {
    @try {
        Class rp = NSClassFromString(@"RPScreenRecorder");
        if (!rp) return NO;
        SEL sh = NSSelectorFromString(@"sharedRecorder");
        if (![rp respondsToSelector:sh]) return NO;
        id rec = ((id (*)(id, SEL))objc_msgSend)(rp, sh);
        SEL ir = NSSelectorFromString(@"isRecording");
        if (rec && [rec respondsToSelector:ir]) {
            return ((BOOL (*)(id, SEL))objc_msgSend)(rec, ir);
        }
    } @catch (...) {}
    return NO;
}
static BOOL KZRecordingActive(void) { return KZCaptured() || KZRecorderRecording(); }

// 倒计时保护：录屏开始后 3.3 秒内不注入，避免盖住系统 3-2-1 动画
static double gActiveSince = 0;
static double gEyeGate = 2.8;
static BOOL KZEyeAllowed(void) {
    if (gActiveSince <= 0) return NO;
    double gate = KZCaptured() ? 0.0 : gEyeGate;   // captured 已为真 = 倒计时结束，立刻注入   // isCaptured 只有在倒计时结束后才为真
    return (CACurrentMediaTime() - gActiveSince) >= gate;
}

#pragma mark - 写轮眼视图

@interface KZEyeDot : UIView
@property (nonatomic, strong) UIImageView *img;
@property (nonatomic) CGFloat side;
@property (nonatomic) double spinDur;
@property (nonatomic) NSInteger preset;
@end

@implementation KZEyeDot
- (CGSize)intrinsicContentSize { return CGSizeMake(self.side, self.side); }
- (CGSize)sizeThatFits:(CGSize)s { return CGSizeMake(self.side, self.side); }
- (void)layoutSubviews {
    [super layoutSubviews];
    self.img.frame = self.bounds;
    self.layer.cornerRadius = CGRectGetWidth(self.bounds) / 2.0;
}
- (void)kzApplyImage {
    self.img.image = KZImageForPreset(self.preset);
    self.backgroundColor = self.img.image ? [UIColor blackColor] : [UIColor redColor];
}
- (void)kzAnim {
    [self.img.layer removeAnimationForKey:@"kzspin"];
    if (self.spinDur <= 0) self.spinDur = 1.5;
    CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    spin.fromValue = @(0.0);
    spin.toValue = @(M_PI * 2.0);
    spin.duration = self.spinDur;
    spin.repeatCount = INFINITY;
    spin.removedOnCompletion = NO;
    [self.img.layer addAnimation:spin forKey:@"kzspin"];
}
@end

// 尺寸：不再受宿主高度限制（1.42 实测证明祖先不裁剪），允许溢出到岛外
static CGFloat KZEyeSideS(void) {
    double sc = KZPrefNum(@"scaleS", 0.0);
    if (sc < 0.05) sc = KZPrefNum(@"scale", 1.0);   // 没单独设就沿用左素材
    if (sc < 0.05) sc = 1.0;
    if (sc > 3.0) sc = 3.0;
    CGFloat side = 24.0 * sc;
    if (side < 8) side = 8;
    if (side > 46) side = 46;
    return side;
}

static CGFloat KZEyeSide(void) {
    double sc = KZPrefNum(@"scale", 1.0);
    if (sc < 0.05) sc = 1.0;
    if (sc > 3.0) sc = 3.0;
    CGFloat side = 24.0 * sc;
    if (side < 8) side = 8;
    if (side > 60) side = 60;
    return side;
}

static KZEyeDot *KZMakeEye(CGFloat side) {
    KZEyeDot *v = [[KZEyeDot alloc] initWithFrame:CGRectMake(0, 0, side, side)];
    v.tag = KZ_EYE_TAG;
    v.side = side;
    v.preset = KZPreset();
    v.backgroundColor = [UIColor blackColor];
    v.layer.cornerRadius = side / 2.0;
    v.layer.masksToBounds = YES;
    v.userInteractionEnabled = NO;
    v.autoresizingMask = UIViewAutoresizingNone;

    UIImageView *iv = [[UIImageView alloc] initWithFrame:v.bounds];
    iv.contentMode = UIViewContentModeScaleAspectFill;
    iv.userInteractionEnabled = NO;
    iv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    v.img = iv;
    [v addSubview:iv];

    double dur = KZPrefNum(@"duration", 1.5);
    if (dur < 0.05) dur = 1.5;
    v.spinDur = dur;
    [v kzApplyImage];
    [v kzAnim];
    return v;
}

// 只动眼睛，不动宿主、不改系统子视图
static void KZLayoutEye(KZEyeDot *eye, UIView *host, BOOL small) {
    if (!eye || !host) return;
    CGRect b = host.bounds;
    CGFloat side = small ? KZEyeSideS() : KZEyeSide();
    double offx = small ? KZPrefNum(@"offXS", 0.0) : KZPrefNum(@"offX", 0.0);
    double offy = small ? KZPrefNum(@"offYS", 0.0) : KZPrefNum(@"offY", 0.0);

    eye.frame = CGRectMake((CGRectGetWidth(b) - side) / 2.0 + offx,
                           (CGRectGetHeight(b) - side) / 2.0 + offy, side, side);
    eye.layer.cornerRadius = side / 2.0;
    eye.img.frame = eye.bounds;

    NSInteger p = KZPreset();
    if (p != eye.preset) { eye.preset = p; [eye kzApplyImage]; }

    double dur = KZPrefNum(@"duration", 1.5);
    if (dur < 0.05) dur = 1.5;
    if (fabs(dur - eye.spinDur) > 0.001) {
        eye.spinDur = dur;
        [eye kzAnim];
    } else if (![eye.img.layer animationForKey:@"kzspin"]) {
        [eye kzAnim];
    }
}

#pragma mark - 替换模式：直接把素材当 leadingView 交给系统

static char kzEyeKey;

static KZEyeDot *KZEyeFor(id elem) {
    if (!elem) return nil;
    KZEyeDot *e = objc_getAssociatedObject(elem, &kzEyeKey);
    CGFloat side = KZEyeSide();
    if (!e) {
        e = KZMakeEye(side);
        objc_setAssociatedObject(elem, &kzEyeKey, e, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        PLog(@"[replace] 新建素材 %.0fx%.0f", side, side);
    } else if (fabs(CGRectGetWidth(e.frame) - side) > 0.5) {
        e.frame = CGRectMake(0, 0, side, side);
        e.img.frame = e.bounds;
        e.layer.cornerRadius = side / 2.0;
    }
    NSInteger p = KZPreset();
    if (e.preset != p) { e.preset = p; [e kzApplyImage]; }
    double dur = KZPrefNum(@"duration", 1.5);
    if (dur < 0.05) dur = 1.5;
    if (fabs(dur - e.spinDur) > 0.001) { e.spinDur = dur; [e kzAnim]; }
    else if (![e.img.layer animationForKey:@"kzspin"]) { [e kzAnim]; }
    return e;
}

#pragma mark - element 判定

static NSString *KZElemIdent(id elem) {
    if (!elem) return nil;
    @try {
        id v = [elem valueForKey:@"elementIdentifier"];
        if ([v isKindOfClass:[NSString class]]) return v;
    } @catch (...) {}
    return nil;
}
static BOOL KZIsRecording(id elem) {
    NSString *s = KZElemIdent(elem);
    return s.length > 0 && [s.lowercaseString containsString:@"screenrecording"];
}

#pragma mark - 主动扫描：不依赖系统再次调用 getter

static void KZInjectInto(UIView *host, NSString *slot);
static UIView *KZPillAncestor(UIView *v);
static NSHashTable *gLeadingPills;

// 从 SystemAperture 控制器直接拿 registeredElements —— 比扫视图树可靠
static id KZFindRecordingElementViaManager(void) {
    @try {
        id app = [UIApplication sharedApplication];
        SEL cs = NSSelectorFromString(@"systemApertureControllerForMainDisplay");
        if (![app respondsToSelector:cs]) return nil;
        id vc = ((id (*)(id, SEL))objc_msgSend)(app, cs);
        if (!vc) return nil;

        id mgr = nil;
        Ivar iv = class_getInstanceVariable([vc class], "_systemApertureManager");
        if (iv) mgr = object_getIvar(vc, iv);
        if (!mgr) {
            @try { mgr = [vc valueForKey:@"systemApertureManager"]; } @catch (...) {}
        }
        if (!mgr) return nil;

        SEL rg = NSSelectorFromString(@"registeredElements");
        if (![mgr respondsToSelector:rg]) return nil;
        NSArray *els = ((id (*)(id, SEL))objc_msgSend)(mgr, rg);
        if (![els isKindOfClass:[NSArray class]]) return nil;

        for (id e in els) {
            if (KZIsRecording(e)) return e;
        }
    } @catch (...) {}
    return nil;
}

static NSArray<UIWindow *> *KZAllWindows(void) {
    NSMutableArray *out = [NSMutableArray array];
    @try {
        for (UIScene *sc in [[UIApplication sharedApplication] connectedScenes]) {
            if ([sc isKindOfClass:[UIWindowScene class]]) {
                [out addObjectsFromArray:((UIWindowScene *)sc).windows];
            }
        }
    } @catch (...) {}
    return out;
}

// 沿类继承链找 ivar（class_getInstanceVariable 在某些类上拿不到父类的）
static id KZProviderOf(UIView *v) {
    Class c = [v class];
    while (c && c != [NSObject class]) {
        Ivar iv = class_getInstanceVariable(c, "_elementViewProvider");
        if (iv) {
            id p = object_getIvar(v, iv);
            if (p) return p;
        }
        c = class_getSuperclass(c);
    }
    @try { return [v valueForKey:@"elementViewProvider"]; } @catch (...) {}
    return nil;
}

// 往上找药丸容器（同一个容器 = 同一个岛）
static UIView *KZPillAncestor(UIView *v) {
    UIView *cur = v;
    NSInteger hops = 0;
    while (cur && hops++ < 14) {
        NSString *cn = NSStringFromClass(cur.class);
        if ([cn rangeOfString:@"SBSystemApertureContainerView"].location != NSNotFound &&
            [cn rangeOfString:@"ContentView"].location == NSNotFound) {
            return cur;
        }
        cur = cur.superview;
    }
    return nil;
}


// 扫全树里所有 accessory view，判定属于录屏 element 的就注入
static NSInteger KZScanAccessories(void) {
    NSInteger found = 0;

    // 首选：直接问 manager 要录屏 element，再主动调它的三个 getter
    id rec = KZFindRecordingElementViaManager();
    if (rec) {
        NSArray *sels = @[ @"leadingView", @"expandedLeadingView", @"minimalView" ];
        for (NSString *name in sels) {
            SEL sel = NSSelectorFromString(name);
            if ([rec respondsToSelector:sel]) {
                @try { ((id (*)(id, SEL))objc_msgSend)(rec, sel); found++; } @catch (...) {}
            }
        }
        if (found > 0) return found;
    }

    NSMutableArray *stack = [NSMutableArray array];
    for (UIWindow *w in KZAllWindows()) [stack addObject:w];

    NSMutableArray *hosts = [NSMutableArray array];
    NSInteger guard = 0;
    while (stack.count && guard++ < 6000) {
        UIView *v = [stack lastObject];
        [stack removeLastObject];
        NSString *cn = NSStringFromClass(v.class);
        if ([cn containsString:@"SBSystemApertureSceneElementAccessoryView"]) {
            [hosts addObject:v];
        }
        for (UIView *sub in v.subviews) [stack addObject:sub];
    }

    for (UIView *host in hosts) {
        if (!host.window) continue;
        id provider = KZProviderOf(host);
        if (!KZIsRecording(provider)) continue;
        if (!gLeadingPills) gLeadingPills = [NSHashTable weakObjectsHashTable];
        UIView *pill = KZPillAncestor(host);

        // 同一个药丸里已经有写轮眼 → 说明这是右半边的槽位，跳过（避免一个岛里两个素材）
        BOOL alreadyHasEye = NO;
        for (UIView *s in host.subviews) {
            if (s.tag == KZ_EYE_TAG) { alreadyHasEye = YES; break; }
        }
        BOOL pillTaken = (pill && [gLeadingPills containsObject:pill] && !alreadyHasEye);
        if (pillTaken) {
            // 把之前误注入的素材摘掉
            for (UIView *s in [host.subviews copy]) {
                if (s.tag == KZ_EYE_TAG) [s removeFromSuperview];
            }
            continue;
        }
        KZInjectInto(host, @"scan");
        if (pill && !alreadyHasEye) [gLeadingPills addObject:pill];
        found++;
    }
    return found;
}

// 每 tick 主动去问 element 要一遍视图 —— getter 里会走我们的 hook 完成注入。
// 这样即使系统重建了 accessory、或暂停后不再自动取视图，素材也能自己回来。
static void KZRescanInject(void) { KZScanAccessories(); }

#pragma mark - 注入（纯叠加：红点被盖住，系统内容一律保留）

static NSHashTable *gHosts = nil;
static void KZTrack(UIView *v) {
    if (!gHosts) gHosts = [NSHashTable weakObjectsHashTable];
    [gHosts addObject:v];
}

static void KZInjectInto(UIView *host, NSString *slot) {
    if (!host) return;
    KZTrack(host);
    if (!KZPrefBool(@"enabled", YES)) return;
    if (KZPrefBool(@"canvasOn", NO)) return;   // 画布模式：完全不往系统槽位里塞，避免叠成两个
    if (!KZEyeAllowed()) return;    // 3-2-1 倒计时期间不动系统界面

    UIView *pillNow = KZPillAncestor(host);
    BOOL smallHost = (pillNow && CGRectGetWidth(pillNow.bounds) < 70);

    KZEyeDot *eye = nil;
    for (UIView *s in host.subviews) {
        if (s.tag == KZ_EYE_TAG && [s isKindOfClass:[KZEyeDot class]]) { eye = (KZEyeDot *)s; break; }
    }
    if (!eye) {
        eye = KZMakeEye(smallHost ? KZEyeSideS() : KZEyeSide());
        [host addSubview:eye];
        // 淡入 + 轻微放大，避免「蹦」出来
        eye.alpha = 0.0;
        eye.transform = CGAffineTransformMakeScale(0.82, 0.82);
        [UIView animateWithDuration:0.18 delay:0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{ eye.alpha = 1.0; eye.transform = CGAffineTransformIdentity; }
                         completion:nil];
        KZOnce([NSString stringWithFormat:@"inj-%@", slot],
               [NSString stringWithFormat:@"[inject] %@ ← %@ %.0fx%.0f t=%.2f",
                slot, NSStringFromClass(host.class),
                CGRectGetWidth(host.bounds), CGRectGetHeight(host.bounds),
                gActiveSince > 0 ? (CACurrentMediaTime() - gActiveSince) : -1.0]);
    } else if (eye.superview != host) {
        [eye removeFromSuperview];
        [host addSubview:eye];
    }
    [host bringSubviewToFront:eye];
    eye.hidden = NO;
    KZLayoutEye(eye, host, smallHost);

    UIView *pill = KZPillAncestor(host);
    if (pill) {
        if (!gLeadingPills) gLeadingPills = [NSHashTable weakObjectsHashTable];
        [gLeadingPills addObject:pill];
    }
}


#pragma mark - 画布（自绘加长岛）

#define KZ_CANVAS_TAG 0x4B5B

@interface KZCanvasView : UIView
@property (nonatomic, strong) KZEyeDot *eyeL;
@property (nonatomic, strong) KZEyeDot *eyeR;
@end

@implementation KZCanvasView
@end

static KZCanvasView *gCanvas = nil;
static CADisplayLink *gLink = nil;
static id gDriver = nil;
static UIView *gPill = nil;
static double gPillAt = 0;
static __weak UIView *gLastPill = nil;
static double gCanvasLastSeen = 0;

static BOOL KZHasSmallPill(void);

// ---- 配置缓存：tick 里刷新，60fps 里只读变量，不碰 CFPreferences ----
static BOOL cEnabled = YES, cCanvasOn = NO, cGateOK = NO, cSmallPill = NO, cRightOn = NO;
static double cExtraL = 0, cExtraR = 55, cPad = 38, cOffX = 0, cOffXR = 0, cOffY = 0, cOffYR = 0, cDur = 1.5;
static double cScale = 1.0, cScaleR = 1.0;
static NSInteger cPreset = 0;
static NSInteger cPresetR = 0;

static double KZClamp(double v, double lo, double hi) { return v < lo ? lo : (v > hi ? hi : v); }

static void KZLoadCfg(void) {
    cEnabled  = KZPrefBool(@"enabled", YES);
    cCanvasOn = KZPrefBool(@"canvasOn", NO);
    cRightOn  = KZPrefBool(@"rightOn", NO);
    cGateOK   = KZEyeAllowed();
    cExtraL = KZClamp(KZPrefNum(@"extraL", 0.0), 0, 200);
    cExtraR = KZClamp(KZPrefNum(@"extraW", 55.0), 0, 200);
    cPad    = KZPrefBool(@"camPadOn", NO) ? 90.0 : 0.0;   // 开关：开=让出 90pt 挖孔区，关=从容器最左边画
    cScale  = KZClamp(KZPrefNum(@"scale", 1.0), 0.2, 3.0);
    cScaleR = KZClamp(KZPrefNum(@"scaleR", 1.0), 0.2, 3.0);
    cOffX   = KZClamp(KZPrefNum(@"offX", 0.0), -120, 120);
    cOffXR  = KZClamp(KZPrefNum(@"offXR", 0.0), -120, 120);
    cOffY   = KZClamp(KZPrefNum(@"offY", 0.0), -24, 24);
    cOffYR  = KZClamp(KZPrefNum(@"offYR", 0.0), -24, 24);
    cDur    = KZPrefNum(@"duration", 1.5);
    if (cDur < 0.05) cDur = 1.5;
    cPreset = KZPreset();
    cPresetR = (NSInteger)KZPrefNum(@"eyePresetR", 0.0);
    cRightOn = KZPrefBool(@"rightOn", NO);
    cSmallPill = KZHasSmallPill();
}

// 找当前录屏素材所在的药丸容器（= 岛本体），找到后缓存住
static UIView *KZPillOfHosts(void) {
    double now = CACurrentMediaTime();
    if (!gHosts) return nil;

    UIView *best = nil;
    CGFloat bw = -1;
    for (UIView *h in [gHosts allObjects]) {
        UIView *p = KZPillAncestor(h);
        if (!p || !p.window) continue;
        if (CGRectGetWidth(p.bounds) < 60) continue;      // 37x37 的独立小岛不归画布管
        if (CGRectGetWidth(p.bounds) > bw) { bw = CGRectGetWidth(p.bounds); best = p; }
    }

    // 迟滞：已经在用的容器只要还活着就继续用，只有新的明显更宽（岛合并长大）才换
    if (gPill && gPill.window) {
        if (!best) return gPill;
        if ((now - gPillAt) < 0.25) return gPill;
        if (bw > CGRectGetWidth(gPill.bounds) + 12) { gPill = best; gPillAt = now; }
        else gPillAt = now;
        return gPill;
    }
    if (best) { gPill = best; gPillAt = now; }
    return best;
}

static void KZRemoveCanvas(void) {
    if (!gCanvas) return;
    gCanvas.eyeL = nil;
    gCanvas.eyeR = nil;
    [gCanvas removeFromSuperview];
    gCanvas = nil;
}

static BOOL KZHasSmallPill(void) {
    if (!gHosts) return NO;
    for (UIView *h in [gHosts allObjects]) {
        UIView *p = KZPillAncestor(h);
        if (p && p.window && CGRectGetWidth(p.bounds) < 70) return YES;
    }
    return NO;
}

// 岛是否真的显示在屏幕上（App切换器/退后台时系统会把岛藏起来，我们也要跟着藏）
static BOOL KZShownUpChain(UIView *v) {
    if (!v) return NO;
    if (v.hidden) return NO;
    if (v.window && (v.window.hidden || v.window.alpha < 0.02)) return NO;
    NSInteger hops = 0;
    UIView *cur = v;
    while (cur && hops++ < 20) {
        if (cur.hidden || cur.alpha < 0.02) return NO;
        CALayer *pl = (CALayer *)[cur.layer presentationLayer];
        float op = pl ? pl.opacity : cur.layer.opacity;
        if (op < 0.02) return NO;
        cur = cur.superview;
    }
    return YES;
}


#pragma mark - 系统录屏指示器（红点在它自己的窗口里）

static NSHashTable *gIndHidden = nil;

static void KZHideIndicator(BOOL hide) {
    if (!gIndHidden) gIndHidden = [NSHashTable weakObjectsHashTable];
    if (!hide) {
        for (UIView *v in [gIndHidden allObjects]) v.hidden = NO;
        [gIndHidden removeAllObjects];
        return;
    }
    for (UIWindow *w in KZAllWindows()) {
        NSString *cn = NSStringFromClass(w.class);
        if ([cn rangeOfString:@"RecordingIndicator" options:NSCaseInsensitiveSearch].location == NSNotFound) continue;
        for (UIView *v in w.subviews) {
            if (v.hidden || v.tag == KZ_CANVAS_TAG) continue;
            v.hidden = YES;
            [gIndHidden addObject:v];
            if (gIndHidden.count < 12)
                PLog(@"[ind] 隐藏 %@ (%.0fx%.0f)", NSStringFromClass(v.class),
                     CGRectGetWidth(v.bounds), CGRectGetHeight(v.bounds));
        }
    }
}

static void KZCanvasStop(void);
static void KZCanvasStart(void);

// 60fps：读"呈现层"的实时 frame，跟着岛自己的弹簧动画走，不会慢半拍
static void KZCanvasStep(CADisplayLink *link) {
    (void)link;
    if (!cEnabled || !cCanvasOn || !cGateOK || KZPrefBool(@"replaceMode", YES)) { KZRemoveCanvas(); return; }

    UIView *pill = KZPillOfHosts();
    if (!pill || !pill.window) {
        if (gCanvas && (CACurrentMediaTime() - gCanvasLastSeen) > 0.6) KZRemoveCanvas();
        return;
    }
    gCanvasLastSeen = CACurrentMediaTime();
    if (!KZShownUpChain(pill)) { KZRemoveCanvas(); return; }

    CALayer *pl = (CALayer *)[pill.layer presentationLayer];
    CGRect r = pl ? pl.frame : pill.layer.frame;   // 已经是父视图坐标系
    UIView *box = pill.superview;
    if (!box) { KZRemoveCanvas(); return; }

    CGFloat h = CGRectGetHeight(r);
    if (h < 10 || h > 200 || CGRectGetWidth(r) < 10) { KZRemoveCanvas(); return; }

    if (pill != gLastPill) {
        gLastPill = pill;
        PLog(@"[canvas] 容器 %@ %.0fx%.0f @(%.0f,%.0f)",
             NSStringFromClass(pill.class), CGRectGetWidth(r), h, CGRectGetMinX(r), CGRectGetMinY(r));
    }

    // 左边界 = 容器左边 + 遮挡补偿，再往左拉 extraL；右边界往右拉 extraR
    CGFloat visLeft = CGRectGetMinX(r) + cPad;
    CGFloat visW = CGRectGetMaxX(r) - visLeft;
    if (visW < 24) { KZRemoveCanvas(); return; }
    // 只在左边延长：右边完全交给系统，形状/过渡/计时都是原装的
    double eL = cExtraL;
    if (eL < 1.0) { KZRemoveCanvas(); return; }
    CGFloat overlap = 26.0;                       // 右端往岛里多盖一点，接缝藏在黑色里
    if (overlap > visW * 0.5) overlap = visW * 0.5;
    CGFloat x = visLeft - eL;
    CGRect f = CGRectMake(x, CGRectGetMinY(r), eL + overlap, h);

    if (!gCanvas || gCanvas.superview != box) {
        KZRemoveCanvas();
        gCanvas = [[KZCanvasView alloc] initWithFrame:f];
        gCanvas.tag = KZ_CANVAS_TAG;
        gCanvas.backgroundColor = [UIColor blackColor];
        gCanvas.userInteractionEnabled = NO;
        gCanvas.clipsToBounds = YES;
        gCanvas.layer.cornerCurve = kCACornerCurveCircular;
        gCanvas.alpha = 0.0;      // 从 0 淡入，避免倒计时一结束"蹦"出来
        [box insertSubview:gCanvas aboveSubview:pill];   // 盖在岛（含它自己的内容）上面
        PLog(@"[canvas] 建 %.0fx%.0f @(%.0f,%.0f) 可视=%.0f 左加=%.0f 右加=%.0f",
             CGRectGetWidth(f), h, x, CGRectGetMinY(r), visW, eL, 0.0);
    }
    gCanvas.frame = f;
    gCanvas.layer.cornerRadius = h / 2.0;
    // 容器里有一层比容器大一圈的 UIView（-10,-1 145x49），那就是暂停时看到的"阴影"，直接藏掉
    for (UIView *sv in pill.subviews) {
        if (sv == gCanvas) continue;
        if (CGRectGetWidth(sv.frame) > CGRectGetWidth(pill.bounds) + 2 ||
            CGRectGetHeight(sv.frame) > CGRectGetHeight(pill.bounds) + 2) sv.hidden = YES;
    }

    // 岛变高（展开成大面板）或系统把岛压暗时淡出
    CGFloat eff = 1.0;
    UIView *cur = pill;
    NSInteger hops = 0;
    while (cur && hops++ < 20) { eff *= cur.alpha; cur = cur.superview; }
    if (pill.window) eff *= pill.window.alpha;
    CGFloat target = (h > 54 || eff < 0.55) ? 0.0 : 1.0;
    if (fabs(gCanvas.alpha - target) > 0.02) {
        [UIView animateWithDuration:0.14 delay:0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{ gCanvas.alpha = target; } completion:nil];
    }
    if (box.subviews.lastObject != (UIView *)gCanvas) [box bringSubviewToFront:gCanvas];

    CGFloat W = CGRectGetWidth(f);
    CGFloat inset = 8.0;
    CGFloat sideL = KZClamp(24.0 * cScale, 8, MAX(h - 2, 8));
    // 素材坐标必须夹在画布里面，否则 offX 一推就被 clipsToBounds 裁没
    CGFloat maxL = MAX(0.0, W - sideL);
    CGFloat ly = KZClamp((h - sideL) / 2.0 + cOffY, 0, MAX(0.0, h - sideL));

    // ---- 左端素材 ----
    if (!gCanvas.eyeL) {
        KZEyeDot *e = KZMakeEye(sideL);
        gCanvas.eyeL = e;
        e.alpha = 0.0;
        [gCanvas addSubview:e];
        [UIView animateWithDuration:0.18 animations:^{ e.alpha = 1.0; }];
    }
    KZEyeDot *L = gCanvas.eyeL;
    L.frame = CGRectMake(KZClamp(inset + cOffX, 0, maxL), ly, sideL, sideL);
    L.hidden = NO;
    L.layer.cornerRadius = sideL / 2.0;
    L.img.frame = L.bounds;

}

@interface KZCanvasDriver : NSObject
- (void)step:(CADisplayLink *)link;
@end

@implementation KZCanvasDriver
- (void)step:(CADisplayLink *)link { KZCanvasStep(link); }
@end

static void KZCanvasStart(void) {
    if (gLink) return;
    KZLoadCfg();
    gDriver = [KZCanvasDriver new];
    gLink = [CADisplayLink displayLinkWithTarget:gDriver selector:@selector(step:)];
    [gLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    PLog(@"[canvas] 驱动启动");
}

static void KZCanvasStop(void) {
    if (gLink) { [gLink invalidate]; gLink = nil; PLog(@"[canvas] 驱动停止"); }
    gDriver = nil;
    KZRemoveCanvas();
}

#pragma mark - 图层诊断

static NSInteger gTreeLines = 0;

static void KZTreeWalk(UIView *v, NSInteger depth, NSMutableString *out) {
    if (!v || depth > 14 || gTreeLines > 700) return;
    gTreeLines++;
    CGRect f = v.frame;
    NSString *cn = NSStringFromClass(v.class);
    if (cn.length > 46) cn = [cn substringToIndex:46];
    [out appendFormat:@"%*s%@ (%.0f,%.0f %.0fx%.0f) a=%.2f z=%.0f%@%@\n",
        (int)(depth * 2), "", cn,
        f.origin.x, f.origin.y, f.size.width, f.size.height,
        v.alpha, v.layer.zPosition,
        v.hidden ? @" HIDDEN" : @"",
        (v.tag == KZ_CANVAS_TAG) ? @" <== CANVAS" : @""];
    for (UIView *sub in v.subviews) KZTreeWalk(sub, depth + 1, out);
}

static void KZDumpAll(void) {
    gTreeLines = 0;
    NSMutableString *out = [NSMutableString string];
    UIView *pill = KZPillOfHosts();
    UIWindow *pw = pill.window;
    [out appendFormat:@"-- 窗口 --\n"];
    NSInteger wcount = 0;
    for (UIWindow *w in KZAllWindows()) {
        NSString *cn = NSStringFromClass(w.class);
        if (cn.length > 34) continue;            // 跳过一堆超长内部窗口名，太占篇幅
        if (wcount++ > 14) { [out appendFormat:@"...(窗口太多，省略)\n"]; break; }
        [out appendFormat:@"%@ L=%.0f%s\n", cn, w.windowLevel, (w == pw) ? " <=岛所在" : ""];
    }
    if (pill) {
        [out appendFormat:@"-- 岛祖先链 --\n"];
        UIView *cur = pill;
        NSInteger d = 0;
        while (cur && d++ < 12) {
            CGRect fr = cur.frame;
            [out appendFormat:@"%*s%@ (%.0f,%.0f %.0fx%.0f) a=%.2f z=%.0f\n", (int)(d * 2), "",
                NSStringFromClass(cur.class), fr.origin.x, fr.origin.y, fr.size.width, fr.size.height,
                cur.alpha, cur.layer.zPosition];
            cur = cur.superview;
        }
        [out appendFormat:@"-- 岛父视图子树 --\n"];
        KZTreeWalk(pill.superview ?: pill.window, 1, out);
    }
    PLog(@"[tree]\n%@", out);
    KZFlush();
}


#pragma mark - hooks

static id (*origLeading)(id, SEL);
static id kzLeading(id self, SEL _cmd) {
    id v = nil;
    @try { v = origLeading ? origLeading(self, _cmd) : nil; } @catch (...) {}
    if (KZIsRecording(self)) {
        if (KZPrefBool(@"replaceMode", YES)) {
            if (KZEyeAllowed()) { KZEyeDot *e = KZEyeFor(self); if (e) return e; }
        } else if ([v isKindOfClass:[UIView class]]) {
            KZInjectInto((UIView *)v, @"leadingView");
        }
    }
    return v;
}
static id (*origExpLeading)(id, SEL);
static id kzExpLeading(id self, SEL _cmd) {
    id v = nil;
    @try { v = origExpLeading ? origExpLeading(self, _cmd) : nil; } @catch (...) {}
    if (KZIsRecording(self) && [v isKindOfClass:[UIView class]]) KZInjectInto((UIView *)v, @"expandedLeadingView");
    return v;
}
static id (*origMinimal)(id, SEL);
static id kzMinimal(id self, SEL _cmd) {
    id v = nil;
    @try { v = origMinimal ? origMinimal(self, _cmd) : nil; } @catch (...) {}
    if (KZIsRecording(self)) {
        if (KZPrefBool(@"replaceMode", YES)) {
            if (KZEyeAllowed()) { KZEyeDot *e = KZEyeFor(self); if (e) return e; }
        } else if ([v isKindOfClass:[UIView class]]) {
            KZInjectInto((UIView *)v, @"minimalView");
        }
    }
    return v;
}


static CGSize (*origSizeFit)(id, SEL, CGSize, UIView *, long long);
static CGSize kzSizeFit(id self, SEL _cmd, CGSize avail, UIView *pv, long long mode) {
    CGSize r = CGSizeZero;
    @try { r = origSizeFit ? origSizeFit(self, _cmd, avail, pv, mode) : CGSizeZero; } @catch (...) {}
    @try {
        if (pv && [pv isKindOfClass:[KZEyeDot class]]) {
            CGSize s = ((UIView *)pv).bounds.size;
            if (s.width > 0 && s.height > 0) {
                if (s.width > r.width) r.width = s.width;
                if (s.height > r.height) r.height = s.height;
                PLog(@"[replace] sizeFit %.0fx%.0f -> %.0fx%.0f mode=%lld", s.width, s.height, r.width, r.height, mode);
            }
        }
    } @catch (...) {}
    return r;
}

static BOOL gHooked = NO;
static void KZInstall(void) {
    if (gHooked) return;
    Class c = NSClassFromString(@"SBSystemApertureSceneElement");
    if (!c) { KZOnce(@"noclass", @"[hook] 找不到 SBSystemApertureSceneElement"); return; }
    int n = 0;
    SEL s1 = NSSelectorFromString(@"leadingView");
    SEL s2 = NSSelectorFromString(@"expandedLeadingView");
    SEL s3 = NSSelectorFromString(@"minimalView");
    SEL s6 = NSSelectorFromString(@"sizeThatFitsSize:forProvidedView:inLayoutMode:");
    if ([c instancesRespondToSelector:s1]) { MSHookMessageEx(c, s1, (IMP)kzLeading, (IMP *)&origLeading); n++; }
    if ([c instancesRespondToSelector:s2]) { MSHookMessageEx(c, s2, (IMP)kzExpLeading, (IMP *)&origExpLeading); n++; }
    if ([c instancesRespondToSelector:s3]) { MSHookMessageEx(c, s3, (IMP)kzMinimal, (IMP *)&origMinimal); n++; }
    if ([c instancesRespondToSelector:s6]) { MSHookMessageEx(c, s6, (IMP)kzSizeFit, (IMP *)&origSizeFit); n++; }
    if (n) { gHooked = YES; PLog(@"[hook] hook 了 %d 个方法", n); }
}

#pragma mark - 保活 / 清理

static NSTimer *gTimer = nil;
static BOOL gWasActive = NO;
static double gLastActiveAt = 0;

// 递归扫全窗口，把所有 tag==KZ_EYE_TAG 的视图摘掉（不依赖 gHosts 记录）
static void KZSweepEyes(UIView *v, NSInteger depth) {
    if (!v || depth > 24) return;
    for (UIView *s in [v.subviews copy]) {
        if (s.tag == KZ_EYE_TAG) { [s removeFromSuperview]; continue; }
        if (s.tag == KZ_CANVAS_TAG) continue;
        KZSweepEyes(s, depth + 1);
    }
}
static void KZRemoveAllEyes(void) {
    KZCanvasStop();
    for (UIWindow *w in KZAllWindows()) KZSweepEyes(w, 0);
    [gHosts removeAllObjects];
    if (gLeadingPills) [gLeadingPills removeAllObjects];
}

static void KZTick(void) {
    KZInstall();
    // 图层诊断：设置页按一下就导一次（不依赖录屏状态）
    {
        static double lastReq = -1;
        double req = KZPrefNum(@"dumpReq", 0);
        if (lastReq < 0) lastReq = req;
        else if (req != lastReq) { lastReq = req; KZDumpAll(); }
    }


    // 总开关：关掉立刻清除；重新打开立刻重扫注入
    static BOOL gSwitchWasOn = YES;
    BOOL on = KZPrefBool(@"enabled", YES);
    if (!on) {
        if (gSwitchWasOn) {
            gSwitchWasOn = NO;
            KZRemoveAllEyes();
            PLog(@"[switch] 总开关关闭，已移除全部素材");
        }
        return;
    }
    if (!gSwitchWasOn) {
        gSwitchWasOn = YES;
        gSeen = nil;
        PLog(@"[switch] 总开关开启，重新注入");
        if (KZRecordingActive()) KZScanAccessories();
    }

    BOOL active = KZRecordingActive();
    double now = CACurrentMediaTime();
    KZLoadCfg();
    if (active) KZCanvasStart();
    KZHideIndicator(active);

    if (active) {
        gLastActiveAt = now;
        if (!gWasActive) {
            gWasActive = YES;
            gActiveSince = now;
            gSeen = nil;
            if (gLeadingPills) [gLeadingPills removeAllObjects];
            PLog(@"[state] 录屏开始 cap=%d rec=%d gate=%.1f/0.35", (int)KZCaptured(), (int)KZRecorderRecording(), gEyeGate);
        }
    } else if (gWasActive && (now - gLastActiveAt) > 3.0) {
        // 连续 3 秒都检测不到录屏才算结束 —— 暂停时 isCaptured 会短暂掉一下，不能立刻清
        gWasActive = NO;
        gActiveSince = 0;
        gSeen = nil;
        if (gHosts && gHosts.count) {
            for (UIView *h in [[gHosts allObjects] copy]) {
                for (UIView *s in [h.subviews copy]) {
                    if (s.tag == KZ_EYE_TAG) [s removeFromSuperview];
                }
            }
            [gHosts removeAllObjects];
            if (gLeadingPills) [gLeadingPills removeAllObjects];
            KZOnce(@"clean", @"[inject] 录屏结束，已移除素材");
        }
        KZCanvasStop();
        KZHideIndicator(NO);
        PLog(@"[state] captured=0");
        return;
    }

    if (!gWasActive) return;

    // 倒计时没走完，什么都不做（但 host 已经在 KZInjectInto 里登记过了）
    if (!KZEyeAllowed()) return;

    // 每 tick 主动扫描并注入：不依赖系统再次调用 getter

    KZRescanInject();
    if (gHosts) {
        for (UIView *h in [[gHosts allObjects] copy]) {
            if (!h.window) continue;
            KZInjectInto(h, @"tick");
        }
    }
}

// 改设置：原地刷新（不销毁，避免素材消失）
static void KZReapply(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        gSeen = nil;
        if (!KZPrefBool(@"enabled", YES)) {
            KZRemoveAllEyes();
            PLog(@"[switch] 通知：总开关关闭，已移除全部素材");
            return;
        }
        if (gHosts && KZEyeAllowed()) {
            for (UIView *h in [[gHosts allObjects] copy]) {
                KZInjectInto(h, @"reapply");
            }
        }
        KZLoadCfg();
        if (KZRecordingActive()) KZCanvasStart(); else KZCanvasStop();
        static NSString *lastApply = nil;
        NSString *curApply = [NSString stringWithFormat:@"%.2f|%.1f|%.1f|%.2f|%ld",
                              KZPrefNum(@"scale", 1.0), KZPrefNum(@"offX", 0.0), KZPrefNum(@"offY", 0.0),
                              KZPrefNum(@"duration", 1.5), (long)KZPreset()];
        if (![curApply isEqualToString:lastApply ?: @""]) {
            lastApply = curApply;
        static double lastApplyLog = 0;
        double nowLog = CACurrentMediaTime();
        if (nowLog - lastApplyLog < 0.5) return;
        lastApplyLog = nowLog;
        PLog(@"[apply] scale=%.2f offX=%.1f offY=%.1f dur=%.2f preset=%ld",
             KZPrefNum(@"scale", 1.0), KZPrefNum(@"offX", 0.0), KZPrefNum(@"offY", 0.0),
             KZPrefNum(@"duration", 1.5), (long)KZPreset());
        }
    });
}
static void KZNotifyCB(CFNotificationCenterRef c, void *o, CFStringRef n, const void *ob, CFDictionaryRef i) {
    KZReapply();
}

%ctor {
    {
        Dl_info di; NSString *path = @"?";
        if (dladdr((void *)&KZTick, &di) && di.dli_fname) path = [NSString stringWithUTF8String:di.dli_fname];
        PLog(@"ctor v" KZ_VER " (fast gate, file import, dumpV) dylib=%@", path);
    }
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, KZNotifyCB,
                                    CFSTR(KZ_NOTIFY), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        KZInstall();
        if (!gTimer || !gTimer.valid) {
            gTimer = [NSTimer scheduledTimerWithTimeInterval:0.12 repeats:YES block:^(NSTimer *t) {
                @try { KZTick(); } @catch (NSException *e) { PLog(@"[tick] %@", e.reason); }
            }];
            [[NSRunLoop mainRunLoop] addTimer:gTimer forMode:NSRunLoopCommonModes];
        }
    });
}
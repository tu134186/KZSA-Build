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
#define KZ_VER "5.59"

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
// 呼吸闪烁
@property (nonatomic) BOOL breatheOn;
@property (nonatomic) BOOL breatheWhole;   // YES=整个素材呼吸；NO=只有图案呼吸（黑底不透明）
@property (nonatomic) BOOL dotHidden;      // 系统红点确实被藏掉了才敢整体透明
@property (nonatomic) double breatheDur;   // 单程时长（秒）
@property (nonatomic) double breatheMin;   // 最暗透明度 0.02~1.0
@end

@implementation KZEyeDot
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

// 呼吸：默认整个素材一起透明度脉动，模仿系统录屏红点。
// 如果原生红点没被藏掉（hideDot=NO），就只能让图案呼吸、黑底保持不透明，
// 否则底下系统的红点会透上来，出现「两种颜色」。
- (void)kzBreatheSync {
    BOOL on = KZPrefBool(@"breathe", YES);
    BOOL whole = KZPrefBool(@"hideDot", YES) && self.dotHidden;
    double dur = KZPrefNum(@"breatheDur", 0.5);
    if (dur < 0.10) dur = 0.10;
    if (dur > 3.00) dur = 3.00;
    double minA = KZPrefNum(@"breatheMin", 0.30);
    if (minA < 0.02) minA = 0.02;
    if (minA > 1.00) minA = 1.00;

    CALayer *target = whole ? self.layer : self.img.layer;
    BOOL changed = (on != self.breatheOn)
                || (whole != self.breatheWhole)
                || fabs(dur - self.breatheDur) > 0.001
                || fabs(minA - self.breatheMin) > 0.001;
    if (!changed) {
        if (!on) return;
        if ([target animationForKey:@"kzbreathe"]) return;
    }
    self.breatheOn = on;
    self.breatheWhole = whole;
    self.breatheDur = dur;
    self.breatheMin = minA;

    [self.layer removeAnimationForKey:@"kzbreathe"];
    [self.img.layer removeAnimationForKey:@"kzbreathe"];

    if (!on) {
        self.layer.opacity = 1.0;
        self.img.layer.opacity = 1.0;
        return;
    }
    CABasicAnimation *b = [CABasicAnimation animationWithKeyPath:@"opacity"];
    b.fromValue = @(1.0);
    b.toValue = @(minA);
    b.duration = dur;
    b.autoreverses = YES;
    b.repeatCount = INFINITY;
    b.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    b.removedOnCompletion = NO;
    b.fillMode = kCAFillModeForwards;
    // 新建素材时先让 0.18s 淡入走完，两个 opacity 动画不打架
    b.beginTime = CACurrentMediaTime() + 0.20;
    [target addAnimation:b forKey:@"kzbreathe"];
}
@end

#pragma mark - 隐藏系统原红点

static NSHashTable *gHiddenByUs = nil;

// 判断这一支子树里有没有文字（计时器是 UILabel，不能连它一起藏）
static BOOL KZHasLabelInside(UIView *v, NSInteger depth) {
    if (!v || depth > 5) return NO;
    if ([v isKindOfClass:[UILabel class]]) return YES;
    for (UIView *s in v.subviews) {
        if (KZHasLabelInside(s, depth + 1)) return YES;
    }
    return NO;
}

// 把宿主里除素材以外的原生内容隐藏（保留文字层）。
// 素材整体呼吸时要靠这层保证底下不会透出系统红点。
static NSInteger KZHideSystemContent(UIView *host, UIView *eye) {
    if (!host) return 0;
    if (!gHiddenByUs) gHiddenByUs = [NSHashTable weakObjectsHashTable];
    BOOL want = KZPrefBool(@"hideDot", YES);
    NSInteger n = 0;
    for (UIView *s in [host.subviews copy]) {
        if (s == eye || s.tag == KZ_EYE_TAG) continue;
        if (KZHasLabelInside(s, 0)) continue;      // 计时文字留着
        if (want) {
            if (!s.hidden) s.hidden = YES;
            [gHiddenByUs addObject:s];
            n++;
        } else if ([gHiddenByUs containsObject:s]) {
            s.hidden = NO;
            [gHiddenByUs removeObject:s];
        }
    }
    return n;
}

static void KZRestoreHiddenContent(void) {
    if (!gHiddenByUs) return;
    for (UIView *v in [gHiddenByUs allObjects]) {
        @try { v.hidden = NO; } @catch (...) {}
    }
    [gHiddenByUs removeAllObjects];
}

// 尺寸：不再受宿主高度限制（1.42 实测证明祖先不裁剪），允许溢出到岛外
static CGFloat KZEyeSide(void) {
    double sc = KZPrefNum(@"scale", 1.0);
    if (sc < 0.05) sc = 1.0;
    if (sc > 3.0) sc = 3.0;
    CGFloat side = 24.0 * sc;
    if (side < 8) side = 8;
    if (side > 46) side = 46;      // 展开态岛高约 44，再大就超出硬件合理范围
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
static void KZLayoutEye(KZEyeDot *eye, UIView *host) {
    if (!eye || !host) return;
    CGRect b = host.bounds;
    CGFloat side = KZEyeSide();
    double offx = KZPrefNum(@"offX", 0.0);
    double offy = KZPrefNum(@"offY", 0.0);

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

    [eye kzBreatheSync];
}

#pragma mark - 独立 element（2.00 实验）
// 参照 IslandSwipe（iOS 16.5.1 反汇编）的用法：
//   -[SBSystemApertureViewController registerElement:] 注册，
//   系统会来要 leadingView/trailingView/minimalView，
//   布局由 SAUILayoutSpecifyingOverrider 控制。

@class KZElementProvider;
static __weak id gApertureVC = nil;
static id gElementAssertion = nil;
static KZElementProvider *gElementProvider = nil;   // 强引用：系统会一直握着它，不能被 ARC 回收

@interface KZLayoutPreference : NSObject
@property (nonatomic) NSInteger preferredLayoutMode;
@property (nonatomic) NSInteger minimumLayoutMode;
@property (nonatomic) NSInteger maximumSupportedLayoutMode;
@property (nonatomic) NSInteger layoutMode;
@end

@implementation KZLayoutPreference
- (instancetype)init {
    self = [super init];
    if (self) {
        _preferredLayoutMode = 2;
        _minimumLayoutMode = 1;
        _maximumSupportedLayoutMode = 3;
        _layoutMode = 2;
    }
    return self;
}
- (NSString *)description { return @"KZLayoutPreference(mode 2)"; }
- (id)copyWithZone:(NSZone *)zone {
    KZLayoutPreference *c = [[KZLayoutPreference allocWithZone:zone] init];
    c.preferredLayoutMode = self.preferredLayoutMode;
    c.minimumLayoutMode = self.minimumLayoutMode;
    c.maximumSupportedLayoutMode = self.maximumSupportedLayoutMode;
    c.layoutMode = self.layoutMode;
    return c;
}
@end

@interface KZViewProvider : NSObject
@property (nonatomic, strong) KZEyeDot *leadEye;
@property (nonatomic, strong) KZEyeDot *trailEye;
@property (nonatomic, strong) KZEyeDot *minEye;
@property (nonatomic, weak) id element;
@property (nonatomic, strong) KZLayoutPreference *lmp;
@end

@implementation KZViewProvider
- (UIView *)leadingView {
    KZOnce(@"vp-lead", @"[vp] 系统来要 leadingView");
    if (!self.leadEye) self.leadEye = KZMakeEye(KZEyeSide());
    return self.leadEye;
}
- (UIView *)trailingView {
    KZOnce(@"vp-trail", @"[vp] 系统来要 trailingView");
    if (!self.trailEye) self.trailEye = KZMakeEye(KZEyeSide());
    return self.trailEye;
}
- (UIView *)minimalView {
    KZOnce(@"vp-min", @"[vp] 系统来要 minimalView");
    if (!self.minEye) self.minEye = KZMakeEye(KZEyeSide());
    return self.minEye;
}
- (NSInteger)preferredLayoutMode { return 2; }
- (NSInteger)minimumLayoutMode { return 1; }
- (NSInteger)maximumSupportedLayoutMode { return 3; }

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector {
    return [NSMethodSignature signatureWithObjCTypes:"v@:"];
}
- (void)forwardInvocation:(NSInvocation *)inv {
    KZOnce([@"vp-fwd-" stringByAppendingString:NSStringFromSelector(inv.selector)],
           [NSString stringWithFormat:@"[vp-fwd] %@", NSStringFromSelector(inv.selector)]);
    NSUInteger len = inv.methodSignature.methodReturnLength;
    if (len > 0) {
        void *buf = calloc(1, len);
        [inv setReturnValue:buf];
        free(buf);
    }
}
@end

@interface KZElementProvider : NSObject
@property (nonatomic, strong) KZViewProvider *vp;
@end

@implementation KZElementProvider
- (NSString *)clientIdentifier { return @"com.minis.kzsa"; }
- (NSString *)elementIdentifier { return @"com.minis.kzsa.independent"; }
- (NSString *)elementDescription { return @"写轮眼"; }
- (BOOL)hasIndicatorBehavior { return NO; }
- (BOOL)hasAlertBehavior { return NO; }
- (BOOL)hasActivityBehavior { return NO; }
- (void)setGestureHandler:(id)h { }

- (id)viewProvider {
    KZOnce(@"prov-vp", @"[vp] 系统来要 viewProvider");
    if (!self.vp) {
        self.vp = [[KZViewProvider alloc] init];
        self.vp.element = self;
    }
    return self.vp;
}

// 兜底
- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector {
    return [NSMethodSignature signatureWithObjCTypes:"v@:"];
}
- (void)forwardInvocation:(NSInvocation *)inv {
    KZOnce([@"fwd-" stringByAppendingString:NSStringFromSelector(inv.selector)],
           [NSString stringWithFormat:@"[fwd] 系统调用 %@", NSStringFromSelector(inv.selector)]);
    NSUInteger len = inv.methodSignature.methodReturnLength;
    if (len > 0) {
        void *buf = calloc(1, len);
        [inv setReturnValue:buf];
        free(buf);
    }
}
@end

static id KZApertureController(void) {
    @try {
        id app = [UIApplication sharedApplication];
        SEL cs = NSSelectorFromString(@"systemApertureControllerForMainDisplay");
        if ([app respondsToSelector:cs]) {
            id (*fn)(id, SEL) = (id (*)(id, SEL))objc_msgSend;
            return fn(app, cs);
        }
    } @catch (...) {}
    return nil;
}

static void KZElementModeTick(BOOL active) {
    if (active && !gElementAssertion) {
        if (!gApertureVC) { KZOnce(@"novc", @"[el] 还没拿到 controller，跳过"); return; }
        if (!gElementProvider) gElementProvider = [[KZElementProvider alloc] init];
        KZElementProvider *p = gElementProvider;
        id target = KZApertureController() ?: gApertureVC;
        @try {
            SEL regSel = NSSelectorFromString(@"registerElement:");
            id (*regFn)(id, SEL, id) = (id (*)(id, SEL, id))objc_msgSend;
            id a = regFn(target, regSel, p);
            gElementAssertion = a;
            PLog(@"[el] registerElement on %@ -> %@", NSStringFromClass([target class]),
                 a ? NSStringFromClass([a class]) : @"nil");
        } @catch (NSException *e) {
            PLog(@"[el] 注册异常: %@", e.reason);
        }
    } else if (!active && gElementAssertion) {
        @try { [gElementAssertion invalidate]; } @catch (...) {}
        gElementAssertion = nil;
        // provider 永不释放：系统在布局阶段还会来读 layoutModePreference，
        // 对象一释放就野指针（这是 4.00 崩溃的原因）
        PLog(@"[el] 已注销（provider 保留）");
    }
}

static void (*origElLayout)(id, SEL);
static void kzElLayout(id self, SEL _cmd) {
    @try { if (origElLayout) origElLayout(self, _cmd); } @catch (...) {}
    @try {
        if (!gApertureVC) {
            Class vc = NSClassFromString(@"SBSystemApertureViewController");
            if (vc && [self isKindOfClass:vc]) {
                gApertureVC = self;
                PLog(@"[el] 布局回调里拿到 controller %@", NSStringFromClass([self class]));
            }
        }
    } @catch (...) {}
}

static void (*origViewDidLoad)(id, SEL);
static void kzViewDidLoad(id self, SEL _cmd) {
    @try { if (origViewDidLoad) origViewDidLoad(self, _cmd); } @catch (...) {}
    @try {
        Class vc = NSClassFromString(@"SBSystemApertureViewController");
        if (vc && [self isKindOfClass:vc]) {
            gApertureVC = self;
            KZOnce(@"gotvc", @"[el] 拿到 SBSystemApertureViewController");
        }
    } @catch (...) {}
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
static BOOL KZIsOurActivity(id elem) {
    @try {
        NSString *client = nil;
        @try { client = [elem valueForKey:@"clientBundleIdentifier"]; } @catch (...) {}
        if (!client) {
            Ivar iv = class_getInstanceVariable([elem class], "_clientBundleIdentifier");
            if (iv) client = object_getIvar(elem, iv);
        }
        return [client isKindOfClass:[NSString class]] && [client containsString:@"com.minis.kzsa"];
    } @catch (...) {}
    return NO;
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
        // 5.54：倒计时期间就先把胶囊撑开，等素材出来时宽度已经够，不会缺角
        if (pill) {
            CGFloat want = 190.0;
            CGRect pf = pill.frame;
            if (pf.size.width > 100.0 && pf.size.width < want - 2.0) {
                CGFloat cx = CGRectGetMidX(pf);
                pf.origin.x = cx - want / 2.0;
                pf.size.width = want;
                [UIView animateWithDuration:0.25 animations:^{
                    pill.frame = pf;
                }];
                KZOnce(@"earlywiden", @"[cv] 提前撑开胶囊");
            }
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

static BOOL gActivityInject = NO;

static void KZInjectInto(UIView *host, NSString *slot) {
    if (!host) return;
    if (KZPrefBool(@"elementMode", NO)) return;   // 独立元素模式（默认关）：借用录屏槽位
    KZTrack(host);
    if (!KZPrefBool(@"enabled", YES)) return;
    if (!gActivityInject && !KZEyeAllowed()) return;    // 3-2-1 倒计时期间不动系统界面

    KZEyeDot *eye = nil;
    for (UIView *s in host.subviews) {
        if (s.tag == KZ_EYE_TAG && [s isKindOfClass:[KZEyeDot class]]) { eye = (KZEyeDot *)s; break; }
    }
    BOOL isNew = NO;
    if (!eye) {
        isNew = YES;
        eye = KZMakeEye(KZEyeSide());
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
    KZLayoutEye(eye, host);
    NSInteger hiddenN = KZHideSystemContent(host, eye);
    if (!KZPrefBool(@"hideDot", YES)) eye.dotHidden = NO;
    else if (hiddenN > 0) eye.dotHidden = YES;
    // 藏不到红点就自动退回「只闪图案」，保证永远不会串色
    [eye kzBreatheSync];

    UIView *pill = KZPillAncestor(host);
    if (pill) {
        if (!gLeadingPills) gLeadingPills = [NSHashTable weakObjectsHashTable];
        [gLeadingPills addObject:pill];
        if (isNew) { [pill setFrame:pill.frame]; }
    }
}

#pragma mark - hooks

static id (*origLeading)(id, SEL);
static id kzLeading(id self, SEL _cmd) {
    id v = nil;
    @try { v = origLeading ? origLeading(self, _cmd) : nil; } @catch (...) {}
    if ([v isKindOfClass:[UIView class]] && (KZIsRecording(self) || KZIsOurActivity(self))) {
        gActivityInject = KZIsOurActivity(self);
        KZInjectInto((UIView *)v, @"leadingView");
        gActivityInject = NO;
    };
    return v;
}
static id (*origExpLeading)(id, SEL);
static id kzExpLeading(id self, SEL _cmd) {
    id v = nil;
    @try { v = origExpLeading ? origExpLeading(self, _cmd) : nil; } @catch (...) {}
    if ([v isKindOfClass:[UIView class]] && (KZIsRecording(self) || KZIsOurActivity(self))) {
        gActivityInject = KZIsOurActivity(self);
        KZInjectInto((UIView *)v, @"expandedLeadingView");
        gActivityInject = NO;
    };
    return v;
}
static id (*origMinimal)(id, SEL);
static id kzMinimal(id self, SEL _cmd) {
    id v = nil;
    @try { v = origMinimal ? origMinimal(self, _cmd) : nil; } @catch (...) {}
    if ([v isKindOfClass:[UIView class]] && (KZIsRecording(self) || KZIsOurActivity(self))) {
        gActivityInject = KZIsOurActivity(self);
        KZInjectInto((UIView *)v, @"minimalView");
        gActivityInject = NO;
    };
    return v;
}

// 只对录屏 element 请求更宽的布局：拉长后左侧槽位右移，避开挖孔不裁角
static NSInteger (*origPref)(id, SEL);
static NSInteger kzPref(id self, SEL _cmd) {
    NSInteger v = 0;
    @try { v = origPref ? origPref(self, _cmd) : 0; } @catch (...) {}
    if (KZIsRecording(self)) {
        NSInteger out = MAX(v, 2);
        KZOnce([NSString stringWithFormat:@"pref-%ld", (long)out],
               [NSString stringWithFormat:@"[layout] preferred %ld -> %ld", (long)v, (long)out]);
        return out;
    }
    return v;
}
static NSInteger (*origMax)(id, SEL);
static NSInteger kzMax(id self, SEL _cmd) {
    NSInteger v = 0;
    @try { v = origMax ? origMax(self, _cmd) : 0; } @catch (...) {}
    if (KZIsRecording(self)) {
        NSInteger out = MAX(v, 3);
        KZOnce([NSString stringWithFormat:@"max-%ld", (long)out],
               [NSString stringWithFormat:@"[layout] max %ld -> %ld", (long)v, (long)out]);
        return out;
    }
    return v;
}

#pragma mark - ActivityKit 路线（5.00 诊断）

static void KZDumpMethods(NSString *name) {
    Class c = NSClassFromString(name);
    if (!c) { PLog(@"[ak] %@ 不存在", name); return; }
    unsigned int n = 0;
    Method *ms = class_copyMethodList(c, &n);
    NSMutableString *out = [NSMutableString string];
    for (unsigned int i = 0; i < n; i++) {
        NSString *sel = NSStringFromSelector(method_getName(ms[i]));
        if ([sel hasPrefix:@"init"] || [sel rangeOfString:@"Content"].location != NSNotFound
            || [sel rangeOfString:@"Descriptor"].location != NSNotFound
            || [sel rangeOfString:@"activity"].location != NSNotFound
            || [sel rangeOfString:@"Activity"].location != NSNotFound) {
            [out appendFormat:@"\n  %@", sel];
        }
    }
    free(ms);
    PLog(@"[ak] %@ 的相关方法:%@", name, out.length ? out : @" (无)");
}

static void KZDumpActivityKit(void) {
    KZDumpMethods(@"SBActivityItem");
    KZDumpMethods(@"ACActivityContentUpdate");
    KZDumpMethods(@"SBActivitySystemApertureElementObserver");
    KZDumpMethods(@"SBActivityManager");
    NSArray *names = @[
        @"ACActivityDescriptor", @"ACActivityContent", @"ACActivityContentUpdate",
        @"SBActivityItem", @"SBActivityManager", @"SBActivitySystemApertureElementObserver",
        @"ACActivityPresentationOptions", @"ACActivityPresentationDestination",
        @"SBSystemApertureSceneElement", @"SBSystemApertureController",
        @"SAUILayoutModePreference", @"SAUIPreferredLayoutModeAssertion"
    ];
    NSMutableString *out = [NSMutableString string];
    for (NSString *n in names) {
        Class c = NSClassFromString(n);
        [out appendFormat:@"\n  %@ = %@", n, c ? @"有" : @"无"];
    }
    PLog(@"[ak] 类存在性:%@", out);
}

#pragma mark - ActivityKit 创建 element（5.11）

static id KZMsg(id obj, NSString *selName, id a1) {
    SEL s = NSSelectorFromString(selName);
    return ((id (*)(id, SEL, id))objc_msgSend)(obj, s, a1);
}

static id KZMakePresentationOptions(void) {
    Class destCls = NSClassFromString(@"ACActivityPresentationDestination");
    NSMutableArray *dests = [NSMutableArray array];
    for (NSUInteger i = 0; i < 4; i++) {
        id d = ((id (*)(id, SEL, NSUInteger))objc_msgSend)([destCls alloc], sel_registerName("initWithDestination:"), i);
        if (d) [dests addObject:d];
    }
    Class optCls = NSClassFromString(@"ACActivityPresentationOptions");
    id opts = KZMsg([optCls alloc], @"initWithDestinations:", dests);
    // iOS 16.5 比 iOS 17 少几个 setter，逐个检查再调
    NSArray *setters = @[
        @"setUserDismissalAllowedOnLockScreen:",
        @"setShouldSuppressAlertContentOnLockScreen:",
        @"setShowsAuthorizationOptions:"
    ];
    for (NSString *name in setters) {
        SEL sel = NSSelectorFromString(name);
        if ([opts respondsToSelector:sel]) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(opts, sel, YES);
        } else {
            KZOnce([@"nosel-" stringByAppendingString:name],
                   [NSString stringWithFormat:@"[ak] 系统没有 %@，跳过", name]);
        }
    }
    return opts;
}


static id KZMakeActivityItem(void) {
    // 真实 Timer activity 的结构（5.41 dump 得到）：
    //   _identifier == _activityIdentifier == 同一个 UUID
    //   _platterTargetBundleIdentifier = com.apple.ClockAngel
    //   attributesType.attributesType = TimerActivityAttributes
    NSString *identifier = [[NSUUID UUID] UUIDString];
    NSString *bundle = @"com.minis.kzsa.app.widget";
    NSDate *date = [NSDate date];

    NSData *attributesData = [NSJSONSerialization dataWithJSONObject:@{@"kzsa": @"1"} options:0 error:nil];

    NSDictionary *proc = @{
        @"bundleIdentifier": bundle,
        @"canBypassActivityCountLimits": @NO,
        @"canContributeToAllActivities": @NO,
        @"canEndAllActivities": @NO,
        @"isAppIntentsExtension": @NO
    };
    NSDictionary *desc = @{
        @"attributesData": attributesData ?: [NSData data],
        @"attributesType": @{@"attributesType": @"KZSAWidgetAttributes"},
        @"createdDate": date,
        @"id": identifier,
        @"isEphemeral": @NO,
        @"platterTarget": @{@"widget": @{@"containingProcess": proc}},
        @"contentSources": @[
            @{@"process": @{@"target": proc}},
            @{@"sync": @{}}
        ],
        @"presentationOptions": @{
            @"destinations": @[
                @{@"lockscreen": @{}},
                @{@"systemAperture": @{}},
                @{@"banner": @{}},
                @{@"ambient": @{}}
            ],
            @"isUserDismissalAllowedOnLockScreen": @YES,
            @"shouldSuppressAlertContentOnLockScreen": @YES,
            @"showsAuthorizationOptions": @NO
        }
    };
    NSData *descData = [NSPropertyListSerialization dataWithPropertyList:desc
                                                                 format:NSPropertyListBinaryFormat_v1_0
                                                                options:0 error:nil];
    id opts = KZMakePresentationOptions();

    Class dCls = NSClassFromString(@"ACActivityDescriptor");
    id descriptor = ((id (*)(id, SEL, id, id, id, BOOL, id, id, NSUInteger))objc_msgSend)(
        [dCls alloc],
        sel_registerName("initWithIdentifier:target:presentationOptions:isEphemeral:createdDate:descriptorData:contentType:"),
        identifier, bundle, opts, NO, date, descData, (NSUInteger)0);
    if (!descriptor) { PLog(@"[ak] descriptor 创建失败"); return nil; }

    NSData *contentData = [NSJSONSerialization dataWithJSONObject:@{} options:0 error:nil];
    Class cCls = NSClassFromString(@"ACActivityContent");
    id content = ((id (*)(id, SEL, id, id, double))objc_msgSend)(
        [cCls alloc], sel_registerName("initWithContentData:staleDate:relevanceScore:"),
        contentData, nil, 0.0);

    // 关键修正：content update 的 identifier 必须是 activity UUID，不是 bundle id
    Class uCls = NSClassFromString(@"ACActivityContentUpdate");
    id update = ((id (*)(id, SEL, id, id, NSUInteger, id))objc_msgSend)(
        [uCls alloc], sel_registerName("initWithIdentifier:descriptor:state:content:"),
        identifier, descriptor, (NSUInteger)2, content);

    (void)update;   // iOS 16.5 的 SBActivityItem 不用 contentUpdate
    Class iCls = NSClassFromString(@"SBActivityItem");
    id item = nil;
    SEL itemSel = NSSelectorFromString(@"initWithIdentifier:descriptor:relevanceScore:");
    if ([iCls instancesRespondToSelector:itemSel]) {
        item = ((id (*)(id, SEL, id, id, double))objc_msgSend)([iCls alloc], itemSel, identifier, descriptor, 0.0);
    }
    PLog(@"[ak] 构造完成 id=%@ item=%@", identifier, item ? @"ok" : @"nil");
    return item;
}

static void KZCreateActivityElement(void) {
    @try {
        id mgr = ((id (*)(Class, SEL))objc_msgSend)(NSClassFromString(@"SBActivityManager"), sel_registerName("sharedInstance"));
        if (!mgr) { PLog(@"[ak] 没有 SBActivityManager"); return; }
        Ivar iv = class_getInstanceVariable([mgr class], "_observers");
        NSHashTable *obs = iv ? object_getIvar(mgr, iv) : nil;
        Class obsCls = NSClassFromString(@"SBActivitySystemApertureElementObserver");
        id observer = nil;
        for (id o in obs) {
            if ([o isKindOfClass:obsCls]) { observer = o; break; }
        }
        if (!observer) { PLog(@"[ak] 没有 activity observer"); return; }

        id item = KZMakeActivityItem();
        if (!item) return;
        // 系统预检查：能不能为这个 item 注册元素
        SEL canSel = NSSelectorFromString(@"_canRegisterElementForActivityItem:");
        if ([observer respondsToSelector:canSel]) {
            BOOL can = ((BOOL (*)(id, SEL, id))objc_msgSend)(observer, canSel, item);
            PLog(@"[ak] canRegister=%d", (int)can);
        }
        ((void (*)(id, SEL, id, id))objc_msgSend)(observer,
            sel_registerName("_createAndActivateElementForActivityItem:completion:"),
            item, ^void(BOOL success) {
                PLog(@"[ak] 创建活动 %@", success ? @"成功" : @"失败");
            });
        PLog(@"[ak] 已调用 _createAndActivateElementForActivityItem");
    } @catch (NSException *e) {
        PLog(@"[ak] 异常: %@", e.reason);
    }
}

#pragma mark - 观察已注册元素（5.21）

static void KZDumpRegisteredElements(void) {
    @try {
        id app = [UIApplication sharedApplication];
        SEL cs = NSSelectorFromString(@"systemApertureControllerForMainDisplay");
        if (![app respondsToSelector:cs]) { PLog(@"[reg] 没有 controller 方法"); return; }
        id ctrl = ((id (*)(id, SEL))objc_msgSend)(app, cs);
        Ivar iv = class_getInstanceVariable([ctrl class], "_systemApertureViewController");
        id vc = iv ? object_getIvar(ctrl, iv) : nil;
        if (!vc) { PLog(@"[reg] 没有 vc"); return; }
        Ivar iv2 = class_getInstanceVariable([vc class], "_systemApertureManager");
        id mgr = iv2 ? object_getIvar(vc, iv2) : nil;
        if (!mgr) { PLog(@"[reg] 没有 manager"); return; }
        NSArray *els = ((id (*)(id, SEL))objc_msgSend)(mgr, NSSelectorFromString(@"registeredElements"));
        NSMutableString *out = [NSMutableString string];
        [out appendFormat:@" (%lu 个)", (unsigned long)els.count];
        for (id e in els) {
            [out appendFormat:@"\n--- %@", NSStringFromClass([e class])];
            for (NSString *k in @[@"elementIdentifier", @"clientIdentifier", @"elementDescription"]) {
                @try {
                    id v = [e valueForKey:k];
                    if (v) [out appendFormat:@" %@=%@", k, v];
                } @catch (...) {}
            }
            @try {
                id scene = [e valueForKey:@"scene"];
                if (scene) {
                    [out appendFormat:@" scene=%@", NSStringFromClass([scene class])];
                    @try {
                        id proc = [scene valueForKey:@"clientProcess"];
                        if (proc) [out appendFormat:@" proc=%@", [proc valueForKey:@"bundleIdentifier"]];
                    } @catch (...) {}
                }
            } @catch (...) {}
        }
        PLog(@"[reg] 已注册元素:%@", out);
    } @catch (NSException *ex) {
        PLog(@"[reg] 异常 %@", ex.reason);
    }
}

#pragma mark - 定位方法所属类（5.23）

static void KZFindSelector(NSString *selName) {
    @try {
        SEL sel = NSSelectorFromString(selName);
        NSArray *names = @[
            @"SBSystemApertureViewController",
            @"SBSystemApertureController",
            @"SAUISystemApertureManager",
            @"SBSystemApertureContainerView",
            @"_SBSystemApertureContainerView",
            @"_SBSystemApertureContainerViewContentView",
            @"SAUIElementView",
            @"SBSystemApertureSceneElement",
            @"SBSystemApertureSceneElementAccessoryView"
        ];
        NSMutableString *out = [NSMutableString string];
        for (NSString *n in names) {
            Class c = NSClassFromString(n);
            if (!c) continue;
            if ([c instancesRespondToSelector:sel]) [out appendFormat:@" %@", n];
        }
        PLog(@"[find] %@ 属于:%@", selName, out.length ? out : @" (候选类里没有)");
    } @catch (...) {}
}

static void KZFindAPIs(void) {
    KZFindSelector(@"addStaticElement:");
    KZFindSelector(@"_addStaticElement:");
    KZFindSelector(@"addElement:");
    KZFindSelector(@"layoutSubviews");
}

#pragma mark - dump 完整方法列表（5.25）

static void KZDumpMethodsFiltered(NSString *name) {
    @try {
        Class c = NSClassFromString(name);
        if (!c) { PLog(@"[m] %@ 不存在", name); return; }
        unsigned int n = 0;
        Method *ms = class_copyMethodList(c, &n);
        NSMutableString *out = [NSMutableString string];
        for (unsigned int i = 0; i < n; i++) {
            NSString *sel = NSStringFromSelector(method_getName(ms[i]));
            if ([sel rangeOfString:@"Static"].location != NSNotFound
                || [sel rangeOfString:@"Element"].location != NSNotFound
                || [sel rangeOfString:@"add"].location != NSNotFound
                || [sel rangeOfString:@"Add"].location != NSNotFound) {
                [out appendFormat:@"\n  %@", sel];
            }
        }
        free(ms);
        PLog(@"[m] %@:%@", name, out.length ? out : @" (无匹配)");
    } @catch (...) {}
}

static void KZDumpAllMethods(void) {
    KZDumpMethodsFiltered(@"SBSystemApertureViewController");
    KZDumpMethodsFiltered(@"SBSystemApertureController");
    KZDumpMethodsFiltered(@"SAUISystemApertureManager");
    KZDumpMethodsFiltered(@"SBSystemApertureContainerView");
}

#pragma mark - 容器归属诊断（5.26）

static BOOL KZViewHasEye(UIView *v, NSInteger depth) {
    if (!v || depth > 10) return NO;
    if (v.tag == KZ_EYE_TAG) return YES;
    for (UIView *s in v.subviews) if (KZViewHasEye(s, depth + 1)) return YES;
    return NO;
}

// 5.48：只改 bounds 宽度（比 frame 温和，不动位置），目标是让胶囊变长
static void (*origCVLayout)(id, SEL);
// 5.50: hook container setFrame to widen
static void (*origCVSetFrame)(id, SEL, CGRect);
static void kzCVSetFrame(id self, SEL _cmd, CGRect f) {
    @try {
        UIView *v = (UIView *)self;
        if (f.size.width > 100.0 && f.size.width < 300.0 && KZViewHasEye(v, 0)) {
            CGFloat want = 190.0;
            if (f.size.width < want - 2.0) {
                CGFloat cx = CGRectGetMidX(f);
                f.origin.x = cx - want / 2.0;
                f.size.width = want;
                KZOnce(@"cvf", @"[cv] setFrame wide");
            }
        }
    } @catch (...) {}
    if (origCVSetFrame) origCVSetFrame(self, _cmd, f);
}

static void kzCVLayout(id self, SEL _cmd) {
    @try { if (origCVLayout) origCVLayout(self, _cmd); } @catch (...) {}
    @try {
        UIView *v = (UIView *)self;
        CGFloat w = CGRectGetWidth(v.bounds);
        if (w > 100.0) {
            PLog(@"[cv] 宽%.0f eye=%d", w, KZViewHasEye(v, 0) ? 1 : 0); /*
                   */
        }
    } @catch (...) {}
    @try {
        UIView *v = (UIView *)self;
        if (KZViewHasEye(v, 0)) {
            CGRect f = v.frame;
            if (f.size.width > 100.0 && f.size.width < 188.0) {
                f.origin.x = CGRectGetMidX(f) - 95.0;
                f.size.width = 190.0;
                v.frame = f;
                KZOnce(@"cvw", @"[cv] layoutSubviews 内改宽 190");
            }
        }
    } @catch (...) {}
}

#pragma mark - 活动门槛诊断（5.31）

static BOOL (*origShouldHandle)(id, SEL, id);
static BOOL kzShouldHandle(id self, SEL _cmd, id item) {
    BOOL r = NO;
    @try { r = origShouldHandle ? origShouldHandle(self, _cmd, item) : NO; } @catch (...) {}
    PLog(@"[ak] _shouldHandleActivityItem = %d", (int)r);
    return r;
}

static void (*origBlocked)(id, SEL, id);
static void kzBlocked(id self, SEL _cmd, id item) {
    @try { PLog(@"[ak] activityWasBlockedForItem 被调用"); } @catch (...) {}
    @try { if (origBlocked) origBlocked(self, _cmd, item); } @catch (...) {}
}

static BOOL (*origContentReady)(id, SEL, id);
static BOOL kzContentReady(id self, SEL _cmd, id item) {
    BOOL r = NO;
    @try { r = origContentReady ? origContentReady(self, _cmd, item) : NO; } @catch (...) {}
    PLog(@"[ak] _isContentReadyForAlert = %d", (int)r);
    return r;
}

#pragma mark - 真实 activity 数据（5.35）

static NSString *KZIvars(id obj) {
    if (!obj) return @"(nil)";
    NSMutableString *out = [NSMutableString string];
    Class c = [obj class];
    unsigned int n = 0;
    Ivar *ivars = class_copyIvarList(c, &n);
    for (unsigned int i = 0; i < n; i++) {
        const char *nm = ivar_getName(ivars[i]);
        const char *ty = ivar_getTypeEncoding(ivars[i]);
        id val = nil;
        @try { if (ty && ty[0] == '@') val = object_getIvar(obj, ivars[i]); } @catch (...) {}
        if (val) [out appendFormat:@"\n  %s = %@", nm ? nm : "?", val];
        else [out appendFormat:@"\n  %s = (%s)", nm ? nm : "?", ty ? ty : "?"];
    }
    free(ivars);
    return out;
}

static void KZDumpActivityItems(void) {
    @try {
        id mgr = ((id (*)(Class, SEL))objc_msgSend)(NSClassFromString(@"SBActivityManager"), sel_registerName("sharedInstance"));
        if (!mgr) { PLog(@"[ai] 没有 SBActivityManager"); return; }
        Ivar iv = class_getInstanceVariable([mgr class], "_observers");
        NSHashTable *obs = iv ? object_getIvar(mgr, iv) : nil;
        NSMutableString *out = [NSMutableString string];
        [out appendFormat:@" (观察者 %lu 个)", (unsigned long)obs.count];
        for (id o in obs) {
            [out appendFormat:@"\n== %@ ==%@", NSStringFromClass([o class]), KZIvars(o)];
        }
        PLog(@"[ai]%@", out);
    } @catch (NSException *e) {
        PLog(@"[ai] 异常 %@", e.reason);
    }
}

#pragma mark - 真实 item 的 descriptor（5.36）

static void KZDumpRealItem(void) {
    NSMutableString *R = [NSMutableString string];
    @try {
        [R appendFormat:@"ver=%@\n", [NSString stringWithUTF8String:KZ_VER]];
        id mgr = ((id (*)(Class, SEL))objc_msgSend)(NSClassFromString(@"SBActivityManager"), sel_registerName("sharedInstance"));
        if (!mgr) { [R appendString:@"no SBActivityManager\n"]; }
        else {
            Ivar iv = class_getInstanceVariable([mgr class], "_observers");
            NSHashTable *obs = iv ? object_getIvar(mgr, iv) : nil;
            [R appendFormat:@"observers=%lu\n", (unsigned long)obs.count];
            for (id o in obs) {
                [R appendFormat:@"== %@ ==\n%@\n", NSStringFromClass([o class]), KZIvars(o)];
                NSDictionary *dict = nil;
                Ivar d1 = class_getInstanceVariable([o class], "_activeItemByActivityIdentifier");
                if (!d1) d1 = class_getInstanceVariable([o class], "_activityItemsByActivityIdentifier");
                if (d1) dict = object_getIvar(o, d1);
                [R appendFormat:@"dict=%lu\n", (unsigned long)dict.count];
                for (id key in dict) {
                    id item = dict[key];
                    [R appendFormat:@"ITEM %@ class=%@\n%@\n", key, NSStringFromClass([item class]), KZIvars(item)];
                    id desc = nil;
                    Ivar iv2 = class_getInstanceVariable([item class], "_descriptor");
                    if (iv2) desc = object_getIvar(item, iv2);
                    [R appendFormat:@"DESC class=%@\n%@\n", desc ? NSStringFromClass([desc class]) : @"nil", desc ? KZIvars(desc) : @"(nil)"];
                    if (desc) {
                        NSData *dd = nil;
                        Ivar iv3 = class_getInstanceVariable([desc class], "_descriptorData");
                        if (iv3) dd = object_getIvar(desc, iv3);
                        if ([dd isKindOfClass:[NSData class]]) {
                            id plist = [NSPropertyListSerialization propertyListWithData:dd options:0 format:nil error:nil];
                            [R appendFormat:@"PLIST %@\n", plist];
                        }
                    }
                }
            }
        }
    } @catch (NSException *e) {
        [R appendFormat:@"EXC %@\n", e.reason];
    }
    [[NSUserDefaults standardUserDefaults] setObject:R forKey:@"itdump"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    CFPreferencesSetAppValue(CFSTR("itdump"), (__bridge CFStringRef)R, CFSTR(KZ_DOMAIN));
    CFPreferencesAppSynchronize(CFSTR(KZ_DOMAIN));
}

#pragma mark - 实时抓取（5.41）

static BOOL gItemDumped = NO;

static void KZMaybeDumpItem(void) {
    if (gItemDumped) return;
    @try {
        id mgr = ((id (*)(Class, SEL))objc_msgSend)(NSClassFromString(@"SBActivityManager"), sel_registerName("sharedInstance"));
        if (!mgr) return;
        Ivar iv = class_getInstanceVariable([mgr class], "_observers");
        NSHashTable *obs = iv ? object_getIvar(mgr, iv) : nil;
        for (id o in obs) {
            Ivar d1 = class_getInstanceVariable([o class], "_activeItemByActivityIdentifier");
            if (!d1) d1 = class_getInstanceVariable([o class], "_activityItemsByActivityIdentifier");
            NSDictionary *dict = d1 ? object_getIvar(o, d1) : nil;
            if (dict.count > 0) {
                gItemDumped = YES;
                KZDumpRealItem();
                return;
            }
        }
    } @catch (...) {}
}

static BOOL gHooked = NO;
static void KZInstall(void) {
    static BOOL gLogCleared = NO;
    if (!gLogCleared) { gLogCleared = YES; if (gDump) [gDump setString:@""]; }
    PLog(@"[boot] loaded v%s", KZ_VER);
    if (gHooked) return;
    Class c = NSClassFromString(@"SBSystemApertureSceneElement");
    if (!c) { KZOnce(@"noclass", @"[hook] 找不到 SBSystemApertureSceneElement"); return; }
    int n = 0;
    Class akObs = NSClassFromString(@"SBActivitySystemApertureElementObserver");
    if (akObs) {
        SEL sh = NSSelectorFromString(@"_shouldHandleActivityItem:");
        if ([akObs instancesRespondToSelector:sh]) { MSHookMessageEx(akObs, sh, (IMP)kzShouldHandle, (IMP *)&origShouldHandle); n++; PLog(@"[ak] _shouldHandle 已接"); }
        SEL bl = NSSelectorFromString(@"activityWasBlockedForItem:");
        if ([akObs instancesRespondToSelector:bl]) { MSHookMessageEx(akObs, bl, (IMP)kzBlocked, (IMP *)&origBlocked); n++; PLog(@"[ak] activityWasBlocked 已接"); }
        SEL cr = NSSelectorFromString(@"_isContentReadyForAlert:");
        if ([akObs instancesRespondToSelector:cr]) { MSHookMessageEx(akObs, cr, (IMP)kzContentReady, (IMP *)&origContentReady); n++; PLog(@"[ak] contentReady 已接"); }
    }
    Class cvCls = NSClassFromString(@"SBSystemApertureContainerView");
    if (cvCls) {
        SEL lv = NSSelectorFromString(@"layoutSubviews");
        if ([cvCls instancesRespondToSelector:lv]) {
            MSHookMessageEx(cvCls, lv, (IMP)kzCVLayout, (IMP *)&origCVLayout);
            SEL sf2 = NSSelectorFromString(@"setFrame:");
            if ([cvCls instancesRespondToSelector:sf2]) {
                MSHookMessageEx(cvCls, sf2, (IMP)kzCVSetFrame, (IMP *)&origCVSetFrame);
                PLog(@"[hook] 容器 setFrame 已接");
            }
            n++;
            PLog(@"[cv] layoutSubviews 已接");
        }
    }
    Class avc = NSClassFromString(@"SBSystemApertureViewController");
    if (avc) {
        SEL vdl = NSSelectorFromString(@"viewDidLoad");
        if ([avc instancesRespondToSelector:vdl]) { MSHookMessageEx(avc, vdl, (IMP)kzViewDidLoad, (IMP *)&origViewDidLoad); n++; PLog(@"[el] viewDidLoad 已接"); }
        SEL vdl2 = NSSelectorFromString(@"viewDidLayoutSubviews");
        if ([avc instancesRespondToSelector:vdl2]) { MSHookMessageEx(avc, vdl2, (IMP)kzElLayout, (IMP *)&origElLayout); n++; PLog(@"[el] viewDidLayoutSubviews 已接"); }
    } else { PLog(@"[el] 找不到 SBSystemApertureViewController"); }
    SEL s1 = NSSelectorFromString(@"leadingView");
    SEL s2 = NSSelectorFromString(@"expandedLeadingView");
    SEL s3 = NSSelectorFromString(@"minimalView");
    SEL s4 = NSSelectorFromString(@"preferredLayoutMode");
    SEL s5 = NSSelectorFromString(@"maximumSupportedLayoutMode");
    if ([c instancesRespondToSelector:s1]) { MSHookMessageEx(c, s1, (IMP)kzLeading, (IMP *)&origLeading); n++; }
    if ([c instancesRespondToSelector:s2]) { MSHookMessageEx(c, s2, (IMP)kzExpLeading, (IMP *)&origExpLeading); n++; }
    if ([c instancesRespondToSelector:s3]) { MSHookMessageEx(c, s3, (IMP)kzMinimal, (IMP *)&origMinimal); n++; }
    if ([c instancesRespondToSelector:s4]) { MSHookMessageEx(c, s4, (IMP)kzPref, (IMP *)&origPref); n++; }
    if ([c instancesRespondToSelector:s5]) { MSHookMessageEx(c, s5, (IMP)kzMax, (IMP *)&origMax); n++; }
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
        KZSweepEyes(s, depth + 1);
    }
}
static void KZRemoveAllEyes(void) {
    for (UIWindow *w in KZAllWindows()) KZSweepEyes(w, 0);
    KZRestoreHiddenContent();
    [gHosts removeAllObjects];
    if (gLeadingPills) [gLeadingPills removeAllObjects];
}

static void KZTick(void) {
    KZInstall();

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

    KZMaybeDumpItem();
    BOOL active = KZRecordingActive();
    double now = CACurrentMediaTime();
    // 5.01：注册路线在真机上必崩（系统要求真实 SBSystemApertureSceneElement），先彻底关掉
    if (KZPrefBool(@"elementMode", NO)) KZElementModeTick(active);
    if (KZPrefBool(@"activityMode", YES)) {
        static BOOL wasAct = NO;
        if (active && !wasAct) { wasAct = YES; KZCreateActivityElement(); }
        else if (!active && wasAct) { wasAct = NO; }
    }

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
            KZRestoreHiddenContent();
            if (gLeadingPills) [gLeadingPills removeAllObjects];
            KZOnce(@"clean", @"[inject] 录屏结束，已移除素材");
        }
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
        static NSString *lastApply = nil;
        NSString *curApply = [NSString stringWithFormat:@"%.2f|%.1f|%.1f|%.2f|%ld",
                              KZPrefNum(@"scale", 1.0), KZPrefNum(@"offX", 0.0), KZPrefNum(@"offY", 0.0),
                              KZPrefNum(@"duration", 1.5), (long)KZPreset()];
        if (![curApply isEqualToString:lastApply ?: @""]) {
            lastApply = curApply;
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
    for (int i = 1; i <= 5; i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 10 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            KZDumpRegisteredElements();
        });
    }
    for (int i = 1; i <= 3; i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            KZDumpActivityItems();
            KZDumpRealItem();
        });
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        KZDumpActivityKit();
        KZFindAPIs();
        KZDumpAllMethods();
        KZInstall();
        KZDumpRealItem();
        if (!gTimer || !gTimer.valid) {
            gTimer = [NSTimer scheduledTimerWithTimeInterval:0.12 repeats:YES block:^(NSTimer *t) {
                @try { KZTick(); } @catch (NSException *e) { PLog(@"[tick] %@", e.reason); }
            }];
            [[NSRunLoop mainRunLoop] addTimer:gTimer forMode:NSRunLoopCommonModes];
        }
    });
}
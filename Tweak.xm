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
#define KZ_VER "1.86"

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

static NSInteger KZPresetR(void) {
    double p = KZPrefNum(@"eyePresetR", 0);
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
@property (nonatomic) BOOL isRight;        // 右岛素材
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

static CGFloat KZEyeSideR(void) {
    double sc = KZPrefNum(@"scaleR", 1.0);
    if (sc < 0.05) sc = 1.0;
    if (sc > 3.0) sc = 3.0;
    CGFloat side = 24.0 * sc;
    if (side < 8) side = 8;
    if (side > 46) side = 46;
    return side;
}

static KZEyeDot *KZMakeEye(CGFloat side, BOOL right) {
    KZEyeDot *v = [[KZEyeDot alloc] initWithFrame:CGRectMake(0, 0, side, side)];
    v.tag = KZ_EYE_TAG;
    v.side = side;
    v.isRight = right;
    v.preset = right ? KZPresetR() : KZPreset();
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
    BOOL right = eye.isRight;
    CGRect b = host.bounds;
    CGFloat side = right ? KZEyeSideR() : KZEyeSide();
    double offx = KZPrefNum(right ? @"offXR" : @"offX", 0.0);
    double offy = KZPrefNum(right ? @"offYR" : @"offY", 0.0);

    eye.frame = CGRectMake((CGRectGetWidth(b) - side) / 2.0 + offx,
                           (CGRectGetHeight(b) - side) / 2.0 + offy, side, side);
    eye.layer.cornerRadius = side / 2.0;
    eye.img.frame = eye.bounds;

    NSInteger p = right ? KZPresetR() : KZPreset();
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

static void KZDumpChain(UIView *v, NSString *tag);
static void KZInjectInto(UIView *host, NSString *slot, BOOL right);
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
        NSArray *sels = @[ @"leadingView", @"expandedLeadingView", @"minimalView", @"trailingView" ];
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
        // 判断这个槽位是不是药丸的右半边；右边的素材由 trailingView hook 负责
        BOOL hostIsRight = NO;
        if (pill) {
            CGRect rr = [host convertRect:host.bounds toView:pill];
            hostIsRight = CGRectGetMidX(rr) > CGRectGetWidth(pill.bounds) / 2.0;
        }
        if (hostIsRight) continue;
        BOOL pillTaken = (pill && [gLeadingPills containsObject:pill] && !alreadyHasEye);
        if (pillTaken) {
            // 把之前误注入的素材摘掉
            for (UIView *s in [host.subviews copy]) {
                if (s.tag == KZ_EYE_TAG) [s removeFromSuperview];
            }
            continue;
        }
        KZInjectInto(host, @"scan", NO);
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

static const void *kKZHostRight = &kKZHostRight;

// 当前灵动岛里是否只有录屏这一个元素（有音乐等其它元素时不能动容器宽度）
static BOOL KZOnlyRecordingElement(void) {
    @try {
        id app = [UIApplication sharedApplication];
        SEL cs = NSSelectorFromString(@"systemApertureControllerForMainDisplay");
        if (![app respondsToSelector:cs]) return NO;
        id vc = ((id (*)(id, SEL))objc_msgSend)(app, cs);
        if (!vc) return NO;
        Ivar iv = class_getInstanceVariable([vc class], "_systemApertureManager");
        id mgr = iv ? object_getIvar(vc, iv) : nil;
        if (!mgr) return NO;
        SEL rg = NSSelectorFromString(@"registeredElements");
        if (![mgr respondsToSelector:rg]) return NO;
        NSArray *els = ((id (*)(id, SEL))objc_msgSend)(mgr, rg);
        if (![els isKindOfClass:[NSArray class]]) return NO;
        NSInteger rec = 0, other = 0;
        for (id e in els) {
            if (KZIsRecording(e)) rec++; else other++;
        }
        return (rec > 0 && other == 0);
    } @catch (...) {}
    return NO;
}

static void KZInjectInto(UIView *host, NSString *slot, BOOL right) {
    if (!host) return;
    // 有音乐等其它元素时，右槽一注入就会把岛拆成左右两个独立胶囊，所以先撤掉
    if (right && !KZOnlyRecordingElement()) {
        for (UIView *s in [host.subviews copy]) {
            if (s.tag == KZ_EYE_TAG) [s removeFromSuperview];
        }
        return;
    }
    objc_setAssociatedObject(host, kKZHostRight, @(right), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    KZTrack(host);
    if (!KZPrefBool(@"enabled", YES)) return;
    if (!KZEyeAllowed()) return;    // 3-2-1 倒计时期间不动系统界面

    KZEyeDot *eye = nil;
    for (UIView *s in host.subviews) {
        if (s.tag == KZ_EYE_TAG && [s isKindOfClass:[KZEyeDot class]]) { eye = (KZEyeDot *)s; break; }
    }
    if (!eye) {
        eye = KZMakeEye(right ? KZEyeSideR() : KZEyeSide(), right);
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
    KZOnce([NSString stringWithFormat:@"chain-%@", slot], nil);
    KZDumpChain(host, slot);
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
        KZOnce([NSString stringWithFormat:@"pillcls-%@", NSStringFromClass([pill class])],
               [NSString stringWithFormat:@"[pill] 类名 %@", NSStringFromClass([pill class])]);
        CGFloat bw = CGRectGetWidth(pill.bounds);
        KZOnce([NSString stringWithFormat:@"pillw-%.0f", bw],
               [NSString stringWithFormat:@"[pill] 胶囊宽 %.1f", bw]);
        // 只有岛上只剩录屏时才敢改宽度；有音乐等其它元素一律不碰
        if (KZOnlyRecordingElement()) {
            CGFloat sL2 = KZEyeSide(), sR2 = KZEyeSideR();
            CGFloat want = MAX(sL2 + sR2 + 126.0 + 16.0, 190.0);
            if (bw > 1.0 && fabs(bw - want) > 2.0) {
                CGRect pf = pill.frame;
                CGFloat before = pf.size.width;
                CGFloat cx = CGRectGetMidX(pf);
                pf.origin.x = round(cx - want / 2.0);
                pf.size.width = want;
                [CATransaction begin];
                [CATransaction setDisableActions:YES];
                pill.frame = pf;
                [CATransaction commit];
                KZOnce([NSString stringWithFormat:@"pillset-%.0f", want],
                       [NSString stringWithFormat:@"[pill] 改宽 %.1f -> %.1f（实际 %.1f）t=%.2f",
                        before, want, CGRectGetWidth(pill.bounds),
                        gActiveSince > 0 ? (CACurrentMediaTime() - gActiveSince) : -1.0]);
            }
        }
    }
}

#pragma mark - hooks

static id (*origLeading)(id, SEL);
static id kzLeading(id self, SEL _cmd) {
    id v = nil;
    @try { v = origLeading ? origLeading(self, _cmd) : nil; } @catch (...) {}
    if (KZIsRecording(self) && [v isKindOfClass:[UIView class]]) KZInjectInto((UIView *)v, @"leadingView", NO);
    return v;
}
static id (*origExpLeading)(id, SEL);
static id kzExpLeading(id self, SEL _cmd) {
    id v = nil;
    @try { v = origExpLeading ? origExpLeading(self, _cmd) : nil; } @catch (...) {}
    if (KZIsRecording(self) && [v isKindOfClass:[UIView class]]) KZInjectInto((UIView *)v, @"expandedLeadingView", NO);
    return v;
}

// 右槽：系统问「右边显示什么」时注入右岛素材，系统会自己把胶囊撑宽
static id (*origTrailing)(id, SEL);
static id kzTrailing(id self, SEL _cmd) {
    id v = nil;
    @try { v = origTrailing ? origTrailing(self, _cmd) : nil; } @catch (...) {}
    if (KZIsRecording(self) && [v isKindOfClass:[UIView class]]) KZInjectInto((UIView *)v, @"trailingView", YES);
    return v;
}
static id (*origMinimal)(id, SEL);
static id kzMinimal(id self, SEL _cmd) {
    id v = nil;
    @try { v = origMinimal ? origMinimal(self, _cmd) : nil; } @catch (...) {}
    if (KZIsRecording(self) && [v isKindOfClass:[UIView class]]) KZInjectInto((UIView *)v, @"minimalView", NO);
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

// 尺寸探测：记录系统给录屏 element 的可用宽度，并尝试要得更宽
static CGSize (*origSizeFit)(id, SEL, CGSize, UIView *, long long);
static CGSize kzSizeFit(id self, SEL _cmd, CGSize avail, UIView *pv, long long mode) {
    CGSize r = CGSizeZero;
    @try { r = origSizeFit ? origSizeFit(self, _cmd, avail, pv, mode) : CGSizeZero; } @catch (...) {}
    @try {
        if (KZIsRecording(self)) {
            CGFloat sL = KZEyeSide(), sR = KZEyeSideR();
            double extra = KZPrefNum(@"extraW", 0.0);
            // 系统 avail 基本是无限大，直接按「两个素材 + 边距 + 额外」要足
            CGFloat want = MAX(sL + sR + 80.0, 240.0) + extra;
            CGFloat capped = MIN(want, avail.width);
            CGFloat beforeW = r.width;
            if (capped > r.width) r.width = capped;
            KZOnce([NSString stringWithFormat:@"size-%lld-%.0f", mode, capped],
                   [NSString stringWithFormat:@"[size] mode=%lld avail=%.0fx%.1f orig=%.1fx%.1f want=%.1f -> %.1fx%.1f",
                    mode, avail.width, avail.height, beforeW, r.height, want, r.width, r.height]);
        }
    } @catch (...) {}
    return r;
}

#pragma mark - 体检：列出系统里跟 Aperture 相关的类和尺寸方法

static void KZDumpAllApertureClasses(void) {
    @try {
        int count = objc_getClassList(NULL, 0);
        if (count <= 0) return;
        Class *classes = (Class *)malloc(sizeof(Class) * count);
        if (!classes) return;
        objc_getClassList(classes, count);
        NSMutableString *out = [NSMutableString string];
        for (int i = 0; i < count; i++) {
            NSString *n = NSStringFromClass(classes[i]);
            if ([n rangeOfString:@"Aperture"].location != NSNotFound) {
                [out appendFormat:@"\n%@", n];
            }
        }
        free(classes);
        PLog(@"[dump] 所有 Aperture 类（%lu 个）:%@", (unsigned long)[out componentsSeparatedByString:@"\n"].count - 1, out);
    } @catch (...) {}
}

static void KZDumpClassSizes(NSString *name) {
    @try {
        Class c = NSClassFromString(name);
        if (!c) { PLog(@"[dump] %@ 不存在", name); return; }
        NSMutableString *out = [NSMutableString string];
        Class cur = c;
        int depth = 0;
        while (cur && cur != [NSObject class] && depth++ < 4) {
            unsigned int n = 0;
            Method *ms = class_copyMethodList(cur, &n);
            for (unsigned int i = 0; i < n; i++) {
                NSString *sel = NSStringFromSelector(method_getName(ms[i]));
                if ([sel rangeOfString:@"size"].location != NSNotFound ||
                    [sel rangeOfString:@"width"].location != NSNotFound ||
                    [sel rangeOfString:@"frame"].location != NSNotFound ||
                    [sel rangeOfString:@"layout"].location != NSNotFound ||
                    [sel rangeOfString:@"bounds"].location != NSNotFound ||
                    [sel rangeOfString:@"inset"].location != NSNotFound ||
                    [sel rangeOfString:@"margin"].location != NSNotFound ||
                    [sel rangeOfString:@"padding"].location != NSNotFound ||
                    [sel rangeOfString:@"compact"].location != NSNotFound) {
                    [out appendFormat:@"\n  %@ %@", NSStringFromClass(cur), sel];
                }
            }
            free(ms);
            cur = class_getSuperclass(cur);
        }
        PLog(@"[dump] %@ 尺寸相关:%@", name, out.length ? out : @" (无)");
    } @catch (...) {}
}

static void KZDumpLayoutAPI(void) {
    KZDumpAllApertureClasses();
    NSArray *names = @[
        @"SBSystemApertureContainerView",
        @"SBSystemApertureSceneElement",
        @"SBSystemApertureRootViewController",
        @"SBSystemApertureViewController",
        @"SAUISystemApertureManager",
        @"SAUISystemApertureElementViewController",
        @"SBSystemApertureSceneElementAccessoryView",
        @"SAUIElementView",
    ];
    for (NSString *n in names) KZDumpClassSizes(n);
}

// 布局核心：控制器给每个容器算 frame 时，把含素材的容器加宽
static CGRect (*origFrameForCV)(id, SEL, UIView *);
static CGRect kzFrameForCV(id self, SEL _cmd, UIView *cv) {
    CGRect r = CGRectZero;
    @try { r = origFrameForCV ? origFrameForCV(self, _cmd, cv) : CGRectZero; } @catch (...) {}
    @try {
        if (cv && r.size.width > 1.0 && KZOnlyRecordingElement()) {
            BOOL hasEye = NO;
            for (UIView *s1 in cv.subviews) {
                if (s1.tag == KZ_EYE_TAG) { hasEye = YES; break; }
                for (UIView *s2 in s1.subviews) {
                    if (s2.tag == KZ_EYE_TAG) { hasEye = YES; break; }
                }
                if (hasEye) break;
            }
            if (hasEye) {
                CGFloat want = MAX(KZEyeSide() + KZEyeSideR() + 142.0, 200.0);
                if (fabs(r.size.width - want) > 1.5) {
                    CGRect out = r;
                    CGFloat cx = CGRectGetMidX(r);
                    out.size.width = want;
                    out.origin.x = cx - want / 2.0;
                    KZOnce([NSString stringWithFormat:@"cvf-%.0f", want],
                           [NSString stringWithFormat:@"[frame] 容器宽 %.1f -> %.1f", r.size.width, want]);
                    return out;
                }
            }
        }
    } @catch (...) {}
    return r;
}

// 真正的宽度分配器：给第 rank 个容器算 frame（带挖孔区域和容器数量）
typedef CGRect (*KZAdjunctFunc)(id, SEL, long long, long long, CGRect, CGRect, long long, UIEdgeInsets, long long, long long);
static KZAdjunctFunc origAdjunct;
static CGRect kzAdjunct(id self, SEL _cmd, long long rank, long long count, CGRect bounds, CGRect sensor,
                        long long mode, UIEdgeInsets outsets, long long orient, long long dir) {
    CGRect r = CGRectZero;
    @try {
        r = origAdjunct ? origAdjunct(self, _cmd, rank, count, bounds, sensor, mode, outsets, orient, dir) : CGRectZero;
    } @catch (...) {}
    @try {
        BOOL only = KZOnlyRecordingElement();
        KZOnce([NSString stringWithFormat:@"adj-%lld-%lld-%.0f", rank, count, r.size.width],
               [NSString stringWithFormat:@"[adj] rank=%lld count=%lld mode=%lld bounds=%.0fx%.0f sensor=%.0fx%.0f -> %.1fx%.1f",
                rank, count, mode, bounds.size.width, bounds.size.height,
                sensor.size.width, sensor.size.height, r.size.width, r.size.height]);
        if (only && count == 1 && r.size.width > 1.0) {
            CGFloat want = MAX(KZEyeSide() + KZEyeSideR() + 142.0, 200.0);
            if (fabs(r.size.width - want) > 1.5) {
                CGRect out = r;
                CGFloat cx = CGRectGetMidX(r);
                out.size.width = want;
                out.origin.x = cx - want / 2.0;
                KZOnce([NSString stringWithFormat:@"adjw-%.0f", want],
                       [NSString stringWithFormat:@"[adj] 加宽 %.1f -> %.1f", r.size.width, want]);
                return out;
            }
        }
    } @catch (...) {}
    return r;
}

// 统计容器里的元素视图数量，并找出含我们素材的那个
static void KZCountElements(UIView *v, NSInteger *count, UIView **eyeElem, NSInteger depth) {
    if (!v || depth > 8) return;
    @try {
        if ([NSStringFromClass([v class]) isEqualToString:@"SAUIElementView"]) {
            (*count)++;
            if (eyeElem && !*eyeElem) {
                for (UIView *s1 in v.subviews) {
                    BOOL hit = (s1.tag == KZ_EYE_TAG);
                    if (!hit) for (UIView *s2 in s1.subviews) if (s2.tag == KZ_EYE_TAG) { hit = YES; break; }
                    if (hit) { *eyeElem = v; break; }
                }
            }
        }
    } @catch (...) {}
    for (UIView *s in [v.subviews copy]) KZCountElements(s, count, eyeElem, depth + 1);
}

static const void *kKZWidened = &kKZWidened;
static const void *kKZOrigFrame = &kKZOrigFrame;

static void KZWalkAndWiden(UIView *v, NSInteger depth) {
    if (!v || depth > 20) return;
    @try {
        NSString *cn = NSStringFromClass([v class]);
        if ([cn rangeOfString:@"SBSystemApertureContainerView"].location != NSNotFound &&
            [cn rangeOfString:@"ContentView"].location == NSNotFound) {
            NSInteger count = 0;
            UIView *eyeElem = nil;
            KZCountElements(v, &count, &eyeElem, 0);
            BOOL already = [objc_getAssociatedObject(v, kKZWidened) boolValue];
            if (count == 1 && eyeElem) {
                // 岛上只有这一个元素，改宽度安全
                CGFloat want = MAX(KZEyeSide() + KZEyeSideR() + 142.0, 200.0);
                CGRect f = v.frame;
                if (!already) objc_setAssociatedObject(v, kKZOrigFrame, [NSValue valueWithCGRect:f], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                if (f.size.width > 1.0 && fabs(f.size.width - want) > 1.5) {
                    CGFloat before = f.size.width;
                    CGFloat cx = CGRectGetMidX(f);
                    f.origin.x = cx - want / 2.0;
                    f.size.width = want;
                    [CATransaction begin];
                    [CATransaction setDisableActions:YES];
                    v.frame = f;
                    [CATransaction commit];
                    objc_setAssociatedObject(v, kKZWidened, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    KZOnce([NSString stringWithFormat:@"walk-%.0f", want],
                           [NSString stringWithFormat:@"[walk] 元素数=%ld 容器 %.1f -> %.1f", (long)count, before, want]);
                }
            } else if (already) {
                // 出现了别的元素（音乐等），恢复原样
                NSValue *ov = objc_getAssociatedObject(v, kKZOrigFrame);
                if (ov) {
                    [CATransaction begin];
                    [CATransaction setDisableActions:YES];
                    v.frame = [ov CGRectValue];
                    [CATransaction commit];
                }
                objc_setAssociatedObject(v, kKZWidened, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                KZOnce([NSString stringWithFormat:@"restore-%ld", (long)count],
                       [NSString stringWithFormat:@"[walk] 元素数=%ld，已恢复原宽度", (long)count]);
            }
        }
    } @catch (...) {}
    for (UIView *s in [v.subviews copy]) KZWalkAndWiden(s, depth + 1);
}

static void (*origViewDidLayout)(id, SEL);
static void kzViewDidLayout(id self, SEL _cmd) {
    @try { if (origViewDidLayout) origViewDidLayout(self, _cmd); } @catch (...) {}
    @try {
        BOOL only = KZOnlyRecordingElement();
        KZOnce([NSString stringWithFormat:@"only-%d", (int)only],
               [NSString stringWithFormat:@"[only] 岛上只有录屏=%d", (int)only]);
        if (only) {
            // 从所有窗口找，不只这个控制器的 view
            for (UIWindow *w in KZAllWindows()) KZWalkAndWiden(w, 0);
        }
    } @catch (...) {}
}

// 打印 host 到根的视图链，看清哪一层是「每个元素自己的容器」
static void KZDumpChain(UIView *v, NSString *tag) {
    NSMutableString *out = [NSMutableString string];
    UIView *cur = v;
    int d = 0;
    while (cur && d++ < 12) {
        [out appendFormat:@" | %@ %.0fx%.0f", NSStringFromClass([cur class]),
         CGRectGetWidth(cur.bounds), CGRectGetHeight(cur.bounds)];
        cur = cur.superview;
    }
    PLog(@"[chain] %@:%@", tag, out);
}

// 布局总入口
static void (*origLayoutContainers)(id, SEL, id, id, id, id);
static void kzLayoutContainers(id self, SEL _cmd, id state, id vcs, id settings, id tc) {
    @try { if (origLayoutContainers) origLayoutContainers(self, _cmd, state, vcs, settings, tc); } @catch (...) {}
    @try {
        if ([self isKindOfClass:[UIViewController class]]) {
            KZWalkAndWiden(((UIViewController *)self).view, 0);
        }
    } @catch (...) {}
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
    SEL s4 = NSSelectorFromString(@"preferredLayoutMode");
    SEL s5 = NSSelectorFromString(@"maximumSupportedLayoutMode");
    SEL s6 = NSSelectorFromString(@"trailingView");
    if ([c instancesRespondToSelector:s1]) { MSHookMessageEx(c, s1, (IMP)kzLeading, (IMP *)&origLeading); n++; }
    if ([c instancesRespondToSelector:s2]) { MSHookMessageEx(c, s2, (IMP)kzExpLeading, (IMP *)&origExpLeading); n++; }
    if ([c instancesRespondToSelector:s3]) { MSHookMessageEx(c, s3, (IMP)kzMinimal, (IMP *)&origMinimal); n++; }
    if ([c instancesRespondToSelector:s4]) { MSHookMessageEx(c, s4, (IMP)kzPref, (IMP *)&origPref); n++; }
    if ([c instancesRespondToSelector:s5]) { MSHookMessageEx(c, s5, (IMP)kzMax, (IMP *)&origMax); n++; }
    SEL s7 = NSSelectorFromString(@"sizeThatFitsSize:forProvidedView:inLayoutMode:");
    if ([c instancesRespondToSelector:s6]) { MSHookMessageEx(c, s6, (IMP)kzTrailing, (IMP *)&origTrailing); n++; PLog(@"[hook] trailingView 已接"); }
    else { PLog(@"[hook] 系统没有 trailingView，右槽不可用"); }
    if ([c instancesRespondToSelector:s7]) { MSHookMessageEx(c, s7, (IMP)kzSizeFit, (IMP *)&origSizeFit); n++; PLog(@"[hook] sizeThatFits 已接"); }
    else { PLog(@"[hook] 系统没有 sizeThatFits"); }
    Class vc = NSClassFromString(@"SBSystemApertureViewController");
    if (vc) {
        SEL ff = NSSelectorFromString(@"_frameForContainerView:");
        if ([vc instancesRespondToSelector:ff]) { MSHookMessageEx(vc, ff, (IMP)kzFrameForCV, (IMP *)&origFrameForCV); n++; PLog(@"[hook] _frameForContainerView 已接"); }
        else { PLog(@"[hook] 控制器没有 _frameForContainerView"); }
        SEL lc = NSSelectorFromString(@"_layoutContainerViewsWithLayoutState:orderedElementViewControllers:animationSettings:transitionCoordinator:");
        if ([vc instancesRespondToSelector:lc]) { MSHookMessageEx(vc, lc, (IMP)kzLayoutContainers, (IMP *)&origLayoutContainers); n++; PLog(@"[hook] _layoutContainerViews 已接"); }
        else { PLog(@"[hook] 没有 _layoutContainerViews"); }
        SEL vdl = NSSelectorFromString(@"viewDidLayoutSubviews");
        if ([vc instancesRespondToSelector:vdl]) { MSHookMessageEx(vc, vdl, (IMP)kzViewDidLayout, (IMP *)&origViewDidLayout); n++; PLog(@"[hook] viewDidLayoutSubviews 已接"); }
        SEL af = NSSelectorFromString(@"_adjunctContainerViewFrameForContainerWithRank:containerCount:bounds:sensorContainerViewFrame:layoutMode:preferredEdgeOutsets:interfaceOrientation:layoutDirection:");
        if ([vc instancesRespondToSelector:af]) { MSHookMessageEx(vc, af, (IMP)kzAdjunct, (IMP *)&origAdjunct); n++; PLog(@"[hook] _adjunctContainerViewFrame 已接"); }
        else { PLog(@"[hook] 控制器没有 _adjunctContainerViewFrame"); }
    } else { PLog(@"[hook] 找不到 SBSystemApertureViewController"); }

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

    BOOL active = KZRecordingActive();
    double now = CACurrentMediaTime();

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
            KZInjectInto(h, @"tick", [objc_getAssociatedObject(h, kKZHostRight) boolValue]);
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
                KZInjectInto(h, @"reapply", [objc_getAssociatedObject(h, kKZHostRight) boolValue]);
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
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        KZDumpLayoutAPI();
    });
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
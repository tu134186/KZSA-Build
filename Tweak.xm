#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <substrate.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdarg.h>
#import <dlfcn.h>
#import <math.h>
#import "kzpresets_b64.h"

#define KZ_DOMAIN "com.minis.kzprobe"
#define KZ_PREF_DOMAIN "com.minis.kzsa"
#define KZ_NOTIFY "com.minis.kzsa.changed"
#define KZ_EYE_TAG 0x4B5A
#define KZ_VER "2.0.22"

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

// 偏好键名集中管理（字符串值与原代码逐字一致）
static NSString *const kKZKeyEnabled = @"enabled";
static NSString *const kKZKeyHideDot = @"hideDot";
static NSString *const kKZKeyBreathe = @"breathe";
static NSString *const kKZKeyBreatheDur = @"breatheDur";
static NSString *const kKZKeyBreatheMin = @"breatheMin";
static NSString *const kKZKeyScale = @"scale";
static NSString *const kKZKeyOffX = @"offX";
static NSString *const kKZKeyOffY = @"offY";
static NSString *const kKZKeyDuration = @"duration";
static NSString *const kKZKeyEyeRoot = @"eyeRoot";
static NSString *const kKZKeyEyeSet = @"eyeSet";
static NSString *const kKZKeyDanceRoot = @"danceRoot";
static NSString *const kKZKeyDanceSet = @"danceSet";
static NSString *const kKZKeyDanceSpeed = @"danceSpeed";
static NSString *const kKZKeyDanceOn = @"danceOn";
static NSString *const kKZKeyStretchOn = @"stretchOn";

// 2.0.22：偏好快照缓存（0.5 秒 TTL；收到设置变更通知立刻清空，立即生效）
static NSDictionary *gPrefSnap = nil;
static double gPrefSnapAt = 0;
static void KZPrefCacheClear(void) { gPrefSnap = nil; gPrefSnapAt = 0; }

static NSString **KZPrefSnapKeys(NSUInteger *count) {
    static NSString *keys[16];
    static BOOL init = NO;
    if (!init) {
        init = YES;
        keys[0] = kKZKeyEnabled; keys[1] = kKZKeyHideDot; keys[2] = kKZKeyBreathe;
        keys[3] = kKZKeyBreatheDur; keys[4] = kKZKeyBreatheMin; keys[5] = kKZKeyScale;
        keys[6] = kKZKeyOffX; keys[7] = kKZKeyOffY; keys[8] = kKZKeyDuration;
        keys[9] = kKZKeyEyeRoot; keys[10] = kKZKeyEyeSet; keys[11] = kKZKeyDanceRoot;
        keys[12] = kKZKeyDanceSet; keys[13] = kKZKeyDanceSpeed; keys[14] = kKZKeyDanceOn;
        keys[15] = kKZKeyStretchOn;
    }
    *count = 16;
    return keys;
}
static id KZPrefRaw(NSString *key) {
    double now = CACurrentMediaTime();
    if (!gPrefSnap || now - gPrefSnapAt > 0.5) {
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        NSUInteger n = 0;
        NSString **keys = KZPrefSnapKeys(&n);
        for (NSUInteger i = 0; i < n; i++) {
            CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)keys[i], CFSTR(KZ_PREF_DOMAIN));
            if (v) d[keys[i]] = (__bridge_transfer id)v;
        }
        gPrefSnap = d;
        gPrefSnapAt = now;
    }
    return gPrefSnap[key];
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
    if ([v isKindOfClass:[NSString class]]) return [(NSString *)v boolValue];
    return dflt;
}
static NSString *KZPrefStr(NSString *key) {
    id v = KZPrefRaw(key);
    return [v isKindOfClass:[NSString class]] ? v : nil;
}

#pragma mark - 写轮眼素材（内置「鼬」+ eye_sets 文件式）

#pragma mark - 素材加载

static UIImage *KZBase64Image(const char *b64) {
    if (!b64) return nil;
    NSData *d = [[NSData alloc] initWithBase64EncodedString:[NSString stringWithUTF8String:b64]
                                                    options:NSDataBase64DecodingIgnoreUnknownCharacters];
    return d.length > 200 ? [UIImage imageWithData:d] : nil;
}

// 2.0.17：内置只留「鼬」1 套（内嵌 b64）；其它写轮眼素材都是文件：
//   <eyeRoot>/<名字>.png   eyeRoot 默认 /var/mobile/DynamicIsland/eye_sets
#define KZ_EYE_BUILTIN @"鼬"

static NSString *KZEyeRoot(void) {
    NSString *root = KZPrefStr(kKZKeyEyeRoot);
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    if ([root isKindOfClass:[NSString class]] && root.length &&
        [fm fileExistsAtPath:root isDirectory:&isDir] && isDir) return root;
    NSArray *cands = @[ @"/var/mobile/DynamicIsland/eye_sets",
                        @"/var/jb/var/mobile/DynamicIsland/eye_sets" ];
    for (NSString *p in cands) {
        if ([fm fileExistsAtPath:p isDirectory:&isDir] && isDir) return p;
    }
    return nil;
}

static NSString *KZEyeSelName(void) {
    NSString *n = KZPrefStr(kKZKeyEyeSet);
    if (![n isKindOfClass:[NSString class]] || n.length == 0) return KZ_EYE_BUILTIN;
    return n;
}

static UIImage *KZEyeImageForName(NSString *name) {
    if (![name isKindOfClass:[NSString class]] || name.length == 0) name = KZ_EYE_BUILTIN;
    if ([name isEqualToString:KZ_EYE_BUILTIN]) return KZBase64Image(kKZPresetB64[0]);
    NSString *root = KZEyeRoot();
    if (root) {
        NSFileManager *fm = [NSFileManager defaultManager];
        for (NSString *ext in @[@"png", @"jpg", @"jpeg"]) {
            NSString *p = [root stringByAppendingPathComponent:[name stringByAppendingPathExtension:ext]];
            if ([fm fileExistsAtPath:p]) {
                UIImage *img = [UIImage imageWithContentsOfFile:p];
                if (img) return img;
            }
        }
    }
    // 找不到文件（或没这个素材）就回退内置「鼬」
    return KZBase64Image(kKZPresetB64[0]);
}

// 2.0.17：素材换图 —— 每次设置通知就把 gen+1，眼睛视图按 名字 + gen 重新取图
static NSUInteger gEyeMatGen = 1;
static void KZInvalidateEyeMaterial(void) { gEyeMatGen++; }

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
@property (nonatomic) double spinDur;
@property (nonatomic, copy) NSString *matName;
@property (nonatomic) NSUInteger matGen;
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
    NSString *nm = self.matName.length ? self.matName : KZEyeSelName();
    UIImage *img = KZEyeImageForName(nm);
    self.img.image = img;
    self.backgroundColor = img ? [UIColor blackColor] : [UIColor redColor];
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
    BOOL on = KZPrefBool(kKZKeyBreathe, YES);
    BOOL whole = KZPrefBool(kKZKeyHideDot, YES) && self.dotHidden;
    double dur = KZPrefNum(kKZKeyBreatheDur, 0.5);
    if (dur < 0.10) dur = 0.10;
    if (dur > 3.00) dur = 3.00;
    double minA = KZPrefNum(kKZKeyBreatheMin, 0.30);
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
    BOOL want = KZPrefBool(kKZKeyHideDot, YES);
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
    double sc = KZPrefNum(kKZKeyScale, 1.0);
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
    v.matName = KZEyeSelName();
    v.matGen = gEyeMatGen;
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

    double dur = KZPrefNum(kKZKeyDuration, 1.5);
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
    double offx = KZPrefNum(kKZKeyOffX, 0.0);
    double offy = KZPrefNum(kKZKeyOffY, 0.0);

    eye.frame = CGRectMake((CGRectGetWidth(b) - side) / 2.0 + offx,
                           (CGRectGetHeight(b) - side) / 2.0 + offy, side, side);
    eye.layer.cornerRadius = side / 2.0;
    eye.img.frame = eye.bounds;

    NSString *nmNow = KZEyeSelName();
    if (![(eye.matName ?: @"") isEqualToString:nmNow] || eye.matGen != gEyeMatGen) {
        eye.matName = nmNow;
        eye.matGen = gEyeMatGen;
        [eye kzApplyImage];
    }

    double dur = KZPrefNum(kKZKeyDuration, 1.5);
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
    if (!KZPrefBool(kKZKeyEnabled, YES)) return;
    if (!KZEyeAllowed()) return;    // 3-2-1 倒计时期间不动系统界面

    KZEyeDot *eye = nil;
    for (UIView *s in host.subviews) {
        if (s.tag == KZ_EYE_TAG && [s isKindOfClass:[KZEyeDot class]]) { eye = (KZEyeDot *)s; break; }
    }
    if (!eye) {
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
    if (!KZPrefBool(kKZKeyHideDot, YES)) eye.dotHidden = NO;
    else if (hiddenN > 0) eye.dotHidden = YES;
    // 藏不到红点就自动退回「只闪图案」，保证永远不会串色
    [eye kzBreatheSync];

    UIView *pill = KZPillAncestor(host);
    if (pill) {
        if (!gLeadingPills) gLeadingPills = [NSHashTable weakObjectsHashTable];
        [gLeadingPills addObject:pill];
    }
}


#pragma mark - 跳舞式（复刻 DynamicIslandDance）

#define KZ_DANCE_TAG 0x4B5D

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

static void KZInvalidateDanceFrames(void) { gDanceDirty = YES; }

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

static void KZCVLog(NSString *line);

// 2.0.9：跳舞只挂岛容器（SBSystemApertureContainerView）右侧。
// 容器每次 setFrame（变形动画的每一帧）和每 tick 都同步位置；
// 容器不够宽（分离/缩小时）就隐藏，避免出现两只狗或跑出岛外。
static __weak UIView *gCVContainer = nil;
static void KZContainerDanceSync(UIView *cont, CGSize size);

// 2.0.10：岛在变形（morph 动画）时，系统只改一次 setFrame（model 值），
// 中间过程是 CoreAnimation 在动画 presentation 层 → 狗按 model 尺寸摆位会"跑出岛外"。
// 用 CADisplayLink 每帧读取容器的 presentationLayer 尺寸来摆位，跟手。
@interface KZDanceLinker : NSObject
@end
@implementation KZDanceLinker
- (void)tick:(CADisplayLink *)link {
    @try {
        UIView *c = gCVContainer;
        if (!c) return;
        CGSize sz = c.bounds.size;
        CALayer *pl = c.layer.presentationLayer;
        if (pl) sz = pl.bounds.size;
        KZContainerDanceSync(c, sz);
    } @catch (...) {}
}
@end

static CADisplayLink *gDanceLink = nil;
static KZDanceLinker *gDanceLinker = nil;
static void KZStartDanceLink(void) {
    if (gDanceLink) return;
    gDanceLinker = [[KZDanceLinker alloc] init];
    gDanceLink = [CADisplayLink displayLinkWithTarget:gDanceLinker selector:@selector(tick:)];
    [gDanceLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}
static void KZStopDanceLink(void) {
    if (gDanceLink) { [gDanceLink invalidate]; gDanceLink = nil; }
    gDanceLinker = nil;
}

static void KZContainerDanceSync(UIView *cont, CGSize passedSize) {
    (void)passedSize;
    if (!cont) return;
    // 2.0.14：一律读容器 presentation layer 的「当前视觉尺寸」——
    // 变形动画中间帧只有 presention 是准的；tick/setFrame 传的 model 尺寸会把狗又拉出岛外。
    CGSize size = cont.bounds.size;
    @try {
        CALayer *pl = cont.layer.presentationLayer;
        if (pl) size = pl.bounds.size;
    } @catch (...) {}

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
    BOOL inNormal = (size.width >= 188.0 && size.width <= 210.0 &&
                     size.height >= 32.0 && size.height <= 50.0);
    BOOL ok = inNormal && gPrefOn && KZEyeAllowed();

    KZDanceView *v = nil;
    for (UIView *s in cont.subviews) {
        if (s.tag == KZ_DANCE_TAG) { v = (KZDanceView *)s; break; }
    }
    if (!ok) {
        if (v && !v.hidden) v.hidden = YES;
        return;
    }
    NSArray<UIImage *> *frames = KZDanceFrames();
    if (!frames.count) { if (v) v.hidden = YES; return; }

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
        KZCVLog([NSString stringWithFormat:@"cont-dog16 frames=%lu w=%.1f h=%.1f",
                 (unsigned long)frames.count, size.width, size.height]);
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
        KZCVLog([NSString stringWithFormat:@"cont-dog16 switch frames=%lu", (unsigned long)frames.count]);
    }
    CGFloat side = KZEyeSide();
    if (side > size.height - 2.0) side = size.height - 2.0;
    if (side < 6.0) side = 6.0;
    CGFloat cx = size.width - size.height / 2.0;   // 右圆帽中心
    CGRect nf = CGRectMake(cx - side / 2.0, (size.height - side) / 2.0, side, side);
    BOOL wasHidden = v.hidden;
    if (!CGRectEqualToRect(v.frame, nf)) v.frame = nf;   // 尺寸没变就不碰 frame（避免每帧触发布局）
    if (wasHidden) {
        v.hidden = NO;
        [cont bringSubviewToFront:v];
    }
    if (!v.isAnimating) [v startAnimating];
}
static void KZSweepDance(UIView *v, NSInteger depth) {
    if (!v || depth > 24) return;
    for (UIView *s in [v.subviews copy]) {
        if (s.tag == KZ_DANCE_TAG) { [s removeFromSuperview]; continue; }
        KZSweepDance(s, depth + 1);
    }
}
static void KZRemoveAllDance(void) {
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
static NSString *gCVLogLast = nil;
static NSMutableString *gCVLogBuf = nil;
static BOOL gCVLogDirty = NO;
static double gCVLogFlushedAt = 0;

// 2.0.19：日志先攒在内存里，最多每 0.5 秒落盘一次（原来每次 setFrame 都写偏好 + 写文件）
static void KZCVLogFlush(BOOL force) {
    if (!gCVLogDirty) return;
    double now = CACurrentMediaTime();
    if (!force && gCVLogFlushedAt > 0 && now - gCVLogFlushedAt < 0.5) return;
    gCVLogDirty = NO;
    gCVLogFlushedAt = now;
    if (!gCVLogBuf) return;
    CFPreferencesSetAppValue(CFSTR("cvlog"), (__bridge CFStringRef)[gCVLogBuf copy], CFSTR(KZ_DOMAIN));
    CFPreferencesAppSynchronize(CFSTR(KZ_DOMAIN));
    @try {
        [gCVLogBuf writeToFile:@"/var/mobile/DynamicIsland/cvlog.txt" atomically:YES
                      encoding:NSUTF8StringEncoding error:nil];
    } @catch (...) {}
}
static void KZCVLog(NSString *line) {
    if (gCVLogLast && [gCVLogLast isEqualToString:line]) return;
    gCVLogLast = line;
    if (!gCVLogBuf) gCVLogBuf = [NSMutableString string];
    [gCVLogBuf appendFormat:@"%@\n", line];
    if (gCVLogBuf.length > 1500) [gCVLogBuf deleteCharactersInRange:NSMakeRange(0, gCVLogBuf.length - 1200)];
    gCVLogDirty = YES;
    KZCVLogFlush(NO);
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

static void (*origCVSetFrame)(id, SEL, CGRect);
static void kzCVSetFrame(id self, SEL _cmd, CGRect r) {
    @try {
        NSString *aid = nil;
        @try { aid = [self accessibilityIdentifier]; } @catch (...) {}
        if ([aid isKindOfClass:[NSString class]] && aid.length > 0) {
            NSString *low = aid.lowercaseString;
            if ([low containsString:@"screenrecording"]) {
                gCVContainer = self;
                if (KZStretchEnabled()) {
                    CGFloat ow = r.size.width, ox = r.origin.x, oh = r.size.height;
                    NSString *act = @"none";
                    // 2.0.4：只保留「宽 170~215 → 193 居中」这一条（小宽度分支会粘住已删）
                    if (ow >= 170.0 && ow <= 215.0) {
                        static CGFloat gSW = 0;
                        if (gSW <= 0) {
                            for (UIWindow *w in KZAllWindows()) {
                                gSW = CGRectGetWidth(w.bounds);
                                if (gSW > 0) break;
                            }
                            if (gSW <= 0) {
                                @try { gSW = CGRectGetWidth([UIScreen mainScreen].bounds); } @catch (...) {}
                            }
                            if (gSW <= 0) gSW = 393.0;
                        }
                        r.size.width = 193.0;
                        r.origin.x = gSW / 2.0 - r.size.width / 2.0;
                        act = @"to193";
                    }
                    NSString *tail = aid.length > 46 ? [aid substringFromIndex:aid.length - 46] : aid;
                    KZCVLog([NSString stringWithFormat:@"v" KZ_VER " w=%.1f x=%.1f h=%.1f c=%ld %@ | %@",
                             ow, ox, oh, (long)KZCachedContainerCount(), act, tail]);
                }
                // 容器级跳舞同步（每次 setFrame 都跟手，变形时不会跑出岛）
                KZContainerDanceSync(self, r.size);
            }
        }
    } @catch (...) {}
    origCVSetFrame(self, _cmd, r);
}

#pragma mark - hooks

static id (*origLeading)(id, SEL);
static id kzLeading(id self, SEL _cmd) {
    id v = nil;
    @try { v = origLeading ? origLeading(self, _cmd) : nil; } @catch (...) {}
    if (KZIsRecording(self)) {
        if ([v isKindOfClass:[UIView class]]) KZInjectInto((UIView *)v, @"leadingView");
    }
    return v;
}
static id (*origExpLeading)(id, SEL);
static id kzExpLeading(id self, SEL _cmd) {
    id v = nil;
    @try { v = origExpLeading ? origExpLeading(self, _cmd) : nil; } @catch (...) {}
    if (KZIsRecording(self)) {
        if ([v isKindOfClass:[UIView class]]) KZInjectInto((UIView *)v, @"expandedLeadingView");
    }
    return v;
}
static id (*origMinimal)(id, SEL);
static id kzMinimal(id self, SEL _cmd) {
    id v = nil;
    @try { v = origMinimal ? origMinimal(self, _cmd) : nil; } @catch (...) {}
    if (KZIsRecording(self)) {
        if ([v isKindOfClass:[UIView class]]) KZInjectInto((UIView *)v, @"minimalView");
    }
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
    if ([c instancesRespondToSelector:s1]) { MSHookMessageEx(c, s1, (IMP)kzLeading, (IMP *)&origLeading); n++; }
    if ([c instancesRespondToSelector:s2]) { MSHookMessageEx(c, s2, (IMP)kzExpLeading, (IMP *)&origExpLeading); n++; }
    if ([c instancesRespondToSelector:s3]) { MSHookMessageEx(c, s3, (IMP)kzMinimal, (IMP *)&origMinimal); n++; }
    if ([c instancesRespondToSelector:s4]) { MSHookMessageEx(c, s4, (IMP)kzPref, (IMP *)&origPref); n++; }
    if ([c instancesRespondToSelector:s5]) { MSHookMessageEx(c, s5, (IMP)kzMax, (IMP *)&origMax); n++; }
    Class cv = NSClassFromString(@"SBSystemApertureContainerView");
    if (cv) {
        SEL sf = NSSelectorFromString(@"setFrame:");
        if ([cv instancesRespondToSelector:sf]) {
            MSHookMessageEx(cv, sf, (IMP)kzCVSetFrame, (IMP *)&origCVSetFrame);
            n++;
        }
    }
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
    KZRemoveAllDance();
}

static void KZTick(void) {
    KZCVLogFlush(NO);
    KZInstall();

    // 总开关：关掉立刻清除；重新打开立刻重扫注入
    static BOOL gSwitchWasOn = YES;
    BOOL on = KZPrefBool(kKZKeyEnabled, YES);
    if (!on) {
        if (gSwitchWasOn) {
            gSwitchWasOn = NO;
            KZStopDanceLink();
            KZRemoveAllEyes();
            KZCVLogFlush(YES);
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
            KZStartDanceLink();
            KZInvalidateDanceFrames();
            gSeen = nil;
            if (gLeadingPills) [gLeadingPills removeAllObjects];
            PLog(@"[state] 录屏开始 cap=%d rec=%d gate=%.1f/0.35", (int)KZCaptured(), (int)KZRecorderRecording(), gEyeGate);
        }
    } else if (gWasActive) {
        // 录屏结束：0.2 秒内都检测不到（连续 2 个 tick）就立刻清理。
        // 2.0.4 以前是 3 秒宽限，结果系统停止录屏时显示的「转圈」会和我们的素材重叠。
        // 暂停时 isRecording 仍为 YES（active 保持 YES），不会走到这里。
        if ((now - gLastActiveAt) > 0.2) {
            gWasActive = NO;
            gActiveSince = 0;
            KZCVLogFlush(YES);
            KZStopDanceLink();
            gSeen = nil;
            if (gHosts && gHosts.count) {
                for (UIView *h in [[gHosts allObjects] copy]) {
                    for (UIView *s in [h.subviews copy]) {
                        if (s.tag == KZ_EYE_TAG) [s removeFromSuperview];
                    }
                }
                [gHosts removeAllObjects];
                KZRestoreHiddenContent();
                KZRemoveAllDance();
                if (gLeadingPills) [gLeadingPills removeAllObjects];
                KZOnce(@"clean", @"[inject] 录屏结束，已移除素材");
            }
            PLog(@"[state] captured=0");
        }
        // 过渡期间不再扫描/注入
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
    if (gCVContainer) {
        UIView *cont = gCVContainer;
        if (cont.window) KZContainerDanceSync(cont, cont.bounds.size);
    }
}

// 改设置：原地刷新（不销毁，避免素材消失）
static void KZReapply(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        KZPrefCacheClear();
        gSeen = nil;
        KZInvalidateDanceFrames();
        KZInvalidateEyeMaterial();
        if (!KZPrefBool(kKZKeyEnabled, YES)) {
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
        NSString *curApply = [NSString stringWithFormat:@"%.2f|%.1f|%.1f|%.2f|%@",
                              KZPrefNum(kKZKeyScale, 1.0), KZPrefNum(kKZKeyOffX, 0.0), KZPrefNum(kKZKeyOffY, 0.0),
                              KZPrefNum(kKZKeyDuration, 1.5), KZEyeSelName()];
        if (![curApply isEqualToString:lastApply ?: @""]) {
            lastApply = curApply;
        PLog(@"[apply] scale=%.2f offX=%.1f offY=%.1f dur=%.2f preset=%@",
             KZPrefNum(kKZKeyScale, 1.0), KZPrefNum(kKZKeyOffX, 0.0), KZPrefNum(kKZKeyOffY, 0.0),
             KZPrefNum(kKZKeyDuration, 1.5), KZEyeSelName());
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
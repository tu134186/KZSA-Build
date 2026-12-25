#import "../Common/KZTweakCommon.h"
#import "KZEyeAPI.h"
#import "../../kzpresets_b64.h"

static NSHashTable *gHosts = nil;
static NSHashTable *gLeadingPills = nil;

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

NSString *KZEyeSelName(void) {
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
void KZInvalidateEyeMaterial(void) { gEyeMatGen++; }

// 2.3.0：给覆盖模式用——取当前选中的写轮眼图片（不建视图、不碰容器）
UIImage *KZEyeCurrentImage(void) {
    return KZEyeImageForName(KZEyeSelName());
}

#pragma mark - 写轮眼视图

@interface KZEyeDot : UIView
@property (nonatomic, strong) UIImageView *img;
@property (nonatomic) double spinDur;
@property (nonatomic) BOOL spinReverse;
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
    BOOL rev = KZPrefBool(kKZKeyReverseSpin, NO);
    self.spinReverse = rev;
    spin.toValue = @(rev ? -(M_PI * 2.0) : (M_PI * 2.0));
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

void KZRestoreHiddenContent(void) {
    if (!gHiddenByUs) return;
    for (UIView *v in [gHiddenByUs allObjects]) {
        @try { v.hidden = NO; } @catch (id e) { KZCaught(@"KZEye.xm:KZRestoreHiddenContent", e); }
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
    // 2.0.26.4：把写轮眼放在宿主所有子视图的最上层（zPosition 高于系统红点）；
    // 系统若在我们的眼睛之后才把红点作为新子视图加进来，也会被不透明黑底圆盖住
    v.layer.zPosition = 1000.0;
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
    BOOL revNow = KZPrefBool(kKZKeyReverseSpin, NO);
    if (fabs(dur - eye.spinDur) > 0.001 || revNow != eye.spinReverse) {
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
    } @catch (id e) { KZCaught(@"KZEye.xm:KZElemIdent", e); }
    return nil;
}
BOOL KZIsRecording(id elem) {
    NSString *s = KZElemIdent(elem);
    return s.length > 0 && [s.lowercaseString containsString:@"screenrecording"];
}

#pragma mark - 主动扫描：不依赖系统再次调用 getter



// 从 SystemAperture 控制器直接拿 registeredElements —— 比扫视图树可靠
static id KZFindRecordingElementViaManager(void) {
    @try {
        id app = [UIApplication sharedApplication];
        SEL cs = NSSelectorFromString(@"systemApertureControllerForMainDisplay");
        if (![app respondsToSelector:cs]) return nil;
        id vc = ((id (*)(id, SEL))objc_msgSend)(app, cs);
        if (!vc) return nil;

        id mgr = nil;
        // 2.0.26.4：沿类继承链找 _systemApertureManager ivar；找不到再确认 respondsToSelector 后才走 KVC，
        // 避免 SBSystemApertureController 上 valueForUndefinedKey 异常（之前每次都计数）
        Class mc = [vc class];
        while (mc && mc != [NSObject class]) {
            Ivar iv = class_getInstanceVariable(mc, "_systemApertureManager");
            if (iv) { mgr = object_getIvar(vc, iv); if (mgr) break; }
            mc = class_getSuperclass(mc);
        }
        if (!mgr) {
            SEL sm = NSSelectorFromString(@"systemApertureManager");
            if ([vc respondsToSelector:sm]) {
                @try { mgr = [vc valueForKey:@"systemApertureManager"]; } @catch (id e) { KZCaught(@"KZEye.xm:KZFindRecordingElementViaManager", e); }
            }
        }
        if (!mgr) return nil;

        SEL rg = NSSelectorFromString(@"registeredElements");
        if (![mgr respondsToSelector:rg]) return nil;
        NSArray *els = ((id (*)(id, SEL))objc_msgSend)(mgr, rg);
        if (![els isKindOfClass:[NSArray class]]) return nil;

        for (id e in els) {
            if (KZIsRecording(e)) return e;
        }
    } @catch (id e) { KZCaught(@"KZEye.xm:KZFindRecordingElementViaManager", e); }
    return nil;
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
    // 2.0.26.3：只对真的有 elementViewProvider 的类才走 KVC，避免每次扫描都抛 valueForUndefinedKey 异常（之前累计 2439 次）
    SEL kvcSel = NSSelectorFromString(@"elementViewProvider");
    if ([v respondsToSelector:kvcSel]) {
        @try { return [v valueForKey:@"elementViewProvider"]; } @catch (id e) { KZCaught(@"KZEye.xm:KZProviderOf", e); }
    }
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
                @try { ((id (*)(id, SEL))objc_msgSend)(rec, sel); found++; } @catch (id e) { KZCaught(@"KZEye.xm:KZScanAccessories", e); }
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
void KZRescanInject(void) {
    if (KZOverlayMode()) return;   // 2.3.0：覆盖模式不扫容器
    KZScanAccessories();
}

#pragma mark - 注入（纯叠加：红点被盖住，系统内容一律保留）

static void KZTrack(UIView *v) {
    if (!gHosts) gHosts = [NSHashTable weakObjectsHashTable];
    [gHosts addObject:v];
}

void KZInjectInto(UIView *host, NSString *slot) {
    if (!host) return;
    if (KZOverlayMode()) return;   // 2.3.0：覆盖模式不往容器里注入
    KZTrack(host);
    if (!KZPrefBool(kKZKeyEnabled, YES)) return;
    if (!KZEyeAllowed()) return;    // 3-2-1 倒计时期间不动系统界面

    KZEyeDot *eye = nil;
    for (UIView *s in host.subviews) {
        if (s.tag == KZ_EYE_TAG && [s isKindOfClass:[KZEyeDot class]]) { eye = (KZEyeDot *)s; break; }
    }
    if (!eye) {
        // 2.0.26.1：先隐藏系统原内容（红点），再放上不透明的黑底圆；只在圆里淡入图案
        KZHideSystemContent(host, nil);
        eye = KZMakeEye(KZEyeSide());
        eye.alpha = 1.0;
        eye.img.alpha = 0.0;
        [host addSubview:eye];
        [UIView animateWithDuration:0.18 delay:0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{ eye.img.alpha = 1.0; }
                         completion:nil];
        if (KZDiagOn()) {
            KZOnce([NSString stringWithFormat:@"inj-%@", slot],
                   [NSString stringWithFormat:@"[inject] %@ ← %@ %.0fx%.0f t=%.2f",
                    slot, NSStringFromClass(host.class),
                    CGRectGetWidth(host.bounds), CGRectGetHeight(host.bounds),
                    KZActiveElapsed()]);
        }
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

#pragma mark - 对外清理/重排接口（给 Core 用）

// 递归扫全窗口，把所有 tag==KZ_EYE_TAG 的视图摘掉（不依赖 gHosts 记录）
static void KZSweepEyes(UIView *v, NSInteger depth) {
    if (!v || depth > 24) return;
    for (UIView *s in [v.subviews copy]) {
        if (s.tag == KZ_EYE_TAG) { [s removeFromSuperview]; continue; }
        KZSweepEyes(s, depth + 1);
    }
}

NSInteger KZEyeTrackedCount(void) {
    return gHosts ? (NSInteger)gHosts.count : 0;
}

void KZEyeRelayoutAll(NSString *slot, BOOL onlyInWindow) {
    if (!gHosts) return;
    for (UIView *h in [[gHosts allObjects] copy]) {
        if (onlyInWindow && !h.window) continue;
        KZInjectInto(h, slot);
    }
}

void KZEyeClearTracked(void) {
    if (gHosts && gHosts.count) {
        for (UIView *h in [[gHosts allObjects] copy]) {
            for (UIView *s in [h.subviews copy]) {
                if (s.tag == KZ_EYE_TAG) [s removeFromSuperview];
            }
        }
        [gHosts removeAllObjects];
    }
    KZEyeResetPills();
}

void KZEyeResetPills(void) {
    if (gLeadingPills) [gLeadingPills removeAllObjects];
}

void KZEyeRemoveAll(void) {
    for (UIWindow *w in KZAllWindows()) KZSweepEyes(w, 0);
    KZRestoreHiddenContent();
    if (gHosts) [gHosts removeAllObjects];
    if (gLeadingPills) [gLeadingPills removeAllObjects];
}

#pragma mark - 2.0.26.8 逐帧诊断日志（诊断模式）

// 每帧（Dance 的 displaylink 调用）记录左眼状态：
//   e 时间 host=宿主bounds htr=宿主transform a,d hps=宿主presentation bounds
//     ptr=宿主presentation transform a,d eye=眼睛frame vw=眼睛在窗口里的实际视觉大小 S/H=显示或隐藏
static double gEyeDiagT0 = 0;

// 2.2.2 图层诊断（只在诊断模式、状态变化时写一行 c）：
//   role=   宿主是 element 的哪个附件视图（leadingView / expandedLeadingView / minimalView / trailingView）
//   layoutMode= element 当前 layoutMode（1 一般是最小态）
//   L0..Ln = 从宿主往上的父链，每层类名 + presentation 缩放 a,d + 尺寸（看哪层被缩成 0）
static NSString *KZShortCls22(Class c) {
    NSString *n = NSStringFromClass(c);
    if ([n hasPrefix:@"SBSystemAperture"]) n = [n substringFromIndex:16];
    return n.length > 26 ? [n substringToIndex:26] : n;
}
static double gChainAt22 = 0;
static NSString *gChainKey22 = nil;
static void KZDiagChain22(UIView *host, CGFloat vwW, double now) {
    if (!host) return;
    NSInteger bucket = (NSInteger)(vwW / 20.0);
    NSString *key = [NSString stringWithFormat:@"%@|%ld", KZShortCls22([host class]), (long)bucket];
    if (gChainKey22 && [gChainKey22 isEqualToString:key] && now - gChainAt22 < 1.5) return;
    gChainKey22 = key; gChainAt22 = now;

    id el = KZProviderOf(host);
    NSMutableString *role = [NSMutableString string];
    NSString *lm = @"?";
    if (el) {
        NSArray *names = @[@"leadingView", @"expandedLeadingView", @"minimalView", @"trailingView"];
        for (NSString *nm in names) {
            SEL s = NSSelectorFromString(nm);
            if (![el respondsToSelector:s]) continue;
            @try {
                id v = ((id (*)(id, SEL))objc_msgSend)(el, s);
                if (v == host) [role appendFormat:@"%@,", nm];
            } @catch (id e) { }
        }
        SEL lmSel = NSSelectorFromString(@"layoutMode");
        if ([el respondsToSelector:lmSel]) {
            @try { lm = [NSString stringWithFormat:@"%lld", (long long)((long long (*)(id, SEL))objc_msgSend)(el, lmSel)]; } @catch (id e) { }
        }
    }
    NSMutableString *cs = [NSMutableString string];
    UIView *cur = host;
    NSInteger lv = 0;
    while (cur && lv < 14) {
        CALayer *pl = cur.layer.presentationLayer ?: cur.layer;
        CGSize sz = pl ? pl.bounds.size : cur.bounds.size;
        CGFloat a = 1.0, d = 1.0;
        if (pl) { a = pl.transform.m11; d = pl.transform.m22; }
        [cs appendFormat:@"\n  L%ld %@ a=%.2f d=%.2f %.0fx%.0f", (long)lv, KZShortCls22(cur.class), a, d, sz.width, sz.height];
        if (cur == cur.window) break;
        cur = cur.superview; lv++;
    }
    KZCVLog([NSString stringWithFormat:@"c %6.2f role=%@ lm=%@ el=%@%@",
             now - gEyeDiagT0, role.length ? role : @"?", lm, el ? KZShortCls22([el class]) : @"?", cs]);
}
void KZEyeDiagFrame(void) {
    if (!KZDiagOn()) return;
    @try {
        UIView *host = nil;
        KZEyeDot *eye = nil;
        if (gHosts) {
            for (UIView *h in [gHosts allObjects]) {
                if (!h.window) continue;
                for (UIView *s in h.subviews) {
                    if (s.tag == KZ_EYE_TAG && [s isKindOfClass:[KZEyeDot class]]) { host = h; eye = (KZEyeDot *)s; break; }
                }
                if (eye) break;
            }
        }
        if (!eye || !host) return;
        double now = CACurrentMediaTime();
        if (gEyeDiagT0 <= 0) gEyeDiagT0 = now;
        CGSize bs = host.bounds.size;
        CGAffineTransform tr = host.transform;
        CGSize hps = bs;
        CGAffineTransform ptr = tr;
        CALayer *pl = host.layer.presentationLayer;
        if (pl) {
            hps = pl.bounds.size;
            CATransform3D t3 = pl.transform;
            ptr = CGAffineTransformMake(t3.m11, t3.m12, t3.m21, t3.m22, t3.m41, t3.m42);
        }
        CGSize vs = eye.frame.size;
        @try {
            CALayer *ep = eye.layer.presentationLayer ?: eye.layer;
            CALayer *wl = host.window.layer.presentationLayer ?: host.window.layer;
            if (ep && wl) {
                CGRect r = [ep convertRect:ep.bounds toLayer:wl];
                vs = r.size;
            }
        } @catch (...) {}
        KZCVLog([NSString stringWithFormat:@"e %6.2f host=%.1fx%.1f htr=%.2f,%.2f hps=%.1fx%.1f ptr=%.2f,%.2f eye=%.1fx%.1f vw=%.1fx%.1f %@",
                 now - gEyeDiagT0, bs.width, bs.height, tr.a, tr.d,
                 hps.width, hps.height, ptr.a, ptr.d,
                 eye.frame.size.width, eye.frame.size.height, vs.width, vs.height,
                 eye.hidden ? @"H" : @"S"]);
        KZDiagChain22(host, vs.width, now);
    } @catch (id e) { KZCaught(@"KZEye.xm:KZEyeDiagFrame", e); }
}

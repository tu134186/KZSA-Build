#import <objc/runtime.h>
#import "../Common/KZTweakCommon.h"
#import "../Eye/KZEyeAPI.h"
#import "../Dance/KZDanceAPI.h"
#import "KZOverlayAPI.h"

// 2.4.0 覆盖模式：照开源 DynamicIslandDance-Build 2.6.2 的做法（透明覆盖层只画素材）：
//   * 覆盖窗口在灵动岛窗口之上，pointInside 返回 NO → 不吃触摸（点岛、点「结束」照旧走系统）
//   * 写轮眼精灵：画在系统「录屏红点」(SBRecordingIndicatorView) 的屏幕位置上，
//     并把红点 alpha 设 0.02 藏掉；没有红点时退到带 ScreenRecording 标记的胶囊（宽岛放左端）
//   * 跳舞精灵：画在有 NowPlaying 标记、且找到专辑封面的胶囊里，放在「封面对面的那一端」；
//     没有音乐胶囊（只录屏时）退到带 ScreenRecording 标记的胶囊右端
//   * 不画假岛、不改 frame、不 hidden 任何容器

@interface KZOverlayWindow : UIWindow
@end
@implementation KZOverlayWindow
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event { (void)point; (void)event; return NO; }
@end

static KZOverlayWindow *gOvWin = nil;
static UIView *gOvStage = nil;
static UIImageView *gOvEye = nil;
static UIImageView *gOvDance = nil;

static double gOvEyeSpinDur = -1;
static BOOL gOvEyeRev = NO;
static BOOL gOvBreathe = NO;
static double gOvBreatheDur = -1, gOvBreatheMin = -1;

static NSArray<UIImage *> *gOvFrames = nil;
static NSTimeInterval gOvFramesDur = -1;
static UIImage *gOvEyeImg = nil;

static const void *kOvDotAlpha = &kOvDotAlpha;

static UIWindowScene *KZOvScene(void) {
    @try {
        for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
            if ([sc isKindOfClass:[UIWindowScene class]] && sc.activationState == UISceneActivationStateForegroundActive)
                return (UIWindowScene *)sc;
        }
        for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
            if ([sc isKindOfClass:[UIWindowScene class]]) return (UIWindowScene *)sc;
        }
    } @catch (id e) { KZCaught(@"KZOverlay.xm:KZOvScene", e); }
    return nil;
}

// 2.4.1：除 connectedScenes 的窗口外，再补上 UIApplication.windows（防有窗口不在 scene.windows 里）
static NSArray<UIWindow *> *KZOvWindows(void) {
    NSMutableArray<UIWindow *> *out = [NSMutableArray array];
    @try {
        for (UIWindow *w in KZAllWindows()) if (w && ![out containsObject:w]) [out addObject:w];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        for (UIWindow *w in [UIApplication sharedApplication].windows) if (w && ![out containsObject:w]) [out addObject:w];
#pragma clang diagnostic pop
    } @catch (id e) { KZCaught(@"KZOverlay.xm:KZOvWindows", e); }
    return out;
}

// 2.4.1：取「其它窗口」里最高的 windowLevel（不过滤类名——灵动岛窗口类名各版本不一样，漏一个就被压在下面）
static CGFloat KZOvMaxOtherLevel(void) {
    // 2.4.2：只认「正常范围」的窗口层级。
    // 2.4.1 日志里 lvl/max 都是 DBL_MAX（1.797693e308）→ 系统里有个 windowLevel 天文数字的窗口，
    // 我们取 max 后 +100 饱和成 DBL_MAX，层级和它一样 → 又被压在下面。
    // 过滤：自己的覆盖窗口、非有限值、> 1e9 的异常层级都不算。
    CGFloat mx = 0;
    for (UIWindow *iw in KZOvWindows()) {
        if (!iw || iw == gOvWin) continue;
        @try {
            NSString *cn = NSStringFromClass(iw.class);
            if ([cn rangeOfString:@"KZOverlayWindow"].location != NSNotFound) continue;
        } @catch (id e) { }
        CGFloat lv = iw.windowLevel;
        if (!isfinite(lv) || lv > 1e9) continue;
        if (lv > mx) mx = lv;
    }
    return mx;
}

// 2.4.2：诊断用——给 max 来源的窗口类名（截 24 字），下次日志能直接看出是谁
static NSString *KZOvTopOtherName(void) {
    CGFloat mx = 0; NSString *nm = @"-";
    for (UIWindow *iw in KZOvWindows()) {
        if (!iw || iw == gOvWin) continue;
        @try {
            NSString *cn = NSStringFromClass(iw.class);
            if ([cn rangeOfString:@"KZOverlayWindow"].location != NSNotFound) continue;
        } @catch (id e) { }
        CGFloat lv = iw.windowLevel;
        if (!isfinite(lv) || lv > 1e9) continue;
        if (lv > mx) { mx = lv; nm = NSStringFromClass(iw.class) ?: @"-"; }
    }
    return nm.length > 24 ? [nm substringToIndex:24] : nm;
}

// 2.4.1：每帧抬高：覆盖窗口必须比其它所有窗口都高（否则素材被岛的黑色背板盖住 = 隐藏下面了）
static void KZOvRaise(void) {
    if (!gOvWin) return;
    CGFloat want = KZOvMaxOtherLevel() + 100.0;
    if (want < 10000000.0) want = 10000000.0;
    if (gOvWin.windowLevel < want - 0.5) gOvWin.windowLevel = want;
}

static void KZOvEnsure(void) {
    if (gOvWin && gOvStage) return;
    @try {
        UIWindowScene *scene = KZOvScene();
        KZOverlayWindow *w = scene ? [[KZOverlayWindow alloc] initWithWindowScene:scene]
                                   : [[KZOverlayWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        w.frame = [UIScreen mainScreen].bounds;
        gOvWin = w;
        KZOvRaise();
        w.backgroundColor = [UIColor clearColor];
        w.userInteractionEnabled = NO;
        w.hidden = YES;
        UIViewController *vc = [[UIViewController alloc] init];
        vc.view.backgroundColor = [UIColor clearColor];
        vc.view.userInteractionEnabled = NO;
        w.rootViewController = vc;

        UIView *stage = [[UIView alloc] initWithFrame:w.bounds];
        stage.backgroundColor = [UIColor clearColor];
        stage.userInteractionEnabled = NO;
        [vc.view addSubview:stage];

        UIImageView *eye = [[UIImageView alloc] initWithFrame:CGRectZero];
        eye.contentMode = UIViewContentModeScaleAspectFill;
        eye.clipsToBounds = YES;
        eye.backgroundColor = [UIColor blackColor];
        eye.userInteractionEnabled = NO;
        eye.hidden = YES;
        [stage addSubview:eye];

        UIImageView *dance = [[UIImageView alloc] initWithFrame:CGRectZero];
        dance.contentMode = UIViewContentModeScaleAspectFit;
        dance.backgroundColor = [UIColor clearColor];
        dance.userInteractionEnabled = NO;
        dance.hidden = YES;
        [stage addSubview:dance];

        gOvStage = stage; gOvEye = eye; gOvDance = dance;
    } @catch (id e) { KZCaught(@"KZOverlay.xm:KZOvEnsure", e); gOvWin = nil; }
}

// 把被我们压暗过的系统视图（红点）恢复原来的 alpha
static void KZOvRestoreOriginals(void) {
    @try {
        NSMutableArray<UIView *> *stack = [NSMutableArray array];
        for (UIWindow *w in KZAllWindows()) {
            if (gOvWin && w == gOvWin) continue;
            [stack addObject:w];
        }
        NSInteger guard = 0;
        while (stack.count && guard++ < 6000) {
            UIView *v = stack.lastObject; [stack removeLastObject];
            NSNumber *da = objc_getAssociatedObject(v, kOvDotAlpha);
            if (da) {
                v.alpha = da.doubleValue;
                objc_setAssociatedObject(v, kOvDotAlpha, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            for (UIView *s in v.subviews) [stack addObject:s];
        }
    } @catch (id e) { KZCaught(@"KZOverlay.xm:restore", e); }
}

void KZOverlayTeardown(void) {
    @try {
        if (gOvWin) gOvWin.hidden = YES;
        if (gOvEye) { gOvEye.hidden = YES; [gOvEye.layer removeAnimationForKey:@"kzOvSpin"]; [gOvEye.layer removeAnimationForKey:@"kzOvBreathe"]; }
        if (gOvDance) { gOvDance.hidden = YES; [gOvDance stopAnimating]; }
        KZOvRestoreOriginals();
        gOvFrames = nil; gOvFramesDur = -1; gOvEyeImg = nil;
        gOvEyeSpinDur = -1; gOvBreathe = NO; gOvBreatheDur = -1; gOvBreatheMin = -1;
    } @catch (id e) { KZCaught(@"KZOverlay.xm:teardown", e); }
}

// 屏幕坐标（window → screen 两级换算；灵动岛在独立 window 里，toView:nil 会算错）
static CGRect KZOvScreenRect(UIView *v) {
    if (!v || !v.window) return CGRectZero;
    CGRect r = CGRectZero;
    @try {
        r = [v convertRect:v.bounds toView:v.window];
        r = [v.window convertRect:r toWindow:nil];
    } @catch (id e) { return CGRectZero; }
    return r;
}

static BOOL KZOvOnScreen(CGRect r) {
    if (r.size.width < 1.0 || r.size.height < 1.0) return NO;
    CGRect s = [UIScreen mainScreen].bounds;
    return CGRectGetMinX(r) > -10 && CGRectGetMaxX(r) < s.size.width + 10
        && CGRectGetMinY(r) > -10 && CGRectGetMaxY(r) < s.size.height + 10;
}

static CGRect KZOvSquareAround(CGPoint center, CGFloat side) {
    return CGRectMake(center.x - side / 2.0, center.y - side / 2.0, side, side);
}

// 屏幕上的灵动岛容器（类名完全等于 SBSystemApertureContainerView）
static NSArray<UIView *> *KZOvPills(void) {
    NSMutableArray<UIView *> *out = [NSMutableArray array];
    NSMutableArray<UIView *> *stack = [NSMutableArray array];
    for (UIWindow *w in KZAllWindows()) {
        if (gOvWin && w == gOvWin) continue;
        [stack addObject:w];
    }
    NSInteger guard = 0;
    while (stack.count && guard++ < 6000) {
        UIView *v = stack.lastObject; [stack removeLastObject];
        if ([NSStringFromClass(v.class) isEqualToString:@"SBSystemApertureContainerView"] &&
            v.window && !v.hidden && v.alpha > 0.01) {
            CGSize b = v.bounds.size;
            if (b.width >= 18 && b.width <= 330 && b.height >= 16 && b.height <= 96) {
                CGRect r = KZOvScreenRect(v);
                if (KZOvOnScreen(r)) [out addObject:v];
            }
        }
        for (UIView *s in v.subviews) [stack addObject:s];
    }
    return out;
}

static BOOL KZOvPillHasTag(UIView *pill, NSString *token, NSInteger depth) {
    if (!pill || depth < 0) return NO;
    id ident = pill.accessibilityIdentifier;
    if ([ident isKindOfClass:[NSString class]] && [(NSString *)ident containsString:token]) return YES;
    for (UIView *s in pill.subviews) if (KZOvPillHasTag(s, token, depth - 1)) return YES;
    return NO;
}

// 系统的录屏红点（SBRecordingIndicatorView 等，类名含 RecordingIndicator）
static NSArray<UIView *> *KZOvDots(void) {
    NSMutableArray<UIView *> *out = [NSMutableArray array];
    NSMutableArray<UIView *> *stack = [NSMutableArray array];
    for (UIWindow *w in KZAllWindows()) {
        if (gOvWin && w == gOvWin) continue;
        [stack addObject:w];
    }
    NSInteger guard = 0;
    while (stack.count && guard++ < 6000) {
        UIView *v = stack.lastObject; [stack removeLastObject];
        if ([NSStringFromClass(v.class) containsString:@"RecordingIndicator"]) {
            CGSize b = v.bounds.size;
            CGFloat m = MAX(b.width, b.height);
            if (m >= 1.5 && m <= 26.0 && v.window) [out addObject:v];
        }
        for (UIView *s in v.subviews) [stack addObject:s];
    }
    return out;
}

// 在胶囊里找专辑封面：返回图像 + 它在屏幕上的可见矩形（与胶囊取交集）
static UIImageView *KZOvArtworkInPill(UIView *pill, CGRect *visibleOut) {
    CGRect pr = KZOvScreenRect(pill);
    if (CGRectEqualToRect(pr, CGRectZero)) return nil;
    UIImageView *best = nil;
    CGRect bestVis = CGRectZero;
    CGFloat bestScore = -1;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:pill];
    while (stack.count) {
        UIView *v = stack.lastObject; [stack removeLastObject];
        if ([v isKindOfClass:[UIImageView class]]) {
            UIImageView *iv = (UIImageView *)v;
            if (iv.image) {
                CGRect ar = KZOvScreenRect(iv);
                CGRect vis = CGRectIntersection(ar, pr);
                if (vis.size.height >= 14 && vis.size.width >= 14) {
                    CGFloat sq = 1.0 - fabs(vis.size.width - vis.size.height) / MAX(vis.size.width, vis.size.height);
                    BOOL artClass = [[NSStringFromClass(v.class).lowercaseString stringByReplacingOccurrencesOfString:@" " withString:@""] containsString:@"artwork"];
                    CGFloat score = sq * 2.0 + (artClass ? 1.5 : 0.0);
                    if (score > bestScore) { bestScore = score; best = iv; bestVis = vis; }
                }
            }
        }
        for (UIView *s in v.subviews) [stack addObject:s];
    }
    if (best && visibleOut) *visibleOut = bestVis;
    return best;
}

// 写轮眼：旋转 + 呼吸（和原版素材同一套偏好）
static void KZOvSyncEyeAnims(void) {
    if (!gOvEye) return;
    double dur = KZPrefNum(kKZKeyDuration, 1.5);
    if (dur < 0.05) dur = 1.5;
    BOOL rev = KZPrefBool(kKZKeyReverseSpin, NO);
    if (dur != gOvEyeSpinDur || rev != gOvEyeRev || ![gOvEye.layer animationForKey:@"kzOvSpin"]) {
        gOvEyeSpinDur = dur; gOvEyeRev = rev;
        [gOvEye.layer removeAnimationForKey:@"kzOvSpin"];
        CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        spin.fromValue = @(0.0);
        spin.toValue = @(rev ? -(M_PI * 2.0) : (M_PI * 2.0));
        spin.duration = dur;
        spin.repeatCount = INFINITY;
        spin.removedOnCompletion = NO;
        [gOvEye.layer addAnimation:spin forKey:@"kzOvSpin"];
    }
    BOOL br = KZPrefBool(kKZKeyBreathe, YES);
    double bd = KZPrefNum(kKZKeyBreatheDur, 0.5);
    if (bd < 0.10) bd = 0.10;
    if (bd > 3.00) bd = 3.00;
    double bm = KZPrefNum(kKZKeyBreatheMin, 0.30);
    if (bm < 0.02) bm = 0.02;
    if (bm > 1.00) bm = 1.00;
    if (!br) {
        if (gOvBreathe) { [gOvEye.layer removeAnimationForKey:@"kzOvBreathe"]; gOvEye.layer.opacity = 1.0; }
        gOvBreathe = NO;
        return;
    }
    BOOL changed = (br != gOvBreathe) || fabs(bd - gOvBreatheDur) > 0.001 || fabs(bm - gOvBreatheMin) > 0.001;
    if (!changed && [gOvEye.layer animationForKey:@"kzOvBreathe"]) return;
    gOvBreathe = br; gOvBreatheDur = bd; gOvBreatheMin = bm;
    [gOvEye.layer removeAnimationForKey:@"kzOvBreathe"];
    CABasicAnimation *b = [CABasicAnimation animationWithKeyPath:@"opacity"];
    b.fromValue = @(1.0);
    b.toValue = @(bm);
    b.duration = bd;
    b.autoreverses = YES;
    b.repeatCount = INFINITY;
    b.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    b.removedOnCompletion = NO;
    b.fillMode = kCAFillModeForwards;
    [gOvEye.layer addAnimation:b forKey:@"kzOvBreathe"];
}

static void KZOvSyncDance(void) {
    if (!gOvDance) return;
    NSArray<UIImage *> *f = gOvFrames;
    if (!f.count) { gOvDance.hidden = YES; return; }
    double per = KZPrefNum(kKZKeyDanceSpeed, 0.10);
    if (per < 0.02) per = 0.02;
    if (per > 0.5) per = 0.5;
    NSTimeInterval want = f.count * per;
    if (f != gOvDance.animationImages || fabs(want - gOvFramesDur) > 0.001) {
        gOvFramesDur = want;
        [gOvDance stopAnimating];
        gOvDance.animationImages = f;
        gOvDance.animationDuration = want;
        gOvDance.animationRepeatCount = 0;
        [gOvDance startAnimating];
    } else if (!gOvDance.isAnimating) {
        [gOvDance startAnimating];
    }
}

// 写轮眼：先看红点（圆心最准），没有红点退到 ScreenRecording 胶囊
static BOOL KZOvPlaceEye(void) {
    if (!gOvEye) return NO;
    UIImage *img = KZEyeCurrentImage();
    if (!img) { gOvEye.hidden = YES; return NO; }
    if (img != gOvEyeImg) { gOvEyeImg = img; gOvEye.image = img; }

    double sc = KZPrefNum(kKZKeyScale, 1.0);
    if (sc < 0.05) sc = 1.0;
    if (sc > 3.0) sc = 3.0;
    CGFloat cfg = 24.0 * sc;
    if (cfg < 8) cfg = 8;
    if (cfg > 46) cfg = 46;
    double eox = KZPrefNum(kKZKeyOffX, 0.0), eoy = KZPrefNum(kKZKeyOffY, 0.0);

    BOOL placed = NO;
    CGRect frame = CGRectZero;

    for (UIView *dot in KZOvDots()) {
        CGRect dr = KZOvScreenRect(dot);
        if (!KZOvOnScreen(dr)) continue;
        CGFloat side = MIN(cfg, 36.7);
        frame = KZOvSquareAround(CGPointMake(CGRectGetMidX(dr) + eox, CGRectGetMidY(dr) + eoy), side);
        if (!objc_getAssociatedObject(dot, kOvDotAlpha)) {
            objc_setAssociatedObject(dot, kOvDotAlpha, @(dot.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            dot.alpha = 0.02;
        }
        placed = YES;
        break;
    }
    if (!placed) {
        for (UIView *pill in KZOvPills()) {
            if (!KZOvPillHasTag(pill, @"ScreenRecording", 4)) continue;
            CGRect pr = KZOvScreenRect(pill);
            if (CGRectEqualToRect(pr, CGRectZero)) continue;
            CGFloat side = MIN(cfg, pr.size.height);
            CGPoint center;
            if (pr.size.width > pr.size.height * 2.0)
                center = CGPointMake(CGRectGetMinX(pr) + pr.size.height / 2.0, CGRectGetMidY(pr));
            else
                center = CGPointMake(CGRectGetMidX(pr), CGRectGetMidY(pr));
            frame = KZOvSquareAround(CGPointMake(center.x + eox, center.y + eoy), side);
            placed = YES;
            break;
        }
    }
    if (!placed) {
        gOvEye.hidden = YES;
        KZOvRestoreOriginals();
        return NO;
    }
    [UIView performWithoutAnimation:^{ gOvEye.frame = frame; }];
    gOvEye.layer.cornerRadius = frame.size.width / 2.0;
    gOvEye.hidden = NO;
    KZOvSyncEyeAnims();
    return YES;
}

// 跳舞：有 NowPlaying 标记、找到封面的胶囊 → 放封面对面的那一端；没音乐 → 退到录屏胶囊右端
static BOOL KZOvPlaceDance(void) {
    if (!gOvDance) return NO;
    NSArray<UIImage *> *frames = KZDanceCurrentFrames();
    if (!frames.count) { gOvDance.hidden = YES; return NO; }
    gOvFrames = frames;

    UIView *bestPill = nil;
    UIImageView *bestArt = nil;
    BOOL hasArt = NO;
    BOOL artLeft = YES;

    for (UIView *pill in KZOvPills()) {
        if (!KZOvPillHasTag(pill, @"NowPlaying", 5)) continue;
        CGRect vis = CGRectZero;
        UIImageView *art = KZOvArtworkInPill(pill, &vis);
        if (!art || vis.size.height < 14) continue;
        bestPill = pill;
        bestArt = art;
        hasArt = YES;
        break;
    }
    if (hasArt && bestArt && bestPill) {
        // 2.4.3：照 DynamicIslandDance-Build —— 封面视图可能横跨整个胶囊（整屏大图裁圆），
        // 不能拿它的屏幕中点判断左右；转成胶囊坐标系，只有宽度不超过胶囊宽才按中点判断，否则默认在左。
        @try {
            CGRect af = [bestArt convertRect:bestArt.bounds toView:bestPill];
            if (af.size.width > 0 && af.size.width <= bestPill.bounds.size.width + 4) {
                artLeft = CGRectGetMidX(af) < bestPill.bounds.size.width / 2.0;
            }
        } @catch (id e) { KZCaught(@"KZOverlay.xm:artLeft", e); }
    }
    if (!bestPill) {
        for (UIView *pill in KZOvPills()) {
            if (!KZOvPillHasTag(pill, @"ScreenRecording", 4)) continue;
            // 2.4.3：只认「宽胶囊」；39 左右的红点小圆不接（否则小人会叠到写轮眼上）
            CGRect pr0 = KZOvScreenRect(pill);
            if (pr0.size.width < 60.0) continue;
            bestPill = pill;
            hasArt = NO;
            break;
        }
    }
    if (!bestPill) { gOvDance.hidden = YES; return NO; }

    CGRect pr = KZOvScreenRect(bestPill);
    if (CGRectEqualToRect(pr, CGRectZero)) { gOvDance.hidden = YES; return NO; }

    double dsc = KZPrefNum(kKZKeyDanceScale, 1.0);
    if (dsc < 0.05) dsc = 1.0;
    if (dsc > 3.0) dsc = 3.0;
    CGFloat side = 24.0 * dsc;
    if (side > pr.size.height - 2.0) side = pr.size.height - 2.0;
    if (side < 6.0) side = 6.0;

    CGFloat radius = pr.size.height / 2.0;
    CGFloat cx;
    if (hasArt) cx = artLeft ? (CGRectGetMaxX(pr) - radius) : (CGRectGetMinX(pr) + radius);
    else        cx = CGRectGetMaxX(pr) - radius;   // 没音乐时：放录屏胶囊右端（和原版一致）
    CGFloat cy = CGRectGetMidY(pr);
    cx += (CGFloat)KZPrefNum(kKZKeyDanceOffX, 0.0);
    cy += (CGFloat)KZPrefNum(kKZKeyDanceOffY, 0.0);

    // 夹在胶囊内（略微放宽，允许半个半径溢出）
    CGFloat lo = CGRectGetMinX(pr) + side / 2.0 - radius * 0.5;
    CGFloat hi = CGRectGetMaxX(pr) - side / 2.0 + radius * 0.5;
    if (hi < lo) { lo = hi = CGRectGetMidX(pr); }
    if (cx < lo) cx = lo;
    if (cx > hi) cx = hi;

    CGRect frame = KZOvSquareAround(CGPointMake(cx, cy), side);
    [UIView performWithoutAnimation:^{ gOvDance.frame = frame; }];
    gOvDance.hidden = NO;
    KZOvSyncDance();
    return YES;
}

void KZOverlayTick(void) {
    @try {
        if (!KZPrefBool(kKZKeyEnabled, YES) || !KZOverlayMode()) { KZOverlayTeardown(); return; }
        if (!KZRecordingActive() || !KZEyeAllowed()) {
            if (gOvWin) gOvWin.hidden = YES;
            if (gOvEye) gOvEye.hidden = YES;
            if (gOvDance) gOvDance.hidden = YES;
            KZOvRestoreOriginals();
            return;
        }
        KZOvEnsure();
        if (!gOvWin) return;
        KZOvRaise();

        BOOL eye = KZOvPlaceEye();
        BOOL dance = NO;
        if (!KZRecordingPaused()) dance = KZOvPlaceDance();
        else if (gOvDance) { gOvDance.hidden = YES; [gOvDance stopAnimating]; }

        if (eye || dance) gOvWin.hidden = NO;
        else { gOvWin.hidden = YES; }
        static int lastKey = -1;
        int key = (eye ? 1 : 0) | (dance ? 2 : 0) | (gOvWin.hidden ? 0 : 4);
        if (KZDiagOn() && key != lastKey) {
            lastKey = key;
            KZCVLog([NSString stringWithFormat:@"ov eye=%d dance=%d shown=%d lvl=%.0f max=%.0f top=%@",
                     eye ? 1 : 0, dance ? 1 : 0, gOvWin.hidden ? 0 : 1, gOvWin.windowLevel, KZOvMaxOtherLevel(), KZOvTopOtherName()]);
        }
    } @catch (id e) { KZCaught(@"KZOverlay.xm:tick", e); }
}

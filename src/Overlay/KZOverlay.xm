#import "../Common/KZTweakCommon.h"
#import "../Eye/KZEyeAPI.h"
#import "../Dance/KZDanceAPI.h"
#import "KZOverlayAPI.h"

// 2.3.0 覆盖模式（overlayMode）：
//   * 不碰系统容器：不改 frame、不注入子视图、不 hidden（点岛展开大卡 / 点「结束」照旧走系统）。
//   * 自建一个全屏透明窗口（windowLevel 在灵动岛窗口之上，userInteractionEnabled = NO，触摸穿透）。
//   * 在窗口里画：黑色圆角条（把系统胶囊/分离的两个胶囊盖成一条）+ 左写轮眼 + 右跳舞素材。
//   * 每次 tick 扫一眼屏幕上的 SDSystemApertureContainerView，取它们的并集拿来对齐位置；
//     系统展开成大卡（宽 > 300）时整个覆盖层隐藏，让系统自己的大卡露出来。

@interface KZOverlayWindow : UIWindow
@end
@implementation KZOverlayWindow
// 整个窗口不吃任何触摸（点击会落到下面的系统窗口 / 灵动岛）
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event { return nil; }
@end

static KZOverlayWindow *gOvWin = nil;
static UIView *gOvStage = nil;
static UIView *gOvBar = nil;
static UIImageView *gOvEye = nil;
static UIImageView *gOvDance = nil;
static BOOL gOvShown = NO;

static NSArray<UIImage *> *gOvFrames = nil;
static NSTimeInterval gOvFramesDur = -1;
static NSString *gOvEyeName = nil;
static double gOvEyeSpinDur = -1;
static BOOL gOvEyeRev = NO;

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

static void KZOvEnsure(void) {
    if (gOvWin && gOvStage) return;
    @try {
        UIWindowScene *scene = KZOvScene();
        KZOverlayWindow *w = scene ? [[KZOverlayWindow alloc] initWithWindowScene:scene]
                                   : [[KZOverlayWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        w.frame = [UIScreen mainScreen].bounds;
        CGFloat lvl = 0;
        for (UIWindow *iw in KZAllWindows()) {
            NSString *cn = NSStringFromClass(iw.class);
            if ([cn containsString:@"Aperture"] || [cn containsString:@"RecordingIndicator"])
                lvl = MAX(lvl, iw.windowLevel);
        }
        w.windowLevel = MAX(lvl + 100.0, 10000000.0);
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

        UIView *bar = [[UIView alloc] initWithFrame:CGRectZero];
        bar.backgroundColor = [UIColor blackColor];
        bar.userInteractionEnabled = NO;
        bar.layer.cornerCurve = kCACornerCurveContinuous;
        [stage addSubview:bar];

        UIImageView *eye = [[UIImageView alloc] initWithFrame:CGRectZero];
        eye.contentMode = UIViewContentModeScaleAspectFill;
        eye.clipsToBounds = YES;
        eye.backgroundColor = [UIColor blackColor];
        eye.userInteractionEnabled = NO;
        [stage addSubview:eye];

        UIImageView *dance = [[UIImageView alloc] initWithFrame:CGRectZero];
        dance.contentMode = UIViewContentModeScaleAspectFit;
        dance.backgroundColor = [UIColor clearColor];
        dance.userInteractionEnabled = NO;
        [stage addSubview:dance];

        gOvWin = w; gOvStage = stage; gOvBar = bar; gOvEye = eye; gOvDance = dance;
    } @catch (id e) { KZCaught(@"KZOverlay.xm:KZOvEnsure", e); gOvWin = nil; }
}

static void KZOvHide(void) {
    if (gOvWin && !gOvWin.hidden) gOvWin.hidden = YES;
    gOvShown = NO;
}

void KZOverlayTeardown(void) {
    @try {
        KZOvHide();
        if (gOvWin) { gOvWin.hidden = YES; }
        gOvFrames = nil; gOvFramesDur = -1; gOvEyeName = nil; gOvEyeSpinDur = -1;
    } @catch (id e) { KZCaught(@"KZOverlay.xm:teardown", e); }
}

// 屏幕坐标（window → screen 两级换算）
static CGRect KZOvScreenRect(UIView *v) {
    if (!v || !v.window) return CGRectZero;
    CGRect r = CGRectZero;
    @try {
        r = [v convertRect:v.bounds toView:v.window];
        r = [v.window convertRect:r toWindow:nil];
    } @catch (id e) { return CGRectZero; }
    return r;
}

// 扫屏幕上显示着的灵动岛容器（SBSystemApertureContainerView），返回并集与个数
static BOOL KZOvPills(CGRect *outUnion, NSInteger *outCount, BOOL *outBig) {
    CGRect uni = CGRectZero; BOOL any = NO; NSInteger n = 0; BOOL big = NO;
    @try {
        NSMutableArray *stack = [NSMutableArray array];
        for (UIWindow *w in KZAllWindows()) {
            if (gOvWin && w == gOvWin) continue;
            [stack addObject:w];
        }
        NSInteger guard = 0;
        while (stack.count && guard++ < 6000) {
            UIView *v = [stack lastObject]; [stack removeLastObject];
            NSString *cn = NSStringFromClass(v.class);
            if ([cn containsString:@"SBSystemApertureContainerView"] && v.window && !v.hidden && v.alpha > 0.01) {
                CGSize b = v.bounds.size;
                if (b.width >= 18 && b.width <= 500 && b.height >= 16 && b.height <= 140) {
                    CGRect r = KZOvScreenRect(v);
                    if (r.size.width >= 1 && r.size.height >= 1) {
                        uni = any ? CGRectUnion(uni, r) : r; any = YES; n++;
                        if (r.size.width > 300) big = YES;
                    }
                }
            }
            for (UIView *s in v.subviews) [stack addObject:s];
        }
    } @catch (id e) { KZCaught(@"KZOverlay.xm:KZOvPills", e); }
    if (outUnion) *outUnion = uni;
    if (outCount) *outCount = n;
    if (outBig) *outBig = big;
    return any;
}

static void KZOvSyncEye(void) {
    NSString *nm = KZEyeSelName();
    if (![nm isEqualToString:gOvEyeName ?: @""]) {
        gOvEyeName = [nm copy];
        gOvEye.image = KZEyeCurrentImage();
    }
    double dur = KZPrefNum(kKZKeyDuration, 1.5);
    if (dur < 0.05) dur = 1.5;
    BOOL rev = KZPrefBool(kKZKeyReverseSpin, NO);
    if (dur != gOvEyeSpinDur || rev != gOvEyeRev) {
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
}

static void KZOvSyncDance(void) {
    NSArray<UIImage *> *f = KZDanceCurrentFrames();
    if (!f.count) { gOvDance.hidden = YES; return; }
    gOvDance.hidden = NO;
    double per = KZPrefNum(kKZKeyDanceSpeed, 0.10);
    if (per < 0.02) per = 0.02;
    if (per > 0.5) per = 0.5;
    NSTimeInterval want = f.count * per;
    if (f != gOvFrames || fabs(want - gOvFramesDur) > 0.001) {
        gOvFrames = f; gOvFramesDur = want;
        [gOvDance stopAnimating];
        gOvDance.animationImages = f;
        gOvDance.animationDuration = want;
        gOvDance.animationRepeatCount = 0;
        [gOvDance startAnimating];
    } else if (!gOvDance.isAnimating) {
        [gOvDance startAnimating];
    }
}

void KZOverlayTick(void) {
    @try {
        if (!KZPrefBool(kKZKeyEnabled, YES) || !KZOverlayMode()) { KZOvHide(); return; }
        if (!KZRecordingActive() || !KZEyeAllowed() || KZRecordingPaused()) { KZOvHide(); return; }

        CGRect uni = CGRectZero; NSInteger n = 0; BOOL big = NO;
        if (!KZOvPills(&uni, &n, &big) || n <= 0) { KZOvHide(); return; }
        if (big) { KZOvHide(); return; }   // 系统展开大卡：让系统自己显示

        KZOvEnsure();
        if (!gOvWin) return;

        CGFloat h = uni.size.height; if (h < 30) h = 38;
        CGFloat w = uni.size.width + 10.0; if (w < 200.0) w = 200.0;
        CGFloat cx = CGRectGetMidX(uni), cy = CGRectGetMidY(uni);
        CGRect barF = CGRectMake(cx - w / 2.0, cy - h / 2.0, w, h);
        gOvBar.frame = barF;
        gOvBar.layer.cornerRadius = h / 2.0;

        // 左眼
        double sc = KZPrefNum(kKZKeyScale, 1.0);
        if (sc < 0.05) sc = 1.0; if (sc > 3.0) sc = 3.0;
        CGFloat es = 24.0 * sc; if (es < 8) es = 8; if (es > 46) es = 46;
        double eoffx = KZPrefNum(kKZKeyOffX, 0.0), eoffy = KZPrefNum(kKZKeyOffY, 0.0);
        CGFloat ecx = barF.origin.x + h / 2.0 + eoffx;
        CGFloat ecy = CGRectGetMidY(barF) + eoffy;
        gOvEye.frame = CGRectMake(ecx - es / 2.0, ecy - es / 2.0, es, es);
        gOvEye.layer.cornerRadius = es / 2.0;
        KZOvSyncEye();

        // 右狗
        double dsc = KZPrefNum(kKZKeyDanceScale, 1.0);
        if (dsc < 0.05) dsc = 1.0; if (dsc > 3.0) dsc = 3.0;
        CGFloat ds = 24.0 * dsc; if (ds > h - 2.0) ds = h - 2.0; if (ds < 6) ds = 6;
        double doffx = KZPrefNum(kKZKeyDanceOffX, 0.0), doffy = KZPrefNum(kKZKeyDanceOffY, 0.0);
        CGFloat dcx = CGRectGetMaxX(barF) - h / 2.0 + doffx;
        CGFloat dcy = CGRectGetMidY(barF) + doffy;
        gOvDance.frame = CGRectMake(dcx - ds / 2.0, dcy - ds / 2.0, ds, ds);
        KZOvSyncDance();

        if (!gOvShown) { gOvWin.hidden = NO; gOvShown = YES; }
    } @catch (id e) { KZCaught(@"KZOverlay.xm:tick", e); }
}

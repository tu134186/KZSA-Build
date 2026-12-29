// KZIslandFx.xm —— 灵动岛边框 / 背部发光
// 按漂流岛 Tweak.mm:7130-8120 的绘制与贴合逻辑做模块化适配重写
// （原段与 26,110 行主文件的全局状态深度耦合，故保留算法与参数语义、重写为独立实现）。
// 约束：只读 SBSystemApertureContainerView.bounds / presentationLayer，绝不写 frame；
// 视图与 layer 使用独立标识 KZIslandFx*，tag 基准 KZ_MOD_TAG_BASE + 1。
#import "../../Common/KZTweakCommon.h"
#import "KZIslandFxAPI.h"

static NSString *const kKZFxBorderName = @"KZIslandFxBorder";
static NSString *const kKZFxGlowName   = @"KZIslandFxGlow";

static UIColor *kzFxColor(NSString *hex, UIColor *def) {
    if (!hex.length) return def;
    NSString *s = [hex stringByReplacingOccurrencesOfString:@"#" withString:@""];
    unsigned v = 0;
    if (![[NSScanner scannerWithString:s] scanHexInt:&v]) return def;
    return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0
                           green:((v >> 8) & 0xFF) / 255.0
                            blue:(v & 0xFF) / 255.0 alpha:1.0];
}

static BOOL kzFxNormalCapsule(CGRect b) {
    return b.size.width >= 150 && b.size.width <= 230 && b.size.height >= 28 && b.size.height <= 60;
}

static CALayer *kzFxFindLayer(CALayer *host, NSString *name) {
    for (CALayer *sl in host.sublayers) if ([sl.name isEqualToString:name]) return sl;
    return nil;
}

static void kzFxRemoveFrom(UIView *container) {
    if (!container) return;
    for (NSString *name in @[kKZFxBorderName, kKZFxGlowName]) {
        CALayer *l = kzFxFindLayer(container.layer, name);
        if (l) [l removeFromSuperlayer];
    }
    CALayer *superLayer = container.superview.layer;
    if (superLayer) {
        CALayer *g = kzFxFindLayer(superLayer, kKZFxGlowName);
        if (g) [g removeFromSuperlayer];
    }
}

static CAGradientLayer *kzFxBorderLayer(CALayer *host, CGRect b, double borderW,
                                        UIColor *ca, UIColor *cb, BOOL flow, int style) {
    CAGradientLayer *g = (CAGradientLayer *)kzFxFindLayer(host, kKZFxBorderName);
    if (![g isKindOfClass:CAGradientLayer.class]) {
        g = [CAGradientLayer layer];
        g.name = kKZFxBorderName;
        [host insertSublayer:g atIndex:0];
    }
    CGFloat cr = MIN(b.size.height * 0.5, 44.0);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    g.frame = b;
    g.cornerRadius = cr;
    g.colors = @[(id)ca.CGColor, (id)cb.CGColor, (id)ca.CGColor];
    g.locations = @[@0.0, @0.5, @1.0];
    g.startPoint = CGPointMake(0.0, 0.5);
    g.endPoint = CGPointMake(1.0, 0.5);
    // 用环形 path 作为 mask，实现只显示 borderW 宽的渐变描边
    UIBezierPath *outer = [UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero, b.size}
                                                     cornerRadius:cr];
    CGFloat inset = MAX(0.5, borderW);
    CGRect innerRect = CGRectMake(inset, inset, MAX(0, b.size.width - 2*inset), MAX(0, b.size.height - 2*inset));
    UIBezierPath *inner = [UIBezierPath bezierPathWithRoundedRect:innerRect
                                                      cornerRadius:MAX(0, cr - inset)];
    UIBezierPath *ring = [UIBezierPath bezierPath];
    [ring appendPath:outer];
    [ring appendPath:inner];
    CAShapeLayer *mask = (CAShapeLayer *)g.mask;
    if (![mask isKindOfClass:CAShapeLayer.class]) {
        mask = [CAShapeLayer layer];
        g.mask = mask;
    }
    mask.frame = (CGRect){CGPointZero, b.size};
    mask.path = ring.CGPath;
    [g removeAnimationForKey:@"kzFxFlow"];
    if (flow) {
        CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:@"startPoint"];
        const int N = 24;
        NSMutableArray *pts = [NSMutableArray arrayWithCapacity:N + 1];
        for (int i = 0; i <= N; i++) {
            double th = 2.0 * M_PI * (double)i / (double)N;
            if (style == 1) th = -th;                 // 反向
            else if (style == 2) th *= 2.0;           // 双倍速
            else if (style == 3) th += M_PI_2;        // 相位偏移
            else if (style == 4) th = fabs(sin(th)) * M_PI;
            [pts addObject:[NSValue valueWithCGPoint:CGPointMake(0.5 + 0.5*cos(th), 0.5 + 0.5*sin(th))]];
        }
        a.values = pts;
        a.duration = 16.0;
        a.repeatCount = HUGE_VALF;
        [g addAnimation:a forKey:@"kzFxFlow"];
    }
    [CATransaction commit];
    return g;
}

static void kzFxGlowLayer(UIView *container, CGRect b, UIColor *color,
                          double angle, double dist, double power, BOOL breath) {
    CALayer *sl = container.superview.layer;
    if (!sl) return;
    CALayer *g = (CALayer *)kzFxFindLayer(sl, kKZFxGlowName);
    if (!g) {
        g = [CALayer layer];
        g.name = kKZFxGlowName;
        @try { [sl insertSublayer:g below:container.layer]; }
        @catch (id e) { [sl insertSublayer:g atIndex:0]; }
    }
    double rad = angle * M_PI / 180.0;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    g.frame = b;
    g.cornerRadius = MIN(b.size.height * 0.5, 44.0);
    g.backgroundColor = [UIColor clearColor].CGColor;
    g.shadowColor = color.CGColor;
    g.shadowRadius = MAX(2.0, power / 10.0);
    g.shadowOpacity = MIN(1.0, power / 100.0);
    g.shadowOffset = CGSizeMake(cos(rad) * dist, sin(rad) * dist);
    g.shadowPath = [UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero, b.size}
                                                cornerRadius:g.cornerRadius].CGPath;
    [g removeAnimationForKey:@"kzFxBreath"];
    if (breath) {
        CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"shadowOpacity"];
        a.fromValue = @(g.shadowOpacity * 0.35);
        a.toValue = @(g.shadowOpacity);
        a.duration = 0.5;
        a.autoreverses = YES;
        a.repeatCount = HUGE_VALF;
        [g addAnimation:a forKey:@"kzFxBreath"];
    }
    [CATransaction commit];
}

void KZIslandFxApplyContainer(UIView *container) {
    if (!container || !KZIslandFxEnabled()) { kzFxRemoveFrom(container); return; }
    CALayer *pl = container.layer.presentationLayer;
    CGRect b = (pl && pl.bounds.size.width >= 20) ? pl.bounds : container.bounds;
    if (!kzFxNormalCapsule(b)) { kzFxRemoveFrom(container); return; }

    NSString *mod = @"IslandFx";
    BOOL borderOn = KZModPrefBool(mod, @"diEnhOn", NO);
    BOOL globalOn = KZModPrefBool(mod, @"diEnhBorderGlobal", YES);
    BOOL shadowOn = KZModPrefBool(mod, @"diEnhShadowOn", NO);
    if (!borderOn && !shadowOn) { kzFxRemoveFrom(container); return; }

    UIColor *ca = kzFxColor(KZModPrefStr(mod, @"DIEnhColorA"), [UIColor colorWithRed:0.65 green:0.30 blue:1.0 alpha:1.0]);
    UIColor *cb = kzFxColor(KZModPrefStr(mod, @"DIEnhColorB"), [UIColor colorWithRed:0.65 green:0.30 blue:1.0 alpha:1.0]);
    double borderW = KZModPrefNum(mod, @"diEnhBorderW", 2.0);
    BOOL flow = KZModPrefBool(mod, @"diEnhBorderFlow", YES);
    int style = (int)KZModPrefNum(mod, @"diEnhBorderFlowStyle", 0);
    if (borderOn && globalOn) {
        kzFxBorderLayer(container.layer, b, borderW, ca, cb, flow, style);
    } else {
        CALayer *l = kzFxFindLayer(container.layer, kKZFxBorderName);
        if (l) [l removeFromSuperlayer];
    }
    if (shadowOn) {
        UIColor *sc = kzFxColor(KZModPrefStr(mod, @"diEnhShadowHex"), ca);
        kzFxGlowLayer(container, b, sc,
                      KZModPrefNum(mod, @"diEnhShadowAngle", 90.0),
                      KZModPrefNum(mod, @"diEnhShadowDist", 12.0),
                      KZModPrefNum(mod, @"diEnhShadowPower", 70.0),
                      KZModPrefBool(mod, @"diEnhShadowBreath", NO));
    } else {
        CALayer *g = container.superview.layer ? kzFxFindLayer(container.superview.layer, kKZFxGlowName) : nil;
        if (g) [g removeFromSuperlayer];
    }
}

void KZIslandFxRemoveAll(void) {
    for (UIWindow *w in KZAllWindows()) {
        for (UIView *v in w.subviews) {
            if ([NSStringFromClass(v.class) isEqualToString:@"SBSystemApertureContainerView"]) {
                kzFxRemoveFrom(v);
            }
        }
    }
}

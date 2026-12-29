// KZColorIsland.xm —— 彩色岛渐变（核心实现照抄漂流岛 Tweak.mm:10291-10477）
// 仅做机械适配：偏好读取换成 KZModPref*、私有类/CAGradientLayer 名加 KZ 前缀避免与漂流岛冲突、
// 补齐 diColorList / diZGDrawRect / diForEachWindow 三个依赖；渐变算法、流光动画、
// displayLink 降频、层级 index 0 逻辑一字未改。
#import "../../Common/KZTweakCommon.h"
#import "KZColorIslandAPI.h"
#import <objc/runtime.h>

static NSString *const kKZColorIslandName = @"KZColorIslandBg";
static char kKZColorIslandSigKey;
static void kzCIContentViewsLayout(void);

static NSHashTable *gKZCIIslandLayers = nil;
static NSInteger gKZCITickIdle = 0;
static CADisplayLink *gKZCILink = nil;

static CGRect kzCIBounds(UIView *host) {
    CALayer *pl = host.layer.presentationLayer;
    if (pl && pl.bounds.size.width >= 20 && pl.bounds.size.height >= 12) return pl.bounds;
    return host.bounds;
}

static NSString *kzCIPrefStr(NSString *key, NSString *def) {
    NSString *v = KZModPrefStr(@"ColorIsland", key);
    return v.length ? v : def;
}
static BOOL kzCIPrefBool(NSString *key, BOOL def) {
    id v = KZModPrefRaw(@"ColorIsland", key);
    return [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : def;
}
static NSString *kzColorIslandSig(void) {
    return [NSString stringWithFormat:@"%d|%d|%@",
            kzCIPrefBool(@"enabled", NO),
            kzCIPrefBool(@"colorIslandFlow", YES),
            kzCIPrefStr(@"colorIslandColors", @"B5CCFF,C6A8FF,FFC6DE")];
}

static NSArray<UIColor *> *kzCIColorList(NSString *raw) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *part in [raw componentsSeparatedByString:@","]) {
        NSString *s = [part stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        s = [s stringByReplacingOccurrencesOfString:@"#" withString:@""];
        if (s.length < 6) continue;
        unsigned v = 0;
        if (![[NSScanner scannerWithString:s] scanHexInt:&v]) continue;
        [out addObject:[UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0
                                       green:((v >> 8) & 0xFF) / 255.0
                                        blue:(v & 0xFF) / 255.0 alpha:1.0]];
    }
    return out;
}

static void kzCITickAll(CADisplayLink *link) {
    if (!gKZCIIslandLayers || gKZCIIslandLayers.count == 0) return;
    BOOL changed = NO;
    for (CAGradientLayer *g in [gKZCIIslandLayers allObjects]) {
        CALayer *sl = g.superlayer;
        if (!sl) continue;
        CALayer *pl = sl.presentationLayer;
        CGRect b = (pl && pl.bounds.size.width >= 20 && pl.bounds.size.height >= 12) ? pl.bounds : sl.bounds;
        CGRect f = g.frame;
        if (fabs(f.origin.x-b.origin.x)>0.3 || fabs(f.origin.y-b.origin.y)>0.3 ||
            fabs(f.size.width-b.size.width)>0.3 || fabs(f.size.height-b.size.height)>0.3) {
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            g.frame = b;
            g.cornerRadius = MIN(b.size.height * 0.5, 44.0);
            [CATransaction commit];
            changed = YES;
        }
    }
    if (changed) {
        gKZCITickIdle = 0;
        if (link.preferredFramesPerSecond != 60) link.preferredFramesPerSecond = 60;
    } else if (++gKZCITickIdle > 45 && link.preferredFramesPerSecond != 30) {
        link.preferredFramesPerSecond = 30;
    }
}

@interface KZColorIslandTicker : NSObject
- (void)onTick:(CADisplayLink *)l;
@end
@implementation KZColorIslandTicker
- (void)onTick:(CADisplayLink *)l { kzCITickAll(l); }
@end

static void kzCIEnsureLink(void) {
    BOOL on = kzCIPrefBool(@"enabled", NO);
    BOOL has = gKZCIIslandLayers && gKZCIIslandLayers.count > 0;
    if (!on || !has) {
        if (gKZCILink) { [gKZCILink invalidate]; gKZCILink = nil; gKZCITickIdle = 0; }
        return;
    }
    if (gKZCILink) return;
    static KZColorIslandTicker *t; if (!t) t = [KZColorIslandTicker new];
    gKZCILink = [CADisplayLink displayLinkWithTarget:t selector:@selector(onTick:)];
    gKZCILink.preferredFramesPerSecond = 60;
    [gKZCILink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

static void kzColorIslandRemoveFrom(CALayer *host) {
    if (!host) return;
    for (CALayer *sl in [host.sublayers copy]) {
        if ([[sl name] isEqualToString:kKZColorIslandName]) {
            if (gKZCIIslandLayers) [gKZCIIslandLayers removeObject:sl];
            [sl removeFromSuperlayer];
        }
    }
    kzCIEnsureLink();
}

static void kzColorIslandPurgeAll(void) {
    for (UIWindow *w in KZAllWindows()) kzColorIslandRemoveFrom(w.layer);
}

void KZColorIslandApplyHost(UIView *host) {
    if (!host || !KZColorIslandEnabled()) { kzColorIslandPurgeAll(); return; }
    CALayer *hl = host.layer;
    BOOL on = kzCIPrefBool(@"enabled", NO);
    if (!on) { kzColorIslandRemoveFrom(hl); return; }
    CGRect b = kzCIBounds(host);
    if (b.size.width < 20 || b.size.height < 12) return;
    BOOL flow = kzCIPrefBool(@"colorIslandFlow", YES);
    NSString *raw = kzCIPrefStr(@"colorIslandColors", @"B5CCFF,C6A8FF,FFC6DE");
    NSString *sig = [NSString stringWithFormat:@"%d|%@", flow, raw];

    CAGradientLayer *g = nil;
    for (CALayer *sl in hl.sublayers)
        if ([[sl name] isEqualToString:kKZColorIslandName] &&
            [sl isKindOfClass:[CAGradientLayer class]]) { g = (CAGradientLayer *)sl; break; }
    if (!g) {
        g = [CAGradientLayer layer];
        g.name = kKZColorIslandName;
        g.masksToBounds = YES;
    }
    if (!gKZCIIslandLayers) gKZCIIslandLayers = [NSHashTable weakObjectsHashTable];
    if (![gKZCIIslandLayers containsObject:g]) [gKZCIIslandLayers addObject:g];
    kzCIEnsureLink();
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    g.frame = b;
    g.cornerRadius = MIN(b.size.height * 0.5, 44.0);
    [CATransaction commit];

    NSString *last = objc_getAssociatedObject(g, &kKZColorIslandSigKey);
    if (!last || ![last isEqualToString:sig]) {
        NSArray<UIColor *> *pal = kzCIColorList(raw);
        UIColor *defA = [UIColor colorWithRed:0.71 green:0.80 blue:1.00 alpha:1.0];
        UIColor *defB = [UIColor colorWithRed:0.78 green:0.66 blue:1.00 alpha:1.0];
        UIColor *defC = [UIColor colorWithRed:1.00 green:0.78 blue:0.87 alpha:1.0];
        UIColor *ca = pal.count > 0 ? pal[0] : defA;
        UIColor *cb = pal.count > 1 ? pal[1] : defB;
        UIColor *cc = pal.count > 2 ? pal[2] : defC;
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        g.colors = @[(id)ca.CGColor, (id)cb.CGColor, (id)cc.CGColor];
        g.locations = @[@0.0, @0.5, @1.0];
        g.startPoint = CGPointMake(0.0, 0.5);
        g.endPoint   = CGPointMake(1.0, 0.5);
        [g removeAnimationForKey:@"kzCIFlowS"];
        [g removeAnimationForKey:@"kzCIFlowE"];
        if (flow) {
            const int N = 24;
            NSMutableArray *sp = [NSMutableArray arrayWithCapacity:N + 1];
            NSMutableArray *ep = [NSMutableArray arrayWithCapacity:N + 1];
            for (int i = 0; i <= N; i++) {
                double th = 2.0 * M_PI * (double)i / (double)N;
                [sp addObject:[NSValue valueWithCGPoint:CGPointMake(0.5 + 0.5*cos(th), 0.5 + 0.5*sin(th))]];
                [ep addObject:[NSValue valueWithCGPoint:CGPointMake(0.5 - 0.5*cos(th), 0.5 - 0.5*sin(th))]];
            }
            CAKeyframeAnimation *a1 = [CAKeyframeAnimation animationWithKeyPath:@"startPoint"];
            a1.values = sp; a1.duration = 16.0; a1.repeatCount = HUGE_VALF;
            CAKeyframeAnimation *a2 = [CAKeyframeAnimation animationWithKeyPath:@"endPoint"];
            a2.values = ep; a2.duration = 16.0; a2.repeatCount = HUGE_VALF;
            [g addAnimation:a1 forKey:@"kzCIFlowS"];
            [g addAnimation:a2 forKey:@"kzCIFlowE"];
        }
        [CATransaction commit];
        objc_setAssociatedObject(g, &kKZColorIslandSigKey, sig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (hl.sublayers.firstObject != g) {
        [g removeFromSuperlayer];
        [hl insertSublayer:g atIndex:0];
    }
}

static void kzCIContentViewsLayout(void) {
    for (UIWindow *w in KZAllWindows()) {
        for (UIView *v in w.subviews) {
            if ([NSStringFromClass(v.class) containsString:@"SBSystemApertureContainerViewContentView"]) {
                [v setNeedsLayout];
            }
        }
    }
}

static NSString *gKZColorIslandSigLast = nil;
void KZColorIslandRefreshAll(void) {
    NSString *sig = kzColorIslandSig();
    if (![sig isEqualToString:gKZColorIslandSigLast]) {
        gKZColorIslandSigLast = sig;
        if (!kzCIPrefBool(@"enabled", NO)) kzColorIslandPurgeAll();
        kzCIContentViewsLayout();
    }
}

/* ===== 3.2.15: 灵动岛增强 —— 原生动画同步的渐变边框 + 真正可见的背部发光 =====
   3.2.14 的两个硬伤(528 反馈: 边框展开/收回仍延迟; 发光一点效果都没有):
   ① 边框: 之前每帧在 CADisplayLink 里读 presentationLayer 再 disableActions 重写
      frame/path —— 读到的永远是上一帧已提交的渲染树, 必然比 120Hz 的岛慢一两帧,
      而且屏蔽了隐式动画, 弹簧展开时看得很明显"拖一下"。
      现在改成普通 UIView 子视图(DIBorderView), 挂在 SBSystemApertureContainerView 上,
      用 autoresizing + UIKit 的隐式动画跟岛一起变: 系统在动画块里改容器 bounds/
      cornerRadius 时, 我们的 frame/cornerRadius 也在同一动画事务里改模型值, CoreAnimation
      用同一套弹簧参数插值, 真正逐帧同步(跟 Mrshi 挂原生层的思路一致)。
      静止时用 CADisplayLink 兜底校正, 但有动画在跑时绝不覆盖。
   ② 发光: 之前要过一套自己写的"音乐岛结构判定", 展开态经常判不通过就直接 remove 了,
      而且把 backer 插到某个祖先层下面, 被窗口/背景层挡住也说不定。
      现在发光直接挂在岛容器自己的 layer 上(shadowPath 只描岛形圆角矩形), 容器怎么动
      光晕就怎么动; 判定复用已经验证可靠的"一对 accessory 门户 / 满高跨进程内容层 +
      正在播放", 并打日志留痕。阴影强度滑杆直接对应 shadowOpacity, 半径随距离放大。 */

/* KVC 取视图: 按顺序尝试候选 key, @try 兜底。 */
static UIView *diEnhKVCView(id owner, NSArray<NSString *> *keys) {
    if (!owner) return nil;
    for (NSString *k in keys) {
        if (!k.length) continue;
        UIView *v = nil;
        @try { v = [owner valueForKey:k]; } @catch (__unused NSException *e) { v = nil; }
        if ([v isKindOfClass:UIView.class]) return v;
    }
    return nil;
}

static NSArray<NSString *> *diEnhClipKeys(void) {
    return @[@"_contentClippingView", @"contentClippingView", @"_clippingView"];
}
static NSArray<NSString *> *diEnhKeyLineKeys(void) {
    return @[@"_lightBkgKeyLineView", @"_darkBkgKeyLineView",
             @"_lightBackgroundKeyLineView", @"lightBkgKeyLineView",
             @"_keyLineView", @"_keylineView"];
}

static UIView *diEnhFindClip(UIView *container) {
    UIView *clip = diEnhKVCView(container, diEnhClipKeys());
    if (clip) return clip;
    NSMutableArray *q = [NSMutableArray arrayWithObject:container]; int b = 80;
    while (q.count && b-- > 0) {
        UIView *n = q.firstObject; [q removeObjectAtIndex:0];
        NSString *cn = NSStringFromClass(n.class);
        if (n != container && [cn rangeOfString:@"Clipping" options:NSCaseInsensitiveSearch].location != NSNotFound) {
            return n;
        }
        [q addObjectsFromArray:n.subviews];
    }
    return nil;
}

static UIView *diEnhFindKeyLine(UIView *container) {
    if (!container) return nil;
    UIView *kl = diEnhKVCView(container, diEnhKeyLineKeys());
    if (kl) return kl;
    NSMutableArray *q = [NSMutableArray arrayWithObject:container]; int b = 120;
    while (q.count && b-- > 0) {
        UIView *n = q.firstObject; [q removeObjectAtIndex:0];
        if (n != container) {
            NSString *cn = NSStringFromClass(n.class).lowercaseString;
            if ([cn containsString:@"keyline"]) return n;
        }
        [q addObjectsFromArray:n.subviews];
    }
    return nil;
}

/* 清蓝框(3.5.0 残留): 只在我们标记过时才还原系统默认 */
static void diEnhClearBlueFrame(UIView *container) {
    if (!container) return;
    @try {
        UIView *kl = diEnhKVCView(container, diEnhKeyLineKeys());
        if (!kl) return;
        NSNumber *marked = objc_getAssociatedObject(kl, &kDIEnhLayerKey);
        if (marked && marked.boolValue) {
            kl.backgroundColor = nil;
            kl.layer.cornerRadius = 0.0;
            objc_setAssociatedObject(kl, &kDIEnhLayerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            RLog(@"[灵动岛增强] 已清除旧的蓝色外框");
        }
    } @catch (__unused NSException *e) {}
}

/* 圆角: 用当前(presentation)cornerRadius; 兜底按高度估 */
static CGFloat diEnhCornerRadiusFor(CALayer *lay, CGSize sz) {
    CGFloat cr = lay ? lay.cornerRadius : 0;
    if (cr > 0.5) return MIN(cr, sz.height / 2.0);
    if (sz.height >= 100.0) return MIN(44.0, sz.height / 2.0);
    return MIN(sz.height / 2.0, 26.0);
}

static char kDIEnhBorderViewKey;
static char kDIEnhKeyLineOrigKey;
static char kDIEnhShadowOrigKey;
static char kDIEnhShadowPathSigKey;
static char kDIEnhBorderPresSigKey;

/* 3.2.87: 流光款式的 conic 色表。断点/断块款式用「全透明色」做间隔,
   让描边在间隔处断开, 形成沿边框流动的线段/彗尾, 而不是一整条连续高光。 */
static void diEnhFlowPalette(int style, UIColor *ca, UIColor *cb, UIColor *hl,
                             NSArray **outColors, NSArray **outLocs) {
    NSMutableArray *cs = [NSMutableArray array];
    NSMutableArray *ls = [NSMutableArray array];
    void (^add)(UIColor *, CGFloat) = ^(UIColor *c, CGFloat l) {
        [cs addObject:(id)c.CGColor];
        [ls addObject:@(l)];
    };
    UIColor *gap = [cb colorWithAlphaComponent:0.0];
    if (style == 1) {
        /* 断点跑马灯: 4 段渐变虚线(每段 ca→cb), 段间透明断开 */
        for (int k = 0; k < 4; k++) {
            CGFloat b = k * 0.25;
            add([ca colorWithAlphaComponent:0.0], b + 0.0);
            add(ca, b + 0.03);
            add(cb, b + 0.185);
            add(gap, b + 0.215);
        }
        add(gap, 1.0);
    } else if (style == 2) {
        /* 双尾追光: 2 条彗尾相对 180°(左右两端对称), 尾淡头亮, 中间断开 */
        add(gap, 0.0);
        for (int k = 0; k < 2; k++) {
            CGFloat b = k * 0.5;
            add([hl colorWithAlphaComponent:0.0], b + 0.03);
            add(hl, b + 0.40);
            add([hl colorWithAlphaComponent:0.0], b + 0.44);
        }
        add(gap, 1.0);
    } else if (style == 3) {
        /* 双色断块: 4 段纯色短条 ca/cb 交替, 段间断开 */
        add(gap, 0.0);
        for (int k = 0; k < 4; k++) {
            CGFloat b = k * 0.25;
            UIColor *c = (k % 2 == 0) ? ca : cb;
            add(c, b + 0.02);
            add(c, b + 0.19);
            add(gap, b + 0.215);
        }
        add(gap, 1.0);
    } else if (style == 4) {
        /* 往返断点: 3 段短条(ca/提亮色/cb), 来回摆扫 */
        add(gap, 0.0);
        for (int k = 0; k < 3; k++) {
            CGFloat b = k / 3.0;
            UIColor *c = (k == 0) ? ca : (k == 1) ? hl : cb;
            add(c, b + 0.02);
            add(c, b + 0.17);
            add(gap, b + 0.195);
        }
        add(gap, 1.0);
    } else {
        /* 经典流光: 原连续单高光 */
        add(ca, 0.0);
        add(cb, 0.28);
        add(hl, 0.42);
        add(cb, 0.56);
        add(ca, 0.84);
    }
    *outColors = cs;
    *outLocs = ls;
}

/* 渐变描边视图: 自己的 layer 就是 CAGradientLayer, mask 是一个环形 UIView 的 layer
   (border 画一圈 alpha, 渐变只从环里透出来)。整块是普通 UIView, 能吃到 UIKit
   动画上下文里的弹簧参数; autoresizing 让它随容器 bounds 一起伸缩。 */
@interface DIBorderView : UIView
@property (nonatomic, strong) UIView *ringView;
@property (nonatomic, assign) CGFloat diCr;
@property (nonatomic, assign) CGFloat diW;
- (void)diStartFlow;
- (void)diEnsureFlowAnimation;
@end
@implementation DIBorderView
+ (Class)layerClass { return [CAGradientLayer class]; }
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _ringView = [[UIView alloc] initWithFrame:self.bounds];
        _ringView.userInteractionEnabled = NO;
        _ringView.backgroundColor = UIColor.clearColor;
        _ringView.opaque = NO;
        _ringView.layer.backgroundColor = UIColor.clearColor.CGColor;
        _ringView.layer.borderColor = UIColor.whiteColor.CGColor;
        _ringView.layer.borderWidth = 2.0;
        _ringView.layer.cornerRadius = 0.0;
        _ringView.layer.allowsEdgeAntialiasing = YES;
        self.layer.mask = _ringView.layer;
        CAGradientLayer *g = (CAGradientLayer *)self.layer;
        g.startPoint = CGPointMake(0.0, 0.5);
        g.endPoint = CGPointMake(1.0, 0.5);
        g.masksToBounds = NO;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    if (!CGRectEqualToRect(_ringView.frame, b)) _ringView.frame = b;
    _ringView.layer.cornerRadius = _diCr;
    _ringView.layer.borderWidth = _diW;
    [self diEnsureFlowAnimation];
}
- (void)diStartFlow {
    CAGradientLayer *g = (CAGradientLayer *)self.layer;
    [g removeAnimationForKey:@"diBorderFlow"];
    if (!diEnhBorderFlowOn) return;
    g.type = @"conic";
    g.startPoint = CGPointMake(0.5, 0.5);
    g.endPoint = CGPointMake(1.0, 0.5);
    NSMutableArray *vals = [NSMutableArray array];
    int style = diEnhBorderFlowStyle;
    int steps = 36;
    if (style == 4) {
        /* 往返断点: 0 → 270° 再扫回来, 虚线来回摆扫 */
        for (int i = 0; i <= steps; i++) {
            CGFloat a = -M_PI * 1.5 * (CGFloat)i / (CGFloat)steps;
            [vals addObject:[NSValue valueWithCGPoint:CGPointMake(0.5 + 0.5 * cos(a), 0.5 + 0.5 * sin(a))]];
        }
        for (int i = steps - 1; i >= 0; i--) {
            CGFloat a = -M_PI * 1.5 * (CGFloat)i / (CGFloat)steps;
            [vals addObject:[NSValue valueWithCGPoint:CGPointMake(0.5 + 0.5 * cos(a), 0.5 + 0.5 * sin(a))]];
        }
    } else {
        /* 其余款式整圈匀速; 双色断块反向转 */
        CGFloat dir = (style == 3) ? 1.0 : -1.0;
        for (int i = 0; i <= steps; i++) {
            CGFloat a = dir * M_PI * 2.0 * (CGFloat)i / (CGFloat)steps;
            [vals addObject:[NSValue valueWithCGPoint:CGPointMake(0.5 + 0.5 * cos(a), 0.5 + 0.5 * sin(a))]];
        }
    }
    CAKeyframeAnimation *an = [CAKeyframeAnimation animationWithKeyPath:@"endPoint"];
    an.values = vals;
    /* 款式节奏: 经典2.4 / 断点跑马2.2 / 双尾追3.2 / 双色断块4.2 / 往返3.4 */
    an.duration = (style == 1) ? 2.2 : (style == 2) ? 3.2 : (style == 3) ? 4.2 : (style == 4) ? 3.4 : 2.4;
    an.repeatCount = HUGE_VALF;
    an.calculationMode = kCAAnimationLinear;
    an.removedOnCompletion = NO;
    [g addAnimation:an forKey:@"diBorderFlow"];
}
- (void)diEnsureFlowAnimation {
    CAGradientLayer *g = (CAGradientLayer *)self.layer;
    if (!diEnhBorderFlowOn) {
        if ([g animationForKey:@"diBorderFlow"]) [g removeAnimationForKey:@"diBorderFlow"];
        return;
    }
    if (![g animationForKey:@"diBorderFlow"]) [self diStartFlow];
}
@end

static void diEnhRestoreKeyLine(UIView *container) {
    if (!container) return;
    NSDictionary *od = objc_getAssociatedObject(container, &kDIEnhKeyLineOrigKey);
    if (![od isKindOfClass:NSDictionary.class]) return;
    CALayer *l = [od[@"l"] nonretainedObjectValue];
    if (l) {
        @try {
            l.borderWidth = [od[@"w"] doubleValue];
            void *p = [od[@"c"] pointerValue];
            l.borderColor = p ? (CGColorRef)p : nil;
        } @catch (__unused NSException *e) {}
    }
    void *p = [od[@"c"] pointerValue];
    if (p) CFRelease(p);
    objc_setAssociatedObject(container, &kDIEnhKeyLineOrigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

/* 移除边框(新 DIBorderView + 3.2.12/3.2.14 旧层) */
static void diEnhRemoveBorder(UIView *container) {
    if (!container) return;
    @try {
        DIBorderView *bv = objc_getAssociatedObject(container, &kDIEnhBorderViewKey);
        if (bv) {
            [bv removeFromSuperview];
            objc_setAssociatedObject(container, &kDIEnhBorderViewKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        CALayer *oldOnC = objc_getAssociatedObject(container, &kDIEnhGradLayerKey);
        if (oldOnC) {
            [oldOnC removeFromSuperlayer];
            objc_setAssociatedObject(container, &kDIEnhGradLayerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        objc_setAssociatedObject(container, &kDIEnhBorderSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(container, &kDIEnhBorderPresSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIView *clip = diEnhFindClip(container);
        if (clip) {
            CALayer *g = objc_getAssociatedObject(clip, &kDIEnhGradLayerKey);
            if (g) {
                [g removeFromSuperlayer];
                objc_setAssociatedObject(clip, &kDIEnhGradLayerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(clip, &kDIEnhBorderSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (clip.layer.borderWidth > 0.0) { clip.layer.borderWidth = 0.0; clip.layer.borderColor = nil; }
        }
        diEnhRestoreKeyLine(container);
    } @catch (__unused NSException *e) {}
}

/* 渐变边框: 挂成容器子视图, 位置/圆角跟系统同事务变化(隐式动画同弹簧),
   静止时由 displaylink 兜底校正; animated=YES 时不屏蔽隐式动画。 */
static void diEnhApplyBorder(UIView *container, BOOL animated) {
    if (!container) return;
    UIView *clip = diEnhFindClip(container);
    if (!clip) clip = container;
    if (!clip) return;
    CALayer *cl = clip.layer;
    CGRect rect = [clip convertRect:clip.bounds toView:container];
    if (rect.size.width < 8 || rect.size.height < 8 || isnan(rect.origin.x)) rect = container.bounds;
    if (rect.size.width < 8 || rect.size.height < 8) return;

    CGFloat w = (CGFloat)diEnhBorderW;
    if (w < 0.3) w = 0.3;
    if (w > 8.0) w = 8.0;
    UIColor *ca = diEnhColorA ?: [UIColor colorWithRed:0.65 green:0.30 blue:1.00 alpha:1.0];
    UIColor *cb = diEnhColorB ?: [UIColor colorWithRed:0.65 green:0.30 blue:1.00 alpha:1.0];
    CGFloat cr = 0.0;
    if (cl.cornerRadius > 0.5) cr = cl.cornerRadius;
    if (cr <= 0.5) {
        UIView *kl = diEnhFindKeyLine(container);
        if (kl && kl.layer.cornerRadius > 0.5) cr = kl.layer.cornerRadius;
        else if (container.layer.cornerRadius > 0.5) cr = container.layer.cornerRadius;
        else cr = diEnhCornerRadiusFor(cl, rect.size);
    }
    if (cr > rect.size.height * 0.5) cr = rect.size.height * 0.5;

    DIBorderView *bv = objc_getAssociatedObject(container, &kDIEnhBorderViewKey);
    if (!bv) {
        bv = [[DIBorderView alloc] initWithFrame:rect];
        objc_setAssociatedObject(container, &kDIEnhBorderViewKey, bv, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (bv.superview != container) {
        [container addSubview:bv];
        objc_setAssociatedObject(container, &kDIEnhBorderSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (container.subviews.lastObject != bv) [container bringSubviewToFront:bv];

    NSString *sig = [NSString stringWithFormat:@"%.1f,%.1f,%.1fx%.1f-%.2f-%.2f-%@-%@-%d-%d-%d",
                     rect.origin.x, rect.origin.y, rect.size.width, rect.size.height, cr, w,
                     diHexFromUIColor(ca) ?: @"A", diHexFromUIColor(cb) ?: @"B",
                     (int)container.subviews.count, diEnhBorderFlowOn ? 1 : 0, diEnhBorderFlowStyle];
    NSString *last = objc_getAssociatedObject(container, &kDIEnhBorderSigKey);
    if (last && [last isEqualToString:sig]) return;
    objc_setAssociatedObject(container, &kDIEnhBorderSigKey, sig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    /* 压掉系统原生 keyline(否则渐变外面再叠一条系统白线), 记下原值便于关闭时还原 */
    UIView *kl = diEnhFindKeyLine(container);
    if (kl && kl.layer.borderWidth > 0.0) {
        if (!objc_getAssociatedObject(container, &kDIEnhKeyLineOrigKey)) {
            void *cp = kl.layer.borderColor ? (void *)CFRetain(kl.layer.borderColor) : NULL;
            NSDictionary *od = @{@"l": [NSValue valueWithNonretainedObject:kl.layer],
                                 @"w": @(kl.layer.borderWidth),
                                 @"c": [NSValue valueWithPointer:cp]};
            objc_setAssociatedObject(container, &kDIEnhKeyLineOrigKey, od, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        kl.layer.borderWidth = 0.0;
        kl.layer.borderColor = nil;
        [CATransaction commit];
    }

    if (!animated) { [CATransaction begin]; [CATransaction setDisableActions:YES]; }
    bv.frame = rect;
    bv.diCr = cr;
    bv.diW = w;
    CAGradientLayer *g = (CAGradientLayer *)bv.layer;
    /* 3.2.17: 流光 —— conic 渐变把 A/B 两色绕圆环铺开, 再叠一个提亮色做扫光,
       endPoint 绕圆心 keyframe 旋转, 使边框颜色循环流动。
       3.2.18: 流光开关关闭时回到普通双色线性渐变(静态, 不旋转)。 */
    if (!diEnhBorderFlowOn) {
        [g removeAnimationForKey:@"diBorderFlow"];
        g.type = @"axial";
        g.colors = @[(id)ca.CGColor, (id)cb.CGColor];
        g.locations = @[@0.0, @1.0];
        g.startPoint = CGPointMake(0.0, 0.5);
        g.endPoint = CGPointMake(1.0, 0.5);
    } else {
        CGFloat hr = 0, hg = 0, hb = 0, ha = 1;
        if (![ca getRed:&hr green:&hg blue:&hb alpha:&ha]) { hr = 0.7; hg = 0.45; hb = 1.0; }
        UIColor *hl = [UIColor colorWithRed:MIN(1.0, hr + 0.45) green:MIN(1.0, hg + 0.45)
                                       blue:MIN(1.0, hb + 0.45) alpha:1.0];
        g.type = @"conic";
        /* 3.2.87: 按款式铺色 —— 断点/断块用透明间隔制造断开效果,
           经典款式保持单高光连续流光。 */
        NSArray *fc = nil, *fl = nil;
        diEnhFlowPalette(diEnhBorderFlowStyle, ca, cb, hl, &fc, &fl);
        g.colors = fc;
        g.locations = fl;
        g.startPoint = CGPointMake(0.5, 0.5);
        g.endPoint = CGPointMake(1.0, 0.5);
        [bv diStartFlow];
    }
    [bv setNeedsLayout];
    [bv layoutIfNeeded];
    if (!animated) [CATransaction commit];
    {
        static BOOL logged = NO;
        if (!logged) {
            logged = YES;
            RLog(@"[灵动岛增强] 渐变边框: %@ rect=%.0f,%.0f %.0fx%.0f cr=%.1f w=%.1f (随容器动画同步)",
                 NSStringFromClass(clip.class), rect.origin.x, rect.origin.y,
                 rect.size.width, rect.size.height, cr, w);
        }
    }
}

static CGRect diEnhPresentationRect(CALayer *layer, CALayer *ancestor);
static BOOL diEnhLiveGeom(UIView *container, CGSize *outSz, CGFloat *outCr);
/* 兜底: 系统动画是通过显式 CAAnimation 驱动时, UIView 子视图吃不到隐式动画 ——
   这里按 presentation 逐帧把边框视图摆到当前岛形上(仅当边框视图自己没有隐式动画时)。 */
static void diEnhDriveBorderPresentation(UIView *container) {
    if (!container) return;
    DIBorderView *bv = objc_getAssociatedObject(container, &kDIEnhBorderViewKey);
    if (!bv || bv.superview != container) return;
    UIView *clip = diEnhFindClip(container);
    if (!clip) clip = container;
    CGRect r = diEnhPresentationRect(clip.layer, container.layer);
    CGSize sz = CGSizeZero; CGFloat cr = 0;
    if (!diEnhLiveGeom(container, &sz, &cr)) return;
    if (r.size.width < 8 || r.size.height < 8 || isnan(r.origin.x)) {
        r = CGRectMake(0.0, 0.0, sz.width, sz.height);
    }
    CGFloat w = (CGFloat)diEnhBorderW;
    if (w < 0.3) w = 0.3; if (w > 8.0) w = 8.0;
    NSString *sig = [NSString stringWithFormat:@"%.1f,%.1f,%.1fx%.1f-%.2f-%.2f",
                     r.origin.x, r.origin.y, r.size.width, r.size.height, cr, w];
    NSString *last = objc_getAssociatedObject(container, &kDIEnhBorderPresSigKey);
    if ([last isEqualToString:sig]) return;
    objc_setAssociatedObject(container, &kDIEnhBorderPresSigKey, sig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    bv.frame = r;
    bv.diCr = cr;
    bv.diW = w;
    [bv setNeedsLayout];
    [bv layoutIfNeeded];
    [CATransaction commit];
}

/* 音乐岛判定(发光专用): 在播 + 结构特征(一对 accessory 门户 / 满高跨进程内容层)。
   复用日志里已经验证过的那套判据, 并记录每个子判据便于下次日志直接定位。 */
static BOOL diEnhIsMusicContainer(UIView *container) {
    if (!container) return NO;
    static __weak UIView *sCache; static BOOL sRes; static CFAbsoluteTime sT; static CGSize sSz;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    CGSize hs = container.bounds.size;
    if (sCache == container && now - sT < 0.25 && CGSizeEqualToSize(sSz, hs)) return sRes;
    BOOL playing = mrQueryOK ? musicPlaying : AVAudioSession.sharedInstance.isOtherAudioPlaying;
    BOOL hasAlbum = NO, hasAudio = NO, hasAlbumAnim = NO, hasFullHost = NO;
    /* 3.2.16: 只允许"播放歌曲时的小岛" —— 展开/卡片/其它岛一律不打光 */
    BOOL smallIsland = (hs.height >= 20.0 && hs.height <= 76.0 && hs.width >= 90.0 && hs.width <= 250.0);
    if (playing && smallIsland) {
        NSMutableArray<UIView *> *vs = [NSMutableArray arrayWithObject:container];
        int gv = 0;
        while (vs.count && gv++ < 220) {
            UIView *v = vs.firstObject; [vs removeObjectAtIndex:0];
            CGFloat vw = v.bounds.size.width, vh = v.bounds.size.height;
            NSString *cn = NSStringFromClass(v.class);
            if (vw >= 18 && vw <= 40 && vh >= 14 && vh <= 34
                && [cn containsString:@"ProvidedViewContainer"]) {
                CGRect r = [v convertRect:v.bounds toView:container];
                CGFloat nx = (r.origin.x + r.size.width * 0.5) / MAX(1.0, hs.width);
                CGFloat ar = vw / MAX(1.0, vh);
                if (nx < 0.45) hasAlbum = YES;
                else if (nx > 0.55 && ar > 0.75 && ar < 1.35) hasAudio = YES;
            }
            if ([cn containsString:@"DynamicAnimationView"]
                && vw >= 30 && vw <= 44 && vh >= 30 && vh <= 44) hasAlbumAnim = YES;
            for (UIView *c in v.subviews) [vs addObject:c];
        }
        if (!(hasAlbum && (hasAudio || hasAlbumAnim)) && hs.width >= 150.0) {
            NSMutableArray<CALayer *> *stack = [NSMutableArray arrayWithObject:container.layer];
            int guard = 0;
            while (stack.count && guard++ < 400) {
                CALayer *l = stack.firstObject; [stack removeObjectAtIndex:0];
                for (CALayer *sub in l.sublayers) {
                    if ([NSStringFromClass(sub.class) containsString:@"CALayerHost"]) {
                        CGSize bs = sub.bounds.size;
                        if (bs.height >= 150.0 && bs.width >= 150.0) { hasFullHost = YES; break; }
                    }
                    [stack addObject:sub];
                }
                if (hasFullHost) break;
            }
        }
    }
    BOOL res = playing && smallIsland && ((hasAlbum && (hasAudio || hasAlbumAnim)) || hasFullHost);
    static int sLogged = 0;
    if (sLogged < 8) {
        sLogged++;
        RLog(@"[灵动岛增强] 发光判定 host=%.0fx%.0f play=%d 小岛=%d 门户=%d/%d/%d 满高=%d → %d",
             hs.width, hs.height, playing ? 1 : 0, smallIsland ? 1 : 0, hasAlbum ? 1 : 0,
             hasAudio ? 1 : 0, hasAlbumAnim ? 1 : 0, hasFullHost ? 1 : 0, res ? 1 : 0);
    }
    sCache = container; sRes = res; sT = now; sSz = hs;
    return res;
}

/* 3.2.24: 边框"仅播放歌曲时显示"判定 —— 在 diEnhIsMusicContainer 基础上放宽尺寸,
   只要正在播放音乐且岛内还存在音乐内容特征(封面/波形/动态封面)就认为属于音乐岛,
   避免展开/卡片态边框突然消失。 */
static BOOL diEnhIsMusicLike(UIView *container) {
    if (!container) return NO;
    if (diEnhIsMusicContainer(container)) return YES;
    BOOL playing = mrQueryOK ? musicPlaying : AVAudioSession.sharedInstance.isOtherAudioPlaying;
    if (!playing) return NO;
    CGSize hs = container.bounds.size;
    if (hs.width < 20.0 || hs.height < 20.0) return NO;
    BOOL hasAlbum = NO, hasAudio = NO, hasAlbumAnim = NO;
    NSMutableArray<UIView *> *vs = [NSMutableArray arrayWithObject:container];
    int gv = 0;
    while (vs.count && gv++ < 260) {
        UIView *v = vs.firstObject; [vs removeObjectAtIndex:0];
        CGFloat vw = v.bounds.size.width, vh = v.bounds.size.height;
        NSString *cn = NSStringFromClass(v.class);
        if (vw >= 18 && vw <= 46 && vh >= 14 && vh <= 46
            && [cn containsString:@"ProvidedViewContainer"]) {
            CGRect r = [v convertRect:v.bounds toView:container];
            CGFloat nx = (r.origin.x + r.size.width * 0.5) / MAX(1.0, hs.width);
            CGFloat ar = vw / MAX(1.0, vh);
            if (nx < 0.45) hasAlbum = YES;
            else if (nx > 0.55 && ar > 0.75 && ar < 1.35) hasAudio = YES;
        }
        if ([cn containsString:@"DynamicAnimationView"]
            && vw >= 30 && vw <= 46 && vh >= 30 && vh <= 46) hasAlbumAnim = YES;
        for (UIView *c in v.subviews) [vs addObject:c];
    }
    return hasAlbum || hasAudio || hasAlbumAnim;
}

/* 3.2.18: 背部发光改到"屏幕上的灵动岛窗口"里绘制。
   前几版(容器 layer / 容器外层兄弟层 / 容器子视图)都不可见的根因:
   真机灵动岛内容是 SBSystemApertureContainerView 所在的安全窗口子树,
   通过 SBSystemApertureWindow 里的 _UIPortalView + 药丸 Curtain 镜像到屏幕;
   整条镜像链按岛形裁剪/只渲染源子树, 任何挂在源子树里或源父层上的
   shadow 都在岛形边界外被裁掉 → 肉眼永远看不到。
   现在把发光做成一个独立覆盖视图, 直接加到屏幕上的 SBSystemApertureWindow
   最顶层, 用 even-odd 遮罩把药丸内部掏空(不染岛内内容), 只留岛形外的光晕;
   位置每帧按源容器 presentationLayer 逐层换算到屏幕坐标, 展开/收回也同步。 */
static UIView *diGlowOverlay = nil;
static CAShapeLayer *diGlowShadowLayer = nil;   /* 3.2.22: GPU 阴影层(替代位图, 零延迟 + 可实时改色) */
static CAShapeLayer *diGlowCutoutMask = nil;    /* even-odd 遮罩: 挖空药丸内部只留岛外光晕 */
static NSString *diGlowGeomSig = nil;

static void diEnhRemoveShadow(UIView *container) {
    if (!container) return;
    @try {
        UIView *gv = objc_getAssociatedObject(container, &kDIEnhShadowLayerKey);
        if (gv) {
            [gv removeFromSuperview];
            objc_setAssociatedObject(container, &kDIEnhShadowLayerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        CAShapeLayer *backer = objc_getAssociatedObject(container, &kDIEnhShadowOrigKey);
        if (backer) {
            [backer removeFromSuperlayer];
            objc_setAssociatedObject(container, &kDIEnhShadowOrigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        objc_setAssociatedObject(container, &kDIEnhShadowSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(container, &kDIEnhShadowPathSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (__unused NSException *e) {}
}

static void diEnhHideShadowOverlay(void) {
    if (diGlowShadowLayer && !diGlowShadowLayer.hidden) diGlowShadowLayer.hidden = YES;
}

/* 用每层自己的 presentationLayer 把 layer 的 bounds 矩形逐层换算到祖先层坐标 */
static CGRect diEnhPresentationRect(CALayer *layer, CALayer *ancestor) {
    if (!layer || !ancestor) return CGRectZero;
    NSMutableArray<CALayer *> *chain = [NSMutableArray array];
    CALayer *l = layer;
    while (l && l != ancestor) { [chain addObject:l]; l = l.superlayer; }
    if (l != ancestor) return [layer convertRect:layer.bounds toLayer:ancestor];
    CALayer *p0 = layer.presentationLayer ?: layer;
    CGRect r = CGRectMake(0.0, 0.0, p0.bounds.size.width, p0.bounds.size.height);
    for (CALayer *L in chain) {
        CALayer *pl = L.presentationLayer ?: L;
        CGSize bs = pl.bounds.size;
        CGPoint ap = pl.anchorPoint;
        CGAffineTransform t = CATransform3DGetAffineTransform(pl.transform);
        CGPoint pts[4] = {
            CGPointMake(r.origin.x, r.origin.y),
            CGPointMake(CGRectGetMaxX(r), r.origin.y),
            CGPointMake(r.origin.x, CGRectGetMaxY(r)),
            CGPointMake(CGRectGetMaxX(r), r.origin.y + r.size.height)
        };
        CGFloat minx = CGFLOAT_MAX, miny = CGFLOAT_MAX, maxx = -CGFLOAT_MAX, maxy = -CGFLOAT_MAX;
        for (int i = 0; i < 4; i++) {
            CGPoint q = CGPointMake(pts[i].x - ap.x * bs.width, pts[i].y - ap.y * bs.height);
            q = CGPointApplyAffineTransform(q, t);
            q.x += pl.position.x; q.y += pl.position.y;
            if (q.x < minx) minx = q.x; if (q.x > maxx) maxx = q.x;
            if (q.y < miny) miny = q.y; if (q.y > maxy) maxy = q.y;
        }
        r = CGRectMake(minx, miny, maxx - minx, maxy - miny);
    }
    return r;
}

/* 换算到根层(源窗口坐标) */
static CGRect diEnhPresentationRootRect(CALayer *layer) {
    if (!layer) return CGRectZero;
    NSMutableArray<CALayer *> *chain = [NSMutableArray array];
    CALayer *l = layer;
    while (l && l.superlayer) { [chain addObject:l]; l = l.superlayer; }
    CALayer *p0 = layer.presentationLayer ?: layer;
    CGRect r = CGRectMake(0.0, 0.0, p0.bounds.size.width, p0.bounds.size.height);
    for (CALayer *L in chain) {
        CALayer *pl = L.presentationLayer ?: L;
        CGSize bs = pl.bounds.size;
        CGPoint ap = pl.anchorPoint;
        CGAffineTransform t = CATransform3DGetAffineTransform(pl.transform);
        CGPoint pts[4] = {
            CGPointMake(r.origin.x, r.origin.y),
            CGPointMake(CGRectGetMaxX(r), r.origin.y),
            CGPointMake(r.origin.x, CGRectGetMaxY(r)),
            CGPointMake(CGRectGetMaxX(r), r.origin.y + r.size.height)
        };
        CGFloat minx = CGFLOAT_MAX, miny = CGFLOAT_MAX, maxx = -CGFLOAT_MAX, maxy = -CGFLOAT_MAX;
        for (int i = 0; i < 4; i++) {
            CGPoint q = CGPointMake(pts[i].x - ap.x * bs.width, pts[i].y - ap.y * bs.height);
            q = CGPointApplyAffineTransform(q, t);
            q.x += pl.position.x; q.y += pl.position.y;
            if (q.x < minx) minx = q.x; if (q.x > maxx) maxx = q.x;
            if (q.y < miny) miny = q.y; if (q.y > maxy) maxy = q.y;
        }
        r = CGRectMake(minx, miny, maxx - minx, maxy - miny);
    }
    return r;
}

/* 取当前 presentation 下的岛形尺寸/圆角 */
static BOOL diEnhLiveGeom(UIView *container, CGSize *outSz, CGFloat *outCr) {
    UIView *clip = diEnhFindClip(container);
    CALayer *cl = clip ? clip.layer : container.layer;
    CALayer *pl = cl.presentationLayer ?: cl;
    CGSize sz = pl.bounds.size;
    if (sz.width < 8 || sz.height < 8) {
        CALayer *cp = container.layer.presentationLayer ?: container.layer;
        sz = cp.bounds.size;
    }
    if (sz.width < 8 || sz.height < 8) return NO;
    CGFloat cr = pl.cornerRadius;
    if (cr <= 0.5) {
        UIView *kl = diEnhFindKeyLine(container);
        if (kl) cr = (kl.layer.presentationLayer ?: kl.layer).cornerRadius;
    }
    if (cr <= 0.5) cr = diEnhCornerRadiusFor(cl, sz);
    if (cr > sz.height * 0.5) cr = sz.height * 0.5;
    if (outSz) *outSz = sz;
    if (outCr) *outCr = cr;
    return YES;
}

static UIView *diEnhGlowOverlayEnsure(UIWindow *win) {
    if (!win) return nil;
    if (!diGlowOverlay) {
        UIView *v = [[UIView alloc] initWithFrame:win.bounds];
        v.userInteractionEnabled = NO;
        v.backgroundColor = UIColor.clearColor;
        v.opaque = NO;
        v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        v.layer.masksToBounds = NO;
        CAShapeLayer *sh = [CAShapeLayer layer];
        sh.frame = v.bounds;
        sh.fillColor = UIColor.clearColor.CGColor;
        sh.strokeColor = nil;
        sh.masksToBounds = NO;
        sh.contentsScale = UIScreen.mainScreen.scale;
        CAShapeLayer *mk = [CAShapeLayer layer];
        mk.frame = v.bounds;
        mk.fillColor = UIColor.whiteColor.CGColor;
        mk.fillRule = kCAFillRuleEvenOdd;
        mk.masksToBounds = NO;
        mk.contentsScale = UIScreen.mainScreen.scale;
        sh.mask = mk;
        [v.layer addSublayer:sh];
        diGlowOverlay = v;
        diGlowShadowLayer = sh;
        diGlowCutoutMask = mk;
    }
    if (diGlowOverlay.superview != win) {
        diGlowOverlay.frame = win.bounds;
        [win addSubview:diGlowOverlay];
        if (diGlowShadowLayer) {
            diGlowShadowLayer.frame = diGlowOverlay.bounds;
            diGlowCutoutMask.frame = diGlowOverlay.bounds;
            diGlowGeomSig = nil;
        }
    }
    if (win.subviews.lastObject != diGlowOverlay) [win bringSubviewToFront:diGlowOverlay];
    return diGlowOverlay;
}

static UIColor *diEnhMixColor(UIColor *a, UIColor *b, double t) {
    CGFloat ar = 0, ag = 0, ab = 0, aa = 1, br = 0, bg = 0, bb = 0, ba = 1;
    if (![a getRed:&ar green:&ag blue:&ab alpha:&aa]) { ar = 0.55; ag = 0.30; ab = 1.00; aa = 1; }
    if (![b getRed:&br green:&bg blue:&bb alpha:&ba]) { br = 0.65; bg = 0.30; bb = 1.00; ba = 1; }
    if (t < 0) t = 0; if (t > 1) t = 1;
    return [UIColor colorWithRed:ar + (br - ar) * t
                           green:ag + (bg - ag) * t
                            blue:ab + (bb - ab) * t
                           alpha:aa + (ba - aa) * t];
}

/* 3.2.20: 流光发光 —— 复用边框渐变色 A/B + 提亮色，按 2.4s 循环流转 */
static UIColor *diEnhShadowFlowColor(UIColor *base) {
    UIColor *ca = diEnhColorA ?: base;
    UIColor *cb = diEnhColorB ?: base;
    CGFloat hr = 0, hg = 0, hb = 0, ha = 1;
    if (![ca getRed:&hr green:&hg blue:&hb alpha:&ha]) { hr = 0.65; hg = 0.30; hb = 1.0; }
    UIColor *hl = [UIColor colorWithRed:MIN(1.0, hr + 0.35) green:MIN(1.0, hg + 0.35)
                                   blue:MIN(1.0, hb + 0.35) alpha:1.0];
    NSArray<UIColor *> *cols = @[ca, cb, hl, cb, ca];
    double ph = fmod(CFAbsoluteTimeGetCurrent() / 2.4, 1.0) * 4.0;
    int i = (int)floor(ph);
    if (i < 0) i = 0; if (i > 3) i = 3;
    double lt = ph - i;
    return diEnhMixColor(cols[i], cols[i + 1], lt);
}

static void diEnhApplyShadowOverlay(UIView *container) {
    if (!container) return;
    UIWindow *srcWin = container.window;
    if (!srcWin) return;
    UIView *clip = diEnhFindClip(container);
    if (!clip) clip = container;
    CGRect r = diEnhPresentationRootRect(clip.layer);
    if (r.size.width < 8 || r.size.height < 8 || isnan(r.origin.x) || isnan(r.origin.y)) {
        r = [clip convertRect:clip.bounds toView:nil];
    }
    if (r.size.width < 8 || r.size.height < 8 || isnan(r.origin.x) || isnan(r.origin.y)) return;
    r.origin.x -= srcWin.bounds.origin.x;
    r.origin.y -= srcWin.bounds.origin.y;

    CGFloat cr = 0; CGSize sz = CGSizeZero;
    if (!diEnhLiveGeom(container, &sz, &cr)) {
        cr = MIN(r.size.height * 0.5, 26.0);
    }
    if (cr > r.size.height * 0.5) cr = r.size.height * 0.5;
    if (cr < 0.5) cr = MIN(r.size.height * 0.5, 26.0);

    CGFloat power = (CGFloat)diEnhShadowPower / 100.0;
    if (power < 0) power = 0;
    if (power > 1) power = 1;
    if (power < 0.005) return;

    /* 3.2.24: 发光流光关闭时只显示一种固定颜色(跟随边框 A 色, 强制不透明),
       不再因旧的 diEnhShadowHex 为空/带 0 alpha 而整片看不见。 */
    UIColor *flowBase = diEnhColorA ?: diEnhShadowColor
        ?: [UIColor colorWithRed:0.65 green:0.30 blue:1.00 alpha:1.0];
    CGFloat fr = 0.65, fg = 0.30, fb = 1.0, fa = 1.0;
    if (![flowBase getRed:&fr green:&fg blue:&fb alpha:&fa]) { fr = 0.65; fg = 0.30; fb = 1.0; }
    flowBase = [UIColor colorWithRed:fr green:fg blue:fb alpha:1.0];
    UIColor *sc = flowBase;
    if (diEnhShadowFlow) sc = diEnhShadowFlowColor(flowBase);
    CGFloat dist = (CGFloat)diEnhShadowDist;
    double ang = diEnhShadowAngle * M_PI / 180.0;
    CGSize off = CGSizeMake(cos(ang) * dist, sin(ang) * dist);
    CGFloat blur = MAX(4.0, dist * 0.85 + 5.0);
    CGFloat opacity = (float)MIN(1.0, MAX(0.05, power * 1.25));

    diEnhGlowOverlayEnsure(srcWin);
    CAShapeLayer *sh = diGlowShadowLayer;
    CAShapeLayer *mk = diGlowCutoutMask;
    if (!sh || !mk) return;

    /* 3.2.22: 3.2.21 的位图虽已降到 1x, 真机偶发拖影 + 模板 tint 颜色不生效。
       改为纯 GPU 阴影层: fillColor=发光色(会被遮罩挖掉), shadowPath=药丸形状,
       逐帧只更新 path / 遮罩 path / 颜色, 由渲染服务实时合成, 无位图光栅/上传延迟。
       3.2.18 之所以不可见是两个 bug: ① fillColor=clear 导致阴影源 alpha 为 0;
       ② 扫到的是另一个 SBSystemApertureWindow。这里两者都已修正。 */
    NSString *sig = [NSString stringWithFormat:@"%.2f,%.2f,%.2fx%.2f-%.2f-%.2f,%.2f-%.2f",
                     r.origin.x, r.origin.y, r.size.width, r.size.height, cr,
                     off.width, off.height, blur];
    if (![diGlowGeomSig isEqualToString:sig]) {
        diGlowGeomSig = sig;
        CGMutablePathRef pill = CGPathCreateMutable();
        CGFloat rr = MIN(cr, r.size.height * 0.5);
        CGPathAddRoundedRect(pill, NULL, r, rr, rr);
        CGMutablePathRef cut = CGPathCreateMutable();
        CGRect big = CGRectInset(sh.bounds, -80.0, -80.0);
        CGPathAddRect(cut, NULL, big);
        CGPathAddPath(cut, NULL, pill);
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        sh.path = pill;
        sh.shadowPath = pill;
        mk.path = cut;
        [CATransaction commit];
        CGPathRelease(pill);
        CGPathRelease(cut);
    }
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    sh.fillColor = sc.CGColor;
    sh.shadowColor = sc.CGColor;
    sh.shadowOffset = off;
    sh.shadowRadius = blur;
    sh.shadowOpacity = opacity;
    sh.hidden = NO;
    [CATransaction commit];
    if (diEnhShadowBreath) {
        if (![sh animationForKey:@"diGlowBreath"]) {
            CABasicAnimation *ba = [CABasicAnimation animationWithKeyPath:@"shadowOpacity"];
            ba.fromValue = @(opacity * 0.45);
            ba.toValue = @(opacity);
            ba.duration = 1.2;
            ba.autoreverses = YES;
            ba.repeatCount = HUGE_VALF;
            ba.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            [sh addAnimation:ba forKey:@"diGlowBreath"];
        }
    } else if ([sh animationForKey:@"diGlowBreath"]) {
        [sh removeAnimationForKey:@"diGlowBreath"];
    }
    static int sLogged = 0;
    if (sLogged < 6) {
        sLogged++;
        RLog(@"[灵动岛增强] 背部发光(GPU阴影): win=%@ rect=%.0f,%.0f %.0fx%.0f cr=%.1f power=%.2f blur=%.1f flow=%d",
             NSStringFromClass(srcWin.class), r.origin.x, r.origin.y, r.size.width, r.size.height, cr, power, blur,
             diEnhShadowFlow ? 1 : 0);
    }
}

static void diEnhApplyShadow(UIView *container, BOOL animated) {
    if (!container) return;
    if (!diEnhShadowOn || !diEnhIsMusicContainer(container)) {
        diEnhRemoveShadow(container);
        return;
    }
    CGFloat power = (CGFloat)diEnhShadowPower / 100.0;
    if (power > 1) power = 1;
    if (power < 0.01) { diEnhRemoveShadow(container); return; }
    diEnhApplyShadowOverlay(container);
}

static BOOL diEnhContainerSystemVisible(UIView *container);
static BOOL diEnhTickShadow(UIView *container) {
    if (!container || !diEnhShadowOn) return NO;
    if (!diEnhContainerSystemVisible(container) || !diEnhIsMusicContainer(container)) {
        if (objc_getAssociatedObject(container, &kDIEnhShadowLayerKey)
            || objc_getAssociatedObject(container, &kDIEnhShadowOrigKey)) diEnhRemoveShadow(container);
        return NO;
    }
    CGFloat power = (CGFloat)diEnhShadowPower / 100.0;
    if (power < 0.01) return NO;
    @try { diEnhApplyShadowOverlay(container); } @catch (__unused NSException *e) {}
    return YES;
}

/* 统一入口: hook 里传 self=SBSystemApertureContainerView */
static NSHashTable *diEnhContainers;

static BOOL diEnhAnyAnimating(UIView *c) {
    if (!c) return NO;
    if (c.layer.animationKeys.count > 0) return YES;
    UIView *clip = diEnhFindClip(c);
    if (clip && clip.layer.animationKeys.count > 0) return YES;
    UIView *kl = diEnhFindKeyLine(c);
    if (kl && kl.layer.animationKeys.count > 0) return YES;
    DIBorderView *bv = objc_getAssociatedObject(c, &kDIEnhBorderViewKey);
    if (bv) {
        for (NSString *k in bv.layer.animationKeys)
            if (![k isEqualToString:@"diBorderFlow"]) return YES;
    }
    return NO;
}

/* 3.2.25: 收回拖影根因 —— 系统展开岛收回时会残留一个"空壳"SBSystemApertureContainerView
   (旧的大尺寸几何还在窗口里, 系统内容已经隐藏/移走), 我们的边框/发光仍挂在上面,
   于是看起来像一个大圆角框拖影。这里检测容器里是否还有可见的系统内容,
   没有就立即撤掉边框和发光。 */
static BOOL diEnhContainerSystemVisible(UIView *container) {
    if (!container) return NO;
    UIView *clip = diEnhFindClip(container);
    if (!clip) return YES;   /* 拿不到 clip 时保守放行, 避免误伤正常岛 */
    CALayer *pl = clip.layer.presentationLayer ?: clip.layer;
    if (clip.hidden || clip.alpha < 0.05f || pl.opacity < 0.05f) return NO;
    CGSize sz = pl.bounds.size;
    if (sz.width < 6.0 || sz.height < 6.0) return NO;
    if (pl.contents || clip.layer.contents) return YES;
    BOOL any = NO;
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithArray:clip.subviews];
    int guard = 0;
    while (q.count && guard++ < 140) {
        UIView *v = q.firstObject; [q removeObjectAtIndex:0];
        if ([NSStringFromClass(v.class) containsString:@"DIBorderView"]) continue;
        if (v.hidden || v.alpha < 0.05f) continue;
        CALayer *vl = v.layer.presentationLayer ?: v.layer;
        if (vl.opacity < 0.05f) continue;
        if (v.bounds.size.width >= 4.0 && v.bounds.size.height >= 4.0) { any = YES; break; }
        [q addObjectsFromArray:v.subviews];
    }
    return any || clip.layer.sublayers.count > 0;
}

/* 每帧兜底: 静止时校正几何/阴影路径; 动画期间不碰边框(让隐式动画自然插值) */
static void diEnhTickAll(void) {
    if (!diEnhContainers) return;
    NSArray *arr = [diEnhContainers allObjects];
    BOOL anyShadow = NO;
    for (UIView *c in arr) {
        if (!c.window || c.hidden || c.alpha < 0.01) continue;
        if (!diEnhContainerSystemVisible(c)) {
            DIBorderView *gbv = objc_getAssociatedObject(c, &kDIEnhBorderViewKey);
            if (gbv) @try { diEnhRemoveBorder(c); } @catch (__unused NSException *e) {}
            if (diEnhShadowOn && objc_getAssociatedObject(c, &kDIEnhShadowLayerKey))
                @try { diEnhRemoveShadow(c); } @catch (__unused NSException *e) {}
            continue;
        }
        if (diEnhBorderOn) {
            BOOL allowed = diEnhBorderGlobal || diEnhIsMusicLike(c);
            if (!allowed) {
                if (objc_getAssociatedObject(c, &kDIEnhBorderViewKey))
                    @try { diEnhRemoveBorder(c); } @catch (__unused NSException *e) {}
            } else {
                /* 3.2.22: 每帧都按 presentation 摆一次边框, 系统动画未在 container.layer
                   上挂 animationKeys 时也不会跳到终点, 消除展开/收回时残留的"框"。 */
                @try { diEnhDriveBorderPresentation(c); } @catch (__unused NSException *e) {}
                if (!diEnhAnyAnimating(c)) {
                    @try { diEnhApplyBorder(c, NO); } @catch (__unused NSException *e) {}
                }
            }
        }
        if (diEnhShadowOn) {
            @try { if (diEnhTickShadow(c)) anyShadow = YES; } @catch (__unused NSException *e) {}
        }
    }
    if (diEnhShadowOn && !anyShadow) {
        @try { diEnhHideShadowOverlay(); } @catch (__unused NSException *e) {}
    }
}

static CADisplayLink *diEnhLink = nil;
static void diEnhTickAll(void);
@interface DIEnhTicker : NSObject
@end
@implementation DIEnhTicker
- (void)onTick:(CADisplayLink *)l { diEnhTickAll(); }
@end

static void diEnhEnsureLink(void) {
    if (!diEnhBorderOn && !diEnhShadowOn) {
        if (diEnhLink) { [diEnhLink invalidate]; diEnhLink = nil; }
        return;
    }
    if (diEnhLink) return;
    static DIEnhTicker *t;
    if (!t) t = [DIEnhTicker new];
    diEnhLink = [CADisplayLink displayLinkWithTarget:t selector:@selector(onTick:)];
    diEnhLink.preferredFramesPerSecond = 60;
    [diEnhLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

static void diEnhBorderApply(UIView *container) {
    if (!container) return;
    if (!diEnhContainers) diEnhContainers = [NSHashTable weakObjectsHashTable];
    if (![diEnhContainers containsObject:container]) [diEnhContainers addObject:container];
    @try { diEnhClearBlueFrame(container); } @catch (__unused NSException *e) {}
    BOOL borderAllowed = diEnhBorderOn && (diEnhBorderGlobal || diEnhIsMusicLike(container));
    if (borderAllowed) { @try { diEnhApplyBorder(container, YES); } @catch (__unused NSException *e) {} }
    else { @try { diEnhRemoveBorder(container); } @catch (__unused NSException *e) {} }
    if (diEnhShadowOn) { @try { diEnhApplyShadow(container, YES); } @catch (__unused NSException *e) {} }
    else { @try { diEnhRemoveShadow(container); } @catch (__unused NSException *e) {}
           @try { diEnhHideShadowOverlay(); } @catch (__unused NSException *e) {} }
    diEnhEnsureLink();
}

/* 从任意 host 找它所属的 SBSystemApertureContainerView(主动刷新用) */
static UIView *diEnhFindContainer(UIView *host) {
    if (!host) return nil;
    Class C = NSClassFromString(@"SBSystemApertureContainerView");
    if (!C) return nil;
    for (UIView *p = host; p; p = p.superview) {
        if ([p isKindOfClass:C]) return p;
    }
    NSMutableArray *q = [NSMutableArray arrayWithObject:host];
    int budget = 120;
    while (q.count && budget-- > 0) {
        UIView *n = q.firstObject; [q removeObjectAtIndex:0];
        if (n != host && [n isKindOfClass:C]) return n;
        [q addObjectsFromArray:n.subviews];
    }
    UIWindow *w = host.window;
    if (w) {
        NSMutableArray *wq = [NSMutableArray arrayWithObject:w]; int b2 = 240;
        while (wq.count && b2-- > 0) {
            UIView *n = wq.firstObject; [wq removeObjectAtIndex:0];
            if ([n isKindOfClass:C] && !n.hidden && n.bounds.size.width > 40) return n;
            [wq addObjectsFromArray:n.subviews];
        }
    }
    return nil;
}
static void diEnhBorderApplyFromHost(UIView *host) {
    UIView *c = diEnhFindContainer(host);
    if (c) diEnhBorderApply(c);
}

/* 偏好刷新后主动重应用所有已见过的岛容器 */
static void diEnhReapplyAll(void) {
    diEnhEnsureLink();
    if (!diEnhContainers) return;
    for (UIView *c in [diEnhContainers allObjects]) {
        if (!c.window) continue;
        @try {
            objc_setAssociatedObject(c, &kDIEnhBorderSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(c, &kDIEnhBorderPresSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(c, &kDIEnhShadowSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            diEnhBorderApply(c);
        } @catch (__unused NSException *e) {}
    }
}


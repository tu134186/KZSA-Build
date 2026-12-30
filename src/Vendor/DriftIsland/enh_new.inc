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

/* 渐变描边视图: 自己的 layer 就是 CAGradientLayer, mask 是一个环形 UIView 的 layer
   (border 画一圈 alpha, 渐变只从环里透出来)。整块是普通 UIView, 能吃到 UIKit
   动画上下文里的弹簧参数; autoresizing 让它随容器 bounds 一起伸缩。 */
@interface DIBorderView : UIView
@property (nonatomic, strong) UIView *ringView;
@property (nonatomic, assign) CGFloat diCr;
@property (nonatomic, assign) CGFloat diW;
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
            l.borderColor = p ? (__bridge CGColorRef)p : nil;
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

    NSString *sig = [NSString stringWithFormat:@"%.1f,%.1f,%.1fx%.1f-%.2f-%.2f-%@-%@-%d",
                     rect.origin.x, rect.origin.y, rect.size.width, rect.size.height, cr, w,
                     diHexFromUIColor(ca) ?: @"A", diHexFromUIColor(cb) ?: @"B",
                     (int)container.subviews.count];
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
    g.colors = @[(id)ca.CGColor, (id)cb.CGColor];
    g.startPoint = CGPointMake(0.0, 0.5);
    g.endPoint = CGPointMake(1.0, 0.5);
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
    if (playing) {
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
        if (!(hasAlbum && (hasAudio || hasAlbumAnim))) {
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
    BOOL res = playing && ((hasAlbum && (hasAudio || hasAlbumAnim)) || hasFullHost);
    static int sLogged = 0;
    if (sLogged < 4) {
        sLogged++;
        RLog(@"[灵动岛增强] 发光判定 host=%.0fx%.0f play=%d 门户=%d/%d/%d 满高=%d → %d",
             hs.width, hs.height, playing ? 1 : 0, hasAlbum ? 1 : 0, hasAudio ? 1 : 0,
             hasAlbumAnim ? 1 : 0, hasFullHost ? 1 : 0, res ? 1 : 0);
    }
    sCache = container; sRes = res; sT = now; sSz = hs;
    return res;
}

static void diEnhRestoreShadowLayer(UIView *container) {
    NSDictionary *od = objc_getAssociatedObject(container, &kDIEnhShadowOrigKey);
    if (![od isKindOfClass:NSDictionary.class]) return;
    CALayer *l = [od[@"l"] nonretainedObjectValue];
    if (l) {
        @try {
            [l removeAnimationForKey:@"diEnhShadowBreath"];
            void *cp = [od[@"c"] pointerValue];
            l.shadowColor = cp ? (__bridge CGColorRef)cp : nil;
            l.shadowOpacity = [od[@"o"] floatValue];
            l.shadowOffset = [od[@"off"] CGSizeValue];
            l.shadowRadius = [od[@"r"] floatValue];
            void *pp = [od[@"p"] pointerValue];
            l.shadowPath = pp ? (__bridge CGPathRef)pp : nil;
        } @catch (__unused NSException *e) {}
    }
    void *cp = [od[@"c"] pointerValue];
    if (cp) CFRelease(cp);
    void *pp = [od[@"p"] pointerValue];
    if (pp) CFRelease(pp);
    objc_setAssociatedObject(container, &kDIEnhShadowOrigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void diEnhRemoveShadow(UIView *container) {
    if (!container) return;
    @try {
        CAShapeLayer *backer = objc_getAssociatedObject(container, &kDIEnhShadowLayerKey);
        if (backer) {
            [backer removeFromSuperlayer];
            objc_setAssociatedObject(container, &kDIEnhShadowLayerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        diEnhRestoreShadowLayer(container);
        objc_setAssociatedObject(container, &kDIEnhShadowSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (__unused NSException *e) {}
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
            CGPointMake(CGRectGetMaxX(r), CGRectGetMaxY(r))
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

/* 发光: 直接挂岛容器自己的 layer(阴影随容器/岛变换自动同步);
   只有祖先确实把光晕裁掉时才退回"插到不裁剪的大祖先层"的老方案。 */
static void diEnhApplyShadow(UIView *container, BOOL animated) {
    if (!container) return;
    if (!diEnhShadowOn || !diEnhIsMusicContainer(container)) {
        diEnhRemoveShadow(container);
        return;
    }
    CALayer *host = container.layer;
    if (!host) return;
    UIColor *sc = diEnhShadowColor ?: [UIColor colorWithRed:0.55 green:0.30 blue:1.00 alpha:1.0];
    CGFloat power = (CGFloat)diEnhShadowPower / 100.0;
    if (power < 0) power = 0; if (power > 1) power = 1;
    CGFloat dist = (CGFloat)diEnhShadowDist;
    double ang = diEnhShadowAngle * M_PI / 180.0;
    CGSize off = CGSizeMake(cos(ang) * dist, sin(ang) * dist);
    CGFloat radius = MAX(8.0, dist * 1.1 + 8.0);
    CGFloat op = power;
    if (op > 1.0) op = 1.0;
    if (op < 0.01) { diEnhRemoveShadow(container); return; }

    /* 判断祖先是否裁剪: 只看比"岛+光晕余量"还小的裁剪层 */
    CGSize hs = host.bounds.size;
    CGFloat needW = hs.width + 80.0, needH = hs.height + 80.0;
    BOOL clipped = NO;
    for (CALayer *a = host.superlayer; a; a = a.superlayer) {
        if (a.masksToBounds) {
            CGSize ab = a.bounds.size;
            if (ab.width < needW || ab.height < needH) { clipped = YES; break; }
        }
    }

    if (!clipped) {
        /* 直挂: 清掉可能残留的 fallback backer */
        CAShapeLayer *oldB = objc_getAssociatedObject(container, &kDIEnhShadowLayerKey);
        if (oldB) {
            [oldB removeFromSuperlayer];
            objc_setAssociatedObject(container, &kDIEnhShadowLayerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        NSDictionary *od = objc_getAssociatedObject(container, &kDIEnhShadowOrigKey);
        CALayer *ol = [od[@"l"] nonretainedObjectValue];
        if (![od isKindOfClass:NSDictionary.class] || ol != host) {
            if (od) diEnhRestoreShadowLayer(container);
            void *cp = host.shadowColor ? (void *)CFRetain(host.shadowColor) : NULL;
            void *pp = host.shadowPath ? (void *)CFRetain(host.shadowPath) : NULL;
            NSDictionary *nd = @{@"l": [NSValue valueWithNonretainedObject:host],
                                 @"c": [NSValue valueWithPointer:cp],
                                 @"o": @(host.shadowOpacity),
                                 @"off": [NSValue valueWithCGSize:host.shadowOffset],
                                 @"r": @(host.shadowRadius),
                                 @"p": [NSValue valueWithPointer:pp]};
            objc_setAssociatedObject(container, &kDIEnhShadowOrigKey, nd, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        host.shadowColor = sc.CGColor;
        host.shadowOpacity = (float)op;
        host.shadowOffset = off;
        host.shadowRadius = radius;
        if (!animated) {
            CGSize sz = CGSizeZero; CGFloat cr = 0;
            if (diEnhLiveGeom(container, &sz, &cr)) {
                UIBezierPath *bp = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, sz.width, sz.height)
                                                                  cornerRadius:cr];
                [CATransaction begin]; [CATransaction setDisableActions:YES];
                host.shadowPath = bp.CGPath;
                [CATransaction commit];
            }
        }
        NSString *sig = [NSString stringWithFormat:@"d-%@-%.2f-%.1f,%.1f-%.1f-%d",
                         diHexFromUIColor(sc) ?: @"S", op, off.width, off.height, radius,
                         diEnhShadowBreath ? 1 : 0];
        NSString *last = objc_getAssociatedObject(container, &kDIEnhShadowSigKey);
        if (![last isEqualToString:sig]) {
            objc_setAssociatedObject(container, &kDIEnhShadowSigKey, sig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [host removeAnimationForKey:@"diEnhShadowBreath"];
            if (diEnhShadowBreath) {
                CABasicAnimation *ba = [CABasicAnimation animationWithKeyPath:@"shadowOpacity"];
                ba.fromValue = @(op * 0.35);
                ba.toValue = @(op);
                ba.duration = 1.2;
                ba.autoreverses = YES;
                ba.repeatCount = HUGE_VALF;
                ba.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
                [host addAnimation:ba forKey:@"diEnhShadowBreath"];
            }
            static int sLogged = 0;
            if (sLogged < 4) {
                sLogged++;
                RLog(@"[灵动岛增强] 背部发光(直挂容器层): host=%@ hostSize=%.0fx%.0f op=%.2f off=%.1f,%.1f r=%.1f",
                     NSStringFromClass(host.class), hs.width, hs.height, op, off.width, off.height, radius);
            }
        }
        return;
    }

    /* 祖先裁剪时的兜底: 插到不裁剪的大祖先层里 */
    if (objc_getAssociatedObject(container, &kDIEnhShadowOrigKey)) diEnhRestoreShadowLayer(container);
    CALayer *cl = host, *anc = host.superlayer, *child = host;
    int guard = 0;
    while (anc && guard++ < 16) {
        CGRect r = [cl convertRect:cl.bounds toLayer:anc];
        if (!anc.masksToBounds
            && anc.bounds.size.width >= r.size.width + 30.0
            && anc.bounds.size.height >= r.size.height + 30.0) break;
        child = anc; anc = anc.superlayer;
    }
    if (!anc) { diEnhRemoveShadow(container); return; }
    CAShapeLayer *backer = objc_getAssociatedObject(container, &kDIEnhShadowLayerKey);
    if (!backer) {
        backer = [CAShapeLayer layer];
        backer.fillColor = UIColor.clearColor.CGColor;
        backer.zPosition = 0.0;
        objc_setAssociatedObject(container, &kDIEnhShadowLayerKey, backer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(container, &kDIEnhShadowSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (backer.superlayer != anc) {
        if (child.superlayer == anc) [anc insertSublayer:backer below:child];
        else [anc insertSublayer:backer atIndex:0];
    }
    CGSize sz = CGSizeZero; CGFloat cr = 0;
    if (!diEnhLiveGeom(container, &sz, &cr)) { backer.hidden = YES; return; }
    CGRect r = diEnhPresentationRect(host, anc);
    if (r.size.width < 8 || r.size.height < 8 || isnan(r.origin.x) || isnan(r.origin.y)) {
        backer.hidden = YES; return;
    }
    backer.hidden = NO;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    backer.frame = r;
    UIBezierPath *bp = [UIBezierPath bezierPathWithRoundedRect:backer.bounds cornerRadius:MIN(cr, r.size.height * 0.5)];
    backer.path = bp.CGPath;
    backer.shadowPath = bp.CGPath;
    backer.shadowColor = sc.CGColor;
    backer.shadowOffset = off;
    backer.shadowRadius = radius;
    backer.shadowOpacity = (float)op;
    [CATransaction commit];
    NSString *sig = [NSString stringWithFormat:@"f-%.1f,%.1f %.1fx%.1f-%.1f-a%.0f-d%.1f-p%.0f-%@-%d",
                     r.origin.x, r.origin.y, r.size.width, r.size.height, cr,
                     diEnhShadowAngle, diEnhShadowDist, diEnhShadowPower,
                     diHexFromUIColor(sc) ?: @"S", diEnhShadowBreath ? 1 : 0];
    NSString *last = objc_getAssociatedObject(container, &kDIEnhShadowSigKey);
    if (![last isEqualToString:sig]) {
        objc_setAssociatedObject(container, &kDIEnhShadowSigKey, sig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        static int sLogged2 = 0;
        if (sLogged2 < 3) {
            sLogged2++;
            RLog(@"[灵动岛增强] 背部发光(祖先兜底): anc=%@ rect=%.0f,%.0f %.0fx%.0f op=%.2f",
                 NSStringFromClass(anc.class), r.origin.x, r.origin.y, r.size.width, r.size.height, op);
        }
    }
}

/* 发光每帧刷新 shadowPath: 阴影挂在容器层上, 位置/缩放自动跟; 只有形状路径需要跟岛形 */
static void diEnhTickShadow(UIView *container) {
    if (!container || !diEnhShadowOn) return;
    CAShapeLayer *backer = objc_getAssociatedObject(container, &kDIEnhShadowLayerKey);
    if (backer) {
        /* 兜底模式: 祖先层里的 backer, 每帧按 presentation 换算矩形 */
        CALayer *anc = backer.superlayer;
        if (!anc) return;
        CALayer *host = container.layer;
        CGRect r = diEnhPresentationRect(host, anc);
        if (r.size.width < 8 || r.size.height < 8) return;
        CGSize sz = CGSizeZero; CGFloat cr = 0;
        if (!diEnhLiveGeom(container, &sz, &cr)) return;
        static __weak UIView *sBC; static CGRect sBR; static CGFloat sBCr;
        if (sBC == container && CGRectEqualToRect(sBR, r) && fabs(sBCr - cr) < 0.3) return;
        sBC = container; sBR = r; sBCr = cr;
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        backer.frame = r;
        UIBezierPath *bp = [UIBezierPath bezierPathWithRoundedRect:backer.bounds
                                                        cornerRadius:MIN(cr, r.size.height * 0.5)];
        backer.path = bp.CGPath;
        backer.shadowPath = bp.CGPath;
        [CATransaction commit];
        return;
    }
    if (!objc_getAssociatedObject(container, &kDIEnhShadowOrigKey)) return;
    CGSize sz = CGSizeZero; CGFloat cr = 0;
    if (!diEnhLiveGeom(container, &sz, &cr)) return;
    static __weak UIView *sDC; static CGSize sDSz; static CGFloat sDCr;
    if (sDC == container && CGSizeEqualToSize(sDSz, sz) && fabs(sDCr - cr) < 0.3) return;
    sDC = container; sDSz = sz; sDCr = cr;
    UIBezierPath *bp = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, sz.width, sz.height)
                                                    cornerRadius:cr];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    container.layer.shadowPath = bp.CGPath;
    [CATransaction commit];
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
    if (bv && bv.layer.animationKeys.count > 0) return YES;
    return NO;
}

/* 每帧兜底: 静止时校正几何/阴影路径; 动画期间不碰边框(让隐式动画自然插值) */
static void diEnhTickAll(void) {
    if (!diEnhContainers) return;
    NSArray *arr = [diEnhContainers allObjects];
    for (UIView *c in arr) {
        if (!c.window || c.hidden || c.alpha < 0.01) continue;
        if (diEnhBorderOn) {
            if (!diEnhAnyAnimating(c)) { @try { diEnhApplyBorder(c, NO); } @catch (__unused NSException *e) {} }
        }
        if (diEnhShadowOn) { @try { diEnhTickShadow(c); } @catch (__unused NSException *e) {} }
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
    if (diEnhBorderOn) { @try { diEnhApplyBorder(container, YES); } @catch (__unused NSException *e) {} }
    else { @try { diEnhRemoveBorder(container); } @catch (__unused NSException *e) {} }
    if (diEnhShadowOn) { @try { diEnhApplyShadow(container, YES); } @catch (__unused NSException *e) {} }
    else { @try { diEnhRemoveShadow(container); } @catch (__unused NSException *e) {} }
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
            objc_setAssociatedObject(c, &kDIEnhShadowSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            diEnhBorderApply(c);
        } @catch (__unused NSException *e) {}
    }
}

/* ===== hook SBSystemApertureContainerView: layoutSubviews + _updateKeyLineStyle + layoutSublayers ===== */
static void (*gDIEnhOrigLayout)(id, SEL) = NULL;
static void (*gDIEnhOrigKeyLine)(id, SEL) = NULL;
static void (*gDIEnhOrigLayoutSubs)(id, SEL, CALayer *) = NULL;

static void diEnhHookedLayout(id self, SEL _cmd) {
    if (gDIEnhOrigLayout) gDIEnhOrigLayout(self, _cmd);
    @try { diEnhBorderApply((UIView *)self); } @catch (__unused NSException *e) {}
}
static void diEnhHookedKeyLine(id self, SEL _cmd) {
    if (gDIEnhOrigKeyLine) gDIEnhOrigKeyLine(self, _cmd);
    @try { diEnhBorderApply((UIView *)self); } @catch (__unused NSException *e) {}
}
static void diEnhHookedLayoutSubs(id self, SEL _cmd, CALayer *layer) {
    if (gDIEnhOrigLayoutSubs) gDIEnhOrigLayoutSubs(self, _cmd, layer);
    @try { diEnhBorderApply((UIView *)self); } @catch (__unused NSException *e) {}
}

static void diEnhInstallHooks(void) {
    static BOOL done;
    if (done) return;
    Class c = NSClassFromString(@"SBSystemApertureContainerView");
    if (!c) return;
    SEL lay = @selector(layoutSubviews);
    if (class_getInstanceMethod(c, lay)) {
        MSHookMessageEx(c, lay, (IMP)diEnhHookedLayout, (IMP *)&gDIEnhOrigLayout);
    }
    SEL kl = NSSelectorFromString(@"_updateKeyLineStyle");
    if (class_getInstanceMethod(c, kl)) {
        MSHookMessageEx(c, kl, (IMP)diEnhHookedKeyLine, (IMP *)&gDIEnhOrigKeyLine);
    }
    SEL ls = NSSelectorFromString(@"layoutSublayersOfLayer:");
    Method mls = class_getInstanceMethod(c, ls);
    if (mls && method_getNumberOfArguments(mls) == 3) {
        MSHookMessageEx(c, ls, (IMP)diEnhHookedLayoutSubs, (IMP *)&gDIEnhOrigLayoutSubs);
    }
    done = YES;
    diEnhEnsureLink();
    RLog(@"[灵动岛增强] hook 已装 (layout=%@ keyline=%@ subs=%@)",
         gDIEnhOrigLayout ? @"有" : @"无", gDIEnhOrigKeyLine ? @"有" : @"无",
         gDIEnhOrigLayoutSubs ? @"有" : @"无");
}


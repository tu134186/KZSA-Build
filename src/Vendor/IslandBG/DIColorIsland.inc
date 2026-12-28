/* ===== 3.2.63: 彩色岛 —— 星空背景显示时, 在岛画布最底层铺一层可自定义三色的渐变底 =====
   用户选定: 星空下方的彩色渐变底 + 三色(起/中/终) + 缓慢流光但极低功耗。
   低功耗三条硬约束:
     1) 单个 CAGradientLayer 一次建成, 只有颜色/开关签名变化才重建 colors 与动画;
     2) 流光用 startPoint/endPoint 的 CAKeyframeAnimation —— Core Animation 在渲染进程
        (backboardd)做 GPU 合成, 主线程零开销, 没有 CADisplayLink / 没有逐帧回调;
     3) 偏好变化复用现有 0.6s 星空巡检(diStarGateApply)检测签名, 不新增任何定时器。
   层级: 每次 layout 末尾把本层挪到 host.layer 的 index 0(最底), 星空粒子在其之上。 */
static NSString *const kDIColorIslandName = @"DIColorIslandBg";
static char kDIColorIslandSigKey;
static void diStarContentViewsLayout(void);  /* 前向声明: refresh 里要触发一次 layout */

/* ===== 3.2.64: 彩色岛逐帧跟随岛(展开/收回一致) + 与星空彻底解耦 =====
   收回"缩小一下"根因: 彩色岛 frame 只在 layoutSubviews 里用 host.bounds(模型值)设置,
   而系统展开/收回跑的是 presentationLayer 插值, layoutSubviews 不在中间帧调用,
   于是彩色岛先跳到目标小尺寸、再等岛跟上 -> "缩小一下再跟随"。
   修复: 与视频层/边框同款 —— 智能 displayLink 逐帧读 superlayer.presentationLayer.bounds
   贴合 frame/圆角; 动画期 60fps, 静止降到 30fps, 关闭或无 layer 时停 link。 */
static NSHashTable *gCIIslandLayers = nil;   // weak: 所有彩色岛渐变 layer
static NSInteger gCITickIdle = 0;
static CADisplayLink *gCILink = nil;

static CGRect diCIBounds(UIView *host) {
    CALayer *pl = host.layer.presentationLayer;   // 动画中读实时插值, 避免跳到目标尺寸
    if (pl && pl.bounds.size.width >= 20 && pl.bounds.size.height >= 12) return pl.bounds;
    return diZGDrawRect(host);
}

static NSString *diCIPrefStr(CFStringRef key, NSString *def) {
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(key, (__bridge CFStringRef)kDomain));
    return [v isKindOfClass:NSString.class] ? v : def;
}
static BOOL diCIPrefBool(CFStringRef key, BOOL def) {
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(key, (__bridge CFStringRef)kDomain));
    return [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : def;
}
/* 颜色/开关签名(含是否显示), gate 用它判断是否需要触发 layout */
static NSString *diColorIslandSig(void) {
    diStarPrefSync();
    return [NSString stringWithFormat:@"%d|%d|%@",
            diCIPrefBool(CFSTR("colorIslandOn"), YES),
            diCIPrefBool(CFSTR("colorIslandFlow"), YES),
            diCIPrefStr(CFSTR("colorIslandColors"), @"B5CCFF,C6A8FF,FFC6DE")];
}

static void diCITickAll(CADisplayLink *link) {
    if (!gCIIslandLayers || gCIIslandLayers.count == 0) return;
    BOOL changed = NO;
    for (CAGradientLayer *g in [gCIIslandLayers allObjects]) {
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
        gCITickIdle = 0;
        if (link.preferredFramesPerSecond != 60) link.preferredFramesPerSecond = 60;
    } else if (++gCITickIdle > 45 && link.preferredFramesPerSecond != 30) {
        link.preferredFramesPerSecond = 30;   /* 静止降频省电 */
    }
}
@interface DIColorIslandTicker : NSObject
- (void)onTick:(CADisplayLink *)l;
@end
@implementation DIColorIslandTicker
- (void)onTick:(CADisplayLink *)l { diCITickAll(l); }
@end
static void diCIEnsureLink(void) {
    BOOL on = diCIPrefBool(CFSTR("colorIslandOn"), YES);
    BOOL has = gCIIslandLayers && gCIIslandLayers.count > 0;
    if (!on || !has) {
        if (gCILink) { [gCILink invalidate]; gCILink = nil; gCITickIdle = 0; }
        return;
    }
    if (gCILink) return;
    static DIColorIslandTicker *t; if (!t) t = [DIColorIslandTicker new];
    gCILink = [CADisplayLink displayLinkWithTarget:t selector:@selector(onTick:)];
    gCILink.preferredFramesPerSecond = 60;
    [gCILink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}
static void diColorIslandRemoveFrom(CALayer *host) {
    if (!host) return;
    for (CALayer *sl in [host.sublayers copy]) {
        if ([[sl name] isEqualToString:kDIColorIslandName]) {
            if (gCIIslandLayers) [gCIIslandLayers removeObject:sl];
            [sl removeFromSuperlayer];
        }
    }
    diCIEnsureLink();
}
static void diColorIslandPurgeAll(void) {
    diForEachWindow(^(UIWindow *w){ diColorIslandRemoveFrom(w.layer); });
}
static void diColorIslandApply(UIView *host) {
    if (!host) return;
    CALayer *hl = host.layer;
    BOOL on = diCIPrefBool(CFSTR("colorIslandOn"), YES);
    if (!on) { diColorIslandRemoveFrom(hl); return; }
    CGRect b = diCIBounds(host);
    if (b.size.width < 20 || b.size.height < 12) return;
    BOOL flow = diCIPrefBool(CFSTR("colorIslandFlow"), YES);
    NSString *raw = diCIPrefStr(CFSTR("colorIslandColors"), @"B5CCFF,C6A8FF,FFC6DE");
    NSString *sig = [NSString stringWithFormat:@"%d|%@", flow, raw];

    CAGradientLayer *g = nil;
    for (CALayer *sl in hl.sublayers)
        if ([[sl name] isEqualToString:kDIColorIslandName] &&
            [sl isKindOfClass:[CAGradientLayer class]]) { g = (CAGradientLayer *)sl; break; }
    if (!g) {
        g = [CAGradientLayer layer];
        g.name = kDIColorIslandName;
        g.masksToBounds = YES;
    }
    if (!gCIIslandLayers) gCIIslandLayers = [NSHashTable weakObjectsHashTable];
    if (![gCIIslandLayers containsObject:g]) [gCIIslandLayers addObject:g];
    diCIEnsureLink();
    /* 几何跟随岛(收起胶囊/展开圆角), 禁止隐式动画避免展开时闪 */
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    g.frame = b;
    g.cornerRadius = MIN(b.size.height * 0.5, 44.0);
    [CATransaction commit];

    /* 颜色与流光只在签名变化时重建(否则每次 layout 都会重置动画) */
    NSString *last = objc_getAssociatedObject(g, &kDIColorIslandSigKey);
    if (!last || ![last isEqualToString:sig]) {
        /* 解析自定义三色; 不足三色用默认柔和色补齐, 超过三色取前三 */
        NSArray<UIColor *> *pal = diColorList(raw);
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
        [g removeAnimationForKey:@"diCIFlowS"];
        [g removeAnimationForKey:@"diCIFlowE"];
        if (flow) {
            /* 16 秒一圈的缓慢流光, 24 段线性插值, GPU 合成、主线程零开销 */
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
            [g addAnimation:a1 forKey:@"diCIFlowS"];
            [g addAnimation:a2 forKey:@"diCIFlowE"];
        }
        [CATransaction commit];
        objc_setAssociatedObject(g, &kDIColorIslandSigKey, sig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    /* 永远压在最底: 不是 firstObject 就挪回 index 0(星空粒子在其之上) */
    if (hl.sublayers.firstObject != g) {
        [g removeFromSuperlayer];
        [hl insertSublayer:g atIndex:0];
    }
}
static NSString *gDIColorIslandSigLast = nil;
static void diColorIslandRefreshAll(void) {
    /* 由 0.6s 星空巡检调用: 签名变化才强制一次 layout 走 hook 更新颜色/开关 */
    NSString *sig = diColorIslandSig();
    if (![sig isEqualToString:gDIColorIslandSigLast]) {
        gDIColorIslandSigLast = sig;
        if (!diCIPrefBool(CFSTR("colorIslandOn"), YES)) diColorIslandPurgeAll();
        diStarContentViewsLayout();
    }
}

/* hook _SBSystemApertureContainerViewContentView.layoutSubviews (原包同款挂载点) */
static IMP gDIStarOrigLayout = NULL;
static BOOL gDIStarHookInstalled = NO;
static void diStarHookedLayout(id self, SEL _cmd) {
    if (gDIStarOrigLayout) ((void (*)(id, SEL))gDIStarOrigLayout)(self, _cmd);
    @try {
        UIView *v = (UIView *)self;
        BOOL on = diStarOn();
        NSInteger st = diStarStyle();
        /* 各款互斥: 1清风岛(独立) 2StarEmitter 3~5逐光 6~8粒子背景(Particles) */
        if (on && st == 2) {
            diStarEmitterBuild(v); diMeteorRemoveFrom(v.layer); diParticleRemoveFrom(v.layer);
        } else if (on && st >= 3 && st <= 5) {
            diMeteorBuild(v, st); diStarEmitterRemoveFrom(v.layer); diParticleRemoveFrom(v.layer);
        } else if (on && st >= 6 && st <= 8) {
            diStarEmitterRemoveFrom(v.layer); diMeteorRemoveFrom(v.layer); diParticleBuild(v, st);
        } else {
            diStarEmitterRemoveFrom(v.layer); diMeteorRemoveFrom(v.layer); diParticleRemoveFrom(v.layer);
        }
        /* 3.2.64: 彩色岛与星空独立, 最后处理确保插到 index 0(星空粒子之下) */
        diColorIslandApply(v);
    } @catch (__unused NSException *e) {}
}
static void diStarHookInstall(void) {
    if (gDIStarHookInstalled) return;
    Class c = objc_getClass("_SBSystemApertureContainerViewContentView");
    if (!c) return;
    Method m = class_getInstanceMethod(c, @selector(layoutSubviews));
    if (!m) return;
    gDIStarOrigLayout = method_getImplementation(m);
    MSHookMessageEx(c, @selector(layoutSubviews), (IMP)diStarHookedLayout, (IMP *)&gDIStarOrigLayout);
    gDIStarHookInstalled = YES;
    RLog(@"[星空380] layout hook 已装(orig=%@)", gDIStarOrigLayout ? @"有" : @"无");
}

/* 遍历当前所有 ContentView, 主动触发一次 layout 让 hook 重建/移除 */
static void diStarContentViewsLayout(void) {
    Class c = objc_getClass("_SBSystemApertureContainerViewContentView");
    if (!c) return;
    diForEachWindow(^(UIWindow *w) {
        NSMutableArray *q = [NSMutableArray arrayWithObject:w];
        int budget = 200;
        while (q.count && budget-- > 0) {
            UIView *node = q.firstObject;
            [q removeObjectAtIndex:0];
            if ([node isKindOfClass:c]) { [node setNeedsLayout]; [node layoutIfNeeded]; }
            for (UIView *s in node.subviews) [q addObject:s];
        }
    });
}

static void diStarGateApply(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ diStarGateApply(); }); return; }
    BOOL on = diStarOn();
    NSInteger style = diStarStyle();
    diStarHookInstall();
    /* 款式一「吹散星空」: 清风岛星空 —— 开且款式1 显示, 否则 alpha=0 + 熄灭 emitter */
    BOOL showQ = (on && style == 1);
    gDIStarQFGHits = 0;
    diForEachWindow(^(UIWindow *w){ diStarQingfengWalk(w, showQ, 0); });
    int hits = gDIStarQFGHits;
    static BOOL lastOn = YES; static NSInteger lastStyle = 1; static CFTimeInterval lastLog = 0;
    BOOL changed = (on != lastOn || style != lastStyle);
    /* 款式二~五: 由 hook 按当前款式建, 其它款全清。
       3.1.86: 以前每 0.6 秒都调 diStarContentViewsLayout() —— 那是给所有岛容器
       setNeedsLayout+layoutIfNeeded 的强制同步布局, 519 反馈"控制中心律动不实时"
       就是它每 0.6 秒把系统布局钉一次。现在只在开关/款式真的变了时强制一次,
       平时靠系统自己的 layout 触发 hook 重建(视图被换掉也一定会 layout)。 */
    if (on && style >= 2 && style <= 8) { if (changed) diStarContentViewsLayout(); }
    else { diStarEmitterPurgeAll(); diMeteorPurgeAll(); diParticlePurgeAll(); }
    /* 3.2.64: 彩色岛与星空彻底独立 —— 只受 colorIslandOn 控制, 不随星空开关 purge。
       签名变化(颜色/开关/流光)时触发一次 layout 更新。 */
    diColorIslandRefreshAll();
    diCIEnsureLink();
    if (changed || CACurrentMediaTime() - lastLog > 20) {
        RLog(@"[星空385] 星空开关=%d 款式=%ld (1吹散 2繁星 3~5逐光 6~8粒子背景), 命中=%d", on, (long)style, hits);
        lastOn = on; lastStyle = style; lastLog = CACurrentMediaTime();
    }
}

static void diFlowTick(void) {
    /* 2.8.4 功耗: 空闲自动降频(见 diFlowTickerSetInterval) */
    /* 3.1.75: 星空巡检(每 0.6 秒) —— 关闭后必须迅速彻底消失; 清风岛会自己 setHidden:NO, 靠 alpha 压制。开关变更时 prefsChanged 立即调一次。 */
    static CFTimeInterval starNext = 0;
    CFTimeInterval nowStar = CACurrentMediaTime();
    if (nowStar >= starNext) { starNext = nowStar + 0.6; diStarGateApply(); }
    static int idle;
    BOOL active = NO;
    if (notifyColorOn && notifyFlowOn) {
        for (UIView *h in hostTable) {
            if (!h.window || h.isHidden || h.bounds.size.width < 2) continue;
            active = YES;
            applyNotifyStyle(h);
        }
    }
    /* 3.3.2: 修复原有通知流光一卡一卡 —— 之前空闲降频到 0.25s 后,
       恢复 active 时只把 idle 清零, 没把定时器间隔调回 0.06s, 流光就卡在 4fps。 */
    if (active) {
        idle = 0;
        diFlowTickerSetInterval(0.06f);
    } else if (++idle > 50) {
        diFlowTickerSetInterval(0.25f);
    } else {
        diFlowTickerSetInterval(0.06f);
    }
}
/* 预览(2.2.20): 只在灵动岛下方弹一个小窗, 3 秒自动消失, 右上角 ✕ 可提前关。
   尺寸从 74pt 缩到 56pt, 不再铺满整行; 去掉 UN 投递(SpringBoard 无 bundle 身份, 投了也被丢弃)。 */
static char kPreviewWrap;
static char kPreviewTimer;
/* 2.2.20: ✕ 的点击目标 —— 单独的轻量对象, 不依赖 SpringBoard 里任何类的选择器 */
@interface DIPreviewCloser : NSObject
@property (nonatomic, weak) UIView *target;
- (void)close;
@end
static char kCloserKey;
@implementation DIPreviewCloser
- (void)close {
    DI_STEP(@"预览: 点了 ✕, 关闭浮层");
    UIView *w = self.target;
    if (w) {
        [objc_getAssociatedObject(w, &kPreviewTimer) invalidate];
        [w removeFromSuperview];
    }
}
@end

/* 2.5.23-3: 偏好变化 → 歌词岛分区层统一重载素材/参数 */

static void diShowPreview(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ diShowPreview(); }); return; }
    (void)0; // 2.2.20: 小窗只显示正文, 不再需要标题
    NSString *body = @"文字颜色预览 ABC 123";
    DI_STEP(@"预览: 开始 (颜色开关=%d 流光=%d 色数=%lu)", notifyColorOn, notifyFlowOn, (unsigned long)gNotifyColors.count);

    UIWindow *win = nil;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) {
            if (w.isKeyWindow) { win = w; break; }
            if (!win) win = w;
        }
        if (win.isKeyWindow) break;
    }
    if (!win) { DI_STEP(@"预览: 找不到可用窗口, 浮层未显示"); return; }

    /* 清掉上一次的浮层 */
    UIView *old = objc_getAssociatedObject(win, &kPreviewWrap);
    if (old) {
        [objc_getAssociatedObject(old, &kPreviewTimer) invalidate];
        [old removeFromSuperview];
    }
    CGFloat W = win.bounds.size.width;
    CGFloat cw = MIN(W - 60, 300);          // 2.2.20: 小窗, 不再整行铺满
    UIView *wrap = [[UIView alloc] initWithFrame:CGRectMake((W - cw) / 2.0, 66, cw, 56)];
    wrap.backgroundColor = [UIColor colorWithWhite:0.10 alpha:0.96];
    wrap.layer.cornerRadius = 16;
    wrap.clipsToBounds = NO;
    wrap.userInteractionEnabled = YES;
    [win addSubview:wrap];

    UILabel *bl = [[UILabel alloc] initWithFrame:CGRectMake(14, 10, cw - 46, 36)];
    bl.font = [UIFont boldSystemFontOfSize:15];
    bl.textColor = gNotifyColor ?: UIColor.whiteColor;
    bl.numberOfLines = 2;
    bl.adjustsFontSizeToFitWidth = YES;
    bl.minimumScaleFactor = 0.6;
    bl.text = body;
    [wrap addSubview:bl];

    UIButton *x = [UIButton buttonWithType:UIButtonTypeCustom];
    x.frame = CGRectMake(cw - 38, 4, 36, 36);   // 2.2.20: 触控区放大到 36×36, 之前 28 太小点不到
    [x setTitle:@"✕" forState:UIControlStateNormal];
    [x setTitleColor:[UIColor colorWithWhite:0.7 alpha:1] forState:UIControlStateNormal];
    x.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    DIPreviewCloser *closer = [DIPreviewCloser new];
    closer.target = wrap;
    objc_setAssociatedObject(wrap, &kCloserKey, closer, OBJC_ASSOCIATION_RETAIN_NONATOMIC); // 持有, 否则会被释放
    [x addTarget:closer action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [wrap addSubview:x];

    objc_setAssociatedObject(win, &kPreviewWrap, wrap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *ww = wrap;
    NSTimer *t = [NSTimer timerWithTimeInterval:0.06 repeats:YES block:^(NSTimer *_Nonnull tm) {
        UIView *w2 = ww; if (!w2) { [tm invalidate]; return; }
        UILabel *l2 = w2.subviews.firstObject;
        if (![l2 isKindOfClass:[UILabel class]]) return;
        l2.text = body;
        if (notifyColorOn) applyNotifyStyle(l2);
        else l2.textColor = gNotifyColor ?: UIColor.whiteColor;
    }];
    [[NSRunLoop mainRunLoop] addTimer:t forMode:NSRunLoopCommonModes];
    objc_setAssociatedObject(wrap, &kPreviewTimer, t, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    /* 2.2.20: 固定 3 秒 */
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [t invalidate];
        UIView *w2 = ww; if (w2) [w2 removeFromSuperview];
    });
    DLog(@"文字预览: 浮层已弹出(3 秒, 小窗 %0.f×56), 右上角✕可提前关", cw);
}
static dispatch_source_t gFlowTicker;   /* 2.8.4: 全局持有, 供降频函数复用 */
static float gFlowTickerInterval = 0.06f;   /* 没有公开 getter, 自己记账 */
static void diFlowTickerSetInterval(float sec) {
    if (!gFlowTicker) return;
    if (fabsf(gFlowTickerInterval - sec) < 0.005f) return;   /* 值没变就不重设(重设会重置计时) */
    gFlowTickerInterval = sec;
    dispatch_source_set_timer(gFlowTicker, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(sec * NSEC_PER_SEC)),
                              (int64_t)(sec * NSEC_PER_SEC), 0.02 * NSEC_PER_SEC);
}

static void diStartFlowTicker(void) {
    if (gFlowTicker) return;
    gFlowTicker = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(gFlowTicker, DISPATCH_TIME_NOW, 0.06 * NSEC_PER_SEC, 0.02 * NSEC_PER_SEC);
    dispatch_source_set_event_handler(gFlowTicker, ^{ @autoreleasepool { diFlowTick(); } });
    dispatch_resume(gFlowTicker);
}



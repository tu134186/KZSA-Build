/* ============ 3.1.78: 星空背景系统(三款式 + 真开关) ============
   星空调 starBackgroundOn = 总显示/隐藏; 款式 starBgStyle = 1/2/3。
     款式一「吹散星空」: 内嵌清风岛原版 dylib(CustomMadefireView + starEmitterLayer), 显示逻辑原封不动。
     款式二「繁星星空」: 「灵动岛星空背景」的 StarEmitter 逻辑用源码 1:1 重写进本 tweak ——
            hook _SBSystemApertureContainerViewContentView.layoutSubviews, 用 CAEmitterLayer 画 5 色星空,
            参数与原包逐项一致, 完全不依赖 Flex 3 / 不内嵌那个第三方 dylib。
     款式三~八: 逐光6种效果(星空/月球/流星雨/萤火微光/樱花飘落/光尘流动), 参数1:1还原自逐光
            ZGParticleEffect, 用 dot/star/meteor/petal 四种自绘图 + CAEmitterLayer 引擎, 无第三方依赖。
   关闭/切换: 款式一用 alpha=0+hidden(可逆, 清风岛 layout 只会 setHidden:NO 不改 alpha);
              款式二/三直接 removeFromSuperlayer(hook 会在下次 layout 按当前款式重建); 巡检补刀。
   三款互斥: 任一时刻只保留当前款式的 layer, 切款式时清掉另两款。 */
static NSString *const kDIStarName = @"StarEmitter";
static NSString *const kDIMeteorName = @"MeteorSky";

/* 3.1.76: 星空开关专用实时读取 —— 绕开 diPrefSyncOwn 的"启动后15秒不同步"门禁。
   用户注销后立刻测试时, 全局 pBool 可能还读到旧缓存(星空开关=1), 导致关闭不生效。
   这里独立同步(0.5s 节流), 保证注销后最多 0.6s 读到最新开关值。 */
static CFTimeInterval gDIStarPrefSyncTs = 0;
static void diStarPrefSync(void) {
    CFTimeInterval now = CACurrentMediaTime();
    if (now - gDIStarPrefSyncTs < 0.5) return;
    gDIStarPrefSyncTs = now;
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
}
static BOOL diStarOn(void) {
    diStarPrefSync();
    /* 3.2.7: 总开关关闭时星空一并禁用 */
    id m = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("enabled"), (__bridge CFStringRef)kDomain));
    if (!([m isKindOfClass:NSNumber.class] && [m boolValue])) return NO;
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("starBackgroundOn"), (__bridge CFStringRef)kDomain));
    return v ? [v boolValue] : NO;
}
static NSInteger diStarStyle(void) {
    diStarPrefSync();
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("starBgStyle"), (__bridge CFStringRef)kDomain));
    id ver = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("starBgStyleV"), (__bridge CFStringRef)kDomain));
    NSInteger s = v ? [v integerValue] : 1;
    NSInteger mv = ver ? [ver integerValue] : 0;
    /* 3.1.82: 删掉月球(原4)/流星雨(原5)/樱花(原7), 只在第一次读到旧数据时迁移一次
       3.2.55: 删掉粒子款式 9~15(云霞渐变/青岚晨光/紫绯暮色/雨夜车窗/熔金星雨/暮色星环/流星雨),
       旧值落到 6(黑色星空); 款式上限收紧为 1~8。 */
    if (mv < 3) {
        if (mv < 2) {
            if (s == 6) s = 4;
            else if (s == 8) s = 5;
            else if (s == 4 || s == 5 || s == 7) s = 3;
        }
        if (s > 8) s = 6;
        if (s < 1) s = 1;
        CFPreferencesSetAppValue(CFSTR("starBgStyle"), (__bridge CFPropertyListRef)@(s), (__bridge CFStringRef)kDomain);
        CFPreferencesSetAppValue(CFSTR("starBgStyleV"), (__bridge CFPropertyListRef)@3, (__bridge CFStringRef)kDomain);
        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    }
    return (s >= 1 && s <= 8) ? s : 1;
}

/* --- 款式一: 清风岛星空视图 ---
   3.1.76 关键修复: 清风岛是强混淆商业 dylib, 真类名是 dtjenlDTwtNOsWCf(日志实证),
   "CustomMadefireView" 只是它内部 selector 字符串(如 setCustomMadefireView:), objc_getClass 永远返回 nil!
   旧版据此匹配 → 永远命中不到 → 关闭无效。改为:
     (1) 用真实混淆类名精确识别(内嵌版本固定, 混淆名固定);
     (2) 结构特征兜底: view 的 layer 上挂有 >=2 个 CAEmitterLayer(清风岛 star/snow/emitter 三层);
     (3) 关闭时既隐藏 view(alpha=0+hidden), 又清掉其 layer 上所有 emitter 的 cells(粒子立即熄灭),
         双保险 —— 即使清风岛在 didMoveToSuperview/layoutSubviews 里 setHidden:NO/重建,
         巡检(0.6s)也会持续压制。 */
static BOOL diStarIsQingfengView(UIView *v) {
    if (!v) return NO;
    /* (1) 真实混淆类名(3 个类都是清风岛的, 命一即可) —— 主识别, 开销最小 */
    static Class clsStar = Nil, clsA = Nil, clsB = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        clsStar = objc_getClass("dtjenlDTwtNOsWCf");
        clsA    = objc_getClass("bobVTrWQCdWCwtwg");
        clsB    = objc_getClass("uowqCetEPicDKBsh");
    });
    if ((clsStar && [v isKindOfClass:clsStar]) ||
        (clsA && [v isKindOfClass:clsA]) ||
        (clsB && [v isKindOfClass:clsB])) return YES;
    /* (2) 名字兜底匹配混淆串前缀(廉价) */
    NSString *cn = NSStringFromClass([v class]);
    if ([cn rangeOfString:@"dtjenl"].location != NSNotFound ||
        [cn rangeOfString:@"bobVTr"].location != NSNotFound ||
        [cn rangeOfString:@"uowqCe"].location != NSNotFound) return YES;
    /* (3) 结构兜底: 仅对挂在灵动岛容器子树(含 emitter 的 view)做, 避免全局误伤。
       单个 view 上 >=3 个 CAEmitterLayer 是清风岛 star/snow/emitter 三层特征。 */
    int emitters = 0;
    for (CALayer *sl in v.layer.sublayers) {
        if ([sl isKindOfClass:[CAEmitterLayer class]]) emitters++;
        if (emitters >= 3) break;
    }
    if (emitters >= 3) return YES;
    return NO;
}

/* 清掉一个 CALayer 子树里所有 CAEmitterLayer 的 cells(粒子熄灭), 不动 layer 本身(避免与清风岛重建打架) */
static void diStarQuenchEmitters(CALayer *layer) {
    for (CALayer *sl in layer.sublayers) {
        if ([sl isKindOfClass:[CAEmitterLayer class]]) {
            ((CAEmitterLayer *)sl).emitterCells = nil;
        }
        diStarQuenchEmitters(sl);
    }
}
/* 恢复清风岛粒子: 由它自己的 layoutSubviews 重建; 这里只在需要时把隐藏位还原 */
static int gDIStarQFGHits = 0;  // 3.1.76 诊断: 本轮识别到的清风岛星空 view 数
static void diStarQingfengWalk(UIView *root, BOOL show, int depth) {
    if (!root || depth > 22) return;
    if (diStarIsQingfengView(root)) {
        gDIStarQFGHits++;
        if (show) {
            if (root.alpha < 0.5) root.alpha = 1.0;
            if (root.hidden) root.hidden = NO;
        } else {
            if (root.alpha > 0.01) root.alpha = 0.0;
            if (!root.hidden) root.hidden = YES;
            diStarQuenchEmitters(root.layer);  // 熄灭粒子, 双保险
        }
    }
    for (UIView *sub in root.subviews) diStarQingfengWalk(sub, show, depth + 1);
}

static CGRect diZGDrawRect(UIView *host);   /* 3.1.85 前向声明: 款式2 也要用同一套可见区 */

/* --- 款式二: StarEmitter layer 操作 --- */
static void diStarEmitterRemoveFrom(CALayer *host) {
    for (CALayer *sl in [host.sublayers copy]) {
        if ([[sl name] isEqualToString:kDIStarName]) {
            [sl removeFromSuperlayer];
        }
    }
}
/* 递归清掉视图树里所有 StarEmitter layer(关/切款式时补刀) */
static void diStarEmitterPurgeLayer(CALayer *layer) {
    for (CALayer *sl in [layer.sublayers copy]) {
        if ([[sl name] isEqualToString:kDIStarName]) [sl removeFromSuperlayer];
        else diStarEmitterPurgeLayer(sl);
    }
}
static void diStarEmitterPurgeAll(void) {
    diForEachWindow(^(UIWindow *w){ diStarEmitterPurgeLayer(w.layer); });
}

/* 1:1 重写新包: 在 host 上构建/更新 StarEmitter layer
   3.1.85: 518 反馈"第二个素材展开只显示左上角" —— 原实现建好就 return, 而 layer 是在
   展开动画早期(host 仅 125x37)建的, 之后岛长到 371x160 也不更新, 粒子永远挤在左上角。
   现在每帧按 diZGDrawRect 的可见区域同步 frame/emitterPosition/emitterSize。 */
static void diStarEmitterBuild(UIView *host) {
    CALayer *hl = host.layer;
    CGRect b = diZGDrawRect(host);                 /* 可见胶囊区: 小岛=host, 展开=居中 371x160 */
    if (b.size.height < 45.0 || b.size.width < 60.0) { diStarEmitterRemoveFrom(hl); return; }
    CAEmitterLayer *layer = nil;
    for (CALayer *sl in hl.sublayers) {
        if ([[sl name] isEqualToString:kDIStarName]) { layer = (CAEmitterLayer *)sl; break; }
    }
    if (!layer) {
        /* 4x4 白色圆点 CGImage(原包 UIGraphicsBeginImageContextWithOptions + CGContextFillEllipseInRect) */
        CGImageRef dot = NULL;
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(4, 4), NO, 0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        if (ctx) {
            [[UIColor whiteColor] setFill];
            CGContextFillEllipseInRect(ctx, CGRectMake(0, 0, 4, 4));
            UIImage *dotImg = UIGraphicsGetImageFromCurrentImageContext();
            dot = dotImg.CGImage;
        }
        UIGraphicsEndImageContext();
        if (!dot) return;

        /* 5 色(原包颜色常量): 白 / (0.8,0.9,1) / (1,0.95,0.8) / (0.9,0.9,1) / (0.85,0.95,0.9) */
        NSArray *colors = @[
            [UIColor colorWithRed:1.00 green:1.00 blue:1.00 alpha:1.0],
            [UIColor colorWithRed:0.80 green:0.90 blue:1.00 alpha:1.0],
            [UIColor colorWithRed:1.00 green:0.95 blue:0.80 alpha:1.0],
            [UIColor colorWithRed:0.90 green:0.90 blue:1.00 alpha:1.0],
            [UIColor colorWithRed:0.85 green:0.95 blue:0.90 alpha:1.0]
        ];
        NSMutableArray *cells = [NSMutableArray arrayWithCapacity:5];
        for (UIColor *col in colors) {
            CAEmitterCell *cell = [CAEmitterCell emitterCell];
            cell.contents = (__bridge id)dot;
            cell.birthRate = 10.0;
            cell.lifetime = 10.0;
            cell.velocity  = 0.0;
            cell.scale = 0.1;
            cell.scaleRange = 0.01;
            cell.alphaSpeed = arc4random_uniform(2) ? 0.2 : -0.2;  // 原包: 随机 ±0.2
            cell.alphaRange = 0.4;
            cell.color = col.CGColor;
            cell.emissionRange = 6.283185307179586;  // 2π 全向
            [cells addObject:cell];
        }
        layer = [CAEmitterLayer layer];
        layer.name = kDIStarName;
        layer.emitterShape = @"rectangle";   // = kCAEmitterLayerRectangle
        layer.emitterMode = @"surface";      // = kCAEmitterLayerSurface
        layer.renderMode = @"oldestFirst";   // = kCAEmitterLayerOldestFirst
        layer.emitterCells = cells;
        layer.masksToBounds = YES;
        [hl insertSublayer:layer atIndex:0];  // 原包插到最底, 不挡岛内容
        RLog(@"[星空385] 款式2 新建 画布=%.0f,%.0f %.0fx%.0f host=%.0fx%.0f",
             b.origin.x, b.origin.y, b.size.width, b.size.height, hl.bounds.size.width, hl.bounds.size.height);
    }
    /* 几何随岛走: 展开/收起/中间态都同步, 只改 frame 与发射区, 不重建 cell(粒子继续流动) */
    BOOL need = fabs(layer.bounds.size.width  - b.size.width)  > 0.5 ||
                fabs(layer.bounds.size.height - b.size.height) > 0.5 ||
                fabs(layer.position.x - (b.origin.x + b.size.width  * 0.5)) > 0.5 ||
                fabs(layer.position.y - (b.origin.y + b.size.height * 0.5)) > 0.5;
    if (need) {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        layer.bounds = CGRectMake(0, 0, MAX(1.0, b.size.width), MAX(1.0, b.size.height));
        layer.position = CGPointMake(b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
        layer.cornerRadius = MIN(b.size.height * 0.5, 44.0);
        layer.emitterPosition = CGPointMake(b.size.width * 0.5, b.size.height * 0.5);
        layer.emitterSize = CGSizeMake(MAX(1.0, b.size.width), MAX(1.0, b.size.height));
        [CATransaction commit];
    }
}

/* ===== 款式三~八: 逐光6种粒子效果(参数1:1还原) =====
   逆向逐光 ZhuGuang.dylib 的 ZGParticleEffect applyPreset:toLayer: 得到:
     - 4 种粒子图: dot(柔光圆点) / star(星芒) / meteor(渐变长条拖尾) / petal(花瓣), 用 UIGraphics 绘制;
     - 参数硬编码在每个 preset 分支(birthRate/lifetime/velocity/scale/alpha/emission/shape/color)。
   这里用同一套参数化 CAEmitterLayer 引擎还原 6 种效果, 完全自绘、不依赖逐光 dylib/授权/守护进程。
   layer 名以 MeteorSky 开头 + 款式号, 与款式二 StarEmitter 互斥, 切款式时清掉非当前款。 */
static BOOL diIsZGLayer(CALayer *l) {
    NSString *nm = l.name;
    return nm && [nm hasPrefix:kDIMeteorName];
}
static void diMeteorRemoveFrom(CALayer *host) {
    for (CALayer *sl in [host.sublayers copy]) if (diIsZGLayer(sl)) [sl removeFromSuperlayer];
}
static void diMeteorPurgeLayer(CALayer *layer) {
    for (CALayer *sl in [layer.sublayers copy]) {
        if (diIsZGLayer(sl)) [sl removeFromSuperlayer];
        else diMeteorPurgeLayer(sl);
    }
}
static void diMeteorPurgeAll(void) {
    diForEachWindow(^(UIWindow *w){ diMeteorPurgeLayer(w.layer); });
}

/* 形状0: 柔光圆点 */
static CGImageRef diZGShapeDot(void) {
    static CGImageRef img = NULL; if (img) return img;
    CGFloat S = 12;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(S,S), NO, 0);
    CGContextRef c = UIGraphicsGetCurrentContext();
    if (c) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGFloat comps[] = {1,1,1,1, 1,1,1,0}; CGFloat locs[] = {0,1};
        CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 2);
        CGContextDrawRadialGradient(c, g, CGPointMake(S/2,S/2), 0, CGPointMake(S/2,S/2), S/2, 0);
        CGGradientRelease(g); CGColorSpaceRelease(cs);
        img = CGImageRetain(UIGraphicsGetImageFromCurrentImageContext().CGImage);
    }
    UIGraphicsEndImageContext(); return img;
}
/* 形状1: 四芒星 */
static CGImageRef diZGShapeStar(void) {
    static CGImageRef img = NULL; if (img) return img;
    CGFloat S = 24;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(S,S), NO, 0);
    CGContextRef c = UIGraphicsGetCurrentContext();
    if (c) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGFloat comps[] = {1,1,1,1, 1,1,1,0}; CGFloat locs[] = {0,1};
        CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 2);
        CGContextDrawRadialGradient(c, g, CGPointMake(S/2,S/2), 0, CGPointMake(S/2,S/2), S*0.34, 0);
        CGGradientRelease(g); CGColorSpaceRelease(cs);
        CGContextSetFillColorWithColor(c, [UIColor colorWithWhite:1 alpha:0.92].CGColor);
        CGContextFillRect(c, CGRectMake(S/2-0.7, 1, 1.4, S-2));
        CGContextFillRect(c, CGRectMake(1, S/2-0.7, S-2, 1.4));
        img = CGImageRetain(UIGraphicsGetImageFromCurrentImageContext().CGImage);
    }
    UIGraphicsEndImageContext(); return img;
}
/* 形状2: 渐变长条拖尾(流星), 头(右)亮尾(左)淡 */
static CGImageRef diZGShapeMeteor(void) {
    static CGImageRef img = NULL; if (img) return img;
    CGFloat W = 64, H = 6;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(W,H), NO, 0);
    CGContextRef c = UIGraphicsGetCurrentContext();
    if (c) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGFloat comps[] = {1,1,1,0, 1,1,1,0.12, 1,1,1,0.85, 1,1,1,1};
        CGFloat locs[] = {0, 0.42, 0.86, 1};
        CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 4);
        CGContextDrawLinearGradient(c, g, CGPointMake(0,H/2), CGPointMake(W,H/2), 0);
        CGGradientRelease(g); CGColorSpaceRelease(cs);
        img = CGImageRetain(UIGraphicsGetImageFromCurrentImageContext().CGImage);
    }
    UIGraphicsEndImageContext(); return img;
}
/* 形状3: 花瓣 */
static CGImageRef diZGShapePetal(void) {
    static CGImageRef img = NULL; if (img) return img;
    CGFloat W = 16, H = 20;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(W,H), NO, 0);
    CGContextRef c = UIGraphicsGetCurrentContext();
    if (c) {
        CGContextSetFillColorWithColor(c, [UIColor whiteColor].CGColor);
        UIBezierPath *p = [UIBezierPath bezierPath];
        [p moveToPoint:CGPointMake(W/2, 0)];
        [p addCurveToPoint:CGPointMake(W/2, H) controlPoint1:CGPointMake(W, H*0.28) controlPoint2:CGPointMake(W, H*0.92)];
        [p addCurveToPoint:CGPointMake(W/2, 0) controlPoint1:CGPointMake(0, H*0.92) controlPoint2:CGPointMake(0, H*0.28)];
        [p fill];
        img = CGImageRetain(UIGraphicsGetImageFromCurrentImageContext().CGImage);
    }
    UIGraphicsEndImageContext(); return img;
}

/* cell 参数结构 (对应逐光 applyPreset 硬编码的参数组) */
typedef struct {
    int   shape;                 // 0 dot 1 star 2 meteor 3 petal
    float r, g, b;               // 颜色
    float birth, life, lifeR;    // 产生率/寿命/寿命浮动
    float vel, velR;             // 速度/速度浮动
    float scale, scaleR, scaleS; // 缩放/浮动/缩放速度
    float alphaS, alphaR;        // 透明度变化速度/初始浮动
    float lon, lonR;             // 发射角/角度浮动
    float xAcc, yAcc;            // x/y 加速度(重力/漂移)
    float spin, spinR;           // 自转/自转浮动
} DIZGCellCfg;

static CAEmitterCell *diZGCell(DIZGCellCfg q) {
    CAEmitterCell *c = [CAEmitterCell emitterCell];
    switch (q.shape) {
        case 1: c.contents = (__bridge id)diZGShapeStar();   break;
        case 2: c.contents = (__bridge id)diZGShapeMeteor(); break;
        case 3: c.contents = (__bridge id)diZGShapePetal();  break;
        default:c.contents = (__bridge id)diZGShapeDot();    break;
    }
    c.color = [UIColor colorWithRed:q.r green:q.g blue:q.b alpha:1].CGColor;
    c.birthRate = q.birth; c.lifetime = q.life; c.lifetimeRange = q.lifeR;
    c.velocity = q.vel; c.velocityRange = q.velR;
    c.scale = q.scale; c.scaleRange = q.scaleR; c.scaleSpeed = q.scaleS;
    c.alphaSpeed = q.alphaS; c.alphaRange = q.alphaR;
    c.emissionLongitude = q.lon; c.emissionRange = q.lonR;
    c.xAcceleration = q.xAcc; c.yAcceleration = q.yAcc;
    c.spin = q.spin; c.spinRange = q.spinR;
    return c;
}
/* 3.1.81: emitter 几何参数随身带 —— 岛展开/收起尺寸变了就地重排, 不重建、不打断粒子。
   3.1.80 的坑: root 只在第一次 layout 时按当时的 bounds 建, 之后尺寸变大也不更新,
   于是粒子全挤在左上角那块小矩形里; 款5/款7 还错把像素值当比例(0.5,-8 乘上 H 直接飞出屏幕)。 */
@interface DIZGGeoLayer : CAEmitterLayer
@property (nonatomic, assign) float gpx, gpy, gpyOff, gsw, gsh;  // 比例 + y 方向像素偏移
@property (nonatomic, assign) int   geshape, gmode;              // 0/1/2 ; 0=volume 1=surface
@end
@implementation DIZGGeoLayer
@end

/* 按父层尺寸重排: bounds 原点固定 0,0, 位置用父层坐标抵消 origin */
static void diZGApplyGeo(DIZGGeoLayer *L, CGRect b) {
    CGFloat W = MAX(1.0, b.size.width), H = MAX(1.0, b.size.height);
    L.bounds = CGRectMake(0, 0, W, H);
    L.anchorPoint = CGPointMake(0.5, 0.5);
    L.position = CGPointMake(b.origin.x + W * 0.5, b.origin.y + H * 0.5);
    L.emitterPosition = CGPointMake(W * L.gpx, H * L.gpy + L.gpyOff);
    L.emitterSize = CGSizeMake(MAX(0.5, W * L.gsw), MAX(0.5, H * L.gsh));
}

/* shape 0=point 1=line 2=rectangle; px/py 是比例, pyOff 是 y 方向像素偏移(负=从上方入场) */
static CAEmitterLayer *diZGLayer(CGRect b, int shape, float px, float py, float pyOff,
                                 float sw, float sh, NSString *mode) {
    DIZGGeoLayer *L = [DIZGGeoLayer layer];
    L.gpx = px; L.gpy = py; L.gpyOff = pyOff; L.gsw = sw; L.gsh = sh;
    L.geshape = shape; L.gmode = [mode isEqualToString:@"surface"] ? 1 : 0;
    L.emitterShape = shape == 0 ? @"point" : (shape == 1 ? @"line" : @"rectangle");
    L.emitterMode = mode; L.renderMode = @"oldestFirst";
    diZGApplyGeo(L, b);
    return L;
}

/* 3.1.85: 不再猜"可见框"。
   518 视频逐帧量过: 展开态可见黑底 ≈405x197, 与 _SBSystemApertureContainerViewContentView
   的 407x224 基本重合(只差底部约 20 点投影/安全区)。
   3.1.82~84 一路用 371x100 / 371x160 兜底, 所以右边、下边总有空白 —— 用户看到"没显示全"。
   现在直接用 host.bounds(展开态扣掉底部 20 点), 由层自身 masksToBounds + 圆角收边。 */
static CGRect diZGDrawRect(UIView *host) {
    CGRect b = host.bounds;
    if (b.size.width < 20 || b.size.height < 12) return b;
    /* 3.2.55: 不再扣底部 20pt —— 实测展开态 host.bounds 就是可见胶囊范围,
       扣掉后粒子/背景只铺到上方, 底部会露出一截黑色(用户反馈"没显示完全")。
       现在直接铺满 host.bounds, 仍由 root 自身 masksToBounds + 圆角收边。 */
    CGFloat h = b.size.height;
    static CFTimeInterval lastF = 0;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - lastF > 2.0) {
        lastF = now;
        RLog(@"[星空385] 画布 host=%.0fx%.0f -> %.0fx%.0f (sub=%lu)",
             b.size.width, b.size.height, b.size.width, h, (unsigned long)host.subviews.count);
    }
    return CGRectMake(0, 0, b.size.width, h);
}

/* 容器: 尺寸精确等于绘制区域, 圆角按胶囊 */
static CALayer *diZGRootMake(NSString *nm, CGRect b) {
    CALayer *root = [CALayer layer];
    root.name = nm;
    root.bounds = CGRectMake(0, 0, MAX(1.0, b.size.width), MAX(1.0, b.size.height));
    root.position = CGPointMake(b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
    root.masksToBounds = YES;
    /* 3.1.84: 展开岛圆角约 44, 老版固定 30 会让星空四角"方"出去; 小岛仍是胶囊(h/2) */
    root.cornerRadius = MIN(b.size.height * 0.5, 44.0);
    return root;
}

/* 在 host 上构建款式 style(3..5); 已存在则只重排几何 */
static void diMeteorBuild(UIView *host, NSInteger style) {
    CALayer *hl = host.layer;
    CGRect b = diZGDrawRect(host);
    if (b.size.width < 20 || b.size.height < 12) return;
    NSString *nm = [NSString stringWithFormat:@"%@382_%ld", kDIMeteorName, (long)style];
    CALayer *root = nil;
    for (CALayer *sl in [hl.sublayers copy]) if ([sl.name isEqualToString:nm]) { root = sl; break; }

    if (root) {
        /* 已有: 绘制区域变了就原地重排(展开/收起/通知弹开都会走到这里) */
        BOOL need = fabs(root.bounds.size.width - b.size.width) > 0.5 ||
                    fabs(root.bounds.size.height - b.size.height) > 0.5 ||
                    fabs(root.position.x - (b.origin.x + b.size.width * 0.5)) > 0.5 ||
                    fabs(root.position.y - (b.origin.y + b.size.height * 0.5)) > 0.5;
        if (need) {
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            root.bounds = CGRectMake(0, 0, MAX(1.0, b.size.width), MAX(1.0, b.size.height));
            root.position = CGPointMake(b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
            root.cornerRadius = MIN(b.size.height * 0.5, 44.0);
            for (CALayer *sl in root.sublayers)
                if ([sl isKindOfClass:[DIZGGeoLayer class]]) diZGApplyGeo((DIZGGeoLayer *)sl, root.bounds);
            [CATransaction commit];
            RLog(@"[星空385] 几何刷新 style=%ld 画布=%.1f,%.1f %.1fx%.1f host=%.1fx%.1f",
                 (long)style, b.origin.x, b.origin.y, b.size.width, b.size.height, hl.bounds.size.width, hl.bounds.size.height);
        }
        return;
    }

    /* 清其它款 + 清旧版残留 */
    for (CALayer *sl in [hl.sublayers copy]) if (diIsZGLayer(sl)) [sl removeFromSuperlayer];
    CALayer *rt = diZGRootMake(nm, b);
    CGRect rb = rt.bounds;

    if (style == 3) {
        /* 星空闪烁: 柔光点铺满, 只做明暗闪烁(不缩), 闪完重生 */
        CAEmitterLayer *L = diZGLayer(rb, 2, 0.5f, 0.5f, 0, 1, 1, @"surface");
        NSMutableArray *cs = [NSMutableArray array];
        DIZGCellCfg q = {0,1,1,1,  16,3.5,1.5,  0,0,  0.16,0.10,0,  -0.55,1.0,  0,6.2832,  0,0,  0,0};
        [cs addObject:diZGCell(q)];
        q.r=0.75;q.g=0.85;q.b=1;   [cs addObject:diZGCell(q)];
        q.r=1;q.g=0.92;q.b=0.75;    [cs addObject:diZGCell(q)];
        q.r=0.85;q.g=1;q.b=0.95;    [cs addObject:diZGCell(q)];
        L.emitterCells = cs; [rt addSublayer:L];
    } else if (style == 4) {
        /* 萤火微光: 黄绿小光点, 四处飘忽, 明灭 */
        CAEmitterLayer *L = diZGLayer(rb, 2, 0.5f, 0.5f, 0, 1, 1, @"surface");
        NSMutableArray *cs = [NSMutableArray array];
        DIZGCellCfg q = {0,1,1,0.5,  16,4.5,2,  10,10,  0.18,0.10,0,  -0.45,1.0,  0,6.2832,  3,-2,  0,0};
        [cs addObject:diZGCell(q)];
        q.r=0.5;q.g=1;q.b=0.6; [cs addObject:diZGCell(q)];
        L.emitterCells = cs; [rt addSublayer:L];
    } else if (style == 5) {
        /* 光尘流动: 细小光粒左右两股横向流动, 低透明度 */
        CAEmitterLayer *L = diZGLayer(rb, 2, 0.5f, 0.5f, 0, 1, 1, @"surface");
        NSMutableArray *cs = [NSMutableArray array];
        DIZGCellCfg q = {0,1,0.95,0.85,  20,6,2,  30,12,  0.09,0.05,0,  -0.22,0.5,  0,0.35,  0,0,  0,0};
        [cs addObject:diZGCell(q)];
        q.r=0.8;q.g=0.9;q.b=1; q.lon=3.14159f; [cs addObject:diZGCell(q)];
        L.emitterCells = cs; [rt addSublayer:L];
    }

    [hl insertSublayer:rt atIndex:0];
    RLog(@"[星空385] 新建 style=%ld 画布=%.1f,%.1f %.1fx%.1f host=%.1fx%.1f sub=%lu",
         (long)style, b.origin.x, b.origin.y, b.size.width, b.size.height,
         hl.bounds.size.width, hl.bounds.size.height, (unsigned long)host.subviews.count);
}



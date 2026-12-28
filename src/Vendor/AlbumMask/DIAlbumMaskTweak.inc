/* ===== 专辑遮罩 + 岛旋转 + 波形 —— 原样摘自 DriftIsland 3.2.90 =====
   Tweak.mm 17328~18160（遮罩主体） + 19044~19095（类名/安装/hook）
   配套：DIAlbumMask.mm / DISpin* / DIWave* 原文件一起编。
   本文件内不做任何删改。
   ============================================================ */
static UIImage *diActivityLoadShape(void) {
    NSMutableArray<NSString *> *cands = [NSMutableArray array];
    /* 2.8.82: 第一优先 —— 自己容器里的那份(SpringBoard 直接写进来, 沙盒允许) */
    if (diMruSelfDir().length) [cands addObject:[diMruSelfDir() stringByAppendingPathComponent:@"mask.png"]];
    NSString *path = diMaskCurrentPathV2();
    if (path) [cands addObject:path];
    [cands addObject:[diMruCacheDir() stringByAppendingPathComponent:@"mask.png"]];
    [cands addObject:@"/var/jb/var/mobile/Library/Caches/com.abgg332.driftisland/mask.png"];
    for (NSString *p in cands) {
        UIImage *img = diMaskAlphaCached(p);
        if (img) {
            diMruReport([p isEqualToString:path ?: @""] ? @"shape.material" : @"shape.cache", p);
            return img;
        }
    }
    diMruFileLog([NSString stringWithFormat:@"素材各通道均不可读: %@", [cands componentsJoinedByString:@" | "]]);
    CFStringRef dom = CFSTR("com.abgg332.driftisland.mrumask");
    CFPreferencesAppSynchronize(dom);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("diMruMaskB64"), dom));
    if ([v isKindOfClass:NSString.class] && [v length]) {
        NSData *data = [[NSData alloc] initWithBase64EncodedString:v options:0];
        UIImage *raw = data.length ? [UIImage imageWithData:data] : nil;
        if (raw) {
            UIImage *shape = diShapeFromLuma(raw);
            if (shape) { diMruReport(@"shape.prefs", nil); return shape; }
        }
    }
    diMruReport(@"shape.none", nil);
    return nil;
}
/* 2.8.77: N95 同款上下文校验 —— 祖先 VC 必须是 MRUActivityNowPlayingViewController。
   所有私有访问器都先做 respondsToSelector/类存在性检查, 取不到就返回 NO
   (与 N95 一致: 严格匹配, 时序靠 layout/didMove 反复重入解决)。 */
static UIViewController *diActivityAncestorVC(UIView *view) {
    SEL vcSel = NSSelectorFromString(@"_viewControllerForAncestor");
    if (!vcSel || ![view respondsToSelector:vcSel]) return nil;
    @try {
        return ((UIViewController *(*)(id, SEL))objc_msgSend)(view, vcSel);
    } @catch (__unused NSException *e) { return nil; }
}
static BOOL diActivityInNowPlaying(UIView *view) {
    Class target = NSClassFromString(@"MRUActivityNowPlayingViewController");
    if (!target) return NO;
    UIViewController *vc = diActivityAncestorVC(view);
    return vc && [vc isKindOfClass:target];
}
/* 2.8.82: 取这张专辑视图正在显示的图 —— 优先 artworkImage, 再退 layer.contents */
static UIImage *diActivityArtworkImage(UIView *view) {
    SEL sel = NSSelectorFromString(@"artworkImage");
    if ([view respondsToSelector:sel]) {
        @try {
            id v = ((id (*)(id, SEL))objc_msgSend)(view, sel);
            if ([v isKindOfClass:UIImage.class]) return (UIImage *)v;
        } @catch (__unused NSException *e) {}
    }
    SEL lsel = NSSelectorFromString(@"artworkLayer");
    if ([view respondsToSelector:lsel]) {
        @try {
            id l = ((id (*)(id, SEL))objc_msgSend)(view, lsel);
            if ([l isKindOfClass:CALayer.class]) {
                id c = ((CALayer *)l).contents;
                if (c && CFGetTypeID((__bridge CFTypeRef)c) == CGImageGetTypeID())
                    return [UIImage imageWithCGImage:(__bridge CGImageRef)c];
            }
        } @catch (__unused NSException *e) {}
    }
    return nil;
}
/* ===== 2.9.36: iOS 17 专辑图变形修复(第三版) =====
   377/378 的日志实锤: `hit MRUActivityArtworkView {{0,0},{66,66}}` + `glass 创建
   bounds=66x66` —— 17 上无论收缩还是展开, 这个头像视图的 bounds 永远是 66x66,
   真正把它裁成小圆的是上面某一层容器, 而那一层既没有 clipsToBounds 也没有圆角,
   2.9.34/2.9.35 按"裁剪标志"去找, 一个都没找到(所以 可见区域 那行日志一次没打过)。
   这一版不再看标志, 直接把祖先链每一层的 bounds 换算进头像坐标系求交:
   收缩态自然收敛成那颗小圆所在的窗口(约 26x34), 展开态交出来还是 66x66, 不受影响。
   玻璃按这块窗口铺, 形状图按比例居中缩放(不再拉伸填满), 小圆就不会被压成椭圆。 */
/* 2.9.37: 16 上 2.9.33 的观感是对的, 17 才需要"可见窗口"这套。
   所有新逻辑都挂在这道闸门后面, 16 走原来的 bounds 路径, 一个像素都不改。 */
static BOOL diIsIOS17Up(void) {
    static int major = -1;
    if (major < 0) major = (int)NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
    return major >= 17;
}

static CGRect diAspectFitRect(CGSize src, CGRect box) {
    if (src.width <= 0.5 || src.height <= 0.5 || box.size.width <= 0.5 || box.size.height <= 0.5)
        return box;
    CGFloat k = MIN(box.size.width / src.width, box.size.height / src.height);
    CGFloat w = src.width * k, h = src.height * k;
    return CGRectMake(box.origin.x + (box.size.width - w) * 0.5,
                      box.origin.y + (box.size.height - h) * 0.5, w, h);
}

static CGRect diActivityVisibleRect(UIView *artwork, NSMutableString *diag) {
    if (!artwork) return CGRectZero;
    CGRect rect = artwork.bounds;
    UIView *v = artwork.superview;
    int guard = 0;
    while (v && guard++ < 12) {
        if (v == artwork.window) break;
        CGRect r = [artwork convertRect:v.bounds fromView:v];
        CGRect i = CGRectIntersection(rect, r);
        BOOL ok = !CGRectIsNull(i) && !CGRectIsEmpty(i)
                  && i.size.width > 2 && i.size.height > 2;
        BOOL shrunk = ok && (rect.size.width - i.size.width > 1.0 || rect.size.height - i.size.height > 1.0);
        if (diag) {
            [diag appendFormat:@"%@[%.0fx%.0f%@%@]", NSStringFromClass(v.class),
             v.bounds.size.width, v.bounds.size.height,
             (v.clipsToBounds || v.layer.masksToBounds) ? @"C" : @"",
             v.layer.mask ? @"M" : @""];
            if (shrunk) [diag appendFormat:@"→%.0fx%.0f", i.size.width, i.size.height];
            [diag appendString:@" "];
        }
        if (shrunk) rect = i;
        v = v.superview;
    }
    if (CGRectIsNull(rect) || rect.size.width < 4 || rect.size.height < 4) return artwork.bounds;
    return rect;
}

static void diActivityTeardown(UIView *artwork, DIActivityMaskState *state) {
    if (!state) return;
    [state.glass.layer removeAllAnimations];
    state.glassImage.maskView = nil;
    [state.glass removeFromSuperview];
    state.glass = nil; state.glassImage = nil; state.glassMask = nil;
    if (state.systemLayer) state.systemLayer.hidden = state.systemLayerHidden;
    state.systemLayer = nil;
    if (state.shadow) state.shadow.hidden = state.originalShadowHidden;
    /* 2.8.83: 按原值还原被我们藏起来的系统子视图 / mask / 圆角 */
    for (NSUInteger i = 0; i < state.hiddenViews.count; i++) {
        UIView *v = state.hiddenViews[i];
        NSNumber *h = (i < state.hiddenStates.count) ? state.hiddenStates[i] : nil;
        if (h) v.hidden = h.boolValue;
    }
    state.hiddenViews = nil; state.hiddenStates = nil;
    if (state.maskSaved) {
        artwork.maskView = state.savedMaskView;
        artwork.layer.mask = state.savedLayerMask;
        artwork.clipsToBounds = state.savedClips;
        artwork.layer.cornerRadius = state.savedCorner;
        state.maskSaved = NO;
        state.savedMaskView = nil; state.savedLayerMask = nil;
    }
    if (artwork.maskView == state.mask) artwork.maskView = state.originalMask;
    objc_setAssociatedObject(artwork, &kDIActivityMaskState, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
/* 2.8.83: 藏掉系统那张专辑的一切可见载体。
   顺序要点:
     ① 子视图: 除了我们自己的 glass, 全部 hidden —— 系统原图 UIImageView/packageView
        都属于这一类。日志里 `artworkLayer` 取不到, 只有这条路是可靠的;
     ② maskView / layer.mask: 系统(或旧版残留)的形状蒙版全部摘掉,
        它就是 329 反馈里"下面那个多余的蒙版";
     ③ 圆角 + clipsToBounds: 系统给头像加了圆角裁剪, 不摘掉的话我们旋转的
        玻璃在 45° 时会被这个方框切掉四个角, 看起来像"底下还有一层遮罩"。 */
static void diActivityHideSystem(UIView *artwork, DIActivityMaskState *state) {
    if (!state) return;
    if (!state.hiddenViews) {
        state.hiddenViews = [NSMutableArray array];
        state.hiddenStates = [NSMutableArray array];
    }
    for (UIView *sub in artwork.subviews) {
        if (sub == state.glass) continue;
        if ([state.hiddenViews containsObject:sub]) continue;
        [state.hiddenViews addObject:sub];
        [state.hiddenStates addObject:@(sub.hidden)];
        sub.hidden = YES;
    }
    if (!state.maskSaved) {
        state.maskSaved = YES;
        state.savedMaskView = artwork.maskView;
        state.savedLayerMask = artwork.layer.mask;
        state.savedClips = artwork.clipsToBounds;
        state.savedCorner = artwork.layer.cornerRadius;
    }
    if (artwork.maskView) artwork.maskView = nil;
    if (artwork.layer.mask) artwork.layer.mask = nil;
    if (artwork.clipsToBounds) artwork.clipsToBounds = NO;
    if (artwork.layer.cornerRadius != 0) artwork.layer.cornerRadius = 0;
}
/* 2.8.86: MRU 自己记的形态标志 —— 头像 66pt 即展开 */
static BOOL gDIMruExpandedFlag;
static CGSize gDIMruLastBox;
/* 2.8.86: 把展开/小岛状态回传给 SpringBoard(见 diMruSaysExpanded)。
   判据 = 头像本身的边长: 小岛 22~26pt, 展开 66pt。用 MIN(宽,高)>=38
   避开两侧配件(45x22)和过渡帧。最多 0.8s 写一次, 内容没变不写。 */
static void diMruWriteExpandState(BOOL expanded, CGSize box) {
    static BOOL lastE; static int lastW = -1, lastH = -1; static CFAbsoluteTime lastT;
    gDIMruExpandedFlag = expanded;   /* 文字调整也用它判形态, 比 root 尺寸可靠 */
    if (box.width > 0) gDIMruLastBox = box;
    int w = (int)lround(box.width), h = (int)lround(box.height);
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - lastT < 0.8 && expanded == lastE && w == lastW && h == lastH) return;
    lastT = now; lastE = expanded; lastW = w; lastH = h;
    NSString *dir = diMruSelfDir();
    if (!dir.length) return;
    NSDictionary *d = @{@"expanded": @(expanded), @"w": @(w), @"h": @(h),
                        @"t": @(now), @"v": DI_BUILD_VER};
    @try { [d writeToFile:[dir stringByAppendingPathComponent:@"state.plist"] atomically:YES]; }
    @catch (__unused NSException *e) {}
}
/* ===== 3.0.88: 回传展开态要**先问 SpringBoard** =====
   MRU 里常年躺着两颗头像(小岛 23、展开页 66), 展开页没显示时那颗 66 照样会被
   layout —— 以前它每次 apply 都往 state.plist 写 expanded=1, SpringBoard 读到就
   "遮罩退出: MRU 报展开态", 把小岛玻璃整棵收掉露出系统蒙版; 过一会儿 23 那颗
   又写 0, 玻璃再挂回来。494 日志里"展开一次之后小岛反复冒蒙版"、粒子"一阵一阵"
   都是这条链(它同时把 MRU 侧的 playing 判据也带偏了)。
   现在以 diMruFormFromIsland() 播报的宿主尺寸为准: 1=小岛 → 写 0;
   0=展开 / -1=过渡 → 写 1; 没有播报(-2)才退回头像尺寸兜底(老行为)。
   这样那颗 66 残影再也不能替小岛"抢话"。 */
static void diMruWriteExpandSmart(int formNow, BOOL collapsed, CGSize box) {
    BOOL exp;
    if (formNow == 1) exp = NO;
    else if (formNow == 0 || formNow == -1) exp = YES;
    else exp = !collapsed;
    diMruWriteExpandState(exp, box);
}
/* ===== 2.9.38: 17 上"现在是不是收缩态" =====
   377~379 实锤: iOS17 的 MRUActivityArtworkView 恒 66x66, 收缩态也是这样, 所以
   按 bounds 判形态永远是"展开" → 收缩态也铺 66pt 玻璃 + 告诉 SpringBoard"展开",
   小岛那边于是整棵退场, 只剩这块错的玻璃 → 用户看到的"变形"。
   形态以 SpringBoard 写的 island.plist 为准(宿主真实尺寸: 小岛 ~189x37 / 展开 407x202),
   文件 3 秒没更新(或没写过)才退回祖先链尺寸兜底。 */
static BOOL diMruIslandCompact(UIView *artwork) {
    static CGSize sSize; static BOOL sHave; static CFAbsoluteTime sAt, sChecked;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - sChecked > 0.5) {
        sChecked = now;
        NSString *dir = diMruSelfDir();
        NSDictionary *d = dir.length
            ? [NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"island.plist"]]
            : nil;
        if ([d isKindOfClass:NSDictionary.class]) {
            CGFloat w = [d[@"w"] doubleValue], h = [d[@"h"] doubleValue];
            if (w > 1.0 && h > 1.0) { sSize = CGSizeMake(w, h); sHave = YES; sAt = now; }
        }
    }
    if (sHave && now - sAt < 6.0)
        return (sSize.height < 70.0 || sSize.width < 240.0);
    /* 兜底: 祖先链上先碰到"明显小于展开宿主"的容器 → 收缩态 */
    for (UIView *v = artwork.superview; v && v != artwork.window; v = v.superview) {
        CGSize sz = v.bounds.size;
        if (sz.height >= 120.0 && sz.width >= 240.0) return NO;
        if (sz.height > 0.0 && sz.height < 55.0) return YES;
    }
    return NO;
}

/* ===== 2.9.54: 形态以 SpringBoard 播报的宿主尺寸为准(所有版本通用) =====
   返回 1=小岛 0=展开 -1=过渡帧(文件新鲜但尺寸卡在形态中间) -2=没拿到/已过期。
   386 日志(iOS 16, 宿主 185x52)里 MRU 只看得到 23x23 的头像, 却把"展开"写回给
   SpringBoard, 小岛玻璃刚画上就被整棵收掉。宿主真实尺寸只有 SpringBoard 知道,
   它每 2 秒写一次 island.plist, 3 秒内有效就采信。 */
static CGFloat gDIFormW = 0, gDIFormH = 0;   /* 2.9.67: 播报的宿主尺寸(过渡帧判向用) */
/* 2.9.70: 上一次的播报尺寸 —— 用来判"这一拍是在缩小", 收缩途中立刻让位 */
static CGFloat gDIFormPW = 0, gDIFormPH = 0;
static int gDIFormSB = 0;                    /* 2.9.68: SpringBoard 是否正画着小岛玻璃 */
static int diMruFormFromIsland(void) {
    static int cForm = -2; static CFAbsoluteTime cChecked;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    /* 2.9.64: 读盘缓存 0.5 → 0.15 秒 —— 395: 展开第一帧可能还读到 0.5 秒前的
       "收缩", 白白拆一次玻璃("偶尔先方再圆"的残党)。
       2.9.65: 0.1 秒 —— 播报端过渡帧已经放到 16Hz, 这里跟上。
       2.9.68: 0.05 秒 —— sb 交接标志(SpringBoard 是否还画着)一变就要立刻看到,
       否则展开起手的 0.2 秒窗口会被读盘延迟吃掉。 */
    if (now - cChecked < 0.05) return cForm;
    cChecked = now;
    NSString *dir = diMruSelfDir();
    NSDictionary *d = dir.length
        ? [NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"island.plist"]]
        : nil;
    if (![d isKindOfClass:NSDictionary.class]) { cForm = -2; gDIFormW = gDIFormH = 0; gDIFormSB = 0; return cForm; }
    double t = [d[@"t"] doubleValue];
    CGFloat w = [d[@"w"] doubleValue], h = [d[@"h"] doubleValue];
    if (w < 1.0 || h < 1.0 || fabs(now - t) > 3.0) { cForm = -2; gDIFormW = gDIFormH = 0; gDIFormSB = 0; return cForm; }
    gDIFormPW = gDIFormW; gDIFormPH = gDIFormH;
    gDIFormW = w; gDIFormH = h;
    gDIFormSB = [d[@"sb"] intValue] ? 1 : 0;
    /* ===== 2.9.62: 认播报的形态位, 不再按 w/h 反推 =====
       393 日志实锤: 展开动画中间帧(227x44 之类)按 w/h 反推会被判成"小岛",
       展开确认期被清零 → 玻璃要等动画结束再 +1.2 秒才铺(用户: "展开先显示
       一下方形的, 一会才显示圆的")。播报端本来就写了 mini/expand 两位:
       展开动画中间帧两位都是 0 → 返回 -1(未知), 不清确认期也不确认。
       2.9.65: 再细分一层 —— -2=文件缺失/过期(真没信号), -1=文件是新鲜的、
       但尺寸正好卡在形态中间(展开/收起的动画帧)。两种情况在 MRU 侧处理不同:
       过渡帧要"保留现有玻璃", 没信号才按"拆掉"处理。 */
    int mini = [d[@"mini"] intValue], exp = [d[@"expand"] intValue];
    if (exp == 1 && (h >= 70.0 && w >= 240.0)) { cForm = 0; return cForm; }
    if (mini == 1 && (h < 70.0 || w < 240.0))  { cForm = 1; return cForm; }
    cForm = -1;
    return cForm;
}

/* ===== 2.9.56: 17 收缩态的"活证据" —— 那颗 23x23 的小头像 =====
   388 日志实锤: 岛收起后 MRU 里同时躺着两颗头像 ——
     · MRUActivityAccessoryView[22x22] → MRUActivityNowPlayingView[189x37] → 头像 23x23
     · MRUActivityAccessoryView[66x66] → MRUActivityNowPlayingView[407x198] → 头像 66x66
   后一颗是展开态的残留(离屏), 但系统仍会 layout 它, 我们的扫描器每秒也重新接管一次,
   它会一直申请 66pt 玻璃。展开态只有 66 那颗、没有 23 那颗, 所以"23 那颗在不在"
   是比跨进程文件更硬的形态证据(文件会被多块岛容器反复改写)。 */
static BOOL diMruCompactSiblingExists(UIView *artwork) {
    if (!gDIActivityArtworks) return NO;
    for (UIView *v in gDIActivityArtworks.allObjects) {
        if (v == artwork || ![v isKindOfClass:UIView.class]) continue;
        if (!v.window || v.hidden || v.alpha < 0.05) continue;
        CGSize s = v.bounds.size;
        CGFloat side = MIN(s.width, s.height);
        if (side < 8.0 || side > 30.0) continue;
        BOOL sawHost = NO, hostCompact = NO;
        for (UIView *a = v.superview; a && a != v.window; a = a.superview) {
            if ([NSStringFromClass(a.class) containsString:@"NowPlaying"]) {
                sawHost = YES;
                hostCompact = (a.bounds.size.height < 70.0);
                break;
            }
        }
        /* 找不到 NowPlaying 宿主时也认(头像自己 ≤30 就是收缩那颗) */
        if (!sawHost || hostCompact) return YES;
    }
    return NO;
}
/* ===== 2.9.59: 撤掉 2.9.58 的"现场收缩宿主"判据 =====

   391 日志实锤: 真展开时那块 189x37 收缩宿主并没有被系统撤掉, 判据在展开态也成立,
   于是 66 的展开玻璃被夹成 23 —— 用户: "你怎么把展开的缩小了"。
   而且"文件说展开"和"现场有收缩宿主"在真展开与切歌瞬间两个场景下信号完全相同,
   靠这两个信号永远分不开。唯一稳定的差异是时间: 真展开会一直持续, 切歌瞬间
   island.plist 只被残留容器写成"展开" 1~2 秒(390 日志)。所以改用"展开确认期"。 */

/* 2.9.58: 2.9.56 的 diMruTearDownBigArtworks 已删除 —— 收缩态的大残留头像不再靠
   "拆"来消灭, 而是就地按 23pt 画(见 diActivityApply 里的 box 夹取), 拆了又重画只会闪。 */

/* 2.8.82: 自绘玻璃 —— 图 + 同一张遮罩 + 同速旋转, 系统那张层只藏起来。
   这是小岛 2.8.13 起一直在用、已验证有效的那套观感, 这里在 MediaRemoteUI 内复刻。 */
/* ===== 2.9.74: 宿主(NowPlaying 容器)当前高度 =====
   展开态宿主恒 ≥190 高, 小岛态 ≤45 高; 中间 48~172 只出现在"小岛↔展开"的
   动画途中, 过渡区的淡入淡出全部按这个高度算系数。 */
static CGFloat diActivityHostHeight(UIView *artwork) {
    for (UIView *a = artwork.superview; a && a != artwork.window; a = a.superview) {
        if ([NSStringFromClass(a.class) containsString:@"NowPlaying"]) {
            CALayer *pl = a.layer.presentationLayer;
            return pl ? pl.bounds.size.height : a.bounds.size.height;
        }
    }
    return 0;
}
static void diActivityApply(UIView *artwork) {
    @try { diW17BgEnsure(); } @catch (__unused NSException *e) {}
    if (!NSThread.isMainThread || ![artwork isKindOfClass:UIView.class]) return;
    DIActivityMaskState *state = objc_getAssociatedObject(artwork, &kDIActivityMaskState);
    BOOL sized = artwork.bounds.size.width > 20 && artwork.bounds.size.height > 20;
    BOOL ios17 = diIsIOS17Up();
    /* ===== 2.9.48: 17 上小岛态 MRU 一律不参与 —— 用头像自身尺寸做硬判据 =====
       383 日志实锤: 小岛态 MRUActivityArtworkView 是 23x23(noart 行), 展开态才是 66x66。
       2.9.38 起靠 island.plist 判形态, 但它 6 秒没更新就退回祖先链兜底; 而祖先链里
       永远挂着那块 407x200 的离屏 NowPlayingView → 兜底判成"展开" → 在小岛左侧铺一块
       66pt 玻璃, 被岛体裁成一牙 = 用户看到的横向拉伸模糊图(视频 008/016/033 帧)。
       这里补一条不依赖跨进程文件的物理判据: 头像短边 <36pt 就是收缩态, MRU 立即让位。
       展开态头像恒 66x66, 不受影响。 */
    CGFloat artSide = MIN(artwork.bounds.size.width, artwork.bounds.size.height);
    /* 2.9.55: 形态只用 17 —— 16 走 2.9.48 原路(按宽高 38 判), 一行不改。
       2.9.56: 17 的形态判据改成"只认收缩, 不让文件否认收缩":
         · 头像自己 ≤30pt            → 收缩(这颗就是收缩态显示的那颗);
         · 同窗口里有收缩态小头像存活 → 收缩(见 diMruCompactSiblingExists);
         · island.plist 说收缩       → 收缩。
       以前是 island.plist 优先(-1/0/1 三态), 但 388 日志实锤 SB 侧多块岛容器
       (189x37 / 407x198 / 132x41)各自 layout 各自写盘, 同一秒内反复翻面, MRU 读到
       "展开"就按 66pt 铺玻璃, 读到"收缩"又拆 —— 于是岛收起后大字幕一直闪/留一块
       大玻璃(用户: "缩回去就回不去, 显示比较大")。文件只在"确认收缩"这一个方向上
       采信, 不再用它否决收缩。 */
    /* 3.0.88: 形态播报 16 也要读 —— 16 上回传展开态同样要先问 SpringBoard,
       否则展开页那颗 66 残影会一直替小岛写 expanded=1(见 diMruWriteExpandSmart)。 */
    int formNow = diMruFormFromIsland();
    BOOL smallArt = (artSide <= 30.0);
    /* 2.9.59: 文件明确说展开时, "小头像在不在"不可采信(391: 展开前后 23 那颗仍在
       列表里), 否则展开态的 66 会被 sibling 判成收缩拆掉。 */
    BOOL sibling = (ios17 && !smallArt && formNow != 0) ? diMruCompactSiblingExists(artwork) : NO;
    /* ===== 2.9.70: 过渡帧先判方向, 再决定让不让位 =====
       展开只会变大, 收缩只会变小 —— 用"播报尺寸相对上一拍的变化"判向,
       比任何形态阈值都稳(小岛自己弹一下只有几个点, 不会误判)。 */
    BOOL growingForm = (gDIFormPW > 1.0 && gDIFormPH > 1.0 && gDIFormW > 1.0
                        && (gDIFormW - gDIFormPW > 24.0 || gDIFormH - gDIFormPH > 12.0));
    BOOL shrinkingForm = (gDIFormPW > 1.0 && gDIFormPH > 1.0 && gDIFormW > 1.0
                          && (gDIFormPW - gDIFormW > 24.0 || gDIFormPH - gDIFormH > 12.0));
    BOOL compact = ios17 && (smallArt || sibling || (formNow == 1 && !growingForm)
                             || (formNow < 0 && diMruIslandCompact(artwork)));
    /* ===== 2.9.66: 播报停摆 + 现场收缩 → 按收缩处理(修"暂停专辑变大") =====
       397 日志实锤: 暂停后 SpringBoard 的形态播报停摆(音乐岛结构判定断开,
       没人再写 island.plist), 文件停在最后一次的"展开"; MRU 于是继续按
       66x66 铺大玻璃, 而宿主早就缩回 189x37 —— 用户视频里小岛里嵌了一颗
       66pt 的专辑("暂停专辑变大")。
       现场证据比跨进程文件硬: 头像最近的 NowPlaying 宿主高度 <120 就是小岛
       (展开态恒 407x201)。真展开不会误伤 —— 只有"文件说展开、现场却说小岛"
       这种自相矛盾的情况才改判。 */
    if (ios17 && !smallArt && formNow == 0 && !growingForm) {
        for (UIView *a = artwork.superview; a && a != artwork.window; a = a.superview) {
            if ([NSStringFromClass(a.class) containsString:@"NowPlaying"]) {
                if (a.bounds.size.height > 0.5 && a.bounds.size.height < 120.0) compact = YES;
                break;
            }
        }
    }
    /* ===== 2.9.67: 过渡帧按"播报的宿主尺寸"判方向 =====
       398 日志实锤: 切歌/暂停那一瞬小岛会弹一下(209x40 → 219x45), 播报两位都是 0
       → formNow=-1; 2.9.65 为了修"展开时专辑先很小再变大", 把 -1 一律当成
       "展开动画中" → 按头像自身 66x66 铺玻璃。结果这块 45pt 高的小岛里被塞进
       一颗 66pt 的专辑 —— 用户三次反馈的"暂停专辑变大"。
       真展开在播报里是能看出尺寸的: 文件带着宿主 w/h。过渡帧里只要 w<240 或
       h<70, 岛还停在"小岛尺寸"上, 这颗 66 就不该铺 —— 按收缩处理, 交回小岛那颗
       23 头像 / SpringBoard 玻璃。只有宿主真的长到 ≥240x70(正在变大)才继续保留 66,
       2.9.65 修的"先小后大"不受影响。 */
    /* ===== 2.9.70: 过渡帧按方向决定让不让位 ===== */
    if (ios17 && !smallArt && formNow == -1 && gDIFormW > 1 && gDIFormH > 1
        && gDIFormW < 320.0 && gDIFormH < 90.0 && !growingForm) {
        /* 2.9.70: 240x70 → 320x90。400 日志里收缩中间帧是 268x60, 落在旧阈值外面
           → 66 大玻璃被 keepBig 留住 1.2 秒, 而它挂在展开态那颗残留头像上,
           位置在屏幕中间 —— 用户看到"小岛专辑从其他地方显示一下再回正常"。
           反过来, 正在变大(growingForm)时绝不能让位: 第一次展开时 SpringBoard
           的掩码可能还没加载(maskOn=0, gate 恒 0), 这边一让位就两边都没画,
           露出的就是系统那颗小专辑 —— 用户反复说的"第一次展开显示小专辑"。 */
        compact = YES;
    }
    /* ===== 2.9.68: 与 SpringBoard 的"谁在画"交接 —— 彻底分离, 互不干扰 =====
       399 日志 + 视频实锤: 展开起手那一刻**两边同时放手**——
         · SpringBoard 按小岛尺寸判, 宿主一到 213 宽就撤掉自己的玻璃;
         · MRU 这边播报还写着"小岛/过渡", 2.9.67 的规则把 66 判成收缩拆掉。
       于是 0.1~0.3 秒岛上什么都没有, 露出系统那颗很小的原生专辑, 等宿主长到
       240x70 才重铺 66 —— 用户: "展开又还是会触发小专辑然后变大 / 底闪一下"。
       现在用播报里的 sb 位(SpringBoard 当前是否正画着这块岛的玻璃)来分工:
         · sb=1 → 小岛归 SpringBoard, MRU 的 66 一律让位(不会叠出"变大");
         · sb=0 → SpringBoard 放手了, MRU 必须接手 —— 这时不再因为"宿主还小"
           就拆 66, 只有播报明确说"还停在 189x37 这种小岛原尺寸"才让位。 */
    static CFAbsoluteTime sNoSBSince = 0;
    static CFAbsoluteTime sMiniSince = 0;
    BOOL keepBig = NO;
    /* 2.9.69: 去掉 formNow>=-1 的限制 —— 399 里"展开先空白一下"最容易出现在
       播报还没写过的时刻(刚注销/刚重开屏), 那时 formNow=-2, 2.9.68 的交接逻辑
       整段被跳过, 66 照样被老规则拆掉。现在没播报也照样听 sb 的。 */
    if (ios17 && !smallArt) {
        if (gDIFormSB) {
            sNoSBSince = 0; sMiniSince = 0;
            if (formNow != 0) compact = YES;   /* SpringBoard 在画 → MRU 让位 */
        } else if (formNow != 0) {
            CGFloat fw = gDIFormW, fh = gDIFormH;
            BOOL stillMini = (formNow == 1 && fw > 1 && fh > 1 && fw < 200.0 && fh < 45.0);
            CFAbsoluteTime t68 = CFAbsoluteTimeGetCurrent();
            if (stillMini) {
                /* 2.9.72: 播报已经确认"还停在小岛原尺寸"就不再留 66 —— 只有还在
                   变大(展开起手)的 0.35 秒给一点宽限。旧版给满 1 秒, 暂停那一瞬
                   sb=0 时那颗 66 会在 37pt 的小岛里挂一整秒(用户: 暂停专辑那么大)。 */
                if (!sMiniSince) sMiniSince = t68;
                sNoSBSince = 0;
                if (growingForm && t68 - sMiniSince < 0.35) {
                    keepBig = YES;
                } else {
                    compact = YES;             /* 真还停在小岛原尺寸: 让位 */
                }
            } else {
                sMiniSince = 0;
                if (!sNoSBSince) sNoSBSince = t68;
                /* 兜底: 播报一直说 sb=0 却 1.2 秒都没有展开尺寸 → 别把 66 永挂 */
                keepBig = (t68 - sNoSBSince < 1.2);
            }
        } else { sNoSBSince = 0; sMiniSince = 0; }
    } else { sNoSBSince = 0; sMiniSince = 0; }
    if (keepBig) compact = NO;
    /* ===== 2.9.70: 收缩途中的"让位硬判据" =====
       400 日志实锤: 展开→小岛这段播报按 268x60 → 231x52 → 189x37 递减,
       而 2.9.69 的交接逻辑在 sb=0 时会给 66 最多 1.2 秒宽限, 这颗 66 挂在
       展开态残留头像上、位置在屏幕中间 —— 用户看到的就是"返回小岛时专辑
       先从别的地方显示, 过一下才回到正常位置"。
       判据: 播报尺寸比上一拍明显变小(宽 -24 或 高 -12) 且不是"确认展开" →
       立刻按收缩处理, 不让 keepBig 保留大玻璃。展开动画只会变大, 不会误伤。 */
    if (ios17 && !smallArt && formNow != 0 && shrinkingForm) {
        compact = YES;
        keepBig = NO;
    }
    /* ===== 2.9.71: 过渡途中"这颗大头像就是岛上正在显示的那颗" —— 一律不拆 =====
       401 日志 + 视频实锤(20:53:50 展开 / 20:53:10 收回):
         · 播报停在过渡帧(-1), 宿主只有 158x56 / 132x41(小岛尺寸);
         · MRU 里却有一颗 66x66 的大头像贴在展开位 {{21.67,24},{66,66}};
         · 2.9.70 的"过渡帧按宿主尺寸让位"把它判成收缩 → 拆玻璃。
       拆掉玻璃时系统那几层又被我们藏着, 岛上直接变全黑, 两秒后才重建 ——
       用户看到的"展开从小一下变大""收回小岛专辑偏一下才正常"就是这个空洞。
       现在: 只要是 66 的大头像、又没有可见的小头像(sibling=0), 它就是岛上
       正在显示的那颗, 让它跟着岛体动画走 —— 不拆、不重铺、不换尺寸。
       上限 0.9 秒: 真正的"展开态残留 66"最多多留 0.9 秒, 之后回到原来的规则。 */
    BOOL holdBig74 = NO;
    {
        static CFAbsoluteTime sHoldBigT = 0;
        static __weak UIView *sHoldBigV = nil;
        /* 2.9.72: 只在"播报缺失/过期/过渡帧"(formNow<0)时挂住。formNow==1(取消
           确认停在小岛)时绝不挂 —— 那会在暂停(小岛 189x37)里留一颗 66 的专辑。 */
        BOOL holdBig = (ios17 && compact && !smallArt && !sibling && artSide >= 56.0
                        && formNow < 0);
        if (holdBig) {
            if (sHoldBigV != artwork) { sHoldBigV = artwork; sHoldBigT = CFAbsoluteTimeGetCurrent(); }
            if (CFAbsoluteTimeGetCurrent() - sHoldBigT > 0.9) holdBig = NO;
        } else { sHoldBigV = nil; sHoldBigT = 0; }
        holdBig74 = holdBig;
        if (holdBig) { compact = NO; keepBig = YES; }
    }
    BOOL expConfirmed = (formNow == 0);
    /* ===== 2.9.74: 半途区(小岛 ↔ 展开) —— 只让"一颗圆"淡入淡出 =====
       404 反馈三连: "切回小岛多了一个图层""展开大岛有个小专辑环绕转圈"
       "那个多出来的蒙版又显示出来了"。逐帧看下来都是同一条:
       这段 0.2~0.4 秒里两边的玻璃各画各的 ——
         · 展开: 小岛容器的玻璃不跟着系统淡出, 停在原地转圈(旋转开着);
         · 收回: 66 那颗玻璃被"先别拆"留住, 岛已经缩成小胶囊, 它还挂在里面。
       现在按宿主高度算一个 0→1 的系数: 宿主还在小岛尺寸时圆不可见, 长到展开尺寸
       才完全显现; 收回时反过来。整段不拆、不还原系统层(还原出来的就是那块
       "多出来的蒙版"), 也就不存在"从别处飞过来"。 */
    CGFloat hostH74 = ios17 ? diActivityHostHeight(artwork) : 0;
    BOOL mid74 = (ios17 && !smallArt && hostH74 > 48.0 && hostH74 < 172.0);
    BOOL grow74 = NO;
    {
        static CGFloat sPrevH74 = 0;
        if (mid74) grow74 = (sPrevH74 > 1.0 && hostH74 > sPrevH74 + 4.0);
        sPrevH74 = hostH74;
    }
    /* 小岛那颗(23)也要跟着交班: 宿主在过渡区时它的 alpha 从 1 降到 0 ——
       两颗圆交错淡入淡出, 就不会出现"大岛里还挂着一颗小的在转"。 */
    BOOL midZone74 = (ios17 && hostH74 > 48.0 && hostH74 < 172.0);
    if (mid74) {
        compact = !grow74;      /* 变大半途当展开(写 YES, SB 闭嘴), 变小半途当收缩 */
        keepBig = grow74;
    }
    /* 2.9.74.1: "先别拆"(holdBig)只允许在**展开方向**报展开 —— 它本来就是为了
       展开起手别两边同时放手。收回方向(播报在缩小 / 宿主没在长)时, 这颗 66 只是
       淡出中的残影, 不能继续把 expanded 续成 YES: 408 日志实锤收回后 SB 侧还在
       "MRU 已确认展开 → 立即让位"整整 0.9 秒, 小岛玻璃被压着不画, 画面上就是
       MRU 那颗 23 顶上来再交回 SB —— 用户看到的"收回卡一下、专辑偏一下"。 */
    BOOL expWrite74 = sized && !compact && (expConfirmed || artSide >= 56.0);
    if (holdBig74 && !grow74 && shrinkingForm) expWrite74 = NO;
    else if (holdBig74 && !grow74 && !expConfirmed && hostH74 > 0.5 && hostH74 < 100.0) expWrite74 = NO;
    if (ios17)
        /* 2.9.60: 只有"确认过的展开"才向 SB 报展开 —— 切歌瞬间 66 残留被判
           非收缩但还没过确认期, 这时若报 YES, SB 16 侧刚恢复的小岛玻璃会被
           退场 + 1.5 秒迟滞压住(表现为切歌没遮罩)。17 侧已不读这个标志。 */
        diMruWriteExpandState(expWrite74, artwork.bounds.size);
    else
        /* 3.0.88: 16 也走 "先问 SpringBoard" 那条, 判据仍是老的 "边长 >=38 算展开" */
        diMruWriteExpandSmart(formNow,
                              !(artwork.bounds.size.width >= 38.0 && artwork.bounds.size.height >= 38.0),
                              artwork.bounds.size);
    /* 2.8.78: 判定过程必须可观测 —— 否则"没遮上"到底是没注入、没素材、还是
       上下文校验挡掉, 全靠猜(325 日志已经吃过这个亏)。
       2.8.79: 上下文校验保留退让档(类不存在时放行并把真实祖先打出来)。 */
    BOOL ctx = NO;
    if (gDIActivityEnabled && gDIActivityShape && sized) {
        BOOL strictExists = (NSClassFromString(@"MRUActivityNowPlayingViewController") != nil);
        if (strictExists) {
            ctx = diActivityInNowPlaying(artwork);
        } else {
            UIViewController *vc = diActivityAncestorVC(artwork);
            NSString *cn = vc ? NSStringFromClass(vc.class) : @"";
            ctx = (cn.length == 0) || [cn containsString:@"NowPlaying"] || [cn containsString:@"Activity"];
        }
    }
    BOOL want = gDIActivityEnabled && gDIActivityShape && sized && ctx;
    UIImage *art = (want || state) ? diActivityArtworkImage(artwork) : nil;
    if (want && !art && !state.lastArt) {
        diMruReport(@"noart", [NSString stringWithFormat:@"%@ %@",
            NSStringFromClass(artwork.class), NSStringFromCGRect(artwork.bounds)]);
        diMruPostPayload(@"noart", NSStringFromClass(artwork.class));
        want = NO;
    }
    if (!want) { diActivityTeardown(artwork, state); return; }

    /* ===== 2.9.55: 17 收缩态里有两颗头像, 按尺寸分开处理 =====
       387 日志实锤(17, 宿主 189x37):
         · 11:02:47	MRUActivityAccessoryView[22x22] → artwork 23x23  ← 小岛真正显示的那颗
         · 11:02:49	MRUActivityAccessoryView[66x66] → artwork 66x66  ← 展开态那颗
       岛收回后, 展开那颗(66x66)还会被 layout 到, 玻璃跟着铺 66pt —— 这就是用户说的
       "切换下一首放大就回不去了"。所以: 小岛态只给 23 那颗画, 大的立刻拆掉。
       16 完全不进这条分支(compact 恒 false)。 */
    if (compact) {
        diMruWriteExpandState(NO, artwork.bounds.size);   /* 别让旧 YES 续期 */
        if (!smallArt) {
            /* ===== 2.9.74: 收缩半途 —— 让这颗圆跟着缩、跟着淡 =====
               2.9.73 的"先别拆"是把它整颗 66 留在原地(用户: "多了一个图层/蒙版");
               直接拆又会还原系统层(那块按展开尺寸摆, "大的在下面")。
               现在折中: 不拆、不还原, 只按宿主高度把 alpha 从 1 淡到 0,
               岛缩到小胶囊时这颗大玻璃已经看不见了, 剩下的交给小岛那颗。 */
            if (state && state.glass && ios17 && (mid74 || state.wasMid)) {
                CGFloat t = 0.0;
                if (mid74) t = (hostH74 - 48.0) / (172.0 - 48.0);
                t = MIN(MAX(t, 0.0), 1.0);
                if (fabs(state.glass.alpha - t) > 0.02) state.glass.alpha = t;
                if (state.systemLayer && !state.systemLayer.hidden) state.systemLayer.hidden = YES;
                if (state.shadow && !state.shadow.hidden) state.shadow.hidden = YES;
                if (mid74) state.wasMid = YES;
                return;      /* 不拆、不还原 —— 一还原就是那块"多出来的蒙版" */
            }
            /* 2.9.59: 回到"拆掉"(2.9.58 的"就地画 23"会错位 —— 391 日志
               可见={{21.5,21.5},{23,23}}, 那是 66 残留框的居中点, 不是原生专辑位置)。
               小岛的遮罩由那颗 23 头像负责, 这颗大头像没有确认过的展开证据就还原。 */
            if (state) diActivityTeardown(artwork, state);
            static CFAbsoluteTime sBig17T;
            if (CFAbsoluteTimeGetCurrent() - sBig17T > 5.0) {
                sBig17T = CFAbsoluteTimeGetCurrent();
                CGRect inWin = artwork.window
                    ? [artwork convertRect:artwork.bounds toView:artwork.window] : CGRectZero;
                diMruFileLog([NSString stringWithFormat:
                              @"小岛态: 拆掉展开残留的大头像 头像 %.0fx%.0f 屏幕%@ (文件=%d 小头像=%d)",
                              artwork.bounds.size.width, artwork.bounds.size.height,
                              NSStringFromCGRect(inWin), formNow, (int)sibling]);
            }
            return;
        }
        /* 2.9.58: 不再"拆别人的大玻璃" —— 那颗 66 现在也按 23 画, 拆了又会被重画,
           只会造成一帧闪烁。各自按小岛尺寸画即可。 */
        static CFAbsoluteTime sCmp17T; static CGSize sCmp17Sz;
        if (CFAbsoluteTimeGetCurrent() - sCmp17T > 8.0 || !CGSizeEqualToSize(sCmp17Sz, artwork.bounds.size)) {
            sCmp17T = CFAbsoluteTimeGetCurrent(); sCmp17Sz = artwork.bounds.size;
            diMruFileLog([NSString stringWithFormat:
                          @"小岛态: 给可见头像铺玻璃 头像 %.0fx%.0f (宿主判据=%d)",
                          artwork.bounds.size.width, artwork.bounds.size.height, formNow]);
        }
    }

    /* 2.9.63: 这条分支现在只在"播报缺失/过期"(formNow<0)且大头像无收缩证据时走,
       属于保守让位, 不再发生在真展开的第一帧。 */
    /* ===== 2.9.65: 展开动画的"过渡帧"不再拆玻璃 =====
       396: 展开途中宿主经过 209x40 → 240x70 这一段时, 播报两端都不匹配
       (m=0), MRU 读到"未知" → 走下面这条保守让位 → 把 66 的玻璃拆掉,
       系统原生(很小)那张露出来; 等宿主长到 280x120 才重新铺 66 ——
       用户看到的就是"展开到大的时候专辑很小然后才变大"(396 日志里这段
       最长能拖 0.3~0.5 秒, 所以只是"偶尔")。
       现在: 文件新鲜但尺寸卡在中间(=-1) → 认定是展开/收起的动画帧,
       保留现有玻璃继续走, 玻璃按头像自身 bounds 铺(见下面 box 那段)。
       只有"文件根本没有/已过期"(=-2)才按保守让位拆掉。 */
    if (ios17 && !smallArt && !compact && !expConfirmed && formNow != -1 && !keepBig) {
        if (state) diActivityTeardown(artwork, state);
        static CFAbsoluteTime sHoldT;
        if (CFAbsoluteTimeGetCurrent() - sHoldT > 5.0) {
            sHoldT = CFAbsoluteTimeGetCurrent();
            diMruFileLog([NSString stringWithFormat:
                          @"无播报: 大头像暂不铺玻璃(文件缺/过期) 头像 %.0fx%.0f 文件=%d",
                          artwork.bounds.size.width, artwork.bounds.size.height, formNow]);
        }
        return;
    }

    /* 2.9.36: 算"窗口" —— 祖先链 bounds 求交。收缩态 = 小岛左边那颗小圆的口子,
       展开态 = 头像本身 66x66。玻璃只铺这块窗口, 不会再被外层裁成一牙。 */
    NSMutableString *chain = [NSMutableString string];
    CGRect box = ios17 ? diActivityVisibleRect(artwork, chain) : artwork.bounds;
    if (box.size.width < 4 || box.size.height < 4) box = artwork.bounds;
    /* ===== 2.9.65: 展开途中不再按"可见窗口"收玻璃 =====
       396 日志实锤: 展开动画途中祖先 bounds 还在 189x37 → 407x201 之间长,
       diActivityVisibleRect 求交出来的窗口很小(过渡帧), 玻璃就按小窗口铺;
       动画一结束窗口补满, 玻璃才"变大" —— 用户: "展开到大的时候会触发
       专辑很小然后才变大"。播报为"展开"(0)或"过渡帧"(-1)时,
       直接按头像自己的 bounds 铺(展开态恒 66x66), 玻璃跟岛体一起缩放, 不再重铺。 */
    if (ios17 && (formNow == 0 || formNow == -1 || keepBig)) box = artwork.bounds;
    BOOL collapsed = ios17 && (MIN(box.size.width, box.size.height) < 42);
    /* ===== 2.9.70: 收缩态直接铺头像自己(修"返回小岛时专辑先从别处显示") =====
       400 日志里收缩过渡帧的祖先窗口会在 189x37 ↔ 268x60 之间跳动, 求交出来的
       box 原点是偏的, 玻璃就先画在偏右/偏上的位置, 稳定后才被系统布局拉回原位。
       收缩态真正显示专辑的就是这颗 23pt 头像本身, 它的 bounds 就是最终位置 ——
       直接满铺, 系统怎么动画都跟着走, 不再自己算窗口。 */
    if (ios17 && collapsed
        && artwork.bounds.size.width > 4.0 && artwork.bounds.size.height > 4.0
        && MIN(artwork.bounds.size.width, artwork.bounds.size.height) < 42.0) {
        box = artwork.bounds;
    }
    /* 16 保持 2.9.33 的老判据(按 bounds), 不用窗口 */
    if (ios17) diMruWriteExpandSmart(formNow, collapsed, box.size);
    if (collapsed && MIN(box.size.width, box.size.height) < 12) {
        /* 口子小到没法画(过渡帧) —— 这一帧撤掉, 免得留一条碎边 */
        if (state) diActivityTeardown(artwork, state);
        return;
    }
    static NSString *lastChain; static CGRect lastBox;
    if (ios17 && (!CGRectEqualToRect(lastBox, box) || ![lastChain isEqualToString:chain])) {
        lastBox = box; lastChain = [chain copy];
        diMruFileLog([NSString stringWithFormat:@"窗口 bounds=%@ 可见=%@ 收缩=%d 形=%d sb=%d 保大=%d 宿主=%.0fx%.0f | %@",
                      NSStringFromCGRect(artwork.bounds), NSStringFromCGRect(box),
                      (int)collapsed, formNow, gDIFormSB, (int)keepBig,
                      gDIFormW, gDIFormH, chain.length ? chain : @"(无收缩祖先)"]);
    }

    if (!state) {
        state = [DIActivityMaskState new];
        SEL shadowSel = NSSelectorFromString(@"artworkShadowView");
        if ([artwork respondsToSelector:shadowSel]) {
            id shadow = ((id (*)(id, SEL))objc_msgSend)(artwork, shadowSel);
            if ([shadow isKindOfClass:UIView.class]) {
                state.shadow = shadow;
                state.originalShadowHidden = [(UIView *)shadow isHidden];
            }
        }
        objc_setAssociatedObject(artwork, &kDIActivityMaskState, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIViewController *avc = diActivityAncestorVC(artwork);
        DLog(@"[真实专辑遮罩] 已接管 %@ %@ 祖先=%@",
             NSStringFromClass(artwork.class), NSStringFromCGRect(artwork.bounds),
             avc ? NSStringFromClass(avc.class) : @"(无)");
        diMruReport(@"hit", [NSString stringWithFormat:@"%@ %@ 祖先=%@",
            NSStringFromClass(artwork.class), NSStringFromCGRect(artwork.bounds),
            avc ? NSStringFromClass(avc.class) : @"(无)"]);
        diMruPostPayload(@"hit", [NSString stringWithFormat:@"%@_%@", NSStringFromClass(artwork.class),
            NSStringFromCGRect(artwork.bounds)]);
        diMruFileLog([NSString stringWithFormat:@"hit %@ %@ 祖先=%@",
            NSStringFromClass(artwork.class), NSStringFromCGRect(artwork.bounds),
            avc ? NSStringFromClass(avc.class) : @"(无)"]);
        gDIActivityHit++;
    }
    if (!state.glass) {
        /* 尺寸就是这张专辑视图自己的 bounds(不是 artworkFrame) —— 形状铺满整个头像,
           不会再出现"变小"的观感 */
        UIView *glass = [UIView new];
        glass.userInteractionEnabled = NO;
        glass.backgroundColor = UIColor.clearColor;
        glass.clipsToBounds = YES;
        glass.layer.allowsEdgeAntialiasing = YES;
        /* ===== 2.9.73: 玻璃"粘"在头像上, 跟着头像自己的 bounds 一起长/缩 =====
           403 视频逐帧: 展开时头像(和它的父容器 MRUActivityAccessoryView)是 22 → 66
           连续变大的, 但玻璃 frame 只在我们 0.1 秒一拍的扫描里改 —— 岛已经长满了,
           玻璃还停在 23, 下一拍才跳到 66: 用户看到的"专辑小了一下然后变大"。
           打开 autoresizing 后, 头像 bounds 每一帧变, UIKit 就在**同一次布局**里
           把玻璃一起缩放(和系统自己那些子视图一模一样), 玻璃再也不会慢半拍。 */
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        UIImageView *img = [UIImageView new];
        img.userInteractionEnabled = NO;
        img.contentMode = UIViewContentModeScaleAspectFill;
        img.clipsToBounds = YES;
        img.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        UIImageView *shape = [UIImageView new];
        shape.userInteractionEnabled = NO;
        shape.contentMode = UIViewContentModeScaleToFill;
        shape.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        img.maskView = shape;               /* 遮罩挂在图上: 转玻璃时图与形状一起转 */
        [glass addSubview:img];
        state.glass = glass; state.glassImage = img; state.glassMask = shape;
        SEL lsel = NSSelectorFromString(@"artworkLayer");
        if ([artwork respondsToSelector:lsel]) {
            @try {
                id l = ((id (*)(id, SEL))objc_msgSend)(artwork, lsel);
                if ([l isKindOfClass:CALayer.class]) {
                    state.systemLayer = (CALayer *)l;
                    state.systemLayerHidden = ((CALayer *)l).hidden;
                }
            } @catch (__unused NSException *e) {}
        }
        [artwork addSubview:glass];
        diISRegisterGlass(glass);
        diISMRUApply(artwork, glass);   /* 3.0.85: 这块玻璃交给 MRU 侧岛特效(律动抓它, 粒子插到头像背后) */
        diMruFileLog([NSString stringWithFormat:@"glass 创建 bounds=%@ 系统层=%@",
            NSStringFromCGRect(artwork.bounds), state.systemLayer ? @"已找到" : @"无"]);
    }
    /* 3.0.88: 尺寸改走 bounds + center。
       以前写 frame: transform 非单位矩阵(岛专辑律动)时 frame 是"变换后的外框",
       写回去 UIKit 会反过来改 bounds —— 越写越小, 律动像卡住; 3.0.87 于是让路,
       结果尺寸干脆不跟系统走了(展开时玻璃停在 23pt 又带着放大, 压到 66pt 专辑上,
       就是 494 说的"展开又多一块蒙版")。bounds/center 与 transform 正交, 两边都能写。 */
    CGRect wantB = CGRectMake(0, 0, box.size.width, box.size.height);
    CGPoint wantC = CGPointMake(CGRectGetMidX(box), CGRectGetMidY(box));
    if (!CGSizeEqualToSize(state.glass.bounds.size, wantB.size)
        || !CGPointEqualToPoint(state.glass.center, wantC)) {
        state.glass.bounds = wantB;
        state.glass.center = wantC;
        state.glass.layer.cornerRadius = 0;
        static CGFloat lastW, lastH; static NSString *lastCN;
        NSString *cn = NSStringFromClass(artwork.superview.class);
        if (fabs(lastW - box.size.width) > 0.5 || fabs(lastH - box.size.height) > 0.5 || ![lastCN isEqualToString:cn]) {
            lastW = box.size.width; lastH = box.size.height; lastCN = cn;
            diMruFileLog([NSString stringWithFormat:@"玻璃铺到 bounds=%@ 玻璃=%@ 父=%@",
                          NSStringFromCGRect(artwork.bounds), NSStringFromCGRect(box), cn]);
        }
    }
    if (!CGRectEqualToRect(state.glassImage.frame, state.glass.bounds)) state.glassImage.frame = state.glass.bounds;
    /* 2.9.36: 收缩态窗口是竖长条(约 26x34), 形状按比例居中缩放, 不把圆压成椭圆;
       展开态窗口就是正方形, 维持原来的铺满行为, 不动 16 上已经调好的观感。
       ===== 2.9.74.2: 这条保护对 16 也生效 =====
       16 上 collapsed 恒为 NO(判据带 ios17), 而 16 小岛右侧那颗专辑的窗口实测是
       45x22 / 26x22 —— 形状素材被 ScaleToFill 直接拉到窗口上, 圆就被横向拉成
       椭圆的"扁专辑"(用户 409 反馈, 16 也有)。现在不再看形态标志: 窗口不是正方形
       就取短边做正方形, 素材在其中等比居中(正圆素材 → 正圆, 任何素材都不会变形);
       正方形窗口(展开态)照旧铺满, 观感一点没变。 */
    CGRect mf = state.glassImage.bounds;
    if (collapsed || fabs(mf.size.width - mf.size.height) > 1.0) {
        CGFloat side = MIN(mf.size.width, mf.size.height);
        CGRect sq = CGRectMake(mf.origin.x + (mf.size.width - side) * 0.5,
                               mf.origin.y + (mf.size.height - side) * 0.5, side, side);
        mf = diAspectFitRect(state.glassMask.image ? state.glassMask.image.size : CGSizeZero, sq);
    }
    if (!CGRectEqualToRect(state.glassMask.frame, mf)) {
        static CFAbsoluteTime sShapeT;
        if (CFAbsoluteTimeGetCurrent() - sShapeT > 6.0) {
            sShapeT = CFAbsoluteTimeGetCurrent();
            diMruFileLog([NSString stringWithFormat:@"形状等比: 窗口 %@ → 形状 %@ (不拉扁)",
                          NSStringFromCGRect(state.glassImage.bounds), NSStringFromCGRect(mf)]);
        }
        state.glassMask.frame = mf;
    }
    if (art && state.glassImage.image != art) { state.glassImage.image = art; state.lastArt = art; }
    if (state.glassMask.image != gDIActivityShape) state.glassMask.image = gDIActivityShape;
    if (artwork.subviews.lastObject != state.glass) [artwork bringSubviewToFront:state.glass];
    /* 2.8.83: 彻底藏系统那张 —— 每次 apply 都做(系统会重建子视图), 只在新藏到东西时打日志 */
    {
        NSUInteger before = state.hiddenViews.count;
        BOOL maskBefore = state.maskSaved;
        UIView *sysMask = artwork.maskView;
        diActivityHideSystem(artwork, state);
        if (state.hiddenViews.count != before || (state.maskSaved && !maskBefore)) {
            diMruFileLog([NSString stringWithFormat:@"hide 系统子视图=%lu mask=%@ clips=%d 圆角=%.1f",
                (unsigned long)state.hiddenViews.count,
                sysMask ? NSStringFromClass(sysMask.class) : @"无",
                (int)state.savedClips, state.savedCorner]);
        }
    }
    if (state.systemLayer && !state.systemLayer.hidden) state.systemLayer.hidden = YES;
    if (state.shadow && !state.shadow.hidden) state.shadow.hidden = YES;

    BOOL rotOn = NO, rev = NO; double speed = 45.0;
    diMruRotParams(&rotOn, &rev, &speed);
    if (!rotOn) {
        if ([state.glass.layer animationForKey:@"di.spin"]) [state.glass.layer removeAnimationForKey:@"di.spin"];
        state.spinSpeed = 0;
    } else if (state.spinSpeed != speed || state.spinRev != rev
               || ![state.glass.layer animationForKey:@"di.spin"]) {
        [state.glass.layer removeAnimationForKey:@"di.spin"];
        CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        a.fromValue = @(rev ? 6.283185307179586 : 0.0);
        a.toValue   = @(rev ? 0.0 : 6.283185307179586);
        a.duration = 360.0 / MAX(fabs(speed), 1.0);
        /* 3.0.39: 相位续上 —— 以前每次重挂(玻璃重建 / 拨开关 / 速度重读)都从 0° 开始,
           画面就是"转到一半突然跳回 12 点"。现在按全局时钟取起始相位。 */
        {
            static CFTimeInterval epoch = 0;
            CFTimeInterval tn = CACurrentMediaTime();
            if (epoch <= 0) epoch = tn;

static NSArray<NSString *> *diActivityClassNames(void) {
    return @[@"MRUFlippingArtworkView", @"MRUActivityArtworkView", @"MRUArtworkView"];
}
static BOOL diActivityIsArtworkClass(UIView *view) {
    for (NSString *name in diActivityClassNames()) {
        Class c = NSClassFromString(name);
        if (c && [view isKindOfClass:c]) return YES;
    }
    return NO;
}
static IMP gDIActivityOrigSetImage;
static void diActivitySetImage(id self, SEL cmd, id img) {
    if (gDIActivityOrigSetImage) ((void (*)(id, SEL, id))gDIActivityOrigSetImage)(self, cmd, img);
    @try { diActivityApply((UIView *)self); } @catch (__unused NSException *e) {}
}
static void diActivityInstall(void) {
    static BOOL installed;
    diLockControllerInstall349();
    diLockScreenInstall343();
    /* 2.8.86: 文字 hook 放在最前面且可重试(不受 installed 影响) */
    diActivityInstallTextHook();
    if (installed) return;
    /* 2.8.82: 只 hook 一个类(按优先级取第一个存在的)。
       之前把三个类都挂到同一组 IMP 变量上 —— MSHookMessageEx 会覆盖同一个
       *result, 三个类同时存在时 orig 指向最后一个类, 转调就是错的/会递归。
       现在主类 hook(顺带拿到 setArtworkImage: 实时换图), 其余类靠扫描器接管。 */
    Class cls = nil; NSString *hitName = nil;
    for (NSString *name in diActivityClassNames()) {
        Class c = NSClassFromString(name);
        if ([c isSubclassOfClass:UIView.class] && diActivityVoidMethod(c, @selector(layoutSubviews))) { cls = c; hitName = name; break; }
    }
    if (!cls) {
        diMruReport(@"noclass", @"三个候选类都不存在");
        diMruPostPayload(@"install.end", @"hooked0");
        diMruFileLog(@"install 失败: 三个候选类都不存在");
        return;
    }
    MSHookMessageEx(cls, @selector(layoutSubviews), (IMP)diActivityLayout, &gDIActivityOrigLayout);
    SEL move = @selector(didMoveToSuperview);
    if (diActivityVoidMethod(cls, move)) MSHookMessageEx(cls, move, (IMP)diActivityMove, &gDIActivityOrigMove);
    SEL visibility = NSSelectorFromString(@"updateVisibility");
    if (diActivityVoidMethod(cls, visibility)) MSHookMessageEx(cls, visibility, (IMP)diActivityVisibility, &gDIActivityOrigVisibility);
    SEL initSel = @selector(init);
    if (diActivityObjectMethod(cls, initSel)) MSHookMessageEx(cls, initSel, (IMP)diActivityInit, &gDIActivityOrigInit);
    SEL setImg = NSSelectorFromString(@"setArtworkImage:");
    if (class_getInstanceMethod(cls, setImg)) MSHookMessageEx(cls, setImg, (IMP)diActivitySetImage, &gDIActivityOrigSetImage);
    installed = YES;
    RLog(@"[真实专辑遮罩] 已安装 MediaRemoteUI hook: %@ (换图hook=%@)", hitName,
         gDIActivityOrigSetImage ? @"有" : @"无");
    diMruReport(@"install", hitName);
    diMruFileLog([NSString stringWithFormat:@"install %@ layout=%d move=%d vis=%d init=%d setImage=%d",
        hitName, gDIActivityOrigLayout != NULL, gDIActivityOrigMove != NULL,

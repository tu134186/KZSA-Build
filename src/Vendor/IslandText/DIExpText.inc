/* ===== 展开岛文字位置/颜色 —— 原样摘自 DriftIsland 3.2.90 Tweak.mm =====
   切出来的范围：18208~19010（DIExpTextParams / diMruExpandTextParams / 锚点 / 候选筛选 /
   diActivityTextRestore / 上色 / diActivityTextApply / 两个布局 hook / 安装）。
   去掉的：与专辑遮罩、锁屏、投送按钮有关的行（见文件内标注）。
   diLSWriteLyric 换成 KZLSWriteLyric（跨编译单元调用歌词粒子模块的那一个）。
   ================================================================= */

typedef struct { BOOL on; CGFloat x, y, scale; BOOL hideRoute; BOOL ecOn; BOOL ecFlow; } DIExpTextParams;
static NSArray<UIColor *> *gExpEcColors;
static void diMruExpandTextParams(DIExpTextParams *p) {
    static BOOL cOn; static CGFloat cX, cY, cScale = 100.0; static BOOL cHide;
    static BOOL cEcOn, cEcFlow; static NSString *cEcRaw;
    static CFAbsoluteTime last; static NSString *lastSig;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (last == 0 || now - last > 1.0) {
        last = now;
        NSString *path = [diMruSelfDir() stringByAppendingPathComponent:@"params.plist"];
        NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
        NSString *sig = [NSString stringWithFormat:@"%@_%@", attr[NSFileModificationDate], attr[NSFileSize]];
        if (![sig isEqual:lastSig]) {
            lastSig = sig;
            NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:path];
            if ([d isKindOfClass:NSDictionary.class]) {
                cOn = [d[@"etOn"] boolValue];
                cX = [d[@"etX"] doubleValue];
                cY = [d[@"etY"] doubleValue];
                cScale = [d[@"etScale"] doubleValue];
                cHide = [d[@"hideRoute"] boolValue];
                cEcOn = [d[@"ecOn"] boolValue];
                cEcFlow = [d[@"ecFlow"] boolValue];
                NSString *raw = [d[@"ecColors"] isKindOfClass:NSString.class] ? d[@"ecColors"] : @"";
                if (![raw isEqualToString:cEcRaw ?: @""]) {
                    cEcRaw = [raw copy];
                    NSMutableArray<UIColor *> *arr = [NSMutableArray array];
                    for (NSString *h in [raw componentsSeparatedByString:@","]) {
                        NSString *t = [h stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                        if (t.length < 6) continue;
                        UIColor *c = diColorFromHex(t);
                        if (c) [arr addObject:c];
                    }
                    gExpEcColors = arr.count ? arr : nil;
                }
                if (cScale < 50) cScale = 50;
                if (cScale > 200) cScale = 200;
            }
        }
    }
    p->on = cOn; p->x = cX; p->y = cY; p->scale = cScale / 100.0;
    p->hideRoute = cHide;
    p->ecOn = cEcOn; p->ecFlow = cEcFlow;
}
/* 2.8.87: 不再记录 center —— 位置改成"以系统布局的左上角为锚点"换算进 transform,
   这样每次布局都从系统原值重算, 不会越积越偏, 也不会因为头部宽度变了而整体漂移。 */
static NSHashTable<UIView *> *gDIActivityTexts;
static char kDIExpBaseCenterKey;
/* 2.8.89: 展开岛文字的固定落点 —— 第一次稳定展开时记下, 之后不再随系统布局变
   2.8.90: 落点落盘到 MRU 自己的容器 —— 软注销会重启这个进程, 只存内存的话
   重启后 anchor 丢失, 又按系统布局重记一次, 用户看到的就是"回原样"。 */
static CGPoint gDIExpAnchor;
static BOOL gDIExpAnchorValid;
static CGSize gDIExpAnchorRoot;
static NSString *diTextAnchorPath(void) {
    NSString *d = diMruSelfDir();
    return d.length ? [d stringByAppendingPathComponent:@"text_anchor.plist"] : nil;
}
static void diTextAnchorLoadOnce(void) {
    static BOOL tried;
    if (tried || gDIExpAnchorValid) return;
    tried = YES;
    NSString *p = diTextAnchorPath();
    NSDictionary *d = p ? [NSDictionary dictionaryWithContentsOfFile:p] : nil;
    if ([d isKindOfClass:NSDictionary.class]) {
        gDIExpAnchor = CGPointMake([d[@"x"] doubleValue], [d[@"y"] doubleValue]);
        gDIExpAnchorValid = YES;
    }
}
/* 时间戳(01:23 / -0:45)不是歌词, 不参与移动 */
static BOOL diTextIsClock(NSString *t) {
    if (!t.length) return NO;
    static NSRegularExpression *re;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        re = [NSRegularExpression regularExpressionWithPattern:@"^\\s*-?\\d{1,2}:\\d{2}\\s*$"
                                                       options:0 error:NULL];
    });
    return [re firstMatchInString:t options:0 range:NSMakeRange(0, t.length)] != nil;
}
static BOOL diTextHasLabelChild(UIView *v, int depth) {
    if (depth < 0) return NO;
    for (UIView *c in v.subviews) {
        if ([c isKindOfClass:UILabel.class]) return YES;
        if (diTextHasLabelChild(c, depth - 1)) return YES;
    }
    return NO;
}
static BOOL diTextIsCandidate(UIView *v, UIView *root) {
    if (!v || v == root || v.hidden || v.alpha < 0.05 || !v.window) return NO;
    CGSize s = v.bounds.size;
    /* 2.8.86: 放宽到 12x6 ~ 90 高 —— 歌词常是 20~40 高的多行容器,
       上一版卡在 60, MRU 里稍微大一点的文字块整块被漏掉。 */
    if (s.width < 12 || s.height < 6 || s.height > 90) return NO;
    NSString *cn = NSStringFromClass(v.class);
    /* 2.8.91: 头部容器整块可能比 root 还宽(338 日志里 root 185 / header 231),
       以前这条"不能超过 root 96%"把它挡掉了, 于是整轮找不到头部, 一条 text 都不出。
       头部容器例外放行, 其余仍限制, 避免把整块背景当成文字。 */
    BOOL headerLike = [cn containsString:@"Header"];
    if (!headerLike && s.width > root.bounds.size.width * 0.96) return NO;
    BOOL isUILabel = [v isKindOfClass:UILabel.class];
    BOOL nameLike = [cn containsString:@"Label"] || [cn containsString:@"Text"]
                 || headerLike || [cn containsString:@"Marquee"];
    if (!isUILabel && !nameLike) return NO;
    /* 自定义容器(标题+歌词的竖排栈)也收 —— 但必须真的装着文字, 否则可能误伤图标容器 */
    if (!isUILabel && ![cn containsString:@"Label"] && !diTextHasLabelChild(v, 3)) return NO;
    if (isUILabel && diTextIsClock(((UILabel *)v).text)) return NO;
    return YES;
}
static void diActivityTextRestore(void) {
    if (!gDIActivityTexts) return;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    for (UIView *v in gDIActivityTexts.allObjects) {
        if (!CGAffineTransformIsIdentity(v.transform)) v.transform = CGAffineTransformIdentity;
        NSDictionary *b = objc_getAssociatedObject(v, &kDIExpBaseCenterKey);
        if ([b isKindOfClass:NSDictionary.class]) {
            id sv = b[@"sv"];
            CGPoint pc = [sv isKindOfClass:NSValue.class] ? [sv CGPointValue] : v.center;
            if (fabs(v.center.x - pc.x) > 0.3 || fabs(v.center.y - pc.y) > 0.3) v.center = pc;
        }
        objc_setAssociatedObject(v, &kDIExpBaseCenterKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction commit];
    [gDIActivityTexts removeAllObjects];
}
/* 3.2.15: 展开文字上色的正确做法 ——
   528 反馈"开了文字颜色歌词锁住不切换 / 切换时位置跳一下又归位"的根因:
   ① 旧 restore 把第一次抓到的 attributedText 整段写回, 系统换了歌词之后一还原就把
      旧歌词盖回去, 于是歌词"锁死";
   ② 每轮布局 + 60ms 流光定时器都无条件重写 attributedText, 触发 UILabel 反复失效/
      重排, 打断系统的歌词转场(看起来像卡住), 还让头部容器每次都被顶一下;
   ③ 位置应用里每次先把 transform 复位再重算, 同样在动画块里制造多余布局。
   现在: 快照按"当前文字"建(文字变了就重拍系统原样), 还原时文字对不上就绝不动它;
   同一文字同一配色签名不重复写; 文字切场动画期间跳过重写, 下一拍补上。 */
static NSHashTable<UILabel *> *gDIExpColored;
static BOOL gDIExpForce = NO;
static BOOL gDIExpInSet = NO;
static char kDIExpTextOrigKey;
static char kDIExpTextSigKey;
static NSDictionary *diExpSnapshotLabel(UILabel *lb) {
    NSString *text = lb.attributedText.length ? lb.attributedText.string : (lb.text ?: @"");
    NSAttributedString *attr = lb.attributedText.length ? [lb.attributedText copy] : nil;
    UIColor *color = lb.textColor ?: [UIColor whiteColor];
    return @{@"text": text ?: @"", @"color": color, @"attr": attr ?: [NSNull null]};
}
static void diExpRestoreOneLabel(UILabel *lb) {
    if (!lb) return;
    NSDictionary *m = objc_getAssociatedObject(lb, &kDIExpTextOrigKey);
    if ([m isKindOfClass:NSDictionary.class]) {
        NSString *cur = lb.attributedText.length ? lb.attributedText.string : (lb.text ?: @"");
        /* 只有当前文字还是我们上色时那一行, 才还原成系统原属性;
           系统已经换了新歌词就绝不能再把旧 attributedText 写回去(歌词锁死根因)。 */
        if ([cur isEqualToString:(m[@"text"] ?: @"")]) {
            id attr = m[@"attr"];
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            if ([attr isKindOfClass:NSAttributedString.class]) {
                lb.attributedText = attr;
            } else {
                if (lb.attributedText.length) lb.text = cur;
                id c = m[@"color"];
                if ([c isKindOfClass:UIColor.class]) lb.textColor = c;
            }
            [CATransaction commit];
        }
    }
    objc_setAssociatedObject(lb, &kDIExpTextOrigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(lb, &kDIExpTextSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void diActivityTextColorRestore(void) {
    if (!gDIExpColored) return;
    for (UILabel *lb in gDIExpColored.allObjects) diExpRestoreOneLabel(lb);
    [gDIExpColored removeAllObjects];
}
static void diExpFlowTimerStart(void);
/* 给一个标签上色。advanceFlow=NO 时只在"文字变了/还没上过色/配置变了"才写,
   防止布局回调里反复重写 attributedText 触发自激布局。 */
static BOOL diExpColorOneLabel(UILabel *lb, NSArray<UIColor *> *cs, CGFloat phase, BOOL advanceFlow) {
    if (!lb) return NO;
    if (gDIExpInSet) return NO;
    if (lb.hidden || lb.alpha < 0.05) return NO;
    if (!lb.window && !lb.superview) return NO;
    NSString *cur = lb.attributedText.length ? lb.attributedText.string : (lb.text ?: @"");
    if (!cur.length) return NO;
    NSMutableDictionary *m = objc_getAssociatedObject(lb, &kDIExpTextOrigKey);
    BOOL fresh = NO;
    if (![m isKindOfClass:NSMutableDictionary.class]) {
        m = [diExpSnapshotLabel(lb) mutableCopy];
        m[@"freshAt"] = @(CFAbsoluteTimeGetCurrent());
        objc_setAssociatedObject(lb, &kDIExpTextOrigKey, m, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        fresh = YES;
    } else if (![m[@"text"] isEqualToString:cur]) {
        NSDictionary *nf = diExpSnapshotLabel(lb);
        [m setDictionary:nf];
        m[@"freshAt"] = @(CFAbsoluteTimeGetCurrent());
        objc_setAssociatedObject(lb, &kDIExpTextSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        fresh = YES;
    }
    /* 歌词刚换行的 0.35s 内如果系统正在做转场动画, 先不打断它(到点会补上;
       只短暂避让, 不会因为标签身上有常驻动画而永远不上色)。 */
    if (!gDIExpForce && fresh && lb.layer.animationKeys.count > 0
        && CFAbsoluteTimeGetCurrent() - [m[@"freshAt"] doubleValue] < 0.35) return NO;
    NSString *oldSig = objc_getAssociatedObject(lb, &kDIExpTextSigKey);
    if (!fresh && !advanceFlow && oldSig.length) return NO;   /* 同一行同配色已上过, 跳过 */
    if (!cs.count) cs = @[gNotifyColor ?: [UIColor whiteColor]];
    NSMutableString *csig = [NSMutableString string];
    for (UIColor *c in cs) [csig appendString:diHexFromUIColor(c) ?: @"-"];
    NSString *sig = [NSString stringWithFormat:@"%@|%@|%.0f", cur, csig, phase * 100.0];
    if ([sig isEqualToString:oldSig ?: @""]) return NO;

    NSAttributedString *base = m[@"attr"];
    NSMutableAttributedString *as;
    if ([base isKindOfClass:NSAttributedString.class] && base.length == cur.length) {
        as = [base mutableCopy];
    } else {
        as = [[NSMutableAttributedString alloc] initWithString:cur];
        if (lb.font) [as addAttribute:NSFontAttributeName value:lb.font range:NSMakeRange(0, cur.length)];
        id oc = m[@"color"];
        if ([oc isKindOfClass:UIColor.class]) [as addAttribute:NSForegroundColorAttributeName value:oc range:NSMakeRange(0, cur.length)];
        if (lb.textAlignment != NSTextAlignmentNatural) {
            NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
            ps.alignment = lb.textAlignment;
            [as addAttribute:NSParagraphStyleAttributeName value:ps range:NSMakeRange(0, cur.length)];
        }
    }
    if (cs.count == 1) {
        [as addAttribute:NSForegroundColorAttributeName value:cs[0] range:NSMakeRange(0, cur.length)];
    } else {
        __block NSUInteger idx = 0;
        NSUInteger total = MAX((NSUInteger)1, cur.length - 1);
        [cur enumerateSubstringsInRange:NSMakeRange(0, cur.length)
                                options:NSStringEnumerationByComposedCharacterSequences
                             usingBlock:^(NSString *sub, NSRange r, NSRange er, BOOL *stop) {
            CGFloat t = (CGFloat)idx / (CGFloat)total + phase;
            [as addAttribute:NSForegroundColorAttributeName value:diColorAt(cs, t) range:r];
            idx += r.length;
        }];
    }
    BOOL prevInSet = gDIExpInSet;
    gDIExpInSet = YES;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    lb.attributedText = as;
    [CATransaction commit];
    gDIExpInSet = prevInSet;
    objc_setAssociatedObject(lb, &kDIExpTextSigKey, sig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(lb, &kLabelFlowMask, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
}
/* 3.3.0/3.2.15: 展开颜色 —— 展开岛(放歌时)文字按「字体颜色」色表上色。
   targets 传入当前头部容器集合; 所有扫到的标签都登记进 gDIExpColored,
   之后由 0.1s 定时器负责歌词变化重拍/流光相位推进。 */
static void diActivityTextColorApply(NSArray<UIView *> *targets, BOOL advanceFlow) {
    if (!gExpEcColors.count) return;
    if (!gDIExpColored) gDIExpColored = [NSHashTable weakObjectsHashTable];
    DIExpTextParams pp; diMruExpandTextParams(&pp);
    if (!pp.ecOn) return;
    CGFloat phase = pp.ecFlow ? (CGFloat)fmod(CFAbsoluteTimeGetCurrent() / 2.5, 1.0) : 0.0;
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    NSMutableArray<UIView *> *stack = [NSMutableArray array];
    for (UIView *t in targets) if (t) [stack addObject:t];
    NSUInteger budget = 600;
    while (stack.count && budget--) {
        UIView *v = stack.lastObject; [stack removeLastObject];
        if ([v isKindOfClass:UILabel.class]) {
            UILabel *lb = (UILabel *)v;
            if (lb.text.length || lb.attributedText.length) [labels addObject:lb];
        }
        for (UIView *c in v.subviews) [stack addObject:c];
    }
    for (UILabel *lb in labels) {
        [gDIExpColored addObject:lb];
        diExpColorOneLabel(lb, gExpEcColors, phase, advanceFlow);
    }
    diExpFlowTimerStart();
}

/* 3.3.1/3.2.15: 定时器(0.1s): 开流光时推进相位; 关流光时只做轻量兜底 ——
   系统换歌词后如果恰好错过布局回调, 这里按"文字变了"补上色, 并且不会重复写。 */
static dispatch_source_t gExpFlowTimer;
static void diExpFlowTimerStart(void) {
    if (gExpFlowTimer) return;
    dispatch_queue_t q = dispatch_get_main_queue();
    gExpFlowTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, q);
    dispatch_source_set_timer(gExpFlowTimer, dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC),
                              100 * NSEC_PER_MSEC, 20 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(gExpFlowTimer, ^{
        @autoreleasepool {
            if (!gExpEcColors.count) return;
            DIExpTextParams pp; diMruExpandTextParams(&pp);
            if (!pp.ecOn) return;
            if (!gDIExpColored || !gDIExpColored.count) return;
            CGFloat phase = pp.ecFlow ? (CGFloat)fmod(CFAbsoluteTimeGetCurrent() / 2.5, 1.0) : 0.0;
            NSArray *arr = [gDIExpColored allObjects];
            for (UILabel *lb in arr) {
                if (!lb.window) continue;
                diExpColorOneLabel(lb, gExpEcColors, phase, pp.ecFlow);
            }
        }
    });
    dispatch_resume(gExpFlowTimer);
}

/* ===== 2.8.93: 隐藏投送(AirPlay / 输出设备)按钮 =====
   用户圈的是展开岛右下角那颗投送按钮。它和歌词一样活在 MediaRemoteUI 的远程内容里,
   SpringBoard 侧只有一块门户画面, 拿不到按钮, 所以在 MRU 进程里做:
   找到那颗按钮直接 hidden —— 它一透明, 底下自绘的视频/背景层就整块露出来,
   视觉上等于给那一块单贴了一层。关掉开关按原状恢复(记着原来是不是已经隐藏过)。 */
static NSHashTable<UIView *> *gDIRouteViews;
static char kDIRouteOrigHidden;
/* 341 日志: 名字先命中了 MPRouteLabel(36x13 的"设备名"小字), 把真正要藏的
   MRUTransportButton(44x44@365,131) 顶掉了 —— 结果那颗按钮还在。
   现在只认"按钮类"视图(UIControl / 类名带 Button / 带手势), 标签一律不算。 */
static BOOL diRouteIsButtonish(UIView *v) {
    if ([v isKindOfClass:UIControl.class]) return YES;
    if ([NSStringFromClass(v.class).lowercaseString containsString:@"button"]) return YES;
    if (v.gestureRecognizers.count > 0) return YES;
    return NO;
}
static BOOL diRouteNameHit(UIView *v) {
    if (!diRouteIsButtonish(v)) return NO;
    NSString *cn = NSStringFromClass(v.class).lowercaseString;
    NSString *lab = v.accessibilityLabel.lowercaseString ?: @"";
    BOOL nameYes = ([cn containsString:@"route"] || [cn containsString:@"airplay"]
                    || [cn containsString:@"airtunes"] || [cn containsString:@"outputdevice"]
                    || [lab containsString:@"airplay"] || [lab containsString:@"route"]
                    || [lab containsString:@"投送"] || [lab containsString:@"输出"]);
    if (!nameYes) return NO;
    CGSize sz = v.bounds.size;
    /* 只认"按钮大小"的 —— 免得把整行容器/标题一起藏了 */
    if (sz.width > 0 && sz.height > 0 && (sz.width > 90 || sz.height > 90)) return NO;
    return YES;
}
/* 3.0.23: 那颗投送按钮底下还有一层独立的"圆底"(半透明灰圆, 436 截图里箭头指的
   就是它)。它跟按钮是兄弟或包一层的轻量容器, 只把按钮 hidden 的话图标没了、圆还在。
   这里按"同中心 + 同量级"把光环一起带上; 判据很窄(中心差 ≤12pt, 边长 0.5~2.2 倍),
   整行容器/整卡不会被误伤。 */
static void diRouteHideHalo(UIView *hit) {
    if (!hit || !hit.superview) return;
    CGSize hs = hit.bounds.size;
    CGFloat side = MAX(hs.width, hs.height);
    if (side < 8.0) side = 44.0;
    CGPoint hcW = [hit convertPoint:CGPointMake(CGRectGetMidX(hit.bounds),
                                               CGRectGetMidY(hit.bounds)) toView:nil];
    NSMutableArray<UIView *> *extra = [NSMutableArray array];
    void (^consider)(UIView *, CGFloat) = ^(UIView *v, CGFloat cap) {
        if (!v || v == hit) return;
        if (!v.window || v.hidden) return;
        CGSize s = v.bounds.size;
        if (s.width < 8.0 || s.height < 8.0) return;
        CGFloat mx = MAX(s.width, s.height), mn = MIN(s.width, s.height);
        if (mx > side * cap) return;          /* 太大: 整行 / 整卡容器 */
        if (mn < side * 0.5) return;          /* 太扁: 分隔线 / 进度条 */
        CGPoint c = [v convertPoint:CGPointMake(CGRectGetMidX(v.bounds),
                                                CGRectGetMidY(v.bounds)) toView:nil];
        if (fabs(c.x - hcW.x) > 12.0 || fabs(c.y - hcW.y) > 12.0) return;
        if (![extra containsObject:v]) [extra addObject:v];
    };
    UIView *p = hit.superview;
    for (int i = 0; p && i < 3; i++, p = p.superview) {
        CGFloat cap = (i == 0) ? 2.2 : 1.6;
        for (UIView *sib in p.subviews) consider(sib, cap);
        consider(p, cap);
    }
    NSMutableString *names = [NSMutableString string];
    for (UIView *v in extra) {
        [names appendFormat:@"%@(%.0fx%.0f) ", NSStringFromClass(v.class),
         v.bounds.size.width, v.bounds.size.height];
        if ([gDIRouteViews containsObject:v]) { if (!v.hidden) v.hidden = YES; continue; }
        objc_setAssociatedObject(v, &kDIRouteOrigHidden, @(v.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [gDIRouteViews addObject:v];
        v.hidden = YES;
    }
    if (names.length) {
        static NSString *lastNames;
        if (![names isEqualToString:lastNames ?: @""]) {
            lastNames = [names copy];
            diMruFileLog([NSString stringWithFormat:@"route 光环一起隐藏: %@", names]);
        }
    }
}

/* 3.0.111: 播放控制键绝不能被当成"投送"藏掉。
   480 之后一直有"点了下一首, 有几率按钮就不见了, 再点一下又出来"的反馈。
   根因: 位置兜底的判据是"右下角(x>73%宽, y>52%高) + 20~80pt 按钮",
   而 4×1 / 3×2 的传送栏里, **下一首正好落在 70%~80% 宽度、下半区**, 完全符合;
   名字判据一旦没命中(布局重排、动画中间帧、label 还没写), 兜底就把下一首
   当投送藏了 —— 还会被 diRouteHideHalo 连带藏掉周围那颗圆底。
   现在两道路障: ① 播放控制语义直接排除; ② 位置阈值收紧到"贴右边"。 */
static BOOL diRouteIsPlaybackControl(UIView *v) {
    if (!v) return NO;
    NSString *cn = NSStringFromClass(v.class).lowercaseString;
    if ([cn containsString:@"transport"]) return YES;
    NSString *lab = v.accessibilityLabel.lowercaseString ?: @"";
    NSString *ident = @"";
    @try {
        id o = [v valueForKey:@"accessibilityIdentifier"];
        if ([o isKindOfClass:NSString.class]) ident = [(NSString *)o lowercaseString];
    } @catch (__unused NSException *e) {}
    NSArray<NSString *> *bad = @[ @"next", @"previous", @"prev", @"play", @"pause",
                                 @"forward", @"backward", @"skip",
                                 @"下一首", @"上一首", @"下一个", @"上一个", @"播放", @"暂停" ];
    for (NSString *w in bad) {
        if ([lab containsString:w] || [ident containsString:w]) return YES;
    }
    return NO;
}

static void diActivityHideRoute(UIView *root) {
    if (!NSThread.isMainThread || !root || !root.window) return;
    DIExpTextParams p; diMruExpandTextParams(&p);
    if (!gDIRouteViews) gDIRouteViews = [NSHashTable weakObjectsHashTable];
    if (!p.hideRoute) {
        if (gDIRouteViews.count) {
            for (UIView *v in gDIRouteViews.allObjects) {
                id o = objc_getAssociatedObject(v, &kDIRouteOrigHidden);
                v.hidden = o ? [o boolValue] : NO;
            }
            [gDIRouteViews removeAllObjects];
            diMruFileLog(@"route 恢复(开关=关)");
        }
        return;
    }
    /* 已经藏好了就别每帧重扫(展开动画里 layout 会连续触发) */
    if (gDIRouteViews.count) {
        BOOL alive = YES;
        for (UIView *v in gDIRouteViews.allObjects) {
            if (!v.window) { alive = NO; break; }
            /* 3.0.111: 系统每次重排都会把 hidden 放出来 —— 以前这里"活着就 return",
               于是按钮闪一下又回来了(用户说的"再点一下又显示")。这里只补写一次
               hidden, 很便宜, 也不会打断系统布局。 */
            if (!v.hidden) v.hidden = YES;
        }
        if (alive) return;
        for (UIView *v in gDIRouteViews.allObjects) v.hidden = NO;
        [gDIRouteViews removeAllObjects];
    }
    CGFloat W = root.bounds.size.width, H = root.bounds.size.height;
    if (W < 200 || H < 90) return;      /* 小岛/展开动画前段不动 */
    UIView *hit = nil;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:root];
    NSUInteger budget = 1200;
    NSMutableString *dump = [NSMutableString string];
    while (stack.count && budget--) {
        UIView *v = stack.lastObject; [stack removeLastObject];
        if (v != root) {
            CGPoint c = [v.superview convertPoint:v.center toView:root];
            CGSize sz = v.bounds.size;
            if (diRouteNameHit(v)) {
                hit = v;
                [dump appendFormat:@"名 %@(%.0fx%.0f@%.0f,%.0f) ", NSStringFromClass(v.class),
                    sz.width, sz.height, c.x, c.y];
                break;
            }
            /* 兜底: 右下角那颗 20~80pt 的按钮。
               3.0.111: 阈值从 73% 收到 80%, 并且必须"贴着右边缘"(离右边 ≤16% 宽);
               播放控制键(上一首/播放/下一首)直接排除 —— 见 diRouteIsPlaybackControl。
               实测投送在 78%~88% 宽度上, 下一首在 ~70%, 收窄后两者彻底分开。 */
            if (!hit && c.x > W * 0.80 && (W - c.x) < W * 0.16
                && c.y > H * 0.52
                && sz.width >= 20 && sz.height >= 20 && sz.width <= 80 && sz.height <= 80
                && diRouteIsButtonish(v) && !diRouteIsPlaybackControl(v)) {
                hit = v;
                [dump appendFormat:@"位 %@(%.0fx%.0f@%.0f,%.0f) ", NSStringFromClass(v.class),
                    sz.width, sz.height, c.x, c.y];
            }
        }
        for (UIView *c in v.subviews) [stack addObject:c];
    }
    static NSString *lastSig; static CFAbsoluteTime lastT;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (!hit) {
        if (now - lastT > 10.0) {
            lastT = now;
            diMruFileLog([NSString stringWithFormat:@"route 未找到按钮 (root %.0fx%.0f)", W, H]);
        }
        return;
    }
    if (![gDIRouteViews containsObject:hit]) {
        objc_setAssociatedObject(hit, &kDIRouteOrigHidden, @(hit.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [gDIRouteViews addObject:hit];
    }
    hit.hidden = YES;
    diRouteHideHalo(hit);
    NSString *sig = [NSString stringWithFormat:@"%p_%@", (__bridge void *)hit, dump];
    if (![sig isEqualToString:lastSig]) {
        lastSig = [sig copy];
        diMruFileLog([NSString stringWithFormat:@"route 隐藏 %@ (root %.0fx%.0f) %@",
            NSStringFromClass(hit.class), W, H, dump]);
    }
}
/* 3.2.16: 歌词切歌瞬间系统会把 attributedText 整体换成原色新词, 下一次定时器/布局
   才轮到我们上色 —— 中间就露出"先变回原色再上色"。这里直接 hook UILabel 的两个
   setter: 系统一写新词, 只要这个标签在我们的上色集合里(或祖先在跟踪集合里),
   立刻同步补上颜色, 同一帧内完成, 不再有原色闪回。 */
static void diExpSyncLabel(UILabel *lb) {
    if (!lb || gDIExpInSet) return;
    DIExpTextParams pp; diMruExpandTextParams(&pp);
    if (!pp.ecOn || !gExpEcColors.count) return;
    BOOL tracked = (objc_getAssociatedObject(lb, &kDIExpTextOrigKey) != nil);
    if (!tracked) {
        UIView *v = lb.superview;
        int guard = 0;
        while (v && guard++ < 12) {
            if ((gDIExpColored && [gDIExpColored containsObject:(id)v])
                || (gDIActivityTexts && [gDIActivityTexts containsObject:v])) { tracked = YES; break; }
            v = v.superview;
        }
    }
    if (!tracked) return;
    if (!gDIExpColored) gDIExpColored = [NSHashTable weakObjectsHashTable];
    [gDIExpColored addObject:lb];
    CGFloat phase = pp.ecFlow ? (CGFloat)fmod(CFAbsoluteTimeGetCurrent() / 2.5, 1.0) : 0.0;
    BOOL prevIn = gDIExpInSet;
    gDIExpForce = YES;
    gDIExpInSet = NO;   /* 允许本次写入, 由 diExpColorOneLabel 内部再置位阻断递归 */
    @try { diExpColorOneLabel(lb, gExpEcColors, phase, pp.ecFlow); }
    @catch (__unused NSException *e) {}
    gDIExpForce = NO;
    gDIExpInSet = prevIn;
}
static IMP gDIExpOrigSetText;
static IMP gDIExpOrigSetAttr;
static void diExpHookSetText(id self, SEL _cmd, NSString *text) {
    if (gDIExpOrigSetText) ((void (*)(id, SEL, NSString *))gDIExpOrigSetText)(self, _cmd, text);
    @try { diExpSyncLabel((UILabel *)self); } @catch (__unused NSException *e) {}
}
static void diExpHookSetAttr(id self, SEL _cmd, NSAttributedString *attr) {
    if (gDIExpOrigSetAttr) ((void (*)(id, SEL, NSAttributedString *))gDIExpOrigSetAttr)(self, _cmd, attr);
    @try { diExpSyncLabel((UILabel *)self); } @catch (__unused NSException *e) {}
}
static void diExpInstallLabelHooks(void) {
    static BOOL hooked;
    if (hooked) return;
    Class uc = UILabel.class;
    if (!uc) return;
    MSHookMessageEx(uc, @selector(setText:), (IMP)diExpHookSetText, &gDIExpOrigSetText);
    MSHookMessageEx(uc, @selector(setAttributedText:), (IMP)diExpHookSetAttr, &gDIExpOrigSetAttr);
    hooked = YES;
    diMruFileLog(@"text 上色同步 hook 已装 (setText/setAttributedText)");
}
static void diActivityTextApply(UIView *root) {
    if (!NSThread.isMainThread) return;
    DIExpTextParams p; diMruExpandTextParams(&p);
    diTextAnchorLoadOnce();
    if (!gDIActivityTexts) gDIActivityTexts = [NSHashTable weakObjectsHashTable];
    static CFAbsoluteTime sSkipT; static NSString *sSkipWhy;
    static CFAbsoluteTime sEmptyT;
    /* 3.2.48: 歌词位置开关(expandTextOn/p.on)只控制"位置", 不再控制"颜色"。
       歌词上色完全由「展开颜色」(ecOn/字体颜色)决定 —— 修复用户反馈的
       "关闭歌词位置功能后歌词就没颜色、歌名却有"的问题。 */
    BOOL posOff = !p.on;
    NSString *why = nil;
    if (!root || !root.window) why = @"root 不在窗口上";
    else if (root.bounds.size.width < 120) why = [NSString stringWithFormat:@"root 太窄 %.0f",
               root.bounds.size.width];
    if (why) {
        /* root 真正不可用: 位置和颜色都还原(此时也收集不到歌词标签) */
        sEmptyT = 0;
        diActivityTextRestore();
        diActivityTextColorRestore();
        @try { KZLSWriteLyric(nil, nil); } @catch (__unused NSException *e) {}   /* 3.2.68: 歌词不在屏上, 停粒子 */
        if (![why isEqualToString:sSkipWhy] || CFAbsoluteTimeGetCurrent() - sSkipT > 8.0) {
            sSkipT = CFAbsoluteTimeGetCurrent(); sSkipWhy = [why copy];
            diMruFileLog([NSString stringWithFormat:@"text 跳过 %@", why]);
        }
        return;
    }
    /* 收集文字层(展开岛层级很浅) */
    NSMutableArray<UIView *> *cands = [NSMutableArray array];
    UIView *header = nil;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:root];
    NSUInteger budget = 1200;
    while (stack.count && budget--) {
        UIView *v = stack.lastObject; [stack removeLastObject];
        if (v != root && diTextIsCandidate(v, root)) {
            [cands addObject:v];
            if (!header && [NSStringFromClass(v.class) containsString:@"Header"]) header = v;
        }
        for (UIView *c in v.subviews) [stack addObject:c];
    }
    if (!cands.count) {
        /* 3.2.15: 歌词切换的瞬间系统可能短暂重建/隐藏头部, 不能立刻还原 ——
           否则歌词跳到系统位/上色被清掉, 看起来"变一下又归位/锁住"。持续 0.35s
           都没有头部才认为是真收起。 */
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (sEmptyT == 0) sEmptyT = now;
        if (now - sEmptyT > 0.35) {
            diActivityTextRestore();
            diActivityTextColorRestore();
            @try { KZLSWriteLyric(nil, nil); } @catch (__unused NSException *e) {}   /* 3.2.68: 停粒子 */
        }
        if (CFAbsoluteTimeGetCurrent() - sSkipT > 8.0) {
            sSkipT = CFAbsoluteTimeGetCurrent();
            sSkipWhy = @"候选=0";
            diMruFileLog([NSString stringWithFormat:@"text 跳过 候选=0 (root %.0fx%.0f)",
                root.bounds.size.width, root.bounds.size.height]);
        }
        return;
    }
    NSMutableArray<UIView *> *targets = [NSMutableArray array];
    if (header) {
        [targets addObject:header];
    } else {
        for (UIView *v in cands) {
            BOOL covered = NO;
            for (UIView *a = v.superview; a && a != root; a = a.superview) {
                if ([cands containsObject:a]) { covered = YES; break; }
            }
            if (!covered) [targets addObject:v];
        }
    }
    if (!targets.count) return;
    /* 3.2.15: 位置锁死 + 不打断系统布局 ——
       基准中心只在第一次见到该视图时记下(存在视图上), 之后每次布局都用同一个
       基准算目标位置; 再也不会每轮先把 transform 复位(那会触发额外布局/动画),
       也不会因为歌词换行导致头部尺寸/系统位置变化而抖一下。 */
    NSMutableArray<UIView *> *stable = [NSMutableArray array];
    NSMutableString *dump = [NSMutableString string];
    CGRect unionRect = CGRectNull;
    CGRect unionPos = CGRectNull;
    for (UIView *v in targets) {
        if (!v.superview) continue;
        CGSize bs = v.bounds.size;
        if (bs.height < 45.0 || bs.width < 100.0) {
            [dump appendFormat:@"%@(跳过 %.0fx%.0f) ", NSStringFromClass(v.class), bs.width, bs.height];
            continue;
        }
        NSDictionary *bd = objc_getAssociatedObject(v, &kDIExpBaseCenterKey);
        if (![bd isKindOfClass:NSDictionary.class]) {
            CGPoint cRoot = [v.superview convertPoint:v.center toView:root];
            bd = @{@"root": [NSValue valueWithCGPoint:cRoot],
                   @"sv": [NSValue valueWithCGPoint:v.center]};
            objc_setAssociatedObject(v, &kDIExpBaseCenterKey, bd, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        CGPoint c = [bd[@"root"] CGPointValue];
        CGRect r = CGRectMake(c.x - bs.width * 0.5, c.y - bs.height * 0.5, bs.width, bs.height);
        unionRect = CGRectIsNull(unionRect) ? r : CGRectUnion(unionRect, r);
        if (r.origin.y >= 0.0) unionPos = CGRectIsNull(unionPos) ? r : CGRectUnion(unionPos, r);
        [stable addObject:v];
        [dump appendFormat:@"%@(%.0fx%.0f@%.0f,%.0f) ", NSStringFromClass(v.class),
            bs.width, bs.height, r.origin.x, r.origin.y];
    }
    if (!stable.count) {
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (sEmptyT == 0) sEmptyT = now;
        if (now - sEmptyT > 0.35) {
            diActivityTextRestore();
            diActivityTextColorRestore();
            @try { KZLSWriteLyric(nil, nil); } @catch (__unused NSException *e) {}   /* 3.2.68: 停粒子 */
        }
        return;
    }
    sEmptyT = 0;
    /* 目标集合变了: 只还原真正离开集合的旧视图(新视图按自己的系统基准走) */
    if (gDIActivityTexts.count) {
        for (UIView *ov in [gDIActivityTexts allObjects]) {
            if ([stable containsObject:ov]) continue;
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            if (!CGAffineTransformIsIdentity(ov.transform)) ov.transform = CGAffineTransformIdentity;
            NSDictionary *bd = objc_getAssociatedObject(ov, &kDIExpBaseCenterKey);
            if ([bd isKindOfClass:NSDictionary.class]) {
                CGPoint pc = [bd[@"sv"] CGPointValue];
                if (fabs(ov.center.x - pc.x) > 0.3 || fabs(ov.center.y - pc.y) > 0.3) ov.center = pc;
            }
            [CATransaction commit];
            objc_setAssociatedObject(ov, &kDIExpBaseCenterKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [gDIActivityTexts removeObject:ov];
        }
    }
    CGPoint sysCenter = CGPointMake(CGRectGetMidX(unionRect), CGRectGetMidY(unionRect));
    CGRect anchorRect = CGRectIsNull(unionPos) ? unionRect : unionPos;
    CGPoint anchorCenter = CGPointMake(CGRectGetMidX(anchorRect), CGRectGetMidY(anchorRect));
    if (!gDIExpAnchorValid) {
        gDIExpAnchor = anchorCenter;
        gDIExpAnchorRoot = root.bounds.size;
        gDIExpAnchorValid = YES;
        NSString *ap = diTextAnchorPath();
        if (ap) [@{@"x": @(anchorCenter.x), @"y": @(anchorCenter.y)} writeToFile:ap atomically:YES];
        diMruFileLog([NSString stringWithFormat:@"text 锁定落点 (%.0f,%.0f) root %.0fx%.0f 落盘=%@",
            anchorCenter.x, anchorCenter.y, root.bounds.size.width, root.bounds.size.height,
            ap ? @"OK" : @"无路径"]);
    }
    /* 3.2.48: target/s 提到分支外, 供下面的日志共用; posOff 时用系统落点锚点(偏移 0)。 */
    CGFloat s = p.scale;
    CGPoint target = CGPointMake(gDIExpAnchor.x + (posOff ? 0 : p.x),
                                 gDIExpAnchor.y + (posOff ? 0 : p.y));
    if (posOff) {
        /* 3.2.48: 歌词位置开关关闭 —— 只把位置还原成系统原位, 颜色不在这里动,
           继续走到下面由 ecOn 独立决定上色, 保证歌词仍跟随字体色。 */
        diActivityTextRestore();
    } else {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        for (UIView *v in stable) {
            UIView *sv = v.superview;
            NSDictionary *bd = objc_getAssociatedObject(v, &kDIExpBaseCenterKey);
            CGPoint c0 = [bd[@"root"] CGPointValue];
            CGPoint nRoot = CGPointMake(target.x + (c0.x - sysCenter.x) * s,
                                        target.y + (c0.y - sysCenter.y) * s);
            CGAffineTransform want = CGAffineTransformMakeScale(s, s);
            CGPoint wantC = [root convertPoint:nRoot toView:sv];
            BOOL sameT = CGAffineTransformEqualToTransform(v.transform, want);
            BOOL sameC = (fabs(v.center.x - wantC.x) < 0.3 && fabs(v.center.y - wantC.y) < 0.3);
            if (!sameT) v.transform = want;
            if (!sameC) v.center = wantC;
            [gDIActivityTexts addObject:v];
        }
        [CATransaction commit];
    }
    /* 3.3.0/3.2.15 + 3.2.48: 上色只看 ecOn(展开颜色/字体颜色), 与歌词位置开关彻底解耦。
       posOff 时 gDIActivityTexts 被还原清空不影响这里 —— stable 是本轮现收集的标签,
       diActivityTextColorApply 用 stable 上色并把标签登记进 gDIExpColored。 */
    if (p.ecOn) diActivityTextColorApply(stable, NO);
    else diActivityTextColorRestore();
    static NSString *lastDump; static CFAbsoluteTime lastLogT;
    NSString *sig = [NSString stringWithFormat:@"%.0f_%.0f_%.0f_%@", p.x, p.y, p.scale * 100, dump];
    if (![sig isEqualToString:lastDump] || CFAbsoluteTimeGetCurrent() - lastLogT > 15.0) {
        lastDump = [sig copy];
        lastLogT = CFAbsoluteTimeGetCurrent();
        diMruFileLog([NSString stringWithFormat:@"text 移动 %lu 层(%@) 偏移(%.0f,%.0f) 缩放 %.0f%% 落点(%.0f,%.0f) [%@]",
            (unsigned long)stable.count, header ? @"头部容器" : @"逐标签",
            p.x, p.y, p.scale * 100, target.x, target.y, dump]);
        diMruReport(@"text", [NSString stringWithFormat:@"n%lu_%.0f_%.0f_%.0f_%@",
            (unsigned long)stable.count, p.x, p.y, p.scale * 100, header ? @"h" : @"l"]);
    }
    /* 3.2.67: 歌词飘散 —— 把当前歌词文字写进跨进程 plist, 供 SpringBoard 侧生成文字粒子 */
    @try { KZLSWriteLyric(root, stable); } @catch (__unused NSException *e) {}
}
/* 2.8.85: 控制器每次布局后重新应用一次 —— 系统会重排标签, 只在定时器里改会被覆盖 */
static IMP gDIActivityOrigTextLayout;
static void diActivityTextLayout(id self, SEL cmd) {
    if (gDIActivityOrigTextLayout) ((void (*)(id, SEL))gDIActivityOrigTextLayout)(self, cmd);
    @try {
        if ([self isKindOfClass:UIViewController.class]) {
            UIViewController *vc = (UIViewController *)self;
            if (vc.isViewLoaded) {
                diActivityHideRoute(vc.view);
                diActivityTextApply(vc.view);
            }
        }
    } @catch (__unused NSException *e) {}
}
/* ===== 2.8.86: 文字 hook 独立安装, 可重试 =====
   上一版的死结: `if (installed) return;` 在文字 hook **之前**, 而这个 hook 只在
   diActivityStart 调一次 —— 那时 MRUActivityNowPlayingViewController 往往还没被
   runtime 注册(要等展开过第一次), 于是 textHooked 永远是 NO, 之后再也不会重试。
   333 日志里一条 text 都没有, 就是这个原因。 */
static void diActivityInstallTextHook(void) {
    static BOOL hooked;
    if (hooked) return;
    Class vcCls = NSClassFromString(@"MRUActivityNowPlayingViewController");
    if (!vcCls) return;                 /* 类还没加载, 下一轮心跳再来 */
    SEL sel = @selector(viewDidLayoutSubviews);
    if (!class_getInstanceMethod(vcCls, sel)) return;
    MSHookMessageEx(vcCls, sel, (IMP)diActivityTextLayout, &gDIActivityOrigTextLayout);
    diExpInstallLabelHooks();
    hooked = YES;
    diMruFileLog([NSString stringWithFormat:@"text hook 已装 %@ (orig=%@)",
        NSStringFromClass(vcCls), gDIActivityOrigTextLayout ? @"有" : @"无"]);
}

static void diActivityLayout(id self, SEL cmd) {
    if (gDIActivityOrigLayout) ((void (*)(id, SEL))gDIActivityOrigLayout)(self, cmd);
    /* [切出时删除] diActivityRegister: 专辑遮罩功能，本模块不含 */
    /* 2.8.86: 展开岛自己每次布局都补一次文字位置 —— 系统重排会把我们改过的
       center/transform 覆盖回去, 只在 1 秒心跳里改会出现"动一下就弹回"。 */
    @try {
        static CFAbsoluteTime tText;
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        DIExpTextParams _pp; diMruExpandTextParams(&_pp);
        CFTimeInterval gap = (_pp.ecOn && _pp.ecFlow) ? 0.06 : 0.3;
        if (now - tText > gap) {
            UIViewController *vc = diActivityAncestorVC((UIView *)self);
            if (vc && vc.isViewLoaded) { tText = now; diActivityTextApply(vc.view); }
        }
    } @catch (__unused NSException *e) {}
}

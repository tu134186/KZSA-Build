/* ===== 3.2.54: 粒子背景(移植 Particles 0.6.74) =====
   款式 6~8: 黑色星空/星云漫游/旋涡星系(3.2.55 起其余七款素材已删除)。
   每款一个离屏 ParticleEffect(纯 CA 图层, 无 displaylink/无逐帧 CPU), 画布跟随岛尺寸;
   尺寸变化时 0.22s 防抖重建, 避免展开动画期间反复重建。 */
static NSString *const kDIParticleRootPrefix = @"DIParticleBg";
static char kDIParticleFxKey;
static char kDIParticleBuiltSizeKey;
static char kDIParticleGenKey;

static NSString *diParticleStyleName(NSInteger style) {
    /* 3.2.55: 只保留 黑色星空/星云漫游/旋涡星系 三款(其余七款素材已删除) */
    switch (style) {
        case 6:  return @"stars";
        case 7:  return @"nebula";
        case 8:  return @"galaxy";
    }
    return nil;
}
static BOOL diParticleIsRoot(CALayer *l) {
    NSString *nm = l.name;
    return nm && [nm hasPrefix:kDIParticleRootPrefix];
}
static void diParticleRemoveFrom(CALayer *host) {
    for (CALayer *sl in [host.sublayers copy]) if (diParticleIsRoot(sl)) [sl removeFromSuperlayer];
}
static void diParticlePurgeLayer(CALayer *layer) {
    for (CALayer *sl in [layer.sublayers copy]) {
        if (diParticleIsRoot(sl)) [sl removeFromSuperlayer];
        else diParticlePurgeLayer(sl);
    }
}
static void diParticlePurgeAll(void) {
    diForEachWindow(^(UIWindow *w){ diParticlePurgeLayer(w.layer); });
}
static void diParticleApplyGeo(CALayer *root, CGRect b) {
    root.bounds = CGRectMake(0, 0, MAX(1.0, b.size.width), MAX(1.0, b.size.height));
    root.position = CGPointMake(b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
    root.cornerRadius = MIN(b.size.height * 0.5, 44.0);
}
static void diParticleCreate(UIView *host, NSInteger style, CGRect b) {
    NSString *styleName = diParticleStyleName(style);
    if (!styleName) return;
    NSString *nm = [NSString stringWithFormat:@"%@_%ld", kDIParticleRootPrefix, (long)style];
    CALayer *root = diZGRootMake(nm, b);
    ParticleEffect *fx = [[ParticleEffect alloc] initWithStyle:styleName size:b.size];
    if (!fx) return;
    fx.canvas.frame = root.bounds;
    [root addSublayer:fx.canvas];
    /* root 被移除时关联对象一起释放 -> ParticleEffect dealloc 自动 stop 停掉全部动画 */
    objc_setAssociatedObject(root, &kDIParticleFxKey, fx, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(root, &kDIParticleBuiltSizeKey, [NSValue valueWithCGSize:b.size], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [host.layer insertSublayer:root atIndex:0];
    RLog(@"[粒子背景354] 新建 style=%ld(%@) 画布=%.0fx%.0f host=%.0fx%.0f",
         (long)style, styleName, b.size.width, b.size.height, host.bounds.size.width, host.bounds.size.height);
}
static void diParticleBuild(UIView *host, NSInteger style) {
    CALayer *hl = host.layer;
    CGRect b = diZGDrawRect(host);
    if (b.size.width < 20 || b.size.height < 12) { diParticleRemoveFrom(hl); return; }
    NSString *nm = [NSString stringWithFormat:@"%@_%ld", kDIParticleRootPrefix, (long)style];
    CALayer *root = nil;
    for (CALayer *sl in [hl.sublayers copy]) {
        if ([sl.name isEqualToString:nm]) root = sl;
        else if (diParticleIsRoot(sl)) [sl removeFromSuperlayer];
    }
    if (root) {
        NSValue *built = objc_getAssociatedObject(root, &kDIParticleBuiltSizeKey);
        CGSize bs = built ? built.CGSizeValue : CGSizeZero;
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        diParticleApplyGeo(root, b);
        [CATransaction commit];
        if (fabs(bs.width - b.size.width) > 2.0 || fabs(bs.height - b.size.height) > 2.0) {
            NSNumber *gen = @(arc4random());
            objc_setAssociatedObject(root, &kDIParticleGenKey, gen, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            __weak CALayer *wr = root;
            __weak UIView *wh = host;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.22 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                CALayer *r = wr; UIView *h = wh;
                if (!r || !h || r.superlayer != h.layer) return;
                if (![objc_getAssociatedObject(r, &kDIParticleGenKey) isEqual:gen]) return;
                NSValue *cb = objc_getAssociatedObject(r, &kDIParticleBuiltSizeKey);
                CGSize cs = cb ? cb.CGSizeValue : CGSizeZero;
                CGRect nb = diZGDrawRect(h);
                if (fabs(cs.width - nb.size.width) > 2.0 || fabs(cs.height - nb.size.height) > 2.0) {
                    [r removeFromSuperlayer];
                    diParticleCreate(h, style, nb);
                }
            });
        }
        return;
    }
    diParticleRemoveFrom(hl);
    diParticleCreate(host, style, b);
}


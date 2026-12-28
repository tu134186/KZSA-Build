/* ===== 3.2.79: iOS17 频谱背景透明化 (在 3.2.78 清除黑底基础上, 去掉露出的彩色底) =====
   561 反馈: 3.2.78 把黑底清掉后, 频谱区域露出了一层彩色(封面采样色/渐变)矩形底块。
   原因: 3.2.78 只清 backgroundColor + 隐藏 4 个 artwork 命名层, 没处理:
     · 非保护层的 contents(封面模糊背景图);
     · 非我们的 CAGradientLayer(背景渐变层);
     · 子视图内部被系统重新设回的背景 / 内容。
   本版策略(只保条、其余全透明):
     ① 找到 barsView(排除 wave.layer 自身) 整棵图层子树 + 名字以 MRWR 开头的层
        (wavecolor 的 overlay/flow 等) 作为"保护集", 一根头发都不动;
     ② 其余所有子层: 背景清透明、opaque=NO; 名字为 artwork/fallback 或
        是 CAGradientLayer 的 → 去动画 + NSNull actions + hidden + opacity=0;
        铺满整块波形区域(宽高都 >= 根 50%)的 contents 背景图 → 置 nil;
     ③ 所有子视图: 背景色清透明、opaque=NO(不隐藏, 不碰 UIControl);
     ④ 生命周期 hook + setter hook + 0.25s 守护扫描全部保留, 继续防系统回写。 */

#include <sys/sysctl.h>
#include <signal.h>
#include <strings.h>

static BOOL diW17IsIOS17(void) {
    static int mj = -1;
    if (mj < 0) mj = (int)NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
    return mj >= 17;
}
static NSString *diW17ColorAlphaStr(UIColor *c) {
    if (!c || ![c isKindOfClass:UIColor.class]) return @"nil";
    return [NSString stringWithFormat:@"%.2f", CGColorGetAlpha(c.CGColor)];
}
static id diW17BgCall(id obj, NSString *name) {
    if (!obj) return nil;
    SEL sel = NSSelectorFromString(name);
    if (![obj respondsToSelector:sel]) return nil;
    @try {
        typedef id (*Fn)(id, SEL, ...);
        Fn f = (Fn)[obj methodForSelector:sel];
        return f(obj, sel);
    } @catch (__unused NSException *e) { return nil; }
}
static char kDIW17BgLoggedKey;
static NSHashTable<UIView *> *gDIW17BgViews;
static NSMutableSet<NSString *> *gDIW17BgHooked;
static BOOL gDIW17BgCleanLogged = NO;
static BOOL gDIW17BgSweepStarted = NO;
static BOOL gDIW17BgApplying = NO;
static dispatch_source_t gDIW17BgTimer;

static void diW17BgRemember(UIView *v) {
    if (!v) return;
    if (!gDIW17BgViews) gDIW17BgViews = [NSHashTable weakObjectsHashTable];
    [gDIW17BgViews addObject:v];
}
static NSString *diW17Cls(id o) { return o ? NSStringFromClass([o class]) : @"nil"; }
static NSDictionary *diW17NullActions(void) {
    static NSDictionary *d;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        d = @{@"backgroundColor": NSNull.null, @"hidden": NSNull.null,
              @"opacity": NSNull.null, @"contents": NSNull.null,
              @"bounds": NSNull.null, @"position": NSNull.null,
              @"transform": NSNull.null};
    });
    return d;
}
/* 频谱条容器: 只认明确的 bars 容器属性, 拿不到就返回 nil(不拿 wave.layer 充数, 避免保护失效) */
static CALayer *diW17BarsLayer(UIView *v) {
    for (NSString *k in @[@"barsView", @"_barsView", @"barsContainerView", @"_barsContainerView", @"barsLayer", @"_barsLayer"]) {
        id o = diW17BgCall(v, k);
        if (!o && [k hasPrefix:@"_"]) {
            Ivar iv = class_getInstanceVariable(v.class, k.UTF8String);
            if (iv) o = object_getIvar(v, iv);
        }
        if ([o isKindOfClass:UIView.class]) return [(UIView *)o layer];
        if ([o isKindOfClass:CALayer.class]) return (CALayer *)o;
    }
    return nil;
}
static void diW17ProtectLayer(CALayer *ly, NSMutableSet<CALayer *> *set, int depth) {
    if (!ly || depth > 8) return;
    [set addObject:ly];
    for (CALayer *s in [ly.sublayers copy]) diW17ProtectLayer(s, set, depth + 1);
}
static BOOL diW17IsArtLayer(NSString *name) {
    return [name isEqualToString:@"artworkLayer"] || [name isEqualToString:@"artworkDimLayer"]
        || [name isEqualToString:@"artworkLightenLayer"] || [name isEqualToString:@"fallbackLayer"];
}
/* 清一整棵图层树: 保护集(频谱条)与 MRWR 层完全不动, 其余背景/渐变/铺满型背景图全部清除 */
static void diW17CleanTree(CALayer *ly, NSMutableSet<CALayer *> *protect, CGSize rootSize,
                           BOOL isRoot, NSMutableString *dump, int *dumpCount, int depth) {
    if (!ly || depth > 10) return;
    NSString *nm = ly.name ?: @"";
    if ([nm hasPrefix:@"MRWR"]) return;                 /* wavecolor overlay / flow */
    if (!isRoot && [protect containsObject:ly]) return; /* 频谱条子树整棵跳过 */
    if (dump && *dumpCount < 70) {
        (*dumpCount)++;
        UIColor *bgc = ly.backgroundColor ? [UIColor colorWithCGColor:ly.backgroundColor] : nil;
        [dump appendFormat:@" L%d{%@/%@ %.0fx%.0f bg=%@ op=%d hid=%d oc=%d} ",
         depth, diW17Cls(ly), nm.length ? nm : @"-", ly.bounds.size.width, ly.bounds.size.height,
         diW17ColorAlphaStr(bgc), ly.opaque ? 1 : 0, ly.hidden ? 1 : 0, ly.contents != nil ? 1 : 0];
    }
    if (ly.opaque) ly.opaque = NO;
    if (ly.backgroundColor) ly.backgroundColor = UIColor.clearColor.CGColor;
    BOOL gradient = [ly isKindOfClass:CAGradientLayer.class];
    if (diW17IsArtLayer(nm) || gradient) {
        if ([ly respondsToSelector:@selector(removeAllAnimations)]) [ly removeAllAnimations];
        @try { ly.actions = diW17NullActions(); } @catch (__unused NSException *e) {}
        ly.hidden = YES;
        ly.opacity = 0.0f;
    }
    /* 铺满整块波形区域的背景图(封面模糊色块等) → 清掉; 小块封面图保留 */
    if (ly.contents && rootSize.width > 1.0 && rootSize.height > 1.0 &&
        ly.bounds.size.width >= rootSize.width * 0.5 && ly.bounds.size.height >= rootSize.height * 0.5) {
        ly.contents = nil;
    }
    for (CALayer *s in [ly.sublayers copy])
        diW17CleanTree(s, protect, rootSize, NO, dump, dumpCount, depth + 1);
}
static void diW17BgCleanView(UIView *v, int depth, NSMutableString *dump, int *dumpCount) {
    if (!v || depth > 7) return;
    NSString *cn = diW17Cls(v);
    if ([cn hasPrefix:@"MRWR"]) return;
    if (dump && *dumpCount < 70) {
        (*dumpCount)++;
        [dump appendFormat:@" V%d{%@ %.0fx%.0f bg=%@ op=%d hid=%d} ",
         depth, cn, v.bounds.size.width, v.bounds.size.height,
         diW17ColorAlphaStr(v.backgroundColor), v.opaque ? 1 : 0, v.hidden ? 1 : 0];
    }
    if (![v isKindOfClass:UIControl.class] && ![cn containsString:@"Button"]) {
        if (v.opaque) v.opaque = NO;
        if (v.backgroundColor) v.backgroundColor = UIColor.clearColor;
        if (v.layer.backgroundColor) v.layer.backgroundColor = UIColor.clearColor.CGColor;
    }
    for (UIView *s in v.subviews) diW17BgCleanView(s, depth + 1, dump, dumpCount);
}
static void diW17BgApply(UIView *v) {
    if (!v || !diW17IsIOS17()) return;
    if (![v isKindOfClass:UIView.class]) return;
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            @try { diW17BgApply(v); } @catch (__unused NSException *e) {}
        });
        return;
    }
    if (gDIW17BgApplying) return;
    gDIW17BgApplying = YES;
    @try {
        NSMutableString *dump = nil;
        int dumpCount = 0;
        BOOL wantDump = !objc_getAssociatedObject(v, &kDIW17BgLoggedKey);
        if (wantDump) dump = [NSMutableString string];
        NSMutableSet<CALayer *> *protect = [NSMutableSet set];
        CALayer *bars = diW17BarsLayer(v);
        if (bars && bars != v.layer) diW17ProtectLayer(bars, protect, 0);
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        if (v.opaque) v.opaque = NO;
        if (v.backgroundColor) v.backgroundColor = UIColor.clearColor;
        if (v.layer.backgroundColor) v.layer.backgroundColor = UIColor.clearColor.CGColor;
        CGSize rootSize = v.bounds.size;
        diW17CleanTree(v.layer, protect, rootSize, YES, dump, &dumpCount, 0);
        diW17BgCleanView(v, 0, dump, &dumpCount);
        [CATransaction commit];
        if (wantDump) {
            objc_setAssociatedObject(v, &kDIW17BgLoggedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (!gDIW17BgCleanLogged) {
                gDIW17BgCleanLogged = YES;
                NSString *tree = dump.length > 2200 ? [[dump substringToIndex:2200] stringByAppendingString:@"..."] : dump;
                NSMutableString *anc = [NSMutableString string];
                UIView *a = v.superview;
                for (int dep = 0; dep < 4 && a; dep++) {
                    [anc appendFormat:@" %@%.0fx%.0f bg=%@ op=%d |",
                     diW17Cls(a), a.bounds.size.width, a.bounds.size.height,
                     diW17ColorAlphaStr(a.backgroundColor), a.opaque ? 1 : 0];
                    a = a.superview;
                }
                diMruFileLog([NSString stringWithFormat:
                    @"[频谱透明379] 已清理 %@ %.0fx%.0f bars=%d | 祖先:%@",
                    diW17Cls(v), v.bounds.size.width, v.bounds.size.height, bars ? 1 : 0, anc]);
                diMruFileLog([NSString stringWithFormat:@"[频谱透明379] 子树: %@", tree]);
            }
        }
    } @catch (__unused NSException *e) {
    } @finally {
        gDIW17BgApplying = NO;
    }
}
static void diW17BgTouch(id obj) {
    if (![obj isKindOfClass:UIView.class]) return;
    if (!diW17IsIOS17()) return;
    diW17BgRemember((UIView *)obj);
    diW17BgApply((UIView *)obj);
}
static void diW17BgHookNoArg(Class cls, NSString *selName) {
    SEL sel = NSSelectorFromString(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || method_getNumberOfArguments(m) != 2) return;
    char rt[16] = {0};
    method_getReturnType(m, rt, sizeof(rt));
    if (rt[0] != 'v') return;
    __block IMP orig = NULL;
    IMP rep = imp_implementationWithBlock(^(id obj) {
        if (orig) ((void (*)(id, SEL))orig)(obj, sel);
        @try { diW17BgTouch(obj); } @catch (__unused NSException *e) {}
    });
    MSHookMessageEx(cls, sel, rep, &orig);
}
static void diW17BgHookBoolArg(Class cls, NSString *selName) {
    SEL sel = NSSelectorFromString(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || method_getNumberOfArguments(m) != 3) return;
    __block IMP orig = NULL;
    IMP rep = imp_implementationWithBlock(^(id obj, BOOL flag) {
        if (orig) ((void (*)(id, SEL, BOOL))orig)(obj, sel, flag);
        @try { diW17BgTouch(obj); } @catch (__unused NSException *e) {}
    });
    MSHookMessageEx(cls, sel, rep, &orig);
}
static void diW17BgHookObjArg(Class cls, NSString *selName) {
    SEL sel = NSSelectorFromString(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || method_getNumberOfArguments(m) != 3) return;
    __block IMP orig = NULL;
    IMP rep = imp_implementationWithBlock(^(id obj, id arg) {
        if (orig) ((void (*)(id, SEL, id))orig)(obj, sel, arg);
        @try { diW17BgTouch(obj); } @catch (__unused NSException *e) {}
    });
    MSHookMessageEx(cls, sel, rep, &orig);
}
static BOOL diW17MaybeMRUClass(void);
static void diW17BgHookClass(Class cls) {
    if (!cls) return;
    NSString *cname = NSStringFromClass(cls);
    if (!gDIW17BgHooked) gDIW17BgHooked = [NSMutableSet set];
    if ([gDIW17BgHooked containsObject:cname]) return;
    [gDIW17BgHooked addObject:cname];
    for (NSString *n in @[@"didMoveToWindow", @"layoutSubviews", @"updateLayers",
                          @"updateVisualStyle", @"updateArtworkFilters"]) diW17BgHookNoArg(cls, n);
    diW17BgHookObjArg(cls, @"setBackgroundColor:");
    diW17BgHookBoolArg(cls, @"setOpaque:");
    diW17BgHookBoolArg(cls, @"setHidden:");
    if (diW17MaybeMRUClass()) {
        diMruFileLog([NSString stringWithFormat:@"[频谱透明379] hook %@ os=%@",
            cname, NSProcessInfo.processInfo.operatingSystemVersionString ?: @"?"]);
    }
}
static BOOL diW17MaybeMRUClass(void) {
    static int is = -1;
    if (is < 0) {
        NSString *proc = NSProcessInfo.processInfo.processName.lowercaseString ?: @"";
        NSString *bundle = NSBundle.mainBundle.bundleIdentifier.lowercaseString ?: @"";
        is = ([proc containsString:@"mediaremote"] || [bundle containsString:@"mediaremote"] ||
              [proc containsString:@"springboard"]) ? 1 : 0;
    }
    return is == 1;
}
static void diW17BgSweepTick(void) {
    if (!gDIW17BgViews) return;
    NSArray<UIView *> *vs = gDIW17BgViews.allObjects;
    for (UIView *v in vs) { @try { diW17BgApply(v); } @catch (__unused NSException *e) {} }
}
static void diW17BgStartSweep(void) {
    if (gDIW17BgSweepStarted) return;
    gDIW17BgSweepStarted = YES;
    gDIW17BgTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(gDIW17BgTimer, dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC),
                              250 * NSEC_PER_MSEC, 80 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(gDIW17BgTimer, ^{
        @try { diW17BgSweepTick(); } @catch (__unused NSException *e) {}
    });
    dispatch_resume(gDIW17BgTimer);
}
static void diW17BgScanView(UIView *root, int depth) {
    if (!root || depth > 40) return;
    NSString *cn = diW17Cls(root);
    if ([cn containsString:@"Waveform"]) {
        diW17BgRemember(root);
        @try { diW17BgApply(root); } @catch (__unused NSException *e) {}
        return;
    }
    for (UIView *s in root.subviews) diW17BgScanView(s, depth + 1);
}
static void diW17BgScanAll(void) {
    Class appCls = NSClassFromString(@"UIApplication");
    if (!appCls || ![appCls respondsToSelector:@selector(sharedApplication)]) return;
    @try {
        id app = ((id (*)(id, SEL))objc_msgSend)(appCls, @selector(sharedApplication));
        id wins = [app isKindOfClass:UIView.class] ? nil : [app valueForKey:@"windows"];
        if (![wins isKindOfClass:NSArray.class]) return;
        for (id w in (NSArray *)wins) {
            if ([w isKindOfClass:UIView.class]) diW17BgScanView((UIView *)w, 0);
        }
    } @catch (__unused NSException *e) {}
}
static NSString *diW17MruProcDesc(void) {
    return [NSString stringWithFormat:@"proc=%@ bundle=%@ os=%@",
            NSProcessInfo.processInfo.processName ?: @"?",
            NSBundle.mainBundle.bundleIdentifier ?: @"?",
            NSProcessInfo.processInfo.operatingSystemVersionString ?: @"?"];
}
static void diW17BgMarkMRUVersion(void) {
    NSString *dir = diMruSelfDir();
    if (!dir.length) return;
    NSString *vp = [dir stringByAppendingPathComponent:@"mru_ver.plist"];
    NSDictionary *old = [NSDictionary dictionaryWithContentsOfFile:vp];
    if ([old isKindOfClass:NSDictionary.class] && [old[@"mru"] isEqualToString:DI_VERSION]) return;
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    if ([old isKindOfClass:NSDictionary.class]) [d addEntriesFromDictionary:old];
    d[@"mru"] = DI_VERSION;
    d[@"t"] = @(CFAbsoluteTimeGetCurrent());
    [d writeToFile:vp atomically:YES];
}
static void diW17BgKickMRUIfStale(void) {
    if (!diW17IsIOS17()) return;
    NSString *dir = diMruSharedDir();
    if (!dir.length) { RLog(@"[频谱透明379] 版本握手: 找不到 MRU 容器"); return; }
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *vp = [dir stringByAppendingPathComponent:@"mru_ver.plist"];
    NSDictionary *old = [NSDictionary dictionaryWithContentsOfFile:vp];
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    if ([old isKindOfClass:NSDictionary.class]) [d addEntriesFromDictionary:old];
    BOOL same = [d[@"mru"] isEqualToString:DI_VERSION] && [d[@"want"] isEqualToString:DI_VERSION];
    RLog(@"[频谱透明379] 启动检查: 本版=%@ MRU记录=%@ want=%@",
         DI_VERSION, d[@"mru"] ?: @"(无)", d[@"want"] ?: @"(无)");
    if (same) return;
    d[@"want"] = DI_VERSION;
    [d writeToFile:vp atomically:YES];
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0};
    size_t sz = 0;
    if (sysctl(mib, 4, NULL, &sz, NULL, 0) != 0 || sz == 0) return;
    struct kinfo_proc *kb = (struct kinfo_proc *)malloc(sz);
    if (!kb) return;
    int killed = 0;
    if (sysctl(mib, 4, kb, &sz, NULL, 0) == 0) {
        int n = (int)(sz / sizeof(struct kinfo_proc));
        for (int i = 0; i < n; i++) {
            const char *nm = kb[i].kp_proc.p_comm;
            if (!nm) continue;
            if (strncasecmp(nm, "MediaRemoteUI", 16) == 0) {
                pid_t pid = kb[i].kp_proc.p_pid;
                if (pid > 1 && kill(pid, SIGTERM) == 0) killed++;
            }
        }
    }
    free(kb);
    RLog(@"[频谱透明379] 版本握手: MRU 记录 %@ ≠ 本版 %@ → 已请求重启 MediaRemoteUI(killed=%d)",
         d[@"mru"] ?: @"(无)", DI_VERSION, killed);
}
static void diW17BgLogClasses(void) {
    NSMutableArray *hits = [NSMutableArray array];
    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    if (classes) {
        for (unsigned int i = 0; i < count; i++) {
            NSString *n = NSStringFromClass(classes[i]);
            if ([n containsString:@"Waveform"] && [classes[i] isSubclassOfClass:UIView.class])
                [hits addObject:n];
        }
        free(classes);
    }
    if (diW17MaybeMRUClass() && hits.count) {
        diMruFileLog([NSString stringWithFormat:@"[频谱透明379] 波形类: %@",
            [[hits sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","]]);
    }
}
static void diW17BgEnsure(void) {
    if (!diW17IsIOS17()) return;
    static CFAbsoluteTime lastScan = 0;
    CFAbsoluteTime nowScan = CFAbsoluteTimeGetCurrent();
    if (nowScan - lastScan < 1.0) return;
    lastScan = nowScan;
    static BOOL loggedNone = NO;
    NSMutableArray *targets = [NSMutableArray array];
    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    if (classes) {
        for (unsigned int i = 0; i < count; i++) {
            Class c = classes[i];
            NSString *n = NSStringFromClass(c);
            if (![n containsString:@"Waveform"] || ![c isSubclassOfClass:UIView.class]) continue;
            [targets addObject:c];
        }
        free(classes);
    }
    Class primary = NSClassFromString(@"MRUWaveformView");
    if (primary && ![targets containsObject:primary]) [targets insertObject:primary atIndex:0];
    if (!targets.count) {
        if (!loggedNone && diW17MaybeMRUClass()) {
            loggedNone = YES;
            diMruFileLog([NSString stringWithFormat:@"[频谱透明379] 暂未找到波形类 (%@)", diW17MruProcDesc()]);
        }
        return;
    }
    for (Class c in targets) {
        @try { diW17BgHookClass(c); } @catch (__unused NSException *e) {}
    }
    if (!gDIW17BgHooked.count) return;
    if (diW17MaybeMRUClass()) diW17BgMarkMRUVersion();
    diW17BgStartSweep();
    dispatch_async(dispatch_get_main_queue(), ^{
        @try { diW17BgScanAll(); } @catch (__unused NSException *e) {}
    });
    if (diW17MaybeMRUClass()) {
        static BOOL loggedTree;
        if (!loggedTree) {
            loggedTree = YES;
            diW17BgLogClasses();
            diMruFileLog([NSString stringWithFormat:@"[频谱透明379] 已安装 hook, 目标类=%@ | %@",
                gDIW17BgHooked.allObjects ?: @[], diW17MruProcDesc()]);
        }
    }
}
__attribute__((constructor)) static void diW17BgStart(void) {
    if (!diW17IsIOS17()) return;
    if (diW17MaybeMRUClass()) {
        diMruFileLog([NSString stringWithFormat:@"[频谱透明379] 启动 本版=%@ | %@ cls=%d",
            DI_VERSION, diW17MruProcDesc(), NSClassFromString(@"MRUWaveformView") != nil ? 1 : 0]);
    }
    dispatch_async(dispatch_get_main_queue(), ^{ @try { diW17BgEnsure(); } @catch (__unused NSException *e) {} });
    const int retries[] = {1, 2, 4, 8, 15, 25, 40, 60, 90, 120, 180, 240, 300};
    for (int i = 0; i < 13; i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)retries[i] * NSEC_PER_SEC),
                       dispatch_get_main_queue(), ^{ @try { diW17BgEnsure(); } @catch (__unused NSException *e) {} });
    }
}

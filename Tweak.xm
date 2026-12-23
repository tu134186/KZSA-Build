#import "KZTweakCommon.h"

#pragma mark - 日志

static NSMutableString *gDump = nil;
static void KZFlush(void) {
    if (!gDump) return;
    CFPreferencesSetAppValue(CFSTR("dump"), (__bridge CFStringRef)[gDump copy], CFSTR(KZ_DOMAIN));
    CFPreferencesSetAppValue(CFSTR("ver"), (__bridge CFStringRef)[NSString stringWithUTF8String:KZ_VER], CFSTR(KZ_DOMAIN));
    CFPreferencesAppSynchronize(CFSTR(KZ_DOMAIN));
}
static void PLog(NSString *fmt, ...) {
    if (!gDump) gDump = [NSMutableString string];
    va_list ap; va_start(ap, fmt);
    NSString *body = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    if (gDump.length < 60000) [gDump appendFormat:@"%@\n", body];
    KZFlush();
}
static NSMutableSet *gSeen = nil;
void KZOnce(NSString *key, NSString *msg) {
    if (!gSeen) gSeen = [NSMutableSet set];
    if ([gSeen containsObject:key]) return;
    [gSeen addObject:key];
    if (msg.length) PLog(@"%@", msg);
}

// 2.0.23：@catch 兜底计数（异常被吞掉的次数 + 最后一次异常，写进 cvlog/偏好 caught）
NSInteger gKZCaughtCount = 0;
NSString *gKZLastCaught = nil;
void KZCaught(NSString *where, id e) {
    gKZCaughtCount++;
    NSString *desc = @"?";
    if ([e isKindOfClass:[NSException class]]) desc = [(NSException *)e reason] ?: @"(nil reason)";
    else if (e) desc = [e description];
    gKZLastCaught = [NSString stringWithFormat:@"%@ %@", where ?: @"?", desc ?: @"?"];
}
#pragma mark - 偏好

// 偏好键名集中管理（字符串值与原代码逐字一致）
NSString *const kKZKeyEnabled = @"enabled";
NSString *const kKZKeyHideDot = @"hideDot";
NSString *const kKZKeyBreathe = @"breathe";
NSString *const kKZKeyBreatheDur = @"breatheDur";
NSString *const kKZKeyBreatheMin = @"breatheMin";
NSString *const kKZKeyScale = @"scale";
NSString *const kKZKeyOffX = @"offX";
NSString *const kKZKeyOffY = @"offY";
NSString *const kKZKeyDuration = @"duration";
NSString *const kKZKeyEyeRoot = @"eyeRoot";
NSString *const kKZKeyEyeSet = @"eyeSet";
NSString *const kKZKeyDanceRoot = @"danceRoot";
NSString *const kKZKeyDanceSet = @"danceSet";
NSString *const kKZKeyDanceSpeed = @"danceSpeed";
NSString *const kKZKeyDanceOn = @"danceOn";
NSString *const kKZKeyStretchOn = @"stretchOn";

// 2.0.22：偏好快照缓存（0.5 秒 TTL；收到设置变更通知立刻清空，立即生效）
static NSDictionary *gPrefSnap = nil;
static double gPrefSnapAt = 0;
static void KZPrefCacheClear(void) { gPrefSnap = nil; gPrefSnapAt = 0; }

static NSArray<NSString *> *KZPrefSnapKeys(void) {
    static NSArray<NSString *> *keys = nil;
    if (!keys) {
        keys = @[ kKZKeyEnabled, kKZKeyHideDot, kKZKeyBreathe, kKZKeyBreatheDur,
                  kKZKeyBreatheMin, kKZKeyScale, kKZKeyOffX, kKZKeyOffY,
                  kKZKeyDuration, kKZKeyEyeRoot, kKZKeyEyeSet, kKZKeyDanceRoot,
                  kKZKeyDanceSet, kKZKeyDanceSpeed, kKZKeyDanceOn, kKZKeyStretchOn ];
    }
    return keys;
}
id KZPrefRaw(NSString *key) {
    double now = CACurrentMediaTime();
    if (!gPrefSnap || now - gPrefSnapAt > 0.5) {
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        for (NSString *k in KZPrefSnapKeys()) {
            CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)k, CFSTR(KZ_PREF_DOMAIN));
            if (v) d[k] = (__bridge_transfer id)v;
        }
        gPrefSnap = d;
        gPrefSnapAt = now;
    }
    return gPrefSnap[key];
}
double KZPrefNum(NSString *key, double dflt) {
    id v = KZPrefRaw(key);
    if ([v isKindOfClass:[NSNumber class]]) return [v doubleValue];
    if ([v isKindOfClass:[NSString class]]) return [(NSString *)v doubleValue];
    return dflt;
}
BOOL KZPrefBool(NSString *key, BOOL dflt) {
    id v = KZPrefRaw(key);
    if ([v isKindOfClass:[NSNumber class]]) return [v boolValue];
    if ([v isKindOfClass:[NSString class]]) return [(NSString *)v boolValue];
    return dflt;
}
NSString *KZPrefStr(NSString *key) {
    id v = KZPrefRaw(key);
    return [v isKindOfClass:[NSString class]] ? v : nil;
}

#pragma mark - 录屏状态

static BOOL KZCaptured(void) {
    @try {
        for (UIScreen *s in [UIScreen screens]) if (s.isCaptured) return YES;
    } @catch (id e) { KZCaught(@"Tweak.xm:KZCaptured", e); }
    return NO;
}

// 暂停时 isCaptured 会短暂变 NO，但录屏其实还在 → 用 RPScreenRecorder.isRecording 兜底
static BOOL KZRecorderRecording(void) {
    @try {
        Class rp = NSClassFromString(@"RPScreenRecorder");
        if (!rp) return NO;
        SEL sh = NSSelectorFromString(@"sharedRecorder");
        if (![rp respondsToSelector:sh]) return NO;
        id rec = ((id (*)(id, SEL))objc_msgSend)(rp, sh);
        SEL ir = NSSelectorFromString(@"isRecording");
        if (rec && [rec respondsToSelector:ir]) {
            return ((BOOL (*)(id, SEL))objc_msgSend)(rec, ir);
        }
    } @catch (id e) { KZCaught(@"Tweak.xm:KZRecorderRecording", e); }
    return NO;
}
static BOOL KZRecordingActive(void) { return KZCaptured() || KZRecorderRecording(); }

// 倒计时保护：录屏开始后 3.3 秒内不注入，避免盖住系统 3-2-1 动画
double gActiveSince = 0;
static double gEyeGate = 2.8;
BOOL KZEyeAllowed(void) {
    if (gActiveSince <= 0) return NO;
    double gate = KZCaptured() ? 0.0 : gEyeGate;   // captured 已为真 = 倒计时结束，立刻注入   // isCaptured 只有在倒计时结束后才为真
    return (CACurrentMediaTime() - gActiveSince) >= gate;
}

#pragma mark - hooks

static id (*origLeading)(id, SEL);
static id kzLeading(id self, SEL _cmd) {
    id v = nil;
    @try { v = origLeading ? origLeading(self, _cmd) : nil; } @catch (id e) { KZCaught(@"Tweak.xm:kzLeading", e); }
    if (KZIsRecording(self)) {
        if ([v isKindOfClass:[UIView class]]) KZInjectInto((UIView *)v, @"leadingView");
    }
    return v;
}
static id (*origExpLeading)(id, SEL);
static id kzExpLeading(id self, SEL _cmd) {
    id v = nil;
    @try { v = origExpLeading ? origExpLeading(self, _cmd) : nil; } @catch (id e) { KZCaught(@"Tweak.xm:kzExpLeading", e); }
    if (KZIsRecording(self)) {
        if ([v isKindOfClass:[UIView class]]) KZInjectInto((UIView *)v, @"expandedLeadingView");
    }
    return v;
}
static id (*origMinimal)(id, SEL);
static id kzMinimal(id self, SEL _cmd) {
    id v = nil;
    @try { v = origMinimal ? origMinimal(self, _cmd) : nil; } @catch (id e) { KZCaught(@"Tweak.xm:kzMinimal", e); }
    if (KZIsRecording(self)) {
        if ([v isKindOfClass:[UIView class]]) KZInjectInto((UIView *)v, @"minimalView");
    }
    return v;
}

// 只对录屏 element 请求更宽的布局：拉长后左侧槽位右移，避开挖孔不裁角
static NSInteger (*origPref)(id, SEL);
static NSInteger kzPref(id self, SEL _cmd) {
    NSInteger v = 0;
    @try { v = origPref ? origPref(self, _cmd) : 0; } @catch (id e) { KZCaught(@"Tweak.xm:kzPref", e); }
    if (KZIsRecording(self)) {
        NSInteger out = MAX(v, 2);
        KZOnce([NSString stringWithFormat:@"pref-%ld", (long)out],
               [NSString stringWithFormat:@"[layout] preferred %ld -> %ld", (long)v, (long)out]);
        return out;
    }
    return v;
}
static NSInteger (*origMax)(id, SEL);
static NSInteger kzMax(id self, SEL _cmd) {
    NSInteger v = 0;
    @try { v = origMax ? origMax(self, _cmd) : 0; } @catch (id e) { KZCaught(@"Tweak.xm:kzMax", e); }
    if (KZIsRecording(self)) {
        NSInteger out = MAX(v, 3);
        KZOnce([NSString stringWithFormat:@"max-%ld", (long)out],
               [NSString stringWithFormat:@"[layout] max %ld -> %ld", (long)v, (long)out]);
        return out;
    }
    return v;
}

static BOOL gHooked = NO;
static void KZInstall(void) {
    if (gHooked) return;
    Class c = NSClassFromString(@"SBSystemApertureSceneElement");
    if (!c) { KZOnce(@"noclass", @"[hook] 找不到 SBSystemApertureSceneElement"); return; }
    int n = 0;
    SEL s1 = NSSelectorFromString(@"leadingView");
    SEL s2 = NSSelectorFromString(@"expandedLeadingView");
    SEL s3 = NSSelectorFromString(@"minimalView");
    SEL s4 = NSSelectorFromString(@"preferredLayoutMode");
    SEL s5 = NSSelectorFromString(@"maximumSupportedLayoutMode");
    if ([c instancesRespondToSelector:s1]) { MSHookMessageEx(c, s1, (IMP)kzLeading, (IMP *)&origLeading); n++; }
    if ([c instancesRespondToSelector:s2]) { MSHookMessageEx(c, s2, (IMP)kzExpLeading, (IMP *)&origExpLeading); n++; }
    if ([c instancesRespondToSelector:s3]) { MSHookMessageEx(c, s3, (IMP)kzMinimal, (IMP *)&origMinimal); n++; }
    if ([c instancesRespondToSelector:s4]) { MSHookMessageEx(c, s4, (IMP)kzPref, (IMP *)&origPref); n++; }
    if ([c instancesRespondToSelector:s5]) { MSHookMessageEx(c, s5, (IMP)kzMax, (IMP *)&origMax); n++; }
    Class cv = NSClassFromString(@"SBSystemApertureContainerView");
    if (cv) {
        SEL sf = NSSelectorFromString(@"setFrame:");
        if ([cv instancesRespondToSelector:sf]) {
            MSHookMessageEx(cv, sf, (IMP)kzCVSetFrame, (IMP *)&origCVSetFrame);
            n++;
        }
    }
    if (n) { gHooked = YES; PLog(@"[hook] hook 了 %d 个方法", n); }
}

#pragma mark - 保活 / 清理

static NSTimer *gTimer = nil;
static BOOL gWasActive = NO;
static double gLastActiveAt = 0;

// 递归扫全窗口，把所有 tag==KZ_EYE_TAG 的视图摘掉（不依赖 gHosts 记录）
static void KZSweepEyes(UIView *v, NSInteger depth) {
    if (!v || depth > 24) return;
    for (UIView *s in [v.subviews copy]) {
        if (s.tag == KZ_EYE_TAG) { [s removeFromSuperview]; continue; }
        KZSweepEyes(s, depth + 1);
    }
}
static void KZRemoveAllEyes(void) {
    for (UIWindow *w in KZAllWindows()) KZSweepEyes(w, 0);
    KZRestoreHiddenContent();
    [gHosts removeAllObjects];
    if (gLeadingPills) [gLeadingPills removeAllObjects];
    KZRemoveAllDance();
}

// 2.0.23：异常计数有变化就写一条诊断（cvlog + 偏好 caught）
static NSInteger gCaughtReported = -1;
static void KZReportCaught(void) {
    NSInteger c = gKZCaughtCount;
    if (c == gCaughtReported) return;
    gCaughtReported = c;
    NSString *line = [NSString stringWithFormat:@"caught n=%ld last=%@", (long)c, gKZLastCaught ?: @"-"];
    KZCVLog(line);
    KZCVLogFlush(YES);
    CFPreferencesSetAppValue(CFSTR("caught"), (__bridge CFStringRef)line, CFSTR(KZ_DOMAIN));
    CFPreferencesAppSynchronize(CFSTR(KZ_DOMAIN));
}

static void KZTick(void) {
    KZCVLogFlush(NO);
    KZReportCaught();
    KZInstall();

    // 总开关：关掉立刻清除；重新打开立刻重扫注入
    static BOOL gSwitchWasOn = YES;
    BOOL on = KZPrefBool(kKZKeyEnabled, YES);
    if (!on) {
        if (gSwitchWasOn) {
            gSwitchWasOn = NO;
            KZStopDanceLink();
            KZRemoveAllEyes();
            KZCVLogFlush(YES);
            PLog(@"[switch] 总开关关闭，已移除全部素材");
        }
        return;
    }
    if (!gSwitchWasOn) {
        gSwitchWasOn = YES;
        gSeen = nil;
        PLog(@"[switch] 总开关开启，重新注入");
        if (KZRecordingActive()) KZScanAccessories();
    }

    BOOL active = KZRecordingActive();
    double now = CACurrentMediaTime();

    if (active) {
        gLastActiveAt = now;
        if (!gWasActive) {
            gWasActive = YES;
            gActiveSince = now;
            KZStartDanceLink();
            KZInvalidateDanceFrames();
            gSeen = nil;
            if (gLeadingPills) [gLeadingPills removeAllObjects];
            PLog(@"[state] 录屏开始 cap=%d rec=%d gate=%.1f/0.35", (int)KZCaptured(), (int)KZRecorderRecording(), gEyeGate);
        }
    } else if (gWasActive) {
        // 录屏结束：0.2 秒内都检测不到（连续 2 个 tick）就立刻清理。
        // 2.0.4 以前是 3 秒宽限，结果系统停止录屏时显示的「转圈」会和我们的素材重叠。
        // 暂停时 isRecording 仍为 YES（active 保持 YES），不会走到这里。
        if ((now - gLastActiveAt) > 0.2) {
            gWasActive = NO;
            gActiveSince = 0;
            KZCVLogFlush(YES);
            KZStopDanceLink();
            gSeen = nil;
            if (gHosts && gHosts.count) {
                for (UIView *h in [[gHosts allObjects] copy]) {
                    for (UIView *s in [h.subviews copy]) {
                        if (s.tag == KZ_EYE_TAG) [s removeFromSuperview];
                    }
                }
                [gHosts removeAllObjects];
                KZRestoreHiddenContent();
                KZRemoveAllDance();
                if (gLeadingPills) [gLeadingPills removeAllObjects];
                KZOnce(@"clean", @"[inject] 录屏结束，已移除素材");
            }
            PLog(@"[state] captured=0");
        }
        // 过渡期间不再扫描/注入
        return;
    }

    if (!gWasActive) return;

    // 倒计时没走完，什么都不做（但 host 已经在 KZInjectInto 里登记过了）
    if (!KZEyeAllowed()) return;

    // 每 tick 主动扫描并注入：不依赖系统再次调用 getter
    KZRescanInject();
    if (gHosts) {
        for (UIView *h in [[gHosts allObjects] copy]) {
            if (!h.window) continue;
            KZInjectInto(h, @"tick");
        }
    }
    KZDanceTickSync();
}

// 改设置：原地刷新（不销毁，避免素材消失）
static void KZReapply(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        KZPrefCacheClear();
        gSeen = nil;
        KZInvalidateDanceFrames();
        KZInvalidateEyeMaterial();
        if (!KZPrefBool(kKZKeyEnabled, YES)) {
            KZRemoveAllEyes();
            PLog(@"[switch] 通知：总开关关闭，已移除全部素材");
            return;
        }
        if (gHosts && KZEyeAllowed()) {
            for (UIView *h in [[gHosts allObjects] copy]) {
                KZInjectInto(h, @"reapply");
            }
        }
        static NSString *lastApply = nil;
        NSString *curApply = [NSString stringWithFormat:@"%.2f|%.1f|%.1f|%.2f|%@",
                              KZPrefNum(kKZKeyScale, 1.0), KZPrefNum(kKZKeyOffX, 0.0), KZPrefNum(kKZKeyOffY, 0.0),
                              KZPrefNum(kKZKeyDuration, 1.5), KZEyeSelName()];
        if (![curApply isEqualToString:lastApply ?: @""]) {
            lastApply = curApply;
        PLog(@"[apply] scale=%.2f offX=%.1f offY=%.1f dur=%.2f preset=%@",
             KZPrefNum(kKZKeyScale, 1.0), KZPrefNum(kKZKeyOffX, 0.0), KZPrefNum(kKZKeyOffY, 0.0),
             KZPrefNum(kKZKeyDuration, 1.5), KZEyeSelName());
        }
    });
}
static void KZNotifyCB(CFNotificationCenterRef c, void *o, CFStringRef n, const void *ob, CFDictionaryRef i) {
    KZReapply();
}

%ctor {
    {
        Dl_info di; NSString *path = @"?";
        if (dladdr((void *)&KZTick, &di) && di.dli_fname) path = [NSString stringWithUTF8String:di.dli_fname];
        PLog(@"ctor v" KZ_VER " (fast gate, file import, dumpV) dylib=%@", path);
    }
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, KZNotifyCB,
                                    CFSTR(KZ_NOTIFY), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        KZInstall();
        if (!gTimer || !gTimer.valid) {
            gTimer = [NSTimer scheduledTimerWithTimeInterval:0.12 repeats:YES block:^(NSTimer *t) {
                @try { KZTick(); } @catch (NSException *e) { KZCaught(@"Tweak.xm:ctor-tick", e); PLog(@"[tick] %@", e.reason); }
            }];
            [[NSRunLoop mainRunLoop] addTimer:gTimer forMode:NSRunLoopCommonModes];
        }
    });
}
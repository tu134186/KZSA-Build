#import "../Common/KZTweakCommon.h"
#import "../Eye/KZEyeAPI.h"
#import "../Dance/KZDanceAPI.h"
#import "KZModuleRegistry.h"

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
        if (KZDiagOn()) {
            KZOnce([NSString stringWithFormat:@"pref-%ld", (long)out],
                   [NSString stringWithFormat:@"[layout] preferred %ld -> %ld", (long)v, (long)out]);
        }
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
        if (KZDiagOn()) {
            KZOnce([NSString stringWithFormat:@"max-%ld", (long)out],
                   [NSString stringWithFormat:@"[layout] max %ld -> %ld", (long)v, (long)out]);
        }
        return out;
    }
    return v;
}

// 歌词粒子模块（代码来自 DriftIsland 3.2.90，见 src/Vendor/LyricScatter/）
extern void KZLyricInstall(void);
extern void KZLyricSyncFromMRU(void);
static BOOL KZIsMRUProcess(void) {
    NSString *b = [NSBundle mainBundle].bundleIdentifier;
    return [b isEqualToString:@"com.apple.MediaRemoteUI"];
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

// 2.0.26.3：常驻轻量高频监听（0.02s）。倒计时期间 isCaptured 仍是 0，所以它只每 0.02s 问一次
// 这个便宜状态；一旦 isCaptured 从 0 变 1（系统红点出现那一刻），立刻调用 KZTick() 走完整开始流程+注入，
// 不再等 0.12s 主轮询。主 0.12s 轮询照旧负责后续布局/结束清理。
static NSTimer *gFastTimer = nil;
static void KZTick(void);

static void KZFastTick(void) {
    @try {
        if (gWasActive) return;
        if (!KZPrefBool(kKZKeyEnabled, YES)) return;
        if (!KZCaptured()) return;
        KZTick();
    } @catch (NSException *e) { KZCaught(@"Tweak.xm:fasttick", e); }
}

// 递归扫全窗口，把所有 tag==KZ_EYE_TAG 的视图摘掉（不依赖 gHosts 记录）
static void KZRemoveAllEyes(void) {
    KZEyeRemoveAll();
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

// 2.0.26.6：诊断用——cap/rec 组合变化时记一行，方便确认暂停状态的真实取值
static int gLastCapRec = -1;
static void KZLogCapRec(void) {
    int cr = (KZCaptured() ? 2 : 0) | (KZRecorderRecording() ? 1 : 0);
    if (cr == gLastCapRec) return;
    gLastCapRec = cr;
    PLog(@"[caprec] cap=%d rec=%d", (cr & 2) ? 1 : 0, (cr & 1) ? 1 : 0);
}

static void KZTick(void) {
    if (KZIsMRUProcess()) { KZLyricSyncFromMRU(); return; }   // MRU 进程：只负责把歌词写出去
    KZLyricInstall();                                          // SpringBoard：装歌词粒子
    KZCVLogFlush(NO);
    KZReportCaught();
    KZInstall();
    KZModulesInstall();   // P0：模块注册表（幂等）
    KZModulesTick();      // P0：模块轮询（模块内部自行判开关与录屏态）
    KZLogCapRec();

    // 总开关：关掉立刻清除；重新打开立刻重扫注入
    static BOOL gSwitchWasOn = YES;
    BOOL on = KZPrefBool(kKZKeyEnabled, YES);
    if (!on) {
        if (gSwitchWasOn) {
            gSwitchWasOn = NO;
            KZStopDanceLink();
            KZRemoveAllEyes();
            KZModulesUninstall();  // P0：总开关关闭时通知全部模块清理
            KZReleaseDanceFrames();
            KZCVLogFlush(YES);
            PLog(@"[switch] 总开关关闭，已移除全部素材");
        }
        return;
    }
    if (!gSwitchWasOn) {
        gSwitchWasOn = YES;
        KZOnceReset();
        KZModulesInstall();  // P0：总开关重新开启时恢复模块
        PLog(@"[switch] 总开关开启，重新注入");
        if (KZRecordingActive()) KZRescanInject();
    }

    BOOL active = KZRecordingActive();
    double now = CACurrentMediaTime();

    if (active) {
        gLastActiveAt = now;
        if (!gWasActive) {
            gWasActive = YES;
            KZSetActiveSince(now);
            KZStartDanceLink();
            KZInvalidateDanceFrames();
            KZOnceReset();
            KZEyeResetPills();
            PLog(@"[state] 录屏开始 cap=%d rec=%d gate=%.1f/0.35", (int)KZCaptured(), (int)KZRecorderRecording(), KZEyeGate());
        }
    } else if (gWasActive) {
        // 录屏结束：0.2 秒内都检测不到（连续 2 个 tick）就立刻清理。
        // 2.0.4 以前是 3 秒宽限，结果系统停止录屏时显示的「转圈」会和我们的素材重叠。
        // 暂停时 isRecording 仍为 YES（active 保持 YES），不会走到这里。
        if ((now - gLastActiveAt) > 0.2) {
            double recDur = KZActiveElapsed();
            gWasActive = NO;
            KZSetActiveSince(0);
            KZCVLogFlush(YES);
            KZStopDanceLink();
            KZOnceReset();
            if (KZEyeTrackedCount() > 0) {
                KZEyeClearTracked();
                KZRestoreHiddenContent();
                KZRemoveAllDance();
                KZReleaseDanceFrames();
                KZOnce(@"clean", @"[inject] 录屏结束，已移除素材");
            }
            if (recDur > 0) {
                NSString *recStr = [NSString stringWithFormat:@"%02ld:%02ld 已清理",
                                    (long)((long)recDur / 60), (long)((long)recDur % 60)];
                CFPreferencesSetAppValue(CFSTR("lastRec"), (__bridge CFStringRef)recStr, CFSTR(KZ_DOMAIN));
                CFPreferencesAppSynchronize(CFSTR(KZ_DOMAIN));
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
    KZEyeRelayoutAll(@"tick", YES);
    KZDanceTickSync();
}

// 改设置：原地刷新（不销毁，避免素材消失）
static void KZReapply(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        KZPrefCacheClear();
        KZOnceReset();
        KZModulesReapply();  // P0：设置变更时通知全部模块刷新
        KZInvalidateDanceFrames();
        KZInvalidateEyeMaterial();
        if (!KZPrefBool(kKZKeyEnabled, YES)) {
            KZRemoveAllEyes();
            KZReleaseDanceFrames();
            PLog(@"[switch] 通知：总开关关闭，已移除全部素材");
            return;
        }
        if (KZEyeTrackedCount() > 0 && KZEyeAllowed()) {
            KZEyeRelayoutAll(@"reapply", NO);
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
        KZModulesInstall();
        if (!gTimer || !gTimer.valid) {
            gTimer = [NSTimer scheduledTimerWithTimeInterval:0.12 repeats:YES block:^(NSTimer *t) {
                @try { KZTick(); } @catch (NSException *e) { KZCaught(@"Tweak.xm:ctor-tick", e); PLog(@"[tick] %@", e.reason); }
            }];
            [[NSRunLoop mainRunLoop] addTimer:gTimer forMode:NSRunLoopCommonModes];
        }
        if (!gFastTimer || !gFastTimer.valid) {
            gFastTimer = [NSTimer scheduledTimerWithTimeInterval:0.02 repeats:YES block:^(NSTimer *t) {
                KZFastTick();
            }];
            [[NSRunLoop mainRunLoop] addTimer:gFastTimer forMode:NSRunLoopCommonModes];
        }
    });
}
#import "../Common/KZTweakCommon.h"
#import "../Eye/KZEyeAPI.h"
#import "../Dance/KZDanceAPI.h"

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

// 2.9.11：定时器改成「事件驱动 + 自适应频率」。
//   ① 系统有 UIScreenCapturedDidChangeNotification（录屏开始/暂停/结束），收到立刻跑一次 tick，
//      所以「红点出现那一刻就注入」不再需要 50 次/秒自己盯着；
//   ② 平时只有一条 NSTimer：空闲 0.5s、录屏中 0.12s、锁屏/息屏 2s，按需重排；
//   ③ 旧的 0.02s 快轮询删掉了——它一天空转 400 多万次，还会挡着 CPU 进深睡。
static double gTickInterval = 0;
static void KZTick(void);
static void KZTickResched(void);

// SBLockScreenManager 是系统私有类；拿不到就当作「没锁」，退回普通频率，不抛异常
static BOOL KZScreenLocked(void) {
    static Class mgr = Nil;
    static BOOL tried = NO;
    static BOOL cached = NO;
    static double at = 0;
    double now = CACurrentMediaTime();
    if (at > 0 && now - at < 1.0) return cached;
    at = now;
    @try {
        if (!tried) { tried = YES; mgr = NSClassFromString(@"SBLockScreenManager"); }
        if (mgr) {
            id s = ((id (*)(id, SEL))objc_msgSend)(mgr, NSSelectorFromString(@"sharedInstance"));
            SEL sel = NSSelectorFromString(@"isUILocked");
            if (s && [s respondsToSelector:sel]) cached = ((BOOL (*)(id, SEL))objc_msgSend)(s, sel);
        }
    } @catch (id e) { KZCaught(@"Tweak.xm:locked", e); cached = NO; }
    return cached;
}

static double KZTickWantInterval(void) {
    if (gWasActive) return 0.12;                 // 录屏中：岛在变形，布局要跟手
    return KZScreenLocked() ? 2.0 : 0.5;         // 空闲：平时 0.5s，锁屏/息屏 2s
}

static void KZTickResched(void) {
    double want = KZTickWantInterval();
    if (gTimer && gTimer.valid && fabs(want - gTickInterval) < 0.001) return;
    [gTimer invalidate];
    gTickInterval = want;
    gTimer = [NSTimer timerWithTimeInterval:want repeats:NO block:^(NSTimer *t) {
        @try { KZTick(); }
        @catch (NSException *e) { KZCaught(@"Tweak.xm:tick", e); PLog(@"[tick] %@", e.reason); }
        KZTickResched();
    }];
    [[NSRunLoop mainRunLoop] addTimer:gTimer forMode:NSRunLoopCommonModes];
}

// 录屏状态一变（开始红点出现 / 暂停 / 结束）就立刻 tick，不再等下一次轮询
static void KZOnCaptureChanged(void) {
    @try {
        if (KZDiagOn()) {
            KZCVLog([NSString stringWithFormat:@"[notif] cap=%d rec=%d",
                     (int)KZCaptured(), (int)KZRecorderRecording()]);
        }
        KZTick();
        KZTickResched();
    } @catch (NSException *e) { KZCaught(@"Tweak.xm:notif", e); }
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
// 2.9.11：改成由 KZTick 传进来（原来函数内部又查一遍，每个 tick 白查两次录屏状态）
static int gLastCapRec = -1;
static void KZLogCapRec(int cr) {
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
    // 2.9.11：录屏状态每个 tick 只查一次
    BOOL capNow = KZCaptured();
    BOOL recNow = KZRecorderRecording();
    KZLogCapRec((capNow ? 2 : 0) | (recNow ? 1 : 0));

    // 总开关：关掉立刻清除；重新打开立刻重扫注入
    static BOOL gSwitchWasOn = YES;
    BOOL on = KZPrefBool(kKZKeyEnabled, YES);
    if (!on) {
        if (gSwitchWasOn) {
            gSwitchWasOn = NO;
            // 2.9.11：这里必须把 gWasActive 清掉！
            // 旧代码只停了 displaylink 却留着 gWasActive=YES，录屏中关掉再打开时，
            // 后面 `if (!gWasActive)` 那一段永远进不去 → KZStartDanceLink 不会被调用，
            // 动画和岛位置同步就再也不动了（GPT 审阅指出的 P1）。
            gWasActive = NO;
            KZSetActiveSince(0);
            KZStopDanceLink();
            KZRemoveAllEyes();
            KZReleaseDanceFrames();
            KZCVLogFlush(YES);
            PLog(@"[switch] 总开关关闭，已移除全部素材");
        }
        return;
    }
    if (!gSwitchWasOn) {
        gSwitchWasOn = YES;
        KZOnceReset();
        PLog(@"[switch] 总开关开启，重新注入");
        if (capNow || recNow) KZRescanInject();
    }

    BOOL active = (capNow || recNow);
    double now = CACurrentMediaTime();

    if (active) {
        gLastActiveAt = now;
        if (!gWasActive) {
            gWasActive = YES;
            KZSetActiveSince(now);
            KZStartDanceLink();
            KZInvalidateDanceFrames();
            KZDancePreload();            // 2.9.11：提前在后台读帧，别等显示那一帧才卡
            KZOnceReset();
            KZEyeResetPills();
            PLog(@"[state] 录屏开始 cap=%d rec=%d gate=%.1f/0.35", (int)capNow, (int)recNow, KZEyeGate());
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
            // 2.9.12：不管有没有跟踪到宿主都要清。
            // 旧写法把「摘跳舞视图」藏在 KZEyeTrackedCount() > 0 里面，万一这次录屏没登记到宿主，
            // 跳舞视图就会留在系统复用的岛上容器里 —— 之后有实时活动、岛一变形它就露出来闪两秒。
            KZEyeClearTracked();
            KZRestoreHiddenContent();
            KZRemoveAllDance();
            KZReleaseDanceFrames();
            KZOnce(@"clean", @"[inject] 录屏结束，已移除素材");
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
        KZTick();          // 2.9.11：改完设置立刻按新配置跑一次（不用等下一次 0.5 秒轮询）
        KZOnceReset();
        // 2.9.11：只有「素材名/目录」真的变了才重读帧；调大小/速度/位置不再重读 200 张 PNG
        KZInvalidateDanceFramesIfMaterialChanged();
        KZInvalidateEyeMaterial();
        if (!KZPrefBool(kKZKeyEnabled, YES) || !KZPrefBool(kKZKeyEyeOn, YES)) {
            if (!KZPrefBool(kKZKeyEnabled, YES)) {
                KZRemoveAllEyes();
                KZReleaseDanceFrames();
                PLog(@"[switch] 通知：总开关关闭，已移除全部素材");
            } else {
                KZEyeClearTracked();          // 只关眼睛：摘掉眼睛、把被藏的系统红点还回去
                KZRestoreHiddenContent();
                PLog(@"[switch] 左岛眼睛关闭，已移除眼睛素材");
            }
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
// 2.9.11：素材真的换了（导入/切换/删除）→ 强制重读帧和眼睛图，不受「同签名就跳过」影响
static void KZNotifyMatCB(CFNotificationCenterRef c, void *o, CFStringRef n, const void *ob, CFDictionaryRef i) {
    dispatch_async(dispatch_get_main_queue(), ^{
        KZPrefCacheClear();
        KZInvalidateDanceFrames();
        KZInvalidateEyeMaterial();
        if (KZPrefBool(kKZKeyEnabled, YES) && gWasActive) KZDancePreload();
    });
}

%ctor {
    {
        Dl_info di; NSString *path = @"?";
        if (dladdr((void *)&KZTick, &di) && di.dli_fname) path = [NSString stringWithUTF8String:di.dli_fname];
        PLog(@"ctor v" KZ_VER " (fast gate, file import, dumpV) dylib=%@", path);
    }
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, KZNotifyCB,
                                    CFSTR(KZ_NOTIFY), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, KZNotifyMatCB,
                                    CFSTR(KZ_NOTIFY_MAT), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        KZInstall();
        // 录屏状态一变化就立刻响应（开始/暂停/结束都是事件驱动，不再靠 0.02s 轮询）
        [[NSNotificationCenter defaultCenter] addObserverForName:@"UIScreenCapturedDidChangeNotification"
                                                         object:nil queue:[NSOperationQueue mainQueue]
                                                     usingBlock:^(NSNotification *n) { KZOnCaptureChanged(); }];
        if (!gTimer || !gTimer.valid) KZTickResched();
        PLog(@"[timer] 事件驱动已就绪，空闲 %.2fs", KZTickWantInterval());
    });
}
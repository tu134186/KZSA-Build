#import "KZTweakCommon.h"

#pragma mark - 日志

static NSMutableString *gDump = nil;
static void KZFlush(void) {
    if (!gDump) return;
    CFPreferencesSetAppValue(CFSTR("dump"), (__bridge CFStringRef)[gDump copy], CFSTR(KZ_DOMAIN));
    CFPreferencesSetAppValue(CFSTR("ver"), (__bridge CFStringRef)[NSString stringWithUTF8String:KZ_VER], CFSTR(KZ_DOMAIN));
    CFPreferencesAppSynchronize(CFSTR(KZ_DOMAIN));
}
void PLog(NSString *fmt, ...) {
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
void KZOnceReset(void) { gSeen = nil; }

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
NSString *const kKZKeyReverseSpin = @"reverseSpin";
NSString *const kKZKeyDanceScale = @"danceScale";
NSString *const kKZKeyDanceOffX = @"danceOffX";
NSString *const kKZKeyDanceOffY = @"danceOffY";
NSString *const kKZKeyDiagMode = @"diagMode";
NSString *const kKZKeyWideMode = @"wideMode";
NSString *const kKZKeyOverlayMode = @"overlayMode";

// 2.0.22：偏好快照缓存（0.5 秒 TTL；收到设置变更通知立刻清空，立即生效）
static NSDictionary *gPrefSnap = nil;
static double gPrefSnapAt = 0;
void KZPrefCacheClear(void) { gPrefSnap = nil; gPrefSnapAt = 0; }

static NSArray<NSString *> *KZPrefSnapKeys(void) {
    static NSArray<NSString *> *keys = nil;
    if (!keys) {
        keys = @[ kKZKeyEnabled, kKZKeyHideDot, kKZKeyBreathe, kKZKeyBreatheDur,
                  kKZKeyBreatheMin, kKZKeyScale, kKZKeyOffX, kKZKeyOffY,
                  kKZKeyDuration, kKZKeyEyeRoot, kKZKeyEyeSet, kKZKeyDanceRoot,
                  kKZKeyDanceSet, kKZKeyDanceSpeed, kKZKeyDanceOn, kKZKeyStretchOn,
                  kKZKeyReverseSpin, kKZKeyDanceScale, kKZKeyDanceOffX, kKZKeyDanceOffY, kKZKeyDiagMode,
                  kKZKeyWideMode, kKZKeyOverlayMode ];
    }
    return keys;
}
static id KZPrefRaw(NSString *key) {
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

// 2.0.26：诊断模式（设置页开关，默认关；开才记录注入/拉伸/跳舞的详细日志）
BOOL KZDiagOn(void) { return KZPrefBool(kKZKeyDiagMode, NO); }

#pragma mark - 录屏状态

BOOL KZCaptured(void) {
    @try {
        for (UIScreen *s in [UIScreen screens]) if (s.isCaptured) return YES;
    } @catch (id e) { KZCaught(@"KZCommon.mm:KZCaptured", e); }
    return NO;
}

// 暂停时 isCaptured 会短暂变 NO，但录屏其实还在 → 用 RPScreenRecorder.isRecording 兜底
BOOL KZRecorderRecording(void) {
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
    } @catch (id e) { KZCaught(@"KZCommon.mm:KZRecorderRecording", e); }
    return NO;
}
BOOL KZRecordingActive(void) { return KZCaptured() || KZRecorderRecording(); }

// 2.0.26.6：暂停状态 = isCaptured 已经变 NO（画面上没有红点）但 RPScreenRecorder 仍说在录（rec=1）
BOOL KZRecordingPaused(void) { return !KZCaptured() && KZRecorderRecording(); }

// 倒计时保护：录屏开始后 3.3 秒内不注入，避免盖住系统 3-2-1 动画
static double gActiveSince = 0;
static double gEyeGate = 2.8;
BOOL KZEyeAllowed(void) {
    if (gActiveSince <= 0) return NO;
    double gate = KZCaptured() ? 0.0 : gEyeGate;   // captured 已为真 = 倒计时结束，立刻注入   // isCaptured 只有在倒计时结束后才为真
    return (CACurrentMediaTime() - gActiveSince) >= gate;
}

// 2.0.24：gActiveSince / gEyeGate 改由本模块内部持有，对外只给函数
void KZSetActiveSince(double t) { gActiveSince = t; }
double KZActiveElapsed(void) {
    return gActiveSince > 0 ? (CACurrentMediaTime() - gActiveSince) : -1.0;
}
double KZEyeGate(void) { return gEyeGate; }

#pragma mark - 窗口工具

NSArray<UIWindow *> *KZAllWindows(void) {
    NSMutableArray *out = [NSMutableArray array];
    @try {
        for (UIScene *sc in [[UIApplication sharedApplication] connectedScenes]) {
            if ([sc isKindOfClass:[UIWindowScene class]]) {
                [out addObjectsFromArray:((UIWindowScene *)sc).windows];
            }
        }
    } @catch (id e) { KZCaught(@"KZCommon.mm:KZAllWindows", e); }
    return out;
}

#pragma mark - 逐帧日志缓冲（2.0.26.8：从 Dance 挪来，Eye/Dance/Core 共用）

static NSString *gCVLogLast = nil;
static NSMutableString *gCVLogBuf = nil;
static BOOL gCVLogDirty = NO;
static double gCVLogFlushedAt = 0;

void KZCVLogFlush(BOOL force) {
    if (!gCVLogDirty) return;
    double now = CACurrentMediaTime();
    if (!force && gCVLogFlushedAt > 0 && now - gCVLogFlushedAt < 0.5) return;
    gCVLogDirty = NO;
    gCVLogFlushedAt = now;
    if (!gCVLogBuf) return;
    CFPreferencesSetAppValue(CFSTR("cvlog"), (__bridge CFStringRef)[gCVLogBuf copy], CFSTR(KZ_DOMAIN));
    CFPreferencesAppSynchronize(CFSTR(KZ_DOMAIN));
    @try {
        [gCVLogBuf writeToFile:@"/var/mobile/DynamicIsland/cvlog.txt" atomically:YES
                      encoding:NSUTF8StringEncoding error:nil];
    } @catch (id e) { KZCaught(@"KZCommon.mm:KZCVLogFlush", e); }
}
void KZCVLog(NSString *line) {
    if (gCVLogLast && [gCVLogLast isEqualToString:line]) return;
    gCVLogLast = line;
    if (!gCVLogBuf) gCVLogBuf = [NSMutableString string];
    [gCVLogBuf appendFormat:@"%@\n", line];
    // 2.0.26.8：逐帧日志量大，缓冲从 6000 提到 60000 字（保留最近 50000 字）
    if (gCVLogBuf.length > 60000) [gCVLogBuf deleteCharactersInRange:NSMakeRange(0, gCVLogBuf.length - 50000)];
    gCVLogDirty = YES;
    KZCVLogFlush(NO);
}

// 2.3.0：覆盖模式（overlayMode）——自建透明覆盖窗口画素材，不碰系统容器
BOOL KZOverlayMode(void) {
    static double at = 0; static BOOL on = NO;
    double now = CACurrentMediaTime();
    if (at <= 0 || now - at > 0.5) { at = now; on = KZPrefBool(kKZKeyOverlayMode, NO); }
    return on;
}

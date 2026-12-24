#import "KZDiagData.h"
#import "../Common/KZPrefsCommon.h"
#include <sys/sysctl.h>

NSString *KZDiagValue(NSString *key) {
    CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)KZ_DIAG_DOMAIN);
    if (!v) return nil;
    id o = (__bridge_transfer id)v;
    if ([o isKindOfClass:[NSString class]]) return o;
    return [NSString stringWithFormat:@"%@", o];
}

static NSInteger KZDiagFrameCount(NSString *dname) {
    NSString *dir = nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([dname isEqualToString:KZ_DANCE_BUILTIN]) {
        for (NSString *p in @[ @"/var/mobile/DynamicIsland/dance",
                               @"/var/jb/var/mobile/DynamicIsland/dance",
                               @"/var/jb/Library/DynamicIsland/dance" ]) {
            BOOL isDir = NO;
            if ([fm fileExistsAtPath:p isDirectory:&isDir] && isDir) { dir = p; break; }
        }
    } else {
        NSString *root = KZPrefStr(kKZKeyDanceRoot);
        if ([root isKindOfClass:[NSString class]] && root.length) dir = [root stringByAppendingPathComponent:dname];
    }
    if (!dir.length) return 0;
    NSArray *items = [fm contentsOfDirectoryAtPath:dir error:nil];
    NSInteger n = 0;
    for (NSString *f in items) {
        if ([f hasPrefix:@"replay"] && [[f pathExtension].lowercaseString isEqualToString:@"png"]) n++;
    }
    return n;
}

NSString *KZDiagSummaryText(void) {
    NSString *ver = KZDiagValue(@"ver");
    if (!ver.length) ver = @"未知";
    char mach[256] = {0};
    size_t sz = sizeof(mach);
    NSString *model = nil;
    if (sysctlbyname("hw.machine", mach, &sz, NULL, 0) == 0 && mach[0]) model = [NSString stringWithUTF8String:mach];
    if (!model.length) model = [UIDevice currentDevice].model ?: @"iPhone";
    NSString *sysver = [UIDevice currentDevice].systemVersion ?: @"?";
    CGFloat sw = 0;
    @try { sw = CGRectGetWidth([UIScreen mainScreen].bounds); } @catch (id e) {}
    NSString *eye = KZEyeSelName();
    NSString *dname = KZPrefStr(kKZKeyDanceSet);
    if (![dname isKindOfClass:[NSString class]] || !dname.length) dname = KZ_DANCE_BUILTIN;
    NSInteger frames = KZDiagFrameCount(dname);
    NSString *caught = KZDiagValue(@"caught");
    if (!caught.length) caught = @"caught n=0 last=-";
    NSString *lastRec = KZDiagValue(@"lastRec");
    if (!lastRec.length) lastRec = @"-";
    return [NSString stringWithFormat:@"版本      %@\n机型      %@ · iOS %@\n屏幕宽    %.0f pt\n当前左岛  %@\n当前右岛  %@（%ld 帧）\n异常计数  %@\n上次录屏  %@",
            ver, model, sysver, sw, eye, dname, (long)frames, caught, lastRec];
}

NSString *KZDiagLogText(void) {
    NSString *cvlog = KZDiagValue(@"cvlog") ?: @"";
    NSString *dump = KZDiagValue(@"dump") ?: @"";
    NSMutableString *all = [NSMutableString string];
    if (dump.length) [all appendString:dump];
    if (cvlog.length) [all appendString:cvlog];
    if (!all.length) return @"（暂无日志）\n打开「诊断模式」后会记录注入 / 拉伸 / 跳舞过程；异常计数始终记录。";
    NSString *out = all;
    // 2.0.26.8：逐帧日志量大，诊断页显示最近 20000 字（原来 2000）
    if (out.length > 20000) out = [out substringFromIndex:out.length - 20000];
    return out;
}

void KZDiagClearLogs(void) {
    CFPreferencesSetAppValue(CFSTR("cvlog"), NULL, (__bridge CFStringRef)KZ_DIAG_DOMAIN);
    CFPreferencesSetAppValue(CFSTR("dump"), NULL, (__bridge CFStringRef)KZ_DIAG_DOMAIN);
    CFPreferencesSetAppValue(CFSTR("caught"), NULL, (__bridge CFStringRef)KZ_DIAG_DOMAIN);
    CFPreferencesSetAppValue(CFSTR("lastRec"), NULL, (__bridge CFStringRef)KZ_DIAG_DOMAIN);
    CFPreferencesAppSynchronize((__bridge CFStringRef)KZ_DIAG_DOMAIN);
    @try {
        [[NSFileManager defaultManager] removeItemAtPath:@"/var/mobile/DynamicIsland/cvlog.txt" error:nil];
    } @catch (id e) {}
}

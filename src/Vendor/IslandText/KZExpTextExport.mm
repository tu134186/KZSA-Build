//
//  KZExpTextExport.mm
//  SpringBoard 侧：把「展开岛文字」的参数导出成 params.plist 给 MediaRemoteUI 读。
//  参数键与写法原样照 DriftIsland 3.2.90 Tweak.mm 6342~6352（那一段就是干这个的），
//  唯一改动：偏好域指向我们自己（xc.lzsxcl.dynamic.prefs），因为设置页写在那里。
//
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <QuartzCore/QuartzCore.h>

extern "C" NSString *KZLyricSharedDir(void);   // MRU 容器（KZLSGlue.mm 里提供）

static NSString *KZExpPrefStr(NSString *key, NSString *def) {
    CFPreferencesAppSynchronize(CFSTR("xc.lzsxcl.dynamic.prefs"));
    CFTypeRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                            CFSTR("xc.lzsxcl.dynamic.prefs"));
    NSString *s = (v && CFGetTypeID(v) == CFStringGetTypeID()) ? (__bridge_transfer NSString *)v : nil;
    return s.length ? s : def;
}
static BOOL KZExpPrefBool(NSString *key, BOOL def) {
    CFPreferencesAppSynchronize(CFSTR("xc.lzsxcl.dynamic.prefs"));
    CFTypeRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                            CFSTR("xc.lzsxcl.dynamic.prefs"));
    if (!v) return def;
    BOOL b = CFGetTypeID(v) == CFBooleanGetTypeID() ? CFBooleanGetValue((CFBooleanRef)v)
                                                    : [(__bridge_transfer NSNumber *)v boolValue];
    if (v) CFRelease(v);
    return b;
}
static double KZExpPrefNum(NSString *key, double def) {
    CFPreferencesAppSynchronize(CFSTR("xc.lzsxcl.dynamic.prefs"));
    CFTypeRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                            CFSTR("xc.lzsxcl.dynamic.prefs"));
    double d = v ? [(__bridge_transfer NSNumber *)v doubleValue] : def;
    return d;
}

void KZExpTextExport(void) {
    static CFAbsoluteTime last;
    CFAbsoluteTime now = CACurrentMediaTime();
    if (last > 0 && now - last < 1.0) return;      /* 1 秒一次就够, MRU 侧也是 1 秒读一次 */
    last = now;

    NSString *own = KZLyricSharedDir();
    if (!own.length) return;

    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:own withIntermediateDirectories:YES
                   attributes:@{NSFilePosixPermissions: @0777} error:NULL];

    /* ↓ 这一段对应原码 Tweak.mm 6342~6352 */
    BOOL enabled = KZExpPrefBool(@"enabled", YES);
    NSDictionary *params = @{
        @"etOn": @(KZExpPrefBool(@"expandTextOn", NO)),
        @"etX": @(KZExpPrefNum(@"expandTextX", 0)),
        @"etY": @(KZExpPrefNum(@"expandTextY", 0)),
        @"etScale": @(KZExpPrefNum(@"expandTextScale", 100)),
        @"hideRoute": @(KZExpPrefBool(@"hideRouteOn", NO)),
        @"ecOn": @(enabled && KZExpPrefBool(@"expandColorOn", NO)),
        @"ecFlow": @(KZExpPrefBool(@"notifyFlowOn", NO)),
        @"ecColors": KZExpPrefStr(@"diNotifColors", @"FFEFEA,FF9EA8,C9E8F7,FFF0B1"),
    };
    [params writeToFile:[own stringByAppendingPathComponent:@"params.plist"] atomically:YES];
}

//  KZLSGlue.mm
//  歌词粒子（歌词掉落）模块 —— 依赖补充
//
//  【代码来源】核心功能代码 DILyricScatter373.inc 逐字照抄自
//  漂流岛 DriftIsland v3.2.90（作者 独白，github.com/abgg332/driftisland-pub），未做修改。
//
//  本文件只做两件事：
//    1. 补齐那个 .inc 需要的 6 个外部符号（它们原本定义在 DriftIsland 的 Tweak.mm 里）
//    2. 提供两个入口：SpringBoard 侧安装、MRU 侧把当前歌词写出去
//
//  要整体移除本功能：删掉 src/Vendor/LyricScatter/ 整个目录，
//  去掉 Makefile 里那两行、去掉 KZSA.plist 的 MediaRemoteUI、去掉设置页入口，重编即可。

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

#pragma mark - 补齐 DriftIsland 的 6 个外部符号（原样搬自 Tweak.mm）

// 诊断日志落盘（原版 RLog 是格式化宏；这里改成写文件，方便真机排障）
static void KZLyricFileLog(NSString *tag, NSString *line) {
    if (!line.length) return;
    static NSString *path;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *d = @"/var/mobile/Library/Caches/com.minis.kzsa";
        [[NSFileManager defaultManager] createDirectoryAtPath:d withIntermediateDirectories:YES
                                 attributes:@{NSFilePosixPermissions: @0777} error:NULL];
        path = [d stringByAppendingPathComponent:@"lyric.log"];
    });
    @try {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSDictionary *at = [fm attributesOfItemAtPath:path error:NULL];
        if ([at[NSFileSize] unsignedLongLongValue] > 300 * 1024) [fm removeItemAtPath:path error:NULL];
        NSDateFormatter *df = [NSDateFormatter new];
        df.dateFormat = @"HH:mm:ss.SSS";
        NSString *out = [NSString stringWithFormat:@"[%@][%@] %@\n",
                         [df stringFromDate:[NSDate date]], tag, line];
        NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:path];
        if (!h) { [out writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL]; return; }
        [h seekToEndOfFile];
        [h writeData:[out dataUsingEncoding:NSUTF8StringEncoding]];
        [h closeFile];
    } @catch (__unused NSException *e) {}
}
#define RLog(fmt, ...) KZLyricFileLog(@"SB", [NSString stringWithFormat:fmt, ##__VA_ARGS__])

static BOOL gDILogBypass = NO;

static UIColor *diColorFromHex(NSString *hex) {
    if (!hex.length) return nil;
    NSMutableString *s = [NSMutableString stringWithString:hex];
    [s replaceOccurrencesOfString:@"#" withString:@"" options:0 range:NSMakeRange(0, s.length)];
    if (s.length < 6) return nil;
    unsigned v = 0;
    NSScanner *sc = [NSScanner scannerWithString:s];
    if (![sc scanHexInt:&v]) return nil;
    CGFloat r = ((v >> 16) & 0xFF) / 255.0;
    CGFloat g = ((v >> 8) & 0xFF) / 255.0;
    CGFloat b = (v & 0xFF) / 255.0;
    CGFloat a = 1.0;
    if (s.length >= 8) {
        unsigned av = 0;
        [[NSScanner scannerWithString:[s substringFromIndex:6]] scanHexInt:&av];
        a = (av & 0xFF) / 255.0;
    }
    return [UIColor colorWithRed:r green:g blue:b alpha:a];
}

static void diForEachWindow(void (^blk)(UIWindow *w)) {
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) blk(w);
    }
}

// MediaRemoteUI 的沙盒容器（歌词由 MRU 进程写、SpringBoard 进程读，靠这个目录交换）
static NSString *diMruOwnContainer(void) {
    static NSString *path; static BOOL tried;
    if (tried) return path;
    tried = YES;
    @try {
        Class proxyCls = NSClassFromString(@"LSApplicationProxy");
        if ([proxyCls respondsToSelector:@selector(applicationProxyForIdentifier:)]) {
            id proxy = ((id (*)(id, SEL, id))objc_msgSend)(proxyCls, @selector(applicationProxyForIdentifier:),
                                                          @"com.apple.MediaRemoteUI");
            SEL urlSel = NSSelectorFromString(@"dataContainerURL");
            if (proxy && [proxy respondsToSelector:urlSel]) {
                NSURL *url = ((NSURL *(*)(id, SEL))objc_msgSend)(proxy, urlSel);
                if (url.path.length) path = url.path;
            }
        }
    } @catch (__unused NSException *e) {}
    if (!path.length) {
        NSString *root = @"/var/mobile/Containers/Data/Application";
        for (NSString *uuid in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:root error:NULL]) {
            NSString *dir = [root stringByAppendingPathComponent:uuid];
            NSDictionary *meta = [NSDictionary dictionaryWithContentsOfFile:
                [dir stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"]];
            if ([meta[@"MCMMetadataIdentifier"] isEqual:@"com.apple.MediaRemoteUI"]) { path = dir; break; }
        }
    }
    return path;
}

static NSString *diMruSharedDir(void) {
    NSString *c = diMruOwnContainer();
    return c.length ? [c stringByAppendingPathComponent:@"Library/Caches/com.abgg332.driftisland"] : nil;
}
static void diMruFileLog(NSString *line) { KZLyricFileLog(@"MRU", line); }

#pragma mark - 照抄模块本体（这一行以下全部是 DriftIsland 的原始代码）

#include "DILyricScatter373.inc"

#pragma mark - 两个入口

// SpringBoard 侧：装定时器、开始读歌词生成粒子（内部幂等，重复调用无副作用）
void KZLyricInstall(void) {
    @try { diLSInstall(); } @catch (__unused NSException *e) {}
}

// MRU 侧：先把「桌面歌词」模块挂上（原码的歌词来源），再把岛上当前那句写出去
extern "C" void KZStripAttach(UIView *host);
void KZLyricSyncFromMRU(void) {
    static CFAbsoluteTime last = 0;
    CFAbsoluteTime now = CACurrentMediaTime();
    if (now - last < 0.4) return;
    last = now;
    __block UIView *root = nil;
    diForEachWindow(^(UIWindow *w) {
        if (root) return;
        if (w.hidden || w.bounds.size.width < 2) return;
        root = w.rootViewController.view ?: w;
    });
    if (!root) return;
    /* KZSA 2.9.4: 原码的歌词条（DIDesktopLyric373.inc，照搬 DIPlayerEntry.mm）。
       它是「屏幕下方那条歌词」= 整棵视图树里最靠下的一个标签,
       正好被 diLSWriteLyric 挑中; 没有它, 挑到的就是岛上的时间/分隔符。 */
    @try { KZStripAttach(root); } @catch (__unused NSException *e) {}
    @try { diLSWriteLyric(root, nil); } @catch (__unused NSException *e) {}
}

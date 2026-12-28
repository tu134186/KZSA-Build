//  KZExpTextGlue.mm
//  「展开岛文字位置 / 颜色 / 投送按钮」模块的胶水。
//  里面只有两类东西：
//    1. 原码 .inc 依赖、但定义在 Tweak.mm 其它地方的外部符号（逐个标明原行号，原样搬）
//    2. 一个安装入口（照他的 diActivityInstallTextHook 那套调）
//  不含任何自写逻辑。
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <substrate.h>
#import <dlfcn.h>

#define RLog(fmt, ...) do { } while (0)
static void diMruFileLog(NSString *line) { }

#pragma mark - 原码外部符号（Tweak.mm）

/* Tweak.mm:566 原样 */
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

/* Tweak.mm:673 原样 */
static NSString *diHexFromUIColor(UIColor *c) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (!c || ![c getRed:&r green:&g blue:&b alpha:&a]) return nil;
    return [NSString stringWithFormat:@"%02X%02X%02X%02X", (int)lround(r * 255.0),
            (int)lround(g * 255.0), (int)lround(b * 255.0), (int)lround(a * 255.0)];
}

/* Tweak.mm:6712 原样 */
static UIColor *diColorAt(NSArray<UIColor *> *colors, CGFloat t) {
    if (!colors.count) return nil;
    if (colors.count == 1) return colors.firstObject;
    t = MIN(MAX(t, 0.0), 1.0);
    CGFloat x = t * (CGFloat)(colors.count - 1);
    NSInteger i = (NSInteger)floor(x);
    NSInteger j = MIN(i + 1, (NSInteger)colors.count - 1);
    CGFloat f = x - (CGFloat)i;
    CGFloat r1 = 0, g1 = 0, b1 = 0, a1 = 0, r2 = 0, g2 = 0, b2 = 0, a2 = 0;
    [colors[i] getRed:&r1 green:&g1 blue:&b1 alpha:&a1];
    [colors[j] getRed:&r2 green:&g2 blue:&b2 alpha:&a2];
    return [UIColor colorWithRed:r1 + (r2 - r1) * f green:g1 + (g2 - g1) * f
                            blue:b1 + (b2 - b1) * f alpha:a1 + (a2 - a1) * f];
}

/* Tweak.mm:17135 原样 */
static NSString *diMruSelfDir(void) {
    static NSString *d;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *c = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
        if (c.length) d = [c stringByAppendingPathComponent:@"com.abgg332.driftisland"];
    });
    return d;
}

/* Tweak.mm:17361 原样 */
static UIViewController *diActivityAncestorVC(UIView *view) {
    SEL vcSel = NSSelectorFromString(@"_viewControllerForAncestor");
    if (!vcSel || ![view respondsToSelector:vcSel]) return nil;
    @try {
        return ((UIViewController *(*)(id, SEL))objc_msgSend)(view, vcSel);
    } @catch (__unused NSException *e) { return nil; }
}

/* Tweak.mm:17212 / 17249 / 17284 —— 诊断上报，本模块不参与，按原样空实现 */
static void diMruReport(NSString *tag, NSString *detail) { }
static void diMruPostPayload(NSString *tag, NSString *payload) { }
static BOOL diMruPrefOn(void) { return NO; }

#pragma mark - 歌词粒子那边提供的一句（跨编译单元）

extern "C" void KZLSWriteLyricBridge(UIView *root, NSArray *stable);

/* 原码里所有 diLSWriteLyric(root, stable) 都调这个同名包装 */
#define KZLSWriteLyric(root, stable) KZLSWriteLyricBridge((root), (stable))

/* 原码里定义在别处、本模块要用到的几个全局（原样搬） */
static UIColor *gNotifyColor = nil;      /* 原码全局: 通知配色 */
static char kLabelFlowMask;              /* 原码全局: 流光关联对象 key */
static IMP gDIActivityOrigLayout;        /* 原码全局: 素材布局 hook 原函数 */

#include "DIExpText.inc"

#pragma mark - 安装入口（照他的 diActivityInstallTextHook 调，另外补素材类那个 hook）

/* Tweak.mm:19044 原样 */
static NSArray<NSString *> *diActivityClassNames(void) {
    return @[@"MRUFlippingArtworkView", @"MRUActivityArtworkView", @"MRUArtworkView"];
}

static IMP gKZArtworkLayoutOrig;
static void *KZArtworkLayoutThunk(void) { return (void *)diActivityLayout; }

extern "C" void KZExpTextInstall(void) {
    static BOOL hooked;
    if (hooked) return;
    diActivityInstallTextHook();          /* 原码函数：hook MRUActivityNowPlayingViewController + UILabel */
    for (NSString *name in diActivityClassNames()) {
        Class c = NSClassFromString(name);
        if (![c isSubclassOfClass:UIView.class]) continue;
        Method m = class_getInstanceMethod(c, @selector(layoutSubviews));
        if (!m) continue;
        MSHookMessageEx(c, @selector(layoutSubviews), (IMP)diActivityLayout, &gKZArtworkLayoutOrig);
        break;
    }
    hooked = YES;
}

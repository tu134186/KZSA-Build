//  KZLSGlue.mm
//  歌词粒子模块 —— 依赖补充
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
#import <substrate.h>
#import <dlfcn.h>

#pragma mark - 补齐 DriftIsland 的 6 个外部符号（原样搬自 Tweak.mm）

#define RLog(fmt, ...) do { } while (0)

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
static void diMruFileLog(NSString *line) { }

#pragma mark - 照抄模块本体（这一行以下全部是 DriftIsland 的原始代码）

#include "DILyricScatter373.inc"

#pragma mark - 原码：文字候选筛选（DriftIsland Tweak.mm diTextIsClock/diTextHasLabelChild/diTextIsCandidate，原样）

/* 时间戳(01:23 / -0:45)不是歌词, 不参与移动 */
static BOOL diTextIsClock(NSString *t) {
    if (!t.length) return NO;
    static NSRegularExpression *re;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        re = [NSRegularExpression regularExpressionWithPattern:@"^\\s*-?\\d{1,2}:\\d{2}\\s*$"
                                                       options:0 error:NULL];
    });
    return [re firstMatchInString:t options:0 range:NSMakeRange(0, t.length)] != nil;
}
static BOOL diTextHasLabelChild(UIView *v, int depth) {
    if (depth < 0) return NO;
    for (UIView *c in v.subviews) {
        if ([c isKindOfClass:UILabel.class]) return YES;
        if (diTextHasLabelChild(c, depth - 1)) return YES;
    }
    return NO;
}
static BOOL diTextIsCandidate(UIView *v, UIView *root) {
    if (!v || v == root || v.hidden || v.alpha < 0.05 || !v.window) return NO;
    CGSize s = v.bounds.size;
    /* 2.8.86: 放宽到 12x6 ~ 90 高 —— 歌词常是 20~40 高的多行容器,
       上一版卡在 60, MRU 里稍微大一点的文字块整块被漏掉。 */
    if (s.width < 12 || s.height < 6 || s.height > 90) return NO;
    NSString *cn = NSStringFromClass(v.class);
    /* 2.8.91: 头部容器整块可能比 root 还宽, 单独放行 */
    BOOL headerLike = [cn containsString:@"Header"];
    if (!headerLike && s.width > root.bounds.size.width * 0.96) return NO;
    BOOL isUILabel = [v isKindOfClass:UILabel.class];
    BOOL nameLike = [cn containsString:@"Label"] || [cn containsString:@"Text"]
                 || headerLike || [cn containsString:@"Marquee"];
    if (!isUILabel && !nameLike) return NO;
    /* 自定义容器(标题+歌词的竖排栈)也收 —— 但必须真的装着文字 */
    if (!isUILabel && ![cn containsString:@"Label"] && !diTextHasLabelChild(v, 3)) return NO;
    if (isUILabel && diTextIsClock(((UILabel *)v).text)) return NO;
    return YES;
}

/* 原码 diActivityTextApply 里的收集循环（连 header 识别一起，原样） */
static NSArray<UIView *> *diCollectTextCandidates(UIView *root, UIView **outHeader) {
    NSMutableArray<UIView *> *cands = [NSMutableArray array];
    UIView *header = nil;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:root];
    NSUInteger budget = 1200;
    while (stack.count && budget--) {
        UIView *v = stack.lastObject; [stack removeLastObject];
        if (v != root && diTextIsCandidate(v, root)) {
            [cands addObject:v];
            if (!header && [NSStringFromClass(v.class) containsString:@"Header"]) header = v;
        }
        for (UIView *c in v.subviews) [stack addObject:c];
    }
    if (outHeader) *outHeader = header;
    return cands;
}

#pragma mark - 原码：文字 hook（Tweak.mm diActivityTextLayout / diActivityInstallTextHook，原样）

/* 原码 diActivityAncestorVC（原样） */
static UIViewController *diActivityAncestorVC(UIView *view) {
    SEL vcSel = NSSelectorFromString(@"_viewControllerForAncestor");
    if (!vcSel || ![view respondsToSelector:vcSel]) return nil;
    @try {
        return ((UIViewController *(*)(id, SEL))objc_msgSend)(view, vcSel);
    } @catch (__unused NSException *e) { return nil; }
}

/* 原码 diActivityClassNames（原样） */
static NSArray<NSString *> *diActivityClassNames(void) {
    return @[@"MRUFlippingArtworkView", @"MRUActivityArtworkView", @"MRUArtworkView"];
}

/* 原码 diActivityTextApply 的后半段（原样抄）：
   root 检查 → 候选 → header 优先 → 去嵌套 → stable 要求 宽>=100 高>=45 → 交出去。
   省掉的只有「文字位置/文字颜色」两段（这两个功能我们没搬）。 */
static void KZTextApplyTail(UIView *root) {
    if (!root || !root.window) { diLSWriteLyric(nil, nil); return; }
    if (root.bounds.size.width < 120) { diLSWriteLyric(nil, nil); return; }

    UIView *header = nil;
    NSArray<UIView *> *cands = diCollectTextCandidates(root, &header);
    if (!cands.count) { diLSWriteLyric(nil, nil); return; }

    NSMutableArray<UIView *> *targets = [NSMutableArray array];
    if (header) {
        [targets addObject:header];
    } else {
        for (UIView *v in cands) {
            BOOL covered = NO;
            for (UIView *a = v.superview; a && a != root; a = a.superview) {
                if ([cands containsObject:a]) { covered = YES; break; }
            }
            if (!covered) [targets addObject:v];
        }
    }
    if (!targets.count) return;

    NSMutableArray<UIView *> *stable = [NSMutableArray array];
    for (UIView *v in targets) {
        if (!v.superview) continue;
        CGSize bs = v.bounds.size;
        /* 3.2.15: 太小的块不是歌词（歌名/时间/按钮） */
        if (bs.height < 45.0 || bs.width < 100.0) continue;
        [stable addObject:v];
    }
    if (!stable.count) { diLSWriteLyric(nil, nil); return; }

    diLSWriteLyric(root, stable);
}

/* 原码 diActivityTextLayout（原样） */
static IMP gKZTextLayoutOrig;
static void diActivityTextLayout(id self, SEL cmd) {
    if (gKZTextLayoutOrig) ((void (*)(id, SEL))gKZTextLayoutOrig)(self, cmd);
    @try {
        if ([self isKindOfClass:UIViewController.class]) {
            UIViewController *vc = (UIViewController *)self;
            if (vc.isViewLoaded) KZTextApplyTail(vc.view);
        }
    } @catch (__unused NSException *e) {}
}

/* 原码 diActivityLayout —— 岛素材视图每次 layout 补一次文字处理（0.3s 节流）。
   去掉的是跟专辑遮罩有关的那两行，文字这段一字未改。 */
static IMP gKZArtworkLayoutOrig;
static void diActivityLayout(id self, SEL cmd) {
    if (gKZArtworkLayoutOrig) ((void (*)(id, SEL))gKZArtworkLayoutOrig)(self, cmd);
    @try {
        static CFAbsoluteTime tText;
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        CFTimeInterval gap = 0.3;
        if (now - tText > gap) {
            UIViewController *vc = diActivityAncestorVC((UIView *)self);
            if (vc && vc.isViewLoaded) { tText = now; KZTextApplyTail(vc.view); }
        }
    } @catch (__unused NSException *e) {}
}

/* 原码 diActivityInstallTextHook（原样）+ diActivityInstall 里挂素材布局那一段 */
static void KZInstallTextHook(void) {
    static BOOL hooked;
    if (hooked) return;
    Class vcCls = NSClassFromString(@"MRUActivityNowPlayingViewController");
    if (vcCls) {
        SEL sel = @selector(viewDidLayoutSubviews);
        if (class_getInstanceMethod(vcCls, sel))
            MSHookMessageEx(vcCls, sel, (IMP)diActivityTextLayout, &gKZTextLayoutOrig);
    }
    /* 原码按优先级取第一个存在的素材类 */
    for (NSString *name in diActivityClassNames()) {
        Class c = NSClassFromString(name);
        if (![c isSubclassOfClass:UIView.class]) continue;
        Method m = class_getInstanceMethod(c, @selector(layoutSubviews));
        if (!m) continue;
        MSHookMessageEx(c, @selector(layoutSubviews), (IMP)diActivityLayout, &gKZArtworkLayoutOrig);
        break;
    }
    if (vcCls || gKZArtworkLayoutOrig) {
        hooked = YES;
        diMruFileLog([NSString stringWithFormat:@"text hook 已装 vc=%@ art=%@",
            gKZTextLayoutOrig ? @"有" : @"无", gKZArtworkLayoutOrig ? @"有" : @"无"]);
    }
}

#pragma mark - 两个入口

// SpringBoard 侧：装定时器、开始读歌词生成粒子（内部幂等，重复调用无副作用）
void KZLyricInstall(void) {
    @try { diLSInstall(); } @catch (__unused NSException *e) {}
}

// MRU 侧：装「展开岛文字」模块（它就是原码 diActivityInstall 里那套文字 hook）
extern "C" void KZExpTextInstall(void);
extern "C" NSString *KZLyricSharedDir(void) { return diMruSharedDir(); }
extern "C" void KZLSWriteLyricBridge(UIView *root, NSArray *stable) {
    diLSWriteLyric(root, stable);
}
void KZLyricSyncFromMRU(void) {
    @try { KZExpTextInstall(); } @catch (__unused NSException *e) {}
}

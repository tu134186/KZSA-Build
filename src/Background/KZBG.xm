#import "../Common/KZTweakCommon.h"
#import "KZBGAPI.h"
#import <ImageIO/ImageIO.h>
#import <AVFoundation/AVFoundation.h>
#import <AVFoundation/AVAudioSession.h>
#import <CoreMedia/CoreMedia.h>
#import <objc/runtime.h>
#import <QuartzCore/QuartzCore.h>

// KZSA 2.7.5 background port.
// Upstream implementation: DriftIsland / OwnGoal Studio, DIIslandBackground324.inc
// and DIBackgroundAnimation327.inc. See THIRD_PARTY_NOTICES.md for attribution.
// The upstream module is retained with minimal host/settings adapters below.

#define KZ_BG_TAG 0x4B60

static NSString *gKZBGPathCache = nil;
static CFTimeInterval gKZBGPathAt = 0;

static BOOL KZBGIsEnabled(void) {
    return KZPrefBool(kKZKeyEnabled, YES) && KZPrefBool(kKZKeyBGOn, NO);
}
static NSString *KZBGRoot(void) {
    NSArray *cands = @[@"/var/mobile/DynamicIsland/bg",
                       @"/var/jb/var/mobile/DynamicIsland/bg"];
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *p in cands) {
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:p isDirectory:&isDir] && isDir) return p;
    }
    return nil;
}
static NSString *KZBGPath(void) {
    CFTimeInterval now = CACurrentMediaTime();
    if (gKZBGPathAt > 0 && now >= gKZBGPathAt && now - gKZBGPathAt < .5)
        return gKZBGPathCache;
    NSString *name = KZPrefStr(kKZKeyBGSet);
    NSString *path = nil;
    if ([name isKindOfClass:NSString.class] && name.length) {
        if ([name hasPrefix:@"/"] && [NSFileManager.defaultManager fileExistsAtPath:name]) {
            path = name;
        } else {
            NSString *root = KZBGRoot();
            if (root) {
                NSString *candidate = [root stringByAppendingPathComponent:name];
                if ([NSFileManager.defaultManager fileExistsAtPath:candidate]) path = candidate;
            }
        }
    }
    gKZBGPathCache = path;
    gKZBGPathAt = now;
    return path;
}
static void KZBGSetupAudioSession(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        @try {
            [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryAmbient
                                             withOptions:AVAudioSessionCategoryOptionMixWithOthers
                                                   error:NULL];
        } @catch (__unused NSException *e) {}
    });
}
static UIImage *KZBGAnimatedGIFAtPath(NSString *path) {
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!source) return nil;
    size_t count = CGImageSourceGetCount(source);
    if (count == 0 || count > 240) {
        CFRelease(source);
        return nil;
    }
    NSMutableArray<UIImage *> *frames = [NSMutableArray arrayWithCapacity:count];
    double total = 0;
    for (size_t i = 0; i < count; i++) {
        @autoreleasepool {
            CGImageRef cg = CGImageSourceCreateImageAtIndex(source, i, NULL);
            if (cg) {
                UIImage *frame = [UIImage imageWithCGImage:cg scale:UIScreen.mainScreen.scale orientation:UIImageOrientationUp];
                if (frame) [frames addObject:frame];
                CGImageRelease(cg);
            }
            double delay = .08;
            CFDictionaryRef props = CGImageSourceCopyPropertiesAtIndex(source, i, NULL);
            if (props) {
                CFDictionaryRef gif = CFDictionaryGetValue(props, kCGImagePropertyGIFDictionary);
                if (gif) {
                    CFNumberRef n = CFDictionaryGetValue(gif, kCGImagePropertyGIFUnclampedDelayTime);
                    if (!n) n = CFDictionaryGetValue(gif, kCGImagePropertyGIFDelayTime);
                    if (n) {
                        double value = 0;
                        CFNumberGetValue(n, kCFNumberDoubleType, &value);
                        if (value >= .02 && value <= 2.0) delay = value;
                    }
                }
                CFRelease(props);
            }
            total += delay;
        }
    }
    CFRelease(source);
    if (!frames.count) return nil;
    if (frames.count == 1) return frames.firstObject;
    // UIImage's built-in animated image uses an averaged frame cadence.
    // The per-frame delay values are still parsed and contribute to total duration.
    return [UIImage animatedImageWithImages:frames duration:MAX(.1, total)];
}

// Compatibility adapters for the imported DriftIsland background module.
// KZSA has one selected background asset, so it feeds that same selection to
// compact/expanded/right-satellite routes while retaining independent players per host.
#define setupAudioSession() KZBGSetupAudioSession()
#define enabled (KZBGIsEnabled())
#define gLocked NO
#define gScreenOff328 NO
#define notifyBgOff NO
#define logEnabled (KZDiagOn())
#define recOn (KZBGIsEnabled())
#define smallOn (KZBGIsEnabled())
#define expandOn (KZBGIsEnabled())
#define recIdx 0
#define animScale 1.0
#define animOffsetX 0.0
#define animOffsetY 0.0
#define RLog(...) KZBGDiag([NSString stringWithFormat:__VA_ARGS__])
static NSString *materialPathFor(BOOL expanded) { (void)expanded; return KZBGPath(); }
static NSString *recVideoPath(void) { return KZBGPath(); }
static BOOL diIsNowPlayingHostCached(UIView *host) { (void)host; return NO; }
static char kHostIsNotif, kCapIsNotif;

// Imported upstream implementation. It owns one independent surface/player pair per host.
#include "DIIslandBackground324.inc"

#pragma mark - 藏黑色增益图（_SBGainMapView）
// 2.7.1 真机验证过：系统在灵动岛容器里铺了一张 _SBGainMapView（HDR 增益图），
// 素材垫在最底层会被它整块盖黑（中间看不到素材）。这里在「岛背景开着且有素材」时
// 把它记账并摘掉；关掉开关/没有素材时按原位置插回。

@interface KZBGainRec : NSObject
@property (nonatomic, strong) UIView *view;
@property (nonatomic, weak) UIView *parent;
@property (nonatomic, assign) NSUInteger index;
@end
@implementation KZBGainRec
@end

static NSMutableArray<KZBGainRec *> *gGainRemoved(void) {
    static NSMutableArray *a; static dispatch_once_t once;
    dispatch_once(&once, ^{ a = [NSMutableArray array]; });
    return a;
}
static BOOL gGainBusy = NO;
static BOOL gGainWantHide = NO;

static BOOL KZBGIsGainView(UIView *v) {
    return v && [NSStringFromClass(object_getClass(v)) isEqualToString:@"_SBGainMapView"];
}
static BOOL KZBGInAperture(UIView *v) {
    for (UIView *p = v; p; p = p.superview) {
        NSString *cn = NSStringFromClass(p.class);
        if ([cn containsString:@"SystemAperture"]) return YES;
        if ([p isKindOfClass:UIWindow.class]) break;
    }
    return NO;
}
static void KZBGainRestoreAll(void) {
    if (gGainBusy || ![NSThread isMainThread]) return;
    gGainBusy = YES;
    NSArray<KZBGainRec *> *list = [gGainRemoved() copy];
    for (KZBGainRec *r in list) {
        @try {
            UIView *v = r.view, *parent = r.parent;
            if (v && parent && !v.superview) {
                NSUInteger idx = MIN(r.index, parent.subviews.count);
                [parent insertSubview:v atIndex:idx];
            }
        } @catch (id e) { }
    }
    [gGainRemoved() removeAllObjects];
    gGainBusy = NO;
    KZBGDiag(@"gain restored");
}
static void KZBGainSweep(BOOL wantHide) {
    if (![NSThread isMainThread] || gGainBusy) return;
    if (wantHide != gGainWantHide) {
        gGainWantHide = wantHide;
        if (!wantHide) {
            if (gGainRemoved().count) KZBGainRestoreAll();
            return;
        }
    }
    if (!wantHide) return;
    BOOL any = NO;
    for (UIWindow *w in KZAllWindows()) {
        NSMutableArray *stack = [NSMutableArray arrayWithObject:w];
        NSInteger guard = 0;
        while (stack.count && guard++ < 4000) {
            UIView *v = [stack lastObject]; [stack removeLastObject];
            if (KZBGIsGainView(v) && KZBGInAperture(v)) {
                BOOL known = NO;
                for (KZBGainRec *r in gGainRemoved()) if (r.view == v) { known = YES; break; }
                if (!known) {
                    UIView *parent = v.superview;
                    if (parent && v.window) {
                        NSUInteger idx = [parent.subviews indexOfObjectIdenticalTo:v];
                        if (idx != NSNotFound) {
                            KZBGainRec *r = [KZBGainRec new];
                            r.view = v; r.parent = parent; r.index = idx;
                            [gGainRemoved() addObject:r];
                            gGainBusy = YES;
                            @try { [v removeFromSuperview]; } @finally { gGainBusy = NO; }
                            any = YES;
                        }
                    }
                }
            }
            for (UIView *s in v.subviews) [stack addObject:s];
        }
    }
    if (any) KZBGDiag([NSString stringWithFormat:@"gain hidden n=%lu", (unsigned long)gGainRemoved().count]);
}
static IMP gOrigGainLayout = NULL;
static void KZBGainLayout(id self, SEL _cmd) {
    if (gOrigGainLayout) ((void (*)(id, SEL))gOrigGainLayout)(self, _cmd);
    if (gGainBusy || ![NSThread isMainThread]) return;
    if (!KZPrefBool(kKZKeyEnabled, YES) || !KZPrefBool(kKZKeyBGOn, NO)) return;
    UIView *v = (UIView *)self;
    if (![v isKindOfClass:UIView.class] || !v.window) return;
    if (!KZBGInAperture(v)) return;
    for (KZBGainRec *r in gGainRemoved()) if (r.view == v) return;
    if (gGainRemoved().count >= 12) return;
    UIView *parent = v.superview;
    if (!parent) return;
    NSUInteger idx = [parent.subviews indexOfObjectIdenticalTo:v];
    if (idx == NSNotFound) return;
    KZBGainRec *r = [KZBGainRec new];
    r.view = v; r.parent = parent; r.index = idx;
    [gGainRemoved() addObject:r];
    gGainBusy = YES;
    @try { [v removeFromSuperview]; } @finally { gGainBusy = NO; }
    KZBGDiag(@"gain hook removed");
}
void KZBGInstallGainHook(void) {
    if (gOrigGainLayout) return;
    Class c = NSClassFromString(@"_SBGainMapView");
    if (!c || ![c isSubclassOfClass:UIView.class]) return;
    SEL sel = @selector(layoutSubviews);
    Method m = class_getInstanceMethod(c, sel);
    if (!m) return;
    const char *enc = method_getTypeEncoding(m);
    if (!enc || enc[0] != 'v' || method_getNumberOfArguments(m) != 2) return;
    Method local = NULL;
    unsigned int cnt = 0;
    Method *list = class_copyMethodList(c, &cnt);
    for (unsigned int i = 0; i < cnt; i++) if (sel_isEqual(method_getName(list[i]), sel)) { local = list[i]; break; }
    free(list);
    if (!local) {
        class_addMethod(c, sel, method_getImplementation(m), enc);
        list = class_copyMethodList(c, &cnt);
        for (unsigned int i = 0; i < cnt; i++) if (sel_isEqual(method_getName(list[i]), sel)) { local = list[i]; break; }
        free(list);
    }
    if (!local) return;
    gOrigGainLayout = method_getImplementation(local);
    method_setImplementation(local, (IMP)KZBGainLayout);
    KZBGDiag(@"gain hook installed");
}


void KZBGDiag(NSString *line) {
    if (!KZDiagOn() || !line.length) return;
    KZCVLog(line);
}

void KZBGInvalidate(void) {
    gKZBGPathAt = 0;
    gKZBGPathCache = nil;
    KZBGainSweep(KZBGIsEnabled() && KZBGPath().length > 0);
    for (DIIslandBackground324 *surface in diBackgrounds324.allObjects) {
        @try { [surface refresh]; } @catch (__unused NSException *e) {}
    }
}

void KZBGRemoveAll(void) {
    KZBGainSweep(NO);
    NSArray *surfaces = diBackgrounds324.allObjects ?: @[];
    for (DIIslandBackground324 *surface in surfaces) {
        UIView *host = surface.host;
        [surface stop];
        [surface removeFromSuperview];
        if (host) objc_setAssociatedObject(host, &kDIBackground324, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [diBackgrounds324 removeAllObjects];
}

void KZContainerBGSync(UIView *cont, CGSize modelSize) {
    (void)modelSize;
    if (!cont || !NSThread.isMainThread) return;
    diDirectBackgroundHost324(cont);
}

void KZBGSyncAll(NSInteger mode) {
    (void)mode;
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ KZBGSyncAll(mode); });
        return;
    }
    diDirectBackgroundTick324();
    // 岛背景真在显示（开关开 + 素材存在）才摘增益图；否则按原位置插回
    KZBGainSweep(KZBGIsEnabled() && KZBGPath().length > 0);
}


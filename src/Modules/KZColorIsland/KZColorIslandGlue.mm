#import "KZColorIslandAPI.h"
#import "../../Common/KZTweakCommon.h"

extern void KZColorIslandApplyHost(UIView *host);
extern void KZColorIslandRefreshAll(void);

static NSString *const kMod = @"ColorIsland";
static BOOL gHooked = NO;
static void (*gOrigLayout)(id, SEL) = NULL;

static void kzCILayoutHook(id self, SEL _cmd) {
    if (gOrigLayout) gOrigLayout(self, _cmd);
    @try {
        if ([self isKindOfClass:UIView.class]) KZColorIslandApplyHost((UIView *)self);
    } @catch (id e) { KZCaught(@"KZColorIslandGlue:layout", e); }
}

BOOL KZColorIslandEnabled(void) {
    return KZPrefBool(kKZKeyEnabled, YES)
        && KZModPrefBool(kMod, @"enabled", NO)
        && !KZRecordingActive();
}

void KZColorIslandInstall(void) {
    if (gHooked) return;   // 幂等
    Class c = NSClassFromString(@"_SBSystemApertureContainerViewContentView");
    SEL sel = @selector(layoutSubviews);
    if (!c || !class_getInstanceMethod(c, sel)) return;
    MSHookMessageEx(c, sel, (IMP)kzCILayoutHook, (IMP *)&gOrigLayout);
    gHooked = YES;
}

void KZColorIslandTick(void) {
    if (!KZColorIslandEnabled()) return;
    KZColorIslandRefreshAll();   // 0.12s 签名巡检，签名不变时不重建动画
}

void KZColorIslandReapply(void) {
    KZModPrefReload(kMod);
    KZColorIslandRefreshAll();
}

void KZColorIslandUninstall(void) {
    KZColorIslandRefreshAll();   // enabled=NO 时 RemoveFrom 全部渐变层并停 displayLink
}

#import "KZIslandFxAPI.h"
#import "../../Common/KZTweakCommon.h"

extern void KZIslandFxApplyContainer(UIView *container);
extern void KZIslandFxRemoveAll(void);

static NSString *const kMod = @"IslandFx";
static BOOL gHooked = NO;
static void (*gOrigLayout)(id, SEL) = NULL;

static void kzFxLayoutHook(id self, SEL _cmd) {
    if (gOrigLayout) gOrigLayout(self, _cmd);
    @try {
        if ([self isKindOfClass:UIView.class]) KZIslandFxApplyContainer((UIView *)self);
    } @catch (id e) { KZCaught(@"KZIslandFxGlue:layout", e); }
}

BOOL KZIslandFxEnabled(void) {
    return KZPrefBool(kKZKeyEnabled, YES)
        && KZModPrefBool(kMod, @"enabled", NO)
        && !KZRecordingActive();
}

void KZIslandFxInstall(void) {
    if (gHooked) return;
    Class c = NSClassFromString(@"SBSystemApertureContainerView");
    SEL sel = @selector(layoutSubviews);
    if (!c || !class_getInstanceMethod(c, sel)) return;
    MSHookMessageEx(c, sel, (IMP)kzFxLayoutHook, (IMP *)&gOrigLayout);
    gHooked = YES;
}

void KZIslandFxTick(void) {
    // 显示链接与 layout hook 驱动，无需轮询
}

void KZIslandFxReapply(void) {
    KZModPrefReload(kMod);
    KZIslandFxRemoveAll();
}

void KZIslandFxUninstall(void) {
    KZIslandFxRemoveAll();
}

#import "KZPillHideAPI.h"
#import "../../Common/KZTweakCommon.h"

extern void KZPillHideApplyContainer(UIView *container);
extern void KZPillHideRestoreAll(void);

static NSString *const kMod = @"PillHide";
static BOOL gHooked = NO;
static void (*gOrigLayout)(id, SEL) = NULL;

static void kzPHLayoutHook(id self, SEL _cmd) {
    if (gOrigLayout) gOrigLayout(self, _cmd);
    @try {
        if ([self isKindOfClass:UIView.class]) KZPillHideApplyContainer((UIView *)self);
    } @catch (id e) { KZCaught(@"KZPillHideGlue:layout", e); }
}

BOOL KZPillHideEnabled(void) {
    return KZPrefBool(kKZKeyEnabled, YES)
        && KZModPrefBool(kMod, @"enabled", NO)
        && !KZRecordingActive();
}

void KZPillHideInstall(void) {
    if (gHooked) return;
    Class c = NSClassFromString(@"SBSystemApertureContainerView");
    SEL sel = @selector(layoutSubviews);
    if (!c || !class_getInstanceMethod(c, sel)) return;
    MSHookMessageEx(c, sel, (IMP)kzPHLayoutHook, (IMP *)&gOrigLayout);
    gHooked = YES;
}

void KZPillHideTick(void) { }

void KZPillHideReapply(void) {
    KZModPrefReload(kMod);
    if (!KZPillHideEnabled()) KZPillHideRestoreAll();
}

void KZPillHideUninstall(void) {
    KZPillHideRestoreAll();
}

#import "KZRhythmAPI.h"
#import "../../Common/KZTweakCommon.h"

extern void KZRhythmStartReceiver(void);
extern void KZRhythmStopReceiver(void);
extern void KZRhythmApplyContainer(UIView *container);

static NSString *const kMod = @"Rhythm";
static BOOL gHooked = NO;
static void (*gOrigLayout)(id, SEL) = NULL;

static void kzRhLayoutHook(id self, SEL _cmd) {
    if (gOrigLayout) gOrigLayout(self, _cmd);
    @try {
        if ([self isKindOfClass:UIView.class]) KZRhythmApplyContainer((UIView *)self);
    } @catch (id e) { KZCaught(@"KZRhythmGlue:layout", e); }
}

BOOL KZRhythmEnabled(void) {
    return KZPrefBool(kKZKeyEnabled, YES)
        && KZModPrefBool(kMod, @"enabled", NO)
        && !KZRecordingActive();
}

void KZRhythmInstall(void) {
    KZRhythmStartReceiver();   // 幂等：总开关重新打开时能恢复收包
    if (gHooked) return;
    Class c = NSClassFromString(@"SBSystemApertureContainerView");
    SEL sel = @selector(layoutSubviews);
    if (c && class_getInstanceMethod(c, sel)) {
        MSHookMessageEx(c, sel, (IMP)kzRhLayoutHook, (IMP *)&gOrigLayout);
    }
    gHooked = YES;
}

void KZRhythmTick(void) {
    // layout hook 驱动重绘；高频收包在独立线程，不进入 KZTick
}

void KZRhythmReapply(void) {
    KZModPrefReload(kMod);
}

void KZRhythmUninstall(void) {
    KZRhythmStopReceiver();
}

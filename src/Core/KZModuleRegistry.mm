#import "KZModuleRegistry.h"
#import "../Common/KZTweakCommon.h"
#import "../Modules/KZWidgetHide/KZWidgetHideAPI.h"
#import "../Modules/KZColorIsland/KZColorIslandAPI.h"
#import "../Modules/KZIslandFx/KZIslandFxAPI.h"
#import "../Modules/KZPillHide/KZPillHideAPI.h"
#import "../Modules/KZRhythm/KZRhythmAPI.h"

static const KZModule kKZModules[] = {
    { "WidgetHide", KZWidgetHideInstall, KZWidgetHideTick, KZWidgetHideReapply, KZWidgetHideUninstall, KZWidgetHideEnabled },
    { "ColorIsland",KZColorIslandInstall,KZColorIslandTick,KZColorIslandReapply,KZColorIslandUninstall,KZColorIslandEnabled },
    { "IslandFx",   KZIslandFxInstall,   KZIslandFxTick,   KZIslandFxReapply,   KZIslandFxUninstall,   KZIslandFxEnabled },
    { "PillHide",   KZPillHideInstall,   KZPillHideTick,   KZPillHideReapply,   KZPillHideUninstall,   KZPillHideEnabled },
    { "Rhythm",     KZRhythmInstall,     KZRhythmTick,     KZRhythmReapply,     KZRhythmUninstall,     KZRhythmEnabled },
};
static const NSUInteger kKZModuleCount = sizeof(kKZModules) / sizeof(kKZModules[0]);

static void KZModuleNotifyCB(CFNotificationCenterRef center, void *observer,
                             CFStringRef name, const void *object, CFDictionaryRef info) {
    NSString *n = (__bridge NSString *)name;
    for (NSUInteger i = 0; i < kKZModuleCount; i++) {
        NSString *expect = KZModNotifyName([NSString stringWithUTF8String:kKZModules[i].name]);
        if ([n isEqualToString:expect]) {
            KZModPrefReload([NSString stringWithUTF8String:kKZModules[i].name]);
            if (kKZModules[i].reapply) kKZModules[i].reapply();
            return;
        }
    }
}

void KZModulesInstall(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;
    for (NSUInteger i = 0; i < kKZModuleCount; i++) {
        if (kKZModules[i].install) {
            @try { kKZModules[i].install(); }
            @catch (NSException *e) { KZCaught(@"KZModuleRegistry:install", e); }
        }
    }
    CFNotificationCenterRef nc = CFNotificationCenterGetDarwinNotifyCenter();
    for (NSUInteger i = 0; i < kKZModuleCount; i++) {
        CFStringRef n = (__bridge CFStringRef)KZModNotifyName([NSString stringWithUTF8String:kKZModules[i].name]);
        CFNotificationCenterAddObserver(nc, NULL, KZModuleNotifyCB, n, NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
    }
}

void KZModulesTick(void) {
    for (NSUInteger i = 0; i < kKZModuleCount; i++) {
        if (!kKZModules[i].tick) continue;
        @try { kKZModules[i].tick(); }
        @catch (NSException *e) { KZCaught(@"KZModuleRegistry:tick", e); }
    }
}

void KZModulesReapply(void) {
    for (NSUInteger i = 0; i < kKZModuleCount; i++) {
        if (!kKZModules[i].reapply) continue;
        @try { kKZModules[i].reapply(); }
        @catch (NSException *e) { KZCaught(@"KZModuleRegistry:reapply", e); }
    }
}

void KZModulesUninstall(void) {
    for (NSUInteger i = 0; i < kKZModuleCount; i++) {
        if (!kKZModules[i].uninstall) continue;
        @try { kKZModules[i].uninstall(); }
        @catch (NSException *e) { KZCaught(@"KZModuleRegistry:uninstall", e); }
    }
}

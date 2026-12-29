#import "KZWidgetHideAPI.h"
#import "../../Common/KZTweakCommon.h"

// 薄适配层：独立域 com.minis.kzsa.WidgetHide + KZSA 总开关 + 录屏态避让。
// 原码 KZWidgetHide.xm 除 4 处域/门控/boot 适配外，与漂流岛 DIWidgetHide.mm 逐字一致。
static NSString *const kMod = @"WidgetHide";

extern void KZWidgetHideBoot(void);

// 由 KZWidgetHide.xm 的 diwReloadPrefs() 调用，替代原漂流岛主域 enabled 门控
BOOL KZWidgetHideGate(void) {
    return KZPrefBool(kKZKeyEnabled, YES)
        && KZModPrefBool(kMod, @"enabled", NO);
}

BOOL KZWidgetHideEnabled(void) {
    return KZWidgetHideGate() && !KZRecordingActive();
}

void KZWidgetHideInstall(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;
    KZWidgetHideBoot();
}

void KZWidgetHideTick(void) {
    // 组件隐藏由 hook 驱动，无需轮询
}

void KZWidgetHideReapply(void) {
    // 设置页改动后通过 com.minis.kzsa.WidgetHide.respring 通知各进程自行退出重载
}

void KZWidgetHideUninstall(void) {
    // 总开关关闭时 diwReloadPrefs() 读到 gate=NO，hook 内直接 %orig / 原行为
}

// KZPillHideGlue.mm —— 隐藏药丸黑底（模块五件套胶水）
//
// 业务代码：src/Vendor/DriftIsland/KZDriftIslandGlue.mm（整份 DriftIsland 3.2.90 Tweak.mm
//   逐字，仅去掉了原 __attribute__((constructor)) init()），出口 KZDrift_Ph* 见该文件末尾。
// 原版 3.1.70 起药丸黑底是「常量开启」(hideBlackPillOn=YES)，没有偏好开关；
// 这里模块的 enabled 开关（com.minis.kzsa.PillHide）由胶水自己门控。

#import "../../Common/KZTweakCommon.h"
#import "KZPillHideAPI.h"

extern "C" {
void KZDrift_BridgePrefs(const char *moduleName);
void KZDrift_PhInstall(void);
void KZDrift_PhTick(void);
void KZDrift_PhReapply(void);
void KZDrift_PhUninstall(void);
}

static NSString *const kMod = @"PillHide";

static BOOL kzphModuleOn(void) {
    return KZModPrefBool(kMod, @"enabled", NO);
}

BOOL KZPillHideEnabled(void) {
    return KZPrefBool(kKZKeyEnabled, YES) && kzphModuleOn();
}

void KZPillHideInstall(void) {
    if (!kzphModuleOn()) return;
    KZDrift_BridgePrefs("PillHide");
    KZDrift_PhInstall();
}

void KZPillHideTick(void) {
    if (!kzphModuleOn()) return;
    KZDrift_PhTick();
}

void KZPillHideReapply(void) {
    KZModPrefReload(kMod);
    if (!kzphModuleOn()) {
        KZDrift_PhUninstall();
        return;
    }
    KZDrift_BridgePrefs("PillHide");
    KZDrift_PhReapply();
}

void KZPillHideUninstall(void) {
    KZDrift_PhUninstall();
}

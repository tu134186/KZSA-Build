// KZColorIslandGlue.mm —— 彩色岛渐变（模块五件套胶水）
//
// 业务代码：src/Vendor/DriftIsland/KZDriftIslandGlue.mm（整份 DriftIsland 3.2.90 Tweak.mm
//   逐字，仅去掉了原 __attribute__((constructor)) init()），出口 KZDrift_Ci* 见该文件末尾。
// 本文件只做五件套：把模块设置页写的偏好（com.minis.kzsa.ColorIsland）搬到原码读的原域，
// 然后调原码的 Install / Tick / Reapply / Uninstall。

#import "../../Common/KZTweakCommon.h"
#import "KZColorIslandAPI.h"

extern "C" {
void KZDrift_BridgePrefs(const char *moduleName);
void KZDrift_CiInstall(void);
void KZDrift_CiTick(void);
void KZDrift_CiReapply(void);
void KZDrift_CiUninstall(void);
BOOL KZDrift_CiEnabled(void);
}

static NSString *const kMod = @"ColorIsland";

BOOL KZColorIslandEnabled(void) {
    return KZPrefBool(kKZKeyEnabled, YES) && KZDrift_CiEnabled();
}

void KZColorIslandInstall(void) {
    KZDrift_BridgePrefs("ColorIsland");
    KZDrift_CiInstall();
}

void KZColorIslandTick(void) {
    KZDrift_CiTick();
}

void KZColorIslandReapply(void) {
    KZModPrefReload(kMod);
    KZDrift_BridgePrefs("ColorIsland");
    KZDrift_CiReapply();
}

void KZColorIslandUninstall(void) {
    KZDrift_CiUninstall();
}

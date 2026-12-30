// KZIslandFxGlue.mm —— 边框与发光（模块五件套胶水）
//
// 业务代码：src/Vendor/DriftIsland/KZDriftIslandGlue.mm（整份 DriftIsland 3.2.90 Tweak.mm
//   逐字，仅去掉了原 __attribute__((constructor)) init()），出口 KZDrift_Fx* 见该文件末尾。
// 本文件只做五件套：把模块设置页写的偏好（com.minis.kzsa.IslandFx）搬到原码读的原域，
// 然后调原码的 Install / Reapply / Uninstall。

#import "../../Common/KZTweakCommon.h"
#import "KZIslandFxAPI.h"

extern "C" {
void KZDrift_BridgePrefs(const char *moduleName);
void KZDrift_FxInstall(void);
void KZDrift_FxReapply(void);
void KZDrift_FxUninstall(void);
BOOL KZDrift_FxEnabled(void);
}

static NSString *const kMod = @"IslandFx";

BOOL KZIslandFxEnabled(void) {
    return KZPrefBool(kKZKeyEnabled, YES) && KZModPrefBool(kMod, @"enabled", NO)
        && KZDrift_FxEnabled();
}

void KZIslandFxInstall(void) {
    KZDrift_BridgePrefs("IslandFx");
    KZDrift_FxInstall();
}

void KZIslandFxTick(void) {
    // 原码用 DIEnhTicker(CADisplayLink) 自己跑，不需要轮询
}

void KZIslandFxReapply(void) {
    KZModPrefReload(kMod);
    KZDrift_BridgePrefs("IslandFx");
    KZDrift_FxReapply();
}

void KZIslandFxUninstall(void) {
    KZDrift_FxUninstall();
}

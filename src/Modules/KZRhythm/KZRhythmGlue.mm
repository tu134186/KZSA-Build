// KZRhythmGlue.mm —— 律动与频谱（模块五件套胶水）
//
// 业务代码：src/Vendor/DriftIsland/KZDriftIslandGlue.mm（整份 DriftIsland 3.2.90 Tweak.mm
//   逐字，仅去掉了原 __attribute__((constructor)) init()），出口 KZDrift_Ry* 见该文件末尾。
// 偏好桥：模块域 com.minis.kzsa.Rhythm 的 enabled 对应原版总开关 AlbumEffectsOn
//   （KZDrift_BridgePrefs 里处理）；其余键名与原版一致，原样搬。

#import "../../Common/KZTweakCommon.h"
#import "KZRhythmAPI.h"

extern "C" {
void KZDrift_BridgePrefs(const char *moduleName);
void KZDrift_RyInstall(void);
void KZDrift_RyTick(void);
void KZDrift_RyReapply(void);
void KZDrift_RyUninstall(void);
BOOL KZDrift_RyEnabled(void);
}

static NSString *const kMod = @"Rhythm";

BOOL KZRhythmEnabled(void) {
    return KZPrefBool(kKZKeyEnabled, YES) && KZDrift_RyEnabled();
}

void KZRhythmInstall(void) {
    KZDrift_BridgePrefs("Rhythm");
    KZDrift_RyInstall();
}

void KZRhythmTick(void) {
    KZDrift_RyTick();
}

void KZRhythmReapply(void) {
    KZModPrefReload(kMod);
    KZDrift_BridgePrefs("Rhythm");
    KZDrift_RyReapply();
}

void KZRhythmUninstall(void) {
    KZDrift_RyUninstall();
}

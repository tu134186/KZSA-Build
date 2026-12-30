#import "KZExampleAPI.h"
#import "../../Common/KZTweakCommon.h"

// 薄适配层：独立偏好域 + 总开关门控 + 录屏态避让 + hook 幂等 + 独立视图 tag。
static NSString *const kMod = @"Example";
static BOOL gInstalled = NO;

BOOL KZExampleEnabled(void) {
    // 默认关闭；KZSA 总开关关闭时一律不工作；录屏态避让写轮眼/跳舞/193pt 拉长
    return KZPrefBool(kKZKeyEnabled, YES)
        && KZModPrefBool(kMod, @"enabled", NO)
        && !KZRecordingActive();
}

void KZExampleInstall(void) {
    if (gInstalled) return;   // 幂等：避免 MSHookMessageEx 重复叠加
    gInstalled = YES;
}

void KZExampleTick(void) {
    if (!KZExampleEnabled()) return;
    // 重活放模块自己的低频定时器或后台队列，不要塞进 0.12s / 0.02s 的 KZTick
}

void KZExampleReapply(void) {
    // 设置变更时原地刷新，不销毁视图
}

void KZExampleUninstall(void) {
    // 总开关关闭时摘除本模块视图、停定时器、释放缓存
    // 视图 tag 使用 KZ_MOD_TAG_BASE 起的独立值（本例 0x4B70）
}

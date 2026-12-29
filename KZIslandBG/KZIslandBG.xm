// KZIslandBG —— 灵动背景独立模块（DriftIsland 3.2.90 第 1 章）
// 本文件是模块里唯一的“手写”代码：只做 #import、偏好装入、6 个 install 的调用与心跳。
// 业务实现全部在 KZIslandBGCode.inc / KZIslandBGPrefs.inc / DIIslandBackground324.inc /
// DIBackgroundAnimation327.inc 里，逐字来自原作者 独白 的 Tweak.mm，未改一个字节。
//
// 独立性：本文件编译成 KZIslandBG.dylib，与主插件 KZSA.dylib 是两个互不相干的产物。
// 删掉 KZIslandBG.dylib / .plist 就等于整套灵动背景功能下线，主插件零影响。

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CMTime.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#include <mach-o/dyld.h>
#include <execinfo.h>
#include <string.h>
#include <stdlib.h>
#include <math.h>
#include <notify.h>
#include <fcntl.h>
#include <unistd.h>
#include <dispatch/dispatch.h>
#import <substrate.h>          /* MSHookMessageEx 来自原码，与主插件一样用动态查找 */
#import "particles/ParticleEffect.h"   /* 粒子背景：原作者 particles/ 目录，整目录原样拷入 */

// 原作者 Tweak.mm 里用到的日志函数、全局开关、颜色工具……全部随下面的逐字块一起进来。
// —— 自动生成的前置声明（非原码；只解决裁剪后"先用后定义"的顺序问题）
#include "KZIslandBGForward.inc"

// —— 逐字块：符号闭包裁剪自 Tweak.mm（每段带 // [Tweak.mm 行 a-b] 注释）
#include "KZIslandBGCode.inc"

// —— 逐字块：refreshPrefs 里只给第 1 章那几个全局赋值的原始行
//    （整段 refreshPrefs 会拖进通知/锁屏/音乐岛一共 11250 行，按规矩只抄需要的行）
// [Tweak.mm 行 693] 素材位（324）依赖的全局，逐字
static double animFPS = 50, animScale = 1, animOffsetX, animOffsetY;
// [Tweak.mm 行 694]
static NSString *animFolder;   // 选中的素材文件夹名(帧率素材目录下的子文件夹)

static void kzibgLoadPrefs(void) {
#include "KZIslandBGPrefs.inc"
}

// —— 素材位（岛背景/动画镜像）：原样整文件拷，DIIslandBackground324.inc 自己 include 了 327
#include "DIIslandBackground324.inc"

// ===== 模块入口（手写部分） =====

// 心跳：星门/彩色岛/素材位都是“按需重算”的，给一个 0.5s 的低频 tick 就够了。
// 边框与发光走自己的 DIEnhTicker(CADisplayLink)，这里不重复驱动。
static NSTimer *gKZIBGTimer;

static void kzibgTick(void) {
    // 星空背景：按偏好重新评估（内部有 lastOn 去抖，重复调用不会重复建图层）
    diStarGateApply();
    // 彩色岛：把所有已存在的容器重新上一遍色
    diColorIslandRefreshAll();
    // 素材位：内部自带 3 秒节流，负责发现新出现的 SBSystemApertureContainerView
    diDirectBackgroundTick324();
}

static void kzibgInstallNow(void) {
    kzibgLoadPrefs();

    // 1) 灵动岛边框 + 背部发光（hook SBSystemApertureContainerView）
    diEnhInstallHooks();
    // 2) 星空背景
    diStarGateApply();
    // 3) 彩色岛
    diColorIslandRefreshAll();
    // 4) 素材位
    diDirectBackgroundTick324();
}

__attribute__((constructor))
static void KZIslandBGInit(void) {
    @autoreleasepool {
        // SpringBoard 刚起来时 SBSystemApertureContainerView 可能还没注册，
        // 所以先 0.2s 后装一次，再在心跳里补装（所有 install 都有 static done 保护）。
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            kzibgInstallNow();
            if (!gKZIBGTimer) {
                __block NSTimer *timer = nil;
                timer = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
                    (void)t;
                    @autoreleasepool { kzibgTick(); }
                }];
                gKZIBGTimer = timer;
                [[NSRunLoop mainRunLoop] addTimer:gKZIBGTimer forMode:NSRunLoopCommonModes];
            }
        });

        // 用户在设置里改完开关 → killall SpringBoard 之外，也支持 CFPreferences 变更通知即时生效
        static int kzibgNotifyToken = 0;
        notify_register_dispatch("com.abgg332.driftisland.reload",
                                 &kzibgNotifyToken, dispatch_get_main_queue(),
                                 ^(int token) { (void)token; kzibgLoadPrefs(); kzibgTick(); });
    }
}

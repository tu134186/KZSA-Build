// KZColorIslandGlue.mm —— 彩色岛渐变（DriftIsland 3.2.90 逐字搬运）
//
// 业务代码全部在同目录的 KZColorIslandCode.inc（逐字块，每段前有 // [Tweak.mm 行 a-b] 标注，
// 来源：原作者 Tweak.mm 10291-10695 的彩色岛段 + 它依赖的星空/粒子/共享段）。
// 本文件只做三件事：
//   1. 提供原码需要的 kDomain（原代码使用原作者自己的偏好域，这里指到本模块的偏好域）
//   2. 模块五件套入口：Install / Tick / Reapply / Uninstall / Enabled

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#include <mach-o/dyld.h>
#include <execinfo.h>
#include <string.h>
#include <stdlib.h>
#include <math.h>
#import <notify.h>
#include <fcntl.h>
#include <unistd.h>
#import <substrate.h>
#import "particles/ParticleEffect.h"   /* 粒子背景：原作者 particles/ 目录，整目录原样拷入 */

#import "../../Common/KZTweakCommon.h"
#import "KZColorIslandAPI.h"

// —— 原码 kDomain：模块化后指向本模块的偏好域（KZModulePageController 也写这个域）
static NSString *const kDomain = @"com.minis.kzsa.ColorIsland";

// —— 自动生成的前置声明（非原码，只解决裁剪后"先用后定义"的顺序问题）
#include "KZColorIslandForward.inc"

// —— 逐字块：符号闭包裁剪自 Tweak.mm（逐段标注原行号）
#include "KZColorIslandCode.inc"

#pragma mark - 调色板三色 → 原源码字段（com.minis.kzsa.ColorIsland）

static NSString *const kMod = @"ColorIsland";

// 设置页现在用 3 个 DIFxColorCell（colorIslandColorA/B/C，写 #RRGGBB）；
// 逐字原码读的是单键 colorIslandColors（"B5CCFF,C6A8FF,FFC6DE"）。
// 这里把 3 个颜色拼回那个键，原码一字不用改。
static void kzciSyncColors(void) {
    NSString *a = KZModPrefStr(kMod, @"colorIslandColorA");
    NSString *b = KZModPrefStr(kMod, @"colorIslandColorB");
    NSString *c = KZModPrefStr(kMod, @"colorIslandColorC");
    if (!a.length && !b.length && !c.length) return;   // 用户没设过 → 原码走默认
    NSString *s = [NSString stringWithFormat:@"%@,%@,%@",
                   a.length ? a : @"#B5CCFF", b.length ? b : @"#C6A8FF", c.length ? c : @"#FFC6DE"];
    CFPreferencesSetAppValue(CFSTR("colorIslandColors"), (__bridge CFPropertyListRef)s,
                             CFSTR("com.minis.kzsa.ColorIsland"));
    CFPreferencesAppSynchronize(CFSTR("com.minis.kzsa.ColorIsland"));
}

#pragma mark - 模块五件套（胶水）

void KZColorIslandInstall(void) {
    kzciSyncColors();
    diStarHookInstall();          // 原码的 layoutSubviews hook（内部会调 diColorIslandApply）
    diColorIslandRefreshAll();
}

void KZColorIslandTick(void) {
    diColorIslandRefreshAll();
}

void KZColorIslandReapply(void) {
    kzciSyncColors();
    diColorIslandRefreshAll();
}

void KZColorIslandUninstall(void) {
    diColorIslandPurgeAll();
}

BOOL KZColorIslandEnabled(void) {
    return diCIPrefBool(CFSTR("colorIslandOn"), YES);
}

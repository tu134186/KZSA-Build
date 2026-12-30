// KZIslandFxGlue.mm —— 边框与发光（DriftIsland 3.2.90 逐字搬运）
//
// 业务代码全部在同目录的 KZIslandFxCode.inc（逐字块，每段前有 // [Tweak.mm 行 a-b] 标注，
// 来源：原作者 Tweak.mm 7113-8320 的 Enh 段与它依赖的共享段）。
// 本文件只做三件事：
//   1. 提供原码需要的 kDomain（原代码使用原作者自己的偏好域，这里指到本模块的偏好域）
//   2. 原码 refreshPrefs 里 diEnh* 的取值行（逐字）
//   3. 模块五件套入口：Install / Tick / Reapply / Uninstall / Enabled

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

#import "../../Common/KZTweakCommon.h"
#import "KZIslandFxAPI.h"

// —— 原码 kDomain：模块化后指向本模块的偏好域（KZModulePageController 也写这个域）
static NSString *const kDomain = @"com.minis.kzsa.IslandFx";

// —— 自动生成的前置声明（非原码，只解决裁剪后"先用后定义"的顺序问题）
#include "KZIslandFxForward.inc"

// —— 逐字块：符号闭包裁剪自 Tweak.mm（逐段标注原行号）
#include "KZIslandFxCode.inc"

// —— 原码 refreshPrefs 的 diEnh* 取值行（Tweak.mm 1306 / 1386-1405，逐字）
static void kzifxLoadPrefs(void) {
    enabled = pBool(@"enabled", NO);
    diEnhBorderOn = enabled && pBool(@"diEnhOn", NO);
    diEnhBorderFlowOn = pBool(@"diEnhBorderFlow", YES);
    diEnhBorderFlowStyle = (int)pInt(@"diEnhBorderFlowStyle", 0);
    if (diEnhBorderFlowStyle < 0) diEnhBorderFlowStyle = 0;
    if (diEnhBorderFlowStyle > 4) diEnhBorderFlowStyle = 4;
    diEnhShadowFlow = pBool(@"diEnhShadowFlow", NO);
    diEnhBorderGlobal = pBool(@"diEnhBorderGlobal", YES);
    diEnhBorderW = pDouble(@"diEnhBorderW", 2.0);
    if (diEnhBorderW < 0) diEnhBorderW = 0; if (diEnhBorderW > 8) diEnhBorderW = 8;
    diEnhColorA = diColorFromHex(pString(@"DIEnhColorA")) ?: [UIColor colorWithRed:0.65 green:0.30 blue:1.00 alpha:1.0];
    diEnhColorB = diColorFromHex(pString(@"DIEnhColorB")) ?: [UIColor colorWithRed:0.65 green:0.30 blue:1.00 alpha:1.0];
    diEnhShadowOn = enabled && pBool(@"diEnhShadowOn", NO);
    diEnhShadowAngle = pDouble(@"diEnhShadowAngle", 90.0);
    if (diEnhShadowAngle < 0) diEnhShadowAngle = 0; if (diEnhShadowAngle > 360) diEnhShadowAngle = 360;
    diEnhShadowDist = pDouble(@"diEnhShadowDist", 12.0);
    if (diEnhShadowDist < 0) diEnhShadowDist = 0; if (diEnhShadowDist > 40) diEnhShadowDist = 40;
    diEnhShadowPower = pDouble(@"diEnhShadowPower", 70.0);
    if (diEnhShadowPower < 0) diEnhShadowPower = 0; if (diEnhShadowPower >100) diEnhShadowPower = 100;
    diEnhShadowBreath = pBool(@"diEnhShadowBreath", NO);
    diEnhShadowColor = diColorFromHex(pString(@"diEnhShadowHex")) ?: [UIColor colorWithRed:0.55 green:0.30 blue:1.00 alpha:1.0];
}

#pragma mark - 模块五件套（胶水）

void KZIslandFxInstall(void) {
    kzifxLoadPrefs();
    diEnhInstallHooks();
}

void KZIslandFxTick(void) {
    // 原码用 DIEnhTicker(CADisplayLink) 自己跑，不需要轮询
}

void KZIslandFxReapply(void) {
    kzifxLoadPrefs();
    diEnhReapplyAll();
}

void KZIslandFxUninstall(void) {
    diEnhBorderOn = NO;
    diEnhShadowOn = NO;
    diEnhReapplyAll();
}

BOOL KZIslandFxEnabled(void) {
    return diEnhBorderOn || diEnhShadowOn;
}

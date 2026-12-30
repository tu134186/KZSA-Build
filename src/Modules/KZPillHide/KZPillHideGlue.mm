// KZPillHideGlue.mm —— 隐藏药丸黑底（逐字块 + 胶水）
//
// 业务代码：同目录 KZPillHideCode.inc —— 逐字块，每段标注 Tweak.mm 原行号（DriftIsland 3.2.90）。
// 本文件只做：kDomain（原码读它）+ 五件套入口。

#import "../../Common/KZTweakCommon.h"
#import "KZPillHideAPI.h"

// 原码 Tweak.mm 开头的系统头（逐字，保证原码里的类型都能找到）
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <MediaPlayer/MediaPlayer.h>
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
#import <substrate.h>
#import <os/log.h>
#include <dispatch/dispatch.h>
#include <vector>
#include "DIVersion.h"

// 原码 kDomain：模块化后指向本模块的偏好域（设置页读写的同一处）
static NSString *const kDomain = @"com.minis.kzsa.PillHide";

#include "KZPillHideForward.inc"

// 原码在这里会顺带确保「锁屏波形背景」(diW17BgEnsure, 在 DIWave17Bg.inc) —— 那是别的模块的东西，
// 本模块不带入，补一个空实现让原码原样编译（调用点一字不改）。
static void diW17BgEnsure(void) { }

#include "KZPillHideCode.inc"

// 模块开关（com.minis.kzsa.PillHide 的 enabled）—— 原版 3.1.70 起 hideBlackPillOn 是常量 YES，
// 所以门控放在胶水这一层：关了就不装 hook / 直接恢复。
static BOOL kzphOn(void) {
    return KZPrefBool(kKZKeyEnabled, YES) && KZModPrefBool(@"PillHide", @"enabled", NO);
}

void KZPillHideInstall(void) {
    if (!kzphOn()) return;
    diGainInstallHook();
    gDIGainScanForce = YES;
    diGainScanAperture();
    diGainTriggerVisible();
}

void KZPillHideTick(void) {
    if (!kzphOn()) return;
    static CFAbsoluteTime last;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (last > 0 && now - last < 10.0) return;   // 原版 refreshPrefs 里是 15s 补扫一次
    last = now;
    diGainScanAperture();
}

void KZPillHideReapply(void) {
    KZModPrefReload(@"PillHide");
    if (!kzphOn()) { diGainRestoreAll(); return; }
    diGainInstallHook();
    gDIGainScanForce = YES;
    diGainScanAperture();
}

void KZPillHideUninstall(void) {
    diGainRestoreAll();
}

BOOL KZPillHideEnabled(void) {
    return kzphOn();
}

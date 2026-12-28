//
//  KZStripGlue.mm
//  「桌面歌词」模块的编译单元：只做两件事
//    1. include 原码摘录 DIDesktopLyric373.inc（DriftIsland 3.2.90 DIPlayerEntry.mm 的歌词链路）
//    2. 对外暴露一个 C 入口 KZStripAttach()，供歌词粒子模块在 MediaRemoteUI 里调
//
//  要整体移除：删掉 src/Vendor/DesktopLyric/ 整个目录 + Makefile 里那一行，
//  歌词粒子就会回到「扫岛上文字」的原始行为。
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <dlfcn.h>

#include "DIDesktopLyric373.inc"

extern "C" void KZStripAttach(UIView *host) {
    @try { diLyricStripAttach(host); } @catch (__unused NSException *e) {}
}

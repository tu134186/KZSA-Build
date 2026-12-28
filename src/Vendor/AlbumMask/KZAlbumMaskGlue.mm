//  KZAlbumMaskGlue.mm
//  专辑遮罩 + 岛旋转 + 波形颜色 的编译单元。
//  顺序：先把配套原码 include 进来（旋转/波形/遮罩素材），再 include Tweak.mm 里遮罩主体那 891 行。
//  这里只补原码依赖、但定义在 Tweak.mm 其它地方的外部符号。
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <substrate.h>
#import <dlfcn.h>

#define RLog(fmt, ...) do { } while (0)
#define DLog(fmt, ...) do { } while (0)
static NSString *const kMaterialDir = @"/var/mobile/灵动岛";
static void diMruFileLog(NSString *line) { }
static void diMruPostPayload(NSString *tag, NSString *payload) { }
static void diMruReport(NSString *tag, NSString *detail) { }
static BOOL diMruPrefOn(void) { return YES; }
static NSString *diMruSelfDir(void) {
    static NSString *d; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *c = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
        if (c.length) d = [c stringByAppendingPathComponent:@"com.abgg332.driftisland"];
    });
    return d;
}
static NSString *diMruCacheDir(void) { return diMruSelfDir(); }

/* ---- 配套原码 ---- */
#include "KZSpinDeps.inc"
#include "DISpinPlayback352.inc"
#include "DISpinIsland355.inc"
#include "DIWave17Bg.inc"
#include "DIAlbumMask.mm"

/* ---- 遮罩主体（原码 891 行，未删改） ---- */
#include "DIAlbumMaskTweak.inc"

/* 安装入口：原码 diActivityInstall 里跟遮罩有关的那几步（锁屏/文字不在此模块） */
extern "C" void KZAlbumMaskInstall(UIView *host) {
    @try { diActivityInstall(); } @catch (__unused NSException *e) {}
}

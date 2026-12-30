#ifndef KZTWEAK_COMMON_H
#define KZTWEAK_COMMON_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <substrate.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdarg.h>
#import <dlfcn.h>
#import <math.h>

// 运行期公共模块（Common）：宏、偏好读取（含 0.5s 快照缓存）、日志、诊断计数、录屏状态、窗口枚举。
// 依赖方向：Common ← Eye ← Dance ← Core（Core/Tweak.xm 只负责 hook、tick 和 %ctor）。

#define KZ_DOMAIN "com.minis.kzprobe"
#define KZ_PREF_DOMAIN "com.minis.kzsa"
#define KZ_NOTIFY "com.minis.kzsa.changed"
#define KZ_EYE_TAG 0x4B5A
#define KZ_DANCE_TAG 0x4B5D
#define KZ_BG_TAG 0x4B60
#define KZ_VER "2.9.18"
#define KZ_EYE_BUILTIN @"鼬"

extern NSString *const kKZKeyEnabled;
extern NSString *const kKZKeyHideDot;
extern NSString *const kKZKeyBreathe;
extern NSString *const kKZKeyBreatheDur;
extern NSString *const kKZKeyBreatheMin;
extern NSString *const kKZKeyScale;
extern NSString *const kKZKeyOffX;
extern NSString *const kKZKeyOffY;
extern NSString *const kKZKeyDuration;
extern NSString *const kKZKeyEyeRoot;
extern NSString *const kKZKeyEyeSet;
extern NSString *const kKZKeyDanceRoot;
extern NSString *const kKZKeyDanceSet;
extern NSString *const kKZKeyDanceSpeed;
extern NSString *const kKZKeyDanceOn;
extern NSString *const kKZKeyStretchOn;
extern NSString *const kKZKeyReverseSpin;
extern NSString *const kKZKeyDanceScale;
extern NSString *const kKZKeyDanceOffX;
extern NSString *const kKZKeyDanceOffY;
extern NSString *const kKZKeyDiagMode;

// 偏好
double KZPrefNum(NSString *key, double dflt);
BOOL KZPrefBool(NSString *key, BOOL dflt);
NSString *KZPrefStr(NSString *key);
void KZPrefCacheClear(void);
BOOL KZDiagOn(void);

// 日志 / 诊断
void PLog(NSString *fmt, ...);
void KZOnce(NSString *key, NSString *msg);
void KZOnceReset(void);
void KZCaught(NSString *where, id e);

// 2.0.26.8：逐帧日志缓冲（原来在 Dance 模块，挪到 Common，Eye/Dance/Core 都能写）
void KZCVLog(NSString *line);
void KZCVLogFlush(BOOL force);
extern NSInteger gKZCaughtCount;
extern NSString *gKZLastCaught;

// 录屏状态
BOOL KZCaptured(void);
BOOL KZRecorderRecording(void);
BOOL KZRecordingActive(void);
BOOL KZEyeAllowed(void);
BOOL KZRecordingPaused(void);
void KZSetActiveSince(double t);
double KZActiveElapsed(void);
double KZEyeGate(void);

// 窗口工具
NSArray<UIWindow *> *KZAllWindows(void);

#pragma mark - 模块公共能力（P0：独立偏好域 / 素材目录 / 视图 tag）

// 视图 tag 从 0x4B70 起递增，避开 KZ_EYE_TAG / KZ_DANCE_TAG / KZ_BG_TAG
#define KZ_MOD_TAG_BASE 0x4B70
#define KZ_MOD_ASSETS_ROOT "/var/mobile/DynamicIsland"

// 每个模块用独立偏好域 com.minis.kzsa.<module>，不污染主域，也不沿用漂流岛键名
NSString *KZModDomain(NSString *name);
NSString *KZModNotifyName(NSString *name);
NSString *KZModAssetsDir(NSString *name);
id KZModPrefRaw(NSString *name, NSString *key);
BOOL KZModPrefBool(NSString *name, NSString *key, BOOL dflt);
double KZModPrefNum(NSString *name, NSString *key, double dflt);
NSString *KZModPrefStr(NSString *name, NSString *key);
void KZModPrefSet(NSString *name, NSString *key, id value);
void KZModPrefReload(NSString *name);
void KZModPost(NSString *name);

#endif

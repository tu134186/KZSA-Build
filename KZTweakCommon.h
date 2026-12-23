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

// KZSA 运行期（SpringBoard）公共声明：Tweak.xm（入口/偏好/状态/hook/保活）
// 与 KZEye.xm（写轮眼/扫描注入）、KZDance.xm（跳舞/容器）共用。

#define KZ_DOMAIN "com.minis.kzprobe"
#define KZ_PREF_DOMAIN "com.minis.kzsa"
#define KZ_NOTIFY "com.minis.kzsa.changed"
#define KZ_EYE_TAG 0x4B5A
#define KZ_DANCE_TAG 0x4B5D
#define KZ_VER "2.0.23"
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

id KZPrefRaw(NSString *key);
double KZPrefNum(NSString *key, double dflt);
BOOL KZPrefBool(NSString *key, BOOL dflt);
NSString *KZPrefStr(NSString *key);

void KZOnce(NSString *key, NSString *msg);
void KZCaught(NSString *where, id e);
extern NSInteger gKZCaughtCount;
extern NSString *gKZLastCaught;

BOOL KZEyeAllowed(void);
extern double gActiveSince;
void KZInvalidateEyeMaterial(void);
NSString *KZEyeSelName(void);
CGFloat KZEyeSide(void);
void KZRestoreHiddenContent(void);
NSArray<UIWindow *> *KZAllWindows(void);
BOOL KZIsRecording(id elem);
NSInteger KZScanAccessories(void);
void KZRescanInject(void);
void KZInjectInto(UIView *host, NSString *slot);
extern NSHashTable *gHosts;
extern NSHashTable *gLeadingPills;

void KZInvalidateDanceFrames(void);
void KZStartDanceLink(void);
void KZStopDanceLink(void);
void KZRemoveAllDance(void);
void KZCVLog(NSString *line);
void KZCVLogFlush(BOOL force);
void KZDanceTickSync(void);
extern void (*origCVSetFrame)(id, SEL, CGRect);
void kzCVSetFrame(id self, SEL _cmd, CGRect r);

#endif

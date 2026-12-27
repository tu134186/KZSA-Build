#ifndef KZ_DI_COMPAT_H
#define KZ_DI_COMPAT_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>

// ============================================================================
// 漂流岛 DriftIsland 视频背景子系统 —— 适配层（声明）
//
// 被搬运的代码：`DIVideo.mm`（1018 行，逐字照抄，未改一字）
//   来源：abgg332/driftisland-pub  作者 独白  v3.2.90
//   对应原文件 Tweak.mm 的 10 个代码块（文件内有逐块行号标注）
//
// 本文件只做两件事：
//   1) 声明被搬运代码用到、但属于漂流岛「其它子系统」的全局变量 / 函数
//   2) 由 DICompat.mm 给出实现（与漂流岛无关的功能一律返回「否 / 关」，不参与判定）
//
// 这样搬运过来的代码可以原封不动地编译运行，行为与漂流岛的视频层一致。
// ============================================================================

// 漂流岛代码里用的日志宏（原本写在它自己的 Tweak.mm 顶部）
#import "../Common/KZTweakCommon.h"
#define DLog(fmt, ...) do { if (KZDiagOn()) { NSString *_m = [NSString stringWithFormat:fmt, ##__VA_ARGS__]; KZCVLog(_m); } } while (0)
#define RLog(fmt, ...) do { if (KZDiagOn()) { NSString *_m = [NSString stringWithFormat:fmt, ##__VA_ARGS__]; KZCVLog(_m); } } while (0)

#pragma mark - 全局状态（漂流岛原变量名，保持同名以便代码零改动）

extern BOOL enabled;            // 总开关（由 KZSA 的 KZTick 每 0.12 秒同步）
extern BOOL hideNoMusic;        // 无音乐时隐藏（KZSA 无此开关，固定 NO）
extern BOOL notifyBgOff;        // 通知岛不铺背景（固定 YES = 通知岛保持原生）
extern BOOL recOn;              // 录屏岛素材（KZSA 不用，固定 NO）
extern BOOL mrQueryOK;          // MediaRemote 可用（固定 NO）
extern BOOL musicPlaying;       // 正在播放（固定 NO）
extern BOOL gLocked;            // 锁屏（固定 NO）
extern BOOL gScreenOff328;      // 息屏（固定 NO）
extern NSInteger recIdx;        // 录屏素材序号
extern double recScale;         // 录屏素材缩放
extern double animFPS;          // 帧率素材速度（KZSA 不用，固定 50）
extern double animScale;        // 素材缩放（沿用 KZSA 的设置）
extern double animOffsetX;      // 素材水平偏移
extern double animOffsetY;      // 素材垂直偏移
extern CGFloat gThinMaxW;       // 音量条识别用
extern CFAbsoluteTime gVolumeUntil;  // 音量让位截止时间
extern NSString *kMaterialDir;  // 素材目录
extern NSHashTable *hostTable;  // 岛容器弱表
extern __weak UIView *gMiniHost; // 小岛宿主

// 关联对象用的 key（漂流岛原样：char 变量取地址当 key）
extern char kCapIsNotif, kHostIsNotif, kHostSeenT, kVolOnce;
extern char kWinVideoSmall, kWinVideoExpand, kWinVideoRec, kWinVideoSpec;
extern char diEdgeIsland;

#pragma mark - 漂流岛其它子系统的函数（这里给等价/关闭实现）

void diApplyEdgeGlow(UIView *island);
void diEdgeGeometry(UIView *edge, UIView *island);
void diSyncEdgeGlowAll(void);
void diPublishIslandState(CGSize hostSize, BOOL mini, BOOL expand);
void diProbePortals(UIView *host, const char *tag);
void diRefreshContour(void);
void diStylePlatter(UIView *platter);
void diUnstylePlatter(UIView *platter);
UIView *diFindPlatter(UIView *v);
UIImageView *diFindAlbumCoverView(UIView *host, CGRect *outFrame);
UIView *diFindAlbumSquareNear(UIView *host, CGRect coverRect, CGRect *outRect);
BOOL diHostLooksLikeNotification(UIView *host, BOOL *outUnknown);
BOOL diInLockScreen(UIView *v);
BOOL diIsScreenRecording(void);
BOOL diRecordEyeXOwnsIndicator363(void);
BOOL diRightSatelliteAncestor335(UIView *view);
BOOL diIsIOS17Up(void);
BOOL diDirectBackgroundAvailable324(void);
BOOL diContainerVisiblyShown(UIView *v);
BOOL diIsNowPlayingHost(UIView *host);

extern NSInteger expandIdx, smallIdx;
extern BOOL expandOn, smallOn;
NSArray<NSString *> *cachedMaterials(void);
NSArray<NSString *> *cachedRecMaterials(void);
void DIInvalidateMaterials(void);

#pragma mark - KZSA 侧入口

void DIVendorSetEnabled(BOOL on);          // KZTick 调用，同步总开关
void DIVendorSync(void);                   // KZTick 调用，驱动视频层
void DIVendorRemoveAll(void);              // 关闭/录屏结束时清层

#endif

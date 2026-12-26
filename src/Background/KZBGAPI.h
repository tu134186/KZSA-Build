#ifndef KZBG_API_H
#define KZBG_API_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// 岛背景模块（2.7.x，基于 2.0.26.11 干净基线）：
// 把灵动岛里那块黑的地方换成自己选的 GIF / MP4。
//
// 【借鉴声明】本模块的做法照「漂流岛 DriftIsland」v3.2.90（作者 独白，
//   GitHub: abgg332/driftisland-pub）：素材层垫到岛容器最底层、每个岛容器各挂
//   自己的素材层并用 CADisplayLink 逐帧贴合 presentationLayer、摘除 _SBGainMapView、
//   音频会话只设 Ambient+MixWithOthers 不 setActive。源码里已写明出处。
// 2.7.1：藏 _SBGainMapView；分开的小岛也铺；音乐岛/大卡也铺
// 2.7.5：改成「每宿主一个层 + 自带 displaylink」（照 DriftIsland），修卡顿

void KZBGInvalidate(void);                          // 设置改了：下次同步重新读路径/偏好
void KZBGRemoveAll(void);                           // 录屏结束/总开关关：摘层、停播放器
void KZContainerBGSync(UIView *cont, CGSize modelSize);
void KZBGDiag(NSString *line);
/* 2.7.1：任意「岛」宿主（音乐岛 / 小圆岛 / 长条 / 大卡）都试一下铺背景。
 * hostW/H = 该宿主 bounds；kind = 0 录屏岛(193) 1 音乐岛 2 小圆岛 3 长条 4 大卡 */
void KZBGSyncAll(NSInteger mode);
void KZBGInstallGainHook(void);

#endif

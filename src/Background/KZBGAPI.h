#ifndef KZBG_API_H
#define KZBG_API_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// 岛背景模块（2.7.x，基于 2.0.26.11 干净基线）：
// 把灵动岛里那块黑的地方换成自己选的 GIF / MP4（照 DriftIsland 的做法：垫在容器最底层）。
// 2.7.1：① 藏掉 _SBGainMapView（系统那层黑色增益图，才是中间发黑的元凶）
//        ② 分开的小岛（圆的 + 长条）也铺背景
//        ③ 播放音乐时的岛 + 长按后的大卡也铺

void KZBGInvalidate(void);                          // 设置改了：下次同步重新读路径/偏好
void KZBGRemoveAll(void);                           // 录屏结束/总开关关：摘层、停播放器
void KZContainerBGSync(UIView *cont, CGSize modelSize);
void KZBGDiag(NSString *line);
/* 2.7.1：任意「岛」宿主（音乐岛 / 小圆岛 / 长条 / 大卡）都试一下铺背景。
 * hostW/H = 该宿主 bounds；kind = 0 录屏岛(193) 1 音乐岛 2 小圆岛 3 长条 4 大卡 */
void KZBGSyncAll(NSInteger mode);
void KZBGInstallGainHook(void);

#endif

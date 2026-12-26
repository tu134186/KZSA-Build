#ifndef KZBG_API_H
#define KZBG_API_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// 岛背景模块（2.7.0 新加，基于 2.0.26.11 干净基线）：
// 录屏时灵动岛中间那块黑的地方 → 铺自己选的 GIF / MP4。
// 做法照 DriftIsland（漂流岛）：把素材层插到岛容器最底层（insertSubview:atIndex:0），
// 不隐藏、不覆盖系统内容（图标/文字照常画在上面）。

void KZBGInvalidate(void);                          // 设置改了：下次同步重新读路径/偏好
void KZBGRemoveAll(void);                           // 录屏结束/总开关关：摘层、停播放器
void KZContainerBGSync(UIView *cont, CGSize modelSize);
void KZBGDiag(NSString *line);

#endif

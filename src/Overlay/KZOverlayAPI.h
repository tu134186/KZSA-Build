#ifndef KZOVERLAY_API_H
#define KZOVERLAY_API_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// 2.4.0 覆盖模式（overlayMode）：照 DynamicIslandDance-Build 的做法——透明覆盖窗口只画素材（写轮眼精灵贴红点、
//   跳舞精灵贴音乐胶囊），不画假岛、不改 frame、不 hidden 容器。

void KZOverlayTick(void);
void KZOverlayTeardown(void);

#endif

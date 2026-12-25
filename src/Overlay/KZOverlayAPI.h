#ifndef KZOVERLAY_API_H
#define KZOVERLAY_API_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// 2.3.0 覆盖模式（overlayMode）：不碰系统容器，自建全屏透明覆盖窗口画
//   黑色圆角条（把分离的系统胶囊盖成一条）+ 左写轮眼 + 右跳舞素材。

void KZOverlayTick(void);
void KZOverlayTeardown(void);

#endif

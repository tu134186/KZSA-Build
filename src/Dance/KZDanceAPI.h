#ifndef KZDANCE_API_H
#define KZDANCE_API_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// Dance 模块对外接口（跳舞帧缓存 / 容器摆位 / cvlog / setFrame hook）。

void KZInvalidateDanceFrames(void);
// 2.9.11：只有素材变了才重读（调大小/位置/速度走这个）；录屏开始时提前在后台备帧
void KZInvalidateDanceFramesIfMaterialChanged(void);
void KZDancePreload(void);
void KZReleaseDanceFrames(void);
void KZStartDanceLink(void);
void KZStopDanceLink(void);
void KZRemoveAllDance(void);
void KZDanceTickSync(void);

extern void (*origCVSetFrame)(id, SEL, CGRect);
void kzCVSetFrame(id self, SEL _cmd, CGRect r);

#endif

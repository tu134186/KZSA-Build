#ifndef KZEYE_API_H
#define KZEYE_API_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// Eye 模块对外接口（写轮眼素材 / 扫描注入 / 清理）。只暴露 Core 与 Dance 需要的部分。

void KZInvalidateEyeMaterial(void);
NSString *KZEyeSelName(void);
CGFloat KZEyeSide(void);
void KZRestoreHiddenContent(void);
BOOL KZIsRecording(id elem);
void KZRescanInject(void);
void KZInjectInto(UIView *host, NSString *slot);

NSInteger KZEyeTrackedCount(void);
void KZEyeRelayoutAll(NSString *slot, BOOL onlyInWindow);
void KZEyeClearTracked(void);
void KZEyeResetPills(void);
void KZEyeRemoveAll(void);
void KZRandomizeEyeIfNeeded(void);
void KZClearRandomEye(void);
BOOL KZEyeMusicOn(void);
BOOL KZEyeElementActive(id elem);
BOOL KZIsNowPlaying(id elem);

#endif

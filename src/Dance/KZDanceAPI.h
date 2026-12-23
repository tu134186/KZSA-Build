#ifndef KZDANCE_API_H
#define KZDANCE_API_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// Dance 模块对外接口（跳舞帧缓存 / 容器摆位 / cvlog / setFrame hook）。

void KZInvalidateDanceFrames(void);
void KZReleaseDanceFrames(void);
void KZRandomizeDanceIfNeeded(void);
void KZClearRandomDance(void);
void KZStartDanceLink(void);
void KZStopDanceLink(void);
void KZRemoveAllDance(void);
void KZCVLog(NSString *line);
void KZCVLogFlush(BOOL force);
void KZDanceTickSync(void);

extern void (*origCVSetFrame)(id, SEL, CGRect);
void kzCVSetFrame(id self, SEL _cmd, CGRect r);

#endif

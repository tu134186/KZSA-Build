#ifndef KZMID_API_H
#define KZMID_API_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// 2.5.0 中间动画（mid）：录屏加长后的岛中间那块空地方，放 GIF 或视频（在 2.0.26.11 基础上新增的独立模块）。

void KZMidSync(UIView *cont, CGSize modelSize);   // 每帧（setFrame / displaylink）调用
void KZMidRemoveAll(void);                        // 录屏结束 / 关闭开关：清掉所有中间视图
void KZMidInvalidate(void);                       // 设置改了：下次重读素材

#endif

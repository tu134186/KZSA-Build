#ifndef KZ_EXAMPLE_API_H
#define KZ_EXAMPLE_API_H

#import <Foundation/Foundation.h>

// 模块模板：所有新增模块必须提供同样的五件套，Core 只通过本头访问。
void KZExampleInstall(void);
void KZExampleTick(void);
void KZExampleReapply(void);
void KZExampleUninstall(void);
BOOL KZExampleEnabled(void);

#endif

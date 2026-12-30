#ifndef KZ_MODULE_REGISTRY_H
#define KZ_MODULE_REGISTRY_H

#import <Foundation/Foundation.h>

// P0 模块化骨架：Core 只认这张表，增删模块不改 Core 业务代码。
// 每个模块必须提供 KZ<Name>API.h 中的五件套函数。
typedef struct {
    const char *name;
    void (*install)(void);
    void (*tick)(void);
    void (*reapply)(void);
    void (*uninstall)(void);
    BOOL (*enabled)(void);
} KZModule;

void KZModulesInstall(void);
void KZModulesTick(void);
void KZModulesReapply(void);
void KZModulesUninstall(void);

#endif

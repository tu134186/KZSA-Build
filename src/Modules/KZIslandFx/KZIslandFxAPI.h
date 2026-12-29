#ifndef KZ_ISLAND_FX_API_H
#define KZ_ISLAND_FX_API_H

#import <Foundation/Foundation.h>

void KZIslandFxInstall(void);
void KZIslandFxTick(void);
void KZIslandFxReapply(void);
void KZIslandFxUninstall(void);
BOOL KZIslandFxEnabled(void);

#endif

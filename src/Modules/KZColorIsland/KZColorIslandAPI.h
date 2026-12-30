#ifndef KZ_COLOR_ISLAND_API_H
#define KZ_COLOR_ISLAND_API_H

#import <Foundation/Foundation.h>

void KZColorIslandInstall(void);
void KZColorIslandTick(void);
void KZColorIslandReapply(void);
void KZColorIslandUninstall(void);
BOOL KZColorIslandEnabled(void);

#endif

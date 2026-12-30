#ifndef KZ_RHYTHM_API_H
#define KZ_RHYTHM_API_H

#import <Foundation/Foundation.h>

void KZRhythmInstall(void);
void KZRhythmTick(void);
void KZRhythmReapply(void);
void KZRhythmUninstall(void);
BOOL KZRhythmEnabled(void);

#endif

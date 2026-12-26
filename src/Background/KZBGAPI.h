#ifndef KZBG_API_H
#define KZBG_API_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// KZSA 2.7.5 island background API.
// Background surfaces are owned independently by each top-level island host.
// Video playback/geometry architecture is ported from DriftIsland 3.1.24/3.1.27.
// GIF decoding is KZSA's ImageIO adapter and is not part of the upstream video module.
void KZBGInvalidate(void);
void KZBGRemoveAll(void);
void KZContainerBGSync(UIView *cont, CGSize modelSize);
void KZBGDiag(NSString *line);
void KZBGSyncAll(NSInteger mode);
void KZBGInstallGainHook(void); // hook _SBGainMapView layoutSubviews so the HDR gain map does not cover the background

#endif

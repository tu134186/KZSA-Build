#pragma once
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSArray<UIColor *> *MRWRThemeColors(void);
FOUNDATION_EXPORT UIColor *MRWRThemeAccent(void);
FOUNDATION_EXPORT UIColor *MRWRThemePageColor(UITraitCollection *traits);
FOUNDATION_EXPORT UIColor *MRWRThemeCellColor(UITraitCollection *traits);

@interface MRWRGradientHeader : UIView
- (instancetype)initWithTitle:(NSString *)title subtitle:(NSString *)subtitle;
@end

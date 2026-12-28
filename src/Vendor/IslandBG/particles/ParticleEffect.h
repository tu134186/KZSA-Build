#pragma once
#import <QuartzCore/QuartzCore.h>

// Use on the main thread. Retain the effect while its animation is visible.
@interface ParticleEffect : NSObject
@property(nonatomic,strong,readonly) CALayer *canvas;
- (instancetype)initWithStyle:(NSString *)style size:(CGSize)points;
- (void)stop;
@end

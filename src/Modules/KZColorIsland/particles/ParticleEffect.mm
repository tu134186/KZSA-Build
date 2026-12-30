#import "ParticleEffect.h"
#import <UIKit/UIKit.h>
#import <stdlib.h>
#import <string.h>
#import "MRWRParticleTexture.h"

static id MRWRParticleBitmap(NSData *data,int w,int h) {
    CGDataProviderRef provider=CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
    if (!provider) return nil;
    CGColorSpaceRef rgb=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGImageRef image=rgb ? CGImageCreate(w,h,8,32,w*4,rgb,kCGImageAlphaPremultipliedLast |
        kCGBitmapByteOrder32Big,provider,NULL,true,kCGRenderingIntentDefault) : NULL;
    if (rgb) CGColorSpaceRelease(rgb);
    CGDataProviderRelease(provider);
    return CFBridgingRelease(image);
}
// Only these tiny generated textures are shared between expanded sessions.
static id MRWRParticleSprite(int sprite) {
    static id images[MRWRSpriteCount];
    if (sprite<0 || sprite>=MRWRSpriteCount) return nil;
    if (images[sprite]) return images[sprite];
    int w=MRWRSpriteWidth(sprite),h=MRWRSpriteHeight(sprite);
    NSMutableData *data=[NSMutableData dataWithLength:(NSUInteger)(w*h*4)];
    if (!data.mutableBytes) return nil;
    MRWRMakeSprite(sprite,(uint8_t *)data.mutableBytes);
    images[sprite]=MRWRParticleBitmap(data,w,h);
    return images[sprite];
}

#import "MRWRSkyLayers.h"

// Surface dust creates depth, while the second emitter radiates from the
// vanishing point. All cells have bounded lifetimes and finite birth rates.
static void MRWRAddParticleDust(CALayer *host,BOOL radial,double density,double size) {
    id image=MRWRParticleSprite(MRWRDust);
    if (!image) return;
    CAEmitterLayer *emitter=[CAEmitterLayer layer];
    emitter.name=radial ? @"MRWRRadialDust" : @"MRWRDistantDust";
    emitter.frame=host.bounds;
    emitter.seed=arc4random();
    emitter.renderMode=kCAEmitterLayerAdditive;
    emitter.emitterShape=radial ? kCAEmitterLayerPoint : kCAEmitterLayerRectangle;
    emitter.emitterMode=radial ? kCAEmitterLayerPoints : kCAEmitterLayerSurface;
    emitter.emitterPosition=CGPointMake(CGRectGetMidX(host.bounds),CGRectGetMidY(host.bounds));
    emitter.emitterSize=radial ? CGSizeZero : host.bounds.size;
    CAEmitterCell *cell=[CAEmitterCell emitterCell];
    cell.contents=image;
    cell.contentsScale=3.;
    cell.lifetime=radial ? 3.3f : 4.f;
    cell.birthRate=(float)((radial ? 20. : 30.)*density);
    cell.emissionRange=2.*M_PI;
    cell.velocity=radial ? CGRectGetWidth(host.bounds)*.138 : 1.;
    cell.velocityRange=cell.velocity*.58;
    cell.scale=(radial ? .24 : .55)*size;
    cell.scaleRange=cell.scale*.50;
    cell.scaleSpeed=radial ? .36*size : 0;
    cell.color=[UIColor colorWithRed:.84 green:.82 blue:1. alpha:radial ? .90 : .61].CGColor;
    cell.redRange=radial ? .65 : .32;
    cell.greenRange=radial ? .68 : .20;
    cell.blueRange=.45;
    cell.alphaSpeed=radial ? -.14f : -.15f;
    cell.alphaRange=.17f;
    emitter.emitterCells=@[cell];
    emitter.beginTime=[host convertTime:CACurrentMediaTime() fromLayer:nil]-cell.lifetime;
    [host addSublayer:emitter];
}


@interface MRWRParticleSlot : NSObject <CAAnimationDelegate>
@property(nonatomic,weak) ParticleEffect *owner;
@property(nonatomic,weak) CALayer *sprite;
@property(nonatomic) MRWRParticleKind kind;
@end

@interface ParticleEffect ()
@property(nonatomic,strong,readwrite) CALayer *canvas;
@property(nonatomic,strong) NSMutableArray<MRWRParticleSlot *> *slots;
@property(nonatomic,copy) NSString *style;
@property(nonatomic) BOOL running;
@property(nonatomic) double size, density;
@property(nonatomic) uint32_t seed;
- (void)birth:(MRWRParticleSlot *)slot initial:(BOOL)initial;
@end
@implementation MRWRParticleSlot
- (void)animationDidStop:(__unused CAAnimation *)animation finished:(BOOL)finished {
    if (!finished) return;
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(),^{ [self.owner birth:self initial:NO]; });
    } else {
        [self.owner birth:self initial:NO];
    }
}
@end

@implementation ParticleEffect
- (void)birth:(MRWRParticleSlot *)slot initial:(BOOL)initial {
    CALayer *sprite=slot.sprite;
    if (!self.running || !sprite || sprite.superlayer!=self.canvas) return;
    MRWRParticleKind kind=slot.kind;
    CGSize bounds=self.canvas.bounds.size;
    MRWRParticlePath p=MRWRNextParticle(kind,&_seed,bounds.width,bounds.height,self.size);
    int texture=kind==MRWRRay ? MRWRBeam : MRWRStar0+(int)p.color;
    id image=MRWRParticleSprite(texture);
    if (!image) return;
    NSMutableArray *times=[NSMutableArray arrayWithCapacity:MRWRParticleStops];
    NSMutableArray *positions=[NSMutableArray arrayWithCapacity:MRWRParticleStops];
    NSMutableArray *scales=[NSMutableArray arrayWithCapacity:MRWRParticleStops];
    NSMutableArray *light=[NSMutableArray arrayWithCapacity:MRWRParticleStops];
    CATransform3D turn=CATransform3DMakeRotation(p.turn,0,0,1);
    for (unsigned i=0;i<MRWRParticleStops;i++) {
        double t=MRWRParticleTimes[i];
        double progress=MRWRParticleProgress(kind,t);
        double scale=p.scale0+(p.scale1-p.scale0)*progress;
        CGPoint point=CGPointMake(p.x0+(p.x1-p.x0)*progress,p.y0+(p.y1-p.y0)*progress);
        [times addObject:@(t)];
        [positions addObject:[NSValue valueWithCGPoint:point]];
        [scales addObject:[NSValue valueWithCATransform3D:CATransform3DScale(turn,scale,scale,1)]];
        [light addObject:@(p.peak*MRWRParticleLight(kind,i))];
    }
    CAKeyframeAnimation *move=[CAKeyframeAnimation animationWithKeyPath:@"position"];
    CAKeyframeAnimation *grow=[CAKeyframeAnimation animationWithKeyPath:@"transform"];
    CAKeyframeAnimation *flare=[CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    move.values=positions;
    grow.values=scales;
    flare.values=light;
    CAAnimationGroup *group=[CAAnimationGroup animation];
    group.animations=@[move,grow,flare];
    for (CAKeyframeAnimation *a in group.animations) {
        a.keyTimes=times;
        a.duration=p.duration;
        a.calculationMode=kCAAnimationLinear;
    }
    group.duration=p.duration;
    MRWRSetSkyRefreshRate(group);
    group.delegate=slot;
    group.beginTime=[sprite convertTime:CACurrentMediaTime() fromLayer:nil]-
        (initial ? p.duration*(.10+.75*MRWRParticleRandom(&_seed)) : 0.);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    sprite.contents=image;
    sprite.bounds=CGRectMake(0,0,MRWRSpriteWidth(texture)/3.,MRWRSpriteHeight(texture)/3.);
    sprite.anchorPoint=CGPointMake(kind==MRWRRay ? 1. : .5,.5);
    [sprite addAnimation:group forKey:@"MRWRParticleLife"];
    [CATransaction commit];
}
- (void)populate:(MRWRParticleKind)kind {
    unsigned count=MRWRParticleSlots(kind,self.density);
    for (unsigned i=0;i<count;i++) {
        CALayer *sprite=[CALayer layer];
        sprite.opacity=0;
        sprite.contentsScale=3.;
        [self.canvas addSublayer:sprite];
        MRWRParticleSlot *slot=[MRWRParticleSlot new];
        slot.owner=self;
        slot.sprite=sprite;
        slot.kind=kind;
        [self.slots addObject:slot];
        [self birth:slot initial:YES];
    }
}

- (instancetype)initWithStyle:(NSString *)style size:(CGSize)points {
    if (!NSThread.isMainThread || !isfinite(points.width) || !isfinite(points.height) ||
        points.width <= 0 || points.height <= 0) return nil;
    if (!(self=[super init])) return nil;
    _style=[style copy];
    _running=YES;
    _size=1.;
    _density=1.;
    _seed=arc4random();
    _slots=[NSMutableArray array];
    _canvas=[CALayer layer];
    _canvas.frame=(CGRect){CGPointZero,points};
    _canvas.masksToBounds=YES;
    _canvas.allowsGroupOpacity=NO;
    _canvas.beginTime=CACurrentMediaTime()-MRWRSkyEpoch;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    @try {
        if ([self.style isEqual:@"galaxy"] || [self.style isEqual:@"nebula"]) {
            BOOL galaxy=[self.style isEqual:@"galaxy"];
            MRWRAddSpace(self.canvas,galaxy,self.density,self.size);
            MRWRAddParticleDust(self.canvas,NO,self.density*(galaxy ? .67 : .95),self.size);
        } else {
            /* 3.2.55: 只保留 黑色星空/星云漫游/旋涡星系; 未知款式按黑色星空渲染 */
            MRWRAddParticleDust(self.canvas,NO,self.density,self.size);
            MRWRAddParticleDust(self.canvas,YES,self.density,self.size);
            [self populate:MRWRRay];
            [self populate:MRWRFlare];
        }
    } @finally { [CATransaction commit]; }
    return self;
}
- (void)stop {
    if (!self.running) return;
    self.running=NO;
    for (MRWRParticleSlot *slot in self.slots) slot.owner=nil;
    self.slots=nil;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (CALayer *layer in self.canvas.sublayers) {
        for (CALayer *child in layer.sublayers) [child removeAllAnimations];
        if ([layer isKindOfClass:CAEmitterLayer.class]) {
            CAEmitterLayer *emitter=(CAEmitterLayer *)layer;
            emitter.birthRate=0;
            emitter.emitterCells=nil;
        }
        [layer removeAllAnimations];
    }
    [self.canvas removeFromSuperlayer];
    self.canvas=nil;
    [CATransaction commit];
}
- (void)dealloc { [self stop]; }
@end

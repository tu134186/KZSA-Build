#pragma once
#import "MRWRNightSky.h"

// The canvas starts with some elapsed time to prefill the emitters. Use the
// same local epoch for every layer so heads and trails never drift apart.
static const CFTimeInterval MRWRSkyEpoch=10.;
static void MRWRSetSkyRefreshRate(CAAnimation *animation) {
    if (@available(iOS 15.0, *)) {
        NSProcessInfo *p=NSProcessInfo.processInfo;
        float hz=(p.isLowPowerModeEnabled || p.thermalState>=NSProcessInfoThermalStateSerious) ? 30.f : 60.f;
        animation.preferredFrameRateRange=CAFrameRateRangeMake(15.f,hz,hz);
    }
}
static id MRWRNightImage(int kind) {
    static NSCache *images;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        images=[NSCache new];
        images.totalCostLimit=1024*1024;
    });
    id cached=[images objectForKey:@(kind)];
    if (cached) return cached;
    int w=MRWRNightWidth(kind),h=MRWRNightHeight(kind);
    NSMutableData *data=[NSMutableData dataWithLength:(NSUInteger)(w*h*4)];
    if (!data.mutableBytes) return nil;
    MRWRNightPixels(kind,(uint8_t *)data.mutableBytes);
    id image=MRWRParticleBitmap(data,w,h);
    if(image)[images setObject:image forKey:@(kind) cost:data.length];
    return image;
}
static void MRWRFillSpacePlate(CALayer *layer,int kind) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        queue=dispatch_queue_create("particles.particle-texture",DISPATCH_QUEUE_SERIAL);
    });
    __weak CALayer *target=layer;
    dispatch_async(queue,^{
        @autoreleasepool {
            if (!target) return;
            id bitmap=MRWRNightImage(kind);
            dispatch_async(dispatch_get_main_queue(),^{
                CALayer *surface=target;
                if (!surface.superlayer || !bitmap) return;
                [CATransaction begin];
                [CATransaction setDisableActions:YES];
                surface.contents=bitmap;
                [CATransaction commit];
            });
        }
    });
}
static CALayer *MRWRSkyLayer(CALayer *host,NSString *name,id image,double w,double h) {
    CALayer *layer=[CALayer layer];
    layer.name=name;
    layer.contents=image;
    layer.bounds=CGRectMake(0,0,w,h);
    layer.contentsScale=3.;
    layer.position=CGPointMake(CGRectGetMidX(host.bounds),CGRectGetMidY(host.bounds));
    [host addSublayer:layer];
    return layer;
}
static void MRWRSkyLoop(CALayer *layer, double start,double duration,
                        NSArray *times,NSDictionary<NSString *,NSArray *> *tracks) {
    NSMutableArray *animations=[NSMutableArray arrayWithCapacity:tracks.count];
    for (NSString *key in tracks) {
        CAKeyframeAnimation *a=[CAKeyframeAnimation animationWithKeyPath:key];
        a.keyTimes=times;
        a.values=tracks[key];
        a.duration=duration;
        a.calculationMode=kCAAnimationLinear;
        [animations addObject:a];
    }
    CAAnimationGroup *cycle=[CAAnimationGroup animation];
    cycle.animations=animations;
    cycle.duration=duration;
    cycle.repeatCount=HUGE_VALF;
    cycle.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    cycle.beginTime=MRWRSkyEpoch+start;
    MRWRSetSkyRefreshRate(cycle);
    [layer addAnimation:cycle forKey:@"MRWRNightCycle"];
}
static void MRWRAddSpace(CALayer *host,BOOL galaxy,double density,double size) {
    double w=host.bounds.size.width,h=host.bounds.size.height;
    double d=fmin(w,h*2.),extent=d*(.91+.09*size);
    double period=galaxy ? 24. : 18.;
    if(galaxy){
        CALayer *tilt=MRWRSkyLayer(host,@"MRWROrbitPlane",nil,extent,extent);
        tilt.position=CGPointMake(w*.55,h*.51);
        tilt.affineTransform=CGAffineTransformScale(CGAffineTransformMakeRotation(-.25),1.,.355);
        CALayer *arms=MRWRSkyLayer(tilt,@"MRWRSpiralDust",nil,extent,extent);
        arms.opacity=(float)fmin(1.,.5+.5*density);
        MRWRFillSpacePlate(arms,MRWRWhorl);
        MRWRSkyLoop(arms,0,period,@[@0,@1],@{@"transform.rotation.z":@[@0,@(2.*M_PI)]});
        CALayer *sun=MRWRSkyLayer(host,@"MRWRGalaxyCore",MRWRNightImage(MRWRSun),d*.37*size,d*.195*size);
        sun.position=tilt.position;
        sun.affineTransform=CGAffineTransformMakeRotation(-.25);
        MRWRSkyLoop(sun,0,3.8,@[@0,@.5,@1],@{@"opacity":@[@.68,@.95,@.68]});
    } else {
        for(int i=0;i<2;i++){
            CALayer *mist=MRWRSkyLayer(host,@"MRWRNebulaDust",nil,w*1.28,h*1.36);
            mist.opacity=(i ? .52f : .94f)*(float)fmin(1.,.56+.44*density);
            if(i) mist.affineTransform=CGAffineTransformMakeRotation(M_PI);
            MRWRFillSpacePlate(mist,MRWRCloud);
            NSMutableArray *drift=[NSMutableArray array];
            for(int j=0;j<=16;j++){
                double angle=M_PI*2.*j/16.+M_PI*i;
                [drift addObject:[NSValue valueWithCGPoint:CGPointMake(w*(.50+.1*cos(angle)),h*(.5+.106*sin(angle)))]];
            }
            MRWRSkyLoop(mist,0,i?33.:period,nil,@{@"position":drift});
        }
    }
    for(unsigned i=0;i<MRWRSkyCount(galaxy ? 28 : 23,density);i++){
        MRWRSkyPoint q=MRWROrbit(i,galaxy,0);
        double side=q.scale*size*d*.103;
        CALayer *star=MRWRSkyLayer(host,@"MRWROrbitGlint",MRWRParticleSprite(MRWRStar0+q.color),side,side);
        NSMutableArray *positions=[NSMutableArray array],*glow=[NSMutableArray array];
        for(unsigned j=0;j<=48;j++){
            MRWRSkyPoint p=MRWROrbit(i,galaxy,j/48.);
            double x=galaxy ? w*.55+(p.x-.55)*extent : p.x*w;
            double y=galaxy ? h*.51+(p.y-.51)*extent : p.y*h;
            [positions addObject:[NSValue valueWithCGPoint:CGPointMake(x,y)]];
            [glow addObject:@(p.alpha)];
        }
        MRWRSkyLoop(star,0,period,nil,@{@"position":positions,@"opacity":glow});
    }
}

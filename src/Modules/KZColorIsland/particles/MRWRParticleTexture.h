#pragma once
#include "MRWRParticleMath.h"

// Tiny analytic textures shared by all instances. The data is generated
// once per texture, never per frame. Pixels are premultiplied RGBA.
typedef enum { MRWRDust, MRWRBeam, MRWRStar0 } MRWRSprite;
enum { MRWRSpriteCount=MRWRStar0+7 };
static inline int MRWRSpriteWidth(int sprite) {
    return sprite==MRWRDust ? 24 : sprite==MRWRBeam ? 300 : 108;
}
static inline int MRWRSpriteHeight(int sprite) {
    return sprite==MRWRBeam ? 54 : MRWRSpriteWidth(sprite);
}
static inline void MRWRMakeSprite(int sprite, uint8_t *dst) {
    static const double colors[][3]={
        {.68,.83,1}, {1,.69,.88}, {.2,1,.96}, {1,.32,.89},
        {1,.85,.39}, {.61,1,.32}, {.57,.44,1}
    };
    const double *c=colors[sprite<MRWRStar0 ? 0 : sprite-MRWRStar0];
    int w=MRWRSpriteWidth(sprite),h=MRWRSpriteHeight(sprite);
    for (int j=0;j<h;j++) for (int i=0;i<w;i++) {
        double x=i+.5-w*.5, y=j+.5-h*.5;
        double r=x*x+y*y;
        double red,green,blue;
        if (sprite==MRWRDust) {
            red=green=blue=fmin(1.,1.08*exp(-r/3.3)+.16*exp(-r/28.));
        } else if (sprite==MRWRBeam) {
            double q=(i+.5)/w;
            double width=1.7+10.*q;
            double glow=q*(1.-q)*exp(-y*y/(width*width))*(.6+.33*exp(-y*y/3.));
            red=.68*glow; green=.8*glow; blue=glow;
        } else {
            double core=1.34*exp(-r/8.6);
            double rays=.72*(exp(-fabs(x)/1.1-fabs(y)/14.)+exp(-fabs(y)/1.1-fabs(x)/17.));
            double glow=.65*exp(-r/68.)+.19*exp(-r/560.);
            red=core+(rays+glow)*c[0];
            green=core+(rays+glow)*c[1];
            blue=core+(rays+glow)*c[2];
        }
        double alpha=fmin(1.,fmax(red,fmax(green,blue)));
        dst[0]=(uint8_t)(255*fmin(1.,red)+.5);
        dst[1]=(uint8_t)(255*fmin(1.,green)+.5);
        dst[2]=(uint8_t)(255*fmin(1.,blue)+.5);
        dst[3]=(uint8_t)(255*alpha+.5);
        dst+=4;
    }
}

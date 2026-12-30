#pragma once
#include "MRWRParticleMath.h"

// Coordinates use an 850 by 480 design surface. The time unit is 1/60 s,
// independent of display refresh. All keyframes are interpolated by CA.
typedef struct {
    double start,flight,after,x,y,dx,dy,bow,scale,light;
} MRWRShootingStar;
typedef struct { double start,x,y,scale,turn; } MRWRTwinkle;
enum { MRWRCycle=360, MRWRMainStreaks=9, MRWRMainStars=12, MRWRSkySteps=17 };
// Keep big, widely spaced events at lower densities. Extra tracks after the
// first nine are only used above 100%. Negative time wraps into the last beat.
static const MRWRShootingStar MRWRTracks[] __attribute__((unused))={
    {258,36,35,418,39,354,224,16.5,1.18,.51},
    {318,36,39,812,214,373,142,7.6,1.16,.51},
    {130,36,24,362,286,156,79,3.7,.78,.69},
    {60,36,24,773,64,151,34,1.0,.74,.69},
    {172,16,18,468,351,67,41,.65,1.02,.71},
    {348,16,18,575,34,63,28,.65,.86,.71},
    {44,16,18,468,351,67,41,.65,.96,.71},
    {148,18,12,367,66,157,70,2.25,.91,.67},
    {154,16,18,461,279,67,37,.65,.89,.71},
    {207,31,22,735,140,280,133,7,.87,.54},
    {12,24,23,330,128,177,76,3,.73,.61},
    {96,19,15,491,207,100,48,1.2,.76,.61},
    {229,15,14,376,65,81,33,.9,.74,.60},
    {293,17,17,651,334,89,51,1.2,.81,.63}
};
static const MRWRTwinkle MRWRLights[] __attribute__((unused))={
    {-34,614,177,1.16,.19},{46,210,309,1.03,-.61},{102,778,357,1.12,.65},
    {167,326,391,.90,-.45},{194,658,295,1.17,.61},{261,300,312,1.02,-.43},
    {287,173,126,1.06,-.55},{1,424,319,1.08,.32},{62,447,91,1.10,.05},
    {86,352,407,.83,.12},{188,286,130,.98,.34},{-15,430,92,.85,.50},
    {37,667,380,.83,.21},{111,174,104,1.1,.66},{5,133,201,.77,-.5},
    {232,702,93,.93,.17},{282,526,361,.69,-.57},{146,589,209,1.05,.37}
};
static inline unsigned MRWRSkyCount(unsigned base,double density) {
    return density>0 ? (unsigned)fmax(1.,round(base*fmin(density,1.5))) : 0;
}
// Avoid long black intervals in power saving mode.
static inline unsigned MRWRRainLightCount(double density) {
    return density>0 ? (unsigned)fmax(7.,MRWRSkyCount(MRWRMainStars,density)) : 0;
}
static inline double MRWRSkyClamp(double x) { return fmax(0.,fmin(1.,x)); }
static inline double MRWRSkyEase(double t) {
    t=MRWRSkyClamp(t);
    return t*t*(3.-2.*t);
}
static inline double MRWRSkyAge(double frame, double start) {
    double t=fmod(frame-start,MRWRCycle);
    return t<0 ? t+MRWRCycle : t;
}
static inline double MRWRSkyY(MRWRShootingStar s, double p) {
    return s.y+p*s.dy-4*s.bow*p*(1.-p);
}
typedef struct {double x,y,angle,p,head,tail;} MRWRMeteorSample;
static inline MRWRMeteorSample MRWRSampleMeteor(MRWRShootingStar s, double age,double w,double h) {
    double t=age/s.flight, p=MRWRSkyClamp(t);
    double falloff=MRWRSkyClamp((age-s.flight)/s.after);
    MRWRMeteorSample a={
        (s.x-s.dx*p)*w/850., MRWRSkyY(s,p)*h/480.,
        -atan2((s.dy-4.*s.bow*(1.-2.*p))*h/480.,s.dx*w/850.),p,
        MRWRSkyEase(t*14.)*(1.-.32*MRWRSkyEase((t-.63)*3.))*
            MRWRSkyEase((1.-t)*13.),
        s.light*MRWRSkyEase((t-.19)*2.1)*(1.-MRWRSkyEase(falloff))};
    return a;
}
static inline double MRWRTwinkleLight(double t) {
    double a=MRWRSkyClamp(t);
    return 1.-pow(fabs(a*2.-1.),2.65);
}
enum { MRWRComet=0, MRWRBloom, MRWRCloud, MRWRWhorl, MRWRSun, MRWRNightImages };
static inline int MRWRNightWidth(int kind) {
    /* 3.2.54: 分辨率下调(纹理本身是柔和光斑, 视觉几乎无差, 内存降约 60%) */
    const int dims[]={96,64,280,320,112};
    return dims[kind];
}
static inline int MRWRNightHeight(int kind) {
    return kind==MRWRComet ? 112 : kind==MRWRCloud ? 228 : MRWRNightWidth(kind);
}
static inline void MRWRSetLight(uint8_t *p, double r,double g,double b) {
    p[0]=(uint8_t)(255*MRWRSkyClamp(r)+.5);
    p[1]=(uint8_t)(255*MRWRSkyClamp(g)+.5);
    p[2]=(uint8_t)(255*MRWRSkyClamp(b)+.5);
    p[3]=(uint8_t)fmax(p[0],fmax(p[1],p[2]));
}
// A strip is drawn once for each flight. Reveal its rightmost fraction
// (the origin) first. The afterglow remains in place after the head exits.
enum { MRWRStripPad=6, MRWRStripScale=1 };
static inline int MRWRStripWidth(MRWRShootingStar s) { return (int)s.dx*MRWRStripScale; }
static inline int MRWRStripHeight(MRWRShootingStar s) { return (int)(s.dy+2*MRWRStripPad)*MRWRStripScale; }
static inline void MRWRStripPixels(MRWRShootingStar s,double size,uint8_t *rgba) {
    int w=MRWRStripWidth(s),h=MRWRStripHeight(s);
    for(int x=0;x<w;x++) {
        double t=1.-(x+.5)/w;
        double center=(MRWRStripPad+MRWRSkyY(s,t)-s.y)*MRWRStripScale;
        double a=pow(sin(3.141592653589793*t),1.52)*(.78+.22*cos((t-.48)*9.));
        double width=(.50+.44*a)*size*(s.scale*.52+.54);
        for(int y=(int)fmax(0,center-23);y<h && y<center+23;y++){
            double d=(y+.5-center)/(MRWRStripScale*width);
            double core=exp(-d*d), haze=exp(-d*d*.055);
            MRWRSetLight(rgba+4*(y*w+x),a*(.76*core+.15*haze),
                         a*(.89*core+.13*haze),a*(core+.25*haze));
        }
    }
}
static inline void MRWRSkyDot(uint8_t *dst,int w,int h,double x,double y,
                             double radius,double red,double green,double blue) {
    double span=radius*2.35;
    for(int j=(int)fmax(0,y-span);j<h && j<y+span;j++){
        for(int i=(int)fmax(0,x-span);i<w && i<x+span;i++){
            double dx=(i+.5-x)/radius,dy=(j+.5-y)/radius;
            double a=exp(-dx*dx-dy*dy);
            uint8_t *p=dst+4*(j*w+i);
            MRWRSetLight(p,p[0]/255.+a*red,p[1]/255.+a*green,p[2]/255.+a*blue);
        }
    }
}
// Deterministic dust clusters. These are generated once, not decoded from
// sample images. Each plate rotates or drifts under independent bright stars.
static inline void MRWRPaintCloud(int kind,uint8_t *dst) {
    int w=MRWRNightWidth(kind),h=MRWRNightHeight(kind);
    int spiral=kind==MRWRWhorl;
    uint32_t seed=spiral ? 135791 : 82937;
    int n=spiral ? 9700 : 4200;
    for(int i=0;i<n;i++){
        double u=MRWRParticleRandom(&seed);
        double v=MRWRParticleRandom(&seed);
        double z=MRWRParticleRandom(&seed)+MRWRParticleRandom(&seed)+MRWRParticleRandom(&seed)-1.5;
        double x,y,r,g,b;
        double p=MRWRParticleRandom(&seed);
        double fade;
        if(spiral){
            double radius=pow(u,.88);
            double theta=radius*6.85+3.14159265*(i%2)+.47*z+.11*sin(20.*u);
            if (v<.28) theta+=z*3.;
            double d=radius*(.95+.07*z);
            x=w*(.5+.486*d*cos(theta)); y=h*(.5+.486*d*sin(theta));
            double gold=MRWRSkyEase((.51-u)*3.7);
            r=.29+.71*gold+.23*p; g=.52+.24*gold+.24*(1.-p); b=1.-.60*gold;
            fade=(1.-MRWRSkyEase((radius-.54)/.46))*(.72+.28*cos(17.*u));
        }else{
            double yy=.52+.17*cos(u*5.15)+.065*sin(15.*u+.78)+.042*sin(32.*u)+.21*z;
            if (v<.26) yy=.76-.47*u+.28*z;
            x=u*w; y=yy*h;
            double mix=.5+.5*sin(9.*u+z*1.2);
            r=.12+.52*mix;g=.22+.49*(1.-mix);b=1.;
            fade=.62+.38*cos(u*19.+.5+z);
        }
        double radius=(i/2)%8==0 ? 2.8+v*8. : .31+.63*v*v;
        double shine=((i/2)%8==0 ? .044 : .11+.97*pow(p,7.))*fade;
        MRWRSkyDot(dst,w,h,x,y,radius,r*shine,g*shine,b*shine);
    }
}
static inline void MRWRNightPixels(int kind,uint8_t *out) {
    if(kind==MRWRCloud || kind==MRWRWhorl) {MRWRPaintCloud(kind,out); return;}
    int w=MRWRNightWidth(kind),h=MRWRNightHeight(kind);
    for(int j=0;j<h;j++) for(int i=0;i<w;i++){
        double x=i+.5-w*.5,y=j+.5-h*.5;
        if (kind==MRWRComet) x+=16.;
        double r=x*x+y*y;
        if(kind==MRWRComet) {
            double t=fmax(0.,x);
            double core=1.28*exp(-r/5.8)+exp(-y*y/2.6-fabs(x-5.)/16.)*
                MRWRSkyEase((x+2.)/3.)*(1.-MRWRSkyEase(t/68.));
            double ice=.70*exp(-(x-5.)*(x-5.)/82.-y*y/17.);
            double halo=.25*exp(-(x-4.)*(x-4.)/339.-y*y/172.);
            double mist=.089*exp(-r/1030.);
            MRWRSetLight(out,.87*core+halo+.08*ice,core+ice+.74*mist,
                         core+.89*ice+.34*halo+mist);
        }else if(kind==MRWRBloom){
            double rays=pow(cos(atan2(y,x)*3.),8)*exp(-r/274.);
            double light=1.52*exp(-r/6.7)+.23*exp(-r/36.);
            double haze=.102*exp(-r/186.)+.041*rays;
            MRWRSetLight(out,light+haze,.91*light+.74*haze,light+1.08*haze);
        }else{
            double glow=1.1*exp(-r/71.)+.48*exp(-r/1010.);
            double ray=exp(-x*x/2100.-y*y/4.2);
            MRWRSetLight(out,glow+.55*ray,.72*glow+.51*ray,.38*glow+.41*ray);
        }
        out+=4;
    }
}
// Both foreground star populations are sampled along closed orbits. Nebula
// glints drift in shallow ellipses, galaxy stars follow the tilted disc.
typedef struct { double x,y,scale,alpha; int color; } MRWRSkyPoint;
static inline MRWRSkyPoint MRWROrbit(unsigned index,int galaxy,double phase) {
    uint32_t seed=(index+1)*0x9e3779b9u;
    double a=MRWRParticleRandom(&seed),b=MRWRParticleRandom(&seed);
    double c=MRWRParticleRandom(&seed),d=MRWRParticleRandom(&seed);
    double turn=6.283185307179586*phase;
    MRWRSkyPoint p={0,0,.22+.78*c*c,.48+.46*sin(turn*(3+index%5)+d*40.),0};
    if(galaxy){
        double radius=(.05+a*.86)*.49;
        double angle=turn+6.85*a+3.14159265*(index%2)+.95*(b-.5);
        double dx=radius*cos(angle),dy=.355*radius*sin(angle);
        p.x=.55+.969*dx+.247*dy; p.y=.51-.247*dx+.969*dy;
        p.color=a<.34 ? 4 : (d<.55 ? 0 : 2);
    }else{
        p.x=a+.055*cos(turn+6.*b); p.y=b+.048*sin(turn+8.*a);
        p.color=d<.43 ? 0 : d<.74 ? 6 : d<.88 ? 2 : 1;
    }
    return p;
}

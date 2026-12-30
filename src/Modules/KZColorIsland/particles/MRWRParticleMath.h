#pragma once
#include <stdint.h>
#include <math.h>

typedef enum {
    MRWRFlare, MRWRRay
} MRWRParticleKind;

typedef struct {
    double x0, y0, x1, y1, turn, duration, scale0, scale1, peak;
    unsigned color;
} MRWRParticlePath;

static inline unsigned MRWRParticleSlots(MRWRParticleKind kind, double density) {
    if (density <= 0.) return 0;
    const double counts[] = {12, 9};
    return (unsigned)fmax(1.,round(counts[kind]*fmin(1.5,density)));
}

static inline double MRWRParticleRandom(uint32_t *state) {
    uint32_t x = *state ? *state : 0x7d3e64c5u;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    *state = x;
    return (double)x / 4294967296.;
}

// Black starfield: light rays and flares accelerate radially.
static inline MRWRParticlePath MRWRNextParticle(MRWRParticleKind kind, uint32_t *seed,
                                                 double w, double h, double size) {
    MRWRParticlePath p = {0,0,0,0,0,0,0,0,0,0};
    const double u = MRWRParticleRandom(seed), v = MRWRParticleRandom(seed);
    const double f = MRWRParticleRandom(seed), t = MRWRParticleRandom(seed);
    const double a = MRWRParticleRandom(seed), b = MRWRParticleRandom(seed);
    const double unit = fmin(1.3,fmax(.60,h/195.));
    p.color = (unsigned)(MRWRParticleRandom(seed)*7.);
    {
        double direction = 6.283185307179586*u;
        double dx = cos(direction), dy = sin(direction);
        double reach = fmin(.51*w/fmax(.0001,fabs(dx)),.51*h/fmax(.0001,fabs(dy)));
        double near = kind==MRWRRay ? .015 : (.015+.36*v);
        double far = .93+.26*a;
        p.x0 = .5*w + dx*near*reach;
        p.y0 = .5*h + dy*near*reach;
        p.x1 = .5*w + dx*far*reach;
        p.y1 = .5*h + dy*far*reach;
        p.duration = 2.7+3.6*t;
        p.turn = kind==MRWRRay ? direction : -.33+.66*b;
        p.scale1 = kind==MRWRRay ? reach/98.*(.8+.6*b)*size : (.35+1.6*b*b)*size*unit;
        p.scale0 = p.scale1*(kind==MRWRRay ? .18 : .12);
        p.peak = kind==MRWRRay ? (.15+.27*f) : (.64+.36*f);
    }
    return p;
}

enum { MRWRParticleStops = 7 };
static const double MRWRParticleTimes[MRWRParticleStops] = {0,.14,.32,.53,.71,.88,1};
static inline double MRWRParticleProgress(MRWRParticleKind kind, double t) {
    (void)kind;
    return t*(.31+.69*t);
}
static inline double MRWRParticleLight(MRWRParticleKind kind, unsigned stop) {
    static const double light[2][MRWRParticleStops] = {
        {0,.38,.83,.58,1,.71,0}, {0,.30,.67,1,.92,.43,0}
    };
    return light[kind][stop];
}

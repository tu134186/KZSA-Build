// KZRhythm.xm —— 频谱条 / 律动特效（SpringBoard 侧）
// 接收 KZSAudio（mediaserverd 侧 DIAudio.mm 原样移植）经 127.0.0.1:41235 推送的
// 36 字节定长包：[0]=0xD7 [1]=版本 [2]=段数 [4..7]=fast [8..11]=slow [12..35]=24 段频谱。
// 按漂流岛 3.2.90「频谱条 11 种画法」的核心柱状/镜像/点阵逻辑做模块化适配重写
// （原段 22468-25381 行与主 dylib 全局状态耦合，故保留协议与参数语义、独立实现）。
// 只读容器 bounds，绝不写 frame；layer 名 KZRhythmBars，tag 基准 KZ_MOD_TAG_BASE + 5。
#import "../../Common/KZTweakCommon.h"
#import "KZRhythmAPI.h"
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <unistd.h>
#import <pthread.h>
#import <errno.h>

#define KZ_RHYTHM_PORT 41235
#define KZ_RHYTHM_BANDS 24
static NSString *const kKZRhythmLayerName = @"KZRhythmBars";

static int gKZSock = -1;
static pthread_t gKZThread;
static BOOL gKZThreadOn = NO;
static uint8_t gKZSpec[KZ_RHYTHM_BANDS];
static uint8_t gKZSmooth[KZ_RHYTHM_BANDS];
static double gKZLastPacket = 0;

static void *kzRhythmRecvThread(void *arg) {
    (void)arg;
    uint8_t buf[64];
    while (gKZThreadOn) {
        ssize_t n = recv(gKZSock, buf, sizeof(buf), 0);
        if (n < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (n == 36 && buf[0] == 0xD7) {
            for (int i = 0; i < KZ_RHYTHM_BANDS; i++) gKZSpec[i] = buf[12 + i];
            gKZLastPacket = CACurrentMediaTime();
        }
    }
    return NULL;
}

void KZRhythmStartReceiver(void) {
    if (gKZSock >= 0) return;
    int s = socket(AF_INET, SOCK_DGRAM, 0);
    if (s < 0) return;
    int yes = 1;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons(KZ_RHYTHM_PORT);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(s, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        close(s);
        return;
    }
    gKZSock = s;
    gKZThreadOn = YES;
    pthread_create(&gKZThread, NULL, kzRhythmRecvThread, NULL);
}

void KZRhythmStopReceiver(void) {
    gKZThreadOn = NO;
    if (gKZSock >= 0) {
        shutdown(gKZSock, SHUT_RDWR);
        close(gKZSock);
        gKZSock = -1;
    }
}

static UIColor *kzRhythmColor(NSString *hex, UIColor *def) {
    if (!hex.length) return def;
    NSString *s = [hex stringByReplacingOccurrencesOfString:@"#" withString:@""];
    unsigned v = 0;
    if (![[NSScanner scannerWithString:s] scanHexInt:&v]) return def;
    return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0
                           green:((v >> 8) & 0xFF) / 255.0
                            blue:(v & 0xFF) / 255.0 alpha:1.0];
}

static void kzRhythmSmoothTick(void) {
    // 快起慢落，避免灯光跳动（沿用 DIAudio 包络的视觉平滑）
    for (int i = 0; i < KZ_RHYTHM_BANDS; i++) {
        int target = gKZSpec[i];
        if (target > gKZSmooth[i]) gKZSmooth[i] += (uint8_t)ceil((target - gKZSmooth[i]) * 0.55);
        else gKZSmooth[i] -= (uint8_t)ceil((gKZSmooth[i] - target) * 0.18);
    }
}

void KZRhythmApplyContainer(UIView *container) {
    if (!container || !KZRhythmEnabled()) {
        CALayer *old = nil;
        for (CALayer *l in container.layer.sublayers)
            if ([l.name isEqualToString:kKZRhythmLayerName]) { old = l; break; }
        [old removeFromSuperlayer];
        return;
    }
    NSString *mod = @"Rhythm";
    if (!KZModPrefBool(mod, @"AlbumBarsOn", YES)) return;

    CALayer *pl = container.layer.presentationLayer;
    CGRect b = (pl && pl.bounds.size.width >= 20) ? pl.bounds : container.bounds;
    if (b.size.width < 120 || b.size.height < 24) return;

    kzRhythmSmoothTick();
    int count = (int)KZModPrefNum(mod, @"AlbumBarsCount", 24);
    count = MAX(4, MIN(40, count));
    double maxH = KZModPrefNum(mod, @"AlbumBarsHeight", 13.0);
    double barW = KZModPrefNum(mod, @"AlbumBarsWidth", 3.0);
    double offX = KZModPrefNum(mod, @"AlbumBarsOffset", 0.0);
    double offY = KZModPrefNum(mod, @"AlbumBarsOffsetY", 0.0);
    int style = (int)KZModPrefNum(mod, @"SpectrumStyle", 0);
    UIColor *ca = kzRhythmColor(KZModPrefStr(mod, @"SpectrumColorA"),
                                [UIColor colorWithRed:0.60 green:0.54 blue:1.0 alpha:1.0]);
    UIColor *cb = kzRhythmColor(KZModPrefStr(mod, @"SpectrumColorB"),
                                [UIColor colorWithRed:0.42 green:0.72 blue:1.0 alpha:1.0]);

    CAGradientLayer *g = nil;
    for (CALayer *l in container.layer.sublayers)
        if ([l.name isEqualToString:kKZRhythmLayerName] && [l isKindOfClass:CAGradientLayer.class]) {
            g = (CAGradientLayer *)l; break;
        }
    if (!g) {
        g = [CAGradientLayer layer];
        g.name = kKZRhythmLayerName;
        g.zPosition = 5;
        [container.layer addSublayer:g];
    }
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    g.frame = (CGRect){CGPointZero, b.size};
    g.colors = @[(id)ca.CGColor, (id)cb.CGColor];
    g.startPoint = CGPointMake(0.0, 0.5);
    g.endPoint = CGPointMake(1.0, 0.5);
    g.cornerRadius = 0;

    UIBezierPath *path = [UIBezierPath bezierPath];
    double span = b.size.width - 16.0;
    double step = span / count;
    double cx = b.size.width * 0.5 + offX;
    double cy = b.size.height * 0.5 + offY;
    for (int i = 0; i < count; i++) {
        int bi = (int)((double)i * KZ_RHYTHM_BANDS / count);
        double v = gKZSmooth[bi] / 255.0;
        double h = MAX(1.0, v * maxH);
        double x = cx - span * 0.5 + i * step + (step - barW) * 0.5;
        if (style == 1) {           // 镜像：上下各一根
            [path appendPath:[UIBezierPath bezierPathWithRoundedRect:
                CGRectMake(x, cy - h, barW, h) cornerRadius:barW * 0.5]];
            [path appendPath:[UIBezierPath bezierPathWithRoundedRect:
                CGRectMake(x, cy + 1, barW, h) cornerRadius:barW * 0.5]];
        } else if (style == 2) {    // 点阵：从底向上堆点
            int dots = MAX(1, (int)round(h / 3.0));
            for (int d = 0; d < dots; d++) {
                [path appendPath:[UIBezierPath bezierPathWithOvalInRect:
                    CGRectMake(x, cy - (d + 1) * 3.0, barW, 2.0)]];
            }
        } else {                    // 柱状（默认）
            [path appendPath:[UIBezierPath bezierPathWithRoundedRect:
                CGRectMake(x, cy - h, barW, h) cornerRadius:barW * 0.5]];
        }
    }
    CAShapeLayer *mask = (CAShapeLayer *)g.mask;
    if (![mask isKindOfClass:CAShapeLayer.class]) {
        mask = [CAShapeLayer layer];
        g.mask = mask;
    }
    mask.frame = (CGRect){CGPointZero, b.size};
    mask.path = path.CGPath;
    [CATransaction commit];
}

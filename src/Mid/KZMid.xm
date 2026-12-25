#import "../Common/KZTweakCommon.h"
#import "KZMidAPI.h"
#import <ImageIO/ImageIO.h>
#import <AVFoundation/AVFoundation.h>

// 2.5.0 中间动画（mid）：在 2.0.26.11 基础上新增的独立模块。
// 录屏加长后的岛（193×38）中间那块空地方，放一个 GIF 或视频。
// 不碰容器尺寸、不碰系统视图：只在容器里加一个自己的子视图（tag = KZ_MID_TAG）。

static NSArray<UIImage *> *gMidFrames = nil;
static NSString *gMidLoadedPath = nil;
static double gMidFrameDur = 0.08;
static AVPlayer *gMidPlayer = nil;
static id gMidLoopObs = nil;

static NSString *KZMidSelPath(void) {
    NSString *name = KZPrefStr(kKZKeyMidSet);
    if (![name isKindOfClass:[NSString class]] || name.length == 0) return nil;
    NSString *root = KZPrefStr(kKZKeyMidRoot);
    NSMutableArray *roots = [NSMutableArray array];
    if ([root isKindOfClass:[NSString class]] && root.length) [roots addObject:root];
    [roots addObject:@"/var/mobile/DynamicIsland/mid"];
    [roots addObject:@"/var/jb/var/mobile/DynamicIsland/mid"];
    for (NSString *r in roots) {
        NSString *p = [r stringByAppendingPathComponent:name];
        if ([[NSFileManager defaultManager] fileExistsAtPath:p]) return p;
    }
    return nil;
}

static BOOL KZMidIsVideoPath(NSString *p) {
    NSString *e = p.pathExtension.lowercaseString;
    return [e isEqualToString:@"mp4"] || [e isEqualToString:@"mov"] || [e isEqualToString:@"m4v"];
}

// GIF 拆帧（ImageIO）：返回帧数组；outDur 是总时长（秒）
static NSArray<UIImage *> *KZMidGifFrames(NSString *path, double *outDur) {
    NSMutableArray<UIImage *> *arr = [NSMutableArray array];
    double total = 0;
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!src) return nil;
    size_t n = CGImageSourceGetCount(src);
    if (n > 200) n = 200;
    for (size_t i = 0; i < n; i++) {
        @autoreleasepool {
            CGImageRef cg = CGImageSourceCreateImageAtIndex(src, i, NULL);
            if (cg) {
                UIImage *img = [UIImage imageWithCGImage:cg];
                CGImageRelease(cg);
                if (img) [arr addObject:img];
            }
            double d = 0.08;
            CFDictionaryRef props = CGImageSourceCopyPropertiesAtIndex(src, i, NULL);
            if (props) {
                CFDictionaryRef gd = (CFDictionaryRef)CFDictionaryGetValue(props, kCGImagePropertyGIFDictionary);
                if (gd) {
                    CFNumberRef num = (CFNumberRef)CFDictionaryGetValue(gd, kCGImagePropertyGIFUnclampedDelayTime);
                    if (!num) num = (CFNumberRef)CFDictionaryGetValue(gd, kCGImagePropertyGIFDelayTime);
                    if (num) {
                        double v = 0;
                        CFNumberGetValue(num, kCFNumberDoubleType, &v);
                        if (v > 0.01) d = v;
                    }
                }
                CFRelease(props);
            }
            total += d;
        }
    }
    CFRelease(src);
    if (outDur) *outDur = total;
    return arr.count ? arr : nil;
}

static void KZMidReleaseMedia(void) {
    gMidFrames = nil;
    gMidLoadedPath = nil;
    if (gMidLoopObs) { [[NSNotificationCenter defaultCenter] removeObserver:gMidLoopObs]; gMidLoopObs = nil; }
    if (gMidPlayer) { [gMidPlayer pause]; gMidPlayer = nil; }
}

void KZMidInvalidate(void) {
    // 只标记：下次 Sync 发现路径变了会自己重载
    gMidLoadedPath = nil;
}

#define KZ_MID_MEDIA_TAG 0x4B5F

static UIView *KZMidFind(UIView *cont) {
    for (UIView *s in cont.subviews) if (s.tag == KZ_MID_TAG) return s;
    return nil;
}

static UIView *KZMidMedia(UIView *wrap) {
    for (UIView *s in wrap.subviews) if (s.tag == KZ_MID_MEDIA_TAG) return s;
    return nil;
}

static void KZMidHide(UIView *wrap) {
    if (!wrap) return;
    if (!wrap.hidden) wrap.hidden = YES;
    for (UIView *s in wrap.subviews) {
        if ([s isKindOfClass:[UIImageView class]]) {
            UIImageView *iv = (UIImageView *)s;
            if (iv.isAnimating) [iv stopAnimating];
        }
    }
    if (gMidPlayer) [gMidPlayer pause];
}

@interface KZMidVideoView : UIView
@end
@implementation KZMidVideoView
+ (Class)layerClass { return [AVPlayerLayer class]; }
@end

static NSString *gMidDiagKey = nil;
static void KZMidDiag(NSString *s) {
    if (!KZDiagOn()) return;
    if (gMidDiagKey && [gMidDiagKey isEqualToString:s]) return;
    gMidDiagKey = s;
    KZCVLog(s);
}

void KZMidSync(UIView *cont, CGSize modelSize) {
    if (!cont) return;
    UIView *wrap = KZMidFind(cont);                 // 2.5.2：胶囊形裁剪容器
    UIView *mv = wrap ? KZMidMedia(wrap) : nil;     // 素材视图（GIF 帧动画 / 视频）

    BOOL on = KZPrefBool(kKZKeyEnabled, YES) && KZPrefBool(kKZKeyMidOn, NO);
    // 只在「录屏拉长后的正常岛」（188~210 × 32~50）里显示
    BOOL okSize = (modelSize.width >= 188.0 && modelSize.width <= 210.0 &&
                   modelSize.height >= 32.0 && modelSize.height <= 50.0);
    BOOL gate = KZEyeAllowed();
    BOOL paused = KZRecordingPaused();
    NSString *path = KZMidSelPath();
    KZMidDiag([NSString stringWithFormat:@"mid on=%d sz=%d(%.0fx%.0f) gate=%d pause=%d path=%d frames=%lu",
               on, okSize, modelSize.width, modelSize.height, gate, paused, path != nil,
               (unsigned long)gMidFrames.count]);
    BOOL ok = on && okSize && gate && !paused;
    if (!ok) { KZMidHide(wrap); return; }
    if (!path) { KZMidHide(wrap); return; }

    CGSize size = modelSize;
    @try {
        CALayer *pl = cont.layer.presentationLayer;
        if (pl) size = pl.bounds.size;
    } @catch (id e) { KZCaught(@"KZMid.xm:KZMidSync", e); }

    BOOL isVideo = KZMidIsVideoPath(path);

    // 素材换了（或首次）→ 重载
    if (![gMidLoadedPath isEqualToString:path]) {
        KZMidReleaseMedia();
        gMidLoadedPath = path;
        if (isVideo) {
            @try {
                gMidPlayer = [AVPlayer playerWithURL:[NSURL fileURLWithPath:path]];
                gMidPlayer.muted = YES;
                gMidPlayer.actionAtItemEnd = AVPlayerActionAtItemEndNone;
                __weak AVPlayer *wp = gMidPlayer;
                gMidLoopObs = [[NSNotificationCenter defaultCenter]
                    addObserverForName:AVPlayerItemDidPlayToEndTimeNotification
                                object:nil queue:[NSOperationQueue mainQueue]
                            usingBlock:^(NSNotification *n) {
                                AVPlayer *p = wp;
                                if (p) { [p seekToTime:kCMTimeZero]; [p play]; }
                            }];
            } @catch (id e) { KZCaught(@"KZMid.xm:video", e); }
        } else {
            double dur = 0;
            gMidFrames = KZMidGifFrames(path, &dur);
            if (gMidFrames.count > 0) gMidFrameDur = dur / (double)gMidFrames.count;
            if (gMidFrameDur < 0.02) gMidFrameDur = 0.02;
            if (gMidFrameDur > 0.5) gMidFrameDur = 0.5;
        }
    }

    // 2.5.2：wrap = 整个胶囊大小、圆角裁成胶囊形（照 DynamicIslandVideo 的 cornerRadius 裁切）
    if (!wrap) {
        wrap = [[UIView alloc] initWithFrame:CGRectZero];
        wrap.tag = KZ_MID_TAG;
        wrap.userInteractionEnabled = NO;
        wrap.backgroundColor = [UIColor clearColor];
        wrap.clipsToBounds = YES;
        [cont addSubview:wrap];
    }

    if (isVideo) {
        if (!gMidPlayer) { KZMidHide(wrap); return; }
        KZMidVideoView *v = (KZMidVideoView *)mv;
        if (![v isKindOfClass:[KZMidVideoView class]]) {
            if (v) [v removeFromSuperview];
            v = [[KZMidVideoView alloc] initWithFrame:CGRectZero];
            v.tag = KZ_MID_MEDIA_TAG;
            v.userInteractionEnabled = NO;
            v.backgroundColor = [UIColor clearColor];
            v.clipsToBounds = YES;
            AVPlayerLayer *pl = (AVPlayerLayer *)v.layer;
            pl.videoGravity = AVLayerVideoGravityResizeAspect;
            pl.player = gMidPlayer;
            [wrap addSubview:v];
            mv = v;
        }
        ((AVPlayerLayer *)v.layer).player = gMidPlayer;
    } else {
        if (!gMidFrames.count) { KZMidHide(wrap); return; }
        UIImageView *iv = (UIImageView *)mv;
        if (![iv isKindOfClass:[UIImageView class]]) {
            if (iv) [iv removeFromSuperview];
            iv = [[UIImageView alloc] initWithFrame:CGRectZero];
            iv.tag = KZ_MID_MEDIA_TAG;
            iv.userInteractionEnabled = NO;
            iv.backgroundColor = [UIColor clearColor];
            iv.contentMode = UIViewContentModeScaleAspectFit;
            iv.clipsToBounds = YES;
            [wrap addSubview:iv];
            mv = iv;
        }
        if (iv.animationImages != gMidFrames) {
            [iv stopAnimating];
            iv.animationImages = gMidFrames;
            iv.animationDuration = gMidFrameDur * (double)gMidFrames.count;
            iv.animationRepeatCount = 0;
        }
    }

    // 位置：容器正中间 + 偏移；大小：高度基准 × 中间大小
    double sc = KZPrefNum(kKZKeyMidScale, 1.0);
    if (sc < 0.3) sc = 0.3;
    if (sc > 3.0) sc = 3.0;
    CGFloat side = (size.height - 6.0) * (CGFloat)sc;
    if (side < 8.0) side = 8.0;
    if (side > size.width - 2.0) side = size.width - 2.0;
    CGFloat cx = size.width / 2.0 + KZPrefNum(kKZKeyMidOffX, 0.0);
    CGFloat cy = size.height / 2.0 + KZPrefNum(kKZKeyMidOffY, 0.0);
    CGRect wf = CGRectMake(0, 0, size.width, size.height);
    if (!CGRectEqualToRect(wrap.frame, wf)) wrap.frame = wf;
    CGFloat rad = size.height / 2.0;
    if (wrap.layer.cornerRadius != rad) wrap.layer.cornerRadius = rad;

    CGRect nf = CGRectMake(cx - side / 2.0, cy - side / 2.0, side, side);
    if (!CGRectEqualToRect(mv.frame, nf)) mv.frame = nf;

    if (wrap.hidden) [UIView performWithoutAnimation:^{ wrap.hidden = NO; }];
    // 2.5.2：每帧确保在最上层（系统黑色胶囊内容会盖住它）
    if (cont.subviews.lastObject != wrap) [cont bringSubviewToFront:wrap];
    if (isVideo) {
        if (gMidPlayer.rate == 0.0) [gMidPlayer play];
    } else {
        UIImageView *iv = (UIImageView *)mv;
        if (!iv.isAnimating) [iv startAnimating];
    }
}

static void KZMidSweep(UIView *v, NSInteger depth) {
    if (!v || depth > 24) return;
    for (UIView *s in [v.subviews copy]) {
        if (s.tag == KZ_MID_TAG) { [s removeFromSuperview]; continue; }
        KZMidSweep(s, depth + 1);
    }
}

void KZMidRemoveAll(void) {
    for (UIWindow *w in KZAllWindows()) KZMidSweep(w, 0);
    KZMidReleaseMedia();
}

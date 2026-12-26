#import "../Common/KZTweakCommon.h"
#import "KZBGAPI.h"
#import <ImageIO/ImageIO.h>
#import <AVFoundation/AVFoundation.h>

// 2.7.0 岛背景（bg）：录屏时灵动岛中间那块黑的地方 → 铺自己选的 GIF / MP4。
// 照 DriftIsland（漂流岛）的做法：
//   · 素材层 insertSubview:atIndex:0 插到「岛容器」最底层，系统图标/文字照常画在上面；
//   · 不隐藏、不改容器 frame、不碰系统子视图（只我们自己那一层）；
//   · CADisplayLink 每帧读容器 presentationLayer 的 bounds/cornerRadius 贴合（变形动画跟手）。
// 不要跟「右岛跳舞」「左岛写轮眼」冲突：它们也是容器的子视图，我们只在最底层垫一层。

#define KZ_BG_TAG 0x4B60

static UIView *gBgView = nil;          // 当前背景层（UIImageView 或 KZBGVideoView）
static UIImageView *gBgImage = nil;
static UIView *gBgVideo = nil;
static AVQueuePlayer *gBgPlayer = nil;
static AVPlayerLooper *gBgLooper = nil;
static id gBgEndObs = nil;
static NSString *gBgLoadedPath = nil;
static NSArray<UIImage *> *gBgFrames = nil;
static double gBgFrameDur = 0.08;
static __weak UIView *gBgContainer = nil;
static NSString *gBgDiagLast = nil;

#pragma mark - 诊断

void KZBGDiag(NSString *line) {
    if (!KZDiagOn() || !line.length) return;
    if (gBgDiagLast && [gBgDiagLast isEqualToString:line]) return;
    gBgDiagLast = line;
    KZCVLog(line);
}

#pragma mark - 素材路径

static NSString *KZBGRoot(void) {
    NSArray *cands = @[ @"/var/mobile/DynamicIsland/bg",
                        @"/var/jb/var/mobile/DynamicIsland/bg" ];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *p in cands) {
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:p isDirectory:&isDir] && isDir) return p;
    }
    return nil;
}

static NSString *KZBGPath(void) {
    NSString *name = KZPrefStr(kKZKeyBGSet);
    if (![name isKindOfClass:[NSString class]] || !name.length) return nil;
    NSString *root = KZBGRoot();
    if (!root) return nil;
    NSString *p = [root stringByAppendingPathComponent:name];
    return [[NSFileManager defaultManager] fileExistsAtPath:p] ? p : nil;
}

static BOOL KZBGIsVideo(NSString *p) {
    NSString *e = p.pathExtension.lowercaseString;
    return [e isEqualToString:@"mp4"] || [e isEqualToString:@"mov"] || [e isEqualToString:@"m4v"];
}

#pragma mark - GIF 拆帧

static NSArray<UIImage *> *KZBGGifFrames(NSString *path, double *outDur) {
    NSMutableArray<UIImage *> *arr = [NSMutableArray array];
    double total = 0;
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!src) return nil;
    size_t n = CGImageSourceGetCount(src);
    if (n > 300) n = 300;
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

#pragma mark - 视频层

@interface KZBGVideoView : UIView
@end
@implementation KZBGVideoView
+ (Class)layerClass { return [AVPlayerLayer class]; }
@end

static void KZBGPausePlayer(void) {
    if (gBgPlayer) { [gBgPlayer pause]; }
}

static void KZBGTearDown(void) {
    if (gBgEndObs) {
        [[NSNotificationCenter defaultCenter] removeObserver:gBgEndObs];
        gBgEndObs = nil;
    }
    if (gBgPlayer) { [gBgPlayer pause]; [gBgPlayer removeAllItems]; gBgPlayer = nil; }
    gBgLooper = nil;
    if (gBgView) { [gBgView removeFromSuperview]; gBgView = nil; }
    gBgImage = nil; gBgVideo = nil;
    gBgFrames = nil;
    gBgLoadedPath = nil;
}

void KZBGInvalidate(void) {
    // 只标记：下次同步发现路径变了会自己重载
    gBgLoadedPath = @"";
}

void KZBGRemoveAll(void) {
    KZBGTearDown();
    // 递归扫全窗口摘掉我们的层（容器重建时弱引用可能失联）
    for (UIWindow *w in KZAllWindows()) {
        NSMutableArray *stack = [NSMutableArray arrayWithObject:w];
        NSInteger guard = 0;
        while (stack.count && guard++ < 4000) {
            UIView *v = [stack lastObject]; [stack removeLastObject];
            for (UIView *s in [v.subviews copy]) {
                if (s.tag == KZ_BG_TAG) { [s removeFromSuperview]; continue; }
                [stack addObject:s];
            }
        }
    }
}

#pragma mark - 主同步（每帧由 displaylink / setFrame 调）

void KZContainerBGSync(UIView *cont, CGSize modelSize) {
    if (!cont) return;
    BOOL on = KZPrefBool(kKZKeyEnabled, YES) && KZPrefBool(kKZKeyBGOn, NO);
    // 只在「录屏拉长后的正常岛」里显示（跟中间动画同一几何）
    BOOL okSize = (modelSize.width >= 188.0 && modelSize.width <= 210.0 &&
                   modelSize.height >= 32.0 && modelSize.height <= 50.0);
    BOOL gate = KZEyeAllowed();
    BOOL paused = KZRecordingPaused();
    NSString *path = KZBGPath();
    BOOL ok = on && okSize && gate && !paused && path != nil;

    if (!ok) {
        if (gBgView && gBgView.superview) {
            if (!gBgView.hidden) { [UIView performWithoutAnimation:^{ gBgView.hidden = YES; }]; }
            KZBGPausePlayer();
            if (gBgImage && gBgImage.isAnimating) [gBgImage stopAnimating];
        }
        KZBGDiag([NSString stringWithFormat:@"bg on=%d sz=%d(%.0fx%.0f) gate=%d pause=%d path=%d",
                  on, okSize, modelSize.width, modelSize.height, gate, paused, path != nil]);
        return;
    }

    // 当前视觉尺寸（动画中间帧以 presentation 为准）
    CGSize size = modelSize;
    @try {
        CALayer *pl = cont.layer.presentationLayer;
        if (pl) size = pl.bounds.size;
    } @catch (id e) { KZCaught(@"KZBG.xm:sync", e); }

    BOOL isVideo = KZBGIsVideo(path);
    if (![gBgLoadedPath isEqualToString:path]) {
        KZBGTearDown();
        gBgLoadedPath = path;
        if (isVideo) {
            @try {
                gBgPlayer = [AVQueuePlayer queuePlayerWithItems:@[]];
                gBgPlayer.muted = YES;
                gBgPlayer.actionAtItemEnd = AVPlayerActionAtItemEndNone;
                AVPlayerItem *item = [AVPlayerItem playerItemWithURL:[NSURL fileURLWithPath:path]];
                gBgLooper = [AVPlayerLooper playerLooperWithPlayer:gBgPlayer templateItem:item];
            } @catch (id e) { KZCaught(@"KZBG.xm:video", e); }
        } else {
            double dur = 0;
            gBgFrames = KZBGGifFrames(path, &dur);
            if (gBgFrames.count > 0) gBgFrameDur = dur / (double)gBgFrames.count;
            if (gBgFrameDur < 0.02) gBgFrameDur = 0.02;
            if (gBgFrameDur > 0.5) gBgFrameDur = 0.5;
        }
    }

    if (isVideo) {
        if (!gBgPlayer) return;
        if (!gBgVideo) {
            gBgVideo = [[KZBGVideoView alloc] initWithFrame:CGRectZero];
            gBgVideo.tag = KZ_BG_TAG;
            gBgVideo.userInteractionEnabled = NO;
            gBgVideo.backgroundColor = [UIColor clearColor];
            gBgVideo.clipsToBounds = YES;
            ((AVPlayerLayer *)gBgVideo.layer).videoGravity = AVLayerVideoGravityResizeAspectFill;
            ((AVPlayerLayer *)gBgVideo.layer).player = gBgPlayer;
            gBgView = gBgVideo;
        }
        if (gBgView.superview != cont) {
            [gBgView removeFromSuperview];
            [cont insertSubview:gBgView atIndex:0];   // 最底层：图标文字在上面
        } else if (cont.subviews.firstObject != gBgView) {
            [cont sendSubviewToBack:gBgView];
        }
    } else {
        if (!gBgFrames.count) return;
        if (!gBgImage) {
            gBgImage = [[UIImageView alloc] initWithFrame:CGRectZero];
            gBgImage.tag = KZ_BG_TAG;
            gBgImage.userInteractionEnabled = NO;
            gBgImage.backgroundColor = [UIColor clearColor];
            gBgImage.contentMode = UIViewContentModeScaleAspectFill;
            gBgImage.clipsToBounds = YES;
            gBgImage.animationImages = gBgFrames;
            gBgImage.animationDuration = gBgFrameDur * (double)gBgFrames.count;
            gBgImage.animationRepeatCount = 0;
            gBgView = gBgImage;
        }
        if (gBgView.superview != cont) {
            [gBgView removeFromSuperview];
            [cont insertSubview:gBgView atIndex:0];
        } else if (cont.subviews.firstObject != gBgView) {
            [cont sendSubviewToBack:gBgView];
        }
    }

    // 尺寸：按「大小」滑块缩放（1.0 = 铺满整个岛，>1 放大裁边）
    double sc = KZPrefNum(kKZKeyBGScale, 1.0);
    if (sc < 0.3) sc = 0.3;
    if (sc > 3.0) sc = 3.0;
    CGFloat w = size.width * (CGFloat)sc, h = size.height * (CGFloat)sc;
    CGFloat cx = size.width / 2.0 + KZPrefNum(kKZKeyBGOffX, 0.0);
    CGFloat cy = size.height / 2.0 + KZPrefNum(kKZKeyBGOffY, 0.0);
    CGRect f = CGRectMake(cx - w / 2.0, cy - h / 2.0, w, h);
    if (!CGRectEqualToRect(gBgView.frame, f)) gBgView.frame = f;
    CGFloat rad = size.height / 2.0;
    if (gBgView.layer.cornerRadius != rad) gBgView.layer.cornerRadius = rad;
    if (gBgView.layer.masksToBounds) gBgView.clipsToBounds = YES;
    if (gBgView.hidden) [UIView performWithoutAnimation:^{ gBgView.hidden = NO; }];

    if (isVideo) {
        if (gBgPlayer.rate == 0.0) [gBgPlayer play];
    } else {
        if (!gBgImage.isAnimating) [gBgImage startAnimating];
    }
    KZBGDiag([NSString stringWithFormat:@"bg show %@ %.0fx%.0f sc=%.2f frames=%lu",
              isVideo ? @"video" : @"gif", size.width, size.height, sc, (unsigned long)gBgFrames.count]);
    gBgContainer = cont;
}

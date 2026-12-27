#import "DICompat.h"
#import "../Common/KZTweakCommon.h"

// ============================================================================
// 漂流岛 DriftIsland 视频背景子系统 —— 适配层（实现）
// 本文件不含漂流岛的业务逻辑，只提供 `DIVideo.mm`（逐字照抄的那 1018 行）
// 所需的外部符号。与视频无关的功能一律「关」，保证不改变视频层行为。
// ============================================================================

#pragma mark - 全局状态定义

BOOL enabled = YES;
BOOL smallEdgeOn = NO;   // 漂流岛 470 行：小岛边框流光（已移除，恒关）
BOOL hideNoMusic = NO;
BOOL notifyBgOff = YES;      // 通知岛保持原生（不铺背景）
BOOL recOn = NO;
BOOL mrQueryOK = NO;
BOOL musicPlaying = NO;
BOOL gLocked = NO;
BOOL gScreenOff328 = NO;
NSInteger recIdx = 0;
double recScale = 1.0;
double animFPS = 50.0;
double animScale = 1.0;
double animOffsetX = 0.0;
double animOffsetY = 0.0;
CGFloat gThinMaxW = 0;
CFAbsoluteTime gVolumeUntil = 0;
NSString *kMaterialDir = @"/var/mobile/DynamicIsland/bg";
NSHashTable *hostTable = nil;
__weak UIView *gMiniHost = nil;

char kCapIsNotif, kHostIsNotif, kHostSeenT, kVolOnce;
char kWinVideoSmall, kWinVideoExpand, kWinVideoRec, kWinVideoSpec;
char diEdgeIsland;

#pragma mark - 漂流岛其它子系统：等价 / 关闭实现

void diApplyEdgeGlow(UIView *island) { (void)island; }
void diEdgeGeometry(UIView *edge, UIView *island) { (void)edge; (void)island; }
void diSyncEdgeGlowAll(void) { }
void diPublishIslandState(CGSize hostSize, BOOL mini, BOOL expand) { (void)hostSize; (void)mini; (void)expand; }
void diProbePortals(UIView *host, const char *tag) { (void)host; (void)tag; }
void diRefreshContour(void) { }
void diStylePlatter(UIView *platter) { (void)platter; }
void diUnstylePlatter(UIView *platter) { (void)platter; }
UIView *diFindPlatter(UIView *v) { (void)v; return nil; }
UIImageView *diFindAlbumCoverView(UIView *host, CGRect *outFrame) { (void)host; if (outFrame) *outFrame = CGRectZero; return nil; }
UIView *diFindAlbumSquareNear(UIView *host, CGRect coverRect, CGRect *outRect) { (void)host; (void)coverRect; if (outRect) *outRect = CGRectZero; return nil; }
BOOL diHostLooksLikeNotification(UIView *host, BOOL *outUnknown) { (void)host; if (outUnknown) *outUnknown = NO; return NO; }
BOOL diInLockScreen(UIView *v) { (void)v; return NO; }
BOOL diIsScreenRecording(void) { return NO; }
BOOL diRecordEyeXOwnsIndicator363(void) { return NO; }
BOOL diRightSatelliteAncestor335(UIView *view) { (void)view; return NO; }

BOOL diIsIOS17Up(void) {
    static BOOL v; static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (@available(iOS 17.0, *)) v = YES; else v = NO;
    });
    return v;
}

// 关键：返回 NO → 走「DIVideoView + updateSingleVideo」这套经典路径
// （返回 YES 会走它 3.2.4 的“直接背景”新路径，依赖更多子系统）
BOOL diDirectBackgroundAvailable324(void) { return NO; }

BOOL diContainerVisiblyShown(UIView *v) {
    if (!v || !v.window || v.hidden || v.alpha <= 0.05) return NO;
    return v.bounds.size.width > 2 && v.bounds.size.height > 2;
}

BOOL diIsNowPlayingHost(UIView *host) { (void)host; return NO; }
#pragma mark - 素材列表（漂流岛原有的两个函数，这里等价实现）

NSInteger expandIdx = 0;
NSInteger smallIdx = 0;
BOOL expandOn = YES;
BOOL smallOn = YES;

static NSArray<NSString *> *DISCAN(void) {
    NSMutableArray *out = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *name in [fm contentsOfDirectoryAtPath:kMaterialDir error:nil]) {
        if ([name hasPrefix:@"."]) continue;
        NSString *e = name.pathExtension.lowercaseString;
        if ([e isEqualToString:@"mp4"] || [e isEqualToString:@"mov"] || [e isEqualToString:@"m4v"])
            [out addObject:name];
    }
    return [out sortedArrayUsingSelector:@selector(compare:)];
}

static NSArray<NSString *> *gMatCache = nil;
static double gMatCacheAt = 0;
NSArray<NSString *> *cachedMaterials(void) {
    double now = CACurrentMediaTime();
    if (!gMatCache || now - gMatCacheAt > 2.0) { gMatCache = DISCAN(); gMatCacheAt = now; }
    return gMatCache;
}
NSArray<NSString *> *cachedRecMaterials(void) { return @[]; }
void DIInvalidateMaterials(void) { gMatCache = nil; gMatCacheAt = 0; }

#pragma mark - KZSA 入口

// 桥接函数（定义在 DIVideo.mm 末尾，由 KZSA 追加）
extern void DIVendorAttachHost(UIView *host);
extern void DIVendorUpdateWindow(UIWindow *win);

// 漂流岛原本靠 hook -[SAUIElementView layoutSubviews] 触发；这里主动扫描同样的类
static void DIScanHosts(UIWindow *w) {
    if (!w) return;
    NSMutableArray *stack = [NSMutableArray arrayWithObject:w];
    NSInteger guard = 0;
    while (stack.count && guard++ < 6000) {
        UIView *v = [stack lastObject]; [stack removeLastObject];
        NSString *cn = NSStringFromClass(v.class);
        if ([cn containsString:@"SAUIElementView"] || [cn containsString:@"SBSystemApertureContainerView"]) {
            if (v.window && !v.hidden && v.bounds.size.width > 20 && v.bounds.size.height > 15)
                DIVendorAttachHost(v);
        }
        for (UIView *sub in v.subviews) [stack addObject:sub];
    }
}

void DIVendorSync(void) {
    static double last = 0;
    double now = CACurrentMediaTime();
    if (now - last < 0.1) return;          // 10Hz 足够（视频层内部自己有 displaylink 跟手）
    last = now;
    if (!enabled) return;
    for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) {
            @try { DIScanHosts(w); } @catch (id e) { }
            @try { DIVendorUpdateWindow(w); } @catch (id e) { }
        }
    }
}

void DIVendorSetEnabled(BOOL on) { enabled = on; }

void DIVendorRemoveAll(void) {
    // 与漂流岛一致：把每个窗口上的两层视频撤掉并停播
    for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) {
            id small = objc_getAssociatedObject(w, &kWinVideoSmall);
            id expand = objc_getAssociatedObject(w, &kWinVideoExpand);
            for (id v in diLayers(small, expand)) {
                @try {
                    [(UIView *)v removeFromSuperview];
                    if ([(UIView *)v respondsToSelector:NSSelectorFromString(@"player")]) {
                        objc_msgSend(v, NSSelectorFromString(@"player"));
                    }
                } @catch (id e) { }
            }
            objc_setAssociatedObject(w, &kWinVideoSmall, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(w, &kWinVideoExpand, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}

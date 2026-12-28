/* Tweak.mm 17077~17120 原样（遮罩状态类） */

@interface DIActivityMaskState : NSObject
@property(nonatomic,strong) UIImageView *mask;
@property(nonatomic,strong) UIView *originalMask;
@property(nonatomic,weak) UIView *shadow;
@property(nonatomic,assign) BOOL originalShadowHidden;
@property(nonatomic,weak) UIView *imageView;              // 2.8.77 artworkImageView 原值保存
@property(nonatomic,assign) BOOL originalImageClips;
@property(nonatomic,assign) BOOL originalSelfClips;
/* ===== 2.8.82: 自绘玻璃(与小岛同一套观感) =====
   328 反馈: "改到图层了, 变小了, 我要跟小岛一样用同样的遮罩跟旋转"。
   用 maskView 直接裁系统那张专辑有两个死结:
     ① 系统专辑图是**按原比例居中绘制**的, 用 artworkFrame 当遮罩区域就等于把
        形状缩到那个小矩形里 → 看起来"专辑变小了";
     ② 系统专辑层不跟着我们的角度转 → 只有形状转、图不转。
   所以改成小岛 2.8.13 的做法: 把专辑图取出来自己画一层(图+遮罩同一视图),
   转的是这整张玻璃; 系统那张层只负责藏起来。 */
@property(nonatomic,strong) UIView *glass;
@property(nonatomic,strong) UIImageView *glassImage;
@property(nonatomic,strong) UIImageView *glassMask;
@property(nonatomic,weak) CALayer *systemLayer;
@property(nonatomic,assign) BOOL systemLayerHidden;
/* ===== 2.8.83: 把系统那张专辑"彻底"藏掉 =====
   329 反馈: "有旋转有遮罩了, 但是还有个底的遮罩显示, 重复了; 下面还有个蒙版, 多余的"。
   日志实锤: `glass 创建 ... 系统层=无` —— MRUActivityArtworkView 没有 artworkLayer,
   2.8.82 的隐藏完全没生效, 系统原图(圆角方块)就一直留在我们玻璃底下,
   于是同一张头像被画了两遍。这里改成逐子视图隐藏 + 清系统 mask/圆角,
   teardown 时按原值全部还原(不动功能, 只动显示)。 */
@property(nonatomic,strong) NSMutableArray<UIView *> *hiddenViews;
@property(nonatomic,strong) NSMutableArray<NSNumber *> *hiddenStates;
@property(nonatomic,assign) BOOL maskSaved;
@property(nonatomic,strong) UIView *savedMaskView;
@property(nonatomic,strong) CALayer *savedLayerMask;
@property(nonatomic,assign) BOOL savedClips;
@property(nonatomic,assign) CGFloat savedCorner;
@property(nonatomic,strong) UIImage *lastArt;
@property(nonatomic,assign) CGFloat spinSpeed;
@property(nonatomic,assign) BOOL spinRev;
/* 2.9.74: 这颗玻璃是否经历过"小岛↔展开"的半途(过渡区)。
   经历过 → 它已经淡到 0, 收缩态里就**保持隐藏**, 不走 teardown
   (还原系统层就是那块"多出来的蒙版"); 没经历过(冷启动/切歌残留) → 照旧拆。 */
@property(nonatomic,assign) BOOL wasMid;
@end

static char kDIActivityMaskState;   /* Tweak.mm:17120 原样 */

/* Tweak.mm:6190 原样 */
static NSString *diMaskCurrentPathV2(void) {
    NSArray<NSString *> *list = diMaskListAssets();
    if (!list.count) return nil;
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("diAlbumMaskAsset"), (__bridge CFStringRef)kDomain));
    NSString *sel = [v isKindOfClass:NSString.class] ? v : nil;
    if ([sel isEqualToString:@"__none__"]) return nil;
    /* 2.7.42: 选了就必须用选中的那张。旧版在"选中项不在列表里"(文件被改名/删除/
       列表顺序变了) 时静默退回 list.firstObject —— 用户看到的就是"换素材没效果,
       还是显示原来那张"。现在只在真正没选过(sel 为空)时才用第一张。 */
    if (sel.length) {
        if ([list containsObject:sel]) return [kMaskDir stringByAppendingPathComponent:sel];
        return nil;   /* 选中的文件不在了: 不遮罩, 也不偷偷换成别的 */
    }
    return [kMaskDir stringByAppendingPathComponent:list.firstObject];
}

/* Tweak.mm:6159 原样 */
static UIImage *diMaskAlphaCached(NSString *path) {
    static NSString *cKey = nil;      /* 2.7.43: 路径+mtime+大小 组合指纹 */
    static UIImage *cImg = nil;
    static NSLock *cLock = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cLock = [NSLock new]; });
    [cLock lock];
    UIImage *res = nil;
    @try {
        NSDictionary *at = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
        NSDate *md = at[NSFileModificationDate];
        unsigned long long sz = [at[NSFileSize] unsignedLongLongValue];
        double stamp = md ? md.timeIntervalSince1970 : 0;
        /* 2.7.43: 只用 mtime 不够 —— 同名文件快速覆盖时秒级 mtime 可能相同,
           用户看到的就是"换素材还是原来那张"。这里把 大小 也并进指纹。 */
        NSString *key = [NSString stringWithFormat:@"%@|%.3f|%llu", path, stamp, sz];
        if (cImg && [cKey isEqualToString:key]) {
            res = cImg;
        } else {
            UIImage *raw = [UIImage imageWithContentsOfFile:path];
            res = diShapeFromLuma(raw);
            cImg = res; cKey = [key copy];
            DLog(@"遮罩转换: %@ %dx%d (%.0f字节) → 蒙版 %@", path.lastPathComponent,
                 (int)raw.size.width, (int)raw.size.height, (double)sz, res ? @"成功" : @"失败");
        }
    } @catch (__unused NSException *e) { res = nil; }
    [cLock unlock];
    return res;
}

/* Tweak.mm:6041 原样 */
static UIImage *diShapeFromLuma(UIImage *src) {
    if (!src) return nil;
    @autoreleasepool {
        CGImageRef cg = src.CGImage;
        if (!cg) return nil;
        size_t W = CGImageGetWidth(cg), H = CGImageGetHeight(cg);
        if (W < 4 || H < 4 || W > 6000 || H > 6000) return nil;

        /* 降采样到 256 做分析(够判形状, 快) */
        size_t w = 256, h = 256, bpr = w * 4;
        NSMutableData *buf = [NSMutableData dataWithLength:bpr * h];
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(buf.mutableBytes, w, h, 8, bpr, cs,
                                                kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        if (!ctx) { CGColorSpaceRelease(cs); return nil; }
        CGContextSetBlendMode(ctx, kCGBlendModeCopy);
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
        CGContextRelease(ctx);
        CGColorSpaceRelease(cs);

        unsigned char *px = (unsigned char *)buf.mutableBytes;
        size_t total = w * h;

        /* ① 自带透明 */
        NSInteger transparent = 0;
        for (size_t i = 0; i < total; i += 4) if (px[i + 3] < 200) transparent++;
        BOOL hasAlpha = (transparent * 100 > (NSInteger)total * 3);

        /* 2.7.27: 不透明图改用 Otsu 自动阈值, 不再拿"四角亮度"当背景。
           四角法在素材四角恰好落在形状里 / 素材是渐变或照片时会彻底判反,
           255 号日志那张 Mask.png 就是这样被判成"整张都是形状"的。 */
        unsigned char *lumBuf = (unsigned char *)malloc(total);
        if (!lumBuf) return nil;
        for (size_t i = 0; i < total; i++) {
            unsigned char *q = px + i * 4;
            unsigned char a = q[3];
            unsigned int r = q[0], g = q[1], b = q[2];
            if (a > 0 && a < 255) {
                r = MIN(255u, r * 255u / a);
                g = MIN(255u, g * 255u / a);
                b = MIN(255u, b * 255u / a);
            }
            lumBuf[i] = (unsigned char)(0.299 * r + 0.587 * g + 0.114 * b + 0.5);
        }

        /* 两种极性各算一次覆盖率, 取更"像一个形状"的那张:
             · 亮底暗形(白底黑圆) → 暗的那块是形状
             · 暗底亮形(黑底白圆) → 亮的那块是形状
           形状覆盖率通常在 20%~70%, 所以挑离 0.35 最近的那一侧。 */
        unsigned char thr = hasAlpha ? 128 : diOtsuThreshold(lumBuf, total);
        NSInteger cntBright = 0, cntAlpha = 0;
        for (size_t i = 0; i < total; i++) {
            if (lumBuf[i] > thr) cntBright++;
            if (px[i * 4 + 3] >= 128) cntAlpha++;
        }
        double covBright = (double)cntBright / (double)total;
        double covAlpha = (double)cntAlpha / (double)total;
        BOOL brightIsShape;
        if (hasAlpha) {
            brightIsShape = (lumBuf[0] > thr);   /* 有 alpha 时极性只影响日志, 实际用 alpha */
        } else {
            brightIsShape = (fabs(covBright - 0.35) <= fabs((1.0 - covBright) - 0.35));
        }

        /* 生成输出: 形状处 alpha=255(实), 背景处 alpha=0(透) */
        NSInteger solid = 0;
        for (size_t i = 0; i < total; i++) {
            unsigned char *q = px + i * 4;
            unsigned char outA;
            if (hasAlpha) {
                outA = q[3];                               /* ① 原 alpha */
            } else {
                unsigned int d = (unsigned int)labs((int)lumBuf[i] - (int)thr);
                BOOL isShape = brightIsShape ? (lumBuf[i] > thr) : (lumBuf[i] <= thr);
                if (!isShape) outA = 0;
                else if (d >= 20) outA = 255;
                else outA = (unsigned char)(d * 255 / 20);
            }
            if (outA >= 128) solid++;
            /* 2.7.47: 预乘格式的正确写法 —— RGB = alpha × 白 = alpha。
               绝不能写 255(会被 clamp) 也不能保留源像素(预乘后可能 > alpha)。 */
            q[0] = q[1] = q[2] = outA;
            q[3] = outA;
        }
        free(lumBuf);

        gDiMaskCoverage = hasAlpha ? covAlpha : ((double)solid / (double)total);
        gDiMaskHasAlpha = hasAlpha;
        gDiMaskThreshold = thr;
        gDiMaskBrightIsShape = brightIsShape;

        /* ===== 2.7.47: 输出用**预乘 RGBA** + RGB=alpha =====

           历史铁证:
             · 2.7.42~44 输出预乘图 → 用户**看到过形状**(贴上了), 说明这条格式 CA 认;
             · 2.7.45 换成非预乘上下文 → CGBitmapContextCreate 返回 NULL → 遮罩整个没了;
             · 2.7.46 换成 alpha-only 单通道图 → 生成成功、mask 也挂上了, 但 CA 对
               alpha-only contents 不做裁剪(276 日志: 回读 掩码=DriftIslandAlbumMask,
               画面毫无变化) → 还是没有遮罩。
           所以回到"确实显示过形状"的预乘格式, 像素按预乘的正确写法填:
           RGB = alpha × 白 = alpha 本身。分析照旧, 输出不再换格式。 */
        CGColorSpaceRef cs2 = CGColorSpaceCreateDeviceRGB();
        CGContextRef o = CGBitmapContextCreate(px, w, h, 8, bpr, cs2,
                                               kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(cs2);
        CGImageRef ocg = o ? CGBitmapContextCreateImage(o) : NULL;
        if (o) CGContextRelease(o);
        if (!ocg) return nil;
        UIImage *res = [UIImage imageWithCGImage:ocg scale:1.0 orientation:src.imageOrientation];
        CGImageRelease(ocg);
        return res;
    }
}

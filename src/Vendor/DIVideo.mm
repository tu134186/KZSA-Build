#import "DICompat.h"

/* ============================================================================
 * 本文件代码【逐字照抄】自「漂流岛 DriftIsland v3.2.90」，未做任何修改。
 *   项目：abgg332/driftisland-pub      作者：独白
 *   来源：Tweak.mm（按功能切成 15 块，每块前标原始行号）
 * 只有三处是 KZSA 加的，都不在照抄范围内：
 *   1. 顶部 #import    2. 每块的行号注释    3. 文件末尾的桥接函数
 * ========================================================================== */

/* ===== 照抄自 Tweak.mm 第 874~887 行：素材路径 / 录屏岛宿主 diRecIslandHost ===== */
static UIView *diRecIslandHost(void) {
    if (!hostTable) return nil;
    UIView *found = nil, *visibleFound = nil;
    for (UIView *h in hostTable) {
        if (!h || h.isHidden || h.window == nil) continue;
        CGFloat w = h.bounds.size.width, hh = h.bounds.size.height;
        if (w >= 30 && w <= 45 && hh >= 30 && hh <= 45 && fabs(w - hh) < 3) {
            if (!found) found = h;
            CALayer *pl = h.layer.presentationLayer;
            if (pl && h.alpha > 0.05 && !CGRectIsEmpty(pl.bounds)) { visibleFound = h; break; }
        }
    }
    return visibleFound ?: found;
}

/* ===== 照抄自 Tweak.mm 第 892~931 行：录屏槽位 diRecSlotRect ===== */
static CGRect diRecSlotRect(UIView *island, BOOL onRight, UIView **outAcc) {
    if (outAcc) *outAcc = nil;
    if (!island) return CGRectZero;
    NSMutableArray<UIView *> *accs = [NSMutableArray array];
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:island];
    int guard = 0;
    while (stack.count && guard++ < 300) {
        UIView *v = stack.firstObject; [stack removeObjectAtIndex:0];
        if ([NSStringFromClass(v.class) isEqualToString:@"_SAUIProvidedViewContainerView"]) {
            [accs addObject:v];
            continue;
        }
        for (UIView *s in v.subviews) [stack addObject:s];
    }
    [accs sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return a.frame.origin.x < b.frame.origin.x ? NSOrderedAscending : NSOrderedDescending;
    }];
    UIView *target = nil;
    if (accs.count > 1) target = onRight ? accs.lastObject : accs.firstObject;
    else if (accs.count == 1) target = onRight ? nil : accs.firstObject;  // 单个 accessory 视为左侧圆点
    if (outAcc) *outAcc = target;

    CGSize bs = island.bounds.size;
    /* 实测回退几何(2.2.45 dump): 左点 accessory = {8.67, 8.67, 22, 22} */
    CGFloat accH = bs.height * 0.56, accY = bs.height * 0.22;
    CGFloat accLX = bs.width * 0.22, accW = bs.width * 0.56;
    CGFloat rightX = bs.width * 0.5;
    if (target) {
        CGRect tf = [island convertRect:target.frame fromView:target.superview];
        if (onRight) {
            if (tf.origin.x >= 0 && tf.origin.x < bs.width) rightX = tf.origin.x;
            if (tf.size.height >= 1) { accH = tf.size.height; accY = tf.origin.y; }
        } else {
            if (tf.size.width >= 1) { accLX = tf.origin.x; accY = tf.origin.y; accW = tf.size.width; accH = tf.size.height; }
        }
    }
    return onRight
        ? CGRectMake(rightX, accY, MAX(bs.width - rightX, bs.width * 0.2), accH)
        : CGRectMake(accLX, accY, accW, accH);
}

/* ===== 照抄自 Tweak.mm 第 934~942 行：录屏素材 recVideoPath ===== */
static NSString *recVideoPath(void) {
    if (!recOn) return nil;
    NSArray<NSString *> *rlist = cachedRecMaterials();
    if (!rlist.count) return nil;
    NSInteger ridx = recIdx;
    if (ridx < 0) ridx = 0;
    if (ridx >= (NSInteger)rlist.count) ridx = rlist.count - 1;
    return [kMaterialDir stringByAppendingPathComponent:rlist[ridx]];
}

/* ===== 照抄自 Tweak.mm 第 944~952 行：素材选择 materialPathFor ===== */
static NSString *materialPathFor(BOOL expanded) {
    NSArray<NSString *> *list = cachedMaterials();
    if (!list.count) return nil;
    NSInteger idx = expanded ? expandIdx : smallIdx;
    if (expanded ? !expandOn : !smallOn) return nil; // 对应形态的开关关闭 → 不显示视频
    if (idx < 0) idx = 0;
    if (idx >= (NSInteger)list.count) idx = list.count - 1;
    return [kMaterialDir stringByAppendingPathComponent:list[idx]];
}

/* ===== 照抄自 Tweak.mm 第 957~961 行：颜色模式 diColorModeCompose ===== */
static int diColorModeCompose(int raw, BOOL flow) {
    if (raw == 0) return 0;
    if (raw >= 2) return 2;
    return flow ? 2 : 1;
}

/* ===== 照抄自 Tweak.mm 第 1619~1627 行：DIVideoView 接口 ===== */
@interface DIVideoView : UIView
@property (nonatomic, strong) AVQueuePlayer *player;
@property (nonatomic, strong) AVPlayerLooper *looper;
@property (nonatomic, copy) NSString *currentPath;
@property (nonatomic, strong) CADisplayLink *syncLink;
@property (nonatomic, assign) BOOL expandedLayer; // YES=展开层(播展开素材), NO=小岛层
@property (nonatomic, assign) BOOL edgeLayer;   // 2.2.59: 边框流光层(自己管几何, 不参与主同步)
@property (nonatomic, assign) BOOL circleLayer; // 2.9.13: 录屏圆圈层(贴录屏指示岛圆点那一格, 不做整岛同步)
@end

/* ===== 照抄自 Tweak.mm 第 1657~1668 行：音频会话 setupAudioSession ===== */
static void setupAudioSession(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSError *err = nil;
        BOOL ok = [[AVAudioSession sharedInstance]
                   setCategory:AVAudioSessionCategoryAmbient
                   withOptions:AVAudioSessionCategoryOptionMixWithOthers
                         error:&err];
        DLog(@"音频会话(Ambient+混音, 仅设类别不激活): %@ %@",
             ok ? @"成功" : @"失败", err ? err.localizedDescription : @"");
    });
}

/* ===== 照抄自 Tweak.mm 第 1720~1773 行：音量岛识别 diIsVolumeIsland ===== */
static BOOL diIsVolumeIsland(UIView *host) {
    if (!host) return NO;
    /* CPU 优化: 结果缓存 + 0.25秒限频重扫(宿主释放后弱读 nil 自动重扫) */
    static __weak UIView *wHost; static BOOL cachedResult; static CFAbsoluteTime tScan;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    __strong UIView *cached = wHost;
    if (cached == host && now - tScan < 0.25) return cachedResult;
    BOOL found = NO;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:host];
    int guard = 0;
    /* 2.6.28: iOS16 音量岛内部视图类名里根本没有 "olume"(219 日志 0 命中, 所以音量条一直
       被视频层盖住缩不回去)。判据改成三条并集:
         ① 类名含 Volume / Slider / HUD  (老系统/其他版本)
         ② 树里出现 UISlider / MPVolumeView / 圆点滑条控件
         ③ 几何特征: 岛内有 ≥2 个"细长横条"(音量/亮度档位), 或者细横条宽度比基线
            缩短了 ≥15%(2.6.30 新增: 缩回过程本身就是要拦的时机)
       2.6.30 关键修正: 219/220 日志里 0 命中说明连"细横条"都没抓到 —— 因为 iOS16 的
       音量档位条宽度会随音量变化, 静态阈值(>=60pt)在低音量时抓不到。现在改成:
       先记一个"最宽细横条"基线, 之后只要出现比基线短 15% 以上的细横条, 就认定
       这是"正在缩回的音量条" → 立刻禁挂。 */
    static CGFloat gThinMaxW = 0;   /* 本宿主历史上见过的最宽细横条 */
    NSInteger thinBars = 0;
    CGFloat thinMaxW = 0, thinMinH = 99;
    while (stack.count && guard++ < 600) { // 深度防御: 节点数上限防异常树
        UIView *v = stack.firstObject; [stack removeObjectAtIndex:0];
        NSString *cn = NSStringFromClass(v.class);
        if ([cn containsString:@"olume"] || [cn containsString:@"Volume"] ||
            [cn containsString:@"Slider"] || [cn containsString:@"HUD"]) { found = YES; break; }
        if ([v isKindOfClass:UISlider.class]) { found = YES; break; }
        if ([cn containsString:@"MPVolume"]) { found = YES; break; }
        CGSize b = v.bounds.size;
        if (b.height >= 1.5 && b.height <= 8.0 && b.width >= 20.0) {
            thinBars++;
            if (b.width > thinMaxW) thinMaxW = b.width;
            if (b.height < thinMinH) thinMinH = b.height;
        }
        for (UIView *s in v.subviews) [stack addObject:s];
    }
    if (!found && thinBars >= 2) found = YES;   /* 多条细横条 = 音量/亮度档位条 */
    /* 2.6.30: 单条细横条 + 宽度明显缩水 → 判定为正在缩回的音量条 */
    if (!found && thinBars >= 1) {
        if (thinMaxW > gThinMaxW) gThinMaxW = thinMaxW;
        if (gThinMaxW > 60.0 && thinMaxW < gThinMaxW * 0.85) {
            found = YES;
            DLog(@"音量岛识别(缩回): 细横条 %.0f→%.0fpt 缩水%.0f%% → 禁挂视频",
                 gThinMaxW, thinMaxW, (1.0 - thinMaxW / gThinMaxW) * 100);
        }
    }
    if (found && !cachedResult) DLog(@"音量岛识别: 宿主%@ %.0fx%.0f 细横条=%ld → 禁挂视频",
                                     NSStringFromClass(host.class), host.bounds.size.width,
                                     host.bounds.size.height, (long)thinBars);
    wHost = host; cachedResult = found; tScan = now;
    return found;
}

/* ===== 照抄自 Tweak.mm 第 1820~2170 行：DIVideoView 实现 ===== */
@implementation DIVideoView {
    NSInteger _missCount; // 连续不可见帧计数, 攒够才暂停 displayLink(防瞬时抖动误停)
    NSInteger _idleFrames; // 2.8.4: 几何静止帧计数, 攒够把贴合循环降到 30fps 省电
    NSInteger _stallCount; // 播放器起不来计数: 攒够自动重载素材, 保证无限循环不被打断
    BOOL _bgFiltered; // 2.2.11: 本层被"通知不使用视频背景"过滤(隐藏原因非形态切换)
}

+ (Class)layerClass { return AVPlayerLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _player = [[AVQueuePlayer alloc] init];
        _player.actionAtItemEnd = AVPlayerActionAtItemEndNone;
        _player.muted = YES; // 永远静音
        setupAudioSession(); // 2.3.2: Ambient+MixWithOthers, 只设类别不激活(不抢其他 App 音频)
        if ([_player respondsToSelector:@selector(setPreventsDisplaySleepDuringVideoPlayback:)]) _player.preventsDisplaySleepDuringVideoPlayback = NO; // 不阻止自动息屏
        AVPlayerLayer *l = (AVPlayerLayer *)self.layer;
        l.player = _player;
        l.videoGravity = AVLayerVideoGravityResizeAspectFill;
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = YES;
        // 逐帧同步: 岛收缩/展开是系统动画, 每帧把视频对齐到岛的实时呈现尺寸, 永不露底
        _syncLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(syncFrameToHost)];
        _syncLink.preferredFramesPerSecond = 60; // CPU 优化: ProMotion 120Hz 降到 60(贴合够用, 转码负担减半)
        [_syncLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    return self;
}

// 每帧: 帧贴合始终进行(即使本层非当前形态, 切换瞬间 frame 已就位), 显示/播放只属于本形态层
// 无岛活动时两层连续 20 帧不可见才暂停循环(省电); 岛可见期间循环保持活跃
- (void)syncFrameToHost {
    if(gScreenOff328 || gLocked){self.syncLink.paused=YES;[self.player pause];return;}
    UIView *host = self.superview;
    if (!host || host.window == nil) {
        _syncLink.paused = YES;
        /* 2.8.48: 未挂岛(含解锁预载的待命层)也必须停播 —— 否则 loadVideo 里的
           延迟补播会让播放器空转解码, 白耗电。 */
        if (self.player.timeControlStatus != AVPlayerTimeControlStatusPaused) [self.player pause];
        return;
    }
    /* 2.2.59: 边框流光层 —— 几何完全由 diApplyEdgeGlow 自己算(mask 环 + 缩放),
       绝不能走下面的主同步(那会把 frame 改成宿主 bounds, 并把 mask 顶掉),
       所以这里只做"播放/隐藏"两件事。 */
    if (self.edgeLayer) {
        /* 2.2.62: 独立浮层 —— host 是 window, 岛从关联对象取, 每帧跟踪其位置 */
        UIView *island = objc_getAssociatedObject(self, "diEdgeIsland");
        BOOL show = enabled && smallEdgeOn && island && island.window
                 && island.bounds.size.width > 8 && self.currentPath.length > 0;
        if (self.hidden == show) self.hidden = !show;
        if (show) {
            if (!CATransform3DIsIdentity(self.layer.transform))
                self.layer.transform = CATransform3DIdentity;
            if (self.player.timeControlStatus != AVPlayerTimeControlStatusPlaying) [self.player play];
            diEdgeGeometry(self, island);        /* 每帧贴合岛的位置/尺寸 */
            if (self.superview && self.superview.subviews.lastObject != self)
                [self.superview bringSubviewToFront:self];   /* 永远最顶层 */
        } else if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) {
            [self.player pause];
        }
        return;
    }
    /* 2.9.13: 录屏素材层 —— 挂到**录屏指示岛**(方形 ~39×39)里, 贴左侧圆点 accessory
       的真实矩形。判据: 开关开 + 系统在录屏 + 宿主链上确实存在方形指示岛。 */
    if (self.circleLayer) {
        UIView *island = diRecIslandHost();
        BOOL onRec = NO;
        if (island) {
            for (UIView *p = host; p; p = p.superview) if (p == island) { onRec = YES; break; }
            if (!onRec) {   /* 宿主是胶囊、指示岛在它内部时反向判定 */
                NSMutableArray<UIView *> *st = [NSMutableArray arrayWithObject:host];
                int g0 = 0;
                while (st.count && g0++ < 300) {
                    UIView *v = st.firstObject; [st removeObjectAtIndex:0];
                    if (v == island) { onRec = YES; break; }
                    for (UIView *s in v.subviews) [st addObject:s];
                }
            }
        }
        UIView *acc = nil;
        CGRect slot = (onRec ? diRecSlotRect(island, NO, &acc) : CGRectZero);
        BOOL show = enabled && recOn && !diRecordEyeXOwnsIndicator363() && diIsScreenRecording() && onRec && slot.size.width > 2;
        /* 2.9.16 诊断: 只在 show 翻转时打一条, 用来确认"挂上了但没显示"卡在哪一步 */
        {
            static int sPrevShow = -1; static CFAbsoluteTime sT;
            CFAbsoluteTime n = CFAbsoluteTimeGetCurrent();
            if ((int)show != sPrevShow && n - sT > 0.5) {
                sT = n; sPrevShow = (int)show;
                RLog(@"[录屏] show=%d 岛=%@ slot=%@ acc=%@ 本层=%@ hidden=%d 原生可见=%d 播放器=%ld",
                     (int)show, island ? NSStringFromClass(island.class) : @"无",
                     NSStringFromCGRect(slot),
                     acc ? NSStringFromClass(acc.class) : @"无",
                     NSStringFromCGRect(self.frame), (int)self.hidden,
                     acc.layer ? (int)!acc.layer.isHidden : -1,
                     (long)self.player.timeControlStatus);
            }
        }

        /* 2.9.17: 不再隐藏原生指示层 —— 361 反馈"系统的东西不显示了"。
           素材层只是垫底的背景图层(insertSubview atIndex:0), 原生圆点/倒计时
           照常画在素材上面, 与音乐岛"素材只当背景、不碰原生"同一思路。 */

        if (show) {
            /* 素材大小直接算 frame(不用 layer.transform —— AVPlayerLayer 会在设 frame 时
               重写 transform, 之前那样调完就还原)。绕 slot 中心按 recScale 缩放。 */
            CGFloat s = recScale;
            CGRect sc2 = slot;
            sc2.size.width  = slot.size.width  * s;
            sc2.size.height = slot.size.height * s;
            sc2.origin.x = slot.origin.x + (slot.size.width  - sc2.size.width)  * 0.5;
            sc2.origin.y = slot.origin.y + (slot.size.height - sc2.size.height) * 0.5;
            if (!CGRectEqualToRect(self.frame, sc2)) self.frame = sc2;
            CGFloat cr2 = sc2.size.height * 0.5;
            if (fabs(self.layer.cornerRadius - cr2) > 0.5) self.layer.cornerRadius = cr2;
            if (!CATransform3DIsIdentity(self.layer.transform))
                self.layer.transform = CATransform3DIdentity;
            NSString *want = recVideoPath();
            if (want && ![want isEqualToString:self.currentPath]) {
                [self loadVideo:want];
                DLog(@"录屏素材: 加载 %@ (slot=%@)", want.lastPathComponent, NSStringFromCGRect(slot));
            }
        }
        if (self.hidden == show) self.hidden = !show;
        if (show && self.player.timeControlStatus != AVPlayerTimeControlStatusPlaying
                  && self.player.timeControlStatus != AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate
                  && self.currentPath) [self.player play];
        if (!show && self.player.timeControlStatus != AVPlayerTimeControlStatusPaused) [self.player pause];
        return;
    }
    if (self.expandedLayer == NO) { /* 小岛/展开层通用走主同步 */ }
    CALayer *pl = host.layer.presentationLayer;    // 帧贴合: 对齐宿主实时呈现值(动画插值), 外扩2pt覆盖取整边缘缝隙
    CGRect b = pl ? pl.bounds : host.bounds;
    b = CGRectInset(b, -2, -2);
    /* 2.8.4 功耗: 动态帧率 —— 岛静止 1 秒后贴合循环降到 30fps(省一半 CPU/功耗),
       几何一动(展开/收起/移动/动画中)立即回 60fps, 流畅性不受影响 */
    if (!CGRectEqualToRect(self.frame, b)) {
        self.frame = b;
        _idleFrames = 0;
        if (_syncLink.preferredFramesPerSecond != 60) _syncLink.preferredFramesPerSecond = 60;
    } else if (++_idleFrames > 60 && _syncLink.preferredFramesPerSecond != 30) {
        _syncLink.preferredFramesPerSecond = 30;   /* 60fps 下约 1 秒无几何变化 */
    }
    CGFloat cr = pl ? pl.cornerRadius : host.layer.cornerRadius;
    if (self.layer.cornerRadius != cr) self.layer.cornerRadius = cr;
    /* 视频也响应"素材大小/左右偏移/上下偏移"滑杆(默认 1/0/0 时恒等不作用); 帧率速度映射为播放速率 */
    {
        CGFloat sc = animScale, ox = animOffsetX, oy = animOffsetY;
        CATransform3D t = CATransform3DIdentity;
        if (sc != 1 || ox != 0 || oy != 0) {
            t = CATransform3DMakeScale(sc, sc, 1);
            t = CATransform3DTranslate(t, ox, oy, 0);
        }
        if (!CATransform3DEqualToTransform(self.layer.transform, t)) self.layer.transform = t;
    }
    BOOL hostVisible = enabled && !gLocked && !host.isHidden && host.alpha > 0.05 && host.bounds.size.width > 2;
    /* 僵尸岛防御: 音量岛等临时岛关闭后宿主属性可能仍"可见"但已不在渲染树(presentationLayer 为空),
       我们挂的视频层会冻结在最后一帧卡在屏幕上(音量回落不消失的根因) → 强制隐藏 */
    if (!host.layer.presentationLayer && host.superview) {
        if (!self.hidden) { self.hidden = YES; DLog(@"僵尸岛宿主检测: 强制隐藏视频层(防音量岛回落卡屏)"); }
        if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause];
        return;
    }
    /* 2.2.11: 通知背景过滤(每帧复核 → 开关一改立即生效, 不用注销)。
       胶囊容器/宿主被标记为"通知岛" → 本窗口视频层全部隐藏; 标记由 applyNotifyStyle 写入。 */
    if (notifyBgOff) {
        BOOL notif = [objc_getAssociatedObject(host, &kCapIsNotif) boolValue]
                  || [objc_getAssociatedObject(host, &kHostIsNotif) boolValue];
        if (notif) {
            if (!self.hidden) self.hidden = YES;
            if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause];
            if (!_bgFiltered) { _bgFiltered = YES; DLog(@"通知背景过滤: 视频层隐藏 (宿主=%@)", NSStringFromClass(host.class)); }
            return;
        }
        _bgFiltered = NO;
    } else if (_bgFiltered) {
        _bgFiltered = NO; // 开关刚关: 放开隐藏, 由下面的形态判定接管
    }
    if (!hostVisible) {
        if (!self.hidden) self.hidden = YES;
        if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause];
        if (++_missCount > 10) _syncLink.paused = YES; // 岛彻底消失后很快停循环
        return;
    }
    _missCount = 0;
    /* 2.6.6: 小岛层必须有"音乐岛结构特征"才显示 —— 只看尺寸会在充电/人脸岛弹出动画的
       中间帧误判(闪一下帧率再消失)。这里要求宿主内存在 407x488 级别的跨进程内容层,
       且连续 2 帧成立才显示(去掉 1 帧的过渡误差), 一旦不成立立即隐藏(无延时)。
       2.8.22: needShape 从"本岛是音乐岛 或 窗口里还有别的音乐岛"收紧成
       "本岛就是音乐岛"。旧写法的第二子句会把放歌时后出现的充电/人脸岛一起连坐
       —— 那些岛没有 407x488 内容层, 小岛背景视频被整层毙掉(292 反馈
       "人脸解锁 充电岛背景不显示")。过渡交接的抢占由选主逻辑负责, 不劳这道判官。 */
    if (!self.expandedLayer) {
        static CFAbsoluteTime tMine;
        BOOL musicShape = NO;
        {
            NSMutableArray<CALayer *> *stk = [NSMutableArray arrayWithObject:host.layer];
            int g = 0;
            while (stk.count && g++ < 300) {
                CALayer *l = stk.firstObject; [stk removeObjectAtIndex:0];
                if ([NSStringFromClass(l.class) containsString:@"CALayerHost"] &&
                    l.bounds.size.height >= 200 && l.bounds.size.width >= 150) { musicShape = YES; break; }
                for (CALayer *x in l.sublayers) [stk addObject:x];
            }
        }
        BOOL needShape = (gMiniHost == host);
        if (needShape && !musicShape) {
            tMine = 0;
            if (!self.hidden) { self.hidden = YES; if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause]; }
            return;
        }
        if (needShape) {
            if (tMine == 0) tMine = CFAbsoluteTimeGetCurrent();
            else if (CFAbsoluteTimeGetCurrent() - tMine < 0.03) {   /* 需连续成立约 2 帧 */
                if (!self.hidden) { self.hidden = YES; if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause]; }
                return;
            }
        }
    }
    // 形态判定用呈现层高度: 动画收尾才越过阈值
    // 2.8.6 回退: 2.8.4 把 host.bounds 也纳入判定后, 充电/人脸解锁这类宿主模型
    // 尺寸偏高的岛被误判成"展开", 小岛素材层被隐藏(用户反馈: 充电/人脸/退 app
    // 背景都没了)。恢复只用呈现层高度 —— 切换流畅性的收益不值得这个误判。
    CGFloat ph = pl ? pl.bounds.size.height : host.bounds.size.height;
    BOOL expanded = ph > 60; // 小岛高约36, 展开高 51~223
    BOOL mine = (expanded == self.expandedLayer);
    NSString *want = mine ? materialPathFor(expanded) : nil;
    /* 2.6.28: 音量岛先于形态判定处理 —— 音量岛高度 52~72 会被 "ph>60" 误判成展开岛,
       之前小岛层压根走不到拦截分支(219 日志 "音量拦截" 0 次)。这里前置拦掉。
       2.6.30: 去掉 !diFindAudioLayer(host) 前置条件 —— 音量岛出现时音乐岛层可能
       还挂在树上(系统没拆), 旧的与运算直接把拦截整个短路掉, 这就是"音量条还是不缩回"
       的直接原因。现在无条件判定: 只要几何/类名像音量岛, 一律禁挂。 */
    if (diIsVolumeIsland(host)) {
        if (!self.hidden) { self.hidden = YES; DLog(@"音量岛: 撤掉视频层(本层%@)", self.expandedLayer ? @"展开" : @"小岛"); }
        if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause];
        objc_setAssociatedObject(self, &kVolOnce, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    /* 音量岛特征消失 → 本层立即撤掉并销毁(每层各自记账, 不与他人互清) */
    if ([objc_getAssociatedObject(self, &kVolOnce) boolValue]) {
        objc_setAssociatedObject(self, &kVolOnce, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!self.hidden) self.hidden = YES;
        if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause];
        DLog(@"音量岛回落: 撤掉视频层, 让音量条正常缩回");
        return;
    }
    if (want && !self.expandedLayer) {
        /* 2.6.30: 与开头拦截保持一致, 去掉 !isAudio 短路 */
        if (diIsVolumeIsland(host)) want = nil;
    }
    /* 2.9.12: 音量让位窗口 —— 按了音量键之后 4 秒内, 小岛层无条件让位。
       iOS16 的音量 HUD 是独立 HUD 窗口(挂在 CCUIContentModuleContentContainerView 下),
       diIsVolumeIsland 抓不到它。2.9.11 的让位条件是"宿主没有 CALayerHost 音频层",
       可是放歌时这个条件永远不成立 → 视频一直贴着岛 → 岛一直"有内容" → 音量条收不回。
       现在小岛层不看宿主, 直接退出, 岛恢复成纯系统内容, 系统自己按原生节奏淡出。
       展开层保持原判据(宿主无音频层才让位), 免得大岛按音量键时整块黑掉。
       判据每秒最多算一次(diFindAudioLayer 是 300 节点 BFS, 不能每帧跑)。 */
    {
        CFAbsoluteTime vn = CFAbsoluteTimeGetCurrent();
        if (gVolumeUntil > vn) {
            BOOL mustYield = !self.expandedLayer;
            if (!mustYield) {
                static CFAbsoluteTime tAud;
                static BOOL audOK;
                if (vn - tAud > 0.5) { tAud = vn; audOK = (diFindAudioLayer(host) != nil); }
                mustYield = !audOK;
            }
            if (mustYield) {
                if (!self.hidden) {
                    self.hidden = YES;
                    DLog(@"音量让位: 本层%@ 隐藏, 让音量条缩回", self.expandedLayer ? @"展开" : @"小岛");
                }
                if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause];
                return;
            }
        }
    }
    /* 无音乐隐藏开关: 开启且确认没有媒体活动时, 小岛层不显示视频(退出所有app后岛不再挂着视频)。
       判据: 音乐岛音频层(CALayerHost)存在 或 MediaRemote 报告在播 → 有媒体; 两者皆无 → 隐藏。
       (不依赖 mrQueryOK: 部分系统版本 MediaRemote 回调不可用, 靠音频层兜底) */
    if (want && !self.expandedLayer && hideNoMusic) {
        BOOL mediaActive = (diFindAudioLayer(host) != nil) || (mrQueryOK && musicPlaying);
        /* 2.8.48: 用户要求"解锁即加载, 不需要放歌触发" —— 已解锁即视为有素材活动;
           锁屏/息屏仍全停(gLocked=YES 时这里依旧隐藏), 功耗策略不变。 */
        if (!mediaActive && !gLocked) mediaActive = YES;
        if (!mediaActive) want = nil;
    }
    if (mine && want) {
        if (self.hidden) self.hidden = NO;
        if (self.player.timeControlStatus != AVPlayerTimeControlStatusPlaying) {
            [self.player play];
            float spd = (float)(animFPS / 50.0); if (spd < 0.1) spd = 0.1; if (spd > 4) spd = 4; // 帧率速度滑杆映射为视频播放速率(50=原速)
            if (spd > 0 && fabsf(self.player.rate - spd) > 0.01f) [self.player setRate:spd];
            if (++_stallCount > 120) { _stallCount = 0; [self loadVideo:want]; DLog(@"播放器连续2秒起不来, 重载素材: %@", want); } // 看门狗: 约2秒仍不播则重载
        } else {
            _stallCount = 0;
        }
        if (![want isEqualToString:self.currentPath]) [self loadVideo:want];
    } else {
        // 非本形态层: 隐藏+暂停, 但 frame 已在上面持续贴合 → 切换瞬间无缝显示
        if (!self.hidden) self.hidden = YES;
        if (self.player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [self.player pause];
    }
}

- (void)dealloc {
    [_syncLink invalidate];
}

// 频谱动画视图: 序列帧播放(替代视频), 支持帧率/旋转/反转/旋转速度/缩放/XY偏移, 全部由偏好实时驱动
// 区域沿用频谱标定(展开岛右上角), 用呈现层 bounds 实时计算不跑位; 开关关=隐藏(露出系统频谱)

- (void)loadVideo:(NSString *)path {
    self.currentPath = path;
    self.looper = nil;
    [self.player replaceCurrentItemWithPlayerItem:nil];
    if (!path.length) { self.hidden = YES; DLog(@"素材为空: /var/mobile/灵动岛 下没有 mp4/mov/m4v"); return; }
    /* 音频冲突根治: 用 AVMutableComposition 只保留视频轨(剔除音轨)。
       之前 muted=YES 但音轨仍存在, AVPlayer 播放时在 SpringBoard 激活音频会话,
       rootless iOS16.4.1 上打开视频/音乐类 app 会提示"有其他软件使用音频, 自动暂停播放"。
       无音轨 → 播放器完全不碰音频管道, 不激活任何会话, 顺带省掉音频解码 CPU */
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:@{AVURLAssetPreferPreciseDurationAndTimingKey: @YES}];
    AVPlayerItem *item = nil;
    @try {
        AVAssetTrack *vt = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
        if (vt) {
            AVMutableComposition *comp = [AVMutableComposition composition];
            AVMutableCompositionTrack *cv = (AVMutableCompositionTrack *)[comp addMutableTrackWithMediaType:AVMediaTypeVideo preferredTrackID:kCMPersistentTrackID_Invalid];
            if ([cv insertTimeRange:CMTimeRangeMake(kCMTimeZero, asset.duration) ofTrack:vt atTime:kCMTimeZero error:NULL]) {
                item = [AVPlayerItem playerItemWithAsset:comp];
                DLog(@"素材已剥离音轨(纯视频, 不碰音频会话): %@", path.lastPathComponent);
            }
        }
    } @catch (NSException *e) { item = nil; }
    if (!item) item = [AVPlayerItem playerItemWithURL:[NSURL fileURLWithPath:path]]; // 兜底: 剥离失败用原视频
    DLog(@"加载视频: %@", path);
    self.looper = [AVPlayerLooper playerLooperWithPlayer:self.player templateItem:item];
    // 跟随宿主的圆角
    UIView *host = (UIView *)self.superview;
    self.layer.cornerRadius = host ? host.layer.cornerRadius : 0;
    self.player.muted = YES; // 永远静音
    if ([self.player respondsToSelector:@selector(setPreventsDisplaySleepDuringVideoPlayback:)]) self.player.preventsDisplaySleepDuringVideoPlayback = NO; // 不阻止自动息屏
    if (enabled && !gScreenOff328 && !gLocked) {
        [self.player play];
        float spd0 = (float)(animFPS / 50.0); if (spd0 < 0.1) spd0 = 0.1; if (spd0 > 4) spd0 = 4; // 帧率速度滑杆映射为视频播放速率(50=原速)
        [self.player setRate:spd0];
        dispatch_async(dispatch_get_main_queue(), ^{ if(enabled && !gScreenOff328 && !gLocked)[self.player play]; }); // 下一轮再补一次, 防切换素材后偶发暂停
    }
}

@end

/* ===== 照抄自 Tweak.mm 第 3122~3161 行：diFindAudioLayer ===== */
static CALayer *diFindAudioLayer(UIView *host) {
    if (!host) return nil;
    /* CPU 优化: 结果缓存(弱引用) + 0.25秒限频重扫; 层被释放时弱读 nil 自动重扫 */
    static __weak CALayer *wCache; static CFAbsoluteTime tScan;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    __strong CALayer *cached = wCache;
    if (cached && now - tScan < 0.25) {
        /* 2.8.14: 缓存层必须还在这个宿主的树里才算数 —— 展开动画稳定那一刻系统会
           重建门户层, 旧层已脱落但弱引用还活着, 0.25s 内一直返回失效层 →
           掩码挖在没人看的旧层上, 新层没掩码 → 波形闪一帧(用户报的"展开后显示一帧")。
           发现不在树里立刻作废缓存重扫。 */
        CALayer *up = cached;
        while (up && up != host.layer) up = up.superlayer;
        if (up == host.layer) return cached;
        wCache = nil;
    }
    CALayer *found = nil;
    CGFloat hostArea = host.bounds.size.width * host.bounds.size.height;
    NSMutableArray<CALayer *> *stack = [NSMutableArray arrayWithObject:host.layer];
    while (stack.count) {
        CALayer *l = stack.firstObject; [stack removeObjectAtIndex:0];
        for (CALayer *s in l.sublayers) {
            [stack addObject:s];
            if ([NSStringFromClass(s.class) containsString:@"CALayerHost"] && s.frame.size.height > 300) { found = s; break; }
            /* 2.8.15: 系统默认展开岛(285 日志实测 330x72 / 333x65)没有高>300 的
               CALayerHost, App 内容门户是 CAPortalLayer 314x71.3 —— 旧判据对它全不命中,
               展开岛音频开关等于没开(用户原话"展开岛的音频你没有隐藏")。
               按"大面积门户"认它: 面积≥岛面积35% 且宽≥岛宽45%。
               小岛的门户只有 26x22/22x22(面积≈6%), 天然不命中, 各判定不受影响。 */
            if ([NSStringFromClass(s.class) containsString:@"CAPortalLayer"]) {
                CGRect pr = [host.layer convertRect:s.frame fromLayer:s.superlayer];
                if (pr.size.width * pr.size.height >= hostArea * 0.35
                    && pr.size.width >= host.bounds.size.width * 0.45) { found = s; break; }
            }
        }
        if (found) break;
    }
    if (found) { wCache = found; tScan = now; }
    return found;
}

/* ===== 照抄自 Tweak.mm 第 3627~3642 行：diIsNowPlayingHostCached ===== */
static BOOL diIsNowPlayingHostCached(UIView *host) {
    if (!host) return NO;
    static NSMapTable *sCache;   // key=宿主(弱) value=@[time, w, h, result]
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sCache = [NSMapTable weakToStrongObjectsMapTable]; });
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    NSArray *e = [sCache objectForKey:host];
    if (e && now - [e[0] doubleValue] < 0.12
        && fabs(host.bounds.size.width  - [e[1] doubleValue]) < 2.0
        && fabs(host.bounds.size.height - [e[2] doubleValue]) < 2.0) return [e[3] boolValue];
    BOOL result = diIsNowPlayingHost(host);
    if (sCache.count > 8) [sCache removeAllObjects];
    [sCache setObject:@[@(now), @(host.bounds.size.width), @(host.bounds.size.height), @(result)]
               forKey:host];
    return result;
}

/* ===== 照抄自 Tweak.mm 第 7085~7111 行：islandRoot ===== */
static UIView *islandRoot(UIView *v) {
    if(!v)return nil;
    if(diIsIOS17Up()){
        Class element=NSClassFromString(@"SAUIElementView");
        Class singleton=NSClassFromString(@"_SBSystemApertureContainerViewContentView");
        // No geometry-only parent walking on 17: Scaling/RotatingContentView
        // inherit a singleton content contract, including during capture swaps.
        if(element && [v isKindOfClass:element] && !(singleton && [v isKindOfClass:singleton]))return v;
        NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithObject:v];int budget=160;
        while(queue.count && budget-->0){
            UIView *node=queue.firstObject;[queue removeObjectAtIndex:0];
            if(element && [node isKindOfClass:element] && !(singleton && [node isKindOfClass:singleton]))return node;
            for(UIView *child in node.subviews)[queue addObject:child];
        }
        return nil; // never fall back to an arbitrary system layout wrapper
    }
    UIView *best = v;
    CGFloat winW = v.window ? v.window.bounds.size.width : 0;
    CGFloat winH = v.window ? v.window.bounds.size.height : 0;
    for (UIView *p = v.superview; p; p = p.superview) {
        CGFloat w = p.bounds.size.width, h = p.bounds.size.height;
        if (winW > 0 && w >= winW * 0.95) break; // 顶部全屏容器, 停止
        if (winH > 0 && h >= winH * 0.6) break;
        if (w > 40 && h > 20) best = p;          // 岛尺寸: 继续向外, 取最外层
    }
    return best;
}

/* ===== 照抄自 Tweak.mm 第 8531~8542 行：attach ===== */
static void attach(UIView *host) {
    if (!host || host.bounds.size.width < 2 || host.bounds.size.height < 2) return;
    if (!hostTable) hostTable = [NSHashTable weakObjectsHashTable];
    if (![hostTable containsObject:host]) {
        [hostTable addObject:host];
        /* 2.8.22: 记下首次出现的时间戳 —— 放歌时人脸/充电岛后出现,
           "最新出现的岛"优先拿背景视频(音乐岛只管素材/遮罩)。 */
        objc_setAssociatedObject(host, &kHostSeenT,
                                 @(CFAbsoluteTimeGetCurrent()), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DLog(@"记录宿主 host=%@ frame=%@", NSStringFromClass(host.class), NSStringFromCGRect(host.bounds));
    }
}

/* ===== 照抄自 Tweak.mm 第 8547~8552 行：diLayers ===== */
static NSArray *diLayers(DIVideoView *a, DIVideoView *b) {
    NSMutableArray *arr = [NSMutableArray array];
    if (a) [arr addObject:a];
    if (b) [arr addObject:b];
    return arr;
}

/* ===== 照抄自 Tweak.mm 第 9198~9639 行：updateSingleVideo（挂载主逻辑） ===== */
static void updateSingleVideo(UIWindow *win) {
    if (!win) return;
    diRefreshContour();
    DIVideoView *smallV = objc_getAssociatedObject(win, &kWinVideoSmall);
    DIVideoView *expandV = objc_getAssociatedObject(win, &kWinVideoExpand);

    /* 2.9.23: 录屏指示岛要在下面的宿主统计里排掉, 否则小岛素材会挂到
       30~45pt 的方岛上, 把录屏圆点盖住。 */
    UIView *recHostNow = nil;
    /* 2.9.13: 录屏素材层先处理 —— 它挂在独立的"方形录屏指示岛"上, 与小岛胶囊无关。
       放在函数最前面, 避免后面选主为空时提前 return 导致这条路永远走不到。 */
    {
        DIVideoView *recV = objc_getAssociatedObject(win, &kWinVideoRec);
        if (!recV) {
            recV = [[DIVideoView alloc] initWithFrame:CGRectZero];
            recV.circleLayer = YES;
            recV.hidden = YES;
            objc_setAssociatedObject(win, &kWinVideoRec, recV, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        UIView *recHost = enabled ? diRecIslandHost() : nil;
        recHostNow = recHost;
        if (recHost && recHost.window == win && !diRightSatelliteAncestor335(recHost)) {
            if (recV.superview != recHost) {
                [recV removeFromSuperview];
                /* 2.2.56: 垫到指示岛最底层(原生圆点靠"隐藏它的 layer"让位, 不依赖层级) */
                [recHost insertSubview:recV atIndex:0];
                recHost.clipsToBounds = NO;
                static BOOL loggedMount;
                if (!loggedMount) {
                    loggedMount = YES;
                    DLog(@"录屏素材层挂载到指示岛(最底层) %@ %.0fx%.0f",
                         NSStringFromClass(recHost.class), recHost.bounds.size.width, recHost.bounds.size.height);
                }
            }
            if (recHost.subviews.firstObject != recV) [recHost sendSubviewToBack:recV];
            recV.syncLink.paused = NO;
        } else if (recV.superview) {
            [recV removeFromSuperview];
            recV.hidden = YES;
        }
    }

    if (!enabled) {
        for (DIVideoView *v in diLayers(smallV, expandV)) {
            if (v) { v.hidden=YES; v.syncLink.paused=YES; [v.player pause]; }
        }
        return;
    }
    /* ===== 2.8.21: 选主稳定化 =====
       291 反馈: "充电岛也是有些隐藏了""通知的岛背景也会一闪一闪的"。
       根因: 多岛并存(音乐+通知+音量+充电)时 hostTable 是 NSHashTable,
       枚举顺序不稳定, 旧代码"碰到第一个 SBSystemApertureContainerView 就 break",
       每轮(0.25s)可能 break 到不同容器 → 视频/素材/遮罩玻璃在几个岛之间
       搬来搬去(removeFromSuperview + addSubview), 用户看到的就是
       通知岛背景一闪一闪、充电岛视频时有时无("有些隐藏")。
       2.9.15: 现在只剩一个宿主 matRoot = 正在播放的音乐岛, 视频层与素材层都只跟它,
       不再有"最新岛/面积最大岛"这些会漂到通知、充电、来电岛上的分支。 */
    /* 2.9.15: 视频层也只认音乐岛 —— 359 反馈"录屏停止的通知右侧被一块东西挡住"。
       2.8.22 把小岛层挂到"最新出现的岛"(人脸/充电/来电/通知都有份), 于是通知横幅一出现
       就被小岛素材整块铺上, 通知的图标和文字全被盖掉。现在两层都只跟音乐岛
       (matRoot, 已含暂停粘滞); 其他岛 100% 原生, 我们一个像素都不碰。 */
    /* 2.9.15: 视频层也只认音乐岛 —— 359 反馈"录屏停止的通知右侧被一块东西挡住"。
       2.8.22 把小岛层挂到"最新出现的岛"(人脸/充电/来电/通知都有份), 于是通知横幅一出现
       就被小岛素材整块铺上, 通知的图标和文字全被盖掉。现在两层都只跟音乐岛
       (matRoot, 已含暂停粘滞); 其他岛 100% 原生, 我们一个像素都不碰。 */
    /* 2.9.23: 恢复 2.8.78 的宿主统计 —— 2.9.15 为修"通知被遮挡"把这里砍成只认音乐岛,
       结果人脸/充电/退出 App 返回时的岛都没有背景素材了(2.9.16 回退时漏了这一段)。
       现在: 音乐岛管素材(matRoot), 小岛视频层按"最新出现的岛"挑(bestRoot),
       人脸/充电/来电/通知都能拿到背景; 通知可用设置里的"通知背景"开关关掉。 */
    UIView *musicRoot = nil, *newestRoot = nil, *bigRoot = nil, *stickyAlive = nil;
    UIView *musicRootVis = nil;   /* 2.9.61: 可见的音乐岛(形态播报专用) */
    static __weak UIView *sStickyRoot;
    CFAbsoluteTime newestT = 0;
    CGFloat bestA = 0;
    for (UIView *h in hostTable) {
        if (h.window != win || h.isHidden) continue; // 不看 alpha: 岛淡入淡出期间仍要贴合
        if (h.bounds.size.width < 2 || h.bounds.size.height < 2) continue;
        if (recHostNow && h == recHostNow) continue;  // 录屏方岛: 素材归 recV, 小岛层不碰
        if (notifyBgOff) {
            BOOL notif = [objc_getAssociatedObject(h, &kHostIsNotif) boolValue];
            if (!notif) notif = diHostLooksLikeNotification(h, NULL); // 兜底: 通知样式还没跑过
            if (notif) continue;
        }
        UIView *root = islandRoot(h);
        if (!root) continue;
        if (diIsNowPlayingHostCached(root)) {
            if (!musicRoot) musicRoot = root;
            /* 2.9.61: 同一窗口里可能有两组音乐岛容器 —— 可见的那块 + 离屏残留
               (alpha=0 portal 里的 407x198)。播报只认可见那块, 否则 island.plist
               随枚举顺序在 189x37 与 407x197 之间翻面。 */
            if (!musicRootVis && diContainerVisiblyShown(root)) musicRootVis = root;
        }
        if (root == sStickyRoot) stickyAlive = root;
        NSNumber *seen = objc_getAssociatedObject(h, &kHostSeenT);
        CFAbsoluteTime t = seen ? [seen doubleValue] : 0;
        if (t > newestT) { newestT = t; newestRoot = root; }
        CGFloat a = root.bounds.size.width * root.bounds.size.height;
        if (a > bestA) { bestA = a; bigRoot = root; }
    }
    if(diIsIOS17Up()){
        static BOOL reportedHost=NO;
        if(musicRoot && !reportedHost){reportedHost=YES;RLog(@"[岛容器322] 素材限于元素 %@，不向系统单内容包装层添加子视图",NSStringFromClass(musicRoot.class));}
    }
    UIView *matRoot = musicRoot;                                    /* 素材: 只跟音乐岛 */
    /* 2.8.39: 音乐岛瞬断/暂停**粘滞**(308: "展开背景有时候暂停, 播放完就黑屏")。
       根因: 切歌/暂停时 diIsNowPlayingHostCached 断或系统 MediaRemote 报未播放,
       matRoot 置 nil → expandV 被 pause+hidden, 恢复后又重挂, 用户看到
       "暂停一下/黑一下"。背景素材是 DriftIsland 自己的循环视频, 不该跟着
       系统播放状态反复起停 —— 只要**宿主岛还活着**(还在窗口/树上)就一路用,
       只有岛真的消失(切 App/锁屏音乐岛注销)才撤。 */
    static __weak UIView *sStickyMat;
    if (matRoot) {
        sStickyMat = matRoot;
    } else if (sStickyMat && sStickyMat.window == win && sStickyMat.superview) {
        matRoot = sStickyMat;   /* 暂停/切歌/门户重建: 保持原宿主, 素材不断 */
    } else {
        sStickyMat = nil;
    }
    UIView *bestRoot = newestRoot ?: musicRoot ?: (stickyAlive ?: bigRoot);  /* 视频: 最新岛优先 */
    /* 2.8.39: 视频宿主切换宽限 —— smallV 已挂的 root 还活着就别搬
       (removeFromSuperview + insertSubview = 黑一下, 308 "循环播放会黑一下")。
       新 root 只是"更新"(hostTable 枚举顺序/新岛出现)时保持旧的, 2s 宽限。 */
    static __weak UIView *sVideoRoot; static CFAbsoluteTime sVideoT = 0;
    if (bestRoot != sVideoRoot && sVideoRoot && sVideoRoot.window == win && sVideoRoot.superview) {
        if (sVideoT == 0) sVideoT = CFAbsoluteTimeGetCurrent();
        if (CFAbsoluteTimeGetCurrent() - sVideoT < 2.0) bestRoot = sVideoRoot;
        else sVideoT = 0;
    } else {
        sVideoRoot = bestRoot; sVideoT = 0;
    }
    sStickyRoot = bestRoot;
    /* ===== 2.9.55: 17 专用通道 —— 宿主尺寸由 SpringBoard 播报 =====
       17 上 SpringBoard 的遮罩探针整体让位(2.9.47), 没有任何人写 island.plist,
       MRU 只能按头像自己的 bounds 猜形态 —— 展开残留的 66x66 会一直被当成"展开",
       用户看到的就是"切换下一首放大就回不去"。
       这里借已经常驻的宿主扫描把真实尺寸写过去(只 17 执行, 16 一行不加)。 */
    if (diIsIOS17Up()) {
        /* 2.9.61: 播报只认"可见的音乐岛"。旧代码 musicRoot ?: bestRoot 会命中
           离屏残留容器(hostTable 枚举顺序不定), 把 island.plist 翻成"展开":
           展开确认期被打断(展开有时生效)、小岛态被写成展开(缩回变大)。
           找不到可见音乐岛就干脆不写盘, 让旧值自然过期(3 秒) → MRU 按无信号处理。 */
        UIView *pubHost = musicRootVis;
        /* 2.9.66: 暂停粘滞播报 —— 暂停/切歌瞬断时 diIsNowPlayingHostCached 会断开,
           musicRootVis 变 nil, 播报整个停摆, island.plist 停在最后一次的"展开"。
           MRU 读到假展开就一直按 66 铺大玻璃(397: 暂停后小岛 189x37, MRU 仍
           apply 66x66 → 用户"暂停专辑变大")。这里记住上一次可见的音乐岛,
           只要它还活着就继续按它的真实尺寸播报(仅限小岛尺寸, 通知/充电岛不会进来)。 */
        static __weak UIView *sPubHost;
        if (pubHost) {
            sPubHost = pubHost;
        } else if (sPubHost && sPubHost.window == win && !sPubHost.isHidden) {
            CGSize ss = sPubHost.bounds.size;
            if (ss.height >= 24 && ss.height <= 70 && ss.width >= 100 && ss.width <= 236) pubHost = sPubHost;
            else sPubHost = nil;
        }
        if (pubHost) {
            CGSize ps = pubHost.bounds.size;
            /* 2.9.66: 宽度上限按播放态分开 —— 暂停形变会把小岛加宽到 220(播放键换成
               暂停键), 播放中的展开起手不能跟着放宽, 否则展开又会被当小岛。 */
            BOOL playingPub = mrQueryOK ? musicPlaying
                                         : AVAudioSession.sharedInstance.isOtherAudioPlaying;
            BOOL pMini = (ps.height >= 24 && ps.height <= 62
                          && ps.width >= 100 && ps.width <= (playingPub ? 208.0 : 236.0)
                          && ps.width > ps.height * 1.55);
            BOOL pExp = (ps.height >= 120 && ps.height <= 300
                         && ps.width >= 280 && ps.width <= 440);
            diPublishIslandState(ps, pMini, pExp);
        }
    }
    /* 2.9.23 诊断: 宿主切换打一条, 下一份日志能直接确认人脸/充电岛有没有拿到层 */
    {
        static __weak UIView *sLoggedBest;
        if (bestRoot != sLoggedBest) {
            sLoggedBest = bestRoot;
            DLog(@"[小岛视频] 宿主=%@ %.0fx%.0f (最新岛=%@ 音乐岛=%@ 兜底大岛=%@)",
                 bestRoot ? NSStringFromClass(bestRoot.class) : @"无",
                 bestRoot.bounds.size.width, bestRoot.bounds.size.height,
                 newestRoot ? @"是" : @"否", musicRoot ? @"是" : @"否", bigRoot ? @"是" : @"否");
        }
    }
    if (!bestRoot && !matRoot) {
        for (DIVideoView *v in diLayers(smallV, expandV)) {
            if (v && !v.hidden) { v.hidden = YES; if (v.player.timeControlStatus != AVPlayerTimeControlStatusPaused) [v.player pause]; }
        }
        return;
    }

    /* ===== 2.8.19~2.8.22: 分层挂载规则 =====
       289 反馈: "充电的界面你不要去遮挡, 把我充电原有的背景跟显示都没了"、
       "展开岛你做的那个遮挡在电话界面走显示了"、"不让小岛的东西在其他岛显示"。
       根因: 早期版本按"窗口里最大的岛"挑宿主, 来电卡片 / 充电岛 / 展开通知岛
       全都会被选中, 于是视频层、帧率素材层、遮罩玻璃被一起搬过去 ——
       来电那张卡片就被素材整块铺满, 充电岛的原生背景也没了。
       现在拆成两层, 各挂各的宿主(matRoot=音乐岛, bestRoot=最新出现的岛):
         · 小岛背景视频(smallV) → bestRoot: 人脸/充电/来电/通知都有份;
         · 展开素材(expandV) → matRoot: 只给确认的音乐岛(来电/充电的展开卡片
           是 330x72/430x360, 素材一铺就整块盖住, 必须挡);
         · 遮罩玻璃 / 左右帧率素材 / 展开频谱素材 / 原生门户隐藏 → matRoot:
           与 2.8.19 闸门一致, 音乐岛判定用结构特征(左专辑门户+右音频门户),
           来电/充电/通知/音量岛结构完全不符, 一律清场, 100% 原生。 */
    BOOL musicHost = (matRoot != nil);   /* 2.8.22: 素材闸门 = 有没有在放歌的音乐岛 */
    if(!diDirectBackgroundAvailable324()){
    if (!smallV) {
        smallV = [[DIVideoView alloc] initWithFrame:(bestRoot ?: matRoot).bounds];
        smallV.expandedLayer = NO;
        objc_setAssociatedObject(win, &kWinVideoSmall, smallV, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!expandV) {
        expandV = [[DIVideoView alloc] initWithFrame:(bestRoot ?: matRoot).bounds];
        expandV.expandedLayer = YES;
        objc_setAssociatedObject(win, &kWinVideoExpand, expandV, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (DIVideoView *v in diLayers(smallV, expandV)) {
        if (!v) continue;
        /* ===== 2.8.22: 两层各挂各的宿主 =====
           292 反馈"人脸解锁 充电岛背景不显示": 放歌时人脸/充电岛后出现,
           旧逻辑整个 bestRoot 被音乐岛占据, 视频层全在音乐岛上。
           现在: 小岛背景视频(smallV)挂 videoRoot(最新出现的岛, 人脸/充电/
           来电/通知都有份); 展开素材(expandV)仍只给确认的音乐岛(matRoot)。 */
        UIView *target = v.expandedLayer ? matRoot : bestRoot;
        BOOL allow = v.expandedLayer ? (matRoot != nil) : YES;
        if (!allow || !target) {
            if (!v.hidden) v.hidden = YES;
            if (v.player.timeControlStatus != AVPlayerTimeControlStatusPaused) [v.player pause];
            continue;
        }
        if (v.superview != target) {
            [v removeFromSuperview];
            [target insertSubview:v atIndex:0]; // 垫到底层: 文字/图标都在视频之上
            target.clipsToBounds = YES;
            v.frame = target.bounds; // 仅挂载时设初始尺寸; 动画中交给 displayLink
            v.layer.cornerRadius = target.layer.cornerRadius;
            /* 2.8.22: 素材没变就不重载 —— 换岛(音乐岛→充电岛→音乐岛)时旧代码
               整个重建 player item, 背景视频会黑一下再从头播。同路径直接沿用。 */
            NSString *mp = materialPathFor(v.expandedLayer);
            if (![mp isEqualToString:v.currentPath]) [v loadVideo:mp];
            DLog(@"挂载视频层(%@) container=%@ frame=%@ 素材=%@", v.expandedLayer ? @"展开" : @"小岛", NSStringFromClass(target.class), NSStringFromCGRect(target.bounds), mp ?: @"(无)");
        }
        // 关键: 动画进行中不设 frame(打架会闪黑); 仅在暂停唤醒瞬间手动对齐一次
        wakeLayer(v, target);
        if (target.subviews.firstObject != v) [target sendSubviewToBack:v];
    }
    }
    static int dumpCount = 0;
    if (0 && dumpCount < 1 && bestRoot.bounds.size.height > 60) {  /* 2.8.20 功耗: 生产版关闭全层树 dump(每 30s 一次巨量 CPU+日志 IO) */
        dumpCount++;
        __weak UIView *wr = bestRoot;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)2.0 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if (wr && wr.bounds.size.height > 60) {
                DLog(@"===== 岛胶囊 CALayer 层树 dump (展开稳定后) =====");
                dumpLayers(wr.layer, 0);
            }
        });
    }
    /* 2.7.29: 岛全量图层调试日志(开关打开才抓, 内部限频 4s/最多 12 次)。
       收缩态也要抓 —— 专辑遮罩只在小岛生效, 不知道收缩态长什么样就没法排查。 */
    // 频谱帧率动画层: 序列帧播放, 盖在展开岛右上角(跨进程频谱上方), 加在最顶层
    // 开关关/无帧素材: 隐藏本层 → 露出系统频谱(关闭=显示原生频谱)
    DIAnimView *animV = objc_getAssociatedObject(win, &kWinVideoSpec);
    if (!animV) {
        animV = [[DIAnimView alloc] initWithFrame:CGRectZero];
        objc_setAssociatedObject(win, &kWinVideoSpec, animV, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        static BOOL logged;
        if (!logged) { logged = YES; DLog(@"帧率动画层创建, 帧素材=%lu 张 (目录 %@)", (unsigned long)framePaths().count, kFrameDir); }
    }
    if (!musicHost) {
        /* 2.8.19: 非音乐岛(来电/充电/通知)不挂帧率素材层, 已有的一并撤掉 */
        if (animV.superview) [animV removeFromSuperview];
        if (!animV.hidden) animV.hidden = YES;
        animV.link.paused = YES;
    } else {
    if (animV.superview != matRoot) {
        [animV removeFromSuperview];
        [matRoot addSubview:animV]; // 最顶层: 盖住跨进程频谱
        animV.hidden = YES;
    }
    [matRoot bringSubviewToFront:animV]; // 系统布局会把岛内容分支提到最前, 每轮重申动画层在最顶
    }

    /* ---- 2.7.26: 歌词岛两层(2.2.45 原版挂载) 左=专辑位 side0, 右=音频位 side1 ----
       2.7.0 把这两层连同 mini 系列参数一起删了, 设置页的"左侧专辑/右侧音频"开关
       从此没有任何代码去读 —— 这就是用户说的"左右帧率开关都失效"。 */
    static char kWinAnimMini, kWinAnimMiniAudio;
    DIAnimView *miniAnim = objc_getAssociatedObject(win, &kWinAnimMini);
    if (!miniAnim) {
        miniAnim = [[DIAnimView alloc] initWithFrame:CGRectZero];
        miniAnim.miniMode = YES;
        objc_setAssociatedObject(win, &kWinAnimMini, miniAnim, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    DIAnimView *miniAudio = objc_getAssociatedObject(win, &kWinAnimMiniAudio);
    if (!miniAudio) {
        miniAudio = [[DIAnimView alloc] initWithFrame:CGRectZero];
        miniAudio.miniMode = YES;
        miniAudio.side = 1;
        objc_setAssociatedObject(win, &kWinAnimMiniAudio, miniAudio, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    /* 2.9.15: 闸门回到"是不是音乐岛"这一个判据。
       2.9.14 加的尺寸白名单反而把右侧素材自己挡死了: 小岛的音频位经常单独挂在
       37x37 的 accessory 容器上(359 日志有 SBSystemApertureContainerView 36.67x36.67
       @285.67), 宽 37 < 100 被判成"非小岛" → 左右两层每轮都被撤掉, 用户看到的就是
       "小岛右侧的素材都不显示了"。通知岛的问题改用"视频层只挂音乐岛"根治。 */
    BOOL cleanMusic = musicHost;
    for (DIAnimView *mv in @[miniAnim, miniAudio]) {
        /* 2.8.19: 非音乐岛(来电/充电/通知)不挂歌词岛的两层帧率素材 */
        if (!enabled || gRecordingActive || !cleanMusic) {
            if (mv.superview) { [mv removeFromSuperview]; mv.hidden = YES; }
            if (mv.iv.image) mv.iv.image = nil;
            mv.link.paused = YES;
            continue;
        }
        if (mv.superview != matRoot) {
            [mv removeFromSuperview];
            [matRoot addSubview:mv];
            mv.hidden = YES;
            mv.iv.image = nil;
        }
        mv.link.paused = NO;
    }

    /* ---- 2.7.26: 小岛左右原生内容层(专辑/波形)按需隐藏 ----
       帧率素材要盖在原生内容上, 所以对应那一侧的跨进程层必须先藏掉。
       判据: 层的中心 x 在宿主中线哪一侧。只认音乐岛(充电/人脸等岛一律不动)。
       2.8.21 三处修正(291 反馈"打开左侧专辑就整个隐藏了""通知岛背景一闪一闪"):
        ① 闸门从 diMiniMusicActive 改成 musicHost(本函数已算好的音乐岛判定) ——
           diMiniMusicActive 只查"树里有大跨进程层 + 在播", 通知岛的内容门户
           画布也很大, 会被误判成音乐岛, 右侧内容层被藏 → 通知岛一闪一闪;
        ② 藏层必须登记到 gDiOurHiddenLayers(diViewHasVisiblePortal 认登记层为可见) ——
           否则藏掉左专辑门户层后音乐岛判定连锁失败, musicHost=NO, 左右素材
           被一起撤掉, 整个岛空白(死锁);
        ③ 只藏"附件级"小门户(≤64pt) —— 407x489 的跨进程 scene 层里画着整个岛的
           内容(专辑+波形+歌词), 旧代码按左右半边把它也藏了, 同样整岛空白。 */
    {
        static char kHiddenPortals;
        NSMutableArray *found = objc_getAssociatedObject(win, &kHiddenPortals) ?: [NSMutableArray array];
        BOOL wantL = cleanMusic && miniAnimOn && miniAnim.superview && !miniAnim.hidden;
        BOOL wantR = cleanMusic && miniAudioOn && miniAudio.superview && !miniAudio.hidden;
        for (CALayer *l in found) {
            if (l.isHidden) l.hidden = NO;
            diUnmarkLayerHiddenByUs(l);   /* 还原后注销登记: 判定不再把它当可见 */
        }
        if (found.count) [found removeAllObjects];
        if (wantL || wantR) {
            CGFloat halfW = matRoot.bounds.size.width * 0.5;
            NSMutableArray<CALayer *> *stack = [NSMutableArray arrayWithObject:matRoot.layer];
            int guard = 0;
            while (stack.count && guard++ < 300) {
                CALayer *l = stack.firstObject; [stack removeObjectAtIndex:0];
                NSString *cn = NSStringFromClass(l.class);
                BOOL isPortal = [cn containsString:@"CAPortalLayer"] || [cn containsString:@"CALayerHost"];
                if (isPortal && l.bounds.size.width <= 64.0 && l.bounds.size.height <= 64.0) {
                    CGRect r = [matRoot.layer convertRect:l.bounds fromLayer:l];
                    BOOL isAudioSide = (CGRectGetMidX(r) >= halfW);
                    if ((isAudioSide && wantR) || (!isAudioSide && wantL)) {
                        if (!l.isHidden) {
                            l.hidden = YES;
                            diMarkLayerHiddenByUs(l);
                            static CFAbsoluteTime sPhT;
                            if (CFAbsoluteTimeGetCurrent() - sPhT > 4.0) {
                                sPhT = CFAbsoluteTimeGetCurrent();
                                DLog(@"专辑遮罩藏原生门户层: %@ %.0fx%.0f 侧=%@ (岛 %.0fx%.0f)",
                                     cn, l.bounds.size.width, l.bounds.size.height,
                                     isAudioSide ? @"右" : @"左",
                                     matRoot.bounds.size.width, matRoot.bounds.size.height);
                            }
                        }
                        [found addObject:l];
                    }
                }
                for (CALayer *s2 in l.sublayers) [stack addObject:s2];
            }
        }
        objc_setAssociatedObject(win, &kHiddenPortals, found, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    /* 2.6.16: 遮罩层挂载 —— 只做最普通的 addSubview, 不再手动搬 layer。
       v2.6.15 之前的写法是:
           [maskV.layer removeFromSuperlayer];
           [bestRoot.layer insertSublayer:maskV.layer below:albumLayer];
           [bestRoot bringSubviewToFront:maskV];   // 这句又把 layer 挪回去
           [bestRoot sendSubviewToBack:maskV];
       把 UIView 的 layer 手动移出再插入, UIKit 的 subview 索引表就和 layer 树错位了,
       系统下一次布局摸到野指针 → SpringBoard 崩 → 安全模式。这就是"触发安全模式"的根因。
       现在遮罩用普通视图层级(封面图 + maskView), 放在岛容器里最底层即可, 不需要任何 layer hack。 */
    /* 2.6.33: 遮罩探针 —— 只作为"挂在岛容器里的一根天线", 自己不画任何东西。
       真正的蒙版由 DIMaskView.step 以 CALayer 形式挂到原生专辑图层上(albumLayer.mask)。
       这里绝不做 addSubview 之外的任何层级操作, 也绝不 bringSubviewToFront。 */
    static char kWinMask;
    DIMaskView *maskV = objc_getAssociatedObject(win, &kWinMask);
    if (!maskV) {
        maskV = [[DIMaskView alloc] initWithFrame:CGRectZero];
        maskV.hidden = YES;
        objc_setAssociatedObject(win, &kWinMask, maskV, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    /* 2.6.39: 遮罩只覆盖"小岛左侧专辑"那一块 (0,0,h,h), 自己算自己的 frame。
       挂载只做最普通 addSubview + 顶到最上 —— 因为这块玻璃本身就是"专辑的替代品",
       原生专辑被它整个盖住(玻璃内部是不透明的专辑画面), 所以不会出现两份。 */
    /* 2.8.19: 遮罩探针只允许挂在"音乐小岛"上。
       展开岛 / 来电 / 充电 / 通知 一律不挂 —— 之前这个探针按 window 复用、
       跟着 bestRoot 搬来搬去, 上一块玻璃(专辑画面+遮罩)会被原地搬到来电卡片上,
       就是用户 289 说的"展开岛你做的那个遮挡在电话界面走显示了"。
       2.8.22: 探针跟着 matRoot(音乐岛)走, 与"视频挂最新岛"彻底解耦。 */
    /* 2.8.57: 展开态封面实际在跨进程 CALayerHost 内；当前探针只认
       26x22 accessory，会额外叠一张小专辑。未找到真实大专辑前不挂展开探针。 */
    BOOL maskHost = musicHost && matRoot.bounds.size.width <= 240.0
        && matRoot.bounds.size.height <= 62.0;
    if (!maskHost) {
        /* 只隐藏、不 removeFromSuperview —— 拆了 superview 后探针会在下一帧
           判定"宿主没了"而整体 teardown, 把小岛那份缓存(封面/方块/尺寸)一起清掉,
           缩回小岛就得重新扫描两帧, 又会出现一次"方形 → 遮罩"。hidden 的视图
           在任何宿主上都不会画出来, 留着反而能让缩回时第一帧直接按缓存画回去。 */
        if (!maskV.hidden) maskV.hidden = YES;
        maskV.link.paused = YES;
    } else {
    if (maskV.superview != matRoot) {
        [maskV removeFromSuperview];
        [matRoot addSubview:maskV];
        maskV.hidden = YES;
    }
    /* 2.8.21: 玻璃和「左侧专辑」帧率素材都占专辑位。素材开着的时候玻璃让到素材
       下面 —— 否则不透明的玻璃会把素材整个盖住(用户开左侧专辑动画看不到素材)。
       素材不透明 → 素材赢; 素材半透明 → 两者叠加。step 里的 bringSubviewToFront
       有同样的让步(见 DIMaskView.step), 两边保持一致才不会被顶乱。 */
    if (miniAnimOn && miniAnim.superview == matRoot && maskV.superview == matRoot) {
        NSUInteger mi = [matRoot.subviews indexOfObject:miniAnim];
        NSUInteger gi = [matRoot.subviews indexOfObject:maskV];
        if (gi != NSNotFound && mi != NSNotFound && gi > mi) {
            [matRoot insertSubview:maskV belowSubview:miniAnim];
        }
    } else {
        [matRoot bringSubviewToFront:maskV];
    }
    maskV.link.paused = NO;
    }

    if (musicHost) animV.link.paused = NO;
    /* 2.8.19: 音频同步无条件调用 —— 函数内部会判音乐岛, 非音乐岛走"还原"分支,
       把之前挖的洞和被藏的波形放回去(来电/充电界面不能被我们的掩码影响)。
       2.8.22: 跟着 matRoot 跑; 音乐停了(matRoot 没了)对旧岛再跑一次还原,
       否则洞和藏层会留在最后一个音乐岛上。 */
    static __weak UIView *sSpecRoot;
    if (matRoot) { syncNativeSpectrum(matRoot); sSpecRoot = matRoot; }
    else if (sSpecRoot) { gSpecForceNext = YES; syncNativeSpectrum(sSpecRoot); sSpecRoot = nil; }
}


/* ============================================================================
 * 以下为 KZSA 追加的桥接代码（不是漂流岛原文，位于文件末尾，不改动上方任何一行）
 * ========================================================================== */
void DIVendorAttachHost(UIView *host) { if (host) attach(host); }
void DIVendorUpdateWindow(UIWindow *win) { if (win) updateSingleVideo(win); }

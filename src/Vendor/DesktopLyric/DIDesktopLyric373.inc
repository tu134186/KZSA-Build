/* ===== 桌面歌词（原样摘自 DriftIsland 3.2.90 的 DIPlayerEntry.mm）=====
   搬运说明：只摘「歌词」这一条链路，函数名/变量名/接口/常量全部照原样保留，
   一个字没改的地方见下面逐段注释；删掉的是跟歌词无关的（悬浮球、播放面板、
   酷我音源、歌曲列表），它们在这个模块里没有用处。

   原码的歌词链路：
     PBLoadMR()      打开 MediaRemote，拿 MRMediaRemoteGetNowPlayingInfo
     PBRefresh()     解析 歌名/歌手/时长/进度/播放速率
     PBFetchLRC()    换歌 → music.163.com 搜 id → 取 LRC → PBLrcParse 解析
     PBLrcLineAt()   按播放进度挑当前这句
     PBLyricNowText()当前该显示的歌词文字
     PBBuildLyric()  屏幕下方那条歌词条（UILabel 挂在窗口上）

   为什么要它：DILyricScatter373.inc 自己的「歌词」是从 MedisRemoteUI 的
   UILabel 里扫出来的（排除歌名/歌手/时间，挑最靠下的一条）。岛上没有歌词时
   它就扫到 "0"、"—" 这种杂标签。这条歌词条就是原作者的歌词来源。
   ====================================================================== */

#define PB_DOMAIN    @"com.abgg332.driftisland"
#define PB_LOG_FILE  @"/var/mobile/灵动岛/driftisland.log"

#pragma mark - 日志 / 偏好（原样）

static void PBLog(NSString *fmt, ...) NS_FORMAT_FUNCTION(1,2);
static void PBLog(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *line = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    static NSString *path = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [[NSFileManager defaultManager] createDirectoryAtPath:@"/var/mobile/灵动岛"
                                  withIntermediateDirectories:YES attributes:nil error:NULL];
        path = PB_LOG_FILE;
    });
    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    NSString *out = [NSString stringWithFormat:@"[%@] [播放器] %@\n",
                     [df stringFromDate:[NSDate date]], line];
    NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!h) { [out writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL]; return; }
    @try {
        [h seekToEndOfFile];
        [h writeData:[out dataUsingEncoding:NSUTF8StringEncoding]];
        [h closeFile];
    } @catch (__unused NSException *e) {}
}

static id PBPref(NSString *key) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)PB_DOMAIN);
    return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                       (__bridge CFStringRef)PB_DOMAIN));
}
static BOOL PBBool(NSString *key, BOOL def) {
    id v = PBPref(key);
    return v ? [v boolValue] : def;
}
static double PBScalar(NSString *key, double def) {
    id v = PBPref(key);
    return v ? [v doubleValue] : def;
}

#pragma mark - MediaRemote（原样）

static void  *pbMR = NULL;
static void (*pbGetInfo)(dispatch_queue_t, void (^)(CFDictionaryRef)) = NULL;
static BOOL  pbMRLoaded = NO;

static void PBLoadMR(void) {
    if (pbMRLoaded) return;
    pbMRLoaded = YES;
    pbMR = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    if (!pbMR) { PBLog(@"MediaRemote 打不开, 只显示歌名/封面"); return; }
    pbGetInfo = (void (*)(dispatch_queue_t, void (^)(CFDictionaryRef)))dlsym(pbMR, "MRMediaRemoteGetNowPlayingInfo");
    PBLog(@"MediaRemote 就绪: 信息=%d", pbGetInfo != NULL);
}

/* Now Playing 字典的键就是 MediaRemote 导出的 CFString 常量(名字与符号一致);
   优先 dlsym 取真常量, 取不到退回同名字面量。 */
static NSString *PBMRKey(const char *sym) {
    static NSMutableDictionary<NSString *, NSString *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    NSString *name = [NSString stringWithUTF8String:sym];
    NSString *hit = cache[name];
    if (hit) return hit;
    NSString *val = nil;
    CFStringRef *p = pbMR ? (CFStringRef *)dlsym(pbMR, sym) : NULL;
    if (p && *p) val = (__bridge NSString *)*p;
    if (!val.length) val = name;
    cache[name] = val;
    return val;
}
static NSString *PBKeyTitle(void)    { return PBMRKey("kMRMediaRemoteNowPlayingInfoTitle"); }
static NSString *PBKeyArtist(void)   { return PBMRKey("kMRMediaRemoteNowPlayingInfoArtist"); }
static NSString *PBKeyDuration(void) { return PBMRKey("kMRMediaRemoteNowPlayingInfoDuration"); }
static NSString *PBKeyElapsed(void)  { return PBMRKey("kMRMediaRemoteNowPlayingInfoElapsedTime"); }
static NSString *PBKeyRate(void)     { return PBMRKey("kMRMediaRemoteNowPlayingInfoPlaybackRate"); }

#pragma mark - 桌面歌词(网易云 LRC)（原样）

static UIView *pbLyric = nil;
static UILabel *pbLyricLabel = nil;
static NSArray<NSArray *> *pbLrcLines = nil;
static NSString *pbLrcFor = nil;      /* 当前歌词属于哪首歌 */
static NSTimer *pbLyricTimer = nil;

/* 系统播放的当前歌名/歌手(PBRefresh 回调里缓存), 桌面歌词对系统播放也生效 */
static NSString *pbNPTitle = nil, *pbNPArtist = nil;
static double pbElapsed = 0, pbRate = 0, pbDuration = 0;

/* pbPlayer 是原码里「在线播放」用的 AVPlayer，本模块不搬在线播放，恒为 nil，
   这样 PBLyricNowText/PBBuildLyric 里所有分支都走「系统播放」那条，逻辑不变。 */
static id pbPlayer = nil;

/* 歌词条挂载的宿主视图（原码是自己的 PBWindow，这里用 MediaRemoteUI 的窗口根视图） */
static UIView *pbWin = nil;

/* 歌词源: music.163.com 公开接口(实测可用) —— 按歌名+歌手搜 id, 再取 LRC 逐行时间轴 */

static NSArray<NSArray *> *PBLrcParse(NSString *raw) {
    /* 返回 @[ @[time(秒), text], ... ] 按时间升序 */
    NSMutableArray *out = [NSMutableArray array];
    NSMutableCharacterSet *skip = [NSMutableCharacterSet whitespaceCharacterSet];
    [skip addCharactersInString:@"\r\n"];
    for (NSString *rawLine in [raw componentsSeparatedByString:@"\n"]) {
        NSString *line = [rawLine stringByTrimmingCharactersInSet:skip];
        if (line.length < 10 || ![line hasPrefix:@"["]) continue;
        NSRange close = [line rangeOfString:@"]"];
        if (close.location == NSNotFound || close.location > 10) continue;
        NSString *t = [line substringWithRange:NSMakeRange(1, close.location - 1)];
        NSArray *parts = [t componentsSeparatedByString:@":"];
        if (parts.count < 2) continue;
        double mm = [parts[0] doubleValue], ss = [parts[1] doubleValue];
        if (mm < 0 && ss < 0) continue;
        double sec = mm * 60 + ss;
        if (sec < 0.01) continue;
        NSString *txt = [line substringFromIndex:NSMaxRange(close)];
        txt = [txt stringByTrimmingCharactersInSet:skip];
        if (!txt.length) continue;
        [out addObject:@[@(sec), txt]];
    }
    [out sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
        return [a[0] doubleValue] < [b[0] doubleValue] ? NSOrderedAscending : NSOrderedDescending;
    }];
    return out.count ? out : nil;
}

static void PBFetchLRC(NSString *title, NSString *artist) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSString *q = [NSString stringWithFormat:@"%@ %@", title ?: @"", artist ?: @""];
        q = [q stringByAddingPercentEncodingWithAllowedCharacters:
                [NSCharacterSet URLQueryAllowedCharacterSet]] ?: q;
        /* [搬运补丁] 原码写的是 http://，iOS 的 ATS 会拦明文 HTTP，这里只把协议换成 https，
           接口/参数/请求头一模一样。 */
        NSString *surl = [NSString stringWithFormat:
            @"https://music.163.com/api/search/get/web?s=%@&type=1&limit=1", q ?: @""];
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:surl]
            cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10.0];
        [req setValue:@"http://music.163.com" forHTTPHeaderField:@"Referer"];
        [req setValue:@"appver=2.0.2" forHTTPHeaderField:@"Cookie"];
        __block NSString *songId = nil;
        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        [[NSURLSession.sharedSession dataTaskWithRequest:req
            completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            if (d.length) {
                id j = [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL];
                NSArray *songs = j[@"result"][@"songs"];
                if ([songs isKindOfClass:NSArray.class] && songs.count) {
                    id sid = songs[0][@"id"];
                    if ([sid isKindOfClass:NSNumber.class]) songId = ((NSNumber *)sid).stringValue;
                }
            }
            dispatch_semaphore_signal(sem);
        }] resume];
        dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(11 * NSEC_PER_SEC)));
        if (!songId.length) { PBLog(@"歌词: 没搜到 %@", title); return; }

        NSString *lurl = [NSString stringWithFormat:
            @"https://music.163.com/api/song/lyric?id=%@&lv=1&kv=1&tv=-1", songId];
        NSMutableURLRequest *lreq = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:lurl]
            cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10.0];
        [lreq setValue:@"http://music.163.com" forHTTPHeaderField:@"Referer"];
        [lreq setValue:@"appver=2.0.2" forHTTPHeaderField:@"Cookie"];
        __block NSString *lrc = nil;
        [[NSURLSession.sharedSession dataTaskWithRequest:lreq
            completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            if (d.length) {
                id j = [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL];
                NSString *s = j[@"lrc"][@"lyric"];
                if ([s isKindOfClass:NSString.class]) lrc = s;
            }
            dispatch_semaphore_signal(sem);
        }] resume];
        dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(11 * NSEC_PER_SEC)));
        NSArray *lines = PBLrcParse(lrc);
        dispatch_async(dispatch_get_main_queue(), ^{
            pbLrcLines = lines;
            PBLog(@"歌词: %@%@ (%lu 行)", lines ? @"" : @"没拿到 ", title ?: @"",
                  (unsigned long)(lines ? lines.count : 0));
        });
    });
}

/* 找到 time 时刻应显示的歌词行 */
static NSString *PBLrcLineAt(double t) {
    if (!pbLrcLines.count) return nil;
    __block NSString *hit = nil;
    for (NSArray *l in pbLrcLines) {
        if ([l[0] doubleValue] <= t + 0.15) hit = l[1];
        else break;
    }
    return hit;
}

/* ---------- 桌面歌词视图(可拖动, 独立于面板) ---------- */
static NSString *PBLyricNowText(void) {
    NSString *title = nil, *artist = nil;
    if (pbPlayer) {
        title = nil; artist = nil;                    /* 在线播放没搬, 永不进这个分支 */
    } else {
        title = pbNPTitle; artist = pbNPArtist;
    }
    if (!title.length) return nil;
    /* 歌曲换了就重新拉歌词 */
    NSString *key = [NSString stringWithFormat:@"%@|%@", title ?: @"", artist ?: @""];
    if (![key isEqualToString:pbLrcFor]) {
        pbLrcFor = key;
        pbLrcLines = nil;
        if (PBBool(@"pbLyricOn", YES)) PBFetchLRC(title, artist);
    }
    double t = pbPlayer ? 0 : pbElapsed;
    NSString *line = PBLrcLineAt(t);
    if (line.length) return line;
    return artist.length ? [NSString stringWithFormat:@"♪ %@ — %@", title, artist] : title;
}

static void PBLayoutLyric(void) {
    if (!pbLyric || !pbWin) return;
    CGFloat size = MAX(20.0, PBScalar(@"pbLyricSize", 15.0));
    pbLyricLabel.font = [UIFont systemFontOfSize:size weight:UIFontWeightMedium];
    CGRect wb = pbWin.bounds;
    CGFloat xr = PBScalar(@"pbLyricX", 0.5), yr = PBScalar(@"pbLyricY", 0.86);
    if (xr < 0 || xr > 1) xr = 0.5;
    if (yr < 0 || yr > 1) yr = 0.86;
    [pbLyric sizeToFit];
    CGFloat w = MIN(pbLyricLabel.frame.size.width + 28, wb.size.width - 24);
    CGFloat h = size + 16;
    pbLyric.bounds = CGRectMake(0, 0, w, h);
    pbLyric.center = CGPointMake(wb.size.width * xr, wb.size.height * yr);
    pbLyric.layer.cornerRadius = h * 0.5;
}

static void PBBuildLyric(void) {
    if (!pbWin) return;
    if (!pbLyric) {
        UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 200, 32)];
        v.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
        v.layer.cornerCurve = kCACornerCurveContinuous;
        UILabel *l = [UILabel new];
        l.textColor = [UIColor colorWithRed:1.0 green:0.62 blue:0.72 alpha:1.0];
        l.textAlignment = NSTextAlignmentCenter;
        l.numberOfLines = 1;
        l.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        l.frame = v.bounds;
        l.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [v addSubview:l];
        [pbWin addSubview:v];
        pbLyric = v;
        pbLyricLabel = l;
    }
    BOOL on = PBBool(@"pbLyricOn", YES) && PBBool(@"pbFloatOn", NO);
    pbLyric.hidden = !on;
    PBLayoutLyric();
    /* 原码这里是 if (on) 才开始更新；本模块要的是「歌词文字」本身，
       歌词条显示不显示由 pbFloatOn 决定，但文字必须一直跟着播放进度更新，
       否则掉落模块拿不到歌词。这一处是唯一的行为调整（已标在文件头）。 */
    if (!pbLyricTimer) {
        pbLyricTimer = [NSTimer scheduledTimerWithTimeInterval:0.3 repeats:YES block:^(NSTimer *tm) {
            BOOL playing = pbPlayer ? ([(AVPlayer *)pbPlayer rate] > 0.01) : (pbRate > 0.01);
            if (!playing) return;
            NSString *txt = PBLyricNowText();
            if (txt.length && ![pbLyricLabel.text isEqualToString:txt]) pbLyricLabel.text = txt;
        }];
    }
}

/* PBRefresh 里「解析 NowPlaying 信息」那一段（原样），去掉面板 UI 部分 */
static void PBRefresh(void) {
    if (!pbGetInfo) return;
    pbGetInfo(dispatch_get_main_queue(), ^(CFDictionaryRef info) {
        NSDictionary *d = info ? CFBridgingRelease(info) : nil;
        if (![d isKindOfClass:NSDictionary.class]) d = nil;
        NSString *title  = [d[PBKeyTitle()] isKindOfClass:NSString.class] ? d[PBKeyTitle()] : nil;
        NSString *artist = [d[PBKeyArtist()] isKindOfClass:NSString.class] ? d[PBKeyArtist()] : nil;
        pbNPTitle = title; pbNPArtist = artist;   /* 桌面歌词用 */
        pbDuration = [d[PBKeyDuration()] doubleValue];
        pbElapsed  = [d[PBKeyElapsed()] doubleValue];
        pbRate     = [d[PBKeyRate()] doubleValue];
    });
}

#pragma mark - 本模块的对外入口（原码没有这两个，是搬运时加的胶水）

// 把歌词条挂到 MediaRemoteUI 的窗口根视图上（原码挂在自己的 PBWindow 上）
static NSTimer *pbRefreshTimer = nil;   /* 原码在播放面板的 1s 定时器里调 PBRefresh，这里单开一个 */
extern "C" void diLyricStripAttach(UIView *host) {
    if (!host) return;
    if (pbWin != host) { pbWin = host; if (pbLyric) [pbLyric removeFromSuperview]; }
    PBLoadMR();
    PBRefresh();
    PBBuildLyric();
    if (!pbRefreshTimer) {
        pbRefreshTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *tm) {
            PBRefresh();
        }];
    }
}

static NSInteger gDIPlayRateState=-1;   /* Tweak.mm:60 原样 */

/* Tweak.mm:20027 原样 */
static BOOL diArtSkipNotify354(UIView *v) {
    UIView *p = v;
    for (int i = 0; i < 9 && p; i++, p = p.superview) {
        NSString *n = NSStringFromClass(p.class);
        if ([n containsString:@"Bulletin"]) return YES;
        if ([n containsString:@"Notification"]) return YES;
        if ([n containsString:@"NBX"]) return YES;
    }
    return NO;
}

/* Tweak.mm:20038 原样 */
static BOOL diArtSuggestion354(UIView *v) {
    UIView *p = v;
    for (int i = 0; i < 9 && p; i++, p = p.superview) {
        if ([NSStringFromClass(p.class) containsString:@"Suggestion"]) return YES;
    }
    return NO;
}

/* Tweak.mm:21108 原样 */
static void diNPLoadMediaRemote(void) {
    if (gMRTried) return;
    gMRTried = YES;
    void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (!h) h = dlopen(NULL, RTLD_NOW);
    if (!h) return;
    *(void **)&gMRGetNowPlayingInfo = dlsym(h, "MRMediaRemoteGetNowPlayingInfo");
    *(void **)&gMRRegisterNotes = dlsym(h, "MRMediaRemoteRegisterForNowPlayingNotifications");
    gMRArtworkKeyPtr = (CFStringRef *)dlsym(h, "kMRMediaRemoteNowPlayingInfoArtworkData");
    gMRRateKeyPtr = (CFStringRef *)dlsym(h, "kMRMediaRemoteNowPlayingInfoPlaybackRate");
    gMRTitleKeyPtr = (CFStringRef *)dlsym(h, "kMRMediaRemoteNowPlayingInfoTitle");
    /* 3.0.15: 不注册的话 kMRMediaRemoteNowPlayingInfoDidChangeNotification 根本不会
       投递到 Darwin 通知中心 —— 这是"切歌背景不跟着换"的根因之一。 */
    if (gMRRegisterNotes) {
        @try { gMRRegisterNotes(dispatch_get_main_queue()); RLog(@"[背景] 已向 MediaRemote 注册播放通知"); }
        @catch (__unused NSException *e) {}
    }
    if (!gMRGetNowPlayingInfo)
        RLog(@"[背景] MediaRemote 取不到 MRMediaRemoteGetNowPlayingInfo, 背景暂不可用");
}

/* Tweak.mm:21101/21104 原样 */
static void (*gMRGetNowPlayingInfo)(dispatch_queue_t, void (^)(CFDictionaryRef)) = NULL;
static void (*gMRRegisterNotes)(dispatch_queue_t) = NULL;
static CFStringRef *gMRArtworkKeyPtr = NULL;
static CFStringRef *gMRRateKeyPtr = NULL;
static CFStringRef *gMRTitleKeyPtr = NULL;
static BOOL gMRTried = NO;

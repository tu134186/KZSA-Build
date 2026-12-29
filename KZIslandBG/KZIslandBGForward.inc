// ==== 自动生成：前置声明（非原码，仅补"先用后定义"的顺序问题）====
// 由 KZIslandBG 裁剪脚本生成；下面的签名逐字来自 Tweak.mm 里对应函数的定义首行。

// [Tweak.mm 行 327-336] 原型
static void DLog(NSString *fmt, ...);

// [Tweak.mm 行 341-349] 原型
static void RLog(NSString *fmt, ...);

// [Tweak.mm 行 797-802] 原型
static NSArray<NSString *> *cachedMaterials(void);

// [Tweak.mm 行 805-820] 原型
static NSArray<NSString *> *cachedRecMaterials(void);

// [Tweak.mm 行 10313-10317] 原型
static CGRect diCIBounds(UIView *host);

// [Tweak.mm 行 10367-10379] 原型
static void diCIEnsureLink(void);

// [Tweak.mm 行 10323-10326] 原型
static BOOL diCIPrefBool(CFStringRef key, BOOL def);

// [Tweak.mm 行 10319-10322] 原型
static NSString *diCIPrefStr(CFStringRef key, NSString *def);

// [Tweak.mm 行 10336-10360] 原型
static void diCITickAll(CADisplayLink *link);

// [Tweak.mm 行 566-584] 原型
static UIColor *diColorFromHex(NSString *hex);

// [Tweak.mm 行 10393-10465] 原型
static void diColorIslandApply(UIView *host);

// [Tweak.mm 行 10390-10392] 原型
static void diColorIslandPurgeAll(void);

// [Tweak.mm 行 10467-10475] 原型
static void diColorIslandRefreshAll(void);

// [Tweak.mm 行 10380-10389] 原型
static void diColorIslandRemoveFrom(CALayer *host);

// [Tweak.mm 行 10328-10334] 原型
static NSString *diColorIslandSig(void);

// [Tweak.mm 行 587-596] 原型
static NSArray<UIColor *> *diColorList(NSString *raw);

// [Tweak.mm 行 7966-7979] 原型
static BOOL diEnhAnyAnimating(UIView *c);

// [Tweak.mm 行 7416-7519] 原型
static void diEnhApplyBorder(UIView *container, BOOL animated);

// [Tweak.mm 行 7937-7947] 原型
static void diEnhApplyShadow(UIView *container, BOOL animated);

// [Tweak.mm 行 7835-7935] 原型
static void diEnhApplyShadowOverlay(UIView *container);

// [Tweak.mm 行 8067-8079] 原型
static void diEnhBorderApply(UIView *container);

// [Tweak.mm 行 552-552] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static BOOL diEnhBorderFlowOn;

// [Tweak.mm 行 554-554] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static int diEnhBorderFlowStyle;

// [Tweak.mm 行 556-556] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static BOOL diEnhBorderGlobal;

// [Tweak.mm 行 551-551] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static BOOL diEnhBorderOn;

// [Tweak.mm 行 557-557] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static double diEnhBorderW;

// [Tweak.mm 行 7182-7195] 原型
static void diEnhClearBlueFrame(UIView *container);

// [Tweak.mm 行 7141-7143] 原型
static NSArray<NSString *> *diEnhClipKeys(void);

// [Tweak.mm 行 558-558] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static UIColor *diEnhColorA, *diEnhColorB;

// [Tweak.mm 行 7985-8007] 原型
static BOOL diEnhContainerSystemVisible(UIView *container);

// [Tweak.mm 行 7964-7964] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static NSHashTable *diEnhContainers;

// [Tweak.mm 行 7198-7203] 原型
static CGFloat diEnhCornerRadiusFor(CALayer *lay, CGSize sz);

// [Tweak.mm 行 7525-7551] 原型
static void diEnhDriveBorderPresentation(UIView *container);

// [Tweak.mm 行 8054-8065] 原型
static void diEnhEnsureLink(void);

// [Tweak.mm 行 7150-7163] 原型
static UIView *diEnhFindClip(UIView *container);

// [Tweak.mm 行 7165-7179] 原型
static UIView *diEnhFindKeyLine(UIView *container);

// [Tweak.mm 行 7213-7274] 原型
static void diEnhFlowPalette(int style, UIColor *ca, UIColor *cb, UIColor *hl,
                             NSArray **outColors, NSArray **outLocs);

// [Tweak.mm 行 7768-7806] 原型
static UIView *diEnhGlowOverlayEnsure(UIWindow *win);

// [Tweak.mm 行 7676-7678] 原型
static void diEnhHideShadowOverlay(void);

// [Tweak.mm 行 8283-8286] 原型
static void diEnhHookedKeyLine(id self, SEL _cmd);

// [Tweak.mm 行 8279-8282] 原型
static void diEnhHookedLayout(id self, SEL _cmd);

// [Tweak.mm 行 8287-8290] 原型
static void diEnhHookedLayoutSubs(id self, SEL _cmd, CALayer *layer);

// [Tweak.mm 行 8292-8315] 原型
static void diEnhInstallHooks(void);

// [Tweak.mm 行 7555-7610] 原型
static BOOL diEnhIsMusicContainer(UIView *container);

// [Tweak.mm 行 7615-7642] 原型
static BOOL diEnhIsMusicLike(UIView *container);

// [Tweak.mm 行 7130-7139] 原型
static UIView *diEnhKVCView(id owner, NSArray<NSString *> *keys);

// [Tweak.mm 行 7144-7148] 原型
static NSArray<NSString *> *diEnhKeyLineKeys(void);

// [Tweak.mm 行 8046-8046] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static CADisplayLink *diEnhLink;

// [Tweak.mm 行 7746-7766] 原型
static BOOL diEnhLiveGeom(UIView *container, CGSize *outSz, CGFloat *outCr);

// [Tweak.mm 行 7808-7817] 原型
static UIColor *diEnhMixColor(UIColor *a, UIColor *b, double t);

// [Tweak.mm 行 7681-7711] 原型
static CGRect diEnhPresentationRect(CALayer *layer, CALayer *ancestor);

// [Tweak.mm 行 7714-7743] 原型
static CGRect diEnhPresentationRootRect(CALayer *layer);

// [Tweak.mm 行 7385-7412] 原型
static void diEnhRemoveBorder(UIView *container);

// [Tweak.mm 行 7658-7674] 原型
static void diEnhRemoveShadow(UIView *container);

// [Tweak.mm 行 7367-7382] 原型
static void diEnhRestoreKeyLine(UIView *container);

// [Tweak.mm 行 561-561] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static double diEnhShadowAngle;

// [Tweak.mm 行 562-562] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static UIColor *diEnhShadowColor;

// [Tweak.mm 行 555-555] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static BOOL diEnhShadowFlow;

// [Tweak.mm 行 7820-7833] 原型
static UIColor *diEnhShadowFlowColor(UIColor *base);

// [Tweak.mm 行 560-560] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static BOOL diEnhShadowOn;

// [Tweak.mm 行 8010-8044] 原型
static void diEnhTickAll(void);

// [Tweak.mm 行 7950-7961] 原型
static BOOL diEnhTickShadow(UIView *container);

// [Tweak.mm 行 12999-13004] 原型
static void diForEachWindow(void (^blk)(UIWindow *w));

// [Tweak.mm 行 7655-7655] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static CAShapeLayer *diGlowCutoutMask;

// [Tweak.mm 行 7656-7656] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static NSString *diGlowGeomSig;

// [Tweak.mm 行 7653-7653] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static UIView *diGlowOverlay;

// [Tweak.mm 行 7654-7654] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static CAShapeLayer *diGlowShadowLayer;

// [Tweak.mm 行 673-679] 原型
static NSString *diHexFromUIColor(UIColor *c);

// [Tweak.mm 行 3580-3620] 原型
static BOOL diIsNowPlayingHost(UIView *host);

// [Tweak.mm 行 3627-3642] 原型
static BOOL diIsNowPlayingHostCached(UIView *host);

// [Tweak.mm 行 9943-9946] 原型
static BOOL diIsZGLayer(CALayer *l);

// [Tweak.mm 行 224-234] 原型
static NSDateFormatter *diLogDF(void);

// [Tweak.mm 行 264-292] 原型
static BOOL diLogGate(void);

// [Tweak.mm 行 247-252] 原型
static NSFileHandle *diLogHandle(void);

// [Tweak.mm 行 235-245] 原型
static NSString *diLogPath(void);

// [Tweak.mm 行 293-323] 原型
static void diLogWrite(NSString *out);

// [Tweak.mm 行 10128-10193] 原型
static void diMeteorBuild(UIView *host, NSInteger style);

// [Tweak.mm 行 9956-9958] 原型
static void diMeteorPurgeAll(void);

// [Tweak.mm 行 9950-9955] 原型
static void diMeteorPurgeLayer(CALayer *layer);

// [Tweak.mm 行 9947-9949] 原型
static void diMeteorRemoveFrom(CALayer *host);

// [Tweak.mm 行 10230-10234] 原型
static void diParticleApplyGeo(CALayer *root, CGRect b);

// [Tweak.mm 行 10251-10289] 原型
static void diParticleBuild(UIView *host, NSInteger style);

// [Tweak.mm 行 10235-10250] 原型
static void diParticleCreate(UIView *host, NSInteger style, CGRect b);

// [Tweak.mm 行 10214-10217] 原型
static BOOL diParticleIsRoot(CALayer *l);

// [Tweak.mm 行 10227-10229] 原型
static void diParticlePurgeAll(void);

// [Tweak.mm 行 10221-10226] 原型
static void diParticlePurgeLayer(CALayer *layer);

// [Tweak.mm 行 10218-10220] 原型
static void diParticleRemoveFrom(CALayer *host);

// [Tweak.mm 行 10205-10213] 原型
static NSString *diParticleStyleName(NSInteger style);

// [Tweak.mm 行 412-425] 原型
static void diPrefSyncOwn(void);

// [Tweak.mm 行 50-57] 原型
static NSArray *diSortedStrs(NSArray *arr);

// [Tweak.mm 行 10513-10526] 原型
static void diStarContentViewsLayout(void);

// [Tweak.mm 行 9865-9935] 原型
static void diStarEmitterBuild(UIView *host);

// [Tweak.mm 行 9857-9859] 原型
static void diStarEmitterPurgeAll(void);

// [Tweak.mm 行 9851-9856] 原型
static void diStarEmitterPurgeLayer(CALayer *layer);

// [Tweak.mm 行 9843-9849] 原型
static void diStarEmitterRemoveFrom(CALayer *host);

// [Tweak.mm 行 10528-10555] 原型
static void diStarGateApply(void);

// [Tweak.mm 行 10500-10510] 原型
static void diStarHookInstall(void);

// [Tweak.mm 行 10480-10499] 原型
static void diStarHookedLayout(id self, SEL _cmd);

// [Tweak.mm 行 9784-9811] 原型
static BOOL diStarIsQingfengView(UIView *v);

// [Tweak.mm 行 9743-9750] 原型
static BOOL diStarOn(void);

// [Tweak.mm 行 9737-9742] 原型
static void diStarPrefSync(void);

// [Tweak.mm 行 9824-9838] 原型
static void diStarQingfengWalk(UIView *root, BOOL show, int depth);

// [Tweak.mm 行 9814-9821] 原型
static void diStarQuenchEmitters(CALayer *layer);

// [Tweak.mm 行 9751-9773] 原型
static NSInteger diStarStyle(void);

// [Tweak.mm 行 3550-3568] 原型
static BOOL diViewHasVisiblePortal(UIView *v);

// [Tweak.mm 行 10072-10079] 原型
// [已删] 类型未随闭包带入：static void diZGApplyGeo(DIZGGeoLayer *L, CGRect b);

// [Tweak.mm 行 10043-10060] 原型
// [已删] 类型未随闭包带入：static CAEmitterCell *diZGCell(DIZGCellCfg q);

// [Tweak.mm 行 10098-10113] 原型
static CGRect diZGDrawRect(UIView *host);

// [Tweak.mm 行 10082-10091] 原型
static CAEmitterLayer *diZGLayer(CGRect b, int shape, float px, float py, float pyOff,
                                 float sw, float sh, NSString *mode);

// [Tweak.mm 行 10116-10125] 原型
static CALayer *diZGRootMake(NSString *nm, CGRect b);

// [Tweak.mm 行 9961-9975] 原型
static CGImageRef diZGShapeDot(void);

// [Tweak.mm 行 9996-10011] 原型
static CGImageRef diZGShapeMeteor(void);

// [Tweak.mm 行 10013-10028] 原型
static CGImageRef diZGShapePetal(void);

// [Tweak.mm 行 9977-9994] 原型
static CGImageRef diZGShapeStar(void);

// [Tweak.mm 行 691-691] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static NSInteger smallIdx, expandIdx;

// [Tweak.mm 行 10309-10309] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static NSHashTable *gCIIslandLayers;

// [Tweak.mm 行 10311-10311] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static CADisplayLink *gCILink;

// [Tweak.mm 行 10310-10310] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static NSInteger gCITickIdle;

// [Tweak.mm 行 10466-10466] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static NSString *gDIColorIslandSigLast;

// [Tweak.mm 行 8276-8276] 原型
// [已删] 函数指针声明，代码里有定义：static void (*gDIEnhOrigKeyLine)(id, SEL);

// [Tweak.mm 行 8275-8275] 原型
// [已删] 函数指针声明，代码里有定义：static void (*gDIEnhOrigLayout)(id, SEL);

// [Tweak.mm 行 8277-8277] 原型
// [已删] 函数指针声明，代码里有定义：static void (*gDIEnhOrigLayoutSubs)(id, SEL, CALayer *);

// [Tweak.mm 行 263-263] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static BOOL gDILogBypass;

// [Tweak.mm 行 261-261] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static NSString *gDILogCurFmt;

// [Tweak.mm 行 262-262] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static NSString *gDILogDropFmt;

// [Tweak.mm 行 246-246] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static NSFileHandle *gDILogHandle;

// [Tweak.mm 行 10479-10479] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static BOOL gDIStarHookInstalled;

// [Tweak.mm 行 10478-10478] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static IMP gDIStarOrigLayout;

// [Tweak.mm 行 9736-9736] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static CFTimeInterval gDIStarPrefSyncTs;

// [Tweak.mm 行 9823-9823] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static int gDIStarQFGHits;

// [Tweak.mm 行 3541-3546] 原型
static NSHashTable *gDiOurHiddenLayers(void);

// [Tweak.mm 行 78-78] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static BOOL gLocked;

// [Tweak.mm 行 77-77] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static BOOL gScreenOff328;

// [Tweak.mm 行 1713-1713] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static char kCapIsNotif;

// [Tweak.mm 行 10299-10299] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static NSString *const kDIColorIslandName;

// [Tweak.mm 行 10300-10300] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static char kDIColorIslandSigKey;

// [Tweak.mm 行 7209-7209] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static char kDIEnhBorderPresSigKey;

// [Tweak.mm 行 7205-7205] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static char kDIEnhBorderViewKey;

// [Tweak.mm 行 7206-7206] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static char kDIEnhKeyLineOrigKey;

// [Tweak.mm 行 7207-7207] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static char kDIEnhShadowOrigKey;

// [Tweak.mm 行 7208-7208] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static char kDIEnhShadowPathSigKey;

// [Tweak.mm 行 563-563] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static char kDIEnhLayerKey, kDIEnhGradLayerKey, kDIEnhBorderSigKey, kDIEnhShadowLayerKey, kDIEnhShadowSigKey;

// [Tweak.mm 行 3532-3532] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static char kDIMaskOrigAlphaKey;

// [Tweak.mm 行 9731-9731] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static NSString *const kDIMeteorName;

// [Tweak.mm 行 10202-10202] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static char kDIParticleBuiltSizeKey;

// [Tweak.mm 行 10201-10201] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static char kDIParticleFxKey;

// [Tweak.mm 行 10203-10203] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static char kDIParticleGenKey;

// [Tweak.mm 行 10200-10200] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static NSString *const kDIParticleRootPrefix;

// [Tweak.mm 行 9730-9730] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static NSString *const kDIStarName;

// [Tweak.mm 行 39-39] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static NSString *const kDomain;

// [Tweak.mm 行 1711-1711] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static char kHostIsNotif;

// [Tweak.mm 行 43-43] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static NSString *const kMaterialDir;

// [Tweak.mm 行 59-59] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static BOOL logEnabled;

// [Tweak.mm 行 444-454] 原型
static NSArray<NSString *> *materialList(void);

// [Tweak.mm 行 944-952] 原型
static NSString *materialPathFor(BOOL expanded);

// [Tweak.mm 行 1672-1672] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static BOOL mrQueryOK;

// [Tweak.mm 行 1671-1671] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static BOOL musicPlaying;

// [Tweak.mm 行 512-512] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static BOOL notifyColorOn, notifyBgOff;

// [Tweak.mm 行 426-430] 原型
static BOOL pBool(NSString *key, BOOL def);

// [Tweak.mm 行 456-460] 原型
static double pDouble(NSString *key, double def);

// [Tweak.mm 行 431-435] 原型
static NSInteger pInt(NSString *key, NSInteger def);

// [Tweak.mm 行 436-440] 原型
static NSString *pString(NSString *key);

// [Tweak.mm 行 467-467] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static NSInteger recIdx;

// [Tweak.mm 行 466-466] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static BOOL recOn;

// [Tweak.mm 行 934-942] 原型
static NSString *recVideoPath(void);

// [Tweak.mm 行 1657-1668] 原型
static void setupAudioSession(void);

// [Tweak.mm 行 463-463] 原型
// [已删] 变量声明交由裁剪代码里的原定义：static BOOL enabled, smallOn;

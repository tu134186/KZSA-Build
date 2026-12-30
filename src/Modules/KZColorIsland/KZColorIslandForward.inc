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

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL diEnhBorderFlowOn;

// [已删] 变量声明交由裁剪代码里的原定义：static int diEnhBorderFlowStyle;

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL diEnhBorderGlobal;

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL diEnhBorderOn;

// [已删] 变量声明交由裁剪代码里的原定义：static double diEnhBorderW;

// [已删] 变量声明交由裁剪代码里的原定义：static UIColor *diEnhColorA, *diEnhColorB;

// [Tweak.mm 行 7681-7711] 原型
static CGRect diEnhPresentationRect(CALayer *layer, CALayer *ancestor);

// [已删] 变量声明交由裁剪代码里的原定义：static double diEnhShadowAngle;

// [已删] 变量声明交由裁剪代码里的原定义：static UIColor *diEnhShadowColor;

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL diEnhShadowFlow;

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL diEnhShadowOn;

// [Tweak.mm 行 12999-13004] 原型
static void diForEachWindow(void (^blk)(UIWindow *w));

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

// [已删] 类型未随闭包带入：static void diZGApplyGeo(DIZGGeoLayer *L, CGRect b);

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

// [已删] 变量声明交由裁剪代码里的原定义：static NSInteger smallIdx, expandIdx;

// [已删] 变量声明交由裁剪代码里的原定义：static NSHashTable *gCIIslandLayers;

// [已删] 变量声明交由裁剪代码里的原定义：static CADisplayLink *gCILink;

// [已删] 变量声明交由裁剪代码里的原定义：static NSInteger gCITickIdle;

// [已删] 变量声明交由裁剪代码里的原定义：static NSString *gDIColorIslandSigLast;

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL gDILogBypass;

// [已删] 变量声明交由裁剪代码里的原定义：static NSString *gDILogCurFmt;

// [已删] 变量声明交由裁剪代码里的原定义：static NSString *gDILogDropFmt;

// [已删] 变量声明交由裁剪代码里的原定义：static NSFileHandle *gDILogHandle;

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL gDIStarHookInstalled;

// [已删] 变量声明交由裁剪代码里的原定义：static IMP gDIStarOrigLayout;

// [已删] 变量声明交由裁剪代码里的原定义：static CFTimeInterval gDIStarPrefSyncTs;

// [已删] 变量声明交由裁剪代码里的原定义：static int gDIStarQFGHits;

// [Tweak.mm 行 3541-3546] 原型
static NSHashTable *gDiOurHiddenLayers(void);

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL gLocked;

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL gScreenOff328;

// [已删] 变量声明交由裁剪代码里的原定义：static char kCapIsNotif;

// [已删] 变量声明交由裁剪代码里的原定义：static NSString *const kDIColorIslandName;

// [已删] 变量声明交由裁剪代码里的原定义：static char kDIColorIslandSigKey;

// [已删] 变量声明交由裁剪代码里的原定义：static char kDIEnhLayerKey, kDIEnhGradLayerKey, kDIEnhBorderSigKey, kDIEnhShadowLayerKey, kDIEnhShadowSigKey;

// [已删] 变量声明交由裁剪代码里的原定义：static char kDIMaskOrigAlphaKey;

// [已删] 变量声明交由裁剪代码里的原定义：static NSString *const kDIMeteorName;

// [已删] 变量声明交由裁剪代码里的原定义：static char kDIParticleBuiltSizeKey;

// [已删] 变量声明交由裁剪代码里的原定义：static char kDIParticleFxKey;

// [已删] 变量声明交由裁剪代码里的原定义：static char kDIParticleGenKey;

// [已删] 变量声明交由裁剪代码里的原定义：static NSString *const kDIParticleRootPrefix;

// [已删] 变量声明交由裁剪代码里的原定义：static NSString *const kDIStarName;

// [已删] 变量声明交由裁剪代码里的原定义：static char kHostIsNotif;

// [已删] 变量声明交由裁剪代码里的原定义：static NSString *const kMaterialDir;

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL logEnabled;

// [Tweak.mm 行 444-454] 原型
static NSArray<NSString *> *materialList(void);

// [Tweak.mm 行 944-952] 原型
static NSString *materialPathFor(BOOL expanded);

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL mrQueryOK;

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL musicPlaying;

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL notifyColorOn, notifyBgOff;

// [Tweak.mm 行 426-430] 原型
static BOOL pBool(NSString *key, BOOL def);

// [Tweak.mm 行 456-460] 原型
static double pDouble(NSString *key, double def);

// [Tweak.mm 行 431-435] 原型
static NSInteger pInt(NSString *key, NSInteger def);

// [Tweak.mm 行 436-440] 原型
static NSString *pString(NSString *key);

// [已删] 变量声明交由裁剪代码里的原定义：static NSInteger recIdx;

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL recOn;

// [Tweak.mm 行 934-942] 原型
static NSString *recVideoPath(void);

// [Tweak.mm 行 1657-1668] 原型
static void setupAudioSession(void);

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL enabled, smallOn;

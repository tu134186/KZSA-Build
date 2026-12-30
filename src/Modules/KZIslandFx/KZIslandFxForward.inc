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

// [Tweak.mm 行 566-584] 原型
static UIColor *diColorFromHex(NSString *hex);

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

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL diEnhBorderFlowOn;

// [已删] 变量声明交由裁剪代码里的原定义：static int diEnhBorderFlowStyle;

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL diEnhBorderGlobal;

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL diEnhBorderOn;

// [已删] 变量声明交由裁剪代码里的原定义：static double diEnhBorderW;

// [Tweak.mm 行 7182-7195] 原型
static void diEnhClearBlueFrame(UIView *container);

// [Tweak.mm 行 7141-7143] 原型
static NSArray<NSString *> *diEnhClipKeys(void);

// [已删] 变量声明交由裁剪代码里的原定义：static UIColor *diEnhColorA, *diEnhColorB;

// [Tweak.mm 行 7985-8007] 原型
static BOOL diEnhContainerSystemVisible(UIView *container);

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

// [已删] 变量声明交由裁剪代码里的原定义：static CADisplayLink *diEnhLink;

// [Tweak.mm 行 7746-7766] 原型
static BOOL diEnhLiveGeom(UIView *container, CGSize *outSz, CGFloat *outCr);

// [Tweak.mm 行 7808-7817] 原型
static UIColor *diEnhMixColor(UIColor *a, UIColor *b, double t);

// [Tweak.mm 行 7681-7711] 原型
static CGRect diEnhPresentationRect(CALayer *layer, CALayer *ancestor);

// [Tweak.mm 行 7714-7743] 原型
static CGRect diEnhPresentationRootRect(CALayer *layer);

// [Tweak.mm 行 8113-8125] 原型
static void diEnhReapplyAll(void);

// [Tweak.mm 行 7385-7412] 原型
static void diEnhRemoveBorder(UIView *container);

// [Tweak.mm 行 7658-7674] 原型
static void diEnhRemoveShadow(UIView *container);

// [Tweak.mm 行 7367-7382] 原型
static void diEnhRestoreKeyLine(UIView *container);

// [已删] 变量声明交由裁剪代码里的原定义：static double diEnhShadowAngle;

// [已删] 变量声明交由裁剪代码里的原定义：static UIColor *diEnhShadowColor;

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL diEnhShadowFlow;

// [Tweak.mm 行 7820-7833] 原型
static UIColor *diEnhShadowFlowColor(UIColor *base);

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL diEnhShadowOn;

// [Tweak.mm 行 8010-8044] 原型
static void diEnhTickAll(void);

// [Tweak.mm 行 7950-7961] 原型
static BOOL diEnhTickShadow(UIView *container);

// [Tweak.mm 行 12999-13004] 原型
static void diForEachWindow(void (^blk)(UIWindow *w));

// [已删] 变量声明交由裁剪代码里的原定义：static CAShapeLayer *diGlowCutoutMask;

// [已删] 变量声明交由裁剪代码里的原定义：static NSString *diGlowGeomSig;

// [已删] 变量声明交由裁剪代码里的原定义：static UIView *diGlowOverlay;

// [已删] 变量声明交由裁剪代码里的原定义：static CAShapeLayer *diGlowShadowLayer;

// [Tweak.mm 行 673-679] 原型
static NSString *diHexFromUIColor(UIColor *c);

// [Tweak.mm 行 3580-3620] 原型
static BOOL diIsNowPlayingHost(UIView *host);

// [Tweak.mm 行 3627-3642] 原型
static BOOL diIsNowPlayingHostCached(UIView *host);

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

// [Tweak.mm 行 412-425] 原型
static void diPrefSyncOwn(void);

// [Tweak.mm 行 50-57] 原型
static NSArray *diSortedStrs(NSArray *arr);

// [Tweak.mm 行 3550-3568] 原型
static BOOL diViewHasVisiblePortal(UIView *v);

// [已删] 变量声明交由裁剪代码里的原定义：static NSInteger smallIdx, expandIdx;

// [已删] 变量声明交由裁剪代码里的原定义：static void (*gDIEnhOrigKeyLine)(id, SEL);

// [已删] 变量声明交由裁剪代码里的原定义：static void (*gDIEnhOrigLayout)(id, SEL);

// [已删] 变量声明交由裁剪代码里的原定义：static void (*gDIEnhOrigLayoutSubs)(id, SEL, CALayer *);

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL gDILogBypass;

// [已删] 变量声明交由裁剪代码里的原定义：static NSString *gDILogCurFmt;

// [已删] 变量声明交由裁剪代码里的原定义：static NSString *gDILogDropFmt;

// [已删] 变量声明交由裁剪代码里的原定义：static NSFileHandle *gDILogHandle;

// [Tweak.mm 行 3541-3546] 原型
static NSHashTable *gDiOurHiddenLayers(void);

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL gLocked;

// [已删] 变量声明交由裁剪代码里的原定义：static BOOL gScreenOff328;

// [已删] 变量声明交由裁剪代码里的原定义：static char kCapIsNotif;

// [已删] 变量声明交由裁剪代码里的原定义：static char kDIEnhBorderPresSigKey;

// [已删] 变量声明交由裁剪代码里的原定义：static char kDIEnhBorderViewKey;

// [已删] 变量声明交由裁剪代码里的原定义：static char kDIEnhKeyLineOrigKey;

// [已删] 变量声明交由裁剪代码里的原定义：static char kDIEnhShadowOrigKey;

// [已删] 变量声明交由裁剪代码里的原定义：static char kDIEnhShadowPathSigKey;

// [已删] 变量声明交由裁剪代码里的原定义：static char kDIEnhLayerKey, kDIEnhGradLayerKey, kDIEnhBorderSigKey, kDIEnhShadowLayerKey, kDIEnhShadowSigKey;

// [已删] 变量声明交由裁剪代码里的原定义：static char kDIMaskOrigAlphaKey;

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

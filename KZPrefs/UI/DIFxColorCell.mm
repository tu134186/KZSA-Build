#import "../Common/KZPrefsCommon.h"
#import <notify.h>

// ============================================================================
// 颜色选择行 —— 原样搬自 DriftIsland 3.2.90 的 prefs/Controllers.m
//   DIFxColorBridge / DIFxColorCell / diColorFromHexStr / diPostFxTune / diStep
//   只改了两处接线（下面标注）：
//     ① 偏好域 kDomain → 歌词粒子模块自己的域 xc.lzsxcl.dynamic.prefs
//     ② 色值来源：原码由设置页把 hex 塞进 specifier（diColorHex），
//        我们这里直接读偏好域（因为我们的行是静态 plist 加载的，没有那个注入步骤）
//   外观/交互/写回逻辑一个字没动：行尾 26pt 色块，点一下弹系统调色盘，
//   选完写 #RRGGBBAA 并把「粒子颜色」自动切成「自选色」。
// ============================================================================

#define kKZLyricDomain CFSTR("xc.lzsxcl.dynamic.prefs")

static void diPostFxTune(void) { notify_post("xc.lzsxcl.dynamic.prefs.changed"); }
#define diStep(...) do { } while (0)

/* —— 模块化接线：原码只服务歌词粒子域，现在按宿主页控制器的 kzDomain 取域 ——
   KZLyricPageController 没有 kzDomain → 回落歌词域；KZModulePageController 有
   → 取 com.minis.kzsa.<Module>（与设置页读写同一处）。 */
@interface UIViewController (KZDIFxDomain)
- (CFStringRef)kzDomain;
@end

static NSString *kzColorDomainOf(UIResponder *r) {
    while (r && ![r isKindOfClass:UIViewController.class]) r = r.nextResponder;
    if (r && [r respondsToSelector:@selector(kzDomain)]) {
        CFStringRef d = nil;
        @try { d = [(UIViewController *)r kzDomain]; } @catch (__unused NSException *e) {}
        if (d) return [(__bridge NSString *)d copy];
    }
    return @"xc.lzsxcl.dynamic.prefs";
}

/* 原码 diColorFromHexStr（原样） */
static UIColor *diColorFromHexStr(NSString *hex, UIColor *def) {
    if (!hex.length) return def;
    NSMutableString *s = [NSMutableString stringWithString:hex];
    [s replaceOccurrencesOfString:@"#" withString:@"" options:0 range:NSMakeRange(0, s.length)];
    if (s.length != 6 && s.length != 8) return def;
    unsigned long long v = 0;
    if (![[NSScanner scannerWithString:s] scanHexLongLong:&v]) return def;
    CGFloat alpha = 1.0;
    if (s.length == 8) { alpha = (v & 255) / 255.0; v >>= 8; }
    return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0
                           green:((v >> 8) & 0xFF) / 255.0
                            blue:(v & 0xFF) / 255.0
                           alpha:alpha];
}

@interface PSSpecifier (DIFxColorAdd)
- (SEL)buttonAction;
- (id)target;
- (NSString *)name;
@end

@interface PSTableCell (DIFxColorAdd)
@property (nonatomic, readonly) UILabel *titleLabel;
@property (nonatomic, readonly) UILabel *valueLabel;
@end

/* ------------------------- 原码：DIFxColorBridge（原样） ------------------------- */
@interface DIFxColorBridge : NSObject <UIColorPickerViewControllerDelegate>
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *modeKey;
@property (nonatomic, copy) NSString *domain;
@property (nonatomic, weak) id page;
@end

static DIFxColorBridge *gDIFxColorBridge = nil;

@implementation DIFxColorBridge {
    NSString *_lastHex;
    CFTimeInterval _lastAt;
}

- (void)writeColor:(UIColor *)c {
    if (!self.key.length || !c) return;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![c getRed:&r green:&g blue:&b alpha:&a]) {
        if (![c getWhite:&r alpha:&a]) return;
        g = b = r;
    }
    NSString *dom = self.domain.length ? self.domain : @"xc.lzsxcl.dynamic.prefs";
    BOOL lyric = [dom isEqualToString:@"xc.lzsxcl.dynamic.prefs"];
    /* 歌词粒子的解析器吃 #RRGGBBAA；模块原码（diColorFromHex）吃 #RRGGBB，写 8 位会串色 */
    NSString *hex = lyric
        ? [NSString stringWithFormat:@"#%02X%02X%02X%02X",
           (unsigned)lround(r * 255.0), (unsigned)lround(g * 255.0),
           (unsigned)lround(b * 255.0), (unsigned)lround(a * 255.0)]
        : [NSString stringWithFormat:@"#%02X%02X%02X",
           (unsigned)lround(r * 255.0), (unsigned)lround(g * 255.0),
           (unsigned)lround(b * 255.0)];
    if ([hex isEqualToString:_lastHex]) return;
    CFTimeInterval now = CFAbsoluteTimeGetCurrent();
    if (now - _lastAt < 0.05) return;      /* 连续取色时最多 20 次/秒, 别把设置页拖卡 */
    _lastAt = now; _lastHex = hex;
    CFStringRef domcf = (__bridge CFStringRef)dom;
    CFPreferencesSetAppValue((__bridge CFStringRef)self.key,
                             (__bridge CFPropertyListRef)hex,
                             domcf);
    /* 选完色还用"跟随封面"就等于白选 —— 自动切到自定义 */
    if (self.modeKey.length) {
        id mv = (__bridge_transfer id)CFPreferencesCopyAppValue(
            (__bridge CFStringRef)self.modeKey, domcf);
        if (!mv || [mv intValue] == 0) {
            CFPreferencesSetAppValue((__bridge CFStringRef)self.modeKey,
                                     (__bridge CFPropertyListRef)@1, domcf);
        }
    }
    CFPreferencesAppSynchronize(domcf);
    if (lyric) diPostFxTune();
    else notify_post([[dom stringByAppendingString:@".changed"] UTF8String]);
    diStep(@"配色 %@ = %@", self.key, hex);
}

- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)vc {
    [self writeColor:vc.selectedColor];
}
- (void)colorPickerViewController:(UIColorPickerViewController *)vc
                   didSelectColor:(UIColor *)color
                     continuously:(BOOL)continuously {
    [self writeColor:color];
}
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)vc {
    _lastAt = 0; _lastHex = nil;
    [self writeColor:vc.selectedColor];
    gDIFxColorBridge = nil;
    @try { [(id)self.page reloadSpecifiers]; } @catch (__unused NSException *e) {}
}
@end

/* ------------------------- 原码：DIFxColorCell（原样） ------------------------- */

@interface DIFxColorCell : PSTableCell
@property (nonatomic, strong) UIView *diChip;
@end

@implementation DIFxColorCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier
                    specifier:(PSSpecifier *)specifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier specifier:specifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleDefault;
        _diChip = [[UIView alloc] initWithFrame:CGRectZero];
        _diChip.layer.cornerRadius = 6.0;
        _diChip.layer.cornerCurve = kCACornerCurveContinuous;
        _diChip.layer.borderWidth = 0.5;
        _diChip.layer.borderColor = [UIColor colorWithWhite:0.55 alpha:0.55].CGColor;
        _diChip.userInteractionEnabled = NO;
        [self.contentView addSubview:_diChip];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                                             action:@selector(diTap)];
        [self.contentView addGestureRecognizer:tap];
    }
    return self;
}

- (UIViewController *)kzHostController {
    UIResponder *r = self;
    while (r && ![r isKindOfClass:UIViewController.class]) r = r.nextResponder;
    UIViewController *vc = (UIViewController *)r;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

- (void)diTap {
    PSSpecifier *sp = self.specifier;
    SEL a = [sp buttonAction];
    id tgt = [sp target];
    if (a && tgt && [tgt respondsToSelector:a]) {
        IMP imp = [tgt methodForSelector:a];
        void (*fn)(id, SEL, id) = (void (*)(id, SEL, id))imp;
        fn(tgt, a, sp);
        return;
    }
    /* 原版 diPickIslandColor: 的做法 —— 没配 action 时自己弹取色盘 */
    NSString *key = [sp propertyForKey:@"key"];
    if (!key.length) return;
    DIFxColorBridge *b = [DIFxColorBridge new];
    b.key = key;
    b.domain = kzColorDomainOf(self);
    b.modeKey = [sp propertyForKey:@"diModeKey"];
    b.page = [self kzHostController];
    gDIFxColorBridge = b;
    UIColorPickerViewController *p = [[UIColorPickerViewController alloc] init];
    p.selectedColor = diColorFromHexStr([self kzCurrentHex], UIColor.whiteColor);
    p.supportsAlpha = YES;
    p.delegate = b;
    p.modalPresentationStyle = UIModalPresentationPageSheet;
    UIViewController *vc = [self kzHostController];
    if (vc) [vc presentViewController:p animated:YES completion:nil];
}

/* ② 接线：原码从 specifier 的 diColorHex 取，我们直接读偏好域 */
- (NSString *)kzCurrentHex {
    NSString *dom = kzColorDomainOf(self);
    NSString *key = [self.specifier propertyForKey:@"key"];
    id v = (__bridge_transfer id)CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                           (__bridge CFStringRef)dom);
    if (![v isKindOfClass:NSString.class] || ![(NSString *)v length]) {
        id def = [self.specifier propertyForKey:@"default"];
        if ([def isKindOfClass:NSString.class] && [(NSString *)def length]) v = def;
    }
    return [v isKindOfClass:NSString.class] ? v : nil;
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    NSString *hex = [self kzCurrentHex];
    if ([hex isKindOfClass:NSString.class] && hex.length)
        _diChip.backgroundColor = diColorFromHexStr(hex, UIColor.whiteColor);
    else
        _diChip.backgroundColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    /* 原版 diIslandColorSpec 的做法：把 hex 拼进标题，右边只留色块。
       我们这行是 plist 加载的, PSTableCell 还会在右侧画一次取值 —— 隐藏它, 否则跟色块重叠。 */
    NSString *upper = [hex isKindOfClass:NSString.class] ? [hex uppercaseString] : @"";
    if (upper.length && ![upper hasPrefix:@"#"]) upper = [@"#" stringByAppendingString:upper];
    self.titleLabel.text = upper.length
        ? [NSString stringWithFormat:@"%@   %@", specifier.name, upper]
        : specifier.name;
    @try { self.valueLabel.text = @""; } @catch (__unused NSException *e) {}
    self.titleLabel.textColor = [UIColor systemBlueColor];
    self.titleLabel.textAlignment = NSTextAlignmentLeft;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.contentView.bounds.size.height;
    CGFloat w = self.contentView.bounds.size.width;
    self.diChip.frame = CGRectMake(MAX(0.0, w - 16.0 - 26.0), (h - 26.0) / 2.0, 26.0, 26.0);
    self.titleLabel.frame = CGRectMake(16.0, 0.0, MAX(0.0, w - 16.0 - 26.0 - 32.0), h);
    self.titleLabel.font = [UIFont systemFontOfSize:17.0];
}

@end

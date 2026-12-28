#import "../Common/KZPrefsCommon.h"

// ============================================================================
// KZColorCell —— 颜色选择行（点一下弹系统调色盘）
//
// 原版 noticefx 的「自选颜色」用的是它自己的私有类 o2ColorCell（带取色器），
// 那个类在 noticefx 的二进制里，没有源码可搬。我们不复用私有类，用系统的
// UIColorPickerViewController（iOS 14+）做一个同样「点开就能选」的行：
//   · 右边一枚色块显示当前颜色
//   · 点整行 → 系统调色盘（光谱 / 滑块 / 色板 / 吸管）
//   · 选完立刻写回偏好并通知模块，不用再手打十六进制
//
// plist 写法：
//   cell       PSTableCell
//   cellClass  KZColorCell
//   key        LyricScatterColor
//   default    空字符串
// ============================================================================

@interface PSSpecifier (KZColorPick)
- (id)performGetter;
- (void)performSetterWithValue:(id)value;
@end

@interface KZColorCell : PSTableCell <UIColorPickerViewControllerDelegate>
@end

static UIColor *KZColorFromHexString(NSString *hex) {
    if (![hex isKindOfClass:NSString.class] || !hex.length) return nil;
    NSMutableString *s = [hex mutableCopy];
    [s replaceOccurrencesOfString:@"#" withString:@"" options:0 range:NSMakeRange(0, s.length)];
    if (s.length < 6) return nil;
    unsigned v = 0;
    NSScanner *sc = [NSScanner scannerWithString:s];
    if (![sc scanHexInt:&v]) return nil;
    CGFloat a = 1.0;
    if (s.length >= 8) {
        unsigned av = 0;
        [[NSScanner scannerWithString:[s substringFromIndex:6]] scanHexInt:&av];
        a = (av & 0xFF) / 255.0;
    }
    return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0
                           green:((v >> 8) & 0xFF) / 255.0
                            blue:(v & 0xFF) / 255.0
                           alpha:a];
}

static NSString *KZHexFromColor(UIColor *c) {
    CGFloat r = 1, g = 0.23, b = 0.19, a = 1;
    if (![c getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat w = 1; [c getWhite:&w alpha:&a]; r = g = b = w;
    }
    int ri = (int)lround(r * 255.0), gi = (int)lround(g * 255.0), bi = (int)lround(b * 255.0);
    int ai = (int)lround(a * 255.0);
    if (ai >= 254) return [NSString stringWithFormat:@"%02X%02X%02X", ri, gi, bi];
    return [NSString stringWithFormat:@"%02X%02X%02X%02X", ri, gi, bi, ai];
}

@implementation KZColorCell {
    UIView *_dot;
    UILabel *_hexLabel;
    UIColor *_color;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier
                    specifier:(PSSpecifier *)specifier {
    if ((self = [super initWithStyle:UITableViewCellStyleDefault
                    reuseIdentifier:reuseIdentifier
                          specifier:specifier])) {
        self.selectionStyle = UITableViewCellSelectionStyleDefault;

        _hexLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _hexLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
        _hexLabel.textColor = [UIColor secondaryLabelColor];
        _hexLabel.textAlignment = NSTextAlignmentRight;
        [self.contentView addSubview:_hexLabel];

        _dot = [[UIView alloc] initWithFrame:CGRectZero];
        _dot.layer.cornerRadius = 8.0;
        _dot.layer.cornerCurve = kCACornerCurveContinuous;
        _dot.layer.borderWidth = 1.0;
        _dot.layer.borderColor = [UIColor colorWithWhite:0.5 alpha:0.35].CGColor;
        _dot.userInteractionEnabled = NO;
        [self.contentView addSubview:_dot];

        UITapGestureRecognizer *tap =
            [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(kzTap:)];
        [self.contentView addGestureRecognizer:tap];
    }
    return self;
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    id v = [specifier performGetter];
    NSString *hex = [v isKindOfClass:NSString.class] ? v : nil;
    _color = KZColorFromHexString(hex);
    if (!_color) {
        _color = [UIColor colorWithRed:1.00 green:0.23 blue:0.19 alpha:1.0];
        _hexLabel.text = hex.length ? [hex uppercaseString] : @"未设置（点这里选）";
    } else {
        _hexLabel.text = [hex uppercaseString];
    }
    _dot.backgroundColor = _color;
    self.accessoryType = UITableViewCellAccessoryNone;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.contentView.bounds;
    if (b.size.width <= 0 || b.size.height <= 0) return;
    CGFloat pad = 16.0;
    CGFloat dotW = 26.0;
    CGFloat x = b.size.width - pad - dotW;
    _dot.frame = CGRectMake(x, floorf((b.size.height - dotW) / 2.0), dotW, dotW);
    CGFloat hexW = 132.0;
    _hexLabel.frame = CGRectMake(x - 10.0 - hexW, floorf((b.size.height - 20.0) / 2.0), hexW, 20.0);
}

#pragma mark - 弹系统调色盘

- (UIViewController *)kzHostController {
    UIResponder *r = self;
    while (r && ![r isKindOfClass:[UIViewController class]]) r = r.nextResponder;
    UIViewController *vc = (UIViewController *)r;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

- (void)kzTap:(id)sender {
    UIViewController *vc = [self kzHostController];
    if (!vc) return;
    UIColorPickerViewController *picker = [[UIColorPickerViewController alloc] init];
    picker.selectedColor = _color ?: [UIColor redColor];
    picker.supportsAlpha = YES;
    picker.delegate = self;
    @try {
        UISelectionFeedbackGenerator *fb = [[UISelectionFeedbackGenerator alloc] init];
        [fb selectionChanged];
    } @catch (__unused NSException *e) {}
    [vc presentViewController:picker animated:YES completion:nil];
}

- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)viewController {
    [self kzApplyColor:viewController.selectedColor];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)viewController {
    [self kzApplyColor:viewController.selectedColor];
}

- (void)kzApplyColor:(UIColor *)color {
    if (!color) return;
    _color = color;
    NSString *hex = KZHexFromColor(color);
    _dot.backgroundColor = color;
    _hexLabel.text = hex;
    [self.specifier performSetterWithValue:hex];
}

@end

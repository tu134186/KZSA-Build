#import "../Common/KZPrefsCommon.h"

// ============================================================================
// 模块化设置页的自定义行：
//   KZIconLinkCell   —— 彩色圆角图标 + 标题 + 灰色副标题 + 右箭头（跳子页）
//   KZIconSwitchCell —— 彩色圆角图标 + 标题 + 右侧开关
//
// 样式照 DriftIsland 3.2.90 的列表行（来源 abgg332/driftisland-pub,
// prefs/Controllers.m 1942~2010 行 diHomeRowIconInfo 的图标底做法）：
//   图标底 31×31、圆角 8、颜色 16% 透明；图标 18×18 用同色 tint。
// 数据从 specifier 属性读：
//   kzIcon      SF Symbol 名
//   kzColor     颜色（十六进制，如 "#FF2D55"）
//   kzSubtitle  灰色小字（可选）
//   kzValue     右侧灰字（可选）
// ============================================================================

@interface PSSpecifier (KZIcon)
- (id)performGetter;
- (void)performSetterWithValue:(id)value;
@end

static UIColor *KZColorFromHex(NSString *hex) {
    if (![hex isKindOfClass:NSString.class]) return [UIColor systemBlueColor];
    NSString *s = [[hex stringByReplacingOccurrencesOfString:@"#" withString:@""]
                   stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]].uppercaseString;
    if (s.length != 6) return [UIColor systemBlueColor];
    unsigned int v = 0;
    if (![[NSScanner scannerWithString:s] scanHexInt:&v]) return [UIColor systemBlueColor];
    return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0
                           green:((v >> 8) & 0xFF) / 255.0
                            blue:(v & 0xFF) / 255.0 alpha:1.0];
}

#pragma mark - 公共：图标块

@interface KZIconTile : UIView
@property (nonatomic, strong) UIImageView *icon;
- (void)applyIcon:(NSString *)symbol color:(UIColor *)color;
@end

@implementation KZIconTile
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.layer.cornerRadius = 8;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.userInteractionEnabled = NO;
        _icon = [[UIImageView alloc] initWithFrame:CGRectMake(6.5, 6.5, 18, 18)];
        _icon.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:_icon];
    }
    return self;
}
- (void)applyIcon:(NSString *)symbol color:(UIColor *)color {
    self.backgroundColor = [color colorWithAlphaComponent:0.16];
    UIImageSymbolConfiguration *cfg =
        [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold];
    UIImage *img = [UIImage systemImageNamed:symbol ?: @"circle.fill"];
    self.icon.image = [img imageByApplyingSymbolConfiguration:cfg];
    self.icon.tintColor = color;
}
@end

#pragma mark - 跳子页的行

@interface KZIconLinkCell : PSTableCell
@end

@implementation KZIconLinkCell {
    KZIconTile *_tile;
    UILabel *_title;
    UILabel *_subtitle;
    UILabel *_value;
    UIImageView *_chev;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier
                    specifier:(PSSpecifier *)specifier {
    if ((self = [super initWithStyle:UITableViewCellStyleDefault
                     reuseIdentifier:reuseIdentifier specifier:specifier])) {
        self.textLabel.hidden = YES;
        self.detailTextLabel.hidden = YES;
        self.accessoryView = [[UIView alloc] initWithFrame:CGRectZero];  // 关掉系统箭头，自己画

        _tile = [[KZIconTile alloc] initWithFrame:CGRectZero];
        [self.contentView addSubview:_tile];

        _title = [UILabel new];
        _title.font = [UIFont systemFontOfSize:17];
        _title.textColor = [UIColor labelColor];
        [self.contentView addSubview:_title];

        _subtitle = [UILabel new];
        _subtitle.font = [UIFont systemFontOfSize:12];
        _subtitle.textColor = [UIColor secondaryLabelColor];
        [self.contentView addSubview:_subtitle];

        _value = [UILabel new];
        _value.font = [UIFont systemFontOfSize:16];
        _value.textColor = [UIColor secondaryLabelColor];
        _value.textAlignment = NSTextAlignmentRight;
        [self.contentView addSubview:_value];

        _chev = [[UIImageView alloc] initWithFrame:CGRectZero];
        UIImageSymbolConfiguration *cfg =
            [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
        _chev.image = [[UIImage systemImageNamed:@"chevron.right"] imageByApplyingSymbolConfiguration:cfg];
        _chev.tintColor = [UIColor tertiaryLabelColor];
        _chev.contentMode = UIViewContentModeScaleAspectFit;
        [self.contentView addSubview:_chev];

        [self refreshCellContentsWithSpecifier:specifier];
    }
    return self;
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    if (!_tile) return;
    [_tile applyIcon:[specifier propertyForKey:@"kzIcon"]
               color:KZColorFromHex([specifier propertyForKey:@"kzColor"])];
    _title.text = specifier.name;
    NSString *sub = [specifier propertyForKey:@"kzSubtitle"];
    _subtitle.text = [sub isKindOfClass:NSString.class] ? sub : nil;
    NSString *val = [specifier propertyForKey:@"kzValue"];
    _value.text = [val isKindOfClass:NSString.class] ? val : nil;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.contentView.bounds.size.height;
    CGFloat w = self.contentView.bounds.size.width;
    CGFloat x = 14;
    _tile.frame = CGRectMake(x, (h - 31) / 2.0, 31, 31);
    CGFloat tx = CGRectGetMaxX(_tile.frame) + 13;
    CGFloat chevW = 14, right = w - 14 - chevW - 6;
    _chev.frame = CGRectMake(w - 14 - 7, (h - 14) / 2.0, 7, 14);

    CGFloat valW = _value.text.length ? [_value sizeThatFits:CGSizeMake(120, h)].width + 6 : 0;
    if (valW > 0) _value.frame = CGRectMake(right - valW, 0, valW, h);

    CGFloat textRight = right - valW;
    if (_subtitle.text.length) {
        _title.frame = CGRectMake(tx, h / 2.0 - 21, textRight - tx, 21);
        _subtitle.frame = CGRectMake(tx, h / 2.0 + 1, textRight - tx, 16);
    } else {
        _title.frame = CGRectMake(tx, 0, textRight - tx, h);
    }
}

@end

#pragma mark - 带开关的行

@interface KZIconSwitchCell : PSTableCell
@end

@implementation KZIconSwitchCell {
    KZIconTile *_tile;
    UILabel *_title;
    UILabel *_subtitle;
    UISwitch *_sw;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier
                    specifier:(PSSpecifier *)specifier {
    if ((self = [super initWithStyle:UITableViewCellStyleDefault
                     reuseIdentifier:reuseIdentifier specifier:specifier])) {
        self.textLabel.hidden = YES;
        self.detailTextLabel.hidden = YES;
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _tile = [[KZIconTile alloc] initWithFrame:CGRectZero];
        [self.contentView addSubview:_tile];

        _title = [UILabel new];
        _title.font = [UIFont systemFontOfSize:17];
        _title.textColor = [UIColor labelColor];
        [self.contentView addSubview:_title];

        _subtitle = [UILabel new];
        _subtitle.font = [UIFont systemFontOfSize:12];
        _subtitle.textColor = [UIColor secondaryLabelColor];
        [self.contentView addSubview:_subtitle];

        _sw = [UISwitch new];
        [_sw addTarget:self action:@selector(kzSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        self.accessoryView = _sw;

        [self refreshCellContentsWithSpecifier:specifier];
    }
    return self;
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    if (!_tile) return;
    [_tile applyIcon:[specifier propertyForKey:@"kzIcon"]
               color:KZColorFromHex([specifier propertyForKey:@"kzColor"])];
    _title.text = specifier.name;
    NSString *sub = [specifier propertyForKey:@"kzSubtitle"];
    _subtitle.text = [sub isKindOfClass:NSString.class] ? sub : nil;
    id v = nil;
    @try { v = [specifier performGetter]; } @catch (__unused NSException *e) { }
    if (!v) v = [specifier propertyForKey:@"default"];
    _sw.on = [v boolValue];
}

- (void)kzSwitchChanged:(UISwitch *)sw {
    @try { [self.specifier performSetterWithValue:@(sw.isOn)]; } @catch (__unused NSException *e) { }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.contentView.bounds.size.height;
    CGFloat w = self.contentView.bounds.size.width;
    CGFloat x = 14;
    _tile.frame = CGRectMake(x, (h - 31) / 2.0, 31, 31);
    CGFloat tx = CGRectGetMaxX(_tile.frame) + 13;
    CGFloat textRight = w - 14 - 51 - 10;
    if (_subtitle.text.length) {
        _title.frame = CGRectMake(tx, h / 2.0 - 21, textRight - tx, 21);
        _subtitle.frame = CGRectMake(tx, h / 2.0 + 1, textRight - tx, 16);
    } else {
        _title.frame = CGRectMake(tx, 0, textRight - tx, h);
    }
}

@end

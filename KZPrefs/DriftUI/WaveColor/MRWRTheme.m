#import "MRWRTheme.h"
#import "MRWRPreferences.h"
#import <QuartzCore/QuartzCore.h>

NSArray<UIColor *> *MRWRThemeColors(void) {
    NSDictionary *values = MRWRRecommendedGradient();
    NSMutableArray *colors = [NSMutableArray arrayWithCapacity:4];
    for (NSUInteger i = 1; i <= 4; i++) {
        NSString *key = [NSString stringWithFormat:@"gradientColor%lu", (unsigned long)i];
        [colors addObject:MRWRColorFromHex(values[key], UIColor.systemPurpleColor)];
    }
    return colors;
}
UIColor *MRWRThemeAccent(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return MRWRColorFromHex(traits.userInterfaceStyle == UIUserInterfaceStyleDark
                               ? @"#B48CFF" : @"#7A2BFF", UIColor.systemPurpleColor);
    }];
}
UIColor *MRWRThemePageColor(UITraitCollection *traits) {
    (void)traits;
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *current) {
        return current.userInterfaceStyle == UIUserInterfaceStyleDark
            ? MRWRColorFromHex(@"#111322", UIColor.systemBackgroundColor)
            : MRWRColorFromHex(@"#F2F2F6", UIColor.systemGroupedBackgroundColor);
    }];
}
UIColor *MRWRThemeCellColor(UITraitCollection *traits) {
    (void)traits;
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *current) {
        return current.userInterfaceStyle == UIUserInterfaceStyleDark
            ? MRWRColorFromHex(@"#1D2033", UIColor.secondarySystemGroupedBackgroundColor)
            : UIColor.whiteColor;
    }];
}

@interface MRWRGradientHeader ()
@property(nonatomic, strong) UIView *card;
@property(nonatomic, strong) CAGradientLayer *gradient, *shade;
@property(nonatomic, strong) CAShapeLayer *motif;
@property(nonatomic, strong) UILabel *titleLabel, *subtitleLabel;
@end
@implementation MRWRGradientHeader
- (instancetype)initWithTitle:(NSString *)title subtitle:(NSString *)subtitle {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _card = [UIView new];
    _card.layer.cornerRadius = 24;
    _card.layer.masksToBounds = YES;
    [self addSubview:_card];
    _gradient = [CAGradientLayer layer];
    NSMutableArray *stops = [NSMutableArray array];
    for (UIColor *color in MRWRThemeColors()) [stops addObject:(__bridge id)color.CGColor];
    _gradient.colors = stops;
    _gradient.startPoint = CGPointMake(0, 0.15);
    _gradient.endPoint = CGPointMake(1, 0.85);
    [_card.layer addSublayer:_gradient];
    _shade = [CAGradientLayer layer];
    _shade.colors = @[(__bridge id)[UIColor colorWithWhite:0 alpha:0.34].CGColor,
                      (__bridge id)[UIColor colorWithWhite:0 alpha:0.08].CGColor];
    _shade.startPoint = CGPointZero;
    _shade.endPoint = CGPointMake(1, 0);
    [_card.layer addSublayer:_shade];
    _motif = [CAShapeLayer layer];
    _motif.fillColor = nil;
    _motif.strokeColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
    _motif.lineWidth = 5;
    _motif.lineCap = kCALineCapRound;
    [_card.layer addSublayer:_motif];
    _titleLabel = [UILabel new];
    _titleLabel.text = title;
    _titleLabel.font = [UIFont systemFontOfSize:27 weight:UIFontWeightBold];
    _titleLabel.textColor = UIColor.whiteColor;
    _titleLabel.adjustsFontForContentSizeCategory = YES;
    [_card addSubview:_titleLabel];
    _subtitleLabel = [UILabel new];
    _subtitleLabel.text = subtitle;
    _subtitleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    _subtitleLabel.textColor = [UIColor colorWithWhite:1 alpha:0.92];
    _subtitleLabel.numberOfLines = 2;
    [_card addSubview:_subtitleLabel];
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = [NSString stringWithFormat:@"%@，%@", title, subtitle];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect card = CGRectInset(self.bounds, 20, 12);
    card.size.width = MAX(0, card.size.width);
    card.size.height = MAX(0, card.size.height);
    self.card.frame = card;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.gradient.frame = self.card.bounds;
    self.shade.frame = self.card.bounds;
    CGFloat width = CGRectGetWidth(card), height = CGRectGetHeight(card);
    self.titleLabel.frame = CGRectMake(22, 29, MAX(0, width - 44), 34);
    self.subtitleLabel.frame = CGRectMake(22, 73, MAX(0, width - 44), 40);
    UIBezierPath *wave = [UIBezierPath bezierPath];
    const CGFloat levels[] = {18, 35, 55, 78, 108, 88, 58, 34, 20};
    for (NSUInteger i = 0; i < 9; i++) {
        CGFloat x = width - 105 + i * 13;
        [wave moveToPoint:CGPointMake(x, height * 0.55 - levels[i] * 0.5)];
        [wave addLineToPoint:CGPointMake(x, height * 0.55 + levels[i] * 0.5)];
    }
    self.motif.path = wave.CGPath;
    [CATransaction commit];
}
@end

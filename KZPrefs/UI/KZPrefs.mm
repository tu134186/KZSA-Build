#import "../Common/KZPrefsCommon.h"
#import "../Diag/KZDiagController.h"

@interface PSSpecifier (KZ)
- (id)performGetter;
- (void)performSetterWithValue:(id)value;
- (void)setCellClass:(Class)cls;
@end

#pragma mark - 滑块行

@interface KZStepperCell : PSTableCell
@end

@implementation KZStepperCell {
    UISlider *_slider;
    UILabel *_value;
    UILabel *_name;
    UIButton *_minus;
    UIButton *_plus;
    double _min, _max, _step;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier
                    specifier:(PSSpecifier *)specifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier specifier:specifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _min = [[specifier propertyForKey:@"min"] doubleValue];
        _max = [[specifier propertyForKey:@"max"] doubleValue];
        _step = [[specifier propertyForKey:@"step"] doubleValue];
        if (_step <= 0) _step = 0.05;
        if (_max <= _min) { _min = 0; _max = 1; }

        _name = [[UILabel alloc] init];
        _name.font = [UIFont systemFontOfSize:17];
        _name.adjustsFontSizeToFitWidth = YES;
        _name.minimumScaleFactor = 0.85;
        _name.text = [specifier propertyForKey:@"label"];

        _value = [[UILabel alloc] init];
        _value.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightRegular];
        _value.textColor = [UIColor secondaryLabelColor];
        _value.textAlignment = NSTextAlignmentRight;

        _slider = [[UISlider alloc] init];
        _slider.minimumValue = (float)_min;
        _slider.maximumValue = (float)_max;
        [_slider addTarget:self action:@selector(sliderMoved:) forControlEvents:UIControlEventValueChanged];

        _minus = [self mkBtn:@"\u2212"];
        [_minus addTarget:self action:@selector(stepDown) forControlEvents:UIControlEventTouchUpInside];
        _plus = [self mkBtn:@"+"];
        [_plus addTarget:self action:@selector(stepUp) forControlEvents:UIControlEventTouchUpInside];

        for (UIView *v in @[ _name, _value, _slider, _minus, _plus ]) [self.contentView addSubview:v];
        [self refreshCellContentsWithSpecifier:specifier];
    }
    return self;
}

- (UIButton *)mkBtn:(NSString *)t {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:t forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
    b.backgroundColor = [UIColor secondarySystemBackgroundColor];
    b.layer.cornerRadius = 11;
    b.layer.cornerCurve = kCACornerCurveContinuous;
    return b;
}

- (double)cur {
    id v = [self.specifier performGetter];
    if (!v) v = [self.specifier propertyForKey:@"default"];
    double d = [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : _min;
    if (d < _min) d = _min;
    if (d > _max) d = _max;
    return d;
}

- (void)write:(double)v {
    if (v < _min) v = _min;
    if (v > _max) v = _max;
    [self.specifier performSetterWithValue:@(v)];
    _slider.value = (float)v;
    _value.text = [NSString stringWithFormat:@"%.2f", v];
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    self.textLabel.hidden = YES;
    self.detailTextLabel.hidden = YES;
    if (!_slider) return;
    double d = [self cur];
    _slider.value = (float)d;
    _value.text = [NSString stringWithFormat:@"%.2f", d];
}

- (void)sliderMoved:(UISlider *)s { [self write:round(s.value / _step) * _step]; }
- (void)stepDown { [self write:[self cur] - _step]; }
- (void)stepUp   { [self write:[self cur] + _step]; }

- (void)layoutSubviews {
    [super layoutSubviews];
    self.titleLabel.hidden = YES;
    self.textLabel.hidden = YES;
    self.detailTextLabel.hidden = YES;
    self.textLabel.text = nil;
    self.detailTextLabel.text = nil;
    CGRect b = self.contentView.bounds;
    CGFloat w = b.size.width, h = b.size.height;
    CGFloat pad = 16, btn = 22;

    CGFloat minusX = 94;
    CGFloat plusX = w - 104;
    CGFloat valueW = 56;

    _name.frame = CGRectMake(pad, (h - 21) / 2.0, minusX - pad - 8, 21);
    _minus.frame = CGRectMake(minusX, (h - btn) / 2.0, btn, btn);

    CGFloat sx = minusX + btn + 8;
    CGFloat sw = (plusX - 8) - sx;
    _slider.frame = CGRectMake(sx, (h - 30) / 2.0, MAX(sw, 40), 30);

    _plus.frame = CGRectMake(plusX, (h - btn) / 2.0, btn, btn);
    _value.frame = CGRectMake(w - pad - valueW, (h - 20) / 2.0, valueW, 20);
}

@end

#pragma mark - 主页控制器

static void KZPaintRed(UIView *v) {
    if ([v isKindOfClass:[UILabel class]]) {
        [(UILabel *)v setTextColor:[UIColor systemRedColor]];
    } else if ([v isKindOfClass:[UIButton class]]) {
        UIButton *b = (UIButton *)v;
        [b setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
        b.tintColor = [UIColor systemRedColor];
    }
    for (UIView *s in v.subviews) KZPaintRed(s);
}

#pragma mark - 主页排版（照 DriftIsland v3.2.90：渐变卡片 + 九宫格）
// 借鉴：漂流岛 DriftIsland，作者 独白，github.com/abgg332/driftisland-pub

@interface KZTitleView : UIView
@end
@implementation KZTitleView
- (instancetype)initWithText:(NSString *)text fontSize:(CGFloat)size maxWidth:(CGFloat)w {
    if ((self = [super initWithFrame:CGRectZero])) {
        UIFont *f = nil;
        for (NSString *name in @[ @"SnellRoundhand-Bold", @"SnellRoundhand-Black",
                                  @"Zapfino", @"Noteworthy-Bold" ]) {
            UIFont *cand = [UIFont fontWithName:name size:size];
            if (cand) { f = cand; break; }
        }
        if (!f) f = [UIFont systemFontOfSize:size weight:UIFontWeightHeavy];
        UILabel *lab = [[UILabel alloc] init];
        lab.font = f;
        lab.text = text;
        lab.textAlignment = NSTextAlignmentCenter;
        lab.adjustsFontSizeToFitWidth = YES;
        lab.minimumScaleFactor = 0.5;
        lab.textColor = [UIColor colorWithWhite:0.13 alpha:1.0];
        lab.layer.shadowColor = [UIColor colorWithWhite:1.0 alpha:0.65].CGColor;
        lab.layer.shadowOffset = CGSizeMake(0, 1.5);
        lab.layer.shadowRadius = 1.0;
        lab.layer.shadowOpacity = 1.0;
        CGRect r = [text boundingRectWithSize:CGSizeMake(w, 999)
                                      options:NSStringDrawingUsesFontLeading
                                   attributes:@{ NSFontAttributeName : f } context:nil];
        CGFloat tw = MIN(w, ceil(r.size.width) + 8);
        CGFloat th = ceil(f.lineHeight) + 4;
        self.frame = CGRectMake(0, 0, tw, th);
        lab.frame = self.bounds;
        [self addSubview:lab];
    }
    return self;
}
@end

@interface KZGridCard : UIControl
@property (nonatomic, strong) UIView *iconWrap;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@end
@implementation KZGridCard
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        self.layer.cornerRadius = 16;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 0.5;
        self.layer.borderColor = [UIColor separatorColor].CGColor;

        CGFloat s = frame.size.width, iconS = 44;
        _iconWrap = [[UIView alloc] initWithFrame:CGRectMake((s - iconS) / 2.0, 14, iconS, iconS)];
        _iconWrap.layer.cornerRadius = iconS / 2.0;
        _iconWrap.layer.cornerCurve = kCACornerCurveContinuous;
        _iconWrap.userInteractionEnabled = NO;
        [self addSubview:_iconWrap];

        _iconView = [[UIImageView alloc] initWithFrame:CGRectMake(10, 10, iconS - 20, iconS - 20)];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.tintColor = [UIColor whiteColor];
        [_iconWrap addSubview:_iconView];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(4, 14 + iconS + 8, s - 8, 34)];
        _titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
        _titleLabel.textAlignment = NSTextAlignmentCenter;
        _titleLabel.numberOfLines = 2;
        _titleLabel.textColor = [UIColor labelColor];
        _titleLabel.userInteractionEnabled = NO;
        [self addSubview:_titleLabel];
    }
    return self;
}
- (void)setHighlighted:(BOOL)h {
    [super setHighlighted:h];
    [UIView animateWithDuration:0.12 animations:^{
        self.alpha = h ? 0.6 : 1.0;
        self.transform = h ? CGAffineTransformMakeScale(0.96, 0.96) : CGAffineTransformIdentity;
    }];
}
@end

@interface KZRootListController : PSListController
@end

@implementation KZRootListController {
    BOOL _kzGridBuilt;
}

#pragma mark 布局模式

- (BOOL)kzGridMode {
    id v = KZPrefRaw(@"prefsGridMode");
    return v ? [v boolValue] : NO;
}

- (void)kzToggleLayout:(id)sender {
    KZPrefSet(@"prefsGridMode", [self kzGridMode] ? @NO : @YES);
    [self kzRebuildHome];
}

#pragma mark 欢迎语

- (NSString *)kzWelcomeText {
    NSString *t = KZPrefStr(@"homeWelcomeText");
    return (t && t.length) ? t : @"好久不见，欢迎回来";
}

- (void)kzEditWelcome:(id)sender {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"修改欢迎语"
                                                              message:@"留空保存可恢复默认文字"
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = [self kzWelcomeText];
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) ws = self;
    [a addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *txt = [a.textFields.firstObject.text ?: @"" stringByTrimmingCharactersInSet:
                         [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        KZPrefSet(@"homeWelcomeText", txt);
        [ws kzRebuildHome];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

#pragma mark 九宫格条目

// kind: action = 调本页方法；scroll = 切回列表并滚到分组
- (NSArray *)kzGridItems {
    return @[
        @{ @"title": @"灵动背景", @"icon": @"sparkles",   @"kind": @"scroll", @"value": @"岛背景",   @"color": [UIColor systemBlueColor] },
        @{ @"title": @"左岛眼睛", @"icon": @"eye.fill",   @"kind": @"scroll", @"value": @"左岛眼睛", @"color": [UIColor systemPinkColor] },
        @{ @"title": @"右岛跳舞", @"icon": @"figure.dance", @"kind": @"scroll", @"value": @"右岛跳舞", @"color": [UIColor systemOrangeColor] },
        @{ @"title": @"素材目录", @"icon": @"folder.fill", @"kind": @"action", @"value": @"openMaterialDir", @"color": [UIColor systemTealColor] },
        @{ @"title": @"诊断信息", @"icon": @"stethoscope", @"kind": @"action", @"value": @"openDiagInfo",   @"color": [UIColor systemGreenColor] },
        @{ @"title": @"功能说明", @"icon": @"doc.text.fill", @"kind": @"action", @"value": @"showFeatureHelp", @"color": [UIColor systemIndigoColor] },
        @{ @"title": @"恢复默认", @"icon": @"arrow.counterclockwise", @"kind": @"action", @"value": @"resetAll", @"color": [UIColor systemRedColor] },
    ];
}

#pragma mark 顶部渐变卡片

- (NSString *)kzKeyForTag:(NSInteger)tag {
    return tag == 9101 ? kKZKeyEnabled : kKZKeyDiagMode;
}

- (void)kzBannerApply:(UIButton *)btn {
    NSString *key = [self kzKeyForTag:btn.tag];
    id v = KZPrefRaw(key);
    BOOL dflt = (btn.tag == 9101);
    BOOL on = v ? [v boolValue] : dflt;
    btn.backgroundColor = on
        ? [UIColor colorWithRed:0.29 green:0.56 blue:0.99 alpha:1.0]
        : [UIColor colorWithWhite:1.0 alpha:0.70];
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:22
                                                                                      weight:UIImageSymbolWeightSemibold];
    UIImage *img = [[UIImage systemImageNamed:(btn.tag == 9101 ? @"power" : @"stethoscope")]
                    imageByApplyingSymbolConfiguration:cfg];
    [btn setImage:img forState:UIControlStateNormal];
    btn.tintColor = on ? [UIColor whiteColor] : [UIColor colorWithWhite:0.35 alpha:1.0];
    btn.layer.shadowColor = [UIColor colorWithRed:0.29 green:0.56 blue:0.99 alpha:0.55].CGColor;
    btn.layer.shadowOffset = CGSizeZero;
    btn.layer.shadowRadius = on ? 10 : 0;
    btn.layer.shadowOpacity = on ? 1.0 : 0.0;
}

- (void)kzBannerToggleTap:(UIButton *)btn {
    NSString *key = [self kzKeyForTag:btn.tag];
    id v = KZPrefRaw(key);
    BOOL dflt = (btn.tag == 9101);
    BOOL on = v ? [v boolValue] : dflt;
    KZPrefSet(key, on ? @NO : @YES);
    [self kzBannerApply:btn];
    KZPost();
    [UIView animateWithDuration:0.1 animations:^{
        btn.transform = CGAffineTransformMakeScale(0.9, 0.9);
    } completion:^(BOOL f) {
        [UIView animateWithDuration:0.2 animations:^{ btn.transform = CGAffineTransformIdentity; }];
    }];
}

- (UIView *)kzMakeBannerWidth:(CGFloat)W {
    CGFloat H = 138.0;
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, H)];
    card.layer.cornerRadius = 22;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.clipsToBounds = YES;

    CAGradientLayer *gl = [CAGradientLayer layer];
    gl.frame = card.bounds;
    gl.startPoint = CGPointMake(0.0, 0.2);
    gl.endPoint = CGPointMake(1.0, 0.85);
    gl.colors = @[
        (id)[UIColor colorWithRed:0.70 green:0.83 blue:0.99 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.81 green:0.77 blue:0.99 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.99 green:0.76 blue:0.89 alpha:1.0].CGColor,
    ];
    [card.layer addSublayer:gl];

    CGFloat btnW = 54.0, btnGap = 14.0, rightPad = 14.0;
    CGFloat ctl1X = W - rightPad - btnW * 2 - btnGap;
    CGFloat textX = 14.0, textW = MAX(100.0, ctl1X - textX - 10.0);

    CGFloat titleH = 52.0;
    KZTitleView *title = [[KZTitleView alloc] initWithText:@"KZSA" fontSize:30.0 maxWidth:textW - 4];
    CGRect tf = title.frame;
    title.frame = CGRectMake(textX + (textW - tf.size.width) / 2.0,
                             20.0 + (titleH - tf.size.height) / 2.0,
                             tf.size.width, tf.size.height);
    [card addSubview:title];

    UIButton *titleBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    titleBtn.frame = CGRectMake(textX, 20, textW, titleH);
    [titleBtn addTarget:self action:@selector(kzToggleLayout:) forControlEvents:UIControlEventTouchUpInside];
    titleBtn.accessibilityLabel = @"KZSA";
    titleBtn.accessibilityHint = @"点击切换布局";
    [card addSubview:titleBtn];

    UIButton *welcome = [UIButton buttonWithType:UIButtonTypeCustom];
    welcome.frame = CGRectMake(textX, 78, textW, 24);
    [welcome setTitle:[self kzWelcomeText] forState:UIControlStateNormal];
    [welcome setTitleColor:[UIColor colorWithWhite:0.34 alpha:1.0] forState:UIControlStateNormal];
    welcome.titleLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightRegular];
    welcome.titleLabel.adjustsFontSizeToFitWidth = YES;
    welcome.titleLabel.minimumScaleFactor = 0.75;
    [welcome addTarget:self action:@selector(kzEditWelcome:) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:welcome];

    NSArray *ctls = @[
        @{ @"title": @"总开关", @"icon": @"power",       @"tag": @9101 },
        @{ @"title": @"诊断",   @"icon": @"stethoscope", @"tag": @9102 },
    ];
    CGFloat ctlTop = (H - (16 + 6 + btnW)) / 2.0;
    for (NSUInteger i = 0; i < ctls.count; i++) {
        NSDictionary *c = ctls[i];
        CGFloat cx = W - rightPad - btnW - (ctls.count - 1 - i) * (btnW + btnGap);

        UILabel *lab = [[UILabel alloc] initWithFrame:CGRectMake(cx - 8, ctlTop, btnW + 16, 16)];
        lab.text = c[@"title"];
        lab.textAlignment = NSTextAlignmentCenter;
        lab.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        lab.textColor = [UIColor colorWithWhite:0.30 alpha:1.0];
        [card addSubview:lab];

        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame = CGRectMake(cx, ctlTop + 22, btnW, btnW);
        btn.layer.cornerRadius = btnW / 2.0;
        btn.layer.cornerCurve = kCACornerCurveContinuous;
        btn.layer.borderWidth = 1.0;
        btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.80].CGColor;
        btn.tag = [c[@"tag"] integerValue];
        btn.accessibilityLabel = c[@"title"];
        [btn addTarget:self action:@selector(kzBannerToggleTap:) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:btn];
        [self kzBannerApply:btn];
    }
    return card;
}

#pragma mark 九宫格

- (CGFloat)kzCellWidth {
    CGFloat w = self.tableView.bounds.size.width - 32;
    if (w < 240) w = self.tableView.bounds.size.width - 32;
    return floor((w - 24) / 3.0);
}

- (UIView *)kzMakeGridHeaderWidth:(CGFloat)W {
    CGFloat inset = 16;
    UIView *wrap = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 100)];
    wrap.backgroundColor = [UIColor clearColor];

    UIView *banner = [self kzMakeBannerWidth:(W - inset * 2)];
    banner.frame = CGRectMake(inset, 8, W - inset * 2, 138);
    [wrap addSubview:banner];

    CGFloat cellW = [self kzCellWidth];
    CGFloat cellH = ceil(cellW * 0.98);
    NSArray *items = [self kzGridItems];
    CGFloat y = CGRectGetMaxY(banner.frame) + 18;

    for (NSUInteger i = 0; i < items.count; i++) {
        NSDictionary *it = items[i];
        NSUInteger col = i % 3, row = i / 3;
        CGFloat x = inset + col * (cellW + 12);
        CGFloat cy = y + row * (cellH + 12);

        KZGridCard *card = [[KZGridCard alloc] initWithFrame:CGRectMake(x, cy, cellW, cellH)];
        UIColor *c0 = it[@"color"];
        card.iconWrap.backgroundColor = [c0 colorWithAlphaComponent:0.92];
        card.iconWrap.layer.shadowColor = c0.CGColor;
        card.iconWrap.layer.shadowOffset = CGSizeZero;
        card.iconWrap.layer.shadowRadius = 8;
        card.iconWrap.layer.shadowOpacity = 0.35;
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:20
                                                                                          weight:UIImageSymbolWeightSemibold];
        UIImage *icon = [UIImage systemImageNamed:it[@"icon"]] ?: [UIImage systemImageNamed:@"circle"];
        card.iconView.image = [icon imageByApplyingSymbolConfiguration:cfg];
        card.titleLabel.text = it[@"title"];
        card.tag = (NSInteger)i;
        [card addTarget:self action:@selector(kzGridCardTap:) forControlEvents:UIControlEventTouchUpInside];
        [wrap addSubview:card];
    }
    NSUInteger rows = (items.count + 2) / 3;
    wrap.frame = CGRectMake(0, 0, W, y + rows * (cellH + 12) - 12 + 18);
    return wrap;
}

- (void)kzGridCardTap:(KZGridCard *)card {
    NSArray *items = [self kzGridItems];
    if (card.tag < 0 || card.tag >= (NSInteger)items.count) return;
    NSDictionary *it = items[(NSUInteger)card.tag];
    NSString *val = it[@"value"];
    if ([it[@"kind"] isEqualToString:@"action"]) {
        SEL sel = NSSelectorFromString(val);
        if ([self respondsToSelector:sel]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            [self performSelector:sel];
#pragma clang diagnostic pop
        }
    } else {
        KZPrefSet(@"prefsGridMode", @NO);
        [self kzRebuildHome];
        NSString *grp = val;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [self kzScrollToGroupNamed:grp]; });
    }
}

- (void)kzScrollToGroupNamed:(NSString *)name {
    if (!name.length) return;
    NSArray *specs = self.specifiers;
    for (NSUInteger i = 0; i < specs.count; i++) {
        PSSpecifier *s = specs[i];
        NSString *label = [s propertyForKey:@"label"];
        if (!label) label = s.name;
        if (![label isKindOfClass:NSString.class]) continue;
        if ([label isEqualToString:name]) {
            NSIndexPath *ip = [NSIndexPath indexPathForRow:(NSInteger)i inSection:0];
            @try { [self.tableView scrollToRowAtIndexPath:ip atScrollPosition:UITableViewScrollPositionTop animated:YES]; }
            @catch (...) { }
            return;
        }
    }
}

#pragma mark 重建

- (UIView *)kzMakeHomeHeaderWidth:(CGFloat)W {
    if ([self kzGridMode]) return [self kzMakeGridHeaderWidth:W];
    UIView *wrap = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 150)];
    UIView *banner = [self kzMakeBannerWidth:(W - 32)];
    banner.frame = CGRectMake(16, 8, W - 32, 138);
    [wrap addSubview:banner];
    return wrap;
}

- (void)kzRebuildHome {
    _specifiers = nil;
    [self reloadSpecifiers];
    CGFloat w = self.tableView.bounds.size.width;
    if (w < 1) w = [UIScreen mainScreen].bounds.size.width;
    [self.tableView setTableHeaderView:[self kzMakeHomeHeaderWidth:w]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self kzRebuildHome];
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)c {
    [super viewWillTransitionToSize:size withTransitionCoordinator:c];
    [c animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
        [self.tableView setTableHeaderView:[self kzMakeHomeHeaderWidth:size.width]];
    }];
}

- (id)specifiers {
    if (_specifiers == nil) {
        KZEyeMigrateLegacy();
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
        Class stepper = NSClassFromString(@"KZStepperCell");
        for (PSSpecifier *s in _specifiers) {
            if ([s propertyForKey:@"action"]) [s setTarget:self];
            if ([s propertyForKey:@"step"] && stepper) {
                [s setProperty:stepper forKey:@"cellClass"];
                if ([s respondsToSelector:@selector(setCellClass:)]) [s setCellClass:stepper];
            }
        }
    }
    return _specifiers;
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return;
    KZPrefSet(key, value);
    KZPost();
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    id v = key ? KZPrefRaw(key) : nil;
    if (!v) v = [specifier propertyForKey:@"default"];
    return v;
}

// 「恢复默认」显示红色
- (void)tableView:(UITableView *)tv willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)ip {
    NSString *act = nil;
    @try {
        id sp = [cell valueForKey:@"specifier"];
        if ([sp respondsToSelector:@selector(propertyForKey:)]) act = [sp propertyForKey:@"action"];
    } @catch (...) {}
    if ([act isKindOfClass:[NSString class]] && [act isEqualToString:@"resetAll"]) KZPaintRed(cell);
}

- (void)kzShowDirHelp:(NSString *)path {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"素材目录"
                                                               message:[NSString stringWithFormat:@"没找到 Filza。\n素材目录在：\n%@", path]
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"复制路径" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [UIPasteboard generalPasteboard].string = path;
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

// 打开素材目录：跳去 Filza（filza://view<路径>）；没装 Filza 就弹路径 + 复制
- (void)openMaterialDir {
    NSString *path = @"/var/mobile/DynamicIsland";
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    if (!([fm fileExistsAtPath:path isDirectory:&isDir] && isDir)) {
        NSString *root = KZPrefStr(kKZKeyDanceRoot);
        if ([root isKindOfClass:[NSString class]] && root.length &&
            [fm fileExistsAtPath:root isDirectory:&isDir] && isDir) path = root;
    }
    NSString *enc = [path stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]];
    NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"filza://view%@", enc ?: @""]];
    if (!u) { [self kzShowDirHelp:path]; return; }
    __weak KZRootListController *ws = self;
    [[UIApplication sharedApplication] openURL:u options:@{} completionHandler:^(BOOL success) {
        if (success) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            KZRootListController *ss = ws;
            if (ss) [ss kzShowDirHelp:path];
        });
    }];
}

- (void)openDiagInfo {
    KZDiagController *vc = [[KZDiagController alloc] init];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)showFeatureHelp {
    NSString *msg = @"【开关】\n"
                    @"启用插件：总开关\n"
                    @"隐藏红点：藏掉系统原红点，只留插件素材\n"
                    @"呼吸闪烁：素材一明一暗\n"
                    @"录屏加长：录屏时岛拉长到 193pt\n"
                    @"右岛跳舞：岛右边播放跳舞素材\n"
                    @"反向旋转：写轮眼逆转\n"
                    @"\n"
                    @"【素材】\n"
                    @"左岛素材：左岛 + 分离小岛共用；点一下切换，长按删除；支持图片 / zip / 多选图片\n"
                    @"右岛素材：右侧跳舞动画；点一下切换，长按删除；支持 zip / 多选图片\n"
                    @"素材目录：用 Filza 打开 /var/mobile/DynamicIsland\n"
                    @"左岛眼睛：动画速度 / 素材大小 / 水平位置 / 垂直位置 / 呼吸快慢 / 闪到多暗\n"
                    @"右岛跳舞：跳舞大小 / 跳舞速度 / 水平位置 / 垂直位置（独立不共用）\n"
                    @"\n"
                    @"【素材格式（一眼看懂）】\n"
                    @"● 写轮眼：PNG 单张 · 透明底 · 建议 256×256\n"
                    @"   文件名 = 素材名：单勾玉.png\n"
                    @"   目录：/var/mobile/DynamicIsland/eye_sets/\n"
                    @"● 跳舞素材：PNG 连续帧 replay1.png、replay2.png …\n"
                    @"   最多 200 帧，建议 20～40 帧（10fps 播 = 2～4 秒循环）\n"
                    @"   文件夹名 = 素材名：dance_sets/小蛇/replay1.png\n"
                    @"   目录：/var/mobile/DynamicIsland/dance_sets/\n"
                    @"● 内置小狗：/var/mobile/DynamicIsland/dance/replay1.png ~ replay20.png\n"
                    @"● 导入：点最下面「导入素材」选图片 / zip（名字 = 文件名 / zip 名），也可以自己用 Filza 放进上面目录\n"
                    @"● 坏 zip 会直接提示原因：不是 zip / 有密码 / 格式不支持 / 校验不通过 / 文件太大或太多\n"
                    @"\n"
                    @"【诊断】\n"
                    @"诊断模式：默认关；打开后逐帧记录 左眼(e 行) / 右岛(f 行) / 容器(v 行) 日志\n"
                    @"诊断信息：显示摘要（版本 / 机型 / 屏宽 / 当前左右岛素材 / 异常计数 / 上次录屏）+ 最近日志（最多 20000 字），可复制 / 清空\n"
                    @"\n"
                    @"【恢复默认】只重置设置，不删素材";
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"插件功能详细说明"
                                                               message:msg
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"明白了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)resetAll {
    // 只重置设置，不删导入的素材（左岛素材 / 跳舞素材都留着，只是切回默认）
    KZPrefClear(kKZKeyEyePreset);
    KZPrefClear(kKZKeyScale);
    KZPrefClear(kKZKeyOffX);
    KZPrefClear(kKZKeyOffY);
    KZPrefClear(kKZKeyDuration);
    KZPrefClear(kKZKeyEnabled);
    KZPrefClear(kKZKeyBreathe);
    KZPrefClear(kKZKeyBreatheDur);
    KZPrefClear(kKZKeyBreatheMin);
    KZPrefClear(kKZKeyHideDot);
    KZPrefClear(kKZKeyStretchOn);
    KZPrefClear(kKZKeyDanceOn);
    KZPrefClear(kKZKeyDanceSpeed);
    KZPrefClear(kKZKeyDanceSet);
    KZPrefClear(kKZKeyEyeSet);
    KZPrefClear(kKZKeyReverseSpin);
    KZPrefClear(kKZKeyDanceScale);
    KZPrefClear(kKZKeyDanceOffX);
    KZPrefClear(kKZKeyDanceOffY);
    KZPrefClear(kKZKeyDiagMode);
    KZPrefClear(kKZKeyBGOn);
    KZPrefClear(kKZKeyBGSet);
    KZPrefClear(kKZKeyBGScale);
    KZPrefClear(kKZKeyBGOffX);
    KZPrefClear(kKZKeyBGOffY);
    KZPost();
    _specifiers = nil;
    [self reloadSpecifiers];
}

@end

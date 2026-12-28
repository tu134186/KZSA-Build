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
    // 2.9.11：值改成 150ms 合并写入后，这里要自己记一下「刚拖到的值」，
    // 否则连点 +／- 时 performGetter 读到的还是磁盘上的旧值，第二下会原地踏步。
    double _pending;
    BOOL _hasPending;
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
    if (_hasPending) return _pending;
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
    _pending = v;
    _hasPending = YES;
    _slider.value = (float)v;
    _value.text = [NSString stringWithFormat:@"%.2f", v];
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    self.textLabel.hidden = YES;
    self.detailTextLabel.hidden = YES;
    if (!_slider) return;
    _hasPending = NO;          // 外部刷新（恢复默认/重新载入）时以磁盘上的值为准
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


#pragma mark - 主页排版（照 DriftIsland v3.2.90：渐变卡片 + 九宫格）
// 借鉴：漂流岛 DriftIsland，作者 独白，github.com/abgg332/driftisland-pub

// ===== 以下 KZTitleView 直接照抄 DriftIsland 3.2.90 的 DI3DTitleView =====
// 来源：abgg332/driftisland-pub  prefs/Controllers.m 第 894~941 行（作者 独白）
@interface KZTitleView : UIView
- (instancetype)initWithText:(NSString *)text fontSize:(CGFloat)size maxWidth:(CGFloat)maxW;
@end

@implementation KZTitleView

static UIFont *KZ3DTitleFont(CGFloat size) {
    /* 与参考图同类的连笔花体 —— 系统内置 Snell Roundhand(粗), 依次回退 */
    NSArray<NSString *> *names = @[@"SnellRoundhand-Bold", @"SnellRoundhand", @"SavoyeLETPlain", @"Zapfino"];
    for (NSString *n in names) {
        UIFont *f = [UIFont fontWithName:n size:size];
        if (f) return f;
    }
    return [UIFont italicSystemFontOfSize:size];
}

- (instancetype)initWithText:(NSString *)text fontSize:(CGFloat)size maxWidth:(CGFloat)maxW {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.backgroundColor = [UIColor clearColor];
    self.userInteractionEnabled = NO;
    self.clipsToBounds = NO;

    UIFont *font = KZ3DTitleFont(size);
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.alignment = NSTextAlignmentCenter;
    NSDictionary *attrs = @{NSFontAttributeName: font, NSParagraphStyleAttributeName: ps};
    CGSize sz = [text sizeWithAttributes:attrs];
    while (ceil(sz.width) + 30.0 > maxW && size > 13.0) {
        size -= 1.0;
        font = KZ3DTitleFont(size);
        attrs = @{NSFontAttributeName: font, NSParagraphStyleAttributeName: ps};
        sz = [text sizeWithAttributes:attrs];
    }
    CGFloat w = MIN(maxW, ceil(sz.width) + 30.0);
    CGFloat h = ceil(sz.height) + 16.0;
    self.frame = CGRectMake(0, 0, w, h);

    UILabel *lab = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, w, h)];
    lab.text = text;
    lab.font = font;
    lab.textAlignment = NSTextAlignmentCenter;
    lab.backgroundColor = [UIColor clearColor];
    lab.userInteractionEnabled = NO;
    lab.textColor = [UIColor colorWithRed:0.07 green:0.07 blue:0.08 alpha:1.0];   /* 近纯黑 */
    lab.layer.allowsEdgeAntialiasing = YES;
    [self addSubview:lab];
    return self;
}

@end

@interface KZRootListController : PSListController
@end

@implementation KZRootListController {
    CGFloat _kzHeaderWidth;
}

#pragma mark - 顶部渐变卡（照 DriftIsland 3.2.90 diMakeGridBannerWidth: 第 5462~5580 行）

- (NSString *)kzWelcomeText {
    NSString *t = KZPrefStr(@"homeWelcomeText");
    return (t && t.length) ? t : @"好久不见，欢迎回来";
}

// 2.9.11：顶部卡片里的欢迎语按钮（tag 9201）
- (UIButton *)kzWelcomeButton {
    UIButton *found = nil;
    NSMutableArray *stack = [NSMutableArray array];
    UIView *h = self.table.tableHeaderView;
    if (h) [stack addObject:h];
    NSInteger guard = 0;
    while (stack.count && guard++ < 400) {
        UIView *v = [stack lastObject]; [stack removeLastObject];
        if ([v isKindOfClass:[UIButton class]] && v.tag == 9201) { found = (UIButton *)v; break; }
        for (UIView *sub in v.subviews) [stack addObject:sub];
    }
    return found;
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
        // 2.9.11：按固定 tag 找欢迎语按钮（旧写法靠标题里有没有「欢迎/好久」，
        // 用户把欢迎语改成别的词以后就再也找不到，只能重启设置页）
        UIButton *wb = [ws kzWelcomeButton];
        if (wb) [wb setTitle:[ws kzWelcomeText] forState:UIControlStateNormal];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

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
        : [UIColor colorWithWhite:1.0 alpha:0.72];
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:22
                                                                                      weight:UIImageSymbolWeightSemibold];
    UIImage *img = [[UIImage systemImageNamed:(btn.tag == 9101 ? @"power" : @"waveform.path.ecg")]
                    imageByApplyingSymbolConfiguration:cfg];
    [btn setImage:img forState:UIControlStateNormal];
    btn.tintColor = on ? [UIColor whiteColor] : [UIColor colorWithWhite:0.32 alpha:1.0];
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

    UIButton *welcome = [UIButton buttonWithType:UIButtonTypeCustom];
    welcome.tag = 9201;   // 2.9.11：固定标记，改欢迎语时不再靠标题文字找按钮
    welcome.frame = CGRectMake(textX, 78, textW, 24);
    [welcome setTitle:[self kzWelcomeText] forState:UIControlStateNormal];
    [welcome setTitleColor:[UIColor colorWithWhite:0.34 alpha:1.0] forState:UIControlStateNormal];
    welcome.titleLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightRegular];
    welcome.titleLabel.adjustsFontSizeToFitWidth = YES;
    welcome.titleLabel.minimumScaleFactor = 0.75;
    [welcome addTarget:self action:@selector(kzEditWelcome:) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:welcome];

    NSArray *ctls = @[
        @{ @"title": @"总开关", @"tag": @9101 },
        @{ @"title": @"诊断",   @"tag": @9102 },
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
        btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.85].CGColor;
        btn.tag = [c[@"tag"] integerValue];
        btn.accessibilityLabel = c[@"title"];
        [btn addTarget:self action:@selector(kzBannerToggleTap:) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:btn];
        [self kzBannerApply:btn];
    }
    return card;
}

#pragma mark - 表头

- (void)kzRefreshHeader {
    CGFloat w = self.table.bounds.size.width;
    if (w < 1) w = [UIScreen mainScreen].bounds.size.width;
    UIView *wrap = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 152)];
    UIView *banner = [self kzMakeBannerWidth:(w - 32)];
    banner.frame = CGRectMake(16, 10, w - 32, 138);
    [wrap addSubview:banner];
    [self.table setTableHeaderView:wrap];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.table.bounds.size.width;
    if (w < 1) return;
    if (fabs(w - _kzHeaderWidth) > 0.5) {
        _kzHeaderWidth = w;
        [self kzRefreshHeader];
    }
}

#pragma mark - specifiers

- (void)kzResolveCells {
    for (PSSpecifier *s in _specifiers) {
        id cc = [s propertyForKey:@"cellClass"];
        if ([cc isKindOfClass:NSString.class]) {
            Class cls = NSClassFromString(cc);
            if (cls) {
                [s setProperty:cls forKey:@"cellClass"];
                if ([s respondsToSelector:@selector(setCellClass:)]) [s setCellClass:cls];
            }
        }
        if ([s propertyForKey:@"action"]) [s setTarget:self];
        Class stepper = NSClassFromString(@"KZStepperCell");
        if ([s propertyForKey:@"step"] && stepper) {
            [s setProperty:stepper forKey:@"cellClass"];
            if ([s respondsToSelector:@selector(setCellClass:)]) [s setCellClass:stepper];
        }
    }
}

- (id)specifiers {
    if (_specifiers == nil) {
        KZEyeMigrateLegacy();
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
        [self kzResolveCells];
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"KZSA";
}

#pragma mark - 偏好读写

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return;
    KZPrefSetCoalesced(key, value);   // 2.9.11：停手 150ms 才落盘 + 只发一次通知
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    id v = key ? KZPrefRaw(key) : nil;
    if (!v) v = [specifier propertyForKey:@"default"];
    return v;
}

#pragma mark - 工具动作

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
                    @"左岛眼睛：素材 / 速度 / 大小 / 位置 / 呼吸 / 反向旋转\n"
                    @"右岛跳舞：素材 / 大小 / 速度 / 位置（独立不共用）\n"
                    @"\n"
                    @"【素材目录】/var/mobile/DynamicIsland\n"
                    @"● 写轮眼：PNG 单张 · 透明底 · 建议 256×256\n"
                    @"   eye_sets/单勾玉.png\n"
                    @"● 跳舞素材：PNG 连续帧 replay1.png、replay2.png …\n"
                    @"   最多 200 帧，建议 20～40 帧\n"
                    @"   dance_sets/小蛇/replay1.png\n"
                    @"● 也可以点各页「导入素材」从相册或文件选\n"
                    @"\n"
                    @"【诊断】\n"
                    @"诊断模式：默认关；打开后逐帧记录日志\n"
                    @"诊断信息：查看摘要与最近日志，可复制 / 清空\n"
                    @"\n"
                    @"【恢复默认】只重置设置，不删素材";
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"功能说明"
                                                               message:msg
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"明白了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)resetAll {
    KZPrefFlushPending();          // 2.9.11：先把待写的改动落下，免得重置后被迟到的写入覆盖
    KZPrefClear(@"homeWelcomeText");   // 2.9.11：欢迎语也属于界面设置，一起恢复默认文字
    KZPrefClear(kKZKeyEyeOn);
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
    KZPost();
    _specifiers = nil;
    [self reloadSpecifiers];
    [self kzRefreshHeader];
}

@end

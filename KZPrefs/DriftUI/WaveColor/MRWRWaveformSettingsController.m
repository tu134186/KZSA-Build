#import "MRWRWaveformSettingsController.h"
#import "MRWRColorPickerCell.h"
#import "MRWRPreferences.h"
#import "MRWRTheme.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

@interface MRWRPreviewView : UIView
@property(nonatomic, copy) NSDictionary *values;
@property(nonatomic, strong) UILabel *titleLabel;
@property(nonatomic, strong) UILabel *captionLabel;
@property(nonatomic, strong) CAGradientLayer *gradient;
@property(nonatomic, strong) CAShapeLayer *barMask;
@end

@implementation MRWRPreviewView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _titleLabel = [UILabel new];
    _titleLabel.text = @"频谱颜色";
    _titleLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    _titleLabel.textColor = UIColor.labelColor;
    [self addSubview:_titleLabel];
    _captionLabel = [UILabel new];
    _captionLabel.font = [UIFont systemFontOfSize:13];
    _captionLabel.textColor = UIColor.secondaryLabelColor;
    _captionLabel.textAlignment = NSTextAlignmentCenter;
    [self addSubview:_captionLabel];
    _gradient = [CAGradientLayer layer];
    _barMask = [CAShapeLayer layer];
    _gradient.mask = _barMask;
    [self.layer addSublayer:_gradient];
    _values = MRWRReadPreferences();
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = @"波形颜色预览";
    return self;
}
- (void)setValues:(NSDictionary *)values {
    _values = [values copy];
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.bounds);
    self.titleLabel.frame = CGRectMake(22, 18, MAX(0, width - 44), 24);
    self.captionLabel.frame = CGRectMake(22, 148, MAX(0, width - 44), 22);
    CGRect plot = CGRectMake(30, 58, MAX(0, width - 60), 76);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.gradient.frame = plot;
    self.barMask.frame = self.gradient.bounds;
    const CGFloat levels[] = {0.20,0.32,0.48,0.66,0.83,0.52,0.36,0.72,0.96,
        0.62,0.43,0.80,1.0,0.69,0.38,0.57,0.88,0.70,0.46,0.64,0.37,0.25,0.16};
    NSUInteger count = sizeof(levels) / sizeof(levels[0]);
    CGFloat step = CGRectGetWidth(plot) / count;
    CGFloat barWidth = MAX(2, MIN(8, step * 0.60));
    UIBezierPath *bars = [UIBezierPath bezierPath];
    for (NSUInteger i = 0; i < count; i++) {
        CGFloat height = levels[i] * CGRectGetHeight(plot);
        CGRect bar = CGRectMake(i * step + (step - barWidth) * 0.5,
            (CGRectGetHeight(plot) - height) * 0.5, barWidth, height);
        [bars appendPath:[UIBezierPath bezierPathWithRoundedRect:bar cornerRadius:barWidth * 0.5]];
    }
    self.barMask.path = bars.CGPath;
    NSString *mode = self.values[@"colorMode"];
    NSMutableArray *colors = [NSMutableArray array];
    if ([mode isEqualToString:@"solid"]) {
        UIColor *color = MRWRColorFromHex(self.values[@"waveColor"], UIColor.systemBlueColor);
        [colors addObject:(__bridge id)color.CGColor];
        [colors addObject:(__bridge id)color.CGColor];
        self.captionLabel.text = @"单色波形";
    } else {
        for (NSUInteger i = 1; i <= 4; i++) {
            NSString *key = [NSString stringWithFormat:@"gradientColor%lu", (unsigned long)i];
            UIColor *color = MRWRColorFromHex(self.values[key], UIColor.systemBlueColor);
            [colors addObject:(__bridge id)color.CGColor];
        }
        self.captionLabel.text = [mode isEqualToString:@"artwork"]
            ? @"封面色在播放器中生效" : @"自定义渐变波形";
    }
    self.gradient.colors = colors;
    NSInteger direction = [self.values[@"gradientDirection"] integerValue];
    self.gradient.startPoint = direction == 1 ? CGPointMake(0.5,0) :
        direction == 0 ? CGPointMake(0,0.5) : CGPointMake(0,0);
    self.gradient.endPoint = direction == 1 ? CGPointMake(0.5,1) :
        direction == 0 ? CGPointMake(1,0.5) : CGPointMake(1,1);
    self.gradient.opacity = [self.values[@"enabled"] boolValue] ? 1.0 : 0.28;
    if (![self.values[@"enabled"] boolValue]) self.captionLabel.text = @"配色已关闭";
    self.accessibilityValue = self.captionLabel.text;
    [CATransaction commit];
}
@end

#pragma mark - 色彩模式分段控件 cell (图二: 单色 / 自定义渐变 / 封面渐变)

@interface MRWRModeSegmentCell : UITableViewCell
@property(nonatomic, strong) UISegmentedControl *segment;
@end
@implementation MRWRModeSegmentCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    self = [super initWithStyle:style reuseIdentifier:identifier];
    if (self) {
        self.backgroundColor = MRWRThemeCellColor(UITraitCollection.currentTraitCollection);
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _segment = [[UISegmentedControl alloc] initWithItems:@[@"单色", @"自定义渐变", @"封面渐变"]];
        _segment.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_segment];
        [NSLayoutConstraint activateConstraints:@[
            [_segment.leadingAnchor constraintEqualToAnchor:self.contentView.layoutMarginsGuide.leadingAnchor],
            [_segment.trailingAnchor constraintEqualToAnchor:self.contentView.layoutMarginsGuide.trailingAnchor],
            [_segment.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:9],
            [_segment.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-9],
        ]];
    }
    return self;
}
- (void)prepareForReuse {
    [super prepareForReuse];
    self.backgroundColor = MRWRThemeCellColor(self.traitCollection);
}
@end

#pragma mark - 配置行 cell (图二: 左侧彩色圆角图标 + 标题 + 右侧 hex/值 + 圆点/箭头)

@interface MRWRConfigRowCell : UITableViewCell
@property(nonatomic, strong) UIView *iconBox;
@property(nonatomic, strong) UIImageView *iconView;
@property(nonatomic, strong) UIView *swatch;
@property(nonatomic, strong) UILabel *valueLabel;
@property(nonatomic, assign) BOOL isDirection;
@end
@implementation MRWRConfigRowCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    self = [super initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:identifier];
    if (self) {
        self.backgroundColor = MRWRThemeCellColor(UITraitCollection.currentTraitCollection);
        self.tintColor = MRWRThemeAccent();
        /* 左侧彩色圆角图标容器 */
        _iconBox = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 30, 30)];
        _iconBox.layer.cornerRadius = 8;
        _iconBox.layer.cornerCurve = kCACornerCurveContinuous;
        _iconView = [[UIImageView alloc] initWithFrame:CGRectMake(7, 7, 16, 16)];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        [_iconBox addSubview:_iconView];
        self.imageView.image = nil;
        [self.contentView addSubview:_iconBox];
        /* 右侧色点 */
        _swatch = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 26, 26)];
        _swatch.layer.cornerRadius = 13;
        _swatch.layer.borderWidth = 0.5;
        /* 右侧 hex/值 */
        _valueLabel = [UILabel new];
        _valueLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
        _valueLabel.textColor = UIColor.secondaryLabelColor;
        _valueLabel.textAlignment = NSTextAlignmentRight;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = CGRectGetHeight(self.contentView.bounds);
    CGFloat w = CGRectGetWidth(self.contentView.bounds);
    CGFloat left = self.contentView.layoutMargins.left;
    self.iconBox.center = CGPointMake(left + 15, h / 2);
    /* 文字从图标右侧开始, 避免重叠 */
    CGRect tf = self.textLabel.frame;
    tf.origin.x = CGRectGetMaxX(self.iconBox.frame) + 12;
    self.textLabel.frame = tf;
    CGFloat valueRight = self.isDirection ? (w - 30) : (w - 43);
    [self.valueLabel sizeToFit];
    CGFloat vw = CGRectGetWidth(self.valueLabel.frame);
    self.valueLabel.frame = CGRectMake(valueRight - vw, 0, vw, h);
    if (!self.isDirection) {
        self.swatch.center = CGPointMake(w - 30, h / 2);
    }
}
/* glyph 为 nil 时只画色点背景, 不显示符号 */
- (void)configureTitle:(NSString *)title icon:(NSString *)glyph bg:(UIColor *)bg fg:(UIColor *)fg {
    self.backgroundColor = MRWRThemeCellColor(self.traitCollection);
    self.textLabel.text = title;
    self.textLabel.textColor = UIColor.labelColor;
    self.detailTextLabel.text = nil;
    self.iconBox.backgroundColor = bg;
    if (glyph) {
        UIImage *img = [UIImage systemImageNamed:glyph];
        self.iconView.image = [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        self.iconView.tintColor = fg;
        self.iconView.hidden = NO;
    } else {
        self.iconView.hidden = YES;
    }
}
- (void)configureColorValue:(NSString *)hex color:(UIColor *)color {
    self.isDirection = NO;
    self.valueLabel.text = hex;
    self.swatch.hidden = NO;
    self.swatch.backgroundColor = color;
    self.swatch.layer.borderColor = UIColor.separatorColor.CGColor;
    self.accessoryType = UITableViewCellAccessoryNone;
    if (![self.swatch isDescendantOfView:self.contentView]) [self.contentView addSubview:self.swatch];
    if (![self.valueLabel isDescendantOfView:self.contentView]) [self.contentView addSubview:self.valueLabel];
    [self setNeedsLayout];
}
- (void)configureDirectionValue:(NSString *)text {
    self.isDirection = YES;
    self.swatch.hidden = YES;
    self.valueLabel.text = text;
    self.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    if (![self.valueLabel isDescendantOfView:self.contentView]) [self.contentView addSubview:self.valueLabel];
    [self setNeedsLayout];
}
- (void)prepareForReuse {
    [super prepareForReuse];
    self.backgroundColor = MRWRThemeCellColor(self.traitCollection);
    self.accessoryType = UITableViewCellAccessoryNone;
    self.accessoryView = nil;
    self.swatch.hidden = NO;
}
@end

@interface MRWRWaveformSettingsController ()
@property(nonatomic, strong) UITableView *tableView;
@property(nonatomic, copy) NSDictionary *values;
@property(nonatomic, strong) MRWRPreviewView *preview;
@property(nonatomic, copy) NSString *colorKey;
@property(nonatomic, weak) UIColorPickerViewController *activePicker;
@property(nonatomic) BOOL updatingPicker, colorWriteErrorShown;
@property(nonatomic, copy) NSString *runtimeStatus;
@end

@implementation MRWRWaveformSettingsController
- (void)loadView {
    UITableView *table = [[UITableView alloc] initWithFrame:UIScreen.mainScreen.bounds
        style:UITableViewStyleInsetGrouped];
    table.dataSource = self;
    table.delegate = self;
    self.tableView = table;
    self.view = table;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.values = MRWRReadPreferences();
    self.runtimeStatus = @"等待播放器连接";
    self.title = @"频谱颜色";
    self.tableView.backgroundColor = MRWRThemePageColor(self.traitCollection);
    self.tableView.tintColor = MRWRThemeAccent();
    self.tableView.rowHeight = 54;
    self.tableView.estimatedRowHeight = 54;
    self.tableView.sectionHeaderTopPadding = 10;
    [self.tableView registerClass:MRWRModeSegmentCell.class forCellReuseIdentifier:@"Mode"];
    [self.tableView registerClass:MRWRConfigRowCell.class forCellReuseIdentifier:@"Config"];
    /* 3.2.52: 删除底部版权脚注(用户要求) */
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.tableView.backgroundColor = MRWRThemePageColor(self.traitCollection);
    self.tableView.tintColor = MRWRThemeAccent();
    [self reloadValues];
}
- (void)reloadValues {
    self.values = MRWRReadPreferences();
    if (self.preview.superview) self.preview.values = self.values;
    NSString *runtimeFile = [MRWRResolvedPreferencesPath().stringByDeletingLastPathComponent
        stringByAppendingPathComponent:@"org.local.mruwavecolorrebuild.runtime.plist"];
    NSDictionary *runtime = [NSDictionary dictionaryWithContentsOfFile:runtimeFile];
    NSString *state = runtime[@"state"];
    NSDate *updated = runtime[@"updatedAt"];
    BOOL fresh = [runtime[@"version"] isEqual:@"0.4.0"] &&
        [updated isKindOfClass:NSDate.class] &&
        fabs([updated timeIntervalSinceNow]) <= 120;
    if (![self.values[@"enabled"] boolValue]) self.runtimeStatus = @"配色已关闭";
    else if (!fresh) self.runtimeStatus = @"等待播放器连接";
    else if ([state isEqualToString:@"applied"]) self.runtimeStatus = @"最近已应用配色";
    else if ([state isEqualToString:@"hooked"]) self.runtimeStatus = @"已找到播放器";
    else if ([state isEqualToString:@"loaded"]) self.runtimeStatus = @"等待打开播放器";
    else self.runtimeStatus = @"等待播放器连接";
    [self.tableView reloadData];
}

/* 3.2.50 图二布局: 0 基础开关(不变) / 1 色彩模式 / 2 单色模式配置 / 3 渐变模式配置 */
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    (void)tableView;
    return 4;
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView;
    const NSInteger rows[] = {2, 1, 1, 5};
    return section >= 0 && section < 4 ? rows[section] : 0;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    (void)tableView;
    NSArray *titles = @[@"基础开关", @"色彩模式", @"单色模式配置", @"渐变模式配置"];
    return titles[(NSUInteger)section];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    (void)tableView;
    if (section == 0) return @"启用或关闭插件。关闭需要重启播放器。";
    return nil;
}
- (UIColor *)colorForHex:(NSString *)hex {
    return MRWRColorFromHex(hex, UIColor.systemBlueColor);
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    /* section 1: 色彩模式分段控件 (单色 / 自定义渐变 / 封面渐变) */
    if (indexPath.section == 1) {
        MRWRModeSegmentCell *cell = [tableView dequeueReusableCellWithIdentifier:@"Mode" forIndexPath:indexPath];
        NSString *mode = self.values[@"colorMode"];
        NSInteger sel = [mode isEqualToString:@"gradient"] ? 1 : ([mode isEqualToString:@"artwork"] ? 2 : 0);
        if (cell.segment.selectedSegmentIndex != sel) cell.segment.selectedSegmentIndex = sel;
        [cell.segment removeTarget:nil action:NULL forControlEvents:UIControlEventValueChanged];
        [cell.segment addTarget:self action:@selector(modeChanged:) forControlEvents:UIControlEventValueChanged];
        return cell;
    }

    /* section 0: 基础开关 —— 保持不变 */
    if (indexPath.section == 0) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"Basic"];
        if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"Basic"];
        cell.backgroundColor = MRWRThemeCellColor(self.traitCollection);
        cell.tintColor = MRWRThemeAccent();
        cell.textLabel.textColor = UIColor.labelColor;
        cell.accessoryView = nil;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.detailTextLabel.text = nil;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        UISwitch *toggle = [UISwitch new];
        toggle.onTintColor = [UIColor colorWithRed:0.20 green:0.78 blue:0.35 alpha:1.0];
        if (indexPath.row == 0) {
            cell.textLabel.text = @"启用频谱配色";
            toggle.on = [self.values[@"enabled"] boolValue];
            [toggle addTarget:self action:@selector(enabledChanged:) forControlEvents:UIControlEventValueChanged];
        } else {
            cell.textLabel.text = @"流光显示";
            toggle.on = [self.values[@"flowEnabled"] boolValue];
            [toggle addTarget:self action:@selector(flowChanged:) forControlEvents:UIControlEventValueChanged];
        }
        cell.accessoryView = toggle;
        return cell;
    }

    /* section 2: 单色模式配置 —— 波形颜色 (绿色调色板图标) */
    if (indexPath.section == 2) {
        MRWRConfigRowCell *cell = [tableView dequeueReusableCellWithIdentifier:@"Config" forIndexPath:indexPath];
        [cell configureTitle:@"波形颜色" icon:@"paintpalette.fill"
                          bg:[UIColor colorWithRed:0.88 green:0.96 blue:0.90 alpha:1.0]
                          fg:[UIColor colorWithRed:0.30 green:0.72 blue:0.40 alpha:1.0]];
        NSString *hex = self.values[@"waveColor"];
        [cell configureColorValue:hex color:[self colorForHex:hex]];
        return cell;
    }

    /* section 3: 渐变模式配置 —— 渐变颜色一~四 + 渐变方向 */
    MRWRConfigRowCell *cell = [tableView dequeueReusableCellWithIdentifier:@"Config" forIndexPath:indexPath];
    if (indexPath.row < 4) {
        NSArray *glyphs = @[@"circle.grid.2x2.fill", @"circle.grid.2x2.fill",
                            @"circle.grid.2x2.fill", @"circle.grid.2x2.fill"];
        NSArray *bgs = @[
            [UIColor colorWithRed:1.00 green:0.92 blue:0.90 alpha:1.0],
            [UIColor colorWithRed:1.00 green:0.96 blue:0.87 alpha:1.0],
            [UIColor colorWithRed:0.90 green:0.97 blue:0.91 alpha:1.0],
            [UIColor colorWithRed:0.89 green:0.94 blue:1.00 alpha:1.0]];
        NSArray *fgs = @[
            [UIColor colorWithRed:1.00 green:0.23 blue:0.19 alpha:1.0],
            [UIColor colorWithRed:1.00 green:0.58 blue:0.00 alpha:1.0],
            [UIColor colorWithRed:0.30 green:0.85 blue:0.39 alpha:1.0],
            [UIColor colorWithRed:0.00 green:0.48 blue:1.00 alpha:1.0]];
        NSArray *titles = @[@"渐变颜色一", @"渐变颜色二", @"渐变颜色三", @"渐变颜色四"];
        NSArray *keys = @[@"gradientColor1", @"gradientColor2", @"gradientColor3", @"gradientColor4"];
        [cell configureTitle:titles[(NSUInteger)indexPath.row] icon:glyphs[(NSUInteger)indexPath.row]
                          bg:bgs[(NSUInteger)indexPath.row] fg:fgs[(NSUInteger)indexPath.row]];
        NSString *hex = self.values[keys[(NSUInteger)indexPath.row]];
        [cell configureColorValue:hex color:[self colorForHex:hex]];
    } else {
        [cell configureTitle:@"渐变方向" icon:@"arrow.up.and.down.and.arrow.left.and.right"
                          bg:[UIColor colorWithRed:0.96 green:0.90 blue:1.00 alpha:1.0]
                          fg:[UIColor colorWithRed:0.60 green:0.30 blue:0.85 alpha:1.0]];
        NSInteger dir = [self.values[@"gradientDirection"] integerValue];
        NSArray *labels = @[@"水平渐变", @"垂直渐变", @"左右对角"];
        [cell configureDirectionValue:labels[(NSUInteger)MIN(MAX(dir,0),2)]];
    }
    return cell;
}

- (BOOL)storeKey:(NSString *)key value:(id)value {
    NSError *error = nil;
    BOOL saved = MRWRStorePreference(key, value, &error);
    [self reloadValues];
    if (!saved) {
        NSLog(@"[MRUWaveColorRebuild] Cannot save %@: %@", key, error);
        if (!self.activePicker || !self.colorWriteErrorShown) {
            self.colorWriteErrorShown = YES;
            UIViewController *presenter = self.presentedViewController ?: self;
            if (![presenter isKindOfClass:UIAlertController.class]) {
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"设置未保存"
                    message:@"无法写入设置，已保留原来的值。" preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
                [presenter presentViewController:alert animated:YES completion:nil];
            }
        }
    }
    return saved;
}
- (void)enabledChanged:(UISwitch *)sender {
    [self storeKey:@"enabled" value:@(sender.on)];
}
- (void)flowChanged:(UISwitch *)sender {
    [self storeKey:@"flowEnabled" value:@(sender.on)];
}
- (void)modeChanged:(UISegmentedControl *)sender {
    NSArray *modes = @[@"solid", @"gradient", @"artwork"];
    NSInteger i = MIN(MAX(sender.selectedSegmentIndex, 0), 2);
    [self storeKey:@"colorMode" value:modes[(NSUInteger)i]];
}

- (void)showDirectionPicker {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"渐变方向"
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *labels = @[@"水平渐变", @"垂直渐变", @"左右对角"];
    NSInteger current = [self.values[@"gradientDirection"] integerValue];
    for (NSInteger i = 0; i < 3; i++) {
        NSString *title = labels[(NSUInteger)i];
        if (i == current) title = [NSString stringWithFormat:@"✓  %@", title];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault
            handler:^(UIAlertAction *a) { [self storeKey:@"gradientDirection" value:@(i)]; }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.tableView;
    sheet.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width/2,
        self.view.bounds.size.height/2, 1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 2) {
        self.colorKey = @"waveColor";
        [self presentColorPickerForHex:self.values[@"waveColor"]];
    } else if (indexPath.section == 3 && indexPath.row < 4) {
        NSArray *keys = @[@"gradientColor1", @"gradientColor2", @"gradientColor3", @"gradientColor4"];
        self.colorKey = keys[(NSUInteger)indexPath.row];
        [self presentColorPickerForHex:self.values[self.colorKey]];
    } else if (indexPath.section == 3 && indexPath.row == 4) {
        [self showDirectionPicker];
    }
}
- (void)presentColorPickerForHex:(NSString *)hex {
    self.colorWriteErrorShown = NO;
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.delegate = self;
    picker.supportsAlpha = NO;
    picker.selectedColor = MRWRColorFromHex(hex, UIColor.systemBlueColor);
    self.activePicker = picker;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)savePickerColor:(UIColor *)color {
    if (!self.colorKey || self.updatingPicker) return;
    if (![self storeKey:self.colorKey value:MRWRHexStringFromColor(color)]) {
        self.updatingPicker = YES;
        self.activePicker.selectedColor = MRWRColorFromHex(self.values[self.colorKey], UIColor.systemBlueColor);
        self.updatingPicker = NO;
    }
}
- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)viewController {
    [self savePickerColor:viewController.selectedColor];
}
- (void)colorPickerViewController:(UIColorPickerViewController *)viewController
                 didSelectColor:(UIColor *)color continuously:(BOOL)continuously {
    (void)viewController; (void)continuously;
    [self savePickerColor:color];
}
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)viewController {
    [self savePickerColor:viewController.selectedColor];
    self.colorKey = nil;
    self.activePicker = nil;
}
@end

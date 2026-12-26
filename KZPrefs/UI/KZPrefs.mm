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

@interface KZRootListController : PSListController
@end

@implementation KZRootListController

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
                    @"中间动画：录屏加长后岛中间那块空地方，放 GIF 或 视频；点「中间素材」导入并选择（GIF / mp4 / mov / m4v）\n"
                    @"音乐岛画布（IslandCanvas）：播音乐时把灵动岛右侧小附件换成自己的图片/GIF/视频（另有兼容浮动模式）；点「画布设置与素材库」单独设置\n"
                    @"   中间大小 / 水平位置 / 垂直位置：中间素材的大小和位置微调\n"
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
    KZPrefClear(kKZKeyMidOn);
    KZPrefClear(kKZKeyMidSet);
    KZPrefClear(kKZKeyMidScale);
    KZPrefClear(kKZKeyMidOffX);
    KZPrefClear(kKZKeyMidOffY);
    KZPost();
    _specifiers = nil;
    [self reloadSpecifiers];
}

@end

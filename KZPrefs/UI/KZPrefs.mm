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

// 2.0.27：可折叠分组标题行（左对齐标题 + 右侧 "N 项"）
@interface KZFoldButtonCell : PSButtonCell
@end

@implementation KZFoldButtonCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier
                    specifier:(PSSpecifier *)specifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier specifier:specifier];
    if (self) {
        self.textLabel.textAlignment = NSTextAlignmentLeft;
        self.textLabel.textColor = [UIColor labelColor];
        self.textLabel.font = [UIFont systemFontOfSize:17];
    }
    return self;
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    self.textLabel.textAlignment = NSTextAlignmentLeft;
    self.textLabel.textColor = [UIColor labelColor];
    self.textLabel.font = [UIFont systemFontOfSize:17];
    NSString *cnt = [specifier propertyForKey:@"kzFoldCount"];
    if ([cnt isKindOfClass:[NSString class]]) {
        UILabel *l = [[UILabel alloc] init];
        l.text = cnt;
        l.font = [UIFont systemFontOfSize:14];
        l.textColor = [UIColor secondaryLabelColor];
        [l sizeToFit];
        self.accessoryView = l;
    } else {
        self.accessoryView = nil;
    }
}

@end

@interface KZRootListController : PSListController {
    NSMutableSet *_kzFolded;
}
@end

@implementation KZRootListController

- (id)specifiers {
    if (_specifiers == nil) {
        KZEyeMigrateLegacy();
        NSArray *loaded = [self loadSpecifiersFromPlistName:@"Root" target:self];
        NSDictionary *rootDict = nil;
        NSString *ppath = [[NSBundle bundleForClass:[self class]] pathForResource:@"Root" ofType:@"plist"];
        if (ppath.length) rootDict = [NSDictionary dictionaryWithContentsOfFile:ppath];
        NSArray *items = [rootDict isKindOfClass:[NSDictionary class]] ? rootDict[@"items"] : nil;
        if (![_kzFolded isKindOfClass:[NSMutableSet class]]) {
            _kzFolded = [NSMutableSet setWithObjects:@"更多玩法", @"左岛眼睛", @"右岛跳舞", @"诊断", nil];
        }
        NSMutableArray *arr = [NSMutableArray array];
        BOOL canFold = [items isKindOfClass:[NSArray class]] && items.count == loaded.count;
        if (canFold) {
            NSSet *foldable = [NSSet setWithObjects:@"更多玩法", @"左岛眼睛", @"右岛跳舞", @"诊断", nil];
            BOOL skip = NO;
            for (NSUInteger i = 0; i < loaded.count; i++) {
                PSSpecifier *sp = loaded[i];
                NSDictionary *it = items[i];
                NSString *cell = [it[@"cell"] isKindOfClass:[NSString class]] ? it[@"cell"] : nil;
                NSString *label = [it[@"label"] isKindOfClass:[NSString class]] ? it[@"label"] : nil;
                if ([cell isEqualToString:@"PSGroupCell"]) {
                    skip = NO;
                    if (label.length && [foldable containsObject:label]) {
                        NSInteger cnt = 0;
                        for (NSUInteger j = i + 1; j < items.count; j++) {
                            NSString *c2 = items[j][@"cell"];
                            if ([c2 isKindOfClass:[NSString class]] && [c2 isEqualToString:@"PSGroupCell"]) break;
                            cnt++;
                        }
                        BOOL folded = [_kzFolded containsObject:label];
                        PSSpecifier *grp = [PSSpecifier groupSpecifierWithName:@""];
                        if (grp) [arr addObject:grp];
                        PSSpecifier *h = [PSSpecifier preferenceSpecifierNamed:[NSString stringWithFormat:@"%@ %@", folded ? @"▸" : @"▾", label]
                                                                        target:self set:nil get:nil detail:nil cell:[KZFoldButtonCell class] edit:nil];
                        [h setButtonAction:@selector(kzToggleFold:)];
                        [h setProperty:label forKey:@"kzFoldId"];
                        [h setProperty:@YES forKey:@"kzFoldHeader"];
                        [h setProperty:[NSString stringWithFormat:@"%ld 项", (long)cnt] forKey:@"kzFoldCount"];
                        [arr addObject:h];
                        skip = folded;
                        continue;
                    }
                }
                if (skip) continue;
                [arr addObject:sp];
            }
        } else {
            [arr addObjectsFromArray:loaded];
        }
        _specifiers = arr;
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

- (void)kzToggleFold:(id)sender {
    NSString *sid = nil;
    @try {
        if ([sender respondsToSelector:@selector(propertyForKey:)]) sid = [sender propertyForKey:@"kzFoldId"];
        if (![sid isKindOfClass:[NSString class]] && [sender isKindOfClass:[UITableViewCell class]]) {
            id sp = nil;
            @try { sp = [(UITableViewCell *)sender valueForKey:@"specifier"]; } @catch (...) {}
            if ([sp respondsToSelector:@selector(propertyForKey:)]) sid = [sp propertyForKey:@"kzFoldId"];
        }
    } @catch (...) {}
    if (![sid isKindOfClass:[NSString class]] || !sid.length) return;
    if (![_kzFolded isKindOfClass:[NSMutableSet class]]) _kzFolded = [NSMutableSet set];
    if ([_kzFolded containsObject:sid]) [_kzFolded removeObject:sid];
    else [_kzFolded addObject:sid];
    _specifiers = nil;
    [self reloadSpecifiers];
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
                    @"左岛素材：左岛 + 分离小岛共用，点一下切换，长按删除\n"
                    @"右岛素材：右侧跳舞动画（支持 zip / 多选图片 / GIF），点一下切换，长按删除\n"
                    @"左岛眼睛：动画速度 / 素材大小 / 水平·垂直位置 / 呼吸快慢 / 闪到多暗\n"
                    @"右岛跳舞：跳舞大小 / 跳舞速度 / 水平·垂直位置（独立不共用）\n"
                    @"\n"
                    @"【素材格式（一眼看懂）】\n"
                    @"● 写轮眼：PNG 单张 · 透明底 · 建议 256×256；选 GIF = 动态写轮眼（自动拆帧）\n"
                    @"   文件名 = 素材名：单勾玉.png\n"
                    @"   目录：/var/mobile/DynamicIsland/eye_sets/\n"
                    @"● 跳舞素材：PNG 连续帧 replay1.png、replay2.png …\n"
                    @"   最多 200 帧，建议 20～40 帧（10fps 播 = 2～4 秒循环）\n"
                    @"   文件夹名 = 素材名：dance_sets/小蛇/replay1.png\n"
                    @"   目录：/var/mobile/DynamicIsland/dance_sets/\n"
                    @"● 内置小狗：/var/mobile/DynamicIsland/dance/replay1.png ~ replay20.png\n"
                    @"● 导入：点最下面「导入素材」选图片 / zip（名字 = 文件名 / zip 名），也可以自己用 Filza 放进上面目录\n"
                    @"\n"
                    @"【素材目录】用 Filza 打开 /var/mobile/DynamicIsland\n"
                    @"【更多玩法】随机左岛/随机右岛：每次开录屏随机抽一个素材；录屏震动：开始/结束轻震；音乐写轮：音乐播放时左岛也显示写轮眼\n"
                    @"【诊断】诊断模式打开后记录注入/拉伸/跳舞详细日志；诊断信息页可复制/清空\n"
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
    KZPrefClear(kKZKeyRandomEye);
    KZPrefClear(kKZKeyRandomDance);
    KZPrefClear(kKZKeyRecVibrate);
    KZPrefClear(kKZKeyMusicEye);
    KZPost();
    _specifiers = nil;
    [self reloadSpecifiers];
}

@end

#import <Foundation/Foundation.h>

static NSInteger gPetImportSide = -1;   // -1 非宠物 · 0 左岛 · 1 右岛
#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSTableCell.h>
#import <notify.h>
#import <objc/message.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "kzpresets_b64.h"

#define KZ_DOMAIN @"com.minis.kzsa"
#define KZ_NOTIFY "com.minis.kzsa.changed"

static NSString *KZPrefStr(NSString *key) {
    CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)KZ_DOMAIN);
    if (!v) return nil;
    NSString *s = [NSString stringWithFormat:@"%@", (__bridge id)v];
    CFRelease(v);
    return s;
}
static void KZPrefSet(NSString *key, id value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, (__bridge CFStringRef)KZ_DOMAIN);
    CFPreferencesAppSynchronize((__bridge CFStringRef)KZ_DOMAIN);
}
static void KZPrefClear(NSString *key) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, NULL, (__bridge CFStringRef)KZ_DOMAIN);
    CFPreferencesAppSynchronize((__bridge CFStringRef)KZ_DOMAIN);
}
static void KZPost(void) { notify_post(KZ_NOTIFY); }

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

// 一行式：名称 − 滑杆 + 数值（沿用 1.59 风格，只把名称和按钮的间距修开）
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

#pragma mark - 素材选择（两行网格）

static UIImage *KZPBase64(const char *b64) {
    if (!b64) return nil;
    NSData *d = [[NSData alloc] initWithBase64EncodedString:[NSString stringWithUTF8String:b64]
                                                    options:NSDataBase64DecodingIgnoreUnknownCharacters];
    return d.length > 200 ? [UIImage imageWithData:d] : nil;
}

static NSArray *_kzPresetCache = nil;

static void KZPresetInvalidateCache(void) { _kzPresetCache = nil; }

static NSArray<NSString *> *KZCustomList(void) {
    CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)@"eyeCustoms", (__bridge CFStringRef)KZ_DOMAIN);
    id obj = v ? (__bridge_transfer id)v : nil;
    if ([obj isKindOfClass:[NSArray class]]) return obj;
    return @[];
}

static UIImage *KZImageFromB64(NSString *b64) {
    if (b64.length < 200) return nil;
    NSData *d = [[NSData alloc] initWithBase64EncodedString:b64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
    return d.length > 200 ? [UIImage imageWithData:d] : nil;
}

static NSArray<UIImage *> *KZPresetImages(void) {
    if (_kzPresetCache) return _kzPresetCache;
    NSMutableArray *a = [NSMutableArray array];
    for (int i = 0; i < kKZPresetCount; i++) {
        UIImage *u = KZPBase64(kKZPresetB64[i]);
        [a addObject:u ?: [UIImage new]];
    }
    for (NSString *b64 in KZCustomList()) {
        UIImage *u = KZImageFromB64(b64);
        if (u) [a addObject:u];
    }
    _kzPresetCache = a;
    return a;
}



static BOOL gPresetEditMode = NO;

@interface KZPresetCell : PSTableCell
@end

@implementation KZPresetCell {
    NSMutableArray<UIControl *> *_wraps;
    NSMutableArray<UIButton *> *_btns;
    NSMutableArray<UILabel *> *_badges;
    NSInteger _builtCount;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier
                    specifier:(PSSpecifier *)specifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier specifier:specifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        // PSTableCell 会画 specifier 名字（"素材"），会和缩略图重叠，把它彻底藏起来
        self.textLabel.hidden = YES;
        self.textLabel.text = @"";
        self.detailTextLabel.hidden = YES;
        [self kzRebuild];
    }
    return self;
}

- (void)kzRebuild {
    for (UIView *v in self.contentView.subviews) [v removeFromSuperview];
    _wraps = [NSMutableArray array];
    _btns = [NSMutableArray array];
    _badges = [NSMutableArray array];

    NSArray<UIImage *> *imgs = KZPresetImages();
    _builtCount = (NSInteger)imgs.count;
    for (NSInteger i = 0; i < (NSInteger)imgs.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.tag = i;
        b.layer.cornerRadius = 20;
        b.layer.masksToBounds = YES;
        b.backgroundColor = [UIColor blackColor];
        b.imageView.contentMode = UIViewContentModeScaleAspectFill;
        [b setImage:imgs[i] forState:UIControlStateNormal];
        b.userInteractionEnabled = NO;

        UILabel *badge = [[UILabel alloc] init];
        badge.text = @"−";
        badge.textColor = [UIColor whiteColor];
        badge.backgroundColor = [UIColor systemRedColor];
        badge.font = [UIFont boldSystemFontOfSize:13];
        badge.textAlignment = NSTextAlignmentCenter;
        badge.layer.cornerRadius = 9;
        badge.layer.masksToBounds = YES;
        badge.userInteractionEnabled = NO;
        badge.hidden = YES;

        UIControl *wrap = [[UIControl alloc] init];
        wrap.tag = i;
        [wrap addSubview:b];
        [wrap addSubview:badge];
        [wrap addTarget:self action:@selector(tapWrap:) forControlEvents:UIControlEventTouchUpInside];
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPress:)];
        [wrap addGestureRecognizer:lp];

        [self.contentView addSubview:wrap];
        [_wraps addObject:wrap];
        [_btns addObject:b];
        [_badges addObject:badge];
    }
    [self setNeedsLayout];
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    self.textLabel.hidden = YES;
    self.detailTextLabel.hidden = YES;
    if (_builtCount != (NSInteger)KZPresetImages().count) [self kzRebuild];
    if (!_btns.count) return;
    NSInteger cur = (NSInteger)round([KZPrefStr(@"eyePreset") doubleValue]);
    for (NSInteger i = 0; i < (NSInteger)_btns.count; i++) {
        UIButton *b = _btns[i];
        BOOL sel = (i == cur);
        b.layer.borderWidth = sel ? 2.5 : 0.0;
        b.layer.borderColor = sel ? [UIColor systemBlueColor].CGColor : [UIColor clearColor].CGColor;
        b.alpha = sel ? 1.0 : 0.85;
        BOOL isCustom = (i >= kKZPresetCount);
        UILabel *badge = _badges[i];
        badge.hidden = !(gPresetEditMode && isCustom);
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width - 24;
    if (w <= 0) w = 320;
    NSInteger cols = 5;
    CGFloat cellW = w / cols;
    CGFloat thumb = MIN(40.0, cellW - 8);
    for (NSInteger i = 0; i < (NSInteger)_wraps.count; i++) {
        NSInteger row = i / cols, col = i % cols;
        UIControl *wrap = _wraps[i];
        CGFloat x = 12 + col * cellW + (cellW - thumb) / 2.0;
        CGFloat y = 6 + row * 62;
        wrap.frame = CGRectMake(x - 4, y - 4, thumb + 8, thumb + 8);
        _btns[i].frame = CGRectMake(4, 4, thumb, thumb);
        _btns[i].layer.cornerRadius = thumb / 2.0;
        _badges[i].frame = CGRectMake(-2, -2, 18, 18);
    }
}

- (void)tapWrap:(UIControl *)sender {
    NSInteger idx = sender.tag;
    if (gPresetEditMode && idx >= kKZPresetCount) {
        [self askDelete:idx];
        return;
    }
    KZPrefSet(@"eyePreset", @(idx));
    KZPost();
    [[self hostVC] performSelector:NSSelectorFromString(@"reloadSpecifiers") withObject:nil afterDelay:0];
}

- (void)askDelete:(NSInteger)idx {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"删除这张素材？"
                                                              message:nil
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        NSMutableArray *list = [KZCustomList() mutableCopy];
        NSInteger k = idx - kKZPresetCount;
        if (k >= 0 && k < (NSInteger)list.count) {
            [list removeObjectAtIndex:k];
            KZPrefSet(@"eyeCustoms", list);
            if ((NSInteger)round([KZPrefStr(@"eyePreset") doubleValue]) >= kKZPresetCount) KZPrefSet(@"eyePreset", @(0));
            KZPresetInvalidateCache();
            KZPost();
            [[self hostVC] performSelector:NSSelectorFromString(@"reloadSpecifiers") withObject:nil afterDelay:0];
        }
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [[self hostVC] presentViewController:a animated:YES completion:nil];
}

- (void)longPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    gPresetEditMode = !gPresetEditMode;
    [[self hostVC] performSelector:NSSelectorFromString(@"reloadSpecifiers") withObject:nil afterDelay:0];
}

- (UIViewController *)hostVC {
    UIResponder *r = self;
    NSInteger guard = 0;
    while (r && guard++ < 30) {
        if ([r isKindOfClass:[UIViewController class]]) return (UIViewController *)r;
        r = r.nextResponder;
    }
    return nil;
}
@end

#pragma mark - 素材子页面（把 8 套收纳进来）

@interface KZPresetListController : PSListController {
    BOOL _kzEditMode;
    BOOL _kzLongPressed;
}
- (void)kzExitEdit;
- (void)kzDeleteRow:(UIButton *)b;
@end

@implementation KZPresetListController

- (id)specifiers {
    if (_specifiers == nil) {
        NSMutableArray *arr = [NSMutableArray array];
        [arr addObject:[PSSpecifier groupSpecifierWithName:@"点一下即可替换"]];

        NSArray *customs = KZCustomList();
        NSInteger total = kKZPresetCount + (NSInteger)customs.count;
        NSInteger cur = (NSInteger)[KZPrefStr(@"eyePreset") integerValue];

        for (NSInteger i = 0; i < total; i++) {
            NSString *name = nil;
            if (i < kKZPresetCount) {
                name = [NSString stringWithUTF8String:kKZPresetNames[i]];
            } else {
                name = [NSString stringWithFormat:@"自定义 %ld", (long)(i - kKZPresetCount + 1)];
            }
            NSString *title = (i == cur) ? [@"✓  " stringByAppendingString:name] : name;

            PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:title
                                                            target:self set:nil get:nil detail:nil
                                                              cell:PSButtonCell edit:nil];
            [s setButtonAction:@selector(pickPreset:)];
            [s setProperty:@(i) forKey:@"kzIndex"];
            [arr addObject:s];
        }
        _specifiers = arr;
    }
    if (!_kzLongPressed) {
        _kzLongPressed = YES;
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(kzLongPress:)];
        lp.minimumPressDuration = 0.6;
        [self.table addGestureRecognizer:lp];
    }
    return _specifiers;
}

- (void)pickPreset:(id)sender {
    NSNumber *idx = nil;
    @try {
        if ([sender respondsToSelector:@selector(propertyForKey:)]) idx = [sender propertyForKey:@"kzIndex"];
        if (!idx && [sender isKindOfClass:[UITableViewCell class]]) {
            id sp = nil;
            @try { sp = [(UITableViewCell *)sender valueForKey:@"specifier"]; } @catch (...) {}
            if ([sp respondsToSelector:@selector(propertyForKey:)]) idx = [sp propertyForKey:@"kzIndex"];
        }
    } @catch (...) {}
    if (!idx) return;

    NSInteger i = idx.integerValue;
    [self applyPreset:i];   // 自定义素材也直接使用，不再二次确认
}

- (void)kzLongPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    CGPoint pt = [g locationInView:self.table];
    NSIndexPath *ip = [self.table indexPathForRowAtPoint:pt];
    if (!ip) return;
    if (ip.row < kKZPresetCount) return;
    if (ip.row >= kKZPresetCount + (NSInteger)KZCustomList().count) return;
    _kzEditMode = YES;
    _specifiers = nil;
    [self reloadSpecifiers];
    if (!self.navigationItem.rightBarButtonItem) {
        self.navigationItem.rightBarButtonItem =
            [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                          target:self
                                                          action:@selector(kzExitEdit)];
    }
}

- (void)kzExitEdit {
    _kzEditMode = NO;
    self.navigationItem.rightBarButtonItem = nil;
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)tableView:(UITableView *)tv willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)ip {
    if (!_kzEditMode) { cell.accessoryView = nil; return; }
    if (ip.row < kKZPresetCount) { cell.accessoryView = nil; return; }
    if (ip.row >= kKZPresetCount + (NSInteger)KZCustomList().count) { cell.accessoryView = nil; return; }
    UIButton *minus = [UIButton buttonWithType:UIButtonTypeCustom];
    minus.frame = CGRectMake(0, 0, 26, 26);
    minus.backgroundColor = [UIColor colorWithRed:1.0 green:0.23 blue:0.19 alpha:1.0];
    minus.layer.cornerRadius = 13;
    minus.clipsToBounds = YES;
    [minus setTitle:@"\u2212" forState:UIControlStateNormal];
    [minus setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    minus.titleLabel.font = [UIFont boldSystemFontOfSize:20];
    minus.tag = 9000 + ip.row;
    [minus addTarget:self action:@selector(kzDeleteRow:) forControlEvents:UIControlEventTouchUpInside];
    cell.accessoryView = minus;
}

- (void)kzDeleteRow:(UIButton *)b {
    NSInteger row = b.tag - 9000;
    [self deleteCustomAt:row];
    if (KZCustomList().count == 0) [self kzExitEdit];
}

- (void)applyPreset:(NSInteger)i {
    KZPrefSet(@"eyePreset", @(i));
    KZPost();
    KZPresetInvalidateCache();
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)deleteCustomAt:(NSInteger)i {
    NSInteger ci = i - kKZPresetCount;
    NSMutableArray *list = [KZCustomList() mutableCopy];
    if (ci < 0 || ci >= (NSInteger)list.count) return;
    [list removeObjectAtIndex:ci];
    KZPrefSet(@"eyeCustoms", list);

    NSInteger cur = (NSInteger)[KZPrefStr(@"eyePreset") integerValue];
    if (cur == i) KZPrefSet(@"eyePreset", @(0));
    else if (cur > i) KZPrefSet(@"eyePreset", @(cur - 1));

    KZPost();
    KZPresetInvalidateCache();
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)forwardTo:(NSString *)sel {
    SEL s = NSSelectorFromString(sel);
    // 1) 同一导航栈里的 KZRootListController（responder 链到不了"兄弟" VC）
    if ([self isKindOfClass:[UIViewController class]]) {
        UIViewController *vc = (UIViewController *)self;
        for (UIViewController *c in vc.navigationController.viewControllers) {
            if ([NSStringFromClass(c.class) isEqualToString:@"KZRootListController"] &&
                [c respondsToSelector:s]) {
                ((void (*)(id, SEL))objc_msgSend)(c, s);
                return;
            }
        }
    }
    // 2) 兜底：responder 链（必须跳过自己，否则自己调自己 → 无限递归崩溃）
    UIResponder *r = self.nextResponder;
    NSInteger guard = 0;
    while (r && guard++ < 24) {
        if ([r respondsToSelector:s] && r != self) {
            ((void (*)(id, SEL))objc_msgSend)(r, s);
            return;
        }
        r = r.nextResponder;
    }
}

- (void)importPhoto { [self forwardTo:@"importPhoto"]; }
- (void)deleteCustom { [self forwardTo:@"deleteCustom"]; }

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    KZPresetInvalidateCache();
    [self reloadSpecifiers];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onEditChanged)
                                                 name:@"KZPresetEditChanged"
                                               object:nil];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:@"KZPresetEditChanged" object:nil];
}

- (void)onEditChanged {
    for (UITableViewCell *c in [self.tableView visibleCells]) {
        if ([c isKindOfClass:[KZPresetCell class]]) {
            [(KZPresetCell *)c refreshCellContentsWithSpecifier:nil];
        }
    }
}

@end

#pragma mark - 控制器

@interface KZRootListController : PSListController <UIImagePickerControllerDelegate, UINavigationControllerDelegate, UIDocumentPickerDelegate>
@end

@implementation KZRootListController

- (id)specifiers {
    if (_specifiers == nil) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
        Class stepper = NSClassFromString(@"KZStepperCell");
        Class preset = NSClassFromString(@"KZPresetCell");
        for (PSSpecifier *s in _specifiers) {
            if ([s propertyForKey:@"action"]) [s setTarget:self];
            if ([s propertyForKey:@"step"] && stepper) {
                [s setProperty:stepper forKey:@"cellClass"];
                if ([s respondsToSelector:@selector(setCellClass:)]) [s setCellClass:stepper];

            }
            if ([s propertyForKey:@"presetPicker"] && preset) {
                [s setProperty:preset forKey:@"cellClass"];
                if ([s respondsToSelector:@selector(setCellClass:)]) [s setCellClass:preset];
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
    id v = key ? KZPrefStr(key) : nil;
    if (!v) v = [specifier propertyForKey:@"default"];
    return v;
}

#pragma mark 导入 / 删除自定义素材

- (UIImage *)normalizeImage:(UIImage *)img {
    if (!img || !img.CGImage) return nil;
    // 先转正
    UIImage *norm = img;
    if (img.imageOrientation != UIImageOrientationUp) {
        UIGraphicsBeginImageContextWithOptions(img.size, NO, 1.0);
        [img drawInRect:CGRectMake(0, 0, img.size.width, img.size.height)];
        norm = UIGraphicsGetImageFromCurrentImageContext() ?: img;
        UIGraphicsEndImageContext();
    }
    CGImageRef cg = norm.CGImage;
    if (!cg) return nil;
    size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    size_t side = w < h ? w : h;
    CGImageRef sq = CGImageCreateWithImageInRect(cg, CGRectMake((double)(w - side) / 2.0, (double)(h - side) / 2.0, (double)side, (double)side));
    if (!sq) return nil;
    UIImage *sqImg = [UIImage imageWithCGImage:sq scale:1.0 orientation:UIImageOrientationUp];
    CGImageRelease(sq);

    UIGraphicsBeginImageContextWithOptions(CGSizeMake(256, 256), YES, 1.0);
    [[UIColor blackColor] setFill];
    UIRectFill(CGRectMake(0, 0, 256, 256));
    [sqImg drawInRect:CGRectMake(0, 0, 256, 256)];
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out ?: sqImg;
}

- (void)alert:(NSString *)msg {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)storeImage:(UIImage *)img {
    @try {
        UIImage *out = [self normalizeImage:img];
        if (!out) return;
        NSData *jpeg = UIImageJPEGRepresentation(out, 0.88);
        NSData *png = UIImagePNGRepresentation(out);
        NSData *use = (jpeg && jpeg.length < png.length) ? jpeg : png;
        if (!use || use.length > 400 * 1024) {
            use = UIImageJPEGRepresentation(out, 0.6);
        }
        if (!use) return;
        NSMutableArray *list = [KZCustomList() mutableCopy];
        if (list.count >= 8) [list removeObjectAtIndex:0];
        [list addObject:[use base64EncodedStringWithOptions:0]];
        KZPrefSet(@"eyeCustoms", list);
        KZPrefSet(@"eyePreset", @(kKZPresetCount + (NSInteger)list.count - 1));   // 切到刚导入的
        KZPost();
        KZPresetInvalidateCache();
        [self reloadSpecifiers];
    } @catch (NSException *e) {
        // 静默失败，不让设置进程崩
    }
}

- (void)pickFromPhotos {
    UIImagePickerController *p = [[UIImagePickerController alloc] init];
    p.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}

- (void)pickFromFiles {
    NSMutableArray *types = [NSMutableArray array];
    Class UTTypeCls = NSClassFromString(@"UTType");
    if (UTTypeCls && [UTTypeCls respondsToSelector:@selector(typeWithIdentifier:)]) {
        for (NSString *ident in @[@"public.png", @"public.jpeg", @"public.heic", @"public.image"]) {
            id t = ((id (*)(id, SEL, id))objc_msgSend)(UTTypeCls, @selector(typeWithIdentifier:), ident);
            if (t) [types addObject:t];
        }
    }
    UIDocumentPickerViewController *d = nil;
    if (types.count && [UIDocumentPickerViewController instancesRespondToSelector:@selector(initForOpeningContentTypes:asCopy:)]) {
        d = ((id (*)(id, SEL, id, BOOL))objc_msgSend)([UIDocumentPickerViewController alloc],
                                                      @selector(initForOpeningContentTypes:asCopy:), types, YES);
    } else if (types.count && [UIDocumentPickerViewController instancesRespondToSelector:@selector(initForOpeningContentTypes:)]) {
        d = ((id (*)(id, SEL, id))objc_msgSend)([UIDocumentPickerViewController alloc],
                                                @selector(initForOpeningContentTypes:), types);
    }
    if (!d) {
        [self alert:@"这个系统版本不支持从文件导入"];
        return;
    }
    d.delegate = self;
    d.allowsMultipleSelection = NO;
    [self presentViewController:d animated:YES completion:nil];
}

#pragma mark 宠物素材（左侧 / 右侧，多选后按编号落盘）

- (void)importPetLeft { gPetImportSide = 0; [self pickPetFiles]; }
- (void)importPetRight { gPetImportSide = 1; [self pickPetFiles]; }

- (void)pickPetFiles {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    UIDocumentPickerViewController *p =
        [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[ @"public.image" ]
                                                               inMode:UIDocumentPickerModeImport];
#pragma clang diagnostic pop
    if (@available(iOS 11.0, *)) p.allowsMultipleSelection = YES;
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}

- (void)savePetFrames:(NSArray<NSURL *> *)urls side:(NSInteger)side {
    NSString *dir = @"/var/mobile/Library/Preferences/o2pet";
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *prefix = (side == 0) ? @"o2petleft" : @"o2petright";

    // 先清掉同侧旧帧，避免旧图混进新序列
    for (NSString *f in [fm contentsOfDirectoryAtPath:dir error:nil]) {
        if ([f hasPrefix:prefix]) [fm removeItemAtPath:[dir stringByAppendingPathComponent:f] error:nil];
    }

    NSInteger n = 1;
    for (NSURL *u in urls) {
        BOOL acc = [u startAccessingSecurityScopedResource];
        NSData *d = [NSData dataWithContentsOfURL:u];
        if (acc) [u stopAccessingSecurityScopedResource];
        UIImage *img = d.length > 100 ? [UIImage imageWithData:d] : nil;
        if (!img) continue;

        CGFloat w = img.size.width, h = img.size.height;
        CGFloat m = MAX(w, h);
        CGFloat k = (m > 128.0) ? 128.0 / m : 1.0;
        CGSize out = CGSizeMake(w * k, h * k);
        if (out.width < 1 || out.height < 1) continue;
        UIGraphicsBeginImageContextWithOptions(out, NO, 1.0);
        [img drawInRect:CGRectMake(0, 0, out.width, out.height)];
        UIImage *small = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        NSData *png = UIImagePNGRepresentation(small ?: img);
        if (!png) continue;

        NSString *dst = [dir stringByAppendingPathComponent:
                         [NSString stringWithFormat:@"%@%ld.png", prefix, (long)n]];
        [png writeToFile:dst atomically:YES];
        n++;
    }

    KZPost();
    [self alert:(n > 1)
        ? [NSString stringWithFormat:@"已导入 %ld 帧到%@", (long)(n - 1), (side == 0 ? @"左岛" : @"右岛")]
        : @"没读到图片，换几张试试"];
}

- (void)clearPet {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *dirs = @[ @"/var/mobile/Library/Preferences/o2pet",
                       @"/var/jb/var/mobile/Library/Preferences/o2pet" ];
    for (NSString *dir in dirs) {
        for (NSString *f in [fm contentsOfDirectoryAtPath:dir error:nil]) {
            if ([f hasPrefix:@"o2pet"]) {
                [fm removeItemAtPath:[dir stringByAppendingPathComponent:f] error:nil];
            }
        }
    }
    KZPost();
    [self alert:@"宠物素材已清空"];
}

- (void)importPhoto {
    // 只要文件导入（PNG/JPG/HEIC），不再提供相册
    [self pickFromFiles];
}

- (void)documentPicker:(UIDocumentPickerViewController *)c didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (gPetImportSide >= 0) {
        NSInteger side = gPetImportSide;
        gPetImportSide = -1;
        [self savePetFrames:urls side:side];
        return;
    }
    NSURL *u = urls.firstObject;
    if (!u) return;
    BOOL access = [u startAccessingSecurityScopedResource];
    NSData *data = [NSData dataWithContentsOfURL:u];
    UIImage *img = data.length > 100 ? [UIImage imageWithData:data] : nil;
    if (access) [u stopAccessingSecurityScopedResource];
    if (img) [self storeImage:img];
    else [self alert:@"这个文件读不出图片，换一张试试"];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary *)info {
    UIImage *img = info[UIImagePickerControllerOriginalImage];
    [picker dismissViewControllerAnimated:YES completion:^{ [self storeImage:img]; }];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

- (void)deleteCustom {
    KZPrefClear(@"eyeCustoms");
    NSInteger cur = (NSInteger)round([KZPrefStr(@"eyePreset") doubleValue]);
    if (cur >= kKZPresetCount) KZPrefSet(@"eyePreset", @(0));
    KZPost();
    KZPresetInvalidateCache();
    [self reloadSpecifiers];
}

#pragma mark 其它

- (void)resetAll {
    KZPrefClear(@"eyeCustoms");
    KZPrefClear(@"scale");
    KZPrefClear(@"offX");
    KZPrefClear(@"offY");
    KZPrefClear(@"duration");
    KZPrefClear(@"eyePreset");
    KZPrefClear(@"enabled");
    KZPrefClear(@"breathe");
    KZPrefClear(@"breatheDur");
    KZPrefClear(@"breatheMin");
    KZPrefClear(@"hideDot");
    KZPost();
    KZPresetInvalidateCache();
    [self reloadSpecifiers];
}

- (void)applyNow { KZPost(); }

@end
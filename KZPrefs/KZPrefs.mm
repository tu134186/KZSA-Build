#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSTableCell.h>
#import <notify.h>
#import <objc/message.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <zlib.h>

#define KZ_DOMAIN @"com.minis.kzsa"
#define KZ_NOTIFY "com.minis.kzsa.changed"
#define KZ_DANCE_BUILTIN @"小狗跳舞"

static id KZPrefRaw(NSString *key) {
    CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)KZ_DOMAIN);
    return v ? (__bridge_transfer id)v : nil;
}
static NSString *KZPrefStr(NSString *key) {
    id v = KZPrefRaw(key);
    if (!v) return nil;
    if ([v isKindOfClass:[NSString class]]) return v;
    return [NSString stringWithFormat:@"%@", v];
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

static void KZShowAlert(UIViewController *vc, NSString *title, NSString *msg) {
    if (!vc) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIAlertController *a = [UIAlertController alertControllerWithTitle:title
                                                                   message:msg
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [vc presentViewController:a animated:YES completion:nil];
    });
}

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

#pragma mark - 文件选择 / 图片处理

static NSArray *KZImagePickTypes(void) {
    NSMutableArray *types = [NSMutableArray array];
    Class UTTypeCls = NSClassFromString(@"UTType");
    if (UTTypeCls && [UTTypeCls respondsToSelector:@selector(typeWithIdentifier:)]) {
        for (NSString *ident in @[@"public.png", @"public.jpeg", @"public.heic", @"public.image"]) {
            id t = ((id (*)(id, SEL, id))objc_msgSend)(UTTypeCls, @selector(typeWithIdentifier:), ident);
            if (t) [types addObject:t];
        }
    }
    return types;
}

static NSArray *KZZipPickTypes(void) {
    NSMutableArray *types = [NSMutableArray array];
    Class UTTypeCls = NSClassFromString(@"UTType");
    if (UTTypeCls && [UTTypeCls respondsToSelector:@selector(typeWithIdentifier:)]) {
        for (NSString *ident in @[@"public.zip-archive", @"com.pkware.zip-archive", @"public.archive"]) {
            id t = ((id (*)(id, SEL, id))objc_msgSend)(UTTypeCls, @selector(typeWithIdentifier:), ident);
            if (t) [types addObject:t];
        }
    }
    return types;
}

static UIDocumentPickerViewController *KZMakeDocPicker(NSArray *types) {
    if (!types.count) return nil;
    UIDocumentPickerViewController *d = nil;
    if ([UIDocumentPickerViewController instancesRespondToSelector:@selector(initForOpeningContentTypes:asCopy:)]) {
        d = ((id (*)(id, SEL, id, BOOL))objc_msgSend)([UIDocumentPickerViewController alloc],
                                                      @selector(initForOpeningContentTypes:asCopy:), types, YES);
    } else if ([UIDocumentPickerViewController instancesRespondToSelector:@selector(initForOpeningContentTypes:)]) {
        d = ((id (*)(id, SEL, id))objc_msgSend)([UIDocumentPickerViewController alloc],
                                                @selector(initForOpeningContentTypes:), types);
    }
    return d;
}

// 跳舞素材：保留透明通道，最长边缩到 256（不放大）
static UIImage *KZNormalizeFrame(UIImage *img) {
    if (!img || !img.CGImage) return nil;
    CGFloat w = img.size.width, h = img.size.height;
    if (w <= 0 || h <= 0) return nil;
    CGFloat sc = MIN(1.0, 256.0 / MAX(w, h));
    CGSize outSize = CGSizeMake(floor(w * sc), floor(h * sc));
    if (outSize.width < 1) outSize.width = 1;
    if (outSize.height < 1) outSize.height = 1;
    UIImage *norm = img;
    if (img.imageOrientation != UIImageOrientationUp) {
        UIGraphicsBeginImageContextWithOptions(img.size, NO, 1.0);
        [img drawInRect:CGRectMake(0, 0, img.size.width, img.size.height)];
        norm = UIGraphicsGetImageFromCurrentImageContext() ?: img;
        UIGraphicsEndImageContext();
    }
    UIGraphicsBeginImageContextWithOptions(outSize, NO, 1.0);
    [norm drawInRect:CGRectMake(0, 0, outSize.width, outSize.height)];
    UIImage *res = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return res ?: norm;
}

#pragma mark - 左岛素材（内置「鼬」+ eye_sets 文件式素材）

#define KZ_EYE_BUILTIN @"鼬"

static BOOL KZDirWritable(NSString *dir);
static BOOL KZIsImageExt(NSString *name);
static NSArray<NSDictionary *> *KZUnzipData(NSData *data);

static NSString *KZEyeRootExisting(void) {
    NSString *saved = KZPrefStr(@"eyeRoot");
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    if ([saved isKindOfClass:[NSString class]] && saved.length &&
        [fm fileExistsAtPath:saved isDirectory:&isDir] && isDir) return saved;
    NSArray *cands = @[ @"/var/mobile/DynamicIsland/eye_sets",
                        @"/var/jb/var/mobile/DynamicIsland/eye_sets" ];
    for (NSString *p in cands) {
        if ([fm fileExistsAtPath:p isDirectory:&isDir] && isDir) return p;
    }
    return nil;
}

static NSString *KZEyeRootEnsure(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *cands = [NSMutableArray array];
    NSString *saved = KZPrefStr(@"eyeRoot");
    if ([saved isKindOfClass:[NSString class]] && saved.length) [cands addObject:saved];
    [cands addObject:@"/var/mobile/DynamicIsland/eye_sets"];
    [cands addObject:@"/var/jb/var/mobile/DynamicIsland/eye_sets"];
    NSArray *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    if (docs.count) [cands addObject:[docs[0] stringByAppendingPathComponent:@"kzsa_eye_sets"]];
    for (NSString *c in cands) {
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:c isDirectory:&isDir]) {
            [fm createDirectoryAtPath:c withIntermediateDirectories:YES attributes:nil error:nil];
        }
        if (KZDirWritable(c)) {
            if (!saved || ![c isEqualToString:saved]) KZPrefSet(@"eyeRoot", c);
            return c;
        }
    }
    return nil;
}

static BOOL KZEyeIsImageFile(NSString *f) {
    NSString *ext = [f pathExtension].lowercaseString;
    return [ext isEqualToString:@"png"] || [ext isEqualToString:@"jpg"] || [ext isEqualToString:@"jpeg"];
}

// eye_sets 里的素材名（不含内置「鼬」）：按 eyeOrder 的先后，其余按名字排
static NSArray<NSString *> *KZEyeFileNames(void) {
    NSString *root = KZEyeRootExisting();
    if (!root) return @[];
    NSArray *items = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:root error:nil];
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *f in items) {
        if ([f hasPrefix:@"."]) continue;
        if (!KZEyeIsImageFile(f)) continue;
        NSString *nm = [f stringByDeletingPathExtension];
        if (!nm.length || [nm isEqualToString:KZ_EYE_BUILTIN]) continue;
        if (![names containsObject:nm]) [names addObject:nm];
    }
    id order = KZPrefRaw(@"eyeOrder");
    if ([order isKindOfClass:[NSArray class]]) {
        NSMutableArray *sorted = [NSMutableArray array];
        for (id o in (NSArray *)order) {
            if ([o isKindOfClass:[NSString class]] && [names containsObject:o]) {
                [sorted addObject:o];
                [names removeObject:o];
            }
        }
        [names sortUsingSelector:@selector(localizedStandardCompare:)];
        [sorted addObjectsFromArray:names];
        return sorted;
    }
    return [names sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

static NSString *KZEyeSelName(void) {
    NSString *n = KZPrefStr(@"eyeSet");
    if (![n isKindOfClass:[NSString class]] || n.length == 0) return KZ_EYE_BUILTIN;
    return n;
}

static void KZEyeOrderAdd(NSString *name) {
    if (!name.length || [name isEqualToString:KZ_EYE_BUILTIN]) return;
    NSMutableArray *ord = [NSMutableArray array];
    id cur = KZPrefRaw(@"eyeOrder");
    if ([cur isKindOfClass:[NSArray class]]) [ord addObjectsFromArray:(NSArray *)cur];
    if (![ord containsObject:name]) {
        [ord addObject:name];
        KZPrefSet(@"eyeOrder", ord);
    }
}

static void KZEyeOrderRemove(NSString *name) {
    id cur = KZPrefRaw(@"eyeOrder");
    if (![cur isKindOfClass:[NSArray class]] || !name.length) return;
    NSMutableArray *o2 = [cur mutableCopy];
    [o2 removeObject:name];
    KZPrefSet(@"eyeOrder", o2);
}

// 写轮眼图片：保留透明底，最长边超过 320 就缩到 320，统一存 PNG
static UIImage *KZNormalizeEye(UIImage *img) {
    if (!img || !img.CGImage) return nil;
    CGSize sz = img.size;
    if (sz.width <= 0 || sz.height <= 0) return nil;
    CGFloat maxSide = MAX(sz.width, sz.height);
    CGFloat sc = maxSide > 320.0 ? 320.0 / maxSide : 1.0;
    CGSize outSz = CGSizeMake(floor(sz.width * sc), floor(sz.height * sc));
    if (outSz.width < 1) outSz.width = 1;
    if (outSz.height < 1) outSz.height = 1;
    UIGraphicsBeginImageContextWithOptions(outSz, NO, 1.0);
    [img drawInRect:CGRectMake(0, 0, outSz.width, outSz.height)];
    UIImage *res = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return res ?: img;
}

static NSString *KZEyeFilePath(NSString *name) {
    if (!name.length) return nil;
    NSString *root = KZEyeRootExisting();
    if (!root) return nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *ext in @[@"png", @"jpg", @"jpeg"]) {
        NSString *p = [root stringByAppendingPathComponent:[name stringByAppendingPathExtension:ext]];
        if ([fm fileExistsAtPath:p]) return p;
    }
    return nil;
}

static void KZEyeMigrateLegacy(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;

    static NSArray *oldNames = nil;
    if (!oldNames) oldNames = @[@"单勾玉", @"双勾玉", @"鼬", @"佐助", @"带土", @"止水", @"泉奈", @"斑"];

    id items = KZPrefRaw(@"eyeCustomItems");
    NSMutableArray *namesByIdx = [NSMutableArray array];
    if ([items isKindOfClass:[NSArray class]] && [(NSArray *)items count]) {
        NSString *root = KZEyeRootEnsure();
        if (root) {
            for (id it in (NSArray *)items) {
                if (![it isKindOfClass:[NSDictionary class]]) continue;
                NSString *nm = ((NSDictionary *)it)[@"name"];
                NSString *b64 = ((NSDictionary *)it)[@"b64"];
                if (![nm isKindOfClass:[NSString class]] || !nm.length) {
                    nm = [NSString stringWithFormat:@"素材 %ld", (long)(namesByIdx.count + 1)];
                }
                if ([nm isEqualToString:KZ_EYE_BUILTIN]) nm = [nm stringByAppendingString:@"2"];
                [namesByIdx addObject:nm];
                if (![b64 isKindOfClass:[NSString class]] || b64.length < 200) continue;
                NSData *d = [[NSData alloc] initWithBase64EncodedString:b64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
                UIImage *u = d.length > 200 ? [UIImage imageWithData:d] : nil;
                if (!u) continue;
                UIImage *out = KZNormalizeEye(u);
                NSData *png = out ? UIImagePNGRepresentation(out) : nil;
                if (!png.length) continue;
                NSString *path = [root stringByAppendingPathComponent:[nm stringByAppendingPathExtension:@"png"]];
                if ([png writeToFile:path atomically:YES]) KZEyeOrderAdd(nm);
            }
            KZPrefClear(@"eyeCustomItems");
        }
    }

    id ep = KZPrefRaw(@"eyePreset");
    if (ep) {
        NSInteger idx = [ep integerValue];
        NSString *nm = nil;
        if (idx >= 0 && idx < 8) nm = oldNames[idx];
        else if (idx >= 8 && (idx - 8) < (NSInteger)namesByIdx.count) nm = namesByIdx[idx - 8];
        if ([nm isKindOfClass:[NSString class]] && nm.length) {
            if ([nm isEqualToString:KZ_EYE_BUILTIN]) KZPrefClear(@"eyeSet");
            else KZPrefSet(@"eyeSet", nm);
        }
        KZPrefClear(@"eyePreset");
    }
}

@interface KZPresetListController : PSListController <UIDocumentPickerDelegate> {
    BOOL _kzEditMode;
    BOOL _kzLongPressed;
}
- (void)kzExitEdit;
- (void)kzDeleteRow:(UIButton *)b;
@end

@implementation KZPresetListController

- (id)specifiers {
    if (_specifiers == nil) {
        KZEyeMigrateLegacy();
        NSMutableArray *arr = [NSMutableArray array];
        [arr addObject:[PSSpecifier groupSpecifierWithName:@"点一下即可切换（左岛 / 分离独立岛共用）"]];

        NSArray<NSString *> *names = KZEyeFileNames();
        NSString *cur = KZEyeSelName();
        if (![cur isEqualToString:KZ_EYE_BUILTIN] && ![names containsObject:cur]) cur = KZ_EYE_BUILTIN;

        NSMutableArray<NSString *> *all = [NSMutableArray arrayWithObject:KZ_EYE_BUILTIN];
        [all addObjectsFromArray:names];

        for (NSInteger i = 0; i < (NSInteger)all.count; i++) {
            NSString *name = all[i];
            NSString *title = [name isEqualToString:cur] ? [@"✓  " stringByAppendingString:name] : name;
            PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:title
                                                            target:self set:nil get:nil detail:nil
                                                              cell:PSButtonCell edit:nil];
            [s setButtonAction:@selector(pickPreset:)];
            [s setProperty:@(i) forKey:@"kzIndex"];
            [s setProperty:name forKey:@"kzName"];
            [arr addObject:s];
        }

        PSSpecifier *imp = [PSSpecifier preferenceSpecifierNamed:@"导入素材"
                                                          target:self set:nil get:nil detail:nil
                                                            cell:PSButtonCell edit:nil];
        [imp setButtonAction:@selector(kzImportEye)];
        [arr addObject:imp];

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

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)pickPreset:(id)sender {
    NSString *name = nil;
    @try {
        if ([sender respondsToSelector:@selector(propertyForKey:)]) name = [sender propertyForKey:@"kzName"];
        if (![name isKindOfClass:[NSString class]] && [sender isKindOfClass:[UITableViewCell class]]) {
            id sp = nil;
            @try { sp = [(UITableViewCell *)sender valueForKey:@"specifier"]; } @catch (...) {}
            if ([sp respondsToSelector:@selector(propertyForKey:)]) name = [sp propertyForKey:@"kzName"];
        }
    } @catch (...) {}
    if (![name isKindOfClass:[NSString class]] || name.length == 0) return;

    if ([name isEqualToString:KZ_EYE_BUILTIN]) KZPrefClear(@"eyeSet");
    else KZPrefSet(@"eyeSet", name);
    KZPost();
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)kzLongPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    CGPoint pt = [g locationInView:self.table];
    NSIndexPath *ip = [self.table indexPathForRowAtPoint:pt];
    if (!ip) return;
    NSArray<NSString *> *names = KZEyeFileNames();
    if (ip.row <= 0) return;                          // row 0 = 内置「鼬」
    if (ip.row > (NSInteger)names.count) return;      // 最后一行是「导入素材」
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
    NSArray<NSString *> *names = KZEyeFileNames();
    if (ip.row <= 0) { cell.accessoryView = nil; return; }
    if (ip.row > (NSInteger)names.count) { cell.accessoryView = nil; return; }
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
    NSArray<NSString *> *names = KZEyeFileNames();
    NSInteger ci = row - 1;
    if (ci < 0 || ci >= (NSInteger)names.count) return;
    NSString *name = names[ci];
    NSString *path = KZEyeFilePath(name);
    if (path.length) [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
    NSString *cur = KZEyeSelName();
    if ([cur isEqualToString:name]) KZPrefClear(@"eyeSet");
    KZEyeOrderRemove(name);
    KZPost();
    _specifiers = nil;
    [self reloadSpecifiers];
    if (KZEyeFileNames().count == 0) [self kzExitEdit];
}

#pragma mark 导入左岛素材（图片 / zip，名字用文件名）

- (void)kzImportEye {
    NSMutableArray *types = [NSMutableArray array];
    [types addObjectsFromArray:KZImagePickTypes()];
    [types addObjectsFromArray:KZZipPickTypes()];
    UIDocumentPickerViewController *d = KZMakeDocPicker(types);
    if (!d) {
        KZShowAlert(self, @"这个系统版本不支持从文件导入", nil);
        return;
    }
    d.delegate = self;
    d.allowsMultipleSelection = YES;
    [self presentViewController:d animated:YES completion:nil];
}

- (BOOL)kzSaveEyeImage:(UIImage *)img name:(NSString *)name root:(NSString *)root {
    if (!img || !name.length || !root.length) return NO;
    UIImage *out = KZNormalizeEye(img);
    NSData *png = out ? UIImagePNGRepresentation(out) : nil;
    if (!png.length) return NO;
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *ext in @[@"jpg", @"jpeg"]) {
        NSString *op = [root stringByAppendingPathComponent:[name stringByAppendingPathExtension:ext]];
        if ([fm fileExistsAtPath:op]) [fm removeItemAtPath:op error:nil];
    }
    NSString *path = [root stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"png"]];
    if (![png writeToFile:path atomically:YES]) return NO;
    KZEyeOrderAdd(name);
    return YES;
}

- (void)documentPicker:(UIDocumentPickerViewController *)c didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (!urls.count) return;
    NSString *root = KZEyeRootEnsure();
    if (!root.length) {
        KZShowAlert(self, @"没有可以写入的目录", @"导入失败，把手机重启后再试一次");
        return;
    }

    NSInteger ok = 0, ow = 0;
    NSString *lastName = nil;
    for (NSURL *u in urls) {
        @autoreleasepool {
            BOOL access = [u startAccessingSecurityScopedResource];
            NSData *data = [NSData dataWithContentsOfURL:u];
            if (access) [u stopAccessingSecurityScopedResource];
            if (data.length < 100) continue;

            if ([u.pathExtension.lowercaseString isEqualToString:@"zip"]) {
                NSArray<NSDictionary *> *entries = KZUnzipData(data);
                NSMutableArray<NSDictionary *> *imgs = [NSMutableArray array];
                for (NSDictionary *e in entries) {
                    NSString *en = e[@"name"];
                    if (![en isKindOfClass:[NSString class]]) continue;
                    if (!KZIsImageExt(en)) continue;
                    if (imgs.count >= 200) break;
                    [imgs addObject:e];
                }
                [imgs sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
                    return [a[@"name"] compare:b[@"name"] options:NSNumericSearch | NSCaseInsensitiveSearch];
                }];
                for (NSDictionary *e in imgs) {
                    @autoreleasepool {
                        NSData *ed = e[@"data"];
                        if (![ed isKindOfClass:[NSData class]] || ed.length < 100) continue;
                        UIImage *img = [UIImage imageWithData:ed];
                        if (!img) continue;
                        NSString *en = e[@"name"];
                        NSString *nm = [[en lastPathComponent] stringByDeletingPathExtension];
                        nm = [nm stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                        if (!nm.length) continue;
                        if (nm.length > 24) nm = [nm substringToIndex:24];
                        if ([nm isEqualToString:KZ_EYE_BUILTIN]) continue;   // 内置名字不能用，跳过
                        if (KZEyeFilePath(nm).length) ow++;
                        if ([self kzSaveEyeImage:img name:nm root:root]) { ok++; lastName = nm; }
                    }
                }
            } else {
                UIImage *img = [UIImage imageWithData:data];
                if (!img) continue;
                NSString *nm = [[u.lastPathComponent stringByDeletingPathExtension]
                                stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                if (!nm.length) nm = @"素材";
                if (nm.length > 24) nm = [nm substringToIndex:24];
                if ([nm isEqualToString:KZ_EYE_BUILTIN]) continue;
                if (KZEyeFilePath(nm).length) ow++;
                if ([self kzSaveEyeImage:img name:nm root:root]) { ok++; lastName = nm; }
            }
        }
    }

    if (ok == 0) {
        KZShowAlert(self, @"没导进来", @"文件读不出图片（要 png / jpg 的图片；zip 里也要是图片），换一个试试");
        return;
    }
    if (ok == 1 && lastName.length) KZPrefSet(@"eyeSet", lastName);   // 单张导入：自动选中它
    KZPost();
    _specifiers = nil;
    [self reloadSpecifiers];
    NSString *msg = [NSString stringWithFormat:@"导入了 %ld 个素材", (long)ok];
    if (ow > 0) msg = [msg stringByAppendingFormat:@"（同名覆盖 %ld 个）", (long)ow];
    KZShowAlert(self, @"导入成功", msg);
}

@end

#pragma mark - 跳舞素材（zip 导入 + 目录切换）

static uint16_t KZLe16(const uint8_t *p) { return (uint16_t)(p[0] | ((uint16_t)p[1] << 8)); }
static uint32_t KZLe32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

// 纯 deflate 解压（zip 里 method=8 的条目）
static NSData *KZInflateRaw(NSData *in, NSUInteger hint) {
    if (!in.length) return nil;
    z_stream zs;
    memset(&zs, 0, sizeof(zs));
    if (inflateInit2(&zs, -MAX_WBITS) != Z_OK) return nil;
    NSUInteger cap = hint > 256 ? hint : 256;
    if (cap > 64 * 1024 * 1024) cap = 64 * 1024 * 1024;
    NSMutableData *out = [NSMutableData dataWithLength:cap];
    zs.next_in = (Bytef *)in.bytes;
    zs.avail_in = (uInt)in.length;
    zs.next_out = (Bytef *)out.mutableBytes;
    zs.avail_out = (uInt)out.length;
    for (;;) {
        int rc = inflate(&zs, Z_NO_FLUSH);
        if (rc == Z_STREAM_END) break;
        if (rc != Z_OK) { inflateEnd(&zs); return nil; }
        if (zs.avail_out == 0) {
            NSUInteger old = out.length;
            if (old > 64 * 1024 * 1024) { inflateEnd(&zs); return nil; }
            NSUInteger grow = old > 256 ? old : 256;
            [out increaseLengthBy:grow];
            zs.next_out = (Bytef *)out.mutableBytes + old;
            zs.avail_out = (uInt)grow;
        }
    }
    NSUInteger produced = zs.total_out;
    inflateEnd(&zs);
    [out setLength:produced];
    return out;
}

// 读 zip 中央目录，返回 @[ @{@"name": NSString, @"data": NSData} ]（跳过目录/__MACOSX/.DS_Store）
static NSArray<NSDictionary *> *KZUnzipData(NSData *data) {
    NSMutableArray *out = [NSMutableArray array];
    const uint8_t *b = (const uint8_t *)data.bytes;
    NSUInteger len = data.length;
    if (!b || len < 22) return out;

    NSInteger eocd = -1;
    NSUInteger scanStart = len > 65557 ? len - 65557 : 0;
    for (NSInteger i = (NSInteger)len - 22; i >= (NSInteger)scanStart; i--) {
        if (b[i] == 0x50 && b[i + 1] == 0x4b && b[i + 2] == 0x05 && b[i + 3] == 0x06) { eocd = i; break; }
    }
    if (eocd < 0) return out;
    uint16_t count = KZLe16(b + eocd + 10);
    uint32_t cdOff = KZLe32(b + eocd + 16);
    NSUInteger p = cdOff;

    for (uint16_t i = 0; i < count; i++) {
        if (p + 46 > len) break;
        if (!(b[p] == 0x50 && b[p + 1] == 0x4b && b[p + 2] == 0x01 && b[p + 3] == 0x02)) break;
        uint16_t method = KZLe16(b + p + 10);
        uint32_t compSize = KZLe32(b + p + 20);
        uint32_t uncompSize = KZLe32(b + p + 24);
        uint16_t nameLen = KZLe16(b + p + 28);
        uint16_t extraLen = KZLe16(b + p + 30);
        uint16_t commentLen = KZLe16(b + p + 32);
        uint32_t localOff = KZLe32(b + p + 42);
        if (p + 46 + nameLen > len) break;
        NSData *nameData = [data subdataWithRange:NSMakeRange(p + 46, nameLen)];
        NSString *name = [[NSString alloc] initWithData:nameData encoding:NSUTF8StringEncoding];
        if (!name) name = [[NSString alloc] initWithData:nameData encoding:NSISOLatin1StringEncoding];
        p += 46 + nameLen + extraLen + commentLen;
        if (!name.length) continue;
        if ([name hasSuffix:@"/"]) continue;
        if ([name hasPrefix:@"__MACOSX/"]) continue;
        NSString *base = [name lastPathComponent];
        if ([base hasPrefix:@"._"]) continue;
        if ([base isEqualToString:@".DS_Store"]) continue;

        if ((NSUInteger)localOff + 30 > len) continue;
        if (!(b[localOff] == 0x50 && b[localOff + 1] == 0x4b && b[localOff + 2] == 0x03 && b[localOff + 3] == 0x04)) continue;
        uint16_t lNameLen = KZLe16(b + localOff + 26);
        uint16_t lExtraLen = KZLe16(b + localOff + 28);
        NSUInteger dataStart = (NSUInteger)localOff + 30 + lNameLen + lExtraLen;
        if (dataStart + compSize > len) continue;
        NSData *raw = [data subdataWithRange:NSMakeRange(dataStart, compSize)];
        NSData *payload = nil;
        if (method == 0) payload = raw;
        else if (method == 8) payload = KZInflateRaw(raw, uncompSize);
        if (!payload.length) continue;
        [out addObject:@{@"name": name, @"data": payload}];
    }
    return out;
}

static BOOL KZIsImageExt(NSString *name) {
    static NSSet *exts = nil;
    if (!exts) exts = [NSSet setWithArray:@[@"png", @"jpg", @"jpeg", @"heic", @"heif", @"gif", @"bmp", @"tif", @"tiff"]];
    return [exts containsObject:[name pathExtension].lowercaseString];
}

static BOOL KZDirWritable(NSString *dir) {
    if (!dir.length) return NO;
    NSString *p = [dir stringByAppendingPathComponent:@".kzwrite"];
    BOOL ok = [[NSData data] writeToFile:p atomically:YES];
    if (ok) [[NSFileManager defaultManager] removeItemAtPath:p error:nil];
    return ok;
}

// 找/建一个能写的目录放跳舞素材：优先 /var/mobile/DynamicIsland/dance_sets，
// 不行就退到设置 App 自己的 Documents/kzsa_dance_sets（并记住到 danceRoot）
static NSString *KZDanceRootEnsure(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *cands = [NSMutableArray array];
    NSString *saved = KZPrefStr(@"danceRoot");
    if ([saved isKindOfClass:[NSString class]] && saved.length) [cands addObject:saved];
    [cands addObject:@"/var/mobile/DynamicIsland/dance_sets"];
    [cands addObject:@"/var/jb/var/mobile/DynamicIsland/dance_sets"];
    NSArray *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    if (docs.count) [cands addObject:[docs[0] stringByAppendingPathComponent:@"kzsa_dance_sets"]];

    for (NSString *c in cands) {
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:c isDirectory:&isDir]) {
            [fm createDirectoryAtPath:c withIntermediateDirectories:YES attributes:nil error:nil];
        }
        if (KZDirWritable(c)) {
            if (!saved || ![c isEqualToString:saved]) KZPrefSet(@"danceRoot", c);
            return c;
        }
    }
    return nil;
}

static NSArray<NSString *> *KZDanceSetNames(void) {
    NSString *root = KZPrefStr(@"danceRoot");
    if (![root isKindOfClass:[NSString class]] || root.length == 0) return @[];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *items = [fm contentsOfDirectoryAtPath:root error:nil];
    NSMutableArray *a = [NSMutableArray array];
    for (NSString *n in items) {
        if ([n hasPrefix:@"."]) continue;
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:[root stringByAppendingPathComponent:n] isDirectory:&isDir] && isDir) [a addObject:n];
    }
    return [a sortedArrayUsingSelector:@selector(compare:)];
}

@interface KZDanceListController : PSListController <UIDocumentPickerDelegate> {
    BOOL _kzEditMode2;
    BOOL _kzLongPressed2;
}
- (void)kzExitEdit2;
- (void)kzDeleteDanceRow:(UIButton *)b;
@end

@implementation KZDanceListController

- (id)specifiers {
    if (_specifiers == nil) {
        NSMutableArray *arr = [NSMutableArray array];
        [arr addObject:[PSSpecifier groupSpecifierWithName:@"点一下即可切换"]];

        NSString *cur = KZPrefStr(@"danceSet");
        if (![cur isKindOfClass:[NSString class]] || cur.length == 0) cur = KZ_DANCE_BUILTIN;

        NSMutableArray<NSString *> *names = [NSMutableArray arrayWithObject:KZ_DANCE_BUILTIN];
        [names addObjectsFromArray:KZDanceSetNames()];

        for (NSInteger i = 0; i < (NSInteger)names.count; i++) {
            NSString *name = names[i];
            NSString *title = [name isEqualToString:cur] ? [@"✓  " stringByAppendingString:name] : name;
            PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:title
                                                            target:self set:nil get:nil detail:nil
                                                              cell:PSButtonCell edit:nil];
            [s setButtonAction:@selector(pickDance:)];
            [s setProperty:@(i) forKey:@"kzIdx"];
            [s setProperty:name forKey:@"kzName"];
            [arr addObject:s];
        }

        PSSpecifier *imp = [PSSpecifier preferenceSpecifierNamed:@"导入素材"
                                                          target:self set:nil get:nil detail:nil
                                                            cell:PSButtonCell edit:nil];
        [imp setButtonAction:@selector(kzImportDance)];
        [arr addObject:imp];

        _specifiers = arr;
    }
    if (!_kzLongPressed2) {
        _kzLongPressed2 = YES;
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(kzLongPress2:)];
        lp.minimumPressDuration = 0.6;
        [self.table addGestureRecognizer:lp];
    }
    return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)pickDance:(id)sender {
    NSString *name = nil;
    @try {
        if ([sender respondsToSelector:@selector(propertyForKey:)]) name = [sender propertyForKey:@"kzName"];
        if (![name isKindOfClass:[NSString class]] && [sender isKindOfClass:[UITableViewCell class]]) {
            id sp = nil;
            @try { sp = [(UITableViewCell *)sender valueForKey:@"specifier"]; } @catch (...) {}
            if ([sp respondsToSelector:@selector(propertyForKey:)]) name = [sp propertyForKey:@"kzName"];
        }
    } @catch (...) {}
    if (![name isKindOfClass:[NSString class]] || name.length == 0) return;

    if ([name isEqualToString:KZ_DANCE_BUILTIN]) KZPrefClear(@"danceSet");
    else KZPrefSet(@"danceSet", name);
    KZPost();
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)kzLongPress2:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    CGPoint pt = [g locationInView:self.table];
    NSIndexPath *ip = [self.table indexPathForRowAtPoint:pt];
    if (!ip) return;
    NSArray<NSString *> *customs = KZDanceSetNames();
    if (ip.row <= 0) return;                              // row 0 = 内置小狗跳舞，不能删
    if (ip.row > (NSInteger)customs.count) return;        // 最后一行是导入素材
    _kzEditMode2 = YES;
    _specifiers = nil;
    [self reloadSpecifiers];
    if (!self.navigationItem.rightBarButtonItem) {
        self.navigationItem.rightBarButtonItem =
            [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                          target:self
                                                          action:@selector(kzExitEdit2)];
    }
}

- (void)kzExitEdit2 {
    _kzEditMode2 = NO;
    self.navigationItem.rightBarButtonItem = nil;
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)tableView:(UITableView *)tv willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)ip {
    if (!_kzEditMode2) { cell.accessoryView = nil; return; }
    NSArray<NSString *> *customs = KZDanceSetNames();
    if (ip.row <= 0) { cell.accessoryView = nil; return; }
    if (ip.row > (NSInteger)customs.count) { cell.accessoryView = nil; return; }
    UIButton *minus = [UIButton buttonWithType:UIButtonTypeCustom];
    minus.frame = CGRectMake(0, 0, 26, 26);
    minus.backgroundColor = [UIColor colorWithRed:1.0 green:0.23 blue:0.19 alpha:1.0];
    minus.layer.cornerRadius = 13;
    minus.clipsToBounds = YES;
    [minus setTitle:@"\u2212" forState:UIControlStateNormal];
    [minus setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    minus.titleLabel.font = [UIFont boldSystemFontOfSize:20];
    minus.tag = 9100 + ip.row;
    [minus addTarget:self action:@selector(kzDeleteDanceRow:) forControlEvents:UIControlEventTouchUpInside];
    cell.accessoryView = minus;
}

- (void)kzDeleteDanceRow:(UIButton *)b {
    NSInteger row = b.tag - 9100;
    NSArray<NSString *> *customs = KZDanceSetNames();
    NSInteger ci = row - 1;
    if (ci < 0 || ci >= (NSInteger)customs.count) return;
    NSString *name = customs[ci];
    NSString *root = KZPrefStr(@"danceRoot");
    if (root.length && name.length) {
        NSString *dir = [root stringByAppendingPathComponent:name];
        [[NSFileManager defaultManager] removeItemAtPath:dir error:nil];
    }
    NSString *cur = KZPrefStr(@"danceSet");
    if ([cur isKindOfClass:[NSString class]] && [cur isEqualToString:name]) KZPrefClear(@"danceSet");
    KZPost();
    _specifiers = nil;
    [self reloadSpecifiers];
    if (KZDanceSetNames().count == 0) [self kzExitEdit2];
}

#pragma mark 导入跳舞素材（zip）

- (void)kzImportDance {
    UIDocumentPickerViewController *d = KZMakeDocPicker(KZZipPickTypes());
    if (!d) {
        KZShowAlert(self, @"这个系统版本不支持从文件导入", nil);
        return;
    }
    d.delegate = self;
    d.allowsMultipleSelection = NO;
    [self presentViewController:d animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)c didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *u = urls.firstObject;
    if (!u) return;
    NSString *name = [[u.lastPathComponent stringByDeletingPathExtension]
                      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (name.length == 0) {
        KZShowAlert(self, @"读不到文件名", @"把压缩包改个名字再导入");
        return;
    }
    if (name.length > 40) name = [name substringToIndex:40];
    if ([name isEqualToString:KZ_DANCE_BUILTIN]) {
        KZShowAlert(self, @"这个名字不能用", @"「小狗跳舞」是内置素材的名字，\n把 zip 重命名成别的再导入吧");
        return;
    }
    if ([KZDanceSetNames() containsObject:name]) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:
                                [NSString stringWithFormat:@"已经有「%@」了", name]
                                                                   message:@"要覆盖它吗？"
                                                            preferredStyle:UIAlertControllerStyleAlert];
        __weak KZDanceListController *ws = self;
        [a addAction:[UIAlertAction actionWithTitle:@"覆盖" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
            [ws kzDoImportDance:u name:name];
        }]];
        [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }
    [self kzDoImportDance:u name:name];
}

- (void)kzDoImportDance:(NSURL *)u name:(NSString *)name {
    if (!u) return;
    BOOL access = [u startAccessingSecurityScopedResource];
    NSData *zip = [NSData dataWithContentsOfURL:u];
    if (access) [u stopAccessingSecurityScopedResource];
    if (zip.length < 100) {
        KZShowAlert(self, @"读不到这个 zip", @"文件可能是空的，或者还没下载到手机上，重试一次");
        return;
    }

    NSArray<NSDictionary *> *entries = KZUnzipData(zip);
    NSMutableArray<NSDictionary *> *imgs = [NSMutableArray array];
    for (NSDictionary *e in entries) {
        NSString *en = e[@"name"];
        if (![en isKindOfClass:[NSString class]]) continue;
        if (!KZIsImageExt(en)) continue;
        if (imgs.count >= 200) break;
        [imgs addObject:e];
    }
    if (imgs.count == 0) {
        KZShowAlert(self, @"zip 里没有图片", @"把帧图片（replay1.png、replay2.png…）放进 zip 再导入");
        return;
    }
    [imgs sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"name"] compare:b[@"name"] options:NSNumericSearch | NSCaseInsensitiveSearch];
    }];

    NSString *root = KZDanceRootEnsure();
    if (!root.length) {
        KZShowAlert(self, @"没有可以写入的目录", @"导入失败，把手机重启后再试一次");
        return;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [root stringByAppendingPathComponent:name];
    if ([fm fileExistsAtPath:dir]) [fm removeItemAtPath:dir error:nil];
    if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil]) {
        KZShowAlert(self, @"导入失败", @"建不了素材文件夹，换个名字试试");
        return;
    }
    NSInteger wrote = 0;
    for (NSDictionary *e in imgs) {
        @autoreleasepool {
            NSData *d = e[@"data"];
            UIImage *img = ([d isKindOfClass:[NSData class]] && d.length > 100) ? [UIImage imageWithData:d] : nil;
            if (!img) continue;
            UIImage *norm = KZNormalizeFrame(img);
            NSData *png = norm ? UIImagePNGRepresentation(norm) : nil;
            if (!png.length) continue;
            NSString *f = [dir stringByAppendingPathComponent:
                           [NSString stringWithFormat:@"replay%ld.png", (long)(wrote + 1)]];
            if (![png writeToFile:f atomically:YES]) continue;
            wrote++;
        }
    }
    if (wrote == 0) {
        [fm removeItemAtPath:dir error:nil];
        KZShowAlert(self, @"导入失败", @"zip 里的图片都读不出来，换一个 zip 试试");
        return;
    }
    KZPrefSet(@"danceRoot", root);
    KZPrefSet(@"danceSet", name);
    KZPost();
    _specifiers = nil;
    [self reloadSpecifiers];
    KZShowAlert(self, @"导入成功",
                [NSString stringWithFormat:@"「%@」共 %ld 帧，\n已自动切换到这个素材", name, (long)wrote]);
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
        NSString *root = KZPrefStr(@"danceRoot");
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

- (void)showFeatureHelp {
    NSString *msg = @"【开关】\n"
                    @"启用插件：总开关\n"
                    @"隐藏红点：藏掉系统原红点，只留插件素材\n"
                    @"呼吸闪烁：素材一明一暗\n"
                    @"录屏加长：录屏时岛拉长到 193pt\n"
                    @"右侧跳舞：岛右边播放跳舞素材\n"
                    @"\n"
                    @"【素材】\n"
                    @"左岛素材：左岛 + 分离小岛共用，点一下切换，长按删除\n"
                    @"跳舞素材：右侧跳舞动画，点一下切换，长按删除\n"
                    @"动画速度 / 素材大小 / 水平·垂直位置 / 呼吸快慢 / 闪到多暗：微调\n"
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
                    @"\n"
                    @"【素材目录】用 Filza 打开 /var/mobile/DynamicIsland\n"
                    @"【恢复默认】只重置设置，不删素材";
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"插件功能详细说明"
                                                               message:msg
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"明白了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)resetAll {
    // 只重置设置，不删导入的素材（左岛素材 / 跳舞素材都留着，只是切回默认）
    KZPrefClear(@"eyePreset");
    KZPrefClear(@"scale");
    KZPrefClear(@"offX");
    KZPrefClear(@"offY");
    KZPrefClear(@"duration");
    KZPrefClear(@"enabled");
    KZPrefClear(@"breathe");
    KZPrefClear(@"breatheDur");
    KZPrefClear(@"breatheMin");
    KZPrefClear(@"hideDot");
    KZPrefClear(@"stretchOn");
    KZPrefClear(@"danceOn");
    KZPrefClear(@"danceSpeed");
    KZPrefClear(@"danceSet");
    KZPrefClear(@"eyeSet");
    KZPost();
    _specifiers = nil;
    [self reloadSpecifiers];
}

@end

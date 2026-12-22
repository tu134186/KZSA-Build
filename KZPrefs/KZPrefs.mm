#import "KZPrefsCommon.h"
#import <objc/message.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>


id KZPrefRaw(NSString *key) {
    CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)KZ_DOMAIN);
    return v ? (__bridge_transfer id)v : nil;
}
NSString *KZPrefStr(NSString *key) {
    id v = KZPrefRaw(key);
    if (!v) return nil;
    if ([v isKindOfClass:[NSString class]]) return v;
    return [NSString stringWithFormat:@"%@", v];
}
void KZPrefSet(NSString *key, id value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, (__bridge CFStringRef)KZ_DOMAIN);
    CFPreferencesAppSynchronize((__bridge CFStringRef)KZ_DOMAIN);
}
void KZPrefClear(NSString *key) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, NULL, (__bridge CFStringRef)KZ_DOMAIN);
    CFPreferencesAppSynchronize((__bridge CFStringRef)KZ_DOMAIN);
}
void KZPost(void) { notify_post(KZ_NOTIFY); }

// 偏好键名集中管理（字符串值与原代码逐字一致）
NSString *const kKZKeyEnabled = @"enabled";
NSString *const kKZKeyHideDot = @"hideDot";
NSString *const kKZKeyBreathe = @"breathe";
NSString *const kKZKeyBreatheDur = @"breatheDur";
NSString *const kKZKeyBreatheMin = @"breatheMin";
NSString *const kKZKeyScale = @"scale";
NSString *const kKZKeyOffX = @"offX";
NSString *const kKZKeyOffY = @"offY";
NSString *const kKZKeyDuration = @"duration";
NSString *const kKZKeyEyeRoot = @"eyeRoot";
NSString *const kKZKeyEyeSet = @"eyeSet";
NSString *const kKZKeyEyeCustomItems = @"eyeCustomItems";
NSString *const kKZKeyEyeOrder = @"eyeOrder";
NSString *const kKZKeyEyePreset = @"eyePreset";
NSString *const kKZKeyDanceRoot = @"danceRoot";
NSString *const kKZKeyDanceSet = @"danceSet";
NSString *const kKZKeyDanceSpeed = @"danceSpeed";
NSString *const kKZKeyDanceOn = @"danceOn";
NSString *const kKZKeyStretchOn = @"stretchOn";


void KZShowAlert(UIViewController *vc, NSString *title, NSString *msg) {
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

NSArray *KZImagePickTypes(void) {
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

NSArray *KZZipPickTypes(void) {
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

UIDocumentPickerViewController *KZMakeDocPicker(NSArray *types) {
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
UIImage *KZNormalizeFrame(UIImage *img) {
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

#pragma mark - 图片扩展名 / 目录可写判断

BOOL KZIsImageExt(NSString *name) {
    static NSSet *exts = nil;
    if (!exts) exts = [NSSet setWithArray:@[@"png", @"jpg", @"jpeg", @"heic", @"heif", @"gif", @"bmp", @"tif", @"tiff"]];
    return [exts containsObject:[name pathExtension].lowercaseString];
}

BOOL KZDirWritable(NSString *dir) {
    if (!dir.length) return NO;
    NSString *p = [dir stringByAppendingPathComponent:@".kzwrite"];
    BOOL ok = [[NSData data] writeToFile:p atomically:YES];
    if (ok) [[NSFileManager defaultManager] removeItemAtPath:p error:nil];
    return ok;
}


#pragma mark - 左岛素材（内置「鼬」+ eye_sets 文件式素材）


NSString *KZEyeRootExisting(void) {
    NSString *saved = KZPrefStr(kKZKeyEyeRoot);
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

NSString *KZEyeRootEnsure(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *cands = [NSMutableArray array];
    NSString *saved = KZPrefStr(kKZKeyEyeRoot);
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
            if (!saved || ![c isEqualToString:saved]) KZPrefSet(kKZKeyEyeRoot, c);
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
NSArray<NSString *> *KZEyeFileNames(void) {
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
    id order = KZPrefRaw(kKZKeyEyeOrder);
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

NSString *KZEyeSelName(void) {
    NSString *n = KZPrefStr(kKZKeyEyeSet);
    if (![n isKindOfClass:[NSString class]] || n.length == 0) return KZ_EYE_BUILTIN;
    return n;
}

void KZEyeOrderAdd(NSString *name) {
    if (!name.length || [name isEqualToString:KZ_EYE_BUILTIN]) return;
    NSMutableArray *ord = [NSMutableArray array];
    id cur = KZPrefRaw(kKZKeyEyeOrder);
    if ([cur isKindOfClass:[NSArray class]]) [ord addObjectsFromArray:(NSArray *)cur];
    if (![ord containsObject:name]) {
        [ord addObject:name];
        KZPrefSet(kKZKeyEyeOrder, ord);
    }
}

void KZEyeOrderRemove(NSString *name) {
    id cur = KZPrefRaw(kKZKeyEyeOrder);
    if (![cur isKindOfClass:[NSArray class]] || !name.length) return;
    NSMutableArray *o2 = [cur mutableCopy];
    [o2 removeObject:name];
    KZPrefSet(kKZKeyEyeOrder, o2);
}

// 写轮眼图片：保留透明底，最长边超过 320 就缩到 320，统一存 PNG
UIImage *KZNormalizeEye(UIImage *img) {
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

NSString *KZEyeFilePath(NSString *name) {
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

void KZEyeMigrateLegacy(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;

    static NSArray *oldNames = nil;
    if (!oldNames) oldNames = @[@"单勾玉", @"双勾玉", @"鼬", @"佐助", @"带土", @"止水", @"泉奈", @"斑"];

    id items = KZPrefRaw(kKZKeyEyeCustomItems);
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
            KZPrefClear(kKZKeyEyeCustomItems);
        }
    }

    id ep = KZPrefRaw(kKZKeyEyePreset);
    if (ep) {
        NSInteger idx = [ep integerValue];
        NSString *nm = nil;
        if (idx >= 0 && idx < 8) nm = oldNames[idx];
        else if (idx >= 8 && (idx - 8) < (NSInteger)namesByIdx.count) nm = namesByIdx[idx - 8];
        if ([nm isKindOfClass:[NSString class]] && nm.length) {
            if ([nm isEqualToString:KZ_EYE_BUILTIN]) KZPrefClear(kKZKeyEyeSet);
            else KZPrefSet(kKZKeyEyeSet, nm);
        }
        KZPrefClear(kKZKeyEyePreset);
    }
}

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
    KZPost();
    _specifiers = nil;
    [self reloadSpecifiers];
}

@end

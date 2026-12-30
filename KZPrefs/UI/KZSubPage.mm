#import "../Common/KZPrefsCommon.h"
#import <notify.h>

// ============================================================================
// 通用子页控制器：从 specifier 的 kzPlist 属性读 plist 名，加载对应设置页。
// 主页的每一行（左岛眼睛 / 右岛跳舞 / 歌词粒子 …）都是一个 KZSubPageController，
// plist 里写 kzPlist = "KZEye" 这样。想加新模块：加一个 plist + 主页加一行。
// ============================================================================

@interface PSSpecifier (KZSub)
- (id)performGetter;
- (void)performSetterWithValue:(id)value;
- (void)setCellClass:(Class)cls;
@end

@interface KZSubPageController : PSListController
@end

@implementation KZSubPageController

- (void)resolveCellClasses {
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
        NSString *plist = [self.specifier propertyForKey:@"kzPlist"];
        if (![plist isKindOfClass:NSString.class] || !plist.length) plist = @"KZEye";
        _specifiers = [self loadSpecifiersFromPlistName:plist target:self];
        [self resolveCellClasses];
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    NSString *t = [self.specifier propertyForKey:@"label"];
    if ([t isKindOfClass:NSString.class] && t.length) self.title = t;
}

#pragma mark 偏好读写

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) {
        [super setPreferenceValue:value specifier:specifier];
        return;
    }
    KZPrefSet(key, value);
    KZPost();
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return [super readPreferenceValue:specifier];
    id v = KZPrefRaw(key);
    if (!v) v = [specifier propertyForKey:@"default"];
    return v;
}

#pragma mark 按钮动作（素材目录 / 诊断 等，转发给主页同名方法）

- (void)openMaterialDir { /* 子页一般不需要，留空避免崩 */ }

@end


// ============================================================================
// 歌词粒子页：这个模块（DriftIsland 的 DILyricScatter373）读的是它自己的偏好域
// xc.lzsxcl.dynamic.prefs，所以本页直接读写那个域，模块代码一行不改就能生效。
// ============================================================================
static NSString *const kKZLyricDomain = @"xc.lzsxcl.dynamic.prefs";

@interface KZLyricPageController : KZSubPageController
@end

@implementation KZLyricPageController

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) { [super setPreferenceValue:value specifier:specifier]; return; }
    CFPreferencesSetAppValue((__bridge CFStringRef)key,
                             (__bridge CFPropertyListRef)value,
                             (__bridge CFStringRef)kKZLyricDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kKZLyricDomain);
    notify_post("xc.lzsxcl.dynamic.prefs.changed");
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return [super readPreferenceValue:specifier];
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                       (__bridge CFStringRef)kKZLyricDomain));
    if (!v) v = [specifier propertyForKey:@"default"];
    return v;
}

@end


// ============================================================================
// 通用模块设置页：所有模块化移植功能共用本控制器，不再需要每个模块写 PageController。
// 主页行的 kzModule = "ColorIsland" 决定偏好域 com.minis.kzsa.ColorIsland 与
// 通知名 com.minis.kzsa.ColorIsland.changed；读写与 KZModPrefRaw / KZModPrefSet 对齐。
// ============================================================================
@interface KZModulePageController : KZSubPageController
@end

@implementation KZModulePageController

- (NSString *)kzModuleName {
    NSString *n = [self.specifier propertyForKey:@"kzModule"];
    return [n isKindOfClass:NSString.class] && n.length ? n : @"Example";
}
- (CFStringRef)kzDomain {
    return (__bridge CFStringRef)[@"com.minis.kzsa." stringByAppendingString:[self kzModuleName]];
}
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) { [super setPreferenceValue:value specifier:specifier]; return; }
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, [self kzDomain]);
    CFPreferencesAppSynchronize([self kzDomain]);
    NSString *notify = [NSString stringWithFormat:@"com.minis.kzsa.%@.changed", [self kzModuleName]];
    notify_post([notify UTF8String]);
}
- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return [super readPreferenceValue:specifier];
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, [self kzDomain]));
    if (!v) v = [specifier propertyForKey:@"default"];
    return v;
}
- (void)respringModule {
    NSString *notify = [NSString stringWithFormat:@"com.minis.kzsa.%@.respring", [self kzModuleName]];
    notify_post([notify UTF8String]);
}
@end

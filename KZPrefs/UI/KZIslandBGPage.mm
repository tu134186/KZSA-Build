#import "../Common/KZPrefsCommon.h"
#import <notify.h>

// ============================================================================
// 灵动背景（DriftIsland 3.2.90 第 1 章）设置页控制器 —— 我们自己的代码。
//
// 为什么不是直接复用 KZSubPageController：
//   移植过来的原码（逐字未改）读的是 DriftIsland 自己的偏好域
//   com.abgg332.driftisland（原 Tweak.mm 第 39 行 kDomain），
//   而 KZSubPageController 写的是本包域 com.minis.kzsa，
//   所以这一页必须像「歌词粒子」页一样，读写那个域，原码一行不改即可生效。
// ============================================================================

static NSString *const kKZISLDomain = @"com.abgg332.driftisland";

@interface KZIslandBGPageController : PSListController
@end

@implementation KZIslandBGPageController

- (id)specifiers {
    if (_specifiers == nil) {
        _specifiers = [self loadSpecifiersFromPlistName:@"KZIslandBG" target:self];
        for (PSSpecifier *s in (NSArray *)_specifiers) {
            id cc = [s propertyForKey:@"cellClass"];
            if ([cc isKindOfClass:NSString.class]) {
                Class cls = NSClassFromString(cc);
                if (cls) [s setProperty:cls forKey:@"cellClass"];
            }
            if ([s propertyForKey:@"detail"]) [s setProperty:self forKey:@"target"];
        }
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"灵动背景";
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key || [specifier propertyForKey:@"detail"]) {
        [super setPreferenceValue:value specifier:specifier];
        return;
    }
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value,
                             (__bridge CFStringRef)kKZISLDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kKZISLDomain);
    notify_post("com.abgg332.driftisland.reload");
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key || [specifier propertyForKey:@"detail"]) return [super readPreferenceValue:specifier];
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                       (__bridge CFStringRef)kKZISLDomain));
    if (!v) v = [specifier propertyForKey:@"default"];
    return v;
}

@end

// ============================================================================
// 素材位选择：列出 /var/mobile/灵动岛/帧率素材 下的子目录（原素材位约定），
// 选中的名字写回原码读的那个键（animFolder / smallAnimFolder / recOn）。
// ============================================================================
@interface KZIslandBGListController : PSListController
@end

@implementation KZIslandBGListController

- (NSString *)kzKey { return [self.specifier propertyForKey:@"key"] ?: @"animFolder"; }

- (NSArray<NSString *> *)kzFolders {
    NSString *root = @"/var/mobile/灵动岛/帧率素材";
    NSArray *all = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:root error:NULL] ?: @[];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSString *n in all) {
        BOOL isDir = NO;
        NSString *p = [root stringByAppendingPathComponent:n];
        if ([[NSFileManager defaultManager] fileExistsAtPath:p isDirectory:&isDir] && isDir) [out addObject:n];
    }
    return [out sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

- (id)specifiers {
    if (_specifiers == nil) {
        NSMutableArray *arr = [NSMutableArray array];
        PSSpecifier *g = [PSSpecifier groupSpecifierWithName:@"帧率素材目录下的子文件夹"];
        [g setProperty:@"选择后写回原始偏好键（与 DriftIsland 原码一致）" forKey:@"footerText"];
        [arr addObject:g];
        NSString *cur = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)[self kzKey],
                                                                   (__bridge CFStringRef)kKZISLDomain));
        for (NSString *name in [self kzFolders]) {
            PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self
                                                             set:@selector(kzPick:) get:nil
                                                             detail:nil cell:PSListItemCell edit:nil];
            [s setProperty:name forKey:@"kzName"];
            if ([name isEqual:cur]) [s setProperty:@YES forKey:@"kzChecked"];
            [arr addObject:s];
        }
        _specifiers = arr;
    }
    return _specifiers;
}

- (void)kzPick:(PSSpecifier *)specifier {
    NSString *name = [specifier propertyForKey:@"kzName"];
    if (!name.length) return;
    CFPreferencesSetAppValue((__bridge CFStringRef)[self kzKey], (__bridge CFPropertyListRef)name,
                             (__bridge CFStringRef)kKZISLDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kKZISLDomain);
    notify_post("com.abgg332.driftisland.reload");
    [self.navigationController popViewControllerAnimated:YES];
}

@end

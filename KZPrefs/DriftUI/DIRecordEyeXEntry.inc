/* 3.1.64: DriftIsland material controls, with original RecordEyeX feature targets.
 * Never instantiate the vendor root view: its installRootHeader owns the banner.
 * Keep the original bundle and all its subpage classes/resources unchanged. */
@interface DIFrameFoldersRecording : DIFrameFolders
@end
@implementation DIFrameFoldersRecording
- (NSString *)prefKey { return @"recordAnimFolder"; }
@end

@interface DIFrameFoldersRecordingRight : DIFrameFoldersRecording
@end
@implementation DIFrameFoldersRecordingRight
- (NSString *)prefKey { return @"recordRightAnimFolder"; }
@end

@interface DIMiniBaseController (DIRecordingFolderName)
- (NSString *)folderNameForKey:(NSString *)key;
@end

@interface DIRecordEyeXPage : DIMiniBaseController
@property(nonatomic, strong) PSListController *recordEyeXRoot;
@end
@implementation DIRecordEyeXPage
- (id)init {
    self = [super init];
    if (!self) return nil;
    self.title = @"录屏功能";
    NSString *parent = [[NSBundle bundleForClass:[DIRecordEyeXPage class]].bundlePath stringByDeletingLastPathComponent];
    NSArray *paths = @[[parent stringByAppendingPathComponent:@"RecordEyeXPrefs.bundle"],
        @"/var/jb/Library/PreferenceBundles/RecordEyeXPrefs.bundle",
        @"/Library/PreferenceBundles/RecordEyeXPrefs.bundle"];
    for (NSString *path in paths) {
        NSBundle *bundle = [NSBundle bundleWithPath:path];
        if (![bundle loadAndReturnError:NULL]) continue;
        Class cls = NSClassFromString(@"RecordEyeXRootListController");
        if (cls && [cls isSubclassOfClass:PSListController.class]) {
            self.recordEyeXRoot = [[cls alloc] init];
            break;
        }
    }
    return self;
}
- (id)readRecordAnimName:(PSSpecifier *)sp {
    return [self folderNameForKey:@"recordAnimFolder"];
}
- (id)readRecordRightAnimName:(PSSpecifier *)sp {
    return [self folderNameForKey:@"recordRightAnimFolder"];
}
/* Original switches keep their original target/read/write methods. Folder controls
 * use the same domain, cells and slider renderer as the existing FPS-folder UI. */
- (NSArray *)buildSpecifiers {
    NSMutableArray *out = [NSMutableArray array];
    [out addObject:[self groupSpec:@"素材设置" footer:nil]];
    [out addObject:[self switchSpec:@"启用动画" key:@"recordAnimOn" def:@NO]];
    [out addObject:[self numSlider:@"帧率速度" key:@"recordFPS" def:50 mn:10 mx:200]];
    [out addObject:[self numSlider:@"素材大小" key:@"recordScaleAdj" def:0 mn:-20 mx:20]];
    [out addObject:[self numSlider:@"左右偏移" key:@"recordOffsetX" def:0 mn:-20 mx:20]];
    [out addObject:[self numSlider:@"上下偏移" key:@"recordOffsetY" def:0 mn:-20 mx:20]];
    PSSpecifier *name = [PSSpecifier preferenceSpecifierNamed:@"素材名称" target:self
        set:NULL get:@selector(readRecordAnimName:) detail:DIFrameFoldersRecording.class cell:PSLinkCell edit:nil];
    [name setProperty:@"recordAnimFolder" forKey:@"nameKey"];
    [out addObject:name];
    /* Reuse the vendor's actual read/write target and custom speed cell inline.
     * No root switches/links: hidden legacy preferences are overridden in memory. */
    Class heartbeatClass = NSClassFromString(@"RecordEyeXIndicatorAnimationListController");
    if (heartbeatClass && [heartbeatClass isSubclassOfClass:PSListController.class]) {
        PSListController *heartbeat = [[heartbeatClass alloc] init];
        objc_setAssociatedObject(self, @selector(buildSpecifiers), heartbeat, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        for (PSSpecifier *sp in [heartbeat specifiers]) {
            NSString *key = [sp propertyForKey:@"key"];
            if (sp.cellType == PSGroupCell || [key isEqual:@"heartbeatEnabled"] || [key isEqual:@"heartbeatSpeed"])
                [out addObject:sp];
        }
    }
    /* 3.1.67: independent right group, after the inline heartbeat. */
    [out addObject:[self groupSpec:@"右侧素材设置" footer:@"素材目录与左侧相同；右侧开关、帧率、大小、位置和素材独立。"]];
    [out addObject:[self switchSpec:@"启用动画" key:@"recordRightAnimOn" def:@NO]];
    [out addObject:[self numSlider:@"帧率速度" key:@"recordRightFPS" def:50 mn:10 mx:200]];
    [out addObject:[self numSlider:@"素材大小" key:@"recordRightScaleAdj" def:0 mn:-20 mx:20]];
    [out addObject:[self numSlider:@"左右偏移" key:@"recordRightOffsetX" def:0 mn:-20 mx:20]];
    [out addObject:[self numSlider:@"上下偏移" key:@"recordRightOffsetY" def:0 mn:-20 mx:20]];
    PSSpecifier *rightName = [PSSpecifier preferenceSpecifierNamed:@"素材名称" target:self
        set:NULL get:@selector(readRecordRightAnimName:) detail:DIFrameFoldersRecordingRight.class cell:PSLinkCell edit:nil];
    [rightName setProperty:@"recordRightAnimFolder" forKey:@"nameKey"];
    [out addObject:rightName];
    if (!self.recordEyeXRoot) {
        [out addObject:[self groupSpec:nil footer:@"录屏组件加载失败，请确认已安装完整的漂流岛整合包，然后关闭设置重新打开。"]];
    }
    return out;
}
@end
